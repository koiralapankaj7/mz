/// @docImport 'package:flutter/widgets.dart';
/// @docImport 'package:mz_slivers/src/data/mz_sliver_child_delegate.dart';
/// @docImport 'package:mz_slivers/src/layout/mz_sliver_layout.dart';
/// @docImport 'package:mz_slivers/src/widgets/sliver.dart';
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';

/// Configuration for gentle scroll-extent easing on an [MzSliver] whose rows
/// measure their own extent, used by [MzSliver.extentEasing].
///
/// A list whose rows measure as they lay out knows only an estimate of the
/// extent of rows not yet laid out (the average of rows measured so far). Each
/// newly measured row corrects that estimate, shifting every unmeasured row
/// with it; the scroll extent can change by thousands of pixels in a single
/// frame, causing the scrollbar thumb to jump during scrolling.
///
/// With [MzExtentEasing], rows remain exactly where layout places them so
/// content under the pointer or finger never shifts, while the scroll extent
/// reported to the viewport moves the scrollbar thumb smoothly from its
/// previous position. The gap between the reported and true extents shrinks as
/// scrolling approaches the end and reaches zero at the end, so the thumb
/// arrives at the end of its track with the last row. Without new measurements,
/// the reported extent equals the true extent.
///
/// A long jump exceeding one viewport (such as a scrollbar thumb drag or
/// `jumpTo`) lands at the same fraction of the true extent as the reported
/// extent shown on the scrollbar, so the resulting scroll offset may differ
/// from the requested offset while rows are still estimated. The jump displays
/// new rows without moving content on screen and clears any accumulated
/// difference between reported and true extents.
///
/// When the scroll offset is at the end (via the End key,
/// `jumpTo(position.maxScrollExtent)`, or dragging the scrollbar thumb to the
/// bottom), the list lays out from its end so newly measured rows adjust the
/// scroll offset rather than the end edge. The last row aligns with the
/// trailing edge on the first frame without a gap or bounce back, even when
/// earlier rows have not been measured.
///
/// Lists whose rows all declare their extent via
/// [MzSliverChildDelegate.extentOf] have no estimate to correct, so this
/// configuration has no effect on them.
///
/// See also:
///
///  * [MzSliver.extentEasing], which applies this configuration to a sliver.
///  * [MzSliverChildDelegate.extentOf], which supplies known extents directly.
@immutable
class MzExtentEasing with Diagnosticable {
  /// Creates an [MzExtentEasing] configuration.
  const MzExtentEasing();

  @override
  bool operator ==(Object other) =>
      other is MzExtentEasing && other.runtimeType == runtimeType;

  @override
  int get hashCode => runtimeType.hashCode;
}

/// What a list with [MzExtentEasing] remembers between layouts.
///
/// The list reports the extent `total + ratio * (trueMax - offset)`, where
/// `trueMax` is the true extent less the viewport: the thumb fraction
/// `offset / reportedMax` is then smooth and grows with the offset, is 0 at
/// the top and 1 at the true end, whatever the ratio. When rows are
/// measured, the ratio is chosen anew so the thumb stays where the user's
/// scroll alone would have put it; it then fades as the user scrolls.
@internal
final class MzExtentEasingState {
  /// Distance (logical pixels) within which the viewport's end counts as
  /// the list's end.
  static const double endTolerance = 0.5;

  /// The ratio's bounds: the reported remaining distance stays between a
  /// tenth and ten times the true one, so the reported extent never falls
  /// short of the viewport's end.
  ///
  /// Tuning, as [Scrollable]'s physics constants are: they shape how the
  /// thumb moves, not what the list shows. Each has a test
  /// (`widgets/extent_easing_test.dart`, "tuning bounds").
  static const double minRatio = -0.9;
  static const double maxRatio = 9;

  /// Most the ratio fades in one layout: the thumb moves by at most about a
  /// quarter of a thousandth of its track on its own.
  ///
  /// Tuning.
  static const double maxFade = 0.001;

  /// How much of the ratio fades per viewport the user scrolls.
  ///
  /// Tuning.
  static const double fadePerViewport = 0.1;

  double _ratio = 0;

  // The extent the last finished layout reported, the true one, and the
  // viewport's remaining extent then.
  double? _reported;
  double? _lastTotal;
  double? _lastRemaining;

  // The scroll offset of the last finished layout.
  double _lastOffset = double.nan;

  // Within a frame's layout passes: the true extent when its first pass
  // began (after data changes), the corrections its passes asked for to
  // keep the content in place as rows measured, and whether it lays out
  // from the end.
  bool _inFrame = false;
  double _frameTotal = 0;
  double _frameCorrection = 0;
  bool _pinning = false;
  bool _pinnedToReported = false;
  bool _jumpPlaced = false;

  /// The ratio of the reported remaining distance to the true one, less 1.
  @visibleForTesting
  double get ratio => _ratio;

