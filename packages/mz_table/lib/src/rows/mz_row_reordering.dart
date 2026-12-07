/// @docImport 'package:mz_table/src/selection/mz_table_selection.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/columns/mz_column_width.dart';
import 'package:mz_table/src/grouping/mz_table_grouping.dart';
import 'package:mz_table/src/localizations/mz_table_localizations.dart';
import 'package:mz_table/src/navigation/mz_cell_cursor.dart';
import 'package:mz_table/src/navigation/mz_table_intents.dart';
import 'package:mz_table/src/pinning/mz_table_pinning.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/rows/mz_table_delegate.dart';
import 'package:mz_table/src/table/mz_screen_pointer.dart';
import 'package:mz_table/src/table/mz_sliver_table.dart';
import 'package:mz_table/src/table/mz_table_scope.dart';
import 'package:mz_table/src/theme/mz_table_theme_data.dart';
import 'package:mz_table/src/theme/mz_table_tokens.dart'
    show MzTableIconRole, MzTableTokens;

// ============================================================================
// Row moves (§2.11): a row dragged up or down, Alt+Up / Alt+Down /
// Alt+Home / Alt+End on the focused row, a screen reader's move actions.
// ============================================================================
//
// The drag is the list's (mz_slivers' reorder engine: pickup, the gap, the
// auto-scroll of the enclosing scroll view, Escape, the move actions). The
// table configures it ([MzRowReorderSession.rowReorderConfig]) and turns
// each drop into an [MzRowMove] of the delegate's rows. The app owns the
// order, as `ReorderableListView.onReorder`'s owner does: the table never
// moves a row.

/// How a pointer picks up a row ([MzRowReordering.pickup]).
enum MzRowPickup {
  /// A long press anywhere on the row, then a drag (the touch default).
  longPress,

  /// A plain drag anywhere on the row, without waiting (the desktop and
  /// web default for a mouse).
  drag,

  /// Only a drag that starts on an [MzRowDragHandle] inside the row; the
  /// table shows a handle column first ([MzRowReordering.handleColumnId]).
  handle,
}

/// A row beside the drop point of an [MzRowMove] ([MzRowMove.before],
/// [MzRowMove.after]): a data row, a group row, a footer, a custom or a
/// load-more row.
@immutable
final class MzRowNeighbour {
  /// The row at [index] of [kind].
  const MzRowNeighbour({
    required this.index,
    required this.kind,
    this.key,
    this.group,
  });

  /// The row's index in the delegate, as when the move started.
  final int index;

  /// What the row is.
  final MzTableRowKind kind;

  /// The row's key: a group row's [MzTableGroup.key], else
  /// [MzTableDelegate.rowKey] (a data row's falls back to its index).
  final Object? key;

  /// A group row's or footer's group ([MzTableDelegate.groupAt]).
  final MzTableGroup? group;

  /// A group row's nesting depth; 0 for the other kinds.
  int get depth => group?.depth ?? 0;

  @override
  bool operator ==(Object other) =>
      other is MzRowNeighbour &&
      other.index == index &&
      other.kind == kind &&
      other.key == key &&
      other.group == group;

  @override
  int get hashCode => Object.hash(index, kind, key, group);

  @override
  String toString() => 'MzRowNeighbour($index, $kind, $key)';
}

/// One row drop ([MzRowReorderEnd.move]): which rows move, and where they
/// land. Indexes are the delegate's rows as they were when the move
/// started.
@immutable
final class MzRowMove {
  /// Describes a move; the table makes these for drops. Make one to apply
  /// a move without a drag (a "Move to..." menu) or in tests.
  const MzRowMove({
    required this.indexes,
    required this.keys,
    required this.insertIndex,
    required this.toIndex,
    this.into = false,
    this.fromGroups = const [],
    this.toGroupPath = const [],
    this.group,
    this.before,
    this.after,
  });

  /// Every moved row's index, ascending: the dragged rows, or a dragged
  /// group's row with every row of its group (a range, made in O(1)).
  final List<int> indexes;

  /// The keys of the moved data rows ([MzTableDelegate.rowKey], else the
  /// index), in order; for the table's moves read from its delegate as the
  /// app iterates them (a group of 50,000 rows drags reading none).
  final Iterable<Object> keys;

  /// The gap the rows land in, counted before they are taken out: they end
  /// up between the rows now at `insertIndex - 1` and `insertIndex`. For a
  /// drop onto a group row, the gap right after it.
  final int insertIndex;

  /// Where the first moved row ends up, counted with the moved rows taken
  /// out.
  final int toIndex;

  /// Whether the rows were dropped onto a group row (into its group) rather
  /// than between two rows.
  final bool into;

  /// For each moved data row, the innermost group it was in; null outside
  /// groups. Empty when the table has no grouping. Read as [keys] are.
  final Iterable<MzTableGroup?> fromGroups;

  /// The groups the rows land in, outermost first; empty outside groups.
  final List<MzTableGroup> toGroupPath;

  /// The dragged group, when a group row was dragged with its rows.
  final MzTableGroup? group;

  /// The row just before the drop point that does not move (for a drop
  /// onto a group row, that group row); null at the start of the rows.
  final MzRowNeighbour? before;

  /// The row just after the drop point that does not move; null at the
  /// end of the rows.
  final MzRowNeighbour? after;

