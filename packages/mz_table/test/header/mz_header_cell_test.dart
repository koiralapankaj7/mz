import 'dart:ui' show Tristate;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/header/mz_header_cell.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart'
    show MzTableRowRole, RenderMzTableRow;
import 'package:mz_table/src/rows/raw_mz_table_row.dart' show RawMzTableRow;

import '../support/semantics.dart';
import '../support/table_harness.dart';

void main() {
  _run0(); // mz_header_cell
  _run1(); // mz_header_cell_parts
  _run2(); // mz_header_cell_sorted
}

// ---- header/mz_header_cell_test.dart ----
// The header cell looks the theme sets: the band layout, the sort icon's
// place and the label styles by column state; the parts clip clips parts
// that do not fit a narrow cell, with no overflow error, as legacy's did.

void _run0() {
  const sortedHovered = MzHeaderCellState(
    order: MzSortOrder.ascending,
    hovered: true,
  );

  test('a header cell state is equal by its fields', () {
    expect(
      sortedHovered,
      const MzHeaderCellState(order: MzSortOrder.ascending, hovered: true),
    );
    expect(sortedHovered.sorted, isTrue);
    expect(const MzHeaderCellState().sorted, isFalse);
    expect(sortedHovered, isNot(const MzHeaderCellState(hovered: true)));
  });

  test('the enums keep their values', () {
    expect(MzBandLayout.values, [MzBandLayout.levels, MzBandLayout.spanned]);
    expect(MzSortIconPosition.values.first, MzSortIconPosition.end);
  });

  test('label styles apply by state, later states winning', () {
    const style = MzHeaderLabelStyle(
      sorted: TextStyle(fontWeight: FontWeight.bold),
      hovered: TextStyle(color: Color(0xff112233)),
    );
    expect(style.resolve(const MzHeaderCellState())?.fontWeight, isNull);
    final both = style.resolve(sortedHovered);
    expect(both?.fontWeight, FontWeight.bold);
    expect(both?.color, const Color(0xff112233));
  });

  group('MzHeaderPartsClip', () {
    Future<RenderObject> pump(WidgetTester tester, double width) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: SizedBox(
              width: width,
              height: 20,
              child: const MzHeaderPartsClip(
                child: Row(
                  children: [
                    Expanded(
                      child: MzHeaderPartsLabel(child: SizedBox.expand()),
                    ),
                    SizedBox(width: 24),
                    SizedBox(width: 24),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      return tester.renderObject(find.byType(MzHeaderPartsClip));
    }

    testWidgets('parts that fit paint as their row does, unclipped', (
      tester,
    ) async {
      final row = await pump(tester, 100);
      expect(tester.takeException(), isNull);
      expect(row, isNot(paints..clipRect()));
    });

    testWidgets('parts wider than the cell clip at its edge, with no '
        'overflow error', (tester) async {
      final row = await pump(tester, 44);
      expect(tester.takeException(), isNull);
      expect(row, paints..clipRect(rect: const Rect.fromLTWH(0, 0, 44, 20)));
    });
  });

  testWidgets('header aligns with cellStyle by default; alignsWithCells: false '
      'aligns start', (tester) async {
    Future<void> pumpAligned({bool? alignsWithCells}) => tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 240,
          height: 120,
          child: MzTableTheme.merge(
            data: MzTableThemeData(
              headerCellTheme: MzTableHeaderCellThemeData(
                alignsWithCells: alignsWithCells,
              ),
            ),
            child: MzTable.builder(
              rowCount: 1,
              columns: [
                MzColumn(
                  id: 'n',
                  title: 'ID',
                  width: const MzColumnWidth.fixed(200),
                  cellStyle: MzCellStyle.from(
                    alignment: AlignmentDirectional.centerEnd,
                  ),
                  text: (_) => '1',
                ),
              ],
            ),
          ),
        ),
      ),
    );

    double headerParagraphDx() {
      final headerRow = tester
          .renderObjectList<RenderMzTableRow>(find.byType(RawMzTableRow))
          .firstWhere((r) => r.role == MzTableRowRole.header);
      final headerOffsets = <double>[];
      expect(
        headerRow,
        paints..everything((method, args) {
          if (method == #drawParagraph) {
            headerOffsets.add((args[1] as Offset).dx);
          }
          return true;
        }),
      );
      expect(headerOffsets, isNotEmpty);
      return headerOffsets.first;
    }

    await pumpAligned();
    expect(headerParagraphDx(), greaterThan(100));

    await pumpAligned(alignsWithCells: false);
    expect(headerParagraphDx(), lessThan(40));
  });
}

