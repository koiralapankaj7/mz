import 'dart:async';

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

/// "Select all" over rows the table has not loaded: a simulated server of
/// 10,000 employees shown one page at a time, or lazily.
class SelectAllExceptPage extends StatefulWidget {
  const SelectAllExceptPage({super.key});

  @override
  State<SelectAllExceptPage> createState() => _SelectAllExceptPageState();
}

/// How the table gets the server's rows.
enum _Source { paged, lazy }

/// What select all (the header checkbox, Ctrl/Cmd+A) selects.
enum _Scope { all, loaded }

class _SelectAllExceptPageState extends State<SelectAllExceptPage>
    with EmployeeTableData {
  static const _serverRows = 10000;
  static const _block = 50;

  final _log = EventLog();
  _Source _source = _Source.paged;
  _Scope _scope = _Scope.all;
  int _page = 0;
  int _pageSize = 50;

  final Set<int> _loadedBlocks = {};
  final Set<int> _fetching = {};
  int _lazyVersion = 0;

  @override
  List<Employee> createItems(int rowCount) =>
      EmployeeData.generate(_serverRows);

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => columns.compact();

  /// The projection's layout the server's answers are for (a new sort
  /// changes it; a selection does not).
  int _layout = -1;

  @override
  void didCreateData() {
    _layout = data.projection.layoutVersion;
    data.projection.addChangeListener(_serverChanged);
  }

  @override
  void dispose() {
    data.projection.removeChangeListener(_serverChanged);
    _log.dispose();
    super.dispose();
  }

  /// A new server query (sort changed): back to page one, nothing loaded.
  void _serverChanged() {
    final layout = data.projection.layoutVersion;
    if (layout == _layout) return;
    _layout = layout;
    setState(() {
      _page = 0;
      _loadedBlocks.clear();
      _fetching.clear();
      _lazyVersion++;
    });
  }

  /// The page selecting [selected] itself (an action of the panel).
  void _select(MzSelectedRows selected) {
    data.selected = selected;
    _logSelection();
  }

  void _logSelection() {
    final selected = data.selected;
    _log.add(
      selected.all
          ? 'all except: ${selected.keys.length}'
          : 'rows by key: ${selected.keys.length}',
    );
  }

  /// One page of the server's rows ([ExtraRows.window]).
  MzTableDelegate get _pageRows => data.rowsWith(
    ExtraRows<Employee>(
      window: (_page * _pageSize, _pageSize),
      builder: (_, _) => null,
    ),
  );

  /// Every server row, the blocks not fetched yet as placeholder rows
  /// ([ExtraRows.kindOf], by each row's place in the server's order).
  MzTableDelegate get _lazyRows => data.rowsWith(
    ExtraRows<Employee>(
      kindOf: (e) => _loadedBlocks.contains(_placeOf(e) ~/ _block)
          ? null
          : MzTableRowKind.placeholder,
      // The table asks for the placeholder rows it shows: each asks for
      // its block, and shows as skeleton bars (null) until it arrives.
      builder: (context, row) {
        _fetch(row.index ~/ _block);
        return null;
      },
      version: _lazyVersion,
    ),
  );

  /// Fetches block [b] after a simulated network delay.
  void _fetch(int b) {
    if (_loadedBlocks.contains(b) || !_fetching.add(b)) return;
    final version = _lazyVersion;
    unawaited(
      Future<void>.delayed(const Duration(milliseconds: 400), () {
        if (!mounted || version != _lazyVersion) return;
        setState(() {
          _fetching.remove(b);
          _loadedBlocks.add(b);
          _lazyVersion++;
        });
        _log.add('fetched rows ${b * _block}-${(b + 1) * _block}');
      }),
    );
  }

  /// The place of [e] in the server's order (a key lookup).
  int _placeOf(Employee e) => data.rows.indexOfRowKey(data.keyOf(e)) ?? 0;

  String _readout() {
    final s = data.selected;
    final total = data.shownCount;
    final keys = s.keys.take(8).join(', ');
    final more = s.keys.length > 8 ? ', ...' : '';
    final count = s.all ? total - s.keys.length : s.keys.length;
    final request = s.all
        ? 'all except [$keys$more]'
        : s.keys.isEmpty
        ? 'nothing'
        : 'ids [$keys$more]';
    return 'all: ${s.all}\n'
        'keys (${s.all ? 'excluded' : 'selected'}): ${s.keys.length}\n'
        'selected of $total: $count\n'
        'send to server: $request';
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _buildPage(context),
  );

  Widget _buildPage(BuildContext context) {
    final lazy = _source == _Source.lazy;
    final delegate = lazy ? _lazyRows : _pageRows;
    final total = data.shownCount;
    final selected = data.selected;
    final selectedCount = selected.all
        ? (total - selected.keys.length).clamp(0, total)
        : selected.keys.length;
    return GalleryPage(
      title: 'Select all except (server rows)',
      description:
          'A simulated server holds 10,000 employees; the table only ever '
          'has one page (MzTablePager) or the blocks scrolled into view '
          '(placeholder rows, MzTablePlaceholder). With '
          'MzTableSelection.rows(selectAll: MzSelectAllScope.all), the '
          'select-all checkbox '
          '(or Ctrl/Cmd+A) asks for MzSelectedRows.allExcept(): every row '
          'of the source counts as selected, also on other pages. Untick a '
          'few rows: they become the exceptions and the header shows a '
          'dash; the read-out shows the "all except" request to send. '
          'Switch the scope to loaded: select all then picks only the '
          "page's keys.",
      table: MzTable(
        delegate: delegate,
        columns: data.columns,
        columnHiding: columnHiding,
        pinning: tablePinning,
        controller: controller,
        sorting: data.sorting,
        selection: data.rowSelection(
          log: (_) => _logSelection(),
          checkboxColumn: const MzCheckboxColumn(),
          selectAll: _scope == _Scope.all
              ? MzSelectAllScope.all
              : MzSelectAllScope.loaded,
          selectableRowCount: total,
        ),
        navigation: const MzTableNavigation.rows(),
        placeholder: const MzTablePlaceholder(),
      ),
      below: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              MzTableStatusBar(
                controller: controller,
                delegate: delegate,
                totalRows: total,
                selectedRowCount: selectedCount,
              ),
              if (!lazy)
                MzTablePager(
                  page: _page,
                  pageSize: _pageSize,
                  totalRows: total,
                  pageSizes: const [25, 50, 100],
                  onPageChanged: (page) => setState(() => _page = page),
                  onPageSizeChanged: (size) => setState(() {
                    _pageSize = size;
                    _page = 0;
                  }),
                ),
            ],
          ),
          EventLogView(log: _log, height: 72),
        ],
      ),
      controls: [
        ControlSection(
          title: 'Source',
          children: [
            ChoiceControl<_Source>(
              label: 'Rows from the server',
              help:
                  'a window of the rows (ExtraRows.window), or placeholder '
                  'rows '
                  '(MzTableRowKind.placeholder) that fetch as they show',
              value: _source,
              options: const {
                _Source.paged: 'one page (MzTablePager)',
                _Source.lazy: 'lazy blocks of 50',
              },
              onChanged: (v) => setState(() => _source = v),
            ),
            ChoiceControl<_Scope>(
              label: 'Select-all scope',
              help: 'MzTableSelection.rows(selectAll:)',
              value: _scope,
              options: const {
                _Scope.all: 'MzSelectAllScope.all',
                _Scope.loaded: 'MzSelectAllScope.loaded',
              },
              onChanged: (v) => setState(() => _scope = v),
            ),
            const HintControl(
              'Sorting a header re-queries the server: the page resets and '
              'lazy blocks load again; the selection is kept.',
            ),
          ],
        ),
        ControlSection(
          title: 'Selection',
          children: [
            ActionsControl(
              actions: {
                'allExcept()': () => _select(const MzSelectedRows.allExcept()),
                "allExcept({'1', '2', '3'})": () =>
                    _select(const MzSelectedRows.allExcept({'1', '2', '3'})),
                'none': () => _select(MzSelectedRows.none),
              },
            ),
            ReadoutControl(listenable: _log, text: _readout),
          ],
        ),
      ],
    );
  }
}
