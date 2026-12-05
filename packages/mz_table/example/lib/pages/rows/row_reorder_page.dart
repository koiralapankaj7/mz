import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/event_log.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// Dragging rows to move them.
class RowReorderPage extends StatefulWidget {
  const RowReorderPage({super.key});

  @override
  State<RowReorderPage> createState() => _RowReorderPageState();
}

class _RowReorderPageState extends State<RowReorderPage>
    with EmployeeTableData {
  final _log = EventLog();
  bool _enabled = true;
  bool _custom = false;
  bool _lockInactive = true;
  bool _activeOnly = false;

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => [
    MzColumn(
      id: 'drag',
      title: 'Drag',
      width: const MzColumnWidth.fixed(44),
      pin: MzColumnPin.leading,
      headerBuilder: (context) => const SizedBox.shrink(),
      cellBuilder: (context, cell) => _DragGrip(
        locked: _lockInactive && !(data.itemAt(cell.row)?.active ?? true),
      ),
      actions: const {
        MzColumnAction.pin,
        MzColumnAction.hide,
        MzColumnAction.select,
        MzColumnAction.menu,
      },
    ),
    columns.id(),
    columns.name(),
    columns.department(),
    columns.level(),
    columns.city(),
    columns.salary(),
    columns.active(),
  ];

  @override
  void dispose() {
    _log.dispose();
    super.dispose();
  }

  /// Whether a moved row stays where it lands: the rows show in list
  /// order (unsorted, unfiltered, ungrouped).
  bool get _canMoveRows =>
      data.sortKeys.isEmpty &&
      data.filters.isEmpty &&
      data.where == null &&
      data.groupBy.isEmpty;

  /// `MzRowReordering.onReorder`: each phase of a move (a drag's Start,
  /// Update per drop place and End; a key's End only). The End moves the
  /// rows with `applyTo`, or as its whole drop ([MzRowReorderEnd.move]).
  void _onReorder(MzRowReorderEvent event) {
    _log.add('onReorder $event');
    if (event is! MzRowReorderEnd || event.cancelled) return;
    if (_custom && event.move != null) return _onMove(event.move!);
    data.items = event.applyTo(data.items);
  }

  /// [MzRowReorderEnd.move]: the whole drop, every dragged row at once.
  void _onMove(MzRowMove move) {
    final items = data.items;
    final moving = move.indexes.toSet();
    final list = [
      for (final (i, e) in items.indexed)
        if (!moving.contains(i)) e,
    ]..insertAll(move.toIndex, [for (final i in move.indexes) items[i]]);
    _log.add(
      'move(${move.keys.join(', ')} → ${move.toIndex}, '
      'insertIndex ${move.insertIndex})',
    );
    data.items = list;
  }

  void _setActiveOnly(bool value) {
    setState(() => _activeOnly = value);
    data.where = value ? (e) => e.active : null;
  }

  void _setLock(bool value) {
    setState(() {
      _lockInactive = value;
      data.columns = buildColumns(columns);
    });
  }

  void _toggleGrouping() =>
      data.groupBy = data.groupBy.isEmpty ? const ['department'] : const [];

  MzRowReordering? get _reorder => _enabled && _canMoveRows
      ? MzRowReordering(
          canDrag: _lockInactive
              ? (i, kind) => kind.isRow && (data.itemAt(i)?.active ?? false)
              : null,
          onReorder: _onReorder,
        )
      : null;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _buildPage(context),
  );

  Widget _buildPage(BuildContext context) => GalleryPage(
    title: 'Row drag reorder',
    description:
        'MzTable.rowReordering makes rows draggable. With a mouse, drag a row '
        'anywhere (or by its grip, an MzRowDragHandle in the first '
        'column); on touch, long-press anywhere on the row, then drag '
        '(MzRowReordering.pickup changes this). The table reports the drop '
        '(MzRowReordering.onReorder; its end applies per row, or its move '
        'for the whole drop) '
        'and the page moves the item in its list. It offers reorder only '
        'while the rows show in list order: unsorted, unfiltered and '
        'ungrouped (a moved row would otherwise jump back). Sort, filter '
        'or group with the buttons and rows stop dragging. canDrag locks '
        'rows: with the '
        'switch on, inactive employees (greyed, lock icon) stay put. Rows '
        'never reorder here while group rows show (a move can take rows '
        'into groups: see the group drag page).',
    table: MzTable(
      delegate: data.rows,
      columns: data.columns,
      columnHiding: columnHiding,
      pinning: tablePinning,
      controller: controller,
      sorting: data.sorting,
      columnResizing: columnResizing,
      rowReordering: _reorder,
      style: MzTableStyle(
        row: _lockInactive
            ? (row) => data.itemAt(row)?.active ?? true
                  ? null
                  : const MzRowStyle(enabled: false)
            : null,
      ),
    ),
    below: EventLogView(log: _log, height: 90),
    controls: [
      ControlSection(
        title: 'Reorder',
        children: [
          SwitchControl(
            label: 'Rows can be dragged',
            help: 'MzTable.rowReordering: MzRowReordering(onReorder: …)',
            value: _enabled,
            onChanged: (v) => setState(() => _enabled = v),
          ),
          SwitchControl(
            label: 'Lock inactive employees',
            help: 'MzRowReordering.canDrag: (i, kind) => rows[i].active',
            value: _lockInactive,
            onChanged: _enabled ? _setLock : null,
          ),
          SwitchControl(
            label: 'Whole drops (MzRowReorderEnd.move)',
            help:
                'MzRowReorderEnd.move: every dragged row at once; off: '
                'MzRowReorderEnd.applyTo per row',
            value: _custom,
            onChanged: _enabled ? (v) => setState(() => _custom = v) : null,
          ),
        ],
      ),
      ControlSection(
        title: 'When rows can move',
        children: [
          ActionsControl(
            actions: {
              'Sort by name': () => data.sortKeys = const [MzSortKey('name')],
              'Clear sort': () => data.sortKeys = const [],
              'Group by department': _toggleGrouping,
            },
          ),
          SwitchControl(
            label: 'Only active employees',
            help: 'data.where = (e) => e.active (plain Dart)',
            value: _activeOnly,
            onChanged: _setActiveOnly,
          ),
          ReadoutControl(
            listenable: data,
            text: () => [
              'rows in list order: $_canMoveRows',
              'sort: ${data.sortKeys.map((k) => k.columnId).join(', ')}',
              'grouped: ${data.groupBy.join(', ')}',
              'order: ${data.items.take(12).map((e) => e.id).join(' ')} …',
            ].join('\n'),
          ),
        ],
      ),
    ],
  );
}

/// A grip that picks its row up on a plain drag, also on touch
/// (MzRowDragHandle); locked rows show a lock instead.
class _DragGrip extends StatelessWidget {
  const _DragGrip({required this.locked});

  final bool locked;

  @override
  Widget build(BuildContext context) {
    final colors = MzTableTokens.of(context).colors;
    final icon = Center(
      child: Icon(
        locked ? Icons.lock_outline : Icons.drag_indicator,
        size: 18,
        color: colors.outline,
      ),
    );
    return locked ? icon : MzRowDragHandle(child: icon);
  }
}
