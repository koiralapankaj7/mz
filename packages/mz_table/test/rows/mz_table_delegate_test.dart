// ignore_for_file: avoid_print, the numbers are the result

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';

import '../support/edit_harness.dart';
import '../support/grouped_rows.dart';
import '../support/perf_harness.dart';
import '../support/table_harness.dart';

void main() {
  group('mz table delegate', () {
    test('a builder delegate answers from its callbacks', () {
      final delegate = MzTableBuilderDelegate(
        rowCount: 3,
        rowKey: (i) => 'k$i',
        indexOfRowKey: (key) => int.parse((key as String).substring(1)),
        rowKindAt: (i) => i == 0 ? MzTableRowKind.custom : MzTableRowKind.row,
        groupRowOf: (i) => i == 0 ? null : 0,
        fitRows: (id) => const [1, 2],
        itemRowCount: 2,
        dataVersion: 7,
      );
      expect(delegate.rowCount, 3);
      expect(delegate.rowKey(1), 'k1');
      expect(delegate.indexOfRowKey('k2'), 2);
      expect(delegate.rowKindAt(0), MzTableRowKind.custom);
      expect(delegate.rowKindAt(1).isRow, isTrue);
      expect(delegate.groupRowOf(2), 0);
      expect(delegate.fitRows('a'), [1, 2]);
      expect(delegate.itemRowCount, 2);
      expect(delegate.dataVersion, 7);
    });

    test('defaults: data rows with no keys', () {
      const delegate = MzTableBuilderDelegate(rowCount: 2);
      expect(delegate.rowKindAt(0), MzTableRowKind.row);
      expect(delegate.rowKey(0), isNull);
      expect(delegate.indexOfRowKey('x'), isNull);
      expect(delegate.groupRowOf(0), isNull);
      expect(delegate.rowRuns, isNull);
      expect(delegate.fitRows('a'), isNull);
      expect(delegate.toString(), contains('rowCount: 2'));
    });

    testWidgets('special rows come from the builder', (tester) async {
      final delegate = MzTableBuilderDelegate(
        rowCount: 1,
        specialRowBuilder: (context, index, kind) => Text('$kind $index'),
      );
      late Widget? built;
      await tester.pumpWidget(
        Builder(
          builder: (context) {
            built = delegate.buildSpecialRow(context, 0, MzTableRowKind.custom);
            return const SizedBox();
          },
        ),
      );
      expect(built, isA<Text>());
    });

    test('row kinds', () {
      const group = MzTableRowKind.group(level: 1);
      expect(group.isGroup, isTrue);
      expect(group.level, 1);
      expect(group, const MzTableRowKind.group(level: 1));
      expect(group, isNot(const MzTableRowKind.group(level: 0)));
      expect(const MzTableRowKind.groupFooter(level: 0).isGroupFooter, isTrue);
      expect(MzTableRowKind.custom.isRow, isFalse);
      expect(MzTableRowKind.placeholder.isRow, isFalse);
    });
  });

  group('held version', () {
    testWidgets('a wrapping cell grows its row after a value edit with a held '
        'dataVersion', (tester) async {
      final notes = List.generate(10, (i) => 'short');
      final columns = [
        MzColumn(
          id: 'notes',
          width: const MzColumnWidth.fixed(100),
          maxLines: null,
          drivesHeight: true,
          text: (i) => notes[i],
        ),
      ];
      Widget table() => MzTable(
        delegate: MzTableBuilderDelegate(
          rowCount: 10,
          rowKey: (i) => i,
          dataVersion: 1,
        ),
        columns: columns,
      );
      await pumpTable(tester, table());
      final before = tester.getSize(dataRow(1)).height;
      notes[1] =
          'a long note that wraps over several lines of text in the cell';
      await pumpTable(tester, table());
      expect(tester.getSize(dataRow(1)).height, greaterThan(before));
    });
  });

  group('key index cost', () {
    for (final indexed in [true, false]) {
      final cost = indexed ? 'O(visible)' : 'O(visible²)';
      testWidgets('a sort frame reads $cost row keys '
          'with${indexed ? '' : 'out'} the source key index', (tester) async {
        var rows = bigRows;
        // The source's own index of its sorted rows (as mz_collection's).
        var at = {for (final (i, r) in rows.indexed) r.id: i};
        var reads = 0;
        await pumpBigTable(
          tester,
          Host(
            builder: (context, host) => MzTable.builder(
              rowCount: rows.length,
              rowKey: (i) {
                reads++;
                return rows[i].id;
              },
              indexOfRowKey: indexed ? (key) => at[key] : null,
              columns: _cols,
            ),
          ),
        );
        final host = tester.state<HostState>(find.byType(Host));
        final reversed = rows.reversed.toList();
        final reversedAt = {for (final (i, r) in reversed.indexed) r.id: i};
        reads = 0;
        final p = await measureFrame(tester, () async {
          host.update(() {
            rows = reversed;
            at = reversedAt;
          });
        }, rows: tableRows);
        report('sort, ${indexed ? '' : 'no '}source index, rowKey=$reads', p);
        await unmount(tester);
        expect(
          reads,
          // Without it, each mounted row reads the rows beside its last
          // place, as far as the rows the list keeps mounted: some rows in
          // view squared, whatever the row count.
          lessThan(indexed ? 1000 : 8 * visibleRows * visibleRows),
          reason: 'row keys read in the sort frame',
        );
      });
    }

    testWidgets('without a key index, navigation + selection: actions read '
        'O(visible) keys', (tester) async {
      final budget = visibleRows * 16;
      var rows = bigRows;
      var selected = MzSelectedRows.none;
      await pumpBigTable(
        tester,
        Host(
          builder: (context, host) => MzTable.builder(
            rowCount: rows.length,
            rowKey: (i) => rowKeyOf(rows[i]),
            columns: _cols,
            navigation: const MzTableNavigation.cells(),
            selection: MzTableSelection.rows(
              selected: selected,
              onChanged: (change) =>
                  host.update(() => selected = change.applyTo(selected)),
            ),
          ),
        ),
      );
      final host = tester.state<HostState>(find.byType(Host));
      final costs = <String, int>{};
      Future<void> step(String name, Future<void> Function() action) async {
        Calls.reset();
        await action();
        await tester.pump();
        costs[name] = Calls.rowKey;
      }

      await step('click', () => tester.tapAt(const Offset(300, 200)));
      await step(
        'click another row',
        () => tester.tapAt(const Offset(300, 400)),
      );
      await step(
        'arrow down',
        () => tester.sendKeyEvent(LogicalKeyboardKey.arrowDown),
      );
      await step('parent rebuild', () async => host.update());
      await step('insert a row at the top', () async {
        host.update(() => rows = [PRow(rowCountBig), ...bigRows]);
      });
      await step(
        'arrow down after the insert',
        () => tester.sendKeyEvent(LogicalKeyboardKey.arrowDown),
      );
      await step(
        'space (select row)',
        () => tester.sendKeyEvent(LogicalKeyboardKey.space),
      );
      await step('insert another row at the top', () async {
        host.update(() => rows = [PRow(rowCountBig + 1), ...rows]);
      });
      print('PERF MzTable.builder keys: $costs');
      await unmount(tester);
      expect(costs.values, everyElement(lessThan(budget)), reason: '$costs');
    });
  });

  group('rename shows', () {
    for (final versioned in [true, false]) {
      testWidgets('the widget cell stays; a rename shows '
          '(dataVersion: $versioned)', (tester) async {
        await tester.pumpWidget(_Host(versioned: versioned));
        expect(columnTexts(tester, 'name'), ['ann', 'bob', 'cy']);
        final host = tester.state<_HostState>(find.byType(_Host));
        // ignore: invalid_use_of_protected_member, as the class calls it
        host.setState(() {
          host.names = [...host.names]..[1] = 'BOBBY';
          host.version++;
        });
        await tester.pump();
        expect(columnTexts(tester, 'name'), ['ann', 'BOBBY', 'cy']);
      });
    }
  });

  group('revision', () {
    testWidgets('a new revision shows new contents on the same rows', (
      tester,
    ) async {
      final items = List.generate(1000, (i) => i);
      Widget table(int revision, [List<int>? list]) {
        final rows = list ?? items;
        return MaterialApp(
          home: SizedBox(
            width: 300,
            height: 200,
            child: MzTable(
              delegate: MzTableBuilderDelegate(
                rowCount: rows.length,
                rowKey: (i) => rows[i],
                // A row rebuilds when its revision changes, so the revision
                // holds both the app's revision and its list (the old
                // MzTableData.list's version).
              ),
              columns: [
                MzColumn(
                  id: 'a',
                  width: const MzColumnWidth.fixed(100),
                  cellBuilder: (_, v) =>
                      Text('v${rows[v.row]}-${_values[rows[v.row]]}'),
                ),
              ],
            ),
          ),
        );
      }

      _values = {for (final i in items) i: 'x'};
      await tester.pumpWidget(table(0));
      expect(find.text('v1-x'), findsOneWidget);
      _values = {for (final i in items) i: 'y'};
      await tester.pumpWidget(table(1));
      expect(find.text('v1-y'), findsOneWidget);
      _values = {for (final i in items) i: 'z'};
      // A new list (version) re-indexes: row 0 removed.
      await tester.pumpWidget(table(1, items.sublist(1)));
      expect(find.text('v0-z'), findsNothing);
      expect(find.text('v1-z'), findsOneWidget);
    });
  });

  group('row keys collide', () {
    for (final collide in [false, true]) {
      testWidgets('keys whose text collides keep distinct rows '
          '(collide: $collide)', (tester) async {
        Object keyOf(int item) => collide ? _Id(item) : item;
        final controller = MzTableController();
        addTearDown(controller.dispose);
        Widget table(List<int> items) => MzTable.builder(
          rowCount: items.length,
          rowKey: (i) => keyOf(items[i]),
          controller: controller,
          columns: [
            MzColumn(
              id: 'a',
              width: const MzColumnWidth.fixed(100),
              cellBuilder: (_, cell) => Text('r${items[cell.row]}'),
            ),
          ],
          selection: _selection(),
        );
        await pumpTable(tester, table(const [0, 1, 2]));
        await pumpTable(tester, table(const [2, 0, 1]));
        expect(tester.takeException(), isNull);
        for (final item in [0, 1, 2]) {
          expect(find.text('r$item'), findsOneWidget);
        }
      });
    }

    testWidgets('an item key equal to a group key keeps distinct rows', (
      tester,
    ) async {
      final controller = MzTableController();
      addTearDown(controller.dispose);
      // The group row's key is 'x', as is the item's.
      final entries = <Object?>[tableGroup('x', columnId: 'a'), 'x'];
      await pumpTable(
        tester,
        MzTable(
          controller: controller,
          delegate: GroupedRows(entries, keyOf: (entry) => entry),
          columns: [
            MzColumn(
              id: 'a',
              width: const MzColumnWidth.fixed(100),
              text: (i) => 'item ${entries[i]}',
            ),
          ],
          grouping: const MzTableGrouping(),
          selection: _selection(),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(rowsOf(tester, role: MzTableRowRole.group), hasLength(1));
      expect(columnTexts(tester, 'a'), ['item x']);
    });
  });

  group('row keys', () {
    testWidgets('each place is its own row', (tester) async {
      final rows = _Places(_entries);
      Widget table(MzSelectedRows selected) => MzTable(
        delegate: _Places(_entries),
        selection: MzTableSelection.rows(selected: selected, onChanged: (_) {}),
        columns: [_idColumn(rows)],
      );
      await pumpTable(tester, table(MzSelectedRows.none));
      expect(tester.takeException(), isNull);
      expect(find.text('line 1'), findsNothing, reason: 'painted text');
      expect(_placesOf(tester, 1), ['A/1', 'B/1']);
      expect(_placesOf(tester, 3), ['B/3']);
      // Selection is by row key: the app selects both places of line 1 and
      // builds the table again.
      await pumpTable(tester, table(const MzSelectedRows({'A/1', 'B/1'})));
      expect(
        [
          for (final key in ['A/1', 'A/2', 'B/1', 'B/2', 'B/3'])
            _rowOf(tester, key).selected,
        ],
        [true, false, true, false, false],
      );
    });

    testWidgets('custom rows keep the places', (tester) async {
      final rows = _Places([
        ..._entries.take(4),
        const Custom('note'),
        ..._entries.skip(4),
      ]);
      expect(rows.rowKey(5), 'B/1');
      await pumpTable(
        tester,
        MzTable(delegate: rows, columns: [_idColumn(rows)]),
      );
      expect(tester.takeException(), isNull);
      expect(_placesOf(tester, 1), ['A/1', 'B/1']);
      expect(find.text('note'), findsOneWidget);
    });

    // Row navigation moves from the place the row focus is on: line 1 in
    // B is its second place, and Down goes on to line 2 in B, not in A.
    testWidgets('the row focus is on a place', (tester) async {
      final controller = MzTableController();
      addTearDown(controller.dispose);
      final rows = _Places(_entries);
      await pumpTable(
        tester,
        MzTable(
          controller: controller,
          navigation: const MzTableNavigation.rows(),
          selection: MzTableSelection.rows(
            selected: MzSelectedRows.none,
            onChanged: (_) {},
          ),
          grouping: const MzTableGrouping(),
          delegate: rows,
          columns: [_idColumn(rows)],
        ),
      );
      await tapCell(tester, 4, 'id');
      // The focused row's key is its place's (the row key).
      expect(controller.cursor.value?.rowKey, 'B/1');
      await sendKey(tester, LogicalKeyboardKey.arrowDown);
      expect(controller.cursor.value?.rowKey, 'B/2');
      await sendKey(tester, LogicalKeyboardKey.arrowDown);
      expect(controller.cursor.value?.rowKey, 'B/3');
      await sendKey(tester, LogicalKeyboardKey.arrowUp);
      await sendKey(tester, LogicalKeyboardKey.arrowUp);
      expect(controller.cursor.value?.rowKey, 'B/1');
      // Up again goes to the group row B, not past line 1's first place.
      await sendKey(tester, LogicalKeyboardKey.arrowUp);
      expect(controller.cursor.value?.rowKey, 'B');
    });

    // The keyboard's cell is on a place too: the keys move from it, only it
    // shows the focus, and an edit open on it shows its editor there only,
    // while it edits the item (both places show what it wrote).
    group('the cell focus is on a place', () {
      final names = <int, String>{};

      MzColumn nameColumn(GroupedRows rows) => MzColumn(
        id: 'name',
        width: const MzColumnWidth.fixed(120),
        text: (i) {
          final id = _lineAt(rows, i).id;
          return names[id] ?? 'n$id';
        },
        editor: textEditor,
      );

      /// The app's writes, which build its table again.
      final writes = ValueNotifier<int>(0);
      tearDownAll(writes.dispose);

      /// The app writes the name of the line it edits.
      MzTableEditing editing(GroupedRows rows, {List<MzCellEditEvent>? ends}) =>
          MzTableEditing(
            onEdit: onCommit((edit) {
              names[_lineAt(rows, edit.row).id] = edit.value! as String;
              writes.value++;
            }, also: ends?.add),
          );

      Future<MzTableController> pump(WidgetTester tester) async {
        names
          ..clear()
          ..addAll({1: 'n1', 2: 'n2', 3: 'n3'});
        final controller = MzTableController();
        addTearDown(controller.dispose);
        await pumpTable(
          tester,
          ValueListenableBuilder(
            valueListenable: writes,
            // New rows (a new delegate) after each write.
            builder: (context, _, _) {
              final rows = _Places(_entries);
              return MzTable(
                controller: controller,
                navigation: const MzTableNavigation.cells(),
                editing: editing(rows),
                delegate: rows,
                columns: [_idColumn(rows), nameColumn(rows)],
              );
            },
          ),
        );
        return controller;
      }

      /// Opens the edit of the name at row [index] (keyed [key]) from code.
      Future<void> open(
        WidgetTester tester,
        MzTableController controller,
        int index,
        Object key,
      ) async {
        controller.cursor.value = MzCellPosition(
          row: index,
          rowKey: key,
          column: 'name',
          active: true,
        );
        await tester.pump();
        await tester.pump();
      }

      /// The row key of the row that shows the editor.
      List<Object?> editorOn(WidgetTester tester) => [
        for (final element in editorField.evaluate())
          rowsOf(tester).firstWhere((row) {
            final box = element.renderObject! as RenderBox;
            final at = box.localToGlobal(box.size.center(Offset.zero));
            final top = row.localToGlobal(Offset.zero);
            return (top & row.size).contains(at);
          }).rowKey,
      ];

      testWidgets('the keys move from the place', (tester) async {
        final controller = await pump(tester);
        await tapCell(tester, 4, 'id');
        expect(_at(controller), 'id@B/1');
        expect(_focusShown(tester), [('B/1', 'id')]);
        await sendKey(tester, LogicalKeyboardKey.arrowDown);
        expect(_at(controller), 'id@B/2');
        expect(_focusShown(tester), [('B/2', 'id')]);
        await sendKey(tester, LogicalKeyboardKey.arrowUp);
        expect(_at(controller), 'id@B/1');
        expect(_focusShown(tester), [('B/1', 'id')]);
        // From the first place, Down goes on to line 2 there.
        await tapCell(tester, 1, 'id');
        expect(_at(controller), 'id@A/1');
        expect(_focusShown(tester), [('A/1', 'id')]);
        await sendKey(tester, LogicalKeyboardKey.arrowDown);
        expect(_at(controller), 'id@A/2');
        await sendKey(tester, LogicalKeyboardKey.arrowDown);
        expect(_at(controller), isNot(startsWith('id@A/')));
      });

      testWidgets('an edit shows its editor at its place', (tester) async {
        final controller = await pump(tester);
        await tapCell(tester, 4, 'id');
        await sendKey(tester, LogicalKeyboardKey.arrowRight);
        expect(_at(controller), 'name@B/1');
        await sendKey(tester, LogicalKeyboardKey.f2);
        expect(controller.cursor.value?.active, isTrue);
        expect(editorOn(tester), ['B/1']);
        await typeInEditor(tester, 'edited');
        await submitEditor(tester);
        expect(names[1], 'edited');
        // Both places show what it wrote.
        expect(columnTexts(tester, 'name'), [
          'edited',
          'n2',
          'edited',
          'n2',
          'n3',
        ]);
        expect(controller.cursor.value?.active, isFalse);
        expect(_at(controller), 'name@B/1');
        await sendKey(tester, LogicalKeyboardKey.arrowDown);
        expect(_at(controller), 'name@B/2');
        // Code names the row by its key, the place.
        await open(tester, controller, 4, 'B/1');
        expect(controller.cursor.value?.rowKey, 'B/1');
        expect(editorOn(tester), ['B/1']);
      });

      // The rows' place keys come and go (an item's place keyed by its
      // place, then by its item, as a grouping that shows an item in
      // several places comes and goes): every row comes back under a new
      // key, which is another row. The edit's row is gone: no editor shows,
      // nothing is written or reported, the draft keeps the typed text.
      testWidgets('an edit ends as its row goes as the place keys come and '
          'go', (tester) async {
        names
          ..clear()
          ..addAll({1: 'n1', 2: 'n2', 3: 'n3'});
        final controller = MzTableController();
        addTearDown(controller.dispose);
        final ends = <MzCellEditEvent>[];
        const lines = [_Line(1), _Line(2), _Line(3)];
        final byLine = GroupedRows(lines, keyOf: (l) => (l! as _Line).id);
        var places = true;
        late StateSetter rebuild;
        await pumpTable(
          tester,
          StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              final rows = places ? _Places(_entries) : byLine;
              return MzTable(
                controller: controller,
                navigation: const MzTableNavigation.cells(),
                editing: editing(rows, ends: ends),
                delegate: rows,
                columns: [nameColumn(rows)],
              );
            },
          ),
        );
        await open(tester, controller, 2, 'A/2');
        await typeInEditor(tester, 'typed');
        ends.clear();
        rebuild(() => places = false);
        await tester.pump();
        await tester.pump();
        expect(editorField, findsNothing);
        expect(names[2], 'n2', reason: 'nothing written');
        // New rows the app built the table with: no end is reported (the
        // user ended nothing); the app's controller keeps the typed text.
        expect(ends.whereType<MzCellEditEnd>(), isEmpty);
        expect(controller.draft.text?.text, 'typed');
      });

      testWidgets('an edit moves on from its place', (tester) async {
        final controller = await pump(tester);
        await open(tester, controller, 4, 'B/1');
        expect(editorOn(tester), ['B/1']);
        // Down in the editor: the edit goes on below this place.
        await sendKey(tester, LogicalKeyboardKey.arrowDown);
        expect(controller.cursor.value?.rowKey, 'B/2');
        expect(editorOn(tester), ['B/2']);
        // Up: back to line 1 at B.
        await sendKey(tester, LogicalKeyboardKey.arrowUp);
        expect(controller.cursor.value?.rowKey, 'B/1');
      });
    });

    // New rows move the edited item to another place, far below the rows in
    // view (a regroup of a multi-value grouping: its place key changes from
    // one section to another). The new key is another row: the edit's row
    // is gone, no editor shows, and nothing is written or reported.
    testWidgets('[E3] [L7] an edit whose place key changes ends as its row '
        'goes', (tester) async {
      final names = {for (var i = 0; i < 200; i++) i: 'n$i'};
      // Group A holds every line; then line 3 is in B (near the top) or,
      // in the second rows, in C at the end (far below).
      GroupedRows rowsOf({required bool far}) => _Places([
        if (!far) ...[tableGroup('B', columnId: 'name'), const _Line(3)],
        tableGroup('A', columnId: 'name', count: 200),
        for (var i = 0; i < 200; i++) _Line(i + 1000),
        if (far) ...[tableGroup('C', columnId: 'name'), const _Line(3)],
      ]);
      final controller = MzTableController();
      addTearDown(controller.dispose);
      final ends = <MzCellEditEvent>[];
      var far = false;
      late StateSetter rebuild;
      await pumpTable(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            final rows = rowsOf(far: far);
            return MzTable(
              controller: controller,
              navigation: const MzTableNavigation.cells(),
              editing: MzTableEditing(
                onEdit: onCommit(
                  (edit) =>
                      names[_lineAt(rows, edit.row).id] = edit.value! as String,
                  also: ends.add,
                ),
              ),
              delegate: rows,
              columns: [
                MzColumn(
                  id: 'name',
                  width: const MzColumnWidth.fixed(120),
                  text: (i) {
                    final id = _lineAt(rows, i).id;
                    return names[id] ?? 'n$id';
                  },
                  editor: textEditor,
                ),
              ],
            );
          },
        ),
      );
      controller.cursor.value = const MzCellPosition(
        row: 1,
        rowKey: 'B/3',
        column: 'name',
        active: true,
      );
      await tester.pump();
      await tester.pump();
      await typeInEditor(tester, 'typed');
      ends.clear();
      rebuild(() => far = true);
      await tester.pump();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(editorField, findsNothing);
      expect(names[3], 'n3', reason: 'nothing written');
      // No end is reported (the user ended nothing); the app's controller
      // keeps the typed text.
      expect(ends.whereType<MzCellEditEnd>(), isEmpty);
      expect(controller.draft.text?.text, 'typed');
    });
  });

  group('rows', () {
    testWidgets('a row shows an edited item that is == to the old one', (
      tester,
    ) async {
      var rows = const [_Task(1, 'old'), _Task(2, 'b')];
      final columns = <MzColumnNode>[
        MzColumn(
          id: 'title',
          title: 'Title',
          width: const MzColumnWidth.fixed(200),
          text: (i) => rows[i].title,
        ),
      ];
      await pumpTable(
        tester,
        Host(
          builder: (context, host) => MzTable.builder(
            rowCount: rows.length,
            // The app's list: a new one is new rows (the rows stamp).
            dataVersion: rows,
            rowKey: (i) => rows[i].id,
            columns: columns,
          ),
        ),
      );
      expect(renderRow(tester, dataRow(0)).debugCellTexts['title'], 'old');
      tester
          .state<HostState>(find.byType(Host))
          .update(() => rows = const [_Task(1, 'new'), _Task(2, 'b')]);
      await tester.pump();
      expect(renderRow(tester, dataRow(0)).debugCellTexts['title'], 'new');
    });

    test('without a key index, a delegate looks no key up', () {
      final delegate = MzTableBuilderDelegate(
        rowCount: 3,
        rowKey: (i) => i + 5,
      );
      expect(delegate.indexOfRowKey(7), isNull);
      final indexed = MzTableBuilderDelegate(
        rowCount: 3,
        rowKey: (i) => i + 5,
        indexOfRowKey: (key) => (key as int) - 5,
      );
      expect(indexed.indexOfRowKey(7), 2);
    });

    for (final indexed in [false, true]) {
      testWidgets('two rows sharing a key fail in debug builds'
          '${indexed ? ' (with a key index)' : ''}', (tester) async {
        final rows = [1, 2, 2];
        final errors = <FlutterErrorDetails>[];
        final onError = FlutterError.onError;
        FlutterError.onError = errors.add;
        addTearDown(() => FlutterError.onError = onError);
        await tester.pumpWidget(
          MaterialApp(
            home: MzTable(
              delegate: MzTableBuilderDelegate(
                rowCount: rows.length,
                rowKey: (i) => rows[i],
                indexOfRowKey: indexed
                    ? (key) => rows.indexOf(key as int)
                    : null,
              ),
              columns: [
                MzColumn(
                  id: 'n',
                  title: 'N',
                  width: const MzColumnWidth.fixed(100),
                  text: (i) => '${rows[i]}',
                ),
              ],
            ),
          ),
        );
        FlutterError.onError = onError;
        expect(
          errors.map((e) => '${e.exception}'),
          contains(contains('Rows 1 and 2 of the table share the row key 2')),
        );
      });
    }

    testWidgets('a table nested in a detail area checks only its own rows', (
      tester,
    ) async {
      // The outer row 0 and the nested row 1 both have the key 1.
      MzTable table(int count) => MzTable(
        delegate: MzTableBuilderDelegate(rowCount: count, rowKey: (i) => i),
        itemExtent: 30,
        columns: [
          MzColumn(
            id: 'n',
            title: 'N',
            width: const MzColumnWidth.fixed(100),
            text: (i) => '$i',
          ),
        ],
      );
      await pumpTable(
        tester,
        MzTable(
          delegate: MzTableBuilderDelegate(rowCount: 3, rowKey: (i) => i + 1),
          rowDetails: MzRowDetails(
            expanded: const {1},
            builder: (context, index) => SizedBox(height: 120, child: table(3)),
          ),
          columns: [
            MzColumn(
              id: 'n',
              title: 'N',
              width: const MzColumnWidth.fixed(100),
              text: (i) => '$i',
            ),
          ],
        ),
      );
      expect(find.byType(MzTable), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });

    testWidgets('rows with keys of their own pass the check', (tester) async {
      await pumpTable(
        tester,
        MzTable.builder(
          rowCount: 50,
          rowKey: (i) => 'k$i',
          columns: [
            MzColumn(
              id: 'n',
              title: 'N',
              width: const MzColumnWidth.fixed(100),
              text: (i) => '$i',
            ),
          ],
        ),
      );
      expect(tester.takeException(), isNull);
    });

    // Ported from the legacy
    // test/legacy/cells/mz_merged_cells_looks_test.dart ("custom rows
    // come from the delegate between data rows"), with no grouping: the
    // delegate's custom row builds at its own height between its rows.
    testWidgets('custom rows come from the delegate between data rows', (
      tester,
    ) async {
      final entries = <Object?>['s1', const Custom('note'), 's2'];
      await pumpGrouped(
        tester,
        MzTable(
          delegate: GroupedRows(entries, keyOf: (e) => e),
          columns: [
            MzColumn(
              id: 'id',
              width: const MzColumnWidth.fixed(100),
              text: (i) => '${entries[i]}',
            ),
          ],
        ),
      );
      expect(find.text('note'), findsOneWidget);
      // The 30 high note sits between its 40 high rows, under the header.
      expect(tester.getTopLeft(find.text('note')).dy, 40 + 40);
      expect(tester.getTopLeft(dataRow(2)).dy, 40 + 40 + 30);
    });

    // The legacy test/legacy/core/mz_table_row_builder_spec_test.dart (its
    // "render through the delegate at their own height" is the case above).
    group('custom rows and row heights by kind', () {
      final entries = <Object?>['s1', const Custom('Check'), 's2', 's3'];
      final columns = <MzColumnNode>[
        for (final id in ['region', 'id'])
          MzColumn(
            id: id,
            width: const MzColumnWidth.fixed(100),
            text: (i) => '$id ${entries[i]}',
          ),
      ];

      testWidgets('the keys, select all and copy skip custom rows', (
        tester,
      ) async {
        String? clipboard;
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'Clipboard.setData') {
              clipboard = (call.arguments as Map)['text'] as String?;
            }
            return null;
          },
        );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          ),
        );
        final controller = MzTableController();
        addTearDown(controller.dispose);
        Widget table(MzTableNavigation navigation) => MzTable(
          delegate: GroupedRows(entries, keyOf: (e) => e),
          controller: controller,
          columns: columns,
          header: null,
          navigation: navigation,
          selection: const MzTableSelection.cells(),
          clipboard: const MzTableClipboard(),
        );
        await pumpGrouped(tester, table(const MzTableNavigation.rows()));
        Object? focused() => controller.cursor.value?.rowKey;
        await tester.tapAt(const Offset(60, 20));
        await tester.pump();
        expect(focused(), 's1');
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        expect(focused(), 's2');
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await tester.pump();
        expect(focused(), 's1');
        // End lands on the last row that takes the focus.
        await tester.sendKeyEvent(LogicalKeyboardKey.end);
        await tester.pump();
        expect(focused(), 's3');
        // Cell focus (a range needs it, MzRangeSelect.selectsCells): Ctrl+A
        // selects the data rows' cells and copy leaves the custom row out.
        await pumpGrouped(tester, table(const MzTableNavigation.cells()));
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
        expect(
          clipboard,
          'region s1\tid s1\nregion s2\tid s2\nregion s3\tid s3',
        );
      });

      testWidgets('itemExtentBuilder sets heights by kind and index', (
        tester,
      ) async {
        final grouped = <Object?>[
          tableGroup('East', count: 2),
          's1',
          's2',
          tableGroup('West'),
          's3',
        ];
        final delegate = GroupedRows(grouped, keyOf: (e) => e);
        await pumpGrouped(
          tester,
          MzTable(
            delegate: delegate,
            columns: [
              MzColumn(
                id: 'region',
                width: const MzColumnWidth.fixed(100),
                text: (i) => '${grouped[i]}',
              ),
            ],
            header: null,
            grouping: const MzTableGrouping(),
            itemExtentBuilder: (index) => switch (delegate.rowKindAt(index)) {
              final kind when kind.isGroup => 56,
              MzTableRowKind.row when index == 2 => 72,
              _ => null,
            },
          ),
        );
        expect(tester.getSize(groupRow('East')).height, 56);
        expect(tester.getSize(dataRow(1)).height, 40);
        expect(tester.getSize(dataRow(2)).height, 72);
        expect(tester.getTopLeft(groupRow('West')).dy, 56 + 40 + 72);
      });
    });
  });

  group('should rebuild', () {
    final items = [for (var i = 0; i < 5; i++) _Row(i)];
    late int builds;
    late List<MzColumnNode> columns;
    late List<_Row> shown;

    setUp(() {
      builds = 0;
      columns = [
        MzColumn(
          id: 'id',
          width: const MzColumnWidth.fixed(80),
          headerBuilder: (_) => const Text('ID'),
          cellBuilder: (_, cell) {
            builds++;
            return Text('id-${shown[cell.row].id}');
          },
        ),
      ];
    });

    Widget host(Object? revision, {double width = 600, List<_Row>? rows}) {
      shown = rows ?? items;
      return MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: width,
            height: 400,
            child: CustomScrollView(
              slivers: [
                MzSliverTable(
                  columns: columns,
                  delegate: _Rows(shown, revision),
                ),
              ],
            ),
          ),
        ),
      );
    }

    // Contract A5 (ruling A9-6, which deleted shouldRebuild and
    // rowRevision): every table build updates every row on screen at its
    // index, as `ListView.builder` builds its visible children, so each
    // widget cell on screen builds once again and shows what the rows hold
    // now, whatever the delegate says about itself.
    testWidgets('a rebuild builds each widget cell on screen once and shows '
        'the new items', (tester) async {
      await tester.pumpWidget(host(null));
      builds = 0;
      await tester.pumpWidget(host(null, rows: [...items]));
      expect(builds, items.length, reason: 'a new list of the same items');
      builds = 0;
      await tester.pumpWidget(
        host(null, rows: [...items]..[2] = const _Row(7)),
      );
      expect(builds, items.length);
      expect(find.text('id-7'), findsOneWidget);
      expect(find.text('id-2'), findsNothing);
    });

    testWidgets('a held data version never hides a changed row', (
      tester,
    ) async {
      await tester.pumpWidget(host(1));
      builds = 0;
      await tester.pumpWidget(host(1));
      expect(builds, items.length);
      // The same version over another item: the row shows it (the version
      // only chooses the whole-list pass, never what the rows show).
      await tester.pumpWidget(host(1, rows: [...items]..[1] = const _Row(9)));
      expect(find.text('id-9'), findsOneWidget);
      expect(find.text('id-1'), findsNothing);
    });

    // The rows' cells take the new width as the rows lay out again, without
    // a build.
    testWidgets('a new width lays the rows out at the new column widths', (
      tester,
    ) async {
      columns = [
        MzColumn(
          id: 'id',
          cellBuilder: (_, cell) {
            builds++;
            return Text('id-${shown[cell.row].id}');
          },
        ),
      ];
      await tester.pumpWidget(host(1));
      expect(tester.getSize(find.text('id-1')).width, 600);
      await tester.pumpWidget(host(1, width: 500));
      expect(tester.getSize(find.text('id-1')).width, 500);
    });

    test('default rowRuns and fitRows return null', () {
      const d = MzTableBuilderDelegate(rowCount: 1);
      expect(d.rowRuns, isNull);
      expect(d.fitRows('a'), isNull);
    });
  });
}

