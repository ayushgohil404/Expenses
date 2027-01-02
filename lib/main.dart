import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart' show kIsWeb;

import 'services/launch_config.dart';
import 'widgets/simple_markdown_view.dart';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'firebase_options.dart';
import 'models/app_user.dart';
import 'models/expense.dart';
import 'screens/auth/login_screen.dart';
import 'screens/auth/verification_page.dart';
import 'screens/settings/confirm_identity_page.dart';
import 'screens/auth/username_setup_screen.dart';

import 'screens/expense/add_edit_expense_screen.dart';
import 'screens/expense/ai_coach_sheet.dart';
import 'screens/expense/itemized_bill_sheet.dart';
import 'screens/home/home_screen.dart';
import 'screens/onboarding/onboarding_guide_screen.dart';
import 'screens/settings/expense_import_screen.dart';
import 'screens/settings/settings_screen.dart';
import 'screens/settings/sharing_controls.dart';
import 'screens/split/friend_picker_sheet.dart';
import 'screens/tools/shared_receipt_auto_sheet.dart';
import 'screens/tools/wrapped_and_calculators_sheet.dart';
import 'services/ai_expense_service.dart';
import 'services/auth_service.dart';
import 'services/budget_service.dart';
import 'services/cloudinary_service.dart';
import 'services/expense_service.dart';
import 'services/friend_service.dart';
import 'services/notification_service.dart';
import 'services/rate_limit_service.dart';
import 'services/share_to_track_service.dart';
import 'services/voice_assistant_service.dart';
import 'services/widget_service.dart';
import 'theme/app_theme.dart';
import 'utils/money_utils.dart';
import 'widgets/accessible_banners.dart';
import 'widgets/monetra_kit.dart';
import 'widgets/motion_primitives.dart';

bool _redirectIncomplete = false;

/// App entry point: initializes bindings, global error handlers, and Firebase.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    debugPrint('FlutterError: ${details.exceptionAsString()}');
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    debugPrint('Uncaught platform error: $error\n$stack');
    return true;
  };

  Object? initError;
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  } catch (error) {
    initError = error;
    debugPrint('Firebase initialization failed: $error');
  }

  if (kIsWeb && initError == null) {
    final auth = FirebaseAuth.instance;
    try {
      await auth.setPersistence(Persistence.LOCAL);
    } catch (_) {
      // Browsers in private mode may only offer session storage.
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool('google_redirect_pending') == true) {
        await prefs.remove('google_redirect_pending');
        final result = await auth.getRedirectResult().timeout(
          const Duration(seconds: 15),
        );
        _redirectIncomplete = result.user == null && auth.currentUser == null;
      }
    } catch (_) {
      _redirectIncomplete = auth.currentUser == null;
    }
  }
  runApp(ExpenseTrackerApp(firebaseInitError: initError));
}

/// Root widget owning app-level services, theme preference, and auth gating.
class ExpenseTrackerApp extends StatefulWidget {
  final Object? firebaseInitError;
  final AuthService? authService;
  final ExpenseService? expenseService;
  final FriendService? friendService;
  final CloudinaryService? cloudinaryService;
  final AiExpenseService? aiExpenseService;
  final NotificationService? notificationService;
  final WidgetService? widgetService;
  final RateLimitService? rateLimitService;
  final VoiceAssistantService? voiceService;
  final ShareToTrackService? shareToTrackService;
  final BudgetService? budgetService;
  final Future<SharedPreferences> Function()? prefsProvider;

  const ExpenseTrackerApp({
    super.key,
    this.firebaseInitError,
    this.authService,
    this.expenseService,
    this.friendService,
    this.cloudinaryService,
    this.aiExpenseService,
    this.notificationService,
    this.widgetService,
    this.rateLimitService,
    this.voiceService,
    this.shareToTrackService,
    this.budgetService,
    this.prefsProvider,
  });

  @override
  State<ExpenseTrackerApp> createState() => _ExpenseTrackerAppState();
}

