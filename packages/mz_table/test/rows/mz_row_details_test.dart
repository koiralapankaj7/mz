import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rows/mz_table_row_shape.dart'
    show RenderMzRowShape;

import '../support/grouped_rows.dart' show findToggleLabel, pumpGrouped;
import '../support/semantics.dart';
import '../support/table_harness.dart' show dataRow;

void main() {
  group('mz row details', () {
    late Set<Object> expanded;
    final toggled = <Object>[];
    setUp(() {
      expanded = {};
      toggled.clear();
    });

    final columns = [
      for (final id in ['name', 'size'])
        MzColumn(
          id: id,
          width: const MzColumnWidth.fixed(150),
          text: (i) => '$id ${_rows[i]}',
        ),
    ];

    Widget table({
      Object? toggleColumn,
      MzRowStyleBuilder? rowStyle,
      MzTableItemExtentBuilder? itemExtentBuilder,
      MzTableNavigation? navigation,
    }) => StatefulBuilder(
      builder: (context, setState) => MzTable.builder(
        rowCount: _rows.length,
        rowKey: (i) => _rows[i],
        itemExtent: itemExtentBuilder == null ? 40 : null,
        itemExtentBuilder: itemExtentBuilder,
        columns: columns,
        style: MzTableStyle(row: rowStyle),
        navigation: navigation,
        rowDetails: MzRowDetails(
          expanded: expanded,
          toggleColumn: toggleColumn,
          onExpansionChanged: (change) => setState(() {
            toggled.add(change.key);
            expanded = change.applyTo(expanded);
          }),
          builder: (context, index) =>
              SizedBox(height: 100, child: Text('detail of ${_rows[index]}')),
        ),
      ),
    );

    testWidgets('tapping the toggle column opens a detail panel', (
      tester,
    ) async {
      await pumpGrouped(tester, table());
      expect(find.text('detail of a'), findsNothing);
      final below = tester.getTopLeft(dataRow(1)).dy;
      // The marker of row a, past the header (40).
      await tester.tapAt(const Offset(14, 40 + 20));
      await tester.pumpAndSettle();
      expect(toggled, ['a']);
      expect(find.text('detail of a'), findsOneWidget);
      // The panel sits under its row and pushes the next rows down.
      expect(tester.getTopLeft(find.text('detail of a')).dy, 40 + 40);
      expect(tester.getTopLeft(dataRow(1)).dy, below + 100);
      // A second tap closes it.
      await tester.tapAt(const Offset(14, 40 + 20));
      await tester.pumpAndSettle();
      expect(find.text('detail of a'), findsNothing);
      expect(tester.getTopLeft(dataRow(1)).dy, below);
    });

    testWidgets('with a row extent builder the panel pushes the next rows '
        'down too', (tester) async {
      await pumpGrouped(tester, table(itemExtentBuilder: (index) => 40));
      final below = tester.getTopLeft(dataRow(1)).dy;
      await tester.tapAt(const Offset(14, 40 + 20));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(tester.getTopLeft(find.text('detail of a')).dy, 40 + 40);
      expect(tester.getTopLeft(dataRow(1)).dy, below + 100);
      await tester.tapAt(const Offset(14, 40 + 20));
      await tester.pumpAndSettle();
      expect(find.text('detail of a'), findsNothing);
      expect(tester.getTopLeft(dataRow(1)).dy, below);
    });

    testWidgets('opening a panel keeps its row', (tester) async {
      await pumpGrouped(tester, table());
      final row = tester.element(dataRow(0));
      await tester.tapAt(const Offset(14, 40 + 20));
      await tester.pumpAndSettle();
      expect(tester.element(dataRow(0)), same(row));
    });

    testWidgets('a closed row has no box for its panel: the row sits in its '
        'shape, and the open panel beside it', (tester) async {
      await pumpGrouped(tester, table());
      RenderObject? shapeOf(int row) =>
          tester.renderObject(dataRow(row)).parent;
      // No column (or other box) between the shape and the row while closed.
      expect(shapeOf(0), isA<RenderMzRowShape>());
      await tester.tapAt(const Offset(14, 40 + 20));
      await tester.pumpAndSettle();
      expect(shapeOf(0), isA<RenderMzRowShape>());
      final panel = tester.renderObject(find.text('detail of a'));
      RenderObject? up = panel;
      while (up != null && up is! RenderMzRowShape) {
        up = up.parent;
      }
      expect(up, same(shapeOf(0)));
    });

    testWidgets("row focus: Right opens the focused row's panel, Left closes "
        'it', (tester) async {
      await pumpGrouped(
        tester,
        table(navigation: const MzTableNavigation.rows()),
      );
      await tester.tapAt(const Offset(100, 40 + 20));
      await tester.pump(kDoubleTapTimeout);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(find.text('detail of a'), findsOneWidget);
      // Open already: Right does not report it again.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(toggled, ['a']);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      expect(find.text('detail of a'), findsNothing);
      expect(toggled, ['a', 'a']);
    });

    testWidgets(
      'cell focus: the arrows open a panel on the toggle column only',
      (tester) async {
        await pumpGrouped(
          tester,
          table(navigation: const MzTableNavigation.cells()),
        );
        // The size cell: Right moves on, opening nothing.
        await tester.tapAt(const Offset(150 + 60, 40 + 20));
        await tester.pump(kDoubleTapTimeout);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
        await tester.pumpAndSettle();
        expect(toggled, isEmpty);
        // Now on the name cell: Right opens.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pumpAndSettle();
        expect(toggled, ['a']);
      },
    );

    testWidgets('a tap on the text leaves the panel', (tester) async {
      await pumpGrouped(tester, table());
      await tester.tapAt(const Offset(100, 40 + 20));
      await tester.pumpAndSettle();
      expect(toggled, isEmpty);
    });

    testWidgets('toggleColumn puts the marker in another column', (
      tester,
    ) async {
      await pumpGrouped(tester, table(toggleColumn: 'size'));
      await tester.tapAt(const Offset(14, 40 + 20));
      await tester.pumpAndSettle();
      expect(toggled, isEmpty);
      await tester.tapAt(const Offset(150 + 14, 40 + 20));
      await tester.pumpAndSettle();
      expect(toggled, ['a']);
    });

    testWidgets('a row with a detail panel opens it by semantics', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pumpGrouped(tester, table());
      expect(findToggleLabel('name a', expanded: false), findsOneWidget);
      final expand = find.semantics.byAction(SemanticsAction.expand);
      expect(expand, findsNWidgets(3));
      tester.semantics.performAction(
        find.semantics.byAction(SemanticsAction.expand).first,
        SemanticsAction.expand,
      );
      await tester.pumpAndSettle();
      expect(toggled, ['a']);
      expect(findToggleLabel('name a', expanded: true), findsOneWidget);
      expect(find.text('detail of a'), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('the panel is a row of its own with one cell (§2.17)', (
      tester,
    ) async {
      expanded = {'a'};
      final semantics = tester.ensureSemantics();
      await pumpGrouped(tester, table());
      final text = find.semantics.byLabel('detail of a').evaluate().single;
      SemanticsNode? cell = text;
      while (cell != null &&
          cell.getSemanticsData().role != SemanticsRole.cell) {
        cell = cell.parent;
      }
      expect(cell, isNotNull);
      final row = cell!.parent!;
      expect(row.getSemanticsData().role, SemanticsRole.row);
      expect(row.childrenCount, 1);
      semantics.dispose();
    });

    testWidgets('a disabled row has no marker', (tester) async {
      await withSemantics(tester, () async {
        await pumpGrouped(
          tester,
          table(
            rowStyle: (index) =>
                index == 0 ? const MzRowStyle(enabled: false) : null,
          ),
        );
        expect(findToggleLabel('name a', expanded: false), findsNothing);
        expect(findToggleLabel('name b', expanded: false), findsOneWidget);
      });
    });
  });

  group('keys', () {
    testWidgets('cells: Down goes into the area, Up back to its row', (
      tester,
    ) async {
      final c = await _pump(tester, const MzTableNavigation.cells());
      await _tapRow0(tester);
      await _key(tester, LogicalKeyboardKey.arrowDown);
      expect(c.cursor.value?.row, 1);
      await _key(tester, LogicalKeyboardKey.arrowDown);
      expect(_focused(), 'first');
      await _key(tester, LogicalKeyboardKey.arrowUp);
      expect(c.cursor.value?.row, 1);
      expect(c.cursor.value?.column, 'a');
      expect(_focused(), isNot('first'));
    });

    testWidgets('cells: Tab past the last cell goes in; Tab from the last '
        'control on to the next row; Shift+Tab back in', (tester) async {
      final c = await _pump(tester, const MzTableNavigation.cells());
      await _tapRow0(tester);
      await _key(tester, LogicalKeyboardKey.arrowDown);
      await _key(tester, LogicalKeyboardKey.tab);
      expect(c.cursor.value?.column, 'b');
      await _key(tester, LogicalKeyboardKey.tab);
      expect(_focused(), 'first');
      await _key(tester, LogicalKeyboardKey.tab);
      expect(_focused(), 'last');
      await _key(tester, LogicalKeyboardKey.tab);
      expect(c.cursor.value?.row, 2);
      expect(c.cursor.value?.column, 'a');
      await _key(tester, LogicalKeyboardKey.tab, shift: true);
      expect(_focused(), 'last');
      await _key(tester, LogicalKeyboardKey.tab, shift: true);
      expect(_focused(), 'first');
      await _key(tester, LogicalKeyboardKey.tab, shift: true);
      expect(c.cursor.value?.row, 1);
      expect(c.cursor.value?.column, 'b');
    });

    testWidgets('rows: Down goes in and on past the area; Up from the next '
        'row goes back in', (tester) async {
      final c = await _pump(tester, const MzTableNavigation.rows());
      await _tapRow0(tester);
      await _key(tester, LogicalKeyboardKey.arrowDown);
      await _key(tester, LogicalKeyboardKey.arrowDown);
      expect(_focused(), 'first');
      await _key(tester, LogicalKeyboardKey.arrowDown);
      expect(c.cursor.value?.row, 2);
      await _key(tester, LogicalKeyboardKey.arrowUp);
      expect(_focused(), 'last');
      // Left/Right directional focus inside detail area.
      await _key(tester, LogicalKeyboardKey.arrowLeft);
      await _key(tester, LogicalKeyboardKey.arrowRight);
    });

    for (final (name, nav) in [
      ('cells', const MzTableNavigation.cells()),
      ('rows', const MzTableNavigation.rows()),
    ]) {
      testWidgets('$name: pressing Escape inside detail panel returns focus '
          'to parent row', (tester) async {
        final c = await _pump(tester, nav);
        await _tapRow0(tester);
        await _key(tester, LogicalKeyboardKey.arrowDown);
        expect(c.cursor.value?.row, 1);
        await _key(tester, LogicalKeyboardKey.arrowDown);
        expect(_focused(), 'first');
        await _key(tester, LogicalKeyboardKey.escape);
        expect(c.cursor.value?.row, 1);
        expect(_focused(), isNot('first'));
        expect(_focused(), 'MzTable');
      });
    }

    test('MzRowDetails equality, hashCode, and diagnostics', () {
      final a = MzRowDetails(
        builder: (_, _) => const SizedBox.shrink(),
        expanded: const {'a'},
        toggleColumn: 'name',
        onExpansionChanged: (_) {},
      );
      final b = MzRowDetails(
        builder: (_, _) => const SizedBox.shrink(),
        expanded: const {'a'},
        toggleColumn: 'name',
      );
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      final diag = a.toDiagnosticsNode().toStringDeep();
      expect(diag, contains('expanded'));
      expect(diag, contains('toggleColumn'));
      expect(diag, contains('has onExpansionChanged'));
    });
  });
}

const _rows = ['a', 'b', 'c'];

// --- Helpers from mz_row_details_keys_test.dart ---
final List<MzColumn> _columns = [
  for (final id in ['a', 'b'])
    MzColumn(
      id: id,
      width: const MzColumnWidth.fixed(100),
      text: (i) => '$id$i',
    ),
];

String? _focused() => FocusManager.instance.primaryFocus?.debugLabel;

Future<MzTableController> _pump(
  WidgetTester tester,
  MzTableNavigation navigation,
) async {
  final c = MzTableController();
  addTearDown(c.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Material(
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            height: 400,
            child: MzTable.builder(
              rowCount: 4,
              rowKey: (i) => i,
              indexOfRowKey: (key) => key as int,
              controller: c,
              columns: _columns,
              navigation: navigation,
              rowDetails: MzRowDetails(
                expanded: const {1},
                onExpansionChanged: (_) {},
                builder: (context, index) => const SizedBox(
                  height: 40,
                  child: Row(
                    children: [
                      Focus(
                        debugLabel: 'first',
                        child: SizedBox(width: 40, height: 40),
                      ),
                      Focus(
                        debugLabel: 'last',
                        child: SizedBox(width: 40, height: 40),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  return c;
}

Future<void> _tapRow0(WidgetTester tester) async {
  await tester.tapAt(
    tester.getRect(dataRow(0)).centerLeft + const Offset(80, 0),
  );
  await tester.pump(kDoubleTapTimeout);
}

Future<void> _key(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  bool shift = false,
}) async {
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
  await tester.sendKeyEvent(key);
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
  await tester.pump();
}
