import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/budget_models.dart';
import '../services/voice_assistant_service.dart';
import '../theme/app_theme.dart';
import '../utils/money_utils.dart';
import 'motion_primitives.dart';

/// Semantic pose variations for our 3D Bunny Mascot across every Monetra screen.
enum BunnyMascotPose {
  hero(
    assetPath: 'assets/images/mascot/bunny_hero.jpg',
    isDarkBackdrop: false,
    semanticsLabel: '3D Bunny mascot smiling warmly',
  ),
  voiceGuide(
    assetPath: 'assets/images/mascot/bunny_voice_guide.jpg',
    isDarkBackdrop: false,
    semanticsLabel: '3D Bunny mascot wearing a headset and guiding by voice',
  ),
  handleBadge(
    assetPath: 'assets/images/mascot/bunny_handle_badge.jpg',
    isDarkBackdrop: false,
    semanticsLabel: '3D Bunny mascot holding an at-handle badge',
  ),
  calendar(
    assetPath: 'assets/images/mascot/bunny_calendar.jpg',
    isDarkBackdrop: false,
    semanticsLabel: '3D Bunny mascot with calendar tile giving a thumbs up',
  ),
  proVip(
    assetPath: 'assets/images/mascot/bunny_pro_vip.jpg',
    isDarkBackdrop: true,
    semanticsLabel: '3D Bunny mascot wearing a crown and holding a Pro pass',
  );

  final String assetPath;
  final bool isDarkBackdrop;
  final String semanticsLabel;

  const BunnyMascotPose({
    required this.assetPath,
    required this.isDarkBackdrop,
    required this.semanticsLabel,
  });
}

/// Clean studio-grounded 3D Bunny Mascot stage with one-shot spring entrance,
/// tap acknowledgement, and zero tacky gradient glow clutter.
class BunnyMascotStage extends StatefulWidget {
  final BunnyMascotPose pose;
  final double size;
  final BorderRadiusGeometry? borderRadius;
  final bool circular;
  final VoiceAssistantService? voice;
  final bool activeSpeaking;
  final VoidCallback? onTap;

  const BunnyMascotStage({
    super.key,
    required this.pose,
    this.size = 132,
    this.borderRadius,
    this.circular = false,
    this.voice,
    this.activeSpeaking = false,
    this.onTap,
  });

  @override
  State<BunnyMascotStage> createState() => _BunnyMascotStageState();
}

class _BunnyMascotStageState extends State<BunnyMascotStage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _entrance;
  bool _played = false;

  @override
  void initState() {
    super.initState();
    _entrance = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_played) return;
    _played = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _entrance.value = 1.0;
    } else {
      _entrance.forward();
    }
  }

  @override
  void dispose() {
    _entrance.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final voice = widget.voice;
    if (voice == null) {
      return _portrait(context, widget.pose, widget.activeSpeaking);
    }
    return ListenableBuilder(
      listenable: Listenable.merge([voice.style, voice.isSpeaking]),
      builder: (context, _) => _portrait(context, switch (voice.style.value) {
        BunnyStyle.automatic => widget.pose,
        BunnyStyle.classic => BunnyMascotPose.hero,
        BunnyStyle.headset => BunnyMascotPose.voiceGuide,
        BunnyStyle.crown => BunnyMascotPose.proVip,
      }, voice.isSpeaking.value),
    );
  }

  Widget _portrait(BuildContext context, BunnyMascotPose pose, bool speaking) {
    final tokens = AppTheme.tokensOf(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final borderRadius = widget.borderRadius ?? BorderRadius.circular(24);
    final frameBg = switch (pose) {
      BunnyMascotPose.hero => const Color(0xFFDADBE2),
      BunnyMascotPose.proVip => tokens.obsidian,
      _ => Colors.white,
    };

    final image = Image.asset(
      pose.assetPath,
      width: widget.size,
      height: widget.size,
      // Preserve the ears and chin of the taller portrait.
      fit: pose == BunnyMascotPose.hero ? BoxFit.contain : BoxFit.cover,
      semanticLabel: pose.semanticsLabel,
      errorBuilder: (context, error, stack) => Container(
        width: widget.size,
        height: widget.size,
        color: frameBg,
        alignment: Alignment.center,
        child: Icon(
          Icons.pets_rounded,
          size: widget.size * 0.42,
          color: tokens.cobalt,
        ),
      ),
    );

    final framed = AnimatedContainer(
      duration: disableAnimations
          ? Duration.zero
          : const Duration(milliseconds: 220),
      width: widget.size,
      height: widget.size,
      decoration: BoxDecoration(
        color: frameBg,
        shape: widget.circular ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: widget.circular ? null : borderRadius,
        border: Border.all(
          color: speaking ? tokens.cobalt : tokens.hairline,
          width: speaking ? 2.0 : 1.0,
        ),
      ),
      child: widget.circular
          ? ClipOval(child: image)
          : ClipRRect(borderRadius: borderRadius, child: image),
    );

    final entered = disableAnimations
        ? framed
        : AnimatedBuilder(
            animation: _entrance,
            builder: (context, child) {
              final t = MotionSprings.easeOutExpo.transform(_entrance.value);
              return Opacity(
                opacity: t.clamp(0.0, 1.0),
                child: Transform.translate(
                  offset: Offset(0, 10 * (1.0 - t)),
                  child: Transform.scale(
                    scale: 0.94 + (0.06 * t),
                    child: child,
                  ),
                ),
              );
            },
            child: framed,
          );

    if (widget.onTap == null) return entered;
    return Semantics(
      button: true,
      excludeSemantics: true,
      label: pose.semanticsLabel,
      onTap: widget.onTap,
      child: SpringTapScale(
        pressedScale: 0.95,
        onTap: widget.onTap,
        child: entered,
      ),
    );
  }
}

