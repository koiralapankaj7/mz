import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart'
    show MzSliverCounters, debugMzSliverCounters;
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/rows/raw_mz_table_row.dart';

import '../support/perf_harness.dart';
import '../support/semantics.dart';
import '../support/table_harness.dart';

void main() {
  _run0(); // mz_table_header
  _run1(); // mz_table_header_gestures
  _run2(); // mz_table_header_hooks
  _run3(); // mz_table_header_layout
  _run4(); // mz_table_header_maintain_state
  _run5(); // mz_table_header_regions
  _run6(); // mz_table_header_reuse
  _run7(); // mz_table_header_sideways_cost
  _run8(); // mz_table_header_sort_priority
  _run9(); // mz_table_header_table
  _run10(); // mz_table_header_width
}

// ---- header/mz_table_header_test.dart ----
void _run0() {
  test('equal by value', () {
    expect(const MzTableHeader(height: 3), const MzTableHeader(height: 3));
    expect(const MzTableHeader(), isNot(const MzTableHeader(pinned: false)));
    expect(
      const MzTableHeader(pinned: false).toString(),
      contains('scrolls with rows'),
    );
  });

  testWidgets('paints the columns labels at the header height', (tester) async {
    await pumpApp(
      tester,
      MzTable.builder(
        rowCount: 2,
        columns: testColumns(more: 1),
        header: const MzTableHeader(height: 30),
      ),
    );
    final header = rowsOf(tester, role: MzTableRowRole.header).single;
    expect(header.size.height, 30);
    expect(header.debugCellTexts, {'id': 'Id', 'name': 'Name', 'c0': 'Col 0'});
  });

  testWidgets('cellBuilder builds a cell; null paints the label', (
    tester,
  ) async {
    await pumpApp(
      tester,
      MzTable.builder(
        rowCount: 1,
        columns: testColumns(more: 0),
        header: MzTableHeader(
          cellBuilder: (context, column) =>
              column.id == 'name' ? const Text('Built name') : null,
        ),
      ),
    );
    expect(find.text('Built name'), findsOneWidget);
    final header = rowsOf(tester, role: MzTableRowRole.header).single;
    expect(header.debugCellTexts, {'id': 'Id'});
  });

  testWidgets("a column's headerBuilder builds its cell", (tester) async {
    await pumpApp(
      tester,
      MzTable.builder(
        rowCount: 1,
        columns: [
          MzColumn(
            id: 'a',
            title: 'A',
            headerBuilder: (context) => const Text('Own A'),
          ),
        ],
      ),
    );
    expect(find.text('Own A'), findsOneWidget);
  });

  // A column that moves or resizes carries its drag source and semantics
  // around its header cell: the cell is still the app's widget, never the
  // column's label in its place (the label named an untitled column by
  // its id).
  for (final (name, moves) in [('moves', true), ('resizes', false)]) {
    testWidgets("a column that $name keeps its headerBuilder's cell", (
      tester,
    ) async {
      await pumpApp(
        tester,
        MzTable.builder(
          rowCount: 1,
          columnReordering: moves
              ? MzColumnReordering(onReorder: (_) {})
              : null,
          columnResizing: moves ? null : MzColumnResizing(onResize: (_) {}),
          columns: [
            MzColumn(
              id: 'a',
              width: const MzColumnWidth.resizable(100),
              headerBuilder: (context) => const Text('Own A'),
            ),
          ],
        ),
      );
      expect(find.text('Own A'), findsOneWidget);
      expect(find.text('a'), findsNothing);
    });
  }

  testWidgets('pinned: false scrolls the header away', (tester) async {
    final vertical = ScrollController();
    addTearDown(vertical.dispose);
    await pumpApp(
      tester,
      MzTable.builder(
        rowCount: 100,
        columns: testColumns(more: 0),
        header: const MzTableHeader(pinned: false),
        verticalDetails: ScrollableDetails.vertical(controller: vertical),
      ),
    );
    vertical.jumpTo(500);
    await tester.pump();
    expect(rowsOf(tester, role: MzTableRowRole.header), isEmpty);
  });
}

// ---- header/mz_table_header_test.dart ----
// The header's column gestures (MzTableHeader.onColumnTap,
// onColumnDoubleTap, onColumnLongPress, onColumnSecondaryTap), heard by
// the header row's own recognizers (no recognizer per cell): each reports
// its column; the intent onColumnTap returns decides what the tap does
// next (sort, select, nothing); a double tap holds a single tap's sort
// until the double tap timeout; a secondary tap or a hold the app hears
// opens no column menu. And a mouse that comes straight onto a header
// cell shows its tooltip without moving again.
//
// Ported from the gestures group of
// test/legacy/header/mz_table_header_test.dart, the double tap cases of
// test/legacy/header/mz_header_row_gestures_test.dart and of
// test/legacy/sorting/mz_table_sorting_test.dart. Contract change: the
// header labels are painted, so a tap goes where the header row paints a
// label; the sort is the app's (MzSortChange), the selection the table's
// range (MzCellRangeChange).

MzColumn _person(String id, {String? tooltip}) => MzColumn(
  id: id,
  title: '${id[0].toUpperCase()}${id.substring(1)}',
  width: const MzColumnWidth.fixed(100),
  headerTooltip: tooltip,
  text: (i) => '$id $i',
);

/// Name, then a group of City and Age, as legacy's banded columns.
List<MzColumnNode> _columns() => [
  _person('name'),
  MzColumnGroup(
    id: 'where',
    label: 'Where',
    children: [_person('city'), _person('age')],
  ),
];

Widget _table({
  MzTableHeader header = const MzTableHeader(),
  MzTableSorting? sorting,
  MzTableSelection? selection,
  MzColumnMenu? columnMenu,
  MzColumnHiding? columnHiding,
  List<MzColumnNode>? columns,
}) => MzTable.builder(
  rowCount: 3,
  columns: columns ?? _columns(),
  itemExtent: 30,
  header: header,
  sorting: sorting,
  selection: selection,
  columnMenu: columnMenu,
  columnHiding: columnHiding,
);

/// Where the header row paints column [id]'s label, globally.
Offset _label(WidgetTester tester, String id) =>
    textRect(tester, headerRow(), id)!.center;

