import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:expenses/main.dart';
import 'package:expenses/models/app_user.dart';
import 'package:expenses/models/expense.dart';
import 'package:expenses/models/subscription_plan.dart';
import 'package:expenses/screens/auth/login_screen.dart';
import 'package:expenses/screens/auth/username_setup_screen.dart';
import 'package:expenses/screens/billing/pro_plan_screen.dart';
import 'package:expenses/screens/billing/upi_checkout_sheet.dart';
import 'package:expenses/screens/expense/add_edit_expense_screen.dart';
import 'package:expenses/screens/expense/ai_coach_sheet.dart';
import 'package:expenses/screens/expense/ai_quick_entry_sheet.dart';
import 'package:expenses/screens/expense/itemized_bill_sheet.dart';
import 'package:expenses/screens/home/home_screen.dart';
import 'package:expenses/screens/onboarding/onboarding_guide_screen.dart';
import 'package:expenses/screens/settings/settings_screen.dart';
import 'package:expenses/screens/split/friend_picker_sheet.dart';
import 'package:expenses/services/ai_expense_service.dart';
import 'package:expenses/services/auth_service.dart';
import 'package:expenses/services/rate_limit_service.dart';
import 'package:expenses/services/service_health_service.dart';
import 'package:expenses/services/upi_payment_service.dart';
import 'package:expenses/services/voice_assistant_service.dart';
import 'package:expenses/theme/app_theme.dart';
import 'package:expenses/widgets/expense_tile.dart';
import 'package:expenses/widgets/monetra_kit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

class _FakeFirestore extends Fake implements FirebaseFirestore {}

class _FakeHttpClient extends Fake implements http.Client {
  @override
  void close() {}
}

class _TestUpiService extends UpiPaymentService {
  _TestUpiService()
      : super(
          firestore: _FakeFirestore(),
          defaultPayeeVpa: 'merchant@okicici',
          defaultPayeeName: 'Expense Tracker Pro',
        );

  @override
  Stream<List<PaymentOrder>> watchOrdersForUser(String uid) =>
      Stream.value(const []);

  @override
  Future<UpiReceiverConfig> resolveReceiverConfig() async =>
      const UpiReceiverConfig(
        payeeVpa: 'merchant@okicici',
        payeeName: 'Expense Tracker Pro',
      );

  @override
  Future<PaymentOrder> createPaymentOrder({
    required String uid,
    required PlanOffer offer,
    required UpiReceiverConfig receiver,
  }) async {
    return PaymentOrder(
      orderId: 'EXP2026TEST001',
      uid: uid,
      planId: offer.id,
      cycle: offer.cycle,
      amountPaise: offer.pricePaise,
      payeeVpa: receiver.payeeVpa,
      payeeName: receiver.payeeName,
      transactionNote: '${offer.title} (EXP2026TEST001)',
      status: PaymentOrderStatus.pending,
      createdAt: DateTime(2026, 12, 29),
    );
  }
}

class _TestAiCoachService extends AiExpenseService {
  _TestAiCoachService()
      : super(apiKey: 'test-key', httpClient: _FakeHttpClient());

  @override
  Future<AiSpendingInsights> generateSpendingInsights({
    required AppUser currentUser,
    required List<Expense> expenses,
    required List<AppUser> friends,
  }) async {
    return AiSpendingInsights(
      headline: 'You spent ₹520.00 across 3 entries this month.',
      topCategorySummary: 'Food leads at ₹270.00 (52% of your share).',
      splitSummary: 'Rahul owes you ₹250.00; you owe Priya ₹150.00.',
      tips: const [
        'Settle Rahul and Priya balances via UPI to keep your ledger clean.',
      ],
      generatedAt: DateTime(2026, 12, 29),
    );
  }

  @override
  Future<String> askFinancialCoach({
    required String question,
    required AppUser currentUser,
    required List<Expense> expenses,
    required List<AppUser> friends,
  }) async {
    return 'Rahul currently owes you ₹250.00 from Airport Cab.';
  }
}

class _TestRateLimitService extends RateLimitService {
  @override
  Future<RateLimitStatus> peekStatus({
    required String uid,
    required RateLimitedAction action,
    required bool isPro,
  }) async {
    return RateLimitStatus(
      action: action,
      allowed: true,
      usedToday: 1,
      dailyLimit: isPro ? 50 : 3,
      remainingToday: isPro ? 49 : 2,
    );
  }
}

