// Helpers of the new table's editing tests (package:mz_table/mz_table.dart):
// the app the table reports to (it stages and writes what the user
// commits), a table of editable columns, and the keys and taps the tests
// make. The legacy test/legacy/support/edit_harness.dart, with rows as
// their indexes.

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/mz_table.dart';

import 'table_harness.dart';

/// The rows' height and the columns' width of the editing tests.
const double editRowHeight = 30;
const double editColumnWidth = 120;

Widget textEditor(
  BuildContext context,
  MzTableVicinity cell,
  MzEditDraft draft,
) => MzCellTextEditor(cell: cell, draft: draft);

/// Columns 'a' and 'b' edit text, 'c' does not; each shows its id and the
/// row's index ('a2').
final List<MzColumnNode> editColumns = [
  for (final id in ['a', 'b', 'c'])
    MzColumn(
      id: id,
      title: id.toUpperCase(),
      width: const MzColumnWidth.fixed(editColumnWidth),
      text: (row) => '$id$row',
      editor: id == 'c' ? null : textEditor,
    ),
];

/// Calls [committed] with each accepted cell end of a cell-mode table.
ValueChanged<MzCellEditEvent> onCommit(
  ValueChanged<MzCellEditEnd> committed, {
  MzEditMode mode = MzEditMode.cell,
  ValueChanged<MzCellEditEvent>? also,
}) => (event) {
  also?.call(event);
  if (mode == MzEditMode.cell && event is MzCellEditEnd && !event.cancelled) {
    committed(event);
  }
};

/// The app a table reports its edits to: it records each event, stages
/// the values of a row or batch edit ([pending]) and keeps validation
/// results ([errors]), all by row identity ([MzCellEditEvent.rowId]), and
/// hands them back to the table it builds.
class EditApp extends ChangeNotifier {
  EditApp({this.mode = MzEditMode.cell, this.write});

  MzEditMode mode;

  /// Writes a row's accepted values (the app's data).
  void Function(Object id, Map<Object, Object?> values)? write;

  final events = <MzCellEditEvent>[];
  final _pending = <Object, Map<Object, Object?>>{};
  final _errors = <Object, Map<Object, MzValidation>>{};
  final _rowErrors = <Object, MzValidation>{};

  /// The row error kept for the row [id] (a refused row end), or null.
  String? rowErrorOf(Object id) => _rowErrors[id]?.message;

  Map<Object, Map<Object, Object?>> get pending => {
    for (final MapEntry(:key, :value) in _pending.entries) key: {...value},
  };

  Map<Object, Map<Object, MzValidation>> get errors => {
    for (final MapEntry(:key, :value) in _errors.entries)
      if (value.isNotEmpty) key: {...value},
  };

  List<MzCellEditEnd> get ends => [...events.whereType<MzCellEditEnd>()];
  List<MzRowEditEnd> get rowEnds => [...events.whereType<MzRowEditEnd>()];

  bool has(Object id, Object column) =>
      _pending[id]?.containsKey(column) ?? false;
  Object? valueOf(Object id, Object column) => _pending[id]?[column];

  void setValidation(Object id, Object column, MzValidation? result) {
    if (result == null) {
      _errors[id]?.remove(column);
    } else {
      (_errors[id] ??= {})[column] = result;
    }
    notifyListeners();
  }

  void stage(Object id, Object column, Object? value) {
    (_pending[id] ??= {})[column] = value;
    notifyListeners();
  }

  void discard() {
    _pending.clear();
    notifyListeners();
  }

  /// Whether no value is staged.
  bool get isEmpty => _pending.isEmpty;

  /// Whether an error is kept anywhere.
  bool get hasErrors =>
      _rowErrors.isNotEmpty ||
      _errors.values.any((row) => row.values.any((v) => v.isError));

  /// Saves the batch: writes each staged row's values ([write]) and
  /// drops them; a row [validateRow] refuses stays staged with its error.
  /// True when every row was written.
  bool commitAll({
    Object? Function(Object id, Map<Object, Object?> values)? validateRow,
  }) {
    var all = true;
    for (final key in _pending.keys.toList()) {
      final result = MzValidation.of(validateRow?.call(key, _pending[key]!));
      if (result != null && result.isError) {
        _rowErrors[key] = result;
        all = false;
        continue;
      }
      // Dropped whether or not the app writes (a `?.` call would skip it).
      final values = {...?_pending.remove(key)};
      write?.call(key, values);
      _errors.remove(key);
      _rowErrors.remove(key);
    }
    notifyListeners();
    return all;
  }

  /// Drops the batch, with the results of its rows.
  void discardAll() {
    for (final key in _pending.keys) {
      _errors.remove(key);
      _rowErrors.remove(key);
    }
    discard();
  }

  void onEdit(MzCellEditEvent event) {
    events.add(event);
    switch (event) {
      // An edit left without a change (value == oldValue) changes nothing.
      case MzCellEditEnd(cancelled: false)
          when event.value != event.oldValue ||
              has(event.rowId, event.columnId):
        final id = event.rowId;
        if (event.validation case final validation?) {
          (_errors[id] ??= {})[event.columnId] = validation;
        } else {
          _errors[id]?.remove(event.columnId);
        }
        if (mode == MzEditMode.cell) {
          write?.call(id, {event.columnId: event.value});
        } else {
          (_pending[id] ??= {})[event.columnId] = event.value;
        }
      case MzRowEditEnd():
        final id = event.rowId;
        if (event.cancelled) {
          _pending.remove(id);
          _errors.remove(id);
        } else if (event.validation case final v? when v.isError) {
          _rowErrors[id] = v;
          for (final column in [...?_pending[id]?.keys]) {
            (_errors[id] ??= {})[column] = v;
          }
        } else if (event.values.isNotEmpty) {
          _rowErrors.remove(id);
          write?.call(id, event.values);
          _pending.remove(id);
        }
      default:
    }
    notifyListeners();
  }

  /// [table] rebuilt as this app changes.
  Widget listen(Widget Function() table) =>
      ListenableBuilder(listenable: this, builder: (context, _) => table());
}

/// The middle of the cell of [row] in column [column] on screen.
Offset cellCenterOf(WidgetTester tester, int row, Object column) =>
    cellRect(tester, dataRow(row), column)!.center;

/// Taps the cell of [row] in column [column].
Future<void> tapCell(
  WidgetTester tester,
  int row,
  Object column, {
  PointerDeviceKind kind = PointerDeviceKind.touch,
}) async {
  await tester.tapAt(cellCenterOf(tester, row, column), kind: kind);
  await tester.pump();
}

/// Sends [key] and lets the table and its editor settle.
Future<void> sendKey(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pump();
  await tester.pump();
}

/// Submits the focused editor (the input method's done action, Enter).
Future<void> submitEditor(WidgetTester tester) async {
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pump();
  await tester.pump();
}

/// The open text editor.
Finder get editorField => find.byType(EditableText);

/// The open text editor's text.
String editorText(WidgetTester tester) =>
    tester.widget<EditableText>(editorField).controller.text;

/// Types [text] into the open editor.
Future<void> typeInEditor(WidgetTester tester, String text) async {
  await tester.enterText(editorField, text);
  await tester.pump();
}

/// The cursor [position] without its keyboard flag, to compare the cell
/// and the edit alone.
MzCellPosition? cellOf(MzCellPosition? position) =>
    position?.copyWith(byKeyboard: false);
