// Consolidated tests for rendering/mz_table_node_table_test.dart.

import 'dart:ui' show Tristate;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';

import '../support/edit_harness.dart';
import '../support/grouped_rows.dart';
import '../support/selection_harness.dart';
import '../support/semantics.dart';
import '../support/table_harness.dart';

// ---- table (mz_table_node_table_test.dart) ----
// The table's semantics tree (the legacy
// test/legacy/core/mz_table_semantics_test.dart): Flutter's table roles
// (table > row > cell / columnHeader), the data rows' index, the scroll
// node's row count, a group row and a swiped row staying rows of the
// table (the legacy group row was the delegate's special row; here it is
// the grouping's groupRowBuilder, as the grouping rules). Its keyboard
// cases (the table's focus node, Tab to the header)
// for stage 3, the table node's summary for the localizations (stage 7);
// the legacy checkbox column (stage 2) made its rows four cells wide.

/// Every node under [root], depth first.
List<SemanticsNode> _all(SemanticsNode root) {
  final out = <SemanticsNode>[];
  void visit(SemanticsNode node) {
    out.add(node);
    node.visitChildren((child) {
      visit(child);
      return true;
    });
  }

  visit(root);
  return out;
}

SemanticsNode _table(WidgetTester tester) => _all(
  tester.binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!,
).singleWhere((n) => n.role == SemanticsRole.table);

Widget _people({MzTablePerformance? performance}) => MzTable.builder(
  rowCount: people.length,
  rowKey: (i) => people[i].id,
  columns: personColumns(),
  performance: performance ?? const MzTablePerformance(),
);

// ---- grid (mz_table_node_grid_test.dart) ----
// The table as a grid for screen readers: painted cells read their header
// and position, rows their position and selected state, the cursor's cell
// (or row, in row focus) holds the input focus only while the table has
// it, iOS hears the moves and the selection keys, and the table node
// names the table.
//
// Ported from test/legacy/core/mz_table_semantics_grid_test.dart: the
// assertions kept, the setup the index API (the cursor is the
// controller's `MzCellCursor`; the app moves it by setting its value).

const _ids = ['r0', 'r1', 'r2'];
const _names = ['Item 0', 'Item 1', 'Item 2'];

final _columns = [
  MzColumn(
    id: 'name',
    title: 'Name',
    width: const MzColumnWidth.fixed(100),
    text: (i) => _names[i],
  ),
  MzColumn(
    id: 'qty',
    title: 'Qty',
    width: const MzColumnWidth.fixed(80),
    text: (i) => '$i',
  ),
];

MzTableController _controller() {
  final controller = MzTableController();
  addTearDown(controller.dispose);
  return controller;
}

AppRows _appRows() {
  final rows = AppRows();
  addTearDown(rows.dispose);
  return rows;
}

/// The table of [_ids] with [columns], selecting rows into [rows].
Widget _gridTable({
  required MzTableController controller,
  AppRows? rows,
  List<MzColumnNode>? columns,
  MzTableNavigation? navigation = const MzTableNavigation.cells(),
  MzTableEditing? editing = const MzTableEditing(),
  MzCheckboxColumn? checkboxColumn,
  MzTablePerformance? performance,
  MzTableSemanticsLabels? labels,
}) {
  Widget table(MzSelectedRows? selected) => MzTable.builder(
    rowCount: _ids.length,
    rowKey: (i) => _ids[i],
    indexOfRowKey: (key) => _ids.indexOf(key as String),
    controller: controller,
    columns: columns ?? _columns,
    editing: editing,
    navigation: navigation,
    performance: performance ?? const MzTablePerformance(),
    header: MzTableHeader(semanticsLabels: labels),
    selection: selected == null
        ? null
        : MzTableSelection.rows(
            selected: selected,
            onChanged: (change) => rows!.take(change.applyTo(rows.value)),
            checkboxColumn: checkboxColumn,
            selectOnTap: null,
          ),
  );
  return rows == null
      ? table(null)
      : AppRowsBuilder(
          rows: rows,
          builder: (context, selected) => table(selected),
        );
}

Future<void> _pump(WidgetTester tester, Widget table, {FocusNode? field}) =>
    tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: Column(
            children: [
              if (field != null) TextField(focusNode: field),
              SizedBox(width: 400, height: 300, child: table),
            ],
          ),
        ),
      ),
    );

