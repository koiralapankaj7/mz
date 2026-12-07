/// @docImport 'package:flutter/rendering.dart';
/// @docImport 'package:flutter/widgets.dart';
/// @docImport 'package:mz_slivers/src/data/mz_sliver_child_delegate.dart';
/// @docImport 'package:mz_slivers/src/data/mz_sliver_index.dart';
/// @docImport 'package:mz_slivers/src/widgets/sliver.dart';
library;

import 'package:flutter/foundation.dart';

/// Counts which paths the lists of mz_sliver ran: rows built, mounted,
/// reused, parked and unmounted, the lists' layout passes and the items
/// that [MzSliverIndex] edits copied.
///
/// Nothing is counted until an app or a test sets
/// [debugMzSliverCounters]:
///
/// ```dart
/// final counters = debugMzSliverCounters = MzSliverCounters();
/// // ... scroll ...
/// debugPrint('${counters.toMap()}');
/// debugMzSliverCounters = null;
/// ```
///
/// Every [MzSliver] (and every table and view built on one) adds to
/// those counters in debug and profile builds, as Flutter's
/// `debugProfileBuildsEnabled` works in both. A release build counts
/// nothing and leaves the counting code out.
///
/// The counts show whether the fast paths ran: rows reused rather than
/// mounted with [MzSliver.itemReuse], one layout pass per list per
/// frame rather than several.
final class MzSliverCounters {
  /// Creates counters at zero.
  MzSliverCounters();

  /// Rows whose builder ran ([MzSliverChildDelegate.build]), on a mount, a
  /// reuse or a rebuild.
  int rowsBuilt = 0;

  /// Rows whose content mounted as new elements: a row mounted with its
  /// content, a placeholder filled in (its content mounts under it), or a
  /// reused row given content of another key ([Widget.canUpdate]; also
  /// counted in [rowsReused] and, for the content it drops, in
  /// [rowsUnmounted]).
  ///
  /// A placeholder of mount pacing ([MzSliver.pacing]) is a few
  /// widgets and is not counted, so this counts the mounts that cost.
  int rowsMounted = 0;

  /// Rows that took a row another item left ([MzSliver.itemReuse])
  /// instead of mounting one, also placeholders filled in by one. The
  /// row's wrappers stay; its content updates in place unless its key
  /// differs ([rowsMounted]).
  int rowsReused = 0;

  /// Rows a list kept mounted off screen (parked, or pooled for reuse)
  /// instead of unmounting them at once.
  int rowsParked = 0;

  /// Rows unmounted, placeholders not counted (see [rowsMounted]).
  int rowsUnmounted = 0;

  /// Layout passes of the lists. A list lays out once in a frame unless a
  /// scroll correction (rows measured above the viewport, a reveal) makes
  /// the viewport lay it out again.
  int layouts = 0;

  /// Items whose tables a read of a list's own index copied into a new
  /// index (the items a list reads from its delegate as they show): the
  /// new index's item count for each index made. One read of a long list
  /// copies its tables once, so a change that reads it many times shows
  /// here as a multiple of its length.
  int indexItemsCopied = 0;

  /// Sets every count back to zero.
  void reset() {
    rowsBuilt = 0;
    rowsMounted = 0;
    rowsReused = 0;
    rowsParked = 0;
    rowsUnmounted = 0;
    layouts = 0;
    indexItemsCopied = 0;
  }

  /// The counts by name, for logs and benchmarks.
  Map<String, int> toMap() => <String, int>{
    'rowsBuilt': rowsBuilt,
    'rowsMounted': rowsMounted,
    'rowsReused': rowsReused,
    'rowsParked': rowsParked,
    'rowsUnmounted': rowsUnmounted,
    'layouts': layouts,
    'indexItemsCopied': indexItemsCopied,
  };

  @override
  String toString() =>
      '${objectRuntimeType(this, 'MzSliverCounters')}'
      '(${toMap().entries.map((e) => '${e.key}: ${e.value}').join(', ')})';
}

// Debug variables of mz_sliver, like Flutter's `rendering/debug.dart`.

/// Overrides the clock that times item mounts for mount pacing
/// (`mountTimeBudget`, `progressiveMounting` and the default off-screen
/// pacing), in microseconds.
///
/// Tests set it to a fake clock so pacing does not depend on how busy the
/// machine is; rows then advance the fake clock to simulate their cost.
/// `null` (the default) times mounts with a [Stopwatch]. Read in debug
/// builds only: profile and release builds always use the [Stopwatch].
int Function()? debugMzSliverMountClock;

/// The counters every list adds to ([MzSliverCounters]), or null (the
/// default) to count nothing.
///
/// Read in debug and profile builds only, like Flutter's
/// [debugProfileBuildsEnabled]: a release build counts nothing, whatever
/// this holds. Set it back to null when done; tests check that it is
/// ([debugAssertAllMzSliverVarsUnset]).
MzSliverCounters? debugMzSliverCounters;

/// The counters to add to: [debugMzSliverCounters] outside release builds,
/// else null (and the counting code is left out).
@internal
MzSliverCounters? get mzSliverCounters =>
    kReleaseMode ? null : debugMzSliverCounters;

/// Returns true if none of the mz_sliver debug variables have been changed.
///
/// This function is used by the test framework to ensure that debug variables
/// haven't been inadvertently changed, like
/// [debugAssertAllRenderVarsUnset].
///
/// See [debugMzSliverMountClock] and [debugMzSliverCounters] for the
/// variables it checks.
bool debugAssertAllMzSliverVarsUnset(String reason) {
  assert(() {
    if (debugMzSliverMountClock != null || debugMzSliverCounters != null) {
      throw FlutterError(reason);
    }
    return true;
  }(), 'checks the mz_sliver debug variables in debug builds');
  return true;
}

/// The mount pacing clock, in microseconds ([debugMzSliverMountClock] in
/// debug builds when set): the time [clock] has run, a [Stopwatch] (on
/// the web `performance.now()`, where `Timeline.now` counts whole
/// milliseconds since the epoch, not microseconds).
@internal
int mountClockMicros(Stopwatch clock) {
  if (kDebugMode) {
    if (debugMzSliverMountClock case final clock?) return clock();
  }
  return clock.elapsedMicroseconds;
}
