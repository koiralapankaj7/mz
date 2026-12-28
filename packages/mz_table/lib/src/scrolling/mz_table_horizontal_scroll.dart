/// @docImport 'package:mz_table/src/rows/mz_table_app_row.dart';
/// @docImport 'package:mz_table/src/table/mz_sliver_table.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/columns/mz_column_plan.dart';
import 'package:mz_table/src/columns/mz_column_width_solve.dart';
import 'package:mz_table/src/pinning/mz_pin_shadow.dart';
import 'package:mz_table/src/rendering/mz_row_cell.dart';
import 'package:mz_table/src/rendering/mz_table_node.dart';
import 'package:mz_table/src/scrolling/mz_table_scrollbars.dart';
import 'package:mz_table/src/theme/mz_table_theme.dart';
import 'package:mz_table/src/theme/mz_table_theme_data.dart';

/// Synchronizes horizontal scrolling across all descendant [MzTable],
/// [MzSliverTable], and [MzTableRow] widgets with a single shared scroll
/// position and optional scrollbar.
///
/// Wraps [child] in a horizontal [Scrollable] whose viewport leaves [child]
/// stationary while descendant rows paint at the shared horizontal offset.
/// Descendant tables and [MzTableRow] widgets do not create their own
/// horizontal body scroll positions or body scrollbars, though pinned scroll
/// areas keep independent scroll positions. Requires bounded horizontal
/// constraints during layout.
///
/// The horizontal scroll range equals the widest solution among [plans] solved
/// at this widget's layout width. Updating [plans] (for example, after a
/// column resize) updates the scroll range accordingly. An optional
/// [controller] allows reading or driving the offset programmatically (via
/// [ScrollController.jumpTo] or [ScrollController.animateTo]), and
/// [restorationId] enables state restoration.
///
/// The [scrollbar] flag selects the horizontal bar along the bottom edge:
///
///  * `null` (default): delegates to the ambient [ScrollConfiguration]'s
///    [ScrollBehavior.buildScrollbar].
///  * `true`: displays the table-styled scrollbar from
///    [MzTableThemeData.scrollbars] on every platform inside a dedicated strip
///    beneath [child] whenever the widest plan overflows, respecting
///    [MzTableScrollbars.horizontalSpan], [MzTableScrollbars.gutterLines],
///    [MzTableScrollbars.gutterColor], and
///    [MzTableScrollbars.gutterDecoration].
///  * `false`: displays no horizontal scrollbar.
///
/// [MzTableHorizontalScroll.none] shields a subtree from any enclosing
/// [MzTableHorizontalScroll] (mirroring [PrimaryScrollController.none]) so
/// tables inside it manage their own horizontal scrolling again.
///
/// ```dart
/// final plan = MzColumnPlan(columns);
/// MzTableHorizontalScroll(
///   plans: [plan],
///   scrollbar: true,
///   child: Column(
///     children: [
///       Expanded(child: summaryTable),
///       Expanded(child: detailTable),
///     ],
///   ),
/// )
/// ```
///
/// See also:
///
///  * [MzColumnPlan], which computes the horizontal content width for each
///    linked table or row.
///  * [MzTableScrollbars], which configures the appearance of the shared
///    bottom scrollbar strip when [scrollbar] is `true`.
class MzTableHorizontalScroll extends StatelessWidget {
  /// Creates an [MzTableHorizontalScroll] that coordinates horizontal
  /// scrolling across [child] using the widest scroll extent of [plans].
  const MzTableHorizontalScroll({
    required List<MzColumnPlan> this.plans,
    required this.child,
    super.key,
    this.controller,
    this.physics,
    this.scrollbar,
    this.restorationId,
    this.dragStartBehavior = DragStartBehavior.start,
  });

  /// Creates an [MzTableHorizontalScroll] that hides any ancestor
  /// [MzTableHorizontalScroll] from [child], allowing descendant tables and
  /// rows to scroll horizontally on their own.
  const MzTableHorizontalScroll.none({required this.child, super.key})
    : plans = null,
      controller = null,
      physics = null,
      scrollbar = null,
      restorationId = null,
      dragStartBehavior = DragStartBehavior.start;

  /// The column plans of the linked tables and rows beneath this widget, or
  /// `null` when created via [MzTableHorizontalScroll.none].
  ///
  /// The widest solved plan at this widget's layout width determines the
  /// horizontal scroll extent.
  final List<MzColumnPlan>? plans;

  /// The [ScrollController] attached to the shared horizontal [Scrollable], or
  /// `null` to let [Scrollable] create an internal controller.
  final ScrollController? controller;

