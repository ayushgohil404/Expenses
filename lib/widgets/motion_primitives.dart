import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show FontFeature, ImageFilter;
import 'package:flutter/services.dart' show HapticFeedback, LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';
import '../utils/money_utils.dart';

/// Calibrated Expo/Reanimated-inspired spring & timing constants for Monetra.
class MotionSprings {
  MotionSprings._();

  static const SpringDescription snappy = SpringDescription(
    mass: 1.0,
    stiffness: 420,
    damping: 28,
  );

  static const SpringDescription detent = SpringDescription(
    mass: 1.0,
    stiffness: 320,
    damping: 30,
  );

  static const SpringDescription bunny = SpringDescription(
    mass: 0.9,
    stiffness: 260,
    damping: 18,
  );

  static const Curve easeOutExpo = Cubic(0.16, 1.0, 0.3, 1.0);
  static const Curve easeInFast = Curves.easeInCubic;
}

/// Shared `Hero` arc trajectory tween ("Move in arcs").
RectTween monetraArcRectTween(Rect? begin, Rect? end) =>
    MaterialRectCenterArcTween(begin: begin, end: end);

/// Kinetic per-digit rolling Number Odometer displaying INR paise with
/// `FontFeature.tabularFigures()` (`tnum`) + `FontFeature.slashedZero()` (`zero`).
class AnimatedCounterText extends StatelessWidget {
  final int paise;
  final TextStyle? style;
  final TextAlign? textAlign;
  final String? semanticsPrefix;
  final Duration duration;
  final bool compact;
  final bool animateOnMount;
  final int? maxLines;
  final TextOverflow? overflow;

  const AnimatedCounterText({
    super.key,
    required this.paise,
    this.style,
    this.textAlign,
    this.semanticsPrefix,
    this.duration = const Duration(milliseconds: 420),
    this.compact = false,
    this.animateOnMount = false,
    this.maxLines,
    this.overflow,
  });

  String _format(int value) =>
      compact ? MoneyUtils.formatInrCompact(value) : MoneyUtils.formatInr(value);

  @override
  Widget build(BuildContext context) {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final effectiveDuration = disableAnimations ? Duration.zero : duration;
    final targetFormatted = _format(paise);
    final targetSemantic = semanticsPrefix != null && semanticsPrefix!.isNotEmpty
        ? '$semanticsPrefix: $targetFormatted'
        : targetFormatted;

    final baseStyle = style ?? DefaultTextStyle.of(context).style;
    final nextFeatures = List<FontFeature>.from(
      baseStyle.fontFeatures ?? const <FontFeature>[],
    );
    if (!nextFeatures.any((f) => f.feature == 'tnum')) {
      nextFeatures.add(const FontFeature.tabularFigures());
    }
    if (!nextFeatures.any((f) => f.feature == 'zero')) {
      nextFeatures.add(const FontFeature.slashedZero());
    }
    final tabularStyle = baseStyle.copyWith(fontFeatures: nextFeatures);

    if (disableAnimations) {
      return Text(
        targetFormatted,
        style: tabularStyle,
        textAlign: textAlign,
        maxLines: maxLines,
        overflow: overflow,
        semanticsLabel: targetSemantic,
      );
    }

    return Semantics(
      label: targetSemantic,
      child: ExcludeSemantics(
        child: _OdometerRupeeDisplay(
          formattedValue: targetFormatted,
          style: tabularStyle,
          duration: effectiveDuration,
          animateOnMount: animateOnMount,
        ),
      ),
    );
  }
}

class _OdometerRupeeDisplay extends StatefulWidget {
  final String formattedValue;
  final TextStyle style;
  final Duration duration;
  final bool animateOnMount;

  const _OdometerRupeeDisplay({
    required this.formattedValue,
    required this.style,
    required this.duration,
    required this.animateOnMount,
  });

  @override
  State<_OdometerRupeeDisplay> createState() => _OdometerRupeeDisplayState();
}

class _OdometerRupeeDisplayState extends State<_OdometerRupeeDisplay> {
  late String _previousValue;

  @override
  void initState() {
    super.initState();
    _previousValue = widget.animateOnMount
        ? widget.formattedValue.replaceAll(RegExp(r'\d'), '0')
        : widget.formattedValue;
  }

  @override
  void didUpdateWidget(covariant _OdometerRupeeDisplay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.formattedValue != widget.formattedValue) {
      _previousValue = oldWidget.formattedValue;
    }
  }

  @override
  Widget build(BuildContext context) {
    final chars = widget.formattedValue.split('');
    final prevChars = _previousValue.padLeft(chars.length, ' ').split('');

    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: List.generate(chars.length, (i) {
        final ch = chars[i];
        final prev = prevChars[i];
        final digit = int.tryParse(ch);
        if (digit == null) {
          return Text(ch, style: widget.style);
        }
        final prevDigit = int.tryParse(prev) ?? 0;
        return _OdometerDigitWheel(
          digit: digit,
          previousDigit: prevDigit,
          style: widget.style,
          duration: widget.duration,
        );
      }),
    );
  }
}

class _OdometerDigitWheel extends StatelessWidget {
  final int digit;
  final int previousDigit;
  final TextStyle style;
  final Duration duration;

  const _OdometerDigitWheel({
    required this.digit,
    required this.previousDigit,
    required this.style,
    required this.duration,
  });

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(
        begin: previousDigit.toDouble(),
        end: digit.toDouble(),
      ),
      duration: duration,
      curve: MotionSprings.easeOutExpo,
      builder: (context, value, _) {
        final floorDigit = value.floor().clamp(0, 9);
        final ceilDigit = (floorDigit + 1) % 10;
        final frac = value - floorDigit;
        if (frac.abs() < 0.001 || digit == previousDigit) {
          return Text('$digit', style: style);
        }
        return ClipRect(
          child: Stack(
            alignment: Alignment.center,
            children: [
              // Reserving exact digit width cleanly without jumping layout.
              Opacity(opacity: 0, child: Text('8', style: style)),
              FractionalTranslation(
                translation: Offset(0, -frac),
                child: Opacity(
                  opacity: (1.0 - frac).clamp(0.0, 1.0),
                  child: Text('$floorDigit', style: style),
                ),
              ),
              FractionalTranslation(
                translation: Offset(0, 1.0 - frac),
                child: Opacity(
                  opacity: frac.clamp(0.0, 1.0),
                  child: Text('$ceilDigit', style: style),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Critically-damped press scale (`No bounce on everyday UI`), optionally allowing
/// expressive release bounce solely for mascot/delight accents.
class SpringTapScale extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double pressedScale;
  final Duration duration;
  final bool enabled;
  final bool enableHaptics;
  final bool springWhenNoCallback;
  final bool allowBounce;
  final HitTestBehavior behavior;

  const SpringTapScale({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.pressedScale = 0.965,
    this.duration = const Duration(milliseconds: 180),
    this.enabled = true,
    this.enableHaptics = true,
    this.springWhenNoCallback = false,
    this.allowBounce = false,
    this.behavior = HitTestBehavior.opaque,
  });

  @override
  State<SpringTapScale> createState() => _SpringTapScaleState();
}

class _SpringTapScaleState extends State<SpringTapScale> {
  bool _isPressed = false;
  Offset? _pointerDownPosition;

  bool get _isInteractive =>
      widget.enabled &&
      (widget.onTap != null ||
          widget.onLongPress != null ||
          widget.springWhenNoCallback);

  void _setPressed(bool value) {
    if (!mounted || _isPressed == value) return;
    setState(() => _isPressed = value);
  }

  void _handlePointerDown(PointerDownEvent event) {
    if (!_isInteractive) return;
    _pointerDownPosition = event.position;
    _setPressed(true);
  }

  void _handlePointerMove(PointerMoveEvent event) {
    if (!_isPressed || _pointerDownPosition == null) return;
    if ((event.position - _pointerDownPosition!).distance > 18.0) {
      _pointerDownPosition = null;
      _setPressed(false);
    }
  }

  void _handlePointerEnd() {
    _pointerDownPosition = null;
    _setPressed(false);
  }

  @override
  Widget build(BuildContext context) {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final effectiveScale =
        !disableAnimations && _isPressed && _isInteractive
            ? widget.pressedScale
            : 1.0;

    final animated = AnimatedScale(
      scale: effectiveScale,
      duration: disableAnimations
          ? Duration.zero
          : (_isPressed ? const Duration(milliseconds: 85) : widget.duration),
      curve: _isPressed
          ? Curves.easeOutCubic
          : (widget.allowBounce
              ? Curves.easeOutBack
              : MotionSprings.easeOutExpo),
      child: widget.child,
    );

    if (!widget.enabled) {
      return animated;
    }

    Widget wrapped = animated;
    if (widget.onTap != null || widget.onLongPress != null) {
      wrapped = GestureDetector(
        behavior: widget.behavior,
        onTap: widget.onTap == null
            ? null
            : () {
                if (widget.enableHaptics) {
                  unawaited(HapticFeedback.selectionClick());
                }
                widget.onTap!();
              },
        onLongPress: widget.onLongPress,
        child: wrapped,
      );
    }

    if (!_isInteractive) {
      return wrapped;
    }

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _handlePointerDown,
      onPointerMove: _handlePointerMove,
      onPointerUp: (_) => _handlePointerEnd(),
      onPointerCancel: (_) => _handlePointerEnd(),
      child: wrapped,
    );
  }
}

/// Staggered entrance animation (slide up + fade in + subtle 0.97 -> 1.0 scale)
/// that plays once on initial mount without jarring re-triggers on rebuilds.
class StaggeredSlideFade extends StatefulWidget {
  final int index;
  final Widget child;
  final Duration duration;
  final Duration stepDelay;
  final Duration maxDelay;
  final double slideOffsetY;
  final double beginScale;

  const StaggeredSlideFade({
    super.key,
    required this.index,
    required this.child,
    this.duration = const Duration(milliseconds: 340),
    this.stepDelay = const Duration(milliseconds: 45),
    this.maxDelay = const Duration(milliseconds: 360),
    this.slideOffsetY = 14.0,
    this.beginScale = 0.97,
  });

  @override
  State<StaggeredSlideFade> createState() => _StaggeredSlideFadeState();
}

class _StaggeredSlideFadeState extends State<StaggeredSlideFade>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final CurvedAnimation _mainCurve;
  late final CurvedAnimation _fadeCurve;
  late final Animation<double> _fadeAnimation;
  late final Animation<double> _scaleAnimation;
  late final Animation<double> _slideAnimation;

  Timer? _delayTimer;
  bool _hasTriggered = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
    );
    _mainCurve = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
    );
    _fadeCurve = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.0, 0.8, curve: Curves.easeOutCubic),
    );
    _fadeAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(_fadeCurve);
    _scaleAnimation = Tween<double>(
      begin: widget.beginScale,
      end: 1.0,
    ).animate(_mainCurve);
    _slideAnimation = Tween<double>(
      begin: widget.slideOffsetY,
      end: 0.0,
    ).animate(_mainCurve);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    if (disableAnimations) {
      _delayTimer?.cancel();
      _delayTimer = null;
      _hasTriggered = true;
      _controller.value = 1.0;
      return;
    }

