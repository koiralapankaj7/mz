// Leaks: what a table stops showing (data, columns, a theme, the whole
// table) is freed while the table is still up, and everything it made is
// disposed (the legacy test/legacy/core/mz_table_leak_test.dart; its
// selection column case waits for stage 2, the controller and context
// menu cases for stage 3, the column menu for stage 7). In the editor
// case the draft is the controller's (lead ruling 1 on st4e): cancelled,
// it is cleared and the editor freed.

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';

import '../support/edit_harness.dart';
import '../support/leak_probes.dart';
import '../support/table_harness.dart';

class _Item {
  _Item(this.id, this.name);
  final int id;
  String name;
}

List<_Item> _items(int from, int count) => [
  for (var i = from; i < from + count; i++) _Item(i, 'n$i'),
];

List<MzColumnNode> _columns(List<_Item> items, {String prefix = ''}) => [
  MzColumn(
    id: '${prefix}id',
    title: '${prefix}Id',
    width: const MzColumnWidth.fixed(80),
    text: (i) => '${items[i].id}',
  ),
  MzColumn(
    id: '${prefix}name',
    title: '${prefix}Name',
    width: const MzColumnWidth.fixed(150),
    text: (i) => items[i].name,
    value: (i) => items[i].name,
    editor: textEditor,
  ),
];

Widget _app(Widget table, {ThemeData? theme}) => MaterialApp(
  theme: theme,
  home: Material(
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 400, height: 300, child: table),
    ),
  ),
);

Widget _table({
  required List<_Item> items,
  List<MzColumnNode>? columns,
  MzTableThemeData? style,
  MzTableController? controller,
  FocusNode? focusNode,
}) => MzTableTheme.merge(
  data: style ?? const MzTableThemeData(),
  child: MzTable.builder(
    rowCount: items.length,
    rowKey: (i) => items[i].id,
    columns: columns ?? _columns(items),
    controller: controller,
    focusNode: focusNode,
    editing: const MzTableEditing(),
  ),
);

void main() {
  enableLeakTracking();

  testWidgets('new data frees the old items and their rows', (tester) async {
    var items = _items(0, 40);
    final old = weakAll(items);
    await tester.pumpWidget(_app(_table(items: items)));
    final rows = weakTree(tester);

    items = _items(100, 40);
    await tester.pumpWidget(_app(_table(items: items)));
    expect(renderRow(tester, dataRow(0)).debugCellTexts['id'], '100');
    await expectFreed(tester, old);
    await expectUnmountedFreed(tester, rows);
    await expectAllFreed(tester, rows);
  });

  testWidgets('new columns free the old ones', (tester) async {
    final items = _items(0, 20);
    var columns = _columns(items);
    final old = weakAll(columns);
    await tester.pumpWidget(_app(_table(items: items, columns: columns)));
    final cells = weakTree(tester);

    columns = _columns(items, prefix: 'b');
    await tester.pumpWidget(_app(_table(items: items, columns: columns)));
    expect(renderRow(tester, headerRow()).debugCellTexts['bname'], 'bName');
    await expectFreed(tester, old);
    await expectUnmountedFreed(tester, cells);
    await expectAllFreed(tester, cells);
  });

  testWidgets('a new theme frees the old one', (tester) async {
    final items = _items(0, 20);
    var style = MzTableThemeData(
      dataRowHeight: 30,
      rowTextStyle: WidgetStatePropertyAll(
        TextStyle(color: Colors.amber.shade900),
      ),
    );
    // Not the app's ThemeData: AnimatedTheme keeps the theme it animated
    // from.
    final old = [WeakReference<Object>(style)];
    await tester.pumpWidget(
      _app(
        _table(items: items, style: style),
        theme: ThemeData.light(),
      ),
    );
    final light = weakTree(tester);

    style = MzTableThemeData(
      dataRowHeight: 34,
      rowTextStyle: WidgetStatePropertyAll(
        TextStyle(color: Colors.blue.shade900),
      ),
    );
    await tester.pumpWidget(
      _app(
        _table(items: items, style: style),
        theme: ThemeData.dark(),
      ),
    );
    await tester.pumpAndSettle();
    await expectFreed(tester, old);
    await expectUnmountedFreed(tester, light);
    await expectAllFreed(tester, light);
  });

  testWidgets('unmounting frees everything; mounting again leaks nothing', (
    tester,
  ) async {
    final items = _items(0, 40);
    final mounts = <WeakReference<Object>>[];
    for (var i = 0; i < 3; i++) {
      await tester.pumpWidget(_app(_table(items: items)));
      mounts.addAll(weakTree(tester));
      await tester.pumpWidget(_app(const SizedBox()));
      await expectUnmountedFreed(tester, mounts);
    }
    await expectAllFreed(tester, mounts);
  });

  testWidgets('a cancelled edit frees its editor', (tester) async {
    final items = _items(0, 20);
    final controller = MzTableController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_app(_table(items: items, controller: controller)));
    controller.cursor.value = MzCellPosition(
      row: 2,
      rowKey: items[2].id,
      column: 'name',
      active: true,
    );
    await tester.pump();
    await tester.pump();
    expect(editorField, findsOneWidget);
    await tester.enterText(editorField, 'typed');
    final editing = weakTree(tester);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(editorField, findsNothing);
    expect(items[2].name, 'n2');
    expect(controller.draft.value, isNull);
    await expectUnmountedFreed(tester, editing);
    await expectAllFreed(tester, editing);
  });

  testWidgets('switching to an external focusNode disposes the internal one', (
    tester,
  ) async {
    final items = _items(0, 10);
    await tester.pumpWidget(_app(_table(items: items)));
    final external = FocusNode(debugLabel: 'external');
    addTearDown(external.dispose);
    await tester.pumpWidget(_app(_table(items: items, focusNode: external)));
    await tester.pumpWidget(_app(_table(items: items)));
    await tester.pumpWidget(_app(const SizedBox()));
  });
}
