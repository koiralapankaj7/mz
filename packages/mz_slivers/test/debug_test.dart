// "Which path ran" counters (`MzSliverCounters`): rows built, mounted,
// reused, parked and unmounted and layout passes, counted only while an
// app or a test sets `debugMzSliverCounters`. mz_table's text cache
// counts its own hits and misses (`MzTextCache.hits`, `misses`).

import 'package:flutter/rendering.dart' as rendering show ScrollCacheExtent;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/debug.dart' show mountClockMicros;

import 'support/test_rows.dart';

const double _extent = 40;

Widget _host(
  ScrollController controller, {
  MzSliverItemReuse? reuse,
  MzMountPacing? pacing,
  int count = 1000,
  bool placeholders = false,
}) => Directionality(
  textDirection: TextDirection.ltr,
  child: Center(
    child: SizedBox(
      width: 300,
      height: 400,
      child: CustomScrollView(
        controller: controller,
        scrollCacheExtent: const rendering.ScrollCacheExtent.pixels(0),
        slivers: [
          MzSliver(
            itemReuse: reuse,
            pacing: pacedWith(
              pacing,
              placeholders ? (_, i) => const SizedBox(height: _extent) : null,
            ),
            delegate: testIndexed(
              itemCount: count,
              idAt: (i) => 'r$i',
              extentAt: (_) => _extent,
              itemBuilder: (_, i) =>
                  SizedBox(height: _extent, child: Text('r$i')),
              // With reuse, unkeyed rows: a reused row's content updates in
              // place (keyed content mounts anew, `Widget.canUpdate`).
              keyed: reuse == null,
            ),
          ),
        ],
      ),
    ),
  ),
);

void main() {
  tearDown(() => debugMzSliverCounters = null);

  testWidgets('nothing is counted without active counters', (tester) async {
    final idle = MzSliverCounters();
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_host(controller));
    controller.jumpTo(4000);
    await tester.pump();
    expect(idle.toMap().values, everyElement(0));
    expect(
      idle.toString(),
      allOf(contains('MzSliverCounters('), contains('rowsBuilt: 0')),
    );
    debugMzSliverCounters = idle;
    expect(
      () => debugAssertAllMzSliverVarsUnset('counters still set'),
      throwsFlutterError,
    );
    debugMzSliverCounters = null;
  });

  testWidgets('counts the rows a list builds, mounts and unmounts', (
    tester,
  ) async {
    final counters = debugMzSliverCounters = MzSliverCounters();
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_host(controller));
    // Ten 40 px rows fill the 400 px viewport.
    expect(counters.rowsBuilt, 10);
    expect(counters.rowsMounted, 10);
    expect(counters.rowsUnmounted, 0);
    expect(counters.layouts, 1);

    counters.reset();
    controller.jumpTo(4000);
    await tester.pump();
    expect(counters.rowsBuilt, 10);
    expect(counters.rowsMounted, 10);
    expect(counters.rowsUnmounted, 10);
    expect(counters.rowsReused, 0);
    expect(counters.layouts, 1);
  });

  testWidgets('counts rows reused and parked with row reuse', (tester) async {
    final counters = debugMzSliverCounters = MzSliverCounters();
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(controller, reuse: const MzSliverItemReuse()),
    );
    counters.reset();
    controller.jumpTo(4000);
    await tester.pump();
    expect(counters.rowsReused, 10);
    expect(counters.rowsMounted, 0);
    expect(counters.rowsUnmounted, 0);
    expect(counters.rowsBuilt, 10);

    // A far jump with pacing parks the rows it drops.
    debugMzSliverCounters = null;
    await tester.pumpWidget(
      _host(controller, pacing: const MzMountPacing(chunkedMountBudget: 4)),
    );
    await tester.pumpAndSettle();
    final paced = debugMzSliverCounters = MzSliverCounters();
    controller.jumpTo(0);
    await tester.pump();
    expect(paced.rowsParked, greaterThan(0));
  });

  testWidgets('counts a placeholder as mounted when it fills in', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(
        controller,
        pacing: const MzMountPacing(chunkedMountBudget: 4),
        placeholders: true,
      ),
    );
    await tester.pumpAndSettle();
    final counters = debugMzSliverCounters = MzSliverCounters();
    controller.jumpTo(4000);
    await tester.pump();
    // 4 rows mount with their content, 6 as placeholders.
    expect(counters.rowsMounted, 4);
    expect(counters.rowsBuilt, 4);
    await tester.pumpAndSettle();
    // The placeholders filled in; the 10 rows that left unmounted.
    expect(counters.rowsMounted, 10);
    expect(counters.rowsBuilt, 10);
    expect(counters.rowsUnmounted, 10);
  });

  testWidgets('counts placeholders filled in by reused rows', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(
        controller,
        pacing: const MzMountPacing(chunkedMountBudget: 4),
        placeholders: true,
        reuse: const MzSliverItemReuse(),
      ),
    );
    await tester.pumpAndSettle();
    final counters = debugMzSliverCounters = MzSliverCounters();
    controller.jumpTo(4000);
    await tester.pumpAndSettle();
    // 4 rows take a row that left at once, 6 when their placeholders fill
    // in.
    expect(counters.rowsBuilt, 10);
    expect(counters.rowsReused, 10);
    expect(counters.rowsMounted, 0);
    expect(counters.rowsUnmounted, 0);
  });

  test('the mount clock counts microseconds on every platform', () {
    // On the web `Timeline.now` counts whole milliseconds: a clock read
    // from it would take a 5 ms mount for 5 µs and pace nothing.
    debugMzSliverMountClock = null;
    final clock = Stopwatch()..start();
    final start = mountClockMicros(clock);
    final wall = Stopwatch()..start();
    while (wall.elapsedMicroseconds < 5000) {}
    expect(mountClockMicros(clock) - start, inInclusiveRange(5000, 50000));
  });
}
