// Rows not loaded yet (the legacy
// test/legacy/rows/mz_table_placeholder_live_rows_test.dart "lazy rows"
// group and test/legacy/cells/mz_merged_cells_looks_test.dart "placeholder rows
// paint skeleton bars, or the builder"). Loading is the app's: a lazy
// delegate reports MzTableRowKind.placeholder for a row it has not loaded,
// and the table asks it for each one it shows. With MzTablePlaceholder the
// row paints skeleton bars in the table's columns (no widget per cell) and
// is one semantics row that says it is loading. The flash cases of the
// legacy file are in cells/mz_cell_marks_test.dart.

import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/rows/raw_mz_table_row.dart';

import '../support/table_harness.dart';

const _bar = Color(0xFF00AA00);

const _theme = MzTableThemeData(
  dataRowHeight: 30,
  cellTheme: MzTableCellThemeData(placeholderColor: _bar),
);

final _columns = <MzColumnNode>[
  MzColumn(
    id: 'id',
    title: 'Id',
    width: const MzColumnWidth.fixed(100),
    text: (i) => '$i',
  ),
  MzColumn(
    id: 'price',
    title: 'Price',
    width: const MzColumnWidth.fixed(100),
    text: (i) => '${i * 10}',
  ),
];

/// [count] rows of which those [loadedAt] has loaded; the others are
/// placeholder rows, never read.
MzTableDelegate _lazy(
  int count, {
  required bool Function(int index) loadedAt,
  List<int>? reads,
  List<int>? asked,
  Widget? Function(int index)? special,
  Object? dataVersion,
}) => MzTableBuilderDelegate(
  rowCount: count,
  dataVersion: dataVersion,
  rowKey: (i) {
    if (loadedAt(i)) reads?.add(i);
    return i;
  },
  indexOfRowKey: (key) => key as int,
  rowKindAt: (i) =>
      loadedAt(i) ? MzTableRowKind.row : MzTableRowKind.placeholder,
  specialRowBuilder: (context, index, kind) {
    asked?.add(index);
    return special?.call(index);
  },
);

Finder _placeholderRow(int index) => find.byWidgetPredicate(
  (w) =>
      w is RawMzTableRow &&
      w.role == MzTableRowRole.placeholder &&
      w.index == index,
);

