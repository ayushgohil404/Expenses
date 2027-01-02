import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../services/expense_import.dart';
import '../../models/expense.dart';
import '../../utils/money_utils.dart';

class ExpenseImportScreen extends StatefulWidget {
  const ExpenseImportScreen({
    super.key,
    required this.uid,
    required this.onSave,
    this.sharedText,
    this.sharedError,
    this.onSuggestColumns,
    this.onReviewSplit,
  });

  final String uid;
  final Future<int> Function(ExpenseImport preview) onSave;
  final String? sharedText;
  final String? sharedError;
  final Future<ExpenseImportSuggestion> Function(List<String> headings)?
  onSuggestColumns;
  final Future<bool> Function(Expense expense)? onReviewSplit;

  @override
  State<ExpenseImportScreen> createState() => _ExpenseImportScreenState();
}

class _ExpenseImportScreenState extends State<ExpenseImportScreen> {
  late final _currency = MoneyUtils.activeCurrency.value;
  ExpenseImport? _preview;
  String? _source;
  ExpenseImportColumns? _mappedColumns;
  bool _reviewAsSplit = false;
  final Set<String> _reviewedRows = {};
  String? _suggestionNote;
  List<String> _members = const [];
  int? _member;
  String? _splitwiseInput;
  bool _acceptEstimate = false;
  List<String> _unmatchedHeaders = const [];
  String? _unmatchedInput;
  int? _dateColumn;
  int? _titleColumn;
  int? _amountColumn;
  bool _monthFirst = false;
  String? _error;
  String? _result;
  var _busy = false;
  var _saving = false;

  @override
  void initState() {
    super.initState();
    final input = widget.sharedText;
    if (input != null) _read(input);
    _error ??= widget.sharedError;
  }

  void _read(
    String content, {
    bool newFile = true,
    ExpenseImportColumns? columns,
  }) {
    if (newFile) {
      _source = content;
      _mappedColumns = null;
      _reviewedRows.clear();
      _suggestionNote = null;
      _member = null;
      _splitwiseInput = null;
      _members = const [];
      _acceptEstimate = false;
      _unmatchedHeaders = const [];
      _unmatchedInput = null;
      _dateColumn = _titleColumn = _amountColumn = null;
      _monthFirst = false;
    }
    _error = null;
    try {
      if (newFile) _members = ExpenseImport.splitwiseColumns(content);
      if (_members.isNotEmpty && _member == null && !_reviewAsSplit) {
        _preview = null;
        _splitwiseInput = content;
        return;
      }
      _preview = ExpenseImport.read(
        content,
        uid: widget.uid,
        currency: _currency,
        splitwiseMember: _member,
        columns: columns,
        reviewAsSplit: _reviewAsSplit,
      );
    } on ExpenseImportColumnsRequired catch (error) {
      _preview = null;
      _unmatchedHeaders = error.headers;
      _unmatchedInput = content;
    } on FormatException catch (error) {
      _error = error.source == null
          ? error.message
          : 'Could not read that export. Check the file format and try again.';
      // A failed parse should never leave the previous preview ready to save.
      _preview = null;
    }
  }

