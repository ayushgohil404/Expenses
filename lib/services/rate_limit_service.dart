import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Actions protected by client + Firestore rate limiting.
enum RateLimitedAction {
  aiTextParse('AI Quick Entry', 'AI sentence parses'),
  aiBillScan('AI Bill Scanner', 'AI receipt scans'),
  aiInsights('AI Coach & Splits', 'AI insights & itemized splits'),
  receiptUpload('Receipt Vault', 'receipt image uploads'),
  friendEmailLookup('Friend Search', 'email & handle lookups'),
  upiOrderCreate('UPI Checkout', 'payment order creations'),
  upiUtrSubmit('UTR Verification', 'UTR verification attempts');

  final String shortTitle;
  final String pluralLabel;

  const RateLimitedAction(this.shortTitle, this.pluralLabel);
}

/// Quota rules for a specific action & subscription tier.
class RateLimitQuota {
  final int windowLimit;
  final Duration windowDuration;
  final int dailyLimit;

  const RateLimitQuota({
    required this.windowLimit,
    required this.windowDuration,
    required this.dailyLimit,
  });
}

/// Outcome returned by [RateLimitService.checkAndConsume] or [peekStatus].
class RateLimitStatus {
  final RateLimitedAction action;
  final bool allowed;
  final int usedToday;
  final int dailyLimit;
  final int remainingToday;
  final Duration? retryAfter;
  final String? reason;
  final bool isUpgradeEligible;

  const RateLimitStatus({
    required this.action,
    required this.allowed,
    required this.usedToday,
    required this.dailyLimit,
    required this.remainingToday,
    this.retryAfter,
    this.reason,
    this.isUpgradeEligible = false,
  });
}

/// Exception thrown when a user or caller exceeds a rate or quota limit.
class RateLimitException implements Exception {
  final RateLimitStatus status;
  final String message;

  RateLimitException(this.status)
      : message = status.reason ??
            'Rate limit reached for ${status.action.shortTitle}. Please wait before trying again.';

  @override
  String toString() => message;
}

/// Sliding-window burst + persistent daily quota limiter per user & tier.
///
/// Enforces limits locally in `SharedPreferences` (and mirrors daily counters
/// into `users/{uid}/rateLimits/{yyyy-MM-dd}` when Firestore is attached) so
/// throttling works offline, avoids UI abuse, and complements server rules.
class RateLimitService {
  RateLimitService({
    this._firestore,
    Future<SharedPreferences> Function()? prefsProvider,
    DateTime Function()? nowProvider,
    this.syncToFirestore = true,
  })  : _prefsProvider = prefsProvider ?? SharedPreferences.getInstance,
        _now = nowProvider ?? DateTime.now;

  final FirebaseFirestore? _firestore;
  final Future<SharedPreferences> Function() _prefsProvider;
  final DateTime Function() _now;
  final bool syncToFirestore;

  final Map<String, List<DateTime>> _burstBuckets = {};

