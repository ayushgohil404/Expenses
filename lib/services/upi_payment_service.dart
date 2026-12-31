import 'dart:math';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/subscription_plan.dart';
import '../utils/money_utils.dart';
import 'rate_limit_service.dart';

/// Supported UPI app intents on Android & iOS.
enum UpiAppOption {
  any('Any UPI App', 'upi', 'pay'),
  gpay('Google Pay', 'tez', 'upi/pay'),
  phonepe('PhonePe', 'phonepe', 'pay'),
  paytm('Paytm', 'paytmmp', 'pay');

  final String label;
  final String scheme;
  final String path;

  const UpiAppOption(this.label, this.scheme, this.path);
}

/// Runtime merchant UPI configuration (from `--dart-define` or Firestore `app_config/billing`).
class UpiReceiverConfig {
  final String payeeVpa;
  final String payeeName;
  final String? merchantCode;

  const UpiReceiverConfig({
    required this.payeeVpa,
    required this.payeeName,
    this.merchantCode,
  });

  static final RegExp vpaPattern = RegExp(r'^[a-zA-Z0-9.\-_]{2,}@[a-zA-Z]{2,}$');

  bool get isConfigured =>
      payeeVpa.trim().isNotEmpty && vpaPattern.hasMatch(payeeVpa.trim());
}

/// Direct NPCI UPI payment gateway & order lifecycle service.
///
/// Uses NPCI standard `upi://pay` deep links + Dynamic UPI QR codes paired
/// with Firestore-tracked order IDs (`tr`), 12-digit UTR anti-replay
/// (`utrLocks/{utr}`), and optional Cloud Function webhook verification
/// (`verifyUpiWebhook`) to activate Pro plans.
class UpiPaymentService {
  UpiPaymentService({
    FirebaseFirestore? firestore,
    this._rateLimitService,
    String defaultPayeeVpa = '',
    String defaultPayeeName = 'Monetra Pro',
    String defaultMerchantCode = '',
  })  : _firestore = firestore ?? FirebaseFirestore.instance,
        _defaultPayeeVpa = defaultPayeeVpa.trim(),
        _defaultPayeeName = defaultPayeeName.trim().isNotEmpty
            ? defaultPayeeName.trim()
            : 'Monetra Pro',
        _defaultMerchantCode = defaultMerchantCode.trim();

  final FirebaseFirestore _firestore;
  final RateLimitService? _rateLimitService;
  final String _defaultPayeeVpa;
  final String _defaultPayeeName;
  final String _defaultMerchantCode;

  static final RegExp utrPattern = RegExp(r'^\d{12}$');

  CollectionReference<Map<String, dynamic>> get _ordersRef =>
      _firestore.collection('paymentOrders');

  CollectionReference<Map<String, dynamic>> get _utrLocksRef =>
      _firestore.collection('utrLocks');

  CollectionReference<Map<String, dynamic>> get _usersRef =>
      _firestore.collection('users');

  /// Resolves active merchant VPA config from Firestore `app_config/billing`
  /// first, falling back to compile-time `--dart-define` values.
  Future<UpiReceiverConfig> resolveReceiverConfig() async {
    try {
      final doc = await _firestore.collection('app_config').doc('billing').get();
      final data = doc.data();
      if (doc.exists && data != null) {
        final vpa = (data['payeeVpa'] as String? ?? '').trim();
        final name = (data['payeeName'] as String? ?? '').trim();
        final mc = (data['merchantCode'] as String? ?? '').trim();
        if (UpiReceiverConfig.vpaPattern.hasMatch(vpa)) {
          return UpiReceiverConfig(
            payeeVpa: vpa,
            payeeName: name.isNotEmpty ? name : _defaultPayeeName,
            merchantCode: mc.isNotEmpty ? mc : null,
          );
        }
      }
    } catch (_) {
      // Fall back cleanly to compile-time config if offline or unconfigured.
    }

    return UpiReceiverConfig(
      payeeVpa: _defaultPayeeVpa,
      payeeName: _defaultPayeeName,
      merchantCode:
          _defaultMerchantCode.isNotEmpty ? _defaultMerchantCode : null,
    );
  }

