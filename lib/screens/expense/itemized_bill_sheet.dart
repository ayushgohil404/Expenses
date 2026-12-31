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

/// Interactive AI Itemized Receipt Splitter:
/// Scans a restaurant/grocery bill into line items, lets the user tap which
/// friends shared each item, proportionally splits GST/tax & discounts, and
/// produces an exact-amount [ExpenseDraft].
class ItemizedBillSplitScreen extends StatefulWidget {
  final AppUser currentUser;
  final List<AppUser> availableFriends;
  final Future<ItemizedBillDraft?> Function(ImageSource source) onScanItemized;
  final Future<AppUser?> Function(
    BuildContext context,
    List<AppUser> alreadySelected,
  )? onPickFriend;

  const ItemizedBillSplitScreen({
    super.key,
    required this.currentUser,
    required this.availableFriends,
    required this.onScanItemized,
    this.onPickFriend,
  });

  @override
  State<ItemizedBillSplitScreen> createState() =>
      _ItemizedBillSplitScreenState();
}

class _ItemizedBillSplitScreenState extends State<ItemizedBillSplitScreen> {
  bool _isScanning = false;
  String? _errorMessage;
  ItemizedBillDraft? _bill;
  late List<AppUser> _participants;
  final Map<String, Set<String>> _assigneesByItem = {};

  @override
  void initState() {
    super.initState();
    _participants = [widget.currentUser];
  }

  Future<void> _scan(ImageSource source) async {
    if (_isScanning) return;
    setState(() {
      _isScanning = true;
      _errorMessage = null;
    });

    try {
      final result = await widget.onScanItemized(source);
      if (!mounted) return;
      if (result == null) return;

      setState(() {
        _bill = result;
        _assigneesByItem.clear();
        for (final item in result.items) {
          _assigneesByItem[item.id] = _participants.map((u) => u.uid).toSet();
        }
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _errorMessage =
            error.toString().replaceFirst(RegExp(r'^Exception:\s*'), '').trim();
      });
    } finally {
      if (mounted) {
        setState(() => _isScanning = false);
      }
    }
  }

  Future<void> _addFriend() async {
    if (widget.onPickFriend == null || _isScanning) return;
    final picked = await widget.onPickFriend!(context, _participants);
    if (!mounted || picked == null) return;
    if (_participants.any((u) => u.uid == picked.uid)) return;

    setState(() {
      _participants = [..._participants, picked];
    });
  }