class _ExpenseTrackerAppState extends State<ExpenseTrackerApp>
    with WidgetsBindingObserver {
  static const String _cloudinaryCloudName = String.fromEnvironment(
    'CLOUDINARY_CLOUD_NAME',
  );
  static const String _cloudinaryUploadPreset = String.fromEnvironment(
    'CLOUDINARY_UPLOAD_PRESET',
  );

  static const String _prefThemeMode = 'app_theme_mode';
  static const String _prefCurrency = 'app_currency_code';

  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  final ValueNotifier<WidgetLaunchAction?> _pendingAction =
      ValueNotifier<WidgetLaunchAction?>(null);

  late final RateLimitService _rateLimitService;
  AuthService? _authService;
  late final Stream<User?> _authChanges;
  bool _hadUser = false;
  ExpenseService? _expenseService;
  FriendService? _friendService;
  late final CloudinaryService _cloudinaryService;
  late final AiExpenseService _aiExpenseService;
  late final NotificationService _notificationService;
  late final WidgetService _widgetService;
  late final VoiceAssistantService _voiceService;
  late final ShareToTrackService _shareToTrackService;
  late final BudgetService _budgetService;
  late final Future<SharedPreferences> Function() _prefsProvider;

  ThemeMode _themeMode = ThemeMode.system;

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addObserver(this);
    _prefsProvider = widget.prefsProvider ?? SharedPreferences.getInstance;
    _rateLimitService = widget.rateLimitService ?? RateLimitService();
    _budgetService = widget.budgetService ?? BudgetService();
    _voiceService = widget.voiceService ?? VoiceAssistantService();
    _shareToTrackService = widget.shareToTrackService ?? ShareToTrackService();
    unawaited(_voiceService.loadPreferences(_prefsProvider));
    unawaited(_voiceService.initTts());
    unawaited(_shareToTrackService.init());
    _cloudinaryService =
        widget.cloudinaryService ??
        CloudinaryService(
          cloudName: _cloudinaryCloudName,
          uploadPreset: _cloudinaryUploadPreset,
          rateLimitService: _rateLimitService,
        );
    _aiExpenseService =
        widget.aiExpenseService ??
        AiExpenseService(
          apiKey: '',
          proxyUri: serverEndpoint('ai'),
          maxImageBytes: 3 * 1024 * 1024,
          idTokenProvider: () async =>
              FirebaseAuth.instance.currentUser?.getIdToken(),
          cloudinaryService: _cloudinaryService,
          rateLimitService: _rateLimitService,
        );
    _notificationService = widget.notificationService ?? NotificationService();
    _widgetService = widget.widgetService ?? WidgetService();

    if (widget.firebaseInitError == null) {
      _authService =
          widget.authService ??
          AuthService(rateLimitService: _rateLimitService);
      _authChanges = _authService!.authStateChanges;
      _expenseService = widget.expenseService ?? ExpenseService();
      _friendService =
          widget.friendService ??
          FriendService(rateLimitService: _rateLimitService);
      unawaited(_loadThemePreference());
      unawaited(_bootstrapIntegrations());
    }
  }

  Future<void> _loadThemePreference() async {
    try {
      final prefs = await _prefsProvider();
      final raw = prefs.getString(_prefThemeMode);
      final resolved = ThemeMode.values.firstWhere(
        (m) => m.name == raw,
        orElse: () => ThemeMode.system,
      );
      final savedCurrency = prefs.getString(_prefCurrency);
      if (savedCurrency != null && savedCurrency.trim().isNotEmpty) {
        MoneyUtils.setCurrencyByCode(savedCurrency);
      } else {
        final detected = MoneyUtils.detectCurrencyForCountry(
          PlatformDispatcher.instance.locale.countryCode,
        );
        MoneyUtils.setCurrencyByCode(detected.code);
      }
      if (mounted && resolved != _themeMode) {
        setState(() => _themeMode = resolved);
      }
    } catch (_) {}
  }

  Future<void> _updateThemeMode(ThemeMode mode) async {
    setState(() => _themeMode = mode);
    try {
      final prefs = await _prefsProvider();
      await prefs.setString(_prefThemeMode, mode.name);
    } catch (_) {}
  }

  Future<void> _updateCurrency(AppCurrency currency) async {
    MoneyUtils.setCurrencyByCode(currency.code);
    if (mounted) setState(() {});
    try {
      final prefs = await _prefsProvider();
      await prefs.setString(_prefCurrency, currency.code);
    } catch (_) {}
  }

  Future<void> _bootstrapIntegrations() async {
    if (kIsWeb) return;
    try {
      await _notificationService.init(
        onNotificationTap: _handleNotificationPayload,
      );
      final launchPayload = await _notificationService.getLaunchPayload();
      _handleNotificationPayload(launchPayload);
    } catch (error) {
      debugPrint('Notification setup skipped: $error');
    }

    try {
      await _widgetService.init(onWidgetAction: _handleWidgetAction);
      final initialWidgetAction = await _widgetService.getInitialAction();
      if (initialWidgetAction != null) {
        _handleWidgetAction(initialWidgetAction);
      }
    } catch (error) {
      debugPrint('Widget setup skipped: $error');
    }
  }

  void _handleNotificationPayload(String? payload) {
    if (payload == NotificationService.addExpensePayload) {
      _pendingAction.value = WidgetLaunchAction.addExpense;
    }
  }

  void _handleWidgetAction(WidgetLaunchAction action) {
    _pendingAction.value = action;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      unawaited(_voiceService.stopSpeaking());
      if (_voiceService.isListening.value) {
        unawaited(_voiceService.stopListening());
      }
    }
  }

  Future<void> _handleSignOut() async {
    await _voiceService.stopSpeaking();
    await _voiceService.stopListening();
    _voiceService.lastSpokenText.value = null;
    _voiceService.currentTranscript.value = '';
    _pendingAction.value = null;
    _shareToTrackService.discardAll();
    if (_notificationService.isInitialized) {
      try {
        await _notificationService.cancelAll();
      } catch (error) {
        debugPrint('Failed to cancel notifications on sign-out: $error');
      }
    }
    await _authService?.signOut();
    try {
      await _widgetService.clearSummary();
    } catch (_) {}
    _navigatorKey.currentState?.popUntil((route) => route.isFirst);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (widget.cloudinaryService == null) _cloudinaryService.dispose();
    if (widget.aiExpenseService == null) _aiExpenseService.dispose();
    if (widget.widgetService == null) unawaited(_widgetService.dispose());
    if (widget.voiceService == null) unawaited(_voiceService.dispose());
    if (widget.shareToTrackService == null) _shareToTrackService.dispose();
    _pendingAction.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AppCurrency>(
      valueListenable: MoneyUtils.activeCurrency,
      builder: (context, activeCurrency, _) => MaterialApp(
        key: ValueKey('app_${activeCurrency.code}'),
        navigatorKey: _navigatorKey,
        title: 'Monetra',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        themeMode: _themeMode,
        home: widget.firebaseInitError != null
            ? _CenteredError(
                message:
                    'App startup configuration error:\n${widget.firebaseInitError}',
                actionLabel: 'Close',
                onAction: () {},
              )
            : StreamBuilder<User?>(
                stream: _authChanges,
                builder: (context, authSnapshot) {
                  final Widget gateChild;
                  if (authSnapshot.hasError) {
                    gateChild = _CenteredError(
                      message: 'Could not restore your account. Check your connection and sign in again.',
                      actionLabel: 'Sign out',
                      onAction: () => unawaited(_handleSignOut()),
                    );
                  } else if (authSnapshot.connectionState ==
                      ConnectionState.waiting) {
                    gateChild = const _CenteredLoader(
                      key: ValueKey('auth_waiting'),
                      message: 'Starting up...',
                    );
                  } else {
                    final firebaseUser = authSnapshot.data;
                    final signedOut = _hadUser && firebaseUser == null;
                    _hadUser = firebaseUser != null;
                    if (firebaseUser == null) {
                      if (signedOut) {
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          _navigatorKey.currentState?.popUntil(
                            (r) => r.isFirst,
                          );
                        });
                      }
                      gateChild = LoginScreen(
                        key: const ValueKey('auth_login'),
                        voiceService: _voiceService,
                        onEmailSignIn: _authService!.signInWithEmail,
                        redirectIncomplete: _redirectIncomplete,
                        onGoogleRedirect: kIsWeb
                            ? () async {
                                final prefs =
                                    await SharedPreferences.getInstance();
                                await prefs.setBool(
                                  'google_redirect_pending',
                                  true,
                                );
                                try {
                                  await _authService!.redirectToGoogle();
                                } catch (_) {
                                  await prefs.remove('google_redirect_pending');
                                  rethrow;
                                }
                              }
                            : null,
                        onGoogleSignIn: () async {
                          await _authService!.signInWithGoogle();
                        },
                      );
                    } else if (!firebaseUser.emailVerified) {
                      gateChild = VerificationPage(
                        user: firebaseUser,
                        onSignOut: _handleSignOut,
                      );
                    } else {
                      gateChild = _UserProfileGate(
                        key: ValueKey('auth_profile_${firebaseUser.uid}'),
                        uid: firebaseUser.uid,
                        authService: _authService!,
                        expenseService: _expenseService!,
                        friendService: _friendService!,
                        cloudinaryService: _cloudinaryService,
                        aiExpenseService: _aiExpenseService,
                        notificationService: _notificationService,
                        widgetService: _widgetService,
                        rateLimitService: _rateLimitService,
                        voiceService: _voiceService,
                        shareToTrackService: _shareToTrackService,
                        budgetService: _budgetService,
                        prefsProvider: _prefsProvider,
                        themeMode: _themeMode,
                        onThemeModeChanged: _updateThemeMode,
                        onCurrencyChanged: _updateCurrency,
                        pendingAction: _pendingAction,
                        onSignOut: _handleSignOut,
                      );
                    }
                  }

                  return AnimatedSwitcher(
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 320),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    child: gateChild,
                  );
                },
              ),
      ),
    );
  }
}

