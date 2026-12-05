import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/event_log.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// Inserting, duplicating and removing rows as undoable data edits.
class RowEditingPage extends StatefulWidget {
  const RowEditingPage({super.key});

  @override
  State<RowEditingPage> createState() => _RowEditingPageState();
}

class _RowEditingPageState extends State<RowEditingPage>
    with EmployeeTableData {
  final _log = EventLog();
  int _nextId = 1;

  @override
  bool get editable => true;

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => [
    columns.id(),
    columns.name(),
    columns.department(),
    columns.level(),
    columns.city(),
    columns.salary(),
    columns.active(),
  ];

  @override
  void didCreateData() {
    _nextId = data.items.fold(0, (max, e) => e.id > max ? e.id : max) + 1;
  }

  @override
  void dispose() {
    _log.dispose();
    super.dispose();
  }

  /// The selected employees, in list order.
  List<Employee> get _selected => [
    for (final e in data.items)
      if (data.selected.contains(data.keyOf(e))) e,
  ];

  /// The shown row index after the last selected row; the end when none
  /// is selected.
  int get _afterSelection {
    final shown = data.shown;
    final last = shown.lastIndexWhere(
      (e) => data.selected.contains(data.keyOf(e)),
    );
    return last < 0 ? shown.length : last + 1;
  }

  /// Puts [added] before the shown row at [index] (at the end past the
  /// last one), as one undo step.
  void _insert(int index, List<Employee> added, String what) {
    final shown = data.shown;
    final at = index < shown.length
        ? data.items.indexOf(shown[index])
        : data.items.length;
    data.batch(() {
      for (final (i, e) in added.indexed) {
        data.edits.insert(at + i, e);
      }
    });
    _log.add(
      'inserted ${added.length} at shown row $index ($what, ids '
      '${added.map((e) => e.id).join(', ')})',
    );
    data.selected = MzSelectedRows({for (final e in added) data.keyOf(e)});
  }

  List<Employee> _blanks(int count) => [
    for (var i = 0; i < count; i++) EmployeeData.blank(_nextId++),
  ];

  void _duplicate() {
    final source = _selected;
    if (source.isEmpty) {
      _log.add('Select rows to duplicate first');
      return;
    }
    final copies = [
      for (final e in source)
        EmployeeData.blank(_nextId++)
          ..assign(e)
          ..name = '${e.name} (copy)',
    ];
    _insert(_afterSelection, copies, 'duplicate');
  }

  void _remove() {
    final doomed = _selected;
    if (doomed.isEmpty) {
      _log.add('Select rows to remove first');
      return;
    }
    // A removed row's staged values and results go with it.
    data.batch(() {
      for (final e in doomed) {
        data.discardRow(data.keyOf(e));
        data.edits.remove(data.keyOf(e));
      }
    });
    _log.add(
      'removed ${doomed.length} rows (ids '
      '${doomed.map((e) => e.id).join(', ')})',
    );
    data.selected = MzSelectedRows.none;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _buildPage(context),
  );

  Widget _buildPage(BuildContext context) => GalleryPage(
    title: 'Add & delete rows',
    description:
        'The rows belong to the app: the page inserts and removes items '
        "through the data's edits (mz_collection CollectionEdits.insert / "
        'remove in one transaction), so every insert, duplicate or removal, '
        'however many rows, undoes as one step, and cell edits '
        '(MzTableEditing.onEdit) undo in the same history. '
        'Tick rows in the checkbox column, then use the buttons; click a '
        'cell and press Ctrl/Cmd+Z to undo or Ctrl/Cmd+Shift+Z (Ctrl+Y) to '
        'redo, or use the buttons. A removed row leaves the selection, and '
        'its pending edits go with it.',
    table: MzTable(
      delegate: data.rows,
      columns: data.columns,
      columnHiding: columnHiding,
      pinning: tablePinning,
      controller: controller,
      sorting: data.sorting,
      columnResizing: columnResizing,
      navigation: const MzTableNavigation.cells(),
      selection: data.rowSelection(checkboxColumn: const MzCheckboxColumn()),
      editing: data.editing(),
    ),
    below: EventLogView(log: _log, height: 100),
    controls: [
      ControlSection(
        title: 'Insert',
        children: [
          ActionsControl(
            actions: {
              'At top': () => _insert(0, _blanks(1), 'top'),
              'After selection': () =>
                  _insert(_afterSelection, _blanks(1), 'after selection'),
              'At end': () => _insert(data.shown.length, _blanks(1), 'end'),
              '3 at top (one step)': () => _insert(0, _blanks(3), 'top'),
            },
          ),
          const HintControl(
            'The index is a shown row; the new rows go before its item in '
            'the list.',
          ),
        ],
      ),
      ControlSection(
        title: 'Selected rows',
        children: [
          ActionsControl(
            actions: {
              'Duplicate': _duplicate,
              'Remove': _remove,
              'Clear selection': () => data.selected = MzSelectedRows.none,
            },
          ),
        ],
      ),
      ControlSection(
        title: 'Undo',
        children: [
          ActionsControl(
            actions: {
              'Undo': data.canUndo ? data.undo : null,
              'Redo': data.canRedo ? data.redo : null,
            },
          ),
          ReadoutControl(
            listenable: data,
            text: () => [
              'items: ${data.items.length}',
              'shown rows: ${data.shown.length}',
              'selected: ${_selected.length}',
              'canUndo: ${data.canUndo}  canRedo: ${data.canRedo}',
            ].join('\n'),
          ),
        ],
      ),
    ],
  );
}
