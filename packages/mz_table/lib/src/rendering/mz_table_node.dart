import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart'
    show
        MouseTrackerAnnotation,
        PointerEnterEventListener,
        PointerExitEventListener;
import 'package:flutter/widgets.dart';
import 'package:mz_slivers/mz_slivers.dart'
    show
        MzDropIndicator,
        MzHighlightDropIndicator,
        MzLazySemanticsMixin,
        MzLineDropIndicator,
        MzSliverState;
import 'package:mz_table/src/cells/mz_cell_geometry.dart'
    show MzRowSpanAlignment;
import 'package:mz_table/src/cells/mz_cell_tooltips.dart';
import 'package:mz_table/src/columns/mz_column_hiding.dart';
import 'package:mz_table/src/columns/mz_column_plan.dart';
import 'package:mz_table/src/columns/mz_column_reordering.dart';
import 'package:mz_table/src/columns/mz_column_resizing.dart';
import 'package:mz_table/src/columns/mz_column_width_solve.dart';
import 'package:mz_table/src/localizations/mz_table_localizations.dart';
import 'package:mz_table/src/pinning/mz_strip_labels.dart';
import 'package:mz_table/src/rendering/mz_row_cell.dart'
    show MzRowCell, mzPixelsOf;
import 'package:mz_table/src/rendering/mz_text_cache.dart';
import 'package:mz_table/src/rendering/render_mz_header_bands.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/rows/mz_table_row_shape.dart'
    show RenderMzRowShape;
import 'package:mz_table/src/scrolling/mz_table_scroll_context.dart';
import 'package:mz_table/src/table/mz_screen_pointer.dart';
import 'package:mz_table/src/table/mz_sliver_table.dart';
import 'package:mz_table/src/table/mz_table_scope.dart';
import 'package:mz_table/src/table/mz_table_semantics.dart';
import 'package:mz_table/src/theme/mz_table_tokens.dart' show MzTableTokens;

/// The parts the overlay sliver holds over the table's sliver.
@internal
enum MzTableNodeSlot {
  /// The table's sliver (the rows).
  sliver,

  /// The box over the visible part of the table: its focus node,
  /// shortcuts and context menu anchor.
  overlay,

  /// The tooltip anchor: a box the size of the cell whose tooltip shows.
  tooltip,

  /// The app's box over the rows' visible part, under the rows pinned at
  /// the top (`MzSliverTable.foregroundBuilder`).
  foreground,
}

/// The table's own sideways positions, one per region that scrolls (the
/// columns between the pins, and each pinned scroll area the table has);
/// no body position under an `MzTableHorizontalScroll`, which applies the
/// body's dimensions itself.
typedef MzTableHorizontalPositions = ({
  ScrollPosition? body,
  ScrollPosition? leading,
  ScrollPosition? trailing,
});

// How many times one layout applies a position's dimensions again while
// it corrects its pixels, as `RenderViewport._maxLayoutCyclesPerChild`
// (rendering/viewport.dart).
const int _maxLayoutCyclesPerChild = 10;

