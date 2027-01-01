import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';

import '../../widgets/monetra_kit.dart';

class VerificationPage extends StatefulWidget {
  const VerificationPage({
    super.key,
    required this.user,
    required this.onSignOut,
  });
  final User user;
  final Future<void> Function() onSignOut;

  @override
  State<VerificationPage> createState() => _VerificationPageState();
}

class _VerificationPageState extends State<VerificationPage> {
  bool busy = false;
  String? message;

  Future<void> check({bool resend = false}) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      if (resend) {
        await widget.user.sendEmailVerification();
        message = 'Link sent. Check your inbox and spam folder.';
      } else {
        await widget.user.reload();
        final user = FirebaseAuth.instance.currentUser;
        if (user?.emailVerified == true) {
          await user!.getIdToken(true);
        } else {
          message = 'Open the verification link first, then try again.';
        }
      }
    } catch (_) {
      message = 'Could not verify right now. Wait a minute and try again.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Center(child: MonetraLogoMark(size: 48)),
                const SizedBox(height: 24),
                Text(
                  'Verify your email',
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
                const SizedBox(height: 12),
                Text(
                  'Open the verification link in the inbox for ${widget.user.email}, then return here.',
                ),
                if (message != null)
                  Semantics(liveRegion: true, child: Text(message!)),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: busy ? null : () => check(),
                  child: const Text('I’ve verified my email'),
                ),
                TextButton(
                  onPressed: busy ? null : () => check(resend: true),
                  child: const Text('Send verification link'),
                ),
                TextButton(
                  onPressed: busy ? null : widget.onSignOut,
                  child: const Text('Sign out'),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