void _run1() {
  group('gestures', () {
    testWidgets('onColumnTap, onColumnLongPress and onColumnSecondaryTap '
        'report the column', (tester) async {
      final taps = <String>[];
      await pumpTable(
        tester,
        _table(
          header: MzTableHeader(
            onColumnTap: (column) {
              taps.add('tap ${column.id}');
              return null;
            },
            onColumnLongPress: (column) => taps.add('long ${column.id}'),
            onColumnSecondaryTap: (column, position) =>
                taps.add('secondary ${column.id}'),
          ),
        ),
      );
      await tester.tapAt(_label(tester, 'city'));
      // The header row's one tap recognizer counts a quick second press
      // as a double tap held (TapAndPanGestureRecognizer), so the hold
      // comes after the double tap timeout.
      await tester.pump(kDoubleTapTimeout);
      await tester.longPressAt(_label(tester, 'age'));
      await tester.tapAt(_label(tester, 'name'), buttons: kSecondaryButton);
      await tester.pump();
      expect(taps, ['tap city', 'long age', 'secondary name']);
    });

    testWidgets('a tap with onColumnTap also sorts a sortable column', (
      tester,
    ) async {
      final taps = <Object>[];
      final requests = <MzSortChange>[];
      await pumpTable(
        tester,
        _table(
          header: MzTableHeader(
            onColumnTap: (column) {
              taps.add(column.id);
              return null;
            },
          ),
          sorting: MzTableSorting(sortKeys: const [], onSort: requests.add),
        ),
      );
      await tester.tapAt(_label(tester, 'city'));
      await tester.pump();
      expect(taps, ['city']);
      expect(requests.single.columnId, 'city');
    });

    testWidgets('the intent onColumnTap returns decides: select selects a '
        'sortable column, handled does nothing more, sort sorts', (
      tester,
    ) async {
      final requests = <MzSortChange>[];
      final selected = <MzCellRangeChange>[];
      MzColumnIntent? intent;
      await pumpTable(
        tester,
        _table(
          header: MzTableHeader(onColumnTap: (column) => intent),
          sorting: MzTableSorting(sortKeys: const [], onSort: requests.add),
          selection: MzTableSelection.columns(onRangeChanged: selected.add),
        ),
      );
      intent = MzColumnIntent.select;
      await tester.tapAt(_label(tester, 'city'));
      await tester.pump(kDoubleTapTimeout);
      expect(requests, isEmpty);
      expect(selected.single.columns, {'city'});
      intent = MzColumnIntent.handled;
      await tester.tapAt(_label(tester, 'age'));
      await tester.pump(kDoubleTapTimeout);
      expect(requests, isEmpty);
      expect(selected, hasLength(1));
      intent = MzColumnIntent.sort;
      await tester.tapAt(_label(tester, 'age'));
      await tester.pump(kDoubleTapTimeout);
      expect(requests.single.columnId, 'age');
      expect(selected, hasLength(1));
    });

    testWidgets('without onColumnTap a tap selects a column the table does '
        'not sort, Ctrl toggles and Shift selects a contiguous range', (
      tester,
    ) async {
      final selected = <MzCellRangeChange>[];
      await pumpTable(
        tester,
        _table(
          selection: MzTableSelection.columns(onRangeChanged: selected.add),
        ),
      );
      await tester.tapAt(_label(tester, 'city'));
      await tester.pump(kDoubleTapTimeout);
      expect(selected.last.columns, {'city'});
      await tester.tapAt(_label(tester, 'age'));
      await tester.pump(kDoubleTapTimeout);
      expect(selected.last.columns, {'age'});
      // Ctrl+click toggles a non-contiguous column.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.tapAt(_label(tester, 'name'));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump(kDoubleTapTimeout);
      expect(selected.last.columns, {'age', 'name'});
      // Plain click keeps 'age' alone; Shift+click 'name' selects the
      // contiguous range name..age (including 'city').
      await tester.tapAt(_label(tester, 'age'));
      await tester.pump(kDoubleTapTimeout);
      expect(selected.last.columns, {'age'});
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.tapAt(_label(tester, 'name'));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump(kDoubleTapTimeout);
      expect(selected.last.columns, {'name', 'city', 'age'});
    });

    testWidgets('a secondary tap opens the column menu unless '
        'onColumnSecondaryTap is set', (tester) async {
      final secondary = <Object>[];
      Widget build({required bool reports}) => _table(
        columnMenu: const MzColumnMenu(),
        // Hide column shows with a hiding callback (rule 10).
        columnHiding: MzColumnHiding(onChanged: (_) {}),
        header: MzTableHeader(
          onColumnSecondaryTap: reports
              ? (column, _) => secondary.add(column.id)
              : null,
        ),
      );
      await pumpTable(tester, build(reports: false));
      await tester.tapAt(_label(tester, 'city'), buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      expect(find.text('Hide column'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      await pumpTable(tester, build(reports: true));
      await tester.tapAt(_label(tester, 'city'), buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      expect(secondary, ['city']);
      expect(find.text('Hide column'), findsNothing);
    });

    testWidgets('a hold onColumnLongPress hears opens no column menu', (
      tester,
    ) async {
      final held = <Object>[];
      await pumpTable(
        tester,
        _table(
          columnMenu: const MzColumnMenu(),
          columnHiding: MzColumnHiding(onChanged: (_) {}),
          header: MzTableHeader(onColumnLongPress: (c) => held.add(c.id)),
        ),
      );
      await tester.longPressAt(_label(tester, 'city'));
      await tester.pumpAndSettle();
      expect(held, ['city']);
      expect(find.text('Hide column'), findsNothing);
    });
  });

  group('double tap', () {
    testWidgets('onColumnDoubleTap hears a double tap; a single tap still '
        'sorts after the timeout', (tester) async {
      final requests = <MzSortChange>[];
      final doubled = <Object>[];
      await pumpTable(
        tester,
        _table(
          header: MzTableHeader(
            onColumnDoubleTap: (column) => doubled.add(column.id),
          ),
          sorting: MzTableSorting(sortKeys: const [], onSort: requests.add),
        ),
      );
      await tester.tapAt(_label(tester, 'city'));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(_label(tester, 'city'));
      await tester.pumpAndSettle();
      expect(doubled, ['city']);
      expect(requests, isEmpty);

      await tester.tapAt(_label(tester, 'name'));
      await tester.pump();
      expect(requests, isEmpty, reason: 'held for a second tap');
      await tester.pumpAndSettle(kDoubleTapTimeout);
      expect(requests.single.columnId, 'name');
      expect(requests.single.order, MzSortOrder.ascending);
      expect(doubled, ['city']);
    });

    testWidgets('without onColumnDoubleTap a tap sorts at once', (
      tester,
    ) async {
      final requests = <MzSortChange>[];
      await pumpTable(
        tester,
        _table(
          sorting: MzTableSorting(sortKeys: const [], onSort: requests.add),
        ),
      );
      await tester.tapAt(_label(tester, 'name'));
      await tester.pump();
      expect(requests.single.columnId, 'name');
    });
  });

  testWidgets('a mouse that comes straight onto a header cell shows its '
      'tooltip without moving again', (tester) async {
    await pumpTable(
      tester,
      _table(
        columns: [
          _person('name', tooltip: 'Full name'),
          _person('city', tooltip: 'Home town'),
        ],
      ),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    // Added right over the cell: its first event there is the enter.
    await mouse.addPointer(location: _label(tester, 'city'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Home town'), findsOneWidget);
    expect(find.text('Full name'), findsNothing);
  });
}

// ---- header/mz_table_header_test.dart ----
// Header and footer hooks: per-column header cell builders (null paints
// the label) and the group bands' builder, the header partsBuilder as the
// legacy cellWrapper, sortIconBuilder and a label that follows the sort
// (MzHeaderCellParts.copyWith), the app's sort on the icons and the
// semantics, multi-key indexes, label styles by sort, hover and keyboard
// focus, the label styles' resolution, the header height over the
// theme's, the sliver form's header and its sort tap, and the footer
// row's cells, height, text style and place.
//
// The 1:1 port of test/legacy/header/mz_header_row_hooks_test.dart (rows
// by index, the header labels painted, read where the header row paints
// them). The legacy cellWrapper and sortIconBuilder are partsBuilder
// here: it gets every cell's parts and state and returns its widget, the
// cell's tap, keys and semantics staying the table's. Ported elsewhere:
// the header keys (the arrows, Enter) in header/mz_header_keys_test.dart,
// the column menu's keys (Shift+F10, the ContextMenu key) in
// columns/mz_column_menu_host_test.dart, headerTooltip in
// cells/mz_cell_tooltips_test.dart. Not ported: `focusable: false` (the
// header is a place of the table's one cursor, st6c ruling 2: no focus
// node to opt out of) and the tooltip of the keyboard-focused header cell
// (the focused cell's tooltip, stage 3, cells/mz_cell_tooltips_test.dart
// lists it).

const _names = ['one', 'two', 'three'];

MzColumn _col(String id) => MzColumn(
  id: id,
  width: const MzColumnWidth.fixed(100),
  title: 'h-$id',
  text: (row) => '${_names[row % 3]}-$id',
);

List<MzColumnNode> _columns_2() => [
  _col('a'),
  MzColumnGroup(id: 'money', label: 'Money', children: [_col('b'), _col('c')]),
];

Widget _table_2({
  MzTableHeader? header = const MzTableHeader(),
  MzTableFooter? footer,
  int rowCount = 3,
}) => MzTable(
  delegate: MzTableBuilderDelegate(rowCount: rowCount),
  columns: _columns_2(),
  header: header,
  footer: footer,
);

/// The sort the app keeps from the table's reports.
var _sort = <MzSortKey>[];

MzSortOrder? _orderOf(Object id) {
  for (final key in _sort) {
    if (key.columnId == id) return key.order;
  }
  return null;
}

bool _canSort(MzColumn column) => !const {'a', 'qty'}.contains(column.id);

/// A table sorted by [_sort] (pumped again on a report, or by
/// [rebuild]), as the legacy test's.
Widget _sorted({
  MzTableHeader header = const MzTableHeader(),
  bool multiSort = false,
  bool keys = false,
  void Function(StateSetter setState)? rebuild,
}) => StatefulBuilder(
  builder: (context, setState) {
    rebuild?.call(setState);
    return MzTable(
      delegate: const MzTableBuilderDelegate(rowCount: 3),
      columns: _columns_2(),
      header: header,
      navigation: keys ? const MzTableNavigation.cells() : null,
      sorting: MzTableSorting(
        sortKeys: _sort,
        multiSort: multiSort,
        onSort: (change) => setState(() => _sort = change.keys),
        canSort: _canSort,
      ),
    );
  },
);

/// The style column [id]'s header label shows in: a widget label's, else
/// the one the header row paints it in.
TextStyle? _labelStyle(WidgetTester tester, Object id) {
  final widget = find.text('h-$id');
  if (widget.evaluate().isNotEmpty) return _styleOf(tester, 'h-$id');
  return renderRow(tester, headerRow()).debugTextStyles[id];
}

/// The band row's render object.
RenderMzTableRow _band(WidgetTester tester) =>
    rowsOf(tester, role: MzTableRowRole.band).single;

Widget _host(Widget child, {MzTableThemeData? theme}) => MaterialApp(
  home: Scaffold(
    body: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 600,
        height: 400,
        child: MzTableTheme(
          data: theme ?? const MzTableThemeData(dataRowHeight: 30),
          child: child,
        ),
      ),
    ),
  ),
);

TextStyle? _styleOf(WidgetTester tester, String text) => tester
    .widget<RichText>(
      find.descendant(of: find.text(text), matching: find.byType(RichText)),
    )
    .text
    .style;

void _run2() {
  setUp(() => _sort = []);

  testWidgets('cellBuilder and groupCellBuilder build header cells; null '
      'falls back to the column', (tester) async {
    await tester.pumpWidget(
      _host(
        _table_2(
          header: MzTableHeader(
            cellBuilder: (context, column) =>
                column.id == 'a' ? null : Text('custom-${column.id}'),
            groupCellBuilder: (context, group) => Text('band-${group.id}'),
          ),
        ),
      ),
    );
    expect(renderRow(tester, headerRow()).debugCellTexts['a'], 'h-a');
    expect(find.text('custom-b'), findsOneWidget);
    expect(find.text('custom-c'), findsOneWidget);
    expect(find.text('band-money'), findsOneWidget);
    expect(_band(tester).debugCellTexts.values, isNot(contains('Money')));
  });

  testWidgets('partsBuilder wraps every leaf cell, inside its gestures (the '
      'legacy cellWrapper)', (tester) async {
    final wrapped = <Object>[];
    await tester.pumpWidget(
      _host(
        _sorted(
          header: MzTableHeader(
            partsBuilder: (context, parts) {
              wrapped.add(parts.column.id);
              return KeyedSubtree(
                key: ValueKey('wrap-${parts.column.id}'),
                child: parts.arrange(),
              );
            },
          ),
        ),
      ),
    );
    expect(wrapped, containsAll(<Object>['a', 'b', 'c']));
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('wrap-b')),
        matching: find.text('h-b'),
      ),
      findsOneWidget,
    );
    // The wrapped cell still sorts on tap.
    await tester.tap(find.text('h-b'));
    await tester.pump();
    expect(_orderOf('b'), MzSortOrder.ascending);
  });

  testWidgets('a copy of the parts with its own sort icon (the legacy '
      'sortIconBuilder) and a label that follows the sort', (tester) async {
    await tester.pumpWidget(
      _host(
        _sorted(
          header: MzTableHeader(
            partsBuilder: (context, parts) => parts
                .copyWith(
                  label: Text('${parts.column.label} ${parts.sortOrder?.name}'),
                  sortIcon: switch (parts.sortOrder) {
                    MzSortOrder.ascending => const Icon(Icons.arrow_circle_up),
                    MzSortOrder.descending => const Icon(
                      Icons.arrow_circle_down,
                    ),
                    null => null,
                  },
                )
                .arrange(),
          ),
        ),
      ),
    );
    expect(find.text('h-b null'), findsOneWidget);
    await tester.tap(find.text('h-b null'));
    await tester.pump();
    expect(_orderOf('b'), MzSortOrder.ascending);
    expect(find.text('h-b ascending'), findsOneWidget);
    expect(find.byIcon(Icons.arrow_circle_up), findsOneWidget);
    expect(find.byIcon(Icons.arrow_upward), findsNothing);
    await tester.tap(find.text('h-b ascending'));
    await tester.pump();
    expect(find.byIcon(Icons.arrow_circle_down), findsOneWidget);
    // The copy keeps the cell's state and the parts it does not replace.
    final parts = MzHeaderCellParts(
      column: _col('x'),
      label: const Text('x'),
      sortOrder: MzSortOrder.descending,
      sortIndex: 2,
      filtered: true,
      filterIcon: const Icon(Icons.filter_alt),
      menuShown: true,
      menuButton: const SizedBox(),
      sortIconPosition: MzSortIconPosition.start,
      padding: EdgeInsets.zero,
      alignment: Alignment.center,
    );
    final copy = parts.copyWith(padding: const EdgeInsets.all(2));
    expect(copy.padding, const EdgeInsets.all(2));
    expect(copy.label, same(parts.label));
    expect(copy.filterIcon, same(parts.filterIcon));
    expect(copy.menuButton, same(parts.menuButton));
    expect(copy.sortOrder, MzSortOrder.descending);
    expect(copy.sortIndex, 2);
    expect(copy.filtered, isTrue);
    expect(copy.menuShown, isTrue);
    expect(copy.sortIconPosition, MzSortIconPosition.start);
    expect(copy.alignment, Alignment.center);
  });

  testWidgets('the app sort drives the sort icon and semantics', (
    tester,
  ) async {
    await withSemantics(tester, () async {
      late StateSetter setState;
      await tester.pumpWidget(_host(_sorted(rebuild: (set) => setState = set)));
      expect(find.byIcon(Icons.arrow_downward), findsNothing);
      // Not sortable on a tap: the app's sort still decides what shows.
      setState(() => _sort = [const MzSortKey('a', MzSortOrder.descending)]);
      await tester.pump();
      expect(find.byIcon(Icons.arrow_downward), findsOneWidget);
      // The header cell's node: its sort state, its label the sorted
      // cell's text (a child node).
      final header = find.semantics
          .byValue('sorted descending')
          .evaluate()
          .single;
      expect(header.getSemanticsData().role, SemanticsRole.columnHeader);
      final labels = <String>[];
      void read(SemanticsNode node) {
        labels.add(node.label);
        node.visitChildren((child) {
          read(child);
          return true;
        });
      }

      read(header);
      expect(labels, contains('h-a'));
      // Another sort replaces it.
      setState(() => _sort = [const MzSortKey('b', MzSortOrder.descending)]);
      await tester.pump();
      expect(find.byIcon(Icons.arrow_upward), findsNothing);
      expect(find.byIcon(Icons.arrow_downward), findsOneWidget);
    });
  });

  testWidgets('a multi-key sort shows each key index', (tester) async {
    _sort = [const MzSortKey('c'), const MzSortKey('b')];
    await tester.pumpWidget(_host(_sorted(multiSort: true)));
    expect(find.byIcon(Icons.arrow_upward), findsNWidgets(2));
    expect(find.text('2'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
  });

  testWidgets('label styles resolve from the theme by sort and hover state', (
    tester,
  ) async {
    late StateSetter setState;
    await tester.pumpWidget(
      _host(
        _sorted(rebuild: (set) => setState = set),
        theme: const MzTableThemeData(
          dataRowHeight: 30,
          headerTheme: MzTableRowThemeData(textStyle: TextStyle(fontSize: 11)),
          headerCellTheme: MzTableHeaderCellThemeData(
            labelStyle: MzHeaderLabelStyle(
              sorted: TextStyle(fontWeight: FontWeight.w800),
              hovered: TextStyle(color: Color(0xff00ff00)),
            ),
          ),
        ),
      ),
    );
    expect(_labelStyle(tester, 'b')?.fontSize, 11);
    expect(_labelStyle(tester, 'b')?.fontWeight, isNot(FontWeight.w800));

    setState(() => _sort = [const MzSortKey('b')]);
    await tester.pump();
    expect(_labelStyle(tester, 'b')?.fontWeight, FontWeight.w800);
    expect(_labelStyle(tester, 'b')?.fontSize, 11);
    expect(_labelStyle(tester, 'c')?.fontWeight, isNot(FontWeight.w800));

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(cellRect(tester, headerRow(), 'c')!.center);
    await tester.pump();
    expect(_labelStyle(tester, 'c')?.color, const Color(0xff00ff00));
    expect(_labelStyle(tester, 'b')?.color, isNot(const Color(0xff00ff00)));
    // The sorted label under the mouse takes both.
    await mouse.moveTo(cellRect(tester, headerRow(), 'b')!.center);
    await tester.pump();
    expect(_labelStyle(tester, 'b')?.color, const Color(0xff00ff00));
    expect(_labelStyle(tester, 'b')?.fontWeight, FontWeight.w800);
    expect(_labelStyle(tester, 'c')?.color, isNot(const Color(0xff00ff00)));
    // Off the header, no label is hovered.
    await mouse.moveTo(const Offset(300, 300));
    await tester.pump();
    expect(_labelStyle(tester, 'b')?.color, isNot(const Color(0xff00ff00)));
  });

  testWidgets('the keyboard-focused label takes the focused style', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        _sorted(keys: true),
        theme: const MzTableThemeData(
          dataRowHeight: 30,
          headerCellTheme: MzTableHeaderCellThemeData(
            labelStyle: MzHeaderLabelStyle(
              focused: TextStyle(decoration: TextDecoration.underline),
            ),
          ),
        ),
      ),
    );
    expect(
      _labelStyle(tester, 'b')?.decoration,
      isNot(TextDecoration.underline),
    );
    // The header is reached from the first row with Up (st6c ruling 2).
    await tester.tapAt(cellRect(tester, dataRow(0), 'b')!.center);
    await tester.pump();
    expect(
      _labelStyle(tester, 'b')?.decoration,
      isNot(TextDecoration.underline),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(_labelStyle(tester, 'b')?.decoration, TextDecoration.underline);
    expect(
      _labelStyle(tester, 'c')?.decoration,
      isNot(TextDecoration.underline),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(_labelStyle(tester, 'c')?.decoration, TextDecoration.underline);
    expect(
      _labelStyle(tester, 'b')?.decoration,
      isNot(TextDecoration.underline),
    );
    // Back in the rows the header shows no focus.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(
      _labelStyle(tester, 'c')?.decoration,
      isNot(TextDecoration.underline),
    );
  });

  test('MzHeaderLabelStyle resolves in order and merges', () {
    const style = MzHeaderLabelStyle(
      filtered: TextStyle(fontSize: 1, color: Color(0xff000001)),
      sorted: TextStyle(fontSize: 2),
      focused: TextStyle(color: Color(0xff000004)),
    );
    expect(style.resolve(const MzHeaderCellState()), isNull);
    final both = style.resolve(
      const MzHeaderCellState(
        order: MzSortOrder.ascending,
        filtered: true,
        focused: true,
      ),
    );
    expect(both?.fontSize, 2);
    expect(both?.color, const Color(0xff000004));
    final merged = style.merge(
      const MzHeaderLabelStyle(hovered: TextStyle(fontSize: 3)),
    );
    expect(merged.sorted, style.sorted);
    expect(merged.hovered?.fontSize, 3);
    expect(
      const MzTableThemeData(
        headerCellTheme: MzTableHeaderCellThemeData(
          labelStyle: MzHeaderLabelStyle(sorted: TextStyle(fontSize: 2)),
        ),
      ).merge(
        const MzTableThemeData(
          headerCellTheme: MzTableHeaderCellThemeData(labelStyle: style),
        ),
      ),
      const MzTableThemeData(
        headerCellTheme: MzTableHeaderCellThemeData(labelStyle: style),
      ),
    );
  });

  testWidgets('height overrides the theme header row', (tester) async {
    await tester.pumpWidget(
      _host(_table_2(header: const MzTableHeader(height: 52))),
    );
    // The leaf row takes the override.
    expect(tester.getSize(headerRow()).height, 52);
  });

  testWidgets('MzTable passes its header hooks to its header', (tester) async {
    _sort = [const MzSortKey('c')];
    await tester.pumpWidget(
      _host(
        _sorted(
          header: MzTableHeader(
            cellBuilder: (context, column) =>
                column.id == 'b' ? Text('t-${column.id}') : null,
            groupCellBuilder: (context, group) => Text('g-${group.id}'),
            partsBuilder: (context, parts) => Tooltip(
              message: 'tip-${parts.column.id}',
              child: parts.arrange(),
            ),
          ),
        ),
      ),
    );
    expect(find.text('t-b'), findsOneWidget);
    expect(find.text('g-money'), findsOneWidget);
    expect(find.byTooltip('tip-a'), findsOneWidget);
    expect(find.byTooltip('tip-c'), findsOneWidget);
    expect(find.byIcon(Icons.arrow_upward), findsOneWidget);
  });

  testWidgets('a sliver table takes its header and its sort taps from its '
      'settings', (tester) async {
    await tester.pumpWidget(
      _host(
        StatefulBuilder(
          builder: (context, setState) => CustomScrollView(
            slivers: [
              MzSliverTable(
                columns: _columns_2(),
                delegate: const MzTableBuilderDelegate(rowCount: 3),
                sorting: MzTableSorting(
                  sortKeys: _sort,
                  onSort: (change) => setState(() => _sort = change.keys),
                  canSort: _canSort,
                ),
                header: MzTableHeader(
                  partsBuilder: (context, parts) => parts
                      .copyWith(label: Text('f-${parts.column.id}'))
                      .arrange(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    expect(find.text('f-b'), findsOneWidget);
    await tester.tap(find.text('f-b'));
    await tester.pump();
    expect(_orderOf('b'), MzSortOrder.ascending);
    expect(find.byIcon(Icons.arrow_upward), findsOneWidget);
  });

  group('MzTableFooter', () {
    testWidgets('cells per column, theme height and text style', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          _table_2(
            footer: MzTableFooter(
              cellBuilder: (context, column) =>
                  column.id == 'a' ? null : Text('sum-${column.id}'),
            ),
          ),
          theme: const MzTableThemeData(
            dataRowHeight: 30,
            footerTheme: MzTableRowThemeData(
              height: 26,
              textStyle: TextStyle(fontSize: 13),
            ),
          ),
        ),
      );
      expect(find.text('sum-b'), findsOneWidget);
      expect(find.text('sum-a'), findsNothing);
      expect(_styleOf(tester, 'sum-c')?.fontSize, 13);
      expect(tester.getSize(footerRow()).height, 26);
    });

    testWidgets('its own height, under the body, on the header geometry', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          _table_2(
            // The table's footer is the sliver table's pinned last row: it
            // sits at the bottom of the view once the rows fill it (with
            // three rows it follows the last row).
            rowCount: 30,
            footer: MzTableFooter(
              height: 44,
              cellBuilder: (context, column) => Text('total-${column.id}'),
            ),
          ),
        ),
      );
      expect(find.text('total-c'), findsOneWidget);
      expect(tester.getSize(footerRow()).height, 44);
      expect(tester.getBottomLeft(footerRow()).dy, 400);
      // Same column geometry as the header.
      expect(
        tester.getTopLeft(find.text('total-c')).dx,
        // The header label's default inset.
        textRect(tester, headerRow(), 'c')!.left - 8,
      );
    });
  });
}

// ---- header/mz_table_header_test.dart ----
// Header label layout and per-column header style: MzColumn.headerAlignment,
// headerMaxLines, headerStyle (its alignment, padding, text style and
// background), MzTableHeaderCellThemeData.labelPadding / alignsWithCells
// and MzTableHeader.autoHeight.
//
// The 1:1 port of test/legacy/header/mz_header_row_layout_test.dart. The
// header row paints its labels as the rows paint their text (blueprint
// §2.4: the label painting is reused), so the label's Align, Padding and
// Text are read as where the row paints the label (its text rect), how
// many lines it lays out and the style it lays it out in; the header row
// style's cellStyleOf is what the row paints for the cell.

const _names_3 = ['Ann', 'Bo'];

const _red = Color(0xffff0000);

List<MzColumnNode> _columns_3(MzColumn column) => [
  column,
  MzColumn(
    id: 'id',
    title: 'id',
    width: const MzColumnWidth.fixed(80),
    text: (r) => '${r + 1}',
  ),
];

MzColumn _name({
  String label = 'Name',
  AlignmentGeometry? textAlignment,
  AlignmentGeometry? headerAlignment,
  EdgeInsetsGeometry? headerPadding,
  int? headerMaxLines,
  TextStyle? headerTextStyle,
  MzCellStyle? headerStyle,
  double width = 120,
}) => MzColumn(
  id: 'name',
  title: label,
  width: MzColumnWidth.fixed(width),
  text: (r) => _names_3[r],
  cellStyle: textAlignment == null
      ? null
      : MzCellStyle(alignment: textAlignment),
  headerMaxLines: headerMaxLines,
  headerStyle:
      headerStyle ??
      (headerAlignment == null &&
              headerPadding == null &&
              headerTextStyle == null
          ? null
          : MzCellStyle.from(
              alignment: headerAlignment,
              padding: headerPadding,
              textStyle: headerTextStyle,
            )),
);

Widget _app(
  MzColumn column, {
  MzTableThemeData style = const MzTableThemeData(),
  bool autoHeaderHeight = false,
}) => MaterialApp(
  home: Material(
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 400,
        height: 300,
        child: MzTableTheme(
          data: style.merge(
            const MzTableThemeData(
              dataRowHeight: 40,
              headerTheme: MzTableRowThemeData(height: 40),
            ),
          ),
          child: MzTable(
            delegate: const MzTableBuilderDelegate(rowCount: 2),
            columns: _columns_3(column),
            header: MzTableHeader(autoHeight: autoHeaderHeight),
          ),
        ),
      ),
    ),
  ),
);

/// Where the header row paints [id]'s label.
Rect _label_3(WidgetTester tester, [Object id = 'name']) =>
    textRect(tester, headerRow(), id)!;

/// [id]'s header cell.
Rect _cell(WidgetTester tester, [Object id = 'name']) =>
    cellRect(tester, headerRow(), id)!;

/// The lines the header row lays the name label out in (its first
/// paragraph: the name column comes first).
int _lines(WidgetTester tester) => renderRow(
  tester,
  headerRow(),
).debugParagraphs.first.paragraph.computeLineMetrics().length;

TextStyle _styleOf_3(WidgetTester tester, Object id) =>
    renderRow(tester, headerRow()).debugTextStyles[id]!;

void _run3() {
  testWidgets('defaults keep the start-aligned one-line label', (tester) async {
    await tester.pumpWidget(_app(_name()));
    // Start-aligned inside a padding of 8 on each side.
    expect(_label_3(tester).left, _cell(tester).left + 8);
    expect(_label_3(tester).center.dy, closeTo(_cell(tester).center.dy, 1));
    expect(_lines(tester), 1);
    // No header style: the cell paints no fill.
    expect(renderRow(tester, headerRow()), isNot(paints..rect()));
    expect(tester.getSize(headerRow()).height, 40);
  });

  testWidgets('headerAlignment places the label', (tester) async {
    await tester.pumpWidget(
      _app(_name(headerAlignment: AlignmentDirectional.centerEnd)),
    );
    // The label sits at the cell's end, less the padding.
    final cellRight = tester.getTopLeft(headerRow()).dx + 120;
    expect(_label_3(tester).right, closeTo(cellRight - 8, 1));
  });

  testWidgets('headerAlignsWithCells follows the column textAlignment', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        _name(textAlignment: Alignment.centerRight),
        style: const MzTableThemeData(
          headerCellTheme: MzTableHeaderCellThemeData(alignsWithCells: true),
        ),
      ),
    );
    expect(_label_3(tester).right, closeTo(_cell(tester).right - 8, 1));
    // A column's own header alignment still wins.
    await tester.pumpWidget(
      _app(
        _name(
          textAlignment: Alignment.centerRight,
          headerAlignment: Alignment.center,
        ),
        style: const MzTableThemeData(
          headerCellTheme: MzTableHeaderCellThemeData(alignsWithCells: true),
        ),
      ),
    );
    expect(_label_3(tester).center.dx, closeTo(_cell(tester).center.dx, 1));
  });

  testWidgets('label padding: column over theme over default', (tester) async {
    await tester.pumpWidget(
      _app(
        _name(),
        style: const MzTableThemeData(
          headerCellTheme: MzTableHeaderCellThemeData(
            labelPadding: EdgeInsets.symmetric(horizontal: 20),
          ),
        ),
      ),
    );
    expect(_label_3(tester).left, _cell(tester).left + 20);
    await tester.pumpWidget(
      _app(
        _name(headerPadding: const EdgeInsets.only(left: 2)),
        style: const MzTableThemeData(
          headerCellTheme: MzTableHeaderCellThemeData(
            labelPadding: EdgeInsets.symmetric(horizontal: 20),
          ),
        ),
      ),
    );
    // A column's header style pads the cell in place of the label.
    expect(_label_3(tester).left, tester.getTopLeft(headerRow()).dx + 2);
  });

  testWidgets('a header style text style merges over the label style', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(_name(headerTextStyle: const TextStyle(color: _red, fontSize: 18))),
    );
    final style = _styleOf_3(tester, 'name');
    expect(style.color, _red);
    expect(style.fontSize, 18);
    // The other column keeps the theme's style.
    expect(_styleOf_3(tester, 'id').color, isNot(_red));
  });

  testWidgets('headerStyle styles only that header cell', (tester) async {
    final decoration = MzCellStyle.from(background: _red);
    await tester.pumpWidget(_app(_name(headerStyle: decoration)));
    expect(
      renderRow(tester, headerRow()),
      paints..rect(rect: const Rect.fromLTWH(0, 0, 120, 40), color: _red),
    );
    // Body rows keep the column's own (none here).
    expect(renderRow(tester, dataRow(0)), isNot(paints..rect(color: _red)));
  });

  testWidgets('autoHeaderHeight grows the header to a wrapped label', (
    tester,
  ) async {
    const label = 'A long header label that wraps';
    MzColumn wrapped() => _name(label: label, headerMaxLines: 3, width: 90);

    await tester.pumpWidget(_app(wrapped()));
    expect(tester.getSize(headerRow()).height, 40);

    await tester.pumpWidget(_app(wrapped(), autoHeaderHeight: true));
    await tester.pump();
    final height = tester.getSize(headerRow()).height;
    expect(height, greaterThan(40));
    expect(_lines(tester), 3);
    // Rows start under the taller header.
    final headerBottom = tester.getBottomLeft(headerRow()).dy;
    expect(tester.getTopLeft(dataRow(0)).dy, headerBottom);

    // Short labels keep at least the theme's height.
    await tester.pumpWidget(_app(_name(), autoHeaderHeight: true));
    await tester.pump();
    expect(tester.getSize(headerRow()).height, 40);
    expect(tester.getTopLeft(dataRow(0)).dy, 40);
  });

  testWidgets('sorted widget header cell does not double-apply '
      'headerStyle.padding', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 400,
              height: 300,
              child: MzTable(
                delegate: const MzTableBuilderDelegate(rowCount: 2),
                columns: _columns_3(
                  _name(headerPadding: const EdgeInsets.only(left: 20)),
                ),
                sorting: MzTableSorting(
                  sortKeys: const [MzSortKey('name')],
                  onSort: (_) {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    // Padding should be 20px once (not 40px double-padded).
    expect(
      tester.getTopLeft(find.text('Name')).dx,
      closeTo(tester.getTopLeft(headerRow()).dx + 20, 1),
    );
  });
}

// ---- header/mz_table_header_test.dart ----
// MzColumn.maintainHeaderState: a column whose header cell stays built
// out of the header row's column window (as Visibility.maintainState
// keeps a hidden child's state), laid out where its column is, not
// painted.

Widget _table_4({required bool maintain}) => MaterialApp(
  home: Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: 400,
      height: 300,
      child: MzTable.builder(
        rowCount: 3,
        rowKey: (i) => i,
        itemExtent: 30,
        header: MzTableHeader(
          cellBuilder: (context, column) => Text('H${column.id}'),
        ),
        columns: [
          MzColumn(
            id: 'wide',
            width: const MzColumnWidth.fixed(5000),
            text: (i) => 'W$i',
          ),
          MzColumn(
            id: 'far',
            width: const MzColumnWidth.fixed(100),
            maintainHeaderState: maintain,
            text: (i) => 'F$i',
          ),
        ],
      ),
    ),
  ),
);