  void _toggleAssignee(String itemId, String uid) {
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      final set = _assigneesByItem.putIfAbsent(itemId, () => <String>{});
      if (set.contains(uid)) {
        if (set.length > 1) set.remove(uid);
      } else {
        set.add(uid);
      }
    });
  }

  Map<String, int> _computeParticipantTotalsPaise() {
    final bill = _bill;
    if (bill == null) return {};

    final activeUids = _participants.map((u) => u.uid).toList();
    final itemSubtotalByUid = {for (final uid in activeUids) uid: 0};

    for (final item in bill.items) {
      final assignees = (_assigneesByItem[item.id] ?? {widget.currentUser.uid})
          .where((id) => activeUids.contains(id))
          .toList();
      final effective =
          assignees.isEmpty ? [widget.currentUser.uid] : assignees;

      final split = SplitCalculator.calculate(
        totalPaise: item.totalPaise,
        mode: SplitMode.parts,
        participantIds: effective,
        inputs: SplitCalculator.defaultParts(effective),
      );
      for (final entry in split.shares.entries) {
        itemSubtotalByUid[entry.key] =
            (itemSubtotalByUid[entry.key] ?? 0) + entry.value;
      }
    }

    final totalTarget = bill.grandTotalPaise;
    final rawSum = itemSubtotalByUid.values.fold<int>(0, (a, b) => a + b);

    if (rawSum <= 0 || bill.items.isEmpty) {
      return SplitCalculator.calculate(
        totalPaise: totalTarget,
        mode: SplitMode.parts,
        participantIds: activeUids,
        inputs: SplitCalculator.defaultParts(activeUids),
      ).shares;
    }

    // Proportionally distribute GST / fees / discounts to match grand total exactly.
    final scaled = SplitCalculator.calculate(
      totalPaise: totalTarget,
      mode: SplitMode.parts,
      participantIds: activeUids,
      inputs: {
        for (final uid in activeUids)
          uid: (itemSubtotalByUid[uid] ?? 0).toDouble(),
      },
    );
    return scaled.shares;
  }

  void _applyAndContinue() {
    final bill = _bill;
    if (bill == null) return;
    unawaited(HapticFeedback.mediumImpact());
    final shares = _computeParticipantTotalsPaise();
    final inputs = {
      for (final entry in shares.entries) entry.key: entry.value / 100.0,
    };

    Navigator.pop(
      context,
      ExpenseDraft(
        title: bill.merchantTitle ?? 'Itemized Bill',
        totalPaise: bill.grandTotalPaise,
        category: bill.category ?? ExpenseCategory.food,
        isSplit: _participants.length > 1,
        splitMode: SplitMode.amount,
        participants: _participants,
        splitInputs: inputs,
        expenseDate: bill.billDate,
        receiptUrl: bill.receiptUrl,
      ),
    );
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
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final totals = _computeParticipantTotalsPaise();

    final shelfActions = <({
      IconData icon,
      String label,
      VoidCallback onTap,
      bool accent,
    })>[
      (
        icon: Icons.photo_camera_outlined,
        label: 'Camera',
        onTap: () => unawaited(_scan(ImageSource.camera)),
        accent: _bill == null,
      ),
      (
        icon: Icons.photo_library_outlined,
        label: 'Gallery',
        onTap: () => unawaited(_scan(ImageSource.gallery)),
        accent: false,
      ),
      if (widget.onPickFriend != null)
        (
          icon: Icons.person_add_outlined,
          label: 'Add Friend',
          onTap: () => unawaited(_addFriend()),
          accent: _bill != null,
        ),
    ];

    return Scaffold(
      backgroundColor: tokens.surface,
      appBar: AppBar(
        backgroundColor: tokens.canvas,
        title: const Text('Itemized Bill Split'),
      ),
      bottomNavigationBar: _bill == null
          ? null
          : SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                decoration: BoxDecoration(
                  color: tokens.surface,
                  border: Border(top: BorderSide(color: tokens.hairline)),
                ),
                child: Center(
                  heightFactor: 1,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 680),
                    child: SpringTapScale(
                      springWhenNoCallback: true,
                      child: FilledButton.icon(
                        onPressed: _applyAndContinue,
                        icon: const Icon(Icons.check_rounded),
                        label: Text(
                          'Create Exact Split · ${MoneyUtils.formatInr(_bill!.grandTotalPaise)}',
                        ),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(54),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
      body: SafeArea(
        bottom: _bill == null,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: ListView(
              children: [
                // Top Bunny Header Strip on Subtle Canvas
                Container(
                  color: tokens.canvas,
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 18),
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: tokens.surface,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: tokens.hairline),
                    ),
                    child: Row(
                      children: [
                        const BunnyMascotStage(
                          pose: BunnyMascotPose.calendar,
                          size: 64,
                          circular: true,
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _bill?.merchantTitle ??
                                    'Assign dishes, split GST fairly',
                                style: TextStyle(
                                  color: tokens.textPrimary,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.25,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                _bill == null
                                    ? 'Scan any receipt and tap who shared each line item.'
                                    : '${_bill!.items.length} items detected · Proportional tax applied',
                                style: AppTheme.tabular(
                                  TextStyle(
                                    color: tokens.textSecondary,
                                    fontSize: 13,
                                    height: 1.35,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                // Obsidian Action Shelf + Elevated White Sheet
                Container(
                  color: tokens.canvas,
                  child: Container(
                    decoration: BoxDecoration(
                      color: tokens.obsidian,
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(26),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        MonetraObsidianShelf(actions: shelfActions),
                        MonetraElevatedSheet(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              SafeAnimatedSize(
                                duration: const Duration(milliseconds: 220),
                                curve: MotionSprings.easeOutExpo,
                                alignment: Alignment.topCenter,
                                child: _isScanning
                                    ? Padding(
                                        padding:
                                            const EdgeInsets.only(bottom: 16),
                                        child: Semantics(
                                          container: true,
                                          liveRegion: true,
                                          child: Row(
                                            mainAxisAlignment:
                                                MainAxisAlignment.center,
                                            children: [
                                              PulseGlowDot(
                                                size: 8.0,
                                                color: tokens.cobalt,
                                              ),
                                              const SizedBox(width: 10),
                                              Flexible(
                                                child: Text(
                                                  'Reading line items & GST...',
                                                  style: TextStyle(
                                                    color: tokens.textPrimary,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      )
                                    : const SizedBox.shrink(),
                              ),

                              SafeAnimatedSize(
                                duration: const Duration(milliseconds: 220),
                                curve: MotionSprings.easeOutExpo,
                                alignment: Alignment.topCenter,
                                child: AnimatedSwitcher(
                                  duration: disableAnimations
                                      ? Duration.zero
                                      : const Duration(milliseconds: 220),
                                  child: _errorMessage == null
                                      ? const SizedBox.shrink()
                                      : Padding(
                                          key: ValueKey(_errorMessage),
                                          padding:
                                              const EdgeInsets.only(bottom: 16),
                                          child: AccessibleErrorBanner(
                                            message: _errorMessage!,
                                          ),
                                        ),
                                ),
                              ),

                              if (_bill == null && !_isScanning) ...[
                                Padding(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 20),
                                  child: Column(
                                    children: [
                                      Container(
                                        width: 56,
                                        height: 56,
                                        decoration: BoxDecoration(
                                          color: tokens.cobaltTint,
                                          shape: BoxShape.circle,
                                        ),
                                        alignment: Alignment.center,
                                        child: Icon(
                                          Icons.receipt_long_outlined,
                                          color: tokens.cobalt,
                                          size: 26,
                                        ),
                                      ),
                                      const SizedBox(height: 12),
                                      Text(
                                        'Scan a bill to start assigning items',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          color: tokens.textPrimary,
                                          fontSize: 16,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        'Choose Camera or Gallery in the bar above, and add friends sharing the bill.',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          color: tokens.textSecondary,
                                          fontSize: 13.5,
                                          height: 1.4,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],

                              if (_bill != null) ...[
                                // People Sharing Summary Chips
                                Semantics(
                                  header: true,
                                  child: Text(
                                    'People Sharing (${_participants.length})',
                                    style: TextStyle(
                                      color: tokens.textPrimary,
                                      fontSize: 15.5,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: -0.2,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: _participants.map((u) {
                                    final isMe = u.uid == widget.currentUser.uid;
                                    final sharePaise = totals[u.uid] ?? 0;
                                    return Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 8,
                                      ),
                                      decoration: BoxDecoration(
                                        color: tokens.canvas,
                                        borderRadius:
                                            BorderRadius.circular(999),
                                        border:
                                            Border.all(color: tokens.hairline),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          ExcludeSemantics(
                                            child: CircleAvatar(
                                              radius: 11,
                                              backgroundColor: isMe
                                                  ? tokens.cobaltTint
                                                  : tokens.surfaceSubtle,
                                              child: Text(
                                                _initialFor(u),
                                                style: TextStyle(
                                                  color: isMe
                                                      ? tokens.cobalt
                                                      : tokens.textPrimary,
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 7),
                                          Flexible(
                                            child: Text(
                                              '${isMe ? 'You' : u.displayName} · ',
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: tokens.textPrimary,
                                                fontSize: 13,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                          Text(
                                            MoneyUtils.formatInr(sharePaise),
                                            style: AppTheme.tabular(
                                              TextStyle(
                                                color: tokens.cobalt,
                                                fontSize: 13,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    );
                                  }).toList(),
                                ),
                                const SizedBox(height: 20),

                                // Line Items Header
                                Semantics(
                                  header: true,
                                  child: Text(
                                    'Line Items (${_bill!.items.length})',
                                    style: TextStyle(
                                      color: tokens.textPrimary,
                                      fontSize: 15.5,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: -0.2,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 10),

                                if (_bill!.items.isEmpty)
                                  Text(
                                    'No individual line items found — total will split equally.',
                                    style: TextStyle(
                                      color: tokens.textSecondary,
                                      fontSize: 13.5,
                                    ),
                                  )
                                else
                                  Container(
                                    decoration: BoxDecoration(
                                      color: tokens.canvas,
                                      borderRadius: BorderRadius.circular(20),
                                      border:
                                          Border.all(color: tokens.hairline),
                                    ),
                                    child: Column(
                                      children: List.generate(
                                        _bill!.items.length,
                                        (itemIndex) {
                                          final item = _bill!.items[itemIndex];
                                          final isLast = itemIndex ==
                                              _bill!.items.length - 1;
                                          final selectedSet =
                                              _assigneesByItem[item.id] ?? {};
                                          return Column(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              StaggeredSlideFade(
                                                index: itemIndex,
                                                child: Padding(
                                                  padding: const EdgeInsets.all(
                                                    14,
                                                  ),
                                                  child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: [
                                                      Row(
                                                        crossAxisAlignment:
                                                            CrossAxisAlignment
                                                                .start,
                                                        children: [
                                                          Expanded(
                                                            child: Text(
                                                              '${item.name} ×${item.quantity}',
                                                              style: TextStyle(
                                                                color: tokens
                                                                    .textPrimary,
                                                                fontSize: 14.5,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w700,
                                                              ),
                                                            ),
                                                          ),
                                                          const SizedBox(
                                                            width: 10,
                                                          ),
                                                          Text(
                                                            MoneyUtils.formatInr(
                                                              item.totalPaise,
                                                            ),
                                                            style:
                                                                AppTheme.tabular(
                                                              TextStyle(
                                                                color: tokens
                                                                    .textPrimary,
                                                                fontSize: 14.5,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w800,
                                                              ),
                                                            ),
                                                          ),
                                                        ],
                                                      ),
                                                      const SizedBox(
                                                        height: 10,
                                                      ),
                                                      Wrap(
                                                        spacing: 8,
                                                        runSpacing: 8,
                                                        children: _participants
                                                            .map((u) {
                                                          final isMe = u.uid ==
                                                              widget
                                                                  .currentUser
                                                                  .uid;
                                                          final selected =
                                                              selectedSet
                                                                  .contains(
                                                                    u.uid,
                                                                  );
                                                          final label = isMe
                                                              ? 'You'
                                                              : u.displayName;
                                                          return Semantics(
                                                            button: true,
                                                            selected: selected,
                                                            label:
                                                                '$label shared ${item.name}',
                                                            child: InkWell(
                                                              borderRadius:
                                                                  BorderRadius
                                                                      .circular(
                                                                999,
                                                              ),
                                                              onTap: () =>
                                                                  _toggleAssignee(
                                                                item.id,
                                                                u.uid,
                                                              ),
                                                              child:
                                                                  AnimatedContainer(
                                                                duration: disableAnimations
                                                                    ? Duration
                                                                        .zero
                                                                    : const Duration(
                                                                        milliseconds:
                                                                            180,
                                                                      ),
                                                                constraints:
                                                                    const BoxConstraints(
                                                                  minHeight: 40,
                                                                ),
                                                                padding:
                                                                    const EdgeInsets
                                                                        .symmetric(
                                                                  horizontal:
                                                                      12,
                                                                  vertical: 8,
                                                                ),
                                                                decoration:
                                                                    BoxDecoration(
                                                                  color: selected
                                                                      ? tokens
                                                                          .cobalt
                                                                      : tokens
                                                                          .surface,
                                                                  borderRadius:
                                                                      BorderRadius
                                                                          .circular(
                                                                    999,
                                                                  ),
                                                                  border:
                                                                      Border.all(
                                                                    color: selected
                                                                        ? tokens
                                                                            .cobalt
                                                                        : tokens
                                                                            .hairline,
                                                                  ),
                                                                ),
                                                                child: Row(
                                                                  mainAxisSize:
                                                                      MainAxisSize
                                                                          .min,
                                                                  children: [
                                                                    if (selected) ...[
                                                                      const ExcludeSemantics(
                                                                        child:
                                                                            Icon(
                                                                          Icons
                                                                              .check_rounded,
                                                                          size:
                                                                              15,
                                                                          color:
                                                                              Colors.white,
                                                                        ),
                                                                      ),
                                                                      const SizedBox(
                                                                        width:
                                                                            5,
                                                                      ),
                                                                    ],
                                                                    Flexible(
                                                                      child: Text(
                                                                        label,
                                                                        overflow:
                                                                            TextOverflow
                                                                                .ellipsis,
                                                                        style:
                                                                            TextStyle(
                                                                          color: selected
                                                                              ? Colors.white
                                                                              : tokens.textPrimary,
                                                                          fontSize:
                                                                              13,
                                                                          fontWeight: selected
                                                                              ? FontWeight.w700
                                                                              : FontWeight.w600,
                                                                        ),
                                                                      ),
                                                                    ),
                                                                  ],
                                                                ),
                                                              ),
                                                            ),
                                                          );
                                                        }).toList(),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                              if (!isLast)
                                                Divider(
                                                  height: 1,
                                                  thickness: 1,
                                                  color: tokens.hairline,
                                                ),
                                            ],
                                          );
                                        },
                                      ),
                                    ),
                                  ),

                                const SizedBox(height: 16),

                                // Proportional GST / Tax / Discount Summary
                                Container(
                                  padding: const EdgeInsets.all(16),
                                  decoration: BoxDecoration(
                                    color: tokens.canvas,
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(color: tokens.hairline),
                                  ),
                                  child: Column(
                                    children: [
                                      _summaryRow(
                                        tokens,
                                        'Taxes & Service Fees',
                                        MoneyUtils.formatInr(
                                          _bill!.taxAndFeesPaise,
                                        ),
                                      ),
                                      if (_bill!.discountPaise > 0) ...[
                                        const SizedBox(height: 6),
                                        _summaryRow(
                                          tokens,
                                          'Discounts',
                                          '-${MoneyUtils.formatInr(_bill!.discountPaise)}',
                                          valueColor: tokens.positive,
                                        ),
                                      ],
                                      Padding(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 10,
                                        ),
                                        child: Divider(
                                          height: 1,
                                          thickness: 1,
                                          color: tokens.hairline,
                                        ),
                                      ),
                                      _summaryRow(
                                        tokens,
                                        'Grand Total',
                                        MoneyUtils.formatInr(
                                          _bill!.grandTotalPaise,
                                        ),
                                        bold: true,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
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

  Widget _summaryRow(
    MonetraColors tokens,
    String label,
    String value, {
    bool bold = false,
    Color? valueColor,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              color: bold ? tokens.textPrimary : tokens.textSecondary,
              fontSize: bold ? 15 : 13.5,
              fontWeight: bold ? FontWeight.w800 : FontWeight.w500,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Text(
          value,
          style: AppTheme.tabular(
            TextStyle(
              color: valueColor ?? tokens.textPrimary,
              fontSize: bold ? 17 : 14,
              fontWeight: bold ? FontWeight.w800 : FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }
}
