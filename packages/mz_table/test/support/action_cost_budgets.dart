// The 100,000-row ACTION COST MATRIX: what one user action costs, counted,
// in every case of the contract's speed rules (locked-architecture.md,
// "Speed rules"): rows keyed or not, flat or grouped (groups of 100, and
// 2 groups of 50,000), MzTable or MzSliverTable.
//
// Each action is counted four ways: delegate reads (every call the table
// makes into the app's rows), data row builds (the table's row widgets,
// [RowTypes]), render layouts and real paints (re-recordings), from the
// action to the end of its frame. The test files that run it are the
// `*_actions_cost_test` files next to the library each action belongs to;
// the legacy table's:
// legacy/core/mz_sliver_table_actions_cost_test (data and parent rebuilds),
// legacy/navigation/mz_table_navigation_actions_cost_test (click, keys,
// jump), legacy/selection/mz_table_selection_actions_cost_test (select all,
// copy), legacy/editing/mz_table_editing_actions_cost_test (Enter, typing)
// and legacy/columns/mz_column_plan_actions_cost_test (hide, resize, drag).
//
// Each action names the event it must fire (a cursor change, a range, a
// resize step, ...): a case whose action fired nothing fails, so no budget
// passes an action that did nothing (audit 7 P7-5: the resize step drove
// fixed columns and saw no event in all 18 cases). The tables use the
// table's defaults where an app would (Ctrl+A in the default select-all
// scope, P7-1) and resizable columns.
//
// Budgets are in units of shown rows (the data rows a table mounts at
// [viewSize], [ActionTarget.shownRows]). Reads and row builds are the
// contract's O(visible) targets; each action's layouts and paints are what
// it cost at audit 8 in its dearest case plus about 15% (audit 8 L3: the
// O(visible) 16 per row let a 5x regression pass). A width or a column
// place moves cells and builds no row (contract "Speed rules", the drag
// row). Never raise one. A case today's code
// fails is listed in [knownFailures] with the stage of the plan (audit
// section 7) that fixes it and the number measured; the test is skipped
// with that reason, and the stage deletes the entry when it passes.
//
// The matrix runs on either table (the legacy one or the new one): the
// actions, cases and budgets are here, and each table gives its
// [ActionTarget], which builds an [ActionTable] of a case and tells its
// rows ([RowTypes]). The legacy table's is in
// test/legacy/support/action_cost_budgets.dart.

import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'cost_probe.dart' show Allocations, total;
import 'perf_harness.dart';

/// How the rows are known.
enum ActionKeys {
  /// No row keys: a row is its index.
  unkeyed,

  /// Keyed, with the source's own key index (`indexOfRowKey`), as a data
  /// layer gives it.
  keyed,

  /// Keyed, with no key index (`MzTable.list(rowKey:)`): the table finds
  /// keys by searching outward from their last place.
  noIndex,
}

/// How the rows are grouped.
enum ActionRows {
  /// Data rows only.
  flat,

  /// Groups of 100 rows.
  grouped,

  /// 2 groups of 50,000 rows.
  twoGroups,
}

/// The table widget.
enum ActionForm { box, sliver }

/// One table of the matrix.
@immutable
final class ActionCase {
  const ActionCase(this.keys, this.rows, this.form);

  final ActionKeys keys;
  final ActionRows rows;
  final ActionForm form;

  bool get keyed => keys != ActionKeys.unkeyed;
  bool get grouped => rows != ActionRows.flat;

  String get id => '${keys.name}/${rows.name}/${form.name}';

  static final List<ActionCase> all = [
    for (final keys in ActionKeys.values)
      for (final rows in ActionRows.values)
        for (final form in ActionForm.values) ActionCase(keys, rows, form),
  ];

  @override
  String toString() => id;
}

/// What one action cost.
@immutable
final class ActionCost {
  const ActionCost({
    required this.reads,
    required this.rowBuilds,
    required this.layouts,
    required this.paints,
    this.elements = 0,
  });

  final int reads;
  final int rowBuilds;
  final int layouts;
  final int paints;

  /// Elements made (mounted anew).
  final int elements;

