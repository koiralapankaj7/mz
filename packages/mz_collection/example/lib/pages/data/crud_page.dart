import 'package:flutter/material.dart';
import 'package:mz_collection/mz_collection.dart';
import 'package:mz_collection_example/data/employee.dart';
import 'package:mz_collection_example/data/sample_data.dart';
import 'package:mz_collection_example/shell/controls.dart';
import 'package:mz_collection_example/shell/feature_scaffold.dart';
import 'package:mz_collection_example/shell/feature_state.dart';
import 'package:mz_collection_example/shell/widgets/employee_tile.dart';
import 'package:mz_collection_example/shell/widgets/projection_list.dart';

/// Every keyed mutation of `CollectionController` and the `changes` each
/// notification reports.
class CrudPage extends StatefulWidget {
  const CrudPage({super.key});

  @override
  State<CrudPage> createState() => _CrudPageState();
}

class _CrudPageState extends State<CrudPage> with FeatureState<CrudPage> {
  final _salary = ValueSortOption<Employee, int>(
    id: 'salary',
    sortIdentifier: (e) => e.salary,
  );
  late final _sort = SortManager<Employee>();
  late final _controller = CollectionController<Employee>(
    keyOf: (e) => e.id,
    sort: _sort,
  );
  late final _projection = CollectionProjection<Employee>(
    controller: _controller,
  );
  final _key = TextEditingController(text: 'e0003');
  final _from = TextEditingController(text: '0');
  final _to = TextEditingController(text: '3');
  var _next = 9000;

  Employee _fresh() => SampleData.employee(_next++);

  String get _target => _key.text.trim();

  int _intOf(TextEditingController field) => int.tryParse(field.text) ?? 0;

  @override
  void initState() {
    super.initState();
    _controller.addAll(SampleData.employees(12));
    watch(_projection);
    watch(
      _controller,
      () =>
          'controller notified: '
          '${describeCollectionChanges(_controller.changes)}',
    );
  }

  @override
  void dispose() {
    _projection.close();
    _controller.dispose();
    _sort.close();
    _key.dispose();
    _from.dispose();
    _to.dispose();
    super.dispose();
  }

  Employee? _targetItem() {
    final item = _controller[_target];
    if (item == null) log.error('No item with key "$_target"');
    return item;
  }

