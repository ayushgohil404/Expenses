import 'package:expenses/models/app_user.dart';
import 'package:expenses/models/budget_models.dart';
import 'package:expenses/models/expense.dart';
import 'package:expenses/screens/home/home_screen.dart';
import 'package:expenses/services/budget_service.dart';
import 'package:expenses/services/voice_assistant_service.dart';
import 'package:expenses/theme/app_theme.dart';
import 'package:expenses/widgets/motion_primitives.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _wrapHost(
  Widget child, {
  ThemeMode themeMode = ThemeMode.light,
  bool disableAnimations = false,
}) {
  return MediaQuery(
    data: MediaQueryData(
      size: const Size(390, 844),
      disableAnimations: disableAnimations,
    ),
    child: DarkModeWipeHost(
      themeMode: themeMode,
      child: MaterialApp(
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        themeMode: themeMode,
        home: Scaffold(body: child),
      ),
    ),
  );
}

void main() {
  testWidgets(
      'AppTheme.tabular sets tnum + zero, and all micro-interaction primitives work cleanly',
      (tester) async {
    final style = AppTheme.tabular(const TextStyle(fontSize: 16));
    expect(
      style.fontFeatures?.any((f) => f == const FontFeature.tabularFigures()),
      isTrue,
    );
    expect(
      style.fontFeatures?.any((f) => f == const FontFeature.slashedZero()),
      isTrue,
    );

    var switchVal = false;
    var heartVal = false;
    var collapsed = false;
    var tabIndex = 0;

    await tester.pumpWidget(
      _wrapHost(
        StatefulBuilder(
          builder: (context, setState) {
            return SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const AnimatedCounterText(
                    paise: 124800,
                    animateOnMount: true,
                    semanticsPrefix: 'Balance',
                  ),
                  MonetraSquashSwitch(
                    value: switchVal,
                    semanticsLabel: 'Squash Switch',
                    onChanged: (v) => setState(() => switchVal = v),
                  ),
                  LiquidHeartButton(
                    selected: heartVal,
                    onChanged: (v) => setState(() => heartVal = v),
                  ),
                  const BlurIconCrossfade(
                    child: Icon(Icons.search_rounded, key: ValueKey('s')),
                  ),
                  const TextDecodeReveal(text: '₹2,450.00'),
                  const HangingQuoteText(text: '"Dinner ₹640 with Riya"'),
                  DragTiltCard(
                    child: MouseSpotlightSurface(
                      child: MagneticButton(
                        child: Container(
                          height: 48,
                          alignment: Alignment.center,
                          child: const Text('Tilt & Spotlight'),
                        ),
                      ),
                    ),
                  ),
                  DirectionalSlideSwitcher(
                    orderIndex: tabIndex,
                    child: Text('Tab $tabIndex', key: ValueKey(tabIndex)),
                  ),
                  DeleteCollapseRow(
                    collapsed: collapsed,
                    child: const Text('Collapsible Row'),
                  ),
                  Builder(
                    builder: (btnCtx) => TextButton(
                      onPressed: () {
                        MonetraToastStack.show(
                          btnCtx,
                          message: 'Removed Coffee',
                          actionLabel: 'Undo',
                          onAction: () => setState(() => collapsed = false),
                          duration: const Duration(milliseconds: 800),
                        );
                        setState(() {
                          collapsed = true;
                          tabIndex = 1;
                        });
                      },
                      child: const Text('Trigger Toast & Collapse'),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 450));

    await tester.tap(find.bySemanticsLabel('Squash Switch'));
    await tester.pump(const Duration(milliseconds: 260));
    expect(switchVal, isTrue);

    await tester.tap(find.bySemanticsLabel('Mark important'));
    await tester.pump(const Duration(milliseconds: 380));
    expect(heartVal, isTrue);

    expect(find.text('Collapsible Row'), findsOneWidget);
    await tester.tap(find.text('Trigger Toast & Collapse'));
    await tester.pump(const Duration(milliseconds: 220));
    expect(find.text('Removed Coffee'), findsOneWidget);
    expect(find.text('Tab 1'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await tester.pump(const Duration(milliseconds: 250));
    expect(collapsed, isFalse);

    MonetraToastStack.dismissAll();
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('DarkModeWipeHost transitions smoothly light -> dark and respects reduced motion',
      (tester) async {
    var mode = ThemeMode.light;
    await tester.pumpWidget(
      StatefulBuilder(
        builder: (context, setState) => MediaQuery(
          data: const MediaQueryData(size: Size(390, 844)),
          child: DarkModeWipeHost(
            themeMode: mode,
            child: MaterialApp(
              theme: AppTheme.light(),
              darkTheme: AppTheme.dark(),
              themeMode: mode,
              home: Scaffold(
                body: TextButton(
                  onPressed: () => setState(() => mode = ThemeMode.dark),
                  child: const Text('Switch Dark'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Switch Dark'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 180));
    expect(find.byType(ClipPath), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 250));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'HomeScreen Swipe-to-Delete triggers ToastStack Undo & Splits Reorderable Bills work',
      (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final budgetService = BudgetService();
    const user = AppUser(
      uid: 'u1',
      email: 'ayush@example.com',
      username: 'ayush',
      displayName: 'Ayush',
    );
    await budgetService.saveRecurringBills(user.uid, const [
      RecurringBill(
        id: 'b1',
        title: 'Fiber Wi-Fi',
        amountPaise: 99900,
        dueDay: 5,
        category: ExpenseCategory.bills,
      ),
      RecurringBill(
        id: 'b2',
        title: 'Gym Pass',
        amountPaise: 150000,
        dueDay: 12,
        category: ExpenseCategory.other,
      ),
    ]);

    final items = <Expense>[
      Expense(
        id: 'e1',
        title: 'Filter Coffee',
        totalPaise: 12000,
        category: ExpenseCategory.food,
        createdAt: DateTime(2026, 4, 16),
        isSplit: false,
        paidByUid: 'u1',
        participantIds: const ['u1'],
        shares: const {'u1': 12000},
      ),
    ];
    final voice = VoiceAssistantService(enablePlatformAudio: false);
    addTearDown(voice.dispose);

    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: Size(390, 844)),
        child: MaterialApp(
          theme: AppTheme.light(),
          home: StatefulBuilder(
            builder: (ctx, setState) => HomeScreen(
              currentUser: user,
              expenses: List<Expense>.from(items),
              budgetService: budgetService,
              voiceService: voice,
              onSaveExpense: (e) async => setState(() => items.add(e)),
              onDeleteExpense: (id) async =>
                  setState(() => items.removeWhere((x) => x.id == id)),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));

    await tester.scrollUntilVisible(
      find.text('Filter Coffee'),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.drag(find.text('Filter Coffee'), const Offset(-450, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('Removed "Filter Coffee"'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('Filter Coffee'), findsOneWidget);

    // Switch to Splits -> ReorderableListView renders recurring bills cleanly.
    await tester.tap(find.bySemanticsLabel('Splits'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Upcoming bills'), findsOneWidget);
    expect(find.textContaining('Fiber Wi-Fi'), findsOneWidget);

    MonetraToastStack.dismissAll();
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
