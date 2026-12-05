import 'dart:math' as math;
import 'dart:ui' show Tristate;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';

import '../support/keys_table.dart';
import '../support/table_harness.dart';

void main() {
  _run0(); // mz_header_keys
  _run1(); // mz_header_keys_focus_flip
  _run2(); // mz_header_keys_focus_ring
  _run3(); // mz_header_keys_sort_announce
}

// ---- header/mz_header_keys_test.dart ----
// The header row on the table's one keyboard cursor (header/mz_header_keys
// .dart, MzCellPosition.header): Up on the first row goes onto the header
// and Down comes back; the arrows walk its cells in the order they show
// (and reveal them); Up stays in the header, or reaches the band of a
// collapsible group above; Enter sorts (Shift adds), Enter and Space fold
// a group or toggle select all; Ctrl+Shift with an arrow moves the column
// there and extends the range in the rows; Tab goes back to the cells and
// Shift+Tab leaves; the cell shows the focus ring and has the screen
// reader's focus.
// Ported from test/legacy/header/mz_header_row_arrows_test.dart,
// test/legacy/header/mz_header_row_up_key_test.dart,
// test/legacy/header/mz_table_header_focus_first_test.dart (the Up / Down
// and Enter parts) and test/legacy/header/mz_header_row_keyboard_reorder
// _test.dart (the header's move keys).

const _ring = Color(0xff123456);

/// A box that draws the focus ring somewhere in its paint.
PaintPattern _paintsRing() => paints
  ..something(
    (method, args) =>
        method == #drawRect &&
        (args[1] as Paint).color.toARGB32() == _ring.toARGB32(),
  );

MzColumn _col(String id, {MzColumnPin pin = MzColumnPin.none}) => MzColumn(
  id: id,
  title: id.toUpperCase(),
  width: const MzColumnWidth.fixed(100),
  pin: pin,
  text: (i) => '$id$i',
);

/// The app: its columns, sort and select-all, and what the table reported.
class _App {
  _App({List<MzColumnNode>? columns}) : columns = columns ?? _plain() {
    addTearDown(controller.dispose);
  }

  static List<MzColumnNode> _plain() => [
    for (final id in ['a', 'b', 'c', 'd']) _col(id),
  ];

  List<MzColumnNode> columns;
  final controller = MzTableController();
  final cursors = <MzCursorChange>[];
  final sorts = <MzSortChange>[];
  final folds = <MzColumnFoldChange>[];
  final moves = <MzColumnReorderEnd>[];
  final selections = <MzRowSelectionChange>[];
  List<MzSortKey> sortKeys = const [];

  List<Object> get order => [
    for (final node in columns)
      if (node is MzColumn) node.id,
  ];

  MzCellPosition? get at => controller.cursor.value;

  Widget build({
    bool select = false,
    bool folds = false,
    bool rows = false,
    ScrollController? scroll,
    FocusNode? focusNode,
  }) => StatefulBuilder(
    builder: (context, setState) => MzTable.builder(
      rowCount: 20,
      // Row selection follows its rows by key (fx1's one row-key check,
      // C7-3).
      rowKey: (i) => i,
      columns: columns,
      controller: controller,
      focusNode: focusNode,
      horizontalDetails: ScrollableDetails.horizontal(controller: scroll),
      navigation: rows
          ? MzTableNavigation.rows(onCursorChanged: cursors.add)
          : MzTableNavigation.cells(onCursorChanged: cursors.add),
      header: MzTableHeader(
        onFoldChanged: folds
            ? (change) {
                this.folds.add(change);
                setState(() => columns = change.applyTo(columns));
              }
            : null,
      ),
      sorting: MzTableSorting(
        sortKeys: sortKeys,
        onSort: (change) {
          sorts.add(change);
          setState(() => sortKeys = change.keys);
        },
      ),
      selection: select
          ? MzTableSelection.rows(
              selected: MzSelectedRows.none,
              onChanged: selections.add,
              checkboxColumn: const MzCheckboxColumn(),
            )
          : null,
      columnReordering: MzColumnReordering(
        onReorder: (event) {
          if (event is! MzColumnReorderEnd) return;
          moves.add(event);
          setState(() => columns = event.applyTo(columns));
        },
      ),
    ),
  );
}

Future<void> _key(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  bool shift = false,
  bool control = false,
}) async {
  if (control) await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyEvent(key);
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  if (control) await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pump();
}

/// Taps the first row's cell of column [id] and goes up onto the header.
Future<void> _toHeader(WidgetTester tester, {Object id = 'a'}) async {
  await tester.tapAt(cellRect(tester, dataRow(0), id)!.center);
  await tester.pump();
  await _key(tester, LogicalKeyboardKey.arrowUp);
}

