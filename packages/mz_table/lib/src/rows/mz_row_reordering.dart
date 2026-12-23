/// @docImport 'package:mz_table/src/rows/mz_row_style.dart';
/// @docImport 'package:mz_table/src/selection/mz_table_selection.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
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
import 'package:mz_table/src/scrolling/mz_table_horizontal_scroll.dart';
import 'package:mz_table/src/scrolling/mz_table_scrollbars.dart';
import 'package:mz_table/src/table/mz_screen_pointer.dart';
import 'package:mz_table/src/table/mz_sliver_table.dart';
import 'package:mz_table/src/table/mz_table_scope.dart';
import 'package:mz_table/src/table/mz_table_semantics.dart';
import 'package:mz_table/src/theme/mz_table_theme_data.dart';
import 'package:mz_table/src/theme/mz_table_tokens.dart'
    show MzTableIconRole, MzTableTokens;

// ============================================================================
// Row moves: a row dragged up or down, Alt+Up / Alt+Down / Alt+Home / Alt+End
// on the focused row, and a screen reader's move actions.
// ============================================================================
//
// The drag is managed by mz_slivers' reorder engine (pickup, the gap,
// auto-scroll of the enclosing scroll view, Escape, and semantic move
// actions). The table configures it and turns each drop into an MzRowMove of
// the delegate's rows. The application owns row order and applies moves itself.

/// The pointer gesture that picks up a row for reordering.
///
/// See also:
///
///  * [MzRowReordering.pickup], which configures how pointer drags start.
///  * [MzRowDragHandle], which picks up a row on an immediate drag regardless
///    of the configured pickup mode.
enum MzRowPickup {
  /// A long press anywhere on the row followed by a drag.
  ///
  /// This is the default on touch platforms so vertical swipes continue to
  /// scroll the table.
  longPress,

  /// An immediate drag anywhere on the row without waiting for a long press.
  ///
  /// This is the default for mouse and trackpad pointers on desktop and web
  /// platforms when cell range selection is not active.
  drag,

  /// Only a drag that starts on an [MzRowDragHandle] inside the row.
  ///
  /// When [MzRowReordering.showHandleColumn] is `true`, the table prepends a
  /// leading pinned drag-handle column identified by
  /// [MzRowReordering.handleColumnId].
  handle,
}

/// A non-moving row immediately adjacent to the drop target of an [MzRowMove].
///
/// Exposed through [MzRowMove.before] and [MzRowMove.after] so callers can
/// inspect neighboring data rows, group headers, group footers, or custom rows
/// when deciding whether to accept or how to apply a drop.
@immutable
final class MzRowNeighbour {
  /// Creates an [MzRowNeighbour] describing the row at [index] of [kind].
  const MzRowNeighbour({
    required this.index,
    required this.kind,
    this.key,
    this.group,
  });

  /// The row's index in the [MzTableDelegate] when the move started.
  final int index;

  /// The kind of row represented by this neighbor.
  final MzTableRowKind kind;

  /// The row's key: [MzTableGroup.key] for a group row, or
  /// [MzTableDelegate.rowKey] otherwise (falling back to [index] for data
  /// rows).
  final Object? key;

  /// The [MzTableGroup] associated with a group header or group footer row, or
  /// `null` for other row kinds.
  final MzTableGroup? group;

  /// The nesting depth of [group], or `0` when [group] is `null`.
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

/// A committed row reorder drop describing which rows move and where they land.
///
/// Delivered on [MzRowReorderEnd.move]. All indices refer to the delegate's
/// row layout as it was when the move started.
///
/// See also:
///
///  * [MzRowReorderEnd.applyTo], which applies this move to a flat list of
///    rows.
///  * [MzRowReordering.canDrop], which receives an [MzRowMove] to validate a
///    candidate drop target.
@immutable
final class MzRowMove {
  /// Creates an [MzRowMove] describing the rows at [indexes] moving to
  /// [insertIndex] / [toIndex].
  ///
  /// The table constructs instances automatically during drags and keyboard
  /// moves; callers can also construct instances directly for programmatic
  /// moves or tests.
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

