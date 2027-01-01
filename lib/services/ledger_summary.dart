import '../models/app_user.dart';
import '../models/expense.dart';
import '../models/expense_draft.dart';
import '../utils/money_utils.dart';

/// Factual, on-device answers. No ledger contents or questions leave this class.
class LedgerSummary {
  final _categories = <ExpenseCategory, int>{};
  final _balances = <String, int>{};
  final _names = <String, String>{};
  final List<Expense> _entries = [];
  final String uid;
  final DateTime now;

  LedgerSummary(
    this.uid,
    List<Expense> expenses,
    List<AppUser> friends, {
    DateTime? asOf,
  }) : now = asOf ?? DateTime.now() {
    for (final f in friends) {
      _names[f.uid] = f.displayName;
    }
    for (final e in expenses) {
      if (!e.participantIds.contains(uid)) continue;
      if (!e.isSettlement) {
        _entries.add(e);
        _categories[e.category] =
            (_categories[e.category] ?? 0) + e.sharePaiseFor(uid);
      }
      if (!e.isSplit) continue;
      for (final peer in e.participantIds) {
        if (peer == uid) continue;
        final delta = e.paidByUid == uid
            ? e.sharePaiseFor(peer)
            : e.paidByUid == peer
            ? -e.sharePaiseFor(uid)
            : 0;
        _balances[peer] = (_balances[peer] ?? 0) + delta;
      }
    }
  }

  String _label(ExpenseCategory category) =>
      category.name[0].toUpperCase() + category.name.substring(1);

  String _split({bool incoming = true, bool outgoing = true}) {
    final lines = <String>[];
    for (final entry in _balances.entries) {
      final name = _names[entry.key] ?? 'Split partner';
      final amount = MoneyUtils.formatAmount(entry.value.abs());
      if (incoming && entry.value > 0) lines.add('$name owes you $amount.');
      if (outgoing && entry.value < 0) lines.add('You owe $name $amount.');
    }
    return lines.isEmpty
        ? 'No matching outstanding balances.'
        : lines.join('\n');
  }

  AiSpendingInsights snapshot() {
    final sorted = _categories.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final total = _categories.values.fold<int>(0, (a, b) => a + b);
    final count = _entries.length;
    return AiSpendingInsights(
      headline: count == 0
          ? 'No expenses recorded yet.'
          : 'Your share across $count ${count == 1 ? "entry" : "entries"} is ${MoneyUtils.formatAmount(total)}.',
      topCategorySummary: sorted.isEmpty
          ? ''
          : 'Top category: ${_label(sorted.first.key)} · ${MoneyUtils.formatAmount(sorted.first.value)}',
      splitSummary: _split(),
      tips: [
        for (final e in sorted.skip(1))
          '${_label(e.key)} · ${MoneyUtils.formatAmount(e.value)}',
      ],
      generatedAt: now,
    );
  }

  String answer(String question) {
    final q = question.trim().toLowerCase();
    final words = q.split(RegExp('[^a-z]+')).toSet();
    const help =
        'Ask about recorded totals, a category like food, or who owes you. I can show past expenses only.';
    if (q.isEmpty ||
        RegExp(
          r'\b(should|recommend|invest|save|loan|budget|advice|tomorrow|next|afford)\b',
        ).hasMatch(q)) {
      return help;
    }
    if (words.contains('owes') || q.contains('owe me')) {
      return _split(outgoing: false);
    }
    if (q.contains('i owe')) return _split(incoming: false);
    if (words.contains('balances') || words.contains('balance')) {
      return _split();
    }
    final today = DateTime(now.year, now.month, now.day);
    DateTime? start, end;
    var period = 'loaded entries';
    if (words.contains('today')) {
      period = 'today';
      start = today;
      end = DateTime(now.year, now.month, now.day + 1);
    } else if (words.contains('yesterday')) {
      period = 'yesterday';
      start = DateTime(now.year, now.month, now.day - 1);
      end = today;
    } else if (q.contains('this month') || q.contains('last month')) {
      period = q.contains('last month') ? 'last month' : 'this month';
      start = DateTime(now.year, now.month - (period == 'last month' ? 1 : 0));
      end = DateTime(start.year, start.month + 1);
    } else if (RegExp(r'\b(week|year|month|days|last|since|between)\b|[0-9]')
        .hasMatch(q)) {
      return 'Try today, yesterday, this month or last month.';
    }
    final matches = ExpenseCategory.values
        .where((c) => words.contains(c.name))
        .toList();
    if (matches.length > 1) return 'Ask about one category at a time.';
    final category = matches.firstOrNull;
    final top = words.intersection({
      'top',
      'highest',
      'largest',
      'most',
    }).isNotEmpty;
    if (!top &&
        category == null &&
        words.intersection({
          'spend',
          'spent',
          'spending',
          'expenses',
          'total',
        }).isEmpty) {
      return help;
    }
    final sums = <ExpenseCategory, int>{};
    for (final e in _entries) {
      if (start != null &&
          (e.createdAt.isBefore(start) || !e.createdAt.isBefore(end!))) {
        continue;
      }
      if (category != null && category != e.category) continue;
      sums[e.category] = (sums[e.category] ?? 0) + e.sharePaiseFor(uid);
    }
    if (sums.isEmpty) return 'No matching expenses for $period.';
    if (top) {
      final first = sums.entries.reduce((a, b) => a.value >= b.value ? a : b);
      return 'Top category ($period): ${_label(first.key)} · ${MoneyUtils.formatAmount(first.value)}.';
    }
    final total = sums.values.fold<int>(0, (a, b) => a + b);
    return '${category == null ? "Your share" : _label(category)} ($period): ${MoneyUtils.formatAmount(total)}.';
  }
}
