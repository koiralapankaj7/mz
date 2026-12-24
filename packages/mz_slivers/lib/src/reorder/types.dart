/// @docImport 'package:flutter/semantics.dart';
/// @docImport 'package:mz_slivers/src/data/mz_sliver_child_delegate.dart';
/// @docImport 'package:mz_slivers/src/data/mz_sliver_item_kind.dart';
/// @docImport 'package:mz_slivers/src/reorder/config.dart';
/// @docImport 'package:mz_slivers/src/reorder/handle.dart';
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

/// How a press picks an item up to move it.
///
/// Returned by [MzReorderableItemInfo.pickupOf].
enum MzItemPickup {
  /// Once the item was held for a moment: the long press of the item, or an
  /// [MzDragHandle] with [MzDragHandle.longPress].
  longPress,

  /// As soon as the pointer moves: an [MzDragHandle].
  drag,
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

/// Unmodifiable O(1)-memory list view representing [length] consecutive
/// ascending item indices starting at [start].
///
/// Represents contiguous multi-item moves (such as a dragged header's section
/// or a contiguous run returned by [MzReorderConfig.dragSetOf]) without
/// allocating an element-per-index list. When [MzReorderConfig.dragSetOf]
/// returns an [MzIndexRange], the engine uses it directly without copying or
/// sorting and tracks the run by its first and last items across data updates.
final class MzIndexRange extends ListBase<int> {
  /// Creates an [MzIndexRange] of [length] indices starting at [start].
  ///
  /// Both [start] and [length] must be non-negative.
  MzIndexRange(this.start, this.length)
    : assert(start >= 0 && length >= 0, 'a range of item indices');

  /// First index in this range.
  final int start;

  /// Number of consecutive indices in this range.
  @override
  final int length;

  /// Always throws [UnsupportedError] because an [MzIndexRange] is
  /// unmodifiable.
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

/// Description of a pending or committed reorder drop, including moved items,
/// target gap, surrounding neighbors, and enclosing section.
///
/// Passed to [MzReorderConfig.onReorder], [MzReorderConfig.onReorderUpdate],
/// and [MzReorderConfig.canDropTo], and returned by
/// [MzSliverState.currentDrop]. Indices reflect the sliver's current layout at
/// the time of the report; rows reordered by data updates mid-drag are tracked
/// by key.
///
/// A drop *into* an item ([MzDropEdge.onto], see
/// [MzReorderConfig.allowDropInto]) reports the gap immediately after that
/// item: [beforeIndex] equals [intoIndex], and [sectionIndex] equals
/// [intoIndex] when the target opens a section.
@immutable
class MzReorderDrop {
  /// Creates an [MzReorderDrop].
  ///
  /// [fromIndex], [insertIndex], and [toIndex] must be non-negative,
  /// [indices] must be non-empty, and [intoIndex] must be non-null if and only
  /// if [edge] is [MzDropEdge.onto].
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
       ),
       assert(
         (intoIndex ?? 0) >= 0 &&
             (beforeIndex ?? 0) >= 0 &&
             (afterIndex ?? 0) >= 0 &&
             (sectionIndex ?? 0) >= 0,
         'optional drop indices must not be negative',
       );

  /// Index of the primary item picked up by the drag or move.
  final int fromIndex;

  /// Ascending list of every item index moved by this drop, including
  /// [fromIndex].
  ///
  /// Unmodifiable when produced by the sliver; contiguous runs (such as a
  /// section moved via [MzReorderConfig.headerDragMovesSection]) are
  /// represented as an [MzIndexRange].
  final List<int> indices;

  /// Gap index before removing moved items (between `insertIndex - 1` and
  /// `insertIndex`).
  final int insertIndex;

  /// Insertion index for the first moved item *after* removing all [indices].
  ///
  /// For a single item, `list.insert(toIndex, list.removeAt(fromIndex))`
  /// applies the move directly.
  final int toIndex;

  /// Edge of the target item decorated by the indicator, or [MzDropEdge.onto]
  /// for a drop into [intoIndex].
  final MzDropEdge edge;

  /// Index of the item dropped into when [MzReorderConfig.allowDropInto] is
  /// enabled, or `null` for a drop between items.
  final int? intoIndex;

  /// Nearest unmoved item index preceding the drop gap, or `null` at the start
  /// of the list.
  final int? beforeIndex;

  /// Nearest unmoved item index following the drop gap, or `null` at the end
  /// of the list.
  final int? afterIndex;

  /// Index of the section start (header or loose header) enclosing the drop
  /// target, or `null` at top level.
  ///
  /// When the picked item starts a section itself, refers to the nearest
  /// shallower enclosing section start.
  final int? sectionIndex;

  /// Number of items moved by this drop.
  int get count => indices.length;

  /// Whether this drop targets an item ([intoIndex] is non-null) rather than a
  /// gap between items.
  bool get isInto => intoIndex != null;

