// Timeline cursor keys (Space, Enter, Alt+Left/Right, Alt+Shift+Left/Right,
// Alt+L, Alt+J) must only fire when the table's own cursor FocusNode holds
// primary focus — never while typing in the filter row, inline cell editors,
// cellBuilder controls, or rowDetails fields.

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/filtering/mz_filter_row.dart' show MzFilterRow;
import 'package:mz_table/timeline.dart';

class _Row {
  _Row(this.id, this.name, this.start, this.end);

  final String id;
  String name;
  DateTime? start;
  DateTime? end;
}

String _ymd(DateTime d) =>
    '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';

Future<void> _sendChord(
  WidgetTester tester,
  List<LogicalKeyboardKey> modifiers,
  LogicalKeyboardKey key,
) async {
  for (final mod in modifiers) {
    await tester.sendKeyDownEvent(mod);
  }
  await tester.sendKeyEvent(key);
  for (final mod in modifiers.reversed) {
    await tester.sendKeyUpEvent(mod);
  }
  await tester.pump();
}

Future<void> _sendTimelineShortcuts(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.space);
  await tester.pump();
  await tester.sendKeyEvent(LogicalKeyboardKey.enter);
  await tester.pump();
  await _sendChord(tester, [
    LogicalKeyboardKey.altLeft,
  ], LogicalKeyboardKey.arrowLeft);
  await _sendChord(tester, [
    LogicalKeyboardKey.altLeft,
  ], LogicalKeyboardKey.arrowRight);
  await _sendChord(tester, [
    LogicalKeyboardKey.altLeft,
    LogicalKeyboardKey.shiftLeft,
  ], LogicalKeyboardKey.arrowRight);
  await _sendChord(tester, [
    LogicalKeyboardKey.altLeft,
    LogicalKeyboardKey.shiftLeft,
  ], LogicalKeyboardKey.arrowLeft);
  await _sendChord(tester, [
    LogicalKeyboardKey.altLeft,
  ], LogicalKeyboardKey.keyL);
  await _sendChord(tester, [
    LogicalKeyboardKey.altLeft,
  ], LogicalKeyboardKey.keyJ);
}