  @override
  String toString() =>
      'reads=$reads rowBuilds=$rowBuilds layouts=$layouts paints=$paints '
      'elements=$elements';
}

/// A budget per action, in units of [ActionTarget.shownRows]: at most
/// `reads x shown` delegate reads, `rowBuilds x shown` row builds and so
/// on, plus
/// [headerSlack] for the header row and the group rows around the view.
///
/// The default is the contract's "O(visible)": every row on screen may
/// be read, built, laid out and painted a bounded number of times. The
/// constants are generous on purpose: what they catch is work that grows
/// with the 100,000 rows, not a few more reads per row. The matrix's own
/// actions set [reads], [layouts] and [paints] to their measured cost (in
/// fractions of a row, in their dearest case) plus about 15%, rounded up
/// to a quarter row (reads at audit 9, 767beb15f: audit 9 L, the default
/// 32 let 1,344 reads pass where the dearest action made 388).
@immutable
final class ActionBudget {
  const ActionBudget({
    this.reads = 32,
    this.rowBuilds = 1,
    this.layouts = 16,
    this.paints = 16,
    this.elements,
  });

  final num reads;
  final int rowBuilds;
  final num layouts;
  final num paints;

  /// The elements the action may make in all (not per row), or null for
  /// no bound.
  final int? elements;

  /// Rows besides the data rows on screen: the header row, a group row
  /// above and below the view.
  static const headerSlack = 4;

  /// The cost [shown] rows on screen allow.
  ActionCost limit(int shown) => ActionCost(
    reads: (reads * (shown + headerSlack)).ceil(),
    rowBuilds: rowBuilds * (shown + headerSlack),
    layouts: (layouts * (shown + headerSlack)).ceil(),
    paints: (paints * (shown + headerSlack)).ceil(),
    elements: elements ?? -1,
  );
}

/// O(visible): each row on screen may be read a few times, built once,
/// and lay out and paint a few of its parts.
const _visible = ActionBudget();

/// The action, what it needs and its budget.
@immutable
final class MatrixAction {
  const MatrixAction(
    this.name, {
    required this.run,
    required this.fires,
    this.setUp,
    this.budget = _visible,
    this.needsKeys = false,
    this.selection = ActionSelection.rows,
    this.inlineStyle = false,
    this.rows,
    this.pendingEdits = 0,
    this.keylessSearch = false,
    this.widgetColumns = false,
  });

  final String name;

  /// Before the counts (the table mounted).
  final Future<void> Function(WidgetTester, ActionTable)? setUp;

  /// The action; its frame is pumped after it, inside the counts.
  final Future<void> Function(WidgetTester, ActionTable) run;
  final ActionBudget budget;

  /// What the action must make happen inside the counts: a case that
  /// sees no such event fails, so a budget never passes an action that
  /// did nothing (audit 7 P7-5).
  final ActionEvent fires;

  /// Editing and row selection follow data: they need keys (contract,
  /// "Rows without keys").
  final bool needsKeys;
  final ActionSelection selection;

  /// The table gets a new inline row-style closure each build.
  final bool inlineStyle;

  /// The only row shape the action runs in, or null for all of them.
  final ActionRows? rows;

  /// How many rows the app holds pending edits of
  /// (`MzTableEditing.pending`), given as a new map of equal values each
  /// build: the first rows, those on screen among them.
  final int pendingEdits;

  /// The action changes the data under a key the screen points at: in a
  /// keyed source with neither a key index nor a change report
  /// ([ActionKeys.noIndex]) the table learns where the key went (or that
  /// it is gone) only by reading the rows, the one search per data change
  /// contract rule 6 allows: at most [keylessSearchRows] x the row count
  /// more reads on the action, and nothing more on the next
  /// [followUpActions] parent rebuilds, each within [budget] (the search is
  /// never per frame or per click).
  final bool keylessSearch;

  /// Row counts one data change may read in a keyless search.
  static const keylessSearchRows = 2;

  /// The parent rebuilds after a keyless search that must cost [budget].
  static const followUpActions = 3;

  /// The columns show widget cells (`MzColumn.cellBuilder`, a stateless
  /// `Text`) instead of painted text.
  final bool widgetColumns;
}

