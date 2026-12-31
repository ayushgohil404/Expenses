import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../services/voice_assistant_service.dart';
import '../theme/app_theme.dart';
import 'monetra_kit.dart';
import 'motion_primitives.dart';

/// Definition for one highlighted step in the first-entry button tour.
class CoachTourStep {
  final String id;
  final GlobalKey targetKey;
  final String title;
  final String description;
  final String voiceScript;
  final IconData icon;
  final BunnyMascotPose mascotPose;

  const CoachTourStep({
    required this.id,
    required this.targetKey,
    required this.title,
    required this.description,
    required this.voiceScript,
    required this.icon,
    this.mascotPose = BunnyMascotPose.voiceGuide,
  });
}

/// Interactive dimmed spotlight overlay highlighting every primary control on
/// the dashboard with 3D Bunny Mascot voice guidance and keyboard/a11y navigation.
class MonetraCoachTourOverlay extends StatefulWidget {
  final List<CoachTourStep> steps;
  final VoidCallback onComplete;
  final VoidCallback onSkip;
  final VoiceAssistantService? voiceService;

  const MonetraCoachTourOverlay({
    super.key,
    required this.steps,
    required this.onComplete,
    required this.onSkip,
    this.voiceService,
  });

  @override
  State<MonetraCoachTourOverlay> createState() =>
      _MonetraCoachTourOverlayState();
}

