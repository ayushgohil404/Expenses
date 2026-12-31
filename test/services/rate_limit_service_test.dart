import 'package:expenses/services/rate_limit_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late DateTime now;
  late RateLimitService service;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    now = DateTime(2026, 6, 15, 10, 0, 0);
    service = RateLimitService(
      nowProvider: () => now,
      syncToFirestore: false,
    );
  });

  group('RateLimitService.quotaFor', () {
    test('provides higher burst and daily quotas for Pro users', () {
      for (final action in [
        RateLimitedAction.aiTextParse,
        RateLimitedAction.aiBillScan,
        RateLimitedAction.aiInsights,
        RateLimitedAction.receiptUpload,
        RateLimitedAction.friendEmailLookup,
      ]) {
        final free = RateLimitService.quotaFor(action, isPro: false);
        final pro = RateLimitService.quotaFor(action, isPro: true);
        expect(pro.dailyLimit, greaterThan(free.dailyLimit));
        expect(pro.windowLimit, greaterThan(free.windowLimit));
      }
    });

    test('keeps payment order and UTR limits identical across tiers', () {
      final orderFree = RateLimitService.quotaFor(
        RateLimitedAction.upiOrderCreate,
        isPro: false,
      );
      final orderPro = RateLimitService.quotaFor(
        RateLimitedAction.upiOrderCreate,
        isPro: true,
      );
      expect(orderFree.dailyLimit, orderPro.dailyLimit);
      expect(orderFree.windowLimit, orderPro.windowLimit);
    });
  });

  group('RateLimitService daily quotas (Free vs Pro)', () {
    test('enforces Free daily quota and marks upgrade eligibility', () async {
      // aiInsights Free: windowLimit = 2/min, dailyLimit = 3/day.
      for (var i = 0; i < 3; i++) {
        final status = await service.checkAndConsume(
          uid: 'user_free',
          action: RateLimitedAction.aiInsights,
          isPro: false,
        );
        expect(status.allowed, isTrue);
        expect(status.usedToday, i + 1);
        expect(status.remainingToday, 3 - (i + 1));
        now = now.add(const Duration(seconds: 65));
      }

      final peek = await service.peekStatus(
        uid: 'user_free',
        action: RateLimitedAction.aiInsights,
        isPro: false,
      );
      expect(peek.allowed, isFalse);
      expect(peek.usedToday, 3);
      expect(peek.remainingToday, 0);
      expect(peek.isUpgradeEligible, isTrue);
      expect(peek.reason, contains('Daily Free limit reached'));

      await expectLater(
        service.checkAndConsume(
          uid: 'user_free',
          action: RateLimitedAction.aiInsights,
          isPro: false,
        ),
        throwsA(
          isA<RateLimitException>().having(
            (e) => e.status.isUpgradeEligible,
            'isUpgradeEligible',
            isTrue,
          ),
        ),
      );
    });

    test('allows Pro user beyond Free daily quota', () async {
      // aiInsights Pro: dailyLimit = 50/day, windowLimit = 10/min.
      for (var i = 0; i < 5; i++) {
        final status = await service.checkAndConsume(
          uid: 'user_pro',
          action: RateLimitedAction.aiInsights,
          isPro: true,
        );
        expect(status.allowed, isTrue);
        expect(status.dailyLimit, 50);
        expect(status.usedToday, i + 1);
        expect(status.remainingToday, 50 - (i + 1));
      }
    });

    test('marks non-AI payment actions as not upgrade-eligible on daily cap',
        () async {
      for (var i = 0; i < 15; i++) {
        await service.checkAndConsume(
          uid: 'user_upi',
          action: RateLimitedAction.upiOrderCreate,
          isPro: false,
        );
        now = now.add(const Duration(seconds: 65));
      }

      await expectLater(
        service.checkAndConsume(
          uid: 'user_upi',
          action: RateLimitedAction.upiOrderCreate,
          isPro: false,
        ),
        throwsA(
          isA<RateLimitException>()
              .having((e) => e.status.isUpgradeEligible, 'isUpgradeEligible', isFalse)
              .having((e) => e.status.reason, 'reason', contains('Resets tomorrow')),
        ),
      );
    });

    test('resets daily counter when date rolls over to next day', () async {
      for (var i = 0; i < 3; i++) {
        await service.checkAndConsume(
          uid: 'user_rollover',
          action: RateLimitedAction.aiInsights,
          isPro: false,
        );
        now = now.add(const Duration(seconds: 65));
      }

      final blockedToday = await service.peekStatus(
        uid: 'user_rollover',
        action: RateLimitedAction.aiInsights,
        isPro: false,
      );
      expect(blockedToday.allowed, isFalse);

      now = DateTime(2026, 6, 16, 0, 1, 0);
      final resetTomorrow = await service.checkAndConsume(
        uid: 'user_rollover',
        action: RateLimitedAction.aiInsights,
        isPro: false,
      );
      expect(resetTomorrow.allowed, isTrue);
      expect(resetTomorrow.usedToday, 1);
      expect(resetTomorrow.remainingToday, 2);
    });
  });

  group('RateLimitService sliding-window burst limits', () {
    test('throttles burst calls within 1 minute and recovers after window',
        () async {
      // aiTextParse Free: windowLimit = 3 per 1 minute, dailyLimit = 8.
      await service.checkAndConsume(
        uid: 'burst_user',
        action: RateLimitedAction.aiTextParse,
        isPro: false,
      );
      now = now.add(const Duration(seconds: 10));
      await service.checkAndConsume(
        uid: 'burst_user',
        action: RateLimitedAction.aiTextParse,
        isPro: false,
      );
      now = now.add(const Duration(seconds: 10));
      await service.checkAndConsume(
        uid: 'burst_user',
        action: RateLimitedAction.aiTextParse,
        isPro: false,
      );

      // At t=30s, all 3 timestamps (0s, 10s, 20s) are still inside 1-min window.
      now = now.add(const Duration(seconds: 10));
      await expectLater(
        service.checkAndConsume(
          uid: 'burst_user',
          action: RateLimitedAction.aiTextParse,
          isPro: false,
        ),
        throwsA(
          isA<RateLimitException>()
              .having((e) => e.status.isUpgradeEligible, 'isUpgradeEligible', isFalse)
              .having((e) => e.status.retryAfter, 'retryAfter', const Duration(seconds: 30))
              .having((e) => e.status.reason, 'reason', contains('Too many AI sentence parses')),
        ),
      );

      // Advance to t=61s: first event at t=0s drops out of window -> 1 slot opens.
      now = now.add(const Duration(seconds: 31));
      final recovered = await service.checkAndConsume(
        uid: 'burst_user',
        action: RateLimitedAction.aiTextParse,
        isPro: false,
      );
      expect(recovered.allowed, isTrue);
      expect(recovered.usedToday, 4);

      // Immediately trying again hits the burst limit (events at 10s, 20s, 61s).
      final throttledAgain = await service.peekStatus(
        uid: 'burst_user',
        action: RateLimitedAction.aiTextParse,
        isPro: false,
      );
      expect(throttledAgain.allowed, isFalse);

      // Advance past all active events (+65s) -> full burst window restored.
      now = now.add(const Duration(seconds: 65));
      final afterFullWindow = await service.checkAndConsume(
        uid: 'burst_user',
        action: RateLimitedAction.aiTextParse,
        isPro: false,
      );
      expect(afterFullWindow.allowed, isTrue);
      expect(afterFullWindow.usedToday, 5);
    });
  });

  group('RateLimitService refund, persistence, isolation, and snapshots', () {
    test('refundOnFailure decrements daily count and frees burst slot',
        () async {
      // aiBillScan Free: windowLimit = 2/min, dailyLimit = 4/day.
      await service.checkAndConsume(
        uid: 'refund_user',
        action: RateLimitedAction.aiBillScan,
        isPro: false,
      );
      final second = await service.checkAndConsume(
        uid: 'refund_user',
        action: RateLimitedAction.aiBillScan,
        isPro: false,
      );
      expect(second.usedToday, 2);

      // Currently burst-blocked.
      final blocked = await service.peekStatus(
        uid: 'refund_user',
        action: RateLimitedAction.aiBillScan,
        isPro: false,
      );
      expect(blocked.allowed, isFalse);

      // Refund one failed request.
      await service.refundOnFailure(
        uid: 'refund_user',
        action: RateLimitedAction.aiBillScan,
      );

      final afterRefund = await service.peekStatus(
        uid: 'refund_user',
        action: RateLimitedAction.aiBillScan,
        isPro: false,
      );
      expect(afterRefund.allowed, isTrue);
      expect(afterRefund.usedToday, 1);
      expect(afterRefund.remainingToday, 3);

      // Retry succeeds and returns usedToday back to 2.
      final retried = await service.checkAndConsume(
        uid: 'refund_user',
        action: RateLimitedAction.aiBillScan,
        isPro: false,
      );
      expect(retried.usedToday, 2);

      // Refunding below zero stays clamped at 0.
      await service.refundOnFailure(
        uid: 'refund_user',
        action: RateLimitedAction.aiBillScan,
      );
      await service.refundOnFailure(
        uid: 'refund_user',
        action: RateLimitedAction.aiBillScan,
      );
      await service.refundOnFailure(
        uid: 'refund_user',
        action: RateLimitedAction.aiBillScan,
      );
      final floorPeek = await service.peekStatus(
        uid: 'refund_user',
        action: RateLimitedAction.aiBillScan,
        isPro: false,
      );
      expect(floorPeek.usedToday, 0);
    });

    test('persists daily usage across RateLimitService instances and isolates users',
        () async {
      await service.checkAndConsume(
        uid: 'alice',
        action: RateLimitedAction.receiptUpload,
        isPro: false,
      );
      await service.checkAndConsume(
        uid: 'alice',
        action: RateLimitedAction.receiptUpload,
        isPro: false,
      );

      final restartedService = RateLimitService(
        nowProvider: () => now,
        syncToFirestore: false,
      );
      final aliceStatus = await restartedService.peekStatus(
        uid: 'alice',
        action: RateLimitedAction.receiptUpload,
        isPro: false,
      );
      final bobStatus = await restartedService.peekStatus(
        uid: 'bob',
        action: RateLimitedAction.receiptUpload,
        isPro: false,
      );

      expect(aliceStatus.usedToday, 2);
      expect(aliceStatus.remainingToday, 8);
      expect(bobStatus.usedToday, 0);
      expect(bobStatus.remainingToday, 10);
    });

    test('getAllStatuses returns snapshot for every RateLimitedAction', () async {
      await service.checkAndConsume(
        uid: 'snap_user',
        action: RateLimitedAction.friendEmailLookup,
        isPro: false,
      );

      final statuses = await service.getAllStatuses(
        uid: 'snap_user',
        isPro: false,
      );

      expect(statuses.length, RateLimitedAction.values.length);
      final lookupStatus = statuses.firstWhere(
        (s) => s.action == RateLimitedAction.friendEmailLookup,
      );
      expect(lookupStatus.usedToday, 1);
      expect(lookupStatus.remainingToday, 19);
    });
  });
}