/// What an action makes happen, as the table reports it to the app (or
/// as the app changes the table): each [ActionTable] records these.
enum ActionEvent {
  /// The cursor moved (`MzTableNavigation.onCursorChanged`).
  cursor,

  /// The cell range changed (`MzTableSelection.onRangeChanged`).
  range,

  /// The row selection changed (`MzTableSelection.onChanged`).
  rowSelection,

  /// Cells went to the clipboard (`Clipboard.setData`).
  copy,

  /// The rows scrolled (a vertical `ScrollUpdateNotification`).
  scroll,

  /// The columns scrolled ([ActionTable.columnScroll] moved).
  sideways,

  /// The app built the table again.
  rebuild,

  /// The app gave the table another list of rows.
  rowsChanged,

  /// The app gave the table another list of columns.
  columnsChanged,

  /// A column resize reported a step (`MzColumnResizeUpdate`) and the
  /// app's width of the column changed.
  resize,

  /// A column drag reported a step (`MzColumnReorderUpdate`).
  reorder,
}

/// The selection a table of an action has.
enum ActionSelection {
  /// Rows, Ctrl+A lists the rows it ticks (keyed cases only).
  rows,

  /// Rows, Ctrl+A selects every row of the query and reads none
  /// (`MzSelectAllScope.all`; keyed cases only).
  every,

  /// A cell range (Shift+arrows, Ctrl+A selects every cell).
  range,
}

// ---- The actions ----------------------------------------------------------

/// Where a click lands: the cell of column c1 in the 4th row on screen.
const clickAt = Offset(180, 135);

/// Another row (the 8th), same column.
const clickOtherAt = Offset(180, 255);

Future<void> click(WidgetTester tester, [Offset at = clickAt]) async {
  await tester.tapAt(at);
  await tester.pump(kDoubleTapTimeout);
}

Future<void> key(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  LogicalKeyboardKey? modifier,
}) async {
  if (modifier != null) await tester.sendKeyDownEvent(modifier);
  await tester.sendKeyEvent(key);
  if (modifier != null) await tester.sendKeyUpEvent(modifier);
}

Future<void> ctrl(WidgetTester tester, LogicalKeyboardKey k) =>
    key(tester, k, modifier: LogicalKeyboardKey.controlLeft);

Future<void> shift(WidgetTester tester, LogicalKeyboardKey k) =>
    key(tester, k, modifier: LogicalKeyboardKey.shiftLeft);

/// Click, then pump the frame.
Future<void> _clicked(WidgetTester tester, ActionTable table) async {
  await click(tester);
  await tester.pump();
}

/// The vertical scroll of the table.
ScrollPosition vertical(WidgetTester tester) => scrollOf(tester, Axis.vertical);

/// The x of the edge between columns c1 and c2 in the header.
const _edgeC1C2 = 239.0;

/// The header row's y.
const _headerY = 15.0;

/// The cursor (navigation), the actions on the cursor.
final navigationActions = <MatrixAction>[
  MatrixAction(
    'click',
    fires: ActionEvent.cursor,
    run: (tester, table) => click(tester),
    budget: const ActionBudget(reads: 4.5, layouts: 0.75, paints: 4.5),
  ),
  MatrixAction(
    'click another row',
    fires: ActionEvent.cursor,
    setUp: _clicked,
    run: (tester, table) => click(tester, clickOtherAt),
    budget: const ActionBudget(reads: 4.75, layouts: 0.25, paints: 0.5),
  ),
  MatrixAction(
    'arrow down',
    fires: ActionEvent.cursor,
    setUp: _clicked,
    run: (tester, table) => key(tester, LogicalKeyboardKey.arrowDown),
    budget: const ActionBudget(reads: 0.5, layouts: 0.25, paints: 0.5),
  ),
  MatrixAction(
    'arrow up',
    fires: ActionEvent.cursor,
    setUp: _clicked,
    run: (tester, table) => key(tester, LogicalKeyboardKey.arrowUp),
    budget: const ActionBudget(reads: 0.75, layouts: 0.25, paints: 0.5),
  ),
  MatrixAction(
    'arrow right',
    fires: ActionEvent.cursor,
    setUp: _clicked,
    run: (tester, table) => key(tester, LogicalKeyboardKey.arrowRight),
    budget: const ActionBudget(reads: 0.5, layouts: 0.25, paints: 0.25),
  ),
  MatrixAction(
    'tab',
    fires: ActionEvent.cursor,
    setUp: _clicked,
    run: (tester, table) => key(tester, LogicalKeyboardKey.tab),
    budget: const ActionBudget(reads: 0.25, layouts: 0.25, paints: 0.25),
  ),
  MatrixAction(
    'jump to the middle',
    fires: ActionEvent.scroll,
    setUp: _clicked,
    run: (tester, table) async {
      final v = vertical(tester);
      v.jumpTo(v.maxScrollExtent / 2);
    },
    budget: const ActionBudget(reads: 7, layouts: 3.75, paints: 2.75),
  ),
  MatrixAction(
    'ctrl+end',
    fires: ActionEvent.cursor,
    setUp: _clicked,
    run: (tester, table) => ctrl(tester, LogicalKeyboardKey.end),
    budget: const ActionBudget(reads: 7.5, layouts: 3.75, paints: 3),
  ),
];

