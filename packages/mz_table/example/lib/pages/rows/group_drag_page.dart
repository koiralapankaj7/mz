import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/index_table_data.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/event_log.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// One work line of the page: a task booked under a phase.
class _Line {
  _Line(this.id, this.name, this.phase, this.hours);

  final String id;
  final String name;
  String phase;
  final double hours;
}

/// How the dragged rows look while they follow the pointer.
enum _Feedback { row, chip }

/// What marks the drop place.
enum _Indicator { shift, line, highlight }

/// How each phase is decorated ([MzTableGrouping.decoration]).
enum _PhaseLook { plain, card, rail }

/// Drag and drop with group rows: moving lines between groups, several
/// lines at once, whole groups, custom rows as neighbours, a drag
/// feedback chip, drop indicators, a group highlight and a drop veto.
///
/// The lines are an [IndexTableData] grouped by phase in the user's
/// order (`IndexTableData.setGroupOrder`, empty phases shown): the table
/// reports each drop as an [MzRowMove] and the data applies it
/// (`IndexTableData.onRowReorder`: a new phase for lines that change group
/// through the phase column's write, a new place in the list, a phase
/// moved among the phases).
class GroupDragPage extends StatefulWidget {
  const GroupDragPage({super.key});

  @override
  State<GroupDragPage> createState() => _GroupDragPageState();
}

class _GroupDragPageState extends State<GroupDragPage> {
  late final List<MzColumnNode> _columns = [
    // The grouped column: hidden, its write moves a line to a phase.
    _column(
      const MzColumn(id: 'phase', title: 'Phase', hidden: true),
      text: (l) => l.phase,
      write: (l, phase) => l..phase = phase! as String,
    ),
    _column(
      const MzColumn(
        id: 'name',
        title: 'Task',
        width: MzColumnWidth.fixed(220),
      ),
      text: (l) => l.name,
    ),
    _column(
      const MzColumn(id: 'id', title: 'Line', width: MzColumnWidth.fixed(80)),
      text: (l) => l.id,
    ),
    _column(
      const MzColumn(
        id: 'hours',
        title: 'Hours',
        width: MzColumnWidth.fixed(100),
        aggregate: MzAggregate.sum,
      ),
      value: (l) => l.hours,
    ),
  ];

  /// [column] with its reads per line ([withItemReads]).
  MzColumn _column(
    MzColumn column, {
    String Function(_Line l)? text,
    Object? Function(_Line l)? value,
    _Line Function(_Line l, Object? value)? write,
  }) => withItemReads<_Line>(
    // Late: the data's own columns are made as it is.
    (row) => _data.itemAt(row),
    column,
    text: text,
    value: value,
    write: write,
  );

  final _log = EventLog();
  late final IndexTableData<_Line> _data = IndexTableData<_Line>(
    keyOf: (l) => l.id,
    columns: _columns,
    groupBy: const ['phase'],
    items: [
      for (var i = 0; i < 14; i++)
        _Line(
          'L${i + 1}',
          const [
            'Site survey',
            'Drawings',
            'Permits',
            'Foundations',
            'Framing',
            'Electrical',
            'Plumbing',
            'Inspection',
            'Punch list',
            'Handover',
            'Budget check',
            'Change order',
            'Supplier call',
            'Archive',
          ][i],
          const ['Design', 'Build', 'Review', 'Closed'][i < 3
              ? 0
              : i < 8
              ? 1
              : i < 11
              ? 2
              : 3],
          (i * 7 % 12) + 1.5,
        ),
    ],
  )..setGroupOrder('phase', const ['Design', 'Build', 'Review', 'Closed']);

  bool _pinned = false;
  _PhaseLook _look = _PhaseLook.card;
  bool _followDrag = true;
  bool _dragGroups = true;
  bool _lockClosed = true;
  bool _groupHighlight = true;
  MzSectionDropArea _highlightArea = MzSectionDropArea.section;
  bool _ontoGroups = true;
  _Feedback _feedback = _Feedback.chip;
  _Indicator _indicator = _Indicator.shift;

  @override
  void dispose() {
    _data.dispose();
    _log.dispose();
    super.dispose();
  }

