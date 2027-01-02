import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/expense.dart';
import '../utils/money_utils.dart';
import 'expense_import.dart';

/// Handles all Firestore read, write, and delete operations for unified expenses,
/// plus owner-safe auto-friending links on shared splits.
class ExpenseService {
  ExpenseService({FirebaseFirestore? firestore})
      : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  static const int defaultQueryLimit = 300;

  CollectionReference<Map<String, dynamic>> get _expensesRef =>
      _firestore.collection('expenses');

  CollectionReference<Map<String, dynamic>> get _usersRef =>
      _firestore.collection('users');

  CollectionReference<Map<String, dynamic>> get _friendLinksRef =>
      _firestore.collection('friendLinks');

  /// Generates a fresh Firestore document ID without hitting the network.
  String generateExpenseId() => _expensesRef.doc().id;

  /// Streams bounded expenses where `uid` is listed in `participantIds`.
  Stream<List<Expense>> watchExpensesForUser(
    String uid, {
    int limit = defaultQueryLimit,
  }) {
    return _expensesRef
        .where('participantIds', arrayContains: uid)
        .limit(limit)
        .snapshots()
        .map((snapshot) {
      final expenses = snapshot.docs
          .map((doc) => Expense.fromMap(doc.data(), documentId: doc.id))
          .toList();

      expenses.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return expenses;
    });
  }

  Future<Expense?> fetchExpenseById(String expenseId) async {
    final snapshot = await _expensesRef.doc(expenseId).get();
    final data = snapshot.data();
    if (!snapshot.exists || data == null) return null;
    return Expense.fromMap(data, documentId: snapshot.id);
  }

  /// Validates invariants, saves the expense, updates the caller's own
  /// `friendUids` list, and writes privacy-safe `friendLinks` records for peers.
  Future<void> saveExpense(
    Expense expense, {
    String? callerUid,
  }) async {
    final trimmedTitle = expense.title.trim();
    if (trimmedTitle.isEmpty) {
      throw Exception('Expense title cannot be empty.');
    }
    if (expense.totalPaise <= 0 || expense.totalPaise > MoneyUtils.maxPaise) {
      throw Exception(
        'Amount must be greater than ${MoneyUtils.currencySymbol}0.',
      );
    }

    final uniqueParticipantIds = expense.participantIds
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList();

    if (uniqueParticipantIds.isEmpty) {
      throw Exception('At least one participant is required.');
    }
    if (!uniqueParticipantIds.contains(expense.paidByUid)) {
      throw Exception('Payer must be included in participants.');
    }

    final shareSum = uniqueParticipantIds.fold<int>(
      0,
      (total, uid) => total + (expense.shares[uid] ?? 0),
    );
    if (shareSum != expense.totalPaise) {
      throw Exception('Split shares must sum exactly to the total amount.');
    }

    final docRef = expense.id.trim().isEmpty
        ? _expensesRef.doc()
        : _expensesRef.doc(expense.id);

    final normalizedExpense = expense.copyWith(
      id: docRef.id,
      title: trimmedTitle,
      participantIds: uniqueParticipantIds,
      createdByUid: expense.createdByUid ?? callerUid ?? expense.paidByUid,
    );

    final payload = <String, dynamic>{
      ...normalizedExpense.toMap(),
      'updatedAt': FieldValue.serverTimestamp(),
    };

    final batch = _firestore.batch();
    batch.set(docRef, payload);

    // Owner-safe mutual friending:
    // 1. Update caller's own `friendUids` atomically (allowed by owner-only rules).
    // 2. Write a `friendLinks/{sortedPair}` document so peers automatically discover
    //    the link without granting cross-user write access on `users/{otherUid}`.
    if (normalizedExpense.isSplit && uniqueParticipantIds.length > 1) {
      final actorUid = callerUid ?? normalizedExpense.paidByUid;
      final peersForActor =
          uniqueParticipantIds.where((id) => id != actorUid).toList();
      if (peersForActor.isNotEmpty && uniqueParticipantIds.contains(actorUid)) {
        batch.set(
          _usersRef.doc(actorUid),
          {'friendUids': FieldValue.arrayUnion(peersForActor)},
          SetOptions(merge: true),
        );
      }

      for (var i = 0; i < uniqueParticipantIds.length; i++) {
        for (var j = i + 1; j < uniqueParticipantIds.length; j++) {
          final pair = [uniqueParticipantIds[i], uniqueParticipantIds[j]]..sort();
          final linkId = '${pair[0]}_${pair[1]}';
          batch.set(
            _friendLinksRef.doc(linkId),
            {
              'uids': pair,
              'lastExpenseId': docRef.id,
              'updatedAt': FieldValue.serverTimestamp(),
            },
            SetOptions(merge: true),
          );
        }
      }
    }

    await batch.commit();
  }

  Future<bool> hasImportedExpense(String uid, String id) async {
    final saved = await _expensesRef
        .where('participantIds', arrayContains: uid)
        .get(const GetOptions(source: Source.server));
    return saved.docs.any((doc) => doc.id == id);
  }

  /// Reuse stable import IDs and leave any existing records untouched.
  Future<int> importPersonalExpenses(ExpenseImport preview, String uid) async {
    final existing = <String>{};
    final saved = await _expensesRef
        .where('participantIds', arrayContains: uid)
        .get(const GetOptions(source: Source.server));
    existing.addAll(saved.docs.map((doc) => doc.id));

    final batch = _firestore.batch();
    var count = 0;
    for (final expense in preview.entries) {
      if (existing.contains(expense.id) ||
          existing.contains(preview.originalIds[expense.id])) {
        continue;
      }
      batch.set(_expensesRef.doc(expense.id), {
        ...expense.toMap(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      count++;
    }
    if (count > 0) await batch.commit();
    return count;
  }

  /// Deletes an expense document by ID.
  Future<void> deleteExpense(String expenseId) async {
    final trimmedId = expenseId.trim();
    if (trimmedId.isEmpty) return;

    await _expensesRef.doc(trimmedId).delete();
  }
}
