import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/app_user.dart';
import '../../services/device_access.dart';
import '../../services/voice_assistant_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/monetra_kit.dart';
import '../../widgets/motion_primitives.dart';

class _OnboardingSlideData {
  final String title;
  final String narration;
  final BunnyMascotPose pose;

  const _OnboardingSlideData({
    required this.title,
    required this.narration,
    required this.pose,
  });
}

/// Animated Monetra walkthrough shown after claiming `@username`, echoing the
/// Obsidian top stage + Pure White bottom sheet pattern with 3D Bunny Mascot
/// poses, interactive feature previews, voice narration, and Pro showcase.
class OnboardingGuideScreen extends StatefulWidget {
  final AppUser user;
  final Future<void> Function({required bool enableDailyReminder}) onComplete;
  final VoiceAssistantService? voiceService;

  const OnboardingGuideScreen({
    super.key,
    required this.user,
    required this.onComplete,
    this.voiceService,
  });

  @override
  State<OnboardingGuideScreen> createState() => _OnboardingGuideScreenState();
}

class _OnboardingGuideScreenState extends State<OnboardingGuideScreen> {
  final _pageController = PageController();

  int _pageIndex = 0;
  bool _enableDailyReminder = false;
  bool _isFinishing = false;
  bool _localMuted = false;
  bool _localReplayHighlight = false;
  bool _spokeInitialSlide = false;

  // Interactive preview state across slides
  bool _slide1SplitMode = true;
  int _slide1SelectedBar = 1;
  int _slide2SampleIndex = 0;
  DateTime _slide3SelectedDay = DateTime(2026, 3, 10);

  static const _slides = <_OnboardingSlideData>[
    _OnboardingSlideData(
      title: 'All expenses, effortlessly tracked',
      narration: 'Hi, I’m Bunny. Try switching between your own expenses and bills you share with friends.',
      pose: BunnyMascotPose.hero,
    ),
    _OnboardingSlideData(
      title: 'Voice & AI bill scanning',
      narration: 'Try saying “Lunch for two, 450” or scan a receipt. Check the details before saving.',
      pose: BunnyMascotPose.voiceGuide,
    ),
    _OnboardingSlideData(
      title: 'Calendar & shared bills',
      narration:
          'See shared bills by week and record when a friend has paid you back.',
      pose: BunnyMascotPose.calendar,
    ),
    _OnboardingSlideData(
      title: 'Ready to track your spending?',
      narration:
          'Monetra is free. Review your spending by day and category with Bunny.',
      pose: BunnyMascotPose.proVip,
    ),
  ];

  static const _slide1PersonalBars = <MonetraBarPoint>[
    MonetraBarPoint(label: 'Feb', paise: 620000),
    MonetraBarPoint(label: 'Mar', paise: 1080000),
    MonetraBarPoint(label: 'Apr', paise: 780000),
    MonetraBarPoint(label: 'May', paise: 940000),
  ];

  static const _slide1SplitBars = <MonetraBarPoint>[
    MonetraBarPoint(label: 'Feb', paise: 410000),
    MonetraBarPoint(label: 'Mar', paise: 890000),
    MonetraBarPoint(label: 'Apr', paise: 530000),
    MonetraBarPoint(label: 'May', paise: 680000),
  ];

  static const _slide2Samples =
      <({String prompt, String category, String shareText, String badge})>[
        (
          prompt: '"Lunch ₹450 split with Priya"',
          category: 'Food · Split equally',
          shareText: 'Your share: ₹225.00 · Priya owes ₹225.00',
          badge: 'Voice / Text',
        ),
        (
          prompt: 'Receipt scan · Cafe Mocha ₹960',
          category: '3 line items extracted',
          shareText: 'Pasta ₹480 (You) · Coffee ₹480 (Rahul)',
          badge: 'Bill Scan',
        ),
      ];