/// Applies a sideways [position]'s [viewport] and [content] widths in a
/// layout, as a viewport applies its offset's dimensions: the table's own
/// positions ([RenderMzTableNode]) and an `MzTableHorizontalScroll`'s.
@internal
void mzApplyDimensions(
  ScrollPosition? position,
  double viewport,
  double content,
) {
  if (position == null) return;
  final shown = math.max<double>(0, viewport);
  // A sideways scroll only paints the rows (no layout, as
  // `RenderEditable` paints its offset), so the position's last metrics
  // (what its physics compare new dimensions against) are those of the
  // last layout, not of the offset the user scrolled to. A RenderViewport
  // lays out after every scroll and so applies its dimensions at each
  // offset; the same dimensions applied first here are that step,
  // deferred to this layout, so RangeMaintainingScrollPhysics keeps a
  // scroll at the end in range when the content then shrinks.
  if (position.hasContentDimensions && position.hasViewportDimension) {
    position.applyContentDimensions(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
  }
  position.applyViewportDimension(shown);
  final raw = content - shown;
  final max = raw.isFinite ? math.max<double>(0, raw) : 0.0;
  // As RenderViewport.performLayout: a position that corrects its pixels
  // for the new dimensions answers false, and the layout runs again. The
  // widths do not depend on the offset, so running it again is applying
  // the dimensions again.
  var count = 0;
  while (!position.applyContentDimensions(0, max) &&
      ++count < _maxLayoutCyclesPerChild) {}
  assert(
    count < _maxLayoutCyclesPerChild,
    'A table exceeded its maximum number of sideways layout cycles: '
    'ScrollPosition.applyContentDimensions kept returning false.',
  );
}

/// Where the rows around a table's body are in its painted part: the header's
/// start, the end of the header and the leading rows with it, and the start of
/// the trailing rows and the footer.
@internal
typedef MzTableEdges = ({double header, double top, double bottom});

/// The table's semantics node around its sliver: a [SemanticsRole.table] named
/// [label] whose children are its rows ([SemanticsRole.row]).
///
/// As `RenderTable` does, a child that is not a row (a feature's layer) is
/// wrapped in a row and a cell of its own. With [onFocus] it is focusable (the
/// table's keyboard node), and [focused] while it holds the focus with no cell
/// or row focused in it.
///
/// As it lays out, before its rows, it solves [plan] at its cross-axis
/// extent and applies the regions' widths to [positions], as a
/// `RenderTwoDimensionalViewport` applies its `Scrollable`s' dimensions;
/// it keeps nothing of the solution (`MzColumnPlan.solve` memoizes it).
/// It exposes [scrollActions] (scroll left and right) and runs them
/// through [onScroll].
///
/// It hears every pointer on the table, as `Scrollable`'s `Listener`
/// does: [onPointerDown] and [onPointerPanZoomStart] go to the table's one
/// sideways drag recognizer, [onPointerSignal] gets the wheel (a sliver is
/// in the hit path whenever a child is hit, so rows, header and footer
/// share one recognizer). The pointer's local x is the rows' x. In debug
/// builds its paint asserts that no two data rows share a row key, as
/// `debugChildrenHaveDuplicateKeys` does.
///
/// **The overlay layer** holds boxes painted
/// over the sliver, in its paint coordinates, so the table stays one
/// sliver:
///
/// - [overlay] covers the visible part of [sliver] (the focus node's box,
///   the context menu's anchor); it never moves the scroll offset, so the
///   focus can go to it without the rows scrolling.
/// - [foreground] covers the rows' visible part under [foregroundTop]
///   (where these are as laid out: [edges]), painted
///   over the rows as `CustomPaint.foregroundPainter`; only its children
///   are hit.
/// - [tooltip] covers the visible part too and puts its anchor over the
///   cell of its column in its row (-1: the header), read from that row
///   after it lays out ([MzTipSlot]), so the anchor follows the cell down
///   and sideways; a cell not laid out gets an empty box.
///
/// **No Flutter twin** (no sliver stack): the shape of
/// `RenderSliverToBoxAdapter` over a pass-through sliver, laid out as
/// `ListTile` lays out its slots ([SlottedMultiChildRenderObjectWidget]).
/// The geometry is the sliver's. Hits go from the top: the tooltip anchor
/// **and then the rest whatever it answers** (its `RawTooltip` is an
/// opaque `Listener`, and taps must reach the row under it); then
/// [overlay], which stops the hit when a child takes it; then the sliver.
/// Semantics visits the sliver and [overlay].
@internal
class MzTableNode
    extends SlottedMultiChildRenderObjectWidget<MzTableNodeSlot, RenderObject> {
  /// Creates an [MzTableNode] for [sliver] with [overlay] over its visible part
  /// and [tooltip] over its cell.
  const MzTableNode({
    required this.sliver,
    super.key,
    this.overlay,
    this.horizontal,
    this.tooltip,
    this.foreground,
    this.foregroundTop = 0,
    this.foregroundRowsTop = 0,
    this.foregroundLeadingRows = 0,
    this.edges,
    this.label,
    this.relabel,
    this.focused,
    this.onFocus,
    this.plan,
    this.positions,
    this.scrollActions = const {},
    this.onScroll,
    this.onPointerDown,
    this.onPointerPanZoomStart,
    this.onPointerSignal,
    this.onPointerEnter,
    this.onPointerExit,
    this.rowCount = 0,
    this.rowWords,
    this.words,
    this.rowSpanAlignment,
    this.rowSpanStamp,
    this.columnDropIndicator,
    this.columnDropColor,
    this.displaceColumns = true,
    this.onVisibilityChanged,
    this.onColumnsSolved,
    this.semantics,
    this.semanticsId,
    this.rowSemanticsMeta,
  });

  /// Active semantics resolver for this table and its rows, or `null` when
  /// none or disabled.
  final MzTableSemanticsResolver? semantics;

  /// Optional scope identifier for [MzTableSemanticTarget.scopeId].
  final String? semanticsId;

  /// Lazy lookup returning `(groupKey, depth)` for a data row index, invoked
  /// strictly inside `describeSemanticsConfiguration` when [semantics] is
  /// active and semantics are enabled.
  final ({Object? groupKey, int depth}) Function(int index)? rowSemanticsMeta;

  /// Callback called when the table sliver transitions between visible
  /// (`paintExtent > 0`) and offscreen (`paintExtent == 0` or detached).
  final ValueChanged<bool>? onVisibilityChanged;

  /// Called in the layout that solves the columns anew (another plan, width or
  /// preview), before the rows lay out, with the width they had before (null
  /// at the first).
  final ValueChanged<double?>? onColumnsSolved;

  /// Vertical alignment of unified multi-row merged cell content painted by
  /// [RenderMzTableNode], or null when per-row painting handles it (`top` or
  /// no row-spanning columns).
  final MzRowSpanAlignment? rowSpanAlignment;

  /// Opaque stamp that triggers a repaint of merged row-span labels when row
  /// data or cell theme changes.
  final Object? rowSpanStamp;

  /// Custom drop indicator painted during a column reorder drag.
  final MzDropIndicator? columnDropIndicator;

  /// Primary accent color for default column reorder drop indicators.
  final Color? columnDropColor;

  /// Whether column reorder live-displaces neighbors or uses a seam indicator.
  final bool displaceColumns;

  /// The rows the table has, which a data row's node says it is one of
  /// ([rowWords]' `rowPosition`: "Row 1 of 20").
  final int rowCount;

  /// The words of the rows' nodes; null: the rows say no position.
  final MzTableSemanticsLabels? rowWords;

  /// The table's strings, for what the cells' nodes say: a column whose
  /// header the app builds without a title
  /// ([MzTableLocalizations.untitledColumn], `MzColumn.labelOr`), a
  /// cell's note ([MzTableLocalizations.cellNote]).
  final MzTableLocalizations? words;

  /// The table's sliver.
  final Widget sliver;

  /// The box over the sliver's visible part; null for none.
  final Widget? overlay;

  /// The tooltip's slot ([MzTipSlot]: its `RawTooltip` around an empty
  /// box over its cell); null for none.
  final MzTipSlot? tooltip;

  /// The app's box over the rows; null for none.
  final Widget? foreground;

  /// The height of the rows pinned at the top, which [foreground] starts
  /// under (`mzPinnedTopExtent`).
  final double foregroundTop;

  /// Where the table's first row starts under the header (the header,
  /// its bands and the filter row, as they declare): the origin of the
  /// rows [foreground] places by index.
  final double foregroundRowsTop;

  /// How many of the first rows pin with the header.
  final int foregroundLeadingRows;

  /// Where the rows around the body are as last laid out, pinned or scrolled
  /// with it; null: there are none.
  final MzTableEdges Function()? edges;

  /// The sideways offsets the rows paint at; null when they do not scroll
  /// sideways.
  final MzTableHorizontalOffsets? horizontal;

  /// A pointer went down on the table.
  final PointerDownEventListener? onPointerDown;

  /// A trackpad pan started on the table.
  final PointerPanZoomStartEventListener? onPointerPanZoomStart;

  /// A pointer signal (a wheel) on the table.
  final PointerSignalEventListener? onPointerSignal;

  /// A mouse pointer entered the table.
  final PointerEnterEventListener? onPointerEnter;

  /// A mouse pointer left the table.
  final PointerExitEventListener? onPointerExit;

  /// The table's columns, solved at the sliver's cross-axis extent.
  final MzColumnPlan? plan;

  /// The table's own sideways positions, whose dimensions this applies.
  final MzTableHorizontalPositions? positions;

  /// The sideways scroll actions the node exposes.
  final Set<SemanticsAction> scrollActions;

  /// Runs a sideways scroll action.
  final ValueChanged<SemanticsAction>? onScroll;

  /// The table's summary ("Table, 20 rows, 3 columns"), asked as screen
  /// readers read the table.
  final String Function()? label;

  /// Notifies when [label] or [focused] may say something else (the
  /// columns, the cursor or the focus changed).
  final Listenable? relabel;

  /// Whether the table's own node has the input focus (with no cell or
  /// row focused in it), asked as screen readers read the table.
  final bool Function()? focused;

  /// Gives the table the keyboard focus (a screen reader's focus action).
  final VoidCallback? onFocus;

  @override
  Iterable<MzTableNodeSlot> get slots => MzTableNodeSlot.values;

  @override
  Widget? childForSlot(MzTableNodeSlot slot) => switch (slot) {
    .sliver => sliver,
    .overlay => overlay,
    .tooltip => tooltip,
    .foreground => foreground,
  };

  @override
  RenderMzTableNode createRenderObject(BuildContext context) =>
      RenderMzTableNode(
        this,
        Directionality.of(context),
        MzTextCache.maybeOf(context),
      );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderMzTableNode renderObject,
  ) => renderObject.update(
    this,
    Directionality.of(context),
    MzTextCache.maybeOf(context),
  );
}

/// Row-positioning interface exposed to render objects built by
/// [MzSliverTable.foregroundBuilder].
///
/// Allows cross-row foreground overlays (such as timeline dependency lines) to
/// query where rows were placed during the table's most recent layout pass.
/// Obtained from a descendant render object via [MzTableForeground.maybeOf]
/// during layout or paint. Exported by `package:mz_table/extension.dart`.
///
/// See also:
///
///  * [MzSliverTable.foregroundBuilder], which mounts a foreground overlay
///    above visible rows.
///  * [RenderAbstractViewport.maybeOf], the analogous render-tree lookup.
abstract interface class MzTableForeground {
  /// Returns the [MzTableForeground] of the enclosing table holding [object],
  /// or `null` when [object] is not inside a table's foreground layer.
  static MzTableForeground? maybeOf(RenderObject object) =>
      RenderMzTableNode.foregroundOf(object);

  /// The number of leading pinned rows fixed beneath the header during the
  /// most recent layout pass.
  int get leadingRows;

  /// Returns the vertical offset of row [index] in the foreground box's local
  /// coordinates as of the most recent layout pass.
  ///
  /// [top] is the row's un-scrolled distance below the first row's top edge
  /// (for example `index * extent` for uniform row heights). Scrolling rows
  /// shift with the viewport while the first [leadingRows] remain pinned below
  /// the header.
  double rowY(int index, double top);
}