    if (_hasTriggered) return;
    _hasTriggered = true;

    final clampedIndex = widget.index < 0 ? 0 : widget.index;
    final rawDelayMs = clampedIndex * widget.stepDelay.inMilliseconds;
    final delayMs = math.min(rawDelayMs, widget.maxDelay.inMilliseconds);

    if (delayMs <= 0) {
      unawaited(_controller.forward());
    } else {
      _delayTimer = Timer(Duration(milliseconds: delayMs), () {
        if (mounted) {
          unawaited(_controller.forward());
        }
      });
    }
  }

  @override
  void dispose() {
    _delayTimer?.cancel();
    _fadeCurve.dispose();
    _mainCurve.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return widget.child;
    }

    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (context, child) {
        return Opacity(
          opacity: _fadeAnimation.value,
          child: Transform.translate(
            offset: Offset(0, _slideAnimation.value),
            child: Transform.scale(
              scale: _scaleAnimation.value,
              alignment: Alignment.center,
              child: child,
            ),
          ),
        );
      },
    );
  }
}

class _ShimmerSynchronizer extends InheritedNotifier<Animation<double>> {
  const _ShimmerSynchronizer({
    required Animation<double> progress,
    required super.child,
  }) : super(notifier: progress);

  static Animation<double>? maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<_ShimmerSynchronizer>()
        ?.notifier;
  }
}

/// Animated linear-gradient shimmer placeholder box for loading skeletons.
class ShimmerBox extends StatefulWidget {
  final double? width;
  final double height;
  final BorderRadiusGeometry borderRadius;
  final Color? baseColor;
  final Color? highlightColor;
  final Duration period;

  const ShimmerBox({
    super.key,
    this.width,
    required this.height,
    this.borderRadius = const BorderRadius.all(Radius.circular(8)),
    this.baseColor,
    this.highlightColor,
    this.period = const Duration(milliseconds: 1400),
  });

  @override
  State<ShimmerBox> createState() => _ShimmerBoxState();
}

