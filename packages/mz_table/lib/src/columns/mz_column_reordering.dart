/// @docImport 'package:flutter/material.dart';
/// @docImport 'package:mz_table/src/rows/mz_row_reordering.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_slivers/mz_slivers.dart'
    show MzDragSourceMode, MzDropIndicator;
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/columns/mz_column_hiding.dart';
import 'package:mz_table/src/columns/mz_column_plan.dart';
import 'package:mz_table/src/columns/mz_column_width_solve.dart';
import 'package:mz_table/src/grouping/mz_table_group_panel.dart';
import 'package:mz_table/src/header/mz_header_cell.dart';
import 'package:mz_table/src/header/mz_header_drag.dart';
import 'package:mz_table/src/localizations/mz_table_localizations.dart';
import 'package:mz_table/src/navigation/mz_table_intents.dart';
import 'package:mz_table/src/pinning/mz_table_pinning.dart';
import 'package:mz_table/src/rendering/mz_row_cell.dart';
import 'package:mz_table/src/rows/mz_drag_report.dart';
import 'package:mz_table/src/scrolling/mz_edge_auto_scroller.dart';
import 'package:mz_table/src/table/mz_screen_pointer.dart';
import 'package:mz_table/src/table/mz_sliver_table.dart';
import 'package:mz_table/src/table/mz_table_scope.dart';
import 'package:mz_table/src/theme/mz_table_tokens.dart' show MzTableTokens;

// ============================================================================
// Column moves: a header cell dragged sideways, Ctrl+Shift+Left and Right,
// a screen reader's move actions.
// ============================================================================

/// Rules controlling which columns can exchange positions during a reorder
/// ([MzColumnReordering.behavior]).
enum MzColumnReorderBehavior {
  /// Restricts reordering to columns within the same resolved pin section.
  sameSection,

  /// Restricts reordering to columns sharing both the same immediate parent
  /// [MzColumnGroup] (or both top-level) and the same resolved pin section.
  sameGroup,

  /// Permits reordering across any two reorderable columns, adopting the target
  /// section's [MzColumnPin] when crossing regions (unless the moved column
  /// lacks [MzColumnAction.pin]).
  all,
}

/// Snapshot of a column drag passed to [MzColumnReordering.feedbackBuilder].
@immutable
final class MzColumnDragDetails {
  /// Creates an [MzColumnDragDetails] for a drag of [column] started at index
  /// [from] with laid-out header [size] and default label [child].
  const MzColumnDragDetails({
    required this.column,
    required this.from,
    required this.size,
    required this.child,
  });

  /// The leaf column being dragged.
  final MzColumn column;

  /// The column's zero-based index in declaration leaf order when the drag
  /// began.
  final int from;

  /// The laid-out size of the header cell at pickup.
  final Size size;

  /// The column's pre-resolved default header label widget for overlay display.
  final Widget child;
}

/// Configuration for interactive column reordering on an [MzTable] or
/// [MzSliverTable].
///
/// Supports horizontal header cell dragging (immediately with a mouse, after a
/// long press with touch), keyboard stepping via Ctrl+Shift+Left and
/// Ctrl+Shift+Right on the focused column, and custom accessibility move
/// actions on header cells.
///
/// Following [ReorderableListView] and [MzRowReordering], the application owns
/// the column order. While a drag is active, the table previews the new layout
/// (either displacing neighboring columns when [displaceColumns] is `true` or
/// painting [dropIndicator]) and reports each phase through [onReorder]. The
/// application commits the move by rebuilding with the reordered columns (for
/// example with [MzColumnReorderEnd.applyTo]); unapplied moves revert when the
/// drag ends. Only columns whose [MzColumn.actions] include
/// [MzColumnAction.reorder] participate.
///
/// ```dart
/// MzTable(
///   delegate: delegate,
///   columns: columns,
///   columnReordering: MzColumnReordering(
///     onReorder: (event) {
///       if (event case MzColumnReorderEnd(cancelled: false)) {
///         setState(() {
///           columns = event.applyTo(columns);
///         });
///       }
///     },
///   ),
/// )
/// ```
///
/// See also:
///
///  * [MzSliverTable.columnReordering], where this configuration is supplied.
///  * [MzColumnReorderEvent], the event hierarchy delivered to [onReorder].
///  * [MzColumnAction.reorder], which controls per-column reorder eligibility.
@immutable
class MzColumnReordering with Diagnosticable {
  /// Creates an [MzColumnReordering] configuration reporting events to
  /// [onReorder].
  const MzColumnReordering({
    required this.onReorder,
    this.behavior = MzColumnReorderBehavior.sameSection,
    this.sourceMode = MzDragSourceMode.ghost,
    this.displaceColumns = true,
    this.dropIndicator,
    this.feedbackBuilder,
    this.animationStyle,
  });

  /// Callback called for each phase of a user-initiated column move.
  ///
  /// Pointer drags emit [MzColumnReorderStart], zero or more
  /// [MzColumnReorderUpdate] events as the drop position changes, and a final
  /// [MzColumnReorderEnd]. Keyboard and screen-reader moves emit a single
  /// [MzColumnReorderEnd]. Programmatic column order updates are not reported.
  /// Not compared by [operator ==].
  ///
  /// A drag whose column, reordering or table goes away is reported as a
  /// canceled [MzColumnReorderEnd] after the frame that took it. As with
  /// [Draggable.onDraggableCanceled], the callback may therefore need to check
  /// [State.mounted].
  final ValueChanged<MzColumnReorderEvent> onReorder;

  /// The boundary rule restricting which columns can swap places.
  ///
  /// Defaults to [MzColumnReorderBehavior.sameSection].
  final MzColumnReorderBehavior behavior;

