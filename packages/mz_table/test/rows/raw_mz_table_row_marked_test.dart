// What an app builds in a cell is as any widget: whoever marks its context, as
// signal packages do, gets it built again.

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/mz_table.dart';

import '../support/edit_harness.dart';
import '../support/table_harness.dart';

/// A value that marks the context it was read with when it changes.
class _Signal {
  String _value = 'one';
  late BuildContext _reader;
  int reads = 0;

  String read(BuildContext context) {
    _reader = context;
    reads++;
    return _value;
  }

  void write(String value) {
    _value = value;
    (_reader as Element).markNeedsBuild();
  }
}

void main() {
  const styled = MzRowStyle(
    textStyle: WidgetStatePropertyAll(TextStyle(fontSize: 11)),
  );

  Widget table(
    _Signal signal, {
    MzTableStyle? style,
    MzCellStyle? cellStyle,
    bool isEditor = false,
  }) => MaterialApp(
    home: Material(
      child: MzTable.builder(
        rowCount: 2,
        rowKey: (row) => row,
        itemExtent: editRowHeight,
        style: style ?? const MzTableStyle(),
        navigation: const MzTableNavigation.cells(),
        editing: isEditor ? MzTableEditing(onEdit: (_) {}) : null,
        columns: [
          MzColumn(
            id: 'a',
            width: const MzColumnWidth.fixed(editColumnWidth),
            cellStyle: cellStyle,
            text: isEditor ? (row) => 'row $row' : null,
            cellBuilder: isEditor
                ? null
                : (context, cell) =>
                      Text(cell.row == 0 ? signal.read(context) : ''),
            editor: isEditor
                ? (context, cell, draft) => Row(
                    children: [
                      Text(signal.read(context)),
                      Expanded(
                        child: MzCellTextEditor(cell: cell, draft: draft),
                      ),
                    ],
                  )
                : null,
          ),
        ],
      ),
    ),
  );

  Future<void> expectBuiltAgain(WidgetTester tester, _Signal signal) async {
    expect(find.text('one'), findsOneWidget);
    signal.write('two');
    await tester.pump();
    expect(find.text('two'), findsOneWidget);
  }

  for (final (name, style) in [
    ('a cell', null),
    ('a cell in a styled row', MzTableStyle(row: (_) => styled)),
  ]) {
    testWidgets('$name builds again when its own context is marked', (
      tester,
    ) async {
      final signal = _Signal();
      await tester.pumpWidget(table(signal, style: style));
      await expectBuiltAgain(tester, signal);
    });
  }

  testWidgets('an open editor builds again when its own context is marked', (
    tester,
  ) async {
    final signal = _Signal();
    await tester.pumpWidget(table(signal, isEditor: true));
    final cell = tester.getTopLeft(dataRow(0)) + const Offset(20, 15);
    await tester.tapAt(cell);
    await tester.pump(kDoubleTapMinTime);
    await tester.tapAt(cell);
    await tester.pump(kDoubleTapTimeout);
    await expectBuiltAgain(tester, signal);
  });

  testWidgets('a cell is not built again for the style of its new state', (
    tester,
  ) async {
    final signal = _Signal();
    await tester.pumpWidget(
      table(
        signal,
        cellStyle: MzCellStyle(
          textStyle: WidgetStateProperty.resolveWith(
            (states) => TextStyle(
              color: states.contains(WidgetState.focused)
                  ? Colors.blue
                  : Colors.red,
            ),
          ),
        ),
      ),
    );
    Color? shown() =>
        DefaultTextStyle.of(tester.element(find.text('one'))).style.color;
    expect(shown(), isSameColorAs(Colors.red));
    final reads = signal.reads;

    await tester.tap(find.text('one'));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(shown(), isSameColorAs(Colors.blue));
    expect(signal.reads, reads);
  });
}
