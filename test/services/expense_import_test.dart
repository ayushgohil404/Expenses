import 'dart:convert';

import 'package:expenses/models/expense.dart';
import 'package:expenses/screens/settings/expense_import_screen.dart';
import 'package:expenses/services/expense_import.dart';
import 'package:expenses/utils/money_utils.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  ExpenseImport read(String input) =>
      ExpenseImport.read(input, uid: 'owner', currency: AppCurrency.inr);

  const csv =
      '\uFEFFDate,Description,Amount,Category,Currency,Type\r\n'
      '2025-02-01,"Cafe, ""corner""",35.20,Dining,INR,Expense\r\n'
      '2025-02-02,Bus,-20,Transport,INR,Debit\r\n'
      '2025-02-03,Salary,5000,,INR,Income\r\n'
      '2025-02-03,Snacks,3.75,,USD,Expense\r\n'
      '2025-02-30,Groceries,99,,INR,Expense';

  test(
    'Reads quoted CSV and keeps only valid expenses in the selected currency',
    () {
      final result = read(csv);
      expect(result.entries.map((entry) => entry.title), [
        'Cafe, "corner"',
        'Bus',
      ]);
      expect(result.entries.map((entry) => entry.totalPaise), [3520, 2000]);
      expect(result.entries.map((entry) => entry.category), [
        ExpenseCategory.food,
        ExpenseCategory.travel,
      ]);
      expect(result.skipped.values, [1, 1, 1]);
      expect(
        result.entries.every((entry) => entry.participantIds.single == 'owner'),
        isTrue,
      );
    },
  );

  test(
    'Stable IDs preserve two identical purchases and prevent reimporting them',
    () {
      const input = 'Date;Title;Amount\n2025-02-01;Bus;30\n2025-02-01;Bus;30';
      final ids = read(input).entries.map((entry) => entry.id).toList();
      expect(ids.toSet(), hasLength(2));
      expect(read(input).entries.map((entry) => entry.id), ids);
    },
  );

  test('Monetra backup restoration excludes shared bills and strips hosted receipt links', () {
    final rows = read(csv).entries.map((entry) => entry.toMap()).toList();
    rows.first['receiptUrl'] = 'https://example.invalid/photo';
    rows.last['isSplit'] = true;
    final backup = read(
      jsonEncode({
        'profile': {'uid': 'owner'},
        'currency': 'INR',
        'expenses': rows,
      }),
    );
    expect(backup.entries.single.receiptUrl, isNull);
    expect(backup.originalIds.values.single, rows.first['id']);
    expect(backup.skipped.values.single, 1);
  });

  test('Rejects malformed CSV and unexpected exports', () {
    expect(
      () => read('Date,Description,Amount\n2025-02-01,"unterminated,20'),
      throwsFormatException,
    );
    expect(() => read('{"records":[]}'), throwsFormatException);
    expect(() => read('Title,Amount\nCoffee,20'), throwsFormatException);
  });

  test(
    'Splitwise Cost and net columns estimate only the selected personal share',
    () {
      const splitwise =
          'Date,Description,Category,Cost,Currency,Ada,Sam,Jo\n'
          '2025-08-01,Lunch,Food,90,INR,60,-30,-30\n'
          '2025-08-02,Taxi,Travel,30,INR,10,10,-20\n'
          '2025-08-03,Payment,Payment,30,INR,-30,30,0\n'
          '2025-08-04,Total balance,,,INR,0,0,0';
      expect(ExpenseImport.splitwiseColumns(splitwise), ['Ada', 'Sam', 'Jo']);
      expect(() => read(splitwise), throwsFormatException);
      for (final member in [0, 1]) {
        final result = ExpenseImport.read(
          splitwise,
          uid: 'owner',
          currency: AppCurrency.inr,
          splitwiseMember: member,
        );
        expect(result.entries.single.totalPaise, 3000);
        expect(result.entries.single.participantIds, ['owner']);
        expect(result.skipped.values, [1, 2]);
      }
      expect(
        ExpenseImport.splitwiseColumns(
          splitwise.replaceFirst('Cost', 'Amount'),
        ),
        hasLength(3),
      );
    },
  );

  test(
    'Realbyte-format CSV supports month-first dates and skips transfers',
    () {
      final result = read(
        'Date,Account,Category,Subcategory,Note,Amount,Income/Expense,Tag,Description\n'
        '11/15/2023,Cash,Food,,Lunch,125.50,Expenses,,Test\n'
        '11/16/2023,Cash,Other,,Move,200,Transfer-Out,,',
      );
      expect(result.entries.single.title, 'Lunch');
      expect(result.entries.single.createdAt, DateTime(2023, 11, 15));
      expect(result.entries.single.totalPaise, 12550);
      expect(result.skipped.values.single, 1);
    },
  );

  test('Reads a reordered Splitwise export after a preamble and handles a trailing empty column', () {
    const text =
        'sep=;\nExported from Splitwise\n'
        'Currency;Description;Date;Group;Category;Cost;Ada;Sam;\n'
        'INR;Dinner;2025-08-01;Friends;Food;150;100;-100;';
    expect(ExpenseImport.splitwiseColumns(text), ['Ada', 'Sam']);
    final result = ExpenseImport.read(
      text,
      uid: 'owner',
      currency: AppCurrency.inr,
      splitwiseMember: 0,
    );
    expect(result.entries.single.totalPaise, 5000);
  });

  test('Group costs without member columns stay out of the personal import', () {
    const text =
        'Date,Description,Category,Cost,Currency\n2025-08-01,Dinner,Food,200,INR';
    expect(
      () => read(text),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          contains('no participant columns'),
        ),
      ),
    );
  });

  test('An unrecognized personal header can be mapped without reselecting the file', () {
    const text = 'When|ignored;What was it;My share\n20/11/2025;Bus;38.50';
    expect(() => read(text), throwsA(isA<ExpenseImportColumnsRequired>()));
    final result = ExpenseImport.read(
      text,
      uid: 'owner',
      currency: AppCurrency.inr,
      columns: const ExpenseImportColumns(date: 0, title: 1, amount: 2),
    );
    expect(result.entries.single.createdAt, DateTime(2025, 11, 20));
    expect(result.entries.single.totalPaise, 3850);
  });

  test('Decodes a UTF-16LE export with a byte order mark', () {
    const input = 'Date,Title,Amount\n2025-08-01,Café,25.50';
    final decoded = decodeExpenseExport([
      0xff,
      0xfe,
      for (final unit in input.codeUnits) ...[unit & 255, unit >> 8],
    ]);
    expect(read(decoded).entries.single.title, 'Café');
  });

  testWidgets('A shared CSV with different labels opens the mapping form', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: ExpenseImportScreen(
          uid: 'owner',
          sharedText: 'When;What;Spent\n2025-08-01;Bus;20',
          onSave: (_) async => fail('Preview must not write records'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Match your columns'), findsOneWidget);
    final action = find.widgetWithText(FilledButton, 'Preview mapped columns');
    expect(tester.widget<FilledButton>(action).onPressed, isNull);
    for (final (index, label) in ['1. When', '2. What', '3. Spent'].indexed) {
      final field = find.byType(DropdownButtonFormField<int>).at(index);
      await tester.ensureVisible(field);
      await tester.pumpAndSettle();
      await tester.tap(field);
      await tester.pumpAndSettle();
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
    }
    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(find.text('Bus'), findsOneWidget);
  });

  test('Split review keeps the original bill total, skips payments and uses its own stable ID', () {
    const source =
        'Date,Description,Category,Cost,Currency,Ada,Sam\n'
        '2025-08-01,Meal,Food,80,INR,40,-40\n'
        '2025-08-02,Payment,Payment,40,INR,-40,40';
    final personal = ExpenseImport.read(
      source,
      uid: 'owner',
      currency: AppCurrency.inr,
      splitwiseMember: 0,
    );
    final review = ExpenseImport.read(
      source,
      uid: 'owner',
      currency: AppCurrency.inr,
      reviewAsSplit: true,
    );
    expect(review.entries.single.totalPaise, 8000);
    expect(personal.entries.single.totalPaise, 4000);
    expect(review.entries.single.id, isNot(personal.entries.single.id));
    expect(review.skipped['Settlements and balance totals'], 1);
  });

  test(
    'AI mappings reject out-of-range, noninteger and duplicate selections',
    () {
      final result = ExpenseImportSuggestion.fromJson({
        'date': 0,
        'title': 0,
        'amount': 99,
      }, 3);
      expect(result.date, 0);
      expect(result.title, isNull);
      expect(result.amount, isNull);
      expect(
        ExpenseImportSuggestion.fromJson({'amount': '2'}, 3).amount,
        isNull,
      );
    },
  );

  testWidgets(
    'AI sends selected labels only after confirmation and fills the mapping',
    (tester) async {
      tester.view.physicalSize = const Size(430, 960);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      List<String>? sent;
      await tester.pumpWidget(
        MaterialApp(
          home: ExpenseImportScreen(
            uid: 'owner',
            sharedText: 'When;What;Spent;private@example.invalid\n2025-08-01;Fictional snack;40;Private row',
            onSuggestColumns: (headers) async {
              sent = headers;
              return const ExpenseImportSuggestion(
                date: 0,
                title: 1,
                amount: 2,
              );
            },
            onSave: (_) async => fail('Suggestion must not write expenses'),
          ),
        ),
      );
      final suggest = find.text('Suggest columns with AI');
      await tester.ensureVisible(suggest);
      await tester.tap(suggest);
      await tester.pumpAndSettle();
      expect(sent, isNull);
      expect(find.text('Column 4 hidden'), findsOneWidget);
      await tester.tap(find.text('Suggest columns'));
      await tester.pumpAndSettle();
      expect(sent, ['When', 'What', 'Spent', '[redacted]']);
      await tester.tap(find.text('Preview mapped columns'));
      await tester.pumpAndSettle();
      expect(find.text('Fictional snack'), findsOneWidget);
    },
  );

  testWidgets(
    'A Splitwise bill opens review with the full amount and does not bulk-save',
    (tester) async {
      Expense? reviewed;
      await tester.pumpWidget(
        MaterialApp(
          home: ExpenseImportScreen(
            uid: 'owner',
            sharedText:
                'Date,Description,Category,Cost,Currency,Ada,Sam\n'
                '2025-08-01,Meal,Food,80,,40,-40',
            onReviewSplit: (row) async {
              reviewed = row;
              return true;
            },
            onSave: (_) async => fail('Split preview cannot bulk-save'),
          ),
        ),
      );
      await tester.tap(find.text('Split'));
      await tester.pumpAndSettle();
      final action = find.text('Review split');
      await tester.ensureVisible(action);
      await tester.pumpAndSettle();
      await tester.tap(action);
      await tester.pumpAndSettle();
      expect(reviewed!.totalPaise, 8000);
      expect(find.text('Reviewed'), findsOneWidget);
    },
  );

  testWidgets('Splitwise requires a column and explicit review before saving', (
    tester,
  ) async {
    var writes = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: ExpenseImportScreen(
          uid: 'owner',
          sharedText:
              'Date,Description,Category,Cost,Currency,Ada,Sam\n'
              '2025-08-01,Bus,Travel,40,,20,-20',
          onSave: (preview) async {
            writes++;
            expect(preview.entries.single.totalPaise, 2000);
            return 1;
          },
        ),
      ),
    );
    expect(find.text('Bus'), findsNothing);
    await tester.tap(find.byType(DropdownButtonFormField<int>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sam').last);
    await tester.pumpAndSettle();
    final save = find.widgetWithText(FilledButton, 'Import 1 expense');
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
    final consent = find.byType(CheckboxListTile);
    await tester.ensureVisible(consent);
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(of: consent, matching: find.byType(Checkbox)),
    );
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(writes, 1);
  });

  testWidgets(
    'Shared CSV shows a preview before writing, then confirms the total',
    (tester) async {
      var writes = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: ExpenseImportScreen(
            uid: 'owner',
            sharedText: 'Date,Title,Amount\n2025-02-01,Bus,30',
            onSave: (preview) async {
              writes++;
              expect(preview.entries.single.totalPaise, 3000);
              return 1;
            },
          ),
        ),
      );
      expect(find.text('Bus'), findsOneWidget);
      expect(writes, 0);
      await tester.tap(find.text('Import 1 expense'));
      await tester.pumpAndSettle();
      expect(writes, 1);
      expect(find.textContaining('Imported 1 expense.'), findsOneWidget);
    },
  );
}