  /// Whether committing this drop leaves item order unchanged.
  ///
  /// Always `false` for drops into an item ([isInto]).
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

/// Outcome of a finished reorder move, passed to
/// [MzReorderConfig.onReorderEnd].
///
/// Reports the picked item's [fromIndex], the committed [drop] (`null` when
/// nothing moved), and whether the move was [cancelled] (via Escape, a
/// canceled pointer, or [MzSliverState.cancelReorder]). A move that is neither
/// [dropped] nor [cancelled] ended back at its starting position.
@immutable
class MzReorderEnd {
  /// Creates an [MzReorderEnd] for a move originating at [fromIndex].
  ///
  /// [fromIndex] must be non-negative, and [drop] must be `null` when
  /// [cancelled] is `true`.
  const MzReorderEnd({
    required this.fromIndex,
    this.drop,
    this.cancelled = false,
  }) : assert(fromIndex >= 0, 'fromIndex must not be negative'),
       assert(drop == null || !cancelled, 'A cancelled move drops nothing.');

  /// Index of the item picked up at the start of the move.
  final int fromIndex;

  /// Committed drop payload, or `null` when nothing moved.
  final MzReorderDrop? drop;

  /// Whether the move was canceled rather than released normally.
  ///
  /// Defaults to `false`.
  final bool cancelled;

  /// Whether the move committed a non-null [drop].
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

/// Signature for [MzReorderConfig.sectionDropIndicator], returning the
/// indicator painted over [section] while a drag hovers over it, or `null` for
/// none.
typedef MzSectionDropIndicatorResolver = MzDropIndicator? Function(
  MzSectionInfo section,
);

/// Signature for [MzReorderConfig.canDrag], returning whether the item at
/// [index] may be picked up.
///
/// Called once when a drag pickup is attempted; returning `false` vetoes the
/// pickup without firing any reorder callbacks.
///
/// ```dart
/// canDrag: (index) => rows.isItem(index),
/// ```
///
/// When `null`, unpinned items and headers are draggable while pinned footers
/// stay fixed.
typedef MzReorderDragPredicate = bool Function(int index);

/// Signature for [MzReorderConfig.canMoveTo], returning whether a keyboard or
/// screen-reader move may take the item at [fromIndex] to [toIndex].
typedef MzReorderMovePredicate = bool Function(int fromIndex, int toIndex);

/// Signature for [MzReorderConfig.rangeOf], returning the `(start, end)`
/// index range (end exclusive) within which the item at [index] may move, or
/// `null` for the whole list.
typedef MzReorderRangeResolver = (int start, int end)? Function(int index);

/// Base interface for renderer-level drop indicators painted during a reorder
/// drag.
///
/// Moving the indicator between targets triggers only `markNeedsPaint`,
/// without rebuilding item widgets. Custom indicators subclass
/// [MzDropIndicator], implement [paint], and should be immutable with value
/// equality (`==` and `hashCode`) so repaints occur only on real changes.
///
/// Built-in implementations:
///
///  * [MzLineDropIndicator], which paints a thin line along the target edge
///    for single-axis layouts.
///  * [MzHighlightDropIndicator], which fills the target cell for 2-D layouts.
///  * [MzSectionDropIndicator], which tints and outlines a whole section for
///    [MzReorderConfig.sectionDropIndicator].
@immutable
abstract class MzDropIndicator {
  /// Creates an [MzDropIndicator] for const subclasses.
  const MzDropIndicator();

  /// Paints the indicator on [canvas] for a target at [itemRect].
  ///
  /// [itemRect] is the target item's painted bounds (including any active
  /// displacement) in the current [PaintingContext]'s coordinate space.
  /// [edge] identifies which side of the item in item order receives the drop,
  /// resolved to screen edges using [axisDirection] ([MzDropEdge.before] maps
  /// to top for [AxisDirection.down], bottom for [AxisDirection.up], left for
  /// [AxisDirection.right], and right for [AxisDirection.left]).
  void paint(
    Canvas canvas,
    Rect itemRect,
    MzDropEdge edge,
    AxisDirection axisDirection,
  );

  /// Paints the indicator with knowledge of the viewport's
  /// [devicePixelRatio].
  ///
  /// Called by the sliver instead of [paint] with [itemRect] edges snapped to
  /// device pixels. Defaults to calling [paint]; subclasses drawing thin
  /// strokes may override this to keep stroke widths aligned to physical
  /// pixels.
  void paintAligned(
    Canvas canvas,
    Rect itemRect,
    MzDropEdge edge,
    AxisDirection axisDirection,
    double devicePixelRatio,
  ) => paint(canvas, itemRect, edge, axisDirection);
}

// Snaps value (in logical pixels) to the nearest device pixel boundary.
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

/// Default single-axis drop indicator painting a thin colored line along the
/// drop edge (or an outline for [MzDropEdge.onto]).
class MzLineDropIndicator extends MzDropIndicator {
  /// Creates an [MzLineDropIndicator].
  ///
  /// [thickness] must be finite and greater than zero.
  const MzLineDropIndicator({
    this.color = const Color(0xFF1565C0),
    this.thickness = 2,
  }) : assert(
         thickness > 0 && thickness < double.infinity,
         'thickness must be finite and greater than zero',
       );

  /// Line color.
  ///
  /// Defaults to `Color(0xFF1565C0)`.
  final Color color;

