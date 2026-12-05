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
import 'package:mz_table/src/header/mz_header_drag.dart';
import 'package:mz_table/src/localizations/mz_table_localizations.dart';
import 'package:mz_table/src/navigation/mz_table_intents.dart';
import 'package:mz_table/src/pinning/mz_table_pinning.dart';
import 'package:mz_table/src/rendering/mz_row_cell.dart';
import 'package:mz_table/src/scrolling/mz_edge_auto_scroller.dart';
import 'package:mz_table/src/table/mz_screen_pointer.dart';
import 'package:mz_table/src/table/mz_sliver_table.dart';
import 'package:mz_table/src/table/mz_table_scope.dart';
import 'package:mz_table/src/theme/mz_table_tokens.dart' show MzTableTokens;

// ============================================================================
// Column moves: a header cell dragged sideways, Ctrl+Shift+Left and Right,
// a screen reader's move actions.
// ============================================================================

/// Which columns a move may swap ([MzColumnReordering.behavior]).
enum MzColumnReorderBehavior {
  /// Only columns with the same resolved pin swap places.
  sameSection,

  /// Only columns under the same parent `MzColumnGroup` (or both top
  /// level) and with the same resolved pin swap places.
  sameGroup,

  /// Any two reorderable columns; a move into another pinned region takes
  /// that region's pin (a column without `MzColumnAction.pin` keeps its
  /// region).
  all,
}

/// What a column drag carries, for [MzColumnReordering.feedbackBuilder].
@immutable
final class MzColumnDragDetails {
  /// The drag of [column] picked up from index [from] at header [size].
  const MzColumnDragDetails({
    required this.column,
    required this.from,
    required this.size,
    required this.child,
  });

  /// The column being dragged.
  final MzColumn column;

  /// The column's index in declaration order when the drag started.
  final int from;

  /// The header cell's laid-out size at pickup.
  final Size size;

  /// The column's default header label widget (pre-resolved for the overlay).
  final Widget child;
}

/// Column moves of a table (`MzSliverTable.columnReordering`): the user
/// drags a header cell sideways (a mouse at once, a finger after a hold)
/// and the other columns make room (or stay put under a vertical drop
/// indicator when [displaceColumns] is false); the header's
/// Ctrl+Shift+Left and Right move the focused column one place; a screen
/// reader's move actions on a header cell do the same.
///
/// Follows `ReorderableListView` and `MzRowReordering`: the order is the
/// app's; the table shows a drag's moves until it ends and reports them to
/// [onReorder], and the app keeps a move by passing its columns in the new
/// order ([MzColumnReorderEnd.applyTo]). A move the app does not apply goes
/// back when it ends. Columns move when their actions hold
/// [MzColumnAction.reorder].
@immutable
class MzColumnReordering with Diagnosticable {
  /// Column moves, reported to [onReorder].
  const MzColumnReordering({
    required this.onReorder,
    this.behavior = MzColumnReorderBehavior.sameSection,
    this.sourceMode = MzDragSourceMode.ghost,
    this.displaceColumns = true,
    this.dropIndicator,
    this.feedbackBuilder,
    this.animationStyle,
  });

  /// Called with each phase of a move the user makes: a header drag
  /// ([MzColumnReorderStart], an [MzColumnReorderUpdate] each time the
  /// column takes a new place, [MzColumnReorderEnd]), and a key's or a
  /// screen reader's move (one [MzColumnReorderEnd], as
  /// `ReorderableListView` reports a keyboard move only by `onReorder`).
  /// An order the app sets is not reported. Read when the user moves a
  /// column.
  final ValueChanged<MzColumnReorderEvent> onReorder;

  /// Which columns can swap places.
  final MzColumnReorderBehavior behavior;

  /// How the dragged column's cells look in place while dragging:
  /// [MzDragSourceMode.ghost] (default, translucent column over a subtle slot
  /// tint), [MzDragSourceMode.hidden] (blank slot), or
  /// [MzDragSourceMode.original] (unchanged).
  final MzDragSourceMode sourceMode;

  /// Whether neighboring columns slide aside to open a gap while dragging.
  /// When false, columns stay in place and [dropIndicator] (or a primary
  /// vertical accent line) marks the insertion seam.
  final bool displaceColumns;

  /// Paints the drop target across the table height during a drag. When null
  /// and [displaceColumns] is false, a primary-colored vertical line marks the
  /// insertion seam.
  final MzDropIndicator? dropIndicator;

  /// Customizes the lifted drag preview widget; when null, shows an elevated
  /// rounded copy of the dragged header cell.
  final Widget Function(BuildContext context, MzColumnDragDetails details)?
  feedbackBuilder;