  /// Visual treatment of the dragged column's in-place slot during a drag.
  ///
  /// Defaults to [MzDragSourceMode.ghost] (translucent column over a subtle
  /// tint). Other options are [MzDragSourceMode.hidden] (blank slot) and
  /// [MzDragSourceMode.original] (unchanged appearance).
  final MzDragSourceMode sourceMode;

  /// Whether neighboring columns slide aside to open a gap while dragging.
  ///
  /// When `false`, columns remain stationary and [dropIndicator] (or a default
  /// primary-colored vertical accent line) marks the insertion seam. Defaults
  /// to `true`.
  final bool displaceColumns;

  /// Custom painter for the drop target across the table height during a drag.
  ///
  /// When `null` and [displaceColumns] is `false`, a primary-colored vertical
  /// line marks the insertion seam.
  final MzDropIndicator? dropIndicator;

  /// Builder that constructs a custom lifted drag preview widget from
  /// [MzColumnDragDetails].
  ///
  /// When `null`, displays an elevated rounded copy of the dragged header cell.
  /// Not compared by [operator ==].
  final Widget Function(BuildContext context, MzColumnDragDetails details)?
  feedbackBuilder;

  /// Duration and curve override for the neighbor column slide animation.
  ///
  /// Supplying [AnimationStyle.noAnimation] disables slide animation. When
  /// `null`, uses the table's motion tokens.
  final AnimationStyle? animationStyle;

  Object get _fields =>
      (behavior, sourceMode, displaceColumns, dropIndicator, animationStyle);

  // Only visual/behavior config counts: onReorder/feedbackBuilder are read
  // when a drag starts or updates.
  @override
  bool operator ==(Object other) =>
      other is MzColumnReordering && other._fields == _fields;

  @override
  int get hashCode => _fields.hashCode;

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(
        EnumProperty(
          'behavior',
          behavior,
          defaultValue: MzColumnReorderBehavior.sameSection,
        ),
      )
      ..add(
        EnumProperty(
          'sourceMode',
          sourceMode,
          defaultValue: MzDragSourceMode.ghost,
        ),
      )
      ..add(
        FlagProperty(
          'displaceColumns',
          value: displaceColumns,
          ifFalse: 'columns stay put',
        ),
      )
      ..add(
        DiagnosticsProperty('dropIndicator', dropIndicator, defaultValue: null),
      )
      ..add(
        ObjectFlagProperty<Function>.has('feedbackBuilder', feedbackBuilder),
      )
      ..add(
        DiagnosticsProperty(
          'animationStyle',
          animationStyle,
          defaultValue: null,
        ),
      );
  }
}

/// Base class for lifecycle events reported to [MzColumnReordering.onReorder].
///
/// Built-in subclasses are [MzColumnReorderStart], [MzColumnReorderUpdate],
/// and [MzColumnReorderEnd]. Intentionally open (not `sealed`) so applications
/// can define custom subclasses.
///
/// Indices ([from] and [to]) are zero-based positions in the full list of leaf
/// columns (including hidden columns); [to] is the column's resulting index
/// after the move.
@immutable
abstract class MzColumnReorderEvent {
  /// Creates an [MzColumnReorderEvent] for [columnId] moving from [from] to
  /// [to] in region [pin].
  const MzColumnReorderEvent({
    required this.columnId,
    required this.from,
    required this.to,
    required this.pin,
  });

  /// The identifier of the column being moved.
  final Object columnId;

  /// The zero-based leaf index of the column when the move began.
  final int from;

  /// The zero-based leaf index of the column at the current or final drop
  /// position.
  final int to;

  /// The [MzColumnPin] of the region the column occupies at [to].
  final MzColumnPin pin;
}

/// Event emitted when the user begins dragging a column header to reorder it.
class MzColumnReorderStart extends MzColumnReorderEvent {
  /// Creates an [MzColumnReorderStart] event with [to] initialized to [from].
  const MzColumnReorderStart({
    required super.columnId,
    required super.from,
    required super.pin,
  }) : super(to: from);

  @override
  String toString() => 'MzColumnReorderStart($columnId, $from)';
}

/// Event emitted each time a dragged column enters a new drop position.
class MzColumnReorderUpdate extends MzColumnReorderEvent {
  /// Creates an [MzColumnReorderUpdate] event.
  const MzColumnReorderUpdate({
    required super.columnId,
    required super.from,
    required super.to,
    required super.pin,
  });

  @override
  String toString() => 'MzColumnReorderUpdate($columnId, $from -> $to)';
}

/// Event emitted when a column move finishes, either at drag drop/cancellation
/// or as the sole event for a keyboard or screen-reader move.
class MzColumnReorderEnd extends MzColumnReorderEvent {
  /// Creates an [MzColumnReorderEnd] event with the resulting leaf [order].
  const MzColumnReorderEnd({
    required super.columnId,
    required super.from,
    required super.to,
    required super.pin,
    required this.order,
    this.cancelled = false,
  });

  /// Unmodifiable list of all leaf column ids (including hidden columns) in the
  /// resulting order.
  final List<Object> order;

  /// Whether the reorder drag was canceled (for example, pointer cancellation,
  /// Escape key press, dropping outside the table, or releasing without moving)
  /// rather than committed.
  ///
  /// Defaults to `false`.
  final bool cancelled;

  /// Returns a new column tree with leaves arranged in [order] and the moved
  /// column assigned [pin].
  ///
  /// This is a pure transformation that preserves [MzColumnGroup] metadata;
  /// if a group's leaves are split into non-contiguous runs, each run is
  /// wrapped in a copy of the group.
  List<MzColumnNode> applyTo(List<MzColumnNode> columns) => mzOrderLeaves(
    mzMapLeaves(
      columns,
      (c) => c.id == columnId && c.pin != pin ? c.copyWith(pin: pin) : c,
    ),
    order,
  );

