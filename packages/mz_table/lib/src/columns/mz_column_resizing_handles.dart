import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/columns/mz_column_plan.dart';
import 'package:mz_table/src/columns/mz_column_resizing.dart';
import 'package:mz_table/src/columns/mz_column_width_solve.dart';
import 'package:mz_table/src/header/mz_header_cell.dart' show MzBandLayout;
import 'package:mz_table/src/pinning/mz_strip_labels.dart';
import 'package:mz_table/src/rendering/mz_row_cell.dart';
import 'package:mz_table/src/rendering/mz_table_node.dart';
import 'package:mz_table/src/rendering/render_mz_header_bands.dart';
import 'package:mz_table/src/table/mz_table_scope.dart';
import 'package:mz_table/src/theme/mz_table_tokens.dart' show MzTableTokens;

// ---- The resize handles of mz_column_resizing ---------------------------

/// The resizable column whose grab zone holds the row-local [x] in a
/// header row [width] wide at [solution], or null: the zone of each
/// column in [shown] that [resizes] is [zone] wide inside its trailing
/// edge where the offsets show it; a body column's is cut to the body
/// (it never reaches over the pins), and a scroll area column cut by its
/// region has none.
@internal
Object? mzResizeZoneAt(
  MzColumnSolution solution,
  List<MzColumn> shown,
  double x,
  double width, {
  required double zone,
  required bool Function(MzColumn column) resizes,
  required bool Function(Object id) minimized,
  bool Function(Object id)? isStrip,
  TextDirection textDirection = .ltr,
  double scroll = 0,
  double leadingScrollAreaScroll = 0,
  double trailingScrollAreaScroll = 0,
  Map<Object, MzColumn>? byId,
}) {
  final logical = textDirection == .rtl ? width - x : x;
  final bodyStart = solution.leadingPinnedWidth;
  final bodyEnd = width - solution.trailingPinnedWidth;
  final (stuckLead, stuckTrail) = solution.stuckWidths(scroll);
  final plainStart = bodyStart + stuckLead;
  final plainEnd = bodyEnd - stuckTrail;
  Object? check(MzColumn column) {
    if (!resizes(column) || minimized(column.id)) return null;
    final span = solution.shownSpanOf(
      column.id,
      scroll: scroll,
      leadingScrollAreaScroll: leadingScrollAreaScroll,
      trailingScrollAreaScroll: trailingScrollAreaScroll,
    );
    if (span == null) return null;
    final columnWidth = solution.widthById[column.id] ?? 0;
    if (span.$2 - span.$1 < columnWidth - kMzEdgeTolerance) return null;
    final effectiveZone = (isStrip?.call(column.id) ?? false)
        ? math.min(zone, columnWidth / 3)
        : zone;
    var from = math.max(span.$1, span.$2 - effectiveZone);
    var to = span.$2;
    final pin = solution.pinById[column.id];
    if (pin != .leading && pin != .trailing) {
      from = math.max(from, pin == .none ? plainStart : bodyStart);
      to = math.min(to, pin == .none ? plainEnd : bodyEnd);
    }
    return logical >= from && logical <= to ? column.id : null;
  }

  final map = byId ?? {for (final c in shown) c.id: c};
  // Trailing pins paint over leading pins; check in reverse paint order.
  for (final id in [...solution.trailingIds, ...solution.leadingIds]) {
    if (map[id] case final c? when check(c) != null) return id;
  }
  if (logical >= bodyStart && logical <= bodyEnd) {
    Object? probe(double at) => solution.shownColumnAt(
      at,
      scroll: scroll,
      leadingScrollAreaScroll: leadingScrollAreaScroll,
      trailingScrollAreaScroll: trailingScrollAreaScroll,
    );
    Object? checkId(Object? id) =>
        id != null && map[id] != null && check(map[id]!) != null ? id : null;
    final a = probe(math.max(bodyStart, logical - 1e-6));
    if (checkId(a) != null) return a;
    final b = probe(logical);
    if (b != a && checkId(b) != null) return b;
  }
  return null;
}

/// What the resize handles report to the table: a drag's start on the
/// zone of column [id], in a table [width] wide.
@internal
typedef MzResizeDragStart = void Function(
  Object id,
  Offset globalPosition,
  double width,
);