  /// The [ScrollPhysics] controlling how the shared horizontal scroll position
  /// responds to user input.
  final ScrollPhysics? physics;

  /// Whether and how a horizontal scrollbar is shown along the bottom edge.
  ///
  /// When `null` (the default), uses the ambient [ScrollConfiguration]'s
  /// scrollbar behavior. When `true`, renders the table-styled scrollbar from
  /// [MzTableThemeData.scrollbars] in a bottom strip while overflowing. When
  /// `false`, suppresses the horizontal scrollbar entirely.
  final bool? scrollbar;

  /// The restoration ID used to save and restore the horizontal scroll offset
  /// via [Scrollable.restorationId].
  final String? restorationId;

  /// The strategy determining when drag gestures begin, forwarded to
  /// [Scrollable.dragStartBehavior].
  ///
  /// Defaults to [DragStartBehavior.start].
  final DragStartBehavior dragStartBehavior;

  /// The widget subtree containing the tables and rows that share horizontal
  /// scrolling.
  final Widget child;

  /// Returns the shared horizontal [ScrollPosition] of the nearest enclosing
  /// [MzTableHorizontalScroll], or `null` if none exists or an
  /// [MzTableHorizontalScroll.none] hides it.
  ///
  /// Registers [context] as a dependent of the enclosing scroll scope.
  @internal
  static ScrollPosition? maybePositionOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<_MzHorizontalScrollScope>()
      ?.position;

  /// Returns whether [position] (in global coordinates) falls over a scrollbar
  /// of an enclosing [MzTableScrollbarHost], or over an overlay scrollbar
  /// painted by an enclosing [MzTableHorizontalScroll].
  @internal
  static bool hitsScrollbarAt(BuildContext context, Offset position) {
    final host = MzScrollbarHostScope.maybeOf(context);
    if (host != null && host.hitsScrollbarAt(position)) return true;
    final el = context
        .getElementForInheritedWidgetOfExactType<_MzHorizontalScrollScope>();
    final scope = el?.widget as _MzHorizontalScrollScope?;
    final scroll = scope?.position;
    if (scope == null ||
        !scope.overlayScrollbar ||
        scroll == null ||
        !scroll.hasContentDimensions ||
        scroll.maxScrollExtent <= scroll.minScrollExtent + kMzEdgeTolerance) {
      return false;
    }
    final box = el!.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return false;
    final local = box.globalToLocal(position);
    return box.paintBounds.contains(local) &&
        local.dy >= box.size.height - 16.0;
  }

  @override
  Widget build(BuildContext context) {
    final plans = this.plans;
    if (plans == null) {
      return _MzHorizontalScrollScope(position: null, child: child);
    }
    final configuration = ScrollConfiguration.of(context);
    final theme = (scrollbar ?? false) ? MzTableTheme.of(context) : null;
    final bars = theme == null
        ? null
        : (theme.scrollbars ?? const MzTableScrollbars());
    final whole = bars?.horizontalSpan == MzScrollbarSpan.table;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    // RawScrollbar takes its track insets as a widget input, and the bar
    // wraps the Scrollable (it hears its notifications): the insets come
    // from the widest plan solved at the scroll's width, as the viewport
    // solves it. Always keep LayoutBuilder in the tree so toggling
    // [scrollbar] preserves the Scrollable and its ScrollPosition.
    return LayoutBuilder(
      builder: (context, c) {
        final EdgeInsets? pad;
        if (theme != null && bars != null) {
          final maxW = c.maxWidth;
          final w = whole ? null : _widest(plans, maxW)?.$1;
          final (lead, trail) = (
            w?.leadingPinnedWidth ?? 0.0,
            w?.trailingPinnedWidth ?? 0.0,
          );
          pad = maxW.isFinite && lead + trail < maxW
              ? EdgeInsets.only(
                  left: rtl ? trail : lead,
                  right: rtl ? lead : trail,
                )
              : EdgeInsets.zero;
        } else {
          pad = null;
        }
        return _scrollable(
          context,
          plans,
          MzTableScrollBehavior(
            configuration,
            bars,
            axis: .horizontal,
            padding: pad,
            scrollbar: scrollbar,
          ),
          theme,
        );
      },
    );
  }

