import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/cells/mz_cell_geometry.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/columns/mz_column_hiding.dart';
import 'package:mz_table/src/columns/mz_column_reordering.dart';
import 'package:mz_table/src/columns/mz_column_resizing.dart';
import 'package:mz_table/src/columns/mz_column_width.dart';
import 'package:mz_table/src/columns/mz_column_width_solve.dart';
import 'package:mz_table/src/pinning/mz_pin_budget.dart';
import 'package:mz_table/src/pinning/mz_table_pinning.dart';
import 'package:mz_table/src/rendering/mz_text_cache.dart';
import 'package:mz_table/src/rows/mz_row_reordering.dart';
import 'package:mz_table/src/rows/mz_table_tree.dart';
import 'package:mz_table/src/selection/mz_checkbox_column.dart';
import 'package:mz_table/src/sorting/mz_table_sorting.dart';
import 'package:mz_table/src/table/mz_screen_pointer.dart';
import 'package:mz_table/src/table/mz_sliver_table.dart';
import 'package:mz_table/src/table/mz_table_controller.dart';
import 'package:mz_table/src/theme/mz_table_theme_data.dart';

/// The width a [MzColumnWidth.fit] column takes, measured from the rows
/// a table samples ([MzColumnPlan.fit]); null keeps the column's initial
/// width.
typedef MzFitWidthOf = double? Function(MzColumn column);

/// Pre-resolved window cell descriptor cached by [MzColumnPlan.windowSlotsOf].
@internal
typedef MzWindowSlot = ({
  MzColumn column,
  MzColumnPin region,
  double width,
  bool minimized,
});

/// The width of a minimized column when `MzTablePinning.minimizedExtent`
/// is null: room for the strip's expand marker, a 44 px touch target
/// (Material's minimum interactive size, `kMinInteractiveDimension`).
@internal
const double kMzMinimizedColumnExtent = 44;

/// The columns a table shows: a pure value of the app's [columns], the
/// table's pin settings ([pinning]) and the measurer of its fit columns
/// ([fit]). [solve] gives the pixel widths at a viewport width, as
/// `RenderTable` solves its `TableColumnWidth`s in each layout
/// (rendering/table.dart), and asks [fit] as `IntrinsicColumnWidth` asks
/// its cells' intrinsic widths during that layout.
///
/// Nothing here is state. A table makes a plan only when one of its inputs
/// differs by value (the columns' nodes, the pin settings, the rows stamp
/// and title looks its fit columns measure for, the text style), and
/// hands it to its rows through an inherited widget, as `Directionality`
/// reaches `RichText.updateRenderObject`. The rows solve it as they lay
/// out; the plan keeps the last two solutions by width (and drag
/// preview), so the rows of a frame share one, and they go with the plan.
class MzColumnPlan {
  /// The plan of [columns] under [pinning], its fit columns measured by
  /// [fit].
  MzColumnPlan(
    List<MzColumnNode> columns, {
    MzTablePinning? pinning,
    MzFitWidthOf? fit,
  }) : this.previewed(columns, pinning: pinning, fit: fit);

  /// The plan of [columns] a table makes, showing its drag [preview].
  @internal
  MzColumnPlan.previewed(
    List<MzColumnNode> columns, {
    this.pinning,
    this.fit,
    this.preview,
    this.budgetOpened = const [],
    this.editedColumn,
    this.slide,
  }) : columns = List.unmodifiable(columns),
       allLeaves = List.unmodifiable(mzLeavesOf(columns)) {
    assert(_debugUniqueIds(allLeaves), 'throws itself, naming the id');
  }

  /// The app's columns, hidden ones included, as a tree of
  /// [MzColumn]s and [MzColumnGroup]s.
  final List<MzColumnNode> columns;

  /// Every leaf of [columns], hidden ones included, in their order.
  final List<MzColumn> allLeaves;

  /// The table's pin settings: the budget, the scroll areas, the width of
  /// a minimized column.
  final MzTablePinning? pinning;

  /// Measures the [MzColumnWidth.fit] columns, asked as [solve] solves a
  /// width; null keeps their initial widths.
  final MzFitWidthOf? fit;

  /// The table's drag preview over the app's columns (a resize or a move
  /// in progress): its widths, minimized columns, order and pins show
  /// until the drag ends. The table State's notifier, the same object for
  /// the table's life, so it keeps the plan's identity; the rows, the
  /// header and the scrollbars listen to it and lay out again, as
  /// `RenderEditable` listens to `showCursor`. Null in a plan made outside
  /// a table.
  @internal
  final ValueListenable<MzColumnPreview?>? preview;

  /// The columns the pin budget minimized that the user opened from their
  /// strips, the latest last: the budget minimizes the others first
  /// (`MzPinBudget.minimizeFirst`). The table's screen state.
  @internal
  final List<Object> budgetOpened;

  /// The column an edit is open in, which the pin budget never minimizes
  /// (`MzPinBudget.minimizeFirst`), so no editor is left in a strip; it
  /// minimizes once the edit ends. The table's screen state, set only as
  /// an edit opens or closes. Null in a plan made outside a table.
  @internal
  final Object? editedColumn;

