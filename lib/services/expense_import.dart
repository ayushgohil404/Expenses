import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../models/expense.dart';
import '../utils/money_utils.dart';

const maxImportBytes = 1024 * 1024;
const maxImportRows = 300;

class ExpenseImport {
  const ExpenseImport(this.entries, this.skipped, this.originalIds);

  final List<Expense> entries;
  final Map<String, int> skipped;
  final Map<String, String> originalIds;

  static ExpenseImport read(
    String text, {
    required String uid,
    required AppCurrency currency,
    DateTime? now,
    int? splitwiseMember,
  }) {
    if (text.length > maxImportBytes) {
      throw const FormatException('Choose a file up to 1 MB.');
    }
    final input = text.replaceFirst('\uFEFF', '').trim();
    final isBackup = input.startsWith('{');
    final List<dynamic> records;
    var sameAccount = false;
    if (isBackup) {
      final data = jsonDecode(input);
      if (data is! Map || data['expenses'] is! List) {
        throw const FormatException(
          'Choose a Monetra JSON export or a CSV file.',
        );
      }
      records = data['expenses'] as List;
      final profile = data['profile'];
      sameAccount = profile is Map && profile['uid'] == uid;
      final declaredCurrency = data['currency'];
      if (declaredCurrency is String && declaredCurrency != currency.code) {
        throw FormatException(
          'This backup uses $declaredCurrency. Switch the display currency first.',
        );
      }
    } else {
      records = _spreadsheet(input, splitwiseMember: splitwiseMember);
    }
    if (records.length > maxImportRows) {
      throw const FormatException(
        'Import up to 300 rows at a time. Split larger exports into smaller files.',
      );
    }

    final entries = <Expense>[];
    final skipped = <String, int>{};
    final originalIds = <String, String>{};
    final occurrences = <String, int>{};
    final latest = (now ?? DateTime.now()).add(const Duration(days: 1));
    void skip(String reason) =>
        skipped.update(reason, (count) => count + 1, ifAbsent: () => 1);

    for (final record in records) {
      if (record is! Map) {
        skip('Unreadable rows');
        continue;
      }
      if (record['_skip'] case final String reason) {
        skip(reason);
        continue;
      }
      final type = record['type']?.toString().trim().toLowerCase() ?? '';
      if ((isBackup &&
              (record['isSplit'] != false ||
                  record['isSettlement'] != false)) ||
          (!isBackup &&
              !const {
                '',
                'expense',
                'expenses',
                'debit',
                'withdrawal',
                'purchase',
                'payment',
              }.contains(type))) {
        skip('Shared records, income or transfers');
        continue;
      }
      final unit = record['currency']?.toString().trim().toUpperCase();
      if (unit != null && unit.isNotEmpty && unit != currency.code) {
        skip('Different currency');
        continue;
      }
      final title = record['title']?.toString().trim() ?? '';
      final original =
          isBackup &&
              record['id'] is String &&
              RegExp(r'^[\w-]{1,128}$').hasMatch(record['id'])
          ? record['id'] as String
          : null;
      final amount = isBackup
          ? record['totalPaise']
          : _minorUnits(
              record['amount']?.toString() ?? '',
              explicitDebit: type.isNotEmpty,
            );
      final time = isBackup
          ? _backupDate(record['createdAt'], latest)
          : _isoDate(
              record['date']?.toString() ?? '',
              monthFirst: record['_moneyManager'] == 'true',
            );
      if (title.isEmpty ||
          title.length > 120 ||
          amount is! int ||
          amount <= 0 ||
          amount > MoneyUtils.maxPaise ||
          time == null ||
          time.millisecondsSinceEpoch <= 0 ||
          time.isAfter(latest)) {
        skip('Invalid title, amount or date');
        continue;
      }

      final category = _category(record['category']?.toString() ?? '');
      final identity = jsonEncode([
        uid,
        if (original != null)
          original
        else ...[
          title,
          time.toIso8601String().split('T').first,
          amount,
          category.name,
          currency.code,
        ],
      ]);
      final occurrence = occurrences.update(
        identity,
        (count) => count + 1,
        ifAbsent: () => 1,
      );
      if (original != null && occurrence > 1) {
        skip('Repeated backup record');
        continue;
      }
      final id =
          'import_${sha256.convert(utf8.encode('$identity:$occurrence'))}';
      if (sameAccount && original != null) originalIds[id] = original;
      entries.add(
        Expense(
          id: id,
          title: title,
          totalPaise: amount,
          category: category,
          createdAt: time,
          isSplit: false,
          paidByUid: uid,
          splitMode: null,
          participantIds: [uid],
          shares: {uid: amount},
          createdByUid: uid,
        ),
      );
    }
    return ExpenseImport(entries, skipped, originalIds);
  }

