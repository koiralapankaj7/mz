import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:mz_table/src/cells/mz_cell_style.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/columns/mz_column_plan.dart';
import 'package:mz_table/src/columns/mz_column_width.dart';
import 'package:mz_table/src/pinning/mz_pin_budget.dart';
import 'package:mz_table/src/pinning/mz_table_pinning.dart';
import 'package:mz_table/src/theme/mz_table_border.dart';

// Resolution algorithm, for a single column set at one viewport width:
//
//   Width solve — classify each column by its resolved pin (its
//             MzColumnPin at the viewport width; scrolled-past columns lay
//             out in the body, their stickiness is paint-time), then
//             resolve fixed, sizer, span and pinned widths at once.
//   Scroll areas — a capped pinned region lays out like its own
//             viewport and shows at most its cap, scrolling the rest.
//   Pin budget — minimize, then release pinned columns until the pinned
//             regions fit the budget.
//   Body — fraction body columns take a share of the body region, then
//             flex body columns share what is left the CSS flexbox way
//             (bounds freeze, the rest share what is left), edges on whole
//             logical pixels ([mzResolveFlex]).
//
// The body region width = viewportWidth - leadingPinnedWidth -
// trailingPinnedWidth. Pinned widths sum only the *statically* pinned
// columns (scrolled-past cells lay out in the body, even when they're currently
// stuck — their stickiness only affects paint).

/// One solve of an [MzColumnPlan] at [viewportWidth]: [solve] returns
/// the [MzColumnSolution]. A pure function of the plan (the app's columns,
/// the table's pin settings) and the width.
@internal
final class MzColumnWidthSolve {
  /// Solves [plan]'s columns at [viewportWidth].
  MzColumnWidthSolve({
    required this.plan,
    required double viewportWidth,
    this.fit,
  }) : viewportWidth = viewportWidth.isNaN || viewportWidth < 0
           ? 0
           : viewportWidth,
       _leaves = plan.leaves;

  /// The plan whose columns this solves.
  final MzColumnPlan plan;

  /// The width the columns lay out in.
  final double viewportWidth;

  /// The measured widths of the [MzColumnWidth.fit] columns.
  final MzFitWidthOf? fit;

  final List<MzColumn> _leaves;

  final _pinById = <Object, MzColumnPin>{};
  final _widthById = <Object, double>{};
  final _cellStyleById = <Object, MzCellStyle>{};
  final _leadingIds = <Object>[];
  final _bodyIds = <Object>[];
  final _trailingIds = <Object>[];

  var _leadingPinnedTotal = 0.0;
  var _trailingPinnedTotal = 0.0;
  var _bodyFixedTotal = 0.0;
  num _bodyFlexUnits = 0;
  final _bodyFlexLeaves = <MzColumn>[];
  final _pinnedFlexLeaves = <MzColumn>[];

  final _leadingScrollArea = <Object>{};
  final _trailingScrollArea = <Object>{};
  var _leadingScrollAreaContent = 0.0;
  var _trailingScrollAreaContent = 0.0;
  var _leadingScrollAreaWidth = 0.0;
  var _trailingScrollAreaWidth = 0.0;

  final _budgetMinimized = <Object>{};

  /// Resolves every column's width and region.
  MzColumnSolution solve() {
    _classify();
    _resolveWidths();
    _fillScrollAreaRegions();
    _fitScrollAreaRegions();
    _sharePinnedFlex();
    if (plan.pinBudget case final budget?) _applyPinBudget(budget);
    _giveUpOverlap();
    return _resolveBody();
  }

  static bool _isBody(MzColumnPin pin) => pin != .leading && pin != .trailing;

  // ---- Width solve ----------------------------------------------------------

  /// Classifies the columns by resolved pin. Scrolled-past variants go in the
  /// body for layout (their stickiness is paint-only).
  void _classify() {
    for (final c in _leaves) {
      final pin = plan.pinOf(c).placement;
      _pinById[c.id] = pin;
      if (c.cellStyle case final style?) _cellStyleById[c.id] = style;
      (switch (pin) {
        .leading => _leadingIds,
        .trailing => _trailingIds,
        _ => _bodyIds,
      }).add(c.id);
    }
  }

  /// Resolves fixed, sizer and span widths for every column; flex and
  /// body fraction widths wait for the room the others leave them.
  void _resolveWidths() {
    for (final c in _leaves) {
      final pin = _pinById[c.id]!;
      final isBody = _isBody(pin);
      final w = c.width;
      final resolved = switch (w) {
        _ when plan.isMinimized(c.id) =>
          plan.previewWidthOf(c.id) ?? plan.minimizedExtent,
        _ when plan.previewWidthOf(c.id) != null => plan.previewWidthOf(c.id),
        MzFixedColumnWidth(:final pixels) => pixels,
        MzResizableColumnWidth() => w.clampedInitial,
        MzFitColumnWidth() => MzColumnPlan.fitWidthOf(c, w, fit),
        MzSpanColumnWidth() => w.resolve(),
        MzFlexColumnWidth() => () {
          if (isBody) {
            _bodyFlexUnits += w.flex;
            _bodyFlexLeaves.add(c);
          } else {
            _pinnedFlexLeaves.add(c);
          }
          return null;
        }(),
        MzFractionColumnWidth(:final fraction) =>
          isBody
              ? null
              : (viewportWidth.isFinite ? fraction * viewportWidth : 0.0),
      };
      if (resolved == null) continue;
      _widthById[c.id] = resolved;
      switch (pin) {
        case .leading:
          _leadingPinnedTotal += resolved;
        case .trailing:
          _trailingPinnedTotal += resolved;
        case _:
          _bodyFixedTotal += resolved;
      }
    }
  }

