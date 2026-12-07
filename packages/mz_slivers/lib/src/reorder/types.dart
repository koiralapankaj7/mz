/// @docImport 'package:mz_slivers/src/data/mz_sliver_child_delegate.dart';
/// @docImport 'package:mz_slivers/src/data/mz_sliver_item_kind.dart';
/// @docImport 'package:mz_slivers/src/reorder/config.dart';
/// @docImport 'package:mz_slivers/src/widgets/section_decoration.dart';
/// @docImport 'package:mz_slivers/src/widgets/sliver.dart';
library;

import 'dart:collection' show ListBase;
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_slivers/src/widgets/section_decoration.dart';

// ============================================================================
// Reorder — public types
// ============================================================================

/// Which edge of a drop-target item a drop lands on.
///
/// The edges are in item order, not on screen: [before] is the edge the
/// item shares with the item before it. Which side of the screen that is
/// depends on the list's axis direction, which [MzDropIndicator.paint]
/// receives so an indicator can draw on the right side.
///
/// Returned as part of [MzReorderTarget] and [MzReorderDrop].
enum MzDropEdge {
  /// The drop lands *before* the target item: on its top edge in a list
  /// that grows down, its left edge in a list that grows to the right.
  before,

  /// The drop lands *after* the target item: on its bottom edge in a list
  /// that grows down, its right edge in a list that grows to the right.
  after,

  /// Finger is over the middle of an item that accepts children — the drop
  /// moves the dragged item *into* the target (see
  /// [MzReorderConfig.allowDropInto]).
  onto,
}

/// The active drop target — where the indicator renders and where the
/// dragged item will land if released now.
///
/// Returned by [MzSliverState.currentTarget]. `null` when no drag is
/// in flight or when the proxy is over the source's own item (drop would
/// be a no-op).
@immutable
class MzReorderTarget {
  /// Creates a target descriptor.
  ///
  /// The [targetIndex] must not be negative.
  const MzReorderTarget({required this.targetIndex, required this.edge})
    : assert(targetIndex >= 0, 'targetIndex must not be negative');

  /// Item index the indicator decorates.
  final int targetIndex;

  /// Whether the drop lands before or after [targetIndex], or into it
  /// ([MzDropEdge.onto]).
  final MzDropEdge edge;

  @override
  bool operator ==(Object other) =>
      other is MzReorderTarget &&
      other.targetIndex == targetIndex &&
      other.edge == edge;

  @override
  int get hashCode => Object.hash(targetIndex, edge);

  @override
  String toString() => 'MzReorderTarget($targetIndex, $edge)';
}

/// The [length] item indices from [start], ascending, as an unmodifiable
/// list that holds none of them: the run of items a drag moves together
/// (a header's section, or a run [MzReorderConfig.dragSetOf] gives), made
/// and read in O(1) however many items it covers, as [MzReorderDrop.indices]
/// is shared by every drop of the drag. A [MzReorderConfig.dragSetOf] that
/// answers one is taken as it is (no copy or sort), and the drag follows
/// the run by its first and last items when the data changes under it.
final class MzIndexRange extends ListBase<int> {
  /// The indices from [start], [length] of them.
  MzIndexRange(this.start, this.length)
    : assert(start >= 0 && length >= 0, 'a range of item indices');

  /// The first index.
  final int start;

  /// The number of consecutive indices in this range.
  @override
  final int length;

  /// Always throws [UnsupportedError]; an [MzIndexRange] is unmodifiable.
  @override
  set length(int value) => throw UnsupportedError('An unmodifiable range');

  @override
  int operator [](int index) =>
      start + RangeError.checkValidIndex(index, this, null, length);

  @override
  void operator []=(int index, int value) =>
      throw UnsupportedError('An unmodifiable range');

  @override
  bool contains(Object? element) =>
      element is int && element >= start && element < start + length;
}