  /// The ascending delegate indices of every moved row.
  ///
  /// For a group drag, this is a contiguous range starting at the group header
  /// row and covering all descendant rows and footers in that group.
  final List<int> indexes;

  /// The keys of the moved data rows in ascending order.
  ///
  /// Each key comes from [MzTableDelegate.rowKey] (falling back to the row
  /// index). For moves created by the table, this iterable reads lazily from
  /// the delegate so dragging large groups does not eagerly materialize keys.
  final Iterable<Object> keys;

  /// The insertion gap index in the pre-removal row order.
  ///
  /// The moved rows land between the rows at `insertIndex - 1` and
  /// `insertIndex`. For a drop onto a group row ([into] is `true`), this is
  /// the gap immediately after that group header row.
  final int insertIndex;

  /// The destination index of the first moved row after removing [indexes]
  /// from the list.
  final int toIndex;

  /// Whether the rows were dropped onto a group header row (into that group)
  /// rather than into a gap between rows.
  ///
  /// Defaults to `false`.
  final bool into;

  /// The innermost [MzTableGroup] of each moved data row before the move, or
  /// `null` for rows outside groups.
  ///
  /// Empty when grouping is not active. For table-created moves, this iterable
  /// is evaluated lazily like [keys].
  final Iterable<MzTableGroup?> fromGroups;

  /// The ancestor chain of groups the moved rows land in, ordered from
  /// outermost to innermost.
  ///
  /// Empty when the destination is outside any group or when grouping is not
  /// active.
  final List<MzTableGroup> toGroupPath;

  /// The dragged [MzTableGroup] when a group header row and its rows are
  /// moved together, or `null` for data or custom row moves.
  final MzTableGroup? group;

  /// The non-moving row immediately before the drop point, or `null` at the
  /// start of the body rows.
  ///
  /// When [into] is `true`, this is the target group header row itself.
  final MzRowNeighbour? before;

  /// The non-moving row immediately after the drop point, or `null` at the
  /// end of the body rows.
  final MzRowNeighbour? after;

  /// The innermost group the moved rows land in, or `null` outside groups.
  MzTableGroup? get toGroup => toGroupPath.isEmpty ? null : toGroupPath.last;

  /// The [MzTableGroup.key] of [toGroup], or `null` when [toGroup] is `null`.
  Object? get toGroupKey => toGroup?.key;

  /// A newly created set of unique group keys from [fromGroups], containing
  /// `null` for any moved row outside a group.
  Set<Object?> get fromGroupKeys => {for (final g in fromGroups) g?.key};

  /// Whether at least one moved row lands in a different group than the one it
  /// started in.
  bool get changesGroup =>
      fromGroups.any((group) => group?.key != toGroup?.key);

  /// Whether a group header row and its contents are being moved.
  bool get isGroupMove => group != null;

  /// The total number of rows in [indexes].
  int get count => indexes.length;

  @override
  String toString() =>
      'MzRowMove(${isGroupMove ? 'group ${group!.key}, ' : ''}'
      'indexes: $indexes, insert: $insertIndex, to: $toIndex'
      '${into ? ', into' : ''}, toGroup: ${toGroup?.key})';
}

/// Base class for lifecycle events reported by [MzRowReordering.onReorder].
///
/// The table emits [MzRowReorderStart] when a pointer drag picks up a row,
/// [MzRowReorderUpdate] whenever the candidate drop position changes, and
/// [MzRowReorderEnd] when the drag drops or is canceled. Keyboard and screen
/// reader moves emit [MzRowReorderEnd] directly.
///
/// Indices reflect the delegate's rows as they were when the move started.
/// The [to] index is already adjusted for removing the moved rows so
/// `rows.insert(to, rows.removeAt(from))` needs no off-by-one adjustment.
@immutable
abstract class MzRowReorderEvent {
  /// Creates an [MzRowReorderEvent] for const subclasses.
  const MzRowReorderEvent({
    required this.rowKey,
    required this.from,
    required this.to,
    this.group,
  });

