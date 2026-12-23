import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/data/table_text.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/event_log.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// Copy, cut, paste and clear on cell ranges ([MzTableClipboard]), with
/// the page's own writes, undo and dirty marks, and plain-Dart TSV.
class ClipboardPage extends StatefulWidget {
  const ClipboardPage({super.key});

  @override
  State<ClipboardPage> createState() => _ClipboardPageState();
}

/// Who writes pasted cells: the page's data (`IndexTableData.paste`) or the
/// page's own handler.
enum _Paste { rows, handler }

class _ClipboardPageState extends State<ClipboardPage> with EmployeeTableData {
  final _log = EventLog();
  final _text = TextEditingController(
    text:
        'Ada Lovelace\tEngineering\tSenior\n'
        'Grace Hopper\tSales\tLead',
  );
  _Paste _paste = _Paste.rows;
  bool _headers = false;

  /// Values Delete / Backspace (and cut) write, by column id.
  static const Map<Object, Object> _blank = {
    'name': '',
    'department': '',
    'city': '',
    'salary': 0,
    'rating': 1,
    'active': false,
  };

  @override
  bool get editable => true;

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => [
    columns.id(),
    columns.name(),
    columns.department(),
    columns.level(),
    columns.city(),
    columns.salary(),
    columns.rating(),
    columns.active(),
  ];

  /// No cell opens an editor (the columns still write a paste).
  static MzCellEditorBuilder? _noEditor(MzColumn column) => null;

  @override
  void dispose() {
    _log.dispose();
    _text.dispose();
    super.dispose();
  }

  List<MzColumn> get _leaves => data.shownColumns;

  /// Writes [value] into [column] of [e] with the data's undo
  /// (`IndexTableData.write`): the cell shows dirty until accepted.
  void _write(Employee e, MzColumn column, Object? value) =>
      data.write(e, column.id, value);

  /// Cells of [range] as (item, column) pairs, in display order.
  Iterable<(Employee, MzColumn)> _cells(MzCellRange range) sync* {
    final leaves = _leaves;
    int col(Object id) => leaves.indexWhere((c) => c.id == id);
    final (r0, r1) = range.rows;
    final (c0, c1) = (col(range.anchorColumn), col(range.focusColumn));
    if (c0 < 0 || c1 < 0) return;
    for (var r = r0; r <= r1; r++) {
      final item = data.itemAt(r);
      if (item == null) continue;
      for (var c = c0 < c1 ? c0 : c1; c <= (c0 < c1 ? c1 : c0); c++) {
        yield (item, leaves[c]);
      }
    }
  }

  /// MzTableClipboard.onPaste: parses, validates and writes each cell
  /// inside one data.batch (one undo step).
  void _onPaste(MzCellPaste event) {
    final columns = {for (final c in _leaves) c.id: c};
    var written = 0;
    final errors = <String>[];
    data.batch(() {
      for (final (i, cells) in event.values.indexed) {
        final item = data.itemAt(event.targetRows[i]);
        if (item == null) continue;
        for (final (j, text) in cells.indexed) {
          final column = columns[event.targetColumns.elementAtOrNull(j)];
          final reads = column == null ? null : data.readsOf(column.id);
          // A null is a cell the copy left out.
          if (text == null || column == null || reads?.write == null) continue;
          Object? value = text;
          try {
            value = column.parse?.call(text) ?? value;
          } on FormatException catch (e) {
            errors.add('${item.id}/${column.id}: ${e.message}');
            continue;
          }
          // A warning or an info lets the value in; only an error stops it.
          final result = MzValidation.of(reads?.validate?.call(item, value));
          if (result != null && result.isError) {
            errors.add('${item.id}/${column.id}: ${result.message}');
            continue;
          }
          _write(item, column, value);
          written++;
        }
      }
    });
    _log.add(
      'onPaste at ${event.row}/${event.column}: '
      '${event.values.length} rows, $written cells written'
      '${errors.isEmpty ? '' : ', skipped ${errors.join('; ')}'}',
    );
  }