  static ExpenseCategory _category(String raw) {
    final value = raw.toLowerCase();
    if (RegExp(r'food|dining|grocer|restaurant|coffee').hasMatch(value)) {
      return ExpenseCategory.food;
    }
    if (RegExp(r'transport|travel|fuel|parking').hasMatch(value)) {
      return ExpenseCategory.travel;
    }
    if (RegExp(r'shopping|clothes').hasMatch(value)) {
      return ExpenseCategory.shopping;
    }
    if (RegExp(r'bill|rent|utilit').hasMatch(value)) {
      return ExpenseCategory.bills;
    }
    if (RegExp(r'entertainment|cinema|movie').hasMatch(value)) {
      return ExpenseCategory.entertainment;
    }
    return ExpenseCategory.other;
  }

  static int? _minorUnits(String value, {required bool explicitDebit}) {
    final match = RegExp(r'^(-?)(\d+)(?:\.(\d{1,2}))?$')
        .firstMatch(value.trim());
    if (match == null || (match[1] == '-' && !explicitDebit)) return null;
    final whole = int.tryParse(match[2]!);
    if (whole == null || whole > MoneyUtils.maxRupees) return null;
    return whole * 100 + int.parse((match[3] ?? '').padRight(2, '0'));
  }

  static DateTime? _isoDate(String value, {bool monthFirst = false}) {
    var text = value.trim();
    if (monthFirst) {
      final match = RegExp(r'^(\d{1,2})/(\d{1,2})/(\d{4})$').firstMatch(text);
      if (match != null) {
        text =
            '${match[3]}-${match[1]!.padLeft(2, '0')}-${match[2]!.padLeft(2, '0')}';
      }
    }
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(text)) return null;
    final date = DateTime.tryParse(text);
    return date?.toIso8601String().split('T').first == text ? date : null;
  }

  static DateTime? _backupDate(dynamic value, DateTime latest) =>
      value is int && value > 0 && value <= latest.millisecondsSinceEpoch
      ? DateTime.fromMillisecondsSinceEpoch(value)
      : null;

  static List<List<String>> _csvRows(String text) {
    final input = text.replaceFirst('\uFEFF', '').trim();
    final header = input.split('\n').first;
    final separator = header.contains('\t')
        ? '\t'
        : header.contains(';') && !header.contains(',')
        ? ';'
        : ',';
    return _rows(input, separator);
  }

  static List<String> _memberColumns(List<String> header) {
    if (header.length < 7) return const [];
    final fields = header.map((name) => name.trim().toLowerCase()).toList();
    if (fields[0] != 'date' ||
        fields[1] != 'description' ||
        fields[2] != 'category' ||
        !{'cost', 'amount'}.contains(fields[3]) ||
        fields[4] != 'currency') {
      return const [];
    }
    final members = header.skip(5).map((name) => name.trim()).toList();
    if (members.any(
      (name) =>
          name.isEmpty ||
          const {
            'type',
            'note',
            'account',
            'tag',
            'income/expense',
            'payment method',
          }.contains(name.toLowerCase()),
    )) {
      return const [];
    }
    return members;
  }

  static List<String> splitwiseColumns(String text) {
    final input = text.replaceFirst('\uFEFF', '').trim();
    if (input.startsWith('{') || input.length > maxImportBytes) return const [];
    return _memberColumns(_csvRows(text).first);
  }

  static Map<String, String> _splitwiseRow(
    List<String> row,
    int member,
    int memberCount,
  ) {
    String field(int i) => i < row.length ? row[i].trim() : '';
    if (field(1).toLowerCase() == 'total balance' ||
        const {
          'payment',
          'settlement',
          'settle up',
        }.contains(field(2).toLowerCase())) {
      return {'_skip': 'Settlements and balance totals'};
    }
    final cost = _minorUnits(field(3), explicitDebit: false);
    if (cost == null || cost <= 0) return {'_skip': 'Invalid group expense'};
    final balances = <int>[];
    for (var index = 0; index < memberCount; index++) {
      final text = field(index + 5);
      final magnitude = _minorUnits(text, explicitDebit: true);
      if (magnitude == null) {
        return {'_skip': 'Missing or invalid group balances'};
      }
      balances.add(text.startsWith('-') ? -magnitude : magnitude);
    }
    final creditors = balances.where((value) => value > 0).toList();
    final balance = balances[member];
    if (creditors.length != 1 ||
        balances.fold<int>(0, (total, value) => total + value) != 0 ||
        creditors.single > cost) {
      return {'_skip': 'Could not estimate a single payer'};
    }
    final share = balance > 0 ? cost - balance : -balance;
    if (share == 0) return {'_skip': 'No personal share'};
    return {
      'title': field(1),
      'date': field(0),
      'category': field(2),
      'amount': '${share ~/ 100}.${(share % 100).toString().padLeft(2, '0')}',
      'currency': field(4),
    };
  }

  static List<Map<String, String>> _spreadsheet(
    String text, {
    int? splitwiseMember,
  }) {
    final rows = _csvRows(text);
    final members = _memberColumns(rows.first);
    if (members.isNotEmpty) {
      if (splitwiseMember == null ||
          splitwiseMember < 0 ||
          splitwiseMember >= members.length) {
        throw const FormatException(
          'Choose your column before importing a Splitwise export.',
        );
      }
      return [
        for (final row in rows.skip(1))
          if (row.any((cell) => cell.trim().isNotEmpty))
            _splitwiseRow(row, splitwiseMember, members.length),
      ];
    }
    final labels = rows.first.map((cell) => cell.trim().toLowerCase()).toList();
    final moneyManager =
        labels.contains('account') && labels.contains('income/expense');
    final headers = rows
        .removeAt(0)
        .map(
          (cell) => switch (cell.trim().toLowerCase().replaceAll(
            RegExp(r'[_-]'),
            ' ',
          )) {
            'date' || 'transaction date' || 'expense date' => 'date',
            'amount' || 'expense amount' || 'transaction amount' => 'amount',
            'contents' ||
            'name' ||
            'title' ||
            'description' ||
            'merchant' ||
            'payee' ||
            'note' => 'title',
            'category' || 'category name' => 'category',
            'currency' || 'currency code' => 'currency',
            'type' || 'transaction type' || 'income/expense' => 'type',
            _ => '',
          },
        )
        .toList();
    if (!{'date', 'amount', 'title'}.every(headers.contains)) {
      throw const FormatException(
        'CSV needs Date, Amount and Title or Description columns.',
      );
    }
    return [
      for (final row in rows)
        if (row.any((cell) => cell.trim().isNotEmpty))
          {
            for (final key in [
              'date',
              'amount',
              'title',
              'category',
              'currency',
              'type',
            ])
              if (headers.indexOf(key) case final i
                  when i >= 0 && i < row.length)
                key: row[i],
            if (moneyManager) '_moneyManager': 'true',
            if (moneyManager) ..._moneyManagerTitle(row, labels),
          },
    ];
  }

  static Map<String, String> _moneyManagerTitle(
    List<String> row,
    List<String> labels,
  ) {
    for (final key in ['note', 'description', 'contents', 'category']) {
      final index = labels.indexOf(key);
      if (index >= 0 && index < row.length && row[index].trim().isNotEmpty) {
        return {'title': row[index]};
      }
    }
    return {};
  }

  static List<List<String>> _rows(String text, String separator) {
    final rows = <List<String>>[];
    var row = <String>[];
    var field = StringBuffer();
    var quoted = false;
    var closedQuote = false;
    void endField() {
      row.add(field.toString());
      field = StringBuffer();
      closedQuote = false;
    }

    for (var i = 0; i < text.length; i++) {
      final char = text[i];
      if (quoted) {
        if (char != '"') {
          field.write(char);
        } else if (i + 1 < text.length && text[i + 1] == '"') {
          field.write('"');
          i++;
        } else {
          quoted = false;
          closedQuote = true;
        }
      } else if (char == separator) {
        endField();
      } else if (char == '\r' || char == '\n') {
        endField();
        rows.add(row);
        if (rows.length > maxImportRows + 1) {
          throw const FormatException(
            'Split the export into files with up to 300 rows each.',
          );
        }
        row = [];
        if (char == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++;
      } else if (char == '"' && field.isEmpty && !closedQuote) {
        quoted = true;
      } else if (closedQuote || char == '"') {
        throw const FormatException('A quoted CSV field is malformed.');
      } else {
        field.write(char);
      }
    }
    if (quoted) {
      throw const FormatException('A quoted CSV field is unfinished.');
    }
    endField();
    rows.add(row);
    return rows;
  }
}
