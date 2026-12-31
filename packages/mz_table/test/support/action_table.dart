// The new table of the 100,000-row action cost matrix: the actions, cases
// and budgets are the shared matrix's (action_cost_budgets.dart); this
// builds the new MzTable and MzSliverTable of each case ([MatrixTable],
// [MatrixRows]) and runs the matrix on them ([matrixTarget]), as
// legacy/support/action_cost_budgets.dart does for the legacy table.

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/rows/raw_mz_table_row.dart';

import 'action_cost_budgets.dart';
import 'perf_harness.dart';
import 'row_runs.dart';
import 'table_harness.dart' show pumpBigTable, tableRows;

/// The new table, for the shared matrix.
final matrixTarget = ActionTarget(
  table: MatrixTable.new,
  pump: pumpBigTable,
  shownRows: shownDataRows,
  rows: tableRows,
);

/// The new table at [rowCountHuge] rows, for the scale guard
/// (table/mz_table_action_matrix_scale_cost_test).
final matrixTargetHuge = ActionTarget(
  table: (actionCase, action) =>
      MatrixTable(actionCase, action, rowCount: rowCountHuge),
  pump: pumpBigTable,
  shownRows: shownDataRows,
  rows: tableRows,
);

/// The data rows the table mounts.
int shownDataRows(WidgetTester tester) => find
    .byWidgetPredicate(
      (w) => w is RawMzTableRow && w.role == MzTableRowRole.data,
    )
    .evaluate()
    .length;

/// The [count] rows of a case ([rowCountBig] or [rowCountHuge]): [PRow]s,
/// and a group row every 100 rows (or two groups of half the rows).
List<Object> matrixEntries(ActionRows rows, [int count = rowCountBig]) =>
    switch (rows) {
      ActionRows.flat => List<Object>.of(_rowsOf(count)),
      ActionRows.grouped => _grouped(100, count),
      ActionRows.twoGroups => _grouped(count ~/ 2, count),
    };

List<PRow> _rowsOf(int count) => count == rowCountHuge ? hugeRows : bigRows;

List<Object> _grouped(int size, int count, {bool firstCollapsed = false}) => [
  for (var g = 0; g < count ~/ size; g++) ...[
    MzTableGroup(
      key: 'g$g',
      columnId: 'c0',
      value: 'g$g',
      depth: 0,
      count: size,
      collapsed: g == 0 && firstCollapsed,
    ),
    if (g != 0 || !firstCollapsed) ..._rowsOf(count).skip(g * size).take(size),
  ],
];

/// The rows of a table as its data layer keeps them: with their key index
/// and their runs, each made once per list, outside the counts.
final class _MatrixData {
  _MatrixData(this.entries);

  /// The [count] rows every table of [rows] starts with: one list, which no
  /// table writes to.
  factory _MatrixData.startOf(ActionRows rows, int count) =>
      _starts[(rows, count)] ??= _MatrixData(
        List.unmodifiable(matrixEntries(rows, count)),
      );

  static final _starts = <(ActionRows, int), _MatrixData>{};

  final List<Object> entries;

  late final Map<Object, int> index = {
    for (var i = 0; i < entries.length; i++)
      if (entries[i] case final PRow r) r.id: i,
  };

  late final MzTableRowRuns runs = matrixRunsOf(entries);
}

/// The rows of a case, its delegate and its features, on the new table.
final class MatrixTable extends ActionTable {
  MatrixTable(super.actionCase, super.action, {this.rowCount = rowCountBig})
    : _data = _MatrixData.startOf(actionCase.rows, rowCount);

  /// The rows of the case: [rowCountBig] or [rowCountHuge].
  final int rowCount;

  _MatrixData _data;
  List<Object>? _built;

  @override
  List<Object> get entries => _data.entries;

  @override
  set entries(List<Object> value) => _data = _MatrixData(value);

  MzSelectedRows selected = MzSelectedRows.none;

  /// The columns [hidden] leaves, a new list only when [hidden] changes
  /// (as an app keeps its columns in a field): a new list of the same
  /// columns is a new plan (R13), which this matrix does not measure.
  List<MzColumnNode> _shown(Set<String> hidden) {
    if (!identical(hidden, _shownFor) || !identical(_app, _shownFrom)) {
      if (_shownFrom != null) events.add(ActionEvent.columnsChanged);
      _shownFor = hidden;
      _shownFrom = _app;
      _shownColumns = [
        for (final column in _app)
          if (!hidden.contains((column as MzColumn).id)) column,
      ];
    }
    return _shownColumns;
  }

