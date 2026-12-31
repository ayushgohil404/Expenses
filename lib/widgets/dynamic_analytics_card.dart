import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;
import 'package:material_ui/material_ui.dart';
import '../models/expense.dart';
import '../utils/money_utils.dart';
import 'motion_primitives.dart';

/// Animated, interactive Category Breakdown & Spending Pulse card with a
/// smooth morphing donut chart, center rolling total, collapsible header,
/// and tap-to-filter category bars.
class DynamicAnalyticsCard extends StatefulWidget {
  final List<Expense> expenses;
  final String currentUid;
  final bool isPersonalMode;
  final ExpenseCategory? selectedCategory;
  final ValueChanged<ExpenseCategory?> onCategoryTap;
  final bool initiallyExpanded;
  final String? title;
  final EdgeInsetsGeometry margin;
  final int maxVisibleCategories;

  const DynamicAnalyticsCard({
    super.key,
    required this.expenses,
    required this.currentUid,
    required this.isPersonalMode,
    required this.selectedCategory,
    required this.onCategoryTap,
    this.initiallyExpanded = true,
    this.title,
    this.margin = const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
    this.maxVisibleCategories = 6,
  });

  @override
  State<DynamicAnalyticsCard> createState() => _DynamicAnalyticsCardState();
}

class _CategorySliceData {
  final ExpenseCategory category;
  final int paise;
  final double fraction;

  const _CategorySliceData({
    required this.category,
    required this.paise,
    required this.fraction,
  });
}

