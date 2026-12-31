// A table whose rows can be ticked and whose cells can be selected, with every
// command of the clipboard and the fill reporting: what a gesture selects is
// read from the controller, what a command takes from its report.

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/rows/raw_mz_table_row.dart';

import 'clipboard_harness.dart';
import 'table_harness.dart';

/// The table of one test.
class SelectionBench {
  SelectionBench(this.tester, {List<Object>? rows, List<String>? columns})
    : rows = rows ?? [for (var i = 0; i < 6; i++) i],
      ids = columns ?? ['a', 'b', 'c'] {
    addTearDown(controller.dispose);
    addTearDown(_table.dispose);
    clip.install(tester);
  }

  final WidgetTester tester;
  final MzTableController controller = MzTableController();
  final TestClipboard clip = TestClipboard();
  final ValueNotifier<int> _table = ValueNotifier(0);

  /// The keys of the rows; a `String` starting with `g` is a group row.
  List<Object> rows;

  /// The table's columns, in order.
  List<String> ids;

  /// Those of them that are hidden ([MzColumn.hidden]).
  Set<String> hidden = {};

  /// Where the pinned ones are pinned.
  Map<String, MzColumnPin> pins = {};

  /// How many columns a cell spans, by column and row key.
  Map<String, int> spans = {};

  /// The room the pinned columns get.
  MzPinBudget? budget;

  /// The table's width; the screen's when null.
  double? width;

  TextDirection direction = TextDirection.ltr;

  /// The rows the table shows disabled, by key.
  Set<Object> disabled = {};

  /// The rows still to load, which have no key yet.
  Set<Object> loading = {};

  /// The version of the rows ([MzTableDelegate.dataVersion]).
  Object? dataVersion;

  /// How many keys the table read from its delegate.
  int keyReads = 0;

  /// The ticked rows, where the table ticks rows.
  MzSelectedRows ticked = MzSelectedRows.none;

  /// The columns without [MzColumnAction.select].
  Set<String> locked = {};

  /// The columns without an editor.
  Set<String> readOnly = {};

  /// Whether the delegate finds a row by its key.
  bool indexed = true;

  final List<MzCellRangeChange> changes = [];
  final List<MzCellCut> cuts = [];
  final List<MzCellClear> clears = [];
  final List<MzCellPaste> pastes = [];
  final List<MzCellFill> fills = [];

  MzCellRangeController get range => controller.range;

  MzTableSelection get cells =>
      MzTableSelection.cells(columns: true, onRangeChanged: changes.add);

  /// Rows and cells, a tap on a row's body doing [onTap].
  MzTableSelection both({
    MzRowClickSelect? onTap,
    MzSelectAllScope selectAll = MzSelectAllScope.loaded,
  }) => _rows(onTap, selectAll, cells);

  /// Rows, ticked by a tap on their body, and no cells.
  MzTableSelection rowsAlone() =>
      _rows(MzRowClickSelect.desktop, MzSelectAllScope.loaded, null);

  MzTableSelection _rows(
    MzRowClickSelect? onTap,
    MzSelectAllScope selectAll,
    MzTableSelection? cells,
  ) => MzTableSelection.rows(
    selected: ticked,
    onChanged: (change) {
      ticked = change.applyTo(ticked);
      _table.value++;
    },
    selectOnTap: onTap,
    selectAll: selectAll,
    checkboxColumn: const MzCheckboxColumn(),
    cells: cells,
  );

  bool _isGroup(int i) => rows[i] is String && '${rows[i]}'.startsWith('g');

  Future<void> pump({
    MzTableSelection Function()? selection,
    bool rowFocus = false,
    MzTableContextMenuBuilder? menu,
    double itemExtent = 40,
    MzEditTrigger trigger = MzEditTrigger.focusedTap,
    MzTableNavigation? navigation,
    MzTableEditing? editing,
    MzRowDetails? details,
    MzTableFiltering? filtering,
  }) => pumpApp(
    tester,
    direction: direction,
    ValueListenableBuilder(
      valueListenable: _table,
      builder: (context, _, _) => Align(
        alignment: AlignmentDirectional.topStart,
        child: SizedBox(
          width: width,
          child: MzTable(
            controller: controller,
            itemExtent: itemExtent,
            delegate: MzTableBuilderDelegate(
              rowCount: rows.length,
              dataVersion: dataVersion,
              rowKey: (i) {
                keyReads++;
                return loading.contains(rows[i]) ? null : rows[i];
              },
              indexOfRowKey: indexed
                  ? (key) => switch (rows.indexOf(key)) {
                      -1 => null,
                      final i => i,
                    }
                  : null,
              isRowEnabled: (i) => !disabled.contains(rows[i]),
              rowKindAt: (i) => _isGroup(i)
                  ? const MzTableRowKind.group(level: 0)
                  : MzTableRowKind.row,
              groupAt: (i) => _isGroup(i)
                  ? MzTableGroup(
                      key: rows[i],
                      columnId: 'a',
                      value: rows[i],
                      depth: 0,
                      count: 1,
                      collapsed: false,
                    )
                  : null,
            ),
            grouping: rows.any((r) => r is String && r.startsWith('g'))
                ? const MzTableGrouping()
                : null,
            columns: [
              for (final id in ids)
                MzColumn(
                  id: id,
                  title: id.toUpperCase(),
                  hidden: hidden.contains(id),
                  pin: pins[id] ?? .none,
                  width: const MzColumnWidth.fixed(80),
                  text: (i) => '$id${rows[i]}',
                  actions: {...MzColumnAction.defaults}.difference({
                    if (locked.contains(id)) MzColumnAction.select,
                  }),
                  editor: readOnly.contains(id)
                      ? null
                      : (_, cell, draft) =>
                            MzCellTextEditor(cell: cell, draft: draft),
                ),
            ],
            navigation:
                navigation ??
                (rowFocus
                    ? const MzTableNavigation.rows()
                    : const MzTableNavigation.cells()),
            selection: (selection ?? () => cells)(),
            pinning: budget == null ? null : MzTablePinning(budget: budget),
            mergedCells: spans.isEmpty
                ? null
                : MzMergedCells(
                    columnSpan: (row, column) =>
                        spans['${column.id}${rows[row]}'] ?? 1,
                  ),
            editing:
                editing ?? MzTableEditing(onFill: fills.add, trigger: trigger),
            rowDetails: details,
            filtering: filtering,
            contextMenuBuilder: menu,
            clipboard: MzTableClipboard(
              onCut: cuts.add,
              onClear: clears.add,
              onPaste: pastes.add,
            ),
          ),
        ),
      ),
    ),
  );

