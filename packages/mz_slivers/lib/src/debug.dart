/// @docImport 'package:flutter/rendering.dart';
/// @docImport 'package:flutter/widgets.dart';
/// @docImport 'package:mz_slivers/src/data/mz_sliver_child_delegate.dart';
/// @docImport 'package:mz_slivers/src/widgets/mount_pacing.dart';
/// @docImport 'package:mz_slivers/src/widgets/sliver.dart';
library;

import 'package:flutter/foundation.dart';

/// Diagnostic counters recording how [MzSliver] instances execute across
/// frames.
///
/// Tracks rows built, mounted, reused, parked, and unmounted, layout passes,
/// and items copied during internal index updates. Counting stays disabled
/// until [debugMzSliverCounters] is assigned a non-`null` instance:
///
/// ```dart
/// final counters = debugMzSliverCounters = MzSliverCounters();
/// // Perform scroll or update operations...
/// debugPrint('${counters.toMap()}');
/// debugMzSliverCounters = null;
/// ```
///
/// Active in debug and profile builds (matching [debugProfileBuildsEnabled]);
/// release builds strip all counting paths completely.
///
/// See also:
///
/// * [debugMzSliverCounters], the global hook activating these counters.
/// * [debugAssertAllMzSliverVarsUnset], which verifies debug hooks are reset
///   after tests.
final class MzSliverCounters {
  /// Creates an [MzSliverCounters] instance with all counters initialized to
  /// `0`.
  MzSliverCounters();

  /// The number of rows whose [MzSliverChildDelegate.build] ran during mounts,
  /// reuses, or rebuilds.
  int rowsBuilt = 0;

  /// The number of rows whose content mounted as new elements.
  ///
  /// Counts fresh mounts, pacing placeholders replaced with real content, and
  /// reused rows whose content key changed via [Widget.canUpdate] (which also
  /// increment [rowsReused] and [rowsUnmounted]). Lightweight placeholders
  /// created by [MzSliver.pacing] are excluded.
  int rowsMounted = 0;

  /// The number of rows satisfied from the [MzSliver.itemReuse] pool instead
  /// of mounting a new wrapper element.
  ///
  /// Includes pacing placeholders filled from the pool. Wrapper elements
  /// remain mounted while content updates in place unless its key differs (see
  /// [rowsMounted]).
  int rowsReused = 0;

  /// The number of rows kept mounted off-screen (parked or pooled for reuse)
  /// instead of unmounted immediately.
  int rowsParked = 0;

  /// The number of content rows unmounted, excluding lightweight pacing
  /// placeholders (see [rowsMounted]).
  int rowsUnmounted = 0;

  /// The number of sliver layout passes executed across active [MzSliver]
  /// render objects.
  ///
  /// Typically `1` per active sliver per frame unless a scroll correction
  /// triggers a second layout pass within the same frame.
  int layouts = 0;

  /// The number of items whose kind and declared extent were read.
  ///
  /// Every item is read once when the structure is new
  /// ([MzSliverChildDelegate.structureChanged]) or an item laid out declares
  /// another extent than before, none as the list scrolls. Items that come as
  /// runs ([MzSliverChildDelegate.itemRuns]) are not read one by one.
  int indexItemsRead = 0;

  /// Resets every counter back to `0`.
  void reset() {
    rowsBuilt = 0;
    rowsMounted = 0;
    rowsReused = 0;
    rowsParked = 0;
    rowsUnmounted = 0;
    layouts = 0;
    indexItemsRead = 0;
  }

  /// Returns a mutable [Map] snapshot of all counter values keyed by field
  /// name for logging and benchmarks.
  Map<String, int> toMap() => <String, int>{
    'rowsBuilt': rowsBuilt,
    'rowsMounted': rowsMounted,
    'rowsReused': rowsReused,
    'rowsParked': rowsParked,
    'rowsUnmounted': rowsUnmounted,
    'layouts': layouts,
    'indexItemsRead': indexItemsRead,
  };

  @override
  String toString() =>
      '${objectRuntimeType(this, 'MzSliverCounters')}'
      '(${toMap().entries.map((e) => '${e.key}: ${e.value}').join(', ')})';
}

// Debug variables of mz_slivers, mirroring Flutter's rendering/debug.dart.

/// Overrides the microsecond clock used to time item mounts for
/// [MzMountPacing] in debug builds.
///
/// Defaults to `null`, which measures elapsed time using a [Stopwatch].
/// Profile and release builds ignore this hook and always read [Stopwatch].
/// Assigning a deterministic fake clock in tests keeps mount pacing
/// reproducible regardless of host load.
int Function()? debugMzSliverMountClock;

/// The [MzSliverCounters] instance incremented by every active [MzSliver] in
/// debug and profile builds, or `null` (the default) to disable counting.
///
/// Ignored in release builds regardless of value. Tests verify that this hook
/// is cleared back to `null` via [debugAssertAllMzSliverVarsUnset].
MzSliverCounters? debugMzSliverCounters;

/// Returns [debugMzSliverCounters] outside release builds, or `null` in
/// release mode so counting code tree-shakes away.
@internal
MzSliverCounters? get mzSliverCounters =>
    kReleaseMode ? null : debugMzSliverCounters;

/// Returns `true` if all `mz_slivers` debug variables remain at their default
/// `null` values, or throws a [FlutterError] with [reason] in debug builds.
///
/// Mirrors [debugAssertAllRenderVarsUnset] and verifies
/// [debugMzSliverMountClock] and [debugMzSliverCounters].
bool debugAssertAllMzSliverVarsUnset(String reason) {
  assert(() {
    if (debugMzSliverMountClock != null || debugMzSliverCounters != null) {
      throw FlutterError(reason);
    }
    return true;
  }(), 'checks the mz_sliver debug variables in debug builds');
  return true;
}

/// Returns the current mount-pacing timestamp in microseconds from
/// [debugMzSliverMountClock] (in debug builds when set) or [clock].
@internal
int mountClockMicros(Stopwatch clock) {
  if (kDebugMode) {
    if (debugMzSliverMountClock case final clock?) return clock();
  }
  return clock.elapsedMicroseconds;
}
