import 'subscription_plan.dart';

/// User profile model stored in Firestore `users/{uid}`.
class AppUser {
  final String uid;
  final String email;
  final String? username;
  final String displayName;
  final List<String> friendUids;
  final SubscriptionTier planTier;
  final ProBillingCycle? planCycle;
  final DateTime? planExpiresAt;
  final bool hasCompletedOnboarding;
  final String? upiId;
  final DateTime? createdAt;

  const AppUser({
    required this.uid,
    required this.email,
    this.username,
    required this.displayName,
    this.friendUids = const [],
    this.planTier = SubscriptionTier.free,
    this.planCycle,
    this.planExpiresAt,
    this.hasCompletedOnboarding = false,
    this.upiId,
    this.createdAt,
  });

  bool get hasUsername => username != null && username!.trim().isNotEmpty;

  String get handleLabel => hasUsername ? '@$username' : email;

  /// True when user has an active Pro subscription (lifetime or unexpired).
  bool get isProActive {
    if (planTier != SubscriptionTier.pro) return false;
    if (planExpiresAt == null) return true;
    return planExpiresAt!.isAfter(DateTime.now());
  }

  bool matchesFriendSearch(String rawQuery) {
    final query = rawQuery.trim().toLowerCase().replaceFirst('@', '');
    if (query.isEmpty) return true;
    final matchesUsername = username?.toLowerCase().contains(query) ?? false;
    final matchesEmail = email.toLowerCase().contains(query);
    final matchesName = displayName.toLowerCase().contains(query);
    return matchesUsername || matchesEmail || matchesName;
  }

  AppUser copyWith({
    String? uid,
    String? email,
    String? username,
    String? displayName,
    List<String>? friendUids,
    SubscriptionTier? planTier,
    ProBillingCycle? planCycle,
    DateTime? planExpiresAt,
    bool? hasCompletedOnboarding,
    String? upiId,
    DateTime? createdAt,
  }) {
    return AppUser(
      uid: uid ?? this.uid,
      email: email ?? this.email,
      username: username ?? this.username,
      displayName: displayName ?? this.displayName,
      friendUids: friendUids ?? this.friendUids,
      planTier: planTier ?? this.planTier,
      planCycle: planCycle ?? this.planCycle,
      planExpiresAt: planExpiresAt ?? this.planExpiresAt,
      hasCompletedOnboarding:
          hasCompletedOnboarding ?? this.hasCompletedOnboarding,
      upiId: upiId ?? this.upiId,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'uid': uid,
      'email': email.trim().toLowerCase(),
      'username': username?.trim().toLowerCase(),
      'displayName': displayName.trim(),
      'friendUids': friendUids,
      'planTier': planTier.name,
      if (planCycle != null) 'planCycle': planCycle!.name,
      if (planExpiresAt != null)
        'planExpiresAt': planExpiresAt!.millisecondsSinceEpoch,
      'hasCompletedOnboarding': hasCompletedOnboarding,
      if (upiId != null && upiId!.trim().isNotEmpty) 'upiId': upiId!.trim(),
      if (createdAt != null) 'createdAt': createdAt!.millisecondsSinceEpoch,
    };
  }

  factory AppUser.fromMap(Map<String, dynamic> map, {String? documentId}) {
    final rawFriends = map['friendUids'];
    final parsedFriends = rawFriends is List
        ? rawFriends.whereType<String>().map((s) => s.trim()).where((s) => s.isNotEmpty).toList()
        : const <String>[];

    final rawTier = map['planTier'];
    final tier = SubscriptionTier.values.firstWhere(
      (t) => t.name == rawTier,
      orElse: () => SubscriptionTier.free,
    );

    ProBillingCycle? cycle;
    if (map['planCycle'] is String) {
      for (final c in ProBillingCycle.values) {
        if (c.name == map['planCycle']) {
          cycle = c;
          break;
        }
      }
    }

    final rawExpires = map['planExpiresAt'];
    final expiresAt = rawExpires is num
        ? DateTime.fromMillisecondsSinceEpoch(rawExpires.toInt())
        : null;

    final rawCreated = map['createdAt'];
    final createdAt = rawCreated is num
        ? DateTime.fromMillisecondsSinceEpoch(rawCreated.toInt())
        : null;

    final rawName = map['displayName'] is String
        ? (map['displayName'] as String).trim()
        : '';

    return AppUser(
      uid: documentId ?? (map['uid'] is String ? map['uid'] as String : ''),
      email: (map['email'] is String ? map['email'] as String : '')
          .trim()
          .toLowerCase(),
      username: map['username'] is String
          ? (map['username'] as String).trim().toLowerCase()
          : null,
      displayName: rawName.isNotEmpty ? rawName : 'User',
      friendUids: parsedFriends,
      planTier: tier,
      planCycle: cycle,
      planExpiresAt: expiresAt,
      hasCompletedOnboarding: map['hasCompletedOnboarding'] is bool
          ? map['hasCompletedOnboarding'] as bool
          : false,
      upiId: map['upiId'] is String ? (map['upiId'] as String).trim() : null,
      createdAt: createdAt,
    );
  }
}
