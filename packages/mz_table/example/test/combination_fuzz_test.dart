// The row constructor mirrors its fields.
// ignore_for_file: avoid_positional_boolean_parameters

import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/material.dart';
import 'package:mz_table/mz_table.dart';
// The table's own TSV (what a copy writes), and its rows, as mz_table's
// own tests read them.
// ignore: implementation_imports
import 'package:mz_table/src/clipboard/mz_table_clipboard.dart';
// A gone row's focus shows on the row in its place, read as mz_table's
// own fuzz reads it.
// ignore: implementation_imports
import 'package:mz_table/src/navigation/mz_cell_cursor.dart' show mzStandInRow;
// ignore: implementation_imports
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table_example/data/index_table_data.dart';

import '_fuzz/fuzz_seeds.dart';

/// Seeded feature combinations (sort, filter, grouping, pinned columns,
/// RTL) driven by real pointer and keyboard events: range copy, paste
/// round trips through every column type (with invalid input and undo),
/// and keyboard editing through every editor type.
class _Row {
  _Row(
    this.id,
    this.name,
    this.amount,
    this.due,
    this.dept,
    this.done,
    this.rating,
    this.progress,
  );

  final int id;
  String name;
  double amount;
  DateTime due;
  String dept;
  bool done;
  int rating;
  double progress;

  _Row copy() => _Row(id, name, amount, due, dept, done, rating, progress);
  void assign(_Row from) => this
    ..name = from.name
    ..amount = from.amount
    ..due = from.due
    ..dept = from.dept
    ..done = from.done
    ..rating = from.rating
    ..progress = from.progress;

  @override
  String toString() => '#$id';
}

const _depts = ['A', 'B', 'C'];
const _names = ['ann', 'bob', 'éva', 'זיו', '😀x', 'Ünï'];
const _width = 90.0;
const _resizable = MzColumnWidth.resizable(
  _width,
  minExtent: 50,
  maxExtent: 400,
);
const _ids = ['name', 'amount', 'due', 'dept', 'done', 'rating', 'progress'];

/// The columns, their reads per row through [itemAt] (the data's).
List<MzColumn> _columns(
  Map<Object, MzColumnPin> pins,
  _Row? Function(int row) itemAt,
) {
  MzColumnPin pin(Object id) => pins[id] ?? MzColumnPin.none;
  R? Function(int row) read<R>(R? Function(_Row r) read) =>
      byItem(itemAt, read);
  MzColumn column(
    MzColumn column, {
    String Function(_Row r)? text,
    Object? Function(_Row r)? value,
    _Row Function(_Row r, Object? value)? write,
    Object? Function(_Row r, Object? value)? validate,
  }) => withItemReads<_Row>(
    itemAt,
    column,
    text: text,
    value: value,
    write: write,
    validate: validate,
  );
  return [
    column(
      MzColumn(
        id: 'name',
        title: 'Name',
        width: _resizable,
        pin: pin('name'),
        editor: _textEditor,
      ),
      text: (r) => r.name,
      write: (r, v) => r..name = '${v ?? ''}',
    ),
    column(
      MzColumn(
        id: 'amount',
        title: 'Amount',
        width: _resizable,
        pin: pin('amount'),
        type: MzColumnType.number(
          decimals: 2,
          value: read((r) => r.amount),
          editable: true,
        ),
      ),
      value: (r) => r.amount,
      validate: (r, v) => v is! num || v < 0 ? 'positive' : null,
      write: (r, v) => r..amount = (v! as num).toDouble(),
    ),
    column(
      MzColumn(
        id: 'due',
        title: 'Due',
        width: _resizable,
        pin: pin('due'),
        type: MzColumnType.date(
          value: read((r) => r.due),
          firstDate: DateTime(2020),
          lastDate: DateTime(2030),
          editable: true,
        ),
      ),
      value: (r) => r.due,
      write: (r, v) => r..due = v as DateTime? ?? r.due,
    ),
    column(
      MzColumn(
        id: 'dept',
        title: 'Dept',
        width: _resizable,
        pin: pin('dept'),
        type: MzColumnType.choice<String>(
          value: read((r) => r.dept),
          options: _depts,
          editable: true,
        ),
      ),
      value: (r) => r.dept,
      write: (r, v) => r..dept = v as String? ?? r.dept,
    ),
    column(
      MzColumn(
        id: 'done',
        title: 'Done',
        width: _resizable,
        pin: pin('done'),
        type: MzColumnType.boolean(value: read((r) => r.done), editable: true),
      ),
      value: (r) => r.done,
      write: (r, v) => r..done = v! as bool,
    ),
    column(
      MzColumn(
        id: 'rating',
        title: 'Rating',
        width: _resizable,
        pin: pin('rating'),
        parse: (text) => int.tryParse(text.trim()) ?? text.trim().length,
        editor: _textEditor,
      ),
      value: (r) => r.rating,
      text: (r) => '★' * r.rating,
      validate: (r, v) => v is int && v >= 1 && v <= 5 ? null : '1 to 5',
      write: (r, v) => r..rating = v! as int,
    ),
    column(
      MzColumn(
        id: 'progress',
        title: 'Progress',
        width: _resizable,
        pin: pin('progress'),
        format: (v) => v is num ? '${(v * 100).round()} %' : '',
        paint: MzCellPaints.progress((row) => itemAt(row)?.progress ?? 0),
        parse: (text) => int.parse(text.replaceAll('%', '').trim()) / 100,
        editor: _textEditor,
      ),
      value: (r) => r.progress,
      validate: (r, v) => v is num && v >= 0 && v <= 1 ? null : '0 to 100',
      write: (r, v) => r..progress = (v! as num).toDouble(),
    ),
  ];
}

