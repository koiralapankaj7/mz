import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/data/index_table_data.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/event_log.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// Rows of the app's own among the table's rows, in the table's columns
/// (MzTableRow.cells of MzSliverTable.planOf): notes that size to their
/// content (autoHeight), span columns, move by their own drag handle and
/// follow the table's column resize and move, as its data rows do (what
/// the 1.x table's cell rows did, with their resize and drag handles and
/// their spans).
class AppRowsPage extends StatefulWidget {
  const AppRowsPage({super.key});

  @override
  State<AppRowsPage> createState() => _AppRowsPageState();
}

class _AppRowsPageState extends State<AppRowsPage> with EmployeeTableData {
  /// The column the note's text starts in.
  static const _noteColumn = 'email';

  /// How many columns the note spans from [_noteColumn].
  static const _noteSpan = 4;

  /// Each note's text, by its id (the employee it was written for).
  final Map<int, String> _notes = {};

  /// The employee key each note shows under: the page's presentation, as
  /// an app keeps where its own rows go.
  final Map<int, String> _under = {};

  /// Moves when the notes or where they show change ([ExtraRows.version]).
  int _version = 0;

  final _log = EventLog();

  bool _autoHeight = true;
  bool _span = true;
  bool _moveNotes = true;

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => [
    columns.id(),
    columns.name(pin: MzColumnPin.leading),
    columns.email(),
    columns.department(),
    columns.role(),
    columns.level(),
    columns.city(),
    columns.salary(),
  ];

  @override
  void didCreateData() {
    // A note under each lead and principal: their bio, long enough to
    // wrap.
    for (final e in data.items) {
      if (e.level.index >= Level.lead.index) {
        _notes[e.id] = 'Note on ${e.name}: ${e.bio}';
        _under[e.id] = data.keyOf(e);
      }
    }
  }

  @override
  void dispose() {
    _log.dispose();
    super.dispose();
  }

  /// The notes shown under [e], in id order.
  Iterable<Object> _notesUnder(Employee e) {
    final key = data.keyOf(e);
    return [
      for (final MapEntry(key: id, value: under) in _under.entries)
        if (under == key) id,
    ];
  }

  /// The note row [row] shows: its text across [_noteSpan] columns (a
  /// widget that wraps, so the row grows to it), its grip in the drag
  /// handle column, "Note" in the name column.
  Widget _noteRow(BuildContext context, ExtraRow<Employee> row) {
    final id = row.value! as int;
    final colors = MzTableTokens.of(context).colors;
    return MzTableRow.cells(
      plan: MzSliverTable.planOf(context),
      autoHeight: _autoHeight,
      columnSpan: _span
          ? (column) => column.id == _noteColumn ? _noteSpan : 1
          : null,
      cellText: (column) => switch (column.id) {
        'name' => 'Note',
        _noteColumn || MzRowReordering.handleColumnId => null,
        _ => '',
      },
      cellBuilder: (context, column) => switch (column.id) {
        MzRowReordering.handleColumnId => MzRowDragHandle(
          child: Center(
            child: Icon(
              Icons.drag_indicator,
              size: 16,
              color: colors.onSurface.withValues(alpha: 0.6),
            ),
          ),
        ),
        _noteColumn => Align(
          alignment: AlignmentDirectional.centerStart,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Text(
              _notes[id]!,
              style: Theme.of(context).textTheme.bodySmall,
              maxLines: _autoHeight ? null : 1,
              overflow: _autoHeight ? null : TextOverflow.ellipsis,
            ),
          ),
        ),
        _ => null,
      },
      decoration: MzRowDecoration(color: colors.surfaceVariant),
    );
  }

  /// The table's rows: the data's, with each note under its employee.
  MzTableDelegate get _rows => data.rowsWith(
    ExtraRows<Employee>(
      afterItem: _notesUnder,
      builder: _noteRow,
      version: (_version, _autoHeight, _span),
    ),
  );

  /// `MzRowReordering.onReorder`: a note dropped among the rows shows
  /// under the employee row above it (the one above that note when it
  /// lands under another note); a note dropped first goes under the first
  /// employee.
  void _onReorder(MzRowReorderEvent event) {
    _log.add('onReorder $event');
    if (event is! MzRowReorderEnd || event.cancelled) return;
    final move = event.move;
    if (move == null) return;
    final ids = [
      for (final key in move.keys)
        if (key case ('extra', final int id)) id,
    ];
    if (ids.isEmpty) return;
    final before = move.before;
    final under = switch (before?.key) {
      null => data.keyOf(data.shown.first),
      ('extra', final int other) => _under[other],
      final key => '$key',
    };
    if (under == null) return;
    setState(() {
      for (final id in ids) {
        _under[id] = under;
      }
      _version++;
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _buildPage(context),
  );

  Widget _buildPage(BuildContext context) => GalleryPage(
    title: 'App rows',
    description:
        "Rows of the app's own among the table's rows: under each lead "
        'and principal the page adds a note (a custom row, '
        'MzTableRowKind.custom, that the delegate builds as '
        "MzTableRow.cells in the table's columns, MzSliverTable.planOf). "
        'With autoHeight the note row grows to its content: its text '
        'wraps over the columns it spans (columnSpan) and the row is as '
        "tall as it needs. The table's handles work over it as over the "
        'data rows: drag a column edge in a note and it resizes (the '
        'note wraps again), drag a header and the note shows the column '
        'at its drop place, drag a note by its grip and it moves under '
        'another employee (the page keeps where each note shows).',
    table: MzTable(
      delegate: _rows,
      columns: data.columns,
      columnHiding: columnHiding,
      pinning: tablePinning,
      controller: controller,
      columnResizing: columnResizing,
      columnReordering: columnReordering(),
      rowReordering: _moveNotes
          ? MzRowReordering(
              pickup: MzRowPickup.handle,
              canDrag: (index, kind) => kind == MzTableRowKind.custom,
              onReorder: _onReorder,
            )
          : null,
    ),
    below: EventLogView(log: _log, height: 90),
    controls: [
      ControlSection(
        title: 'Note rows',
        children: [
          SwitchControl(
            label: 'Rows fit their content',
            help: 'MzTableRow.cells(autoHeight: true)',
            value: _autoHeight,
            onChanged: (v) => setState(() => _autoHeight = v),
          ),
          SwitchControl(
            label: 'Note spans $_noteSpan columns',
            help: 'MzTableRow.cells(columnSpan: …)',
            value: _span,
            onChanged: (v) => setState(() => _span = v),
          ),
          SwitchControl(
            label: 'Move notes by their grip',
            help:
                'MzRowReordering(pickup: MzRowPickup.handle, canDrag: '
                'custom rows) + MzRowDragHandle in the note',
            value: _moveNotes,
            onChanged: (v) => setState(() => _moveNotes = v),
          ),
        ],
      ),
    ],
  );
}