  @override
  String toString() =>
      'MzColumnReorderEnd($columnId, $from -> $to'
      '${cancelled ? ', cancelled' : ''})';
}

// ---- The move, pure functions of the plan ---------------------------------

/// Returns whether [anchor] may move to [target]'s position under [behavior]
/// for [solution].
@internal
bool mzCanReorder(
  MzColumnPlan plan,
  MzColumnSolution solution,
  MzColumn anchor,
  MzColumn target,
  MzColumnReorderBehavior behavior,
) {
  if (anchor.id == target.id ||
      !anchor.can(.reorder) ||
      !target.can(.reorder)) {
    return false;
  }
  final sameRegion =
      solution.regionOf(anchor.id) == solution.regionOf(target.id);
  return switch (behavior) {
    // A column that is not pinnable keeps its section.
    .all => anchor.can(.pin) || sameRegion,
    .sameSection => sameRegion,
    .sameGroup =>
      plan.parentGroups[anchor.id] == plan.parentGroups[target.id] &&
          sameRegion,
  };
}

/// Returns all leaf column ids of [plan] (including hidden columns) in
/// declaration order.
@internal
List<Object> mzLeafOrder(MzColumnPlan plan) => [
  for (final c in plan.allLeaves) c.id,
];

/// Returns a copy of [order] with [id] moved immediately before [before] or
/// immediately after [after].
@internal
List<Object> mzMovedOrder(
  List<Object> order,
  Object id, {
  Object? before,
  Object? after,
}) {
  final out = [...order]..remove(id);
  final anchor = out.indexOf(before ?? after!);
  if (anchor < 0) return [...order];
  return out..insert(before != null ? anchor : anchor + 1, id);
}

// Leaves of the outermost column group containing target that does not contain
// dragged, or null if target is not inside such a foreign group.
List<MzColumn>? _foreignGroupLeaves(
  MzColumnPlan plan,
  MzColumn dragged,
  MzColumn target,
) {
  List<MzColumn>? findForeign(List<MzColumnNode> nodes) {
    for (final n in nodes) {
      if (n case MzColumnGroup(:final children)) {
        final leaves = mzLeavesOf(children);
        if (!leaves.any((c) => c.id == target.id)) continue;
        return leaves.any((c) => c.id == dragged.id)
            ? findForeign(children)
            : leaves;
      }
    }
    return null;
  }

  return findForeign(plan.columns);
}

// Edge leaf id to insert before or after when moving dragged past target so
// foreign groups are never split across hidden or collapsed leaves.
Object _groupEdgeId(
  MzColumnPlan plan,
  MzColumn dragged,
  MzColumn target, {
  required bool after,
}) {
  final leaves = _foreignGroupLeaves(plan, dragged, target);
  if (leaves == null || leaves.isEmpty) return target.id;
  return after ? leaves.last.id : leaves.first.id;
}

// Visible edge leaf id of target's outermost foreign group (falling back to
// target.id), used as the visual anchor for the drop indicator.
Object _visibleGroupAnchorId(
  MzColumnPlan plan,
  MzColumn dragged,
  MzColumn target,
  Set<Object> shownIds, {
  required bool after,
}) {
  final leaves = _foreignGroupLeaves(plan, dragged, target);
  if (leaves == null || leaves.isEmpty) return target.id;
  final visible = [
    for (final c in leaves)
      if (shownIds.contains(c.id)) c.id,
  ];
  if (visible.isEmpty) return target.id;
  return after ? visible.last : visible.first;
}

/// Computes the `(order, pin)` drop destination for [dragged] after moving
/// [travel] logical pixels along the header row, or `null` if it stays in
/// place.
@internal
(List<Object>, MzColumnPin)? mzDropAt(
  MzColumnPlan plan,
  MzColumnSolution solution,
  List<MzColumn> shown,
  MzColumn dragged,
  double travel,
  MzColumnReorderBehavior behavior, {
  double scroll = 0,
  double leadingScrollAreaScroll = 0,
  double trailingScrollAreaScroll = 0,
}) => switch (_computeDrop(
  plan,
  solution,
  shown,
  dragged,
  travel,
  behavior,
  scroll: scroll,
  leadingScrollAreaScroll: leadingScrollAreaScroll,
  trailingScrollAreaScroll: trailingScrollAreaScroll,
)) {
  final d? => (d.$1, d.$2),
  null => null,
};