/// Watches `users/{uid}`, prevents infinite null-profile deadlocks, enforces
/// `@username` setup, and displays the animated startup guide on first signup.
class _UserProfileGate extends StatefulWidget {
  final String uid;
  final AuthService authService;
  final ExpenseService expenseService;
  final FriendService friendService;
  final CloudinaryService cloudinaryService;
  final AiExpenseService aiExpenseService;
  final NotificationService notificationService;
  final WidgetService widgetService;
  final RateLimitService rateLimitService;
  final VoiceAssistantService voiceService;
  final ShareToTrackService shareToTrackService;
  final BudgetService budgetService;
  final Future<SharedPreferences> Function() prefsProvider;
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeModeChanged;
  final Future<void> Function(AppCurrency) onCurrencyChanged;
  final ValueNotifier<WidgetLaunchAction?> pendingAction;
  final Future<void> Function() onSignOut;

  const _UserProfileGate({
    super.key,
    required this.uid,
    required this.authService,
    required this.expenseService,
    required this.friendService,
    required this.cloudinaryService,
    required this.aiExpenseService,
    required this.notificationService,
    required this.widgetService,
    required this.rateLimitService,
    required this.voiceService,
    required this.shareToTrackService,
    required this.budgetService,
    required this.prefsProvider,
    required this.themeMode,
    required this.onThemeModeChanged,
    required this.onCurrencyChanged,
    required this.pendingAction,
    required this.onSignOut,
  });

  @override
  State<_UserProfileGate> createState() => _UserProfileGateState();
}

class _UserProfileGateState extends State<_UserProfileGate> {
  late Stream<AppUser?> _profileStream;
  bool _replayOnboarding = false;
  bool _localOnboardingDone = false;

  @override
  void initState() {
    super.initState();
    _profileStream = widget.authService.watchUserProfile(widget.uid);
    unawaited(_loadLocalOnboardingState());
  }

  @override
  void didUpdateWidget(covariant _UserProfileGate oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.uid != widget.uid) {
      _replayOnboarding = false;
      _localOnboardingDone = false;
      _profileStream = widget.authService.watchUserProfile(widget.uid);
      unawaited(_loadLocalOnboardingState());
    }
  }

  String get _onboardingPrefKey => 'onboarding_done_${widget.uid}';

  Future<void> _loadLocalOnboardingState() async {
    try {
      final prefs = await widget.prefsProvider();
      if (mounted) {
        setState(() {
          _localOnboardingDone = prefs.getBool(_onboardingPrefKey) ?? false;
        });
      }
    } catch (_) {}
  }

  Future<void> _completeOnboarding({
    required AppUser user,
    required bool enableDailyReminder,
  }) async {
    try {
      final prefs = await widget.prefsProvider();
      await prefs.setBool('onboarding_done_${user.uid}', true);
    } catch (_) {}

    if (enableDailyReminder) {
      try {
        await widget.notificationService.ready;
        if (!widget.notificationService.isInitialized ||
            !await widget.notificationService.requestPermissions()) {
          throw StateError('Notifications unavailable');
        }
        await widget.notificationService.scheduleDailyReminder(
          hour: 21,
          minute: 0,
        );
      } catch (_) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Reminder off. Check notification access in Account & Settings.',
              ),
            ),
          );
        }
      }
    }

    try {
      await widget.authService.markOnboardingCompleted(user.uid);
    } catch (_) {}

    if (mounted && widget.uid == user.uid) {
      setState(() {
        _localOnboardingDone = true;
        _replayOnboarding = false;
      });
    }
  }

  void _retryStream() {
    setState(() {
      _profileStream = widget.authService.watchUserProfile(widget.uid);
    });
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<AppUser?>(
      stream: _profileStream,
      builder: (context, profileSnapshot) {
        final Widget gateView;
        if (profileSnapshot.hasError) {
          gateView = _CenteredError(
            key: const ValueKey('profile_error'),
            message: 'Could not load your profile. Check your connection.',
            actionLabel: 'Sign out',
            onAction: () => widget.onSignOut(),
            secondaryLabel: 'Retry',
            onSecondaryAction: _retryStream,
          );
        } else if (profileSnapshot.connectionState == ConnectionState.waiting &&
            !profileSnapshot.hasData) {
          gateView = const _CenteredLoader(
            key: ValueKey('profile_waiting'),
            message: 'Loading profile...',
          );
        } else {
          final appUser = profileSnapshot.data;
          if (appUser == null) {
            gateView = const _CenteredLoader(
              key: ValueKey('profile_setup_wait'),
              message: 'Setting up your account...',
            );
          } else {
            if (!appUser.hasUsername) {
              gateView = UsernameSetupScreen(
                key: ValueKey('username_setup_${appUser.uid}'),
                user: appUser,
                voiceService: widget.voiceService,
                onClaimUsername: (username) async {
                  if (!await confirmSharingTerms(context)) {
                    throw Exception('Accept the terms to publish your handle.');
                  }
                  final prefs = await widget.prefsProvider();
                  await prefs.setBool('sharing_v1_${appUser.uid}', true);
                  return widget.authService.claimUsername(
                    uid: appUser.uid,
                    rawUsername: username,
                  );
                },
                onCheckAvailability: (username) {
                  return widget.authService.isUsernameAvailable(
                    uid: appUser.uid,
                    rawUsername: username,
                  );
                },
                onSignOut: widget.onSignOut,
              );
            } else {
              final shouldShowOnboarding =
                  _replayOnboarding ||
                  (!appUser.hasCompletedOnboarding && !_localOnboardingDone);
              if (shouldShowOnboarding) {
                gateView = OnboardingGuideScreen(
                  key: ValueKey('onboarding_${appUser.uid}'),
                  user: appUser,
                  voiceService: widget.voiceService,
                  onComplete: ({required bool enableDailyReminder}) =>
                      _completeOnboarding(
                        user: appUser,
                        enableDailyReminder: enableDailyReminder,
                      ),
                );
              } else {
                gateView = _AuthenticatedShell(
                  key: ValueKey('shell_${appUser.uid}'),
                  user: appUser,
                  authService: widget.authService,
                  expenseService: widget.expenseService,
                  friendService: widget.friendService,
                  cloudinaryService: widget.cloudinaryService,
                  aiExpenseService: widget.aiExpenseService,
                  notificationService: widget.notificationService,
                  widgetService: widget.widgetService,
                  rateLimitService: widget.rateLimitService,
                  voiceService: widget.voiceService,
                  shareToTrackService: widget.shareToTrackService,
                  budgetService: widget.budgetService,
                  prefsProvider: widget.prefsProvider,
                  themeMode: widget.themeMode,
                  onThemeModeChanged: widget.onThemeModeChanged,
                  onCurrencyChanged: widget.onCurrencyChanged,
                  onReplayOnboarding: () async {
                    if (mounted) setState(() => _replayOnboarding = true);
                  },
                  pendingAction: widget.pendingAction,
                  onSignOut: widget.onSignOut,
                );
              }
            }
          }
        }

        return AnimatedSwitcher(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 320),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          child: gateView,
        );
      },
    );
  }
}

