import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../models/app_user.dart';
import '../../models/subscription_plan.dart';
import '../../services/ai_expense_service.dart';
import '../../services/rate_limit_service.dart';
import '../../services/upi_payment_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/money_utils.dart';
import '../../widgets/accessible_banners.dart';
import '../../widgets/motion_primitives.dart';

/// Direct NPCI UPI Checkout sheet supporting:
/// 1. Dynamic Scannable NPCI UPI QR (`qr_flutter`)
/// 2. Direct UPI App Intent Launchers (Any UPI, GPay, PhonePe, Paytm)
/// 3. 12-digit UTR input + AI Payment Screenshot UTR auto-extraction
/// 4. Anti-replay Firestore order & UTR verification submission
class UpiCheckoutSheet extends StatefulWidget {
  final AppUser currentUser;
  final PlanOffer offer;
  final UpiPaymentService upiService;
  final AiExpenseService aiService;
  final PaymentOrder? existingOrder;

  const UpiCheckoutSheet({
    super.key,
    required this.currentUser,
    required this.offer,
    required this.upiService,
    required this.aiService,
    this.existingOrder,
  });

  static Future<void> show(
    BuildContext context, {
    required AppUser currentUser,
    required PlanOffer offer,
    required UpiPaymentService upiService,
    required AiExpenseService aiService,
    PaymentOrder? existingOrder,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => UpiCheckoutSheet(
        currentUser: currentUser,
        offer: offer,
        upiService: upiService,
        aiService: aiService,
        existingOrder: existingOrder,
      ),
    );
  }

  @override
  State<UpiCheckoutSheet> createState() => _UpiCheckoutSheetState();
}

class _UpiCheckoutSheetState extends State<UpiCheckoutSheet> {
  final _utrController = TextEditingController();

  UpiReceiverConfig? _receiver;
  PaymentOrder? _order;
  bool _isInitializing = true;
  bool _isSubmitting = false;
  bool _isScanningProof = false;
  UpiAppOption? _selectedAppOption;
  String? _errorMessage;
  String? _successMessage;

  static const Color _obsidianGround = Color(0xFF0D0E12);
  static const Color _obsidianPill = Color(0xFF1E2434);
  static const Color _obsidianBorder = Color(0xFF2D3446);
  static const Color _cobaltBrand = Color(0xFF2563EB);

  @override
  void initState() {
    super.initState();
    _utrController.addListener(_onUtrChanged);
    unawaited(_initCheckout());
  }

  @override
  void dispose() {
    _utrController.removeListener(_onUtrChanged);
    _utrController.dispose();
    super.dispose();
  }