/// One drop, pending or committed, with everything the list knows about
/// where it lands: the items that move, the gap they land in, the items
/// around that gap and the section it belongs to.
///
/// Passed to [MzReorderConfig.onReorder] and [MzReorderConfig.canDropTo],
/// and returned by [MzSliverState.currentDrop]. All indices are item
/// indices of the list as it shows its rows when the drop is reported:
/// rows that changed under the drag are followed by their identity.
///
/// Like the indices of Flutter's [ReorderableList.onReorderItem], they are all
/// a drop carries: map an index to your own key from your data as it was
/// when the list showed it.
///
/// A drop *into* an item ([MzDropEdge.onto], see
/// [MzReorderConfig.allowDropInto]) reports the gap right after that item:
/// [beforeIndex] is the target, and [sectionIndex] the target when it
/// starts a section.
@immutable
class MzReorderDrop {
  /// Creates a drop description.
  ///
  /// The [indices] list must not be empty (Dart forbids calling
  /// `List.isNotEmpty` in a `const` constructor initializer).
  const MzReorderDrop({
    required this.fromIndex,
    required this.indices,
    required this.insertIndex,
    required this.toIndex,
    required this.edge,
    this.intoIndex,
    this.beforeIndex,
    this.afterIndex,
    this.sectionIndex,
  }) : assert(fromIndex >= 0, 'fromIndex must not be negative'),
       assert(insertIndex >= 0, 'insertIndex must not be negative'),
       assert(toIndex >= 0, 'toIndex must not be negative'),
       assert(
         (intoIndex != null) == (edge == MzDropEdge.onto),
         'intoIndex must be non-null if and only if edge is MzDropEdge.onto',
       );

  /// The item the pointer picked up.
  final int fromIndex;

  /// Every item that moves, in ascending order, [fromIndex] included: one
  /// item, a dragged header's whole section
  /// ([MzReorderConfig.headerDragMovesSection]) or the items
  /// [MzReorderConfig.dragSetOf] chose.
  ///
  /// The list the controller passes is unmodifiable: it is the drag's own
  /// set, shared with every drop it reports; a run of items (a section, a
  /// run [MzReorderConfig.dragSetOf] gave) is an [MzIndexRange].
  final List<int> indices;

  /// The gap the items land in, counted before they are taken out: they
  /// end up between the items now at `insertIndex - 1` and `insertIndex`.
  final int insertIndex;

  /// Where the first moved item ends up, counted with every moved item
  /// taken out: remove [indices], then insert them, in order, at
  /// [toIndex]. For a single item, `list.insert(toIndex,
  /// list.removeAt(fromIndex))` moves it.
  final int toIndex;

  /// [MzDropEdge.onto] for a drop into [intoIndex]; otherwise which edge
  /// of the item next to the gap the indicator marks.
  final MzDropEdge edge;

  /// The item dropped into ([MzReorderConfig.allowDropInto]); null for a drop
  /// between items.
  final int? intoIndex;

  /// The nearest item before the gap that does not move, or null when the
  /// items land at the start.
  final int? beforeIndex;

  /// The nearest item after the gap that does not move, or null when the
  /// items land at the end.
  final int? afterIndex;

  /// The section start (a header, pinned or not) whose
  /// section the items land in, or null at top level. When the picked item
  /// starts a section itself, the nearest section start shallower than
  /// it: the section it becomes part of.
  final int? sectionIndex;

  /// How many items move.
  int get count => indices.length;

  /// Whether this is a drop into [intoIndex] rather than between items.
  bool get isInto => intoIndex != null;

  /// Whether the drop leaves the order as it is: a contiguous run of
  /// items dropped back where it was (never for a drop into an item).
  bool get isNoOp {
    if (intoIndex != null || indices.isEmpty) return false;
    final first = indices.first;
    return indices.last - first == indices.length - 1 && toIndex == first;
  }

  @override
  bool operator ==(Object other) =>
      other is MzReorderDrop &&
      other.fromIndex == fromIndex &&
      listEquals(other.indices, indices) &&
      other.insertIndex == insertIndex &&
      other.toIndex == toIndex &&
      other.edge == edge &&
      other.intoIndex == intoIndex &&
      other.beforeIndex == beforeIndex &&
      other.afterIndex == afterIndex &&
      other.sectionIndex == sectionIndex;

  @override
  int get hashCode => Object.hash(
    fromIndex,
    // O(1): equal lists have equal ends and lengths.
    (indices.length, indices.firstOrNull, indices.lastOrNull),
    insertIndex,
    toIndex,
    edge,
    intoIndex,
    beforeIndex,
    afterIndex,
    sectionIndex,
  );

  @override
  String toString() =>
      'MzReorderDrop(from: $fromIndex, indices: $indices, insert: '
      '$insertIndex, to: $toIndex, $edge'
      '${intoIndex == null ? '' : ', into: $intoIndex'}, before: '
      '$beforeIndex, after: $afterIndex, section: $sectionIndex)';
}

