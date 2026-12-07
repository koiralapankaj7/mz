import 'dart:ui' show Tristate;

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/navigation/mz_cell_cursor.dart' show mzStandInRow;
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/table/mz_screen_pointer.dart';

import '../support/action_cost_budgets.dart' show ActionKeys;
import '../support/action_table.dart' show MatrixRows;
import '../support/counting_delegate.dart';
import '../support/edit_harness.dart';
import '../support/keys_table.dart' as kt show tapCell;
import '../support/keys_table.dart' hide tapCell;
import '../support/perf_harness.dart';
import '../support/selection_harness.dart';
import '../support/semantics.dart';
import '../support/table_harness.dart';

class _S1Item {
  _S1Item(this.id, this.name, [this.qty = 'q']);
  final int id;
  String name;
  String qty;
}

List<_S1Item> _s1Items() => [
  for (var i = 0; i < 6; i++) _S1Item(i, 'n$i', 'q$i'),
];

/// Calls of the qty validator.
var _s1Validated = 0;

MzColumn _s1Name(
  List<_S1Item> rows, {
  bool editor = true,
  bool hidden = false,
}) => MzColumn(
  id: 'name',
  width: const MzColumnWidth.fixed(120),
  hidden: hidden,
  text: (i) => rows[i].name,
  value: (i) => rows[i].name,
  editor: editor ? textEditor : null,
);

MzColumn _s1Qty(List<_S1Item> rows, {bool editor = true}) => MzColumn(
  id: 'qty',
  width: const MzColumnWidth.fixed(120),
  text: (i) => rows[i].qty,
  value: (i) => rows[i].qty,
  validate: (row, value) {
    _s1Validated++;
    return value == 'warn' ? const MzValidation.warning('Check it') : null;
  },
  editor: editor ? textEditor : null,
);

Widget _s1Host(Widget child) => MaterialApp(
  home: Material(
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 400, height: 300, child: child),
    ),
  ),
);

/// The rows of [list], keyed by id.
MzTableDelegate _s1Rows(List<_S1Item> list) => MzTableBuilderDelegate(
  rowCount: list.length,
  rowKey: (i) => list[i].id,
  indexOfRowKey: (key) {
    final at = list.indexWhere((row) => row.id == key);
    return at < 0 ? null : at;
  },
  dataVersion: list,
);

/// A table of [rows] (the items the app shows) whose app writes into
/// [items] what the user commits.
Widget _s1Table({
  required bool sliver,
  required MzTableController controller,
  required List<_S1Item> items,
  List<_S1Item>? rows,
  List<MzColumnNode> Function(List<_S1Item> rows)? columns,
  MzEditMode mode = MzEditMode.cell,
  MzTableNavigation? navigation = const MzTableNavigation.cells(),
  List<MzCellEditEvent>? ends,
  List<Map<Object, Object?>>? rowEdits,
  EditApp? app,
  MzTableDelegate? delegate,
}) {
  final shown = rows ?? items;
  _S1Item item(Object? key) => items.firstWhere((i) => i.id == key);
  final editing = MzTableEditing(
    mode: mode,
    onEdit: (e) {
      ends?.add(e);
      app?.onEdit(e);
      if (e case MzRowEditEnd(:final values, :final rowKey)) {
        rowEdits?.add(values);
        if (values['name'] case final String name) item(rowKey).name = name;
      }
      // A cell-mode commit is written by the app.
      if (e case MzCellEditEnd(cancelled: false) when mode == MzEditMode.cell) {
        switch (e.columnId) {
          case 'qty':
            item(e.rowKey).qty = e.value! as String;
          default:
            item(e.rowKey).name = e.value! as String;
        }
      }
    },
    pending: app?.pending ?? const {},
  );
  final cols = (columns ?? (r) => [_s1Name(r), _s1Qty(r)])(shown);
  final rowsOf = delegate ?? _s1Rows(shown);
  return _s1Host(
    sliver
        ? CustomScrollView(
            slivers: [
              MzSliverTable(
                columns: cols,
                controller: controller,
                itemExtent: editRowHeight,
                navigation: navigation,
                editing: editing,
                delegate: rowsOf,
              ),
            ],
          )
        : MzTable(
            columns: cols,
            controller: controller,
            itemExtent: editRowHeight,
            navigation: navigation,
            editing: editing,
            delegate: rowsOf,
          ),
  );
}

MzTableController _s1Controller() {
  final controller = MzTableController();
  addTearDown(controller.dispose);
  return controller;
}

/// Fails when [listenable] is told while the tree builds.
void _s1NeverInBuild(Listenable listenable, String what) {
  void check() => expect(
    SchedulerBinding.instance.schedulerPhase,
    isNot(SchedulerPhase.persistentCallbacks),
    reason: '$what was told while the tree built',
  );
  listenable.addListener(check);
  addTearDown(() => listenable.removeListener(check));
}

/// Watches every owner the table's build could write to.
void _s1WatchOwners(MzTableController controller) {
  _s1NeverInBuild(controller.cursor, 'the cursor');
  _s1NeverInBuild(controller.draft, 'the draft');
  _s1NeverInBuild(controller.range, 'the range');
}

Future<void> _s1Key(WidgetTester tester, LogicalKeyboardKey key) =>
    sendKey(tester, key);

/// Where the cursor is: (row key, column).
(Object?, Object?) _s1At(MzTableController c) =>
    (c.cursor.value?.rowKey, c.cursor.value?.column);

void _s1Place(
  MzTableController controller,
  int row,
  Object column, {
  bool active = false,
}) => controller.cursor.value = MzCellPosition(
  row: row,
  rowKey: row,
  column: column,
  active: active,
  byKeyboard: true,
);

/// The ways an edit of row 2's name begins.
enum _S1Start { tap, arrows, tab, enter, code }

