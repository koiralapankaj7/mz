import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:meta/meta.dart';
import 'package:mz_table/src/clipboard/mz_table_clipboard.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/editing/mz_cell_editors.dart'
    show MzCellEditorKind;
import 'package:mz_table/src/editing/mz_table_edit_scope.dart';
import 'package:mz_table/src/navigation/mz_cell_cursor.dart';
import 'package:mz_table/src/navigation/mz_table_keys.dart';
import 'package:mz_table/src/selection/mz_cell_range.dart';
import 'package:mz_table/src/table/mz_screen_pointer.dart';
import 'package:mz_table/src/table/mz_table_controller.dart';

/// A copied line: the columns it was read from (id and kind) and its values,
/// [_textOnly] where the text has none behind it.
typedef _CopiedLine = (List<(Object, MzCellEditorKind?)>, List<Object?>);

typedef _CopiedGrid = ({List<List<String>> texts, List<_CopiedLine> lines});

const _textOnly = Object();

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
/// acted range as tab separated text, Ctrl/Cmd+X cuts it, Ctrl/Cmd+V pastes a
/// block from its top-left cell, Delete clears it.
///
/// Each reports through the table's `MzTableClipboard` callbacks, from the
/// input handler that asked.
@internal
mixin MzTableClipboardActions on State<MzTableKeys> {
  // ---- What the keys give the clipboard role ------------------------------

  /// Returns whether row [index] takes the focus (an enabled data row).
  @protected
  bool rowEnabled(int index);

  /// The cursor's (row, column index), clamped where it is read, or null.
  @protected
  (int, int)? cursorAt();

  /// Whether the selection takes cell ranges.
  @protected
  bool get cellsSelectable;

  /// Whether cell selection holds multi-cell ranges.
  @protected
  bool get rangesSelectable;

  /// Returns whether [column] is a feature column (row numbers, the checkbox,
  /// the row drag handle): it holds no data.
  @protected
  bool isFeatureColumn(MzColumn column);

  /// Reports the ranges when they differ from [before].
  @protected
  void reportRange(
    List<MzCellRange> before, {
    bool columns = false,
    SelectionChangedCause cause = SelectionChangedCause.keyboard,
  });

  // ---- The clipboard ------------------------------------------------------

  /// The range a copy, cut or clear acts on: the active range that shows,
  /// else selected columns or cells, else the focused cell; in row focus
  /// the focused row.
  @protected
  MzCellRange? actedRange() {
    if (_activeCellRanges().lastOrNull case final last?) return last;
    final at = cursorAt();
    if (at == null || !widget.delegate.rowKindAt(at.$1).isRow) return null;
    final leaves = widget.leaves;
    if (widget.navigation?.focusMode == MzCellFocusMode.row) {
      final first = leaves.indexWhere((c) => !isFeatureColumn(c));
      final last = leaves.lastIndexWhere((c) => !isFeatureColumn(c));
      if (first < 0) return null;
      return MzCellRange(at.$1, leaves[first].id, at.$1, leaves[last].id);
    }
    return MzCellRange.cell(at.$1, leaves[at.$2].id);
  }

  // Shown ranges from the cell range controller: the active rectangular
  // range, else selected whole columns (one range per contiguous run),
  // else individually selected cells (sorted in reading order).
  List<MzCellRange> _activeCellRanges() {
    final range = widget.controller.range;
    final leaves = widget.leaves;
    final shown = mzShownRanges(
      range.ranges,
      widget.delegate.rowCount,
      widget.geometry,
      widget.solvedColumns,
    ).where((r) => r.rectIn(leaves, widget.plan.allLeaves) != null).toList();
    if (shown.isNotEmpty) return shown;
    final count = widget.delegate.rowCount;
    if (count == 0 || leaves.isEmpty) return const [];
    if (range.columns.isNotEmpty) {
      final cols = [
        for (var i = 0; i < leaves.length; i++)
          if (range.columns.contains(leaves[i].id) &&
              !isFeatureColumn(leaves[i]))
            i,
      ];
      if (cols.isNotEmpty) {
        return [
          for (final (a, b) in _runs(cols))
            MzCellRange(0, leaves[a].id, count - 1, leaves[b].id),
        ];
      }
    }
    if (range.cells.isNotEmpty) {
      final colIndex = {
        for (var i = 0; i < leaves.length; i++) leaves[i].id: i,
      };
      final picked =
          <(int, int)>[
            for (final (r, id) in range.cells)
              if (r >= 0 && r < count && widget.delegate.rowKindAt(r).isRow)
                if (colIndex[id] case final c? when !isFeatureColumn(leaves[c]))
                  (r, c),
          ]..sort(
            (a, b) =>
                a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2),
          );
      if (picked.isNotEmpty) {
        final byRow = <int, List<int>>{};
        for (final (r, c) in picked) {
          (byRow[r] ??= []).add(c);
        }
        final rows = byRow.keys.toList();
        final firstCols = byRow[rows.first]!;
        if (firstCols.length > 1 &&
            rows.every((r) => listEquals(byRow[r], firstCols))) {
          final rowRuns = _runs(rows);
          final colRuns = _runs(firstCols);
          if (rowRuns.length == 1) {
            final (r0, r1) = rowRuns.single;
            return [
              for (final (c0, c1) in colRuns)
                MzCellRange(r0, leaves[c0].id, r1, leaves[c1].id),
            ];
          }
          if (colRuns.length == 1) {
            final (c0, c1) = colRuns.single;
            return [
              for (final (r0, r1) in rowRuns)
                MzCellRange(r0, leaves[c0].id, r1, leaves[c1].id),
            ];
          }
        }
        return [
          for (final r in rows)
            for (final (c0, c1) in _runs(byRow[r]!))
              MzCellRange(r, leaves[c0].id, r, leaves[c1].id),
        ];
      }
    }
    return const [];
  }

  // The cells of [ranges] (one rect of shown columns each, the rows of
  // one after another's — or side-by-side when every range spans the same
  // rows, as disjoint selected columns do), without the feature columns.
  _CopiedGrid? _gridOf(List<MzCellRange> ranges, {required bool headers}) {
    final leaves = widget.leaves;
    final rows = widget.delegate;
    List<MzColumn> colsOf(MzCellRange range) {
      final rect = range.rectIn(leaves, widget.plan.allLeaves);
      if (rect == null) return const [];
      return [
        for (final c in leaves.sublist(rect.$3, rect.$4 + 1))
          if (!isFeatureColumn(c)) c,
      ];
    }

    final aligned = ranges.every((r) => r.rows == ranges.first.rows);
    final blocks = [
      if (aligned)
        (ranges.first.rows, [for (final r in ranges) ...colsOf(r)])
      else
        for (final r in ranges) (r.rows, colsOf(r)),
    ];
    final (texts, lines) = (<List<String>>[], <_CopiedLine>[]);
    for (final ((top, bottom), columns) in blocks) {
      final dataRows = [
        for (var r = top; r <= bottom && r < rows.rowCount; r++)
          if (rows.rowKindAt(r).isRow && rowEnabled(r)) r,
      ];
      if (columns.isEmpty || dataRows.isEmpty) continue;
      final kept = _visibleCopyColumns(columns, dataRows);
      final sources = [for (final c in kept) (c.id, c.editorKind)];
      if (headers && texts.isEmpty) {
        texts.add([for (final c in kept) c.title ?? '${c.id}']);
        lines.add((sources, List.filled(kept.length, _textOnly)));
      }
      for (final r in dataRows) {
        final cells = [for (final c in kept) _copiedCell(c, r)];
        texts.add([for (final (text, _) in cells) text]);
        lines.add((sources, [for (final (_, value) in cells) value]));
      }
    }
    return texts.isEmpty ? null : (texts: texts, lines: lines);
  }

  // Drops columns covered by a `columnSpan > 1` on every copied row (so
  // copying a single merged cell yields only its value, while mixed rows
  // keep column alignment with empty cells for covered positions).
  List<MzColumn> _visibleCopyColumns(
    List<MzColumn> columns,
    List<int> dataRows,
  ) {
    final geometry = widget.geometry;
    if (geometry == null || dataRows.isEmpty) return columns;
    final solution = widget.solvedColumns;
    final kept = [
      for (final c in columns)
        if (dataRows.any(
          (r) => geometry.cellColumnOf(r, c.id, solution: solution) == c.id,
        ))
          c,
    ];
    return kept.isEmpty ? columns : kept;
  }

  // What a copy takes of a cell: its text and the value behind it (the
  // staged one while the cell waits for its save).
  (String, Object?) _copiedCell(MzColumn column, int row) {
    final geometry = widget.geometry;
    if (geometry != null &&
        geometry.cellColumnOf(row, column.id, solution: widget.solvedColumns) !=
            column.id) {
      return ('', _textOnly);
    }
    final pending = MzTableEditScope.stagedOf(
      widget.editing,
      widget.controller.existingDraft,
      MzTableEditScope.identityOf(row, widget.delegate.rowKey(row)),
    );
    if (pending != null && pending.containsKey(column.id)) {
      final staged = pending[column.id];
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

  // The cells copied with [text], the clipboard's now, for a paste into this
  // table that tiles them by [width] columns; null when another text was
  // copied since. A platform may hand line ends back as its own.
  MzCopiedCell? Function(int line, int index)? _copiedCells(
    String text,
    int width,
  ) {
    String unix(String text) => text.replaceAll('\r\n', '\n');
    final copy = _lastCopy;
    if (copy == null || unix(copy.text) != unix(text)) {
      return _lastCopy = null;
    }
    final here = identical(copy.table.target, widget.controller);
    return (line, index) {
      final (columns, values) = copy.lines[line % copy.lines.length];
      final at = index % width;
      if (at >= values.length || identical(values[at], _textOnly)) return null;
      final (id, kind) = columns[at];
      return MzCopiedCell(values[at], columnId: here ? id : null, kind: kind);
    };
  }

  /// What a copy, cut or clear takes: the active cell/column ranges, else
  /// the selected rows (`MzTableSelection.rows`, one range of the shown
  /// columns per run of them), else the focused cell or row ([actedRange]).
  @protected
  List<MzCellRange> actedRanges() {
    if (widget.controller.range.preferRows) {
      final rows = _selectedRowRanges();
      if (rows.isNotEmpty) return rows;
    }
    final active = _activeCellRanges();
    if (active.isNotEmpty) return active;
    final rows = _selectedRowRanges();
    if (rows.isNotEmpty) return rows;
    return switch (actedRange()) {
      final range? => [range],
      null => const [],
    };
  }

  // The selected rows as ranges of the shown columns, a range per run,
  // in row order ([_rangesOfKeys]). A disabled row is never selected, so
  // a run stops at one. All rows selected read no row but the disabled
  // ones' styles: the rows between those left out (O(left out), plus one
  // walk of the row styles when the app gives them; one range
  // `0..rowCount - 1` for none), as a cell range's select all is: a copy
  // reads the data rows' text ([_gridOf]), and the app skips the group
  // rows a clear or cut does not clear ([_rangesOf]).
  List<MzCellRange> _selectedRowRanges() {
    final selected = widget.selection?.selected;
    final leaves = widget.leaves;
    if (selected == null || selected.isEmpty || leaves.isEmpty) return const [];
    final (first, last) = (leaves.first.id, leaves.last.id);
    if (!selected.all) return _rangesOfKeys(selected.keys, first, last);
    // The gaps between the rows left out: the keys left out, and the
    // disabled rows, read only when the app styles rows (`MzRowStyle`).
    final out = {
      for (final r in _rangesOfKeys(selected.keys, first, last, all: true))
        for (var i = r.rows.$1; i <= r.rows.$2; i++) i,
      if (widget.style?.row != null)
        for (var i = 0; i < widget.delegate.rowCount; i++)
          ?(rowEnabled(i) ? null : i),
    }.toList()..sort();
    final ends = [-1, ...out, widget.delegate.rowCount];
    return [
      for (var i = 1; i < ends.length; i++)
        if (ends[i] > ends[i - 1] + 1)
          MzCellRange(ends[i - 1] + 1, first, ends[i] - 1, last),
    ];
  }

  // The data rows of [keys] (an unkeyed row's key is its index; the
  // enabled ones unless [all]) as they are now, as ranges from column
  // [first] to [last], one per run, in row order: each key found by the
  // delegate's key index (O(keys)); keys it cannot place in one walk of
  // the rows.
  List<MzCellRange> _rangesOfKeys(
    Iterable<Object> keys,
    Object first,
    Object last, {
    bool all = false,
  }) {
    final rows = widget.delegate;
    final count = rows.rowCount;
    bool takes(int i, Object key) =>
        rows.rowKindAt(i).isRow && (rows.rowKey(i) ?? i) == key;
    final found = <int>[];
    final unplaced = <Object>{};
    var indexed = false;
    for (final key in keys) {
      final resolved = rows.indexOfRowKey(key);
      if (resolved != null) indexed = true;
      final at = resolved ?? (key is int ? key : null);
      if (at != null && at >= 0 && at < count && takes(at, key)) {
        if (all || rowEnabled(at)) found.add(at);
      } else {
        unplaced.add(key);
      }
    }
    if (!indexed && unplaced.isNotEmpty) {
      for (var i = 0; i < count && i < 8; i++) {
        if (rows.rowKey(i) case final k?) {
          indexed = rows.indexOfRowKey(k) == i;
          break;
        }
      }
      if (!indexed) {
        for (var i = 0; i < count && unplaced.isNotEmpty; i++) {
          if (rows.rowKindAt(i).isRow &&
              unplaced.remove(rows.rowKey(i) ?? i) &&
              (all || rowEnabled(i))) {
            found.add(i);
          }
        }
      }
    }
    return [for (final (a, b) in _runs(found)) MzCellRange(a, first, b, last)];
  }

  // The runs of [rows] (first, last), in order (sorted here).
  List<(int, int)> _runs(List<int> rows) {
    final (runs, sorted) = (<(int, int)>[], rows..sort());
    for (var i = 0, start = 0; i < sorted.length; i++) {
      if (i + 1 < sorted.length && sorted[i + 1] == sorted[i] + 1) continue;
      runs.add((sorted[start], sorted[i]));
      start = i + 1;
    }
    return runs;
  }

  // What a cut or clear reports of [range]: the range itself, widened
  // to its rect of shown columns and clamped to the rows (R21), read in
  // O(1), without the feature columns (they hold no data: a clear on one
  // clears nothing). The app skips the rows it does not
  // clear (disabled, group or special rows), as it applies the change:
  // select all and Delete read no row.
  List<MzCellRange> _rangesOf(MzCellRange range) {
    final leaves = widget.leaves;
    final rect = range.rectIn(leaves, widget.plan.allLeaves);
    if (rect == null) return const [];
    final (top, bottom, c0, c1) = rect;
    final data = [
      for (var c = c0; c <= c1; c++)
        if (!isFeatureColumn(leaves[c])) c,
    ];
    return [
      for (final (a, b) in _runs(data))
        MzCellRange(top, leaves[a].id, bottom, leaves[b].id),
    ];
  }

  /// What the context menu's copy takes, opened on [row] (cell [column]):
  /// the active range; the selected rows, when [row] is one of them; else
  /// the cell it opened on, in cell focus, or its row.
  @protected
  List<MzCellRange> menuRanges(int row, Object? column) {
    final active = _activeCellRanges();
    if (active.isNotEmpty) return active;
    final rows = widget.delegate;
    if (row < 0 || row >= rows.rowCount) return const [];
    final selected = widget.selection?.selected;
    if (selected != null && selected.contains(rows.rowKey(row) ?? row)) {
      return _selectedRowRanges();
    }
    final leaves = widget.leaves;
    if (leaves.isEmpty || !rows.rowKindAt(row).isRow) return const [];
    if (column != null &&
        widget.navigation?.focusMode == MzCellFocusMode.cell) {
      return [MzCellRange.cell(row, column)];
    }
    return [MzCellRange(row, leaves.first.id, row, leaves.last.id)];
  }

  /// Whether a copy (or a cut) has a clipboard and cells to act on, read
  /// in O(1) (an action's `isEnabled`): selected rows, else [actedRange].
  @protected
  bool get canCopy =>
      widget.clipboard != null &&
      (!(widget.selection?.selected?.isEmpty ?? true) || actedRange() != null);

  /// Copies [ranges] (what the keys act on when null) as tab separated
  /// text ([headers]: with the column titles), as Ctrl/Cmd+C does.
  @protected
  Future<bool> copyCells({
    bool headers = false,
    List<MzCellRange>? ranges,
  }) async {
    final acted = ranges ?? actedRanges();
    if (acted.isEmpty) return false;
    final grid = _gridOf(
      acted,
      headers: headers || (widget.clipboard?.copyHeaders ?? false),
    );
    return grid != null && await _setClipboard(grid);
  }

  /// Copies what the keys act on, then reports it cut (else cleared).
  ///
  /// The cut names the records it copied: their rows' pointers are taken with
  /// the text, and the rows are found again as the clipboard answers (the
  /// table's one search, `MzTableKeys.rowOf`; A7), as the paste finds its cell
  /// (A9-2), so rows that move meanwhile do not move the cut onto other
  /// records.
  @protected
  Future<void> cutCells() async {
    final clipboard = widget.clipboard;
    final acted = actedRanges();
    if (clipboard == null || acted.isEmpty) return;
    final grid = _gridOf(acted, headers: false);
    if (grid == null) return;
    final rows = widget.delegate;
    final snapLeaves = widget.leaves;
    final copied = [
      for (final range in acted)
        for (final cut in _rangesOf(range))
          if (cut.rectIn(snapLeaves, widget.plan.allLeaves) case final rect?)
            (
              {
                for (var c = rect.$3; c <= rect.$4; c++)
                  if (!isFeatureColumn(snapLeaves[c])) snapLeaves[c].id,
              },
              [
                for (var r = cut.rows.$1; r <= cut.rows.$2; r++)
                  if (rows.rowKindAt(r).isRow) MzScreenPointer.at(rows, r),
              ],
            ),
    ];
    // Refused, the cells keep their values.
    if (!await _setClipboard(grid) || !mounted) return;
    final current = widget.clipboard;
    if (current == null) return;
    final live = widget.leaves;
    final ranges = [
      for (final (cols, at) in copied)
        for (final (c0, c1) in _runs([
          for (var i = 0; i < live.length; i++)
            if (cols.contains(live[i].id) && !isFeatureColumn(live[i])) i,
        ]))
          for (final (a, b) in _runs([for (final p in at) ?widget.rowOf(p)]))
            MzCellRange(a, live[c0].id, b, live[c1].id),
    ];
    if (ranges.isEmpty) return;
    if (current.onCut case final onCut?) {
      onCut(MzCellCut(ranges, grid.texts));
    } else {
      current.onClear?.call(MzCellClear(ranges));
    }
  }

  /// Reports what the keys act on cleared (Delete, Backspace).
  @protected
  void clearCells() {
    final ranges = [for (final range in actedRanges()) ..._rangesOf(range)];
    if (ranges.isEmpty) return;
    widget.clipboard?.onClear?.call(MzCellClear(ranges));
  }

  /// Pastes the clipboard's block from the acted range's top-left cell: the
  /// range grows to it, then the paste is reported.
  ///
  /// The cell is found again by its row's key as the clipboard answers, as
  /// every pointer is (A9-2): rows that moved meanwhile move it, a gone row
  /// ends the paste, as `EditableText` pastes into its selection as it is then.
  @protected
  Future<void> pasteCells() async {
    final asked = actedRange()?.rectIn(widget.leaves, widget.plan.allLeaves);
    if (widget.clipboard?.onPaste == null || asked == null) return;
    final (row, bottom, column, last) = asked;
    final id = widget.leaves[column].id;
    final at = MzScreenPointer.at(widget.delegate, row, column: id);
    final String? text;
    try {
      text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    } on PlatformException {
      return;
    }
    final onPaste = widget.clipboard?.onPaste;
    if (!mounted || onPaste == null || text == null || text.isEmpty) return;
    final leaves = widget.leaves;
    var top = widget.rowOf(at);
    var c0 = leaves.indexWhere((c) => c.id == id);
    // A gone cell, or a feature column's, takes no paste.
    if (top == null ||
        top >= widget.delegate.rowCount ||
        c0 < 0 ||
        isFeatureColumn(leaves[c0])) {
      return;
    }
    final lastTargetRow = math.min(
      top + bottom - row,
      widget.delegate.rowCount - 1,
    );
    while (top! <= lastTargetRow && !widget.delegate.rowKindAt(top).isRow) {
      top++;
    }
    if (top > lastTargetRow) return;
    final (geometry, solution) = (widget.geometry, widget.solvedColumns);
    if (geometry?.cellColumnOf(top, leaves[c0].id, solution: solution)
        case final start? when start != leaves[c0].id) {
      final si = leaves.indexWhere((c) => c.id == start);
      if (si >= 0 && !isFeatureColumn(leaves[si])) c0 = si;
    }
    final columnId = leaves[c0].id;
    final rawWidth = math.min(last - c0, leaves.length - 1 - c0) + 1;
    var singleMerged = geometry != null && bottom == row && rawWidth > 1;
    for (var i = 1; singleMerged && i < rawWidth; i++) {
      singleMerged =
          geometry!.cellColumnOf(top, leaves[c0 + i].id, solution: solution) ==
          columnId;
    }
    final parsed = mzParseTsv(text);
    final fillW = singleMerged ? 1 : rawWidth;
    final rawSpan = lastTargetRow - top + 1;
    final mayHaveSkips =
        widget.groups ||
        widget.style?.row != null ||
        widget.delegate.itemRowCount != null ||
        rawSpan <= 10000;
    // Collect enabled data rows within the selected span when bounded so
    // tiling and selection match copy's skipped disabled/group rows.
    List<int>? selectedEnabled;
    if (mayHaveSkips && rawSpan <= 100000) {
      final targets = <int>[];
      var hasSkip = false;
      for (var r = top; r <= lastTargetRow; r++) {
        if (widget.delegate.rowKindAt(r).isRow && rowEnabled(r)) {
          targets.add(r);
        } else {
          hasSkip = true;
        }
      }
      if (hasSkip && targets.isNotEmpty) selectedEnabled = targets;
    }
    final fillH = selectedEnabled?.length ?? rawSpan;
    final values = mzFillRange(parsed, height: fillH, width: fillW);
    if (values.isEmpty) return;
    final sourceAt = _copiedCells(
      text,
      parsed.fold(0, (most, line) => math.max(most, line.length)),
    );
    // Map each pasted line onto its target enabled data row (skipping
    // disabled and non-data rows consistently with copy) for bounded pastes.
    List<int>? targetRows;
    if (values.length <= 100000) {
      final mapped = <int>[];
      for (
        var r = top;
        r < widget.delegate.rowCount && mapped.length < values.length;
        r++
      ) {
        if (widget.delegate.rowKindAt(r).isRow && rowEnabled(r)) {
          mapped.add(r);
        }
      }
      var overflow = mapped.isEmpty ? top : mapped.last + 1;
      while (mapped.length < values.length) {
        mapped.add(overflow++);
      }
      targetRows = List<int>.unmodifiable(mapped);
    }
    final width = values.fold(0, (most, line) => math.max(most, line.length));
    final lastPastedRow = targetRows != null
        ? math.min(targetRows.last, widget.delegate.rowCount - 1)
        : math.min(top + values.length - 1, widget.delegate.rowCount - 1);
    final topKey = widget.delegate.rowKey(top);
    final ranges = widget.controller.range;
    final before = ranges.ranges.toList();
    if (cellsSelectable &&
        (rangesSelectable || (values.length == 1 && width == 1))) {
      ranges.setRange(
        MzCellRange(
          top,
          columnId,
          lastPastedRow,
          leaves[math.min(c0 + width - 1, leaves.length - 1)].id,
        ),
      );
      if (!mounted) return;
      reportRange(before);
    }
    if (!mounted || !widget.leaves.any((c) => c.id == columnId)) return;
    widget.clipboard?.onPaste?.call(
      MzCellPaste(
        row: top,
        rowKey: topKey,
        column: columnId,
        values: values,
        targetRows: targetRows,
        sourceAt: sourceAt,
      ),
    );
  }
}
