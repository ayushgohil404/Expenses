import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../services/expense_import.dart';
import '../../utils/money_utils.dart';

class ExpenseImportScreen extends StatefulWidget {
  const ExpenseImportScreen({
    super.key,
    required this.uid,
    required this.onSave,
    this.sharedText,
  });

  final String uid;
  final Future<int> Function(ExpenseImport preview) onSave;
  final String? sharedText;

  @override
  State<ExpenseImportScreen> createState() => _ExpenseImportScreenState();
}

class _ExpenseImportScreenState extends State<ExpenseImportScreen> {
  late final _currency = MoneyUtils.activeCurrency.value;
  ExpenseImport? _preview;
  List<String> _members = const [];
  int? _member;
  String? _splitwiseInput;
  bool _acceptEstimate = false;
  String? _error;
  String? _result;
  var _busy = false;
  var _saving = false;

  @override
  void initState() {
    super.initState();
    final input = widget.sharedText;
    if (input != null) _read(input);
  }

  void _read(String content, {bool newFile = true}) {
    if (newFile) {
      _member = null;
      _splitwiseInput = null;
      _members = const [];
      _acceptEstimate = false;
    }
    _error = null;
    try {
      if (newFile) _members = ExpenseImport.splitwiseColumns(content);
      if (_members.isNotEmpty && _member == null) {
        _preview = null;
        _splitwiseInput = content;
        return;
      }
      _preview = ExpenseImport.read(
        content,
        uid: widget.uid,
        currency: _currency,
        splitwiseMember: _member,
      );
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
        _read(utf8.decode(bytes.takeBytes()));
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _preview = null;
          _members = const [];
          _splitwiseInput = null;
          _result = null;
          _error =
              error is FormatException &&
                  error.message == 'Choose a file up to 1 MB.'
              ? error.message
              : 'Could not open that file. Choose a readable UTF-8 export.';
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
          _preview = null;
          _members = const [];
          _splitwiseInput = null;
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

  @override
  Widget build(BuildContext context) {
    final preview = _preview;
    final hasRows = preview != null && preview.entries.isNotEmpty;
    final colorScheme = Theme.of(context).colorScheme;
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
                  if (_members.isNotEmpty) ...[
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
                  if (preview == null &&
                      _result == null &&
                      _members.isEmpty) ...[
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
                      '${preview.entries.length} personal expenses ready',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    for (final entry in preview.skipped.entries)
                      Text('${entry.key}: ${entry.value} skipped'),
                    for (final expense in preview.entries)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(expense.title),
                        subtitle: Text(
                          '${expense.createdAt.toIso8601String().split('T').first} · ${expense.category.name}',
                        ),
                        trailing: Text(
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
                    ? _members.isEmpty || _acceptEstimate
                          ? () => _save(preview)
                          : null
                    : _pick,
                child: Text(
                  _saving
                      ? 'Importing…'
                      : hasRows
                      ? 'Import ${preview.entries.length} ${preview.entries.length == 1 ? 'expense' : 'expenses'}'
                      : 'Choose export file',
                ),
              ),
              if (hasRows)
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