// --- Helpers from mz_table_delegate_key_index_cost_test.dart ---
final List<MzColumnNode> _cols = bigTableColumns();

// --- Helpers from mz_table_delegate_rename_shows_test.dart ---
class _Host extends StatefulWidget {
  const _Host({required this.versioned});
  final bool versioned;
  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  List<String> names = ['ann', 'bob', 'cy'];
  final List<String> avatars = ['A', 'A', 'A'];
  int version = 0;

  late final List<MzColumnNode> columns = [
    MzColumn(
      id: 'avatar',
      title: 'Avatar',
      width: const MzColumnWidth.fixed(60),
      cellBuilder: (context, cell) => Text(avatars[cell.row]),
    ),
    MzColumn(
      id: 'name',
      title: 'Name',
      width: const MzColumnWidth.fixed(120),
      text: (i) => names[i],
    ),
  ];

  @override
  Widget build(BuildContext context) => MaterialApp(
    home: Material(
      child: SizedBox(
        width: 300,
        height: 300,
        child: MzTable(
          delegate: MzTableBuilderDelegate(
            rowCount: names.length,
            rowKey: (i) => i,
            dataVersion: widget.versioned ? version : null,
          ),
          itemExtent: 30,
          columns: columns,
        ),
      ),
    ),
  );
}

