// The keys' end to end harness (navigation/mz_table_keys.dart and its
// role parts: the clipboard, the menu anchor): a table of 20 rows of three
// 100 px columns with cell navigation, cell and column selection and the
// clipboard, over the test's platform clipboard ([KeysClip]); the cursor,
// range and clipboard reports it collects; and the taps and keys the tests
// send.

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';

import 'package:mz_table/src/rendering/render_mz_table_row.dart';

import 'table_harness.dart';

/// The platform clipboard of the test.
class KeysClip {
  String? text;
  int sets = 0;

  void install(WidgetTester tester) {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        switch (call.method) {
          case 'Clipboard.setData':
            sets++;
            text = (call.arguments as Map)['text'] as String?;
          case 'Clipboard.getData':
            return text == null ? null : {'text': text};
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
  }
}

/// Columns a, b and c, 100 wide, showing `<id><row>`.
final keysColumns = <MzColumnNode>[
  for (final id in ['a', 'b', 'c'])
    MzColumn(
      id: id,
      title: id.toUpperCase(),
      width: const MzColumnWidth.fixed(100),
      text: (row) => '$id$row',
    ),
];

/// One test's table, its controller and what it reports.
class KeysHarness {
  final MzTableController controller = MzTableController();
  final List<Object> cursor = [];
  final List<MzCellRangeChange> ranges = [];
  final List<Object> reports = [];
  final KeysClip clip = KeysClip();

  void dispose() => controller.dispose();

  Future<void> pump(
    WidgetTester tester, {
    int rows = 20,
    Map<ShortcutActivator, Intent>? shortcuts,
    Map<Type, Action<Intent>>? actions,
    Map<Type, Action<Intent>> outer = const {},
    MzTableContextMenuBuilder? menu,
    bool clipboard = true,
    MzTableGestures? gestures,
    List<MzColumnNode>? columns,
  }) async {
    clip.install(tester);
    await pumpApp(
      tester,
      Column(
        children: [
          Expanded(
            child: Actions(
              actions: outer,
              child: MzTable.builder(
                rowCount: rows,
                rowKey: (i) => 'k$i',
                indexOfRowKey: (key) => int.parse((key as String).substring(1)),
                columns: columns ?? keysColumns,
                itemExtent: 30,
                controller: controller,
                navigation: MzTableNavigation.cells(
                  shortcuts: shortcuts,
                  actions: actions,
                  onCursorChanged: cursor.add,
                  onCursorPastEnd: cursor.add,
                  onCellActivate: cursor.add,
                ),
                selection: MzTableSelection.cells(
                  columns: true,
                  onRangeChanged: ranges.add,
                ),
                clipboard: clipboard
                    ? MzTableClipboard(
                        onPaste: reports.add,
                        onCut: reports.add,
                        onClear: reports.add,
                      )
                    : null,
                contextMenuBuilder: menu,
                gestures: gestures,
              ),
            ),
          ),
          const Focus(child: SizedBox(height: 10, width: 10)),
        ],
      ),
    );
  }

  /// Taps the cell of row [row] in column [column] (a, b, c).
  Future<void> tap(WidgetTester tester, int row, int column) async {
    // Each cell is 100 wide.
    final at = rowsOf(
      tester,
      role: MzTableRowRole.data,
    ).firstWhere((r) => r.index == row);
    await tester.tapAt(
      at.localToGlobal(Offset(50 + 100.0 * column, at.size.height / 2)),
    );
    await tester.pump();
  }

  Future<void> keys(WidgetTester tester, List<LogicalKeyboardKey> keys) async {
    for (final k in keys) {
      await tester.sendKeyEvent(k);
      await tester.pump();
    }
  }

  Future<void> chord(
    WidgetTester tester,
    LogicalKeyboardKey modifier,
    LogicalKeyboardKey key,
  ) async {
    await tester.sendKeyDownEvent(modifier);
    await tester.sendKeyEvent(key);
    await tester.sendKeyUpEvent(modifier);
    await tester.pump();
  }
}
