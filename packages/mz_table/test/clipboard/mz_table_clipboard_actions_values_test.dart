import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';

import '../support/clipboard_harness.dart';
import '../support/table_harness.dart';

const _width = MzColumnWidth.fixed(clipColumnWidth);

/// A table of three rows over [amounts], [flags] and [names], and what it was
/// asked to paste.
class _Table {
  _Table({this.copyHeaders = false, this.pending = const {}});

  final bool copyHeaders;
  final Map<Object, Map<Object, Object?>> pending;
  final controller = MzTableController();
  final amounts = <num?>[0.45, 1234.5678, null];
  final flags = <bool?>[true, null, false];
  final names = ['a', 'b', 'c'];
  final pastes = <MzCellPaste>[];

  Widget build() => MzTable.builder(
    controller: controller,
    rowCount: 3,
    rowKey: (r) => r,
    itemExtent: 30,
    columns: [
      MzColumn(
        id: 'amount',
        title: 'Amount',
        width: _width,
        type: MzColumnType.number(value: (r) => amounts[r], decimals: 1),
      ),
      MzColumn(
        id: 'flag',
        width: _width,
        type: MzColumnType.boolean(value: (r) => flags[r]),
      ),
      MzColumn(id: 'name', width: _width, text: (r) => names[r]),
    ],
    navigation: const MzTableNavigation.cells(),
    selection: const MzTableSelection.cells(),
    editing: MzTableEditing(pending: pending),
    clipboard: MzTableClipboard(copyHeaders: copyHeaders, onPaste: pastes.add),
  );

  Future<void> select(WidgetTester tester, MzCellRange range) async {
    controller.range.setRange(range);
    controller.cursor.focusCell(range.anchorRow, range.anchorColumn);
    await tester.pump();
  }

  /// The cells of the last paste, as (value, column id, kind).
  List<List<(Object?, Object?, MzCellEditorKind?)?>> get cells => [
    for (final (line, texts) in pastes.last.values.indexed)
      [
        for (var i = 0; i < texts.length; i++)
          switch (pastes.last.sourceAt!(line, i)) {
            final cell? => (cell.value, cell.columnId, cell.kind),
            null => null,
          },
      ],
  ];
}