  /// Line thickness in logical pixels.
  ///
  /// Defaults to `2.0`.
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
    if (!devicePixelRatio.isFinite || devicePixelRatio <= 0) {
      paint(canvas, itemRect, edge, axisDirection);
      return;
    }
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
      final rect = itemRect.deflate(thickness / 2);
      if (rect.isEmpty) return;
      canvas.drawRect(
        rect,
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

/// Default 2-D drop indicator painting a tinted rectangle over the target
/// cell.
class MzHighlightDropIndicator extends MzDropIndicator {
  /// Creates an [MzHighlightDropIndicator] with [color].
  const MzHighlightDropIndicator({this.color = const Color(0x331565C0)});

  /// Translucent fill color.
  ///
  /// Defaults to `Color(0x331565C0)`.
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

  /// The section's decorated region ([MzSectionDecoration]).
  ///
  /// Excludes any header or footer omitted by the decoration, sits inside its
  /// margin, and adopts a [BoxDecoration]'s corner radius. Falls back to the
  /// entire section when the section has no decoration.
  decoration,
}

/// Section highlight painting a translucent tint and optional outline over the
/// hovered drop section, used by [MzReorderConfig.sectionDropIndicator].
///
/// Painted above the section's scrolling rows and beneath pinned headers;
/// translucent [color] values keep underlying rows visible.
class MzSectionDropIndicator extends MzDropIndicator {
  /// Creates an [MzSectionDropIndicator].
  ///
  /// [borderWidth], [radius], and [inset] must be finite and non-negative.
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

  /// Fill color; a fully transparent color skips painting the fill.
  ///
  /// Defaults to `Color(0x141565C0)`.
  final Color color;

  /// Outline stroke color, or `null` to omit the outline.
  ///
  /// Defaults to `Color(0xFF1565C0)`.
  final Color? borderColor;

  /// Outline stroke width in logical pixels.
  ///
  /// Defaults to `1.5`.
  final double borderWidth;

  /// Corner radius in logical pixels for the fill and outline.
  ///
  /// Over a decorated section ([MzSectionDropArea.decoration]), the section's
  /// [BoxDecoration.borderRadius] overrides this radius. Defaults to `6.0`.
  final double radius;

  /// Inset in logical pixels from the section's edges.
  ///
  /// Defaults to `1.0`.
  final double inset;

  /// Region of the section covered by this highlight.
  ///
  /// Defaults to [MzSectionDropArea.section].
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
/// technology is on ([SemanticsBinding.semanticsEnabled]).
enum MzReorderSemanticEvent {
  /// Drag has started — the user picked up an item.
  ///
  /// Not sent for [MzSliverState.moveItem] and
  /// [MzSliverState.moveSection] (the screen-reader move actions),
  /// which announce only the [drop].
  pickup,

  /// A pointer drag's drop target changed and held still for half a second.
  ///
  /// The destination is where a drop now would place the picked item (the
  /// source's own index when it would not move). Sweeping across rows
  /// announces only where the pointer rests, and only when that differs from
  /// the last announced position. Not sent while hovering over an item to drop
  /// into.
  move,

  /// The dragged item was released.
  ///
  /// The destination is where the picked item now is, or the item dropped
  /// into; a drop back in its original place moves nothing and announces the
  /// source's own index.
  ///
  /// For a single item, the destination is [MzReorderDrop.toIndex]. When the
  /// drag moves several items ([MzReorderConfig.dragSetOf]), it is the picked
  /// item's index after the move, which differs from [MzReorderDrop.toIndex]
  /// (where the first moved item lands) when moved items precede the picked
  /// one.
  drop,

  /// Drag was canceled via Escape, gesture cancellation, or
  /// [MzSliverState.cancelReorder], leaving item order unchanged.
  cancel,
}

/// Signature for building screen-reader announcement strings for reorder
/// lifecycle events.
///
/// Receives the [event] kind, the [sourceIndex] of the dragged item, and
/// [destinationIndex] (non-null for [MzReorderSemanticEvent.move] and
/// [MzReorderSemanticEvent.drop], `null` otherwise). Both indices include
/// headers, footers, and loose headers. Announcements are sent using the
/// dragged item's [Directionality]; returning `null` or an empty string skips
/// announcing that event.
///
/// Wiring localized announcement strings:
///
/// ```dart
/// MzReorderConfig(
///   onReorder: _onReorder,
///   semanticAnnouncementBuilder: (event, sourceIndex, destinationIndex) {
///     return switch (event) {
///       MzReorderSemanticEvent.pickup => 'Picked up item ${sourceIndex + 1}',
///       MzReorderSemanticEvent.move =>
///         'Moving to position ${destinationIndex! + 1}',
///       MzReorderSemanticEvent.drop =>
///         'Moved to position ${destinationIndex! + 1}',
///       MzReorderSemanticEvent.cancel => 'Reorder canceled',
///     };
///   },
/// )
/// ```
typedef MzReorderSemanticAnnouncer = String? Function(
  MzReorderSemanticEvent event,
  int sourceIndex,
  int? destinationIndex,
);