  /// Builds an NPCI-compliant UPI Deep Link / QR payload string.
  Uri buildUpiUri({
    required String payeeVpa,
    required String payeeName,
    required int amountPaise,
    required String transactionRef,
    required String transactionNote,
    String? merchantCode,
    UpiAppOption app = UpiAppOption.any,
  }) {
    final amountStr = MoneyUtils.formatForInput(amountPaise);
    final query = <String, String>{
      'pa': payeeVpa.trim(),
      'pn': payeeName.trim(),
      'tr': transactionRef.trim(),
      'tn': transactionNote.trim(),
      'am': amountStr,
      'cu': 'INR',
      if (merchantCode != null && merchantCode.trim().isNotEmpty)
        'mc': merchantCode.trim(),
    };

    if (app == UpiAppOption.gpay) {
      return Uri(
        scheme: app.scheme,
        host: 'upi',
        path: '/pay',
        queryParameters: query,
      );
    }
    return Uri(
      scheme: app.scheme,
      host: app.path,
      queryParameters: query,
    );
  }

  /// Builds a peer-to-peer UPI settle-up URI when settling balances with a friend.
  Uri buildPeerSettleUri({
    required String friendUpiId,
    required String friendName,
    required int amountPaise,
    required String note,
  }) {
    final ref = 'SETTLE${DateTime.now().millisecondsSinceEpoch}';
    return buildUpiUri(
      payeeVpa: friendUpiId,
      payeeName: friendName,
      amountPaise: amountPaise,
      transactionRef: ref,
      transactionNote: note,
    );
  }

  /// Launches the requested UPI app (falling back to generic `upi://pay` if needed).
  Future<bool> launchUpiApp(Uri primaryUri, {Uri? fallbackUri}) async {
    try {
      if (await canLaunchUrl(primaryUri)) {
        final launched = await launchUrl(
          primaryUri,
          mode: LaunchMode.externalApplication,
        );
        if (launched) return true;
      }
      if (fallbackUri != null &&
          fallbackUri != primaryUri &&
          await canLaunchUrl(fallbackUri)) {
        return await launchUrl(
          fallbackUri,
          mode: LaunchMode.externalApplication,
        );
      }
    } catch (error) {
      debugPrint('UPI app launch error: $error');
    }
    return false;
  }

  /// Creates a tracked Firestore order before opening the UPI app or rendering QR.
  Future<PaymentOrder> createPaymentOrder({
    required String uid,
    required PlanOffer offer,
    required UpiReceiverConfig receiver,
  }) async {
    if (!receiver.isConfigured) {
      throw Exception(
        'Merchant UPI VPA is not configured. Set --dart-define=UPI_MERCHANT_VPA or app_config/billing.',
      );
    }

    if (_rateLimitService != null) {
      await _rateLimitService.checkAndConsume(
        uid: uid,
        action: RateLimitedAction.upiOrderCreate,
        isPro: false,
      );
    }

    final rand = Random.secure().nextInt(9000) + 1000;
    final orderId = 'EXP${DateTime.now().millisecondsSinceEpoch}$rand';
    final now = DateTime.now();

    final order = PaymentOrder(
      orderId: orderId,
      uid: uid,
      planId: offer.id,
      cycle: offer.cycle,
      amountPaise: offer.pricePaise,
      payeeVpa: receiver.payeeVpa.trim(),
      payeeName: receiver.payeeName.trim(),
      transactionNote: '${offer.title} ($orderId)',
      status: PaymentOrderStatus.pending,
      createdAt: now,
      updatedAt: now,
    );

    await _ordersRef.doc(orderId).set({
      ...order.toMap(),
      'serverUpdatedAt': FieldValue.serverTimestamp(),
    });

    return order;
  }

