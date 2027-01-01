import 'dart:async';

import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/app_user.dart';
import '../../models/expense.dart';
import '../../models/expense_draft.dart';
import '../../theme/app_theme.dart';
import '../../utils/money_utils.dart';
import '../../utils/split_calculator.dart';
import '../../widgets/accessible_banners.dart';
import '../../widgets/monetra_kit.dart';
import '../../widgets/motion_primitives.dart';
import '../../widgets/split_inputs_section.dart';

export '../../models/expense_draft.dart';

/// Returned back to HomeScreen via `Navigator.pop(context, result)` so caller
/// knows whether the user saved an expense or deleted an existing one.
class ExpenseFormResult {
  final Expense? savedExpense;
  final String? deletedExpenseId;

  const ExpenseFormResult.saved(this.savedExpense) : deletedExpenseId = null;
  const ExpenseFormResult.deleted(this.deletedExpenseId) : savedExpense = null;
}

/// Unified Monetra screen for adding, AI-reviewing, or editing Personal & Split expenses.
class AddEditExpenseScreen extends StatefulWidget {
  final AppUser currentUser;
  final List<AppUser> availableFriends;
  final bool initialIsSplit;
  final Expense? existingExpense;
  final ExpenseDraft? aiDraft;

  final Future<AppUser?> Function(
    BuildContext context,
    List<AppUser> alreadySelected,
  )?
  onPickFriend;

  /// Legacy single-callback receipt uploader (defaults to Gallery).
  final Future<String?> Function()? onAttachReceipt;

  /// Source-aware receipt uploader (Camera or Gallery).
  final Future<String?> Function(ImageSource source)? onAttachReceiptWithSource;

  /// When provided, save & delete execute BEFORE popping so errors keep user
  /// input intact and offer retry.
  final Future<void> Function(Expense expense)? onSaveExpense;
  final Future<void> Function(String expenseId)? onDeleteExpense;

  /// Optional ID generator (e.g. `ExpenseService.generateExpenseId`).
  final String Function()? generateExpenseId;

  const AddEditExpenseScreen({
    super.key,
    required this.currentUser,
    this.availableFriends = const [],
    this.initialIsSplit = false,
    this.existingExpense,
    this.aiDraft,
    this.onPickFriend,
    this.onAttachReceipt,
    this.onAttachReceiptWithSource,
    this.onSaveExpense,
    this.onDeleteExpense,
    this.generateExpenseId,
  });

  @override
  State<AddEditExpenseScreen> createState() => _AddEditExpenseScreenState();
}

class _AddEditExpenseScreenState extends State<AddEditExpenseScreen> {
  final _formKey = GlobalKey<FormState>();
  final _titleFocusNode = FocusNode();
  final _amountFocusNode = FocusNode();
  final _titleFieldKey = GlobalKey();
  final _amountFieldKey = GlobalKey();

  late final TextEditingController _titleController;
  late final TextEditingController _amountController;

  late bool _isSplit;
  late ExpenseCategory _category;
  late DateTime _expenseDate;
  late String _paidByUid;
  late SplitMode _splitMode;
  late List<AppUser> _participants;
  late Map<String, double> _splitInputs;
  String? _receiptUrl;
  late List<String> _unmatchedHints;

  bool _isUploadingReceipt = false;
  bool _isSaving = false;
  bool _isDeleting = false;
  bool _isStarred = false;
  bool _hasUnsavedChanges = false;
  String? _actionError;

  bool get _isEditing => widget.existingExpense != null;
  bool get _isFromAi => widget.aiDraft != null;
  bool get _isBusy => _isSaving || _isDeleting;

  int get _currentTotalPaise =>
      MoneyUtils.parseRupeesToPaise(_amountController.text) ?? 0;

  @override
  void initState() {
    super.initState();

    final existing = widget.existingExpense;
    final draft = widget.aiDraft;

    _titleController = TextEditingController(
      text: existing?.title ?? draft?.title ?? '',
    );

    final initialPaise = existing?.totalPaise ?? draft?.totalPaise;
    _amountController = TextEditingController(
      text: initialPaise != null && initialPaise > 0
          ? MoneyUtils.formatForInput(initialPaise)
          : '',
    );

    _isSplit = existing?.isSplit ?? draft?.isSplit ?? widget.initialIsSplit;
    _category = existing?.category ?? draft?.category ?? ExpenseCategory.food;
    _expenseDate = existing?.createdAt ?? draft?.expenseDate ?? DateTime.now();
    _receiptUrl = existing?.receiptUrl ?? draft?.receiptUrl;
    _unmatchedHints = List<String>.from(
      draft?.unmatchedParticipantNames ?? const [],
    );

    _participants = _buildInitialParticipants(existing, draft);

    _paidByUid =
        existing?.paidByUid ?? draft?.paidByUid ?? widget.currentUser.uid;
    if (!_participants.any((u) => u.uid == _paidByUid)) {
      _paidByUid = _participants.first.uid;
    }

    _initializeSplitState(existing, draft);
    _hasUnsavedChanges = _isFromAi;
  }

