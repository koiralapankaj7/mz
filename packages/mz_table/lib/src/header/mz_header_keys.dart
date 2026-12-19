import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/header/mz_table_header.dart';
import 'package:mz_table/src/localizations/mz_table_localizations.dart';
import 'package:mz_table/src/navigation/mz_cell_cursor.dart';
import 'package:mz_table/src/navigation/mz_cell_moves.dart';
import 'package:mz_table/src/navigation/mz_table_intents.dart';
import 'package:mz_table/src/navigation/mz_table_keys.dart';
import 'package:mz_table/src/navigation/mz_table_navigation.dart';
import 'package:mz_table/src/selection/mz_checkbox_column.dart';
import 'package:mz_table/src/sorting/mz_table_sorting.dart';

/// The collapsible column groups above [leaf] in [columns] whose band
/// shows a toggle, the nearest first: the header's cursor reaches the
/// one at level `n` (`MzCellPosition.header(level: n)`) as `groups[n-1]`.
@internal
List<MzColumnGroup> mzFoldGroupsOf(List<MzColumnNode> columns, Object leaf) {
  List<MzColumnGroup>? walk(List<MzColumnNode> nodes) {
    for (final node in nodes) {
      switch (node) {
        case MzColumn(:final id) when id == leaf:
          return [];
        case MzColumnGroup(:final children):
          if (walk(children) case final inner?) {
            return node.collapsible ? (inner..add(node)) : inner;
          }
        case MzColumn():
      }
    }
    return null;
  }

  return walk(columns) ?? const [];
}

