/// @docImport 'package:flutter/rendering.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
library;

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

/// Signature for a callback that measures the content width of an
/// [MzColumnWidth.fit] column ([MzColumnPlan.fit]).
///
/// Returning `null` falls back to [MzFitColumnWidth.initial].
typedef MzFitWidthOf = double? Function(MzColumn column);

/// Pre-resolved window cell descriptor cached by [MzColumnPlan.windowSlotsOf].
@internal
typedef MzWindowSlot = ({
  MzColumn column,
  MzColumnPin region,
  double width,
  bool minimized,
});

/// Default logical-pixel width (`44.0`) of a minimized column strip when
/// [MzTablePinning.minimizedExtent] is `null`.
@internal
const double kMzMinimizedColumnExtent = 44;

/// Immutable layout model derived from a table's [columns], [pinning]
/// configuration, and optional [fit] measurer.
///
/// Calling [solve] resolves concrete pixel widths and pinned regions for a
/// given viewport width, similar to how [RenderTable] resolves
/// [TableColumnWidth] specifications on each layout pass. Each [MzColumnPlan]
/// memoizes its two most recent `(viewportWidth, preview)` solutions so every
/// row in a frame shares a single [MzColumnSolution].
///
/// ```dart
/// final plan = MzColumnPlan(
///   const [
///     MzColumn(id: 'id', title: 'ID', width: MzColumnWidth.fixed(64)),
///     MzColumn(id: 'name', title: 'Name', width: MzColumnWidth.flex()),
///   ],
/// );
/// final solution = plan.solve(600);
/// final nameWidth = solution.widthById['name']; // 536.0
/// ```
///
/// See also:
///
///  * [MzColumnSolution], the solved geometry returned by [solve].
///  * [MzColumnWidth], the column width specifications resolved by this plan.
///  * [MzTablePinning], which configures pinned regions and pin budgets.
class MzColumnPlan {
  /// Creates an [MzColumnPlan] for [columns] with optional [pinning] and [fit]
  /// measurement callback.
  ///
  /// In debug mode, throws a [FlutterError] if two leaf columns in [columns]
  /// share the same [MzColumn.id].
  MzColumnPlan(
    List<MzColumnNode> columns, {
    MzTablePinning? pinning,
    MzFitWidthOf? fit,
  }) : this.previewed(columns, pinning: pinning, fit: fit);

  /// Creates an [MzColumnPlan] augmented with transient table screen state
  /// such as drag [preview], [budgetOpened], [editedColumn], and [slide].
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

  /// Unmodifiable column tree of [MzColumn] and [MzColumnGroup] nodes,
  /// including hidden columns.
  final List<MzColumnNode> columns;

  /// Unmodifiable list of all leaf [MzColumn] nodes in depth-first order,
  /// including hidden columns.
  final List<MzColumn> allLeaves;

  /// The table's pinning configuration (pin budget, scroll-area extents, and
  /// minimized strip width), or `null` when pinning options are at defaults.
  final MzTablePinning? pinning;

  /// Callback that returns measured pixel widths for [MzColumnWidth.fit]
  /// columns during [solve], or `null` to keep [MzFitColumnWidth.initial].
  final MzFitWidthOf? fit;

  /// Listenable drag preview exposing transient resize widths, minimized
  /// overrides, reorder order, and cross-region pins while a drag is active.
  @internal
  final ValueListenable<MzColumnPreview?>? preview;

  /// Budget-minimized column ids opened from their strips, ordered oldest to
  /// most recently opened.
  @internal
  final List<Object> budgetOpened;

  /// Identifier of the column currently hosting an open cell editor, protected
  /// from [MzPinBudget.minimizeFirst], or `null` when none applies.
  @internal
  final Object? editedColumn;

  /// The body width floor from [MzPinBudget.bodyFloor], or `null` when unset.
  @internal
  double? get bodyFloor => pinBudget?.bodyFloor;

  /// Progress animation (`0.0` to `1.0`) easing displaced columns to their new
  /// positions during a column reorder drag, or `null` outside a table.
  @internal
  final Animation<double>? slide;

  /// Returns the current physical x-offset for column [id] during a reorder
  /// slide animation, eased from [MzColumnPreview.slide] toward `0.0`.
  @internal
  double slideOf(Object id) {
    final from = preview?.value?.slide[id];
    final slide = this.slide;
    return from == null || slide == null ? 0 : from * (1 - slide.value);
  }

