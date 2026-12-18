enum SplitMode {
  parts,
  percentage,
  amount,
}
enum ExpenseCategory {
  food,
  travel,
  shopping,
  bills,
  entertainment,
  other,
}

class Expense {
  final String id;
  final String title;
  final int totalPaise;
  final ExpenseCategory category;
  final DateTime createdAt;
  final String? receiptUrl;
  final bool isSplit;
  final String paidByUid;
  final SplitMode? splitMode;
  final List<String> participantIds;
  final Map<String, int> shares;
  const Expense({
    required this.id,
    required this.title,
    required this.totalPaise,
    required this.category,
    required this.createdAt,
    this.receiptUrl,
    required this.isSplit,
    required this.paidByUid,
    this.splitMode,
    required this.participantIds,
    required this.shares,
  });
  bool get isSolo => participantIds.length <= 1;
  int sharePaiseFor(String uid) => shares[uid] ?? 0;
  int netBalancePaiseFor(String uid) {
    final myShare = sharePaiseFor(uid);
    if (paidByUid == uid) {
      return totalPaise - myShare;
    }
    return -myShare;
  }
  Expense copyWith({
    String? id,
    String? title,
    int? totalPaise,
    ExpenseCategory? category,
    DateTime? createdAt,
    String? receiptUrl,
    bool? isSplit,
    String? paidByUid,
    SplitMode? splitMode,
    List<String>? participantIds,
    Map<String, int>? shares,
  }) {
    return Expense(
      id: id ?? this.id,
      title: title ?? this.title,
      totalPaise: totalPaise ?? this.totalPaise,
      category: category ?? this.category,
      createdAt: createdAt ?? this.createdAt,
      receiptUrl: receiptUrl ?? this.receiptUrl,
      isSplit: isSplit ?? this.isSplit,
      paidByUid: paidByUid ?? this.paidByUid,
      splitMode: splitMode ?? this.splitMode,
      participantIds: participantIds ?? this.participantIds,
      shares: shares ?? this.shares,
    );
  }
  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'title': title,
      'totalPaise': totalPaise,
      'category': category.name,
      'createdAt': createdAt.millisecondsSinceEpoch,
      'receiptUrl': receiptUrl,
      'isSplit': isSplit,
      'paidByUid': paidByUid,
      'splitMode': splitMode?.name,
      'participantIds': participantIds,
      'shares': shares,
    };
  }
  factory Expense.fromMap(Map<String, dynamic> map, {String? documentId}) {
    final rawShares = map['shares'] as Map<String, dynamic>? ?? {};
    final parsedShares = rawShares.map(
          (uid, value) => MapEntry(uid, (value as num).toInt()),
    );
    final parsedCategory = ExpenseCategory.values.firstWhere(
          (c) => c.name == map['category'],
      orElse: () => ExpenseCategory.other,
    );
    SplitMode? parsedSplitMode;
    if (map['splitMode'] != null) {
      parsedSplitMode = SplitMode.values.firstWhere(
            (m) => m.name == map['splitMode'],
        orElse: () => SplitMode.parts,
      );
    }

    return Expense(
      id: documentId ?? (map['id'] as String? ?? ''),
      title: map['title'] as String? ?? 'Untitled',
      totalPaise: (map['totalPaise'] as num?)?.toInt() ?? 0,
      category: parsedCategory,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        (map['createdAt'] as num?)?.toInt() ?? 0,
      ),
      receiptUrl: map['receiptUrl'] as String?,
      isSplit: map['isSplit'] as bool? ?? false,
      paidByUid: map['paidByUid'] as String? ?? '',
      splitMode: parsedSplitMode,
      participantIds: List<String>.from(
        map['participantIds'] ?? parsedShares.keys,
      ),
      shares: parsedShares,
    );
  }
}
