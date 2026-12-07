import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/data/index_table_data.dart';
import 'package:mz_table_example/pages/theming/table_theme_spec.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/gallery_page.dart';
import 'package:mz_table_example/shell/gallery_settings.dart';

/// The app-root [MzTableThemeData] every table of the gallery reads,
/// edited live, and a per-table `style:` override next to it.
class TableThemePage extends StatefulWidget {
  const TableThemePage({super.key});

  @override
  State<TableThemePage> createState() => _TableThemePageState();
}

class _TableThemePageState extends State<TableThemePage>
    with EmployeeTableData {
  /// The choices behind the app-root theme; kept across visits to the
  /// page (the app root keeps the theme itself).
  static TableThemeSpec _saved = const TableThemeSpec();

  bool _grouped = false;
  bool _localStyle = true;

  TableThemeSpec get _spec => _saved;

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => [
    columns.id(),
    columns.name(pin: MzColumnPin.leading),
    MzColumnGroup(
      id: 'person',
      label: 'Person',
      collapsible: true,
      children: [columns.department(), columns.level(), columns.city()],
    ),
    MzColumnGroup(
      id: 'pay',
      label: 'Pay',
      children: [columns.startDate(), columns.salary(), columns.bonus()],
    ),
    columns.rating(),
    columns.utilization(),
    columns.active(),
    columns.email(),
    columns.bio(),
  ];

  @override
  IndexTableData<Employee> createData(List<Employee> items) =>
      IndexTableData<Employee>(
        keyOf: (e) => '${e.id}',
        copy: (e) => e.copy(),
        columns: buildColumns(columns),
        items: items,
        sortKeys: const [MzSortKey('name')],
      );

  @override
  void initState() {
    super.initState();
    // Reset elsewhere (or never edited): start from the defaults.
    final settings = GallerySettingsScope.read(context);
    if (settings.tableThemeBuilder == null &&
        settings.tableTheme == const MzTableThemeData()) {
      _saved = const TableThemeSpec();
    }
  }

  /// The app root builds the theme from [spec] with its current tokens, so
  /// a brand or light / dark change recolours it in the same frame.
  void _apply(TableThemeSpec spec) {
    setState(() => _saved = spec);
    GallerySettingsScope.read(context)
      ..tableThemeBuilder = spec.isDefault ? null : spec.build
      ..columnResizing = spec.isDefault ? null : spec.resizing;
  }

  void _reset() {
    setState(() => _saved = const TableThemeSpec());
    GallerySettingsScope.read(context).resetTheme();
  }

  MzTableFooter get _totals => MzTableFooter.totals(
    totals: data.totals,
    label: 'Total (${data.shown.length})',
    labelColumn: 'name',
  );

  /// A slider whose lowest stop means "theme default" (null).
  Widget _optionalSlider(
    String label,
    double? value,
    double min,
    double max,
    void Function(double? value) onChanged,
  ) => SliderControl(
    label: label,
    value: value ?? min,
    min: min,
    max: max,
    divisions: (max - min).round(),
    format: (v) => v <= min ? 'theme default' : '${v.round()} px',
    onChanged: (v) => onChanged(v <= min ? null : v.roundToDouble()),
  );

  Widget _colorChoice(
    String label,
    String help,
    TokenColor value,
    ValueChanged<TokenColor> onChanged,
  ) => ChoiceControl<TokenColor>(
    label: label,
    help: help,
    value: value,
    options: {for (final c in TokenColor.values) c: c.label},
    onChanged: onChanged,
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _buildPage(context),
  );

  Widget _buildPage(BuildContext context) {
    final spec = _spec;
    final resolved = MzTableTheme.of(context);
    return GalleryPage(
      title: 'Table theme (MzTableThemeData)',
      description:
          'MzTableThemeData is the component theme of every table. The '
          'controls edit the APP-ROOT MzTableTheme '
          '(GallerySettings.tableTheme), so every page of the gallery '
          'changes; colours come from the MzTableColors '
          '(tokens.colors.outline for lines, primary for accents) and are '
          'rebuilt when the brand or brightness changes. Resolution order '
          '(MzTableTheme.of): defaults derived from the tokens '
          '(MzTableThemeData.fromTokens) ← the nearest MzTableTheme (else a '
          "ThemeData extension) ← the table's own `style:`. Try: pick a "
          'border, drag the height sliders, click rows (selected) and use '
          'the arrow keys (focused row), scroll right past the pinned Name '
          '(pin shadow), drag a header edge (resize), group by Department '
          '(toggle icons). The lower table passes a local `style:` that '
          'wins over the app root for that table only. "Copy as Dart" '
          'gives the code of the current theme.',
      table: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            flex: 3,
            child: MzTable(
              delegate: data.rows,
              columns: data.columns,
              columnHiding: columnHiding,
              pinning: tablePinning,
              controller: controller,
              sorting: data.sorting,
              grouping: data.grouping(),
              columnResizing: columnResizing,
              navigation: const MzTableNavigation.rows(),
              footer: _totals,
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
            child: Text(
              _localStyle
                  ? 'Same app-root theme + a local `style:` on this table '
                        '(compact rows, primary header, all lines)'
                  : 'Same app-root theme, no local style',
              style: Theme.of(context).textTheme.labelMedium,
            ),
          ),
          Expanded(flex: 2, child: _LocalStyleTable(localStyle: _localStyle)),
        ],
      ),
      controls: [
        ControlSection(
          title: 'Reset & export',
          children: [
            ActionsControl(
              actions: {
                'Reset theme': _reset,
                'Copy as Dart': () =>
                    Clipboard.setData(ClipboardData(text: spec.dart())),
              },
            ),
            ReadoutControl(
              listenable: GallerySettingsScope.read(context),
              text: () =>
                  '// tokens = MzTableTokens.of(context)\n${spec.dart()}',
            ),
          ],
        ),
        ControlSection(
          title: 'Lines (border)',
          children: [
            ChoiceControl<BorderChoice>(
              label: 'Grid lines',
              help: 'MzTableThemeData.border (tokens.colors.outline)',
              value: spec.border,
              options: {for (final b in BorderChoice.values) b: b.label},
              onChanged: (v) => _apply(spec.copyWith(border: v)),
            ),
          ],
        ),
        ControlSection(
          title: 'Row heights',
          children: [
            _optionalSlider(
              'dataRowHeight',
              spec.rowHeight,
              20,
              72,
              (v) => _apply(spec.copyWith(rowHeight: () => v)),
            ),
            _optionalSlider(
              'headerTheme.height',
              spec.headerHeight,
              20,
              72,
              (v) => _apply(spec.copyWith(headerHeight: () => v)),
            ),
            _optionalSlider(
              'footerTheme.height',
              spec.footerHeight,
              20,
              72,
              (v) => _apply(spec.copyWith(footerHeight: () => v)),
            ),
            _optionalSlider(
              'bandTheme.height (column groups)',
              spec.bandHeight,
              20,
              72,
              (v) => _apply(spec.copyWith(bandHeight: () => v)),
            ),
            HintControl(
              'Resolved: row ${resolved.rowHeight.round()}, header '
              '${resolved.headerHeight.round()}, band '
              '${resolved.bandHeight.round()}, footer '
              '${resolved.footerHeight.round()} px',
            ),
          ],
        ),
        ControlSection(
          title: 'Row decorations (MzRowDecoration)',
          children: [
            _colorChoice(
              'Data rows fill',
              'rowDecoration (no state)',
              spec.rowFill,
              (v) => _apply(spec.copyWith(rowFill: v)),
            ),
            _colorChoice(
              'Header fill',
              'headerTheme.decoration',
              spec.headerFill,
              (v) => _apply(spec.copyWith(headerFill: v)),
            ),
            _colorChoice(
              'Footer fill',
              'footerTheme.decoration',
              spec.footerFill,
              (v) => _apply(spec.copyWith(footerFill: v)),
            ),
            _colorChoice(
              'Band fill',
              'bandTheme.decoration',
              spec.bandFill,
              (v) => _apply(spec.copyWith(bandFill: v)),
            ),
            ChoiceControl<RowLook>(
              label: 'Selected row',
              help: 'rowDecoration, selected (click / Ctrl+click rows)',
              value: spec.selected,
              options: {for (final l in RowLook.values) l: l.label},
              onChanged: (v) => _apply(spec.copyWith(selected: v)),
            ),
            ChoiceControl<RowLook>(
              label: 'Focused row',
              help: 'rowDecoration, focused (arrow keys, navigation)',
              value: spec.focused,
              options: {for (final l in RowLook.values) l: l.label},
              onChanged: (v) => _apply(spec.copyWith(focused: v)),
            ),
          ],
        ),
        ControlSection(
          title: 'Cells (MzCellStyle)',
          children: [
            _optionalSlider(
              'cellStyle.padding',
              spec.cellPadding,
              -1,
              24,
              (v) => _apply(spec.copyWith(cellPadding: () => v)),
            ),
            ChoiceControl<AlignChoice>(
              label: 'Cell alignment',
              help: 'cellStyle.alignment',
              value: spec.cellAlign,
              options: {for (final a in AlignChoice.values) a: a.label},
              onChanged: (v) => _apply(spec.copyWith(cellAlign: v)),
            ),
            _optionalSlider(
              'headerCellTheme.style.padding',
              spec.headerPadding,
              -1,
              24,
              (v) => _apply(spec.copyWith(headerPadding: () => v)),
            ),
            ChoiceControl<AlignChoice>(
              label: 'Header alignment',
              help: 'headerCellTheme.decoration.alignment',
              value: spec.headerAlign,
              options: {for (final a in AlignChoice.values) a: a.label},
              onChanged: (v) => _apply(spec.copyWith(headerAlign: v)),
            ),
          ],
        ),
        ControlSection(
          title: 'Icons',
          children: [
            SwitchControl(
              label: 'Group by Department',
              help: 'shows group toggles (MzTableGrouping)',
              value: _grouped,
              onChanged: (v) {
                setState(() => _grouped = v);
                data.groupBy = v ? ['department'] : [];
              },
            ),
            _colorChoice(
              'Sort icon colour',
              'sortIconColor',
              spec.sortIconColor,
              (v) => _apply(spec.copyWith(sortIconColor: v)),
            ),
            _optionalSlider(
              'sortIconSize',
              spec.sortIconSize,
              10,
              32,
              (v) => _apply(spec.copyWith(sortIconSize: () => v)),
            ),
            _colorChoice(
              'Toggle icon colour',
              'toggleTheme.iconColor (group / band toggles)',
              spec.toggleIconColor,
              (v) => _apply(spec.copyWith(toggleIconColor: v)),
            ),
            _optionalSlider(
              'toggleTheme.iconSize',
              spec.toggleIconSize,
              10,
              32,
              (v) => _apply(spec.copyWith(toggleIconSize: () => v)),
            ),
          ],
        ),
        ControlSection(
          title: 'Scrolling & pinning',
          children: [
            SwitchControl(
              label: 'Pin shadow',
              help: 'pinShadow (off: MzPinShadow.none)',
              value: spec.pinShadow,
              onChanged: (v) => _apply(spec.copyWith(pinShadow: v)),
            ),
            SliderControl(
              label: 'scrollbars.thickness',
              value: spec.scrollbarThickness,
              min: 2,
              max: 20,
              divisions: 18,
              onChanged: (v) =>
                  _apply(spec.copyWith(scrollbarThickness: v.roundToDouble())),
            ),
            SwitchControl(
              label: 'Scrollbar thumbs always visible',
              help: 'scrollbars.thumbVisibility',
              value: spec.scrollbarThumbs,
              onChanged: (v) => _apply(spec.copyWith(scrollbarThumbs: v)),
            ),
          ],
        ),
        ControlSection(
          title: 'Resizing (MzColumnResizeThemeData)',
          children: [
            SwitchControl(
              label: 'Resizable columns',
              help: 'resize: MzColumnResizeThemeData.disabled when off',
              value: spec.resizeEnabled,
              onChanged: (v) => _apply(spec.copyWith(resizeEnabled: v)),
            ),
            ChoiceControl<MzResizeBehavior>(
              label: 'Behavior',
              help: 'MzColumnResizeThemeData.behavior',
              value: spec.resizeBehavior,
              options: {for (final b in MzResizeBehavior.values) b: b.name},
              onChanged: (v) => _apply(spec.copyWith(resizeBehavior: v)),
            ),
            ChoiceControl<MzResizeVicinity>(
              label: 'Vicinity',
              help: 'MzColumnResizeThemeData.vicinity (header or whole column)',
              value: spec.resizeVicinity,
              options: {for (final b in MzResizeVicinity.values) b: b.name},
              onChanged: (v) => _apply(spec.copyWith(resizeVicinity: v)),
            ),
            SliderControl(
              label: 'handleWidth',
              value: spec.resizeHandleWidth,
              min: 4,
              max: 32,
              divisions: 28,
              onChanged: (v) =>
                  _apply(spec.copyWith(resizeHandleWidth: v.roundToDouble())),
            ),
            SwitchControl(
              label: 'Drag indicator line',
              help: 'MzColumnResizeThemeData.indicator (tokens.colors.primary)',
              value: spec.resizeIndicator,
              onChanged: (v) => _apply(spec.copyWith(resizeIndicator: v)),
            ),
          ],
        ),
        ControlSection(
          title: 'Surface',
          children: [
            _colorChoice(
              'Surface colour',
              'MzTableThemeData.color',
              spec.surface,
              (v) => _apply(spec.copyWith(surface: v)),
            ),
            ChoiceControl<ShapeChoice>(
              label: 'Shape',
              help: 'MzTableThemeData.shape',
              value: spec.shape,
              options: {for (final s in ShapeChoice.values) s: s.label},
              onChanged: (v) => _apply(spec.copyWith(shape: v)),
            ),
            SliderControl(
              label: 'elevation',
              value: spec.elevation,
              min: 0,
              max: 16,
              divisions: 16,
              onChanged: (v) =>
                  _apply(spec.copyWith(elevation: v.roundToDouble())),
            ),
          ],
        ),
        ControlSection(
          title: 'Per-table style',
          children: [
            SwitchControl(
              label: 'Local style on the lower table',
              help: 'MzTable.style, merged over MzTableTheme',
              value: _localStyle,
              onChanged: (v) => setState(() => _localStyle = v),
            ),
          ],
        ),
      ],
    );
  }
}