void main() {
  late TestClipboard clip;

  _Table table({
    bool copyHeaders = false,
    Map<Object, Map<Object, Object?>> pending = const {},
  }) {
    final table = _Table(copyHeaders: copyHeaders, pending: pending);
    addTearDown(table.controller.dispose);
    return table;
  }

  Future<void> pump(WidgetTester tester, List<_Table> tables) async {
    clip = TestClipboard()..install(tester);
    await pumpApp(
      tester,
      Column(children: [for (final t in tables) Expanded(child: t.build())]),
    );
  }

  Future<void> tapCell(WidgetTester tester, int table) async {
    await tester.tapAt(
      tester.getTopLeft(find.byType(MzTable).at(table)) + const Offset(50, 70),
    );
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('a paste gives the values behind the copied text', (
    tester,
  ) async {
    final t = table();
    await pump(tester, [t]);
    await tapCell(tester, 0);
    await t.select(tester, const MzCellRange(0, 'amount', 2, 'name'));
    await command(tester, LogicalKeyboardKey.keyC);
    expect(clip.text, '0.5\t\u2713\ta\n1234.6\t\tb\n\t\tc');
    await command(tester, LogicalKeyboardKey.keyV);
    expect(t.cells, [
      [
        (0.45, 'amount', MzCellEditorKind.number),
        (true, 'flag', MzCellEditorKind.checkbox),
        ('a', 'name', null),
      ],
      [
        (1234.5678, 'amount', MzCellEditorKind.number),
        (null, 'flag', MzCellEditorKind.checkbox),
        ('b', 'name', null),
      ],
      [
        (null, 'amount', MzCellEditorKind.number),
        (false, 'flag', MzCellEditorKind.checkbox),
        ('c', 'name', null),
      ],
    ]);
  });

  testWidgets('one copied value stands behind every cell it fills', (
    tester,
  ) async {
    final t = table();
    await pump(tester, [t]);
    await tapCell(tester, 0);
    await t.select(tester, const MzCellRange(0, 'amount', 0, 'amount'));
    await command(tester, LogicalKeyboardKey.keyC);
    await t.select(tester, const MzCellRange(0, 'amount', 2, 'flag'));
    await command(tester, LogicalKeyboardKey.keyV);
    expect(t.pastes.single.values, hasLength(3));
    expect(t.cells.expand((line) => line).toSet(), {
      (0.45, 'amount', MzCellEditorKind.number),
    });
  });

  testWidgets('the values are those of the moment of the copy', (tester) async {
    final t = table();
    await pump(tester, [t]);
    await tapCell(tester, 0);
    await t.select(tester, const MzCellRange(0, 'amount', 0, 'amount'));
    await command(tester, LogicalKeyboardKey.keyC);
    t.amounts[0] = 9;
    await command(tester, LogicalKeyboardKey.keyV);
    expect(t.cells.single.single?.$1, 0.45);
  });

  testWidgets('a staged value is copied, as it is shown', (tester) async {
    final t = table(
      pending: {
        0: {'amount': 7.25},
      },
    );
    await pump(tester, [t]);
    await tapCell(tester, 0);
    await t.select(tester, const MzCellRange(0, 'amount', 0, 'amount'));
    await command(tester, LogicalKeyboardKey.keyC);
    await command(tester, LogicalKeyboardKey.keyV);
    expect(t.cells.single.single?.$1, 7.25);
  });

  testWidgets('copied titles have no value', (tester) async {
    final t = table(copyHeaders: true);
    await pump(tester, [t]);
    await tapCell(tester, 0);
    await t.select(tester, const MzCellRange(0, 'amount', 0, 'amount'));
    await command(tester, LogicalKeyboardKey.keyC);
    await command(tester, LogicalKeyboardKey.keyV);
    expect(t.pastes.single.values, [
      ['Amount'],
      ['0.5'],
    ]);
    expect(t.cells, [
      [null],
      [(0.45, 'amount', MzCellEditorKind.number)],
    ]);
  });

  testWidgets('another table gets the values, without their column', (
    tester,
  ) async {
    final (from, to) = (table(), table());
    await pump(tester, [from, to]);
    await tapCell(tester, 0);
    await from.select(tester, const MzCellRange(1, 'amount', 1, 'amount'));
    await command(tester, LogicalKeyboardKey.keyC);
    await tapCell(tester, 1);
    await command(tester, LogicalKeyboardKey.keyV);
    expect(from.pastes, isEmpty);
    expect(to.cells.single.single, (1234.5678, null, MzCellEditorKind.number));
  });

  testWidgets('text from elsewhere has no values', (tester) async {
    final t = table();
    await pump(tester, [t]);
    await tapCell(tester, 0);
    await t.select(tester, const MzCellRange(0, 'amount', 0, 'amount'));
    await command(tester, LogicalKeyboardKey.keyC);
    clip.text = '0.6';
    await command(tester, LogicalKeyboardKey.keyV);
    expect(t.pastes.last.sourceAt, isNull);
    // The copy is over: its text coming back is another copy.
    clip.text = '0.5';
    await command(tester, LogicalKeyboardKey.keyV);
    expect(t.pastes.last.sourceAt, isNull);
  });

  testWidgets('line ends the platform changed are still the copied text', (
    tester,
  ) async {
    final t = table();
    await pump(tester, [t]);
    await tapCell(tester, 0);
    await t.select(tester, const MzCellRange(0, 'amount', 1, 'amount'));
    await command(tester, LogicalKeyboardKey.keyC);
    clip.text = clip.text!.replaceAll('\n', '\r\n');
    await command(tester, LogicalKeyboardKey.keyV);
    expect([for (final line in t.cells) line.single?.$1], [0.45, 1234.5678]);
  });

  testWidgets('a copy the clipboard refused keeps the last one', (
    tester,
  ) async {
    final t = table();
    await pump(tester, [t]);
    await tapCell(tester, 0);
    await t.select(tester, const MzCellRange(0, 'amount', 0, 'amount'));
    await command(tester, LogicalKeyboardKey.keyC);
    final text = clip.text;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => call.method == 'Clipboard.getData'
          ? {'text': text}
          : throw PlatformException(code: 'denied'),
    );
    await t.select(tester, const MzCellRange(1, 'amount', 1, 'amount'));
    await command(tester, LogicalKeyboardKey.keyC);
    await command(tester, LogicalKeyboardKey.keyV);
    expect(t.cells.single.single?.$1, 0.45);
  });
}