  /// Pinned flex columns share the space left after every fixed width
  /// with the body's flex columns, by flex units, within their extents.
  void _sharePinnedFlex() {
    if (_pinnedFlexLeaves.isEmpty) return;
    var units = _bodyFlexUnits;
    for (final c in _pinnedFlexLeaves) {
      units += (c.width as MzFlexColumnWidth).flex;
    }
    final rawPool = viewportWidth.isFinite
        ? viewportWidth -
              _leadingPinnedTotal -
              _trailingPinnedTotal -
              _bodyFixedTotal
        : 0.0;
    final pool = rawPool.isFinite ? math.max<double>(0, rawPool) : 0.0;
    for (final c in _pinnedFlexLeaves) {
      final w = c.width as MzFlexColumnWidth;
      final share = units > 0 ? pool * w.flex / units : 0.0;
      final resolved = share.clamp(w.minExtent, w.maxExtent);
      _widthById[c.id] = resolved;
      if (_pinById[c.id] == .leading) {
        _leadingPinnedTotal += resolved;
        if (_leadingScrollArea.contains(c.id)) {
          _leadingScrollAreaContent += resolved;
          _leadingScrollAreaWidth += resolved;
        }
      } else {
        _trailingPinnedTotal += resolved;
        if (_trailingScrollArea.contains(c.id)) {
          _trailingScrollAreaContent += resolved;
          _trailingScrollAreaWidth += resolved;
        }
      }
    }
  }

  // ---- Scroll areas -------------------------------------------------------

  /// Finds the scroll areas (pinned areas capped in width whose columns
  /// scroll on their own beyond the cap) and lays out their flex columns.
  void _fillScrollAreaRegions() {
    for (final c in _leaves) {
      final p = plan.pinOf(c);
      if (p == .leadingScrollArea) _leadingScrollArea.add(c.id);
      if (p == .trailingScrollArea) _trailingScrollArea.add(c.id);
    }
    _fillRegion(
      _leadingScrollArea,
      plan.leadingScrollAreaExtent,
      leading: true,
    );
    _fillRegion(
      _trailingScrollArea,
      plan.trailingScrollAreaExtent,
      leading: false,
    );
  }

  double _solveFlex(
    List<Object> ids,
    Map<Object, MzFlexColumnWidth> flexOf,
    double space,
  ) {
    final widths = Float64List(ids.length);
    for (var i = 0; i < ids.length; i++) {
      widths[i] = flexOf.containsKey(ids[i])
          ? double.nan
          : _widthById[ids[i]] ?? 0;
    }
    final total = mzResolveFlex(widths, (i) => flexOf[ids[i]]!, space);
    for (var i = 0; i < ids.length; i++) {
      if (flexOf.containsKey(ids[i])) _widthById[ids[i]] = widths[i];
    }
    return total;
  }

  /// A scroll area with a cap is laid out like its own viewport: its
  /// flex columns share the cap left after its other columns.
  void _fillRegion(
    Set<Object> region,
    MzPinExtent? cap, {
    required bool leading,
  }) {
    final limit = cap?.resolve(viewportWidth);
    if (limit == null || !limit.isFinite) return;
    final flex = [
      for (final c in _pinnedFlexLeaves)
        if (region.contains(c.id)) c,
    ];
    if (flex.isEmpty) return;
    _pinnedFlexLeaves.removeWhere(flex.contains);
    final flexOf = {for (final c in flex) c.id: c.width as MzFlexColumnWidth};
    final ids = region.toList();
    final others = ids.fold<double>(
      0,
      (s, id) => flexOf.containsKey(id) ? s : s + (_widthById[id] ?? 0),
    );
    final total = _solveFlex(ids, flexOf, math.max(0, limit - others));
    if (leading) {
      _leadingPinnedTotal += total;
    } else {
      _trailingPinnedTotal += total;
    }
  }

  /// Shows each scroll area at most at its cap (at the cap with
  /// [MzScrollAreaFit.extent]); the pinned totals count what shows.
  void _fitScrollAreaRegions() {
    (double, double) fit(
      Set<Object> ids,
      MzPinExtent? cap,
      MzScrollAreaFit? areaFit,
    ) {
      final content = ids.fold<double>(0, (s, id) => s + (_widthById[id] ?? 0));
      final limit = cap?.resolve(viewportWidth);
      if (limit == null || limit.isNaN) return (content, content);
      final shown =
          (areaFit ?? plan.scrollAreaFit) == .extent &&
              limit.isFinite &&
              content > 0
          ? math.max<double>(0, limit)
          : math.min(content, math.max<double>(0, limit));
      return (content, shown);
    }

    final (lc, lw) = fit(
      _leadingScrollArea,
      plan.leadingScrollAreaExtent,
      plan.leadingScrollAreaFit,
    );
    _leadingScrollAreaContent = lc;
    _leadingScrollAreaWidth = lw;
    final (tc, tw) = fit(
      _trailingScrollArea,
      plan.trailingScrollAreaExtent,
      plan.trailingScrollAreaFit,
    );
    _trailingScrollAreaContent = tc;
    _trailingScrollAreaWidth = tw;
    if ((lc - lw).isFinite) _leadingPinnedTotal -= lc - lw;
    if ((tc - tw).isFinite) _trailingPinnedTotal -= tc - tw;
  }