void main() {
  testWidgets('unloaded rows paint skeleton bars, and the delegate is asked '
      'for each one that shows, once', (tester) async {
    final asked = <int>[];
    await pumpTable(
      tester,
      MzTable(
        columns: _columns,
        placeholder: const MzTablePlaceholder(),
        delegate: _lazy(100, loadedAt: (i) => i < 3, asked: asked),
      ),
      theme: _theme,
    );
    // The rows to load are the placeholder rows the delegate is asked
    // for, as a SliverChildBuilderDelegate is asked for its children: the
    // rows that show (and the cache area), once each, never those below.
    expect(asked, isNotEmpty);
    expect(asked.first, 3);
    expect(asked.toSet(), hasLength(asked.length));
    expect(asked.every((i) => i >= 3 && i < 30), isTrue, reason: '$asked');
    final rows = rowsOf(tester, role: MzTableRowRole.placeholder);
    expect(rows, isNotEmpty);
    expect(rows.first.index, 3);
    // No widget per cell: the row paints a bar in each column, no text.
    expect(rows.first.debugCellTexts.values.whereType<String>(), isEmpty);
    expect(
      find.descendant(of: _placeholderRow(3), matching: find.byType(Text)),
      findsNothing,
    );
    expect(rows.first.size.height, 30);
    expect(
      rows.first,
      paints
        ..rrect(color: _bar)
        ..rrect(color: _bar),
    );
  });

  testWidgets('a bar sits in its cell as the column aligns its text, of a '
      'length that stays the same for the row and column', (tester) async {
    final rects = <RRect>[];
    Future<void> pump() => pumpTable(
      tester,
      MzTable(
        columns: const [
          MzColumn(
            id: 'end',
            title: 'End',
            width: MzColumnWidth.fixed(200),
            numeric: true,
          ),
        ],
        placeholder: const MzTablePlaceholder(),
        delegate: _lazy(3, loadedAt: (_) => false),
      ),
      theme: _theme,
    );
    await pump();
    final row = renderRow(tester, _placeholderRow(1));
    expect(
      row,
      paints..something((method, args) {
        if (method != #drawRRect) return false;
        rects.add(args[0] as RRect);
        return true;
      }),
    );
    final bar = rects.single.outerRect;
    // Inside the 8 px text padding, at its end, 10 high and centred.
    expect(bar.right, 192);
    expect(bar.left, greaterThan(8));
    expect(bar.height, 10);
    expect(bar.center.dy, 15);
    rects.clear();
    await pump();
    expect(
      renderRow(tester, _placeholderRow(1)),
      paints..something((method, args) {
        if (method != #drawRRect) return false;
        rects.add(args[0] as RRect);
        return true;
      }),
    );
    expect(rects.single.outerRect, bar);
  });

  testWidgets('off, the delegate builds the rows; on, its row replaces the '
      'skeleton at the row height', (tester) async {
    Widget table(MzTablePlaceholder? placeholder, {bool special = true}) =>
        MzTable(
          columns: _columns,
          placeholder: placeholder,
          delegate: _lazy(
            4,
            loadedAt: (i) => i < 2,
            special: special ? (i) => Text('special $i') : null,
            // Whether the delegate builds its own rows: new rows.
            dataVersion: special,
          ),
        );
    // Off: the delegate's rows.
    await pumpTable(tester, table(null), theme: _theme);
    expect(find.text('special 2'), findsOneWidget);
    expect(rowsOf(tester, role: MzTableRowRole.placeholder), isEmpty);
    // On, where the delegate builds none: skeleton bars.
    final semantics = tester.ensureSemantics();
    await pumpTable(
      tester,
      table(const MzTablePlaceholder(), special: false),
      theme: _theme,
    );
    expect(find.text('special 2'), findsNothing);
    expect(rowsOf(tester, role: MzTableRowRole.placeholder), hasLength(2));
    // A screen reader hears one row per loading row, not a row in a row.
    expect(find.semantics.byLabel('Loading'), findsNWidgets(2));
    final node = tester.getSemantics(_placeholderRow(2));
    expect(node.role, SemanticsRole.row);
    expect(node.indexInParent, 2);
    var parent = node.parent;
    while (parent != null && parent.role != SemanticsRole.table) {
      expect(parent.role, isNot(SemanticsRole.row));
      expect(parent.role, isNot(SemanticsRole.cell));
      parent = parent.parent;
    }
    semantics.dispose();
    // On, where the delegate builds one: its row at the row height.
    await pumpTable(tester, table(const MzTablePlaceholder()), theme: _theme);
    expect(find.text('special 3'), findsOneWidget);
    expect(rowsOf(tester, role: MzTableRowRole.placeholder), isEmpty);
    expect(
      tester
          .getSize(
            find
                .ancestor(
                  of: find.text('special 3'),
                  matching: find.byType(SizedBox),
                )
                .first,
          )
          .height,
      30,
    );
  });

  testWidgets('select all and the keys skip unloaded rows', (tester) async {
    var selected = MzSelectedRows.none;
    final controller = MzTableController();
    addTearDown(controller.dispose);
    await pumpTable(
      tester,
      StatefulBuilder(
        builder: (context, setState) => MzTable(
          columns: _columns,
          controller: controller,
          navigation: const MzTableNavigation.cells(),
          selection: MzTableSelection.rows(
            selected: selected,
            onChanged: (change) =>
                setState(() => selected = change.applyTo(selected)),
            checkboxColumn: const MzCheckboxColumn(),
            selectOnTap: null,
          ),
          placeholder: const MzTablePlaceholder(),
          delegate: _lazy(50, loadedAt: (i) => i < 3),
        ),
      ),
      theme: _theme,
    );
    final row = renderRow(tester, dataRow(2));
    await tester.tapAt(row.localToGlobal(const Offset(100, 10)));
    await tester.pump();
    expect(controller.cursor.value?.row, 2);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(controller.cursor.value?.row, 2);
    // The header's select all (Ctrl+A in row selection comes with st4f).
    final header = rowsOf(tester, role: MzTableRowRole.header).single;
    await tester.tapAt(
      header.localToGlobal(Offset(20, header.size.height / 2)),
    );
    await tester.pump();
    // One "all except none" change (audit 7 P7-1), which the app resolves
    // over the rows it has; the rows still loading show unselected.
    expect(selected, const MzSelectedRows.allExcept());
    expect(
      [
        for (final row in rowsOf(tester, role: MzTableRowRole.data))
          if (row.selected ?? false) row.index,
      ],
      [0, 1, 2],
    );
  });

  testWidgets('a paste over a row still loading is reported once, from its '
      'start row (st4e ruling 6: the app skips the rows it has not '
      'loaded)', (tester) async {
    final pastes = <MzCellPaste>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async =>
          call.method == 'Clipboard.getData' ? {'text': 'a\nb\nc'} : null,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final controller = MzTableController();
    addTearDown(controller.dispose);
    await pumpTable(
      tester,
      MzTable(
        columns: _columns,
        controller: controller,
        navigation: const MzTableNavigation.cells(),
        selection: const MzTableSelection.cells(),
        clipboard: MzTableClipboard(onPaste: pastes.add),
        placeholder: const MzTablePlaceholder(),
        // Row 2 is still loading.
        delegate: _lazy(6, loadedAt: (i) => i != 2),
      ),
      theme: _theme,
    );
    final row = renderRow(tester, dataRow(1));
    await tester.tapAt(row.localToGlobal(const Offset(150, 10)));
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(pastes.map((p) => (p.row, p.column)), [(1, 'price')]);
    expect(pastes.single.values, [
      ['a'],
      ['b'],
      ['c'],
    ]);
  });

  test('MzTablePlaceholder equality and hashCode', () {
    // Non-const invocation exercises constructor body at runtime.
    // ignore: prefer_const_constructors
    final a = MzTablePlaceholder();
    // ignore: prefer_const_constructors
    final b = MzTablePlaceholder();
    expect(a, b);
    expect(a.hashCode, b.hashCode);
  });
}
