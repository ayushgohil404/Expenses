import 'package:expenses/models/app_user.dart';
import 'package:expenses/models/expense.dart';
import 'package:expenses/services/ledger_summary.dart';
import 'package:expenses/screens/settings/sharing_controls.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const partner = AppUser(
    uid: 'b',
    email: 'partner@example.invalid',
    displayName: 'Sam',
  );
  final bill = Expense(
    id: 'cafe',
    title: 'Cafe',
    totalPaise: 20000,
    category: ExpenseCategory.food,
    createdAt: DateTime(2026, 12, 31),
    isSplit: true,
    paidByUid: 'a',
    participantIds: const ['a', 'b'],
    shares: const {'a': 12000, 'b': 8000},
  );
  test(
    'Historical totals exclude settlements and distinguish year boundaries',
    () {
      final summary = LedgerSummary(
        'a',
        [
          bill,
          bill.copyWith(
            id: 'settled',
            isSettlement: true,
            paidByUid: 'b',
            totalPaise: 8000,
            shares: {'a': 8000, 'b': 0},
            createdAt: DateTime(2027, 1, 1),
          ),
        ],
        [partner],
        asOf: DateTime(2027, 1, 1),
      );
      expect(summary.answer('Food last month'), contains('120.00'));
      expect(summary.answer('Food yesterday'), contains('120.00'));
      expect(summary.answer('Food this month'), contains('No matching'));
      expect(summary.answer('Who owes me?'), contains('No matching'));
      expect(
        summary.answer('Should I save more?'),
        contains('past expenses only'),
      );
    },
  );
  testWidgets(
    'Reporting sends just a record reference and blocking hides that bill',
    (tester) async {
      Set<String> blocked = {};
      final reports = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: SharingControls(
            uid: 'a',
            people: const [partner],
            bills: [bill],
            blocked: blocked,
            save: (next) async {
              blocked = next;
            },
            report: (kind, id, reason) async {
              reports.add('$kind $id $reason');
            },
          ),
        ),
      );
      Future<void> press(Finder target) async {
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await press(find.byTooltip('Report bill'));
      await press(find.text('Harassment'));
      expect(reports, ['bill cafe Harassment']);
      await press(find.byTooltip('Partner options'));
      await press(find.text('Block'));
      await press(find.text('Block'));
      expect(blocked, {'b'});
      expect(find.text('Cafe'), findsNothing);
      await press(find.byTooltip('Partner options'));
      await press(find.text('Unblock'));
      await press(find.text('Unblock'));
      expect(blocked, isEmpty);
      expect(find.text('Cafe'), findsOneWidget);
    },
  );
}
