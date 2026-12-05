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

/// Every SortOption kind, multi-key chains and the tri-state toggle.
class SortingPage extends StatefulWidget {
  const SortingPage({super.key});

  @override
  State<SortingPage> createState() => _SortingPageState();
}

class _SortingPageState extends State<SortingPage>
    with FeatureState<SortingPage> {
  final _name = ValueSortOption<Employee, String>(
    id: 'name',
    label: 'Name (value)',
    sortIdentifier: (e) => e.name,
  );
  final _salary = ValueSortOption<Employee, int>(
    id: 'salary',
    label: 'Salary (value)',
    sortIdentifier: (e) => e.salary,
  );
  final _rating = ValueSortOption<Employee, int>(
    id: 'rating',
    label: 'Rating, nulls first',
    sortIdentifier: (e) => e.rating,
  );
  final _ratingNullsLast = ValueSortOption<Employee, int>(
    id: 'rating_nulls_last',
    label: 'Rating, nulls last',
    sortIdentifier: (e) => e.rating,
    nullsLast: true,
  );
  final _deptName = ComparableSortOption<Employee>(
    id: 'dept_name',
    label: 'Department, then name (comparables)',
    comparables: (e) => [e.department, e.name],
  );
  final _seniority = ComparatorSortOption<Employee>(
    id: 'seniority',
    label: 'Seniority (comparator) + joined (secondary)',
    comparator: (a, b) => _roleRank[a.role]!.compareTo(_roleRank[b.role]!),
    secondaryId: 'joined',
    secondaryComparator: (a, b) => a.joined.compareTo(b.joined),
  );
  final _custom = CustomSortOption<Employee>(
    id: 'custom',
    label: 'Custom (pick a field)',
    values: [
      SortValue(id: 'joined', label: 'Joined', value: (e) => e.joined),
      SortValue(id: 'city', label: 'City', value: (e) => e.city),
      SortValue(id: 'tags', label: 'Tag count', value: (e) => e.tags.length),
    ],
  );
  late final List<SortOption<Employee, dynamic>> _all = [
    _name,
    _salary,
    _rating,
    _ratingNullsLast,
    _deptName,
    _seniority,
    _custom,
  ];
  late final _sort = SortManager<Employee>(
    options: _all,
    onSortChanged: (option) =>
        log.change('onSortChanged(${option?.id ?? 'null'})'),
  );
  late final _controller = CollectionController<Employee>(
    keyOf: (e) => e.id,
    sort: _sort,
  )..addAll(SampleData.employees(40));
  late final _projection = CollectionProjection<Employee>(
    controller: _controller,
  );
  var _triState = true;

  @override
  void initState() {
    super.initState();
    watch(_projection);
    watch(_sort, () => 'sortString "${_sort.sortString}"');
  }

  @override
  void dispose() {
    _projection.close();
    _controller.dispose();
    _sort.close();
    for (final option in _all) {
      option.close();
    }
    super.dispose();
  }

  String _arrow(SortOrder order) => switch (order) {
    SortOrder.ascending => '↑',
    SortOrder.descending => '↓',
    SortOrder.none => '–',
  };

  Widget _optionRow(SortOption<Employee, dynamic> option) {
    final position = _sort.activeSorts.indexWhere((o) => o.id == option.id);
    return ControlGroup(option.label ?? option.id, [
      ActionButton(
        'primary ${option.id}',
        () => run(
          'setCurrent(${option.id}, triState: $_triState)',
          () => _sort.setCurrent(option, triState: _triState),
        ),
        tooltip: 'Same option again toggles its order',
      ),
      ActionButton(
        'then ${option.id}',
        () => run('add(${option.id}) to chain', () => _sort.add(option)),
      ),
      if (position >= 0)
        ActionButton(
          'drop ${option.id}',
          () => run(
            'removeFromChain(${option.id})',
            () => _sort.removeFromChain(option.id),
          ),
        ),
      Text(
        position < 0
            ? 'inactive'
            : '#${position + 1} ${_arrow(option.sortOrder)}',
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return FeatureScaffold(
      title: 'Sorting',
      summary:
          'ValueSortOption, ComparableSortOption, ComparatorSortOption and '
          'CustomSortOption in one SortManager. "primary" starts a new chain '
          '(again toggles the order), "then" appends a key. Ties keep '
          'source order.',
      tryThis:
          'primary salary three times with tri-state on: ↑ → ↓ → none '
          '(source order); a fourth tap goes back to ↑.\n'
          'primary dept_name, then seniority: a two-key chain.\n'
          'Compare "rating" with "rating_nulls_last" for unrated rows.',
      log: log,
      controls: [
        ControlGroup('Manager', [
          ToggleChip(
            'tri-state toggle',
            value: _triState,
            onChanged: (value) => setState(() => _triState = value),
          ),
          ActionButton(
            'toggleOrder',
            () => run(
              'toggleOrder(triState: $_triState)',
              () => _sort.toggleOrder(triState: _triState),
            ),
          ),
          for (final order in SortOrder.values)
            ActionButton(
              'set ${order.name}',
              () =>
                  run('setSortOrder($order)', () => _sort.setSortOrder(order)),
            ),
          ActionButton(
            'clearSorts',
            () => run('clearSorts()', _sort.clearSorts),
          ),
          LabeledDropdown<int>(
            label: 'custom field',
            value: _custom.values.indexOf(_custom.current!),
            values: const [0, 1, 2],
            describe: (i) => _custom.values[i].label!,
            onChanged: (i) => run(
              'custom.setCurrentIndex($i)',
              () => _custom.setCurrentIndex(i),
            ),
          ),
          LabeledDropdown<SortOrder>(
            label: 'secondary order',
            value: _seniority.secondarySortOrder,
            values: const [SortOrder.ascending, SortOrder.descending],
            describe: (o) => o.name,
            onChanged: (o) => run(
              'seniority.secondarySortOrder = $o',
              () => _seniority.secondarySortOrder = o,
            ),
          ),
        ]),
        for (final option in _all) _optionRow(option),
      ],
      status: StatusLine({
        'chain': _sort.activeSorts
            .map((o) => '${o.id}${_arrow(o.sortOrder)}')
            .join(' › '),
        'sortString': '"${_sort.sortString}"',
        'current': _sort.current?.id,
        'currentOrder': _sort.currentOrder.name,
      }),
      body: ProjectionList<Employee>(
        projection: _projection,
        itemBuilder: (context, employee, index) => EmployeeTile(
          employee: employee,
          leading: Text('${index + 1}'),
          subtitle:
              '${employee.department} · ${employee.role} · '
              '\$${employee.salary} · '
              '${employee.rating == null ? 'unrated' : '★${employee.rating}'}'
              ' · joined ${employee.joined.year}-${employee.joined.month}'
              ' · ${employee.city ?? 'no city'}',
        ),
      ),
    );
  }
}
