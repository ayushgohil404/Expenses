import '../utils/money_utils.dart';

/// Subscription tier assigned to an [AppUser].
enum SubscriptionTier {
  free,
  pro,
}

/// Billing cadence for Monetra Pro plans.
enum ProBillingCycle {
  monthly,
  yearly,
  lifetime,
}

/// Checkout rail used to unlock or renew Monetra Pro.
enum ProCheckoutMethod {
  googlePlay,
  directUpi,
}

/// Compile-time switch (`--dart-define=PLAY_STORE_ONLY=true`) that restricts Pro
/// unlock checkout exclusively to Google Play Billing for Play Console builds.
const bool kPlayStoreOnly = bool.fromEnvironment('PLAY_STORE_ONLY');

/// Immutable catalog entry describing a Pro plan option.
class PlanOffer {
  final ProBillingCycle cycle;
  final String id;
  final String title;
  final String subtitle;
  final int pricePaise;
  final int? durationDays;
  final String? badgeText;

  const PlanOffer({
    required this.cycle,
    required this.id,
    required this.title,
    required this.subtitle,
    required this.pricePaise,
    required this.durationDays,
    this.badgeText,
  });

  /// Canonical Google Play Console / App Store product identifier for this plan.
  ///
  /// - `monetra_pro_monthly` & `monetra_pro_yearly` are recurring subscriptions.
  /// - `monetra_pro_lifetime` is a one-time non-consumable in-app product.
  String get storeProductId => switch (cycle) {
        ProBillingCycle.monthly => 'monetra_pro_monthly',
        ProBillingCycle.yearly => 'monetra_pro_yearly',
        ProBillingCycle.lifetime => 'monetra_pro_lifetime',
      };

  /// Whether this tier bills as a store subscription rather than a one-time pass.
  bool get isSubscription => cycle != ProBillingCycle.lifetime;

  String get localizedSubtitle => switch (cycle) {
        ProBillingCycle.monthly =>
          MoneyUtils.isInrActive ? subtitle : 'Flexible 30-day Pro pass',
        ProBillingCycle.yearly => MoneyUtils.isInrActive
            ? subtitle
            : '365 days • ${MoneyUtils.formatAmount(3325)}/month equivalent',
        ProBillingCycle.lifetime => subtitle,
      };

  static const Set<String> storeProductIds = {
    'monetra_pro_monthly',
    'monetra_pro_yearly',
    'monetra_pro_lifetime',
  };

  static const List<PlanOffer> catalog = [
    PlanOffer(
      cycle: ProBillingCycle.monthly,
      id: 'pro_monthly',
      title: 'Pro Monthly',
      subtitle: 'Flexible 30-day access • Google Play or UPI',
      pricePaise: 4900, // ₹49.00
      durationDays: 30,
    ),
    PlanOffer(
      cycle: ProBillingCycle.yearly,
      id: 'pro_yearly',
      title: 'Pro Annual',
      subtitle: '365 days • ₹33.25/month equivalent',
      pricePaise: 39900, // ₹399.00
      durationDays: 365,
      badgeText: 'Save 32%',
    ),
    PlanOffer(
      cycle: ProBillingCycle.lifetime,
      id: 'pro_lifetime',
      title: 'Pro Lifetime Pass',
      subtitle: 'One-time unlock, lifetime access',
      pricePaise: 99900, // ₹999.00
      durationDays: null,
      badgeText: 'Best Value',
    ),
  ];

  static PlanOffer byCycle(ProBillingCycle cycle) {
    return catalog.firstWhere((offer) => offer.cycle == cycle);
  }

  static PlanOffer? byStoreProductId(String productId) {
    final cleaned = productId.trim();
    for (final offer in catalog) {
      if (offer.storeProductId == cleaned || offer.id == cleaned) {
        return offer;
      }
    }
    return null;
  }
}

/// Verification lifecycle for Direct NPCI UPI orders.
enum PaymentOrderStatus {
  pending,
  submitted,
  verified,
  rejected,
  expired,
}

/// Firestore-backed order record stored under `paymentOrders/{orderId}`.
class PaymentOrder {
  final String orderId;
  final String uid;
  final String planId;
  final ProBillingCycle cycle;
  final int amountPaise;
  final String payeeVpa;
  final String payeeName;
  final String transactionNote;
  final PaymentOrderStatus status;
  final String? utr;
  final String? upiAppUsed;
  final String? proofScreenshotUrl;
  final String? rejectionReason;
  final DateTime createdAt;
  final DateTime? updatedAt;
  final DateTime? verifiedAt;