  /// The data's rows: per phase a group row and its lines, and a custom
  /// "no lines" row (the phase's name) under a phase that has none
  /// ([ExtraRows.underGroup]).
  MzTableDelegate _delegate() => _data.rowsWith(
    ExtraRows<_Line>(
      underGroup: (group) => [
        if (group.count == 0 && !group.collapsed) ('empty', group.key),
      ],
      builder: (context, row) => _EmptyPhase(phase: '${row.group?.value}'),
    ),
  );

  /// The selected lines that drag with [index]'s (`MzRowReordering.dragItems`),
  /// or just it when it is not selected.
  List<int> _dragItems(int index, MzTableDelegate rows) {
    final selected = _data.selected;
    if (!rows.rowKindAt(index).isRow ||
        !selected.contains(rows.rowKey(index) ?? index)) {
      return [index];
    }
    if (selected.all) {
      return [
        for (var i = 0; i < rows.rowCount; i++)
          if (rows.rowKindAt(i).isRow && selected.contains(rows.rowKey(i) ?? i))
            i,
      ];
    }
    return [for (final key in selected.keys) ?rows.indexOfRowKey(key)]..sort();
  }

  /// `MzRowReordering.onReorder`: a drop's end is applied by the data.
  void _onReorder(MzRowReorderEvent event) {
    if (event case MzRowReorderEnd(cancelled: false, :final move?)) {
      _log.add('$move');
    }
    _data.onRowReorder(event);
  }

  /// The page's veto: nothing moves into "Closed" while it is locked.
  bool _canDrop(MzRowMove move) =>
      !(_lockClosed && move.toGroupKey == 'Closed' && move.changesGroup);

  /// A card or a rail around each phase; with [_followDrag] it moves with
  /// the rows the drag displaces.
  MzGroupDecoration? _groupDecoration(MzTableGroup group) {
    final colors = Theme.of(context).colorScheme;
    return switch (_look) {
      _PhaseLook.plain => null,
      _PhaseLook.card => MzGroupDecoration.card(
        color: colors.surfaceContainerLow,
        side: BorderSide(color: colors.outlineVariant),
        followsDrag: _followDrag,
      ),
      _PhaseLook.rail => MzGroupDecoration.rail(
        color: colors.primary,
        width: 4,
        rowInset: const EdgeInsetsDirectional.only(start: 4),
        followsDrag: _followDrag,
      ),
    };
  }