// --- Helpers from mz_table_delegate_revision_test.dart ---
Map<int, String> _values = {};

// --- Helpers from mz_table_delegate_row_keys_collide_test.dart ---
/// A key with value equality and no `toString`: distinct keys print the
/// same.
@immutable
class _Id {
  const _Id(this.value);
  final int value;

  @override
  bool operator ==(Object other) => other is _Id && other.value == value;

  @override
  int get hashCode => value.hashCode;
}

/// Rows and the columns of their cells, selected beside each other.
MzTableSelection _selection() => MzTableSelection.rows(
  selected: MzSelectedRows.none,
  onChanged: (_) {},
  cells: const MzTableSelection.cells(range: false, columns: true),
);

// --- Helpers from mz_table_delegate_row_keys_test.dart ---
@immutable
class _Line {
  const _Line(this.id);
  final int id;

  @override
  bool operator ==(Object other) => other is _Line && other.id == id;

  @override
  int get hashCode => id;
}

/// Lines 1 and 2 in groups A and B; line 3 in B only: rows 0 A, 1 A/1,
/// 2 A/2, 3 B, 4 B/1, 5 B/2, 6 B/3.
final List<Object> _entries = [
  tableGroup('A', columnId: 'id', count: 2),
  const _Line(1),
  const _Line(2),
  tableGroup('B', columnId: 'id', count: 3),
  const _Line(1),
  const _Line(2),
  const _Line(3),
];