Widget _wrapTestApp(
  Widget child, {
  ThemeMode themeMode = ThemeMode.light,
  double textScale = 1.0,
  Size size = const Size(390, 844),
  bool disableAnimations = false,
}) {
  return MediaQuery(
    data: MediaQueryData(
      size: size,
      textScaler: TextScaler.linear(textScale),
      disableAnimations: disableAnimations,
    ),
    child: MaterialApp(
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: themeMode,
      home: child,
    ),
  );
}

Future<void> _verifyA11yGuidelines(
  WidgetTester tester, {
  bool checkContrast = true,
}) async {
  final handle = tester.ensureSemantics();
  try {
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    if (checkContrast) {
      await expectLater(tester, meetsGuideline(textContrastGuideline));
    }
  } finally {
    handle.dispose();
  }
}

void _expectNoForbiddenFeeCopy() {
  expect(find.textContaining('0%'), findsNothing);
  expect(
    find.textContaining(RegExp(r'zero-?fee', caseSensitive: false)),
    findsNothing,
  );
  expect(find.textContaining('MDR'), findsNothing);
}

void main() {
  const testUser = AppUser(
    uid: 'u_me',
    email: 'ayush@example.com',
    username: 'ayush',
    displayName: 'Ayush',
    friendUids: ['u_rahul', 'u_priya'],
  );

  const testFriends = [
    AppUser(
      uid: 'u_rahul',
      email: 'rahul@example.com',
      username: 'rahul',
      displayName: 'Rahul',
    ),
    AppUser(
      uid: 'u_priya',
      email: 'priya@example.com',
      username: 'priya',
      displayName: 'Priya',
      upiId: 'priya@okaxis',
    ),
  ];

  final sampleExpenses = [
    Expense(
      id: 'exp_1',
      title: 'Canteen Lunch',
      totalPaise: 12000,
      category: ExpenseCategory.food,
      createdAt: DateTime(2026, 2, 14),
      isSplit: false,
      paidByUid: 'u_me',
      participantIds: const ['u_me'],
      shares: const {'u_me': 12000},
    ),
    Expense(
      id: 'exp_2',
      title: 'Airport Cab',
      totalPaise: 50000,
      category: ExpenseCategory.travel,
      createdAt: DateTime(2026, 2, 15),
      isSplit: true,
      paidByUid: 'u_me',
      splitMode: SplitMode.parts,
      participantIds: const ['u_me', 'u_rahul'],
      shares: const {'u_me': 25000, 'u_rahul': 25000},
    ),
    Expense(
      id: 'exp_3',
      title: 'Dinner',
      totalPaise: 30000,
      category: ExpenseCategory.food,
      createdAt: DateTime(2026, 2, 16),
      isSplit: true,
      paidByUid: 'u_priya',
      splitMode: SplitMode.parts,
      participantIds: const ['u_me', 'u_priya'],
      shares: const {'u_me': 15000, 'u_priya': 15000},
    ),
  ];

  testWidgets('ExpenseTrackerApp handles Firebase init error safely',
      (WidgetTester tester) async {
    final voice = VoiceAssistantService(enablePlatformAudio: false);
    addTearDown(voice.dispose);

    await tester.pumpWidget(
      ExpenseTrackerApp(
        firebaseInitError: Exception('Firebase unconfigured'),
        voiceService: voice,
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    expect(
      find.textContaining('App startup configuration error'),
      findsOneWidget,
    );
  });

  testWidgets('LoginScreen hides AuthCancelledException and renders real errors',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var shouldThrowCancel = true;
    final voice = VoiceAssistantService(enablePlatformAudio: false);
    addTearDown(voice.dispose);

    await tester.pumpWidget(
      _wrapTestApp(
        LoginScreen(
          voiceService: voice,
          onGoogleSignIn: () async {
            if (shouldThrowCancel) {
              throw const AuthCancelledException();
            }
            throw Exception('Network unavailable');
          },
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 450));

    expect(find.text('All your expenses &\nsplits in one place'), findsOneWidget);
    expect(find.text('Continue with Google'), findsOneWidget);
    await _verifyA11yGuidelines(tester);

    // Tap sign-in with cancellation -> no red error banner shown.
    await tester.ensureVisible(find.text('Continue with Google'));
    await tester.tap(find.text('Continue with Google'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byIcon(Icons.error_outline), findsNothing);

    // Tap sign-in with real network error -> accessible banner appears.
    shouldThrowCancel = false;
    await tester.ensureVisible(find.text('Continue with Google'));
    await tester.tap(find.text('Continue with Google'));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('Network unavailable'), findsOneWidget);
  });

  testWidgets('LoginScreen supports dark mode and 2.0x text scaling without overflow',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      _wrapTestApp(
        LoginScreen(onGoogleSignIn: () async {}),
        themeMode: ThemeMode.dark,
        textScale: 2.0,
        size: const Size(360, 740),
      ),
    );
    await tester.pump(const Duration(milliseconds: 450));
    expect(tester.takeException(), isNull);
    await _verifyA11yGuidelines(tester);
  });

  testWidgets('UsernameSetupScreen validates handle and checks availability',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    String? claimedHandle;
    final voice = VoiceAssistantService(enablePlatformAudio: false);
    addTearDown(voice.dispose);

    await tester.pumpWidget(
      _wrapTestApp(
        UsernameSetupScreen(
          user: const AppUser(
            uid: 'u1',
            email: 'new@example.com',
            displayName: 'New User',
          ),
          voiceService: voice,
          onCheckAvailability: (u) async => u == 'ayush_new',
          onClaimUsername: (u) async {
            claimedHandle = u;
          },
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 450));
    await _verifyA11yGuidelines(tester);

    await tester.enterText(find.byType(TextFormField), 'ayush_new');
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Friends will see you as: @ayush_new'), findsOneWidget);

    await tester.ensureVisible(find.byTooltip('Check availability'));
    await tester.tap(find.byTooltip('Check availability'));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('@ayush_new is available!'), findsOneWidget);

    await tester.ensureVisible(find.text('Lock Handle & Continue'));
    await tester.tap(find.text('Lock Handle & Continue'));
    await tester.pump(const Duration(milliseconds: 250));
    expect(claimedHandle, 'ayush_new');
    await tester.pump(const Duration(milliseconds: 2000));
  });

  testWidgets('OnboardingGuideScreen navigates 4 animated slides and completes',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    bool? completedReminder;
    final voice = VoiceAssistantService(enablePlatformAudio: false);
    addTearDown(voice.dispose);

    await tester.pumpWidget(
      _wrapTestApp(
        OnboardingGuideScreen(
          user: testUser,
          voiceService: voice,
          onComplete: ({required bool enableDailyReminder}) async {
            completedReminder = enableDailyReminder;
          },
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('All expenses, effortlessly tracked'), findsOneWidget);
    expect(find.text('Listen again'), findsOneWidget);
    await _verifyA11yGuidelines(tester);

    await tester.ensureVisible(find.text('Next'));
    await tester.tap(find.text('Next'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Voice & AI bill scanning'), findsOneWidget);
    await _verifyA11yGuidelines(tester);

    await tester.ensureVisible(find.text('Next'));
    await tester.tap(find.text('Next'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Calendar splits & instant settle'), findsOneWidget);
    await _verifyA11yGuidelines(tester);

    await tester.ensureVisible(find.text('Next'));
    await tester.tap(find.text('Next'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Go further with Monetra Pro'), findsOneWidget);
    expect(find.text('Daily 9:00 PM Reminder'), findsOneWidget);
    expect(find.byType(SwitchListTile), findsOneWidget);
    expect(find.text('Finish & Open Dashboard'), findsOneWidget);
    _expectNoForbiddenFeeCopy();
    await _verifyA11yGuidelines(tester);

    await tester.ensureVisible(find.text('Listen again'));
    await tester.tap(find.text('Listen again'));
    await tester.pump(const Duration(milliseconds: 50));

    await tester.ensureVisible(find.text('Finish & Open Dashboard'));
    await tester.tap(find.text('Finish & Open Dashboard'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(completedReminder, isTrue);
  });

  testWidgets('HomeScreen renders Monetra dashboard, Splits calendar, friend balances & 2.0x scale',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final voice = VoiceAssistantService(enablePlatformAudio: false);
    addTearDown(voice.dispose);

    await tester.pumpWidget(
      _wrapTestApp(
        HomeScreen(
          currentUser: testUser,
          availableFriends: testFriends,
          expenses: sampleExpenses,
          voiceService: voice,
          onOpenAiCoach: () async {},
          onOpenSettings: () {},
          onOpenItemizedSplit: () async {},
          onLaunchSettleUpi: (_, _) async {},
        ),
        textScale: 2.0,
        size: const Size(360, 740),
      ),
    );
    await tester.pump(const Duration(milliseconds: 650));

    expect(tester.takeException(), isNull);
    expect(find.byType(MonetraBarChart), findsOneWidget);
    expect(find.text('View AI insights'), findsOneWidget);
    expect(find.text('Your Total Spend'), findsOneWidget);
    expect(find.text('Upgrade to Monetra Pro'), findsOneWidget);
    expect(find.byType(MonetraFloatingBottomDock), findsOneWidget);

    // Scroll down to reveal ExpenseTile items in SliverList at 2.0x text scale.
    await tester.scrollUntilVisible(
      find.byType(ExpenseTile),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.takeException(), isNull);
    expect(find.byType(ExpenseTile), findsWidgets);

    // Verify typo fixes in ExpenseTile.
    expect(find.textContaining('From Split'), findsWidgets);
    expect(find.textContaining('Feb'), findsWidgets);
    expect(find.textContaining('Fen'), findsNothing);
    expect(find.textContaining('Form Split'), findsNothing);

    // Switch to Splits tab via MonetraFloatingBottomDock -> check calendar & friend balances.
    await tester.tap(find.byIcon(Icons.calendar_month_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    expect(tester.takeException(), isNull);
    expect(find.byType(MonetraWeekCalendarStrip), findsOneWidget);
    expect(find.text('Splits & Ledger'), findsOneWidget);
    expect(find.textContaining('Friend Balances'), findsOneWidget);
    expect(find.text('Settle Up'), findsWidgets);
    expect(find.text('Pay via UPI'), findsWidgets);

    // Tap a calendar day so the "All days" filter pill also lays out at 2.0x scale.
    await tester.tap(find.text('16').first);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('All days'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('HomeScreen supports reduced motion (disableAnimations) without RenderAnimatedSize crash',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final voice = VoiceAssistantService(enablePlatformAudio: false);
    addTearDown(voice.dispose);

    await tester.pumpWidget(
      _wrapTestApp(
        HomeScreen(
          currentUser: testUser,
          availableFriends: testFriends,
          expenses: sampleExpenses,
          voiceService: voice,
          onLaunchSettleUpi: (_, _) async {},
        ),
        size: const Size(360, 740),
        disableAnimations: true,
      ),
    );
    await tester.pumpAndSettle();

    // Toggle search bar (SafeAnimatedSize) under reduced motion.
    await tester.tap(find.byTooltip('Search expenses'));
    await tester.pumpAndSettle();
    expect(find.text('Search by title, category, or friend...'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Switch to Splits tab and toggle Friend Balances accordion (SafeAnimatedSize).
    await tester.tap(find.bySemanticsLabel('Splits'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Friend Balances'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('HomeScreen Budget & Stats sheet and AI Batch Add All work cleanly',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final savedBatch = <Expense>[];
    final voice = VoiceAssistantService(enablePlatformAudio: false);
    addTearDown(voice.dispose);

    await tester.pumpWidget(
      _wrapTestApp(
        HomeScreen(
          currentUser: testUser,
          availableFriends: testFriends,
          expenses: sampleExpenses,
          voiceService: voice,
          onSaveExpense: (e) async => savedBatch.add(e),
          onParseMultipleSentences: (_) async => const [
            ExpenseDraft(
              title: 'Chai',
              totalPaise: 3000,
              category: ExpenseCategory.food,
              isSplit: false,
            ),
            ExpenseDraft(
              title: 'Metro Card',
              totalPaise: 20000,
              category: ExpenseCategory.travel,
              isSplit: false,
            ),
          ],
        ),
        size: const Size(390, 844),
        disableAnimations: true,
      ),
    );
    await tester.pumpAndSettle();

    // Open Budget & Stats sheet from decluttered Obsidian shelf.
    await tester.ensureVisible(find.text('Budget & Stats'));
    await tester.tap(find.text('Budget & Stats'));
    await tester.pumpAndSettle();
    expect(find.text('Budget & Category Report'), findsOneWidget);
    expect(find.text('Safe to spend today'), findsOneWidget);
    expect(tester.takeException(), isNull);

    Navigator.of(tester.element(find.text('Budget & Category Report'))).pop();
    await tester.pumpAndSettle();

    // Open AI & Voice -> parse multiple -> tap Add All (2) -> saves both.
    await tester.ensureVisible(find.text('AI & Voice'));
    await tester.tap(find.text('AI & Voice'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'Chai 30 and Metro 200');
    await tester.pump();
    await tester.ensureVisible(find.text('Parse Expense'));
    await tester.tap(find.text('Parse Expense'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Add All (2)'));
    await tester.tap(find.text('Add All (2)'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 2200));

    expect(savedBatch.length, 2);
    expect(savedBatch.map((e) => e.title), ['Chai', 'Metro Card']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('AddEditExpenseScreen syncs SplitInputsSection controllers & preserves form on error',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      _wrapTestApp(
        AddEditExpenseScreen(
          currentUser: testUser,
          availableFriends: testFriends,
          initialIsSplit: true,
          onPickFriend: (_, _) async => testFriends.first,
          onSaveExpense: (_) async {
            throw Exception('Firestore offline');
          },
        ),
        textScale: 2.0,
        size: const Size(360, 740),
        disableAnimations: true,
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField).at(1), 'Team Lunch');
    await tester.enterText(find.byType(TextFormField).at(0), '300');
    await tester.pump();

    // Switch split mode to percentage (%) and add a friend -> verify controller text updates cleanly.
    final pctFinder = find.text('%');
    await tester.scrollUntilVisible(
      pctFinder,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(pctFinder);
    await tester.pumpAndSettle();
    await tester.tap(pctFinder);
    await tester.pumpAndSettle();

    final addFriendFinder = find.text('Add Friend');
    await tester.scrollUntilVisible(
      addFriendFinder,
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(addFriendFinder);
    await tester.pumpAndSettle();
    await tester.tap(addFriendFinder);
    await tester.pumpAndSettle();

    // Both participants should have '50' in their text fields (no stale '100' left behind).
    expect(find.widgetWithText(TextField, '50'), findsNWidgets(2));

    // Tap Save Expense button -> Firestore error keeps user on screen with entered title intact!
    final saveButton = find.widgetWithText(FilledButton, 'Save Expense');
    await tester.scrollUntilVisible(
      saveButton,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(saveButton);
    await tester.pumpAndSettle();
    await tester.tap(saveButton);
    await tester.pumpAndSettle();

    expect(find.text('Firestore offline'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Team Lunch'),
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('Team Lunch'));
    await tester.pumpAndSettle();
    expect(find.text('Team Lunch'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('AiQuickEntrySheet handles voice button, Pro CTA, batch ListTile parsing & reduced motion',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final voice = VoiceAssistantService(enablePlatformAudio: false);
    addTearDown(voice.dispose);

    await tester.pumpWidget(
      _wrapTestApp(
        Scaffold(
          body: AiQuickEntrySheet(
            voiceService: voice,
            isProUser: false,
            onPeekQuota: (_) async => const RateLimitStatus(
              action: RateLimitedAction.aiTextParse,
              allowed: true,
              usedToday: 0,
              dailyLimit: 8,
              remainingToday: 8,
            ),
            onParseMultipleSentences: (text) async => const [
              ExpenseDraft(
                title: 'Coffee',
                totalPaise: 4000,
                category: ExpenseCategory.food,
                isSplit: false,
              ),
              ExpenseDraft(
                title: 'Auto Ride',
                totalPaise: 9000,
                category: ExpenseCategory.travel,
                isSplit: false,
              ),
            ],
          ),
        ),
        size: const Size(390, 844),
        disableAnimations: true,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Quick AI Entry'), findsOneWidget);
    expect(find.text('Start Speaking'), findsOneWidget);
    expect(find.text('8/8 left'), findsOneWidget);
    expect(find.text('Need 100 AI scans/day?'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.enterText(
      find.byType(TextField),
      'Coffee 40 and Auto 90',
    );
    await tester.pump();

    await tester.ensureVisible(find.text('Parse Expense'));
    await tester.tap(find.text('Parse Expense'));
    await tester.pumpAndSettle();

    // Multi-expense batch ListTile items must render cleanly inside Material.
    expect(
      find.text('Found 2 expenses — tap one to review'),
      findsOneWidget,
    );
    expect(find.text('Coffee'), findsOneWidget);
    expect(find.text('Auto Ride'), findsOneWidget);
    expect(find.text('Add All (2)'), findsOneWidget);
    expect(find.byType(ListTile), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('AiQuickEntrySheet renders at 360x740 with 2.0x text scale without overflow',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final voice = VoiceAssistantService(enablePlatformAudio: false);
    addTearDown(voice.dispose);

    await tester.pumpWidget(
      _wrapTestApp(
        Scaffold(
          body: AiQuickEntrySheet(
            voiceService: voice,
            isProUser: false,
            onPeekQuota: (_) async => const RateLimitStatus(
              action: RateLimitedAction.aiTextParse,
              allowed: true,
              usedToday: 0,
              dailyLimit: 8,
              remainingToday: 8,
            ),
          ),
        ),
        textScale: 2.0,
        size: const Size(360, 740),
        disableAnimations: true,
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('AiCoachScreen renders voice coach, insights, ledger Q&A & reduced motion',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final voice = VoiceAssistantService(enablePlatformAudio: false);
    addTearDown(voice.dispose);
    final ai = _TestAiCoachService();
    final rateLimits = _TestRateLimitService();

    await tester.pumpWidget(
      _wrapTestApp(
        AiCoachScreen(
          currentUser: testUser,
          expenses: sampleExpenses,
          friends: testFriends,
          aiService: ai,
          rateLimitService: rateLimits,
          voiceService: voice,
          onOpenProPlan: () {},
        ),
        size: const Size(390, 844),
        disableAnimations: true,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('AI Spending Coach'), findsOneWidget);
    expect(find.text('Spending Snapshot'), findsOneWidget);
    expect(find.byTooltip('Ask by voice'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Analyze My Spending -> insights populate cleanly under reduced motion.
    await tester.ensureVisible(find.text('Analyze My Spending'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Analyze My Spending'));
    await tester.pumpAndSettle();

    expect(
      find.text('You spent ₹520.00 across 3 entries this month.'),
      findsWidgets,
    );
    expect(find.text('Refresh Insights'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Tap quick question pill -> Q&A bubbles appear cleanly.
    const quickQ = 'Who owes me money right now?';
    await tester.scrollUntilVisible(
      find.text(quickQ),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text(quickQ));
    await tester.pumpAndSettle();
    await tester.tap(find.text(quickQ));
    await tester.pumpAndSettle();

    expect(
      find.text('Rahul currently owes you ₹250.00 from Airport Cab.'),
      findsWidgets,
    );
    expect(find.text('Bunny Coach'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Unlock 50 AI Coach answers/day'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('Unlock 50 AI Coach answers/day'));
    await tester.pumpAndSettle();
    expect(find.text('Unlock 50 AI Coach answers/day'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('AiCoachScreen renders at 360x740 with 2.0x text scale without overflow',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final voice = VoiceAssistantService(enablePlatformAudio: false);
    addTearDown(voice.dispose);
    final ai = _TestAiCoachService();
    final rateLimits = _TestRateLimitService();

    await tester.pumpWidget(
      _wrapTestApp(
        AiCoachScreen(
          currentUser: testUser,
          expenses: sampleExpenses,
          friends: testFriends,
          aiService: ai,
          rateLimitService: rateLimits,
          voiceService: voice,
          onOpenProPlan: () {},
        ),
        textScale: 2.0,
        size: const Size(360, 740),
        disableAnimations: true,
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('ItemizedBillSplitScreen and FriendPickerSheet support 2.0x scale and reduced motion',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      _wrapTestApp(
        ItemizedBillSplitScreen(
          currentUser: testUser,
          availableFriends: testFriends,
          onPickFriend: (_, _) async => testFriends.first,
          onScanItemized: (_) async => const ItemizedBillDraft(
            merchantTitle: 'Aroma Cafe',
            category: ExpenseCategory.food,
            items: [
              BillLineItem(
                id: 'item_1',
                name: 'Masala Dosa',
                quantity: 2,
                totalPaise: 24000,
              ),
            ],
            taxAndFeesPaise: 1200,
            discountPaise: 0,
            grandTotalPaise: 25200,
          ),
        ),
        textScale: 2.0,
        size: const Size(360, 740),
        disableAnimations: true,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Camera'));
    await tester.pumpAndSettle();
    expect(find.text('Aroma Cafe'), findsOneWidget);
    expect(find.textContaining('Masala Dosa'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(
      _wrapTestApp(
        Scaffold(
          body: FriendPickerSheet(
            currentUser: testUser,
            friends: testFriends,
            onFindByEmail: (_) async => const AppUser(
              uid: 'u_stranger',
              email: 'neha@example.com',
              username: 'neha',
              displayName: 'Neha',
            ),
          ),
        ),
        textScale: 2.0,
        size: const Size(360, 740),
        disableAnimations: true,
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '@neha');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Find "@neha"'));
    await tester.tap(find.text('Find "@neha"'));
    await tester.pumpAndSettle();
    expect(find.text('Found Account'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ProPlanScreen and UpiCheckoutSheet render QR & validate UTR',
      (WidgetTester tester) async {
    final upi = _TestUpiService();
    final ai = AiExpenseService(apiKey: '', httpClient: _FakeHttpClient());
    final voice = VoiceAssistantService(enablePlatformAudio: false);
    addTearDown(voice.dispose);

    await tester.pumpWidget(
      _wrapTestApp(
        ProPlanScreen(
          currentUser: testUser,
          upiPaymentService: upi,
          aiService: ai,
          voiceService: voice,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    await _verifyA11yGuidelines(tester);

    expect(find.text('Monetra Pro'), findsOneWidget);
    expect(find.text('Monthly'), findsOneWidget);
    expect(find.text('Annual'), findsOneWidget);
    expect(find.text('Lifetime'), findsOneWidget);
    expect(find.text('Pro Monthly'), findsOneWidget);
    expect(find.text('Pro Annual'), findsOneWidget);
    expect(find.text('Pro Lifetime Pass'), findsOneWidget);
    expect(find.text('₹399.00'), findsOneWidget);
    _expectNoForbiddenFeeCopy();

    await tester.pumpWidget(
      _wrapTestApp(
        Scaffold(
          body: UpiCheckoutSheet(
            currentUser: testUser,
            offer: PlanOffer.byCycle(ProBillingCycle.monthly),
            upiService: upi,
            aiService: ai,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Instant UPI Checkout'), findsOneWidget);
    expect(find.textContaining('Pay to: merchant@okicici'), findsOneWidget);
    _expectNoForbiddenFeeCopy();
  });

  testWidgets('SettingsScreen runs live health diagnostics and meets a11y guidelines',
      (WidgetTester tester) async {
    var healthCalled = false;

    await tester.pumpWidget(
      _wrapTestApp(
        SettingsScreen(
          currentUser: testUser,
          currentThemeMode: ThemeMode.system,
          onThemeModeChanged: (_) {},
          reminderEnabled: true,
          reminderTime: const TimeOfDay(hour: 21, minute: 0),
          onReminderChanged: (_, _) async {},
          onUpdateProfile: (_, _) async {},
          onLoadRateLimits: () async => [
            const RateLimitStatus(
              action: RateLimitedAction.aiTextParse,
              allowed: true,
              usedToday: 2,
              dailyLimit: 8,
              remainingToday: 6,
            ),
          ],
          onRunHealthChecks: () async {
            healthCalled = true;
            return const [
              ServiceProviderCheck(
                name: 'Gemini AI (gemini-3.5-flash-lite)',
                status: ServiceStatusLevel.ok,
                summary: 'Connected & responsive',
              ),
            ];
          },
          onExportData: () async => '{"ok":true}',
          onDeleteAccount: () async {},
          onReplayOnboarding: () async {},
          onOpenProPlan: () {},
          onSignOut: () async {},
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    await _verifyA11yGuidelines(tester);

    expect(find.text('Upgrade to Pro'), findsWidgets);

    await tester.scrollUntilVisible(
      find.text('Service Provider Health'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Service Provider Health'), findsOneWidget);
    expect(find.text('Run Check'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Test Now'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Test Now'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Test Now'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(healthCalled, isTrue);
    if (find.text('Gemini AI (gemini-3.5-flash-lite)').evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        find.text('Gemini AI (gemini-3.5-flash-lite)'),
        -120,
        scrollable: find.byType(Scrollable).first,
      );
    }
    expect(find.text('Gemini AI (gemini-3.5-flash-lite)'), findsOneWidget);
  });
}