  Set<String>? _shownFor;
  List<MzColumnNode>? _shownFrom;

  /// The app's columns: a reorder or resize end applied to them.
  late List<MzColumnNode> _app = _columns;
  List<MzColumnNode> _shownColumns = const [];

  /// The columns, read from [entries] by index, made once: resizable, so
  /// a resize step resizes (audit 7 P7-5); widget cells for an action on
  /// widget columns.
  late final List<MzColumnNode> _columns = [
    for (var c = 0; c < columnCountBig; c++)
      if (action.widgetColumns)
        MzColumn(
          id: 'c$c',
          title: 'C$c',
          width: const MzColumnWidth.resizable(120),
          drivesHeight: false,
          cellBuilder: (_, cell) => Text(_textAt(cell.row, c)),
        )
      else
        MzColumn(
          id: 'c$c',
          title: 'C$c',
          width: const MzColumnWidth.resizable(120),
          text: (i) => _textAt(i, c),
        ),
  ];

  String _textAt(int i, int c) {
    Calls.text++;
    return switch (entries[i]) {
      final PRow row => row.at(c),
      _ => '',
    };
  }

  @override
  void showFirstGroup({required bool collapsed}) =>
      entries = _grouped(rowCount ~/ 2, rowCount, firstCollapsed: collapsed);

  @override
  void expectRowKinds(WidgetTester tester, {required String reason}) {
    // Read only, for the kinds the list lays out.
    // ignore: invalid_use_of_internal_member
    final lists = tester.allRenderObjects.whereType<RenderMzSliver>().toSet();
    final list = lists.single;
    const header = 1;
    // The strip of the sideways scrollbar can follow the rows.
    final after = list.itemCount - header - entries.length;
    expect(after, anyOf(0, 1), reason: reason);
    // The group rows and the rows beside them, where a kind that the list had
    // before a change shows.
    final places = {
      0,
      for (final (i, entry) in entries.indexed)
        if (entry is MzTableGroup) ...[i - 1, i, i + 1],
    }.where((i) => i >= 0 && i < entries.length);
    expect(
      {for (final i in places) i: list.kindOf(header + i).isItem},
      {for (final i in places) i: entries[i] is PRow},
      reason: reason,
    );
  }

  @override
  List<Object> inserted() {
    final at = actionCase.grouped ? 1 : 0;
    return [...entries.take(at), PRow(rowCount + 1), ...entries.skip(at)];
  }

  @override
  List<Object> movedToEnd() {
    final at = actionCase.grouped ? 1 : 0;
    return [...entries.take(at), ...entries.skip(at + 1), entries[at]];
  }

  @override
  List<Object> withoutRowAt(int index) {
    expect(entries[index], isA<PRow>(), reason: 'a data row is focused');
    return [...entries.take(index), ...entries.skip(index + 1)];
  }

  /// The features, made once (as an app keeps them in fields), each
  /// recording what it reports into [ActionTable.events].
  late final _navigation = MzTableNavigation.cells(
    onCursorChanged: (_) => events.add(ActionEvent.cursor),
  );
  late final _range = MzTableSelection.cells(
    onRangeChanged: (_) => events.add(ActionEvent.range),
  );
  late final _reordering = MzColumnReordering(
    onReorder: (event) {
      if (event is MzColumnReorderUpdate) events.add(ActionEvent.reorder);
      if (event is MzColumnReorderEnd) {
        host.update(() => _app = event.applyTo(_app));
      }
    },
  );
  late final _resizing = MzColumnResizing(
    onResize: (event) {
      if (event case MzColumnResizeUpdate(:final widths)
          when widths.isNotEmpty) {
        events.add(ActionEvent.resize);
      }
      if (event is MzColumnResizeEnd) {
        host.update(() => _app = event.applyTo(_app));
      }
    },
  );

  bool _onScroll(ScrollUpdateNotification notification) {
    if (notification.metrics.axis == Axis.vertical) {
      events.add(ActionEvent.scroll);
    }
    return false;
  }

  @override
  late final ScrollController columnScroll = () {
    final controller = ScrollController()
      ..addListener(() => events.add(ActionEvent.sideways));
    addTearDown(controller.dispose);
    return controller;
  }();

