/// @docImport 'package:flutter/widgets.dart';
library;

import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:mz_slivers/src/layout/item_places.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';
import 'package:mz_slivers/src/render/render_parent_data.dart';

// Optional animation of layout changes (list ↔ grid ↔ masonry, column
// counts, spacing). Allocated lazily by [RenderMzSliver] only when a
// `layoutTransition` duration is configured, so non-transitioning slivers
// pay a single null reference.

/// Slides mounted, unpinned items from where they were painted before a layout
/// change to their new places (FLIP: lay out once at the final geometry, then
/// paint each item offset from its old position by a shrinking amount).
///
/// Every animation frame only repaints the sliver: no layout and no rebuild, so
/// heavy rows animate as cheaply as light ones. Items change size at once.
/// Items that were not mounted before the change slide in from where the old
/// layout placed them, and items that leave the viewport stay mounted until
/// they have slid out, so the whole visible set moves together.
///
/// The animation is driven by a [Ticker] from [_sliver]'s `vsync`, so it
/// pauses with [TickerMode] (an offstage route, an inactive tab) and stops
/// when the render object detaches. Hit testing, `applyPaintTransform` and
/// semantics follow the painted position ([offsetOf]).
@internal
final class MzLayoutTransition {
  MzLayoutTransition(this._sliver);

  final RenderMzSliverBase _sliver;

  /// Duration of the animation; null disables it.
  Duration? duration;

  /// Curve of the animation.
  Curve curve = Curves.easeInOut;

  Ticker? _ticker;
  Map<RenderBox, Offset>? _from;

  // Per-item offsets the transition adds to where each item paints.
  Map<RenderBox, Offset>? _shift;
  double _progress = 1;

  // The old layout's geometry, for items a layout transition mounts. Copied
  // because layouts update the arrays in place.
  MzItemPlaces? _oldPlaces;
  Float64List? _oldOffsets;
  Float64List? _oldExtents;
  Float64List? _oldCross;
  double _oldItemCross = 0;
  double _oldScrollOffset = 0;

  /// Updates the transition's [newDuration] and [newCurve].
  void configure(Duration? newDuration, Curve newCurve) {
    assert(
      newDuration == null || newDuration >= .zero,
      'layoutTransition.duration must not be negative',
    );
    duration = newDuration;
    if (newDuration == null || newDuration <= .zero) {
      curve = newCurve;
      _from = null;
      _releaseGeometry();
      if (active) _end();
      return;
    }
    if (newCurve != curve) {
      curve = newCurve;
      if (active) _sliver.markNeedsPaint();
    }
  }

  /// Moves the animation's ticker to [_sliver]'s new `vsync`, as
  /// [AnimationController.resync] does.
  void resyncVsync() {
    final old = _ticker;
    if (old == null) return;
    _ticker = _sliver.vsync.createTicker(_tick)..absorbTicker(old);
  }

  /// Whether a layout transition is sliding items right now.
  bool get active => _shift != null;

  /// Returns whether [child] must stay mounted and laid out because it is
  /// sliding.
  bool holds(RenderBox child) =>
      (_from?.containsKey(child) ?? false) ||
      (_shift?.containsKey(child) ?? false);

  /// The animation offset to add to [child]'s paint position.
  Offset offsetOf(RenderBox child) {
    final shift = _shift?[child];
    if (shift == null) return Offset.zero;
    return shift * (1 - curve.transform(_progress));
  }

  /// Records where the items are painted now, before a layout change.
  void capture() {
    if (duration == null ||
        duration! <= .zero ||
        !_sliver.attached ||
        _sliver.geometry == null) {
      return;
    }
    _from = {
      for (final (child, at) in _positions()) child: at + offsetOf(child),
    };
    final items = _sliver.items;
    _oldPlaces = items.places?.copy();
    _oldOffsets = _oldPlaces == null
        ? Float64List.fromList(items.naturalOffsets)
        : null;
    _oldExtents = _oldPlaces == null
        ? Float64List.fromList(items.extents)
        : null;
    _oldCross = items.uniformCrossAxis || _oldPlaces != null
        ? null
        : Float64List.fromList(items.crossOffsets);
    _oldItemCross = items.itemCrossOffset;
    _oldScrollOffset = _sliver.constraints.scrollOffset;
  }