  /// The body's own minimum while a chained resize holds it below
  /// `MzPinBudget.minBody` (`MzPinBudget.collapsibleBody`): the app's
  /// `MzPinBudget.bodyFloor`, which each `MzColumnResizeEnd` reports;
  /// null otherwise. A drag's [preview] shows its own.
  @internal
  double? get bodyFloor => pinBudget?.bodyFloor;

  /// How far the cells a move's new order put elsewhere have slid to
  /// their places (0 to 1): the table State's animation for its life, as
  /// `SliverReorderableList` eases its items to their new places; the
  /// rows repaint as it ticks. Each cell starts where
  /// [MzColumnPreview.slide] says. Null in a plan made outside a table.
  @internal
  final Animation<double>? slide;

  /// The physical x offset column [id]'s cells show at now: their
  /// [MzColumnPreview.slide] start, eased to 0 by [slide].
  @internal
  double slideOf(Object id) {
    final from = preview?.value?.slide[id];
    final slide = this.slide;
    return from == null || slide == null ? 0 : from * (1 - slide.value);
  }

  /// This plan without its [preview]: the app's columns as they are, for
  /// what a drag measures against (a move's drop place).
  @internal
  MzColumnPlan get withoutPreview => preview == null ? this : _withoutPreview;

  late final MzColumnPlan _withoutPreview = MzColumnPlan.previewed(
    columns,
    pinning: pinning,
    fit: fit,
    budgetOpened: budgetOpened,
    editedColumn: editedColumn,
  );

  static bool _debugUniqueIds(List<MzColumn> leaves) {
    final seen = <Object>{};
    for (final c in leaves) {
      if (!seen.add(c.id)) {
        throw FlutterError('MzColumnPlan: two columns have the id ${c.id}.');
      }
    }
    return true;
  }

  // ---- Pin settings ---------------------------------------------------------

  /// [MzTablePinning.budget].
  MzPinBudget? get pinBudget => pinning?.budget;

  /// [MzTablePinning.leadingExtent].
  MzPinExtent? get leadingScrollAreaExtent => pinning?.leadingExtent;

  /// [MzTablePinning.trailingExtent].
  MzPinExtent? get trailingScrollAreaExtent => pinning?.trailingExtent;

  /// [MzTablePinning.fit]; [MzScrollAreaFit.content] when null.
  MzScrollAreaFit get scrollAreaFit => pinning?.fit ?? .content;

  /// [MzTablePinning.leadingFit].
  MzScrollAreaFit? get leadingScrollAreaFit => pinning?.leadingFit;

  /// [MzTablePinning.trailingFit].
  MzScrollAreaFit? get trailingScrollAreaFit => pinning?.trailingFit;

  /// The width of a minimized column ([MzTablePinning.minimizedExtent], 44
  /// by default).
  double get minimizedExtent =>
      pinning?.minimizedExtent ?? kMzMinimizedColumnExtent;

  /// The smallest body [budget] allows at [width]: a chained resize's
  /// floor ([bodyFloor], or the [preview]'s) below it under
  /// `MzPinBudget.collapsibleBody`.
  @internal
  double? minBodyOf(MzPinBudget budget, double width) {
    final minBody = budget.minBody?.resolve(width);
    final floor = preview?.value?.bodyFloor ?? bodyFloor;
    if (minBody == null || floor == null || !budget.collapsibleBody) {
      return minBody;
    }
    return math.min(minBody, floor);
  }

  // ---- Columns --------------------------------------------------------------

  /// The shown leaf columns in display order: not hidden, nor left out by
  /// a closed group; in a move's order while the [preview] has one.
  List<MzColumn> get leaves {
    final order = preview?.value?.order;
    if (order == null) return _leaves;
    if (identical(order, _orderOf)) return _ordered;
    final byId = _leavesById;
    final placed = order.toSet();
    _orderOf = order;
    _orderedIndexById = null;
    return _ordered = List<MzColumn>.unmodifiable([
      for (final id in order) ?byId[id],
      for (final c in _leaves)
        if (!placed.contains(c.id)) c,
    ]);
  }

  /// Shown leaf columns keyed by id, lazily memoized.
  @internal
  Map<Object, MzColumn> get leavesById => _leavesById;
  late final Map<Object, MzColumn> _leavesById = {
    for (final c in _leaves) c.id: c,
  };

  /// Shown leaf column indices keyed by id (in [leaves] order), lazily
  /// memoized.
  @internal
  Map<Object, int> get leafIndexById {
    if (preview?.value?.order == null) return _leafIndexById;
    final ordered = leaves;
    return _orderedIndexById ??= {
      for (var i = 0; i < ordered.length; i++) ordered[i].id: i,
    };
  }

  late final Map<Object, int> _leafIndexById = {
    for (var i = 0; i < _leaves.length; i++) _leaves[i].id: i,
  };
  Map<Object, int>? _orderedIndexById;

  late final List<MzColumn> _leaves = () {
    final collapsed = _hiddenByGroups();
    return List<MzColumn>.unmodifiable([
      for (final c in allLeaves)
        if (!c.hidden && !collapsed.contains(c.id)) c,
    ]);
  }();

