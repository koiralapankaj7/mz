// The rows change, and an editor or a widget cell builds again in the same
// frame, before its row has its new index: it must not read the row that is at
// its old place by then.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/mz_table.dart';

import '../support/edit_harness.dart';

typedef _Record = ({int id, String name});

/// Rows that tell the table of their changes: it builds again before its list
/// takes the new rows.
class _Rows extends MzTableDelegate with ChangeNotifier {
  final rows = <Object>[for (var i = 0; i < 6; i++) (id: 100 + i, name: 'n$i')];

  void change(void Function(List<Object> rows) edit) {
    edit(rows);
    notifyListeners();
  }

  @override
  int get rowCount => rows.length;

  @override
  Object? rowKey(int index) => switch (rows[index]) {
    _Record(:final id) => id,
    final other => other,
  };

  @override
  int? indexOfRowKey(Object key) {
    final at = [for (var i = 0; i < rowCount; i++) rowKey(i)].indexOf(key);
    return at < 0 ? null : at;
  }

  @override
  MzTableRowKind rowKindAt(int index) =>
      rows[index] is _Record ? MzTableRowKind.row : MzTableRowKind.custom;

  @override
  Widget buildSpecialRow(BuildContext context, int index, MzTableRowKind _) =>
      Text('${rows[index]}');
}

void main() {
  const at = 5;
  final modes = <String, MzTableEditing>{
    'cell': MzTableEditing(onEdit: (_) {}),
    'row': MzTableEditing(mode: MzEditMode.row, onEdit: (_) {}),
    'row, all editors': MzTableEditing(
      mode: MzEditMode.row,
      rowEditors: MzRowEditors.all,
      onEdit: (_) {},
    ),
  };
  final changes = <String, void Function(List<Object> rows)>{
    'its row goes and was the last': (rows) => rows.removeAt(at),
    'a banner takes its place': (rows) => rows[at] = 'banner',
    'a banner comes above it': (rows) => rows.insert(at, 'banner'),
    'another record takes its place': (rows) => rows[at] = (id: 7, name: 'x'),
  };
  for (final MapEntry(key: mode, value: editing) in modes.entries) {
    for (final MapEntry(key: change, value: apply) in changes.entries) {
      for (final ends in [false, true]) {
        testWidgets('$mode edit, $change${ends ? ' as it ends' : ''}', (
          tester,
        ) async {
          final rows = _Rows();
          addTearDown(rows.dispose);
          final controller = MzTableController();
          addTearDown(controller.dispose);
          final asked = <Object>[];
          MzColumn column(String id) => MzColumn(
            id: id,
            title: id,
            width: const MzColumnWidth.fixed(editColumnWidth),
            text: (row) {
              asked.add(rows.rows[row]);
              return (rows.rows[row] as _Record).name;
            },
            editor: (context, cell, draft) {
              asked.add(rows.rows[cell.row]);
              return textEditor(context, cell, draft);
            },
          );
          await tester.pumpWidget(
            MaterialApp(
              home: Material(
                child: Align(
                  alignment: Alignment.topLeft,
                  child: MzTable(
                    controller: controller,
                    shrinkWrap: true,
                    delegate: rows,
                    itemExtent: editRowHeight,
                    columns: [column('a'), column('b')],
                    editing: editing,
                  ),
                ),
              ),
            ),
          );
          final cell =
              tester.getBottomLeft(find.byType(MzTable)) +
              const Offset(20, -editRowHeight / 2);
          await tester.tapAt(cell);
          await tester.pump(const Duration(milliseconds: 50));
          await tester.tapAt(cell);
          await tester.pump(const Duration(milliseconds: 400));
          final editors = tester.widgetList<MzCellTextEditor>(
            find.byType(MzCellTextEditor),
          );
          expect({for (final editor in editors) editor.cell.row}, {at});

          if (ends) controller.endEdit();
          rows.change(apply);
          await tester.pump();
          expect(tester.takeException(), isNull);
          expect(asked, everyElement(isA<_Record>()));
        });
      }
    }
  }

  testWidgets('a cell that reads a theme, its row moves as the theme changes', (
    tester,
  ) async {
    final rows = _Rows();
    addTearDown(rows.dispose);
    final asked = <Object>[];
    final table = MzTable(
      delegate: rows,
      itemExtent: editRowHeight,
      columns: [
        MzColumn(
          id: 'a',
          title: 'a',
          width: const MzColumnWidth.fixed(editColumnWidth),
          cellBuilder: (context, cell) {
            asked.add(rows.rows[cell.row]);
            return Text(
              '${(rows.rows[cell.row] as _Record).name} '
              '${IconTheme.of(context).size}',
            );
          },
        ),
      ],
    );
    Widget app(double size) => MaterialApp(
      home: Material(
        child: IconTheme(
          data: IconThemeData(size: size),
          child: table,
        ),
      ),
    );
    await tester.pumpWidget(app(10));
    expect(find.text('n2 10.0'), findsOneWidget);

    rows.change((rows) => rows.insert(2, 'banner'));
    await tester.pumpWidget(app(20));
    expect(tester.takeException(), isNull);
    expect(asked, everyElement(isA<_Record>()));
    for (var i = 0; i < 6; i++) {
      expect(find.text('n$i 20.0'), findsOneWidget);
    }

    await tester.pumpWidget(app(30));
    for (var i = 0; i < 6; i++) {
      expect(find.text('n$i 30.0'), findsOneWidget);
    }
  });
}