  /// The shown columns in the order the table draws them in.
  List<String> get drawn {
    final plan = controller.columnPlan!;
    final s = plan.solve(width ?? tester.view.physicalSize.width);
    return [
      for (final id in [...s.leadingIds, ...s.bodyIds, ...s.trailingIds]) '$id',
    ];
  }

  /// Builds the table again with what changed here.
  Future<void> refresh() {
    _table.value++;
    return tester.pump();
  }

  Offset at(int row, String column) =>
      controller.client!.cellRect(row, column)!.center;

  Offset headerOf(String column) => Offset(
    at(0, column).dx,
    tester
        .getRect(
          find.byWidgetPredicate(
            (w) => w is RawMzTableRow && w.role == MzTableRowRole.header,
          ),
        )
        .center
        .dy,
  );

  Future<void> press(
    Offset at, {
    bool ctrl = false,
    bool shift = false,
    int buttons = kPrimaryButton,
  }) async {
    if (ctrl) await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.tapAt(at, buttons: buttons, kind: PointerDeviceKind.mouse);
    // Past the double tap's time.
    await tester.pump(const Duration(milliseconds: 400));
    if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    if (ctrl) await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  }

  Future<void> tap(
    int row,
    String column, {
    bool ctrl = false,
    bool shift = false,
  }) => press(at(row, column), ctrl: ctrl, shift: shift);

  Future<void> tapHeader(
    String column, {
    bool ctrl = false,
    bool shift = false,
  }) => press(headerOf(column), ctrl: ctrl, shift: shift);

  Future<void> key(
    LogicalKeyboardKey key, {
    bool ctrl = false,
    bool shift = false,
  }) async {
    if (ctrl) await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(key);
    if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    if (ctrl) await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
  }

  /// The text Ctrl+C writes, tabs as `|`, or null when it writes none.
  Future<String?> copy() async {
    clip.text = null;
    await key(LogicalKeyboardKey.keyC, ctrl: true);
    await tester.pump();
    return clip.text?.replaceAll('\t', '|');
  }

  /// The cells Ctrl+X reports cut.
  Future<Set<String>> cut() async {
    cuts.clear();
    await key(LogicalKeyboardKey.keyX, ctrl: true);
    await tester.pump();
    return {for (final cut in cuts) ..._cells(cut.cells, cut.ranges)};
  }

  /// The cells Delete reports cleared.
  Future<Set<String>> delete() async {
    clears.clear();
    await key(LogicalKeyboardKey.delete);
    return {
      for (final clear in clears) ..._cells(clear.cells, clear.ranges),
    };
  }

  /// Pastes [text]: what each written cell gets.
  Future<Map<String, String>> paste(String text) async {
    pastes.clear();
    clip.text = text;
    await key(LogicalKeyboardKey.keyV, ctrl: true);
    await tester.pump();
    return {
      for (final paste in pastes)
        for (final (i, line) in paste.values.indexed)
          for (final (j, value) in line.indexed)
            if (value != null && j < paste.targetColumns.length)
              '${paste.targetColumns[j]}${rows[paste.targetRows[i]]}': value,
    };
  }

  /// The cells of [event], which are those of its [ranges].
  Set<String> _cells(
    Iterable<(int, List<Object>)> event,
    List<MzCellRange> ranges,
  ) {
    final cells = keysOf(event);
    expect(cells.toSet(), cellsOf(ranges));
    expect(cells, hasLength(cells.toSet().length), reason: 'each cell once');
    return cells.toSet();
  }

  /// [cells] by column and row key.
  List<String> keysOf(Iterable<(int, List<Object>)> cells) => [
    for (final (row, columns) in cells)
      for (final id in columns) '$id${rows[row]}',
  ];

  /// The cells of [ranges], by column and row key, each row and column from the
  /// first to the last as the table draws them.
  Set<String> cellsOf(Iterable<MzCellRange> ranges) => {
    for (final r in ranges)
      if (r.clampTo(rows.length)?.rows case (final top, final bottom))
        for (var row = top; row <= bottom; row++)
          for (final id in _between(r.anchorColumn, r.focusColumn))
            '$id${rows[row]}',
  };

  Iterable<String> _between(Object a, Object b) {
    final (i, j) = (drawn.indexOf('$a'), drawn.indexOf('$b'));
    return i < 0 || j < 0
        ? const []
        : drawn.sublist(i < j ? i : j, (i < j ? j : i) + 1);
  }

  /// The cells the rows on screen show selected.
  Set<String> get shown => {
    for (final row in rowsOf(tester, role: MzTableRowRole.data))
      for (final id in row.debugSelectedCells) '$id${rows[row.index]}',
  };
}
