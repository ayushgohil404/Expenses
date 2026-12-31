import 'package:expenses/screens/auth/email_sign_in_sheet.dart';
import 'package:expenses/services/signup_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('signup waits for code verification before signing in', (
    tester,
  ) async {
    var signedIn = false;
    final attempts = <String?>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: EmailSignInSheet(
            signIn: (email, password) async {
              expect(email, 'new@example.invalid');
              expect(password, 'example123');
              signedIn = true;
            },
            register: (email, code, password) async {
              attempts.add(code);
              if (code == '111111') {
                throw const SignupException('Code rejected');
              }
            },
          ),
        ),
      ),
    );
    Future<void> press(String title) async {
      final target = find.text(title);
      await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await press('Create an account');
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.first, 'new@example.invalid');
    await tester.enterText(fields.last, 'example123');
    await press('Send code');
    expect(signedIn, false);
    await tester.enterText(fields.last, '111111');
    await press('Verify & create account');
    expect(find.text('Code rejected'), findsOneWidget);
    expect(signedIn, false);
    await tester.enterText(fields.last, '123456');
    await press('Verify & create account');
    expect(signedIn, true);
    expect(attempts, [null, '111111', '123456']);
  });
}
