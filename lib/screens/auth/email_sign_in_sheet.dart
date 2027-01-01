import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../widgets/monetra_kit.dart';
import '../../widgets/accessible_banners.dart';

enum _Mode { signIn, signup, reset }

Future<void> _register(String email, String password) async {
  final result = await FirebaseAuth.instance.createUserWithEmailAndPassword(
    email: email,
    password: password,
  );
  final user = result.user;
  if (user == null) throw StateError('Missing Firebase user');
  await user.sendEmailVerification();
}

Future<void> _resetPassword(String email) =>
    FirebaseAuth.instance.sendPasswordResetEmail(email: email);

class EmailSignInSheet extends StatefulWidget {
  const EmailSignInSheet({
    super.key,
    required this.signIn,
    this.accountEmail,
    this.register = _register,
    this.resetPassword = _resetPassword,
  });

  final String? accountEmail;
  final Future<void> Function(String email, String password) signIn;
  final Future<void> Function(String email, String password) register;
  final Future<void> Function(String email) resetPassword;

  @override
  State<EmailSignInSheet> createState() => _EmailSignInSheetState();
}

class _EmailSignInSheetState extends State<EmailSignInSheet> {
  late final _email = TextEditingController(text: widget.accountEmail);
  bool get _setting => widget.accountEmail != null;
  final _password = TextEditingController();
  final _passwordFocus = FocusNode();
  final _form = GlobalKey<FormState>();
  _Mode _mode = _Mode.signIn;
  bool _hidden = true;
  bool _busy = false;
  bool _submitted = false;
  String? _error;
  String? _notice;

  bool get _signup => _mode == _Mode.signup;
  bool get _reset => _mode == _Mode.reset;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  void _switch(_Mode mode) {
    FocusScope.of(context).unfocus();
    TextInput.finishAutofillContext(shouldSave: false);
    _password.clear();
    setState(() {
      _mode = mode;
      _hidden = true;
      _busy = false;
      _submitted = false;
      _error = null;
      _notice = null;
    });
  }