  /// Scroll areas scroll, so they give up width (the leading one first)
  /// rather than let the two pinned sides overlap.
  void _giveUpOverlap() {
    final overlap = _leadingPinnedTotal + _trailingPinnedTotal - viewportWidth;
    if (overlap > 0) _giveUpScrollArea(overlap);
  }

  /// Takes [short] from the scroll areas' shown widths, the leading one
  /// first.
  void _giveUpScrollArea(double short) {
    final fromLeading = math.min(short, _leadingScrollAreaWidth);
    _leadingScrollAreaWidth -= fromLeading;
    _leadingPinnedTotal -= fromLeading;
    final fromTrailing = math.min(
      short - fromLeading,
      _trailingScrollAreaWidth,
    );
    _trailingScrollAreaWidth -= fromTrailing;
    _trailingPinnedTotal -= fromTrailing;
  }

  // ---- Pin budget -----------------------------------------------------------

  /// Minimizes (with [MzPinBudget.minimizeFirst]), then releases pinned
  /// columns until the regions fit [budget] (scroll area columns keep
  /// their region).
  void _applyPinBudget(MzPinBudget budget) {
    final fullWidth = <Object, double>{};
    final minimizedExtent = plan.minimizedExtent;
    // The columns people opened from a strip (the table's screen state).
    final budgetOpened = plan.budgetOpened;
    final minBody = plan.minBodyOf(budget, viewportWidth) ?? 0;
    double width(Object id) => _widthById[id] ?? 0;
    final maxLeading = budget.maxLeading?.resolve(viewportWidth);
    final maxTrailing = budget.maxTrailing?.resolve(viewportWidth);
    bool overLeading() =>
        maxLeading != null && _leadingPinnedTotal > maxLeading + mzWidthEpsilon;
    bool overTrailing() =>
        maxTrailing != null &&
        _trailingPinnedTotal > maxTrailing + mzWidthEpsilon;
    bool overBody() =>
        viewportWidth - _leadingPinnedTotal - _trailingPinnedTotal <
        minBody - mzWidthEpsilon;
    // Releasable columns in display order: leading outermost first,
    // trailing innermost first, without the outermost of each region
    // when it is kept.
    List<Object> candidates({required bool leading}) {
      final area = leading ? _leadingScrollArea : _trailingScrollArea;
      final ids = [
        for (final id in leading ? _leadingIds : _trailingIds)
          if (!area.contains(id)) id,
      ];
      if (budget.keepOutermost && ids.isNotEmpty) {
        leading ? ids.removeAt(0) : ids.removeLast();
      }
      return ids;
    }

    // Released columns join the body at their leaf place, where rows and
    // the header lay out an unpinned column (they place cells in column
    // order), so the cursor's order and reveal match what shows.
    final leafIndex = plan.leafIndexById;
    void releaseColumn(Object id) {
      // A released column scrolls, so it gets its full width back.
      if (_budgetMinimized.remove(id)) {
        final full = fullWidth[id]!;
        if (_leadingIds.contains(id)) {
          _leadingPinnedTotal += full - minimizedExtent;
        } else {
          _trailingPinnedTotal += full - minimizedExtent;
        }
        _widthById[id] = full;
      }
      final w = width(id);
      final index = leafIndex[id]!;
      // A non-minimized, non-previewed fraction column released to the body
      // will be resolved in `_resolveBody` against `bodyViewportWidth`, so do
      // not double-count its pinned width in `_bodyFixedTotal`.
      if (_leaves[index].width is! MzFractionColumnWidth ||
          plan.isMinimized(id) ||
          plan.previewWidthOf(id) != null) {
        _bodyFixedTotal += w;
      }
      if (_leadingIds.remove(id)) {
        _leadingPinnedTotal -= w;
      } else {
        _trailingIds.remove(id);
        _trailingPinnedTotal -= w;
      }
      // The body ids stay in leaf order.
      var at = _bodyIds.length;
      while (at > 0 && leafIndex[_bodyIds[at - 1]]! > index) {
        at--;
      }
      _bodyIds.insert(at, id);
      _pinById[id] = .none;
    }

    void drain(
      List<Object> Function({required bool leading}) pool,
      void Function(Object id, {required bool isLeading}) apply,
    ) {
      bool step(List<Object> l, List<Object> t) {
        if (l.isEmpty && t.isEmpty) return false;
        final id = budget.order.next(l, t);
        final inL = l.contains(id);
        if (!inL && !t.contains(id)) return false;
        apply(id, isLeading: inL);
        return true;
      }

      while (overLeading() && step(pool(leading: true), const [])) {}
      while (overTrailing() && step(const [], pool(leading: false))) {}
      while (overBody() && step(pool(leading: true), pool(leading: false))) {}
    }

    if (budget.minimizeFirst) {
      final columnOf = plan.leavesById;
      bool canMinimize(Object id) =>
          columnOf[id]!.can(.minimize) &&
          !plan.isMinimized(id) &&
          !_budgetMinimized.contains(id) &&
          id != plan.editedColumn &&
          width(id) > minimizedExtent;
      // Columns people opened go last, the latest opened last of all.
      List<Object> minimizable({required bool leading}) {
        final open = [
          for (final id in candidates(leading: leading))
            if (canMinimize(id)) id,
        ];
        final others = [
          for (final id in open)
            if (!budgetOpened.contains(id)) id,
        ];
        if (others.isNotEmpty) return others;
        for (final id in budgetOpened) {
          if (open.contains(id)) return [id];
        }
        return open;
      }

      drain(minimizable, (id, {required isLeading}) {
        final saved = width(id) - minimizedExtent;
        fullWidth[id] = width(id);
        _widthById[id] = minimizedExtent;
        _budgetMinimized.add(id);
        if (isLeading) {
          _leadingPinnedTotal -= saved;
        } else {
          _trailingPinnedTotal -= saved;
        }
      });
    }

    drain(candidates, (id, {required isLeading}) => releaseColumn(id));

    // Scroll area columns are never released: a region still over the
    // budget gives up width instead (scrolling the rest), for the body
    // the leading one first.
    if (overLeading()) {
      final g = math.min(
        _leadingPinnedTotal - maxLeading!,
        _leadingScrollAreaWidth,
      );
      _leadingScrollAreaWidth -= g;
      _leadingPinnedTotal -= g;
    }
    if (overTrailing()) {
      final g = math.min(
        _trailingPinnedTotal - maxTrailing!,
        _trailingScrollAreaWidth,
      );
      _trailingScrollAreaWidth -= g;
      _trailingPinnedTotal -= g;
    }
    if (overBody()) {
      _giveUpScrollArea(
        minBody - (viewportWidth - _leadingPinnedTotal - _trailingPinnedTotal),
      );
    }
  }

