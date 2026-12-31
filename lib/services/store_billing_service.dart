import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/app_user.dart';
import '../models/subscription_plan.dart';
import 'rate_limit_service.dart';

/// Platform billing abstraction allowing deterministic widget & unit tests
/// without requiring live Google Play / StoreKit native channels.
abstract class StoreBillingGateway {
  Stream<List<PurchaseDetails>> get purchaseStream;
  Future<bool> isAvailable();
  Future<ProductDetailsResponse> queryProductDetails(Set<String> identifiers);
  Future<bool> buyNonConsumable({required PurchaseParam purchaseParam});
  Future<void> completePurchase(PurchaseDetails purchase);
  Future<void> restorePurchases({String? applicationUserName});
}

class _PluginStoreBillingGateway implements StoreBillingGateway {
  InAppPurchase get _iap => InAppPurchase.instance;

  @override
  Stream<List<PurchaseDetails>> get purchaseStream => _iap.purchaseStream;

  @override
  Future<bool> isAvailable() => _iap.isAvailable();

  @override
  Future<ProductDetailsResponse> queryProductDetails(Set<String> identifiers) =>
      _iap.queryProductDetails(identifiers);

  @override
  Future<bool> buyNonConsumable({required PurchaseParam purchaseParam}) =>
      _iap.buyNonConsumable(purchaseParam: purchaseParam);

  @override
  Future<void> completePurchase(PurchaseDetails purchase) =>
      _iap.completePurchase(purchase);

  @override
  Future<void> restorePurchases({String? applicationUserName}) =>
      _iap.restorePurchases(applicationUserName: applicationUserName);
}

/// Immutable snapshot of Google Play / App Store billing readiness and active flow.
class StoreBillingState {
  final bool storeAvailable;
  final bool isLoadingCatalog;
  final bool isPurchasing;
  final bool isRestoring;
  final Map<ProBillingCycle, ProductDetails> productsByCycle;
  final Set<String> notFoundProductIds;
  final String? activeProductId;
  final ProBillingCycle? lastUnlockedCycle;
  final String? statusMessage;
  final String? errorMessage;

  const StoreBillingState({
    this.storeAvailable = false,
    this.isLoadingCatalog = false,
    this.isPurchasing = false,
    this.isRestoring = false,
    this.productsByCycle = const {},
    this.notFoundProductIds = const {},
    this.activeProductId,
    this.lastUnlockedCycle,
    this.statusMessage,
    this.errorMessage,
  });

  bool get isBusy => isLoadingCatalog || isPurchasing || isRestoring;
  bool get hasLoadedProducts => productsByCycle.isNotEmpty;

