import 'package:flutter/material.dart';
import 'package:mz_collection/mz_collection.dart';
import 'package:mz_collection_example/data/employee.dart';
import 'package:mz_collection_example/data/sample_data.dart';
import 'package:mz_collection_example/shell/controls.dart';
import 'package:mz_collection_example/shell/feature_scaffold.dart';
import 'package:mz_collection_example/shell/feature_state.dart';
import 'package:mz_collection_example/shell/widgets/employee_tile.dart';
import 'package:mz_collection_example/shell/widgets/projection_list.dart';

Object? _readSalary(Employee e) => e.salary;
Employee _writeSalary(Employee e, Object? v) => e.copyWith(salary: v! as int);
Object? _readRole(Employee e) => e.role;
Employee _writeRole(Employee e, Object? v) => e.copyWith(role: v! as String);
Object? _readActive(Employee e) => e.active;
Employee _writeActive(Employee e, Object? v) => e.copyWith(active: v! as bool);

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

  void _setField(
    Employee employee,
    String field,
    Object? value,
    Object? Function(Employee) read,
    Employee Function(Employee, Object?) write,
  ) => run(
    'setField(${employee.id}, $field, $value)',
    () => _edits.setField(employee.id, field, value, read: read, write: write),
  );

  void _raiseEngineering() => run('transaction(raise Engineering 10%)', () {
    _edits.transaction(() {
      for (final e in _controller.sourceItems.toList()) {
        if (e.department != 'Engineering') continue;
        _edits.setField(
          e.id,
          'salary',
          (e.salary * 1.1).round(),
          read: _readSalary,
          write: _writeSalary,
        );
      }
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
      ..setField(first.id, 'salary', 1, read: _readSalary, write: _writeSalary)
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
        onPressed: () =>
            _setField(e, 'salary', e.salary + 1000, _readSalary, _writeSalary),
      ),
      IconButton(
        tooltip: 'promote to Lead',
        icon: const Icon(Icons.upgrade, size: 18),
        onPressed: () => _setField(e, 'role', 'Lead', _readRole, _writeRole),
      ),
      IconButton(
        tooltip: 'toggle active',
        icon: Icon(e.active ? Icons.toggle_on : Icons.toggle_off, size: 18),
        onPressed: () =>
            _setField(e, 'active', !e.active, _readActive, _writeActive),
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
          '"raise Engineering" is one transaction: one undo reverts all rows.\n'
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
