// The dependency lines over a timeline's rows (MzTimelineLinks through the
// table's foregroundBuilder): the dependency-line cases of the legacy
// test/legacy/timeline/mz_timeline_test.dart on the new core, where rows
// are placed by rowOf (or by the key as an index) at the rows' height,
// where the table's layout puts its rows: under leading pinned rows, under
// a header that scrolls away and in a sliver table under other slivers
// (rewritten past legacy, which placed them by the rows' scroll alone).

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/timeline.dart';

import '../support/timeline_harness.dart';

void main() {
  const at = TimelineHarness.at;

  testWidgets('dependency lines paint in their own layer', (tester) async {
    final timeline = MzTimelineController(
      start: DateTime(2026),
      end: DateTime(2026, 12, 31),
    );
    addTearDown(timeline.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: MzTimelineLinks(
          controller: timeline,
          links: const [],
          rowExtent: 40,
        ),
      ),
    );
    expect(
      tester.renderObject(find.byType(MzTimelineLinks)).isRepaintBoundary,
      isTrue,
    );
  });

  testWidgets('dependency lines can be clicked', (tester) async {
    final h = await pumpTimeline(
      tester,
      rows: defaultTimelineRows(lastStart: DateTime(2026, 1, 14)),
      links: const [MzTimelineLink(from: 0, to: 2)],
    );
    await tester.pump();
    // The line leaves row 0's bar (ends at Jan 12's start) 8 to the
    // right and runs down past row 1.
    final x = at(DateTime(2026, 1, 12), 0, dx: 0).dx + 8;
    await tester.tapAt(Offset(x, at(DateTime(2026), 1).dy));
    await tester.pump(kDoubleTapTimeout);
    expect(h.log, ['tap link 0']);
    // Elsewhere clicks go to the rows.
    await tester.tapAt(Offset(x + 40, at(DateTime(2026), 1).dy));
    await tester.pump(kDoubleTapTimeout);
    expect(h.log, ['tap link 0', isNot(startsWith('tap link'))]);
  });

  testWidgets('lines reach rows scrolled out of view with rowOf', (
    tester,
  ) async {
    // Rewritten to the contract: the table owns no data, so rowOf places
    // every row a line joins, the one on screen too (legacy asked the
    // row cells on screen). Row 30, keyed 99, is far below; its bar
    // starts after row 0's ends.
    final rows = [
      for (var i = 0; i < 40; i++)
        switch (i) {
          0 => TimelineRow(0, DateTime(2026, 1, 5), DateTime(2026, 1, 11)),
          30 => TimelineRow(99, DateTime(2026, 1, 20), DateTime(2026, 1, 22)),
          _ => TimelineRow(i, null, null),
        },
    ];
    final h = await pumpTimeline(
      tester,
      rows: rows,
      links: const [MzTimelineLink(from: 0, to: 99)],
      rowOf: (key) => switch (key) {
        0 => (
          index: 0,
          start: DateTime(2026, 1, 5),
          end: DateTime(2026, 1, 11),
        ),
        99 => (
          index: 30,
          start: DateTime(2026, 1, 20),
          end: DateTime(2026, 1, 22),
        ),
        _ => null,
      },
    );
    await tester.pump();
    // The line leaves row 0's bar 8 to the right and runs down off the
    // bottom of the view.
    final x = at(DateTime(2026, 1, 12), 0, dx: 0).dx + 8;
    await tester.tapAt(Offset(x, 280));
    await tester.pump(kDoubleTapTimeout);
    expect(h.log, ['tap link 0']);
  });

  testWidgets('a line being drawn follows the pointer and rings the bar '
      'it would join', (tester) async {
    await pumpTimeline(
      tester,
      rows: defaultTimelineRows(lastStart: DateTime(2026, 1, 14)),
    );
    final lines = tester.renderObject<RenderBox>(find.byType(MzTimelineLinks));
    final dot = at(DateTime(2026, 1, 12), 0, dx: 10);
    final gesture = await tester.startGesture(
      dot,
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveBy(const Offset(20, 20));
    await tester.pump();
    expect(
      lines,
      paints
        ..line()
        ..circle(),
    );
    await gesture.moveTo(at(DateTime(2026, 1, 16), 2));
    await tester.pump();
    expect(
      lines,
      paints
        ..rrect()
        ..line()
        ..circle(),
    );
    await gesture.up();
    await tester.pump();
    expect(lines, isNot(paints..line()));
  });

  group('the rows start where the table lays them out', () {
    // Twenty rows of 40 under the timeline's 72 high header; row 3's bar
    // runs 5 to 11 Jan and row 4's from 14 Jan, with a line between
    // them: it leaves row 3's bar 8 to the right of its end and runs down
    // to row 4's middle.
    const x = 100 + 11 * 28.0 + 8;

    Future<List<String>> pump(
      WidgetTester tester, {
      MzTablePinning? pinning,
      MzTableHeader header = const MzTableHeader(),
      double? above,
    }) async {
      final log = <String>[];
      final timeline = MzTimelineController(
        start: DateTime(2026),
        end: DateTime(2026, 12, 31),
        today: DateTime(2026),
        initialDate: DateTime(2026),
      );
      addTearDown(timeline.dispose);
      MzTimelineBar? barOf(int i) => switch (i) {
        3 => MzTimelineBar(
          start: DateTime(2026, 1, 5),
          end: DateTime(2026, 1, 11),
        ),
        4 => MzTimelineBar(
          start: DateTime(2026, 1, 14),
          end: DateTime(2026, 1, 20),
        ),
        _ => null,
      };
      final columns = [
        MzColumn(
          id: 'name',
          width: const MzColumnWidth.fixed(100),
          pin: MzColumnPin.leading,
          text: (i) => 'Row $i',
        ),
        MzTimeline.column(controller: timeline, barOf: barOf),
      ];
      Widget lines(BuildContext context) => MzTimelineLinks(
        controller: timeline,
        links: const [MzTimelineLink(from: 3, to: 4)],
        rowExtent: 40,
        onLinkTap: (link, _) => log.add('tap link ${link.from}'),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 800,
              height: 500,
              child: MzTimeline(
                controller: timeline,
                child: above == null
                    ? MzTable.builder(
                        controller: timeline,
                        rowCount: 20,
                        rowKey: (i) => i,
                        itemExtent: 40,
                        header: header,
                        pinning: pinning,
                        foregroundBuilder: lines,
                        columns: columns,
                      )
                    : CustomScrollView(
                        slivers: [
                          SliverToBoxAdapter(child: SizedBox(height: above)),
                          MzSliverTable.builder(
                            controller: timeline,
                            rowCount: 20,
                            rowKey: (i) => i,
                            itemExtent: 40,
                            header: header,
                            pinning: pinning,
                            foregroundBuilder: lines,
                            columns: columns,
                          ),
                        ],
                      ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      return log;
    }

    ScrollPosition rows(WidgetTester tester) => tester
        .state<ScrollableState>(
          find
              .byWidgetPredicate(
                (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
              )
              .first,
        )
        .position;

    Future<void> tap(WidgetTester tester, double y) async {
      await tester.tapAt(Offset(x, y), kind: PointerDeviceKind.mouse);
      await tester.pump(kDoubleTapTimeout);
    }

    testWidgets('under leading pinned rows', (tester) async {
      final log = await pump(
        tester,
        pinning: const MzTablePinning(leadingRowCount: 2),
      );
      // Rows 3 and 4 are where the table lays them (their middles at 212
      // and 252), not two rows lower under the pinned ones.
      await tap(tester, 312);
      expect(log, isEmpty);
      await tap(tester, 232);
      expect(log, ['tap link 3']);
      // Scrolled, the line follows the rows under the pinned ones.
      rows(tester).jumpTo(40);
      await tester.pump();
      await tap(tester, 192);
      expect(log, ['tap link 3', 'tap link 3']);
    });

    testWidgets('under a header that scrolls away', (tester) async {
      final log = await pump(
        tester,
        header: const MzTableHeader(pinned: false),
      );
      rows(tester).jumpTo(30);
      await tester.pump();
      // Rows 3 and 4 scrolled up by 30 with the header: their middles at
      // 182 and 222.
      await tap(tester, 162);
      expect(log, isEmpty);
      await tap(tester, 202);
      expect(log, ['tap link 3']);
    });

    testWidgets('in a sliver table under other slivers', (tester) async {
      final log = await pump(tester, above: 100);
      // Under the 100 above: row 3's middle at 312, row 4's at 352.
      await tap(tester, 332);
      expect(log, ['tap link 3']);
      // Scrolled past what is above by 30, under the pinned header.
      rows(tester).jumpTo(130);
      await tester.pump();
      await tap(tester, 102);
      expect(log, ['tap link 3']);
      await tap(tester, 202);
      expect(log, ['tap link 3', 'tap link 3']);
    });

    testWidgets(
      'rejects invalid rowExtent and tolerates cyclic, self-loop, dangling, '
      'and negative-index links without throwing',
      (tester) async {
        expect(
          () => MzTimelineLinks(links: const [], rowExtent: double.infinity),
          throwsAssertionError,
        );
        expect(
          () => MzTimelineLinks(links: const [], rowExtent: 0),
          throwsAssertionError,
        );

        final timeline = MzTimelineController(
          start: DateTime(2026),
          end: DateTime(2026, 4),
          today: DateTime(2026, 1, 10),
        );
        addTearDown(timeline.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: SizedBox(
              width: 800,
              height: 300,
              child: MzTable.builder(
                controller: timeline,
                rowCount: 3,
                rowKey: (i) => i,
                itemExtent: 40,
                foregroundBuilder: (_) => MzTimelineLinks(
                  controller: timeline,
                  rowExtent: 40,
                  links: const [
                    MzTimelineLink(from: 0, to: 1),
                    MzTimelineLink(from: 1, to: 0),
                    MzTimelineLink(from: 0, to: 0),
                    MzTimelineLink(from: -1, to: 1),
                    MzTimelineLink(from: 'missing', to: 2),
                  ],
                ),
                columns: [
                  MzTimeline.column(
                    controller: timeline,
                    barOf: (i) => MzTimelineBar(
                      start: DateTime(2026, 1, 5 + i * 3),
                      end: DateTime(2026, 1, 9 + i * 3),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
      },
    );
  });
}
