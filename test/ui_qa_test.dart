import 'package:expenses/models/expense.dart';
import 'package:expenses/screens/expense/add_edit_expense_screen.dart';
import 'package:expenses/screens/home/home_screen.dart';
import 'package:expenses/screens/tools/wrapped_and_calculators_sheet.dart';
import 'package:expenses/services/voice_assistant_service.dart';
import 'package:expenses/theme/app_theme.dart';
import 'package:expenses/widgets/monetra_kit.dart';
import 'package:expenses/widgets/motion_primitives.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _mount(
  WidgetTester tester,
  Widget child, {
  Size size = const Size(390, 844),
  double scale = 1,
  ThemeMode theme = ThemeMode.light,
}) async {
  tester.view.physicalSize = size * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: theme,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(scale),
          disableAnimations: true,
        ),
        child: child!,
      ),
      home: child,
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  expect(target, findsOneWidget);
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  expect(target.hitTestable(), findsOneWidget);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _quick(WidgetTester tester, String title) async {
  await _tap(tester, find.byTooltip('Quick Actions Menu'));
  if (['Weekly Wrapped', 'EMI, SIP & Tax Calculators', 'Add Recurring Bill'].contains(title)) {
    await _tap(tester, find.text('More tools'));
  }
  await _tap(tester, find.text(title));
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  for (final (size, scale, theme) in [
    (const Size(320, 568), 1.0, ThemeMode.light),
    (const Size(360, 740), 2.0, ThemeMode.dark),
    (const Size(740, 360), 1.0, ThemeMode.dark),
    (const Size(768, 1024), 1.3, ThemeMode.light),
  ]) {
    testWidgets('Dashboard and weekly story at $size, $scale×, ${theme.name}', (
      tester,
    ) async {
      final voice = VoiceAssistantService(enablePlatformAudio: false);
      addTearDown(voice.dispose);
      await _mount(
        tester,
        HomeScreen(voiceService: voice),
        size: size,
        scale: scale,
        theme: theme,
      );
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await _quick(tester, 'Weekly Wrapped');
      expect(find.byType(WeeklyWrappedSheet), findsOneWidget);
      for (var i = 1; i <= 3; i++) {
        expect(find.text('$i / 3'), findsOneWidget);
        await _tap(tester, find.text(i == 3 ? 'Done' : 'Next'));
      }
      expect(find.byType(WeeklyWrappedSheet), findsNothing);
      expect(find.byType(MonetraFloatingBottomDock), findsOneWidget);
    });
  }

  testWidgets(
    'Dock, settings, quick actions and calendar route to their own controls',
    (tester) async {
      final calls = <String>[];
      await _mount(
        tester,
        HomeScreen(
          onOpenSettings: () => calls.add('settings'),
          onOpenAiCoach: () async => calls.add('coach'),
          onOpenProPlan: () => calls.add('pro'),
          onOpenCalculators: () => calls.add('calculators'),
          onOpenItemizedSplit: () async => calls.add('itemized'),
          onVoiceEntry: () async {
            calls.add('voice');
            return null;
          },
          onParseBillImageWithSource: (source) async {
            calls.add(source.name);
            return null;
          },
        ),
        size: const Size(320, 568),
      );
      Finder dock(IconData icon) => find.descendant(
        of: find.byType(MonetraFloatingBottomDock),
        matching: find.byIcon(icon),
      );
      await _tap(tester, find.byTooltip('Account & Settings'));
      await _tap(tester, dock(Icons.auto_awesome_rounded));
      await _tap(tester, dock(Icons.menu_book_rounded));
      await _tap(tester, dock(Icons.calendar_month_rounded));
      expect(find.byType(MonetraWeekCalendarStrip), findsOneWidget);
      await _tap(tester, find.byTooltip('Next week'));
      await _tap(tester, find.byTooltip('Previous week'));
      await _tap(tester, dock(Icons.home_rounded));
      await _quick(tester, 'Quick AI & Voice Entry');
      await _quick(tester, 'Scan Receipt Photo');
      await _quick(tester, 'Itemized Bill Split');
      await _quick(tester, 'EMI, SIP & Tax Calculators');
      expect(calls, [
        'settings',
        'coach',
        'pro',
        'voice',
        'camera',
        'itemized',
        'calculators',
      ]);
      await _quick(tester, 'Add Recurring Bill');
      expect(find.text('Subscription / Bill name'), findsOneWidget);
      await _tap(tester, find.text('Save Bill'));
      expect(find.text('Enter a bill name'), findsOneWidget);
      expect(find.text('Enter a valid amount above zero'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField).first, 'Internet');
      await tester.enterText(find.byType(TextFormField).last, '399');
      await _tap(tester, find.text('Save Bill'));
      expect(find.text('Save Bill'), findsNothing);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      await _quick(tester, 'New Split Expense');
      expect(
        tester
            .widget<AddEditExpenseScreen>(find.byType(AddEditExpenseScreen))
            .initialIsSplit,
        isTrue,
      );
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    },
  );

  testWidgets(
    'Category filter can reset after filtering and cancel without changes',
    (tester) async {
      await _mount(tester, const HomeScreen(), size: const Size(768, 1024));
      final menu = find.byTooltip('Filter by category');
      await _tap(tester, menu);
      await _tap(tester, find.text('Travel'));
      expect(find.text('Recent Activity (1)'), findsOneWidget);
      await _tap(tester, menu);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Recent Activity (1)'), findsOneWidget);
      await _tap(tester, menu);
      await _tap(tester, find.text('All Categories'));
      expect(find.text('Recent Activity (3)'), findsOneWidget);
      await _tap(tester, find.byType(AvatarFanStack).first);
      expect(find.byType(AddEditExpenseScreen), findsNothing);
    },
  );

  testWidgets(
    'Budget cap gives feedback on invalid amounts and accepts cents',
    (tester) async {
      await _mount(tester, const HomeScreen());
      await _tap(tester, find.text('Budget & Stats'));
      await _tap(tester, find.text('Set cap'));
      await tester.enterText(find.byType(TextFormField), '0');
      await _tap(tester, find.text('Save Cap'));
      expect(find.text('Enter a valid amount above zero'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField), '500.75');
      await _tap(tester, find.text('Save Cap'));
      expect(find.text('Monthly Budget Cap'), findsNothing);
      await _tap(tester, find.text('Budget & Stats'));
      await _tap(tester, find.text('Set cap'));
      expect(find.text('500.75'), findsOneWidget);
    },
  );

  testWidgets('Personal editor saves once and returns to the ledger', (
    tester,
  ) async {
    final saved = <Expense>[];
    await _mount(
      tester,
      HomeScreen(onSaveExpense: (expense) async => saved.add(expense)),
    );
    await _quick(tester, 'New Personal Expense');
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), '250.50');
    await tester.enterText(fields.at(1), 'Train pass');
    await _tap(tester, find.text('Travel'));
    await _tap(tester, find.text('Save Expense'));
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.byType(AddEditExpenseScreen), findsNothing);
    expect(saved.single.title, 'Train pass');
    expect(saved.single.totalPaise, 25050);
    expect(saved.single.category, ExpenseCategory.travel);
    expect(saved.single.isSplit, isFalse);
  });

  testWidgets('All Bunny poses load and keep a square frame', (tester) async {
    await _mount(
      tester,
      Scaffold(
        body: Wrap(
          children: [
            for (final pose in BunnyMascotPose.values)
              BunnyMascotStage(pose: pose, size: 72, circular: true),
          ],
        ),
      ),
    );
    for (final pose in BunnyMascotPose.values) {
      final finder = find.image(AssetImage(pose.assetPath));
      expect(tester.getSize(finder).aspectRatio, 1);
      expect(
        tester.widget<Image>(finder).fit,
        BoxFit.contain,
      );
    }
    expect(find.byIcon(Icons.pets_rounded), findsNothing);
  });
}