  /// The innermost group the rows land in; null outside groups.
  MzTableGroup? get toGroup => toGroupPath.isEmpty ? null : toGroupPath.last;

  /// The key of [toGroup].
  Object? get toGroupKey => toGroup?.key;

  /// The keys of the groups the rows come from (each once; null for rows
  /// outside groups).
  Set<Object?> get fromGroupKeys => {for (final g in fromGroups) g?.key};

  /// Whether some row lands in another group than the one it was in.
  bool get changesGroup =>
      fromGroups.any((group) => group?.key != toGroup?.key);

  /// Whether a group row was dragged ([group]).
  bool get isGroupMove => group != null;

  /// How many rows move.
  int get count => indexes.length;

  @override
  String toString() =>
      'MzRowMove(${isGroupMove ? 'group ${group!.key}, ' : ''}'
      'indexes: $indexes, insert: $insertIndex, to: $toIndex'
      '${into ? ', into' : ''}, toGroup: ${toGroup?.key})';
}

/// A phase of a row move the user makes ([MzRowReordering.onReorder]):
/// [MzRowReorderStart], [MzRowReorderUpdate] or [MzRowReorderEnd], as
/// `ReorderableListView` reports `onReorderStart`, `onReorder` and
/// `onReorderEnd`. Open (not sealed).
///
/// Places are the delegate's row indexes as they were when the move
/// started; [to] is where the picked row lands, counted with the moved rows
/// taken out (`rows.insert(to, rows.removeAt(from))`), so no off-by-one is
/// needed.
@immutable
abstract class MzRowReorderEvent {
  /// A phase of the move of the row [rowKey] from [from] to [to].
  const MzRowReorderEvent({
    required this.rowKey,
    required this.from,
    required this.to,
    this.group,
  });

  /// The picked row's key ([MzTableDelegate.rowKey], else its index).
  final Object rowKey;

  /// The picked row's index when the move started.
  final int from;

  /// Where the picked row lands now (its drop place).
  final int to;

  /// The innermost group the rows land in now; null outside groups.
  final MzTableGroup? group;
}

/// A pointer picked a row up; [group] is the group it is in.
class MzRowReorderStart extends MzRowReorderEvent {
  /// The start of a move.
  const MzRowReorderStart({
    required super.rowKey,
    required super.from,
    super.group,
  }) : super(to: from);

  @override
  String toString() => 'MzRowReorderStart($rowKey, $from)';
}

/// The drop place of a row drag changed.
class MzRowReorderUpdate extends MzRowReorderEvent {
  /// A step of a move.
  const MzRowReorderUpdate({
    required super.rowKey,
    required super.from,
    required super.to,
    super.group,
  });

  @override
  String toString() => 'MzRowReorderUpdate($rowKey, $from -> $to)';
}

/// A row drag ended, or the keys or a screen reader moved rows in one
/// step.
class MzRowReorderEnd extends MzRowReorderEvent {
  /// The end of a move.
  const MzRowReorderEnd({
    required super.rowKey,
    required super.from,
    required super.to,
    super.group,
    this.move,
    this.cancelled = false,
  });

  /// The drop: every moved row, where they land and the groups; null when
  /// nothing moved (a drop back in place, a refused place, a cancel).
  final MzRowMove? move;

  /// Whether the drag was cancelled (Escape, a cancelled pointer) rather
  /// than dropped.
  final bool cancelled;

  /// [rows], a flat list of the delegate's rows, with the moved rows at
  /// their new place: a pure function, as `TextEditingDelta.apply` is.
  /// [rows] itself when nothing moved.
  List<E> applyTo<E>(List<E> rows) {
    final move = this.move;
    if (move == null) return rows;
    final moved = move.indexes.toSet();
    return [
      for (final (i, row) in rows.indexed)
        if (!moved.contains(i)) row,
    ]..insertAll(move.toIndex, [for (final i in move.indexes) rows[i]]);
  }

  @override
  String toString() =>
      'MzRowReorderEnd($rowKey, $from -> $to'
      '${cancelled ? ', cancelled' : ''})';
}

/// What a row drag carries, for [MzRowReordering.feedbackBuilder].
@immutable
final class MzRowDragDetails {
  /// The drag of the rows at [indexes], picked up by [index].
  const MzRowDragDetails({
    required this.index,
    required this.indexes,
    required this.child,
    required this.animation,
    this.group,
  });

  /// The row the pointer picked up.
  final int index;

  /// Every dragged row, ascending.
  final List<int> indexes;

  /// The dragged group, for a group drag.
  final MzTableGroup? group;

  /// The picked row as the table draws it.
  final Widget child;

  /// Runs forward on pickup and back on drop.
  final Animation<double> animation;
}

