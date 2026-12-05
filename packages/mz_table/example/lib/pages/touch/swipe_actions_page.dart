import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/event_log.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// Touch swipe actions on rows: [MzTable.rowSwiping].
class SwipeActionsPage extends StatefulWidget {
  const SwipeActionsPage({super.key});

  @override
  State<SwipeActionsPage> createState() => _SwipeActionsPageState();
}

/// The column sets offered; only sets that fit the width swipe.
enum _ColumnSet {
  narrow('Narrow: 3 columns (fits a phone)'),
  compact('Compact: 9 columns (fits a desktop)'),
  all('All 17 columns (scrolls: swipe off)');

  const _ColumnSet(this.label);

  final String label;
}

/// A token colour role for the swipe theme.
enum _Fill {
  primary('tokens.primary'),
  success('tokens.success'),
  warning('tokens.warning'),
  error('tokens.error');

  const _Fill(this.label);

  final String label;

  Color of(MzTableColors colors) => switch (this) {
    _Fill.primary => colors.primary,
    _Fill.success => colors.success,
    _Fill.warning => colors.warning,
    _Fill.error => colors.error,
  };
}

class _SwipeActionsPageState extends State<SwipeActionsPage>
    with EmployeeTableData {
  final _log = EventLog();
  final Set<int> _flagged = {};
  final Set<int> _archived = {};

  /// The deleted rows, last last, with their places, for Undo.
  _ColumnSet _columnSet = _ColumnSet.narrow;
  bool _start = true;
  bool _end = true;
  bool _onlyActive = false;
  bool _customTheme = false;
  bool _roundedStrip = false;
  _Fill _fill = _Fill.primary;
  _Fill _destructive = _Fill.error;
  double _actionWidth = MzSwipeActionThemeData.defaultActionWidth;

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) =>
      switch (_columnSet) {
        // Sized to <= 320 px total so touch swipe stays active on 360–390 px
        // phones (where the framed table viewport is ~326–356 px).
        _ColumnSet.narrow => [
          columns.name().copyWith(width: const MzColumnWidth.fixed(132)),
          columns.department().copyWith(width: const MzColumnWidth.fixed(116)),
          columns.active().copyWith(width: const MzColumnWidth.fixed(72)),
        ],
        _ColumnSet.compact => columns.compact(),
        _ColumnSet.all => columns.all(),
      };

  @override
  void dispose() {
    _log.dispose();
    super.dispose();
  }

  void _setColumnSet(_ColumnSet set) {
    setState(() {
      _columnSet = set;
      data.columns = buildColumns(columns);
    });
  }

  void _toggle(Set<int> set, int index, String verb) {
    final e = data.itemAt(index);
    if (e == null) return;
    setState(() {
      set.contains(e.id) ? set.remove(e.id) : set.add(e.id);
      _rowStyle = _styleOf();
    });
    _log.add('$verb ${e.name} (#${e.id})');
  }

  /// Deletes the employee of row [index] as an undoable step of the
  /// data's edits.
  void _delete(int index) {
    final e = data.itemAt(index);
    if (e == null) return;
    data.edits.remove(data.keyOf(e));
    _log.add('Delete ${e.name} (#${e.id}): data.edits.remove');
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('Deleted ${e.name}'),
          action: SnackBarAction(label: 'Undo', onPressed: _undo),
        ),
      );
  }

  /// Puts the last deleted row back where it was.
  void _undo() {
    if (!data.canUndo) return;
    data.undo();
    _log.add('Undo delete');
  }

  /// Flagged rows are highlighted, archived rows disabled; a new builder
  /// for each change of the flags (the table rebuilds its rows for a new
  /// one).
  late MzRowStyleBuilder _rowStyle = _styleOf();

  MzRowStyleBuilder _styleOf() {
    final flaggedIds = {..._flagged};
    final archivedIds = {..._archived};
    return (index) {
      final id = data.itemAt(index)?.id;
      final flagged = flaggedIds.contains(id);
      final archived = archivedIds.contains(id);
      if (!flagged && !archived) return null;
      return MzRowStyle(highlighted: flagged, enabled: !archived);
    };
  }

  MzRowSwiping get _swipe => MzRowSwiping(
    start: [
      if (_start) ...[
        MzSwipeAction(
          label: 'Flag',
          icon: Icons.flag_outlined,
          onPressed: (i) => _toggle(_flagged, i, 'Flag'),
        ),
      ],
    ],
    end: [
      if (_end) ...[
        MzSwipeAction(
          label: 'Archive',
          icon: Icons.archive_outlined,
          onPressed: (i) => _toggle(_archived, i, 'Archive'),
        ),
        MzSwipeAction(
          label: 'Delete',
          icon: Icons.delete_outline,
          destructive: true,
          onPressed: _delete,
        ),
      ],
    ],
    canSwipe: _onlyActive ? _isActive : null,
  );

  bool _isActive(int index) => data.itemAt(index)?.active ?? false;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _buildPage(context),
  );

  Widget _buildPage(BuildContext context) {
    final tokens = MzTableTokens.of(context);
    final colors = tokens.colors;
    return GalleryPage(
      title: 'Swipe actions',
      description:
          'MzTable.rowSwiping = MzRowSwiping(start: [...], end: [...], '
          'canSwipe:) adds touch swipe actions: drag a row toward the end '
          'to reveal Flag (start side), toward the start to reveal Archive '
          'and Delete (end side; Delete is destructive, removes the row '
          'from the list of the page and offers Undo). Tapping the row or '
          'swiping another one closes it. Swiping needs a TOUCH pointer: '
          'in Chrome open DevTools → device toolbar (Ctrl/Cmd+Shift+M) and '
          'pick a phone, or run on a phone; mouse and trackpad drags never '
          'swipe. Rows only swipe while every column fits the table width '
          '(so the drag never fights horizontal scrolling): pick "All 17 '
          'columns" and swiping stops. The actions are also custom '
          'semantics actions of each row, so screen readers reach them '
          'even when rows cannot swipe. Colours come from '
          'MzTableThemeData.swipeActionTheme (tokens by default).',
      table: ListenableBuilder(
        listenable: data,
        builder: (context, _) => LayoutBuilder(
          builder: (context, box) {
            // The columns solved at this width, as the table plans them.
            final layout = MzColumnPlan(
              data.columns,
              pinning: tablePinning,
            ).solve(box.maxWidth);
            final needed =
                layout.leadingPinnedWidth +
                layout.bodyContentWidth +
                layout.trailingPinnedWidth;
            final fits = needed <= box.maxWidth + 0.5;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  color: fits
                      ? colors.success.withValues(alpha: 0.12)
                      : colors.warning.withValues(alpha: 0.16),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  child: Text(
                    fits
                        ? 'Columns fit (${needed.round()} of '
                              '${box.maxWidth.round()} px): touch drags swipe'
                        : 'Columns overflow (${needed.round()} of '
                              '${box.maxWidth.round()} px): drags scroll, '
                              'no swipe',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                Expanded(
                  // Merged, so the gallery's table theme (and its Material
                  // slots) stay.
                  child: MzTableTheme.merge(
                    data: MzTableThemeData(
                      swipeActionTheme: _customTheme
                          ? MzSwipeActionThemeData(
                              color: _fill.of(colors),
                              foregroundColor: colors.surface,
                              destructiveColor: _destructive.of(colors),
                              actionWidth: _actionWidth,
                              textStyle: tokens.typography.caption?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                            )
                          : null,
                    ),
                    // A strip with rounded ends.
                    child: MzTableSlots.merge(
                      swipeActionsBuilder: _roundedStrip
                          ? (context, details) => ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: SwipeStrip(details: details),
                            )
                          : null,
                      child: MzTable(
                        delegate: data.rows,
                        columns: data.columns,
                        columnHiding: columnHiding,
                        pinning: tablePinning,
                        controller: controller,
                        rowSwiping: _swipe,
                        style: MzTableStyle(row: _rowStyle),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
      below: EventLogView(log: _log),
      controls: [
        ControlSection(
          title: 'Actions (MzRowSwiping)',
          children: [
            SwitchControl(
              label: 'Start actions (Flag)',
              help: 'MzRowSwiping.start',
              value: _start,
              onChanged: (v) => setState(() => _start = v),
            ),
            SwitchControl(
              label: 'End actions (Archive, Delete)',
              help: 'MzRowSwiping.end; Delete has destructive: true',
              value: _end,
              onChanged: (v) => setState(() => _end = v),
            ),
            SwitchControl(
              label: 'Only active employees swipe',
              help: 'MzRowSwiping.canSwipe: (row) => active',
              value: _onlyActive,
              onChanged: (v) => setState(() => _onlyActive = v),
            ),
            const HintControl(
              'Flagged rows are highlighted, archived rows disabled: '
              'MzTableStyle.row returns MzRowStyle(highlighted:, enabled:).',
            ),
          ],
        ),
        ControlSection(
          title: 'Width (swipe only while columns fit)',
          children: [
            ChoiceControl<_ColumnSet>(
              label: 'Columns',
              help: 'MzTable.columns',
              value: _columnSet,
              options: {for (final c in _ColumnSet.values) c: c.label},
              onChanged: _setColumnSet,
            ),
          ],
        ),
        ControlSection(
          title: 'Look (swipeActionTheme)',
          children: [
            SwitchControl(
              label: 'Custom swipe theme',
              help: 'MzTableTheme(data: MzTableThemeData(swipeActionTheme:))',
              value: _customTheme,
              onChanged: (v) => setState(() => _customTheme = v),
            ),
            SwitchControl(
              label: 'Rounded strip',
              help:
                  'MzTableSlots.merge(swipeActionsBuilder:): ClipRRect '
                  'around a strip built from MzSwipeActionsDetails',
              value: _roundedStrip,
              onChanged: (v) => setState(() => _roundedStrip = v),
            ),
            ChoiceControl<_Fill>(
              label: 'color',
              help: 'MzSwipeActionThemeData.color',
              value: _fill,
              options: {for (final f in _Fill.values) f: f.label},
              onChanged: (v) => setState(() => _fill = v),
            ),
            ChoiceControl<_Fill>(
              label: 'destructiveColor',
              help: 'MzSwipeActionThemeData.destructiveColor',
              value: _destructive,
              options: {for (final f in _Fill.values) f: f.label},
              onChanged: (v) => setState(() => _destructive = v),
            ),
            SliderControl(
              label: 'actionWidth',
              value: _actionWidth,
              min: 56,
              max: 140,
              divisions: 21,
              format: (v) => '${v.round()} px',
              onChanged: (v) => setState(() => _actionWidth = v),
            ),
            const HintControl(
              'foregroundColor: tokens.surface, textStyle: '
              'tokens.typography.caption (bold) while the custom theme is '
              'on; otherwise primary / onPrimary / error from the tokens.',
            ),
          ],
        ),
        ControlSection(
          title: 'State',
          children: [
            ActionsControl(
              actions: {
                'Undo delete': _undo,
                'Clear flags': () => setState(() {
                  _flagged.clear();
                  _archived.clear();
                  _rowStyle = _styleOf();
                }),
              },
            ),
            ReadoutControl(
              listenable: _log,
              text: () =>
                  'flagged: ${_flagged.length}, archived: '
                  '${_archived.length}, rows: ${data.items.length}',
            ),
          ],
        ),
      ],
    );
  }
}

/// A swipe strip built from the table's [MzSwipeActionsDetails] (the
/// `MzTableSlots.swipeActionsBuilder` slot): one cell per action, in the
/// action's colours, else the swipe theme's, else the tokens', as the
/// table's own strip.
class SwipeStrip extends StatelessWidget {
  const SwipeStrip({required this.details, super.key});

  final MzSwipeActionsDetails details;

  @override
  Widget build(BuildContext context) {
    final colors = MzTableTokens.of(context).colors;
    final theme = details.theme;
    return Row(
      children: [
        for (final (i, action) in details.actions.indexed)
          Expanded(
            child: GestureDetector(
              onTap: () => details.perform(i),
              child: ColoredBox(
                color:
                    action.color ??
                    (action.destructive
                        ? theme?.destructiveColor ?? colors.error
                        : theme?.color ?? colors.primary),
                child: _label(
                  action,
                  action.foregroundColor ??
                      theme?.foregroundColor ??
                      colors.onPrimary,
                  theme?.textStyle,
                ),
              ),
            ),
          ),
      ],
    );
  }

  /// The action's icon and label, scaled down in a short row; its
  /// semantics are the row's custom actions.
  static Widget _label(MzSwipeAction action, Color color, TextStyle? style) =>
      ExcludeSemantics(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (action.icon case final icon?)
                Icon(icon, color: color, size: 20),
              Text(
                action.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: (style ?? const TextStyle()).copyWith(color: color),
              ),
            ],
          ),
        ),
      );
}
