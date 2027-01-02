import 'dart:convert';
import 'dart:typed_data';

import 'package:expenses/models/app_user.dart';
import 'package:expenses/models/expense.dart';
import 'package:expenses/models/subscription_plan.dart';
import 'package:expenses/services/ai_expense_service.dart';
import 'package:expenses/services/rate_limit_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeImagePicker extends Fake implements ImagePicker {
  _FakeImagePicker(this.fileToReturn);

  final XFile? fileToReturn;

  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    bool requestFullMetadata = true,
  }) async {
    return fileToReturn;
  }
}

String _geminiOk(Map<String, dynamic> payload) {
  return jsonEncode({
    'candidates': [
      {
        'finishReason': 'STOP',
        'content': {
          'parts': [
            {'text': jsonEncode(payload)},
          ],
        },
      },
    ],
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const currentUser = AppUser(
    uid: 'u_me',
    email: 'me@example.com',
    username: 'ayush',
    displayName: 'Ayush',
    planTier: SubscriptionTier.free,
  );

  const rahul = AppUser(
    uid: 'u_rahul',
    email: 'rahul@example.com',
    username: 'rahul_k',
    displayName: 'Rahul',
  );

  const priya = AppUser(
    uid: 'u_priya',
    email: 'priya@example.com',
    username: 'priya99',
    displayName: 'Priya',
  );

  final friends = [rahul, priya];

  // Valid 12-byte PNG header + IHDR chunk start (passes magic-byte validation).
  final samplePngBytes = Uint8List.fromList([
    0x89,
    0x50,
    0x4E,
    0x47,
    0x0D,
    0x0A,
    0x1A,
    0x0A,
    0x00,
    0x00,
    0x00,
    0x0D,
  ]);

  late DateTime now;
  late RateLimitService rateLimitService;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    now = DateTime(2026, 6, 15, 12, 0, 0);
    rateLimitService = RateLimitService(
      nowProvider: () => now,
      syncToFirestore: false,
    );
  });

  test(
    'free build preserves legacy plan data without granting paid quotas',
    () {
      final legacy = currentUser.copyWith(planTier: SubscriptionTier.pro);
      expect(legacy.isProActive, isFalse);
      expect(legacy.toMap()['planTier'], 'pro');
      expect(
        RateLimitService.quotaFor(
          RateLimitedAction.aiBillScan,
          isPro: legacy.isProActive,
        ).dailyLimit,
        4,
      );
    },
  );

  test('Import suggestions send only confirmed headings through the authenticated proxy', () async {
    var calls = 0;
    final service = AiExpenseService(
      apiKey: '',
      proxyUri: Uri.parse('https://example.invalid/api/ai'),
      idTokenProvider: () async => 'test',
      httpClient: MockClient((request) async {
        calls++;
        final data = jsonDecode(request.body)['data'];
        expect(request.headers['Authorization'], 'Bearer test');
        expect(data['allowGroq'], isTrue);
        final text =
            data['payload']['contents'][0]['parts'][0]['text'] as String;
        expect(jsonDecode(text), ['When', 'Memo', 'Value', '[redacted]']);
        return http.Response(
          jsonEncode({
            'result': jsonDecode(
              _geminiOk({'date': 0, 'title': 1, 'amount': 2}),
            ),
          }),
          200,
        );
      }),
    );
    final reply = await service.suggestImportColumns([
      'When',
      'Memo',
      'Value',
      '[redacted]',
    ]);
    expect(calls, 1);
    expect([reply.date, reply.title, reply.amount], [0, 1, 2]);
  });

  test('one authenticated proxy request even if both providers fail', () async {
    var calls = 0;
    final service = AiExpenseService(
      apiKey: '',
      proxyUri: Uri.parse('https://example.invalid/api/ai'),
      idTokenProvider: () async => 'test',
      httpClient: MockClient((request) async {
        calls++;
        expect(request.headers['Authorization'], 'Bearer test');
        expect(jsonDecode(request.body)['data']['allowGroq'], isTrue);
        return http.Response('', 503);
      }),
    );
    await expectLater(
      service.parseBillBytes(
        imageBytes: samplePngBytes,
        currentUser: currentUser,
        friends: const [],
      ),
      throwsException,
    );
    expect(calls, 1);
  });

  test('shared UPI screenshots require a supported transaction and matching currency', () async {
    var kind = 'paid';
    var currency = 'INR';
    final service = AiExpenseService(
      apiKey: 'test',
      httpClient: MockClient((request) async {
        final data = jsonDecode(request.body);
        expect(
          data['contents'][0]['parts'][1]['inline_data']['mime_type'],
          'image/png',
        );
        return http.Response(
          _geminiOk({
            'title': 'One Cafe',
            'totalRupees': 120.5,
            'paymentKind': kind,
            'currency': currency,
          }),
          200,
        );
      }),
    );
    Future<dynamic> scan() => service.parseBillBytes(
      imageBytes: samplePngBytes,
      sharedReceipt: true,
      currentUser: currentUser,
      friends: const [],
    );
    expect((await scan()).totalPaise, 12050);
    kind = 'other';
    await expectLater(scan(), throwsException);
    kind = 'paid';
    currency = 'USD';
    await expectLater(scan(), throwsException);
  });

  group('AiExpenseService configuration and validation', () {
    test('reports unconfigured when API key is empty', () async {
      final service = AiExpenseService(
        apiKey: '   ',
        httpClient: MockClient((_) async => http.Response('{}', 200)),
      );

      expect(service.isConfigured, isFalse);

      final health = await service.checkHealth();
      expect(health.isHealthy, isFalse);
      expect(health.summary, 'API key missing');

      await expectLater(
        service.parseSentence(
          sentence: 'Coffee 50',
          currentUser: currentUser,
          friends: friends,
        ),
        throwsA(
          isA<Exception>().having(
            (e) => e.toString(),
            'message',
            contains('Gemini API key is missing'),
          ),
        ),
      );
    });

    test(
      'rejects empty sentence without hitting API or consuming quota',
      () async {
        var httpCalled = false;
        final service = AiExpenseService(
          apiKey: 'test-key',
          httpClient: MockClient((_) async {
            httpCalled = true;
            return http.Response('{}', 200);
          }),
          rateLimitService: rateLimitService,
        );

        await expectLater(
          service.parseSentence(
            sentence: '   ',
            currentUser: currentUser,
            friends: friends,
          ),
          throwsA(
            isA<Exception>().having(
              (e) => e.toString(),
              'message',
              contains('Type a sentence'),
            ),
          ),
        );

        expect(httpCalled, isFalse);
        final status = await rateLimitService.peekStatus(
          uid: currentUser.uid,
          action: RateLimitedAction.aiTextParse,
          isPro: false,
        );
        expect(status.usedToday, 0);
      },
    );
  });

  group('AiExpenseService sentence & batch extraction', () {
    test(
      'extracts single sentence draft, strips fences, ignores thought parts',
      () async {
        late http.Request capturedRequest;
        final fencedJson = '''
```json
{
  "expenses": [
    {
      "title": "Team Lunch",
      "totalRupees": 1245.5,
      "category": "food",
      "expenseDate": "2026-06-14",
      "isSplit": true,
      "paidByHint": "me",
      "splitMode": "percentage",
      "participantHints": ["@rahul_k", "UnknownGuest"],
      "splitShares": {"me": 60, "rahul_k": 40}
    }
  ]
}
```''';

        final mockClient = MockClient((request) async {
          capturedRequest = request;
          return http.Response(
            jsonEncode({
              'candidates': [
                {
                  'finishReason': 'STOP',
                  'content': {
                    'parts': [
                      {'thought': true, 'text': 'internal reasoning'},
                      {'text': fencedJson},
                    ],
                  },
                },
              ],
            }),
            200,
          );
        });

        final service = AiExpenseService(
          apiKey: 'secret-key',
          httpClient: mockClient,
          rateLimitService: rateLimitService,
        );

        final draft = await service.parseSentence(
          sentence: 'Lunch 1245.50 split 60/40 with Rahul and UnknownGuest',
          currentUser: currentUser,
          friends: friends,
        );

        expect(
          capturedRequest.url.toString(),
          'https://generativelanguage.googleapis.com/v1beta/models/gemini-3.5-flash-lite:generateContent',
        );
        expect(capturedRequest.headers['x-goog-api-key'], 'secret-key');

        expect(draft, isNotNull);
        expect(draft!.title, 'Team Lunch');
        expect(draft.totalPaise, 124550);
        expect(draft.category, ExpenseCategory.food);
        expect(draft.expenseDate, DateTime(2026, 6, 14));
        expect(draft.isSplit, isTrue);
        expect(draft.paidByUid, currentUser.uid);
        expect(draft.splitMode, SplitMode.percentage);
        expect(draft.participants?.map((u) => u.uid), [
          currentUser.uid,
          rahul.uid,
        ]);
        expect(draft.splitInputs, {currentUser.uid: 60.0, rahul.uid: 40.0});
        expect(draft.unmatchedParticipantNames, ['UnknownGuest']);

        final quota = await rateLimitService.peekStatus(
          uid: currentUser.uid,
          action: RateLimitedAction.aiTextParse,
          isPro: false,
        );
        expect(quota.usedToday, 1);
      },
    );

    test('extracts multi-expense batch from one natural note', () async {
      final mockClient = MockClient((_) async {
        return http.Response(
          _geminiOk({
            'expenses': [
              {
                'title': 'Coffee',
                'totalRupees': 40,
                'category': 'food',
                'isSplit': false,
              },
              {
                'title': 'Auto',
                'totalRupees': 90,
                'category': 'travel',
                'isSplit': false,
              },
              {
                'title': 'Dinner',
                'totalRupees': 640,
                'category': 'food',
                'isSplit': true,
                'paidByHint': 'Rahul',
                'splitMode': 'percentage',
                'participantHints': ['Rahul'],
                'splitShares': {'me': 30, 'Rahul': 70},
              },
            ],
          }),
          200,
        );
      });

      final service = AiExpenseService(
        apiKey: 'secret-key',
        httpClient: mockClient,
        rateLimitService: rateLimitService,
      );

      final drafts = await service.parseMultipleSentences(
        text: 'Coffee 40, auto 90, and dinner 640 paid by Rahul split 70/30',
        currentUser: currentUser,
        friends: friends,
      );

      expect(drafts, hasLength(3));
      expect(drafts[0].title, 'Coffee');
      expect(drafts[0].totalPaise, 4000);
      expect(drafts[0].category, ExpenseCategory.food);

      expect(drafts[1].title, 'Auto');
      expect(drafts[1].totalPaise, 9000);
      expect(drafts[1].category, ExpenseCategory.travel);

      expect(drafts[2].title, 'Dinner');
      expect(drafts[2].totalPaise, 64000);
      expect(drafts[2].paidByUid, rahul.uid);
      expect(drafts[2].splitMode, SplitMode.percentage);
      expect(drafts[2].splitInputs, {currentUser.uid: 30.0, rahul.uid: 70.0});
    });
  });

  group('AiExpenseService model fallback & rate-limit error handling', () {
    test(
      'falls back from 404 gemini-3.5-flash-lite to gemini-flash-lite-latest',
      () async {
        final requestedModels = <String>[];
        final mockClient = MockClient((request) async {
          requestedModels.add(request.url.path);
          if (request.url.path.contains('gemini-3.5-flash-lite')) {
            return http.Response(
              jsonEncode({
                'error': {'message': 'Model not found'},
              }),
              404,
            );
          }
          return http.Response(
            _geminiOk({
              'expenses': [
                {
                  'title': 'Metro Ticket',
                  'totalRupees': 60,
                  'category': 'travel',
                },
              ],
            }),
            200,
          );
        });

        final service = AiExpenseService(
          apiKey: 'secret-key',
          httpClient: mockClient,
          rateLimitService: rateLimitService,
        );

        final draft = await service.parseSentence(
          sentence: 'Metro ticket 60',
          currentUser: currentUser,
          friends: friends,
        );

        expect(draft, isNotNull);
        expect(draft!.title, 'Metro Ticket');
        expect(draft.totalPaise, 6000);
        expect(requestedModels, [
          '/v1beta/models/gemini-3.5-flash-lite:generateContent',
          '/v1beta/models/gemini-flash-lite-latest:generateContent',
        ]);
      },
    );

    test(
      'throws AiRateLimitedException on HTTP 429 and refunds quota',
      () async {
        final mockClient = MockClient((_) async {
          return http.Response(
            jsonEncode({
              'error': {'message': 'Resource exhausted'},
            }),
            429,
            headers: {'retry-after': '15'},
          );
        });

        final service = AiExpenseService(
          apiKey: 'secret-key',
          httpClient: mockClient,
          rateLimitService: rateLimitService,
        );

        await expectLater(
          service.parseSentence(
            sentence: 'Snacks 120',
            currentUser: currentUser,
            friends: friends,
          ),
          throwsA(
            isA<AiRateLimitedException>().having(
              (e) => e.retryAfter,
              'retryAfter',
              const Duration(seconds: 15),
            ),
          ),
        );

        final statusAfterRefund = await rateLimitService.peekStatus(
          uid: currentUser.uid,
          action: RateLimitedAction.aiTextParse,
          isPro: false,
        );
        expect(statusAfterRefund.usedToday, 0);
        expect(statusAfterRefund.remainingToday, 8);
      },
    );

    test('refunds quota when all fallback models return 404', () async {
      final mockClient = MockClient((_) async {
        return http.Response(
          jsonEncode({
            'error': {'message': 'Unavailable'},
          }),
          404,
        );
      });

      final service = AiExpenseService(
        apiKey: 'secret-key',
        httpClient: mockClient,
        rateLimitService: rateLimitService,
      );

      await expectLater(
        service.parseSentence(
          sentence: 'Coffee 40',
          currentUser: currentUser,
          friends: friends,
        ),
        throwsA(isA<Exception>()),
      );

      final statusAfterRefund = await rateLimitService.peekStatus(
        uid: currentUser.uid,
        action: RateLimitedAction.aiTextParse,
        isPro: false,
      );
      expect(statusAfterRefund.usedToday, 0);
    });

    test(
      'propagates local RateLimitException without calling Gemini API',
      () async {
        for (var i = 0; i < 3; i++) {
          await rateLimitService.checkAndConsume(
            uid: currentUser.uid,
            action: RateLimitedAction.aiTextParse,
            isPro: false,
          );
        }

        var httpCalled = false;
        final service = AiExpenseService(
          apiKey: 'secret-key',
          httpClient: MockClient((_) async {
            httpCalled = true;
            return http.Response('{}', 200);
          }),
          rateLimitService: rateLimitService,
        );

        await expectLater(
          service.parseSentence(
            sentence: 'Tea 20',
            currentUser: currentUser,
            friends: friends,
          ),
          throwsA(isA<RateLimitException>()),
        );
        expect(httpCalled, isFalse);
      },
    );
  });

  group('AiExpenseService itemized bill & UPI screenshot parsing', () {
    test(
      'parses itemized bill JSON including taxes, discounts, and items',
      () async {
        final mockClient = MockClient((_) async {
          return http.Response(
            _geminiOk({
              'merchantTitle': 'Third Wave Coffee',
              'category': 'food',
              'billDate': '2026-06-15',
              'items': [
                {'name': 'Cold Brew', 'quantity': 2, 'totalRupees': 440},
                {'name': 'Croissant', 'quantity': 1, 'totalRupees': 210.5},
                {'name': '', 'quantity': 1, 'totalRupees': 99},
                {'name': 'Free Sauce', 'quantity': 1, 'totalRupees': 0},
              ],
              'taxAndFeesRupees': 32.5,
              'discountRupees': 50,
              'grandTotalRupees': 633,
            }),
            200,
          );
        });

        final service = AiExpenseService(
          apiKey: 'secret-key',
          httpClient: mockClient,
          rateLimitService: rateLimitService,
        );

        final bill = await service.parseItemizedBillBytes(
          imageBytes: samplePngBytes,
          mimeType: 'image/png',
          currentUser: currentUser,
        );

        expect(bill, isNotNull);
        expect(bill!.merchantTitle, 'Third Wave Coffee');
        expect(bill.category, ExpenseCategory.food);
        expect(bill.billDate, DateTime(2026, 6, 15));
        expect(bill.items, hasLength(2));
        expect(bill.items[0].id, 'item_0');
        expect(bill.items[0].name, 'Cold Brew');
        expect(bill.items[0].quantity, 2);
        expect(bill.items[0].totalPaise, 44000);
        expect(bill.items[1].name, 'Croissant');
        expect(bill.items[1].totalPaise, 21050);
        expect(bill.taxAndFeesPaise, 3250);
        expect(bill.discountPaise, 5000);
        expect(bill.grandTotalPaise, 63300);
      },
    );

    test(
      'computes fallback grandTotalPaise when grandTotalRupees is omitted',
      () async {
        final mockClient = MockClient((_) async {
          return http.Response(
            _geminiOk({
              'merchantTitle': 'Local Mart',
              'items': [
                {'name': 'Milk', 'quantity': 1, 'totalRupees': 60},
                {'name': 'Bread', 'quantity': 1, 'totalRupees': 40},
              ],
              'taxAndFeesRupees': 10,
              'discountRupees': 5,
              'grandTotalRupees': null,
            }),
            200,
          );
        });

        final service = AiExpenseService(
          apiKey: 'secret-key',
          httpClient: mockClient,
        );

        final bill = await service.parseItemizedBillBytes(
          imageBytes: samplePngBytes,
          mimeType: 'image/png',
          currentUser: currentUser,
        );

        expect(bill, isNotNull);
        expect(bill!.grandTotalPaise, 10500);
      },
    );

    test(
      'extracts normalized 12-digit UTR from UPI payment screenshot',
      () async {
        final xfile = XFile.fromData(
          samplePngBytes,
          name: 'upi_receipt.png',
          mimeType: 'image/png',
        );
        final service = AiExpenseService(
          apiKey: 'secret-key',
          imagePicker: _FakeImagePicker(xfile),
          httpClient: MockClient((_) async {
            return http.Response(
              _geminiOk({
                'utr': '4167 8901 2345',
                'amountRupees': 399,
                'payeeVpa': 'merchant@okicici',
                'statusText': 'Completed',
              }),
              200,
            );
          }),
          rateLimitService: rateLimitService,
        );

        final extraction = await service.parseUpiPaymentScreenshot(
          currentUser: currentUser,
        );

        expect(extraction, isNotNull);
        expect(extraction!.utr, '416789012345');
        expect(extraction.amountPaise, 39900);
        expect(extraction.payeeVpa, 'merchant@okicici');
        expect(extraction.statusText, 'Completed');
      },
    );

    test('returns null UTR when extracted digits are not 12 digits', () async {
      final xfile = XFile.fromData(
        samplePngBytes,
        name: 'upi_receipt.png',
        mimeType: 'image/png',
      );
      final service = AiExpenseService(
        apiKey: 'secret-key',
        imagePicker: _FakeImagePicker(xfile),
        httpClient: MockClient((_) async {
          return http.Response(
            _geminiOk({
              'utr': '12345',
              'amountRupees': 49,
              'payeeVpa': 'merchant@okicici',
              'statusText': 'Pending',
            }),
            200,
          );
        }),
      );

      final extraction = await service.parseUpiPaymentScreenshot(
        currentUser: currentUser,
      );

      expect(extraction, isNotNull);
      expect(extraction!.utr, isNull);
      expect(extraction.amountPaise, 4900);
      expect(extraction.statusText, 'Pending');
    });

    test(
      'returns null without consuming quota if user cancels screenshot pick',
      () async {
        final service = AiExpenseService(
          apiKey: 'secret-key',
          imagePicker: _FakeImagePicker(null),
          httpClient: MockClient((_) async => http.Response('{}', 200)),
          rateLimitService: rateLimitService,
        );

        final extraction = await service.parseUpiPaymentScreenshot(
          currentUser: currentUser,
        );
        expect(extraction, isNull);

        final quota = await rateLimitService.peekStatus(
          uid: currentUser.uid,
          action: RateLimitedAction.aiBillScan,
          isPro: false,
        );
        expect(quota.usedToday, 0);
      },
    );
  });

  group('AiExpenseService checkHealth and financial coach', () {
    test(
      'checkHealth returns healthy with active fallback model on 404 -> 200',
      () async {
        final mockClient = MockClient((request) async {
          if (request.url.path.contains('gemini-3.5-flash-lite')) {
            return http.Response('{"error":{"message":"Not found"}}', 404);
          }
          return http.Response(_geminiOk({'ok': true}), 200);
        });

        final service = AiExpenseService(
          apiKey: 'secret-key',
          httpClient: mockClient,
        );

        final result = await service.checkHealth();
        expect(result.isHealthy, isTrue);
        expect(result.activeModel, 'gemini-flash-lite-latest');
        expect(result.summary, 'Connected & responsive');
      },
    );

    test('checkHealth reports failure details on HTTP 401/500', () async {
      final mockClient = MockClient((_) async {
        return http.Response(
          jsonEncode({
            'error': {'message': 'API key not valid'},
          }),
          401,
        );
      });

      final service = AiExpenseService(
        apiKey: 'bad-key',
        httpClient: mockClient,
      );

      final result = await service.checkHealth();
      expect(result.isHealthy, isFalse);
      expect(result.activeModel, 'gemini-3.5-flash-lite');
      expect(result.summary, 'Check failed');
      expect(result.details, contains('API key not valid'));
    });

    test(
      'Insights count only my share and keep questions and expenses local',
      () async {
        final service = AiExpenseService(
          apiKey: '',
          httpClient: MockClient((_) async => fail('Unexpected cloud call')),
        );

        final expenses = [
          Expense(
            id: 'e1',
            title: 'Dinner',
            totalPaise: 100000,
            category: ExpenseCategory.food,
            createdAt: DateTime(2026, 6, 14),
            isSplit: true,
            paidByUid: currentUser.uid,
            splitMode: SplitMode.parts,
            participantIds: [currentUser.uid, rahul.uid],
            shares: {currentUser.uid: 50000, rahul.uid: 50000},
          ),
          Expense(
            id: 'e2',
            title: 'Metro',
            totalPaise: 50000,
            category: ExpenseCategory.travel,
            createdAt: DateTime(2026, 6, 15),
            isSplit: false,
            paidByUid: currentUser.uid,
            participantIds: [currentUser.uid],
            shares: {currentUser.uid: 50000},
          ),
        ];

        final insights = await service.generateSpendingInsights(
          currentUser: currentUser,
          expenses: expenses,
          friends: friends,
        );
        expect(insights.headline, contains('1,000.00'));
        expect(insights.tips, hasLength(1));

        final answer = await service.askFinancialCoach(
          question: 'Who owes me money?',
          currentUser: currentUser,
          expenses: expenses,
          friends: friends,
        );
        expect(answer, contains('Rahul owes you'));
        expect(answer, contains('500.00'));
      },
    );
  });
}