  const PaymentOrder({
    required this.orderId,
    required this.uid,
    required this.planId,
    required this.cycle,
    required this.amountPaise,
    required this.payeeVpa,
    required this.payeeName,
    required this.transactionNote,
    required this.status,
    required this.createdAt,
    this.utr,
    this.upiAppUsed,
    this.proofScreenshotUrl,
    this.rejectionReason,
    this.updatedAt,
    this.verifiedAt,
  });

  PaymentOrder copyWith({
    PaymentOrderStatus? status,
    String? utr,
    String? upiAppUsed,
    String? proofScreenshotUrl,
    String? rejectionReason,
    DateTime? updatedAt,
    DateTime? verifiedAt,
  }) {
    return PaymentOrder(
      orderId: orderId,
      uid: uid,
      planId: planId,
      cycle: cycle,
      amountPaise: amountPaise,
      payeeVpa: payeeVpa,
      payeeName: payeeName,
      transactionNote: transactionNote,
      status: status ?? this.status,
      createdAt: createdAt,
      utr: utr ?? this.utr,
      upiAppUsed: upiAppUsed ?? this.upiAppUsed,
      proofScreenshotUrl: proofScreenshotUrl ?? this.proofScreenshotUrl,
      rejectionReason: rejectionReason ?? this.rejectionReason,
      updatedAt: updatedAt ?? this.updatedAt,
      verifiedAt: verifiedAt ?? this.verifiedAt,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'orderId': orderId,
      'uid': uid,
      'planId': planId,
      'cycle': cycle.name,
      'amountPaise': amountPaise,
      'payeeVpa': payeeVpa,
      'payeeName': payeeName,
      'transactionNote': transactionNote,
      'status': status.name,
      'utr': utr,
      'upiAppUsed': upiAppUsed,
      'proofScreenshotUrl': proofScreenshotUrl,
      'rejectionReason': rejectionReason,
      'createdAt': createdAt.millisecondsSinceEpoch,
      'updatedAt': updatedAt?.millisecondsSinceEpoch,
      'verifiedAt': verifiedAt?.millisecondsSinceEpoch,
    };
  }

  factory PaymentOrder.fromMap(Map<String, dynamic> map, {String? documentId}) {
    final rawCycle = map['cycle'];
    final cycle = ProBillingCycle.values.firstWhere(
      (c) => c.name == rawCycle,
      orElse: () => ProBillingCycle.monthly,
    );

    final rawStatus = map['status'];
    final status = PaymentOrderStatus.values.firstWhere(
      (s) => s.name == rawStatus,
      orElse: () => PaymentOrderStatus.pending,
    );

    DateTime? parseOptDate(dynamic raw) {
      if (raw is num) {
        return DateTime.fromMillisecondsSinceEpoch(raw.toInt());
      }
      return null;
    }

    return PaymentOrder(
      orderId: documentId ?? (map['orderId'] is String ? map['orderId'] as String : ''),
      uid: map['uid'] is String ? map['uid'] as String : '',
      planId: map['planId'] is String ? map['planId'] as String : 'pro_monthly',
      cycle: cycle,
      amountPaise: map['amountPaise'] is num ? (map['amountPaise'] as num).toInt() : 0,
      payeeVpa: map['payeeVpa'] is String ? map['payeeVpa'] as String : '',
      payeeName: map['payeeName'] is String ? map['payeeName'] as String : '',
      transactionNote:
          map['transactionNote'] is String ? map['transactionNote'] as String : '',
      status: status,
      utr: map['utr'] is String ? map['utr'] as String : null,
      upiAppUsed: map['upiAppUsed'] is String ? map['upiAppUsed'] as String : null,
      proofScreenshotUrl: map['proofScreenshotUrl'] is String
          ? map['proofScreenshotUrl'] as String
          : null,
      rejectionReason:
          map['rejectionReason'] is String ? map['rejectionReason'] as String : null,
      createdAt: parseOptDate(map['createdAt']) ?? DateTime.now(),
      updatedAt: parseOptDate(map['updatedAt']),
      verifiedAt: parseOptDate(map['verifiedAt']),
    );
  }
}
