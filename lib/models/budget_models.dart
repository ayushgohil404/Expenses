import '../models/expense.dart';

/// Billing cadence for recurring bills & subscriptions.
enum RecurringCadence {
  monthly,
  yearly,
  weekly;

  static RecurringCadence fromString(String? raw) {
    return RecurringCadence.values.firstWhere(
      (v) => v.name == raw?.trim().toLowerCase(),
      orElse: () => RecurringCadence.monthly,
    );
  }

  String get label => switch (this) {
        RecurringCadence.monthly => 'Monthly',
        RecurringCadence.yearly => 'Yearly',
        RecurringCadence.weekly => 'Weekly',
      };
}

/// Recurring subscription / EMI / bill item tracked alongside Splits in Tab 1.
class RecurringBill {
  final String id;
  final String title;
  final int amountPaise;
  final int dueDay;
  final ExpenseCategory category;
  final RecurringCadence cadence;
  final bool isAutoReminder;

  const RecurringBill({
    required this.id,
    required this.title,
    required this.amountPaise,
    required this.dueDay,
    required this.category,
    this.cadence = RecurringCadence.monthly,
    this.isAutoReminder = true,
  });

  int get projectedYearlyPaise => switch (cadence) {
        RecurringCadence.monthly => amountPaise * 12,
        RecurringCadence.weekly => amountPaise * 52,
        RecurringCadence.yearly => amountPaise,
      };

  /// Computes next upcoming occurrence date relative to [anchor].
  DateTime nextDueDate(DateTime anchor) {
    final safeDay = dueDay.clamp(1, 28);
    final candidateThisMonth = DateTime(anchor.year, anchor.month, safeDay);
    final anchorDay = DateTime(anchor.year, anchor.month, anchor.day);
    if (!candidateThisMonth.isBefore(anchorDay)) {
      return candidateThisMonth;
    }
    final nextMonthYear =
        anchor.month == 12 ? anchor.year + 1 : anchor.year;
    final nextMonth = anchor.month == 12 ? 1 : anchor.month + 1;
    return DateTime(nextMonthYear, nextMonth, safeDay);
  }

  Map<String, dynamic> toMap() => <String, dynamic>{
        'id': id,
        'title': title,
        'amountPaise': amountPaise,
        'dueDay': dueDay,
        'category': category.name,
        'cadence': cadence.name,
        'isAutoReminder': isAutoReminder,
      };

  factory RecurringBill.fromMap(Map<String, dynamic> map) {
    return RecurringBill(
      id: (map['id'] ?? '').toString(),
      title: (map['title'] ?? 'Recurring Bill').toString(),
      amountPaise: (map['amountPaise'] as num?)?.toInt() ?? 0,
      dueDay: ((map['dueDay'] as num?)?.toInt() ?? 1).clamp(1, 28),
      category: ExpenseCategory.values.firstWhere(
        (c) => c.name == map['category']?.toString(),
        orElse: () => ExpenseCategory.bills,
      ),
      cadence: RecurringCadence.fromString(map['cadence']?.toString()),
      isAutoReminder: map['isAutoReminder'] != false,
    );
  }
}

/// User's monthly budget target + optional per-category spending caps.
class BudgetConfig {
  final int monthlyLimitPaise;
  final Map<ExpenseCategory, int> categoryCapsPaise;

  const BudgetConfig({
    this.monthlyLimitPaise = 2000000, // ₹20,000 default
    this.categoryCapsPaise = const <ExpenseCategory, int>{},
  });

  BudgetConfig copyWith({
    int? monthlyLimitPaise,
    Map<ExpenseCategory, int>? categoryCapsPaise,
  }) {
    return BudgetConfig(
      monthlyLimitPaise: monthlyLimitPaise ?? this.monthlyLimitPaise,
      categoryCapsPaise: categoryCapsPaise ?? this.categoryCapsPaise,
    );
  }

  Map<String, dynamic> toMap() => <String, dynamic>{
        'monthlyLimitPaise': monthlyLimitPaise,
        'categoryCapsPaise': <String, int>{
          for (final entry in categoryCapsPaise.entries)
            entry.key.name: entry.value,
        },
      };

  factory BudgetConfig.fromMap(Map<String, dynamic> map) {
    final rawCaps = map['categoryCapsPaise'];
    final caps = <ExpenseCategory, int>{};
    if (rawCaps is Map) {
      for (final entry in rawCaps.entries) {
        final cat = ExpenseCategory.values.where(
          (c) => c.name == entry.key.toString(),
        );
        final val = (entry.value as num?)?.toInt() ?? 0;
        if (cat.isNotEmpty && val > 0) {
          caps[cat.first] = val;
        }
      }
    }
    return BudgetConfig(
      monthlyLimitPaise:
          ((map['monthlyLimitPaise'] as num?)?.toInt() ?? 2000000)
              .clamp(0, 100000000),
      categoryCapsPaise: caps,
    );
  }
}

/// Forward-looking daily pacing snapshot (AboutMoney-style Safe-to-Spend meter).
class BudgetPacingSnapshot {
  final int monthlyLimitPaise;
  final int spentThisMonthPaise;
  final int remainingThisMonthPaise;
  final int safeDailyAllowancePaise;
  final int idealDailyRatePaise;
  final int actualDailyRatePaise;
  final int remainingDaysInMonth;
  final double progressFraction;
  final bool isOverPace;
  final int projectedMonthTotalPaise;

  const BudgetPacingSnapshot({
    required this.monthlyLimitPaise,
    required this.spentThisMonthPaise,
    required this.remainingThisMonthPaise,
    required this.safeDailyAllowancePaise,
    required this.idealDailyRatePaise,
    required this.actualDailyRatePaise,
    required this.remainingDaysInMonth,
    required this.progressFraction,
    required this.isOverPace,
    required this.projectedMonthTotalPaise,
  });

  bool get isOverBudget => spentThisMonthPaise > monthlyLimitPaise;
}

/// Weekly Wrapped story snapshot generated from real ledger entries.
class WeeklyWrappedSummary {
  final int thisWeekTotalPaise;
  final int lastWeekTotalPaise;
  final int entryCount;
  final ExpenseCategory? topCategory;
  final int topCategoryPaise;
  final String? peakDayLabel;
  final int peakDayPaise;
  final int splitCount;
  final int netSplitDeltaPaise;

  const WeeklyWrappedSummary({
    required this.thisWeekTotalPaise,
    required this.lastWeekTotalPaise,
    required this.entryCount,
    required this.topCategory,
    required this.topCategoryPaise,
    required this.peakDayLabel,
    required this.peakDayPaise,
    required this.splitCount,
    required this.netSplitDeltaPaise,
  });

  double? get weekOverWeekDeltaPct {
    if (lastWeekTotalPaise <= 0) return null;
    return ((thisWeekTotalPaise - lastWeekTotalPaise) / lastWeekTotalPaise) *
        100;
  }
}
