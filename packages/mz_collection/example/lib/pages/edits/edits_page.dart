import 'package:flutter/material.dart';
import 'package:mz_collection/mz_collection.dart';
import 'package:mz_collection_example/data/employee.dart';
import 'package:mz_collection_example/data/sample_data.dart';
import 'package:mz_collection_example/shell/controls.dart';
import 'package:mz_collection_example/shell/feature_scaffold.dart';
import 'package:mz_collection_example/shell/feature_state.dart';
import 'package:mz_collection_example/shell/widgets/employee_tile.dart';
import 'package:mz_collection_example/shell/widgets/projection_list.dart';

final _salaryField = ItemField<Employee>(
  id: 'salary',
  read: (e) => e.salary,
  write: (e, value) => e.copyWith(salary: value! as int),
);
final _roleField = ItemField<Employee>(
  id: 'role',
  read: (e) => e.role,
  write: (e, value) => e.copyWith(role: value! as String),
);
final _activeField = ItemField<Employee>(
  id: 'active',
  read: (e) => e.active,
  write: (e, value) => e.copyWith(active: value! as bool),
);

/// CollectionEdits: undoable field edits, row add / remove, transactions,
/// custom steps, dirty tracking, accept and revert.
class EditsPage extends StatefulWidget {
  const EditsPage({super.key});

  @override
  State<EditsPage> createState() => _EditsPageState();
}

class _EditsPageState extends State<EditsPage> with FeatureState<EditsPage> {
  final _salary = ValueSortOption<Employee, int>(
    id: 'salary',
    sortIdentifier: (e) => e.salary,
    sortOrder: SortOrder.descending,
  );
  late final _sort = SortManager<Employee>(options: [_salary]);
  late final _controller = CollectionController<Employee>(
    keyOf: (e) => e.id,
    sort: _sort,
  )..addAll(SampleData.employees(15));
  late final _projection = CollectionProjection<Employee>(
    controller: _controller,
  );
  late CollectionEdits<Employee> _edits;
  var _maxEntries = 100;
  var _next = 8000;

  /// Page-local state changed by a custom `record` step.
  var _banner = false;

  @override
  void initState() {
    super.initState();
    watch(_projection);
    _createEdits();
  }

  void _createEdits() {
    _edits = CollectionEdits<Employee>(_controller, maxEntries: _maxEntries);
    watch(
      _edits,
      () =>
          'edits: dirty ${_edits.isDirty}, canUndo ${_edits.canUndo}, '
          'canRedo ${_edits.canRedo}',
    );
  }

  @override
  void dispose() {
    _edits.dispose();
    _projection.close();
    _controller.dispose();
    _sort.close();
    super.dispose();
  }

  void _setFields(Employee employee, Map<ItemField<Employee>, Object?> values) {
    final changes = [
      for (final MapEntry(key: field, :value) in values.entries)
        FieldChange(employee.id, field, value),
    ];
    run('setFields($changes)', () => _edits.setFields(changes));
  }

  void _raiseEngineering() => run('setFields(raise Engineering 10%)', () {
    _edits.setFields([
      for (final e in _controller.sourceItems)
        if (e.department == 'Engineering')
          FieldChange(e.id, _salaryField, (e.salary * 1.1).round()),
    ]);
  });

  void _hireLead() => run('transaction(hire a lead)', () {
    _edits.transaction(() {
      final hired = SampleData.employee(_next++);
      _edits
        ..add(hired)
        ..setFields([FieldChange(hired.id, _roleField, 'Lead')]);
    });
  });

  void _recordBanner() => run('record(custom step: banner)', () {
    setState(() => _banner = !_banner);
    final value = _banner;
    _edits.record(
      undo: () => setState(() => _banner = !value),
      redo: () => setState(() => _banner = value),
    );
  });

  void _changeMaxEntries(int value) =>
      run('new CollectionEdits(maxEntries: $value)', () {
        _edits.dispose();
        _maxEntries = value;
        _createEdits();
      });

