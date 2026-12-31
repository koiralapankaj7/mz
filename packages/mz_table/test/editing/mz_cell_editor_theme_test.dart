// MzCellEditorStyle / MzCellEditorThemeData (editing/mz_cell_editor_theme.dart):
// the built-in editors without package:mz_table/material.dart, in a
// WidgetsApp (no Material anywhere): the text editor is an EditableText,
// the checkbox a painted one, the choice list the table's plain list and a
// date is typed; a style boxes them with widgets.
//
// Ported from the legacy test/legacy/editing/mz_cell_editor_style_widgets_app_test.dart,
// test/legacy/editing/mz_cell_checkbox_editor_test.dart and the value case
// of test/legacy/editing/mz_cell_editor_theme_test.dart (its other cases
// are the Material looks, InputDecoration and the picker slots: stage 7).
// Contract changes, each from its clause:
// - `write:` becomes `editable:` and `onEdit` (blueprint 3): the app
//   writes the value it is told;
// - a style holds values only (blueprint 2.18, FL-31): legacy's
//   `checkboxBuilder`, `showDatePicker` and `showChoicePicker` are stage-7
//   slots, so the checkbox case checks the style's placement on the
//   table's own checkbox in place of a custom one.

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/mz_table.dart';

class _Item {
  _Item(this.name, this.due, {required this.done, required this.status});
  String name;
  DateTime? due;
  bool done;
  String status;
}

List<MzColumnNode> _columns(List<_Item> items) => [
  MzColumn(
    id: 'name',
    width: const MzColumnWidth.fixed(160),
    text: (row) => items[row].name,
    value: (row) => items[row].name,
    editor: (context, cell, draft) =>
        MzCellTextEditor(cell: cell, draft: draft),
  ),
  MzColumn(
    id: 'due',
    type: MzColumnType.date(value: (row) => items[row].due, editable: true),
  ),
  MzColumn(
    id: 'done',
    type: MzColumnType.boolean(value: (row) => items[row].done, editable: true),
  ),
  MzColumn(
    id: 'status',
    type: MzColumnType.choice<String>(
      value: (row) => items[row].status,
      options: const ['open', 'closed'],
      labelOf: (v) => v.toUpperCase(),
      editable: true,
    ),
  ),
];

/// The app writes what the table reports.
void _write(List<_Item> items, MzCellEditEvent event) {
  if (event is! MzCellEditEnd || event.cancelled) return;
  final item = items[event.row];
  switch (event.columnId) {
    case 'name':
      item.name = event.value! as String;
    case 'due':
      item.due = event.value as DateTime?;
    case 'done':
      item.done = event.value! as bool;
    case 'status':
      item.status = event.value! as String;
  }
}

Future<({MzTableController controller, List<_Item> items})> _pump(
  WidgetTester tester, {
  MzCellEditorThemeData? editorTheme,
}) async {
  final controller = MzTableController();
  addTearDown(controller.dispose);
  final items = [_Item('a', DateTime(2026, 3, 7), done: false, status: 'open')];
  await tester.pumpWidget(
    WidgetsApp(
      color: const Color(0xFF000000),
      pageRouteBuilder: <T>(settings, builder) =>
          PageRouteBuilder<T>(pageBuilder: (context, _, _) => builder(context)),
      home: MzTableTheme(
        data: MzTableThemeData(editorTheme: editorTheme),
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 700,
            height: 300,
            child: MzTable.builder(
              rowCount: items.length,
              rowKey: (row) => row,
              columns: _columns(items),
              controller: controller,
              editing: MzTableEditing(onEdit: (e) => _write(items, e)),
            ),
          ),
        ),
      ),
    ),
  );
  return (controller: controller, items: items);
}