class _DynamicAnalyticsCardState extends State<DynamicAnalyticsCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _chartController;
  late final CurvedAnimation _chartCurve;

  late bool _isExpanded;
  late List<_CategorySliceData> _slices;
  late int _totalPaise;
  Map<ExpenseCategory, int> _categoryTotals = const {};

  Map<ExpenseCategory, double> _fromFractions = const {};
  Map<ExpenseCategory, double> _toFractions = const {};
  Map<ExpenseCategory, double> _fromSelectionWeights = const {};
  Map<ExpenseCategory, double> _toSelectionWeights = const {};
  bool _initialDependenciesDone = false;

  @override
  void initState() {
    super.initState();
    _isExpanded = widget.initiallyExpanded;
    _chartController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 540),
    );
    _chartCurve = CurvedAnimation(
      parent: _chartController,
      curve: Curves.easeOutCubic,
    );
    _recomputeMetrics(initialMount: true);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialDependenciesDone) return;
    _initialDependenciesDone = true;

    if (MediaQuery.disableAnimationsOf(context)) {
      _chartController.value = 1.0;
    } else {
      unawaited(_chartController.forward());
    }
  }

  @override
  void didUpdateWidget(covariant DynamicAnalyticsCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final newTotals = _computeCategoryTotals();
    final totalsChanged = !_intMapsEqual(_categoryTotals, newTotals);
    final selectionChanged =
        oldWidget.selectedCategory != widget.selectedCategory;
    final modeChanged = oldWidget.isPersonalMode != widget.isPersonalMode ||
        oldWidget.currentUid != widget.currentUid ||
        oldWidget.maxVisibleCategories != widget.maxVisibleCategories;

    if (totalsChanged || selectionChanged || modeChanged) {
      _animateToUpdatedMetrics(precomputedTotals: newTotals);
    }
  }

  @override
  void dispose() {
    _chartCurve.dispose();
    _chartController.dispose();
    super.dispose();
  }

  Map<ExpenseCategory, int> _computeCategoryTotals() {
    final totals = <ExpenseCategory, int>{};
    for (final expense in widget.expenses) {
      if (expense.isSettlement) continue;
      if (!widget.isPersonalMode && !expense.isSplit) continue;

      final paise = widget.isPersonalMode
          ? expense.sharePaiseFor(widget.currentUid)
          : expense.totalPaise;
      if (paise <= 0) continue;

      totals[expense.category] = (totals[expense.category] ?? 0) + paise;
    }
    return totals;
  }

  bool _intMapsEqual(Map<ExpenseCategory, int> a, Map<ExpenseCategory, int> b) {
    if (a.length != b.length) return false;
    for (final entry in a.entries) {
      if (b[entry.key] != entry.value) return false;
    }
    return true;
  }

  void _recomputeMetrics({
    required bool initialMount,
    Map<ExpenseCategory, int>? precomputedTotals,
  }) {
    final totals = precomputedTotals ?? _computeCategoryTotals();
    final total = totals.values.fold<int>(0, (sum, value) => sum + value);

    final sortedEntries = totals.entries.toList()
      ..sort((a, b) {
        final cmp = b.value.compareTo(a.value);
        return cmp != 0 ? cmp : a.key.index.compareTo(b.key.index);
      });

    final slices = <_CategorySliceData>[];
    final targetFractions = <ExpenseCategory, double>{};
    final targetWeights = <ExpenseCategory, double>{};

    for (final entry in sortedEntries) {
      final fraction = total > 0 ? entry.value / total : 0.0;
      slices.add(
        _CategorySliceData(
          category: entry.key,
          paise: entry.value,
          fraction: fraction,
        ),
      );
      targetFractions[entry.key] = fraction;
      targetWeights[entry.key] = _targetWeightFor(entry.key);
    }

    _categoryTotals = totals;
    _slices = slices;
    _totalPaise = total;
    _toFractions = targetFractions;
    _toSelectionWeights = targetWeights;

    if (initialMount) {
      _fromFractions = const {};
      _fromSelectionWeights = Map<ExpenseCategory, double>.from(targetWeights);
    }
  }

  double _targetWeightFor(ExpenseCategory category) {
    final selected = widget.selectedCategory;
    if (selected == null) return 0.65;
    return selected == category ? 1.0 : 0.25;
  }

  void _animateToUpdatedMetrics({Map<ExpenseCategory, int>? precomputedTotals}) {
    final currentT = _chartCurve.value;
    final snapshotFractions = <ExpenseCategory, double>{};
    final snapshotWeights = <ExpenseCategory, double>{};

    for (final cat in ExpenseCategory.values) {
      snapshotFractions[cat] = lerpDouble(
            _fromFractions[cat] ?? 0.0,
            _toFractions[cat] ?? 0.0,
            currentT,
          ) ??
          0.0;
      snapshotWeights[cat] = lerpDouble(
            _fromSelectionWeights[cat] ?? 0.65,
            _toSelectionWeights[cat] ?? 0.65,
            currentT,
          ) ??
          0.65;
    }

    _fromFractions = snapshotFractions;
    _fromSelectionWeights = snapshotWeights;
    _recomputeMetrics(
      initialMount: false,
      precomputedTotals: precomputedTotals,
    );

    if (!_fractionsClose(_fromFractions, _toFractions) ||
        !_fractionsClose(_fromSelectionWeights, _toSelectionWeights)) {
      if (MediaQuery.disableAnimationsOf(context)) {
        _chartController.value = 1.0;
      } else {
        unawaited(_chartController.forward(from: 0.0));
      }
    }
  }

  bool _fractionsClose(
    Map<ExpenseCategory, double> a,
    Map<ExpenseCategory, double> b,
  ) {
    for (final cat in ExpenseCategory.values) {
      if (((a[cat] ?? 0.0) - (b[cat] ?? 0.0)).abs() > 0.0001) {
        return false;
      }
    }
    return true;
  }

  int get _displayCenterPaise {
    final selected = widget.selectedCategory;
    if (selected == null) return _totalPaise;
    for (final slice in _slices) {
      if (slice.category == selected) return slice.paise;
    }
    return 0;
  }

  String get _centerLabel {
    final selected = widget.selectedCategory;
    if (selected != null) {
      return _categoryLabel(selected);
    }
    return widget.isPersonalMode ? 'Your Spend' : 'Split Volume';
  }

  void _handleDonutTap(TapUpDetails details, double diameter) {
    if (_totalPaise <= 0 || _slices.isEmpty) return;

    final center = Offset(diameter / 2, diameter / 2);
    final delta = details.localPosition - center;
    final dist = delta.distance;
    final outerLimit = diameter / 2;
    final innerLimit = (diameter / 2) - 34.0;
    if (dist < innerLimit || dist > outerLimit) return;

    // Convert atan2 (-pi..pi, 0 at 3 o'clock) into clockwise angle from 12 o'clock.
    var angle = math.atan2(delta.dy, delta.dx) + (math.pi / 2);
    if (angle < 0) angle += 2 * math.pi;

    var start = 0.0;
    for (final slice in _slices) {
      final sweep = slice.fraction * 2 * math.pi;
      if (angle >= start && angle <= start + sweep) {
        final next =
            widget.selectedCategory == slice.category ? null : slice.category;
        widget.onCategoryTap(next);
        return;
      }
      start += sweep;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final textScale = MediaQuery.textScalerOf(context).scale(14);
    final isLargeText = textScale > 18;

    final visibleSlices = _slices.take(widget.maxVisibleCategories).toList();
    final topSlice = _slices.isNotEmpty ? _slices.first : null;

    return Card(
      margin: widget.margin,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildHeader(
            theme,
            disableAnimations: disableAnimations,
            isLargeText: isLargeText,
            topSlice: topSlice,
          ),
          if (disableAnimations)
            if (_isExpanded)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                child: _totalPaise == 0
                    ? _buildEmptyState(theme)
                    : _buildExpandedBody(
                        theme,
                        visibleSlices: visibleSlices,
                        isLargeText: isLargeText,
                        disableAnimations: disableAnimations,
                      ),
              )
            else
              const SizedBox(width: double.infinity, height: 0)
          else
            AnimatedCrossFade(
              duration: const Duration(milliseconds: 260),
              sizeCurve: Curves.easeOutCubic,
              firstCurve: Curves.easeOutCubic,
              secondCurve: Curves.easeOutCubic,
              crossFadeState: _isExpanded
                  ? CrossFadeState.showSecond
                  : CrossFadeState.showFirst,
              firstChild: const SizedBox(width: double.infinity, height: 0),
              secondChild: Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                child: _totalPaise == 0
                    ? _buildEmptyState(theme)
                    : _buildExpandedBody(
                        theme,
                        visibleSlices: visibleSlices,
                        isLargeText: isLargeText,
                        disableAnimations: disableAnimations,
                      ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildHeader(
    ThemeData theme, {
    required bool disableAnimations,
    required bool isLargeText,
    required _CategorySliceData? topSlice,
  }) {
    final cardTitle = widget.title ?? 'Spending Pulse';
    final selected = widget.selectedCategory;
    final String subtitleText;
    if (selected != null) {
      subtitleText = 'Filtered: ${_categoryLabel(selected)} · Tap chip to clear';
    } else if (topSlice != null) {
      final pct = (topSlice.fraction * 100).round();
      subtitleText = 'Top: ${_categoryLabel(topSlice.category)} ($pct%)';
    } else {
      subtitleText =
          widget.isPersonalMode ? 'Personal categories' : 'Split categories';
    }

    final compactAmountBadge = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(14),
      ),
      child: AnimatedCounterText(
        paise: _displayCenterPaise,
        compact: _displayCenterPaise >= 1000000,
        semanticsPrefix: _centerLabel,
        style: theme.textTheme.labelMedium?.copyWith(
          fontWeight: FontWeight.w700,
          color: theme.colorScheme.onSurface,
        ),
      ),
    );

    return MergeSemantics(
      child: Semantics(
        button: true,
        expanded: _isExpanded,
        label: '$cardTitle, $subtitleText',
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => setState(() => _isExpanded = !_isExpanded),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                PulseGlowDot(
                  size: 7.5,
                  active: _totalPaise > 0,
                  color: selected != null
                      ? _categoryColor(theme, selected)
                      : theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        cardTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        subtitleText,
                        maxLines: isLargeText ? 2 : 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      if (isLargeText) ...[
                        const SizedBox(height: 6),
                        compactAmountBadge,
                      ],
                    ],
                  ),
                ),
                if (!isLargeText) ...[
                  const SizedBox(width: 8),
                  compactAmountBadge,
                ],
                const SizedBox(width: 4),
                ExcludeSemantics(
                  child: AnimatedRotation(
                    turns: _isExpanded ? 0.5 : 0.0,
                    duration: disableAnimations
                        ? Duration.zero
                        : const Duration(milliseconds: 240),
                    curve: Curves.easeOutCubic,
                    child: Icon(
                      Icons.expand_more,
                      color: theme.colorScheme.onSurfaceVariant,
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

  Widget _buildEmptyState(ThemeData theme) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          ExcludeSemantics(
            child: Icon(
              Icons.donut_large_outlined,
              size: 28,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              widget.isPersonalMode
                  ? 'No personal category spend in this view yet.'
                  : 'No split category spend in this view yet.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildExpandedBody(
    ThemeData theme, {
    required List<_CategorySliceData> visibleSlices,
    required bool isLargeText,
    required bool disableAnimations,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final sideBySide = constraints.maxWidth >= 460 && !isLargeText;
        final donut = _buildDonutWidget(theme);
        final categoriesList = _buildCategoryList(
          theme,
          visibleSlices: visibleSlices,
          isLargeText: isLargeText,
          disableAnimations: disableAnimations,
        );

        if (sideBySide) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              donut,
              const SizedBox(width: 18),
              Expanded(child: categoriesList),
            ],
          );
        }

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(child: donut),
            const SizedBox(height: 14),
            categoriesList,
          ],
        );
      },
    );
  }

  Widget _buildDonutWidget(ThemeData theme) {
    const double diameter = 152.0;
    final palette = {
      for (final cat in ExpenseCategory.values) cat: _categoryColor(theme, cat),
    };

    return Semantics(
      label:
          '$_centerLabel donut chart, ${MoneyUtils.formatInr(_displayCenterPaise)}',
      child: GestureDetector(
        onTapUp: (details) => _handleDonutTap(details, diameter),
        child: SizedBox(
          width: diameter,
          height: diameter,
          child: Stack(
            alignment: Alignment.center,
            children: [
              AnimatedBuilder(
                animation: _chartCurve,
                builder: (context, _) {
                  return CustomPaint(
                    size: const Size(diameter, diameter),
                    painter: _DonutChartPainter(
                      progress: _chartCurve.value,
                      fromFractions: _fromFractions,
                      toFractions: _toFractions,
                      fromSelectionWeights: _fromSelectionWeights,
                      toSelectionWeights: _toSelectionWeights,
                      palette: palette,
                      selectedCategory: widget.selectedCategory,
                      trackColor: theme.colorScheme.surfaceContainerHighest,
                    ),
                  );
                },
              ),
              SizedBox(
                width: 90,
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          _centerLabel,
                          maxLines: 1,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(height: 2),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: AnimatedCounterText(
                          paise: _displayCenterPaise,
                          compact: _displayCenterPaise >= 1000000,
                          semanticsPrefix: _centerLabel,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: theme.colorScheme.onSurface,
                          ),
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
    );
  }

  Widget _buildCategoryList(
    ThemeData theme, {
    required List<_CategorySliceData> visibleSlices,
    required bool isLargeText,
    required bool disableAnimations,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < visibleSlices.length; i++) ...[
          if (i > 0) const SizedBox(height: 8),
          _CategoryBreakdownRow(
            slice: visibleSlices[i],
            color: _categoryColor(theme, visibleSlices[i].category),
            icon: _categoryIcon(visibleSlices[i].category),
            label: _categoryLabel(visibleSlices[i].category),
            isSelected: widget.selectedCategory == visibleSlices[i].category,
            hasActiveSelection: widget.selectedCategory != null,
            isLargeText: isLargeText,
            disableAnimations: disableAnimations,
            onTap: () {
              final cat = visibleSlices[i].category;
              widget.onCategoryTap(widget.selectedCategory == cat ? null : cat);
            },
          ),
        ],
        if (widget.selectedCategory != null) ...[
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: () => widget.onCategoryTap(null),
              icon: const Icon(Icons.filter_alt_off_outlined, size: 16),
              label: const Text('Clear filter'),
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
              ),
            ),
          ),
        ],
      ],
    );
  }

  Color _categoryColor(ThemeData theme, ExpenseCategory category) {
    final isDark = theme.brightness == Brightness.dark;
    switch (category) {
      case ExpenseCategory.food:
        return isDark ? const Color(0xFFFF9B76) : const Color(0xFFD96B43);
      case ExpenseCategory.travel:
        return isDark ? const Color(0xFF4DD0CE) : const Color(0xFF007A78);
      case ExpenseCategory.shopping:
        return isDark ? const Color(0xFFA99BFF) : const Color(0xFF6C5CE7);
      case ExpenseCategory.bills:
        return isDark ? const Color(0xFFFFBE4D) : const Color(0xFFC98200);
      case ExpenseCategory.entertainment:
        return isDark ? const Color(0xFFFF7EB3) : const Color(0xFFC23B75);
      case ExpenseCategory.other:
        return isDark ? const Color(0xFF90A4AE) : const Color(0xFF546E7A);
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

  String _categoryLabel(ExpenseCategory category) {
    final raw = category.name;
    return raw[0].toUpperCase() + raw.substring(1);
  }
}

class _CategoryBreakdownRow extends StatelessWidget {
  final _CategorySliceData slice;
  final Color color;
  final IconData icon;
  final String label;
  final bool isSelected;
  final bool hasActiveSelection;
  final bool isLargeText;
  final bool disableAnimations;
  final VoidCallback onTap;

  const _CategoryBreakdownRow({
    required this.slice,
    required this.color,
    required this.icon,
    required this.label,
    required this.isSelected,
    required this.hasActiveSelection,
    required this.isLargeText,
    required this.disableAnimations,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pctValue = (slice.fraction * 100).round();
    final amountLabel = MoneyUtils.formatInrCompact(slice.paise);
    final fullAmountLabel = MoneyUtils.formatInr(slice.paise);
    final dimmed = hasActiveSelection && !isSelected;

    final bgColor = isSelected
        ? color.withValues(alpha: 0.14)
        : theme.colorScheme.surfaceContainerLow;
    final borderColor = isSelected
        ? color
        : theme.colorScheme.outlineVariant.withValues(alpha: 0.55);

    final metricsWidget = Text(
      '$pctValue% · $amountLabel',
      style: theme.textTheme.labelMedium?.copyWith(
        fontWeight: FontWeight.w700,
        color: isSelected
            ? theme.colorScheme.onSurface
            : theme.colorScheme.onSurfaceVariant,
      ),
    );

    return Semantics(
      button: true,
      selected: isSelected,
      label:
          '$label: $pctValue%, $fullAmountLabel. ${isSelected ? 'Double tap to clear filter' : 'Double tap to filter'}',
      child: ExcludeSemantics(
        child: SpringTapScale(
          onTap: onTap,
          child: AnimatedOpacity(
            duration: disableAnimations
                ? Duration.zero
                : const Duration(milliseconds: 220),
            opacity: dimmed ? 0.55 : 1.0,
            child: AnimatedContainer(
              duration: disableAnimations
                  ? Duration.zero
                  : const Duration(milliseconds: 240),
              curve: Curves.easeOutCubic,
              constraints: const BoxConstraints(minHeight: 44),
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
              decoration: BoxDecoration(
                color: bgColor,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: borderColor,
                  width: isSelected ? 1.5 : 1.0,
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Icon(icon, size: 15, color: color),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          label,
                          maxLines: isLargeText ? 2 : 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight:
                                isSelected ? FontWeight.w700 : FontWeight.w600,
                          ),
                        ),
                      ),
                      if (!isLargeText) ...[
                        const SizedBox(width: 8),
                        metricsWidget,
                      ],
                    ],
                  ),
                  if (isLargeText) ...[
                    const SizedBox(height: 4),
                    Padding(
                      padding: const EdgeInsets.only(left: 32),
                      child: metricsWidget,
                    ),
                  ],
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: Container(
                      height: 5,
                      color: theme.colorScheme.surfaceContainerHighest,
                      alignment: Alignment.centerLeft,
                      child: TweenAnimationBuilder<double>(
                        tween: Tween<double>(
                          begin: 0.0,
                          end: slice.fraction.clamp(0.03, 1.0),
                        ),
                        duration: disableAnimations
                            ? Duration.zero
                            : const Duration(milliseconds: 420),
                        curve: Curves.easeOutCubic,
                        builder: (context, widthFactor, _) {
                          return FractionallySizedBox(
                            widthFactor: widthFactor,
                            child: Container(
                              decoration: BoxDecoration(
                                color: color,
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                          );
                        },
                      ),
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
}

class _DonutChartPainter extends CustomPainter {
  final double progress;
  final Map<ExpenseCategory, double> fromFractions;
  final Map<ExpenseCategory, double> toFractions;
  final Map<ExpenseCategory, double> fromSelectionWeights;
  final Map<ExpenseCategory, double> toSelectionWeights;
  final Map<ExpenseCategory, Color> palette;
  final ExpenseCategory? selectedCategory;
  final Color trackColor;

  const _DonutChartPainter({
    required this.progress,
    required this.fromFractions,
    required this.toFractions,
    required this.fromSelectionWeights,
    required this.toSelectionWeights,
    required this.palette,
    required this.selectedCategory,
    required this.trackColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    const baseStroke = 16.0;
    final baseRadius = (math.min(size.width, size.height) / 2) - 13.0;

    final trackPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = baseStroke
      ..color = trackColor.withValues(alpha: 0.55);
    canvas.drawCircle(center, baseRadius, trackPaint);

    final segments = <({
      ExpenseCategory category,
      double fraction,
      double weight,
    })>[];

    for (final cat in ExpenseCategory.values) {
      final f = lerpDouble(
            fromFractions[cat] ?? 0.0,
            toFractions[cat] ?? 0.0,
            progress,
          ) ??
          0.0;
      if (f <= 0.002) continue;
      final w = lerpDouble(
            fromSelectionWeights[cat] ?? 0.65,
            toSelectionWeights[cat] ?? 0.65,
            progress,
          ) ??
          0.65;
      segments.add((category: cat, fraction: f, weight: w));
    }

    if (segments.isEmpty) return;

    // Sort descending by target/current index order matching breakdown bars.
    segments.sort((a, b) {
      final bTarget = toFractions[b.category] ?? b.fraction;
      final aTarget = toFractions[a.category] ?? a.fraction;
      final cmp = bTarget.compareTo(aTarget);
      return cmp != 0 ? cmp : a.category.index.compareTo(b.category.index);
    });

    final hasMultiple = segments.length > 1;
    var startAngle = -math.pi / 2;

    for (final seg in segments) {
      final rawSweep = seg.fraction * 2 * math.pi;
      final color = palette[seg.category] ?? const Color(0xFF546E7A);

      // Weight maps ~0.25 (unselected dimmed) -> 0.65 (neutral) -> 1.0 (selected).
      final emphasis = ((seg.weight - 0.65) / 0.35).clamp(-1.0, 1.0);
      final strokeWidth = baseStroke + (emphasis > 0 ? emphasis * 4.5 : 0.0);
      final radius = baseRadius + (emphasis > 0 ? emphasis * 2.0 : 0.0);
      final opacity = emphasis < 0
          ? (1.0 + (emphasis * 0.66)).clamp(0.32, 1.0)
          : 1.0;

      if (!hasMultiple && rawSweep >= (2 * math.pi - 0.01)) {
        final fullPaint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth
          ..color = color.withValues(alpha: opacity);
        canvas.drawCircle(center, radius, fullPaint);
        startAngle += rawSweep;
        continue;
      }

      final gap = hasMultiple ? math.min(0.036, rawSweep * 0.25) : 0.0;
      final drawSweep = (rawSweep - gap).clamp(0.01, 2 * math.pi);
      final rect = Rect.fromCircle(center: center, radius: radius);

      if (emphasis > 0.1) {
        final glowPaint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth + 6.0
          ..strokeCap = StrokeCap.butt
          ..color = color.withValues(alpha: 0.18 * emphasis);
        canvas.drawArc(rect, startAngle + gap / 2, drawSweep, false, glowPaint);
      }

      final segPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.butt
        ..color = color.withValues(alpha: opacity);

      canvas.drawArc(
        rect,
        startAngle + gap / 2,
        drawSweep,
        false,
        segPaint,
      );
      startAngle += rawSweep;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutChartPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.selectedCategory != selectedCategory ||
        oldDelegate.trackColor != trackColor ||
        oldDelegate.toFractions != toFractions ||
        oldDelegate.fromFractions != fromFractions ||
        oldDelegate.toSelectionWeights != toSelectionWeights ||
        oldDelegate.fromSelectionWeights != fromSelectionWeights;
  }
}
