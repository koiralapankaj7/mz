import 'dart:async';
import 'dart:ui' show Tristate;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_slivers/mz_slivers.dart' show MzSliver, MzSliverState;
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/filtering/mz_typed_filter_box.dart'
    show MzTypedFilterBox;
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/rows/raw_mz_table_row.dart';

import '../support/action_cost_budgets.dart' hide key;
import '../support/clipboard_harness.dart';
import '../support/edit_harness.dart';
import '../support/keys_harness.dart';
import '../support/keys_table.dart';
import '../support/perf_harness.dart';
import '../support/semantics.dart';
import '../support/table_harness.dart';

class _Ping extends Intent {
  const _Ping();
}

/// Rows that count the table's reads of them; [keyed] names them.
class _S1CountedRows extends MzTableDelegate {
  _S1CountedRows(this.calls, {required this.keyed});

  final DelegateCalls calls;
  final bool keyed;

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
    return keyed ? bigRows[index].id : null;
  }

  @override
  int? indexOfRowKey(Object key) {
    calls.indexOfRowKey++;
    return keyed ? key as int : null;
  }
}

final _s1Columns = <MzColumnNode>[
  for (var c = 0; c < columnCountBig; c++)
    MzColumn(
      id: 'c$c',
      title: 'Column $c',
      width: const MzColumnWidth.fixed(125),
      pin: c == 0 ? MzColumnPin.leading : MzColumnPin.none,
      text: (row) {
        Calls.text++;
        return bigRows[row].at(c);
      },
    ),
];

typedef _S1Table = ({ScrollController down, DelegateCalls calls});

Future<_S1Table> _s1Mount(
  WidgetTester tester, {
  required bool sliver,
  required bool keyed,
}) async {
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async => null,
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
  final calls = DelegateCalls();
  final delegate = _S1CountedRows(calls, keyed: keyed);
  final down = ScrollController();
  addTearDown(down.dispose);
  const navigation = MzTableNavigation.cells();
  const selection = MzTableSelection.cells();
  const clipboard = MzTableClipboard();
  final table = sliver
      ? CustomScrollView(
          controller: down,
          slivers: [
            MzSliverTable(
              delegate: delegate,
              columns: _s1Columns,
              itemExtent: rowH,
              navigation: navigation,
              selection: selection,
              clipboard: clipboard,
            ),
          ],
        )
      : MzTable(
          delegate: delegate,
          columns: _s1Columns,
          itemExtent: rowH,
          verticalDetails: ScrollableDetails.vertical(controller: down),
          navigation: navigation,
          selection: selection,
          clipboard: clipboard,
        );
  await pumpApp(tester, table, size: viewSize);
  return (down: down, calls: calls);
}

int _s1Shown() => find
    .byWidgetPredicate((w) => w is RawMzTableRow && w.role.name == 'data')
    .evaluate()
    .length;

/// [run] after [setUp], counted from the action to the end of its frame,
/// within the O(visible) budget.
Future<void> _s1ExpectVisible(
  WidgetTester tester,
  _S1Table table, {
  required Future<void> Function() run,
  Future<void> Function()? setUp,
}) async {
  await click(tester);
  await tester.pump();
  if (setUp != null) await setUp();
  await tester.pump();
  table.calls.reset();
  Calls.reset();
  final probe = await measureFrame(tester, run, rows: tableRows);
  final shown = _s1Shown();
  final limit = const ActionBudget().limit(shown);
  final reads = table.calls.total;
  final reason = '${table.calls}, text=${probe.text}; shown $shown';
  expect(reads, lessThanOrEqualTo(limit.reads), reason: reason);
  expect(probe.text, lessThanOrEqualTo(limit.reads), reason: reason);
  expect(
    probe.rowBuildItems.where((item) => item != null).length,
    lessThanOrEqualTo(limit.rowBuilds),
    reason: reason,
  );
  expect(probe.rowLayouts, lessThanOrEqualTo(limit.layouts), reason: reason);
  expect(probe.rowPaints, lessThanOrEqualTo(limit.paints), reason: reason);
}

List<String> _s2Names = [];

final _s2Columns = <MzColumnNode>[
  MzColumn(id: 'id', width: const MzColumnWidth.fixed(80), text: (i) => '$i'),
  MzColumn(
    id: 'name',
    width: const MzColumnWidth.fixed(150),
    text: (i) => _s2Names[i],
    value: (i) => _s2Names[i],
    editor: textEditor,
  ),
];

MzTableController _s2Controller() {
  final controller = MzTableController();
  addTearDown(controller.dispose);
  return controller;
}

Widget _s2Table(
  MzTableController controller, {
  FocusNode? focusNode,
  MzTableSelection? selection,
}) => SizedBox(
  width: 400,
  height: 300,
  child: MzTable.builder(
    rowCount: 60,
    rowKey: (i) => i,
    indexOfRowKey: (key) => key as int,
    controller: controller,
    focusNode: focusNode,
    columns: _s2Columns,
    navigation: const MzTableNavigation.cells(),
    selection: selection,
    editing: const MzTableEditing(),
  ),
);

ScrollPosition _s2Rows(WidgetTester tester) => tester
    .state<ScrollableState>(
      find
          .descendant(
            of: find.byType(MzTable),
            matching: find.byType(Scrollable),
          )
          .first,
    )
    .position;

/// Something beside the table that Escape closes, when it takes the key.
class _Beside extends Action<MzDismissIntent> {
  bool isOpen = false;
  bool takesKey = true;

  @override
  bool isEnabled(MzDismissIntent intent) => isOpen;

  @override
  bool consumesKey(MzDismissIntent intent) => takesKey;

  @override
  void invoke(MzDismissIntent intent) => isOpen = false;
}

Future<void> _s2Key(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pump();
}

Future<void> _s2HoldEscape(WidgetTester tester) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
  await tester.pump();
  for (var i = 0; i < 3; i++) {
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
    await tester.pump();
  }
  await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
  await tester.pump();
}

const ValueKey<String> _s3Before = ValueKey('before');

const ValueKey<String> _s3After = ValueKey('after');

/// Control+Tab leaves on every platform, also where the command key is
/// Command.
const _s3Platforms = TargetPlatformVariant({
  TargetPlatform.android,
  TargetPlatform.macOS,
});

Widget _s4Field(BuildContext context, MzTableVicinity cell) =>
    TextField(key: ValueKey('field-${cell.row}'));

Future<Uint8List> _s5Shot(WidgetTester tester, Key key) async {
  final element = find.byKey(key).evaluate().single;
  final image = await captureImage(element);
  final bytes = await tester.runAsync(image.toByteData);
  image.dispose();
  return bytes!.buffer.asUint8List();
}

final _s6Cols = <MzColumnNode>[
  for (final id in ['a', 'b'])
    MzColumn(
      id: id,
      width: const MzColumnWidth.fixed(100),
      text: (row) => '$id$row',
    ),
];

/// The rows: group rows ('G…') and data rows, keyed by their names.
class _S6Rows {
  _S6Rows(this.names);
  List<String> names;

  bool isGroup(int i) => names[i].startsWith('G');

  MzTableDelegate get delegate => MzTableBuilderDelegate(
    rowCount: names.length,
    rowKey: (i) => names[i],
    indexOfRowKey: (key) {
      final i = names.indexOf('$key');
      return i < 0 ? null : i;
    },
    rowKindAt: (i) =>
        isGroup(i) ? const MzTableRowKind.group(level: 0) : MzTableRowKind.row,
    specialRowBuilder: (context, i, kind) => Text(names[i]),
    dataVersion: names,
  );
}

List<MzColumnNode> _s6Named(_S6Rows rows) => [
  for (final id in ['a', 'b'])
    MzColumn(
      id: id,
      width: const MzColumnWidth.fixed(100),
      text: (row) => '$id-${rows.names[row]}',
    ),
];

