// Keyboard cell navigation under random columns (hidden, zero-width,
// minimized, pinned to either side, scrolled-past, scroll area, in column
// groups that open and close), row groups, custom rows, directions, and
// data changing between keys: after every key the focused cell (when there
// is one) is an existing row's cell in a column that shows, scrolled into
// view; every range stays within the columns that show; nothing throws.
//
// Ported from the legacy test/legacy/navigation/mz_table_keys_fuzz_test.dart.
// Contract changes, each from its clause:
//  * Blueprint 2.2: the rows are indexes ([GroupedRows], one delegate for
//    the list, the grouped and the custom rows); the cursor names its row
//    by index and key (`MzCellPosition`), and the check finds the row by
//    its key in the rows shown now.
//  * D6: the app keeps the columns: hiding, minimizing and folding are the
//    app's changes applied to its column list (`MzColumnVisibilityChange`,
//    `MzColumnMinimizeChange`, `MzColumnFoldChange`); the solution the
//    rows lay out with is `MzSliverTable.planOf`'s.
//  * Blueprint 2.10: the selected rows are the app's; the checkbox column
//    is the selection's (`MzTableSelection.rows(checkboxColumn:)`).
//  * The lazy rows had no counterpart in legacy either (its lazy mode
//    showed its rows loaded): the mode runs as the list.
//  * The table's focus node is the test's (legacy found it by debug
//    label); the header row's bottom is read from the header (legacy took
//    one row height, without bands).
//  * The checkbox column is drawn with the columns, where legacy drew its
//    selection column, so each seed makes legacy's table.
//  * The header is on the keys' one cursor (st9d ruling 3), and a group
//    row holds the focus as a row: a key from either has no focused cell
//    before it, as legacy's `hasFocusCell` was false there.
//  * A gone row's focus shows on the row in its place (blueprint 2.2,
//    `handsFocusOn`), where legacy's cursor moved itself: the checks read
//    that row (`mzCursorShownRowOf`); none shows it only when no data row
//    is left.

import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/columns/mz_column.dart' show mzLeavesOf;
import 'package:mz_table/src/navigation/mz_cell_cursor.dart' show mzStandInRow;
import 'package:mz_table/src/table/mz_screen_pointer.dart';

import '../support/edit_harness.dart';
import '../support/fuzz_seeds.dart';
import '../support/grouped_rows.dart';
import '../support/table_harness.dart';

int? _shownRowOf(MzCellPosition position, MzTableDelegate delegate) {
  final own = MzScreenPointer.cursor(position).rowIn(delegate);
  if (own != null || position.isHeader) return own;
  return mzStandInRow(position.row, delegate);
}

const _rowHeight = 30.0;

/// The seeds the suite runs.
const _seeds = 120;

const _pins = <MzColumnPin>[
  MzColumnPin.none,
  MzColumnPin.none,
  MzColumnPin.none,
  MzColumnPin.none,
  MzColumnPin.leading,
  MzColumnPin.trailing,
  MzColumnPin.leadingWhenScrolledPast,
  MzColumnPin.trailingWhenScrolledPast,
  MzColumnPin.leadingScrollArea,
  MzColumnPin.trailingScrollArea,
];

class _Item {
  _Item(this.id);
  final int id;
  final values = <Object, String>{};
  @override
  String toString() => 'item$id';
}

enum _Rows { list, grouped, lazy }

class _Fuzz {
  _Fuzz(this.seed) : random = Random(seed) {
    columns = _columns();
  }

  final int seed;
  final Random random;
  late final bool rtl = random.nextInt(3) == 0;
  late final _Rows mode = _Rows.values[random.nextInt(3)];
  late final bool ranges = random.nextBool();
  // Some cells refuse the focus, or the focus moves over rows only.
  late final bool restrict = random.nextInt(4) == 0;
  late final bool rowMode = random.nextInt(8) == 0;
  late final bool rowEdits = random.nextInt(5) == 0;
  // The checkbox column: drawn with the columns, as legacy's selection
  // column was (the seeds then make legacy's tables).
  late final bool checkboxes;
  // Custom rows among the items (list mode).
  late final bool customRows = random.nextInt(3) == 0;
  late final double width = 220.0 + random.nextInt(400);
  late final double height = 150.0 + random.nextInt(250);
  final log = <String>[];

