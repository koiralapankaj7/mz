import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mz_table/material.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/data/index_table_data.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/event_log.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// A paged table: [MzTablePager] reports page choices, the page's rows
/// come from the page (sorted and filtered over the whole set, then
/// sliced).
class PaginationPage extends StatefulWidget {
  const PaginationPage({super.key});

  @override
  State<PaginationPage> createState() => _PaginationPageState();
}

enum _PagerPlace { below, bodyEnd, both }

class _PaginationPageState extends State<PaginationPage>
    with EmployeeTableData {
  static const _pageSizes = [10, 25, 50, 100];

  final _log = EventLog();
  int _page = 0;
  int _pageSize = 25;
  bool _resetOnQuery = true;
  _PagerPlace _place = _PagerPlace.below;

  /// The projection's layout the page last saw (a sort or filter changes
  /// it; a selection does not).
  int _layout = -1;

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => columns.compact();

  @override
  void didCreateData() {
    _layout = data.projection.layoutVersion;
    data.projection.addChangeListener(_rowsChanged);
  }

  @override
  void dispose() {
    data.projection.removeChangeListener(_rowsChanged);
    _log.dispose();
    super.dispose();
  }

  /// Sort or filters changed: the data applied them to every row.
  void _rowsChanged() {
    final layout = data.projection.layoutVersion;
    if (layout == _layout) return;
    _layout = layout;
    setState(() {
      if (_resetOnQuery) _page = 0;
    });
    _log.add('source changed: $_total rows, page ${_page + 1}/$_pageCount');
  }

  int get _total => data.shownCount;

  int get _pageCount => math.max(1, (_total / _pageSize).ceil());

  /// The rows the page shows: a window of the sorted, filtered rows
  /// ([ExtraRows.window]), then (with the pager in the body) a row of the
  /// page's own that holds the pager ([MzTableRowKind.custom]).
  MzTableDelegate _delegate({required bool pagerRow}) {
    _page = _page.clamp(0, _pageCount - 1);
    return data.rowsWith(
      ExtraRows<Employee>(
        window: (_page * _pageSize, _pageSize),
        trailing: [if (pagerRow) 'pager'],
        builder: (context, row) => _pager(),
      ),
    );
  }

  void _goTo(int page) {
    setState(() => _page = page.clamp(0, _pageCount - 1));
    _log.add('onPageChanged(${_page + 1})');
  }

  void _setPageSize(int size) {
    setState(() {
      // Keep the first row of the current page in view.
      final first = _page * _pageSize;
      _pageSize = size;
      _page = first ~/ size;
    });
    _log.add('onPageSizeChanged($size)');
  }

  Widget _pager() => MzTablePager(
    page: _page,
    pageSize: _pageSize,
    totalRows: _total,
    pageSizes: _pageSizes,
    onPageChanged: _goTo,
    onPageSizeChanged: _setPageSize,
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _buildPage(context),
  );

  Widget _buildPage(BuildContext context) {
    final inBody = _place != _PagerPlace.below;
    final delegate = _delegate(pagerRow: inBody);
    final shown = math.max(0, math.min(_pageSize, _total - _page * _pageSize));
    final underTable = _place != _PagerPlace.bodyEnd;
    return GalleryPage(
      title: 'Pagination',
      description:
          'MzTablePager(page:, pageSize:, totalRows:, onPageChanged:, '
          'pageSizes:, onPageSizeChanged:) from package:mz_table/material.dart '
          'only reports choices; the rows come from the page. Here the page '
          'sorts and filters every employee (IndexTableData) and shows one '
          'window of the rows (IndexTableData.rowsWith, ExtraRows.window). '
          'Click a header to sort the whole set (not just the page), '
          'filter a column from its menu, '
          'change rows per page, use the first / previous / next / last '
          'buttons or jump from the panel. The pager can also sit after '
          "the last row: a row of the page's own (MzTableRowKind.custom).",
      table: MzTable(
        delegate: delegate,
        columns: data.columns,
        columnHiding: columnHiding,
        pinning: tablePinning,
        controller: controller,
        sorting: data.sorting,
        filtering: data.filtering(filterRow: false),
        columnMenu: const MzColumnMenu(filterDialog: true, columnChooser: true),
        selection: data.rowSelection(
          checkboxColumn: const MzCheckboxColumn(),
          selectAll: MzSelectAllScope.all,
        ),
      ),
      below: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (underTable) _pager(),
          EventLogView(log: _log, height: 80),
        ],
      ),
      controls: [
        ControlSection(
          title: 'Pager',
          children: [
            ChoiceControl<_PagerPlace>(
              label: 'Pager placement',
              help: 'under the table, or a custom row after the last row',
              value: _place,
              options: const {
                _PagerPlace.below: 'Under the table',
                _PagerPlace.bodyEnd: 'After the last row (a custom row)',
                _PagerPlace.both: 'Both',
              },
              onChanged: (v) => setState(() => _place = v),
            ),
            ChoiceControl<int>(
              label: 'Rows per page',
              help: 'MzTablePager.pageSize / pageSizes',
              value: _pageSize,
              options: {for (final s in _pageSizes) s: '$s'},
              onChanged: _setPageSize,
            ),
            SwitchControl(
              label: 'Back to page 1 on sort / filter',
              value: _resetOnQuery,
              onChanged: (v) => setState(() => _resetOnQuery = v),
            ),
          ],
        ),
        ControlSection(
          title: 'Jump',
          children: [
            ActionsControl(
              actions: {
                'First': () => _goTo(0),
                'Middle': () => _goTo(_pageCount ~/ 2),
                'Last': () => _goTo(_pageCount - 1),
              },
            ),
            if (_pageCount > 1)
              SliderControl(
                label: 'Page',
                value: _page.toDouble(),
                min: 0,
                max: (_pageCount - 1).toDouble(),
                divisions: _pageCount - 1,
                format: (v) => '${v.round() + 1} of $_pageCount',
                onChanged: (v) => _goTo(v.round()),
              ),
            ActionsControl(
              actions: {
                'Sort by salary': () => data.sortKeys = const [
                  MzSortKey('salary', MzSortOrder.descending),
                ],
                'Clear sort': () => data.sortKeys = const [],
              },
            ),
          ],
        ),
        ControlSection(
          title: 'State',
          children: [
            Text(
              'page ${_page + 1} of $_pageCount, rows '
              '$shown shown of $_total '
              '(${data.items.length} before filters)',
            ),
          ],
        ),
      ],
    );
  }
}