  /// The largest header height the shown columns declare
  /// ([MzColumn.headerExtent]), before the text scale; 0 for none.
  late final double headerExtent = leaves.fold(
    0,
    (most, c) => math.max(most, c.headerExtent ?? 0),
  );

  /// Whether a shown column merges its cells over rows
  /// ([MzColumn.spansRows]).
  late final bool spansRows = leaves.any((c) => c.spansRows);

  /// Whether a shown column renders row numbers ([MzColumn.rowNumberStart]).
  @internal
  late final bool hasRowNumber = leaves.any((c) => c.rowNumberStart != null);

  /// Whether a shown column supplies [MzColumn.semanticsText].
  @internal
  late final bool hasSemanticsText = leaves.any((c) => c.semanticsText != null);

  /// Whether a header cell has a tooltip for a mouse that comes straight
  /// onto it (the header's enter): a column's [MzColumn.headerTooltip], or
  /// a minimized column's strip. A strip the [pinBudget] makes shows its
  /// tooltip as the mouse moves on it, so a budget alone makes the header
  /// no mouse region (the 1.x table's count).
  @internal
  late final bool headerTips = _leaves.any(
    (c) => c.headerTooltip != null || c.minimized,
  );

  /// Whether any leaf column is explicitly minimized by the app.
  @internal
  bool get hasMinimized => allLeaves.any((c) => c.minimized);

  /// Whether any shown leaf column builds widget cells
  /// (`MzColumn.cellBuilder`).
  @internal
  late final bool hasWidgetColumns = _leaves.any((c) => c.cellBuilder != null);

  /// The first [MzColumnGroup] in [columns], or null when columns are flat.
  @internal
  late final MzColumnGroup? firstGroup = _firstGroup();
  MzColumnGroup? _firstGroup() {
    for (final n in columns) {
      if (n is MzColumnGroup) return n;
    }
    return null;
  }

  // The leaves in the last move order the preview showed.
  List<Object>? _orderOf;
  List<MzColumn> _ordered = const [];

  /// The shown leaf columns in the app's order, whatever the [preview]
  /// shows.
  @internal
  List<MzColumn> get appLeaves => _leaves;

  /// The column with [id], hidden ones included.
  MzColumn? columnById(Object id) => _byId[id];

  /// The column whose cell shows at [dx] (from the row's left) in a row
  /// [width] wide, at the given sideways offsets; null between or past the
  /// cells. A pure read of the plan, as `RenderTable` finds a cell from a
  /// position: the column a pointer on a row is over (gestures, hover).
  Object? columnAtX(
    double dx,
    double width, {
    TextDirection textDirection = TextDirection.ltr,
    double scroll = 0,
    double leadingScrollAreaScroll = 0,
    double trailingScrollAreaScroll = 0,
  }) {
    if (dx < 0 || dx >= width) return null;
    final x = textDirection == .rtl ? width - dx - 1e-9 : dx;
    return solve(width).shownColumnAt(
      x,
      scroll: scroll,
      leadingScrollAreaScroll: leadingScrollAreaScroll,
      trailingScrollAreaScroll: trailingScrollAreaScroll,
    );
  }

  late final Map<Object, MzColumn> _byId = {for (final c in allLeaves) c.id: c};

  /// The pin of [column]: a move's across regions while the [preview]
  /// shows one, else the column's.
  MzColumnPin pinOf(MzColumn column) =>
      preview?.value?.pins[column.id] ?? column.pin;

  /// Whether column [id] is minimized: by a resize in progress (the
  /// [preview]), else by the app ([MzColumn.minimized]). Columns the pin
  /// budget minimizes at a width are in
  /// [MzColumnSolution.budgetMinimizedIds].
  bool isMinimized(Object id) =>
      preview?.value?.minimized[id] ?? _byId[id]?.minimized ?? false;

  /// The width a resize in progress gives column [id] (the [preview]);
  /// null for the column's own.
  @internal
  double? previewWidthOf(Object id) => preview?.value?.widths[id];

  /// Whether the collapsible group [id] is open ([MzColumnGroup.expanded]);
  /// true for other groups.
  bool isGroupExpanded(Object id) => _groupOpen[id] ?? true;

  late final Map<Object, bool> _groupOpen = () {
    final open = <Object, bool>{};
    void walk(List<MzColumnNode> nodes) {
      for (final n in nodes) {
        if (n case MzColumnGroup(:final children)) {
          if (n.collapsible) open[n.id] = n.expanded;
          walk(children);
        }
      }
    }

    walk(columns);
    return open;
  }();

