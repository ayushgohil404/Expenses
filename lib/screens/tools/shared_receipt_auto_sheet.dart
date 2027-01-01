import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../services/upi_receipt_parser.dart';

import 'package:material_ui/material_ui.dart';

import '../../models/app_user.dart';
import '../../models/expense.dart';
import '../../models/expense_draft.dart';
import '../../services/share_to_track_service.dart';
import '../../services/voice_assistant_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/money_utils.dart';
import '../../widgets/accessible_banners.dart';
import '../../widgets/monetra_kit.dart';
import '../../widgets/motion_primitives.dart';

/// Auto-detects INR expense details from an OS-shared screenshot or payment
/// text ("Share to Track"), letting the user 1-tap auto-add or open in Editor.
class SharedReceiptAutoSheet extends StatefulWidget {
  final SharedExpensePayload payload;
  final AppUser currentUser;
  final Future<ExpenseDraft?> Function(Uint8List bytes, String? mimeType)
  onParseImageBytes;
  final Future<ExpenseDraft?> Function(String text) onParseText;
  final Future<void> Function(Expense expense) onSaveExpense;
  final String Function() generateExpenseId;
  final ValueChanged<ExpenseDraft?> onOpenEditor;
  final VoidCallback? onOpenProPlan;
  final VoiceAssistantService? voiceService;

  const SharedReceiptAutoSheet({
    super.key,
    required this.payload,
    required this.currentUser,
    required this.onParseImageBytes,
    required this.onParseText,
    required this.onSaveExpense,
    required this.generateExpenseId,
    required this.onOpenEditor,
    this.onOpenProPlan,
    this.voiceService,
  });

  static Future<void> show(
    BuildContext context, {
    required SharedExpensePayload payload,
    required AppUser currentUser,
    required Future<ExpenseDraft?> Function(Uint8List bytes, String? mimeType)
    onParseImageBytes,
    required Future<ExpenseDraft?> Function(String text) onParseText,
    required Future<void> Function(Expense expense) onSaveExpense,
    required String Function() generateExpenseId,
    required ValueChanged<ExpenseDraft?> onOpenEditor,
    VoidCallback? onOpenProPlan,
    VoiceAssistantService? voiceService,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => SharedReceiptAutoSheet(
        payload: payload,
        currentUser: currentUser,
        onParseImageBytes: onParseImageBytes,
        onParseText: onParseText,
        onSaveExpense: onSaveExpense,
        generateExpenseId: generateExpenseId,
        onOpenEditor: onOpenEditor,
        onOpenProPlan: onOpenProPlan,
        voiceService: voiceService,
      ),
    );
  }

  @override
  State<SharedReceiptAutoSheet> createState() => _SharedReceiptAutoSheetState();
}

class _SharedReceiptAutoSheetState extends State<SharedReceiptAutoSheet> {
  bool _parsing = true;
  bool _saving = false;
  bool _saved = false;
  ExpenseDraft? _draft;
  bool _needsPermission = false;
  late final String _expenseId = widget.generateExpenseId();
  String get _permissionKey =>
      'receipt_ai_consent_v2_${widget.currentUser.uid}';

