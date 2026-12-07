import 'package:flutter/gestures.dart' show PointerDeviceKind, kSecondaryButton;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/columns/mz_column_menu_host.dart'
    show MzHeaderLook;
import 'package:mz_table/src/navigation/mz_table_keys.dart'
    show MzTableKeys, MzTableKeysState;
import 'package:mz_table/src/rendering/render_mz_table_row.dart';

import '../support/row_counters.dart';
import '../support/table_harness.dart';

void main() {
  _run0(); // mz_column_menu_host
  _run1(); // mz_column_menu_host_rows_move
}

// ---- columns/mz_column_menu_host_test.dart ----
// The column menu's openers (columns/mz_column_menu_host.dart), ported from
// the legacy header's: the menu button of the hovered header cell (legacy
// header/mz_header_row's hover affordance; a tap on it opens the menu), and
// the context menu key or Shift+F10 on the focused header cell (legacy
// header/mz_header_row's keys: the cursor on the header, Up from the first
// row). Hovering the header builds the header alone, no data row.

List<MzColumnNode> _columns() => [
  for (final id in ['name', 'city'])
    MzColumn(
      id: id,
      title: id == 'name' ? 'Name' : 'City',
      width: const MzColumnWidth.fixed(150),
      text: (i) => '$id$i',
    ),
];

Widget _table({
  MzColumnMenu? menu = const MzColumnMenu(),
  MzTableNavigation? navigation,
  MzTableContextMenuBuilder? contextMenu,
  MzTableController? controller,
}) => MzTable.builder(
  rowCount: 10,
  columns: _columns(),
  itemExtent: 30,
  columnMenu: menu,
  navigation: navigation,
  controller: controller,
  contextMenuBuilder: contextMenu,
  sorting: MzTableSorting(sortKeys: const [], onSort: (_) {}),
);

Offset _headerCell(WidgetTester tester, int column) =>
    tester.getTopLeft(headerRow()) + Offset(150.0 * column + 40, 10);