  // ---- Body -----------------------------------------------------------------

  /// Resolves the body's fraction then flex widths and returns the result.
  MzColumnSolution _resolveBody() {
    final rawBody = viewportWidth - _leadingPinnedTotal - _trailingPinnedTotal;
    final bodyViewportWidth = rawBody.isFinite
        ? math.max<double>(0, rawBody)
        : viewportWidth.isInfinite &&
              (_leadingPinnedTotal + _trailingPinnedTotal).isFinite
        ? double.infinity
        : 0.0;

    // Body fractions, of bodyViewportWidth (not what flex leaves).
    var bodyPercentTotal = 0.0;
    for (final c in _leaves) {
      if (c.width case MzFractionColumnWidth(:final fraction)
          when _isBody(_pinById[c.id]!) &&
              !plan.isMinimized(c.id) &&
              plan.previewWidthOf(c.id) == null) {
        final r = bodyViewportWidth.isFinite
            ? fraction * bodyViewportWidth
            : 0.0;
        _widthById[c.id] = r;
        bodyPercentTotal += r;
      }
    }

    // Body flex (mzResolveFlex), in body order so its edges land on whole
    // pixels.
    final bodyFlexTotal = _bodyFlexLeaves.isNotEmpty && _bodyFlexUnits > 0
        ? _solveFlex(
            _bodyIds,
            {
              for (final c in _bodyFlexLeaves)
                c.id: c.width as MzFlexColumnWidth,
            },
            bodyViewportWidth.isFinite
                ? math.max(
                    0,
                    bodyViewportWidth - _bodyFixedTotal - bodyPercentTotal,
                  )
                : 0.0,
          )
        : 0.0;

    var bodyContentWidth = _bodyFixedTotal + bodyFlexTotal + bodyPercentTotal;
    // A hair over the viewport is the floating-point sum, not content to
    // scroll to.
    if ((bodyContentWidth - bodyViewportWidth).abs() < mzWidthTolerance) {
      bodyContentWidth = bodyViewportWidth;
    }

    // The pinned ids in the order they show: a side's plain pins at its
    // edge, its scroll area next to the body.
    final leadingIds = List<Object>.unmodifiable([
      ..._leadingIds.where((id) => !_leadingScrollArea.contains(id)),
      ..._leadingIds.where(_leadingScrollArea.contains),
    ]);
    final trailingIds = List<Object>.unmodifiable([
      ..._trailingIds.where(_trailingScrollArea.contains),
      ..._trailingIds.where((id) => !_trailingScrollArea.contains(id)),
    ]);
    return MzColumnSolution(
      widthById: Map.unmodifiable(_widthById),
      pinById: Map.unmodifiable(_pinById),
      cellStyleById: Map.unmodifiable(_cellStyleById),
      leadingIds: leadingIds,
      bodyIds: List.unmodifiable(_bodyIds),
      trailingIds: trailingIds,
      leadingPinnedWidth: _leadingPinnedTotal,
      trailingPinnedWidth: _trailingPinnedTotal,
      bodyContentWidth: bodyContentWidth,
      viewportWidth: viewportWidth,
      leadingScrollAreaIds: Set.unmodifiable(_leadingScrollArea),
      leadingScrollAreaStart: _leadingPinnedTotal - _leadingScrollAreaWidth,
      leadingScrollAreaWidth: _leadingScrollAreaWidth,
      leadingScrollAreaContentWidth: _leadingScrollAreaContent,
      trailingScrollAreaIds: Set.unmodifiable(_trailingScrollArea),
      trailingScrollAreaWidth: _trailingScrollAreaWidth,
      trailingScrollAreaContentWidth: _trailingScrollAreaContent,
      budgetMinimizedIds: Set.unmodifiable(_budgetMinimized),
      regionEndIds: Set.unmodifiable({
        if (leadingIds.isNotEmpty) leadingIds.last,
        if (_bodyIds.isNotEmpty) _bodyIds.last,
        if (_trailingScrollArea.isNotEmpty)
          trailingIds.lastWhere(_trailingScrollArea.contains),
      }),
    );
  }
}

