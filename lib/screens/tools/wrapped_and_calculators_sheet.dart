import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/budget_models.dart';
import '../../services/voice_assistant_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/money_utils.dart';
import '../../widgets/monetra_kit.dart';
import '../../widgets/motion_primitives.dart';

/// Interactive AboutMoney-inspired Weekly Wrapped story modal with Bunny Voice
/// narration and a seven-day overview of recorded entries.
class WeeklyWrappedSheet extends StatefulWidget {
  final WeeklyWrappedSummary summary;
  final VoiceAssistantService? voiceService;
  final bool isProUser;
  final VoidCallback? onOpenProPlan;

  const WeeklyWrappedSheet({
    super.key,
    required this.summary,
    this.voiceService,
    this.isProUser = false,
    this.onOpenProPlan,
  });

  static Future<void> show(
    BuildContext context, {
    required WeeklyWrappedSummary summary,
    VoiceAssistantService? voiceService,
    bool isProUser = false,
    VoidCallback? onOpenProPlan,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => WeeklyWrappedSheet(
        summary: summary,
        voiceService: voiceService,
        isProUser: isProUser,
        onOpenProPlan: onOpenProPlan,
      ),
    );
  }

  @override
  State<WeeklyWrappedSheet> createState() => _WeeklyWrappedSheetState();
}

class _WeeklyWrappedSheetState extends State<WeeklyWrappedSheet> {
  late final PageController _pageController;
  int _pageIndex = 0;

  @override
  void initState() {
    super.initState();
    _pageController = PageController(viewportFraction: 0.90);
    WidgetsBinding.instance.addPostFrameCallback((_) => _speakCurrentSlide());
  }

  @override
  void dispose() {
    _pageController.dispose();
    unawaited(widget.voiceService?.stopSpeaking() ?? Future<void>.value());
    super.dispose();
  }

  String _narrationFor(int idx) {
    final s = widget.summary;
    final topCat = s.topCategory?.name ?? 'daily essentials';
    return switch (idx) {
      0 =>
        'This week you logged ${s.entryCount} entries totaling ${MoneyUtils.formatInr(s.thisWeekTotalPaise)}.',
      1 =>
        s.topCategory != null
            ? 'Your top spend category was $topCat at ${MoneyUtils.formatInr(s.topCategoryPaise)}.'
            : 'No category totals to show for these seven days.',
      _ =>
        'You recorded ${s.splitCount} shared ${s.splitCount == 1 ? 'entry' : 'entries'} in the last seven days, including settlements.',
    };
  }

  void _speakCurrentSlide() {
    if (!mounted) return;
    unawaited(
      widget.voiceService?.speak(_narrationFor(_pageIndex)) ??
          Future<void>.value(),
    );
  }

