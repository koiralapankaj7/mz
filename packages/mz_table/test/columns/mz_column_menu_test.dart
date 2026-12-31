import 'package:flutter/gestures.dart'
    show PointerDeviceKind, kLongPressTimeout, kSecondaryButton;
import 'package:flutter/semantics.dart' show SemanticsAction, SemanticsRole;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/columns/mz_column.dart' show mzLeavesOf;
import 'package:mz_table/src/columns/mz_column_menu.dart' show mzPinUpToChange;

import '../support/row_counters.dart';
import '../support/semantics.dart';
import '../support/table_harness.dart';

void main() {
  _run0(); // mz_column_menu
  _run1(); // mz_column_menu_header
}

// ---- columns/mz_column_menu_test.dart ----
// The column menu (columns/mz_column_menu.dart), ported from the legacy
// columns/mz_column_menu_test, mz_column_menu_builder_test and
// mz_column_menu_pins_test: a right click on a header cell opens the menu
// in the table's one menu anchor; its sort entries report through
// `sorting:`, its pin entries through `MzTablePinning.onPinChanged`, its
// fit entries through `columnResizing:`, hide and minimize through
// `columnHiding:` and clear filter through `filtering:`, each shown only
// with its callback; the builder edits the entries; the `MzTableSlots` in
// scope builds the panel; opening it builds no row. A finger's or a
// stylus's hold on a header cell, let go there, opens its menu (legacy's
// touch way in; Flutter's device filter keeps a mouse's slow click a
// sort), with or without column moves.

List<MzColumnNode> _columns({
  MzColumnPin namePin = MzColumnPin.none,
  Set<MzColumnAction> nameActions = MzColumnAction.defaults,
}) => [
  MzColumn(
    id: 'name',
    title: 'Name',
    width: const MzColumnWidth.fixed(150),
    pin: namePin,
    actions: nameActions,
    text: (i) => 'n$i',
  ),
  MzColumn(
    id: 'city',
    title: 'City',
    width: const MzColumnWidth.fixed(150),
    text: (i) => 'c$i',
  ),
  MzColumn(
    id: 'age',
    title: 'Age',
    width: const MzColumnWidth.fixed(150),
    text: (i) => '$i',
  ),
];

Future<void> _openMenu(WidgetTester tester, String title) async {
  await tester.tapAt(
    Offset(_headerX(tester, title), tester.getTopLeft(headerRow()).dy + 10),
    buttons: kSecondaryButton,
  );
  await tester.pumpAndSettle();
}

/// The x of the header cell of [title]: the columns are 150 wide, in
/// order name, city, age unless a test pins one.
double _headerX(WidgetTester tester, String title) {
  final row = renderRow(tester, headerRow());
  final id = switch (title) {
    'Name' => 'name',
    'City' => 'city',
    _ => 'age',
  };
  final rect = row.debugCellRects[id]!;
  return row.localToGlobal(rect.center).dx;
}