/// [entries] keyed by place ("group/line"); group rows by their group's
/// key.
class _Places extends GroupedRows {
  _Places(super.entries) : super(keyOf: (entry) => entry);

  String _groupOf(int index) {
    for (var i = index; i >= 0; i--) {
      if (entries[i] case final MzTableGroup group) return group.key as String;
    }
    return '';
  }

  @override
  Object? rowKey(int index) => switch (entries[index]) {
    final MzTableGroup group => group.key,
    final _Line line => '${_groupOf(index)}/${line.id}',
    _ => null,
  };
}

/// The line of row [index] of [rows].
_Line _lineAt(GroupedRows rows, int index) => rows.entries[index]! as _Line;

MzColumn _idColumn(GroupedRows rows) => MzColumn(
  id: 'id',
  width: const MzColumnWidth.fixed(80),
  text: (i) => 'line ${_lineAt(rows, i).id}',
);

/// The rows' keys that show [line] on screen, top to bottom.
List<Object?> _placesOf(WidgetTester tester, int line) => [
  for (final row in rowsOf(tester, role: MzTableRowRole.data))
    if (row.debugCellTexts['id'] == 'line $line') row.rowKey,
];

/// The row of [key] on screen.
RenderMzTableRow _rowOf(WidgetTester tester, Object key) =>
    rowsOf(tester).singleWhere((row) => row.rowKey == key);

