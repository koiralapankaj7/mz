// The timeline's keys and Enter act on the row the cursor's key is at
// now (ruling A10-3, audit 10 H10-2): the row the table's keys find
// (`mzTableCursorRowOf`), never the index the cursor was set at.
// After the app reorders its rows, Alt+Right moves the bar of the
// cursor's record and reports it at the row it is at now.
// Port of audit 10's repro-tests/contract/timeline_key_stale_row_test.dart.

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/timeline.dart';

class _Task {
  _Task(this.id, this.start, this.end);
  final String id;
  final DateTime? start;
  final DateTime? end;
}

String _ymd(DateTime d) =>
    '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';

class _Host extends StatefulWidget {
  const _Host({required this.timeline, required this.tasks, required this.log});
  final MzTimelineController timeline;
  final List<_Task> tasks;
  final List<String> log;
  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  late List<_Task> tasks = widget.tasks;

  void reverse() => setState(() => tasks = tasks.reversed.toList());

  void _log(String what, MzTimelineBarChange b) => widget.log.add(
    '$what key ${b.cell.rowKey} row ${b.cell.row} '
    '${_ymd(b.start)} ${_ymd(b.end)}',
  );

  @override
  Widget build(BuildContext context) => MzTimeline(
    controller: widget.timeline,
    child: Builder(
      builder: (context) => MzTable.builder(
        rowCount: tasks.length,
        rowKey: (i) => tasks[i].id,
        itemExtent: 40,
        controller: widget.timeline,
        navigation: const MzTableNavigation.rows(),
        columns: [
          MzColumn(
            id: 'name',
            width: const MzColumnWidth.fixed(100),
            pin: MzColumnPin.leading,
            text: (i) => tasks[i].id,
          ),
          MzTimeline.column(
            controller: MzTimeline.of(context),
            barOf: (i) => switch (tasks[i]) {
              _Task(:final start?, :final end?, :final id) => MzTimelineBar(
                start: start,
                end: end,
                label: id,
              ),
              _ => null,
            },
            editing: MzTimelineEditing(
              newBarDays: 3,
              onChanged: (b) => _log('changed', b),
              onCreated: (b) => _log('created', b),
            ),
          ),
        ],
      ),
    ),
  );
}

void main() {
  Future<_HostState> pump(
    WidgetTester tester,
    List<_Task> tasks,
    List<String> log,
  ) async {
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
            child: _Host(timeline: timeline, tasks: tasks, log: log),
          ),
        ),
      ),
    );
    // The cursor on row 0, by a tap on its name.
    await tester.tapAt(const Offset(50, 92));
    await tester.pump();
    expect(timeline.cursor.value?.rowKey, tasks.first.id);
    return tester.state<_HostState>(find.byType(_Host));
  }

  testWidgets("Alt+Right after a reorder moves the bar of the cursor's "
      'record', (tester) async {
    final log = <String>[];
    final host = await pump(tester, [
      _Task('A', DateTime(2026, 1, 5), DateTime(2026, 1, 11)),
      _Task('B', DateTime(2026, 2, 2), DateTime(2026, 2, 8)),
      _Task('C', DateTime(2026, 3, 2), DateTime(2026, 3, 8)),
    ], log);
    // The app sorts: C, B, A. The cursor follows A to row 2.
    host.reverse();
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pump();
    // A's bar, a day later, at A's row now.
    expect(log, ['changed key A row 2 2026-01-06 2026-01-12']);
  });

  testWidgets("Enter after a reorder draws the bar on the cursor's record", (
    tester,
  ) async {
    final log = <String>[];
    final host = await pump(tester, [
      _Task('A', null, null),
      _Task('B', DateTime(2026, 2, 2), DateTime(2026, 2, 8)),
      _Task('C', DateTime(2026, 3, 2), DateTime(2026, 3, 8)),
    ], log);
    // C (with a bar) is at A's old row now; A (without one) at row 2.
    host.reverse();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(log, hasLength(1));
    expect(log.single, startsWith('created key A row 2 '));
  });
}