/// How a move ended, for [MzReorderConfig.onReorderEnd]: the item it
/// started from, the drop it committed ([drop], as [MzReorderConfig.onReorder]
/// received it just before; null when nothing moved) and whether it was
/// [cancelled] (Escape, a cancelled pointer, `MzSliverState.cancelReorder`).
///
/// A move that is neither [dropped] nor [cancelled] ended where it
/// started.
@immutable
class MzReorderEnd {
  /// The end of the move of the item at [fromIndex].
  const MzReorderEnd({
    required this.fromIndex,
    this.drop,
    this.cancelled = false,
  }) : assert(fromIndex >= 0, 'fromIndex must not be negative'),
       assert(drop == null || !cancelled, 'A cancelled move drops nothing.');

  /// The index of the item the move picked up.
  final int fromIndex;

  /// The committed drop; null when nothing moved.
  final MzReorderDrop? drop;

  /// Whether the move was cancelled.
  final bool cancelled;

  /// Whether the move committed a drop.
  bool get dropped => drop != null;

  @override
  bool operator ==(Object other) =>
      other is MzReorderEnd &&
      other.fromIndex == fromIndex &&
      other.drop == drop &&
      other.cancelled == cancelled;

  @override
  int get hashCode => Object.hash(fromIndex, drop, cancelled);

  @override
  String toString() =>
      'MzReorderEnd(from: $fromIndex, '
      '${cancelled
          ? 'cancelled'
          : drop == null
          ? 'in place'
          : 'drop: $drop'})';
}

/// Signature for [MzReorderConfig.onReorderEnd].
typedef MzReorderEndCallback = void Function(MzReorderEnd end);

/// Signature for [MzReorderConfig.onReorder] and
/// [MzReorderConfig.onReorderUpdate]: called with a drop.
typedef MzReorderDropCallback = void Function(MzReorderDrop drop);

/// Signature for [MzReorderConfig.canDropTo]: whether a drop may land
/// where [drop] describes.
typedef MzReorderDropPredicate = bool Function(MzReorderDrop drop);

/// Signature for [MzReorderConfig.dragSetOf]: the items that move together
/// when the item at [index] is picked up.
typedef MzReorderDragSetResolver = List<int> Function(int index);

/// Signature for [MzReorderConfig.sectionDropIndicator]: the indicator
/// painted over the section described by [section] while a drag would land in
/// it, or null for none.
typedef MzSectionDropIndicatorResolver =
    MzDropIndicator? Function(MzSectionInfo section);

/// Signature for [MzReorderConfig.canDrag]: whether the item at [index]
/// may be picked up.
///
/// Called once when the user attempts to start a drag. Return `false` to
/// veto the pickup; the gesture is then released without firing any
/// reorder callbacks.
///
/// Common pattern — items reorder, headers stay put:
///
/// ```dart
/// canDrag: (index) => rows.isItem(index),
/// ```
///
/// By default (when `canDrag` is null), unpinned items and headers can be
/// dragged while pinned footers cannot; pass `canDrag` to override which items
/// may be picked up.
typedef MzReorderDragPredicate = bool Function(int index);

/// Signature for [MzReorderConfig.canMoveTo]: whether a keyboard or
/// screen-reader move may take the item at [fromIndex] to [toIndex].
typedef MzReorderMovePredicate = bool Function(int fromIndex, int toIndex);

/// Signature for [MzReorderConfig.rangeOf]: the items the item at [index]
/// may move among, as `(start, end)` (end exclusive), or null for the whole
/// list.
typedef MzReorderRangeResolver = (int start, int end)? Function(int index);

/// Drop-indicator paint API.
///
/// Runs at the **renderer** level — moving the indicator between drop
/// targets costs one `markNeedsPaint` call, with no `item.build()`
/// rebuilds. Subclass and override [paint] to draw a custom indicator.
///
/// Subclasses should be immutable and implement `==` and `hashCode`: the
/// list repaints only when the indicator it is given is not equal to the
/// one it has.
///
/// Built-in implementations:
///
///   * [MzLineDropIndicator] — a thin colored line on the drop edge (1-D
///     layouts).
///   * [MzHighlightDropIndicator] — a tinted rectangle filling the cell
///     (2-D layouts).
///   * [MzSectionDropIndicator] — a tint and outline over a whole section
///     ([MzReorderConfig.sectionDropIndicator]).
@immutable
abstract class MzDropIndicator {
  /// Const base constructor.
  const MzDropIndicator();

