// Dependency lines read the app's rows again on every build (ruling
// A10-1, audit 10 H10-3): no answer of rowOf or of the column's bars is
// kept on the table's rows stamp or the app's dataVersion. The app moves
// bar 0 three days later (the MzTimelineEditing.onChanged write) while it
// holds a dataVersion for its order, as MzTableDelegate.dataVersion
// allows; the line leaves the bar's new end. Control: the same app
// without a version.
// Port of audit 10's repro-tests/contract/links_rows_stamp_cache_test.dart.

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/timeline.dart';

import '../support/timeline_harness.dart';

class _Host extends StatefulWidget {
  const _Host({required this.timeline, required this.versioned});
  final MzTimelineController timeline;
  final bool versioned;
  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  List<TimelineRow> rows = defaultTimelineRows(
    lastStart: DateTime(2026, 1, 14),
  );

  void moveFirst(int days) => setState(() {
    final r = rows[0];
    rows = [
      TimelineRow(
        r.id,
        r.start!.add(Duration(days: days)),
        r.end!.add(Duration(days: days)),
      ),
      ...rows.skip(1),
    ];
  });

  @override
  Widget build(BuildContext context) => MzTimeline(
    controller: widget.timeline,
    child: Builder(
      builder: (context) => MzTable.builder(
        rowCount: rows.length,
        rowKey: (i) => rows[i].id,
        // The order version: a date edit keeps order, kinds and heights.
        dataVersion: widget.versioned ? 'order-1' : null,
        itemExtent: 40,
        controller: widget.timeline,
        foregroundBuilder: (context) => MzTimelineLinks(
          links: const [MzTimelineLink(from: 0, to: 2)],
          rowExtent: 40,
          onLinkTap: (_, _) {},
        ),
        columns: [
          MzColumn(
            id: 'name',
            width: const MzColumnWidth.fixed(100),
            pin: MzColumnPin.leading,
            text: (i) => 'Row ${rows[i].id}',
          ),
          MzTimeline.column(
            controller: MzTimeline.of(context),
            barOf: (i) => switch (rows[i]) {
              TimelineRow(:final start?, :final end?, :final id) =>
                MzTimelineBar(start: start, end: end, label: 'B$id'),
              _ => null,
            },
          ),
        ],
      ),
    ),
  );
}

void main() {
  bool onLine(WidgetTester tester, Offset position) {
    final result = HitTestResult();
    tester.binding.hitTestInView(result, position, tester.view.viewId);
    final links = tester.renderObject(find.byType(MzTimelineLinks));
    return result.path.any((entry) => entry.target == links);
  }

  for (final versioned in [false, true]) {
    testWidgets('a dependency line follows a bar the app moved '
        '(held dataVersion: $versioned)', (tester) async {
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
              child: _Host(timeline: timeline, versioned: versioned),
            ),
          ),
        ),
      );
      await tester.pump();
      final rowOne = TimelineHarness.at(DateTime(2026), 1).dy;
      // Bar 0 ends 11 Jan: the line turns down at x 416.
      expect(onLine(tester, Offset(416, rowOne - 15)), isTrue);
      tester.state<_HostState>(find.byType(_Host)).moveFirst(3);
      await tester.pump();
      await tester.pump(kDoubleTapTimeout);
      // Three days later: it turns down at x 500.
      expect(onLine(tester, Offset(416, rowOne - 15)), isFalse);
      expect(onLine(tester, Offset(500, rowOne - 15)), isTrue);
    });
  }
}
