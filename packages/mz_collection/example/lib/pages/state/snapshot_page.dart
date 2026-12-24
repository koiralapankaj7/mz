import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:mz_collection/mz_collection.dart';
import 'package:mz_collection_example/data/employee.dart';
import 'package:mz_collection_example/data/sample_data.dart';
import 'package:mz_collection_example/shell/controls.dart';
import 'package:mz_collection_example/shell/feature_scaffold.dart';
import 'package:mz_collection_example/shell/feature_state.dart';
import 'package:mz_collection_example/shell/widgets/projection_list.dart';

/// One controller with its own managers; two of these are compared.
class _Stack {
  _Stack(List<Employee> rows) {
    filter = FilterManager<Employee>(
      filters: [
        Filter<Employee, String>(
          id: 'department',
          test: (e, v) => e.department == v,
        ),
        Filter<Employee, int>(id: 'rating', test: (e, v) => e.rating == v),
      ],
    );
    sort = SortManager<Employee>(
      options: [
        ValueSortOption<Employee, String>(
          id: 'name',
          sortIdentifier: (e) => e.name,
        ),
        ValueSortOption<Employee, int>(
          id: 'salary',
          sortIdentifier: (e) => e.salary,
        ),
      ],
    );
    group = GroupManager<Employee>(
      options: [
        GroupOption<Employee, String>(
          id: 'role',
          valueBuilder: (e) => e.role,
          enabled: false,
        ),
      ],
    );
    controller = CollectionController<Employee>(
      keyOf: (e) => e.id,
      filter: filter,
      sort: sort,
      group: group,
    )..addAll(rows);
    projection = CollectionProjection<Employee>(controller: controller);
  }

  late final FilterManager<Employee> filter;
  late final SortManager<Employee> sort;
  late final GroupManager<Employee> group;
  late final CollectionController<Employee> controller;
  late final CollectionProjection<Employee> projection;

  void dispose() {
    projection.close();
    controller.dispose();
    filter.close();
    sort.close();
    group.close();
  }
}

/// CollectionSnapshot and the per-manager snapshots as JSON and query
/// strings, restored into a second, independent controller.
class SnapshotPage extends StatefulWidget {
  const SnapshotPage({super.key});

  @override
  State<SnapshotPage> createState() => _SnapshotPageState();
}