/// The render object of [MzTableNode].
@internal
class RenderMzTableNode extends RenderSliver
    with
        SlottedContainerRenderObjectMixin<MzTableNodeSlot, RenderObject>,
        RenderSliverHelpers,
        MzLazySemanticsMixin
    implements MzTableForeground, MouseTrackerAnnotation {
  /// Creates a [RenderMzTableNode] representing the render object of [_w] in
  /// [_textDirection].
  RenderMzTableNode(this._w, this._textDirection, [this._textCache])
    : _scrollActions = _w.scrollActions;

  MzTableNode _w;
  TextDirection _textDirection;
  MzTextCache? _textCache;
  Set<SemanticsAction> _scrollActions;
  String? _lastLabel;
  bool? _lastFocused;

  /// The sideways scroll actions available on the table node.
  Set<SemanticsAction> get scrollActions => _scrollActions;
  set scrollActions(Set<SemanticsAction> value) {
    if (setEquals(_scrollActions, value)) return;
    _scrollActions = value;
    markNeedsSemanticsUpdate();
  }

  static void _listen(Listenable? l, VoidCallback fn, {required bool add}) =>
      add ? l?.addListener(fn) : l?.removeListener(fn);

  /// Updates the render object from [next] and [direction].
  void update(
    MzTableNode next,
    TextDirection direction, [
    MzTextCache? textCache,
  ]) {
    _textCache = textCache;
    final old = _w;
    final (hCh, pCh, rCh) = (
      next.horizontal != old.horizontal,
      !identical(next.plan, old.plan),
      !identical(next.relabel, old.relabel),
    );
    if (attached) _bind(add: false, h: hCh, p: pCh, r: rCh);
    _w = next;
    final dirChanged = direction != _textDirection;
    _textDirection = direction;
    if (attached) _bind(add: true, h: hCh, p: pCh, r: rCh);
    if (hCh ||
        pCh ||
        next.positions != old.positions ||
        (_foreground != null &&
            (next.foregroundTop != old.foregroundTop ||
                next.foregroundRowsTop != old.foregroundRowsTop ||
                next.foregroundLeadingRows != old.foregroundLeadingRows))) {
      markNeedsLayout();
    }
    scrollActions = next.scrollActions;
    final semCh =
        next.semantics != old.semantics || next.semanticsId != old.semanticsId;
    if (semCh && (next.semantics?.isDisabled ?? true)) {
      stopWaitingForSemantics();
    }
    if (dirChanged ||
        semCh ||
        (next.onFocus != null) != (old.onFocus != null) ||
        (next.label != old.label &&
            (_lastLabel == null || next.label?.call() != _lastLabel)) ||
        (next.focused != old.focused &&
            (_lastFocused == null ||
                (next.focused?.call() ?? false) != _lastFocused))) {
      markNeedsSemanticsUpdate();
    }
    if (semCh ||
        next.rowCount != old.rowCount ||
        next.rowWords != old.rowWords ||
        !identical(next.words, old.words)) {
      _markRowsSemantics(allRoles: semCh);
    }
    if (next.rowSpanAlignment != old.rowSpanAlignment ||
        next.rowSpanStamp != old.rowSpanStamp) {
      markNeedsPaint();
    }
  }

  /// The global rect of the table on screen (its width, the part it
  /// paints), or null before its layout.
  Rect? get globalViewport {
    final painted = geometry;
    if (!attached || painted == null) return null;
    final origin = MatrixUtils.transformPoint(
      getTransformTo(null),
      Offset.zero,
    );
    return origin & Size(constraints.crossAxisExtent, painted.paintExtent);
  }

  (int, int) get _pinnedRowBounds {
    final count = _w.rowCount;
    final p = _w.plan?.pinning;
    final lead = math.min(p?.leadingRowCount ?? 0, count);
    return (lead, count - math.min(p?.trailingRowCount ?? 0, count - lead));
  }

  void _visitVisibleRows(
    double extent,
    void Function(RenderMzTableRow row, double top, double bottom) fn,
  ) {
    final sliver = _sliver;
    if (sliver == null) return;
    void visit(RenderObject child) {
      if (child is RenderMzTableNode) return;
      if (child is! RenderMzTableRow) return child.visitChildren(visit);
      if (!child.attached || !child.hasSize || child.size.isEmpty) return;
      final top = MatrixUtils.transformPoint(
        child.getTransformTo(this),
        .zero,
      ).dy;
      final bottom = top + child.size.height;
      if (bottom > 0 && top < extent) fn(child, top, bottom);
    }

    visit(sliver);
  }

  /// The visible body viewport rect of this table in [ancestor]'s coordinate
  /// space (or global coordinates when [ancestor] is null), excluding pinned
  /// headers, bands, filters, footers, and pinned rows outside [rowIndex]'s
  /// own band, or null before layout / when empty.
  Rect? bodyViewport({RenderObject? ancestor, int? rowIndex}) {
    final (extent, width) = (
      geometry?.paintExtent ?? 0,
      constraints.crossAxisExtent,
    );
    if (!attached || extent <= 0 || !width.isFinite || width <= 0) return null;
    final (leadRows, trailStart) = _pinnedRowBounds;
    final (isLead, isTrail) = (
      rowIndex != null && rowIndex < leadRows,
      rowIndex != null && rowIndex >= trailStart,
    );
    var (bodyTop, bodyBottom) = (_overlap, extent);
    List<(double, double)>? groupRows;
    _visitVisibleRows(extent, (child, top, bottom) {
      switch (child.role) {
        case .header || .band || .filter:
          bodyTop = math.max(bodyTop, bottom);
        case .footer:
          bodyBottom = math.min(bodyBottom, top);
        case .group:
          if (!isLead) (groupRows ??= []).add((top, bottom));
        case .data:
          final lead = !isLead && child.index < leadRows;
          if (!lead && (isTrail || child.index < trailStart)) return;
          var (t, b) = (top, bottom);
          for (var p = child.parent; p != null && p != this; p = p.parent) {
            if (p is RenderMzRowShape && p.hasSize) {
              final py = MatrixUtils.transformPoint(
                p.getTransformTo(this),
                .zero,
              ).dy;
              t = math.min(t, py);
              b = math.max(b, py + p.size.height);
              break;
            }
          }
          lead
              ? bodyTop = math.max(bodyTop, b)
              : bodyBottom = math.min(bodyBottom, t);
        case .placeholder || .custom:
      }
    });
    if (groupRows case final groups?) {
      groups.sort((a, b) => a.$1.compareTo(b.$1));
      for (final (top, bottom) in groups) {
        if (top <= bodyTop + 1 && bottom > bodyTop) bodyTop = bottom;
      }
    }
    bodyTop = math.min(bodyTop, extent);
    return MatrixUtils.transformRect(
      getTransformTo(ancestor),
      .fromLTRB(0, bodyTop, width, math.max(bodyTop, bodyBottom)),
    );
  }

  @override
  int get leadingRows => _w.foregroundLeadingRows;

  // Where the foreground's top is in the sliver's painted part, and the
  // sliver's scroll offset and overlap, at its last layout.
  double _foregroundStart = 0;
  double _scrolled = 0;
  double _overlap = 0;
  MzTableEdges _edges = (header: 0, top: 0, bottom: double.infinity);

  /// Where row [index] starts in the foreground's box at the last layout,
  /// [top] below the first row's top in the rows (`index * extent` for
  /// rows of one extent): the rows scroll with the sliver's scroll offset,
  /// the leading rows are where the list pinned them, or scrolled them.
  @override
  double rowY(int index, double top) {
    final origin = index < _w.foregroundLeadingRows
        ? _edges.top - _w.foregroundTop
        : -_scrolled;
    return origin + _w.foregroundRowsTop + top - _foregroundStart;
  }

  /// The table semantics whose foreground holds [object], or null when
  /// [object] is not in a table's foreground (as
  /// `RenderAbstractViewport.maybeOf` finds a viewport).
  static RenderMzTableNode? foregroundOf(RenderObject object) {
    RenderObject? child = object;
    var parent = object.parent;
    while (parent != null) {
      if (parent is RenderMzTableNode) {
        return identical(parent._foreground, child) ? parent : null;
      }
      child = parent;
      parent = parent.parent;
    }
    return null;
  }

  void _bind({
    required bool add,
    bool h = true,
    bool p = true,
    bool r = true,
  }) {
    if (h && _w.horizontal != null) {
      final ho = _w.horizontal!;
      for (final o in [ho.body, ?ho.leading, ?ho.trailing]) {
        _listen(o, _offsetChanged, add: add);
      }
    }
    if (p) {
      if (add) _lastPreview = _w.plan?.preview?.value;
      _listen(_w.plan?.preview, _previewChanged, add: add);
    }
    if (r) _listen(_w.relabel, markNeedsSemanticsUpdate, add: add);
  }

  MzColumnPreview? _lastPreview;

  void _previewChanged() {
    final next = _w.plan?.preview?.value;
    final prev = _lastPreview;
    _lastPreview = next;
    if (!MzColumnPreview.sameLayout(next, prev)) {
      markNeedsLayout();
    } else if (next?.draggedId != prev?.draggedId ||
        next?.dropTarget != prev?.dropTarget) {
      markNeedsPaint();
    }
  }

  void _offsetChanged() {
    _tooltip?.markNeedsLayout();
    if (_w.rowSpanAlignment != null ||
        _w.plan?.preview?.value?.draggedId != null) {
      markNeedsPaint();
    }
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _bind(add: true);
  }

  bool _wasVisible = true;

  @override
  void detach() {
    _bind(add: false);
    _wrappers.clear();
    if (_wasVisible) {
      _wasVisible = false;
      _w.onVisibilityChanged?.call(false);
    }
    super.detach();
  }

  RenderSliver? get _sliver => childForSlot(.sliver) as RenderSliver?;
  RenderBox? get _overlay => childForSlot(.overlay) as RenderBox?;
  RenderMzTipSlot? get _tooltip => childForSlot(.tooltip) as RenderMzTipSlot?;

  /// The tooltip's slot when [row] has its cell, else null.
  RenderMzTipSlot? tipSlotOf(RenderMzTableRow row) => switch (row.role) {
    .header when _tooltip?.cell?.$1 == -1 => _tooltip,
    .data when _tooltip?.cell?.$1 == row.index => _tooltip,
    _ => null,
  };
  RenderBox? get _foreground => childForSlot(.foreground) as RenderBox?;

  @override
  void setupParentData(RenderObject child) {
    if (child is RenderSliver &&
        child.parentData is! SliverPhysicalParentData) {
      child.parentData = SliverPhysicalParentData();
    } else if (child is RenderBox && child.parentData is! BoxParentData) {
      child.parentData = BoxParentData();
    }
  }

  AxisDirection get _direction => applyGrowthDirectionToAxisDirection(
    constraints.axisDirection,
    constraints.growthDirection,
  );

  MzColumnSolution? _solved;

  /// The width the columns are solved at; null before the first layout.
  double? get columnsWidth => _solved?.viewportWidth;

  @override
  void performLayout() {
    if ((_w.plan, _w.positions) case (final plan?, final p?)
        when constraints.crossAxisExtent.isFinite) {
      final s = plan.solve(constraints.crossAxisExtent);
      mzApplyDimensions(
        p.body,
        s.viewportWidth,
        s.bodyContentWidth + s.leadingPinnedWidth + s.trailingPinnedWidth,
      );
      mzApplyDimensions(
        p.leading,
        s.leadingScrollAreaWidth,
        s.leadingScrollAreaContentWidth,
      );
      mzApplyDimensions(
        p.trailing,
        s.trailingScrollAreaWidth,
        s.trailingScrollAreaContentWidth,
      );
      if (!identical(_solved, s)) {
        final before = columnsWidth;
        _solved = s;
        _w.onColumnsSolved?.call(before);
      }
    }
    if (_sliver case final sliver?) {
      sliver.layout(constraints, parentUsesSize: true);
      geometry = sliver.geometry;
      if (geometry!.scrollOffsetCorrection != null) return;
    } else {
      geometry = .zero;
    }
    final extent = geometry!.paintExtent;
    final visible = extent > 0 && geometry!.visible;
    if (visible != _wasVisible) {
      _wasVisible = visible;
      _w.onVisibilityChanged?.call(visible);
    }
    Size boxSize(double main) => constraints.axis == .vertical
        ? Size(constraints.crossAxisExtent, main)
        : Size(main, constraints.crossAxisExtent);
    final painted = BoxConstraints.tight(boxSize(extent));
    if (_tooltip case final slot?) {
      invokeLayoutCallback<SliverConstraints>((_) => slot.markNeedsLayout());
      slot.layout(painted, parentUsesSize: true);
    }
    if (_overlay case final box?) {
      box.layout(painted, parentUsesSize: true);
      (box.parentData! as BoxParentData).offset = .zero;
    }
    _scrolled = constraints.scrollOffset;
    _overlap = math.max<double>(0, constraints.overlap);
    if (_w.edges case final edges?) _edges = edges();
    if (_foreground case final box?) {
      final start = _foregroundStart = math.min(
        extent,
        math.max(_overlap, _edges.top),
      );
      box.layout(
        BoxConstraints.tight(boxSize(extent - start)),
        parentUsesSize: true,
      );
      (box.parentData! as BoxParentData).offset = switch (_direction) {
        .down => Offset(0, start),
        .right => Offset(start, 0),
        .up || .left => .zero,
      };
    }
    invalidateSliverChildSemanticsOnScroll(this);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final g = geometry;
    if (g == null || !g.visible) return;
    if (_textCache case final cache? when cache.coldUnlaidRows > 0) {
      final cold = cache.coldUnlaidRows;
      cache.coldUnlaidRows = 0;
      if (cold >= 3 && cache.capacity > 0) {
        final bodyTop = math.max(_overlap, _edges.top);
        cache.batchBuf.clear();
        MzTextStyleSlot? slot;
        _visitVisibleRows(g.paintExtent, (row, _, bottom) {
          if (bottom > bodyTop) {
            slot = row.collectColdPlainBatch(cache, slot) ?? slot;
          }
        });
        if (slot != null && cache.batchBuf.length >= 2) {
          cache.prewarmPlainBatch(slot!);
        }
        cache.batchBuf.clear();
      }
    }
    if (_sliver case final sliver?) context.paintChild(sliver, offset);
    if (_w.rowSpanAlignment case final align?) {
      _paintRowSpans(context.canvas, offset, align);
    }
    if (_w.plan?.preview?.value case final preview?
        when preview.draggedId != null) {
      _paintColumnDropIndicator(context.canvas, offset, preview);
    }
    for (final box in [?_foreground, ?_overlay, ?_tooltip]) {
      context.paintChild(
        box,
        offset + (box.parentData! as BoxParentData).offset,
      );
    }
    assert(_debugCheckRowKeys(), 'rows share a key');
  }

  // Paints the full-height column reorder drop indicator or destination slot
  // accent during an active column drag in O(1) time.
  void _paintColumnDropIndicator(
    Canvas canvas,
    Offset offset,
    MzColumnPreview preview,
  ) {
    final (plan, ext, w) = (
      _w.plan,
      geometry?.paintExtent ?? 0,
      constraints.crossAxisExtent,
    );
    if (plan == null || ext <= 0 || !w.isFinite) return;
    final (sol, h, rtl) = (
      plan.solve(w),
      _w.horizontal,
      _textDirection == .rtl,
    );
    Rect? rectOf(Object id) {
      final span = sol.shownSpanOf(
        id,
        scroll: h == null ? 0 : mzPixelsOf(h.body),
        leadingScrollAreaScroll: h == null ? 0 : mzPixelsOf(h.leading),
        trailingScrollAreaScroll: h == null ? 0 : mzPixelsOf(h.trailing),
      );
      if (span == null) return null;
      final (l, r) = rtl ? (w - span.$2, w - span.$1) : span;
      return r <= 0 || l >= w
          ? null
          : .fromLTRB(
              offset.dx + l.clamp(0.0, w),
              offset.dy,
              offset.dx + r.clamp(0.0, w),
              offset.dy + ext,
            );
    }

    final accent = _w.columnDropColor ?? const Color(0xff1565c0);
    if (preview.dropTarget case (:final columnId, :final after, pin: _)
        when !_w.displaceColumns || _w.columnDropIndicator != null) {
      final id =
          _w.displaceColumns &&
              _w.columnDropIndicator is MzHighlightDropIndicator
          ? preview.draggedId!
          : columnId;
      if (rectOf(id) case final target?) {
        (_w.columnDropIndicator ??
                MzLineDropIndicator(color: accent, thickness: 2.5))
            .paint(
              canvas,
              target,
              after ? .after : .before,
              rtl ? .left : .right,
            );
      }
      return;
    }
    if (_w.displaceColumns && preview.draggedId != null) {
      if (rectOf(preview.draggedId!) case final r?) {
        final p = Paint()
          ..color = accent.withValues(alpha: 0.45)
          ..style = .stroke
          ..strokeWidth = 1.5;
        for (final x in [r.left + 0.75, r.right - 0.75]) {
          canvas.drawLine(Offset(x, r.top), Offset(x, r.bottom), p);
        }
      }
    }
  }

  // Paints unified text labels for vertically merged cells (`spanRows` /
  // `mergesDown`) across contiguous visible rows in O(visible) time, so
  // labels stay sticky on scroll or center across the full merged height
  // without walking off-screen rows.
  void _paintRowSpans(Canvas canvas, Offset offset, MzRowSpanAlignment align) {
    final ext = geometry?.paintExtent ?? 0;
    if (_sliver == null || ext <= 0) return;
    final (leadRows, trailStart) = _pinnedRowBounds;
    final rows = <(RenderMzTableRow, double, double)>[];
    var bodyTop = math.max(_overlap, _edges.top);
    _visitVisibleRows(ext, (c, top, bot) {
      if (c.role == .data) {
        if (c.windowCells.any((x) => x.joinsUp || x.joinsDown)) {
          rows.add((c, top, bot));
        }
      } else if (c.role == .group && top <= bodyTop + 1 && bot > bodyTop) {
        bodyTop = bot;
      }
    });
    if (rows.isEmpty) return;
    bodyTop = math.min(bodyTop, ext);
    final bodyBot = math.max(bodyTop, math.min(ext, _edges.bottom));
    rows.sort((a, b) => a.$1.index.compareTo(b.$1.index));
    final colIds = {
      for (final (r, _, _) in rows)
        for (final c in r.windowCells)
          if ((c.joinsUp || c.joinsDown) && c.child == null && !c.minimized)
            c.column.id,
    };
    for (final colId in colIds) {
      MzRowCell? find(RenderMzTableRow r) =>
          r.windowCells.where((c) => c.column.id == colId).firstOrNull;
      for (var i = 0; i < rows.length;) {
        final (r0, t0, b0) = rows[i];
        final c0 = find(r0);
        if (c0 == null || (!c0.joinsUp && !c0.joinsDown)) {
          i++;
          continue;
        }
        var (runTop, runBot, hasChild) = (t0, b0, c0.child != null);
        final run = [(r0, c0)];
        for (i++; i < rows.length; i++) {
          final (nr, nt, nb) = rows[i];
          final (pr, pc) = run.last;
          final nc = nr.index == pr.index + 1 && pc.joinsDown ? find(nr) : null;
          if (nc == null || !nc.joinsUp) break;
          hasChild |= nc.child != null;
          runTop = math.min(runTop, nt);
          runBot = math.max(runBot, nb);
          run.add((nr, nc));
        }
        final (sol, place) = (r0.solution, r0.cellPlaceOf(c0));
        if (hasChild || sol == null || place == null) continue;
        final pin = r0.index < leadRows || r0.index >= trailStart;
        final visTop = math.max(runTop, pin ? _overlap : bodyTop);
        final visBot = math.min(runBot, pin ? ext : bodyBot);
        if (visBot <= visTop) continue;
        final dx = MatrixUtils.transformPoint(
          r0.getTransformTo(this),
          .zero,
        ).dx;
        final hc = r0.visibleClipOf(sol, c0.region);
        final (l, r) = (
          math.max(dx + place.$1, hc.left),
          math.min(dx + place.$1 + place.$2, hc.right),
        );
        if (r <= l) continue;
        final shown = run
            .map((it) => (it.$1, it.$1.texts.lastPainted(it.$2)))
            .where((it) => it.$2 != null)
            .firstOrNull;
        if (shown == null) continue;
        final (tr, text!) = shown;
        final (p, rh, minY) = (
          text.paragraph,
          tr.size.height,
          runTop + text.padding.top,
        );
        final y = align == .center
            ? (visTop + (visBot - visTop - p.height) / 2).clamp(
                minY,
                math.max(minY, runBot - text.padding.bottom - p.height),
              )
            : math.min(math.max(runTop, visTop), runBot - rh) + text.at(rh).dy;
        canvas
          ..save()
          ..clipRect(
            .fromLTRB(
              offset.dx + l,
              offset.dy + visTop,
              offset.dx + r,
              offset.dy + visBot,
            ),
            doAntiAlias: false,
          );
        p.paint(
          canvas,
          Offset(offset.dx + dx + place.$1 + text.x, offset.dy + y),
        );
        canvas.restore();
      }
    }
  }

  @override
  void applyPaintTransform(RenderObject child, Matrix4 transform) {
    if (child is RenderBox) {
      final at = (child.parentData! as BoxParentData).offset;
      transform.translateByDouble(at.dx, at.dy, 0, 1);
    }
  }

  @override
  double childMainAxisPosition(RenderObject child) {
    if (child is! RenderBox) return 0;
    final at = (child.parentData! as BoxParentData).offset;
    return switch (_direction) {
      .down => at.dy,
      .right => at.dx,
      .up => geometry!.paintExtent - at.dy - child.size.height,
      .left => geometry!.paintExtent - at.dx - child.size.width,
    };
  }

  @override
  double childCrossAxisPosition(RenderObject child) {
    if (child is! RenderBox) return 0;
    final at = (child.parentData! as BoxParentData).offset;
    return constraints.axis == .vertical ? at.dx : at.dy;
  }

  @override
  double childScrollOffset(RenderObject child) => 0;

  @override
  bool hitTestChildren(
    SliverHitTestResult result, {
    required double mainAxisPosition,
    required double crossAxisPosition,
  }) {
    bool hit(RenderBox b) => hitTestBoxChild(
      BoxHitTestResult.wrap(result),
      b,
      mainAxisPosition: mainAxisPosition,
      crossAxisPosition: crossAxisPosition,
    );
    final tipHit = _tooltip != null && hit(_tooltip!);
    if (_overlay case final b?
        when mainAxisPosition >= 0 &&
            mainAxisPosition < geometry!.paintExtent &&
            hit(b)) {
      return true;
    }
    if (_foreground != null && hit(_foreground!)) return true;
    final s = _sliver;
    return (s != null &&
            s.geometry!.hitTestExtent > 0 &&
            s.hitTest(
              result,
              mainAxisPosition: mainAxisPosition,
              crossAxisPosition: crossAxisPosition,
            )) ||
        tipHit;
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) =>
      [?_sliver, ?_foreground, ?_overlay].forEach(visitor);

  @override
  PointerEnterEventListener? get onEnter => _w.onPointerEnter;

  @override
  PointerExitEventListener? get onExit => _w.onPointerExit;

  @override
  MouseCursor get cursor => MouseCursor.defer;

  @override
  bool get validForMouseTracker =>
      attached && (_w.onPointerEnter != null || _w.onPointerExit != null);

  @override
  void handleEvent(PointerEvent event, SliverHitTestEntry entry) =>
      switch (event) {
        PointerDownEvent() => _w.onPointerDown?.call(event),
        PointerPanZoomStartEvent() => _w.onPointerPanZoomStart?.call(event),
        PointerSignalEvent() => _w.onPointerSignal?.call(event),
        _ => null,
      };

  // Throws when two data rows this sliver shows (those its semantics
  // visit: laid out, in the cache area) share a row key: each row needs a
  // key of its own, as widget keys do. A pure check of the rows at hand,
  // after they painted (a row's size is its parent's to read in layout).
  bool _debugCheckRowKeys() {
    final at = <Object, int>{};
    FlutterError? error;
    void visit(RenderObject c) {
      if (error != null || c is RenderMzTableNode) return;
      if (c is! RenderMzTableRow) return c.visitChildrenForSemantics(visit);
      final key = c.rowKey;
      if (c.role != .data || key == null) return;
      if (at[key] case final other? when other != c.index) {
        final (a, b) = other < c.index ? (other, c.index) : (c.index, other);
        error = FlutterError(
          'Rows $a and $b of the table share the row key $key.\n'
          'Each row needs a key of its own (MzTableDelegate.rowKey), as '
          'widget keys do.',
        );
        return;
      }
      at[key] = c.index;
    }

    _sliver?.visitChildrenForSemantics(visit);
    if (error case final e?) throw e;
    return true;
  }

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    config
      ..isSemanticBoundary = true
      ..explicitChildNodes = true
      ..role = .table;
    _lastLabel = _w.label?.call();
    if (_lastLabel != null) {
      config
        ..label = _lastLabel!
        ..textDirection = _textDirection;
    }
    if (_w.onFocus != null) {
      config
        ..isFocused = _lastFocused = _w.focused?.call() ?? false
        ..onFocus = _focus;
    } else {
      _lastFocused = null;
    }
    if (_scrollActions.contains(SemanticsAction.scrollLeft)) {
      config.onScrollLeft = () => _w.onScroll?.call(.scrollLeft);
    }
    if (_scrollActions.contains(SemanticsAction.scrollRight)) {
      config.onScrollRight = () => _w.onScroll?.call(.scrollRight);
    }
    if (_w.semantics case final r?
        when !r.isDisabled && shouldResolveSemantics) {
      r.applyTo(
        config,
        MzTableRootTarget(scopeId: _w.semanticsId),
        textDirection: _textDirection,
        preserveRole: true,
        preserveBoundary: true,
      );
    }
    recordSliverSemanticsBoundary(config);
  }

  void _focus() => _w.onFocus?.call();

  /// Whether a press on [targets] (of a hit test, the topmost first) is one on
  /// a data row of this table, whose own tap handler commits or moves an open
  /// cell edit.
  bool hitsDataRow(Iterable<HitTestTarget> targets) {
    final row = targets.whereType<RenderMzTableRow>().firstOrNull;
    return row != null &&
        row.role == .data &&
        row.isRowEnabled &&
        targets.whereType<RenderMzTableNode>().first == this;
  }

  /// Actual laid-out header height and per-band top offsets when laid out
  /// (for example under `autoHeight: true`), or null when not laid out yet.
  ({double height, List<double> bandTops})? headerMetrics() {
    final s = _sliver;
    if (s == null) return null;
    ({double height, List<double> bandTops})? out;
    void visit(RenderObject n) {
      if (out != null || n is RenderMzTableNode) return;
      if (n is RenderMzHeaderBands && n.attached && n.hasSize) {
        out = (
          height: n.size.height,
          bandTops: [
            for (var c = n.firstChild; c != null; c = n.childAfter(c))
              (c.parentData! as MzHeaderBandsParentData).offset.dy,
          ],
        );
      } else if (n is RenderMzTableRow &&
          n.role == .header &&
          n.attached &&
          n.hasSize) {
        out = (height: n.size.height, bandTops: const [0]);
      } else if (n is! RenderMzHeaderBands && n is! RenderMzTableRow) {
        n.visitChildren(visit);
      }
    }

    visit(s);
    return out;
  }

  /// Visible vertical span of a [height]-tall header in overlay-local coords
  /// (`top`..`bottom`) plus the unclipped `origin` where band 0 begins, or
  /// null when the header has scrolled completely off-screen.
  ({double top, double bottom, double origin})? headerSpan(double height) {
    final ext = geometry?.paintExtent ?? 0;
    if (ext <= 0) return null;
    final o = _edges.header;
    final (t, b) = (math.max(_overlap, o), math.min(ext, o + height));
    return b > t ? (top: t, bottom: b, origin: o) : null;
  }

  /// Local Y-intervals `[top, bottom)` in [target]'s coordinates (within
  /// `[fromY, toY)`) where a laid-out row below the header has no vertical
  /// column boundary at [columnId]'s trailing edge: merged cells, spanning
  /// group/footer labels, open detail panels, and non-cell custom rows.
  List<(double, double)> mergedEdgeGaps(
    Object columnId,
    RenderBox target, {
    required double fromY,
    required double toY,
  }) {
    final sliver = _sliver;
    if (sliver == null || toY <= fromY) return const [];
    final gaps = <(double, double)>[];
    (double, double) yRange(RenderBox b) {
      final t = b.getTransformTo(target);
      return (
        MatrixUtils.transformPoint(t, .zero).dy,
        MatrixUtils.transformPoint(t, Offset(0, b.size.height)).dy,
      );
    }

    void collect(RenderObject n, List<(double, double)> keep) {
      if (n is RenderMzTableNode) return;
      if (n is! RenderMzTableRow) {
        return n.visitChildren((c) => collect(c, keep));
      }
      if (n.attached &&
          n.hasSize &&
          !n.size.isEmpty &&
          !n.mergesEdgeOf(columnId)) {
        keep.add(yRange(n));
      }
    }

    void visit(RenderObject n) {
      if (n is RenderMzTableNode) return;
      if (n is RenderSliver) return n.visitChildren(visit);
      if (n is! RenderBox || !n.attached || !n.hasSize || n.size.isEmpty) {
        return;
      }
      final (iTop, iBot) = yRange(n);
      if (iBot <= fromY || iTop >= toY) return;
      final keep = <(double, double)>[];
      collect(n, keep);
      final (start, end) = (math.max(fromY, iTop), math.min(toY, iBot));
      if (keep.isEmpty) return gaps.add((start, end));
      if (keep.length > 1) keep.sort((a, b) => a.$1.compareTo(b.$1));
      var y = start;
      for (final (kTop, kBot) in keep) {
        if (kBot <= y) continue;
        if (kTop >= end) break;
        if (kTop > y + 0.01) gaps.add((y, kTop));
        y = math.max(y, kBot);
      }
      if (end > y + 0.01) gaps.add((y, end));
    }

    visit(sliver);
    if (gaps.length > 1) gaps.sort((a, b) => a.$1.compareTo(b.$1));
    return gaps;
  }

  /// The backing table node widget configuration.
  @internal
  MzTableNode get raw => _w;

  @override
  void onSemanticsActivated() {
    super.onSemanticsActivated();
    _markRowsSemantics(allRoles: true);
  }

  void _markRowsSemantics({required bool allRoles}) {
    void visit(RenderObject child) {
      if (child is RenderMzTableNode) return;
      if (child is! RenderMzTableRow) return child.visitChildren(visit);
      if (allRoles || child.role == .data || child.role == .group) {
        child.markNeedsSemanticsUpdate();
      }
    }

    if (_sliver case final s?) visit(s);
  }

  /// What the data or group row at [index] says of its place: "Row 1 of 20";
  /// null for nothing.
  ///
  /// Read by the rows as their semantics update.
  String? rowPositionOf(int index) =>
      _w.rowWords?.rowPosition?.call(index + 1, _w.rowCount);

  // The row and cell nodes wrapping a child node that is not a row, by
  // that node's id.
  final Map<int, (SemanticsNode, SemanticsNode)> _wrappers = {};

  @override
  void assembleSemanticsNode(
    SemanticsNode node,
    SemanticsConfiguration config,
    Iterable<SemanticsNode> children,
  ) {
    final rows = <SemanticsNode>[];
    final seen = <int>{};
    for (final child in children) {
      if (child.role == .row) {
        rows.add(child);
        continue;
      }
      seen.add(child.id);
      final (row, cell) = _wrappers[child.id] ??= (
        SemanticsNode(showOnScreen: showOnScreen),
        SemanticsNode(showOnScreen: showOnScreen),
      );
      final w = child.transform == null
          ? child.rect
          : MatrixUtils.transformRect(child.transform!, child.rect);
      cell
        ..transform = null
        ..rect = w
        ..updateWith(
          config: SemanticsConfiguration()..role = .cell,
          childrenInInversePaintOrder: [child],
        );
      rows.add(
        row
          ..transform = null
          ..rect = w
          ..updateWith(
            config: SemanticsConfiguration()
              ..role = .row
              ..isHidden = child.flagsCollection.isHidden,
            childrenInInversePaintOrder: [cell],
          ),
      );
    }
    _wrappers.removeWhere((id, _) => !seen.contains(id));
    super.assembleSemanticsNode(node, config, rows);
  }

  @override
  void clearSemantics() {
    super.clearSemantics();
    _wrappers.clear();
  }

  @override
  void dispose() {
    _wrappers.clear();
    super.dispose();
  }
}