  @override
  Widget build(BuildContext context) {
    return FeatureScaffold(
      title: 'CRUD and keyed mutations',
      summary:
          'Items are stored as-is and found by keyOf. Single edits patch the '
          'structure in place and report Inserted/Removed; bulk edits report '
          'Rebuilt or patch per section. Tap a row to target its key.',
      tryThis:
          'Turn on "Sorted by salary" and add or update: the item lands at its '
          'sorted position (Inserted/Removed changes, not a rebuild).\n'
          'Try "update (change key)": identity must be preserved, '
          'an ArgumentError is logged.\n'
          'addAll with a duplicate: first wins; upsertAll: last wins.',
      log: log,
      controls: [
        ControlGroup('Target', [
          ControlField(
            label: 'key',
            controller: _key,
            width: 110,
            onChanged: (_) => setState(() {}),
          ),
          ControlField(label: 'move from', controller: _from, width: 110),
          ControlField(
            label: 'move to / insert at',
            controller: _to,
            width: 160,
          ),
          ToggleChip(
            'Sorted by salary',
            value: _sort.isNotEmpty,
            onChanged: (on) => run(
              on ? 'sort.add(salary)' : 'sort.clearSorts()',
              () => on ? _sort.add(_salary) : _sort.clearSorts(),
            ),
          ),
        ]),
        ControlGroup('Add', [
          ActionButton(
            'add',
            () => run('add(new)', () => _controller.add(_fresh())),
          ),
          ActionButton(
            'add duplicate',
            () => run(
              'add(existing key) returns false',
              () => _controller.add(_controller.sourceItems.first),
            ),
          ),
          ActionButton(
            'addAll (3 + dup)',
            () => run('addAll → added count', () {
              final fresh = [_fresh(), _fresh(), _fresh()];
              return _controller.addAll([
                ...fresh,
                fresh.first.copyWith(name: 'Duplicate (ignored)'),
              ]);
            }),
          ),
          ActionButton(
            'insert at',
            () => run(
              'insert(${_intOf(_to)}, new)',
              () => _controller.insert(_intOf(_to), _fresh()),
            ),
          ),
          ActionButton(
            'prependAll (2)',
            () => run(
              'prependAll → added',
              () => _controller.prependAll([_fresh(), _fresh()]),
            ),
          ),
        ]),
        ControlGroup('Change', [
          ActionButton(
            'update salary +5k',
            () => run('update($_target)', () {
              if (_targetItem() == null) return;
              _controller.update(
                _target,
                (e) => e.copyWith(salary: e.salary + 5000),
              );
            }),
          ),
          ActionButton(
            'update (change key)',
            () => run(
              'update($_target) with a new key',
              () => _controller.update(_target, (e) => e.withId('${e.id}x')),
            ),
          ),
          ActionButton(
            'upsert existing',
            () => run('upsert(existing) → added?', () {
              final item = _targetItem();
              if (item == null) return null;
              return _controller.upsert(item.copyWith(name: 'Upserted Name'));
            }),
          ),
          ActionButton(
            'upsert new',
            () =>
                run('upsert(new) → added?', () => _controller.upsert(_fresh())),
          ),
          ActionButton(
            'upsertAll (mixed)',
            () => run('upsertAll → added count', () {
              final first = _controller.sourceItems.first;
              return _controller.upsertAll([
                first.copyWith(role: 'Lead'),
                _fresh(),
                first.copyWith(role: 'Intern (last wins)'),
              ]);
            }),
          ),
          ActionButton(
            'move',
            () => run(
              'move(${_intOf(_from)}, ${_intOf(_to)})',
              () => _controller.move(_intOf(_from), _intOf(_to)),
            ),
          ),
          ActionButton(
            'applyDiff',
            () => run('applyDiff(upsert 2, remove 1)', () {
              final source = _controller.sourceItems;
              if (source.length < 2) return;
              _controller.applyDiff(
                upserts: [source[0].copyWith(salary: 1), _fresh()],
                removals: [source.last.id],
              );
            }),
          ),
          ActionButton(
            'replaceAll (8)',
            () => run(
              'replaceAll(8 new)',
              () => _controller.replaceAll([
                for (var i = 0; i < 8; i++) _fresh(),
              ]),
            ),
          ),
        ]),
        ControlGroup('Remove', [
          ActionButton(
            'remove',
            () => run(
              'remove($_target) → removed',
              () => _controller.remove(_target),
            ),
          ),
          ActionButton(
            'removeAll (first 2)',
            () => run(
              'removeAll(first two keys)',
              () => _controller.removeAll(
                _controller.sourceItems.take(2).map((e) => e.id).toList(),
              ),
            ),
          ),
          ActionButton(
            'removeWhere salary<70k',
            () => run(
              'removeWhere(salary < 70000) → count',
              () => _controller.removeWhere((e) => e.salary < 70000),
            ),
          ),
          ActionButton('clear', () => run('clear()', _controller.clear)),
        ]),
        ControlGroup('Read', [
          ActionButton(
            'controller[key]',
            () => run('controller[$_target]', () => _controller[_target]),
          ),
          ActionButton(
            'containsKey',
            () => run(
              'containsKey($_target)',
              () => _controller.containsKey(_target),
            ),
          ),
          ActionButton(
            'getAll',
            () => run(
              'getAll([$_target, missing])',
              () => _controller.getAll([_target, 'missing']),
            ),
          ),
        ]),
      ],
      status: StatusLine({
        'sourceItems': _controller.sourceItems.length,
        'length (after filters)': _controller.length,
        'isEmpty': _controller.isEmpty,
        'target present': _controller.containsKey(_target),
      }),
      body: ProjectionList<Employee>(
        projection: _projection,
        emptyText: 'Empty: add or replaceAll',
        itemBuilder: (context, employee, index) => EmployeeTile(
          employee: employee,
          selected: employee.id == _target,
          leading: Text('#$index'),
          trailing: Text(
            'source #${_controller.sourceItems.indexOf(employee)}',
          ),
          onTap: () => setState(() => _key.text = employee.id),
        ),
      ),
    );
  }
}
