// A drag the app heard the start of has one end, whatever ends it: the user,
// Escape, a cancelled pointer, or its row, its column, the feature or the
// table going away under it, or the table taking another place in the tree.

import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/mz_table.dart';

import '../support/fuzz_seeds.dart';
import '../support/table_harness.dart';

/// What a drag is of.
enum _Drag { row, column, width }

/// How a drag ends, or may.
enum _End {
  drop,
  escape,
  pointerCancel,
  featureOff,
  tableGone,
  itemGone,
  otherItemGone,
  rebuild,
  tableMoves,
}

/// A table with the three drags, and the starts and ends it reports.
class _App {
  _App(this.tester);

  final WidgetTester tester;
  late StateSetter _set;
  List<int> rows = [for (var i = 0; i < 6; i++) i];
  List<String> columns = ['a', 'b', 'c'];
  bool on = true;
  bool shown = true;
  bool wrapped = false;
  final GlobalKey<State<StatefulWidget>> _key = GlobalKey();
  final log = <String>[];

  void _hear(Object event) {
    switch (event) {
      case MzRowReorderStart() ||
          MzColumnReorderStart() ||
          MzColumnResizeStart():
        log.add('start');
      case MzRowReorderEnd(:final cancelled) ||
          MzColumnReorderEnd(:final cancelled) ||
          MzColumnResizeEnd(:final cancelled):
        // An app keeps in its state that a drag runs.
        _set(() => log.add(cancelled ? 'cancelled' : 'end'));
    }
  }

  Future<void> pump() => pumpTable(
    tester,
    StatefulBuilder(
      builder: (context, setState) {
        _set = setState;
        if (!shown) return const SizedBox();
        final table = MzTable.builder(
          key: _key,
          rowCount: rows.length,
          rowKey: (row) => rows[row],
          dataVersion: rows,
          itemExtent: 40,
          columns: [
            for (final id in columns)
              MzColumn(
                id: id,
                title: id,
                width: const MzColumnWidth.resizable(100),
                text: (row) => '$id${rows[row]}',
              ),
          ],
          rowReordering: on
              ? MzRowReordering(pickup: MzRowPickup.drag, onReorder: _hear)
              : null,
          columnReordering: on ? MzColumnReordering(onReorder: _hear) : null,
          columnResizing: on ? MzColumnResizing(onResize: _hear) : null,
        );
        return wrapped ? Center(child: table) : table;
      },
    ),
  );

  /// Drags [drag] of the second row or column, to where it moves.
  Future<TestGesture> start(_Drag drag) async {
    final header = cellRect(tester, headerRow(), 'b')!;
    final (from, by) = switch (drag) {
      _Drag.row => (Offset(50, header.bottom + 60), const Offset(0, 30)),
      _Drag.column => (header.center, const Offset(30, 0)),
      _Drag.width => (
        Offset(header.right - 2, header.center.dy),
        const Offset(20, 0),
      ),
    };
    final gesture = await tester.startGesture(
      from,
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveBy(by);
    await tester.pump();
    await gesture.moveBy(by);
    await tester.pump(const Duration(milliseconds: 100));
    return gesture;
  }

  /// Does [end] to the running [drag] and lets the pointer go.
  Future<void> end(_Drag drag, _End end, TestGesture gesture) async {
    switch (end) {
      case _End.drop:
        break;
      case _End.escape:
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      case _End.pointerCancel:
        await gesture.cancel();
      case _End.featureOff:
        _set(() => on = false);
      case _End.tableGone:
        _set(() => shown = false);
      case _End.itemGone:
        _set(() {
          if (drag == _Drag.row) {
            rows = [...rows]..removeAt(1);
          } else {
            columns = [...columns]..removeAt(1);
          }
        });
      case _End.otherItemGone:
        _set(() {
          rows = [...rows]..removeLast();
          columns = [...columns]..removeLast();
        });
      case _End.rebuild:
        _set(() {});
      case _End.tableMoves:
        _set(() => wrapped = !wrapped);
    }
    await tester.pump();
    if (end != _End.pointerCancel) await gesture.up();
    await tester.pumpAndSettle();
  }
}

void main() {
  for (final drag in _Drag.values) {
    for (final (end, how) in [
      (_End.drop, 'end'),
      (_End.escape, 'cancelled'),
      (_End.pointerCancel, 'cancelled'),
      (_End.featureOff, 'cancelled'),
      (_End.tableGone, 'cancelled'),
      (_End.itemGone, 'cancelled'),
      (_End.rebuild, 'end'),
      // The row's gesture goes with the row's place in the tree.
      (_End.tableMoves, drag == _Drag.row ? 'cancelled' : 'end'),
    ]) {
      testWidgets('a ${drag.name} drag, ${end.name}: one end ($how)', (
        tester,
      ) async {
        final app = _App(tester);
        await app.pump();
        final gesture = await app.start(drag);
        expect(app.log, ['start']);
        await app.end(drag, end, gesture);
        expect(app.log, ['start', how]);
        if (const [
          _End.featureOff,
          _End.tableGone,
          _End.itemGone,
        ].contains(end)) {
          return;
        }
        // The next drag, of any kind.
        for (final next in _Drag.values) {
          app.log.clear();
          await (await app.start(next)).up();
          await tester.pumpAndSettle();
          expect(app.log, ['start', 'end'], reason: 'then ${next.name}');
        }
      });
    }
  }

  testWidgets('a drag that is gone reports its end in the frame that took it', (
    tester,
  ) async {
    for (final drag in _Drag.values) {
      final app = _App(tester);
      await app.pump();
      final gesture = await app.start(drag);
      app._set(() => app.on = false);
      await tester.pump();
      expect(app.log, ['start', 'cancelled'], reason: drag.name);
      await gesture.up();
      await tester.pumpAndSettle();
    }
  });

  for (final seed in fuzzSeeds(15)) {
    testWidgets('random drags have one end each, seed $seed', (tester) async {
      final random = Random(seed);
      final app = _App(tester);
      await app.pump();
      for (var step = 0; step < 12; step++) {
        final drag = _Drag.values[random.nextInt(3)];
        final end = _End.values[random.nextInt(_End.values.length)];
        app.log.clear();
        final gesture = await app.start(drag);
        await app.end(drag, end, gesture);
        expect(app.log, [
          'start',
          anyOf('end', 'cancelled'),
        ], reason: 'step $step: $drag, $end');
        // What went away is back for the next drag.
        app._set(() {
          app
            ..on = true
            ..shown = true
            ..rows = [for (var i = 0; i < 6; i++) i]
            ..columns = ['a', 'b', 'c'];
        });
        await tester.pumpAndSettle();
      }
    });
  }
}
