// Port of test/legacy/timeline/mz_timeline_unbind_test.dart: a timeline
// column taken out of a table's columns, or a table that goes, lets go
// of the table (its header cell detaches the table's sideways position,
// as a scroll view's position detaches from its ScrollController).

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/timeline.dart';

MzTimelineBar _bar(int i) => MzTimelineBar(
  start: DateTime(2026, 3, 1 + i * 3),
  end: DateTime(2026, 3, 10 + i * 3),
);

const _name = MzColumn(
  id: 'name',
  title: 'Name',
  width: MzColumnWidth.fixed(120),
  text: _text,
);

String _text(int i) => 'T$i';

void main() {
  Future<MzTimelineController> pump(WidgetTester tester) async {
    final timeline = MzTimelineController(
      start: DateTime(2026),
      end: DateTime(2026, 12, 31),
      today: DateTime(2026, 3, 10),
      initialDate: DateTime(2026),
    );
    addTearDown(timeline.dispose);
    return timeline;
  }

  Widget app(MzTimelineController timeline, {required bool withTimeline}) =>
      MaterialApp(
        home: SizedBox(
          width: 800,
          height: 500,
          child: MzTable.builder(
            controller: timeline,
            rowCount: 20,
            itemExtent: 30,
            columns: [
              _name,
              if (withTimeline)
                MzTimeline.column(controller: timeline, barOf: _bar),
            ],
          ),
        ),
      );

  testWidgets('a timeline column removed from the columns lets go of the '
      'table', (tester) async {
    final timeline = await pump(tester);
    await tester.pumpWidget(app(timeline, withTimeline: true));
    expect(timeline.hasColumn, isTrue);
    await tester.pumpWidget(app(timeline, withTimeline: false));
    expect(
      timeline.hasColumn,
      isFalse,
      reason: 'the column left the table: the timeline still follows it',
    );
  });

  testWidgets('... and after the table is gone', (tester) async {
    final timeline = await pump(tester);
    await tester.pumpWidget(app(timeline, withTimeline: true));
    await tester.pumpWidget(app(timeline, withTimeline: false));
    await tester.pumpWidget(const SizedBox());
    expect(
      timeline.hasColumn,
      isFalse,
      reason: "the timeline still holds the disposed table's position",
    );
  });

  testWidgets('a table that goes with the column in it lets go', (
    tester,
  ) async {
    final timeline = await pump(tester);
    await tester.pumpWidget(app(timeline, withTimeline: true));
    await tester.pumpWidget(const SizedBox());
    expect(timeline.hasColumn, isFalse);
  });

  testWidgets('a timeline column scrolled out of the column window stays '
      'attached', (tester) async {
    // Its header cell stays built (the column's maintainHeaderState),
    // so the controller still scrolls the table.
    final timeline = await pump(tester);
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 800,
          height: 500,
          child: MzTable.builder(
            controller: timeline,
            rowCount: 20,
            itemExtent: 30,
            horizontalDetails: ScrollableDetails.horizontal(controller: scroll),
            columns: [
              _name,
              MzTimeline.column(controller: timeline, barOf: _bar),
              const MzColumn(
                id: 'tail',
                width: MzColumnWidth.fixed(6000),
                text: _text,
              ),
            ],
          ),
        ),
      ),
    );
    expect(timeline.hasColumn, isTrue);
    scroll.jumpTo(scroll.position.maxScrollExtent);
    await tester.pump();
    expect(
      find.byType(MzTimelineHeader),
      findsOneWidget,
      reason: 'the header cell went with the column window',
    );
    expect(timeline.hasColumn, isTrue);
    await timeline.scrollToDate(DateTime(2026, 6));
    await tester.pump();
    expect(scroll.offset, lessThan(scroll.position.maxScrollExtent));
  });
}