  /// Paints the indicator on [canvas].
  ///
  ///   * [itemRect] — the target item's painted bounds in the current
  ///     `PaintingContext`'s coordinates (already includes any reorder
  ///     displacement applied to the item).
  ///   * [edge] — which edge of the item, in item order, the drop will
  ///     land on. Useful for line indicators; full-cell indicators can
  ///     ignore it.
  ///   * [axisDirection] — the direction in which item indices grow on
  ///     screen, with the sliver's growth direction applied. Resolves
  ///     [edge] to a side of [itemRect]: [MzDropEdge.before] is the top
  ///     edge for [AxisDirection.down], the bottom edge for
  ///     [AxisDirection.up], the left edge for [AxisDirection.right] and
  ///     the right edge for [AxisDirection.left].
  void paint(
    Canvas canvas,
    Rect itemRect,
    MzDropEdge edge,
    AxisDirection axisDirection,
  );

  /// Paints the indicator where the list knows the [devicePixelRatio]. The
  /// list calls this rather than [paint], with [itemRect]'s edges already
  /// on device pixels.
  ///
  /// The default calls [paint]. Override it to keep thin strokes crisp:
  /// a stroke whose edges fall between device pixels is anti-aliased
  /// across the pixels it touches, so it looks lighter or heavier
  /// depending on where the item sits.
  void paintAligned(
    Canvas canvas,
    Rect itemRect,
    MzDropEdge edge,
    AxisDirection axisDirection,
    double devicePixelRatio,
  ) => paint(canvas, itemRect, edge, axisDirection);
}

/// [value], in logical pixels from a canvas origin on a device pixel,
/// moved to the nearest device pixel boundary at [ratio].
double _snapToDevicePixel(double value, double ratio) =>
    (value * ratio).roundToDouble() / ratio;

/// [rect] with its edges moved to the nearest device pixel boundaries at
/// [ratio].
@internal
Rect snapRectToDevicePixels(Rect rect, double ratio) => Rect.fromLTRB(
  _snapToDevicePixel(rect.left, ratio),
  _snapToDevicePixel(rect.top, ratio),
  _snapToDevicePixel(rect.right, ratio),
  _snapToDevicePixel(rect.bottom, ratio),
);

/// Default 1-D indicator — a thin colored line on the drop edge.
///
/// The line runs across the item, on the side of [MzDropIndicator.paint]'s
/// `itemRect` that the drop edge and the axis direction resolve to: a
/// horizontal line in a vertical list, a vertical line in a horizontal
/// one.
class MzLineDropIndicator extends MzDropIndicator {
  /// Creates a line indicator.
  ///
  ///   * [color] — line color. Defaults to a Material blue.
  ///   * [thickness] — line thickness in logical pixels. Defaults to `2`;
  ///     must be greater than zero.
  const MzLineDropIndicator({
    this.color = const Color(0xFF1565C0),
    this.thickness = 2,
  }) : assert(
         thickness > 0 && thickness < double.infinity,
         'thickness must be finite and greater than zero',
       );

  /// Line color.
  final Color color;

  /// Line thickness in logical pixels.
  final double thickness;

  @override
  void paint(
    Canvas canvas,
    Rect itemRect,
    MzDropEdge edge,
    AxisDirection axisDirection,
  ) => _paintLine(canvas, itemRect, edge, axisDirection, thickness, null);

  /// Draws the line a whole number of device pixels thick (at least one)
  /// with both edges on device pixels, so it has the same weight on every
  /// row whatever the item's fractional position.
  @override
  void paintAligned(
    Canvas canvas,
    Rect itemRect,
    MzDropEdge edge,
    AxisDirection axisDirection,
    double devicePixelRatio,
  ) {
    final pixels = math.max(1, (thickness * devicePixelRatio).round());
    _paintLine(
      canvas,
      itemRect,
      edge,
      axisDirection,
      pixels / devicePixelRatio,
      devicePixelRatio,
    );
  }

