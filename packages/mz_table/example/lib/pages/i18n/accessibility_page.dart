import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mz_table/material.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/data/table_text.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/gallery_page.dart';
import 'package:mz_table_example/shell/gallery_settings.dart';

/// Which words assistive technology reads for the table.
enum _Words { localizations, terse, verbose }

/// Grid semantics: the table summary, row and cell positions, header
/// sort / filter states, keyboard cursor announcements and the live
/// regions (select all, group rows, an editor's error, the pager), with
/// the semantics debugger to see them.
class AccessibilityPage extends StatefulWidget {
  const AccessibilityPage({super.key});

  @override
  State<AccessibilityPage> createState() => _AccessibilityPageState();
}

class _AccessibilityPageState extends State<AccessibilityPage>
    with EmployeeTableData {
  static const _terse = MzTableSemanticsLabels(
    sortedAscending: 'up',
    sortedDescending: 'down',
    filtered: 'filter',
    sortHint: 'tap to sort',
    cellPosition: _terseCell,
    rowPosition: _terseRow,
    tableSummary: _terseSummary,
  );

  static const _verbose = MzTableSemanticsLabels(
    sortedAscending: 'sorted from smallest to largest',
    sortedDescending: 'sorted from largest to smallest',
    filtered: 'some rows hidden by a filter',
    sortHint: 'change the sort order',
    cellPosition: _verboseCell,
    rowPosition: _verboseRow,
    tableSummary: _verboseSummary,
  );

  static String _terseCell({
    required String header,
    required int row,
    required int rowCount,
    required int column,
    required int columnCount,
  }) => '$header, r$row c$column';

  static String _terseRow(int row, int rowCount) => 'r$row';

  static String _terseSummary(int rowCount, int columnCount) =>
      '$rowCount by $columnCount grid';

  static String _verboseCell({
    required String header,
    required int row,
    required int rowCount,
    required int column,
    required int columnCount,
  }) =>
      'column $header, which is column $column of $columnCount, in '
      'employee $row of $rowCount';

  static String _verboseRow(int row, int rowCount) =>
      'Employee $row of $rowCount';

  static String _verboseSummary(int rowCount, int columnCount) =>
      'Employee table with $rowCount employees and $columnCount columns';

  _Words _words = _Words.localizations;
  bool _cellNavigation = true;
  int _page = 0;
  static const _pageSize = 10;

  /// Names, emails and the rest edit, so an invalid value shows the
  /// editor's error.
  @override
  bool get editable => true;

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => columns.compact();

  MzTableSemanticsLabels? get _override => switch (_words) {
    _Words.localizations => null,
    _Words.terse => _terse,
    _Words.verbose => _verbose,
  };

  /// The words the table says: the localizations', with the override's
  /// in their place (as the table merges them).
  MzTableSemanticsLabels _labels(BuildContext context) =>
      MzTableLocalizations.of(context).semanticsLabels.merge(_override);

  static String _title(MzColumn column) => column.title ?? '${column.id}';

  /// What a screen reader says for the table, row 3, cell (row 3,
  /// column 2), the Name header and the keyboard focus.
  String _hears(MzTableSemanticsLabels labels) {
    final shown = data.shown;
    final leaves = data.shownColumns;
    final lines = <String>[
      'Table: "${labels.tableSummary!(shown.length, leaves.length)}"',
    ];
    // The row that shows the 3rd item (rows are items while ungrouped).
    final third = shown.length >= 3
        ? data.indexOfRowKey(data.keyOf(shown[2]))
        : null;
    if (third != null && leaves.length >= 2) {
      final column = leaves[1];
      final hint = labels.cellPosition!(
        header: _title(column),
        row: 3,
        rowCount: shown.length,
        column: 2,
        columnCount: leaves.length,
      );
      lines
        ..add('Row 3: "${labels.rowPosition!(3, shown.length)}"')
        ..add(
          'Cell (row 3, column 2): "${TableText.cell(column, third)}", '
          'hint "$hint"',
        );
    }
    final name = data.column('name');
    if (name != null) {
      final order = [
        for (final key in data.sortKeys)
          if (key.columnId == 'name') key.order,
      ].firstOrNull;
      final state = [
        if (order == MzSortOrder.ascending) labels.sortedAscending,
        if (order == MzSortOrder.descending) labels.sortedDescending,
        if (data.filters.containsKey('name')) labels.filtered,
      ].join(', ');
      lines.add(
        'Name header: "Name", header'
        '${state.isEmpty ? '' : ', value "$state"'}, '
        'tap hint "${labels.sortHint}"',
      );
    }
    final cursor = controller.cursor.value;
    if (cursor != null && !cursor.isHeader) {
      final row = cursor.row;
      final col = leaves.indexWhere((c) => c.id == cursor.column);
      if (cursor.column != null && col >= 0) {
        final column = leaves[col];
        final position = labels.cellPosition!(
          header: _title(column),
          row: row + 1,
          rowCount: shown.length,
          column: col + 1,
          columnCount: leaves.length,
        );
        lines.add(
          'Cursor announcement (iOS): '
          '"${TableText.cell(column, row)}, $position"',
        );
      } else if (cursor.column == null) {
        lines.add(
          'Focused row: "${labels.rowPosition!(row + 1, shown.length)}"',
        );
      }
    }
    // The live regions and announcements of the features below.
    final strings = MzTableLocalizations.of(context);
    lines.add(
      'Select all (Ctrl/Cmd+A, announced on iOS): '
      '"${strings.selectedRowCount(shown.length)}"',
    );
    final total = data.rows.rowCount;
    final first = total == 0 ? 0 : _page * _pageSize + 1;
    final last = (first + _pageSize - 1).clamp(0, total);
    lines.add(
      'Pager range (live region): "${strings.pageRange(first, last, total)}"',
    );
    if (_editorError() case final error?) {
      lines.add('Editor error (live region): "$error"');
    }
    if (_firstError() case final error?) {
      lines.add('A kept cell error (its hint): "$error"');
    }
    return lines.join('\n');
  }

  /// What the open editor says of the value it refused
  /// (`MzTableController.draft`'s error), as its live region reads it: a
  /// refused value is never reported, so the app reads it from the draft,
  /// as from a `TextEditingController`.
  String? _editorError() => controller.draft.error;

  /// The first cell error the rows keep (`MzTableEditing.errors`) of the
  /// rows shown, as its cell's hint says it.
  String? _firstError() {
    if (data.errors.isEmpty) return null;
    for (final e in data.shown) {
      for (final column in data.shownColumns) {
        if (data.validationOf(data.keyOf(e), column.id) case final result?
            when result.isError) {
          return result.message;
        }
      }
    }
    return null;
  }

  void _toPage(int page) {
    setState(() => _page = page);
    unawaited(controller.revealCell(page * _pageSize, 'name', alignment: 0));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _buildPage(context),
  );

  Widget _buildPage(BuildContext context) {
    final settings = GallerySettingsScope.of(context);
    final labels = _labels(context);
    final cursor = controller.cursor;
    return GalleryPage(
      title: 'Accessibility',
      description:
          'The table exposes grid semantics: the table node reads its row '
          'and column counts (tableSummary), every row "Row n of m" '
          '(rowPosition) with its selected / expanded state, every cell its '
          'text plus a hint with its header and position (cellPosition) '
          'and its note, headers their sort / filter state and a "sort" '
          'tap hint. A moving cursor takes the input focus, which screen '
          'readers follow and read; on iOS, whose VoiceOver does not follow '
          'it, the move is also announced. A focused header cell resizes '
          'its column with Alt+Left / Alt+Right (screen readers: its '
          'increase and decrease actions, which read the width). '
          'Live regions and announcements: selecting every row (the '
          'header checkbox, Ctrl/Cmd+A) is announced on iOS; folding a '
          'group row (Enter, Space, Left / Right on it) announces its new '
          'state and position; an invalid value (clear a Name) shows the '
          "editor's error in a live region; the pager's range is a live "
          'region, read as it changes. Turn on the semantics debugger to '
          'see the nodes, click a cell and move with the arrow keys, sort '
          'and filter the Name column, and switch the words with '
          'MzTableHeader.semanticsLabels.',
      table: MzTable(
        delegate: data.rows,
        columns: data.columns,
        columnHiding: columnHiding,
        pinning: tablePinning,
        controller: controller,
        header: MzTableHeader(semanticsLabels: _override),
        sorting: data.sorting,
        filtering: data.filtering(),
        navigation: _cellNavigation
            ? const MzTableNavigation.cells()
            : const MzTableNavigation.rows(),
        columnResizing: columnResizing,
        selection: data.rowSelection(checkboxColumn: const MzCheckboxColumn()),
        grouping: data.grouping(),
        editing: data.editing(),
      ),
      // Pages scroll the table to their first row.
      below: ListenableBuilder(
        listenable: data,
        builder: (context, _) {
          final total = data.rows.rowCount;
          final pages = total == 0 ? 1 : (total + _pageSize - 1) ~/ _pageSize;
          return MzTablePager(
            page: _page.clamp(0, pages - 1),
            pageSize: _pageSize,
            totalRows: total,
            onPageChanged: _toPage,
          );
        },
      ),
      controls: [
        ControlSection(
          title: 'Inspect',
          children: [
            SwitchControl(
              label: 'Semantics debugger',
              help: 'MaterialApp.showSemanticsDebugger (whole app)',
              value: settings.semanticsDebugger,
              onChanged: (v) => settings.semanticsDebugger = v,
            ),
            const HintControl(
              'The debugger draws each semantics node with its label; '
              'turn it off again to use the controls (it absorbs taps on '
              'some platforms). On the web, a screen reader (VoiceOver, '
              'NVDA) reads the same nodes.',
            ),
          ],
        ),
        ControlSection(
          title: 'Words',
          children: [
            ChoiceControl<_Words>(
              label: 'Semantics labels',
              help: 'MzTableHeader(semanticsLabels: MzTableSemanticsLabels())',
              value: _words,
              options: const {
                _Words.localizations: 'From MzTableLocalizations',
                _Words.terse: 'Custom: terse',
                _Words.verbose: 'Custom: verbose',
              },
              onChanged: (v) => setState(() => _words = v),
            ),
          ],
        ),
        ControlSection(
          title: 'Keyboard announcements',
          children: [
            SwitchControl(
              label: 'Cell navigation',
              help:
                  'MzTableNavigation.cells() announces cellPosition; off: '
                  '.rows(), the focused row',
              value: _cellNavigation,
              onChanged: (v) => setState(() => _cellNavigation = v),
            ),
            ActionsControl(
              actions: {
                'Sort Name': () => data.sortKeys = const [MzSortKey('name')],
                'Filter Name "a"': () => data.onFilterChanged(
                  const MzFilterChange(
                    MzColumnFilterInput(columnId: 'name', text: 'a'),
                  ),
                ),
                'Clear': () => data
                  ..sortKeys = const []
                  ..filters = const {},
              },
            ),
          ],
        ),
        ControlSection(
          title: 'Live regions',
          children: [
            SwitchControl(
              label: 'Group by department',
              help: 'MzTableGrouping: a folded group row is announced',
              value: data.groupBy.isNotEmpty,
              onChanged: (v) => setState(() {
                data.groupBy = v ? const ['department'] : const [];
                _page = 0;
              }),
            ),
            const HintControl(
              'Select all: the header checkbox or Ctrl/Cmd+A. Group rows: '
              'focus one, then Enter. Editor error: edit a Name (Enter), '
              'clear it, press Enter. Pager: the buttons below the table.',
            ),
          ],
        ),
        ControlSection(
          title: 'What a screen reader hears',
          children: [
            ReadoutControl(
              listenable: Listenable.merge([data, controller.draft, cursor]),
              text: () => _hears(labels),
            ),
          ],
        ),
      ],
    );
  }
}
