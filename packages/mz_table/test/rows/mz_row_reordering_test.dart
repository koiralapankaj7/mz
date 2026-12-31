import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';

import '../support/counting_delegate.dart';
import '../support/edit_harness.dart' show editColumns, editorText, tapCell;
import '../support/grouped_rows.dart';
import '../support/perf_harness.dart';
import '../support/semantics.dart';
import '../support/table_harness.dart';

void main() {
  group('mz row reordering', () {
    group('with group rows', () {
      testWidgets('moving a row into another group reports the groups', (
        tester,
      ) async {
        final moves = <MzRowMove>[];
        await _pump(
          tester,
          _grouped(
            MzRowReordering(
              displaceRows: false,
              onReorder: _onMoves(moves.add),
            ),
          ),
        );
        // a1 (1) to the gap between b1 (5) and b2 (6).
        await _dropAt(tester, 1, _toGap(1, 6));
        final move = moves.single;
        expect(move.indexes, [1]);
        expect(move.keys, ['a1']);
        expect([for (final g in move.fromGroups) g?.key], ['A']);
        expect(move.toGroup?.key, 'B');
        expect([for (final g in move.toGroupPath) g.key], ['B']);
        expect(move.insertIndex, 6);
        expect(move.toIndex, 5);
        expect(move.into, isFalse);
        expect(move.changesGroup, isTrue);
        expect(move.count, 1);
      });

      testWidgets('rows move between pinned groups too', (tester) async {
        final moves = <MzRowMove>[];
        await _pump(
          tester,
          MzTable(
            delegate: _Rows(_entries),
            columns: _columns(_entries),
            header: null,
            grouping: const MzTableGrouping(),
            rowReordering: MzRowReordering(
              displaceRows: false,
              onReorder: _onMoves(moves.add),
            ),
          ),
        );
        await _dropAt(tester, 1, _toGap(1, 6));
        expect(moves.single.toGroup?.key, 'B');
      });

      testWidgets('the gap right after a group row lands in that group', (
        tester,
      ) async {
        final moves = <MzRowMove>[];
        await _pump(
          tester,
          _grouped(
            MzRowReordering(
              displaceRows: false,
              onReorder: _onMoves(moves.add),
            ),
          ),
        );
        // c1 (9) up to the gap right after B's row (4).
        await _dropAt(tester, 9, _toGap(9, 5));
        final move = moves.single;
        expect(move.toGroup?.key, 'B');
        expect(move.insertIndex, 5);
        expect(move.toIndex, 5);
      });

      testWidgets('dropping onto a group row moves into that group', (
        tester,
      ) async {
        final moves = <MzRowMove>[];
        await _pump(
          tester,
          _grouped(
            MzRowReordering(
              displaceRows: false,
              onReorder: _onMoves(moves.add),
            ),
          ),
        );
        // a2 (2) onto C's row (8).
        await _dropAt(tester, 2, _onto(2, 8));
        final move = moves.single;
        expect(move.into, isTrue);
        expect(move.toGroup?.key, 'C');
        expect(move.insertIndex, 9);
        expect(move.toIndex, 8);
      });

      testWidgets('a row is not dropped above every group', (tester) async {
        final moves = <MzRowMove>[];
        await _pump(
          tester,
          _grouped(
            MzRowReordering(
              displaceRows: false,
              onReorder: _onMoves(moves.add),
            ),
          ),
        );
        // b1 (5) up to the very top: the gap before A has no group.
        await _dropAt(tester, 5, -5 * _h - 20);
        for (final move in moves) {
          expect(move.toGroup, isNotNull);
        }
      });

      testWidgets('a move reports the rows beside the gap', (tester) async {
        final moves = <MzRowMove>[];
        await _pump(
          tester,
          _grouped(
            MzRowReordering(
              displaceRows: false,
              onReorder: _onMoves(moves.add),
            ),
          ),
        );
        // a1 (1) to the gap between b1 (5) and b2 (6).
        await _dropAt(tester, 1, _toGap(1, 6));
        var move = moves.removeLast();
        expect(move.before?.key, 'b1');
        expect(move.before?.kind, MzTableRowKind.row);
        expect(move.after?.key, 'b2');
        // c1 (9) to the gap right after B's row (4).
        await _dropAt(tester, 9, _toGap(9, 5));
        move = moves.removeLast();
        expect(move.before?.kind.isGroup, isTrue);
        expect(move.before?.key, 'B');
        expect(move.before?.group?.key, 'B');
        // b1 (5) to the gap after the note (7), before C: a custom row is a
        // neighbour, and the row stays in B.
        await _dropAt(tester, 5, _toGap(5, 8));
        move = moves.removeLast();
        expect(move.before?.kind, MzTableRowKind.custom);
        expect(move.before?.key, 'note');
        expect(move.after?.key, 'C');
        expect(move.toGroupKey, 'B');
        // Onto C's row: before is that group row.
        await _dropAt(tester, 2, _onto(2, 8));
        move = moves.removeLast();
        expect(move.into, isTrue);
        expect(move.before?.key, 'C');
      });

      testWidgets('a drop onto its own group changes nothing', (tester) async {
        final moves = <MzRowMove>[];
        await _pump(
          tester,
          _grouped(
            MzRowReordering(
              displaceRows: false,
              onReorder: _onMoves(moves.add),
            ),
          ),
        );
        // c1 (9) onto C's row (8), its own group.
        await _dropAt(tester, 9, _onto(9, 8));
        for (final move in moves) {
          expect(move.into, isFalse);
        }
      });

      testWidgets('nested groups: the path, and a footer closes its group', (
        tester,
      ) async {
        // 0 R1, 1 S1, 2 x1, 3 x2, 4 end of S1, 5 w1 (in R1), 6 R2, 7 S3, 8 z1.
        final entries = <Object>[
          tableGroup('R1', count: 3),
          tableGroup('S1', depth: 1, count: 2),
          (id: 'x1', group: 'S1'),
          (id: 'x2', group: 'S1'),
          GroupEnd(1, tableGroup('S1', depth: 1, count: 2)),
          (id: 'w1', group: 'R1'),
          tableGroup('R2'),
          tableGroup('S3', depth: 1),
          (id: 'z1', group: 'S3'),
        ];
        final moves = <MzRowMove>[];
        await _pump(
          tester,
          _grouped(
            MzRowReordering(
              displaceRows: false,
              onReorder: _onMoves(moves.add),
            ),
            entries: entries,
          ),
        );
        // z1 (8) to the gap before S1's footer (4): in R1 / S1.
        await _dropAt(tester, 8, _toGap(8, 4));
        var move = moves.removeLast();
        expect([for (final g in move.toGroupPath) g.key], ['R1', 'S1']);
        expect([for (final g in move.fromGroups) g?.key], ['S3']);
        // z1 to the gap after the footer (5): S1 is closed, R1 holds it.
        await _dropAt(tester, 8, _toGap(8, 5));
        move = moves.removeLast();
        expect(move.before?.kind.isGroupFooter, isTrue);
        expect([for (final g in move.toGroupPath) g.key], ['R1']);
      });

      testWidgets('a group row drags its group with canDrag', (tester) async {
        final moves = <MzRowMove>[];
        final asked = <MzTableRowKind>{};
        MzRowDragDetails? details;
        await _pump(
          tester,
          _grouped(
            MzRowReordering(
              displaceRows: false,
              onReorder: _onMoves(moves.add),
              canDrag: (index, kind) {
                asked.add(kind);
                return kind.isGroup;
              },
              feedbackBuilder: (context, d) {
                details = d;
                return d.child;
              },
            ),
          ),
        );
        // Rows no longer drag: canDrag decides for every row.
        await _dropAt(tester, 1, _toGap(1, 6));
        expect(moves, isEmpty);
        expect(asked, contains(MzTableRowKind.row));
        // C (8) with c1 up above A (gap 0).
        final gesture = await _drag(tester, 8, _toGap(8, 0));
        expect(details?.group?.key, 'C');
        expect(details?.indexes, [8, 9]);
        await gesture.up();
        await tester.pumpAndSettle();
        final move = moves.single;
        expect(move.isGroupMove, isTrue);
        expect(move.group?.key, 'C');
        expect(move.indexes, [8, 9]);
        expect(move.keys, ['c1']);
        expect(move.toGroupPath, isEmpty);
        expect(move.insertIndex, 0);
        expect(move.toIndex, 0);
        expect(move.after?.key, 'A');
      });

      testWidgets('a group lands only between groups', (tester) async {
        final moves = <MzRowMove>[];
        await _pump(
          tester,
          _grouped(
            MzRowReordering(
              displaceRows: false,
              onReorder: _onMoves(moves.add),
              canDrag: (index, kind) => kind.isGroup,
            ),
          ),
        );
        // A (0) with its rows into the middle of B (between b1 and b2).
        await _dropAt(tester, 0, _toGap(0, 6));
        for (final move in moves) {
          expect(move.after == null || move.after!.kind.isGroup, isTrue);
        }
      });

      testWidgets('a custom row does not pick up', (tester) async {
        final moves = <MzRowMove>[];
        await _pump(
          tester,
          _grouped(
            MzRowReordering(
              displaceRows: false,
              onReorder: _onMoves(moves.add),
            ),
          ),
        );
        await _dropAt(tester, 7, _toGap(7, 2));
        expect(moves, isEmpty);
        // A group row neither.
        await _dropAt(tester, 4, _toGap(4, 2));
        expect(moves, isEmpty);
      });

      testWidgets('canDrop vetoes a target group', (tester) async {
        final moves = <MzRowMove>[];
        final asked = <Object?>{};
        await _pump(
          tester,
          _grouped(
            MzRowReordering(
              displaceRows: false,
              onReorder: _onMoves(moves.add),
              canDrop: (move) {
                asked.add(move.toGroup?.key);
                return move.toGroup?.key != 'C';
              },
            ),
          ),
        );
        // a1 (1) all the way down into C: C is refused.
        await _dropAt(tester, 1, _toGap(1, 10));
        expect(asked, containsAll(<Object>['A', 'B', 'C']));
        for (final move in moves) {
          expect(move.toGroup?.key, isNot('C'));
        }
      });

      testWidgets('a row before the first group row moves into a group '
          '(a versioned delegate)', (tester) async {
        final moves = <MzRowMove>[];
        final entries = [(id: 'x0', group: ''), ..._entries];
        await _pump(
          tester,
          MzTable(
            delegate: _VersionedRows(entries),
            columns: _columns(entries),
            header: null,
            grouping: const MzTableGrouping(pinned: false),
            rowReordering: MzRowReordering(
              displaceRows: false,
              onReorder: _onMoves(moves.add),
            ),
          ),
        );
        await _dropAt(tester, 0, _toGap(0, 4));
        expect(moves.single.fromGroupKeys, {null});
        expect(moves.single.toGroupKey, 'A');
      });
    });

    group('without group rows', () {
      testWidgets('the End gets the row and its new index', (tester) async {
        final moves = <(int, int)>[];
        await _pump(
          tester,
          _flat(
            _flatRows(),
            MzRowReordering(
              displaceRows: false,
              onReorder: _onMoved((a, b) => moves.add((a, b))),
            ),
          ),
        );
        // r1 down to the gap before r5.
        await _dropAt(tester, 1, _toGap(1, 5));
        expect(moves, [(1, 4)]);
      });

      // Settings without the callback are allowed: no row picks up.
      testWidgets('without onReorder no row drags', (tester) async {
        Widget table({ValueChanged<MzRowReorderEvent>? onReorder}) => _flat(
          _flatRows(),
          MzRowReordering(
            displaceRows: false,
            onReorder: onReorder,
            feedbackBuilder: (context, d) =>
                const Material(child: Text('moving')),
          ),
        );
        await _pump(tester, table());
        var gesture = await _drag(tester, 1, 40);
        expect(tester.takeException(), isNull);
        expect(find.text('moving'), findsNothing);
        await gesture.up();
        await tester.pumpAndSettle();
        // The same settings with onReorder drag.
        await _pump(tester, table(onReorder: (_) {}));
        gesture = await _drag(tester, 1, 40);
        expect(find.text('moving'), findsOneWidget);
        await gesture.up();
        await tester.pumpAndSettle();
      });

      testWidgets('a move without group rows has no groups', (tester) async {
        final moves = <MzRowMove>[];
        await _pump(
          tester,
          _flat(
            _flatRows(),
            MzRowReordering(
              displaceRows: false,
              onReorder: _onMoves(moves.add),
            ),
          ),
        );
        await _dropAt(tester, 4, _toGap(4, 1));
        final move = moves.single;
        expect(move.indexes, [4]);
        expect(move.insertIndex, 1);
        expect(move.toIndex, 1);
        expect(move.fromGroups, isEmpty);
        expect(move.toGroup, isNull);
        expect(move.changesGroup, isFalse);
      });

      testWidgets('dragItems picks the rows that move', (tester) async {
        final moves = <MzRowMove>[];
        await _pump(
          tester,
          _flat(
            _flatRows(),
            MzRowReordering(
              displaceRows: false,
              onReorder: _onMoves(moves.add),
              dragItems: (i) => [1, 2],
            ),
          ),
        );
        await _dropAt(tester, 1, _toGap(1, 6));
        final move = moves.single;
        expect(move.indexes, [1, 2]);
        expect(move.keys, ['r1', 'r2']);
        expect(move.toIndex, move.insertIndex - 2);
      });

      testWidgets('several rows end in one move (applyTo)', (tester) async {
        final rows = _flatRows();
        List<String> ids() => [for (final r in rows) r.id];
        await _pump(
          tester,
          _flat(
            rows,
            MzRowReordering(
              displaceRows: false,
              onReorder: (event) {
                if (event is MzRowReorderEnd) {
                  final moved = event.applyTo(rows);
                  rows
                    ..clear()
                    ..addAll(moved);
                }
              },
              dragItems: (i) => [1, 2],
            ),
          ),
        );
        await _dropAt(tester, 1, _toGap(1, 6));
        final moved = ids();
        expect(moved.indexOf('r2'), moved.indexOf('r1') + 1);
        expect(moved.indexOf('r1'), greaterThan(1));
        expect(moved..sort(), [for (var i = 0; i < 8; i++) 'r$i']);
      });

      testWidgets('canDrag and disabled rows keep rows in place', (
        tester,
      ) async {
        final moves = <(int, int)>[];
        await _pump(
          tester,
          _flat(
            _flatRows(),
            MzRowReordering(
              displaceRows: false,
              onReorder: _onMoved((a, b) => moves.add((a, b))),
              canDrag: (i, kind) => kind.isRow && i != 1,
            ),
            rowStyle: (i) => i == 2 ? const MzRowStyle(enabled: false) : null,
          ),
        );
        await _dropAt(tester, 1, _toGap(1, 5));
        await _dropAt(tester, 2, _toGap(2, 5));
        expect(moves, isEmpty);
        await _dropAt(tester, 3, _toGap(3, 6));
        expect(moves, hasLength(1));
      });

      testWidgets('feedbackBuilder draws the dragged rows', (tester) async {
        MzRowDragDetails? details;
        await _pump(
          tester,
          _flat(
            _flatRows(),
            MzRowReordering(
              displaceRows: false,
              onReorder: (_) {},
              dragItems: (i) => [i, i + 1],
              feedbackBuilder: (context, d) {
                details = d;
                return Material(child: Text('moving ${d.indexes.length}'));
              },
            ),
          ),
        );
        final gesture = await _drag(tester, 3, 40);
        expect(find.text('moving 2'), findsOneWidget);
        expect(details!.index, 3);
        expect(details!.indexes, [3, 4]);
        await gesture.up();
        await tester.pumpAndSettle();
      });

      testWidgets('the dragged copy shows the row, in the table', (
        tester,
      ) async {
        await _pump(
          tester,
          _flat(_flatRows(), MzRowReordering(onReorder: (_) {})),
        );
        final gesture = await _drag(tester, 3, 30);
        // The copy in the overlay lays out in the table's plan: its cells
        // read the row's text.
        expect([
          for (final row in rowsOf(tester))
            if (row.index == 3) row.debugCellTexts['id'],
        ], contains('r3'));
        await gesture.up();
        await tester.pumpAndSettle();
        expect(columnTexts(tester, 'id').take(4), ['r0', 'r1', 'r2', 'r3']);
      });
    });

    group('pickup', () {
      testWidgets('handle: a grip column picks rows up, the rest does not', (
        tester,
      ) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
        final moves = <(int, int)>[];
        await _pump(
          tester,
          _flat(
            _flatRows(),
            MzRowReordering(
              displaceRows: false,
              pickup: MzRowPickup.handle,
              onReorder: _onMoved((a, b) => moves.add((a, b))),
            ),
          ),
        );
        expect(find.byType(MzRowDragHandle), findsNWidgets(8));
        // The handle column comes first, pinned.
        final plan = MzSliverTable.planOf(tester.element(dataRow(0)));
        expect(plan.leaves.first.id, MzRowReordering.handleColumnId);
        expect(plan.leaves.first.pin, MzColumnPin.leading);
        // A mouse drag on the text does not move the row.
        await _dropAt(tester, 1, _toGap(1, 5), kind: PointerDeviceKind.mouse);
        expect(moves, isEmpty);
        // From the grip it does.
        final gesture = await tester.startGesture(
          const Offset(16, 1 * _h + _h / 2),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        for (var i = 0; i < 20; i++) {
          await gesture.moveBy(Offset(0, _toGap(1, 5) / 20));
          await tester.pump(const Duration(milliseconds: 16));
        }
        await tester.pump(const Duration(milliseconds: 300));
        await gesture.up();
        await tester.pumpAndSettle();
        expect(moves, [(1, 4)]);
        debugDefaultTargetPlatformOverride = null;
      });

      testWidgets('a mouse drags a row at once on desktop', (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
        final moves = <(int, int)>[];
        await _pump(
          tester,
          _flat(
            _flatRows(),
            MzRowReordering(
              displaceRows: false,
              onReorder: _onMoved((a, b) => moves.add((a, b))),
            ),
          ),
        );
        await _dropAt(tester, 1, _toGap(1, 5), kind: PointerDeviceKind.mouse);
        expect(moves, [(1, 4)]);
        debugDefaultTargetPlatformOverride = null;
      });

      testWidgets('pickup: longPress makes a mouse wait on desktop too', (
        tester,
      ) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
        final moves = <(int, int)>[];
        await _pump(
          tester,
          _flat(
            _flatRows(),
            MzRowReordering(
              displaceRows: false,
              pickup: MzRowPickup.longPress,
              onReorder: _onMoved((a, b) => moves.add((a, b))),
            ),
          ),
        );
        await _dropAt(tester, 1, _toGap(1, 5), kind: PointerDeviceKind.mouse);
        expect(moves, isEmpty);
        debugDefaultTargetPlatformOverride = null;
      });
    });

    group('a drop', () {
      testWidgets('takes the key focus for the table', (tester) async {
        final moves = <(int, int)>[];
        await _pump(
          tester,
          _flat(
            _flatRows(),
            navigation: const MzTableNavigation.rows(),
            MzRowReordering(
              displaceRows: false,
              pickup: MzRowPickup.drag,
              onReorder: _onMoved((a, b) => moves.add((a, b))),
            ),
          ),
        );
        final node = FocusManager.instance.primaryFocus;
        await _dropAt(tester, 5, _toGap(5, 2), kind: PointerDeviceKind.mouse);
        expect(moves, [(5, 2)]);
        expect(FocusManager.instance.primaryFocus, isNot(node));
        expect(
          FocusManager.instance.primaryFocus?.context
              ?.findAncestorWidgetOfExactType<MzSliverTable>(),
          isNotNull,
        );
      });

      testWidgets('over rows that changed before the table built them moves '
          'nothing', (tester) async {
        final moves = <(int, int)>[];
        final rows = _flatRows();
        await _pump(
          tester,
          _flat(
            rows,
            MzRowReordering(
              displaceRows: false,
              pickup: MzRowPickup.drag,
              onReorder: _onMoved((a, b) => moves.add((a, b))),
            ),
          ),
        );
        final gesture = await _drag(
          tester,
          5,
          _toGap(5, 2),
          kind: PointerDeviceKind.mouse,
        );
        // The delegate reads the list live: the table has not built it.
        rows.removeAt(0);
        await gesture.up();
        await tester.pumpAndSettle();
        expect(moves, isEmpty);
      });
    });

    // Keyboard users move rows too.
    for (final cells in [false, true]) {
      testWidgets('Alt+Arrow, Alt+Home and Alt+End move the focused row, which '
          'keeps the focus${cells ? ' (cell navigation)' : ''}', (
        tester,
      ) async {
        var data = List.generate(10, (i) => i);
        final controller = MzTableController();
        addTearDown(controller.dispose);
        await pumpGrouped(
          tester,
          StatefulBuilder(
            builder: (context, setState) => MzTable.builder(
              rowCount: data.length,
              rowKey: (i) => data[i],
              controller: controller,
              columns: [
                for (final id in ['a', 'b'])
                  MzColumn(
                    id: id,
                    width: const MzColumnWidth.fixed(100),
                    text: (i) => '$id${data[i]}',
                  ),
              ],
              itemExtent: 30,
              navigation: cells
                  ? const MzTableNavigation.cells()
                  : const MzTableNavigation.rows(),
              rowReordering: MzRowReordering(
                onReorder: (event) {
                  if (event is MzRowReorderEnd) {
                    setState(() => data = event.applyTo(data));
                  }
                },
              ),
            ),
          ),
          width: 600,
        );
        await tester.tapAt(
          tester.getTopLeft(dataRow(2)) + const Offset(50, 10),
        );
        await tester.pump();
        Future<void> alt(LogicalKeyboardKey key) async {
          await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
          await tester.sendKeyEvent(key);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
          await tester.pump();
        }

        await alt(LogicalKeyboardKey.arrowDown);
        expect(data.take(4), [0, 1, 3, 2]);
        expect(controller.cursor.value!.rowKey, 2);
        await alt(LogicalKeyboardKey.arrowUp);
        await alt(LogicalKeyboardKey.arrowUp);
        expect(data.take(3), [0, 2, 1]);
        await alt(LogicalKeyboardKey.end);
        expect(data.last, 2);
        await alt(LogicalKeyboardKey.home);
        expect(data.first, 2);
        // The arrows go on from the moved row.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        expect(controller.cursor.value!.rowKey, 0);
      });
    }

    // The handle case of test/legacy/selection/mz_table_selection_test.dart.
    testWidgets("the checkbox column's index counts the table's own "
        'columns, not the drag handle', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: MzTable.builder(
              rowCount: 10,
              rowKey: (i) => i,
              columns: [
                for (var c = 0; c < 4; c++)
                  MzColumn(
                    id: c,
                    width: const MzColumnWidth.fixed(80),
                    text: (i) => '$c-$i',
                  ),
              ],
              rowReordering: MzRowReordering(
                pickup: MzRowPickup.handle,
                onReorder: (_) {},
              ),
              selection: MzTableSelection.rows(
                selected: MzSelectedRows.none,
                onChanged: (_) {},
                checkboxColumn: const MzCheckboxColumn(
                  index: 1,
                  pin: MzColumnPin.none,
                ),
              ),
            ),
          ),
        ),
      );
      final plan = MzSliverTable.planOf(tester.element(dataRow(0)));
      // Columns 0..3 are the table's own; the handle comes first.
      expect(
        [for (final c in plan.leaves) c.id],
        [MzRowReordering.handleColumnId, 0, 'select', 1, 2, 3],
      );
    });

    // Row reordering turned on and off keeps the rows' widgets: a custom
    // row's (the rowReordering case of
    // test/legacy/core/mz_table_row_builder_remount_test.dart), an open
    // editor (test/legacy/editing/mz_active_cell_focus_test.dart's) and the
    // header's, the list's first slot (the rowReordering flip of
    // test/legacy/header/mz_header_row_focus_flip_test.dart; its header keys
    // wait for stage 3).
    group('turned on and off', () {
      testWidgets('keeps a custom row', (tester) async {
        _Field.created = 0;
        Widget table({required bool on}) => MaterialApp(
          home: Material(
            child: MzTable(
              delegate: MzTableBuilderDelegate(
                rowCount: 3,
                rowKey: (i) => i,
                rowKindAt: (i) =>
                    i == 1 ? MzTableRowKind.custom : MzTableRowKind.row,
                specialRowBuilder: (context, index, kind) => const _Field(),
              ),
              columns: [
                MzColumn(
                  id: 'a',
                  width: const MzColumnWidth.fixed(100),
                  text: (i) => 'a$i',
                ),
              ],
              rowReordering: on
                  ? MzRowReordering(canDrag: (_, _) => true, onReorder: (_) {})
                  : null,
            ),
          ),
        );
        await tester.pumpWidget(table(on: false));
        await tester.pumpWidget(table(on: true));
        await tester.pumpWidget(table(on: false));
        expect(_Field.created, 1);
      });

      testWidgets('keeps the same editor, its text and the focus', (
        tester,
      ) async {
        final c = MzTableController();
        addTearDown(c.dispose);
        var on = false;
        late StateSetter update;
        await pumpTable(
          tester,
          StatefulBuilder(
            builder: (context, setState) {
              update = setState;
              return MzTable.builder(
                rowCount: 5,
                rowKey: (i) => i,
                controller: c,
                columns: editColumns,
                itemExtent: 30,
                navigation: const MzTableNavigation.cells(),
                editing: MzTableEditing(onEdit: (_) {}),
                rowReordering: on ? MzRowReordering(onReorder: (_) {}) : null,
              );
            },
          ),
        );
        await tapCell(tester, 1, 'a');
        await tester.sendKeyEvent(LogicalKeyboardKey.f2);
        await tester.pump();
        await tester.pump();
        await tester.enterText(find.byType(EditableText), 'draft');
        await tester.pump();
        final before = tester.state(find.byType(EditableText));
        for (final value in [true, false]) {
          update(() => on = value);
          await tester.pump();
          expect(tester.state(find.byType(EditableText)), same(before));
          expect(editorText(tester), 'draft');
          expect(
            FocusManager.instance.primaryFocus?.context
                ?.findAncestorWidgetOfExactType<EditableText>(),
            isNotNull,
          );
        }
      });

      testWidgets('keeps a header widget and its focus', (tester) async {
        _Field.created = 0;
        final focus = FocusNode();
        addTearDown(focus.dispose);
        Widget table({required bool on}) => MaterialApp(
          home: Material(
            child: MzTable.builder(
              rowCount: 3,
              rowKey: (i) => i,
              columns: [
                MzColumn(
                  id: 'a',
                  width: const MzColumnWidth.fixed(100),
                  headerBuilder: (_) =>
                      Focus(focusNode: focus, child: const _Field()),
                  text: (i) => 'a$i',
                ),
              ],
              rowReordering: on ? MzRowReordering(onReorder: (_) {}) : null,
            ),
          ),
        );
        await tester.pumpWidget(table(on: false));
        focus.requestFocus();
        await tester.pump();
        for (final on in [true, false, true]) {
          await tester.pumpWidget(table(on: on));
          expect(_Field.created, 1, reason: 'on: $on');
          expect(focus.hasPrimaryFocus, isTrue, reason: 'on: $on');
        }
      });

      testWidgets(
        'showHandleColumn: false omits the auto-injected handle column',
        (tester) async {
          final rows = _flatRows();
          void onReorder(MzRowReorderEvent _) {}
          final withHandle = MzRowReordering(
            pickup: MzRowPickup.handle,
            onReorder: onReorder,
          );
          final withoutHandle = MzRowReordering(
            pickup: MzRowPickup.handle,
            showHandleColumn: false,
            onReorder: onReorder,
          );
          expect(withHandle, isNot(withoutHandle));
          expect(
            withoutHandle.toDiagnosticsNode().toStringDeep(),
            contains('no handle column'),
          );
          await _pump(tester, _flat(rows, withHandle));
          expect(find.byType(MzRowDragHandle), findsWidgets);
          await _pump(tester, _flat(rows, withoutHandle));
          expect(find.byType(MzRowDragHandle), findsNothing);
        },
      );
    });
  });

  group('cost', () {
    for (final displace in [true, false]) {
      testWidgets('a row drag frame builds no row and reads O(1) rows '
          '(rows ${displace ? '' : 'not '}moving aside)', (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
        try {
          final calls = DelegateCalls();
          final events = <MzRowReorderEvent>[];
          await pumpBigTable(
            tester,
            MzTable(
              delegate: CountingDelegate(bigRows, calls),
              columns: bigTableColumns(),
              rowReordering: MzRowReordering(
                onReorder: events.add,
                displaceRows: displace,
              ),
            ),
          );
          final start = tester.getCenter(dataRow(2));
          final g = await tester.startGesture(
            start,
            kind: PointerDeviceKind.mouse,
          );
          await tester.pump();
          await g.moveBy(const Offset(0, rowH / 2));
          await tester.pump();
          calls.reset();
          final probes = <Probe>[];
          var built = 0;
          for (var i = 0; i < 8; i++) {
            built += await listBuildsDuring(() async {
              probes.add(
                await measureFrame(
                  tester,
                  () async => g.moveBy(const Offset(0, rowH)),
                  rows: tableRows,
                ),
              );
            });
          }
          final reads = calls.total;
          await g.up();
          await tester.pumpAndSettle();
          // The drag crossed rows: the drop place moved.
          expect(
            events.whereType<MzRowReorderUpdate>(),
            hasLength(greaterThan(1)),
          );
          expect(events.last, isA<MzRowReorderEnd>());
          expect(built, 0);
          for (final p in probes) {
            expect(p.rowBuilds, 0, reason: '$p');
            expect(p.rowLayouts, 0, reason: '$p');
          }
          // A few reads per frame: the neighbours of the gap.
          expect(reads, lessThanOrEqualTo(8 * 16), reason: '$calls');
          await unmount(tester);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      });
    }

    testWidgets('row reorder with a callback: a parent rebuild builds no row', (
      tester,
    ) async {
      final calls = DelegateCalls();
      final delegate = CountingDelegate(bigRows, calls);
      // The same columns for every build, as an app's field.
      final columns = bigTableColumns();
      late StateSetter rebuild;
      var builds = 0;
      await pumpBigTable(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            return MzTable(
              delegate: delegate,
              columns: columns,
              // A new closure with every build.
              rowReordering: MzRowReordering(onReorder: (_) => builds++),
            );
          },
        ),
      );
      final p = await measureFrame(
        tester,
        () async => rebuild(() {}),
        rows: tableRows,
      );
      expect(p.rowBuilds, lessThanOrEqualTo(1), reason: '$p');
      expect(builds, 0);
      await unmount(tester);
    });

    testWidgets('a group drag reads its group, not the table', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      try {
        final rows = _GroupedBig();
        final events = <MzRowReorderEvent>[];
        await pumpBigTable(
          tester,
          MzTable(
            delegate: rows,
            columns: bigTableColumns(),
            grouping: const MzTableGrouping(pinned: false),
            rowReordering: MzRowReordering(
              onReorder: events.add,
              displaceRows: false,
              canDrag: (index, kind) => kind.isGroup,
            ),
          ),
        );
        rows.kindReads = 0;
        // The second group's row (index 10).
        final g = await tester.startGesture(() {
          final row = rowsOf(tester).firstWhere((r) => r.index == 10);
          return row.localToGlobal(row.size.center(Offset.zero));
        }(), kind: PointerDeviceKind.mouse);
        await tester.pump();
        // Down to the gap before the fourth group (row 30), past the third.
        for (var i = 0; i < 20; i++) {
          await g.moveBy(const Offset(0, rowH));
          await tester.pump();
        }
        await g.moveBy(const Offset(0, 8));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await g.up();
        await tester.pumpAndSettle();
        expect(events.first, isA<MzRowReorderStart>());
        final move = (events.last as MzRowReorderEnd).move!;
        expect(move.isGroupMove, isTrue);
        expect(move.indexes, [for (var i = 10; i < 20; i++) i]);
        // The group's 10 rows, the gaps' neighbours and the rows on screen
        // building as the drag ends: a few hundred reads at most of 100k.
        expect(rows.kindReads, lessThan(1000));
        await unmount(tester);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    // Audit 7 P7-9: before, picking up or key-moving the first group read
    // 50,000 keys and kinds and built 50,000-entry lists.
    for (final pointer in [false, true]) {
      testWidgets('a 50k-row group moves by range: '
          '${pointer ? 'a drag' : 'Alt+End'} reads O(visible + log rows)', (
        tester,
      ) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
        try {
          final rows = _TwoGroups();
          final events = <MzRowReorderEvent>[];
          await pumpBigTable(
            tester,
            MzTable(
              delegate: rows,
              columns: bigTableColumns(),
              grouping: const MzTableGrouping(pinned: false),
              navigation: const MzTableNavigation.rows(),
              rowReordering: MzRowReordering(
                onReorder: events.add,
                displaceRows: false,
                canDrag: (index, kind) => kind.isGroup,
              ),
            ),
          );
          final row = rowsOf(
            tester,
          ).firstWhere((r) => r.index == 0 && r.role != MzTableRowRole.header);
          final at = row.localToGlobal(row.size.center(Offset.zero));
          if (pointer) {
            rows.reads = 0;
            final g = await tester.startGesture(
              at,
              kind: PointerDeviceKind.mouse,
            );
            await tester.pump();
            for (var i = 0; i < 4; i++) {
              await g.moveBy(const Offset(0, rowH));
              await tester.pump();
            }
            await g.up();
            await tester.pumpAndSettle();
            expect(events.first, isA<MzRowReorderStart>());
          } else {
            await tester.tapAt(at);
            await tester.pump(kDoubleTapTimeout);
            events.clear();
            rows.reads = 0;
            await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
            await tester.sendKeyEvent(LogicalKeyboardKey.end);
            await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
            await tester.pump();
          }
          final reads = rows.reads;
          final end = events.last as MzRowReorderEnd;
          final move = end.move;
          if (pointer) {
            // Dropped where it started (a group lands only between groups):
            // the pickup and the frames are what this counts.
            expect(end.from, 0);
          } else {
            expect(move, isNotNull);
            expect(move!.isGroupMove, isTrue);
            expect(move.indexes, hasLength(_TwoGroups.half + 1));
            expect(move.indexes.first, 0);
            expect(move.indexes.last, _TwoGroups.half);
            expect(move.insertIndex, rows.rowCount);
            expect(move.toIndex, rows.rowCount - _TwoGroups.half - 1);
            // The keys, read now that the test asks for them.
            expect(move.keys, hasLength(_TwoGroups.half));
            expect(move.keys.first, 1);
          }
          expect(reads, lessThan(4000), reason: 'reads=$reads');
          await unmount(tester);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      });
    }
  });

  group('events', () {
    late List<MzRowReorderEvent> events;
    setUp(() => events = []);

    testWidgets('a drag reports Start, Update per drop place, then End', (
      tester,
    ) async {
      final rows = _rows();
      await _m2Pump(tester, _m2Flat(rows, events.add));
      final gesture = await _m2Drag(tester, 1, _m2ToGap(1, 5));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(events.first, isA<MzRowReorderStart>());
      expect(events.last, isA<MzRowReorderEnd>());
      final updates = events.sublist(1, events.length - 1);
      expect(updates, isNotEmpty);
      expect(updates, everyElement(isA<MzRowReorderUpdate>()));
      final start = events.first;
      expect((start.rowKey, start.from, start.to), ('r1', 1, 1));
      // Each Update is a new drop place: never the same one twice in a row.
      final places = [for (final u in updates) u.to];
      for (var i = 1; i < places.length; i++) {
        expect(places[i], isNot(places[i - 1]));
      }
      expect(places.last, 4);
      final end = events.last as MzRowReorderEnd;
      expect((end.rowKey, end.from, end.to), ('r1', 1, 4));
      expect(end.cancelled, isFalse);
      expect(end.move!.keys, ['r1']);
      // "r1 before r5" is 4 once r1 is out: applyTo needs no off-by-one.
      expect(end.applyTo(rows), [
        'r0',
        'r2',
        'r3',
        'r4',
        'r1',
        'r5',
        'r6',
        'r7',
      ]);
      // Pure: the app's list is untouched.
      expect(rows[1], 'r1');
    });

    testWidgets('Escape cancels the drag: End cancelled, nothing moved', (
      tester,
    ) async {
      final rows = _rows();
      await _m2Pump(tester, _m2Flat(rows, events.add));
      final gesture = await _m2Drag(tester, 1, _m2ToGap(1, 4));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(events.first, isA<MzRowReorderStart>());
      final end = events.last as MzRowReorderEnd;
      expect(end.cancelled, isTrue);
      expect(end.move, isNull);
      expect((end.from, end.to), (1, 1));
      expect(end.applyTo(rows), same(rows));
    });

    testWidgets('Alt+Down reports End only', (tester) async {
      final rows = _rows();
      await _m2Pump(
        tester,
        MzTable.builder(
          rowCount: rows.length,
          rowKey: (i) => rows[i],
          columns: [
            MzColumn(
              id: 'id',
              width: const MzColumnWidth.fixed(200),
              text: (i) => rows[i],
            ),
          ],
          header: null,
          navigation: const MzTableNavigation.rows(),
          rowReordering: MzRowReordering(onReorder: events.add),
        ),
      );
      await tester.tapAt(tester.getTopLeft(dataRow(2)) + const Offset(50, 10));
      await tester.pump();
      events.clear();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pump();
      final end = events.single as MzRowReorderEnd;
      expect((end.rowKey, end.from, end.to), ('r2', 2, 3));
      expect(end.applyTo(rows).take(4), ['r0', 'r1', 'r3', 'r2']);
    });

    testWidgets('rows the app reorders are never reported', (tester) async {
      var rows = _rows();
      late StateSetter rebuild;
      await _m2Pump(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            return _m2Flat(rows, events.add);
          },
        ),
      );
      rebuild(() => rows = rows.reversed.toList());
      await tester.pumpAndSettle();
      expect(events, isEmpty);
    });

    testWidgets(
      'an ungrouped table with empty MzTableGrouping still allows drops',
      (tester) async {
        final rows = _rows();
        await _m2Pump(
          tester,
          MzTable.builder(
            rowCount: rows.length,
            rowKey: (i) => rows[i],
            columns: [
              MzColumn(
                id: 'id',
                width: const MzColumnWidth.fixed(200),
                text: (i) => rows[i],
              ),
            ],
            header: null,
            grouping: const MzTableGrouping(),
            rowReordering: MzRowReordering(
              displaceRows: false,
              onReorder: events.add,
            ),
          ),
        );
        final gesture = await _m2Drag(tester, 1, _m2ToGap(1, 5));
        await gesture.up();
        await tester.pumpAndSettle();
        final end = events.last as MzRowReorderEnd;
        expect(end.cancelled, isFalse);
        expect(end.move, isNotNull);
        expect((end.from, end.to), (1, 4));
        expect(end.applyTo(rows).take(5), ['r0', 'r2', 'r3', 'r4', 'r1']);
      },
    );

    test('applyTo moves several rows to the place the drop says', () {
      final rows = [for (var i = 0; i < 6; i++) i];
      const end = MzRowReorderEnd(
        rowKey: 1,
        from: 1,
        to: 2,
        move: MzRowMove(
          indexes: [1, 3],
          keys: [1, 3],
          insertIndex: 5,
          toIndex: 3,
        ),
      );
      expect(end.applyTo(rows), [0, 2, 4, 1, 3, 5]);
      expect(rows, [0, 1, 2, 3, 4, 5]);
    });
  });

  group('flip', () {
    final flips = <String, List<MzColumnNode> Function()>{
      'spans': () => _m3Columns(spans: true, scrollArea: true, groups: true),
      'scroll area off': () => _m3Columns(groups: true),
      'column groups off': () => _m3Columns(scrollArea: true),
    };
    for (final MapEntry(key: name, value: next) in flips.entries) {
      testWidgets('a held row drag survives a column change: $name', (
        tester,
      ) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
        try {
          await tester.pumpWidget(const _Host());
          final gesture = await tester.startGesture(
            const Offset(120, 100),
            kind: PointerDeviceKind.mouse,
          );
          await tester.pump();
          for (var i = 0; i < 8; i++) {
            await gesture.moveBy(const Offset(0, 8));
            await tester.pump(const Duration(milliseconds: 16));
          }
          expect(tester.takeException(), isNull, reason: 'drag started');
          tester.state<_HostState>(find.byType(_Host)).flip(next());
          for (var i = 0; i < 5; i++) {
            await tester.pump(const Duration(milliseconds: 16));
            expect(tester.takeException(), isNull, reason: 'frame $i');
          }
          await gesture.up();
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      });
    }
  });

  group('padding', () {
    tearDown(() => debugDefaultTargetPlatformOverride = null);

    testWidgets('a mouse drag from the padding picks the row up on desktop', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      final events = <MzRowReorderEvent>[];
      await pumpTable(tester, _table(reorder: _reorder(events)));
      final pitch = _pitch(tester);
      await _dragFrom(tester, _inPadding(tester, 1), pitch * 3);
      expect(events.first, isA<MzRowReorderStart>());
      expect(events.first.from, 1);
      final end = events.whereType<MzRowReorderEnd>().single;
      expect(end.from, 1);
      expect(end.move, isNotNull);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('a long press in the padding picks the row up on touch', (
      tester,
    ) async {
      final events = <MzRowReorderEvent>[];
      await pumpTable(tester, _table(reorder: _reorder(events)));
      final pitch = _pitch(tester);
      await _dragFrom(
        tester,
        _inPadding(tester, 2),
        pitch * 2,
        kind: PointerDeviceKind.touch,
        hold: const Duration(milliseconds: 600),
      );
      expect(events.first, isA<MzRowReorderStart>());
      expect(events.first.from, 2);
      expect(events.whereType<MzRowReorderEnd>().single.move, isNotNull);
    });

    testWidgets('the padding picks the row up after a sideways scroll', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      final side = ScrollController();
      addTearDown(side.dispose);
      final events = <MzRowReorderEvent>[];
      await pumpTable(
        tester,
        _table(reorder: _reorder(events), side: side),
        size: const Size(300, 400),
      );
      side.jumpTo(5);
      await tester.pump();
      side.jumpTo(500);
      await tester.pump();
      final pitch = _pitch(tester);
      // The left padding, at the row's middle; and the right one.
      final row = _row(tester, 1);
      final left = row.localToGlobal(Offset(-_pad + 2, row.size.height / 2));
      await _dragFrom(tester, left, pitch * 3);
      expect(events.whereType<MzRowReorderEnd>().single.from, 1);
      events.clear();
      final again = _row(tester, 2);
      final right = again.localToGlobal(
        Offset(again.size.width + _pad - 2, again.size.height / 2),
      );
      expect(right.dx, lessThan(300), reason: 'the right padding is shown');
      await _dragFrom(tester, right, pitch * 2);
      expect(events.whereType<MzRowReorderEnd>().single.from, 2);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('without rowReordering a drag from the padding picks no row '
        'up', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      await pumpTable(tester, _table());
      final before = [
        for (final r in rowsOf(tester, role: MzTableRowRole.data))
          r.localToGlobal(Offset.zero),
      ];
      final gesture = await tester.startGesture(
        _inPadding(tester, 1),
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveBy(const Offset(0, 60));
      await tester.pump(const Duration(milliseconds: 16));
      // No row lifted: every row is where it was, none drawn twice.
      expect([
        for (final r in rowsOf(tester, role: MzTableRowRole.data))
          r.localToGlobal(Offset.zero),
      ], before);
      await gesture.up();
      await tester.pumpAndSettle();
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('without rowReordering the padding is not the row: a tap '
        'there is no row tap, a tap on the row is', (tester) async {
      final taps = <MzRowTapDetails>[];
      await pumpTable(
        tester,
        _table(
          gestures: MzTableGestures(
            onRowTap: (d) {
              taps.add(d);
              return .forwarded;
            },
          ),
        ),
      );
      await tester.tapAt(_inPadding(tester, 1));
      await tester.pump(kDoubleTapTimeout);
      expect(taps, isEmpty);
      await tester.tapAt(_row(tester, 1).localToGlobal(const Offset(2, 2)));
      await tester.pump(kDoubleTapTimeout);
      expect(taps.single.index, 1);
    });

    testWidgets("while rows pick up, a tap in the padding is the row's", (
      tester,
    ) async {
      final taps = <MzRowTapDetails>[];
      await pumpTable(
        tester,
        _table(
          reorder: _reorder([]),
          gestures: MzTableGestures(
            onRowTap: (d) {
              taps.add(d);
              return .forwarded;
            },
          ),
        ),
      );
      await tester.tapAt(_inPadding(tester, 1));
      await tester.pump(kDoubleTapTimeout);
      expect(taps.single.index, 1);
      expect(taps.single.column, isNull);
    });
  });

  group('semantics', () {
    // A reorderable table's row node carries its move actions, as a list
    // row's does: a screen reader on the row is offered them, and no blank
    // node above the row holds them. The legacy variants (lean, own
    // Scrollable, full width) are one here: every row is painted and
    // windows its columns, and a full-width row is a special row kind.
    testWidgets('a row carries its move actions', (tester) async {
      await withSemantics(tester, () async {
        final rows = [for (var i = 0; i < 6; i++) 'row $i'];
        final moves = <(int, int)>[];
        await tester.pumpWidget(
          _app(
            MzTable.builder(
              rowCount: rows.length,
              rowKey: (i) => i,
              columns: _m5Columns(rows),
              rowReordering: MzRowReordering(
                onReorder: _m5OnMoved((from, to) => moves.add((from, to))),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final found = _nodesWithMoves();
        // Every row but the last moves down.
        expect(found, hasLength(rows.length - 1));
        // Each is a row's own node, not a blank one above it.
        for (final node in found) {
          expect(node.getSemanticsData().role, SemanticsRole.row);
        }
        final row = _m5Row(1);
        expect(_moves(row), containsAll(<String>['Move up', 'Move down']));
        _moveDown(row);
        await tester.pumpAndSettle();
        expect(moves, hasLength(1));
        expect(moves.single.$1, 1);
      });
    });

    // With semantics on, a slot that built a new move-actions map with every
    // build built the row's cells again: here the rows a paced jump leaves,
    // which are parked (their slots build again, inert) before they unmount.
    // How many rows the jump mounts per frame follows the time budget, so
    // only the rows that were there before the jump are counted.
    testWidgets('semantics on: the rows a paced jump leaves do not build '
        'again', (tester) async {
      await withSemantics(tester, () async {
        final rows = [for (var i = 0; i < 2000; i++) 'row $i'];
        Future<int> rowBuildsOnJump({required bool reorder}) async {
          final controller = ScrollController();
          addTearDown(controller.dispose);
          await tester.pumpWidget(
            _app(
              MzTable.builder(
                rowCount: rows.length,
                rowKey: (i) => i,
                columns: _m5Columns(rows),
                verticalDetails: ScrollableDetails.vertical(
                  controller: controller,
                ),
                rowReordering: reorder
                    ? MzRowReordering(onReorder: (_) {})
                    : null,
                performance: const MzTablePerformance(
                  pacing: MzMountPacing(
                    progressiveMounting: true,
                    progressiveJumps: true,
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final before = find
              .byWidgetPredicate(
                (w) => w.runtimeType.toString() == 'RawMzTableRow',
              )
              .evaluate()
              .toSet();
          expect(before, isNotEmpty);
          var builds = 0;
          debugOnRebuildDirtyWidget = (element, _) {
            if (before.contains(element)) builds++;
          };
          controller.jumpTo(controller.position.maxScrollExtent * 0.7);
          for (var i = 0; i < 10; i++) {
            await tester.pump(const Duration(milliseconds: 16));
          }
          debugOnRebuildDirtyWidget = null;
          await tester.pumpWidget(const SizedBox.shrink());
          return builds;
        }

        expect(await rowBuildsOnJump(reorder: false), 0);
        expect(await rowBuildsOnJump(reorder: true), 0);
      });
    });

    testWidgets('a row kept across an insert above it moves from its new '
        'place', (tester) async {
      // The kept actions read the row's index when they run.
      await withSemantics(tester, () async {
        final moves = <(String, int)>[];
        Future<void> pump(List<String> rows) => tester.pumpWidget(
          _app(
            MzTable.builder(
              rowCount: rows.length,
              rowKey: (i) => rows[i],
              columns: _m5Columns(rows),
              rowReordering: MzRowReordering(
                onReorder: _m5OnMoved(
                  (from, to) => moves.add((rows[from], to)),
                ),
              ),
            ),
          ),
        );
        final rows = [for (var i = 0; i < 6; i++) 'row $i'];
        await pump(rows);
        await tester.pumpAndSettle();
        await pump(['new', ...rows]);
        await tester.pumpAndSettle();
        // 'row 2' is now the fourth row.
        _moveDown(_m5Row(3));
        await tester.pumpAndSettle();
        expect(moves, [('row 2', 4)]);
      });
    });

    test('MzRowNeighbour, MzRowMove, MzRowReorderEvent, MzRowReordering', () {
      const n1 = MzRowNeighbour(index: 1, kind: MzTableRowKind.row, key: 'k1');
      const n2 = MzRowNeighbour(index: 1, kind: MzTableRowKind.row, key: 'k1');
      expect(n1, n2);
      expect(n1.hashCode, n2.hashCode);
      expect(n1.toString(), contains('MzRowNeighbour'));

      const m = MzRowMove(
        indexes: [1],
        keys: ['k1'],
        insertIndex: 3,
        toIndex: 2,
        into: true,
        before: n1,
      );
      expect(m.toString(), contains('MzRowMove'));
      expect(
        const MzRowReorderStart(rowKey: 'k1', from: 1).toString(),
        contains('MzRowReorderStart'),
      );
      expect(
        const MzRowReorderUpdate(rowKey: 'k1', from: 1, to: 2).toString(),
        contains('MzRowReorderUpdate'),
      );
      expect(
        const MzRowReorderEnd(
          rowKey: 'k1',
          from: 1,
          to: 2,
          cancelled: true,
        ).toString(),
        contains('cancelled'),
      );

      final r1 = MzRowReordering(
        onReorder: (_) {},
        pickup: MzRowPickup.handle,
        showHandleColumn: false,
        dropOntoGroups: false,
        displaceRows: false,
      );
      final r2 = MzRowReordering(
        onReorder: (_) {},
        pickup: MzRowPickup.handle,
        showHandleColumn: false,
        dropOntoGroups: false,
        displaceRows: false,
      );
      expect(r1, r2);
      expect(r1.hashCode, r2.hashCode);
      expect(
        r1.toDiagnosticsNode().toStringDeep(),
        contains('no handle column'),
      );
      expect(
        const MzRowDragHandle(
          cursor: SystemMouseCursors.grab,
          child: SizedBox.shrink(),
        ).toDiagnosticsNode().toStringDeep(),
        contains('cursor'),
      );
    });

    testWidgets(
      'self-referential groupRowOf(g) == g never infinite-loops, out-of-bounds '
      'dragItems are ignored, and Alt+Home moves to row 0 safely (#78, #80)',
      (tester) async {
        final events = <MzRowReorderEvent>[];
        var mounted = true;
        late StateSetter rebuild;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  rebuild = setState;
                  if (!mounted) return const SizedBox.shrink();
                  return SizedBox(
                    width: 400,
                    height: 300,
                    child: MzTable(
                      delegate: MzTableBuilderDelegate(
                        rowCount: 4,
                        rowKey: (i) => 'r$i',
                        rowKindAt: (i) => i == 0
                            ? const MzTableRowKind.group(level: 0)
                            : MzTableRowKind.row,
                        // Self-referential cycle: group 0 points to itself
                        // (#78)!
                        groupRowOf: (i) => 0,
                        groupAt: (i) => i == 0
                            ? const MzTableGroup(
                                key: 'g0',
                                columnId: 'a',
                                value: 'G0',
                                depth: 0,
                                count: 3,
                                collapsed: false,
                              )
                            : null,
                      ),
                      grouping: const MzTableGrouping(groupedColumns: ['a']),
                      navigation: const MzTableNavigation.rows(),
                      rowReordering: MzRowReordering(
                        dragItems: (i) => [-1, i, 999],
                        onReorder: (e) {
                          events.add(e);
                          if (e is MzRowReorderEnd && e.move != null) {
                            rebuild(() => mounted = false);
                          }
                        },
                      ),
                      columns: [
                        MzColumn(
                          id: 'a',
                          width: const MzColumnWidth.fixed(160),
                          text: (i) => 'row $i',
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        // Focus row 2 and press Alt+Home to move to row 0 (unmounts in
        // onReorder).
        await tester.tap(find.byType(MzTable));
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.home);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'dragged row proxy applies WidgetState.dragged MzRowDecoration',
      (tester) async {
        final items = ['A', 'B', 'C', 'D'];
        await pumpTable(
          tester,
          MzTableTheme(
            data: MzTableThemeData(
              rowDecoration: WidgetStateProperty.resolveWith(
                (states) => states.contains(WidgetState.dragged)
                    ? const MzRowDecoration(
                        color: Color(0xFFE3F2FD),
                        border: Border.fromBorderSide(
                          BorderSide(color: Color(0xFF1565C0)),
                        ),
                        borderRadius: BorderRadius.all(Radius.circular(6)),
                      )
                    : null,
              ),
            ),
            child: MzTable.builder(
              rowCount: items.length,
              rowKey: (i) => items[i],
              columns: _m5Columns(items),
              rowReordering: MzRowReordering(onReorder: (d) {}),
            ),
          ),
        );
        final handle = tester.getTopLeft(dataRow(0));
        final g = await tester.startGesture(
          Offset(handle.dx + 16, handle.dy + 15),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        await g.moveBy(const Offset(0, 60));
        await tester.pump();
        await g.up();
        await g.removePointer();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'dragged row decoration with blendMode but no color or gradient does '
      'not assert',
      (tester) async {
        final items = ['A', 'B', 'C'];
        await pumpTable(
          tester,
          MzTableTheme(
            data: MzTableThemeData(
              rowDecoration: WidgetStateProperty.resolveWith(
                (states) => states.contains(WidgetState.dragged)
                    ? const MzRowDecoration(
                        border: Border.fromBorderSide(
                          BorderSide(color: Color(0xFF1565C0)),
                        ),
                        blendMode: BlendMode.multiply,
                      )
                    : null,
              ),
            ),
            child: MzTable.builder(
              rowCount: items.length,
              rowKey: (i) => items[i],
              columns: _m5Columns(items),
              rowReordering: MzRowReordering(
                pickup: MzRowPickup.longPress,
                onReorder: (d) {},
              ),
            ),
          ),
        );
        final start = tester.getCenter(dataRow(0));
        final g = await tester.startGesture(
          start,
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
        await g.moveBy(const Offset(0, 50));
        await tester.pump();
        await g.up();
        await g.removePointer();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  });
}

typedef _R = ({String id, String group});

const _h = 40.0;

/// Rows (40 px each, no header, so row k sits at y = 40 k):
/// 0 A, 1 a1, 2 a2, 3 a3, 4 B, 5 b1, 6 b2, 7 note (custom), 8 C, 9 c1.
final List<Object> _entries = [
  tableGroup('A', columnId: 'group', count: 3),
  (id: 'a1', group: 'A'),
  (id: 'a2', group: 'A'),
  (id: 'a3', group: 'A'),
  tableGroup('B', columnId: 'group', count: 2),
  (id: 'b1', group: 'B'),
  (id: 'b2', group: 'B'),
  const Custom('note'),
  tableGroup('C', columnId: 'group'),
  (id: 'c1', group: 'C'),
];

List<MzColumnNode> _columns(List<Object?> entries) => [
  MzColumn(
    id: 'id',
    width: const MzColumnWidth.fixed(200),
    text: (i) => switch (entries[i]) {
      final _R r => r.id,
      _ => '',
    },
  ),
];

/// [GroupedRows] keyed by id, a custom row by its label, 40 px special
/// rows.
class _Rows extends GroupedRows {
  _Rows(super.entries, {super.version})
    : super(
        keyOf: (e) => switch (e) {
          final _R r => r.id,
          _ => null,
        },
      );

  @override
  Object? rowKey(int index) => switch (entries[index]) {
    final Custom custom => custom.label,
    _ => super.rowKey(index),
  };

  @override
  Widget buildSpecialRow(
    BuildContext context,
    int index,
    MzTableRowKind kind,
  ) => const SizedBox(height: _h, child: Text('special'));
}

Widget _grouped(MzRowReordering reorder, {List<Object>? entries}) {
  final rows = entries ?? _entries;
  return MzTable(
    delegate: _Rows(rows),
    columns: _columns(rows),
    header: null,
    grouping: const MzTableGrouping(pinned: false),
    rowReordering: reorder,
  );
}

List<_R> _flatRows() => [for (var i = 0; i < 8; i++) (id: 'r$i', group: '')];

Widget _flat(
  List<_R> rows,
  MzRowReordering reorder, {
  MzRowStyleBuilder? rowStyle,
  MzTableNavigation? navigation,
}) => MzTable(
  delegate: _Rows(rows),
  columns: _columns(rows),
  header: null,
  navigation: navigation,
  style: MzTableStyle(row: rowStyle),
  rowReordering: reorder,
);

ValueChanged<MzRowReorderEvent> _onMoves(ValueChanged<MzRowMove> moved) =>
    (event) {
      if (event case MzRowReorderEnd(:final move?)) moved(move);
    };

ValueChanged<MzRowReorderEvent> _onMoved(void Function(int, int) moved) =>
    (event) {
      if (event case MzRowReorderEnd(:final from, :final to, move: _?)) {
        moved(from, to);
      }
    };

Future<void> _pump(WidgetTester tester, Widget table) =>
    pumpGrouped(tester, table, width: 300, height: 600);

/// Picks up the row at [from] (a long press for a touch) and moves by
/// [dy] in steps, the gesture still down. Rows do not move aside
/// (`displaceRows: false`), so the proxy's top edge in the first half of
/// a row opens the gap before it, and the pointer over the middle of a
/// group row drops into it.
Future<TestGesture> _drag(
  WidgetTester tester,
  int from,
  double dy, {
  PointerDeviceKind kind = PointerDeviceKind.touch,
}) async {
  final gesture = await tester.startGesture(
    Offset(100, from * _h + _h / 2),
    kind: kind,
  );
  await tester.pump(
    kind == PointerDeviceKind.touch
        ? const Duration(milliseconds: 600)
        : Duration.zero,
  );
  final steps = math.max(1, (dy.abs() / 10).ceil());
  for (var i = 0; i < steps; i++) {
    await gesture.moveBy(Offset(0, dy / steps));
    await tester.pump(const Duration(milliseconds: 16));
  }
  await tester.pump(const Duration(milliseconds: 300));
  return gesture;
}

Future<void> _dropAt(
  WidgetTester tester,
  int from,
  double dy, {
  PointerDeviceKind kind = PointerDeviceKind.touch,
}) async {
  final gesture = await _drag(tester, from, dy, kind: kind);
  await gesture.up();
  await tester.pumpAndSettle();
}

/// The pointer offset that drops the row at [from] into the gap before
/// the row now at [gap]: the proxy's top 12 into that row.
double _toGap(int from, int gap) => (gap - from) * _h + 12;

/// The pointer offset that hovers the middle of the row at [target].
double _onto(int from, int target) => (target - from) * _h;

/// [_Rows] with a data version.
class _VersionedRows extends _Rows {
  _VersionedRows(super.entries) : super(version: 1);
}

/// A custom row's widget that counts its states.
class _Field extends StatefulWidget {
  const _Field();

  static int created = 0;

  @override
  State<_Field> createState() => _FieldState();
}

class _FieldState extends State<_Field> {
  @override
  void initState() {
    super.initState();
    _Field.created++;
  }

  @override
  Widget build(BuildContext context) =>
      const SizedBox(height: 30, child: Text('custom'));
}

// --- Helpers from mz_row_reordering_cost_test.dart ---
/// 2 groups of 50,000 rows (a group row, then its data rows); every read
/// counted.
class _TwoGroups extends MzTableDelegate {
  // 49,999 data rows each: with their group rows, the 100,000 rows
  // bigTableColumns reads.
  static const half = 49999;
  int reads = 0;

  @override
  int get rowCount => 2 * (half + 1);

  @override
  MzTableRowKind rowKindAt(int index) {
    reads++;
    return index % (half + 1) == 0
        ? const MzTableRowKind.group(level: 0)
        : MzTableRowKind.row;
  }

  @override
  Object? rowKey(int index) {
    reads++;
    return index;
  }

  @override
  int? indexOfRowKey(Object key) => key is int ? key : null;

  @override
  int? groupRowOf(int index) {
    reads++;
    return index % (half + 1) == 0 ? null : index - index % (half + 1);
  }

  @override
  MzTableGroup? groupAt(int index) {
    reads++;
    return index % (half + 1) == 0
        ? MzTableGroup(
            key: 'g$index',
            columnId: 'c0',
            value: index,
            depth: 0,
            count: half,
            collapsed: false,
          )
        : null;
  }
}

/// 100k rows in groups of ten: a group row, then nine data rows.
class _GroupedBig extends MzTableDelegate {
  int kindReads = 0;

  @override
  int get rowCount => 100000;

  @override
  MzTableRowKind rowKindAt(int index) {
    kindReads++;
    return index % 10 == 0
        ? const MzTableRowKind.group(level: 0)
        : MzTableRowKind.row;
  }

  @override
  Object? rowKey(int index) => index;

  @override
  int? indexOfRowKey(Object key) => key is int ? key : null;

  @override
  int? groupRowOf(int index) => index % 10 == 0 ? null : index - index % 10;

  @override
  MzTableGroup? groupAt(int index) => index % 10 == 0
      ? MzTableGroup(
          key: 'g$index',
          columnId: 'c0',
          value: index,
          depth: 0,
          count: 9,
          collapsed: false,
        )
      : null;
}

// --- Helpers from mz_row_reordering_events_test.dart ---
const _m2H = 40.0;

List<String> _rows() => [for (var i = 0; i < 8; i++) 'r$i'];

Widget _m2Flat(List<String> rows, ValueChanged<MzRowReorderEvent> events) =>
    MzTable.builder(
      rowCount: rows.length,
      rowKey: (i) => rows[i],
      columns: [
        MzColumn(
          id: 'id',
          width: const MzColumnWidth.fixed(200),
          text: (i) => rows[i],
        ),
      ],
      header: null,
      rowReordering: MzRowReordering(displaceRows: false, onReorder: events),
    );

/// Picks the row at [from] up with a long press and moves by [dy] in
/// steps.
Future<TestGesture> _m2Drag(WidgetTester tester, int from, double dy) async {
  final gesture = await tester.startGesture(
    Offset(100, from * _m2H + _m2H / 2),
  );
  await tester.pump(const Duration(milliseconds: 600));
  final steps = math.max(1, (dy.abs() / 10).ceil());
  for (var i = 0; i < steps; i++) {
    await gesture.moveBy(Offset(0, dy / steps));
    await tester.pump(const Duration(milliseconds: 16));
  }
  await tester.pump(const Duration(milliseconds: 300));
  return gesture;
}

/// The offset that drops the row at [from] in the gap before row [gap].
double _m2ToGap(int from, int gap) => (gap - from) * _m2H + 12;

Future<void> _m2Pump(WidgetTester tester, Widget table) =>
    pumpGrouped(tester, table, width: 300, height: 600);

// --- Helpers from mz_row_reordering_flip_test.dart ---
final List<String> _ids = [for (var i = 0; i < 20; i++) 'r$i'];

List<MzColumnNode> _m3Columns({
  bool spans = false,
  bool scrollArea = false,
  bool groups = false,
}) {
  final leaves = <MzColumnNode>[
    MzColumn(
      id: 'id',
      width: const MzColumnWidth.fixed(100),
      pin: scrollArea ? MzColumnPin.leading : MzColumnPin.none,
      text: (i) => _ids[i],
    ),
    MzColumn(
      id: 'name',
      width: const MzColumnWidth.fixed(150),
      spanRows: spans,
      text: (i) => 'Name ${i ~/ 3}',
    ),
  ];
  return groups
      ? [MzColumnGroup(id: 'g', label: 'Group', children: leaves)]
      : leaves;
}

class _Host extends StatefulWidget {
  const _Host();

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  List<MzColumnNode> columns = _m3Columns(scrollArea: true, groups: true);

  void flip(List<MzColumnNode> next) => setState(() => columns = next);

  @override
  Widget build(BuildContext context) => MaterialApp(
    home: Material(
      // A table under a LayoutBuilder, as in a scroll view's sliver or a
      // CVTable: it builds while its LayoutBuilder lays out.
      child: LayoutBuilder(
        builder: (context, constraints) => SizedBox(
          width: 400,
          height: 600,
          child: MzTableTheme.merge(
            data: const MzTableThemeData(dataRowHeight: 40),
            child: MzTable.builder(
              rowCount: _ids.length,
              rowKey: (i) => _ids[i],
              columns: columns,
              header: null,
              rowReordering: MzRowReordering(onReorder: (_) {}),
            ),
          ),
        ),
      ),
    ),
  );
}

// --- Helpers from mz_row_reordering_padding_test.dart ---
const _pad = 10.0;

/// Eight rows of eight 120 wide columns in a 300 wide view, each row
/// padded by [_pad] on every side.
Widget _table({
  MzRowReordering? reorder,
  MzTableGestures? gestures,
  ScrollController? side,
}) => MzTable.builder(
  rowCount: 8,
  rowKey: (i) => 'r$i',
  header: null,
  columns: [
    for (var c = 0; c < 8; c++)
      MzColumn(
        id: 'c$c',
        width: const MzColumnWidth.fixed(120),
        text: (r) => 'r$r c$c',
      ),
  ],
  style: MzTableStyle(
    row: (_) => const MzRowStyle(padding: EdgeInsets.all(_pad)),
  ),
  horizontalDetails: ScrollableDetails.horizontal(controller: side),
  rowReordering: reorder,
  gestures: gestures,
);

/// Data row [index]'s render row (inside its padding).
RenderMzTableRow _row(WidgetTester tester, int index) => rowsOf(
  tester,
  role: MzTableRowRole.data,
).firstWhere((r) => r.index == index);

/// A point in the top left of row [index]'s padding, left of and above
/// its cells.
Offset _inPadding(WidgetTester tester, int index) =>
    _row(tester, index).localToGlobal(Offset.zero) -
    const Offset(_pad - 2, _pad - 2);

/// The height of a row with its padding.
double _pitch(WidgetTester tester) => _row(tester, 0).size.height + 2 * _pad;

/// Presses at [at] with [kind], waits [hold], then drags down by [dy] in
/// steps and lets go.
Future<void> _dragFrom(
  WidgetTester tester,
  Offset at,
  double dy, {
  PointerDeviceKind kind = PointerDeviceKind.mouse,
  Duration hold = Duration.zero,
}) async {
  final gesture = await tester.startGesture(at, kind: kind);
  await tester.pump(hold);
  for (var i = 0; i < 10; i++) {
    await gesture.moveBy(Offset(0, dy / 10));
    await tester.pump(const Duration(milliseconds: 16));
  }
  await tester.pump(const Duration(milliseconds: 300));
  await gesture.up();
  await tester.pumpAndSettle();
}

MzRowReordering _reorder(List<MzRowReorderEvent> events) =>
    MzRowReordering(displaceRows: false, onReorder: events.add);

// --- Helpers from mz_row_reordering_semantics_test.dart ---
/// The End's (from, to) of a move.
ValueChanged<MzRowReorderEvent> _m5OnMoved(void Function(int, int) moved) =>
    (event) {
      if (event case MzRowReorderEnd(:final from, :final to, move: _?)) {
        moved(from, to);
      }
    };

/// The labels of the move actions on [node].
List<String> _moves(SemanticsNode node) => [
  for (final id
      in node.getSemanticsData().customSemanticsActionIds ?? const <int>[])
    ?CustomSemanticsAction.getAction(id)?.label,
];

SemanticsNode get _root => RendererBinding
    .instance
    .renderViews
    .first
    .owner!
    .semanticsOwner!
    .rootSemanticsNode!;

/// Every node offering a move.
List<SemanticsNode> _nodesWithMoves() {
  final found = <SemanticsNode>[];
  bool visit(SemanticsNode node) {
    if (_moves(node).contains('Move down')) found.add(node);
    node.visitChildren(visit);
    return true;
  }

  _root.visitChildren(visit);
  return found;
}

/// The node of the data row at [index]: a row node says its place as
/// `IndexedSemantics` gives a list child's (the legacy rows' label said
/// "Row n of m").
SemanticsNode _m5Row(int index) {
  SemanticsNode? hit;
  bool visit(SemanticsNode node) {
    if (node.getSemanticsData().role == SemanticsRole.row &&
        node.indexInParent == index) {
      hit = node;
    }
    if (hit == null) node.visitChildren(visit);
    return hit == null;
  }

  _root.visitChildren(visit);
  return hit!;
}

void _moveDown(SemanticsNode row) {
  final down = row.getSemanticsData().customSemanticsActionIds!.firstWhere(
    (id) => CustomSemanticsAction.getAction(id)?.label == 'Move down',
  );
  row.owner!.performAction(row.id, SemanticsAction.customAction, down);
}

Widget _app(Widget table) => MaterialApp(
  home: Material(
    child: SizedBox(
      width: 300,
      height: 600,
      child: MzTableTheme.merge(
        data: const MzTableThemeData(dataRowHeight: 40),
        child: table,
      ),
    ),
  ),
);

List<MzColumnNode> _m5Columns(List<String> rows) => [
  MzColumn(
    id: 'name',
    width: const MzColumnWidth.fixed(200),
    text: (i) => rows[i],
  ),
];