  List<AppUser> _buildInitialParticipants(
    Expense? existing,
    ExpenseDraft? draft,
  ) {
    if (existing != null) {
      final knownByUid = <String, AppUser>{
        widget.currentUser.uid: widget.currentUser,
        for (final f in widget.availableFriends) f.uid: f,
      };

      return existing.participantIds.map((uid) {
        return knownByUid[uid] ??
            AppUser(uid: uid, email: '', displayName: 'Split Member');
      }).toList();
    }

    if (draft?.participants != null && draft!.participants!.isNotEmpty) {
      final list = List<AppUser>.from(draft.participants!);
      if (!list.any((u) => u.uid == widget.currentUser.uid)) {
        list.insert(0, widget.currentUser);
      }
      return list;
    }

    return [widget.currentUser];
  }

  void _initializeSplitState(Expense? existing, ExpenseDraft? draft) {
    final uids = _participants.map((u) => u.uid).toList();

    if (existing != null && existing.isSplit) {
      if (existing.splitInputs != null &&
          existing.splitMode != null &&
          uids.every((id) => existing.splitInputs!.containsKey(id))) {
        _splitMode = existing.splitMode!;
        _splitInputs = {
          for (final uid in uids) uid: existing.splitInputs![uid]!,
        };
        return;
      }

      final values = [for (final uid in uids) existing.sharePaiseFor(uid)];
      final minShare = values.isEmpty
          ? 0
          : values.reduce((a, b) => a < b ? a : b);
      final maxShare = values.isEmpty
          ? 0
          : values.reduce((a, b) => a > b ? a : b);
      final looksEqual = (maxShare - minShare) <= 1 && minShare > 0;

      if (existing.splitMode == SplitMode.parts && looksEqual) {
        _splitMode = SplitMode.parts;
        _splitInputs = SplitCalculator.defaultParts(uids);
      } else {
        _splitMode = SplitMode.amount;
        _splitInputs = {
          for (final uid in uids) uid: existing.sharePaiseFor(uid) / 100,
        };
      }
      return;
    }

    _splitMode = draft?.splitMode ?? SplitMode.parts;
    if (draft?.splitInputs != null &&
        uids.every((id) => draft!.splitInputs!.containsKey(id))) {
      _splitInputs = {for (final uid in uids) uid: draft!.splitInputs![uid]!};
    } else {
      _splitInputs = _defaultsForMode(_splitMode, uids);
    }
  }

  Map<String, double> _defaultsForMode(SplitMode mode, List<String> uids) {
    switch (mode) {
      case SplitMode.parts:
        return SplitCalculator.defaultParts(uids);
      case SplitMode.percentage:
        return SplitCalculator.defaultPercentages(uids);
      case SplitMode.amount:
        return SplitCalculator.defaultAmountsInRupees(
          totalPaise: _currentTotalPaise,
          participantIds: uids,
        );
    }
  }

  @override
  void dispose() {
    _titleFocusNode.dispose();
    _amountFocusNode.dispose();
    _titleController.dispose();
    _amountController.dispose();
    super.dispose();
  }

  void _markDirty() {
    if (!_hasUnsavedChanges) {
      _hasUnsavedChanges = true;
    }
  }

  void _onSplitModeChanged(SplitMode newMode) {
    final uids = _participants.map((u) => u.uid).toList();
    setState(() {
      _markDirty();
      _splitMode = newMode;
      _splitInputs = _defaultsForMode(newMode, uids);
    });
  }

  Future<void> _addFriend() async {
    if (_isBusy) return;
    AppUser? picked;

    if (widget.onPickFriend != null) {
      picked = await widget.onPickFriend!(context, _participants);
    } else {
      picked = await _showSimpleFriendDialog();
    }

    if (!mounted || picked == null) return;
    if (_participants.any((u) => u.uid == picked!.uid)) return;

    setState(() {
      _markDirty();
      _participants = [..._participants, picked!];
      _unmatchedHints.removeWhere((hint) => picked!.matchesFriendSearch(hint));
      final uids = _participants.map((u) => u.uid).toList();
      if (_splitMode == SplitMode.parts) {
        _splitInputs = {..._splitInputs, picked.uid: 1.0};
      } else {
        _splitInputs = _defaultsForMode(_splitMode, uids);
      }
    });
  }

