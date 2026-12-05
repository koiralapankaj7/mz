// MzTableFiltering on the table: a filter row pinned under the header
// whose boxes report MzColumnFilterInput (debounced text), the inputs the
// app gives back, the header's filtered state, an inputBuilder, the none
// kind, the column's own kind, a row that scrolls sideways with the
// others, a column's data text style kept out of its filter box, the
// events and their applyTo, and the announcement of the rows a filter
// leaves. The table never filters its rows.
//
// Ported from the legacy test/legacy/filtering/mz_table_filtering_test.dart,
// test/legacy/filtering/mz_table_filtering_events_test.dart,
// test/legacy/filtering/mz_table_filtering_kind_test.dart and
// test/legacy/filtering/mz_table_filtering_announce_test.dart. Contract
// changes, each from its clause:
//  * D7: the boxes are found as `EditableText`; the Material field, the
//    set and boolean boxes and the column menu's filter box and "Clear
//    filter" are Material slots and the column menu (stage 7).
//  * Blueprint 2.19 (R11): the typed text is the controller's draft
//    (`MzTableController.filterDraft`), so a filter row made again (a new
//    table over the same controller) shows the same `TextEditingController`
//    (legacy's was a new one with the text handed over).
//  * Blueprint 2.2 (no row type, no `<T>`): columns read rows by index.
//  * The header's filtered state is its label style and filter marker
//    (`MzHeaderCellState.filtered`); legacy's `partsBuilder` is stage 7's
//    header slots.
//  * `isRowFocusNode` has no counterpart (the table's node is the app's
//    `focusNode`); the focus moves between the box and the rows as
//    legacy's did.

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/filtering/mz_typed_filter_box.dart'
    show kMzFilterTypingDelay;
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/rows/raw_mz_table_row.dart';

import '../support/table_harness.dart';

Finder _box(int i) => find.byType(EditableText).at(i);

Finder _filterRow() => find.byWidgetPredicate(
  (w) => w is RawMzTableRow && w.role == MzTableRowRole.filter,
);

