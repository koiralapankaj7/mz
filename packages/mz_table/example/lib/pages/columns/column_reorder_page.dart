import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/data/index_table_data.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/event_log.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// What `MzColumnLayout.onWillReorder` does with a header drag.
enum _ReorderRequest {
  off('Apply the End (event.applyTo)'),
  apply('Log, then apply the End'),
  veto('Log and ignore the End (it snaps back)');

  const _ReorderRequest(this.label);

  final String label;
}

/// Drop indicator presets offered in the gallery controls.
enum _IndicatorPreset {
  defaultStyle('Default'),
  accentLine('Bold line (4 px)'),
  highlight('Column highlight');

  const _IndicatorPreset(this.label);

  final String label;
}

/// Dragging headers under each reorder rule, and the page's own order and
/// visibility changes.
class ColumnReorderPage extends StatefulWidget {
  const ColumnReorderPage({super.key});

  @override
  State<ColumnReorderPage> createState() => _ColumnReorderPageState();
}

class _ColumnReorderPageState extends State<ColumnReorderPage>
    with EmployeeTableData {
  final _log = EventLog();
  _ReorderRequest _request = _ReorderRequest.off;

  /// Null: no MzColumnReordering (dragging off).
  MzColumnReorderBehavior? _behavior = MzColumnReorderBehavior.sameSection;
  MzDragSourceMode _sourceMode = MzDragSourceMode.ghost;
  bool _displaceColumns = true;
  _IndicatorPreset _indicator = _IndicatorPreset.defaultStyle;
  bool _customFeedback = false;
  bool _animate = true;
  Object _moving = 'salary';

  /// Every leaf column, in declaration order.
  List<MzColumn> get _all => mzLeaves(data.columns);

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => [
    columns.column(
      MzColumn(
        id: 'id',
        title: 'ID (locked)',
        width: columns.width('id', 96, min: 48),
        numeric: true,
        actions: const {
          MzColumnAction.resize,
          MzColumnAction.pin,
          MzColumnAction.hide,
          MzColumnAction.select,
          MzColumnAction.menu,
        },
      ),
      value: (e) => e.id,
      text: (e) => '${e.id}',
    ),
    columns.name(pin: MzColumnPin.leading),
    columns.department(),
    columns.level(),
    columns.city(),
    MzColumnGroup(
      id: 'pay',
      label: 'Pay',
      children: [columns.salary(), columns.bonus()],
    ),
    columns.rating(),
    columns.active(),
  ];

  // Each phase of a move: a drag's Start, Update per place and End; a
  // key's or the panel's End only. The page applies the End, or ignores
  // it and the column goes back.
  void _onReorder(MzColumnReorderEvent event) {
    _log.add('onReorder $event');
    if (event is! MzColumnReorderEnd) return;
    switch (_request) {
      case _ReorderRequest.off:
        data.onColumnReorder(event);
      case _ReorderRequest.apply:
        _log.add('applied: ${event.columnId}');
        data.onColumnReorder(event);
      case _ReorderRequest.veto:
        _log.add('ignored: ${event.columnId} snaps back');
    }
  }

  @override
  void dispose() {
    _log.dispose();
    super.dispose();
  }

  void _setRequest(_ReorderRequest request) =>
      setState(() => _request = request);

  void _move(int Function(int index) to) {
    final ids = [for (final c in _all) c.id];
    final from = ids.indexOf(_moving);
    final at = to(from).clamp(0, ids.length - 1);
    final column = _all[from];
    if (at == from || !column.actions.contains(MzColumnAction.reorder)) {
      _log.add('move $_moving: did not move');
      return;
    }
    data.setColumnOrder(
      ids
        ..removeAt(from)
        ..insert(at, _moving),
    );
  }

  void _sortBy(int Function(MzColumn a, MzColumn b) by) => data.setColumnOrder([
    for (final c in [..._all]..sort(by)) c.id,
  ]);

  String _orderText() {
    final hidden = [
      for (final c in _all)
        if (c.hidden) c.id,
    ];
    return 'columns:\n'
        '  ${[for (final c in _all) c.id].join(', ')}\n'
        'hidden: ${hidden.isEmpty ? '-' : hidden.join(', ')}\n'
        'behavior: ${_behavior?.name ?? 'none'}';
  }

  static String _label(MzColumn column) => column.title ?? '${column.id}';

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _page(context),
  );

  Widget _page(BuildContext context) {
    return GalleryPage(
      title: 'Column reorder & visibility',
      description:
          'Drag a header sideways (a mouse at once, a finger after a '
          'hold) to move its column (MzTable.columnReordering: an '
          'MzColumnReordering). '
          'Its MzColumnReorderBehavior decides which moves are '
          'allowed: sameSection keeps pinned Name apart from the body, '
          'sameGroup keeps Salary and Bonus inside the Pay band, all lets '
          'anything move (taking the target pin), none passes no '
          'MzColumnReordering and turns dragging off. '
          'ID has no MzColumnAction.reorder and never moves. The page '
          'keeps the columns: it applies the End of a move, or ignores it '
          'and the column goes back. The panel hides and shows columns and '
          "reorders them in code; the read-out is the page's columns.",
      table: MzTable(
        delegate: data.rows,
        columns: data.columns,
        columnHiding: columnHiding,
        pinning: tablePinning,
        controller: controller,
        sorting: data.sorting,
        columnMenu: const MzColumnMenu(columnChooser: true),
        columnReordering: switch (_behavior) {
          null => null,
          final behavior => MzColumnReordering(
            behavior: behavior,
            sourceMode: _sourceMode,
            displaceColumns: _displaceColumns,
            dropIndicator: switch (_indicator) {
              _IndicatorPreset.defaultStyle => null,
              _IndicatorPreset.accentLine => MzLineDropIndicator(
                color: MzTableTokens.of(context).colors.primary,
                thickness: 4,
              ),
              _IndicatorPreset.highlight => MzHighlightDropIndicator(
                color: MzTableTokens.of(context).colors.primary
                    .withValues(alpha: 0.16),
              ),
            },
            feedbackBuilder: _customFeedback
                ? (context, details) {
                    final colors = MzTableTokens.of(context).colors;
                    return Container(
                      width: details.size.width,
                      height: details.size.height,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: BoxDecoration(
                        color: colors.primary,
                        borderRadius: BorderRadius.circular(20),
                        boxShadow: [
                          BoxShadow(
                            color: colors.shadow,
                            blurRadius: 12,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.drag_indicator,
                            size: 16,
                            color: colors.onPrimary,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              details.column.label,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: colors.onPrimary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  }
                : null,
            animationStyle: _animate ? null : AnimationStyle.noAnimation,
            onReorder: _onReorder,
          ),
        },
      ),
      below: EventLogView(log: _log, height: 90),
      controls: [
        ControlSection(
          title: 'Dragging headers',
          children: [
            ChoiceControl<MzColumnReorderBehavior?>(
              label: 'Reorder behavior',
              help: 'MzTable.columnReordering',
              value: _behavior,
              options: {
                for (final b in MzColumnReorderBehavior.values) b: b.name,
                null: 'none',
              },
              onChanged: (v) => setState(() => _behavior = v),
            ),
            ChoiceControl<_ReorderRequest>(
              label: 'Reorder request',
              help: 'MzColumnReordering.onReorder',
              value: _request,
              options: {for (final r in _ReorderRequest.values) r: r.label},
              onChanged: _setRequest,
            ),
            ChoiceControl<MzDragSourceMode>(
              label: 'Dragged column style',
              help: 'MzColumnReordering.sourceMode',
              value: _sourceMode,
              options: const {
                MzDragSourceMode.ghost: 'Ghost (translucent slot)',
                MzDragSourceMode.hidden: 'Hidden (blank gap)',
                MzDragSourceMode.original: 'Original (in place)',
              },
              onChanged: (v) => setState(() => _sourceMode = v),
            ),
            SwitchControl(
              label: 'Live slide neighbors',
              help: 'MzColumnReordering.displaceColumns',
              value: _displaceColumns,
              onChanged: (v) => setState(() => _displaceColumns = v),
            ),
            ChoiceControl<_IndicatorPreset>(
              label: 'Drop indicator',
              help: 'MzColumnReordering.dropIndicator',
              value: _indicator,
              options: {for (final p in _IndicatorPreset.values) p: p.label},
              onChanged: (v) => setState(() => _indicator = v),
            ),
            SwitchControl(
              label: 'Custom drag preview',
              help: 'MzColumnReordering.feedbackBuilder',
              value: _customFeedback,
              onChanged: (v) => setState(() => _customFeedback = v),
            ),
            SwitchControl(
              label: 'Animate slide',
              help: 'MzColumnReordering.animationStyle',
              value: _animate,
              onChanged: (v) => setState(() => _animate = v),
            ),
          ],
        ),
        ControlSection(
          title: 'Order in code',
          children: [
            ChoiceControl<Object>(
              label: 'Column to move',
              value: _moving,
              options: {for (final c in _all) c.id: _label(c)},
              onChanged: (v) => setState(() => _moving = v),
            ),
            ActionsControl(
              actions: {
                'First': () => _move((i) => 0),
                'Left': () => _move((i) => i - 1),
                'Right': () => _move((i) => i + 1),
                'Last': () => _move((i) => _all.length - 1),
              },
            ),
            ActionsControl(
              actions: {
                'Sort A-Z': () =>
                    _sortBy((a, b) => _label(a).compareTo(_label(b))),
                'Z-A': () => _sortBy((a, b) => _label(b).compareTo(_label(a))),
                'Pay first': () =>
                    data.setColumnOrder(const ['salary', 'bonus', 'rating']),
                'Reset order': () => data.setColumnOrder([
                  for (final c in mzLeaves(buildColumns(columns))) c.id,
                ]),
              },
            ),
            const HintControl(
              'A move in code ignores the reorder behavior but never moves '
              'ID (no MzColumnAction.reorder); a sort or a set order does '
              'move it.',
            ),
            ReadoutControl(listenable: data, text: _orderText),
          ],
        ),
        ControlSection(
          title: 'Visibility',
          children: [
            Column(
              children: [
                for (final column in _all)
                  CheckboxListTile(
                    key: ValueKey('visible-${column.id}'),
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(_label(column)),
                    value: !column.hidden,
                    onChanged: (v) =>
                        data.setColumnsVisible([column.id], visible: v ?? true),
                  ),
              ],
            ),
            ActionsControl(
              actions: {
                'Show all': () => data.setColumnsVisible([
                  for (final c in _all) c.id,
                ], visible: true),
                'Hide pay': () => data.setColumnsVisible(const [
                  'salary',
                  'bonus',
                ], visible: false),
              },
            ),
            const HintControl(
              'MzColumn.hidden, applied by MzColumnVisibilityChange.applyTo',
            ),
            ActionsControl(actions: {'Clear log': _log.clear}),
          ],
        ),
      ],
    );
  }
}
