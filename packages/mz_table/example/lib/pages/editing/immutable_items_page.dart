import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/index_table_data.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/event_log.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// Editing rows the table never writes: immutable records, replaced by
/// copies when `MzTableEditing.onEdit` reports a value.
class ImmutableItemsPage extends StatefulWidget {
  const ImmutableItemsPage({super.key});

  @override
  State<ImmutableItemsPage> createState() => _ImmutableItemsPageState();
}

/// A timesheet line: immutable, so an edit is a new line.
@immutable
class _Line {
  const _Line(this.id, this.task, this.hours, this.rate);

  final int id;
  final String task;
  final int hours;
  final double rate;

  double get amount => hours * rate;

  /// This line with the edited column's [value].
  _Line copyWith(Object columnId, Object? value) => _Line(
    id,
    columnId == 'task' ? '${value ?? ''}' : task,
    columnId == 'hours' ? value! as int : hours,
    columnId == 'rate' ? value! as double : rate,
  );
}

const _sample = [
  _Line(1, 'Site survey', 6, 85),
  _Line(2, 'Drawings', 12, 95),
  _Line(3, 'Permits', 3, 70),
  _Line(4, 'Foundations', 24, 110),
  _Line(5, 'Framing', 32, 105),
];

Widget _textEditor(
  BuildContext context,
  MzTableVicinity cell,
  MzEditDraft draft,
) => MzCellTextEditor(cell: cell, draft: draft);

class _ImmutableItemsPageState extends State<ImmutableItemsPage> {
  final _log = EventLog();

  /// The lines: an edit puts in the copy a column's write returns, and
  /// an undo step puts back the line it replaced.
  final _data = IndexTableData<_Line>(keyOf: (l) => '${l.id}', items: _sample);

  @override
  void initState() {
    super.initState();
    _data.columns = _columns();
  }

  List<MzColumnNode> _columns() => [
    _data.itemColumn(
      const MzColumn(id: 'id', title: '#', width: MzColumnWidth.fixed(56)),
      text: (l) => '${l.id}',
    ),
    _data.itemColumn(
      const MzColumn(
        id: 'task',
        title: 'Task',
        width: MzColumnWidth.fixed(180),
        editor: _textEditor,
      ),
      text: (l) => l.task,
      value: (l) => l.task,
      validate: (l, value) =>
          '${value ?? ''}'.trim().isEmpty ? 'A task needs a name' : null,
      write: (l, value) => l.copyWith('task', value),
    ),
    _data.itemColumn(
      MzColumn(
        id: 'hours',
        title: 'Hours',
        width: const MzColumnWidth.fixed(90),
        numeric: true,
        parse: (text) =>
            int.tryParse(text.trim()) ??
            (throw const FormatException('Whole hours')),
        editor: _textEditor,
      ),
      text: (l) => '${l.hours}',
      value: (l) => l.hours,
      validate: (l, value) => value is int && value >= 0 && value <= 80
          ? null
          : 'Hours are 0 to 80',
      write: (l, value) => l.copyWith('hours', value),
    ),
    _data.itemColumn(
      MzColumn(
        id: 'rate',
        title: 'Rate',
        width: const MzColumnWidth.fixed(90),
        numeric: true,
        parse: (text) =>
            double.tryParse(text.trim()) ??
            (throw const FormatException('A number')),
        editor: _textEditor,
      ),
      text: (l) => l.rate.toStringAsFixed(2),
      value: (l) => l.rate,
      write: (l, value) => l.copyWith('rate', value),
    ),
    _data.itemColumn(
      const MzColumn(
        id: 'amount',
        title: 'Amount (derived)',
        width: MzColumnWidth.fixed(140),
        numeric: true,
      ),
      text: (l) => l.amount.toStringAsFixed(2),
    ),
  ];

  @override
  void dispose() {
    _data.dispose();
    _log.dispose();
    super.dispose();
  }

  /// `MzTableEditing.onEdit`: the data puts in a copy with the accepted
  /// value; the old line stays as it was.
  void _logEdit(MzCellEditEvent event) {
    if (event case MzCellEditEnd(
      cancelled: false,
      :final rowKey,
      :final columnId,
      :final value,
    )) {
      _log.add(
        'MzCellEditEnd $rowKey / $columnId = $value '
        '(new line; old one unchanged)',
      );
    }
  }

  /// `MzTableClipboard.onPaste`: each pasted text is parsed and checked as
  /// an edit is, and the lines that take values are copies, all in one
  /// step. A refused text leaves its cell as it was.
  void _paste(BuildContext context, MzCellPaste event) {
    _data.paste(context)(event);
    _log.add(
      'onPaste ${event.row} / ${event.column}: ${event.values.length} '
      'lines, ${_data.refusedCount} cells refused (one step)',
    );
  }

  double get _total => _data.items.fold(0, (total, l) => total + l.amount);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _data,
    builder: (context, _) => _buildPage(context),
  );

  Widget _buildPage(BuildContext context) => GalleryPage(
    title: 'Immutable items',
    description:
        'The table never writes a row: MzTableEditing.onEdit reports '
        'each accepted value (after MzColumn.parse and validate) with its '
        'row key and column, and the app makes the new data. Here the '
        'lines are immutable records: each MzColumn.write returns a copy '
        '(copyWith) that replaces the line, and the derived Amount '
        'follows. Undo puts the replaced line back: Ctrl/Cmd+Z '
        '(MzTableEditing.onUndo) gives the previous one back. Click a cell '
        'twice (or type) to edit; paste a block (MzTableClipboard.onPaste): '
        'new lines, one step.',
    table: MzTable(
      delegate: _data.rows,
      columns: _data.columns,
      navigation: const MzTableNavigation.cells(),
      selection: const MzTableSelection.cells(),
      clipboard: MzTableClipboard(onPaste: (e) => _paste(context, e)),
      editing: _data.editing(log: _logEdit),
    ),
    below: EventLogView(log: _log, height: 90),
    controls: [
      ControlSection(
        title: 'History',
        children: [
          ActionsControl(
            actions: {
              'Undo': _data.canUndo ? _data.undo : null,
              'Redo': _data.canRedo ? _data.redo : null,
              'Reset': () => _data.items = _sample,
            },
          ),
          ReadoutControl(
            listenable: _data,
            text: () {
              final (undoCount, redoCount) = (
                _data.edits.undoCount,
                _data.edits.redoCount,
              );
              return [
                'undo steps: $undoCount  redo steps: $redoCount',
                'total: ${_total.toStringAsFixed(2)}',
              ].join('\n');
            },
          ),
        ],
      ),
    ],
  );
}
