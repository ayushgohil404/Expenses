import 'package:expenses/screens/settings/confirm_identity_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('Cancelling Google reauthentication never confirms deletion', (
    tester,
  ) async {
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: ConfirmIdentityPage(
          google: true,
          verify: (_) async {
            calls++;
          },
        ),
      ),
    );
    expect(find.byType(TextField), findsNothing);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(calls, 0);
  });

  testWidgets(
    'Deletion requires a password and keeps failed verification on screen',
    (tester) async {
      var calls = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: ConfirmIdentityPage(
            google: false,
            verify: (_) async {
              calls++;
              throw Exception('test rejection');
            },
          ),
        ),
      );
      final submit = find.text('Verify password and delete');
      await tester.tap(submit);
      await tester.pump();
      expect(calls, 0);
      expect(find.text('Enter your password.'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'test only');
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(calls, 1);
      expect(find.textContaining('Could not confirm'), findsOneWidget);
    },
  );
}
