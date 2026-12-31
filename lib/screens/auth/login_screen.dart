import 'dart:async';

import 'email_sign_in_sheet.dart';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../services/auth_service.dart';
import '../../services/voice_assistant_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/money_utils.dart';
import '../../widgets/accessible_banners.dart';
import '../../widgets/monetra_kit.dart';
import '../../widgets/motion_primitives.dart';
import '../../widgets/simple_markdown_view.dart';

/// High-contrast Monetra Obsidian + Pure White sign-in screen pairing the
/// 3D Bunny Mascot with an interactive live ledger & bar-chart preview.
class LoginScreen extends StatefulWidget {
  final Future<void> Function() onGoogleSignIn;
  final Future<void> Function(String email, String password)? onEmailSignIn;
  final VoiceAssistantService? voiceService;

  const LoginScreen({
    super.key,
    required this.onGoogleSignIn,
    this.onEmailSignIn,
    this.voiceService,
  });

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  bool _isLoading = false;
  String? _errorMessage;
  bool _previewSplitMode = true;
  Future<void> _handleSignIn() async {
    if (_isLoading) return;

    unawaited(HapticFeedback.lightImpact());
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      await widget.onGoogleSignIn();
    } on AuthCancelledException {
      // User dismissed the Google account picker intentionally; fail silently.
    } catch (error) {
      if (!mounted) return;
      final raw = error.toString().replaceFirst('Exception: ', '').trim();
      setState(() {
        _errorMessage = raw.isNotEmpty
            ? raw
            : 'Could not sign in with Google. Please try again.';
      });
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  void _openDoc(String title, String assetPath) {
    Navigator.push(
      context,
      SmoothPageRoute(
        builder: (_) =>
            SimpleMarkdownAssetScreen(title: title, assetPath: assetPath),
      ),
    );
  }

  void _togglePreviewMode() {
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _previewSplitMode = !_previewSplitMode;
    });
    widget.voiceService?.speak(
      _previewSplitMode
          ? 'Split ledger preview: Dinner ${MoneyUtils.formatAmount(128000)} split with Rahul.'
          : 'Personal ledger preview: March spend ${MoneyUtils.formatAmount(1140000)}.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppTheme.tokensOf(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    const ink = Color(0xff073e38);
    const mint = Color(0xffe3f1ef);
    final voice = widget.voiceService;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: colors.surface,
        body: LayoutBuilder(
          builder: (context, box) {
            final wide = box.maxWidth >= 860;
            final compact = !wide && box.maxHeight < 760;
            final inset = MediaQuery.paddingOf(context).top;
            final hero = ColoredBox(
              color: mint,
              child: SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: wide ? box.maxHeight : 0,
                  ),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      wide ? 48 : 22,
                      inset + (wide ? 32 : 10),
                      wide ? 48 : 22,
                      wide ? 42 : 18,
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            const MonetraLogoMark(
                              size: 36,
                              heroTag: 'brand_logo_hero',
                            ),
                            const SizedBox(width: 10),
                            const Expanded(
                              child: Text(
                                'Monetra',
                                style: TextStyle(
                                  color: ink,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 22,
                                  letterSpacing: -.8,
                                ),
                              ),
                            ),
                            if (voice != null)
                              ValueListenableBuilder<bool>(
                                valueListenable: voice.isMuted,
                                builder: (_, muted, _) => IconButton(
                                  tooltip: muted
                                      ? 'Unmute voice guide'
                                      : 'Mute voice guide',
                                  color: ink,
                                  onPressed: voice.toggleMute,
                                  icon: Icon(
                                    muted
                                        ? Icons.volume_off_rounded
                                        : Icons.volume_up_rounded,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        if (wide) const SizedBox(height: 28),
                        Column(
                          children: [
                            Semantics(
                              header: true,
                              child: Text(
                                'All your expenses &\nsplits in one place',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: wide
                                      ? (box.maxWidth * .036).clamp(32, 54)
                                      : compact
                                      ? 25
                                      : 29,
                                  letterSpacing: wide ? -1.4 : -.8,
                                  fontWeight: FontWeight.w800,
                                  height: 1.1,
                                  color: ink,
                                ),
                              ),
                            ),
                            SizedBox(
                              height: wide
                                  ? (box.maxHeight * .38).clamp(200, 370)
                                  : compact
                                  ? 118
                                  : 166,
                              child: ShaderMask(
                                blendMode: BlendMode.dstIn,
                                shaderCallback: (bounds) =>
                                    const RadialGradient(
                                      radius: .59,
                                      colors: [
                                        Colors.white,
                                        Colors.white,
                                        Colors.transparent,
                                      ],
                                      stops: [0, .65, 1],
                                    ).createShader(bounds),
                                child: AnimatedSwitcher(
                                  duration:
                                      MediaQuery.disableAnimationsOf(context)
                                      ? Duration.zero
                                      : const Duration(milliseconds: 240),
                                  child: Image.asset(
                                    _previewSplitMode
                                        ? 'assets/images/onboarding_ledger.png'
                                        : 'assets/images/onboarding_ai.png',
                                    key: ValueKey(_previewSplitMode),
                                    fit: BoxFit.contain,
                                    excludeFromSemantics: true,
                                  ),
                                ),
                              ),
                            ),
                            if (wide) const SizedBox(height: 12),
                            Material(
                              color: Colors.white.withValues(alpha: .82),
                              borderRadius: BorderRadius.circular(18),
                              child: InkWell(
                                onTap: _togglePreviewMode,
                                borderRadius: BorderRadius.circular(18),
                                child: Container(
                                  constraints: const BoxConstraints(
                                    maxWidth: 384,
                                    minHeight: 62,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 10,
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        _previewSplitMode
                                            ? Icons.people_alt_outlined
                                            : Icons.receipt_long_outlined,
                                        color: ink,
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              _previewSplitMode
                                                  ? 'Dinner with Rahul'
                                                  : 'Personal spending',
                                              style: const TextStyle(
                                                color: ink,
                                                fontWeight: FontWeight.w700,
                                                fontSize: 15,
                                              ),
                                            ),
                                            Text(
                                              _previewSplitMode
                                                  ? '${MoneyUtils.formatAmount(128000)} split equally'
                                                  : '${MoneyUtils.formatAmount(1140000)} in March',
                                              style: const TextStyle(
                                                color: Color(0xff355b55),
                                                fontSize: 13,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const Icon(
                                        Icons.swap_horiz_rounded,
                                        color: ink,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (wide) const SizedBox(height: 24),
                      ],
                    ),
                  ),
                ),
              ),
            );
            final form = Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 450),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    26,
                    wide ? 46 : 22,
                    26,
                    18 + MediaQuery.paddingOf(context).bottom,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          BunnyMascotStage(
                            pose: BunnyMascotPose.voiceGuide,
                            voice: voice,
                            size: wide ? 76 : 56,
                            circular: true,
                            onTap: voice == null
                                ? null
                                : () => voice.speak(
                                    'Welcome to Monetra. Sign in with Google, or use email to create your free account.',
                                  ),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Welcome',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: wide ? 35 : 26,
                                    color: colors.textPrimary,
                                    letterSpacing: -.8,
                                  ),
                                ),
                                Text(
                                  'Sign in or create a free account.',
                                  style: TextStyle(
                                    fontSize: 15,
                                    height: 1.4,
                                    color: colors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      SizedBox(height: wide ? 32 : 20),
                      if (_errorMessage != null) ...[
                        AccessibleErrorBanner(message: _errorMessage!),
                        const SizedBox(height: 16),
                      ],
                      FilledButton.icon(
                        onPressed: _isLoading ? null : _handleSignIn,
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(48, 56),
                          backgroundColor: dark ? const Color(0xff89ded0) : ink,
                          foregroundColor: dark ? ink : Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(15),
                          ),
                        ),
                        icon: _isLoading
                            ? const SizedBox.square(
                                dimension: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.login_rounded),
                        label: Text(
                          _isLoading ? 'Signing in...' : 'Continue with Google',
                          textAlign: TextAlign.center,
                        ),
                      ),
                      if (widget.onEmailSignIn case final signIn?) ...[
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(48, 56),
                            foregroundColor: colors.textPrimary,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(15),
                            ),
                          ),
                          icon: const Icon(Icons.mail_outline_rounded),
                          label: const Text(
                            'Continue with email',
                            textAlign: TextAlign.center,
                          ),
                          onPressed: _isLoading
                              ? null
                              : () => wide
                                    ? showDialog<void>(
                                        context: context,
                                        barrierDismissible: false,
                                        builder: (_) => Dialog(
                                          child: ConstrainedBox(
                                            constraints: const BoxConstraints(
                                              maxWidth: 440,
                                            ),
                                            child: EmailSignInSheet(
                                              signIn: signIn,
                                            ),
                                          ),
                                        ),
                                      )
                                    : showModalBottomSheet<void>(
                                        context: context,
                                        useSafeArea: true,
                                        isScrollControlled: true,
                                        isDismissible: false,
                                        enableDrag: false,
                                        builder: (_) =>
                                            EmailSignInSheet(signIn: signIn),
                                      ),
                        ),
                      ],
                      SizedBox(height: wide ? 32 : 12),
                      Wrap(
                        alignment: WrapAlignment.center,
                        children: [
                          for (final doc in const {
                            'Privacy Policy': 'PRIVACY_POLICY',
                            'Terms & Conditions': 'TERMS_AND_CONDITIONS',
                            'User Guide': 'USER_GUIDE',
                          }.entries)
                            TextButton(
                              style: TextButton.styleFrom(
                                foregroundColor: colors.textSecondary,
                                minimumSize: const Size(48, 48),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                ),
                              ),
                              onPressed: () =>
                                  _openDoc(doc.key, 'docs/${doc.value}.md'),
                              child: Text(
                                doc.key,
                                style: const TextStyle(fontSize: 13),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            );
            if (wide) {
              return Row(
                children: [
                  Expanded(flex: 11, child: hero),
                  Expanded(flex: 10, child: SingleChildScrollView(child: form)),
                ],
              );
            }
            return SingleChildScrollView(child: Column(children: [hero, form]));
          },
        ),
      ),
    );
  }
}