/// Row moves of a table (`MzSliverTable.rowReordering`): a long press on
/// touch, a drag with a mouse (or from an [MzRowDragHandle]); Alt+Up,
/// Alt+Down, Alt+Home and Alt+End on the focused row; a screen reader's
/// move actions on a row.
///
/// Follows `ReorderableListView`: the order is the app's. Every phase of a
/// drag is reported to [onReorder] ([MzRowReorderStart], an
/// [MzRowReorderUpdate] as the drop place changes, [MzRowReorderEnd]); a
/// move by the keys or a screen reader reports [MzRowReorderEnd] only. The
/// app moves its rows ([MzRowReorderEnd.applyTo]). Without [onReorder] the
/// rows look and pick up as these settings say but do not drag.
///
/// With `MzSliverTable.grouping`, a group row that [canDrag] lets go drags
/// its group, and the middle of a group row takes a drop into its group
/// ([dropOntoGroups]).
@immutable
class MzRowReordering with Diagnosticable {
  /// Row moves, reported to [onReorder].
  const MzRowReordering({
    this.onReorder,
    this.pickup,
    this.showHandleColumn = true,
    this.canDrag,
    this.canDrop,
    this.dragItems,
    this.feedbackBuilder,
    this.dropIndicator,
    this.groupDropIndicator,
    this.dropOntoGroups = true,
    this.sourceMode = MzDragSourceMode.hidden,
    this.displaceRows = true,
  });

  /// The id of the drag handle column the table puts first for
  /// [MzRowPickup.handle].
  static const Object handleColumnId = '_mzRowDragHandle';

  /// Called with each phase of a row move the user makes. A row order the
  /// app sets is not reported. Read when the user moves rows.
  final ValueChanged<MzRowReorderEvent>? onReorder;

  /// How rows are picked up; when null, a long press on touch platforms
  /// and a plain mouse drag on desktop and web (where a touch still picks
  /// up by long press, so that a swipe scrolls; a handle while cells
  /// select by ranges, [MzTableSelection.range]). [MzRowDragHandle]s in
  /// cells pick their row up with every setting.
  final MzRowPickup? pickup;

  /// Whether the table prepends its built-in drag handle column
  /// ([handleColumnId]) when [pickup] is [MzRowPickup.handle]. Set to false
  /// when the table's own columns place [MzRowDragHandle]s themselves.
  final bool showHandleColumn;

  /// Whether the row at an index of a kind may be picked up, asked for
  /// data rows, group rows (which drag their group) and custom rows; every
  /// enabled data row (and no other) when null. Load-more, footer and
  /// placeholder rows never drag.
  final bool Function(int index, MzTableRowKind kind)? canDrag;

  /// Whether a drop may land where [MzRowMove] says; the list shows no gap
  /// there when false.
  final bool Function(MzRowMove move)? canDrop;

  /// The rows that move with the picked one (the selected rows); just the
  /// picked one when null.
  final List<int> Function(int index)? dragItems;

  /// Draws the dragged rows; the picked row, lifted, when null.
  final Widget Function(BuildContext context, MzRowDragDetails details)?
  feedbackBuilder;

  /// Paints the gap between rows; the list's line when null.
  final MzDropIndicator? dropIndicator;

  /// Paints over the group a drag would land in; none when null.
  final MzDropIndicator? groupDropIndicator;

  /// Whether hovering the middle of a group row drops the rows into that
  /// group ([MzRowMove.into]) rather than opening a gap beside it.
  final bool dropOntoGroups;

  /// How the picked row looks while it floats ([MzDragSourceMode.hidden]
  /// leaves a gap).
  final MzDragSourceMode sourceMode;

  /// Whether rows slide aside to open the gap while dragging.
  final bool displaceRows;

  Object get _fields => (
    pickup,
    showHandleColumn,
    dropIndicator,
    groupDropIndicator,
    dropOntoGroups,
    sourceMode,
    displaceRows,
    onReorder == null,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzRowReordering && other._fields == _fields);

  @override
  int get hashCode => _fields.hashCode;

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    for (final (n, f) in [
      ('onReorder', onReorder),
      ('canDrag', canDrag),
      ('canDrop', canDrop),
      ('dragItems', dragItems),
    ]) {
      properties.add(ObjectFlagProperty<Function>.has(n, f));
    }
    properties
      ..add(EnumProperty('pickup', pickup, defaultValue: null))
      ..add(
        EnumProperty(
          'sourceMode',
          sourceMode,
          defaultValue: MzDragSourceMode.hidden,
        ),
      );
    for (final (n, v, f) in [
      ('showHandleColumn', showHandleColumn, 'no handle column'),
      ('dropOntoGroups', dropOntoGroups, 'no drops onto groups'),
      ('displaceRows', displaceRows, 'rows stay put'),
    ]) {
      properties.add(FlagProperty(n, value: v, ifFalse: f));
    }
  }
}

/// A part of a row that picks the row up on a plain drag, with a mouse or
/// a finger, when the table's row moves are on (a grip in a narrow
/// leading column): `ReorderableDragStartListener`. Inert without row
/// moves; rows that [MzRowReordering.canDrag] rejects stay put.
class MzRowDragHandle extends StatelessWidget {
  /// A drag handle around [child].
  const MzRowDragHandle({required this.child, super.key, this.cursor});

  /// The handle's content.
  final Widget child;

  /// The mouse cursor over the handle; [SystemMouseCursors.grab] when
  /// null.
  final MouseCursor? cursor;

  @override
  Widget build(BuildContext context) =>
      MzDragHandle(cursor: cursor, child: child);

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(DiagnosticsProperty('cursor', cursor, defaultValue: null));
  }
}

/// The handle column's cell: a grip that picks its row up.
Widget _handleCell(BuildContext context, _) => MzRowDragHandle(
  child: Center(
    child: MzTableThemeData.icon(
      context,
      MzTableIconRole.dragHandle,
      size: 16,
      color: MzTableTokens.of(context).colors.onSurface.withValues(alpha: 0.6),
    ),
  ),
);

