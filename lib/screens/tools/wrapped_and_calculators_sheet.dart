import '../../services/launch_config.dart';
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/budget_models.dart';
import '../../services/budget_service.dart';
import '../../services/voice_assistant_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/money_utils.dart';
import '../../widgets/monetra_kit.dart';
import '../../widgets/motion_primitives.dart';

/// Interactive AboutMoney-inspired Weekly Wrapped story modal with Bunny Voice
/// narration, Carousel Depth, tabular metrics, Next/Prev steps, and Pro CTA.
class WeeklyWrappedSheet extends StatefulWidget {
  final WeeklyWrappedSummary summary;
  final BudgetPacingSnapshot pacing;
  final VoiceAssistantService? voiceService;
  final bool isProUser;
  final VoidCallback? onOpenProPlan;

  const WeeklyWrappedSheet({
    super.key,
    required this.summary,
    required this.pacing,
    this.voiceService,
    this.isProUser = false,
    this.onOpenProPlan,
  });

  static Future<void> show(
    BuildContext context, {
    required WeeklyWrappedSummary summary,
    required BudgetPacingSnapshot pacing,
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
        pacing: pacing,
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
            : 'No category spikes yet this week. Keep pacing steady!',
      _ =>
        'Your safe daily allowance for the rest of the month is ${MoneyUtils.formatInr(widget.pacing.safeDailyAllowancePaise)} per day.',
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
                : 'STEADY',
            caption: widget.summary.peakDayLabel != null
                ? 'Peak day: ${widget.summary.peakDayLabel} (${MoneyUtils.formatInr(widget.summary.peakDayPaise)})'
                : 'Add a few entries to unlock peak day breakdown',
            pose: BunnyMascotPose.calendar,
            darkCard: false,
          ),
          (
            title: 'Daily Safe-to-Spend',
            value:
                '${MoneyUtils.formatInr(widget.pacing.safeDailyAllowancePaise)} / day',
            caption:
                '${widget.pacing.remainingDaysInMonth} days left · ${widget.summary.splitCount} active splits this week',
            pose: BunnyMascotPose.proVip,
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

            if (paidPlansEnabled && !widget.isProUser && widget.onOpenProPlan != null) ...[
              const SizedBox(height: 12),
              MonetraProSpotlightRow(
                title: 'Unlock AI Deep Wrapped in Pro',
                subtitle: '50/day AI Coach recaps & priority forecasting',
                onTap: () {
                  Navigator.pop(context);
                  widget.onOpenProPlan!();
                },
              ),
            ],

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

/// Interactive Indian Finance Calculators modal (EMI, SIP, New vs Old Tax Regime)
/// matching AboutMoney's built-in Wealth & Tax utility toolkit.
class FinanceCalculatorsSheet extends StatefulWidget {
  final bool isProUser;
  final VoidCallback? onOpenProPlan;

  const FinanceCalculatorsSheet({
    super.key,
    this.isProUser = false,
    this.onOpenProPlan,
  });

  static Future<void> show(
    BuildContext context, {
    bool isProUser = false,
    VoidCallback? onOpenProPlan,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => FinanceCalculatorsSheet(
        isProUser: isProUser,
        onOpenProPlan: onOpenProPlan,
      ),
    );
  }

  @override
  State<FinanceCalculatorsSheet> createState() =>
      _FinanceCalculatorsSheetState();
}

enum _CalcTab { emi, sip, tax }

class _FinanceCalculatorsSheetState extends State<FinanceCalculatorsSheet> {
  _CalcTab _tab = _CalcTab.emi;

  double _emiPrincipal = 500000;
  double _emiRate = 10.5;
  int _emiMonths = 36;

  double _sipMonthly = 10000;
  double _sipRate = 12.0;
  int _sipYears = 10;

  int _annualIncome = 1500000;
  int _oldDeductions = 200000;
  int _monthlyNetIncome = 6000;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTheme.tokensOf(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + bottomInset),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const MonetraLogoMark(size: 30),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Smart Calculators',
                    style: TextStyle(
                      color: tokens.textPrimary,
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.4,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            MonetraPillSegment<_CalcTab>(
              value: _tab,
              options: [
                const (value: _CalcTab.emi, label: 'Loan EMI'),
                const (value: _CalcTab.sip, label: 'SIP Wealth'),
                (
                  value: _CalcTab.tax,
                  label: MoneyUtils.isInrActive
                      ? 'Tax Regime'
                      : '50/30/20 Plan',
                ),
              ],
              onChanged: (next) => setState(() => _tab = next),
            ),
            const SizedBox(height: 16),

            DirectionalSlideSwitcher(
              orderIndex: _tab.index,
              child: KeyedSubtree(
                key: ValueKey(_tab),
                child: _tab == _CalcTab.emi
                    ? _buildEmiSection(tokens, isDark)
                    : (_tab == _CalcTab.sip
                          ? _buildSipSection(tokens, isDark)
                          : _buildTaxSection(tokens, isDark)),
              ),
            ),

            if (paidPlansEnabled && !widget.isProUser && widget.onOpenProPlan != null) ...[
              const SizedBox(height: 14),
              MonetraProSpotlightRow(
                title: 'Ask Bunny AI Coach about taxes & loans',
                subtitle: 'Get 50 personalized daily Q&As in Monetra Pro',
                onTap: () {
                  Navigator.pop(context);
                  widget.onOpenProPlan!();
                },
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildEmiSection(MonetraColors tokens, bool isDark) {
    final monthlyEmi = BudgetService.calculateMonthlyEmiInr(
      principalInr: _emiPrincipal,
      annualRatePercent: _emiRate,
      tenureMonths: _emiMonths,
    );
    final totalPayable = monthlyEmi * _emiMonths;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ResultBanner(
          label: 'Estimated Monthly EMI',
          primaryValue: MoneyUtils.formatInr(monthlyEmi * 100),
          secondaryValue:
              'Total payable: ${MoneyUtils.formatInr(totalPayable * 100)} across $_emiMonths months',
          tokens: tokens,
        ),
        const SizedBox(height: 14),
        _SliderRow(
          label:
              'Loan Principal: ${MoneyUtils.formatInr(_emiPrincipal.round() * 100)}',
          value: _emiPrincipal,
          min: 50000,
          max: 5000000,
          divisions: 99,
          onChanged: (v) => setState(() => _emiPrincipal = v),
          tokens: tokens,
        ),
        _SliderRow(
          label: 'Interest Rate: ${_emiRate.toStringAsFixed(1)}% p.a.',
          value: _emiRate,
          min: 5.0,
          max: 24.0,
          divisions: 38,
          onChanged: (v) => setState(() => _emiRate = v),
          tokens: tokens,
        ),
        _SliderRow(
          label: 'Tenure: $_emiMonths months',
          value: _emiMonths.toDouble(),
          min: 6,
          max: 120,
          divisions: 19,
          onChanged: (v) => setState(() => _emiMonths = v.round()),
          tokens: tokens,
        ),
      ],
    );
  }

  Widget _buildSipSection(MonetraColors tokens, bool isDark) {
    final res = BudgetService.calculateSipInr(
      monthlyDepositInr: _sipMonthly,
      annualReturnPercent: _sipRate,
      years: _sipYears,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ResultBanner(
          label: 'Projected Future Value',
          primaryValue: MoneyUtils.formatInr(res.futureValueInr * 100),
          secondaryValue:
              'Invested: ${MoneyUtils.formatInr(res.investedInr * 100)} · Est. gains: ${MoneyUtils.formatInr((res.futureValueInr - res.investedInr) * 100)}',
          tokens: tokens,
        ),
        const SizedBox(height: 14),
        _SliderRow(
          label:
              'Monthly SIP: ${MoneyUtils.formatInr(_sipMonthly.round() * 100)}',
          value: _sipMonthly,
          min: 1000,
          max: 100000,
          divisions: 99,
          onChanged: (v) => setState(() => _sipMonthly = v),
          tokens: tokens,
        ),
        _SliderRow(
          label: 'Expected Return: ${_sipRate.toStringAsFixed(1)}% p.a.',
          value: _sipRate,
          min: 6.0,
          max: 20.0,
          divisions: 28,
          onChanged: (v) => setState(() => _sipRate = v),
          tokens: tokens,
        ),
        _SliderRow(
          label: 'Investment Horizon: $_sipYears years',
          value: _sipYears.toDouble(),
          min: 1,
          max: 30,
          divisions: 29,
          onChanged: (v) => setState(() => _sipYears = v.round()),
          tokens: tokens,
        ),
      ],
    );
  }

  Widget _buildTaxSection(MonetraColors tokens, bool isDark) {
    if (!MoneyUtils.isInrActive) {
      return _buildGlobalBudgetPlanSection(tokens, isDark);
    }

    final cmp = BudgetService.compareIndiaIncomeTax(
      annualIncomeInr: _annualIncome,
      oldRegimeDeductionsInr: _oldDeductions,
    );
    final newSaves = cmp.newRegimeTaxInr <= cmp.oldRegimeTaxInr;
    final savingsInr = (cmp.newRegimeTaxInr - cmp.oldRegimeTaxInr).abs();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ResultBanner(
          label: newSaves
              ? 'New Regime Recommended (FY 25-26)'
              : 'Old Regime Recommended',
          primaryValue: 'Save ${MoneyUtils.formatInr(savingsInr * 100)} / yr',
          secondaryValue:
              'New: ${MoneyUtils.formatInr(cmp.newRegimeTaxInr * 100)} vs Old: ${MoneyUtils.formatInr(cmp.oldRegimeTaxInr * 100)} (incl. 4% cess)',
          tokens: tokens,
        ),
        const SizedBox(height: 14),
        _SliderRow(
          label: 'Annual Income: ${MoneyUtils.formatInr(_annualIncome * 100)}',
          value: _annualIncome.toDouble(),
          min: 500000,
          max: 5000000,
          divisions: 45,
          onChanged: (v) => setState(() => _annualIncome = v.round()),
          tokens: tokens,
        ),
        _SliderRow(
          label:
              'Old Regime 80C/HRA Deductions: ${MoneyUtils.formatInr(_oldDeductions * 100)}',
          value: _oldDeductions.toDouble(),
          min: 0,
          max: 500000,
          divisions: 20,
          onChanged: (v) => setState(() => _oldDeductions = v.round()),
          tokens: tokens,
        ),
      ],
    );
  }

  Widget _buildGlobalBudgetPlanSection(MonetraColors tokens, bool isDark) {
    final unitFactor = MoneyUtils.activeCurrency.value.decimalDigits == 0
        ? 1
        : 100;
    final incomeUnits = MoneyUtils.activeCurrency.value.code == 'JPY'
        ? _monthlyNetIncome * 100
        : _monthlyNetIncome;
    final needs = (incomeUnits * 0.50).round();
    final wants = (incomeUnits * 0.30).round();
    final savings = incomeUnits - needs - wants;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ResultBanner(
          label: '50 / 30 / 20 Monthly Budget Split',
          primaryValue:
              'Save ${MoneyUtils.formatAmount(savings * unitFactor)} / mo',
          secondaryValue:
              'Needs (50%): ${MoneyUtils.formatAmount(needs * unitFactor)} · Wants (30%): ${MoneyUtils.formatAmount(wants * unitFactor)}',
          tokens: tokens,
        ),
        const SizedBox(height: 14),
        _SliderRow(
          label:
              'Monthly Take-Home (${MoneyUtils.currencyCode}): ${MoneyUtils.formatAmount(incomeUnits * unitFactor)}',
          value: _monthlyNetIncome.toDouble(),
          min: 1000,
          max: 50000,
          divisions: 49,
          onChanged: (v) => setState(() => _monthlyNetIncome = v.round()),
          tokens: tokens,
        ),
      ],
    );
  }
}

class _ResultBanner extends StatelessWidget {
  final String label;
  final String primaryValue;
  final String secondaryValue;
  final MonetraColors tokens;

  const _ResultBanner({
    required this.label,
    required this.primaryValue,
    required this.secondaryValue,
    required this.tokens,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: tokens.obsidian,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              color: Color(0xFF93C5FD),
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              primaryValue,
              style: AppTheme.tabular(
                const TextStyle(
                  color: Colors.white,
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.7,
                ),
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            secondaryValue,
            style: AppTheme.tabular(
              const TextStyle(color: Color(0xFFA8B0C2), fontSize: 12.5),
            ),
          ),
        ],
      ),
    );
  }
}

class _SliderRow extends StatelessWidget {
  final String label;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final ValueChanged<double> onChanged;
  final MonetraColors tokens;

  const _SliderRow({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.onChanged,
    required this.tokens,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: AppTheme.tabular(
            TextStyle(
              color: tokens.textPrimary,
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          divisions: divisions,
          activeColor: tokens.cobalt,
          onChanged: onChanged,
        ),
      ],
    );
  }
}