/// How far two solved column edges may lie apart and still count as one
/// edge: half a logical pixel, what a solve's sums and the device's
/// rounding move an edge by without any change of the columns. A column
/// that moved less does not slide (`MzColumnMoveSession`), a span that
/// falls short of its column's width by less still shows whole (the
/// resize handles), a cell whose shown part is that close to its whole
/// is not cut off at the table's edge (the keys' column scroll), and
/// columns that overflow the view by less show no scrollbar strip.
@internal
const double kMzEdgeTolerance = 0.5;

/// The widths and places an [MzColumnPlan] solves at one viewport width
/// ([MzColumnPlan.solve]): a value made for one layout, as a `Table` solves
/// its column widths in `performLayout`, and never kept past it.
@immutable
class MzColumnSolution {
  /// Creates a solution. Obtain one from [MzColumnPlan.solve].
  @internal
  MzColumnSolution({
    required this.widthById,
    required this.pinById,
    required this.cellStyleById,
    required this.leadingIds,
    required this.bodyIds,
    required this.trailingIds,
    required this.leadingPinnedWidth,
    required this.trailingPinnedWidth,
    required this.bodyContentWidth,
    required this.viewportWidth,
    this.leadingScrollAreaIds = const {},
    this.leadingScrollAreaStart = 0,
    this.leadingScrollAreaWidth = 0,
    this.leadingScrollAreaContentWidth = 0,
    this.trailingScrollAreaIds = const {},
    this.trailingScrollAreaWidth = 0,
    this.trailingScrollAreaContentWidth = 0,
    this.budgetMinimizedIds = const {},
    this.regionEndIds = const {},
  });

  /// Map of leaf column id → resolved pixel width.
  final Map<Object, double> widthById;

  /// Map of leaf column id → resolved pin classification for this
  /// viewport width. Scrolled-past variants are layout-equivalent to
  /// [MzColumnPin.none] but signal the render box to apply scrolled-past
  /// paint clamping.
  final Map<Object, MzColumnPin> pinById;

  /// Map of leaf column id → the column's cell style
  /// ([MzColumn.cellStyle]); columns without one are left out. Read by the
  /// row's render box at layout and paint for each cell's fill, border,
  /// cursor, padding and alignment, without a widget per cell.
  final Map<Object, MzCellStyle> cellStyleById;

  /// Column ids that are statically leading-pinned
  /// (`pinById == MzColumnPin.leading`), in the order they show: the plain
  /// pins, then the leading scroll area.
  final List<Object> leadingIds;

  /// Column ids in slot order that scroll with the body (includes
  /// scrolled-past variants — they consume body scroll real estate).
  final List<Object> bodyIds;

  /// Column ids that are statically trailing-pinned, in the order they
  /// show: the trailing scroll area, then the plain pins.
  final List<Object> trailingIds;

  /// Sum of widths of [leadingIds].
  final double leadingPinnedWidth;

  /// Sum of widths of [trailingIds].
  final double trailingPinnedWidth;

  /// Sum of widths of [bodyIds] — drives `maxScrollExtent`.
  final double bodyContentWidth;

  /// The viewport width this resolution was computed for. Subsequent
  /// resolves with the same width hit the cache.
  final double viewportWidth;

  /// Columns of the leading scroll area
  /// ([MzColumnPin.leadingScrollArea]); part of [leadingIds].
  final Set<Object> leadingScrollAreaIds;

  /// Start of the leading scroll area: the width of the plain leading
  /// pins before it.
  final double leadingScrollAreaStart;

  /// Shown width of the leading scroll area (part of
  /// [leadingPinnedWidth]).
  final double leadingScrollAreaWidth;

  /// Width of all the leading scroll area's columns; more than
  /// [leadingScrollAreaWidth] when the region scrolls.
  final double leadingScrollAreaContentWidth;

  /// Columns of the trailing scroll area
  /// ([MzColumnPin.trailingScrollArea]); part of [trailingIds].
  final Set<Object> trailingScrollAreaIds;

  /// Shown width of the trailing scroll area, which starts where the
  /// trailing pinned area starts (part of [trailingPinnedWidth]).
  final double trailingScrollAreaWidth;

  /// Width of all the trailing scroll area's columns.
  final double trailingScrollAreaContentWidth;

  /// Columns the [MzPinBudget] shows minimized at this width (see
  /// [MzPinBudget.minimizeFirst]); they are not [MzColumn.minimized] and
  /// restore on their own once they fit.
  final Set<Object> budgetMinimizedIds;

