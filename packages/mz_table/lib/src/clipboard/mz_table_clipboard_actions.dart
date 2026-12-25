import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:meta/meta.dart';
import 'package:mz_table/src/cells/mz_cell_tooltips.dart';
import 'package:mz_table/src/clipboard/mz_table_clipboard.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/editing/mz_cell_editors.dart'
    show MzCellEditorKind;
import 'package:mz_table/src/localizations/mz_table_localizations.dart';
import 'package:mz_table/src/navigation/mz_table_keys.dart';
import 'package:mz_table/src/rows/mz_table_delegate.dart';
import 'package:mz_table/src/selection/mz_cell_range.dart';
import 'package:mz_table/src/selection/mz_selection_resolution.dart';
import 'package:mz_table/src/selection/mz_table_selection.dart';
import 'package:mz_table/src/table/mz_screen_pointer.dart';
import 'package:mz_table/src/table/mz_table_controller.dart';

/// A copied line: the columns it was read from (id and kind) and its values,
/// [_textOnly] where the text has none behind it and [_hole] where the cell
/// was not selected.
typedef _CopiedLine = (List<(Object, MzCellEditorKind?)>, List<Object?>);

typedef _CopiedGrid = ({List<List<String>> texts, List<_CopiedLine> lines});

/// The cells of a selection by what they are of, to find them again after a
/// wait: the rows of each block and the ids of its columns.
typedef _HeldCells = List<(List<MzScreenPointer>, Set<Object>)>;

const _Mark _textOnly = _Mark.text;
const _Mark _hole = _Mark.hole;

enum _Mark { text, hole }

/// The last copy of the app's tables, for a paste into any of them.
///
/// Flutter's clipboard carries plain text only, so the values a spreadsheet
/// would put beside the text wait here. They stand for the clipboard as long
/// as it holds that text; the first paste of another text drops them.
({
  String text,
  List<_CopiedLine> lines,
  WeakReference<MzTableController> table,
})?
_lastCopy;

