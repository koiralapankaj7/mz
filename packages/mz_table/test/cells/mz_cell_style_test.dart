// Consolidated tests for cells/mz_cell_style_test.dart.

import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';

import '../support/edit_harness.dart';
import '../support/perf_harness.dart';
import '../support/table_harness.dart';
import '../support/value_semantics.dart';

// ---- core (mz_cell_style_test.dart) ----
// MzCellStyle, a cell's one look (a column's, a theme's, a table's or a
// conditional format's): its states resolve like a ButtonStyle's, and it
// compares, merges and lerps like a theme value.

const _red = Color(0xffff0000);
const _blue = Color(0xff0000ff);
const _green = Color(0xff00ff00);
const _grey = Color(0xff808080);
const _black = Color(0xff000000);
const _border = Border.fromBorderSide(BorderSide(color: _red));
const _ring = Border.fromBorderSide(BorderSide(color: _blue, width: 2));
const _radius = BorderRadius.all(Radius.circular(4));

MzTableStates _in(List<WidgetState> states) => MzTableStates(states);

// ---- paintedPaint (mz_cell_style_painted_paint_test.dart) ----
// Paint columns (MzColumn.paint, MzCellPaints) in the table.
//
// The 1:1 port of test/legacy/cells/mz_painted_cell_paint_test.dart (rows
// by index; the row is a RawMzTableRow, a value column's text is read
// from the row's laid-out texts, as the legacy cell painter's `text`).
// Its "icons" group pins the icon sprites, dropped by D8 (the stage-1
// bench: icon sprites are not ported).

const _bar = Color(0xff2196f3);

Future<void> _pumpBoxed(WidgetTester tester, Widget table) => tester.pumpWidget(
  MaterialApp(
    home: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 300,
        height: 200,
        child: MzTableTheme(
          data: const MzTableThemeData(dataRowHeight: 40),
          child: table,
        ),
      ),
    ),
  ),
);

class _RRectCanvas implements Canvas {
  _RRectCanvas(this._inner);
  final Canvas _inner;
  final rrects = <RRect>[];
  final colors = <Color>[];

  @override
  void drawRRect(RRect rrect, Paint paint) {
    rrects.add(rrect);
    colors.add(paint.color);
    _inner.drawRRect(rrect, paint);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

// ---- paintedRemount (mz_cell_style_painted_remount_test.dart) ----
// A setting that wraps the rows of the table differently (range
// selection, row reordering) builds the row of an open editor anew. The
// new editor takes the keyboard in the same frame: the focus manager would
// otherwise hand it back to the node its scope focused before (the
// table's), stranding the editor with its typed text.
//
// Ported from the legacy test/legacy/cells/mz_painted_cell_remount_test.dart.
// Contract changes, each from its clause: `write:` becomes `editable:`
// and `onEdit`, the app writes (blueprint 3); the cursor is a value
// (blueprint 2.8), the table taking the keyboard by a tap in place of
// `focusCell` and `home.requestFocus`. The last case's
// `activate(focus: false)` has no counterpart (FL-26: an editor code opens
// takes the focus), and a row gone mid-edit keeps the cursor's raw address
// (R21, §2.8; legacy cleared its active flag).
// The open edit is derived, never written back to the cursor (lead
// ruling on st4e, which replaces the st4d clear of the active flag).

class _Item {
  _Item(this.id, this.name, this.city);
  final int id;
  String name;
  String city;
}

List<MzColumnNode> _columns(List<_Item> items) => [
  MzColumn(
    id: 'name',
    width: const MzColumnWidth.fixed(120),
    text: (row) => items[row].name,
    editor: textEditor,
  ),
  MzColumn(
    id: 'city',
    width: const MzColumnWidth.fixed(120),
    text: (row) => items[row].city,
    editor: textEditor,
  ),
];

Widget _host({
  required MzTableController controller,
  required List<_Item> items,
  required MzEditMode editMode,
  bool range = false,
  bool reorder = false,
}) => Align(
  alignment: Alignment.topLeft,
  child: SizedBox(
    width: 600,
    height: 300,
    child: MzTable.builder(
      rowCount: items.length,
      rowKey: (row) => items[row].id,
      indexOfRowKey: (key) {
        final at = items.indexWhere((i) => i.id == key);
        return at < 0 ? null : at;
      },
      controller: controller,
      columns: _columns(items),
      itemExtent: editRowHeight,
      navigation: const MzTableNavigation.cells(),
      editing: MzTableEditing(
        mode: editMode,
        onEdit: onCommit((edit) {
          final item = items[edit.row];
          if (edit.columnId == 'name') {
            item.name = edit.value! as String;
          } else {
            item.city = edit.value! as String;
          }
        }, mode: editMode),
      ),
      selection: MzTableSelection.cells(range: range),
      rowReordering: reorder ? MzRowReordering(onReorder: (_) {}) : null,
    ),
  ),
);

EditableTextState _editor(WidgetTester tester) =>
    tester.state<EditableTextState>(find.byType(EditableText).first);

bool _focusInEditor(WidgetTester tester) =>
    find.byType(EditableText).evaluate().isNotEmpty &&
    _editor(tester).widget.focusNode.hasPrimaryFocus;

bool _isAt(MzTableController c, Object key, Object column) =>
    c.cursor.value?.rowKey == key && c.cursor.value?.column == column;

// ---- paintedTabEdit (mz_cell_style_painted_tab_edit_test.dart) ----
// Tab and Shift+Tab along an edit in a table that navigates cells move on
// to the next cell with an editor: a cell without one (painted text, a
// widget cell) mounts nothing to take the keyboard, so stopping there
// would leave the edit stuck on it with the focus on the table.
//
// Ported from the legacy test/legacy/cells/mz_painted_cell_tab_edit_test.dart.
// Contract changes, each from its clause:
//  * Blueprint 3: the columns have no `write`; code activates a cell
//    through the cursor (2.8), and the refused cells are the
//    navigation's `canActivate` (legacy's `cursor.canActivate`).
//  * D7: the choice editor is the table's own list (`MzCellChoiceEditor`),
//    found by its type where legacy asked the edit scope for the active
//    editor.

final List<int> _items = [for (var i = 0; i < 4; i++) i];

final _paintedTabEditColumns = <MzColumnNode>[
  MzColumn(id: 'id', width: const MzColumnWidth.fixed(60), text: (i) => '$i'),
  MzColumn(
    id: 'name',
    width: const MzColumnWidth.fixed(100),
    text: (i) => 'n$i',
    editor: textEditor,
  ),
  MzColumn(
    id: 'kind',
    width: const MzColumnWidth.fixed(100),
    type: MzColumnType.choice<String>(
      value: (i) => 'x',
      options: const ['x', 'y'],
      editable: true,
    ),
  ),
  MzColumn(
    id: 'city',
    width: const MzColumnWidth.fixed(80),
    text: (i) => 'c$i',
  ),
  MzColumn(
    id: 'stars',
    width: const MzColumnWidth.fixed(80),
    cellBuilder: (context, cell) => Text('*${cell.row}'),
  ),
  MzColumn(
    id: 'amount',
    width: const MzColumnWidth.fixed(100),
    text: (i) => '${i * 10}',
    parse: int.tryParse,
    editor: textEditor,
  ),
  MzColumn(
    id: 'note',
    width: const MzColumnWidth.fixed(80),
    text: (i) => 'n$i',
  ),
];

Future<MzTableController> _pump(
  WidgetTester tester, {
  required bool cellNavigation,
  MzEditMode editMode = MzEditMode.cell,
  TextDirection direction = TextDirection.ltr,
  bool Function(MzTableVicinity cell)? canActivate,
}) async {
  final controller = MzTableController();
  addTearDown(controller.dispose);
  await pumpApp(
    tester,
    Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 900,
        height: 300,
        child: MzTable.builder(
          rowCount: _items.length,
          rowKey: (i) => i,
          indexOfRowKey: (key) => key as int,
          controller: controller,
          columns: _paintedTabEditColumns,
          itemExtent: editRowHeight,
          navigation: cellNavigation
              ? MzTableNavigation.cells(canActivate: canActivate)
              : const MzTableNavigation.rows(),
          editing: MzTableEditing(mode: editMode),
        ),
      ),
    ),
    size: const Size(1000, 600),
    direction: direction,
  );
  return controller;
}

