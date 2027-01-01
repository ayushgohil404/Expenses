import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import '../models/budget_models.dart';
import '../models/expense.dart';

/// Local recurring bills and historical weekly summaries.
class BudgetService {
  BudgetService({Future<SharedPreferences> Function()? prefsProvider})
      : _prefsProvider = prefsProvider ?? SharedPreferences.getInstance;

  final Future<SharedPreferences> Function() _prefsProvider;

  static String _billsKey(String uid) => 'monetra_bills_v1_$uid';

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
}
