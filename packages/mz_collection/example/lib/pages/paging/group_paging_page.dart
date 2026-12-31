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

/// Paging inside groups: the first page carries a few rows per group and a
/// child hint per group; each group then pages on its own.
class GroupPagingPage extends StatefulWidget {
  const GroupPagingPage({super.key});

  @override
  State<GroupPagingPage> createState() => _GroupPagingPageState();
}

class _GroupPagingPageState extends State<GroupPagingPage>
    with FeatureState<GroupPagingPage> {
  final _server = EmployeeServer(
    rows: SampleData.employees(120),
    initialPerGroup: 3,
    latency: const Duration(milliseconds: 400),
  );
  final _group = GroupManager<Employee>(
    options: [
      GroupOption<Employee, String>(
        id: 'department',
        valueBuilder: (e) => e.department,
      ),
    ],
  );
  late final _controller = CollectionController<Employee>(
    keyOf: (e) => e.id,
    group: _group,
    defaultPageSize: 5,
    dataLoader: (request) {
      log.request(
        'PageRequest groups ${request.groups} extra ${request.extra}',
      );
      return _server.fetch(request);
    },
  );
  late final _projection = CollectionProjection<Employee>(
    controller: _controller,
    loadMore: true,
  );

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
    launch('load() first page + hints', _controller.load);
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
    _projection.close();
    _controller.dispose();
    _group.close();
    super.dispose();
  }

  void _loadGroup(String groupId) =>
      launch('loadChildren($groupId)', () => _controller.loadChildren(groupId));

  String _pagesOf(String groupId) {
    final paging = _controller.pagination;
    final pages = PaginationEdge.node(groupId).id;
    if (paging.isLoading(pages)) return 'loading';
    if (paging.hasError(pages)) return 'error';
    if (paging.isExhausted(pages)) return 'done';
    return 'hint ${paging.hasHint(pages)}';
  }

  @override
  Widget build(BuildContext context) {
    return FeatureScaffold(
      title: 'Per-group paging',
      summary:
          'Each group is its own pagination id: the load-more row at the end '
          'of a group calls loadChildren(groupId); the PageRequest carries '
          'extra {nodeId} and the active group criteria. Groups page, fail '
          'and retry independently.',
      tryThis:
          'Load more in Sales twice; Sales grows by 5 each time.\n'
          'Fail next, then load more in Design: only Design shows the error.\n'
          'Collapse a group: its load-more row hides with it.',
      log: log,
      controls: [
        ToggleChip(
          'fail next',
          value: _server.failNext,
          onChanged: (v) => setState(() => _server.failNext = v),
        ),
        LabeledDropdown<int>(
          label: 'latency ms',
          value: _server.latency.inMilliseconds,
          values: const [0, 400, 1500],
          onChanged: (ms) =>
              setState(() => _server.latency = Duration(milliseconds: ms)),
        ),
        ActionButton('refresh', () => launch('refresh()', _controller.refresh)),
        ActionButton('load more Engineering', () => _loadGroup('Engineering')),
      ],
      status: StatusLine({
        'items': _controller.sourceItems.length,
        for (final department in SampleData.departments)
          department: _pagesOf(department),
      }),
      body: ProjectionList<Employee>(
        projection: _projection,
        emptyText: 'Loading first page…',
        onLoadMore: _loadGroup,
        itemBuilder: (context, employee, index) =>
            EmployeeTile(employee: employee),
      ),
    );
  }
}