  static const _slide3DayNotes = <int, String>{
    9: 'Mon 9 · Metro pass ₹180.00 (Personal)',
    10: 'Tue 10 · Team lunch ₹640.00 · Rahul owes ₹320.00',
    11: 'Wed 11 · Coffee run ₹240.00 · Priya owes ₹120.00',
    12: 'Thu 12 · No shared bills due',
    13: 'Fri 13 · Movie tickets ₹700.00 · Split with 2 friends',
    14: 'Sat 14 · Grocery run ₹1,120.00 (Personal)',
    15: 'Sun 15 · Wi-Fi bill ₹999.00 · Split equally',
  };

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_spokeInitialSlide) {
      _spokeInitialSlide = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _speakCurrentSlide();
        }
      });
    }
  }

  @override
  void dispose() {
    unawaited(widget.voiceService?.stopSpeaking() ?? Future<void>.value());
    _pageController.dispose();
    super.dispose();
  }

  void _speakCurrentSlide() {
    final service = widget.voiceService;
    if (service == null) return;
    unawaited(service.speak(_slides[_pageIndex].narration));
  }

  Future<void> _handleListenAgain() async {
    unawaited(HapticFeedback.selectionClick());
    final service = widget.voiceService;
    if (service == null) {
      setState(() => _localReplayHighlight = !_localReplayHighlight);
      return;
    }
    if (service.isMuted.value) {
      await service.toggleMute();
      return;
    }
    await service.speak(_slides[_pageIndex].narration);
  }

  Future<void> _toggleMute() async {
    unawaited(HapticFeedback.selectionClick());
    final service = widget.voiceService;
    if (service == null) {
      setState(() => _localMuted = !_localMuted);
      return;
    }
    await service.toggleMute();
  }

  Future<void> _finish({bool skipReminder = false}) async {
    if (_isFinishing) return;
    unawaited(HapticFeedback.mediumImpact());
    unawaited(widget.voiceService?.stopSpeaking() ?? Future<void>.value());
    setState(() => _isFinishing = true);
    try {
      await widget.onComplete(
        enableDailyReminder: skipReminder ? false : _enableDailyReminder,
      );
    } finally {
      if (mounted) {
        setState(() => _isFinishing = false);
      }
    }
  }

  void _goToPage(int target) {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    if (disableAnimations) {
      _pageController.jumpToPage(target);
      return;
    }
    unawaited(
      _pageController.animateToPage(
        target,
        duration: const Duration(milliseconds: 340),
        curve: MotionSprings.easeOutExpo,
      ),
    );
  }

  void _nextPage() {
    unawaited(HapticFeedback.selectionClick());
    if (_pageIndex < _slides.length - 1) {
      _goToPage(_pageIndex + 1);
    } else {
      unawaited(_finish());
    }
  }

  void _previousPage() {
    if (_pageIndex <= 0) return;
    unawaited(HapticFeedback.selectionClick());
    _goToPage(_pageIndex - 1);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTheme.tokensOf(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    const obsidianBg = Color(0xFF0D0E12);

    final currentSlide = _slides[_pageIndex];
    final isLast = _pageIndex == _slides.length - 1;
    final firstName = widget.user.displayName.trim().isEmpty
        ? 'friend'
        : widget.user.displayName.trim().split(RegExp(r'\s+')).first;

    return Scaffold(
      backgroundColor: obsidianBg,
      body: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final stageHeight = math.max(
              232.0,
              math.min(336.0, constraints.maxHeight * 0.42),
            );

            return SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Deep Obsidian Top Bar + Stage
                    Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 540),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(20, 8, 12, 4),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  // Expanding pill step indicator (Screen 1)
                                  Semantics(
                                    label:
                                        'Step ${_pageIndex + 1} of ${_slides.length}',
                                    child: ExcludeSemantics(
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: List.generate(
                                          _slides.length,
                                          (i) {
                                            final active = i == _pageIndex;
                                            return AnimatedContainer(
                                              duration: disableAnimations
                                                  ? Duration.zero
                                                  : const Duration(
                                                      milliseconds: 240,
                                                    ),
                                              curve: MotionSprings.easeOutExpo,
                                              margin: const EdgeInsets.only(
                                                right: 6,
                                              ),
                                              height: 6,
                                              width: active ? 26 : 6,
                                              decoration: BoxDecoration(
                                                color: active
                                                    ? Colors.white
                                                    : const Color(0xFF475063),
                                                borderRadius:
                                                    BorderRadius.circular(99),
                                              ),
                                            );
                                          },
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Wrap(
                                      alignment: WrapAlignment.end,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      spacing: 4,
                                      runSpacing: 4,
                                      children: [
                                        if (widget.voiceService
                                            case final voice?)
                                          BunnySettingsButton(
                                            voice: voice,
                                            color: Colors.white,
                                          ),
                                        _buildVoiceMutePill(),
                                        TextButton(
                                          onPressed: _isFinishing
                                              ? null
                                              : () =>
                                                    _finish(skipReminder: true),
                                          style: TextButton.styleFrom(
                                            foregroundColor: Colors.white,
                                            minimumSize: const Size(48, 48),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 12,
                                            ),
                                          ),
                                          child: const Text(
                                            'Skip',
                                            style: TextStyle(
                                              fontSize: 14.5,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),

                            // Interactive Preview Stage across 4 slides
                            SizedBox(
                              height: stageHeight,
                              child: PageView.builder(
                                controller: _pageController,
                                itemCount: _slides.length,
                                onPageChanged: (i) {
                                  setState(() => _pageIndex = i);
                                  _speakCurrentSlide();
                                },
                                itemBuilder: (context, index) {
                                  return Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      20,
                                      6,
                                      20,
                                      14,
                                    ),
                                    child: Center(
                                      child: SingleChildScrollView(
                                        physics: const ClampingScrollPhysics(),
                                        child: _buildObsidianStage(
                                          index: index,
                                          firstName: firstName,
                                          tokens: tokens,
                                          disableAnimations: disableAnimations,
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    // Elevated Pure White Bottom Sheet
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
                            constraints: const BoxConstraints(maxWidth: 480),
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(
                                24,
                                26,
                                24,
                                20,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  AnimatedSwitcher(
                                    duration: disableAnimations
                                        ? Duration.zero
                                        : const Duration(milliseconds: 220),
                                    switchInCurve: MotionSprings.easeOutExpo,
                                    switchOutCurve: MotionSprings.easeInFast,
                                    child: Semantics(
                                      key: ValueKey('title_$_pageIndex'),
                                      header: true,
                                      child: Text(
                                        currentSlide.title,
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          color: tokens.textPrimary,
                                          fontSize: 25,
                                          fontWeight: FontWeight.w800,
                                          height: 1.16,
                                          letterSpacing: -0.55,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 14),

                                  // Voice Narration Card + Listen again
                                  _buildNarrationCard(
                                    slide: currentSlide,
                                    tokens: tokens,
                                    isDark: isDark,
                                  ),

                                  // Slide 4 Daily 9:00 PM Reminder Toggle Switch
                                  if (isLast && DeviceAccess.supportsReminders) ...[
                                    const SizedBox(height: 14),
                                    Material(
                                      color: tokens.canvas,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(18),
                                        side: BorderSide(
                                          color: tokens.hairline,
                                        ),
                                      ),
                                      clipBehavior: Clip.antiAlias,
                                      child: SwitchListTile(
                                        value: _enableDailyReminder,
                                        onChanged: _isFinishing
                                            ? null
                                            : (val) {
                                                unawaited(
                                                  HapticFeedback.selectionClick(),
                                                );
                                                setState(
                                                  () => _enableDailyReminder =
                                                      val,
                                                );
                                              },
                                        activeTrackColor: tokens.cobalt,
                                        secondary: Icon(
                                          Icons.notifications_active_rounded,
                                          color: isDark
                                              ? tokens.cobaltLight
                                              : tokens.cobalt,
                                        ),
                                        title: Text(
                                          'Daily 9:00 PM Reminder',
                                          style: TextStyle(
                                            color: tokens.textPrimary,
                                            fontWeight: FontWeight.w700,
                                            fontSize: 14.5,
                                          ),
                                        ),
                                        subtitle: Text(
                                          'Allow notifications for a daily reminder. You can turn it off in Settings.',
                                          style: TextStyle(
                                            color: tokens.textSecondary,
                                            fontSize: 12.5,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],

                                  const SizedBox(height: 18),

                                  // Primary Full-Width Obsidian CTA
                                  SpringTapScale(
                                    springWhenNoCallback: true,
                                    enabled: !_isFinishing,
                                    child: FilledButton(
                                      onPressed: _isFinishing
                                          ? null
                                          : _nextPage,
                                      style: FilledButton.styleFrom(
                                        backgroundColor: isDark
                                            ? const Color(0xFF090A0D)
                                            : tokens.obsidian,
                                        foregroundColor: Colors.white,
                                        minimumSize: const Size.fromHeight(56),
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
                                          if (_isFinishing) ...[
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
                                            ),
                                            const SizedBox(width: 10),
                                          ],
                                          Flexible(
                                            child: Text(
                                              _isFinishing
                                                  ? 'Opening dashboard...'
                                                  : (isLast
                                                        ? 'Finish & Open Dashboard'
                                                        : 'Next'),
                                              textAlign: TextAlign.center,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 16,
                                                fontWeight: FontWeight.w700,
                                                letterSpacing: -0.2,
                                              ),
                                            ),
                                          ),
                                          if (!_isFinishing) ...[
                                            const SizedBox(width: 8),
                                            Icon(
                                              isLast
                                                  ? Icons.check_rounded
                                                  : Icons.arrow_forward_rounded,
                                              size: 19,
                                              color: Colors.white,
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  ),

                                  if (_pageIndex > 0) ...[
                                    const SizedBox(height: 6),
                                    Center(
                                      child: TextButton(
                                        onPressed: _isFinishing
                                            ? null
                                            : _previousPage,
                                        style: TextButton.styleFrom(
                                          foregroundColor: tokens.textSecondary,
                                          minimumSize: const Size(64, 48),
                                        ),
                                        child: const Text(
                                          'Back',
                                          style: TextStyle(
                                            fontSize: 14,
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
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildVoiceMutePill() {
    final service = widget.voiceService;
    if (service == null) {
      return _VoiceToggleButton(muted: _localMuted, onTap: _toggleMute);
    }
    return ValueListenableBuilder<bool>(
      valueListenable: service.isMuted,
      builder: (context, muted, _) {
        return _VoiceToggleButton(muted: muted, onTap: _toggleMute);
      },
    );
  }

  Widget _buildNarrationCard({
    required _OnboardingSlideData slide,
    required MonetraColors tokens,
    required bool isDark,
  }) {
    final service = widget.voiceService;
    final eqColor = isDark ? tokens.cobaltLight : tokens.cobalt;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Text(
            slide.narration,
            textAlign: TextAlign.center,
            style: AppTheme.tabular(
              TextStyle(
                color: tokens.textSecondary,
                fontSize: 14.5,
                height: 1.42,
                fontWeight: FontWeight.w400,
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        TextButton(
          onPressed: _handleListenAgain,
          style: TextButton.styleFrom(
            backgroundColor: tokens.surfaceSubtle,
            foregroundColor: isDark ? tokens.cobaltLight : tokens.cobalt,
            minimumSize: const Size(48, 48),
            shape: const StadiumBorder(),
            side: BorderSide(color: tokens.hairline),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              service != null
                  ? ValueListenableBuilder<bool>(
                      valueListenable: service.isSpeaking,
                      builder: (context, speaking, _) {
                        return VoiceEqualizerBars(
                          active: speaking,
                          color: eqColor,
                          height: 15,
                          barCount: 4,
                        );
                      },
                    )
                  : VoiceEqualizerBars(
                      active: _localReplayHighlight,
                      color: eqColor,
                      height: 15,
                      barCount: 4,
                    ),
              const SizedBox(width: 8),
              const Flexible(
                child: Text(
                  'Listen again',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildObsidianStage({
    required int index,
    required String firstName,
    required MonetraColors tokens,
    required bool disableAnimations,
  }) {
    switch (index) {
      case 0:
        return _buildSlide1Stage(
          firstName: firstName,
          tokens: tokens,
          disableAnimations: disableAnimations,
        );
      case 1:
        return _buildSlide2Stage(
          tokens: tokens,
          disableAnimations: disableAnimations,
        );
      case 2:
        return _buildSlide3Stage(tokens: tokens);
      default:
        return _buildSlide4Stage(tokens: tokens);
    }
  }

  Widget _buildSlide1Stage({
    required String firstName,
    required MonetraColors tokens,
    required bool disableAnimations,
  }) {
    final points = _slide1SplitMode ? _slide1SplitBars : _slide1PersonalBars;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF151821),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xFF262B38)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Builder(
            builder: (context) {
              final compactScale =
                  MediaQuery.textScalerOf(context).scale(12.5) > 18;
              final modeToggle = OutlinedButton(
                onPressed: () {
                  unawaited(HapticFeedback.selectionClick());
                  setState(() => _slide1SplitMode = !_slide1SplitMode);
                },
                style: OutlinedButton.styleFrom(
                  backgroundColor: const Color(0xFF1C202B),
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: Color(0xFF32394A)),
                  minimumSize: const Size(64, 48),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                child: Text(
                  _slide1SplitMode ? 'Split' : 'Personal',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              );

              final headerText = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Hi $firstName, tap bars or toggle mode',
                    maxLines: compactScale ? 2 : 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFFA1A8B8),
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  AnimatedSwitcher(
                    duration: disableAnimations
                        ? Duration.zero
                        : const Duration(milliseconds: 200),
                    child: Text(
                      _slide1SplitMode
                          ? 'Dinner ₹1,280 · Split active'
                          : 'Monthly spend ₹10,800',
                      key: ValueKey(_slide1SplitMode),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.tabular(
                        const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              );

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Semantics(
                        button: true,
                        excludeSemantics: true,
                        label: '3D Bunny mascot. Tap to toggle mode and hear summary.',
                        child: BunnyMascotStage(
                          voice: widget.voiceService,
                          pose: BunnyMascotPose.hero,
                          size: 68,
                          circular: true,
                          onTap: () {
                            setState(
                              () => _slide1SplitMode = !_slide1SplitMode,
                            );
                            _speakCurrentSlide();
                          },
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(child: headerText),
                      if (!compactScale) ...[
                        const SizedBox(width: 8),
                        modeToggle,
                      ],
                    ],
                  ),
                  if (compactScale) ...[
                    const SizedBox(height: 10),
                    Align(alignment: Alignment.centerRight, child: modeToggle),
                  ],
                ],
              );
            },
          ),
          const SizedBox(height: 12),
          Theme(
            data: AppTheme.light(),
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
              ),
              child: MonetraBarChart(
                points: points,
                selectedIndex: _slide1SelectedBar,
                height: 112,
                onSelect: (barIdx) {
                  setState(() => _slide1SelectedBar = barIdx);
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSlide2Stage({
    required MonetraColors tokens,
    required bool disableAnimations,
  }) {
    final sample = _slide2Samples[_slide2SampleIndex];
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF151821),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xFF262B38)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Semantics(
                button: true,
                excludeSemantics: true,
                label:
                    '3D Bunny mascot. Tap to switch sample and hear summary.',
                child: BunnyMascotStage(
                  voice: widget.voiceService,
                  pose: BunnyMascotPose.voiceGuide,
                  size: 74,
                  borderRadius: BorderRadius.circular(20),
                  onTap: () {
                    setState(() {
                      _slide2SampleIndex =
                          (_slide2SampleIndex + 1) % _slide2Samples.length;
                    });
                    _speakCurrentSlide();
                  },
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: AnimatedSwitcher(
                  duration: disableAnimations
                      ? Duration.zero
                      : const Duration(milliseconds: 220),
                  child: Container(
                    key: ValueKey(_slide2SampleIndex),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0D0E12),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFF262B38)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              Icons.mic_rounded,
                              size: 16,
                              color: Color(0xFF60A5FA),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                sample.badge,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Color(0xFF93C5FD),
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        HangingQuoteText(
                          text: sample.prompt,
                          quoteColor: const Color(0xFF93C5FD),
                          style: AppTheme.tabular(
                            const TextStyle(
                              color: Colors.white,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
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
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFF1C202B),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFF2E3546)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  sample.category,
                  style: const TextStyle(
                    color: Color(0xFF93C5FD),
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  sample.shareText,
                  style: AppTheme.tabular(
                    const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () {
                    unawaited(HapticFeedback.selectionClick());
                    setState(() => _slide2SampleIndex = 0);
                  },
                  style: OutlinedButton.styleFrom(
                    backgroundColor: _slide2SampleIndex == 0
                        ? const Color(0xFF2563EB)
                        : const Color(0xFF0D0E12),
                    foregroundColor: Colors.white,
                    side: BorderSide(
                      color: _slide2SampleIndex == 0
                          ? const Color(0xFF60A5FA)
                          : const Color(0xFF2E3546),
                    ),
                    minimumSize: const Size(48, 48),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                  ),
                  child: const Text(
                    'Voice example',
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  onPressed: () {
                    unawaited(HapticFeedback.selectionClick());
                    setState(() => _slide2SampleIndex = 1);
                  },
                  style: OutlinedButton.styleFrom(
                    backgroundColor: _slide2SampleIndex == 1
                        ? const Color(0xFF2563EB)
                        : const Color(0xFF0D0E12),
                    foregroundColor: Colors.white,
                    side: BorderSide(
                      color: _slide2SampleIndex == 1
                          ? const Color(0xFF60A5FA)
                          : const Color(0xFF2E3546),
                    ),
                    minimumSize: const Size(48, 48),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                  ),
                  child: const Text(
                    'Receipt scan',
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSlide3Stage({required MonetraColors tokens}) {
    final activeNote =
        _slide3DayNotes[_slide3SelectedDay.day] ??
        'Tap any date to inspect scheduled splits.';

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF151821),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xFF262B38)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Semantics(
                button: true,
                excludeSemantics: true,
                label: '3D Bunny mascot. Tap to hear calendar splits summary.',
                child: BunnyMascotStage(
                  voice: widget.voiceService,
                  pose: BunnyMascotPose.calendar,
                  size: 68,
                  circular: true,
                  onTap: _speakCurrentSlide,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  activeNote,
                  style: AppTheme.tabular(
                    const TextStyle(
                      color: Colors.white,
                      fontSize: 13.5,
                      height: 1.35,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Theme(
            data: AppTheme.light(),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
              ),
              child: LayoutBuilder(
                builder: (context, stripConstraints) {
                  final compactScale =
                      MediaQuery.textScalerOf(context).scale(13.5) > 18;
                  final stripWidth = math.max(
                    stripConstraints.maxWidth,
                    compactScale ? 420.0 : 344.0,
                  );
                  return SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: SizedBox(
                      width: stripWidth,
                      child: MonetraWeekCalendarStrip(
                        selectedDay: _slide3SelectedDay,
                        dayDotColors: const <int, List<Color>>{
                          9: <Color>[Color(0xFF2563EB)],
                          10: <Color>[Color(0xFF15803D)],
                          11: <Color>[Color(0xFF2563EB)],
                          13: <Color>[Color(0xFFB91C1C)],
                          15: <Color>[Color(0xFF2563EB)],
                        },
                        onSelectDay: (day) {
                          setState(() => _slide3SelectedDay = day);
                        },
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSlide4Stage({required MonetraColors tokens}) {
    const benefits = <({IconData icon, String title, String detail})>[
      (
        icon: Icons.bolt_rounded,
        title: 'Voice and receipt entry',
        detail: 'Review each draft before you save it.',
      ),
      (
        icon: Icons.receipt_long_rounded,
        title: 'Itemized Bill Split',
        detail: 'Assign individual restaurant items to friends in seconds',
      ),
      (
        icon: Icons.insights_rounded,
        title: 'Spending Insights',
        detail: 'See your spending totals by category on this device.',
      ),
    ];

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF151821),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xFF262B38)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Semantics(
                button: true,
                excludeSemantics: true,
                label: '3D Bunny mascot. Tap to hear free features.',
                child: BunnyMascotStage(
                  voice: widget.voiceService,
                  pose: BunnyMascotPose.proVip,
                  size: 74,
                  borderRadius: BorderRadius.circular(20),
                  onTap: _speakCurrentSlide,
                ),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Monetra',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.3,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Free to use. AI has daily limits.',
                      style: TextStyle(
                        color: Color(0xFFB3BACB),
                        fontSize: 12.5,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ...benefits.map(
            (b) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 26,
                    height: 26,
                    decoration: BoxDecoration(
                      color: const Color(0xFF1E3A8A),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      b.icon,
                      size: 15,
                      color: const Color(0xFFDBEAFE),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          b.title,
                          style: AppTheme.tabular(
                            const TextStyle(
                              color: Colors.white,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Text(
                          b.detail,
                          style: const TextStyle(
                            color: Color(0xFFA1A8B8),
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _VoiceToggleButton extends StatelessWidget {
  final bool muted;
  final VoidCallback onTap;

  const _VoiceToggleButton({required this.muted, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        backgroundColor: const Color(0xFF151821),
        foregroundColor: Colors.white,
        side: const BorderSide(color: Color(0xFF2D3343)),
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          BlurIconCrossfade(
            child: Icon(
              muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
              key: ValueKey(muted),
              size: 16,
              color: muted ? const Color(0xFFA1A8B8) : const Color(0xFF60A5FA),
            ),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              muted ? 'Muted' : 'Voice on',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