  void _bugRepro() => launch('remove-after-edit repro', () async {
    final first = _controller.sourceItems.first;
    _edits
      ..accept()
      ..setField(
        first.id,
        _salaryField.id,
        1,
        read: _salaryField.read,
        write: _salaryField.write,
      )
      ..remove(first.id);
    await _edits.undo();
    log.result(
      'after undo(remove): salary ${_controller[first.id]?.salary}, '
      'isDirtyAt ${_edits.isDirtyAt(first.id, 'salary')} (expected true)',
    );
    await _edits.undo();
    log.result(
      'after undo(setField): salary ${_controller[first.id]?.salary}, '
      'isDirtyAt ${_edits.isDirtyAt(first.id, 'salary')} (expected false)',
    );
  });

  String _mark(Employee e, String field) =>
      _edits.isDirtyAt(e.id, field) ? ' (edited)' : '';

  Widget _rowActions(Employee e) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton(
        tooltip: 'salary +1000',
        icon: const Icon(Icons.add, size: 18),
        onPressed: () => _setFields(e, {_salaryField: e.salary + 1000}),
      ),
      IconButton(
        tooltip: 'promote to Lead, salary +5000',
        icon: const Icon(Icons.upgrade, size: 18),
        onPressed: () =>
            _setFields(e, {_roleField: 'Lead', _salaryField: e.salary + 5000}),
      ),
      IconButton(
        tooltip: 'toggle active',
        icon: Icon(e.active ? Icons.toggle_on : Icons.toggle_off, size: 18),
        onPressed: () => _setFields(e, {_activeField: !e.active}),
      ),
      IconButton(
        tooltip: 'remove row',
        icon: const Icon(Icons.delete_outline, size: 18),
        onPressed: () =>
            run('edits.remove(${e.id})', () => _edits.remove(e.id)),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    return FeatureScaffold(
      title: 'Edits, undo / redo and transactions',
      summary:
          'CollectionEdits records field edits (read / write pairs for '
          'immutable items), row additions and removals and custom steps. '
          'Dirty rows are tinted; accept() makes the current state clean, '
          'revert() goes back to it.',
      tryThis:
          'Raise a salary twice, then undo / redo: the row also re-sorts.\n'
          '"raise Engineering" is one step: one undo reverts all rows. So is\n'
          '"hire a lead", a transaction that adds a row and edits it.\n'
          'Edit, accept, edit again, revert: only the post-accept edits go.\n'
          '"remove-after-edit repro": undo brings the row back still dirty.',
      log: log,
      controls: [
        ControlGroup('History', [
          ActionButton(
            'undo',
            _edits.canUndo ? () => launch('undo()', _edits.undo) : null,
          ),
          ActionButton(
            'redo',
            _edits.canRedo ? () => launch('redo()', _edits.redo) : null,
          ),
          ActionButton('accept', () => run('accept()', _edits.accept)),
          ActionButton('revert', () => launch('revert()', _edits.revert)),
          LabeledDropdown<int>(
            label: 'maxEntries',
            value: _maxEntries,
            values: const [2, 5, 100],
            onChanged: _changeMaxEntries,
          ),
        ]),
        ControlGroup('Steps', [
          ActionButton(
            'add row',
            () => run(
              'edits.add(new)',
              () => _edits.add(SampleData.employee(_next++)),
            ),
          ),
          ActionButton('raise Engineering 10%', _raiseEngineering),
          ActionButton('hire a lead', _hireLead),
          ActionButton('record custom step', _recordBanner),
          ActionButton('remove-after-edit repro', _bugRepro),
        ]),
      ],
      status: StatusLine({
        'isDirty': _edits.isDirty,
        'dirtyKeys': _edits.dirtyKeys.join(','),
        'removedKeys': _edits.removedKeys.join(','),
        'canUndo': _edits.canUndo,
        'canRedo': _edits.canRedo,
        'banner (custom step)': _banner,
      }),
      body: Column(
        children: [
          if (_banner)
            MaterialBanner(
              content: const Text('Custom undoable step: banner shown'),
              actions: [
                TextButton(
                  onPressed: () => launch('undo()', _edits.undo),
                  child: const Text('Undo'),
                ),
              ],
            ),
          Expanded(
            child: ProjectionList<Employee>(
              projection: _projection,
              itemBuilder: (context, employee, index) => EmployeeTile(
                employee: employee,
                dirty: _edits.isDirtyAt(employee.id),
                subtitle:
                    '\$${employee.salary}${_mark(employee, 'salary')}'
                    ' · ${employee.role}${_mark(employee, 'role')}'
                    ' · active ${employee.active}${_mark(employee, 'active')}',
                trailing: _rowActions(employee),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
