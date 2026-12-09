import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/columns/mz_column_plan.dart';
import 'package:mz_table/src/columns/mz_column_width_solve.dart';
import 'package:mz_table/src/localizations/mz_table_localizations.dart';
import 'package:mz_table/src/rendering/mz_row_cell.dart';
import 'package:mz_table/src/rendering/mz_text_cache.dart';
import 'package:mz_table/src/table/mz_table_scope.dart';
import 'package:mz_table/src/theme/mz_table_theme_data.dart';
import 'package:mz_table/src/theme/mz_table_tokens.dart' show MzTableTokens;

/// Returns whether two [MzTableHorizontalOffsets] hold the exact same offset
/// objects.
@internal
bool mzSameOffsets(MzTableHorizontalOffsets a, MzTableHorizontalOffsets b) =>
    identical(a.body, b.body) &&
    identical(a.leading, b.leading) &&
    identical(a.trailing, b.trailing);

/// Attaches ([add] true) or detaches [fn] on every active offset of [h].
@internal
void mzListenOffsets(
  MzTableHorizontalOffsets h,
  VoidCallback fn, {
  required bool add,
}) {
  if (add) {
    h.body.addListener(fn);
    h.leading?.addListener(fn);
    h.trailing?.addListener(fn);
  } else {
    h.body.removeListener(fn);
    h.leading?.removeListener(fn);
    h.trailing?.removeListener(fn);
  }
}

/// The strip labels over a table of [plan] under its header
/// ([headerExtent] high), or null when no column can be a strip (none
/// minimized by the app, no budget that minimizes).
@internal
Widget? mzStripLabels(
  BuildContext context,
  MzColumnPlan plan,
  MzTableHorizontalOffsets horizontal, {
  required double headerExtent,
  required MzTableThemeData theme,
  required MzTextCache textCache,
}) {
  if (!(plan.pinBudget?.minimizeFirst ?? false) &&
      !plan.allLeaves.any((c) => c.minimized)) {
    return null;
  }
  return MzStripLabels(
    plan: plan,
    horizontal: horizontal,
    top: headerExtent,
    textCache: textCache,
    untitled: MzTableLocalizations.of(context).untitledColumn,
    style: mzStripLabelStyle(context),
    fill: theme.pinTheme.minimizedFill,
    line: theme.border?.column?.style == .none
        ? 0
        : theme.border?.column?.width ?? 0,
  );
}

/// The style a minimized column's strip names its column in: the theme's
/// caption in its surface's text color (the caption alone may be a faint
/// tab label, as Cupertino's is), as the status bar's.
@internal
TextStyle mzStripLabelStyle(BuildContext context) {
  final tokens = MzTableTokens.of(context);
  return (tokens.typography.caption ?? const TextStyle(fontSize: 12)).copyWith(
    color: tokens.colors.onSurface,
  );
}

/// The labels of the minimized columns' strips (R17.1), turned on their side at
/// the top of each strip, as the 1.x table's strips showed them: the strip's
/// fill over the header (and its bands), where the label starts over the header
/// strip's restore marker.
///
/// One box in the table's overlay layer (`MzTableNode.overlay`) that only
/// paints.
///
/// Follows `RenderEditable` painting its offset: it listens to the
/// table's horizontal offsets and the drag preview
/// (`MzColumnPlan.preview`) and repaints, so a sideways scroll or a drag
/// builds and lays out nothing here. It takes no pointer (a tap on a
/// strip reaches the row under it, which opens the column) and adds no
/// semantics (the header's strip is the screen reader's button).
@internal
class MzStripLabels extends LeafRenderObjectWidget {
  /// Creates an [MzStripLabels] representing the strips' labels of [plan], over
  /// a header [top] high.
  const MzStripLabels({
    required this.plan,
    required this.horizontal,
    required this.top,
    required this.textCache,
    required this.style,
    required this.untitled,
    this.fill,
    this.line = 0,
    super.key,
  });

  /// The table's columns.
  final MzColumnPlan plan;

  /// The offsets the rows paint at.
  final MzTableHorizontalOffsets horizontal;

  /// The header's extent (its bands included), which the strips' [fill]
  /// covers.
  final double top;

