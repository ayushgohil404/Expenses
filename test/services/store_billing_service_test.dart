import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:expenses/models/app_user.dart';
import 'package:expenses/models/subscription_plan.dart';
import 'package:expenses/screens/billing/pro_plan_screen.dart';
import 'package:expenses/services/ai_expense_service.dart';
import 'package:expenses/services/store_billing_service.dart';
import 'package:expenses/services/upi_payment_service.dart';
import 'package:expenses/theme/app_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:material_ui/material_ui.dart';

class _FakeStoreBillingGateway implements StoreBillingGateway {
  final StreamController<List<PurchaseDetails>> controller =
      StreamController<List<PurchaseDetails>>.broadcast();

  bool available = true;
  List<ProductDetails> productsToReturn = [
    ProductDetails(
      id: 'monetra_pro_monthly',
      title: 'Monetra Pro Monthly',
      description: '30-day access',
      price: '₹49.00',
      rawPrice: 49,
      currencyCode: 'INR',
      currencySymbol: '₹',
    ),
    ProductDetails(
      id: 'monetra_pro_yearly',
      title: 'Monetra Pro Annual',
      description: '365-day access',
      price: '₹399.00',
      rawPrice: 399,
      currencyCode: 'INR',
      currencySymbol: '₹',
    ),
    ProductDetails(
      id: 'monetra_pro_lifetime',
      title: 'Monetra Pro Lifetime',
      description: 'One-time pass',
      price: '₹999.00',
      rawPrice: 999,
      currencyCode: 'INR',
      currencySymbol: '₹',
    ),
  ];

  final List<PurchaseParam> buyCalls = [];
  final List<PurchaseDetails> completedPurchases = [];
  int restoreCalls = 0;

  @override
  Stream<List<PurchaseDetails>> get purchaseStream => controller.stream;

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<ProductDetailsResponse> queryProductDetails(
    Set<String> identifiers,
  ) async {
    return ProductDetailsResponse(
      productDetails: productsToReturn
          .where((p) => identifiers.contains(p.id))
          .toList(),
      notFoundIDs: identifiers
          .where((id) => !productsToReturn.any((p) => p.id == id))
          .toList(),
    );
  }

  @override
  Future<bool> buyNonConsumable({required PurchaseParam purchaseParam}) async {
    buyCalls.add(purchaseParam);
    return true;
  }

  @override
  Future<void> completePurchase(PurchaseDetails purchase) async {
    completedPurchases.add(purchase);
  }

  @override
  Future<void> restorePurchases({String? applicationUserName}) async {
    restoreCalls += 1;
  }

  Future<void> dispose() => controller.close();
}

class _FakeFirestore extends Fake implements FirebaseFirestore {}

class _FakeHttpClient extends Fake implements http.Client {
  @override
  void close() {}
}

class _StubUpiService extends UpiPaymentService {
  _StubUpiService()
      : super(
          firestore: _FakeFirestore(),
          defaultPayeeVpa: 'merchant@okicici',
          defaultPayeeName: 'Monetra Pro',
        );

  @override
  Stream<List<PaymentOrder>> watchOrdersForUser(String uid) =>
      Stream.value(const []);
}

class _StubAiService extends AiExpenseService {
  _StubAiService() : super(apiKey: '', httpClient: _FakeHttpClient());
}