  late final List<_Item> items = [
    for (var i = 0; i < 4 + random.nextInt(40); i++) _Item(i),
  ];
  int nextId = 1000;

  // Row groups: an item's group is its id modulo [groups].
  late final int groups = 1 + random.nextInt(3);
  final collapsed = <int>{};

  /// The app's columns, as it changes them.
  late List<MzColumnNode> columns;
  final leafIds = <Object>[];
  final groupIds = <Object>[];

  /// The rows the table shows now.
  late GroupedRows shown;

  List<MzColumnNode> _columns() {
    final count = 3 + random.nextInt(7);
    checkboxes = random.nextInt(5) == 0;
    MzColumn leaf(int i) {
      final id = 'c$i';
      leafIds.add(id);
      final zero = random.nextInt(8) == 0;
      final edits = random.nextInt(3) == 0;
      return MzColumn(
        id: id,
        title: id,
        width: MzColumnWidth.fixed(zero ? 0 : 30.0 + random.nextInt(150)),
        pin: _pins[random.nextInt(_pins.length)],
        hidden: random.nextInt(8) == 0,
        groupShow: MzColumnGroupShow
            .values[random.nextInt(MzColumnGroupShow.values.length)],
        text: (row) => switch (shown.entries[row]) {
          final _Item item => item.values[id] ?? '$id-${item.id}',
          _ => '',
        },
        editor: edits ? textEditor : null,
      );
    }

    final nodes = <MzColumnNode>[];
    var i = 0;
    while (i < count) {
      if (random.nextInt(3) == 0 && count - i >= 2) {
        final n = 2 + random.nextInt(min(3, count - i - 1));
        final id = 'g${groupIds.length}';
        groupIds.add(id);
        nodes.add(
          MzColumnGroup(
            id: id,
            label: id,
            collapsible: random.nextBool(),
            expanded: random.nextBool(),
            children: [for (var k = 0; k < n; k++) leaf(i + k)],
          ),
        );
        i += n;
      } else {
        nodes.add(leaf(i++));
      }
    }
    return nodes;
  }

  MzColumn leaf(Object id) =>
      mzLeavesOf(columns).firstWhere((column) => column.id == id);

  MzColumnGroup? group(Object id, [List<MzColumnNode>? nodes]) {
    for (final node in nodes ?? columns) {
      if (node is MzColumnGroup) {
        if (node.id == id) return node;
        if (group(id, node.children) case final found?) return found;
      }
    }
    return null;
  }

  /// Cells a restricting cursor refuses.
  static bool refuses(Object? row, Object? column) =>
      row is _Item && '$row$column'.hashCode % 4 == 0;

  /// The navigation's `canActivate` (a method tear-off: one function for
  /// the table's life).
  bool mayActivate(MzTableVicinity cell) {
    return !refuses(shown.entries[cell.row], cell.column);
  }

  List<Object?> grouped() => [
    for (var g = 0; g < groups; g++)
      if (items.where((item) => item.id % groups == g).toList()
          case final members when members.isNotEmpty) ...[
        MzTableGroup(
          key: 'group$g',
          columnId: leafIds.first,
          value: g,
          depth: 0,
          count: members.length,
          collapsed: collapsed.contains(g),
        ),
        if (!collapsed.contains(g)) ...members,
      ],
  ];

  /// The rows now: the items, with custom rows among them, or in groups.
  GroupedRows rows() => GroupedRows(switch (mode) {
    _Rows.list when customRows => [
      const Custom('top'),
      for (var i = 0; i < items.length; i++) ...[
        if (i == items.length ~/ 2) ...const [Custom('mid1'), Custom('mid2')],
        items[i],
      ],
      const Custom('end'),
    ],
    _Rows.list || _Rows.lazy => items,
    _Rows.grouped => grouped(),
  }, keyOf: (entry) => (entry! as _Item).id);
}