void _run4() {
  testWidgets('a column past the window keeps its header cell built', (
    tester,
  ) async {
    await tester.pumpWidget(_table_4(maintain: false));
    expect(find.text('Hfar'), findsNothing);
    await tester.pumpWidget(_table_4(maintain: true));
    expect(find.text('Hfar'), findsOneWidget);
    expect(find.text('Hwide'), findsOneWidget);
    // Laid out where its column is: past the table's right edge.
    expect(tester.getTopLeft(find.text('Hfar')).dx, greaterThanOrEqualTo(5000));
  });

  for (final itemExtent in [null, 30.0]) {
    testWidgets('a kept header cell without a builder asks for no layout when '
        'the table builds again, item extent $itemExtent', (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      final columns = [
        for (var i = 0; i < 9; i++)
          MzColumn(
            id: i,
            title: 'Title $i',
            width: const MzColumnWidth.fixed(100),
            maintainHeaderState: true,
            text: _t,
          ),
      ];
      Widget table() => MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            height: 300,
            child: MzTable.builder(
              rowCount: 3,
              itemExtent: itemExtent,
              horizontalDetails: ScrollableDetails.horizontal(
                controller: controller,
              ),
              columns: columns,
            ),
          ),
        ),
      );
      await tester.pumpWidget(table());
      controller.jumpTo(400);
      await tester.pump();
      await tester.pumpWidget(table());
      await tester.pumpWidget(table(), phase: EnginePhase.build);
      final header = tester
          .renderObjectList<RenderMzTableRow>(find.byType(RawMzTableRow))
          .singleWhere((row) => row.role == MzTableRowRole.header);
      expect(header.debugNeedsLayout, isFalse);
      await tester.pumpAndSettle();
    });
  }

  test('copyWith keeps it', () {
    const column = MzColumn(id: 'a', maintainHeaderState: true, text: _t);
    expect(column.copyWith().maintainHeaderState, isTrue);
    expect(
      column.copyWith(maintainHeaderState: false).maintainHeaderState,
      isFalse,
    );
  });
}

