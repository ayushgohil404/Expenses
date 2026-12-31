import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../models/app_user.dart';
import '../models/expense.dart';
import '../theme/app_theme.dart';
import '../utils/money_utils.dart';
import '../utils/split_calculator.dart';
import 'motion_primitives.dart';

/// Monetra-styled bill split configuration section supporting equal/weighted
/// parts, percentage shares, and exact rupee overrides with zero card clutter.
class SplitInputsSection extends StatefulWidget {
  final int totalPaise;
  final String currentUid;
  final List<AppUser> participants;
  final SplitMode splitMode;
  final Map<String, double> inputs;
  final SplitCalculationResult calculationResult;
  final ValueChanged<SplitMode> onSplitModeChanged;
  final ValueChanged<Map<String, double>> onInputsChanged;

  const SplitInputsSection({
    super.key,
    required this.totalPaise,
    required this.currentUid,
    required this.participants,
    required this.splitMode,
    required this.inputs,
    required this.calculationResult,
    required this.onSplitModeChanged,
    required this.onInputsChanged,
  });

  @override
  State<SplitInputsSection> createState() => _SplitInputsSectionState();
}

class _SplitInputsSectionState extends State<SplitInputsSection> {
  final Map<String, TextEditingController> _controllers = {};
  final Map<String, FocusNode> _focusNodes = {};

  @override
  void initState() {
    super.initState();
    _syncControllers(forceOverwriteText: true);
  }

