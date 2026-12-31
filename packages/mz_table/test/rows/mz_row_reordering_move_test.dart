import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';

import '../support/grouped_rows.dart';
import '../support/table_harness.dart' show dataRow;

void main() {
  group('mz row reordering move', () {
    group('with group rows', () {
      testWidgets('moving a row into another group reports the groups and '
          'neighbours', (tester) async {
        await _onDesktop(() async {
          final moves = <MzRowMove>[];
          await _pump(
            tester,
            reorder: MzRowReordering(
              onReorder: _onMoves(moves.add),
              displaceRows: false,
            ),
          );
          // a1 (row 1) to the gap between b1 (5) and b2 (6).
          await _dropAt(tester, 1, _toGap(1, 6));
          final move = moves.single;
          expect(move.keys, ['a1']);
          expect(move.fromGroupKeys, {'A'});
          expect(move.toGroupKey, 'B');
          expect(move.toGroup?.depth, 0);
          expect([for (final g in move.toGroupPath) g.key], ['B']);
          expect(move.insertIndex, 6);
          expect(move.toIndex, 5);
          expect(move.before?.key, 'b1');
          expect(move.before?.kind, MzTableRowKind.row);
          expect(move.after?.key, 'b2');
          expect(move.into, isFalse);
          expect(move.changesGroup, isTrue);
          expect(move.isGroupMove, isFalse);
        });
      });

      testWidgets('rows move between pinned groups too', (tester) async {
        await _onDesktop(() async {
          final moves = <MzRowMove>[];
          await _pump(
            tester,
            pinned: true,
            reorder: MzRowReordering(
              onReorder: _onMoves(moves.add),
              displaceRows: false,
            ),
          );
          await _dropAt(tester, 1, _toGap(1, 6));
          expect(moves.single.toGroupKey, 'B');
          expect(moves.single.before?.key, 'b1');
        });
      });

      testWidgets('the gap right after a group row lands in that group', (
        tester,
      ) async {
        await _onDesktop(() async {
          final moves = <MzRowMove>[];
          await _pump(
            tester,
            reorder: MzRowReordering(
              onReorder: _onMoves(moves.add),
              displaceRows: false,
              dropOntoGroups: false,
            ),
          );
          // c1 (9) up to the gap right after B's row (4).
          await _dropAt(tester, 9, _toGap(9, 5));
          final move = moves.single;
          expect(move.before?.kind, const MzTableRowKind.group(level: 0));
          expect(move.before?.key, 'B');
          expect(move.toGroupKey, 'B');
          expect(move.insertIndex, 5);
          expect(move.toIndex, 5);
        });
      });

      testWidgets('dropping onto a group row moves into that group', (
        tester,
      ) async {
        await _onDesktop(() async {
          final moves = <MzRowMove>[];
          await _pump(
            tester,
            reorder: MzRowReordering(
              onReorder: _onMoves(moves.add),
              displaceRows: false,
            ),
          );
          // a2 (2) onto C's row (8).
          await _dropAt(tester, 2, _onto(2, 8));
          final move = moves.single;
          expect(move.into, isTrue);
          expect(move.toGroupKey, 'C');
          expect(move.before?.key, 'C');
          expect(move.insertIndex, 9);
          expect(move.toIndex, 8);
        });
      });

      testWidgets('a row is not dropped above every group', (tester) async {
        await _onDesktop(() async {
          final moves = <MzRowMove>[];
          await _pump(
            tester,
            reorder: MzRowReordering(
              onReorder: _onMoves(moves.add),
              displaceRows: false,
            ),
          );
          // b1 (5) up to the very top: the gap before A has no group.
          await _dropAt(tester, 5, -5 * _height - 20);
          for (final move in moves) {
            expect(move.toGroup, isNotNull);
          }
        });
      });

      testWidgets('a custom row is a neighbour but stays put', (tester) async {
        await _onDesktop(() async {
          final moves = <MzRowMove>[];
          await _pump(
            tester,
            reorder: MzRowReordering(
              onReorder: _onMoves(moves.add),
              displaceRows: false,
              dropOntoGroups: false,
            ),
          );
          // b1 (5) to the gap after the note (7), before C.
          await _dropAt(tester, 5, _toGap(5, 8));
          final move = moves.single;
          expect(move.before?.kind, MzTableRowKind.custom);
          expect(move.before?.key, 'note');
          expect(move.after?.key, 'C');
          expect(move.toGroupKey, 'B');
          // The note itself does not pick up.
          moves.clear();
          await _dropAt(tester, 7, _toGap(7, 2));
          expect(moves, isEmpty);
        });
      });

      testWidgets('canDrop vetoes a target group', (tester) async {
        await _onDesktop(() async {
          final moves = <MzRowMove>[];
          final asked = <Object?>{};
          await _pump(
            tester,
            reorder: MzRowReordering(
              onReorder: _onMoves(moves.add),
              displaceRows: false,
              canDrop: (move) {
                asked.add(move.toGroupKey);
                return move.toGroupKey != 'C';
              },
            ),
          );
          // a1 (1) all the way down into C: C is refused, B is kept.
          await _dropAt(tester, 1, _toGap(1, 10));
          expect(asked, containsAll(<Object>['A', 'B', 'C']));
          expect(moves.single.toGroupKey, 'B');
        });
      });

      testWidgets('a group row drags its group when canDrag allows it', (
        tester,
      ) async {
        await _onDesktop(() async {
          final moves = <MzRowMove>[];
          final asked = <MzTableRowKind>{};
          await _pump(
            tester,
            reorder: MzRowReordering(
              onReorder: _onMoves(moves.add),
              displaceRows: false,
              canDrag: (index, kind) {
                asked.add(kind);
                return kind.isGroup;
              },
            ),
          );
          // Items no longer drag: canDrag decides for every row.
          await _dropAt(tester, 1, _toGap(1, 6));
          expect(moves, isEmpty);
          // C (8) with c1 up above A (gap 0).
          await _dropAt(tester, 8, _toGap(8, 0) - 8);
          expect(asked.any((kind) => kind.isGroup), isTrue);
          final move = moves.single;
          expect(move.isGroupMove, isTrue);
          expect(move.group?.key, 'C');
          expect(move.keys, ['c1']);
          expect(move.toGroupPath, isEmpty);
          expect(move.insertIndex, 0);
          expect(move.toIndex, 0);
          expect(move.after?.key, 'A');
        });
      });

      testWidgets('a nested group moves into the group around the one it is '
          'dropped after', (tester) async {
        await _onDesktop(() async {
          final moves = <MzRowMove>[];
          await _pump(
            tester,
            data: _Rows([
              tableGroup('A'),
              tableGroup('A1', depth: 1),
              (id: 'a11', group: 'A1'),
              tableGroup('A2', depth: 1),
              (id: 'a21', group: 'A2'),
              tableGroup('B'),
              tableGroup('B1', depth: 1),
              (id: 'b11', group: 'B1'),
            ]),
            reorder: MzRowReordering(
              onReorder: _onMoves(moves.add),
              displaceRows: false,
              canDrag: (index, kind) => kind.isGroup,
            ),
          );
          // A2 (3) with a21 below the last row, which is in B1.
          await _dropAt(tester, 3, _toGap(3, 8));
          final move = moves.single;
          expect(move.keys, ['a21']);
          expect(move.before?.key, 'b11');
          expect([for (final g in move.toGroupPath) g.key], ['B']);
        });
      });

      testWidgets('a group lands only between groups', (tester) async {
        await _onDesktop(() async {
          final moves = <MzRowMove>[];
          await _pump(
            tester,
            reorder: MzRowReordering(
              onReorder: _onMoves(moves.add),
              displaceRows: false,
              canDrag: (index, kind) => kind.isGroup,
            ),
          );
          // A (0) with its rows down into B's rows: the gap between b1 and
          // b2 is refused, so it lands before B or not at all.
          await _dropAt(tester, 0, _toGap(0, 6));
          for (final move in moves) {
            expect(move.after?.kind.isGroup ?? true, isTrue);
          }
        });
      });

      testWidgets('the target group is highlighted while hovering', (
        tester,
      ) async {
        await _onDesktop(() async {
          const highlight = MzSectionDropIndicator(
            color: Color(0x3300FF00),
            borderColor: null,
          );
          await _pump(
            tester,
            reorder: MzRowReordering(
              onReorder: (_) {},
              displaceRows: false,
              groupDropIndicator: highlight,
            ),
          );
          final gesture = await _drag(tester, 1, _toGap(1, 6));
          final list = _list(tester);
          expect(list, paints..rrect(color: highlight.color));
          await gesture.up();
          await tester.pumpAndSettle();
          expect(list, isNot(paints..rrect(color: highlight.color)));
        });
      });

      testWidgets('the highlight can cover only the decorated part', (
        tester,
      ) async {
        await _onDesktop(() async {
          /// The highlight's fill, painted while hovering with [area].
          Future<RRect> hover(MzSectionDropArea area) async {
            final highlight = MzSectionDropIndicator(
              color: const Color(0x3300FF00),
              borderColor: null,
              inset: 0,
              area: area,
            );
            await _pump(
              tester,
              groupDecoration: const MzGroupDecoration(
                decoration: BoxDecoration(
                  color: Color(0x0F000000),
                  borderRadius: BorderRadius.all(Radius.circular(12)),
                ),
                margin: EdgeInsets.all(4),
                includeGroupRow: false,
              ),
              reorder: MzRowReordering(
                onReorder: (_) {},
                displaceRows: false,
                groupDropIndicator: highlight,
              ),
            );
            final gesture = await _drag(tester, 1, _toGap(1, 6));
            final fills = <RRect>[];
            expect(
              _list(tester),
              paints..everything((method, args) {
                if (method == #drawRRect &&
                    (args[1] as Paint).color.toARGB32() ==
                        highlight.color.toARGB32()) {
                  fills.add(args[0] as RRect);
                }
                return true;
              }),
            );
            await gesture.up();
            await tester.pumpAndSettle();
            return fills.single;
          }

          final whole = await hover(MzSectionDropArea.section);
          final decorated = await hover(MzSectionDropArea.decoration);
          // Below the group row and inside the margin, in the card's corners.
          expect(decorated.top, moreOrLessEquals(whole.top + _height + 4));
          expect(decorated.left, moreOrLessEquals(whole.left + 4));
          expect(decorated.right, moreOrLessEquals(whole.right - 4));
          expect(decorated.bottom, moreOrLessEquals(whole.bottom - 4));
          expect(whole.tlRadiusX, 6);
          expect(decorated.tlRadiusX, 12);
        });
      });
    });

    group('several rows', () {
      testWidgets('the count badge writes its number through formatCount', (
        tester,
      ) async {
        await _onDesktop(() async {
          final rows = _Rows(_entries);
          await tester.pumpWidget(
            MaterialApp(
              localizationsDelegates: const [
                _Strings(),
                DefaultMaterialLocalizations.delegate,
                DefaultWidgetsLocalizations.delegate,
              ],
              home: Material(
                child: Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: 300,
                    height: 600,
                    child: MzTableTheme.merge(
                      data: const MzTableThemeData(
                        dataRowHeight: _height,
                        groupTheme: MzTableRowThemeData(height: _height),
                      ),
                      child: MzTable(
                        columns: [
                          MzColumn(
                            id: 'id',
                            width: const MzColumnWidth.fixed(200),
                            text: (i) => '$i',
                          ),
                        ],
                        delegate: rows,
                        header: null,
                        grouping: const MzTableGrouping(pinned: false),
                        rowReordering: MzRowReordering(
                          onReorder: (_) {},
                          displaceRows: false,
                          dragItems: _selectedRows({'a1', 'a3', 'c1'}, rows),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          final gesture = await _drag(tester, 1, _toGap(1, 6));
          expect(find.text('<3>'), findsOneWidget);
          await gesture.up();
          await tester.pumpAndSettle();
        });
      });

      testWidgets('dragging a selected row moves the selection', (
        tester,
      ) async {
        await _onDesktop(() async {
          final moves = <MzRowMove>[];
          final rows = _Rows(_entries);
          await _pump(
            tester,
            data: rows,
            reorder: MzRowReordering(
              onReorder: _onMoves(moves.add),
              displaceRows: false,
              dragItems: _selectedRows({'a1', 'a3', 'c1'}, rows),
            ),
          );
          final gesture = await _drag(tester, 1, _toGap(1, 6));
          // The default feedback carries a count badge.
          expect(find.text('3'), findsOneWidget);
          await gesture.up();
          await tester.pumpAndSettle();
          final move = moves.single;
          expect(move.keys, ['a1', 'a3', 'c1']);
          expect(move.fromGroupKeys, {'A', 'C'});
          expect(move.toGroupKey, 'B');
          expect(move.insertIndex, 6);
          // a1 and a3 sit before the gap.
          expect(move.toIndex, 4);
        });
      });

      testWidgets('dragging an unselected row moves only that row', (
        tester,
      ) async {
        await _onDesktop(() async {
          final moves = <MzRowMove>[];
          final rows = _Rows(_entries);
          await _pump(
            tester,
            data: rows,
            reorder: MzRowReordering(
              onReorder: _onMoves(moves.add),
              displaceRows: false,
              dragItems: _selectedRows({'a1', 'a3'}, rows),
            ),
          );
          await _dropAt(tester, 2, _toGap(2, 6));
          expect(moves.single.keys, ['a2']);
        });
      });

      testWidgets('dragItems picks the rows that move', (tester) async {
        await _onDesktop(() async {
          final moves = <MzRowMove>[];
          await _pump(
            tester,
            reorder: MzRowReordering(
              onReorder: _onMoves(moves.add),
              displaceRows: false,
              // Every row of the picked row's group.
              dragItems: (picked) => [
                for (var i = 0; i < _entries.length; i++)
                  if (_entries[i] case final _R e
                      when e.group == (_entries[picked] as _R).group)
                    i,
              ],
            ),
          );
          await _dropAt(tester, 2, _toGap(2, 9));
          expect(moves.single.keys, ['a1', 'a2', 'a3']);
          expect(moves.single.toGroupKey, 'C');
        });
      });

      testWidgets('feedbackBuilder draws the dragged rows', (tester) async {
        await _onDesktop(() async {
          final drags = <MzRowDragDetails>[];
          final rows = _Rows(_entries);
          await _pump(
            tester,
            data: rows,
            reorder: MzRowReordering(
              onReorder: (_) {},
              displaceRows: false,
              dragItems: _selectedRows({'a1', 'a2'}, rows),
              feedbackBuilder: (context, drag) {
                drags.add(drag);
                return Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text('Move ${drag.indexes.length} lines'),
                );
              },
            ),
          );
          final gesture = await _drag(tester, 1, _toGap(1, 6));
          expect(find.text('Move 2 lines'), findsOneWidget);
          expect((_entries[drags.last.index] as _R).id, 'a1');
          expect(drags.last.indexes, [1, 2]);
          await gesture.up();
          await tester.pumpAndSettle();
          expect(find.text('Move 2 lines'), findsNothing);
        });
      });

      testWidgets('several plain rows end in one move (applyTo)', (
        tester,
      ) async {
        await _onDesktop(() async {
          final list = [..._flat];
          final rows = _Rows(_flat);
          await _pump(
            tester,
            data: rows,
            reorder: MzRowReordering(
              displaceRows: false,
              dragItems: _selectedRows({'r1', 'r3', 'r4'}, rows),
              // The app moves its rows with the End.
              onReorder: (event) {
                if (event is MzRowReorderEnd) {
                  final moved = event.applyTo(list);
                  list
                    ..clear()
                    ..addAll(moved);
                }
              },
            ),
          );
          // r1 (1) to the gap before r7 (7).
          await _dropAt(tester, 1, _toGap(1, 7));
          expect(
            [for (final r in list) r.id],
            ['r0', 'r2', 'r5', 'r6', 'r1', 'r3', 'r4', 'r7'],
          );
        });
      });

      testWidgets('an open detail panel moves with its row', (tester) async {
        await _onDesktop(() async {
          final moves = <MzRowMove>[];
          await _pump(
            tester,
            data: _Rows(_flat),
            // The open details are the app's; the area sizes itself.
            rowDetails: MzRowDetails(
              expanded: const {'r1'},
              builder: (_, i) =>
                  SizedBox(height: _height, child: Text('detail r$i')),
            ),
            reorder: MzRowReordering(
              onReorder: _onMoves(moves.add),
              displaceRows: false,
            ),
          );
          expect(find.text('detail r1'), findsOneWidget);
          // r1 and its detail area are one slot (80 high): r1 below r4.
          await _dropAt(tester, 1, _toGap(1, 6) + 8);
          final move = moves.single;
          expect(move.keys, ['r1']);
          expect(move.before?.key, 'r4');
          expect(move.insertIndex, 5);
          expect(move.toIndex, 4);
        });
      });
    });
  });

  group('mz row reordering reorder', () {
    _reorderOffTests();

    testWidgets('a mouse drag moves a row on desktop', (tester) async {
      await _m1OnDesktop(() async {
        final moves = <(int, int)>[];
        await _m1Pump(tester, moves);
        await _mouseDrag(tester, tester.getCenter(find.text('row 0')));
        expect(moves, hasLength(1));
        expect(moves.single.$1, 0);
        expect(moves.single.$2, greaterThan(0));
      });
    });

    testWidgets('the dragged row is opaque over the rows it passes', (
      tester,
    ) async {
      await _m1OnDesktop(() async {
        await _m1Pump(tester, []);
        final gesture = await tester.startGesture(
          tester.getCenter(find.text('row 0')),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        for (var i = 0; i < 4; i++) {
          await gesture.moveBy(const Offset(0, 13));
          await tester.pump(const Duration(milliseconds: 16));
        }
        final fill = MzTableTokens.of(tester.element(find.byType(MzTable)))
            .colors
            .surface;
        // The proxy (the copy following the pointer) has the table's fill.
        expect(
          find.ancestor(
            of: find.text('row 0'),
            matching: find.byWidgetPredicate(
              (w) => w is ColoredBox && w.color == fill,
            ),
          ),
          findsWidgets,
        );
        await gesture.up();
        await tester.pumpAndSettle();
      });
    });

    testWidgets('a click still taps the row on desktop', (tester) async {
      await _m1OnDesktop(() async {
        final moves = <(int, int)>[];
        final taps = <int>[];
        await _m1Pump(tester, moves, onRowTap: taps.add);
        await tester.tap(find.text('row 2'), kind: PointerDeviceKind.mouse);
        await tester.pumpAndSettle();
        expect(taps, [2]);
        expect(moves, isEmpty);
      });
    });

    testWidgets('with range selection only the handle drags on desktop', (
      tester,
    ) async {
      await _m1OnDesktop(() async {
        final moves = <(int, int)>[];
        await _m1Pump(tester, moves, rangeSelection: true);
        await _mouseDrag(tester, tester.getCenter(find.text('row 0')));
        expect(moves, isEmpty);
        await _mouseDrag(tester, tester.getCenter(find.text('grip 0')));
        expect(moves, hasLength(1));
      });
    });

    testWidgets('a touch swipe scrolls instead of dragging on desktop', (
      tester,
    ) async {
      // Touch laptops and iPadOS Safari (which reports macOS) run the
      // desktop default: the whole row drags for a mouse, but a touch picks
      // up by long press, so a swipe scrolls.
      for (final platform in [TargetPlatform.macOS, TargetPlatform.linux]) {
        debugDefaultTargetPlatformOverride = platform;
        try {
          final moves = <(int, int)>[];
          // As legacy: the 400 px box fills the view (no Align), and the
          // rows grow to their two-line grip text, as legacy's did.
          await tester.pumpWidget(
            MaterialApp(
              home: Material(
                child: SizedBox(
                  width: 300,
                  height: 400,
                  child: MzTableTheme.merge(
                    data: const MzTableThemeData(dataRowHeight: 40),
                    child: MzTable.builder(
                      rowCount: 100,
                      rowKey: (i) => i,
                      columns: _columns,
                      rowReordering: MzRowReordering(
                        onReorder: _onMoved(
                          (from, to) => moves.add((from, to)),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          final start = tester.getCenter(find.text('row 6'));
          final gesture = await tester.startGesture(start);
          for (var i = 0; i < 15; i++) {
            await gesture.moveBy(const Offset(0, -20));
            await tester.pump(const Duration(milliseconds: 16));
          }
          await gesture.up();
          await tester.pumpAndSettle();
          expect(moves, isEmpty, reason: platform.name);
          // The rows scrolled up under the finger.
          expect(
            tester.getCenter(find.text('row 6')).dy,
            lessThan(start.dy - 200),
            reason: platform.name,
          );
          await tester.pumpWidget(const SizedBox());
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      }
    });

    testWidgets('a touch long press picks a row up on desktop', (tester) async {
      await _m1OnDesktop(() async {
        final moves = <(int, int)>[];
        await _m1Pump(tester, moves);
        final gesture = await tester.startGesture(
          tester.getCenter(find.text('row 0')),
        );
        await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
        for (var i = 0; i < 10; i++) {
          await gesture.moveBy(const Offset(0, 13));
          await tester.pump(const Duration(milliseconds: 16));
        }
        await gesture.up();
        await tester.pumpAndSettle();
        expect(moves, hasLength(1));
        expect(moves.single.$1, 0);
        // A handle cell still picks up at once by touch.
        moves.clear();
        final grip = await tester.startGesture(
          tester.getCenter(find.text('grip 1')),
        );
        for (var i = 0; i < 10; i++) {
          await grip.moveBy(const Offset(0, 13));
          await tester.pump(const Duration(milliseconds: 16));
        }
        await grip.up();
        await tester.pumpAndSettle();
        expect(moves, hasLength(1));
        expect(moves.single.$1, 1);
      });
    });

    testWidgets('pickup: drag drags a touch at once on desktop', (
      tester,
    ) async {
      // An explicit drag pickup keeps the whole row a drag area for every
      // pointer.
      await _m1OnDesktop(() async {
        final moves = <(int, int)>[];
        await _m1Pump(tester, moves, pickup: MzRowPickup.drag);
        final gesture = await tester.startGesture(
          tester.getCenter(find.text('row 0')),
        );
        for (var i = 0; i < 10; i++) {
          await gesture.moveBy(const Offset(0, 13));
          await tester.pump(const Duration(milliseconds: 16));
        }
        await gesture.up();
        await tester.pumpAndSettle();
        expect(moves, hasLength(1));
      });
    });

    testWidgets('pickup: handle drags only from MzRowDragHandle', (
      tester,
    ) async {
      await _m1OnDesktop(() async {
        final moves = <(int, int)>[];
        await _m1Pump(tester, moves, pickup: MzRowPickup.handle);
        await _mouseDrag(tester, tester.getCenter(find.text('row 0')));
        expect(moves, isEmpty);
        await _mouseDrag(tester, tester.getCenter(find.text('grip 0')));
        expect(moves, hasLength(1));
      });
    });

    testWidgets('pickup: longPress waits on desktop', (tester) async {
      await _m1OnDesktop(() async {
        final moves = <(int, int)>[];
        await _m1Pump(tester, moves, pickup: MzRowPickup.longPress);
        await _mouseDrag(tester, tester.getCenter(find.text('row 0')));
        expect(moves, isEmpty);
      });
    });

    testWidgets('a new pickup reaches rows reused by revision', (tester) async {
      // Rows kept by their revision take the new pickup too: after a switch
      // to a handle or a long press the whole row is no drag area, and a row
      // switched to plain drags becomes one.
      await _m1OnDesktop(() async {
        final moves = <(int, int)>[];
        final data = MzTableBuilderDelegate(rowCount: _count, rowKey: (i) => i);
        Future<void> pump(MzRowPickup pickup) => tester.pumpWidget(
          _app(
            MzTable(
              columns: _columns,
              delegate: data,
              rowReordering: MzRowReordering(
                pickup: pickup,
                onReorder: _onMoved((from, to) => moves.add((from, to))),
              ),
            ),
          ),
        );
        await pump(MzRowPickup.drag);
        await pump(MzRowPickup.handle);
        await _mouseDrag(tester, tester.getCenter(find.text('row 0')));
        expect(moves, isEmpty);
        await pump(MzRowPickup.drag);
        await _mouseDrag(tester, tester.getCenter(find.text('row 0')));
        expect(moves, hasLength(1));
      });
    });
  });
}

typedef _R = ({String id, String group});

const _height = 40.0;

const _note = Custom('Missing hours');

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
  _note,
  tableGroup('C', columnId: 'group'),
  (id: 'c1', group: 'C'),
];

final List<_R> _flat = [for (var i = 0; i < 8; i++) (id: 'r$i', group: '')];

/// The rows of [entries]: keyed by id, the note 'note', drawn as a
/// full-width banner.
class _Rows extends GroupedRows {
  _Rows(super.entries)
    : super(
        keyOf: (e) => switch (e) {
          final _R r => r.id,
          _ => null,
        },
      );

  @override
  Object? rowKey(int index) =>
      identical(entries[index], _note) ? 'note' : super.rowKey(index);

  @override
  Widget buildSpecialRow(
    BuildContext context,
    int index,
    MzTableRowKind kind,
  ) => SizedBox(height: _height, child: Text(_note.label));
}

/// The rows a drag of a selected row takes: the selected ones, in order.
List<int> Function(int index) _selectedRows(Set<Object> keys, _Rows rows) =>
    (index) {
      final key = rows.rowKey(index);
      if (key == null || !keys.contains(key)) return [index];
      return [
        for (var i = 0; i < rows.rowCount; i++)
          if (rows.rowKindAt(i).isRow && keys.contains(rows.rowKey(i))) i,
      ];
    };

ValueChanged<MzRowReorderEvent> _onMoves(ValueChanged<MzRowMove> moved) =>
    (event) {
      if (event case MzRowReorderEnd(:final move?)) moved(move);
    };

Future<void> _pump(
  WidgetTester tester, {
  required MzRowReordering reorder,
  _Rows? data,
  MzRowDetails? rowDetails,
  bool pinned = false,
  MzGroupDecoration? groupDecoration,
}) {
  final rows = data ?? _Rows(_entries);
  return pumpGrouped(
    tester,
    MzTable(
      columns: [
        MzColumn(
          id: 'id',
          width: const MzColumnWidth.fixed(200),
          text: (i) => switch (rows.entries[i]) {
            final _R r => r.id,
            _ => '',
          },
        ),
      ],
      delegate: rows,
      header: null,
      // Flat rows (no group rows) have no grouping, as legacy's flat
      // tables had no groups.
      grouping: identical(rows.entries, _flat)
          ? null
          : MzTableGrouping(
              pinned: pinned,
              decoration: groupDecoration == null
                  ? null
                  : (_) => groupDecoration,
            ),
      rowReordering: reorder,
      rowDetails: rowDetails,
    ),
    width: 300,
    height: 600,
    theme: const MzTableThemeData(
      dataRowHeight: _height,
      groupTheme: MzTableRowThemeData(height: _height),
    ),
  );
}

/// Picks up the row at [from] with the mouse and moves it by [dy], the
/// gesture still down. With rows not moving aside the dragged row's top
/// edge picks the gap: `dy = (gap - from) * _height + 8` opens the gap
/// `gap`; `dy = (target - from) * _height` hovers the middle of `target`.
Future<TestGesture> _drag(WidgetTester tester, int from, double dy) async {
  final gesture = await tester.startGesture(
    Offset(100, from * _height + _height / 2),
    kind: PointerDeviceKind.mouse,
  );
  await tester.pump();
  final steps = (dy.abs() / 8).ceil().clamp(1, 1000);
  for (var i = 0; i < steps; i++) {
    await gesture.moveBy(Offset(0, dy / steps));
    await tester.pump(const Duration(milliseconds: 16));
  }
  await tester.pump(const Duration(milliseconds: 300));
  return gesture;
}

Future<void> _dropAt(WidgetTester tester, int from, double dy) async {
  final gesture = await _drag(tester, from, dy);
  await gesture.up();
  await tester.pumpAndSettle();
}

double _toGap(int from, int gap) => (gap - from) * _height + 8;

double _onto(int from, int target) => (target - from) * _height;

/// Runs [body] as on macOS (a plain mouse drag picks a row up).
Future<void> _onDesktop(Future<void> Function() body) async {
  debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
  try {
    await body();
  } finally {
    debugDefaultTargetPlatformOverride = null;
  }
}

RenderObject _list(WidgetTester tester) => tester.allRenderObjects.firstWhere(
  (r) => r.runtimeType.toString().contains('RenderMzSliver'),
);

/// English strings with every number in brackets.
class _Bracketed extends DefaultMzTableLocalizations {
  const _Bracketed();

  @override
  String formatCount(int count) => '<$count>';
}

class _Strings extends LocalizationsDelegate<MzTableLocalizations> {
  const _Strings();

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<MzTableLocalizations> load(Locale locale) =>
      SynchronousFuture(const _Bracketed());

  @override
  bool shouldReload(_Strings old) => false;
}

// --- Helpers from mz_row_reordering_reorder_test.dart ---
const _count = 6;

String _name(int i) => 'row $i';

final _columns = <MzColumnNode>[
  MzColumn(
    id: 'grip',
    width: const MzColumnWidth.fixed(40),
    cellBuilder: (_, cell) => MzRowDragHandle(child: Text('grip ${cell.row}')),
  ),
  MzColumn(
    id: 'name',
    width: const MzColumnWidth.fixed(200),
    cellBuilder: (_, cell) => Text(_name(cell.row)),
  ),
];

/// The End's (from, to) of a move.
ValueChanged<MzRowReorderEvent> _onMoved(void Function(int, int) moved) =>
    (event) {
      if (event case MzRowReorderEnd(:final from, :final to, move: _?)) {
        moved(from, to);
      }
    };

Widget _app(Widget table, {double height = 600}) => MaterialApp(
  home: Material(
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 300,
        height: height,
        child: MzTableTheme.merge(
          data: const MzTableThemeData(dataRowHeight: 40),
          child: table,
        ),
      ),
    ),
  ),
);

Future<void> _m1Pump(
  WidgetTester tester,
  List<(int, int)> moves, {
  MzRowPickup? pickup,
  bool rangeSelection = false,
  ValueChanged<int>? onRowTap,
}) => tester.pumpWidget(
  _app(
    MzTable.builder(
      rowCount: _count,
      rowKey: (i) => i,
      columns: _columns,
      // The app does not move the rows: a row's index is its id.
      rowReordering: MzRowReordering(
        pickup: pickup,
        onReorder: _onMoved((from, to) => moves.add((from, to))),
      ),
      selection: rangeSelection
          ? const MzTableSelection.cells(columns: true)
          : null,
      gestures: MzTableGestures(
        onRowTap: onRowTap == null
            ? null
            : (d) {
                onRowTap(d.index);
                return .forwarded;
              },
      ),
    ),
  ),
);

/// Drags with a mouse from [start] down by 130 px, without waiting for a
/// long press.
Future<void> _mouseDrag(WidgetTester tester, Offset start) async {
  final gesture = await tester.startGesture(
    start,
    kind: PointerDeviceKind.mouse,
  );
  await tester.pump();
  for (var i = 0; i < 10; i++) {
    await gesture.moveBy(const Offset(0, 13));
    await tester.pump(const Duration(milliseconds: 16));
  }
  await gesture.up();
  await tester.pumpAndSettle();
}

/// Runs [body] as on macOS.
Future<void> _m1OnDesktop(Future<void> Function() body) async {
  debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
  try {
    await body();
  } finally {
    debugDefaultTargetPlatformOverride = null;
  }
}

void _reorderOffTests() {
  // The app moves the rows in its End. With the delegate's indexOfRowKey
  // the list finds each row by key; without it, the list checks the key
  // each row builds at its old index, in the row's own context (mz_slivers
  // MzDragCopy: never the drag copy's, which the drop leaves inactive).
  for (final lookup in [true, false]) {
    testWidgets('column reorder turned off during a row drag'
        '${lookup ? '' : ' (no key lookup)'}', (tester) async {
      await _m1OnDesktop(() async {
        var rows = List.generate(300, (i) => i);
        final moves = <(int, int)>[];
        var reorderOn = true;
        late StateSetter setOuter;
        Future<void> pump({required bool reorder}) async {
          reorderOn = reorder;
          setOuter(() {});
          await tester.pump();
        }

        await tester.pumpWidget(
          StatefulBuilder(
            builder: (context, setState) {
              setOuter = setState;
              return _app(
                height: 400,
                MzTable(
                  columns: [
                    MzColumn(
                      id: 'grip',
                      width: const MzColumnWidth.fixed(40),
                      text: (i) => 'grip ${rows[i]}',
                    ),
                    MzColumn(
                      id: 'name',
                      width: const MzColumnWidth.fixed(200),
                      cellBuilder: (_, cell) => Text(_name(rows[cell.row])),
                    ),
                  ],
                  // Rows reused by revision keep the widgets built before
                  // the flip.
                  delegate: MzTableBuilderDelegate(
                    rowCount: rows.length,
                    rowKey: (i) => rows[i],
                    indexOfRowKey: lookup
                        ? (key) => rows.indexOf(key as int)
                        : null,
                  ),
                  columnReordering: reorderOn
                      ? MzColumnReordering(onReorder: (_) {})
                      : null,
                  rowReordering: MzRowReordering(
                    onReorder: (event) {
                      if (event case MzRowReorderEnd(
                        :final from,
                        :final to,
                        move: _?,
                      )) {
                        moves.add((rows[from], to));
                        setState(() => rows = event.applyTo(rows));
                      }
                    },
                  ),
                ),
              );
            },
          ),
        );
        final start = tester.getCenter(find.text('row 2'));
        final gesture = await tester.startGesture(
          start,
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        for (var i = 0; i < 8; i++) {
          await gesture.moveBy(const Offset(0, 40));
          await tester.pump(const Duration(milliseconds: 16));
        }
        await pump(reorder: false);
        for (var i = 0; i < 8; i++) {
          await gesture.moveBy(const Offset(0, 40));
          await tester.pump(const Duration(milliseconds: 16));
        }
        await gesture.up();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(moves, hasLength(1));
        // And on again: the columns reorder as before.
        await pump(reorder: true);
        expect(tester.takeException(), isNull);
      });
    });
  }

  testWidgets('rows reused by revision follow column reorder on and off', (
    tester,
  ) async {
    await _m1OnDesktop(() async {
      Widget host({required bool reorder}) => _app(
        height: 400,
        MzTable(
          delegate: MzTableBuilderDelegate(rowCount: 20, rowKey: (i) => i),
          columns: [
            for (final id in ['a', 'b'])
              MzColumn(
                id: id,
                width: const MzColumnWidth.fixed(100),
                text: (i) => '$id$i',
              ),
          ],
          columnReordering: reorder
              ? MzColumnReordering(onReorder: (_) {})
              : null,
        ),
      );
      // The rows read the slide from the plan they share: no row widget
      // holds it.
      MzColumnPlan plan() => MzSliverTable.planOf(tester.element(dataRow(0)));
      await tester.pumpWidget(host(reorder: false));
      expect(plan().slide, isNull);
      await tester.pumpWidget(host(reorder: true));
      // A header drag: every kept row slides with the dragged column.
      final g = await tester.startGesture(
        const Offset(50, 20),
        kind: PointerDeviceKind.mouse,
      );
      await g.moveBy(const Offset(80, 0));
      await tester.pump();
      expect(plan().slide, isNotNull);
      await g.up();
      await tester.pumpAndSettle();
      await tester.pumpWidget(host(reorder: false));
      // Off again: no cell is offset.
      expect(plan().slideOf('a'), 0);
      expect(plan().slideOf('b'), 0);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets(
    'keyboard row reorder skips leading/trailing pinned rows, handles '
    'multi-selected contiguous rows, dragged blendMode, and callingAction',
    (tester) async {
      final ctrl = MzTableController();
      addTearDown(ctrl.dispose);
      final events = <MzRowReorderEvent>[];
      var fallbackCalls = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 400,
              height: 300,
              child: Actions(
                actions: {
                  MzMoveRowIntent: CallbackAction<MzMoveRowIntent>(
                    onInvoke: (_) {
                      fallbackCalls++;
                      return null;
                    },
                  ),
                },
                child: MzTableTheme(
                  data: const MzTableThemeData(
                    rowDecoration: WidgetStateProperty.fromMap({
                      WidgetState.dragged: MzRowDecoration(
                        color: Color(0x330000FF),
                        blendMode: BlendMode.srcOver,
                      ),
                    }),
                  ),
                  child: MzTable.builder(
                    controller: ctrl,
                    autofocus: true,
                    rowCount: 8,
                    rowKey: (i) => i,
                    indexOfRowKey: (k) => k as int,
                    itemExtent: 32,
                    pinning: const MzTablePinning(
                      leadingRowCount: 1,
                      trailingRowCount: 1,
                    ),
                    navigation: const MzTableNavigation.cells(),
                    selection: MzTableSelection.rows(
                      selected: const MzSelectedRows({2, 4}),
                      onChanged: (_) {},
                    ),
                    rowReordering: MzRowReordering(
                      pickup: MzRowPickup.drag,
                      onReorder: events.add,
                    ),
                    editing: MzTableEditing(onEdit: (_) {}),
                    columns: [
                      MzColumn(
                        id: 'a',
                        width: const MzColumnWidth.fixed(120),
                        text: (i) => 'r$i',
                        editor: (c, cell, d) =>
                            MzCellTextEditor(cell: cell, draft: d),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      // Alt+Down on non-contiguous selected rows {2, 4} from row 2 skips
      // moved row 4 (after++ line 1011); Alt+Up from row 4 skips moved row 2
      // (before-- line 1008).
      ctrl.cursor.value = const MzCellPosition(row: 2, rowKey: 2, column: 'a');
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pump();
      ctrl.cursor.value = const MzCellPosition(row: 4, rowKey: 4, column: 'a');
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pump();
      expect(events.whereType<MzRowReorderEnd>(), hasLength(2));

      // Alt+Down on last body row (row 6, cannot move into trailing pin 7)
      // falls through to callingAction (opens the cell editor).
      ctrl.cursor.value = const MzCellPosition(row: 6, rowKey: 6, column: 'a');
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pump();
      expect(find.byType(MzCellTextEditor), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(fallbackCalls, 0);

      // Drag row 2 to exercise draggedDecoration.blendMode in proxy decorator.
      final g = await tester.startGesture(
        tester.getCenter(dataRow(2)),
        kind: PointerDeviceKind.mouse,
      );
      await g.moveBy(const Offset(0, 45));
      await tester.pump();
      await g.up();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );
}
