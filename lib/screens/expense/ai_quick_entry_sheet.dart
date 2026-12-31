import '../../services/launch_config.dart';
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import '../../models/expense_draft.dart';
import '../../services/ai_expense_service.dart';
import '../../services/rate_limit_service.dart';
import '../../services/voice_assistant_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/money_utils.dart';
import '../../widgets/accessible_banners.dart';
import '../../widgets/monetra_kit.dart';
import '../../widgets/motion_primitives.dart';

/// Result returned by [AiQuickEntrySheet]: either a single [ExpenseDraft],
/// multiple batch drafts, or a request to open the Itemized Bill Splitter / Pro Plan.
class AiQuickEntryOutcome {
  final ExpenseDraft? draft;
  final List<ExpenseDraft> batchDrafts;
  final bool openItemizedBill;
  final bool openProPlan;
  final bool openManualWithSentence;
  final String? rawSentence;

  const AiQuickEntryOutcome({
    this.draft,
    this.batchDrafts = const [],
    this.openItemizedBill = false,
    this.openProPlan = false,
    this.openManualWithSentence = false,
    this.rawSentence,
  });
}

/// Monetra bottom sheet for AI & Voice-assisted quick entry with multi-expense
/// batch support, Camera/Gallery receipt scanning, Itemized Bill Split trigger,
/// and live quota visibility.
class AiQuickEntrySheet extends StatefulWidget {
  final Future<ExpenseDraft?> Function(String sentence)? onParseSentence;
  final Future<List<ExpenseDraft>> Function(String text)?
      onParseMultipleSentences;
  final Future<ExpenseDraft?> Function()? onParseBillImage;
  final Future<ExpenseDraft?> Function(ImageSource source)?
      onParseBillImageWithSource;
  final Future<RateLimitStatus> Function(RateLimitedAction action)?
      onPeekQuota;
  final bool isProUser;
  final VoiceAssistantService? voiceService;

  const AiQuickEntrySheet({
    super.key,
    this.onParseSentence,
    this.onParseMultipleSentences,
    this.onParseBillImage,
    this.onParseBillImageWithSource,
    this.onPeekQuota,
    this.isProUser = false,
    this.voiceService,
  });

  static Future<AiQuickEntryOutcome?> show(
    BuildContext context, {
    Future<ExpenseDraft?> Function(String sentence)? onParseSentence,
    Future<List<ExpenseDraft>> Function(String text)? onParseMultipleSentences,
    Future<ExpenseDraft?> Function()? onParseBillImage,
    Future<ExpenseDraft?> Function(ImageSource source)?
        onParseBillImageWithSource,
    Future<RateLimitStatus> Function(RateLimitedAction action)? onPeekQuota,
    bool isProUser = false,
    VoiceAssistantService? voiceService,
  }) {
    return showModalBottomSheet<AiQuickEntryOutcome>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => AiQuickEntrySheet(
        onParseSentence: onParseSentence,
        onParseMultipleSentences: onParseMultipleSentences,
        onParseBillImage: onParseBillImage,
        onParseBillImageWithSource: onParseBillImageWithSource,
        onPeekQuota: onPeekQuota,
        isProUser: isProUser,
        voiceService: voiceService,
      ),
    );
  }

  @override
  State<AiQuickEntrySheet> createState() => _AiQuickEntrySheetState();
}

class _AiQuickEntrySheetState extends State<AiQuickEntrySheet> {
  final _sentenceController = TextEditingController();
  final ValueNotifier<bool> _idleBool = ValueNotifier<bool>(false);
  final ValueNotifier<double> _idleLevel = ValueNotifier<double>(0.45);

  VoiceAssistantService? _ownedVoiceService;
  VoiceAssistantService? _listenedVoiceService;

  String? _loadingMessage;
  String? _errorMessage;
  RateLimitStatus? _quotaStatus;
  Duration? _rateLimitRetryAfter;
  bool _rateLimitUpgradeEligible = false;
  List<ExpenseDraft>? _batchResults;

  bool get _isLoading => _loadingMessage != null;
  VoiceAssistantService? get _voiceService =>
      widget.voiceService ?? _ownedVoiceService;