  /// Overrides the duration and curve of the neighbor column slide animation.
  /// Pass [AnimationStyle.noAnimation] to disable sliding.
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

/// A phase of a column move the user makes ([MzColumnReordering.onReorder]):
/// [MzColumnReorderStart], [MzColumnReorderUpdate] or
/// [MzColumnReorderEnd], as `ReorderableListView` reports
/// `onReorderStart`, `onReorder` and `onReorderEnd`. Open (not sealed).
///
/// Places are indexes in the order of every leaf column, hidden ones
/// included; [to] is the place the column has after the move.
@immutable
abstract class MzColumnReorderEvent {
  /// A phase of the move of [columnId] from [from] to [to].
  const MzColumnReorderEvent({
    required this.columnId,
    required this.from,
    required this.to,
    required this.pin,
  });

  /// The id of the moved column.
  final Object columnId;

  /// The column's place when the move started.
  final int from;

  /// The column's place now (its drop place).
  final int to;

  /// The pin of the region the column is in now.
  final MzColumnPin pin;
}

/// The user picked up a column to move it.
class MzColumnReorderStart extends MzColumnReorderEvent {
  /// The start of a move.
  const MzColumnReorderStart({
    required super.columnId,
    required super.from,
    required super.pin,
  }) : super(to: from);

  @override
  String toString() => 'MzColumnReorderStart($columnId, $from)';
}

/// The dragged column took a new place.
class MzColumnReorderUpdate extends MzColumnReorderEvent {
  /// A step of a move.
  const MzColumnReorderUpdate({
    required super.columnId,
    required super.from,
    required super.to,
    required super.pin,
  });

  @override
  String toString() => 'MzColumnReorderUpdate($columnId, $from -> $to)';
}

/// The end of a move: a drag's drop, or the whole of a key's or a screen
/// reader's move.
class MzColumnReorderEnd extends MzColumnReorderEvent {
  /// The end of a move.
  const MzColumnReorderEnd({
    required super.columnId,
    required super.from,
    required super.to,
    required super.pin,
    required this.order,
    this.cancelled = false,
  });

  /// Every leaf column id (hidden ones included) in the new order.
  final List<Object> order;

  /// Whether the drag was cancelled (its pointer was cancelled, or it was
  /// dropped off the header).
  final bool cancelled;