void _run0() {
  testWidgets('the hovered header cell shows the menu button, whose tap '
      'opens the menu', (tester) async {
    await pumpApp(tester, _table());
    expect(find.byType(Icon), findsNothing);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: _headerCell(tester, 1));
    await mouse.moveTo(_headerCell(tester, 1) + const Offset(1, 0));
    await tester.pump();
    expect(find.byType(Icon), findsOneWidget);
    // It is in the City cell, at its end.
    final icon = tester.getCenter(find.byType(Icon));
    expect(icon.dx, greaterThan(150 + 100));
    expect(icon.dx, lessThan(300));
    await mouse.moveTo(_headerCell(tester, 0));
    await tester.pump();
    expect(tester.getCenter(find.byType(Icon)).dx, lessThan(150));
    await tester.tapAt(tester.getCenter(find.byType(Icon)));
    await tester.pumpAndSettle();
    expect(find.text('Sort ascending'), findsOneWidget);
  });

  testWidgets('leaving the header hides the button', (tester) async {
    await pumpApp(tester, _table());
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: _headerCell(tester, 0));
    await mouse.moveTo(_headerCell(tester, 0) + const Offset(1, 0));
    await tester.pump();
    expect(find.byType(Icon), findsOneWidget);
    await mouse.moveTo(const Offset(700, 500));
    await tester.pump();
    expect(find.byType(Icon), findsNothing);
  });

  testWidgets('without columnMenu no button shows', (tester) async {
    await pumpApp(tester, _table(menu: null));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: _headerCell(tester, 0));
    await mouse.moveTo(_headerCell(tester, 0) + const Offset(1, 0));
    await tester.pump();
    expect(find.byType(Icon), findsNothing);
  });

  testWidgets('hovering the header builds no data row', (tester) async {
    await pumpApp(tester, _table());
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: _headerCell(tester, 0));
    final counters = RowCounters(tableRows);
    await counters.record(() async {
      await mouse.moveTo(_headerCell(tester, 0) + const Offset(1, 0));
      await tester.pump();
      await mouse.moveTo(_headerCell(tester, 1));
      await tester.pump();
    });
    expect(find.byType(Icon), findsOneWidget);
    // The header (no row item) built; no data row did.
    expect(counters.builds.keys.where((item) => item != null), isEmpty);
  });

  testWidgets("the header's hover is the table's one hover (row -1), and "
      'the mouse over the body builds no header', (tester) async {
    await pumpApp(tester, _table());
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: _headerCell(tester, 1));
    await mouse.moveTo(_headerCell(tester, 1) + const Offset(1, 0));
    await tester.pump();
    final hover = rowsOf(tester, role: MzTableRowRole.data).first.hover!;
    expect(hover.value, const MzTableVicinity(row: -1, column: 'city'));
    final body = tester.getTopLeft(headerRow()) + const Offset(40, 60);
    await mouse.moveTo(body);
    await tester.pump();
    expect(hover.value?.row, isNot(-1));
    expect(find.byType(Icon), findsNothing);
    final counters = RowCounters(tableRows);
    await counters.record(() async {
      await mouse.moveTo(body + const Offset(150, 0));
      await tester.pump();
      await mouse.moveTo(body + const Offset(150, 30));
      await tester.pump();
    });
    expect(counters.builds, isEmpty, reason: 'no header, no row');
  });

  for (final (name, keys) in [
    ('the context menu key', [LogicalKeyboardKey.contextMenu]),
    ('Shift+F10', [LogicalKeyboardKey.shift, LogicalKeyboardKey.f10]),
  ]) {
    testWidgets('$name on the focused header cell opens its column menu '
        'under it', (tester) async {
      final controller = MzTableController();
      addTearDown(controller.dispose);
      await pumpApp(
        tester,
        _table(
          navigation: const MzTableNavigation.cells(),
          controller: controller,
        ),
      );
      await tester.tapAt(
        tester.getTopLeft(headerRow()) + const Offset(200, 75),
      );
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(controller.cursor.value?.column, 'city');
      expect(controller.cursor.value?.isHeader, isTrue);
      for (final key in keys) {
        await tester.sendKeyDownEvent(key);
      }
      for (final key in keys.reversed) {
        await tester.sendKeyUpEvent(key);
      }
      await tester.pumpAndSettle();
      expect(find.text('Sort ascending'), findsOneWidget);
      // Under the City header cell.
      final entry = tester.getTopLeft(find.text('Sort ascending'));
      expect(entry.dx, greaterThanOrEqualTo(150));
      expect(entry.dy, lessThan(tester.getTopLeft(headerRow()).dy + 30 + 60));
    });
  }

  testWidgets('with a context menu the key opens the context menu', (
    tester,
  ) async {
    final controller = MzTableController();
    addTearDown(controller.dispose);
    await pumpApp(
      tester,
      _table(
        navigation: const MzTableNavigation.cells(),
        controller: controller,
        contextMenu: (context, details) => const Text('row menu'),
      ),
    );
    await tester.tapAt(tester.getTopLeft(headerRow()) + const Offset(200, 75));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
    await tester.pumpAndSettle();
    expect(find.text('row menu'), findsOneWidget);
    expect(find.text('Sort ascending'), findsNothing);
  });

  // The header position's opener: st6c's header binding of the context
  // menu key calls it, and it opens the column menu even with a context
  // menu set.
  testWidgets('the header opener opens the column menu under the header '
      'cell, with a context menu too', (tester) async {
    await pumpApp(
      tester,
      _table(
        navigation: const MzTableNavigation.cells(),
        contextMenu: (context, details) => const Text('row menu'),
      ),
    );
    tester
        .state<MzTableKeysState>(find.byType(MzTableKeys))
        .openColumnMenuByKey('city');
    await tester.pumpAndSettle();
    expect(find.text('row menu'), findsNothing);
    expect(find.text('Sort ascending'), findsOneWidget);
    final entry = tester.getTopLeft(find.text('Sort ascending'));
    expect(entry.dx, greaterThanOrEqualTo(150));
    expect(entry.dy, lessThan(tester.getTopLeft(headerRow()).dy + 30 + 60));
  });
}

// ---- columns/mz_column_menu_host_test.dart ----
// An open column menu holds its column by id, not the entries made as it
// opened (final audit sweep, contract A7): its details are made again on
// every build of the anchor's overlay, so a change the app makes while it
// is open (a sort from elsewhere) shows in its entries, and it closes when
// its column is gone. Flutter: a `PopupMenuButton`'s items build from its
// item as it is.

