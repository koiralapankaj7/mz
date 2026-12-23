import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/event_log.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// Disabled and highlighted rows, highlighted columns, zebra stripes and
/// the theme's row state decorations.
class RowStatesPage extends StatefulWidget {
  const RowStatesPage({super.key});

  @override
  State<RowStatesPage> createState() => _RowStatesPageState();
}

class _RowStatesPageState extends State<RowStatesPage> with EmployeeTableData {
  final _log = EventLog();
  final _highlightedColumns = ValueNotifier<Set<Object?>>({'salary'});
  int _builds = 0;

  bool _disableInactive = true;
  bool _highlightTopRated = true;
  bool _zebra = true;
  bool _styleOverride = false;
  BlendMode? _blendMode;

  static const _blendModes = <BlendMode?, String>{
    null: 'null (srcOver: covers what is below)',
    BlendMode.multiply: 'BlendMode.multiply',
    BlendMode.darken: 'BlendMode.darken',
    BlendMode.screen: 'BlendMode.screen',
    BlendMode.difference: 'BlendMode.difference',
  };

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => columns.compact();

  @override
  void dispose() {
    _log.dispose();
    _highlightedColumns.dispose();
    super.dispose();
  }

  void _toggleColumn(Object id, {required bool on}) {
    _highlightedColumns.value = {
      ..._highlightedColumns.value.where((c) => c != id),
      if (on) id,
    };
  }

  /// Each row's states: inactive employees disabled, 5-star ratings
  /// highlighted. A new builder for new switches (the table rebuilds its
  /// rows for a new one); null when both are off.
  MzRowStyleBuilder? _rowSpans() {
    final disable = _disableInactive;
    final highlight = _highlightTopRated;
    if (!disable && !highlight) return null;
    return (row) {
      final e = data.itemAt(row);
      if (e == null) return null;
      final disabled = disable && !e.active;
      final highlighted = highlight && e.rating == 5;
      if (!disabled && !highlighted) return null;
      return MzRowStyle(enabled: !disabled, highlighted: highlighted);
    };
  }

