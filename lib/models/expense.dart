// Enum = a fixed set of named options.
// Using enums prevents typos like writing "Food" in one place and "food" in another.

/// How a shared bill is divided among participants.
enum SplitMode {
  parts,      // Example: 1 part vs 2 parts (shares/ratios)
  percentage, // Example: 60% vs 40%
  amount,     // Example: exact INR amounts like ₹70 and ₹30
}

/// Fixed categories shared by the UI and the AI bill/sentence parser.
enum ExpenseCategory {
  food,
  travel,
  shopping,
  bills,
  entertainment,
  other,
}

/// One unified record powers BOTH the Personal tab and the Split tab.
///
/// Example: User A adds a ₹100 split ("op") 50/50 with User B.
/// - totalPaise = 10000 (₹100.00 stored as integer paise to avoid decimal bugs)
/// - isSplit = true
/// - paidByUid = 'userA'
/// - participantIds = ['userA', 'userB']
/// - shares = {'userA': 5000, 'userB': 5000}
///
/// Result: Both A and B see "op — ₹50.00" in Personal, while Split calculates
/// who owes whom using paidByUid vs shares.
class Expense {
  // 'final' means once an Expense object is created, its fields cannot be changed directly.
  // To edit an expense, we create an updated copy using copyWith() below.
  final String id;
  final String title;
  final int totalPaise; // Always INR in paise (₹12.50 = 1250)
  final ExpenseCategory category;
  final DateTime createdAt;

  // The '?' makes a field nullable (it is allowed to be null).
  final String? receiptUrl; // null when no bill photo is attached
  final bool isSplit;       // false = personal-only, true = split expense
  final String paidByUid;   // UID of the person who actually paid
  final SplitMode? splitMode; // null when isSplit is false

  // Stored as a List so Firestore can query: "give me all expenses containing my UID".
  final List<String> participantIds;

  // Maps each participant's UID to their exact share in paise.
  final Map<String, int> shares;

  // 'const' constructor lets Flutter optimize memory when values are compile-time constants.
  // 'required' forces you to pass that value; nullable fields without 'required' default to null.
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

  // --- HELPER GETTERS & METHODS ---

  /// Returns true if only one person is in this expense (used for the solo delete rule).
  bool get isSolo => participantIds.length <= 1;

  /// Safely returns a specific user's share in paise.
  /// '?? 0' means: if shares[uid] is null (user not found), return 0 instead of crashing.
  int sharePaiseFor(String uid) => shares[uid] ?? 0;

  /// Calculates net Split balance for a user in paise:
  /// - Positive number (+) = others owe you this amount (green)
  /// - Negative number (-) = you owe someone else this amount (red)
  /// - Zero (0) = settled / solo
  int netBalancePaiseFor(String uid) {
    final myShare = sharePaiseFor(uid);
    if (paidByUid == uid) {
      // You paid the whole bill, so others owe you everything except your own share.
      return totalPaise - myShare;
    }
    // Someone else paid, so you owe your own share.
    return -myShare;
  }

  // --- IMMUTABLE EDIT HELPER ---

  /// Creates a new Expense identical to this one, replacing only the fields you pass in.
  /// Example: oldExpense.copyWith(title: 'Dinner', totalPaise: 25000);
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
      // 'newValue ?? this.oldValue' keeps the existing value if nothing new was passed.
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

  // --- DATABASE SERIALIZATION (FIRESTORE / JSON) ---

  /// Converts this Dart object into a plain key-value Map that Firestore can save.
  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'title': title,
      'totalPaise': totalPaise,
      // '.name' turns ExpenseCategory.food into the plain string "food".
      'category': category.name,
      // Storing time as integer milliseconds works in Firestore, JSON, and local storage
      // without needing any Firebase import inside this model file.
      'createdAt': createdAt.millisecondsSinceEpoch,
      'receiptUrl': receiptUrl,
      'isSplit': isSplit,
      'paidByUid': paidByUid,
      // '?.' safely reads '.name' only if splitMode is not null; otherwise saves null.
      'splitMode': splitMode?.name,
      'participantIds': participantIds,
      'shares': shares,
    };
  }

  /// 'factory' constructor builds an Expense object back from a Firestore/JSON Map.
  factory Expense.fromMap(Map<String, dynamic> map, {String? documentId}) {
    // Convert the dynamic map from Firestore into a strict Map<String, int>.
    final rawShares = map['shares'] as Map<String, dynamic>? ?? {};
    final parsedShares = rawShares.map(
          (uid, value) => MapEntry(uid, (value as num).toInt()),
    );

    // Match the saved category string back to our enum; fall back to 'other' if unknown.
    final parsedCategory = ExpenseCategory.values.firstWhere(
          (c) => c.name == map['category'],
      orElse: () => ExpenseCategory.other,
    );

    // Only parse splitMode if the database value is not null.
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