/// Selection and the clipboard.
final selectionActions = <MatrixAction>[
  MatrixAction(
    'shift+down',
    fires: ActionEvent.range,
    selection: ActionSelection.range,
    setUp: _clicked,
    run: (tester, table) => shift(tester, LogicalKeyboardKey.arrowDown),
    budget: const ActionBudget(reads: 0.5, layouts: 0.25, paints: 0.5),
  ),
  MatrixAction(
    'shift+right',
    fires: ActionEvent.range,
    selection: ActionSelection.range,
    setUp: _clicked,
    run: (tester, table) => shift(tester, LogicalKeyboardKey.arrowRight),
    budget: const ActionBudget(reads: 0.25, layouts: 0.25, paints: 0.25),
  ),
  MatrixAction(
    'ctrl+a (rows)',
    fires: ActionEvent.rowSelection,
    selection: ActionSelection.every,
    needsKeys: true,
    setUp: _clicked,
    run: (tester, table) => ctrl(tester, LogicalKeyboardKey.keyA),
    budget: const ActionBudget(reads: 7.5, layouts: 0.75, paints: 6.75),
  ),
  MatrixAction(
    'ctrl+a (range)',
    fires: ActionEvent.range,
    selection: ActionSelection.range,
    setUp: _clicked,
    run: (tester, table) => ctrl(tester, LogicalKeyboardKey.keyA),
    budget: const ActionBudget(reads: 0, layouts: 0.25, paints: 2.75),
  ),
  MatrixAction(
    'copy (3 x 3 range)',
    fires: ActionEvent.copy,
    selection: ActionSelection.range,
    setUp: (tester, table) async {
      await _clicked(tester, table);
      for (final k in [
        LogicalKeyboardKey.arrowDown,
        LogicalKeyboardKey.arrowDown,
        LogicalKeyboardKey.arrowRight,
        LogicalKeyboardKey.arrowRight,
      ]) {
        await shift(tester, k);
        await tester.pump();
      }
    },
    run: (tester, table) => ctrl(tester, LogicalKeyboardKey.keyC),
    budget: const ActionBudget(reads: 0.25, layouts: 0.25, paints: 0.25),
  ),
  MatrixAction(
    'click (inline row style)',
    fires: ActionEvent.cursor,
    inlineStyle: true,
    setUp: _clicked,
    run: (tester, table) => click(tester, clickOtherAt),
    budget: const ActionBudget(reads: 4.75, layouts: 0.75, paints: 4.75),
  ),
];