  /// Ids of the columns their closed collapsible groups hide.
  ///
  /// When a collapsible group collapses, any nested collapsible child group
  /// subtree collapses with it so child summary columns do not leak into the
  /// collapsed parent. Non-collapsible visual sub-bands inside a collapsed
  /// group still evaluate their leaves' `groupShow`.
  Set<Object> _hiddenByGroups() {
    if (_groupOpen.isEmpty) return const {};
    final hidden = <Object>{};
    List<MzColumn> walk(
      List<MzColumnNode> nodes, {
      bool? open,
      bool collapsedAncestor = false,
    }) {
      final leaves = <MzColumn>[];
      for (final node in nodes) {
        switch (node) {
          case MzColumn(:final groupShow, :final id):
            leaves.add(node);
            if (collapsedAncestor || !mzGroupShows(groupShow, open: open)) {
              hidden.add(id);
            }
          case MzColumnGroup(:final children, :final collapsible):
            final collapseSubtree =
                collapsedAncestor || (open == false && collapsible);
            final groupOpen = collapsible ? isGroupExpanded(node.id) : open;
            final inner = walk(
              children,
              open: open == false ? false : groupOpen,
              collapsedAncestor: collapseSubtree,
            );
            // A group never hides all of its columns: it keeps the first
            // one the app did not hide, so its band and the toggle that
            // opens it stay on the table.
            if (collapsible &&
                !collapsedAncestor &&
                (open ?? true) &&
                inner.every((c) => hidden.contains(c.id) || c.hidden)) {
              if (inner.where((c) => !c.hidden).firstOrNull case final first?) {
                hidden.remove(first.id);
              }
            }
            leaves.addAll(inner);
        }
      }
      return leaves;
    }

    walk(columns);
    return hidden;
  }

  /// Parent group id of each leaf (null at the top level).
  @internal
  late final Map<Object, Object?> parentGroups = () {
    final out = <Object, Object?>{};
    void walk(List<MzColumnNode> nodes, Object? parent) {
      for (final node in nodes) {
        switch (node) {
          case MzColumn(:final id):
            out[id] = parent;
          case MzColumnGroup(:final id, :final children):
            walk(children, id);
        }
      }
    }

    walk(columns, null);
    return out;
  }();

  /// The band levels the shown columns need in a header: the most column
  /// groups one of [leaves] sits in.
  @internal
  late final int bandDepth = () {
    int walk(List<MzColumnNode> nodes, int level) {
      var best = 0;
      for (final node in nodes) {
        final d = switch (node) {
          MzColumn(:final id) => _leavesById.containsKey(id) ? level : 0,
          MzColumnGroup(:final children) => walk(children, level + 1),
        };
        if (d > best) best = d;
      }
      return best;
    }

    return walk(columns, 0);
  }();

  /// The width of a [MzColumnWidth.fit] column [column]: the one [fit]
  /// measured, else its initial width, within its bounds.
  @internal
  static double fitWidthOf(
    MzColumn column,
    MzFitColumnWidth width,
    MzFitWidthOf? fit,
  ) => (fit?.call(column) ?? width.initial).clamp(
    width.minExtent,
    width.maxExtent,
  );

  // ---- Solving --------------------------------------------------------------

  /// The last solution solved for this plan, or null before first layout.
  @internal
  MzColumnSolution? get lastSolution => _solved?.solution;

  MzColumnSolution? _slotSol;
  final List<(List<Object>, List<MzWindowSlot>)> _slotCache = [];

  /// Pre-resolved window cell descriptors for `(solution, ids)`, memoized
  /// across the active window slices so every row in a frame avoids per-cell
  /// map lookups.
  @internal
  List<MzWindowSlot> windowSlotsOf(
    MzColumnSolution solution,
    List<Object> ids,
  ) {
    if (identical(solution, _slotSol)) {
      for (final (k, v) in _slotCache) {
        if (identical(k, ids)) return v;
      }
    } else {
      _slotSol = solution;
      _slotCache.clear();
    }
    final hasMin = hasMinimized;
    final built = [
      for (final id in ids)
        if (columnById(id) case final c?)
          (
            column: c,
            region: solution.regionOf(id),
            width: solution.widthById[id] ?? 0,
            minimized:
                (hasMin && isMinimized(id)) ||
                solution.budgetMinimizedIds.contains(id),
          ),
    ];
    if (_slotCache.length >= 3) _slotCache.removeAt(0);
    _slotCache.add((ids, built));
    return built;
  }

  /// The widths and regions of the columns at [viewportWidth], with the
  /// [MzColumnWidth.fit] columns at the widths [fit] measures and the
  /// [preview]'s drag shown: the same solution for the same width and
  /// preview (the rows of a frame share one).
  MzColumnSolution solve(double viewportWidth) =>
      _solvedAt(viewportWidth).solution;

  _MzSolved _solvedAt(double viewportWidth) {
    final shown = preview?.value;
    bool same(_MzSolved? solved) =>
        solved != null &&
        solved.width == viewportWidth &&
        MzColumnPreview.sameLayout(solved.preview, shown);
    final last = _solved;
    if (same(last)) return last!;
    final other = _other;
    if (same(other)) {
      _other = last;
      _solved = other;
      return other!;
    }
    _other = last;
    return _solved = _MzSolved(
      this,
      viewportWidth,
      shown,
      MzColumnWidthSolve(
        plan: this,
        viewportWidth: viewportWidth,
        fit: fit,
      ).solve(),
    );
  }

  // The last two widths (or previews) solved: the table's and one other
  // (an intrinsic size, a header building at the next width, the frame
  // before a drag's step).
  _MzSolved? _solved;
  _MzSolved? _other;

