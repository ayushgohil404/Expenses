import '../../services/launch_config.dart';

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/app_user.dart';
import '../../models/expense.dart';
import '../../models/expense_draft.dart';
import '../../services/ai_expense_service.dart';
import '../../services/rate_limit_service.dart';
import '../../services/voice_assistant_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/accessible_banners.dart';
import '../../widgets/monetra_kit.dart';
import '../../widgets/motion_primitives.dart';

/// Interactive Monetra AI Financial Coach & Natural-Language Ledger Q&A screen
/// with Bunny Voice Guide narration and microphone question dictation.
class AiCoachScreen extends StatefulWidget {
  final AppUser currentUser;
  final List<Expense> expenses;
  final List<AppUser> friends;
  final AiExpenseService aiService;
  final RateLimitService rateLimitService;
  final VoidCallback onOpenProPlan;
  final VoiceAssistantService? voiceService;

  const AiCoachScreen({
    super.key,
    required this.currentUser,
    required this.expenses,
    required this.friends,
    required this.aiService,
    required this.rateLimitService,
    required this.onOpenProPlan,
    this.voiceService,
  });

  @override
  State<AiCoachScreen> createState() => _AiCoachScreenState();
}

class _AiCoachScreenState extends State<AiCoachScreen> {
  bool _reporting = false;

  Widget _reportButton(String text, {required bool summary}) {
    return TextButton.icon(
      icon: const Icon(Icons.outlined_flag, size: 18),
      label: const Text('Report response'),
      onPressed: _reporting ? null : () => _report(text, summary),
    );
  }