void main() {
  testWidgets(
    'row navigation (read-only table): filter row, cellBuilder TextField, and '
    'rowDetails TextField never trigger timeline keys; table cursor Space, '
    'Enter, and Alt+Right still work',
    (tester) async {
      final rows = [
        _Row('r0', 'Alpha', DateTime(2026, 1, 5), DateTime(2026, 1, 11)),
        _Row('r1', 'Beta', null, null),
      ];
      final log = <String>[];
      final timeline = MzTimelineController(
        start: DateTime(2026),
        end: DateTime(2026, 12, 31),
        today: DateTime(2026),
        initialDate: DateTime(2026),
      );
      addTearDown(timeline.dispose);
      final tableFocus = FocusNode(debugLabel: 'table');
      addTearDown(tableFocus.dispose);
      final cellFocus = FocusNode(debugLabel: 'cellField');
      addTearDown(cellFocus.dispose);
      final detailFocus = FocusNode(debugLabel: 'detailField');
      addTearDown(detailFocus.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 900,
              height: 450,
              child: MzTimeline(
                controller: timeline,
                child: Builder(
                  builder: (context) => MzTable.builder(
                    rowCount: rows.length,
                    rowKey: (i) => rows[i].id,
                    itemExtent: 40,
                    controller: timeline,
                    focusNode: tableFocus,
                    navigation: const MzTableNavigation.rows(),
                    filtering: MzTableFiltering(onChanged: (_) {}),
                    rowDetails: MzRowDetails(
                      expanded: const {'r0'},
                      builder: (context, row) => SizedBox(
                        height: 48,
                        child: TextField(
                          focusNode: row == 0 ? detailFocus : null,
                        ),
                      ),
                    ),
                    columns: [
                      MzColumn(
                        id: 'name',
                        title: 'Name',
                        width: const MzColumnWidth.fixed(140),
                        pin: MzColumnPin.leading,
                        text: (i) => rows[i].name,
                        filterKind: MzFilterInputKind.text,
                      ),
                      MzColumn(
                        id: 'note',
                        title: 'Note',
                        width: const MzColumnWidth.fixed(140),
                        pin: MzColumnPin.leading,
                        cellBuilder: (context, cell) => TextField(
                          focusNode: cell.row == 0 ? cellFocus : null,
                        ),
                      ),
                      MzTimeline.column(
                        controller: MzTimeline.of(context),
                        barOf: (i) => switch (rows[i]) {
                          _Row(:final start?, :final end?, :final name) =>
                            MzTimelineBar(start: start, end: end, label: name),
                          _ => null,
                        },
                        editing: MzTimelineEditing(
                          onTap: (c) => log.add('tap ${c.rowKey}'),
                          onChanged: (b) => log.add(
                            'changed ${b.cell.rowKey} '
                            '${_ymd(b.start)} ${_ymd(b.end)}',
                          ),
                          onCreated: (b) => log.add('created ${b.cell.rowKey}'),
                          onLinkCreated: (l) =>
                              log.add('link ${l.from} ${l.to}'),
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
      await tester.pumpAndSettle();

      timeline.cursor.value = const MzCellPosition(
        row: 0,
        column: MzTimeline.columnId,
        rowKey: 'r0',
        byKeyboard: true,
      );
      await tester.pump();

      final filterInput = find.descendant(
        of: find.byType(MzFilterRow),
        matching: find.byType(EditableText),
      );
      await tester.tap(filterInput.first);
      await tester.pump();
      expect(tableFocus.hasPrimaryFocus, isFalse);
      await _sendTimelineShortcuts(tester);
      expect(log, isEmpty);

      cellFocus.requestFocus();
      await tester.pump();
      await _sendTimelineShortcuts(tester);
      expect(log, isEmpty);

      detailFocus.requestFocus();
      await tester.pump();
      await _sendTimelineShortcuts(tester);
      expect(log, isEmpty);

      // Focus back on the table cursor -> Space, Alt+Right, and Enter work.
      tableFocus.requestFocus();
      await tester.pump();
      expect(tableFocus.hasPrimaryFocus, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      await _sendChord(tester, [
        LogicalKeyboardKey.altLeft,
      ], LogicalKeyboardKey.arrowRight);
      expect(log, ['tap r0', 'changed r0 2026-01-06 2026-01-12']);

      timeline.cursor.value = const MzCellPosition(
        row: 1,
        column: MzTimeline.columnId,
        rowKey: 'r1',
        byKeyboard: true,
      );
      await tester.pump();
      log.clear();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(log, ['created r1']);
    },
  );

  for (final (modeName, nav) in [
    ('row navigation', const MzTableNavigation.rows()),
    ('cell navigation', const MzTableNavigation.cells()),
  ]) {
    testWidgets(
      '$modeName with inline MzCellTextEditor: open editor never triggers '
      'timeline keys; closing editor and focusing table cursor restores '
      'timeline editing',
      (tester) async {
        final rows = [
          _Row('r0', 'Alpha', DateTime(2026, 1, 5), DateTime(2026, 1, 11)),
          _Row('r1', 'Beta', null, null),
        ];
        final log = <String>[];
        final timeline = MzTimelineController(
          start: DateTime(2026),
          end: DateTime(2026, 12, 31),
          today: DateTime(2026),
          initialDate: DateTime(2026),
        );
        addTearDown(timeline.dispose);
        final tableFocus = FocusNode(debugLabel: 'table');
        addTearDown(tableFocus.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 900,
                height: 450,
                child: MzTimeline(
                  controller: timeline,
                  child: Builder(
                    builder: (context) => MzTable.builder(
                      rowCount: rows.length,
                      rowKey: (i) => rows[i].id,
                      itemExtent: 40,
                      controller: timeline,
                      focusNode: tableFocus,
                      navigation: nav,
                      editing: MzTableEditing(onEdit: (_) {}),
                      columns: [
                        MzColumn(
                          id: 'name',
                          title: 'Name',
                          width: const MzColumnWidth.fixed(140),
                          pin: MzColumnPin.leading,
                          text: (i) => rows[i].name,
                          editor: (context, cell, draft) =>
                              MzCellTextEditor(cell: cell, draft: draft),
                        ),
                        MzTimeline.column(
                          controller: MzTimeline.of(context),
                          barOf: (i) => switch (rows[i]) {
                            _Row(:final start?, :final end?, :final name) =>
                              MzTimelineBar(
                                start: start,
                                end: end,
                                label: name,
                              ),
                            _ => null,
                          },
                          editing: MzTimelineEditing(
                            onTap: (c) => log.add('tap ${c.rowKey}'),
                            onChanged: (b) => log.add(
                              'changed ${b.cell.rowKey} '
                              '${_ymd(b.start)} ${_ymd(b.end)}',
                            ),
                            onCreated: (b) =>
                                log.add('created ${b.cell.rowKey}'),
                            onLinkCreated: (l) =>
                                log.add('link ${l.from} ${l.to}'),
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
        await tester.pumpAndSettle();

        // Open inline MzCellTextEditor on row 0 'name'.
        timeline.cursor.value = const MzCellPosition(
          row: 0,
          column: 'name',
          rowKey: 'r0',
          active: true,
          byKeyboard: true,
        );
        await tester.pump();
        expect(find.byType(MzCellTextEditor), findsOneWidget);
        final editorEditable = find.descendant(
          of: find.byType(MzCellTextEditor),
          matching: find.byType(EditableText),
        );
        await tester.tap(editorEditable);
        await tester.pump();
        expect(tableFocus.hasPrimaryFocus, isFalse);

        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pump();
        await _sendChord(tester, [
          LogicalKeyboardKey.altLeft,
        ], LogicalKeyboardKey.arrowRight);
        await _sendChord(tester, [
          LogicalKeyboardKey.altLeft,
          LogicalKeyboardKey.shiftLeft,
        ], LogicalKeyboardKey.arrowRight);
        await _sendChord(tester, [
          LogicalKeyboardKey.altLeft,
        ], LogicalKeyboardKey.keyL);
        await _sendChord(tester, [
          LogicalKeyboardKey.altLeft,
        ], LogicalKeyboardKey.keyJ);
        expect(
          log,
          isEmpty,
          reason: 'inline MzCellTextEditor must not trigger timeline',
        );

        // Close editor via Escape and place cursor on row 0 timeline cell.
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        timeline.cursor.value = const MzCellPosition(
          row: 0,
          column: MzTimeline.columnId,
          rowKey: 'r0',
          byKeyboard: true,
        );
        tableFocus.requestFocus();
        await tester.pump();
        expect(tableFocus.hasPrimaryFocus, isTrue);

        await _sendChord(tester, [
          LogicalKeyboardKey.altLeft,
        ], LogicalKeyboardKey.arrowRight);
        expect(log, ['changed r0 2026-01-06 2026-01-12']);

        if (nav.focusMode == MzCellFocusMode.cell) {
          log.clear();
          await tester.sendKeyEvent(LogicalKeyboardKey.space);
          await tester.pump();
          expect(log, ['tap r0']);
        }
      },
    );
  }
}