  List<MzColumn>? _displayLeaves;
  MzColumnPreview? _displayLeavesPreview;

  /// [leaves] in display region order without a viewport width (leading,
  /// leading scroll area, body/sticky, trailing scroll area, trailing).
  List<MzColumn> get displayLeaves {
    final current = preview?.value;
    if (_displayLeaves != null &&
        MzColumnPreview.sameLayout(_displayLeavesPreview, current)) {
      return _displayLeaves!;
    }
    _displayLeavesPreview = current;
    return _displayLeaves = List.unmodifiable([
      for (final c in leaves)
        if (pinOf(c) == .leading) c,
      for (final c in leaves)
        if (pinOf(c) == .leadingScrollArea) c,
      for (final c in leaves)
        if (pinOf(c)
            case .none || .leadingWhenScrolledPast || .trailingWhenScrolledPast)
          c,
      for (final c in leaves)
        if (pinOf(c) == .trailingScrollArea) c,
      for (final c in leaves)
        if (pinOf(c) == .trailing) c,
    ]);
  }

  /// [leaves] in the order they show at [viewportWidth]: leading pins, the
  /// body, trailing pins (a side's plain pins at the edge, its scroll area
  /// next to the body). The same list for the same width, as [solve]'s
  /// solution (rows ask for it as they paint).
  List<MzColumn> displayLeavesAt(double viewportWidth) {
    if (!viewportWidth.isFinite) return leaves;
    return _solvedAt(viewportWidth).display;
  }

  @override
  String toString() =>
      'MzColumnPlan(${leaves.length} of ${allLeaves.length} columns)';
}

// ---- The drag preview -----------------------------------------------------

/// What a drag in progress shows over the app's columns (screen state,
/// contract rule 2): the widths, minimized columns, order and pins of a
/// resize or a move, until it ends. A value; the table State's
/// `preview` notifier holds the current one ([MzColumnPlan.preview]),
/// and the app's columns show again once it is null.
@internal
@immutable
final class MzColumnPreview {
  /// A preview; the defaults show the app's columns.
  const MzColumnPreview({
    this.widths = const {},
    this.minimized = const {},
    this.order,
    this.pins = const {},
    this.bodyFloor,
    this.slide = const {},
    this.draggedId,
    this.dropTarget,
  });

  /// The widths of a resize in progress, by column id: they win over the
  /// app's until it ends; a minimized column's is the width of its strip
  /// a chained resize opens part way (`MzResizeBehavior.chain`).
  final Map<Object, double> widths;

  /// The columns a resize in progress minimized (true) or opened (false),
  /// by column id, over the app's [MzColumn.minimized].
  final Map<Object, bool> minimized;

  /// The leaf ids in the order a move in progress shows; null for the
  /// app's order.
  final List<Object>? order;

  /// The pins a move across regions gives, by column id.
  final Map<Object, MzColumnPin> pins;

  /// The body floor a chained resize shows (`MzColumnPlan.bodyFloor`):
  /// [double.infinity] for none (the budget's `minBody` holds); null keeps
  /// the plan's.
  final double? bodyFloor;

  /// Where the cells a move's new order put elsewhere start their slide
  /// to their places: each one's physical x offset from its new place, by
  /// column id ([MzColumnPlan.slide] eases them to 0).
  final Map<Object, double> slide;

  /// The column id currently being dragged to reorder, or null.
  final Object? draggedId;

  /// The insertion seam of an active column drag (`columnId`, whether the
  /// drop lands after it, and target [MzColumnPin]), or null when at its
  /// original place.
  final ({Object columnId, bool after, MzColumnPin pin})? dropTarget;

  /// This preview, its cells starting their slide at [slide].
  MzColumnPreview withSlide(Map<Object, double> slide) => MzColumnPreview(
    widths: widths,
    minimized: minimized,
    order: order,
    pins: pins,
    bodyFloor: bodyFloor,
    slide: slide,
    draggedId: draggedId,
    dropTarget: dropTarget,
  );

  /// Whether this preview introduces no column layout change (empty
  /// [widths], [minimized], [pins], and null [order] and [bodyFloor]), such
  /// as a non-displacing column drag that only carries [draggedId] and
  /// [dropTarget].
  bool get hasNoLayoutChange =>
      widths.isEmpty &&
      minimized.isEmpty &&
      order == null &&
      pins.isEmpty &&
      bodyFloor == null;

  /// Whether [a] and [b] produce the same column layout, treating null and a
  /// layout-empty preview ([hasNoLayoutChange]) as equivalent.
  static bool sameLayout(MzColumnPreview? a, MzColumnPreview? b) {
    if (identical(a, b)) return true;
    if (a == null) return b!.hasNoLayoutChange;
    if (b == null) return a.hasNoLayoutChange;
    return a.sameDragAs(b);
  }