(List<Object>, MzColumnPin, Object, bool)? _computeDrop(
  MzColumnPlan plan,
  MzColumnSolution solution,
  List<MzColumn> shown,
  MzColumn dragged,
  double travel,
  MzColumnReorderBehavior behavior, {
  double scroll = 0,
  double leadingScrollAreaScroll = 0,
  double trailingScrollAreaScroll = 0,
}) {
  (double, double)? spanOf(Object id) => solution.shownSpanOf(
    id,
    scroll: scroll,
    leadingScrollAreaScroll: leadingScrollAreaScroll,
    trailingScrollAreaScroll: trailingScrollAreaScroll,
  );
  final own = spanOf(dragged.id);
  if (own == null) return null;
  final x = own.$1 + travel;
  final draggedWidth = solution.widthById[dragged.id] ?? 0;
  final region = solution.regionOf(dragged.id);
  final bodyStart = solution.leadingPinnedWidth;
  final bodyEnd = solution.viewportWidth - solution.trailingPinnedWidth;
  final (stuckLead, stuckTrail) = solution.stuckWidths(scroll);
  final plainStart = bodyStart + stuckLead;
  final plainEnd = bodyEnd - stuckTrail;
  MzColumn? before;
  MzColumn? last;
  for (final c in shown) {
    if (!mzCanReorder(plan, solution, dragged, c, behavior)) continue;
    final raw = spanOf(c.id);
    if (raw == null) continue;
    var (left, right) = raw;
    final cPin = solution.pinById[c.id];
    if (cPin == .none || cPin != .leading && cPin != .trailing) {
      left = math.max(left, cPin == .none ? plainStart : bodyStart);
      right = math.min(right, cPin == .none ? plainEnd : bodyEnd);
      if (right - left <= kMzEdgeTolerance) continue;
    }
    final mid = (left + right) / 2;
    // A column after it on screen is passed by the dragged column's end
    // edge (in its own region, laid out without it, as by its start).
    if ((left >= own.$2 ? x + draggedWidth : x) < mid) {
      before = c;
      break;
    }
    last = c;
  }
  final at = shown.indexWhere((c) => c.id == dragged.id);
  if ((last == null || shown.indexOf(last) < at) &&
      (before == null || shown.indexOf(before) > at)) {
    return null;
  }
  final towardsEnd = last != null && shown.indexOf(last) > at;
  final neighbour = towardsEnd ? last : before ?? last;
  if (neighbour == null) return null;
  final after = towardsEnd || before == null;
  final target = after ? last! : before;
  final edgeId = _groupEdgeId(plan, dragged, target, after: after);
  final anchorId = _visibleGroupAnchorId(plan, dragged, target, {
    for (final c in shown) c.id,
  }, after: after);
  final baseOrder = mzLeafOrder(plan);
  final order = mzMovedOrder(
    baseOrder,
    dragged.id,
    before: after ? null : edgeId,
    after: after ? edgeId : null,
  );
  final neighbourRegion = solution.regionOf(neighbour.id);
  final pin = neighbourRegion == region ? dragged.pin : neighbourRegion;
  if (listEquals(order, baseOrder) && pin == dragged.pin) return null;
  return (order, pin, anchorId, after);
}

/// Computes the `(order, pin)` produced by stepping [column] one reorderable
/// position toward the start (when [towardsStart] is `true`) or end, or `null`
/// if no valid swap target exists.
@internal
(List<Object>, MzColumnPin)? mzStepped(
  MzColumnPlan plan,
  MzColumnSolution solution,
  List<MzColumn> shown,
  MzColumn column,
  MzColumnReorderBehavior behavior, {
  required bool towardsStart,
}) {
  final at = shown.indexWhere((c) => c.id == column.id);
  if (at < 0) return null;
  final step = towardsStart ? -1 : 1;
  for (var i = at + step; i >= 0 && i < shown.length; i += step) {
    final target = shown[i];
    if (!mzCanReorder(plan, solution, column, target, behavior)) continue;
    final edge = _groupEdgeId(plan, column, target, after: !towardsStart);
    final order = mzMovedOrder(
      mzLeafOrder(plan),
      column.id,
      before: towardsStart ? edge : null,
      after: towardsStart ? null : edge,
    );
    final targetRegion = solution.regionOf(target.id);
    final pin = targetRegion == solution.regionOf(column.id)
        ? column.pin
        : targetRegion;
    return (order, pin);
  }
  return null;
}

// ---- The session: the State side of a move ---------------------------------

