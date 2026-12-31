import 'package:material_ui/material_ui.dart';
import '../models/expense.dart';
import '../theme/app_theme.dart';
import '../utils/money_utils.dart';
import 'motion_primitives.dart';

/// Displays one Monetra Personal or Split activity row with a rounded pastel
/// category icon container, tabular INR figures, hairline separator, and
/// overflow-safe vertical stacking at 2.0x–3.0x accessibility text scaling.
class ExpenseTile extends StatelessWidget {
  final Expense expense;
  final String currentUid;
  final bool isPersonalMode;
  final String? paidByLabel;
  final VoidCallback? onTap;
  final int animationIndex;
  final bool showDivider;
  final List<String> participantNames;

  const ExpenseTile({
    super.key,
    required this.expense,
    required this.currentUid,
    required this.isPersonalMode,
    this.paidByLabel,
    this.onTap,
    this.animationIndex = 0,
    this.showDivider = true,
    this.participantNames = const <String>[],
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = AppTheme.tokensOf(context);
    final isDark = theme.brightness == Brightness.dark;
    final hasReceipt =
        expense.receiptUrl != null && expense.receiptUrl!.isNotEmpty;
    final textScale = MediaQuery.textScalerOf(context).scale(14);
    final useVerticalLayout = textScale > 22;

    final badgeStyle = _categoryBadgeStyle(
      expense.category,
      isDark: isDark,
      isSettlement: expense.isSettlement,
    );

    final leadingBadge = Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: badgeStyle.bg,
        borderRadius: BorderRadius.circular(14),
      ),
      alignment: Alignment.center,
      child: Icon(
        expense.isSettlement
            ? Icons.handshake_outlined
            : _categoryIcon(expense.category),
        size: 21,
        color: badgeStyle.fg,
        semanticLabel: expense.isSettlement
            ? 'Settlement'
            : _categoryLabel(expense.category),
      ),
    );

    final heroLeadingBadge = expense.id.isNotEmpty
        ? Hero(
            tag: 'expense_badge_${expense.id}',
            createRectTween: monetraArcRectTween,
            child: leadingBadge,
          )
        : leadingBadge;