void _activate(MzTableController controller, int row, Object column) =>
    controller.cursor.value = MzCellPosition(
      row: row,
      rowKey: row,
      column: column,
      active: true,
    );

bool _paintedTabEditIsAt(
  MzTableController controller,
  int row,
  Object column,
) =>
    cellOf(controller.cursor.value) ==
    MzCellPosition(row: row, rowKey: row, column: column, active: true);

Future<void> _tab(WidgetTester tester, {bool shift = false}) async {
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
  await tester.sendKeyEvent(LogicalKeyboardKey.tab);
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
  await tester.pumpAndSettle();
}

Future<void> _key(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

/// Whether the primary focus is in the open choice editor.
bool _focusInChoice() {
  final context = FocusManager.instance.primaryFocus?.context;
  if (context == null) return false;
  var found = context.widget is MzCellChoiceEditor<String>;
  context.visitAncestorElements((e) {
    if (e.widget is MzCellChoiceEditor<String>) found = true;
    return !found;
  });
  return found;
}

bool _paintedTabEditFocusInEditor() {
  final focus = FocusManager.instance.primaryFocus;
  return focus?.context?.findAncestorWidgetOfExactType<EditableText>() !=
          null ||
      focus?.context?.widget is EditableText;
}

// ---- semantics (mz_cell_style_semantics_test.dart) ----
// MzCellSemantics, a value: its use is pinned by
// rows/mz_table_app_row_semantics_test.dart.

// ---- table (mz_cell_style_table_test.dart) ----
// MzTableStyle.cell on the table: a cell's look resolves with its own
// states. Hovered is the cell under the mouse, rowHovered every cell of
// the row under it (MzTableState.rowHovered), a disabled row's cells are
// never hovered, and a hover repaints the row without building it; a
// look that does not follow the hover repaints nothing as the mouse moves
// from cell to cell. Ported from
// legacy/cell_row/mz_cell_row_cell_style_test (MzCellRow and
// MzCellRowStyle are gone, D6): the row's rowHoverCellStates opt-in is the
// rowHovered state every hovered row's cells carry.

const _rest = Color(0xff101010);
const _hover = Color(0xff2040c0);
const _rowHover = Color(0xff20a040);
const _tableBorder = Color(0xffc02020);

/// Three columns of 100, a row of 30 under a 30 header.
Widget _table({
  MzCellStyle? Function(MzColumn column)? cell,
  MzRowStyle? Function(int index)? row,
  MzColumnStyleBuilder? column,
  MzCellPainter? painter,
  MzTableController? controller,
}) => Align(
  alignment: Alignment.topLeft,
  child: SizedBox(
    width: 300,
    height: 200,
    child: MzTable.builder(
      rowCount: 3,
      rowKey: (i) => i,
      itemExtent: 30,
      controller: controller,
      indexOfRowKey: (key) => key as int,
      selection: controller == null ? null : const MzTableSelection.cells(),
      columns: [
        for (final id in ['a', 'b', 'c'])
          MzColumn(
            id: id,
            width: const MzColumnWidth.fixed(100),
            text: (i) => '$id$i',
          ),
      ],
      style: MzTableStyle(
        cell: cell,
        row: row,
        column: column,
        painter: painter,
      ),
    ),
  ),
);

/// The middle of cell [column] (0 to 2) of data row [row].
Offset _at(WidgetTester tester, int row, int column) {
  final rect = tester.getRect(dataRow(row));
  return Offset(rect.left + column * 100 + 50, rect.center.dy);
}

/// The fills the data row [row] paints, by color, cell by cell: the
/// color of each rect it fills in place of a cell (other rects left out).
List<Color> _fills(WidgetTester tester, int row) {
  final fills = <Color>[];
  expect(
    tester.renderObject(dataRow(row)),
    paints..everything((method, args) {
      if (method == #drawRect &&
          args.length == 2 &&
          args[0] is Rect &&
          (args[0] as Rect).width == 100 &&
          args[1] is Paint &&
          (args[1] as Paint).style == PaintingStyle.fill) {
        fills.add(Color((args[1] as Paint).color.toARGB32()));
      }
      return true;
    }),
  );
  return fills;
}

/// The stroked rects the data row [row] paints (cell borders), by color.
List<Color> _strokes(WidgetTester tester, int row) {
  final strokes = <Color>[];
  expect(
    tester.renderObject(dataRow(row)),
    paints..everything((method, args) {
      if (method == #drawRect &&
          args.length == 2 &&
          args[1] is Paint &&
          (args[1] as Paint).style == PaintingStyle.stroke) {
        strokes.add(Color((args[1] as Paint).color.toARGB32()));
      }
      return true;
    }),
  );
  return strokes;
}

const _hoverLook = MzCellStyle(
  background: WidgetStateMapper({
    WidgetState.hovered: _hover,
    MzTableState.rowHovered: _rowHover,
    WidgetState.any: _rest,
  }),
);

void main() {
  group('core', () {
    group('MzCellStyle.from', () {
      final style = MzCellStyle.from(
        background: _red,
        hoveredBackground: _blue,
        focusedBackground: _green,
        selectedBackground: _grey,
        disabledBackground: _black,
        border: _border,
        focusedBorder: _ring,
      );

      test('resolves disabled, selected, focused, hovered, then rest', () {
        Color? at(List<WidgetState> states) =>
            style.background!.resolve(_in(states));
        expect(at([]), _red);
        expect(at([WidgetState.hovered]), _blue);
        expect(at([WidgetState.focused, WidgetState.hovered]), _green);
        expect(at([WidgetState.selected, WidgetState.focused]), _grey);
        expect(at([WidgetState.disabled, WidgetState.selected]), _black);
        expect(style.border!.resolve(MzTableStates.none), _border);
        expect(style.border!.resolve(_in([WidgetState.focused])), _ring);
      });

      test(
        'leaves a selected or focused look it is not given to the table',
        () {
          final plain = MzCellStyle.from(background: _red, border: _border);
          expect(
            plain.background!.resolve(_in([WidgetState.selected])),
            isNull,
          );
          expect(plain.background!.resolve(_in([WidgetState.focused])), isNull);
          expect(plain.background!.resolve(_in([WidgetState.hovered])), _red);
          expect(plain.border!.resolve(_in([WidgetState.focused])), isNull);
          expect(MzCellStyle.from().background, isNull);
          expect(MzCellStyle.from().border, isNull);
        },
      );

      test('a hover follows only a look that changes with it', () {
        expect(MzCellStyle.from(background: _red).followsHover, isFalse);
        expect(
          MzCellStyle.from(
            background: _red,
            hoveredBackground: _blue,
          ).followsHover,
          isTrue,
        );
        expect(
          MzCellStyle.from(cursor: SystemMouseCursors.click).followsHover,
          isTrue,
        );
        expect(MzCellStyle.from(background: _red).paints, isTrue);
        expect(MzCellStyle.from(padding: EdgeInsets.zero).paints, isFalse);
      });
    });

    group('MzCellStyle', () {
      test('compares by value, one field at a time', () {
        final base = MzCellStyle.from(
          background: _red,
          padding: const EdgeInsets.all(4),
        );
        expectValueSemantics(
          base,
          MzCellStyle.from(background: _red, padding: const EdgeInsets.all(4)),
          changed: {
            'background': base.copyWith(
              background: const WidgetStatePropertyAll(_blue),
            ),
            'gradient': base.copyWith(
              gradient: const LinearGradient(colors: [_red, _blue]),
            ),
            'border': base.copyWith(
              border: const WidgetStatePropertyAll(_border),
            ),
            'borderRadius': base.copyWith(borderRadius: _radius),
            'textStyle': base.copyWith(
              textStyle: const WidgetStatePropertyAll(TextStyle(color: _red)),
            ),
            'cursor': base.copyWith(
              cursor: const WidgetStatePropertyAll(SystemMouseCursors.click),
            ),
            'padding': base.copyWith(padding: const EdgeInsets.all(8)),
            'alignment': base.copyWith(alignment: Alignment.centerRight),
          },
        );
      });

      test('merge answers with the other style first, state by state', () {
        const base = MzCellStyle(
          background: WidgetStatePropertyAll(_red),
          border: WidgetStatePropertyAll(_border),
          textStyle: WidgetStatePropertyAll(
            TextStyle(fontSize: 12, color: _red),
          ),
        );
        expect(base.merge(null), same(base));
        final merged = base.merge(
          const MzCellStyle(
            background: WidgetStateProperty.fromMap({
              WidgetState.hovered: _blue,
            }),
            borderRadius: _radius,
            textStyle: WidgetStatePropertyAll(TextStyle(color: _blue)),
            cursor: WidgetStatePropertyAll(SystemMouseCursors.text),
          ),
        );
        final hovered = _in([WidgetState.hovered]);
        expect(merged.background!.resolve(hovered), _blue);
        // Where the other answers null, this style's answer stands.
        expect(merged.background!.resolve(MzTableStates.none), _red);
        expect(merged.border!.resolve(hovered), _border);
        expect(merged.borderRadius, _radius);
        expect(
          merged.textStyle!.resolve(MzTableStates.none),
          const TextStyle(fontSize: 12, color: _blue),
        );
        expect(
          merged.cursor!.resolve(MzTableStates.none),
          SystemMouseCursors.text,
        );
      });

      test('lerp keeps its ends and blends between them', () {
        final a = MzCellStyle.from(
          background: _red,
          cursor: SystemMouseCursors.click,
        );
        final b = MzCellStyle.from(
          background: _blue,
          cursor: SystemMouseCursors.text,
        );
        expect(MzCellStyle.lerp(a, b, 0), same(a));
        expect(MzCellStyle.lerp(a, b, 1), same(b));
        expect(MzCellStyle.lerp(a, a, 0.5), same(a));
        final half = MzCellStyle.lerp(a, b, 0.5)!;
        expect(
          half.background!.resolve(MzTableStates.none),
          Color.lerp(_red, _blue, 0.5),
        );
        expect(
          half.cursor!.resolve(MzTableStates.none),
          SystemMouseCursors.text,
        );
        expect(
          MzCellStyle.lerp(a, b, 0.25)!.cursor!.resolve(MzTableStates.none),
          SystemMouseCursors.click,
        );
        expect(MzCellStyle.lerp(null, null, 0.5), isNull);
      });

      test('lists its set fields', () {
        final style = MzCellStyle.from(background: _red, borderRadius: _radius);
        final builder = DiagnosticPropertiesBuilder();
        style.debugFillProperties(builder);
        expect(
          [
            for (final p in builder.properties)
              if (!p.isFiltered(DiagnosticLevel.info)) p.name,
          ],
          ['background', 'borderRadius'],
        );
      });
    });
  });
  group('paintedPaint', () {
    testWidgets('paint columns draw in the row without widgets', (
      tester,
    ) async {
      final painted = <(int, Rect)>[];
      final tableColumns = <MzColumnNode>[
        MzColumn(
          id: 'name',
          width: const MzColumnWidth.fixed(100),
          text: (i) => 'n$i',
        ),
        MzColumn(
          id: 'done',
          width: const MzColumnWidth.fixed(100),
          paint: (canvas, rect, i) {
            painted.add((i, rect));
            canvas.drawRect(rect.deflate(4), Paint()..color = _bar);
          },
        ),
        MzColumn(
          id: 'progress',
          width: const MzColumnWidth.fixed(100),
          paint: MzCellPaints.progress((i) => i / 10),
          text: (i) => '${i * 10}%',
        ),
      ];
      await _pumpBoxed(
        tester,
        MzTable.builder(rowCount: 3, columns: tableColumns),
      );
      expect(find.byType(LinearProgressIndicator), findsNothing);
      // Cell rects are row-local: second column, full row height.
      final row1 = painted.firstWhere((p) => p.$1 == 1).$2;
      expect((row1.left, row1.width, row1.height), (100.0, 100.0, 40.0));
      // Row 1 is at 10%.
      final firstRow = tester.renderObject(dataRow(1));
      expect(
        firstRow,
        paints
          ..rect(rect: const Rect.fromLTRB(104, 4, 196, 36), color: _bar)
          ..rrect()
          ..rrect(color: _bar),
      );
    });

    // The table always windows its columns (there is no off switch); the
    // three columns fill the 300 px view, so all of them build.
    testWidgets('paint and value columns draw without column windowing', (
      tester,
    ) async {
      final painted = <int>[];
      final tableColumns = <MzColumnNode>[
        MzColumn(
          id: 'name',
          width: const MzColumnWidth.fixed(100),
          text: (i) => 'n$i',
        ),
        MzColumn(
          id: 'done',
          width: const MzColumnWidth.fixed(100),
          paint: (canvas, rect, i) => painted.add(i),
        ),
        MzColumn(
          id: 'double',
          width: const MzColumnWidth.fixed(100),
          value: (i) => i * 2,
        ),
      ];
      await _pumpBoxed(
        tester,
        MzTable.builder(rowCount: 3, columns: tableColumns),
      );
      expect(painted, containsAll([0, 1, 2]));
      final row = renderRow(tester, dataRow(2));
      expect(row.debugCellTexts['double'], '4');
      // Text columns are painted: a cell is a widget only with a
      // cellBuilder.
      expect(row.debugCellTexts['name'], 'n2');
      expect(find.byType(RichText), findsNothing);
    });

    test('progress clamps its value', () {
      // The rounded rects it draws: the track, then the bar.
      // Row r's value is values[r].
      const values = [4.0, -1.0, 0.5];
      List<Rect> drawn(double value) {
        final recorder = ui.PictureRecorder();
        final canvas = _RRectCanvas(Canvas(recorder));
        MzCellPaints.progress((r) => values[r])(
          canvas,
          Offset.zero & const Size(100, 40),
          values.indexOf(value),
        );
        recorder.endRecording().dispose();
        return [for (final r in canvas.rrects) r.outerRect];
      }

      // Past 1: the bar fills the track (100 less 8 + 8 padding), no more.
      final over = drawn(4);
      expect(over, hasLength(2));
      expect(over[1], over[0]);
      expect(over[0].width, 84);
      // Below 0: the track only.
      expect(drawn(-1), hasLength(1));
      expect(drawn(0.5)[1].width, 42);
    });

    test("progress's default track is its bar's color, faint", () {
      // A fixed black track vanished on dark rows.
      final recorder = ui.PictureRecorder();
      final canvas = _RRectCanvas(Canvas(recorder));
      const color = Color(0xff80cbc4);
      MzCellPaints.progress((r) => 0.5, color: color)(
        canvas,
        Offset.zero & const Size(100, 40),
        0,
      );
      recorder.endRecording();
      expect(canvas.colors.first, isSameColorAs(color.withValues(alpha: 0.24)));
      expect(canvas.colors.last, isSameColorAs(color));
    });

    test('progress fills from the start side of its text direction', () {
      Rect fillOf(TextDirection direction) {
        final recorder = ui.PictureRecorder();
        final canvas = _RRectCanvas(Canvas(recorder));
        MzCellPaints.progress(
          (r) => 0.25,
          padding: EdgeInsets.zero,
          textDirection: direction,
        )(canvas, Offset.zero & const Size(100, 40), 0);
        recorder.endRecording();
        return canvas.rrects.last.outerRect;
      }

      expect(fillOf(TextDirection.ltr).left, 0);
      expect(fillOf(TextDirection.ltr).right, 25);
      expect(fillOf(TextDirection.rtl).left, 75);
      expect(fillOf(TextDirection.rtl).right, 100);
    });
  });
  group('paintedRemount', () {
    for (final mode in MzEditMode.values) {
      for (final flip in ['range', 'reorder']) {
        testWidgets(
          '${mode.name} edit: a $flip flip keeps the editor focused',
          (tester) async {
            final controller = MzTableController();
            addTearDown(controller.dispose);
            final items = [for (var i = 0; i < 4; i++) _Item(i, 'n$i', 'c$i')];
            Widget host({bool on = false}) => _host(
              controller: controller,
              items: items,
              editMode: mode,
              range: flip == 'range' && on,
              reorder: flip == 'reorder' && on,
            );
            await pumpApp(tester, host());
            // The table holds the keyboard first (its scope remembers it), then
            // Enter opens the editor of the focused cell.
            await tapCell(tester, 1, 'name');
            await tester.pumpAndSettle();
            expect(_isAt(controller, items[1].id, 'name'), isTrue);
            await tester.sendKeyEvent(LogicalKeyboardKey.enter);
            await tester.pumpAndSettle();
            expect(_focusInEditor(tester), isTrue, reason: '$primaryFocus');
            await tester.enterText(find.byType(EditableText).first, 'Zed');
            await tester.pump();

            await pumpApp(tester, host(on: true));
            expect(_focusInEditor(tester), isTrue, reason: '$primaryFocus');
            expect(_editor(tester).widget.controller.text, 'Zed');
            expect(_isAt(controller, items[1].id, 'name'), isTrue);
            // The keys reach the editor: Tab moves the edit on.
            await tester.sendKeyEvent(LogicalKeyboardKey.tab);
            await tester.pumpAndSettle();
            expect(_isAt(controller, items[1].id, 'city'), isTrue);
            expect(_focusInEditor(tester), isTrue, reason: '$primaryFocus');
            if (mode == MzEditMode.cell) expect(items[1].name, 'Zed');

            // And back.
            await pumpApp(tester, host());
            expect(_focusInEditor(tester), isTrue, reason: '$primaryFocus');
            expect(_isAt(controller, items[1].id, 'city'), isTrue);
          },
        );
      }
    }

    testWidgets('an editor whose row goes leaves no focus request behind', (
      tester,
    ) async {
      final controller = MzTableController();
      addTearDown(controller.dispose);
      final items = [for (var i = 0; i < 4; i++) _Item(i, 'n$i', 'c$i')];
      Widget host(List<_Item> shown) => _host(
        controller: controller,
        items: shown,
        editMode: MzEditMode.cell,
      );
      await pumpApp(tester, host(items));
      await tapCell(tester, 1, 'name');
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(_focusInEditor(tester), isTrue);
      // New data without the edited row ends the edit.
      await pumpApp(tester, host([items[0], items[2], items[3]]));
      await tester.pumpAndSettle();
      // R21 (§2.8, as a hidden column's): the cursor keeps its raw address
      // (legacy cleared its active flag); no row shows it, so no editor.
      expect(controller.cursor.value?.rowKey, items[1].id);
      expect(find.byType(EditableText), findsNothing);
      expect(_focusInEditor(tester), isFalse);
    });
  });
  group('paintedTabEdit', () {
    for (final mode in MzEditMode.values) {
      testWidgets('${mode.name} edit: Tab passes the cells without an editor', (
        tester,
      ) async {
        final controller = await _pump(
          tester,
          cellNavigation: true,
          editMode: mode,
        );
        _activate(controller, 1, 'name');
        await tester.pumpAndSettle();
        await _tab(tester);
        expect(_paintedTabEditIsAt(controller, 1, 'kind'), isTrue);
        // Past City (painted) and Stars (a widget cell) to Amount.
        await _tab(tester);
        expect(_paintedTabEditIsAt(controller, 1, 'amount'), isTrue);
        expect(
          _paintedTabEditFocusInEditor(),
          isTrue,
          reason: '${FocusManager.instance.primaryFocus}',
        );
        // Past Note: a cell edit goes on to the next row's first editor, a
        // row edit wraps to its own.
        await _tab(tester);
        final next = mode == MzEditMode.row ? 1 : 2;
        expect(_paintedTabEditIsAt(controller, next, 'name'), isTrue);
        expect(_paintedTabEditFocusInEditor(), isTrue);
        // Shift+Tab back past ID onto the previous editor.
        await _tab(tester, shift: true);
        expect(_paintedTabEditIsAt(controller, 1, 'amount'), isTrue);
        await _tab(tester, shift: true);
        expect(_paintedTabEditIsAt(controller, 1, 'kind'), isTrue);
        // Escape ends the edit on the cell it reached.
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(
          cellOf(controller.cursor.value),
          const MzCellPosition(row: 1, rowKey: 1, column: 'kind'),
        );
        expect(_paintedTabEditFocusInEditor() || _focusInChoice(), isFalse);
      });
    }

    testWidgets('cell edit: Shift+Tab from the first editor goes to the '
        'previous row', (tester) async {
      final controller = await _pump(tester, cellNavigation: true);
      _activate(controller, 2, 'name');
      await tester.pumpAndSettle();
      await _tab(tester, shift: true);
      expect(_paintedTabEditIsAt(controller, 1, 'amount'), isTrue);
      expect(_paintedTabEditFocusInEditor(), isTrue);
    });

    // One Tab rule for both navigations: without cell navigation too, Tab
    // goes on to the next cell with an editor (past City, which has none).
    testWidgets('without cell navigation Tab passes the cells without an '
        'editor too', (tester) async {
      final controller = await _pump(tester, cellNavigation: false);
      _activate(controller, 1, 'name');
      await tester.pumpAndSettle();
      await _tab(tester);
      expect(_paintedTabEditIsAt(controller, 1, 'kind'), isTrue);
      await _tab(tester);
      expect(_paintedTabEditIsAt(controller, 1, 'amount'), isTrue);
      expect(_paintedTabEditFocusInEditor(), isTrue);
    });

    // An arrow on an editor that has no caret (a picker, a checkbox) moves
    // the edit along the row as Tab does; Up and Down in a row edit stay in
    // the row.
    for (final mode in MzEditMode.values) {
      testWidgets('${mode.name} edit: arrows on a picker move along the row', (
        tester,
      ) async {
        final controller = await _pump(
          tester,
          cellNavigation: true,
          editMode: mode,
        );
        _activate(controller, 1, 'name');
        await tester.pumpAndSettle();
        await _tab(tester);
        expect(_paintedTabEditIsAt(controller, 1, 'kind'), isTrue);
        expect(
          _focusInChoice(),
          isTrue,
          reason: '${FocusManager.instance.primaryFocus}',
        );
        // Past City and Stars (no editor) to Amount.
        await _key(tester, LogicalKeyboardKey.arrowRight);
        expect(_paintedTabEditIsAt(controller, 1, 'amount'), isTrue);
        expect(_paintedTabEditFocusInEditor(), isTrue);
        // A text editor keeps its arrows: the caret moves, the edit stays.
        await _key(tester, LogicalKeyboardKey.arrowLeft);
        expect(_paintedTabEditIsAt(controller, 1, 'amount'), isTrue);
        expect(_paintedTabEditFocusInEditor(), isTrue);
        await _tab(tester, shift: true);
        expect(_paintedTabEditIsAt(controller, 1, 'kind'), isTrue);
        await _key(tester, LogicalKeyboardKey.arrowLeft);
        expect(_paintedTabEditIsAt(controller, 1, 'name'), isTrue);
        expect(_paintedTabEditFocusInEditor(), isTrue);
        await _tab(tester);
        // Up and Down: a cell edit moves to the next row, a row edit stays.
        await _key(tester, LogicalKeyboardKey.arrowDown);
        final row = mode == MzEditMode.row ? 1 : 2;
        expect(_paintedTabEditIsAt(controller, row, 'kind'), isTrue);
        expect(
          _focusInChoice(),
          isTrue,
          reason: '${FocusManager.instance.primaryFocus}',
        );
        await _key(tester, LogicalKeyboardKey.arrowUp);
        expect(_paintedTabEditIsAt(controller, 1, 'kind'), isTrue);
        expect(
          _focusInChoice(),
          isTrue,
          reason: '${FocusManager.instance.primaryFocus}',
        );
      });
    }

    testWidgets('right to left, Left on a picker moves on to the next cell', (
      tester,
    ) async {
      final controller = await _pump(
        tester,
        cellNavigation: true,
        direction: TextDirection.rtl,
      );
      _activate(controller, 1, 'name');
      await tester.pumpAndSettle();
      await _tab(tester);
      await _key(tester, LogicalKeyboardKey.arrowLeft);
      expect(_paintedTabEditIsAt(controller, 1, 'amount'), isTrue);
      await _tab(tester, shift: true);
      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(_paintedTabEditIsAt(controller, 1, 'name'), isTrue);
    });

    testWidgets('an arrow at the end of the row keeps the edit and the focus', (
      tester,
    ) async {
      // Amount refused: Kind is the row's last stop.
      final controller = await _pump(
        tester,
        cellNavigation: true,
        canActivate: (cell) => cell.column != 'amount',
      );
      _activate(controller, 1, 'name');
      await tester.pumpAndSettle();
      await _tab(tester);
      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(_paintedTabEditIsAt(controller, 1, 'kind'), isTrue);
      expect(
        _focusInChoice(),
        isTrue,
        reason: '${FocusManager.instance.primaryFocus}',
      );
    });
  });
  group('semantics', () {
    test('MzCellSemantics compares by value', () {
      void tap() {}
      const action = CustomSemanticsAction(label: 'Edit');
      expect(
        MzCellSemantics(selected: true, actions: {action: tap}),
        MzCellSemantics(selected: true, actions: {action: tap}),
      );
      expect(
        MzCellSemantics(selected: true, actions: {action: tap}).hashCode,
        MzCellSemantics(selected: true, actions: {action: tap}).hashCode,
      );
      expect(
        const MzCellSemantics(enabled: false),
        isNot(const MzCellSemantics(enabled: true)),
      );
    });
  });
  group('table', () {
    late TestGesture mouse;
    Future<void> hover(WidgetTester tester, Offset at) async {
      await mouse.moveTo(at);
      await tester.pump();
    }

    Future<void> addMouse(WidgetTester tester) async {
      mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: Offset.zero);
    }

    testWidgets('the cell under the mouse is hovered, the rest of its row '
        'rowHovered, without a row build', (tester) async {
      await pumpApp(tester, _table(cell: (_) => _hoverLook));
      await addMouse(tester);
      expect(_fills(tester, 1), [_rest, _rest, _rest]);
      final p = await measureFrame(
        tester,
        () => hover(tester, _at(tester, 1, 1)),
        rows: tableRows,
      );
      expect(p.rowBuilds, 0);
      expect(_fills(tester, 1), [_rowHover, _hover, _rowHover]);
      expect(_fills(tester, 0), [_rest, _rest, _rest]);
      // Another cell of the row: the hover moves with the mouse.
      final q = await measureFrame(
        tester,
        () => hover(tester, _at(tester, 1, 2)),
        rows: tableRows,
      );
      expect(q.rowBuilds, 0);
      expect(_fills(tester, 1), [_rowHover, _rowHover, _hover]);
      // The mouse leaves the row: every cell rests.
      await hover(tester, _at(tester, 0, 0));
      expect(_fills(tester, 1), [_rest, _rest, _rest]);
    });

    testWidgets('a state border draws around the hovered cell', (tester) async {
      await pumpApp(
        tester,
        _table(
          cell: (_) => MzCellStyle(
            border: WidgetStateProperty.fromMap({
              WidgetState.hovered: Border.all(color: _tableBorder),
            }),
          ),
        ),
      );
      await addMouse(tester);
      expect(_strokes(tester, 0), isEmpty);
      await hover(tester, _at(tester, 0, 1));
      expect(_strokes(tester, 0), [_tableBorder]);
    });

    testWidgets('a disabled row is rowHovered, never hovered', (tester) async {
      await pumpApp(
        tester,
        _table(
          cell: (_) => _hoverLook,
          row: (index) => index == 1 ? const MzRowStyle(enabled: false) : null,
        ),
      );
      await addMouse(tester);
      await hover(tester, _at(tester, 1, 1));
      expect(_fills(tester, 1), [_rowHover, _rowHover, _rowHover]);
    });

    testWidgets('a look that does not follow the hover repaints nothing from '
        'cell to cell', (tester) async {
      await pumpApp(
        tester,
        _table(cell: (_) => MzCellStyle.from(background: _rest)),
      );
      await addMouse(tester);
      await hover(tester, _at(tester, 1, 0));
      final p = await measureFrame(
        tester,
        () => hover(tester, _at(tester, 1, 2)),
        rows: tableRows,
      );
      expect(p.builds, 0);
      expect(p.paints, 0);
    });

    testWidgets('the cells of a highlighted column are columnHighlighted', (
      tester,
    ) async {
      await pumpApp(
        tester,
        _table(
          cell: (_) => const MzCellStyle(
            background: WidgetStateMapper({
              MzTableState.columnHighlighted: _hover,
              WidgetState.any: _rest,
            }),
          ),
          column: (id) => id == 'b'
              ? const MzColumnStyle(
                  highlighted: true,
                  decoration: WidgetStatePropertyAll(
                    MzRowDecoration(color: _tableBorder),
                  ),
                )
              : null,
        ),
      );
      expect(_fills(tester, 0), containsAllInOrder([_rest, _hover, _rest]));
      expect(_fills(tester, 2), containsAllInOrder([_rest, _hover, _rest]));
    });

    testWidgets("a range's cells are selected: a look of that state hides the "
        "table's fill, one that answers null keeps it", (tester) async {
      final controller = MzTableController();
      addTearDown(controller.dispose);
      await pumpApp(
        tester,
        _table(
          controller: controller,
          cell: (column) => column.id == 'a'
              ? const MzCellStyle(
                  background: WidgetStateMapper({WidgetState.selected: _hover}),
                )
              : null,
        ),
      );
      controller.range.setRange(const MzCellRange(1, 'a', 1, 'b'));
      await tester.pump();
      // a: its own selected look, no table fill; b: the table's fill.
      final fills = _fills(tester, 1);
      expect(fills, hasLength(2));
      expect(fills.first, _hover);
      expect(fills.last, isNot(_hover));
      expect(_fills(tester, 0), isEmpty);
    });

    testWidgets('a style is asked once per column as the row lays out, and '
        'not again as the mouse moves', (tester) async {
      final calls = <Object>[];
      await pumpApp(
        tester,
        _table(
          cell: (column) {
            calls.add(column.id);
            return _hoverLook;
          },
        ),
      );
      await addMouse(tester);
      expect(calls.where((id) => id == 'a').length, lessThanOrEqualTo(4));
      calls.clear();
      await hover(tester, _at(tester, 1, 0));
      await hover(tester, _at(tester, 1, 2));
      await hover(tester, _at(tester, 2, 1));
      expect(calls, isEmpty);
    });

    testWidgets('a new style resolves the looks again', (tester) async {
      await pumpApp(
        tester,
        _table(cell: (_) => MzCellStyle.from(background: _rest)),
      );
      expect(_fills(tester, 0), [_rest, _rest, _rest]);
      await pumpApp(
        tester,
        _table(cell: (_) => MzCellStyle.from(background: _hover)),
      );
      expect(_fills(tester, 0), [_hover, _hover, _hover]);
    });

    testWidgets(
      'MzTableStyle.painter repaints on horizontal hover across cells of the '
      'same row without per-cell hover styles',
      (tester) async {
        final hoveredByCol = <Object, bool>{};
        var row0Paints = 0;
        await pumpApp(
          tester,
          _table(
            painter: (canvas, rect, details) {
              final isHovered = details.states.contains(WidgetState.hovered);
              if (details.row == 0) {
                if (details.column.id == 'a') row0Paints++;
                hoveredByCol[details.column.id] = isHovered;
              }
              canvas.drawRect(
                rect,
                Paint()..color = isHovered ? _hover : _rest,
              );
              return true;
            },
          ),
        );
        await addMouse(tester);

        await hover(tester, _at(tester, 0, 0));
        expect(hoveredByCol['a'], isTrue);
        expect(hoveredByCol['b'], isFalse);

        hoveredByCol.clear();
        final paintsBefore = row0Paints;
        await hover(tester, _at(tester, 0, 1));
        expect(row0Paints, greaterThan(paintsBefore));
        expect(hoveredByCol['a'], isFalse);
        expect(hoveredByCol['b'], isTrue);
        expect(_fills(tester, 0), [_rest, _hover, _rest]);
      },
    );

    test('MzCellPaints.progress guards NaN/infinity/non-positive thickness and MzCellStyle.followsHover checks textStyle & selected+hovered', () {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      for (final value in [
        double.nan,
        double.infinity,
        double.negativeInfinity,
        -0.5,
        0.0,
      ]) {
        MzCellPaints.progress((_) => value)(
          canvas,
          const Rect.fromLTWH(0, 0, 100, 20),
          0,
        );
      }
      for (final thickness in [0.0, -4.0, double.nan, double.infinity]) {
        MzCellPaints.progress((_) => 0.5, thickness: thickness)(
          canvas,
          const Rect.fromLTWH(0, 0, 100, 20),
          0,
        );
      }
      MzCellPaints.progress((_) => 0.5)(
        canvas,
        const Rect.fromLTWH(0, 0, 4, 20),
        0,
      );
      recorder.endRecording().dispose();

      final hoverText = MzCellStyle(
        textStyle: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.hovered)
              ? const TextStyle(fontWeight: FontWeight.bold)
              : null,
        ),
      );
      expect(hoverText.followsHover, isTrue);

      final selectedHoverBg = MzCellStyle(
        background: WidgetStateProperty.resolveWith(
          (s) =>
              s.contains(WidgetState.selected) &&
                  s.contains(WidgetState.hovered)
              ? Colors.amber
              : null,
        ),
      );
      expect(selectedHoverBg.followsHover, isTrue);

      const s1 = MzCellStyle(padding: EdgeInsets.all(4));
      const s2 = MzCellStyle(padding: EdgeInsets.all(4));
      expect(s1.hashCode, s2.hashCode);
      const c1 = MzColumnStyle(highlighted: true);
      const c2 = MzColumnStyle(highlighted: true);
      expect(c1.hashCode, c2.hashCode);
      const a1 = MzCellStyle(
        background: WidgetStatePropertyAll(Colors.red),
        border: WidgetStatePropertyAll(Border()),
        borderRadius: BorderRadius.all(Radius.circular(4)),
        textStyle: WidgetStatePropertyAll(TextStyle(fontSize: 12)),
        cursor: WidgetStatePropertyAll(SystemMouseCursors.click),
      );
      expect(a1.hashCode, isA<int>());
    });

    group('MzCellStyle.inputField & editableCellStyle (0.3.0)', () {
      test(
        'inputField resolves resting/hover fill, border, radius and cursor',
        () {
          final empty = MzCellStyle.inputField();
          expect(empty.background, isNull);
          expect(empty.border, isNull);
          expect(
            empty.cursor?.resolve(MzTableStates.none),
            SystemMouseCursors.text,
          );
          expect(MzCellStyle.inputField().cursor, isNotNull);
          expect(MzCellStyle.inputField(cursor: null).cursor, isNull);

          final styled = MzCellStyle.inputField(
            fillColor: _grey,
            hoverFillColor: _green,
            borderColor: _red,
            hoverBorderColor: _blue,
            borderRadius: _radius,
            borderWidth: 2,
          );
          expect(styled.paints, isTrue);
          expect(styled.followsHover, isTrue);
          expect(styled.borderRadius, _radius);
          expect(styled.background?.resolve(MzTableStates.none), _grey);
          expect(
            styled.background?.resolve(_in([WidgetState.hovered])),
            _green,
          );
          expect(
            (styled.border?.resolve(MzTableStates.none) as Border?)?.top,
            const BorderSide(color: _red, width: 2),
          );
          expect(
            (styled.border?.resolve(
              _in([WidgetState.hovered]),
            ) as Border?)?.top,
            const BorderSide(color: _blue, width: 2),
          );
        },
      );

      testWidgets(
        'paints editableCellStyle on enabled editable cells only, updates on '
        'hover with text cursor, hides while editing, and paints gradient',
        (tester) async {
          final ctrl = MzTableController();
          addTearDown(ctrl.dispose);
          MzCellStyle? editStyle = MzCellStyle.inputField(
            fillColor: _grey,
            hoverFillColor: _green,
            borderColor: _black,
            hoverBorderColor: _blue,
            borderRadius: _radius,
          );
          late StateSetter rebuild;

          await tester.pumpWidget(
            MaterialApp(
              home: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 360,
                  height: 200,
                  child: StatefulBuilder(
                    builder: (context, setState) {
                      rebuild = setState;
                      return MzTableTheme(
                        data: MzTableThemeData(
                          dataRowHeight: 40,
                          cellTheme: MzTableCellThemeData(
                            editableCellStyle: editStyle,
                            editableCellInset: const EdgeInsets.all(3),
                          ),
                        ),
                        child: MzTable.builder(
                          rowCount: 2,
                          rowKey: (i) => i,
                          controller: ctrl,
                          navigation: const MzTableNavigation.cells(),
                          editing: MzTableEditing(onEdit: (_) {}),
                          columns: [
                            MzColumn(
                              id: 'edit',
                              title: 'Edit',
                              width: const MzColumnWidth.fixed(100),
                              text: (i) => 'e$i',
                              editor: (_, _, _) => const SizedBox.expand(),
                            ),
                            MzColumn(
                              id: 'ro',
                              title: 'RO',
                              width: const MzColumnWidth.fixed(100),
                              text: (i) => 'r$i',
                            ),
                            MzColumn(
                              id: 'dis',
                              title: 'Dis',
                              width: const MzColumnWidth.fixed(100),
                              text: (i) => 'd$i',
                              enabledOf: (_) => false,
                              editor: textEditor,
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          );

          // At rest: editable cell paints _grey rrect; read-only & disabled do
          // not.
          final row0 = dataRow(0);
          expect(
            row0,
            paints
              ..rrect(color: _grey)
              ..drrect(color: _black),
          );

          // Hover editable cell: repaints with hover fill/border + text cursor.
          final mouse = await tester.createGesture(
            kind: PointerDeviceKind.mouse,
          );
          addTearDown(mouse.removePointer);
          await mouse.addPointer(location: cellCenterOf(tester, 0, 'edit'));
          await tester.pump();
          expect(
            RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
            SystemMouseCursors.text,
          );
          expect(
            row0,
            paints
              ..rrect(color: _green)
              ..drrect(color: _blue),
          );

          // Moving to read-only cell on the same row repaints back to rest and
          // drops text cursor.
          await mouse.moveTo(cellCenterOf(tester, 0, 'ro'));
          await tester.pump();
          expect(
            RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
            isNot(SystemMouseCursors.text),
          );
          expect(row0, paints..rrect(color: _grey));

          // Gradient branch on editableCellStyle paints cleanly.
          rebuild(() {
            editStyle = const MzCellStyle(
              gradient: LinearGradient(colors: [_red, _blue]),
            );
          });
          await tester.pump();
          expect(row0, paints..rect());

          // Opening editor on (0, 'edit') hides the resting affordance.
          rebuild(() {
            editStyle = MzCellStyle.inputField(fillColor: _grey);
          });
          await tester.pump();
          ctrl.cursor.value = const MzCellPosition(
            row: 0,
            rowKey: 0,
            column: 'edit',
            active: true,
          );
          await tester.pump();
          await tester.pump();
          expect(row0, isNot(paints..rect(color: _grey)));
          ctrl.endEdit(cancel: true);
          await tester.pump();

          // Underlined inputField with disabled colors, padding, textStyle, and
          // top-rounded fill paints cleanly without uniform-border assertion.
          final underlined = MzCellStyle.inputField(
            fillColor: _grey,
            hoverFillColor: _green,
            disabledFillColor: _red,
            borderColor: _black,
            hoverBorderColor: _blue,
            disabledBorderColor: _red,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(4),
              topRight: Radius.circular(4),
            ),
            borderWidth: 2,
            underlined: true,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            textStyle: const TextStyle(fontSize: 13),
          );
          expect(underlined.background!.resolve({WidgetState.disabled}), _red);
          expect(
            underlined.border!.resolve(const {}),
            const Border(bottom: BorderSide(width: 2)),
          );
          expect(
            underlined.border!.resolve({WidgetState.hovered}),
            const Border(bottom: BorderSide(color: _blue, width: 2)),
          );
          expect(
            underlined.border!.resolve({WidgetState.disabled}),
            const Border(bottom: BorderSide(color: _red, width: 2)),
          );
          expect(
            underlined.padding,
            const EdgeInsets.symmetric(horizontal: 10),
          );
          expect(
            underlined.textStyle!.resolve(const {}),
            const TextStyle(fontSize: 13),
          );

          rebuild(() => editStyle = underlined);
          await tester.pump();
          expect(tester.takeException(), isNull);
          expect(row0, paints..rrect(color: _grey));
        },
      );

      testWidgets(
        'cursorOver resolves WidgetState.disabled without WidgetState.hovered '
        'when MzColumn.enabledOf disables the cell',
        (tester) async {
          final colBoth = MzColumn(
            id: 'both',
            title: 'Both',
            width: const MzColumnWidth.fixed(100),
            text: (i) => 'b$i',
            enabledOf: (row) => row != 0,
            cellStyle: const MzCellStyle(
              cursor: WidgetStateProperty<MouseCursor>.fromMap({
                WidgetState.hovered: SystemMouseCursors.click,
                WidgetState.disabled: SystemMouseCursors.forbidden,
              }),
            ),
          );
          final colHoverOnly = MzColumn(
            id: 'hover',
            title: 'Hover',
            width: const MzColumnWidth.fixed(100),
            text: (i) => 'h$i',
            enabledOf: (row) => row != 0,
            cellStyle: const MzCellStyle(
              cursor: WidgetStateProperty<MouseCursor?>.fromMap({
                WidgetState.hovered: SystemMouseCursors.click,
              }),
            ),
          );
          final colEditable = MzColumn(
            id: 'edit',
            title: 'Edit',
            width: const MzColumnWidth.fixed(100),
            text: (i) => 'e$i',
            enabledOf: (row) => row != 0,
            editor: (_, _, _) => const SizedBox.expand(),
          );

          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: SizedBox(
                  width: 360,
                  height: 200,
                  child: MzTableTheme(
                    data: const MzTableThemeData(
                      dataRowHeight: 40,
                      cellTheme: MzTableCellThemeData(
                        editableCellStyle: MzCellStyle(
                          cursor: WidgetStatePropertyAll(
                            SystemMouseCursors.text,
                          ),
                        ),
                      ),
                    ),
                    child: MzTable.builder(
                      rowCount: 2,
                      rowKey: (i) => i,
                      editing: MzTableEditing(onEdit: (_) {}),
                      columns: [colBoth, colHoverOnly, colEditable],
                    ),
                  ),
                ),
              ),
            ),
          );

          final mouse = await tester.createGesture(
            kind: PointerDeviceKind.mouse,
          );
          addTearDown(mouse.removePointer);
          await mouse.addPointer(location: cellCenterOf(tester, 0, 'both'));
          await tester.pump();
          // Row 0 is hovered, yet cell 'both' is disabled: hovered must not
          // leak into cursor state (even when hovered precedes disabled in the
          // map).
          expect(
            RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
            SystemMouseCursors.forbidden,
          );
          expect(
            renderRow(tester, dataRow(0)).cursorOver(colBoth),
            SystemMouseCursors.forbidden,
          );

          // Row 0 hover-only cell: disabled omits hovered -> defers.
          await mouse.moveTo(cellCenterOf(tester, 0, 'hover'));
          await tester.pump();
          expect(
            renderRow(tester, dataRow(0)).cursorOver(colHoverOnly),
            MouseCursor.defer,
          );
          expect(
            RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
            isNot(SystemMouseCursors.click),
          );

          // Row 0 disabled editable cell: does not show editable text cursor.
          await mouse.moveTo(cellCenterOf(tester, 0, 'edit'));
          await tester.pump();
          expect(
            renderRow(tester, dataRow(0)).cursorOver(colEditable),
            MouseCursor.defer,
          );
          expect(
            RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
            isNot(SystemMouseCursors.text),
          );

          // Row 1 enabled cells get their hovered / editable cursors.
          await mouse.moveTo(cellCenterOf(tester, 1, 'both'));
          await tester.pump();
          expect(
            RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
            SystemMouseCursors.click,
          );
          await mouse.moveTo(cellCenterOf(tester, 1, 'hover'));
          await tester.pump();
          expect(
            RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
            SystemMouseCursors.click,
          );
          await mouse.moveTo(cellCenterOf(tester, 1, 'edit'));
          await tester.pump();
          expect(
            RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
            SystemMouseCursors.text,
          );
        },
      );
    });
  });
}
