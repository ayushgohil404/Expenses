import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:expenses/models/subscription_plan.dart';
import 'package:expenses/services/upi_payment_service.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeFirestore extends Fake implements FirebaseFirestore {}

void main() {
  late UpiPaymentService service;

  setUp(() {
    service = UpiPaymentService(
      firestore: _FakeFirestore(),
      defaultPayeeVpa: 'merchant@okicici',
      defaultPayeeName: 'Expense Pro',
      defaultMerchantCode: '5411',
    );
  });

  group('UpiPaymentService.buildUpiUri', () {
    test('builds standard NPCI upi://pay URI with required query parameters', () {
      final uri = service.buildUpiUri(
        payeeVpa: ' merchant@okicici ',
        payeeName: ' Expense Tracker Pro ',
        amountPaise: 39900,
        transactionRef: ' EXP123456 ',
        transactionNote: ' Pro Annual (EXP123456) ',
        merchantCode: ' 5411 ',
      );

      expect(uri.scheme, 'upi');
      expect(uri.host, 'pay');
      expect(uri.queryParameters, {
        'pa': 'merchant@okicici',
        'pn': 'Expense Tracker Pro',
        'tr': 'EXP123456',
        'tn': 'Pro Annual (EXP123456)',
        'am': '399.00',
        'cu': 'INR',
        'mc': '5411',
      });
    });

    test('omits mc parameter when merchantCode is null or blank', () {
      final nullMc = service.buildUpiUri(
        payeeVpa: 'merchant@okicici',
        payeeName: 'Expense Pro',
        amountPaise: 4900,
        transactionRef: 'EXP1',
        transactionNote: 'Pro Monthly',
      );
      expect(nullMc.queryParameters.containsKey('mc'), isFalse);

      final blankMc = service.buildUpiUri(
        payeeVpa: 'merchant@okicici',
        payeeName: 'Expense Pro',
        amountPaise: 4900,
        transactionRef: 'EXP1',
        transactionNote: 'Pro Monthly',
        merchantCode: '   ',
      );
      expect(blankMc.queryParameters.containsKey('mc'), isFalse);
      expect(blankMc.queryParameters['am'], '49.00');
      expect(blankMc.queryParameters['cu'], 'INR');
    });

    test('formats app-specific UPI schemes (gpay, phonepe, paytm)', () {
      final gpayUri = service.buildUpiUri(
        payeeVpa: 'merchant@okicici',
        payeeName: 'Expense Pro',
        amountPaise: 99900,
        transactionRef: 'EXP999',
        transactionNote: 'Lifetime',
        app: UpiAppOption.gpay,
      );
      expect(gpayUri.scheme, 'tez');
      expect(gpayUri.host, 'upi');
      expect(gpayUri.path, '/pay');
      expect(gpayUri.queryParameters['am'], '999.00');
      expect(gpayUri.queryParameters['cu'], 'INR');

      final phonePeUri = service.buildUpiUri(
        payeeVpa: 'merchant@okicici',
        payeeName: 'Expense Pro',
        amountPaise: 4900,
        transactionRef: 'EXP49',
        transactionNote: 'Monthly',
        app: UpiAppOption.phonepe,
      );
      expect(phonePeUri.scheme, 'phonepe');
      expect(phonePeUri.host, 'pay');
      expect(phonePeUri.queryParameters['pa'], 'merchant@okicici');

      final paytmUri = service.buildUpiUri(
        payeeVpa: 'merchant@okicici',
        payeeName: 'Expense Pro',
        amountPaise: 105,
        transactionRef: 'EXP105',
        transactionNote: 'Test',
        app: UpiAppOption.paytm,
      );
      expect(paytmUri.scheme, 'paytmmp');
      expect(paytmUri.host, 'pay');
      expect(paytmUri.queryParameters['am'], '1.05');
    });
  });

  group('UpiPaymentService.buildPeerSettleUri', () {
    test('builds P2P settle-up URI with SETTLE reference and no mc', () {
      final uri = service.buildPeerSettleUri(
        friendUpiId: 'rahul@ybl',
        friendName: 'Rahul Sharma',
        amountPaise: 64050,
        note: 'Dinner settle up',
      );

      expect(uri.scheme, 'upi');
      expect(uri.host, 'pay');
      expect(uri.queryParameters['pa'], 'rahul@ybl');
      expect(uri.queryParameters['pn'], 'Rahul Sharma');
      expect(uri.queryParameters['am'], '640.50');
      expect(uri.queryParameters['cu'], 'INR');
      expect(uri.queryParameters['tn'], 'Dinner settle up');
      expect(uri.queryParameters['tr'], startsWith('SETTLE'));
      expect(uri.queryParameters.containsKey('mc'), isFalse);
    });
  });

  group('UTR and VPA validation', () {
    test('utrPattern matches strictly 12 numeric digits', () {
      expect(UpiPaymentService.utrPattern.hasMatch('123456789012'), isTrue);
      expect(UpiPaymentService.utrPattern.hasMatch('000000000000'), isTrue);

      expect(UpiPaymentService.utrPattern.hasMatch('12345678901'), isFalse);
      expect(UpiPaymentService.utrPattern.hasMatch('1234567890123'), isFalse);
      expect(UpiPaymentService.utrPattern.hasMatch('12345678901a'), isFalse);
      expect(UpiPaymentService.utrPattern.hasMatch('1234 5678 9012'), isFalse);
      expect(UpiPaymentService.utrPattern.hasMatch(''), isFalse);
    });

    test('UpiReceiverConfig.vpaPattern and isConfigured validate VPAs', () {
      const validVpas = [
        'merchant@okicici',
        'john.doe-1_2@ybl',
        'ab@ok',
        '9876543210@paytm',
      ];
      for (final vpa in validVpas) {
        final cfg = UpiReceiverConfig(payeeVpa: vpa, payeeName: 'Test');
        expect(UpiReceiverConfig.vpaPattern.hasMatch(vpa), isTrue, reason: vpa);
        expect(cfg.isConfigured, isTrue, reason: vpa);
      }

      const invalidVpas = [
        '',
        '   ',
        'merchant',
        'a@okicici',
        'user@a',
        'user@bank123',
        'user name@okaxis',
        'user@ok.bank',
      ];
      for (final vpa in invalidVpas) {
        final cfg = UpiReceiverConfig(payeeVpa: vpa, payeeName: 'Test');
        expect(cfg.isConfigured, isFalse, reason: 'Expected invalid: "$vpa"');
      }
    });
  });

  group('UpiPaymentService guard rails & config fallback', () {
    test('resolveReceiverConfig falls back to defaults when Firestore fails',
        () async {
      final config = await service.resolveReceiverConfig();
      expect(config.payeeVpa, 'merchant@okicici');
      expect(config.payeeName, 'Expense Pro');
      expect(config.merchantCode, '5411');
      expect(config.isConfigured, isTrue);

      final blankDefaultService = UpiPaymentService(
        firestore: _FakeFirestore(),
        defaultPayeeVpa: '   ',
        defaultPayeeName: '  ',
        defaultMerchantCode: '  ',
      );
      final blankConfig = await blankDefaultService.resolveReceiverConfig();
      expect(blankConfig.isConfigured, isFalse);
      expect(blankConfig.payeeName, 'Monetra Pro');
      expect(blankConfig.merchantCode, isNull);
    });

    test('createPaymentOrder rejects unconfigured merchant VPA', () async {
      await expectLater(
        service.createPaymentOrder(
          uid: 'u1',
          offer: PlanOffer.byCycle(ProBillingCycle.monthly),
          receiver: const UpiReceiverConfig(
            payeeVpa: 'invalid-vpa',
            payeeName: 'Expense Pro',
          ),
        ),
        throwsA(
          isA<Exception>().having(
            (e) => e.toString(),
            'message',
            contains('Merchant UPI VPA is not configured'),
          ),
        ),
      );
    });

    test('submitUtrProof rejects malformed UTR before touching Firestore',
        () async {
      final order = PaymentOrder(
        orderId: 'EXP100',
        uid: 'u1',
        planId: 'pro_monthly',
        cycle: ProBillingCycle.monthly,
        amountPaise: 4900,
        payeeVpa: 'merchant@okicici',
        payeeName: 'Expense Pro',
        transactionNote: 'Pro Monthly (EXP100)',
        status: PaymentOrderStatus.pending,
        createdAt: DateTime(2026, 6, 15),
      );

      await expectLater(
        service.submitUtrProof(order: order, rawUtr: '12345'),
        throwsA(
          isA<Exception>().having(
            (e) => e.toString(),
            'message',
            contains('12-digit numeric UPI UTR'),
          ),
        ),
      );
    });
  });
}
