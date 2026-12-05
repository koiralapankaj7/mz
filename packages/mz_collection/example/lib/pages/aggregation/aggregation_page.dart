import 'package:flutter/material.dart';
import 'package:mz_collection/mz_collection.dart';
import 'package:mz_collection_example/data/employee.dart';
import 'package:mz_collection_example/data/sample_data.dart';
import 'package:mz_collection_example/shell/controls.dart';
import 'package:mz_collection_example/shell/feature_scaffold.dart';
import 'package:mz_collection_example/shell/feature_state.dart';
import 'package:mz_collection_example/shell/widgets/employee_tile.dart';
import 'package:mz_collection_example/shell/widgets/projection_list.dart';

/// Built-in and custom aggregations per group and for the whole
/// collection.
class AggregationPage extends StatefulWidget {
  const AggregationPage({super.key});

  @override
  State<AggregationPage> createState() => _AggregationPageState();
}

class _AggregationPageState extends State<AggregationPage>
    with FeatureState<AggregationPage> {
  final _median = Aggregation<Employee, double?>(
    id: 'median',
    label: 'Median salary (custom)',
    aggregate: (items) {
      if (items.isEmpty) return null;
      final sorted = items.map((e) => e.salary).toList()..sort();
      final middle = sorted.length ~/ 2;
      return sorted.length.isOdd
          ? sorted[middle].toDouble()
          : (sorted[middle - 1] + sorted[middle]) / 2;
    },
  );
  final _aggregations = AggregationManager<Employee>(
    aggregations: [
      Aggregation.count<Employee>(id: 'count'),
      Aggregation.sum<Employee>(id: 'sum', valueGetter: (e) => e.salary),
      Aggregation.average<Employee>(id: 'avg', valueGetter: (e) => e.salary),
      Aggregation.min<Employee, DateTime>(
        id: 'firstJoined',
        valueGetter: (e) => e.joined,
      ),
      Aggregation.max<Employee, num>(
        id: 'maxRating',
        valueGetter: (e) => e.rating,
      ),
      Aggregation.first<Employee, String>(
        id: 'first',
        valueGetter: (e) => e.name,
      ),
      Aggregation.last<Employee, String>(
        id: 'last',
        valueGetter: (e) => e.name,
      ),
      Aggregation.distinct<Employee, String>(
        id: 'cities',
        valueGetter: (e) => e.city,
      ),
      Aggregation.percentage<Employee>(
        id: 'active%',
        predicate: (e) => e.active,
      ),
    ],
  );
  final _active = Filter<Employee, bool>(
    id: 'active',
    test: (e, v) => e.active == v,
  );
  late final _filter = FilterManager<Employee>(filters: [_active]);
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
    filter: _filter,
    group: _group,
  )..addAll(SampleData.employees(50));
  late final _projection = CollectionProjection<Employee>(
    controller: _controller,
    aggregations: _aggregations,
  );
  var _next = 6000;

  @override
  void initState() {
    super.initState();
    watch(_projection);
    watch(
      _aggregations,
      () => 'aggregations: ${_aggregations.aggregations.map((a) => a.id)}',
    );
  }

  @override
  void dispose() {
    _projection.close();
    _controller.dispose();
    _filter.close();
    _group.close();
    _aggregations.close();
    super.dispose();
  }

  String _format(Object? value) => switch (value) {
    null => '–',
    // Checked first: on the web every int is also a double.
    final int i => '$i',
    final double d => d.toStringAsFixed(d.abs() >= 100 ? 0 : 1),
    final DateTime t => '${t.year}-${t.month}',
    _ => '$value',
  };

  String _summary(AggregateResult? result) {
    if (result == null) return '';
    return result.entries
        .map((entry) => '${entry.key} ${_format(entry.value)}')
        .join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final total = _aggregations.aggregate(_controller.items.toList());
    final hasMedian = _aggregations['median'] != null;
    return FeatureScaffold(
      title: 'Aggregation',
      summary:
          'An AggregationManager holds named aggregations (count, sum, '
          'average, min, max, first, last, distinct, percentage, or any '
          'function). Pass it to the projection and every group header has '
          'aggregatesAt(index).',
      tryThis:
          'Toggle "active only": counts and sums follow the filter.\n'
          'Add the custom median aggregation and remove it again.\n'
          'aggregateGroups computes for arbitrary key → items maps.',
      log: log,
      controls: [
        ToggleChip(
          'active only',
          value: _active.contains(true),
          onChanged: (_) =>
              run('active.toggle(true)', () => _active.toggle(true)),
        ),
        ActionButton(
          hasMedian ? 'remove median' : 'add median',
          () => run(
            hasMedian ? 'remove(median)' : 'add(median)',
            () => hasMedian
                ? _aggregations.remove('median')
                : _aggregations.add(_median),
          ),
        ),
        ActionButton(
          'add employee',
          () => run(
            'controller.add',
            () => _controller.add(SampleData.employee(_next++)),
          ),
        ),
        ActionButton(
          'aggregateGroups(by role)',
          () => run('aggregateGroups(by role)', () {
            final byRole = <String, List<Employee>>{};
            for (final e in _controller.items) {
              (byRole[e.role] ??= []).add(e);
            }
            return {
              for (final MapEntry(:key, :value)
                  in _aggregations.aggregateGroups(byRole).entries)
                key: value.get<int>('count'),
            };
          }),
        ),
        ActionButton(
          'getAggregation<int>(count)',
          () => run(
            'getAggregation<int>(count)?.compute(all)',
            () => _aggregations
                .getAggregation<int>('count')
                ?.compute(_controller.sourceItems.toList()),
          ),
        ),
      ],
      status: StatusLine({'grand total': _summary(total)}),
      body: ProjectionList<Employee>(
        projection: _projection,
        headerTrailing: (info, index) => Flexible(
          child: Text(
            _summary(_projection.aggregatesAt(index)),
            style: Theme.of(context).textTheme.bodySmall,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        itemBuilder: (context, employee, index) =>
            EmployeeTile(employee: employee),
      ),
    );
  }
}