/// Authenticated app shell managing live Firestore streams, widget syncing,
/// reminder syncing, external quick-add deep links, and screen navigation.
class _AuthenticatedShell extends StatefulWidget {
  final AppUser user;
  final AuthService authService;
  final ExpenseService expenseService;
  final FriendService friendService;
  final CloudinaryService cloudinaryService;
  final AiExpenseService aiExpenseService;
  final NotificationService notificationService;
  final WidgetService widgetService;
  final RateLimitService rateLimitService;
  final VoiceAssistantService voiceService;
  final ShareToTrackService shareToTrackService;
  final BudgetService budgetService;
  final Future<SharedPreferences> Function() prefsProvider;
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeModeChanged;
  final Future<void> Function(AppCurrency) onCurrencyChanged;
  final Future<void> Function() onReplayOnboarding;
  final ValueNotifier<WidgetLaunchAction?> pendingAction;
  final Future<void> Function() onSignOut;

  const _AuthenticatedShell({
    super.key,
    required this.user,
    required this.authService,
    required this.expenseService,
    required this.friendService,
    required this.cloudinaryService,
    required this.aiExpenseService,
    required this.notificationService,
    required this.widgetService,
    required this.rateLimitService,
    required this.voiceService,
    required this.shareToTrackService,
    required this.budgetService,
    required this.prefsProvider,
    required this.themeMode,
    required this.onThemeModeChanged,
    required this.onCurrencyChanged,
    required this.onReplayOnboarding,
    required this.pendingAction,
    required this.onSignOut,
  });

  @override
  State<_AuthenticatedShell> createState() => _AuthenticatedShellState();
}

class _AuthenticatedShellState extends State<_AuthenticatedShell> {
  late Stream<List<Expense>> _expensesStream;
  late Stream<List<AppUser>> _friendsStream;

  Set<String>? _blocked;
  bool _blockLoadFailed = false;
  List<AppUser> _allPeople = const [];
  List<Expense> _allBills = const [];

  Future<void> _loadBlocks() async {
    final uid = widget.user.uid;
    try {
      final prefs = await widget.prefsProvider();
      final ids = (prefs.getStringList('blocked_$uid') ?? []).toSet();
      if (mounted && widget.user.uid == uid) {
        setState(() {
          _blocked = ids;
          _blockLoadFailed = false;
        });
      }
    } catch (_) {
      if (mounted && widget.user.uid == uid) {
        setState(() => _blockLoadFailed = true);
      }
    }
  }

