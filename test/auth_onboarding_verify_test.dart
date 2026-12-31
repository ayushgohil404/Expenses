import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:expenses/models/app_user.dart';
import 'package:expenses/models/subscription_plan.dart';
import 'package:expenses/screens/auth/login_screen.dart';
import 'package:expenses/screens/auth/username_setup_screen.dart';
import 'package:expenses/screens/billing/pro_plan_screen.dart';
import 'package:expenses/screens/billing/upi_checkout_sheet.dart';
import 'package:expenses/screens/onboarding/onboarding_guide_screen.dart';
import 'package:expenses/screens/settings/settings_screen.dart';
import 'package:expenses/services/ai_expense_service.dart';
import 'package:expenses/services/auth_service.dart';
import 'package:expenses/services/rate_limit_service.dart';
import 'package:expenses/services/service_health_service.dart';
import 'package:expenses/services/upi_payment_service.dart';
import 'package:expenses/services/voice_assistant_service.dart';
import 'package:expenses/theme/app_theme.dart';
import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuthException;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _FakeFirestore extends Fake implements FirebaseFirestore {}

class _TestUpiService extends UpiPaymentService {
  _TestUpiService({this.orders = const []})
      : super(
          firestore: _FakeFirestore(),
          defaultPayeeVpa: 'merchant@okicici',
          defaultPayeeName: 'Monetra Pro',
        );

  final List<PaymentOrder> orders;

  @override
  Stream<List<PaymentOrder>> watchOrdersForUser(String uid) =>
      Stream.value(orders);

  @override
  Future<UpiReceiverConfig> resolveReceiverConfig() async =>
      const UpiReceiverConfig(
        payeeVpa: 'merchant@okicici',
        payeeName: 'Monetra Pro',
      );

  @override
  Future<PaymentOrder> createPaymentOrder({
    required String uid,
    required PlanOffer offer,
    required UpiReceiverConfig receiver,
  }) async {
    return PaymentOrder(
      orderId: 'MON2026TEST001',
      uid: uid,
      planId: offer.id,
      cycle: offer.cycle,
      amountPaise: offer.pricePaise,
      payeeVpa: receiver.payeeVpa,
      payeeName: receiver.payeeName,
      transactionNote: '${offer.title} (MON2026TEST001)',
      status: PaymentOrderStatus.pending,
      createdAt: DateTime(2026, 12, 29),
    );
  }

  @override
  Future<PaymentOrder> submitUtrProof({
    required PaymentOrder order,
    required String rawUtr,
    String? upiAppUsed,
    String? proofScreenshotUrl,
  }) async {
    return order.copyWith(
      status: PaymentOrderStatus.submitted,
      utr: rawUtr.trim(),
      upiAppUsed: upiAppUsed,
      updatedAt: DateTime(2026, 12, 29),
    );
  }
}

class _TestAiService extends AiExpenseService {
  _TestAiService() : super(apiKey: 'test-key');
}

Widget _wrap(
  Widget child, {
  ThemeMode themeMode = ThemeMode.light,
  double textScale = 1.0,
  Size size = const Size(390, 844),
  bool disableAnimations = false,
}) {
  return MaterialApp(
    key: UniqueKey(),
    theme: AppTheme.light(),
    darkTheme: AppTheme.dark(),
    themeMode: themeMode,
    builder: (context, appChild) {
      final base = MediaQuery.of(context);
      return MediaQuery(
        data: base.copyWith(
          size: size,
          textScaler: TextScaler.linear(textScale),
          disableAnimations: disableAnimations,
        ),
        child: appChild ?? const SizedBox.shrink(),
      );
    },
    home: child,
  );
}

Future<void> _pumpApp(
  WidgetTester tester,
  Widget child, {
  ThemeMode themeMode = ThemeMode.light,
  double textScale = 1.0,
  Size size = const Size(390, 844),
  bool disableAnimations = false,
  bool settle = true,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    _wrap(
      child,
      themeMode: themeMode,
      textScale: textScale,
      size: size,
      disableAnimations: disableAnimations,
    ),
  );
  await tester.pump(const Duration(milliseconds: 50));
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump(const Duration(milliseconds: 800));
  }
}

void _expectNoExceptions(WidgetTester tester) {
  final err = tester.takeException();
  expect(
    err,
    isNull,
    reason: err is FlutterError ? err.toStringDeep() : err?.toString(),
  );
}

