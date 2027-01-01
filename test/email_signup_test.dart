import 'package:expenses/screens/auth/email_sign_in_sheet.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<void> press(WidgetTester tester, String title) async {
    final target = find.text(title);
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  testWidgets('Signup sends a Firebase link once and separates the buttons', (
    tester,
  ) async {
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: EmailSignInSheet(
          signIn: (_, _) async => fail('Should not sign in twice'),
          register: (email, password) async {
            expect(email, 'new@example.invalid');
            expect(password, 'example123');
            calls++;
          },
        ),
      ),
    );
    await press(tester, 'Create an account');
    final fields = find.byType(TextFormField);
    expect(fields, findsNWidgets(2));
    final gap =
        tester.getTopLeft(find.byType(TextButton).last).dy -
        tester.getBottomLeft(find.byType(FilledButton)).dy;
    expect(gap, greaterThanOrEqualTo(16));
    await tester.enterText(fields.first, ' new@example.invalid ');
    await tester.enterText(fields.last, 'example123');
    await press(tester, 'Send verification link');
    expect(calls, 1);
  });

  for (final size in [const Size(360, 740), const Size(1280, 720)]) {
    testWidgets('Reset validates email only and returns to sign-in at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final requests = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: EmailSignInSheet(
            signIn: (_, _) async => fail('Unexpected sign-in'),
            resetPassword: (email) async {
              requests.add(email);
            },
          ),
        ),
      );
      final fields = find.byType(TextFormField);
      await tester.enterText(fields.first, 'invalid');
      await tester.enterText(fields.last, 'private');
      await press(tester, 'Forgot password?');
      expect(fields, findsOneWidget);
      await press(tester, 'Send reset link');
      expect(find.text('Enter a valid email address.'), findsOneWidget);
      expect(requests, isEmpty);
      await tester.enterText(fields.first, ' user@example.invalid ');
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.pumpAndSettle();
      expect(requests, ['user@example.invalid']);
      expect(find.textContaining('check your inbox'), findsOneWidget);
      expect(find.textContaining('Spam folder'), findsWidgets);
      await press(tester, 'Back to sign in');
      expect(fields, findsNWidgets(2));
      expect(
        tester.widget<TextFormField>(fields.last).controller!.text,
        isEmpty,
      );
      expect(
        tester.widget<TextFormField>(fields.first).controller!.text.trim(),
        requests.single,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'Unknown address gives the same reset confirmation and back returns to login',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: EmailSignInSheet(
            signIn: (_, _) async {},
            resetPassword: (_) async =>
                throw FirebaseAuthException(code: 'user-not-found'),
          ),
        ),
      );
      await press(tester, 'Forgot password?');
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('Sign in with email'), findsOneWidget);
      await press(tester, 'Forgot password?');
      await tester.enterText(
        find.byType(TextFormField),
        'unknown@example.invalid',
      );
      await press(tester, 'Send reset link');
      expect(find.textContaining('check your inbox'), findsOneWidget);
    },
  );

  testWidgets('Visibility toggle preserves password and editing position', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(home: EmailSignInSheet(signIn: (_, _) async {})),
    );
    final password = find.byType(TextFormField).last;
    await tester.enterText(password, 'secret value');
    final controller = tester.widget<TextFormField>(password).controller!;
    controller.selection = const TextSelection.collapsed(offset: 4);
    await tester.tap(find.byTooltip('Show password'));
    await tester.pumpAndSettle();
    expect(controller.text, 'secret value');
    expect(controller.selection.baseOffset, 4);
    expect(
      tester.widget<EditableText>(find.byType(EditableText).last).obscureText,
      isFalse,
    );
    await press(tester, 'Create an account');
    expect(find.text('secret value'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Google password setup locks the email and validates the password',
    (tester) async {
      String? saved;
      await tester.pumpWidget(
        MaterialApp(
          home: EmailSignInSheet(
            accountEmail: 'linked@example.invalid',
            signIn: (email, password) async {
              expect(email, 'linked@example.invalid');
              saved = password;
            },
          ),
        ),
      );
      final fields = find.byType(TextField);
      expect(tester.widget<TextField>(fields.first).readOnly, isTrue);
      await tester.enterText(fields.last, 'short');
      await press(tester, 'Save password');
      expect(saved, isNull);
      await tester.enterText(fields.last, 'password-123');
      await press(tester, 'Save password');
      expect(saved, 'password-123');
    },
  );

  testWidgets('Reset failure offers a retry without claiming delivery', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: EmailSignInSheet(
          signIn: (_, _) async {},
          resetPassword: (_) async =>
              throw FirebaseAuthException(code: 'network-request-failed'),
        ),
      ),
    );
    await press(tester, 'Forgot password?');
    await tester.enterText(find.byType(TextFormField), 'retry@example.invalid');
    await press(tester, 'Send reset link');
    expect(find.textContaining('Check your internet'), findsOneWidget);
    expect(find.textContaining('Reset requested'), findsNothing);
    expect(find.text('Send reset link'), findsOneWidget);
  });
}
