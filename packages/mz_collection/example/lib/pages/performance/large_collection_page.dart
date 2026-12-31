import 'dart:async';
import 'package:flutter/material.dart';
import 'package:mz_collection/mz_collection.dart';
import 'package:mz_collection_example/data/employee.dart';
import 'package:mz_collection_example/data/sample_data.dart';
import 'package:mz_collection_example/shell/controls.dart';
import 'package:mz_collection_example/shell/feature_scaffold.dart';
import 'package:mz_collection_example/shell/feature_state.dart';
import 'package:mz_collection_example/shell/widgets/employee_tile.dart';
import 'package:mz_collection_example/shell/widgets/projection_list.dart';

/// How a sliced rebuild yields between slices.
enum _Yield { nextTurn, frame }

/// Sliced rebuilds of large collections: sliceThreshold, sliceBudget,
/// yieldSlice, isRebuilding, whenSettled and settle, with timings.
class LargeCollectionPage extends StatefulWidget {
  const LargeCollectionPage({super.key});

  @override
  State<LargeCollectionPage> createState() => _LargeCollectionPageState();
}

class _LargeCollectionPageState extends State<LargeCollectionPage>
    with FeatureState<LargeCollectionPage> {
  final _salary = ValueSortOption<Employee, int>(
    id: 'salary',
    sortIdentifier: (e) => e.salary,
  );
  final _name = ValueSortOption<Employee, String>(
    id: 'name',
    sortIdentifier: (e) => e.name,
  );
  late final _sort = SortManager<Employee>(
    options: [_salary, _name],
    currentOptionIndex: -1,
  );
  final _department = Filter<Employee, String>(
    id: 'department',
    test: (e, v) => e.department == v,
  );
  final _search = SearchFilter<Employee>(valuesRetriever: (e) => [e.name]);
  late final _filter = FilterManager<Employee>(filters: [_department, _search]);
  final _byDepartment = GroupOption<Employee, String>(
    id: 'department',
    valueBuilder: (e) => e.department,
    enabled: false,
  );
  late final _group = GroupManager<Employee>(options: [_byDepartment]);
  late CollectionController<Employee> _controller;
  late CollectionProjection<Employee> _projection;
  var _count = 100000;
  var _sliced = true;
  var _budgetMs = 4;
  _Yield _yield = _Yield.nextTurn;
  var _next = 1000000;
  late List<Employee> _rows;
  String _lastTiming = '-';

  @override
  void initState() {
    super.initState();
    _rows = SampleData.employees(_count);
    _build();
  }

  void _build() {
    _controller = CollectionController<Employee>(
      keyOf: (e) => e.id,
      sort: _sort,
      filter: _filter,
      group: _group,
      sliceThreshold: _sliced ? 10000 : null,
      sliceBudget: Duration(milliseconds: _budgetMs),
      yieldSlice: switch (_yield) {
        _Yield.nextTurn => null,
        _Yield.frame => () => Future<void>.delayed(
          const Duration(milliseconds: 16),
        ),
      },
    )..addAll(_rows);
    _projection = CollectionProjection<Employee>(controller: _controller);
    watch(_projection);
    watch(
      _controller,
      () =>
          'controller: ${describeCollectionChanges(_controller.changes)}'
          '${_controller.isRebuilding ? ' (rebuilding)' : ''}',
    );
  }

  void _reconfigure(String label, void Function() change) => run(label, () {
    unwatchAll();
    _projection.close();
    _controller.dispose();
    change();
    _build();
  });

  @override
  void dispose() {
    _projection.close();
    _controller.dispose();
    _sort.close();
    _filter.close();
    _group.close();
    super.dispose();
  }

  /// Runs a query change, logging the synchronous time and, for a sliced
  /// rebuild, the time until whenSettled completes.
  void _timed(String label, void Function() change) {
    final watch = Stopwatch()..start();
    log.action(label);
    try {
      change();
    } on Object catch (error) {
      log.error(error);
      return;
    }
    final sync = watch.elapsedMicroseconds / 1000;
    if (!_controller.isRebuilding) {
      _lastTiming = '$label: ${sync.toStringAsFixed(1)} ms (synchronous)';
      log.result(_lastTiming);
      setState(() {});
      return;
    }
    _lastTiming =
        '$label: ${sync.toStringAsFixed(1)} ms until return, '
        'rebuilding…';
    log.result(_lastTiming);
    setState(() {});
    final controller = _controller;
    unawaited(
      controller.whenSettled().then((_) {
        if (!mounted || controller.isDisposed) return;
        _lastTiming =
            '$label: settled after ${watch.elapsedMilliseconds} ms '
            '(${sync.toStringAsFixed(1)} ms blocking at the call)';
        log.result(_lastTiming);
        setState(() {});
      }, onError: log.error),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FeatureScaffold(
      title: 'Large collections and sliced rebuilds',
      summary:
          'With sliceThreshold, filter / sort / group changes over that many '
          'items rebuild in slices of sliceBudget, yielding (yieldSlice) '
          'between them; the previous structure stays visible until the '
          'rebuild ends. Single-item edits always patch in place.',
      tryThis:
          'Sort by salary with slicing on, then off: watch the spinner stall '
          'when slicing is off.\n'
          'Change the sort twice quickly: the newer rebuild supersedes.\n'
          'While rebuilding, press settle() to finish synchronously.\n'
          'Add / update one item at 100k: well under a few milliseconds.',
      log: log,
      controls: [
        ControlGroup('Configuration (recreates the controller)', [
          LabeledDropdown<int>(
            label: 'items',
            value: _count,
            values: const [1000, 10000, 100000],
            onChanged: (count) => _reconfigure('items = $count', () {
              _count = count;
              _rows = SampleData.employees(count);
            }),
          ),
          ToggleChip(
            'sliceThreshold 10k',
            value: _sliced,
            onChanged: (v) =>
                _reconfigure('sliceThreshold = ${v ? 10000 : null}', () {
                  _sliced = v;
                }),
          ),
          LabeledDropdown<int>(
            label: 'sliceBudget ms',
            value: _budgetMs,
            values: const [1, 4, 16],
            onChanged: (ms) =>
                _reconfigure('sliceBudget = $ms ms', () => _budgetMs = ms),
          ),
          LabeledDropdown<_Yield>(
            label: 'yieldSlice',
            value: _yield,
            values: _Yield.values,
            describe: (y) => switch (y) {
              _Yield.nextTurn => 'next event-loop turn',
              _Yield.frame => '16 ms delay',
            },
            onChanged: (y) =>
                _reconfigure('yieldSlice = ${y.name}', () => _yield = y),
          ),
        ]),
        ControlGroup('Queries (timed)', [
          ActionButton(
            'sort salary',
            () => _timed('setCurrent(salary)', () => _sort.setCurrent(_salary)),
          ),
          ActionButton(
            'sort name',
            () => _timed('setCurrent(name)', () => _sort.setCurrent(_name)),
          ),
          ActionButton(
            'flip direction',
            () => _timed('toggleOrder()', () {
              _sort.toggleOrder(triState: false);
            }),
          ),
          ActionButton(
            'filter Engineering',
            () => _timed('department.toggle(Engineering)', () {
              _department.toggle('Engineering');
            }),
          ),
          ActionButton(
            'group by department',
            () => _timed(
              'department grouping ${_byDepartment.enabled ? 'off' : 'on'}',
              () => _byDepartment.enabled = !_byDepartment.enabled,
            ),
          ),
          ControlField(
            label: 'search (timed)',
            width: 150,
            onSubmitted: (q) => _timed('search "$q"', () => _search.query = q),
          ),
        ]),
        ControlGroup('Rebuild control', [
          ActionButton(
            'settle()',
            () => _timed('settle()', _controller.settle),
          ),
          ActionButton(
            'add one',
            () => _timed(
              'add(1 item)',
              () => _controller.add(SampleData.employee(_next++)),
            ),
          ),
          ActionButton(
            'update first',
            () => _timed('update(first)', () {
              final first = _controller.sourceItems.first;
              _controller.update(
                first.id,
                (e) => e.copyWith(salary: e.salary + 1),
              );
            }),
          ),
        ]),
      ],
      status: Row(
        children: [
          SizedBox(
            width: 120,
            child: _controller.isRebuilding
                ? const LinearProgressIndicator()
                : const LinearProgressIndicator(value: 1),
          ),
          const SizedBox(width: 8),
          const SizedBox.square(
            dimension: 14,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: StatusLine({
              'items': _controller.sourceItems.length,
              'visible': _controller.length,
              'isRebuilding': _controller.isRebuilding,
              'last': _lastTiming,
            }),
          ),
        ],
      ),
      body: ProjectionList<Employee>(
        projection: _projection,
        itemBuilder: (context, employee, index) =>
            EmployeeTile(employee: employee, leading: Text('#$index')),
      ),
    );
  }
}