/// State mixin on [MzSliverTable] that manages column reorder drags, keyboard
/// stepping, screen-reader move actions, and neighbor slide animations.
@internal
mixin MzColumnMoveSession on MzColumnStripSession, TickerProvider {
  /// The table's column reordering configuration
  /// ([MzSliverTable.columnReordering]), or `null` when disabled.
  MzColumnReordering? get columnReordering => widget.columnReordering;

  /// The table's horizontal scroll offset sources.
  @protected
  MzTableHorizontalOffsets get horizontalOffsets;

  /// The column id currently holding the keyboard cursor, or `null`.
  @protected
  Object? get cursorColumn;

  /// The horizontal [ScrollPosition] of the table body.
  @protected
  ScrollPosition get horizontalPosition;

  /// The visible global rectangle of the scrolling body region, or `null`
  /// before initial layout.
  @protected
  Rect? get bodyViewport;

  /// The visible global rectangle of the table, or `null` before initial
  /// layout.
  @protected
  Rect? get tableViewport;

  // Active drag pointer, hold pointer, drag handle, origin, starting scroll,
  // and latest global pointer position.
  MzScreenPointer? _moving;
  MzDragReport<MzColumnReorderEvent>? _moveReport;
  MzScreenPointer? _heldMove;
  Drag? _moveDrag;
  Offset? _moveOrigin;
  double _moveScroll = 0;
  Offset? _movePointer;

  // Edge auto-scroller that scrolls body columns while dragging near an edge.
  late final MzEdgeAutoScroller _moveScroller = MzEdgeAutoScroller(
    position: () => horizontalPosition,
    viewport: () => bodyViewport,
    onScrolled: () {
      if (mounted && _movePointer != null) _moveOver(_movePointer!);
    },
  );

  // Slide animation controller and curve created lazily when reordering is
  // enabled, disposed in dispose().
  AnimationController? _slide;
  CurvedAnimation? _slideCurve;

  /// Curved progress animation driving displaced neighbor column slides, or
  /// `null` until column reordering is enabled.
  @protected
  CurvedAnimation? get columnSlide => _slideCurve;

  void _makeSlide() {
    if (columnReordering == null || _slideCurve != null) return;
    _slideCurve = CurvedAnimation(
      parent: _slide = AnimationController(vsync: this),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  void initState() {
    super.initState();
    _makeSlide();
  }

  @override
  void didUpdateWidget(MzSliverTable oldWidget) {
    super.didUpdateWidget(oldWidget);
    _makeSlide();
    reconcileMove();
  }

  /// Cancels an active column reorder drag if `columnReordering` was removed
  /// or the dragged column is no longer shown in [columnPlan] (removed,
  /// hidden, or collapsed inside a column group) or no longer reorderable.
  @internal
  void reconcileMove() {
    if (_moving?.column case final id?) {
      final col = columnPlan.withoutPreview.leavesById[id];
      if (columnReordering == null || col == null || !col.can(.reorder)) {
        cancelMove();
      }
    }
  }

  /// Cancels an active column reorder drag as the table builds (when
  /// `columnReordering` is removed or the dragged column disappears mid-drag);
  /// its [MzDragReport] tells the app once the frame is over.
  void cancelMove() {
    _dropMove();
    columnPreview.value = null;
  }

  // Forgets the drag: what its pointer still does moves no column.
  void _dropMove() {
    _moveScroller.stopAutoScroll();
    final drag = _moveDrag;
    _moving = _heldMove = null;
    _moveDrag = null;
    _movePointer = _moveOrigin = null;
    _moveCancelled = false;
    drag?.cancel();
  }

  @override
  void dispose() {
    _dropMove();
    _slideCurve?.dispose();
    _slide?.dispose();
    super.dispose();
  }

  // Updates the drag preview to next and animates displaced columns from their
  // current positions, excluding the dragged column id.
  void _showMove(MzColumnPreview? next, Object id, double width) {
    final from = _shownStarts(width);
    columnPreview.value = next;
    _slideFrom(from, columnPlan.solve(width), next, except: id);
  }

  // Current committed column and its leaf index for the active drag, or null.
  (MzColumn, int)? get _moved {
    final (plan, id) = (columnPlan.withoutPreview, _moving?.column);
    return switch (id == null ? null : plan.columnById(id)) {
      final column? => (column, mzLeafOrder(plan).indexOf(column.id)),
      null => null,
    };
  }

  // Captures each shown column's current logical start and active slide offset.
  Map<Object, (double?, double)> _shownStarts(double width) {
    final plan = columnPlan;
    final solution = plan.solve(width);
    return {
      for (final c in plan.displayLeavesAt(width))
        c.id: (_startOf(solution, c.id), plan.slideOf(c.id)),
    };
  }

  // Starts a slide animation from previous starts to after's layout positions.
  void _slideFrom(
    Map<Object, (double?, double)> from,
    MzColumnSolution after,
    MzColumnPreview? next, {
    Object? except,
  }) {
    final rtl = Directionality.of(context) == .rtl;
    final slide = <Object, double>{};
    for (final MapEntry(key: id, value: (start, shift)) in from.entries) {
      final now = _startOf(after, id);
      if (id == except || start == null || now == null) continue;
      final dx = (rtl ? now - start : start - now) + shift;
      if (dx.abs() > kMzEdgeTolerance) slide[id] = dx;
    }
    final curve = columnSlide;
    if (slide.isEmpty || curve == null) return;
    final motion = MzTableTokens.of(context).motion;
    final anim = columnReordering?.animationStyle;
    final duration = anim?.duration ?? motion.medium;
    if (duration <= Duration.zero) return;
    columnPreview.value = (next ?? const MzColumnPreview()).withSlide(slide);
    curve.curve = anim?.curve ?? motion.curve;
    _slide!
      ..duration = duration
      ..forward(from: 0);
  }

  // Logical start offset of column id in solution at current scroll offsets.
  double? _startOf(MzColumnSolution solution, Object id) {
    final offsets = horizontalOffsets;
    return solution
        .shownSpanOf(
          id,
          scroll: mzPixelsOf(offsets.body),
          leadingScrollAreaScroll: mzPixelsOf(offsets.leading),
          trailingScrollAreaScroll: mzPixelsOf(offsets.trailing),
        )
        ?.$1;
  }

  /// Returns whether [column]'s header cell participates in column reordering.
  @protected
  bool movesColumn(MzColumn column) =>
      columnReordering != null && column.can(.reorder);

  /// Builds custom accessibility move actions ("Move left" / "Move right") for
  /// [column], or returns `null` when [column] cannot reorder.
  @protected
  Map<CustomSemanticsAction, VoidCallback>? columnMoveActions(
    BuildContext context,
    MzColumn column,
  ) {
    if (!movesColumn(column)) return null;
    final localizations = MzTableLocalizations.of(context);
    // Only the moves there are, as `ReorderableListView` offers no "move
    // up" on its first item.
    return {
      if (_canStep(column, left: true))
        CustomSemanticsAction(label: localizations.moveColumnLeft): () =>
            _moveByStep(column.id, left: true),
      if (_canStep(column, left: false))
        CustomSemanticsAction(label: localizations.moveColumnRight): () =>
            _moveByStep(column.id, left: false),
    };
  }

  // Returns whether column can step one slot left (true before first layout).
  bool _canStep(MzColumn column, {required bool left}) {
    final width = columnsWidth;
    return width == null || _stepOf(column, left: left, width: width) != null;
  }

  (List<Object>, MzColumnPin)? _stepOf(
    MzColumn column, {
    required bool left,
    required double width,
  }) {
    final plan = columnPlan;
    return mzStepped(
      plan,
      plan.solve(width),
      plan.displayLeavesAt(width),
      column,
      columnReordering!.behavior,
      towardsStart: left != (Directionality.of(context) == .rtl),
    );
  }

  /// Wraps [column]'s header [cell] with immediate (mouse) and delayed (touch)
  /// drag sources for column reordering or group-panel dragging.
  @protected
  Widget columnMoveSources(
    MzColumn column,
    Widget cell, {
    bool moves = true,
  }) => Builder(
    // No LayoutBuilder: the cell builds again on every table build, and a
    // LayoutBuilder would lay out again each time. The copy takes the
    // cell's size as the drag starts, as `ReorderableList` takes its
    // item's size at the drag's start.
    builder: (context) {
      var lifted = Size.zero;
      final reordering = columnReordering;
      final mode = reordering?.sourceMode ?? MzDragSourceMode.ghost;
      final defaultLabel = MzHeaderLabel.resolve(context, column);
      final fromIndex = mzLeafOrder(columnPlan.withoutPreview)
          .indexOf(column.id);
      final feedback = moves
          ? _MzLiftedCell(
              template: MzHeaderDragFeedback.of(
                context,
                width: 0,
                height: 0,
                child: defaultLabel,
              ),
              size: () => lifted,
              column: column,
              from: fromIndex,
              feedbackBuilder: reordering?.feedbackBuilder,
            )
          : MzGroupChip.feedback(context, column);
      final whenDragging = switch (moves ? mode : MzDragSourceMode.hidden) {
        MzDragSourceMode.hidden => const SizedBox.shrink(),
        MzDragSourceMode.ghost => Opacity(opacity: 0.35, child: cell),
        MzDragSourceMode.original => cell,
      };
      Widget source(Widget child, {required bool delayed}) => MzHeaderDraggable(
        data: column.id,
        delayed: delayed,
        feedback: feedback,
        canStart: () => !isResizingColumn && !isMovingColumn,
        onDragStarted: () {
          final theme = MzTableScope.eventOf(context).theme;
          final pad =
              mzHeaderStyleOf(
                column,
                theme,
              )?.padding?.resolve(Directionality.of(context)) ??
              .zero;
          final raw = context.size ?? .zero;
          lifted = Size(raw.width + pad.horizontal, raw.height + pad.vertical);
          _moveStart(column.id, moves: moves, delayed: delayed);
        },
        onDragUpdate: (details) => _moveDragged(details.globalPosition),
        onDragHandle: (drag) => _moveDrag = drag,
        onCancel: _moveCancel,
        onPickedUp: (position) => _moveOrigin = position,
        // A hold let go where it began opens the menu: a finger's or a
        // stylus's only (the delayed source), never a mouse's.
        onDragEnd: (details) => _moveEnd(details, hold: delayed),
        // A source the header no longer builds (its column gone, or the
        // cell built again) has no onDragEnd: Draggable still tells these
        // two as its pointer lets go, so the drag ends with its pointer,
        // as the 1.x table's did.
        onDraggableCanceled: (velocity, offset) => _moveGone(column.id, offset),
        onDragCompleted: () => _moveGone(column.id, .zero),
        childWhenDragging: whenDragging,
        anchorAtGrab: !moves,
        child: child,
      );
      return source(source(cell, delayed: true), delayed: false);
    },
  );

  /// Keyboard action handling [MzMoveColumnIntent] on the cursor column.
  @protected
  late final Action<MzMoveColumnIntent> moveColumnAction =
      MzColumnKeyAction<MzMoveColumnIntent>(
        () => columnReordering != null,
        (intent, id) => _moveByStep(id, left: intent.left),
        () => cursorColumn,
      );

  // Updates the drop target while the drag pointer moves at global position.
  void _moveDragged(Offset position) {
    _movePointer = position;
    if (tableViewport?.contains(position) ?? false) {
      _moveOver(position);
    } else {
      _moveLeft();
    }
  }

  /// Opens the column menu for column [id] at global [position].
  @protected
  void openColumnMenu(Object id, Offset position);

  bool _moveCancelled = false;

  void _moveCancel() {
    if (!mounted || _moving == null) return;
    _moveCancelled = true;
    _moveLeft();
  }

  @override
  bool get isMovingColumn => _moving != null;

  /// Cancels an active column reorder drag (for example on Escape) and returns
  /// whether a drag was active.
  bool cancelMoveByKey() {
    if (_moving == null) return false;
    final drag = _moveDrag;
    _moveDrag = null;
    drag == null ? _moveCancel() : drag.cancel();
    // A source the header no longer builds hears no end of its drag.
    if (_moving != null) {
      _moveEnd(DraggableDetails(velocity: .zero, offset: .zero), hold: false);
    }
    return true;
  }

  void _moveStart(Object id, {required bool moves, required bool delayed}) {
    if (isResizingColumn || isMovingColumn) return;
    _moveCancelled = false;
    _moveOrigin = _movePointer = null;
    _heldMove = delayed ? MzScreenPointer.header(id) : null;
    final reordering = columnReordering;
    if (!moves || reordering == null) return;
    final plan = columnPlan.withoutPreview;
    final column = plan.leavesById[id];
    if (column == null || !movesColumn(column)) return;
    _moving = MzScreenPointer.header(id);
    final from = mzLeafOrder(plan).indexOf(id);
    _moveReport = MzDragReport(
      callback: () => columnReordering?.onReorder,
      gone: () {
        if (isMovingColumn) return null;
        final plan = columnPlan.withoutPreview;
        return MzColumnReorderEnd(
          columnId: id,
          from: from,
          to: from,
          pin: (plan.columnById(id) ?? column).pin,
          order: List.unmodifiable(mzLeafOrder(plan)),
          cancelled: true,
        );
      },
    );
    _moveScroll = mzPixelsOf(horizontalPosition);
    columnPreview.value = MzColumnPreview(draggedId: id);
    reordering.onReorder(
      MzColumnReorderStart(columnId: id, from: from, pin: column.pin),
    );
  }

  // Computes and previews the drop slot while the pointer is over the table.
  void _moveOver(Offset position) {
    final (moved, reordering, width) = (_moved, columnReordering, columnsWidth);
    if (_moving == null || reordering == null) return;
    if (moved == null ||
        !columnPlan.withoutPreview.leavesById.containsKey(moved.$1.id) ||
        !movesColumn(moved.$1)) {
      return _moveLeft();
    }
    if (width == null) return;
    final (column, from) = moved;
    final origin = _moveOrigin ??= position;
    _movePointer = position;
    final rtl = Directionality.of(context) == .rtl;
    // Laid out in the app's order: the drop place does not depend on the
    // place the preview shows.
    final plan = columnPlan.withoutPreview;
    final shown = columnPreview.value;
    final solution = plan.solve(width);
    // The dragged copy's box, held at its middle under the pointer,
    // reaches the edge, as `SliverReorderableList` auto-scrolls by its
    // dragged item's rect (the 1.x table's zone reached as far). A finger at
    // rest jitters: the edge scrolls only once the pointer is past the
    // touch slop of where it picked the column up, so a hold stays a hold.
    if ((position - origin).distance >= kTouchSlop) {
      const reach = 2 * kMzEdgeAutoScrollReach;
      _moveScroller.startAutoScrollIfNecessary(
        Rect.fromCenter(
          center: position,
          width: math.max(solution.widthById[column.id] ?? 0, reach),
          height: reach,
        ),
      );
    }
    final offsets = horizontalOffsets;
    // The dragged column stays under the pointer: compensate by the exact
    // on-screen shift its original slot took as the body scrolled (0 for fixed
    // pins or a scrolled-past pin clamped at the edge).
    final bodyScroll = mzPixelsOf(offsets.body);
    final leadScroll = mzPixelsOf(offsets.leading);
    final trailScroll = mzPixelsOf(offsets.trailing);
    (double, double)? spanAt(double scroll) => solution.shownSpanOf(
      column.id,
      scroll: scroll,
      leadingScrollAreaScroll: leadScroll,
      trailingScrollAreaScroll: trailScroll,
    );
    final scrolled = switch ((spanAt(_moveScroll), spanAt(bodyScroll))) {
      ((final a, _), (final b, _)) => a - b,
      _ => 0.0,
    };
    final travel = (position.dx - origin.dx) * (rtl ? -1 : 1) + scrolled;
    final drop = _computeDrop(
      plan,
      solution,
      plan.displayLeavesAt(width),
      column,
      travel,
      reordering.behavior,
      scroll: bodyScroll,
      leadingScrollAreaScroll: leadScroll,
      trailingScrollAreaScroll: trailScroll,
    );
    final dropTarget = drop == null
        ? null
        : (columnId: drop.$3, after: drop.$4, pin: drop.$2);
    if (!reordering.displaceColumns) {
      if (dropTarget == shown?.dropTarget) return;
      columnPreview.value = MzColumnPreview(
        draggedId: column.id,
        dropTarget: dropTarget,
      );
      final order = drop?.$1 ?? mzLeafOrder(plan);
      reordering.onReorder(
        MzColumnReorderUpdate(
          columnId: column.id,
          from: from,
          to: order.indexOf(column.id),
          pin: dropTarget?.pin ?? column.pin,
        ),
      );
      return;
    }
    final next = drop == null
        ? MzColumnPreview(draggedId: column.id)
        : MzColumnPreview(
            order: drop.$1,
            pins: drop.$2 == column.pin ? const {} : {column.id: drop.$2},
            draggedId: column.id,
            dropTarget: dropTarget,
          );
    if (listEquals(next.order, shown?.order) &&
        mapEquals(next.pins, shown?.pins ?? const {}) &&
        next.dropTarget == shown?.dropTarget) {
      return;
    }
    _showMove(next, column.id, width);
    final order = next.order ?? mzLeafOrder(plan);
    reordering.onReorder(
      MzColumnReorderUpdate(
        columnId: column.id,
        from: from,
        to: order.indexOf(column.id),
        pin: drop?.$2 ?? column.pin,
      ),
    );
  }

  // Resets the preview to its pickup slot when the pointer leaves the table.
  void _moveLeft() {
    _moveScroller.stopAutoScroll();
    final (id, width) = (_moving?.column, columnsWidth);
    final current = columnPreview.value;
    if (id == null || (current?.order == null && current?.dropTarget == null)) {
      return;
    }
    final rest = MzColumnPreview(draggedId: id);
    if (width == null || current?.order == null) {
      columnPreview.value = rest;
    } else {
      _showMove(rest, id, width);
    }
  }

  // Finishes a drag whose source widget unmounted before onDragEnd fired.
  void _moveGone(Object id, Offset offset) {
    if (!mounted || _moving?.column != id) return;
    _moveEnd(DraggableDetails(velocity: .zero, offset: offset), hold: false);
  }

  void _moveEnd(DraggableDetails details, {required bool hold}) {
    _moveDrag = null;
    if (!mounted || (_moving == null && _heldMove == null)) return;
    final (moved, id) = (_moved, _moving?.column);
    final heldId = _heldMove?.column;
    _moving = _heldMove = null;
    final origin = _moveOrigin;
    final lastPointer = _movePointer;
    _movePointer = null;
    final cancelled = _moveCancelled;
    _moveCancelled = false;
    final preview = columnPreview.value;
    final shown = id == null || moved == null || preview?.order == null
        ? null
        : preview;
    final pendingDrop = id == null || moved == null || shown != null
        ? null
        : preview?.dropTarget;
    final plan = columnPlan.withoutPreview;
    final targetCol = pendingDrop == null
        ? null
        : plan.columnById(pendingDrop.columnId);
    final validPending = pendingDrop != null && targetCol != null;
    final hasMove = shown != null || validPending;
    final endOffset = lastPointer ?? (id == null ? origin : details.offset);
    final held =
        !cancelled &&
        hold &&
        !hasMove &&
        (origin == null ||
            endOffset == null ||
            (endOffset - origin).distance < kTouchSlop);
    if (id != null) {
      _moveScroller.stopAutoScroll();
      final List<Object> order;
      if (shown != null) {
        final live = mzLeafOrder(plan);
        final liveSet = live.toSet();
        order = [
          for (final cid in shown.order!)
            if (liveSet.remove(cid)) cid,
          ...liveSet,
        ];
      } else if (!validPending) {
        order = mzLeafOrder(plan);
      } else {
        final edgeId = _groupEdgeId(
          plan,
          moved!.$1,
          targetCol,
          after: pendingDrop.after,
        );
        order = mzMovedOrder(
          mzLeafOrder(plan),
          id,
          before: pendingDrop.after ? null : edgeId,
          after: pendingDrop.after ? edgeId : null,
        );
      }
      // Clear preview before external callback so synchronous unmount cannot
      // write to a disposed ValueNotifier.
      columnPreview.value = null;
      _moveReport?.send(
        MzColumnReorderEnd(
          columnId: id,
          from: moved?.$2 ?? -1,
          to: order.indexOf(id),
          // The app's column as it is now: a pin the app set during the
          // drag stays, unless the drop chose one.
          pin: shown?.pins[id] ?? pendingDrop?.pin ?? moved?.$1.pin ?? .none,
          order: List.unmodifiable(order),
          // Dropped off the table (or on another target, a group panel),
          // or lifted where it was picked up.
          cancelled: !hasMove,
        ),
      );
      if (!mounted) return;
    }
    // A hold let go where it began (D4): onColumnLongPress takes priority,
    // else the column's menu opens at the finger.
    final targetId = id ?? heldId;
    if (held && targetId != null) {
      if (widget.header?.onColumnLongPress case final report?) {
        if (columnPlan.columnById(targetId) case final column?) {
          report(column);
        }
      } else if (widget.columnMenu != null) {
        openColumnMenu(targetId, origin ?? details.offset);
      }
    }
  }

  // Steps column id one slot left or right and emits a single end event.
  bool _moveByStep(Object id, {required bool left}) {
    if (isResizingColumn || isMovingColumn) return false;
    final reordering = columnReordering;
    final width = columnsWidth;
    final plan = columnPlan;
    final column = plan.columnById(id);
    if (reordering == null || width == null || column == null) return false;
    final step = _stepOf(column, left: left, width: width);
    if (step == null) return false;
    final from = mzLeafOrder(plan).indexOf(id);
    final end = MzColumnReorderEnd(
      columnId: id,
      from: from,
      to: step.$1.indexOf(id),
      pin: step.$2,
      order: List.unmodifiable(step.$1),
    );
    final moved = MzColumnPlan(
      end.applyTo(plan.withoutPreview.columns),
      pinning: plan.pinning,
      fit: plan.fit,
    ).solve(width);
    // The cells go to their places at once: the 1.x table's key and screen
    // reader steps changed the order with no slide (only a drag's
    // crossings slid); the app's columns show the move once it applies
    // the End.
    _revealMoved(moved, end, width);
    reordering.onReorder(end);
    return true;
  }

  // Scrolls the body horizontally so the keyboard-moved column stays visible.
  void _revealMoved(
    MzColumnSolution moved,
    MzColumnReorderEnd end,
    double width,
  ) {
    final position = horizontalPosition;
    if (!position.hasContentDimensions) return;
    final start = moved.bodyStartOf(end.columnId);
    final extent = moved.widthById[end.columnId];
    if (start == null || extent == null) return;
    final viewport =
        width - moved.leadingPinnedWidth - moved.trailingPinnedWidth;
    final pixels = position.pixels;
    final target = start < pixels || extent > viewport
        ? start
        : start + extent > pixels + viewport
        ? start + extent - viewport
        : pixels;
    if (target != pixels) {
      position.jumpTo(
        target.clamp(position.minScrollExtent, position.maxScrollExtent),
      );
    }
  }
}

// Lifted overlay widget rendered while dragging a column header cell.
class _MzLiftedCell extends StatelessWidget {
  const _MzLiftedCell({
    required this.template,
    required this.size,
    required this.column,
    required this.from,
    this.feedbackBuilder,
  });

  final MzHeaderDragFeedback template;
  final ValueGetter<Size> size;
  final MzColumn column;
  final int from;
  final Widget Function(BuildContext context, MzColumnDragDetails details)?
  feedbackBuilder;

  @override
  Widget build(BuildContext context) {
    final at = size();
    if (feedbackBuilder case final build?) {
      return Directionality(
        textDirection: template.textDirection,
        child: DefaultTextStyle(
          style: template.style,
          child: Transform.translate(
            offset: Offset(-at.width / 2, -at.height / 2),
            child: build(
              context,
              MzColumnDragDetails(
                column: column,
                from: from,
                size: at,
                child: template.child,
              ),
            ),
          ),
        ),
      );
    }
    return MzHeaderDragFeedback(
      width: at.width,
      height: at.height,
      color: template.color,
      borderColor: template.borderColor,
      borderRadius: template.borderRadius,
      shadowColor: template.shadowColor,
      textDirection: template.textDirection,
      style: template.style,
      child: template.child,
    );
  }
}