  static RateLimitQuota quotaFor(
    RateLimitedAction action, {
    required bool isPro,
  }) {
    switch (action) {
      case RateLimitedAction.aiTextParse:
        return isPro
            ? const RateLimitQuota(
                windowLimit: 12,
                windowDuration: Duration(minutes: 1),
                dailyLimit: 100,
              )
            : const RateLimitQuota(
                windowLimit: 3,
                windowDuration: Duration(minutes: 1),
                dailyLimit: 8,
              );
      case RateLimitedAction.aiBillScan:
        return isPro
            ? const RateLimitQuota(
                windowLimit: 8,
                windowDuration: Duration(minutes: 1),
                dailyLimit: 60,
              )
            : const RateLimitQuota(
                windowLimit: 2,
                windowDuration: Duration(minutes: 1),
                dailyLimit: 4,
              );
      case RateLimitedAction.aiInsights:
        return isPro
            ? const RateLimitQuota(
                windowLimit: 10,
                windowDuration: Duration(minutes: 1),
                dailyLimit: 50,
              )
            : const RateLimitQuota(
                windowLimit: 2,
                windowDuration: Duration(minutes: 1),
                dailyLimit: 3,
              );
      case RateLimitedAction.receiptUpload:
        return isPro
            ? const RateLimitQuota(
                windowLimit: 15,
                windowDuration: Duration(minutes: 1),
                dailyLimit: 100,
              )
            : const RateLimitQuota(
                windowLimit: 4,
                windowDuration: Duration(minutes: 1),
                dailyLimit: 10,
              );
      case RateLimitedAction.friendEmailLookup:
        return isPro
            ? const RateLimitQuota(
                windowLimit: 10,
                windowDuration: Duration(minutes: 1),
                dailyLimit: 60,
              )
            : const RateLimitQuota(
                windowLimit: 5,
                windowDuration: Duration(minutes: 1),
                dailyLimit: 20,
              );
      case RateLimitedAction.upiOrderCreate:
        return const RateLimitQuota(
          windowLimit: 2,
          windowDuration: Duration(minutes: 1),
          dailyLimit: 15,
        );
      case RateLimitedAction.upiUtrSubmit:
        return const RateLimitQuota(
          windowLimit: 2,
          windowDuration: Duration(minutes: 1),
          dailyLimit: 10,
        );
    }
  }

  /// Checks burst + daily limits without consuming a unit.
  Future<RateLimitStatus> peekStatus({
    required String uid,
    required RateLimitedAction action,
    required bool isPro,
  }) async {
    final now = _now();
    final quota = quotaFor(action, isPro: isPro);
    final dayKey = _dayKey(now);
    final counts = await _readDayCounts(uid: uid, dayKey: dayKey);
    final usedToday = counts[action.name] ?? 0;

    final bucketKey = '${uid}_${action.name}';
    final events = _pruneBucket(_burstBuckets[bucketKey] ?? [], now, quota);
    _burstBuckets[bucketKey] = events;

    if (usedToday >= quota.dailyLimit) {
      final tomorrow = DateTime(now.year, now.month, now.day + 1);
      final isUpgrade = !isPro &&
          (action == RateLimitedAction.aiTextParse ||
              action == RateLimitedAction.aiBillScan ||
              action == RateLimitedAction.aiInsights ||
              action == RateLimitedAction.receiptUpload);
      return RateLimitStatus(
        action: action,
        allowed: false,
        usedToday: usedToday,
        dailyLimit: quota.dailyLimit,
        remainingToday: 0,
        retryAfter: tomorrow.difference(now),
        reason: isUpgrade
            ? 'Daily Free limit reached (${quota.dailyLimit} ${action.pluralLabel}/day). Upgrade to Pro for higher limits.'
            : 'Daily limit reached (${quota.dailyLimit} ${action.pluralLabel}/day). Resets tomorrow.',
        isUpgradeEligible: isUpgrade,
      );
    }

    if (events.length >= quota.windowLimit) {
      final oldest = events.first;
      final wait = oldest.add(quota.windowDuration).difference(now);
      final secs = wait.inSeconds.clamp(1, quota.windowDuration.inSeconds);
      return RateLimitStatus(
        action: action,
        allowed: false,
        usedToday: usedToday,
        dailyLimit: quota.dailyLimit,
        remainingToday: (quota.dailyLimit - usedToday).clamp(0, quota.dailyLimit),
        retryAfter: Duration(seconds: secs),
        reason:
            'Too many ${action.pluralLabel} right now. Please wait ${secs}s before retrying.',
      );
    }

    return RateLimitStatus(
      action: action,
      allowed: true,
      usedToday: usedToday,
      dailyLimit: quota.dailyLimit,
      remainingToday: (quota.dailyLimit - usedToday).clamp(0, quota.dailyLimit),
    );
  }