/// Whether the header cell of [id] has the screen reader's focus: its
/// cell node is focused and no other is.
bool _readerFocus(WidgetTester tester, Object id) {
  final focused = find.semantics
      .byPredicate(
        (node) =>
            node.getSemanticsData().flagsCollection.isFocused ==
                Tristate.isTrue &&
            node.getSemanticsData().role == SemanticsRole.columnHeader,
      )
      .evaluate()
      .toList();
  if (focused.length != 1) return false;
  final rect = cellRect(tester, headerRow(), id)!;
  final node = focused.single;
  final global = MatrixUtils.transformRect(_transformOf(node), node.rect);
  return (global.center - rect.center).distance < 1;
}

Matrix4 _transformOf(SemanticsNode node) {
  var m = Matrix4.identity();
  for (SemanticsNode? n = node; n != null; n = n.parent) {
    if (n.transform case final t?) m = t.multiplied(m);
  }
  return m;
}

void _run0() {
  testWidgets('Up on the first row goes onto the header, Down comes back', (
    tester,
  ) async {
    final app = _App();
    await pumpTable(tester, app.build());
    await _toHeader(tester, id: 'b');
    expect(app.at, const MzCellPosition.header(column: 'b', byKeyboard: true));
    expect(app.at!.isHeader, isTrue);
    expect(app.cursors.last.row, isNull);
    expect(app.cursors.last.column, 'b');
    await _key(tester, LogicalKeyboardKey.arrowDown);
    expect(app.at?.row, 0);
    expect(app.at?.column, 'b');
    // Up from a lower row moves in the rows.
    await _key(tester, LogicalKeyboardKey.arrowDown);
    await _key(tester, LogicalKeyboardKey.arrowUp);
    expect(app.at?.row, 0);
  });

  testWidgets('arrows walk the header cells in the order they show', (
    tester,
  ) async {
    for (final rtl in [false, true]) {
      final app = _App(
        columns: [
          _col('a', pin: MzColumnPin.leading),
          _col('b'),
          _col('c'),
          _col('z', pin: MzColumnPin.trailing),
        ],
      );
      await pumpTable(
        tester,
        app.build(),
        direction: rtl ? TextDirection.rtl : TextDirection.ltr,
      );
      await _toHeader(tester);
      final toEnd = rtl
          ? LogicalKeyboardKey.arrowLeft
          : LogicalKeyboardKey.arrowRight;
      final seen = <Object?>[app.at?.column];
      for (var i = 0; i < 4; i++) {
        await _key(tester, toEnd);
        seen.add(app.at?.column);
      }
      expect(seen, ['a', 'b', 'c', 'z', 'z'], reason: 'rtl: $rtl');
      await _key(tester, LogicalKeyboardKey.home);
      expect(app.at?.column, 'a');
      await _key(tester, LogicalKeyboardKey.end);
      expect(app.at?.column, 'z');
      expect(app.at?.isHeader, isTrue);
    }
  });

  testWidgets('the header arrows follow the shown order, not the declared '
      'one', (tester) async {
    // A trailing pin declared first, a leading pin declared last.
    final app = _App(
      columns: [
        _col('z', pin: MzColumnPin.trailing),
        _col('a'),
        _col('b'),
        _col('l', pin: MzColumnPin.leading),
      ],
    );
    await pumpTable(tester, app.build());
    await _toHeader(tester, id: 'l');
    final seen = <Object?>[app.at?.column];
    for (var i = 0; i < 4; i++) {
      await _key(tester, LogicalKeyboardKey.arrowRight);
      seen.add(app.at?.column);
    }
    expect(seen, ['l', 'a', 'b', 'z', 'z']);
    expect(app.at?.isHeader, isTrue);
    await _key(tester, LogicalKeyboardKey.home);
    expect(app.at?.column, 'l');
    await _key(tester, LogicalKeyboardKey.end);
    expect(app.at?.column, 'z');
    // Down lands on the same column's cell.
    await _key(tester, LogicalKeyboardKey.arrowDown);
    expect(app.at?.column, 'z');
    expect(app.at?.row, 0);
  });

  testWidgets('an arrow on the header reveals the column it reaches', (
    tester,
  ) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final app = _App(columns: [for (var i = 0; i < 12; i++) _col('c$i')]);
    await pumpTable(tester, app.build(scroll: scroll));
    await _toHeader(tester, id: 'c0');
    for (var i = 0; i < 9; i++) {
      await _key(tester, LogicalKeyboardKey.arrowRight);
    }
    await tester.pumpAndSettle();
    expect(app.at?.column, 'c9');
    expect(app.at?.isHeader, isTrue);
    // c9 spans 900 to 1000 in a 600 wide table.
    expect(scroll.offset, greaterThanOrEqualTo(400));
    // The header reveals through a row in view, as the rows' own arrows
    // do, by the unclipped cell rect (MzTableViewClient.cellRect(clipped:
    // false)).
  });

  testWidgets('[L2] Up on the header stays in the table', (tester) async {
    final above = FocusNode(debugLabel: 'above');
    final table = FocusNode(debugLabel: 'table');
    addTearDown(above.dispose);
    addTearDown(table.dispose);
    final app = _App();
    await pumpTable(
      tester,
      Column(
        children: [
          Focus(focusNode: above, child: const SizedBox(height: 10)),
          Expanded(child: app.build(focusNode: table)),
        ],
      ),
    );
    await _toHeader(tester);
    expect(app.at?.isHeader, isTrue);
    await _key(tester, LogicalKeyboardKey.arrowUp);
    await _key(tester, LogicalKeyboardKey.pageUp);
    expect(above.hasFocus, isFalse);
    expect(table.hasPrimaryFocus, isTrue);
    expect(app.at?.isHeader, isTrue);
  });

  testWidgets('Enter on a header cell sorts its column, Shift adds it', (
    tester,
  ) async {
    final app = _App();
    await pumpTable(tester, app.build());
    await _toHeader(tester);
    await _key(tester, LogicalKeyboardKey.enter);
    expect(app.sorts.single.columnId, 'a');
    await _key(tester, LogicalKeyboardKey.arrowRight);
    await _key(tester, LogicalKeyboardKey.enter, shift: true);
    expect(app.sortKeys.map((k) => k.columnId), ['a', 'b']);
    // Space does not sort.
    await _key(tester, LogicalKeyboardKey.space);
    expect(app.sorts, hasLength(2));
    expect(app.at?.isHeader, isTrue);
  });

  // Ported from legacy/header/mz_header_row_gestures_test.
  testWidgets("Enter sorts with the web's shortcuts too", (tester) async {
    // On the web, WidgetsApp maps Enter to ButtonActivateIntent, which
    // activates buttons only.
    const web = <ShortcutActivator, Intent>{
      SingleActivator(LogicalKeyboardKey.enter): ButtonActivateIntent(),
      SingleActivator(LogicalKeyboardKey.numpadEnter): ButtonActivateIntent(),
    };
    final app = _App();
    await pumpTable(
      tester,
      Shortcuts(
        shortcuts: {...WidgetsApp.defaultShortcuts, ...web},
        child: app.build(),
      ),
    );
    await _toHeader(tester);
    await _key(tester, LogicalKeyboardKey.enter);
    expect(app.sortKeys.map((k) => (k.columnId, k.order)), [
      ('a', MzSortOrder.ascending),
    ]);
    await _key(tester, LogicalKeyboardKey.numpadEnter);
    expect(app.sortKeys.map((k) => (k.columnId, k.order)), [
      ('a', MzSortOrder.descending),
    ]);
  });

  testWidgets('Enter and Space on the checkbox header toggle select all', (
    tester,
  ) async {
    final app = _App();
    await pumpTable(tester, app.build(select: true));
    await _toHeader(tester);
    await _key(tester, LogicalKeyboardKey.home);
    expect(app.at?.isHeader, isTrue);
    expect(app.at?.column, isNot(isIn(['a', 'b', 'c', 'd'])));
    final before = app.selections.length;
    await _key(tester, LogicalKeyboardKey.space);
    expect(app.selections, hasLength(before + 1));
    await _key(tester, LogicalKeyboardKey.enter);
    expect(app.selections, hasLength(before + 2));
    expect(app.sorts, isEmpty);
  });

  testWidgets('Ctrl+Shift with an arrow moves the column on the header, '
      'and extends the range in the rows', (tester) async {
    final app = _App();
    await pumpTable(tester, app.build());
    await _toHeader(tester);
    await _key(
      tester,
      LogicalKeyboardKey.arrowRight,
      control: true,
      shift: true,
    );
    expect(app.order, ['b', 'a', 'c', 'd']);
    expect(app.moves.single.columnId, 'a');
    // The cursor stays on the moved column's header cell.
    expect(app.at, const MzCellPosition.header(column: 'a', byKeyboard: true));
    await _key(
      tester,
      LogicalKeyboardKey.arrowLeft,
      control: true,
      shift: true,
    );
    expect(app.order, ['a', 'b', 'c', 'd']);
    // In the rows the keys go on extending the range: no column moves.
    await _key(tester, LogicalKeyboardKey.arrowDown);
    await _key(
      tester,
      LogicalKeyboardKey.arrowRight,
      control: true,
      shift: true,
    );
    expect(app.moves, hasLength(2));
    expect(app.at?.row, 0);
    expect(app.at?.column, 'd');
  });

  testWidgets('Tab on the header goes back to the cells, Shift+Tab leaves', (
    tester,
  ) async {
    final after = FocusNode(debugLabel: 'after');
    final before = FocusNode(debugLabel: 'before');
    final table = FocusNode(debugLabel: 'table');
    addTearDown(after.dispose);
    addTearDown(before.dispose);
    addTearDown(table.dispose);
    final app = _App();
    await pumpTable(
      tester,
      Column(
        children: [
          Focus(focusNode: before, child: const SizedBox(height: 10)),
          Expanded(child: app.build(focusNode: table)),
          Focus(focusNode: after, child: const SizedBox(height: 10)),
        ],
      ),
    );
    await _toHeader(tester, id: 'b');
    await _key(tester, LogicalKeyboardKey.tab);
    expect(app.at?.row, 0);
    expect(app.at?.column, 'b');
    await _key(tester, LogicalKeyboardKey.arrowUp);
    await _key(tester, LogicalKeyboardKey.tab, shift: true);
    expect(table.hasPrimaryFocus, isFalse);
  });

  testWidgets("the menu keys on the header leave the rows' menu shut", (
    tester,
  ) async {
    var menus = 0;
    final controller = MzTableController();
    addTearDown(controller.dispose);
    await pumpTable(
      tester,
      MzTable.builder(
        rowCount: 5,
        controller: controller,
        columns: [_col('a'), _col('b')],
        navigation: const MzTableNavigation.cells(),
        contextMenuBuilder: (context, details) {
          menus++;
          return const SizedBox(width: 10, height: 10);
        },
      ),
    );
    await _toHeader(tester);
    expect(controller.cursor.value?.isHeader, isTrue);
    await _key(tester, LogicalKeyboardKey.f10, shift: true);
    await _key(tester, LogicalKeyboardKey.contextMenu);
    await tester.pumpAndSettle();
    expect(menus, 0);
  });

  testWidgets('the header cell shows the focus and has the screen reader '
      'focus', (tester) async {
    final semantics = tester.ensureSemantics();
    final app = _App();
    await pumpTable(
      tester,
      app.build(),
      theme: const MzTableThemeData(
        dataRowHeight: 30,
        cellTheme: MzTableCellThemeData(
          focusedBorder: BorderSide(color: _ring, width: 2),
        ),
      ),
    );
    final header = renderRow(tester, headerRow());
    expect(header, isNot(_paintsRing()));
    await _toHeader(tester, id: 'c');
    expect(_readerFocus(tester, 'c'), isTrue);
    // The ring around the header cell, as around a focused body cell.
    final row = renderRow(tester, headerRow());
    expect(row, _paintsRing());
    // Down: the header shows no cursor any more.
    await _key(tester, LogicalKeyboardKey.arrowDown);
    expect(_readerFocus(tester, 'c'), isFalse);
    semantics.dispose();
  });

  group('a collapsible group', () {
    List<MzColumnNode> grouped() => [
      _col('a'),
      MzColumnGroup(
        id: 'g',
        label: 'G',
        collapsible: true,
        children: [
          _col('b'),
          MzColumn(
            id: 'c',
            title: 'C',
            width: const MzColumnWidth.fixed(100),
            groupShow: MzColumnGroupShow.open,
            text: (i) => 'c$i',
          ),
        ],
      ),
      MzColumnGroup(
        id: 'h',
        label: 'H',
        collapsible: true,
        children: [_col('d')],
      ),
    ];

    testWidgets('Up reaches its band, Enter and Space fold it, Down comes '
        'back', (tester) async {
      final semantics = tester.ensureSemantics();
      final app = _App(columns: grouped());
      await pumpTable(tester, app.build(folds: true));
      await _toHeader(tester, id: 'c');
      expect(app.at?.column, 'c');
      await _key(tester, LogicalKeyboardKey.arrowUp);
      expect(
        app.at,
        const MzCellPosition.header(column: 'c', level: 1, byKeyboard: true),
      );
      final toggle = find.semantics.byPredicate(
        (node) =>
            node.label == 'G' &&
            node.getSemanticsData().flagsCollection.isButton,
      );
      expect(
        toggle.evaluate().single.getSemanticsData().flagsCollection.isFocused,
        Tristate.isTrue,
      );
      // No group above: Up stays.
      await _key(tester, LogicalKeyboardKey.arrowUp);
      expect(app.at?.headerLevel, 1);
      await _key(tester, LogicalKeyboardKey.enter);
      expect(app.folds.single, const MzColumnFoldChange('g', expanded: false));
      await _key(tester, LogicalKeyboardKey.space);
      expect(app.folds.last, const MzColumnFoldChange('g', expanded: true));
      // Right goes to the next group's band.
      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(app.at?.column, 'd');
      expect(app.at?.headerLevel, 1);
      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(app.at?.column, 'd');
      await _key(tester, LogicalKeyboardKey.arrowLeft);
      expect(app.at?.column, 'b');
      await _key(tester, LogicalKeyboardKey.arrowDown);
      expect(
        app.at,
        const MzCellPosition.header(column: 'b', byKeyboard: true),
      );
      await _key(tester, LogicalKeyboardKey.arrowDown);
      expect(app.at?.row, 0);
      semantics.dispose();
    });

    testWidgets('a closed group keeps its band on the cursor', (tester) async {
      final app = _App(columns: grouped());
      await pumpTable(tester, app.build(folds: true));
      await _toHeader(tester, id: 'c');
      await _key(tester, LogicalKeyboardKey.arrowUp);
      await _key(tester, LogicalKeyboardKey.enter);
      // The fold hid column c; the band keeps the cursor and opens again.
      expect(planOf(tester).leaves.map((c) => c.id), isNot(contains('c')));
      await _key(tester, LogicalKeyboardKey.enter);
      expect(app.folds.map((f) => f.expanded), [false, true]);
      await _key(tester, LogicalKeyboardKey.enter);
      await _key(tester, LogicalKeyboardKey.arrowDown);
      expect(app.at?.isHeader, isTrue);
      expect(app.at?.headerLevel, 0);
      expect(app.at?.column, 'b');
    });

    testWidgets('without onFoldChanged Up stays on the header row', (
      tester,
    ) async {
      final app = _App(columns: grouped());
      await pumpTable(tester, app.build());
      await _toHeader(tester, id: 'c');
      await _key(tester, LogicalKeyboardKey.arrowUp);
      expect(app.at?.headerLevel, 0);
    });
  });
}