String _t(int i) => '$i';

// ---- header/mz_table_header_test.dart ----
// A header group splits only where its columns show in different regions:
// two pin policies that pin a column the same way share one group cell.
//
// The 1:1 port of test/legacy/header/mz_table_header_test.dart, in
// both band layouts and both column cache extents. The legacy header row
// stood alone; here it is a whole table's header with no rows, its band
// layout the theme's (`MzTableHeaderCellThemeData.bandLayout`) and the
// leading scroll area's cap the table's (`MzTablePinning.leadingExtent`).
// Group labels are painted, so a group's cells are the band cells that
// carry it (`RenderMzTableRow.debugCells`), as the legacy test counted its
// `Text`s.

const MzColumnPin _leading = MzColumnPin.leading;
const MzColumnPin _alsoLeading = _leading;

MzColumn _col_5(String id, MzColumnPin pin) => MzColumn(
  id: id,
  width: const MzColumnWidth.fixed(100),
  pin: pin,
  headerBuilder: (_) => Text('h-$id'),
);

Future<void> _pump(
  WidgetTester tester,
  MzColumnPin second, {
  required MzBandLayout layout,
  double? cacheExtent,
}) => pumpApp(
  tester,
  Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: 600,
      child: MzTableTheme(
        data: MzTableThemeData(
          bandTheme: const MzTableRowThemeData(height: 30),
          headerCellTheme: MzTableHeaderCellThemeData(bandLayout: layout),
          scrollbars: const MzTableScrollbars(horizontal: false),
        ),
        child: MzTable.builder(
          rowCount: 0,
          columns: [
            MzColumnGroup(
              id: 'G',
              label: 'G',
              children: [_col_5('a', _leading), _col_5('b', second)],
            ),
            _col_5('c', MzColumnPin.none),
          ],
          pinning: const MzTablePinning(leadingExtent: MzPinExtent.pixels(300)),
          header: const MzTableHeader(height: 40),
          // null: the table's default column cache extent.
          performance: cacheExtent == null
              ? const MzTablePerformance()
              : MzTablePerformance(columnCacheExtent: cacheExtent),
        ),
      ),
    ),
  ),
);