Future<void> _activate(
  WidgetTester tester,
  MzTableController controller,
  Object column,
) async {
  controller.cursor.value = MzCellPosition(
    row: 0,
    rowKey: 0,
    column: column,
    active: true,
  );
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('the text editor is an EditableText that commits', (
    tester,
  ) async {
    final (:controller, :items) = await _pump(tester);
    await _activate(tester, controller, 'name');
    expect(find.byType(EditableText), findsOneWidget);
    await tester.enterText(find.byType(EditableText), 'b');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(items[0].name, 'b');
  });

  testWidgets('a tap places the caret, as a text field does', (tester) async {
    final (:controller, :items) = await _pump(tester);
    items[0].name = 'abcdef';
    await _activate(tester, controller, 'name');
    final field = find.byType(EditableText);
    final text = tester.widget<EditableText>(field).controller
      ..selection = const TextSelection.collapsed(offset: 6);
    await tester.tapAt(tester.getTopLeft(field) + const Offset(2, 8));
    await tester.pump(const Duration(milliseconds: 500));
    expect(text.selection, const TextSelection.collapsed(offset: 0));
  });

  testWidgets('the checkbox is painted and toggles', (tester) async {
    final (:controller, :items) = await _pump(tester);
    await _activate(tester, controller, 'done');
    // The header is named 'done' too; the editor comes after it.
    final box = find.bySemanticsLabel('done').last;
    await tester.tap(box);
    await tester.pump();
    expect(items[0].done, isTrue);
  });

  testWidgets('the choice list is the plain popup menu', (tester) async {
    final (:controller, :items) = await _pump(tester);
    await _activate(tester, controller, 'status');
    await tester.pumpAndSettle();
    expect(find.text('CLOSED'), findsOneWidget);
    await tester.tap(find.text('CLOSED'));
    await tester.pumpAndSettle();
    expect(items[0].status, 'closed');
    expect(find.text('CLOSED'), findsNothing, reason: 'the menu closed');
  });

  testWidgets('a date without a picker is typed', (tester) async {
    final (:controller, :items) = await _pump(tester);
    await _activate(tester, controller, 'due');
    expect(find.byType(EditableText), findsOneWidget);
    await tester.enterText(find.byType(EditableText), '2026-04-02');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(items[0].due, DateTime(2026, 4, 2));
  });

  testWidgets('a style boxes the field in its state border', (tester) async {
    const rest = RoundedRectangleBorder(
      side: BorderSide(color: Color(0xFF0000FF)),
    );
    const focused = RoundedRectangleBorder(
      side: BorderSide(color: Color(0xFFFF0000), width: 2),
    );
    final (:controller, items: _) = await _pump(
      tester,
      editorTheme: const MzCellEditorThemeData(
        all: MzCellEditorStyle(
          enabledBorder: rest,
          focusedBorder: focused,
          fillColor: Color(0xFFFFFF00),
        ),
      ),
    );
    await _activate(tester, controller, 'name');
    ShapeDecoration decoration() =>
        tester
                .widget<Container>(
                  find.ancestor(
                    of: find.byType(EditableText),
                    matching: find.byType(Container),
                  ),
                )
                .decoration!
            as ShapeDecoration;
    final focus = tester
        .widget<EditableText>(find.byType(EditableText))
        .focusNode;
    await tester.showKeyboard(find.byType(EditableText));
    await tester.pump();
    expect(focus.hasFocus, isTrue);
    expect(decoration().shape, focused);
    expect(decoration().color, const Color(0xFFFFFF00));
  });

  testWidgets('a box takes its state border; a plain border its colour', (
    tester,
  ) async {
    const rest = RoundedRectangleBorder(
      side: BorderSide(color: Color(0xFF0000FF)),
    );
    const style = MzCellEditorStyle(
      border: RoundedRectangleBorder(side: BorderSide()),
      enabledBorder: rest,
    );
    late BuildContext context;
    await tester.pumpWidget(
      Builder(
        builder: (c) {
          context = c;
          return const SizedBox();
        },
      ),
    );
    ShapeBorder? shape(Widget box) =>
        ((box as Container).decoration as ShapeDecoration?)?.shape;
    final colors = MzTableTokens.of(context).colors;
    expect(shape(style.box(context, const SizedBox())), rest);
    expect(
      shape(style.box(context, const SizedBox(), focused: true)),
      RoundedRectangleBorder(side: BorderSide(color: colors.primary, width: 2)),
    );
    expect(
      shape(const MzCellEditorStyle().box(context, const SizedBox())),
      isNull,
    );
  });

  test('an outlined style keeps its shape for every state', () {
    final style = MzCellEditorStyle.outlined(color: const Color(0xFF00FF00));
    expect(style.border, isA<RoundedRectangleBorder>());
    expect(
      (style.enabledBorder! as RoundedRectangleBorder).side.color,
      const Color(0xFF00FF00),
    );
    expect(style.focusedBorder, isNull);
  });

  // The legacy mz_cell_checkbox_editor_test: `all` does not box the
  // checkbox; its own style places it.
  testWidgets('checkbox editor: all does not box it; its own style places '
      'it', (tester) async {
    final (:controller, items: _) = await _pump(
      tester,
      editorTheme: MzCellEditorThemeData(all: MzCellEditorStyle.outlined()),
    );
    await _activate(tester, controller, 'done');
    final checkbox = find.byType(MzCellCheckboxEditor);
    expect(checkbox, findsOneWidget);
    expect(
      find.descendant(of: checkbox, matching: find.byType(Container)),
      findsNothing,
    );

    final (controller: placed, items: _) = await _pump(
      tester,
      editorTheme: const MzCellEditorThemeData(
        checkbox: MzCellEditorStyle(
          alignment: AlignmentDirectional.centerStart,
          padding: EdgeInsetsDirectional.only(start: 12),
        ),
      ),
    );
    await _activate(tester, placed, 'done');
    final square = find.descendant(
      of: find.byType(MzCellCheckboxEditor),
      matching: find.byWidgetPredicate(
        (w) => w is SizedBox && w.width == 40 && w.height == 40,
      ),
    );
    expect(square, findsOneWidget);
    expect(
      tester.getTopLeft(square).dx -
          tester.getTopLeft(find.byType(MzCellCheckboxEditor)).dx,
      greaterThanOrEqualTo(12),
    );
  });

  test('styles merge field by field and compare by value', () {
    const red = Color(0xFFFF0000);
    const blue = Color(0xFF0000FF);
    const a = MzCellEditorStyle(
      contentPadding: EdgeInsets.all(2),
      fillColor: red,
    );
    const b = MzCellEditorStyle(fillColor: blue);
    final merged = a.merge(b);
    expect(merged.contentPadding, const EdgeInsets.all(2));
    expect(merged.fillColor, blue);
    expect(
      merged,
      const MzCellEditorStyle(
        contentPadding: EdgeInsets.all(2),
        fillColor: blue,
      ),
    );
    final theme = const MzCellEditorThemeData(all: a)
        .merge(const MzCellEditorThemeData(date: b));
    expect(theme.styleOf(MzCellEditorKind.date)?.fillColor, blue);
    expect(theme.styleOf(MzCellEditorKind.text)?.fillColor, red);
    expect(theme.styleOf(MzCellEditorKind.checkbox), isNull);
    expect(
      const MzTableThemeData(editorTheme: MzCellEditorThemeData(all: a))
          .merge(
            const MzTableThemeData(editorTheme: MzCellEditorThemeData(text: b)),
          )
          .editorTheme
          ?.styleOf(MzCellEditorKind.text)
          ?.fillColor,
      blue,
    );
  });

  group('regressions & coverage', () {
    test('MzCellEditorStyle and MzCellEditorThemeData outlined, equality, '
        'hashCode, and diagnostics', () {
      final a = MzCellEditorStyle.outlined(
        color: const Color(0xff223344),
        focusedColor: const Color(0xff334455),
        width: 2,
        fillColor: const Color(0xff112233),
        textStyle: const TextStyle(fontSize: 12),
      );
      const b = MzCellEditorStyle(
        padding: EdgeInsets.all(4),
        alignment: Alignment.center,
        contentPadding: EdgeInsets.all(8),
        border: RoundedRectangleBorder(),
        enabledBorder: RoundedRectangleBorder(),
        focusedBorder: RoundedRectangleBorder(),
        errorBorder: RoundedRectangleBorder(),
        fillColor: Color(0xff334455),
        textStyle: TextStyle(fontSize: 16),
      );
      expect(a.hashCode, a.merge(null).hashCode);
      expect(b.hashCode, b.merge(null).hashCode);
      expect(b.toString(), contains('fillColor:'));
      expect(b.toString(), contains('errorBorder:'));

      // Non-const instances exercise operator == beyond identical().
      final t1 = MzCellEditorThemeData(
        all: a,
        text: b,
        number: b,
        choice: b,
        date: b,
        checkbox: b,
      );
      final t2 = MzCellEditorThemeData(
        all: a,
        text: b,
        number: b,
        choice: b,
        date: b,
        checkbox: b,
      );
      expect(t1, t2);
      expect(t1.hashCode, t2.hashCode);
      expect(t1.merge(null), same(t1));
      expect(t1.toString(), contains('all:'));
      expect(t1.toString(), contains('text:'));
      expect(t1.toString(), contains('number:'));
      expect(t1.toString(), contains('choice:'));
      expect(t1.toString(), contains('date:'));
      expect(t1.toString(), contains('checkbox:'));
    });

    testWidgets(
      'outlined text editor stays vertically centered without colliding with '
      'the bottom border when cellStyle has padding or text is tall/CJK',
      (tester) async {
        final controller = MzTableController();
        addTearDown(controller.dispose);
        final items = [
          _Item('你好世界', DateTime(2026, 3, 7), done: false, status: 'open'),
        ];
        await tester.pumpWidget(
          WidgetsApp(
            color: const Color(0xFF000000),
            pageRouteBuilder: <T>(settings, builder) => PageRouteBuilder<T>(
              pageBuilder: (context, _, _) => builder(context),
            ),
            home: MzTableTheme(
              data: MzTableThemeData(
                dataRowHeight: 42,
                cellStyle: const MzCellStyle(
                  padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                ),
                editorTheme: MzCellEditorThemeData(
                  all: MzCellEditorStyle.outlined(),
                ),
              ),
              child: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 400,
                  height: 200,
                  child: MzTable.builder(
                    rowCount: items.length,
                    rowKey: (row) => row,
                    columns: [
                      MzColumn(
                        id: 'name',
                        width: const MzColumnWidth.fixed(280),
                        text: (row) => items[row].name,
                        value: (row) => items[row].name,
                        editor: (context, cell, draft) => MzCellTextEditor(
                          cell: cell,
                          draft: draft,
                          style: const TextStyle(fontSize: 16, height: 1.4),
                        ),
                      ),
                    ],
                    controller: controller,
                    editing: MzTableEditing(onEdit: (e) => _write(items, e)),
                  ),
                ),
              ),
            ),
          ),
        );
        await _activate(tester, controller, 'name');

        final editorRect = tester.getRect(find.byType(MzCellTextEditor));
        final boxFinder = find.ancestor(
          of: find.byType(EditableText),
          matching: find.byType(Container),
        );
        final boxRect = tester.getRect(boxFinder);
        final editableRect = tester.getRect(find.byType(EditableText));

        // The editor receives full cell bounds (42px), not double-padded down
        // to 18px by cellStyle.padding.
        expect(editorRect.height, closeTo(42, 0.5));
        expect(boxRect.height, greaterThanOrEqualTo(30));

        // EditableText keeps its full line height (~22.4px) and sits
        // vertically centered inside the outlined box without colliding with
        // the top or bottom border (2px stroke).
        expect(editableRect.height, greaterThanOrEqualTo(22));
        expect(editableRect.top, greaterThanOrEqualTo(boxRect.top + 2));
        expect(editableRect.bottom, lessThanOrEqualTo(boxRect.bottom - 2));
        expect(editableRect.center.dy, closeTo(boxRect.center.dy, 1.5));
        expect(editableRect.center.dy, closeTo(editorRect.center.dy, 1.5));
      },
    );

    testWidgets(
      'outlined text editor keeps tall text centered in a compact 36px row '
      'even without theme cellStyle padding',
      (tester) async {
        final controller = MzTableController();
        addTearDown(controller.dispose);
        final items = [
          _Item('你好世界', DateTime(2026, 3, 7), done: false, status: 'open'),
        ];
        await tester.pumpWidget(
          WidgetsApp(
            color: const Color(0xFF000000),
            pageRouteBuilder: <T>(settings, builder) => PageRouteBuilder<T>(
              pageBuilder: (context, _, _) => builder(context),
            ),
            home: MzTableTheme(
              data: MzTableThemeData(
                dataRowHeight: 36,
                editorTheme: MzCellEditorThemeData(
                  all: MzCellEditorStyle.outlined(),
                ),
              ),
              child: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 400,
                  height: 200,
                  child: MzTable.builder(
                    rowCount: items.length,
                    rowKey: (row) => row,
                    columns: [
                      MzColumn(
                        id: 'name',
                        width: const MzColumnWidth.fixed(280),
                        text: (row) => items[row].name,
                        value: (row) => items[row].name,
                        editor: (context, cell, draft) => MzCellTextEditor(
                          cell: cell,
                          draft: draft,
                          style: const TextStyle(fontSize: 16, height: 1.4),
                        ),
                      ),
                    ],
                    controller: controller,
                    editing: MzTableEditing(onEdit: (e) => _write(items, e)),
                  ),
                ),
              ),
            ),
          ),
        );
        await _activate(tester, controller, 'name');

        final boxFinder = find.ancestor(
          of: find.byType(EditableText),
          matching: find.byType(Container),
        );
        final boxRect = tester.getRect(boxFinder);
        final editableRect = tester.getRect(find.byType(EditableText));

        expect(boxRect.height, closeTo(28, 0.5));
        expect(editableRect.height, greaterThanOrEqualTo(22));
        expect(editableRect.top, greaterThanOrEqualTo(boxRect.top + 2));
        expect(editableRect.bottom, lessThanOrEqualTo(boxRect.bottom - 2));
        expect(editableRect.center.dy, closeTo(boxRect.center.dy, 1.5));
      },
    );

    testWidgets(
      'plain text editor does not double-pad when theme cellStyle has padding',
      (tester) async {
        final controller = MzTableController();
        addTearDown(controller.dispose);
        final items = [
          _Item('hello', DateTime(2026, 3, 7), done: false, status: 'open'),
        ];
        await tester.pumpWidget(
          WidgetsApp(
            color: const Color(0xFF000000),
            pageRouteBuilder: <T>(settings, builder) => PageRouteBuilder<T>(
              pageBuilder: (context, _, _) => builder(context),
            ),
            home: MzTableTheme(
              data: const MzTableThemeData(
                dataRowHeight: 42,
                cellStyle: MzCellStyle(
                  padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                ),
              ),
              child: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 400,
                  height: 200,
                  child: MzTable.builder(
                    rowCount: items.length,
                    rowKey: (row) => row,
                    columns: [
                      MzColumn(
                        id: 'name',
                        width: const MzColumnWidth.fixed(280),
                        text: (row) => items[row].name,
                        value: (row) => items[row].name,
                        editor: (context, cell, draft) => MzCellTextEditor(
                          cell: cell,
                          draft: draft,
                          style: const TextStyle(fontSize: 16, height: 1.4),
                        ),
                      ),
                    ],
                    controller: controller,
                    editing: MzTableEditing(onEdit: (e) => _write(items, e)),
                  ),
                ),
              ),
            ),
          ),
        );
        await _activate(tester, controller, 'name');

        final editorRect = tester.getRect(find.byType(MzCellTextEditor));
        final editableRect = tester.getRect(find.byType(EditableText));
        // Left edge matches single horizontal padding (12), not 24.
        expect(editableRect.left - editorRect.left, closeTo(12, 0.5));
        expect(editableRect.height, greaterThanOrEqualTo(22));
        expect(editableRect.center.dy, closeTo(editorRect.center.dy, 1.5));
      },
    );
  });
}