// ---- header/mz_header_cell_test.dart ----
// Header cell parts: the sort indicator's place (the theme's
// `MzTableHeaderCellThemeData.sortIconPosition`, a column's
// `MzColumn.sortIconPosition` over it), and a sorted, hovered cell
// narrower than its parts, or a narrow collapsible band, clips them with
// no overflow; `MzTableHeader.partsBuilder` arranges the parts
// (MzHeaderCellParts: label, sort indicator, filter marker, menu button
// and their state), null keeping the default, in the box and the sliver
// form. Ported from legacy/header/mz_header_cell_test.

MzColumn _column(
  String id, {
  double width = 160,
  MzSortIconPosition? position,
}) => MzColumn(
  id: id,
  title: 'h-$id',
  width: MzColumnWidth.fixed(width),
  sortIconPosition: position,
  text: (i) => '$id$i',
);

Widget _table(
  List<MzColumnNode> columns, {
  List<MzSortKey> keys = const [],
  MzSortIconPosition? position,
  MzTableHeader? header,
  ValueChanged<MzSortChange>? onSort,
  MzTableFiltering? filtering,
}) => MzTableTheme(
  data: MzTableThemeData(
    headerCellTheme: MzTableHeaderCellThemeData(sortIconPosition: position),
  ),
  child: Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: 400,
      height: 300,
      child: MzTable.builder(
        rowCount: 3,
        itemExtent: 30,
        columns: columns,
        header: header ?? const MzTableHeader(),
        columnMenu: const MzColumnMenu(),
        sorting: MzTableSorting(sortKeys: keys, onSort: onSort ?? (_) {}),
        filtering: filtering,
      ),
    ),
  ),
);

/// The sort arrow of column [title]'s cell.
Rect _arrow(WidgetTester tester, String title) => tester.getRect(
  find.descendant(
    of: find.ancestor(
      of: find.text(title),
      matching: find.byType(MzSortedHeaderCell),
    ),
    matching: find.byType(Icon),
  ),
);

Rect _label(WidgetTester tester, String title) =>
    tester.getRect(find.text(title));