  Future<void> _pick() async {
    setState(() => _busy = true);
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['csv', 'tsv', 'json'],
      );
      if (!mounted || files.isEmpty) return;
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in files.single.readAsByteStream()) {
        if (bytes.length + chunk.length > maxImportBytes) {
          throw const FormatException('Choose a file up to 1 MB.');
        }
        bytes.add(chunk);
      }
      if (!mounted) return;
      setState(() {
        _error = null;
        _result = null;
        _read(decodeExpenseExport(bytes.takeBytes()));
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _source = null;
          _preview = null;
          _members = const [];
          _splitwiseInput = null;
          _unmatchedHeaders = const [];
          _unmatchedInput = null;
          _result = null;
          _error =
              error is FormatException &&
                  error.message == 'Choose a file up to 1 MB.'
              ? error.message
              : 'Could not open that file. Choose a readable CSV or JSON export.';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save(ExpenseImport preview) async {
    setState(() {
      _busy = true;
      _saving = true;
      _error = null;
    });
    try {
      final count = await widget.onSave(preview);
      if (mounted) {
        setState(() {
          _source = null;
          _preview = null;
          _members = const [];
          _splitwiseInput = null;
          _unmatchedHeaders = const [];
          _unmatchedInput = null;
          _result = count == 0
              ? 'These expenses are already in Monetra.'
              : 'Imported $count ${count == 1 ? 'expense' : 'expenses'}. ${preview.entries.length - count} already in Monetra.';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Could not confirm the import. Check your connection and retry. Existing imports are skipped.',
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _saving = false;
        });
      }
    }
  }

  Widget _columnPicker(
    String label,
    int? selected,
    ValueChanged<int?> onChanged,
  ) {
    return DropdownButtonFormField<int>(
      key: ValueKey((label, _unmatchedHeaders, selected)),
      initialValue: selected,
      decoration: InputDecoration(labelText: label),
      isExpanded: true,
      items: [
        for (final (index, name) in _unmatchedHeaders.indexed)
          DropdownMenuItem(
            value: index,
            child: Text(
              name.trim().isEmpty
                  ? 'Column ${index + 1}'
                  : '${index + 1}. $name',
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: _busy
          ? null
          : (value) {
              setState(() {
                onChanged(value);
                _mappedColumns = null;
                _preview = null;
                _error = null;
              });
            },
    );
  }

  void _previewMappedColumns() {
    setState(() {
      _mappedColumns = ExpenseImportColumns(
        date: _dateColumn!,
        title: _titleColumn!,
        amount: _amountColumn!,
        monthFirst: _monthFirst,
      );
      _read(_unmatchedInput!, newFile: false, columns: _mappedColumns);
    });
  }

  void _checkColumns() {
    final source = _source;
    if (source == null) return;
    try {
      final headers = ExpenseImport.csvHeaders(source);
      if (headers.length < 3) return;
      setState(() {
        _unmatchedHeaders = headers;
        _unmatchedInput = source;
        _preview = null;
      });
    } on FormatException catch (error) {
      setState(() => _error = error.message);
    }
  }

  Future<void> _suggestColumns() async {
    final headers = _unmatchedHeaders;
    final send = widget.onSuggestColumns;
    if (send == null) return;
    final labels = [
      for (final name in headers)
        if (RegExp(r'@|://|\d{5,}').hasMatch(name))
          ''
        else
          String.fromCharCodes(name.trim().runes.take(32)),
    ];
    final allowed = labels.map((name) => name.isNotEmpty).toList();
    final approved = await showDialog<List<String>>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (context, redraw) => AlertDialog(
          title: const Text('Suggest columns with AI?'),
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'The selected column labels go through Vercel to the configured AI provider. Expense rows stay on your device. Uncheck any label containing private information.',
              ),
              for (final (index, name) in labels.indexed)
                CheckboxListTile(
                  title: Text(
                    name.isEmpty
                        ? 'Column ${index + 1} hidden'
                        : '${index + 1}. $name',
                  ),
                  value: allowed[index],
                  onChanged: name.isEmpty
                      ? null
                      : (value) =>
                            redraw(() => allowed[index] = value ?? false),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: allowed.any((v) => v)
                  ? () => Navigator.pop(dialog, [
                      for (final (index, name) in labels.indexed)
                        allowed[index] ? name : '[redacted]',
                    ])
                  : null,
              child: const Text('Suggest columns'),
            ),
          ],
        ),
      ),
    );
    if (!mounted ||
        approved == null ||
        !identical(headers, _unmatchedHeaders)) {
      return;
    }
    setState(() {
      _busy = true;
      _suggestionNote = 'Checking the selected headings…';
      _error = null;
    });
    try {
      final result = await send(approved);
      if (!mounted) return;
      setState(() {
        _dateColumn = result.date;
        _titleColumn = result.title;
        _amountColumn = result.amount;
        _mappedColumns = null;
        _preview = null;
        _suggestionNote =
            result.date == null && result.title == null && result.amount == null
            ? 'AI did not recognize these headings. Choose the columns below.'
            : 'Review the suggested columns, fill any gaps, then preview the expenses.';
      });
    } catch (_) {
      if (mounted) {
        setState(
          () => _suggestionNote = 'AI suggestions are unavailable. You can match the columns below.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reviewSplit(Expense row) async {
    final review = widget.onReviewSplit;
    if (review == null || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final finished = await review(row);
      if (mounted && finished) setState(() => _reviewedRows.add(row.id));
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Could not open the split. Check your connection and retry.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final preview = _preview;
    final hasRows = preview != null && preview.entries.isNotEmpty;
    final colorScheme = Theme.of(context).colorScheme;
    final mapping = _unmatchedInput != null;
    final selected = {_dateColumn, _titleColumn, _amountColumn};
    final canMap = selected.length == 3 && !selected.contains(null);
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        appBar: AppBar(title: const Text('Import expenses')),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 580),
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  Text(
                    'Bring over expenses from another app',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Choose a CSV or a Monetra JSON backup. Preview amounts in ${_currency.code} before saving. Currency conversion is unavailable.',
                  ),
                  if (_source != null && widget.onReviewSplit != null) ...[
                    const SizedBox(height: 16),
                    SegmentedButton<bool>(
                      segments: const [
                        ButtonSegment(value: false, label: Text('Personal')),
                        ButtonSegment(value: true, label: Text('Split')),
                      ],
                      selected: {_reviewAsSplit},
                      onSelectionChanged: _busy
                          ? null
                          : (values) => setState(() {
                              _reviewAsSplit = values.single;
                              _acceptEstimate = false;
                              _read(
                                _source!,
                                newFile: false,
                                columns: _mappedColumns,
                              );
                            }),
                    ),
                    if (_reviewAsSplit)
                      const Padding(
                        padding: EdgeInsets.only(top: 10),
                        child: Text(
                          'Review each bill and confirm who paid, who shared it and how much each person owes. Only bills you save are shared.',
                        ),
                      ),
                  ],
                  if (_members.isNotEmpty && !_reviewAsSplit) ...[
                    const SizedBox(height: 16),
                    DropdownButtonFormField<int>(
                      key: ObjectKey(_members),
                      decoration: const InputDecoration(
                        labelText: 'Your column in Splitwise',
                      ),
                      isExpanded: true,
                      items: [
                        for (final (index, name) in _members.indexed)
                          DropdownMenuItem(
                            value: index,
                            child: Text(name, overflow: TextOverflow.ellipsis),
                          ),
                      ],
                      onChanged: _busy
                          ? null
                          : (value) {
                              setState(() {
                                _member = value;
                                _acceptEstimate = false;
                                _read(_splitwiseInput!, newFile: false);
                              });
                            },
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'The export contains net balances. Monetra estimates your personal share assuming one person paid the full bill. Review the amounts before saving. This creates personal expenses without adding friends or balances.',
                    ),
                    if (hasRows)
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('I checked these estimated shares'),
                        value: _acceptEstimate,
                        onChanged: _busy
                            ? null
                            : (value) => setState(
                                () => _acceptEstimate = value ?? false,
                              ),
                      ),
                  ],
                  if (!mapping &&
                      preview != null &&
                      _members.isEmpty &&
                      _source?.trimLeft().startsWith('{') == false &&
                      widget.onSuggestColumns != null)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        onPressed: _busy ? null : _checkColumns,
                        child: const Text('Check CSV columns'),
                      ),
                    ),
                  if (mapping && preview != null)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        onPressed: _busy
                            ? null
                            : () => setState(() => _preview = null),
                        child: const Text('Edit column mapping'),
                      ),
                    ),
                  if (mapping && preview == null) ...[
                    const SizedBox(height: 16),
                    Text(
                      'Match your columns',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _reviewAsSplit
                          ? 'Choose the date, description and full bill amount.'
                          : 'Choose the date, description and amount you personally spent. Review the preview before saving.',
                    ),
                    if (widget.onSuggestColumns != null &&
                        _unmatchedHeaders.length <= 50)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: OutlinedButton.icon(
                          onPressed: _busy ? null : _suggestColumns,
                          icon: const Icon(Icons.auto_awesome_outlined),
                          label: const Text('Suggest columns with AI'),
                        ),
                      ),
                    if (_suggestionNote != null)
                      Semantics(
                        liveRegion: true,
                        child: Text(_suggestionNote!),
                      ),
                    const SizedBox(height: 8),
                    _columnPicker(
                      'Date column',
                      _dateColumn,
                      (value) => _dateColumn = value,
                    ),
                    const SizedBox(height: 8),
                    _columnPicker(
                      'Description column',
                      _titleColumn,
                      (value) => _titleColumn = value,
                    ),
                    const SizedBox(height: 8),
                    _columnPicker(
                      _reviewAsSplit
                          ? 'Bill total column'
                          : 'Personal amount column',
                      _amountColumn,
                      (value) => _amountColumn = value,
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<bool>(
                      key: ObjectKey(_unmatchedHeaders),
                      initialValue: _monthFirst,
                      decoration: const InputDecoration(
                        labelText: 'Slash date format',
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: false,
                          child: Text('Day / Month / Year'),
                        ),
                        DropdownMenuItem(
                          value: true,
                          child: Text('Month / Day / Year'),
                        ),
                      ],
                      onChanged: _busy
                          ? null
                          : (value) => setState(() {
                              _monthFirst = value ?? false;
                              _mappedColumns = null;
                              _preview = null;
                            }),
                    ),
                  ],
                  if (preview == null &&
                      _result == null &&
                      _members.isEmpty &&
                      !mapping) ...[
                    const SizedBox(height: 12),
                    const Text(
                      'CSV needs Date (YYYY-MM-DD), Amount, and Title or Description. Category, Currency and Type are optional. Up to 300 rows or 1 MB.',
                    ),
                  ],
                  if (_error != null || _result != null) ...[
                    const SizedBox(height: 16),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        _error ?? _result!,
                        style: TextStyle(
                          color: _error == null
                              ? colorScheme.onSurface
                              : colorScheme.error,
                        ),
                      ),
                    ),
                  ],
                  if (preview != null) ...[
                    const SizedBox(height: 20),
                    Text(
                      _reviewAsSplit
                          ? '${preview.entries.length} bills ready to review'
                          : '${preview.entries.length} personal expenses ready',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    for (final entry in preview.skipped.entries)
                      Text('${entry.key}: ${entry.value} skipped'),
                    for (final expense in preview.entries)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(expense.title),
                        subtitle: Text(
                          '${expense.createdAt.toIso8601String().split('T').first} · ${_reviewAsSplit ? MoneyUtils.formatAmount(expense.totalPaise, currency: _currency) : expense.category.name}',
                        ),
                        onTap:
                            _reviewAsSplit &&
                                !_busy &&
                                !_reviewedRows.contains(expense.id)
                            ? () => _reviewSplit(expense)
                            : null,
                        trailing: _reviewAsSplit
                            ? TextButton(
                                onPressed:
                                    _busy || _reviewedRows.contains(expense.id)
                                    ? null
                                    : () => _reviewSplit(expense),
                                child: Text(
                                  _reviewedRows.contains(expense.id)
                                      ? 'Reviewed'
                                      : 'Review split',
                                ),
                              )
                            : Text(
                                MoneyUtils.formatAmount(
                                  expense.totalPaise,
                                  currency: _currency,
                                ),
                              ),
                      ),
                  ],
                ],
              ),
            ),
          ),
        ),
        bottomNavigationBar: SafeArea(
          minimum: const EdgeInsets.fromLTRB(20, 8, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_busy) const LinearProgressIndicator(),
              FilledButton(
                onPressed: _busy
                    ? null
                    : hasRows
                    ? _reviewAsSplit
                          ? _pick
                          : _members.isEmpty || _acceptEstimate
                          ? () => _save(preview)
                          : null
                    : mapping
                    ? (canMap ? _previewMappedColumns : null)
                    : _pick,
                child: Text(
                  _saving
                      ? 'Importing…'
                      : hasRows
                      ? _reviewAsSplit
                            ? 'Choose a different file'
                            : 'Import ${preview.entries.length} ${preview.entries.length == 1 ? 'expense' : 'expenses'}'
                      : mapping
                      ? 'Preview mapped columns'
                      : 'Choose export file',
                ),
              ),
              if ((hasRows && !_reviewAsSplit) || (mapping && !hasRows))
                TextButton(
                  onPressed: _busy ? null : _pick,
                  child: const Text('Choose a different file'),
                ),
              if (_result != null)
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Done'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
