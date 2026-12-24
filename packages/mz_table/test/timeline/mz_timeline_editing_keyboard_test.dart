// An editable timeline bar is edited without a pointer too (WCAG 2.1.1,
// 4.1.2): its semantics node offers localized actions (move a day earlier
// or later, move its end or its start by a day, scroll to it, add a bar to
// an empty row, start and finish a dependency), and the keys do the same
// (Alt+Left / Alt+Right move, Alt+Shift+arrows move the end,
// Alt+Control+arrows the start, Alt+J scrolls to the bar, Enter draws a
// bar, Alt+L links) whatever the table's navigation: none (each editable
// cell is a Tab stop showing a ring), rows (the focused row's timeline
// cell) or cells (the focused cell, activated or not). All reported
// through MzTimelineEditing's onChanged, onCreated and onLinkCreated.
//
// Port of test/legacy/timeline/mz_timeline_cell_keyboard_test.dart, as it
// is: Enter activates the timeline cell of a table of cells (the table's
// activate action, overridden by the MzTimeline around it), Escape gives
// the keys back (its cancel action).
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/timeline/mz_timeline_cell.dart'
    show MzTimelineEditableCell;
import 'package:mz_table/timeline.dart';

import '../support/timeline_harness.dart';

/// The custom action labelled [label] of the node [finder] finds.
int _action(FinderBase<SemanticsNode> finder, String label) {
  final data = finder.evaluate().single.getSemanticsData();
  return data.customSemanticsActionIds!.singleWhere(
    (id) => CustomSemanticsAction.getAction(id)!.label == label,
  );
}

List<String> _labels(FinderBase<SemanticsNode> finder) => [
  for (final id
      in finder.evaluate().single.getSemanticsData().customSemanticsActionIds ??
          const <int>[])
    CustomSemanticsAction.getAction(id)!.label!,
];

void _perform(
  WidgetTester tester,
  FinderBase<SemanticsNode> finder,
  String label,
) {
  final node = finder.evaluate().single;
  node.owner!.performAction(
    node.id,
    SemanticsAction.customAction,
    _action(finder, label),
  );
}

