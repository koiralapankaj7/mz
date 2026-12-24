import 'package:flutter/material.dart';
import 'package:mz_collection/mz_collection.dart';
import 'package:mz_collection_example/data/employee.dart';
import 'package:mz_collection_example/data/employee_server.dart';
import 'package:mz_collection_example/data/sample_data.dart';
import 'package:mz_collection_example/shell/controls.dart';
import 'package:mz_collection_example/shell/feature_scaffold.dart';
import 'package:mz_collection_example/shell/feature_state.dart';
import 'package:mz_collection_example/shell/widgets/employee_tile.dart';
import 'package:mz_collection_example/shell/widgets/projection_list.dart';

/// `dataLoader` paging at both edges against a fake server with latency,
/// failures, offset or cursor tokens and response application overrides.
class PaginationPage extends StatefulWidget {
  const PaginationPage({super.key});

  @override
  State<PaginationPage> createState() => _PaginationPageState();
}

class _PaginationPageState extends State<PaginationPage>
    with FeatureState<PaginationPage> {
  final _server = EmployeeServer(rows: SampleData.employees(200), anchor: 100);
  PageApplication? _application;
  late final _controller = CollectionController<Employee>(
    keyOf: (e) => e.id,
    defaultPageSize: 10,
    dataLoader: _load,
  );
  late final _projection = CollectionProjection<Employee>(
    controller: _controller,
  );

  /// CollectionPaginationAdapter used without a controller: it owns the
  /// request lifecycle for one id and hands each response to `apply`.
  final _adapterState = PaginationState();
  final _adapterRows = <Employee>[];
  late final _adapter = CollectionPaginationAdapter<Employee>(
    id: 'standalone',
    state: _adapterState,
    pageSize: 5,
    loader: _server.fetch,
    requestBuilder: (token) => PageRequest(token: token, limit: 5),
    apply: (response, mode, {required initial}) {
      _adapterRows.addAll(response.items);
      log.result(
        'adapter apply: ${response.items.length} rows, mode ${mode.name}, '
        'initial $initial',
      );
    },
  );

  void _adapterLoad() => launch('adapter.load()', () async {
    await _adapter.load();
    final state = _adapterState.getState('standalone');
    log.result('adapter state: ${state?.status.name}, next ${state?.token}');
  });

  static const PaginationEdge _trailing = PaginationEdge.trailing;
  static const PaginationEdge _leading = PaginationEdge.leading;

  Future<PageResponse<Employee>> _load(PageRequest request) async {
    final response = await _server.fetch(request);
    final application = _application;
    if (application == null) return response;
    return PageResponse(
      items: response.items,
      nextToken: response.nextToken,
      totalCount: response.totalCount,
      consumedCount: response.consumedCount,
      application: application,
    );
  }

  @override
  void initState() {
    super.initState();
    _server
      ..onEvent = log.request
      ..addListener(_serverChanged);
    watch(_projection);
    watch(
      _controller,
      () => 'controller: ${describeCollectionChanges(_controller.changes)}',
    );
  }

  void _serverChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _server
      ..onEvent = null
      ..removeListener(_serverChanged)
      ..dispose();
    _adapter.dispose();
    _adapterState.dispose();
    _projection.close();
    _controller.dispose();
    super.dispose();
  }

  String _edge(PaginationEdge edge) {
    final paging = _controller.pagination;
    final state = paging.getState(edge.id);
    if (state == null) return 'not started';
    return '${state.status.name}, next ${state.token}'
        '${state.error == null ? '' : ', error ${state.error}'}'
        ', canLoad ${paging.canLoad(edge.id)}';
  }

  @override
  Widget build(BuildContext context) {
    final source = _controller.sourceItems;
    return FeatureScaffold(
      title: 'Pagination',
      summary:
          'load() asks the dataLoader for the next page of an edge using the '
          'last nextToken; trailing pages append, leading pages prepend. '
          'Errors leave the edge retryable; refresh() and clear() retire a '
          'request in flight so a late response never lands.',
      tryThis:
          'Load trailing twice, then load leading: rows grow at both ends.\n'
          '"load ×3 at once": one request (concurrent loads share it).\n'
          'Fail next + load: the edge shows the error; load again to retry.\n'
          'Set latency 1500, load, then refresh at once: the first response '
          'is dropped.',
      log: log,
      controls: [
        ControlGroup('Server', [
          LabeledDropdown<int>(
            label: 'latency ms',
            value: _server.latency.inMilliseconds,
            values: const [0, 300, 600, 1500],
            onChanged: (ms) =>
                setState(() => _server.latency = Duration(milliseconds: ms)),
          ),
          ToggleChip(
            'fail next',
            value: _server.failNext,
            onChanged: (v) => setState(() => _server.failNext = v),
          ),
          ToggleChip(
            'fail always',
            value: _server.failAlways,
            onChanged: (v) => setState(() => _server.failAlways = v),
          ),
          ToggleChip(
            'cursor tokens',
            value: _server.cursorTokens,
            onChanged: (v) => setState(() => _server.cursorTokens = v),
          ),
          ToggleChip(
            'consumedCount 25',
            value: _server.consumedPerPage != null,
            onChanged: (v) =>
                setState(() => _server.consumedPerPage = v ? 25 : null),
          ),
          LabeledDropdown<PageApplication?>(
            label: 'application',
            value: _application,
            values: const [null, ...PageApplication.values],
            describe: (a) => a?.name ?? 'by edge',
            onChanged: (a) => setState(() => _application = a),
          ),
        ]),
        ControlGroup('Controller', [
          ActionButton(
            'load trailing',
            () => launch('load(trailing)', _controller.load),
          ),
          ActionButton(
            'load leading',
            () =>
                launch('load(leading)', () => _controller.load(edge: _leading)),
          ),
          ActionButton(
            'load ×3 at once',
            () => launch('3 concurrent load()', () async {
              await Future.wait([
                _controller.load(),
                _controller.load(),
                _controller.load(),
              ]);
            }),
          ),
          ActionButton(
            'load with extra',
            () => launch(
              'load(extra: {reason: demo})',
              () => _controller.load(extra: {'reason': 'demo'}),
            ),
          ),
          ActionButton(
            'refresh',
            () => launch('refresh()', _controller.refresh),
          ),
          ActionButton('clear', () => run('clear()', _controller.clear)),
          ActionButton(
            'snapshot paging',
            () => run(
              'pagination.captureState()',
              () => _controller.pagination.captureState().toQueryString(),
            ),
          ),
        ]),
        ControlGroup('Standalone adapter', [
          ActionButton('adapter.load', _adapterLoad),
          ActionButton(
            'adapter.reset',
            () => run('adapter.reset()', () {
              _adapter.reset();
              _adapterState.reset('standalone');
              _adapterRows.clear();
            }),
          ),
          Text('${_adapterRows.length} rows in a plain List'),
        ]),
      ],
      status: StatusLine({
        'items': source.length,
        'first / last': source.isEmpty
            ? '-'
            : '${source.first.id} / ${source.last.id}',
        'trailing': _edge(_trailing),
        'leading': _edge(_leading),
        'requests': _server.requests,
        'in flight': _server.inFlight,
      }),
      body: ProjectionList<Employee>(
        projection: _projection,
        emptyText: 'Empty: press "load trailing"',
        itemBuilder: (context, employee, index) =>
            EmployeeTile(employee: employee, leading: Text('#$index')),
      ),
    );
  }
}