  /// [columns] in [order], with the moved column at [pin]: a pure
  /// function, so an app that owns the columns applies the move in one
  /// line.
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

/// Whether [anchor] may move to the place of [target] under [behavior]
/// at [solution]: both shown and reorderable.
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

/// Every leaf id of [plan] (hidden ones included) in the app's order.
@internal
List<Object> mzLeafOrder(MzColumnPlan plan) => [
  for (final c in plan.allLeaves) c.id,
];

/// [order] with [id] moved just before [before] (or just after [after]).
@internal
List<Object> mzMovedOrder(
  List<Object> order,
  Object id, {
  Object? before,
  Object? after,
}) {
  final out = [...order]..remove(id);
  final at = before != null ? out.indexOf(before) : out.indexOf(after!) + 1;
  return out..insert(at, id);
}

/// The leaves of the outermost column group containing [target] that does not
/// contain [dragged], or null when [target] sits in no such foreign group.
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

/// The edge leaf id to insert before/after when moving [dragged] past
/// [target]: if [target] sits inside a column group that does not contain
/// [dragged], jumps past all hidden/collapsed leaves of that outermost
/// foreign group so the group is never split.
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

/// The visible edge leaf id of [target]'s outermost foreign group (falling
/// back to [target].id), used as the visual anchor for the drop indicator when
/// the group's first/last leaf is hidden or collapsed.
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

/// Where a drag of [dragged] over a header row drops it, the column moved
/// [travel] logical pixels along the row (towards its end) from where it
/// was picked up, at [solution] in the app's order: the order and the pin
/// it gives, or null when it stays where the app has it.
///
/// The drop place is where the dragged column's edge towards each other
/// column (its start edge for one before it on screen, its end edge for
/// one after it, in any region) falls among their midpoints, as
/// `SliverReorderableList` moves an item past another once its edge
/// passes the other's middle, and as the 1.x table's drag did: a step back
/// undoes a step forward, whatever the widths.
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

/// The order a key's move of [column] one place towards the start
/// ([towardsStart]) or the end gives
/// (the next column it may swap with on that side, in display order), and
/// its pin; null when it cannot move that way.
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

/// The move side of a table's State (`MzSliverTable.columnReordering`,
/// §2.11), as `EditableTextState` takes its roles from mixins: a header
/// cell's drag, a key's and a screen reader's move, each reported to
/// `MzColumnReordering.onReorder`.
///
/// As `ReorderableListView`: the app owns the order, the table owns the
/// drag. The header cells are `Draggable`s ([MzHeaderDraggable]) whose
/// drags the table follows itself, as `SliverReorderableList` follows its
/// items' drags (no `DragTarget`: the table adds nothing to lay out or
/// paint for them); the preview ([columnPreview]) shows the drag's order
/// (the rows lay out again, building nothing) until it ends. It reads the
/// settings from the widget ([MzColumnStripSession]); the State gives the
/// members marked `@protected` and abstract.
@internal
mixin MzColumnMoveSession on MzColumnStripSession, TickerProvider {
  /// The table's move settings (`MzSliverTable.columnReordering`), or
  /// null without moves.
  MzColumnReordering? get columnReordering => widget.columnReordering;

  /// The table's sideways offsets.
  @protected
  MzTableHorizontalOffsets get horizontalOffsets;

  /// The column of the cell that has the cursor, or null.
  @protected
  Object? get cursorColumn;

  /// The table's own sideways position (the body's).
  @protected
  ScrollPosition get horizontalPosition;

  /// The global rect of the table's scrolling columns (between the pinned
  /// ones) on screen; null before its first layout.
  @protected
  Rect? get bodyViewport;

  /// The global rect of the table on screen (its visible part); null
  /// before its first layout.
  @protected
  Rect? get tableViewport;

  /// The column a header drag moves (A7: its id; every step reads the
  /// app's column as it is then, [_moved]), where the pointer picked it
  /// up, the body's scroll then and the pointer now.
  MzScreenPointer? _moving;
  MzScreenPointer? _heldMove;
  Drag? _moveDrag;
  Offset? _moveOrigin;
  double _moveScroll = 0;
  Offset? _movePointer;

  /// A drag held at an edge of the scrolling columns scrolls them, and the
  /// dragged column finds its place among the columns that came into view.
  late final MzEdgeAutoScroller _moveScroller = MzEdgeAutoScroller(
    position: () => horizontalPosition,
    viewport: () => bodyViewport,
    onScrolled: () {
      if (mounted && _movePointer != null) _moveOver(_movePointer!);
    },
  );

  /// The slide of the columns a move's new order puts elsewhere, from
  /// where they showed to their places, the State's for its life (the
  /// plan reads it, [MzColumnPlan.slide]), as `SliverReorderableList`
  /// eases its items to their new places.
  /// Made as soon as the table moves columns (its first build, or the
  /// widget that turns moves on), so a table that does not makes no
  /// ticker, as `RawScrollbar` makes its fade controller.
  AnimationController? _slide;
  CurvedAnimation? _slideCurve;

  /// [_slide] on the theme's motion curve; null until the table moves
  /// columns.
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

  /// Cancels an active column reorder drag without reporting it (when
  /// `columnReordering` is removed or the dragged column disappears mid-drag).
  void cancelMove() {
    _moveScroller.stopAutoScroll();
    final drag = _moveDrag;
    _moving = _heldMove = null;
    _moveDrag = null;
    _movePointer = _moveOrigin = null;
    _moveCancelled = false;
    final current = columnPreview.value;
    if (current != null &&
        (current.order != null ||
            current.pins.isNotEmpty ||
            current.slide.isNotEmpty ||
            current.draggedId != null ||
            current.dropTarget != null)) {
      columnPreview.value = null;
    }
    drag?.cancel();
  }

  @override
  void dispose() {
    final drag = _moveDrag;
    _moveDrag = null;
    _moving = _heldMove = null;
    drag?.cancel();
    _moveScroller.stopAutoScroll();
    _slideCurve?.dispose();
    _slide?.dispose();
    super.dispose();
  }

  /// Shows [next] (null: the app's columns), the cells it puts elsewhere
  /// sliding there from where they show now, in a table [width] wide,
  /// all but the dragged column [id]: the slide in progress goes on from
  /// where each cell is.
  void _showMove(MzColumnPreview? next, Object id, double width) {
    final from = _shownStarts(width);
    columnPreview.value = next;
    _slideFrom(from, columnPlan.solve(width), next, except: id);
  }

  /// The app's column the drag moves, as it is now, and its place in the
  /// app's order (where the move is from); null without a drag, or once
  /// the app removed the column.
  (MzColumn, int)? get _moved {
    final (plan, id) = (columnPlan.withoutPreview, _moving?.column);
    return switch (id == null ? null : plan.columnById(id)) {
      final column? => (column, mzLeafOrder(plan).indexOf(column.id)),
      null => null,
    };
  }

  /// Where each shown column's cells show now in a table [width] wide:
  /// where it starts, and the slide it is in.
  Map<Object, (double?, double)> _shownStarts(double width) {
    final plan = columnPlan;
    final solution = plan.solve(width);
    return {
      for (final c in plan.displayLeavesAt(width))
        c.id: (_startOf(solution, c.id), plan.slideOf(c.id)),
    };
  }

  /// Slides the cells that showed at [from] to where [after] puts them,
  /// showing [next] (null: the app's columns) meanwhile; all but the
  /// column [except] (the dragged one, under the pointer). A slide in
  /// progress goes on from where each cell is.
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

  /// Where column [id] starts in a row at [solution] (logical), at the
  /// current offsets.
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

  /// Whether [column]'s header cell moves.
  @protected
  bool movesColumn(MzColumn column) =>
      columnReordering != null && column.can(.reorder);

  /// The screen reader's move actions of [column] ("Move left", "Move
  /// right"), or null when it does not move.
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

  /// Whether [column] can move one place [left]; true before the table's
  /// first layout.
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

  /// [column]'s header [cell] inside its two drag sources: a
  /// mouse's at once and a finger's after a hold, with a lifted copy of
  /// the cell as the feedback. A cell that only drags out to a group
  /// panel ([moves] false) lifts as a group chip held at the grab point.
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
        onDragStarted: () {
          final theme = MzTableScope.eventOf(context).theme;
          final pad =
              (column.headerStyle ??
                      column.cellStyle ??
                      theme.headerTheme?.cellStyle ??
                      theme.headerCellTheme.style)
                  ?.padding
                  ?.resolve(Directionality.of(context)) ??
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

  /// The move key's action ([MzMoveColumnIntent], the header's
  /// Ctrl+Shift+Left and Right) on the column that has the cursor; one for
  /// the State's life.
  @protected
  late final Action<MzMoveColumnIntent> moveColumnAction =
      MzColumnKeyAction<MzMoveColumnIntent>(
        () => columnReordering != null,
        (intent, id) => _moveByStep(id, left: intent.left),
        () => cursorColumn,
      );

  /// A header drag's pointer at global [position]: over the table's
  /// visible part the column finds its place, off it the column goes back
  /// (to a group panel, or nowhere).
  void _moveDragged(Offset position) {
    _movePointer = position;
    if (tableViewport?.contains(position) ?? false) {
      _moveOver(position);
    } else {
      _moveLeft();
    }
  }

  /// Opens column [id]'s menu at the global [position]
  /// (`MzColumnMenuHost.openColumnMenu`).
  @protected
  void openColumnMenu(Object id, Offset position);

  bool _moveCancelled = false;

  void _moveCancel() {
    if (!mounted || _moving == null) return;
    _moveCancelled = true;
    _moveLeft();
  }

  /// Whether a column reorder drag is active.
  @override
  bool get isMovingColumn => _moving != null;

  /// Cancels an active column reorder drag (e.g. on Escape); returns whether
  /// one was active.
  bool cancelMoveByKey() {
    if (_moving == null) return false;
    final drag = _moveDrag;
    _moveDrag = null;
    if (drag != null) {
      drag.cancel();
      if (_moving != null) {
        _moveEnd(DraggableDetails(velocity: .zero, offset: .zero), hold: false);
      }
    } else {
      _moveCancel();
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
    _moveScroll = mzPixelsOf(horizontalPosition);
    columnPreview.value = MzColumnPreview(draggedId: id);
    reordering.onReorder(
      MzColumnReorderStart(
        columnId: id,
        from: mzLeafOrder(plan).indexOf(column.id),
        pin: column.pin,
      ),
    );
  }

  /// The dragged column over the table, the pointer at global [position]:
  /// its drop place among the header's columns.
  void _moveOver(Offset position) {
    if (_moving == null) return;
    final (moved, reordering, width) = (_moved, columnReordering, columnsWidth);
    if (reordering == null) return cancelMove();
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

  /// The dragged column left the table: it goes back to its place.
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

  /// The drag of column [id] let go after its source left the header (no
  /// onDragEnd came): it ends as [_moveEnd] does, unless it ended already
  /// or the table is gone (a Draggable unmounted tells nothing either).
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
    final hasMove = shown != null || pendingDrop != null;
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
        order = shown.order!;
      } else if (pendingDrop == null) {
        order = mzLeafOrder(columnPlan);
      } else {
        final plan = columnPlan.withoutPreview;
        final targetCol = plan.columnById(pendingDrop.columnId);
        final edgeId = targetCol == null || moved == null
            ? pendingDrop.columnId
            : _groupEdgeId(plan, moved.$1, targetCol, after: pendingDrop.after);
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
      columnReordering?.onReorder(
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

  /// Moves [id] one place [left] (a key, a screen reader), reported as one
  /// [MzColumnReorderEnd].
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

  /// Scrolls the body so the column [end] moves shows where the move puts
  /// it ([moved]), as focus traversal reveals the focused widget
  /// (`Scrollable.ensureVisible`): a key's move keeps its cell, and the
  /// cursor, on screen.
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

/// A lifted header cell: [template] (or [feedbackBuilder]) at the size [size]
/// tells as the copy builds (in the overlay, after the drag started).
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