  // Builds the horizontal Scrollable with the given behavior and optional
  // bottom strip theme.
  Widget _scrollable(
    BuildContext context,
    List<MzColumnPlan> plans,
    ScrollBehavior? behavior,
    MzTableThemeData? strip,
  ) {
    return Scrollable(
      axisDirection: textDirectionToAxisDirection(Directionality.of(context)),
      controller: controller,
      physics: physics,
      scrollBehavior: behavior,
      restorationId: restorationId,
      dragStartBehavior: dragStartBehavior,
      viewportBuilder: (context, offset) {
        // The Scrollable hands its viewport its ScrollPosition.
        final position = offset as ScrollPosition;
        // The strip repaints as the rows scroll (its pin shadows); the
        // rows keep their own layer. Keep RepaintBoundary unconditionally so
        // toggling [scrollbar] never remounts child tables.
        return _MzHorizontalViewport(
          position,
          plans,
          strip,
          Directionality.of(context),
          child: RepaintBoundary(
            child: _MzHorizontalScrollScope(
              position: position,
              overlayScrollbar: scrollbar == null,
              child: child,
            ),
          ),
        );
      },
    );
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(FlagProperty('none', value: plans == null, ifTrue: 'none'))
      ..add(IntProperty('plans', plans?.length, defaultValue: null))
      ..add(DiagnosticsProperty('controller', controller, defaultValue: null))
      ..add(DiagnosticsProperty('physics', physics, defaultValue: null))
      ..add(DiagnosticsProperty<bool>('scrollbar', scrollbar))
      ..add(StringProperty('restorationId', restorationId, defaultValue: null))
      ..add(
        EnumProperty(
          'dragStartBehavior',
          dragStartBehavior,
          defaultValue: DragStartBehavior.start,
        ),
      );
  }
}

// Returns the widest solution among plans at width along with the resulting
// content width (at least width), or null if plans is empty.
(MzColumnSolution, double)? _widest(List<MzColumnPlan> plans, double width) {
  MzColumnSolution? widest;
  var content = width;
  for (final plan in plans) {
    final solution = plan.solve(width);
    final extent =
        solution.leadingPinnedWidth +
        solution.bodyContentWidth +
        solution.trailingPinnedWidth;
    if (widest == null || extent > content) widest = solution;
    content = math.max(content, extent);
  }
  return widest == null ? null : (widest, content);
}

// Inherited scope exposing the shared horizontal ScrollPosition (or null under
// MzTableHorizontalScroll.none) to descendant tables and rows.
class _MzHorizontalScrollScope extends InheritedWidget {
  const _MzHorizontalScrollScope({
    required this.position,
    required super.child,
    this.overlayScrollbar = false,
  });

  final ScrollPosition? position;
  final bool overlayScrollbar;

  @override
  bool updateShouldNotify(_MzHorizontalScrollScope oldWidget) =>
      !identical(position, oldWidget.position) ||
      overlayScrollbar != oldWidget.overlayScrollbar;
}

// Viewport for MzTableHorizontalScroll's Scrollable: lays out child without
// translating it, applies the widest plan's horizontal dimensions to offset,
// and optionally reserves and paints the bottom scrollbar gutter strip.
class _MzHorizontalViewport extends SingleChildRenderObjectWidget {
  const _MzHorizontalViewport(
    this.offset,
    this.plans,
    this.strip,
    this.textDirection, {
    required super.child,
  });

  final ScrollPosition offset;
  final List<MzColumnPlan> plans;
  final MzTableThemeData? strip;
  final TextDirection textDirection;

  @override
  SingleChildRenderObjectElement createElement() =>
      _MzHorizontalViewportElement(this);

  @override
  _RenderMzHorizontalViewport createRenderObject(BuildContext context) =>
      _RenderMzHorizontalViewport(offset, plans, strip, textDirection);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderMzHorizontalViewport renderObject,
  ) => renderObject.update(offset, plans, strip, textDirection);
}

// Element acting as a notification viewport so vertical scroll notifications
// from descendant tables reach the horizontal scrollbar at depth >= 1 and are
// ignored by it.
class _MzHorizontalViewportElement extends SingleChildRenderObjectElement
    with NotifiableElementMixin, ViewportElementMixin {
  _MzHorizontalViewportElement(_MzHorizontalViewport super.widget);
}

class _RenderMzHorizontalViewport extends RenderProxyBox {
  _RenderMzHorizontalViewport(
    this._offset,
    this._plans,
    this._strip,
    this._textDirection,
  );

  ScrollPosition _offset;
  List<MzColumnPlan> _plans;
  MzTableThemeData? _strip;
  TextDirection _textDirection;