void main() {
  group('mz_table_keys_test', () {
    late KeysHarness h;

    setUp(() => h = KeysHarness());
    tearDown(() => h.dispose());

    testWidgets('a press puts the h.cursor on the cell and takes the focus', (
      tester,
    ) async {
      await h.pump(tester);
      await h.tap(tester, 2, 1);
      expect(h.controller.cursor.value?.row, 2);
      expect(h.controller.cursor.value?.rowKey, 'k2');
      expect(h.controller.cursor.value?.column, 'b');
      expect(h.cursor.single, isA<MzCursorChange>());
      expect(
        (h.cursor.single as MzCursorChange).cause,
        SelectionChangedCause.tap,
      );
      expect(h.controller.range.range, const MzCellRange.cell(2, 'b'));
    });

    testWidgets(
      'the arrows move the h.cursor; a plain move collapses the range',
      (tester) async {
        await h.pump(tester);
        await h.tap(tester, 0, 0);
        await h.keys(tester, [
          LogicalKeyboardKey.arrowDown,
          LogicalKeyboardKey.arrowRight,
        ]);
        expect(h.controller.cursor.value?.row, 1);
        expect(h.controller.cursor.value?.column, 'b');
        expect(h.controller.range.range, const MzCellRange.cell(1, 'b'));
        expect(
          h.cursor.whereType<MzCursorChange>().last.cause,
          SelectionChangedCause.keyboard,
        );
      },
    );

    testWidgets('Shift+arrows extend the range from the focused cell', (
      tester,
    ) async {
      await h.pump(tester);
      await h.tap(tester, 1, 0);
      h.ranges.clear();
      await h.chord(
        tester,
        LogicalKeyboardKey.shiftLeft,
        LogicalKeyboardKey.arrowDown,
      );
      await h.chord(
        tester,
        LogicalKeyboardKey.shiftLeft,
        LogicalKeyboardKey.arrowRight,
      );
      expect(h.controller.range.range, const MzCellRange(1, 'a', 2, 'b'));
      expect(h.ranges.last.range, const MzCellRange(1, 'a', 2, 'b'));
      expect(h.controller.cursor.value?.row, 2);
    });

    testWidgets('Ctrl+A selects every cell, to the last row as rows come', (
      tester,
    ) async {
      await h.pump(tester);
      await h.tap(tester, 0, 0);
      await h.chord(
        tester,
        LogicalKeyboardKey.controlLeft,
        LogicalKeyboardKey.keyA,
      );
      expect(
        h.controller.range.range,
        const MzCellRange(0, 'a', MzCellRange.lastRow, 'c'),
      );
      // Reported clamped to the rows (R21).
      expect(h.ranges.last.range, const MzCellRange(0, 'a', 19, 'c'));
    });

    testWidgets('Ctrl+Space selects the focused column; Escape leaves the '
        'focused cell, then does nothing', (tester) async {
      await h.pump(tester);
      await h.tap(tester, 0, 2);
      await h.chord(
        tester,
        LogicalKeyboardKey.controlLeft,
        LogicalKeyboardKey.space,
      );
      expect(h.controller.range.ranges, const [MzCellRange.column('c')]);
      await h.keys(tester, [LogicalKeyboardKey.escape]);
      expect(h.controller.range.ranges, const [MzCellRange.cell(0, 'c')]);
      final reported = h.ranges.length;
      expect(
        await tester.sendKeyEvent(LogicalKeyboardKey.escape),
        isFalse,
        reason: 'a dialog around the table still closes',
      );
      expect(h.ranges, hasLength(reported));
    });

    testWidgets('Tab moves across the row and leaves the table past its end', (
      tester,
    ) async {
      await h.pump(tester, rows: 2);
      await h.tap(tester, 1, 1);
      await h.keys(tester, [LogicalKeyboardKey.tab]);
      expect(h.controller.cursor.value?.column, 'c');
      await h.keys(tester, [LogicalKeyboardKey.tab]);
      expect(h.controller.cursor.value?.column, 'c', reason: 'no cell after');
      expect(
        FocusManager.instance.primaryFocus?.debugLabel,
        isNot('MzTable'),
        reason: 'the focus left the table',
      );
    });

    testWidgets('the keys walk the columns in the order they show, '
        'not the order the app declares them', (tester) async {
      // Declared: a trailing pin first, then the body, a leading scroll
      // area column and a leading pin. Shown: l, s, a, b, z.
      MzColumn col(String id, MzColumnPin pin) => MzColumn(
        id: id,
        title: id.toUpperCase(),
        width: const MzColumnWidth.fixed(100),
        pin: pin,
        text: (row) => '$id$row',
      );
      await h.pump(
        tester,
        columns: [
          col('z', MzColumnPin.trailing),
          col('a', MzColumnPin.none),
          col('b', MzColumnPin.none),
          col('s', MzColumnPin.leadingScrollArea),
          col('l', MzColumnPin.leading),
        ],
      );
      await h.tap(tester, 0, 0);
      expect(h.controller.cursor.value?.column, 'l');
      final seen = <Object?>[];
      for (var i = 0; i < 5; i++) {
        await h.keys(tester, [LogicalKeyboardKey.arrowRight]);
        seen.add(h.controller.cursor.value?.column);
      }
      expect(seen, ['s', 'a', 'b', 'z', 'z']);
      await h.keys(tester, [LogicalKeyboardKey.home]);
      expect(h.controller.cursor.value?.column, 'l');
      await h.keys(tester, [LogicalKeyboardKey.end]);
      expect(h.controller.cursor.value?.column, 'z');
      // Tab goes on to the trailing pin, Shift+Tab back.
      await tester.tapAt(cellRect(tester, dataRow(1), 'b')!.center);
      await tester.pump();
      expect(h.controller.cursor.value?.column, 'b');
      await h.keys(tester, [LogicalKeyboardKey.tab]);
      expect(h.controller.cursor.value?.column, 'z');
      await h.chord(
        tester,
        LogicalKeyboardKey.shiftLeft,
        LogicalKeyboardKey.tab,
      );
      expect(h.controller.cursor.value?.column, 'b');
      // A range runs over the columns side by side, and copies in that
      // order.
      await h.chord(
        tester,
        LogicalKeyboardKey.shiftLeft,
        LogicalKeyboardKey.arrowRight,
      );
      await h.chord(
        tester,
        LogicalKeyboardKey.controlLeft,
        LogicalKeyboardKey.keyC,
      );
      expect(h.clip.text, 'b1\tz1');
      // Screen readers read the cells in the same order.
      final handle = tester.ensureSemantics();
      await tester.pump();
      final row = rowsOf(
        tester,
        role: MzTableRowRole.data,
      ).firstWhere((r) => r.index == 0);
      final labels = <String>[];
      row.debugSemantics!.visitChildren((node) {
        labels.add(node.label);
        return true;
      });
      expect(labels, ['l0', 's0', 'a0', 'b0', 'z0']);
      handle.dispose();
    });

    testWidgets('navigation.shortcuts remaps and navigation.actions replaces', (
      tester,
    ) async {
      var pings = 0;
      await h.pump(
        tester,
        shortcuts: const {SingleActivator(LogicalKeyboardKey.keyJ): _Ping()},
        actions: {
          _Ping: CallbackAction<_Ping>(onInvoke: (_) => pings++),
          MzActivateIntent: CallbackAction<MzActivateIntent>(
            onInvoke: (_) => pings += 10,
          ),
        },
      );
      await h.tap(tester, 0, 0);
      await h.keys(tester, [LogicalKeyboardKey.keyJ, LogicalKeyboardKey.enter]);
      expect(pings, 11);
      expect(h.cursor.whereType<MzCellActivate>(), isEmpty);
    });

    testWidgets('Enter h.reports MzCellActivate at the h.cursor', (
      tester,
    ) async {
      await h.pump(tester);
      await h.tap(tester, 3, 2);
      await h.keys(tester, [LogicalKeyboardKey.enter]);
      final activate = h.cursor.whereType<MzCellActivate>().single;
      expect(activate.row, 3);
      expect(activate.rowKey, 'k3');
      expect(activate.column, 'c');
    });

    testWidgets('revealCell scrolls a far row and column into view', (
      tester,
    ) async {
      await h.pump(tester, rows: 1000);
      expect(h.controller.hasClients, isTrue);
      unawaited(h.controller.revealCell(900, 'c'));
      await tester.pumpAndSettle();
      expect(find.byType(MzTable), findsOneWidget);
      final rows = rowsOf(tester).where((r) => r.index == 900);
      expect(rows, isNotEmpty);
    });

    group('with row gestures, one path per pointer action', () {
      Widget menu(BuildContext context, MzTableContextMenuDetails details) =>
          const Align(alignment: Alignment.topLeft, child: Text('menu'));

      testWidgets('a tap moves the h.cursor once and h.reports one row tap', (
        tester,
      ) async {
        final taps = <MzRowTapDetails>[];
        await h.pump(
          tester,
          gestures: MzTableGestures(
            onRowTap: (d) {
              taps.add(d);
              return .forwarded;
            },
          ),
        );
        await h.tap(tester, 2, 1);
        expect(taps, hasLength(1));
        expect(taps.single.index, 2);
        expect(taps.single.column, 'b');
        expect(h.cursor, hasLength(1));
        expect(h.controller.cursor.value?.row, 2);
        expect(h.controller.cursor.value?.column, 'b');
        expect(h.ranges, hasLength(1));
        await tester.pump(kDoubleTapTimeout);
      });

      testWidgets(
        'a double tap h.reports two taps and moves the h.cursor once',
        (tester) async {
          final taps = <MzRowTapDetails>[];
          final doubles = <MzRowTapDetails>[];
          await h.pump(
            tester,
            gestures: MzTableGestures(
              onRowTap: (d) {
                taps.add(d);
                return .forwarded;
              },
              onRowDoubleTap: (d) {
                doubles.add(d);
                return .forwarded;
              },
            ),
          );
          await h.tap(tester, 3, 0);
          // The second tap of the series, past the double tap's least time.
          await tester.pump(const Duration(milliseconds: 50));
          await h.tap(tester, 3, 0);
          expect(taps.map((t) => t.count), [1, 2]);
          expect(doubles, hasLength(1));
          expect(h.cursor, hasLength(1));
          expect(h.controller.cursor.value?.row, 3);
          await tester.pump(kDoubleTapTimeout);
        },
      );

      testWidgets('a right click h.reports itself once and opens the menu', (
        tester,
      ) async {
        final secondary = <MzRowTapDetails>[];
        final taps = <MzRowTapDetails>[];
        await h.pump(
          tester,
          menu: menu,
          gestures: MzTableGestures(
            onRowTap: (d) {
              taps.add(d);
              return .forwarded;
            },
            onRowSecondaryTap: (d) {
              secondary.add(d);
              return .forwarded;
            },
          ),
        );
        final row = rowsOf(
          tester,
          role: MzTableRowRole.data,
        ).firstWhere((r) => r.index == 1);
        await tester.tapAt(
          row.localToGlobal(Offset(150, row.size.height / 2)),
          buttons: kSecondaryButton,
        );
        await tester.pump();
        expect(secondary, hasLength(1));
        expect(secondary.single.column, 'b');
        expect(find.text('menu'), findsOneWidget);
        // A right click is no tap; outside the selection (here none) it
        // moves the cursor to its cell first, reported as a click's (review
        // list 10).
        expect(taps, isEmpty);
        final moved = h.cursor.single as MzCursorChange;
        expect((moved.row, moved.column), (1, 'b'));
        expect(moved.cause, SelectionChangedCause.tap);
      });

      testWidgets('a long press opens the menu at the row', (tester) async {
        final long = <MzRowTapDetails>[];
        await h.pump(
          tester,
          menu: menu,
          gestures: MzTableGestures(
            onRowLongPress: (d) {
              long.add(d);
              return .forwarded;
            },
          ),
        );
        final row = rowsOf(
          tester,
          role: MzTableRowRole.data,
        ).firstWhere((r) => r.index == 2);
        await tester.longPressAt(
          row.localToGlobal(Offset(50, row.size.height / 2)),
        );
        await tester.pump();
        expect(long, hasLength(1));
        expect(find.text('menu'), findsOneWidget);
      });

      testWidgets('a press dragged down the rows grows the range', (
        tester,
      ) async {
        await h.pump(
          tester,
          gestures: MzTableGestures(onRowTap: (_) => .forwarded),
        );
        RenderMzTableRow rowAt(int i) => rowsOf(
          tester,
          role: MzTableRowRole.data,
        ).firstWhere((r) => r.index == i);
        final from = rowAt(1);
        // A mouse: the scrolls take no mouse drag (their drag devices), so
        // the press's drag wins the arena, as a text selection drag does.
        final gesture = await tester.startGesture(
          from.localToGlobal(Offset(50, from.size.height / 2)),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        final to = rowAt(3);
        await gesture.moveTo(to.localToGlobal(Offset(150, to.size.height / 2)));
        await tester.pump();
        await gesture.up();
        await tester.pump();
        expect(h.controller.range.range, const MzCellRange(1, 'a', 3, 'b'));
        expect(h.cursor, hasLength(1));
        await tester.pump(kDoubleTapTimeout);
      });
    });

    group('one drag, one gesture: the press drag or a scroll', () {
      Future<(ScrollController, ScrollController)> pumpScrolling(
        WidgetTester tester,
      ) async {
        final vertical = ScrollController();
        final horizontal = ScrollController();
        addTearDown(vertical.dispose);
        addTearDown(horizontal.dispose);
        await pumpApp(
          tester,
          SizedBox(
            width: 200,
            height: 300,
            child: MzTable.builder(
              rowCount: 60,
              rowKey: (i) => 'k$i',
              indexOfRowKey: (key) => int.parse((key as String).substring(1)),
              columns: keysColumns,
              itemExtent: 30,
              controller: h.controller,
              verticalDetails: ScrollableDetails.vertical(controller: vertical),
              horizontalDetails: ScrollableDetails.horizontal(
                controller: horizontal,
              ),
              navigation: MzTableNavigation.cells(
                onCursorChanged: h.cursor.add,
              ),
              selection: MzTableSelection.cells(onRangeChanged: h.ranges.add),
            ),
          ),
        );
        return (vertical, horizontal);
      }

      Offset cellOf(WidgetTester tester, int row, double x) {
        final at = rowsOf(
          tester,
          role: MzTableRowRole.data,
        ).firstWhere((r) => r.index == row);
        return at.localToGlobal(Offset(x, at.size.height / 2));
      }

      /// Whether any range reported spans more than one cell.
      bool extended() => h.ranges.any(
        (change) => switch (change.range) {
          final range? =>
            range.anchorRow != range.focusRow ||
                range.anchorColumn != range.focusColumn,
          null => false,
        },
      );

      for (final down in [true, false]) {
        testWidgets(
          'a touch drag ${down ? 'down' : 'sideways'} scrolls the table and '
          'never extends a range',
          (tester) async {
            final (vertical, horizontal) = await pumpScrolling(tester);
            final gesture = await tester.startGesture(cellOf(tester, 2, 50));
            for (var i = 1; i <= 10; i++) {
              await gesture.moveBy(
                down ? const Offset(0, -12) : const Offset(-12, 0),
              );
              await tester.pump();
            }
            await gesture.up();
            await tester.pumpAndSettle();
            expect(
              down ? vertical.offset : horizontal.offset,
              greaterThan(0),
              reason: 'the scroll won the drag',
            );
            expect(extended(), isFalse, reason: 'no range grew');
            final range = h.controller.range.range;
            expect(
              range == null ||
                  (range.anchorRow == range.focusRow &&
                      range.anchorColumn == range.focusColumn),
              isTrue,
            );
          },
        );
      }

      testWidgets('a mouse drag extends the range and scrolls nothing', (
        tester,
      ) async {
        final (vertical, horizontal) = await pumpScrolling(tester);
        final gesture = await tester.startGesture(
          cellOf(tester, 1, 50),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        await gesture.moveTo(cellOf(tester, 4, 150));
        await tester.pump();
        await gesture.up();
        await tester.pumpAndSettle();
        expect(h.controller.range.range, const MzCellRange(1, 'a', 4, 'b'));
        expect(extended(), isTrue);
        expect(vertical.offset, 0);
        expect(horizontal.offset, 0);
      });
    });

    // The keys' box wraps itself in the settings' widgets (the keys' Focus
    // and Shortcuts, the menu anchor); its anchor key stays at one depth, so
    // turning them on and off rebuilds it in place.
    for (final sliver in [false, true]) {
      testWidgets('${sliver ? 'sliver' : 'box'}: the navigation and the '
          'context menu turned on and off', (tester) async {
        Widget table({required bool keys, required bool menu}) {
          final columns = testColumns(more: 1);
          final navigation = keys ? const MzTableNavigation.cells() : null;
          const editing = MzTableEditing();
          Widget build(BuildContext context, MzTableContextMenuDetails d) =>
              const SizedBox();
          return sliver
              ? CustomScrollView(
                  slivers: [
                    MzSliverTable.builder(
                      rowCount: 5,
                      rowKey: (i) => i,
                      columns: columns,
                      navigation: navigation,
                      editing: editing,
                      contextMenuBuilder: menu ? build : null,
                    ),
                  ],
                )
              : MzTable.builder(
                  rowCount: 5,
                  rowKey: (i) => i,
                  columns: columns,
                  navigation: navigation,
                  editing: editing,
                  contextMenuBuilder: menu ? build : null,
                );
        }

        for (final (keys, menu) in [
          (false, false),
          (true, false),
          (true, true),
          (false, true),
          (false, false),
          (true, true),
          (false, false),
        ]) {
          await pumpApp(tester, table(keys: keys, menu: menu));
          expect(tester.takeException(), isNull, reason: '$keys $menu');
        }
      });
    }
  });
  group('mz_table_keys_cost_test', () {
    for (final sliver in [false, true]) {
      for (final keyed in [true, false]) {
        final form =
            '${sliver ? 'sliver' : 'box'}, '
            '${keyed ? 'keyed' : 'unkeyed'}';

        Future<_S1Table> mount(WidgetTester tester) =>
            _s1Mount(tester, sliver: sliver, keyed: keyed);

        testWidgets('$form: a click costs O(visible)', (tester) async {
          final table = await mount(tester);
          await _s1ExpectVisible(
            tester,
            table,
            run: () => click(tester, clickOtherAt),
          );
        });

        for (final (name, k) in [
          ('arrow down', LogicalKeyboardKey.arrowDown),
          ('arrow up', LogicalKeyboardKey.arrowUp),
          ('arrow right', LogicalKeyboardKey.arrowRight),
          ('tab', LogicalKeyboardKey.tab),
        ]) {
          testWidgets('$form: $name costs O(visible)', (tester) async {
            final table = await mount(tester);
            await _s1ExpectVisible(tester, table, run: () => key(tester, k));
          });
        }

        testWidgets('$form: ctrl+end costs O(visible)', (tester) async {
          final table = await mount(tester);
          await _s1ExpectVisible(
            tester,
            table,
            run: () => ctrl(tester, LogicalKeyboardKey.end),
          );
          await tester.pumpAndSettle();
          expect(
            table.down.position.pixels,
            table.down.position.maxScrollExtent,
            reason: 'Ctrl+End reveals the last row',
          );
        });

        testWidgets('$form: a jump away from the cursor, then a key, costs '
            'O(visible)', (tester) async {
          final table = await mount(tester);
          await _s1ExpectVisible(
            tester,
            table,
            setUp: () async => table.down.jumpTo(50000 * rowH),
            run: () => key(tester, LogicalKeyboardKey.arrowDown),
          );
        });

        testWidgets('$form: shift+down costs O(visible)', (tester) async {
          final table = await mount(tester);
          await _s1ExpectVisible(
            tester,
            table,
            run: () => shift(tester, LogicalKeyboardKey.arrowDown),
          );
        });

        testWidgets('$form: select all costs O(visible)', (tester) async {
          final table = await mount(tester);
          await _s1ExpectVisible(
            tester,
            table,
            run: () => ctrl(tester, LogicalKeyboardKey.keyA),
          );
        });

        testWidgets('$form: a copy of a 3 x 3 range costs O(visible)', (
          tester,
        ) async {
          final table = await mount(tester);
          await _s1ExpectVisible(
            tester,
            table,
            setUp: () async {
              for (final k in [
                LogicalKeyboardKey.arrowDown,
                LogicalKeyboardKey.arrowDown,
                LogicalKeyboardKey.arrowRight,
                LogicalKeyboardKey.arrowRight,
              ]) {
                await shift(tester, k);
                await tester.pump();
              }
            },
            run: () => ctrl(tester, LogicalKeyboardKey.keyC),
          );
        });
      }
    }
  });
  group('mz_table_keys_escape_test', () {
    setUp(() => _s2Names = [for (var i = 0; i < 60; i++) 'n$i']);

    testWidgets('Escape keeps the focused cell: the next arrow moves from it', (
      tester,
    ) async {
      final controller = _s2Controller();
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: Align(
              alignment: Alignment.topLeft,
              child: _s2Table(controller),
            ),
          ),
        ),
      );
      await tester.tapAt(cellRect(tester, dataRow(2), 'name')!.center);
      await tester.pump();
      expect(controller.cursor.value?.isRow(2, 2), isTrue);
      // Far enough down that a jump to the first row scrolls.
      for (var i = 0; i < 20; i++) {
        await _s2Key(tester, LogicalKeyboardKey.arrowDown);
      }
      expect(controller.cursor.value?.row, 22);
      final offset = _s2Rows(tester).pixels;
      expect(offset, greaterThan(0));

      await _s2Key(tester, LogicalKeyboardKey.escape);
      expect(controller.cursor.value?.row, 22);
      expect(controller.cursor.value?.column, 'name');
      await _s2Key(tester, LogicalKeyboardKey.arrowDown);
      expect(controller.cursor.value?.row, 23);
      expect(_s2Rows(tester).pixels, greaterThanOrEqualTo(offset));
    });

    testWidgets('Escape on a focused cell closes the dialog around the table', (
      tester,
    ) async {
      final controller = _s2Controller();
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (context) =>
                    Dialog(child: Material(child: _s2Table(controller))),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tapAt(cellRect(tester, dataRow(1), 'id')!.center);
      await tester.pump();
      expect(controller.cursor.value?.row, 1);
      expect(controller.cursor.value?.column, 'id');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
    });

    testWidgets('Escape without a focused cell focuses none', (tester) async {
      final controller = _s2Controller();
      final node = FocusNode();
      addTearDown(node.dispose);
      var bubbled = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.escape): () =>
                    bubbled++,
              },
              child: Align(
                alignment: Alignment.topLeft,
                child: _s2Table(controller, focusNode: node),
              ),
            ),
          ),
        ),
      );
      node.requestFocus();
      await tester.pump();
      expect(controller.cursor.value, isNull);
      await _s2Key(tester, LogicalKeyboardKey.escape);
      expect(controller.cursor.value, isNull);
      expect(bubbled, 1);
    });

    testWidgets('Escape closes what is open beside the table before it drops '
        'the ranges', (tester) async {
      final controller = _s2Controller();
      final beside = _Beside();
      var left = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.escape): () => left++,
              },
              child: Actions(
                actions: {MzDismissIntent: beside},
                child: Align(
                  alignment: Alignment.topLeft,
                  child: _s2Table(
                    controller,
                    selection: const MzTableSelection.cells(),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tapAt(cellRect(tester, dataRow(1), 'name')!.center);
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
      await _s2Key(tester, LogicalKeyboardKey.arrowDown);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
      final ranges = controller.range.ranges;
      expect(ranges.single.anchorRow, 1);
      expect(ranges.single.focusRow, 2);

      beside
        ..isOpen = true
        ..takesKey = false;
      await _s2Key(tester, LogicalKeyboardKey.escape);
      expect((beside.isOpen, left), (true, 1));
      expect(controller.range.ranges, ranges);

      beside.takesKey = true;
      await _s2Key(tester, LogicalKeyboardKey.f2);
      expect(find.byType(EditableText), findsOneWidget);
      await _s2Key(tester, LogicalKeyboardKey.escape);
      expect(find.byType(EditableText), findsNothing);
      expect((beside.isOpen, left), (true, 1));

      await _s2Key(tester, LogicalKeyboardKey.escape);
      expect((beside.isOpen, left), (false, 1));
      expect(controller.range.ranges, ranges);

      await _s2Key(tester, LogicalKeyboardKey.escape);
      expect(controller.range.ranges, isNot(ranges));
      expect(left, 1);
      await _s2Key(tester, LogicalKeyboardKey.escape);
      expect(left, 2);
    });

    for (final clicked in ['id', null]) {
      testWidgets('Escape in a control of a cell gives the keyboard back to '
          'the table, ${clicked == null ? 'without a focused cell' : 'with '
                    'the focused cell elsewhere'}', (tester) async {
        final controller = _s2Controller();
        final beside = _Beside()..isOpen = true;
        final (table, control) = (FocusNode(), FocusNode());
        addTearDown(table.dispose);
        addTearDown(control.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: Material(
              child: Actions(
                actions: {MzDismissIntent: beside},
                child: MzTable.builder(
                  rowCount: 4,
                  rowKey: (i) => i,
                  controller: controller,
                  focusNode: table,
                  columns: [
                    ..._s2Columns,
                    MzColumn(
                      id: 'control',
                      width: const MzColumnWidth.fixed(100),
                      cellBuilder: (_, cell) => TextButton(
                        focusNode: cell.row == 3 ? control : null,
                        onPressed: () {},
                        child: Text('do ${cell.row}'),
                      ),
                    ),
                  ],
                  navigation: const MzTableNavigation.cells(),
                ),
              ),
            ),
          ),
        );
        if (clicked != null) {
          await tester.tapAt(cellRect(tester, dataRow(1), clicked)!.center);
          await tester.pump(kDoubleTapTimeout);
        }
        final cursor = controller.cursor.value;
        expect(cursor?.column, clicked);
        control.requestFocus();
        await tester.pump();

        await _s2Key(tester, LogicalKeyboardKey.escape);
        expect((table.hasPrimaryFocus, beside.isOpen), (true, true));
        expect(controller.cursor.value, cursor);
        await _s2Key(tester, LogicalKeyboardKey.escape);
        expect(beside.isOpen, isFalse);
      });
    }

    testWidgets('Escape held down does one thing, and the app around hears '
        'nothing of the rest', (tester) async {
      final controller = _s2Controller();
      final beside = _Beside();
      final (table, control) = (FocusNode(), FocusNode());
      addTearDown(table.dispose);
      addTearDown(control.dispose);
      var left = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.escape): () => left++,
              },
              child: Actions(
                actions: {MzDismissIntent: beside},
                child: MzTable.builder(
                  rowCount: 4,
                  rowKey: (i) => i,
                  controller: controller,
                  focusNode: table,
                  columns: [
                    ..._s2Columns,
                    MzColumn(
                      id: 'choice',
                      width: const MzColumnWidth.fixed(150),
                      type: MzColumnType.choice<String>(
                        value: (_) => 'open',
                        options: const ['open', 'closed'],
                        editable: true,
                      ),
                    ),
                    MzColumn(
                      id: 'control',
                      width: const MzColumnWidth.fixed(100),
                      cellBuilder: (_, cell) => TextButton(
                        focusNode: cell.row == 3 ? control : null,
                        onPressed: () {},
                        child: Text('do ${cell.row}'),
                      ),
                    ),
                  ],
                  navigation: const MzTableNavigation.cells(),
                  selection: const MzTableSelection.cells(),
                  editing: const MzTableEditing(mode: MzEditMode.row),
                ),
              ),
            ),
          ),
        ),
      );
      Future<void> press(String column) async {
        await tester.tapAt(cellRect(tester, dataRow(1), column)!.center);
        await tester.pump(kDoubleTapTimeout);
      }

      beside.isOpen = true;
      control.requestFocus();
      await tester.pump();
      await _s2HoldEscape(tester);
      expect((table.hasPrimaryFocus, beside.isOpen, left), (true, true, 0));

      await press('choice');
      await _s2Key(tester, LogicalKeyboardKey.f2);
      await tester.pumpAndSettle();
      expect(find.text('closed'), findsOneWidget);
      await _s2HoldEscape(tester);
      await tester.pumpAndSettle();
      expect(find.text('closed'), findsNothing);
      expect(controller.cursor.value?.active, isTrue);

      await _s2HoldEscape(tester);
      expect(controller.cursor.value?.active, isFalse);
      expect((beside.isOpen, left), (true, 0));

      await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
      await _s2Key(tester, LogicalKeyboardKey.arrowDown);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
      final ranges = controller.range.ranges;
      await _s2HoldEscape(tester);
      expect((beside.isOpen, left), (false, 0));
      expect(controller.range.ranges, ranges);
      await _s2HoldEscape(tester);
      expect(controller.range.ranges, isNot(ranges));
      expect(left, 0);
      await _s2HoldEscape(tester);
      expect(left, 1);
    });

    testWidgets('Escape that ends the drag of a row does nothing else', (
      tester,
    ) async {
      final controller = _s2Controller();
      final beside = _Beside()..isOpen = true;
      final moves = <Object>[];
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: Material(
              child: Actions(
                actions: {MzDismissIntent: beside},
                child: Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: 400,
                    height: 300,
                    child: MzTable.builder(
                      rowCount: 10,
                      rowKey: (i) => i,
                      controller: controller,
                      columns: _s2Columns,
                      navigation: const MzTableNavigation.cells(),
                      rowReordering: MzRowReordering(onReorder: moves.add),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tapAt(cellRect(tester, dataRow(1), 'name')!.center);
      await tester.pump(kDoubleTapTimeout);
      final finger = await tester.startGesture(
        cellRect(tester, dataRow(3), 'name')!.center,
      );
      await tester.pump(kLongPressTimeout + kPressTimeout);
      final rows = tester.state<MzSliverState>(find.byType(MzSliver));
      expect(rows.isDragging, isTrue);
      await finger.moveBy(const Offset(0, 80));
      await tester.pump();
      await _s2HoldEscape(tester);
      expect(rows.isDragging, isFalse);
      expect(beside.isOpen, isTrue);
      await finger.up();
      await tester.pumpAndSettle();
      expect((moves.last as MzRowReorderEnd).cancelled, isTrue);
      await _s2Key(tester, LogicalKeyboardKey.escape);
      expect(beside.isOpen, isFalse);
    });

    for (final focused in [true, false]) {
      testWidgets('Escape held down ends the resize of a column and nothing '
          'else ${focused ? 'with' : 'without'} the focus', (tester) async {
        final controller = _s2Controller();
        final beside = _Beside()..isOpen = true;
        var left = 0;
        await tester.pumpWidget(
          MaterialApp(
            home: Material(
              child: CallbackShortcuts(
                bindings: {
                  const SingleActivator(LogicalKeyboardKey.escape): () =>
                      left++,
                },
                child: Focus(
                  autofocus: true,
                  child: Actions(
                    actions: {MzDismissIntent: beside},
                    child: SizedBox(
                      width: 400,
                      height: 300,
                      child: MzTable.builder(
                        rowCount: 10,
                        rowKey: (i) => i,
                        controller: controller,
                        columns: [
                          MzColumn(
                            id: 'name',
                            width: const MzColumnWidth.resizable(150),
                            text: (i) => _s2Names[i],
                          ),
                        ],
                        navigation: const MzTableNavigation.cells(),
                        columnResizing: MzColumnResizing(onResize: (_) {}),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        if (focused) {
          await tester.tapAt(cellRect(tester, dataRow(1), 'name')!.center);
          await tester.pump(kDoubleTapTimeout);
        }
        final name = cellRect(tester, headerRow(), 'name')!;
        final drag = await tester.startGesture(
          name.centerRight - const Offset(1, 0),
          kind: PointerDeviceKind.mouse,
        );
        await drag.moveBy(const Offset(40, 0));
        await tester.pump();
        expect(controller.client!.hasActiveDrag, isTrue);
        await _s2HoldEscape(tester);
        expect(controller.client!.hasActiveDrag, isFalse);
        expect((beside.isOpen, left), (true, 0));
        await drag.up();
        await tester.pump();
        expect(cellRect(tester, headerRow(), 'name'), name);
        await _s2Key(tester, LogicalKeyboardKey.escape);
        expect((beside.isOpen, left), focused ? (false, 0) : (true, 1));
      });
    }

    testWidgets('Escape still drops a row edit validateRow rejected', (
      tester,
    ) async {
      final controller = _s2Controller();
      _s2Names = ['a', 'b'];
      // The app keeps the refused row staged and hands it back.
      final app = EditApp(mode: MzEditMode.row);
      addTearDown(app.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 400,
                height: 300,
                child: app.listen(
                  () => MzTable.builder(
                    rowCount: 2,
                    rowKey: (i) => i,
                    controller: controller,
                    columns: _s2Columns,
                    navigation: const MzTableNavigation.cells(),
                    editing: MzTableEditing(
                      mode: MzEditMode.row,
                      validateRow: (row, values) =>
                          values['name'] == 'bad' ? 'Bad' : null,
                      onEdit: app.onEdit,
                      pending: app.pending,
                      errors: app.errors,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tapAt(cellRect(tester, dataRow(0), 'name')!.center);
      await tester.pump();
      await _s2Key(tester, LogicalKeyboardKey.enter);
      await tester.pump();
      await tester.enterText(find.byType(EditableText), 'bad');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      await tester.pump();
      expect(app.valueOf(0, 'name'), 'bad');
      expect(app.rowEnds.single.validation!.message, 'Bad');
      expect(controller.cursor.value?.row, 0);
      expect(controller.cursor.value?.column, 'name');
      await _s2Key(tester, LogicalKeyboardKey.escape);
      expect(app.rowEnds.last.cancelled, isTrue);
      expect(app.isEmpty, isTrue);
      expect(controller.cursor.value?.row, 0);
      expect(controller.cursor.value?.column, 'name');
      expect(_s2Names[0], 'a');
    });
  });
  group('mz_table_keys_exits_test', () {
    late MzTableController controller;
    late ScrollController horizontal;
    setUp(() {
      controller = MzTableController();
      horizontal = ScrollController();
    });
    tearDown(() {
      controller.dispose();
      horizontal.dispose();
    });

    final columns = [
      for (var c = 0; c < 8; c++)
        MzColumn(
          id: 'c$c',
          title: 'C$c',
          width: const MzColumnWidth.fixed(120),
          text: (i) => 'r$i c$c',
        ),
    ];

    Future<void> pump(
      WidgetTester tester, {
      bool cells = false,
      List<MzColumnNode>? editable,
      MzEditMode editMode = MzEditMode.cell,
      ValueChanged<MzCellEditEvent>? onEdit,
    }) => tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextButton(
                key: _s3Before,
                onPressed: () {},
                child: const Text('b'),
              ),
              SizedBox(
                width: 400,
                height: 300,
                child: MzTableTheme.merge(
                  data: const MzTableThemeData(dataRowHeight: 40),
                  child: MzTable.builder(
                    rowCount: 50,
                    rowKey: (row) => row,
                    indexOfRowKey: (key) => key as int,
                    controller: controller,
                    horizontalDetails: ScrollableDetails.horizontal(
                      controller: horizontal,
                    ),
                    columns: editable ?? columns,
                    editing: cells
                        ? MzTableEditing(mode: editMode, onEdit: onEdit)
                        : null,
                    navigation: cells
                        ? const MzTableNavigation.cells()
                        : const MzTableNavigation.rows(),
                  ),
                ),
              ),
              TextButton(
                key: _s3After,
                onPressed: () {},
                child: const Text('a'),
              ),
            ],
          ),
        ),
      ),
    );

    bool focusIn(Key key) {
      final focus = FocusManager.instance.primaryFocus?.context;
      if (focus == null) return false;
      var found = focus.widget.key == key;
      (focus as Element).visitAncestorElements((e) {
        if (e.widget.key == key) found = true;
        return !found;
      });
      return found;
    }

    bool inTable() {
      final focus = FocusManager.instance.primaryFocus?.context;
      if (focus == null) return false;
      return focus.widget is MzTable ||
          focus.findAncestorWidgetOfExactType<MzTable>() != null;
    }

    Future<void> press(
      WidgetTester tester,
      LogicalKeyboardKey key, {
      bool shift = false,
    }) async {
      if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(key);
      if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
    }

    Future<void> tabIntoTable(WidgetTester tester) async {
      await pump(tester);
      await press(tester, LogicalKeyboardKey.tab);
      expect(focusIn(_s3Before), isTrue);
      await press(tester, LogicalKeyboardKey.tab);
      expect(inTable(), isTrue);
    }

    double sideways(WidgetTester tester) => horizontal.offset;

    group('row mode', () {
      for (final focusRow in [false, true]) {
        testWidgets('Left and Right keep the focus in the table and scroll the '
            'columns${focusRow ? ' (a focused row)' : ''}', (tester) async {
          await tabIntoTable(tester);
          if (focusRow) await press(tester, LogicalKeyboardKey.arrowDown);
          await press(tester, LogicalKeyboardKey.arrowRight);
          expect(inTable(), isTrue);
          expect(sideways(tester), greaterThan(0));
          await press(tester, LogicalKeyboardKey.arrowRight);
          await press(tester, LogicalKeyboardKey.arrowLeft);
          await press(tester, LogicalKeyboardKey.arrowLeft);
          await press(tester, LogicalKeyboardKey.arrowLeft);
          expect(inTable(), isTrue);
          expect(sideways(tester), 0);
        });
      }

      testWidgets('Right reaches the last column and stays there', (
        tester,
      ) async {
        await tabIntoTable(tester);
        for (var i = 0; i < 12; i++) {
          await press(tester, LogicalKeyboardKey.arrowRight);
        }
        expect(inTable(), isTrue);
        // 8 columns of 120 in 400.
        expect(sideways(tester), 960 - 400);
      });
    });

    group('cell mode', () {
      Future<void> intoCells(WidgetTester tester) async {
        await pump(tester, cells: true);
        await press(tester, LogicalKeyboardKey.tab);
        await press(tester, LogicalKeyboardKey.tab);
        expect(inTable(), isTrue);
        await press(tester, LogicalKeyboardKey.arrowDown);
        await press(tester, LogicalKeyboardKey.arrowRight);
        await press(tester, LogicalKeyboardKey.tab);
        expect(inTable(), isTrue, reason: 'Tab moves between cells');
      }

      Future<void> controlTab(WidgetTester tester, {bool shift = false}) async {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await press(tester, LogicalKeyboardKey.tab, shift: shift);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();
      }

      testWidgets('Control+Tab leaves the table forward', (tester) async {
        await intoCells(tester);
        await controlTab(tester);
        expect(inTable(), isFalse);
        expect(focusIn(_s3After), isTrue);
      }, variant: _s3Platforms);

      testWidgets('Control+Shift+Tab leaves the table backward', (
        tester,
      ) async {
        await intoCells(tester);
        await controlTab(tester, shift: true);
        expect(inTable(), isFalse);
        expect(focusIn(_s3Before), isTrue);
      }, variant: _s3Platforms);

      for (final mode in [MzEditMode.cell, MzEditMode.row]) {
        for (final shift in [false, true]) {
          testWidgets('${mode.name} edit: Control+${shift ? 'Shift+' : ''}Tab '
              'in an open editor leaves the table, keeping the text', (
            tester,
          ) async {
            final written = <(int, Object, Object?)>[];
            final editable = [
              for (var c = 0; c < 3; c++)
                MzColumn(
                  id: 'e$c',
                  title: 'E$c',
                  width: const MzColumnWidth.fixed(120),
                  text: (i) => 'r$i e$c',
                  editor: textEditor,
                ),
            ];
            await pump(
              tester,
              cells: true,
              editable: editable,
              editMode: mode,
              onEdit: onCommit(
                (edit) => written.add((edit.row, edit.columnId, edit.value)),
                mode: mode,
                also: (event) {
                  if (event is MzRowEditEnd && !event.cancelled) {
                    for (final MapEntry(:key, :value) in event.values.entries) {
                      written.add((event.row, key, value));
                    }
                  }
                },
              ),
            );
            controller.cursor.value = const MzCellPosition(
              row: 2,
              rowKey: 2,
              column: 'e1',
              active: true,
            );
            await tester.pumpAndSettle();
            await tester.enterText(find.byType(EditableText), 'typed');
            await controlTab(tester, shift: shift);
            expect(inTable(), isFalse);
            expect(focusIn(shift ? _s3Before : _s3After), isTrue);
            expect(controller.cursor.value?.active ?? false, isFalse);
            expect(written, [(2, 'e1', 'typed')]);
          });
        }
      }
    });
  });
  group('mz_table_keys_focus_guard_test', () {
    testWidgets('a text field inside a cell keeps its keys under row mode', (
      tester,
    ) async {
      final controller = MzTableController();
      addTearDown(controller.dispose);
      await pumpKeys(
        tester,
        MzTable.builder(
          rowCount: 3,
          rowKey: (i) => i,
          controller: controller,
          columns: const [
            MzColumn(
              id: 'field',
              width: MzColumnWidth.fixed(200),
              cellBuilder: _s4Field,
            ),
          ],
          navigation: const MzTableNavigation.rows(),
          selection: const MzTableSelection.cells(),
        ),
        width: 400,
      );
      await tester.tap(find.byKey(const ValueKey('field-1')));
      await tester.pump();
      await tester.enterText(find.byKey(const ValueKey('field-1')), 'ab');
      controller.cursor.focusCell(1, null, rowKey: 1);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      // The table neither moved its focused row nor took the space.
      expect(controller.cursor.value?.rowKey, 1);
      expect(controller.range.isEmpty, isTrue);
      expect(
        tester
            .state<EditableTextState>(find.byType(EditableText).first)
            .textEditingValue
            .selection
            .baseOffset,
        lessThanOrEqualTo(2),
      );
    });
  });
  group('mz_table_keys_focus_visible_test', () {
    testWidgets('Tab into the rows shows where the keyboard focus is', (
      tester,
    ) async {
      const key = ValueKey('table');
      await pumpTable(
        tester,
        Column(
          children: [
            TextButton(onPressed: () {}, child: const Text('before')),
            Expanded(
              child: RepaintBoundary(
                key: key,
                child: MzTable.builder(
                  rowCount: people.length,
                  rowKey: (i) => people[i].id,
                  columns: personColumns(),
                  navigation: const MzTableNavigation.cells(),
                ),
              ),
            ),
          ],
        ),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.tab); // the button
      await tester.pump();
      final before = await _s5Shot(tester, key);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab); // the table
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      // The table holds the keyboard focus now.
      expect(
        FocusManager.instance.primaryFocus!.context!
            .findAncestorWidgetOfExactType<MzTable>(),
        isNotNull,
      );
      final after = await _s5Shot(tester, key);
      // Control: an arrow key focuses a cell, which does paint its ring.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      final arrowed = await _s5Shot(tester, key);
      expect(listEquals(after, arrowed), isFalse, reason: 'control');
      expect(
        listEquals(before, after),
        isFalse,
        reason:
            'the table took the keyboard focus but painted no focus '
            'indicator (no focused cell, row or table outline)',
      );
    });
  });
  group('mz_table_keys_row_focus_test', () {
    late MzTableController controller;
    setUp(() => controller = MzTableController());
    tearDown(() => controller.dispose());

    group('Ctrl+A with row selection', () {
      for (final scope in MzSelectAllScope.values) {
        testWidgets('selects the rows (${scope.name})', (tester) async {
          final changes = <MzRowSelectionChange>[];
          await pumpTable(
            tester,
            MzTable.builder(
              rowCount: 4,
              rowKey: (i) => 'r$i',
              columns: _s6Cols,
              controller: controller,
              navigation: const MzTableNavigation.cells(),
              selection: MzTableSelection.rows(
                selected: MzSelectedRows.none,
                selectAll: scope,
                onChanged: changes.add,
              ),
            ),
          );
          await tester.tapAt(cellRect(tester, dataRow(1), 'a')!.center);
          await tester.pump();
          changes.clear();
          await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
          await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
          await tester.pump();
          expect(controller.range.ranges, isEmpty, reason: 'no cells');
          final change = changes.single;
          expect(change.cause, SelectionChangedCause.keyboard);
          expect(change.scope, scope);
          expect(
            change.applyTo(MzSelectedRows.none),
            scope == MzSelectAllScope.all
                ? const MzSelectedRows.allExcept()
                : const MzSelectedRows({'r0', 'r1', 'r2', 'r3'}),
          );
        });
      }

      testWidgets('single selection: Ctrl+A selects nothing', (tester) async {
        final changes = <MzRowSelectionChange>[];
        await pumpTable(
          tester,
          MzTable.builder(
            rowCount: 4,
            rowKey: (i) => 'r$i',
            columns: _s6Cols,
            controller: controller,
            navigation: const MzTableNavigation.cells(),
            selection: MzTableSelection.rows(
              selected: MzSelectedRows.none,
              mode: MzSelectionMode.single,
              onChanged: changes.add,
            ),
          ),
        );
        await tester.tapAt(cellRect(tester, dataRow(1), 'a')!.center);
        await tester.pump();
        changes.clear();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
        expect(changes, isEmpty);
        expect(controller.range.ranges, isEmpty);
      });
    });

    group('a focused row the app removes', () {
      late _S6Rows rows;
      late StateSetter update;

      Future<void> pump(
        WidgetTester tester,
        List<String> names, {
        MzTableNavigation navigation = const MzTableNavigation.cells(),
      }) async {
        rows = _S6Rows(names);
        final columns = _s6Named(rows);
        await pumpTable(
          tester,
          StatefulBuilder(
            builder: (context, setState) {
              update = setState;
              return MzTable(
                delegate: rows.delegate,
                columns: columns,
                controller: controller,
                navigation: navigation,
              );
            },
          ),
        );
      }

      Future<void> focus(WidgetTester tester, String name) async {
        final row = rows.names.indexOf(name);
        await tester.tapAt(cellRect(tester, dataRow(row), 'b')!.center);
        await tester.pump();
        expect(controller.cursor.value?.rowKey, name);
      }

      Future<void> remove(WidgetTester tester, String name) async {
        update(() => rows.names = [...rows.names]..remove(name));
        await tester.pump();
      }

      /// The indexes of the rows that show the focus.
      List<int> shown(WidgetTester tester) => [
        for (final row in rowsOf(tester, role: MzTableRowRole.data))
          if (row.cursorMarks?.holdsCursor(row.index, row.rowKey) ?? false)
            row.index,
      ];

      testWidgets('the next row of its group takes the focus', (tester) async {
        await pump(tester, ['G1', 'x', 'y', 'z', 'G2', 'w']);
        await focus(tester, 'y');
        await remove(tester, 'y');
        // The gone key ends the cursor (audit 9, A9-2): 'z', the row in its
        // place, takes it.
        expect(controller.cursor.value?.rowKey, 'z');
        expect(shown(tester), [2]);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        expect(controller.cursor.value?.rowKey, 'w');
        expect(controller.cursor.value?.column, 'b');
      });

      testWidgets('the last row of its group hands it to the row before', (
        tester,
      ) async {
        await pump(tester, ['G1', 'x', 'y', 'G2', 'w']);
        await focus(tester, 'y');
        await remove(tester, 'y');
        expect(shown(tester), [1]);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        // From 'x', the row in its place: Right stays in the row (b is the
        // last column), so the cursor lands on 'x'.
        expect(controller.cursor.value?.rowKey, 'x');
      });

      testWidgets('the last row hands it to the row before', (tester) async {
        await pump(tester, ['x', 'y', 'z']);
        await focus(tester, 'z');
        await remove(tester, 'z');
        expect(shown(tester), [1]);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await tester.pump();
        expect(controller.cursor.value?.rowKey, 'x');
      });

      testWidgets("handsFocusOn off: no row shows the gone row's focus", (
        tester,
      ) async {
        await pump(tester, [
          'x',
          'y',
          'z',
        ], navigation: const MzTableNavigation.cells(handsFocusOn: false));
        await focus(tester, 'y');
        await remove(tester, 'y');
        expect(shown(tester), isEmpty);
      });

      // Legacy's row_gone cases under the index rule: the focus of a gone
      // row stays at its index (a read of the cursor, no layout), however
      // many rows went above it and wherever the view is scrolled.
      testWidgets('rows removed above it: the focus stays at its index', (
        tester,
      ) async {
        await pump(tester, [for (var i = 0; i < 20; i++) 'x$i']);
        await focus(tester, 'x8');
        // Rows 0 to 5 go, and 7 to 9: 'x8' and its neighbours.
        update(
          () => rows.names = [
            for (var i = 0; i < 20; i++)
              if (i == 6 || i > 9) 'x$i',
          ],
        );
        await tester.pump();
        // Index 8 of the rows left: 'x17' takes the cursor (legacy went to
        // 'x10', the row at its place among them, from the delegate's row
        // changes).
        expect(controller.cursor.value?.rowKey, 'x17');
        expect(shown(tester), [8]);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        expect(controller.cursor.value?.rowKey, 'x18');
        expect(controller.cursor.value?.column, 'b');
      });

      testWidgets('scrolled away, the focus stays at its index out of view', (
        tester,
      ) async {
        await pump(tester, [for (var i = 0; i < 300; i++) 'x$i']);
        await focus(tester, 'x2');
        final position =
            tester
                .stateList<ScrollableState>(find.byType(Scrollable))
                .map((s) => s.position)
                .firstWhere((p) => p.axis == Axis.vertical)
              ..jumpTo(3000);
        await tester.pumpAndSettle();
        await remove(tester, 'x2');
        await tester.pumpAndSettle();
        // The view stays, and no row in view shows the focus ('x3', at
        // index 2, takes the cursor out of view; legacy moved it to the
        // first row in view).
        expect(controller.cursor.value?.rowKey, 'x3');
        expect(position.pixels, 3000);
        expect(shown(tester), isEmpty);
        // The next key goes on from index 2 and brings it into view.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
        expect(controller.cursor.value?.rowKey, 'x4');
        expect(shown(tester), [3]);
      });
    });

    testWidgets('row mode: the focused row holds the semantics focus', (
      tester,
    ) async {
      await withSemantics(tester, () async {
        await pumpTable(
          tester,
          MzTable.builder(
            rowCount: 4,
            rowKey: (i) => 'r$i',
            columns: _s6Cols,
            controller: controller,
            navigation: const MzTableNavigation.rows(),
          ),
        );
        await tester.tapAt(cellRect(tester, dataRow(1), 'a')!.center);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        expect(controller.cursor.value?.rowKey, 'r2');
        final focused = <SemanticsNode>[];
        void walk(SemanticsNode node) {
          if (node.getSemanticsData().flagsCollection.isFocused ==
              Tristate.isTrue) {
            focused.add(node);
          }
          node.visitChildren((child) {
            walk(child);
            return true;
          });
        }

        walk(
          tester
              .binding
              .renderViews
              .first
              .owner!
              .semanticsOwner!
              .rootSemanticsNode!,
        );
        expect(focused, hasLength(1));
        // The row's node: its cells (a2, b2) are inside it, none focused.
        final row = focused.single;
        final labels = <String>[];
        row.visitChildren((child) {
          void collect(SemanticsNode n) {
            labels.add(n.label);
            n.visitChildren((c) {
              collect(c);
              return true;
            });
          }

          collect(child);
          return true;
        });
        expect(labels, containsAll(['a2', 'b2']));
      });
    });

    for (final (name, first) in [
      (
        'no width',
        MzColumn(
          id: 'z',
          width: const MzColumnWidth.fixed(0),
          text: (row) => 'z$row',
        ),
      ),
      (
        'minimized',
        MzColumn(
          id: 'z',
          width: const MzColumnWidth.fixed(100),
          minimized: true,
          text: (row) => 'z$row',
        ),
      ),
    ]) {
      testWidgets('row mode: the focus rests past a first column with $name', (
        tester,
      ) async {
        final node = FocusNode();
        addTearDown(node.dispose);
        await pumpTable(
          tester,
          MzTable.builder(
            rowCount: 4,
            rowKey: (i) => 'r$i',
            columns: [first, ..._s6Cols],
            controller: controller,
            focusNode: node,
            navigation: const MzTableNavigation.rows(),
          ),
        );
        node.requestFocus();
        await tester.pump();
        // The first key brings the focus in.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        expect(controller.cursor.value?.column, 'a');
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        expect(controller.cursor.value?.rowKey, isNot('r0'));
        expect(controller.cursor.value?.column, 'a');
        // A press anywhere on a row lands on the same column.
        await tester.tapAt(cellRect(tester, dataRow(2), 'b')!.center);
        await tester.pump();
        expect(controller.cursor.value?.rowKey, 'r2');
        expect(controller.cursor.value?.column, 'a');
      });
    }

    testWidgets('row mode: a row whose focus column refuses is passed over', (
      tester,
    ) async {
      final node = FocusNode();
      addTearDown(node.dispose);
      await pumpTable(
        tester,
        MzTable.builder(
          rowCount: 4,
          rowKey: (i) => 'r$i',
          columns: _s6Cols,
          controller: controller,
          focusNode: node,
          // Row 0 and 1 refuse the focus in column a (b would take it).
          navigation: MzTableNavigation.cells(
            focusMode: MzCellFocusMode.row,
            canActivate: (cell) => cell.row > 1 || cell.column != 'a',
          ),
        ),
      );
      node.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(controller.cursor.value?.rowKey, 'r2');
      expect(controller.cursor.value?.column, 'a');
      // Up: no row above takes it (the keys go on to the header).
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(controller.cursor.value?.rowKey, isNot(anyOf('r0', 'r1')));
    });

    testWidgets('row mode: Left and Right step the columns, wide ones too', (
      tester,
    ) async {
      final node = FocusNode();
      final sideways = ScrollController();
      addTearDown(node.dispose);
      addTearDown(sideways.dispose);
      await pumpTable(
        tester,
        size: const Size(250, 300),
        MzTable.builder(
          rowCount: 4,
          rowKey: (i) => 'r$i',
          columns: [
            for (final (id, width) in [
              ('a', 100.0),
              ('wide', 400.0),
              ('c', 100.0),
            ])
              MzColumn(
                id: id,
                width: MzColumnWidth.fixed(width),
                text: (row) => '$id$row',
              ),
          ],
          controller: controller,
          focusNode: node,
          horizontalDetails: ScrollableDetails.horizontal(controller: sideways),
          navigation: const MzTableNavigation.rows(),
        ),
      );
      node.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      Future<void> press(LogicalKeyboardKey key, {bool shift = false}) async {
        if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(key);
        if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pump();
      }

      // The wide column's end to the right edge, then c's.
      await press(LogicalKeyboardKey.arrowRight);
      expect(sideways.offset, 250);
      await press(LogicalKeyboardKey.arrowRight);
      expect(sideways.offset, 350);
      // Shift steps too: the wide column's start to the left edge.
      await press(LogicalKeyboardKey.arrowLeft, shift: true);
      expect(sideways.offset, 100);
      await press(LogicalKeyboardKey.arrowRight, shift: true);
      expect(sideways.offset, 250);
      expect(controller.cursor.value?.rowKey, 'r0');
    });
  });
  group('mz_table_keys_tap_focus_test', () {
    for (final navigation in [false, true]) {
      testWidgets('a cell tap takes the focus from a filter box '
          '(navigation: $navigation)', (tester) async {
        TestClipboard()
          ..text = 'pasted'
          ..install(tester);
        final pastes = <MzCellPaste>[];
        await tester.pumpWidget(
          MaterialApp(
            home: Material(
              child: SizedBox(
                width: 400,
                height: 300,
                child: MzTable.builder(
                  rowCount: 5,
                  rowKey: (i) => i,
                  itemExtent: 30,
                  columns: [
                    for (var c = 0; c < 3; c++)
                      MzColumn(
                        id: c,
                        width: const MzColumnWidth.fixed(100),
                        filterKind: MzFilterInputKind.text,
                        text: (row) => 'r$row c$c',
                      ),
                  ],
                  navigation: navigation
                      ? const MzTableNavigation.cells()
                      : null,
                  selection: const MzTableSelection.cells(),
                  filtering: MzTableFiltering(onChanged: (_) {}),
                  clipboard: MzTableClipboard(onPaste: pastes.add),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.byType(MzTypedFilterBox).first);
        await tester.pump();
        bool inBox() =>
            FocusManager.instance.primaryFocus?.context
                ?.findAncestorWidgetOfExactType<EditableText>() !=
            null;
        expect(inBox(), isTrue);
        await clipTap(tester, 2, 1);
        await tester.pump(const Duration(milliseconds: 400));
        expect(inBox(), isFalse, reason: 'the table took the focus');
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
        await tester.pump();
        expect(pastes, hasLength(1));
        expect(pastes.single.row, 2);
      });
    }
  });

  group('regressions & coverage', () {
    testWidgets('iOS semantics announces cell and row moves and survives '
        'unmount inside onCursorChanged', (tester) async {
      final semantics = tester.ensureSemantics();
      var rowMode = false;
      var mount = true;
      var unmountOnMove = false;
      late StateSetter rebuild;
      final ctrl = MzTableController();
      addTearDown(ctrl.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: StatefulBuilder(
              builder: (context, setState) {
                rebuild = setState;
                if (!mount) return const SizedBox();
                return SizedBox(
                  width: 300,
                  height: 200,
                  child: MzTable.builder(
                    rowCount: 5,
                    rowKey: (i) => i,
                    controller: ctrl,
                    itemExtent: 30,
                    columns: [
                      MzColumn(
                        id: 'a',
                        title: 'A',
                        width: const MzColumnWidth.fixed(100),
                        text: (i) => 'a$i',
                      ),
                      MzColumn(
                        id: 'b',
                        title: 'B',
                        width: const MzColumnWidth.fixed(100),
                        text: (i) => 'b$i',
                      ),
                    ],
                    navigation: rowMode
                        ? MzTableNavigation.rows(
                            onCursorChanged: (_) {
                              if (unmountOnMove) {
                                rebuild(() => mount = false);
                              }
                            },
                          )
                        : MzTableNavigation.cells(
                            onCursorChanged: (_) {
                              if (unmountOnMove) {
                                rebuild(() => mount = false);
                              }
                            },
                          ),
                    selection: MzTableSelection.rows(
                      selected: const MzSelectedRows({1}),
                      onChanged: (_) {},
                      checkboxColumn: const MzCheckboxColumn(),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      );
      await tester.tapAt(const Offset(100, 50));
      await tester.pump();
      tester.takeAnnouncements();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(tester.takeAnnouncements(), isNotEmpty);

      // Switch to row mode: announces row text & selected state.
      rebuild(() => rowMode = true);
      await tester.pump();
      tester.takeAnnouncements();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(tester.takeAnnouncements(), isNotEmpty);

      // Unmount inside onCursorChanged: no crash during announcement.
      unmountOnMove = true;
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(mount, isFalse);
      expect(tester.takeException(), isNull);
      semantics.dispose();
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('detail row navigation enters and leaves detail via arrows '
        'and Tab/Shift+Tab', (tester) async {
      final ctrl = MzTableController();
      addTearDown(ctrl.dispose);
      await pumpApp(
        tester,
        SizedBox(
          width: 300,
          height: 300,
          child: MzTable.builder(
            rowCount: 4,
            rowKey: (i) => i,
            controller: ctrl,
            itemExtent: 30,
            columns: [
              for (final id in ['a', 'b'])
                MzColumn(
                  id: id,
                  width: const MzColumnWidth.fixed(100),
                  text: (i) => '$id$i',
                ),
            ],
            navigation: const MzTableNavigation.cells(),
            rowDetails: MzRowDetails(
              expanded: const {0},
              onExpansionChanged: (_) {},
              builder: (context, row) => SizedBox(
                height: 40,
                child: TextButton(onPressed: () {}, child: Text('Detail $row')),
              ),
            ),
          ),
        ),
      );
      await clipTap(tester, 0, 0);
      await tester.pump();
      expect(ctrl.cursor.value?.row, 0);
      // Down from row 0 enters detail area.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(find.text('Detail 0'), findsOneWidget);
      // Down leaves detail forward to row 1.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(ctrl.cursor.value?.row, 1);
      // Up from row 1 enters detail 0 from bottom.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      // Up leaves detail backward to row 0.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(ctrl.cursor.value?.row, 0);
      // Tab across row 0 cells enters detail 0, then Tab leaves to row 1.
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(ctrl.cursor.value?.row, 1);
      // Shift+Tab from row 1 col 0 enters detail 0, then leaves to row 0 last.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(ctrl.cursor.value?.row, 0);
    });

    testWidgets(
      'MzEditCellIntent for another cell commits open edit and resolves '
      'target row cleanly',
      (tester) async {
        final ctrl = MzTableController();
        addTearDown(ctrl.dispose);
        final edits = <MzCellEditEvent>[];
        await pumpTable(
          tester,
          MzTable.builder(
            controller: ctrl,
            autofocus: true,
            rowCount: 4,
            rowKey: (i) => 'k$i',
            itemExtent: 32,
            navigation: const MzTableNavigation.cells(),
            editing: MzTableEditing(onEdit: edits.add),
            columns: [
              MzColumn(
                id: 'a',
                title: 'A',
                width: const MzColumnWidth.fixed(120),
                text: (i) => 'a$i',
                editor: (c, cell, d) => MzCellTextEditor(cell: cell, draft: d),
              ),
              MzColumn(
                id: 'b',
                title: 'B',
                width: const MzColumnWidth.fixed(120),
                text: (i) => 'b$i',
                editor: (c, cell, d) => MzCellTextEditor(cell: cell, draft: d),
              ),
            ],
          ),
        );
        // Focus (0, a), start editing, type, then edit (1, b) via intent.
        await tester.tapAt(cellRect(tester, dataRow(0), 'a')!.center);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.f2);
        await tester.pump();
        await tester.enterText(find.byType(EditableText), 'changed');
        await tester.pump();
        final ctx = tester.element(find.byType(EditableText));
        Actions.maybeInvoke(
          ctx,
          const MzEditCellIntent(
            cell: MzTableVicinity(row: 1, rowKey: 'k1', column: 'b'),
          ),
        );
        await tester.pumpAndSettle();
        expect(edits.whereType<MzCellEditEnd>(), isNotEmpty);
        expect(ctrl.cursor.value?.row, 1);
        expect(ctrl.cursor.value?.column, 'b');
      },
    );

    testWidgets(
      'leaving detail when original column became non-focusable advances to '
      'next focusable cell',
      (tester) async {
        final ctrl = MzTableController();
        addTearDown(ctrl.dispose);
        var allowA = true;
        late StateSetter rebuild;
        await pumpApp(
          tester,
          SizedBox(
            width: 300,
            height: 300,
            child: StatefulBuilder(
              builder: (context, setState) {
                rebuild = setState;
                return MzTable.builder(
                  rowCount: 1,
                  rowKey: (i) => i,
                  controller: ctrl,
                  itemExtent: 30,
                  columns: [
                    for (final id in ['a', 'b'])
                      MzColumn(
                        id: id,
                        width: const MzColumnWidth.fixed(100),
                        text: (i) => '$id$i',
                      ),
                  ],
                  navigation: MzTableNavigation.cells(
                    canActivate: (c) => allowA || c.column != 'a',
                  ),
                  rowDetails: MzRowDetails(
                    expanded: const {0},
                    onExpansionChanged: (_) {},
                    builder: (context, row) => SizedBox(
                      height: 40,
                      child: TextButton(
                        onPressed: () {},
                        child: Text('Detail $row'),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        );
        await clipTap(tester, 0, 0);
        await tester.pump();
        expect(ctrl.cursor.value?.column, 'a');
        // Down enters detail area of row 0.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        // Disable column 'a' while in detail, then press Up to return to row 0.
        rebuild(() => allowA = false);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await tester.pump();
        expect(ctrl.cursor.value?.row, 0);
        expect(ctrl.cursor.value?.column, 'b');
      },
    );
  });
}