  /// The table's text cache, which lays the labels out.
  final MzTextCache textCache;

  /// The labels' text style.
  final TextStyle style;

  /// The name of a column whose header the app builds without a title
  /// (`MzColumn.labelOr`).
  final String untitled;

  /// `MzTablePinThemeData.minimizedFill`, painted over the header part of
  /// each strip.
  final Color? fill;

  /// The column line's width, left showing at each strip's end edge.
  final double line;

  @override
  RenderMzStripLabels createRenderObject(BuildContext context) =>
      RenderMzStripLabels(
        this,
        Directionality.of(context),
        MediaQuery.textScalerOf(context),
      );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderMzStripLabels renderObject,
  ) => renderObject.update(
    this,
    Directionality.of(context),
    MediaQuery.textScalerOf(context),
  );
}

/// The render object of [MzStripLabels]: it lays out (and so paints)
/// again on a font change, as `RenderParagraph` does.
@internal
class RenderMzStripLabels extends RenderBox
    with RelayoutWhenSystemFontsChangeMixin {
  /// Creates a [RenderMzStripLabels] that paints [_w]'s strip labels.
  RenderMzStripLabels(this._w, this._textDirection, this._textScaler);

  MzStripLabels _w;
  TextDirection _textDirection;
  TextScaler _textScaler;

  /// The header's extent covered by each strip's fill.
  double get top => _w.top;

  /// The labels' text style.
  TextStyle get style => _w.style;

  void _listen({required bool add}) {
    if (add) {
      _w.plan.preview?.addListener(markNeedsPaint);
    } else {
      _w.plan.preview?.removeListener(markNeedsPaint);
    }
    mzListenOffsets(_w.horizontal, markNeedsPaint, add: add);
  }

  /// Updates the box's configuration from its widget.
  void update(
    MzStripLabels w,
    TextDirection textDirection,
    TextScaler textScaler,
  ) {
    final old = _w;
    final listenersChanged =
        !identical(w.plan, old.plan) ||
        !mzSameOffsets(w.horizontal, old.horizontal);
    if (attached && listenersChanged) _listen(add: false);
    _w = w;
    if (attached && listenersChanged) _listen(add: true);
    if (listenersChanged ||
        w.top != old.top ||
        !identical(w.textCache, old.textCache) ||
        w.style != old.style ||
        w.untitled != old.untitled ||
        w.fill != old.fill ||
        w.line != old.line ||
        textDirection != _textDirection ||
        textScaler != _textScaler) {
      _textDirection = textDirection;
      _textScaler = textScaler;
      markNeedsPaint();
    }
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _listen(add: true);
  }

  @override
  void detach() {
    _listen(add: false);
    super.detach();
  }

  // A sideways scroll repaints the labels alone, not the table under them.
  @override
  bool get isRepaintBoundary => true;

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  bool hitTestSelf(Offset position) => false;

  /// The strips that show, as (label, start, end) in logical x.
  @visibleForTesting
  List<(String, double, double)> get strips => [
    for (final (label, _, _, start, end) in _strips(size.width))
      (label, start, end),
  ];

  // The strips that show, as (label, span start, span end, shown start,
  // shown end) in logical x: the whole strip, and the part of it that
  // shows.
  List<(String, double, double, double, double)> _strips(double width) {
    final plan = _w.plan;
    final h = _w.horizontal;
    final bodyScroll = mzPixelsOf(h.body);
    final leadScroll = mzPixelsOf(h.leading);
    final trailScroll = mzPixelsOf(h.trailing);
    final solution = plan.solve(width);
    final out = <(String, double, double, double, double)>[];
    for (final column in plan.displayLeavesAt(width)) {
      final id = column.id;
      if (!plan.isMinimized(id) && !solution.budgetMinimizedIds.contains(id)) {
        continue;
      }
      final shown = solution.shownSpanOf(
        id,
        scroll: bodyScroll,
        leadingScrollAreaScroll: leadScroll,
        trailingScrollAreaScroll: trailScroll,
      );
      if (shown == null) continue;
      final (s, e) = _clip(solution, id, shown.$1, shown.$2, width, bodyScroll);
      if (e <= s) continue;
      var (spanStart, spanEnd) = shown;
      final inLead = solution.leadingScrollAreaIds.contains(id);
      if (inLead || solution.trailingScrollAreaIds.contains(id)) {
        if ((solution.pinnedStartOf(id), solution.widthById[id]) case (
          final p?,
          final w?,
        )) {
          spanStart = p - (inLead ? leadScroll : trailScroll);
          spanEnd = spanStart + w;
        }
      }
      out.add((column.labelOr(_w.untitled), spanStart, spanEnd, s, e));
    }
    return out;
  }

  static (double, double) _clip(
    MzColumnSolution solution,
    Object id,
    double start,
    double end,
    double width,
    double scroll,
  ) {
    final pin = solution.pinById[id];
    if (pin == .leading || pin == .trailing) return (start, end);
    final (stuckLead, stuckTrail) = pin == .none
        ? solution.stuckWidths(scroll)
        : (0.0, 0.0);
    return (
      math.max(start, solution.leadingPinnedWidth + stuckLead),
      math.min(end, width - solution.trailingPinnedWidth - stuckTrail),
    );
  }

  final Paint _fillPaint = Paint();

  @override
  void paint(PaintingContext context, Offset offset) {
    final canvas = context.canvas;
    final rtl = _textDirection == .rtl;
    final room = size.height - 16;
    final line = _w.line;
    final fill = _w.fill == null || _w.top <= 0
        ? null
        : (_fillPaint..color = _w.fill!);
    for (final (label, spanStart, spanEnd, start, end) in _strips(size.width)) {
      // The strip without its column line, cut to the part that shows, as
      // the rows paint it (physical x).
      final stripWidth = math.max<double>(0, spanEnd - spanStart - line);
      final left = rtl ? size.width - spanEnd + line : spanStart;
      final clip = Rect.fromLTRB(
        math.max(left, rtl ? size.width - end : start),
        0,
        math.min(left + stripWidth, rtl ? size.width - start : end),
        size.height,
      ).shift(offset);
      if (clip.width <= 0) continue;
      canvas
        ..save()
        ..clipRect(clip);
      // Over the header strip's restore marker, as the 1.x table's strip lay
      // over it.
      if (fill != null) {
        canvas.drawRect(
          Rect.fromLTWH(offset.dx + left, offset.dy, stripWidth, _w.top),
          fill,
        );
      }
      if (label.isNotEmpty && room > 0) {
        // From the table's text cache, which a font change empties, and
        // let go of once painted, as the timeline's labels are.
        final painter = _w.textCache.paragraph(
          label,
          _w.style,
          _textDirection,
          _textScaler,
          width: room,
          ellipsis: true,
        );
        // A quarter turn clockwise, as RotatedBox(quarterTurns: 1): the
        // text reads down the strip from its top, centred across it.
        canvas
          ..translate(
            offset.dx + left + (stripWidth + painter.height) / 2,
            offset.dy + 8,
          )
          ..rotate(math.pi / 2);
        painter
          ..paint(canvas, Offset.zero)
          ..discard();
      }
      canvas.restore();
    }
  }
}

