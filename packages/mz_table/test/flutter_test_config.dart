// Every test of the package runs under Flutter's leak tracker (see
// support/leak_probes.dart): an object made and not disposed fails the
// file. It adds about a seventh to the suite's time.
//
// A table mounts every row in the frame it comes (no mount pacing by
// default). The tests that opt into pacing (`MzTablePerformance.pacing`,
// mz_slivers' MzMountPacing) pace by a scroll area fake clock, not the wall
// clock, set here for every test: paced by the wall clock, which rows a
// frame mounts would depend on how fast the machine is. Scroll area, rows cost
// nothing and every frame mounts the whole cache area, on every machine. A
// test that paces by cost sets its own clock (debugMzSliverMountClock), as
// mz_slivers' tests do. Tables without pacing never read the clock.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mz_slivers/mz_slivers.dart'
    show debugAssertAllMzSliverVarsUnset, debugMzSliverMountClock;

import 'support/leak_probes.dart';

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  enableLeakTracking();
  setUp(() => debugMzSliverMountClock = () => 0);
  // Tear-downs run in reverse order: the clock is reset first.
  tearDown(
    () => debugAssertAllMzSliverVarsUnset(
      'An mz_slivers debug variable was changed by the test.',
    ),
  );
  tearDown(() => debugMzSliverMountClock = null);
  await testMain();
}