  void _paintLine(
    Canvas canvas,
    Rect itemRect,
    MzDropEdge edge,
    AxisDirection axisDirection,
    double thickness,
    double? ratio,
  ) {
    final paint = Paint()..color = color;
    if (edge == .onto) {
      canvas.drawRect(
        itemRect.deflate(thickness / 2),
        paint
          ..style = .stroke
          ..strokeWidth = thickness,
      );
      return;
    }
    final leading = edge == .before;
    final pos = switch (axisDirection) {
      .down => leading ? itemRect.top : itemRect.bottom,
      .up => leading ? itemRect.bottom : itemRect.top,
      .right => leading ? itemRect.left : itemRect.right,
      .left => leading ? itemRect.right : itemRect.left,
    };
    var start = pos - thickness / 2;
    if (ratio != null) start = _snapToDevicePixel(start, ratio);
    final line = axisDirectionToAxis(axisDirection) == .vertical
        ? Rect.fromLTWH(itemRect.left, start, itemRect.width, thickness)
        : Rect.fromLTWH(start, itemRect.top, thickness, itemRect.height);
    canvas.drawRect(line, paint);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzLineDropIndicator &&
          other.runtimeType == runtimeType &&
          other.color == color &&
          other.thickness == thickness);

  @override
  int get hashCode => Object.hash(color, thickness);
}

/// Default 2-D indicator — a tinted rectangle filling the cell.
///
/// More natural than a line on grid tiles, where "before" / "after" don't
/// map cleanly to a single screen axis.
class MzHighlightDropIndicator extends MzDropIndicator {
  /// Creates a highlight indicator.
  ///
  /// [color] is the fill color. Defaults to a translucent Material blue.
  const MzHighlightDropIndicator({this.color = const Color(0x331565C0)});

  /// Fill color.
  final Color color;

  @override
  void paint(
    Canvas canvas,
    Rect itemRect,
    MzDropEdge edge,
    AxisDirection axisDirection,
  ) => canvas.drawRect(itemRect, Paint()..color = color);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzHighlightDropIndicator &&
          other.runtimeType == runtimeType &&
          other.color == color);

  @override
  int get hashCode => color.hashCode;
}

/// Which part of a section an [MzSectionDropIndicator] covers.
enum MzSectionDropArea {
  /// The whole section, edge to edge: its header, rows and footer.
  section,

  /// The section's decorated part ([MzSectionDecoration]): without the
  /// header or footer the decoration leaves out, inside its margin, and
  /// with a [BoxDecoration]'s corner radius. The whole section when it
  /// has no decoration.
  decoration,
}

/// A tint and an optional outline over a section, for
/// [MzReorderConfig.sectionDropIndicator]: shows which section a drag
/// would land in while it hovers.
///
/// Painted over the section's scrolling rows and under pinned headers, so
/// keep [color] translucent.
class MzSectionDropIndicator extends MzDropIndicator {
  /// Creates a section highlight.
  ///
  /// The [borderWidth], [radius] and [inset] must not be negative.
  const MzSectionDropIndicator({
    this.color = const Color(0x141565C0),
    this.borderColor = const Color(0xFF1565C0),
    this.borderWidth = 1.5,
    this.radius = 6,
    this.inset = 1,
    this.area = MzSectionDropArea.section,
  }) : assert(
         borderWidth >= 0 && borderWidth < double.infinity,
         'borderWidth must be finite and not negative',
       ),
       assert(
         radius >= 0 && radius < double.infinity,
         'radius must be finite and not negative',
       ),
       assert(
         inset >= 0 && inset < double.infinity,
         'inset must be finite and not negative',
       );

  /// Fill color; transparent paints no fill.
  final Color color;

  /// Outline color; null paints no outline.
  final Color? borderColor;

  /// Outline width in logical pixels.
  final double borderWidth;

  /// Corner radius of the fill and the outline. Over a decorated part
  /// ([MzSectionDropArea.decoration]) a [BoxDecoration]'s own corner
  /// radius replaces it.
  final double radius;

  /// How far the highlight sits inside the section's edges.
  final double inset;

  /// The part of the section it covers: all of it (default) or only its
  /// decorated part.
  final MzSectionDropArea area;

  @override
  void paint(
    Canvas canvas,
    Rect itemRect,
    MzDropEdge edge,
    AxisDirection axisDirection,
  ) => paintSection(canvas, itemRect);