void main() {
  final testUser = AppUser(
    uid: 'uid_play_1',
    email: 'ayush@example.com',
    displayName: 'Ayush',
    username: 'ayush_play',
    createdAt: DateTime(2026, 1, 1),
  );

  group('PlanOffer Store SKUs', () {
    test('maps Play Store SKUs to PlanOffer cycles cleanly', () {
      expect(PlanOffer.storeProductIds, {
        'monetra_pro_monthly',
        'monetra_pro_yearly',
        'monetra_pro_lifetime',
      });
      expect(
        PlanOffer.byStoreProductId('monetra_pro_yearly')?.cycle,
        ProBillingCycle.yearly,
      );
      expect(
        PlanOffer.byStoreProductId('monetra_pro_lifetime')?.isSubscription,
        isFalse,
      );
      expect(
        PlanOffer.byCycle(ProBillingCycle.monthly).isSubscription,
        isTrue,
      );
    });
  });

  group('StoreBillingService', () {
    test('queries catalog, triggers buyNonConsumable, verifies token & completes purchase',
        () async {
      final gateway = _FakeStoreBillingGateway();
      Map<String, dynamic>? sentBody;
      String? sentAuthHeader;

      final service = StoreBillingService(
        gateway: gateway,
        httpClient: MockClient((request) async {
          sentAuthHeader = request.headers['Authorization'];
          sentBody = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(jsonEncode({'ok': true}), 200);
        }),
        idTokenProvider: () async => 'fake-firebase-id-token',
        verifyEndpoint: 'https://example.com/verifyGooglePlayPurchase',
      );
      addTearDown(() async {
        service.dispose();
        await gateway.dispose();
      });

      await service.init();
      expect(service.state.value.storeAvailable, isTrue);
      expect(service.state.value.productsByCycle.length, 3);

      final annual = PlanOffer.byCycle(ProBillingCycle.yearly);
      final launched = await service.purchasePlan(
        currentUser: testUser,
        offer: annual,
      );
      expect(launched, isTrue);
      expect(gateway.buyCalls.length, 1);
      expect(gateway.buyCalls.single.productDetails.id, 'monetra_pro_yearly');
      expect(gateway.buyCalls.single.applicationUserName, testUser.uid);

      final purchase = PurchaseDetails(
        purchaseID: 'GPA.1234-5678',
        productID: 'monetra_pro_yearly',
        verificationData: PurchaseVerificationData(
          localVerificationData: '{"orderId":"GPA.1234-5678"}',
          serverVerificationData: 'play-token-xyz-999',
          source: 'google_play',
        ),
        transactionDate: '1735550000000',
        status: PurchaseStatus.purchased,
      )..pendingCompletePurchase = true;

      await service.debugProcessPurchasesForTest([purchase]);

      expect(sentAuthHeader, 'Bearer fake-firebase-id-token');
      expect(sentBody?['productId'], 'monetra_pro_yearly');
      expect(sentBody?['purchaseToken'], 'play-token-xyz-999');
      expect(gateway.completedPurchases.length, 1);
      expect(service.state.value.lastUnlockedCycle, ProBillingCycle.yearly);
      expect(service.state.value.errorMessage, isNull);
    });

    test('handles cancelled & backend error purchases safely without completing unverified purchase',
        () async {
      final gateway = _FakeStoreBillingGateway();
      final service = StoreBillingService(
        gateway: gateway,
        httpClient: MockClient(
          (_) async => http.Response(
            jsonEncode({'error': 'Subscription expired'}),
            400,
          ),
        ),
        idTokenProvider: () async => 'token',
        verifyEndpoint: 'https://example.com/verifyGooglePlayPurchase',
      );
      addTearDown(() async {
        service.dispose();
        await gateway.dispose();
      });

      await service.init();

      final canceled = PurchaseDetails(
        purchaseID: null,
        productID: 'monetra_pro_monthly',
        verificationData: PurchaseVerificationData(
          localVerificationData: '',
          serverVerificationData: '',
          source: 'google_play',
        ),
        transactionDate: null,
        status: PurchaseStatus.canceled,
      );
      await service.debugProcessPurchasesForTest([canceled]);
      expect(service.state.value.statusMessage, contains('cancelled'));
      expect(service.state.value.errorMessage, isNull);

      final rejected = PurchaseDetails(
        purchaseID: 'GPA.9999',
        productID: 'monetra_pro_monthly',
        verificationData: PurchaseVerificationData(
          localVerificationData: '',
          serverVerificationData: 'bad-token',
          source: 'google_play',
        ),
        transactionDate: '1735550000000',
        status: PurchaseStatus.purchased,
      )..pendingCompletePurchase = true;

      await service.debugProcessPurchasesForTest([rejected]);
      expect(service.state.value.errorMessage, 'Subscription expired');
      expect(gateway.completedPurchases, isEmpty);
      expect(service.state.value.lastUnlockedCycle, isNull);
    });

    test('restorePurchases triggers gateway.restorePurchases with UID', () async {
      final gateway = _FakeStoreBillingGateway();
      final service = StoreBillingService(gateway: gateway);
      addTearDown(() async {
        service.dispose();
        await gateway.dispose();
      });

      await service.restorePurchases(currentUser: testUser);
      expect(gateway.restoreCalls, 1);
    });
  });

  group('ProPlanScreen Google Play UI', () {
    testWidgets(
        'renders Google Play option, localized SKUs, Restore Purchases & switches to Direct UPI cleanly at 2.0x dark',
        (WidgetTester tester) async {
      final gateway = _FakeStoreBillingGateway();
      final billing = StoreBillingService(gateway: gateway);
      final upi = _StubUpiService();
      final ai = _StubAiService();
      addTearDown(() async {
        billing.dispose();
        await gateway.dispose();
      });

      await tester.binding.setSurfaceSize(const Size(360, 740));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(360, 740),
              textScaler: TextScaler.linear(2.0),
              disableAnimations: true,
            ),
            child: ProPlanScreen(
              currentUser: testUser,
              upiPaymentService: upi,
              storeBillingService: billing,
              aiService: ai,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Subscribe ₹399.00 via Google Play'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Google Play'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Google Play'), findsOneWidget);
      expect(find.text('Direct UPI'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Restore Purchases'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Restore Purchases'), findsOneWidget);
      expect(find.text('Manage Plan'), findsOneWidget);
      expect(tester.takeException(), isNull);

      final a11yHandle = tester.ensureSemantics();
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      a11yHandle.dispose();

      // Switching to Direct UPI reveals UPI sticky CTA
      await tester.scrollUntilVisible(
        find.text('Direct UPI'),
        -150,
        scrollable: find.byType(Scrollable).first,
      );
      await Scrollable.ensureVisible(
        tester.element(find.text('Direct UPI')),
        alignment: 0.25,
      );
      await tester.pump();
      await tester.tap(find.text('Direct UPI'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Pay ₹399.00 with UPI'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('playStoreOnly hides Direct UPI toggle and UPI order history',
        (WidgetTester tester) async {
      final gateway = _FakeStoreBillingGateway();
      final billing = StoreBillingService(gateway: gateway);
      final upi = _StubUpiService();
      final ai = _StubAiService();
      addTearDown(() async {
        billing.dispose();
        await gateway.dispose();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: ProPlanScreen(
            currentUser: testUser,
            upiPaymentService: upi,
            storeBillingService: billing,
            aiService: ai,
            playStoreOnly: true,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Direct UPI'), findsNothing);
      expect(find.text('Recent UPI Orders'), findsNothing);
      expect(find.text('Subscribe ₹399.00 via Google Play'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
