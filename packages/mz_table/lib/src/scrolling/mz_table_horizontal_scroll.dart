/// @docImport 'package:mz_table/src/rows/mz_table_app_row.dart';
/// @docImport 'package:mz_table/src/table/mz_sliver_table.dart';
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

/// One sideways scroll for every table and table row under it: linked
/// tables, a ruler over them, the app's own rows ([MzTableRow]) and one
/// shared scrollbar.
///
/// This is the horizontal half of `TwoDimensionalScrollable`
/// (widgets/scrollable.dart): a [Scrollable] along the horizontal axis
/// whose viewport does not move its child. The vertical scroll views of
/// the tables nest inside it, and their rows paint at its offset. A table
/// or [MzTableRow] under it makes no sideways position of its own and
/// shows no horizontal scrollbar of its own; its pinned scroll areas
/// keep theirs.
///
/// The scroll range is the widest of [plans] solved at this widget's
/// width (each plan's columns and pins, the same plans the tables and rows
/// below show), as a table's own position takes its plan's. So a column
/// the app resizes changes the range once the app gives the new plan.
///
/// Drags, the mouse wheel (with Shift on a mouse), trackpads, flings,
/// restoration ([restorationId]) and the scroll semantics are the
/// [Scrollable]'s own. Give a [controller] to read or move the offset
/// (`jumpTo`, `animateTo`), as with any scroll view.
///
/// [scrollbar] chooses the bar along the bottom edge: null for the one
/// the app's [ScrollConfiguration] builds for a [Scrollable] (on desktop,
/// a `RawScrollbar`; Material's behavior builds no horizontal bar), true
/// for the table's own look (`MzTableThemeData.scrollbars`, on every
/// platform), false for none. The table's own bar has a strip of its own
/// below [child], as a table's has: shown while the widest plan
/// overflows, with the track off that plan's pinned columns (unless
/// `MzTableScrollbars.horizontalSpan` asks for the whole width), the
/// pinned edges continued down it (`MzTableScrollbars.gutterLines`) and
/// the theme's `MzTableScrollbars.gutterColor`.
///
/// [MzTableHorizontalScroll.none] hides an ancestor from the tables under
/// it, as [PrimaryScrollController.none] does, so they scroll on their
/// own again.
class MzTableHorizontalScroll extends StatelessWidget {
  /// One sideways scroll of [plans] for the tables and rows in [child].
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

  /// Hides any [MzTableHorizontalScroll] above from the tables and rows in
  /// [child]: each table scrolls sideways on its own.
  const MzTableHorizontalScroll.none({required this.child, super.key})
    : plans = null,
      controller = null,
      physics = null,
      scrollbar = null,
      restorationId = null,
      dragStartBehavior = DragStartBehavior.start;

  /// The column plans of the tables and rows under this scroll: the
  /// widest sets the scroll range. Null for [MzTableHorizontalScroll.none].
  final List<MzColumnPlan>? plans;

  /// The controller of the sideways position (`Scrollable.controller`);
  /// null for one of the [Scrollable]'s own.
  final ScrollController? controller;

  /// How the sideways position responds to input (`Scrollable.physics`).
  final ScrollPhysics? physics;

  /// The bar along the bottom edge: null for the app's scroll behavior's,
  /// true for the table's own look, false for none.
  final bool? scrollbar;

  /// Restores the sideways offset (`Scrollable.restorationId`).
  final String? restorationId;

  /// When a drag starts (`Scrollable.dragStartBehavior`).
  final DragStartBehavior dragStartBehavior;

  /// The tables and rows that scroll together.
  final Widget child;

  /// The sideways position of the [MzTableHorizontalScroll] around
  /// [context], or null when there is none (or an
  /// [MzTableHorizontalScroll.none] hides it). [context] depends on it.
  @internal
  static ScrollPosition? maybePositionOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<_MzHorizontalScrollScope>()
      ?.position;

  /// Whether global [position] lands on an overlay scrollbar painted by an
  /// enclosing [MzTableHorizontalScroll].
  @internal
  static bool hitsScrollbarAt(BuildContext context, Offset position) {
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

  /// The [Scrollable], with [behavior] (null for the app's) and the strip
  /// of the table's own bar in [strip]'s look (null for none).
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

/// The solution of the widest of [plans] at [width] (the one that sets the
/// scroll range) and the content width it sets (at least [width]); null
/// for no plans.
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

/// The sideways position the tables and rows under an
/// [MzTableHorizontalScroll] paint at; null under
/// [MzTableHorizontalScroll.none].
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

/// The viewport of the [MzTableHorizontalScroll]'s [Scrollable]: lays its
/// child out at its own constraints, unmoved (the rows paint at
/// [offset]), and applies its width and the widest of [plans] to
/// [offset], as a `RenderTwoDimensionalViewport` applies its
/// `Scrollable`s' dimensions. With a [strip], it keeps the strip's room
/// below the child while the widest plan overflows, paints the strip, and
/// leaves the bar's track insets to the widget's LayoutBuilder. [strip]
/// is the table theme above the scroll (its scrollbars, pin shadow and
/// pinned line), null for no strip.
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

/// The viewport's element is a viewport for scroll notifications, as a
/// `Viewport`'s is (widgets/viewport.dart): the vertical notifications of
/// the tables under it reach the horizontal bar at a depth of one or more,
/// and the bar (which hears depth 0) ignores them.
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
      if (!hasStrip) _pinEdges = null;
      _strip = strip;
      relayout = true;
    }
    if (textDirection != _textDirection) {
      _textDirection = textDirection;
      relayout = true;
    }
    if (relayout) markNeedsLayout();
  }

  /// The widest plan's solution at the last layout: the strip's pinned
  /// edges and the bar's insets.
  MzColumnSolution? _solution;

  /// The strip's height at the last layout: 0 while no plan overflows.
  double _stripExtent = 0;

  /// The strip's pinned edges' painter, which keeps their gradients.
  MzPinEdgePainter? _pinEdges;

  /// The strip's cached gutter decoration painter, disposed when detached,
  /// changed, or no longer painted.
  Decoration? _gutterDecoration;
  BoxPainter? _gutterPainter;

  void _disposeGutterPainter() {
    _gutterPainter?.dispose();
    _gutterPainter = null;
    _gutterDecoration = null;
  }

  @override
  void dispose() {
    _pinEdges = null;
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
      _pinEdges = null;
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
      _pinEdges = null;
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
