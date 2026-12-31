import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/app_user.dart';
import '../../models/subscription_plan.dart';
import '../../services/ai_expense_service.dart';
import '../../services/store_billing_service.dart';
import '../../services/upi_payment_service.dart';
import '../../services/voice_assistant_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/money_utils.dart';
import '../../widgets/accessible_banners.dart';
import '../../widgets/monetra_kit.dart';
import '../../widgets/motion_primitives.dart';
import 'upi_checkout_sheet.dart';

/// Monetra Pro showcase, interactive plan switcher, Google Play Billing, and Direct UPI checkout.
class ProPlanScreen extends StatefulWidget {
  final AppUser currentUser;
  final UpiPaymentService upiPaymentService;
  final AiExpenseService aiService;
  final VoiceAssistantService? voiceService;
  final StoreBillingService? storeBillingService;
  final bool playStoreOnly;
  final ProCheckoutMethod? initialCheckoutMethod;

  const ProPlanScreen({
    super.key,
    required this.currentUser,
    required this.upiPaymentService,
    required this.aiService,
    this.voiceService,
    this.storeBillingService,
    this.playStoreOnly = kPlayStoreOnly,
    this.initialCheckoutMethod,
  });

  @override
  State<ProPlanScreen> createState() => _ProPlanScreenState();
}

class _ProPlanScreenState extends State<ProPlanScreen> {
  ProBillingCycle _selectedCycle = ProBillingCycle.yearly;
  late ProCheckoutMethod _checkoutMethod;
  late final Stream<List<PaymentOrder>> _ordersStream;
  ProBillingCycle? _lastCelebratedCycle;

  static const Color _obsidianGround = Color(0xFF0D0E12);
  static const Color _obsidianElevated = Color(0xFF161923);
  static const Color _obsidianStroke = Color(0xFF282E3E);
  static const Color _cobaltBrand = Color(0xFF2563EB);

  @override
  void initState() {
    super.initState();
    _checkoutMethod = widget.playStoreOnly
        ? ProCheckoutMethod.googlePlay
        : (widget.initialCheckoutMethod ??
            (widget.storeBillingService != null
                ? ProCheckoutMethod.googlePlay
                : ProCheckoutMethod.directUpi));
    _ordersStream =
        widget.upiPaymentService.watchOrdersForUser(widget.currentUser.uid);
    final billing = widget.storeBillingService;
    if (billing != null) {
      unawaited(billing.init());
      _lastCelebratedCycle = billing.state.value.lastUnlockedCycle;
      billing.state.addListener(_onStoreBillingStateChanged);
    }
  }

  @override
  void dispose() {
    widget.storeBillingService?.state.removeListener(
      _onStoreBillingStateChanged,
    );
    super.dispose();
  }

  void _onStoreBillingStateChanged() {
    final unlocked = widget.storeBillingService?.state.value.lastUnlockedCycle;
    if (unlocked != null && unlocked != _lastCelebratedCycle && mounted) {
      _lastCelebratedCycle = unlocked;
      AnimatedSuccessOverlay.show(
        context,
        message: '${PlanOffer.byCycle(unlocked).title} Unlocked!',
      );
    }
  }