// ---- header/mz_header_keys_test.dart ----
// A header cell the keys are on keeps the keys when a setting that wraps
// or adds to the header flips (the filter row, the column menu, column
// reorder, row reorder): the cursor stays on the cell and the table keeps
// the keyboard focus.
//
// Ported from the legacy test/legacy/header/mz_header_row_focus_flip_test.dart.
// Contract changes, each from its clause:
//  * Lead ruling on st6d: the header is on the table's one cursor
//    (`MzCellPosition.header`); a header cell has no focus node of its
//    own, so "the focused header cell" is the cursor's header column while
//    the table holds the focus (legacy read the primary focus's cell).
//  * The keys come with `MzTableNavigation` (legacy's header took Tab on
//    its own); the header is reached as in header/mz_header_keys_test.dart,
//    Up from the first row.
//  * Blueprint 2.2: the rows are indexes (`MzTable.builder`).

MzColumn _column(String id, {MzColumnPin? pin}) => MzColumn(
  id: id,
  title: id,
  width: const MzColumnWidth.fixed(120),
  pin: pin ?? MzColumnPin.none,
  text: (i) => '$id$i',
);

typedef _Flags = ({bool filterRow, bool menu, bool reorder, bool rows});

class _Table {
  late final ValueNotifier<_Flags> settings;
  final controller = MzTableController();
  final focus = FocusNode(debugLabel: 'table');