/// The header row on a table's one keyboard cursor
/// (`MzCellPosition.header`), mixed into the table's keys State, as
/// `EditableTextState` mixes in its role parts: Up on the first row goes
/// onto the header and Down comes back, the arrows walk its cells (and,
/// with `MzTableHeader.onFoldChanged`, Up reaches the bands of the
/// collapsible groups above), Enter sorts or folds, Space folds or
/// toggles select all, Ctrl+Shift with an arrow moves the column
/// (`MzMoveColumnIntent`), and the menu keys open the column menu.
///
/// Each entry answers null when the key is not the header's (the cursor
/// is in the rows), else whether the header takes it, doing it when
/// `run`: a key the header does not take goes on.
@internal
mixin MzHeaderKeys on State<MzTableKeys> {
  /// The rows' grid of places.
  @protected
  MzCellGrid keysGrid();

  /// The cursor's row and column place in the rows, or null.
  @protected
  (int, int)? keysCursorCell();

  /// The first row in view.
  @protected
  int get keysFirstRowInView;

  /// Moves the cursor to [target] in the rows, as a plain key does.
  @protected
  void keysMoveTo(MzCellMove target);

  MzCellPosition? get _at => switch (widget.controller.cursor.value) {
    final p? when p.isHeader && p.column != null && widget.header != null => p,
    _ => null,
  };

  /// Whether the cursor is on the header.
  bool get onHeader => _at != null;

  bool get _takesKeys =>
      widget.header != null &&
      widget.leaves.isNotEmpty &&
      (widget.navigation?.header ?? false) &&
      widget.navigation!.focusMode != .none;

  // The group the cursor's header cell at [level] is, or null on the
  // header row (level 0) or a group gone.
  MzColumnGroup? _groupAt(Object column, int level) {
    if (level == 0 || widget.header?.onFoldChanged == null) return null;
    final groups = mzFoldGroupsOf(widget.columns, column);
    return level <= groups.length ? groups[level - 1] : null;
  }

  // Whether shown column [c] is a keyboard stop on the header row (level 0),
  // independent of data row 0's merged spans, activation rules, or row count.
  bool _canFocusHeader(MzCellGrid grid, int c) {
    final column = widget.leaves[c];
    if (_isStrip(column.id)) return true;
    if (!MzTableKeysState.takesKeys(column)) return false;
    return !grid.rowMode ||
        identical(column, MzTableKeysState.rowFocusColumn(widget.leaves));
  }

  // What a header stop at [level] is for shown column [c]: its id on
  // the header row, its group's above it; null where no stop is.
  Object? _stopOf(MzCellGrid grid, int c, int level) => level == 0
      ? (_canFocusHeader(grid, c) ? widget.leaves[c].id : null)
      : _groupAt(widget.leaves[c].id, level)?.id;

  // Whether column [id] shows as a strip that opens from its header.
  bool _isStrip(Object id) => widget.onStrip?.call(id, run: false) ?? false;

  // The place of the next stop from [from] in [step] other than [own].
  int _next(MzCellGrid grid, int from, int step, Object? own, int level) {
    for (var c = from; c >= 0 && c < widget.leaves.length; c += step) {
      final stop = _stopOf(grid, c, level);
      if (stop != null && stop != own) return c;
    }
    return -1;
  }

  /// A screen reader's focus action on column [id]'s header cell: the
  /// cursor goes there and the table takes the focus, as a key that
  /// reaches it does.
  void focusHeaderCell(Object id) {
    _focusHeader(id, 0);
    if (mounted) widget.focusNode.requestFocus();
  }

  void _focusHeader(Object id, int level) {
    final position = MzCellPosition.header(
      column: id,
      level: level,
      byKeyboard: true,
    );
    final cursor = widget.controller.cursor;
    if (cursor.value == position) return;
    final nav = widget.navigation;
    cursor.value = position;
    if (!mounted || nav == null) return;
    nav.onCursorChanged?.call(
      MzCursorChange(row: null, column: id, cause: .keyboard),
    );
    if (mounted && (nav.revealFocusedCells || nav.focusMode == .row)) {
      widget.view.revealHeaderCell(id);
    }
  }

  /// [move] on the header, or Up from the first row onto it ([extend]:
  /// a range extension's move, which stays in the rows).
  bool? headerMove(MzTableMove move, {required bool run, bool extend = false}) {
    if (!_takesKeys) return null;
    final grid = keysGrid();
    final at = _at;
    if (at == null) {
      if (extend || move != .up) return null;
      final cell = keysCursorCell();
      if (cell == null || grid.rowWith(cell.$1 - 1, -1, cell.$2) >= 0) {
        return null;
      }
      if (run) _focusHeader(widget.leaves[cell.$2].id, 0);
      return true;
    }
    if (extend) return false;
    final level = at.headerLevel;
    final column = at.column!;
    final own = level == 0 ? column : _groupAt(column, level)?.id;
    var place = widget.leaves.indexWhere((c) => c.id == column);
    if (place < 0 || own == null || _stopOf(grid, place, level) != own) {
      place = -1;
      for (var c = 0; c < widget.leaves.length && place < 0; c++) {
        if (own != null && _stopOf(grid, c, level) == own) place = c;
      }
    }
    if (place < 0) return null;
    final last = widget.leaves.length - 1;
    void to(int c) {
      if (!run || c < 0) return;
      final stop = _stopOf(grid, c, level);
      var first = c;
      while (first > 0 && _stopOf(grid, first - 1, level) == stop) {
        first--;
      }
      _focusHeader(widget.leaves[level == 0 ? c : first].id, level);
    }

    switch (move) {
      case .left || .right:
        final step = (move == .right) != grid.rtl ? 1 : -1;
        to(_next(grid, place + step, step, own, level));
      case .rowStart || .rowEnd || .leftEdge || .rightEdge:
        final end =
            move == .rowEnd ||
            (move == .rightEdge) != grid.rtl && move != .rowStart;
        to(_next(grid, end ? last : 0, end ? -1 : 1, null, level));
      case .up:
        if (run && _groupAt(column, level + 1) != null) {
          _focusHeader(column, level + 1);
        }
      case .pageUp || .firstRow:
        break;
      case .down when level > 0:
        final back = widget.leaves.indexWhere((c) => c.id == column);
        final shown = level > 1 || (back >= 0 && _canFocusHeader(grid, back));
        if (run) {
          _focusHeader(shown ? column : widget.leaves[place].id, level - 1);
        }
      case .previousCell:
        return false;
      case .nextCell when grid.rowMode:
        return false;
      case .down when widget.filterBoxOf?.call(column) != null:
        if (run) widget.filterBoxOf!(column)!.requestFocus();
      case .down ||
          .pageDown ||
          .nextCell ||
          .lastRow ||
          .tableStart ||
          .tableEnd:
        final from = grid.groupOrRow(keysFirstRowInView, 1);
        final row = grid.rowWith(from < 0 ? 0 : from, 1, place);
        if (row < 0) return move != .nextCell;
        final col = grid.groupAt(row) ? place : grid.startOf(row, place);
        final target = switch (move) {
          .lastRow ||
          .tableStart ||
          .tableEnd => mzMoveCell(grid, row, col, move),
          _ => (row: row, column: col, pastEnd: false),
        };
        if (run && target != null) keysMoveTo(target);
    }
    return true;
  }

  /// Enter ([space] false) or Space on the header: a group's band folds
  /// it, the checkbox column's cell toggles select all, Enter on a
  /// sorting column sorts it (Shift adds it to the sort).
  bool? headerActivate({required bool space, required bool run}) {
    final at = _at;
    if (at == null || !_takesKeys) return null;
    final id = at.column!;
    if (at.headerLevel > 0) {
      final group = _groupAt(id, at.headerLevel);
      final fold = widget.header?.onFoldChanged;
      if (group == null || fold == null) return false;
      if (run) {
        fold(MzColumnFoldChange(group.id, expanded: !group.expanded));
      }
      return true;
    }
    if (_isStrip(id)) {
      if (run) widget.onStrip!(id, run: true);
      return true;
    }
    if (id == widget.selection?.checkboxColumn?.id) {
      final all = context
          .getInheritedWidgetOfExactType<MzSelectAllCheckboxScope>();
      if (all == null || !all.enabled) return false;
      if (run) all.onToggle();
      return true;
    }
    final sorting = widget.sorting;
    final column = widget.leaves.where((c) => c.id == id).firstOrNull;
    if (space || sorting == null || column == null || !sorting.sorts(column)) {
      return false;
    }
    if (run) {
      final change = sorting.changeFor(
        id,
        additive: HardwareKeyboard.instance.isShiftPressed,
      );
      sorting.onSort(change);
      if (!mounted) return true;
      mzAnnounceHeaderSort(context, widget.header, change);
    }
    return true;
  }

  /// A range extension on the header: Ctrl+Shift (Cmd+Shift) with Left
  /// or Right moves the column ([MzMoveColumnIntent], as the 1.x table's header
  /// did); the others do nothing there.
  bool? headerExtend(MzTableMove move, {required bool run}) {
    final at = _at;
    if (at == null || !_takesKeys) return null;
    if (at.headerLevel > 0 || (move != .leftEdge && move != .rightEdge)) {
      return false;
    }
    final intent = MzMoveColumnIntent(left: move == .leftEdge);
    final action = Actions.maybeFind<MzMoveColumnIntent>(
      context,
      intent: intent,
    );
    if (action == null || !action.isEnabled(intent)) return false;
    if (run) Actions.invoke(context, intent);
    return true;
  }

  /// The menu keys (Shift+F10, the context menu key) on the header: the
  /// column's menu ([MzTableKeys.onColumnMenuKey], opened under its
  /// header cell by [openColumnMenuByKey]).
  bool? headerMenu({required bool run}) {
    final at = _at;
    if (at == null || !_takesKeys) return null;
    if (widget.onColumnMenuKey == null || at.headerLevel > 0) return false;
    if (run) openColumnMenuByKey(at.column!);
    return true;
  }

  /// Opens [column]'s menu as the menu keys do, under its header cell.
  void openColumnMenuByKey(Object column, [Offset? fallback]);
}

/// Says the sort the keys or screen reader asked for on iOS, where VoiceOver
/// reads neither the input focus nor a node's new value, as the cursor's
/// moves are said; from the input handler (§2.17), while semantics are on.
@internal
void mzAnnounceHeaderSort(
  BuildContext context,
  MzTableHeader? header,
  MzSortChange change,
) {
  if (kIsWeb ||
      defaultTargetPlatform != .iOS ||
      !WidgetsBinding.instance.semanticsEnabled) {
    return;
  }
  final labels = MzTableLocalizations.of(context).semanticsLabels
      .merge(header?.semanticsLabels);
  final at = change.keys.indexWhere((k) => k.columnId == change.columnId);
  final words = [
    if (change.order == .ascending) ?labels.sortedAscending,
    if (change.order == .descending) ?labels.sortedDescending,
    if (change.keys.length > 1 && at >= 0) ?labels.sortPriority?.call(at + 1),
  ];
  if (words.isEmpty) return;
  unawaited(
    SemanticsService.sendAnnouncement(
      View.of(context),
      words.join(', '),
      Directionality.of(context),
    ),
  );
}
