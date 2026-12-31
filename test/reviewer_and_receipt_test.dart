import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:expenses/models/app_user.dart';
import 'package:expenses/models/expense_draft.dart';
import 'package:expenses/screens/auth/login_screen.dart';
import 'package:expenses/screens/tools/shared_receipt_auto_sheet.dart';
import 'package:expenses/services/share_to_track_service.dart';
import 'package:expenses/services/upi_receipt_parser.dart';
import 'package:expenses/theme/app_theme.dart';
import 'package:expenses/utils/money_utils.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    MoneyUtils.setCurrencyByCode('INR');
  });

  testWidgets('cold and warm Android shares are delivered once in order', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    const channel = MethodChannel(ShareToTrackService.channelName);
    final messenger = tester.binding.defaultBinaryMessenger;
    final service = ShareToTrackService();
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      service.dispose();
      debugDefaultTargetPlatformOverride = null;
    });
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'getInitialSharedPayload');
      return {'text': 'first'};
    });
    await service.init();
    for (final text in ['second', 'third']) {
      await messenger.handlePlatformMessage(
        channel.name,
        const StandardMethodCodec().encodeMethodCall(
          MethodCall('onSharedPayload', {'text': text}),
        ),
        (_) {},
      );
    }
    for (final expected in ['first', 'second', 'third']) {
      expect(service.pendingPayload.value?.sharedText, expected);
      service.clearPending();
    }
    expect(service.pendingPayload.value, isNull);
  });

  testWidgets('email login validates, protects password, retries and closes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: LoginScreen(
          onGoogleSignIn: () async {},
          onEmailSignIn: (email, password) async {
            expect(email, 'review@example.invalid');
            expect(password, ' sample ');
            if (++calls == 1) {
              throw FirebaseAuthException(code: 'invalid-credential');
            }
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> tap(String label) async {
      final target = find.text(label);
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tap('Continue with email');
    await tap('Sign in');
    expect(calls, 0);
    expect(find.text('Enter your password.'), findsOneWidget);
    final fields = find.byType(TextFormField);
    expect(
      tester.widget<EditableText>(find.byType(EditableText).last).obscureText,
      isTrue,
    );
    await tester.enterText(fields.first, ' review@example.invalid ');
    await tester.enterText(fields.last, ' sample ');
    await tap('Sign in');
    expect(find.textContaining('Check your email'), findsOneWidget);
    await tap('Sign in');
    expect(calls, 2);
    expect(fields, findsNothing);
    expect(tester.takeException(), isNull);
  });

  test('INR payment extraction excludes failed payments and references', () {
    final now = DateTime(2026, 12, 31);
    for (final sample in [
      'Paid ₹1,23,456.50 to One Cafe via UPI',
      'Sent Rs. 123456.50 to One Cafe\nUPI Ref 123456789012',
      'Paid to One Cafe\nINR 123456.50',
    ]) {
      final draft = UpiReceiptParser.parse(sample, now);
      expect(draft?.title, 'One Cafe', reason: sample);
      expect(draft?.totalPaise, 12345650);
    }
    for (final sample in [
      'Paid ₹100 to Bob\nStatus: Failed',
      'Received ₹250 from Bob',
      'Payment pending to Bob ₹150',
      'UPI Ref 121212121212',
      'Paid ₹250 to Bob. Balance ₹500',
    ]) {
      expect(UpiReceiptParser.parse(sample, now), isNull);
    }
    MoneyUtils.setCurrencyByCode('USD');
    expect(UpiReceiptParser.parse('Paid Rs.420 to Bob', now), isNull);
  });

  testWidgets(
    'unrecognized text needs permission and never saves on dismissal',
    (tester) async {
      var scans = 0;
      var saves = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => SharedReceiptAutoSheet.show(
                  context,
                  currentUser: const AppUser(
                    uid: 'test',
                    displayName: 'Test',
                    email: 'test@example.invalid',
                  ),
                  payload: SharedExpensePayload(
                    sharedText: 'Payment details from shop',
                    receivedAt: DateTime(2026, 1, 1),
                  ),
                  onParseText: (text) async {
                    scans++;
                    return const ExpenseDraft(title: 'Shop', totalPaise: 1200);
                  },
                  onParseImageBytes: (_, _) async => null,
                  onSaveExpense: (e) async {
                    saves++;
                  },
                  generateExpenseId: () => 'test-id',
                  onOpenEditor: (_) {},
                ),
                child: const Text('Share'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Share'));
      await tester.pumpAndSettle();
      expect(scans, 0);
      await tester.tap(find.text('Allow AI and scan'));
      await tester.pumpAndSettle();
      expect(scans, 1);
      expect(find.text('Shop'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(saves, 0);
      await tester.tap(find.text('Share'));
      await tester.pumpAndSettle();
      expect(scans, 2);
      expect(saves, 0);
    },
  );
}
