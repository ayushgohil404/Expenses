import '../../widgets/monetra_kit.dart';
import '../../services/signup_service.dart';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

class EmailSignInSheet extends StatefulWidget {
  const EmailSignInSheet({
    super.key,
    required this.signIn,
    this.register = signupRequest,
  });
  final Future<void> Function(String, String?, String) register;
  final Future<void> Function(String email, String password) signIn;

  @override
  State<EmailSignInSheet> createState() => _EmailSignInSheetState();
}

class _EmailSignInSheetState extends State<EmailSignInSheet> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _form = GlobalKey<FormState>();
  final _code = TextEditingController();
  bool _signup = false;
  bool _sent = false;
  bool _hidden = true;
  bool _busy = false;
  bool? _codeAvailable;
  @override
  void initState() {
    super.initState();
    if (widget.register != signupRequest) {
      _codeAvailable = true;
    } else {
      codeDeliveryReady().then((ready) {
        if (mounted) setState(() => _codeAvailable = ready);
      });
    }
  }

  String? _error;

  @override
  void dispose() {
    _code.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit({bool useLink = false}) async {
    if (_busy || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final email = _email.text.trim();
      if (_signup && !_sent && _codeAvailable == null && !useLink) {
        setState(() => _busy = false);
        return;
      }
      if (_signup && !_sent && (useLink || _codeAvailable == false)) {
        final result = await FirebaseAuth.instance
            .createUserWithEmailAndPassword(
              email: email,
              password: _password.text,
            );
        try {
          await result.user!.sendEmailVerification();
        } catch (_) {
          // The verification page offers a retry without recreating the user.
        }
        if (mounted) Navigator.of(context).pop();
        return;
      }
      if (_signup) {
        await widget.register(
          email,
          _sent ? _code.text.trim() : null,
          _password.text,
        );
        if (!mounted) return;
        if (!_sent) {
          setState(() {
            _sent = true;
            _busy = false;
          });
          return;
        }
        setState(() {
          _signup = false;
          _sent = false;
        });
      }
      await widget.signIn(email, _password.text);
      if (!mounted) return;
      TextInput.finishAutofillContext();
      if (ModalRoute.of(context)?.isCurrent == true) Navigator.pop(context);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = switch (error) {
          FirebaseAuthException(code: 'email-already-in-use') =>
            'An account already exists. Sign in to continue.',
          FirebaseAuthException(code: 'weak-password') =>
            'Choose a stronger password.',
          SignupException() => error.message,
          FirebaseAuthException(code: 'network-request-failed') =>
            'Check your internet connection and try again.',
          FirebaseAuthException(code: 'too-many-requests') =>
            'Too many attempts. Try again later.',
          FirebaseAuthException(code: 'operation-not-allowed') =>
            'Email sign-in is unavailable. Try Google instead.',
          FirebaseAuthException(
            code: 'invalid-credential' ||
                'invalid-email' ||
                'user-not-found' ||
                'wrong-password',
          ) =>
            'Check your email and password and try again.',
          _ => 'Could not sign in. Please try again.',
        };
      });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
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
                onDisposeAction: AutofillContextAction.cancel,
                child: Form(
                  key: _form,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: BunnyMascotStage(
                          pose: _sent
                              ? BunnyMascotPose.handleBadge
                              : BunnyMascotPose.hero,
                          size: 76,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        _sent
                            ? 'Verify your email'
                            : _signup
                            ? 'Create your account'
                            : 'Sign in with email',
                        style: Theme.of(context).textTheme.headlineMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _sent
                            ? 'Enter the six-digit code sent to ${_email.text.trim()}. It expires in 10 minutes.'
                            : _signup
                            ? _codeAvailable == true
                                  ? 'Monetra is free. We’ll send a code to verify your email.'
                                  : 'Monetra is free. Verify your email to finish creating your account.'
                            : 'Use your Monetra password. If you joined with Google, continue with Google.',
                      ),
                      const SizedBox(height: 20),
                      if (!_sent) ...[
                        TextFormField(
                          controller: _email,
                          enabled: !_busy && !_sent,
                          decoration: const InputDecoration(
                            labelText: 'Email address',
                            border: OutlineInputBorder(),
                          ),
                          keyboardType: TextInputType.emailAddress,
                          textInputAction: TextInputAction.next,
                          autocorrect: false,
                          autofillHints: const [AutofillHints.username],
                          validator: (v) =>
                              RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$')
                                  .hasMatch(v?.trim() ?? '')
                              ? null
                              : 'Enter a valid email address.',
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: _password,
                          enabled: !_busy,
                          decoration: InputDecoration(
                            labelText: _signup
                                ? 'Password (8–128 characters)'
                                : 'Password',
                            border: const OutlineInputBorder(),
                            suffixIcon: IconButton(
                              tooltip: _hidden
                                  ? 'Show password'
                                  : 'Hide password',
                              onPressed: () =>
                                  setState(() => _hidden = !_hidden),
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
                          autofillHints: [
                            _signup
                                ? AutofillHints.newPassword
                                : AutofillHints.password,
                          ],
                          onFieldSubmitted: (_) => _submit(),
                          validator: (v) => v == null || v.isEmpty
                              ? 'Enter your password.'
                              : _signup && (v.length < 8 || v.length > 128)
                              ? 'Use 8–128 characters.'
                              : null,
                        ),
                      ],
                      if (_sent) ...[
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: _code,
                          enabled: !_busy,
                          autofocus: true,
                          decoration: const InputDecoration(
                            labelText: 'Verification code',
                            border: OutlineInputBorder(),
                          ),
                          keyboardType: TextInputType.number,
                          autofillHints: const [AutofillHints.oneTimeCode],
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                            LengthLimitingTextInputFormatter(6),
                          ],
                          onFieldSubmitted: (_) => _submit(),
                          validator: (v) =>
                              v?.length == 6 ? null : 'Enter all six digits.',
                        ),
                        TextButton(
                          onPressed: _busy
                              ? null
                              : () => setState(() {
                                  _sent = false;
                                  _code.clear();
                                  _error = null;
                                }),
                          child: const Text(
                            'Change email or request another code',
                          ),
                        ),
                      ],
                      if (_error != null)
                        Semantics(
                          liveRegion: true,
                          child: Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: Text(
                              _error!,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          ),
                        ),
                      const SizedBox(height: 20),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(52),
                        ),
                        onPressed: _busy || (_signup && _codeAvailable == null)
                            ? null
                            : _submit,
                        child: Text(
                          _busy
                              ? 'Please wait…'
                              : _sent
                              ? 'Verify & create account'
                              : _signup
                              ? _codeAvailable == null
                                    ? 'Please wait…'
                                    : _codeAvailable!
                                    ? 'Send code'
                                    : 'Send verification link'
                              : 'Sign in',
                        ),
                      ),
                      if (_signup && !_sent && _codeAvailable == true)
                        const SizedBox(height: 12),
                      if (_signup && !_sent && _codeAvailable == true)
                        OutlinedButton(
                          onPressed: _busy
                              ? null
                              : () => _submit(useLink: true),
                          child: const Text('Verify by email link instead'),
                        ),
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () => setState(() {
                                _form.currentState?.reset();
                                _email.clear();
                                _code.clear();
                                _password.clear();
                                _sent = false;
                                _signup = !_signup;
                                _hidden = true;
                                _error = null;
                              }),
                        child: Text(
                          _signup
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