  StoreBillingState copyWith({
    bool? storeAvailable,
    bool? isLoadingCatalog,
    bool? isPurchasing,
    bool? isRestoring,
    Map<ProBillingCycle, ProductDetails>? productsByCycle,
    Set<String>? notFoundProductIds,
    String? activeProductId,
    bool clearActiveProduct = false,
    ProBillingCycle? lastUnlockedCycle,
    String? statusMessage,
    bool clearStatus = false,
    String? errorMessage,
    bool clearError = false,
  }) {
    return StoreBillingState(
      storeAvailable: storeAvailable ?? this.storeAvailable,
      isLoadingCatalog: isLoadingCatalog ?? this.isLoadingCatalog,
      isPurchasing: isPurchasing ?? this.isPurchasing,
      isRestoring: isRestoring ?? this.isRestoring,
      productsByCycle: productsByCycle ?? this.productsByCycle,
      notFoundProductIds: notFoundProductIds ?? this.notFoundProductIds,
      activeProductId:
          clearActiveProduct ? null : (activeProductId ?? this.activeProductId),
      lastUnlockedCycle: lastUnlockedCycle ?? this.lastUnlockedCycle,
      statusMessage: clearStatus ? null : (statusMessage ?? this.statusMessage),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

/// Manages Google Play Billing (`in_app_purchase`) subscriptions & lifetime pass.
///
/// Product IDs configured for Google Play Console & App Store Connect:
/// - `monetra_pro_monthly` (recurring 1-month subscription)
/// - `monetra_pro_yearly` (recurring 1-year subscription)
/// - `monetra_pro_lifetime` (non-consumable one-time purchase)
///
/// Server receipt verification posts the Firebase Auth ID token and Play
/// `serverVerificationData` (`purchaseToken`) to [verifyEndpoint]
/// (`verifyGooglePlayPurchase` Cloud Function), preventing client-side Pro
/// spoofing and completing acknowledgement only after validation.
class StoreBillingService {
  StoreBillingService({
    this._gateway,
    http.Client? httpClient,
    this._rateLimitService,
    this._idTokenProvider,
    this._onDebugVerifyFallback,
    Future<bool> Function(Uri uri)? urlLauncher,
    String? verifyEndpoint,
    bool enableStoreChannel = true,
  })  : _enableStoreChannel = enableStoreChannel && !_isUnsupportedDesktop,
        _httpClient = httpClient ?? http.Client(),
        _urlLauncher = urlLauncher ?? _defaultLaunchUri,
        _verifyEndpointOverride = (verifyEndpoint ?? '').trim();

  static const String _envVerifyEndpoint =
      String.fromEnvironment('PLAY_VERIFY_ENDPOINT');

  static bool get _isUnsupportedDesktop {
    if (kIsWeb) return true;
    return defaultTargetPlatform != TargetPlatform.android &&
        defaultTargetPlatform != TargetPlatform.iOS &&
        defaultTargetPlatform != TargetPlatform.macOS;
  }

  static Future<bool> _defaultLaunchUri(Uri uri) =>
      launchUrl(uri, mode: LaunchMode.externalApplication);

  final bool _enableStoreChannel;
  StoreBillingGateway? _gateway;
  final http.Client _httpClient;
  final RateLimitService? _rateLimitService;
  final Future<String?> Function()? _idTokenProvider;
  final Future<void> Function(ProBillingCycle cycle, PurchaseDetails purchase)?
      _onDebugVerifyFallback;
  final Future<bool> Function(Uri uri) _urlLauncher;
  final String _verifyEndpointOverride;

  final ValueNotifier<StoreBillingState> state =
      ValueNotifier<StoreBillingState>(const StoreBillingState());

  StreamSubscription<List<PurchaseDetails>>? _purchaseSub;
  String? _activeBuyerUid;
  bool _initialized = false;

  StoreBillingGateway? get _resolvedGateway {
    if (_gateway != null) return _gateway;
    if (!_enableStoreChannel) return null;
    _gateway = _PluginStoreBillingGateway();
    return _gateway;
  }

  bool get isSupportedPlatform => _resolvedGateway != null;

  String get _resolvedVerifyEndpoint {
    if (_verifyEndpointOverride.isNotEmpty) return _verifyEndpointOverride;
    if (_envVerifyEndpoint.trim().isNotEmpty) return _envVerifyEndpoint.trim();
    if (Firebase.apps.isNotEmpty) {
      final projectId = Firebase.app().options.projectId;
      if (projectId.trim().isNotEmpty) {
        return 'https://us-central1-$projectId.cloudfunctions.net/verifyGooglePlayPurchase';
      }
    }
    return '';
  }

  bool get hasVerifyEndpoint => _resolvedVerifyEndpoint.isNotEmpty;

  /// Attaches the purchase stream listener early in the app lifecycle and queries
  /// localized store product prices when supported by the host platform.
  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;

    final gw = _resolvedGateway;
    if (gw == null) return;

    _purchaseSub ??= gw.purchaseStream.listen(
      (purchases) => unawaited(_handlePurchaseUpdates(purchases)),
      onError: (Object error) {
        state.value = state.value.copyWith(
          isPurchasing: false,
          isRestoring: false,
          clearActiveProduct: true,
          errorMessage: 'Google Play billing stream error: $error',
        );
      },
    );

    await refreshCatalog();
  }

  /// Queries Google Play / App Store for localized pricing & availability.
  Future<void> refreshCatalog() async {
    final gw = _resolvedGateway;
    if (gw == null) {
      state.value = state.value.copyWith(
        storeAvailable: false,
        isLoadingCatalog: false,
      );
      return;
    }

    state.value = state.value.copyWith(
      isLoadingCatalog: true,
      clearError: true,
    );

    try {
      final available = await gw.isAvailable();
      if (!available) {
        state.value = state.value.copyWith(
          storeAvailable: false,
          isLoadingCatalog: false,
          productsByCycle: const {},
        );
        return;
      }

      final response = await gw.queryProductDetails(PlanOffer.storeProductIds);
      final map = <ProBillingCycle, ProductDetails>{};
      for (final product in response.productDetails) {
        final offer = PlanOffer.byStoreProductId(product.id);
        if (offer != null) {
          map[offer.cycle] = product;
        }
      }

      state.value = state.value.copyWith(
        storeAvailable: true,
        isLoadingCatalog: false,
        productsByCycle: map,
        notFoundProductIds: response.notFoundIDs.toSet(),
        errorMessage: response.error?.message,
        clearError: response.error == null,
      );
    } catch (e) {
      state.value = state.value.copyWith(
        storeAvailable: false,
        isLoadingCatalog: false,
        errorMessage: 'Could not query store catalog: $e',
      );
    }
  }

  /// Starts a Google Play / App Store purchase flow for [offer].
  Future<bool> purchasePlan({
    required AppUser currentUser,
    required PlanOffer offer,
  }) async {
    await init();
    final gw = _resolvedGateway;
    if (gw == null) {
      state.value = state.value.copyWith(
        errorMessage:
            'Google Play billing is available on Android builds installed from Google Play.',
        clearStatus: true,
      );
      return false;
    }

    if (state.value.isPurchasing || state.value.isRestoring) {
      return false;
    }

    _activeBuyerUid = currentUser.uid;

    if (!state.value.storeAvailable ||
        !state.value.productsByCycle.containsKey(offer.cycle)) {
      await refreshCatalog();
    }

    final product = state.value.productsByCycle[offer.cycle];
    if (!state.value.storeAvailable || product == null) {
      state.value = state.value.copyWith(
        errorMessage:
            'Product "${offer.storeProductId}" is not live on this device yet. Upload this build to Play Console Internal Testing and activate SKU "${offer.storeProductId}"${kPlayStoreOnly ? '.' : ', or switch to Direct UPI.'}',
        clearStatus: true,
      );
      return false;
    }

    try {
      await _rateLimitService?.checkAndConsume(
        uid: currentUser.uid,
        isPro: currentUser.isProActive,
        action: RateLimitedAction.upiOrderCreate,
      );
    } on RateLimitException catch (e) {
      state.value = state.value.copyWith(
        errorMessage: e.message,
        clearStatus: true,
      );
      return false;
    }

    state.value = state.value.copyWith(
      isPurchasing: true,
      activeProductId: product.id,
      statusMessage: 'Opening Google Play checkout for ${offer.title}...',
      clearError: true,
    );

    try {
      final launched = await gw.buyNonConsumable(
        purchaseParam: PurchaseParam(
          productDetails: product,
          applicationUserName: currentUser.uid,
        ),
      );
      if (!launched) {
        state.value = state.value.copyWith(
          isPurchasing: false,
          clearActiveProduct: true,
          errorMessage: 'Google Play checkout could not be started.',
          clearStatus: true,
        );
      }
      return launched;
    } catch (e) {
      state.value = state.value.copyWith(
        isPurchasing: false,
        clearActiveProduct: true,
        errorMessage: 'Google Play checkout error: $e',
        clearStatus: true,
      );
      return false;
    }
  }

  /// Restores previously purchased subscriptions / lifetime passes for this account.
  Future<void> restorePurchases({required AppUser currentUser}) async {
    await init();
    final gw = _resolvedGateway;
    if (gw == null) {
      state.value = state.value.copyWith(
        errorMessage:
            'Store purchase restoration requires Android Google Play or App Store.',
        clearStatus: true,
      );
      return;
    }

    _activeBuyerUid = currentUser.uid;
    state.value = state.value.copyWith(
      isRestoring: true,
      statusMessage: 'Checking Google Play purchase history...',
      clearError: true,
    );

    try {
      await gw.restorePurchases(applicationUserName: currentUser.uid);
      if (state.value.isRestoring && state.value.lastUnlockedCycle == null) {
        state.value = state.value.copyWith(
          isRestoring: false,
          statusMessage:
              'Restore check finished. Active store purchases sync automatically.',
        );
      }
    } catch (e) {
      state.value = state.value.copyWith(
        isRestoring: false,
        errorMessage: 'Could not restore purchases: $e',
        clearStatus: true,
      );
    }
  }

  /// Opens Google Play Subscriptions Management so users can cancel or modify plans.
  Future<bool> openPlaySubscriptionCenter() async {
    final uri = Uri.parse(
      'https://play.google.com/store/account/subscriptions',
    );
    return _urlLauncher(uri);
  }

  Future<void> _handlePurchaseUpdates(List<PurchaseDetails> purchases) async {
    final gw = _resolvedGateway;
    if (gw == null) return;

    for (final purchase in purchases) {
      switch (purchase.status) {
        case PurchaseStatus.pending:
          state.value = state.value.copyWith(
            isPurchasing: true,
            activeProductId: purchase.productID,
            statusMessage:
                'Google Play payment is pending confirmation. Pro unlocks as soon as it clears.',
            clearError: true,
          );
          break;

        case PurchaseStatus.canceled:
          state.value = state.value.copyWith(
            isPurchasing: false,
            isRestoring: false,
            clearActiveProduct: true,
            statusMessage: 'Google Play checkout was cancelled.',
            clearError: true,
          );
          if (purchase.pendingCompletePurchase) {
            await gw.completePurchase(purchase);
          }
          break;

        case PurchaseStatus.error:
          state.value = state.value.copyWith(
            isPurchasing: false,
            isRestoring: false,
            clearActiveProduct: true,
            errorMessage: purchase.error?.message ??
                'Google Play purchase failed (${purchase.error?.code ?? 'unknown'}).',
            clearStatus: true,
          );
          if (purchase.pendingCompletePurchase) {
            await gw.completePurchase(purchase);
          }
          break;

        case PurchaseStatus.purchased:
        case PurchaseStatus.restored:
          await _verifyAndCompletePurchase(gw, purchase);
          break;
      }
    }
  }

  Future<void> _verifyAndCompletePurchase(
    StoreBillingGateway gw,
    PurchaseDetails purchase,
  ) async {
    final offer = PlanOffer.byStoreProductId(purchase.productID);
    if (offer == null) {
      state.value = state.value.copyWith(
        isPurchasing: false,
        isRestoring: false,
        clearActiveProduct: true,
        errorMessage: 'Unrecognized store product: ${purchase.productID}',
      );
      return;
    }

    final verified = await _verifyWithBackend(offer, purchase);
    if (!verified) {
      // Leave pendingCompletePurchase unfinished in production if backend failed
      // temporarily so Play re-delivers cleanly on retry, except debug QA fallback.
      return;
    }

    if (purchase.pendingCompletePurchase) {
      await gw.completePurchase(purchase);
    }

    state.value = state.value.copyWith(
      isPurchasing: false,
      isRestoring: false,
      clearActiveProduct: true,
      lastUnlockedCycle: offer.cycle,
      statusMessage: '${offer.title} unlocked via Google Play!',
      clearError: true,
    );
  }

  Future<bool> _verifyWithBackend(
    PlanOffer offer,
    PurchaseDetails purchase,
  ) async {
    final endpoint = _resolvedVerifyEndpoint;
    if (endpoint.isEmpty) {
      if (kDebugMode && _onDebugVerifyFallback != null) {
        await _onDebugVerifyFallback(offer.cycle, purchase);
        return true;
      }
      state.value = state.value.copyWith(
        isPurchasing: false,
        isRestoring: false,
        clearActiveProduct: true,
        errorMessage:
            'Receipt received (${purchase.purchaseID ?? offer.storeProductId}), but backend Play verification endpoint is not configured.',
        clearStatus: true,
      );
      return false;
    }

    try {
      String? token;
      if (_idTokenProvider != null) {
        token = await _idTokenProvider();
      } else if (Firebase.apps.isNotEmpty) {
        token = await FirebaseAuth.instance.currentUser?.getIdToken();
      }

      if (token == null || token.trim().isEmpty) {
        if (kDebugMode && _onDebugVerifyFallback != null) {
          await _onDebugVerifyFallback(offer.cycle, purchase);
          return true;
        }
        state.value = state.value.copyWith(
          isPurchasing: false,
          isRestoring: false,
          clearActiveProduct: true,
          errorMessage: 'Sign in required to verify Google Play purchase.',
          clearStatus: true,
        );
        return false;
      }

      final resp = await _httpClient
          .post(
            Uri.parse(endpoint),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
            body: jsonEncode({
              'uid': _activeBuyerUid,
              'productId': offer.storeProductId,
              'planId': offer.id,
              'cycle': offer.cycle.name,
              'isSubscription': offer.isSubscription,
              'purchaseId': purchase.purchaseID,
              'purchaseToken': purchase.verificationData.serverVerificationData,
              'localVerificationData':
                  purchase.verificationData.localVerificationData,
              'source': purchase.verificationData.source,
            }),
          )
          .timeout(const Duration(seconds: 15));

      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        return true;
      }

      String serverMsg = 'Server verification returned HTTP ${resp.statusCode}';
      try {
        final decoded = jsonDecode(resp.body);
        if (decoded is Map && decoded['error'] is String) {
          serverMsg = decoded['error'] as String;
        }
      } catch (_) {}

      state.value = state.value.copyWith(
        isPurchasing: false,
        isRestoring: false,
        clearActiveProduct: true,
        errorMessage: serverMsg,
        clearStatus: true,
      );
      return false;
    } catch (e) {
      if (kDebugMode && _onDebugVerifyFallback != null) {
        await _onDebugVerifyFallback(offer.cycle, purchase);
        return true;
      }
      state.value = state.value.copyWith(
        isPurchasing: false,
        isRestoring: false,
        clearActiveProduct: true,
        errorMessage:
            'Could not reach Play receipt verification server: $e',
        clearStatus: true,
      );
      return false;
    }
  }

  /// Exposed for unit testing store stream updates directly.
  @visibleForTesting
  Future<void> debugProcessPurchasesForTest(List<PurchaseDetails> purchases) =>
      _handlePurchaseUpdates(purchases);

  void dispose() {
    unawaited(_purchaseSub?.cancel());
    state.dispose();
  }
}