/// The data and the parent: what the app does between actions.
final dataActions = <MatrixAction>[
  MatrixAction(
    'insert a row at the top',
    fires: ActionEvent.rowsChanged,
    setUp: _clicked,
    run: (tester, table) async =>
        table.host.update(() => table.entries = table.inserted()),
    budget: const ActionBudget(reads: 11, layouts: 4, paints: 7.25),
  ),
  MatrixAction(
    'move the first row to the end',
    fires: ActionEvent.rowsChanged,
    setUp: _clicked,
    run: (tester, table) async =>
        table.host.update(() => table.entries = table.movedToEnd()),
    // Every row on screen is one place up; a table without a key index finds
    // each anew.
    budget: const ActionBudget(reads: 7, rowBuilds: 0, layouts: 3, paints: 2.5),
  ),
  MatrixAction(
    'remove the focused row',
    fires: ActionEvent.rowsChanged,
    setUp: _clicked,
    run: (tester, table) async {
      final next = table.withoutRowAt(clickedIndex(table));
      table.host.update(() => table.entries = next);
    },
    // Flutter-exact null rule: +1 build per removed mounted row (its key
    // lookup answers null, so its index builds once to tell the key apart,
    // as SliverMultiBoxAdaptorElement does; the reads of that one row).
    keylessSearch: true,
    budget: const ActionBudget(reads: 7.75, layouts: 3.75, paints: 7),
  ),
  MatrixAction(
    'parent rebuild, focus far away',
    fires: ActionEvent.rebuild,
    setUp: (tester, table) async {
      await _clicked(tester, table);
      vertical(tester).jumpTo(2000 * rowH);
      await tester.pump();
    },
    run: (tester, table) async => table.host.update(),
    budget: const ActionBudget(reads: 4.5, layouts: 0.25, paints: 0.5),
  ),
  MatrixAction(
    'new list object, same rows',
    fires: ActionEvent.rowsChanged,
    setUp: _clicked,
    run: (tester, table) async =>
        table.host.update(() => table.entries = List.of(table.entries)),
    // No row builds (the rows lay out and paint nothing: their render
    // objects compare what they read), and the table's build updates every
    // row on screen at its index (contract A5, A1's bound: O(rows on
    // screen)): at most five values per row, its kind and key as it
    // builds, its key and key index as the new rows generation finds it
    // again, and a grouped row's group (`groupRowOf` / `groupAt`).
    // Rewritten to A1's bound by ix1 (ruling A9-6: no rowRevision).
    budget: const ActionBudget(
      reads: 5,
      rowBuilds: 0,
      layouts: 0.25,
      paints: 0.5,
    ),
  ),
  MatrixAction(
    'expand a 50k group',
    fires: ActionEvent.rowsChanged,
    rows: ActionRows.twoGroups,
    // The first group collapsed, as a data layer reports it.
    setUp: (tester, table) async =>
        table.host.update(() => table.showFirstGroup(collapsed: true)),
    // Its 50,000 rows come back after its group row.
    run: (tester, table) async =>
        table.host.update(() => table.showFirstGroup(collapsed: false)),
    budget: const ActionBudget(reads: 8, layouts: 4, paints: 7.25),
  ),
  MatrixAction(
    'parent rebuild (inline row style)',
    fires: ActionEvent.rebuild,
    inlineStyle: true,
    setUp: _clicked,
    run: (tester, table) async => table.host.update(),
    budget: const ActionBudget(layouts: 0.75, paints: 4.5),
  ),
];