  /// Starts a layout pass at [scrollOffset], with [remaining] of the
  /// viewport left for the list and [total] its true extent after any data
  /// change, and returns whether the pass lays out from the end: the
  /// viewport's end is at the list's true end, or at the end it last
  /// reported while the data did not change.
  bool beginPass({
    required double scrollOffset,
    required double remaining,
    required double total,
    bool hasTrailing = false,
    bool overscrolled = false,
  }) {
    if (!_inFrame) {
      _inFrame = true;
      _frameTotal = total;
      _frameCorrection = 0;
      if (hasTrailing) {
        _pinnedToReported = _pinning = false;
        return false;
      }
      final end = scrollOffset + remaining;
      final reported = _reported;
      final shrunkPastEnd =
          !overscrolled &&
          _lastTotal != null &&
          total < _lastTotal! - endTolerance &&
          end > total + endTolerance;
      // The end the list reported, short of its true end (a jump to the
      // end), or past the true end by no more than the reported extent
      // went past it (a scroll that reached the end in this frame), or a
      // shrink (layout swap / filter) that pulled total below the viewport.
      _pinnedToReported =
          scrollOffset > 0 &&
          (shrunkPastEnd ||
              (reported != null &&
                  total == _lastTotal &&
                  (end - total).abs() > endTolerance &&
                  ((end - reported).abs() <= endTolerance ||
                      (end > total && end <= reported + endTolerance))));
      _pinning =
          scrollOffset > 0 &&
          ((end - total).abs() <= endTolerance || _pinnedToReported);
    } else if (hasTrailing) {
      _pinnedToReported = _pinning = false;
    } else if (!_pinning) {
      // A later pass of the frame: a correction may have brought the end
      // into place.
      _pinning =
          scrollOffset > 0 &&
          (scrollOffset + remaining - total).abs() <= endTolerance;
    }
    return _pinning;
  }

  /// Whether this frame lays out from the end because the viewport's end
  /// is at the end the list last reported, not its true one: it scrolls
  /// to the true end even when no row measures differently.
  bool get pinnedToReported => _pinnedToReported;

  /// The scroll correction that places a far jump (a scrollbar thumb drag,
  /// `jumpTo`) to [scrollOffset] where the thumb puts it: at the same fraction
  /// of the true extent as of the extent the list last reported.
  ///
  /// A far jump shows new rows, so moving its offset moves nothing the user
  /// sees, and it settles the difference between the reported and the true
  /// extent. 0 when there is nothing to place: the data changed, the jump
  /// reaches the reported end (the list lays out from its end), or the frame
  /// already asked.
  double jumpCorrection({
    required double scrollOffset,
    required double? lastOffset,
    required double viewportExtent,
    required double remaining,
    required double total,
  }) {
    if (lastOffset == null ||
        (scrollOffset - lastOffset).abs() <= viewportExtent) {
      return 0;
    }
    if (_jumpPlaced) return 0;
    _jumpPlaced = true;
    final reported = _reported;
    if (reported == null ||
        scrollOffset <= 0 ||
        total != _lastTotal ||
        remaining != _lastRemaining) {
      return 0;
    }
    final reportedMax = reported - remaining;
    final trueMax = total - remaining;
    if (reportedMax <= 0 || trueMax <= 0) return 0;
    final fraction = scrollOffset / reportedMax;
    if (fraction >= 1) return 0;
    final correction = fraction * trueMax - scrollOffset;
    if (correction.abs() <= endTolerance) return 0;
    corrected(correction);
    return correction;
  }

  /// The correction that keeps the list's end at the viewport's end, for a
  /// pass laid out from the end ([beginPass] answered true).
  double endCorrection({
    required double scrollOffset,
    required double remaining,
    required double total,
  }) => math.max(0, total - remaining) - scrollOffset;

  /// Notes a scroll correction a pass asked for because rows measured
  /// differently from their estimate.
  void corrected(double correction) => _frameCorrection += correction;

  /// Ends the frame's layout at [scrollOffset] with the list's true extent
  /// [total], and returns the extent to report.
  double finish({
    required double scrollOffset,
    required double remaining,
    required double total,
  }) {
    final trueMax = total - remaining;
    // Where the user's scroll alone put the offset.
    final user = scrollOffset - _frameCorrection;
    final moved = _lastOffset.isNaN ? 0.0 : (user - _lastOffset).abs();
    if (_ratio != 0 && moved > 0 && remaining > 0) {
      final fade = math.min(
        _ratio.abs() * fadePerViewport * moved / remaining,
        maxFade,
      );
      _ratio -= _ratio.sign * math.min(fade, _ratio.abs());
    }
    final reported = _reported;
    if (scrollOffset >= trueMax) {
      // At the end the thumb is at the end whatever the ratio.
      _ratio = 0;
    } else if (scrollOffset > 0) {
      double? fraction;
      if (_jumpPlaced &&
          reported != null &&
          reported > remaining &&
          _frameTotal == _lastTotal &&
          remaining == _lastRemaining) {
        // A far jump: the thumb stays where the scrollbar put the user's
        // offset on the extent it last saw.
        fraction = user / (reported - remaining);
      } else if (total != _frameTotal || _frameCorrection != 0) {
        // Rows measured: keep the thumb where it would be without them.
        fraction = _fraction(user, _frameTotal - remaining, _ratio);
      }
      if (fraction != null && fraction > 0 && fraction < 1) {
        _ratio =
            ((scrollOffset / fraction - trueMax) / (trueMax - scrollOffset))
                .clamp(minRatio, maxRatio);
      }
    }
    // Near the end the difference shrinks faster than the remaining
    // distance, so a scroll reaches the true end with the reported one.
    if (_ratio != 0 && remaining > 0 && scrollOffset < trueMax) {
      final bound = (trueMax - scrollOffset) / (2 * remaining);
      _ratio = _ratio.clamp(-bound, bound);
    }
    _inFrame = _pinning = _pinnedToReported = _jumpPlaced = false;
    _frameCorrection = 0;
    _lastOffset = scrollOffset;
    _lastTotal = total;
    _lastRemaining = remaining;
    return _reported = total + _ratio * math.max(0, trueMax - scrollOffset);
  }

  // The thumb's fraction of its track at [offset] for a list whose true
  // scroll range is [max], with [ratio].
  static double _fraction(double offset, double max, double ratio) {
    if (max <= 0) return 0;
    final o = offset.clamp(0, max).toDouble();
    return o / (max + ratio * (max - o));
  }
}
