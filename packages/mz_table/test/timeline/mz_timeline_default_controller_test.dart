// Audit 9 M9-6: the controller MzTimeline makes goes to the table that
// shows its column (MzDefaultTableController, by MzTimeline.columnId), not
// to every table below. A second, unrelated table on the Gantt page (a
// people list) keeps its own cursor and draft: F2 in the Gantt table opens
// one editor, in that table.

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/timeline.dart';

import '../support/table_harness.dart';

Widget _editor(BuildContext context, MzTableVicinity cell, MzEditDraft d) =>
    MzCellTextEditor(cell: cell, draft: d);

Widget _table(String tag, {MzTimelineController? timeline}) => MzTable.builder(
  rowCount: 3,
  rowKey: (i) => i,
  itemExtent: 30,
  columns: [
    MzColumn(
      id: 'name',
      title: tag,
      width: const MzColumnWidth.fixed(120),
      text: (i) => '$tag$i',
      editor: _editor,
    ),
    if (timeline != null)
      MzTimeline.column(controller: timeline, barOf: (_) => null),
  ],
  editing: MzTableEditing(onEdit: (_) {}),
);

MzTableController? _shownBy(WidgetTester tester, int table) =>
    MzSliverTable.maybeControllerOf(
      tester.element(
        find
            .descendant(
              of: find.byType(MzSliverTable).at(table),
              matching: find.byWidgetPredicate((_) => true),
            )
            .first,
      ),
    );

void main() {
  for (final timelineTable in [false, true]) {
    testWidgets('a second table under MzTimeline keeps its own screen state '
        '(${timelineTable ? 'beside the timeline table' : 'no timeline '
                  'column'})', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: MzTimeline(
              start: DateTime(2026),
              end: DateTime(2026, 3, 31),
              today: DateTime(2026),
              child: Builder(
                builder: (context) => Column(
                  children: [
                    SizedBox(
                      height: 200,
                      width: 600,
                      child: _table(
                        'gantt',
                        timeline: timelineTable ? MzTimeline.of(context) : null,
                      ),
                    ),
                    SizedBox(height: 200, width: 600, child: _table('people')),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      final timeline = MzTimeline.of(
        tester.element(find.byType(MzSliverTable).first),
      );
      expect(identical(_shownBy(tester, 0), timeline), timelineTable);
      expect(identical(_shownBy(tester, 1), timeline), isFalse);
      // The first table in the tree is the Gantt one.
      final row = dataRow(1).first;
      await tester.tapAt(cellRect(tester, row, 'name')!.center);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.f2);
      await tester.pump();
      await tester.pump();
      // One edit was opened, in the Gantt table only.
      expect(find.byType(EditableText), findsOneWidget);
    });
  }
}