    final titleRow = Row(
      children: [
        Expanded(
          child: Text(
            expense.title,
            maxLines: useVerticalLayout ? 2 : 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.2,
              color: tokens.textPrimary,
            ),
          ),
        ),
        if (hasReceipt) ...[
          const SizedBox(width: 6),
          Icon(
            Icons.receipt_long_rounded,
            size: 16,
            color: tokens.cobalt,
            semanticLabel: 'Has receipt',
          ),
        ],
      ],
    );

    final subtitleText = Text(
      _buildSubtitle(),
      maxLines: useVerticalLayout ? 3 : 2,
      overflow: TextOverflow.ellipsis,
      style: AppTheme.tabular(
        TextStyle(
          fontSize: 12.5,
          height: 1.35,
          color: tokens.textSecondary,
        ),
      ),
    );

    final trailingWidget = isPersonalMode
        ? _buildPersonalTrailing(tokens, alignStart: useVerticalLayout)
        : _buildSplitTrailing(tokens, alignStart: useVerticalLayout);

    final rowContent = SpringTapScale(
      enabled: onTap != null,
      springWhenNoCallback: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(14),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 68),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    heroLeadingBadge,
                    const SizedBox(width: 13),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          titleRow,
                          const SizedBox(height: 3),
                          subtitleText,
                          if (expense.isSplit &&
                              participantNames.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            AvatarFanStack(
                              labels: participantNames,
                              size: 22,
                            ),
                          ],
                          if (useVerticalLayout) ...[
                            const SizedBox(height: 6),
                            trailingWidget,
                          ],
                        ],
                      ),
                    ),
                    if (!useVerticalLayout) ...[
                      const SizedBox(width: 12),
                      trailingWidget,
                    ],
                  ],
                ),
              ),
            ),
          ),
          if (showDivider)
            Divider(
              height: 1,
              thickness: 1,
              indent: 61,
              color: tokens.hairline,
            ),
        ],
      ),
    );

    // Only stagger above-the-fold initial items to keep scrolled lists snappy.
    if (animationIndex < 6) {
      return StaggeredSlideFade(
        index: animationIndex,
        maxDelay: const Duration(milliseconds: 220),
        child: rowContent,
      );
    }
    return rowContent;
  }

  String _buildSubtitle() {
    final categoryLabel = _categoryLabel(expense.category);
    final dateLabel = _formatShortDate(expense.createdAt);
    if (isPersonalMode) {
      final source = expense.isSettlement
          ? 'Settlement'
          : (expense.isSplit ? 'From Split' : 'Personal');
      return '$categoryLabel · $source · $dateLabel';
    }
    final payer =
        paidByLabel ?? (expense.paidByUid == currentUid ? 'You' : 'Friend');
    return '$categoryLabel · Total ${MoneyUtils.formatInr(expense.totalPaise)} · paid by $payer · $dateLabel';
  }

  Widget _buildPersonalTrailing(
    MonetraColors tokens, {
    required bool alignStart,
  }) {
    final mySharePaise = expense.sharePaiseFor(currentUid);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment:
          alignStart ? CrossAxisAlignment.start : CrossAxisAlignment.end,
      children: [
        Text(
          MoneyUtils.formatInr(mySharePaise),
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.2,
            color: tokens.textPrimary,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(height: 2),
        Text(
          expense.isSplit ? 'Your share' : 'Personal',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: tokens.textSecondary,
          ),
        ),
      ],
    );
  }

  Widget _buildSplitTrailing(
    MonetraColors tokens, {
    required bool alignStart,
  }) {
    final netPaise = expense.netBalancePaiseFor(currentUid);
    if (netPaise == 0) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment:
            alignStart ? CrossAxisAlignment.start : CrossAxisAlignment.end,
        children: [
          Text(
            MoneyUtils.formatInr(0),
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: tokens.textSecondary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 2),
          Text(
            expense.isSolo ? 'Solo' : 'Settled',
            style: TextStyle(
              fontSize: 12,
              color: tokens.textSecondary,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      );
    }

    final isOwedToMe = netPaise > 0;
    final color = isOwedToMe ? tokens.positive : tokens.negative;
    final prefix = isOwedToMe ? '+' : '-';

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment:
          alignStart ? CrossAxisAlignment.start : CrossAxisAlignment.end,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              isOwedToMe
                  ? Icons.arrow_upward_rounded
                  : Icons.arrow_downward_rounded,
              size: 13,
              color: color,
            ),
            const SizedBox(width: 2),
            Text(
              '$prefix${MoneyUtils.formatInr(netPaise.abs())}',
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.2,
                color: color,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          isOwedToMe ? 'You get' : 'You owe',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: tokens.textSecondary,
          ),
        ),
      ],
    );
  }

  ({Color bg, Color fg}) _categoryBadgeStyle(
    ExpenseCategory category, {
    required bool isDark,
    required bool isSettlement,
  }) {
    if (isSettlement) {
      return isDark
          ? (bg: const Color(0xFF143523), fg: const Color(0xFF4ADE80))
          : (bg: const Color(0xFFDCFCE7), fg: const Color(0xFF15803D));
    }
    switch (category) {
      case ExpenseCategory.food:
        return isDark
            ? (bg: const Color(0xFF3A1F14), fg: const Color(0xFFFB923C))
            : (bg: const Color(0xFFFFEDE6), fg: const Color(0xFFC2410C));
      case ExpenseCategory.travel:
        return isDark
            ? (bg: const Color(0xFF0F2C3F), fg: const Color(0xFF38BDF8))
            : (bg: const Color(0xFFE0F2FE), fg: const Color(0xFF0369A1));
      case ExpenseCategory.shopping:
        return isDark
            ? (bg: const Color(0xFF2D1B44), fg: const Color(0xFFC084FC))
            : (bg: const Color(0xFFF3E8FF), fg: const Color(0xFF7E22CE));
      case ExpenseCategory.bills:
        return isDark
            ? (bg: const Color(0xFF38280B), fg: const Color(0xFFFBBF24))
            : (bg: const Color(0xFFFEF3C7), fg: const Color(0xFFB45309));
      case ExpenseCategory.entertainment:
        return isDark
            ? (bg: const Color(0xFF3B152B), fg: const Color(0xFFF472B6))
            : (bg: const Color(0xFFFCE7F3), fg: const Color(0xFFBE185D));
      case ExpenseCategory.other:
        return isDark
            ? (bg: const Color(0xFF1F2430), fg: const Color(0xFF9CA3AF))
            : (bg: const Color(0xFFEEEFF4), fg: const Color(0xFF374151));
    }
  }

  IconData _categoryIcon(ExpenseCategory category) {
    switch (category) {
      case ExpenseCategory.food:
        return Icons.restaurant_rounded;
      case ExpenseCategory.travel:
        return Icons.directions_car_filled_rounded;
      case ExpenseCategory.shopping:
        return Icons.shopping_bag_rounded;
      case ExpenseCategory.bills:
        return Icons.bolt_rounded;
      case ExpenseCategory.entertainment:
        return Icons.movie_rounded;
      case ExpenseCategory.other:
        return Icons.category_rounded;
    }
  }

  String _categoryLabel(ExpenseCategory category) {
    final raw = category.name;
    return raw[0].toUpperCase() + raw.substring(1);
  }

  String _formatShortDate(DateTime date) {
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
    return '${date.day} ${months[date.month - 1]}';
  }
}