/// Columns.
final columnActions = <MatrixAction>[
  MatrixAction(
    'column hide',
    fires: ActionEvent.columnsChanged,
    setUp: _clicked,
    run: (tester, table) async =>
        table.host.update(() => table.hidden = const {'c2'}),
    budget: const ActionBudget(reads: 4.25, layouts: 2.25, paints: 7),
  ),
  MatrixAction(
    'column resize step (app rebuilds)',
    fires: ActionEvent.resize,
    setUp: (tester, table) async {
      await _clicked(tester, table);
      final g = await tester.startGesture(
        const Offset(_edgeC1C2, _headerY),
        kind: PointerDeviceKind.mouse,
      );
      table.gesture = g;
      await g.moveBy(const Offset(20, 0));
      table.host.update();
      await tester.pump();
      await g.moveBy(const Offset(4, 0));
      table.host.update();
      await tester.pump();
    },
    run: (tester, table) async {
      await table.gesture!.moveBy(const Offset(4, 0));
      table.host.update();
    },
    budget: const ActionBudget(
      reads: 4.25,
      rowBuilds: 0,
      layouts: 1.75,
      paints: 3.5,
    ),
  ),
  MatrixAction(
    'sideways step, widget columns',
    fires: ActionEvent.sideways,
    widgetColumns: true,
    // A 40 pixel a frame sweep until the first column has left reach (as
    // the frame gate's widget-cell sideways scenes, after their warm-up).
    setUp: (tester, table) async {
      for (var i = 1; i <= 11; i++) {
        table.columnScroll.jumpTo(40.0 * i);
        await tester.pump();
      }
    },
    // A column's width (120): a widget column comes into reach in every
    // built row (the cache band's too) and mounts its cell there (6
    // elements a row, about 38 rows), as a list mounts a child that comes
    // in; the one that left unmounts. The header makes its cell of the
    // column (15 elements; it holds State, its sort and resize gestures).
    run: (tester, table) async =>
        table.columnScroll.jumpTo(table.columnScroll.offset + 120),
    // A scroll reads no row.
    budget: const ActionBudget(
      reads: 0,
      rowBuilds: 0,
      layouts: 3,
      paints: 6,
      elements: 250,
    ),
  ),
  MatrixAction(
    'column drag crossing',
    fires: ActionEvent.reorder,
    setUp: (tester, table) async {
      final g = await tester.startGesture(
        const Offset(180, _headerY),
        kind: PointerDeviceKind.mouse,
      );
      table.gesture = g;
      await tester.pump(const Duration(milliseconds: 50));
      // The first move passes the slop, the second lifts the column: the
      // third crosses c2's middle.
      for (var i = 0; i < 2; i++) {
        await g.moveBy(const Offset(25, 0));
        await tester.pump();
      }
    },
    // Past c2's middle: the columns trade places.
    run: (tester, table) => table.gesture!.moveBy(const Offset(25, 0)),
    budget: const ActionBudget(
      reads: 0,
      rowBuilds: 0,
      layouts: 1.5,
      paints: 4.25,
    ),
  ),
];

/// The index in the rows of the row [clickAt] lands on.
int clickedIndex(ActionTable table) =>
    // The header takes the first row's height; a grouped table shows its
    // first group row first.
    (clickAt.dy - rowH) ~/ rowH;

// ---- The table ------------------------------------------------------------

/// The rows of a case, its delegate and its features, on one table.
///
/// Each table implements it with the same rows ([PRow]s, with group rows
/// when grouped) and the same features (see the legacy table's,
/// test/legacy/support/action_cost_budgets.dart).
abstract class ActionTable {
  ActionTable(this.actionCase, this.action);

  final ActionCase actionCase;
  final MatrixAction action;

  /// Every call the table makes into the rows, counted.
  final DelegateCalls calls = DelegateCalls();

  /// What happened, in order: the table's reports and the app's changes
  /// ([MatrixAction.fires]).
  final List<ActionEvent> events = [];

  /// The rows, data rows and group rows.
  List<Object> get entries;
  set entries(List<Object> value);

  /// The ids of the columns the app hides.
  Set<String> hidden = const {};

  /// The host the table is built in ([build]).
  late HostState host;

  /// The pointer an action holds down, if any.
  TestGesture? gesture;

  /// The columns' scroll, of a table on widget columns
  /// ([MatrixAction.widgetColumns]).
  ScrollController get columnScroll;

  /// [entries] with a new data row first (after the first group row when
  /// grouped).
  List<Object> inserted();

  /// [entries] with the first data row last: the group rows below it move,
  /// while the number of rows stays.
  List<Object> movedToEnd();

  /// [entries] without the row at [index].
  List<Object> withoutRowAt(int index);

  /// Shows the 2 groups of 50,000 rows with the first one [collapsed] (its
  /// rows left out), reported as a data layer with a change log reports
  /// it: its rows removed when it collapses, inserted when it opens.
  void showFirstGroup({required bool collapsed});

  /// Expects that the table has every row of [entries] as what it is: a group
  /// row as a header, any other as an item.
  void expectRowKinds(WidgetTester tester, {required String reason});

  Widget build(BuildContext context, HostState host);
}