/// The band cells of group [id], in every region.
int _cellsOf(WidgetTester tester, String id) => [
  for (final row in rowsOf(tester, role: MzTableRowRole.band))
    for (final cell in row.debugCells)
      if (cell.group == id) cell,
].length;

void _run5() {
  for (final layout in MzBandLayout.values) {
    for (final cacheExtent in [null, 0.0]) {
      final variant = '${layout.name}, cache $cacheExtent';
      testWidgets('one cell over columns pinned alike ($variant)', (
        tester,
      ) async {
        await _pump(
          tester,
          _alsoLeading,
          layout: layout,
          cacheExtent: cacheExtent,
        );
        expect(_cellsOf(tester, 'G'), 1);
      });

      testWidgets('a cell per region ($variant)', (tester) async {
        await _pump(
          tester,
          MzColumnPin.leadingScrollArea,
          layout: layout,
          cacheExtent: cacheExtent,
        );
        expect(_cellsOf(tester, 'G'), 2);
      });
    }
  }
}

// ---- header/mz_table_header_test.dart ----
// The column header row is a slot of the row list: an update of a row
// updates the rows on screen and the header slot, O(rows on screen) and
// never the whole list.
//
// The 1:1 port of test/legacy/header/mz_header_row_reuse_test.dart (rows
// by index over the app's list; the delegate the parent rebuilds the table
// with). Rewritten to contract A5 (ruling A9-6): the table's build updates
// every row on screen at its index, as `SliverMultiBoxAdaptorElement`
// does, with no app signal to skip one (the 1.x count, one row, came from
// `rowRevision`, deleted); the row's render object compares what it reads.
// A change out of view costs the same O(rows on screen) update. The
// selection and sort cases are stage 2's (row selection, sorting).