  /// The key of the picked row from [MzTableDelegate.rowKey], or its delegate
  /// index when no row key is provided.
  final Object rowKey;

  /// The delegate index of the picked row when the move started.
  final int from;

  /// The current post-removal destination index for the picked row.
  final int to;

  /// The innermost [MzTableGroup] at the current position, or `null` outside
  /// groups.
  final MzTableGroup? group;
}

/// Event emitted when a pointer drag picks up a row.
///
/// The [group] field holds the group containing the picked row when the drag
/// begins, and [to] equals [from].
class MzRowReorderStart extends MzRowReorderEvent {
  /// Creates an [MzRowReorderStart] for the row keyed [rowKey] at [from].
  const MzRowReorderStart({
    required super.rowKey,
    required super.from,
    super.group,
  }) : super(to: from);

  @override
  String toString() => 'MzRowReorderStart($rowKey, $from)';
}

/// Event emitted during a drag whenever the candidate drop position changes.
class MzRowReorderUpdate extends MzRowReorderEvent {
  /// Creates an [MzRowReorderUpdate] moving [rowKey] from [from] to [to].
  const MzRowReorderUpdate({
    required super.rowKey,
    required super.from,
    required super.to,
    super.group,
  });

  @override
  String toString() => 'MzRowReorderUpdate($rowKey, $from -> $to)';
}

/// Event emitted when a pointer drag finishes or a keyboard or screen reader
/// row move completes.
///
/// When [move] is non-null, [applyTo] produces the reordered row list. When
/// the drag was dropped back in place, rejected by [MzRowReordering.canDrop],
/// invalidated by underlying row mutations, or canceled (such as with Escape),
/// [move] is `null`.
class MzRowReorderEnd extends MzRowReorderEvent {
  /// Creates an [MzRowReorderEnd] for the row keyed [rowKey].
  const MzRowReorderEnd({
    required super.rowKey,
    required super.from,
    required super.to,
    super.group,
    this.move,
    this.cancelled = false,
  });

  /// The committed [MzRowMove], or `null` if no rows moved.
  final MzRowMove? move;

  /// Whether the drag was canceled (for example via Escape or a canceled
  /// pointer) rather than dropped.
  ///
  /// Defaults to `false`.
  final bool cancelled;

  /// Returns a new list with the moved rows in [rows] relocated according to
  /// [move].
  ///
  /// Returns [rows] unchanged without allocating when [move] is `null`.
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

/// Details passed to [MzRowReordering.feedbackBuilder] while a row drag is in
/// progress.
@immutable
final class MzRowDragDetails {
  /// Creates an [MzRowDragDetails] for the rows at [indexes] picked up via
  /// [index].
  const MzRowDragDetails({
    required this.index,
    required this.indexes,
    required this.child,
    required this.animation,
    this.group,
  });

  /// The delegate index of the primary row picked up by the pointer.
  final int index;

  /// The ascending delegate indices of all rows carried by this drag.
  final List<int> indexes;

  /// The dragged [MzTableGroup] when dragging a group header row, or `null`
  /// otherwise.
  final MzTableGroup? group;

  /// The default rendered representation of the picked row.
  final Widget child;

  /// The lift animation that drives forward on pickup and reverses on drop.
  final Animation<double> animation;
}

/// Configuration for drag, keyboard, and screen reader row reordering in an
/// [MzTable] or [MzSliverTable].
///
/// The application owns the row order, as with [ReorderableList]. Pointer
/// drags emit [MzRowReorderStart], zero or more [MzRowReorderUpdate] events,
/// and a final [MzRowReorderEnd] to [onReorder]; keyboard shortcuts
/// (Alt+Up, Alt+Down, Alt+Home, Alt+End) and screen reader move
/// actions emit [MzRowReorderEnd] directly. When [onReorder] is `null`, the
/// table keeps the reorder wrappers in place without allowing drags.
///
/// With [MzSliverTable.grouping] active, group rows permitted by [canDrag]
/// drag their entire group, and hovering the middle of a group row drops rows
/// into that group when [dropOntoGroups] is `true`.
///
/// Equality compares configuration values and whether [onReorder] is `null`,
/// without comparing callback closures by identity.
///
/// ```dart
/// MzTable.builder(
///   rowCount: tasks.length,
///   rowKey: (index) => tasks[index].id,
///   columns: columns,
///   rowReordering: MzRowReordering(
///     pickup: MzRowPickup.handle,
///     onReorder: (event) {
///       if (event is MzRowReorderEnd && event.move != null) {
///         setState(() => tasks = event.applyTo(tasks));
///       }
///     },
///   ),
/// );
/// ```
///
/// See also:
///
///  * [MzRowDragHandle], which marks a custom widget inside a cell as a drag
///    handle.
///  * [MzRowReorderEvent], the event hierarchy passed to [onReorder].
///  * [MzSliverTable.rowReordering], the table property that accepts this
///    configuration.
@immutable
class MzRowReordering with Diagnosticable {
  /// Creates an [MzRowReordering] configuration for a table.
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