  /// Equivalent plan without [preview], used to compute drag geometry against
  /// the application's committed column order.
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

  /// The pin budget from [MzTablePinning.budget], or `null` if unconstrained.
  MzPinBudget? get pinBudget => pinning?.budget;

  /// The leading scroll-area cap from [MzTablePinning.leadingExtent], or
  /// `null` if uncapped.
  MzPinExtent? get leadingScrollAreaExtent => pinning?.leadingExtent;

  /// The trailing scroll-area cap from [MzTablePinning.trailingExtent], or
  /// `null` if uncapped.
  MzPinExtent? get trailingScrollAreaExtent => pinning?.trailingExtent;

  /// The scroll-area sizing mode from [MzTablePinning.fit], defaulting to
  /// [MzScrollAreaFit.content].
  MzScrollAreaFit get scrollAreaFit => pinning?.fit ?? .content;

  /// The leading scroll-area sizing mode override from
  /// [MzTablePinning.leadingFit], or `null` to inherit [scrollAreaFit].
  MzScrollAreaFit? get leadingScrollAreaFit => pinning?.leadingFit;

  /// The trailing scroll-area sizing mode override from
  /// [MzTablePinning.trailingFit], or `null` to inherit [scrollAreaFit].
  MzScrollAreaFit? get trailingScrollAreaFit => pinning?.trailingFit;

  /// The logical-pixel width of a minimized column strip, from
  /// [MzTablePinning.minimizedExtent] or `44.0` by default.
  double get minimizedExtent =>
      pinning?.minimizedExtent ?? kMzMinimizedColumnExtent;

  /// Returns the effective minimum body width permitted by [budget] at
  /// [width], lowered to the active floor when [MzPinBudget.collapsibleBody]
  /// is enabled.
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

  /// Unmodifiable list of visible leaf columns in display order.
  ///
  /// Excludes columns marked [MzColumn.hidden] and columns hidden by collapsed
  /// [MzColumnGroup]s. Reflects the transient drag order while a column
  /// reorder preview is active.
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

  /// Lazily memoized map of visible leaf columns keyed by [MzColumn.id].
  @internal
  Map<Object, MzColumn> get leavesById => _leavesById;
  late final Map<Object, MzColumn> _leavesById = {
    for (final c in _leaves) c.id: c,
  };

  /// Lazily memoized map of visible leaf column indices in [leaves] order,
  /// keyed by [MzColumn.id].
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

  /// The largest declared [MzColumn.headerExtent] across [leaves] before text
  /// scaling, or `0` when none is declared.
  late final double headerExtent = leaves.fold(
    0,
    (most, c) => math.max(most, c.headerExtent ?? 0),
  );

  /// Whether any visible leaf column in [leaves] merges equal adjacent cells
  /// ([MzColumn.spansRows]).
  late final bool spansRows = leaves.any((c) => c.spansRows);

  /// Whether any visible leaf column displays row numbers
  /// ([MzColumn.rowNumberStart]).
  @internal
  late final bool hasRowNumber = leaves.any((c) => c.rowNumberStart != null);

  /// Whether any visible leaf column provides [MzColumn.semanticsText].
  @internal
  late final bool hasSemanticsText = leaves.any((c) => c.semanticsText != null);

  /// Whether any visible leaf column declares [MzColumn.headerTooltip] or is
  /// explicitly [MzColumn.minimized].
  @internal
  late final bool headerTips = _leaves.any(
    (c) => c.headerTooltip != null || c.minimized,
  );

  /// Whether any leaf column in [allLeaves] has [MzColumn.minimized] set to
  /// `true`.
  @internal
  bool get hasMinimized => allLeaves.any((c) => c.minimized);

  /// Whether any visible leaf column mounts widget cells via
  /// [MzColumn.cellBuilder].
  @internal
  late final bool hasWidgetColumns = _leaves.any((c) => c.cellBuilder != null);

  /// The first top-level [MzColumnGroup] in [columns], or `null` when columns
  /// are flat.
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

  /// Unmodifiable list of visible leaf columns in the application's committed
  /// order, ignoring any active drag preview.
  @internal
  List<MzColumn> get appLeaves => _leaves;

  /// Returns the leaf [MzColumn] with [id] (including hidden columns), or
  /// `null` if no column has that identifier.
  MzColumn? columnById(Object id) => _byId[id];

