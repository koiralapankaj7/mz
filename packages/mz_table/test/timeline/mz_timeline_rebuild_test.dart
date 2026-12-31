// The app building its table again with the timeline column made anew, as
// apps do. Port of test/legacy/timeline/mz_timeline_rebuild_test.dart,
// rewritten to R13: a column is compared by nothing, so a new columns
// list makes a new plan and the rows on screen read their cells again
// (O(visible)); every data row keeps its element (contract A5: the table
// build updates the rows on screen at their index), and the header stays
// attached. Other settings show at once.

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/timeline.dart';

import '../support/perf_harness.dart';
import '../support/table_harness.dart';

class _Task {
  const _Task(this.id, this.start, this.end);
  final int id;
  final DateTime start;
  final DateTime end;
}

final List<_Task> _tasks = [
  for (var i = 0; i < 200; i++)
    _Task(i, DateTime(2026, 1, 5 + i % 30), DateTime(2026, 1, 11 + i % 30)),
];

void _changed(MzTimelineBarChange bar) {}

// Not a constant, so the editing settings are built anew in every build.
// ignore: prefer_const_declarations
final int _newBarDays = 7;

void main() {
  late MzTimelineController timeline;
  late StateSetter rebuild;
  final read = <int>{};
  double? barHeight;

  MzTimelineBar barOf(int i) {
    read.add(i);
    final t = _tasks[i];
    return MzTimelineBar(start: t.start, end: t.end, label: 'Task ${t.id}');
  }

  Future<void> pump(WidgetTester tester, MzColumn Function() column) async {
    timeline = MzTimelineController(
      start: DateTime(2026),
      end: DateTime(2026, 12, 31),
      today: DateTime(2026),
    );
    addTearDown(timeline.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            // The columns are built in every build, as apps do.
            return MzTable.builder(
              controller: timeline,
              rowCount: _tasks.length,
              rowKey: (i) => _tasks[i].id,
              itemExtent: 40,
              columns: [column()],
            );
          },
        ),
      ),
    );
    await tester.pump();
  }

  /// Builds the table again and returns what that frame cost.
  Future<Probe> rebuildTable(
    WidgetTester tester, [
    VoidCallback? change,
  ]) async {
    final header = tester.state(find.byType(MzTimelineHeader));
    final before = dataRowElements();
    read.clear();
    final p = await measureFrame(
      tester,
      () async => rebuild(change ?? () {}),
      rows: tableRows,
    );
    expect(
      identical(tester.state(find.byType(MzTimelineHeader)), header),
      isTrue,
      reason: 'the header cell stays',
    );
    expect(timeline.hasColumn, isTrue);
    final after = dataRowElements();
    expect(after, hasLength(before.length));
    // Contract A5 (ruling A9-6; rewritten by ix1 from the row widgets'
    // identity): the table build updates every row on screen at its
    // index, as `ListView.builder` does, and each keeps its element.
    for (var i = 0; i < after.length; i++) {
      expect(after[i], same(before[i]), reason: 'every data row stays');
    }
    barHeight = timeline.painter.style.barHeight;
    await unmount(tester);
    return p;
  }

  testWidgets('built again with the same settings, no data row is built and '
      'only the bars on screen are read', (tester) async {
    await pump(
      tester,
      () => MzTimeline.column(
        controller: timeline,
        barOf: barOf,
        style: const MzTimelineThemeData(barHeight: 18),
        lanes: [
          MzTimelineLane(
            label: 'Sprints',
            spans: [
              MzTimelineSpan(
                start: DateTime(2026, 1, 5),
                end: DateTime(2026, 1, 18),
                label: 'Sprint 1',
              ),
            ],
          ),
        ],
      ),
    );
    await rebuildTable(tester);
    // The rows on screen (600 high, 40 a row) and their cache.
    expect(read.length, lessThan(40));
  });

  testWidgets('so is an editable one', (tester) async {
    await pump(
      tester,
      () => MzTimeline.column(
        controller: timeline,
        barOf: barOf,
        editing: MzTimelineEditing(
          onChanged: _changed,
          newBarDays: _newBarDays,
        ),
      ),
    );
    await rebuildTable(tester);
    expect(read.length, lessThan(40));
  });

  testWidgets('other settings show at once', (tester) async {
    var height = 18.0;
    await pump(
      tester,
      () => MzTimeline.column(
        controller: timeline,
        barOf: barOf,
        style: MzTimelineThemeData(barHeight: height),
      ),
    );
    expect(timeline.painter.style.barHeight, 18);
    await rebuildTable(tester, () => height = 12);
    expect(barHeight, 12);
  });
}