  /// The column identifier of the built-in leading drag-handle column added
  /// when [pickup] resolves to [MzRowPickup.handle] and [showHandleColumn] is
  /// `true`.
  static const Object handleColumnId = '_mzRowDragHandle';

  /// Callback called for each phase of a user-initiated row move.
  ///
  /// Programmatic changes to the row list are not reported. When `null`,
  /// pointer and keyboard reordering are disabled while preserving row state.
  final ValueChanged<MzRowReorderEvent>? onReorder;

  /// The pointer gesture used to start a row drag.
  ///
  /// When `null`, defaults to [MzRowPickup.longPress] on touch platforms
  /// (Android, iOS, Fuchsia), [MzRowPickup.handle] on desktop and web when
  /// cell range selection ([MzTableSelection.range]) is enabled, and
  /// [MzRowPickup.drag] otherwise (with touch pointers on desktop still
  /// requiring a long press so vertical drags scroll). Any [MzRowDragHandle]
  /// inside a cell starts a drag immediately regardless of this setting.
  final MzRowPickup? pickup;

  /// Whether the table automatically prepends its built-in drag-handle column
  /// ([handleColumnId]) when [pickup] resolves to [MzRowPickup.handle].
  ///
  /// Defaults to `true`. Setting this to `false` allows the table's own
  /// columns to place [MzRowDragHandle] widgets manually.
  final bool showHandleColumn;

  /// Predicate that determines whether the row at `index` of `kind` can be
  /// picked up.
  ///
  /// Queried for [MzTableRowKind.row], [MzTableRowKind.group] (which drags the
  /// entire group), and [MzTableRowKind.custom] rows. When `null`, every
  /// enabled data row ([MzRowStyle.enabled]) can be dragged and other row
  /// kinds cannot. Disabled data rows, group footers, and placeholders never
  /// drag.
  final bool Function(int index, MzTableRowKind kind)? canDrag;

  /// Predicate that determines whether a candidate drop described by `move`
  /// is permitted.
  ///
  /// Returning `false` suppresses the drop gap and prevents the drop from
  /// committing. When `null`, all moves satisfying the table's structural
  /// rules are accepted.
  final bool Function(MzRowMove move)? canDrop;

  /// Callback that returns all delegate row indices that move together when
  /// the data row at `index` is picked up (such as a multi-row selection).
  ///
  /// The picked row itself is always included and non-data indices are
  /// filtered out. When `null`, only the picked row moves.
  final List<int> Function(int index)? dragItems;

  /// Builder that creates the floating drag proxy widget from the given
  /// [MzRowDragDetails].
  ///
  /// When `null`, the table renders the picked row with an elevated shadow and
  /// a count badge when dragging multiple rows or a multi-row group.
  final Widget Function(BuildContext context, MzRowDragDetails details)?
  feedbackBuilder;

  /// The indicator painted at the gap between rows during a drag.
  ///
  /// When `null`, the default [MzLineDropIndicator] is painted.
  final MzDropIndicator? dropIndicator;

  /// The indicator painted over a group section when a drag targets that
  /// group.
  ///
  /// When `null`, no group highlight indicator is painted.
  final MzDropIndicator? groupDropIndicator;