Future<void> _verifyA11y(WidgetTester tester) async {
  final handle = tester.ensureSemantics();
  try {
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
  } finally {
    handle.dispose();
  }
}

void main() {
  testWidgets('Blocked Google popup offers same-tab continuation', (tester) async {
    var redirects = 0;
    await _pumpApp(
      tester,
      LoginScreen(
        onGoogleSignIn: () async => throw FirebaseAuthException(code: 'popup-blocked'),
        onGoogleRedirect: () async { redirects++; },
      ),
    );
    await tester.tap(find.text('Continue with Google'));
    await tester.pumpAndSettle();
    expect(redirects, 0);
    final retry = find.text('Continue in this tab');
    await tester.ensureVisible(retry);
    await tester.pumpAndSettle();
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(redirects, 1);
  });

  testWidgets('Desktop email dialog opens, switches to signup and closes', (tester) async {
    await _pumpApp(
      tester,
      LoginScreen(
        onGoogleSignIn: () async {},
        onEmailSignIn: (_, _) async {},
      ),
      size: const Size(1280, 720),
    );
    await tester.tap(find.text('Continue with email'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    await tester.tap(find.text('Create an account'));
    await tester.pumpAndSettle();
    expect(find.text('Already registered? Sign in'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    _expectNoExceptions(tester);
  });

  const user = AppUser(
    uid: 'u_me',
    email: 'ayush@example.com',
    username: 'ayush',
    displayName: 'Ayush Sharma',
    upiId: 'ayush@okicici',
  );

  testWidgets(
      'LoginScreen light, dark, 2.0x scale, reduced motion on/off, cancel vs error, a11y',
      (tester) async {
    var shouldCancel = true;
    final voice = VoiceAssistantService(enablePlatformAudio: false);
    addTearDown(voice.dispose);

    for (final disableAnimations in [false, true]) {
      shouldCancel = true;
      await _pumpApp(
        tester,
        LoginScreen(
          voiceService: voice,
          onGoogleSignIn: () async {
            if (shouldCancel) throw const AuthCancelledException();
            throw Exception('Network unavailable');
          },
        ),
        disableAnimations: disableAnimations,
      );

      expect(
        find.text('All your expenses &\nsplits in one place'),
        findsOneWidget,
      );
      expect(find.text('Continue with Google'), findsOneWidget);
      expect(find.text('Privacy Policy'), findsOneWidget);
      expect(find.text('Terms & Conditions'), findsOneWidget);
      expect(find.text('User Guide'), findsOneWidget);

      await _verifyA11y(tester);

      // Cancel silently
      await tester.ensureVisible(find.text('Continue with Google'));
      await tester.tap(find.text('Continue with Google'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.error_outline), findsNothing);

      // Error banner via SafeAnimatedSize
      shouldCancel = false;
      await tester.ensureVisible(find.text('Continue with Google'));
      await tester.tap(find.text('Continue with Google'));
      await tester.pumpAndSettle();
      expect(find.text('Network unavailable'), findsOneWidget);
      _expectNoExceptions(tester);
    }

    // Dark + 2.0x on 360x740 (reduced motion on & off)
    for (final disableAnimations in [false, true]) {
      await _pumpApp(
        tester,
        LoginScreen(onGoogleSignIn: () async {}),
        themeMode: ThemeMode.dark,
        textScale: 2.0,
        size: const Size(360, 740),
        disableAnimations: disableAnimations,
      );
      _expectNoExceptions(tester);
      await _verifyA11y(tester);
    }
  });

  testWidgets(
      'UsernameSetupScreen suggestions, check availability, reduced motion on/off, a11y, 2.0x',
      (tester) async {
    final voice = VoiceAssistantService(enablePlatformAudio: false);
    addTearDown(voice.dispose);

    for (final disableAnimations in [false, true]) {
      String? claimed;
      await _pumpApp(
        tester,
        UsernameSetupScreen(
          user: const AppUser(
            uid: 'u1',
            email: 'new@example.com',
            displayName: 'Ayush Sharma',
          ),
          voiceService: voice,
          onCheckAvailability: (u) async => u == 'ayush_01',
          onClaimUsername: (u) async => claimed = u,
          onSignOut: () async {},
        ),
        disableAnimations: disableAnimations,
      );

      // Check suggested handle pill autofill + SafeAnimatedSize
      expect(find.text('@ayush_01'), findsOneWidget);
      await tester.ensureVisible(find.text('@ayush_01'));
      await tester.tap(find.text('@ayush_01'));
      await tester.pumpAndSettle();

      expect(find.text('Friends will see you as: @ayush_01'), findsOneWidget);
      expect(find.text('@ayush_01 is available!'), findsOneWidget);

      await _verifyA11y(tester);

      // Submit
      await tester.ensureVisible(find.text('Lock Handle & Continue'));
      await tester.tap(find.text('Lock Handle & Continue'));
      await tester.pump(const Duration(milliseconds: 50));
      expect(claimed, 'ayush_01');
      // Pump past AnimatedSuccessOverlay duration (1650ms) so no pending timer remains
      await tester.pump(const Duration(milliseconds: 2000));
      _expectNoExceptions(tester);
    }

    // Dark + 2.0x on 360x740 (reduced motion on & off)
    for (final disableAnimations in [false, true]) {
      await _pumpApp(
        tester,
        UsernameSetupScreen(
          user: user,
          onClaimUsername: (_) async {},
          onSignOut: () async {},
        ),
        themeMode: ThemeMode.dark,
        textScale: 2.0,
        size: const Size(360, 740),
        disableAnimations: disableAnimations,
      );
      _expectNoExceptions(tester);
      await _verifyA11y(tester);
    }
  });

  testWidgets(
      'OnboardingGuideScreen 4 slides, voice, reminder SwitchListTile, reduced motion on/off, a11y, 2.0x',
      (tester) async {
    final voice = VoiceAssistantService(enablePlatformAudio: false);
    addTearDown(voice.dispose);

    for (final disableAnimations in [false, true]) {
      bool? completedReminder;
      await _pumpApp(
        tester,
        OnboardingGuideScreen(
          user: user,
          voiceService: voice,
          onComplete: ({required bool enableDailyReminder}) async {
            completedReminder = enableDailyReminder;
          },
        ),
        disableAnimations: disableAnimations,
      );

      expect(find.text('All expenses, effortlessly tracked'), findsOneWidget);
      expect(find.text('Back'), findsNothing);
      await _verifyA11y(tester);

      // Slide 2
      await tester.tap(find.text('Next'));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpAndSettle();
      expect(find.text('Voice & AI bill scanning'), findsOneWidget);
      expect(find.text('Back'), findsOneWidget);
      await _verifyA11y(tester);

      // Slide 3
      await tester.tap(find.text('Next'));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpAndSettle();
      expect(find.text('Calendar splits & instant settle'), findsOneWidget);
      await _verifyA11y(tester);

      // Slide 4
      await tester.tap(find.text('Next'));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpAndSettle();
      expect(find.text('Ready to track your spending?'), findsOneWidget);
      expect(find.text('Voice and receipt entry'), findsOneWidget);
      expect(find.text('Itemized Bill Split'), findsOneWidget);
      expect(find.text('AI Coach insights'), findsOneWidget);
      expect(find.textContaining('0%'), findsNothing);
      expect(find.textContaining('zero-fee'), findsNothing);
      expect(find.text('Daily 9:00 PM Reminder'), findsOneWidget);
      await _verifyA11y(tester);

      // Toggle reminder SwitchListTile inside Material cleanly (no ink-splash assertion)
      await tester.ensureVisible(find.text('Daily 9:00 PM Reminder'));
      await tester.tap(find.text('Daily 9:00 PM Reminder'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Daily 9:00 PM Reminder'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Listen again'));
      await tester.pump(const Duration(milliseconds: 50));

      await tester.ensureVisible(find.text('Finish & Open Dashboard'));
      await tester.tap(find.text('Finish & Open Dashboard'));
      await tester.pump(const Duration(milliseconds: 50));
      expect(completedReminder, isTrue);
      _expectNoExceptions(tester);
    }

    // Dark + 2.0x on 360x740 (reduced motion on & off)
    for (final disableAnimations in [false, true]) {
      await _pumpApp(
        tester,
        OnboardingGuideScreen(
          user: user,
          onComplete: ({required bool enableDailyReminder}) async {},
        ),
        themeMode: ThemeMode.dark,
        textScale: 2.0,
        size: const Size(360, 740),
        disableAnimations: disableAnimations,
      );
      _expectNoExceptions(tester);
      await _verifyA11y(tester);

      // Also check Slide 4 in Dark + 2.0x on 360x740
      for (var i = 0; i < 3; i++) {
        await tester.ensureVisible(find.text('Next'));
        await tester.tap(find.text('Next'));
        await tester.pumpAndSettle();
      }
      expect(find.text('Daily 9:00 PM Reminder'), findsOneWidget);
      _expectNoExceptions(tester);
      await _verifyA11y(tester);
    }
  });

  testWidgets(
      'ProPlanScreen light, dark, 2.0x scale, reduced motion on/off, cycle switch, a11y',
      (tester) async {
    final upiService = _TestUpiService(
      orders: [
        PaymentOrder(
          orderId: 'MON2026HIST01',
          uid: user.uid,
          planId: 'pro_yearly',
          cycle: ProBillingCycle.yearly,
          amountPaise: 39900,
          payeeVpa: 'merchant@okicici',
          payeeName: 'Monetra Pro',
          transactionNote: 'Pro Annual (MON2026HIST01)',
          status: PaymentOrderStatus.pending,
          createdAt: DateTime(2026, 12, 29),
        ),
      ],
    );
    final aiService = _TestAiService();
    final voice = VoiceAssistantService(enablePlatformAudio: false);
    addTearDown(voice.dispose);

    for (final disableAnimations in [false, true]) {
      await _pumpApp(
        tester,
        ProPlanScreen(
          currentUser: user,
          upiPaymentService: upiService,
          aiService: aiService,
          voiceService: voice,
        ),
        disableAnimations: disableAnimations,
        settle: false,
      );

      expect(find.text('Monetra Pro'), findsOneWidget);
      expect(find.text('Choose Your Pass'), findsOneWidget);
      expect(find.textContaining('0%'), findsNothing);
      expect(find.textContaining('Zero-Fee'), findsNothing);
      expect(find.textContaining('MDR'), findsNothing);

      await _verifyA11y(tester);

      await tester.ensureVisible(find.text('Lifetime'));
      await tester.tap(find.text('Lifetime'));
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('Pay ₹999.00 with UPI'), findsOneWidget);
      _expectNoExceptions(tester);
    }

    // Dark + 2.0x on 360x740 (reduced motion on & off)
    for (final disableAnimations in [false, true]) {
      await _pumpApp(
        tester,
        ProPlanScreen(
          currentUser: user,
          upiPaymentService: upiService,
          aiService: aiService,
        ),
        themeMode: ThemeMode.dark,
        textScale: 2.0,
        size: const Size(360, 740),
        disableAnimations: disableAnimations,
        settle: false,
      );
      _expectNoExceptions(tester);
      await _verifyA11y(tester);

      await tester.scrollUntilVisible(
        find.text('Recent UPI Orders'),
        250.0,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump(const Duration(milliseconds: 200));
      _expectNoExceptions(tester);
      await _verifyA11y(tester);
    }
  });

  testWidgets(
      'UpiCheckoutSheet light, dark, 2.0x scale, reduced motion on/off, UTR banners, a11y',
      (tester) async {
    final upiService = _TestUpiService();
    final aiService = _TestAiService();
    final offer = PlanOffer.byCycle(ProBillingCycle.yearly);

    for (final disableAnimations in [false, true]) {
      await _pumpApp(
        tester,
        Scaffold(
          body: UpiCheckoutSheet(
            currentUser: user,
            offer: offer,
            upiService: upiService,
            aiService: aiService,
          ),
        ),
        disableAnimations: disableAnimations,
      );

      expect(find.text('Instant UPI Checkout'), findsOneWidget);
      expect(find.text('Pay to: merchant@okicici'), findsOneWidget);
      await _verifyA11y(tester);

      // Invalid UTR triggers SafeAnimatedSize error banner
      await tester.ensureVisible(find.text('Verify & Activate Pro'));
      await tester.tap(find.text('Verify & Activate Pro'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Enter a valid 12-digit numeric UPI UTR'),
        findsOneWidget,
      );

      // Valid 12-digit UTR triggers SafeAnimatedSize success banner
      await tester.ensureVisible(find.byType(TextField));
      await tester.enterText(find.byType(TextField), '436198204112');
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Verify & Activate Pro'));
      await tester.tap(find.text('Verify & Activate Pro'));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 2000));
      expect(find.textContaining('UTR 436198204112 submitted'), findsOneWidget);
      _expectNoExceptions(tester);
    }

    // Dark + 2.0x on 360x740 (reduced motion on & off)
    for (final disableAnimations in [false, true]) {
      await _pumpApp(
        tester,
        Scaffold(
          body: UpiCheckoutSheet(
            currentUser: user,
            offer: offer,
            upiService: upiService,
            aiService: aiService,
          ),
        ),
        themeMode: ThemeMode.dark,
        textScale: 2.0,
        size: const Size(360, 740),
        disableAnimations: disableAnimations,
      );
      _expectNoExceptions(tester);
      await _verifyA11y(tester);

      await tester.ensureVisible(
        find.text('Debug Sandbox: Simulate Webhook Approval'),
      );
      await tester.pumpAndSettle();
      _expectNoExceptions(tester);
      await _verifyA11y(tester);
    }
  });

  testWidgets(
      'SettingsScreen light, dark, 2.0x scale, reduced motion on/off, ListTiles & SafeAnimatedSize, a11y',
      (tester) async {
    final voice = VoiceAssistantService(enablePlatformAudio: false);
    addTearDown(voice.dispose);

    for (final disableAnimations in [false, true]) {
      var themeMode = ThemeMode.light;
      await _pumpApp(
        tester,
        SettingsScreen(
          currentUser: user,
          currentThemeMode: themeMode,
          onThemeModeChanged: (m) => themeMode = m,
          reminderEnabled: true,
          reminderTime: const TimeOfDay(hour: 21, minute: 0),
          onReminderChanged: (enabled, time) async {},
          onUpdateProfile: (name, upi) async {},
          onLoadRateLimits: () async => const [
            RateLimitStatus(
              action: RateLimitedAction.aiTextParse,
              allowed: true,
              usedToday: 2,
              dailyLimit: 8,
              remainingToday: 6,
            ),
          ],
          onRunHealthChecks: () async => const [
            ServiceProviderCheck(
              name: 'Firebase Auth & Core',
              status: ServiceStatusLevel.ok,
              summary: 'Signed in (ayush@example.com)',
            ),
          ],
          onExportData: () async => '{}',
          onDeleteAccount: () async {},
          onReplayOnboarding: () async {},
          onOpenProPlan: () {},
          onSignOut: () async {},
          voiceService: voice,
        ),
        disableAnimations: disableAnimations,
        settle: false,
      );

      expect(find.text('Account & Settings'), findsOneWidget);
      await _verifyA11y(tester);

      // Trigger SafeAnimatedSize status banner via Save Profile
      await tester.ensureVisible(find.text('Save Profile'));
      await tester.tap(find.text('Save Profile'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Profile updated.'), findsOneWidget);

      // Toggle Daily Expense Reminder SwitchListTile
      await tester.ensureVisible(find.text('Daily Expense Reminder'));
      await tester.tap(find.text('Daily Expense Reminder'));
      await tester.pump(const Duration(milliseconds: 200));

      // Trigger health check ListTile rendering
      await tester.ensureVisible(find.text('Run Check'));
      await tester.tap(find.text('Run Check'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Firebase Auth & Core'), findsOneWidget);
      _expectNoExceptions(tester);
    }

    // Dark + 2.0x on 360x740 (reduced motion on & off)
    for (final disableAnimations in [false, true]) {
      await _pumpApp(
        tester,
        SettingsScreen(
          currentUser: user,
          currentThemeMode: ThemeMode.dark,
          onThemeModeChanged: (_) {},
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
          ],
          onRunHealthChecks: () async => const [],
          onExportData: () async => '{}',
          onDeleteAccount: () async {},
          onReplayOnboarding: () async {},
          onOpenProPlan: () {},
          onSignOut: () async {},
        ),
        themeMode: ThemeMode.dark,
        textScale: 2.0,
        size: const Size(360, 740),
        disableAnimations: disableAnimations,
        settle: false,
      );
      _expectNoExceptions(tester);
      await _verifyA11y(tester);

      await tester.scrollUntilVisible(
        find.text('Delete Account'),
        250.0,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump(const Duration(milliseconds: 200));
      _expectNoExceptions(tester);
      await _verifyA11y(tester);
    }
  });
}
