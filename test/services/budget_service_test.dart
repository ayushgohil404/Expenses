import 'package:expenses/models/budget_models.dart';
import 'package:expenses/models/expense.dart';
import 'package:expenses/services/budget_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('Weekly activity counts settlements without adding to spend', () {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final service = BudgetService();
    final now = DateTime(2026, 4, 16);
    final expenses = [
      Expense(
        id: 'e1',
        title: 'Groceries',
        totalPaise: 600000, // ₹6,000
        category: ExpenseCategory.food,
        createdAt: DateTime(2026, 4, 10),
        isSplit: false,
        paidByUid: 'u1',
        participantIds: const ['u1'],
        shares: const {'u1': 600000},
      ),
      Expense(
        id: 'e2',
        title: 'Settlement',
        totalPaise: 200000,
        category: ExpenseCategory.other,
        createdAt: DateTime(2026, 4, 12),
        isSplit: true,
        isSettlement: true,
        paidByUid: 'u1',
        participantIds: const ['u1', 'u2'],
        shares: const {'u1': 0, 'u2': 200000},
      ),
    ];

    final wrapped = service.buildWeeklyWrapped(
      expenses: expenses,
      currentUid: 'u1',
      now: now,
    );

    expect(wrapped.thisWeekTotalPaise, 600000);
    expect(wrapped.topCategory, ExpenseCategory.food);
    expect(wrapped.splitCount, 1);
    expect(wrapped.entryCount, 1);
  });

  test('BudgetService builds Weekly Wrapped summary & persists recurring bills',
      () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final service = BudgetService();
    final bill = RecurringBill(
      id: 'b1',
      title: 'Wi-Fi Fiber',
      amountPaise: 99900,
      dueDay: 15,
      category: ExpenseCategory.bills,
    );
    await service.saveRecurringBills('u1', [bill]);
    final loaded = await service.loadRecurringBills('u1');
    expect(loaded.length, 1);
    expect(loaded.first.projectedYearlyPaise, 99900 * 12);

    final wrapped = service.buildWeeklyWrapped(
      expenses: [
        Expense(
          id: 'w1',
          title: 'Lunch',
          totalPaise: 80000,
          category: ExpenseCategory.food,
          createdAt: DateTime(2026, 4, 15),
          isSplit: true,
          paidByUid: 'u1',
          participantIds: const ['u1', 'u2'],
          shares: const {'u1': 40000, 'u2': 40000},
        ),
      ],
      currentUid: 'u1',
      now: DateTime(2026, 4, 16),
    );
    expect(wrapped.thisWeekTotalPaise, 40000);
    expect(wrapped.topCategory, ExpenseCategory.food);
    expect(wrapped.netSplitDeltaPaise, 40000);
  });
}
