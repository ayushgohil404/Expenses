import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../../models/app_user.dart';
import '../../services/voice_assistant_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/accessible_banners.dart';
import '../../widgets/monetra_kit.dart';
import '../../widgets/motion_primitives.dart';

/// First-login gate shown after Google Sign-In when `user.hasUsername` is false.
class UsernameSetupScreen extends StatefulWidget {
  final AppUser user;
  final Future<void> Function(String username) onClaimUsername;
  final Future<bool> Function(String username)? onCheckAvailability;
  final Future<void> Function()? onSignOut;
  final VoiceAssistantService? voiceService;

  const UsernameSetupScreen({
    super.key,
    required this.user,
    required this.onClaimUsername,
    this.onCheckAvailability,
    this.onSignOut,
    this.voiceService,
  });

  @override
  State<UsernameSetupScreen> createState() => _UsernameSetupScreenState();
}

class _UsernameSetupScreenState extends State<UsernameSetupScreen> {
  final _formKey = GlobalKey<FormState>();
  final _usernameController = TextEditingController();

  bool _isSaving = false;
  bool _isChecking = false;
  bool? _isAvailable;
  String? _errorMessage;
  bool _spokeWelcome = false;

  static final RegExp _usernamePattern = RegExp(r'^[a-z0-9_]{3,20}$');

  String get _firstName {
    final trimmed = widget.user.displayName.trim();
    if (trimmed.isEmpty) return 'there';
    return trimmed.split(RegExp(r'\s+')).first;
  }

  String get _welcomeNarration =>
      'Welcome $_firstName! Pick your permanent at-username so friends can find you and split bills instantly.';