/// The cells that show the focus: (row key, column).
List<(Object?, Object?)> _focusShown(WidgetTester tester) => [
  for (final row in rowsOf(tester, role: MzTableRowRole.data))
    if (row.cursorMarks?.cursorColumnOf(row.index, row.rowKey)
        case final column?)
      (row.rowKey, column),
];

/// The cursor's cell: column@row key.
String _at(MzTableController controller) => switch (controller.cursor.value) {
  final at? => '${at.column}@${at.rowKey}',
  null => 'none',
};

// --- Helpers from mz_table_delegate_rows_test.dart ---
/// An item equal to another by id, as entity classes often are.
@immutable
class _Task {
  const _Task(this.id, this.title);
  final int id;
  final String title;
  @override
  bool operator ==(Object other) => other is _Task && other.id == id;
  @override
  int get hashCode => id.hashCode;
}

// --- Helpers from mz_table_delegate_should_rebuild_test.dart ---
class _Row {
  const _Row(this.id);
  final int id;
}

/// The rows of [items], whose data version is [revision].
class _Rows extends MzTableDelegate {
  _Rows(this.items, this.revision);

  final List<_Row> items;
  final Object? revision;

  @override
  int get rowCount => items.length;

  @override
  Object? rowKey(int index) => items[index].id;

  @override
  int? indexOfRowKey(Object key) => items.indexWhere((r) => r.id == key);

  @override
  Object? get dataVersion => revision;
}
