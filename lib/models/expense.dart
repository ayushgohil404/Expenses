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

/// Unified personal and group-split expense record stored in `expenses/{id}`.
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

  /// Original split inputs (e.g. `2:1` parts or `70/30` percentages) so edits
  /// preserve the chosen mode and proportions instead of forcing exact amount.
  final Map<String, double>? splitInputs;

  /// True when this record settles a peer balance rather than new spend.
  final bool isSettlement;

  /// Original creator UID (used to keep audit integrity on edits/rules).
  final String? createdByUid;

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
    this.splitInputs,
    this.isSettlement = false,
    this.createdByUid,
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
    Map<String, double>? splitInputs,
    bool? isSettlement,
    String? createdByUid,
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
      splitInputs: splitInputs ?? this.splitInputs,
      isSettlement: isSettlement ?? this.isSettlement,
      createdByUid: createdByUid ?? this.createdByUid,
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
      if (splitInputs != null) 'splitInputs': splitInputs,
      'isSettlement': isSettlement,
      if (createdByUid != null) 'createdByUid': createdByUid,
    };
  }

  factory Expense.fromMap(Map<String, dynamic> map, {String? documentId}) {
    final rawShares = map['shares'];
    final parsedShares = <String, int>{};
    if (rawShares is Map) {
      for (final entry in rawShares.entries) {
        final key = entry.key;
        final value = entry.value;
        if (key is String && value is num && !value.isNaN && !value.isInfinite) {
          parsedShares[key] = value.toInt();
        }
      }
    }

    Map<String, double>? parsedSplitInputs;
    final rawSplitInputs = map['splitInputs'];
    if (rawSplitInputs is Map) {
      final inputs = <String, double>{};
      for (final entry in rawSplitInputs.entries) {
        final key = entry.key;
        final value = entry.value;
        if (key is String && value is num && !value.isNaN && !value.isInfinite) {
          inputs[key] = value.toDouble();
        }
      }
      if (inputs.isNotEmpty) {
        parsedSplitInputs = inputs;
      }
    }

    final parsedCategory = ExpenseCategory.values.firstWhere(
      (c) => c.name == map['category'],
      orElse: () => ExpenseCategory.other,
    );

    SplitMode? parsedSplitMode;
    if (map['splitMode'] is String) {
      parsedSplitMode = SplitMode.values.firstWhere(
        (m) => m.name == map['splitMode'],
        orElse: () => SplitMode.parts,
      );
    }

    final rawParticipants = map['participantIds'];
    final parsedParticipants = rawParticipants is List
        ? rawParticipants
            .whereType<String>()
            .map((id) => id.trim())
            .where((id) => id.isNotEmpty)
            .toSet()
            .toList()
        : parsedShares.keys.toList();

    final rawTitle =
        map['title'] is String ? (map['title'] as String).trim() : '';

    return Expense(
      id: documentId ?? (map['id'] is String ? map['id'] as String : ''),
      title: rawTitle.isNotEmpty ? rawTitle : 'Untitled',
      totalPaise:
          map['totalPaise'] is num ? (map['totalPaise'] as num).toInt() : 0,
      category: parsedCategory,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        map['createdAt'] is num ? (map['createdAt'] as num).toInt() : 0,
      ),
      receiptUrl:
          map['receiptUrl'] is String ? map['receiptUrl'] as String : null,
      isSplit: map['isSplit'] is bool ? map['isSplit'] as bool : false,
      paidByUid: map['paidByUid'] is String ? map['paidByUid'] as String : '',
      splitMode: parsedSplitMode,
      participantIds: parsedParticipants,
      shares: parsedShares,
      splitInputs: parsedSplitInputs,
      isSettlement:
          map['isSettlement'] is bool ? map['isSettlement'] as bool : false,
      createdByUid:
          map['createdByUid'] is String ? map['createdByUid'] as String : null,
    );
  }
}
