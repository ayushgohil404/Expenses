import 'dart:async';
import 'dart:math' as math;

import 'email_sign_in_sheet.dart';

import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuthException;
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
  final Future<void> Function()? onGoogleRedirect;
  final Future<void> Function(String email, String password)? onEmailSignIn;
  final VoiceAssistantService? voiceService;

  const LoginScreen({
    super.key,
    required this.onGoogleSignIn,
    this.onGoogleRedirect,
    this.onEmailSignIn,
    this.voiceService,
  });

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  bool _isLoading = false;
  bool _useRedirect = false;
  String? _errorMessage;
  bool _previewSplitMode = true;
  int _selectedMonthIndex = 2;

  static const _personalPreviewPoints = <MonetraBarPoint>[
    MonetraBarPoint(label: 'Jan', paise: 840000),
    MonetraBarPoint(label: 'Feb', paise: 620000),
    MonetraBarPoint(label: 'Mar', paise: 1140000),
    MonetraBarPoint(label: 'Apr', paise: 760000),
    MonetraBarPoint(label: 'May', paise: 980000),
  ];

  static const _splitPreviewPoints = <MonetraBarPoint>[
    MonetraBarPoint(label: 'Jan', paise: 420000),
    MonetraBarPoint(label: 'Feb', paise: 510000),
    MonetraBarPoint(label: 'Mar', paise: 890000),
    MonetraBarPoint(label: 'Apr', paise: 470000),
    MonetraBarPoint(label: 'May', paise: 640000),
  ];

  Future<void> _handleSignIn() async {
    if (_isLoading) return;

    unawaited(HapticFeedback.lightImpact());
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      await (_useRedirect ? widget.onGoogleRedirect! : widget.onGoogleSignIn)();
    } on FirebaseAuthException catch (error) {
      if (!mounted) return;
      if (error.code == 'popup-closed-by-user' ||
          error.code == 'cancelled-popup-request') {
        return;
      }
      setState(() {
        _useRedirect =
            error.code == 'popup-blocked' && widget.onGoogleRedirect != null;
        _errorMessage = switch (error.code) {
          'popup-blocked' =>
            _useRedirect
                ? 'Your browser blocked the Google window. Continue in this tab or open Monetra in Chrome or Safari.'
                : 'Allow popups for Monetra, then try again.',
          'unauthorized-domain' => 'Google sign-in is not enabled for this website. Please contact support.',
          'network-request-failed' => 'Check your connection and try again.',
          _ =>
            'Google sign-in failed. Try opening Monetra in Chrome or Safari.',
        };
      });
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
    final tokens = AppTheme.tokensOf(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    const obsidianBg = Color(0xFF0D0E12);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: obsidianBg,
        body: SafeArea(
          bottom: false,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final maxCardWidth = math.min(312.0, constraints.maxWidth - 40.0);
              final wide = constraints.maxWidth >= 680;
              final compactHeight = constraints.maxHeight < (wide ? 840 : 700);

              final shortDesktop = wide && compactHeight;
              final content = SingleChildScrollView(
                padding: wide ? const EdgeInsets.only(bottom: 20) : null,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: wide ? 0 : constraints.maxHeight,
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Top Obsidian Hero Stage
                      Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 480),
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(
                              20,
                              compactHeight ? 10 : 14,
                              20,
                              compactHeight ? 16 : 22,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                // Header Row: Monetra Logo + User Guide / Voice controls
                                Row(
                                  children: [
                                    const MonetraLogoMark(
                                      size: 34,
                                      heroTag: 'brand_logo_hero',
                                    ),
                                    const SizedBox(width: 10),
                                    const Expanded(
                                      child: Text(
                                        'Monetra',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 20,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: -0.45,
                                        ),
                                      ),
                                    ),
                                    if (widget.voiceService != null) ...[
                                      ValueListenableBuilder<bool>(
                                        valueListenable:
                                            widget.voiceService!.isMuted,
                                        builder: (context, muted, _) {
                                          return IconButton(
                                            onPressed: () => widget
                                                .voiceService!
                                                .toggleMute(),
                                            tooltip: muted
                                                ? 'Unmute voice guide'
                                                : 'Mute voice guide',
                                            constraints: const BoxConstraints(
                                              minWidth: 48,
                                              minHeight: 48,
                                            ),
                                            icon: BlurIconCrossfade(
                                              child: Icon(
                                                muted
                                                    ? Icons.volume_off_rounded
                                                    : Icons.volume_up_rounded,
                                                key: ValueKey(muted),
                                                color: Colors.white,
                                                size: 20,
                                              ),
                                            ),
                                          );
                                        },
                                      ),
                                    ],
                                    TextButton(
                                      onPressed: () => _openDoc(
                                        'User Guide',
                                        'docs/USER_GUIDE.md',
                                      ),
                                      style: TextButton.styleFrom(
                                        foregroundColor: const Color(
                                          0xFFD1D6E3,
                                        ),
                                        minimumSize: const Size(48, 48),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                        ),
                                      ),
                                      child: const Text(
                                        'Guide',
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                SizedBox(height: compactHeight ? 12 : 20),

                                // Interactive Phone Frame Showcase + 3D Bunny Mascot
                                StaggeredSlideFade(
                                  index: 0,
                                  child: Center(
                                    child: SizedBox(
                                      width: maxCardWidth,
                                      child: Stack(
                                        clipBehavior: Clip.none,
                                        children: [
                                          Padding(
                                            padding: const EdgeInsets.only(
                                              right: 16,
                                              bottom: 14,
                                            ),
                                            child: _buildPhonePreviewCard(
                                              shortDesktop: shortDesktop,
                                              tokens: tokens,
                                              disableAnimations:
                                                  disableAnimations,
                                            ),
                                          ),
                                          Positioned(
                                            right: 0,
                                            bottom: 0,
                                            child: Semantics(
                                              button: true,
                                              excludeSemantics: true,
                                              label: 'Monetra 3D Bunny mascot. Tap to toggle Personal and Split preview.',
                                              child: BunnyMascotStage(
                                                pose: BunnyMascotPose.hero,
                                                size: compactHeight ? 84 : 96,
                                                borderRadius:
                                                    BorderRadius.circular(22),
                                                onTap: () {
                                                  _togglePreviewMode();
                                                },
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),

                      // Elevated Pure White Bottom Sheet
                      Container(
                        width: double.infinity,
                        decoration: BoxDecoration(
                          color: tokens.surface,
                          borderRadius: wide
                              ? BorderRadius.circular(28)
                              : const BorderRadius.vertical(
                                  top: Radius.circular(32),
                                ),
                          border: isDark
                              ? const Border(
                                  top: BorderSide(
                                    color: Color(0xFF262B38),
                                    width: 1,
                                  ),
                                )
                              : null,
                        ),
                        child: SafeArea(
                          top: false,
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 460),
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  24,
                                  22,
                                  24,
                                  14,
                                ),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    StaggeredSlideFade(
                                      index: 1,
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          Semantics(
                                            header: true,
                                            child: Text(
                                              shortDesktop
                                                  ? 'Track expenses and split bills'
                                                  : 'All your expenses &\nsplits in one place',
                                              textAlign: TextAlign.center,
                                              style: TextStyle(
                                                color: tokens.textPrimary,
                                                fontSize: shortDesktop
                                                    ? 22
                                                    : 26,
                                                fontWeight: FontWeight.w800,
                                                height: 1.15,
                                                letterSpacing: -0.65,
                                              ),
                                            ),
                                          ),
                                          if (!shortDesktop) ...[
                                            const SizedBox(height: 8),
                                            Text(
                                              'Track personal spend and group splits in one synced multi-currency ledger.',
                                              textAlign: TextAlign.center,
                                              style: AppTheme.tabular(
                                                TextStyle(
                                                  color: tokens.textSecondary,
                                                  fontSize: 14.5,
                                                  height: 1.4,
                                                  fontWeight: FontWeight.w400,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                    SizedBox(height: shortDesktop ? 10 : 18),

                                    SafeAnimatedSize(
                                      curve: MotionSprings.easeOutExpo,
                                      alignment: Alignment.topCenter,
                                      child: AnimatedSwitcher(
                                        duration: disableAnimations
                                            ? Duration.zero
                                            : const Duration(milliseconds: 220),
                                        switchInCurve:
                                            MotionSprings.easeOutExpo,
                                        switchOutCurve:
                                            MotionSprings.easeInFast,
                                        child: _errorMessage == null
                                            ? const SizedBox.shrink()
                                            : Padding(
                                                key: ValueKey(_errorMessage),
                                                padding: const EdgeInsets.only(
                                                  bottom: 16,
                                                ),
                                                child: AccessibleErrorBanner(
                                                  message: _errorMessage!,
                                                ),
                                              ),
                                      ),
                                    ),

                                    StaggeredSlideFade(
                                      index: 2,
                                      child: SpringTapScale(
                                        springWhenNoCallback: true,
                                        enabled: !_isLoading,
                                        child: FilledButton(
                                          onPressed: _isLoading
                                              ? null
                                              : _handleSignIn,
                                          style: FilledButton.styleFrom(
                                            backgroundColor: isDark
                                                ? const Color(0xFF090A0D)
                                                : tokens.obsidian,
                                            foregroundColor: Colors.white,
                                            disabledBackgroundColor: isDark
                                                ? const Color(0xFF1C202B)
                                                : const Color(0xFF2B303D),
                                            disabledForegroundColor:
                                                Colors.white70,
                                            minimumSize: const Size.fromHeight(
                                              56,
                                            ),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 18,
                                              vertical: 12,
                                            ),
                                            shape: StadiumBorder(
                                              side: isDark
                                                  ? const BorderSide(
                                                      color: Color(0xFF32394A),
                                                    )
                                                  : BorderSide.none,
                                            ),
                                          ),
                                          child: Row(
                                            mainAxisAlignment:
                                                MainAxisAlignment.center,
                                            children: [
                                              if (_isLoading)
                                                const ExcludeSemantics(
                                                  child: SizedBox(
                                                    width: 18,
                                                    height: 18,
                                                    child:
                                                        CircularProgressIndicator(
                                                          strokeWidth: 2.2,
                                                          color: Colors.white,
                                                        ),
                                                  ),
                                                )
                                              else
                                                const Icon(
                                                  Icons.login_rounded,
                                                  size: 20,
                                                  color: Colors.white,
                                                ),
                                              const SizedBox(width: 10),
                                              Flexible(
                                                child: Text(
                                                  _isLoading
                                                      ? 'Signing in...'
                                                      : _useRedirect
                                                      ? 'Continue in this tab'
                                                      : 'Continue with Google',
                                                  textAlign: TextAlign.center,
                                                  maxLines: 2,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    fontSize: 16,
                                                    fontWeight: FontWeight.w700,
                                                    letterSpacing: -0.2,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                    if (widget.onEmailSignIn
                                        case final signIn?) ...[
                                      const SizedBox(height: 10),
                                      OutlinedButton.icon(
                                        style: OutlinedButton.styleFrom(
                                          minimumSize: const Size(48, 52),
                                        ),
                                        icon: const Icon(
                                          Icons.mail_outline_rounded,
                                        ),
                                        label: const Text(
                                          'Continue with email',
                                        ),
                                        onPressed: _isLoading
                                            ? null
                                            : wide
                                            ? () => showDialog<void>(
                                                context: context,
                                                barrierDismissible: false,
                                                builder: (_) => Dialog(
                                                  child: ConstrainedBox(
                                                    constraints:
                                                        const BoxConstraints(
                                                          maxWidth: 460,
                                                        ),
                                                    child: EmailSignInSheet(
                                                      signIn: signIn,
                                                    ),
                                                  ),
                                                ),
                                              )
                                            : () => showModalBottomSheet<void>(
                                                context: context,
                                                useSafeArea: true,
                                                isScrollControlled: true,
                                                isDismissible: false,
                                                enableDrag: false,
                                                builder: (_) =>
                                                    EmailSignInSheet(
                                                      signIn: signIn,
                                                    ),
                                              ),
                                      ),
                                    ],
                                    const SizedBox(height: 14),

                                    StaggeredSlideFade(
                                      index: 3,
                                      child: Wrap(
                                        alignment: WrapAlignment.center,
                                        spacing: 4,
                                        runSpacing: 2,
                                        children: [
                                          _buildFooterLink(
                                            label: 'Privacy Policy',
                                            color: isDark
                                                ? tokens.cobaltLight
                                                : tokens.cobalt,
                                            onPressed: () => _openDoc(
                                              'Privacy Policy',
                                              'docs/PRIVACY_POLICY.md',
                                            ),
                                          ),
                                          _buildFooterLink(
                                            label: 'Terms & Conditions',
                                            color: isDark
                                                ? tokens.cobaltLight
                                                : tokens.cobalt,
                                            onPressed: () => _openDoc(
                                              'Terms & Conditions',
                                              'docs/TERMS_AND_CONDITIONS.md',
                                            ),
                                          ),
                                          _buildFooterLink(
                                            label: 'User Guide',
                                            color: isDark
                                                ? tokens.cobaltLight
                                                : tokens.cobalt,
                                            onPressed: () => _openDoc(
                                              'User Guide',
                                              'docs/USER_GUIDE.md',
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
              if (!wide) return content;
              return Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 500),
                  child: content,
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildFooterLink({
    required String label,
    required Color color,
    required VoidCallback onPressed,
  }) {
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        foregroundColor: color,
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      ),
      child: Text(
        label,
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
    );
  }

  Widget _buildPhonePreviewCard({
    required bool shortDesktop,
    required MonetraColors tokens,
    required bool disableAnimations,
  }) {
    final points = _previewSplitMode
        ? _splitPreviewPoints
        : _personalPreviewPoints;

    return DragTiltCard(
      child: MouseSpotlightSurface(
        borderRadius: BorderRadius.circular(28),
        child: Container(
          decoration: BoxDecoration(
            color: const Color(0xFF151821),
            borderRadius: BorderRadius.circular(28),
            border: Border.all(color: const Color(0xFF2D3343), width: 1.5),
            boxShadow: [
              BoxShadow(
                color: tokens.cobalt.withValues(alpha: 0.14),
                blurRadius: 22,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Top Dark Notification Banner inside phone bezel
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 48,
                        height: 5,
                        margin: const EdgeInsets.only(bottom: 10),
                        decoration: BoxDecoration(
                          color: const Color(0xFF262B38),
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                    ),
                    Semantics(
                      button: true,
                      label: _previewSplitMode
                          ? 'Split preview active. Tap to switch to Personal preview.'
                          : 'Personal preview active. Tap to switch to Split preview.',
                      child: InkWell(
                        borderRadius: BorderRadius.circular(18),
                        onTap: _togglePreviewMode,
                        child: Container(
                          constraints: const BoxConstraints(minHeight: 48),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFF0D0E12),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: const Color(0xFF262B38)),
                          ),
                          child: ExcludeSemantics(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    const MonetraLogoMark(size: 18),
                                    const SizedBox(width: 6),
                                    const Expanded(
                                      child: Text(
                                        'Monetra',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                    Text(
                                      _previewSplitMode ? 'Split' : 'Personal',
                                      style: const TextStyle(
                                        color: Color(0xFF93C5FD),
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                AnimatedSwitcher(
                                  duration: disableAnimations
                                      ? Duration.zero
                                      : const Duration(milliseconds: 220),
                                  child: Text(
                                    _previewSplitMode
                                        ? 'Dinner ${MoneyUtils.formatAmount(128000)} split with Rahul · Owes ${MoneyUtils.formatAmount(64000)}'
                                        : 'March spend ${MoneyUtils.formatAmount(1140000)} across 18 entries',
                                    key: ValueKey(_previewSplitMode),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTheme.tabular(
                                      const TextStyle(
                                        color: Color(0xFFE5E7EB),
                                        fontSize: 12.5,
                                        height: 1.35,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    Expanded(
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 6,
                                          horizontal: 8,
                                        ),
                                        decoration: BoxDecoration(
                                          color: _previewSplitMode
                                              ? Colors.white
                                              : const Color(0xFF1C202B),
                                          borderRadius: BorderRadius.circular(
                                            999,
                                          ),
                                        ),
                                        alignment: Alignment.center,
                                        child: Text(
                                          'Split view',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: _previewSplitMode
                                                ? const Color(0xFF0D0E12)
                                                : Colors.white,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 6,
                                          horizontal: 8,
                                        ),
                                        decoration: BoxDecoration(
                                          color: !_previewSplitMode
                                              ? Colors.white
                                              : const Color(0xFF1C202B),
                                          borderRadius: BorderRadius.circular(
                                            999,
                                          ),
                                        ),
                                        alignment: Alignment.center,
                                        child: Text(
                                          'Personal',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: !_previewSplitMode
                                                ? const Color(0xFF0D0E12)
                                                : Colors.white,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // Lower Pure White Bar Chart Preview inside phone bezel
              Theme(
                data: AppTheme.light(),
                child: Container(
                  width: double.infinity,
                  color: Colors.white,
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ExcludeSemantics(
                        child: MonetraBarChart(
                          points: points,
                          selectedIndex: _selectedMonthIndex,
                          height: shortDesktop ? 80 : 108,
                          onSelect: (index) {
                            setState(() => _selectedMonthIndex = index);
                          },
                        ),
                      ),
                      const SizedBox(height: 8),
                      ExcludeSemantics(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF5F6FA),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: const Color(0xFFE5E7EF)),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.bar_chart_rounded,
                                size: 16,
                                color: tokens.cobalt,
                              ),
                              const SizedBox(width: 6),
                              const Expanded(
                                child: Text(
                                  'Spending pulse',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: Color(0xFF0D0E12),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              const Icon(
                                Icons.chevron_right_rounded,
                                size: 16,
                                color: Color(0xFF4B5563),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
