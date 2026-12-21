// Rule A2 under MzTimeline: the controller MzTimeline makes (the app gives
// it none) is the table's own, not the app's. MzTimeline gives it to the
// tables below that are given none (MzDefaultTableController), and their
// drafts go as their rows and columns leave, as with a table's own
// controller; an app controller passed to the table keeps them.

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:leak_tracker_flutter_testing/leak_tracker_flutter_testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/timeline.dart';

import '../support/edit_harness.dart';

/// A table of an editable column 'b' and a timeline column, in an
/// MzTimeline that makes its controller unless [app] is given (then the
/// table gets it too).
Widget _app({MzTimelineController? app, bool hideB = false}) => MaterialApp(
  home: Material(
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 800,
        height: 300,
        child: MzTimeline(
          controller: app,
          start: app == null ? DateTime(2026) : null,
          end: app == null ? DateTime(2026, 3, 31) : null,
          today: app == null ? DateTime(2026) : null,
          child: Builder(
            builder: (context) => MzTable.builder(
              controller: app,
              rowCount: 3,
              rowKey: (i) => i,
              itemExtent: editRowHeight,
              selection: const MzTableSelection.cells(),
              editing: MzTableEditing(onEdit: (_) {}),
              columns: [
                MzColumn(
                  id: 'b',
                  title: 'B',
                  width: const MzColumnWidth.fixed(editColumnWidth),
                  hidden: hideB,
                  text: (row) => 'b$row',
                  editor: textEditor,
                ),
                MzTimeline.column(
                  controller: MzTimeline.of(context),
                  barOf: (row) => MzTimelineBar(
                    start: DateTime(2026, 1, 5),
                    end: DateTime(2026, 1, 9),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  ),
);

Future<void> _type(WidgetTester tester) async {
  await tapCell(tester, 1, 'b');
  await sendKey(tester, LogicalKeyboardKey.f2);
  expect(editorField, findsOneWidget, reason: 'the editor opened');
  await typeInEditor(tester, 'half');
}

MzTimelineController _timeline(WidgetTester tester) =>
    MzTimeline.of(tester.element(find.byType(MzTimelineHeader)));

void main() {
  testWidgets("the controller MzTimeline makes is the table's", (tester) async {
    await tester.pumpWidget(_app());
    expect(
      MzSliverTable.maybeControllerOf(
        tester.element(find.byType(MzTimelineHeader)),
      ),
      same(_timeline(tester)),
    );
  });

  testWidgets('it drops a draft whose column the app hides, as a '
      "table's own controller does", (tester) async {
    await tester.pumpWidget(_app());
    await _type(tester);
    final timeline = _timeline(tester);
    expect(timeline.draft.text?.text, 'half');
    await tester.pumpWidget(_app(hideB: true));
    expect(editorField, findsNothing);
    await tester.pumpWidget(_app());
    await tester.pump();
    expect(editorField, findsNothing, reason: 'the draft was dropped');
    expect(timeline.draft.text, isNull);
  });

  testWidgets("the app's controller keeps it", (tester) async {
    final app = MzTimelineController(
      start: DateTime(2026),
      end: DateTime(2026, 3, 31),
      today: DateTime(2026),
    );
    addTearDown(app.dispose);
    await tester.pumpWidget(_app(app: app));
    await _type(tester);
    await tester.pumpWidget(_app(app: app, hideB: true));
    expect(editorField, findsNothing);
    expect(app.draft.text?.text, 'half');
    await tester.pumpWidget(_app(app: app));
    await tester.pump();
    expect(editorText(tester), 'half', reason: 'the app holds the draft');
  });

  // The assert throws as the header mounts, which leaves the header's
  // element and state half built and never disposed: this test alone does
  // not track leaks.
  testWidgets(
    'the controller MzTimeline made, passed to the table, is '
    'caught',
    experimentalLeakTesting: LeakTesting.settings.withIgnoredAll(),
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: MzTimeline(
            start: DateTime(2026),
            end: DateTime(2026, 3, 31),
            child: Builder(
              builder: (context) => MzTable.builder(
                controller: MzTimeline.of(context),
                rowCount: 1,
                columns: [
                  MzTimeline.column(
                    controller: MzTimeline.of(context),
                    barOf: (_) => null,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      expect(
        tester.takeException(),
        isA<AssertionError>().having(
          (e) => e.message,
          'message',
          contains('give the table no controller'),
        ),
      );
    },
  );
}