  /// A page-level style whose row state layers come from the tokens.
  MzTableThemeData _style(MzTableColors colors) => MzTableThemeData(
    stripeDecoration: _zebra
        ? MzRowDecoration(color: colors.surfaceVariant, blendMode: _blendMode)
        : null,
    rowDecoration: WidgetStateProperty.fromMap({
      WidgetState.hovered: MzRowDecoration(
        color: colors.primary.withValues(alpha: 0.14),
        blendMode: _blendMode,
      ),
      WidgetState.disabled: MzRowDecoration(
        color: colors.onSurface.withValues(alpha: 0.10),
        blendMode: _blendMode,
      ),
      MzTableState.highlighted: MzRowDecoration(
        color: colors.warning.withValues(alpha: 0.22),
        border: BorderDirectional(
          start: BorderSide(color: colors.warning, width: 3),
        ),
        blendMode: _blendMode,
      ),
    }),
    cellTheme: MzTableCellThemeData(
      highlightedColumnDecoration: MzRowDecoration(
        color: colors.success.withValues(alpha: 0.18),
        blendMode: _blendMode,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _page(context),
  );

  Widget _page(BuildContext context) {
    // The read-out shows it when the chips repaint it (no page build).
    _builds++;
    final rowSpans = _rowSpans();
    final colors = MzTableTokens.of(context).colors;
    return GalleryPage(
      title: 'Row states',
      description:
          'Rows get state layers painted by the row itself: the row span '
          '(MzTableStyle.row) disables inactive employees '
          '(MzRowStyle.enabled: they are never selected or edited and are '
          'reported disabled to screen readers) and highlights 5-star '
          'ratings (MzRowStyle.highlighted); column styles '
          '(MzTableStyle.column) tint whole columns, the theme paints '
          'zebra stripes from the tokens and its hover layer follows the '
          'mouse. Toggle column chips and watch the page build counter '
          'stay put: a ValueListenableBuilder gives the table its new '
          'column styles without a page build. Turn on the page style to '
          'swap the '
          'theme decorations, then try a blend mode with zebra on and '
          'hover a striped row.',
      table: MzTableTheme.merge(
        data: _styleOverride
            ? _style(colors)
            : MzTableThemeData(
                stripeDecoration: _zebra
                    ? MzRowDecoration(
                        color: colors.surfaceVariant,
                        blendMode: _blendMode,
                      )
                    : null,
              ),
        child: ValueListenableBuilder<Set<Object?>>(
          valueListenable: _highlightedColumns,
          builder: (context, highlighted, _) => MzTable(
            delegate: data.rows,
            columns: data.columns,
            columnHiding: columnHiding,
            pinning: tablePinning,
            controller: controller,
            sorting: data.sorting,
            style: MzTableStyle(
              row: rowSpans,
              column: (id) => highlighted.contains(id)
                  ? const MzColumnStyle(highlighted: true)
                  : null,
            ),
            gestures: MzTableGestures(
              onRowTap: (tap) {
                final e = data.itemAt(tap.index);
                if (e == null) return .forwarded;
                _log.add(
                  'onRowTap ${e.name} (active: ${e.active}, '
                  'rating: ${e.rating})',
                );
                return .forwarded;
              },
            ),
          ),
        ),
      ),
      below: EventLogView(log: _log, height: 80),
      controls: [
        ControlSection(
          title: 'Row states',
          children: [
            SwitchControl(
              label: 'Disable inactive employees',
              help: 'MzRowStyle(enabled: e.active)',
              value: _disableInactive,
              onChanged: (v) => setState(() => _disableInactive = v),
            ),
            SwitchControl(
              label: 'Highlight 5-star ratings',
              help: 'MzRowStyle(highlighted: e.rating == 5)',
              value: _highlightTopRated,
              onChanged: (v) => setState(() => _highlightTopRated = v),
            ),
            SwitchControl(
              label: 'Zebra rows',
              help: 'MzTableThemeData.stripeDecoration (tokens.surfaceVariant)',
              value: _zebra,
              onChanged: (v) => setState(() => _zebra = v),
            ),
          ],
        ),
        ControlSection(
          title: 'Highlighted columns',
          children: [
            const HintControl(
              'MzTableStyle.column: an MzColumnStyle for each highlighted '
              'column id, from a ValueNotifier<Set<Object?>> the chips '
              'set.',
            ),
            ValueListenableBuilder<Set<Object?>>(
              valueListenable: _highlightedColumns,
              builder: (context, ids, _) => Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final column in data.leaves.toList())
                    FilterChip(
                      key: ValueKey('highlight-${column.id}'),
                      label: Text(column.label),
                      selected: ids.contains(column.id),
                      onSelected: (on) => _toggleColumn(column.id, on: on),
                    ),
                ],
              ),
            ),
            ActionsControl(
              actions: {
                'None': () => _highlightedColumns.value = const {},
                'Money': () =>
                    _highlightedColumns.value = const {'salary', 'rating'},
              },
            ),
            ReadoutControl(
              listenable: _highlightedColumns,
              text: () =>
                  'highlighted columns: ${_highlightedColumns.value}\n'
                  'page builds: $_builds',
            ),
          ],
        ),
        ControlSection(
          title: 'Theme decorations',
          children: [
            SwitchControl(
              label: 'Page style override',
              help:
                  'MzTableTheme.merge: hovered / highlighted / disabled '
                  'RowDecoration, highlightedColumnDecoration',
              value: _styleOverride,
              onChanged: (v) => setState(() => _styleOverride = v),
            ),
            ChoiceControl<BlendMode?>(
              label: 'Blend mode',
              help: 'MzRowDecoration.blendMode (zebra + page style layers)',
              value: _blendMode,
              options: _blendModes,
              onChanged: (v) => setState(() => _blendMode = v),
            ),
            const HintControl(
              'Without the override the layers come from '
              'MzTableThemeData.fromTokens: hover = tokens.hover, '
              'highlight = tokens.focus, disabled = tokens.surfaceVariant, '
              'column = onSurface at 8 %.',
            ),
          ],
        ),
      ],
    );
  }
}
