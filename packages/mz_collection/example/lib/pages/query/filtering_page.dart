import 'package:flutter/material.dart';
import 'package:mz_collection/mz_collection.dart';
import 'package:mz_collection_example/data/employee.dart';
import 'package:mz_collection_example/data/sample_data.dart';
import 'package:mz_collection_example/shell/controls.dart';
import 'package:mz_collection_example/shell/feature_scaffold.dart';
import 'package:mz_collection_example/shell/feature_state.dart';
import 'package:mz_collection_example/shell/widgets/employee_tile.dart';
import 'package:mz_collection_example/shell/widgets/projection_list.dart';

/// A named FilterExpression preset.
typedef _Preset = (String, FilterExpression<Employee>? Function());

/// Filters, FilterMode any/all, single-select, composition modes and
/// custom AND / OR / NOT expressions.
class FilteringPage extends StatefulWidget {
  const FilteringPage({super.key});

  @override
  State<FilteringPage> createState() => _FilteringPageState();
}

class _FilteringPageState extends State<FilteringPage>
    with FeatureState<FilteringPage> {
  late final Filter<Employee, String> _department = Filter(
    id: 'department',
    label: 'Department (any)',
    test: (e, value) => e.department == value,
    onChanged: (f) => log.change('department.onChanged ${f.values}'),
  );
  final _tags = Filter<Employee, String>(
    id: 'tags',
    label: 'Tags (all)',
    mode: FilterMode.all,
    test: (e, value) => e.tags.contains(value),
  );
  final _role = Filter<Employee, String>(
    id: 'role',
    label: 'Role (single select)',
    singleSelect: true,
    test: (e, value) => e.role == value,
  );
  final _active = Filter<Employee, bool>(
    id: 'active',
    test: (e, value) => e.active == value,
  );
  final _city = Filter<Employee, String>(
    id: 'city',
    test: (e, value) => e.city == value,
  );
  late final List<_Preset> _presets = [
    ('none (use mode)', () => null),
    (
      'department & (tags | active)',
      () {
        return _department.ref & (_tags.ref | _active.ref);
      },
    ),
    ('~department', () => ~_department.ref),
    (
      '(department | tags) & ~role',
      () {
        return (_department.ref | _tags.ref) & ~_role.ref;
      },
    ),
    (
      'FilterAnd([department, role])',
      () {
        return FilterAnd<Employee>([_department.ref, _role.ref]);
      },
    ),
    ('FilterAlways', FilterAlways<Employee>.new),
    ('FilterNever', FilterNever<Employee>.new),
  ];
  var _preset = 0;
  CompositionMode _mode = CompositionMode.and;
  late FilterManager<Employee> _filter;
  late CollectionController<Employee> _controller;
  late CollectionProjection<Employee> _projection;
  final List<Employee> _rows = SampleData.employees(60);

  @override
  void initState() {
    super.initState();
    _build();
  }

  void _build() {
    _filter = FilterManager<Employee>(
      filters: [_department, _tags, _role, _active],
      mode: _mode,
      onChanged: (f) => log.change('manager.onChanged(${f.id})'),
    );
    _controller = CollectionController<Employee>(
      keyOf: (e) => e.id,
      filter: _filter,
    )..addAll(_rows);
    _projection = CollectionProjection<Employee>(controller: _controller);
    watch(_projection);
    watch(_controller, () => 'visible ${_controller.length}');
  }

  void _teardown() {
    unwatchAll();
    _projection.close();
    _controller.dispose();
    _filter.close();
  }

  void _switchMode(CompositionMode mode) {
    run('new FilterManager(mode: ${mode.name})', () {
      _teardown();
      _mode = mode;
      _preset = 0;
      _build();
    });
  }

  @override
  void dispose() {
    _teardown();
    for (final filter in [_department, _tags, _role, _active, _city]) {
      filter.close();
    }
    super.dispose();
  }

  Widget _chips<V>(Filter<Employee, V> filter, List<V> values) {
    return ControlGroup(filter.label, [
      for (final value in values)
        ToggleChip(
          '$value',
          value: filter.contains(value),
          onChanged: (on) => run(
            on ? '${filter.id}.add($value)' : '${filter.id}.remove($value)',
            () => on ? filter.add(value) : filter.remove(value),
          ),
        ),
      ActionButton(
        'clear ${filter.id}',
        () => run('${filter.id}.clear()', filter.clear),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final cityAttached = _filter.contains('city');
    return FeatureScaffold(
      title: 'Filtering',
      summary:
          'A Filter holds selected values; FilterMode.any passes items that '
          'match one value, FilterMode.all items that match every value. '
          'The FilterManager combines filters by its CompositionMode or a '
          'custom FilterExpression.',
      tryThis:
          'Pick Engineering and Sales (any), then tags remote + mentor (all).\n'
          'Switch the composition mode to OR: filters now widen the result.\n'
          'Try the expression presets; an empty filter passes everything, so '
          '~department of an empty filter shows nothing.\n'
          '"toggle on single-select" keeps one value.',
      log: log,
      controls: [
        _chips(_department, SampleData.departments),
        _chips(_tags, SampleData.tags),
        ControlGroup(_role.label, [
          for (final role in SampleData.roles)
            ToggleChip(
              role,
              value: _role.contains(role),
              onChanged: (on) => run(
                on ? 'role.add($role) (replaces)' : 'role.remove($role)',
                () => on ? _role.add(role) : _role.remove(role),
              ),
            ),
          ActionButton(
            'toggle on single-select',
            () => run('role.toggle(Lead); role.toggle(Senior)', () {
              _role
                ..toggle('Lead')
                ..toggle('Senior');
              return _role.values;
            }),
          ),
          ActionButton(
            'setAll(Mid, Junior)',
            () => run(
              'role.setAll([Mid, Junior]) keeps the last',
              () => _role.setAll(['Mid', 'Junior']),
            ),
          ),
        ]),
        _chips(_active, const [true, false]),
        ControlGroup('Manager', [
          LabeledDropdown<CompositionMode>(
            label: 'mode',
            value: _mode,
            values: CompositionMode.values,
            describe: (m) => m.name,
            onChanged: _switchMode,
          ),
          LabeledDropdown<int>(
            label: 'expression',
            value: _preset,
            values: [for (var i = 0; i < _presets.length; i++) i],
            describe: (i) => _presets[i].$1,
            onChanged: (i) => run('setExpression(${_presets[i].$1})', () {
              _preset = i;
              _filter.setExpression(_presets[i].$2());
            }),
          ),
          ActionButton(
            cityAttached ? 'remove city filter' : 'add city filter',
            () => run(
              cityAttached ? 'manager.remove(city)' : 'manager.add(city)',
              () => cityAttached ? _filter.remove('city') : _filter.add(_city),
            ),
          ),
          if (cityAttached)
            ToggleChip(
              'city Toronto',
              value: _city.contains('Toronto'),
              onChanged: (_) => run('city.toggle(Toronto)', () {
                _city.toggle('Toronto');
              }),
            ),
          ActionButton(
            'clear all values',
            () => run('manager.clear()', _filter.clear),
          ),
          ActionButton(
            'getFilter<String>(role)',
            () => run(
              'getFilter<String>(role)?.values',
              () => _filter.getFilter<String>('role')?.values,
            ),
          ),
        ]),
      ],
      status: StatusLine({
        'visible': '${_controller.length} / ${_rows.length}',
        'filters': _filter.filterCount,
        'selected values': _filter.selectedCount,
        'isEmpty': _filter.isEmpty,
        'local / remote':
            '${_filter.localFilters.length} / '
            '${_filter.remoteFilters.length}',
        'hasActiveLocalFilters': _filter.hasActiveLocalFilters,
      }),
      body: ProjectionList<Employee>(
        projection: _projection,
        emptyText: 'No employee passes the filters',
        itemBuilder: (context, employee, index) => EmployeeTile(
          employee: employee,
          subtitle:
              '${employee.department} · ${employee.role} · '
              'tags ${employee.tags} · active ${employee.active} · '
              '${employee.city ?? 'no city'}',
        ),
      ),
    );
  }
}