Widget _textEditor(
  BuildContext context,
  MzTableVicinity cell,
  MzEditDraft draft,
) => MzCellTextEditor(cell: cell, draft: draft);

/// The text a column shows (and copies) for [r].
String _text(MzColumn column, _Row r) {
  final reads = column.data! as ItemReads<_Row>;
  if (reads.text case final text?) return text(r);
  final value = reads.value!(r);
  return column.format?.call(value) ?? MzColumn.defaultFormat(value);
}

/// Whether [cursor] is on the cell of the row keyed [rowKey] in
/// [column].
bool _focusedAt(MzCellCursor cursor, Object rowKey, Object column) =>
    cursor.value?.rowKey == rowKey && cursor.value?.column == column;

/// Whether the table has the keyboard (its own focus node).
bool get _tableFocused => primaryFocus?.debugLabel == 'MzTable';

class _Setup {
  _Setup(this.random) {
    rtl = random.nextBool();
    for (final id in _ids) {
      switch (random.nextInt(6)) {
        case 0:
          pins[id] = MzColumnPin.leading;
        case 1:
          pins[id] = MzColumnPin.trailing;
      }
    }
    items = [
      for (var i = 0; i < 10; i++)
        _Row(
          i,
          _names[random.nextInt(_names.length)],
          random.nextInt(100000) / 100,
          DateTime(2026, 3, 1 + random.nextInt(27)),
          _depts[random.nextInt(_depts.length)],
          random.nextBool(),
          1 + random.nextInt(5),
          random.nextInt(101) / 100,
        ),
    ];
  }

  final Random random;
  late final bool rtl;
  final pins = <Object, MzColumnPin>{};

  /// Expected widths, changed by resizes.
  final widths = <Object, double>{for (final id in _ids) id: _width};

  /// Expected display order, changed by reorders.
  late final List<Object> order = [
    for (final id in _ids)
      if (pins[id] == MzColumnPin.leading) id,
    for (final id in _ids)
      if (pins[id] == null) id,
    for (final id in _ids)
      if (pins[id] == MzColumnPin.trailing) id,
  ];
  late final List<_Row> items;

  late final MzTableController controller;

  /// The rows and the app's columns: the resizes and moves the table
  /// reports apply here.
  late final IndexTableData<_Row> rows;
  final log = <String>[];

  MzColumn column(Object id) => rows.column(id)!;