  Future<bool> _confirmExtraction() async {
    if (!mounted) return false;
    final uid = widget.user.uid;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('Use cloud extraction?'),
        content: const Text(
          'Monetra sends this note or selected receipt, including visible payment details, through Vercel to Groq or Google Gemini. Remove private details first. You can enter expenses manually instead.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Continue'),
          ),
        ],
      ),
    );
    return mounted && widget.user.uid == uid && accepted == true;
  }

  Future<void> _requireTerms() async {
    final prefs = await widget.prefsProvider();
    final key = 'sharing_v1_${widget.user.uid}';
    if (prefs.getBool(key) == true) return;
    if (!mounted || !await confirmSharingTerms(context)) {
      throw Exception('Accept the terms to share records.');
    }
    await prefs.setBool(key, true);
  }

  Future<void> _saveExpense(Expense e) async {
    if (e.isSplit) {
      if (_blocked == null || e.participantIds.any(_blocked!.contains)) {
        throw Exception('Check your blocked partners in Sharing controls.');
      }
      await _requireTerms();
    }
    if (mounted) {
      await widget.expenseService.saveExpense(e, callerUid: widget.user.uid);
    }
  }

  void _openSharing() {
    final uid = widget.user.uid;
    Navigator.push(
      context,
      SmoothPageRoute(
        builder: (_) => SharingControls(
          uid: uid,
          people: _allPeople,
          bills: _allBills,
          blocked: _blocked ?? {},
          save: (next) async {
            final prefs = await widget.prefsProvider();
            if (!await prefs.setStringList('blocked_$uid', next.toList())) {
              throw StateError('Storage unavailable');
            }
            if (mounted && uid == widget.user.uid) {
              setState(() => _blocked = next);
            }
          },
          report: widget.aiExpenseService.reportSharedContent,
        ),
      ),
    );
  }

  List<AppUser> _latestFriends = const [];
  List<Expense> _latestExpenses = const [];
  bool _friendsInitialLoaded = false;
  bool _isOpeningExternalForm = false;
  bool _isHandlingSharedPayload = false;
  String? _lastSyncedCurrency;
  int? _lastSyncedPersonalPaise;
  int? _lastSyncedSplitNetPaise;
  bool _showSpotlightTip = false;
  int _tourReplayNonce = 0;

  String get _spotlightPrefKey => 'spotlight_dismissed_${widget.user.uid}';

  @override
  void initState() {
    super.initState();

    unawaited(_loadBlocks());
    _expensesStream = widget.expenseService.watchExpensesForUser(
      widget.user.uid,
    );
    _friendsStream = widget.friendService.watchFriends(
      widget.user.friendUids,
      currentUid: widget.user.uid,
    );

    widget.pendingAction.addListener(_onPendingActionChanged);
    widget.shareToTrackService.pendingPayload.addListener(
      _onSharedPayloadChanged,
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_syncReminderOnLaunch());
      unawaited(_loadSpotlightTip());
      unawaited(_consumePendingAction());
      unawaited(_consumeSharedPayload());
    });
  }

  @override
  void didUpdateWidget(covariant _AuthenticatedShell oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.pendingAction != widget.pendingAction) {
      oldWidget.pendingAction.removeListener(_onPendingActionChanged);
      widget.pendingAction.addListener(_onPendingActionChanged);
    }
    if (oldWidget.shareToTrackService != widget.shareToTrackService) {
      oldWidget.shareToTrackService.pendingPayload.removeListener(
        _onSharedPayloadChanged,
      );
      widget.shareToTrackService.pendingPayload.addListener(
        _onSharedPayloadChanged,
      );
    }

    if (oldWidget.user.uid != widget.user.uid) {
      _blocked = null;
      unawaited(_loadBlocks());
      _latestFriends = const [];
      _latestExpenses = const [];
      _friendsInitialLoaded = false;
      _lastSyncedPersonalPaise = null;
      _lastSyncedSplitNetPaise = null;
      _expensesStream = widget.expenseService.watchExpensesForUser(
        widget.user.uid,
      );
      _friendsStream = widget.friendService.watchFriends(
        widget.user.friendUids,
        currentUid: widget.user.uid,
      );
      unawaited(_loadSpotlightTip());
    } else if (!_sameUidList(
      oldWidget.user.friendUids,
      widget.user.friendUids,
    )) {
      _friendsStream = widget.friendService.watchFriends(
        widget.user.friendUids,
        currentUid: widget.user.uid,
      );
    }
  }

  @override
  void dispose() {
    widget.pendingAction.removeListener(_onPendingActionChanged);
    widget.shareToTrackService.pendingPayload.removeListener(
      _onSharedPayloadChanged,
    );
    super.dispose();
  }

  void _onSharedPayloadChanged() {
    if (widget.shareToTrackService.pendingPayload.value == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_consumeSharedPayload());
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> _consumeSharedPayload() async {
    if (!mounted || _isHandlingSharedPayload || _isOpeningExternalForm) return;
    final payload = widget.shareToTrackService.pendingPayload.value;
    if (payload == null) return;

    _isHandlingSharedPayload = true;
    widget.shareToTrackService.clearPending();
    Future<void>? editor;
    try {
      if (payload.isExport) {
        await _openImport(sharedText: payload.sharedText, sharedError: payload.error);
        return;
      }
      await SharedReceiptAutoSheet.show(
        context,
        payload: payload,
        currentUser: widget.user,
        voiceService: widget.voiceService,
        onParseImageBytes: (bytes, mimeType) =>
            widget.aiExpenseService.parseBillBytes(
              imageBytes: bytes,
              sharedReceipt: true,
              mimeType: mimeType,
              currentUser: widget.user,
              friends: const [],
            ),
        onParseText: (text) => widget.aiExpenseService.parseSentence(
          sentence: text,
          currentUser: widget.user,
          friends: const [],
        ),
        onSaveExpense: _saveExpense,
        generateExpenseId: widget.expenseService.generateExpenseId,
        onOpenProPlan: () => unawaited(_openProPlan()),
        onOpenEditor: (draft) {
          editor = _openEditorWithDraft(draft);
        },
      );
      await editor;
    } finally {
      await payload.release();
      _isHandlingSharedPayload = false;
      if (mounted) {
        unawaited(_consumeSharedPayload());
        unawaited(_consumePendingAction());
      }
    }
  }

  Future<void> _openEditorWithDraft(ExpenseDraft? draft) async {
    if (!mounted) return;
    final result = await Navigator.push<ExpenseFormResult>(
      context,
      SmoothPageRoute(
        builder: (_) => AddEditExpenseScreen(
          currentUser: widget.user,
          availableFriends: _latestFriends,
          aiDraft: draft,
          onPickFriend: _pickFriend,
          onAttachReceiptWithSource: widget.cloudinaryService.isConfigured
              ? (source) => widget.cloudinaryService.pickAndUploadReceipt(
                  source: source,
                  callerUid: widget.user.uid,
                  isPro: widget.user.isProActive,
                )
              : null,
          onSaveExpense: _saveExpense,
          onDeleteExpense: widget.expenseService.deleteExpense,
          generateExpenseId: widget.expenseService.generateExpenseId,
        ),
      ),
    );
    if (result?.savedExpense != null && mounted) {
      AnimatedSuccessOverlay.show(
        context,
        message: 'Saved "${result!.savedExpense!.title}"!',
      );
    }
  }

  Future<void> _loadSpotlightTip() async {
    try {
      final prefs = await widget.prefsProvider();
      final dismissed = prefs.getBool(_spotlightPrefKey) ?? false;
      if (mounted) {
        setState(() => _showSpotlightTip = !dismissed);
      }
    } catch (_) {}
  }

  Future<void> _dismissSpotlightTip() async {
    setState(() => _showSpotlightTip = false);
    try {
      final prefs = await widget.prefsProvider();
      await prefs.setBool(_spotlightPrefKey, true);
    } catch (_) {}
  }

  Future<void> _syncReminderOnLaunch() async {
    try {
      await widget.notificationService.syncSavedReminderOnLaunch();
    } catch (error) {
      debugPrint('Daily reminder sync skipped: $error');
    }
  }

  void _onPendingActionChanged() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_consumePendingAction());
    });
  }

  Future<void> _consumePendingAction() async {
    if (!mounted || _isOpeningExternalForm || _isHandlingSharedPayload) return;
    if (!_friendsInitialLoaded) return;

    final action = widget.pendingAction.value;
    if (action == null) return;

    widget.pendingAction.value = null;
    _isOpeningExternalForm = true;

    try {
      final result = await Navigator.push<ExpenseFormResult>(
        context,
        SmoothPageRoute(
          builder: (_) => AddEditExpenseScreen(
            currentUser: widget.user,
            availableFriends: _latestFriends,
            initialIsSplit: action == WidgetLaunchAction.addSplit,
            onPickFriend: _pickFriend,
            onAttachReceipt: widget.cloudinaryService.isConfigured
                ? () => widget.cloudinaryService.pickAndUploadReceipt(
                    callerUid: widget.user.uid,
                    isPro: widget.user.isProActive,
                  )
                : null,
            onAttachReceiptWithSource: widget.cloudinaryService.isConfigured
                ? (source) => widget.cloudinaryService.pickAndUploadReceipt(
                    source: source,
                    callerUid: widget.user.uid,
                    isPro: widget.user.isProActive,
                  )
                : null,
            onSaveExpense: _saveExpense,
            onDeleteExpense: widget.expenseService.deleteExpense,
            generateExpenseId: widget.expenseService.generateExpenseId,
          ),
        ),
      );

      if (result == null || !mounted) return;
      if (result.savedExpense != null) {
        AnimatedSuccessOverlay.show(
          context,
          message: 'Saved "${result.savedExpense!.title}"!',
        );
      } else if (result.deletedExpenseId != null) {
        _showMessage('Expense deleted');
      }
    } catch (_) {
      _showMessage('Could not save expense. Please try again.');
    } finally {
      _isOpeningExternalForm = false;
      if (mounted) unawaited(_consumeSharedPayload());
    }
  }

  Future<AppUser?> _pickFriend(
    BuildContext pickerContext,
    List<AppUser> alreadySelected,
  ) {
    return FriendPickerSheet.show(
      pickerContext,
      currentUser: widget.user,
      friends: _latestFriends,
      alreadySelected: alreadySelected,
      onFindByEmail: (query) async {
        final person = await widget.friendService.findUserByExactEmailOrHandle(
          query,
          callerUid: widget.user.uid,
          isPro: widget.user.isProActive,
        );
        return _blocked!.contains(person?.uid) ? null : person;
      },
    );
  }

  Future<void> _openProPlan() async {
    if (!mounted) return;
    await Navigator.push(
      context,
      SmoothPageRoute(
        builder: (_) => const SimpleMarkdownAssetScreen(
          title: 'User Guide',
          assetPath: 'docs/USER_GUIDE.md',
        ),
      ),
    );
  }

  Future<void> _openAiCoach() async {
    if (!mounted) return;
    await Navigator.push(
      context,
      SmoothPageRoute(
        builder: (_) => AiCoachScreen(
          currentUser: widget.user,
          expenses: _latestExpenses,
          friends: _latestFriends,
          aiService: widget.aiExpenseService,
          rateLimitService: widget.rateLimitService,
          voiceService: widget.voiceService,
          onOpenProPlan: () => unawaited(_openProPlan()),
        ),
      ),
    );
  }

  Future<void> _openItemizedSplit() async {
    if (!mounted) return;
    final draft = await Navigator.push<ExpenseDraft>(
      context,
      SmoothPageRoute(
        builder: (_) => ItemizedBillSplitScreen(
          currentUser: widget.user,
          availableFriends: _latestFriends,
          onScanItemized: (source) async {
            if (!await _confirmExtraction()) {
              return null;
            }
            return widget.aiExpenseService.pickAndParseItemizedBill(
              currentUser: widget.user,
              source: source,
            );
          },
          onPickFriend: _pickFriend,
        ),
      ),
    );

    if (draft == null || !mounted) return;
    final result = await Navigator.push<ExpenseFormResult>(
      context,
      SmoothPageRoute(
        builder: (_) => AddEditExpenseScreen(
          currentUser: widget.user,
          availableFriends: _latestFriends,
          aiDraft: draft,
          onPickFriend: _pickFriend,
          onAttachReceiptWithSource: widget.cloudinaryService.isConfigured
              ? (source) => widget.cloudinaryService.pickAndUploadReceipt(
                  source: source,
                  callerUid: widget.user.uid,
                  isPro: widget.user.isProActive,
                )
              : null,
          onSaveExpense: _saveExpense,
          generateExpenseId: widget.expenseService.generateExpenseId,
        ),
      ),
    );

    if (result?.savedExpense != null && mounted) {
      AnimatedSuccessOverlay.show(
        context,
        message: 'Saved "${result!.savedExpense!.title}"!',
      );
    }
  }

  Future<bool> _reviewImportedSplit(Expense row) async {
    final uid = widget.user.uid;

    Future<bool> alreadySaved() => widget.expenseService.hasImportedExpense(uid, row.id);

    if (await alreadySaved()) {
      if (mounted) _showMessage('This split is already in your ledger.');
      return true;
    }
    if (!mounted || widget.user.uid != uid) return false;
    final result = await Navigator.push<ExpenseFormResult>(
      context,
      SmoothPageRoute(
        builder: (_) => AddEditExpenseScreen(
          currentUser: widget.user,
          availableFriends: _latestFriends,
          aiDraft: ExpenseDraft(
            title: row.title,
            totalPaise: row.totalPaise,
            category: row.category,
            expenseDate: row.createdAt,
            isSplit: true,
          ),
          onPickFriend: _pickFriend,
          generateExpenseId: () => row.id,
          onSaveExpense: (expense) async {
            if (!mounted || widget.user.uid != uid) {
              throw StateError('Sign in to your account again.');
            }
            if (!expense.isSplit || expense.participantIds.length < 2) {
              throw StateError('Add a split partner before saving this bill.');
            }
            if (await alreadySaved()) {
              throw StateError('This split is already in your ledger.');
            }
            await _saveExpense(expense);
          },
        ),
      ),
    );
    return result?.savedExpense != null;
  }

  Future<void> _openImport({String? sharedText, String? sharedError}) async {
    if (!mounted) return;
    final uid = widget.user.uid;
    await Navigator.push(
      context,
      SmoothPageRoute(
        builder: (_) => ExpenseImportScreen(
          uid: uid,
          sharedText: sharedText,
          sharedError: sharedError,
          onSuggestColumns: widget.aiExpenseService.suggestImportColumns,
          onReviewSplit: _reviewImportedSplit,
          onSave: (preview) async {
            if (!mounted || widget.user.uid != uid) {
              throw StateError('Sign in to your account again.');
            }
            return widget.expenseService.importPersonalExpenses(preview, uid);
          },
        ),
      ),
    );
  }

  Future<void> _openSettings() async {
    if (!mounted) return;
    final savedReminder = await widget.notificationService
        .getSavedReminderSettings();
    if (!mounted) return;

    await Navigator.push(
      context,
      SmoothPageRoute(
        builder: (_) => SettingsScreen(
          onSharingControls: _openSharing,
          onImportExpenses: () => unawaited(_openImport()),
          onSetPassword: widget.authService.canSetGooglePassword
              ? (email, password) => widget.authService.setGooglePassword(
                  widget.user.uid,
                  email,
                  password,
                )
              : null,
          currentUser: widget.user,
          currentThemeMode: widget.themeMode,
          onThemeModeChanged: widget.onThemeModeChanged,
          onCurrencyChanged: (c) => unawaited(widget.onCurrencyChanged(c)),
          onReplayFeatureTour: () {
            if (!mounted) return;
            setState(() {
              _showSpotlightTip = true;
              _tourReplayNonce++;
            });
          },
          reminderEnabled: savedReminder.enabled,
          reminderTime: TimeOfDay(
            hour: savedReminder.hour,
            minute: savedReminder.minute,
          ),
          onReminderChanged: (enabled, time) async {
            await widget.notificationService.ready;
            if (!widget.notificationService.isInitialized) {
              throw StateError('Notifications unavailable on this device.');
            }
            if (enabled) {
              final granted = await widget.notificationService
                  .requestPermissions();
              if (!granted) {
                throw StateError(
                  'Allow notifications in device settings to enable reminders.',
                );
              }
              await widget.notificationService.scheduleDailyReminder(
                hour: time.hour,
                minute: time.minute,
              );
            } else {
              await widget.notificationService.cancelDailyReminder();
            }
          },
          onUpdateProfile: (displayName, upiId) async {
            await _requireTerms();
            await widget.authService.updateProfile(
              currentUser: widget.user,
              displayName: displayName,
              upiId: upiId,
            );
          },
          onLoadRateLimits: () => widget.rateLimitService.getAllStatuses(
            uid: widget.user.uid,
            isPro: widget.user.isProActive,
          ),
          onExportData: () =>
              widget.authService.exportUserDataJson(widget.user.uid),
          onDeleteAccount: () async {
            final signOut = widget.onSignOut;
            final uid = widget.user.uid;
            final prefsProvider = widget.prefsProvider;
            final account = widget.user;
            final service = widget.authService;
            try {
              await service.deleteAccount(account);
            } on RecentLoginRequired {
              if (!mounted) return;
              final verified = await Navigator.push<bool>(
                context,
                SmoothPageRoute<bool>(
                  builder: (_) => ConfirmIdentityPage(
                    google: service.usesGoogle,
                    verify: (password) =>
                        service.confirmIdentity(uid, password),
                  ),
                ),
              );
              if (verified != true) throw const AuthCancelledException();
              await service.deleteAccount(account);
            }
            await signOut();
            try {
              final prefs = await prefsProvider();
              await prefs.remove('receipt_ai_consent_v1_$uid');
              await prefs.remove('receipt_ai_consent_v2_$uid');
              await prefs.remove('blocked_$uid');
              await prefs.remove('sharing_v1_$uid');
              await prefs.remove('onboarding_done_$uid');
            } catch (_) {}
          },
          onReplayOnboarding: widget.onReplayOnboarding,
          onOpenProPlan: () => unawaited(_openProPlan()),
          onSignOut: widget.onSignOut,
          voiceService: widget.voiceService,
          onOpenWeeklyWrapped: () => unawaited(_openWeeklyWrapped()),
        ),
      ),
    );
  }

  Future<void> _openWeeklyWrapped() async {
    if (!mounted) return;
    final wrapped = widget.budgetService.buildWeeklyWrapped(
      expenses: _latestExpenses,
      currentUid: widget.user.uid,
    );
    await WeeklyWrappedSheet.show(
      context,
      summary: wrapped,
      voiceService: widget.voiceService,
      isProUser: widget.user.isProActive,
      onOpenProPlan: () => unawaited(_openProPlan()),
    );
  }

  void _scheduleWidgetSync(List<Expense> expenses) {
    final myUid = widget.user.uid;
    final personalTotalPaise = expenses
        .where((e) => e.participantIds.contains(myUid) && !e.isSettlement)
        .fold<int>(0, (sum, e) => sum + e.sharePaiseFor(myUid));

    final splitNetPaise = expenses
        .where((e) => e.isSplit)
        .fold<int>(0, (sum, e) => sum + e.netBalancePaiseFor(myUid));

    if (_lastSyncedCurrency == MoneyUtils.currencyCode &&
        _lastSyncedPersonalPaise == personalTotalPaise &&
        _lastSyncedSplitNetPaise == splitNetPaise) {
      return;
    }

    _lastSyncedCurrency = MoneyUtils.currencyCode;
    _lastSyncedPersonalPaise = personalTotalPaise;
    _lastSyncedSplitNetPaise = splitNetPaise;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || widget.user.uid != myUid) return;
      unawaited(
        widget.widgetService.updateSummary(
          ownerUid: myUid,
          personalTotalPaise: personalTotalPaise,
          splitNetPaise: splitNetPaise,
        ),
      );
    });
  }

  bool _sameUidList(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  void _showMessage(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  void _retryExpensesStream() {
    setState(() {
      _expensesStream = widget.expenseService.watchExpensesForUser(
        widget.user.uid,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_blockLoadFailed) {
      return _CenteredError(
        message: 'Could not load sharing preferences on this device.',
        actionLabel: 'Retry',
        onAction: _loadBlocks,
        secondaryLabel: 'Sign out',
        onSecondaryAction: widget.onSignOut,
      );
    }
    if (_blocked == null) {
      return const _CenteredLoader(message: 'Loading preferences...');
    }
    return StreamBuilder<List<AppUser>>(
      stream: _friendsStream,
      builder: (context, friendsSnapshot) {
        if (friendsSnapshot.hasData) {
          _allPeople = friendsSnapshot.data!;
          _latestFriends = _allPeople
              .where((p) => !_blocked!.contains(p.uid))
              .toList();
          if (!_friendsInitialLoaded) {
            _friendsInitialLoaded = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              unawaited(_consumePendingAction());
            });
          }
        } else if (friendsSnapshot.hasError && !_friendsInitialLoaded) {
          _friendsInitialLoaded = true;
        }

        return StreamBuilder<List<Expense>>(
          stream: _expensesStream,
          builder: (context, expensesSnapshot) {
            final Widget shellChild;
            if (expensesSnapshot.hasError) {
              shellChild = _CenteredError(
                key: const ValueKey('expenses_error'),
                message: 'Could not load expenses. Check Firestore rules & internet.',
                actionLabel: 'Retry',
                onAction: _retryExpensesStream,
                secondaryLabel: 'Sign out',
                onSecondaryAction: () => widget.onSignOut(),
              );
            } else if (expensesSnapshot.connectionState ==
                    ConnectionState.waiting &&
                !expensesSnapshot.hasData) {
              shellChild = const _CenteredLoader(
                key: ValueKey('expenses_loading'),
                message: 'Loading expenses...',
                useSkeleton: true,
              );
            } else {
              _allBills = expensesSnapshot.data ?? const [];
              final expenses = _allBills
                  .where((e) => !e.participantIds.any(_blocked!.contains))
                  .toList();
              _latestExpenses = expenses;
              _scheduleWidgetSync(expenses);

              shellChild = HomeScreen(
                key: ValueKey('home_${widget.user.uid}'),
                currentUser: widget.user,
                availableFriends: _latestFriends,
                expenses: expenses,
                onSaveExpense: _saveExpense,
                onDeleteExpense: widget.expenseService.deleteExpense,
                onPickFriend: _pickFriend,
                onAttachReceipt: widget.cloudinaryService.isConfigured
                    ? () => widget.cloudinaryService.pickAndUploadReceipt(
                        callerUid: widget.user.uid,
                        isPro: widget.user.isProActive,
                      )
                    : null,
                onAttachReceiptWithSource: widget.cloudinaryService.isConfigured
                    ? (source) => widget.cloudinaryService.pickAndUploadReceipt(
                        source: source,
                        callerUid: widget.user.uid,
                        isPro: widget.user.isProActive,
                      )
                    : null,
                onParseSentence: (sentence) async {
                  if (!await _confirmExtraction()) {
                    return null;
                  }
                  return widget.aiExpenseService.parseSentence(
                    sentence: sentence,
                    currentUser: widget.user,
                    friends: _latestFriends,
                  );
                },
                onParseMultipleSentences: (text) async {
                  if (!await _confirmExtraction()) {
                    throw Exception(
                      'No note was sent. You can enter the expense manually.',
                    );
                  }
                  return widget.aiExpenseService.parseMultipleSentences(
                    text: text,
                    currentUser: widget.user,
                    friends: _latestFriends,
                  );
                },
                onParseBillImage: () async {
                  if (!await _confirmExtraction()) {
                    return null;
                  }
                  return widget.aiExpenseService.pickAndParseBillImage(
                    currentUser: widget.user,
                    friends: _latestFriends,
                  );
                },
                onParseBillImageWithSource: (source) async {
                  if (!await _confirmExtraction()) {
                    return null;
                  }
                  return widget.aiExpenseService.pickAndParseBillImage(
                    currentUser: widget.user,
                    friends: _latestFriends,
                    source: source,
                  );
                },
                onPeekQuota: (action) => widget.rateLimitService.peekStatus(
                  uid: widget.user.uid,
                  action: action,
                  isPro: widget.user.isProActive,
                ),
                onOpenItemizedSplit: _openItemizedSplit,
                onOpenAiCoach: _openAiCoach,
                onOpenProPlan: () => unawaited(_openProPlan()),
                onOpenSettings: () => unawaited(_openSettings()),
                onRefresh: () async {
                  _retryExpensesStream();
                },
                onSignOut: widget.onSignOut,
                generateExpenseId: widget.expenseService.generateExpenseId,
                showSpotlightTip: _showSpotlightTip,
                tourReplayNonce: _tourReplayNonce,
                onDismissSpotlightTip: () => unawaited(_dismissSpotlightTip()),
                voiceService: widget.voiceService,
                budgetService: widget.budgetService,
              );
            }

            return AnimatedSwitcher(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 320),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              child: shellChild,
            );
          },
        );
      },
    );
  }
}

