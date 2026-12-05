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

/// Remote and combined filters, remote search and remote sorts: the
/// controller forwards them in each PageRequest and reloads on change.
class RemoteQueryPage extends StatefulWidget {
  const RemoteQueryPage({super.key});

  @override
  State<RemoteQueryPage> createState() => _RemoteQueryPageState();
}

class _RemoteQueryPageState extends State<RemoteQueryPage>
    with FeatureState<RemoteQueryPage> {
  final _server = EmployeeServer(
    rows: SampleData.employees(150),
    latency: const Duration(milliseconds: 300),
  );
  final _department = Filter<Employee, String>(
    id: 'department',
    source: TransformSource.remote,
    test: (e, value) => e.department == value,
  );
  final _active = Filter<Employee, bool>(
    id: 'active',
    source: TransformSource.combined,
    test: (e, value) => e.active == value,
  );
  final _localRole = Filter<Employee, String>(
    id: 'local_role',
    test: (e, value) => e.role == value,
  );
  final _search = SearchFilter<Employee>.remote();
  late final _filter = FilterManager<Employee>(
    filters: [_department, _active, _localRole, _search],
  );
  final _name = ValueSortOption<Employee, String>(
    id: 'name',
    source: TransformSource.remote,
    sortIdentifier: (e) => e.name,
  );
  final _salary = ValueSortOption<Employee, int>(
    id: 'salary',
    source: TransformSource.remote,
    sortIdentifier: (e) => e.salary,
  );
  late final _sort = SortManager<Employee>(
    options: [_name, _salary],
    currentOptionIndex: -1,
  );
  late final _controller = CollectionController<Employee>(
    keyOf: (e) => e.id,
    filter: _filter,
    sort: _sort,
    defaultPageSize: 15,
    dataLoader: _load,
  );
  late final _projection = CollectionProjection<Employee>(
    controller: _controller,
  );
  PageRequest? _last;

  Future<PageResponse<Employee>> _load(PageRequest request) {
    _last = request;
    log.request('PageRequest ${request.toQueryParams()}');
    return _server.fetch(request);
  }

  @override
  void initState() {
    super.initState();
    _server.onEvent = log.request;
    watch(_projection);
    watch(
      _controller,
      () => 'controller: ${describeCollectionChanges(_controller.changes)}',
    );
    launch('load()', _controller.load);
  }

  @override
  void dispose() {
    _server
      ..onEvent = null
      ..dispose();
    _projection.close();
    _controller.dispose();
    _filter.close();
    _sort.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final last = _last;
    return FeatureScaffold(
      title: 'Remote queries',
      summary:
          'TransformSource decides where a filter or sort runs: remote ones '
          'are only sent in the PageRequest (and a change refreshes from '
          'the first page), combined ones are sent and applied locally, '
          'local ones are applied locally and a change does not refresh. '
          'Every active filter and sort is listed in the PageRequest, local '
          'ones included: the loader skips ids the server does not handle '
          '(this server ignores local_role).',
      tryThis:
          'Pick a department: a refresh with filters=department:... follows.\n'
          'Search "ava": the term travels as PageRequest.search.\n'
          'Sort by salary (remote): the server orders the pages.\n'
          'Pick local role: filters locally, without asking the server.\n'
          'Then "load more": the request lists local_role in its filters.',
      log: log,
      controls: [
        ControlGroup('Remote filter: department', [
          for (final department in SampleData.departments)
            ToggleChip(
              department,
              value: _department.contains(department),
              onChanged: (_) => run(
                'department.toggle($department) (remote)',
                () => _department.toggle(department),
              ),
            ),
        ]),
        ControlGroup('Combined / local', [
          ToggleChip(
            'active only (combined)',
            value: _active.contains(true),
            onChanged: (v) => run(
              'active ${v ? 'add' : 'remove'}(true)',
              () => v ? _active.add(true) : _active.remove(true),
            ),
          ),
          ToggleChip(
            'role Senior (local)',
            value: _localRole.contains('Senior'),
            onChanged: (_) => run(
              'local_role.toggle(Senior)',
              () => _localRole.toggle('Senior'),
            ),
          ),
          ControlField(
            label: 'remote search',
            onSubmitted: (q) =>
                run('search.query = "$q"', () => _search.query = q),
          ),
        ]),
        ControlGroup('Remote sort', [
          ActionButton(
            'sort by name',
            () => run('setCurrent(name)', () => _sort.setCurrent(_name)),
          ),
          ActionButton(
            'sort by salary',
            () => run('setCurrent(salary)', () => _sort.setCurrent(_salary)),
          ),
          ActionButton('no sort', () => run('clearSorts()', _sort.clearSorts)),
          ActionButton('load more', () => launch('load()', _controller.load)),
        ]),
        ControlGroup('PageRequest', [
          ActionButton(
            'round-trip query params',
            () => run('PageRequest.fromQueryParams(last.toQueryParams())', () {
              if (last == null) return null;
              final copy = PageRequest.fromQueryParams(last.toQueryParams());
              return copy.toQueryParams();
            }),
          ),
        ]),
      ],
      status: StatusLine({
        'items': _controller.sourceItems.length,
        'visible (local filters)': _controller.length,
        'remote filters': _filter.remoteFilters.map((f) => f.id).join(','),
        'remote sorts': _sort.remoteSorts.map((s) => s.id).join(','),
        'last request': last == null
            ? '-'
            : 'search ${last.hasSearch}, filters ${last.hasFilters}, '
                  'sort ${last.hasSort}, initial ${last.isInitialLoad}',
      }),
      body: ProjectionList<Employee>(
        projection: _projection,
        itemBuilder: (context, employee, index) =>
            EmployeeTile(employee: employee, leading: Text('#$index')),
      ),
    );
  }
}