void _run1() {
  testWidgets('the sort indicator sits at the cell end by default', (
    tester,
  ) async {
    await pumpApp(
      tester,
      _table([_column('a'), _column('b')], keys: const [MzSortKey('a')]),
    );
    final arrow = _arrow(tester, 'h-a');
    // Column a spans 0 to 160.
    expect(arrow.right, lessThanOrEqualTo(160));
    expect(arrow.right, greaterThan(140));
    expect(arrow.left, greaterThan(_label(tester, 'h-a').right + 20));
  });

  testWidgets('afterLabel puts it right after the label text', (tester) async {
    await pumpApp(
      tester,
      _table(
        [_column('a'), _column('b')],
        keys: const [MzSortKey('a')],
        position: MzSortIconPosition.afterLabel,
      ),
    );
    final arrow = _arrow(tester, 'h-a');
    final label = _label(tester, 'h-a');
    expect(arrow.left, greaterThanOrEqualTo(label.right));
    expect(arrow.left, lessThan(label.right + 16));
    expect(arrow.right, lessThan(100));
  });

  testWidgets('afterLabel keeps filterIcon at the trailing end', (
    tester,
  ) async {
    await pumpApp(
      tester,
      _table(
        [_column('a'), _column('b')],
        keys: const [MzSortKey('a')],
        position: MzSortIconPosition.afterLabel,
        filtering: MzTableFiltering(
          onChanged: (_) {},
          inputs: const {'a': MzColumnFilterInput(columnId: 'a', text: 'x')},
        ),
      ),
    );
    final arrow = tester.getRect(find.byIcon(Icons.arrow_upward));
    final filter = tester.getRect(find.byIcon(Icons.filter_alt));
    // Sort arrow sits right after the label; filter icon stays near trailing
    // edge of the 160px column.
    expect(arrow.right, lessThan(100));
    expect(filter.left, greaterThan(120));
  });

  testWidgets('start puts it before the label; a column overrides the '
      'theme', (tester) async {
    await pumpApp(
      tester,
      _table(
        [_column('a'), _column('b', position: MzSortIconPosition.end)],
        keys: const [MzSortKey('a'), MzSortKey('b')],
        position: MzSortIconPosition.start,
      ),
    );
    final a = _arrow(tester, 'h-a');
    expect(a.left, lessThan(16));
    expect(a.right, lessThanOrEqualTo(_label(tester, 'h-a').left));
    // Column b (160 to 320) keeps the end.
    expect(
      _arrow(tester, 'h-b').left,
      greaterThan(_label(tester, 'h-b').right),
    );
  });

  // A column can be narrower than its parts: they clip at the cell's
  // edge, with no overflow error.
  for (final width in [4.0, 12.0, 30.0]) {
    testWidgets('a sorted, hovered cell $width wide clips its parts', (
      tester,
    ) async {
      await pumpApp(
        tester,
        _table(
          [_column('a', width: width), _column('b')],
          keys: const [MzSortKey('a')],
        ),
      );
      final header = tester.getRect(headerRow());
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(
        location: Offset(header.left + width / 2, header.top + 10),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.byType(MzSortedHeaderCell), findsOneWidget);
    });
  }

  testWidgets('a narrow collapsible band clips its toggle', (tester) async {
    await withSemantics(tester, () async {
      await pumpApp(
        tester,
        _table([
          MzColumnGroup(
            id: 'g',
            label: 'Group',
            collapsible: true,
            children: [_column('a', width: 10)],
          ),
          _column('b'),
        ], header: MzTableHeader(onFoldChanged: (_) {})),
      );
      expect(tester.takeException(), isNull);
      // The toggle is the group's name, its state in the expanded flag.
      expect(
        find.semantics.byPredicate((node) {
          final data = node.getSemanticsData();
          return data.label == 'Group' &&
              data.flagsCollection.isButton &&
              data.flagsCollection.isExpanded == Tristate.isTrue;
        }),
        findsWidgets,
      );
    });
  });

  testWidgets('partsBuilder arranges the parts; null keeps the default', (
    tester,
  ) async {
    final seen = <Object, MzHeaderCellParts>{};
    final sorts = <MzSortChange>[];
    await pumpApp(
      tester,
      _table(
        [_column('a'), _column('b')],
        keys: const [MzSortKey('a'), MzSortKey('b')],
        onSort: sorts.add,
        header: MzTableHeader(
          partsBuilder: (context, parts) {
            seen[parts.column.id] = parts;
            if (parts.column.id != 'a') return null;
            return Row(
              children: [
                ?parts.sortIcon,
                Expanded(child: parts.label),
                ?parts.menuButton,
              ],
            );
          },
        ),
      ),
    );
    final a = seen['a']!;
    expect(a.sortOrder, MzSortOrder.ascending);
    expect(a.sortIndex, 1);
    expect(seen['b']!.sortIndex, 2);
    expect(a.filterIcon, isNull);
    expect(a.menuButton, isNotNull);
    expect(a.menuShown, isFalse);
    expect(a.sortIconPosition, MzSortIconPosition.end);
    // a: the indicator first and the menu button always shown.
    final icon = tester.getRect(
      find
          .descendant(
            of: find.ancestor(of: find.text('h-a'), matching: find.byType(Row)),
            matching: find.byIcon(Icons.arrow_upward),
          )
          .first,
    );
    expect(icon.right, lessThanOrEqualTo(_label(tester, 'h-a').left));
    expect(find.byIcon(Icons.more_vert), findsOneWidget);
    // b: the default arrangement.
    expect(
      _arrow(tester, 'h-b').left,
      greaterThan(_label(tester, 'h-b').right),
    );
    // A tap on the label still sorts.
    await tester.tap(find.text('h-a'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(sorts, isNotEmpty);
    expect(sorts.last.columnId, 'a');
  });

  testWidgets('parts carry the filter marker and the state', (tester) async {
    final seen = <Object, MzHeaderCellParts>{};
    await pumpApp(
      tester,
      _table(
        [_column('a'), _column('b')],
        filtering: MzTableFiltering(
          onChanged: (_) {},
          inputs: const {'b': MzColumnFilterInput(columnId: 'b', text: 'x')},
        ),
        header: MzTableHeader(
          partsBuilder: (context, parts) {
            seen[parts.column.id] = parts;
            return parts.arrange(showMenuButton: true);
          },
        ),
      ),
    );
    expect(seen['b']!.filterIcon, isNotNull);
    expect(seen['b']!.filtered, isTrue);
    expect(seen['a']!.filterIcon, isNull);
    expect(seen['a']!.sortIcon, isNull);
    // arrange(showMenuButton:) shows every menu button.
    expect(find.byIcon(Icons.more_vert), findsNWidgets(2));
  });

  testWidgets('the sliver form takes the header partsBuilder', (tester) async {
    await pumpApp(
      tester,
      CustomScrollView(
        slivers: [
          MzSliverTable.builder(
            rowCount: 3,
            itemExtent: 30,
            columns: [_column('a')],
            header: MzTableHeader(
              partsBuilder: (context, parts) =>
                  Text('parts ${parts.column.id}'),
            ),
          ),
        ],
      ),
    );
    expect(find.text('parts a'), findsOneWidget);
  });
}

// ---- header/mz_header_cell_test.dart ----
// MzSortedHeaderCell: a sorted column's label with its arrow, and the
// key's place when several keys sort; the arrow's side follows
// MzColumn.sortIconPosition; the theme's icon builder replaces the arrow
// (legacy/header/mz_header_row_gestures_test's sortIconBuilder case: the
// app's sort icons are its MzTableIcons's, as every other table icon).

Widget _table_2(List<MzSortKey> keys, {MzSortIconPosition? position}) =>
    SizedBox(
      width: 600,
      height: 300,
      child: MzTable.builder(
        rowCount: 2,
        itemExtent: 30,
        columns: [
          MzColumn(
            id: 'name',
            title: 'Name',
            width: const MzColumnWidth.fixed(200),
            sortIconPosition: position,
            text: (i) => 'n$i',
          ),
          MzColumn(
            id: 'age',
            title: 'Age',
            width: const MzColumnWidth.fixed(200),
            text: (i) => '$i',
          ),
        ],
        sorting: MzTableSorting(sortKeys: keys, onSort: (_) {}),
      ),
    );

void _run2() {
  testWidgets('one key: the label and the arrow, no place', (tester) async {
    await pumpApp(tester, _table_2(const [MzSortKey('name')]));
    expect(find.byType(MzSortedHeaderCell), findsOneWidget);
    expect(find.text('Name'), findsOneWidget);
    expect(find.text('1'), findsNothing);
  });

  testWidgets('two keys: each cell shows its place', (tester) async {
    await pumpApp(
      tester,
      _table_2(const [
        MzSortKey('age', MzSortOrder.descending),
        MzSortKey('name'),
      ]),
    );
    final cells = tester
        .widgetList<MzSortedHeaderCell>(find.byType(MzSortedHeaderCell))
        .toList();
    expect(
      {for (final c in cells) c.column.id: (c.order, c.index)},
      {'age': (MzSortOrder.descending, 1), 'name': (MzSortOrder.ascending, 2)},
    );
    expect(find.text('1'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
  });

  testWidgets('sortIconPosition puts the arrow before the label', (
    tester,
  ) async {
    Rect label() => tester.getRect(find.text('Name'));
    Rect arrow() => tester.getRect(
      find.descendant(
        of: find.byType(MzSortedHeaderCell),
        matching: find.byType(Icon),
      ),
    );
    await pumpApp(tester, _table_2(const [MzSortKey('name')]));
    expect(arrow().left, greaterThan(label().right));
    await pumpApp(
      tester,
      _table_2(const [MzSortKey('name')], position: MzSortIconPosition.start),
    );
    expect(arrow().right, lessThanOrEqualTo(label().left));
  });

  testWidgets("the theme's icon builder replaces the sort arrow", (
    tester,
  ) async {
    Widget themed(List<MzSortKey> keys) => MzTableTheme(
      data: MzTableThemeData(
        tokens: MzTableTokens(
          icons: MzTableIcons(
            builder: (context, role, data, {size, color}) => switch (role) {
              MzTableIconRole.sortAscending => const Text('U'),
              MzTableIconRole.sortDescending => const Text('D'),
              _ => Icon(data, size: size, color: color),
            },
          ),
        ),
      ),
      child: _table_2(keys),
    );
    await pumpApp(tester, themed(const []));
    expect(find.text('U'), findsNothing);
    await pumpApp(tester, themed(const [MzSortKey('name')]));
    expect(find.text('U'), findsOneWidget);
    await pumpApp(
      tester,
      themed(const [MzSortKey('name', MzSortOrder.descending)]),
    );
    expect(find.text('D'), findsOneWidget);
    expect(find.byIcon(Icons.arrow_upward), findsNothing);
    expect(find.byIcon(Icons.arrow_downward), findsNothing);
  });

  test(
    'MzHeaderLabelStyle, MzHeaderCellState, and MzHeaderCellParts values',
    () {
      const a = MzHeaderLabelStyle(
        sorted: TextStyle(fontWeight: FontWeight.bold),
        filtered: TextStyle(fontStyle: FontStyle.italic),
        hovered: TextStyle(color: Color(0xff112233)),
        focused: TextStyle(color: Color(0xff445566)),
      );
      final b = a.copyWith(sorted: const TextStyle(fontSize: 16));
      expect(b.sorted?.fontSize, 16);
      expect(b.filtered, a.filtered);
      expect(a.hashCode, a.hashCode);
      expect(a.toString(), contains('sorted'));
      expect(MzHeaderLabelStyle.lerp(a, b, 0), same(a));
      expect(MzHeaderLabelStyle.lerp(a, b, 1), same(b));
      expect(MzHeaderLabelStyle.lerp(a, b, 0.5), isNotNull);
      expect(MzHeaderLabelStyle.lerp(null, null, 0.5), isNull);

      const state = MzHeaderCellState(
        order: MzSortOrder.ascending,
        filtered: true,
        hovered: true,
        focused: true,
      );
      expect(state.hashCode, state.hashCode);

      const col = MzColumn(id: 'a', title: 'A');
      const parts = MzHeaderCellParts(
        column: col,
        label: Text('A'),
        alignment: AlignmentDirectional.centerStart,
        padding: EdgeInsets.zero,
        sortIconPosition: MzSortIconPosition.end,
        sortOrder: MzSortOrder.ascending,
        sortIndex: 1,
        filtered: true,
      );
      expect(parts.toString(), contains('MzHeaderCellParts(a'));
      expect(parts.toString(), contains('filtered'));
      const labelStyle = MzHeaderLabelStyle(sorted: TextStyle(fontSize: 15));
      expect(labelStyle.copyWith().sorted, const TextStyle(fontSize: 15));
    },
  );

  testWidgets('MzHeaderPartsClip lays out cleanly under unbounded width', (
    tester,
  ) async {
    await pumpApp(
      tester,
      const UnconstrainedBox(
        child: MzHeaderPartsClip(child: Text('Unbounded')),
      ),
    );
    expect(find.text('Unbounded'), findsOneWidget);
  });

  testWidgets(
    'column.headerStyle color overrides headerTheme and does not double-pad',
    (tester) async {
      const red = Color(0xffff0000);
      const black = Color(0xff000000);
      await pumpApp(
        tester,
        MzTableTheme(
          data: const MzTableThemeData(
            headerTheme: MzTableRowThemeData(
              textStyle: TextStyle(color: black),
            ),
          ),
          child: MzTable.builder(
            rowCount: 1,
            columns: [
              MzColumn(
                id: 'name',
                title: 'Name',
                width: const MzColumnWidth.fixed(180),
                headerStyle: MzCellStyle.from(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  textStyle: const TextStyle(color: red),
                ),
                text: (i) => 'n$i',
              ),
            ],
            sorting: MzTableSorting(
              sortKeys: const [MzSortKey('name')],
              onSort: (_) {},
            ),
          ),
        ),
      );
      final text = tester.widget<RichText>(
        find.descendant(of: find.text('Name'), matching: find.byType(RichText)),
      );
      expect(text.text.style?.color, red);
      // Cell padding is 20 (from RenderMzTableRow); MzSortedHeaderCell must not
      // add another 20px padding inside.
      expect(tester.getTopLeft(find.text('Name')).dx, closeTo(20, 2));
    },
  );

  testWidgets(
    'header inherits horizontal alignment from data cells without vertical '
    'y != 0 offset unless headerAlignment is explicit',
    (tester) async {
      const colTopEnd = MzColumn(
        id: 'a',
        title: 'Notes',
        width: MzColumnWidth.fixed(180),
        cellStyle: MzCellStyle(alignment: AlignmentDirectional.topEnd),
      );
      const colTopLeft = MzColumn(
        id: 'b',
        title: 'Desc',
        width: MzColumnWidth.fixed(180),
        cellStyle: MzCellStyle(alignment: Alignment.topLeft),
      );
      const colExplicit = MzColumn(
        id: 'c',
        title: 'Explicit',
        width: MzColumnWidth.fixed(180),
        headerStyle: MzCellStyle(alignment: Alignment.topCenter),
        cellStyle: MzCellStyle(alignment: Alignment.bottomRight),
      );
      const theme = MzTableThemeData();
      expect(
        mzHeaderLabelLook(theme, colTopEnd).alignment,
        AlignmentDirectional.centerEnd,
      );
      expect(
        mzHeaderLabelLook(theme, colTopLeft).alignment,
        Alignment.centerLeft,
      );
      expect(
        mzHeaderLabelLook(theme, colExplicit).alignment,
        Alignment.topCenter,
      );

      // Verify painted header cells vertically center inherited alignments.
      await pumpApp(
        tester,
        SizedBox(
          width: 600,
          height: 160,
          child: MzTableTheme(
            data: const MzTableThemeData(
              headerTheme: MzTableRowThemeData(height: 56),
            ),
            child: MzTable.builder(
              rowCount: 1,
              columns: const [colTopEnd, colTopLeft, colExplicit],
            ),
          ),
        ),
      );
      final header = rowsOf(tester, role: MzTableRowRole.header).single;
      final aRect = header.debugTextRects['a']!;
      final bRect = header.debugTextRects['b']!;
      final cRect = header.debugTextRects['c']!;
      expect(aRect.center.dy, closeTo(28, 2));
      expect(bRect.center.dy, closeTo(28, 2));
      expect(cRect.top, lessThan(8));
    },
  );
}
