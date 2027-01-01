import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:expenses/models/app_user.dart';
import 'package:expenses/models/expense.dart';
import 'package:expenses/models/subscription_plan.dart';
import 'package:expenses/screens/billing/pro_plan_screen.dart';
import 'package:expenses/screens/home/home_screen.dart';
import 'package:expenses/screens/settings/settings_screen.dart';
import 'package:expenses/screens/tools/wrapped_and_calculators_sheet.dart';
import 'package:expenses/services/ai_expense_service.dart';
import 'package:expenses/services/rate_limit_service.dart';
import 'package:expenses/services/store_billing_service.dart';
import 'package:expenses/services/upi_payment_service.dart';
import 'package:expenses/services/voice_assistant_service.dart';
import 'package:expenses/theme/app_theme.dart';
import 'package:expenses/utils/money_utils.dart';
import 'package:expenses/widgets/coach_tour_overlay.dart';
import 'package:expenses/widgets/monetra_kit.dart';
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
        defaultPayeeVpa: 'merchant@okicici',
        defaultPayeeName: 'Monetra Pro',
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
          price: r'$4.99',
          rawPrice: 4.99,
          currencyCode: 'USD',
          currencySymbol: r'$',
        ),
        ProductDetails(
          id: 'monetra_pro_yearly',
          title: 'Monetra Pro Annual',
          description: '365-day access',
          price: r'$39.99',
          rawPrice: 39.99,
          currencyCode: 'USD',
          currencySymbol: r'$',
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

Widget _wrapTest({
  required Widget child,
  Size size = const Size(390, 844),
  ThemeMode themeMode = ThemeMode.light,
  double textScale = 1.0,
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

void main() {
  const testUser = AppUser(
    uid: 'u_tour',
    email: 'tour@monetra.app',
    username: 'tour_user',
    displayName: 'Maya Global',
    friendUids: ['u_friend'],
  );

  final sampleExpenses = [
    Expense(
      id: 'exp_global_1',
      title: 'Coffee & Pastry',
      totalPaise: 1250,
      category: ExpenseCategory.food,
      createdAt: DateTime(2026, 12, 20),
      isSplit: false,
      paidByUid: 'u_tour',
      participantIds: const ['u_tour'],
      shares: const {'u_tour': 1250},
    ),
  ];

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    MoneyUtils.setCurrencyByCode('INR');
  });

  tearDown(() {
    MoneyUtils.setCurrencyByCode('INR');
  });

  group('MonetraCoachTourOverlay first-entry walkthrough & replay', () {
    testWidgets(
      'walks user through all 7 dashboard buttons with voice and dismisses cleanly',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final voice = VoiceAssistantService(enablePlatformAudio: false);
        addTearDown(voice.dispose);

        var dismissed = false;

        await tester.pumpWidget(
          _wrapTest(
            child: HomeScreen(
              currentUser: testUser,
              expenses: sampleExpenses,
              showSpotlightTip: true,
              voiceService: voice,
              onDismissSpotlightTip: () => dismissed = true,
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        expect(find.byType(MonetraCoachTourOverlay), findsOneWidget);
        expect(find.text('1 of 7'), findsOneWidget);
        expect(find.text('Guide & Settings'), findsOneWidget);
        expect(voice.lastSpokenText.value, contains('Welcome to Monetra'));

        final expectedTitles = <String>[
          'Personal | Split & Search',
          'Spend Chart & AI Insights',
          'Add Expense',
          'AI & Voice Quick Entry',
          'Budget, Wrapped & Calculators',
          'Navigation Dock & Quick Menu',
        ];

        for (var i = 0; i < expectedTitles.length; i++) {
          await tester.tap(find.text('Next'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));
          expect(find.text('${i + 2} of 7'), findsOneWidget);
          expect(
            find.descendant(
              of: find.byType(MonetraCoachTourOverlay),
              matching: find.text(expectedTitles[i]),
            ),
            findsOneWidget,
          );
        }

        expect(find.text('Start Exploring'), findsOneWidget);
        await tester.tap(find.text('Start Exploring'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        expect(dismissed, isTrue);
        expect(find.byType(MonetraCoachTourOverlay), findsNothing);
      },
    );

    testWidgets(
      'tour passes narrow 360x740 dark mode at 2.0x scale + reduced motion + a11y',
      (tester) async {
        tester.view.physicalSize = const Size(360, 740);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final voice = VoiceAssistantService(enablePlatformAudio: false);
        addTearDown(voice.dispose);

        await tester.pumpWidget(
          _wrapTest(
            size: const Size(360, 740),
            themeMode: ThemeMode.dark,
            textScale: 2.0,
            disableAnimations: true,
            child: HomeScreen(
              currentUser: testUser,
              expenses: sampleExpenses,
              showSpotlightTip: true,
              voiceService: voice,
              onDismissSpotlightTip: () {},
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        expect(find.byType(MonetraCoachTourOverlay), findsOneWidget);
        expect(tester.takeException(), isNull);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

        await tester.tap(find.text('Skip'));
        await tester.pump();
        expect(find.byType(MonetraCoachTourOverlay), findsNothing);
      },
    );

    testWidgets(
      'Quick Actions Menu launches Interactive Button Tour on demand',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        await tester.pumpWidget(
          _wrapTest(
            child: HomeScreen(
              currentUser: testUser,
              expenses: sampleExpenses,
              showSpotlightTip: false,
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.byType(MonetraCoachTourOverlay), findsNothing);

        await tester.tap(find.byTooltip('Quick Actions Menu'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        await tester.ensureVisible(find.text('More tools'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('More tools'));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('Interactive Button Tour'),
          180,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Interactive Button Tour'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Interactive Button Tour'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.byType(MonetraCoachTourOverlay), findsOneWidget);
        expect(find.text('1 of 7'), findsOneWidget);
      },
    );
  });

  group('Global branding & multi-currency UI', () {
    testWidgets('SettingsScreen switches global currency to USD live', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      AppCurrency? callbackCurrency;
      var tourReplayed = false;

      await tester.pumpWidget(
        _wrapTest(
          child: SettingsScreen(
            currentUser: testUser,
            currentThemeMode: ThemeMode.system,
            onThemeModeChanged: (_) {},
            onCurrencyChanged: (c) => callbackCurrency = c,
            onReplayFeatureTour: () => tourReplayed = true,
            reminderEnabled: true,
            reminderTime: const TimeOfDay(hour: 21, minute: 0),
            onReminderChanged: (_, _) async {},
            onUpdateProfile: (_, _) async {},
            onLoadRateLimits: () async => const [
              RateLimitStatus(
                action: RateLimitedAction.aiTextParse,
                allowed: true,
                usedToday: 1,
                dailyLimit: 8,
                remainingToday: 7,
              ),
            ],
            onExportData: () async => '{}',
            onDeleteAccount: () async {},
            onReplayOnboarding: () async {},
            onOpenProPlan: () {},
            onSignOut: () async {},
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 350));

      await tester.scrollUntilVisible(
        find.text('Display Currency'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Display Currency'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Choose Display Currency'), findsOneWidget);
      await tester.tap(find.text('US Dollar (USD)'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(MoneyUtils.currencyCode, 'USD');
      expect(callbackCurrency?.code, 'USD');
      expect(find.text('US Dollar (USD)'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Interactive Button Tour'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Interactive Button Tour'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Interactive Button Tour'));
      await tester.pump();
      expect(tourReplayed, isTrue);
    });

    testWidgets(
      'FinanceCalculatorsSheet shows 50/30/20 Plan and ProPlanScreen hides UPI outside INR',
      (tester) async {
        MoneyUtils.setCurrencyByCode('USD');

        await tester.pumpWidget(
          _wrapTest(
            child: const Scaffold(
              body: FinanceCalculatorsSheet(isProUser: false),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.text('50/30/20 Plan'), findsOneWidget);
        await tester.tap(find.text('50/30/20 Plan'));
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.text('50 / 30 / 20 Monthly Budget Split'), findsOneWidget);

        final gateway = _FakeStoreGateway();
        final fakeStore = StoreBillingService(gateway: gateway);
        final upi = _StubUpiService();
        final ai = _StubAiService();
        addTearDown(() async {
          fakeStore.dispose();
          await gateway.dispose();
        });

        await tester.pumpWidget(
          _wrapTest(
            child: ProPlanScreen(
              currentUser: testUser,
              upiPaymentService: upi,
              storeBillingService: fakeStore,
              aiService: ai,
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.text('Checkout Method'), findsNothing);
        expect(find.textContaining('via Google Play'), findsOneWidget);
      },
    );

    testWidgets('MonetraLogoMark renders official brand logo asset safely', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrapTest(
          child: const Scaffold(body: Center(child: MonetraLogoMark(size: 40))),
        ),
      );
      await tester.pump();
      expect(find.byType(Image), findsOneWidget);
      expect(find.bySemanticsLabel('Monetra'), findsOneWidget);
      expect(find.textContaining('0%'), findsNothing);
    });
  });
}