  Future<bool> _canScan() async {
    try {
      return (await SharedPreferences.getInstance()).getBool(_permissionKey) ==
          true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _allowScan() async {
    if (!_needsPermission) return;
    setState(() {
      _needsPermission = false;
      _parsing = true;
    });
    try {
      await (await SharedPreferences.getInstance()).setBool(
        _permissionKey,
        true,
      );
    } catch (_) {
      // This scan was explicitly requested, even if preferences cannot be saved.
    }
    if (mounted) await _detectSharedExpense(approved: true);
  }

  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    unawaited(_detectSharedExpense());
  }

  Future<void> _detectSharedExpense({bool approved = false}) async {
    setState(() {
      _parsing = true;
      _errorMessage = null;
    });

    try {
      final payload = widget.payload;
      final text = payload.sharedText ?? '';
      if (payload.error != null) throw Exception(payload.error);
      if (UpiReceiptParser.blocked(text)) {
        throw Exception(
          'This may not be a completed outgoing payment. Check its status before entering an expense.',
        );
      }
      if (UpiReceiptParser.usesRupees(text) &&
          MoneyUtils.currencyCode != 'INR') {
        throw Exception(
          'This payment is in INR. Your ledger uses ${MoneyUtils.currencyCode}. Enter a converted amount manually.',
        );
      }
      ExpenseDraft? parsed = UpiReceiptParser.parse(text, payload.receivedAt);
      if (parsed == null) {
        if (!approved && !await _canScan()) {
          if (!mounted) return;
          setState(() {
            _parsing = false;
            _needsPermission = true;
          });
          return;
        }
        if (!mounted) return;
        if (payload.hasImage) {
          final bytes = await payload.readImageBytes();
          if (!mounted) return;
          if (bytes != null && bytes.isNotEmpty) {
            parsed = await widget.onParseImageBytes(bytes, payload.mimeType);
          }
        } else if (payload.hasText) {
          parsed = await widget.onParseText(text);
        }
      }
      if (parsed == null) {
        throw Exception('No payment details found. Enter them manually.');
      }
      if (!mounted) return;
      setState(() {
        _draft = parsed;
        _parsing = false;
      });

      if ((parsed.totalPaise ?? 0) > 0) {
        final amount = MoneyUtils.formatInr(parsed.totalPaise!);
        final title = parsed.title ?? 'expense';
        unawaited(
          widget.voiceService?.speak(
                'Detected $title for $amount. Check the details, then confirm to save.',
              ) ??
              Future<void>.value(),
        );
      }
    } catch (error) {
      if (!mounted) return;
      final clean = error
          .toString()
          .replaceFirst(RegExp(r'^Exception:\s*'), '')
          .trim();
      setState(() {
        _parsing = false;
        _errorMessage = clean.isNotEmpty
            ? clean
            : 'Could not auto-detect details from the shared item.';
      });
    }
  }

  Future<void> _autoAdd() async {
    final draft = _draft;
    if (draft == null || (draft.totalPaise ?? 0) <= 0 || _saving || _saved) {
      return;
    }

    setState(() {
      _saving = true;
      _errorMessage = null;
    });

    try {
      final myUid = widget.currentUser.uid;
      final paise = draft.totalPaise!;
      final expense = Expense(
        id: _expenseId,
        title: (draft.title ?? '').trim().isNotEmpty
            ? draft.title!.trim()
            : 'Shared Expense',
        totalPaise: paise,
        category: draft.category ?? ExpenseCategory.other,
        createdAt: draft.expenseDate ?? widget.payload.receivedAt,
        isSplit: false,
        paidByUid: myUid,
        splitMode: SplitMode.parts,
        participantIds: <String>[myUid],
        shares: <String, int>{myUid: paise},
      );

      await widget.onSaveExpense(expense);
      if (!mounted) return;
      unawaited(HapticFeedback.mediumImpact());
      setState(() {
        _saving = false;
        _saved = true;
      });
      await Future<void>.delayed(const Duration(milliseconds: 520));
      if (mounted) {
        Navigator.pop(context);
        AnimatedSuccessOverlay.show(
          context,
          message: 'Saved "${expense.title}"!',
        );
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _errorMessage = error
            .toString()
            .replaceFirst(RegExp(r'^Exception:\s*'), '')
            .trim();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTheme.tokensOf(context);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final hasValidAmount = (_draft?.totalPaise ?? 0) > 0;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + bottomInset),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                BunnyMascotStage(
                  voice: widget.voiceService,
                  pose: BunnyMascotPose.voiceGuide,
                  size: 54,
                  circular: true,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Share to Track',
                        style: TextStyle(
                          color: tokens.textPrimary,
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.4,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _parsing
                            ? 'Reading your receipt…'
                            : 'Check the details before saving.',
                        style: TextStyle(
                          color: tokens.textSecondary,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            if (widget.payload.hasImage) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 160),
                  child: Image.file(
                    File(widget.payload.imagePath!),
                    fit: BoxFit.contain,
                    cacheWidth: 720,
                    errorBuilder: (context, error, stack) =>
                        const SizedBox.shrink(),
                  ),
                ),
              ),
              const SizedBox(height: 14),
            ] else if (widget.payload.hasText) ...[
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: tokens.canvas,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: tokens.hairline),
                ),
                child: Text(
                  widget.payload.sharedText!,
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: tokens.textSecondary, fontSize: 13),
                ),
              ),
              const SizedBox(height: 14),
            ],

            if (_parsing) ...[
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: tokens.obsidian,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: const Row(
                  children: [
                    SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: Colors.white,
                      ),
                    ),
                    SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Reading merchant, amount and category…',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ] else ...[
              if (_needsPermission) ...[
                const Text(
                  'Scan shared receipts with AI?',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
                ),
                const SizedBox(height: 8),
                const Text(
                  'When local reading cannot fill the fields, Monetra sends shared receipt images or text, including visible payment details, to Google Gemini or, if unavailable, Groq via Vercel. This choice also applies to future shares on this device. You can enter details manually instead.',
                ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: _allowScan,
                  child: const Text('Allow AI and scan'),
                ),
                const SizedBox(height: 8),
              ],
              if (_errorMessage != null) ...[
                AccessibleErrorBanner(message: _errorMessage!),
                const SizedBox(height: 12),
              ],
              if (_draft != null) ...[
                TextFormField(
                  initialValue: _draft!.title,
                  enabled: !_saving && !_saved,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Paid to',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (value) => setState(
                    () => _draft = _draft!.copyWith(title: value.trim()),
                  ),
                ),
                const SizedBox(height: 14),
                TextFormField(
                  initialValue: hasValidAmount
                      ? MoneyUtils.formatForInput(_draft!.totalPaise!)
                      : '',
                  enabled: !_saving && !_saved,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: 'Amount (${MoneyUtils.currencyCode})',
                    border: const OutlineInputBorder(),
                    errorText: hasValidAmount
                        ? null
                        : 'Enter a positive amount',
                  ),
                  onChanged: (value) => setState(
                    () => _draft = _draft!.copyWith(
                      totalPaise:
                          MoneyUtils.parseAmountToMinorUnits(value) ?? 0,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<ExpenseCategory>(
                  initialValue: _draft!.category ?? ExpenseCategory.other,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Category',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (final category in ExpenseCategory.values)
                      DropdownMenuItem(
                        value: category,
                        child: Text(
                          category.name[0].toUpperCase() +
                              category.name.substring(1),
                        ),
                      ),
                  ],
                  onChanged: _saving || _saved
                      ? null
                      : (value) => setState(
                          () => _draft = _draft!.copyWith(category: value),
                        ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Personal expense · ${MaterialLocalizations.of(context).formatMediumDate(_draft!.expenseDate ?? widget.payload.receivedAt)}',
                ),
              ],
              const SizedBox(height: 14),

              if (hasValidAmount && _draft!.isSplit != true) ...[
                MonetraProgressButton(
                  label:
                      'Confirm & add ${MoneyUtils.formatInr(_draft!.totalPaise!)}',
                  loadingLabel: 'Saving...',
                  isLoading: _saving,
                  isSuccess: _saved,
                  icon: Icons.check_rounded,
                  onPressed: _autoAdd,
                ),
                const SizedBox(height: 10),
              ],
              OutlinedButton.icon(
                onPressed: _saving || _saved
                    ? null
                    : () {
                        Navigator.pop(context);
                        widget.onOpenEditor(_draft);
                      },
                icon: const Icon(Icons.tune_rounded),
                label: Text(
                  hasValidAmount
                      ? 'Edit or Split with Friends'
                      : 'Enter Details',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