/// The clipboard of a table's keys (`MzTableClipboard`), mixed into the keys'
/// State as `EditableTextState` mixes in its role parts: Ctrl/Cmd+C copies the
/// selected cells as tab separated text, Ctrl/Cmd+X cuts them, Ctrl/Cmd+V
/// pastes over them, Delete clears them. Which cells those are is
/// [resolveSelection]'s to say.
///
/// Each reports through the table's `MzTableClipboard` callbacks, from the
/// input handler that asked.
@internal
mixin MzTableClipboardActions on State<MzTableKeys> {
  // ---- What the keys give the clipboard role ------------------------------

  /// What [row] holds in place of its stored values, by column.
  @protected
  Map<Object, Object?>? stagedOf(int row);

  /// The cursor's (row, column index), clamped where it is read, or null.
  @protected
  (int, int)? cursorAt();

  /// Whether the selection takes cell ranges.
  @protected
  bool get cellsSelectable;

  /// Whether cell selection holds multi-cell ranges.
  @protected
  bool get rangesSelectable;

  /// Reports the ranges when they differ from [before].
  @protected
  void reportRange(
    List<MzCellRange> before, {
    SelectionChangedCause cause = SelectionChangedCause.keyboard,
  });

  // ---- The selection ------------------------------------------------------

  /// The cells a command acts on: those of the ranges when there are any, even
  /// if they show nothing; else those of the ticked rows; else the focused
  /// cell, in row focus its row.
  MzSelectionResolution resolveSelection() {
    final ranges = widget.controller.range.ranges;
    if (ranges.isNotEmpty) return resolveRanges(ranges);
    final ticked = widget.selection?.selected;
    if (ticked != null && !ticked.isEmpty) {
      return MzSelectionResolution.ticked(
        ticked,
        leaves: widget.leaves,
        delegate: widget.delegate,
        style: widget.style,
      );
    }
    return switch (cursorAt()) {
      (final row, final column) => _opened(row, widget.leaves[column].id),
      null => resolveRanges(const []),
    };
  }

  /// The cells of [ranges], in [rows] instead of the table's when given.
  @protected
  MzSelectionResolution resolveRanges(
    Iterable<MzCellRange> ranges, {
    MzTableDelegate? rows,
  }) => MzSelectionResolution(
    ranges,
    leaves: widget.leaves,
    delegate: rows ?? widget.delegate,
    plan: widget.plan,
    style: widget.style,
    geometry: widget.geometry,
    solution: widget.solvedColumns,
  );

  bool get _cellFocus => widget.navigation?.focusMode == .cell;

  // The cell of [row] in [column] by itself; its row without a column or where
  // no cell takes the focus.
  MzSelectionResolution _opened(int row, Object? column) {
    final leaves = widget.leaves;
    return resolveRanges([
      if (column != null && _cellFocus)
        MzCellRange.cell(row, column)
      else if (leaves.isNotEmpty)
        MzCellRange(row, leaves.first.id, row, leaves.last.id),
    ]);
  }

  /// What the context menu acts on, opened on [row] (cell [column]): the
  /// selection when it holds that cell, else the cell, or its row where the
  /// cell cannot be selected.
  @protected
  MzSelectionResolution menuSelection(int row, Object? column) {
    final selected = resolveSelection();
    if (selected.contains(row, column)) return selected;
    for (final id in {column, null}) {
      final opened = _opened(row, id);
      if (!opened.isEmpty) return opened;
    }
    return selected;
  }

  // ---- The clipboard ------------------------------------------------------

  // The cells of [cells] as one grid of their rows and columns; a cell of it
  // that is not selected is a hole.
  _CopiedGrid? _gridOf(MzSelectionResolution cells, {required bool headers}) {
    final leaves = widget.leaves;
    final blocks = [
      for (final (rows, columns) in cells.taken) (rows, columns.toSet()),
    ];
    if (blocks.isEmpty || _tooScattered(blocks)) return null;
    final columns = _startingColumns(
      {for (final (_, held) in blocks) ...held}.toList()..sort(),
      [for (final (rows, _) in blocks) ...rows],
    );
    final sources = [
      for (final c in columns) (leaves[c].id, leaves[c].editorKind),
    ];
    final (texts, lines) = (<List<String>>[], <_CopiedLine>[]);
    if (headers) {
      texts.add([
        for (final c in columns) leaves[c].title ?? '${leaves[c].id}',
      ]);
      lines.add((sources, List.filled(columns.length, _textOnly)));
    }
    for (final (rows, held) in blocks) {
      for (final r in rows) {
        final line = [
          for (final c in columns)
            if (held.contains(c)) _copiedCell(leaves[c], r) else ('', _hole),
        ];
        texts.add([for (final (text, _) in line) text]);
        lines.add((sources, [for (final (_, value) in line) value]));
      }
    }
    return (texts: texts, lines: lines);
  }

  // Whether the grid of [blocks] is far larger than their cells: no command
  // makes text of it, and the user hears so.
  bool _tooScattered(List<(List<int>, Set<int>)> blocks) {
    var (rows, cells) = (0, 0);
    for (final (taken, columns) in blocks) {
      rows += taken.length;
      cells += taken.length * columns.length;
    }
    final columns = {for (final (_, columns) in blocks) ...columns}.length;
    if (rows * columns <= cells * 10 + 1000) return false;
    if (cursorAt() case (final row, final column)) {
      widget.onTip?.call(
        MzCellTip(
          MzScreenPointer.at(
            widget.delegate,
            row,
            column: widget.leaves[column].id,
            by: .keys,
          ),
          message: MzTableLocalizations.of(context).severalSelections,
        ),
      );
    }
    return true;
  }

  // The places of [columns] without those a merged cell covers in each of
  // [rows]: a copy of one merged cell is its value alone, and a mixed row
  // keeps its columns, empty where covered.
  List<int> _startingColumns(List<int> columns, List<int> rows) {
    if (widget.geometry == null) return columns;
    final kept = [
      for (final c in columns)
        if (rows.any((r) => _starts(r, widget.leaves[c].id))) c,
    ];
    return kept.isEmpty ? columns : kept;
  }

  /// The column whose cell [row] shows in column [id]: its own, or that of the
  /// merged cell that covers it.
  @protected
  Object cellColumnOf(int row, Object id) =>
      widget.geometry?.cellColumnOf(row, id, solution: widget.solvedColumns) ??
      id;

  bool _starts(int row, Object id) => cellColumnOf(row, id) == id;

  // What a copy takes of a cell: its text and the value behind it (the
  // staged one while the cell waits for its save).
  (String, Object?) _copiedCell(MzColumn column, int row) {
    if (!_starts(row, column.id)) return ('', _textOnly);
    if (stagedOf(row) case final map? when map.containsKey(column.id)) {
      final staged = map[column.id];
      return (column.format?.call(staged) ?? '${staged ?? ''}', staged);
    }
    final text =
        mzCellText(column, row, itemIndexOf: widget.delegate.itemIndexOf) ?? '';
    final value = column.rawEditValue ?? column.value;
    return (text, value == null ? text : value(row));
  }

  // Writes [copied] to the clipboard as tab separated text and keeps its
  // values for a paste. False when the clipboard refused the text (no
  // permission).
  Future<bool> _setClipboard(_CopiedGrid copied) async {
    final text = mzToTsv(copied.texts);
    final table = WeakReference(widget.controller);
    try {
      await Clipboard.setData(ClipboardData(text: text));
    } on PlatformException {
      return false;
    }
    _lastCopy = (text: text, lines: copied.lines, table: table);
    return true;
  }

  // The lines copied with [text], the clipboard's now, and whether from this
  // table; null when another text was copied since. A platform may hand line
  // ends back as its own.
  (List<_CopiedLine>, bool)? _copiedLines(String text) {
    String unix(String text) => text.replaceAll('\r\n', '\n');
    final copy = _lastCopy;
    if (copy == null || unix(copy.text) != unix(text)) {
      return _lastCopy = null;
    }
    return (copy.lines, identical(copy.table.target, widget.controller));
  }

  /// Whether a copy (or a cut) has a clipboard and cells to act on.
  @protected
  bool get canCopy => widget.clipboard != null && !resolveSelection().isEmpty;

  /// Whether a paste has an app to take it and a cell to start at.
  @protected
  bool get canPaste =>
      widget.clipboard?.onPaste != null && !_pasteTarget().isEmpty;

  // The cells a paste goes to: what the other commands act on, but not ticked
  // rows in a table that selects no cells: there the focused cell, where typing
  // goes too.
  MzSelectionResolution _pasteTarget() {
    final cells = resolveSelection();
    if (!cells.ticked || cellsSelectable || !_cellFocus) return cells;
    return switch (cursorAt()) {
      (final row, final column) => _opened(row, widget.leaves[column].id),
      null => cells,
    };
  }

  /// Copies [cells] (what the keys act on when null) as tab separated text
  /// ([headers]: with the column titles), as Ctrl/Cmd+C does.
  @protected
  Future<bool> copyCells({
    bool headers = false,
    MzSelectionResolution? cells,
  }) async {
    final copied = cells ?? resolveSelection();
    if (copied.isEmpty) return false;
    final grid = _gridOf(
      copied,
      headers: headers || (widget.clipboard?.copyHeaders ?? false),
    );
    return grid != null && await _setClipboard(grid);
  }

  /// Copies what the keys act on, then reports it cut (else cleared).
  ///
  /// The cut is of the cells it copied: they are found again as the clipboard
  /// answers, by the keys of their rows and the ids of their columns, so rows
  /// that move meanwhile do not move the cut onto other records.
  @protected
  Future<void> cutCells() async {
    final cells = resolveSelection();
    if (widget.clipboard == null || cells.isEmpty) return;
    final grid = _gridOf(cells, headers: false);
    if (grid == null) return;
    final held = _hold(cells);
    // Refused, the cells keep their values.
    if (!await _setClipboard(grid) || !mounted) return;
    _report(_find(held), grid.texts);
  }

  // Reports [taken] cut with its [grid], or cleared where no cut is asked for.
  void _report(List<MzTakenCells> taken, [List<List<String>>? grid]) {
    final clipboard = widget.clipboard;
    final cells = mzCellsOf(taken, widget.leaves);
    final ranges = mzRangesOf(taken, widget.leaves);
    if (ranges.isEmpty) return;
    if ((grid, clipboard?.onCut) case (final grid?, final onCut?)) {
      onCut(MzCellCut(ranges, grid, cells: cells));
    } else {
      clipboard?.onClear?.call(MzCellClear(ranges, cells: cells));
    }
  }

  _HeldCells _hold(MzSelectionResolution cells) => [
    for (final (rows, columns) in cells.taken)
      (
        [for (final row in rows) MzScreenPointer.at(widget.delegate, row)],
        {for (final c in columns) cells.leaves[c].id},
      ),
  ];

  // Where the cells of [held] are now: the rows of each block in order and the
  // places of its columns, without those that are gone.
  List<MzTakenCells> _find(_HeldCells held) {
    final rows = widget.delegate;
    final now = Map.fromEntries(
      mzRowsOfKeys(rows, [
        for (final (pointers, _) in held)
          for (final at in pointers) (at.rowKey ?? at.row, at.row),
      ]),
    );
    return [
      for (final (pointers, columns) in held)
        (
          [
            for (final at in pointers)
              if (now[at.rowKey ?? at.row] case final row?)
                if (MzRowSelectionInput.takesRowAt(rows, widget.style, row))
                  row,
          ]..sort(),
          [
            for (final (i, column) in widget.leaves.indexed)
              if (columns.contains(column.id)) i,
          ],
        ),
    ];
  }

  /// Reports what the keys act on cleared (Delete, Backspace).
  @protected
  void clearCells() => _report(resolveSelection().taken);

  /// The cells of the ranges, in [rows] instead of the table's when given.
  Iterable<(int, List<Object>)> selectedCells(MzTableDelegate? rows) {
    final ranges = widget.controller.range.ranges;
    return mzCellsOf(resolveRanges(ranges, rows: rows).taken, widget.leaves);
  }

  /// Pastes the clipboard's text over what the keys act on: from its first
  /// cell on, tiled over one block of cells it divides; one value into every
  /// cell of several blocks. The written cells become the range, then the
  /// paste is reported.
  ///
  /// The cells are found again as the clipboard answers, as a cut finds its
  /// own; the paste ends when the first is gone, as `EditableText` pastes into
  /// its selection as it is then.
  @protected
  Future<void> pasteCells() async {
    final cells = _pasteTarget();
    var held = _hold(cells);
    if (widget.clipboard?.onPaste == null || held.isEmpty) return;
    if (cells.ticked) {
      // Ticked rows say where a paste starts, not how far it goes.
      final (rows, columns) = held.first;
      held = [
        ([rows.first], {columns.first}),
      ];
    }
    final String? text;
    try {
      text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    } on PlatformException {
      return;
    }
    if (!mounted || text == null || text.isEmpty) return;
    final delegate = widget.delegate;
    final first = held.first;
    final found = _find([
      ([first.$1.first], {first.$2.first}),
      ...held,
    ]);
    final (corner, blocks) = (found.first, found.sublist(1));
    if (corner.$1.isEmpty || corner.$2.isEmpty) return;
    final copied = _copiedLines(text);
    bool isHole(int line, int index) =>
        copied != null &&
        line < copied.$1.length &&
        index < copied.$1[line].$2.length &&
        identical(copied.$1[line].$2[index], _hole);
    final parsed = [
      for (final (i, line) in mzParseTsv(text).indexed)
        [
          for (final (j, cell) in line.indexed)
            if (isHole(i, j)) null else cell,
        ],
    ];
    if (parsed.isEmpty) return;
    final width = parsed.fold(0, (most, line) => math.max(most, line.length));
    final one = parsed.length == 1 && width == 1;
    final several = blocks.length > 1;
    var rows = [for (final (rows, _) in blocks) ...rows]..sort();
    var columns = _startingColumns(
      {for (final (_, columns) in blocks) ...columns}.toList()..sort(),
      rows,
    );
    final List<List<String?>> values;
    if (several && one) {
      if (_tooScattered([
        for (final (rows, columns) in blocks) (rows, columns.toSet()),
      ])) {
        return;
      }
      final lines = {
        for (final (rows, held) in blocks)
          for (final r in rows)
            r: [
              for (final c in columns)
                if (held.contains(c) && _starts(r, widget.leaves[c].id))
                  parsed.single.single
                else
                  null,
            ],
      };
      values = [for (final r in rows) lines[r]!];
    } else {
      values = mzFillRange(
        parsed,
        height: several ? 1 : rows.length,
        width: several ? 1 : columns.length,
      );
    }
    final across = values.fold(0, (most, line) => math.max(most, line.length));
    final fits = values.length == rows.length && across == columns.length;
    final leaves = widget.leaves;
    if (several && !one) columns = [corner.$2.single];
    if (values.length != rows.length || several && !one) {
      final from = corner.$1.single;
      rows = Iterable.generate(delegate.rowCount - from, (i) => from + i)
          .where(
            (r) => MzRowSelectionInput.takesRowAt(delegate, widget.style, r),
          )
          .take(values.length)
          .toList();
    }
    if (across != columns.length) {
      columns = [
        for (var c = columns.first; c < leaves.length; c++)
          if (MzSelectionResolution.takesColumn(leaves[c])) c,
      ].take(across).toList();
    }
    final targets = [for (final c in columns) leaves[c].id];
    final paste = MzCellPaste(
      targetRows: List.unmodifiable(rows),
      targetColumns: List.unmodifiable(targets),
      rowKey: delegate.rowKey(rows.first),
      values: values.take(rows.length).toList(),
      overflow: values.skip(rows.length).toList(),
      sourceAt: copied == null
          ? null
          : (line, index) {
              final (sources, held) = copied.$1[line % copied.$1.length];
              final at = index % width;
              if (at >= held.length || held[at] is _Mark) return null;
              final (id, kind) = sources[at];
              return MzCopiedCell(
                held[at],
                columnId: copied.$2 ? id : null,
                kind: kind,
              );
            },
    );
    final ranges = widget.controller.range;
    final before = ranges.ranges;
    // Cells pasted over as they are selected stay selected so.
    if ((ranges.isEmpty || !fits) &&
        cellsSelectable &&
        (rangesSelectable || (values.length == 1 && across == 1))) {
      ranges.put([
        MzCellRange(rows.first, targets.first, rows.last, targets.last),
      ], on: widget.view);
      if (!mounted) return;
      reportRange(before);
    }
    if (mounted) widget.clipboard?.onPaste?.call(paste);
  }
}