  /// After the layout that applied the change: starts sliding each item from
  /// its recorded position.
  void start() {
    final from = _from;
    if (from == null) return;
    _from = null;
    final shift = <RenderBox, Offset>{};
    for (final (child, at) in _positions()) {
      final old = from[child] ?? _estimate(child);
      if (old != null && old != at) shift[child] = old - at;
    }
    _releaseGeometry();
    if (shift.isEmpty) {
      _shift = null;
      _ticker?.stop();
      return;
    }
    _shift = shift;
    _progress = 0;
    // Started inside a frame, the ticker counts from that frame, the one
    // that applied the change.
    final ticker = _ticker ??= _sliver.vsync.createTicker(_tick);
    if (ticker.isActive) ticker.stop();
    ticker.start();
  }

  Iterable<(RenderBox, Offset)> _positions() sync* {
    if (_sliver.geometry == null) return;
    final axis = _sliver.paintAxisDirection;
    final isVertical = _sliver.constraints.axis == .vertical;
    for (final child in _sliver.mountedChildren) {
      final pd = pdOf(child);
      if (pd.isPinned || pd.itemIndex < 0 || !child.hasSize) continue;
      final main = pd.mainAxisOffset - _sliver.constraints.scrollOffset;
      final extent = isVertical ? child.size.height : child.size.width;
      // Pass paintExtent 0 so reversed axes (AxisDirection.up / left) compute
      // -(main + extent), cancelling RenderViewport's trailing-edge shift when
      // paintExtent changes across the layout swap.
      yield (child, paintOrigin(axis, 0, main, extent, pd.crossAxisOffset));
    }
  }

  Offset? _estimate(RenderBox child) {
    final places = _oldPlaces;
    final offsets = _oldOffsets;
    final extents = _oldExtents;
    final i = pdOf(child).itemIndex;
    final count = places?.itemCount ?? offsets?.length ?? 0;
    if (i < 0 || i >= count) return null;
    final cross = _oldCross;
    final crossAt = places != null
        ? places.crossOffsetOf(i)
        : cross == null
        ? _oldItemCross
        : (i < cross.length ? cross[i] : 0.0);
    final main = (places?.offsetOf(i) ?? offsets![i]) - _oldScrollOffset;
    final extent = places?.extentAt(i) ?? extents![i];
    return paintOrigin(_sliver.paintAxisDirection, 0, main, extent, crossAt);
  }

  void _releaseGeometry() {
    _oldPlaces = null;
    _oldOffsets = null;
    _oldExtents = null;
    _oldCross = null;
  }

  void _tick(Duration elapsed) {
    final dur = duration;
    if (!_sliver.attached || _shift == null || dur == null) {
      _end();
      return;
    }
    _progress = dur.inMicroseconds <= 0
        ? 1
        : (elapsed.inMicroseconds / dur.inMicroseconds).clamp(0.0, 1.0);
    _sliver
      ..markNeedsPaint()
      // Semantics rects follow the painted position (applyPaintTransform).
      ..markNeedsSemanticsUpdate();
    if (_progress >= 1) _end();
  }

  // Ends the animation; items held only for it are dropped by a layout.
  void _end() {
    _ticker?.stop();
    _progress = 1;
    if (_shift == null) return;
    _shift = null;
    if (_sliver.attached) _sliver.markNeedsLayout();
  }

  void detach() {
    // A detached sliver paints nothing: the items land where they are.
    _ticker?.stop();
    _from = null;
    _shift = null;
    _progress = 1;
    _releaseGeometry();
  }

  void dispose() {
    detach();
    _ticker?.dispose();
    _ticker = null;
  }

  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    properties
      ..add(debugSetting('layoutTransitionDuration', duration))
      ..add(
        DiagnosticsProperty<Curve>(
          'layoutTransitionCurve',
          curve,
          defaultValue: Curves.easeInOut,
        ),
      )
      ..add(debugFlag('transitionActive', value: active));
  }
}