  /// Whether this preview shows the same drag as [other] (its slide
  /// aside): the same widths, minimized columns, order and pins objects
  /// and body floor, so a plan's solution of one is the other's.
  bool sameDragAs(MzColumnPreview? other) => other == null
      ? hasNoLayoutChange
      : (identical(widths, other.widths) ||
                (widths.isEmpty && other.widths.isEmpty)) &&
            (identical(minimized, other.minimized) ||
                (minimized.isEmpty && other.minimized.isEmpty)) &&
            identical(order, other.order) &&
            (identical(pins, other.pins) ||
                (pins.isEmpty && other.pins.isEmpty)) &&
            bodyFloor == other.bodyFloor;

  @override
  String toString() =>
      'MzColumnPreview(widths: $widths, minimized: $minimized, '
      'order: $order, pins: $pins, bodyFloor: $bodyFloor)';
}

// ---- Width helpers ---------------------------------------------------------

/// Widths closer than this count as equal.
@internal
const double mzWidthEpsilon = 0.01;

/// Cells whose widths sum to within this of their viewport fill it.
@internal
const double mzWidthTolerance = 1e-6;

/// Resolves the flex cells of [widths] (the NaNs) into [space]; returns
/// the space they take. [flexAt] gives cell `i`'s spec, and [skip] leaves
/// cells out of the pixel snapping.
///
/// Every flex cell takes its share of [space] by flex units within its
/// bounds, the CSS flexbox way: while shares break bounds, the side that
/// breaks them most freezes at its bounds and the other cells share what
/// is left, so the widths do not depend on the cells' order. The cells
/// left free end on whole logical pixels from the start of the run, and
/// the last one takes what is left, so together they fill [space] exactly.
@internal
double mzResolveFlex(
  Float64List widths,
  MzFlexColumnWidth Function(int index) flexAt,
  double space, {
  bool Function(int index)? skip,
  bool snap = true,
}) {
  final count = widths.length;
  double fillMins(double settled) {
    var total = settled;
    for (var i = 0; i < count; i++) {
      if (widths[i].isNaN) total += widths[i] = flexAt(i).minExtent;
    }
    return total;
  }

  num sumUnits() {
    num u = 0;
    for (var i = 0; i < count; i++) {
      if (widths[i].isNaN) u += flexAt(i).flex;
    }
    return u;
  }

  if (!space.isFinite || space <= 0) return fillMins(0);
  var units = sumUnits();
  // A cell held at its bound takes it in place of its NaN.
  var settled = 0.0;
  while (units > 0) {
    final free = space - settled;
    var violation = 0.0;
    for (var i = 0; i < count; i++) {
      if (!widths[i].isNaN) continue;
      final w = flexAt(i);
      final share = free * w.flex / units;
      violation += share.clamp(w.minExtent, w.maxExtent) - share;
    }
    if (!violation.isFinite || violation.abs() < mzWidthTolerance) break;
    final mins = violation > 0;
    var froze = false;
    for (var i = 0; i < count; i++) {
      if (!widths[i].isNaN) continue;
      final w = flexAt(i);
      final share = free * w.flex / units;
      if (mins ? share < w.minExtent : share > w.maxExtent) {
        settled += widths[i] = mins ? w.minExtent : w.maxExtent;
        froze = true;
      }
    }
    if (!froze) break;
    units = sumUnits();
  }
  if (units <= 0) return fillMins(settled);
  var lastFree = count - 1;
  while (lastFree >= 0 && !widths[lastFree].isNaN) {
    lastFree--;
  }
  if (lastFree < 0) return settled;
  final free = space - settled;
  var edge = 0.0;
  var exact = 0.0;
  var shared = 0.0;
  for (var i = 0; i < count; i++) {
    if (skip?.call(i) ?? false) continue;
    final width = widths[i];
    if (!width.isNaN) {
      edge += width;
      exact += width;
      continue;
    }
    final w = flexAt(i);
    final raw = (free * w.flex / units).clamp(w.minExtent, w.maxExtent);
    exact += raw;
    final resolved = !snap
        ? raw
        : (i == lastFree ? free - shared : exact.roundToDouble() - edge).clamp(
            w.minExtent,
            w.maxExtent,
          );
    widths[i] = resolved;
    edge += resolved;
    shared += resolved;
  }
  return settled + shared;
}

/// A plan's solution of one width and preview, and the display order it
/// gives.
class _MzSolved {
  _MzSolved(this.plan, this.width, this.preview, this.solution)
    : leaves = plan.leaves;

  final MzColumnPlan plan;
  final double width;
  final MzColumnPreview? preview;
  final MzColumnSolution solution;
  final List<MzColumn> leaves;

  late final List<MzColumn> display = () {
    final result = solution;
    if (result.leadingIds.isEmpty && result.trailingIds.isEmpty) return leaves;
    final byId = plan._byId;
    return List<MzColumn>.unmodifiable([
      for (final id in result.leadingIds) ?byId[id],
      for (final id in result.bodyIds) ?byId[id],
      for (final id in result.trailingIds) ?byId[id],
    ]);
  }();
}