/// The table's node around its rows, mixed into the table's State as
/// `EditableTextState` mixes in its role parts: [MzTableNode] with
/// the sideways positions' dimensions and pointer input
/// ([MzTableScrollContext]), and its overlay layer.
@internal
mixin MzTableNodeBuilder
    on
        State<MzSliverTable>,
        MzTableScrollContext,
        MzColumnStripSession,
        MzColumnResizeSession,
        MzColumnMoveSession {
  /// The cell whose tooltip may show.
  ValueNotifier<MzCellTip?> get tip;

  /// The row of [at] now (A7; [MzScreenPointer.rowIn]), or null when gone.
  int? rowOf(MzScreenPointer at, {bool standIn = false});

  /// The laid-out data row [row], or null while it is not laid out.
  RenderMzTableRow? renderRowOf(int row);

  /// The table's text cache, which lays the strips' labels out.
  @protected
  MzTextCache get textCache;

  /// The cursor, the range and the focus as one listenable: the node's
  /// label and focus follow it.
  Listenable get marksListenable;

  /// Returns whether the table holds the keyboard with no cell or row focused
  /// yet.
  bool tableFocused();

  /// The table's focus node.
  FocusNode get focusNode;

  /// Called when a mouse pointer enters or leaves the table's sliver.
  @protected
  void onTablePointerPresence({required bool inside}) {}

  /// The height of the rows above the body (`mzPinnedTopExtent`): without
  /// the filter row ([filterRow] false), the header's bottom; with the
  /// first [leadingRows] rows, where the body starts.
  double topExtent({bool filterRow = true, int leadingRows = 0});

  /// The rows' list, null before it is mounted.
  MzSliverState? get rowList;

  /// The slots' shape: the leading and trailing pinned rows, the slots
  /// before the body rows and the body rows.
  ({int lead, int trail, int top, int body}) get slotShape;

  /// Where the rows around the body are, as last laid out.
  MzTableEdges get bodyEdges {
    final (lead: _, trail: _, :top, :body) = slotShape;
    return (
      header: rowList?.itemSpan(0)?.start ?? 0,
      top: rowList?.itemSpan(top - 1)?.end ?? 0,
      bottom: rowList?.itemSpan(top + body)?.start ?? double.infinity,
    );
  }

  /// Called when the table sliver enters or leaves the visible viewport.
  @protected
  void onSliverVisibilityChanged({required bool visible}) {}

  /// Makes the selected ranges follow the columns, which were at [width] before
  /// (null: at none yet), those of [was] if they are others now, and with
  /// [rows] the rows.
  void rangesFollow(double? width, {required bool rows, MzColumnPlan? was});

  /// Dismisses any active or waiting tooltip immediately.
  void dismissTip();

  /// Notifies the tooltip controller when the pointer enters or leaves an
  /// interactive tooltip popover.
  void onTipPopoverHover({
    required bool entered,
    MzCellTip? forTip,
    bool defer = false,
  });

  /// The table's one sliver around its rows: the table node, the sideways
  /// positions' dimensions and pointer input, and the overlay layer: the keys'
  /// box over the visible part (the focus node, shortcuts and menu anchor) and
  /// the tooltip anchor.
  ///
  /// A tip that shows (after its cell's wait, which builds nothing) builds it
  /// alone (the same sliver and keys widgets build nothing), with its
  /// `RawTooltip` keyed by the tip, made again on every build
  /// ([mzShownTip], A7).
  Widget tableNode(
    BuildContext context,
    Widget? keys,
    Widget sliver, {
    required MzTableSemanticsLabels rowWords,
    required int leadRows,
    Object? rowSpanStamp,
    MzTableSemanticsResolver? semantics,
    String? semanticsId,
    ({Object? groupKey, int depth}) Function(int index)? rowSemanticsMeta,
  }) {
    final hasStrips = widget.pinning?.budget != null || columnPlan.hasMinimized;
    final hasTips =
        widget.tooltips != null ||
        widget.clipboard != null ||
        columnPlan.headerTips ||
        hasStrips;
    Widget buildNode(BuildContext context, MzCellTip? shownTip, Widget child) {
      final (fg, headerTop) = (
        widget.foregroundBuilder,
        topExtent(filterRow: false),
      );
      final align = theme.cellTheme.rowSpanAlignment ?? .sticky;
      final span =
          align != .top &&
          (widget.mergedCells?.mergesDown != null || columnPlan.spansRows);
      void Function(PointerEvent)? presence({required bool inside}) =>
          kIsWeb ? (_) => onTablePointerPresence(inside: inside) : null;
      return MzTableNode(
        key: tableNodeKey,
        sliver: child,
        rowSpanAlignment: span ? align : null,
        rowSpanStamp: span
            ? Object.hash(
                rowSpanStamp,
                theme.cellTheme.rowSpanAlignment,
                theme.cellTheme.rowSpanColor,
                columnPlan,
              )
            : null,
        columnDropIndicator: widget.columnReordering?.dropIndicator,
        columnDropColor: MzTableTokens.of(context).colors.primary,
        displaceColumns: widget.columnReordering?.displaceColumns ?? true,
        onVisibilityChanged: (v) => onSliverVisibilityChanged(visible: v),
        onColumnsSolved: (w) => rangesFollow(w, rows: false),
        semantics: semantics,
        semanticsId: semanticsId,
        rowSemanticsMeta: rowSemanticsMeta,
        label: () => rowWords.tableSummary!(
          widget.delegate.rowCount,
          columnPlan.leaves.length,
        ),
        rowCount: widget.delegate.rowCount,
        rowWords: rowWords,
        words: MzTableLocalizations.of(context),
        relabel: marksListenable,
        focused: tableFocused,
        onFocus: widget.navigation == null ? null : _focusTable,
        plan: columnPlan,
        positions: horizontalPositions,
        scrollActions: scrollActions,
        onScroll: scrollByAction,
        onPointerDown: addHorizontalPointer,
        onPointerPanZoomStart: addHorizontalPointerPanZoom,
        onPointerSignal: handleHorizontalPointerSignal,
        onPointerEnter: presence(inside: true),
        onPointerExit: presence(inside: false),
        overlay: switch ([
          ?keys,
          if (hasStrips)
            ?mzStripLabels(
              context,
              columnPlan,
              horizontalOffsets,
              headerExtent: headerTop,
              theme: theme,
              textCache: textCache,
            ),
          if (widget.pinning?.budget != null)
            ?mzCollapsedBody(
              context,
              columnPlan,
              onRestore: restoreBody,
              headerExtent: headerTop,
              theme: theme,
            ),
          if (widget.columnResizing != null)
            ?resizeHandles(
              header: widget.header == null ? null : headerTop,
              bandExtent: theme.bandHeight,
              bandLayout: theme.headerCellTheme.bandLayout ?? .levels,
            ),
        ]) {
          [] => null,
          [final one] => one,
          final all => Stack(fit: .expand, children: all),
        },
        foreground: fg == null ? null : Builder(builder: fg),
        foregroundTop: fg == null ? 0 : topExtent(leadingRows: leadRows),
        foregroundRowsTop: fg == null ? 0 : topExtent(),
        foregroundLeadingRows: leadRows,
        edges: () => bodyEdges,
        horizontal: horizontalOffsets,
        tooltip: hasTips && shownTip != null
            ? mzShownTip(this, shownTip, columnPlan)
            : null,
      );
    }

    // The rows' sliver (keyed by a GlobalKey) moves into a
    // SliverMainAxisGroup while the empty view shows; a
    // SlottedRenderObjectElement cannot give up a slot child to a
    // GlobalKey move in the same update (it forgets its old
    // children first), so the slot holds an unkeyed subtree that
    // stays, and the move happens inside it, as an ordinary
    // ComponentElement child.
    final slot = KeyedSubtree(child: sliver);
    return !hasTips
        ? buildNode(context, null, slot)
        : ValueListenableBuilder<MzCellTip?>(
            valueListenable: tip,
            child: slot,
            builder: (context, t, child) => buildNode(context, t, child!),
          );
  }

  void _focusTable() {
    if (focusNode.hasFocus) return;
    final inside = FocusManager.instance.primaryFocus?.context
        ?.findAncestorRenderObjectOfType<RenderMzTableNode>();
    final self = tableNodeKey.currentContext?.findRenderObject();
    if (inside == null || !identical(inside, self)) focusNode.requestFocus();
  }
}

