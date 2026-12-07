import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:mz_collection/mz_collection.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/data/index_table_data.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/event_log.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// A custom load-more row after the last row ([MzTableRowKind.custom]): an
/// infinite-scroll trigger or a "load more" button over a simulated paged
/// server.
class LoadMorePage extends StatefulWidget {
  const LoadMorePage({super.key});

  @override
  State<LoadMorePage> createState() => _LoadMorePageState();
}

enum _LoadMode { infinite, button }

class _LoadMorePageState extends State<LoadMorePage> with EmployeeTableData {
  final _log = EventLog();
  _LoadMode _mode = _LoadMode.infinite;
  double _pageSize = 30;
  double _latencyMs = 700;
  int _pages = 0;
  Timer? _pending;

  /// Every employee: the simulated server's whole result.
  List<Employee> _server = const [];

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => columns.compact();

  /// The rows are mz_collection's pages: the data's loader asks the
  /// simulated server for each.
  @override
  IndexTableData<Employee> createData(List<Employee> items) {
    _server = items;
    return IndexTableData<Employee>(
      keyOf: (e) => '${e.id}',
      copy: (e) => e.copy(),
      columns: buildColumns(columns),
      loader: _fetch,
    );
  }

  /// The first page comes at once.
  @override
  void didCreateData() => unawaited(data.loadNextPage());

  @override
  void dispose() {
    _pending?.cancel();
    _log.dispose();
    super.dispose();
  }

  int get _loadedCount => data.items.length;

  /// The simulated server: the page after [PageRequest.token]'s offset,
  /// the first at once, the next ones after the latency.
  Future<PageResponse<Employee>> _fetch(PageRequest request) {
    final from = switch (request.token) {
      OffsetToken(:final offset) => offset,
      _ => 0,
    };
    final to = (from + _pageSize.round()).clamp(0, _server.length);
    PageResponse<Employee> page() {
      _pages = from == 0 ? 1 : _pages + 1;
      if (from > 0) {
        _log.add(
          'page $_pages: rows ${from + 1}–$to; $to of ${_server.length}',
        );
      }
      return PageResponse<Employee>(
        items: _server.sublist(from, to),
        nextToken: to < _server.length ? OffsetToken(to) : const EndToken(),
        totalCount: _server.length,
      );
    }

    if (from == 0) return Future.value(page());
    final answer = Completer<PageResponse<Employee>>();
    _pending = Timer(Duration(milliseconds: _latencyMs.round()), () {
      _pending = null;
      if (mounted) answer.complete(page());
    });
    return answer.future;
  }

  /// Starts over with the first page loaded.
  void _reset() {
    _pending?.cancel();
    _pending = null;
    unawaited(data.reload());
  }

  /// Asks for the next page; ignored while one loads. The load-more row
  /// shows the spinner.
  void _loadNext() {
    if (data.isLoading || !data.hasMore || !mounted) return;
    unawaited(data.loadNextPage());
  }

  /// Infinite scroll: a scroll the user makes near the end of the rows
  /// asks for the next page (as a list loads more on its scroll
  /// notifications), and so does a key past the last row
  /// ([MzCursorPastEnd]).
  bool _onScroll(ScrollNotification notification) {
    if (_mode == _LoadMode.infinite &&
        notification is ScrollUpdateNotification &&
        notification.metrics.axis == Axis.vertical &&
        notification.metrics.extentAfter < 200) {
      _loadNext();
    }
    return false;
  }

  void _onCursorPastEnd(MzCursorPastEnd event) {
    if (_mode == _LoadMode.infinite) _loadNext();
  }

  /// The button's press: asks for the next page and shows the spinner.
  void _pressLoad() => setState(_loadNext);

  /// The loaded rows the table shows, which its cells read.
  List<Employee> _shown = const [];

  @override
  Employee? itemAt(int row) => row < _shown.length ? _shown[row] : null;

  /// The loaded rows, then the load-more row.
  MzTableDelegate get _delegate {
    final shown = _shown = data.shown;
    final rows = data.rows;
    return MzTableBuilderDelegate(
      rowCount: shown.length + 1,
      rowKey: (i) => i < shown.length ? rows.rowKey(i) : null,
      indexOfRowKey: rows.indexOfRowKey,
      rowKindAt: (i) =>
          i < shown.length ? MzTableRowKind.row : MzTableRowKind.custom,
      specialRowBuilder: (context, index, kind) => _bodyEnd(context),
      dataVersion: (data.rows.dataVersion, data.isLoading, _mode),
    );
  }