  /// Returns the id of the visible column at physical horizontal offset [dx]
  /// within a row of [width], or `null` when [dx] is outside `[0, width)` or
  /// does not hit a column.
  ///
  /// Accounts for [textDirection] (defaulting to [TextDirection.ltr]), body
  /// [scroll], [leadingScrollAreaScroll], [trailingScrollAreaScroll], and
  /// sticky scrolled-past columns.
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

  /// Returns the active [MzColumnPin] for [column], reflecting any active
  /// cross-region reorder preview override.
  MzColumnPin pinOf(MzColumn column) =>
      preview?.value?.pins[column.id] ?? column.pin;

  /// Returns whether column [id] is minimized by an active resize preview or by
  /// [MzColumn.minimized].
  ///
  /// Columns minimized dynamically by a pin budget at a specific viewport width
  /// are instead listed in [MzColumnSolution.budgetMinimizedIds].
  bool isMinimized(Object id) =>
      preview?.value?.minimized[id] ?? _byId[id]?.minimized ?? false;

  /// Returns the transient width override for column [id] from an active resize
  /// preview, or `null` when none applies.
  @internal
  double? previewWidthOf(Object id) => preview?.value?.widths[id];

  /// Returns whether the collapsible [MzColumnGroup] with [id] is expanded, or
  /// `true` for non-collapsible groups or unrecognized ids.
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

  // Returns ids of leaf columns hidden by closed collapsible groups. Nested
  // collapsible subtrees collapse with a collapsed parent; non-collapsible
  // sub-bands still evaluate their leaves' groupShow.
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

  /// Map of each leaf column id to its immediate parent [MzColumnGroup.id], or
  /// `null` for top-level columns.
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

  /// Maximum [MzColumnGroup] nesting depth across visible [leaves].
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

  /// Returns the clamped pixel width for a [MzColumnWidth.fit] [column] using
  /// [fit] or [MzFitColumnWidth.initial].
  @internal
  static double fitWidthOf(
    MzColumn column,
    MzFitColumnWidth width,
    MzFitWidthOf? fit,
  ) {
    final raw = fit?.call(column);
    final w = raw != null && raw.isFinite && raw >= 0 ? raw : width.initial;
    return w.clamp(width.minExtent, width.maxExtent);
  }

  // ---- Solving --------------------------------------------------------------

  /// The most recently computed [MzColumnSolution], or `null` before the first
  /// [solve] call.
  @internal
  MzColumnSolution? get lastSolution => _solved?.solution;

  MzColumnSolution? _slotSol;
  final List<(List<Object>, List<MzWindowSlot>)> _slotCache = [];

  /// Returns memoized [MzWindowSlot] descriptors for `(solution, ids)` so rows
  /// in a frame avoid repeated per-cell lookups.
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

  /// Resolves column widths and pinned regions at [viewportWidth].
  ///
  /// Measures [MzColumnWidth.fit] columns through [fit] and applies any active
  /// drag preview. Caches the two most recent `(viewportWidth, preview)`
  /// solutions so all rows in a frame share a single [MzColumnSolution].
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

  /// Unmodifiable list of visible [leaves] grouped in display region order
  /// (leading, leading scroll area, body and scrolled-past, trailing scroll
  /// area, trailing) without solving against a viewport width.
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

  /// Returns an unmodifiable list of visible [leaves] in solved display order
  /// at [viewportWidth] (leading pins, body, trailing pins).
  ///
  /// Returns [leaves] directly when [viewportWidth] is non-finite. Cached
  /// alongside [solve] so repeated calls for the same width share the same list
  /// instance.
  List<MzColumn> displayLeavesAt(double viewportWidth) {
    if (!viewportWidth.isFinite) return leaves;
    return _solvedAt(viewportWidth).display;
  }

  @override
  String toString() =>
      'MzColumnPlan(${leaves.length} of ${allLeaves.length} columns)';
}

// ---- The drag preview -----------------------------------------------------

/// Immutable snapshot of transient drag state overlaid on an [MzColumnPlan]
/// while a column resize or reorder drag is in progress.
@internal
@immutable
final class MzColumnPreview {
  /// Creates an [MzColumnPreview] with optional transient layout overrides.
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

  /// Transient pixel widths by column id during an active resize drag.
  final Map<Object, double> widths;

  /// Transient minimized overrides by column id during a chained resize drag.
  final Map<Object, bool> minimized;