  /// Whether hovering over the middle of a group header row drops rows into
  /// that group ([MzRowMove.into]) instead of opening a gap beside it.
  ///
  /// Defaults to `true`. Only takes effect when [MzSliverTable.grouping] is
  /// configured.
  final bool dropOntoGroups;

  /// How the source row slot renders in the table while its floating proxy is
  /// dragged.
  ///
  /// Defaults to [MzDragSourceMode.hidden].
  final MzDragSourceMode sourceMode;

  /// Whether neighboring rows animate aside to open a gap at the target drop
  /// position during a drag.
  ///
  /// Defaults to `true`.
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

/// A widget inside a table cell that starts a row reorder drag immediately on
/// pointer down, similar to [ReorderableDragStartListener].
///
/// Works with mouse, trackpad, and touch pointers regardless of
/// [MzRowReordering.pickup]. Remains inert when row reordering is disabled or
/// when [MzRowReordering.canDrag] rejects the row.
///
/// ```dart
/// MzColumn(
///   id: 'handle',
///   width: const MzColumnWidth.fixed(32.0),
///   cellBuilder: (context, cell) => const MzRowDragHandle(
///     child: Center(child: Text('::')),
///   ),
/// );
/// ```
///
/// See also:
///
///  * [MzRowReordering], which enables row reordering on the table.
///  * [MzRowPickup.handle], which restricts drags to drag handles.
class MzRowDragHandle extends StatelessWidget {
  /// Creates an [MzRowDragHandle] that starts a row drag when [child] is
  /// dragged.
  const MzRowDragHandle({required this.child, super.key, this.cursor});

  /// The widget displayed as the interactive drag handle.
  final Widget child;

  /// The mouse cursor shown while hovering over this handle.
  ///
  /// Defaults to [SystemMouseCursors.grab] when `null`.
  final MouseCursor? cursor;