  static List<String> get _examples {
    final sym = MoneyUtils.currencySymbol.trim();
    return [
      'Dinner ${sym}640 with Riya',
      'Cab ${sym}240 split with Rahul',
      'Coffee 40 and Auto 90',
    ];
  }

  @override
  void initState() {
    super.initState();
    _syncVoiceListener();
    unawaited(_refreshQuota());
  }

  @override
  void didUpdateWidget(covariant AiQuickEntrySheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.voiceService != widget.voiceService) {
      _syncVoiceListener();
    }
  }

  @override
  void dispose() {
    _detachVoiceListener();
    if (widget.voiceService != null && widget.voiceService!.isListening.value) {
      unawaited(widget.voiceService!.stopListening());
    }
    if (_ownedVoiceService != null) {
      unawaited(_ownedVoiceService!.dispose());
    }
    _idleBool.dispose();
    _idleLevel.dispose();
    _sentenceController.dispose();
    super.dispose();
  }

  VoiceAssistantService _ensureVoiceService() {
    var service = _voiceService;
    if (service == null) {
      service = VoiceAssistantService();
      _ownedVoiceService = service;
      _syncVoiceListener();
      if (mounted) setState(() {});
    }
    return service;
  }

  void _syncVoiceListener() {
    final target = _voiceService;
    if (_listenedVoiceService == target) return;
    _detachVoiceListener();
    if (target != null) {
      target.errorMessage.addListener(_handleVoiceError);
      _listenedVoiceService = target;
    }
  }

  void _detachVoiceListener() {
    _listenedVoiceService?.errorMessage.removeListener(_handleVoiceError);
    _listenedVoiceService = null;
  }

  void _handleVoiceError() {
    final msg = _listenedVoiceService?.errorMessage.value;
    if (!mounted || msg == null || msg.isEmpty) return;
    setState(() {
      _errorMessage = msg;
      _rateLimitRetryAfter = null;
      _rateLimitUpgradeEligible = false;
    });
  }

  Future<void> _refreshQuota() async {
    if (widget.onPeekQuota == null) return;
    try {
      final status = await widget.onPeekQuota!(RateLimitedAction.aiTextParse);
      if (mounted) {
        setState(() => _quotaStatus = status);
      }
    } catch (_) {}
  }

  Future<void> _toggleMicDictation() async {
    if (_isLoading) return;
    unawaited(HapticFeedback.selectionClick());
    final voice = _ensureVoiceService();

    if (voice.isListening.value) {
      await voice.stopListening();
      return;
    }

    setState(() {
      _errorMessage = null;
      _rateLimitRetryAfter = null;
      _rateLimitUpgradeEligible = false;
      _batchResults = null;
    });

    final started = await voice.startListening(
      onTranscript: (words) {
        if (!mounted) return;
        setState(() {
          _sentenceController.value = TextEditingValue(
            text: words,
            selection: TextSelection.collapsed(offset: words.length),
          );
        });
      },
    );

    if (!started && mounted) {
      setState(() {
        _errorMessage = voice.errorMessage.value ??
            'Voice recognition is unavailable on this device right now.';
      });
    }
  }

  Future<void> _speakBanner(String text) async {
    final voice = _ensureVoiceService();
    await voice.speak(text);
  }

  Future<void> _handleSentenceSubmit() async {
    if (_voiceService?.isListening.value == true) {
      await _voiceService!.stopListening();
    }
    if (!mounted) return;

    final text = _sentenceController.text.trim();
    if (text.isEmpty) {
      setState(() {
        _errorMessage =
            'Speak or type an expense first, e.g. "Paid 640 for dinner with Riya".';
        _rateLimitRetryAfter = null;
      });
      return;
    }

    FocusScope.of(context).unfocus();

    if (widget.onParseMultipleSentences == null &&
        widget.onParseSentence == null) {
      setState(() {
        _errorMessage = 'AI sentence parsing is not configured.';
      });
      return;
    }

    unawaited(HapticFeedback.lightImpact());
    setState(() {
      _loadingMessage = 'Parsing expense details...';
      _errorMessage = null;
      _rateLimitRetryAfter = null;
      _rateLimitUpgradeEligible = false;
      _batchResults = null;
    });

    try {
      if (widget.onParseMultipleSentences != null) {
        final drafts = await widget.onParseMultipleSentences!(text);
        if (!mounted) return;
        if (drafts.isEmpty) {
          setState(() {
            _errorMessage =
                'Could not extract expense details. Try adding a clearer amount or title.';
          });
          return;
        }
        if (drafts.length == 1) {
          Navigator.pop(
            context,
            AiQuickEntryOutcome(draft: drafts.first),
          );
          return;
        }
        setState(() => _batchResults = drafts);
      } else {
        final draft = await widget.onParseSentence!(text);
        if (!mounted) return;
        if (draft == null) {
          setState(() {
            _errorMessage =
                'Could not extract expense details. Try adding a clearer amount or title.';
          });
          return;
        }
        Navigator.pop(context, AiQuickEntryOutcome(draft: draft));
      }
    } on RateLimitException catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.message;
        _rateLimitRetryAfter = e.status.retryAfter;
        _rateLimitUpgradeEligible = e.status.isUpgradeEligible;
      });
    } on AiRateLimitedException catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.message;
        _rateLimitRetryAfter = e.retryAfter;
        _rateLimitUpgradeEligible = !widget.isProUser;
      });
    } catch (error) {
      if (!mounted) return;
      final message =
          error.toString().replaceFirst(RegExp(r'^Exception:\s*'), '').trim();
      setState(() {
        _errorMessage = message.isNotEmpty
            ? message
            : 'Something went wrong while reading that. Please try again.';
      });
    } finally {
      if (mounted) {
        setState(() => _loadingMessage = null);
        await _refreshQuota();
      }
    }
  }

  Future<void> _handleBillScan(ImageSource source) async {
    if (widget.onParseBillImageWithSource == null &&
        widget.onParseBillImage == null) {
      setState(() {
        _errorMessage = 'Bill scanning is not configured.';
      });
      return;
    }

    unawaited(HapticFeedback.lightImpact());
    setState(() {
      _loadingMessage = 'Scanning bill photo...';
      _errorMessage = null;
      _rateLimitRetryAfter = null;
      _rateLimitUpgradeEligible = false;
    });

    try {
      final draft = widget.onParseBillImageWithSource != null
          ? await widget.onParseBillImageWithSource!(source)
          : await widget.onParseBillImage!();
      if (!mounted) return;
      if (draft == null) return;
      Navigator.pop(context, AiQuickEntryOutcome(draft: draft));
    } on RateLimitException catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.message;
        _rateLimitRetryAfter = e.status.retryAfter;
        _rateLimitUpgradeEligible = e.status.isUpgradeEligible;
      });
    } on AiRateLimitedException catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.message;
        _rateLimitRetryAfter = e.retryAfter;
        _rateLimitUpgradeEligible = !widget.isProUser;
      });
    } catch (error) {
      if (!mounted) return;
      final message =
          error.toString().replaceFirst(RegExp(r'^Exception:\s*'), '').trim();
      setState(() {
        _errorMessage = message.isNotEmpty
            ? message
            : 'Could not scan that bill photo. Please try again.';
      });
    } finally {
      if (mounted) {
        setState(() => _loadingMessage = null);
        await _refreshQuota();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTheme.tokensOf(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final keyboardHeight = MediaQuery.of(context).viewInsets.bottom;
    final isLargeText = MediaQuery.textScalerOf(context).scale(14) > 22;
    final voice = _voiceService;
    final ValueListenable<bool> listeningListenable =
        voice?.isListening ?? _idleBool;
    final ValueListenable<double> levelListenable =
        voice?.soundLevel ?? _idleLevel;

    final quotaPill = _quotaStatus == null
        ? null
        : Semantics(
            button: paidPlansEnabled && !widget.isProUser,
            label:
                '${_quotaStatus!.remainingToday} of ${_quotaStatus!.dailyLimit} AI parses remaining today',
            child: InkWell(
              borderRadius: BorderRadius.circular(999),
              onTap: !paidPlansEnabled || widget.isProUser
                  ? null
                  : () => Navigator.pop(
                        context,
                        const AiQuickEntryOutcome(openProPlan: true),
                      ),
              child: Container(
                constraints: const BoxConstraints(minHeight: 48),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: widget.isProUser
                      ? tokens.positiveBg
                      : tokens.cobaltTint,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: (widget.isProUser
                            ? tokens.positive
                            : tokens.cobalt)
                        .withValues(alpha: 0.3),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ExcludeSemantics(
                      child: Icon(
                        widget.isProUser
                            ? Icons.workspace_premium_rounded
                            : Icons.bolt_rounded,
                        size: 15,
                        color: widget.isProUser
                            ? tokens.positive
                            : tokens.cobalt,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        '${_quotaStatus!.remainingToday}/${_quotaStatus!.dailyLimit} left',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTheme.tabular(
                          TextStyle(
                            color: widget.isProUser
                                ? tokens.positive
                                : tokens.cobalt,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + keyboardHeight),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header + Live AI Quota Pill
            if (isLargeText) ...[
              Row(
                children: [
                  const MonetraLogoMark(size: 30),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        'Quick AI Entry',
                        style: TextStyle(
                          color: tokens.textPrimary,
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.4,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              if (quotaPill != null) ...[
                const SizedBox(height: 8),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: quotaPill,
                ),
              ],
            ] else
              Row(
                children: [
                  const MonetraLogoMark(size: 30),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        'Quick AI Entry',
                        style: TextStyle(
                          color: tokens.textPrimary,
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.4,
                        ),
                      ),
                    ),
                  ),
                  if (quotaPill != null) ...[
                    const SizedBox(width: 8),
                    quotaPill,
                  ],
                ],
              ),
            const SizedBox(height: 14),

            // Bunny Voice Guide Banner
            ValueListenableBuilder<bool>(
              valueListenable: listeningListenable,
              builder: (context, isListening, _) {
                final bannerText = isListening
                    ? 'Listening... try saying "Paid 640 for dinner with Riya".'
                    : (_loadingMessage ??
                        'Speak or type an expense — e.g. "Paid 640 for dinner with Riya".');
                return BunnyVoiceBanner(
                  voiceService: voice,
                  pose: BunnyMascotPose.voiceGuide,
                  message: bannerText,
                  actionLabel: voice == null ? 'Speak' : null,
                  onAction: voice == null
                      ? () => unawaited(_speakBanner(bannerText))
                      : null,
                );
              },
            ),
            const SizedBox(height: 14),

            // Voice Mic Dictation Bar + Equalizer
            ValueListenableBuilder<bool>(
              valueListenable: listeningListenable,
              builder: (context, isListening, _) {
                return ValueListenableBuilder<double>(
                  valueListenable: levelListenable,
                  builder: (context, soundLevel, _) {
                    return SpringTapScale(
                      pressedScale: 0.97,
                      enabled: !_isLoading,
                      onTap: _isLoading
                          ? null
                          : () => unawaited(_toggleMicDictation()),
                      child: AnimatedContainer(
                        duration: disableAnimations
                            ? Duration.zero
                            : const Duration(milliseconds: 200),
                        curve: MotionSprings.easeOutExpo,
                        constraints: const BoxConstraints(minHeight: 50),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 11,
                        ),
                        decoration: BoxDecoration(
                          color: isListening
                              ? tokens.cobalt
                              : tokens.cobaltTint,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: isListening
                                ? tokens.cobaltLight
                                : tokens.cobalt.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            if (isListening) ...[
                              VoiceEqualizerBars(
                                active: true,
                                level: soundLevel.clamp(0.2, 1.0),
                                color: Colors.white,
                                height: 18,
                                barCount: 5,
                              ),
                              const SizedBox(width: 10),
                            ] else ...[
                              Icon(
                                Icons.mic_rounded,
                                size: 20,
                                color: tokens.cobalt,
                              ),
                              const SizedBox(width: 8),
                            ],
                            Flexible(
                              child: Text(
                                isListening
                                    ? 'Stop Speaking'
                                    : 'Start Speaking',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: isListening
                                      ? Colors.white
                                      : tokens.cobalt,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 14,
                                  letterSpacing: -0.15,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
            const SizedBox(height: 12),

            // Sentence Input Field
            TextField(
              controller: _sentenceController,
              enabled: !_isLoading,
              minLines: 2,
              maxLines: 4,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _handleSentenceSubmit(),
              textCapitalization: TextCapitalization.sentences,
              style: TextStyle(
                color: tokens.textPrimary,
                fontSize: 15,
                fontWeight: FontWeight.w500,
              ),
              decoration: InputDecoration(
                labelText: 'What did you pay for?',
                hintText:
                    'e.g., Paid 640 for dinner with Riya, or Coffee 40 and Auto 80',
                filled: true,
                fillColor: tokens.canvas,
                alignLabelWithHint: true,
              ),
              onChanged: (_) {
                if (_errorMessage != null || _batchResults != null) {
                  setState(() {
                    _errorMessage = null;
                    _rateLimitRetryAfter = null;
                    _batchResults = null;
                  });
                }
              },
            ),
            const SizedBox(height: 10),

            // Quick Sample Prompts
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: _examples.map((sample) {
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: _isLoading
                          ? null
                          : () {
                              unawaited(HapticFeedback.selectionClick());
                              _sentenceController.text = sample;
                              setState(() {
                                _errorMessage = null;
                                _batchResults = null;
                              });
                            },
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 48),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: tokens.canvas,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: tokens.hairline),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          sample,
                          style: TextStyle(
                            color: tokens.textPrimary,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 14),

            // Error / Rate-limit Cooldown Banner
            SafeAnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: MotionSprings.easeOutExpo,
              alignment: Alignment.topCenter,
              child: AnimatedSwitcher(
                duration: disableAnimations
                    ? Duration.zero
                    : const Duration(milliseconds: 220),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                child: _errorMessage == null
                    ? const SizedBox.shrink()
                    : Padding(
                        key: ValueKey(
                          'err_${_errorMessage}_$_rateLimitUpgradeEligible',
                        ),
                        padding: const EdgeInsets.only(bottom: 12),
                        child: (_rateLimitRetryAfter != null ||
                                _rateLimitUpgradeEligible)
                            ? RateLimitCooldownBanner(
                                message: _errorMessage!,
                                retryAfter: _rateLimitRetryAfter,
                                showUpgradeCta: paidPlansEnabled && _rateLimitUpgradeEligible,
                                onUpgradeTap: () => Navigator.pop(
                                  context,
                                  const AiQuickEntryOutcome(openProPlan: true),
                                ),
                                onManualFallback: () => Navigator.pop(
                                  context,
                                  AiQuickEntryOutcome(
                                    openManualWithSentence: true,
                                    rawSentence:
                                        _sentenceController.text.trim(),
                                  ),
                                ),
                              )
                            : AccessibleErrorBanner(message: _errorMessage!),
                      ),
              ),
            ),

            // Live Loading Indicator
            SafeAnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: MotionSprings.easeOutExpo,
              alignment: Alignment.topCenter,
              child: _isLoading
                  ? Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Semantics(
                        container: true,
                        liveRegion: true,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            PulseGlowDot(size: 7.5, color: tokens.cobalt),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                _loadingMessage!,
                                style: TextStyle(
                                  color: tokens.textPrimary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),

            // Batch Results (Hairline List, Zero Nested Cards)
            if (_batchResults != null && _batchResults!.isNotEmpty) ...[
              Text(
                'Found ${_batchResults!.length} expenses — tap one to review',
                style: TextStyle(
                  color: tokens.cobalt,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Material(
                color: tokens.canvas,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                  side: BorderSide(color: tokens.hairline),
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: List.generate(_batchResults!.length, (index) {
                    final draft = _batchResults![index];
                    final isLast = index == _batchResults!.length - 1;
                    final amountStr = draft.totalPaise != null
                        ? MoneyUtils.formatInr(draft.totalPaise!)
                        : 'Amount needed';
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        StaggeredSlideFade(
                          index: index,
                          child: ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 4,
                            ),
                            leading: Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                color: tokens.cobaltTint,
                                shape: BoxShape.circle,
                              ),
                              alignment: Alignment.center,
                              child: Icon(
                                Icons.auto_awesome_outlined,
                                size: 18,
                                color: tokens.cobalt,
                              ),
                            ),
                            title: Text(
                              draft.title ?? 'Untitled Expense',
                              style: TextStyle(
                                color: tokens.textPrimary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            subtitle: Text(
                              '${draft.category?.name ?? 'other'} • $amountStr'
                              '${draft.isSplit == true ? ' • Split' : ''}',
                              style: AppTheme.tabular(
                                TextStyle(
                                  color: tokens.textSecondary,
                                  fontSize: 12.5,
                                ),
                              ),
                            ),
                            trailing: Icon(
                              Icons.chevron_right_rounded,
                              color: tokens.textSecondary,
                            ),
                            onTap: () => Navigator.pop(
                              context,
                              AiQuickEntryOutcome(draft: draft),
                            ),
                          ),
                        ),
                        if (!isLast)
                          Divider(
                            height: 1,
                            thickness: 1,
                            color: tokens.hairline,
                          ),
                      ],
                    );
                  }),
                ),
              ),
              const SizedBox(height: 10),
              OutlinedButton(
                onPressed: _isLoading
                    ? null
                    : () => Navigator.pop(
                          context,
                          AiQuickEntryOutcome(batchDrafts: _batchResults!),
                        ),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  shape: const StadiumBorder(),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.playlist_add_check_rounded, size: 19),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'Add All (${_batchResults!.length})',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
            ],

            // Primary Obsidian CTA
            SpringTapScale(
              springWhenNoCallback: true,
              enabled: !_isLoading,
              child: FilledButton.icon(
                onPressed: _isLoading ? null : _handleSentenceSubmit,
                icon: const Icon(Icons.auto_awesome_rounded),
                label: const Text('Parse Expense'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Monetra Obsidian Receipt & Itemized Split Shelf
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: tokens.obsidian,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _ObsidianPillAction(
                    icon: Icons.photo_camera_outlined,
                    label: 'Camera',
                    accent: false,
                    enabled: !_isLoading,
                    onTap: () => unawaited(_handleBillScan(ImageSource.camera)),
                  ),
                  _ObsidianPillAction(
                    icon: Icons.photo_library_outlined,
                    label: 'Gallery',
                    accent: false,
                    enabled: !_isLoading,
                    onTap: () =>
                        unawaited(_handleBillScan(ImageSource.gallery)),
                  ),
                  _ObsidianPillAction(
                    icon: Icons.receipt_long_outlined,
                    label: 'Itemized Bill Split',
                    accent: true,
                    enabled: !_isLoading,
                    onTap: () => Navigator.pop(
                      context,
                      const AiQuickEntryOutcome(openItemizedBill: true),
                    ),
                  ),
                ],
              ),
            ),

            // Pro Plan Boost Row for Free Users
            if (paidPlansEnabled && !widget.isProUser) ...[
              const SizedBox(height: 14),
              MonetraProSpotlightRow(
                title: 'Need 100 AI scans/day?',
                subtitle: 'Upgrade to Pro for higher limits & itemized splits',
                badgeText: 'PRO',
                onTap: () => Navigator.pop(
                  context,
                  const AiQuickEntryOutcome(openProPlan: true),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ObsidianPillAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool accent;
  final bool enabled;
  final VoidCallback onTap;

  const _ObsidianPillAction({
    required this.icon,
    required this.label,
    required this.accent,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = AppTheme.tokensOf(context);
    return SpringTapScale(
      pressedScale: 0.95,
      enabled: enabled,
      onTap: enabled ? onTap : null,
      child: Opacity(
        opacity: enabled ? 1.0 : 0.55,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: accent ? tokens.cobalt : tokens.obsidianPill,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: accent
                  ? tokens.cobaltLight.withValues(alpha: 0.45)
                  : const Color(0xFF2D3343),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ExcludeSemantics(
                child: Icon(icon, size: 17, color: Colors.white),
              ),
              const SizedBox(width: 7),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.1,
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