  /// Transient leaf column id order during a reorder drag, or `null` to keep
  /// the application's order.
  final List<Object>? order;

  /// Transient cross-region pin overrides by column id during a reorder drag.
  final Map<Object, MzColumnPin> pins;

  /// Transient body floor during a chained resize drag, `double.infinity` to
  /// clear it, or `null` to inherit [MzColumnPlan.bodyFloor].
  final double? bodyFloor;

  /// Initial physical x-offsets by column id for reorder slide animations.
  final Map<Object, double> slide;

  /// Identifier of the column currently being dragged to reorder, or `null`.
  final Object? draggedId;

  /// Active insertion seam record for a column drag, or `null` when at the
  /// column's original position.
  final ({Object columnId, bool after, MzColumnPin pin})? dropTarget;

  /// Returns a copy of this preview with [slide] replaced.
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

  /// Whether this preview introduces no layout changes (empty [widths],
  /// [minimized], [pins], and `null` [order] and [bodyFloor]).
  bool get hasNoLayoutChange =>
      widths.isEmpty &&
      minimized.isEmpty &&
      order == null &&
      pins.isEmpty &&
      bodyFloor == null;

  /// Returns whether [a] and [b] produce the same column layout, treating
  /// `null` and a layout-empty preview as equivalent.
  static bool sameLayout(MzColumnPreview? a, MzColumnPreview? b) {
    if (identical(a, b)) return true;
    if (a == null) return b!.hasNoLayoutChange;
    if (b == null) return a.hasNoLayoutChange;
    return a.sameDragAs(b);
  }