  Future<void> _openCheckout(PlanOffer offer) async {
    unawaited(HapticFeedback.lightImpact());
    if (_checkoutMethod == ProCheckoutMethod.googlePlay) {
      final billing = widget.storeBillingService;
      if (billing == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Google Play Billing is not initialized in this view.',
            ),
          ),
        );
        return;
      }
      await billing.purchasePlan(
        currentUser: widget.currentUser,
        offer: offer,
      );
      return;
    }

    await UpiCheckoutSheet.show(
      context,
      currentUser: widget.currentUser,
      offer: offer,
      upiService: widget.upiPaymentService,
      aiService: widget.aiService,
    );
  }

  Future<void> _restoreStorePurchases() async {
    final billing = widget.storeBillingService;
    if (billing == null) return;
    unawaited(HapticFeedback.selectionClick());
    await billing.restorePurchases(currentUser: widget.currentUser);
  }

  void _selectCheckoutMethod(ProCheckoutMethod method) {
    if (widget.playStoreOnly || _checkoutMethod == method) return;
    unawaited(HapticFeedback.selectionClick());
    setState(() => _checkoutMethod = method);
  }

  Widget _withStoreState(
    Widget Function(BuildContext context, StoreBillingState billingState)
        builder,
  ) {
    final billing = widget.storeBillingService;
    if (billing == null) {
      return builder(context, const StoreBillingState());
    }
    return ValueListenableBuilder<StoreBillingState>(
      valueListenable: billing.state,
      builder: (ctx, state, _) => builder(ctx, state),
    );
  }

  Future<void> _resumeOrder(PaymentOrder order) async {
    unawaited(HapticFeedback.selectionClick());
    final offer = PlanOffer.byCycle(order.cycle);
    await UpiCheckoutSheet.show(
      context,
      currentUser: widget.currentUser,
      offer: offer,
      upiService: widget.upiPaymentService,
      aiService: widget.aiService,
      existingOrder: order,
    );
  }

  void _selectCycle(ProBillingCycle cycle) {
    if (_selectedCycle == cycle) return;
    unawaited(HapticFeedback.selectionClick());
    setState(() => _selectedCycle = cycle);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = AppTheme.tokensOf(context);
    final isDark = theme.brightness == Brightness.dark;
    final selectedOffer = PlanOffer.byCycle(_selectedCycle);
    final isPro = widget.currentUser.isProActive;

    return _withStoreState((context, storeState) {
      return Scaffold(
        backgroundColor: _obsidianGround,
        body: Column(
          children: [
            Expanded(
              child: CustomScrollView(
                slivers: [
                  SliverToBoxAdapter(
                    child: _buildObsidianHero(
                      context: context,
                      theme: theme,
                      tokens: tokens,
                      isPro: isPro,
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: Container(
                      width: double.infinity,
                      decoration: BoxDecoration(
                        color: tokens.surface,
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(28),
                        ),
                      ),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 680),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(20, 14, 20, 32),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Center(
                                  child: ExcludeSemantics(
                                    child: Container(
                                      width: 38,
                                      height: 4,
                                      margin: const EdgeInsets.only(bottom: 18),
                                      decoration: BoxDecoration(
                                        color: tokens.hairline,
                                        borderRadius: BorderRadius.circular(99),
                                      ),
                                    ),
                                  ),
                                ),
                                StaggeredSlideFade(
                                  index: 0,
                                  child: _buildTierSwitcherSection(
                                    context: context,
                                    theme: theme,
                                    tokens: tokens,
                                    isDark: isDark,
                                    selectedOffer: selectedOffer,
                                    storeState: storeState,
                                  ),
                                ),
                                const SizedBox(height: 28),
                                StaggeredSlideFade(
                                  index: 1,
                                  child: _buildPerksSection(
                                    context: context,
                                    theme: theme,
                                    tokens: tokens,
                                    isDark: isDark,
                                  ),
                                ),
                                if (widget.voiceService != null) ...[
                                  const SizedBox(height: 20),
                                  StaggeredSlideFade(
                                    index: 2,
                                    child: BunnyVoiceBanner(
                                      voiceService: widget.voiceService,
                                      pose: BunnyMascotPose.voiceGuide,
                                      message:
                                          'Tap Speak to hear how Monetra Pro expands your daily AI entries, receipt scans, and Coach insights.',
                                    ),
                                  ),
                                ],
                                if (!widget.playStoreOnly) ...[
                                  const SizedBox(height: 28),
                                  StaggeredSlideFade(
                                    index: 3,
                                    child: _buildOrdersSection(
                                      context: context,
                                      theme: theme,
                                      tokens: tokens,
                                      isDark: isDark,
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
                  // Ensures sheet surface stretches cleanly to bottom even on tall screens.
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Container(color: tokens.surface),
                  ),
                ],
              ),
            ),
            _buildStickyCheckoutBar(
              context: context,
              theme: theme,
              tokens: tokens,
              isDark: isDark,
              selectedOffer: selectedOffer,
              isPro: isPro,
              storeState: storeState,
            ),
          ],
        ),
      );
    });
  }

  Widget _buildObsidianHero({
    required BuildContext context,
    required ThemeData theme,
    required MonetraColors tokens,
    required bool isPro,
  }) {
    final activeCycleLabel =
        widget.currentUser.planCycle?.name.toUpperCase() ?? 'PRO';
    final statusSubtitle = widget.currentUser.planExpiresAt == null
        ? 'Lifetime access unlocked'
        : 'Active until ${_formatDate(widget.currentUser.planExpiresAt!)}';

    return SafeArea(
      bottom: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 26),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Tooltip(
                      message: 'Back',
                      child: Semantics(
                        button: true,
                        label: 'Back',
                        child: SpringTapScale(
                          pressedScale: 0.92,
                          onTap: () => Navigator.of(context).maybePop(),
                          child: Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              color: _obsidianElevated,
                              shape: BoxShape.circle,
                              border: Border.all(color: _obsidianStroke),
                            ),
                            alignment: Alignment.center,
                            child: const Icon(
                              Icons.arrow_back_rounded,
                              color: Colors.white,
                              size: 21,
                            ),
                          ),
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: _cobaltBrand,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.workspace_premium_rounded,
                            size: 14,
                            color: Colors.white,
                          ),
                          SizedBox(width: 5),
                          Text(
                            'PRO',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.8,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                // Studio spotlight blending the #0D0E12-lit Bunny VIP stage seamlessly.
                Stack(
                  alignment: Alignment.center,
                  children: [
                    ExcludeSemantics(
                      child: Container(
                        width: 196,
                        height: 196,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: RadialGradient(
                            colors: <Color>[
                              Color(0xFF1A233A),
                              _obsidianGround,
                            ],
                            stops: <double>[0.0, 0.72],
                          ),
                        ),
                      ),
                    ),
                    Theme(
                      data: theme.copyWith(
                        extensions: <ThemeExtension<dynamic>>[
                          tokens.copyWith(
                            obsidian: _obsidianGround,
                            hairline: _obsidianGround,
                          ),
                        ],
                      ),
                      child: Semantics(
                        button: widget.voiceService != null,
                        excludeSemantics: widget.voiceService != null,
                        label: widget.voiceService != null
                            ? 'Monetra Pro 3D Bunny mascot. Tap to hear Pro benefits.'
                            : null,
                        child: BunnyMascotStage(
                          pose: BunnyMascotPose.proVip,
                          size: 148,
                          borderRadius: BorderRadius.circular(28),
                          onTap: widget.voiceService == null
                              ? null
                              : () => unawaited(
                                    widget.voiceService!.speak(
                                      'Monetra Pro gives you higher daily limits for quick entries, Coach insights and receipt scans.',
                                    ),
                                  ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Semantics(
                  header: true,
                  child: const Text(
                    'Monetra Pro',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 30,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.75,
                      height: 1.1,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Text(
                    widget.playStoreOnly
                        ? 'Google Play billing. AI features share a daily limit of 120 requests on Pro and 15 on Free. Individual limits also apply.'
                        : 'Google Play or UPI checkout. AI features share a daily limit of 120 requests on Pro and 15 on Free. Individual limits also apply.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Color(0xFFCBD5E1),
                      fontSize: 14,
                      height: 1.4,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                if (isPro) ...[
                  const SizedBox(height: 16),
                  MergeSemantics(
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF143523),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: const Color(0xFF1F5135)),
                      ),
                      child: Row(
                        children: [
                          const PulseGlowDot(
                            size: 7.5,
                            color: Color(0xFF4ADE80),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Pro Plan Active ($activeCycleLabel)',
                                  style: const TextStyle(
                                    color: Color(0xFF4ADE80),
                                    fontWeight: FontWeight.w700,
                                    fontSize: 14,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  statusSubtitle,
                                  style: const TextStyle(
                                    color: Color(0xFFE2FBE9),
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Icon(
                            Icons.verified_rounded,
                            color: Color(0xFF4ADE80),
                            size: 20,
                          ),
                        ],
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
  }

  Widget _buildTierSwitcherSection({
    required BuildContext context,
    required ThemeData theme,
    required MonetraColors tokens,
    required bool isDark,
    required PlanOffer selectedOffer,
    required StoreBillingState storeState,
  }) {
    final badgeBg = tokens.cobaltTint;
    final badgeFg = theme.colorScheme.onPrimaryContainer;
    final accentColor = isDark ? tokens.cobaltLight : _cobaltBrand;
    final hasStoreOption = widget.storeBillingService != null;
    final showCheckoutToggle =
        hasStoreOption && !widget.playStoreOnly && MoneyUtils.isInrActive;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showCheckoutToggle) ...[
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              Text(
                'Checkout Method',
                style: TextStyle(
                  color: tokens.textSecondary,
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: MonetraPillSegment<ProCheckoutMethod>(
                  value: _checkoutMethod,
                  options: const [
                    (
                      value: ProCheckoutMethod.googlePlay,
                      label: 'Google Play',
                    ),
                    (
                      value: ProCheckoutMethod.directUpi,
                      label: 'Direct UPI',
                    ),
                  ],
                  onChanged: _selectCheckoutMethod,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
        ],
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 10,
          children: [
            Semantics(
              header: true,
              child: Text(
                'Choose Your Pass',
                style: theme.textTheme.titleLarge?.copyWith(
                  color: tokens.textPrimary,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.45,
                ),
              ),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: MonetraPillSegment<ProBillingCycle>(
                value: _selectedCycle,
                options: const [
                  (value: ProBillingCycle.monthly, label: 'Monthly'),
                  (value: ProBillingCycle.yearly, label: 'Annual'),
                  (value: ProBillingCycle.lifetime, label: 'Lifetime'),
                ],
                onChanged: _selectCycle,
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),

        // Hairline-divided interactive catalog rows (synchronized with pill switcher)
        Material(
          color: tokens.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(color: tokens.hairline),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: List.generate(PlanOffer.catalog.length, (i) {
              final offer = PlanOffer.catalog[i];
              final selected = offer.cycle == _selectedCycle;
              final isFirst = i == 0;
              return Column(
                children: [
                  if (!isFirst) Divider(height: 1, color: tokens.hairline),
                  Semantics(
                    button: true,
                    selected: selected,
                    label:
                        '${offer.title}, ${MoneyUtils.formatInr(offer.pricePaise)}',
                    child: InkWell(
                      onTap: () => _selectCycle(offer.cycle),
                      child: AnimatedContainer(
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : const Duration(milliseconds: 180),
                        constraints: const BoxConstraints(minHeight: 62),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 14,
                        ),
                        decoration: BoxDecoration(
                          color: selected
                              ? tokens.cobaltTint.withValues(
                                  alpha: isDark ? 0.38 : 0.55,
                                )
                              : Colors.transparent,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              selected
                                  ? Icons.radio_button_checked_rounded
                                  : Icons.radio_button_off_rounded,
                              size: 20,
                              color: selected
                                  ? accentColor
                                  : tokens.textSecondary,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 4,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      Text(
                                        offer.title,
                                        style: TextStyle(
                                          color: tokens.textPrimary,
                                          fontWeight: FontWeight.w700,
                                          fontSize: 15.5,
                                          letterSpacing: -0.2,
                                        ),
                                      ),
                                      if (offer.badgeText != null)
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: badgeBg,
                                            borderRadius:
                                                BorderRadius.circular(999),
                                          ),
                                          child: Text(
                                            offer.badgeText!,
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                              color: badgeFg,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    offer.localizedSubtitle,
                                    style: TextStyle(
                                      color: tokens.textSecondary,
                                      fontSize: 12.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  _checkoutMethod == ProCheckoutMethod.googlePlay
                                      ? (storeState.productsByCycle[offer.cycle]
                                              ?.price ??
                                          MoneyUtils.formatInr(offer.pricePaise))
                                      : MoneyUtils.formatInr(offer.pricePaise),
                                  style: AppTheme.tabular(
                                    TextStyle(
                                      color: selected
                                          ? accentColor
                                          : tokens.textPrimary,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 16.5,
                                      letterSpacing: -0.3,
                                    ),
                                  ),
                                ),
                                Text(
                                  _cadenceLabel(offer.cycle),
                                  style: AppTheme.tabular(
                                    TextStyle(
                                      color: tokens.textSecondary,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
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
                ],
              );
            }),
          ),
        ),
        if (_checkoutMethod == ProCheckoutMethod.googlePlay) ...[
          const SizedBox(height: 14),
          _buildGooglePlayPanel(
            context: context,
            theme: theme,
            tokens: tokens,
            isDark: isDark,
            storeState: storeState,
          ),
        ],
      ],
    );
  }

  Widget _buildGooglePlayPanel({
    required BuildContext context,
    required ThemeData theme,
    required MonetraColors tokens,
    required bool isDark,
    required StoreBillingState storeState,
  }) {
    final accentText = isDark ? const Color(0xFFDBEAFE) : _cobaltBrand;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (storeState.errorMessage != null) ...[
          AccessibleErrorBanner(message: storeState.errorMessage!),
          const SizedBox(height: 10),
        ] else if (storeState.statusMessage != null) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: tokens.cobaltTint,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: tokens.cobaltLight.withValues(alpha: 0.35),
              ),
            ),
            child: Row(
              children: [
                Icon(Icons.info_outline_rounded, size: 18, color: accentText),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    storeState.statusMessage!,
                    style: TextStyle(
                      color: theme.colorScheme.onPrimaryContainer,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      height: 1.35,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: tokens.canvas,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: tokens.hairline),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.shop_rounded,
                    size: 18,
                    color: isDark ? tokens.cobaltLight : _cobaltBrand,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Google Play Subscriptions & Restore',
                      style: TextStyle(
                        color: tokens.textPrimary,
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Monthly and Annual plans auto-renew through Google Play unless cancelled at least 24 hours before renewal. Lifetime is billed once.',
                style: TextStyle(
                  color: tokens.textSecondary,
                  fontSize: 12.5,
                  height: 1.38,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton(
                    onPressed:
                        storeState.isRestoring || widget.storeBillingService == null
                            ? null
                            : _restoreStorePurchases,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      shape: const StadiumBorder(),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (storeState.isRestoring)
                          const SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        else
                          const Icon(Icons.restore_rounded, size: 17),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            storeState.isRestoring
                                ? 'Restoring...'
                                : 'Restore Purchases',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (widget.storeBillingService != null)
                    TextButton(
                      onPressed: () => unawaited(
                        widget.storeBillingService!.openPlaySubscriptionCenter(),
                      ),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(48, 48),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.open_in_new_rounded, size: 16),
                          SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              'Manage Plan',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPerksSection({
    required BuildContext context,
    required ThemeData theme,
    required MonetraColors tokens,
    required bool isDark,
  }) {
    const rows = <({IconData icon, String feature, String freeVal, String proVal})>[
      (
        icon: Icons.bolt_rounded,
        feature: 'AI Quick Entries',
        freeVal: '8 / day',
        proVal: '100 / day',
      ),
      (
        icon: Icons.auto_awesome_rounded,
        feature: 'AI Financial Coach',
        freeVal: '3 / day',
        proVal: '50 / day',
      ),
      (
        icon: Icons.receipt_long_rounded,
        feature: 'Itemized Receipt Splits',
        freeVal: '3 / day',
        proVal: '50 / day',
      ),
      (
        icon: Icons.document_scanner_rounded,
        feature: 'AI Bill Photo Scans',
        freeVal: '4 / day',
        proVal: '60 / day',
      ),
      (
        icon: Icons.cloud_upload_outlined,
        feature: 'Cloud Receipt Uploads',
        freeVal: '10 / day',
        proVal: '100 / day',
      ),
      (
        icon: Icons.download_rounded,
        feature: 'Ledger & JSON Export Tools',
        freeVal: 'Included',
        proVal: 'Full Access',
      ),
    ];

    final proAccent = isDark ? tokens.cobaltLight : _cobaltBrand;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            'Free vs Pro Limits',
            style: theme.textTheme.titleLarge?.copyWith(
              color: tokens.textPrimary,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.45,
            ),
          ),
        ),
        const SizedBox(height: 12),
        Container(
          decoration: BoxDecoration(
            color: tokens.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: tokens.hairline),
          ),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
                child: Row(
                  children: [
                    Expanded(
                      flex: 5,
                      child: Text(
                        'Capability',
                        style: TextStyle(
                          color: tokens.textSecondary,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 2,
                      child: Text(
                        'Free',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: tokens.textSecondary,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 2,
                      child: Text(
                        'Pro',
                        textAlign: TextAlign.end,
                        style: TextStyle(
                          color: proAccent,
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: tokens.hairline),
              ...List.generate(rows.length, (i) {
                final item = rows[i];
                return Column(
                  children: [
                    if (i > 0) Divider(height: 1, color: tokens.hairline),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            flex: 5,
                            child: Row(
                              children: [
                                ExcludeSemantics(
                                  child: Icon(
                                    item.icon,
                                    size: 17,
                                    color: proAccent,
                                  ),
                                ),
                                const SizedBox(width: 9),
                                Expanded(
                                  child: Text(
                                    item.feature,
                                    style: TextStyle(
                                      color: tokens.textPrimary,
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Expanded(
                            flex: 2,
                            child: Text(
                              item.freeVal,
                              textAlign: TextAlign.center,
                              style: AppTheme.tabular(
                                TextStyle(
                                  color: tokens.textSecondary,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ),
                          Expanded(
                            flex: 2,
                            child: Text(
                              item.proVal,
                              textAlign: TextAlign.end,
                              style: AppTheme.tabular(
                                TextStyle(
                                  color: proAccent,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              }),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildOrdersSection({
    required BuildContext context,
    required ThemeData theme,
    required MonetraColors tokens,
    required bool isDark,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            'Recent UPI Orders',
            style: theme.textTheme.titleLarge?.copyWith(
              color: tokens.textPrimary,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.45,
            ),
          ),
        ),
        const SizedBox(height: 10),
        StreamBuilder<List<PaymentOrder>>(
          stream: _ordersStream,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return const AccessibleErrorBanner(
                message: 'Could not load payment history right now.',
              );
            }
            if (snapshot.connectionState == ConnectionState.waiting &&
                !snapshot.hasData) {
              return const ShimmerBox(
                height: 68,
                borderRadius: BorderRadius.all(Radius.circular(16)),
              );
            }
            final orders = snapshot.data ?? const <PaymentOrder>[];
            if (orders.isEmpty) {
              return Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: tokens.canvas,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: tokens.hairline),
                ),
                child: Row(
                  children: [
                    ExcludeSemantics(
                      child: Icon(
                        Icons.qr_code_2_rounded,
                        color: tokens.textSecondary,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'No UPI orders yet. Pick a plan above to pay with any UPI app or Dynamic QR.',
                        style: TextStyle(
                          color: tokens.textSecondary,
                          fontSize: 13,
                          height: 1.38,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }

            return Material(
              color: tokens.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
                side: BorderSide(color: tokens.hairline),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: List.generate(orders.length, (i) {
                  final order = orders[i];
                  final (statusLabel, statusColor, statusIcon) =
                      switch (order.status) {
                    PaymentOrderStatus.pending => (
                        'Pending Payment',
                        isDark ? tokens.cobaltLight : _cobaltBrand,
                        Icons.pending_actions_rounded,
                      ),
                    PaymentOrderStatus.submitted => (
                        'Verifying UTR',
                        theme.colorScheme.tertiary,
                        Icons.schedule_rounded,
                      ),
                    PaymentOrderStatus.verified => (
                        'Verified & Active',
                        AppTheme.positiveColor(theme),
                        Icons.check_circle_rounded,
                      ),
                    PaymentOrderStatus.rejected => (
                        'Rejected',
                        AppTheme.negativeColor(theme),
                        Icons.cancel_rounded,
                      ),
                    PaymentOrderStatus.expired => (
                        'Expired',
                        tokens.textSecondary,
                        Icons.timer_off_outlined,
                      ),
                  };

                  final isPending = order.status == PaymentOrderStatus.pending;
                  final canResume = isPending ||
                      order.status == PaymentOrderStatus.submitted;

                  return Column(
                    children: [
                      if (i > 0) Divider(height: 1, color: tokens.hairline),
                      InkWell(
                        onTap: canResume ? () => _resumeOrder(order) : null,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 56),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            child: Row(
                            children: [
                              ExcludeSemantics(
                                child: Icon(
                                  statusIcon,
                                  color: statusColor,
                                  size: 20,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${PlanOffer.byCycle(order.cycle).title} • ${MoneyUtils.formatInr(order.amountPaise)}',
                                      style: AppTheme.tabular(
                                        TextStyle(
                                          color: tokens.textPrimary,
                                          fontWeight: FontWeight.w700,
                                          fontSize: 14,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      '$statusLabel • Ref ${order.orderId}'
                                      '${order.utr != null ? ' • UTR ${order.utr}' : ''}',
                                      style: AppTheme.tabular(
                                        TextStyle(
                                          color: tokens.textSecondary,
                                          fontSize: 12.5,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (isPending) ...[
                                const SizedBox(width: 8),
                                TextButton(
                                  onPressed: () => _resumeOrder(order),
                                  style: TextButton.styleFrom(
                                    minimumSize: const Size(64, 48),
                                  ),
                                  child: const Text('Resume'),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                  );
                }),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildStickyCheckoutBar({
    required BuildContext context,
    required ThemeData theme,
    required MonetraColors tokens,
    required bool isDark,
    required PlanOffer selectedOffer,
    required bool isPro,
    required StoreBillingState storeState,
  }) {
    final isGooglePlay = _checkoutMethod == ProCheckoutMethod.googlePlay;
    final localizedPrice = storeState.productsByCycle[selectedOffer.cycle]?.price ??
        MoneyUtils.formatInr(selectedOffer.pricePaise);

    final String ctaLabel;
    if (isGooglePlay) {
      if (storeState.isPurchasing) {
        ctaLabel = 'Confirming on Google Play...';
      } else if (selectedOffer.isSubscription) {
        ctaLabel = 'Subscribe $localizedPrice via Google Play';
      } else {
        ctaLabel = 'Unlock $localizedPrice on Google Play';
      }
    } else {
      ctaLabel = isPro
          ? 'Extend with ${MoneyUtils.formatInr(selectedOffer.pricePaise)} via UPI'
          : 'Pay ${MoneyUtils.formatInr(selectedOffer.pricePaise)} with UPI';
    }

    final footerCaption = isGooglePlay
        ? (selectedOffer.isSubscription
            ? 'Google Play Billing • Manage or cancel anytime in Play Store.'
            : 'Google Play Billing • One-time non-consumable purchase.')
        : 'Direct UPI App or Dynamic QR • One-time payment, no auto-debit.';

    return Container(
      decoration: BoxDecoration(
        color: tokens.surface,
        border: Border(top: BorderSide(color: tokens.hairline)),
      ),
      child: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SpringTapScale(
                    springWhenNoCallback: true,
                    enabled: !(isGooglePlay && storeState.isPurchasing),
                    child: FilledButton(
                      onPressed: isGooglePlay && storeState.isPurchasing
                          ? null
                          : () => _openCheckout(selectedOffer),
                      style: FilledButton.styleFrom(
                        backgroundColor:
                            isDark ? Colors.white : _obsidianGround,
                        foregroundColor:
                            isDark ? _obsidianGround : Colors.white,
                        minimumSize: const Size.fromHeight(52),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 12,
                        ),
                        shape: const StadiumBorder(),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (isGooglePlay && storeState.isPurchasing)
                            SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.2,
                                color: isDark ? _obsidianGround : Colors.white,
                              ),
                            )
                          else
                            Icon(
                              isGooglePlay
                                  ? Icons.shop_rounded
                                  : Icons.qr_code_2_rounded,
                              size: 20,
                            ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              ctaLabel,
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: AppTheme.tabular(
                                const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 15.5,
                                  letterSpacing: -0.2,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    footerCaption,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: tokens.textSecondary,
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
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

  String _cadenceLabel(ProBillingCycle cycle) => switch (cycle) {
        ProBillingCycle.monthly => '/ 30 days',
        ProBillingCycle.yearly => '/ 365 days',
        ProBillingCycle.lifetime => 'one-time',
      };

  String _formatDate(DateTime d) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${d.day} ${months[d.month - 1]} ${d.year}';
  }
}
