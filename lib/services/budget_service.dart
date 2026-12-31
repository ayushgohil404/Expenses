import 'dart:convert';
import 'dart:math' as math;

import 'package:shared_preferences/shared_preferences.dart';
import '../models/budget_models.dart';
import '../models/expense.dart';

/// Local-first personal budgeting, Safe-to-Spend daily pacing, Weekly Wrapped
/// story analytics, Recurring Bills tracking, and Indian Finance Calculators
/// (reverse-engineered AboutMoney productivity toolkit with zero bank logins).
class BudgetService {
  BudgetService({Future<SharedPreferences> Function()? prefsProvider})
      : _prefsProvider = prefsProvider ?? SharedPreferences.getInstance;

  final Future<SharedPreferences> Function() _prefsProvider;

  static String _budgetKey(String uid) => 'monetra_budget_v1_$uid';
  static String _billsKey(String uid) => 'monetra_bills_v1_$uid';

  Future<BudgetConfig> loadBudgetConfig(String uid) async {
    try {
      final prefs = await _prefsProvider();
      final raw = prefs.getString(_budgetKey(uid));
      if (raw == null || raw.isEmpty) return const BudgetConfig();
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return BudgetConfig.fromMap(decoded);
      }
      if (decoded is Map) {
        return BudgetConfig.fromMap(Map<String, dynamic>.from(decoded));
      }
    } catch (_) {}
    return const BudgetConfig();
  }

  Future<void> saveBudgetConfig(String uid, BudgetConfig config) async {
    final prefs = await _prefsProvider();
    await prefs.setString(_budgetKey(uid), jsonEncode(config.toMap()));
  }

  Future<List<RecurringBill>> loadRecurringBills(String uid) async {
    try {
      final prefs = await _prefsProvider();
      final raw = prefs.getString(_billsKey(uid));
      if (raw == null || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .whereType<Map>()
            .map((e) => RecurringBill.fromMap(Map<String, dynamic>.from(e)))
            .where((b) => b.id.isNotEmpty)
            .toList()
          ..sort((a, b) => a.dueDay.compareTo(b.dueDay));
      }
    } catch (_) {}
    return const [];
  }

  Future<void> saveRecurringBills(
    String uid,
    List<RecurringBill> bills,
  ) async {
    final prefs = await _prefsProvider();
    await prefs.setString(
      _billsKey(uid),
      jsonEncode(bills.map((b) => b.toMap()).toList()),
    );
  }

  /// Computes daily Safe-to-Spend allowance and monthly pace projection.
  BudgetPacingSnapshot computePacing({
    required List<Expense> expenses,
    required String currentUid,
    required BudgetConfig config,
    DateTime? now,
  }) {
    final current = now ?? DateTime.now();
    final totalDaysInMonth = DateTime(current.year, current.month + 1, 0).day;
    final elapsedDays = current.day.clamp(1, totalDaysInMonth);
    final remainingDays = (totalDaysInMonth - current.day + 1).clamp(1, 31);

    final spentThisMonthPaise = expenses
        .where(
          (e) =>
              !e.isSettlement &&
              e.participantIds.contains(currentUid) &&
              e.createdAt.year == current.year &&
              e.createdAt.month == current.month,
        )
        .fold<int>(0, (sum, e) => sum + e.sharePaiseFor(currentUid));

    final limit = config.monthlyLimitPaise;
    final remaining = limit - spentThisMonthPaise;
    final safeDaily =
        remaining <= 0 ? 0 : (remaining / remainingDays).round();
    final idealDaily =
        limit <= 0 ? 0 : (limit / totalDaysInMonth).round();
    final actualDaily = (spentThisMonthPaise / elapsedDays).round();
    final projected = actualDaily * totalDaysInMonth;

    final progress =
        limit <= 0 ? 0.0 : (spentThisMonthPaise / limit).clamp(0.0, 1.0);
    final expectedFraction = elapsedDays / totalDaysInMonth;
    final isOverPace = limit > 0 &&
        ((spentThisMonthPaise / limit) > (expectedFraction + 0.08));

    return BudgetPacingSnapshot(
      monthlyLimitPaise: limit,
      spentThisMonthPaise: spentThisMonthPaise,
      remainingThisMonthPaise: remaining,
      safeDailyAllowancePaise: safeDaily,
      idealDailyRatePaise: idealDaily,
      actualDailyRatePaise: actualDaily,
      remainingDaysInMonth: remainingDays,
      progressFraction: progress,
      isOverPace: isOverPace,
      projectedMonthTotalPaise: projected,
    );
  }

  /// Summarizes current 7-day rolling spend vs prior 7 days for Weekly Wrapped.
  WeeklyWrappedSummary buildWeeklyWrapped({
    required List<Expense> expenses,
    required String currentUid,
    DateTime? now,
  }) {
    final anchor = now ?? DateTime.now();
    final today = DateTime(anchor.year, anchor.month, anchor.day);
    final thisWeekStart = today.subtract(const Duration(days: 6));
    final lastWeekStart = thisWeekStart.subtract(const Duration(days: 7));

    var thisWeekTotal = 0;
    var lastWeekTotal = 0;
    var entryCount = 0;
    var splitCount = 0;
    var netSplitDelta = 0;
    final byCategory = <ExpenseCategory, int>{};
    final byWeekday = <int, int>{};

    for (final e in expenses) {
      if (!e.participantIds.contains(currentUid)) continue;
      final d = DateTime(e.createdAt.year, e.createdAt.month, e.createdAt.day);

      if (!d.isBefore(thisWeekStart) && !d.isAfter(today)) {
        if (!e.isSettlement) {
          final myShare = e.sharePaiseFor(currentUid);
          thisWeekTotal += myShare;
          entryCount++;
          byCategory[e.category] = (byCategory[e.category] ?? 0) + myShare;
          byWeekday[d.weekday] = (byWeekday[d.weekday] ?? 0) + myShare;
        }
        if (e.isSplit) {
          splitCount++;
          netSplitDelta += e.netBalancePaiseFor(currentUid);
        }
      } else if (!d.isBefore(lastWeekStart) && d.isBefore(thisWeekStart)) {
        if (!e.isSettlement) {
          lastWeekTotal += e.sharePaiseFor(currentUid);
        }
      }
    }

    ExpenseCategory? topCat;
    var topCatPaise = 0;
    for (final entry in byCategory.entries) {
      if (entry.value > topCatPaise) {
        topCatPaise = entry.value;
        topCat = entry.key;
      }
    }

    int? peakWeekday;
    var peakDayPaise = 0;
    for (final entry in byWeekday.entries) {
      if (entry.value > peakDayPaise) {
        peakDayPaise = entry.value;
        peakWeekday = entry.key;
      }
    }

    const weekdayNames = <int, String>{
      DateTime.monday: 'Monday',
      DateTime.tuesday: 'Tuesday',
      DateTime.wednesday: 'Wednesday',
      DateTime.thursday: 'Thursday',
      DateTime.friday: 'Friday',
      DateTime.saturday: 'Saturday',
      DateTime.sunday: 'Sunday',
    };

    return WeeklyWrappedSummary(
      thisWeekTotalPaise: thisWeekTotal,
      lastWeekTotalPaise: lastWeekTotal,
      entryCount: entryCount,
      topCategory: topCat,
      topCategoryPaise: topCatPaise,
      peakDayLabel: peakWeekday != null ? weekdayNames[peakWeekday] : null,
      peakDayPaise: peakDayPaise,
      splitCount: splitCount,
      netSplitDeltaPaise: netSplitDelta,
    );
  }

  /// Calculates estimated monthly EMI in whole INR from principal (INR), annual
  /// interest rate (%), and tenure in months.
  static int calculateMonthlyEmiInr({
    required double principalInr,
    required double annualRatePercent,
    required int tenureMonths,
  }) {
    if (principalInr <= 0 || tenureMonths <= 0) return 0;
    final monthlyRate = annualRatePercent / 12 / 100;
    if (monthlyRate <= 0) return (principalInr / tenureMonths).round();
    final factor = math.pow(1 + monthlyRate, tenureMonths).toDouble();
    final emi = principalInr * monthlyRate * factor / (factor - 1);
    return emi.round();
  }

  /// Calculates projected SIP future value in whole INR from monthly deposit,
  /// expected annual return (%), and tenure in years.
  static ({int investedInr, int futureValueInr}) calculateSipInr({
    required double monthlyDepositInr,
    required double annualReturnPercent,
    required int years,
  }) {
    if (monthlyDepositInr <= 0 || years <= 0) {
      return (investedInr: 0, futureValueInr: 0);
    }
    final months = years * 12;
    final invested = (monthlyDepositInr * months).round();
    final r = annualReturnPercent / 12 / 100;
    if (r <= 0) return (investedInr: invested, futureValueInr: invested);
    final factor = math.pow(1 + r, months).toDouble();
    final fv = monthlyDepositInr * ((factor - 1) / r) * (1 + r);
    return (investedInr: invested, futureValueInr: fv.round());
  }

  /// Illustrative Indian FY 2025-26 New vs Old Regime income tax comparison
  /// (including standard deduction for salaried estimate + 4% health & education cess).
  static ({int newRegimeTaxInr, int oldRegimeTaxInr}) compareIndiaIncomeTax({
    required int annualIncomeInr,
    int oldRegimeDeductionsInr = 150000,
  }) {
    if (annualIncomeInr <= 0) {
      return (newRegimeTaxInr: 0, oldRegimeTaxInr: 0);
    }

    // New Regime FY 2025-26 Budget slabs (₹75,000 standard deduction + ₹12L rebate)
    final newTaxable = math.max(0, annualIncomeInr - 75000);
    var newBase = 0.0;
    if (newTaxable > 1200000) {
      final slabs = <({int cap, double rate})>[
        (cap: 400000, rate: 0.00),
        (cap: 800000, rate: 0.05),
        (cap: 1200000, rate: 0.10),
        (cap: 1600000, rate: 0.15),
        (cap: 2000000, rate: 0.20),
        (cap: 2400000, rate: 0.25),
      ];
      var prev = 0;
      for (final s in slabs) {
        if (newTaxable <= prev) break;
        final chunk = math.min(newTaxable, s.cap) - prev;
        if (chunk > 0) newBase += chunk * s.rate;
        prev = s.cap;
      }
      if (newTaxable > 2400000) {
        newBase += (newTaxable - 2400000) * 0.30;
      }
    }
    final newWithCess = (newBase * 1.04).round();

    // Old Regime slabs (₹50,000 standard deduction + Chapter VI-A deductions, 87A <= ₹5L)
    final oldTaxable =
        math.max(0, annualIncomeInr - 50000 - oldRegimeDeductionsInr.clamp(0, 1000000));
    var oldBase = 0.0;
    if (oldTaxable > 500000) {
      if (oldTaxable > 250000) {
        oldBase += (math.min(oldTaxable, 500000) - 250000) * 0.05;
      }
      if (oldTaxable > 500000) {
        oldBase += (math.min(oldTaxable, 1000000) - 500000) * 0.20;
      }
      if (oldTaxable > 1000000) {
        oldBase += (oldTaxable - 1000000) * 0.30;
      }
    }
    final oldWithCess = (oldBase * 1.04).round();

    return (
      newRegimeTaxInr: newWithCess,
      oldRegimeTaxInr: oldWithCess,
    );
  }
}