class _CenteredLoader extends StatelessWidget {
  final String message;
  final bool useSkeleton;

  const _CenteredLoader({
    super.key,
    required this.message,
    this.useSkeleton = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    if (useSkeleton) {
      return Scaffold(
        appBar: AppBar(title: const Text('Monetra')),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 8, 16, 8),
                    child: ShimmerBox(
                      height: 40,
                      borderRadius: BorderRadius.all(Radius.circular(20)),
                    ),
                  ),
                  const SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: EdgeInsets.symmetric(horizontal: 12),
                    child: Row(
                      children: [
                        ShimmerBox(
                          width: 78,
                          height: 32,
                          borderRadius: BorderRadius.all(Radius.circular(16)),
                        ),
                        SizedBox(width: 8),
                        ShimmerBox(
                          width: 92,
                          height: 32,
                          borderRadius: BorderRadius.all(Radius.circular(16)),
                        ),
                        SizedBox(width: 8),
                        ShimmerBox(
                          width: 92,
                          height: 32,
                          borderRadius: BorderRadius.all(Radius.circular(16)),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Card(
                    margin: EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          ShimmerBox(width: 130, height: 18),
                          SizedBox(width: 12),
                          ShimmerBox(width: 88, height: 22),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Expanded(
                    child: ExpenseListSkeleton(
                      itemCount: 6,
                      semanticsLabel: message,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Semantics(
              container: true,
              liveRegion: true,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const ExcludeSemantics(
                    child: BunnyMascotStage(
                      pose: BunnyMascotPose.hero,
                      size: 84,
                      circular: true,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const PulseGlowDot(size: 8.0),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          message,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CenteredError extends StatelessWidget {
  final String message;
  final String actionLabel;
  final VoidCallback onAction;
  final String? secondaryLabel;
  final VoidCallback? onSecondaryAction;

  const _CenteredError({
    super.key,
    required this.message,
    required this.actionLabel,
    required this.onAction,
    this.secondaryLabel,
    this.onSecondaryAction,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AccessibleErrorBanner(message: message),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    alignment: WrapAlignment.center,
                    children: [
                      FilledButton(
                        onPressed: onAction,
                        child: Text(actionLabel),
                      ),
                      if (secondaryLabel != null && onSecondaryAction != null)
                        OutlinedButton(
                          onPressed: onSecondaryAction,
                          child: Text(secondaryLabel!),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