  Widget _bodyEnd(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = MzTableTokens.of(context);
    final Widget child;
    if (!data.hasMore) {
      child = Text(
        'All ${_server.length} rows loaded',
        style: theme.textTheme.bodySmall?.copyWith(
          color: tokens.colors.onSurface.withValues(alpha: 0.6),
        ),
      );
    } else if (data.isLoading || _mode == _LoadMode.infinite) {
      child = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox.square(
            dimension: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: tokens.colors.primary,
            ),
          ),
          const SizedBox(width: 12),
          const Text('Loading…'),
        ],
      );
    } else {
      child = OutlinedButton(
        key: const ValueKey('load-more-button'),
        onPressed: _pressLoad,
        child: Text('Load ${_pageSize.round()} more'),
      );
    }
    return SizedBox(height: 56, child: Center(child: child));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _buildPage(context),
  );

  Widget _buildPage(BuildContext context) => GalleryPage(
    title: 'Load more',
    description:
        'The rows end with a custom load-more row (MzTableRowKind.custom, '
        "built by the delegate's specialRowBuilder), inside the scrolled body. "
        'The rows are pages of mz_collection (TableData(loader:)). Infinite '
        'scroll: a scroll near the end (a ScrollNotification) or Down past '
        'the last row (MzCursorPastEnd) asks for the next page, the row '
        'showing a spinner while it loads. Button mode shows a "Load more" '
        'button instead. When the server has no more rows, an end note '
        'replaces both. Scroll to the bottom, raise the latency, sort a '
        'column (the loaded rows re-sort). Load-more rows inside groups '
        'are on the Grouping & aggregates page.',
    table: NotificationListener<ScrollNotification>(
      onNotification: _onScroll,
      child: MzTable(
        delegate: _delegate,
        columns: data.columns,
        columnHiding: columnHiding,
        pinning: tablePinning,
        controller: controller,
        sorting: data.sorting,
        navigation: MzTableNavigation.rows(onCursorPastEnd: _onCursorPastEnd),
        itemExtentBuilder: (index) => index == data.shown.length ? 56 : null,
      ),
    ),
    below: EventLogView(log: _log, height: 90),
    controls: [
      ControlSection(
        title: 'Mode',
        children: [
          ChoiceControl<_LoadMode>(
            label: 'After the last row',
            help: 'MzTableRowKind.custom row',
            value: _mode,
            options: const {
              _LoadMode.infinite: 'Infinite scroll trigger',
              _LoadMode.button: '"Load more" button',
            },
            onChanged: (v) => setState(() => _mode = v),
          ),
        ],
      ),
      ControlSection(
        title: 'Simulated server',
        children: [
          SliderControl(
            label: 'Page size',
            value: _pageSize,
            min: 10,
            max: 100,
            divisions: 9,
            format: (v) => '${v.round()} rows',
            onChanged: (v) => setState(() => _pageSize = v),
          ),
          SliderControl(
            label: 'Latency',
            value: _latencyMs,
            min: 0,
            max: 3000,
            divisions: 30,
            format: (v) => '${v.round()} ms',
            onChanged: (v) => setState(() => _latencyMs = v),
          ),
          ActionsControl(
            actions: {
              'Load next page': data.hasMore && !data.isLoading
                  ? _pressLoad
                  : null,
              'Start over': () => setState(_reset),
              'Reveal last row': () =>
                  controller.revealCell(data.shown.length, 'id'),
            },
          ),
        ],
      ),
      ControlSection(
        title: 'State',
        children: [
          Text(
            'loaded $_loadedCount of ${_server.length} rows in $_pages '
            'pages; ${data.isLoading
                ? 'loading'
                : data.hasMore
                ? 'has more'
                : 'done'}',
          ),
          const HintControl(
            'Groups page their rows too: see Grouping & aggregates '
            '(custom row via delegate, TableData.groupPageSize).',
          ),
        ],
      ),
    ],
  );
}