Future<void> _s1Start(
  WidgetTester tester,
  MzTableController controller,
  _S1Start start,
) async {
  switch (start) {
    case _S1Start.tap:
      // A tap focuses the cell, a second one edits it.
      await tapCell(tester, 2, 'name');
      await tester.pump(const Duration(milliseconds: 500));
      await tapCell(tester, 2, 'name');
      await tester.pump();
    case _S1Start.arrows:
      await tapCell(tester, 0, 'name');
      await tester.pump(const Duration(milliseconds: 500));
      await _s1Key(tester, LogicalKeyboardKey.arrowDown);
      await _s1Key(tester, LogicalKeyboardKey.arrowDown);
      await _s1Key(tester, LogicalKeyboardKey.f2);
    case _S1Start.tab:
      await tapCell(tester, 1, 'qty');
      await tester.pump(const Duration(milliseconds: 500));
      _s1Place(controller, 1, 'qty', active: true);
      await tester.pump();
      await _s1Key(tester, LogicalKeyboardKey.tab);
    case _S1Start.enter:
      await tapCell(tester, 2, 'name');
      await tester.pump(const Duration(milliseconds: 500));
      await _s1Key(tester, LogicalKeyboardKey.enter);
    case _S1Start.code:
      _s1Place(controller, 2, 'name', active: true);
      await tester.pump();
      await tester.pump();
  }
  final at = controller.cursor.value;
  expect(
    (at?.rowKey, at?.column, at?.active),
    (2, 'name', true),
    reason: start.name,
  );
  expect(editorField, findsOneWidget, reason: start.name);
}

const _s2Count = 30;

final _s2Columns = [
  for (final id in ['a', 'b', 'c', 'd'])
    MzColumn(
      id: id,
      width: const MzColumnWidth.fixed(100),
      text: (i) => '$id$i',
    ),
];

MzTableController _s2Controller() {
  final controller = MzTableController();
  addTearDown(controller.dispose);
  return controller;
}

Widget _s2Table(
  MzTableController controller,
  MzCellFocusMode mode, {
  MzTableSelection? selection,
  MzTableEditing? editing,
}) => MzTable.builder(
  rowCount: _s2Count,
  rowKey: (i) => i,
  indexOfRowKey: (key) => key as int,
  controller: controller,
  columns: _s2Columns,
  navigation: MzTableNavigation.cells(focusMode: mode),
  selection: selection,
  editing: editing,
);

Widget _s2Host(Widget table) => MaterialApp(
  home: Material(
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 500, height: 300, child: table),
    ),
  ),
);

Future<void> _s2Pump(
  WidgetTester tester,
  MzTableController controller,
  MzCellFocusMode mode,
) => tester.pumpWidget(_s2Host(_s2Table(controller, mode)));

Future<void> _s2Key(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  bool shift = false,
}) async {
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
  await tester.sendKeyEvent(key);
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
  await tester.pump();
}

/// Where the cursor is: "row/column", or "none".
String _s2At(MzTableController controller) => switch (controller.cursor.value) {
  final p? when !p.isHeader && p.column != null => '${p.row}/${p.column}',
  _ => 'none',
};

/// A tap on the cell of [column] (its place) in data row [row].
Future<void> _s2TapCell(WidgetTester tester, int row, int column) async {
  final box = rowsOf(
    tester,
    role: MzTableRowRole.data,
  ).firstWhere((r) => r.index == row);
  await tester.tapAt(box.localToGlobal(Offset(column * 100 + 50, 10)));
  await tester.pump();
}

final _s3Cols = bigTableColumns();

/// A group row every 100 rows.
final List<Object> _s3Grouped = [
  for (var g = 0; g < rowCountBig ~/ 100; g++) ...[
    MzTableGroup(
      key: 'g$g',
      columnId: 'c0',
      value: 'g$g',
      depth: 0,
      count: 100,
      collapsed: false,
    ),
    ...bigRows.skip(g * 100).take(100),
  ],
];

final List<Object> _s3Flat = List<Object>.of(bigRows);

/// [entries]'s keys and group starts, the data layer's own (made outside
/// the counts).
Map<Object, int> _s3IndexOf(List<Object> entries) => {
  for (var i = 0; i < entries.length; i++)
    if (entries[i] case final PRow r) r.id: i,
};

List<int> _s3StartsOf(List<Object> entries) => [
  for (var i = 0; i < entries.length; i++)
    if (entries[i] is MzTableGroup) i,
];

const _s5Width = 100.0;

bool _s5NotLabels(MzTableVicinity cell) => cell.column != 'c0';

/// [CountingDelegate]'s rows with no key index: the table searches
/// outward from where a key was.
class _S6NoLookup extends CountingDelegate {
  _S6NoLookup(super.rows, super.calls);

  @override
  int? indexOfRowKey(Object key) {
    calls.indexOfRowKey++;
    return null;
  }
}

/// [CountingDelegate]'s rows without keys: a row is its index.
class _S6Unkeyed extends CountingDelegate {
  _S6Unkeyed(super.rows, super.calls);

  @override
  Object? rowKey(int index) {
    calls.rowKey++;
    return null;
  }

  @override
  int? indexOfRowKey(Object key) {
    calls.indexOfRowKey++;
    return null;
  }
}