  /// The tables' columns scroll: [columnScroll] on widget columns.
  ScrollableDetails? get _horizontal => action.widgetColumns
      ? ScrollableDetails.horizontal(controller: columnScroll)
      : null;

  @override
  Widget build(BuildContext context, HostState host) {
    this.host = host;
    events.add(ActionEvent.rebuild);
    final c = actionCase;
    if (!identical(_built, entries)) {
      if (_built != null) events.add(ActionEvent.rowsChanged);
      _built = entries;
    }
    final delegate = MatrixRows(
      entries,
      calls,
      keys: c.keys,
      // Only a keyed case reads the index.
      index: c.keys == ActionKeys.keyed ? _data.index : const {},
      runs: _data.runs,
    );
    final style = action.inlineStyle ? MzTableStyle(row: (_) => null) : null;
    final columns = _shown(hidden);
    final selection = switch (action.selection) {
      ActionSelection.range => _range,
      _ when c.keyed => MzTableSelection.rows(
        selected: selected,
        selectAll: action.selection == ActionSelection.every
            ? MzSelectAllScope.all
            : MzSelectAllScope.loaded,
        onChanged: (change) {
          events.add(ActionEvent.rowSelection);
          host.update(() => selected = change.applyTo(selected));
        },
      ),
      _ => null,
    };
    final navigation = _navigation;
    const clipboard = MzTableClipboard();
    final reordering = _reordering;
    final resizing = _resizing;
    final grouping = c.grouped ? const MzTableGrouping() : null;
    final table = switch (c.form) {
      ActionForm.box => MzTable(
        delegate: delegate,
        columns: columns,
        style: style,
        selection: selection,
        navigation: navigation,
        clipboard: clipboard,
        columnReordering: reordering,
        columnResizing: resizing,
        grouping: grouping,
        horizontalDetails: _horizontal,
      ),
      ActionForm.sliver => CustomScrollView(
        slivers: [
          MzSliverTable(
            delegate: delegate,
            columns: columns,
            style: style,
            selection: selection,
            navigation: navigation,
            clipboard: clipboard,
            columnReordering: reordering,
            columnResizing: resizing,
            grouping: grouping,
            horizontalDetails: _horizontal,
          ),
        ],
      ),
    };
    return NotificationListener<ScrollUpdateNotification>(
      onNotification: _onScroll,
      child: table,
    );
  }
}

MzTableRowKind _kindOf(Object entry) => switch (entry) {
  final MzTableGroup g => MzTableRowKind.group(level: g.depth),
  _ => MzTableRowKind.row,
};

/// The runs of [MatrixRows] of [entries], the data layer's own (made outside
/// the counts).
MzTableRowRuns matrixRunsOf(List<Object> entries) =>
    rowRunsOf(entries.map(_kindOf));

/// The rows of [entries] ([PRow]s and [MzTableGroup] rows), counting
/// every call into [calls]. A new one each parent build, as apps write
/// it: the rows changed only when [entries] is another list. A row's
/// revision is its item, so the same rows in a new list build no row.
class MatrixRows extends MzTableDelegate {
  MatrixRows(
    this.entries,
    this.calls, {
    required this.keys,
    required this.index,
    required MzTableRowRuns runs,
  }) : rowRuns = runs;

  final List<Object> entries;
  final DelegateCalls calls;
  final ActionKeys keys;

  /// The source's key index of [entries].
  final Map<Object, int> index;

  @override
  final MzTableRowRuns rowRuns;

  @override
  int get rowCount => entries.length;

  @override
  Object? get dataVersion => entries;

  @override
  MzTableRowKind rowKindAt(int index) {
    calls.rowKindAt++;
    return super.rowKindAt(index);
  }

  @override
  Object? rowKey(int index) {
    if (keys == ActionKeys.unkeyed) return null;
    calls.rowKey++;
    return switch (entries[index]) {
      final PRow row => row.id,
      final MzTableGroup g => g.key,
      _ => null,
    };
  }

  @override
  int? indexOfRowKey(Object key) {
    if (keys != ActionKeys.keyed) return null;
    calls.indexOfRowKey++;
    return index[key];
  }

  @override
  MzTableGroup? groupAt(int index) {
    calls.rowKindAt++;
    return switch (entries[index]) {
      final MzTableGroup g => g,
      _ => null,
    };
  }

  @override
  int? groupRowOf(int index) {
    calls.rowKindAt++;
    return super.groupRowOf(index);
  }
}