/// A second table under the same app-root theme, with an optional local
/// `style:` that wins over it.
class _LocalStyleTable extends StatefulWidget {
  const _LocalStyleTable({required this.localStyle});

  final bool localStyle;

  @override
  State<_LocalStyleTable> createState() => _LocalStyleTableState();
}

class _LocalStyleTableState extends State<_LocalStyleTable>
    with EmployeeTableData {
  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => [
    columns.id(),
    columns.name(),
    columns.department(),
    columns.level(),
    columns.salary(),
    columns.active(),
  ];

  @override
  Widget build(BuildContext context) {
    final colors = MzTableTokens.of(context).colors;
    return MzTableTheme.merge(
      data: widget.localStyle
          ? MzTableThemeData(
              dataRowHeight: 30,
              headerTheme: MzTableRowThemeData(
                height: 34,
                decoration: MzRowDecoration(color: colors.primary),
                textStyle: TextStyle(color: colors.onPrimary),
              ),
              border: MzTableBorder.all(BorderSide(color: colors.outline)),
              headerCellTheme: MzTableHeaderCellThemeData(
                sortIconColor: colors.onPrimary,
              ),
            )
          : const MzTableThemeData(),
      child: MzTable(
        delegate: data.rows,
        columns: data.columns,
        columnHiding: columnHiding,
        pinning: tablePinning,
        controller: controller,
        sorting: data.sorting,
        columnResizing: columnResizing,
      ),
    );
  }
}