const _keys = <(String, List<LogicalKeyboardKey>, LogicalKeyboardKey)>[
  ('up', [], LogicalKeyboardKey.arrowUp),
  ('down', [], LogicalKeyboardKey.arrowDown),
  ('left', [], LogicalKeyboardKey.arrowLeft),
  ('right', [], LogicalKeyboardKey.arrowRight),
  ('up', [], LogicalKeyboardKey.arrowUp),
  ('down', [], LogicalKeyboardKey.arrowDown),
  ('left', [], LogicalKeyboardKey.arrowLeft),
  ('right', [], LogicalKeyboardKey.arrowRight),
  ('tab', [], LogicalKeyboardKey.tab),
  ('shift+tab', [LogicalKeyboardKey.shiftLeft], LogicalKeyboardKey.tab),
  ('home', [], LogicalKeyboardKey.home),
  ('end', [], LogicalKeyboardKey.end),
  ('ctrl+home', [LogicalKeyboardKey.controlLeft], LogicalKeyboardKey.home),
  ('ctrl+end', [LogicalKeyboardKey.controlLeft], LogicalKeyboardKey.end),
  ('pageUp', [], LogicalKeyboardKey.pageUp),
  ('pageDown', [], LogicalKeyboardKey.pageDown),
  ('enter', [], LogicalKeyboardKey.enter),
  ('f2', [], LogicalKeyboardKey.f2),
  ('escape', [], LogicalKeyboardKey.escape),
  ('space', [], LogicalKeyboardKey.space),
  ('ctrl+a', [LogicalKeyboardKey.controlLeft], LogicalKeyboardKey.keyA),
  ('x', [], LogicalKeyboardKey.keyX),
  ('shift+up', [LogicalKeyboardKey.shiftLeft], LogicalKeyboardKey.arrowUp),
  ('shift+down', [LogicalKeyboardKey.shiftLeft], LogicalKeyboardKey.arrowDown),
  ('shift+left', [LogicalKeyboardKey.shiftLeft], LogicalKeyboardKey.arrowLeft),
  (
    'shift+right',
    [LogicalKeyboardKey.shiftLeft],
    LogicalKeyboardKey.arrowRight,
  ),
];

/// Keys that move the focused cell (or start a range from it).
const _moves = {
  'up',
  'down',
  'left',
  'right',
  'tab',
  'shift+tab',
  'home',
  'end',
  'ctrl+home',
  'ctrl+end',
  'pageUp',
  'pageDown',
  'shift+up',
  'shift+down',
  'shift+left',
  'shift+right',
};

/// The table's scroll positions, for the checks.
class _Scrolls {
  final rows = ScrollController();
  final body = ScrollController();
  final leading = ScrollController();
  final trailing = ScrollController();

  static double of(ScrollController c) => c.hasClients ? c.offset : 0;

  void dispose() {
    rows.dispose();
    body.dispose();
    leading.dispose();
    trailing.dispose();
  }
}