FocusNode _field() {
  final field = FocusNode();
  addTearDown(field.dispose);
  return field;
}

SemanticsNode _node(String label) =>
    find.semantics.byLabel(label).evaluate().single;

/// A tap [dx] into the row [index].
Future<void> _tapRow(WidgetTester tester, int index, {double dx = 10}) async {
  final row = rowsOf(
    tester,
    role: MzTableRowRole.data,
  ).firstWhere((row) => row.index == index);
  await tester.tapAt(row.localToGlobal(Offset(dx, 10)));
  await tester.pump();
}

/// The messages of [announcements].
List<String> _messages(List<Map<Object?, Object?>> announcements) => [
  for (final a in announcements)
    (a['data']! as Map<Object?, Object?>)['message']! as String,
];

/// Records the announcements sent to the platform until the test ends.
List<Map<Object?, Object?>> _captureAnnouncements(WidgetTester tester) {
  final announcements = <Map<Object?, Object?>>[];
  tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<Object?>(
    SystemChannels.accessibility,
    (message) async {
      final map = message! as Map<Object?, Object?>;
      if (map['type'] == 'announce') announcements.add(map);
      return null;
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger
        .setMockDecodedMessageHandler<Object?>(
          SystemChannels.accessibility,
          null,
        ),
  );
  return announcements;
}

// ---- menuRow (mz_table_node_menu_row_test.dart) ----
// The legacy test/legacy/core/mz_table_semantics_menu_row_test.dart: the
// table's one menu anchor (its hidden overlay portal) adds no row to the
// table node, with keys alone or with a column menu.

List<SemanticsNode> _menuRowAll(SemanticsNode root) {
  final out = <SemanticsNode>[];
  void visit(SemanticsNode node) {
    out.add(node);
    node.visitChildren((c) {
      visit(c);
      return true;
    });
  }

  visit(root);
  return out;
}

/// Whether [node] or a node under it says or does anything.
bool _speaks(SemanticsNode node) => _menuRowAll(node).any((n) {
  final d = n.getSemanticsData();
  return d.label.isNotEmpty ||
      d.value.isNotEmpty ||
      d.hasAction(SemanticsAction.tap);
});

List<SemanticsNode> _rows(WidgetTester tester) {
  final root = tester
      .binding
      .renderViews
      .first
      .owner!
      .semanticsOwner!
      .rootSemanticsNode!;
  final node = _menuRowAll(root)
      .singleWhere((n) => n.role == SemanticsRole.table);
  return node.debugListChildrenInOrder(DebugSemanticsDumpOrder.traversalOrder);
}

Future<void> _expectRowsOnly(WidgetTester tester, Widget table) async {
  await withSemantics(tester, () async {
    await pumpTable(tester, table);
    final rows = _rows(tester);
    // The header row and the five data rows, nothing else.
    expect(rows, hasLength(people.length + 1));
    expect(rows.where((r) => !_speaks(r)), isEmpty, reason: 'blank rows');
  });
}

void main() {
  group('table', () {
    testWidgets('the table is a table of rows of cells, the header row of '
        'column headers', (tester) async {
      await withSemantics(tester, () async {
        await pumpTable(tester, _people());
        final rows = _table(tester)
            .debugListChildrenInOrder(DebugSemanticsDumpOrder.traversalOrder);
        // Each child of the table is a row (Flutter checks the shape in debug
        // builds too), the header's first.
        expect(rows.map((r) => r.role), everyElement(SemanticsRole.row));
        expect(rows.length, people.length + 1);
        List<SemanticsRole> cellsOf(SemanticsNode row) {
          final roles = <SemanticsRole>[];
          row.visitChildren((cell) {
            roles.add(cell.role);
            return true;
          });
          return roles;
        }

        expect(cellsOf(rows.first), List.filled(3, SemanticsRole.columnHeader));
        for (final row in rows.skip(1)) {
          expect(cellsOf(row), List.filled(3, SemanticsRole.cell));
        }
        // The data rows' own index: the header has none.
        expect(rows.first.indexInParent, isNull);
        expect(
          [for (final r in rows.skip(1)) r.indexInParent],
          [0, 1, 2, 3, 4],
        );
      });
    });

    testWidgets('the scroll node counts the rows', (tester) async {
      await withSemantics(tester, () async {
        await pumpTable(tester, _people());
        final scroll = _table(tester).parent!;
        expect(scroll.getSemanticsData().scrollChildCount, people.length);
      });
    });

    for (final lean in [false, true]) {
      testWidgets('a row with nothing to scroll is no scrollable, and cells '
          'say no selected state without a cell selection'
          '${lean ? ' (lean rows)' : ''}', (tester) async {
        await withSemantics(tester, () async {
          await pumpTable(
            tester,
            _people(
              performance: MzTablePerformance(
                columnCacheExtent: lean
                    ? 200
                    : MzTablePerformance.defaultColumnCacheExtent,
              ),
            ),
          );
          final rows = _table(tester)
              .debugListChildrenInOrder(DebugSemanticsDumpOrder.traversalOrder);
          for (final row in rows) {
            final flags = row.getSemanticsData().flagsCollection;
            expect(flags.hasImplicitScrolling, isFalse);
            row.visitChildren((cell) {
              expect(
                cell.getSemanticsData().flagsCollection.isSelected,
                Tristate.none,
              );
              return true;
            });
          }
        });
      });
    }

    testWidgets('a row a feature or the app builds stays a row of the table', (
      tester,
    ) async {
      await withSemantics(tester, () async {
        // A swipe (row actions), a group row of the app's (one cell).
        MzTableRowKind kindAt(int i) =>
            i == 0 ? const MzTableRowKind.group(level: 0) : MzTableRowKind.row;
        await pumpTable(
          tester,
          MzTable(
            delegate: MzTableBuilderDelegate(
              rowCount: 3,
              rowKey: (i) => i == 0 ? 'group' : people[i - 1].id,
              rowKindAt: kindAt,
              groupRowOf: (i) => i == 0 ? null : 0,
              groupAt: (i) => i == 0
                  ? const MzTableGroup(
                      key: 'group',
                      columnId: 'name',
                      value: 'Group',
                      depth: 0,
                      count: 2,
                      collapsed: false,
                    )
                  : null,
            ),
            columns: personColumns(),
            grouping: MzTableGrouping(
              groupRowBuilder: (context, index, group) => const Text('Group'),
            ),
            navigation: const MzTableNavigation.rows(),
            rowSwiping: MzRowSwiping(
              end: [MzSwipeAction(label: 'Delete', onPressed: (_) {})],
            ),
          ),
        );
        final rows = _table(tester)
            .debugListChildrenInOrder(DebugSemanticsDumpOrder.traversalOrder);
        expect([
          for (final r in rows) r.role,
        ], List.filled(4, SemanticsRole.row));
        expect(
          rows[2].getSemanticsData().customSemanticsActionIds,
          hasLength(1),
        );
      });
    });
  });
  group('grid', () {
    testWidgets('painted cells read their header and position', (tester) async {
      final semantics = tester.ensureSemantics();
      await _pump(
        tester,
        _gridTable(controller: _controller(), rows: _appRows()),
      );
      expect(
        _node('Item 1').getSemanticsData(),
        isSemantics(
          label: 'Item 1',
          hint: 'Name, row 2 of 3, column 1 of 2',
          isSelected: false,
          isFocused: false,
          hasTapAction: true,
        ),
      );
      // Legacy said an enabled state on every cell; a cell says only that
      // it is disabled, as a disabled `DataRow`'s `DataCell`s do.
      expect(
        _node('Item 1').getSemanticsData().flagsCollection.isEnabled,
        isNot(Tristate.isFalse),
      );
      expect(_node('Item 1').indexInParent, 0);
      expect(
        _node('1').getSemanticsData().hint,
        'Qty, row 2 of 3, column 2 of 2',
      );
      expect(find.semantics.byLabel('Table, 3 rows, 2 columns'), findsOne);
      semantics.dispose();
    });

    testWidgets('rows carry their position, index and selected state', (
      tester,
    ) async {
      await withSemantics(tester, () async {
        final rows = _appRows();
        await _pump(tester, _gridTable(controller: _controller(), rows: rows));
        final row = _node('Row 2 of 3');
        expect(row.indexInParent, 1);
        expect(row.getSemanticsData(), isSemantics(isSelected: false));
        rows.take(const MzSelectedRows({'r1'}));
        await tester.pump();
        expect(
          _node('Row 2 of 3').getSemanticsData(),
          isSemantics(isSelected: true),
        );
      });
    });

    // The focused cell's node takes the input focus, which screen readers
    // read on every platform but iOS (the web moves the DOM focus to it,
    // Android, macOS, Windows and Linux send a focus event); an
    // announcement there would read each move twice. VoiceOver on iOS does
    // not follow that focus, so the move is announced there.
    testWidgets('the cell cursor is focused as it moves, and announced on '
        'iOS only', (tester) async {
      await withSemantics(tester, () async {
        final announcements = _captureAnnouncements(tester);
        final controller = _controller();
        await _pump(
          tester,
          _gridTable(controller: controller, rows: _appRows()),
        );
        // A tap focuses the first row's name cell.
        await _tapRow(tester, 0);
        expect(controller.cursor.value?.rowKey, 'r0');
        expect(controller.cursor.value?.column, 'name');
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        expect(controller.cursor.value?.rowKey, 'r1');
        expect(controller.cursor.value?.column, 'name');
        expect(
          _node('Item 1').getSemanticsData(),
          isSemantics(isFocused: true),
        );
        if (defaultTargetPlatform == TargetPlatform.iOS) {
          final data = announcements.single['data']! as Map<Object?, Object?>;
          expect(data['message'], 'Item 1, Name, row 2 of 3, column 1 of 2');
        } else {
          expect(announcements, isEmpty);
        }
      });
    }, variant: TargetPlatformVariant.all());

    testWidgets('the focused cell is focused for semantics only while the '
        'table holds focus', (tester) async {
      // A semantics node marked focused takes the input focus on the web:
      // a cell marked so while the focus is elsewhere (a find field moving
      // the table's focused cell) would steal it.
      await withSemantics(tester, () async {
        final controller = _controller();
        final field = _field();
        final tableFocus = FocusNode();
        addTearDown(tableFocus.dispose);
        await _pump(
          tester,
          MzTable.builder(
            rowCount: _ids.length,
            rowKey: (i) => _ids[i],
            controller: controller,
            focusNode: tableFocus,
            columns: _columns,
            editing: const MzTableEditing(),
            navigation: const MzTableNavigation.cells(),
          ),
          field: field,
        );
        await _tapRow(tester, 0);
        expect(
          _node('Item 0').getSemanticsData(),
          isSemantics(isFocused: true),
        );

        field.requestFocus();
        await tester.pump();
        await tester.pump();
        expect(
          _node('Item 0').getSemanticsData(),
          isSemantics(isFocused: false),
        );

        // The app moves the table's focused cell while the field keeps focus.
        controller.cursor.value = const MzCellPosition(
          row: 1,
          rowKey: 'r1',
          column: 'name',
          byKeyboard: true,
        );
        await tester.pump();
        expect(
          _node('Item 1').getSemanticsData(),
          isSemantics(isFocused: false),
        );
        expect(field.hasPrimaryFocus, isTrue);

        tableFocus.requestFocus();
        await tester.pump();
        await tester.pump();
        expect(
          _node('Item 1').getSemanticsData(),
          isSemantics(isFocused: true),
        );
      });
    });

    testWidgets('without cell navigation no cell is focused for semantics', (
      tester,
    ) async {
      // The table then has no focus node of its own, so a cell its cursor
      // focuses (a find stepping to a match) holds no input focus: marked
      // focused, it would take the find field's on the web.
      await withSemantics(tester, () async {
        final controller = _controller();
        final field = _field();
        await _pump(
          tester,
          _gridTable(controller: controller, navigation: null),
          field: field,
        );
        field.requestFocus();
        await tester.pump();
        controller.cursor.value = const MzCellPosition(
          row: 1,
          rowKey: 'r1',
          column: 'name',
          byKeyboard: true,
        );
        await tester.pump();
        expect(
          _node('Item 1').getSemanticsData(),
          isSemantics(isFocused: false),
        );
        expect(field.hasPrimaryFocus, isTrue);
      });
    });

    // Keyboard row mode: the focused row's node takes the input focus, as
    // a focused cell's does in cell mode, and iOS hears the move.
    for (final lean in [false, true]) {
      testWidgets('row mode focuses the focused row for semantics, and '
          'announces it on iOS only${lean ? ' (lean rows)' : ''}', (
        tester,
      ) async {
        await withSemantics(tester, () async {
          final announcements = _captureAnnouncements(tester);
          final controller = _controller();
          final field = _field();
          await _pump(
            tester,
            _gridTable(
              controller: controller,
              rows: _appRows(),
              navigation: const MzTableNavigation.rows(),
              editing: null,
              performance: MzTablePerformance(
                columnCacheExtent: lean
                    ? 200
                    : MzTablePerformance.defaultColumnCacheExtent,
              ),
            ),
            field: field,
          );
          await _tapRow(tester, 0);
          announcements.clear();
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await tester.pump();
          expect(controller.cursor.value?.rowKey, 'r1');
          expect(
            _node('Row 2 of 3').getSemanticsData(),
            isSemantics(isFocused: true, isSelected: false),
          );
          expect(
            _node('Row 1 of 3').getSemanticsData().flagsCollection.isFocused,
            Tristate.none,
          );
          // No cell holds the focus in row mode.
          expect(
            _node('Item 1').getSemanticsData().flagsCollection.isFocused,
            Tristate.none,
          );
          if (defaultTargetPlatform == TargetPlatform.iOS) {
            final data = announcements.single['data']! as Map<Object?, Object?>;
            expect(data['message'], 'Item 1, Row 2 of 3');
          } else {
            expect(announcements, isEmpty);
          }

          // The focus leaving the table takes the row's along.
          field.requestFocus();
          await tester.pump();
          await tester.pump();
          expect(
            _node('Row 2 of 3').getSemanticsData().flagsCollection.isFocused,
            Tristate.none,
          );
        });
      }, variant: TargetPlatformVariant.all());
    }

    testWidgets('row mode focuses a focused group row for semantics', (
      tester,
    ) async {
      await withSemantics(tester, () async {
        final controller = _controller();
        await _pump(
          tester,
          MzTable(
            delegate: GroupedRows([
              tableGroup('g0', columnId: 'name'),
              'r0',
              tableGroup('g1', columnId: 'name'),
              'r1',
            ], keyOf: (entry) => entry),
            controller: controller,
            columns: [
              MzColumn(
                id: 'name',
                title: 'Name',
                width: const MzColumnWidth.fixed(100),
                text: (i) => _names[i ~/ 2],
              ),
              _columns[1],
            ],
            navigation: const MzTableNavigation.rows(),
            grouping: MzTableGrouping(onExpansionChanged: (_) {}),
          ),
        );
        await _tapRow(tester, 1);
        expect(controller.cursor.value?.rowKey, 'r0');
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        expect(controller.cursor.value?.rowKey, 'g1');
        expect(
          _node('Row 3 of 4').getSemanticsData(),
          isSemantics(isFocused: true),
        );
        expect(
          _node('Row 2 of 4').getSemanticsData().flagsCollection.isFocused,
          Tristate.none,
        );
      });
    });

    // The cursor's row focus mode (an editable table's keyboard row focus):
    // the keys move the row focus through the cell cursor, and the row the
    // focus rests on holds the input focus for screen readers, as in row
    // mode; no cell does. An open editor holds it instead.
    for (final lean in [false, true]) {
      testWidgets("the cursor's row focus mode focuses the focused row for "
          'semantics${lean ? ' (lean rows)' : ''}', (tester) async {
        await withSemantics(tester, () async {
          final controller = _controller();
          final field = _field();
          final tableFocus = FocusNode();
          addTearDown(tableFocus.dispose);
          await _pump(
            tester,
            MzTable.builder(
              rowCount: _ids.length,
              rowKey: (i) => _ids[i],
              indexOfRowKey: (key) => _ids.indexOf(key as String),
              controller: controller,
              focusNode: tableFocus,
              columns: [
                _columns[0],
                MzColumn(
                  id: 'qty',
                  title: 'Qty',
                  width: const MzColumnWidth.fixed(80),
                  text: (i) => '$i',
                  editor: textEditor,
                ),
              ],
              editing: const MzTableEditing(),
              navigation: const MzTableNavigation.cells(
                focusMode: MzCellFocusMode.row,
              ),
              performance: MzTablePerformance(
                columnCacheExtent: lean
                    ? 200
                    : MzTablePerformance.defaultColumnCacheExtent,
              ),
            ),
            field: field,
          );
          tableFocus.requestFocus();
          await tester.pump();
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await tester.pump();
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await tester.pump();
          expect(controller.cursor.value?.rowKey, 'r1');
          expect(
            _node('Row 2 of 3').getSemanticsData(),
            isSemantics(isFocused: true),
          );
          expect(
            _node('Row 1 of 3').getSemanticsData().flagsCollection.isFocused,
            Tristate.none,
          );
          expect(
            _node('Item 1').getSemanticsData().flagsCollection.isFocused,
            isNot(Tristate.isTrue),
          );

          // An open editor holds the focus; the row has it back after.
          await tester.sendKeyEvent(LogicalKeyboardKey.f2);
          await tester.pump();
          expect(controller.cursor.value?.active, isTrue);
          expect(
            _node('Row 2 of 3').getSemanticsData().flagsCollection.isFocused,
            Tristate.none,
          );
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pump();
          expect(controller.cursor.value?.active, isFalse);
          expect(
            _node('Row 2 of 3').getSemanticsData(),
            isSemantics(isFocused: true),
          );

          // The focus leaving the table takes the row's along.
          field.requestFocus();
          await tester.pump();
          await tester.pump();
          expect(
            _node('Row 2 of 3').getSemanticsData().flagsCollection.isFocused,
            Tristate.none,
          );
        });
      });
    }

    /// The checkbox and row-number columns before [_columns].
    List<MzColumnNode> featureColumns() => [MzColumn.rowNumber(), ..._columns];

    // On iOS (whose VoiceOver does not follow the input focus) the row
    // focus is announced with the row's first content cell, past the
    // selection checkbox and the row numbers, and its selected state; in row
    // mode and in the cursor's row focus mode alike.
    for (final cursorRows in [false, true]) {
      testWidgets('the row focus announces content and selection'
          '${cursorRows ? ' (cursor row focus)' : ''}', (tester) async {
        await withSemantics(tester, () async {
          final announcements = _captureAnnouncements(tester);
          final rows = _appRows();
          await _pump(
            tester,
            _gridTable(
              controller: _controller(),
              rows: rows,
              columns: featureColumns(),
              checkboxColumn: const MzCheckboxColumn(),
              navigation: cursorRows
                  ? const MzTableNavigation.cells(
                      focusMode: MzCellFocusMode.row,
                    )
                  : const MzTableNavigation.rows(),
              editing: cursorRows ? const MzTableEditing() : null,
            ),
          );
          await _tapRow(tester, 0, dx: 120);
          // After the tap: the app selects a row.
          rows.take(const MzSelectedRows({'r1'}));
          await tester.pump();
          announcements.clear();
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await tester.pump();
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await tester.pump();
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
          await tester.pump();
          expect(_messages(announcements), [
            'Item 1, selected, Row 2 of 3',
            'Item 2, Row 3 of 3',
            'Item 1, selected, Row 2 of 3',
          ]);
        });
      }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
    }

    // A key that changes the selection announces the row with its new
    // state: Shift+Down after the selection lands, Space on its own.
    for (final cursorRows in [false, true]) {
      testWidgets('a selection key announces the new state'
          '${cursorRows ? ' (cursor row focus)' : ''}', (tester) async {
        await withSemantics(tester, () async {
          final announcements = _captureAnnouncements(tester);
          final rows = _appRows();
          await _pump(
            tester,
            _gridTable(
              controller: _controller(),
              rows: rows,
              columns: featureColumns(),
              checkboxColumn: const MzCheckboxColumn(),
              navigation: cursorRows
                  ? const MzTableNavigation.cells(
                      focusMode: MzCellFocusMode.row,
                    )
                  : const MzTableNavigation.rows(),
              editing: cursorRows ? const MzTableEditing() : null,
            ),
          );
          await _tapRow(tester, 0, dx: 120);
          announcements.clear();
          await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
          await tester.pump();
          expect(rows.rows.contains('r1'), isTrue);
          await tester.sendKeyEvent(LogicalKeyboardKey.space);
          await tester.pump();
          expect(rows.rows.contains('r1'), isFalse);
          await tester.sendKeyEvent(LogicalKeyboardKey.space);
          await tester.pump();
          expect(_messages(announcements), [
            'Item 1, selected, Row 2 of 3',
            'Item 1, Row 2 of 3',
            'Item 1, selected, Row 2 of 3',
          ]);
        });
      }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
    }

    // The cell cursor (cell focus) says the selected state of the cell's
    // row too: a Shift+move selects rows.
    testWidgets("the cell cursor announces its row's selection", (
      tester,
    ) async {
      await withSemantics(tester, () async {
        final announcements = _captureAnnouncements(tester);
        final rows = _appRows();
        await _pump(tester, _gridTable(controller: _controller(), rows: rows));
        await _tapRow(tester, 0, dx: 20);
        announcements.clear();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pump();
        expect(rows.rows.contains('r1'), isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await tester.pump();
        expect(
          [
            for (final m in _messages(announcements))
              m.split(', ').take(2).join(', '),
          ],
          ['Item 1, selected', 'Item 2, Name', 'Item 1, selected'],
        );
      });
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    // Select all says how many rows it selected (VoiceOver reads no node's
    // new state).
    for (final cells in [false, true]) {
      testWidgets('select all announces the selected rows'
          '${cells ? ' (cell cursor)' : ''}', (tester) async {
        await withSemantics(tester, () async {
          final announcements = _captureAnnouncements(tester);
          final rows = _appRows();
          await _pump(
            tester,
            _gridTable(
              controller: _controller(),
              rows: rows,
              checkboxColumn: const MzCheckboxColumn(),
              navigation: cells
                  ? const MzTableNavigation.cells()
                  : const MzTableNavigation.rows(),
              editing: cells ? const MzTableEditing() : null,
            ),
          );
          await _tapRow(tester, 0, dx: 60);
          announcements.clear();
          await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
          await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
          await tester.pump();
          expect(rows.allRows || rows.rows.contains('r2'), isTrue);
          expect(_messages(announcements), ['3 selected']);
        });
      }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
    }

    testWidgets('position words are replaceable', (tester) async {
      final semantics = tester.ensureSemantics();
      await _pump(
        tester,
        _gridTable(
          controller: _controller(),
          rows: _appRows(),
          labels: MzTableSemanticsLabels(
            rowPosition: (row, count) => 'ligne $row sur $count',
            cellPosition: ({
              required header,
              required row,
              required rowCount,
              required column,
              required columnCount,
            }) => '$header $row/$rowCount',
            tableSummary: (rows, columns) => 'tableau $rows×$columns',
          ),
        ),
      );
      expect(find.semantics.byLabel('ligne 1 sur 3'), findsOne);
      expect(_node('Item 0').getSemanticsData().hint, 'Name 1/3');
      expect(find.semantics.byLabel('tableau 3×2'), findsOne);
      semantics.dispose();
    });

    testWidgets('the summary follows the shown columns and rows', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final controller = _controller();
      var count = _ids.length;
      var qtyShown = true;
      late StateSetter setRows;
      await _pump(
        tester,
        StatefulBuilder(
          builder: (context, set) {
            setRows = set;
            return MzTable.builder(
              rowCount: count,
              rowKey: (i) => _ids[i],
              controller: controller,
              // The app shows or hides qty.
              columns: MzColumnVisibilityChange(const [
                'qty',
              ], visible: qtyShown).applyTo(_columns),
            );
          },
        ),
      );
      expect(find.semantics.byLabel('Table, 3 rows, 2 columns'), findsOne);
      setRows(() => qtyShown = false);
      await tester.pump();
      expect(find.semantics.byLabel('Table, 3 rows, 1 column'), findsOne);
      setRows(() => count = 2);
      await tester.pump();
      expect(find.semantics.byLabel('Table, 2 rows, 1 column'), findsOne);
      setRows(() => qtyShown = true);
      await tester.pump();
      expect(find.semantics.byLabel('Table, 2 rows, 2 columns'), findsOne);
      semantics.dispose();
    });

    testWidgets('the table takes keyboard focus under its summary', (
      tester,
    ) async {
      // The node a screen reader lands on when the table takes keyboard
      // focus is the one that names the table, not an unnamed one below it.
      final semantics = tester.ensureSemantics();
      await _pump(
        tester,
        _gridTable(controller: _controller(), rows: _appRows()),
      );
      final focusable = [
        for (final node
            in find.semantics
                .byPredicate(
                  (node) =>
                      node.getSemanticsData().flagsCollection.isFocused !=
                      Tristate.none,
                )
                .evaluate())
          node.label,
      ];
      // The header's cells take the keyboard focus too, each named by its
      // title.
      expect(focusable, ['Table, 3 rows, 2 columns', 'Name', 'Qty']);
      final table = _node('Table, 3 rows, 2 columns');
      expect(
        table.getSemanticsData().flagsCollection.isFocused,
        Tristate.isFalse,
      );
      expect(table.getSemanticsData().hasAction(SemanticsAction.focus), isTrue);
      tester.semantics.performAction(
        find.semantics.byLabel('Table, 3 rows, 2 columns'),
        SemanticsAction.focus,
      );
      await tester.pump();
      expect(
        _node('Table, 3 rows, 2 columns')
            .getSemanticsData()
            .flagsCollection
            .isFocused,
        Tristate.isTrue,
      );
      semantics.dispose();
    });
  });
  group('menuRow', () {
    testWidgets('with a column menu, every row of the table node is a header '
        'or data row', (tester) async {
      await _expectRowsOnly(
        tester,
        MzTable.builder(
          rowCount: people.length,
          rowKey: (i) => people[i].id,
          columns: personColumns(),
          columnMenu: const MzColumnMenu(),
        ),
      );
    });

    testWidgets('with keys alone, every row of the table node is a header or '
        'data row', (tester) async {
      await _expectRowsOnly(
        tester,
        MzTable.builder(
          rowCount: people.length,
          rowKey: (i) => people[i].id,
          columns: personColumns(),
          navigation: const MzTableNavigation.cells(),
        ),
      );
    });

    testWidgets('an open column menu is read, and closed it leaves no row', (
      tester,
    ) async {
      await withSemantics(tester, () async {
        await pumpTable(
          tester,
          MzTable.builder(
            rowCount: people.length,
            rowKey: (i) => people[i].id,
            columns: personColumns(),
            columnMenu: const MzColumnMenu(),
            sorting: MzTableSorting(sortKeys: const [], onSort: (_) {}),
          ),
        );
        await tester.tapAt(
          tester.getTopLeft(headerRow()) + const Offset(20, 10),
          buttons: kSecondaryButton,
        );
        await tester.pumpAndSettle();
        expect(find.bySemanticsLabel('Sort ascending'), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.text('Sort ascending'), findsNothing);
        expect(_rows(tester), hasLength(people.length + 1));
      });
    });

    testWidgets(
      'table SemanticsAction.focus does not steal primary focus from an '
      'already-focused child inside the table',
      (tester) async {
        await withSemantics(tester, () async {
          final childFocus = FocusNode();
          addTearDown(childFocus.dispose);
          final tableFocus = FocusNode();
          addTearDown(tableFocus.dispose);
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: MzTable.builder(
                  rowCount: 2,
                  rowKey: (i) => i,
                  focusNode: tableFocus,
                  navigation: const MzTableNavigation.cells(),
                  columns: [
                    MzColumn(
                      id: 'a',
                      title: 'A',
                      width: const MzColumnWidth.fixed(150),
                      cellBuilder: (context, cell) => cell.row == 0
                          ? Focus(
                              focusNode: childFocus,
                              child: const Text('Editor'),
                            )
                          : Text('r${cell.row}'),
                    ),
                  ],
                ),
              ),
            ),
          );
          childFocus.requestFocus();
          await tester.pump();
          expect(childFocus.hasPrimaryFocus, isTrue);

          // A bubbled SemanticsAction.focus on the table node must leave
          // primary focus on childFocus instead of yanking it to tableFocus.
          tester.semantics.performAction(
            find.semantics.byLabel('Table, 2 rows, 1 column'),
            SemanticsAction.focus,
          );
          await tester.pump();
          expect(childFocus.hasPrimaryFocus, isTrue);
          expect(tableFocus.hasPrimaryFocus, isFalse);

          // When focus is outside the table, SemanticsAction.focus still
          // moves focus to tableFocus.
          childFocus.unfocus();
          await tester.pump();
          tester.semantics.performAction(
            find.semantics.byLabel('Table, 2 rows, 1 column'),
            SemanticsAction.focus,
          );
          await tester.pump();
          expect(tableFocus.hasPrimaryFocus, isTrue);
        });
      },
    );

    testWidgets('RenderMzTableNode handles reversed vertical scroll axis', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 320,
              height: 240,
              child: CustomScrollView(
                reverse: true,
                slivers: [
                  MzSliverTable.builder(
                    rowCount: 3,
                    rowKey: (i) => i,
                    columns: [
                      MzColumn(
                        id: 'a',
                        title: 'A',
                        width: const MzColumnWidth.fixed(120),
                        text: (i) => 'a$i',
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}