  Future<void> _submit() async {
    if (_busy) return;
    setState(() {
      _submitted = true;
      _error = null;
      _notice = null;
    });
    if (!_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    final email = _email.text.trim();
    setState(() => _busy = true);
    try {
      if (_reset) {
        try {
          await widget.resetPassword(email);
        } on FirebaseAuthException catch (e) {
          if (e.code != 'user-not-found') rethrow;
        }
        if (mounted) {
          setState(() {
            _busy = false;
            _notice = 'Reset requested. If this email is registered, check your inbox and Spam folder for a link from Firebase.';
          });
        }
        return;
      }
      if (_signup) {
        await widget.register(email, _password.text);
      } else {
        await widget.signIn(email, _password.text);
      }
      if (!mounted) return;
      TextInput.finishAutofillContext();
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              _setting
                  ? 'Password saved. Google and email now open the same account.'
                  : _signup
                  ? 'Verification link sent. Check your inbox and Spam folder.'
                  : 'Signed in.',
            ),
          ),
        );
      if (ModalRoute.of(context)?.isCurrent == true) Navigator.pop(context);
    } catch (error) {
      if (!mounted) return;
      // A failed email dispatch can leave a valid, unverified Firebase session.
      // Send the user to the existing retry screen instead of registering again.
      if (_signup && widget.register == _register) {
        final user = FirebaseAuth.instance.currentUser;
        if (user != null &&
            !user.emailVerified &&
            user.email?.toLowerCase() == email.toLowerCase()) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Could not send the verification link. Tap Send verification link to retry.',
              ),
            ),
          );
          Navigator.of(context).pop();
          return;
        }
      }
      setState(() {
        _busy = false;
        _error = switch (error) {
          FirebaseAuthException(code: 'requires-recent-login') =>
            'Sign out and sign in again with Google before setting a password.',
          FirebaseAuthException(code: 'email-already-in-use') => 'Already registered? Sign in with Google or use Forgot password to access the same account.',
          FirebaseAuthException(code: 'weak-password') =>
            'Choose a stronger password.',
          FirebaseAuthException(code: 'network-request-failed') =>
            'Check your internet connection and try again.',
          FirebaseAuthException(code: 'too-many-requests') =>
            'Too many attempts. Try again later.',
          FirebaseAuthException(code: 'operation-not-allowed') =>
            'Email sign-in is unavailable. Try Google instead.',
          FirebaseAuthException(code: 'invalid-email') =>
            'Enter a valid email address.',
          FirebaseAuthException(
            code: 'invalid-credential' || 'user-not-found' || 'wrong-password',
          ) =>
            'Check your email and password and try again.',
          _ =>
            _setting
                ? 'Could not save your password. Try again.'
                : _reset
                ? 'Could not send the reset link. Please try again.'
                : _signup
                ? 'Could not create your account. Please try again.'
                : 'Could not sign in. Please try again.',
        };
      });
    }
  }

  InputDecoration _decoration(String label, {Widget? suffix}) {
    final theme = Theme.of(context);
    final errorBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: theme.colorScheme.error, width: 1.5),
    );
    return InputDecoration(
      labelText: label,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
      constraints: const BoxConstraints(minHeight: 56),
      suffixIcon: suffix,
      errorMaxLines: 3,
      errorBorder: errorBorder,
      focusedErrorBorder: errorBorder,
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy && !_reset,
    onPopInvokedWithResult: (popped, _) {
      if (!popped && !_busy && _reset) _switch(_Mode.signIn);
    },
    child: Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leading: BackButton(
          onPressed: () {
            if (!_busy) Navigator.maybePop(context);
          },
        ),
        title: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            MonetraLogoMark(size: 30),
            SizedBox(width: 10),
            Text('Monetra'),
          ],
        ),
        centerTitle: true,
      ),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 488),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
              child: AutofillGroup(
                key: ValueKey(_mode),
                onDisposeAction: AutofillContextAction.cancel,
                child: Form(
                  key: _form,
                  autovalidateMode: _submitted
                      ? AutovalidateMode.onUserInteraction
                      : AutovalidateMode.disabled,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Align(
                        alignment: Alignment.centerLeft,
                        child: BunnyMascotStage(
                          pose: BunnyMascotPose.hero,
                          size: 76,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        _setting
                            ? 'Set a password'
                            : _reset
                            ? 'Reset your password'
                            : _signup
                            ? 'Create your account'
                            : 'Sign in with email',
                        style: Theme.of(context).textTheme.headlineMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _setting
                            ? 'Use Google or a password to open the same Monetra account.'
                            : _reset
                            ? 'Enter your account email. Check your inbox and Spam folder for the reset link.'
                            : _signup
                            ? 'Monetra is free. Verify your email to finish creating your account.'
                            : 'Use your Monetra password. If you joined with Google, you can set a password in Account & Settings.',
                      ),
                      const SizedBox(height: 20),
                      TextFormField(
                        key: ValueKey('email-${_mode.name}'),
                        controller: _email,
                        onChanged: (_) {
                          if (_notice != null || _error != null) {
                            setState(() {
                              _notice = null;
                              _error = null;
                            });
                          }
                        },
                        readOnly: _busy || _setting,
                        decoration: _decoration('Email address'),
                        keyboardType: TextInputType.emailAddress,
                        textInputAction: _reset
                            ? TextInputAction.send
                            : TextInputAction.next,
                        autocorrect: false,
                        enableSuggestions: false,
                        autofillHints: [
                          _reset || _signup
                              ? AutofillHints.email
                              : AutofillHints.username,
                        ],
                        onFieldSubmitted: (_) {
                          if (_reset) {
                            _submit();
                          } else {
                            _passwordFocus.requestFocus();
                          }
                        },
                        validator: (v) =>
                            RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$')
                                .hasMatch(v?.trim() ?? '')
                            ? null
                            : 'Enter a valid email address.',
                      ),
                      if (!_reset) ...[
                        const SizedBox(height: 18),
                        TextFormField(
                          key: ValueKey('password-${_mode.name}'),
                          controller: _password,
                          focusNode: _passwordFocus,
                          readOnly: _busy,
                          decoration: _decoration(
                            (_setting || _signup)
                                ? 'Password (8–128 characters)'
                                : 'Password',
                            suffix: IconButton(
                              tooltip: _hidden
                                  ? 'Show password'
                                  : 'Hide password',
                              onPressed: _busy
                                  ? null
                                  : () {
                                      final selection = _password.selection;
                                      setState(() => _hidden = !_hidden);
                                      _passwordFocus.requestFocus();
                                      if (selection.isValid) {
                                        _password.selection = selection;
                                      }
                                    },
                              icon: Icon(
                                _hidden
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined,
                              ),
                            ),
                          ),
                          obscureText: _hidden,
                          autocorrect: false,
                          enableSuggestions: false,
                          textInputAction: TextInputAction.done,
                          autofillHints: [
                            (_setting || _signup)
                                ? AutofillHints.newPassword
                                : AutofillHints.password,
                          ],
                          onFieldSubmitted: (_) => _submit(),
                          validator: (v) => v == null || v.isEmpty
                              ? 'Enter your password.'
                              : (_setting || _signup) &&
                                    (v.length < 8 || v.length > 128)
                              ? 'Use 8–128 characters.'
                              : null,
                        ),
                      ],
                      if (!_setting && _mode == _Mode.signIn)
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton(
                            onPressed: _busy
                                ? null
                                : () => _switch(_Mode.reset),
                            child: const Text('Forgot password?'),
                          ),
                        ),
                      if (_error != null || _notice != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: _error != null
                              ? AccessibleErrorBanner(message: _error!)
                              : Semantics(
                                  liveRegion: true,
                                  child: Card(
                                    child: Padding(
                                      padding: const EdgeInsets.all(14),
                                      child: Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          const Icon(
                                            Icons.mark_email_read_outlined,
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(child: Text(_notice!)),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                        ),
                      SizedBox(height: _mode == _Mode.signIn ? 8 : 20),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(52),
                        ),
                        onPressed: _busy ? null : _submit,
                        child: Text(
                          _busy
                              ? (_setting
                                    ? 'Saving password…'
                                    : _reset
                                    ? 'Requesting reset link…'
                                    : _signup
                                    ? 'Sending verification link…'
                                    : 'Signing in…')
                              : _setting
                              ? 'Save password'
                              : _reset
                              ? (_notice == null
                                    ? 'Send reset link'
                                    : 'Resend reset link')
                              : _signup
                              ? 'Send verification link'
                              : 'Sign in',
                        ),
                      ),
                      const SizedBox(height: 16),
                      if (!_setting)
                        TextButton(
                          onPressed: _busy
                              ? null
                              : () => _switch(
                                  _mode == _Mode.signIn
                                      ? _Mode.signup
                                      : _Mode.signIn,
                                ),
                          child: Text(
                            _reset
                                ? 'Back to sign in'
                                : _signup
                                ? 'Already registered? Sign in'
                                : 'Create an account',
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