  /// The last column of each region: of the leading pinned columns, of
  /// the body and of the trailing scroll area. See
  /// [MzTableBorder.columnAtRegionEnds].
  final Set<Object> regionEndIds;

  /// Logical start of the trailing scroll area.
  double get trailingScrollAreaStart => viewportWidth - trailingPinnedWidth;

  /// The region column [id] shows in: its pin in effect ([pinById], after
  /// the pin budget), a scroll area apart from the plain pins of its
  /// side. A cell or a header group never spans two regions.
  @internal
  MzColumnPin regionOf(Object id) => leadingScrollAreaIds.contains(id)
      ? .leadingScrollArea
      : trailingScrollAreaIds.contains(id)
      ? .trailingScrollArea
      : pinById[id] ?? .none;

  // Start of every pinned column at zero scroll (see [pinnedStartOf]),
  // and of every body column within the body, computed once on first use
  // so hit testing ([columnAt], [spanOf]) does not walk the id lists.
  late final Map<Object, double> _pinnedStarts = _computePinnedStarts();
  late final Map<Object, double> _bodyStarts = _computeBodyStarts();
  late final Float64List _bodyEnds = _computeBodyEnds();

  Map<Object, double> _computePinnedStarts() {
    final starts = <Object, double>{};
    void fill(List<Object> ids, Set<Object> area, double p, double a) {
      var px = p;
      var ax = a;
      for (final id in ids) {
        final w = widthById[id] ?? 0;
        if (area.contains(id)) {
          starts[id] = ax;
          ax += w;
        } else {
          starts[id] = px;
          px += w;
        }
      }
    }

    fill(leadingIds, leadingScrollAreaIds, 0, leadingScrollAreaStart);
    fill(
      trailingIds,
      trailingScrollAreaIds,
      trailingScrollAreaStart + trailingScrollAreaWidth,
      trailingScrollAreaStart,
    );
    return starts;
  }

  Map<Object, double> _computeBodyStarts() {
    final starts = <Object, double>{};
    var x = 0.0;
    for (final id in bodyIds) {
      starts[id] = x;
      x += widthById[id] ?? 0;
    }
    return starts;
  }

  Float64List _computeBodyEnds() {
    final ends = Float64List(bodyIds.length);
    var x = 0.0;
    for (var i = 0; i < bodyIds.length; i++) {
      x += widthById[bodyIds[i]] ?? 0;
      ends[i] = x;
    }
    return ends;
  }

  /// Logical x of [id] at zero scroll, honouring the scroll areas:
  /// plain pins first at the leading edge, then the leading region;
  /// at the trailing edge the region first, then the plain pins.
  /// Null when [id] is not pinned.
  @internal
  double? pinnedStartOf(Object id) => _pinnedStarts[id];

  /// Where body column [id] starts in the body's content (at zero scroll),
  /// or null for a column outside the body: what the keyboard reveal
  /// scrolls to, and a timeline scrolls its dates by.
  double? bodyStartOf(Object id) => _bodyStarts[id];

  /// The leaf column at logical (start-relative) [x] in a row of
  /// [viewportWidth], with body columns scrolled by [scroll] and the
  /// scroll areas by [leadingScrollAreaScroll] / [trailingScrollAreaScroll]:
  /// pinned chains at the edges, body in between. Scrolled-past columns resolve
  /// at their unstuck position. Engine-independent hit-testing for any
  /// renderer.
  Object? columnAt(
    double x, {
    double scroll = 0,
    double leadingScrollAreaScroll = 0,
    double trailingScrollAreaScroll = 0,
  }) {
    if (x < 0 || x >= viewportWidth) return null;
    if (x < leadingPinnedWidth || x >= trailingScrollAreaStart) {
      // In reverse paint order, as the rows hit test: where pins wider
      // than the table overlap, the trailing ones paint over the leading.
      for (final id in [...trailingIds, ...leadingIds]) {
        final span = spanOf(
          id,
          leadingScrollAreaScroll: leadingScrollAreaScroll,
          trailingScrollAreaScroll: trailingScrollAreaScroll,
        );
        if (span != null && x >= span.$1 && x < span.$2) return id;
      }
      return null;
    }
    return _find(x - leadingPinnedWidth + scroll);
  }