  @override
  Widget build(BuildContext context) {
    final handle = MzDragHandle(cursor: cursor, child: child);
    final resolver = MzTableSemantics.maybeOf(context);
    if (resolver == null || resolver.isDisabled) return handle;
    final scopeId = MzTableSemantics.scopeIdOf(context);
    return MzSemanticsAnnotation<MzTableSemanticTarget>(
      resolver: resolver,
      baseSignature: scopeId,
      targetBuilder: (renderObject) {
        var p = renderObject.parent;
        while (p != null && p is! RenderMzTableRow) {
          p = p.parent;
        }
        if (p is! RenderMzTableRow) return null;
        return MzTableRowDragHandleTarget(
          scopeId: scopeId,
          rowIndex: p.index,
          rowKey: p.rowKey,
        );
      },
      child: handle,
    );
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(DiagnosticsProperty('cursor', cursor, defaultValue: null));
  }
}

// Default handle column cell showing a grip icon that picks up its row.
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

// Disabled sliver reorder config keeping semantic action structure consistent.
const MzReorderConfig _kNoRowReordering = MzReorderConfig(
  enabled: false,
  onReorder: _noReorder,
  semanticActionsOnChild: true,
  headerDragMovesSection: false,
);

void _noReorder(MzReorderDrop drop) {}

// Leading pinned 32 px drag handle column reused across tables.
const MzColumn _kHandleColumn = MzColumn(
  id: MzRowReordering.handleColumnId,
  width: MzColumnWidth.fixed(32),
  pin: MzColumnPin.leading,
  title: '',
  actions: {},
  cellBuilder: _handleCell,
);

// Pointer kinds that drag whole rows immediately on desktop by default.
const Set<PointerDeviceKind> _kMouseDevices = {
  PointerDeviceKind.mouse,
  PointerDeviceKind.trackpad,
  PointerDeviceKind.unknown,
};

// ---- The session: the State side of a move ---------------------------------

/// State mixin implementing [MzSliverTable.rowReordering] for the table state.
///
/// Provides the sliver reorder configuration, pointer pickup handling, drag
/// handle column injection, keyboard row-move action, and reorder event
/// translation.
@internal
mixin MzRowReorderSession on State<MzSliverTable> {
  /// Returns the sliver list slot index of data row [row], or `null` if the
  /// row is pinned outside the scrollable list.
  @protected
  int? rowSlotOf(int row);

  /// Returns the delegate row index at sliver list slot [slot], or `null` if
  /// the slot does not correspond to a body row.
  @protected
  int? rowAtSlot(int slot);

  /// The underlying [MzSliverState] once mounted, or `null` before layout.
  @protected
  MzSliverState? get rowList;

  /// Returns whether the data row at [index] is enabled according to
  /// [MzRowStyle.enabled].
  @protected
  bool rowEnabledAt(int index);

  /// Resolves the current delegate row index for [at], falling back to a
  /// stand-in row when [standIn] is `true`.
  @protected
  int? rowOf(MzScreenPointer at, {bool standIn = false});

  /// The active [MzCellCursor] for the table.
  @protected
  MzCellCursor get rowCursor;

  /// The active [FocusNode] for the table.
  @protected
  FocusNode get rowFocusNode;

  /// The resolved [MzTableThemeData] for the table.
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

  // Whether grouping is active so group drops and paths apply.
  bool get _sections => widget.grouping != null;

  // ---- The handle column ----------------------------------------------------

  /// Whether the table prepends its built-in drag-handle column.
  @protected
  bool get showsRowHandle =>
      (widget.rowReordering?.showHandleColumn ?? false) &&
      _pickup == MzRowPickup.handle;

  /// Returns [columns] with the built-in drag-handle column prepended when
  /// [showsRowHandle] is `true`.
  @protected
  List<MzColumnNode> withRowHandle(List<MzColumnNode> columns) =>
      showsRowHandle ? [_kHandleColumn, ...columns] : columns;

  // ---- The list's reorder ---------------------------------------------------

  /// The [MzReorderConfig] supplied to the table's sliver list.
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

  // Returns whether drop satisfies structural rules and canDrop.
  bool _accepts(MzReorderDrop drop) => switch (_moveOf(drop)) {
    final move? when drop.intoIndex == null => _allows(move),
    final move? => _isGroup(rowAtSlot(drop.intoIndex!)) && _allows(move),
    null => false,
  };

  MzDropIndicator? _groupIndicator(MzSectionInfo section) =>
      _isGroup(rowAtSlot(section.headerIndex))
      ? widget.rowReordering?.groupDropIndicator
      : null;

  // Returns whether the row at index may be picked up.
  bool _canDrag(int index) {
    final kind = _rows.rowKindAt(index);
    if (kind.isRow && !rowEnabledAt(index)) return false;
    if (widget.rowReordering?.canDrag case final canDrag?) {
      return (kind.isRow || kind.isGroup || kind == .custom) &&
          canDrag(index, kind);
    }
    return kind.isRow;
  }

  // Returns the ascending indices carried by a drag of index.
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

  // Returns the exclusive end index of the group starting at group.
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

  // Binary search for the first index in [from, to) where test is false.
  static int _search(int from, int to, bool Function(int at) test) {
    var (lo, hi) = (from, to);
    while (lo < hi) {
      final mid = (lo + hi) >>> 1;
      test(mid) ? lo = mid + 1 : hi = mid;
    }
    return lo;
  }

  // Counts elements in sorted that are strictly less than value.
  static int _countBelow(List<int> sorted, int value) =>
      _search(0, sorted.length, (i) => sorted[i] < value);

  // Maps ascending sliver slots back to delegate row indices, or null.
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

  // O(1) fingerprint to detect whether underlying rows mutated during a drag.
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

  // Fingerprint captured at pickup to reject drops over mutated delegate rows.
  (int, MzScreenPointer, MzScreenPointer)? _picked;

  Object _keyOf(int index) => _rows.rowKey(index) ?? index;

  // Returns the neighbor descriptor at slot, or null outside body rows.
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

  // Returns the innermost group containing index, or null outside groups.
  MzTableGroup? _groupOf(int index) {
    if (index < 0 || index >= _rows.rowCount) return null;
    final row = _rows.groupRowOf(index);
    return row != null && row >= 0 && row < _rows.rowCount
        ? _rows.groupAt(row)
        : null;
  }

  // Translates a sliver drop into an MzRowMove, or null outside body rows.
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

  // Validates move against table structural rules and MzRowReordering.canDrop.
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
    } else if (widget.grouping != null &&
        move.fromGroups.any((g) => g != null)) {
      // Grouped rows always sit in a group (the group rows are the list's
      // only with grouping: without it they are inert items).
      if (move.toGroup == null) return false;
      // Dropping onto the group the rows are already in changes nothing.
      if (move.into && !move.changesGroup) return false;
    }
    return widget.rowReordering?.canDrop?.call(move) ?? true;
  }