  void _onUtrChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _initCheckout() async {
    setState(() {
      _isInitializing = true;
      _errorMessage = null;
    });

    try {
      final receiver = await widget.upiService.resolveReceiverConfig();
      if (!mounted) return;
      _receiver = receiver;

      if (widget.existingOrder != null) {
        _order = widget.existingOrder;
      } else if (receiver.isConfigured) {
        _order = await widget.upiService.createPaymentOrder(
          uid: widget.currentUser.uid,
          offer: widget.offer,
          receiver: receiver,
        );
      }
    } on RateLimitException catch (e) {
      if (mounted) _errorMessage = e.message;
    } catch (e) {
      if (mounted) {
        _errorMessage =
            e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '').trim();
      }
    } finally {
      if (mounted) {
        setState(() => _isInitializing = false);
      }
    }
  }

  Uri? _buildOrderUri([UpiAppOption app = UpiAppOption.any]) {
    final order = _order;
    final receiver = _receiver;
    if (order == null || receiver == null || !receiver.isConfigured) {
      return null;
    }
    return widget.upiService.buildUpiUri(
      payeeVpa: order.payeeVpa,
      payeeName: order.payeeName,
      amountPaise: order.amountPaise,
      transactionRef: order.orderId,
      transactionNote: order.transactionNote,
      merchantCode: receiver.merchantCode,
      app: app,
    );
  }

  Future<void> _launchApp(UpiAppOption app) async {
    final specific = _buildOrderUri(app);
    final generic = _buildOrderUri(UpiAppOption.any);
    if (specific == null) return;

    unawaited(HapticFeedback.lightImpact());
    setState(() {
      _selectedAppOption = app;
      _errorMessage = null;
    });

    final ok = await widget.upiService.launchUpiApp(
      specific,
      fallbackUri: generic,
    );
    if (!mounted) return;
    if (!ok) {
      setState(() {
        _errorMessage =
            'No UPI app could be launched directly on this device. Scan the dynamic QR code above with GPay, PhonePe, or Paytm instead.';
      });
    }
  }

  Future<void> _scanPaymentScreenshot() async {
    if (_isScanningProof || _isSubmitting) return;
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _isScanningProof = true;
      _errorMessage = null;
    });

    try {
      final result = await widget.aiService.parseUpiPaymentScreenshot(
        currentUser: widget.currentUser,
      );
      if (!mounted || result == null) return;
      if (result.utr == null) {
        setState(() {
          _errorMessage =
              'AI could not spot a 12-digit UTR in that screenshot. Please enter the 12 digits manually.';
        });
        return;
      }
      _utrController.text = result.utr!;
      setState(() {
        _successMessage =
            'AI extracted UTR ${result.utr!}${result.amountPaise != null ? ' (${MoneyUtils.formatInr(result.amountPaise!)})' : ''}. Tap Verify & Activate Pro to submit.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage =
            e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '').trim();
      });
    } finally {
      if (mounted) {
        setState(() => _isScanningProof = false);
      }
    }
  }

  Future<void> _submitUtr() async {
    final order = _order;
    if (order == null || _isSubmitting) return;

    final cleaned = _utrController.text.replaceAll(RegExp(r'\s+'), '').trim();
    if (!UpiPaymentService.utrPattern.hasMatch(cleaned)) {
      setState(() {
        _errorMessage =
            'Enter a valid 12-digit numeric UPI UTR / Reference ID (${cleaned.length}/12 digits entered).';
        _successMessage = null;
      });
      return;
    }

    FocusScope.of(context).unfocus();
    unawaited(HapticFeedback.mediumImpact());
    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
      _successMessage = null;
    });

    try {
      final updated = await widget.upiService.submitUtrProof(
        order: order,
        rawUtr: cleaned,
        upiAppUsed: _selectedAppOption?.label,
      );
      if (!mounted) return;
      setState(() {
        _order = updated;
        _successMessage =
            'UTR ${updated.utr} submitted for Order ${updated.orderId}. Your Pro plan activates automatically once UPI settlement is confirmed.';
      });
      AnimatedSuccessOverlay.show(
        context,
        message: 'UTR Submitted for Verification!',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage =
            e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '').trim();
      });
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  Future<void> _debugVerifySandbox() async {
    final order = _order;
    if (order == null || !kDebugMode || _isSubmitting) return;
    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });
    try {
      await widget.upiService.debugSimulateWebhookVerification(order);
      if (!mounted) return;
      setState(() {
        _order = order.copyWith(status: PaymentOrderStatus.verified);
        _successMessage = 'Debug Sandbox: Pro Plan activated for QA testing!';
      });
      AnimatedSuccessOverlay.show(
        context,
        message: 'Pro Plan Activated!',
      );
    } catch (e) {
      if (mounted) {
        setState(() => _errorMessage = e.toString());
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  void _copyValue(String value, String label) {
    unawaited(HapticFeedback.selectionClick());
    unawaited(Clipboard.setData(ClipboardData(text: value)));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$label copied')),
    );
  }

  String _appButtonLabel(UpiAppOption app) => switch (app) {
        UpiAppOption.any => 'Open Any UPI App',
        UpiAppOption.gpay => 'GPay',
        UpiAppOption.phonepe => 'PhonePe',
        UpiAppOption.paytm => 'Paytm',
      };

  IconData _appButtonIcon(UpiAppOption app) => switch (app) {
        UpiAppOption.any => Icons.account_balance_wallet_outlined,
        UpiAppOption.gpay => Icons.open_in_new_rounded,
        UpiAppOption.phonepe => Icons.qr_code_scanner_rounded,
        UpiAppOption.paytm => Icons.payments_outlined,
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = AppTheme.tokensOf(context);
    final isDark = theme.brightness == Brightness.dark;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final kb = MediaQuery.of(context).viewInsets.bottom;
    final genericUri = _buildOrderUri(UpiAppOption.any);
    final utrDigits = _utrController.text.trim().length;
    final isUtrReady = UpiPaymentService.utrPattern.hasMatch(
      _utrController.text.trim(),
    );

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 8, 20, 24 + kb),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          'Instant UPI Checkout',
                          style: theme.textTheme.titleLarge?.copyWith(
                            color: tokens.textPrimary,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.45,
                          ),
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.cobaltTint,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        'Pay with UPI',
                        style: TextStyle(
                          color: theme.colorScheme.onPrimaryContainer,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Direct UPI App or Dynamic QR • One-time pass activation',
                  style: TextStyle(
                    color: tokens.textSecondary,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 16),

                if (_isInitializing)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 28),
                    child: Column(
                      children: [
                        const ShimmerBox(
                          height: 82,
                          borderRadius: BorderRadius.all(Radius.circular(20)),
                        ),
                        const SizedBox(height: 16),
                        const ShimmerBox(
                          width: 210,
                          height: 210,
                          borderRadius: BorderRadius.all(Radius.circular(22)),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          'Preparing UPI order...',
                          style: TextStyle(
                            color: tokens.textSecondary,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  )
                else if (_receiver != null && !_receiver!.isConfigured) ...[
                  const AccessibleErrorBanner(
                    message:
                        'Merchant UPI VPA is not configured yet. Set --dart-define=UPI_MERCHANT_VPA=yourid@bank (or Firestore app_config/billing.payeeVpa) to accept direct UPI payments.',
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: _initCheckout,
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Retry Connection'),
                  ),
                ] else if (_order != null && genericUri != null) ...[
                  // Obsidian Summary Pill (Pass + Price + Payee VPA + Order Ref copy)
                  StaggeredSlideFade(
                    index: 0,
                    child: Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: isDark ? _obsidianPill : _obsidianGround,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: isDark ? _obsidianBorder : _obsidianGround,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Expanded(
                                child: Text(
                                  '${widget.offer.title} · ${MoneyUtils.formatInr(widget.offer.pricePaise)}',
                                  style: AppTheme.tabular(
                                    const TextStyle(
                                      color: Colors.white,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -0.3,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: _cobaltBrand,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: const Text(
                                  'NPCI UPI',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.4,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Divider(
                            height: 1,
                            color: Colors.white.withValues(alpha: 0.12),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'Pay to: ${_order!.payeeVpa}',
                                  style: const TextStyle(
                                    color: Color(0xFFE2E8F0),
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              IconButton(
                                icon: const Icon(
                                  Icons.copy_rounded,
                                  size: 18,
                                  color: Colors.white,
                                ),
                                tooltip: 'Copy UPI ID',
                                constraints: const BoxConstraints(
                                  minWidth: 48,
                                  minHeight: 48,
                                ),
                                onPressed: () =>
                                    _copyValue(_order!.payeeVpa, 'UPI ID'),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'Order Ref (tr): ${_order!.orderId}',
                                  style: AppTheme.tabular(
                                    const TextStyle(
                                      color: Color(0xFFCBD5E1),
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Semantics(
                                button: true,
                                label: 'Copy Order Reference',
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(999),
                                  onTap: () =>
                                      _copyValue(_order!.orderId, 'Order Ref'),
                                  child: Container(
                                    constraints: const BoxConstraints(
                                      minHeight: 48,
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 8,
                                    ),
                                    decoration: BoxDecoration(
                                      color: _obsidianPill,
                                      borderRadius: BorderRadius.circular(999),
                                      border: Border.all(
                                        color: _obsidianBorder,
                                      ),
                                    ),
                                    child: const Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.content_copy_rounded,
                                          size: 14,
                                          color: Colors.white,
                                        ),
                                        SizedBox(width: 6),
                                        Text(
                                          'Copy Ref',
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Framed Dynamic NPCI UPI QR with Electric Cobalt accent border
                  StaggeredSlideFade(
                    index: 1,
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(
                            color: _cobaltBrand,
                            width: 2.0,
                          ),
                        ),
                        child: Column(
                          children: [
                            QrImageView(
                              data: genericUri.toString(),
                              version: QrVersions.auto,
                              size: 184,
                              backgroundColor: Colors.white,
                              semanticsLabel:
                                  'Dynamic UPI QR code for ${MoneyUtils.formatInr(_order!.amountPaise)}',
                            ),
                            const SizedBox(height: 10),
                            const Text(
                              'Scan with GPay, PhonePe, Paytm or BHIM',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: _obsidianGround,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // 1-Tap Direct UPI App Launchers
                  Semantics(
                    header: true,
                    child: Text(
                      'Open UPI App Directly',
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: tokens.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: UpiAppOption.values.map((app) {
                      final isSelected = _selectedAppOption == app;
                      return SpringTapScale(
                        pressedScale: 0.96,
                        child: OutlinedButton.icon(
                          onPressed: () => _launchApp(app),
                          icon: Icon(
                            _appButtonIcon(app),
                            size: 17,
                            color: isSelected
                                ? theme.colorScheme.onPrimaryContainer
                                : tokens.textPrimary,
                          ),
                          label: Text(_appButtonLabel(app)),
                          style: OutlinedButton.styleFrom(
                            backgroundColor: isSelected
                                ? tokens.cobaltTint
                                : tokens.surface,
                            foregroundColor: isSelected
                                ? theme.colorScheme.onPrimaryContainer
                                : tokens.textPrimary,
                            side: BorderSide(
                              color: isSelected
                                  ? _cobaltBrand
                                  : tokens.hairline,
                              width: isSelected ? 1.6 : 1.1,
                            ),
                            minimumSize: const Size(64, 48),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 20),
                  Divider(height: 1, color: tokens.hairline),
                  const SizedBox(height: 16),

                  // 12-Digit UTR + AI Payment Screenshot Extraction
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Semantics(
                          header: true,
                          child: Text(
                            'Confirm Payment with 12-Digit UTR',
                            style: theme.textTheme.titleSmall?.copyWith(
                              color: tokens.textPrimary,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '$utrDigits/12',
                        style: AppTheme.tabular(
                          TextStyle(
                            color: isUtrReady
                                ? AppTheme.positiveColor(theme)
                                : tokens.textSecondary,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  // Prominent AI Screenshot UTR Auto-Extract Pill
                  Align(
                    alignment: Alignment.centerLeft,
                    child: SpringTapScale(
                      pressedScale: 0.96,
                      enabled: !_isScanningProof &&
                          !_isSubmitting &&
                          _order!.status != PaymentOrderStatus.verified,
                      child: FilledButton.tonalIcon(
                        onPressed: _isScanningProof ||
                                _isSubmitting ||
                                _order!.status == PaymentOrderStatus.verified
                            ? null
                            : _scanPaymentScreenshot,
                        icon: _isScanningProof
                            ? const ExcludeSemantics(
                                child: SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                ),
                              )
                            : const Icon(
                                Icons.document_scanner_outlined,
                                size: 18,
                              ),
                        label: Text(
                          _isScanningProof
                              ? 'Reading Screenshot...'
                              : 'Scan Payment Screenshot (AI)',
                        ),
                        style: FilledButton.styleFrom(
                          backgroundColor: tokens.cobaltTint,
                          foregroundColor: theme.colorScheme.onPrimaryContainer,
                          minimumSize: const Size(48, 48),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 10,
                          ),
                          shape: const StadiumBorder(),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),

                  TextField(
                    controller: _utrController,
                    enabled: !_isSubmitting &&
                        _order!.status != PaymentOrderStatus.verified,
                    keyboardType: TextInputType.number,
                    style: AppTheme.tabular(
                      TextStyle(
                        color: tokens.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.6,
                      ),
                    ),
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(12),
                    ],
                    decoration: InputDecoration(
                      labelText: '12-digit UPI Ref / UTR Number',
                      hintText: 'e.g. 436198204112',
                      helperText:
                          'Found in GPay, PhonePe, or Paytm transaction details.',
                      suffixIcon: IconButton(
                        tooltip: 'Read UTR from screenshot with AI',
                        constraints: const BoxConstraints(
                          minWidth: 48,
                          minHeight: 48,
                        ),
                        onPressed: _isScanningProof || _isSubmitting
                            ? null
                            : _scanPaymentScreenshot,
                        icon: _isScanningProof
                            ? const ExcludeSemantics(
                                child: SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                ),
                              )
                            : const Icon(Icons.auto_awesome_rounded),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),

                  SafeAnimatedSize(
                    curve: Curves.easeOutCubic,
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
                              key: ValueKey(_errorMessage),
                              padding: const EdgeInsets.only(bottom: 10),
                              child: AccessibleErrorBanner(
                                message: _errorMessage!,
                              ),
                            ),
                    ),
                  ),
                  SafeAnimatedSize(
                    curve: Curves.easeOutCubic,
                    alignment: Alignment.topCenter,
                    child: AnimatedSwitcher(
                      duration: disableAnimations
                          ? Duration.zero
                          : const Duration(milliseconds: 220),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      child: _successMessage == null
                          ? const SizedBox.shrink()
                          : Padding(
                              key: ValueKey(_successMessage),
                              padding: const EdgeInsets.only(bottom: 10),
                              child: AccessibleStatusBanner(
                                message: _successMessage!,
                                isSuccess: true,
                              ),
                            ),
                    ),
                  ),

                  SpringTapScale(
                    springWhenNoCallback: true,
                    enabled: !(_isSubmitting ||
                        _order!.status == PaymentOrderStatus.verified),
                    child: FilledButton.icon(
                      onPressed: _isSubmitting ||
                              _order!.status == PaymentOrderStatus.verified
                          ? null
                          : _submitUtr,
                      icon: _isSubmitting
                          ? const ExcludeSemantics(
                              child: SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                            )
                          : Icon(
                              _order!.status == PaymentOrderStatus.verified
                                  ? Icons.verified_rounded
                                  : Icons.verified_user_outlined,
                            ),
                      label: Text(
                        _order!.status == PaymentOrderStatus.verified
                            ? 'Verified & Pro Activated'
                            : (_isSubmitting
                                ? 'Verifying UTR...'
                                : 'Verify & Activate Pro'),
                      ),
                      style: FilledButton.styleFrom(
                        backgroundColor:
                            isDark ? Colors.white : _obsidianGround,
                        foregroundColor:
                            isDark ? _obsidianGround : Colors.white,
                        minimumSize: const Size.fromHeight(52),
                        shape: const StadiumBorder(),
                      ),
                    ),
                  ),

                  if (kDebugMode &&
                      _order!.status != PaymentOrderStatus.verified) ...[
                    const SizedBox(height: 10),
                    TextButton.icon(
                      onPressed: _isSubmitting ? null : _debugVerifySandbox,
                      style: TextButton.styleFrom(
                        minimumSize: const Size(48, 48),
                      ),
                      icon: Icon(
                        Icons.bug_report_outlined,
                        color: AppTheme.positiveColor(theme),
                      ),
                      label: const Text(
                        'Debug Sandbox: Simulate Webhook Approval',
                      ),
                    ),
                  ],
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