/// The plan of a table's columns ([MzColumnPlan]), mixed into the table's
/// State as `EditableTextState` mixes in its role parts: the plan of
/// `MzSliverTable.columns` and `MzSliverTable.pinning` with the checkbox
/// and handle columns, the previews and slides of the column sessions,
/// and the fit columns' widths measured in the table's text (R12).
@internal
mixin MzColumnPlanning
    on
        State<MzSliverTable>,
        MzRowExpansion,
        MzColumnStripSession,
        MzColumnResizeSession,
        MzColumnMoveSession,
        MzRowReorderSession {
  /// The rows stamp: bumped when the rows may have changed.
  int get generation;

  /// The table's laid-out texts, which the fit columns measure through.
  MzTextCache get textCache;

  /// The rows' text style and its scale.
  TextStyle get textStyle;
  TextScaler get textScaler;

  /// The table's controller, whose cursor and draft an edit follows.
  MzTableController get controller;

  /// The checkbox column's painter: the table's settings when a row
  /// paints (a tear-off, equal for the State's life, so the plan keeps it).
  void paintCheckbox(Canvas canvas, Rect rect, int row);

  MzColumnPlan? _plan;

  /// The value of the app's columns the plan was made of: every node,
  /// groups and leaves in their order ([_nodesOf]), so a column added,
  /// removed or moved in the app's list, in place too, makes a new plan.
  List<MzColumnNode> _planNodes = const [];

  /// The nodes of the app's columns the plan was made of: a new list only
  /// when they change (`MzTableScope.columns`).
  List<MzColumnNode> get planNodes => _planNodes;
  MzCheckboxColumn? _planCheckbox;
  bool _planHandle = false;

  /// Each fit column's title look ([_fitLooks]) the plan was made with.
  List<(MzSortOrder?, bool)>? _planFit;

  /// The fit columns' sample widths and the rows stamp they were measured
  /// at: measured with each new plan and as the stamp moves (the
  /// off-screen pass that re-reads heights, contract A6); the rows on
  /// screen are measured on every build ([_fitWidths]). Stored as plain
  /// widths so no delegate or measurer is ever retained across rebuilds.
  (int, Map<Object, double>)? _planSample;

  /// The widths the plan's fit columns take: the widest of their sample
  /// and of the rows on screen, measured on every build ([_fitWidths]).
  Map<Object, double>? _planWidths;

  @override
  MzColumnPlan get columnPlan => _plan!;

  /// The theme, text style, text scaler and direction the fit columns were
  /// measured in: a new border only (lines the rows paint, never measure)
  /// keeps the plan.
  (MzTableThemeData, TextStyle, TextScaler, TextDirection)? _planLook;

  @override
  void dispose() {
    _planSample = null;
    _plan = null;
    _planWidths = null;
    _planLook = null;
    super.dispose();
  }

  /// Every node of [columns], each group before its children.
  static List<MzColumnNode> _nodesOf(List<MzColumnNode> columns) => [
    for (final node in columns) ...[
      node,
      if (node case MzColumnGroup(:final children)) ..._nodesOf(children),
    ],
  ];

  /// The title look each fit column of [nodes] is measured with, as
  /// values: its title's style follows its sort order and the indicator's
  /// room whether it sorts (the 1.x table measured both), so a new sort
  /// measures the fit columns again, and new sort settings (a new
  /// `canSort` closure) with the same answers measure nothing.
  List<(MzSortOrder?, bool)> _fitLooks(List<MzColumnNode> nodes) {
    final sorting = widget.sorting;
    return [
      for (final node in nodes)
        if (node case MzColumn(width: MzFitColumnWidth()) when !node.hidden)
          (sorting?.orderOf(node.id), sorting?.sorts(node) ?? false),
    ];
  }

  /// The width each fit column of [nodes] takes now: the widest of its
  /// sample ([sample]) and of its data rows on screen (and those the
  /// delegate names), measured again on every build, as
  /// `IntrinsicColumnWidth` measures on every layout (rule A9-6: whatever
  /// the rows stamp says, a value that grew on screen is never cut).
  Map<Object, double> _fitWidths(
    List<MzColumnNode> nodes,
    Map<Object, double> sample,
  ) => {
    for (final node in nodes)
      if (node case MzColumn(width: final MzFitColumnWidth width)
          when !node.hidden)
        node.id: math.max(
          sample[node.id] ?? 0,
          width.padding +
              _measurer(
                node,
                mzUserFitRows(widget.delegate, node.id, rowsInView),
              ),
        ),
  };

  static bool _sameNodes(List<MzColumnNode> a, List<MzColumnNode> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!identical(a[i], b[i])) return false;
    }
    return true;
  }

  /// The cursor or the draft moved: the table builds again only when the
  /// column an edit is open in changed (the marks carry the cursor and a
  /// gone row's stand-in themselves, `MzCursorRangeMarks`).
  void editMoved() {
    if (_editedColumn != _plan?.editedColumn) setState(resolveColumnPlan);
  }

  /// The column an edit is open in, which a minimizeFirst pin budget never
  /// minimizes (as in the 1.x table): the active cursor's
  /// column while the draft holds it (or its row just appeared, before
  /// `MzTableKeys.didUpdateWidget` seeds the draft). Null without such a
  /// budget, so an edit opening or closing makes no plan of its own then.
  Object? get _editedColumn {
    if (widget.editing == null ||
        !(widget.pinning?.budget?.minimizeFirst ?? false)) {
      return null;
    }
    final at = controller.cursor.value;
    final id = at?.column;
    if (at == null || !at.active || id == null) return null;
    if (controller.draft.cell?.column == id) return id;
    return MzScreenPointer.cursor(at).rowIn(widget.delegate) != null
        ? id
        : null;
  }

  /// The plan of [MzSliverTable.columns] and [MzSliverTable.pinning], kept
  /// while what it is made of is equal by value: the app's columns (each
  /// node, [_nodesOf]), the pin settings (`==`), the checkbox column and
  /// row handle, the table's screen state (the open edit's column, the
  /// opened strips), and with fit columns their title looks and their
  /// widths measured now ([_fitWidths]), the theme but its border and the
  /// text style.
  /// True when it made a new plan: the one answer to "the columns
  /// changed" (an app that edits its list in place included).
  @override
  bool resolveColumnPlan() {
    final plan = _plan;
    final columns = widget.columns;
    final nodes = _nodesOf(columns);
    final pinning = widget.pinning;
    final checkbox = widget.selection?.checkboxColumn;
    final handle = showsRowHandle;
    final edited = _editedColumn;
    final looks = _fitLooks(nodes);
    final fit = looks.isEmpty ? null : looks;
    final scaler = textScaler;
    final direction = Directionality.of(context);
    final look = _planLook;
    final kept =
        plan != null &&
        look != null &&
        theme.equalsButBorder(look.$1) &&
        textStyle == look.$2 &&
        scaler == look.$3 &&
        direction == look.$4 &&
        plan.editedColumn == edited &&
        _sameNodes(_planNodes, nodes) &&
        checkbox == _planCheckbox &&
        handle == _planHandle &&
        plan.pinning == pinning &&
        identical(plan.slide, columnSlide) &&
        identical(plan.budgetOpened, budgetOpened) &&
        listEquals(fit, _planFit);
    // The new columns plan before their fit widths are measured, so the
    // measure reads them (the first data column takes the tree's indent
    // and marker, `MzRowExpansion.disclosureRoom`); the plan solves its
    // fit widths only as the rows lay out ([MzColumnPlan.fit]).
    var widths = const <Object, double>{};
    MzColumnPlan planned() => MzColumnPlan.previewed(
      withRowHandle(
        checkbox == null
            ? columns
            : mzWithCheckboxColumn(columns, checkbox, paintCheckbox),
      ),
      pinning: pinning,
      fit: fit == null ? null : (column) => widths[column.id],
      preview: columnPreview,
      budgetOpened: budgetOpened,
      editedColumn: edited,
      slide: columnSlide,
    );
    final prev = _plan;
    if (!kept) _plan = planned();
    try {
      if (fit == null) {
        _planSample = null;
      } else {
        final sampled = switch (_planSample) {
          (final at, final sample) when kept && at == generation => sample,
          _ => {
            for (final m in [mzFitWidthOf(widget.delegate, _measurer)])
              for (final n in nodes)
                if (n case MzColumn(width: MzFitColumnWidth()) when !n.hidden)
                  n.id: m(n) ?? 0,
          },
        };
        _planSample = (generation, sampled);
        widths = _fitWidths(nodes, sampled);
      }
    } catch (_) {
      _plan = prev;
      rethrow;
    }
    if (kept && mapEquals(widths, _planWidths)) return false;
    if (!_sameNodes(_planNodes, nodes)) _planNodes = nodes;
    _planCheckbox = checkbox;
    _planHandle = handle;
    _planFit = fit;
    _planWidths = widths;
    _planLook = (theme, textStyle, scaler, direction);
    if (kept) _plan = planned();
    reconcileResize();
    reconcileMove();
    return true;
  }

  /// The data rows that show, first and last (`MzTableViewClient`).
  ({int first, int last})? get rowsInView;

  /// The widest content of [column]'s rows in view: a fit by the user.
  @override
  double contentWidthOf(MzColumn column) =>
      _measurer(column, mzUserFitRows(widget.delegate, column.id, rowsInView));

  /// The widest content of a column's given rows, measured in the table's
  /// text: a fit column's width and a fit by the user.
  double Function(MzColumn column, Iterable<int> rows) get _measurer {
    final plan = _plan;
    final geometry = plan == null || widget.mergedCells?.columnSpan == null
        ? null
        : MzCellGeometry.maybeOf(widget.mergedCells, widget.delegate, plan);
    return mzColumnMeasurer(
      rows: widget.delegate,
      cache: textCache,
      theme: theme,
      textStyle: textStyle,
      direction: Directionality.of(context),
      scaler: textScaler,
      leadOf: disclosureRoom,
      skipCell: geometry == null
          ? null
          : (row, column) {
              final starts = geometry.startsOf(row);
              if (starts == null) return false;
              final cols = geometry.leavesFor(null);
              final at = cols.indexWhere((c) => c.id == column.id);
              if (at < 0) return false;
              if (starts[at] != at) return true;
              return at + 1 < starts.length && starts[at + 1] == at;
            },
      sorting: widget.sorting,
    );
  }
}