  /// [columnAt], with scrolled-past columns where the rows show them: a
  /// scrolled-past column the body scrolled past its edge sticks there, over
  /// the body columns sliding under it, and takes the pointer from them.
  @internal
  Object? shownColumnAt(
    double x, {
    double scroll = 0,
    double leadingScrollAreaScroll = 0,
    double trailingScrollAreaScroll = 0,
  }) {
    if (x >= leadingPinnedWidth && x < trailingScrollAreaStart) {
      final (stuckLead, stuckTrail) = stuckWidths(scroll);
      final bodyW = math.max<double>(
        0,
        viewportWidth - leadingPinnedWidth - trailingPinnedWidth,
      );
      final leadCap = math.min(
        stuckLead,
        math.max<double>(0, bodyW - stuckTrail),
      );
      final leadEnd = math.max(
        leadingPinnedWidth,
        trailingScrollAreaStart - stuckTrail,
      );
      final trailStart = leadingPinnedWidth + leadCap;
      // In reverse paint order: trailing scrolled-past over leading
      // scrolled-past, each clipped to its own visible strip.
      final scrolledPast = _scrolledPastIds;
      for (final trailing in const [true, false]) {
        for (var i = scrolledPast.length - 1; i >= 0; i--) {
          final id = scrolledPast[i];
          final isTrailing = pinById[id] == .trailingWhenScrolledPast;
          if (isTrailing != trailing) continue;
          final lo = trailing ? trailStart : leadingPinnedWidth;
          final hi = trailing ? trailingScrollAreaStart : leadEnd;
          if (x < lo || x >= hi) continue;
          final span = shownSpanOf(id, scroll: scroll);
          if (span != null && x >= span.$1 && x < span.$2) return id;
        }
      }
    }
    return columnAt(
      x,
      scroll: scroll,
      leadingScrollAreaScroll: leadingScrollAreaScroll,
      trailingScrollAreaScroll: trailingScrollAreaScroll,
    );
  }

  /// Whether any column is pinned or scrolled-past.
  @internal
  bool get hasAnyPinning =>
      leadingIds.isNotEmpty ||
      trailingIds.isNotEmpty ||
      _scrolledPastIds.isNotEmpty;

  // Memoized window results (full cache, staggered half cache, zero cache) so
  // all rows in a frame share cached List<Object>s and identical(next,
  // _windowIds) short-circuits in O(1) on scroll ticks.
  final _MzWindowMemo _windowMemo = _MzWindowMemo();
  final _MzWindowMemo _altWindowMemo = _MzWindowMemo();
  final _MzWindowMemo _zeroWindowMemo = _MzWindowMemo();

  /// The ids of the columns a row's window holds at these offsets, in
  /// display order: those within [cacheExtent] of their region, plus the
  /// pinned and the scrolled-past (stuck at the body's edge) always.
  @internal
  List<Object> windowAt({
    required double scroll,
    required double leadingScrollAreaScroll,
    required double trailingScrollAreaScroll,
    required double cacheExtent,
  }) {
    final lead = leadingScrollAreaScroll;
    final trail = trailingScrollAreaScroll;
    final memo = cacheExtent == 0
        ? _zeroWindowMemo
        : (_windowMemo.ids == null || cacheExtent == _windowMemo.cache
              ? _windowMemo
              : _altWindowMemo);
    final cached = memo.ids;
    if (cached != null &&
        scroll == memo.scroll &&
        lead == memo.leading &&
        trail == memo.trailing &&
        cacheExtent == memo.cache) {
      return cached;
    }
    final minPos = scroll - cacheExtent;
    final maxPos =
        scroll +
        viewportWidth -
        leadingPinnedWidth -
        trailingPinnedWidth +
        cacheExtent;
    final ends = _bodyEnds;
    final hasRange =
        ends.isNotEmpty && !minPos.isNaN && !maxPos.isNaN && maxPos > minPos;
    final first = hasRange
        ? _bisect(0, ends.length, (i) => ends[i] > minPos)
        : 0;
    final end = hasRange
        ? _bisect(
            first,
            ends.length,
            (i) => (i == 0 ? 0.0 : ends[i - 1]) >= maxPos,
          )
        : 0;
    final areasSame =
        (leadingScrollAreaIds.isEmpty && trailingScrollAreaIds.isEmpty) ||
        (lead == memo.leading &&
            trail == memo.trailing &&
            cacheExtent == memo.cache);
    if (cached != null &&
        areasSame &&
        first == memo.bodyFirst &&
        end == memo.bodyEnd) {
      memo.save(scroll, lead, trail, cacheExtent, first, end);
      return cached;
    }
    bool areaShows(Object id, {required bool leading}) {
      final at = pinnedStartOf(id);
      final w = widthById[id];
      if (at == null || w == null) return false;
      final start = at - (leading ? lead : trail);
      final areaStart = leading
          ? leadingScrollAreaStart
          : trailingScrollAreaStart;
      final areaEnd =
          areaStart +
          (leading ? leadingScrollAreaWidth : trailingScrollAreaWidth);
      return start + w > areaStart - cacheExtent &&
          start < areaEnd + cacheExtent;
    }

    final next = <Object>[
      for (final id in leadingIds)
        if (!leadingScrollAreaIds.contains(id) || areaShows(id, leading: true))
          id,
      for (final i in _scrolledPastIndices)
        if (i < first) bodyIds[i],
      for (var i = first; i < end; i++)
        if ((widthById[bodyIds[i]] ?? 0) > 0 ||
            _scrolledPastEdges.containsKey(bodyIds[i]))
          bodyIds[i],
      for (final i in _scrolledPastIndices)
        if (i >= end) bodyIds[i],
      for (final id in trailingIds)
        if (!trailingScrollAreaIds.contains(id) ||
            areaShows(id, leading: false))
          id,
    ];
    memo.save(scroll, lead, trail, cacheExtent, first, end);
    if (cached != null && listEquals(next, cached)) return cached;
    return memo.ids = next;
  }

  /// Indices of [_scrolledPastIds] in [bodyIds], in ascending order.
  late final List<int> _scrolledPastIndices = _scrolledPastIds.isEmpty
      ? const []
      : [
          for (var i = 0; i < bodyIds.length; i++)
            if (_scrolledPastEdges.containsKey(bodyIds[i])) i,
        ];