/// The table one matrix runs on: how it builds the [ActionTable] of a case
/// and its app, and which of its widgets and render objects are rows.
@immutable
final class ActionTarget {
  const ActionTarget({
    required this.table,
    required this.pump,
    required this.shownRows,
    required this.rows,
    this.knownFailures = const [],
    this.countFrame = countActionFrame,
  });

  /// The table of [ActionCase] for [MatrixAction].
  final ActionTable Function(ActionCase actionCase, MatrixAction action) table;

  /// Pumps the table's app of [viewSize].
  final Future<void> Function(WidgetTester tester, Widget table) pump;

  /// The data rows the table mounts at [viewSize], its cache area included
  /// (the O(visible) unit).
  final int Function(WidgetTester tester) shownRows;

  /// The table's rows, for the probe.
  final RowTypes rows;

  /// The cases this table fails today, beside the shared [knownFailures]
  /// (the same rules: a stage deletes its entries when they pass).
  final List<KnownFailure> knownFailures;

  /// Counts one frame of the table's action ([countActionFrame], the
  /// shared probe, unless the table keeps its own counter).
  final FrameCounter countFrame;
}

/// What one counted frame cost: the items of the rows built, the layouts,
/// the paints and the elements made.
typedef FrameCount = ({
  Set<Object?> rowBuildItems,
  int layouts,
  int paints,
  int elements,
});

/// Counts the frame [action] makes, on the rows [rows] tells.
typedef FrameCounter = Future<FrameCount> Function(
  WidgetTester tester,
  Future<void> Function() action, {
  required RowTypes rows,
});

/// The shared probe's [FrameCounter] ([measureFrame]).
Future<FrameCount> countActionFrame(
  WidgetTester tester,
  Future<void> Function() action, {
  required RowTypes rows,
}) async {
  final made = Allocations();
  final probe = await made.record(
    () => measureFrame(tester, action, rows: rows),
  );
  return (
    rowBuildItems: probe.rowBuildItems,
    layouts: probe.layouts,
    paints: probe.paints,
    elements: total(made.of('Element')),
  );
}

// ---- Running one cell of the matrix ---------------------------------------

/// Mounts [action]'s table of [target] for [actionCase], runs its set-up,
/// then counts the action and its frame. Returns the cost and the rows on
/// screen.
Future<(ActionCost, int)> measureAction(
  WidgetTester tester,
  ActionCase actionCase,
  MatrixAction action, {
  required ActionTarget target,
}) async {
  final table = target.table(actionCase, action);
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'Clipboard.setData') {
        table.events.add(ActionEvent.copy);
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
  await target.pump(tester, Host(builder: table.build));
  var shown = target.shownRows(tester);
  if (action.setUp case final setUp?) await setUp(tester, table);
  await tester.pump();
  table.calls.reset();
  table.events.clear();
  // The rows on screen before and after the action, the most of them: in
  // the middle of the rows the cache area reaches above the view too.
  shown = math.max(shown, target.shownRows(tester));
  final probe = await target.countFrame(
    tester,
    () => action.run(tester, table),
    rows: target.rows,
  );
  shown = math.max(shown, target.shownRows(tester));
  // The action happened: a budget never passes an action that did nothing.
  expect(
    table.events,
    contains(action.fires),
    reason: '${action.name} @ $actionCase fired no ${action.fires.name}',
  );
  final reads = table.calls.total;
  // A cost says nothing of a table that goes on with the rows it had.
  table.expectRowKinds(tester, reason: '${action.name} @ $actionCase');
  final cost = ActionCost(
    reads: reads,
    rowBuilds: probe.rowBuildItems.where((item) => item != null).length,
    layouts: probe.layouts,
    paints: probe.paints,
    elements: probe.elements,
  );
  // After a keyless search (contract rule 6): the next parent rebuilds
  // search nothing again, each within the action's own budget.
  if (action.keylessSearch && actionCase.keys == ActionKeys.noIndex) {
    for (var i = 0; i < MatrixAction.followUpActions; i++) {
      table.calls.reset();
      final again = await target.countFrame(
        tester,
        () async => table.host.update(),
        rows: target.rows,
      );
      final limit = action.budget.limit(shown);
      final reason =
          '${action.name} @ $actionCase, parent rebuild ${i + 1} after the '
          'search: reads=${table.calls.total}, budget ${limit.reads}';
      expect(table.calls.total, lessThanOrEqualTo(limit.reads), reason: reason);
      expect(
        again.rowBuildItems.where((item) => item != null),
        isEmpty,
        reason: reason,
      );
    }
  }
  if (table.gesture case final g?) {
    await g.up();
    await tester.pump(const Duration(seconds: 1));
  }
  await unmount(tester);
  return (cost, shown);
}

