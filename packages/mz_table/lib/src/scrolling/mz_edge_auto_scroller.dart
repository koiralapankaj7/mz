import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

// ============================================================================
// Edge auto-scroll of a table's drags: a column move, a cell
// range and the fill handle held near an edge of what they scroll.
// ============================================================================

/// How far past the pointer a drag reaches, each way, when it has no box
/// of its own (a column's feedback under the pointer, a range's corner):
/// half of Material's smallest touch target (`kMinInteractiveDimension`,
/// 48), as the row drags of package:mz_slivers reach.
const double kMzEdgeAutoScrollReach = 24;

/// Scrolls [position] while a drag is held close to (or past) an edge of
/// its [viewport]: `EdgeDraggingAutoScroller`'s algorithm
/// (widgets/scrollable_helpers.dart), over a position and a viewport
/// rather than a `ScrollableState`, so it serves the table's own sideways
/// position (a `ScrollContext` with no `Scrollable`, D9) and an enclosing
/// `Scrollable`'s alike: one path for every drag of the table.
///
/// As Flutter's: each step animates the position by the overdrag (at most
/// 20 pixels) over `1000 / velocityScalar` ms, linearly, then calls
/// [onScrolled] and steps again while the drag is still past the edge.
@internal
class MzEdgeAutoScroller {
  /// Creates an [MzEdgeAutoScroller]: an auto scroller of [position] over
  /// [viewport].
  MzEdgeAutoScroller({
    required this.position,
    required this.viewport,
    this.onScrolled,
    this.velocityScalar = 50,
  }) : assert(velocityScalar > 0, 'velocityScalar must be > 0');

  /// The position it scrolls, read at each step; null when there is none.
  final ScrollPosition? Function() position;

  /// The global rect of the part [position] scrolls, read at each step;
  /// null when it is not laid out.
  final Rect? Function() viewport;

  /// Callback called after each step, as `EdgeDraggingAutoScroller`'s
  /// `onScrollViewScrolled`: the drag finds what is under it now.
  final VoidCallback? onScrolled;

  /// {@macro flutter.widgets.EdgeDraggingAutoScroller.velocityScalar}
  final double velocityScalar;

  Rect _target = Rect.zero;

  /// Whether the auto scroll is in progress.
  bool get scrolling => _scrolling;
  bool _scrolling = false;
  int _epoch = 0;
  ScrollPosition? _animating;

  static Offset _deltaToScrollOrigin(ScrollPosition position) =>
      switch (position.axisDirection) {
        AxisDirection.up => Offset(0, -position.pixels),
        AxisDirection.down => Offset(0, position.pixels),
        AxisDirection.left => Offset(-position.pixels, 0),
        AxisDirection.right => Offset(position.pixels, 0),
      };

  /// Starts the auto scroll if the global [dragTarget] is close to an edge
  /// of the viewport; a scroll in progress takes the new target.
  void startAutoScrollIfNecessary(Rect dragTarget) {
    final at = position();
    if (at == null || !at.hasPixels) return;
    _target = dragTarget.shift(_deltaToScrollOrigin(at));
    if (_scrolling) return;
    unawaited(_scroll());
  }

  /// Stops any auto scroll in progress and, when [cancelAnimation] is `true`,
  /// cancels any in-flight step animation on the scrolled position.
  void stopAutoScroll({bool cancelAnimation = true}) {
    _epoch++;
    _scrolling = false;
    final at = _animating;
    _animating = null;
    if (cancelAnimation &&
        at != null &&
        identical(position(), at) &&
        at.hasPixels &&
        (at.context.notificationContext?.mounted ?? false) &&
        WidgetsBinding.instance.schedulerPhase != .persistentCallbacks) {
      at.jumpTo(at.pixels);
    }
  }

  Future<void> _scroll() async {
    final epoch = ++_epoch;
    final (view, at) = (viewport(), position());
    if (at == null || view == null || !at.hasContentDimensions) {
      _scrolling = false;
      return;
    }
    _scrolling = true;
    final horizontal = axisDirectionToAxis(at.axisDirection) == Axis.horizontal;
    double along(Offset o) => horizontal ? o.dx : o.dy;
    final origin = view.topLeft + _deltaToScrollOrigin(at);
    final (vStart, vEnd) = (
      along(origin),
      along(origin) + (horizontal ? view.width : view.height),
    );
    final (pStart, pEnd, pixels) = (
      along(_target.topLeft),
      along(_target.bottomRight),
      at.pixels,
    );
    // A target past both edges (wider than the viewport) has nowhere to
    // go: a step towards one edge leaves it past the other, and the steps
    // would turn back and forth for ever.
    if (pStart < vStart && pEnd > vEnd) {
      _scrolling = false;
      return;
    }
    final reversed = axisDirectionIsReversed(at.axisDirection);
    double step(double d, {required bool back}) => (pixels + (back ? -d : d))
        .clamp(at.minScrollExtent, at.maxScrollExtent);
    final newOffset = pStart < vStart
        ? step(math.min(vStart - pStart, 20), back: !reversed)
        : pEnd > vEnd
        ? step(math.min(pEnd - vEnd, 20), back: reversed)
        : pixels;
    if ((newOffset - pixels).abs() < 1.0) {
      _scrolling = false;
      return;
    }
    _animating = at;
    try {
      await at.animateTo(
        newOffset,
        duration: Duration(
          milliseconds: math.max(1, (1000 / velocityScalar).round()),
        ),
        curve: Curves.linear,
      );
    } finally {
      if (epoch == _epoch) _animating = null;
    }
    if (epoch != _epoch) return;
    if (!_scrolling || !identical(position(), at) || !at.hasPixels) {
      _scrolling = false;
      return;
    }
    onScrolled?.call();
    // A step the position did not take (another activity took it over)
    // ends the scroll, as the drag's next move starts it again.
    if (epoch != _epoch) return;
    if (_scrolling && at.hasPixels && at.pixels != pixels) {
      await _scroll();
    } else {
      _scrolling = false;
    }
  }
}

/// The global rect of the laid out box [object], or null.
@internal
Rect? mzGlobalRectOf(RenderObject? object) =>
    object is RenderBox && object.hasSize && object.attached
    ? MatrixUtils.transformRect(
        object.getTransformTo(null),
        Offset.zero & object.size,
      )
    : null;