/// The resize handles of a table's resizable columns: one box in the
/// table's overlay layer, hit only on a grab zone (`mzResizeZoneAt`),
/// where the mouse shows the column-resize cursor.
///
/// Placed as `RawScrollbar` places its thumb: the zones follow the plan,
/// the sideways offsets and the header's extents ([header], [bandExtent],
/// `mzBandEdgeOf`) as the box is hit and painted, so a scroll or a resize
/// moves them without a build. In the header a zone takes every pointer;
/// in the rows ([MzResizeVicinity.column]) only the mouse, and the rows
/// are hit as well, except where [yieldsAt] keeps the pointer for the row.
///
/// The box owns one `TapAndHorizontalDragGestureRecognizer`, as `Slider`
/// does: drags resize, a double tap fits. A mouse press on a zone wins the
/// arena at once, so the row under it never sees a tap.
@internal
class MzResizeHandles extends LeafRenderObjectWidget {
  /// Creates an [MzResizeHandles] widget hosting resize handles for
  /// [resizing]'s columns.
  const MzResizeHandles({
    required this.resizing,
    required this.header,
    required this.bandExtent,
    required this.bandLayout,
    required this.onStart,
    required this.onUpdate,
    required this.onEnd,
    required this.onFit,
    required this.active,
    this.onOpenStrip,
    this.yieldsAt,
    super.key,
  });

  /// The table's resize settings.
  final MzColumnResizing resizing;

  /// The header's declared height at the top of the box, its bands
  /// included (`MzTableHeader.height` or the theme's, and
  /// `MzColumnPlan.bandDepth` bands); null without a header.
  final double? header;

  /// The height of a band of column groups (`MzTableThemeData.bandHeight`).
  final double bandExtent;

  /// How the bands lay out (`MzTableHeaderCellThemeData.bandLayout`).
  final MzBandLayout bandLayout;

  /// A drag started on the zone of a column.
  final MzResizeDragStart onStart;

  /// The drag moved: its whole travel towards the end, and the pointer.
  final void Function(double travel, Offset globalPosition) onUpdate;

  /// Callback that runs when the drag ends (`true` when canceled).
  final ValueChanged<bool> onEnd;

  /// A double tap on the zone of a column.
  final ValueChanged<Object> onFit;

  /// A single tap on the resize zone of a minimized strip in chain mode,
  /// restoring the column instead of swallowing the tap.
  final ValueChanged<Object>? onOpenStrip;

  /// The column a drag resizes now, whose edge shows the indicator.
  final ValueListenable<Object?> active;

  /// Whether a zone leaves the press at a global position to a scrollbar or
  /// the row under it.
  final bool Function(Offset position, {bool inHeader})? yieldsAt;

  @override
  RenderMzResizeHandles createRenderObject(BuildContext context) =>
      RenderMzResizeHandles(
        this,
        MzTableScope.of(context),
        Directionality.of(context),
        _hoverOf(context),
      );

  BorderSide _hoverOf(BuildContext context) =>
      resizing.theme.hoverIndicator ??
      BorderSide(width: 2, color: MzTableTokens.of(context).colors.primary);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderMzResizeHandles renderObject,
  ) => renderObject.update(
    this,
    MzTableScope.of(context),
    Directionality.of(context),
    _hoverOf(context),
  );
}

// A `TapAndHorizontalDragGestureRecognizer` that wins a mouse press at
// once, as `EagerGestureRecognizer` does: its drag still starts only
// past the slop, and its taps are still counted.
class _MzZoneGestures extends TapAndHorizontalDragGestureRecognizer {
  _MzZoneGestures({super.debugOwner, this.onRejected});

  final VoidCallback? onRejected;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    if (event.kind == .mouse) resolve(.accepted);
  }

  @override
  void rejectGesture(int pointer) {
    super.rejectGesture(pointer);
    onRejected?.call();
  }
}