  List<String> get _suggestedHandles {
    final rawName = _firstName
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9_]'), '');
    final emailLocal = widget.user.email
        .split('@')
        .first
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9_]'), '');
    final base = rawName.length >= 3
        ? rawName
        : (emailLocal.length >= 3 ? emailLocal : 'monetra');

    String clampHandle(String candidate) {
      return candidate.length > 20 ? candidate.substring(0, 20) : candidate;
    }

    final candidates = <String>[
      clampHandle(base),
      clampHandle('${base.length > 17 ? base.substring(0, 17) : base}_01'),
      clampHandle('${base.length > 16 ? base.substring(0, 16) : base}_pay'),
    ];

    final seen = <String>{};
    final result = <String>[];
    for (final item in candidates) {
      if (_usernamePattern.hasMatch(item) && seen.add(item)) {
        result.add(item);
      }
    }
    return result;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_spokeWelcome && widget.voiceService != null) {
      _spokeWelcome = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          unawaited(widget.voiceService!.speak(_welcomeNarration));
        }
      });
    }
  }

  @override
  void dispose() {
    unawaited(widget.voiceService?.stopSpeaking() ?? Future<void>.value());
    _usernameController.dispose();
    super.dispose();
  }

  String _normalizeUsername(String raw) {
    return raw.trim().toLowerCase().replaceFirst('@', '');
  }

  Future<void> _checkAvailability() async {
    if (_isChecking || _isSaving || widget.onCheckAvailability == null) return;
    final normalized = _normalizeUsername(_usernameController.text);
    if (!_usernamePattern.hasMatch(normalized)) return;

    setState(() {
      _isChecking = true;
      _errorMessage = null;
      _isAvailable = null;
    });

    try {
      final available = await widget.onCheckAvailability!(normalized);
      if (!mounted) return;
      setState(() => _isAvailable = available);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _errorMessage = error.toString().replaceFirst('Exception: ', '').trim();
      });
    } finally {
      if (mounted) {
        setState(() => _isChecking = false);
      }
    }
  }

  void _applySuggestion(String handle) {
    if (_isSaving) return;
    unawaited(HapticFeedback.selectionClick());
    _usernameController.value = TextEditingValue(
      text: handle,
      selection: TextSelection.collapsed(offset: handle.length),
    );
    setState(() {
      _errorMessage = null;
      _isAvailable = null;
    });
    if (widget.onCheckAvailability != null) {
      unawaited(_checkAvailability());
    }
  }

  Future<void> _handleSave() async {
    if (_isSaving) return;
    if (!_formKey.currentState!.validate()) return;

    final normalized = _normalizeUsername(_usernameController.text);
    FocusScope.of(context).unfocus();
    unawaited(HapticFeedback.mediumImpact());

    setState(() {
      _isSaving = true;
      _errorMessage = null;
    });

    try {
      await widget.onClaimUsername(normalized);
      if (!mounted) return;
      AnimatedSuccessOverlay.show(
        context,
        message: 'Welcome @$normalized!',
      );
    } catch (error) {
      if (!mounted) return;
      final raw = error.toString().replaceFirst('Exception: ', '').trim();
      setState(() {
        _errorMessage = raw.isNotEmpty
            ? raw
            : 'Could not lock handle. Please try again.';
      });
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTheme.tokensOf(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    const obsidianBg = Color(0xFF0D0E12);

    final previewHandle = _normalizeUsername(_usernameController.text);
    final isPatternValid = _usernamePattern.hasMatch(previewHandle);
    final canCheck = isPatternValid &&
        widget.onCheckAvailability != null &&
        !_isSaving &&
        !_isChecking;

    return Scaffold(
      backgroundColor: obsidianBg,
      body: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            return SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Top Obsidian Stage
                    Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 480),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(20, 10, 20, 22),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  const MonetraLogoMark(size: 32),
                                  const SizedBox(width: 10),
                                  const Expanded(
                                    child: Text(
                                      'Choose @handle',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 17,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: -0.3,
                                      ),
                                    ),
                                  ),
                                  if (widget.onSignOut != null)
                                    IconButton(
                                      icon: const Icon(
                                        Icons.logout_rounded,
                                        color: Colors.white,
                                      ),
                                      tooltip: 'Switch account',
                                      constraints: const BoxConstraints(
                                        minWidth: 48,
                                        minHeight: 48,
                                      ),
                                      onPressed: _isSaving
                                          ? null
                                          : () => widget.onSignOut!(),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 14),

                              StaggeredSlideFade(
                                index: 0,
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    Semantics(
                                      button: widget.voiceService != null,
                                      excludeSemantics:
                                          widget.voiceService != null,
                                      label: widget.voiceService != null
                                          ? '3D Bunny mascot. Tap to hear handle guidance.'
                                          : null,
                                      child: BunnyMascotStage(
                                        pose: BunnyMascotPose.handleBadge,
                                        size: 98,
                                        borderRadius: BorderRadius.circular(24),
                                        onTap: widget.voiceService == null
                                            ? null
                                            : () => widget.voiceService!
                                                .speak(_welcomeNarration),
                                      ),
                                    ),
                                    const SizedBox(width: 16),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Semantics(
                                            header: true,
                                            child: Text(
                                              'Welcome, $_firstName',
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 23,
                                                fontWeight: FontWeight.w800,
                                                letterSpacing: -0.5,
                                                height: 1.15,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            widget.user.email,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: Color(0xFFA1A8B8),
                                              fontSize: 13,
                                            ),
                                          ),
                                          const SizedBox(height: 8),
                                          const Text(
                                            'Your @username makes group splits and settling up instant.',
                                            style: TextStyle(
                                              color: Color(0xFFD5DAE6),
                                              fontSize: 13.5,
                                              height: 1.35,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),

                              if (widget.voiceService != null) ...[
                                const SizedBox(height: 16),
                                StaggeredSlideFade(
                                  index: 1,
                                  child: BunnyVoiceBanner(
                                    voiceService: widget.voiceService,
                                    pose: BunnyMascotPose.handleBadge,
                                    darkSurface: true,
                                    message: _welcomeNarration,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),

                    // Crisp Pure White Bottom Sheet
                    Container(
                      width: double.infinity,
                      decoration: BoxDecoration(
                        color: tokens.surface,
                        borderRadius: const BorderRadius.vertical(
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
                              padding:
                                  const EdgeInsets.fromLTRB(24, 24, 24, 20),
                              child: Form(
                                key: _formKey,
                                autovalidateMode:
                                    AutovalidateMode.onUserInteraction,
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Wrap(
                                      alignment: WrapAlignment.spaceBetween,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      spacing: 8,
                                      runSpacing: 8,
                                      children: [
                                        Semantics(
                                          header: true,
                                          child: Text(
                                            'Claim your @handle',
                                            style: TextStyle(
                                              color: tokens.textPrimary,
                                              fontSize: 20,
                                              fontWeight: FontWeight.w800,
                                              letterSpacing: -0.4,
                                            ),
                                          ),
                                        ),
                                        _buildLiveStatusChip(
                                          tokens: tokens,
                                          isDark: isDark,
                                          previewHandle: previewHandle,
                                          isPatternValid: isPatternValid,
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 14),

                                    TextFormField(
                                      controller: _usernameController,
                                      enabled: !_isSaving,
                                      autocorrect: false,
                                      enableSuggestions: false,
                                      textInputAction: TextInputAction.done,
                                      onFieldSubmitted: (_) => _handleSave(),
                                      inputFormatters: [
                                        FilteringTextInputFormatter.allow(
                                          RegExp(r'[a-zA-Z0-9_]'),
                                        ),
                                        LengthLimitingTextInputFormatter(20),
                                      ],
                                      decoration: InputDecoration(
                                        labelText: 'Username',
                                        prefixText: '@',
                                        hintText: 'ayush_01',
                                        helperText:
                                            '3–20 characters: lowercase letters, numbers, or _ (permanent)',
                                        helperMaxLines: 2,
                                        suffixIcon:
                                            widget.onCheckAvailability != null
                                                ? IconButton(
                                                    tooltip:
                                                        'Check availability',
                                                    constraints:
                                                        const BoxConstraints(
                                                      minWidth: 48,
                                                      minHeight: 48,
                                                    ),
                                                    onPressed: canCheck
                                                        ? _checkAvailability
                                                        : null,
                                                    icon: _isChecking
                                                        ? const ExcludeSemantics(
                                                            child: SizedBox(
                                                              width: 18,
                                                              height: 18,
                                                              child:
                                                                  CircularProgressIndicator(
                                                                strokeWidth: 2,
                                                              ),
                                                            ),
                                                          )
                                                        : const Icon(
                                                            Icons.search,
                                                          ),
                                                  )
                                                : null,
                                      ),
                                      onChanged: (_) {
                                        setState(() {
                                          _errorMessage = null;
                                          _isAvailable = null;
                                        });
                                      },
                                      validator: (value) {
                                        final cleaned =
                                            _normalizeUsername(value ?? '');
                                        if (cleaned.isEmpty) {
                                          return 'Please enter a username';
                                        }
                                        if (cleaned.length < 3) {
                                          return 'Username must be at least 3 characters';
                                        }
                                        if (!_usernamePattern
                                            .hasMatch(cleaned)) {
                                          return 'Use only letters, numbers, and underscores';
                                        }
                                        return null;
                                      },
                                    ),

                                    SafeAnimatedSize(
                                      curve: MotionSprings.easeOutExpo,
                                      alignment: Alignment.topCenter,
                                      child: previewHandle.isNotEmpty
                                          ? Padding(
                                              padding: const EdgeInsets.only(
                                                top: 10,
                                              ),
                                              child: Text(
                                                'Friends will see you as: @$previewHandle',
                                                style: TextStyle(
                                                  color: isDark
                                                      ? tokens.cobaltLight
                                                      : tokens.cobalt,
                                                  fontSize: 13.5,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            )
                                          : const SizedBox.shrink(),
                                    ),

                                    if (_suggestedHandles.isNotEmpty) ...[
                                      const SizedBox(height: 14),
                                      Text(
                                        'Suggestions',
                                        style: TextStyle(
                                          color: tokens.textSecondary,
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      const SizedBox(height: 8),
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 8,
                                        children: _suggestedHandles
                                            .map((suggestion) {
                                          final selected =
                                              previewHandle == suggestion;
                                          return OutlinedButton(
                                            onPressed: _isSaving
                                                ? null
                                                : () => _applySuggestion(
                                                      suggestion,
                                                    ),
                                            style: OutlinedButton.styleFrom(
                                              backgroundColor: selected
                                                  ? tokens.cobaltTint
                                                  : tokens.surfaceSubtle,
                                              foregroundColor: selected
                                                  ? (isDark
                                                      ? Colors.white
                                                      : tokens.cobalt)
                                                  : tokens.textPrimary,
                                              side: BorderSide(
                                                color: selected
                                                    ? tokens.cobalt
                                                    : tokens.hairline,
                                              ),
                                              minimumSize: const Size(48, 48),
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 14,
                                                vertical: 10,
                                              ),
                                            ),
                                            child: Text(
                                              '@$suggestion',
                                              style: const TextStyle(
                                                fontSize: 13.5,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          );
                                        }).toList(),
                                      ),
                                    ],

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
                                        child: _isAvailable == null
                                            ? const SizedBox.shrink()
                                            : Padding(
                                                key: ValueKey(
                                                  'avail_${_isAvailable}_$previewHandle',
                                                ),
                                                padding: const EdgeInsets.only(
                                                  top: 12,
                                                ),
                                                child: AccessibleStatusBanner(
                                                  message: _isAvailable!
                                                      ? '@$previewHandle is available!'
                                                      : '@$previewHandle is already taken.',
                                                  isSuccess: _isAvailable!,
                                                ),
                                              ),
                                      ),
                                    ),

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
                                                  top: 12,
                                                ),
                                                child: AccessibleErrorBanner(
                                                  message: _errorMessage!,
                                                ),
                                              ),
                                      ),
                                    ),

                                    const SizedBox(height: 20),

                                    SpringTapScale(
                                      springWhenNoCallback: true,
                                      enabled: !_isSaving,
                                      child: FilledButton(
                                        onPressed:
                                            _isSaving ? null : _handleSave,
                                        style: FilledButton.styleFrom(
                                          backgroundColor: isDark
                                              ? const Color(0xFF090A0D)
                                              : tokens.obsidian,
                                          foregroundColor: Colors.white,
                                          minimumSize:
                                              const Size.fromHeight(56),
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
                                            if (_isSaving)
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
                                                Icons.lock_outline_rounded,
                                                size: 19,
                                                color: Colors.white,
                                              ),
                                            const SizedBox(width: 10),
                                            Flexible(
                                              child: Text(
                                                _isSaving
                                                    ? 'Locking handle...'
                                                    : 'Lock Handle & Continue',
                                                textAlign: TextAlign.center,
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontSize: 15.5,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),

                                    if (widget.onSignOut != null) ...[
                                      const SizedBox(height: 8),
                                      Center(
                                        child: TextButton(
                                          onPressed: _isSaving
                                              ? null
                                              : () => widget.onSignOut!(),
                                          style: TextButton.styleFrom(
                                            foregroundColor:
                                                tokens.textSecondary,
                                            minimumSize: const Size(48, 48),
                                          ),
                                          child: const Text(
                                            'Sign out & switch account',
                                            style: TextStyle(
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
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
          },
        ),
      ),
    );
  }

  Widget _buildLiveStatusChip({
    required MonetraColors tokens,
    required bool isDark,
    required String previewHandle,
    required bool isPatternValid,
  }) {
    final String label;
    final Color bg;
    final Color fg;

    if (_isChecking) {
      label = 'Checking';
      bg = tokens.cobaltTint;
      fg = isDark ? Colors.white : tokens.cobalt;
    } else if (_isAvailable == true) {
      label = 'Available';
      bg = tokens.positiveBg;
      fg = tokens.positive;
    } else if (_isAvailable == false) {
      label = 'Taken';
      bg = tokens.negativeBg;
      fg = tokens.negative;
    } else if (previewHandle.isNotEmpty && !isPatternValid) {
      label = '3–20 chars';
      bg = tokens.surfaceSubtle;
      fg = tokens.textSecondary;
    } else if (isPatternValid) {
      label = 'Valid format';
      bg = tokens.cobaltTint;
      fg = isDark ? Colors.white : tokens.cobalt;
    } else {
      label = 'Unique ID';
      bg = tokens.surfaceSubtle;
      fg = tokens.textSecondary;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: tokens.hairline.withValues(alpha: 0.7),
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: fg,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