class _SnapshotPageState extends State<SnapshotPage>
    with FeatureState<SnapshotPage> {
  final List<Employee> _rows = SampleData.employees(30);
  late final _source = _Stack(_rows);
  late final _target = _Stack(_rows);
  var _json = '';
  var _query = '';
  var _useQueryString = false;

  @override
  void initState() {
    super.initState();
    watch(_source.projection);
    watch(_target.projection);
  }

  @override
  void dispose() {
    _source.dispose();
    _target.dispose();
    super.dispose();
  }

  void _capture() => run('captureState()', () {
    final snapshot = _source.controller.captureState();
    _json = const JsonEncoder.withIndent('  ').convert(snapshot.toJson());
    _query = snapshot.toQueryString();
    return 'isEmpty ${snapshot.isEmpty}; query "$_query"';
  });

  void _restore() => run(
    _useQueryString
        ? 'restoreState(fromQueryString)'
        : 'restoreState(fromJson)',
    () => _target.controller.restoreState(
      _useQueryString
          ? CollectionSnapshot.fromQueryString(_query)
          : CollectionSnapshot.fromJson(
              jsonDecode(_json) as Map<String, dynamic>,
            ),
    ),
  );

  Widget _list(String title, _Stack stack) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: Text(
            '$title · ${stack.controller.length} visible · '
            '${stack.controller.selection.count} selected',
            style: Theme.of(context).textTheme.titleSmall,
          ),
        ),
        Expanded(
          child: ProjectionList<Employee>(
            projection: stack.projection,
            itemBuilder: (context, e, index) => CheckboxListTile(
              dense: true,
              controlAffinity: ListTileControlAffinity.leading,
              value: stack.controller.selection.isSelected(e.id),
              onChanged: identical(stack, _source)
                  ? (_) => stack.controller.selection.select(e.id)
                  : null,
              title: Text('${e.name} · ${e.role}'),
              subtitle: Text(
                '${e.department} · \$${e.salary} · '
                '${e.rating == null ? 'unrated' : '★${e.rating}'}',
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final source = _source;
    return FeatureScaffold(
      title: 'Snapshots and restore',
      summary:
          'captureState() collects filter values, the sort chain, active '
          'groups, selection, collapsed sections and paging offsets into a '
          'CollectionSnapshot (JSON or a URL query string). Restoring into '
          'another controller with equally configured managers reproduces '
          'the view.',
      tryThis:
          'Change the left side (filter, sort, group, select, collapse).\n'
          'Capture, then restore into the right side, with JSON or query.\n'
          'Per-manager snapshots are logged by the buttons below.',
      log: log,
      controls: [
        ControlGroup('Left controller', [
          ActionButton(
            'department Sales',
            () => run('filter department.toggle(Sales)', () {
              source.filter['department']!.toggle('Sales');
            }),
          ),
          ActionButton(
            'rating 4',
            () => run('filter rating.toggle(4)', () {
              source.filter.getFilter<int>('rating')!.toggle(4);
            }),
          ),
          ActionButton(
            'sort salary ↓',
            () => run('sort salary descending', () {
              source.sort.add(
                source.sort['salary']!,
                reset: true,
                order: SortOrder.descending,
              );
            }),
          ),
          ActionButton(
            'group by role',
            () => run('role.enabled toggle', () {
              final option = source.group.optionById('role')!;
              option.enabled = !option.enabled;
            }),
          ),
          ActionButton(
            'collapse first group',
            () => run('collapse first group', () {
              final first = source.controller.root.children.firstOrNull;
              if (first != null) source.projection.toggleCollapse(first.id);
            }),
          ),
        ]),
        ControlGroup('Snapshot', [
          ActionButton('capture', _capture),
          ToggleChip(
            'restore from query string',
            value: _useQueryString,
            onChanged: (v) => setState(() => _useQueryString = v),
          ),
          ActionButton('restore → right', _json.isEmpty ? null : _restore),
          ActionButton(
            'restore empty()',
            () => run('restoreState(CollectionSnapshot.empty())', () {
              _target.controller.restoreState(const CollectionSnapshot.empty());
              return 'no components: nothing changed';
            }),
            tooltip: 'Null components are left as they are',
          ),
          ActionButton(
            "restore fromQueryString('')",
            () => run(
              "restoreState(fromQueryString('')): resets the right side",
              () => _target.controller.restoreState(
                CollectionSnapshot.fromQueryString(''),
              ),
            ),
          ),
        ]),
        ControlGroup('Per manager', [
          ActionButton(
            'FilterSnapshot',
            () => run(
              'filter.captureState() → query → fromQueryString',
              () => FilterSnapshot.fromQueryString(
                source.filter.captureState().toQueryString(),
              ),
            ),
          ),
          ActionButton(
            'SortSnapshot',
            () => run(
              'sort.captureState().toJson()',
              () => source.sort.captureState().toJson(),
            ),
          ),
          ActionButton(
            'GroupSnapshot',
            () => run(
              'group.captureState().toQueryString()',
              () => source.group.captureState().toQueryString(),
            ),
          ),
          ActionButton(
            'CollapseSnapshot',
            () => run(
              'root.captureCollapseState()',
              () => source.controller.root.captureCollapseState().toJson(),
            ),
          ),
          ActionButton(
            'copyWith(selection: e0001)',
            () => run(
              'captureState().copyWith(...)',
              () => source.controller
                  .captureState()
                  .copyWith(
                    selection: SelectionSnapshot.fromKeys(const {'e0001'}),
                  )
                  .toQueryString(),
            ),
          ),
        ]),
      ],
      status: StatusLine({'query string': _query.isEmpty ? '-' : _query}),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final lists = Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: _list('Source (edit me)', _source)),
              const VerticalDivider(width: 1),
              Expanded(child: _list('Restored', _target)),
            ],
          );
          if (_json.isEmpty) return lists;
          final json = SingleChildScrollView(
            padding: const EdgeInsets.all(8),
            child: SelectableText(
              _json,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
            ),
          );
          // On a narrow page the JSON goes under the lists instead of
          // squeezing them into unreadable columns.
          if (constraints.maxWidth < 720) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(flex: 2, child: lists),
                const Divider(height: 1),
                Expanded(child: json),
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: lists),
              const VerticalDivider(width: 1),
              SizedBox(width: 240, child: json),
            ],
          );
        },
      ),
    );
  }
}
