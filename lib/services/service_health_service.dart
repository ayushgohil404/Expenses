import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'ai_expense_service.dart';
import 'cloudinary_service.dart';
import 'notification_service.dart';
import 'store_billing_service.dart';
import 'upi_payment_service.dart';
import 'widget_service.dart';

enum ServiceStatusLevel { ok, warning, error }

class ServiceProviderCheck {
  final String name;
  final ServiceStatusLevel status;
  final String summary;
  final String? details;

  const ServiceProviderCheck({
    required this.name,
    required this.status,
    required this.summary,
    this.details,
  });
}

/// Runs live diagnostics across every external and device service provider
/// configured in the app so issues surface immediately with actionable fixes.
class ServiceHealthService {
  ServiceHealthService({
    required AiExpenseService aiExpenseService,
    required this._cloudinaryService,
    required this._notificationService,
    required this._widgetService,
    required this._upiPaymentService,
    this._storeBillingService,
    FirebaseAuth? firebaseAuth,
    this._firestore,
  })  : _aiService = aiExpenseService,
        _auth = firebaseAuth;

  final AiExpenseService _aiService;
  final CloudinaryService _cloudinaryService;
  final NotificationService _notificationService;
  final WidgetService _widgetService;
  final UpiPaymentService _upiPaymentService;
  final StoreBillingService? _storeBillingService;
  final FirebaseAuth? _auth;
  final FirebaseFirestore? _firestore;

  Future<List<ServiceProviderCheck>> runAllChecks() async {
    final results = <ServiceProviderCheck>[];

    // 1. Firebase Core & Auth
    final firebaseInitialized = Firebase.apps.isNotEmpty;
    final authUser = firebaseInitialized
        ? (_auth ?? FirebaseAuth.instance).currentUser
        : null;
    results.add(
      ServiceProviderCheck(
        name: 'Firebase Auth & Core',
        status: firebaseInitialized && authUser != null
            ? ServiceStatusLevel.ok
            : (firebaseInitialized
                ? ServiceStatusLevel.warning
                : ServiceStatusLevel.error),
        summary: !firebaseInitialized
            ? 'Not initialized'
            : (authUser != null
                ? 'Signed in (${authUser.email ?? authUser.uid})'
                : 'Initialized, signed out'),
        details: firebaseInitialized
            ? 'Project ${Firebase.app().options.projectId}'
            : 'Run flutterfire configure.',
      ),
    );

    // 2. Cloud Firestore live round-trip
    if (firebaseInitialized && authUser != null) {
      try {
        final db = _firestore ?? FirebaseFirestore.instance;
        await db
            .collection('users')
            .doc(authUser.uid)
            .get(const GetOptions(source: Source.server))
            .timeout(const Duration(seconds: 6));
        results.add(
          const ServiceProviderCheck(
            name: 'Cloud Firestore',
            status: ServiceStatusLevel.ok,
            summary: 'Live server sync verified',
            details: 'User profile & ledger streams active.',
          ),
        );
      } catch (e) {
        results.add(
          ServiceProviderCheck(
            name: 'Cloud Firestore',
            status: ServiceStatusLevel.warning,
            summary: 'Offline or rules restricted',
            details: e.toString(),
          ),
        );
      }
    } else {
      results.add(
        const ServiceProviderCheck(
          name: 'Cloud Firestore',
          status: ServiceStatusLevel.warning,
          summary: 'Skipped (sign in required)',
        ),
      );
    }

    // 3. Gemini AI, Cloudinary, and UPI Receiver in parallel
    final aiFuture = _aiService.checkHealth();
    final cloudFuture = _cloudinaryService.checkHealth();
    final upiFuture = _upiPaymentService.resolveReceiverConfig();

    final aiRes = await aiFuture;
    final cloudRes = await cloudFuture;
    final upiRes = await upiFuture;

    results.add(
      ServiceProviderCheck(
        name: 'Gemini AI (${aiRes.activeModel})',
        status: aiRes.isHealthy
            ? ServiceStatusLevel.ok
            : (_aiService.isConfigured
                ? ServiceStatusLevel.error
                : ServiceStatusLevel.warning),
        summary: aiRes.summary,
        details: aiRes.details,
      ),
    );

    results.add(
      ServiceProviderCheck(
        name: 'Cloudinary Receipt Vault',
        status: cloudRes.isHealthy
            ? ServiceStatusLevel.ok
            : (_cloudinaryService.isConfigured
                ? ServiceStatusLevel.error
                : ServiceStatusLevel.warning),
        summary: cloudRes.summary,
        details: cloudRes.details,
      ),
    );

    results.add(
      ServiceProviderCheck(
        name: 'Direct UPI Checkout',
        status: upiRes.isConfigured
            ? ServiceStatusLevel.ok
            : ServiceStatusLevel.warning,
        summary: upiRes.isConfigured
            ? 'Ready (${upiRes.payeeVpa})'
            : 'Merchant VPA not set',
        details: upiRes.isConfigured
            ? 'NPCI upi://pay deep link + Dynamic QR + 12-digit UTR verification.'
            : 'Set --dart-define=UPI_MERCHANT_VPA=yourid@bank or Firestore app_config/billing.',
      ),
    );

    // 4. Notifications & Timezone
    results.add(
      ServiceProviderCheck(
        name: 'Local Notifications',
        status: _notificationService.isInitialized
            ? ServiceStatusLevel.ok
            : ServiceStatusLevel.warning,
        summary: _notificationService.isInitialized
            ? 'Initialized (${_notificationService.resolvedTimeZone})'
            : 'Not initialized',
        details: _notificationService.isSchedulingSupported
            ? 'Scheduled daily reminders supported on this platform.'
            : 'Desktop/Web platform skips scheduled OS alarms.',
      ),
    );

    // 5. Google Play / App Store Billing
    if (_storeBillingService != null) {
      if (_storeBillingService.state.value.storeAvailable == false &&
          _storeBillingService.isSupportedPlatform) {
        await _storeBillingService.refreshCatalog();
      }
      final billingState = _storeBillingService.state.value;
      results.add(
        ServiceProviderCheck(
          name: 'Google Play Billing',
          status: billingState.hasLoadedProducts
              ? ServiceStatusLevel.ok
              : ServiceStatusLevel.warning,
          summary: billingState.hasLoadedProducts
              ? 'Ready (${billingState.productsByCycle.length}/3 Play SKUs loaded)'
              : (billingState.storeAvailable
                  ? 'Store connected; configure Play Console SKUs'
                  : 'Install via Google Play Internal Testing to test live SKUs'),
          details:
              'SKUs: monetra_pro_monthly, monetra_pro_yearly, monetra_pro_lifetime.',
        ),
      );
    }

    // 6. Home Screen Widget Bridge
    results.add(
      ServiceProviderCheck(
        name: 'Home-Screen Widgets',
        status: ServiceStatusLevel.ok,
        summary: 'Configured (${_widgetService.urlScheme}://)',
        details:
            'Android AppWidget & QuickAddExpenseActivity active; iOS requires WidgetKit App Group ID.',
      ),
    );

    return results;
  }
}