  /// Returns whether this preview matches [other]'s layout-affecting fields
  /// (ignoring [slide]).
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

/// Minimum pixel delta (`0.01`) below which two widths are treated as equal.
@internal
const double mzWidthEpsilon = 0.01;

/// Floating-point tolerance (`1e-6`) for comparing summed widths against a
/// viewport extent.
@internal
const double mzWidthTolerance = 1e-6;

/// Resolves [double.nan] flex slots in [widths] across [space] using CSS
/// flexbox
/// bound-freezing rules and returns the total allocated width.
///
/// Calls [flexAt] for each flex slot's specification, excludes slots matching
/// [skip] from pixel snapping, and snaps edges to whole logical pixels when
/// [snap] is `true`.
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

// Cached solution and display-ordered leaves for a single width and preview.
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

/// State mixin on [MzSliverTable] that builds and caches the table's
/// [MzColumnPlan] from its columns, pinning, selection checkbox, row drag
/// handle, and measured fit widths.
@internal
mixin MzColumnPlanning
    on
        State<MzSliverTable>,
        MzRowExpansion,
        MzColumnStripSession,
        MzColumnResizeSession,
        MzColumnMoveSession,
        MzRowReorderSession {
  /// The current row-generation stamp incremented when row data may have
  /// changed.
  int get generation;

  /// The table's shared text paragraph cache used for fit-column measurement.
  MzTextCache get textCache;

  /// The resolved body row text style.
  TextStyle get textStyle;

  /// The ambient text scaler for the table.
  TextScaler get textScaler;

  /// The table's controller tracking cursor and active edit draft state.
  MzTableController get controller;

  /// Paints the selection checkbox column cell at [rect] for data [row].
  void paintCheckbox(Canvas canvas, Rect rect, int row);

  MzColumnPlan? _plan;

  // Flattened node snapshot of the application's column tree used for identity
  // comparison across rebuilds.
  List<MzColumnNode> _planNodes = const [];

  /// The flattened list of column nodes from which the current [columnPlan] was
  /// built.
  List<MzColumnNode> get planNodes => _planNodes;
  MzCheckboxColumn? _planCheckbox;
  bool _planHandle = false;

  // Sort-order and sortability snapshot for fit columns in the current plan.
  List<(MzSortOrder?, bool)>? _planFit;

  // Cached sample widths for fit columns paired with the generation stamp at
  // which they were measured.
  (int, Map<Object, double>)? _planSample;

  // Final merged fit widths (max of sample and visible rows) for the current
  // plan.
  Map<Object, double>? _planWidths;

  @override
  MzColumnPlan get columnPlan => _plan!;

  /// The current [MzColumnPlan], or `null` before the first plan is computed
  /// or after disposal.
  MzColumnPlan? get activeColumnPlan => _plan;

  // Visual inputs affecting fit-width measurement (theme excluding border,
  // textStyle, textScaler, and TextDirection).
  (MzTableThemeData, TextStyle, TextScaler, TextDirection)? _planLook;

  @override
  void dispose() {
    _planSample = null;
    _plan = null;
    _planWidths = null;
    _planLook = null;
    super.dispose();
  }

  // Returns all column nodes in pre-order (each group before its children).
  static List<MzColumnNode> _nodesOf(List<MzColumnNode> columns) => [
    for (final node in columns) ...[
      node,
      if (node case MzColumnGroup(:final children)) ..._nodesOf(children),
    ],
  ];

  // Extracts (sortOrder, sortable) tuples for visible fit columns.
  List<(MzSortOrder?, bool)> _fitLooks(List<MzColumnNode> nodes) {
    final sorting = widget.sorting;
    return [
      for (final node in nodes)
        if (node case MzColumn(width: MzFitColumnWidth()) when !node.hidden)
          (sorting?.orderOf(node.id), sorting?.sorts(node) ?? false),
    ];
  }

  double? _fitScrollOffset;

  double _currentVerticalOffset() {
    final scrollable = Scrollable.maybeOf(context, axis: Axis.vertical);
    if (scrollable == null) return 0;
    return scrollable.position.hasPixels
        ? scrollable.position.pixels
        : (scrollable.widget.controller?.initialScrollOffset ?? 0.0);
  }

  ({int first, int last})? _effectiveFitView() {
    final offset = _currentVerticalOffset();
    final anchor = _fitScrollOffset ??= offset;
    if ((offset - anchor).abs() > 1.0) return null;
    if (rowsInView case final view?) return view;
    final count = widget.delegate.rowCount;
    if (count <= 0 || !offset.isFinite || offset <= 0) return null;
    final extent = widget.itemExtent ?? theme.rowHeight;
    if (!extent.isFinite || extent <= 0) return null;
    final first = (offset / extent).floor().clamp(0, count - 1);
    final last = math.min(count - 1, first + 24);
    return (first: first, last: last);
  }

  // Computes current fit widths as the max of sampled and visible row widths.
  Map<Object, double> _fitWidths(
    List<MzColumnNode> nodes,
    Map<Object, double> sample,
  ) {
    final view = _effectiveFitView();
    return {
      for (final node in nodes)
        if (node case MzColumn(width: final MzFitColumnWidth width)
            when !node.hidden)
          node.id: math.max(
            sample[node.id] ?? 0,
            width.padding +
                _measurer(
                  node,
                  mzUserFitRows(widget.delegate, node.id, view),
                ),
          ),
    };
  }

  /// Invalidates cached `MzColumnWidth.fit` measurements (e.g. after system
  /// fonts finish loading), returning whether this table has any `fit` columns.
  @protected
  bool invalidateFitWidths() {
    _planSample = null;
    _planLook = null;
    return _planFit != null;
  }

  static bool _sameNodes(List<MzColumnNode> a, List<MzColumnNode> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!identical(a[i], b[i])) return false;
    }
    return true;
  }

  /// Rebuilds [columnPlan] if the column hosting an active edit has changed.
  void editMoved() {
    if (_editedColumn != _plan?.editedColumn) setState(resolveColumnPlan);
  }

  // Returns the edited column id protected from minimizeFirst budgets, or null.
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
    final fitKept =
        look != null &&
        theme.equalsButBorder(look.$1) &&
        textStyle == look.$2 &&
        scaler == look.$3 &&
        direction == look.$4 &&
        listEquals(fit, _planFit);
    final kept =
        plan != null &&
        fitKept &&
        plan.editedColumn == edited &&
        _sameNodes(_planNodes, nodes) &&
        checkbox == _planCheckbox &&
        handle == _planHandle &&
        plan.pinning == pinning &&
        identical(plan.slide, columnSlide) &&
        identical(plan.budgetOpened, budgetOpened);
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
          (final at, final sample) when fitKept && at == generation => sample,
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

  /// The inclusive `(first, last)` range of currently visible data row indices,
  /// or `null` before rows are laid out.
  ({int first, int last})? get rowsInView;

  @override
  double contentWidthOf(MzColumn column) =>
      _measurer(column, mzUserFitRows(widget.delegate, column.id, rowsInView));

  // Builds a column measurer bound to the table's current delegate, text cache,
  // theme, and merged-cell geometry.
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