void main() {
  group('mz_cell_cursor_test', () {
    test('focusCell and clear set the value', () {
      final cursor = MzCellCursor();
      addTearDown(cursor.dispose);
      cursor.focusCell(2, 'a', rowKey: 'k');
      expect(
        cursor.value,
        const MzCellPosition(row: 2, rowKey: 'k', column: 'a'),
      );
      cursor.clear();
      expect(cursor.value, isNull);
    });

    test('a position is its row by key when it has one, else by index', () {
      const keyed = MzCellPosition(row: 2, rowKey: 'k');
      expect(keyed.isRow(7, 'k'), isTrue);
      expect(keyed.isRow(2, 'other'), isFalse);
      const unkeyed = MzCellPosition(row: 2);
      expect(unkeyed.isRow(2, null), isTrue);
      expect(unkeyed.copyWith(column: 'b').column, 'b');
      expect(
        keyed.hashCode,
        const MzCellPosition(row: 2, rowKey: 'k').hashCode,
      );
      expect(keyed.toString(), contains('k'));
    });

    test(
      'a header position shows on no row and mzStandInRow clamps safely',
      () {
        final asked = <int>[];
        final rows = MzTableBuilderDelegate(
          rowCount: 3,
          rowKindAt: (i) {
            asked.add(i);
            return MzTableRowKind.row;
          },
        );
        expect(
          MzScreenPointer.cursor(const MzCellPosition.header(column: 'a'))
              .rowIn(rows),
          isNull,
        );
        expect(asked, isEmpty, reason: 'no row is read for the header');
        expect(mzStandInRow(-1, rows), 0);
        expect(
          mzStandInRow(0, const MzTableBuilderDelegate(rowCount: 0)),
          isNull,
        );
      },
    );
  });
  group('mz_cell_cursor_configured_test', () {
    for (final sliver in [false, true]) {
      final form = sliver ? 'sliver' : 'box';

      group(
        '$form: an edit is dropped when the widget takes its cell away',
        () {
          for (final start in _S1Start.values) {
            for (final (gone, goOn) in [
              for (final gone in ['row', 'column', 'hidden column', 'editor'])
                for (final goOn in [false, true]) (gone, goOn),
            ]) {
              testWidgets('begun by ${start.name}, its $gone goes'
                  '${goOn ? ', then a key lets it go' : ''}', (tester) async {
                final controller = _s1Controller();
                final items = _s1Items();
                final ends = <MzCellEditEvent>[];
                Widget table({bool away = false}) => _s1Table(
                  sliver: sliver,
                  controller: controller,
                  items: items,
                  rows: away && gone == 'row'
                      ? ([...items]..removeAt(2))
                      : null,
                  columns: !away
                      ? null
                      : switch (gone) {
                          'column' => (r) => [_s1Qty(r)],
                          'hidden column' => (r) => [
                            _s1Name(r, hidden: true),
                            _s1Qty(r),
                          ],
                          'editor' => (r) => [
                            _s1Name(r, editor: false),
                            _s1Qty(r),
                          ],
                          _ => null,
                        },
                  ends: ends,
                );
                await tester.pumpWidget(table());
                await _s1Start(tester, controller, start);
                // Tab ended the edit it moved on from, told.
                ends.clear();
                _s1WatchOwners(controller);
                await tester.pumpWidget(table(away: true));
                expect(editorField, findsNothing);
                // Configured state: nothing reported or written; the cursor
                // keeps its address (R21) and the controller keeps the draft
                // of the cell.
                expect(ends, isEmpty);
                expect(controller.cursor.value?.active, isTrue);
                final draft = controller.draft;
                expect((draft.cell?.rowKey, draft.cell?.column), (2, 'name'));
                expect(items[2].name, 'n2');
                await tester.pump();
                expect(ends, isEmpty);
                // An edit is active while its cell shows (a pure read: nothing
                // was written as the cell went): the cell comes back with the
                // edit, and nothing is reported.
                await tester.pumpWidget(table());
                await tester.pump();
                expect(_s1At(controller), (2, 'name'));
                expect(editorField, findsOneWidget);
                expect(ends, isEmpty);
                if (!goOn) return;
                // The user goes on from an edit whose cell went (a key): it
                // is let go, and the cell comes back without it.
                await tester.pumpWidget(table(away: true));
                await _s1Key(tester, LogicalKeyboardKey.arrowDown);
                expect(controller.cursor.value?.active ?? false, isFalse);
                await tester.pumpWidget(table());
                await tester.pump();
                expect(controller.cursor.value?.active ?? false, isFalse);
                expect(editorField, findsNothing);
                expect(ends, isEmpty);
                expect(items[2].name, 'n2');
              });
            }
          }
        },
      );

      group('$form: edit modes', () {
        for (final mode in MzEditMode.values) {
          testWidgets('${mode.name}: the row goes as the table builds', (
            tester,
          ) async {
            final controller = _s1Controller();
            final items = _s1Items();
            final ends = <MzCellEditEvent>[];
            final app = EditApp(mode: mode);
            addTearDown(app.dispose);
            Widget table(List<_S1Item> rows) => _s1Table(
              sliver: sliver,
              controller: controller,
              items: items,
              rows: rows,
              mode: mode,
              ends: ends,
              app: app,
            );
            await tester.pumpWidget(table(items));
            await _s1Start(tester, controller, _S1Start.enter);
            await tester.enterText(editorField, 'typed');
            // Tab commits the cell: written (cell), staged (row, batch).
            await _s1Key(tester, LogicalKeyboardKey.tab);
            expect(_s1At(controller), (2, 'qty'));
            final staged = mode != MzEditMode.cell;
            expect(app.isEmpty, !staged);
            // The name's edit ended as Tab moved it on, told.
            expect(
              ends.whereType<MzCellEditEnd>().single.reason,
              MzCellEditEndReason.tab,
            );
            ends.clear();
            _s1WatchOwners(controller);
            await tester.pumpWidget(table([...items]..removeAt(2)));
            expect(editorField, findsNothing);
            expect(ends, isEmpty);
            await tester.pump();
            expect(ends, isEmpty);
            // What the app staged is the app's: the table drops nothing.
            expect(app.isEmpty, !staged);
            expect(items[2].name, mode == MzEditMode.cell ? 'typed' : 'n2');
          });
        }
      });

      testWidgets('$form: a focused row placed by code', (tester) async {
        // The one holder: code places the focus through the controller's
        // cursor (MzTableNavigation's own focusedRow owner is gone).
        final controller = _s1Controller();
        final items = _s1Items();
        await tester.pumpWidget(
          _s1Table(sliver: sliver, controller: controller, items: items),
        );
        _s1WatchOwners(controller);
        controller.cursor.focusCell(3, 'name', rowKey: 3);
        await tester.pump();
        expect(_s1At(controller), (3, 'name'));
        // A rebuild with the same settings keeps it.
        await tester.pumpWidget(
          _s1Table(sliver: sliver, controller: controller, items: items),
        );
        expect(_s1At(controller), (3, 'name'));
      });

      group('$form: a row edit whose editor goes while its row stays', () {
        for (final mode in MzEditMode.values) {
          testWidgets('${mode.name}: writes nothing and tells nobody as the '
              'table builds', (tester) async {
            final controller = _s1Controller();
            final items = _s1Items();
            final ends = <MzCellEditEvent>[];
            final rowEdits = <Map<Object, Object?>>[];
            final app = EditApp(
              mode: mode,
              write: (key, values) {
                if (values['name'] case final String name) {
                  items.firstWhere((i) => i.id == key).name = name;
                }
              },
            );
            addTearDown(app.dispose);
            Widget table({bool qtyEdits = true}) => _s1Table(
              sliver: sliver,
              controller: controller,
              items: items,
              columns: (r) => [_s1Name(r), _s1Qty(r, editor: qtyEdits)],
              mode: mode,
              ends: ends,
              rowEdits: rowEdits,
              app: app,
            );
            await tester.pumpWidget(table());
            await _s1Start(tester, controller, _S1Start.enter);
            await tester.enterText(editorField, 'typed');
            // Tab commits the name: written (cell), staged (row, batch); the
            // edit goes on in the qty cell.
            await _s1Key(tester, LogicalKeyboardKey.tab);
            expect(_s1At(controller), (2, 'qty'));
            await tester.enterText(editorField, 'q-typed');
            ends.clear();
            rowEdits.clear();
            _s1WatchOwners(controller);
            // The app takes the qty editor away; the row stays.
            await tester.pumpWidget(table(qtyEdits: false));
            expect(editorField, findsNothing);
            expect(ends, isEmpty);
            // The app's controller keeps the dropped draft.
            final draft = controller.draft;
            expect((draft.cell?.rowKey, draft.cell?.column), (2, 'qty'));
            expect(draft.text?.text, 'q-typed');
            // Nothing is written as the table builds: no row is reported, the
            // qty text typed is not written, and what the app staged stays
            // staged (row, batch).
            expect(rowEdits, isEmpty);
            expect(items[2].qty, 'q2');
            expect(items[2].name, mode == MzEditMode.cell ? 'typed' : 'n2');
            expect(app.isEmpty, mode == MzEditMode.cell);
            if (mode != MzEditMode.cell) {
              expect(app.valueOf(2, 'name'), 'typed');
              expect(app.has(2, 'qty'), isFalse);
            }
            // The editor comes back: the edit shows again (it is active
            // while its cell shows), reported to nobody.
            await tester.pumpWidget(table());
            await tester.pump();
            expect(_s1At(controller), (2, 'qty'));
            expect(editorField, findsOneWidget);
            expect(ends, isEmpty);
            expect(rowEdits, isEmpty);
            // The user goes on from it while its editor is away (a key): it
            // is let go, and the editor comes back without it.
            await tester.pumpWidget(table(qtyEdits: false));
            await _s1Key(tester, LogicalKeyboardKey.arrowDown);
            await tester.pumpWidget(table());
            await tester.pump();
            expect(controller.cursor.value?.active ?? false, isFalse);
            expect(editorField, findsNothing);
            expect(rowEdits, isEmpty);
            // The app saves what it staged, outside a build; the table
            // reports nothing for it.
            if (mode != MzEditMode.cell) {
              expect(app.commitAll(), isTrue);
              await tester.pump();
              expect(items[2].name, 'typed');
              expect(app.isEmpty, isTrue);
              expect(rowEdits, isEmpty);
            }
          });
        }
      });

      testWidgets('$form: the focused row is shown on its neighbour when its '
          'row goes, telling nobody as the table builds; the next move is '
          'told from there', (tester) async {
        final controller = _s1Controller();
        final items = _s1Items();
        final moved = <MzCursorChange>[];
        void moves(MzCursorChange event) {
          expect(
            SchedulerBinding.instance.schedulerPhase,
            isNot(SchedulerPhase.persistentCallbacks),
            reason: 'onCursorChanged ran while the tree built',
          );
          moved.add(event);
        }

        Widget table(List<_S1Item> rows) => _s1Table(
          sliver: sliver,
          controller: controller,
          items: items,
          rows: rows,
          navigation: MzTableNavigation.cells(onCursorChanged: moves),
        );
        await tester.pumpWidget(table(items));
        await tapCell(tester, 2, 'qty');
        await tester.pump(const Duration(milliseconds: 500));
        _s1Place(controller, 2, 'qty');
        await tester.pump();
        _s1WatchOwners(controller);
        moved.clear();
        var told = 0;
        void count() => told++;
        controller.cursor.addListener(count);
        addTearDown(() => controller.cursor.removeListener(count));
        await tester.pumpWidget(table([...items]..removeAt(2)));
        // The gone key ends the cursor (audit 9, A9-2): the row in its
        // place (item 3) takes it in this frame, telling no one.
        expect(_s1At(controller), (3, 'qty'));
        expect(moved, isEmpty);
        expect(told, 0);
        await tester.pump();
        expect(moved, isEmpty);
        // The next move is told, outside a build, from the row shown.
        await _s1Key(tester, LogicalKeyboardKey.arrowDown);
        expect(_s1At(controller), (4, 'qty'));
        expect(told, 1);
        expect(moved, hasLength(1));
        expect((moved.single.rowKey, moved.single.column), (4, 'qty'));
      });

      testWidgets('$form: a focused group row keeps its key in the cursor when '
          'the navigation goes', (tester) async {
        final controller = _s1Controller();
        final items = _s1Items();
        // A group row (key 'group') over the items.
        final grouped = MzTableBuilderDelegate(
          rowCount: items.length + 1,
          rowKindAt: (i) => i == 0
              ? const MzTableRowKind.group(level: 0)
              : MzTableRowKind.row,
          rowKey: (i) => i == 0 ? 'group' : items[i - 1].id,
          specialRowBuilder: (context, index, kind) => const Text('group'),
        );
        Widget table({required bool navigates}) => _s1Table(
          sliver: sliver,
          controller: controller,
          items: items,
          columns: (r) => [
            _s1Name([items.first, ...r]),
            _s1Qty([items.first, ...r]),
          ],
          navigation: navigates ? const MzTableNavigation.cells() : null,
          delegate: grouped,
        );
        await tester.pumpWidget(table(navigates: true));
        controller.cursor.focusCell(0, null, rowKey: 'group');
        await tester.pump();
        _s1NeverInBuild(controller.cursor, 'the cursor');
        await tester.pumpWidget(table(navigates: false));
        expect(controller.cursor.value?.rowKey, 'group');
        await tester.pumpWidget(table(navigates: true));
        expect(controller.cursor.value?.rowKey, 'group');
      });

      testWidgets('$form: a warning is reported with its value; new rows '
          'check nothing again', (tester) async {
        final controller = _s1Controller();
        final items = _s1Items();
        final ends = <MzCellEditEvent>[];
        Widget table(List<_S1Item> rows) => _s1Table(
          sliver: sliver,
          controller: controller,
          items: items,
          rows: rows,
          ends: ends,
        );
        await tester.pumpWidget(table(items));
        _s1Place(controller, 2, 'qty', active: true);
        await tester.pump();
        await tester.pump();
        await tester.enterText(editorField, 'warn');
        await submitEditor(tester);
        expect(
          ends.whereType<MzCellEditEnd>().single.validation,
          const MzValidation.warning('Check it'),
        );
        _s1WatchOwners(controller);
        // The same rows again, or the row written anew (an undo): the
        // results are the app's, nothing is checked.
        _s1Validated = 0;
        await tester.pumpWidget(table([...items]));
        final next = [...items]..[2] = _S1Item(2, 'n2', 'fixed');
        await tester.pumpWidget(table(next));
        await tester.pump();
        expect(_s1Validated, 0);
      });
    }
  });
  group('mz_cell_cursor_focus_modes_test', () {
    // The focus mode is a setting the table applies as it builds: the
    // cursor is not told, on the table's first build or a later one.
    testWidgets('the focus mode is configured state', (tester) async {
      final controller = _s2Controller();
      var told = 0;
      controller.cursor.addListener(() => told++);
      var mode = MzCellFocusMode.row;
      late StateSetter setMode;
      await tester.pumpWidget(
        _s2Host(
          StatefulBuilder(
            builder: (context, setState) {
              setMode = setState;
              return _s2Table(
                controller,
                mode,
                editing: const MzTableEditing(),
              );
            },
          ),
        ),
      );
      expect(told, 0);
      // The table works with it: a tap on a row focuses the row.
      await _s2TapCell(tester, 2, 1);
      await _s2Key(tester, LogicalKeyboardKey.arrowDown);
      expect(_s2At(controller), '3/a');
      told = 0;

      setMode(() => mode = MzCellFocusMode.cell);
      await tester.pump();
      expect(told, 0);
      await _s2Key(tester, LogicalKeyboardKey.arrowRight);
      expect(_s2At(controller), '3/b');
    });

    testWidgets('row mode: the focus rests on the first column', (
      tester,
    ) async {
      final controller = _s2Controller();
      await _s2Pump(tester, controller, MzCellFocusMode.row);
      // A tap anywhere on the row focuses the row.
      await _s2TapCell(tester, 1, 2);
      expect(_s2At(controller), '1/a');
      await _s2Key(tester, LogicalKeyboardKey.arrowRight);
      expect(_s2At(controller), '1/a', reason: 'Left / Right stay');
      await _s2Key(tester, LogicalKeyboardKey.arrowDown);
      expect(_s2At(controller), '2/a');
    });

    testWidgets('row mode: Home and End go to the first and last row', (
      tester,
    ) async {
      // As in keyboard row mode: the focus rests on rows, so the row's
      // first and last cells are no place to go.
      final controller = _s2Controller();
      await _s2Pump(tester, controller, MzCellFocusMode.row);
      await _s2TapCell(tester, 2, 1);
      await _s2Key(tester, LogicalKeyboardKey.end);
      expect(_s2At(controller), '29/a');
      await _s2Key(tester, LogicalKeyboardKey.home);
      expect(_s2At(controller), '0/a');
      // Cell mode keeps them in the row.
      await _s2Pump(tester, controller, MzCellFocusMode.cell);
      await _s2TapCell(tester, 2, 1);
      await _s2Key(tester, LogicalKeyboardKey.end);
      expect(_s2At(controller), '2/d');
      await _s2Key(tester, LogicalKeyboardKey.home);
      expect(_s2At(controller), '2/a');
    });

    testWidgets('row mode: Shift+End selects to the last row', (tester) async {
      final controller = _s2Controller();
      final rows = AppRows();
      addTearDown(rows.dispose);
      await tester.pumpWidget(
        _s2Host(
          AppRowsBuilder(
            rows: rows,
            builder: (context, selected) => _s2Table(
              controller,
              MzCellFocusMode.row,
              selection: MzTableSelection.rows(
                selected: selected,
                onChanged: (change) => rows.take(change.applyTo(rows.value)),
                selectOnTap: null,
              ),
              editing: const MzTableEditing(),
            ),
          ),
        ),
      );
      await _s2TapCell(tester, 1, 1);
      await _s2Key(tester, LogicalKeyboardKey.end);
      await _s2Key(tester, LogicalKeyboardKey.arrowUp);
      await _s2Key(tester, LogicalKeyboardKey.arrowUp);
      expect(_s2At(controller), '27/a');
      await _s2Key(tester, LogicalKeyboardKey.end, shift: true);
      expect(_s2At(controller), '29/a');
      expect(
        [
          for (var i = 0; i < _s2Count; i++)
            if (rows.rows.contains(i)) i,
        ],
        [27, 28, 29],
      );
    });

    testWidgets('row mode: Tab and Shift+Tab leave the table', (tester) async {
      // Row mode has one stop per row: Tab walking the rows would trap the
      // focus in a long table.
      final controller = _s2Controller();
      final before = FocusNode(debugLabel: 'before');
      final after = FocusNode(debugLabel: 'after');
      addTearDown(before.dispose);
      addTearDown(after.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: Column(
              children: [
                TextButton(
                  focusNode: before,
                  onPressed: () {},
                  child: const Text('b'),
                ),
                SizedBox(
                  width: 500,
                  height: 300,
                  child: _s2Table(
                    controller,
                    MzCellFocusMode.row,
                    editing: const MzTableEditing(),
                  ),
                ),
                TextButton(
                  focusNode: after,
                  onPressed: () {},
                  child: const Text('a'),
                ),
              ],
            ),
          ),
        ),
      );
      await _s2TapCell(tester, 1, 2);
      await _s2Key(tester, LogicalKeyboardKey.arrowDown);
      expect(_s2At(controller), '2/a');
      await _s2Key(tester, LogicalKeyboardKey.tab);
      expect(after.hasPrimaryFocus, isTrue);
      expect(_s2At(controller), '2/a', reason: 'the row stays focused');

      await _s2TapCell(tester, 3, 0);
      await _s2Key(tester, LogicalKeyboardKey.tab, shift: true);
      expect(before.hasPrimaryFocus, isTrue);
    });

    testWidgets('cell mode: Tab still walks the cells', (tester) async {
      final controller = _s2Controller();
      await _s2Pump(tester, controller, MzCellFocusMode.cell);
      await _s2TapCell(tester, 1, 3);
      await _s2Key(tester, LogicalKeyboardKey.tab);
      expect(_s2At(controller), '2/a');
      await _s2Key(tester, LogicalKeyboardKey.tab, shift: true);
      expect(_s2At(controller), '1/d');
    });

    testWidgets('row mode: no cell reports focus', (tester) async {
      await withSemantics(tester, () async {
        final controller = _s2Controller();
        await _s2Pump(tester, controller, MzCellFocusMode.row);
        await _s2TapCell(tester, 1, 0);
        await _s2Key(tester, LogicalKeyboardKey.arrowDown);
        final cell = find.semantics.byLabel('a2').evaluate().single;
        expect(cell.flagsCollection.isFocused, isNot(Tristate.isTrue));
      });
    });

    testWidgets('cell mode keeps moving over cells', (tester) async {
      final controller = _s2Controller();
      await _s2Pump(tester, controller, MzCellFocusMode.cell);
      await _s2TapCell(tester, 1, 2);
      expect(_s2At(controller), '1/c');
      await _s2Key(tester, LogicalKeyboardKey.arrowRight);
      expect(_s2At(controller), '1/d');
    });

    testWidgets('none mode: no cell takes focus', (tester) async {
      final controller = _s2Controller();
      await _s2Pump(tester, controller, MzCellFocusMode.none);
      await _s2TapCell(tester, 1, 2);
      expect(_s2At(controller), 'none');
      await _s2Key(tester, LogicalKeyboardKey.arrowDown);
      expect(_s2At(controller), 'none');
    });

    // Row focus mode moves rows: with range selection on, Shift and an up
    // or down move extend the row selection (as in row navigation), not a
    // range over the first column's cells, which no cell shows.
    for (final mode in [MzCellFocusMode.row, MzCellFocusMode.cell]) {
      testWidgets('Shift+Down in a range table, focus mode ${mode.name}', (
        tester,
      ) async {
        final controller = _s2Controller();
        final rows = AppRows();
        addTearDown(rows.dispose);
        await tester.pumpWidget(
          _s2Host(
            AppRowsBuilder(
              rows: rows,
              builder: (context, selected) => _s2Table(
                controller,
                mode,
                selection: MzTableSelection.rows(
                  selected: selected,
                  onChanged: (change) => rows.take(change.applyTo(selected)),
                  selectOnTap: null,
                  cells: const MzTableSelection.cells(),
                ),
                editing: const MzTableEditing(),
              ),
            ),
          ),
        );
        await _s2TapCell(tester, 2, 1);
        if (mode == MzCellFocusMode.row) {
          // The app owns the selected rows.
          rows.take(MzSelectedRows.none);
          await tester.pump();
        }
        await _s2Key(tester, LogicalKeyboardKey.arrowDown, shift: true);
        await _s2Key(tester, LogicalKeyboardKey.arrowDown, shift: true);
        final ranges = controller.range.ranges;
        if (mode == MzCellFocusMode.row) {
          expect(rows.value.keys, {2, 3, 4});
          expect(ranges, isEmpty);
          expect(_s2At(controller), '4/a');
        } else {
          // Cell focus keeps the cell range.
          expect(ranges.single.anchorRow, 2);
          expect(ranges.single.focusRow, 4);
          expect(_s2At(controller), '4/b');
        }
      });
    }

    group('row mode editing', () {
      // 'a' (the row's focus column) has no editor; 'c' and 'd' have one.
      final names = <int, String>{};
      final columns = [
        for (final id in ['a', 'b', 'c', 'd'])
          MzColumn(
            id: id,
            width: const MzColumnWidth.fixed(100),
            text: (i) => id == 'c' ? names[i]! : '$id$i',
            editor: id == 'c' || id == 'd' ? textEditor : null,
          ),
      ];

      Future<MzTableController> pump(
        WidgetTester tester, {
        VoidCallback? onActivate,
      }) async {
        for (var i = 0; i < _s2Count; i++) {
          names[i] = 'n$i';
        }
        final controller = _s2Controller();
        final focus = FocusNode();
        addTearDown(focus.dispose);
        await tester.pumpWidget(
          _s2Host(
            StatefulBuilder(
              builder: (context, setState) => MzTable.builder(
                rowCount: _s2Count,
                rowKey: (i) => i,
                indexOfRowKey: (key) => key as int,
                controller: controller,
                focusNode: focus,
                columns: columns,
                // The row focus mode and the app's own Enter (an action for
                // MzActivateIntent) are settings of cell navigation; editors
                // open with editing on.
                navigation: MzTableNavigation.cells(
                  focusMode: MzCellFocusMode.row,
                  actions: onActivate == null
                      ? null
                      : {
                          MzActivateIntent: CallbackAction<MzActivateIntent>(
                            onInvoke: (_) => onActivate(),
                          ),
                        },
                ),
                // The table does not write edits: the app does.
                editing: MzTableEditing(
                  onEdit: onCommit(
                    (e) => setState(() => names[e.row] = e.value! as String),
                  ),
                ),
              ),
            ),
          ),
        );
        focus.requestFocus();
        await tester.pump();
        await _s2Key(tester, LogicalKeyboardKey.arrowDown);
        await _s2Key(tester, LogicalKeyboardKey.arrowDown);
        expect(_s2At(controller), '1/a');
        return controller;
      }

      String activeAt(MzTableController controller) =>
          switch (controller.cursor.value) {
            final p? when p.active => '${p.row}/${p.column}',
            _ => 'none',
          };

      for (final key in [LogicalKeyboardKey.f2, LogicalKeyboardKey.enter]) {
        testWidgets(
          '${key.keyLabel} edits the first editable cell of the row',
          (tester) async {
            final controller = await pump(tester);
            await _s2Key(tester, key);
            await tester.pump();
            expect(activeAt(controller), '1/c');
            expect(find.byType(EditableText), findsOneWidget);
            await tester.enterText(find.byType(EditableText), 'edited');
            await tester.testTextInput.receiveAction(TextInputAction.done);
            await tester.pump();
            await tester.pump();
            expect(names[1], 'edited');
            expect(activeAt(controller), 'none');
            // The focus is back on the row.
            expect(_s2At(controller), '1/a');
            await _s2Key(tester, LogicalKeyboardKey.arrowDown);
            expect(_s2At(controller), '2/a');
          },
        );
      }

      testWidgets('Escape cancels and gives the row the focus back', (
        tester,
      ) async {
        final controller = await pump(tester);
        await _s2Key(tester, LogicalKeyboardKey.f2);
        await tester.pump();
        await tester.enterText(find.byType(EditableText), 'nope');
        await _s2Key(tester, LogicalKeyboardKey.escape);
        await tester.pump();
        expect(activeAt(controller), 'none');
        expect(names[1], 'n1');
        expect(_s2At(controller), '1/a');
        await _s2Key(tester, LogicalKeyboardKey.arrowDown);
        expect(_s2At(controller), '2/a');
      });

      testWidgets("Enter activates the row when the app's action takes it", (
        tester,
      ) async {
        final activated = <String>[];
        late MzTableController controller;
        controller = await pump(
          tester,
          onActivate: () => activated.add(_s2At(controller)),
        );
        await _s2Key(tester, LogicalKeyboardKey.enter);
        expect(activated, ['1/a']);
        expect(activeAt(controller), 'none');
        // F2 edits either way.
        await _s2Key(tester, LogicalKeyboardKey.f2);
        await tester.pump();
        expect(activeAt(controller), '1/c');
      });
    });

    // Turning cells to rows leaves the focused cell on its column: the
    // next key moves from the row, as row mode does, and is not spent
    // bringing the focus to the row's column.
    for (final key in [
      LogicalKeyboardKey.arrowDown,
      LogicalKeyboardKey.arrowUp,
    ]) {
      testWidgets('the first ${key.keyLabel} after cells turn to rows moves', (
        tester,
      ) async {
        final controller = _s2Controller();
        var mode = MzCellFocusMode.cell;
        late StateSetter setMode;
        await tester.pumpWidget(
          _s2Host(
            StatefulBuilder(
              builder: (context, setState) {
                setMode = setState;
                return _s2Table(
                  controller,
                  mode,
                  editing: const MzTableEditing(),
                );
              },
            ),
          ),
        );
        await _s2TapCell(tester, 3, 2);
        expect(_s2At(controller), '3/c');
        setMode(() => mode = MzCellFocusMode.row);
        await tester.pump();
        await _s2Key(tester, key);
        expect(
          _s2At(controller),
          key == LogicalKeyboardKey.arrowDown ? '4/a' : '2/a',
        );
      });
    }
  });
  group('mz_cell_cursor_follow_row_cost_test', () {
    final budget = visibleRows * 16;

    for (final grouped in [false, true]) {
      final entries = grouped ? _s3Grouped : _s3Flat;
      final index = _s3IndexOf(entries);
      final starts = _s3StartsOf(entries);
      for (final sliver in [false, true]) {
        for (final nav in [false, true]) {
          for (final action in ['click', 'arrow + rebuild']) {
            if (!nav && action != 'click') continue;
            testWidgets('$action moving the focus (grouped $grouped, sliver '
                '$sliver, navigation $nav) reads O(visible) rows', (
              tester,
            ) async {
              final calls = DelegateCalls();
              final controller = MzTableController();
              addTearDown(controller.dispose);
              var selected = MzSelectedRows.none;
              Widget table(HostState host) {
                // A new delegate per parent build, as apps write it.
                final rows = MatrixRows(
                  entries,
                  calls,
                  keys: ActionKeys.keyed,
                  index: index,
                  starts: starts,
                );
                final selection = MzTableSelection.rows(
                  selected: selected,
                  onChanged: (change) =>
                      host.update(() => selected = change.applyTo(selected)),
                );
                final navigation = nav ? const MzTableNavigation.cells() : null;
                final grouping = grouped ? const MzTableGrouping() : null;
                return sliver
                    ? CustomScrollView(
                        slivers: [
                          MzSliverTable(
                            delegate: rows,
                            controller: controller,
                            columns: _s3Cols,
                            selection: selection,
                            navigation: navigation,
                            grouping: grouping,
                          ),
                        ],
                      )
                    : MzTable(
                        delegate: rows,
                        controller: controller,
                        columns: _s3Cols,
                        selection: selection,
                        navigation: navigation,
                        grouping: grouping,
                      );
              }

              await pumpBigTable(
                tester,
                Host(builder: (context, host) => table(host)),
              );
              final host = tester.state<HostState>(find.byType(Host));
              await tester.tapAt(const Offset(300, 135));
              await tester.pump();
              final before = controller.cursor.value?.row;
              calls.reset();
              await measureFrame(tester, () async {
                if (action == 'click') {
                  await tester.tapAt(const Offset(300, 255));
                } else {
                  await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
                  await tester.pump();
                  host.update();
                }
              }, rows: tableRows);
              // The focus moved (with the keys), so the cost is the move's.
              if (nav) expect(controller.cursor.value?.row, isNot(before));
              await unmount(tester);
              expect(calls.total, lessThan(budget), reason: '$calls');
            });
          }
        }
      }
    }
  });
  group('mz_cell_cursor_hidden_column_test', () {
    for (final k in [
      LogicalKeyboardKey.arrowRight,
      LogicalKeyboardKey.arrowLeft,
      LogicalKeyboardKey.tab,
      LogicalKeyboardKey.arrowDown,
    ]) {
      for (final editing in [false, true]) {
        testWidgets('focus on b, the app hides b, then ${k.keyLabel} '
            '(editing: $editing)', (tester) async {
          final c = MzTableController();
          addTearDown(c.dispose);
          var hidden = false;
          late StateSetter setState;
          await pumpKeys(
            tester,
            StatefulBuilder(
              builder: (context, set) {
                setState = set;
                return MzTable.builder(
                  rowCount: 5,
                  rowKey: (i) => i,
                  controller: c,
                  columns: [
                    for (final c in keyColumns(['a', 'b', 'c']))
                      if (c case MzColumn(id: 'b') when hidden)
                        c.copyWith(hidden: true)
                      else
                        c,
                  ],
                  navigation: const MzTableNavigation.cells(),
                  editing: editing ? MzTableEditing(onEdit: (_) {}) : null,
                );
              },
            ),
          );
          await kt.tapCell(tester, 1, 100);
          expect(c.cursor.value!.column, 'b');
          setState(() => hidden = true);
          await tester.pump();
          await key(tester, k);
          final at = (c.cursor.value!.row, c.cursor.value!.column);
          final want = {
            LogicalKeyboardKey.arrowRight: (1, 'c'),
            LogicalKeyboardKey.arrowLeft: (1, 'a'),
            LogicalKeyboardKey.tab: (1, 'c'),
            LogicalKeyboardKey.arrowDown: (2, 'c'),
          }[k];
          expect(at, anyOf(want, (2, 'a')));
        });
      }
    }
  });
  group('mz_cell_cursor_navigation_test', () {
    late MzTableController controller;
    setUp(() => controller = MzTableController());
    tearDown(() => controller.dispose());

    Future<void> pump(WidgetTester tester) => pumpTable(
      tester,
      MzTable.builder(
        rowCount: 100,
        rowKey: (i) => i,
        controller: controller,
        columns: [
          for (var i = 0; i < 40; i++)
            MzColumn(
              id: 'c$i',
              width: const MzColumnWidth.fixed(_s5Width),
              pin: i == 0 ? MzColumnPin.leading : MzColumnPin.none,
              text: (row) => 'c$i:r$row',
            ),
        ],
        // Column c0 (the row labels) never takes the focus.
        navigation: const MzTableNavigation.cells(canActivate: _s5NotLabels),
      ),
    );

    /// Where the cell of column [id] in data row [row] shows, globally.
    Rect at(WidgetTester tester, int row, String id) =>
        cellRect(tester, dataRow(row), id)!;

    testWidgets('Tab past the columns that show scrolls the column in', (
      tester,
    ) async {
      await pump(tester);
      await tester.tapAt(at(tester, 0, 'c4').center);
      await tester.pump();
      for (var i = 0; i < 8; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump(const Duration(milliseconds: 300));
      }
      expect(controller.cursor.value?.column, 'c12');
      final rect = at(tester, 0, 'c12');
      expect(rect.left, greaterThanOrEqualTo(_s5Width), reason: 'past the pin');
      expect(rect.right, lessThanOrEqualTo(600));
    });

    testWidgets('a cell the app focuses far outside the view shows once '
        'revealed', (tester) async {
      await pump(tester);
      controller.cursor.focusCell(2, 'c30', rowKey: 2);
      // The reveal completes as the frames it scrolls in pass.
      final revealed = controller.revealCell(2, 'c30');
      await tester.pump(const Duration(milliseconds: 300));
      await revealed;
      final rect = at(tester, 2, 'c30');
      expect(rect.left, greaterThanOrEqualTo(_s5Width), reason: 'past the pin');
      expect(rect.right, lessThanOrEqualTo(600));
    });
  });
  group('mz_cell_cursor_rows_cost_test', () {
    final budget = visibleRows * 16;
    final columns = bigTableColumns();

    testWidgets('a new list object of the same rows reads the rows shown', (
      tester,
    ) async {
      final calls = DelegateCalls();
      final controller = MzTableController();
      addTearDown(controller.dispose);
      late HostState host;
      await pumpBigTable(
        tester,
        Host(
          builder: (context, state) {
            host = state;
            return MzTable(
              // A new list object each build, as `rows.toList()` in build.
              delegate: CountingDelegate(List.of(bigRows), calls),
              columns: columns,
              controller: controller,
              navigation: const MzTableNavigation.cells(),
            );
          },
        ),
      );
      await tester.tapAt(const Offset(300, 135));
      await tester.pump();
      final at = controller.cursor.value;
      calls.reset();
      host.update();
      await tester.pump();
      // ignore: avoid_print
      print('new list object: $calls');
      expect(controller.cursor.value, at);
      expect(calls.total, lessThan(budget));
      await unmount(tester);
    });

    testWidgets('an insert at the top without a key index reads O(visible), '
        'the focused row found by its key', (tester) async {
      final calls = DelegateCalls();
      final controller = MzTableController();
      addTearDown(controller.dispose);
      var rows = bigRows;
      late HostState host;
      await pumpBigTable(
        tester,
        Host(
          builder: (context, state) {
            host = state;
            return MzTable(
              delegate: _S6NoLookup(rows, calls),
              columns: columns,
              controller: controller,
              navigation: const MzTableNavigation.cells(),
            );
          },
        ),
      );
      await tester.tapAt(const Offset(300, 135));
      await tester.pump();
      final at = controller.cursor.value!;
      calls.reset();
      host.update(() => rows = [PRow(-1), ...bigRows]);
      await tester.pump();
      // ignore: avoid_print
      print('insert at top: $calls');
      expect(calls.total, lessThan(budget));
      // The focused row moved by one: found by a search of the rows beside
      // its last place. The next key goes on from there.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(controller.cursor.value?.rowKey, (at.rowKey! as int) + 1);
      expect(controller.cursor.value?.row, at.row + 2);
      await unmount(tester);
    });

    testWidgets('a click on unkeyed rows looks no key up', (tester) async {
      final calls = DelegateCalls();
      await pumpBigTable(
        tester,
        MzTable(
          delegate: _S6Unkeyed(bigRows, calls),
          columns: columns,
          navigation: const MzTableNavigation.cells(),
        ),
      );
      await tester.tapAt(const Offset(300, 135));
      await tester.pump();
      calls.reset();
      await tester.tapAt(const Offset(300, 255));
      await tester.pump();
      // ignore: avoid_print
      print('unkeyed click: $calls');
      // No search and no lookup: the clicked row and its neighbours are
      // asked who they are (a null key: the row is its index), a few reads
      // whatever the row count.
      expect(calls.indexOfRowKey, 0);
      expect(calls.rowKey, lessThanOrEqualTo(10));
      expect(calls.total, lessThan(budget));
      await unmount(tester);
    });

    testWidgets('Ctrl+End reads O(visible)', (tester) async {
      final calls = DelegateCalls();
      final controller = MzTableController();
      addTearDown(controller.dispose);
      await pumpBigTable(
        tester,
        MzTable(
          delegate: CountingDelegate(bigRows, calls),
          columns: columns,
          controller: controller,
          navigation: const MzTableNavigation.cells(),
        ),
      );
      await tester.tapAt(const Offset(300, 135));
      await tester.pump();
      calls.reset();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.end);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      await tester.pump();
      // ignore: avoid_print
      print('Ctrl+End: $calls');
      expect(controller.cursor.value?.row, bigRows.length - 1);
      expect(calls.total, lessThan(budget));
      await unmount(tester);
    });
  });
}