  /// [spanOf], with a scrolled-past column where the rows show it: stuck at its
  /// edge once the body scrolled it past, after the scrolled-past columns
  /// before it on that side.
  @internal
  (double, double)? shownSpanOf(
    Object id, {
    double scroll = 0,
    double leadingScrollAreaScroll = 0,
    double trailingScrollAreaScroll = 0,
  }) {
    final span = spanOf(
      id,
      scroll: scroll,
      leadingScrollAreaScroll: leadingScrollAreaScroll,
      trailingScrollAreaScroll: trailingScrollAreaScroll,
    );
    final edge = _scrolledPastEdges[id];
    if (span == null || edge == null) return span;
    final start = pinById[id] == .leadingWhenScrolledPast
        ? math.max(span.$1, edge)
        : math.min(span.$1, edge);
    return (start, start + (span.$2 - span.$1));
  }

  /// The scrolled-past columns in slot order.
  late final List<Object> _scrolledPastIds = [
    for (final id in bodyIds)
      if (pinById[id]
          case .leadingWhenScrolledPast || .trailingWhenScrolledPast)
        id,
  ];

  /// Where each scrolled-past column sticks: scrolled-past-leading columns
  /// stack from the leading pins on, scrolled-past-trailing ones end at the
  /// trailing pins, as the rows lay them out.
  late final Map<Object, double> _scrolledPastEdges = () {
    var trailW = 0.0;
    for (final id in _scrolledPastIds) {
      if (pinById[id] == .trailingWhenScrolledPast) {
        trailW += widthById[id] ?? 0;
      }
    }
    var lead = leadingPinnedWidth;
    var trail = viewportWidth - trailingPinnedWidth - trailW;
    final edges = <Object, double>{};
    for (final id in _scrolledPastIds) {
      final w = widthById[id] ?? 0;
      if (pinById[id] == .leadingWhenScrolledPast) {
        edges[id] = lead;
        lead += w;
      } else {
        edges[id] = trail;
        trail += w;
      }
    }
    return edges;
  }();

  /// Logical start and end of column [id] in a row of [viewportWidth], with
  /// body columns scrolled by [scroll] and the scroll areas by
  /// [leadingScrollAreaScroll] / [trailingScrollAreaScroll]; a scroll area
  /// column is clipped to its region. Null when [id] is not laid out or
  /// scrolled out of its region.
  (double, double)? spanOf(
    Object id, {
    double scroll = 0,
    double leadingScrollAreaScroll = 0,
    double trailingScrollAreaScroll = 0,
  }) {
    final width = widthById[id];
    if (width == null) return null;
    if (pinnedStartOf(id) case final start?) {
      final lead = leadingScrollAreaIds.contains(id);
      if (!lead && !trailingScrollAreaIds.contains(id)) {
        return (start, start + width);
      }
      final lo = lead ? leadingScrollAreaStart : trailingScrollAreaStart;
      final w = lead ? leadingScrollAreaWidth : trailingScrollAreaWidth;
      final shift = lead ? leadingScrollAreaScroll : trailingScrollAreaScroll;
      final s = math.max(lo, start - shift);
      final e = math.min(lo + w, start - shift + width);
      return e <= s ? null : (s, e);
    }
    final start = _bodyStarts[id];
    if (start == null) return null;
    final s = leadingPinnedWidth - scroll + start;
    return (s, s + width);
  }

  /// How far the scrolled-past columns stuck at each side's pins reach
  /// past those pins, with the body scrolled by [scroll]: the pin shadow
  /// sits past them.
  @internal
  (double, double) stuckWidths(double scroll) {
    var lead = 0.0;
    var trail = 0.0;
    for (final id in _scrolledPastIds) {
      final shown = shownSpanOf(id, scroll: scroll);
      final own = spanOf(id, scroll: scroll);
      if (shown == null || own == null || shown.$1 == own.$1) continue;
      if (pinById[id] == .leadingWhenScrolledPast) {
        lead += widthById[id] ?? 0;
      } else {
        trail += widthById[id] ?? 0;
      }
    }
    return (lead, trail);
  }

  static int _bisect(int start, int end, bool Function(int mid) test) {
    var lo = start;
    var hi = end;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (test(mid)) {
        hi = mid;
      } else {
        lo = mid + 1;
      }
    }
    return lo;
  }

  // The body column whose span holds [offset] (from the body's start):
  // a binary search over the body columns' ends.
  Object? _find(double offset) {
    if (offset < 0) return null;
    final ends = _bodyEnds;
    final at = _bisect(0, ends.length, (i) => offset < ends[i]);
    return at < ends.length ? bodyIds[at] : null;
  }
}

final class _MzWindowMemo {
  double scroll = double.nan;
  double leading = double.nan;
  double trailing = double.nan;
  double cache = double.nan;
  int bodyFirst = -1;
  int bodyEnd = -1;
  List<Object>? ids;

  void save(double s, double l, double t, double c, int f, int e) {
    scroll = s;
    leading = l;
    trailing = t;
    cache = c;
    bodyFirst = f;
    bodyEnd = e;
  }
}