  /// Writes the [_blank] values into [range] inside the current batch.
  int _blankRange(MzCellRange range) {
    var written = 0;
    for (final (item, column) in _cells(range)) {
      final blank = _blank[column.id];
      if (blank == null || data.readsOf(column.id)?.write == null) continue;
      _write(item, column, blank);
      written++;
    }
    return written;
  }

  void _onClear(MzCellClear event) {
    final counts = <(MzCellRange, int)>[];
    data.batch(() {
      for (final range in event.ranges) {
        counts.add((range, _blankRange(range)));
      }
    });
    for (final (range, count) in counts) {
      _log.add('onClear $range: $count cells blanked');
    }
  }

  void _onCut(MzCellCut event) {
    final counts = <(MzCellRange, int)>[];
    data.batch(() {
      for (final range in event.ranges) {
        counts.add((range, _blankRange(range)));
      }
    });
    for (final (range, count) in counts) {
      _log.add('onCut $range (copied first): $count cells');
    }
  }

  /// The active range (or the selected rows) as text, the way Ctrl/Cmd+C
  /// copies it.
  void _copyToField() {
    final ranges = controller.range.ranges;
    final columns = _leaves;
    final List<List<String>> grid;
    if (ranges.isNotEmpty) {
      final range = ranges.last;
      final (r0, r1) = range.rows;
      int col(Object id) => columns.indexWhere((c) => c.id == id);
      final (a, b) = (col(range.anchorColumn), col(range.focusColumn));
      final width = a < 0 || b < 0
          ? const <MzColumn>[]
          : columns.sublist(a < b ? a : b, (a < b ? b : a) + 1);
      grid = [
        if (_headers) [for (final c in width) c.label],
        for (var r = r0; r <= r1; r++)
          [for (final c in width) TableText.cell(c, r)],
      ];
    } else {
      final rows = data.rows;
      grid = [
        if (_headers) [for (final c in columns) c.label],
        for (var r = 0; r < rows.rowCount; r++)
          if (rows.rowKindAt(r).isRow &&
              data.selected.contains(rows.rowKey(r) ?? r))
            [for (final c in columns) TableText.cell(c, r)],
      ];
    }
    _text.text = TableText.tsv(grid);
    _log.add(
      'TableText.tsv: ${grid.length} rows '
      '(${ranges.isEmpty ? 'selected rows' : 'active range'})',
    );
  }

  void _parseField() {
    final grid = TableText.parseTsv(_text.text);
    _log.add(
      'TableText.parseTsv: ${grid.length} rows × '
      '${grid.isEmpty ? 0 : grid.first.length} cells: $grid',
    );
  }

  Future<void> _fieldToClipboard() async {
    await Clipboard.setData(ClipboardData(text: _text.text));
    _log.add('Clipboard.setData: field text, now Ctrl/Cmd+V in the table');
  }