  Widget _chip(BuildContext context, MzRowDragDetails drag) {
    final colors = Theme.of(context).colorScheme;
    final count = drag.indexes.length;
    final what = drag.group != null
        ? 'Move phase ${drag.group!.value} ($count lines)'
        : count == 1
        ? 'Move ${_data.itemAt(drag.indexes.single)?.name}'
        : 'Move $count lines here';
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Padding(
        padding: const EdgeInsetsDirectional.only(start: 48),
        child: Material(
          elevation: 6,
          color: colors.primaryContainer,
          shape: const StadiumBorder(),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.drag_indicator, size: 16, color: colors.primary),
                const SizedBox(width: 6),
                Text(what, style: TextStyle(color: colors.onPrimaryContainer)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _data,
    builder: (context, _) => _page(context),
  );

  Widget _page(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final rows = _delegate();
    return GalleryPage(
      title: 'Drag & drop with groups',
      description:
          'MzRowReordering.onReorder reports every drop; its end '
          '(MzRowReorderEnd.move) is an MzRowMove: the '
          'moved lines, the phases they come from, the phase they land in, '
          'the rows around the drop and whether they were dropped onto a '
          "group row. The data applies it (TableData.onRowReorder: a line's "
          "phase changes through the phase column's write when it lands in "
          'another group). Select several lines with the '
          'checkboxes and drag one of them to move them all '
          '(MzRowReordering.dragItems); drag a phase row to move the whole '
          'phase. Empty phases show a custom row you '
          'can drop next to. With "Lock Closed", canDrop refuses moves into '
          'Closed. Each phase sits in a card (MzGroupDecoration.card) that '
          'follows the rows while the drag moves them aside '
          '(MzGroupDecoration.followsDrag); turn that off for the cheaper '
          'drag whose card stays where the rows rest.',
      table: MzTable(
        key: const ValueKey('group-drag-table'),
        delegate: rows,
        columns: _data.columns,
        selection: _data.rowSelection(checkboxColumn: const MzCheckboxColumn()),
        grouping: _data.grouping(pinned: _pinned, decoration: _groupDecoration),
        rowReordering: MzRowReordering(
          onReorder: _onReorder,
          canDrop: _canDrop,
          canDrag: (index, kind) => kind.isRow || (kind.isGroup && _dragGroups),
          dragItems: (index) => _dragItems(index, rows),
          dropOntoGroups: _ontoGroups,
          feedbackBuilder: _feedback == _Feedback.chip ? _chip : null,
          displaceRows: _indicator == _Indicator.shift,
          dropIndicator: switch (_indicator) {
            _Indicator.shift => null,
            _Indicator.line => MzLineDropIndicator(color: primary),
            _Indicator.highlight => MzHighlightDropIndicator(
              color: primary.withValues(alpha: 0.18),
            ),
          },
          groupDropIndicator: _groupHighlight
              ? MzSectionDropIndicator(
                  color: primary.withValues(alpha: 0.06),
                  borderColor: primary,
                  area: _highlightArea,
                )
              : null,
        ),
      ),
      below: EventLogView(log: _log, height: 90),
      controls: [
        ControlSection(
          title: 'What moves',
          children: [
            SwitchControl(
              label: 'Phase rows drag their phase',
              help: 'MzRowReordering.canDrag',
              value: _dragGroups,
              onChanged: (v) => setState(() => _dragGroups = v),
            ),
            SwitchControl(
              label: 'Drop onto a phase row',
              help: 'MzRowReordering.dropOntoGroups',
              value: _ontoGroups,
              onChanged: (v) => setState(() => _ontoGroups = v),
            ),
            SwitchControl(
              label: 'Lock Closed',
              help: 'MzRowReordering.canDrop',
              value: _lockClosed,
              onChanged: (v) => setState(() => _lockClosed = v),
            ),
            SwitchControl(
              label: 'Scrolled-past phase rows',
              help: 'MzTableGrouping.pinned',
              value: _pinned,
              onChanged: (v) => setState(() => _pinned = v),
            ),
          ],
        ),
        ControlSection(
          title: 'Look',
          children: [
            ChoiceControl<_Feedback>(
              label: 'Drag feedback',
              help: 'MzRowReordering.feedbackBuilder',
              value: _feedback,
              options: const {
                _Feedback.row: 'The row (count badge)',
                _Feedback.chip: '"Move 5 lines here" chip',
              },
              onChanged: (v) => setState(() => _feedback = v),
            ),
            ChoiceControl<_Indicator>(
              label: 'Drop place',
              help: 'displaceRows / dropIndicator',
              value: _indicator,
              options: const {
                _Indicator.shift: 'Rows move aside',
                _Indicator.line: 'Line (MzLineDropIndicator)',
                _Indicator.highlight: 'Highlight',
              },
              onChanged: (v) => setState(() => _indicator = v),
            ),
            SwitchControl(
              label: 'Highlight the target phase',
              help: 'MzRowReordering.groupDropIndicator',
              value: _groupHighlight,
              onChanged: (v) => setState(() => _groupHighlight = v),
            ),
            ChoiceControl<MzSectionDropArea>(
              label: 'Highlight covers',
              help: 'MzSectionDropIndicator.area',
              value: _highlightArea,
              options: const {
                MzSectionDropArea.section: 'The whole phase',
                MzSectionDropArea.decoration: 'Only the decorated part',
              },
              onChanged: (v) => setState(() => _highlightArea = v),
            ),
            ChoiceControl<_PhaseLook>(
              label: 'Phase decoration',
              help: 'MzTableGrouping.decoration',
              value: _look,
              options: const {
                _PhaseLook.plain: 'Plain',
                _PhaseLook.card: 'Card',
                _PhaseLook.rail: 'Rail',
              },
              onChanged: (v) => setState(() => _look = v),
            ),
            SwitchControl(
              label: 'Decoration follows the drag',
              help: 'MzGroupDecoration.followsDrag',
              value: _followDrag,
              onChanged: _look == _PhaseLook.plain
                  ? null
                  : (v) => setState(() => _followDrag = v),
            ),
          ],
        ),
      ],
    );
  }
}

/// The custom row of a phase without lines: a drop zone hint.
class _EmptyPhase extends StatelessWidget {
  const _EmptyPhase({required this.phase});

  final String phase;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 48, end: 8),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Text(
          'No lines in $phase: drop lines here',
          style: TextStyle(
            color: colors.onSurfaceVariant,
            fontStyle: FontStyle.italic,
          ),
        ),
      ),
    );
  }
}