/// The cases [action] runs in: editing and row selection need keys.
Iterable<ActionCase> casesOf(MatrixAction action) => ActionCase.all.where(
  (c) =>
      (c.keyed || !action.needsKeys) &&
      (action.rows == null || c.rows == action.rows),
);

/// A test per case of each of [actions] on [target], skipped with the
/// known failure's reason ([knownFailures]).
void actionCostTests(
  List<MatrixAction> actions, {
  required ActionTarget target,
}) {
  for (final action in actions) {
    for (final actionCase in casesOf(action)) {
      final skip = knownFailureOf(
        action.name,
        actionCase,
        also: target.knownFailures,
      );
      testWidgets(
        '${action.name} @ $actionCase costs O(visible) at $rowCountBig rows'
        '${skip == null ? '' : ' ($skip)'}',
        (tester) async {
          final (cost, shown) = await measureAction(
            tester,
            actionCase,
            action,
            target: target,
          );
          final visible = action.budget.limit(shown);
          // Contract rule 6: one search per data change for a keyed source
          // with neither a key index nor a change report.
          final limit =
              action.keylessSearch && actionCase.keys == ActionKeys.noIndex
              ? ActionCost(
                  reads:
                      visible.reads +
                      MatrixAction.keylessSearchRows * rowCountBig,
                  rowBuilds: visible.rowBuilds,
                  layouts: visible.layouts,
                  paints: visible.paints,
                  elements: visible.elements,
                )
              : visible;
          // ignore: avoid_print, the numbers are the result
          print(
            'ACTION COST ${action.name} @ $actionCase: $cost (shown $shown)',
          );
          final reason = '${action.name} @ $actionCase: $cost, budget $limit';
          expect(cost.reads, lessThanOrEqualTo(limit.reads), reason: reason);
          expect(
            cost.rowBuilds,
            lessThanOrEqualTo(limit.rowBuilds),
            reason: reason,
          );
          expect(
            cost.layouts,
            lessThanOrEqualTo(limit.layouts),
            reason: reason,
          );
          expect(cost.paints, lessThanOrEqualTo(limit.paints), reason: reason);
          if (limit.elements >= 0) {
            expect(
              cost.elements,
              lessThanOrEqualTo(limit.elements),
              reason: reason,
            );
          }
        },
        skip: skip != null,
      );
    }
  }
}

// ---- Known failures -------------------------------------------------------

/// A case today's code fails: [action] in the cases [cases] matches (a
/// case id with `*` for any part, `a|b` for either), fixed by [stage],
/// with [why] and the number measured [today].
@immutable
final class KnownFailure {
  const KnownFailure(
    this.action,
    this.cases, {
    required this.stage,
    required this.why,
    required this.today,
  });

  final String action;
  final String cases;
  final int stage;
  final String why;
  final String today;

  bool matches(String action, ActionCase actionCase) {
    if (action != this.action) return false;
    final want = cases.split('/');
    final have = actionCase.id.split('/');
    for (var i = 0; i < want.length; i++) {
      if (want[i] != '*' && !want[i].split('|').contains(have[i])) {
        return false;
      }
    }
    return true;
  }

  String get reason => 'fails until stage $stage: $why, today $today';
}

/// The skip reason of [action] in [actionCase], or null when it passes.
String? knownFailureOf(
  String action,
  ActionCase actionCase, {
  List<KnownFailure> also = const [],
}) {
  for (final failure in [...knownFailures, ...also]) {
    if (failure.matches(action, actionCase)) return failure.reason;
  }
  return null;
}

/// The cases today's code fails. A stage deletes its entries when they
/// pass; never add one to hide a regression.
const knownFailures = <KnownFailure>[];