typedef _Row = ({int id, int qty});

class _Rows extends ChangeNotifier {
  _Rows(this.items);

  final List<_Row> items;
  var _revision = 0;
  MzTableDelegate? _data;

  void replace(int index, _Row row) {
    items[index] = row;
    _revision++;
    _data = null;
    notifyListeners();
  }

  MzTableDelegate get data => _data ??= MzTableBuilderDelegate(
    rowCount: items.length,
    rowKey: (i) => items[i].id,
    // The ids are the indexes: the mounted rows follow their keys.
    indexOfRowKey: (key) => key as int,
    dataVersion: _revision,
  );
}

void _run6() {
  late _Rows rows;
  setUp(() {
    rows = _Rows([for (var i = 0; i < 1000; i++) (id: i, qty: i)]);
  });
  tearDown(() => rows.dispose());

  final columns = [
    MzColumn(
      id: 'id',
      title: 'Id',
      width: const MzColumnWidth.fixed(100),
      text: (i) => '${rows.items[i].id}',
    ),
    MzColumn(
      id: 'qty',
      title: 'Qty',
      width: const MzColumnWidth.fixed(100),
      text: (i) => '${rows.items[i].qty}',
    ),
  ];

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            height: 400,
            child: MzTableTheme(
              data: const MzTableThemeData(dataRowHeight: 40),
              child: ListenableBuilder(
                listenable: rows,
                builder: (context, _) =>
                    MzTable(columns: columns, delegate: rows.data),
              ),
            ),
          ),
        ),
      ),
    );
    // The rows the first frame left to mount (progressive mounting).
    await tester.pumpAndSettle();
  }

  Future<int> built(WidgetTester tester, void Function() change) async {
    final counters = debugMzSliverCounters = MzSliverCounters();
    addTearDown(() => debugMzSliverCounters = null);
    change();
    await tester.pump();
    debugMzSliverCounters = null;
    return counters.rowsBuilt;
  }

  testWidgets('an update of a visible row updates the rows on screen', (
    tester,
  ) async {
    await pump(tester);
    final n = await built(tester, () => rows.replace(2, (id: 2, qty: -1)));
    // Every mounted data row and the header slot, never the 1000 rows.
    expect(n, mountedDataRows().length + 1);
    expect(renderRow(tester, dataRow(2)).debugCellTexts['qty'], '-1');
  });

  testWidgets('a frame without a change rebuilds nothing', (tester) async {
    await pump(tester);
    final n = await built(tester, () {});
    expect(n, 0);
  });

  testWidgets('an update of a row out of view updates only the rows on '
      'screen', (tester) async {
    await pump(tester);
    final n = await built(tester, () => rows.replace(900, (id: 900, qty: -1)));
    expect(n, mountedDataRows().length + 1);
    expect(renderRow(tester, dataRow(2)).debugCellTexts['qty'], '2');
  });

  testWidgets('a new table widget builds the header again', (tester) async {
    await pump(tester);
    final n = await built(tester, () {});
    expect(n, 0);
    // A new widget: the header slot builds (its header is the widget's).
    await pump(tester);
    expect(renderRow(tester, headerRow()).debugCellTexts['qty'], 'Qty');
  });
}

