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
/// [_Mark.text] where the text has none behind it and [_Mark.hole] where the
/// cell was not selected.
typedef _CopiedLine = (List<(Object, MzCellEditorKind?)>, List<Object?>);

typedef _CopiedGrid = ({List<List<String>> texts, List<_CopiedLine> lines});

/// The cells of a selection by what they are of, to find them again after a
/// wait: the rows of each block and the ids of its columns.
typedef _HeldCells = List<(List<MzScreenPointer>, Set<Object>)>;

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

  /// Whether the cursor rests off a selectable data cell (header, non-data row,
  /// or unselectable column in cell focus).
  bool get cursorOffCell => _off(false);

  bool _off(bool box) {
    if (widget.controller.cursor.value?.isHeader ?? false) return true;
    if (cursorAt() case (final r, final c)) {
      final col = widget.leaves[c];
      return !widget.delegate.rowKindAt(r).isRow ||
          (_cellFocus &&
              !MzSelectionResolution.takesColumn(col) &&
              (!box || col.id != widget.selection?.checkboxColumn?.id));
    }
    return false;
  }

  MzSelectionResolution get _empty => resolveRanges(const []);

  /// The cells a command acts on: none when the cursor rests on the header or a
  /// non-data row; else those of the ranges (none when the cursor rests on an
  /// unselectable column in cell focus); else those of the ticked rows (none on
  /// an unselectable column other than the checkbox column); else the focused
  /// cell, in row focus its row.
  MzSelectionResolution resolveSelection() {
    final r = widget.controller.range.ranges;
    if (r.isNotEmpty) return cursorOffCell ? _empty : resolveRanges(r);
    final t = widget.selection?.selected;
    return t != null && !t.isEmpty
        ? (_off(true) ? _empty : resolveRanges(const [], ticked: t))
        : _focusedCell;
  }

  MzSelectionResolution get _focusedCell => switch (cursorAt()) {
    (final row, final column) => _opened(row, widget.leaves[column].id),
    null => _empty,
  };

  /// The cells of [ranges], or of the [ticked] rows instead, in [rows] instead
  /// of the table's when given.
  @protected
  MzSelectionResolution resolveRanges(
    Iterable<MzCellRange> ranges, {
    MzTableDelegate? rows,
    MzSelectedRows? ticked,
  }) => MzSelectionResolution(
    ranges,
    ticked: ticked,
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
  MzSelectionResolution _opened(int row, Object? column) => resolveRanges([
    if (column != null && _cellFocus)
      MzCellRange.cell(row, column)
    else if (widget.leaves.isNotEmpty)
      MzCellRange(row, widget.leaves.first.id, row, widget.leaves.last.id),
  ]);

  /// What the context menu acts on, opened on [row] (cell [column]): the
  /// selection when it holds that cell, else the cell, or its row where the
  /// cell cannot be selected.
  @protected
  MzSelectionResolution menuSelection(int row, Object? column) {
    final selected = resolveSelection();
    if (selected.contains(row, column)) return selected;
    for (final id in {column, null}) {
      if (_opened(row, id) case final o when !o.isEmpty) return o;
    }
    return selected;
  }

  // ---- The clipboard ------------------------------------------------------

  // The cells of [cells] as one grid of their rows and columns; a cell of it
  // that is not selected is a hole.
  _CopiedGrid? _gridOf(MzSelectionResolution cells, {required bool headers}) {
    final leaves = widget.leaves;
    final taken = cells.taken;
    if (taken.isEmpty || _tooScattered(cells)) return null;
    final columns = _columnsOf(taken);
    final sources = [
      for (final c in columns) (leaves[c].id, leaves[c].editorKind),
    ];
    final (texts, lines) = (<List<String>>[], <_CopiedLine>[]);
    if (headers) {
      texts.add([
        for (final c in columns) leaves[c].title ?? '${leaves[c].id}',
      ]);
      lines.add((sources, List.filled(columns.length, _Mark.text)));
    }
    for (final (rows, places) in taken) {
      final held = places.toSet();
      for (final r in rows) {
        final line = [
          for (final c in columns)
            if (held.contains(c))
              _copiedCell(leaves[c], r)
            else
              ('', held.contains(_startOf(r, c)) ? _Mark.text : _Mark.hole),
        ];
        texts.add([for (final (text, _) in line) text]);
        lines.add((sources, [for (final (_, value) in line) value]));
      }
    }
    return (texts: texts, lines: lines);
  }

  // The places of the columns of [taken], in order.
  List<int> _columnsOf(List<MzTakenCells> taken) =>
      {for (final (_, columns) in taken) ...columns}.toList()..sort();

  // Whether the grid of several regions is far larger than they are: no command
  // makes text of it, and the user hears so.
  bool _tooScattered(MzSelectionResolution cells) {
    var (rows, held) = (0, 0);
    for (final block in cells.blocks) {
      final count = cells.rowsOf(block).length;
      rows += count;
      held += count * block.columns.length;
    }
    final columns = {for (final block in cells.blocks) ...block.columns}.length;
    if (rows * columns <= held * 10 + 1000) return false;
    if (cursorAt() case (final row, final col)) {
      final at = MzScreenPointer.at(
        widget.delegate,
        row,
        column: widget.leaves[col].id,
        by: .keys,
      );
      final msg = MzTableLocalizations.of(context).severalSelections;
      widget.onTip?.call(MzCellTip(at, message: msg));
    }
    return true;
  }

  int _startOf(int row, int at) =>
      widget.geometry?.startOf(row, at, solution: widget.solvedColumns) ?? at;

  /// The column whose cell [row] shows in column [id]: its own, or that of the
  /// merged cell that covers it.
  @protected
  Object cellColumnOf(int row, Object id) =>
      widget.geometry?.cellColumnOf(row, id, solution: widget.solvedColumns) ??
      id;

  // What a copy takes of a cell: its text and the value behind it (the
  // staged one while the cell waits for its save).
  (String, Object?) _copiedCell(MzColumn column, int row) {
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
    return copy == null || unix(copy.text) != unix(text)
        ? _lastCopy = null
        : (copy.lines, identical(copy.table.target, widget.controller));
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
    final takesCells = cells.ticked == null || cellsSelectable || !_cellFocus;
    return takesCells || cursorAt() == null ? cells : _focusedCell;
  }

  /// Copies [cells] (what the keys act on when null) as tab separated text
  /// ([headers]: with the column titles), as Ctrl/Cmd+C does.
  @protected
  Future<bool> copyCells({
    bool headers = false,
    MzSelectionResolution? cells,
  }) async {
    final copied = cells ?? resolveSelection();
    final all = headers || (widget.clipboard?.copyHeaders ?? false);
    final grid = copied.isEmpty ? null : _gridOf(copied, headers: all);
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
    final grid = widget.clipboard == null || cells.isEmpty
        ? null
        : _gridOf(cells, headers: false);
    if (grid == null) return;
    final held = _hold(cells);
    // Refused, the cells keep their values.
    if (await _setClipboard(grid) && mounted) _report(_find(held), grid.texts);
  }

  // Reports [taken] cut with its [grid], or cleared where no cut is asked for.
  void _report(List<MzTakenCells> taken, [List<List<String>>? grid]) {
    final cells = mzCellsOf(taken, widget.leaves);
    final ranges = mzRangesOf(taken, widget.leaves);
    if (ranges.isEmpty) return;
    if ((grid, widget.clipboard?.onCut) case (final g?, final onCut?)) {
      onCut(MzCellCut(ranges, g, cells: cells));
    } else {
      widget.clipboard?.onClear?.call(MzCellClear(ranges, cells: cells));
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
    final held = _hold(cells);
    if (widget.clipboard?.onPaste == null || held.isEmpty) return;
    final first = ([held.first.$1.first], {held.first.$2.first});
    final String? text;
    try {
      text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    } on PlatformException {
      return;
    }
    if (!mounted || text == null || text.isEmpty) return;
    final delegate = widget.delegate;
    // Ticked rows say where a paste starts, not how far it goes.
    final found = _find([first, if (cells.ticked == null) ...held else first]);
    final (corner, blocks) = (found.first, found.sublist(1));
    if (corner.$1.isEmpty || corner.$2.isEmpty) return;
    final copied = _copiedLines(text);
    bool isHole(int line, int index) =>
        copied != null &&
        line < copied.$1.length &&
        index < copied.$1[line].$2.length &&
        identical(copied.$1[line].$2[index], _Mark.hole);
    final parsed = [
      for (final (i, line) in mzParseTsv(text).indexed)
        [
          for (final (j, cell) in line.indexed)
            if (isHole(i, j)) null else cell,
        ],
    ];
    if (parsed.isEmpty) return;
    final width = parsed.fold(0, (most, line) => math.max(most, line.length));
    // One value goes into every selected cell and a block over one region, any
    // other from the first selected cell on.
    final one = parsed.length == 1 && width == 1;
    final region = one || cells.blocks.length == 1;
    if (one && _tooScattered(cells)) return;
    var rows = [for (final (rows, _) in blocks) ...rows]..sort();
    var columns = _columnsOf(blocks);
    var values = region
        ? mzFillRange(parsed, height: rows.length, width: columns.length)
        : parsed;
    final across = values.fold(0, (most, line) => math.max(most, line.length));
    final sameRows = region && values.length == rows.length;
    final fits = sameRows && across == columns.length;
    final leaves = widget.leaves;
    if (!sameRows) {
      final from = corner.$1.single;
      rows = Iterable.generate(delegate.rowCount - from, (i) => from + i)
          .where(
            (r) => MzRowSelectionInput.takesRowAt(delegate, widget.style, r),
          )
          .take(values.length)
          .toList();
    }
    if (!region || across != columns.length) {
      columns = [
        for (var c = corner.$2.single; c < leaves.length; c++)
          if (MzSelectionResolution.takesColumn(leaves[c])) c,
      ].take(across).toList();
    }
    if (blocks.length > 1 || (widget.geometry?.spansColumns ?? false)) {
      final held = {
        if (one)
          for (final (rows, places) in blocks)
            for (final row in rows) row: places,
      };
      values = [
        for (final (i, line) in values.indexed)
          if (rows.elementAtOrNull(i) case final row?)
            [
              for (final (j, c) in columns.take(line.length).indexed)
                if (held[row]?.contains(c) ?? _startOf(row, c) == c)
                  line[j]
                else
                  null,
              ...line.skip(columns.length),
            ]
          else
            line,
      ];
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
      if (cursorAt() case (final r, final c)
          when !rows.contains(r) || !columns.contains(c)) {
        widget.controller.cursor.put(
          .new(row: rows.first, rowKey: paste.rowKey, column: targets.first),
          widget.view,
        );
      }
      if (!mounted) return;
      reportRange(before);
    }
    if (mounted) widget.clipboard?.onPaste?.call(paste);
  }
}
