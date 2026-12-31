// The edits that the application itself ends: it knows, so the table reports
// no end of them, and shows no editor. What the user typed stays with the
// application's controller, for the cell's return.

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';

import '../support/edit_harness.dart';

/// What the app makes of its table of ten rows with two columns.
class _App {
  _App(this.controller);

  MzTableController controller;
  List<int> rows = [for (var i = 0; i < 10; i++) i];
  bool shown = true;
  bool hidden = false;
  bool editable = true;
  bool edits = true;
  Object? disabled;
  Object? refused;

  Widget build(MzEditMode mode, ValueChanged<MzCellEditEvent> onEdit) => !shown
      ? const SizedBox()
      : MzTable.builder(
          controller: controller,
          rowCount: rows.length,
          rowKey: (r) => rows[r],
          dataVersion: rows,
          style: MzTableStyle(
            row: (r) => MzRowStyle(enabled: rows[r] != disabled),
          ),
          columns: [
            MzColumn(
              id: 'x',
              width: const MzColumnWidth.fixed(150),
              hidden: hidden,
              text: (r) => 'x${rows[r]}',
              editor: editable ? textEditor : null,
            ),
            MzColumn(
              id: 'z',
              width: const MzColumnWidth.fixed(150),
              text: (r) => 'z${rows[r]}',
              editor: textEditor,
            ),
          ],
          navigation: MzTableNavigation.cells(
            canActivate: (cell) => cell.rowKey != refused,
          ),
          editing: edits ? MzTableEditing(mode: mode, onEdit: onEdit) : null,
        );
}

/// What the app does as the user edits column 'x' of row 2: it takes the cell
/// away or lets nobody edit it.
final _takesAway = <String, void Function(_App app)>{
  'takes the row away': (app) => app.rows = app.rows.toList()..remove(2),
  'takes the column away': (app) => app.hidden = true,
  'takes the table away': (app) => app.shown = false,
  'disables the row': (app) => app.disabled = 2,
  'refuses the cell': (app) => app.refused = 2,
  'takes the editor away': (app) => app.editable = false,
  'turns editing off': (app) => app.edits = false,
  'gives the table another controller': (app) {
    app.controller = MzTableController();
    addTearDown(app.controller.dispose);
  },
};

final _ends = <String, void Function(_App app)>{
  'turns the cursor elsewhere': (app) =>
      app.controller.cursor.value = const MzCellPosition(row: 5, rowKey: 5),
  'cancels the edit': (app) => app.controller.endEdit(cancel: true),
};

void main() {
  for (final mode in MzEditMode.values) {
    for (final MapEntry(key: name, value: act) in {
      ..._takesAway,
      ..._ends,
    }.entries) {
      testWidgets('an app that $name hears of no end (${mode.name} mode)', (
        tester,
      ) async {
        final controller = MzTableController();
        addTearDown(controller.dispose);
        var app = _App(controller);
        final events = <MzCellEditEvent>[];
        late StateSetter setState;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (_, set) {
                  setState = set;
                  return app.build(mode, events.add);
                },
              ),
            ),
          ),
        );
        Future<void> make(VoidCallback change) async {
          setState(change);
          await tester.pump();
          await tester.pump();
        }

        controller.cursor.value = const MzCellPosition(
          row: 2,
          rowKey: 2,
          column: 'x',
          active: true,
        );
        await tester.pump();
        await tester.enterText(find.byType(EditableText), 'typed');
        await make(() => act(app));
        expect(find.byType(EditableText), findsNothing);

        await make(() => app = _App(controller));
        final kept = _takesAway.containsKey(name);
        expect(find.text('typed'), kept ? findsOne : findsNothing);
        expect(events.whereType<MzCellEditEnd>(), isEmpty);
        expect(events.whereType<MzRowEditEnd>(), isEmpty);
        if (!kept) return;
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        final end = events.whereType<MzCellEditEnd>().single;
        expect((end.columnId, end.value), ('x', 'typed'));
      });
    }
  }
}