class _MonetraCoachTourOverlayState extends State<MonetraCoachTourOverlay>
    with TickerProviderStateMixin {
  final GlobalKey _overlayKey = GlobalKey();
  late final AnimationController _cardController;
  late final AnimationController _ringPulseController;

  int _index = 0;
  Rect? _targetRect;
  bool _measureScheduled = false;

  CoachTourStep get _current => widget.steps[_index];

  @override
  void initState() {
    super.initState();
    _cardController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
      reverseDuration: const Duration(milliseconds: 160),
    );
    _ringPulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || widget.steps.isEmpty) return;
      _animateEntranceAndMeasure();
      _speakCurrentStep();
    });
  }

  @override
  void didUpdateWidget(covariant MonetraCoachTourOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.steps != widget.steps && widget.steps.isNotEmpty) {
      if (_index >= widget.steps.length) {
        _index = widget.steps.length - 1;
      }
      _scheduleMeasure();
    }
  }

  @override
  void dispose() {
    _cardController.dispose();
    _ringPulseController.dispose();
    super.dispose();
  }

  void _animateEntranceAndMeasure() {
    final disable = MediaQuery.disableAnimationsOf(context);
    if (disable) {
      _cardController.value = 1.0;
      _ringPulseController.stop();
      _ringPulseController.value = 0.0;
    } else {
      _cardController.forward(from: 0.0);
      if (!_ringPulseController.isAnimating) {
        _ringPulseController.repeat(reverse: true);
      }
    }
    unawaited(_scrollTargetIntoViewAndMeasure());
  }

  Future<void> _scrollTargetIntoViewAndMeasure() async {
    final index = _index;
    final targetCtx = _current.targetKey.currentContext;
    if (targetCtx != null) {
      try {
        await Scrollable.ensureVisible(
          targetCtx,
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 220),
          curve: MotionSprings.easeOutExpo,
          alignment: 0.35,
        );
      } catch (_) {}
    }
    if (mounted && index == _index) {
      setState(() => _targetRect = _resolveTargetRect());
    }
  }

  void _scheduleMeasure() {
    if (_measureScheduled) return;
    _measureScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measureScheduled = false;
      if (!mounted) return;
      final nextRect = _resolveTargetRect();
      if (nextRect != _targetRect) {
        setState(() => _targetRect = nextRect);
      }
    });
  }

  Rect? _resolveTargetRect() {
    final overlayObj = _overlayKey.currentContext?.findRenderObject();
    final targetObj = _current.targetKey.currentContext?.findRenderObject();
    if (overlayObj is! RenderBox ||
        targetObj is! RenderBox ||
        !overlayObj.attached ||
        !targetObj.attached ||
        !overlayObj.hasSize ||
        !targetObj.hasSize) {
      return null;
    }
    try {
      final topLeft = overlayObj.globalToLocal(
        targetObj.localToGlobal(Offset.zero),
      );
      final raw = topLeft & targetObj.size;
      if (raw.width <= 0 || raw.height <= 0) return null;
      return raw.inflate(6);
    } catch (_) {
      return null;
    }
  }

  void _speakCurrentStep() {
    final voice = widget.voiceService;
    if (voice == null) return;
    unawaited(voice.speak(_current.voiceScript));
  }

  void _goToStep(int next) {
    if (next < 0 || next >= widget.steps.length) return;
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _index = next;
      _targetRect = null;
    });
    _animateEntranceAndMeasure();
    _speakCurrentStep();
  }

  void _handleFinish() {
    unawaited(HapticFeedback.mediumImpact());
    unawaited(widget.voiceService?.stopSpeaking());
    widget.onComplete();
  }

  void _handleSkip() {
    unawaited(HapticFeedback.selectionClick());
    unawaited(widget.voiceService?.stopSpeaking());
    widget.onSkip();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.steps.isEmpty) return const SizedBox.shrink();

    final tokens = AppTheme.tokensOf(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final isLast = _index == widget.steps.length - 1;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _handleSkip();
      },
      child: Material(
        type: MaterialType.transparency,
        child: LayoutBuilder(
          key: _overlayKey,
          builder: (context, constraints) {
            final size = Size(constraints.maxWidth, constraints.maxHeight);
            final rect = _targetRect;
            final cardOnTop =
                rect != null && rect.center.dy > size.height * 0.52;

            return Stack(
              fit: StackFit.expand,
              children: [
                // Spotlight backdrop cutout over the highlighted button
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    excludeFromSemantics: true,
                    child: ClipPath(
                      clipper: _SpotlightHoleClipper(targetRect: rect),
                      child: ColoredBox(
                        color: Colors.black.withValues(alpha: 0.72),
                      ),
                    ),
                  ),
                ),

                // Electric Cobalt focus ring around active button
                if (rect != null)
                  AnimatedBuilder(
                    animation: _ringPulseController,
                    builder: (ctx, _) {
                      final inflate = disableAnimations
                          ? 0.0
                          : 3.0 * _ringPulseController.value;
                      final ringRect = rect.inflate(inflate);
                      return Positioned(
                        left: ringRect.left.clamp(2.0, size.width - 20),
                        top: ringRect.top.clamp(2.0, size.height - 20),
                        width: ringRect.width.clamp(16.0, size.width - 4),
                        height: ringRect.height.clamp(16.0, size.height - 4),
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                color: tokens.cobaltLight,
                                width: 2.5,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: tokens.cobalt.withValues(alpha: 0.45),
                                  blurRadius: 16,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),

                // Guided Tour Popover Card (starts at 0.95 scale, overflow-proof)
                SafeArea(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      16,
                      rect != null && !cardOnTop
                          ? (rect.bottom + 14).clamp(16.0, size.height * 0.54)
                          : 16,
                      16,
                      rect != null && cardOnTop
                          ? (size.height - rect.top + 14).clamp(
                              16.0,
                              size.height * 0.54,
                            )
                          : 20,
                    ),
                    child: Align(
                      alignment: rect == null
                          ? Alignment.center
                          : (cardOnTop
                                ? Alignment.bottomCenter
                                : Alignment.topCenter),
                      child: AnimatedBuilder(
                        animation: _cardController,
                        builder: (ctx, child) {
                          final t = disableAnimations
                              ? 1.0
                              : MotionSprings.easeOutExpo.transform(
                                  _cardController.value,
                                );
                          return Opacity(
                            opacity: t.clamp(0.0, 1.0),
                            child: Transform.scale(
                              scale: 0.95 + (0.05 * t),
                              child: child,
                            ),
                          );
                        },
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: 420,
                            maxHeight: (size.height * 0.52).clamp(240.0, 460.0),
                          ),
                          child: _TourTooltipCard(
                            step: _current,
                            stepIndex: _index,
                            totalSteps: widget.steps.length,
                            isLast: isLast,
                            isDark: isDark,
                            tokens: tokens,
                            voiceService: widget.voiceService,
                            onPrev: _index > 0
                                ? () => _goToStep(_index - 1)
                                : null,
                            onNext: isLast
                                ? _handleFinish
                                : () => _goToStep(_index + 1),
                            onSkip: _handleSkip,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _TourTooltipCard extends StatelessWidget {
  final CoachTourStep step;
  final int stepIndex;
  final int totalSteps;
  final bool isLast;
  final bool isDark;
  final MonetraColors tokens;
  final VoiceAssistantService? voiceService;
  final VoidCallback? onPrev;
  final VoidCallback onNext;
  final VoidCallback onSkip;

  const _TourTooltipCard({
    required this.step,
    required this.stepIndex,
    required this.totalSteps,
    required this.isLast,
    required this.isDark,
    required this.tokens,
    required this.voiceService,
    required this.onPrev,
    required this.onNext,
    required this.onSkip,
  });

  @override
  Widget build(BuildContext context) {
    final bg = isDark ? tokens.surface : const Color(0xFF0D0E12);
    final border = isDark
        ? tokens.cobaltLight.withValues(alpha: 0.4)
        : const Color(0xFF2B3242);

    return Material(
      color: bg,
      elevation: 14,
      shadowColor: Colors.black54,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: border, width: 1.2),
      ),
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: LinearProgressIndicator(
                    value: (stepIndex + 1) / totalSteps,
                    color: tokens.cobaltLight,
                    backgroundColor: Colors.white24,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                const SizedBox(width: 12),
                TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    foregroundColor: const Color(0xFFD1D5DB),
                  ),
                  onPressed: onSkip,
                  child: const Text(
                    'Skip',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                BunnyMascotStage(
                  voice: voiceService,
                  onTap: voiceService == null
                      ? null
                      : () => voiceService!.speak(step.voiceScript),
                  pose: step.mascotPose,
                  size: 52,
                  circular: true,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: tokens.cobalt.withValues(alpha: 0.25),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: tokens.cobaltLight.withValues(
                                  alpha: 0.5,
                                ),
                              ),
                            ),
                            child: Text(
                              '${stepIndex + 1} of $totalSteps',
                              style: AppTheme.tabular(
                                TextStyle(
                                  color: tokens.cobaltLight,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                          if (voiceService != null)
                            ValueListenableBuilder<bool>(
                              valueListenable: voiceService!.isMuted,
                              builder: (ctx, muted, _) => Semantics(
                                button: true,
                                label: muted
                                    ? 'Unmute tour voice'
                                    : 'Mute tour voice',
                                child: IconButton(
                                  constraints: const BoxConstraints(
                                    minWidth: 48,
                                    minHeight: 48,
                                  ),
                                  tooltip: muted
                                      ? 'Unmute tour voice'
                                      : 'Mute tour voice',
                                  onPressed: () => voiceService!.toggleMute(),
                                  icon: Icon(
                                    muted
                                        ? Icons.volume_off_rounded
                                        : Icons.volume_up_rounded,
                                    color: muted
                                        ? const Color(0xFF9CA3AF)
                                        : tokens.cobaltLight,
                                    size: 20,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        step.title,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.3,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              step.description,
              style: const TextStyle(
                color: Color(0xFFE5E7EB),
                fontSize: 13.5,
                height: 1.45,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 14),
            Wrap(
              alignment: WrapAlignment.end,
              children: [
                if (onPrev != null) ...[
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Color(0xFF374151)),
                    ),
                    onPressed: onPrev,
                    child: const Text(
                      'Back',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                FilledButton(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    backgroundColor: tokens.cobalt,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: onNext,
                  child: Text(
                    isLast ? 'Start Exploring' : 'Next',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SpotlightHoleClipper extends CustomClipper<Path> {
  final Rect? targetRect;

  const _SpotlightHoleClipper({this.targetRect});

  @override
  Path getClip(Size size) {
    final path = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size);
    if (targetRect != null) {
      path.addRRect(
        RRect.fromRectAndRadius(targetRect!, const Radius.circular(18)),
      );
    }
    return path;
  }

  @override
  bool shouldReclip(covariant _SpotlightHoleClipper oldClipper) =>
      oldClipper.targetRect != targetRect;
}