  /// The header column the keys are on, or null for none (or the focus
  /// outside the table).
  Object? get focused => switch (controller.cursor.value) {
    final at? when at.isHeader && focus.hasFocus => at.column,
    _ => null,
  };
}

Future<_Table> _pump(
  WidgetTester tester, {
  required _Flags flags,
  double? cacheExtent,
  bool rowsWhileUnsorted = false,
}) async {
  final table = _Table()..settings = ValueNotifier<_Flags>(flags);
  addTearDown(table.settings.dispose);
  addTearDown(table.controller.dispose);
  addTearDown(table.focus.dispose);
  // The table reports a sort from the header; the app keeps it.
  final sorts = ValueNotifier<List<MzSortKey>>(const []);
  addTearDown(sorts.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Material(
        child: Column(
          children: [
            // Outside the table: where the focus would fall back to.
            TextButton(onPressed: () {}, child: const Text('Reset')),
            SizedBox(
              width: 600,
              height: 200,
              child: ListenableBuilder(
                listenable: Listenable.merge([table.settings, sorts]),
                builder: (context, _) {
                  final flags = table.settings.value;
                  return MzTable.builder(
                    rowCount: 2,
                    rowKey: (i) => i,
                    columns: [
                      _column('a', pin: MzColumnPin.leading),
                      for (var i = 0; i < 5; i++) _column('c$i'),
                      // Reachable only through its menu or its move.
                      _column('n'),
                      _column('z', pin: MzColumnPin.trailing),
                    ],
                    controller: table.controller,
                    focusNode: table.focus,
                    navigation: const MzTableNavigation.cells(),
                    sorting: MzTableSorting(
                      sortKeys: sorts.value,
                      onSort: (change) => sorts.value = change.keys,
                      // Every column sorts unless canSort says no.
                      canSort: (column) => column.id != 'n',
                    ),
                    filtering: flags.filterRow
                        ? MzTableFiltering(onChanged: (_) {})
                        : null,
                    columnMenu: flags.menu ? const MzColumnMenu() : null,
                    columnReordering: flags.reorder
                        ? MzColumnReordering(onReorder: (_) {})
                        : null,
                    // As collection_view's CVReorder(enabled: unsorted).
                    rowReordering:
                        flags.rows &&
                            (!rowsWhileUnsorted || sorts.value.isEmpty)
                        ? MzRowReordering(onReorder: (_) {})
                        : null,
                    performance: MzTablePerformance(
                      columnCacheExtent:
                          cacheExtent ??
                          MzTablePerformance.defaultColumnCacheExtent,
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return table;
}

/// Onto the header's first cell (Up from the first row), then Right
/// [right] times.
Future<void> _toHeader_1(WidgetTester tester, _Table table, int right) async {
  await tester.tapAt(cellRect(tester, dataRow(0), 'a')!.center);
  await tester.pumpAndSettle();
  // Through the filter row's box when it shows.
  for (var i = 0; i < 3 && table.focused == null; i++) {
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
  }
  expect(table.focused, 'a');
  for (var i = 0; i < right; i++) {
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
  }
}

void _run1() {
  const off = (filterRow: false, menu: false, reorder: false, rows: false);
  final flips = <String, _Flags Function(_Flags)>{
    'filterRow': (f) => (
      filterRow: !f.filterRow,
      menu: f.menu,
      reorder: f.reorder,
      rows: f.rows,
    ),
    'menu': (f) => (
      filterRow: f.filterRow,
      menu: !f.menu,
      reorder: f.reorder,
      rows: f.rows,
    ),
    'reorder': (f) => (
      filterRow: f.filterRow,
      menu: f.menu,
      reorder: !f.reorder,
      rows: f.rows,
    ),
    // Row reorder wraps every slot of the rows' list, the header's
    // included.
    'rowReordering': (f) => (
      filterRow: f.filterRow,
      menu: f.menu,
      reorder: f.reorder,
      rows: !f.rows,
    ),
  };
  for (final cacheExtent in [null, 50.0]) {
    for (final MapEntry(key: name, value: flip) in flips.entries) {
      testWidgets('a header cell keeps the keys as $name flips '
          '(cache $cacheExtent)', (tester) async {
        final table = await _pump(tester, flags: off, cacheExtent: cacheExtent);
        await _toHeader_1(tester, table, 2);
        expect(table.focused, 'c1');
        table.settings.value = flip(table.settings.value);
        await tester.pumpAndSettle();
        expect(table.focused, 'c1', reason: '$name on');
        table.settings.value = flip(table.settings.value);
        await tester.pumpAndSettle();
        expect(table.focused, 'c1', reason: '$name off');
        // The arrows go on from there.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pumpAndSettle();
        expect(table.focused, 'c2');
      });
    }
  }

  testWidgets('the keys stay through every flip with the rest on', (
    tester,
  ) async {
    final table = await _pump(
      tester,
      flags: (filterRow: true, menu: true, reorder: true, rows: true),
    );
    await _toHeader_1(tester, table, 1);
    expect(table.focused, 'c0');
    for (final flip in [...flips.values, ...flips.values]) {
      table.settings.value = flip(table.settings.value);
      await tester.pumpAndSettle();
      expect(table.focused, 'c0', reason: '${table.settings.value}');
    }
  });

  // A sort from the header turns row reorder off (an app that reorders
  // only unsorted rows), so the header's slot loses its reorder wrapper,
  // and gets it back with the third sort.
  for (final rows in [false, true]) {
    for (final key in [LogicalKeyboardKey.enter, LogicalKeyboardKey.space]) {
      testWidgets('a header cell sorted by ${key.keyLabel} keeps the keys '
          '(row reorder $rows)', (tester) async {
        final table = await _pump(
          tester,
          flags: (filterRow: false, menu: false, reorder: false, rows: rows),
          rowsWhileUnsorted: true,
        );
        await _toHeader_1(tester, table, 2);
        expect(table.focused, 'c1');
        for (var i = 0; i < 3; i++) {
          await tester.sendKeyEvent(key);
          await tester.pumpAndSettle();
          expect(table.focused, 'c1', reason: 'sort $i');
        }
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pumpAndSettle();
        expect(table.focused, 'c2');
      });
    }
  }

  // A cell whose only action goes keeps the keys. Legacy then took it out
  // of the header's stops (a header cell took the focus only for an
  // action); on the one cursor (lead ruling on st6d) the header's stops
  // are its row's columns, so the keys come back to it (for review, st9d
  // report).
  for (final name in ['menu', 'reorder']) {
    testWidgets('a cell keeps the keys as its last action ($name) goes', (
      tester,
    ) async {
      final table = await _pump(tester, flags: flips[name]!(off));
      await _toHeader_1(tester, table, 6);
      expect(table.focused, 'n');
      table.settings.value = flips[name]!(table.settings.value);
      await tester.pumpAndSettle();
      expect(table.focused, 'n', reason: '$name off');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      expect(table.focused, 'c4');
      // Still a stop: every shown column is one.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(table.focused, 'n');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(table.focused, 'z');
    });
  }
}

// ---- header/mz_header_keys_test.dart ----
// The header cells the keys reach show the keyboard focus by the focused
// cells' 3:1 ring (WCAG 1.4.11), not only by a tint (about 1.2:1): the
// select-all checkbox, and a minimized column's restore strip, which Enter
// opens.

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

/// The focus ring the table's theme gives the focused cells.
BorderSide _ring_2(WidgetTester tester) =>
    MzTableTheme.of(tester.element(headerRow())).cellTheme.focusedBorder!;

PaintPattern _paintsRing_2(Color color) => paints
  ..something(
    (method, args) =>
        method == #drawRect &&
        (args[1] as Paint).color.toARGB32() == color.toARGB32(),
  );

/// The header ring: wide enough, 3:1 on the surface; the tint alone is not.
void _expectRing(WidgetTester tester) {
  final ring = _ring_2(tester);
  final surface = MzTableTokens.of(tester.element(headerRow())).colors.surface;
  expect(ring.width, greaterThanOrEqualTo(2));
  expect(_contrast(ring.color, surface), greaterThanOrEqualTo(3));
  expect(renderRow(tester, headerRow()), _paintsRing_2(ring.color));
}

void _run2() {
  testWidgets('the focused select-all checkbox shows a 3:1 ring', (
    tester,
  ) async {
    var selected = MzSelectedRows.none;
    await pumpTable(
      tester,
      StatefulBuilder(
        builder: (context, setState) => MzTable.builder(
          rowCount: 5,
          rowKey: (i) => i,
          columns: keyColumns(['a', 'b']),
          navigation: const MzTableNavigation.cells(),
          selection: MzTableSelection.rows(
            selected: selected,
            onChanged: (change) =>
                setState(() => selected = change.applyTo(selected)),
            checkboxColumn: const MzCheckboxColumn(),
            selectOnTap: null,
          ),
        ),
      ),
    );
    expect(
      renderRow(tester, headerRow()),
      isNot(_paintsRing_2(_ring_2(tester).color)),
    );
    // The first row's checkbox cell, then Up onto the select-all box.
    await tester.tapAt(cellRect(tester, dataRow(0), 'a')!.center);
    await tester.pump();
    await key(tester, LogicalKeyboardKey.arrowLeft);
    await key(tester, LogicalKeyboardKey.arrowUp);
    _expectRing(tester);
    // Its tint alone would not do.
    final tint = MzTableTokens.of(tester.element(headerRow())).colors.focus;
    final surface = MzTableTokens.of(tester.element(headerRow()))
        .colors
        .surface;
    expect(_contrast(Color.alphaBlend(tint, surface), surface), lessThan(3));
  });

  testWidgets('the focused restore strip shows a 3:1 ring; Enter opens it', (
    tester,
  ) async {
    final events = <MzColumnHidingChange>[];
    var minimized = true;
    await pumpTable(
      tester,
      StatefulBuilder(
        builder: (context, setState) => MzTable.builder(
          rowCount: 5,
          rowKey: (i) => i,
          columns: [
            for (final c in keyColumns(['name', 'city', 'age']))
              if (c case MzColumn(id: 'city'))
                c.copyWith(minimized: minimized)
              else
                c,
          ],
          navigation: const MzTableNavigation.cells(),
          columnHiding: MzColumnHiding(
            onChanged: (change) {
              events.add(change);
              setState(() => minimized = false);
            },
          ),
        ),
      ),
    );
    await tester.tapAt(cellRect(tester, dataRow(0), 'name')!.center);
    await tester.pump();
    await key(tester, LogicalKeyboardKey.arrowUp);
    // The arrows stop at the strip on the header (the rows' skip it).
    await key(tester, LogicalKeyboardKey.arrowRight);
    _expectRing(tester);
    await key(tester, LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(events, [
      const MzColumnMinimizeChange(['city'], minimized: false),
    ]);
    expect(minimized, isFalse);
  });
}

// ---- header/mz_header_keys_test.dart ----
// A keyboard sort is said on iOS, where VoiceOver reads neither the input
// focus nor a node's new state: a header sorted with Enter changed only
// its node's value.

void _run3() {
  testWidgets('a keyboard sort is announced on iOS', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final semantics = tester.ensureSemantics();
    var keys = const <MzSortKey>[];
    await pumpTable(
      tester,
      StatefulBuilder(
        builder: (context, setState) => MzTable.builder(
          rowCount: people.length,
          rowKey: (i) => people[i].id,
          columns: personColumns(),
          sorting: MzTableSorting(
            sortKeys: keys,
            onSort: (r) => setState(() => keys = r.keys),
          ),
          navigation: const MzTableNavigation.cells(),
        ),
      ),
    );
    // The Name header: a tap on the first row, then Up.
    await tester.tapAt(cellRect(tester, dataRow(0), 'name')!.center);
    await tester.pump();
    await key(tester, LogicalKeyboardKey.arrowUp);
    tester.takeAnnouncements();
    await key(tester, LogicalKeyboardKey.enter);
    await tester.pump();
    final sorted = keys.toList();
    final said = [for (final a in tester.takeAnnouncements()) a.message];
    debugDefaultTargetPlatformOverride = null;
    semantics.dispose();
    expect(sorted, [const MzSortKey('name')]);
    expect(
      said.where((m) => m.contains('sorted ascending')),
      isNotEmpty,
      reason: 'announcements: $said',
    );
  });

  testWidgets(
    'header cursor with null column ignores keys and synchronous unmount '
    'in onCursorChanged or onSort does not throw',
    (tester) async {
      final controller = MzTableController();
      addTearDown(controller.dispose);
      var show = true;
      var unmountOnSort = false;
      var unmountOnCursor = false;
      late StateSetter rebuild;

      await pumpTable(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            if (!show) return const SizedBox.shrink();
            return MzTable.builder(
              controller: controller,
              rowCount: people.length,
              rowKey: (i) => people[i].id,
              columns: personColumns(),
              navigation: MzTableNavigation.cells(
                onCursorChanged: (_) {
                  if (unmountOnCursor) setState(() => show = false);
                },
              ),
              sorting: MzTableSorting(
                sortKeys: const [],
                onSort: (_) {
                  if (unmountOnSort) setState(() => show = false);
                },
              ),
            );
          },
        ),
      );

      // Focus table then set malformed header position (column: null).
      await tester.tapAt(cellRect(tester, dataRow(0), 'name')!.center);
      await tester.pump();
      controller.cursor.value = const MzCellPosition(row: -1);
      await tester.pump();
      await key(tester, LogicalKeyboardKey.arrowRight);
      await key(tester, LogicalKeyboardKey.enter);
      await chord(tester, LogicalKeyboardKey.shiftLeft, LogicalKeyboardKey.f10);
      expect(tester.takeException(), isNull);

      // Navigate onto header, press End & Home, then unmount synchronously.
      controller.cursor.value = const MzCellPosition.header(column: 'name');
      await tester.pump();
      await key(tester, LogicalKeyboardKey.end);
      expect(controller.cursor.value?.column, 'age');
      await key(tester, LogicalKeyboardKey.home);
      expect(controller.cursor.value?.column, 'name');
      // Ctrl+End jumps out of header to table end.
      await chord(
        tester,
        LogicalKeyboardKey.controlLeft,
        LogicalKeyboardKey.end,
      );
      expect(controller.cursor.value?.row, greaterThanOrEqualTo(0));
      // Back to header and unmount inside onSort.
      controller.cursor.value = const MzCellPosition.header(column: 'name');
      await tester.pump();
      unmountOnSort = true;
      await key(tester, LogicalKeyboardKey.enter);
      await tester.pump();
      expect(show, isFalse);
      expect(tester.takeException(), isNull);

      // Remount and unmount synchronously inside onCursorChanged from header.
      unmountOnSort = false;
      rebuild(() => show = true);
      await tester.pump();
      await tester.tapAt(cellRect(tester, dataRow(0), 'name')!.center);
      await tester.pump();
      await key(tester, LogicalKeyboardKey.arrowUp);
      unmountOnCursor = true;
      await key(tester, LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(show, isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('row focus mode header navigation and filter focus', (
    tester,
  ) async {
    final controller = MzTableController();
    addTearDown(controller.dispose);
    await pumpTable(
      tester,
      MzTable.builder(
        controller: controller,
        rowCount: people.length,
        rowKey: (i) => people[i].id,
        columns: personColumns(),
        navigation: const MzTableNavigation.rows(),
        filtering: const MzTableFiltering(),
      ),
    );
    await tester.tapAt(cellRect(tester, dataRow(0), 'name')!.center);
    await tester.pump();
    await key(tester, LogicalKeyboardKey.arrowUp);
    // ArrowUp from row 0 moves through filter row or onto header.
    await key(tester, LogicalKeyboardKey.arrowUp);
    expect(controller.cursor.value?.isHeader, isTrue);
    // ArrowDown from header focuses filter box.
    await key(tester, LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('focusOnEntry keeps focus on header when already onHeader', (
    tester,
  ) async {
    final focus = FocusNode();
    final controller = MzTableController();
    addTearDown(focus.dispose);
    addTearDown(controller.dispose);
    await pumpTable(
      tester,
      MzTable.builder(
        focusNode: focus,
        controller: controller,
        rowCount: people.length,
        rowKey: (i) => people[i].id,
        columns: personColumns(),
        navigation: const MzTableNavigation.cells(focusOnEntry: true),
      ),
    );
    controller.cursor.value = const MzCellPosition.header(column: 'name');
    focus.requestFocus();
    await tester.pump();
    expect(controller.cursor.value?.isHeader, isTrue);
  });
}
