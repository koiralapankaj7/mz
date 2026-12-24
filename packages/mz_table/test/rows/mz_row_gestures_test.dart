import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/rows/mz_table_row_shape.dart'
    show RenderMzRowShape;
import 'package:mz_table/src/rows/raw_mz_table_row.dart';

import '../support/perf_harness.dart';
import '../support/table_harness.dart';

void main() {
  group('mz row gestures', () {
    _hoverCost();

    testWidgets('a single tap reports the row and the cell at once', (
      tester,
    ) async {
      final taps = <MzRowTapDetails>[];
      final cells = <MzRowTapDetails>[];
      await pumpApp(
        tester,
        Align(
          alignment: Alignment.topLeft,
          child: _table(
            MzTableGestures(
              onRowTap: (d) {
                taps.add(d);
                return .forwarded;
              },
              onCellTap: (d) {
                cells.add(d);
                return .forwarded;
              },
            ),
          ),
        ),
      );
      await tester.tapAt(_at(tester, 2));
      // No pump: the tap acted in the same frame (no double-tap delay).
      expect(taps, hasLength(1));
      final tap = taps.single;
      expect(tap.index, 2);
      expect(tap.rowKey, 'k2');
      expect(tap.column, 'a');
      expect(tap.count, 1);
      expect(tap.kind, PointerDeviceKind.touch);
      expect(
        tap.cell,
        const MzTableVicinity(row: 2, column: 'a', rowKey: 'k2'),
      );
      expect(cells.single, tap);
      expect(
        MzRowTapDetails(
          index: tap.index,
          rowKey: tap.rowKey,
          column: tap.column,
          globalPosition: tap.globalPosition,
          localPosition: tap.localPosition,
          kind: tap.kind,
          count: tap.count,
        ),
        tap,
      );
      expect(
        MzRowTapDetails(
          index: tap.index + 1,
          rowKey: tap.rowKey,
          column: tap.column,
          globalPosition: tap.globalPosition,
          localPosition: tap.localPosition,
          kind: tap.kind,
          count: tap.count,
        ),
        isNot(tap),
      );
      await tester.pump(kDoubleTapTimeout);
    });

    testWidgets("a row style's padding moves the cells a tap reports", (
      tester,
    ) async {
      final taps = <MzRowTapDetails>[];
      await pumpApp(
        tester,
        Align(
          alignment: Alignment.topLeft,
          child: _table(
            MzTableGestures(
              onRowTap: (d) {
                taps.add(d);
                return .forwarded;
              },
            ),
            style: MzTableStyle(
              row: (_) => const MzRowStyle(padding: EdgeInsets.only(left: 60)),
            ),
          ),
        ),
      );
      // The row sits 60 in: x 60 of the row is in 'a' (100 wide), x 110
      // past it, whatever the shape around the row reads.
      final row = rowsOf(
        tester,
        role: MzTableRowRole.data,
      ).firstWhere((r) => r.index == 1);
      final top = row.localToGlobal(Offset.zero).dy;
      await tester.tapAt(
        Offset(row.localToGlobal(Offset.zero).dx + 60, top + 5),
      );
      expect(taps.single.column, 'a');
      await tester.pump(kDoubleTapTimeout);
      taps.clear();
      await tester.tapAt(
        Offset(row.localToGlobal(Offset.zero).dx + 110, top + 5),
      );
      expect(taps.single.column, isNull);
      await tester.pump(kDoubleTapTimeout);
    });

    testWidgets('a tap past the cells has no column and no cell tap', (
      tester,
    ) async {
      final taps = <MzRowTapDetails>[];
      final cells = <MzRowTapDetails>[];
      await pumpApp(
        tester,
        Align(
          alignment: Alignment.topLeft,
          child: _table(
            MzTableGestures(
              onRowTap: (d) {
                taps.add(d);
                return .forwarded;
              },
              onCellTap: (d) {
                cells.add(d);
                return .forwarded;
              },
            ),
          ),
        ),
      );
      await tester.tapAt(_at(tester, 1, dx: 300));
      expect(taps.single.column, isNull);
      expect(taps.single.cell, isNull);
      expect(cells, isEmpty);
      await tester.pump(kDoubleTapTimeout);
    });

    testWidgets('the second tap of a double tap counts 2', (tester) async {
      final taps = <int>[];
      final doubles = <MzRowTapDetails>[];
      await pumpApp(
        tester,
        Align(
          alignment: Alignment.topLeft,
          child: _table(
            MzTableGestures(
              onRowTap: (d) {
                taps.add(d.count);
                return .forwarded;
              },
              onRowDoubleTap: (d) {
                doubles.add(d);
                return .forwarded;
              },
            ),
          ),
        ),
      );
      await tester.tapAt(_at(tester, 3));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(_at(tester, 3));
      expect(taps, [1, 2]);
      expect(doubles.single.index, 3);
      expect(doubles.single.count, 2);
      await tester.pump(kDoubleTapTimeout);
    });

    testWidgets('a right click is a secondary tap, not a tap', (tester) async {
      final taps = <MzRowTapDetails>[];
      final secondary = <MzRowTapDetails>[];
      await pumpApp(
        tester,
        Align(
          alignment: Alignment.topLeft,
          child: _table(
            MzTableGestures(
              onRowTap: (d) {
                taps.add(d);
                return .forwarded;
              },
              onRowSecondaryTap: (d) {
                secondary.add(d);
                return .forwarded;
              },
            ),
          ),
        ),
      );
      await tester.tapAt(
        _at(tester, 4),
        buttons: kSecondaryButton,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      expect(taps, isEmpty);
      expect(secondary.single.index, 4);
      expect(secondary.single.kind, PointerDeviceKind.mouse);
      expect(secondary.single.column, 'a');
    });

    testWidgets('a long press reports the row', (tester) async {
      final presses = <MzRowTapDetails>[];
      await pumpApp(
        tester,
        Align(
          alignment: Alignment.topLeft,
          child: _table(
            MzTableGestures(
              onRowLongPress: (d) {
                presses.add(d);
                return .forwarded;
              },
            ),
          ),
        ),
      );
      await tester.longPressAt(_at(tester, 1));
      await tester.pump();
      expect(presses.single.index, 1);
      expect(presses.single.column, 'a');
    });

    testWidgets('a long press opens the context menu for a touch only, and '
        'reports the row for any pointer', (tester) async {
      // Legacy's MzTableContextMenu.rowLongPress: a mouse has its secondary
      // click; onRowLongPress hears every kind.
      final presses = <MzRowTapDetails>[];
      final menus = <int?>[];
      await pumpApp(
        tester,
        Align(
          alignment: Alignment.topLeft,
          child: _table(
            MzTableGestures(
              onRowLongPress: (d) {
                presses.add(d);
                return .forwarded;
              },
            ),
            contextMenuBuilder: (context, details) {
              menus.add(details.index);
              return const SizedBox(width: 10, height: 10);
            },
          ),
        ),
      );
      final mouse = await tester.startGesture(
        _at(tester, 1),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 10));
      await mouse.up();
      await tester.pumpAndSettle();
      expect(presses.single.index, 1);
      expect(presses.single.kind, PointerDeviceKind.mouse);
      expect(menus, isEmpty);

      await tester.longPressAt(_at(tester, 2));
      await tester.pumpAndSettle();
      expect(presses.last.index, 2);
      expect(presses.last.kind, PointerDeviceKind.touch);
      expect(menus, [2]);
    });

    testWidgets('a row shows its pressed look while a pointer is down on it, '
        'until it goes up or is cancelled', (tester) async {
      const pressed = Color(0xff00aa00);
      await pumpApp(
        tester,
        Align(
          alignment: Alignment.topLeft,
          child: _table(
            MzTableGestures(onRowTap: (_) => .forwarded),
            style: MzTableStyle(
              row: (_) => MzRowStyle(
                overlay: WidgetStateProperty.resolveWith(
                  (states) => states.contains(WidgetState.pressed)
                      ? const MzRowDecoration(color: pressed)
                      : null,
                ),
              ),
            ),
          ),
        ),
      );
      RenderMzTableRow row(int index) => rowsOf(
        tester,
        role: MzTableRowRole.data,
      ).firstWhere((row) => row.index == index);
      final looksPressed = paints..rect(color: pressed);
      expect(row(1), isNot(looksPressed));

      // Screen state the row paints: a press builds and lays out no row.
      late TestGesture press;
      final down = await measureFrame(tester, () async {
        press = await tester.startGesture(_at(tester, 1));
      }, rows: tableRows);
      expect(down.rowBuilds, 0);
      expect(down.rowLayouts, 0);
      expect(row(1), looksPressed);
      expect(row(2), isNot(looksPressed));
      await press.up();
      await tester.pump(kDoubleTapTimeout);
      expect(row(1), isNot(looksPressed));

      final cancelled = await tester.startGesture(_at(tester, 3));
      await tester.pump();
      expect(row(3), looksPressed);
      await cancelled.cancel();
      await tester.pump();
      expect(row(3), isNot(looksPressed));
    });

    testWidgets('hover reports the cell, and null when the mouse leaves', (
      tester,
    ) async {
      final hovers = <MzTableVicinity?>[];
      await pumpApp(
        tester,
        Align(
          alignment: Alignment.topLeft,
          child: _table(MzTableGestures(onCellHover: hovers.add)),
        ),
      );
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: const Offset(700, 500));
      await mouse.moveTo(_at(tester, 2));
      await tester.pump();
      await mouse.moveTo(_at(tester, 2, dx: 60));
      await tester.pump();
      await mouse.moveTo(_at(tester, 3));
      await tester.pump();
      await mouse.moveTo(const Offset(700, 500));
      await tester.pump();
      // As the legacy rows: a row's exit may report null before the next
      // row's cell.
      expect(hovers.whereType<MzTableVicinity>(), const [
        MzTableVicinity(row: 2, column: 'a', rowKey: 'k2'),
        MzTableVicinity(row: 3, column: 'a', rowKey: 'k3'),
      ]);
      expect(hovers.last, isNull);
    });

    // The legacy test/legacy/core/mz_table_row_builder_overrides_test.dart.
    testWidgets('a row reports the column under the mouse', (tester) async {
      final hovered = <Object?>[];
      await pumpApp(
        tester,
        Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 400,
            height: 400,
            child: MzTable.builder(
              rowCount: 1,
              rowKey: (i) => i,
              itemExtent: 40,
              columns: [
                for (final id in ['a', 'b', 'c'])
                  MzColumn(
                    id: id,
                    width: const MzColumnWidth.fixed(100),
                    text: (i) => '$id$i',
                  ),
              ],
              gestures: MzTableGestures(
                onCellHover: (cell) => hovered.add(cell?.column),
              ),
            ),
          ),
        ),
      );
      final origin = tester.getTopLeft(dataRow(0));
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: origin + const Offset(20, 10));
      await tester.pump();
      await mouse.moveTo(origin + const Offset(150, 10));
      await tester.pump();
      await mouse.moveTo(origin + const Offset(150, 300));
      await tester.pump();
      expect(hovered, ['a', 'b', null]);
    });

    testWidgets('turning gestures on or off keeps the cells State', (
      tester,
    ) async {
      final mounts = <int>[];
      Widget cell(int row) => _Mounted(row: row, mounts: mounts);
      await pumpApp(tester, _table(null, cell: cell));
      final first = mounts.length;
      expect(first, greaterThan(0));
      await pumpApp(
        tester,
        _table(MzTableGestures(onRowTap: (_) => .forwarded), cell: cell),
      );
      await pumpApp(
        tester,
        _table(
          MzTableGestures(
            onRowTap: (_) => .forwarded,
            onRowLongPress: (_) => .forwarded,
          ),
          cell: cell,
        ),
      );
      await pumpApp(tester, _table(null, cell: cell));
      expect(mounts, hasLength(first));
    });

    testWidgets('new closures for the same callbacks build no row', (
      tester,
    ) async {
      final taps = <int>[];
      await pumpApp(
        tester,
        _table(
          MzTableGestures(
            onRowTap: (d) {
              taps.add(d.index);
              return .forwarded;
            },
          ),
        ),
      );
      final before = find.byType(RawMzTableRow).evaluate().toList();
      await pumpApp(
        tester,
        _table(
          MzTableGestures(
            onRowTap: (d) {
              taps.add(d.index + 100);
              return .forwarded;
            },
          ),
        ),
      );
      final after = find.byType(RawMzTableRow).evaluate().toList();
      expect(after, before);
      // The callback read is the new one.
      await tester.tapAt(_at(tester, 1));
      expect(taps, [101]);
      await tester.pump(kDoubleTapTimeout);
    });
  });

  group('callbacks', () {
    testWidgets('cell taps resolve columns in RTL', (tester) async {
      final taps = <(int, Object?)>[];
      await pumpApp(
        tester,
        Directionality(
          textDirection: TextDirection.rtl,
          child: _m1Table(
            gestures: MzTableGestures(
              onCellTap: (d) {
                taps.add((d.index, d.column));
                return .forwarded;
              },
            ),
          ),
        ),
      );
      final row = tester.getRect(dataRow(2));
      // The first column is at the right edge.
      await tester.tapAt(Offset(row.right - 50, row.center.dy));
      await tester.pump(kDoubleTapTimeout);
      await tester.tapAt(Offset(row.right - 150, row.center.dy));
      await tester.pump(kDoubleTapTimeout);
      expect(taps, [(2, 'a'), (2, 'b')]);
    });

    testWidgets('cell taps follow the sideways scroll', (tester) async {
      final taps = <Object?>[];
      final horizontal = ScrollController();
      addTearDown(horizontal.dispose);
      await pumpApp(
        tester,
        _m1Table(
          horizontal: horizontal,
          gestures: MzTableGestures(
            onCellTap: (d) {
              taps.add(d.column);
              return .forwarded;
            },
          ),
        ),
      );
      horizontal.jumpTo(250);
      await tester.pump();
      final row = tester.getRect(dataRow(1));
      // 250 scrolled: the view's x 10 is column c, its x 60 column d.
      await tester.tapAt(Offset(row.left + 40, row.center.dy));
      await tester.pump(kDoubleTapTimeout);
      await tester.tapAt(Offset(row.left + 60, row.center.dy));
      await tester.pump(kDoubleTapTimeout);
      expect(taps, ['c', 'd']);
    });

    testWidgets('the sliver form takes the same callbacks', (tester) async {
      final log = <String>[];
      await pumpApp(
        tester,
        CustomScrollView(
          slivers: [
            const SliverToBoxAdapter(child: SizedBox(height: 40)),
            MzSliverTable.builder(
              rowCount: 10,
              rowKey: (i) => i,
              itemExtent: 30,
              columns: _columns,
              gestures: MzTableGestures(
                onRowTap: (d) {
                  log.add('tap ${d.index}');
                  return .forwarded;
                },
                onCellTap: (d) {
                  log.add('cell ${d.index} ${d.column}');
                  return .forwarded;
                },
              ),
            ),
          ],
        ),
      );
      await tester.tapAt(_cell(tester, 3, 'b'));
      await tester.pump(kDoubleTapTimeout);
      expect(log, ['cell 3 b', 'tap 3']);
    });

    group('context menu', () {
      MzTableContextMenuBuilder menu(List<MzTableContextMenuDetails> opened) =>
          (context, details) {
            opened.add(details);
            return Material(
              child: TextButton(
                onPressed: details.hide,
                child: const Text('Hide'),
              ),
            );
          };

      testWidgets('a right click opens it at the pointer, on the cell', (
        tester,
      ) async {
        final opened = <MzTableContextMenuDetails>[];
        await pumpApp(tester, _m1Table(menu: menu(opened)));
        final at = _cell(tester, 3, 'b');
        await tester.tapAt(at, buttons: kSecondaryButton);
        await tester.pumpAndSettle();
        expect(find.text('Hide'), findsOneWidget);
        final details = opened.last;
        expect(details.anchor, at);
        expect(details.index, 3);
        expect(details.rowKey, 3);
        expect(details.cell?.row, 3);
        expect(details.cell?.column, 'b');
        await tester.tap(find.text('Hide'));
        await tester.pumpAndSettle();
        expect(find.text('Hide'), findsNothing);
      });

      testWidgets('onRowSecondaryTap and onRowLongPress hear of the gesture '
          'first; the menu opens after', (tester) async {
        final heard = <String>[];
        await pumpApp(
          tester,
          _m1Table(
            menu: (context, details) {
              heard.add('menu ${details.index}');
              return const SizedBox();
            },
            gestures: MzTableGestures(
              onRowSecondaryTap: (d) {
                heard.add('secondary ${d.index}');
                return .forwarded;
              },
              onRowLongPress: (d) {
                heard.add('long ${d.index}');
                return .forwarded;
              },
            ),
          ),
        );
        await tester.tapAt(_cell(tester, 3, 'b'), buttons: kSecondaryButton);
        await tester.pumpAndSettle();
        expect(heard.first, 'secondary 3');
        expect(heard.skip(1).toSet(), {'menu 3'});
        // Closed by a tap outside.
        await tester.tapAt(const Offset(390, 590));
        await tester.pumpAndSettle();
        heard.clear();
        await tester.longPressAt(_cell(tester, 2, 'a'));
        await tester.pumpAndSettle();
        expect(heard.first, 'long 2');
        expect(heard.skip(1).toSet(), {'menu 2'});
      });

      testWidgets('a long press opens it on touch only', (tester) async {
        final opened = <MzTableContextMenuDetails>[];
        await pumpApp(tester, _m1Table(menu: menu(opened)));
        await tester.longPressAt(
          _cell(tester, 2, 'a'),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pumpAndSettle();
        expect(opened, isEmpty);
        await tester.longPressAt(_cell(tester, 2, 'a'));
        await tester.pumpAndSettle();
        expect(opened.last.index, 2);
      });

      group('the menu key', () {
        Future<void> shiftF10(WidgetTester tester) async {
          await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
          await tester.sendKeyEvent(LogicalKeyboardKey.f10);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        }

        /// The menu's top left: a menu placed at its anchor.
        MzTableContextMenuBuilder placed(
          List<MzTableContextMenuDetails> opened,
        ) => (context, details) {
          opened.add(details);
          return Stack(
            children: [
              Positioned(
                left: details.anchor.dx,
                top: details.anchor.dy,
                child: TextButton(
                  onPressed: details.hide,
                  child: const Text('Hide'),
                ),
              ),
            ],
          );
        };

        for (final rows in [false, true]) {
          final mode = rows ? 'row focus' : 'cell focus';
          testWidgets('$mode: on a row scrolled away Shift+F10 scrolls it in '
              'and opens the menu where it lands, in the key frame', (
            tester,
          ) async {
            final opened = <MzTableContextMenuDetails>[];
            await pumpApp(
              tester,
              _m1Table(
                menu: placed(opened),
                rowCount: 100,
                navigation: rows
                    ? const MzTableNavigation.rows()
                    : const MzTableNavigation.cells(),
              ),
            );
            await tester.tapAt(_cell(tester, 1, 'b'));
            await tester.pumpAndSettle();
            await tester.drag(dataRow(5), const Offset(0, -1200));
            await tester.pumpAndSettle();
            expect(dataRow(1), findsNothing, reason: 'scrolled away');
            await shiftF10(tester);
            await tester.pump();
            final at = rows
                ? tester.getRect(dataRow(1)).center
                : _cell(tester, 1, 'b');
            expect(opened.last.index, 1);
            expect(opened.last.anchor, at);
            expect(tester.getTopLeft(find.byType(TextButton)), at);
            await tester.tap(find.text('Hide'));
            await tester.pumpAndSettle();
            expect(find.text('Hide'), findsNothing);
          });
        }

        group('calls onRowSecondaryTap', () {
          Widget keyTable(List<MzRowTapDetails> taps, {bool rows = true}) =>
              _m1Table(
                rowCount: 100,
                navigation: rows
                    ? const MzTableNavigation.rows()
                    : const MzTableNavigation.cells(),
                gestures: MzTableGestures(
                  onRowSecondaryTap: (d) {
                    taps.add(d);
                    return .forwarded;
                  },
                ),
              );

          testWidgets('with no context menu, at the start of the focused '
              "row (row focus) or cell, and no pointer's kind", (tester) async {
            final taps = <MzRowTapDetails>[];
            await pumpApp(tester, keyTable(taps));
            await tester.tapAt(_cell(tester, 2, 'b'));
            await tester.pumpAndSettle();
            taps.clear();
            await shiftF10(tester);
            final row = tester.getRect(dataRow(2));
            final tap = taps.single;
            expect(tap.index, 2);
            expect(tap.rowKey, 2);
            expect(tap.kind, isNull);
            expect(tap.globalPosition, Offset(row.left + 8, row.center.dy));
            expect(tap.localPosition, Offset(8, row.height / 2));

            await pumpApp(tester, keyTable(taps, rows: false));
            await tester.tapAt(_cell(tester, 3, 'b'));
            await tester.pumpAndSettle();
            taps.clear();
            await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
            final cell = cellRect(tester, dataRow(3), 'b')!;
            expect(taps.single.index, 3);
            expect(taps.single.column, 'b');
            expect(taps.single.kind, isNull);
            expect(
              taps.single.globalPosition,
              Offset(cell.left + 8, cell.center.dy),
            );
          });

          testWidgets('for a row scrolled away, at the key, at the '
              "table's top-start corner", (tester) async {
            final taps = <MzRowTapDetails>[];
            await pumpApp(tester, keyTable(taps));
            await tester.tapAt(_cell(tester, 1, 'a'));
            await tester.pumpAndSettle();
            await tester.drag(dataRow(5), const Offset(0, -1200));
            await tester.pumpAndSettle();
            taps.clear();
            await shiftF10(tester);
            expect(taps.single.index, 1);
            expect(
              taps.single.globalPosition,
              tester.getTopLeft(find.byType(MzTable)),
            );
            await tester.pump();
            expect(dataRow(1), findsOneWidget, reason: 'scrolled in');
          });
        });
      });

      testWidgets('the menu closes with the table', (tester) async {
        final opened = <MzTableContextMenuDetails>[];
        await pumpApp(tester, _m1Table(menu: menu(opened)));
        await tester.tapAt(_cell(tester, 3, 'b'), buttons: kSecondaryButton);
        await tester.pumpAndSettle();
        expect(find.text('Hide'), findsOneWidget);
        await pumpApp(tester, const SizedBox());
        await tester.pumpAndSettle();
        expect(find.text('Hide'), findsNothing);
        expect(tester.takeException(), isNull);
      });
    });

    testWidgets('a cell tap survives a rebuild while it is in the arena', (
      tester,
    ) async {
      final taps = <Object?>[];
      late StateSetter rebuild;
      await pumpApp(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            return _m1Table(
              // New closures with every build.
              gestures: MzTableGestures(
                onCellTap: (d) {
                  taps.add(d.column);
                  return .forwarded;
                },
              ),
            );
          },
        ),
      );
      final g = await tester.startGesture(_cell(tester, 1, 'a'));
      rebuild(() {});
      await tester.pump();
      await g.up();
      await tester.pump(kDoubleTapTimeout);
      expect(taps, ['a']);
    });

    testWidgets('a long press on a painted cell does not also tap it', (
      tester,
    ) async {
      final log = <String>[];
      await pumpApp(
        tester,
        _m1Table(
          gestures: MzTableGestures(
            onCellTap: (d) {
              log.add('tap');
              return .forwarded;
            },
            onRowTap: (d) {
              log.add('row tap');
              return .forwarded;
            },
            onRowLongPress: (d) {
              log.add('long');
              return .forwarded;
            },
          ),
        ),
      );
      await tester.longPressAt(_cell(tester, 1, 'a'));
      await tester.pump(kDoubleTapTimeout);
      expect(log, ['long']);
    });

    testWidgets('a direction change re-aligns a directional widget cell', (
      tester,
    ) async {
      Widget app(TextDirection direction) => Directionality(
        textDirection: direction,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 100,
            height: 200,
            child: MzTable.builder(
              rowCount: 2,
              itemExtent: 40,
              columns: [
                MzColumn(
                  id: 'a',
                  width: const MzColumnWidth.fixed(100),
                  cellStyle: const MzCellStyle(
                    alignment: AlignmentDirectional.centerStart,
                    padding: EdgeInsets.zero,
                  ),
                  cellBuilder: (context, cell) => SizedBox(
                    key: ValueKey('x${cell.row}'),
                    width: 20,
                    height: 20,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      double x() => tester.getTopLeft(find.byKey(const ValueKey('x0'))).dx;
      await pumpApp(tester, app(TextDirection.rtl));
      final fresh = x();
      await pumpApp(tester, app(TextDirection.ltr));
      final start = x();
      await pumpApp(tester, app(TextDirection.rtl));
      expect(x(), fresh);
      expect(fresh, start + 80);
      await pumpApp(tester, app(TextDirection.ltr));
      expect(x(), start);
    });
  });

  group('cells', () {
    testWidgets('a display-only table gives its rows no recognizer', (
      tester,
    ) async {
      await pumpApp(tester, _m2Table(null));
      await tester.tapAt(_m2Cell(tester, 1));
      await tester.pump(kDoubleTapTimeout);
      expect(_recognizers(tester), isEmpty);
      // With a tap, a recognizer comes.
      await pumpApp(
        tester,
        _m2Table(MzTableGestures(onCellTap: (_) => .forwarded)),
      );
      await tester.tapAt(_m2Cell(tester, 1));
      await tester.pump(kDoubleTapTimeout);
      expect(_recognizers(tester), isNotEmpty);
    });

    testWidgets('gestures run while the row is enabled, and not when it is '
        'disabled', (tester) async {
      final calls = <String>[];
      Widget table({bool disabled = false}) => _m2Table(
        MzTableGestures(
          onCellTap: (_) {
            calls.add('tap');
            return .forwarded;
          },
          onRowLongPress: (_) {
            calls.add('long');
            return .forwarded;
          },
          onRowSecondaryTap: (_) {
            calls.add('secondary');
            return .forwarded;
          },
        ),
        disabled: disabled,
      );
      await pumpApp(tester, table());
      await tester.tapAt(_m2Cell(tester, 1));
      await tester.pump(kDoubleTapTimeout);
      await tester.longPressAt(_m2Cell(tester, 1));
      await tester.pump(kDoubleTapTimeout);
      await tester.tapAt(
        _m2Cell(tester, 1),
        buttons: kSecondaryButton,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump(kDoubleTapTimeout);
      expect(calls, ['tap', 'long', 'secondary']);
      calls.clear();
      await pumpApp(tester, table(disabled: true));
      await tester.tapAt(_m2Cell(tester, 1));
      await tester.pump(kDoubleTapTimeout);
      await tester.longPressAt(_m2Cell(tester, 1));
      await tester.pump(kDoubleTapTimeout);
      expect(calls, isEmpty);
    });

    testWidgets('a double tap reaches onRowDoubleTap', (tester) async {
      var doubles = 0;
      await pumpApp(
        tester,
        _m2Table(
          MzTableGestures(
            onRowDoubleTap: (_) {
              doubles++;
              return .forwarded;
            },
          ),
        ),
      );
      await tester.tapAt(_m2Cell(tester, 1));
      await tester.pump(kDoubleTapMinTime);
      await tester.tapAt(_m2Cell(tester, 1));
      await tester.pumpAndSettle();
      expect(doubles, 1);
    });
  });

  group('cost', () {
    final budget = _visibleRows * 16;

    for (final sliver in [false, true]) {
      testWidgets('a click moving the selection (sliver $sliver) reads '
          'O(visible) rows', (tester) async {
        final calls = DelegateCalls();
        var selected = MzSelectedRows.none;
        Widget table(HostState host) {
          final rows = _CountedRows(calls);
          final selection = MzTableSelection.rows(
            selected: selected,
            onChanged: (change) =>
                host.update(() => selected = change.applyTo(selected)),
          );
          return sliver
              ? CustomScrollView(
                  slivers: [
                    MzSliverTable(
                      delegate: rows,
                      columns: _m3Columns,
                      itemExtent: rowH,
                      selection: selection,
                    ),
                  ],
                )
              : MzTable(
                  delegate: rows,
                  columns: _m3Columns,
                  itemExtent: rowH,
                  selection: selection,
                );
        }

        await pumpApp(
          tester,
          Host(builder: (context, host) => table(host)),
          size: viewSize,
        );
        await tester.pump();
        await tester.tapAt(const Offset(300, 135));
        await tester.pump(const Duration(milliseconds: 500));
        calls.reset();
        await measureFrame(
          tester,
          () => tester.tapAt(const Offset(300, 255)),
          rows: tableRows,
        );
        await tester.pump(const Duration(milliseconds: 500));
        final moved = selected.keys.length;
        await unmount(tester);
        expect(moved, 1);
        expect(calls.total, lessThan(budget), reason: '$calls');
      });
    }
  });

  group('hover', () {
    for (final hovered in [false, true]) {
      testWidgets(
        'a cell style cursor${hovered ? ' for the hovered state' : ''} '
        'follows the cell under the pointer without a frame',
        (tester) async {
          MzCellStyle style(MouseCursor cursor) => hovered
              ? MzCellStyle(
                  cursor: WidgetStateProperty.fromMap({
                    WidgetState.hovered: cursor,
                  }),
                )
              : MzCellStyle.from(cursor: cursor);
          await pumpTable(
            tester,
            MzTable.builder(
              rowCount: 3,
              columns: [
                for (final (id, cursor) in [
                  ('a', SystemMouseCursors.click),
                  ('b', SystemMouseCursors.text),
                ])
                  MzColumn(
                    id: id,
                    width: const MzColumnWidth.fixed(100),
                    cellStyle: style(cursor),
                    text: (i) => '$id$i',
                  ),
              ],
            ),
          );
          final mouse = await tester.createGesture(
            kind: PointerDeviceKind.mouse,
            pointer: 1,
          );
          addTearDown(mouse.removePointer);
          await mouse.addPointer(location: const Offset(590, 390));
          await tester.pump();
          await mouse.moveTo(_m4Cell(tester, 0, 'a'));
          expect(_cursor(), SystemMouseCursors.click);
          // No frame in between, as in an idle app.
          await mouse.moveTo(_m4Cell(tester, 0, 'b'));
          expect(_cursor(), SystemMouseCursors.text);
        },
      );
    }

    testWidgets('the hovered cell follows a sideways scroll under a still '
        'mouse', (tester) async {
      final hovers = <Object?>[];
      final horizontal = ScrollController();
      addTearDown(horizontal.dispose);
      await pumpTable(
        tester,
        MzTable.builder(
          rowCount: 3,
          horizontalDetails: ScrollableDetails.horizontal(
            controller: horizontal,
          ),
          gestures: MzTableGestures(
            onCellHover: (cell) => hovers.add(cell?.column),
          ),
          columns: [
            for (var i = 0; i < 10; i++)
              MzColumn(
                id: 'c$i',
                width: const MzColumnWidth.fixed(200),
                text: (r) => 'c$i$r',
              ),
          ],
        ),
      );
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: const Offset(590, 390));
      await tester.pump();
      final at = renderRow(
        tester,
        dataRow(0),
      ).localToGlobal(const Offset(50, 5));
      await mouse.moveTo(at);
      await tester.pump();
      expect(hovers.whereType<Object>(), ['c0']);
      // c1 (200..400) is now at -100..100, under the mouse.
      horizontal.jumpTo(300);
      await tester.pump();
      await tester.pump();
      expect(hovers.whereType<Object>(), ['c0', 'c1']);
    });

    testWidgets('the first tap of a double tap moves the cursor at once', (
      tester,
    ) async {
      final controller = MzTableController();
      addTearDown(controller.dispose);
      var doubles = 0;
      await pumpTable(
        tester,
        MzTable.builder(
          rowCount: 3,
          controller: controller,
          navigation: const MzTableNavigation.cells(),
          gestures: MzTableGestures(
            onRowDoubleTap: (_) {
              doubles++;
              return .forwarded;
            },
          ),
          columns: [
            MzColumn(
              id: 'a',
              width: const MzColumnWidth.fixed(100),
              text: (i) => 'a$i',
            ),
          ],
        ),
      );
      await tester.tapAt(_m4Cell(tester, 1, 'a'));
      // The cell tap does not wait for the double-tap timeout.
      expect(controller.cursor.value?.row, 1);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(_m4Cell(tester, 1, 'a'));
      await tester.pumpAndSettle();
      expect(doubles, 1);
    });
  });

  group('reuse', () {
    for (final reuse in [false, true]) {
      testWidgets('new gestures reach rows (rowRevision: $reuse)', (
        tester,
      ) async {
        final taps = <String>[];
        MzTableGestures gestures(String tag) => MzTableGestures(
          onRowTap: (d) {
            taps.add('$tag${d.index}');
            return .forwarded;
          },
          onRowLongPress: (d) {
            taps.add('long $tag${d.index}');
            return .forwarded;
          },
        );
        await pumpApp(
          tester,
          _m5Table(reuse: reuse, gestures: gestures('old')),
        );
        await pumpApp(
          tester,
          _m5Table(reuse: reuse, gestures: gestures('new')),
        );
        await tester.tap(find.text('r1'));
        await tester.pump(const Duration(milliseconds: 500));
        await tester.longPress(find.text('r2'));
        await tester.pump(const Duration(milliseconds: 500));
        expect(taps, ['new1', 'long new2']);
      });
    }

    testWidgets('a reused row gains a recognizer for a new gesture', (
      tester,
    ) async {
      final taps = <int>[];
      await pumpApp(tester, _m5Table(reuse: true));
      await pumpApp(
        tester,
        _m5Table(
          reuse: true,
          gestures: MzTableGestures(
            onRowTap: (d) {
              taps.add(d.index);
              return .forwarded;
            },
          ),
        ),
      );
      await tester.tap(find.text('r1'));
      await tester.pump(const Duration(milliseconds: 500));
      expect(taps, [1]);
    });
  });

  group('row places', () {
    testWidgets('control: distinct texts', (tester) async {
      final taps = await _pump(tester, ['x', 'z', 'y', 'w']);
      await _tapRow(tester, 3);
      expect(taps.last.index, 3);
      await _tapRow(tester, 2);
      expect(taps.last.index, 2);
    });

    testWidgets('equal texts: a tap on row 3 reports row 3, on row 2 row 2', (
      tester,
    ) async {
      final taps = await _pump(tester, ['x', 'x', 'y', 'x']);
      await _tapRow(tester, 3);
      expect(taps.last.index, 3);
      await _tapRow(tester, 2);
      expect(taps.last.index, 2);
    });

    testWidgets('equal texts with distinct row keys: each reports its key', (
      tester,
    ) async {
      const ids = [1, 2, 3, 4];
      final taps = await _pump(tester, [
        'x',
        'x',
        'y',
        'x',
      ], rowKey: (i) => ids[i]);
      // A keyed row names itself by its key: row 3 is keyed 4.
      await _tapRow(tester, 3);
      expect((taps.last.index, taps.last.rowKey), (3, 4));
      await _tapRow(tester, 2);
      expect((taps.last.index, taps.last.rowKey), (2, 3));
    });

    testWidgets('a builder making its rows as asked, with row keys: a tap '
        'reports row 2, then row 3', (tester) async {
      final taps = await _pump(
        tester,
        List.generate(6, (i) => 'r$i'),
        // A new key object per call, equal by value.
        rowKey: (i) => ('row', i),
      );
      await _tapRow(tester, 2);
      expect((taps.last.index, taps.last.rowKey), (2, ('row', 2)));
      await _tapRow(tester, 3);
      expect((taps.last.index, taps.last.rowKey), (3, ('row', 3)));
    });

    test(
      'MzRowTapDetails & MzTableGestures value semantics and diagnostics',
      () {
        const d1 = MzRowTapDetails(
          index: 1,
          rowKey: 'k1',
          column: 'a',
          globalPosition: Offset(10, 20),
          localPosition: Offset(5, 5),
          kind: PointerDeviceKind.mouse,
          count: 2,
        );
        const d2 = MzRowTapDetails(
          index: 1,
          rowKey: 'k1',
          column: 'a',
          globalPosition: Offset(10, 20),
          localPosition: Offset(5, 5),
          kind: PointerDeviceKind.mouse,
          count: 2,
        );
        expect(d1, d2);
        expect(d1.hashCode, d2.hashCode);
        expect(d1.toString(), contains('MzRowTapDetails'));
        final g = MzTableGestures(
          onRowTap: (_) => .forwarded,
          onRowDoubleTap: (_) => .forwarded,
          onRowSecondaryTap: (_) => .forwarded,
          onRowLongPress: (_) => .forwarded,
          onCellTap: (_) => .forwarded,
          onCellHover: (_) {},
        );
        final diag = g.toDiagnosticsNode().toStringDeep();
        expect(diag, contains('has onRowTap'));
        expect(diag, contains('has onCellHover'));
      },
    );

    group('Wave 3b SRP regressions', () {
      testWidgets('MzGestureResult.handled suppresses default row selection', (
        tester,
      ) async {
        final changes = <MzRowSelectionChange>[];
        var selected = MzSelectedRows.none;
        await pumpApp(
          tester,
          SizedBox(
            width: 300,
            height: 200,
            child: MzTable.builder(
              rowCount: 3,
              rowKey: (i) => i,
              itemExtent: 40,
              columns: [
                MzColumn(
                  id: 'a',
                  width: const MzColumnWidth.fixed(120),
                  text: (i) => 'r$i',
                ),
              ],
              selection: MzTableSelection.rows(
                selected: selected,
                onChanged: (c) {
                  changes.add(c);
                  selected = c.applyTo(selected);
                },
              ),
              gestures: MzTableGestures(
                onRowTap: (d) => d.index == 0 ? .handled : .forwarded,
              ),
            ),
          ),
        );
        await tester.tapAt(_at(tester, 0));
        await tester.pump(kDoubleTapTimeout);
        expect(changes, isEmpty);

        await tester.tapAt(_at(tester, 1));
        await tester.pump(kDoubleTapTimeout);
        expect(changes, hasLength(1));
        expect(selected.contains(1), isTrue);
      });

      testWidgets(
        'right-click without contextMenuBuilder never mutates selection',
        (tester) async {
          final changes = <MzRowSelectionChange>[];
          final secondaries = <int>[];
          await pumpApp(
            tester,
            SizedBox(
              width: 300,
              height: 200,
              child: MzTable.builder(
                rowCount: 3,
                rowKey: (i) => i,
                itemExtent: 40,
                columns: [
                  MzColumn(
                    id: 'a',
                    width: const MzColumnWidth.fixed(120),
                    text: (i) => 'r$i',
                  ),
                ],
                selection: MzTableSelection.rows(
                  selected: MzSelectedRows.none,
                  onChanged: changes.add,
                ),
                gestures: MzTableGestures(
                  onRowSecondaryTap: (d) {
                    secondaries.add(d.index);
                    return .forwarded;
                  },
                ),
              ),
            ),
          );
          await tester.tapAt(
            _at(tester, 1),
            buttons: kSecondaryButton,
            kind: PointerDeviceKind.mouse,
          );
          await tester.pump();
          expect(secondaries, [1]);
          expect(changes, isEmpty);
        },
      );

      testWidgets('double-clicking selection checkbox never fires doubleTap', (
        tester,
      ) async {
        var doubles = 0;
        var selected = MzSelectedRows.none;
        await pumpApp(
          tester,
          SizedBox(
            width: 300,
            height: 200,
            child: MzTable.builder(
              rowCount: 3,
              rowKey: (i) => i,
              itemExtent: 40,
              columns: [
                MzColumn(
                  id: 'a',
                  width: const MzColumnWidth.fixed(120),
                  text: (i) => 'r$i',
                ),
              ],
              selection: MzTableSelection.rows(
                selected: selected,
                checkboxColumn: const MzCheckboxColumn(),
                onChanged: (c) => selected = c.applyTo(selected),
              ),
              gestures: MzTableGestures(
                onRowDoubleTap: (_) {
                  doubles++;
                  return .forwarded;
                },
              ),
            ),
          ),
        );
        final checkboxPoint = _at(tester, 0, dx: 20);
        await tester.tapAt(checkboxPoint);
        await tester.pump(const Duration(milliseconds: 50));
        await tester.tapAt(checkboxPoint);
        await tester.pump(kDoubleTapTimeout);
        expect(doubles, 0);
      });

      testWidgets('MzTableDelegate.isRowEnabled disables taps and selection', (
        tester,
      ) async {
        final taps = <int>[];
        final changes = <MzRowSelectionChange>[];
        await pumpApp(
          tester,
          SizedBox(
            width: 300,
            height: 200,
            child: MzTable.builder(
              rowCount: 3,
              rowKey: (i) => i,
              isRowEnabled: (i) => i != 1,
              itemExtent: 40,
              columns: [
                MzColumn(
                  id: 'a',
                  width: const MzColumnWidth.fixed(120),
                  text: (i) => 'r$i',
                ),
              ],
              selection: MzTableSelection.rows(
                selected: MzSelectedRows.none,
                onChanged: changes.add,
              ),
              gestures: MzTableGestures(
                onRowTap: (d) {
                  taps.add(d.index);
                  return .forwarded;
                },
              ),
            ),
          ),
        );
        await tester.tapAt(_at(tester, 1));
        await tester.pump(kDoubleTapTimeout);
        expect(taps, isEmpty);
        expect(changes, isEmpty);

        await tester.tapAt(_at(tester, 0));
        await tester.pump(kDoubleTapTimeout);
        expect(taps, [0]);
        expect(changes, hasLength(1));
      });

      test('MzTableFooter.totals equality compares map entries', () {
        const a = MzTableFooter.totals(totals: {'a': 1});
        const b = MzTableFooter.totals(totals: {'a': 1});
        const c = MzTableFooter.totals(totals: {'a': 2});
        expect(a, equals(b));
        expect(a.hashCode, equals(b.hashCode));
        expect(a, isNot(equals(c)));
      });

      test(
        'MzToggleGroupIntent and MzSelectColumnIntent are MzTableIntent',
        () {
          const MzTableIntent g = MzToggleGroupIntent(key: 'g', index: 0);
          const MzTableIntent c = MzSelectColumnIntent();
          expect(g, isA<MzTableIntent>());
          expect(c, isA<MzTableIntent>());
        },
      );
    });
  });
}

// MzTableGestures on the rows: one SerialTapGestureRecognizer per row
// (a single tap acts at once, the second of a double tap counts 2), the
// secondary tap, the long press, the cell tap and the hover.

/// Where row [index] is, [dx] from its start.
Offset _at(WidgetTester tester, int index, {double dx = 50}) {
  final row = rowsOf(
    tester,
    role: MzTableRowRole.data,
  ).firstWhere((row) => row.index == index);
  return row.localToGlobal(Offset(dx, row.size.height / 2));
}

Widget _table(
  MzTableGestures? gestures, {
  Widget Function(int)? cell,
  MzTableStyle? style,
  MzTableContextMenuBuilder? contextMenuBuilder,
}) => SizedBox(
  width: 400,
  height: 400,
  child: MzTable.builder(
    rowCount: 6,
    rowKey: (i) => 'k$i',
    indexOfRowKey: (key) => int.parse((key as String).substring(1)),
    itemExtent: 40,
    columns: [
      if (cell == null)
        MzColumn(
          id: 'a',
          width: const MzColumnWidth.fixed(100),
          text: (i) => 'r$i',
        )
      else
        MzColumn(
          id: 'a',
          width: const MzColumnWidth.fixed(100),
          cellBuilder: (_, c) => cell(c.row),
        ),
    ],
    gestures: gestures,
    style: style,
    contextMenuBuilder: contextMenuBuilder,
  ),
);

// Hover is screen state the rows paint (WidgetState.hovered): a move to
// another row builds nothing and repaints the two rows that flip.
void _hoverCost() {
  testWidgets('cost: a hover move builds no row, paints at most 6', (
    tester,
  ) async {
    await pumpApp(
      tester,
      Align(
        alignment: Alignment.topLeft,
        child: _table(MzTableGestures(onCellHover: (_) {})),
      ),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: _at(tester, 1));
    await tester.pump();
    final p = await measureFrame(
      tester,
      () => mouse.moveTo(_at(tester, 2)),
      rows: tableRows,
    );
    expect(p.builds, 0);
    expect(p.rowBuilds, 0);
    expect(p.rowLayouts, 0);
    expect(p.paints, lessThanOrEqualTo(6));
    // Within one cell: nothing at all.
    final q = await measureFrame(
      tester,
      () => mouse.moveTo(_at(tester, 2, dx: 60)),
      rows: tableRows,
    );
    expect(q.builds, 0);
    expect(q.paints, 0);
  });
}

class _Mounted extends StatefulWidget {
  const _Mounted({required this.row, required this.mounts});

  final int row;
  final List<int> mounts;

  @override
  State<_Mounted> createState() => _MountedState();
}

class _MountedState extends State<_Mounted> {
  @override
  void initState() {
    super.initState();
    widget.mounts.add(widget.row);
  }

  @override
  Widget build(BuildContext context) => Text('r${widget.row}');
}

// --- Helpers from mz_row_gestures_callbacks_test.dart ---
final List<MzColumn> _columns = [
  for (final id in ['a', 'b', 'c', 'd', 'e', 'f'])
    MzColumn(
      id: id,
      title: id.toUpperCase(),
      width: const MzColumnWidth.fixed(100),
      text: (i) => '$id$i',
    ),
];

Widget _m1Table({
  MzTableGestures? gestures,
  MzTableContextMenuBuilder? menu,
  ScrollController? horizontal,
  MzTableNavigation? navigation,
  int rowCount = 20,
}) => Align(
  alignment: Alignment.topLeft,
  child: SizedBox(
    width: 300,
    height: 300,
    child: MzTable.builder(
      rowCount: rowCount,
      rowKey: (i) => i,
      indexOfRowKey: (key) => key as int,
      itemExtent: 30,
      columns: _columns,
      navigation: navigation,
      gestures: gestures,
      contextMenuBuilder: menu,
      horizontalDetails: ScrollableDetails.horizontal(controller: horizontal),
    ),
  ),
);

/// The middle of cell [column] of data row [row], as it shows.
Offset _cell(WidgetTester tester, int row, Object column) =>
    cellRect(tester, dataRow(row), column)!.center;

// --- Helpers from mz_row_gestures_cells_test.dart ---
Widget _m2Table(MzTableGestures? gestures, {bool disabled = false}) => SizedBox(
  width: 400,
  height: 400,
  child: MzTable.builder(
    rowCount: 4,
    rowKey: (i) => i,
    indexOfRowKey: (key) => key as int,
    itemExtent: 40,
    columns: [
      MzColumn(
        id: 'a',
        width: const MzColumnWidth.fixed(100),
        text: (i) => 'r$i',
      ),
    ],
    gestures: gestures,
    style: disabled
        ? MzTableStyle(row: (_) => const MzRowStyle(enabled: false))
        : null,
  ),
);

Offset _m2Cell(WidgetTester tester, int row) {
  final rect = tester.getRect(dataRow(row));
  return Offset(rect.left + 50, rect.center.dy);
}

List<GestureRecognizer> _recognizers(WidgetTester tester) => [
  for (final shape in tester.allRenderObjects.whereType<RenderMzRowShape>())
    ...shape.debugRecognizers,
];

// --- Helpers from mz_row_gestures_cost_test.dart ---
/// The rows on screen in the big view, and one.
final int _visibleRows = (viewSize.height / rowH).ceil() + 1;

/// Rows that count the table's reads of them; a new one per build.
class _CountedRows extends MzTableDelegate {
  _CountedRows(this.calls);

  final DelegateCalls calls;

  @override
  int get rowCount => rowCountBig;

  @override
  MzTableRowKind rowKindAt(int index) {
    calls.rowKindAt++;
    return MzTableRowKind.row;
  }

  @override
  Object? rowKey(int index) {
    calls.rowKey++;
    return bigRows[index].id;
  }

  @override
  int? indexOfRowKey(Object key) {
    calls.indexOfRowKey++;
    return key as int;
  }
}

final _m3Columns = <MzColumnNode>[
  for (var c = 0; c < columnCountBig; c++)
    MzColumn(
      id: 'c$c',
      title: 'Column $c',
      width: const MzColumnWidth.fixed(125),
      text: (row) => bigRows[row].at(c),
    ),
];

// --- Helpers from mz_row_gestures_hover_test.dart ---
MouseCursor? _cursor() =>
    RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1);

Offset _m4Cell(WidgetTester tester, int row, Object id) {
  final r = renderRow(tester, dataRow(row));
  return r.localToGlobal(r.debugCellRects[id]!.center);
}

// --- Helpers from mz_row_gestures_reuse_test.dart ---
final _m5Columns = [
  MzColumn(
    id: 'a',
    width: const MzColumnWidth.fixed(100),
    cellBuilder: (_, cell) => Text('r${cell.row}'),
  ),
];

Widget _m5Table({required bool reuse, MzTableGestures? gestures}) => Align(
  alignment: Alignment.topLeft,
  child: SizedBox(
    width: 400,
    height: 300,
    child: MzTable(
      columns: _m5Columns,
      delegate: MzTableBuilderDelegate(
        rowCount: 3,
        rowKey: (i) => i,
        indexOfRowKey: (key) => key as int,
        dataVersion: 1,
      ),
      selection: MzTableSelection.rows(
        selected: MzSelectedRows.none,
        onChanged: (_) {},
      ),
      gestures: gestures,
    ),
  ),
);

// --- Helpers from mz_row_gestures_row_places_test.dart ---
Future<List<MzRowTapDetails>> _pump(
  WidgetTester tester,
  List<String> texts, {
  Object? Function(int index)? rowKey,
}) async {
  final taps = <MzRowTapDetails>[];
  await pumpApp(
    tester,
    Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 350,
        height: 300,
        child: MzTable.builder(
          rowCount: texts.length,
          rowKey: rowKey,
          columns: [
            MzColumn(
              id: 'a',
              width: const MzColumnWidth.fixed(100),
              text: (i) => texts[i],
            ),
          ],
          gestures: MzTableGestures(
            onRowTap: (d) {
              taps.add(d);
              return .forwarded;
            },
          ),
        ),
      ),
    ),
  );
  return taps;
}

Future<void> _tapRow(WidgetTester tester, int n) async {
  final rows = rowsOf(tester, role: MzTableRowRole.data);
  final row = rows[n];
  await tester.tapAt(row.localToGlobal(Offset(10, row.size.height / 2)));
  await tester.pump(const Duration(milliseconds: 500));
}