class _ShimmerBoxState extends State<ShimmerBox>
    with SingleTickerProviderStateMixin {
  AnimationController? _ownController;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final shared = _ShimmerSynchronizer.maybeOf(context);

    if (disableAnimations || shared != null) {
      _ownController?.dispose();
      _ownController = null;
      return;
    }

    _ownController ??= AnimationController(
      vsync: this,
      duration: widget.period,
    );
    if (!_ownController!.isAnimating) {
      unawaited(_ownController!.repeat());
    }
  }

  @override
  void dispose() {
    _ownController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final baseColor = widget.baseColor ??
        (isDark
            ? theme.colorScheme.surfaceContainerHighest
            : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.72));
    final highlightColor = widget.highlightColor ??
        (isDark
            ? theme.colorScheme.surfaceContainerHigh.withValues(alpha: 0.92)
            : theme.colorScheme.surfaceContainerLowest);

    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final animation = _ShimmerSynchronizer.maybeOf(context) ?? _ownController;

    if (disableAnimations || animation == null) {
      return ExcludeSemantics(
        child: Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            color: baseColor,
            borderRadius: widget.borderRadius,
          ),
        ),
      );
    }

    return ExcludeSemantics(
      child: AnimatedBuilder(
        animation: animation,
        builder: (context, _) {
          final slide = -1.6 + (3.2 * animation.value);
          return Container(
            width: widget.width,
            height: widget.height,
            decoration: BoxDecoration(
              borderRadius: widget.borderRadius,
              gradient: LinearGradient(
                begin: Alignment(slide - 0.85, -0.2),
                end: Alignment(slide + 0.85, 0.2),
                colors: [
                  baseColor,
                  highlightColor,
                  baseColor,
                ],
                stops: const [0.1, 0.5, 0.9],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Shimmering skeleton card list mirroring `ExpenseTile` layout during loading.
class ExpenseListSkeleton extends StatefulWidget {
  final int itemCount;
  final EdgeInsetsGeometry padding;
  final String semanticsLabel;
  final bool shrinkWrap;
  final ScrollPhysics? physics;

  const ExpenseListSkeleton({
    super.key,
    this.itemCount = 5,
    this.padding = const EdgeInsets.only(top: 4, bottom: 24),
    this.semanticsLabel = 'Loading expenses',
    this.shrinkWrap = false,
    this.physics,
  });

  @override
  State<ExpenseListSkeleton> createState() => _ExpenseListSkeletonState();
}

class _ExpenseListSkeletonState extends State<ExpenseListSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      unawaited(_controller.repeat());
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(14);
    final stackAmountBelow = textScale > 22;

    return MergeSemantics(
      child: Semantics(
        container: true,
        liveRegion: true,
        label: widget.semanticsLabel,
        child: ExcludeSemantics(
          child: _ShimmerSynchronizer(
            progress: _controller,
            child: ListView.builder(
              padding: widget.padding,
              shrinkWrap: widget.shrinkWrap,
              physics: widget.physics,
              itemCount: widget.itemCount,
              itemBuilder: (context, index) {
                return Card(
                  margin:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        const ShimmerBox(
                          width: 40,
                          height: 40,
                          borderRadius: BorderRadius.all(Radius.circular(20)),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              FractionallySizedBox(
                                widthFactor: index.isEven ? 0.68 : 0.56,
                                alignment: Alignment.centerLeft,
                                child: const ShimmerBox(height: 14),
                              ),
                              const SizedBox(height: 7),
                              FractionallySizedBox(
                                widthFactor: index.isEven ? 0.48 : 0.62,
                                alignment: Alignment.centerLeft,
                                child: const ShimmerBox(height: 11),
                              ),
                              if (stackAmountBelow) ...[
                                const SizedBox(height: 8),
                                const ShimmerBox(width: 72, height: 14),
                              ],
                            ],
                          ),
                        ),
                        if (!stackAmountBelow) ...[
                          const SizedBox(width: 12),
                          const ShimmerBox(width: 68, height: 16),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Subtle pulsing live-status indicator dot (e.g. live sync, Pro, or AI active).
class PulseGlowDot extends StatefulWidget {
  final Color? color;
  final double size;
  final bool active;
  final Duration duration;
  final String? semanticsLabel;

  const PulseGlowDot({
    super.key,
    this.color,
    this.size = 8.0,
    this.active = true,
    this.duration = const Duration(milliseconds: 1600),
    this.semanticsLabel,
  });

  @override
  State<PulseGlowDot> createState() => _PulseGlowDotState();
}

class _PulseGlowDotState extends State<PulseGlowDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimationState();
  }

  @override
  void didUpdateWidget(covariant PulseGlowDot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.duration != widget.duration) {
      _controller.duration = widget.duration;
    }
    if (oldWidget.active != widget.active) {
      _syncAnimationState();
    }
  }

  void _syncAnimationState() {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    if (!widget.active || disableAnimations) {
      _controller.stop();
      _controller.value = 0.0;
    } else if (!_controller.isAnimating) {
      unawaited(_controller.repeat());
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dotColor = widget.color ??
        (widget.active
            ? theme.colorScheme.primary
            : theme.colorScheme.outlineVariant);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final boxSize = widget.size * 2.4;

    final dot = SizedBox(
      width: boxSize,
      height: boxSize,
      child: Center(
        child: (!widget.active || disableAnimations)
            ? Stack(
                alignment: Alignment.center,
                children: [
                  if (widget.active)
                    Container(
                      width: widget.size * 1.8,
                      height: widget.size * 1.8,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: dotColor.withValues(alpha: 0.22),
                      ),
                    ),
                  Container(
                    width: widget.size,
                    height: widget.size,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: dotColor,
                    ),
                  ),
                ],
              )
            : AnimatedBuilder(
                animation: _controller,
                builder: (context, _) {
                  final t = Curves.easeOut.transform(_controller.value);
                  final ringScale = 1.0 + (1.35 * t);
                  final ringAlpha = 0.45 * (1.0 - t);
                  return Stack(
                    alignment: Alignment.center,
                    children: [
                      Transform.scale(
                        scale: ringScale,
                        child: Container(
                          width: widget.size,
                          height: widget.size,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: dotColor.withValues(alpha: ringAlpha),
                          ),
                        ),
                      ),
                      Container(
                        width: widget.size,
                        height: widget.size,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: dotColor,
                          boxShadow: [
                            BoxShadow(
                              color: dotColor.withValues(alpha: 0.35),
                              blurRadius: widget.size * 0.6,
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                },
              ),
      ),
    );

    if (widget.semanticsLabel != null && widget.semanticsLabel!.isNotEmpty) {
      return Semantics(
        label: widget.semanticsLabel,
        child: ExcludeSemantics(child: dot),
      );
    }
    return ExcludeSemantics(child: dot);
  }
}

/// Fluid Material 3 `PageRouteBuilder` combining fade and subtle directional slide
/// (`300ms` forward, `240ms` reverse, `Curves.easeOutCubic`).
class SmoothPageRoute<T> extends PageRouteBuilder<T> {
  final WidgetBuilder builder;
  final AxisDirection slideDirection;

  SmoothPageRoute({
    required this.builder,
    this.slideDirection = AxisDirection.up,
    super.settings,
    super.fullscreenDialog,
    super.maintainState = true,
    super.opaque = true,
    super.barrierDismissible = false,
    super.transitionDuration = const Duration(milliseconds: 280),
    super.reverseTransitionDuration = const Duration(milliseconds: 185),
  }) : super(
          pageBuilder: (context, animation, secondaryAnimation) =>
              builder(context),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            if (MediaQuery.disableAnimationsOf(context)) {
              return child;
            }

            final beginOffset = switch (slideDirection) {
              AxisDirection.up => const Offset(0.0, 0.055),
              AxisDirection.down => const Offset(0.0, -0.055),
              AxisDirection.left => const Offset(0.075, 0.0),
              AxisDirection.right => const Offset(-0.075, 0.0),
            };

            final isReversing = animation.status == AnimationStatus.reverse;
            final fade = animation.drive(
              Tween<double>(begin: 0.0, end: 1.0).chain(
                CurveTween(
                  curve: isReversing
                      ? Curves.easeInCubic
                      : const Interval(0.0, 0.78, curve: Curves.easeOutCubic),
                ),
              ),
            );

            final slide = animation.drive(
              Tween<Offset>(
                begin: beginOffset,
                end: Offset.zero,
              ).chain(
                CurveTween(
                  curve: isReversing
                      ? Curves.easeInCubic
                      : Curves.easeOutCubic,
                ),
              ),
            );

            return FadeTransition(
              opacity: fade,
              child: SlideTransition(
                position: slide,
                child: child,
              ),
            );
          },
        );
}

/// Non-blocking animated translucent confirmation badge featuring a `CustomPainter`
/// drawing checkmark and radiating emerald burst particles.
class AnimatedSuccessOverlay extends StatefulWidget {
  final String message;
  final Duration displayDuration;
  final VoidCallback? onCompleted;

  const AnimatedSuccessOverlay({
    super.key,
    this.message = 'Saved!',
    this.displayDuration = const Duration(milliseconds: 1650),
    this.onCompleted,
  });

  static OverlayEntry? _activeEntry;

  /// Displays a non-blocking animated emerald success badge in the root overlay.
  static void show(
    BuildContext context, {
    String message = 'Saved!',
    Duration duration = const Duration(milliseconds: 1650),
  }) {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;

    _dismissActive();

    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (ctx) => Positioned.fill(
        child: IgnorePointer(
          ignoring: true,
          child: SafeArea(
            child: Align(
              alignment: const Alignment(0, -0.08),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: AnimatedSuccessOverlay(
                  message: message,
                  displayDuration: duration,
                  onCompleted: () {
                    if (_activeEntry == entry) {
                      _activeEntry = null;
                    }
                    if (entry.mounted) {
                      entry.remove();
                    }
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );

    _activeEntry = entry;
    overlay.insert(entry);
  }

  static void _dismissActive() {
    final previous = _activeEntry;
    _activeEntry = null;
    if (previous != null && previous.mounted) {
      previous.remove();
    }
  }

  @override
  State<AnimatedSuccessOverlay> createState() => _AnimatedSuccessOverlayState();
}

class _AnimatedSuccessOverlayState extends State<AnimatedSuccessOverlay>
    with TickerProviderStateMixin {
  late final AnimationController _introController;
  late final AnimationController _exitController;
  Timer? _holdTimer;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _introController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 620),
    );
    _exitController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 190),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;

    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    if (disableAnimations) {
      _introController.value = 1.0;
    } else {
      unawaited(_introController.forward());
    }

    final holdMs = math.max(
      320,
      widget.displayDuration.inMilliseconds -
          (disableAnimations ? 0 : _exitController.duration!.inMilliseconds),
    );

    _holdTimer = Timer(Duration(milliseconds: holdMs), () async {
      if (!mounted) return;
      if (!disableAnimations) {
        await _exitController.forward();
      }
      if (mounted) {
        widget.onCompleted?.call();
      }
    });
  }

  @override
  void dispose() {
    _holdTimer?.cancel();
    _introController.dispose();
    _exitController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final cardColor = isDark
        ? theme.colorScheme.surfaceContainerHigh.withValues(alpha: 0.88)
        : theme.colorScheme.surface.withValues(alpha: 0.90);
    final borderColor = isDark
        ? const Color(0xFF34D399).withValues(alpha: 0.35)
        : const Color(0xFF059669).withValues(alpha: 0.25);

    return MergeSemantics(
      child: Semantics(
        container: true,
        liveRegion: true,
        label: widget.message,
        child: AnimatedBuilder(
          animation: Listenable.merge([_introController, _exitController]),
          builder: (context, child) {
            final exitT = _exitController.value;
            final introOpacity =
                const Interval(0.0, 0.28, curve: Curves.easeOut)
                    .transform(_introController.value);
            // Popovers start cleanly at 0.95 (never 0) and settle smoothly.
            final introScale = 0.95 +
                (0.05 *
                    const Interval(0.0, 0.36, curve: MotionSprings.easeOutExpo)
                        .transform(_introController.value));
            final opacity = (introOpacity * (1.0 - exitT)).clamp(0.0, 1.0);
            final scale = introScale * (1.0 - (0.04 * exitT));

            return Opacity(
              opacity: opacity,
              child: Transform.scale(
                scale: scale,
                child: child,
              ),
            );
          },
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 260, minWidth: 148),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(24),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(22, 16, 22, 18),
                  decoration: BoxDecoration(
                    color: cardColor,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: borderColor, width: 1.2),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.14),
                        blurRadius: 24,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ExcludeSemantics(
                        child: SizedBox(
                          width: 72,
                          height: 72,
                          child: AnimatedBuilder(
                            animation: _introController,
                            builder: (context, _) {
                              return CustomPaint(
                                painter: _SuccessBurstPainter(
                                  progress: _introController.value,
                                  isDark: isDark,
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        widget.message,
                        textAlign: TextAlign.center,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: theme.colorScheme.onSurface,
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
    );
  }
}

class _SuccessBurstPainter extends CustomPainter {
  final double progress;
  final bool isDark;

  const _SuccessBurstPainter({
    required this.progress,
    required this.isDark,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final emeraldDeep =
        isDark ? const Color(0xFF10B981) : const Color(0xFF059669);
    final emeraldBright =
        isDark ? const Color(0xFF6EE7B7) : const Color(0xFF34D399);

    // 1. Radiating halo ring + emerald burst particles
    if (progress > 0.20) {
      final burstRaw = ((progress - 0.20) / 0.78).clamp(0.0, 1.0);
      final burstT = Curves.easeOutCubic.transform(burstRaw);
      final particleAlpha =
          (burstRaw < 0.22 ? burstRaw / 0.22 : 1.0 - ((burstRaw - 0.22) / 0.78))
              .clamp(0.0, 1.0);

      final haloPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0 * (1.0 - burstT)
        ..color = emeraldBright.withValues(alpha: 0.55 * (1.0 - burstT));
      canvas.drawCircle(center, 20.0 + (13.0 * burstT), haloPaint);

      const particleCount = 10;
      final particlePaint = Paint()..style = PaintingStyle.fill;
      for (var i = 0; i < particleCount; i++) {
        final angle = (i * 2 * math.pi / particleCount) - (math.pi / 2);
        final isMajor = i.isEven;
        final maxDist = isMajor ? 33.5 : 29.0;
        final radius = 18.0 + ((maxDist - 18.0) * burstT);
        final dotRadius = (isMajor ? 3.0 : 2.1) * (1.0 - 0.72 * burstT);

        final pos = Offset(
          center.dx + math.cos(angle) * radius,
          center.dy + math.sin(angle) * radius,
        );
        particlePaint.color = (isMajor ? emeraldBright : emeraldDeep)
            .withValues(alpha: particleAlpha * 0.92);
        canvas.drawCircle(pos, dotRadius, particlePaint);
      }
    }

    // 2. Pop-in emerald disc
    final discT = const Interval(0.0, 0.36, curve: Curves.easeOutBack)
        .transform(progress)
        .clamp(0.0, 1.15);
    final discRadius = 21.0 * discT;
    if (discRadius > 0.5) {
      final discRect = Rect.fromCircle(center: center, radius: discRadius);
      final discPaint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [emeraldBright, emeraldDeep],
        ).createShader(discRect);
      canvas.drawCircle(center, discRadius, discPaint);
    }

    // 3. Progressive stroke checkmark
    if (progress > 0.22) {
      final checkRaw = ((progress - 0.22) / 0.38).clamp(0.0, 1.0);
      final checkT = Curves.easeOutCubic.transform(checkRaw);

      final checkPath = Path()
        ..moveTo(center.dx - 8.5, center.dy + 0.5)
        ..lineTo(center.dx - 2.0, center.dy + 7.0)
        ..lineTo(center.dx + 9.5, center.dy - 6.0);

      final checkPaint = Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;

      for (final metric in checkPath.computeMetrics()) {
        final extracted = metric.extractPath(0, metric.length * checkT);
        canvas.drawPath(extracted, checkPaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _SuccessBurstPainter oldDelegate) {
    return oldDelegate.progress != progress || oldDelegate.isDark != isDark;
  }
}

/// Configuration for one mini-pill inside [AnimatedExpandableFab].
class ExpandableFabAction {
  final String label;
  final IconData icon;
  final VoidCallback onPressed;
  final Color? backgroundColor;
  final Color? foregroundColor;
  final String? tooltip;

  const ExpandableFabAction({
    required this.label,
    required this.icon,
    required this.onPressed,
    this.backgroundColor,
    this.foregroundColor,
    this.tooltip,
  });
}

/// Morphing Material 3 speed-dial Floating Action Button that rotates/morphs
/// the primary `+` button and fans out staggered animated mini-pills
/// (`Quick AI Entry`, `Itemized Bill Split`, `Add Personal / Split`) over a
/// soft animated scrim backdrop.
class AnimatedExpandableFab extends StatefulWidget {
  final List<ExpandableFabAction>? actions;
  final VoidCallback? onQuickAiEntry;
  final VoidCallback? onItemizedBillSplit;
  final VoidCallback? onAddExpense;
  final bool isPersonalMode;
  final String? addExpenseLabel;
  final IconData closedIcon;
  final IconData openIcon;
  final String primaryTooltip;
  final Object? heroTag;
  final Color? scrimColor;
  final ValueChanged<bool>? onExpandedChanged;

  const AnimatedExpandableFab({
    super.key,
    this.actions,
    this.onQuickAiEntry,
    this.onItemizedBillSplit,
    this.onAddExpense,
    this.isPersonalMode = true,
    this.addExpenseLabel,
    this.closedIcon = Icons.add,
    this.openIcon = Icons.close,
    this.primaryTooltip = 'Create expense menu',
    this.heroTag = 'animated_expandable_fab',
    this.scrimColor,
    this.onExpandedChanged,
  });

  @override
  State<AnimatedExpandableFab> createState() => _AnimatedExpandableFabState();
}

class _AnimatedExpandableFabState extends State<AnimatedExpandableFab>
    with SingleTickerProviderStateMixin {
  final OverlayPortalController _overlayController = OverlayPortalController();
  final LayerLink _layerLink = LayerLink();

  late final AnimationController _controller;
  bool _isOpen = false;

  List<ExpandableFabAction> get _resolvedActions {
    if (widget.actions != null) return widget.actions!;
    final items = <ExpandableFabAction>[];
    if (widget.onQuickAiEntry != null) {
      items.add(
        ExpandableFabAction(
          label: 'Quick AI Entry',
          icon: Icons.auto_awesome,
          onPressed: widget.onQuickAiEntry!,
        ),
      );
    }
    if (widget.onItemizedBillSplit != null) {
      items.add(
        ExpandableFabAction(
          label: 'Itemized Bill Split',
          icon: Icons.receipt_long_outlined,
          onPressed: widget.onItemizedBillSplit!,
        ),
      );
    }
    if (widget.onAddExpense != null) {
      items.add(
        ExpandableFabAction(
          label: widget.addExpenseLabel ??
              (widget.isPersonalMode ? 'Add Personal' : 'Add Split'),
          icon: Icons.add_card_outlined,
          onPressed: widget.onAddExpense!,
        ),
      );
    }
    return items;
  }

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
      reverseDuration: const Duration(milliseconds: 200),
    );
    _controller.addStatusListener(_handleAnimationStatus);
  }

  void _handleAnimationStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed &&
        !_isOpen &&
        _overlayController.isShowing) {
      _overlayController.hide();
      if (mounted) {
        setState(() {});
      }
    }
  }

  @override
  void dispose() {
    _controller.removeStatusListener(_handleAnimationStatus);
    _controller.dispose();
    super.dispose();
  }

  void _toggle() {
    if (_isOpen) {
      _close();
    } else {
      _open();
    }
  }

  void _open() {
    if (_isOpen) return;
    if (Overlay.maybeOf(context) == null) {
      final actions = _resolvedActions;
      if (actions.isNotEmpty) {
        actions.last.onPressed();
      }
      return;
    }

    unawaited(HapticFeedback.selectionClick());
    setState(() => _isOpen = true);
    widget.onExpandedChanged?.call(true);

    if (!_overlayController.isShowing) {
      _overlayController.show();
    }

    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1.0;
    } else {
      unawaited(_controller.forward());
    }
  }

  void _close() {
    if (!_isOpen) return;
    setState(() => _isOpen = false);
    widget.onExpandedChanged?.call(false);

    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 0.0;
      if (_overlayController.isShowing) {
        _overlayController.hide();
      }
    } else {
      unawaited(_controller.reverse());
    }
  }

  void _closeImmediateAndRun(VoidCallback callback) {
    _isOpen = false;
    _controller.value = 0.0;
    if (_overlayController.isShowing) {
      _overlayController.hide();
    }
    if (mounted) {
      setState(() {});
    }
    widget.onExpandedChanged?.call(false);
    callback();
  }

  Widget _buildMorphingButton(
    ThemeData theme, {
    required bool isOverlayFollower,
  }) {
    final t = _controller.value;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final effectiveT = disableAnimations ? (_isOpen ? 1.0 : 0.0) : t;
    final bgColor = Color.lerp(
      theme.colorScheme.primaryContainer,
      theme.colorScheme.surfaceContainerHighest,
      effectiveT,
    );
    final fgColor = Color.lerp(
      theme.colorScheme.onPrimaryContainer,
      theme.colorScheme.onSurface,
      effectiveT,
    );
    final cornerRadius = 16.0 + (12.0 * effectiveT);
    final showOpenIcon = effectiveT >= 0.5;
    final rotationAngle =
        showOpenIcon ? (effectiveT - 1.0) * (math.pi / 4) : effectiveT * (math.pi / 4);

    return Semantics(
      button: true,
      expanded: _isOpen,
      label: _isOpen ? 'Close menu' : widget.primaryTooltip,
      child: Tooltip(
        message: _isOpen ? 'Close menu' : widget.primaryTooltip,
        child: FloatingActionButton(
          heroTag: isOverlayFollower ? null : widget.heroTag,
          onPressed: _toggle,
          backgroundColor: bgColor,
          foregroundColor: fgColor,
          elevation: 4.0 - (1.0 * effectiveT),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(cornerRadius),
          ),
          child: Transform.rotate(
            angle: disableAnimations ? 0.0 : rotationAngle,
            child: Icon(showOpenIcon ? widget.openIcon : widget.closedIcon),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final actions = _resolvedActions;

    return OverlayPortal(
      controller: _overlayController,
      overlayChildBuilder: (overlayContext) {
        final overlayTheme = Theme.of(overlayContext);
        final isDark = overlayTheme.brightness == Brightness.dark;
        final disableAnimations =
            MediaQuery.disableAnimationsOf(overlayContext);
        final maxPillWidth =
            math.min(280.0, MediaQuery.sizeOf(overlayContext).width - 48.0);
        final baseScrim = widget.scrimColor ??
            Colors.black.withValues(alpha: isDark ? 0.52 : 0.30);

        return CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): _close,
          },
          child: Focus(
            autofocus: true,
            child: AnimatedBuilder(
              animation: _controller,
              builder: (ctx, _) {
                final progress = disableAnimations ? 1.0 : _controller.value;
                return Stack(
                  children: [
                    Positioned.fill(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: _close,
                        child: Semantics(
                          button: true,
                          label: 'Dismiss action menu',
                          child: ColoredBox(
                            color: baseScrim.withValues(
                              alpha: baseScrim.a * progress,
                            ),
                          ),
                        ),
                      ),
                    ),
                    CompositedTransformFollower(
                      link: _layerLink,
                      showWhenUnlinked: false,
                      targetAnchor: Alignment.topRight,
                      followerAnchor: Alignment.bottomRight,
                      offset: const Offset(0, -14),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: List.generate(actions.length, (index) {
                          final action = actions[index];
                          final reverseIndex = actions.length - 1 - index;
                          final step = actions.length <= 1 ? 0.0 : 0.14;
                          final start =
                              (reverseIndex * step).clamp(0.0, 0.55);
                          final end = (start + 0.55).clamp(0.0, 1.0);
                          final rawT = disableAnimations
                              ? 1.0
                              : ((progress - start) / (end - start))
                                  .clamp(0.0, 1.0);
                          final opacity =
                              Curves.easeOutCubic.transform(rawT).clamp(0.0, 1.0);
                          final scale = disableAnimations
                              ? 1.0
                              : 0.84 + (0.16 * Curves.easeOutBack.transform(rawT));
                          final slideY = disableAnimations
                              ? 0.0
                              : 16.0 * (1.0 - Curves.easeOutCubic.transform(rawT));

                          final pillBg = action.backgroundColor ??
                              overlayTheme.colorScheme.secondaryContainer;
                          final pillFg = action.foregroundColor ??
                              overlayTheme.colorScheme.onSecondaryContainer;

                          return Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Opacity(
                              opacity: opacity,
                              child: Transform.translate(
                                offset: Offset(0, slideY),
                                child: Transform.scale(
                                  scale: scale,
                                  alignment: Alignment.centerRight,
                                  child: ConstrainedBox(
                                    constraints: BoxConstraints(
                                      maxWidth: maxPillWidth,
                                      minHeight: 44,
                                    ),
                                    child: Semantics(
                                      button: true,
                                      label: action.tooltip ?? action.label,
                                      child: Material(
                                        color: pillBg,
                                        elevation: 3,
                                        shadowColor: Colors.black
                                            .withValues(alpha: 0.22),
                                        borderRadius: BorderRadius.circular(24),
                                        child: InkWell(
                                          borderRadius:
                                              BorderRadius.circular(24),
                                          onTap: () {
                                            unawaited(
                                              HapticFeedback.selectionClick(),
                                            );
                                            _closeImmediateAndRun(
                                              action.onPressed,
                                            );
                                          },
                                          child: Padding(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 16,
                                              vertical: 11,
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(
                                                  action.icon,
                                                  size: 20,
                                                  color: pillFg,
                                                ),
                                                const SizedBox(width: 10),
                                                Flexible(
                                                  child: Text(
                                                    action.label,
                                                    maxLines: 2,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: overlayTheme
                                                        .textTheme.labelLarge
                                                        ?.copyWith(
                                                      color: pillFg,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                    ),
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
                            ),
                          );
                        }),
                      ),
                    ),
                    CompositedTransformFollower(
                      link: _layerLink,
                      showWhenUnlinked: false,
                      targetAnchor: Alignment.center,
                      followerAnchor: Alignment.center,
                      child: _buildMorphingButton(
                        overlayTheme,
                        isOverlayFollower: true,
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        );
      },
      child: CompositedTransformTarget(
        link: _layerLink,
        child: IgnorePointer(
          ignoring: _overlayController.isShowing,
          child: Opacity(
            opacity: _overlayController.isShowing ? 0.0 : 1.0,
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, _) => _buildMorphingButton(
                theme,
                isOverlayFollower: false,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Animated multi-bar sound equalizer synced to voice TTS playback or mic input.
/// Automatically freezes into calm static bars when animations are disabled.
class VoiceEqualizerBars extends StatefulWidget {
  final bool active;
  final double level;
  final Color color;
  final int barCount;
  final double height;

  const VoiceEqualizerBars({
    super.key,
    required this.active,
    this.level = 0.65,
    this.color = const Color(0xFF2563EB),
    this.barCount = 5,
    this.height = 18,
  });

  @override
  State<VoiceEqualizerBars> createState() => _VoiceEqualizerBarsState();
}

class _VoiceEqualizerBarsState extends State<VoiceEqualizerBars>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 680),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant VoiceEqualizerBars oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) {
      _syncTicker();
    }
  }

  void _syncTicker() {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    if (widget.active && !disableAnimations) {
      if (!_controller.isAnimating) {
        unawaited(_controller.repeat());
      }
    } else {
      _controller.stop();
      _controller.value = 0.25;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: SizedBox(
          height: widget.height,
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, _) {
              return Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: List.generate(widget.barCount, (i) {
                  final phase = (_controller.value * 2 * math.pi) + (i * 0.9);
                  final norm = widget.active && !disableAnimations
                      ? (0.35 + 0.65 * ((math.sin(phase) + 1) * 0.5)) *
                          (0.45 + 0.55 * widget.level.clamp(0.1, 1.0))
                      : (i.isEven ? 0.34 : 0.58);
                  final barH = (widget.height * norm).clamp(4.0, widget.height);
                  return Container(
                    width: 3,
                    height: barH,
                    margin: const EdgeInsets.symmetric(horizontal: 1.5),
                    decoration: BoxDecoration(
                      color: widget.color,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  );
                }),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Reduced-motion-safe drop-in replacement for [AnimatedSize].
///
/// Avoids passing `Duration.zero` to `AnimatedSize` (which triggers Flutter's
/// `RenderAnimatedSize` performLayout mutation assertion when OS animations are
/// disabled) by returning [child] directly when reduced motion is active.
class SafeAnimatedSize extends StatelessWidget {
  final Widget child;
  final Duration duration;
  final Duration? reverseDuration;
  final Curve curve;
  final AlignmentGeometry alignment;
  final Clip clipBehavior;

  const SafeAnimatedSize({
    super.key,
    required this.child,
    this.duration = const Duration(milliseconds: 220),
    this.reverseDuration,
    this.curve = Curves.easeOutCubic,
    this.alignment = Alignment.topCenter,
    this.clipBehavior = Clip.hardEdge,
  });

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return child;
    }
    return AnimatedSize(
      duration: duration,
      reverseDuration: reverseDuration,
      curve: curve,
      alignment: alignment,
      clipBehavior: clipBehavior,
      child: child,
    );
  }
}

/// Morphing pill button that transitions smoothly inline from idle label ->
/// progress indicator -> progressive CheckmarkDraw without resizing page layout.
class MonetraProgressButton extends StatelessWidget {
  final String label;
  final String loadingLabel;
  final bool isLoading;
  final bool isSuccess;
  final VoidCallback? onPressed;
  final Color? backgroundColor;
  final Color? foregroundColor;
  final IconData? icon;

  const MonetraProgressButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.loadingLabel = 'Working...',
    this.isLoading = false,
    this.isSuccess = false,
    this.backgroundColor,
    this.foregroundColor,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final bg = isSuccess
        ? const Color(0xFF15803D)
        : (backgroundColor ?? const Color(0xFF0D0E12));
    final fg = foregroundColor ?? Colors.white;

    return SpringTapScale(
      springWhenNoCallback: true,
      enabled: !isLoading && !isSuccess && onPressed != null,
      child: FilledButton(
        onPressed: (isLoading || isSuccess) ? null : onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: bg,
          foregroundColor: fg,
          disabledBackgroundColor: bg.withValues(alpha: 0.92),
          disabledForegroundColor: fg,
          minimumSize: const Size.fromHeight(54),
        ),
        child: AnimatedSwitcher(
          duration: disableAnimations
              ? Duration.zero
              : const Duration(milliseconds: 190),
          switchInCurve: MotionSprings.easeOutExpo,
          switchOutCurve: MotionSprings.easeInFast,
          child: isSuccess
              ? Row(
                  key: const ValueKey('done'),
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    CheckmarkDraw(color: fg, size: 20),
                    const SizedBox(width: 8),
                    const Flexible(
                      child: Text(
                        'Done',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                )
              : isLoading
                  ? Row(
                      key: const ValueKey('loading'),
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            color: fg,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Flexible(
                          child: Text(
                            loadingLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    )
                  : Row(
                      key: const ValueKey('idle'),
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (icon != null) ...[
                          Icon(icon, size: 19, color: fg),
                          const SizedBox(width: 8),
                        ],
                        Flexible(
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
        ),
      ),
    );
  }
}

/// Progressive vector checkmark stroke (`PathMetric` trim) for inline success.
class CheckmarkDraw extends StatefulWidget {
  final Color color;
  final double size;
  final Duration duration;

  const CheckmarkDraw({
    super.key,
    required this.color,
    this.size = 20,
    this.duration = const Duration(milliseconds: 280),
  });

  @override
  State<CheckmarkDraw> createState() => _CheckmarkDrawState();
}

class _CheckmarkDrawState extends State<CheckmarkDraw>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.duration);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1.0;
    } else if (_controller.status == AnimationStatus.dismissed) {
      unawaited(_controller.forward());
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          return CustomPaint(
            painter: _CheckmarkPathPainter(
              progress: Curves.easeOutCubic.transform(_controller.value),
              color: widget.color,
            ),
          );
        },
      ),
    );
  }
}

class _CheckmarkPathPainter extends CustomPainter {
  final double progress;
  final Color color;

  const _CheckmarkPathPainter({required this.progress, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final full = Path()
      ..moveTo(size.width * 0.18, size.height * 0.54)
      ..lineTo(size.width * 0.42, size.height * 0.76)
      ..lineTo(size.width * 0.84, size.height * 0.26);

    final metric = full.computeMetrics().first;
    final trimmed = metric.extractPath(0, metric.length * progress.clamp(0.0, 1.0));
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(trimmed, paint);
  }

  @override
  bool shouldRepaint(covariant _CheckmarkPathPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}

/// Tactile Hold-to-Delete control that requires a deliberate continuous hold
/// while keeping standard keyboard/semantic activation available for accessibility.
class HoldToDeleteButton extends StatefulWidget {
  final String label;
  final String holdingLabel;
  final VoidCallback onConfirmed;
  final Duration holdDuration;

  const HoldToDeleteButton({
    super.key,
    required this.onConfirmed,
    this.label = 'Hold to delete',
    this.holdingLabel = 'Keep holding...',
    this.holdDuration = const Duration(milliseconds: 850),
  });

  @override
  State<HoldToDeleteButton> createState() => _HoldToDeleteButtonState();
}

class _HoldToDeleteButtonState extends State<HoldToDeleteButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _holding = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.holdDuration,
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed && _holding) {
          _holding = false;
          unawaited(HapticFeedback.mediumImpact());
          widget.onConfirmed();
        }
      });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _startHold() {
    if (MediaQuery.disableAnimationsOf(context)) {
      unawaited(HapticFeedback.mediumImpact());
      widget.onConfirmed();
      return;
    }
    setState(() => _holding = true);
    unawaited(HapticFeedback.selectionClick());
    unawaited(_controller.forward(from: 0));
  }

  void _cancelHold() {
    if (!_holding) return;
    setState(() => _holding = false);
    if (_controller.isAnimating) {
      unawaited(_controller.reverse());
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final danger = theme.colorScheme.error;
    final dangerBg = theme.colorScheme.errorContainer;

    return Semantics(
      button: true,
      label: widget.label,
      onTap: widget.onConfirmed,
      child: Listener(
        onPointerDown: (_) => _startHold(),
        onPointerUp: (_) => _cancelHold(),
        onPointerCancel: (_) => _cancelHold(),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, child) {
              return Container(
                constraints: const BoxConstraints(minHeight: 48),
                decoration: BoxDecoration(
                  color: dangerBg.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: danger.withValues(alpha: 0.35)),
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Positioned.fill(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                          widthFactor: _controller.value,
                          heightFactor: 1.0,
                          child: ColoredBox(
                            color: danger.withValues(alpha: 0.22),
                          ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.delete_outline_rounded,
                            size: 18,
                            color: danger,
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              _holding ? widget.holdingLabel : widget.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: danger,
                                fontWeight: FontWeight.w700,
                                fontSize: 14,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Interactive overlapped initials stack that fans out smoothly when tapped
/// to preview split participants cleanly without clutter.
class AvatarFanStack extends StatefulWidget {
  final List<String> labels;
  final double size;

  const AvatarFanStack({
    super.key,
    required this.labels,
    this.size = 24,
  });

  @override
  State<AvatarFanStack> createState() => _AvatarFanStackState();
}

class _AvatarFanStackState extends State<AvatarFanStack> {
  bool _fanned = false;

  @override
  Widget build(BuildContext context) {
    final visible = widget.labels.take(4).toList();
    if (visible.isEmpty) return const SizedBox.shrink();
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final step = _fanned ? widget.size * 0.92 : widget.size * 0.54;
    final totalWidth = widget.size + (visible.length - 1) * step;

    const bgPalette = <Color>[
      Color(0xFF0D0E12),
      Color(0xFF2563EB),
      Color(0xFF15803D),
      Color(0xFF334155),
    ];

    return Semantics(
      button: true,
      expanded: _fanned,
      label: 'Participants, ${widget.labels.join(', ')}',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          unawaited(HapticFeedback.selectionClick());
          setState(() => _fanned = !_fanned);
        },
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          child: Align(
            widthFactor: 1,
            heightFactor: 1,
            alignment: AlignmentDirectional.centerStart,
            child: AnimatedContainer(
              duration: disableAnimations
                  ? Duration.zero
                  : const Duration(milliseconds: 220),
              curve: MotionSprings.easeOutExpo,
              width: totalWidth,
              height: widget.size,
              child: Stack(
                children: List.generate(visible.length, (i) {
                  final initial = visible[i].trim().isNotEmpty
                      ? visible[i].trim()[0].toUpperCase()
                      : '?';
                  return AnimatedPositioned(
                    duration: disableAnimations
                        ? Duration.zero
                        : const Duration(milliseconds: 220),
                    curve: MotionSprings.easeOutExpo,
                    left: i * step,
                    top: 0,
                    child: Container(
                      width: widget.size,
                      height: widget.size,
                      decoration: BoxDecoration(
                        color: bgPalette[i % bgPalette.length],
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 1.5),
                      ),
                      alignment: Alignment.center,
                      child: ExcludeSemantics(
                        child: Text(
                          initial,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: widget.size * 0.44,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  );
                }),
              ),
            ),
          ),
        ),
      ),
    );
  }
}


/// Applies organic squash-and-stretch anticipation (`scaleX > 1, scaleY < 1`)
/// before springing cleanly back ("Toggle squash", "Squash & stretch",
/// "Anticipation", "Follow-through").
class SquashStretchTap extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final bool enabled;

  const SquashStretchTap({
    super.key,
    required this.child,
    this.onTap,
    this.enabled = true,
  });

  @override
  State<SquashStretchTap> createState() => _SquashStretchTapState();
}

class _SquashStretchTapState extends State<SquashStretchTap> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final sx = !disableAnimations && _pressed ? 1.055 : 1.0;

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: widget.enabled
          ? (_) => setState(() => _pressed = true)
          : null,
      onPointerUp: widget.enabled ? (_) => setState(() => _pressed = false) : null,
      onPointerCancel:
          widget.enabled ? (_) => setState(() => _pressed = false) : null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.enabled ? widget.onTap : null,
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(begin: 1.0, end: sx),
          duration: disableAnimations
              ? Duration.zero
              : Duration(milliseconds: _pressed ? 90 : 210),
          curve: _pressed ? Curves.easeOutCubic : Curves.easeOutBack,
          builder: (context, animatedSx, child) {
            final t = ((animatedSx - 1.0) / 0.055).clamp(-0.5, 1.5);
            final animatedSy = 1.0 - (0.08 * t);
            return Transform(
              alignment: Alignment.center,
              transform: Matrix4.diagonal3Values(animatedSx, animatedSy, 1.0),
              child: child,
            );
          },
          child: widget.child,
        ),
      ),
    );
  }
}

/// Interactive pill toggle switch featuring horizontal squash-and-stretch
/// thumb morphing on state transition ("Toggle squash").
class MonetraSquashSwitch extends StatefulWidget {
  final bool value;
  final ValueChanged<bool>? onChanged;
  final String? semanticsLabel;

  const MonetraSquashSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.semanticsLabel,
  });

  @override
  State<MonetraSquashSwitch> createState() => _MonetraSquashSwitchState();
}

class _MonetraSquashSwitchState extends State<MonetraSquashSwitch>
    with SingleTickerProviderStateMixin {
  late final AnimationController _squashController;

  @override
  void initState() {
    super.initState();
    _squashController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
    );
  }

  @override
  void didUpdateWidget(covariant MonetraSquashSwitch oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value &&
        !MediaQuery.disableAnimationsOf(context)) {
      unawaited(_squashController.forward(from: 0));
    }
  }

  @override
  void dispose() {
    _squashController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final activeTrack = const Color(0xFF2563EB);
    final inactiveTrack =
        isDark ? const Color(0xFF262B38) : const Color(0xFFD5DAE5);

    return Semantics(
      toggled: widget.value,
      enabled: widget.onChanged != null,
      label: widget.semanticsLabel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onChanged == null
            ? null
            : () {
                unawaited(HapticFeedback.selectionClick());
                widget.onChanged!(!widget.value);
              },
        child: SizedBox(
          width: 56,
          height: 48,
          child: Center(
            child: AnimatedContainer(
              duration: disableAnimations
                  ? Duration.zero
                  : const Duration(milliseconds: 200),
              curve: MotionSprings.easeOutExpo,
              width: 52,
              height: 30,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: widget.value ? activeTrack : inactiveTrack,
                borderRadius: BorderRadius.circular(999),
              ),
              child: AnimatedAlign(
                duration: disableAnimations
                    ? Duration.zero
                    : const Duration(milliseconds: 220),
                curve: MotionSprings.easeOutExpo,
                alignment:
                    widget.value ? Alignment.centerRight : Alignment.centerLeft,
                child: AnimatedBuilder(
                  animation: _squashController,
                  builder: (context, child) {
                    final p = _squashController.value;
                    // Mid-flight horizontal stretch + slight vertical squash.
                    final midStretch = math.sin(p * math.pi);
                    final width =
                        disableAnimations ? 24.0 : 24.0 + 7.5 * midStretch;
                    final height =
                        disableAnimations ? 24.0 : 24.0 - 3.0 * midStretch;
                    return Container(
                      width: width,
                      height: height,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(999),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.14),
                            blurRadius: 6,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Crossfades icon switches smoothly through an `ImageFilter.blur` envelope
/// ("Crossfade icons with blur", "Icon morphing", "Fade it together").
class BlurIconCrossfade extends StatelessWidget {
  final Widget child;
  final Duration duration;

  const BlurIconCrossfade({
    super.key,
    required this.child,
    this.duration = const Duration(milliseconds: 200),
  });

  @override
  Widget build(BuildContext context) {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    if (disableAnimations) return child;

    return AnimatedSwitcher(
      duration: duration,
      reverseDuration: const Duration(milliseconds: 150),
      switchInCurve: MotionSprings.easeOutExpo,
      switchOutCurve: MotionSprings.easeInFast,
      transitionBuilder: (widget, animation) {
        return AnimatedBuilder(
          animation: animation,
          builder: (context, inner) {
            final blurSigma = (1.0 - animation.value).clamp(0.0, 1.0) * 3.5;
            return Opacity(
              opacity: animation.value.clamp(0.0, 1.0),
              child: Transform.scale(
                scale: 0.90 + (0.10 * animation.value),
                child: blurSigma > 0.25
                    ? ImageFiltered(
                        imageFilter: ImageFilter.blur(
                          sigmaX: blurSigma,
                          sigmaY: blurSigma,
                        ),
                        child: inner,
                      )
                    : inner,
              ),
            );
          },
          child: widget,
        );
      },
      child: child,
    );
  }
}

/// Progressive character decode animation ("Text decode") settling glyphs cleanly
/// into the readable value without shifting layout.
class TextDecodeReveal extends StatefulWidget {
  final String text;
  final TextStyle? style;
  final TextAlign? textAlign;
  final int? maxLines;
  final TextOverflow? overflow;
  final Duration duration;

  const TextDecodeReveal({
    super.key,
    required this.text,
    this.style,
    this.textAlign,
    this.maxLines,
    this.overflow,
    this.duration = const Duration(milliseconds: 260),
  });

  @override
  State<TextDecodeReveal> createState() => _TextDecodeRevealState();
}

class _TextDecodeRevealState extends State<TextDecodeReveal>
    with SingleTickerProviderStateMixin {
  static const _glyphs = r'0123456789₹$€£¥+-ABCDEFGHIJKLMNOPQRSTUVWXYZ';
  late final AnimationController _controller;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.duration);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1.0;
    } else {
      unawaited(_controller.forward());
    }
  }

  @override
  void didUpdateWidget(covariant TextDecodeReveal oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) {
      if (MediaQuery.disableAnimationsOf(context)) {
        _controller.value = 1.0;
      } else {
        unawaited(_controller.forward(from: 0));
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String _decodedAt(double progress) {
    final target = widget.text;
    if (progress >= 0.99 || target.isEmpty) return target;
    final settledCount = (target.length * progress).floor();
    final stepBucket = (progress * 10).floor();
    final sb = StringBuffer();
    for (var i = 0; i < target.length; i++) {
      final ch = target[i];
      if (i < settledCount || ch == ' ' || ch == '\n') {
        sb.write(ch);
      } else {
        final idx = (i * 7 + stepBucket * 13 + ch.codeUnitAt(0)) % _glyphs.length;
        sb.write(_glyphs[idx]);
      }
    }
    return sb.toString();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return Text(
        widget.text,
        style: widget.style,
        textAlign: widget.textAlign,
        maxLines: widget.maxLines,
        overflow: widget.overflow,
      );
    }
    return Semantics(
      label: widget.text,
      child: ExcludeSemantics(
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            return Text(
              _decodedAt(Curves.easeOutCubic.transform(_controller.value)),
              style: widget.style,
              textAlign: widget.textAlign,
              maxLines: widget.maxLines,
              overflow: widget.overflow,
            );
          },
        ),
      ),
    );
  }
}

/// Interactive 3D perspective card tilt responding to drag & hover movement and
/// gliding back smoothly on release ("Drag tilt").
class DragTiltCard extends StatefulWidget {
  final Widget child;
  final double maxTiltRadians;

  const DragTiltCard({
    super.key,
    required this.child,
    this.maxTiltRadians = 0.065,
  });

  @override
  State<DragTiltCard> createState() => _DragTiltCardState();
}

class _DragTiltCardState extends State<DragTiltCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _resetController;
  Offset _tiltOffset = Offset.zero;
  Offset _startOffset = Offset.zero;

  @override
  void initState() {
    super.initState();
    _resetController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
    )..addListener(() {
        final t = MotionSprings.easeOutExpo.transform(_resetController.value);
        setState(() {
          _tiltOffset = Offset.lerp(_startOffset, Offset.zero, t) ?? Offset.zero;
        });
      });
  }

  @override
  void dispose() {
    _resetController.dispose();
    super.dispose();
  }

  void _updateFromDelta(Offset delta, Size size) {
    if (MediaQuery.disableAnimationsOf(context) || size.isEmpty) return;
    _resetController.stop();
    final nx = (_tiltOffset.dx + (delta.dx / size.width) * 2.0).clamp(-1.0, 1.0);
    final ny = (_tiltOffset.dy + (delta.dy / size.height) * 2.0).clamp(-1.0, 1.0);
    setState(() => _tiltOffset = Offset(nx, ny));
  }

  void _springBack() {
    if (_tiltOffset == Offset.zero) return;
    _startOffset = _tiltOffset;
    unawaited(_resetController.forward(from: 0));
  }

  @override
  Widget build(BuildContext context) {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    if (disableAnimations) return widget.child;

    final rotX = -_tiltOffset.dy * widget.maxTiltRadians;
    final rotY = _tiltOffset.dx * widget.maxTiltRadians;
    final transform = Matrix4.identity()
      ..setEntry(3, 2, 0.0012)
      ..rotateX(rotX)
      ..rotateY(rotY);

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerMove: (e) {
        final box = context.findRenderObject() as RenderBox?;
        if (box != null && box.hasSize) {
          _updateFromDelta(e.delta, box.size);
        }
      },
      onPointerUp: (_) => _springBack(),
      onPointerCancel: (_) => _springBack(),
      child: Transform(
        alignment: Alignment.center,
        transform: transform,
        child: widget.child,
      ),
    );
  }
}

/// Subtly attracts pointer-hovered controls (`<= maxPull` px) toward the cursor
/// and springs back smoothly on pointer exit ("Magnetic buttons").
class MagneticButton extends StatefulWidget {
  final Widget child;
  final double maxPull;

  const MagneticButton({
    super.key,
    required this.child,
    this.maxPull = 4.0,
  });

  @override
  State<MagneticButton> createState() => _MagneticButtonState();
}

class _MagneticButtonState extends State<MagneticButton> {
  Offset _pull = Offset.zero;

  void _onHover(PointerEvent event) {
    if (MediaQuery.disableAnimationsOf(context)) return;
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final center = box.size.center(Offset.zero);
    final rel = event.localPosition - center;
    final nx = (rel.dx / (box.size.width * 0.5)).clamp(-1.0, 1.0);
    final ny = (rel.dy / (box.size.height * 0.5)).clamp(-1.0, 1.0);
    setState(
      () => _pull = Offset(nx * widget.maxPull, ny * widget.maxPull),
    );
  }

  @override
  Widget build(BuildContext context) {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    return MouseRegion(
      onHover: _onHover,
      onExit: (_) {
        if (_pull != Offset.zero) setState(() => _pull = Offset.zero);
      },
      child: AnimatedContainer(
        duration: disableAnimations
            ? Duration.zero
            : const Duration(milliseconds: 170),
        curve: MotionSprings.easeOutExpo,
        transform: Matrix4.translationValues(_pull.dx, _pull.dy, 0),
        child: widget.child,
      ),
    );
  }
}

/// Adds a subtle radial glow that tracks hover/pointer movement across dark
/// Obsidian surfaces ("Mouse spotlight").
class MouseSpotlightSurface extends StatefulWidget {
  final Widget child;
  final Color glowColor;
  final BorderRadius borderRadius;

  const MouseSpotlightSurface({
    super.key,
    required this.child,
    this.glowColor = const Color(0xFF3B82F6),
    this.borderRadius = BorderRadius.zero,
  });

  @override
  State<MouseSpotlightSurface> createState() => _MouseSpotlightSurfaceState();
}

class _MouseSpotlightSurfaceState extends State<MouseSpotlightSurface> {
  Alignment? _spotAlignment;

  void _updateSpot(Offset localPosition) {
    if (MediaQuery.disableAnimationsOf(context)) return;
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final dx = ((localPosition.dx / box.size.width) * 2.0 - 1.0).clamp(-1.0, 1.0);
    final dy =
        ((localPosition.dy / box.size.height) * 2.0 - 1.0).clamp(-1.0, 1.0);
    setState(() => _spotAlignment = Alignment(dx, dy));
  }

  @override
  Widget build(BuildContext context) {
    final spot = _spotAlignment;
    return MouseRegion(
      onHover: (e) => _updateSpot(e.localPosition),
      onExit: (_) {
        if (_spotAlignment != null) setState(() => _spotAlignment = null);
      },
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          widget.child,
          if (spot != null)
            Positioned.fill(
              child: IgnorePointer(
                child: ClipRRect(
                  borderRadius: widget.borderRadius,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: spot,
                        radius: 0.75,
                        colors: [
                          widget.glowColor.withValues(alpha: 0.16),
                          Colors.transparent,
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Interactive Bookmark / Favorite button with an organic liquid wave fill and
/// pulse confirmation ring ("Liquid heart", "Pulse to confirm").
class LiquidHeartButton extends StatefulWidget {
  final bool selected;
  final ValueChanged<bool> onChanged;
  final String semanticLabel;

  const LiquidHeartButton({
    super.key,
    required this.selected,
    required this.onChanged,
    this.semanticLabel = 'Mark important',
  });

  @override
  State<LiquidHeartButton> createState() => _LiquidHeartButtonState();
}

class _LiquidHeartButtonState extends State<LiquidHeartButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 360),
      value: widget.selected ? 1.0 : 0.0,
    );
  }

  @override
  void didUpdateWidget(covariant LiquidHeartButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selected != widget.selected) {
      if (MediaQuery.disableAnimationsOf(context)) {
        _controller.value = widget.selected ? 1.0 : 0.0;
      } else if (widget.selected) {
        unawaited(_controller.forward());
      } else {
        unawaited(_controller.reverse());
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const activeColor = Color(0xFFE11D48);
    final inactiveColor = Theme.of(context).colorScheme.onSurfaceVariant;

    return Tooltip(
      message: widget.semanticLabel,
      child: Semantics(
        button: true,
        toggled: widget.selected,
        label: widget.semanticLabel,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            unawaited(
              widget.selected
                  ? HapticFeedback.selectionClick()
                  : HapticFeedback.lightImpact(),
            );
            widget.onChanged(!widget.selected);
          },
          child: SizedBox(
            width: 48,
            height: 48,
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, _) {
                final v = _controller.value;
                final pulseScale = 1.0 + (0.18 * math.sin(v * math.pi));
                return Transform.scale(
                  scale: pulseScale,
                  child: Center(
                    child: SizedBox(
                      width: 24,
                      height: 24,
                      child: CustomPaint(
                        painter: _LiquidHeartPainter(
                          fillLevel: v,
                          strokeColor:
                              widget.selected ? activeColor : inactiveColor,
                          fillColor: activeColor,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _LiquidHeartPainter extends CustomPainter {
  final double fillLevel;
  final Color strokeColor;
  final Color fillColor;

  const _LiquidHeartPainter({
    required this.fillLevel,
    required this.strokeColor,
    required this.fillColor,
  });

  Path _heartPath(Size s) {
    final w = s.width;
    final h = s.height;
    return Path()
      ..moveTo(w * 0.5, h * 0.86)
      ..cubicTo(w * 0.14, h * 0.62, w * 0.04, h * 0.34, w * 0.24, h * 0.18)
      ..cubicTo(w * 0.38, h * 0.08, w * 0.49, h * 0.18, w * 0.5, h * 0.28)
      ..cubicTo(w * 0.51, h * 0.18, w * 0.62, h * 0.08, w * 0.76, h * 0.18)
      ..cubicTo(w * 0.96, h * 0.34, w * 0.86, h * 0.62, w * 0.5, h * 0.86)
      ..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final heart = _heartPath(size);

    if (fillLevel > 0.01) {
      canvas.save();
      canvas.clipPath(heart);
      final topY = size.height * (1.0 - fillLevel);
      final waveAmp = (1.0 - fillLevel) * 2.8;
      final wave = Path()..moveTo(0, size.height);
      for (double x = 0; x <= size.width; x += 2) {
        final y = topY +
            math.sin((x / size.width) * 2 * math.pi + fillLevel * 4) * waveAmp;
        wave.lineTo(x, y);
      }
      wave
        ..lineTo(size.width, size.height)
        ..close();
      canvas.drawPath(wave, Paint()..color = fillColor);
      canvas.restore();
    }

    canvas.drawPath(
      heart,
      Paint()
        ..color = strokeColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.9
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(covariant _LiquidHeartPainter oldDelegate) =>
      oldDelegate.fillLevel != fillLevel ||
      oldDelegate.strokeColor != strokeColor;
}

/// Hanging-punctuation quotation block that pulls opening `“` outside the left
/// margin cleanly ("Hang the quotes").
class HangingQuoteText extends StatelessWidget {
  final String text;
  final TextStyle? style;
  final Color? quoteColor;
  final int? maxLines;

  const HangingQuoteText({
    super.key,
    required this.text,
    this.style,
    this.quoteColor,
    this.maxLines,
  });

  @override
  Widget build(BuildContext context) {
    final cleaned = text.replaceAll(RegExp(r'^["“]+|["”]+$'), '').trim();
    final effectiveStyle = style ?? DefaultTextStyle.of(context).style;
    final markColor = quoteColor ?? effectiveStyle.color ?? const Color(0xFF2563EB);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Transform.translate(
          offset: const Offset(-2, -1),
          child: ExcludeSemantics(
            child: Text(
              '“',
              style: effectiveStyle.copyWith(
                color: markColor,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ),
        const SizedBox(width: 2),
        Expanded(
          child: Text(
            '$cleaned”',
            maxLines: maxLines,
            overflow: maxLines != null ? TextOverflow.ellipsis : null,
            style: effectiveStyle,
          ),
        ),
      ],
    );
  }
}

/// Directional shared-axis switcher sliding left when `orderIndex` increases and
/// right when `orderIndex` decreases ("Slide direction", "Ease in-out for moves").
class DirectionalSlideSwitcher extends StatefulWidget {
  final int orderIndex;
  final Widget child;
  final Duration duration;

  const DirectionalSlideSwitcher({
    super.key,
    required this.orderIndex,
    required this.child,
    this.duration = const Duration(milliseconds: 240),
  });

  @override
  State<DirectionalSlideSwitcher> createState() =>
      _DirectionalSlideSwitcherState();
}

class _DirectionalSlideSwitcherState extends State<DirectionalSlideSwitcher> {
  int _prevIndex = 0;
  double _direction = 1.0;

  @override
  void initState() {
    super.initState();
    _prevIndex = widget.orderIndex;
  }

  @override
  void didUpdateWidget(covariant DirectionalSlideSwitcher oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.orderIndex != _prevIndex) {
      _direction = widget.orderIndex > _prevIndex ? 1.0 : -1.0;
      _prevIndex = widget.orderIndex;
    }
  }

  @override
  Widget build(BuildContext context) {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    return AnimatedSwitcher(
      duration: disableAnimations ? Duration.zero : widget.duration,
      reverseDuration:
          disableAnimations ? Duration.zero : const Duration(milliseconds: 170),
      switchInCurve: Curves.easeInOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) {
        if (disableAnimations) return child;
        final offset = Tween<Offset>(
          begin: Offset(0.06 * _direction, 0),
          end: Offset.zero,
        ).animate(animation);
        return FadeTransition(
          opacity: animation,
          child: SlideTransition(position: offset, child: child),
        );
      },
      child: widget.child,
    );
  }
}

/// Smoothly collapses row height to zero before removal ("Delete collapse").
class DeleteCollapseRow extends StatelessWidget {
  final bool collapsed;
  final Widget child;

  const DeleteCollapseRow({
    super.key,
    required this.collapsed,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    if (disableAnimations) {
      return collapsed ? const SizedBox.shrink() : child;
    }

    return AnimatedSize(
      duration: const Duration(milliseconds: 200),
      reverseDuration: const Duration(milliseconds: 220),
      curve: MotionSprings.easeOutExpo,
      alignment: Alignment.topCenter,
      child: collapsed
          ? const SizedBox(width: double.infinity, height: 0)
          : child,
    );
  }
}

/// Single notification entry managed by [MonetraToastStack].
class MonetraToastEntry {
  final String id;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final Duration duration;

  const MonetraToastEntry({
    required this.id,
    required this.message,
    this.actionLabel,
    this.onAction,
    this.duration = const Duration(seconds: 4),
  });
}

/// Cascading floating toast stack with depleting countdown bar & Animated Undo
/// action ("Toast stack", "Animated undo").
class MonetraToastStack {
  MonetraToastStack._();

  static final ValueNotifier<List<MonetraToastEntry>> _entries =
      ValueNotifier<List<MonetraToastEntry>>([]);
  static OverlayEntry? _overlayEntry;

  static void show(
    BuildContext context, {
    required String message,
    String? actionLabel,
    VoidCallback? onAction,
    Duration duration = const Duration(seconds: 4),
  }) {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;

    final id = 'toast_${DateTime.now().microsecondsSinceEpoch}';
    final entry = MonetraToastEntry(
      id: id,
      message: message,
      actionLabel: actionLabel,
      onAction: onAction,
      duration: duration,
    );

    final next = <MonetraToastEntry>[..._entries.value, entry];
    if (next.length > 3) {
      next.removeAt(0);
    }
    _entries.value = next;

    if (_overlayEntry == null || !_overlayEntry!.mounted) {
      _overlayEntry = OverlayEntry(
        builder: (_) => _MonetraToastOverlay(entries: _entries),
      );
      overlay.insert(_overlayEntry!);
    }
  }

  static void dismiss(String id) {
    final updated = _entries.value.where((e) => e.id != id).toList();
    _entries.value = updated;
    if (updated.isEmpty && _overlayEntry != null && _overlayEntry!.mounted) {
      _overlayEntry!.remove();
      _overlayEntry = null;
    }
  }

  static void dismissAll() {
    _entries.value = const [];
    if (_overlayEntry != null && _overlayEntry!.mounted) {
      _overlayEntry!.remove();
      _overlayEntry = null;
    }
  }
}

class _MonetraToastOverlay extends StatelessWidget {
  final ValueNotifier<List<MonetraToastEntry>> entries;

  const _MonetraToastOverlay({required this.entries});

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: 16,
      right: 16,
      bottom: 86,
      child: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: ValueListenableBuilder<List<MonetraToastEntry>>(
              valueListenable: entries,
              builder: (context, list, _) {
                if (list.isEmpty) return const SizedBox.shrink();
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: list.map((item) {
                    return _MonetraToastTile(
                      key: ValueKey(item.id),
                      entry: item,
                    );
                  }).toList(),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _MonetraToastTile extends StatefulWidget {
  final MonetraToastEntry entry;

  const _MonetraToastTile({super.key, required this.entry});

  @override
  State<_MonetraToastTile> createState() => _MonetraToastTileState();
}

class _MonetraToastTileState extends State<_MonetraToastTile>
    with SingleTickerProviderStateMixin {
  late final AnimationController _countdownController;

  @override
  void initState() {
    super.initState();
    _countdownController = AnimationController(
      vsync: this,
      duration: widget.entry.duration,
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          MonetraToastStack.dismiss(widget.entry.id);
        }
      });
    unawaited(_countdownController.forward());
  }

  @override
  void dispose() {
    _countdownController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.entry;
    return Dismissible(
      key: ValueKey('toast_dismiss_${item.id}'),
      direction: DismissDirection.horizontal,
      onDismissed: (_) => MonetraToastStack.dismiss(item.id),
      child: Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Material(
          color: const Color(0xFF0D0E12),
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          elevation: 8,
          shadowColor: const Color(0xFF2563EB).withValues(alpha: 0.28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        item.message,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (item.actionLabel != null && item.onAction != null) ...[
                      const SizedBox(width: 8),
                      TextButton(
                        onPressed: () {
                          unawaited(HapticFeedback.selectionClick());
                          MonetraToastStack.dismiss(item.id);
                          item.onAction!();
                        },
                        style: TextButton.styleFrom(
                          foregroundColor: const Color(0xFF93C5FD),
                          minimumSize: const Size(56, 48),
                        ),
                        child: Text(
                          item.actionLabel!,
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              AnimatedBuilder(
                animation: _countdownController,
                builder: (context, _) {
                  return LinearProgressIndicator(
                    value: (1.0 - _countdownController.value).clamp(0.0, 1.0),
                    minHeight: 2.5,
                    backgroundColor: const Color(0xFF1E222E),
                    valueColor: const AlwaysStoppedAnimation<Color>(
                      Color(0xFF3B82F6),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Reveals Light <-> Dark theme switches via an expanding circular mask wipe
/// ("Dark mode wipe", "Reveal with masks").
class DarkModeWipeHost extends StatefulWidget {
  final ThemeMode themeMode;
  final Widget child;

  const DarkModeWipeHost({
    super.key,
    required this.themeMode,
    required this.child,
  });

  @override
  State<DarkModeWipeHost> createState() => _DarkModeWipeHostState();
}

class _DarkModeWipeHostState extends State<DarkModeWipeHost>
    with SingleTickerProviderStateMixin {
  late final AnimationController _wipeController;
  ThemeMode? _previousMode;

  @override
  void initState() {
    super.initState();
    _previousMode = widget.themeMode;
    _wipeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 340),
      value: 1.0,
    );
  }

  @override
  void didUpdateWidget(covariant DarkModeWipeHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.themeMode != widget.themeMode) {
      _previousMode = oldWidget.themeMode;
      if (MediaQuery.disableAnimationsOf(context)) {
        _wipeController.value = 1.0;
      } else {
        unawaited(_wipeController.forward(from: 0));
      }
    }
  }

  @override
  void dispose() {
    _wipeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context) ||
        _wipeController.isCompleted) {
      return widget.child;
    }

    final goingDark = widget.themeMode == ThemeMode.dark;
    final backdropColor =
        goingDark ? const Color(0xFFFFFFFF) : const Color(0xFF0D0E12);

    return Directionality(
      textDirection: TextDirection.ltr,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(
            color: _previousMode == null ? Colors.transparent : backdropColor,
          ),
          AnimatedBuilder(
            animation: _wipeController,
            builder: (context, child) {
              final progress = MotionSprings.easeOutExpo.transform(
                _wipeController.value,
              );
              return ClipPath(
                clipper: _CircularWipeClipper(progress: progress),
                child: child,
              );
            },
            child: widget.child,
          ),
        ],
      ),
    );
  }
}

class _CircularWipeClipper extends CustomClipper<Path> {
  final double progress;

  const _CircularWipeClipper({required this.progress});

  @override
  Path getClip(Size size) {
    if (progress >= 0.999) {
      return Path()..addRect(Offset.zero & size);
    }
    final maxRadius = math.sqrt(size.width * size.width + size.height * size.height);
    final origin = Offset(size.width * 0.85, size.height * 0.14);
    return Path()
      ..addOval(
        Rect.fromCircle(
          center: origin,
          radius: maxRadius * progress.clamp(0.05, 1.0),
        ),
      );
  }

  @override
  bool shouldReclip(covariant _CircularWipeClipper oldClipper) =>
      oldClipper.progress != progress;
}