  /// Submits a 12-digit UTR reference with anti-replay lock (`utrLocks/{utr}`).
  Future<PaymentOrder> submitUtrProof({
    required PaymentOrder order,
    required String rawUtr,
    String? upiAppUsed,
    String? proofScreenshotUrl,
  }) async {
    final cleanedUtr = rawUtr.replaceAll(RegExp(r'\s+'), '').trim();
    if (!utrPattern.hasMatch(cleanedUtr)) {
      throw Exception('Enter a valid 12-digit numeric UPI UTR / Reference ID.');
    }

    if (_rateLimitService != null) {
      await _rateLimitService.checkAndConsume(
        uid: order.uid,
        action: RateLimitedAction.upiUtrSubmit,
        isPro: false,
      );
    }

    final orderRef = _ordersRef.doc(order.orderId);
    final utrLockRef = _utrLocksRef.doc(cleanedUtr);
    final now = DateTime.now();

    await _firestore.runTransaction((tx) async {
      final utrSnap = await tx.get(utrLockRef);
      if (utrSnap.exists && utrSnap.data() != null) {
        final existingOrderId = utrSnap.data()!['orderId'] as String?;
        if (existingOrderId != order.orderId) {
          throw Exception(
            'This 12-digit UTR has already been used for another order.',
          );
        }
      }

      final orderSnap = await tx.get(orderRef);
      if (!orderSnap.exists || orderSnap.data() == null) {
        throw Exception('Order not found. Please generate a new UPI order.');
      }

      final currentStatus = orderSnap.data()!['status'] as String?;
      if (currentStatus == PaymentOrderStatus.verified.name) {
        return;
      }

      tx.set(utrLockRef, {
        'utr': cleanedUtr,
        'orderId': order.orderId,
        'uid': order.uid,
        'amountPaise': order.amountPaise,
        'createdAt': FieldValue.serverTimestamp(),
      });

      tx.set(
        orderRef,
        {
          'status': PaymentOrderStatus.submitted.name,
          'utr': cleanedUtr,
          'upiAppUsed': ?upiAppUsed,
          'proofScreenshotUrl': ?proofScreenshotUrl,
          'updatedAt': now.millisecondsSinceEpoch,
          'serverUpdatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
    });

    return order.copyWith(
      status: PaymentOrderStatus.submitted,
      utr: cleanedUtr,
      upiAppUsed: upiAppUsed,
      proofScreenshotUrl: proofScreenshotUrl,
      updatedAt: now,
    );
  }

  /// Streams a user's recent payment orders (client-sorted to avoid extra index setup).
  Stream<List<PaymentOrder>> watchOrdersForUser(String uid) {
    return _ordersRef
        .where('uid', isEqualTo: uid)
        .limit(20)
        .snapshots()
        .map((snap) {
      final list = snap.docs
          .map((d) => PaymentOrder.fromMap(d.data(), documentId: d.id))
          .toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return list;
    });
  }

  /// Debug-only QA helper simulating server webhook verification.
  /// Strictly throws [StateError] in profile/release builds so clients can never
  /// self-promote to Pro in production.
  Future<void> debugSimulateWebhookVerification(PaymentOrder order) async {
    if (!kDebugMode) {
      throw StateError(
        'Sandbox verification is disabled in release builds. Use Cloud Function verifyUpiWebhook.',
      );
    }

    final offer = PlanOffer.byCycle(order.cycle);
    final now = DateTime.now();
    final expiresAt = offer.durationDays == null
        ? null
        : now.add(Duration(days: offer.durationDays!));

    final batch = _firestore.batch();
    batch.set(
      _ordersRef.doc(order.orderId),
      {
        'status': PaymentOrderStatus.verified.name,
        'verifiedAt': now.millisecondsSinceEpoch,
        'updatedAt': now.millisecondsSinceEpoch,
        'serverUpdatedAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );
    batch.set(
      _usersRef.doc(order.uid),
      {
        'planTier': SubscriptionTier.pro.name,
        'planCycle': order.cycle.name,
        'planExpiresAt': expiresAt?.millisecondsSinceEpoch,
      },
      SetOptions(merge: true),
    );
    await batch.commit();
  }
}