void _run0() {
  late List<MzSortChange> sorts;
  late List<MzColumnPinChange> pins;
  setUp(() {
    sorts = [];
    pins = [];
  });

  Widget table({
    MzColumnMenu? menu = const MzColumnMenu(),
    bool sorting = true,
    bool pinning = true,
    List<MzSortKey> sortKeys = const [],
    List<MzColumnNode>? columns,
  }) => MzTable.builder(
    rowCount: 20,
    columns: columns ?? _columns(),
    itemExtent: 30,
    columnMenu: menu,
    sorting: sorting
        ? MzTableSorting(sortKeys: sortKeys, onSort: sorts.add)
        : null,
    pinning: pinning ? MzTablePinning(onPinChanged: pins.add) : null,
  );

  testWidgets('a right click on a header cell opens its menu', (tester) async {
    await pumpApp(tester, table());
    await _openMenu(tester, 'City');
    expect(find.text('Sort ascending'), findsOneWidget);
    expect(find.text('Sort descending'), findsOneWidget);
    expect(find.text('Clear sort'), findsNothing, reason: 'not sorted');
    expect(find.text('Pin to start'), findsOneWidget);
    expect(find.text('Pin to end'), findsOneWidget);
    expect(find.text('Unpin'), findsNothing, reason: 'not pinned');
    expect(find.text('Pin up to here'), findsOneWidget);
  });

  testWidgets('a menu taller than the window scrolls its entries in', (
    tester,
  ) async {
    // A large text scale in a short window, as the header fuzz found.
    await pumpApp(
      tester,
      MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(2)),
        child: table(),
      ),
      size: const Size(800, 240),
    );
    await _openMenu(tester, 'City');
    expect(tester.takeException(), isNull, reason: 'no overflow');
    final last = find.text('Pin up to here');
    await tester.ensureVisible(last);
    await tester.pumpAndSettle();
    expect(tester.getRect(last).bottom, lessThanOrEqualTo(240));
  });

  testWidgets('the sort entries report through sorting', (tester) async {
    await pumpApp(tester, table());
    await _openMenu(tester, 'City');
    await tester.tap(find.text('Sort descending'));
    await tester.pumpAndSettle();
    expect(find.text('Sort ascending'), findsNothing, reason: 'closed');
    expect(sorts.single.columnId, 'city');
    expect(sorts.single.order, MzSortOrder.descending);
    expect(sorts.single.keys, const [
      MzSortKey('city', MzSortOrder.descending),
    ]);
  });

  testWidgets('a sorted column offers to clear its sort, keeping others', (
    tester,
  ) async {
    await pumpApp(
      tester,
      MzTable.builder(
        rowCount: 5,
        columns: _columns(),
        itemExtent: 30,
        columnMenu: const MzColumnMenu(),
        sorting: MzTableSorting(
          sortKeys: const [MzSortKey('name'), MzSortKey('city')],
          onSort: sorts.add,
        ),
      ),
    );
    await _openMenu(tester, 'City');
    await tester.tap(find.text('Clear sort'));
    await tester.pumpAndSettle();
    expect(sorts.single.order, isNull);
    expect(sorts.single.keys, const [MzSortKey('name')]);
  });

  testWidgets('entries show only with their callbacks', (tester) async {
    await pumpApp(tester, table(sorting: false));
    await _openMenu(tester, 'City');
    expect(find.text('Sort ascending'), findsNothing);
    expect(find.text('Pin to start'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await pumpApp(tester, table(sorting: false, pinning: false));
    await _openMenu(tester, 'City');
    expect(find.text('Pin to start'), findsNothing);
    expect(find.text('Sort ascending'), findsNothing);
  });

  testWidgets('the group entries report through grouping', (tester) async {
    final changes = <MzGroupingChange>[];
    Widget grouped(List<Object> by) => MzTable.builder(
      rowCount: 20,
      columns: _columns(),
      itemExtent: 30,
      columnMenu: const MzColumnMenu(),
      grouping: MzTableGrouping(
        groupedColumns: by,
        onGroupingChanged: changes.add,
      ),
    );
    await pumpApp(tester, grouped(const ['name']));
    await _openMenu(tester, 'City');
    expect(find.text('Ungroup City'), findsNothing);
    await tester.tap(find.text('Group by City'));
    await tester.pumpAndSettle();
    expect(changes.single, const MzGroupingChange(['name', 'city']));
    await pumpApp(tester, grouped(const ['name', 'city']));
    await _openMenu(tester, 'Name');
    await tester.tap(find.text('Ungroup Name'));
    await tester.pumpAndSettle();
    expect(changes.last, const MzGroupingChange(['city']));
    // A read-only grouping offers neither.
    await pumpApp(
      tester,
      MzTable.builder(
        rowCount: 20,
        columns: _columns(),
        itemExtent: 30,
        columnMenu: const MzColumnMenu(),
        sorting: MzTableSorting(sortKeys: const [], onSort: sorts.add),
        grouping: const MzTableGrouping(groupedColumns: ['name']),
      ),
    );
    await _openMenu(tester, 'Name');
    expect(find.textContaining('roup'), findsNothing);
  });

  testWidgets('pin entries report the pin change', (tester) async {
    await pumpApp(tester, table());
    await _openMenu(tester, 'City');
    await tester.tap(find.text('Pin to end'));
    await tester.pumpAndSettle();
    expect(pins.single.pins, {'city': MzColumnPin.trailing});
    expect(pins.single.order, isNull);
  });

  testWidgets('a pinned column offers unpin and "Unpin leading columns"', (
    tester,
  ) async {
    await pumpApp(
      tester,
      table(columns: _columns(namePin: MzColumnPin.leading)),
    );
    await _openMenu(tester, 'Name');
    expect(find.text('Pin to start'), findsNothing);
    expect(find.text('Unpin'), findsOneWidget);
    expect(find.text('Unpin leading columns'), findsOneWidget);
    await tester.tap(find.text('Unpin leading columns'));
    await tester.pumpAndSettle();
    expect(pins.single.pins, {'name': MzColumnPin.none});
  });

  testWidgets('"Pin up to here" pins the columns before it and it', (
    tester,
  ) async {
    await pumpApp(tester, table());
    await _openMenu(tester, 'City');
    await tester.tap(find.text('Pin up to here'));
    await tester.pumpAndSettle();
    expect(pins.single.pins, {
      'name': MzColumnPin.leading,
      'city': MzColumnPin.leading,
    });
    expect(pins.single.order, isNull, reason: 'the order stays');
  });

  testWidgets('the fit entries report one fit end through resizing', (
    tester,
  ) async {
    final ends = <MzColumnResizeEnd>[];
    final columns = [
      for (final (id, title, text) in [
        ('name', 'Name', 'a fairly long name'),
        ('city', 'City', 'c'),
        ('age', 'Age', '1'),
      ])
        MzColumn(
          id: id,
          title: title,
          width: const MzColumnWidth.resizable(100),
          text: (i) => text,
        ),
    ];
    Widget resizable({bool resizes = true}) => MzTable.builder(
      rowCount: 20,
      columns: columns,
      itemExtent: 30,
      columnMenu: const MzColumnMenu(),
      columnResizing: resizes
          ? MzColumnResizing(
              onResize: (e) {
                if (e is MzColumnResizeEnd) ends.add(e);
              },
            )
          : null,
    );
    await pumpApp(tester, resizable(resizes: false));
    await _openMenu(tester, 'City');
    expect(find.text('Auto-fit width'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await pumpApp(tester, resizable());
    await _openMenu(tester, 'Name');
    expect(find.text('Auto-fit all columns'), findsOneWidget);
    await tester.tap(find.text('Auto-fit width'));
    await tester.pumpAndSettle();
    expect(ends.single.reason, MzColumnResizeReason.fit);
    expect(ends.single.columnId, 'name');
    expect(ends.single.widths.keys, ['name']);
    expect(ends.single.widths['name'], greaterThan(100));
    ends.clear();
    await _openMenu(tester, 'Name');
    await tester.tap(find.text('Size columns to fit'));
    await tester.pumpAndSettle();
    expect(ends.single.reason, MzColumnResizeReason.fit);
    final width = tester.getSize(find.byType(MzTable)).width;
    final total = ends.single.widths.values.fold<double>(0, (a, b) => a + b);
    expect(total, moreOrLessEquals(width, epsilon: 0.01));
    // In the proportions they had: all three were 100 wide.
    expect(ends.single.widths['city'], moreOrLessEquals(width / 3));
  });

  testWidgets('hide and minimize report through columnHiding', (tester) async {
    final changes = <MzColumnHidingChange>[];
    Widget hiding({bool hides = true, List<MzColumnNode>? columns}) =>
        MzTable.builder(
          rowCount: 20,
          columns: columns ?? _columns(),
          itemExtent: 30,
          columnMenu: const MzColumnMenu(),
          columnHiding: hides ? MzColumnHiding(onChanged: changes.add) : null,
        );
    await pumpApp(tester, hiding(hides: false));
    await _openMenu(tester, 'City');
    expect(find.text('Hide column'), findsNothing);
    expect(find.text('Minimize column'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    // Minimize is the column's to allow (MzColumnAction.minimize).
    final minimizable = _columns(
      nameActions: {...MzColumnAction.defaults, MzColumnAction.minimize},
    );
    await pumpApp(tester, hiding(columns: minimizable));
    await _openMenu(tester, 'City');
    expect(find.text('Minimize column'), findsNothing);
    await tester.tap(find.text('Hide column'));
    await tester.pumpAndSettle();
    expect(changes.single, isA<MzColumnVisibilityChange>());
    expect(changes.single.columnIds, ['city']);
    expect((changes.single as MzColumnVisibilityChange).visible, isFalse);
    await _openMenu(tester, 'Name');
    await tester.tap(find.text('Minimize column'));
    await tester.pumpAndSettle();
    final minimize = changes.last as MzColumnMinimizeChange;
    expect(minimize.columnIds, ['name']);
    expect(minimize.minimized, isTrue);
    // A column without the hide action offers no hide.
    await pumpApp(
      tester,
      hiding(
        columns: _columns(
          nameActions: {...MzColumnAction.defaults}
            ..remove(MzColumnAction.hide),
        ),
      ),
    );
    await _openMenu(tester, 'Name');
    expect(find.text('Hide column'), findsNothing);
  });

  testWidgets('a filtered column offers to clear its filter', (tester) async {
    final changes = <MzFilterChange>[];
    await pumpApp(
      tester,
      MzTable.builder(
        rowCount: 20,
        columns: _columns(),
        itemExtent: 30,
        columnMenu: const MzColumnMenu(),
        filtering: MzTableFiltering(
          onChanged: changes.add,
          inputs: const {
            'city': MzColumnFilterInput(columnId: 'city', text: 'c1'),
          },
        ),
      ),
    );
    await _openMenu(tester, 'Name');
    expect(find.text('Clear filter'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await _openMenu(tester, 'City');
    await tester.tap(find.text('Clear filter'));
    await tester.pumpAndSettle();
    expect(changes.single.columnId, 'city');
    expect(changes.single.input.isEmpty, isTrue);
  });

  testWidgets('a column without the pin action has no pin entries', (
    tester,
  ) async {
    await pumpApp(
      tester,
      table(columns: _columns(nameActions: const {MzColumnAction.menu})),
    );
    await _openMenu(tester, 'Name');
    expect(find.text('Pin to start'), findsNothing);
    expect(find.text('Sort ascending'), findsOneWidget);
  });

  testWidgets('a column without the menu action has no menu', (tester) async {
    await pumpApp(
      tester,
      table(columns: _columns(nameActions: const {MzColumnAction.pin})),
    );
    await _openMenu(tester, 'Name');
    expect(find.text('Sort ascending'), findsNothing);
  });

  testWidgets('without columnMenu a right click opens nothing', (tester) async {
    await pumpApp(tester, table(menu: null));
    await _openMenu(tester, 'City');
    expect(find.text('Sort ascending'), findsNothing);
  });

  testWidgets('the builder edits the entries; a custom entry runs', (
    tester,
  ) async {
    MzColumnMenuRequest? asked;
    var ran = 0;
    await pumpApp(
      tester,
      table(
        menu: MzColumnMenu(
          builder: (request, defaults) {
            asked = request;
            return [
              [
                for (final item in defaults.first)
                  if (item.action != MzColumnMenuAction.sortDescending) item,
              ],
              [MzColumnMenuItem.custom('Rename', onSelected: () => ran++)],
              [
                const MzColumnMenuItem(
                  MzColumnMenuAction.unpin,
                  'Off',
                  enabled: false,
                ),
              ],
            ];
          },
        ),
      ),
    );
    await _openMenu(tester, 'Age');
    expect(asked!.column.id, 'age');
    expect(find.text('Sort descending'), findsNothing);
    expect(find.text('Pin to start'), findsNothing);
    await tester.tap(find.text('Off'));
    await tester.pumpAndSettle();
    expect(find.text('Rename'), findsOneWidget, reason: 'disabled: open');
    expect(pins, isEmpty);
    await tester.tap(find.text('Rename'));
    await tester.pumpAndSettle();
    expect(ran, 1);
    expect(find.text('Rename'), findsNothing);
  });

  testWidgets('an empty builder result opens no menu', (tester) async {
    await pumpApp(
      tester,
      table(menu: MzColumnMenu(builder: (request, defaults) => const [])),
    );
    await _openMenu(tester, 'Age');
    expect(find.text('Sort ascending'), findsNothing);
  });

  testWidgets('the keys walk the entries; Enter chooses; Escape closes', (
    tester,
  ) async {
    await pumpApp(tester, table());
    await _openMenu(tester, 'City');
    // The first entry has the focus.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(sorts.single.order, MzSortOrder.descending);
    await _openMenu(tester, 'City');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Sort ascending'), findsNothing);
  });

  testWidgets('a tap outside closes the menu', (tester) async {
    await pumpApp(tester, table());
    await _openMenu(tester, 'City');
    await tester.tapAt(const Offset(700, 500));
    await tester.pumpAndSettle();
    expect(find.text('Sort ascending'), findsNothing);
    expect(sorts, isEmpty);
  });

  testWidgets('the slots in scope build the panel', (tester) async {
    MzColumnMenuDetails? shown;
    await pumpApp(
      tester,
      MzTableSlots(
        columnMenuBuilder: (context, details) {
          shown = details;
          return GestureDetector(
            onTap: () => details.choose(details.sections.first.first),
            child: const SizedBox(width: 80, height: 40, child: Text('own')),
          );
        },
        child: table(),
      ),
    );
    await _openMenu(tester, 'City');
    expect(find.text('own'), findsOneWidget);
    expect(shown!.column.id, 'city');
    expect(
      shown!.sections.first.first.action,
      MzColumnMenuAction.sortAscending,
    );
    await tester.tap(find.text('own'));
    await tester.pumpAndSettle();
    expect(find.text('own'), findsNothing);
    expect(sorts.single.order, MzSortOrder.ascending);
  });

  testWidgets('the keys go to a panel of the slots', (tester) async {
    await pumpApp(
      tester,
      MzTableSlots(
        columnMenuBuilder: (context, details) => Column(
          children: [
            for (final entry in details.sections.first)
              TextButton(
                onPressed: () => details.choose(entry),
                child: Text(entry.label),
              ),
          ],
        ),
        child: MzTable.builder(
          rowCount: 20,
          columns: _columns(),
          itemExtent: 30,
          columnMenu: const MzColumnMenu(),
          navigation: const MzTableNavigation.cells(),
          sorting: MzTableSorting(sortKeys: const [], onSort: sorts.add),
        ),
      ),
    );
    await tester.tapAt(tester.getCenter(find.byType(MzTable)));
    await tester.pumpAndSettle();
    final before = primaryFocus;
    await _openMenu(tester, 'City');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(sorts.single.order, MzSortOrder.descending);
    expect(find.text('Sort ascending'), findsNothing);
    expect(primaryFocus, same(before));
  });

  // Ported from test/legacy/core/mz_table_widgets_app_test.dart (its
  // column menu case): in a WidgetsApp, with no Material and no
  // MaterialLocalizations, the menu shows its plain panel and chooses.
  testWidgets('the column menu shows and chooses without Material', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(600, 400)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xFF2196F3),
        pageRouteBuilder: <T>(settings, builder) => PageRouteBuilder<T>(
          settings: settings,
          pageBuilder: (context, _, _) => builder(context),
        ),
        home: table(),
      ),
    );
    await _openMenu(tester, 'City');
    expect(tester.takeException(), isNull);
    expect(find.text('Sort ascending'), findsOneWidget);
    await tester.tap(find.text('Sort ascending'));
    await tester.pumpAndSettle();
    expect(sorts.single.columnId, 'city');
    expect(find.text('Sort ascending'), findsNothing);
  });

  testWidgets('opening and closing the menu builds no row', (tester) async {
    await pumpApp(tester, table());
    final counters = RowCounters(tableRows);
    await counters.record(() async {
      await _openMenu(tester, 'City');
      expect(find.text('Sort ascending'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
    });
    expect(counters.buildCount, 0);
    expect(counters.layouts, 0);
  });

  test('details choose closes, then runs an enabled entry', () {
    final log = <String>[];
    const item = MzColumnMenuItem(MzColumnMenuAction.sortAscending, 'Up');
    MzColumnMenuDetails(
        column: const MzColumn(id: 'a'),
        position: Offset.zero,
        sections: const [
          [item],
        ],
        onChosen: (chosen) => log.add('ran ${chosen.label}'),
        hide: () => log.add('hide'),
      )
      ..choose(item)
      ..choose(
        const MzColumnMenuItem(
          MzColumnMenuAction.sortAscending,
          'Off',
          enabled: false,
        ),
      );
    expect(log, ['hide', 'ran Up']);
    expect(
      item,
      const MzColumnMenuItem(MzColumnMenuAction.sortAscending, 'Up'),
    );
  });

  group('the touch hold', () {
    Widget moving() => MzTable.builder(
      rowCount: 20,
      columns: _columns(),
      itemExtent: 30,
      columnMenu: const MzColumnMenu(),
      sorting: MzTableSorting(sortKeys: const [], onSort: sorts.add),
      columnReordering: MzColumnReordering(onReorder: (_) {}),
    );

    Offset cityHeader(WidgetTester tester) => Offset(
      _headerX(tester, 'City'),
      tester.getTopLeft(headerRow()).dy + 10,
    );

    Future<void> hold(
      WidgetTester tester,
      PointerDeviceKind kind, {
      Offset move = Offset.zero,
    }) async {
      final g = await tester.startGesture(cityHeader(tester), kind: kind);
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
      if (move != Offset.zero) {
        await g.moveBy(move);
        await tester.pump();
      }
      await g.up();
      await tester.pumpAndSettle();
    }

    for (final kind in [PointerDeviceKind.touch, PointerDeviceKind.stylus]) {
      testWidgets('a ${kind.name} hold let go on the cell opens its menu, '
          'and sorts nothing', (tester) async {
        await pumpApp(tester, table());
        final finger = cityHeader(tester);
        await hold(tester, kind);
        expect(find.text('Sort ascending'), findsOneWidget);
        expect(sorts, isEmpty);
        // At the finger, as legacy's (not under the cell's start).
        expect(
          tester.getTopLeft(find.text('Sort ascending')).dx,
          greaterThanOrEqualTo(finger.dx),
        );
      });

      testWidgets('with column moves, a ${kind.name} hold let go in place '
          'opens the menu once', (tester) async {
        await pumpApp(tester, moving());
        final finger = cityHeader(tester);
        await hold(tester, kind);
        expect(find.text('Sort ascending'), findsOneWidget);
        expect(sorts, isEmpty);
        expect(
          tester.getTopLeft(find.text('Sort ascending')).dx,
          greaterThanOrEqualTo(finger.dx),
        );
      });
    }

    testWidgets("a mouse's slow click never holds: it sorts", (tester) async {
      await pumpApp(tester, table());
      await hold(tester, PointerDeviceKind.mouse);
      expect(find.text('Sort ascending'), findsNothing);
      expect(sorts, hasLength(1));
    });

    testWidgets('with column moves, a mouse dragged back to where it began '
        'opens nothing', (tester) async {
      await pumpApp(tester, moving());
      final g = await tester.startGesture(
        cityHeader(tester),
        kind: PointerDeviceKind.mouse,
      );
      await g.moveBy(const Offset(30, 0));
      await tester.pump();
      await g.moveBy(const Offset(-30, 0));
      await tester.pump(kLongPressTimeout);
      await g.up();
      await tester.pumpAndSettle();
      expect(find.text('Sort ascending'), findsNothing);
    });

    testWidgets('a hold let go on another cell opens nothing', (tester) async {
      await pumpApp(tester, table());
      await hold(tester, PointerDeviceKind.touch, move: const Offset(150, 0));
      expect(find.text('Sort ascending'), findsNothing);
      expect(sorts, isEmpty);
    });
  });
}

// ---- columns/mz_column_menu_test.dart ----
// The column menu from the header cells (columns/mz_column_menu.dart,
// mz_column_menu_host.dart), ported from
// test/legacy/columns/mz_column_menu_test.dart: a touch hold opens
// the menu (a tap still sorts; a hold that drags moves the column; the
// app's own long press replaces it), a mouse's slow click sorts, the
// hovered cell's menu button opens it even on a resizable column's edge,
// a screen reader's tap sorts, the menu's sort shows in the header's
// semantics, every auto-fit pads cells as they are painted, a finger at
// rest by the row's edge holds (it scrolls nothing until it drags past
// the slop), and an open menu closes when the table loses its column menu
// or goes, after which a kept menu's entries do nothing.
//
// The other legacy cases are in columns/mz_column_menu_test.dart (the
// entries, clear sort of a multi-sort, sort, group, pin, hide), in
// columns/mz_column_menu_dialogs_test.dart (the chooser, "Filter…"), in
// material/mz_material_filter_dialog_field_test.dart and
// material/mz_material_filter_dialog_table_test.dart (the filter box
// reports as typed and closes on Enter), in
// columns/mz_column_resizing_handles_test.dart (the double-click fit) and
// in material/mz_material_table_slots_test.dart (the English entries of a
// right-to-left table). Contract change (D8): the header labels are
// painted, so "the label stays mounted" is "hovering lays out no text".

const _people = ['Ada', 'Grace Hopper-Lovelace', 'Bo'];

/// The app around the table: it keeps the columns, the sort and the long
/// presses the table reports.
class _App {
  _App({MzCellStyle? nameCells, MzCellStyle? nameHeader})
    : columns = [
        MzColumn(
          id: 'name',
          title: 'Name',
          width: const MzColumnWidth.resizable(
            80,
            minExtent: 40,
            maxExtent: 600,
          ),
          cellStyle: nameCells,
          headerStyle: nameHeader,
          text: (i) => _people[i],
        ),
        MzColumn(
          id: 'city',
          title: 'City',
          width: const MzColumnWidth.fixed(100),
          text: (i) => i.isEven ? 'Oslo' : 'Rome',
        ),
      ];

  List<MzColumnNode> columns;
  List<MzSortKey> sort = const [];
  late StateSetter _set;

  void _apply(VoidCallback change) => _set(change);

  List<Object> get ids => [for (final c in mzLeavesOf(columns)) c.id];

  double get nameWidth => switch (mzLeavesOf(columns).first.width) {
    final MzResizableColumnWidth w => w.initial,
    _ => double.nan,
  };

  Widget build({
    bool reorder = false,
    MzTableHeader header = const MzTableHeader(),
    bool menu = true,
  }) => StatefulBuilder(
    builder: (context, setState) {
      _set = setState;
      return MzTable.builder(
        rowCount: _people.length,
        columns: columns,
        itemExtent: 30,
        header: header,
        columnMenu: menu ? const MzColumnMenu() : null,
        sorting: MzTableSorting(
          sortKeys: sort,
          onSort: (change) => _apply(() => sort = change.keys),
        ),
        columnResizing: MzColumnResizing(
          onResize: (event) {
            if (event is MzColumnResizeEnd) {
              _apply(() => columns = event.applyTo(columns));
            }
          },
        ),
        columnReordering: reorder
            ? MzColumnReordering(
                behavior: MzColumnReorderBehavior.all,
                onReorder: (event) {
                  if (event is MzColumnReorderEnd) {
                    _apply(() => columns = event.applyTo(columns));
                  }
                },
              )
            : null,
      );
    },
  );
}

/// The centre of the header cell of column [id], globally.
Offset _header(WidgetTester tester, Object id) {
  final row = renderRow(tester, headerRow());
  return row.localToGlobal(row.debugCellRects[id]!.center);
}

Future<void> _openMenu_1(WidgetTester tester, Object id) async {
  await tester.tapAt(_header(tester, id), buttons: kSecondaryButton);
  await tester.pumpAndSettle();
}

final Finder _menuShown = find.text('Sort ascending');

void _run1() {
  group('on a touch screen', () {
    for (final reorder in [false, true]) {
      testWidgets('a long press opens the menu, not a sort; a tap still '
          'sorts (reorder ${reorder ? 'on' : 'off'})', (tester) async {
        final app = _App();
        await pumpApp(tester, app.build(reorder: reorder));
        await tester.longPressAt(_header(tester, 'name'));
        await tester.pumpAndSettle();
        expect(_menuShown, findsOneWidget);
        expect(app.sort, isEmpty);
        // A tap outside closes it; a tap on the header sorts.
        await tester.tapAt(const Offset(790, 590));
        await tester.pumpAndSettle();
        expect(_menuShown, findsNothing);
        await tester.tapAt(_header(tester, 'name'));
        await tester.pumpAndSettle();
        expect(app.sort, isNotEmpty);
      });
    }

    testWidgets('a long press that drags a reorderable column moves it and '
        'opens no menu', (tester) async {
      final app = _App();
      await pumpApp(tester, app.build(reorder: true));
      final gesture = await tester.startGesture(_header(tester, 'name'));
      await tester.pump(const Duration(milliseconds: 600));
      for (var i = 0; i < 10; i++) {
        await gesture.moveBy(const Offset(15, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await gesture.up();
      await tester.pumpAndSettle();
      expect(_menuShown, findsNothing);
      expect(app.ids, ['city', 'name']);
    });

    testWidgets("the app's own long press replaces the menu's", (tester) async {
      final pressed = <Object>[];
      final app = _App();
      await pumpApp(
        tester,
        app.build(
          header: MzTableHeader(
            onColumnLongPress: (column) => pressed.add(column.id),
          ),
        ),
      );
      await tester.longPressAt(_header(tester, 'name'));
      await tester.pumpAndSettle();
      expect(pressed, ['name']);
      expect(_menuShown, findsNothing);
    });
  });

  for (final reorder in [false, true]) {
    testWidgets('a slow mouse click sorts and opens no menu '
        '(reorder ${reorder ? 'on' : 'off'})', (tester) async {
      final app = _App();
      await pumpApp(tester, app.build(reorder: reorder));
      final mouse = await tester.startGesture(
        _header(tester, 'name'),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 200));
      await mouse.up();
      await tester.pumpAndSettle();
      expect(_menuShown, findsNothing);
      expect(app.sort, const [MzSortKey('name')]);
    });
  }

  testWidgets("a click on a resizable column's menu button opens the menu", (
    tester,
  ) async {
    final app = _App();
    await pumpApp(tester, app.build());
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: _header(tester, 'name'));
    addTearDown(mouse.removePointer);
    await tester.pump();
    final button = tester.getRect(find.byType(Icon));
    // Anywhere on the button's glyph, including its trailing edge, stays clear
    // of the column's resize grab zone.
    await mouse.moveTo(Offset(button.right - 1, button.center.dy));
    await tester.pump();
    await mouse.down(Offset(button.right - 1, button.center.dy));
    await mouse.up();
    await tester.pumpAndSettle();
    expect(_menuShown, findsOneWidget);
    expect(app.nameWidth, 80);
  });

  testWidgets('a semantics tap on a hovered header sorts, not the menu', (
    tester,
  ) async {
    await withSemantics(tester, () async {
      final app = _App();
      await pumpApp(tester, app.build());
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: _header(tester, 'name'));
      addTearDown(mouse.removePointer);
      await tester.pump();
      expect(find.byType(Icon), findsOneWidget);
      // The first header cell's node, Name's.
      tester.semantics.tap(
        find.semantics
            .byPredicate(
              (node) =>
                  node.getSemanticsData().role == SemanticsRole.columnHeader &&
                  node.getSemanticsData().hasAction(SemanticsAction.tap),
            )
            .first,
      );
      await tester.pumpAndSettle();
      expect(_menuShown, findsNothing);
      expect(app.sort, const [MzSortKey('name')]);
    });
  });

  testWidgets('hovering a header lays out no text again', (tester) async {
    final app = _App();
    await pumpApp(tester, app.build());
    final layouts = textLayoutsOf(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: _header(tester, 'city'));
    addTearDown(mouse.removePointer);
    await tester.pump();
    expect(find.byType(Icon), findsOneWidget);
    // Only the menu button comes and goes: the labels are not shaped
    // again.
    expect(textLayoutsOf(tester), layouts);
    await mouse.moveTo(const Offset(790, 590));
    await tester.pump();
    expect(find.byType(Icon), findsNothing);
    expect(textLayoutsOf(tester), layouts);
  });

  testWidgets("the menu's sort shows in the header's semantics", (
    tester,
  ) async {
    await withSemantics(tester, () async {
      final app = _App();
      await pumpApp(tester, app.build());
      await _openMenu_1(tester, 'city');
      await tester.tap(find.text('Sort descending'));
      await tester.pumpAndSettle();
      expect(app.sort, const [MzSortKey('city', MzSortOrder.descending)]);
      final header = find.semantics.byValue('sorted descending').evaluate();
      expect(header.single.label, contains('City'));
    });
  });

  group('every auto-fit pads cells as they are painted', () {
    final padded = MzTableThemeData(
      dataRowHeight: 30,
      cellStyle: MzCellStyle.from(
        padding: const EdgeInsets.symmetric(horizontal: 24),
      ),
    );

    /// The width the widest name takes, as the rows paint it.
    double widest(WidgetTester tester) => renderRow(
      tester,
      dataRow(1),
    ).debugPaintedParagraphs['name']!.paragraph.maxIntrinsicWidth;

    Future<double> menuFit(
      WidgetTester tester,
      _App app, {
      MzTableThemeData theme = const MzTableThemeData(dataRowHeight: 30),
      String entry = 'Auto-fit width',
    }) async {
      await pumpTable(tester, app.build(), theme: theme);
      await _openMenu_1(tester, 'name');
      await tester.tap(find.text(entry));
      await tester.pumpAndSettle();
      return app.nameWidth;
    }

    testWidgets('the column menu, with the default 8 px a side', (
      tester,
    ) async {
      final width = await menuFit(tester, _App());
      expect(width, closeTo(widest(tester) + 16, 1));
    });

    testWidgets('the column menu, with the theme padding', (tester) async {
      final width = await menuFit(tester, _App(), theme: padded);
      expect(width, closeTo(widest(tester) + 48, 1));
    });

    testWidgets('a double-click on the resize handle', (tester) async {
      final app = _App();
      await pumpTable(tester, app.build(), theme: padded);
      final row = renderRow(tester, headerRow());
      final cell = row.debugCellRects['name']!;
      final handle = row.localToGlobal(Offset(cell.right - 2, cell.center.dy));
      await tester.tapAt(handle, kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(handle, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(app.nameWidth, closeTo(widest(tester) + 48, 1));
    });

    testWidgets('the menu: Auto-fit all columns', (tester) async {
      final width = await menuFit(
        tester,
        _App(),
        theme: padded,
        entry: 'Auto-fit all columns',
      );
      expect(width, closeTo(widest(tester) + 48, 1));
    });

    testWidgets('a header padding does not pad default cells (menu)', (
      tester,
    ) async {
      final width = await menuFit(
        tester,
        _App(
          nameHeader: const MzCellStyle(
            padding: EdgeInsets.symmetric(horizontal: 4),
          ),
        ),
      );
      // Cells keep the default 8 px a side.
      expect(width, closeTo(widest(tester) + 16, 1));
    });

    testWidgets('a column style without padding fits 8 px (menu)', (
      tester,
    ) async {
      final width = await menuFit(
        tester,
        _App(nameCells: MzCellStyle.from()),
        theme: padded,
      );
      expect(width, closeTo(widest(tester) + 16, 1));
    });
  });

  // A finger at rest by the row's edge jitters a pixel or two: the hold
  // stays a hold (it opens the menu) and the edge autoscroll waits until
  // it becomes a drag, past the touch slop.
  group('a touch hold by the row edge', () {
    var order = const <Object>[];
    Widget wide() => Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 300,
        height: 300,
        child: MzTable.builder(
          rowCount: 2,
          itemExtent: 30,
          columnMenu: const MzColumnMenu(),
          sorting: MzTableSorting(sortKeys: const [], onSort: (_) {}),
          columnReordering: MzColumnReordering(
            behavior: MzColumnReorderBehavior.all,
            onReorder: (event) {
              // A move the user made (a hold lifted in place cancels).
              if (event is MzColumnReorderEnd && !event.cancelled) {
                order = event.order;
              }
            },
          ),
          columns: [
            for (final id in ['a', 'b', 'c', 'd'])
              MzColumn(
                id: id,
                title: 'T$id',
                width: const MzColumnWidth.fixed(150),
                text: (i) => '$id$i',
              ),
          ],
        ),
      ),
    );

    double sideways(WidgetTester tester) =>
        renderRow(tester, headerRow()).horizontal.body.pixels;

    testWidgets('jitter: the hold opens the menu and scrolls nothing', (
      tester,
    ) async {
      order = const [];
      await pumpApp(tester, wide());
      // b shows at 150..300: hold it 10 px from the right edge.
      final at = Offset(290, _header(tester, 'b').dy);
      final gesture = await tester.startGesture(at);
      for (var i = 0; i < 100; i++) {
        if (i > 40) await gesture.moveTo(at + Offset(i.isEven ? 1 : -1, 1));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await gesture.up();
      await tester.pumpAndSettle();
      expect(_menuShown, findsOneWidget);
      expect(sideways(tester), 0);
      expect(order, isEmpty);
    });

    testWidgets('past the slop it drags, and the edge scrolls', (tester) async {
      await pumpApp(tester, wide());
      final at = Offset(270, _header(tester, 'b').dy);
      final gesture = await tester.startGesture(at);
      await tester.pump(const Duration(milliseconds: 600));
      await gesture.moveBy(const Offset(25, 0));
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(sideways(tester), greaterThan(0));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(_menuShown, findsNothing);
    });
  });

  // A menu open when its table loses the column menu, or goes, closes
  // with it: its entries no longer act on the table.
  for (final flip in ['menu off', 'table gone']) {
    testWidgets('an open column menu closes when $flip', (tester) async {
      final app = _App();
      final shown = ValueNotifier((menu: true, table: true));
      addTearDown(shown.dispose);
      await pumpApp(
        tester,
        ValueListenableBuilder(
          valueListenable: shown,
          builder: (context, value, _) =>
              value.table ? app.build(menu: value.menu) : const SizedBox(),
        ),
      );
      await _openMenu_1(tester, 'name');
      expect(_menuShown, findsOneWidget);
      shown.value = flip == 'menu off'
          ? (menu: false, table: true)
          : (menu: true, table: false);
      await tester.pump();
      expect(_menuShown, findsNothing);
      expect(tester.takeException(), isNull);
      expect(app.sort, isEmpty);
    });
  }

  testWidgets("a closed menu's entries do nothing", (tester) async {
    // A look of the app's own that keeps the details it was given.
    MzColumnMenuDetails? details;
    final app = _App();
    final shown = ValueNotifier(true);
    addTearDown(shown.dispose);
    await pumpApp(
      tester,
      MzTableSlots(
        columnMenuBuilder: (context, d) {
          details = d;
          return const SizedBox(width: 10, height: 10);
        },
        child: ValueListenableBuilder(
          valueListenable: shown,
          builder: (context, menu, _) => app.build(menu: menu),
        ),
      ),
    );
    await _openMenu_1(tester, 'name');
    expect(details, isNotNull);
    shown.value = false;
    await tester.pump();
    details!.choose(details!.sections.first.first);
    await tester.pump();
    expect(app.sort, isEmpty);
  });

  test(
    'mzPinUpToChange skips non-pinnable columns and menu value diagnostics',
    () {
      const locked0 = MzColumn(id: 'locked0', actions: {});
      const a = MzColumn(id: 'a');
      const b = MzColumn(id: 'b');
      const locked1 = MzColumn(
        id: 'locked1',
        pin: MzColumnPin.leading,
        actions: {},
      );
      final change = mzPinUpToChange(
        const [
          (locked0, MzColumnPin.none),
          (a, MzColumnPin.none),
          (b, MzColumnPin.none),
          (locked1, MzColumnPin.leading),
        ],
        const ['locked0', 'a', 'b', 'locked1'],
        'b',
      )!;
      expect(change.pins.containsKey('locked0'), isFalse);
      expect(change.pins.containsKey('locked1'), isFalse);
      expect(change.pins['a'], MzColumnPin.leading);
      expect(change.pins['b'], MzColumnPin.leading);

      const menu = MzColumnMenu(filterDialog: true, columnChooser: true);
      expect(menu.toString(), contains('MzColumnMenu'));

      const i1 = MzColumnMenuItem(MzColumnMenuAction.sortAscending, 'Sort');
      // Non-const second instance exercises operator == field comparisons.
      // ignore: prefer_const_constructors
      final i2 = MzColumnMenuItem(MzColumnMenuAction.sortAscending, 'Sort');
      expect(i1, i2);
      expect(i1.hashCode, i2.hashCode);
      expect(i1.toString(), 'MzColumnMenuItem(sortAscending, Sort)');

      final details = MzColumnMenuDetails(
        column: a,
        position: Offset.zero,
        sections: const [
          [i1],
        ],
        onChosen: (_) {},
        hide: () {},
      );
      expect(details.toString(), contains('MzColumnMenuDetails(a'));
    },
  );
}