  /// Paints over [rect], with [borderRadius] for its corners when given
  /// (the decorated part's shape), else [radius].
  void paintSection(Canvas canvas, Rect rect, {BorderRadius? borderRadius}) {
    final inner = rect.deflate(inset + borderWidth / 2);
    if (inner.isEmpty) return;
    final shape = borderRadius == null
        ? RRect.fromRectAndRadius(inner, Radius.circular(radius))
        : borderRadius.toRRect(inner);
    if (color.a != 0) canvas.drawRRect(shape, Paint()..color = color);
    if (borderColor case final border? when borderWidth > 0) {
      canvas.drawRRect(
        shape,
        Paint()
          ..color = border
          ..style = PaintingStyle.stroke
          ..strokeWidth = borderWidth,
      );
    }
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzSectionDropIndicator &&
          other.runtimeType == runtimeType &&
          other.color == color &&
          other.borderColor == borderColor &&
          other.borderWidth == borderWidth &&
          other.radius == radius &&
          other.inset == inset &&
          other.area == area);

  @override
  int get hashCode =>
      Object.hash(color, borderColor, borderWidth, radius, inset, area);
}

/// Drag lifecycle events.
///
/// Passed to [MzReorderSemanticAnnouncer] so screen readers can narrate
/// the interaction, following the WAI-ARIA drag-and-drop guidance: what
/// was picked up, where it would land as the target changes, and the
/// outcome. Announcements are built and sent only while assistive
/// technology is on (`SemanticsBinding.semanticsEnabled`).
enum MzReorderSemanticEvent {
  /// Drag has just started — the user picked up an item.
  ///
  /// Not sent for [MzSliverState.moveItem] and
  /// [MzSliverState.moveSection] (the screen-reader move actions),
  /// which announce only the [drop].
  pickup,

  /// A pointer drag's drop target changed and then held still for half a
  /// second: the destination is where a drop now would put the picked
  /// item (the source's own index when it would not move). Sweeping across
  /// rows announces only where the pointer rests, and only when that
  /// differs from the last announced position. Not sent while hovering a
  /// item to drop into.
  move,

  /// The dragged item was released. The destination is where the picked
  /// item now is, or the item dropped into; a drop back on its own place,
  /// which moves nothing, announces the source's own index.
  ///
  /// For a single item the destination is `onReorder`'s `to`. When the drag
  /// moves several items ([MzReorderConfig.dragSetOf]), it is the picked
  /// item's index after the move, which differs from
  /// [MzReorderDrop.toIndex] (where the first moved item lands) when moved
  /// items come before the picked one.
  drop,

  /// Drag was cancelled — by Escape, by gesture cancellation or by
  /// [MzSliverState.cancelReorder]. Nothing moved.
  cancel,
}

/// Builds the screen-reader announcement string for a drag lifecycle event.
///
/// Receives the [event] kind, the [sourceIndex] (item being dragged), and
/// [destinationIndex] (set on [MzReorderSemanticEvent.move] and
/// [MzReorderSemanticEvent.drop]; `null` otherwise).
///
/// Both indices are item indices, so they count headers, footers and
/// loose headers. An announcement that speaks a position to the user
/// (such as [MzReorderConfig.englishAnnouncements]) counts them too; map
/// the index to the user's own numbering when that differs.
///
/// The announcement is sent in the text direction of the dragged item's
/// [Directionality].
///
/// Return `null` or an empty string to skip the announcement for a given
/// event.
///
/// {@tool snippet}
/// Wire to localised strings:
///
/// ```dart
/// MzReorderConfig(
///   onReorder: _onReorder,
///   semanticAnnouncementBuilder: (event, sourceIndex, destinationIndex) {
///     final loc = MaterialLocalizations.of(context);
///     return switch (event) {
///       MzReorderSemanticEvent.pickup => 'Picked up item $sourceIndex',
///       MzReorderSemanticEvent.move =>
///         'Moving to position ${destinationIndex! + 1}',
///       MzReorderSemanticEvent.drop =>
///         'Moved to position ${destinationIndex! + 1}',
///       MzReorderSemanticEvent.cancel => loc.cancelButtonLabel,
///     };
///   },
/// )
/// ```
/// {@end-tool}
typedef MzReorderSemanticAnnouncer =
    String? Function(
      MzReorderSemanticEvent event,
      int sourceIndex,
      int? destinationIndex,
    );