/// Layout info delivered to [MzTipSlot.builder].
@internal
typedef MzTipInfo = ({bool cut, bool visible, bool strip});

/// The slot of the table's one cell tooltip, over the painted part
/// of the table's node: it builds [builder]'s tooltip as it lays out, with
/// whether its cell's text is cut off then, and lays its anchor over the
/// cell ([cell]: its row, -1 for the header, and column id).
///
/// The `OverlayPortal` rule (widgets/overlay.dart, its deferred layout box)
/// for a box that reads another's layout: the cell's row, a relayout
/// boundary deeper than the node, marks this slot as it lays out and puts
/// it deeper than itself (`RenderMzTableRow.performLayout`), so the slot
/// (and the tooltip's bubble) lays out after the row in the same frame: the
/// cut it says and the rect it covers are this frame's.
@internal
class MzTipSlot extends AbstractLayoutBuilder<MzTipInfo> {
  /// Creates an [MzTipSlot] representing the slot of [cell]'s tooltip.
  const MzTipSlot({required this.cell, required this.builder, super.key});

  /// The cell: its row (-1 for the header) and column id.
  final (int, Object) cell;

  @override
  final Widget Function(BuildContext context, MzTipInfo info) builder;

  @override
  RenderMzTipSlot createRenderObject(BuildContext context) =>
      RenderMzTipSlot()..cell = cell;