void main() {
  _sliverKeys();
  testWidgets('a bar offers move, stretch and link actions; an empty row '
      'an add action', (tester) async {
    final semantics = tester.ensureSemantics();
    final h = await pumpTimeline(tester);
    final bar = find.semantics.byLabel(RegExp(r'^B0\b'));
    expect(_labels(bar), [
      'Move a day earlier',
      'Move a day later',
      'Extend by a day',
      'Shorten by a day',
      'Start a day later',
      'Start a day earlier',
      'Scroll to bar',
      'Start dependency',
    ]);
    _perform(tester, bar, 'Move a day later');
    _perform(tester, bar, 'Move a day earlier');
    _perform(tester, bar, 'Extend by a day');
    _perform(tester, bar, 'Shorten by a day');
    _perform(tester, bar, 'Start a day later');
    _perform(tester, bar, 'Start a day earlier');
    expect(h.log, [
      'changed 0 2026-01-06 2026-01-12',
      'changed 0 2026-01-04 2026-01-10',
      'changed 0 2026-01-05 2026-01-12',
      'changed 0 2026-01-05 2026-01-10',
      'changed 0 2026-01-06 2026-01-11',
      'changed 0 2026-01-04 2026-01-11',
    ]);
    // The last row's bar is far off screen: the action scrolls to it.
    final before = h.dayScroll;
    _perform(tester, find.semantics.byLabel(RegExp(r'^B2\b')), 'Scroll to bar');
    await tester.pumpAndSettle();
    expect(h.dayScroll, greaterThan(before + 1000));

    // Row 1 has no bar: its timeline cell offers to draw one.
    final empty = find.semantics.byPredicate(
      (node) =>
          node.getSemanticsData().customSemanticsActionIds?.any(
            (id) => CustomSemanticsAction.getAction(id)!.label == 'Add bar',
          ) ??
          false,
    );
    expect(empty, findsOne);
    h.log.clear();
    _perform(tester, empty, 'Add bar');
    expect(h.log.single, startsWith('created 1 '));

    // A dependency: started on B0, finished on B2 (B2 depends on B0).
    h.log.clear();
    _perform(tester, bar, 'Start dependency');
    await tester.pump();
    expect(_labels(bar).last, 'Cancel dependency');
    final last = find.semantics.byLabel(RegExp(r'^B2\b'));
    expect(_labels(last).last, 'Depend on B0');
    _perform(tester, last, 'Depend on B0');
    await tester.pump();
    expect(h.log, ['link 0 2']);
    expect(_labels(bar).last, 'Start dependency');
    semantics.dispose();
  });

  testWidgets('a bar that cannot be edited offers no edit action', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pumpTimeline(tester, canEdit: (row) => row.id != 0);
    final bar = find.semantics.byLabel(RegExp(r'^B0\b'));
    expect(_labels(bar), ['Scroll to bar', 'Start dependency']);
    semantics.dispose();
  });

  testWidgets('the focused cell moves and stretches its bar by keys', (
    tester,
  ) async {
    final h = await pumpTimeline(
      tester,
      navigation: const MzTableNavigation.cells(),
    );
    // Tab enters the table, the arrows reach row 0's timeline cell, Enter
    // gives the cell the keys.
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    h.log.clear();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pump();
    expect(h.log, [
      'changed 0 2026-01-06 2026-01-12',
      'changed 0 2026-01-05 2026-01-12',
    ]);
    // Escape gives the keys back to the table, on the same cell. Held down it
    // does nothing more, and the app around hears nothing of it.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    for (var i = 0; i < 3; i++) {
      expect(
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape),
        isTrue,
      );
      await tester.pump();
    }
    await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
    expect(h.table.cursor.value?.column, MzTimeline.columnId);
    expect(h.table.cursor.value?.active, isFalse);

    // Down to the empty row: Enter, then Enter draws a bar there.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    h.log.clear();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(h.log.single, startsWith('created 1 '));
  });

  /// Alt with [key] (and [shift], [control]) on the focus.
  Future<void> alt(
    WidgetTester tester,
    LogicalKeyboardKey key, {
    bool shift = false,
    bool control = false,
  }) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    if (control) {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    }
    await tester.sendKeyEvent(key);
    if (control) await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pump();
  }

  Future<void> key(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pump();
  }

  // Every navigation: the keys reach a bar without Enter or a screen
  // reader, through one handler.
  for (final (name, navigation) in <(String, MzTableNavigation?)>[
    ('no navigation', null),
    ('row navigation', const MzTableNavigation.rows()),
    ('cell navigation', const MzTableNavigation.cells()),
  ]) {
    testWidgets('$name: the keys move, stretch, start-shift, scroll to and '
        'draw bars', (tester) async {
      final h = await pumpTimeline(tester, navigation: navigation);
      final cursor = h.table.cursor;
      Object? row() => cursor.value?.rowKey;
      // Reach row 0's timeline cell: its own Tab stop without
      // navigation, else Tab into the table and the arrows.
      await key(tester, LogicalKeyboardKey.tab);
      if (navigation != null) {
        for (var i = 0; i < 4 && row() != h.rows[0].id; i++) {
          await key(tester, LogicalKeyboardKey.arrowDown);
        }
        expect(row(), h.rows[0].id);
        if (navigation.focusMode == MzCellFocusMode.cell) {
          await key(tester, LogicalKeyboardKey.arrowRight);
          expect(cursor.value?.column, MzTimeline.columnId);
        }
      } else {
        // The cell shows its focus by the table's focused-cell ring.
        final ring = find.descendant(
          of: find.byType(MzTimelineEditableCell).first,
          matching: find.byWidgetPredicate(
            (w) =>
                w is DecoratedBox &&
                w.position == DecorationPosition.foreground &&
                // The table surface's own foreground box has no
                // BoxDecoration (fx4 R9): only a BoxDecoration's border.
                w.decoration is BoxDecoration &&
                (w.decoration as BoxDecoration).border != null,
          ),
        );
        expect(ring, findsOneWidget);
      }
      h.log.clear();
      await alt(tester, LogicalKeyboardKey.arrowRight);
      await alt(tester, LogicalKeyboardKey.arrowRight, shift: true);
      await alt(tester, LogicalKeyboardKey.arrowLeft, control: true);
      expect(h.log, [
        'changed 0 2026-01-06 2026-01-12',
        'changed 0 2026-01-05 2026-01-12',
        'changed 0 2026-01-04 2026-01-11',
      ]);

      // The next row has no bar: Enter draws one (in a table that
      // navigates, the next row's cell).
      // Down: the next row (without navigation, the directional focus
      // goes to the next cell: the table is one Tab stop).
      await key(tester, LogicalKeyboardKey.arrowDown);
      h.log.clear();
      await key(tester, LogicalKeyboardKey.enter);
      if (navigation?.focusMode == MzCellFocusMode.cell) {
        // Enter activates the cell first, as it opens an editor.
        await key(tester, LogicalKeyboardKey.enter);
      }
      expect(h.log.single, startsWith('created 1 '));

      // Alt+J scrolls the timeline to a bar far off screen.
      if (navigation?.focusMode == MzCellFocusMode.cell) {
        await key(tester, LogicalKeyboardKey.escape);
      }
      await key(tester, LogicalKeyboardKey.arrowDown);
      final before = h.dayScroll;
      await alt(tester, LogicalKeyboardKey.keyJ);
      await tester.pumpAndSettle();
      expect(h.dayScroll, greaterThan(before + 1000));
    });
  }

  testWidgets('right to left, arrows match visual L->R timeline axis', (
    tester,
  ) async {
    final h = await pumpTimeline(
      tester,
      navigation: const MzTableNavigation.rows(),
      direction: TextDirection.rtl,
    );
    await key(tester, LogicalKeyboardKey.tab);
    for (
      var i = 0;
      i < 4 && h.table.cursor.value?.rowKey != h.rows[0].id;
      i++
    ) {
      await key(tester, LogicalKeyboardKey.arrowDown);
    }
    h.log.clear();
    await alt(tester, LogicalKeyboardKey.arrowLeft);
    await alt(tester, LogicalKeyboardKey.arrowRight, control: true);
    expect(h.log, [
      'changed 0 2026-01-04 2026-01-10',
      'changed 0 2026-01-06 2026-01-11',
    ]);
  });

  testWidgets(
    'a milestone can move by keyboard/semantics but refuses stretch/resize',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        final log = <String>[];
        final timeline = MzTimelineController(
          start: DateTime(2026),
          end: DateTime(2026, 3),
          today: DateTime(2026),
        );
        addTearDown(timeline.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: SizedBox(
              width: 800,
              height: 200,
              child: MzTimeline(
                controller: timeline,
                child: MzTable.builder(
                  controller: timeline,
                  rowCount: 1,
                  rowKey: (i) => i,
                  itemExtent: 40,
                  columns: [
                    MzTimeline.column(
                      controller: timeline,
                      barOf: (_) => MzTimelineBar.milestone(
                        DateTime(2026, 1, 10),
                        label: 'Ship',
                      ),
                      editing: MzTimelineEditing(
                        onChanged: (b) =>
                            log.add('${ymd(b.start)}..${ymd(b.end)}'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        final node = find.semantics.byLabel(RegExp(r'^Ship\b'));
        final labels = _labels(node);
        expect(labels, contains('Move a day later'));
        expect(labels, isNot(contains('Extend by a day')));
        expect(labels, isNot(contains('Start a day earlier')));

        // Focus cell and try Alt+Shift+Right (extend) -> refused;
        // Alt+Right -> moves.
        await key(tester, LogicalKeyboardKey.tab);
        await alt(tester, LogicalKeyboardKey.arrowRight, shift: true);
        await alt(tester, LogicalKeyboardKey.arrowLeft, control: true);
        expect(log, isEmpty);
        await alt(tester, LogicalKeyboardKey.arrowRight);
        expect(log, ['2026-01-11..2026-01-11']);
      } finally {
        semantics.dispose();
      }
    },
  );
}

// Ported from test/legacy/core/mz_table_semantics_access_more_test.dart
// (A6-A11Y-5, the sibling path): the timeline keys in an MzSliverTable
// with the default (null) navigation.
void _sliverKeys() {
  testWidgets('Alt+Right moves a bar in an MzSliverTable', (tester) async {
    final log = <String>[];
    final timeline = MzTimelineController(
      start: DateTime(2026),
      end: DateTime(2026, 12, 31),
      today: DateTime(2026),
    );
    addTearDown(timeline.dispose);
    final rows = defaultTimelineRows();
    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 800,
          height: 300,
          child: MzTimeline(
            controller: timeline,
            child: CustomScrollView(
              slivers: [
                MzSliverTable.builder(
                  controller: timeline,
                  rowCount: rows.length,
                  rowKey: (i) => rows[i].id,
                  itemExtent: 40,
                  columns: [
                    MzColumn(
                      id: 'name',
                      width: const MzColumnWidth.fixed(100),
                      text: (i) => 'Row ${rows[i].id}',
                    ),
                    MzTimeline.column(
                      controller: timeline,
                      barOf: (i) => switch (rows[i]) {
                        TimelineRow(:final start?, :final end?) =>
                          MzTimelineBar(start: start, end: end),
                        _ => null,
                      },
                      editing: MzTimelineEditing(
                        onChanged: (b) => log.add(
                          'changed ${rows[b.cell.row].id} ${ymd(b.start)} '
                          '${ymd(b.end)}',
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pump();
    expect(log, contains(startsWith('changed 0 ')));
  });
}
