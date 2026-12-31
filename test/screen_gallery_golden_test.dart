import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:expenses/models/app_user.dart';
import 'package:expenses/models/budget_models.dart';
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
import 'package:expenses/screens/tools/shared_receipt_auto_sheet.dart';
import 'package:expenses/screens/tools/wrapped_and_calculators_sheet.dart';
import 'package:expenses/services/ai_expense_service.dart';
import 'package:expenses/services/rate_limit_service.dart';
import 'package:expenses/services/share_to_track_service.dart';
import 'package:expenses/services/store_billing_service.dart';
import 'package:expenses/services/upi_payment_service.dart';
import 'package:expenses/services/voice_assistant_service.dart';
import 'package:expenses/theme/app_theme.dart';
import 'package:expenses/utils/money_utils.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeFirestore extends Fake implements FirebaseFirestore {}

class _FakeHttpClient extends Fake implements http.Client {
  @override
  void close() {}
}

class _StubUpiService extends UpiPaymentService {
  _StubUpiService()
      : super(
          firestore: _FakeFirestore(),
          defaultPayeeVpa: 'monetra@okicici',
          defaultPayeeName: 'Monetra Pro',
        );

  @override
  Future<UpiReceiverConfig> resolveReceiverConfig() async =>
      const UpiReceiverConfig(
        payeeVpa: 'monetra@okicici',
        payeeName: 'Monetra Pro',
      );

  @override
  Stream<List<PaymentOrder>> watchOrdersForUser(String uid) =>
      Stream.value(const []);
}

class _StubAiService extends AiExpenseService {
  _StubAiService() : super(apiKey: '', httpClient: _FakeHttpClient());
}

class _FakeStoreGateway implements StoreBillingGateway {
  final StreamController<List<PurchaseDetails>> controller =
      StreamController<List<PurchaseDetails>>.broadcast();

  @override
  Stream<List<PurchaseDetails>> get purchaseStream => controller.stream;

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<ProductDetailsResponse> queryProductDetails(
    Set<String> identifiers,
  ) async {
    return ProductDetailsResponse(
      productDetails: [
        ProductDetails(
          id: 'monetra_pro_monthly',
          title: 'Monetra Pro Monthly',
          description: '30-day access',
          price: '₹49',
          rawPrice: 49,
          currencyCode: 'INR',
          currencySymbol: '₹',
        ),
        ProductDetails(
          id: 'monetra_pro_yearly',
          title: 'Monetra Pro Annual',
          description: '365-day access',
          price: '₹399',
          rawPrice: 399,
          currencyCode: 'INR',
          currencySymbol: '₹',
        ),
        ProductDetails(
          id: 'monetra_pro_lifetime',
          title: 'Monetra Pro Lifetime',
          description: 'One-time unlock',
          price: '₹999',
          rawPrice: 999,
          currencyCode: 'INR',
          currencySymbol: '₹',
        ),
      ],
      notFoundIDs: const [],
    );
  }

  @override
  Future<bool> buyNonConsumable({required PurchaseParam purchaseParam}) async =>
      true;

  @override
  Future<void> completePurchase(PurchaseDetails purchase) async {}

  @override
  Future<void> restorePurchases({String? applicationUserName}) async {}

  Future<void> dispose() => controller.close();
}

Widget _wrapPhone({
  required Widget child,
  ThemeMode themeMode = ThemeMode.light,
}) {
  return MediaQuery(
    data: const MediaQueryData(
      size: Size(390, 844),
      devicePixelRatio: 2.0,
      disableAnimations: true,
    ),
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: themeMode,
      home: child,
    ),
  );
}

Future<void> _captureScreen(
  WidgetTester tester, {
  required Widget screen,
  required String fileName,
  Future<void> Function()? beforeCapture,
}) async {
  tester.view.physicalSize = const Size(780, 1688);
  tester.view.devicePixelRatio = 2.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(_wrapPhone(child: screen));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));

  if (beforeCapture != null) {
    await beforeCapture();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  // Wait for bundled artwork before comparing the frame with its reference.
  for (final element in find.byType(Image).evaluate().toList()) {
    final image = element.widget as Image;
    if (image.image is! AssetImage) continue;
    await tester.runAsync(() => precacheImage(image.image, element));
    await tester.pump();
  }
  await expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('../docs/screenshots/screens/$fileName'),
  );
}