// ---- header/mz_table_header_test.dart ----
// A sideways scroll moves the header row's cells as it moves the rows':
// no header cell or label is laid out or recorded again.
//
// The 1:1 port of test/legacy/header/mz_header_row_sideways_perf_test.dart
// (the big table by index; the sideways scroll is the app's controller in
// place of MzCellRowSync). Rewritten to D8 (the stage-1 Chrome bench, as
// the first sideways frame's port): a row the scroll moves repaints once
// per frame, its painted labels with it (blueprint §2.4), as a list item
// does: the header row records at most once per frame, the rows once per
// frame each, and the render objects recorded are three a repainted row
// (its list item's repaint boundary, the row and its shape box) and those
// around the rows.

void _run7() {
  testWidgets('a sideways scroll does not re-record header cells', (
    tester,
  ) async {
    final side = ScrollController();
    addTearDown(side.dispose);
    await pumpBigTable(
      tester,
      MzTable.builder(
        rowCount: rowCountBig,
        rowKey: (i) => bigRows[i].id,
        columns: bigTableColumns(),
        horizontalDetails: ScrollableDetails.horizontal(controller: side),
      ),
    );
    side.jumpTo(5);
    await tester.pump();
    final header = renderRow(tester, headerRow());
    var headerPaints = 0;
    final p = Probe(tableRows);
    await p.record(() async {
      final probe = debugOnProfilePaint;
      debugOnProfilePaint = (o) {
        probe?.call(o);
        if (identical(o, header)) headerPaints++;
      };
      // 10 frames of 4 px: no column enters or leaves the window.
      for (var i = 0; i < 10; i++) {
        side.jumpTo(5 + 4.0 * (i + 1));
        await tester.pump();
        p.frames++;
      }
    });
    report('sideways 4px x10', p);
    // No build, no layout, no text read.
    expect(
      [p.builds, p.layouts, p.rowBuilds, p.rowLayouts, p.text],
      [0, 0, 0, 0, 0],
    );
    expect(
      p.rowPaints,
      lessThanOrEqualTo(p.frames * (visibleRows + 1)),
      reason: 'row paints',
    );
    // Each repainted row with its item box and shape box (§2.2), and 13
    // a frame around them: the header and footer slots
    // (their repaint boundary, fill and column), the strip's bar and pin
    // edge painters and the scroll view's own (measured: 73 a frame for
    // 30 rows; legacy: 11 a frame with one moved row layer).
    expect(
      p.paints,
      // 15 a frame since the body chunks went (FA-19, owner-approved
      // 2026-11-30).
      lessThanOrEqualTo(15 * p.frames + 3 * p.rowPaints),
      reason: 'paints',
    );
    expect(
      headerPaints,
      lessThanOrEqualTo(p.frames),
      reason: 'header row re-recorded over 10 frames',
    );
  });
}

// ---- header/mz_table_header_test.dart ----
// With more than one sort key, the header's sort index (the small "2"
// beside the sort icon) is not merged into the header's label: the label
// is the name; the priority is said in the value, in words. Ported from
// the legacy header/mz_table_header_test: the assertions
// kept, the setup the index API.

void _run8() {
  testWidgets('a multi-sort header keeps its name as its label', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pumpTable(
      tester,
      MzTable.builder(
        rowCount: people.length,
        rowKey: (i) => people[i].id,
        columns: personColumns(),
        sorting: MzTableSorting(
          sortKeys: const [
            MzSortKey('city'),
            MzSortKey('name', MzSortOrder.descending),
          ],
          onSort: (_) {},
        ),
      ),
    );
    final headers = <SemanticsData>[];
    void visit(SemanticsNode n) {
      final d = n.getSemanticsData();
      if (d.role == SemanticsRole.columnHeader && d.label.isNotEmpty) {
        headers.add(d);
      }
      n.visitChildren((c) {
        visit(c);
        return true;
      });
    }

    for (final view in tester.binding.renderViews) {
      visit(view.owner!.semanticsOwner!.rootSemanticsNode!);
    }
    semantics.dispose();
    expect([for (final h in headers) h.label], ['Name', 'City', 'Age']);
    // The priority is said as a state, in words.
    expect(headers[0].value, 'sorted descending, sort priority 2');
    expect(headers[1].value, 'sorted ascending, sort priority 1');
  });
}

// ---- header/mz_table_header_test.dart ----
// MzTableHeader on the table: no header, the header cell hook, the header
// heights and a header that scrolls with the rows.
//
// The 1:1 port of the stage-1 cases of
// test/legacy/header/mz_table_header_test.dart (rows by index; the header
// labels are painted, blueprint §2.4, so a label is read where the header
// row paints it). Not ported here: the group bands and groupCellBuilder
// (st1c header bands), the group toggle (stage 5), cellWrapper,
// partsBuilder, the label styles by state and the column gestures
// (stage 2), the header keyboard (stage 3).

const _names_9 = ['Ann', 'Bo', 'Cy'];

MzColumn _person_9(String id) => MzColumn(
  id: id,
  title: '${id[0].toUpperCase()}${id.substring(1)}',
  width: const MzColumnWidth.fixed(100),
  text: (i) => '${_names_9[i % 3]} $id',
);

List<MzColumnNode> _columns_9() => [
  _person_9('name'),
  MzColumnGroup(
    id: 'where',
    label: 'Where',
    children: [
      _person_9('city'),
      MzColumnGroup(
        id: 'more',
        label: 'More',
        children: [_person_9('age'), _person_9('zip')],
      ),
    ],
  ),
];

Widget _table_9({
  MzTableHeader? header = const MzTableHeader(),
  List<MzColumnNode>? columns,
  int rowCount = 3,
  ScrollController? vertical,
}) => MaterialApp(
  home: Material(
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 600,
        height: 400,
        child: MzTableTheme(
          data: const MzTableThemeData(dataRowHeight: 30),
          child: MzTable(
            delegate: MzTableBuilderDelegate(rowCount: rowCount),
            columns: columns ?? _columns_9(),
            header: header,
            verticalDetails: ScrollableDetails.vertical(controller: vertical),
          ),
        ),
      ),
    ),
  ),
);

