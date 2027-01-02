import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../models/expense.dart';
import '../utils/money_utils.dart';

const maxImportBytes = 1024 * 1024;
const maxImportRows = 300;

/// Spreadsheet apps commonly export UTF-8 or UTF-16 with a byte order mark.
String decodeExpenseExport(List<int> bytes) {
  if (bytes.length >= 2) {
    final littleEndian = bytes[0] == 0xff && bytes[1] == 0xfe;
    final bigEndian = bytes[0] == 0xfe && bytes[1] == 0xff;
    if (littleEndian || bigEndian) {
      if (bytes.length.isOdd) {
        throw const FormatException('Incomplete UTF-16 export.');
      }
      return String.fromCharCodes([
        for (var i = 2; i < bytes.length; i += 2)
          littleEndian
              ? bytes[i] | (bytes[i + 1] << 8)
              : (bytes[i] << 8) | bytes[i + 1],
      ]);
    }
  }
  return utf8.decode(bytes);
}

/// The export has a header, but its column labels need user confirmation.
class ExpenseImportColumnsRequired extends FormatException {
  ExpenseImportColumnsRequired(this.headers)
    : super('Match the columns to preview your personal expenses.');
  final List<String> headers;
}

class ExpenseImportColumns {
  const ExpenseImportColumns({
    required this.date,
    required this.title,
    required this.amount,
    this.monthFirst = false,
  });
  final int date;
  final int title;
  final int amount;
  final bool monthFirst;
}

class ExpenseImportSuggestion {
  const ExpenseImportSuggestion({this.date, this.title, this.amount});
  final int? date;
  final int? title;
  final int? amount;