  Future<void> _clipboardToField() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    _text.text = data?.text ?? '';
    _log.add('Clipboard.getData: ${_text.text.length} characters');
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _page(context),
  );

  Widget _page(BuildContext context) {
    final handler = _paste == _Paste.handler;
    return GalleryPage(
      title: 'Clipboard',
      description:
          'With cell ranges (selection: MzTableSelection.cells()), drag '
          'over cells, then Ctrl/Cmd+C copies '
          'them as TSV (Ctrl/Cmd+Shift+C adds a header row; no range copies '
          'the selected rows). Click a cell and press Ctrl/Cmd+V to paste '
          'from there (try the text below: "Field → clipboard" first, or '
          'copy from a spreadsheet). Ctrl/Cmd+X copies and calls onCut, '
          'Delete / Backspace calls onClear; both blank the cells here '
          '(MzTableClipboard). Every paste, cut and clear is one undo step '
          '(the rows of the page): Ctrl/Cmd+Z; written cells show dirty until '
          'Accept changes. A paste is reported (MzTableClipboard.onPaste) '
          "and the app writes it: choose the rows' paste or the page's own "
          'handler.',
      table: MzTable(
        delegate: data.rows,
        columns: data.columns,
        columnHiding: columnHiding,
        pinning: tablePinning,
        controller: controller,
        sorting: data.sorting,
        selection: data.rowSelection(cells: const MzTableSelection.cells()),
        navigation: const MzTableNavigation.cells(),
        // Columns get writers (pasted values go through them), but no cell
        // opens an editor: a click starts a range, and Ctrl/Cmd+V stays
        // with the table instead of going to an editor's text field.
        editing: MzTableEditing(
          editorFor: _noEditor,
          // A Space on a checkbox cell commits here.
          onEdit: data.onEdit,
          onUndo: (_) => data.undo(),
          onRedo: (_) => data.redo(),
          errors: data.errors,
        ),
        clipboard: MzTableClipboard(
          onPaste: handler ? _onPaste : data.paste(context),
          onCut: _onCut,
          onClear: _onClear,
        ),
        cellMarks: data.marks,
      ),
      below: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: TextField(
              key: const ValueKey('clipboard-field'),
              controller: _text,
              minLines: 2,
              maxLines: 3,
              style: const TextStyle(fontFamily: 'monospace'),
              decoration: const InputDecoration(
                labelText: 'Paste from / copy to (tab-separated)',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ),
          EventLogView(log: _log, height: 88),
        ],
      ),
      controls: [
        ControlSection(
          title: 'Paste',
          children: [
            ChoiceControl<_Paste>(
              label: 'Who writes pasted cells',
              help: 'MzTableClipboard.onPaste',
              value: _paste,
              options: const {
                _Paste.rows: 'the rows (onPaste: data.paste)',
                _Paste.handler: 'my handler (onPaste: ...)',
              },
              onChanged: (v) => setState(() => _paste = v),
            ),
            HintControl(
              handler
                  ? 'onPaste gets an MzCellPaste (row, column, values); the '
                        'handler parses (MzColumn.parse), validates and '
                        'writes inside data.batch, so one Ctrl/Cmd+Z undoes '
                        'it. '
                        'Invalid cells are skipped and logged.'
                  : 'data.paste parses (MzColumn.parse), validates and '
                        'writes as one undo step; invalid cells are left '
                        'unchanged, get the error frame (the rows hand their '
                        'errors back: MzTableEditing.errors) and a screen '
                        'reader hears them '
                        '(MzTableLocalizations.pasteRejected).',
            ),
            const HintControl(
              'Cut and clear write: Name, Department, City empty; Salary '
              '0; Rating 1; Active off (ID and Level keep their value).',
            ),
          ],
        ),
        ControlSection(
          title: 'Text helpers',
          children: [
            SwitchControl(
              label: 'Include headers',
              help: 'a row of titles first',
              value: _headers,
              onChanged: (v) => setState(() => _headers = v),
            ),
            ActionsControl(
              actions: {
                'Range → field': _copyToField,
                'Parse field': _parseField,
                'Field → clipboard': () => unawaited(_fieldToClipboard()),
                'Clipboard → field': () => unawaited(_clipboardToField()),
              },
            ),
            const HintControl(
              'Range → field: the cells as TableText.tsv (what Ctrl/Cmd+C '
              'puts on the clipboard). Parse field: TableText.parseTsv '
              '(what Ctrl/Cmd+V hands to onPaste, parsed by the table).',
            ),
          ],
        ),
        ControlSection(
          title: 'Undo',
          children: [
            ActionsControl(
              actions: {
                'Undo': data.canUndo ? data.undo : null,
                'Redo': data.canRedo ? data.redo : null,
                'Accept changes': data.dirtyCount > 0 ? data.accept : null,
              },
            ),
            ReadoutControl(
              listenable: Listenable.merge([data, controller.range]),
              text: () {
                final ranges = controller.range.ranges;
                return 'active range: '
                    '${ranges.isEmpty ? '-' : ranges.last}\n'
                    'dirty cells: ${data.dirtyCount}\n'
                    'canUndo: ${data.canUndo}, canRedo: ${data.canRedo}';
              },
            ),
          ],
        ),
      ],
    );
  }
}
