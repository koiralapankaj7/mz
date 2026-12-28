/// @docImport 'package:mz_table/src/columns/mz_column_reordering.dart';
library;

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

/// Solver that computes an [MzColumnSolution] from an [MzColumnPlan] at a
/// single [viewportWidth].
@internal
final class MzColumnWidthSolve {
  /// Creates an [MzColumnWidthSolve] for [plan] at [viewportWidth].
  MzColumnWidthSolve({
    required this.plan,
    required double viewportWidth,
    this.fit,
  }) : viewportWidth = viewportWidth.isNaN || viewportWidth < 0
           ? 0
           : viewportWidth,
       _leaves = plan.leaves;

  /// The column plan being solved.
  final MzColumnPlan plan;

  /// The non-negative viewport width used for layout resolution.
  final double viewportWidth;

  /// Callback providing measured widths for [MzColumnWidth.fit] columns.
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

  // Classifies columns by resolved pin placement; scrolled-past variants lay
  // out in the body because their stickiness is paint-only.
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

  // Resolves fixed, resizable, fit, span, and pinned fraction widths; flex and
  // body fraction widths wait for the remaining space.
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

  // Distributes remaining space after fixed widths across pinned and body flex
  // columns iteratively (freezing any column that hits its min/max extent and
  // redistributing the remaining pool, matching body flex columns).
  void _sharePinnedFlex() {
    if (_pinnedFlexLeaves.isEmpty) return;
    final rawPool = viewportWidth.isFinite
        ? viewportWidth -
              _leadingPinnedTotal -
              _trailingPinnedTotal -
              _bodyFixedTotal
        : 0.0;
    final pool = rawPool.isFinite ? math.max<double>(0, rawPool) : 0.0;
    final all = <MzColumn>[..._pinnedFlexLeaves, ..._bodyFlexLeaves];
    final widths = Float64List(all.length)
      ..fillRange(0, all.length, double.nan);
    mzResolveFlex(widths, (i) => all[i].width as MzFlexColumnWidth, pool);
    for (var i = 0; i < _pinnedFlexLeaves.length; i++) {
      final c = _pinnedFlexLeaves[i];
      final resolved = widths[i];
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

  // Identifies leading/trailing scroll area columns and resolves their flex
  // widths inside each capped region.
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

  // Solves flex columns inside a capped scroll area as an independent viewport.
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

  // Caps each scroll area's shown width according to its extent and fit mode.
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

  // Shrinks scroll area viewports (leading first) if pinned sides overlap.
  void _giveUpOverlap() {
    final overlap = _leadingPinnedTotal + _trailingPinnedTotal - viewportWidth;
    if (overlap > 0) _giveUpScrollArea(overlap);
  }

  // Reduces scroll area shown widths by short, taking from leading first.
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

  // Minimizes (when minimizeFirst is enabled) and then releases pinned columns
  // until pinned regions satisfy budget.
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

  // Resolves body fraction and flex widths and constructs the final solution.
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

/// Maximum difference in logical pixels (`0.5`) at which two solved column
/// edges are still treated as coincident.
///
/// Accounts for floating-point accumulation and device pixel rounding so
/// sub-pixel drift does not trigger reorder slide animations
/// ([MzColumnMoveSession]), spurious overflow scrollbars, or false truncation
/// checks.
@internal
const double kMzEdgeTolerance = 0.5;

/// Resolved column widths, pinned regions, and hit-testing geometry produced by
/// [MzColumnPlan.solve] for a single [viewportWidth].
///
/// Solutions are immutable snapshots computed per layout pass and cached by
/// [MzColumnPlan]. Collection properties returned by [MzColumnPlan.solve] are
/// unmodifiable.
///
/// See also:
///
///  * [MzColumnPlan.solve], which produces an [MzColumnSolution].
///  * [MzColumnWidth], the input width specifications solved here.
@immutable
class MzColumnSolution {
  /// Creates an [MzColumnSolution].
  ///
  /// Applications obtain instances from [MzColumnPlan.solve].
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

  /// Unmodifiable map of visible leaf column ids to their resolved widths in
  /// logical pixels.
  final Map<Object, double> widthById;

  /// Unmodifiable map of visible leaf column ids to their resolved
  /// [MzColumnPin] classification at [viewportWidth].
  ///
  /// Scrolled-past variants ([MzColumnPin.leadingWhenScrolledPast] and
  /// [MzColumnPin.trailingWhenScrolledPast]) lay out in the body like
  /// [MzColumnPin.none] while signaling paint-time edge clamping.
  final Map<Object, MzColumnPin> pinById;

  /// Unmodifiable map of visible leaf column ids to their explicit
  /// [MzColumn.cellStyle].
  ///
  /// Columns without an explicit [MzColumn.cellStyle] are omitted.
  final Map<Object, MzCellStyle> cellStyleById;

  /// Unmodifiable list of statically leading-pinned column ids in display
  /// order (plain leading pins followed by leading scroll-area columns).
  final List<Object> leadingIds;

  /// Unmodifiable list of body column ids in slot order, including
  /// scrolled-past columns that scroll with the body.
  final List<Object> bodyIds;

  /// Unmodifiable list of statically trailing-pinned column ids in display
  /// order (trailing scroll-area columns followed by plain trailing pins).
  final List<Object> trailingIds;

  /// The total shown width of [leadingIds] in logical pixels.
  final double leadingPinnedWidth;

  /// The total shown width of [trailingIds] in logical pixels.
  final double trailingPinnedWidth;

  /// The total content width of [bodyIds] in logical pixels, driving the body
  /// scroll extent.
  final double bodyContentWidth;

  /// The viewport width in logical pixels for which this solution was computed.
  final double viewportWidth;

  /// Unmodifiable set of column ids belonging to the leading scroll area
  /// ([MzColumnPin.leadingScrollArea]), a subset of [leadingIds].
  final Set<Object> leadingScrollAreaIds;

  /// The logical start offset of the leading scroll area, equal to the width
  /// of the plain leading-pinned columns before it.
  final double leadingScrollAreaStart;

  /// The shown width of the leading scroll area in logical pixels (included in
  /// [leadingPinnedWidth]).
  final double leadingScrollAreaWidth;

  /// The total content width of all columns in [leadingScrollAreaIds].
  ///
  /// Exceeds [leadingScrollAreaWidth] when the leading scroll area scrolls
  /// horizontally.
  final double leadingScrollAreaContentWidth;

  /// Unmodifiable set of column ids belonging to the trailing scroll area
  /// ([MzColumnPin.trailingScrollArea]), a subset of [trailingIds].
  final Set<Object> trailingScrollAreaIds;

  /// The shown width of the trailing scroll area in logical pixels (included in
  /// [trailingPinnedWidth]).
  final double trailingScrollAreaWidth;

  /// The total content width of all columns in [trailingScrollAreaIds].
  ///
  /// Exceeds [trailingScrollAreaWidth] when the trailing scroll area scrolls
  /// horizontally.
  final double trailingScrollAreaContentWidth;

  /// Unmodifiable set of column ids minimized by [MzPinBudget.minimizeFirst] at
  /// [viewportWidth].
  ///
  /// Unlike [MzColumn.minimized], these columns restore automatically once
  /// sufficient horizontal space becomes available.
  final Set<Object> budgetMinimizedIds;

  /// Unmodifiable set containing the last column id of each region (leading
  /// pinned, body, and trailing scroll area).
  ///
  /// Used with [MzTableBorder.columnAtRegionEnds] to suppress or draw dividers
  /// at region boundaries.
  final Set<Object> regionEndIds;

  /// The logical start offset of the trailing scroll area, equal to
  /// `viewportWidth - trailingPinnedWidth`.
  double get trailingScrollAreaStart => viewportWidth - trailingPinnedWidth;

  /// Returns the effective [MzColumnPin] region in which column [id] renders,
  /// distinguishing scroll areas from plain edge pins.
  @internal
  MzColumnPin regionOf(Object id) => leadingScrollAreaIds.contains(id)
      ? .leadingScrollArea
      : trailingScrollAreaIds.contains(id)
      ? .trailingScrollArea
      : pinById[id] ?? .none;

  /// The region [column] shows in, or when it is hidden the one of its own pin.
  @internal
  MzColumnPin pinOf(MzColumn column) =>
      pinById.containsKey(column.id) ? regionOf(column.id) : column.pin;

  // Start of every pinned column at zero scroll (see [pinnedStartOf]),
  // and of every body column within the body, computed once on first use
  // so hit testing ([columnAt], [spanOf]) does not walk the id lists.
  late final Map<Object, double> _pinnedStarts = _computePinnedStarts();
  late final Map<Object, double> _bodyStarts = _computeBodyStarts();
  late final Float64List _bodyEnds = _computeBodyEnds();

  Map<Object, double> _computePinnedStarts() {
    final starts = <Object, double>{};
    void fill(List<Object> ids, Set<Object> area, double p, double a) {
      var (px, ax) = (p, a);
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

  /// Returns the logical start offset of pinned column [id] at zero scroll,
  /// honoring scroll-area placement, or `null` if [id] is not pinned.
  @internal
  double? pinnedStartOf(Object id) => _pinnedStarts[id];

  /// Returns the logical start offset of body column [id] within the body
  /// content at zero scroll, or `null` if [id] is not in [bodyIds].
  double? bodyStartOf(Object id) => _bodyStarts[id];

  /// Returns the id of the leaf column at start-relative offset [x], or `null`
  /// if [x] lies outside `[0, viewportWidth)` or hits no column.
  ///
  /// Resolves pinned columns against [leadingScrollAreaScroll] and
  /// [trailingScrollAreaScroll], and body columns against [scroll].
  /// Scrolled-past columns are resolved at their unstuck body positions.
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
      Object? hitIn(List<Object> ids) {
        for (var i = 0; i < ids.length; i++) {
          final id = ids[i];
          final span = spanOf(
            id,
            leadingScrollAreaScroll: leadingScrollAreaScroll,
            trailingScrollAreaScroll: trailingScrollAreaScroll,
          );
          if (span != null && x >= span.$1 && x < span.$2) return id;
        }
        return null;
      }

      return hitIn(trailingIds) ?? hitIn(leadingIds);
    }
    return _find(x - leadingPinnedWidth + scroll);
  }

  /// Returns the visible leaf column id at start-relative offset [x],
  /// accounting for scrolled-past columns stuck over the body region.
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

  /// Whether any column uses scrolled-past pinning or a pinned scroll area.
  @internal
  bool get hasComplexPinning =>
      _scrolledPastIds.isNotEmpty ||
      leadingScrollAreaIds.isNotEmpty ||
      trailingScrollAreaIds.isNotEmpty;

  // Memoized window results (full cache, staggered half cache, zero cache) so
  // all rows in a frame share cached List<Object>s and identical(next,
  // _windowIds) short-circuits in O(1) on scroll ticks.
  final _MzWindowMemo _windowMemo = _MzWindowMemo();
  final _MzWindowMemo _altWindowMemo = _MzWindowMemo();
  final _MzWindowMemo _zeroWindowMemo = _MzWindowMemo();

  /// Returns the display-ordered column ids within [cacheExtent] of each
  /// scrollable region, always including pinned and scrolled-past columns.
  @internal
  List<Object> windowAt({
    required double scroll,
    required double leadingScrollAreaScroll,
    required double trailingScrollAreaScroll,
    required double cacheExtent,
  }) {
    final (lead, trail) = (leadingScrollAreaScroll, trailingScrollAreaScroll);
    final memo = cacheExtent == 0
        ? _zeroWindowMemo
        : (_windowMemo.ids == null || cacheExtent == _windowMemo.offsets?.$4
              ? _windowMemo
              : _altWindowMemo);
    final cached = memo.ids;
    final key = (scroll, lead, trail, cacheExtent);
    if (cached != null && key == memo.offsets) return cached;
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
    final o = memo.offsets;
    final areasSame =
        (leadingScrollAreaIds.isEmpty && trailingScrollAreaIds.isEmpty) ||
        (o != null && lead == o.$2 && trail == o.$3 && cacheExtent == o.$4);
    if (cached != null &&
        areasSame &&
        first == memo.bodyFirst &&
        end == memo.bodyEnd) {
      memo.offsets = key;
      return cached;
    }
    bool areaShows(Object id, {required bool leading}) {
      final (at, w) = (pinnedStartOf(id), widthById[id]);
      if (at == null || w == null) return false;
      final (off, aStart, aW) = leading
          ? (lead, leadingScrollAreaStart, leadingScrollAreaWidth)
          : (trail, trailingScrollAreaStart, trailingScrollAreaWidth);
      final start = at - off;
      return start + w > aStart - cacheExtent &&
          start < aStart + aW + cacheExtent;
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
    memo
      ..offsets = key
      ..bodyFirst = first
      ..bodyEnd = end;
    if (cached != null && listEquals(next, cached)) return cached;
    return memo.ids = next;
  }

  // Indices of _scrolledPastIds in bodyIds, in ascending order.
  late final List<int> _scrolledPastIndices = _scrolledPastIds.isEmpty
      ? const []
      : [
          for (var i = 0; i < bodyIds.length; i++)
            if (_scrolledPastEdges.containsKey(bodyIds[i])) i,
        ];

  /// Returns the painted logical `(start, end)` span of column [id], clamping
  /// scrolled-past columns to their sticky edge once scrolled past.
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

  // Scrolled-past column ids in body slot order.
  late final List<Object> _scrolledPastIds = [
    for (final id in bodyIds)
      if (pinById[id]
          case .leadingWhenScrolledPast || .trailingWhenScrolledPast)
        id,
  ];

  // Sticky logical edge offset for each scrolled-past column.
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

  /// Returns the logical `(start, end)` extent of column [id] in a row of
  /// [viewportWidth], or `null` if [id] is not laid out or scrolled completely
  /// outside its scroll area.
  ///
  /// Offsets body columns by [scroll] and scroll-area columns by
  /// [leadingScrollAreaScroll] or [trailingScrollAreaScroll], clipping
  /// scroll-area spans to their region bounds.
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

  /// Returns `(leading, trailing)` cumulative widths of scrolled-past columns
  /// currently stuck at each pinned edge at body [scroll].
  @internal
  (double, double) stuckWidths(double scroll) {
    if (_scrolledPastIds.isEmpty) return (0.0, 0.0);
    if (_windowMemo.stuck case (final s, final l, final t) when s == scroll) {
      return (l, t);
    }
    var (lead, trail) = (0.0, 0.0);
    for (final id in _scrolledPastIds) {
      final (shown, own) = (
        shownSpanOf(id, scroll: scroll),
        spanOf(id, scroll: scroll),
      );
      if (shown == null || own == null || shown.$1 == own.$1) continue;
      final w = widthById[id] ?? 0;
      pinById[id] == .leadingWhenScrolledPast ? lead += w : trail += w;
    }
    _windowMemo.stuck = (scroll, lead, trail);
    return (lead, trail);
  }

  static int _bisect(int lo, int hi, bool Function(int mid) test) {
    var (a, b) = (lo, hi);
    while (a < b) {
      final mid = (a + b) >> 1;
      test(mid) ? b = mid : a = mid + 1;
    }
    return a;
  }

  // The body column whose span holds [offset] (from the body's start):
  // a binary search over the body columns' ends.
  Object? _find(double offset) {
    if (offset < 0) return null;
    final at = _bisect(0, _bodyEnds.length, (i) => offset < _bodyEnds[i]);
    return at < _bodyEnds.length ? bodyIds[at] : null;
  }
}

final class _MzWindowMemo {
  (double, double, double, double)? offsets;
  int bodyFirst = -1;
  int bodyEnd = -1;
  List<Object>? ids;
  (double, double, double)? stuck;
}