  Future<void> _report(String text, bool summary) async {
    var edited = text;
    final report = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Report AI response?'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Monetra will receive this text with your account ID for review. Remove any private details before sending.',
            ),
            const SizedBox(height: 12),
            TextFormField(
              initialValue: text,
              maxLines: 5,
              maxLength: 8000,
              decoration: const InputDecoration(
                labelText: 'Response to report',
              ),
              onChanged: (value) => edited = value,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, edited.trim()),
            child: const Text('Send report'),
          ),
        ],
      ),
    );
    if (!mounted || report == null) return;
    final messenger = ScaffoldMessenger.of(context);
    if (report.isEmpty || report.length > 8000) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Include 1–8,000 characters in your report.'),
        ),
      );
      return;
    }
    setState(() => _reporting = true);
    messenger.showSnackBar(const SnackBar(content: Text('Sending report…')));
    var message = 'Report sent. Thank you for helping us review this response.';
    try {
      await widget.aiService.reportResponse(report, summary: summary);
    } catch (_) {
      message = 'Could not send the report. Please try again later.';
    } finally {
      if (mounted) {
        setState(() => _reporting = false);
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(message)));
      }
    }
  }

  final _latestAnswer = GlobalKey();
  final _questionController = TextEditingController();
  final List<({String question, String answer})> _qaHistory = [];
  final ValueNotifier<bool> _idleBool = ValueNotifier<bool>(false);
  final ValueNotifier<double> _idleLevel = ValueNotifier<double>(0.45);

  VoiceAssistantService? _ownedVoiceService;
  VoiceAssistantService? _listenedVoiceService;

  AiSpendingInsights? _insights;
  bool _loadingInsights = false;
  bool _loadingAnswer = false;
  bool _autoSpeakReplies = true;
  String? _activeSpokenId;
  String? _error;
  Duration? _retryAfter;
  bool _showUpgrade = false;
  RateLimitStatus? _quota;

  static const List<String> _quickQuestions = [
    'How much did I spend on food?',
    'Who owes me money right now?',
    'Where can I save the most?',
  ];

  VoiceAssistantService? get _voiceService =>
      widget.voiceService ?? _ownedVoiceService;

  @override
  void initState() {
    super.initState();
    _syncVoiceListener();
    unawaited(_refreshQuota());
  }

  @override
  void didUpdateWidget(covariant AiCoachScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.voiceService != widget.voiceService) {
      _syncVoiceListener();
    }
  }

  @override
  void dispose() {
    _detachVoiceListener();
    unawaited(widget.voiceService?.stopSpeaking());
    if (widget.voiceService != null && widget.voiceService!.isListening.value) {
      unawaited(widget.voiceService!.stopListening());
    }
    if (_ownedVoiceService != null) {
      unawaited(_ownedVoiceService!.dispose());
    }
    _idleBool.dispose();
    _idleLevel.dispose();
    _questionController.dispose();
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
      target.isSpeaking.addListener(_handleSpeakingChanged);
      _listenedVoiceService = target;
    }
  }

  void _detachVoiceListener() {
    _listenedVoiceService?.errorMessage.removeListener(_handleVoiceError);
    _listenedVoiceService?.isSpeaking.removeListener(_handleSpeakingChanged);
    _listenedVoiceService = null;
  }

  void _handleVoiceError() {
    final msg = _listenedVoiceService?.errorMessage.value;
    if (!mounted || msg == null || msg.isEmpty) return;
    setState(() {
      _error = msg;
      _retryAfter = null;
      _showUpgrade = false;
    });
  }

  void _handleSpeakingChanged() {
    if (!mounted) return;
    if (_listenedVoiceService?.isSpeaking.value == false &&
        _activeSpokenId != null) {
      setState(() => _activeSpokenId = null);
    }
  }

  Future<void> _refreshQuota() async {
    try {
      final status = await widget.rateLimitService.peekStatus(
        uid: widget.currentUser.uid,
        action: RateLimitedAction.aiInsights,
        isPro: widget.currentUser.isProActive,
      );
      if (mounted) setState(() => _quota = status);
    } catch (_) {}
  }

  Future<void> _speakMessage(String text, {String? spokenId}) async {
    unawaited(HapticFeedback.selectionClick());
    final voice = _ensureVoiceService();
    if (voice.isSpeaking.value &&
        spokenId != null &&
        _activeSpokenId == spokenId) {
      await voice.stopSpeaking();
      if (mounted) setState(() => _activeSpokenId = null);
      return;
    }
    if (mounted) setState(() => _activeSpokenId = spokenId);
    await voice.speak(text);
  }

  Future<void> _toggleMute() async {
    unawaited(HapticFeedback.selectionClick());
    final voice = _ensureVoiceService();
    await voice.toggleMute();
  }

  Future<void> _toggleMicQuestion() async {
    if (_loadingAnswer || _loadingInsights) return;
    unawaited(HapticFeedback.selectionClick());
    final voice = _ensureVoiceService();

    if (voice.isListening.value) {
      await voice.stopListening();
      return;
    }

    setState(() {
      _error = null;
      _retryAfter = null;
      _showUpgrade = false;
    });

    final started = await voice.startListening(
      onTranscript: (words) {
        if (!mounted) return;
        setState(() {
          _questionController.value = TextEditingValue(
            text: words,
            selection: TextSelection.collapsed(offset: words.length),
          );
        });
      },
    );

    if (!started && mounted) {
      setState(() {
        _error =
            voice.errorMessage.value ??
            'Voice recognition is unavailable on this device right now.';
      });
    }
  }

  String _formatInsightsForSpeech(AiSpendingInsights insights) {
    final buffer = StringBuffer(insights.headline);
    if (insights.topCategorySummary.isNotEmpty) {
      buffer.write('. ${insights.topCategorySummary}');
    }
    if (insights.splitSummary.isNotEmpty) {
      buffer.write('. ${insights.splitSummary}');
    }
    for (final tip in insights.tips) {
      buffer.write('. $tip');
    }
    return buffer.toString();
  }

  Future<void> _generateInsights() async {
    if (_loadingInsights || _loadingAnswer) return;
    unawaited(HapticFeedback.lightImpact());
    setState(() {
      _loadingInsights = true;
      _error = null;
      _retryAfter = null;
      _showUpgrade = false;
    });

    try {
      final insights = await widget.aiService.generateSpendingInsights(
        currentUser: widget.currentUser,
        expenses: widget.expenses,
        friends: widget.friends,
      );
      if (!mounted) return;
      setState(() => _insights = insights);

      final voice = _voiceService;
      if (voice != null && _autoSpeakReplies && !voice.isMuted.value) {
        unawaited(
          _speakMessage(
            _formatInsightsForSpeech(insights),
            spokenId: 'insights',
          ),
        );
      }
    } on RateLimitException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _retryAfter = e.status.retryAfter;
        _showUpgrade = e.status.isUpgradeEligible;
      });
    } on AiRateLimitedException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _retryAfter = e.retryAfter;
        _showUpgrade = !widget.currentUser.isProActive;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e
            .toString()
            .replaceFirst(RegExp(r'^Exception:\s*'), '')
            .trim();
      });
    } finally {
      if (mounted) {
        setState(() => _loadingInsights = false);
        await _refreshQuota();
      }
    }
  }

  Future<void> _askQuestion([String? preset]) async {
    if (_voiceService?.isListening.value == true) {
      await _voiceService!.stopListening();
    }
    if (!mounted) return;

    final question = (preset ?? _questionController.text).trim();
    if (question.isEmpty || _loadingAnswer || _loadingInsights) return;

    FocusScope.of(context).unfocus();
    unawaited(HapticFeedback.lightImpact());
    setState(() {
      _loadingAnswer = true;
      _error = null;
      _retryAfter = null;
      _showUpgrade = false;
    });

    try {
      final answer = await widget.aiService.askFinancialCoach(
        question: question,
        currentUser: widget.currentUser,
        expenses: widget.expenses,
        friends: widget.friends,
      );
      if (!mounted) return;
      _questionController.clear();
      final itemIndexId = 'qa_${_qaHistory.length + 1}';
      setState(() {
        _qaHistory.insert(0, (question: question, answer: answer));
      });

      WidgetsBinding.instance.addPostFrameCallback((_) {
        final target = _latestAnswer.currentContext;
        if (target != null) Scrollable.ensureVisible(target);
      });
      final voice = _voiceService;
      if (voice != null && _autoSpeakReplies && !voice.isMuted.value) {
        unawaited(_speakMessage(answer, spokenId: itemIndexId));
      }
    } on RateLimitException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _retryAfter = e.status.retryAfter;
        _showUpgrade = e.status.isUpgradeEligible;
      });
    } on AiRateLimitedException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _retryAfter = e.retryAfter;
        _showUpgrade = !widget.currentUser.isProActive;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e
            .toString()
            .replaceFirst(RegExp(r'^Exception:\s*'), '')
            .trim();
      });
    } finally {
      if (mounted) {
        setState(() => _loadingAnswer = false);
        await _refreshQuota();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTheme.tokensOf(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final voice = _voiceService;

    final bannerMessage = _qaHistory.isNotEmpty
        ? _qaHistory.first.answer
        : (_insights?.headline ??
              'Ask anything about your spending or splits — Bunny can read every insight aloud.');

    return Scaffold(
      backgroundColor: tokens.canvas,
      appBar: AppBar(
        title: const Text('AI Spending Coach'),
        actions: [
          if (_quota != null)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: widget.currentUser.isProActive
                        ? tokens.positiveBg
                        : tokens.cobaltTint,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color:
                          (widget.currentUser.isProActive
                                  ? tokens.positive
                                  : tokens.cobalt)
                              .withValues(alpha: 0.28),
                    ),
                  ),
                  child: Text(
                    '${_quota!.remainingToday}/${_quota!.dailyLimit}',
                    style: AppTheme.tabular(
                      TextStyle(
                        color: widget.currentUser.isProActive
                            ? tokens.positive
                            : tokens.cobalt,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: MonetraHeaderIconButton(
              icon: _autoSpeakReplies
                  ? Icons.record_voice_over_rounded
                  : Icons.voice_over_off_rounded,
              tooltip: _autoSpeakReplies
                  ? 'Auto-speak replies on'
                  : 'Auto-speak replies off',
              highlighted: _autoSpeakReplies,
              onPressed: () {
                unawaited(HapticFeedback.selectionClick());
                setState(() => _autoSpeakReplies = !_autoSpeakReplies);
                if (!_autoSpeakReplies && _voiceService != null) {
                  unawaited(_voiceService!.stopSpeaking());
                }
              },
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: Column(
              children: [
                Expanded(
                  child: ListView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
                    children: [
                      BunnyVoiceBanner(
                        customizable: true,
                        voiceService: voice,
                        pose: BunnyMascotPose.voiceGuide,
                        message: bannerMessage,
                        actionLabel: voice == null ? 'Speak' : null,
                        onAction: voice == null
                            ? () => unawaited(
                                _speakMessage(
                                  bannerMessage,
                                  spokenId: 'banner',
                                ),
                              )
                            : null,
                      ),
                      const SizedBox(height: 16),

                      // Structured Spending Snapshot Surface (Zero Card Stack)
                      Container(
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          color: tokens.surface,
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(color: tokens.hairline),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: 36,
                                  height: 36,
                                  decoration: BoxDecoration(
                                    color: tokens.cobaltTint,
                                    shape: BoxShape.circle,
                                  ),
                                  alignment: Alignment.center,
                                  child: Icon(
                                    Icons.insights_rounded,
                                    size: 19,
                                    color: tokens.cobalt,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Semantics(
                                    header: true,
                                    child: Text(
                                      'Spending Snapshot',
                                      style: TextStyle(
                                        color: tokens.textPrimary,
                                        fontSize: 16.5,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: -0.25,
                                      ),
                                    ),
                                  ),
                                ),
                                PulseGlowDot(
                                  size: 6.5,
                                  color: tokens.cobalt,
                                  active: _loadingInsights || _insights != null,
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            if (_insights == null)
                              Text(
                                'Review your highest spending categories, recurring trends, and pending friend settlements.',
                                style: TextStyle(
                                  color: tokens.textSecondary,
                                  fontSize: 13.5,
                                  height: 1.4,
                                ),
                              )
                            else ...[
                              Text(
                                _insights!.headline,
                                style: AppTheme.tabular(
                                  TextStyle(
                                    color: tokens.textPrimary,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                    height: 1.35,
                                  ),
                                ),
                              ),
                              if (_insights!.topCategorySummary.isNotEmpty) ...[
                                const SizedBox(height: 8),
                                Text(
                                  _insights!.topCategorySummary,
                                  style: AppTheme.tabular(
                                    TextStyle(
                                      color: tokens.textPrimary,
                                      fontSize: 13.5,
                                      height: 1.4,
                                    ),
                                  ),
                                ),
                              ],
                              if (_insights!.splitSummary.isNotEmpty) ...[
                                const SizedBox(height: 6),
                                Text(
                                  _insights!.splitSummary,
                                  style: AppTheme.tabular(
                                    TextStyle(
                                      color: tokens.textSecondary,
                                      fontSize: 13.5,
                                      height: 1.4,
                                    ),
                                  ),
                                ),
                              ],
                              if (_insights!.tips.isNotEmpty) ...[
                                const SizedBox(height: 12),
                                Divider(
                                  height: 1,
                                  thickness: 1,
                                  color: tokens.hairline,
                                ),
                                const SizedBox(height: 10),
                                ..._insights!.tips.map(
                                  (tip) => Padding(
                                    padding: const EdgeInsets.only(bottom: 6),
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            top: 6,
                                          ),
                                          child: Container(
                                            width: 5,
                                            height: 5,
                                            decoration: BoxDecoration(
                                              color: tokens.cobalt,
                                              shape: BoxShape.circle,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 9),
                                        Expanded(
                                          child: Text(
                                            tip,
                                            style: AppTheme.tabular(
                                              TextStyle(
                                                color: tokens.textPrimary,
                                                fontSize: 13.5,
                                                height: 1.4,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                              const SizedBox(height: 10),
                              _reportButton(
                                _formatInsightsForSpeech(_insights!),
                                summary: true,
                              ),
                              _ResponseVoiceControls(
                                voiceService: voice,
                                idleBool: _idleBool,
                                isThisSpoken: _activeSpokenId == 'insights',
                                onSpeakToggle: () => unawaited(
                                  _speakMessage(
                                    _formatInsightsForSpeech(_insights!),
                                    spokenId: 'insights',
                                  ),
                                ),
                                onMuteToggle: () => unawaited(_toggleMute()),
                              ),
                            ],
                            const SizedBox(height: 14),
                            SpringTapScale(
                              springWhenNoCallback: true,
                              enabled: !_loadingInsights,
                              child: FilledButton.icon(
                                onPressed: _loadingInsights
                                    ? null
                                    : _generateInsights,
                                icon: _loadingInsights
                                    ? const ExcludeSemantics(
                                        child: SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        ),
                                      )
                                    : const Icon(Icons.auto_awesome_rounded),
                                label: Text(
                                  _loadingInsights
                                      ? 'Analyzing ledger...'
                                      : (_insights == null
                                            ? 'Analyze My Spending'
                                            : 'Refresh Insights'),
                                ),
                                style: FilledButton.styleFrom(
                                  minimumSize: const Size.fromHeight(50),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),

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
                          child: _error == null
                              ? const SizedBox.shrink()
                              : Padding(
                                  key: ValueKey('err_${_error}_$_showUpgrade'),
                                  padding: const EdgeInsets.only(top: 14),
                                  child: (_retryAfter != null || _showUpgrade)
                                      ? RateLimitCooldownBanner(
                                          message: _error!,
                                          retryAfter: _retryAfter,
                                          showUpgradeCta:
                                              paidPlansEnabled && _showUpgrade,
                                          onUpgradeTap: () {
                                            Navigator.pop(context);
                                            widget.onOpenProPlan();
                                          },
                                        )
                                      : AccessibleErrorBanner(message: _error!),
                                ),
                        ),
                      ),

                      const SizedBox(height: 22),
                      Semantics(
                        header: true,
                        child: Text(
                          'Ask About Your Ledger',
                          style: TextStyle(
                            color: tokens.textPrimary,
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.25,
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),

                      // Quick Insight Prompts
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: _quickQuestions.map((q) {
                          return InkWell(
                            borderRadius: BorderRadius.circular(999),
                            onTap: _loadingAnswer
                                ? null
                                : () => unawaited(_askQuestion(q)),
                            child: Container(
                              constraints: const BoxConstraints(minHeight: 48),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 13,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: tokens.surface,
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(color: tokens.hairline),
                              ),
                              child: Text(
                                q,
                                style: TextStyle(
                                  color: tokens.textPrimary,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 12),

                      // Q&A Thread: Obsidian User Bubble + Pure White Hairline Bunny Bubble
                      ..._qaHistory.asMap().entries.map((item) {
                        final entryIndex = item.key;
                        final qa = item.value;
                        final bubbleId = 'qa_${_qaHistory.length - entryIndex}';
                        final userBubbleBg = isDark
                            ? tokens.obsidianPill
                            : tokens.obsidian;

                        return StaggeredSlideFade(
                          key: entryIndex == 0
                              ? _latestAnswer
                              : ValueKey(bubbleId),
                          index: entryIndex,
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                // User Question Bubble (Obsidian)
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      maxWidth: 520,
                                    ),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 15,
                                        vertical: 11,
                                      ),
                                      decoration: BoxDecoration(
                                        color: userBubbleBg,
                                        borderRadius: const BorderRadius.only(
                                          topLeft: Radius.circular(18),
                                          topRight: Radius.circular(18),
                                          bottomLeft: Radius.circular(18),
                                          bottomRight: Radius.circular(4),
                                        ),
                                      ),
                                      child: Text(
                                        qa.question,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                          height: 1.35,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 8),

                                // Bunny Answer Bubble (Pure White Hairline)
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      maxWidth: 560,
                                    ),
                                    child: Container(
                                      padding: const EdgeInsets.all(14),
                                      decoration: BoxDecoration(
                                        color: tokens.surface,
                                        borderRadius: const BorderRadius.only(
                                          topLeft: Radius.circular(4),
                                          topRight: Radius.circular(18),
                                          bottomLeft: Radius.circular(18),
                                          bottomRight: Radius.circular(18),
                                        ),
                                        border: Border.all(
                                          color: tokens.hairline,
                                        ),
                                      ),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              const BunnyMascotStage(
                                                pose:
                                                    BunnyMascotPose.voiceGuide,
                                                size: 28,
                                                circular: true,
                                              ),
                                              const SizedBox(width: 8),
                                              Flexible(
                                                child: Text(
                                                  'Bunny Coach',
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    color: tokens.cobalt,
                                                    fontSize: 12.5,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 8),
                                          Text(
                                            qa.answer,
                                            style: AppTheme.tabular(
                                              TextStyle(
                                                color: tokens.textPrimary,
                                                fontSize: 14,
                                                height: 1.45,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(height: 10),
                                          _reportButton(
                                            qa.answer,
                                            summary: false,
                                          ),
                                          _ResponseVoiceControls(
                                            voiceService: voice,
                                            idleBool: _idleBool,
                                            isThisSpoken:
                                                _activeSpokenId == bubbleId,
                                            onSpeakToggle: () => unawaited(
                                              _speakMessage(
                                                qa.answer,
                                                spokenId: bubbleId,
                                              ),
                                            ),
                                            onMuteToggle: () =>
                                                unawaited(_toggleMute()),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }),

                      // Smart Pro Plan Promotion Row
                      if (paidPlansEnabled &&
                          (!widget.currentUser.isProActive ||
                              _showUpgrade)) ...[
                        const SizedBox(height: 6),
                        MonetraProSpotlightRow(
                          title: 'Unlock 50 AI Coach answers/day',
                          subtitle: 'Upgrade to Monetra Pro for deeper insights & higher daily limits',
                          badgeText: 'PRO',
                          isProActive: widget.currentUser.isProActive,
                          onTap: () {
                            Navigator.pop(context);
                            widget.onOpenProPlan();
                          },
                        ),
                      ],
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: ValueListenableBuilder<bool>(
                    valueListenable: voice?.isListening ?? _idleBool,
                    builder: (context, isListening, _) {
                      return ValueListenableBuilder<double>(
                        valueListenable: voice?.soundLevel ?? _idleLevel,
                        builder: (context, level, _) {
                          return Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: _questionController,
                                      enabled: !_loadingAnswer,
                                      textInputAction: TextInputAction.send,
                                      onSubmitted: (_) =>
                                          unawaited(_askQuestion()),
                                      style: TextStyle(
                                        color: tokens.textPrimary,
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w500,
                                      ),
                                      decoration: InputDecoration(
                                        labelText: 'Ask a financial question',
                                        hintText: isListening
                                            ? 'Listening to your question...'
                                            : 'e.g., How much did I spend on travel?',
                                        filled: true,
                                        fillColor: tokens.surface,
                                        suffixIcon: IconButton(
                                          icon: isListening
                                              ? VoiceEqualizerBars(
                                                  active: true,
                                                  level: level.clamp(0.2, 1.0),
                                                  color: tokens.cobalt,
                                                  height: 16,
                                                  barCount: 4,
                                                )
                                              : Icon(
                                                  Icons.mic_none_rounded,
                                                  color: tokens.cobalt,
                                                ),
                                          tooltip: isListening
                                              ? 'Stop voice question'
                                              : 'Ask by voice',
                                          constraints: const BoxConstraints(
                                            minWidth: 48,
                                            minHeight: 48,
                                          ),
                                          onPressed: _loadingAnswer
                                              ? null
                                              : () => unawaited(
                                                  _toggleMicQuestion(),
                                                ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  SpringTapScale(
                                    springWhenNoCallback: true,
                                    enabled: !_loadingAnswer,
                                    child: FilledButton(
                                      onPressed: _loadingAnswer
                                          ? null
                                          : () => unawaited(_askQuestion()),
                                      style: FilledButton.styleFrom(
                                        minimumSize: const Size(52, 54),
                                        padding: EdgeInsets.zero,
                                      ),
                                      child: _loadingAnswer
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
                                              Icons.arrow_upward_rounded,
                                              semanticLabel: 'Send question',
                                            ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ResponseVoiceControls extends StatelessWidget {
  final VoiceAssistantService? voiceService;
  final ValueNotifier<bool> idleBool;
  final bool isThisSpoken;
  final VoidCallback onSpeakToggle;
  final VoidCallback onMuteToggle;

  const _ResponseVoiceControls({
    required this.voiceService,
    required this.idleBool,
    required this.isThisSpoken,
    required this.onSpeakToggle,
    required this.onMuteToggle,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = AppTheme.tokensOf(context);
    return ValueListenableBuilder<bool>(
      valueListenable: voiceService?.isSpeaking ?? idleBool,
      builder: (context, speaking, _) {
        final activeHere = speaking && isThisSpoken;
        return ValueListenableBuilder<bool>(
          valueListenable: voiceService?.isMuted ?? idleBool,
          builder: (context, muted, _) {
            return Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                Semantics(
                  button: true,
                  label: activeHere ? 'Stop speaking' : 'Speak response aloud',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: onSpeakToggle,
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 36),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.cobaltTint,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          VoiceEqualizerBars(
                            active: activeHere,
                            color: tokens.cobalt,
                            height: 13,
                            barCount: 4,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              activeHere ? 'Stop' : 'Speak',
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: tokens.cobalt,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Semantics(
                  button: true,
                  label: muted ? 'Unmute Bunny voice' : 'Mute Bunny voice',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: onMuteToggle,
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 36),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: tokens.hairline),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            muted
                                ? Icons.volume_off_rounded
                                : Icons.volume_up_rounded,
                            size: 14,
                            color: tokens.textSecondary,
                          ),
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              muted ? 'Muted' : 'Mute',
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: tokens.textSecondary,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}