  @override
  void updateRenderObject(BuildContext context, RenderMzTipSlot renderObject) =>
      renderObject.cell = cell;
}

/// The render object of [MzTipSlot].
@internal
class RenderMzTipSlot extends RenderShiftedBox
    with
        RenderObjectWithLayoutCallbackMixin,
        RenderAbstractLayoutBuilderMixin<MzTipInfo, RenderBox> {
  /// Creates a [RenderMzTipSlot]: a slot with no child yet.
  RenderMzTipSlot() : super(null);

  /// The cell: its row (-1 for the header) and column id.
  (int, Object)? get cell => _cell;
  (int, Object)? _cell;
  set cell((int, Object)? value) {
    if (_cell == value) return;
    _cell = value;
    markNeedsLayout();
  }

  MzTipInfo _info = (cut: false, visible: false, strip: false);

  @override
  MzTipInfo get layoutInfo => _info;

  // The cell's row now, if laid out.
  RenderMzTableRow? get _row {
    final (at, _) = cell!;
    final sliver = (parent! as RenderMzTableNode)._sliver;
    if (sliver == null) return null;
    return mzDataRowWhere(
      sliver,
      (row) => at < 0 || row.index == at,
      role: at < 0 ? .header : .data,
    );
  }

  @override
  RenderObject? get debugLayoutParent => _row ?? parent;

  @override
  void performLayout() {
    size = constraints.biggest;
    final (row, id) = (_row, cell!.$2);
    row?.redepthChild(this);
    Rect? cellRect;
    var visible = false;
    final node = parent! as RenderMzTableNode;
    invokeLayoutCallback<BoxConstraints>((_) {
      if (row?.cellRectOf(id) case final rect?) {
        final r = cellRect = MatrixUtils.transformRect(
          row!.getTransformTo(this),
          rect,
        );
        final b =
            (row.role == .data
                ? node.bodyViewport(ancestor: this, rowIndex: row.index)
                : null) ??
            (Offset.zero & size);
        visible = r.overlaps(b);
      }
    });
    _info = (
      cut: row?.isCutAt(id) ?? false,
      visible: visible,
      strip: row?.isMinimizedAt(id) ?? false,
    );
    runLayoutCallback();
    if (child case final box?) {
      final rect = cellRect ?? .zero;
      box.layout(BoxConstraints.tight(rect.size));
      (box.parentData! as BoxParentData).offset = rect.topLeft;
    }
  }
}