void _run9() {
  testWidgets('header: null shows no header', (tester) async {
    await tester.pumpWidget(_table_9(header: null));
    expect(rowsOf(tester, role: MzTableRowRole.header), isEmpty);
    expect(dataRow(0), findsOneWidget);
    expect(tester.getTopLeft(dataRow(0)).dy, 0);
  });

  testWidgets('cellBuilder builds header cells; null falls back to the '
      'column', (tester) async {
    await tester.pumpWidget(
      _table_9(
        header: MzTableHeader(
          cellBuilder: (context, column) =>
              column.id == 'name' ? null : Text('custom-${column.id}'),
        ),
      ),
    );
    expect(renderRow(tester, headerRow()).debugCellTexts, {'name': 'Name'});
    expect(find.text('custom-city'), findsOneWidget);
  });

  testWidgets('height overrides the theme leaf row', (tester) async {
    await tester.pumpWidget(_table_9(header: const MzTableHeader(height: 52)));
    expect(tester.getSize(headerRow()).height, 52);
    // The first data row starts under the taller header.
    expect(
      tester.getTopLeft(dataRow(0)).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(headerRow()).dy),
    );
  });

  testWidgets('autoHeight grows the leaf row to its tallest label', (
    tester,
  ) async {
    await tester.pumpWidget(
      _table_9(
        header: const MzTableHeader(autoHeight: true),
        columns: [
          MzColumn(
            id: 'long',
            title: 'A long title over three lines of text',
            width: const MzColumnWidth.fixed(60),
            headerMaxLines: 3,
            text: (i) => _names_9[i % 3],
          ),
          _person_9('city'),
        ],
      ),
    );
    expect(tester.getSize(headerRow()).height, greaterThan(30));
  });

  testWidgets('a pinned: false header scrolls away with the rows', (
    tester,
  ) async {
    final vertical = ScrollController();
    addTearDown(vertical.dispose);
    await tester.pumpWidget(
      _table_9(
        rowCount: 100,
        header: const MzTableHeader(pinned: false),
        vertical: vertical,
      ),
    );
    expect(renderRow(tester, headerRow()).debugCellTexts['name'], 'Name');
    // The header slot holds the two bands of column groups above the
    // header row: it moves with the rows, and leaves once it is past the
    // list's cache extent above the view.
    final top = tester.getTopLeft(headerRow()).dy;
    vertical.jumpTo(300);
    await tester.pump();
    expect(tester.getTopLeft(headerRow()).dy, top - 300);
    vertical.jumpTo(600);
    await tester.pump();
    expect(headerRow(), findsNothing);
  });

  test('MzTableHeader compares its settings', () {
    expect(const MzTableHeader(), const MzTableHeader());
    expect(const MzTableHeader(height: 40), isNot(const MzTableHeader()));
    expect(
      const MzTableHeader(autoHeight: true).hashCode,
      const MzTableHeader(autoHeight: true).hashCode,
    );
    expect(const MzTableHeader(autoHeight: true), isNot(const MzTableHeader()));
  });
}

// ---- header/mz_table_header_test.dart ----
// A header reads its width where it needs it, so a width change builds no
// header cell again unless what the cells show at the new width changes: a
// column the pin budget minimizes or restores.
//
// The 1:1 port of the stage-1 cases of
// test/legacy/header/mz_header_row_width_test.dart (rows by index; the
// legacy `controller.layout.lastResult` is the plan the table solved,
// solutionOf; the header label is read where the header row paints it).
// Not ported here: the column drag after a width change (stage 6) and the
// minimized strip's restore tooltip (stage 2, tooltips).

void _run10() {
  var builds = 0;
  setUp(() => builds = 0);

  /// [table] in a box whose width [resize] changes; the table widget
  /// itself stays the same, as when a split view or a window resizes.
  Future<void Function(double width)> host(
    WidgetTester tester,
    Widget table, {
    double width = 700,
  }) async {
    late StateSetter setState;
    var current = width;
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: Align(
            alignment: Alignment.topLeft,
            child: StatefulBuilder(
              builder: (context, set) {
                setState = set;
                return SizedBox(width: current, height: 300, child: table);
              },
            ),
          ),
        ),
      ),
    );
    void resize(double width) => setState(() => current = width);
    return resize;
  }

  Widget label(BuildContext context, MzColumn column) {
    builds++;
    return Text(column.title!);
  }

  testWidgets('a width change builds no header cell', (tester) async {
    final resize = await host(
      tester,
      MzTable.builder(
        rowCount: 20,
        columns: [
          for (var c = 0; c < 7; c++)
            MzColumn(id: 'c$c', title: 'C$c', text: (i) => '$c:$i'),
        ],
        header: MzTableHeader(cellBuilder: label),
      ),
    );
    expect(builds, 7);
    builds = 0;
    for (var step = 1; step <= 10; step++) {
      resize(700 + step * 10.0);
      await tester.pump();
    }
    expect(builds, 0);
    expect(tester.getSize(find.text('C6')).width, lessThan(800 / 7));
  });

  testWidgets('a pin budget minimizes header cells in the frame it applies', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(1400, 600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final resize = await host(
      tester,
      MzTable.builder(
        rowCount: 3,
        columns: [
          for (final id in ['f1', 'f2', 'f3'])
            MzColumn(
              id: id,
              title: id,
              width: const MzColumnWidth.fixed(150),
              pin: MzColumnPin.leading,
              text: (i) => '$id$i',
              actions: const {
                MzColumnAction.resize,
                MzColumnAction.reorder,
                MzColumnAction.pin,
                MzColumnAction.hide,
                MzColumnAction.minimize,
                MzColumnAction.select,
                MzColumnAction.menu,
              },
            ),
          MzColumn(
            id: 'body',
            title: 'body',
            width: const MzColumnWidth.fixed(1000),
            text: (i) => 'body$i',
          ),
        ],
        header: MzTableHeader(cellBuilder: label),
        pinning: const MzTablePinning(
          budget: MzPinBudget(
            minBody: MzPinExtent.fraction(0.5),
            minimizeFirst: true,
          ),
        ),
      ),
      width: 1200,
    );
    expect(solutionOf(tester).budgetMinimizedIds, isEmpty);
    // 400 for the pinned side: one 150 column becomes a strip.
    resize(800);
    await tester.pump();
    expect(solutionOf(tester).budgetMinimizedIds, {'f3'});
    resize(810);
    builds = 0;
    await tester.pump();
    expect(builds, 0, reason: 'the same columns minimized');
    resize(1200);
    await tester.pump();
    expect(solutionOf(tester).budgetMinimizedIds, isEmpty);
  });

  testWidgets('a theme change from above shows in the header', (tester) async {
    late StateSetter setState;
    var color = const Color(0xff112233);
    final table = MzTable.builder(
      rowCount: 2,
      columns: [MzColumn(id: 'c', title: 'C', text: (i) => '$i')],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: StatefulBuilder(
            builder: (context, set) {
              setState = set;
              return MzTableTheme(
                data: MzTableThemeData(
                  headerTheme: MzTableRowThemeData(
                    textStyle: TextStyle(color: color),
                  ),
                ),
                child: table,
              );
            },
          ),
        ),
      ),
    );
    Color? shown() =>
        renderRow(tester, headerRow()).debugTextStyles['c']?.color;
    expect(shown(), color);
    setState(() => color = const Color(0xff445566));
    await tester.pump();
    expect(shown(), color);
  });

  test(
    'MzTableHeader asserts finite non-negative height and MzColumnFoldChange',
    () {
      expect(() => MzTableHeader(height: -1), throwsAssertionError);
      expect(() => MzTableHeader(height: double.nan), throwsAssertionError);
      expect(
        () => MzTableHeader(height: double.infinity),
        throwsAssertionError,
      );
      const fold = MzColumnFoldChange('g', expanded: true);
      expect(
        fold.hashCode,
        const MzColumnFoldChange('g', expanded: true).hashCode,
      );
      expect(fold.toString(), 'MzColumnFoldChange(g, true)');
      final headerDiag = const MzTableHeader(
        semanticsLabels: MzTableSemanticsLabels(sortedAscending: 'asc'),
      ).toDiagnosticsNode().toStringDeep();
      expect(headerDiag, contains('semanticsLabels'));
    },
  );

  testWidgets('fold toggle handles header cursor with null column cleanly', (
    tester,
  ) async {
    final controller = MzTableController();
    addTearDown(controller.dispose);
    await pumpTable(
      tester,
      MzTable.builder(
        controller: controller,
        rowCount: 2,
        columns: [
          MzColumnGroup(
            id: 'g',
            label: 'Group',
            collapsible: true,
            children: [
              MzColumn(id: 'a', title: 'A', text: (i) => 'a$i'),
              MzColumn(id: 'b', title: 'B', text: (i) => 'b$i'),
            ],
          ),
        ],
        header: MzTableHeader(onFoldChanged: (_) {}),
      ),
    );
    controller.cursor.value = const MzCellPosition(row: -1);
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