  factory ExpenseImportSuggestion.fromJson(
    Map<String, dynamic> json,
    int count,
  ) {
    final used = <int>{};
    int? index(String name) {
      final value = json[name];
      return value is int && value >= 0 && value < count && used.add(value)
          ? value
          : null;
    }

    return ExpenseImportSuggestion(
      date: index('date'),
      title: index('title'),
      amount: index('amount'),
    );
  }
}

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
    ExpenseImportColumns? columns,
    bool reviewAsSplit = false,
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
      records = _spreadsheet(
        input,
        splitwiseMember: splitwiseMember,
        columns: columns,
        reviewAsSplit: reviewAsSplit,
      );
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
              dayFirst: record['_dayFirst'] == 'true',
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
        if (reviewAsSplit) 'split-review',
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

  static DateTime? _isoDate(
    String value, {
    bool monthFirst = false,
    bool dayFirst = false,
  }) {
    var text = value.trim();
    if (monthFirst || dayFirst) {
      final match = RegExp(r'^(\d{1,2})/(\d{1,2})/(\d{4})$').firstMatch(text);
      if (match != null) {
        final month = match[monthFirst ? 1 : 2]!.padLeft(2, '0');
        final day = match[monthFirst ? 2 : 1]!.padLeft(2, '0');
        text = '${match[3]}-$month-$day';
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

  static String _columnType(String value) {
    final label = value.trim().toLowerCase().replaceAll(RegExp(r'[_-]'), ' ');
    return switch (label) {
      'date' ||
      'transaction date' ||
      'expense date' ||
      'date (yyyy mm dd)' ||
      'fecha' ||
      'datum' ||
      'तारीख' => 'date',
      'amount' ||
      'expense amount' ||
      'transaction amount' ||
      'importe' ||
      'betrag' ||
      'राशि' => 'amount',
      'cost' || 'costo' || 'coût' || 'kosten' => 'cost',
      'description' ||
      'title' ||
      'name' ||
      'contents' ||
      'merchant' ||
      'payee' ||
      'note' ||
      'notes' ||
      'descripción' ||
      'beschreibung' ||
      'विवरण' => 'title',
      'category' ||
      'category name' ||
      'categoría' ||
      'kategorie' ||
      'श्रेणी' => 'category',
      'currency' ||
      'currency code' ||
      'moneda' ||
      'währung' ||
      'devise' ||
      'मुद्रा' => 'currency',
      'type' || 'transaction type' || 'income/expense' => 'type',
      'account' ||
      'group' ||
      'group name' ||
      'sub category' ||
      'subcategory' ||
      'tag' ||
      'payment method' => 'metadata',
      _ => '',
    };
  }

  static List<List<String>> _csvRows(String text) {
    final input = text.replaceFirst('\uFEFF', '').trim();
    if (input.isEmpty) throw const FormatException('The export has no rows.');
    final lines = input.split(RegExp(r'\r\n|\n|\r'));
    final directive = RegExp(
      r'^sep=([,;\t])$',
      caseSensitive: false,
    ).firstMatch(lines.first);
    final start = directive == null ? 0 : 1;
    var headerIndex = start;
    var separator = directive?[1] ?? ',';
    var bestScore = -1;
    var headerWidth = 0;
    for (var i = start; i < lines.length && i < start + 12; i++) {
      for (final candidate
          in directive == null ? [',', ';', '\t'] : [directive[1]!]) {
        try {
          final cells = _rows(lines[i], candidate).single;
          final fields = cells
              .map(_columnType)
              .where((x) => x.isNotEmpty)
              .toSet();
          final complete =
              fields.containsAll({'date', 'title'}) &&
              (fields.contains('amount') || fields.contains('cost'));
          final score = complete ? 100 + fields.length : 0;
          if (score > bestScore ||
              (score == 0 &&
                  bestScore == 0 &&
                  i == start &&
                  cells.length > headerWidth)) {
            bestScore = score;
            separator = candidate;
            headerIndex = i;
            headerWidth = cells.length;
          }
        } on FormatException {
          // A non-header row can have quoted content on multiple lines.
        }
      }
    }
    return _rows(lines.skip(headerIndex).join('\n'), separator);
  }

  static List<int> _memberIndices(List<String> header) {
    final fields = header.map(_columnType).toList();
    if (!fields.toSet().containsAll({
      'date',
      'title',
      'category',
      'currency',
    })) {
      return const [];
    }
    final amountIndex = fields.contains('cost')
        ? fields.indexOf('cost')
        : fields.indexOf('amount');
    if (amountIndex < 0 || fields.contains('type')) return const [];
    final members = [
      for (var i = 0; i < header.length; i++)
        if (fields[i].isEmpty && header[i].trim().isNotEmpty) i,
    ];
    // The familiar Cost field distinguishes Splitwise from ordinary personal CSV.
    // Only infer Splitwise from Amount if it also has at least two person columns.
    if (!fields.contains('cost') && members.length < 2) return const [];
    return members;
  }

  static List<String> csvHeaders(String text) {
    if (text.trimLeft().startsWith('{') || text.length > maxImportBytes) {
      return const [];
    }
    return _csvRows(text).first;
  }

  static List<String> splitwiseColumns(String text) {
    final input = text.replaceFirst('\uFEFF', '').trim();
    if (input.startsWith('{') || input.length > maxImportBytes) return const [];
    final header = _csvRows(text).first;
    return [for (final index in _memberIndices(header)) header[index].trim()];
  }

  static Map<String, String> _splitwiseRow(
    List<String> row,
    int? member,
    List<int> memberIndices,
    List<String> headers, {
    required bool reviewAsSplit,
  }) {
    String field(int i) => i >= 0 && i < row.length ? row[i].trim() : '';
    String column(String label) => field(headers.indexOf(label));
    if (column('title').toLowerCase() == 'total balance' ||
        const {
          'payment',
          'settlement',
          'settle up',
        }.contains(column('category').toLowerCase())) {
      return {'_skip': 'Settlements and balance totals'};
    }
    final cost = _minorUnits(
      column(headers.contains('cost') ? 'cost' : 'amount'),
      explicitDebit: false,
    );
    if (cost == null || cost <= 0) return {'_skip': 'Invalid group expense'};
    if (reviewAsSplit) {
      return {
        'title': column('title'),
        'date': column('date'),
        'category': column('category'),
        'amount': '${cost ~/ 100}.${(cost % 100).toString().padLeft(2, '0')}',
        'currency': column('currency'),
      };
    }
    final balances = <int>[];
    for (final index in memberIndices) {
      final text = field(index);
      final magnitude = _minorUnits(text, explicitDebit: true);
      if (magnitude == null) {
        return {'_skip': 'Missing or invalid group balances'};
      }
      balances.add(text.startsWith('-') ? -magnitude : magnitude);
    }
    final creditors = balances.where((value) => value > 0).toList();
    final balance = balances[member!];
    if (creditors.length != 1 ||
        balances.fold<int>(0, (total, value) => total + value) != 0 ||
        creditors.single > cost) {
      return {'_skip': 'Could not estimate a single payer'};
    }
    final share = balance > 0 ? cost - balance : -balance;
    if (share == 0) return {'_skip': 'No personal share'};
    return {
      'title': column('title'),
      'date': column('date'),
      'category': column('category'),
      'amount': '${share ~/ 100}.${(share % 100).toString().padLeft(2, '0')}',
      'currency': column('currency'),
    };
  }

  static List<Map<String, String>> _spreadsheet(
    String text, {
    int? splitwiseMember,
    ExpenseImportColumns? columns,
    required bool reviewAsSplit,
  }) {
    final rows = _csvRows(text);
    final members = _memberIndices(rows.first);
    final fields = rows.first.map(_columnType).toList();
    if (members.isNotEmpty) {
      if (!reviewAsSplit &&
          (splitwiseMember == null ||
              splitwiseMember < 0 ||
              splitwiseMember >= members.length)) {
        throw const FormatException(
          'Choose your column before importing a Splitwise export.',
        );
      }
      return [
        for (final row in rows.skip(1))
          if (row.any((cell) => cell.trim().isNotEmpty))
            _splitwiseRow(
              row,
              splitwiseMember,
              members,
              fields,
              reviewAsSplit: reviewAsSplit,
            ),
      ];
    }
    final labels = rows.first.map((cell) => cell.trim().toLowerCase()).toList();
    final moneyManager =
        labels.contains('account') && labels.contains('income/expense');
    final header = rows.removeAt(0);
    final headers = fields;
    if (!reviewAsSplit &&
        headers.contains('cost') &&
        !headers.contains('amount')) {
      throw const FormatException(
        'This looks like a group export, but no participant columns were found. Export the group as a spreadsheet in Splitwise.',
      );
    }
    if (columns != null) {
      final indices = {columns.date, columns.title, columns.amount};
      if (indices.length != 3 ||
          indices.any((i) => i < 0 || i >= headers.length)) {
        throw const FormatException(
          'Choose three different columns for date, title and amount.',
        );
      }
    }
    final selected = {
      'date': columns?.date ?? headers.indexOf('date'),
      'amount':
          columns?.amount ??
          (reviewAsSplit && !headers.contains('amount')
              ? headers.indexOf('cost')
              : headers.indexOf('amount')),
      'title': columns?.title ?? headers.indexOf('title'),
      'category': headers.indexOf('category'),
      'currency': headers.indexOf('currency'),
      'type': headers.indexOf('type'),
    };
    if (['date', 'amount', 'title'].any((key) => selected[key]! < 0)) {
      if (header.length < 3 || rows.isEmpty) {
        throw const FormatException(
          'This file has no transaction table. Share the exported CSV file itself.',
        );
      }
      throw ExpenseImportColumnsRequired(header);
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
              if (selected[key]! case final i when i >= 0 && i < row.length)
                key: row[i],
            if (moneyManager || columns?.monthFirst == true)
              '_moneyManager': 'true',
            if (!moneyManager && columns?.monthFirst == false)
              '_dayFirst': 'true',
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