  /// Checks limits and atomically records one unit of consumption if allowed.
  /// Throws [RateLimitException] when throttled or over daily quota.
  Future<RateLimitStatus> checkAndConsume({
    required String uid,
    required RateLimitedAction action,
    required bool isPro,
  }) async {
    final status = await peekStatus(uid: uid, action: action, isPro: isPro);
    if (!status.allowed) {
      throw RateLimitException(status);
    }

    final now = _now();
    final quota = quotaFor(action, isPro: isPro);
    final dayKey = _dayKey(now);
    final bucketKey = '${uid}_${action.name}';

    final events = _pruneBucket(_burstBuckets[bucketKey] ?? [], now, quota)
      ..add(now);
    _burstBuckets[bucketKey] = events;

    final counts = await _readDayCounts(uid: uid, dayKey: dayKey);
    final newCount = (counts[action.name] ?? 0) + 1;
    counts[action.name] = newCount;
    await _writeDayCounts(uid: uid, dayKey: dayKey, counts: counts);

    if (syncToFirestore && _firestore != null && uid.isNotEmpty) {
      _syncCountToFirestore(uid: uid, dayKey: dayKey, action: action);
    }

    return RateLimitStatus(
      action: action,
      allowed: true,
      usedToday: newCount,
      dailyLimit: quota.dailyLimit,
      remainingToday: (quota.dailyLimit - newCount).clamp(0, quota.dailyLimit),
    );
  }

  /// Refunds one daily credit if a downstream network call fails unexpectedly.
  Future<void> refundOnFailure({
    required String uid,
    required RateLimitedAction action,
  }) async {
    final now = _now();
    final dayKey = _dayKey(now);
    final counts = await _readDayCounts(uid: uid, dayKey: dayKey);
    final current = counts[action.name] ?? 0;
    if (current > 0) {
      counts[action.name] = current - 1;
      await _writeDayCounts(uid: uid, dayKey: dayKey, counts: counts);
    }
    final bucketKey = '${uid}_${action.name}';
    final events = _burstBuckets[bucketKey];
    if (events != null && events.isNotEmpty) {
      events.removeLast();
    }
  }

  /// Returns current usage snapshots for all actions (used in Settings dashboard).
  Future<List<RateLimitStatus>> getAllStatuses({
    required String uid,
    required bool isPro,
  }) async {
    final results = <RateLimitStatus>[];
    for (final action in RateLimitedAction.values) {
      results.add(await peekStatus(uid: uid, action: action, isPro: isPro));
    }
    return results;
  }

  List<DateTime> _pruneBucket(
    List<DateTime> events,
    DateTime now,
    RateLimitQuota quota,
  ) {
    final cutoff = now.subtract(quota.windowDuration);
    return events.where((t) => t.isAfter(cutoff)).toList();
  }

  String _dayKey(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  String _prefsKey(String uid, String dayKey) => 'rate_limits_${uid}_$dayKey';

  Future<Map<String, int>> _readDayCounts({
    required String uid,
    required String dayKey,
  }) async {
    try {
      final prefs = await _prefsProvider();
      final raw = prefs.getString(_prefsKey(uid, dayKey));
      if (raw == null || raw.isEmpty) return {};
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      return decoded.map(
        (k, v) => MapEntry(k.toString(), v is num ? v.toInt() : 0),
      );
    } catch (_) {
      return {};
    }
  }

  Future<void> _writeDayCounts({
    required String uid,
    required String dayKey,
    required Map<String, int> counts,
  }) async {
    try {
      final prefs = await _prefsProvider();
      await prefs.setString(_prefsKey(uid, dayKey), jsonEncode(counts));
    } catch (error) {
      debugPrint('RateLimitService local persist skipped: $error');
    }
  }

  void _syncCountToFirestore({
    required String uid,
    required String dayKey,
    required RateLimitedAction action,
  }) {
    final docRef = _firestore!
        .collection('users')
        .doc(uid)
        .collection('rateLimits')
        .doc(dayKey);
    docRef
        .set({
          action.name: FieldValue.increment(1),
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true))
        .catchError((Object error) {
      debugPrint('RateLimitService Firestore mirror skipped: $error');
    });
  }
}