void main() {
  const currentUser = AppUser(
    uid: 'u_me',
    email: 'ayush@monetra.app',
    username: 'ayush_g',
    displayName: 'Ayush Gohil',
    friendUids: ['u_riya', 'u_rahul', 'u_kabir'],
  );

  const friends = [
    AppUser(
      uid: 'u_riya',
      email: 'riya@monetra.app',
      username: 'riya_p',
      displayName: 'Riya Patel',
      friendUids: ['u_me'],
    ),
    AppUser(
      uid: 'u_rahul',
      email: 'rahul@monetra.app',
      username: 'rahul_m',
      displayName: 'Rahul Mehta',
      friendUids: ['u_me'],
    ),
    AppUser(
      uid: 'u_kabir',
      email: 'kabir@monetra.app',
      username: 'kabir_s',
      displayName: 'Kabir Shah',
      friendUids: ['u_me'],
    ),
  ];

  final sampleExpenses = [
    Expense(
      id: 'exp_1',
      title: 'Cold Brew & Croissant',
      totalPaise: 34000,
      category: ExpenseCategory.food,
      createdAt: DateTime(2026, 12, 29, 10, 15),
      isSplit: false,
      paidByUid: 'u_me',
      participantIds: const ['u_me'],
      shares: const {'u_me': 34000},
    ),
    Expense(
      id: 'exp_2',
      title: 'Uber to Airport',
      totalPaise: 62000,
      category: ExpenseCategory.travel,
      createdAt: DateTime(2026, 12, 28, 18, 40),
      isSplit: false,
      paidByUid: 'u_me',
      participantIds: const ['u_me'],
      shares: const {'u_me': 62000},
    ),
    Expense(
      id: 'exp_3',
      title: 'Team Dinner at Spice Terrace',
      totalPaise: 240000,
      category: ExpenseCategory.food,
      createdAt: DateTime(2026, 12, 27, 21, 10),
      isSplit: true,
      paidByUid: 'u_me',
      participantIds: const ['u_me', 'u_riya', 'u_rahul'],
      shares: const {'u_me': 80000, 'u_riya': 80000, 'u_rahul': 80000},
    ),
    Expense(
      id: 'exp_4',
      title: 'Movie Tickets & Popcorn',
      totalPaise: 120000,
      category: ExpenseCategory.entertainment,
      createdAt: DateTime(2026, 12, 26, 19, 30),
      isSplit: true,
      paidByUid: 'u_riya',
      participantIds: const ['u_me', 'u_riya'],
      shares: const {'u_me': 60000, 'u_riya': 60000},
    ),
    Expense(
      id: 'exp_5',
      title: 'Monthly Fiber Broadband',
      totalPaise: 99900,
      category: ExpenseCategory.bills,
      createdAt: DateTime(2026, 12, 24, 9, 0),
      isSplit: false,
      paidByUid: 'u_me',
      participantIds: const ['u_me'],
      shares: const {'u_me': 99900},
    ),
  ];

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    MoneyUtils.setCurrencyByCode('INR');
  });

  tearDown(() {
    MoneyUtils.setCurrencyByCode('INR');
  });

  group('Monetra full screen gallery', () {
    testWidgets('01 LoginScreen', (tester) async {
      final voice = VoiceAssistantService(enablePlatformAudio: false);
      addTearDown(voice.dispose);

      await _captureScreen(
        tester,
        screen: LoginScreen(
          onGoogleSignIn: () async {},
          onEmailSignIn: (_, _) async {},
          voiceService: voice,
        ),
        fileName: '01_login.png',
      );
    });

    testWidgets('02 UsernameSetupScreen', (tester) async {
      final voice = VoiceAssistantService(enablePlatformAudio: false);
      addTearDown(voice.dispose);

      await _captureScreen(
        tester,
        screen: UsernameSetupScreen(
          user: currentUser,
          onClaimUsername: (_) async {},
          onCheckAvailability: (_) async => true,
          onSignOut: () async {},
          voiceService: voice,
        ),
        fileName: '02_username_setup.png',
      );
    });

    testWidgets('03 OnboardingGuideScreen', (tester) async {
      final voice = VoiceAssistantService(enablePlatformAudio: false);
      addTearDown(voice.dispose);

      await _captureScreen(
        tester,
        screen: OnboardingGuideScreen(
          user: currentUser,
          onComplete: ({required bool enableDailyReminder}) async {},
          voiceService: voice,
        ),
        fileName: '03_onboarding_guide.png',
      );
    });

    testWidgets('04 HomeScreen (Personal)', (tester) async {
      final voice = VoiceAssistantService(enablePlatformAudio: false);
      addTearDown(voice.dispose);

      await _captureScreen(
        tester,
        screen: HomeScreen(
          currentUser: currentUser,
          availableFriends: friends,
          expenses: sampleExpenses,
          showSpotlightTip: false,
          voiceService: voice,
        ),
        fileName: '04_home_personal.png',
      );
    });

    testWidgets('05 HomeScreen (Split)', (tester) async {
      final voice = VoiceAssistantService(enablePlatformAudio: false);
      addTearDown(voice.dispose);

      await _captureScreen(
        tester,
        screen: HomeScreen(
          currentUser: currentUser,
          availableFriends: friends,
          expenses: sampleExpenses,
          showSpotlightTip: false,
          voiceService: voice,
        ),
        fileName: '05_home_split.png',
        beforeCapture: () async {
          final splitTab = find.text('Split');
          if (splitTab.evaluate().isNotEmpty) {
            await tester.tap(splitTab.first);
          }
        },
      );
    });

    testWidgets('06 HomeScreen (Coach Tour)', (tester) async {
      final voice = VoiceAssistantService(enablePlatformAudio: false);
      addTearDown(voice.dispose);

      await _captureScreen(
        tester,
        screen: HomeScreen(
          currentUser: currentUser,
          availableFriends: friends,
          expenses: sampleExpenses,
          showSpotlightTip: true,
          voiceService: voice,
          onDismissSpotlightTip: () {},
        ),
        fileName: '06_home_coach_tour.png',
      );
    });

    testWidgets('07 AddEditExpenseScreen (Personal)', (tester) async {
      await _captureScreen(
        tester,
        screen: AddEditExpenseScreen(
          currentUser: currentUser,
          availableFriends: friends,
          initialIsSplit: false,
        ),
        fileName: '07_add_expense_personal.png',
      );
    });

    testWidgets('08 AddEditExpenseScreen (Split)', (tester) async {
      await _captureScreen(
        tester,
        screen: AddEditExpenseScreen(
          currentUser: currentUser,
          availableFriends: friends,
          initialIsSplit: true,
        ),
        fileName: '08_add_expense_split.png',
      );
    });

    testWidgets('09 AiQuickEntrySheet', (tester) async {
      final voice = VoiceAssistantService(enablePlatformAudio: false);
      addTearDown(voice.dispose);

      await _captureScreen(
        tester,
        screen: Scaffold(
          body: SafeArea(
            child: AiQuickEntrySheet(
              isProUser: false,
              voiceService: voice,
              onPeekQuota: (_) async => const RateLimitStatus(
                action: RateLimitedAction.aiTextParse,
                allowed: true,
                usedToday: 2,
                dailyLimit: 8,
                remainingToday: 6,
              ),
            ),
          ),
        ),
        fileName: '09_ai_quick_entry.png',
      );
    });

    testWidgets('10 ItemizedBillSplitScreen', (tester) async {
      await _captureScreen(
        tester,
        screen: ItemizedBillSplitScreen(
          currentUser: currentUser,
          availableFriends: friends,
          onScanItemized: (_) async => null,
        ),
        fileName: '10_itemized_bill_split.png',
      );
    });

    testWidgets('11 AiCoachScreen', (tester) async {
      final voice = VoiceAssistantService(enablePlatformAudio: false);
      addTearDown(voice.dispose);

      await _captureScreen(
        tester,
        screen: AiCoachScreen(
          currentUser: currentUser,
          expenses: sampleExpenses,
          friends: friends,
          aiService: _StubAiService(),
          rateLimitService: RateLimitService(syncToFirestore: false),
          onOpenProPlan: () {},
          voiceService: voice,
        ),
        fileName: '11_ai_coach.png',
      );
    });

    testWidgets('12 FriendPickerSheet', (tester) async {
      await _captureScreen(
        tester,
        screen: const Scaffold(
          body: SafeArea(
            child: FriendPickerSheet(
              currentUser: currentUser,
              friends: friends,
              alreadySelected: [AppUser(
                uid: 'u_riya',
                email: 'riya@monetra.app',
                username: 'riya_p',
                displayName: 'Riya Patel',
                friendUids: ['u_me'],
              )],
            ),
          ),
        ),
        fileName: '12_friend_picker.png',
      );
    });

    testWidgets('13 SettingsScreen', (tester) async {
      await _captureScreen(
        tester,
        screen: SettingsScreen(
          currentUser: currentUser,
          currentThemeMode: ThemeMode.system,
          onThemeModeChanged: (_) {},
          onCurrencyChanged: (_) {},
          onReplayFeatureTour: () {},
          reminderEnabled: true,
          reminderTime: const TimeOfDay(hour: 21, minute: 0),
          onReminderChanged: (_, _) async {},
          onUpdateProfile: (_, _) async {},
          onLoadRateLimits: () async => const [
            RateLimitStatus(
              action: RateLimitedAction.aiTextParse,
              allowed: true,
              usedToday: 2,
              dailyLimit: 8,
              remainingToday: 6,
            ),
            RateLimitStatus(
              action: RateLimitedAction.aiBillScan,
              allowed: true,
              usedToday: 1,
              dailyLimit: 4,
              remainingToday: 3,
            ),
          ],
          onRunHealthChecks: () async => const [],
          onExportData: () async => '{}',
          onDeleteAccount: () async {},
          onReplayOnboarding: () async {},
          onOpenProPlan: () {},
          onSignOut: () async {},
        ),
        fileName: '13_settings.png',
      );
    });

    testWidgets('14 ProPlanScreen', (tester) async {
      final gateway = _FakeStoreGateway();
      final fakeStore = StoreBillingService(gateway: gateway);
      final voice = VoiceAssistantService(enablePlatformAudio: false);
      addTearDown(() async {
        await voice.dispose();
        fakeStore.dispose();
        await gateway.dispose();
      });

      await _captureScreen(
        tester,
        screen: ProPlanScreen(
          currentUser: currentUser,
          upiPaymentService: _StubUpiService(),
          storeBillingService: fakeStore,
          aiService: _StubAiService(),
          voiceService: voice,
        ),
        fileName: '14_pro_plan.png',
      );
    });

    testWidgets('15 UpiCheckoutSheet', (tester) async {
      final annualOffer = PlanOffer.byCycle(ProBillingCycle.yearly);
      final sampleOrder = PaymentOrder(
        orderId: 'EXP202612301234',
        uid: currentUser.uid,
        planId: annualOffer.id,
        cycle: annualOffer.cycle,
        amountPaise: annualOffer.pricePaise,
        payeeVpa: 'monetra@okicici',
        payeeName: 'Monetra Pro',
        transactionNote: '${annualOffer.title} (EXP202612301234)',
        status: PaymentOrderStatus.pending,
        createdAt: DateTime(2026, 12, 30, 14, 0),
      );

      await _captureScreen(
        tester,
        screen: Scaffold(
          body: SafeArea(
            child: UpiCheckoutSheet(
              currentUser: currentUser,
              offer: annualOffer,
              upiService: _StubUpiService(),
              aiService: _StubAiService(),
              existingOrder: sampleOrder,
            ),
          ),
        ),
        fileName: '15_upi_checkout.png',
      );
    });

    testWidgets('16 WeeklyWrappedSheet', (tester) async {
      final voice = VoiceAssistantService(enablePlatformAudio: false);
      addTearDown(voice.dispose);

      await _captureScreen(
        tester,
        screen: Scaffold(
          body: SafeArea(
            child: WeeklyWrappedSheet(
              summary: const WeeklyWrappedSummary(
                thisWeekTotalPaise: 455900,
                lastWeekTotalPaise: 512000,
                entryCount: 11,
                topCategory: ExpenseCategory.food,
                topCategoryPaise: 274000,
                peakDayLabel: 'Sunday',
                peakDayPaise: 240000,
                splitCount: 2,
                netSplitDeltaPaise: 100000,
              ),
              pacing: const BudgetPacingSnapshot(
                monthlyLimitPaise: 2000000,
                spentThisMonthPaise: 1140000,
                remainingThisMonthPaise: 860000,
                safeDailyAllowancePaise: 86000,
                idealDailyRatePaise: 66666,
                actualDailyRatePaise: 57000,
                remainingDaysInMonth: 10,
                progressFraction: 0.57,
                isOverPace: false,
                projectedMonthTotalPaise: 1710000,
              ),
              voiceService: voice,
              isProUser: false,
              onOpenProPlan: () {},
            ),
          ),
        ),
        fileName: '16_weekly_wrapped.png',
      );
    });

    testWidgets('17 FinanceCalculatorsSheet', (tester) async {
      await _captureScreen(
        tester,
        screen: const Scaffold(
          body: SafeArea(
            child: FinanceCalculatorsSheet(isProUser: false),
          ),
        ),
        fileName: '17_finance_calculators.png',
      );
    });

    testWidgets('18 SharedReceiptAutoSheet', (tester) async {
      final voice = VoiceAssistantService(enablePlatformAudio: false);
      addTearDown(voice.dispose);

      await _captureScreen(
        tester,
        screen: Scaffold(
          body: SafeArea(
            child: SharedReceiptAutoSheet(
              payload: SharedExpensePayload(
                sharedText: 'Paid Rs. 480.00 to Blue Tokai Coffee via UPI',
                receivedAt: DateTime(2026, 12, 30, 11, 20),
              ),
              currentUser: currentUser,
              onParseImageBytes: (_, _) async => null,
              onParseText: (_) async => ExpenseDraft(
                title: 'Blue Tokai Coffee',
                totalPaise: 48000,
                category: ExpenseCategory.food,
                expenseDate: DateTime(2026, 12, 30),
                isSplit: false,
              ),
              onSaveExpense: (_) async {},
              generateExpenseId: () => 'exp_shared_1',
              onOpenEditor: (_) {},
              onOpenProPlan: () {},
              voiceService: voice,
            ),
          ),
        ),
        fileName: '18_shared_receipt_auto.png',
      );
    });
  });
}