/// Interactive Bunny Coach speech bubble connected to [VoiceAssistantService],
/// offering live equalizer feedback, Speak/Replay, and Mute controls.
class BunnyVoiceBanner extends StatelessWidget {
  static final ValueNotifier<bool> _idleBool = ValueNotifier<bool>(false);

  final VoiceAssistantService? voiceService;
  final String message;
  final BunnyMascotPose pose;
  final bool darkSurface;
  final bool customizable;
  final String? actionLabel;
  final VoidCallback? onAction;

  const BunnyVoiceBanner({
    super.key,
    required this.message,
    this.voiceService,
    this.pose = BunnyMascotPose.voiceGuide,
    this.darkSurface = false,
    this.customizable = false,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = AppTheme.tokensOf(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = darkSurface ? tokens.obsidianSurface : tokens.surface;
    final fg = darkSurface ? Colors.white : tokens.textPrimary;
    final subFg = darkSurface ? const Color(0xFFA8B0C2) : tokens.textSecondary;
    final border = darkSurface ? const Color(0xFF282D3B) : tokens.hairline;
    final cobaltInk = darkSurface || isDark
        ? const Color(0xFFDBEAFE)
        : tokens.cobalt;

    final ValueListenable<bool> speakingListenable =
        voiceService?.isSpeaking ?? _idleBool;
    final ValueListenable<bool> mutedListenable =
        voiceService?.isMuted ?? _idleBool;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          ValueListenableBuilder<bool>(
            valueListenable: speakingListenable,
            builder: (context, isSpeaking, _) {
              return BunnyMascotStage(
                voice: voiceService,
                pose: pose,
                size: 56,
                circular: true,
                activeSpeaking: isSpeaking,
                onTap: voiceService == null
                    ? null
                    : () => voiceService!.speak(message),
              );
            },
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  message,
                  style: TextStyle(
                    color: fg,
                    fontSize: 13.5,
                    height: 1.38,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (customizable && voiceService != null)
                      BunnySettingsButton(voice: voiceService!),
                    if (voiceService != null) ...[
                      ValueListenableBuilder<bool>(
                        valueListenable: speakingListenable,
                        builder: (context, speaking, _) {
                          return InkWell(
                            borderRadius: BorderRadius.circular(999),
                            onTap: () {
                              if (speaking) {
                                voiceService!.stopSpeaking();
                              } else {
                                voiceService!.speak(message);
                              }
                            },
                            child: Container(
                              constraints: const BoxConstraints(
                                minWidth: 48,
                                minHeight: 48,
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: darkSurface
                                    ? tokens.obsidianPill
                                    : tokens.cobaltTint,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  VoiceEqualizerBars(
                                    active: speaking,
                                    color: darkSurface
                                        ? tokens.cobaltLight
                                        : cobaltInk,
                                    height: 14,
                                    barCount: 4,
                                  ),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      speaking ? 'Listening...' : 'Speak',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: darkSurface
                                            ? Colors.white
                                            : cobaltInk,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                      ValueListenableBuilder<bool>(
                        valueListenable: mutedListenable,
                        builder: (context, muted, _) {
                          return InkWell(
                            borderRadius: BorderRadius.circular(999),
                            onTap: () => voiceService!.toggleMute(),
                            child: Container(
                              constraints: const BoxConstraints(
                                minWidth: 48,
                                minHeight: 48,
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(color: border),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    muted
                                        ? Icons.volume_off_rounded
                                        : Icons.volume_up_rounded,
                                    size: 16,
                                    color: subFg,
                                  ),
                                  const SizedBox(width: 5),
                                  Flexible(
                                    child: Text(
                                      muted ? 'Muted' : 'Voice on',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: subFg,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                    if (actionLabel != null && onAction != null)
                      TextButton(
                        onPressed: onAction,
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          minimumSize: const Size(48, 48),
                        ),
                        child: Text(actionLabel!),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Crisp Electric Cobalt brand icon matching the Monetra header square mark.
class MonetraLogoMark extends StatelessWidget {
  final double size;
  final Object? heroTag;

  const MonetraLogoMark({super.key, this.size = 34, this.heroTag});

  @override
  Widget build(BuildContext context) {
    final mark = Semantics(
      label: 'Monetra',
      child: ClipRRect(
        borderRadius: BorderRadius.circular(size * 0.28),
        child: Image.asset(
          'assets/images/brand_logo.png',
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: <Color>[Color(0xFF4F8BFF), Color(0xFF2563EB)],
              ),
              borderRadius: BorderRadius.circular(size * 0.28),
            ),
            alignment: Alignment.center,
            child: Icon(
              Icons.auto_graph_rounded,
              color: Colors.white,
              size: size * 0.56,
            ),
          ),
        ),
      ),
    );
    if (heroTag == null) return mark;
    return Hero(
      tag: heroTag!,
      createRectTween: monetraArcRectTween,
      child: mark,
    );
  }
}

/// Signature 48dp circular tonal header action button matching Monetra screens,
/// crossfading icons smoothly through an `ImageFilter.blur` envelope.
class MonetraHeaderIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool highlighted;

  const MonetraHeaderIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    this.onPressed,
    this.highlighted = false,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = AppTheme.tokensOf(context);
    final bg = highlighted ? tokens.cobaltTint : tokens.surfaceSubtle;
    final fg = highlighted ? tokens.cobalt : tokens.textPrimary;

    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        child: MagneticButton(
          maxPull: 3.0,
          child: SpringTapScale(
            pressedScale: 0.92,
            onTap: onPressed,
            child: Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: bg,
                shape: BoxShape.circle,
                border: Border.all(
                  color: highlighted
                      ? tokens.cobalt.withValues(alpha: 0.35)
                      : tokens.hairline,
                ),
              ),
              alignment: Alignment.center,
              child: BlurIconCrossfade(
                child: Icon(icon, key: ValueKey(icon), size: 21, color: fg),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Monetra horizontal segmented selector with continuous gliding indicator
/// and toggle squash feedback (`Personal | Split`, `Upcoming | All`).
class MonetraPillSegment<T> extends StatelessWidget {
  final T value;
  final List<({T value, String label})> options;
  final ValueChanged<T> onChanged;

  const MonetraPillSegment({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    if (options.isEmpty) return const SizedBox.shrink();
    final tokens = AppTheme.tokensOf(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final selectedIndex = math.max(
      0,
      options.indexWhere((opt) => opt.value == value),
    );

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: tokens.surfaceSubtle,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: tokens.hairline),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final hasBoundedWidth =
              constraints.hasBoundedWidth &&
              constraints.maxWidth < double.infinity;

          if (!hasBoundedWidth) {
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: options.map((opt) {
                final selected = opt.value == value;
                return _buildSegmentButton(
                  opt: opt,
                  selected: selected,
                  tokens: tokens,
                  isDark: isDark,
                  disableAnimations: disableAnimations,
                  showStaticPill: true,
                );
              }).toList(),
            );
          }

          final count = options.length;
          final itemWidth = constraints.maxWidth / count;

          return Stack(
            children: [
              AnimatedPositioned(
                duration: disableAnimations
                    ? Duration.zero
                    : const Duration(milliseconds: 230),
                curve: MotionSprings.easeOutExpo,
                left: selectedIndex * itemWidth,
                top: 0,
                bottom: 0,
                width: itemWidth,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: isDark ? tokens.obsidianPill : tokens.surface,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: tokens.hairline.withValues(alpha: 0.75),
                    ),
                  ),
                ),
              ),
              Row(
                children: options.map((opt) {
                  final selected = opt.value == value;
                  return Expanded(
                    child: _buildSegmentButton(
                      opt: opt,
                      selected: selected,
                      tokens: tokens,
                      isDark: isDark,
                      disableAnimations: disableAnimations,
                      showStaticPill: false,
                    ),
                  );
                }).toList(),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildSegmentButton({
    required ({T value, String label}) opt,
    required bool selected,
    required MonetraColors tokens,
    required bool isDark,
    required bool disableAnimations,
    required bool showStaticPill,
  }) {
    return Semantics(
      button: true,
      selected: selected,
      label: opt.label,
      child: SquashStretchTap(
        onTap: () {
          if (!selected) {
            HapticFeedback.selectionClick();
            onChanged(opt.value);
          }
        },
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: showStaticPill && selected
              ? BoxDecoration(
                  color: isDark ? tokens.obsidianPill : tokens.surface,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: tokens.hairline.withValues(alpha: 0.7),
                  ),
                )
              : null,
          alignment: Alignment.center,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              opt.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: selected ? tokens.textPrimary : tokens.textSecondary,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                fontSize: 13.5,
                letterSpacing: -0.15,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// High-contrast `#0D0E12` obsidian shelf hosting horizontal quick-action pills.
class MonetraObsidianShelf extends StatelessWidget {
  final List<({IconData icon, String label, VoidCallback onTap, bool accent})>
  actions;
  final List<GlobalKey?>? itemKeys;

  const MonetraObsidianShelf({super.key, required this.actions, this.itemKeys});

  @override
  Widget build(BuildContext context) {
    final tokens = AppTheme.tokensOf(context);
    final useWrap =
        actions.length <= 3 &&
        MediaQuery.textScalerOf(context).scale(13.5) <= 22;

    Widget buildPill(
      ({IconData icon, String label, VoidCallback onTap, bool accent}) item,
      GlobalKey? itemKey,
    ) {
      return KeyedSubtree(
        key: itemKey,
        child: MagneticButton(
          maxPull: 3.0,
          child: SpringTapScale(
            pressedScale: 0.95,
            onTap: () {
              HapticFeedback.lightImpact();
              item.onTap();
            },
            child: Container(
              constraints: const BoxConstraints(minHeight: 48),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: item.accent ? tokens.cobalt : tokens.obsidianPill,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: item.accent
                      ? tokens.cobaltLight.withValues(alpha: 0.45)
                      : const Color(0xFF2D3343),
                ),
                boxShadow: item.accent
                    ? [
                        BoxShadow(
                          color: tokens.cobalt.withValues(alpha: 0.28),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ]
                    : null,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(item.icon, size: 17, color: Colors.white),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      item.label,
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
        ),
      );
    }

    GlobalKey? keyAt(int index) =>
        itemKeys != null && index < itemKeys!.length ? itemKeys![index] : null;

    return MouseSpotlightSurface(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
        decoration: BoxDecoration(
          color: tokens.obsidian,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        ),
        child: useWrap
            ? Row(
                children: List.generate(actions.length, (i) {
                  return Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(
                        right: i == actions.length - 1 ? 0 : 8,
                      ),
                      child: buildPill(actions[i], keyAt(i)),
                    ),
                  );
                }),
              )
            : SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: List.generate(actions.length, (i) {
                    return Padding(
                      padding: EdgeInsets.only(
                        right: i == actions.length - 1 ? 0 : 10,
                      ),
                      child: buildPill(actions[i], keyAt(i)),
                    );
                  }),
                ),
              ),
      ),
    );
  }
}

/// Pure-white elevated sheet resting cleanly on top of the obsidian shelf.
class MonetraElevatedSheet extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;

  const MonetraElevatedSheet({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(16, 12, 16, 16),
  });

  @override
  Widget build(BuildContext context) {
    final tokens = AppTheme.tokensOf(context);
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        border: Border(top: BorderSide(color: tokens.hairline, width: 1)),
      ),
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 36,
              height: 4,
              margin: const EdgeInsets.only(bottom: 14),
              decoration: BoxDecoration(
                color: tokens.hairline,
                borderRadius: BorderRadius.circular(99),
              ),
            ),
          ),
          child,
        ],
      ),
    );
  }
}

/// One bar point inside [MonetraBarChart].
class MonetraBarPoint {
  final String label;
  final int paise;
  final String? hint;

  const MonetraBarPoint({required this.label, required this.paise, this.hint});
}

/// Monetra signature vertical bar chart with rounded top caps, dashed horizontal
/// gridlines, subtle inactive bars, and a glowing Electric Cobalt selected bar.
class MonetraBarChart extends StatefulWidget {
  final List<MonetraBarPoint> points;
  final int selectedIndex;
  final ValueChanged<int> onSelect;
  final double height;

  const MonetraBarChart({
    super.key,
    required this.points,
    required this.selectedIndex,
    required this.onSelect,
    this.height = 172,
  });

  @override
  State<MonetraBarChart> createState() => _MonetraBarChartState();
}

class _MonetraBarChartState extends State<MonetraBarChart>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  List<double> _fromHeights = [];
  List<double> _toHeights = [];
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 360),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = true;
      _recomputeTargets(animate: !MediaQuery.disableAnimationsOf(context));
    }
  }

  @override
  void didUpdateWidget(covariant MonetraBarChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!listEquals(_heightsOf(oldWidget.points), _heightsOf(widget.points))) {
      _recomputeTargets(animate: !MediaQuery.disableAnimationsOf(context));
    }
  }

  List<int> _heightsOf(List<MonetraBarPoint> pts) =>
      pts.map((p) => p.paise).toList();

  void _recomputeTargets({required bool animate}) {
    final maxPaise = widget.points.fold<int>(
      1,
      (prev, e) => math.max(prev, e.paise),
    );
    final next = widget.points
        .map((e) => e.paise <= 0 ? 0.08 : (e.paise / maxPaise).clamp(0.14, 1.0))
        .toList();

    if (!animate || _toHeights.length != next.length) {
      _fromHeights = next;
      _toHeights = next;
      _controller.value = 1.0;
      return;
    }

    final t = MotionSprings.easeOutExpo.transform(_controller.value);
    _fromHeights = List<double>.generate(
      next.length,
      (i) => lerpDouble(_fromHeights[i], _toHeights[i], t) ?? next[i],
    );
    _toHeights = next;
    _controller.forward(from: 0.0);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.points.isEmpty) return const SizedBox.shrink();
    final tokens = AppTheme.tokensOf(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final clampedIndex = widget.selectedIndex.clamp(
      0,
      widget.points.length - 1,
    );

    return RepaintBoundary(
      child: SizedBox(
        height: widget.height,
        child: Stack(
          children: [
            // Horizontal dashed gridlines behind bars
            Positioned.fill(
              bottom: 26,
              child: CustomPaint(
                painter: _DashedGridPainter(
                  color: tokens.hairline.withValues(alpha: isDark ? 0.7 : 0.9),
                ),
              ),
            ),
            AnimatedBuilder(
              animation: _controller,
              builder: (context, _) {
                final t = MotionSprings.easeOutExpo.transform(
                  _controller.value,
                );
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: List.generate(widget.points.length, (i) {
                    final point = widget.points[i];
                    final selected = i == clampedIndex;
                    final fromF = i < _fromHeights.length
                        ? _fromHeights[i]
                        : 0.2;
                    final toF = i < _toHeights.length ? _toHeights[i] : 0.2;
                    final norm = (lerpDouble(fromF, toF, t) ?? toF).clamp(
                      0.08,
                      1.0,
                    );

                    return Expanded(
                      child: Semantics(
                        button: true,
                        selected: selected,
                        label:
                            '${point.label}, ${MoneyUtils.formatInr(point.paise)}',
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            HapticFeedback.selectionClick();
                            widget.onSelect(i);
                          },
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              Expanded(
                                child: Align(
                                  alignment: Alignment.bottomCenter,
                                  child: FractionallySizedBox(
                                    heightFactor: norm,
                                    widthFactor: 1.0,
                                    child: AnimatedContainer(
                                      duration:
                                          MediaQuery.disableAnimationsOf(
                                            context,
                                          )
                                          ? Duration.zero
                                          : const Duration(milliseconds: 220),
                                      margin: const EdgeInsets.symmetric(
                                        horizontal: 5,
                                      ),
                                      decoration: BoxDecoration(
                                        borderRadius:
                                            const BorderRadius.vertical(
                                              top: Radius.circular(12),
                                              bottom: Radius.circular(6),
                                            ),
                                        gradient: selected
                                            ? const LinearGradient(
                                                begin: Alignment.bottomCenter,
                                                end: Alignment.topCenter,
                                                colors: <Color>[
                                                  Color(0xFF1D4ED8),
                                                  Color(0xFF3B82F6),
                                                  Color(0xFF70A1FF),
                                                ],
                                              )
                                            : LinearGradient(
                                                begin: Alignment.bottomCenter,
                                                end: Alignment.topCenter,
                                                colors: isDark
                                                    ? <Color>[
                                                        const Color(0xFF171B26),
                                                        const Color(0xFF23293A),
                                                      ]
                                                    : <Color>[
                                                        const Color(0xFFF3F5FC),
                                                        const Color(0xFFE0E7FF),
                                                      ],
                                              ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                point.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTheme.tabular(
                                  TextStyle(
                                    fontSize: 12,
                                    fontWeight: selected
                                        ? FontWeight.w800
                                        : FontWeight.w500,
                                    color: selected
                                        ? tokens.textPrimary
                                        : tokens.textSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _DashedGridPainter extends CustomPainter {
  final Color color;

  const _DashedGridPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    const rows = 4;
    for (var i = 0; i < rows; i++) {
      final y = (size.height / (rows - 1)) * i;
      var x = 0.0;
      while (x < size.width) {
        canvas.drawLine(
          Offset(x, y),
          Offset(math.min(x + 4, size.width), y),
          paint,
        );
        x += 9;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedGridPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Interactive 7-day calendar strip matching Monetra Screen 3 (`M T W T F S S`)
/// with dark selected pill & activity indicator dots under each day.
class MonetraWeekCalendarStrip extends StatelessWidget {
  final DateTime selectedDay;
  final Map<int, List<Color>> dayDotColors;
  final ValueChanged<DateTime> onSelectDay;

  const MonetraWeekCalendarStrip({
    super.key,
    required this.selectedDay,
    required this.dayDotColors,
    required this.onSelectDay,
  });

  static const _weekdayLetters = <String>['M', 'T', 'W', 'T', 'F', 'S', 'S'];

  @override
  Widget build(BuildContext context) {
    final tokens = AppTheme.tokensOf(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    final normalizedSelected = DateTime(
      selectedDay.year,
      selectedDay.month,
      selectedDay.day,
    );
    final mondayOffset = (normalizedSelected.weekday - DateTime.monday) % 7;
    final weekStart = normalizedSelected.subtract(Duration(days: mondayOffset));

    return Row(
      children: List.generate(7, (i) {
        final day = weekStart.add(Duration(days: i));
        final isSelected =
            day.year == normalizedSelected.year &&
            day.month == normalizedSelected.month &&
            day.day == normalizedSelected.day;
        final dots = dayDotColors[day.day] ?? const <Color>[];
        final activeBg = isDark ? Colors.white : tokens.obsidian;
        final activeFg = isDark ? tokens.obsidian : Colors.white;

        return Expanded(
          child: Semantics(
            button: true,
            selected: isSelected,
            label:
                '${_weekdayLetters[i]} ${day.day}, ${dots.length} activities',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                HapticFeedback.selectionClick();
                onSelectDay(day);
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _weekdayLetters[i],
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: isSelected
                            ? FontWeight.w800
                            : FontWeight.w500,
                        color: isSelected
                            ? tokens.textPrimary
                            : tokens.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    AnimatedContainer(
                      duration: disableAnimations
                          ? Duration.zero
                          : const Duration(milliseconds: 200),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: isSelected ? activeBg : Colors.transparent,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '${day.day}',
                            style: AppTheme.tabular(
                              TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: isSelected
                                    ? activeFg
                                    : tokens.textPrimary,
                              ),
                            ),
                          ),
                          const SizedBox(height: 5),
                          Container(
                            width: 20,
                            height: 20,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: dots.isNotEmpty
                                  ? dots.first.withValues(alpha: 0.18)
                                  : Colors.transparent,
                              border: Border.all(
                                color: dots.isNotEmpty
                                    ? dots.first
                                    : (isSelected
                                          ? activeFg.withValues(alpha: 0.35)
                                          : tokens.hairline),
                                width: 1.3,
                              ),
                            ),
                            alignment: Alignment.center,
                            child: dots.isNotEmpty
                                ? Container(
                                    width: 7,
                                    height: 7,
                                    decoration: BoxDecoration(
                                      color: dots.first,
                                      shape: BoxShape.circle,
                                    ),
                                  )
                                : null,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      }),
    );
  }
}

/// Floating Monetra pill bottom navigation dock + right obsidian quick-menu button.
class MonetraFloatingBottomDock extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onSelectTab;
  final VoidCallback onQuickMenu;

  const MonetraFloatingBottomDock({
    super.key,
    required this.currentIndex,
    required this.onSelectTab,
    required this.onQuickMenu,
  });

  static const _tabs = <({IconData icon, String label})>[
    (icon: Icons.home_rounded, label: 'Home'),
    (icon: Icons.calendar_month_rounded, label: 'Splits'),
    (icon: Icons.auto_awesome_rounded, label: 'AI'),
    (icon: Icons.workspace_premium_rounded, label: 'Pro'),
  ];

  @override
  Widget build(BuildContext context) {
    final tokens = AppTheme.tokensOf(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
        child: Row(
          children: [
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(
                  color: tokens.surfaceSubtle,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: tokens.hairline),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(
                        alpha: isDark ? 0.36 : 0.08,
                      ),
                      blurRadius: 18,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: LayoutBuilder(
                  builder: (context, dockConstraints) {
                    // Continuous gliding pill track under tabs ("Gliding tab").
                    final activeFlexIndex = currentIndex.clamp(
                      0,
                      _tabs.length - 1,
                    );
                    final showLabel =
                        dockConstraints.maxWidth >= 48 * (_tabs.length + 1) &&
                        MediaQuery.textScalerOf(context).scale(13) <= 18;
                    final activeFlex = showLabel ? 2 : 1;
                    final unit =
                        dockConstraints.maxWidth /
                        (_tabs.length + activeFlex - 1);
                    final activeLeft = activeFlexIndex * unit;
                    final activeWidth = unit * activeFlex;

                    return Stack(
                      children: [
                        AnimatedPositioned(
                          duration: disableAnimations
                              ? Duration.zero
                              : const Duration(milliseconds: 230),
                          curve: MotionSprings.easeOutExpo,
                          left: activeLeft,
                          top: 0,
                          bottom: 0,
                          width: activeWidth,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: isDark
                                  ? tokens.obsidianPill
                                  : tokens.surface,
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                color: tokens.hairline.withValues(alpha: 0.85),
                              ),
                            ),
                          ),
                        ),
                        Row(
                          children: List.generate(_tabs.length, (i) {
                            final tab = _tabs[i];
                            final selected = i == currentIndex;
                            return Expanded(
                              flex: selected ? activeFlex : 1,
                              child: Semantics(
                                button: true,
                                selected: selected,
                                label: tab.label,
                                child: SquashStretchTap(
                                  onTap: () {
                                    HapticFeedback.selectionClick();
                                    onSelectTab(i);
                                  },
                                  child: Container(
                                    constraints: const BoxConstraints(
                                      minHeight: 48,
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 10,
                                    ),
                                    child: Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Icon(
                                          tab.icon,
                                          size: 20,
                                          color: selected
                                              ? tokens.cobalt
                                              : tokens.textSecondary,
                                        ),
                                        if (selected && showLabel) ...[
                                          const SizedBox(width: 6),
                                          Flexible(
                                            child: Text(
                                              tab.label,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: tokens.textPrimary,
                                                fontSize: 13,
                                                fontWeight: FontWeight.w700,
                                                letterSpacing: -0.15,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
            const SizedBox(width: 10),
            Semantics(
              button: true,
              label: 'Quick actions menu',
              child: Tooltip(
                message: 'Quick Actions Menu',
                child: MagneticButton(
                  maxPull: 4.0,
                  child: SpringTapScale(
                    pressedScale: 0.92,
                    onTap: () {
                      HapticFeedback.lightImpact();
                      onQuickMenu();
                    },
                    child: Container(
                      width: 56,
                      height: 56,
                      decoration: BoxDecoration(
                        color: isDark ? tokens.cobalt : tokens.obsidian,
                        borderRadius: BorderRadius.circular(18),
                        boxShadow: [
                          BoxShadow(
                            color: tokens.cobalt.withValues(alpha: 0.28),
                            blurRadius: 16,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      alignment: Alignment.center,
                      child: const Icon(
                        Icons.apps_rounded,
                        color: Colors.white,
                        size: 24,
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
  }
}

/// Crisp Monetra feature spotlight / Pro promotion strip (replaces Category review row
/// in Image 2 cleanly with zero "0% UPI" clutter).
class MonetraProSpotlightRow extends StatelessWidget {
  final String title;
  final String subtitle;
  final String badgeText;
  final VoidCallback onTap;
  final bool isProActive;

  const MonetraProSpotlightRow({
    super.key,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.badgeText = 'PRO',
    this.isProActive = false,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = AppTheme.tokensOf(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return SpringTapScale(
      pressedScale: 0.985,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: tokens.canvas,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: tokens.hairline),
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.asset(
                BunnyMascotPose.proVip.assetPath,
                width: 44,
                height: 44,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stack) => Container(
                  width: 44,
                  height: 44,
                  color: tokens.obsidian,
                  child: const Icon(
                    Icons.workspace_premium_rounded,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: tokens.textPrimary,
                            fontWeight: FontWeight.w700,
                            fontSize: 14.5,
                            letterSpacing: -0.2,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: isProActive
                              ? tokens.positiveBg
                              : tokens.cobaltTint,
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          isProActive ? 'ACTIVE' : badgeText,
                          style: TextStyle(
                            color: isProActive
                                ? tokens.positive
                                : (isDark
                                      ? const Color(0xFFDBEAFE)
                                      : tokens.cobalt),
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.3,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: tokens.textSecondary,
                      fontSize: 12.5,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(
              Icons.chevron_right_rounded,
              color: tokens.textSecondary,
              size: 20,
            ),
          ],
        ),
      ),
    );
  }
}

/// Forward-looking Safe-to-Spend Daily Pacing meter inspired by AboutMoney.
class MonetraDailyPacingCard extends StatelessWidget {
  final BudgetPacingSnapshot pacing;
  final VoidCallback onEditBudget;
  final VoidCallback? onOpenWrapped;

  const MonetraDailyPacingCard({
    super.key,
    required this.pacing,
    required this.onEditBudget,
    this.onOpenWrapped,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = AppTheme.tokensOf(context);
    final over = pacing.isOverPace || pacing.isOverBudget;
    final statusColor = over ? tokens.negative : tokens.positive;
    final statusBg = over ? tokens.negativeBg : tokens.positiveBg;

    final statusPill = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: statusBg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        over ? 'Over pace' : 'On track',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: statusColor,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tokens.canvas,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: tokens.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 6,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Safe to spend today',
                    style: TextStyle(
                      color: tokens.textSecondary,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      '${MoneyUtils.formatInr(pacing.safeDailyAllowancePaise)} / day',
                      style: AppTheme.tabular(
                        TextStyle(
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
              statusPill,
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: pacing.progressFraction,
              minHeight: 7,
              backgroundColor: tokens.surfaceSubtle,
              valueColor: AlwaysStoppedAnimation<Color>(
                over ? tokens.negative : tokens.cobalt,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              Text(
                '${MoneyUtils.formatInrCompact(pacing.spentThisMonthPaise)} of ${MoneyUtils.formatInrCompact(pacing.monthlyLimitPaise)} · ${pacing.remainingDaysInMonth}d left',
                style: AppTheme.tabular(
                  TextStyle(
                    color: tokens.textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              if (onOpenWrapped != null)
                TextButton(
                  onPressed: onOpenWrapped,
                  style: TextButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                  ),
                  child: const Text('Wrapped'),
                ),
              TextButton(
                onPressed: onEditBudget,
                style: TextButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                child: const Text('Set cap'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class BunnySettingsButton extends StatelessWidget {
  const BunnySettingsButton({super.key, required this.voice, this.color});
  final VoiceAssistantService voice;
  final Color? color;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Customize Bunny',
    color: color,
    icon: const Icon(Icons.tune_rounded),
    onPressed: () => showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: ListenableBuilder(
            listenable: Listenable.merge([
              voice.style,
              voice.pace,
              voice.isMuted,
            ]),
            builder: (context, _) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Customize Bunny',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    for (final option in const {
                      BunnyStyle.automatic: ('Auto', BunnyMascotPose.calendar),
                      BunnyStyle.classic: ('Classic', BunnyMascotPose.hero),
                      BunnyStyle.headset: (
                        'Headset',
                        BunnyMascotPose.voiceGuide,
                      ),
                      BunnyStyle.crown: ('Crown', BunnyMascotPose.proVip),
                    }.entries)
                      Semantics(
                        selected: voice.style.value == option.key,
                        button: true,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: () =>
                              voice.customize(option.key, voice.pace.value),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              BunnyMascotStage(
                                pose: option.value.$2,
                                size: 64,
                                circular: true,
                                activeSpeaking: voice.style.value == option.key,
                              ),
                              const SizedBox(height: 6),
                              Text(option.value.$1),
                              if (voice.style.value == option.key)
                                const Icon(Icons.check_rounded, size: 18),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                const Text('Auto changes Bunny’s look with each guide step.'),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Voice guidance'),
                  value: !voice.isMuted.value,
                  onChanged: (_) => voice.toggleMute(),
                ),
                Text(
                  'Speaking speed',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final speed in VoicePace.values)
                      ChoiceChip(
                        label: Text(switch (speed) {
                          VoicePace.relaxed => 'Slow',
                          VoicePace.normal => 'Normal',
                          VoicePace.brisk => 'Fast',
                        }),
                        selected: voice.pace.value == speed,
                        onSelected: (_) =>
                            voice.customize(voice.style.value, speed),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Done'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