Future<void> _run(WidgetTester tester, int seed, {int steps = 40}) async {
  final fuzz = _Fuzz(seed);
  final controller = MzTableController();
  final node = FocusNode(debugLabel: 'table');
  final scrolls = _Scrolls();
  // The table goes before its controllers, also when a check fails.
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
    node.dispose();
    scrolls.dispose();
  });
  late StateSetter setOuter;
  void apply(List<MzColumnNode> columns) =>
      setOuter(() => fuzz.columns = columns);

  var selected = MzSelectedRows.none;
  Widget table() {
    final rows = fuzz.shown = fuzz.rows();
    return MzTableTheme.merge(
      data: const MzTableThemeData(
        dataRowHeight: _rowHeight,
        headerTheme: MzTableRowThemeData(height: _rowHeight),
      ),
      child: MzTable(
        controller: controller,
        focusNode: node,
        columns: fuzz.columns,
        delegate: rows,
        itemExtent: _rowHeight,
        verticalDetails: ScrollableDetails.vertical(controller: scrolls.rows),
        horizontalDetails: ScrollableDetails.horizontal(
          controller: scrolls.body,
        ),
        leadingAreaDetails: ScrollableDetails.horizontal(
          controller: scrolls.leading,
        ),
        trailingAreaDetails: ScrollableDetails.horizontal(
          controller: scrolls.trailing,
        ),
        editing: MzTableEditing(
          mode: fuzz.rowEdits ? MzEditMode.row : MzEditMode.cell,
          onEdit: onCommit((edit) {
            if (rows.entries[edit.row] case final _Item item) {
              item.values[edit.columnId] = '${edit.value}';
            }
          }),
        ),
        navigation: MzTableNavigation.cells(
          focusMode: fuzz.rowMode ? MzCellFocusMode.row : MzCellFocusMode.cell,
          canActivate: fuzz.restrict ? fuzz.mayActivate : null,
        ),
        pinning: const MzTablePinning(
          leadingExtent: MzPinExtent.pixels(80),
          trailingExtent: MzPinExtent.pixels(80),
        ),
        grouping: fuzz.mode != _Rows.grouped
            ? null
            : MzTableGrouping(
                pinned: false,
                onExpansionChanged: (change) => setOuter(() {
                  final g = int.parse((change.key as String).substring(5));
                  if (!fuzz.collapsed.remove(g)) fuzz.collapsed.add(g);
                }),
              ),
        header: MzTableHeader(
          onFoldChanged: (change) => apply(change.applyTo(fuzz.columns)),
        ),
        selection: MzTableSelection.rows(
          selected: selected,
          onChanged: (change) =>
              setOuter(() => selected = change.applyTo(selected)),
          cells: fuzz.ranges ? const MzTableSelection.cells() : null,
          checkboxColumn: fuzz.checkboxes ? const MzCheckboxColumn() : null,
        ),
      ),
    );
  }

  await tester.pumpWidget(
    MaterialApp(
      home: Directionality(
        textDirection: fuzz.rtl ? TextDirection.rtl : TextDirection.ltr,
        child: Material(
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: fuzz.width,
              height: fuzz.height,
              child: StatefulBuilder(
                builder: (context, setState) {
                  setOuter = setState;
                  return table();
                },
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump();
  node.requestFocus();
  await tester.pump();

  String describe(MzColumn c) =>
      '${c.id}:${c.pin}:${solutionOf(tester).widthById[c.id]}'
      '${c.minimized ? ':min' : ''}${c.hidden ? ':hidden' : ''}';
  String focus(MzCellPosition at) => '${at.row}(${at.rowKey})/${at.column}';

  String state() {
    final at = controller.cursor.value;
    return 'seed $seed (${fuzz.mode.name}, ${fuzz.rtl ? 'rtl' : 'ltr'}, '
        'ranges ${fuzz.ranges}, restrict ${fuzz.restrict}, '
        'row mode ${fuzz.rowMode}, row edits ${fuzz.rowEdits}, '
        'custom ${fuzz.customRows}, ${fuzz.width}x${fuzz.height}); '
        'columns ${[for (final c in mzLeavesOf(fuzz.columns)) describe(c)]}; '
        'focus ${at == null ? 'none' : focus(at)}; '
        'log ${fuzz.log.join(', ')}';
  }

  for (var step = 0; step < steps; step++) {
    // Data or columns change between keys, now and then.
    if (fuzz.random.nextInt(4) == 0) {
      final change = fuzz.random.nextInt(9);
      switch (change) {
        case 0:
          final id = fuzz.leafIds[fuzz.random.nextInt(fuzz.leafIds.length)];
          apply(
            MzColumnVisibilityChange([
              id,
            ], visible: fuzz.leaf(id).hidden).applyTo(fuzz.columns),
          );
          fuzz.log.add('toggle-hidden $id');
        case 1:
          final id = fuzz.leafIds[fuzz.random.nextInt(fuzz.leafIds.length)];
          apply(
            MzColumnMinimizeChange([
              id,
            ], minimized: !fuzz.leaf(id).minimized).applyTo(fuzz.columns),
          );
          fuzz.log.add('toggle-minimized $id');
        case 2 when fuzz.groupIds.isNotEmpty:
          final id = fuzz.groupIds[fuzz.random.nextInt(fuzz.groupIds.length)];
          apply(
            MzColumnFoldChange(
              id,
              expanded: !fuzz.group(id)!.expanded,
            ).applyTo(fuzz.columns),
          );
          fuzz.log.add('toggle-group $id');
        case 3 when fuzz.items.length > 1:
          final at = fuzz.random.nextInt(fuzz.items.length);
          fuzz.log.add('remove ${fuzz.items[at]}');
          setOuter(() => fuzz.items.removeAt(at));
        case 4:
          final at = fuzz.random.nextInt(fuzz.items.length + 1);
          final item = _Item(fuzz.nextId++);
          fuzz.log.add('insert $item at $at');
          setOuter(() => fuzz.items.insert(at, item));
        case 5 when fuzz.mode == _Rows.grouped:
          final g = fuzz.random.nextInt(fuzz.groups);
          fuzz.log.add('toggle-rows $g');
          setOuter(() {
            if (!fuzz.collapsed.remove(g)) fuzz.collapsed.add(g);
          });
        case 6 when scrolls.body.hasClients:
          final to =
              fuzz.random.nextDouble() * scrolls.body.position.maxScrollExtent;
          scrolls.body.jumpTo(to);
          fuzz.log.add('scroll-x $to');
        default:
          break;
      }
      await tester.pump();
      expect(tester.takeException(), isNull, reason: state());
    }

    final (name, modifiers, key) = _keys[fuzz.random.nextInt(_keys.length)];
    final rangeBefore = controller.range.ranges.lastOrNull;
    final before = controller.cursor.value;
    // The focused cell before the key, as legacy's `hasFocusCell`: none
    // on a header cell or a group row (which holds the focus as a row).
    final shownBefore = before == null ? null : _shownRowOf(before, fuzz.shown);
    final focusBefore =
        before == null ||
            shownBefore == null ||
            !fuzz.shown.rowKindAt(shownBefore).isRow
        ? null
        : (before.rowKey, before.column);
    final scrollBefore = _Scrolls.of(scrolls.body);
    final rowsBefore = _Scrolls.of(scrolls.rows);
    fuzz.log.add(name);
    for (final modifier in modifiers) {
      await tester.sendKeyDownEvent(modifier);
    }
    await tester.sendKeyEvent(key);
    for (final modifier in modifiers.reversed) {
      await tester.sendKeyUpEvent(modifier);
    }
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 30));
    expect(tester.takeException(), isNull, reason: state());

    // An editor holding focus: Escape (or Tab) leaves it; the table keeps
    // the keys otherwise.
    if (!node.hasPrimaryFocus) {
      if (fuzz.random.nextBool()) {
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        fuzz.log.add('escape(editor)');
      } else {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        fuzz.log.add('tab(editor)');
      }
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 30));
      expect(tester.takeException(), isNull, reason: state());
      // The keys go to the table (Tab may have left it).
      if (!node.hasPrimaryFocus) node.requestFocus();
      // A reveal waits for a scroll in flight (the editor's caret reveal
      // animates): let it end.
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      continue;
    }

    // The rows a page key scrolls come to rest, also those of the key before,
    // which the reveal of a cell waits for.
    while (scrolls.rows.hasClients &&
        scrolls.rows.position.isScrollingNotifier.value) {
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();
    }
    _check(
      tester,
      controller,
      fuzz,
      scrolls,
      name: name,
      rangeBefore: rangeBefore,
      editBefore: before != null && before.active ? before : null,
      focusBefore: focusBefore,
      scrollBefore: scrollBefore,
      rowsBefore: rowsBefore,
      state,
    );
  }
}