/// The render box of [MzResizeHandles].
@internal
class RenderMzResizeHandles extends RenderBox
    implements MouseTrackerAnnotation {
  /// Creates a [RenderMzResizeHandles] that paints and hit-tests resize
  /// handles over the table at [_scope]'s offsets.
  RenderMzResizeHandles(
    this._w,
    this._scope,
    this._textDirection,
    this._hoverIndicator,
  );

  MzResizeHandles _w;
  MzTableScope _scope;
  TextDirection _textDirection;
  BorderSide _hoverIndicator;

  void _listen({required bool add}) {
    if (add) {
      _scope.plan.preview?.addListener(markNeedsPaint);
      _w.active.addListener(_onActiveChanged);
    } else {
      _scope.plan.preview?.removeListener(markNeedsPaint);
      _w.active.removeListener(_onActiveChanged);
    }
    mzListenOffsets(_scope.horizontal, markNeedsPaint, add: add);
  }

  /// Updates the box's configuration from its widget and scope.
  void update(
    MzResizeHandles w,
    MzTableScope scope,
    TextDirection textDirection,
    BorderSide hoverIndicator,
  ) {
    final oldW = _w;
    final oldScope = _scope;
    final planChanged = !identical(scope.plan, oldScope.plan);
    final listenersChanged =
        planChanged ||
        !mzSameOffsets(scope.horizontal, oldScope.horizontal) ||
        !identical(w.active, oldW.active);
    if (attached && listenersChanged) _listen(add: false);
    _w = w;
    _scope = scope;
    if (attached && listenersChanged) _listen(add: true);
    if (planChanged || w.resizing != oldW.resizing) {
      if (_hovered case final id?) {
        final col = scope.plan.leavesById[id];
        if (col == null || !w.resizing.resizes(col)) _hovered = null;
      }
    }
    if (listenersChanged ||
        textDirection != _textDirection ||
        hoverIndicator != _hoverIndicator ||
        w.resizing != oldW.resizing ||
        w.header != oldW.header ||
        w.bandExtent != oldW.bandExtent ||
        w.bandLayout != oldW.bandLayout) {
      _textDirection = textDirection;
      _hoverIndicator = hoverIndicator;
      markNeedsPaint();
    }
  }

  // The column whose zone the mouse is over.
  Object? _hovered;

  // The column the pointer down was on, and the header row's width then.
  Object? _pressed;
  Object? _lastTapId;
  double _pressWidth = 0;

  // The mouse pressed on a zone and held: the box stays hit wherever it
  // goes, as the drag's edge follows a frame behind the pointer (as in
  // the 1.x table), so the cursor never flickers to what is under it.
  int? _heldMouse;

  _MzZoneGestures? _gestures;
  _MzZoneGestures get _gestureRecognizer => _gestures ??=
      _MzZoneGestures(debugOwner: this, onRejected: () => _end(cancelled: true))
        ..dragStartBehavior = .down
        ..onDragStart = _dragStart
        ..onDragUpdate = _dragUpdate
        ..onDragEnd = ((_) => _end(cancelled: false))
        ..onCancel = (() => _end(cancelled: true))
        ..onTapUp = _tapUp;

  void _onActiveChanged() {
    if (_w.active.value == null) {
      _heldMouse = null;
      _pressed = null;
    }
    markNeedsPaint();
  }

  bool get _rtl => _textDirection == .rtl;

  void _dragStart(TapDragStartDetails details) {
    final id = _pressed;
    if (id != null) _w.onStart(id, details.globalPosition, _pressWidth);
  }

  void _dragUpdate(TapDragUpdateDetails details) {
    if (_pressed == null) return;
    // The edge moves towards the end: right in left-to-right text.
    final dx = details.offsetFromOrigin.dx;
    _w.onUpdate(_rtl ? -dx : dx, details.globalPosition);
  }

  void _end({required bool cancelled}) {
    if (_pressed == null) return;
    _pressed = null;
    if (_w.active.value != null) _w.onEnd(cancelled);
  }

  bool _isStrip(Object id) {
    final plan = _scope.plan;
    if (plan.isMinimized(id)) return true;
    final width = size.width;
    return width > 0 && plan.solve(width).budgetMinimizedIds.contains(id);
  }

  void _tapUp(TapDragUpDetails details) {
    final id = _pressed;
    _pressed = null;
    final prev = _lastTapId;
    _lastTapId = details.consecutiveTapCount == 1 ? id : null;
    if (id == null) return;
    if (details.consecutiveTapCount == 1 &&
        _w.resizing.resolvedBehavior == .chain &&
        _isStrip(id)) {
      _lastTapId = null;
      _w.onOpenStrip?.call(id);
      return;
    }
    if (details.consecutiveTapCount != 2 ||
        prev != id ||
        !_w.resizing.fitOnDoubleTap) {
      return;
    }
    _w.onFit(id);
  }

  RenderMzTableNode? get _tableNode {
    for (var node = parent; node != null; node = node.parent) {
      if (node is RenderMzTableNode) return node;
    }
    return null;
  }

  ({double top, double bottom, double origin})? get _headerSpan {
    final declared = _w.header;
    if (declared == null) return null;
    if (_tableNode case final node?) {
      final height = node.headerMetrics()?.height ?? declared;
      return node.headerSpan(height);
    }
    return (top: 0, bottom: declared, origin: 0);
  }

  (MzColumnPlan, MzColumnSolution, MzBandLayout, List<MzHeaderBandRow>)? _bands;

  List<MzHeaderBandRow> _cachedBandRows(
    MzColumnPlan plan,
    MzColumnSolution solution,
  ) {
    if (_bands case (final p, final s, final l, final rows)
        when identical(p, plan) &&
            identical(s, solution) &&
            l == _w.bandLayout) {
      return rows;
    }
    final rows = mzHeaderBandRows(plan, solution, _w.bandLayout);
    _bands = (plan, solution, _w.bandLayout, rows);
    return rows;
  }

  // Where column [id]'s line starts in the header: under the groups that
  // go on past its edge (as in the 1.x table), at the laid-out band top
  // (falling back to the declared band height before layout).
  double _edgeTop(Object id) {
    final plan = _scope.plan;
    if (_w.header == null || plan.bandDepth == 0) return 0;
    final solution = plan.solve(size.width);
    final band = mzBandEdgeOf(
      _cachedBandRows(plan, solution),
      plan.displayLeavesAt(size.width),
      id,
    );
    final tops = _tableNode?.headerMetrics()?.bandTops;
    if (tops != null && band < tops.length) return tops[band];
    return band * _w.bandExtent;
  }

  // The column whose zone [zone] wide holds the row-local [x] in a row
  // [width] wide, read at the current offsets.
  Object? _zoneAt(double x, double width, double zone) {
    final plan = _scope.plan;
    final h = _scope.horizontal;
    final solution = plan.solve(width);
    bool strip(Object id) =>
        plan.isMinimized(id) || solution.budgetMinimizedIds.contains(id);
    return mzResizeZoneAt(
      solution,
      plan.displayLeavesAt(width),
      x,
      width,
      zone: zone,
      resizes: _w.resizing.resizes,
      // A chained resize's strip keeps its edge, to be dragged open.
      minimized: (id) => _w.resizing.resolvedBehavior != .chain && strip(id),
      isStrip: strip,
      textDirection: _textDirection,
      scroll: mzPixelsOf(h.body),
      leadingScrollAreaScroll: mzPixelsOf(h.leading),
      trailingScrollAreaScroll: mzPixelsOf(h.trailing),
      byId: plan.leavesById,
    );
  }

  // The zone under [local]: its column, whether it is in the header, and
  // whether only a finger takes it there (past the mouse's zone).
  ({Object id, bool header, bool touchOnly, double width})? _hit(Offset local) {
    final span = _headerSpan;
    final inHeader =
        span != null && local.dy >= span.top && local.dy < span.bottom;
    if (!inHeader &&
        (_w.resizing.resolvedVicinity == .header ||
            (span != null && local.dy < span.top))) {
      return null;
    }
    final width = size.width;
    final x = local.dx;
    final theme = _w.resizing.theme;
    final mouse = theme.handleWidth;
    final wide = inHeader ? math.max(mouse, theme.touchHandleWidth) : mouse;
    final id = _zoneAt(x, width, wide);
    if (id == null || (inHeader && local.dy < span.origin + _edgeTop(id))) {
      return null;
    }
    if ((_w.yieldsAt?.call(localToGlobal(local), inHeader: inHeader) ??
            false) ||
        (!inHeader &&
            (_tableNode
                    ?.mergedEdgeGaps(
                      id,
                      this,
                      fromY: local.dy,
                      toY: local.dy + 0.5,
                    )
                    .isNotEmpty ??
                false))) {
      return null;
    }
    final touchOnly = wide > mouse && _zoneAt(x, width, mouse) != id;
    return (id: id, header: inHeader, touchOnly: touchOnly, width: width);
  }

  // ---- Hit testing: only the zones are the handles' -----------------------

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  bool _hitTouchOnly = false;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (!size.contains(position)) return false;
    // Anywhere while a column is being resized: the cursor keeps with the
    // drag.
    if (_w.active.value != null || _heldMouse != null) {
      _hitTouchOnly = false;
      result.add(BoxHitTestEntry(this, position));
      return true;
    }
    final hit = _hit(position);
    if (hit == null) return false;
    _hitTouchOnly = hit.touchOnly;
    result.add(BoxHitTestEntry(this, position));
    // The header under a zone gets nothing; the rows (and the header
    // under a finger's wider zone) are hit as well.
    return hit.header && !hit.touchOnly;
  }

  @override
  void handleEvent(PointerEvent event, BoxHitTestEntry entry) {
    switch (event) {
      case PointerDownEvent(:final kind, :final buttons):
        if (_pressed != null) return;
        final mouse = kind == .mouse;
        if (mouse && buttons != kPrimaryMouseButton) return;
        final hit = _hit(entry.localPosition);
        if (hit == null || (hit.header ? mouse && hit.touchOnly : !mouse)) {
          return;
        }
        _pressed = hit.id;
        _pressWidth = hit.width;
        if (mouse) _heldMouse = event.pointer;
        _gestureRecognizer.addPointer(event);
      case PointerUpEvent() || PointerCancelEvent()
          when event.pointer == _heldMouse:
        _heldMouse = null;
      case PointerHoverEvent():
        final hit = _hit(entry.localPosition);
        final id = hit == null || hit.touchOnly ? null : hit.id;
        if (id != _hovered) {
          _hovered = id;
          markNeedsPaint();
        }
    }
  }

  // ---- The mouse ------------------------------------------------------------

  @override
  MouseCursor get cursor =>
      _hitTouchOnly ? .defer : SystemMouseCursors.resizeColumn;

  @override
  PointerEnterEventListener? get onEnter => null;

  @override
  PointerExitEventListener get onExit => _exit;

  void _exit(PointerExitEvent event) {
    if (_hovered == null) return;
    _hovered = null;
    markNeedsPaint();
  }

  bool _validForMouseTracker = false;

  @override
  bool get validForMouseTracker => _validForMouseTracker;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _validForMouseTracker = true;
    _listen(add: true);
  }

  @override
  void detach() {
    _validForMouseTracker = false;
    _heldMouse = null;
    _hovered = _pressed = null;
    _bands = null;
    _listen(add: false);
    super.detach();
  }

  @override
  void dispose() {
    _gestures?.dispose();
    _gestures = null;
    super.dispose();
  }

  // ---- The lines ----------------------------------------------------------

  @override
  void paint(PaintingContext context, Offset offset) {
    final active = _w.active.value;
    final id = active ?? _hovered;
    if (id == null) return;
    final headerSpan = _headerSpan;
    final rect = headerSpan != null
        ? Rect.fromLTRB(0, headerSpan.top, size.width, headerSpan.bottom)
        : Offset.zero & size;
    final h = _scope.horizontal;
    final scroll = mzPixelsOf(h.body);
    final solution = _scope.plan.solve(rect.width);
    final span = solution.shownSpanOf(
      id,
      scroll: scroll,
      leadingScrollAreaScroll: mzPixelsOf(h.leading),
      trailingScrollAreaScroll: mzPixelsOf(h.trailing),
    );
    if (span == null) return;
    final pin = solution.pinById[id];
    if (pin != .leading && pin != .trailing) {
      final (stuckLead, stuckTrail) = pin == .none
          ? solution.stuckWidths(scroll)
          : (0.0, 0.0);
      final lo = solution.leadingPinnedWidth + stuckLead;
      final hi = rect.width - solution.trailingPinnedWidth - stuckTrail;
      if (span.$2 < lo - kMzEdgeTolerance || span.$2 > hi + kMzEdgeTolerance) {
        return;
      }
    }
    final edge = rect.left + (_rtl ? rect.width - span.$2 : span.$2);
    final top = headerSpan == null
        ? 0.0
        : math.max(headerSpan.top, headerSpan.origin + _edgeTop(id));
    final hoverBottom = _w.resizing.resolvedVicinity == .header
        ? rect.bottom
        : size.height;
    final maxBottom = active != null ? size.height : hoverBottom;
    final bodyFrom = headerSpan == null
        ? top
        : math.max(top, headerSpan.bottom);
    final gaps = _tableNode?.mergedEdgeGaps(
      id,
      this,
      fromY: bodyFrom,
      toY: maxBottom,
    );
    void line(BorderSide side, double x, double bottom) {
      if (side.style == .none || side.width <= 0 || bottom <= top) return;
      final paint = side.toPaint();
      var y = top;
      void seg(double to) => context.canvas.drawLine(
        offset + Offset(x, y),
        offset + Offset(x, to),
        paint,
      );
      if (gaps != null) {
        for (final (gapTop, gapBottom) in gaps) {
          if (gapBottom <= y) continue;
          if (gapTop >= bottom) break;
          if (gapTop > y) seg(gapTop);
          y = math.max(y, gapBottom);
        }
      }
      if (y < bottom) seg(bottom);
    }

    // The hover line, inside the edge, down the zone.
    final hover = _hoverIndicator;
    line(
      hover,
      _rtl ? edge + hover.width / 2 : edge - hover.width / 2,
      hoverBottom,
    );
    // The drag's line, on the edge, down the whole table.
    if (active != null) {
      if (_w.resizing.theme.indicator case final side?) {
        line(side, edge, size.height);
      }
    }
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(DiagnosticsProperty('hovered', _hovered));
  }
}