void _run1() {
  late StateSetter rebuild;
  var sortKeys = const <MzSortKey>[];
  var ids = ['name', 'city'];

  Future<void> openCityMenu(WidgetTester tester) async {
    sortKeys = const [];
    ids = ['name', 'city'];
    await pumpApp(
      tester,
      StatefulBuilder(
        builder: (context, setState) {
          rebuild = setState;
          return MzTable.builder(
            rowCount: 10,
            columns: [
              for (final id in ids)
                MzColumn(
                  id: id,
                  title: id,
                  width: const MzColumnWidth.fixed(150),
                  text: (i) => '$id$i',
                ),
            ],
            itemExtent: 30,
            columnMenu: const MzColumnMenu(),
            sorting: MzTableSorting(sortKeys: sortKeys, onSort: (_) {}),
          );
        },
      ),
    );
    await tester.tapAt(
      tester.getTopLeft(headerRow()) + const Offset(150.0 + 40, 10),
      buttons: kSecondaryButton,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(find.text('Sort ascending'), findsOneWidget);
    expect(find.text('Clear sort'), findsNothing);
  }

  testWidgets('an open column menu shows a sort the app made meanwhile', (
    tester,
  ) async {
    await openCityMenu(tester);
    rebuild(() => sortKeys = const [MzSortKey('city')]);
    await tester.pump();
    expect(find.text('Clear sort'), findsOneWidget);
  });

  testWidgets('an open column menu closes when its column is gone', (
    tester,
  ) async {
    await openCityMenu(tester);
    rebuild(() => ids = ['name']);
    await tester.pumpAndSettle();
    expect(find.text('Sort ascending'), findsNothing);
  });

  testWidgets('open column menu closes when its column is hidden', (
    tester,
  ) async {
    var hideA = false;
    late StateSetter rebuild;
    await pumpTable(
      tester,
      StatefulBuilder(
        builder: (context, setState) {
          rebuild = setState;
          return MzTable.builder(
            rowCount: 2,
            columns: [
              MzColumn(
                id: 'a',
                title: 'Alpha',
                width: const MzColumnWidth.fixed(120),
                hidden: hideA,
                text: (i) => 'a$i',
              ),
              MzColumn(
                id: 'b',
                title: 'Beta',
                width: const MzColumnWidth.fixed(120),
                text: (i) => 'b$i',
              ),
            ],
            columnMenu: const MzColumnMenu(),
            sorting: MzTableSorting(sortKeys: const [], onSort: (_) {}),
          );
        },
      ),
    );
    // Open menu on column 'a' via secondary tap.
    await tester.tapAt(
      cellRect(tester, headerRow(), 'a')!.center,
      buttons: kSecondaryButton,
    );
    await tester.pumpAndSettle();
    expect(find.text('Sort ascending'), findsOneWidget);
    // Hide column 'a': menu closes automatically because 'a' is not shown.
    rebuild(() => hideA = true);
    await tester.pumpAndSettle();
    expect(find.text('Sort ascending'), findsNothing);
  });

  testWidgets(
    'filter dialog values callback and MzHeaderLook listenable swap',
    (tester) async {
      Iterable<Object?>? gotValues;
      await pumpApp(
        tester,
        MzTableSlots(
          showFilterBox: (_, field) async {
            gotValues = field.values();
          },
          child: MzTable.builder(
            rowCount: 2,
            columns: [
              MzColumn(
                id: 'a',
                title: 'Alpha',
                width: const MzColumnWidth.fixed(120),
                text: (i) => 'v$i',
              ),
            ],
            columnMenu: const MzColumnMenu(filterDialog: true),
            filtering: MzTableFiltering(
              onChanged: (_) {},
              valuesFor: (_) => const ['v0', 'v1'],
            ),
          ),
        ),
      );
      await tester.tapAt(
        cellRect(tester, headerRow(), 'a')!.center,
        buttons: kSecondaryButton,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Filter…'));
      await tester.pumpAndSettle();
      expect(gotValues, ['v0', 'v1']);

      final n1 = ValueNotifier<int>(0);
      final n2 = ValueNotifier<int>(10);
      addTearDown(n1.dispose);
      addTearDown(n2.dispose);
      var active = n1;
      late StateSetter swap;
      await pumpApp(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            swap = setState;
            return MzHeaderLook(
              listenable: active,
              look: () => active.value,
              builder: (_) => Text('look:${active.value}'),
            );
          },
        ),
      );
      expect(find.text('look:0'), findsOneWidget);
      swap(() => active = n2);
      await tester.pump();
      expect(find.text('look:10'), findsOneWidget);
      n2.value = 20;
      await tester.pump();
      expect(find.text('look:20'), findsOneWidget);
    },
  );
}