void _check(
  WidgetTester tester,
  MzTableController controller,
  _Fuzz fuzz,
  _Scrolls scrolls,
  String Function() state, {
  required String name,
  required MzCellRange? rangeBefore,
  required MzCellPosition? editBefore,
  required (Object?, Object?)? focusBefore,
  required double scrollBefore,
  required double rowsBefore,
}) {
  final at = controller.cursor.value;
  final rows = fuzz.shown;
  final result = solutionOf(tester);
  final display = {
    ...result.leadingIds,
    ...result.bodyIds,
    ...result.trailingIds,
  };

  bool shows(Object? id) =>
      display.contains(id) &&
      !(fuzz.leafIds.contains(id) && fuzz.leaf(id!).minimized) &&
      !result.budgetMinimizedIds.contains(id) &&
      (result.widthById[id] ?? 0) > 0;

  if (fuzz.rowEdits &&
      editBefore != null &&
      (at?.active ?? false) &&
      MzScreenPointer.cursor(at!).rowIn(rows) != null &&
      shows(at.column) &&
      !name.endsWith('tab')) {
    // An open row edit whose cell shows takes Tab and Shift+Tab alone and
    // leaves the other keys to its field: they move neither the edit nor the
    // columns. A page key the field does not take scrolls the rows, as round a
    // text field in a `ListView`; no other key does.
    expect(
      (at.rowKey, at.column, _Scrolls.of(scrolls.body)),
      (editBefore.rowKey, editBefore.column, scrollBefore),
      reason: '$name moved an open edit; ${state()}',
    );
    if (!name.startsWith('page')) {
      expect(
        _Scrolls.of(scrolls.rows),
        rowsBefore,
        reason: '$name scrolled the rows of an open edit; ${state()}',
      );
    }
    return;
  }
  // Row focus: Left and Right (with Shift too) scroll the columns a step,
  // as in a list, and leave the focus where it is.
  final horizontal = name.endsWith('left') || name.endsWith('right');
  if (fuzz.rowMode && horizontal && focusBefore != null) {
    expect(
      (at?.rowKey, at?.column),
      focusBefore,
      reason: 'row focus moved on $name; ${state()}',
    );
    final forward = name.endsWith('right') != fuzz.rtl;
    final scroll = _Scrolls.of(scrolls.body);
    final max = scrolls.body.hasClients
        ? scrolls.body.position.maxScrollExtent
        : 0.0;
    // With pinned columns alone there is no column to scroll to.
    expect(
      result.bodyIds.isEmpty ||
          (forward
              ? scroll > scrollBefore || scrollBefore >= max - 0.5
              : scroll < scrollBefore || scrollBefore <= 0.5),
      isTrue,
      reason: '$name scrolled $scrollBefore to $scroll (max $max); ${state()}',
    );
  }
  final moved = _moves.contains(name) && !(fuzz.rowMode && horizontal);
  // A range the keys made or extended stays in columns that show.
  final ranges = controller.range.ranges;
  if ((name.startsWith('shift+') && name != 'shift+tab' || name == 'ctrl+a') &&
      ranges.isNotEmpty &&
      ranges.last != rangeBefore) {
    final range = ranges.last;
    expect(
      display.contains(range.anchorColumn) &&
          display.contains(range.focusColumn) &&
          range.anchorColumn != 'select' &&
          range.focusColumn != 'select',
      isTrue,
      reason: 'range $range; ${state()}',
    );
  }

  if (!moved || at == null || at.column == null || at.isHeader) return;
  // Tab past the last cell (or Shift+Tab before the first) lets the focus
  // leave the table: nothing moves.
  if (name.endsWith('tab') && (at.rowKey, at.column) == focusBefore) return;
  // With no column that shows, nothing can take the focus.
  if (!display.any(shows)) return;
  // The cursor names its row by its key; the row that shows its focus is
  // the one with that key in the rows now, or while that row is gone the
  // one in its place (blueprint 2.2, `handsFocusOn`; legacy's cursor
  // moved there itself).
  final shownAt = _shownRowOf(at, rows);
  // No row shows it only when no data row is left to stand in (legacy's
  // cursor then had no focused cell).
  if (shownAt == null) {
    expect(
      [for (var i = 0; i < rows.rowCount; i++) i]
          .any((i) => rows.rowKindAt(i).isRow),
      isFalse,
      reason: 'focused row gone; ${state()}',
    );
    return;
  }
  final index = shownAt;
  // A group row holds the focus as a row: no cell is focused.
  if (!rows.rowKindAt(index).isRow) return;
  final id = at.column!;
  expect(shows(id), isTrue, reason: 'focused column does not show; ${state()}');
  if (fuzz.restrict) {
    expect(
      fuzz.mayActivate(MzTableVicinity(row: index, column: id)),
      isTrue,
      reason: 'focused cell may not take the focus; ${state()}',
    );
  }

  // Scrolled into view: its row shows whole below the header, and the
  // column shows (as much of it as fits its region).
  final rowFinder = dataRow(index);
  expect(rowFinder, findsOneWidget, reason: 'row not built; ${state()}');
  final rowRect = tester.getRect(rowFinder);
  final tableRect = tester.getRect(find.byType(MzTable));
  final headerBottom = tester.getRect(headerRow()).bottom;
  expect(
    rowRect.top >= headerBottom - 0.5 &&
        rowRect.bottom <= tableRect.bottom + 0.5,
    isTrue,
    reason: 'row $rowRect not below $headerBottom in $tableRect; ${state()}',
  );

  final width = result.widthById[id]!;
  final scroll = _Scrolls.of(scrolls.body);
  // Tab from the last cell to edit ends the edit where it is: in row focus the
  // row takes the focus back, and the columns stay as they are.
  if (fuzz.rowMode &&
      name.endsWith('tab') &&
      editBefore?.rowKey == at.rowKey &&
      scroll == scrollBefore) {
    return;
  }
  var covered = 0;
  for (var x = 0.5; x < result.viewportWidth; x += 1) {
    if (result.shownColumnAt(
          x,
          scroll: scroll,
          leadingScrollAreaScroll: _Scrolls.of(scrolls.leading),
          trailingScrollAreaScroll: _Scrolls.of(scrolls.trailing),
        ) ==
        id) {
      covered++;
    }
  }
  // The room a column has: its scroll area's, else the body's less the
  // scrolled-past columns that stick over it (those before it at the
  // leading edge, those after it at the trailing edge).
  var room =
      result.viewportWidth -
      result.leadingPinnedWidth -
      result.trailingPinnedWidth;
  if (result.leadingScrollAreaIds.contains(id)) {
    room = result.leadingScrollAreaWidth;
  } else if (result.trailingScrollAreaIds.contains(id)) {
    room = result.trailingScrollAreaWidth;
  } else if (result.bodyIds.contains(id)) {
    var after = false;
    for (final other in result.bodyIds) {
      if (other == id) {
        after = true;
      } else if (result.pinById[other] ==
          (after
              ? MzColumnPin.trailingWhenScrolledPast
              : MzColumnPin.leadingWhenScrolledPast)) {
        room -= result.widthById[other]!;
      }
    }
  } else if (result.leadingPinnedWidth + result.trailingPinnedWidth <=
      result.viewportWidth) {
    room = width;
  } else {
    // Pinned columns wider than the table: some cannot show.
    room = 0;
  }
  expect(
    covered >= min(width, room).floor() - 1,
    isTrue,
    reason:
        'column $id shows $covered of $width (room $room, scroll $scroll, '
        'pins ${result.leadingPinnedWidth}/${result.trailingPinnedWidth}, '
        'span ${result.shownSpanOf(id, scroll: scroll)}); ${state()}',
  );
}

void main() {
  // fuzz_seeds.dart says how to run more, or one.
  for (final seed in fuzzSeeds(_seeds, first: 1)) {
    testWidgets(
      'keys keep the focused cell on a cell that shows (seed $seed)',
      (tester) async {
        await _run(tester, seed);
      },
    );
  }
  // A removed focused row handed the focus to a cell that refuses it
  // (cells that refuse the focus, seeds 9 and 16).
  testWidgets('keys keep the focused cell on a cell that shows (seed 16)', (
    tester,
  ) async {
    await _run(tester, 16);
  });
  // Rows laid out after the columns shrank took the offset the rows had
  // before and sprang back, leaving the focused cell partly out of view.
  testWidgets(
    'keys keep the focused cell on a cell that shows (seed 20038, 80 steps)',
    (tester) async {
      await _run(tester, 20038, steps: 80);
    },
  );
}
