import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:leak_tracker_flutter_testing/leak_tracker_flutter_testing.dart';
import 'package:mz_slivers/mz_slivers.dart';

import 'support/fake_mount_clock.dart';

/// Every test paces mounts by [FakeMountClock], not the wall clock, so
/// pacing does not depend on CPU load. Rows that should be slow to mount
/// call [FakeMountClock.spend]. After the clock is uninstalled, every
/// mz_sliver debug variable must be back at its default.
///
/// Flutter's leak tracker runs for every test: an object made and not
/// disposed, by the package or by the test, fails the file. It costs the
/// suite a few percent. The perf tests ([runSuite] with `trackLeaks`
/// false, from `perf/flutter_test_config.dart`, and the benchmark files
/// here) run without it: it records every object made, which would slow
/// the times they measure.
Future<void> testExecutable(FutureOr<void> Function() testMain) =>
    runSuite(testMain, trackLeaks: true);

/// Runs [testMain] with the suite's set-up, with the leak tracker when
/// [trackLeaks].
Future<void> runSuite(
  FutureOr<void> Function() testMain, {
  required bool trackLeaks,
}) async {
  if (trackLeaks) {
    LeakTesting.enable();
    LeakTesting.settings = LeakTesting.settings.withTrackedAll().withTracked(
      allNotDisposed: true,
    );
  }
  setUp(FakeMountClock.install);
  // Tear-downs run in reverse order: the clock is uninstalled first.
  tearDown(
    () => debugAssertAllMzSliverVarsUnset(
      'An mz_sliver debug variable was changed by the test.',
    ),
  );
  tearDown(FakeMountClock.uninstall);
  await testMain();
}
