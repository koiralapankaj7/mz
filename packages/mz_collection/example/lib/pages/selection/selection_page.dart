import 'package:flutter/material.dart';
import 'package:mz_collection/mz_collection.dart';
import 'package:mz_collection_example/data/employee.dart';
import 'package:mz_collection_example/data/sample_data.dart';
import 'package:mz_collection_example/shell/controls.dart';
import 'package:mz_collection_example/shell/feature_scaffold.dart';
import 'package:mz_collection_example/shell/feature_state.dart';
import 'package:mz_collection_example/shell/widgets/employee_tile.dart';
import 'package:mz_collection_example/shell/widgets/projection_list.dart';

/// Single and multi selection, scopes, tri-state group checkboxes and
/// selection snapshots.
class SelectionPage extends StatefulWidget {
  const SelectionPage({super.key});

  @override
  State<SelectionPage> createState() => _SelectionPageState();
}

class _SelectionPageState extends State<SelectionPage>
    with FeatureState<SelectionPage> {
  final _group = GroupManager<Employee>(
    options: [
      GroupOption<Employee, String>(
        id: 'department',
        valueBuilder: (e) => e.department,
      ),
    ],
  );

  /// Caller-owned, so it is shared with the controller and outlives it.
  final _selection = SelectionManager();
  late final _controller = CollectionController<Employee>(
    keyOf: (e) => e.id,
    group: _group,
    selection: _selection,
  )..addAll(SampleData.employees(30));
  late final _projection = CollectionProjection<Employee>(
    controller: _controller,
  );
  var _multi = true;
  Object? _scope;
  String _snapshot = '';

  static const _scopes = <Object?>[null, 'review', 'export'];

  @override
  void initState() {
    super.initState();
    watch(_projection);
    watch(
      _selection,
      () =>
          'selection changed: scope ${_scope ?? 'default'} has '
          '${_selection.countAllIn(scope: _scope)}',
    );
  }

  @override
  void dispose() {
    _projection.close();
    _controller.dispose();
    _group.close();
    _selection.close();
    super.dispose();
  }

  void _tap(String key) {
    if (_multi) {
      _selection.select(key, scope: _scope);
      return;
    }
    final already = _selection.isSelected(key, scope: _scope);
    _selection.clear(scope: _scope);
    if (!already) _selection.select(key, scope: _scope, state: Tristate.yes);
  }

  List<String> get _visibleKeys => _controller.items.map((e) => e.id).toList();

  Widget _groupCheckbox(GroupInfo<Employee> info) {
    final keys = info.node.flattenedKeys.toList();
    final state = _selection.stateOf(keys, scope: _scope);
    final next = state == SelectionState.all ? Tristate.no : Tristate.yes;
    return Checkbox(
      tristate: true,
      semanticLabel: 'Select all in ${info.label}',
      value: switch (state) {
        SelectionState.all => true,
        SelectionState.none => false,
        SelectionState.partial => null,
      },
      onChanged: (_) => run(
        'selectAll(${info.label}, ${next.name})',
        () => _selection.selectAll(keys, scope: _scope, state: next),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final firstTen = _visibleKeys.take(10).toList();
    return FeatureScaffold(
      title: 'Selection',
      summary:
          'SelectionManager stores selected keys per scope (null is the '
          'default scope). Group checkboxes use stateOf for none / partial / '
          'all. Removing items drops their keys.',
      tryThis:
          'Tick a group header: all its rows; untick one row: partial.\n'
          'Switch scope to "review" and select others: scopes are separate.\n'
          'Remove selected rows: selection count drops with them.\n'
          '"select(no) on empty scope" leaves no empty scope behind.',
      log: log,
      controls: [
        ControlGroup('Mode', [
          ToggleChip(
            'multi select',
            value: _multi,
            onChanged: (v) => setState(() => _multi = v),
          ),
          LabeledDropdown<Object?>(
            label: 'scope',
            value: _scope,
            values: _scopes,
            describe: (s) => s == null ? 'default (null)' : '$s',
            onChanged: (s) => setState(() => _scope = s),
          ),
        ]),
        ControlGroup('Change', [
          ActionButton(
            'select all visible',
            () => run(
              'selectAll(visible, yes)',
              () => _selection.selectAll(_visibleKeys, scope: _scope),
            ),
          ),
          ActionButton(
            'invert visible',
            () => run(
              'selectAll(visible, toggle)',
              () => _selection.selectAll(
                _visibleKeys,
                scope: _scope,
                state: Tristate.toggle,
              ),
            ),
          ),
          ActionButton(
            'clear scope',
            () => run(
              'clear(scope: $_scope)',
              () => _selection.clear(scope: _scope),
            ),
          ),
          ActionButton(
            'clearAll',
            () => run('clearAll()', _selection.clearAll),
          ),
          ActionButton(
            'remove selected rows',
            () => run(
              'controller.removeAll(selected in scope)',
              () => _controller
                  .removeAll(_selection.allSelectedIn(scope: _scope))
                  .length,
            ),
          ),
          ActionButton(
            'select(no) on empty scope',
            () => run('select(x, scope: empty, state: no)', () {
              _selection.select('x', scope: 'empty', state: Tristate.no);
              return 'isNotEmpty ${_selection.isNotEmpty}, '
                  'scopes ${_selection.scopes.toList()}';
            }),
          ),
        ]),
        ControlGroup('Query', [
          ActionButton(
            'countIn(first 10)',
            () => run(
              'countIn(first 10 visible)',
              () => _selection.countIn(firstTen, scope: _scope),
            ),
          ),
          ActionButton(
            'selectedIn(first 10)',
            () => run(
              'selectedIn(first 10 visible)',
              () => _selection.selectedIn(firstTen, scope: _scope),
            ),
          ),
          ActionButton(
            'stateOf(first 10)',
            () => run(
              'stateOf(first 10 visible)',
              () => _selection.stateOf(firstTen, scope: _scope),
            ),
          ),
          ActionButton(
            'allSelected',
            () =>
                run('allSelected (every scope)', () => _selection.allSelected),
          ),
        ]),
        ControlGroup('Snapshot', [
          ActionButton(
            'capture',
            () => run(
              'captureState().toQueryString()',
              () => _snapshot = _selection.captureState().toQueryString(),
            ),
          ),
          ActionButton(
            'restore',
            _snapshot.isEmpty
                ? null
                : () => run(
                    'restoreState(fromQueryString)',
                    () => _selection.restoreState(
                      SelectionSnapshot.fromQueryString(_snapshot),
                    ),
                  ),
          ),
        ]),
      ],
      status: StatusLine({
        'in scope': _selection.countAllIn(scope: _scope),
        'total (all scopes)': _selection.count,
        'scopes': _selection.scopes.map((s) => s ?? 'default').join(', '),
        'snapshot': _snapshot.isEmpty ? '-' : _snapshot,
      }),
      body: ProjectionList<Employee>(
        projection: _projection,
        headerTrailing: (info, index) => _groupCheckbox(info),
        itemBuilder: (context, employee, index) {
          final selected = _selection.isSelected(employee.id, scope: _scope);
          return EmployeeTile(
            employee: employee,
            selected: selected,
            leading: _multi
                ? Checkbox(
                    value: selected,
                    semanticLabel: 'Select ${employee.name}',
                    onChanged: (_) => _tap(employee.id),
                  )
                : Icon(
                    selected
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                  ),
            onTap: () => _tap(employee.id),
          );
        },
      ),
    );
  }
}