  void _removeParticipant(AppUser user) {
    if (user.uid == widget.currentUser.uid || _isBusy) return;

    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _markDirty();
      _participants = _participants.where((u) => u.uid != user.uid).toList();
      final uids = _participants.map((u) => u.uid).toList();

      if (_paidByUid == user.uid) {
        _paidByUid = widget.currentUser.uid;
      }

      if (_splitMode == SplitMode.parts) {
        final copy = Map<String, double>.from(_splitInputs)..remove(user.uid);
        _splitInputs = copy;
      } else {
        _splitInputs = _defaultsForMode(_splitMode, uids);
      }
    });
  }

  Future<AppUser?> _showSimpleFriendDialog() async {
    final remaining = widget.availableFriends
        .where((f) => !_participants.any((p) => p.uid == f.uid))
        .toList();

    return showDialog<AppUser>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Add Friend to Split'),
        content: remaining.isEmpty
            ? const Text('All available friends are already added.')
            : SizedBox(
                width: double.maxFinite,
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: remaining.length,
                  itemBuilder: (context, index) {
                    final friend = remaining[index];
                    return ListTile(
                      title: Text(friend.displayName),
                      subtitle: Text(friend.handleLabel),
                      onTap: () => Navigator.pop(context, friend),
                    );
                  },
                ),
              ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _pickDate() async {
    if (_isBusy) return;
    unawaited(HapticFeedback.selectionClick());
    final picked = await showDatePicker(
      context: context,
      initialDate: _expenseDate,
      firstDate: DateTime(2015),
      lastDate: DateTime.now().add(const Duration(days: 1)),
    );
    if (!mounted || picked == null) return;
    setState(() {
      _markDirty();
      _expenseDate = DateTime(
        picked.year,
        picked.month,
        picked.day,
        _expenseDate.hour,
        _expenseDate.minute,
      );
    });
  }

  Future<void> _attachReceiptFromSource(ImageSource source) async {
    if (_isUploadingReceipt || _isBusy) return;
    if (widget.onAttachReceiptWithSource == null &&
        widget.onAttachReceipt == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Receipt upload is unavailable in offline demo mode.'),
        ),
      );
      return;
    }

    final approved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Upload a receipt?'),
        scrollable: true,
        content: const Text(
          'Cloudinary stores the photo. Anyone with the link can view it, including people on this bill. Removing the link does not erase the hosted file. Avoid private details.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Choose photo'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;
    unawaited(HapticFeedback.lightImpact());
    setState(() {
      _isUploadingReceipt = true;
      _actionError = null;
    });

    try {
      final url = widget.onAttachReceiptWithSource != null
          ? await widget.onAttachReceiptWithSource!(source)
          : await widget.onAttachReceipt!();
      if (!mounted) return;
      if (url != null) {
        setState(() {
          _markDirty();
          _receiptUrl = url;
        });
      }
    } catch (error) {
      if (!mounted) return;
      final msg = error
          .toString()
          .replaceFirst(RegExp(r'^Exception:\s*'), '')
          .trim();
      setState(() {
        _actionError = msg.isNotEmpty ? msg : 'Could not upload receipt photo.';
      });
    } finally {
      if (mounted) {
        setState(() => _isUploadingReceipt = false);
      }
    }
  }

  void _openFullScreenReceipt() {
    if (_receiptUrl == null) return;
    unawaited(
      showDialog<void>(
        context: context,
        builder: (ctx) => Dialog.fullscreen(
          child: Scaffold(
            appBar: AppBar(
              title: const Text('Receipt Preview'),
              leading: IconButton(
                icon: const Icon(Icons.close),
                tooltip: 'Close preview',
                onPressed: () => Navigator.pop(ctx),
              ),
            ),
            body: InteractiveViewer(
              minScale: 0.7,
              maxScale: 4.5,
              child: Center(
                child: Image.network(
                  _receiptUrl!,
                  semanticLabel: 'Full-screen expense receipt photo',
                  loadingBuilder: (context, child, progress) {
                    if (progress == null) return child;
                    return const Center(child: CircularProgressIndicator());
                  },
                  errorBuilder: (_, _, _) => const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('Receipt image unavailable offline.'),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _saveExpense() async {
    if (_isBusy) return;

    final amountPaiseParsed = MoneyUtils.parseRupeesToPaise(
      _amountController.text,
    );
    final amountValid = amountPaiseParsed != null && amountPaiseParsed > 0;
    final titleValid = _titleController.text.trim().isNotEmpty;

    if (!_formKey.currentState!.validate()) {
      if (!amountValid) {
        _amountFocusNode.requestFocus();
        if (_amountFieldKey.currentContext != null) {
          await Scrollable.ensureVisible(
            _amountFieldKey.currentContext!,
            duration: const Duration(milliseconds: 220),
          );
        }
      } else if (!titleValid) {
        _titleFocusNode.requestFocus();
        if (_titleFieldKey.currentContext != null) {
          await Scrollable.ensureVisible(
            _titleFieldKey.currentContext!,
            duration: const Duration(milliseconds: 220),
          );
        }
      }
      return;
    }

    final totalPaise = _currentTotalPaise;
    final title = _titleController.text.trim();

    late final List<String> participantIds;
    late final Map<String, int> shares;
    late final String paidByUid;
    SplitMode? savedSplitMode;
    Map<String, double>? savedSplitInputs;

    if (!_isSplit) {
      participantIds = [widget.currentUser.uid];
      shares = {widget.currentUser.uid: totalPaise};
      paidByUid = widget.currentUser.uid;
      savedSplitMode = null;
      savedSplitInputs = null;
    } else {
      participantIds = _participants.map((u) => u.uid).toList();
      final result = SplitCalculator.calculate(
        totalPaise: totalPaise,
        mode: _splitMode,
        participantIds: participantIds,
        inputs: _splitInputs,
      );

      if (!result.isValid) {
        setState(() {
          _actionError = result.errorMessage ?? 'Fix split values first.';
        });
        return;
      }

      shares = result.shares;
      paidByUid = _paidByUid;
      savedSplitMode = _splitMode;
      savedSplitInputs = Map<String, double>.from(_splitInputs);
    }

    final expenseId =
        widget.existingExpense?.id ?? widget.generateExpenseId?.call() ?? '';

    final expense = Expense(
      id: expenseId,
      title: title,
      totalPaise: totalPaise,
      category: _category,
      createdAt: _expenseDate,
      receiptUrl: _receiptUrl,
      isSplit: _isSplit,
      paidByUid: paidByUid,
      splitMode: savedSplitMode,
      participantIds: participantIds,
      shares: shares,
      splitInputs: savedSplitInputs,
      isSettlement: widget.existingExpense?.isSettlement ?? false,
      createdByUid:
          widget.existingExpense?.createdByUid ?? widget.currentUser.uid,
    );

    unawaited(HapticFeedback.mediumImpact());

    if (widget.onSaveExpense == null) {
      _hasUnsavedChanges = false;
      Navigator.pop(context, ExpenseFormResult.saved(expense));
      return;
    }

    setState(() {
      _isSaving = true;
      _actionError = null;
    });

    try {
      await widget.onSaveExpense!(expense);
      if (!mounted) return;
      _hasUnsavedChanges = false;
      Navigator.pop(context, ExpenseFormResult.saved(expense));
    } catch (error) {
      if (!mounted) return;
      final msg = error
          .toString()
          .replaceFirst(RegExp(r'^Exception:\s*'), '')
          .trim();
      setState(() {
        _actionError = msg.isNotEmpty
            ? msg
            : 'Could not save expense. Please try again.';
      });
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  Future<void> _performDeleteExisting() async {
    final existing = widget.existingExpense;
    if (existing == null || _isBusy) return;

    if (widget.onDeleteExpense == null) {
      _hasUnsavedChanges = false;
      Navigator.pop(context, ExpenseFormResult.deleted(existing.id));
      return;
    }

    setState(() {
      _isDeleting = true;
      _actionError = null;
    });

    try {
      await widget.onDeleteExpense!(existing.id);
      if (!mounted) return;
      _hasUnsavedChanges = false;
      Navigator.pop(context, ExpenseFormResult.deleted(existing.id));
    } catch (error) {
      if (!mounted) return;
      final msg = error
          .toString()
          .replaceFirst(RegExp(r'^Exception:\s*'), '')
          .trim();
      setState(() {
        _actionError = msg.isNotEmpty
            ? msg
            : 'Could not delete expense. Please try again.';
      });
    } finally {
      if (mounted) {
        setState(() => _isDeleting = false);
      }
    }
  }

  Future<void> _confirmDelete() async {
    final existing = widget.existingExpense;
    if (existing == null || _isBusy) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Expense?'),
        content: Text(
          existing.isSolo
              ? 'This will remove "${existing.title}" completely.'
              : 'This is a shared split. Deleting it will remove "${existing.title}" for all participants.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;
    await _performDeleteExisting();
  }

  Future<void> _handleDiscardPrompt() async {
    if (!_hasUnsavedChanges || _isBusy) {
      if (mounted) Navigator.pop(context);
      return;
    }
    final discard = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Discard changes?'),
        content: const Text(
          'You have unsaved changes on this expense. Leave without saving?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep editing'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    if (discard == true && mounted) {
      Navigator.pop(context);
    }
  }

  IconData _categoryIcon(ExpenseCategory category) {
    switch (category) {
      case ExpenseCategory.food:
        return Icons.restaurant_outlined;
      case ExpenseCategory.travel:
        return Icons.directions_car_filled_outlined;
      case ExpenseCategory.shopping:
        return Icons.shopping_bag_outlined;
      case ExpenseCategory.bills:
        return Icons.bolt_outlined;
      case ExpenseCategory.entertainment:
        return Icons.movie_outlined;
      case ExpenseCategory.other:
        return Icons.category_outlined;
    }
  }

  String _formatDateLabel(DateTime dt) {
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
    return '${dt.day} ${months[dt.month - 1]} ${dt.year}';
  }

  String _initialFor(AppUser user) {
    final trimmed = user.displayName.trim();
    if (trimmed.isNotEmpty) return trimmed[0].toUpperCase();
    if (user.email.isNotEmpty) return user.email[0].toUpperCase();
    return '?';
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTheme.tokensOf(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final participantIds = _participants.map((u) => u.uid).toList();

    final splitResult = SplitCalculator.calculate(
      totalPaise: _currentTotalPaise,
      mode: _splitMode,
      participantIds: participantIds,
      inputs: _splitInputs,
    );

    final focalBg = isDark ? tokens.obsidianSurface : tokens.obsidian;
    final focalBorder = isDark ? tokens.hairline : tokens.obsidianSurface;

    return PopScope(
      canPop: !_hasUnsavedChanges && !_isBusy,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          unawaited(_handleDiscardPrompt());
        }
      },
      child: Scaffold(
        backgroundColor: tokens.canvas,
        appBar: AppBar(
          title: Text(
            _isEditing
                ? 'Edit Expense'
                : (_isFromAi ? 'Review AI Expense' : 'New Expense'),
          ),
          actions: [
            LiquidHeartButton(
              selected: _isStarred,
              onChanged: (v) => setState(() => _isStarred = v),
              semanticLabel: 'Mark expense important',
            ),
            if (_isEditing)
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: _isDeleting
                    ? const SizedBox(
                        width: 48,
                        height: 48,
                        child: Center(
                          child: SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        ),
                      )
                    : MonetraHeaderIconButton(
                        icon: Icons.delete_outline_rounded,
                        tooltip: 'Delete expense',
                        onPressed: _isBusy ? null : _confirmDelete,
                      ),
              ),
          ],
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: Form(
                key: _formKey,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
                  children: [
                    if (_isEditing &&
                        widget.existingExpense!.id.isNotEmpty) ...[
                      Row(
                        children: [
                          Hero(
                            tag: 'expense_badge_${widget.existingExpense!.id}',
                            child: Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                color: widget.existingExpense!.isSettlement
                                    ? tokens.positiveBg
                                    : tokens.cobaltTint,
                                shape: BoxShape.circle,
                              ),
                              alignment: Alignment.center,
                              child: Icon(
                                widget.existingExpense!.isSettlement
                                    ? Icons.handshake_outlined
                                    : _categoryIcon(_category),
                                size: 18,
                                color: widget.existingExpense!.isSettlement
                                    ? tokens.positive
                                    : tokens.cobalt,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              widget.existingExpense!.isSettlement
                                  ? 'Editing settlement entry'
                                  : 'Editing ${_category.name[0].toUpperCase()}${_category.name.substring(1)} expense',
                              style: TextStyle(
                                color: tokens.textSecondary,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                    ],

                    if (_isFromAi) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: tokens.surface,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: tokens.hairline),
                        ),
                        child: Row(
                          children: [
                            const BunnyMascotStage(
                              pose: BunnyMascotPose.calendar,
                              size: 46,
                              circular: true,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                'Bunny pre-filled this draft — confirm the amount, category, and split before saving.',
                                style: TextStyle(
                                  color: tokens.textPrimary,
                                  fontSize: 13,
                                  height: 1.35,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],

                    if (_unmatchedHints.isNotEmpty) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: tokens.cobaltTint,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: tokens.cobalt.withValues(alpha: 0.3),
                          ),
                        ),
                        child: Row(
                          children: [
                            ExcludeSemantics(
                              child: Icon(
                                Icons.person_search_outlined,
                                color: tokens.cobalt,
                                size: 20,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Spotted "${_unmatchedHints.join(', ')}". Tap Add Friend below to match by @username or email.',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                  color: isDark
                                      ? const Color(0xFFDBEAFE)
                                      : const Color(0xFF1E3A8A),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],

                    // Top Obsidian Amount Focal Block
                    Container(
                      padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
                      decoration: BoxDecoration(
                        color: focalBg,
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: focalBorder),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 10,
                            runSpacing: 8,
                            children: [
                              Text(
                                'Amount (${MoneyUtils.currencyCode})',
                                style: TextStyle(
                                  color: const Color(0xFFA1A8B8),
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Semantics(
                                button: true,
                                label:
                                    'Expense date ${_formatDateLabel(_expenseDate)}, tap to change',
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(999),
                                  onTap: _isBusy ? null : _pickDate,
                                  child: Container(
                                    constraints: const BoxConstraints(
                                      minHeight: 48,
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 8,
                                    ),
                                    decoration: BoxDecoration(
                                      color: tokens.obsidianPill,
                                      borderRadius: BorderRadius.circular(999),
                                      border: Border.all(
                                        color: const Color(0xFF2D3343),
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(
                                          Icons.calendar_today_rounded,
                                          size: 14,
                                          color: Colors.white,
                                        ),
                                        const SizedBox(width: 6),
                                        Flexible(
                                          child: Text(
                                            _formatDateLabel(_expenseDate),
                                            overflow: TextOverflow.ellipsis,
                                            style: AppTheme.tabular(
                                              const TextStyle(
                                                color: Colors.white,
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w600,
                                              ),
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
                          const SizedBox(height: 10),
                          Semantics(
                            label:
                                'Amount in ${MoneyUtils.activeCurrency.value.name}, required',
                            child: TextFormField(
                              key: _amountFieldKey,
                              controller: _amountController,
                              focusNode: _amountFocusNode,
                              enabled: !_isBusy,
                              cursorColor: tokens.cobaltLight,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              inputFormatters: [
                                FilteringTextInputFormatter.allow(
                                  RegExp(r'^\d{0,8}(\.\d{0,2})?'),
                                ),
                              ],
                              style: AppTheme.tabular(
                                const TextStyle(
                                  color: Colors.white,
                                  fontSize: 36,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -1.0,
                                  height: 1.15,
                                ),
                              ),
                              decoration: InputDecoration(
                                filled: false,
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                errorBorder: InputBorder.none,
                                focusedErrorBorder: InputBorder.none,
                                contentPadding: const EdgeInsets.symmetric(
                                  vertical: 4,
                                ),
                                prefixText:
                                    '${MoneyUtils.currencySymbol.trim()} ',
                                prefixStyle: AppTheme.tabular(
                                  TextStyle(
                                    color: tokens.cobaltLight,
                                    fontSize: 32,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                hintText: '0.00',
                                hintStyle: AppTheme.tabular(
                                  const TextStyle(
                                    color: Color(0xFF6B7280),
                                    fontSize: 36,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -1.0,
                                  ),
                                ),
                                errorStyle: const TextStyle(
                                  color: Color(0xFFFCA5A5),
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                ),
                                helperText:
                                    _isFromAi && _amountController.text.isEmpty
                                    ? 'AI could not detect the amount — please enter it'
                                    : null,
                                helperStyle: const TextStyle(
                                  color: Color(0xFFA1A8B8),
                                  fontSize: 12.5,
                                ),
                              ),
                              onChanged: (_) {
                                setState(() {
                                  _markDirty();
                                  if (_isSplit &&
                                      _splitMode == SplitMode.amount) {
                                    final uids = _participants
                                        .map((u) => u.uid)
                                        .toList();
                                    if (!_isEditing) {
                                      _splitInputs =
                                          SplitCalculator.defaultAmountsInRupees(
                                            totalPaise: _currentTotalPaise,
                                            participantIds: uids,
                                          );
                                    }
                                  }
                                });
                              },
                              validator: (value) {
                                final paise = MoneyUtils.parseRupeesToPaise(
                                  value ?? '',
                                );
                                if (paise == null || paise <= 0) {
                                  return 'Enter a valid amount greater than ${MoneyUtils.currencySymbol.trim()}0';
                                }
                                return null;
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Monetra Personal | Split Pill Segment
                    _ModePillSegment(
                      isSplit: _isSplit,
                      enabled: !_isBusy,
                      onChanged: (nextSplit) {
                        setState(() {
                          _markDirty();
                          _isSplit = nextSplit;
                        });
                      },
                    ),
                    const SizedBox(height: 18),

                    // Title Input
                    Semantics(
                      label: 'Title, required',
                      child: TextFormField(
                        key: _titleFieldKey,
                        controller: _titleController,
                        focusNode: _titleFocusNode,
                        enabled: !_isBusy,
                        maxLength: 100,
                        textInputAction: TextInputAction.done,
                        textCapitalization: TextCapitalization.sentences,
                        onChanged: (_) => _markDirty(),
                        style: TextStyle(
                          color: tokens.textPrimary,
                          fontWeight: FontWeight.w600,
                          fontSize: 15.5,
                        ),
                        decoration: InputDecoration(
                          labelText: 'Title',
                          hintText:
                              'e.g., Dinner at Aroma, Auto Ride, Groceries',
                          filled: true,
                          fillColor: tokens.surface,
                          counterText: '',
                          helperText: _isFromAi && _titleController.text.isEmpty
                              ? 'AI could not detect a title — please enter one'
                              : null,
                        ),
                        validator: (value) {
                          if (value == null || value.trim().isEmpty) {
                            return 'Please enter a title';
                          }
                          return null;
                        },
                      ),
                    ),
                    const SizedBox(height: 20),

                    // Scrollable Crisp Category Filter Pills
                    Semantics(
                      header: true,
                      child: Text(
                        'Category',
                        style: TextStyle(
                          color: tokens.textPrimary,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.2,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: ExpenseCategory.values.map((category) {
                          final label =
                              category.name[0].toUpperCase() +
                              category.name.substring(1);
                          final selected = _category == category;
                          return Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: Semantics(
                              button: true,
                              selected: selected,
                              label: '$label category',
                              child: InkWell(
                                borderRadius: BorderRadius.circular(999),
                                onTap: _isBusy
                                    ? null
                                    : () {
                                        unawaited(
                                          HapticFeedback.selectionClick(),
                                        );
                                        setState(() {
                                          _markDirty();
                                          _category = category;
                                        });
                                      },
                                child: AnimatedContainer(
                                  duration: disableAnimations
                                      ? Duration.zero
                                      : const Duration(milliseconds: 180),
                                  curve: MotionSprings.easeOutExpo,
                                  constraints: const BoxConstraints(
                                    minHeight: 48,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 10,
                                  ),
                                  decoration: BoxDecoration(
                                    color: selected
                                        ? tokens.cobalt
                                        : tokens.surface,
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(
                                      color: selected
                                          ? tokens.cobalt
                                          : tokens.hairline,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      ExcludeSemantics(
                                        child: Icon(
                                          _categoryIcon(category),
                                          size: 16,
                                          color: selected
                                              ? Colors.white
                                              : tokens.textSecondary,
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        label,
                                        style: TextStyle(
                                          color: selected
                                              ? Colors.white
                                              : tokens.textPrimary,
                                          fontWeight: selected
                                              ? FontWeight.w700
                                              : FontWeight.w600,
                                          fontSize: 13.5,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                    const SizedBox(height: 20),

                    if (_receiptUrl != null ||
                        widget.onAttachReceipt != null ||
                        widget.onAttachReceiptWithSource != null)
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: tokens.surface,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: tokens.hairline),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                ExcludeSemantics(
                                  child: Icon(
                                    Icons.receipt_long_outlined,
                                    size: 19,
                                    color: tokens.cobalt,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    _receiptUrl == null
                                        ? 'Receipt Photo'
                                        : 'Receipt Attached',
                                    style: TextStyle(
                                      color: tokens.textPrimary,
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                if (_isUploadingReceipt)
                                  const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                else if (_receiptUrl != null)
                                  IconButton(
                                    icon: const Icon(Icons.close_rounded),
                                    tooltip: 'Remove receipt',
                                    constraints: const BoxConstraints(
                                      minWidth: 48,
                                      minHeight: 48,
                                    ),
                                    onPressed: _isBusy
                                        ? null
                                        : () => setState(() {
                                            _markDirty();
                                            _receiptUrl = null;
                                          }),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 10,
                              runSpacing: 8,
                              children: [
                                OutlinedButton.icon(
                                  onPressed: (_isUploadingReceipt || _isBusy)
                                      ? null
                                      : () => _attachReceiptFromSource(
                                          ImageSource.camera,
                                        ),
                                  style: OutlinedButton.styleFrom(
                                    minimumSize: const Size(120, 46),
                                  ),
                                  icon: const Icon(
                                    Icons.photo_camera_outlined,
                                    size: 18,
                                  ),
                                  label: const Text('Camera'),
                                ),
                                OutlinedButton.icon(
                                  onPressed: (_isUploadingReceipt || _isBusy)
                                      ? null
                                      : () => _attachReceiptFromSource(
                                          ImageSource.gallery,
                                        ),
                                  style: OutlinedButton.styleFrom(
                                    minimumSize: const Size(120, 46),
                                  ),
                                  icon: const Icon(
                                    Icons.photo_library_outlined,
                                    size: 18,
                                  ),
                                  label: const Text('Gallery'),
                                ),
                              ],
                            ),
                            if (_receiptUrl != null) ...[
                              const SizedBox(height: 12),
                              InkWell(
                                onTap: _openFullScreenReceipt,
                                borderRadius: BorderRadius.circular(14),
                                child: Stack(
                                  alignment: Alignment.bottomRight,
                                  children: [
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(14),
                                      child: Image.network(
                                        _receiptUrl!,
                                        height: 148,
                                        width: double.infinity,
                                        fit: BoxFit.contain,
                                        semanticLabel: 'Attached expense receipt photo. Tap to view full screen.',
                                        loadingBuilder:
                                            (context, child, progress) {
                                              if (progress == null) {
                                                return child;
                                              }
                                              return const SizedBox(
                                                height: 148,
                                                child: Center(
                                                  child:
                                                      CircularProgressIndicator(),
                                                ),
                                              );
                                            },
                                        errorBuilder: (_, _, _) => Padding(
                                          padding: const EdgeInsets.all(14),
                                          child: Text(
                                            'Receipt attached (preview unavailable offline)',
                                            style: TextStyle(
                                              color: tokens.textSecondary,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    Container(
                                      margin: const EdgeInsets.all(10),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: tokens.obsidian.withValues(
                                          alpha: 0.85,
                                        ),
                                        borderRadius: BorderRadius.circular(
                                          999,
                                        ),
                                      ),
                                      child: const Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            Icons.zoom_in_rounded,
                                            size: 14,
                                            color: Colors.white,
                                          ),
                                          SizedBox(width: 4),
                                          Text(
                                            'Zoom',
                                            style: TextStyle(
                                              color: Colors.white,
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),

                    // Split Details Section
                    SafeAnimatedSize(
                      duration: const Duration(milliseconds: 260),
                      curve: MotionSprings.easeOutExpo,
                      alignment: Alignment.topCenter,
                      child: AnimatedSwitcher(
                        duration: disableAnimations
                            ? Duration.zero
                            : const Duration(milliseconds: 220),
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeInCubic,
                        child: !_isSplit
                            ? const SizedBox(width: double.infinity, height: 0)
                            : Column(
                                key: const ValueKey('split_section_visible'),
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  const SizedBox(height: 22),
                                  Divider(
                                    height: 1,
                                    thickness: 1,
                                    color: tokens.hairline,
                                  ),
                                  const SizedBox(height: 18),

                                  Wrap(
                                    alignment: WrapAlignment.spaceBetween,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    spacing: 8,
                                    runSpacing: 6,
                                    children: [
                                      Semantics(
                                        header: true,
                                        child: Text(
                                          'Split With (${_participants.length})',
                                          style: TextStyle(
                                            color: tokens.textPrimary,
                                            fontSize: 16,
                                            fontWeight: FontWeight.w700,
                                            letterSpacing: -0.25,
                                          ),
                                        ),
                                      ),
                                      TextButton.icon(
                                        onPressed: _isBusy ? null : _addFriend,
                                        style: TextButton.styleFrom(
                                          foregroundColor: tokens.cobalt,
                                          minimumSize: const Size(48, 48),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 12,
                                            vertical: 8,
                                          ),
                                          shape: const StadiumBorder(),
                                        ),
                                        icon: const Icon(
                                          Icons.person_add_outlined,
                                          size: 18,
                                        ),
                                        label: const Text('Add Friend'),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),

                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: _participants.map((user) {
                                      final isMe =
                                          user.uid == widget.currentUser.uid;
                                      return Container(
                                        constraints: const BoxConstraints(
                                          minHeight: 42,
                                        ),
                                        padding: EdgeInsets.fromLTRB(
                                          8,
                                          5,
                                          isMe ? 12 : 4,
                                          5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: tokens.surface,
                                          borderRadius: BorderRadius.circular(
                                            999,
                                          ),
                                          border: Border.all(
                                            color: tokens.hairline,
                                          ),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            ExcludeSemantics(
                                              child: CircleAvatar(
                                                radius: 13,
                                                backgroundColor: isMe
                                                    ? tokens.cobaltTint
                                                    : tokens.surfaceSubtle,
                                                child: Text(
                                                  _initialFor(user),
                                                  style: TextStyle(
                                                    color: isMe
                                                        ? tokens.cobalt
                                                        : tokens.textPrimary,
                                                    fontSize: 11.5,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 7),
                                            Flexible(
                                              child: Text(
                                                isMe ? 'You' : user.handleLabel,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  color: tokens.textPrimary,
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ),
                                            if (!isMe) ...[
                                              const SizedBox(width: 2),
                                              IconButton(
                                                icon: Icon(
                                                  Icons.close_rounded,
                                                  size: 16,
                                                  color: tokens.textSecondary,
                                                ),
                                                tooltip:
                                                    'Remove ${user.displayName}',
                                                padding: EdgeInsets.zero,
                                                constraints:
                                                    const BoxConstraints(
                                                      minWidth: 36,
                                                      minHeight: 36,
                                                    ),
                                                onPressed: _isBusy
                                                    ? null
                                                    : () => _removeParticipant(
                                                        user,
                                                      ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      );
                                    }).toList(),
                                  ),
                                  const SizedBox(height: 16),

                                  if (_participants.length > 1) ...[
                                    Semantics(
                                      header: true,
                                      child: Text(
                                        'Paid By',
                                        style: TextStyle(
                                          color: tokens.textPrimary,
                                          fontSize: 14.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 8,
                                      children: _participants.map((user) {
                                        final isMe =
                                            user.uid == widget.currentUser.uid;
                                        final selected = _paidByUid == user.uid;
                                        return InkWell(
                                          borderRadius: BorderRadius.circular(
                                            999,
                                          ),
                                          onTap: _isBusy
                                              ? null
                                              : () {
                                                  unawaited(
                                                    HapticFeedback.selectionClick(),
                                                  );
                                                  setState(() {
                                                    _markDirty();
                                                    _paidByUid = user.uid;
                                                  });
                                                },
                                          child: Container(
                                            constraints: const BoxConstraints(
                                              minHeight: 42,
                                            ),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 14,
                                              vertical: 9,
                                            ),
                                            decoration: BoxDecoration(
                                              color: selected
                                                  ? tokens.cobalt
                                                  : tokens.surface,
                                              borderRadius:
                                                  BorderRadius.circular(999),
                                              border: Border.all(
                                                color: selected
                                                    ? tokens.cobalt
                                                    : tokens.hairline,
                                              ),
                                            ),
                                            child: Text(
                                              isMe ? 'You' : user.displayName,
                                              style: TextStyle(
                                                color: selected
                                                    ? Colors.white
                                                    : tokens.textPrimary,
                                                fontSize: 13.5,
                                                fontWeight: selected
                                                    ? FontWeight.w700
                                                    : FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                        );
                                      }).toList(),
                                    ),
                                    const SizedBox(height: 18),
                                  ],

                                  SplitInputsSection(
                                    totalPaise: _currentTotalPaise,
                                    currentUid: widget.currentUser.uid,
                                    participants: _participants,
                                    splitMode: _splitMode,
                                    inputs: _splitInputs,
                                    calculationResult: splitResult,
                                    onSplitModeChanged: _onSplitModeChanged,
                                    onInputsChanged: (updated) {
                                      setState(() {
                                        _markDirty();
                                        _splitInputs = updated;
                                      });
                                    },
                                  ),
                                ],
                              ),
                      ),
                    ),

                    const SizedBox(height: 20),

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
                        child: _actionError == null
                            ? const SizedBox.shrink()
                            : Padding(
                                key: ValueKey(_actionError),
                                padding: const EdgeInsets.only(bottom: 14),
                                child: AccessibleErrorBanner(
                                  message: _actionError!,
                                ),
                              ),
                      ),
                    ),

                    MonetraProgressButton(
                      label: _isEditing ? 'Save Changes' : 'Save Expense',
                      loadingLabel: 'Saving...',
                      isLoading: _isSaving,
                      backgroundColor: isDark ? Colors.white : tokens.obsidian,
                      foregroundColor: isDark ? tokens.obsidian : Colors.white,
                      icon: Icons.check_rounded,
                      onPressed: _isBusy ? null : _saveExpense,
                    ),
                    if (_isEditing) ...[
                      const SizedBox(height: 12),
                      HoldToDeleteButton(
                        label: 'Hold to delete expense',
                        holdingLabel: 'Keep holding to delete...',
                        onConfirmed: () => unawaited(_performDeleteExisting()),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ModePillSegment extends StatelessWidget {
  final bool isSplit;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  const _ModePillSegment({
    required this.isSplit,
    required this.enabled,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = AppTheme.tokensOf(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    Widget buildOption({
      required bool value,
      required String label,
      required IconData icon,
    }) {
      final selected = isSplit == value;
      return Expanded(
        child: Semantics(
          button: true,
          selected: selected,
          label: '$label mode',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: !enabled
                ? null
                : () {
                    if (!selected) {
                      unawaited(HapticFeedback.selectionClick());
                      onChanged(value);
                    }
                  },
            child: AnimatedContainer(
              duration: disableAnimations
                  ? Duration.zero
                  : const Duration(milliseconds: 200),
              curve: MotionSprings.easeOutExpo,
              constraints: const BoxConstraints(minHeight: 48),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: selected
                    ? (isDark ? tokens.obsidianPill : tokens.surface)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(999),
                border: selected
                    ? Border.all(color: tokens.cobalt.withValues(alpha: 0.4))
                    : null,
              ),
              alignment: Alignment.center,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ExcludeSemantics(
                      child: Icon(
                        icon,
                        size: 17,
                        color: selected ? tokens.cobalt : tokens.textSecondary,
                      ),
                    ),
                    const SizedBox(width: 7),
                    Text(
                      label,
                      style: TextStyle(
                        color: selected
                            ? tokens.textPrimary
                            : tokens.textSecondary,
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w600,
                        fontSize: 14,
                        letterSpacing: -0.15,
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

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: tokens.surfaceSubtle,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: tokens.hairline),
      ),
      child: Row(
        children: [
          buildOption(
            value: false,
            label: 'Personal',
            icon: Icons.account_balance_wallet_outlined,
          ),
          buildOption(value: true, label: 'Split', icon: Icons.group_outlined),
        ],
      ),
    );
  }
}