/// The collapsed body's strip over a table of [plan] whose pin budget lets
/// a chained resize collapse the body (`MzPinBudget.collapsibleBody`), or
/// null when it cannot: a tap on it calls [onRestore].
@internal
Widget? mzCollapsedBody(
  BuildContext context,
  MzColumnPlan plan, {
  required VoidCallback onRestore,
  required double headerExtent,
  required MzTableThemeData theme,
}) {
  final budget = plan.pinBudget;
  if (budget == null || !budget.collapsibleBody || budget.minBody == null) {
    return null;
  }
  final first = plan.leaves.where((c) => plan.pinOf(c).isBodyLaid).firstOrNull;
  final strings = MzTableLocalizations.of(context);
  final label = first?.labelOr(strings.untitledColumn);
  return MzCollapsedBody(
    plan: plan,
    child: Semantics(
      button: true,
      label: label,
      hint: strings.restoreColumn,
      onTap: onRestore,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: .opaque,
        onTap: onRestore,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: ColoredBox(
            color: theme.pinTheme.minimizedFill ?? const Color(0x00000000),
            child: ClipRect(
              child: Stack(
                children: [
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    height: headerExtent,
                    child: Center(
                      child: MzTableThemeData.icon(
                        context,
                        .previousPage,
                        size: 16,
                      ),
                    ),
                  ),
                  if (label != null)
                    Positioned.fill(
                      top: headerExtent,
                      child: Padding(
                        padding: const .symmetric(vertical: 8),
                        child: Align(
                          alignment: .topCenter,
                          child: RotatedBox(
                            quarterTurns: 1,
                            child: Text(
                              label,
                              maxLines: 1,
                              overflow: .ellipsis,
                              style: mzStripLabelStyle(context),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// The scrolling body shown as one strip while a chained resize holds it
/// below its `MzPinBudget.minBody` (`MzPinBudget.collapsibleBody`): its
/// [child] (the restore arrow and the first body column's label on its
/// side) laid over the body's place in the table's overlay layer
/// (`MzTableNode.overlay`), as the 1.x table's collapsed body showed.
///
/// Follows `RenderOffstage`: the box lays its child out at the body's
/// place at [plan]'s solve (and again as the drag preview changes), and
/// paints, hit-tests and adds semantics only while the body is collapsed
/// (its floor set, no wider than a strip).
@internal
class MzCollapsedBody extends SingleChildRenderObjectWidget {
  /// Creates an [MzCollapsedBody] representing the collapsed body of [plan].
  const MzCollapsedBody({required this.plan, super.child, super.key});

  /// The table's columns.
  final MzColumnPlan plan;

  @override
  RenderMzCollapsedBody createRenderObject(BuildContext context) =>
      RenderMzCollapsedBody(
        plan: plan,
        textDirection: Directionality.of(context),
      );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderMzCollapsedBody renderObject,
  ) {
    renderObject
      ..plan = plan
      ..textDirection = Directionality.of(context);
  }
}

/// The render object of [MzCollapsedBody].
@internal
class RenderMzCollapsedBody extends RenderShiftedBox {
  /// Creates a [RenderMzCollapsedBody] that lays out its child over the body
  /// of [plan] while it is collapsed.
  RenderMzCollapsedBody({required this._plan, required this._textDirection})
    : super(null);

  MzColumnPlan get plan => _plan;
  MzColumnPlan _plan;
  set plan(MzColumnPlan value) {
    if (identical(value, _plan)) return;
    if (attached) _plan.preview?.removeListener(markNeedsLayout);
    _plan = value;
    if (attached) _plan.preview?.addListener(markNeedsLayout);
    markNeedsLayout();
  }

  TextDirection get textDirection => _textDirection;
  TextDirection _textDirection;
  set textDirection(TextDirection value) {
    if (value == _textDirection) return;
    _textDirection = value;
    markNeedsLayout();
  }

  /// Whether the body shows as a strip at the last layout.
  bool get collapsed => _collapsed;
  bool _collapsed = false;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _plan.preview?.addListener(markNeedsLayout);
  }

  @override
  void detach() {
    _plan.preview?.removeListener(markNeedsLayout);
    super.detach();
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  void performLayout() {
    size = constraints.biggest;
    final solution = _plan.solve(size.width);
    final body = math.max<double>(
      0,
      size.width - solution.leadingPinnedWidth - solution.trailingPinnedWidth,
    );
    final floor = _plan.preview?.value?.bodyFloor ?? _plan.bodyFloor;
    final wasCollapsed = _collapsed;
    _collapsed =
        floor != null &&
        floor.isFinite &&
        body <= _plan.minimizedExtent + mzWidthEpsilon;
    if (wasCollapsed != _collapsed) markNeedsSemanticsUpdate();
    final child = this.child;
    if (child == null) return;
    child.layout(BoxConstraints.tight(Size(body, size.height)));
    (child.parentData! as BoxParentData).offset = Offset(
      _textDirection == .rtl
          ? solution.trailingPinnedWidth
          : solution.leadingPinnedWidth,
      0,
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_collapsed) super.paint(context, offset);
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) =>
      _collapsed && super.hitTest(result, position: position);

  @override
  bool hitTestSelf(Offset position) => false;

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    if (_collapsed) super.visitChildrenForSemantics(visitor);
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(
      FlagProperty('collapsed', value: _collapsed, ifTrue: 'collapsed'),
    );
  }
}