  Future<void> pump(
    WidgetTester tester, {
    bool rangeSelection = false,
    bool cellNavigation = false,
  }) async {
    controller = MzTableController();
    rows = IndexTableData<_Row>(
      items: items,
      keyOf: (r) => '${r.id}',
      columns: _columns(pins, (row) => rows.itemAt(row)),
    );
    addTearDown(() {
      rows.dispose();
      controller.dispose();
    });
    // Sort, filter and group at random.
    if (random.nextBool()) {
      final id = [
        'name',
        'amount',
        'rating',
        'progress',
        'due',
      ][random.nextInt(5)];
      final descending = random.nextBool();
      rows.sortKeys = [
        MzSortKey(
          id,
          descending ? MzSortOrder.descending : MzSortOrder.ascending,
        ),
      ];
      log.add('sort $id ${descending ? 'desc' : 'asc'}');
    }
    if (random.nextInt(3) == 0) {
      final keep = {..._depts}..remove(_depts[random.nextInt(3)]);
      rows.onFilterChanged(
        MzFilterChange(MzColumnFilterInput(columnId: 'dept', values: keep)),
      );
      log.add('filter dept $keep');
    }
    if (random.nextBool()) {
      rows.groupBy = const ['dept'];
      log.add('group dept');
    }
    log.add('rtl $rtl pins $pins');
    await tester.pumpWidget(
      MaterialApp(
        builder: MzMaterialTableTheme.builder,
        home: Directionality(
          textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
          child: Scaffold(
            body: Align(
              alignment: AlignmentDirectional.topStart,
              child: SizedBox(
                width: 800,
                height: 900,
                child: ListenableBuilder(
                  listenable: rows,
                  builder: (context, _) => MzTable(
                    delegate: rows.rows,
                    columns: rows.columns,
                    controller: controller,
                    itemExtent: 40,
                    sorting: rows.sorting,
                    grouping: rows.grouping(),
                    columnReordering: MzColumnReordering(
                      onReorder: rows.onColumnReorder,
                    ),
                    columnResizing: MzColumnResizing(
                      onResize: rows.onColumnResize,
                    ),
                    selection: rangeSelection
                        ? const MzTableSelection.cells()
                        : null,
                    navigation: cellNavigation
                        ? const MzTableNavigation.cells()
                        : null,
                    editing: rows.editing(),
                    // The app writes a paste (the table reports it).
                    clipboard: MzTableClipboard(onPaste: rows.paste(context)),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  /// Display rows: an item, or null for a group row.
  List<_Row?> get shown => [
    for (var i = 0; i < rows.rowCount; i++)
      if (rows.isItemAt(i)) rows.itemAt(i) else null,
  ];

  /// The centre of [item]'s cell in display column [col], from the column
  /// widths alone (all columns fit, so nothing scrolls).
  Offset cell(WidgetTester tester, _Row item, int col) {
    final index = rows.indexOfRowKey('${item.id}');
    final box = find
        .byElementPredicate(
          (e) => switch (e.renderObject) {
            final RenderMzTableRow row =>
              row.role == MzTableRowRole.data && row.index == index,
            _ => false,
          },
        )
        .evaluate()
        .map((e) => e.renderObject! as RenderMzTableRow)
        .firstWhere((row) => row.attached);
    final row = box.localToGlobal(Offset.zero) & box.size;
    final (start, end) = span(row.width, col);
    final dx = (start + end) / 2;
    return Offset(rtl ? row.right - dx : row.left + dx, row.center.dy);
  }

  /// Start and end of display column [col] from the row's start edge:
  /// trailing pins hug the end edge, the rest follow the start edge.
  (double, double) span(double rowWidth, int col) {
    final id = order[col];
    if (pins[id] == MzColumnPin.trailing) {
      var end = rowWidth;
      for (var c = order.length - 1; c > col; c--) {
        end -= widths[order[c]]!;
      }
      return (end - widths[id]!, end);
    }
    var start = 0.0;
    for (var c = 0; c < col; c++) {
      start += widths[order[c]]!;
    }
    return (start, start + widths[id]!);
  }

  /// Resizes display column [col] by [dx] (towards the end edge) with a
  /// mouse drag on its header's end edge.
  Future<void> resize(WidgetTester tester, int col, double dx) async {
    final table = tester.getRect(find.byType(MzTable));
    final (_, end) = span(table.width, col);
    final x = rtl ? table.right - end + 3 : table.left + end - 3;
    final from = Offset(x, table.top + 20);
    final sign = rtl ? -1 : 1;
    final gesture = await tester.startGesture(
      from,
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveBy(Offset(sign * dx.sign * 20, 0));
    await tester.pump();
    await gesture.moveBy(Offset(sign * (dx - dx.sign * 20), 0));
    await tester.pump();
    await gesture.up();
    await tester.pump(kDoubleTapTimeout);
    final id = order[col];
    widths[id] = (widths[id]! + dx).clamp(50.0, 400.0);
  }

  /// Moves body column [col] one place towards the end ([forward]) or the
  /// start by long-press dragging its header's leading edge past the
  /// neighbour's centre.
  Future<void> reorder(
    WidgetTester tester,
    int col, {
    required bool forward,
  }) async {
    final table = tester.getRect(find.byType(MzTable));
    final other = forward ? col + 1 : col - 1;
    final (s0, e0) = span(table.width, col);
    final (s1, e1) = span(table.width, other);
    // The dragged column's leading edge (towards the move) ends 10 px past
    // the neighbour's centre: the column moves when that edge crosses a
    // centre, so a wide column carried by its own centre would pass two.
    final travel = forward ? (s1 + e1) / 2 + 10 - e0 : (s1 + e1) / 2 - 10 - s0;
    final centre = (s0 + e0) / 2;
    final from = Offset(
      rtl ? table.right - centre : table.left + centre,
      table.top + 20,
    );
    final gesture = await tester.startGesture(from);
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    final step = Offset((rtl ? -travel : travel) / 2, 0);
    await gesture.moveBy(step);
    await tester.pump();
    await gesture.moveBy(step);
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    final id = order.removeAt(col);
    order.insert(other, id);
  }

  String tail() => log.skip(max(0, log.length - 12)).join('\n');
}

Future<void> _mouseDrag(WidgetTester tester, Offset from, Offset to) async {
  final gesture = await tester.startGesture(
    from,
    kind: PointerDeviceKind.mouse,
  );
  await gesture.moveTo(Offset.lerp(from, to, 0.5)!);
  await tester.pump();
  await gesture.moveTo(to);
  await tester.pump();
  await gesture.up();
  await tester.pump();
}

Future<void> _chord(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pump();
  await tester.pump();
}

Future<void> _runClipboard(WidgetTester tester, int seed) async {
  final setup = _Setup(Random(seed));
  String? clipboard;
  var pasteText = '';
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboard = (call.arguments as Map)['text'] as String?;
      }
      if (call.method == 'Clipboard.getData') return {'text': pasteText};
      return null;
    },
  );
  await setup.pump(tester, rangeSelection: true, cellNavigation: true);
  final random = setup.random;
  final order = setup.order;

  // 0. Resize and reorder columns with the mouse.
  for (var op = random.nextInt(4); op > 0; op--) {
    final col = random.nextInt(order.length);
    final id = order[col];
    if (random.nextBool()) {
      final total = setup.widths.values.fold<double>(0, (a, b) => a + b);
      final dx = (random.nextInt(9) - 4) * 15.0;
      if (dx == 0 || total + dx > 760) continue;
      setup.log.add('resize $id by $dx');
      await setup.resize(tester, col, dx);
    } else {
      final forward = random.nextBool();
      final other = forward ? col + 1 : col - 1;
      if (setup.pins[id] != null ||
          other < 0 ||
          other >= order.length ||
          setup.pins[order[other]] != null) {
        continue;
      }
      setup.log.add('reorder $id ${forward ? 'forward' : 'back'}');
      await setup.reorder(tester, col, forward: forward);
    }
    expect(
      {
        for (final id in _ids)
          id: (setup.column(id).width as MzResizableColumnWidth).initial,
      },
      setup.widths,
      reason: setup.tail(),
    );
    expect(
      [for (final c in setup.rows.plan.displayLeavesAt(800)) c.id],
      order,
      reason: setup.tail(),
    );
  }
  var shown = setup.shown;
  final itemRows = [
    for (var i = 0; i < shown.length; i++)
      if (shown[i] != null) i,
  ];
  if (itemRows.length < 2) return;

  // 1. A mouse drag copies exactly the rectangle it covers.
  final a = itemRows[random.nextInt(itemRows.length)];
  final b = itemRows[random.nextInt(itemRows.length)];
  final c0 = random.nextInt(order.length);
  final c1 = random.nextInt(order.length);
  setup.log.add('drag rows $a..$b cols $c0..$c1');
  await _mouseDrag(
    tester,
    setup.cell(tester, shown[a]!, c0),
    setup.cell(tester, shown[b]!, c1),
  );
  await _chord(tester, LogicalKeyboardKey.keyC);
  final (r0, r1) = (min(a, b), max(a, b));
  final (k0, k1) = (min(c0, c1), max(c0, c1));
  // The table's own TSV text: a blank last cell of a single column ends
  // in a newline, so that it pastes back.
  final expected = mzToTsv([
    for (var r = r0; r <= r1; r++)
      if (shown[r] case final item?)
        [for (var c = k0; c <= k1; c++) _text(setup.column(order[c]), item)],
  ]);
  expect(clipboard, expected, reason: setup.tail());

  // 2. Pasting it elsewhere writes the same texts back (every column type
  //    parses what it copies), as one undo step.
  final grid = mzParseTsv(clipboard!);
  final target = itemRows[random.nextInt(itemRows.length)];
  final targets = <_Row>[];
  for (var r = target; r < shown.length && targets.length < grid.length; r++) {
    if (shown[r] case final item?) targets.add(item);
  }
  final before = {for (final item in setup.items) item.id: item.copy()};
  setup.log.add('paste at row $target col $k0');
  await tester.tapAt(
    setup.cell(tester, shown[target]!, (k0 + 1) % order.length),
    kind: PointerDeviceKind.mouse,
  );
  await tester.pump();
  await tester.tapAt(
    setup.cell(tester, shown[target]!, k0),
    kind: PointerDeviceKind.mouse,
  );
  await tester.pump();
  pasteText = clipboard!;
  await _chord(tester, LogicalKeyboardKey.keyV);
  await tester.pumpAndSettle();
  for (var i = 0; i < targets.length; i++) {
    for (var j = 0; j < grid[i].length; j++) {
      final column = setup.column(order[k0 + j]);
      expect(
        _text(column, targets[i]),
        grid[i][j],
        reason: '${targets[i]} ${column.id}\n${setup.tail()}',
      );
    }
  }
  if (setup.rows.canUndo) {
    await _chord(tester, LogicalKeyboardKey.keyZ);
    await tester.pumpAndSettle();
    for (final item in setup.items) {
      for (final id in _ids) {
        final column = setup.column(id);
        expect(
          _text(column, item),
          _text(column, before[item.id]!),
          reason: 'undo $item $id\n${setup.tail()}',
        );
      }
    }
  }

  // 3. Invalid text for every column type writes nothing (the name column
  //    takes any text).
  shown = setup.shown;
  final victim = shown.whereType<_Row>().first;
  final firstRow = shown.indexOf(victim);
  final snapshot = victim.copy();
  final garbage = {
    'name': 'zz',
    'amount': 'abc',
    'due': '2026-13-45',
    'dept': 'Nope',
    'done': 'maybe',
    'rating': '★★★★★★★',
    'progress': '250 %',
  };
  setup.log.add('paste garbage at row $firstRow');
  // A tap on the focused cell would edit it (a date or choice cell opens
  // its picker, which takes the next tap): focus another one first, one
  // that is not the focused cell itself.
  final away = _focusedAt(setup.controller.cursor, '${victim.id}', order[1])
      ? 2
      : 1;
  await tester.tapAt(
    setup.cell(tester, victim, away),
    kind: PointerDeviceKind.mouse,
  );
  await tester.pump();
  await tester.tapAt(
    setup.cell(tester, victim, 0),
    kind: PointerDeviceKind.mouse,
  );
  await tester.pump();
  pasteText = [for (final id in order) garbage[id]].join('\t');
  await _chord(tester, LogicalKeyboardKey.keyV);
  await tester.pumpAndSettle();
  for (final id in _ids) {
    final column = setup.column(id);
    expect(
      _text(column, victim),
      id == 'name' ? 'zz' : _text(column, snapshot),
      reason: '$id\n${setup.tail()}',
    );
  }
  expect(tester.takeException(), isNull, reason: setup.tail());
}

Future<void> _runEditors(WidgetTester tester, int seed) async {
  final setup = _Setup(Random(seed));
  await setup.pump(tester, cellNavigation: true);
  final random = setup.random;
  final order = setup.order;
  final cursor = setup.controller.cursor;
  for (final id in [..._ids]..shuffle(random)) {
    final shown = setup.shown.whereType<_Row>().toList();
    if (shown.isEmpty) return;
    final item = shown[random.nextInt(shown.length)];
    final col = order.indexOf(id);
    setup.log.add('edit $item $id');
    await tester.tapAt(
      setup.cell(tester, item, col),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    expect(_focusedAt(cursor, '${item.id}', id), isTrue, reason: setup.tail());
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    final before = item.copy();
    switch (id) {
      case 'name' || 'amount' || 'rating' || 'progress':
        final text = switch (id) {
          'name' => 'n${random.nextInt(99)}',
          'amount' => '${random.nextInt(9999)}.5',
          'rating' => '${1 + random.nextInt(5)}',
          _ => '${random.nextInt(101)} %',
        };
        // The table's text editor (an EditableText, no TextField).
        final field = find.descendant(
          of: find.byType(MzCellTextEditor),
          matching: find.byType(EditableText),
        );
        expect(field, findsOneWidget, reason: setup.tail());
        await tester.enterText(field, text);
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        final column = setup.column(id);
        final shows = switch (id) {
          'name' => text,
          'rating' => '★' * int.parse(text),
          _ => column.format!(column.parse!(text)),
        };
        expect(_text(column, item), shows, reason: setup.tail());
      case 'dept':
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        final next = _depts.indexOf(before.dept) + 1;
        expect(
          item.dept,
          next < _depts.length ? _depts[next] : before.dept,
          reason: setup.tail(),
        );
      case 'due':
        expect(find.byType(DatePickerDialog), findsOneWidget);
        await tester.tap(find.text('15'));
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        expect(item.due, DateTime(2026, 3, 15), reason: setup.tail());
      case 'done':
        expect(find.byType(Checkbox), findsOneWidget, reason: setup.tail());
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(item.done, !before.done, reason: setup.tail());
    }
    // The edited item keeps the cell cursor, wherever it moved; an item
    // the edit filtered out shows it on the row that took its place, in
    // the same column (the cursor keeps the gone row until the focus next
    // moves: `MzTableNavigation.handsFocusOn`). The table keeps the
    // keyboard.
    if (setup.shown.contains(item)) {
      expect(
        _focusedAt(cursor, '${item.id}', id),
        isTrue,
        reason: setup.tail(),
      );
    } else {
      expect(
        [for (final r in setup.shown.whereType<_Row>()) '${r.id}'],
        contains(
          setup.rows.rowKeyAt(
            mzStandInRow(cursor.value!.row, setup.rows.rows)!,
          ),
        ),
        reason: setup.tail(),
      );
      expect(cursor.value?.column, id, reason: setup.tail());
    }
    expect(_tableFocused, isTrue, reason: '$primaryFocus\n${setup.tail()}');
    expect(tester.takeException(), isNull, reason: setup.tail());
  }
}

void main() {
  for (final seed in fuzzSeeds(40)) {
    testWidgets(
      'clipboard round trips, seed $seed',
      (tester) => _runClipboard(tester, seed),
    );
  }
  for (final seed in fuzzSeeds(25)) {
    testWidgets(
      'editors under sort / filter / group, seed $seed',
      (tester) => _runEditors(tester, seed),
    );
  }
}