  Future<void> _goNext() async {
    unawaited(HapticFeedback.selectionClick());
    if (_pageIndex < 2) {
      if (MediaQuery.disableAnimationsOf(context)) {
        _pageController.jumpToPage(_pageIndex + 1);
      } else {
        await _pageController.nextPage(
          duration: const Duration(milliseconds: 280),
          curve: MotionSprings.easeOutExpo,
        );
      }
    } else if (mounted) {
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTheme.tokensOf(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    final cards =
        <
          ({
            String title,
            String value,
            String caption,
            BunnyMascotPose pose,
            bool darkCard,
          })
        >[
          (
            title: '7-Day Total Spend',
            value: MoneyUtils.formatInr(widget.summary.thisWeekTotalPaise),
            caption: widget.summary.weekOverWeekDeltaPct == null
                ? '${widget.summary.entryCount} entries logged this week'
                : '${widget.summary.weekOverWeekDeltaPct!.round()}% vs previous 7 days',
            pose: BunnyMascotPose.hero,
            darkCard: true,
          ),
          (
            title: 'Top Category & Peak Day',
            value: widget.summary.topCategory != null
                ? widget.summary.topCategory!.name.toUpperCase()
                : 'No entries',
            caption: widget.summary.peakDayLabel != null
                ? 'Peak day: ${widget.summary.peakDayLabel} (${MoneyUtils.formatInr(widget.summary.peakDayPaise)})'
                : 'Add a few entries to unlock peak day breakdown',
            pose: BunnyMascotPose.calendar,
            darkCard: false,
          ),
          (
            title: 'Shared activity',
            value: '${widget.summary.splitCount} shared ${widget.summary.splitCount == 1 ? 'entry' : 'entries'}',
            caption: 'Includes recorded settlements from the last seven days',
            pose: BunnyMascotPose.handleBadge,
            darkCard: true,
          ),
        ];

    final scale = MediaQuery.textScalerOf(context).scale(13) / 13;
    final stacked = scale > 1.25 || MediaQuery.sizeOf(context).width < 360;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Row(
                children: [
                  const MonetraLogoMark(size: 30),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Weekly Wrapped',
                      style: TextStyle(
                        color: tokens.textPrimary,
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.4,
                      ),
                    ),
                  ),
                  Text(
                    '${_pageIndex + 1} / 3',
                    style: AppTheme.tabular(
                      TextStyle(
                        color: tokens.textSecondary,
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Continuous Carousel Depth scaling & Drag Tilt on cards
            SizedBox(
              height: stacked ? 120 + 188 * scale : 248,
              child: PageView.builder(
                physics: const BouncingScrollPhysics(),
                controller: _pageController,
                itemCount: cards.length,
                onPageChanged: (index) {
                  setState(() => _pageIndex = index);
                  _speakCurrentSlide();
                },
                itemBuilder: (context, index) {
                  final item = cards[index];
                  return AnimatedBuilder(
                    animation: _pageController,
                    builder: (context, child) {
                      var page = _pageIndex.toDouble();
                      if (_pageController.hasClients &&
                          _pageController.position.haveDimensions) {
                        page = _pageController.page ?? _pageIndex.toDouble();
                      }
                      final dist = (page - index).abs().clamp(0.0, 1.0);
                      final scale = disableAnimations
                          ? 1.0
                          : (1.0 - dist * 0.08);
                      final opacity = disableAnimations
                          ? 1.0
                          : (1.0 - dist * 0.30);
                      return Opacity(
                        opacity: opacity,
                        child: Transform.scale(scale: scale, child: child),
                      );
                    },
                    child: DragTiltCard(
                      child: Container(
                        margin: const EdgeInsets.symmetric(horizontal: 6),
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: item.darkCard
                              ? tokens.obsidian
                              : tokens.surfaceSubtle,
                          borderRadius: BorderRadius.circular(26),
                          border: Border.all(
                            color: item.darkCard
                                ? const Color(0xFF283044)
                                : tokens.hairline,
                          ),
                          boxShadow: item.darkCard
                              ? [
                                  BoxShadow(
                                    color: tokens.cobalt.withValues(
                                      alpha: 0.14,
                                    ),
                                    blurRadius: 16,
                                    offset: const Offset(0, 6),
                                  ),
                                ]
                              : null,
                        ),
                        child: Flex(
                          direction: stacked ? Axis.vertical : Axis.horizontal,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    item.title,
                                    style: TextStyle(
                                      color: item.darkCard
                                          ? const Color(0xFF93C5FD)
                                          : tokens.cobalt,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: AlignmentDirectional.centerStart,
                                    child: TextDecodeReveal(
                                      text: item.value,
                                      style: AppTheme.tabular(
                                        TextStyle(
                                          color: item.darkCard
                                              ? Colors.white
                                              : tokens.textPrimary,
                                          fontSize: 28,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: -0.8,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  Text(
                                    item.caption,
                                    maxLines: 3,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTheme.tabular(
                                      TextStyle(
                                        color: item.darkCard
                                            ? const Color(0xFFA8B0C2)
                                            : tokens.textSecondary,
                                        fontSize: 13,
                                        height: 1.35,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            SizedBox(width: 12, height: stacked ? 4 : 0),
                            Align(
                              alignment: stacked
                                  ? Alignment.centerRight
                                  : Alignment.center,
                              child: BunnyMascotStage(
                                voice: widget.voiceService,
                                pose: item.pose,
                                size: stacked ? 60 : 92,
                                circular: true,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 14),

            BunnyVoiceBanner(
              pose: BunnyMascotPose.voiceGuide,
              voiceService: widget.voiceService,
              message: _narrationFor(_pageIndex),
            ),

            const SizedBox(height: 14),
            FilledButton(
              onPressed: _goNext,
              child: Text(
                _pageIndex < 2 ? 'Next' : 'Done',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