  // ---- The events -----------------------------------------------------------

  // Active move state from start until end.
  ({MzScreenPointer at, bool pointer})? _drag;

  // Returns the group of index when grouping is active, or null.
  MzTableGroup? _groupIn(int index) =>
      widget.grouping == null ? null : _groupOf(index);

  // Records drag start and emits MzRowReorderStart for pointer drags.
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

  // Restores table focus after a committed drop.
  void _dropped(MzReorderDrop drop) {
    if (widget.navigation != null) rowFocusNode.requestFocus();
  }

  // Emits MzRowReorderEnd after drop or cancel, validating against _picked.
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

  bool _checkingDrag = false;

  /// Checks after the current frame whether an active row drag was silently
  /// invalidated by underlying row mutations, emitting [MzRowReorderEnd] with
  /// `move: null` when so.
  @protected
  void reconcileRowDrag() {
    if (_drag == null || _checkingDrag) return;
    _checkingDrag = true;
    final onReorder = widget.rowReordering?.onReorder;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _checkingDrag = false;
      if (!mounted) return;
      final drag = _drag;
      if (drag == null || (rowList?.isDragging ?? false)) return;
      _drag = null;
      _picked = null;
      if (!drag.pointer) return;
      final from = drag.at.row;
      (widget.rowReordering?.onReorder ?? onReorder)?.call(
        MzRowReorderEnd(
          rowKey: drag.at.rowKey ?? from,
          from: from,
          to: from,
          group: from >= 0 && from < _rows.rowCount ? _groupIn(from) : null,
          cancelled: true,
        ),
      );
    });
  }

  // ---- Keys -----------------------------------------------------------------

  /// The [Action] handling keyboard [MzMoveRowIntent] shortcuts on the focused
  /// row.
  @protected
  late final Action<MzMoveRowIntent> moveRowAction = _MzMoveRowAction(this);

  /// Whether a menu holds focus or a cell editor is open, temporarily
  /// suppressing keyboard row reordering.
  @protected
  bool get rowKeysBusy;

  /// Returns the laid-out [RenderMzTableRow] for delegate index [row], or
  /// `null` when not currently laid out.
  @protected
  RenderMzTableRow? renderRowOf(int row);

  // Computes the keyboard move for intent on the focused row, or null.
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

  // Resolved pickup mode combining MzRowReordering.pickup with platform
  // defaults.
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

  // Whether desktop default pickup applies (mouse immediate, touch long-press).
  bool get _touchLongPress =>
      widget.rowReordering?.pickup == null && _pickup == MzRowPickup.drag;

  /// Returns the pointer-down listener for the row at [index] when row
  /// reordering is configured, or `null` otherwise.
  @protected
  PointerDownEventListener? rowPickUp(int index) =>
      widget.rowReordering == null ? null : (event) => _pickUp(index, event);

  void _pickUp(int index, PointerDownEvent event) {
    if (rowKeysBusy || widget.rowReordering?.onReorder == null) return;
    if (_pickup == MzRowPickup.handle) return;
    if ((MzScrollbarHostScope.maybeOf(context)
                ?.hitsScrollbarAt(event.position) ??
            false) ||
        MzTableHorizontalScroll.hitsScrollbarAt(context, event.position)) {
      return;
    }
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

// Moves the focused row when possible; otherwise delegates to callingAction.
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
