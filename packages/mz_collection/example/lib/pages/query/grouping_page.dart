import 'package:flutter/material.dart';
import 'package:mz_collection/mz_collection.dart';
import 'package:mz_collection_example/data/employee.dart';
import 'package:mz_collection_example/data/sample_data.dart';
import 'package:mz_collection_example/shell/controls.dart';
import 'package:mz_collection_example/shell/feature_scaffold.dart';
import 'package:mz_collection_example/shell/feature_state.dart';
import 'package:mz_collection_example/shell/widgets/employee_tile.dart';
import 'package:mz_collection_example/shell/widgets/projection_list.dart';

const _roleRank = {'Lead': 0, 'Senior': 1, 'Mid': 2, 'Junior': 3, 'Intern': 4};

/// Nested, sorted, multi-value and folder-like grouping with collapse.
class GroupingPage extends StatefulWidget {
  const GroupingPage({super.key});

  @override
  State<GroupingPage> createState() => _GroupingPageState();
}

class _GroupingPageState extends State<GroupingPage>
    with FeatureState<GroupingPage> {
  final _departmentOrder = ValueSortOption<String, String>(
    id: 'department_name',
    sortIdentifier: (value) => value,
  );
  late final _department = GroupOption<Employee, String>(
    id: 'department',
    label: 'Department',
    valueBuilder: (e) => e.department,
    sortOption: _departmentOrder,
  );
  late final _role = GroupOption<Employee, String>(
    id: 'role',
    label: 'Role',
    order: 1,
    enabled: false,
    valueBuilder: (e) => e.role,
    sortOption: ComparatorSortOption<String>(
      id: 'role_rank',
      comparator: (a, b) => _roleRank[a]!.compareTo(_roleRank[b]!),
    ),
  );
  final _year = GroupOption<Employee, int>(
    id: 'year',
    label: 'Joined',
    order: 2,
    enabled: false,
    valueBuilder: (e) => e.joined.year,
    keyBuilder: (year) => 'class of $year',
  );
  final _city = GroupOption<Employee, String>(
    id: 'city',
    label: 'City (null stays in parent)',
    order: 3,
    enabled: false,
    valueBuilder: (e) => e.city,
  );
  final _tags = GroupOption<Employee, String>.multi(
    id: 'tags',
    label: 'Tags (multi-value)',
    order: 4,
    enabled: false,
    valuesBuilder: (e) => e.tags,
  );
  late final List<GroupOption<Employee, dynamic>> _options = [
    _department,
    _role,
    _year,
    _city,
    _tags,
  ];
  late final _group = GroupManager<Employee>(options: _options);
  final _salary = ValueSortOption<Employee, int>(
    id: 'salary',
    sortIdentifier: (e) => e.salary,
  );
  late final _sort = SortManager<Employee>(options: [_salary]);
  late final _controller = CollectionController<Employee>(
    keyOf: (e) => e.id,
    group: _group,
    sort: _sort,
  )..addAll(SampleData.employees(60));
  late final _projection = CollectionProjection<Employee>(
    controller: _controller,
  );
  var _selectedKey = 'e0000';

  @override
  void initState() {
    super.initState();
    watch(_projection, () => describeProjectionChanges(_projection.changes));
    watch(
      _group,
      () => 'groups: ${_group.options.map((o) => '${o.id}@${o.order}')}',
    );
  }

  @override
  void dispose() {
    _projection.close();
    _controller.dispose();
    _group.close();
    _sort.close();
    for (final option in _options) {
      option.close();
    }
    _salary.close();
    _departmentOrder.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FeatureScaffold(
      title: 'Grouping',
      summary:
          'GroupOptions nest by order. A group sortOption orders the groups; '
          'the SortManager orders items inside each group. A null group '
          'value keeps the item in its parent; multi-value options put an '
          'item in several groups.',
      tryThis:
          'Enable Role: two levels. Swap: Role becomes the outer level.\n'
          'Toggle the department group order, then the salary item order.\n'
          'Enable Tags (multi-value): an item appears once per tag.\n'
          'Tap a header to collapse; collapse to level 0; expand all.',
      log: log,
      controls: [
        ControlGroup('Levels (enabled)', [
          for (final option in _options)
            ToggleChip(
              option.id,
              value: option.enabled,
              onChanged: (v) =>
                  run('${option.id}.enabled = $v', () => option.enabled = v),
            ),
          ActionButton(
            'swap department / role',
            () => run(
              'reorder(department ⇄ role)',
              () => _group.reorder({
                'department': _role.order,
                'role': _department.order,
              }),
            ),
          ),
          ActionButton(
            'setAll(year, role)',
            () => run('setAll([year, role]) then enable both', () {
              _group.setAll([_year, _role]);
              _year.enabled = true;
              _role.enabled = true;
            }),
          ),
          ActionButton(
            'restore all options',
            () =>
                run('setAll(all five options)', () => _group.setAll(_options)),
          ),
          ActionButton('clear', () => run('group.clear()', _group.clear)),
        ]),
        ControlGroup('Order', [
          ActionButton(
            'toggle group order',
            () => run(
              'department.sortOption.toggle()',
              () => _departmentOrder.toggle(triState: false),
            ),
          ),
          ActionButton(
            'toggle item salary order',
            () => run('sort.toggleOrder()', () {
              _sort.toggleOrder(triState: false);
            }),
          ),
        ]),
        ControlGroup('Collapse', [
          ActionButton(
            'collapseAll',
            () => run('collapseAll()', _projection.collapseAll),
          ),
          ActionButton(
            'expandAll',
            () => run('expandAll()', _projection.expandAll),
          ),
          ActionButton(
            'collapseToLevel(0)',
            () =>
                run('collapseToLevel(0)', () => _projection.collapseToLevel(0)),
          ),
          ActionButton(
            'collapseToLevel(1)',
            () =>
                run('collapseToLevel(1)', () => _projection.collapseToLevel(1)),
          ),
          ActionButton(
            'collapse groups > 10',
            () => run(
              'collapseWhere(totalCount > 10)',
              () => _projection.collapseWhere((info) => info.totalCount > 10),
            ),
          ),
          ActionButton(
            'setExpanded(Sales, false)',
            () => run(
              'controller.setExpanded(Sales, expanded: false)',
              () => _controller.setExpanded(
                _controller.groupIdFor(['Sales']),
                expanded: false,
              ),
            ),
          ),
        ]),
        ControlGroup('Item $_selectedKey (tap a row)', [
          ActionButton(
            'groupPathOf',
            () => run(
              'groupPathOf($_selectedKey)',
              () => _controller.groupPathOf(_controller[_selectedKey]!),
            ),
          ),
          ActionButton(
            'sectionOf',
            () => run(
              'sectionOf($_selectedKey)',
              () => _controller.sectionOf(_selectedKey),
            ),
          ),
        ]),
      ],
      status: StatusLine({
        'levels': _group.options.map((o) => o.id).join(' › '),
        'hasActiveGroups': _group.hasActiveGroups,
        'top-level groups': _controller.root.children.length,
        'rows': _projection.totalSlots,
      }),
      body: ProjectionList<Employee>(
        projection: _projection,
        headerTrailing: (info, index) => Flexible(
          child: Text(
            'value: ${info.value} (${info.value.runtimeType})',
            style: Theme.of(context).textTheme.bodySmall,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        itemBuilder: (context, employee, index) => EmployeeTile(
          employee: employee,
          selected: employee.id == _selectedKey,
          onTap: () => setState(() => _selectedKey = employee.id),
        ),
      ),
    );
  }
}