void main() {
  late List<MzColumnFilterInput> reports;
  setUp(() => reports = []);

  Widget table({
    bool filterRow = true,
    Map<Object, MzColumnFilterInput> inputs = const {},
    MzFilterInputKind Function(MzColumn column)? inputFor,
    MzColumnFilterFieldBuilder? inputBuilder,
    List<Person> rows = people,
    List<MzColumnNode>? columns,
    double? height,
    MzTableController? controller,
    FocusNode? focusNode,
    MzTableSelection? selection,
  }) => MzTable.builder(
    rowCount: rows.length,
    rowKey: (i) => rows[i].id,
    controller: controller,
    focusNode: focusNode,
    navigation: focusNode == null ? null : const MzTableNavigation.cells(),
    selection: selection,
    columns: columns ?? personColumns(rows: rows),
    filtering: MzTableFiltering(
      onChanged: (change) => reports.add(change.input),
      filterRow: filterRow,
      inputs: inputs,
      inputFor: inputFor,
      valuesFor: (column) => {for (final p in people) p.city}.toList(),
      inputBuilder: inputBuilder,
      height: height,
    ),
  );

  testWidgets('a column text style stays out of the filter row', (
    tester,
  ) async {
    const red = Color(0xffff0000);
    await pumpTable(
      tester,
      table(
        rows: const [Person(1, 'Ann', 'Oslo', 31)],
        columns: [
          MzColumn(
            id: 'name',
            title: 'Name',
            width: const MzColumnWidth.fixed(120),
            cellStyle: MzCellStyle.from(textStyle: const TextStyle(color: red)),
            text: (i) => 'Ann',
          ),
        ],
      ),
    );
    expect(find.byType(EditableText), findsOneWidget);
    // The box's text style is the filter row's, not the column's cells'.
    final style = DefaultTextStyle.of(tester.element(find.byType(EditableText)))
        .style;
    expect(style.color, isNot(red));
  });

  testWidgets('the filter row sits under the header and above the rows', (
    tester,
  ) async {
    await pumpTable(tester, table());
    expect(find.byType(EditableText), findsNWidgets(3));
    final header = tester.getRect(headerRow());
    final field = tester.getRect(_box(0));
    final firstRow = tester.getRect(dataRow(0));
    expect(field.top, greaterThanOrEqualTo(header.bottom));
    expect(firstRow.top, greaterThanOrEqualTo(field.bottom));

    // Off: no row, the header stays.
    await pumpTable(tester, table(filterRow: false));
    expect(find.byType(EditableText), findsNothing);
    expect(headerRow(), findsOneWidget);
  });

  testWidgets('a typed box reports once typing stops; the rows stay', (
    tester,
  ) async {
    await pumpTable(tester, table());
    await tester.enterText(_box(0), 'An');
    await tester.pump(const Duration(milliseconds: 100));
    expect(reports, isEmpty);
    await tester.pump(kMzFilterTypingDelay);
    expect(reports, [const MzColumnFilterInput(columnId: 'name', text: 'An')]);
    // The table shows what it is given.
    for (var i = 0; i < people.length; i++) {
      expect(dataRow(i), findsOneWidget);
    }

    // Enter reports at once; emptied text reports an empty input.
    await tester.enterText(_box(0), '');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(reports.last.isEmpty, isTrue);
    await tester.pump(kMzFilterTypingDelay);
    expect(reports, hasLength(2));
  });

  testWidgets('Enter reports and keeps the focus in the box', (tester) async {
    await pumpTable(tester, table());
    await tester.enterText(_box(1), 'Os');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(reports, [const MzColumnFilterInput(columnId: 'city', text: 'Os')]);
    expect(
      tester.widget<EditableText>(_box(1)).focusNode.hasPrimaryFocus,
      isTrue,
    );
  });

  testWidgets('the boxes show the inputs the app gives back', (tester) async {
    await pumpTable(
      tester,
      table(
        inputs: const {
          'city': MzColumnFilterInput(columnId: 'city', text: 'Os'),
        },
      ),
    );
    String text(int i) => tester.widget<EditableText>(_box(i)).controller.text;
    expect(text(1), 'Os');
    // Cleared elsewhere: the box follows.
    await pumpTable(tester, table());
    expect(text(1), '');
    expect(reports, isEmpty);
  });

  testWidgets('inputs the app gives are never reported', (tester) async {
    await pumpTable(
      tester,
      table(
        inputs: const {
          'name': MzColumnFilterInput(columnId: 'name', text: 'Bo'),
        },
      ),
    );
    await tester.pump(kMzFilterTypingDelay);
    await pumpTable(tester, table());
    await tester.pump(kMzFilterTypingDelay);
    expect(reports, isEmpty);
  });

  // Audit 8, L8-4 (ruling R2): the app's new input wins over keys typed
  // within the wait, as setting `TextEditingController.text` from code
  // wins over a `TextField`'s typing (the column menu's "Clear filter"
  // within the wait is no longer undone). This case asserted the opposite
  // (the typed keys stayed and were reported over the app's input).
  testWidgets("the app's new input wins over text typed within the wait", (
    tester,
  ) async {
    await pumpTable(tester, table());
    await tester.enterText(_box(1), 'Ro');
    await tester.pump(const Duration(milliseconds: 100));
    await pumpTable(
      tester,
      table(
        inputs: const {
          'city': MzColumnFilterInput(columnId: 'city', text: 'Os'),
        },
      ),
    );
    expect(tester.widget<EditableText>(_box(1)).controller.text, 'Os');
    await tester.pump(kMzFilterTypingDelay);
    expect(reports, isEmpty, reason: 'the keys gave way to the app');
  });

  testWidgets('text typed after a report stays when the app gives the '
      'reported text back', (tester) async {
    await pumpTable(tester, table());
    await tester.enterText(_box(1), 'Os');
    await tester.pump(kMzFilterTypingDelay);
    expect(reports, [const MzColumnFilterInput(columnId: 'city', text: 'Os')]);
    await tester.enterText(_box(1), 'Osl');
    await tester.pump(const Duration(milliseconds: 100));
    // The app gives back what the box reported, as the user types on.
    await pumpTable(
      tester,
      table(
        inputs: const {
          'city': MzColumnFilterInput(columnId: 'city', text: 'Os'),
        },
      ),
    );
    expect(tester.widget<EditableText>(_box(1)).controller.text, 'Osl');
    await tester.pump(kMzFilterTypingDelay);
    expect(
      reports.last,
      const MzColumnFilterInput(columnId: 'city', text: 'Osl'),
    );
  });

  testWidgets('a filtered column shows as filtered in the header', (
    tester,
  ) async {
    const filtered = TextStyle(color: Color(0xff00ff00));
    await pumpTable(
      tester,
      table(
        inputs: const {
          'city': MzColumnFilterInput(columnId: 'city', text: 'Os'),
          'age': MzColumnFilterInput(columnId: 'age'),
        },
      ),
      theme: const MzTableThemeData(
        dataRowHeight: 30,
        headerCellTheme: MzTableHeaderCellThemeData(
          labelStyle: MzHeaderLabelStyle(filtered: filtered),
        ),
      ),
    );
    // Only City's label is filtered (an empty input filters nothing): it
    // takes the filtered style, with the filter marker.
    final labels = {
      for (final text in tester.widgetList<Text>(
        find.descendant(of: headerRow(), matching: find.byType(Text)),
      ))
        text.data: text.style?.color,
    };
    expect(labels, {'City': filtered.color});
  });

  testWidgets('inputBuilder replaces the boxes and gets each field', (
    tester,
  ) async {
    final seen = <Object, MzFilterInputKind>{};
    await pumpTable(
      tester,
      table(
        inputFor: (column) => column.id == 'age'
            ? MzFilterInputKind.number
            : MzFilterInputKind.text,
        inputBuilder: (context, field) {
          seen[field.column.id] = field.kind;
          return GestureDetector(
            onTap: () => field.onChanged(
              MzColumnFilterInput(columnId: field.column.id, min: 30),
            ),
            child: Text('f ${field.column.id}'),
          );
        },
      ),
    );
    expect(seen, {
      'name': MzFilterInputKind.text,
      'city': MzFilterInputKind.text,
      'age': MzFilterInputKind.number,
    });
    await tester.tap(find.text('f age'));
    expect(reports.single, const MzColumnFilterInput(columnId: 'age', min: 30));
  });

  testWidgets('the none kind has no box, and the set and boolean kinds '
      'none without Material', (tester) async {
    await pumpTable(
      tester,
      table(
        inputFor: (column) => switch (column.id) {
          'name' => MzFilterInputKind.none,
          'city' => MzFilterInputKind.set,
          _ => MzFilterInputKind.boolean,
        },
      ),
    );
    expect(_filterRow(), findsOneWidget);
    expect(find.byType(EditableText), findsNothing);
  });

  testWidgets('height sets the filter row height', (tester) async {
    await pumpTable(tester, table(height: 52));
    expect(tester.getSize(_filterRow()).height, 52);
  });

  testWidgets('the filter row scrolls sideways with the rows', (tester) async {
    final wide = [
      for (var i = 0; i < 10; i++)
        personColumn('c$i', width: const MzColumnWidth.fixed(150)),
    ];
    await pumpTable(tester, table(columns: wide), size: const Size(400, 300));
    final before = tester.getTopLeft(_box(0)).dx;
    final header = headerLeft(tester, 'C0');
    await tester.drag(dataRow(0), const Offset(-200, 0));
    await tester.pumpAndSettle();
    final moved = header - headerLeft(tester, 'C0');
    expect(moved, greaterThan(0));
    expect(before - tester.getTopLeft(_box(0)).dx, moved);
  });

  testWidgets('the text that waits on the delay is reported once, when the '
      'delay ends', (tester) async {
    final controller = MzTableController();
    addTearDown(controller.dispose);
    await pumpTable(tester, table(controller: controller));
    await tester.enterText(_box(0), 'An');
    await tester.pump(const Duration(milliseconds: 100));
    expect(reports, isEmpty);
    await tester.pump(kMzFilterTypingDelay);
    expect(reports, [const MzColumnFilterInput(columnId: 'name', text: 'An')]);
    await tester.pump(kMzFilterTypingDelay);
    expect(reports, hasLength(1));
  });

  testWidgets('a filter row made again keeps the focus and unsent text', (
    tester,
  ) async {
    // A new table over the same controller, in the build that drops the
    // old one: the same column's box shows the draft and keeps the focus.
    final controller = MzTableController();
    addTearDown(controller.dispose);
    Widget keyed(int n) => KeyedSubtree(
      key: ValueKey(n),
      child: table(controller: controller),
    );
    await pumpTable(tester, keyed(0));
    await tester.tap(_box(1));
    await tester.pump();
    await tester.enterText(_box(1), 'Os');
    await tester.pump(const Duration(milliseconds: 100));
    final before = tester.widget<EditableText>(_box(1)).controller;
    await pumpTable(tester, keyed(1));
    final field = tester.widget<EditableText>(_box(1));
    // R11: the draft is the controller's, so the text is the same one.
    expect(field.controller, same(before));
    expect(field.controller, same(controller.filterDraft('city')));
    expect(field.controller.text, 'Os');
    expect(field.focusNode.hasPrimaryFocus, isTrue);
    await tester.pump(kMzFilterTypingDelay);
    expect(reports, [const MzColumnFilterInput(columnId: 'city', text: 'Os')]);
  });

  testWidgets('the filter row keeps its state when another setting wraps '
      'the rows', (tester) async {
    await pumpTable(tester, table());
    await tester.tap(_box(1));
    await tester.pump();
    await tester.enterText(_box(1), 'Os');
    await tester.pump(const Duration(milliseconds: 100));
    final before = tester.state(find.byType(EditableText).at(1));
    // Range selection builds the rows' list differently: the header slot
    // and its filter row stay, their boxes' state with them.
    await pumpTable(tester, table(selection: const MzTableSelection.cells()));
    expect(tester.state(find.byType(EditableText).at(1)), same(before));
    final field = tester.widget<EditableText>(_box(1));
    expect(field.controller.text, 'Os');
    expect(field.focusNode.hasFocus, isTrue);
    await tester.pump(kMzFilterTypingDelay);
    expect(reports, [const MzColumnFilterInput(columnId: 'city', text: 'Os')]);
  });

  testWidgets('the focus moves between a box and the rows', (tester) async {
    final keys = FocusNode();
    addTearDown(keys.dispose);
    await pumpTable(tester, table(focusNode: keys));
    await tester.tap(_box(0));
    await tester.pump();
    final field = FocusManager.instance.primaryFocus!;
    expect(
      field.context?.findAncestorWidgetOfExactType<EditableText>(),
      isNotNull,
    );
    // The table's focus node takes the focus from the box to the rows,
    // and so does a click on a row.
    keys.requestFocus();
    await tester.pump();
    expect(FocusManager.instance.primaryFocus, same(keys));
    await tester.tap(_box(0));
    await tester.pump();
    expect(FocusManager.instance.primaryFocus, same(field));
    // A cell of the first row.
    await tester.tapAt(tester.getTopLeft(dataRow(0)) + const Offset(50, 15));
    await tester.pump();
    expect(FocusManager.instance.primaryFocus, same(keys));
  });

  testWidgets('Down in a box goes to its first row, Up on the first row '
      'back to the box', (tester) async {
    final keys = FocusNode();
    addTearDown(keys.dispose);
    final controller = MzTableController();
    addTearDown(controller.dispose);
    await pumpTable(tester, table(focusNode: keys, controller: controller));
    await tester.tap(_box(1));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus, same(keys));
    expect(controller.cursor.value?.row, 0);
    expect(controller.cursor.value?.column, 'city');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(
      tester.widget<EditableText>(_box(1)).focusNode.hasPrimaryFocus,
      isTrue,
    );
  });

  testWidgets('Up in a box goes to its header cell', (tester) async {
    final keys = FocusNode();
    addTearDown(keys.dispose);
    final controller = MzTableController();
    addTearDown(controller.dispose);
    await pumpTable(tester, table(focusNode: keys, controller: controller));
    await tester.tap(_box(1));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus, same(keys));
    expect(
      controller.cursor.value,
      const MzCellPosition.header(column: 'city', byKeyboard: true),
    );
  });

  test('MzColumnFilterInput compares by value', () {
    expect(
      const MzColumnFilterInput(columnId: 'a', values: {1, 2}),
      const MzColumnFilterInput(columnId: 'a', values: {2, 1}),
    );
    expect(const MzColumnFilterInput(columnId: 'a').isEmpty, isTrue);
    expect(const MzColumnFilterInput(columnId: 'a', text: '').isEmpty, isTrue);
    expect(const MzColumnFilterInput(columnId: 'a', min: 1).isEmpty, isFalse);
  });

  test('applyTo replaces one column and keeps the others', () {
    const name = MzColumnFilterInput(columnId: 'name', text: 'A');
    const city = MzColumnFilterInput(columnId: 'city', text: 'O');
    const next = MzColumnFilterInput(columnId: 'name', text: 'B');
    final inputs = {'name': name, 'city': city};
    expect(const MzFilterChange(next).applyTo(inputs), {
      'city': city,
      'name': next,
    });
    // Pure: the app's map is untouched.
    expect(inputs['name'], name);
    // An empty input removes the column.
    expect(
      const MzFilterChange(MzColumnFilterInput(columnId: 'city'))
          .applyTo({'city': city}),
      isEmpty,
    );
  });

  group("a column's own filter kind", () {
    Future<Map<Object, MzFilterInputKind>> kinds(
      WidgetTester tester, {
      MzFilterInputKind Function(MzColumn column)? inputFor,
    }) async {
      final kinds = <Object, MzFilterInputKind>{};
      await pumpTable(
        tester,
        MzTable.builder(
          rowCount: 3,
          columns: [
            MzColumn(
              id: 'n',
              title: 'N',
              text: (i) => '$i',
              value: (i) => i,
              filterKind: MzFilterInputKind.number,
            ),
            MzColumn(
              id: 'b',
              title: 'B',
              type: MzColumnType.boolean(value: (i) => i.isEven),
            ),
            MzColumn(
              id: 'd',
              title: 'D',
              type: MzColumnType.date(value: (i) => DateTime(2026)),
            ),
            MzColumn(id: 't', title: 'T', text: (i) => '$i'),
          ],
          filtering: MzTableFiltering(
            onChanged: (_) {},
            inputFor: inputFor,
            inputBuilder: (context, field) {
              kinds[field.column.id] = field.kind;
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      await tester.pump();
      return kinds;
    }

    testWidgets("a column's filter kind picks its box", (tester) async {
      final found = await kinds(tester);
      expect(found['n'], MzFilterInputKind.number);
      expect(found['b'], MzFilterInputKind.boolean);
      expect(found['d'], MzFilterInputKind.date);
      expect(found['t'], MzFilterInputKind.text);
    });

    testWidgets("the table's inputFor wins over the column's", (tester) async {
      final found = await kinds(tester, inputFor: (_) => MzFilterInputKind.set);
      expect(found.values.toSet(), {MzFilterInputKind.set});
    });
  });

  testWidgets('a filter that changes the row count announces it', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    var text = '';
    await pumpTable(
      tester,
      StatefulBuilder(
        builder: (context, setState) {
          final rows = [
            for (final p in people)
              if (p.city.toLowerCase().contains(text)) p,
          ];
          return MzTable.builder(
            rowCount: rows.length,
            rowKey: (i) => rows[i].id,
            columns: personColumns(rows: rows),
            filtering: MzTableFiltering(
              onChanged: (change) =>
                  setState(() => text = change.input.text ?? ''),
            ),
          );
        },
      ),
    );
    tester.takeAnnouncements();
    // The City box.
    await tester.enterText(_box(1), 'oslo');
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(dataRow(2), findsNothing);
    final said = [for (final a in tester.takeAnnouncements()) a.message];
    semantics.dispose();
    expect(said, ['Table, 2 rows, 3 columns']);
  });

  // Audit 8, L8-5: the announcement follows a box's report, not any change
  // of the rows while a box has the focus (a live feed).
  testWidgets('rows that change with no filter typed announce nothing', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    var count = people.length;
    late StateSetter update;
    await pumpTable(
      tester,
      StatefulBuilder(
        builder: (context, setState) {
          update = setState;
          return MzTable.builder(
            rowCount: count,
            rowKey: (i) => people[i].id,
            columns: personColumns(),
            filtering: MzTableFiltering(onChanged: (_) {}),
          );
        },
      ),
    );
    await tester.showKeyboard(_box(1));
    await tester.pump();
    tester.takeAnnouncements();
    update(() => count = 2);
    await tester.pump();
    final said = [for (final a in tester.takeAnnouncements()) a.message];
    semantics.dispose();
    expect(said, isEmpty);
  });

  testWidgets('a row-number column and the checkbox column have no box', (
    tester,
  ) async {
    await pumpTable(
      tester,
      MzTable.builder(
        rowCount: 3,
        rowKey: (i) => i,
        columns: [MzColumn.rowNumber(), ...personColumns()],
        selection: MzTableSelection.rows(
          selected: MzSelectedRows.none,
          onChanged: (_) {},
          checkboxColumn: const MzCheckboxColumn(),
        ),
        filtering: MzTableFiltering(onChanged: (_) {}),
      ),
    );
    expect(find.byType(EditableText), findsNWidgets(3));
  });

  group('regressions & coverage', () {
    test('MzTableFiltering.kindOf excludes handle column and diagnostics '
        'report fields', () {
      final f = MzTableFiltering(
        filterRow: false,
        inputs: const {'a': MzColumnFilterInput(columnId: 'a', text: 'x')},
        invalid: const {'a'},
        onChanged: (_) {},
        inputFor: (_) => MzFilterInputKind.text,
        valuesFor: (_) => null,
        countsFor: (_) => null,
        inputBuilder: (_, _) => null,
        height: 44,
      );
      expect(
        f.kindOf(const MzColumn(id: MzRowReordering.handleColumnId)),
        MzFilterInputKind.none,
      );
      final desc = f.toString();
      expect(desc, contains('filterRow: false'));
      expect(desc, contains('invalid: [a]'));
      expect(desc, contains('height: 44.0'));
      expect(desc, contains('has onChanged'));
      expect(desc, contains('has inputFor'));
      expect(desc, contains('has valuesFor'));
      expect(desc, contains('has countsFor'));
      expect(desc, contains('has inputBuilder'));
    });

    test(
      'MzFilterChange and MzColumnFilterInput equality, hashCode, toString',
      () {
        const a = MzColumnFilterInput(
          columnId: 'c',
          text: 'hi',
          values: {1, 2},
          min: 0,
          max: 10,
        );
        const b = MzColumnFilterInput(
          columnId: 'c',
          text: 'hi',
          values: {2, 1},
          min: 0,
          max: 10,
        );
        expect(a, b);
        expect(a.hashCode, b.hashCode);
        expect(a.toString(), contains('text: hi'));
        expect(a.toString(), contains('min: 0'));
        expect(a.toString(), contains('max: 10'));
        const c1 = MzFilterChange(a);
        const c2 = MzFilterChange(b);
        expect(c1, c2);
        expect(c1.hashCode, c2.hashCode);
        expect(c1.toString(), contains('MzFilterChange('));
      },
    );
  });
}