  @override
  void didUpdateWidget(covariant SplitInputsSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    final modeChanged = oldWidget.splitMode != widget.splitMode;
    final participantsChanged =
        !_hasSameParticipants(oldWidget.participants, widget.participants);
    final inputsChanged = !_sameInputs(oldWidget.inputs, widget.inputs);

    if (modeChanged || participantsChanged || inputsChanged) {
      // Overwrite unfocused fields whenever parent inputs change (e.g. adding/removing
      // a participant in % or Exact mode, or resetting equal shares).
      _syncControllers(
        forceOverwriteText: modeChanged || participantsChanged || inputsChanged,
      );
    }
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    for (final node in _focusNodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  void _syncControllers({required bool forceOverwriteText}) {
    final activeUids = widget.participants.map((u) => u.uid).toSet();
    final removedUids =
        _controllers.keys.where((uid) => !activeUids.contains(uid)).toList();
    for (final uid in removedUids) {
      _controllers.remove(uid)?.dispose();
      _focusNodes.remove(uid)?.dispose();
    }

    for (final user in widget.participants) {
      final value = widget.inputs[user.uid] ?? _fallbackValueForMode();
      final formatted = _formatNumber(value, widget.splitMode);
      _focusNodes.putIfAbsent(user.uid, () => FocusNode());

      if (!_controllers.containsKey(user.uid)) {
        _controllers[user.uid] = TextEditingController(text: formatted);
      } else if (forceOverwriteText &&
          !(_focusNodes[user.uid]?.hasFocus ?? false)) {
        final ctrl = _controllers[user.uid]!;
        if (ctrl.text != formatted) {
          ctrl.text = formatted;
        }
      }
    }
  }

  bool _hasSameParticipants(List<AppUser> a, List<AppUser> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].uid != b[i].uid) return false;
    }
    return true;
  }

  bool _sameInputs(Map<String, double> a, Map<String, double> b) {
    if (a.length != b.length) return false;
    for (final entry in a.entries) {
      if (b[entry.key] != entry.value) return false;
    }
    return true;
  }

  void _resetToEqual() {
    unawaited(HapticFeedback.selectionClick());
    final uids = widget.participants.map((u) => u.uid).toList();
    late final Map<String, double> defaults;
    switch (widget.splitMode) {
      case SplitMode.parts:
        defaults = SplitCalculator.defaultParts(uids);
      case SplitMode.percentage:
        defaults = SplitCalculator.defaultPercentages(uids);
      case SplitMode.amount:
        defaults = SplitCalculator.defaultAmountsInRupees(
          totalPaise: widget.totalPaise,
          participantIds: uids,
        );
    }
    for (final uid in uids) {
      final value = defaults[uid] ?? 0;
      _controllers[uid]?.text = _formatNumber(value, widget.splitMode);
    }
    widget.onInputsChanged(defaults);
  }

  void _onValueTyped(String uid, String rawText) {
    final updated = Map<String, double>.from(widget.inputs);
    updated[uid] = double.tryParse(rawText.trim()) ?? 0.0;
    widget.onInputsChanged(updated);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTheme.tokensOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 6,
          children: [
            Semantics(
              header: true,
              child: Text(
                'Split Method',
                style: TextStyle(
                  color: tokens.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.25,
                ),
              ),
            ),
            TextButton.icon(
              onPressed: _resetToEqual,
              style: TextButton.styleFrom(
                foregroundColor: tokens.cobalt,
                minimumSize: const Size(48, 44),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                shape: const StadiumBorder(),
              ),
              icon: const Icon(Icons.balance_outlined, size: 17),
              label: const Text('Reset equal'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        _SplitModePillSwitch(
          selectedMode: widget.splitMode,
          onChanged: widget.onSplitModeChanged,
        ),
        const SizedBox(height: 14),
        Container(
          decoration: BoxDecoration(
            color: tokens.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: tokens.hairline),
          ),
          child: Column(
            children: List.generate(widget.participants.length, (index) {
              final user = widget.participants[index];
              final isLast = index == widget.participants.length - 1;
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _buildParticipantRow(user, tokens),
                  if (!isLast)
                    Divider(
                      height: 1,
                      thickness: 1,
                      color: tokens.hairline,
                    ),
                ],
              );
            }),
          ),
        ),
        const SizedBox(height: 12),
        _buildValidationPill(tokens),
      ],
    );
  }

  Widget _buildParticipantRow(AppUser user, MonetraColors tokens) {
    final isMe = user.uid == widget.currentUid;
    final controller = _controllers[user.uid];
    final focusNode = _focusNodes[user.uid];
    final computedPaise = widget.calculationResult.shares[user.uid];
    final ownerLabel = isMe ? 'Your' : "${user.displayName}'s";
    final modeHint = switch (widget.splitMode) {
      SplitMode.parts => 'split parts',
      SplitMode.percentage => 'split percentage',
      SplitMode.amount => 'exact rupee amount',
    };

    final useStacked = MediaQuery.textScalerOf(context).scale(14) > 21;
    final initial = _initialFor(user);

    final avatar = ExcludeSemantics(
      child: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: isMe ? tokens.cobaltTint : tokens.surfaceSubtle,
          shape: BoxShape.circle,
          border: Border.all(
            color: isMe
                ? tokens.cobalt.withValues(alpha: 0.35)
                : tokens.hairline,
          ),
        ),
        alignment: Alignment.center,
        child: Text(
          initial,
          style: TextStyle(
            color: isMe ? tokens.cobalt : tokens.textPrimary,
            fontWeight: FontWeight.w700,
            fontSize: 14,
          ),
        ),
      ),
    );

    final infoColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 2,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              isMe ? 'You' : user.displayName,
              style: TextStyle(
                color: tokens.textPrimary,
                fontWeight: FontWeight.w700,
                fontSize: 14.5,
                letterSpacing: -0.15,
              ),
              overflow: TextOverflow.ellipsis,
            ),
            if (user.handleLabel.isNotEmpty)
              Text(
                user.handleLabel,
                style: TextStyle(
                  color: tokens.textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
                overflow: TextOverflow.ellipsis,
              ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          computedPaise != null
              ? 'Share ${MoneyUtils.formatInr(computedPaise)}'
              : 'Share pending',
          style: AppTheme.tabular(
            TextStyle(
              color: computedPaise != null
                  ? tokens.cobalt
                  : tokens.textSecondary,
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );

    final inputField = Semantics(
      label: '$ownerLabel $modeHint',
      child: TextField(
        controller: controller,
        focusNode: focusNode,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        textAlign: TextAlign.right,
        style: AppTheme.tabular(
          TextStyle(
            color: tokens.textPrimary,
            fontWeight: FontWeight.w700,
            fontSize: 15,
          ),
        ),
        inputFormatters: [
          FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
        ],
        decoration: InputDecoration(
          isDense: true,
          filled: true,
          fillColor: tokens.canvas,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 11,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: tokens.hairline),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: tokens.hairline),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: tokens.cobalt, width: 1.8),
          ),
          prefixText: widget.splitMode == SplitMode.amount
              ? '${MoneyUtils.currencySymbol.trim()} '
              : null,
          prefixStyle: AppTheme.tabular(
            TextStyle(
              color: tokens.textSecondary,
              fontWeight: FontWeight.w700,
              fontSize: 14,
            ),
          ),
          suffixText: _suffixForMode(),
          suffixStyle: TextStyle(
            color: tokens.textSecondary,
            fontWeight: FontWeight.w600,
            fontSize: 13,
          ),
        ),
        onChanged: (value) => _onValueTyped(user.uid, value),
      ),
    );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: useStacked
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    avatar,
                    const SizedBox(width: 10),
                    Expanded(child: infoColumn),
                  ],
                ),
                const SizedBox(height: 10),
                inputField,
              ],
            )
          : Row(
              children: [
                avatar,
                const SizedBox(width: 10),
                Expanded(child: infoColumn),
                const SizedBox(width: 12),
                ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 96, maxWidth: 138),
                  child: inputField,
                ),
              ],
            ),
    );
  }

  Widget _buildValidationPill(MonetraColors tokens) {
    final isValid = widget.calculationResult.isValid;
    final fg = isValid ? tokens.positive : tokens.negative;
    final bg = isValid ? tokens.positiveBg : tokens.negativeBg;
    final border = fg.withValues(alpha: 0.28);

    final String message;
    if (isValid) {
      message = switch (widget.splitMode) {
        SplitMode.percentage =>
          '100% allocated · Matches ${MoneyUtils.formatInr(widget.totalPaise)}',
        SplitMode.parts || SplitMode.amount =>
          'Split matches ${MoneyUtils.formatInr(widget.totalPaise)}',
      };
    } else {
      message = widget.calculationResult.errorMessage ?? 'Check split values.';
    }

    return MergeSemantics(
      child: Semantics(
        container: true,
        liveRegion: true,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: border),
          ),
          child: Row(
            children: [
              ExcludeSemantics(
                child: Icon(
                  isValid
                      ? Icons.check_circle_outline_rounded
                      : Icons.error_outline_rounded,
                  size: 18,
                  color: fg,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  message,
                  style: AppTheme.tabular(
                    TextStyle(
                      color: fg,
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _initialFor(AppUser user) {
    final trimmed = user.displayName.trim();
    if (trimmed.isNotEmpty) return trimmed[0].toUpperCase();
    if (user.email.isNotEmpty) return user.email[0].toUpperCase();
    return '?';
  }

  double _fallbackValueForMode() {
    return widget.splitMode == SplitMode.parts ? 1.0 : 0.0;
  }

  String? _suffixForMode() {
    switch (widget.splitMode) {
      case SplitMode.parts:
        return 'pt';
      case SplitMode.percentage:
        return '%';
      case SplitMode.amount:
        return null;
    }
  }

  String _formatNumber(double value, SplitMode mode) {
    if (mode == SplitMode.amount) {
      return value.toStringAsFixed(2);
    }
    if (value == value.roundToDouble()) {
      return value.toInt().toString();
    }
    return mode == SplitMode.percentage
        ? value.toStringAsFixed(2)
        : value.toString();
  }
}

class _SplitModePillSwitch extends StatelessWidget {
  final SplitMode selectedMode;
  final ValueChanged<SplitMode> onChanged;

  const _SplitModePillSwitch({
    required this.selectedMode,
    required this.onChanged,
  });

  static List<({SplitMode mode, String label, String semanticLabel, int flex})>
      get _options => [
    (
      mode: SplitMode.parts,
      label: 'Parts',
      semanticLabel: 'Split by parts',
      flex: 3,
    ),
    (
      mode: SplitMode.percentage,
      label: '%',
      semanticLabel: 'Split by percentage',
      flex: 2,
    ),
    (
      mode: SplitMode.amount,
      label: '${MoneyUtils.currencySymbol.trim()} Exact',
      semanticLabel: 'Split by exact amount',
      flex: 4,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final tokens = AppTheme.tokensOf(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: tokens.surfaceSubtle,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: tokens.hairline),
      ),
      child: Row(
        children: _options.map((opt) {
          final selected = opt.mode == selectedMode;
          return Expanded(
            flex: opt.flex,
            child: Semantics(
              button: true,
              selected: selected,
              label: opt.semanticLabel,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  if (!selected) {
                    unawaited(HapticFeedback.selectionClick());
                    onChanged(opt.mode);
                  }
                },
                child: AnimatedContainer(
                  duration: disableAnimations
                      ? Duration.zero
                      : const Duration(milliseconds: 200),
                  curve: MotionSprings.easeOutExpo,
                  constraints: const BoxConstraints(minHeight: 48),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: selected
                        ? (isDark ? tokens.obsidianPill : tokens.surface)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(999),
                    border: selected
                        ? Border.all(
                            color: tokens.cobalt.withValues(alpha: 0.45),
                          )
                        : null,
                  ),
                  alignment: Alignment.center,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      opt.label,
                      maxLines: 1,
                      style: AppTheme.tabular(
                        TextStyle(
                          color: selected
                              ? tokens.textPrimary
                              : tokens.textSecondary,
                          fontWeight:
                              selected ? FontWeight.w700 : FontWeight.w500,
                          fontSize: 13.5,
                          letterSpacing: -0.15,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}
