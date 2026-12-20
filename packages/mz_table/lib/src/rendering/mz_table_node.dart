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
        MzDropEdge,
        MzDropIndicator,
        MzHighlightDropIndicator,
        MzLazySemanticsMixin,
        MzLineDropIndicator,
        mzApplySemanticsProperties;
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
import 'package:mz_table/src/rendering/mz_row_cell.dart' show mzPixelsOf;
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
  do {
    if (position.applyContentDimensions(0, max)) break;
    count += 1;
  } while (count < _maxLayoutCyclesPerChild);
  assert(() {
    if (count >= _maxLayoutCyclesPerChild) {
      throw FlutterError(
        'A table exceeded its maximum number of sideways layout cycles.\n'
        'Its sideways position kept correcting its offset for the '
        "columns' widths (ScrollPosition.applyContentDimensions kept "
        'returning false), as a RenderViewport whose offset never '
        'settles.',
      );
    }
    return true;
  }(), 'The table position kept correcting its offset for new widths.');
}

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
/// **The overlay layer** (§2.16, §2.19 of the design) holds boxes painted
/// over the sliver, in its paint coordinates, so the table stays one
/// sliver:
///
/// - [overlay] covers the visible part of [sliver] (the focus node's box,
///   the context menu's anchor); it never moves the scroll offset, so the
///   focus can go to it without the rows scrolling.
/// - [foreground] covers the rows' visible part under [foregroundTop]
///   (scrolled away with the top rows unless [foregroundPinned]), painted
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
    this.foregroundPinned = true,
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
    this.rowSpanTop = 0,
    this.rowSpanBottom = 0,
    this.rowSpanStamp,
    this.columnDropIndicator,
    this.columnDropColor,
    this.displaceColumns = true,
    this.onVisibilityChanged,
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

  /// Vertical alignment of unified multi-row merged cell content painted by
  /// [RenderMzTableNode], or null when per-row painting handles it (`top` or
  /// no row-spanning columns).
  final MzRowSpanAlignment? rowSpanAlignment;

  /// Top pinned extent (header + filter + leading rows) above scrolling body
  /// rows, used to clip and stick row-span labels.
  final double rowSpanTop;

  /// Bottom pinned extent (footer + trailing rows) below scrolling body rows.
  final double rowSpanBottom;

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

  /// Whether those rows pin; when not, they scroll away and [foreground]
  /// starts higher as they go.
  final bool foregroundPinned;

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
    MzTableNodeSlot.sliver => sliver,
    MzTableNodeSlot.overlay => overlay,
    MzTableNodeSlot.tooltip => tooltip,
    MzTableNodeSlot.foreground => foreground,
  };

  @override
  RenderMzTableNode createRenderObject(BuildContext context) =>
      RenderMzTableNode(this, Directionality.of(context));

  @override
  void updateRenderObject(
    BuildContext context,
    RenderMzTableNode renderObject,
  ) => renderObject.update(this, Directionality.of(context));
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
  RenderMzTableNode(this._w, this._textDirection)
    : _scrollActions = _w.scrollActions;

  MzTableNode _w;
  TextDirection _textDirection;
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
  void update(MzTableNode next, TextDirection direction) {
    final old = _w;
    final horizontalChanged = next.horizontal != old.horizontal;
    final planChanged = !identical(next.plan, old.plan);
    final relabelChanged = !identical(next.relabel, old.relabel);
    void bind({required bool add}) {
      if (horizontalChanged) _bindHorizontal(add: add);
      if (planChanged) {
        if (add) _lastPreview = _w.plan?.preview?.value;
        _listen(_w.plan?.preview, _previewChanged, add: add);
      }
      if (relabelChanged) {
        _listen(_w.relabel, markNeedsSemanticsUpdate, add: add);
      }
    }

    if (attached) bind(add: false);
    _w = next;
    final dirChanged = direction != _textDirection;
    _textDirection = direction;
    if (attached) bind(add: true);
    if (horizontalChanged ||
        planChanged ||
        next.positions != old.positions ||
        (_foreground != null &&
            (next.foregroundTop != old.foregroundTop ||
                next.foregroundRowsTop != old.foregroundRowsTop ||
                next.foregroundLeadingRows != old.foregroundLeadingRows ||
                next.foregroundPinned != old.foregroundPinned))) {
      markNeedsLayout();
    }
    scrollActions = next.scrollActions;
    final labelChanged =
        next.label != old.label &&
        (_lastLabel == null || next.label?.call() != _lastLabel);
    final focusChanged =
        next.focused != old.focused &&
        (_lastFocused == null ||
            (next.focused?.call() ?? false) != _lastFocused);
    final semanticsChanged =
        next.semantics != old.semantics || next.semanticsId != old.semanticsId;
    if (semanticsChanged &&
        (next.semantics == null || next.semantics!.isDisabled)) {
      stopWaitingForSemantics();
    }
    if (dirChanged ||
        labelChanged ||
        focusChanged ||
        semanticsChanged ||
        (next.onFocus != null) != (old.onFocus != null)) {
      markNeedsSemanticsUpdate();
    }
    if (semanticsChanged) {
      _rowsResemantics();
    } else if (next.rowCount != old.rowCount ||
        next.rowWords != old.rowWords ||
        !identical(next.words, old.words)) {
      _rowsRelabel();
    }
    if (next.rowSpanAlignment != old.rowSpanAlignment ||
        next.rowSpanTop != old.rowSpanTop ||
        next.rowSpanBottom != old.rowSpanBottom ||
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

  /// The visible body viewport rect of this table in [ancestor]'s coordinate
  /// space (or global coordinates when [ancestor] is null), excluding pinned
  /// headers, bands, filters, footers, and pinned rows outside [rowIndex]'s
  /// own band, or null before layout / when empty.
  Rect? bodyViewport({RenderObject? ancestor, int? rowIndex}) {
    final extent = geometry?.paintExtent ?? 0;
    final width = constraints.crossAxisExtent;
    if (!attached || extent <= 0 || !width.isFinite || width <= 0) return null;
    final sliver = _sliver;
    final count = _w.rowCount;
    final leadRows = math.min(_w.plan?.pinning?.leadingRowCount ?? 0, count);
    final trailRows = math.min(
      _w.plan?.pinning?.trailingRowCount ?? 0,
      count - leadRows,
    );
    final trailStart = count - trailRows;
    final isLead = rowIndex != null && rowIndex < leadRows;
    final isTrail = rowIndex != null && rowIndex >= trailStart;
    var bodyTop = _overlap;
    var bodyBottom = extent;
    List<(double, double)>? groupRows;

    void visit(RenderObject child) {
      if (child is RenderMzTableNode) return;
      if (child is! RenderMzTableRow) return child.visitChildren(visit);
      if (!child.attached || !child.hasSize || child.size.isEmpty) return;
      final t = child.getTransformTo(this);
      final top = MatrixUtils.transformPoint(t, Offset.zero).dy;
      final bottom = top + child.size.height;
      if (bottom <= 0 || top >= extent) return;
      switch (child.role) {
        case .header || .band || .filter:
          if (bottom > bodyTop) bodyTop = bottom;
        case .footer:
          if (top < bodyBottom) bodyBottom = top;
        case .group:
          if (!isLead) (groupRows ??= []).add((top, bottom));
        case .data:
          if (!isLead && child.index < leadRows) {
            var leadBottom = bottom;
            for (var p = child.parent; p != null && p != this; p = p.parent) {
              if (p is RenderMzRowShape && p.hasSize) {
                final pt = p.getTransformTo(this);
                leadBottom = math.max(
                  leadBottom,
                  MatrixUtils.transformPoint(pt, Offset.zero).dy +
                      p.size.height,
                );
                break;
              }
            }
            if (leadBottom > bodyTop) bodyTop = leadBottom;
          } else if (!isTrail && child.index >= trailStart) {
            var trailTop = top;
            for (var p = child.parent; p != null && p != this; p = p.parent) {
              if (p is RenderMzRowShape && p.hasSize) {
                final pt = p.getTransformTo(this);
                trailTop = math.min(
                  trailTop,
                  MatrixUtils.transformPoint(pt, Offset.zero).dy,
                );
                break;
              }
            }
            if (trailTop < bodyBottom) bodyBottom = trailTop;
          }
        case .placeholder || .custom:
      }
    }

    if (sliver != null) visit(sliver);
    if (groupRows case final groups?) {
      groups.sort((a, b) => a.$1.compareTo(b.$1));
      for (final (top, bottom) in groups) {
        if (top <= bodyTop + 1 && bottom > bodyTop) bodyTop = bottom;
      }
    }
    bodyTop = math.min(bodyTop, extent);
    bodyBottom = math.max(bodyTop, bodyBottom);
    return MatrixUtils.transformRect(
      getTransformTo(ancestor),
      Rect.fromLTRB(0, bodyTop, width, bodyBottom),
    );
  }

  @override
  int get leadingRows => _w.foregroundLeadingRows;

  // Where the foreground's top is in the sliver's painted part, and the
  // sliver's scroll offset and overlap, at its last layout.
  double _foregroundStart = 0;
  double _scrolled = 0;
  double _overlap = 0;

  /// Where row [index] starts in the foreground's box at the last layout,
  /// [top] below the first row's top in the rows (`index * extent` for
  /// rows of one extent): the rows scroll with the sliver's scroll offset,
  /// the leading rows pinned with the header stay under what pins over
  /// the sliver, and a header that does not pin scrolls away with them:
  /// the table's own layout, as a sliver places a child by its layout
  /// offset.
  @override
  double rowY(int index, double top) {
    final pinned = _w.foregroundPinned && index < _w.foregroundLeadingRows;
    final origin = pinned ? _overlap : -_scrolled;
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

  void _bindHorizontal({required bool add}) {
    if (_w.horizontal case final h?) {
      for (final o in [h.body, ?h.leading, ?h.trailing]) {
        _listen(o, _offsetChanged, add: add);
      }
    }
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

  void _bindAll({required bool add}) {
    _bindHorizontal(add: add);
    _listen(_w.relabel, markNeedsSemanticsUpdate, add: add);
    if (add) _lastPreview = _w.plan?.preview?.value;
    _listen(_w.plan?.preview, _previewChanged, add: add);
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
    _bindAll(add: true);
  }

  bool _wasVisible = true;

  @override
  void detach() {
    _bindAll(add: false);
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

  @override
  void performLayout() {
    if ((_w.plan, _w.positions) case (final plan?, final positions?)
        when constraints.crossAxisExtent.isFinite) {
      _applyDimensions(positions, plan.solve(constraints.crossAxisExtent));
    }
    final sliver = _sliver;
    if (sliver == null) {
      geometry = .zero;
    } else {
      sliver.layout(constraints, parentUsesSize: true);
      geometry = sliver.geometry;
      if (geometry!.scrollOffsetCorrection != null) return;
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
    // The tooltip's slot covers the painted part and places its anchor
    // again, as the sliver may have moved the cell's row.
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
    if (_foreground case final box?) {
      // Under what is pinned over the sliver (constraints.overlap) and
      // the rows pinned at its top, or what still shows of them.
      final top = _w.foregroundPinned
          ? _w.foregroundTop
          : math.max<double>(0, _w.foregroundTop - constraints.scrollOffset);
      final start = math.min(extent, _overlap + top);
      _foregroundStart = start;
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
    final plan = _w.plan;
    final extent = geometry?.paintExtent ?? 0;
    final width = constraints.crossAxisExtent;
    if (plan == null || extent <= 0 || !width.isFinite) return;
    final solution = plan.solve(width);
    final h = _w.horizontal;
    final bodyScroll = h == null ? 0.0 : mzPixelsOf(h.body);
    final leadScroll = h == null ? 0.0 : mzPixelsOf(h.leading);
    final trailScroll = h == null ? 0.0 : mzPixelsOf(h.trailing);
    final rtl = _textDirection == .rtl;

    Rect? physicalRectOf(Object columnId) {
      final span = solution.shownSpanOf(
        columnId,
        scroll: bodyScroll,
        leadingScrollAreaScroll: leadScroll,
        trailingScrollAreaScroll: trailScroll,
      );
      if (span == null) return null;
      final (s, e) = span;
      final left = rtl ? width - e : s;
      final right = rtl ? width - s : e;
      if (right <= 0 || left >= width) return null;
      return Rect.fromLTRB(
        offset.dx + left.clamp(0.0, width),
        offset.dy,
        offset.dx + right.clamp(0.0, width),
        offset.dy + extent,
      );
    }

    final accent = _w.columnDropColor ?? const Color(0xff1565c0);
    if (preview.dropTarget case (:final columnId, :final after, pin: _)
        when !_w.displaceColumns || _w.columnDropIndicator != null) {
      final targetRect =
          _w.displaceColumns &&
              _w.columnDropIndicator is MzHighlightDropIndicator
          ? physicalRectOf(preview.draggedId!)
          : physicalRectOf(columnId);
      if (targetRect == null) return;
      (_w.columnDropIndicator ??
              MzLineDropIndicator(color: accent, thickness: 2.5))
          .paint(
            canvas,
            targetRect,
            after ? MzDropEdge.after : MzDropEdge.before,
            rtl ? AxisDirection.left : AxisDirection.right,
          );
      return;
    }

    if (_w.displaceColumns && preview.draggedId != null) {
      final slotRect = physicalRectOf(preview.draggedId!);
      if (slotRect == null) return;
      final paint = Paint()
        ..color = accent.withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5;
      canvas
        ..drawLine(
          Offset(slotRect.left + 0.75, slotRect.top),
          Offset(slotRect.left + 0.75, slotRect.bottom),
          paint,
        )
        ..drawLine(
          Offset(slotRect.right - 0.75, slotRect.top),
          Offset(slotRect.right - 0.75, slotRect.bottom),
          paint,
        );
    }
  }

  // Paints unified text labels for vertically merged cells (`spanRows` /
  // `mergesDown`) across contiguous visible rows in O(visible) time, so
  // labels stay sticky on scroll or center across the full merged height
  // without walking off-screen rows.
  void _paintRowSpans(
    Canvas canvas,
    Offset offset,
    MzRowSpanAlignment alignment,
  ) {
    final sliver = _sliver;
    final extent = geometry?.paintExtent ?? 0;
    if (sliver == null || extent <= 0) return;
    final count = _w.rowCount;
    final leadRows = math.min(_w.plan?.pinning?.leadingRowCount ?? 0, count);
    final trailRows = math.min(
      _w.plan?.pinning?.trailingRowCount ?? 0,
      count - leadRows,
    );
    final trailStart = count - trailRows;
    final rows = <(RenderMzTableRow, double, double)>[];
    var bodyTop = _w.foregroundPinned
        ? _overlap + _w.rowSpanTop
        : math.max(_overlap, _w.rowSpanTop - _scrolled);
    var bodyBottom = extent - _w.rowSpanBottom;

    void visit(RenderObject child) {
      if (child is RenderMzTableNode) return;
      if (child is! RenderMzTableRow) return child.visitChildren(visit);
      if (!child.attached || !child.hasSize || child.size.isEmpty) return;
      final t = child.getTransformTo(this);
      final top = MatrixUtils.transformPoint(t, Offset.zero).dy;
      final bottom = top + child.size.height;
      if (bottom <= 0 || top >= extent) return;
      if (child.role == .data) {
        if (child.index < leadRows) {
          var leadBottom = bottom;
          for (var p = child.parent; p != null && p != this; p = p.parent) {
            if (p is RenderMzRowShape && p.hasSize) {
              final pt = p.getTransformTo(this);
              leadBottom = math.max(
                leadBottom,
                MatrixUtils.transformPoint(pt, Offset.zero).dy + p.size.height,
              );
              break;
            }
          }
          if (leadBottom > bodyTop) bodyTop = leadBottom;
        } else if (child.index >= trailStart) {
          var trailTop = top;
          for (var p = child.parent; p != null && p != this; p = p.parent) {
            if (p is RenderMzRowShape && p.hasSize) {
              final pt = p.getTransformTo(this);
              trailTop = math.min(
                trailTop,
                MatrixUtils.transformPoint(pt, Offset.zero).dy,
              );
              break;
            }
          }
          if (trailTop < bodyBottom) bodyBottom = trailTop;
        }
        if (child.windowCells.any((c) => c.joinsUp || c.joinsDown)) {
          rows.add((child, top, bottom));
        }
      } else if (child.role == .footer) {
        bodyBottom = math.min(bodyBottom, top);
      } else if ((child.role == .header ||
              child.role == .band ||
              child.role == .filter ||
              child.role == .group) &&
          top <= bodyTop + 1 &&
          bottom > bodyTop) {
        bodyTop = bottom;
      }
    }

    visit(sliver);
    bodyTop = math.min(bodyTop, extent);
    bodyBottom = math.max(bodyTop, bodyBottom);
    if (rows.isEmpty) return;
    rows.sort((a, b) => a.$1.index.compareTo(b.$1.index));

    final colIds = <Object>{};
    for (final (row, _, _) in rows) {
      for (final cell in row.windowCells) {
        if ((cell.joinsUp || cell.joinsDown) &&
            cell.child == null &&
            !cell.minimized) {
          colIds.add(cell.column.id);
        }
      }
    }

    for (final colId in colIds) {
      var i = 0;
      while (i < rows.length) {
        final (firstRow, firstTop, firstBot) = rows[i];
        final firstCell = firstRow.windowCells
            .where((c) => c.column.id == colId)
            .firstOrNull;
        if (firstCell == null || (!firstCell.joinsUp && !firstCell.joinsDown)) {
          i++;
          continue;
        }
        var runTop = firstTop;
        var runBot = firstBot;
        var hasChild = firstCell.child != null;
        var textRow = firstCell.text != null ? firstRow : null;
        var textCell = firstCell.text != null ? firstCell : null;
        var prevRow = firstRow;
        var prevCell = firstCell;
        var j = i + 1;
        while (j < rows.length) {
          final (nextRow, nextTop, nextBot) = rows[j];
          if (nextRow.index != prevRow.index + 1 || !prevCell.joinsDown) break;
          final nextCell = nextRow.windowCells
              .where((c) => c.column.id == colId)
              .firstOrNull;
          if (nextCell == null || !nextCell.joinsUp) break;
          if (nextCell.child != null) hasChild = true;
          runTop = math.min(runTop, nextTop);
          runBot = math.max(runBot, nextBot);
          if (textCell == null && nextCell.text != null) {
            textRow = nextRow;
            textCell = nextCell;
          }
          prevRow = nextRow;
          prevCell = nextCell;
          j++;
        }
        i = j;
        if (hasChild ||
            textRow == null ||
            textCell == null ||
            textCell.text == null) {
          continue;
        }
        final solution = textRow.solution;
        final place = textRow.cellPlaceOf(textCell);
        if (solution == null || place == null) continue;
        final isPinnedRow =
            firstRow.index < leadRows || firstRow.index >= trailStart;
        final visTop = isPinnedRow
            ? math.max(runTop, _overlap)
            : math.max(runTop, bodyTop);
        final visBot = isPinnedRow
            ? math.min(runBot, extent)
            : math.min(runBot, bodyBottom);
        if (visBot <= visTop) continue;

        final rowDx = MatrixUtils.transformPoint(
          textRow.getTransformTo(this),
          Offset.zero,
        ).dx;
        final hClip = textRow.visibleClipOf(solution, textCell.region);
        final left = math.max(rowDx + place.$1, hClip.left);
        final right = math.min(rowDx + place.$1 + place.$2, hClip.right);
        if (right <= left) continue;

        final text = textCell.restyled?.$2 ?? textCell.text!;
        final paragraph = text.paragraph;
        final rowH = textRow.size.height;
        final double textY;
        if (alignment == MzRowSpanAlignment.center) {
          final raw = visTop + (visBot - visTop - paragraph.height) / 2;
          final minY = runTop + text.padding.top;
          final maxY = math.max(
            minY,
            runBot - text.padding.bottom - paragraph.height,
          );
          textY = raw.clamp(minY, maxY);
        } else {
          // Sticky: pin to top of visible span and ride out cleanly with the
          // last row of the merged run.
          final baseTop = math.min(math.max(runTop, visTop), runBot - rowH);
          textY = baseTop + text.at(rowH).dy;
        }
        final clipRect = Rect.fromLTRB(
          offset.dx + left,
          offset.dy + visTop,
          offset.dx + right,
          offset.dy + visBot,
        );
        canvas
          ..save()
          ..clipRect(clipRect, doAntiAlias: false);
        paragraph.paint(
          canvas,
          Offset(offset.dx + rowDx + place.$1 + text.x, offset.dy + textY),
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

  bool _hitBox(
    RenderBox box,
    SliverHitTestResult result,
    double mainAxisPosition,
    double crossAxisPosition,
  ) => hitTestBoxChild(
    BoxHitTestResult.wrap(result),
    box,
    mainAxisPosition: mainAxisPosition,
    crossAxisPosition: crossAxisPosition,
  );

  @override
  bool hitTestChildren(
    SliverHitTestResult result, {
    required double mainAxisPosition,
    required double crossAxisPosition,
  }) {
    bool hitBox(RenderBox b) =>
        _hitBox(b, result, mainAxisPosition, crossAxisPosition);
    final tipHit = _tooltip != null && hitBox(_tooltip!);
    if (_overlay case final box?
        when mainAxisPosition >= 0 &&
            mainAxisPosition < geometry!.paintExtent &&
            hitBox(box)) {
      return true;
    }
    if (_foreground != null && hitBox(_foreground!)) return true;
    final sliver = _sliver;
    if (sliver != null &&
        sliver.geometry!.hitTestExtent > 0 &&
        sliver.hitTest(
          result,
          mainAxisPosition: mainAxisPosition,
          crossAxisPosition: crossAxisPosition,
        )) {
      return true;
    }
    return tipHit;
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    // The tooltip anchor says nothing of its own: a cell's tooltip is in
    // its node's hint, as the rows build it.
    if (_sliver case final sliver?) visitor(sliver);
    if (_foreground case final box?) visitor(box);
    if (_overlay case final box?) visitor(box);
  }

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
  void handleEvent(PointerEvent event, SliverHitTestEntry entry) {
    switch (event) {
      case PointerDownEvent():
        _w.onPointerDown?.call(event);
      case PointerPanZoomStartEvent():
        _w.onPointerPanZoomStart?.call(event);
      case PointerSignalEvent():
        _w.onPointerSignal?.call(event);
    }
  }

  // Throws when two data rows this sliver shows (those its semantics
  // visit: laid out, in the cache area) share a row key: each row needs a
  // key of its own, as widget keys do. A pure check of the rows at hand,
  // after they painted (a row's size is its parent's to read in layout).
  bool _debugCheckRowKeys() {
    final at = <Object, int>{};
    FlutterError? error;
    void visit(RenderObject child) {
      if (error != null || child is RenderMzTableNode) return;
      if (child is! RenderMzTableRow) {
        return child.visitChildrenForSemantics(visit);
      }
      final key = child.rowKey;
      if (child.role != .data || key == null) return;
      final other = at[key];
      if (other != null && other != child.index) {
        final (a, b) = other < child.index
            ? (other, child.index)
            : (child.index, other);
        error = FlutterError(
          'Rows $a and $b of the table share the row key $key.\n'
          'Each row needs a key of its own (MzTableDelegate.rowKey), as '
          'widget keys do.',
        );
        return;
      }
      at[key] = child.index;
    }

    _sliver?.visitChildrenForSemantics(visit);
    if (error case final e?) throw e;
    return true;
  }

  // Applies [solution]'s widths to [positions], as a viewport applies its
  // offset's dimensions in its layout.
  static void _applyDimensions(
    MzTableHorizontalPositions positions,
    MzColumnSolution solution,
  ) {
    // The body's viewport is the whole table, its pinned columns in it,
    // as a TableView's horizontal position holds its pinned columns
    // (two_dimensional_scrollables): the same scroll range, and a
    // scrollbar as wide as the table (MzScrollbarSpan) reads its track
    // from these metrics (ScrollbarPainter).
    final pinned = solution.leadingPinnedWidth + solution.trailingPinnedWidth;
    mzApplyDimensions(
      positions.body,
      solution.viewportWidth,
      solution.bodyContentWidth + pinned,
    );
    mzApplyDimensions(
      positions.leading,
      solution.leadingScrollAreaWidth,
      solution.leadingScrollAreaContentWidth,
    );
    mzApplyDimensions(
      positions.trailing,
      solution.trailingScrollAreaWidth,
      solution.trailingScrollAreaContentWidth,
    );
  }

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    config
      ..isSemanticBoundary = true
      ..explicitChildNodes = true
      ..role = .table;
    if (_w.label case final label?) {
      config
        ..label = _lastLabel = label()
        ..textDirection = _textDirection;
    } else {
      _lastLabel = null;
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
    if (_w.semantics case final resolver? when !resolver.isDisabled) {
      if (shouldResolveSemantics) {
        if (resolver.resolve(MzTableRootTarget(scopeId: _w.semanticsId))
            case final props?) {
          mzApplySemanticsProperties(
            config,
            props,
            textDirection: _textDirection,
            preserveRole: true,
            preserveBoundary: true,
          );
        }
      }
    }
    recordSliverSemanticsBoundary(config);
  }

  void _focus() => _w.onFocus?.call();

  /// Returns whether global [position] lands on an unoccluded laid-out data row
  /// of this table (whose own tap handler commits or moves an open cell edit).
  bool hitsDataRow(Offset position) {
    final sliver = _sliver;
    if (sliver == null) return false;
    var (overNonData, overData) = (false, false);
    void visit(RenderObject child) {
      if (overNonData || child is RenderMzTableNode) return;
      if (child is! RenderMzTableRow) return child.visitChildren(visit);
      if (!child.attached || !child.hasSize) return;
      if (!child.paintBounds.contains(child.globalToLocal(position))) return;
      if (child.role == .data && (child.rowStyle?.enabled ?? true)) {
        overData = true;
      } else {
        overNonData = true;
      }
    }

    visit(sliver);
    return overData && !overNonData;
  }

  /// Actual laid-out header height and per-band top offsets when laid out
  /// (for example under `autoHeight: true`), or null when not laid out yet.
  ({double height, List<double> bandTops})? headerMetrics() {
    final sliver = _sliver;
    if (sliver == null) return null;
    RenderMzHeaderBands? bands;
    RenderMzTableRow? header;
    void visit(RenderObject node) {
      if (bands != null || header != null || node is RenderMzTableNode) return;
      if (node is RenderMzHeaderBands) {
        bands = node;
      } else if (node is RenderMzTableRow && node.role == .header) {
        header = node;
      } else {
        node.visitChildren(visit);
      }
    }

    visit(sliver);
    if (bands case final b? when b.attached && b.hasSize) {
      return (
        height: b.size.height,
        bandTops: [
          for (var c = b.firstChild; c != null; c = b.childAfter(c))
            (c.parentData! as MzHeaderBandsParentData).offset.dy,
        ],
      );
    }
    if (header case final h? when h.attached && h.hasSize) {
      return (height: h.size.height, bandTops: const [0]);
    }
    return null;
  }

  /// Visible vertical span of a [height]-tall header in overlay-local coords
  /// (`top`..`bottom`) plus the unclipped `origin` where band 0 begins, or
  /// null when the header has scrolled completely off-screen.
  ({double top, double bottom, double origin})? headerSpan(double height) {
    final extent = geometry?.paintExtent ?? 0;
    if (extent <= 0) return null;
    final overlap = _overlap;
    final origin = _w.foregroundPinned ? overlap : -_scrolled;
    final top = math.max(overlap, origin);
    final bottom = math.min(extent, origin + height);
    return bottom > top ? (top: top, bottom: bottom, origin: origin) : null;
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
    (double, double) yRangeOf(RenderBox box) {
      final t = box.getTransformTo(target);
      return (
        MatrixUtils.transformPoint(t, Offset.zero).dy,
        MatrixUtils.transformPoint(t, Offset(0, box.size.height)).dy,
      );
    }

    void collectKept(RenderObject node, List<(double, double)> keep) {
      if (node is RenderMzTableNode) return;
      if (node is! RenderMzTableRow) {
        return node.visitChildren((c) => collectKept(c, keep));
      }
      if (node.attached &&
          node.hasSize &&
          !node.size.isEmpty &&
          !node.mergesEdgeOf(columnId)) {
        keep.add(yRangeOf(node));
      }
    }

    void visitSliver(RenderObject node) {
      if (node is RenderMzTableNode) return;
      if (node is RenderSliver) return node.visitChildren(visitSliver);
      if (node is! RenderBox ||
          !node.attached ||
          !node.hasSize ||
          node.size.isEmpty) {
        return;
      }
      final (itemTop, itemBot) = yRangeOf(node);
      if (itemBot <= fromY || itemTop >= toY) return;
      final keep = <(double, double)>[];
      collectKept(node, keep);
      final (start, end) = (math.max(fromY, itemTop), math.min(toY, itemBot));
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

    visitSliver(sliver);
    if (gaps.length > 1) gaps.sort((a, b) => a.$1.compareTo(b.$1));
    return gaps;
  }

  /// See [MzTableNode.rowCount].
  int get rowCount => _w.rowCount;

  /// See [MzTableNode.rowWords].
  MzTableSemanticsLabels? get rowWords => _w.rowWords;

  /// See [MzTableNode.words].
  MzTableLocalizations? get words => _w.words;

  /// See [MzTableNode.semantics].
  MzTableSemanticsResolver? get semantics => _w.semantics;

  /// See [MzTableNode.semanticsId].
  String? get semanticsId => _w.semanticsId;

  /// See [MzTableNode.rowSemanticsMeta].
  ({Object? groupKey, int depth}) Function(int index)? get rowSemanticsMeta =>
      _w.rowSemanticsMeta;

  @override
  void onSemanticsActivated() {
    super.onSemanticsActivated();
    _rowsResemantics();
  }

  // Marks every laid-out row of this table dirty for semantics (all roles,
  // excluding nested inner tables).
  void _rowsResemantics() {
    final sliver = _sliver;
    if (sliver == null) return;
    void visit(RenderObject child) {
      if (child is RenderMzTableNode) return;
      if (child is RenderMzTableRow) {
        child.markNeedsSemanticsUpdate();
        return;
      }
      child.visitChildren(visit);
    }

    visit(sliver);
  }

  /// What the data or group row at [index] says of its place: "Row 1 of 20";
  /// null for nothing.
  ///
  /// Read by the rows as their semantics update.
  String? rowPositionOf(int index) =>
      _w.rowWords?.rowPosition?.call(index + 1, _w.rowCount);

  // The rows' position words changed: the rows the table laid out say
  // theirs again (O(laid-out rows), their nodes only).
  void _rowsRelabel() {
    // Data and group rows say their places (group rows: "Row n of m").
    for (final role in const [MzTableRowRole.data, MzTableRowRole.group]) {
      mzDataRowWhere(_sliver, role: role, (r) {
        r.markNeedsSemanticsUpdate();
        return false;
      });
    }
  }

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
      final world = child.transform == null
          ? child.rect
          : MatrixUtils.transformRect(child.transform!, child.rect);
      cell
        ..transform = null
        ..rect = world
        ..updateWith(
          config: SemanticsConfiguration()..role = .cell,
          childrenInInversePaintOrder: [child],
        );
      row
        ..transform = null
        ..rect = world
        ..updateWith(
          config: SemanticsConfiguration()
            ..role = .row
            ..isHidden = child.flagsCollection.isHidden,
          childrenInInversePaintOrder: [cell],
        );
      rows.add(row);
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
  /// The cell whose tooltip may show (§2.16).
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

  /// Height of the pinned footer and trailing rows below scrolling body rows.
  double get trailingPinnedExtent;

  /// Called when the table sliver enters or leaves the visible viewport.
  @protected
  void onSliverVisibilityChanged({required bool visible}) {}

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
  /// `RawTooltip` keyed by the tip (§2.16), made again on every build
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
        widget.tooltips != null || columnPlan.headerTips || hasStrips;
    Widget buildNode(BuildContext context, MzCellTip? shownTip, Widget child) {
      final fg = widget.foregroundBuilder;
      final headerTop = topExtent(filterRow: false);
      final hasRowSpans =
          widget.mergedCells?.mergesDown != null || columnPlan.spansRows;
      final spanAlign =
          theme.cellTheme.rowSpanAlignment ?? MzRowSpanAlignment.sticky;
      final useSpanOverlay = hasRowSpans && spanAlign != MzRowSpanAlignment.top;
      return MzTableNode(
        key: tableNodeKey,
        sliver: child,
        rowSpanAlignment: useSpanOverlay ? spanAlign : null,
        rowSpanTop: useSpanOverlay ? topExtent(leadingRows: leadRows) : 0,
        rowSpanBottom: useSpanOverlay ? trailingPinnedExtent : 0,
        rowSpanStamp: useSpanOverlay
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
        onVisibilityChanged: (visible) =>
            onSliverVisibilityChanged(visible: visible),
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
        // The table's node takes the keyboard focus (Tab lands on it),
        // focused while it holds it with no cell or row focused yet.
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
        onPointerEnter: kIsWeb
            ? (_) => onTablePointerPresence(inside: true)
            : null,
        onPointerExit: kIsWeb
            ? (_) => onTablePointerPresence(inside: false)
            : null,
        // The keys' box, the strips' labels, the collapsed body and
        // the resize handles.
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
        foregroundPinned: widget.header?.pinned ?? true,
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

/// The slot of the table's one cell tooltip (§2.16), over the painted part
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
    // Deeper than the row, as an overlay child is than its anchor: the
    // slot and its bubble lay out after the row in a frame.
    row?.redepthChild(this);
    // The row is not this slot's child: its size and transform are read
    // in a layout callback, as `OverlayPortal.overlayChildLayoutBuilder`
    // reads its child's.
    Rect? cellRect;
    var visible = false;
    final node = parent! as RenderMzTableNode;
    invokeLayoutCallback<BoxConstraints>((_) {
      if (row?.cellRectOf(id) case final rect?) {
        final r = MatrixUtils.transformRect(row!.getTransformTo(this), rect);
        cellRect = r;
        final bounds = row.role == .data
            ? (node.bodyViewport(ancestor: this, rowIndex: row.index) ??
                  (Offset.zero & size))
            : (Offset.zero & size);
        visible =
            r.bottom > bounds.top &&
            r.top < bounds.bottom &&
            r.right > bounds.left &&
            r.left < bounds.right;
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
