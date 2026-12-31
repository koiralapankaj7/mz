// Edge-case, crash, clipping, leak, variable row height, touch tolerance, and
// non-color conflict rendering tests for MzTimelineLinks.

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart' show MzSliver;
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/scrolling/mz_edge_auto_scroller.dart'
    show mzGlobalRectOf;
import 'package:mz_table/timeline.dart';

import '../support/timeline_harness.dart';

void main() {
  const at = TimelineHarness.at;

  testWidgets(
    'dragging a link draft below the last row does not throw RangeError',
    (tester) async {
      await pumpTimeline(
        tester,
        rows: defaultTimelineRows(lastStart: DateTime(2026, 1, 14)),
      );
      final dot = at(DateTime(2026, 1, 12), 0, dx: 10);
      final gesture = await tester.startGesture(
        dot,
        kind: PointerDeviceKind.mouse,
      );
      // Viewport is 300px tall, header 72px, 3 rows = 120px (ends at y=192).
      // Move far into empty viewport space below row 2 (row index >= 5).
      await gesture.moveTo(Offset(dot.dx + 20, 280));
      await tester.pump();
      expect(tester.takeException(), isNull);
      await gesture.up();
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'hit-testing below last row and out-of-bounds link keys never throw '
    'RangeError',
    (tester) async {
      final rows = defaultTimelineRows(lastStart: DateTime(2026, 1, 14));
      final timeline = MzTimelineController(
        start: DateTime(2026),
        end: DateTime(2026, 12, 31),
        today: DateTime(2026),
        initialDate: DateTime(2026),
      );
      addTearDown(timeline.dispose);
      final log = <String>[];

      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 800,
              height: 300,
              child: MzTimeline(
                controller: timeline,
                child: MzTable.builder(
                  controller: timeline,
                  rowCount: rows.length,
                  rowKey: (i) => rows[i].id,
                  itemExtent: 40,
                  foregroundBuilder: (_) => MzTimelineLinks(
                    controller: timeline,
                    rowExtent: 40,
                    links: const [
                      MzTimelineLink(from: 0, to: 2),
                      MzTimelineLink(from: 0, to: 99),
                    ],
                    onLinkTap: (link, _) => log.add('${link.from}->${link.to}'),
                  ),
                  columns: [
                    MzColumn(
                      id: 'name',
                      width: const MzColumnWidth.fixed(100),
                      pin: MzColumnPin.leading,
                      text: (i) => 'Row ${rows[i].id}',
                    ),
                    MzTimeline.column(
                      controller: timeline,
                      barOf: (i) {
                        // Direct index access (throws RangeError if unguarded).
                        final r = rows[i];
                        return r.start == null
                            ? null
                            : MzTimelineBar(start: r.start!, end: r.end!);
                      },
                      editing: MzTimelineEditing(onChanged: (_) {}),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);

      // Tap below the last row at the vertical segment x: must not throw.
      final x = at(DateTime(2026, 1, 12), 0, dx: 0).dx + 8;
      await tester.tapAt(Offset(x, 260), kind: PointerDeviceKind.mouse);
      await tester.pump(kDoubleTapTimeout);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'hidden timeline column paints zero link paths and ignores clicks',
    (tester) async {
      final timeline = MzTimelineController(
        start: DateTime(2026),
        end: DateTime(2026, 12, 31),
        today: DateTime(2026),
        initialDate: DateTime(2026),
      );
      addTearDown(timeline.dispose);
      final taps = <MzTimelineLink>[];
      var hidden = false;
      late StateSetter setHostState;

      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 800,
              height: 300,
              child: StatefulBuilder(
                builder: (context, setState) {
                  setHostState = setState;
                  return MzTimeline(
                    controller: timeline,
                    child: MzTable.builder(
                      controller: timeline,
                      rowCount: 3,
                      rowKey: (i) => i,
                      itemExtent: 40,
                      foregroundBuilder: (_) => MzTimelineLinks(
                        controller: timeline,
                        rowExtent: 40,
                        links: const [MzTimelineLink(from: 0, to: 2)],
                        onLinkTap: (link, _) => taps.add(link),
                      ),
                      columns: [
                        MzColumn(
                          id: 'name',
                          width: const MzColumnWidth.fixed(100),
                          pin: MzColumnPin.leading,
                          text: (i) => 'Row $i',
                        ),
                        MzTimeline.column(
                          controller: timeline,
                          hidden: hidden,
                          barOf: (i) => switch (i) {
                            0 => MzTimelineBar(
                              start: DateTime(2026, 1, 5),
                              end: DateTime(2026, 1, 11),
                            ),
                            2 => MzTimelineBar(
                              start: DateTime(2026, 1, 14),
                              end: DateTime(2026, 1, 20),
                            ),
                            _ => null,
                          },
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      final render = tester.renderObject<RenderBox>(
        find.byType(MzTimelineLinks),
      );
      expect(render, paints..path());

      // Hide the timeline column: visibleExtent becomes null -> zero paths
      // painted and zero hit tests accepted.
      setHostState(() => hidden = true);
      await tester.pump();
      expect(timeline.visibleExtent, isNull);
      expect(render, isNot(paints..path()));
      expect(render, isNot(paints..rect()));

      await tester.tapAt(
        Offset(50, at(DateTime(2026), 1).dy),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump(kDoubleTapTimeout);
      expect(taps, isEmpty);
    },
  );

  testWidgets(
    'hitTest and hover exclude link segments clipped behind leading pinned '
    'columns',
    (tester) async {
      final h = await pumpTimeline(
        tester,
        rows: defaultTimelineRows(lastStart: DateTime(2026, 1, 14)),
        links: const [MzTimelineLink(from: 0, to: 2)],
      );
      await tester.pump();
      // Link vertical leg sits at content x = 11 * 28 + 8 = 316.
      // Leading pinned column is 100 px wide (local x 0..100).
      // Scroll sideways by 350 so content x=316 lands at local x = 66
      // (squarely behind the leading pinned column!).
      h.scroll.jumpTo(350);
      await tester.pump();

      final behindPinned = Offset(66, at(DateTime(2026), 1).dy);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: behindPinned);
      await tester.pump();
      expect(
        RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
        isNot(SystemMouseCursors.click),
      );

      await tester.tapAt(behindPinned, kind: PointerDeviceKind.mouse);
      await tester.pump(kDoubleTapTimeout);
      expect(h.log, isEmpty);
    },
  );

  testWidgets(
    'clearing links releases internal state and resets hovered link',
    (tester) async {
      final timeline = MzTimelineController(
        start: DateTime(2026),
        end: DateTime(2026, 12, 31),
        today: DateTime(2026),
        initialDate: DateTime(2026),
      );
      addTearDown(timeline.dispose);
      final taps = <MzTimelineLink>[];
      var links = const <MzTimelineLink>[MzTimelineLink(from: 0, to: 2)];
      late StateSetter setHostState;

      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 800,
              height: 300,
              child: StatefulBuilder(
                builder: (context, setState) {
                  setHostState = setState;
                  return MzTimeline(
                    controller: timeline,
                    child: MzTable.builder(
                      controller: timeline,
                      rowCount: 3,
                      rowKey: (i) => i,
                      itemExtent: 40,
                      foregroundBuilder: (_) => MzTimelineLinks(
                        controller: timeline,
                        rowExtent: 40,
                        links: links,
                        onLinkTap: (link, _) => taps.add(link),
                      ),
                      columns: [
                        MzColumn(
                          id: 'name',
                          width: const MzColumnWidth.fixed(100),
                          pin: MzColumnPin.leading,
                          text: (i) => 'Row $i',
                        ),
                        MzTimeline.column(
                          controller: timeline,
                          barOf: (i) => switch (i) {
                            0 => MzTimelineBar(
                              start: DateTime(2026, 1, 5),
                              end: DateTime(2026, 1, 11),
                            ),
                            2 => MzTimelineBar(
                              start: DateTime(2026, 1, 14),
                              end: DateTime(2026, 1, 20),
                            ),
                            _ => null,
                          },
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      final render = tester.renderObject(find.byType(MzTimelineLinks));
      Object? prop(String name) => render
          .toDiagnosticsNode()
          .getProperties()
          .firstWhere((p) => p.name == name)
          .value;

      // Hover the link.
      final x = at(DateTime(2026, 1, 12), 0, dx: 0).dx + 8;
      final onLine = Offset(x, at(DateTime(2026), 1).dy);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: Offset.zero);
      await tester.pump();
      await mouse.moveTo(onLine);
      await tester.pump();
      expect(prop('hovered'), const MzTimelineLink(from: 0, to: 2));

      // Replace links with empty list: hovered & buffers clear immediately.
      setHostState(() => links = const []);
      await tester.pump();
      expect(prop('links'), 0);
      expect(prop('hovered'), isNull);

      await tester.tapAt(onLine, kind: PointerDeviceKind.mouse);
      await tester.pump(kDoubleTapTimeout);
      expect(taps, isEmpty);

      // Re-populate links: re-indexes cleanly and becomes clickable again.
      setHostState(() => links = const [MzTimelineLink(from: 0, to: 2)]);
      await tester.pump();
      expect(prop('links'), 1);
      await tester.tapAt(onLine, kind: PointerDeviceKind.mouse);
      await tester.pump(kDoubleTapTimeout);
      expect(taps, const [MzTimelineLink(from: 0, to: 2)]);
    },
  );

  testWidgets(
    'variable row heights (itemExtentBuilder) align links to laid-out rows',
    (tester) async {
      final timeline = MzTimelineController(
        start: DateTime(2026),
        end: DateTime(2026, 12, 31),
        today: DateTime(2026),
        initialDate: DateTime(2026),
      );
      addTearDown(timeline.dispose);
      final taps = <MzTimelineLink>[];

      // Row 0 = 40, Row 1 = 120 (tall!), Row 2 = 40.
      // Header = 72.
      // Row 0 center = 72 + 20 = 92.
      // Row 2 center = 72 + 40 + 120 + 20 = 252 (vs uniform 172).
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 800,
              height: 400,
              child: MzTimeline(
                controller: timeline,
                child: MzTable.builder(
                  controller: timeline,
                  rowCount: 3,
                  rowKey: (i) => i,
                  itemExtentBuilder: (i) => i == 1 ? 120 : 40,
                  foregroundBuilder: (_) => MzTimelineLinks(
                    controller: timeline,
                    rowExtent: 40,
                    links: const [MzTimelineLink(from: 0, to: 2)],
                    onLinkTap: (link, _) => taps.add(link),
                  ),
                  columns: [
                    MzColumn(
                      id: 'name',
                      width: const MzColumnWidth.fixed(100),
                      pin: MzColumnPin.leading,
                      text: (i) => 'Row $i',
                    ),
                    MzTimeline.column(
                      controller: timeline,
                      barOf: (i) => switch (i) {
                        0 => MzTimelineBar(
                          start: DateTime(2026, 1, 5),
                          end: DateTime(2026, 1, 11),
                        ),
                        2 => MzTimelineBar(
                          start: DateTime(2026, 1, 14),
                          end: DateTime(2026, 1, 20),
                        ),
                        _ => null,
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      // Horizontal entry segment into row 2 runs from x = 416 to x = 464 at
      // row 2's actual y = 252 (NOT uniform y = 172!).
      const midX = 100 + 12 * 28.0; // between 416 and 464
      await tester.tapAt(
        const Offset(midX, 172),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump(kDoubleTapTimeout);
      expect(taps, isEmpty, reason: 'uniform y=172 must not hit link');

      await tester.tapAt(
        const Offset(midX, 252),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump(kDoubleTapTimeout);
      expect(taps, const [MzTimelineLink(from: 0, to: 2)]);
    },
  );

  testWidgets(
    'expanded MzRowDetails shifts downstream link geometry accurately',
    (tester) async {
      final timeline = MzTimelineController(
        start: DateTime(2026),
        end: DateTime(2026, 12, 31),
        today: DateTime(2026),
        initialDate: DateTime(2026),
      );
      addTearDown(timeline.dispose);
      final taps = <MzTimelineLink>[];
      var expanded = const <Object>{};
      late StateSetter setHostState;

      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 800,
              height: 400,
              child: StatefulBuilder(
                builder: (context, setState) {
                  setHostState = setState;
                  return MzTimeline(
                    controller: timeline,
                    child: MzTable.builder(
                      controller: timeline,
                      rowCount: 2,
                      rowKey: (i) => i,
                      itemExtent: 40,
                      rowDetails: MzRowDetails(
                        expanded: expanded,
                        builder: (_, _) => const SizedBox(height: 100),
                      ),
                      foregroundBuilder: (_) => MzTimelineLinks(
                        controller: timeline,
                        rowExtent: 40,
                        links: const [MzTimelineLink(from: 0, to: 1)],
                        onLinkTap: (link, _) => taps.add(link),
                      ),
                      columns: [
                        MzColumn(
                          id: 'name',
                          width: const MzColumnWidth.fixed(100),
                          pin: MzColumnPin.leading,
                          text: (i) => 'Row $i',
                        ),
                        MzTimeline.column(
                          controller: timeline,
                          barOf: (i) => switch (i) {
                            0 => MzTimelineBar(
                              start: DateTime(2026, 1, 5),
                              end: DateTime(2026, 1, 11),
                            ),
                            1 => MzTimelineBar(
                              start: DateTime(2026, 1, 14),
                              end: DateTime(2026, 1, 20),
                            ),
                            _ => null,
                          },
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      // Collapsed: row 1 center is 72 + 40 + 20 = 132.
      const midX = 100 + 12 * 28.0;
      await tester.tapAt(
        const Offset(midX, 132),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump(kDoubleTapTimeout);
      expect(taps, const [MzTimelineLink(from: 0, to: 1)]);
      taps.clear();

      // Expand row 0's 100 px detail panel -> row 1 center shifts to 232.
      setHostState(() => expanded = const {0});
      await tester.pumpAndSettle();
      await tester.tapAt(
        const Offset(midX, 132),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump(kDoubleTapTimeout);
      expect(taps, isEmpty, reason: 'unshifted y=132 must miss');

      await tester.tapAt(
        const Offset(midX, 232),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump(kDoubleTapTimeout);
      expect(taps, const [MzTimelineLink(from: 0, to: 1)]);
    },
  );

  testWidgets(
    'touch tap tolerance is >= 44 px band while mouse stays tight (10 px)',
    (tester) async {
      final h = await pumpTimeline(
        tester,
        rows: defaultTimelineRows(lastStart: DateTime(2026, 1, 14)),
        links: const [MzTimelineLink(from: 0, to: 2)],
      );
      await tester.pump();
      final x = at(DateTime(2026, 1, 12), 0, dx: 0).dx + 8;
      final y = at(DateTime(2026), 1).dy;

      // 14 px away: mouse click passes through (not a link hit).
      await tester.tapAt(Offset(x + 14, y), kind: PointerDeviceKind.mouse);
      await tester.pump(kDoubleTapTimeout);
      expect(h.log, isNot(contains('tap link 0')));

      h.log.clear();
      // 14 px away: touch tap hits the link (>= 22 px half-width).
      await tester.tapAt(Offset(x + 14, y));
      await tester.pump(kDoubleTapTimeout);
      expect(h.log, ['tap link 0']);

      h.log.clear();
      // 30 px away: even touch tap misses (> 22 px half-width).
      await tester.tapAt(Offset(x + 30, y));
      await tester.pump(kDoubleTapTimeout);
      expect(h.log, isNot(contains('tap link 0')));
    },
  );

  testWidgets(
    'conflicting links render dashed stroke distinct from solid links '
    '(WCAG 1.4.1)',
    (tester) async {
      // Conflict: row 0 ends 11 Jan, row 2 starts 8 Jan (before row 0 ends).
      await pumpTimeline(
        tester,
        rows: defaultTimelineRows(lastStart: DateTime(2026, 1, 8)),
        links: const [MzTimelineLink(from: 0, to: 2)],
      );
      await tester.pump();
      final conflictRender = tester.renderObject<RenderBox>(
        find.byType(MzTimelineLinks),
      );
      // Batched stroke path (dashed) + batched arrowhead path.
      Path? conflictStroke;
      expect(
        conflictRender,
        paints..path(
          includes: const [],
          // Capture the first drawn path (the dashed stroke).
        ),
      );
      // Compare contour count: a dashed line has many disjoint sub-paths
      // (moveTo/lineTo per dash), whereas a solid line has 1 contour.
      final conflictMetrics = _capturedStrokeContours(conflictRender);
      expect(
        conflictMetrics,
        greaterThan(5),
        reason: 'conflicting link must paint as dashed segments',
      );

      // Now pump a non-conflicting link: row 2 starts 14 Jan (after 11 Jan).
      await pumpTimeline(
        tester,
        rows: defaultTimelineRows(lastStart: DateTime(2026, 1, 14)),
        links: const [MzTimelineLink(from: 0, to: 2)],
      );
      await tester.pump();
      final normalRender = tester.renderObject<RenderBox>(
        find.byType(MzTimelineLinks),
      );
      final normalMetrics = _capturedStrokeContours(normalRender);
      expect(
        normalMetrics,
        1,
        reason: 'non-conflicting link paints as 1 continuous solid contour',
      );
      expect(conflictStroke, isNull);
    },
  );

  testWidgets(
    'standalone rowOf with inverted dates (start > end) normalizes without '
    'AssertionError (#20 P0-2)',
    (tester) async {
      final timeline = MzTimelineController(
        start: DateTime(2026),
        end: DateTime(2026, 12, 31),
        today: DateTime(2026),
        initialDate: DateTime(2026),
      );
      addTearDown(timeline.dispose);

      // Stand-alone MzTimelineLinks (no timeline column -> barOf == null)
      // inside a table whose timeline column is on a different columnId.
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 800,
              height: 300,
              child: MzTimeline(
                controller: timeline,
                child: MzTable.builder(
                  controller: timeline,
                  rowCount: 2,
                  rowKey: (i) => i,
                  itemExtent: 40,
                  foregroundBuilder: (_) => MzTimelineLinks(
                    controller: timeline,
                    columnId: 'standalone-links',
                    rowExtent: 40,
                    links: const [MzTimelineLink(from: 0, to: 1)],
                    rowOf: (key) => switch (key) {
                      0 => (
                        index: 0,
                        start: DateTime(2026, 1, 15),
                        end: DateTime(2026, 1, 10), // inverted!
                      ),
                      1 => (
                        index: 1,
                        start: DateTime(2026, 1, 20),
                        end: DateTime(2026, 1, 18), // inverted!
                      ),
                      _ => null,
                    },
                  ),
                  columns: [
                    MzTimeline.column(controller: timeline, barOf: (_) => null),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'long 5,000-row conflict link clips dashed stroke to visible viewport '
    '(#20 P1-2, #28 P0-3)',
    (tester) async {
      final timeline = MzTimelineController(
        start: DateTime(2026),
        end: DateTime(2026, 12, 31),
        today: DateTime(2026),
        initialDate: DateTime(2026),
      );
      addTearDown(timeline.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 800,
              height: 300,
              child: MzTimeline(
                controller: timeline,
                child: MzTable.builder(
                  controller: timeline,
                  rowCount: 5000,
                  rowKey: (i) => i,
                  itemExtent: 40,
                  foregroundBuilder: (_) => MzTimelineLinks(
                    controller: timeline,
                    rowExtent: 40,
                    links: const [MzTimelineLink(from: 0, to: 4999)],
                    rowOf: (key) => switch (key) {
                      0 => (
                        index: 0,
                        start: DateTime(2026, 1, 15),
                        end: DateTime(2026, 1, 20),
                      ),
                      4999 => (
                        index: 4999,
                        start: DateTime(2026, 1, 5),
                        end: DateTime(2026, 1, 10),
                      ),
                      _ => null,
                    },
                  ),
                  columns: [
                    MzColumn(
                      id: 'name',
                      width: const MzColumnWidth.fixed(100),
                      pin: MzColumnPin.leading,
                      text: (i) => 'Row $i',
                    ),
                    MzTimeline.column(
                      controller: timeline,
                      barOf: (i) => switch (i) {
                        0 => MzTimelineBar(
                          start: DateTime(2026, 1, 15),
                          end: DateTime(2026, 1, 20),
                        ),
                        4999 => MzTimelineBar(
                          start: DateTime(2026, 1, 5),
                          end: DateTime(2026, 1, 10),
                        ),
                        _ => null,
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      final render = tester.renderObject<RenderBox>(
        find.byType(MzTimelineLinks),
      );
      final contours = _capturedStrokeContours(render);
      // 200,000 px unclipped would emit ~20,000 contours; clipped to 300 px
      // viewport emits only visible dashes (< 100).
      expect(contours, greaterThan(5));
      expect(contours, lessThan(100));
    },
  );

  testWidgets(
    'ungrouped fixed-height table with empty MzTableGrouping does not enable '
    'variable-layout walk (#28 P0-1)',
    (tester) async {
      final timeline = MzTimelineController(
        start: DateTime(2026),
        end: DateTime(2026, 12, 31),
        today: DateTime(2026),
        initialDate: DateTime(2026),
      );
      addTearDown(timeline.dispose);
      final vertical = ScrollController();
      addTearDown(vertical.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 800,
              height: 300,
              child: MzTimeline(
                controller: timeline,
                child: MzTable.builder(
                  controller: timeline,
                  rowCount: 100,
                  rowKey: (i) => i,
                  itemExtent: 40,
                  verticalDetails: ScrollableDetails.vertical(
                    controller: vertical,
                  ),
                  grouping: const MzTableGrouping(),
                  foregroundBuilder: (_) => MzTimelineLinks(
                    controller: timeline,
                    rowExtent: 40,
                    links: const [MzTimelineLink(from: 0, to: 1)],
                  ),
                  columns: [
                    MzColumn(
                      id: 'name',
                      width: const MzColumnWidth.fixed(100),
                      pin: MzColumnPin.leading,
                      text: (i) => 'Row $i',
                    ),
                    MzTimeline.column(
                      controller: timeline,
                      barOf: (i) => MzTimelineBar(
                        start: DateTime(2026, 1, 5 + (i % 10)),
                        end: DateTime(2026, 1, 10 + (i % 10)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      // Scroll vertically: should not re-route already-routed links.
      final before =
          tester
                  .renderObject(find.byType(MzTimelineLinks))
                  .toDiagnosticsNode()
                  .getProperties()
                  .firstWhere((p) => p.name == 'routes')
                  .value!
              as int;
      vertical.jumpTo(80);
      await tester.pump();
      vertical.jumpTo(0);
      await tester.pump();
      final after =
          tester
                  .renderObject(find.byType(MzTimelineLinks))
                  .toDiagnosticsNode()
                  .getProperties()
                  .firstWhere((p) => p.name == 'routes')
                  .value!
              as int;
      expect(after, before);
    },
  );

  testWidgets(
    'draft link uses draft.fromRow instead of stale source rect (#20 P1-7)',
    (tester) async {
      final h = await pumpTimeline(
        tester,
        rows: defaultTimelineRows(lastStart: DateTime(2026, 1, 14)),
      );
      await tester.pump();
      final lines = tester.renderObject<RenderBox>(
        find.byType(MzTimelineLinks),
      );

      // Simulate a stale source rect positioned over row 2 while fromRow is 0.
      final row2Bar = at(DateTime(2026, 1, 16), 2);
      final row0Bar = at(DateTime(2026, 1, 8), 0);
      // Pointing at row 0 (fromRow == 0) must NOT ring row 0 even though
      // draft.source is stale over row 2.
      h.timeline.linkDraft.value = (
        from: 0,
        fromRow: 0,
        fromEnd: true,
        source: Rect.fromCenter(center: row2Bar, width: 40, height: 20),
        pointer: row0Bar,
      );
      await tester.pump();
      expect(lines, isNot(paints..rrect()));

      // Pointing at row 2 (row != fromRow) DOES ring row 2.
      h.timeline.linkDraft.value = (
        from: 0,
        fromRow: 0,
        fromEnd: true,
        source: Rect.fromCenter(center: row2Bar, width: 40, height: 20),
        pointer: row2Bar,
      );
      await tester.pump();
      expect(lines, paints..rrect());

      h.timeline.linkDraft.value = null;
      await tester.pump();
    },
  );

  testWidgets(
    'unmounting and clearing MzTimelineLinks releases all resources cleanly '
    '(#28 P1-3)',
    (tester) async {
      final timeline = MzTimelineController(
        start: DateTime(2026),
        end: DateTime(2026, 12, 31),
        today: DateTime(2026),
        initialDate: DateTime(2026),
      );
      addTearDown(timeline.dispose);
      var showTable = true;
      var links = [
        for (var i = 0; i < 20; i++) MzTimelineLink(from: i, to: i + 1),
      ];
      late StateSetter setHostState;

      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 800,
              height: 300,
              child: StatefulBuilder(
                builder: (context, setState) {
                  setHostState = setState;
                  if (!showTable) return const SizedBox.shrink();
                  return MzTimeline(
                    controller: timeline,
                    child: MzTable.builder(
                      controller: timeline,
                      rowCount: 25,
                      rowKey: (i) => i,
                      itemExtent: 40,
                      foregroundBuilder: (_) => MzTimelineLinks(
                        controller: timeline,
                        rowExtent: 40,
                        links: links,
                        onLinkTap: (_, _) {},
                      ),
                      columns: [
                        MzTimeline.column(
                          controller: timeline,
                          barOf: (i) => MzTimelineBar(
                            start: DateTime(2026, 1, 5 + (i % 10)),
                            end: DateTime(2026, 1, 9 + (i % 10)),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      setHostState(() => links = const []);
      await tester.pump();
      setHostState(() => showTable = false);
      await tester.pump();
      // leak_tracker verifies 0 leaked FocusNode, TapGestureRecognizer, or
      // render/element objects in tearDownAll.
      expect(find.byType(MzTimelineLinks), findsNothing);
    },
  );

  testWidgets(
    '_syncRowGeometry with variable heights ignores parked rows under '
    'MzMountPacing and nested tables',
    (tester) async {
      final timeline = MzTimelineController(
        start: DateTime(2026),
        end: DateTime(2026, 12, 31),
        today: DateTime(2026),
        initialDate: DateTime(2026),
      );
      final nestedTimeline = MzTimelineController(
        start: DateTime(2026),
        end: DateTime(2026, 12, 31),
        today: DateTime(2026),
        initialDate: DateTime(2026),
      );
      addTearDown(timeline.dispose);
      addTearDown(nestedTimeline.dispose);
      final taps = <MzTimelineLink>[];
      var batch = 0;
      var expandNested = false;
      late StateSetter rebuild;

      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 800,
              height: 400,
              child: StatefulBuilder(
                builder: (context, setState) {
                  rebuild = setState;
                  return MzTimeline(
                    controller: timeline,
                    child: MzTable.builder(
                      controller: timeline,
                      dataVersion: batch,
                      rowCount: 4,
                      rowKey: (i) => 'b$batch-$i',
                      performance: const MzTablePerformance(
                        pacing: MzMountPacing(
                          progressiveMounting: true,
                          chunkedMountBudget: 4,
                        ),
                      ),
                      rowDetails: MzRowDetails(
                        expanded: expandNested ? {'b$batch-2'} : const {},
                        builder: (_, _) => SizedBox(
                          height: 120,
                          child: MzTimeline(
                            controller: nestedTimeline,
                            child: MzTable.builder(
                              controller: nestedTimeline,
                              rowCount: 2,
                              rowKey: (i) => 'nested-$i',
                              itemExtent: 40,
                              columns: [
                                MzTimeline.column(
                                  controller: nestedTimeline,
                                  barOf: (i) => MzTimelineBar(
                                    start: DateTime(2026, 1, 5),
                                    end: DateTime(2026, 1, 11),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      foregroundBuilder: (_) => MzTimelineLinks(
                        controller: timeline,
                        rowExtent: 40,
                        links: const [MzTimelineLink(from: 0, to: 1)],
                        onLinkTap: (link, _) => taps.add(link),
                      ),
                      columns: [
                        MzColumn(
                          id: 'name',
                          width: const MzColumnWidth.fixed(100),
                          pin: MzColumnPin.leading,
                          cellBuilder: (_, v) => SizedBox(
                            height: batch == 0 && v.row == 0 ? 120 : 40,
                            child: Text('b$batch-r${v.row}'),
                          ),
                        ),
                        MzTimeline.column(
                          controller: timeline,
                          barOf: (i) => switch (i) {
                            0 => MzTimelineBar(
                              start: DateTime(2026, 1, 5),
                              end: DateTime(2026, 1, 11),
                            ),
                            1 => MzTimelineBar(
                              start: DateTime(2026, 1, 14),
                              end: DateTime(2026, 1, 20),
                            ),
                            _ => null,
                          },
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final sliver = tester.renderObject<RenderSliver>(find.byType(MzSliver));
      final oldRow1Y = mzGlobalRectOf(
        mzDataRowWhere(sliver, (r) => r.index == 1),
      )!.center.dy;
      const midX = 100 + 12 * 28.0;

      // Batch 0: row 0 is 120px tall, so row 1's live link endpoint is around
      // oldRow1Y (~212).
      await tester.tapAt(
        Offset(midX, oldRow1Y),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump(kDoubleTapTimeout);
      expect(taps, const [MzTimelineLink(from: 0, to: 1)]);
      taps.clear();

      // Swap to batch 1 (all rows 40px tall) + open nested table in row 2
      // detail: batch-0 rows are parked in RenderMzSliver._parked at stale y.
      rebuild(() {
        batch = 1;
        expandNested = true;
      });
      await tester.pump();
      expect(tester.takeException(), isNull);

      var parkedBatch0 = 0;
      void countParked(RenderObject n) {
        if (n is RenderMzTableRow && '${n.rowKey}'.startsWith('b0-')) {
          parkedBatch0++;
        } else {
          n.visitChildren(countParked);
        }
      }

      sliver.visitChildren(countParked);
      expect(parkedBatch0, greaterThan(0));

      final liveRow1Y = mzGlobalRectOf(
        mzDataRowWhere(sliver, (r) => r.index == 1),
      )!.center.dy;
      expect((oldRow1Y - liveRow1Y).abs(), greaterThan(60));

      // Stale parked batch-0 y must miss; live batch-1 row 1 y must hit
      // (neither parked rows nor nested RenderMzTableNode overwrote next[1]).
      await tester.tapAt(
        Offset(midX, oldRow1Y),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump(kDoubleTapTimeout);
      expect(taps, isEmpty, reason: 'stale parked geometry must not overwrite');

      await tester.tapAt(
        Offset(midX, liveRow1Y),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump(kDoubleTapTimeout);
      expect(taps, const [MzTimelineLink(from: 0, to: 1)]);

      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    '_syncRowGeometry with variable heights ignores kept-alive offstage rows '
    'so live row geometry and offscreen drift stay intact',
    (tester) async {
      final timeline = MzTimelineController(
        start: DateTime(2026),
        end: DateTime(2026, 12, 31),
        today: DateTime(2026),
        initialDate: DateTime(2026),
      );
      final scroll = ScrollController();
      addTearDown(timeline.dispose);
      addTearDown(scroll.dispose);
      final taps = <MzTimelineLink>[];

      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 800,
              height: 260,
              child: MzTableTheme(
                data: const MzTableThemeData(dataRowHeight: 20),
                child: MzTimeline(
                  controller: timeline,
                  child: MzTable.builder(
                    controller: timeline,
                    rowCount: 40,
                    rowKey: (i) => i,
                    verticalDetails: ScrollableDetails.vertical(
                      controller: scroll,
                    ),
                    foregroundBuilder: (_) => MzTimelineLinks(
                      controller: timeline,
                      rowExtent: 60,
                      links: const [MzTimelineLink(from: 12, to: 28)],
                      onLinkTap: (link, _) => taps.add(link),
                    ),
                    columns: [
                      MzColumn(
                        id: 'name',
                        width: const MzColumnWidth.fixed(100),
                        pin: MzColumnPin.leading,
                        cellBuilder: (_, v) => _KeepAliveTimelineNameCell(
                          label: 'Row ${v.row}',
                          height: 20,
                          keepAlive: v.row == 0,
                        ),
                      ),
                      MzTimeline.column(
                        controller: timeline,
                        barOf: (i) => switch (i) {
                          12 => MzTimelineBar(
                            start: DateTime(2026, 1, 5),
                            end: DateTime(2026, 1, 11),
                          ),
                          28 => MzTimelineBar(
                            start: DateTime(2026, 1, 14),
                            end: DateTime(2026, 1, 20),
                          ),
                          _ => null,
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // Scroll to contentY=520 (rows 26..34 visible). Row 0 is offstage in
      // RenderMzSliver._keptAlive, and row 12 (contentY=240) is unmounted
      // above cacheExtent. With rowExtent=60, if kept-alive row 0 corrupted
      // _minMeasuredRow to 0, _verticalSpanOf(12) would fall back to 12*60=720
      // (BELOW row 28 at 560) instead of drifting ABOVE row 28.
      scroll.jumpTo(520);
      await tester.pumpAndSettle();

      final sliver = tester.renderObject<RenderSliver>(find.byType(MzSliver));
      var keptRow0 = 0;
      void countKept(RenderObject n) {
        if (n is RenderMzTableRow &&
            n.role == MzTableRowRole.data &&
            n.index == 0) {
          keptRow0++;
        } else {
          n.visitChildren(countKept);
        }
      }

      sliver.visitChildren(countKept);
      expect(keptRow0, 1);

      final row27Rect = mzGlobalRectOf(
        mzDataRowWhere(sliver, (r) => r.index == 27),
      )!;
      final row30Rect = mzGlobalRectOf(
        mzDataRowWhere(sliver, (r) => r.index == 30),
      )!;
      // The vertical leg drops from Jan 11's bar end (+ 8 px lead-out).
      final legX = at(DateTime(2026, 1, 12), 0, dx: 0).dx + 8;

      // Link 12 -> 28 enters row 28 from ABOVE (passes through row 27).
      await tester.tapAt(
        Offset(legX, row27Rect.center.dy),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump(kDoubleTapTimeout);
      expect(taps, const [MzTimelineLink(from: 12, to: 28)]);
      taps.clear();

      // Link 12 -> 28 must NOT extend below row 28 into row 30.
      await tester.tapAt(
        Offset(legX, row30Rect.center.dy),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump(kDoubleTapTimeout);
      expect(taps, isEmpty);
    },
  );
}

class _KeepAliveTimelineNameCell extends StatefulWidget {
  const _KeepAliveTimelineNameCell({
    required this.label,
    required this.height,
    required this.keepAlive,
  });

  final String label;
  final double height;
  final bool keepAlive;

  @override
  State<_KeepAliveTimelineNameCell> createState() =>
      _KeepAliveTimelineNameCellState();
}

class _KeepAliveTimelineNameCellState extends State<_KeepAliveTimelineNameCell>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => widget.keepAlive;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return SizedBox(height: widget.height, child: Text(widget.label));
  }
}

int _capturedStrokeContours(RenderBox box) {
  final recorder = _StrokePathRecorder();
  final layer = ContainerLayer();
  try {
    final context = _RecordingPaintingContext(recorder, layer, box.paintBounds);
    box.paint(context, Offset.zero);
    return recorder.strokePaths.fold<int>(
      0,
      (sum, p) => sum + p.computeMetrics().length,
    );
  } finally {
    layer.dispose();
  }
}

class _RecordingPaintingContext extends PaintingContext {
  _RecordingPaintingContext(
    this._canvas,
    super._containerLayer,
    super.estimatedBounds,
  );

  final Canvas _canvas;

  @override
  Canvas get canvas => _canvas;
}

class _StrokePathRecorder implements Canvas {
  final List<Path> strokePaths = [];

  @override
  void drawPath(Path path, Paint paint) {
    if (paint.style == PaintingStyle.stroke) {
      strokePaths.add(Path.from(path));
    }
  }

  @override
  void noSuchMethod(Invocation invocation) {}
}