/// The list's configuration without row moves: off, with the rows' move
/// actions (none while off) on their own nodes as when on.
const MzReorderConfig _kNoRowReordering = MzReorderConfig(
  enabled: false,
  onReorder: _noReorder,
  semanticActionsOnChild: true,
  headerDragMovesSection: false,
);

void _noReorder(MzReorderDrop drop) {}

/// The drag handle column, pinned first, 32 wide, made once.
const MzColumn _kHandleColumn = MzColumn(
  id: MzRowReordering.handleColumnId,
  width: MzColumnWidth.fixed(32),
  pin: MzColumnPin.leading,
  title: '',
  actions: {},
  cellBuilder: _handleCell,
);

/// The pointers that drag the whole row on desktop by default (a touch
/// waits for a long press there, so a swipe scrolls).
const Set<PointerDeviceKind> _kMouseDevices = {
  PointerDeviceKind.mouse,
  PointerDeviceKind.trackpad,
  PointerDeviceKind.unknown,
};

// ---- The session: the State side of a move ---------------------------------

/// The row-move side of the table's State (`MzSliverTable.rowReordering`,
/// §2.11), as `EditableTextState` takes its roles from mixins: the list's
/// reorder configuration, the rows' pickup, the handle column, the keys'
/// move and the events. The State gives the members marked `@protected`
/// and abstract.
@internal
mixin MzRowReorderSession on State<MzSliverTable> {
  /// The list slot of data row [row], or null for a pinned row.
  @protected
  int? rowSlotOf(int row);

  /// The data row in list slot [slot], or null for another slot.
  @protected
  int? rowAtSlot(int slot);

  /// The rows' list, once it is built.
  @protected
  MzSliverState? get rowList;

  /// Whether the data row at [index] is enabled (`MzRowStyle.enabled`).
  @protected
  bool rowEnabledAt(int index);

  /// The row of a pointer now: the State's one row search (A7).
  @protected
  int? rowOf(MzScreenPointer at, {bool standIn = false});

  /// The table's cursor and focus node (the app's or the table's own).
  @protected
  MzCellCursor get rowCursor;
  @protected
  FocusNode get rowFocusNode;

  /// The table's resolved theme.
  @protected
  MzTableThemeData get theme;

  MzTableDelegate get _rows => widget.delegate;

  MzTableRowKind? _kindOf(int? index) =>
      index != null && index >= 0 && index < _rows.rowCount
      ? _rows.rowKindAt(index)
      : null;

  bool _isRow(int? index) => _kindOf(index)?.isRow ?? false;

  bool _isGroup(int? index) => _kindOf(index)?.isGroup ?? false;

  int? _parentGroupOf(int row) => switch (_rows.groupRowOf(row)) {
    final next? when next >= 0 && next < row => next,
    _ => null,
  };

  /// Whether the rows sit in groups the table knows (drops into a
  /// group, the groups a move lands in).
  bool get _sections => widget.grouping != null;

  // ---- The handle column ----------------------------------------------------

  /// Whether the rows pick up by handle ([MzRowPickup.handle]): the
  /// columns have the handle column first ([withRowHandle]).
  @protected
  bool get showsRowHandle =>
      (widget.rowReordering?.showHandleColumn ?? false) &&
      _pickup == MzRowPickup.handle;

  /// [columns] with the handle column first while rows pick up by handle
  /// ([showsRowHandle]). [columns] are the table's own and its checkbox
  /// column, whose index counts the table's own only, as the 1.x table's.
  @protected
  List<MzColumnNode> withRowHandle(List<MzColumnNode> columns) =>
      showsRowHandle ? [_kHandleColumn, ...columns] : columns;

  // ---- The list's reorder ---------------------------------------------------

  /// The list's reorder configuration ([MzSliver.reorder]): turned off without
  /// row moves, so the rows keep their shape (and their state) when row moves
  /// turn on or off, as the 1.x table's.
  @protected
  MzReorderConfig get rowReorderConfig {
    final settings = widget.rowReordering;
    if (settings == null) return _kNoRowReordering;
    return MzReorderConfig(
      // Without onReorder no row picks up; the wrappers stay, so adding
      // it keeps the rows.
      enabled: settings.onReorder != null,
      // Long-press pickup runs through rowPickUp on MzTableRowShape so
      // detail panels, open editors, and fill handles never start a drag.
      longPressEnabled: false,
      proxyDecorator: _feedback,
      dropIndicator: settings.dropIndicator,
      dragSourceMode: settings.sourceMode,
      motion: MzReorderMotion(displaceDuringDrag: settings.displaceRows),
      // A group row carries its rows through dragSetOf, pinned or not.
      headerDragMovesSection: false,
      // The row's node carries its move actions (no blank node above it).
      semanticActionsOnChild: true,
      canDrag: _canDragSlot,
      dragSetOf: _dragSetOf,
      canDropTo: _accepts,
      // The keys and a screen reader move a row next to any body row.
      canMoveTo: _canMoveNext,
      allowDropInto: settings.dropOntoGroups && _sections,
      sectionDropIndicator: settings.groupDropIndicator == null
          ? null
          : _groupIndicator,
      onReorderStart: _moveStarted,
      onReorderUpdate: _dragMoved,
      onReorder: _dropped,
      onReorderEnd: _moveEnded,
    );
  }

  bool _canDragSlot(int slot) => switch (rowAtSlot(slot)) {
    final index? => _canDrag(index),
    null => false,
  };

  bool _canMoveNext(int from, int to) => rowAtSlot(to) != null;

  /// Whether [drop] may land: a move between body rows, or into a group
  /// row, that the table's rules and [MzRowReordering.canDrop] allow.
  bool _accepts(MzReorderDrop drop) => switch (_moveOf(drop)) {
    final move? when drop.intoIndex == null => _allows(move),
    final move? => _isGroup(rowAtSlot(drop.intoIndex!)) && _allows(move),
    null => false,
  };

  MzDropIndicator? _groupIndicator(MzSectionInfo section) =>
      _isGroup(rowAtSlot(section.headerIndex))
      ? widget.rowReordering?.groupDropIndicator
      : null;

  /// Whether the row at [index] picks up.
  bool _canDrag(int index) {
    final kind = _rows.rowKindAt(index);
    if (kind.isRow && !rowEnabledAt(index)) return false;
    if (widget.rowReordering?.canDrag case final canDrag?) {
      return (kind.isRow || kind.isGroup || kind == .custom) &&
          canDrag(index, kind);
    }
    return kind.isRow;
  }

  /// The rows the drag of [index] carries: a group row's group (to the
  /// next group row of its level or above, its footer included) as a
  /// range ([_groupEndOf]), its [MzRowReordering.dragItems], or the row.
  List<int> _rowsOf(int index) {
    if (_rows.rowKindAt(index).isGroup) {
      return MzIndexRange(index, _groupEndOf(index) - index);
    }
    if (widget.rowReordering?.dragItems case final items? when _isRow(index)) {
      return [
        for (final i in {...items(index), index}.toList()..sort())
          if (_isRow(i)) i,
      ];
    }
    return [index];
  }

  /// The end (exclusive) of the group whose group row is at [group]: the
  /// first row after it whose chain of `groupRowOf` (its group, that
  /// group's group, ...) misses [group], by a binary search (a group's
  /// rows, its footer too, are contiguous).
  int _groupEndOf(int group) {
    bool inside(int i) {
      var row = _parentGroupOf(i);
      while (row != null && row > group) {
        row = _parentGroupOf(row);
      }
      return row == group;
    }

    return _search(group + 1, _rows.rowCount, inside);
  }

  /// The first of [from] to [to] (exclusive) for which [test] is false,
  /// where [test] holds up to some point and fails after it.
  static int _search(int from, int to, bool Function(int at) test) {
    var (lo, hi) = (from, to);
    while (lo < hi) {
      final mid = (lo + hi) >>> 1;
      test(mid) ? lo = mid + 1 : hi = mid;
    }
    return lo;
  }

  /// How many of [sorted] are below [value].
  static int _countBelow(List<int> sorted, int value) =>
      _search(0, sorted.length, (i) => sorted[i] < value);

  /// The rows at [slots] (ascending), a range when both are (a group's,
  /// O(1)); null when one is outside the body rows.
  List<int>? _rowsAtSlots(List<int> slots) {
    if (slots.isEmpty) return const [];
    final (first, n) = (rowAtSlot(slots.first), slots.length);
    final last = rowAtSlot(slots.last);
    if (first == null || last == null) return null;
    if (slots.last - slots.first == n - 1 && last - first == n - 1) {
      return MzIndexRange(first, n);
    }
    final rows = [for (final slot in slots) ?rowAtSlot(slot)];
    return rows.length == n ? rows : null;
  }

  /// What a drag picked up, to tell at its drop whether the rows changed
  /// under it: how many, and the first and last (pointers, O(1)).
  (int, MzScreenPointer, MzScreenPointer) _fingerprint(List<int> rows) => (
    rows.length,
    MzScreenPointer.at(_rows, rows.first),
    MzScreenPointer.at(_rows, rows.last),
  );

  List<int> _dragSetOf(int slot) {
    final index = rowAtSlot(slot);
    if (index == null) return [slot];
    final rows = _rowsOf(index);
    final first = rowSlotOf(rows.first);
    if (rows is MzIndexRange &&
        first != null &&
        rowSlotOf(rows.last) == first + rows.length - 1) {
      _picked = _fingerprint(rows);
      return MzIndexRange(first, rows.length);
    }
    final movable = <int>[];
    final slots = <int>[];
    for (final i in rows) {
      if (rowSlotOf(i) case final s?) {
        movable.add(i);
        slots.add(s);
      }
    }
    _picked = movable.isEmpty ? null : _fingerprint(movable);
    return slots.isEmpty ? [slot] : slots;
  }

  /// What the drag picked up, as it was then ([_fingerprint]): a drop
  /// over rows that changed under it (the delegate reads live data the
  /// table has not built) moves nothing.
  (int, MzScreenPointer, MzScreenPointer)? _picked;

  Object _keyOf(int index) => _rows.rowKey(index) ?? index;

  /// The neighbour row at [slot]; null outside the body rows.
  MzRowNeighbour? _neighbour(int? slot) {
    final index = slot == null ? null : rowAtSlot(slot);
    if (index == null) return null;
    final kind = _rows.rowKindAt(index);
    final group = kind.isRow ? null : _rows.groupAt(index);
    return MzRowNeighbour(
      index: index,
      kind: kind,
      key: kind.isRow ? _keyOf(index) : group?.key ?? _rows.rowKey(index),
      group: group,
    );
  }

  /// The innermost group of [index] (a data or custom row); null outside
  /// groups.
  MzTableGroup? _groupOf(int index) {
    if (index < 0 || index >= _rows.rowCount) return null;
    final row = _rows.groupRowOf(index);
    return row != null && row >= 0 && row < _rows.rowCount
        ? _rows.groupAt(row)
        : null;
  }

  /// The move [drop] describes, or null when it lands outside the body
  /// rows (beside the header or the trailing pinned rows).
  MzRowMove? _moveOf(MzReorderDrop drop) {
    final indexes = _rowsAtSlots(drop.indices);
    if (indexes == null || indexes.isEmpty) return null;
    final picked = rowAtSlot(drop.fromIndex);
    if (picked == null) return null;
    final rows = _rows;
    final group = _isGroup(picked) ? rows.groupAt(picked) : null;
    final into = drop.intoIndex;
    final int insert;
    if (into != null) {
      final row = rowAtSlot(into);
      if (row == null) return null;
      insert = row + 1;
    } else {
      // The gap's slot: between slots insertIndex - 1 and insertIndex.
      final after = rowAtSlot(drop.insertIndex);
      final before = rowAtSlot(drop.insertIndex - 1);
      if (after == null && before == null) return null;
      insert = after ?? before! + 1;
    }
    final before = _neighbour(into ?? drop.beforeIndex);
    final grouped = widget.grouping != null;
    final dataRows = indexes.where(_isRow);
    final path = <MzTableGroup>[];
    if (grouped && before != null) {
      var target = switch (before.kind) {
        final k when k.isGroup => before.index,
        final k when k.isGroupFooter =>
          _parentGroupOf(before.index) is int
              ? _parentGroupOf(_parentGroupOf(before.index)!)
              : null,
        _ => _parentGroupOf(before.index),
      };
      if (group != null) {
        while (target != null &&
            (rows.groupAt(target)?.depth ?? 0) >= group.depth) {
          target = _parentGroupOf(target);
        }
      }
      for (var row = target; row != null; row = _parentGroupOf(row)) {
        if (rows.groupAt(row) case final g?) path.insert(0, g);
      }
    }
    return MzRowMove(
      indexes: indexes,
      keys: dataRows.map(_keyOf),
      insertIndex: insert,
      toIndex: insert - _countBelow(indexes, insert),
      into: into != null,
      fromGroups: grouped ? dataRows.map(_groupOf) : const <Never>[],
      toGroupPath: path,
      group: group,
      before: before,
      after: _neighbour(drop.afterIndex),
    );
  }

  /// Whether [move] may land: the table's own rules, then
  /// [MzRowReordering.canDrop].
  bool _allows(MzRowMove move) {
    final before = move.before;
    final after = move.after;
    // Not beside rows still loading.
    if (before?.kind == MzTableRowKind.placeholder ||
        after?.kind == MzTableRowKind.placeholder) {
      return false;
    }
    if (move.group case final group?) {
      // A group lands between groups of its depth or shallower.
      if (move.into) return false;
      if (after != null &&
          !(after.kind.isGroup && after.depth <= group.depth)) {
        return false;
      }
    } else if (widget.grouping != null) {
      // Grouped rows always sit in a group (the group rows are the list's
      // only with grouping: without it they are inert items).
      if (move.toGroup == null) return false;
      // Dropping onto the group the rows are already in changes nothing.
      if (move.into && !move.changesGroup) return false;
    }
    return widget.rowReordering?.canDrop?.call(move) ?? true;
  }

  // ---- The events -----------------------------------------------------------

  /// The move in progress, from its start to its end: the picked row (a
  /// pointer, A7: its index and group are read again from the list's
  /// slot now) and whether a pointer drags it.
  ({MzScreenPointer at, bool pointer})? _drag;

  /// The group of the row at [index] (a grouped table's), or null.
  MzTableGroup? _groupIn(int index) =>
      widget.grouping == null ? null : _groupOf(index);

  /// A move the list starts: a pointer drag (the list is dragging as it
  /// tells) reports its Start; a screen reader's move reports its End
  /// only.
  void _moveStarted(int slot) {
    _drag = null;
    final from = rowAtSlot(slot);
    final onReorder = widget.rowReordering?.onReorder;
    if (from == null || onReorder == null) return;
    final (key, group) = (_keyOf(from), _groupIn(from));
    final pointer = rowList?.isDragging ?? false;
    _drag = (at: MzScreenPointer.at(_rows, from), pointer: pointer);
    if (pointer) {
      onReorder(MzRowReorderStart(rowKey: key, from: from, group: group));
    }
  }

  void _dragMoved(MzReorderDrop drop) {
    final drag = _drag;
    final move = drag == null ? null : _moveOf(drop);
    final from = rowAtSlot(drop.fromIndex);
    if (drag == null || move == null || from == null) return;
    widget.rowReordering?.onReorder?.call(
      MzRowReorderUpdate(
        rowKey: drag.at.rowKey ?? from,
        from: from,
        to: move.toIndex,
        group: move.toGroup,
      ),
    );
  }

  /// A committed drop: the keys go on in the table, as after a press on a
  /// row. The End reads its move ([_moveEnded]).
  void _dropped(MzReorderDrop drop) {
    if (widget.navigation != null) rowFocusNode.requestFocus();
  }

  /// The move's end, after its drop: a pointer drag's End (moved, in
  /// place or cancelled), a screen reader's when it moved a row; its row,
  /// group and move read from the rows now. A drop [_allows] refuses, or
  /// over rows that changed under the drag ([_picked]), moves nothing.
  void _moveEnded(MzReorderEnd end) {
    final (drag, picked, drop) = (_drag, _picked, end.drop);
    _drag = null;
    _picked = null;
    var move = drag == null || drop == null ? null : _moveOf(drop);
    if (move != null &&
        (!_allows(move) ||
            (picked != null && picked != _fingerprint(move.indexes)))) {
      move = null;
    }
    if (drag == null || (!drag.pointer && move == null)) return;
    final from = rowAtSlot(end.fromIndex) ?? drag.at.row;
    widget.rowReordering?.onReorder?.call(
      MzRowReorderEnd(
        rowKey: drag.at.rowKey ?? from,
        from: from,
        to: move?.toIndex ?? from,
        group: move == null ? _groupIn(from) : move.toGroup,
        move: move,
        cancelled: end.cancelled,
      ),
    );
  }

  // ---- Keys -----------------------------------------------------------------

  /// The keys' move ([MzMoveRowIntent], Alt+arrows, Alt+Home and Alt+End)
  /// of the focused row; one for the State's life. It overrides the keys'
  /// own (Alt+Down opens the focused cell's editor) while the row moves.
  @protected
  late final Action<MzMoveRowIntent> moveRowAction = _MzMoveRowAction(this);

  /// Whether a menu holds focus or a cell editor is open (keyboard row
  /// reorder stays off).
  @protected
  bool get rowKeysBusy;

  /// The laid-out data row [row], or null when not laid out.
  @protected
  RenderMzTableRow? renderRowOf(int row);

  /// The move [intent] makes of the focused row, or null when it does not
  /// move (no row moves, or nowhere to go).
  ({MzReorderDrop drop, MzRowMove move})? _keyMove(MzMoveRowIntent intent) {
    final settings = widget.rowReordering;
    final position = rowCursor.value;
    if (rowKeysBusy ||
        settings?.onReorder == null ||
        widget.navigation == null ||
        position == null) {
      return null;
    }
    final index = rowOf(MzScreenPointer.cursor(position));
    if (index == null || !_canDrag(index)) return null;
    final from = rowSlotOf(index);
    if (from == null) return null;
    var first = 0;
    while (rowSlotOf(first) == null) {
      first++;
    }
    var last = _rows.rowCount - 1;
    while (rowSlotOf(last) == null) {
      last--;
    }
    first = rowSlotOf(first)!;
    final end = rowSlotOf(last)! + 1;
    final indices = _dragSetOf(from);
    _picked = null;
    bool moved(int slot) {
      final at = _countBelow(indices, slot);
      return at < indices.length && indices[at] == slot;
    }

    ({MzReorderDrop drop, MzRowMove move})? tryGap(int gap) {
      if (gap < first || gap > end) return null;
      var (before, after) = (gap - 1, gap);
      while (before >= first && moved(before)) {
        before--;
      }
      while (after < end && moved(after)) {
        after++;
      }
      final drop = MzReorderDrop(
        fromIndex: from,
        indices: indices,
        insertIndex: gap,
        toIndex: gap - _countBelow(indices, gap),
        edge: gap > from ? MzDropEdge.after : MzDropEdge.before,
        beforeIndex: before >= first ? before : null,
        afterIndex: after < end ? after : null,
      );
      final move = _moveOf(drop);
      return move == null ||
              !_allows(move) ||
              (move.indexes.length == 1 && move.toIndex == move.indexes.first)
          ? null
          : (drop: drop, move: move);
    }

    ({MzReorderDrop drop, MzRowMove move})? scan(
      int fromGap,
      int step,
      bool Function(int) ok,
    ) {
      for (var gap = fromGap; ok(gap); gap += step) {
        if (tryGap(gap) case final found?) return found;
      }
      return null;
    }

    return switch (intent.move) {
      MzTableMove.up => scan(indices.first - 1, -1, (g) => g >= first),
      MzTableMove.down => scan(indices.last + 2, 1, (g) => g <= end),
      MzTableMove.tableStart => tryGap(first),
      MzTableMove.tableEnd => tryGap(end),
      _ => null,
    };
  }

  void _moveFocused(MzReorderDrop drop, MzRowMove move) {
    final from = rowAtSlot(drop.fromIndex)!;
    widget.rowReordering?.onReorder?.call(
      MzRowReorderEnd(
        rowKey: _keyOf(from),
        from: from,
        to: move.toIndex,
        group: move.toGroup,
        move: move,
      ),
    );
    if (!mounted) return;
    unawaited(rowList?.revealIndex(drop.beforeIndex ?? drop.toIndex));
  }

  // ---- Pickup ---------------------------------------------------------------

  /// [MzRowReordering.pickup], else the platform's: on desktop and web a
  /// handle while cells select by ranges (a mouse drag over the rows
  /// selects cells then).
  MzRowPickup get _pickup =>
      widget.rowReordering?.pickup ??
      switch (defaultTargetPlatform) {
        TargetPlatform.android ||
        TargetPlatform.iOS ||
        TargetPlatform.fuchsia => MzRowPickup.longPress,
        _ when widget.selection?.cellSelection?.range ?? false =>
          MzRowPickup.handle,
        _ => MzRowPickup.drag,
      };

  /// Whether rows drag by the desktop default: a mouse drags the whole
  /// row, a touch picks up by long press.
  bool get _touchLongPress =>
      widget.rowReordering?.pickup == null && _pickup == MzRowPickup.drag;

  /// The pointer-down listener of the row at [index]'s shape while rows
  /// move: a plain drag picks the row up ([MzRowPickup.drag]), told as the
  /// pointer comes, so a row built before follows a new pickup. It
  /// takes the pointer before the row's own recognizers, so a drag of a row
  /// that moves wins over a press's drag (the 1.x table).
  @protected
  PointerDownEventListener? rowPickUp(int index) =>
      widget.rowReordering == null ? null : (event) => _pickUp(index, event);

  void _pickUp(int index, PointerDownEvent event) {
    if (rowKeysBusy || widget.rowReordering?.onReorder == null) return;
    if (_pickup == MzRowPickup.handle) return;
    final render = renderRowOf(index);
    if (render != null &&
        render.attached &&
        render.hasSize &&
        render.onFillHandle(render.globalToLocal(event.position))) {
      return;
    }
    final slot = rowSlotOf(index);
    if (slot == null || !_canDrag(index)) return;
    final delayed =
        _pickup == MzRowPickup.longPress ||
        (_touchLongPress && !_kMouseDevices.contains(event.kind));
    rowList?.startDragRequest(
      index: slot,
      event: event,
      recognizer: delayed
          ? DelayedMultiDragGestureRecognizer(debugOwner: this)
          : ImmediateMultiDragGestureRecognizer(
              debugOwner: this,
              supportedDevices: _touchLongPress ? _kMouseDevices : null,
            ),
    );
  }

  // ---- Feedback -------------------------------------------------------------

  Widget _feedback(Widget source, int slot, Animation<double> animation) {
    final tokens = MzTableTokens.of(context);
    // A picture of the rows that move, in the overlay: the table's scope
    // goes with it (InheritedTheme.capture's role), so it lays out in the
    // plan and scrolls sideways with its table; screen readers move rows
    // by the rows' own actions. The picture takes no pointer (as
    // `Draggable`'s feedback): the rows under it hover and take the drop.
    Widget child = IgnorePointer(child: ExcludeSemantics(child: source));
    if (rowList?.context case final list?) {
      child = MzTableScope.capture(list, child);
    }
    if (theme.rowDecorationFor(WidgetState.dragged) case final dragged?) {
      child = DecoratedBox(
        decoration: BoxDecoration(
          color: dragged.color,
          gradient: dragged.gradient,
          border: dragged.border,
          borderRadius: dragged.borderRadius,
          backgroundBlendMode: dragged.color != null || dragged.gradient != null
              ? dragged.blendMode
              : null,
        ),
        child: child,
      );
    }
    child = ColoredBox(color: theme.opaqueFill(tokens), child: child);
    final index = rowAtSlot(slot);
    final settings = widget.rowReordering;
    if (index == null || settings == null) return child;
    final group = _isGroup(index) ? _rows.groupAt(index) : null;
    final build = settings.feedbackBuilder;
    if (build == null) {
      final count = group?.count ?? _rowsOf(index).length;
      if (count > 1) {
        child = _withCount(
          child,
          MzTableLocalizations.of(context).formatCount(count),
          tokens,
        );
      }
      return MzProxyDecorators.elevated(child, slot, animation);
    }
    return Builder(
      builder: (ctx) => build(
        ctx,
        MzRowDragDetails(
          index: index,
          indexes: _rowsAtSlots(rowList?.dragIndices ?? [slot]) ?? const [],
          group: group,
          child: child,
          animation: animation,
        ),
      ),
    );
  }

  static Widget _withCount(Widget row, String count, MzTableTokens tokens) =>
      Stack(
        children: [
          row,
          PositionedDirectional(
            top: 0,
            bottom: 0,
            end: 8,
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: ShapeDecoration(
                  color: tokens.colors.primary,
                  shape: const StadiumBorder(),
                ),
                child: Text(
                  count,
                  style: TextStyle(
                    color: tokens.colors.onPrimary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
        ],
      );
}

/// The keys' row move: the focused row moves while it can; else the keys'
/// own action for the intent ([callingAction], Alt+Down's editor) runs.
class _MzMoveRowAction extends Action<MzMoveRowIntent> {
  _MzMoveRowAction(this._session);

  final MzRowReorderSession _session;

  @override
  bool isEnabled(MzMoveRowIntent intent) =>
      _session._keyMove(intent) != null ||
      (callingAction?.isEnabled(intent) ?? false);

  @override
  Object? invoke(MzMoveRowIntent intent) {
    if (_session._keyMove(intent) case (:final drop, :final move)) {
      _session._moveFocused(drop, move);
      return null;
    }
    return callingAction?.invoke(intent);
  }
}
