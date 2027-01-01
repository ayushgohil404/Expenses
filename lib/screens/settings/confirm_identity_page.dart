import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';

/// The server still requires a recently authenticated token after this step.
class ConfirmIdentityPage extends StatefulWidget {
  const ConfirmIdentityPage({
    super.key,
    required this.google,
    required this.verify,
  });
  final bool google;
  final Future<void> Function(String password) verify;
  @override
  State<ConfirmIdentityPage> createState() => _ConfirmIdentityPageState();
}

class _ConfirmIdentityPageState extends State<ConfirmIdentityPage> {
  final password = TextEditingController();
  bool busy = false;
  String? error;

  @override
  void dispose() {
    password.dispose();
    super.dispose();
  }

  Future<void> confirm() async {
    if (busy) return;
    if (!widget.google && password.text.isEmpty) {
      setState(() => error = 'Enter your password.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.verify(password.text);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        busy = false;
        error = switch (e) {
          FirebaseAuthException(code: 'popup-blocked') =>
            'Allow popups for Monetra to confirm with Google.',
          FirebaseAuthException(code: 'user-mismatch') =>
            'Select the same Google account you used to sign in.',
          FirebaseAuthException(
            code: 'invalid-credential' || 'wrong-password',
          ) =>
            'Check your password and try again.',
          _ => 'Could not confirm your identity. Try again or go back.',
        };
      });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: Scaffold(
      appBar: AppBar(title: const Text('Confirm identity')),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              const Text(
                'For your security, confirm your identity to finish deleting your account. This cannot be undone.',
              ),
              const SizedBox(height: 20),
              if (!widget.google)
                TextField(
                  controller: password,
                  obscureText: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  autofillHints: const [AutofillHints.password],
                  enabled: !busy,
                  decoration: const InputDecoration(
                    labelText: 'Current password',
                    border: OutlineInputBorder(),
                  ),
                ),
              if (error != null)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: busy ? null : confirm,
                style: FilledButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.error,
                  foregroundColor: Theme.of(context).colorScheme.onError,
                ),
                child: Text(
                  busy
                      ? 'Verifying…'
                      : widget.google
                      ? 'Confirm with Google and delete'
                      : 'Verify password and delete',
                ),
              ),
              TextButton(
                onPressed: busy ? null : () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