  void update(
    ScrollPosition offset,
    List<MzColumnPlan> plans,
    MzTableThemeData? strip,
    TextDirection textDirection,
  ) {
    var relayout = false;
    if (!identical(offset, _offset)) {
      if (attached && _strip != null) {
        _offset.removeListener(markNeedsPaint);
        offset.addListener(markNeedsPaint);
      }
      _offset = offset;
      relayout = true;
    }
    if (!identical(plans, _plans)) {
      _plans = plans;
      relayout = true;
    }
    if (strip != _strip) {
      final hadStrip = _strip != null;
      final hasStrip = strip != null;
      if (attached && hadStrip != hasStrip) {
        if (hasStrip) {
          _offset.addListener(markNeedsPaint);
        } else {
          _offset.removeListener(markNeedsPaint);
        }
      }
      if (strip?.scrollbars?.gutterDecoration !=
          _strip?.scrollbars?.gutterDecoration) {
        _disposeGutterPainter();
      }
      if (!hasStrip) _disposePinEdges();
      _strip = strip;
      relayout = true;
    }
    if (textDirection != _textDirection) {
      _textDirection = textDirection;
      relayout = true;
    }
    if (relayout) markNeedsLayout();
  }

  // Widest plan solution from the last layout (provides pinned edge geometry).
  MzColumnSolution? _solution;

  // Height of the bottom strip from the last layout (0 while not overflowing).
  double _stripExtent = 0;

  // Painter for pinned column dividers and shadows in the strip.
  MzPinEdgePainter? _pinEdges;

  // Cached gutter decoration painter, disposed on detach, change, or hide.
  Decoration? _gutterDecoration;
  BoxPainter? _gutterPainter;

  void _disposePinEdges() {
    _pinEdges?.clear();
    _pinEdges = null;
  }

  void _disposeGutterPainter() {
    _gutterPainter?.dispose();
    _gutterPainter = null;
    _gutterDecoration = null;
  }

  @override
  void dispose() {
    _disposePinEdges();
    _disposeGutterPainter();
    super.dispose();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    // The strip's pin shadows follow the offset, as the rows' do.
    if (_strip != null) _offset.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    if (_strip != null) _offset.removeListener(markNeedsPaint);
    _disposePinEdges();
    _disposeGutterPainter();
    super.detach();
  }

  @override
  void performLayout() {
    assert(
      constraints.hasBoundedWidth,
      'An MzTableHorizontalScroll needs a bounded width, as a horizontal '
      'viewport does.',
    );
    final width = constraints.maxWidth;
    // Before the child: a position that corrects its pixels for the new
    // range does it before the rows lay out at it.
    final widest = _widest(_plans, width);
    _solution = widest?.$1;
    final content = widest?.$2 ?? width;
    // As the table's own positions take theirs (`RenderMzTableNode`).
    mzApplyDimensions(_offset, width, content);
    final strip = _strip;
    // As the table's strip: shown while the range overflows (with the
    // tolerance of `MzTableScrollbarStrip`).
    _stripExtent = strip != null && content > width + kMzEdgeTolerance
        ? mzScrollbarStripExtent(strip.scrollbars)
        : 0;
    final child = this.child!
      ..layout(
        constraints.deflate(EdgeInsets.only(bottom: _stripExtent)),
        parentUsesSize: true,
      );
    size = constraints.constrain(Size(width, child.size.height + _stripExtent));
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset);
    final theme = _strip;
    final solution = _solution;
    final stripH = math.min(_stripExtent, size.height);
    if (theme == null || stripH <= 0 || solution == null) {
      _disposePinEdges();
      _disposeGutterPainter();
      return;
    }
    final bars = theme.scrollbars ?? const MzTableScrollbars();
    final rect = Rect.fromLTWH(
      offset.dx,
      offset.dy + size.height - stripH,
      size.width,
      stripH,
    );
    final canvas = context.canvas;
    if (bars.gutterDecoration case final decoration?) {
      if (_gutterDecoration != decoration) {
        _disposeGutterPainter();
        _gutterDecoration = decoration;
      }
      (_gutterPainter ??= decoration.createBoxPainter(markNeedsPaint)).paint(
        canvas,
        rect.topLeft,
        ImageConfiguration(size: rect.size, textDirection: _textDirection),
      );
    } else {
      _disposeGutterPainter();
      if (bars.gutterColor case final color?) {
        canvas.drawRect(rect, Paint()..color = color);
      }
    }
    if (bars.gutterLines && solution.hasAnyPinning) {
      (_pinEdges ??= MzPinEdgePainter()).paint(
        () => canvas,
        rect,
        solution,
        shadow: theme.pinTheme.shadow ?? const MzPinShadow(),
        line: theme.border?.pinned,
        rtl: _textDirection == TextDirection.rtl,
        body: mzPixelsOf(_offset),
        leading: 0,
        trailing: 0,
      );
    } else {
      _disposePinEdges();
    }
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(DiagnosticsProperty('offset', _offset))
      ..add(IntProperty('plans', _plans.length))
      ..add(DoubleProperty('stripExtent', _stripExtent));
  }
}
