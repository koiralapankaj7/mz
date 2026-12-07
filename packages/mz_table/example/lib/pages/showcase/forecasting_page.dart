import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/index_table_data.dart';
import 'package:mz_table_example/data/showcase_data.dart';
import 'package:mz_table_example/pages/showcase/showcase_widgets.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// The ultrawide "Forecasting" grid (Figma: Responsive Design,
/// Ultrawide monitor - Forecasting): budget lines grouped by cost code,
/// two-line headers, linked amounts and rate input cells.
class ForecastingPage extends StatefulWidget {
  const ForecastingPage({super.key});

  @override
  State<ForecastingPage> createState() => _ShowcaseForecastingPageState();
}

class _ShowcaseForecastingPageState extends State<ForecastingPage> {
  final _sizers = ShowcaseSizers();

  /// Column widths, order, pins and visibility, shared with nothing else
  /// here but kept across column rebuilds.
  late final MzTableController _controller;

  /// The page's data layer: groups the lines by cost code, in plain Dart.
  late final IndexTableData<ForecastLine> _rows;
  late List<MzColumnNode> _columnList;
  bool _grouped = true;
  bool _pinCategory = true;
  bool _units = true;
  bool _pinUnits = true;

  /// Sums on the group rows (the design shows none).
  bool _groupSums = false;
  int _period = 1;

  bool _created = false;
  Brightness? _brightness;

  // The columns read the theme's colours, so they are built once the
  // page has dependencies and restyled when brightness changes.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final brightness = Theme.of(context).brightness;
    if (!_created) {
      _created = true;
      _brightness = brightness;
      _columnList = _columns();
      // On a phone the pinned columns that do not fit scroll with the body
      // instead of overlapping.
      _controller = MzTableController();
      // Grouped by cost code; the cost code column itself is hidden while
      // grouped (MzColumn.hidden: the group row shows it).
      _rows = IndexTableData<ForecastLine>(
        items: ForecastLine.generate(),
        keyOf: (l) => '${l.id}',
        columns: _columnList,
        groupBy: const ['costCode'],
      )..addListener(_changed);
    } else if (_brightness != brightness) {
      _brightness = brightness;
      _columnList = restyleColumns(_columnList, _columns());
      _rows.columns = _columnList;
    }
  }

  @override
  void dispose() {
    if (!_created) return super.dispose();
    _rows.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _changed() => setState(() {});

  bool get _anyCollapsed => _rows.collapsed.isNotEmpty;

  void _setAllCollapsed({required bool collapsed}) =>
      _rows.collapseAll(collapsed: collapsed);

  /// [column] with its reads per line ([withItemReads]).
  MzColumn _column(
    MzColumn column, {
    String Function(ForecastLine l)? text,
    Object? Function(ForecastLine l)? value,
  }) => withItemReads<ForecastLine>(
    // Late: the data's own columns are made as it is.
    (row) => _rows.itemAt(row),
    column,
    text: text,
    value: value,
  );

  /// An amount column, right-aligned; [linked] amounts are drill-down
  /// links (blue, underlined, painted).
  MzColumn _amount(
    String id,
    String title,
    double Function(ForecastLine l) value, {
    bool linked = false,
    double width = 152,
    double end = 16,
    MzColumnPin pin = MzColumnPin.none,
  }) {
    final c = ShowcaseColors.of(context);
    return _column(
      MzColumn(
        id: id,
        title: title,
        width: _sizers.width(id, width),
        pin: pin,
        // More room after the numbers than the usual 16px; linked numbers
        // underlined.
        cellStyle: end == 16 && !linked
            ? null
            : showcaseCellStyle(
                end: end,
                textStyle: linked
                    ? TextStyle(
                        color: c.primary,
                        decoration: TextDecoration.underline,
                        decorationColor: c.primary,
                      )
                    : null,
              ),
        // Two lines, end-aligned over the numbers (title/medium).
        headerBuilder: end == 16
            ? showcaseHeader(title, end: true, maxLines: 2)
            : showcaseHeader(
                title,
                end: true,
                maxLines: 2,
                padding: EdgeInsets.zero,
              ),
        numeric: true,
        aggregate: MzAggregate.sum,
        format: (v) => v is num ? showcaseMoney(v) : '',
      ),
      value: value,
      text: (l) => value(l) == 0 ? '' : showcaseMoney(value(l)),
    );
  }

  /// A rate input: a bordered box with the unit before the value.
  MzColumn _input(
    String id,
    String title,
    String unit,
    double Function(ForecastLine l) value, {
    int decimals = 3,
  }) => _column(
    MzColumn(
      id: id,
      title: title,
      width: _sizers.width(id, 192, min: 110),
      headerBuilder: showcaseHeader(title, maxLines: 2),
      cellBuilder: itemCell(
        (row) => _rows.itemAt(row),
        (context, l) => Align(
          alignment: AlignmentDirectional.centerStart,
          child: _InputBox(
            unit: unit,
            text: showcaseMoney(value(l), decimals: decimals),
          ),
        ),
      ),
    ),
    value: value,
  );

  MzColumnPin get _pin => _pinCategory ? MzColumnPin.leading : MzColumnPin.none;

  /// Width of the leading gutter that holds the group rows' chevrons.
  static const _gutter = 48.0;

  // Widths are the design's (Figma 381:11136): content plus 16px each
  // side. Through "Original Budget Input Quantity" the columns are pinned.
  List<MzColumnNode> _columns() => [
    MzColumn(
      id: 'gutter',
      title: 'Expand',
      width: const MzColumnWidth.fixed(_gutter),
      pin: _pin,
      cellStyle: MzCellStyle.from(padding: EdgeInsets.zero),
      headerBuilder: (context) => ShowcaseExpandAll(
        listenable: _rows,
        anyCollapsed: () => _anyCollapsed,
        setAllCollapsed: _setAllCollapsed,
      ),
      cellBuilder: (_, _) => const SizedBox.shrink(),
      actions: const {
        MzColumnAction.pin,
        MzColumnAction.hide,
        MzColumnAction.select,
        MzColumnAction.menu,
      },
    ),
    _column(
      MzColumn(
        id: 'costCode',
        title: 'Cost Code',
        width: _sizers.width('costCode', 200),
        hidden: _grouped,
      ),
      value: (l) => l.costCode,
      text: (l) => l.costCode,
    ),
    _column(
      MzColumn(
        id: 'category',
        title: 'Category',
        width: _sizers.width('category', 152),
        pin: _pin,
      ),
      value: (l) => l.category,
      text: (l) => l.category,
    ),
    _amount(
      'originalBudget',
      'Original Budget',
      (l) => l.originalBudget,
      pin: _pin,
    ),
    _amount(
      'obOutput',
      'Original Budget Output Quantity',
      (l) => l.outputRate == 0 ? 0 : l.originalBudget / l.outputRate,
      pin: _pin,
    ),
    _amount(
      'obInput',
      'Original Budget Input Quantity',
      (l) => l.inputRate == 0 ? 0 : l.originalBudget / l.inputRate,
      // The last scroll area column has 16px more before the divider.
      width: 168,
      end: 32,
      pin: _pin,
    ),
    _amount('spent', 'Spent', (l) => l.spent, linked: true),
    _amount('commitments', 'Commitments', (l) => l.commitments, linked: true),
    _amount(
      'pendingCommitments',
      'Pending Commitments',
      (l) => l.pendingCommitments,
      linked: true,
    ),
    _amount(
      'postedInternal',
      'Posted Internal PCI',
      (l) => l.postedInternal,
      linked: true,
      width: 132,
    ),
    _amount(
      'postedExternal',
      'Posted External PCI',
      (l) => l.postedExternal,
      linked: true,
      width: 132,
    ),
    _amount('currentBudget', 'Current Budget', (l) => l.currentBudget),
    _amount(
      'pendingInternal',
      'Pending Internal PCI',
      (l) => l.pendingInternal,
      linked: true,
      width: 132,
    ),
    _amount(
      'pendingExternal',
      'Pending External PCI',
      (l) => l.pendingExternal,
      linked: true,
      width: 132,
    ),
    _input('inputRate', 'Input Rate', r'$/HR', (l) => l.inputRate),
    _input('outputRate', 'Output Rate', r'$/LF', (l) => l.outputRate),
    _input('productivity', 'Productivity', 'LF/HR', (l) => l.productivity),
    _input('yield', 'Yield', 'HR/LF', (l) => l.yieldValue),
    _input(
      'costToComplete',
      'Cost To Complete',
      r'$',
      (l) => l.costToComplete,
      decimals: 2,
    ),
  ];

  /// Group rows (MzTableGrouping.groupRowBuilder; Figma: a 56px
  /// surface-bright row): the chevron in the gutter, a tri-state checkbox
  /// over the group's lines (MzTableGroup.selected), then a muted "Cost
  /// Code", the code (title/medium) and a count badge across the scroll area
  /// columns, in the table's columns (MzTableRow.cells).
  Widget _groupRow(BuildContext context, int index, MzTableGroup group) =>
      MzTableRow.cells(
        plan: MzSliverTable.planOf(context),
        height: 56,
        columnSpan: (column) => column.id == 'category' ? 4 : 1,
        cellText: (column) => switch (column.id) {
          'gutter' || 'category' || 'select' => null,
          _ when _groupSums && group.aggregates[column.id] != null =>
            column.format?.call(group.aggregates[column.id]) ??
                '${group.aggregates[column.id]}',
          _ => '',
        },
        cellFormat: (column) => switch (column.id) {
          'gutter' || 'category' || 'select' => null,
          _ => const MzCellStyle(
            alignment: AlignmentDirectional.centerEnd,
            padding: EdgeInsets.symmetric(horizontal: 16),
          ),
        },
        cellBuilder: (context, column) => switch (column.id) {
          'gutter' => GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _rows.toggle(group.key),
            child: ShowcaseGroupChevron(expanded: !group.collapsed),
          ),
          'category' => ShowcaseGroupLabel(
            label: 'Cost Code',
            value: '${group.value}',
            count: group.count,
          ),
          'select' => Center(
            child: Checkbox(
              tristate: true,
              value: group.selected,
              onChanged: (_) =>
                  _rows.onRowSelection(MzRowSelectionChange(group: group.key)),
            ),
          ),
          _ => null,
        },
      );

  /// Amount columns whose units the units row shows.
  static const _unitColumns = {
    'originalBudget',
    'spent',
    'commitments',
    'pendingCommitments',
    'postedInternal',
    'postedExternal',
    'currentBudget',
    'pendingInternal',
    'pendingExternal',
  };

  /// The "Units (LF)" row under each open group row (an [ExtraRows]
  /// row): each amount of the group's lines in linear feet (amount /
  /// output rate), muted and painted.
  Widget _unitsRow(BuildContext context, MzTableGroup group) {
    final c = ShowcaseColors.of(context);
    final style = ShowcaseText.body.copyWith(
      color: c.onSurface,
      decoration: TextDecoration.none,
    );
    final lines = [
      for (final l in _rows.items)
        if (l.costCode == group.value) l,
    ];
    String units(MzColumn column) {
      final value = _rows.readsOf(column.id)?.value;
      if (!_unitColumns.contains(column.id) || value == null) return '';
      var units = 0.0;
      for (final l in lines) {
        final amount = value(l);
        if (amount is num && l.outputRate > 0) {
          units += amount / l.outputRate;
        }
      }
      return units == 0 ? '' : showcaseMoney(units, decimals: 0);
    }

    return MzTableRow.cells(
      plan: MzSliverTable.planOf(context),
      height: 72,
      cellText: (column) =>
          column.id == 'category' ? 'Units (LF)' : units(column),
      cellFormat: (column) => MzCellStyle.from(
        textStyle: style,
        alignment: column.id == 'category'
            ? AlignmentDirectional.centerStart
            : AlignmentDirectional.centerEnd,
        padding: const EdgeInsets.symmetric(horizontal: 16),
      ),
    );
  }

  void _rebuild() => setState(() {
    _columnList = _columns();
    _rows.columns = _columnList;
  });

  // Tear-offs that stay the same across builds.
  double? _rowExtent(int index) =>
      _delegate.rowKindAt(index) == MzTableRowKind.custom ? 72 : null;

  MzRowPin? _pinUnitsRow(int index) =>
      _delegate.rowKindAt(index) == MzTableRowKind.custom
      ? const MzRowPin.leading()
      : null;

  /// The grouped lines with a units row under each group row.
  late MzTableDelegate _delegate;

  static List<Object> _oneUnitsRow(MzTableGroup group) => [
    if (!group.collapsed) ('units', group.key),
  ];

  @override
  Widget build(BuildContext context) {
    final c = ShowcaseColors.of(context);
    return GalleryPage(
      framed: false,
      title: 'Forecasting',
      description:
          'The Forecasting grid from the Forecasting file (frame '
          '381:11136): budget lines grouped by cost code (click a group row '
          'to collapse it). A 48px leading column is the gutter: its header '
          'expands or collapses every group and, on group rows, it shows the '
          'chevron. MzTableGrouping.groupRowBuilder redraws the group rows '
          'as "Cost Code  26050 • Medium Voltage Cables" with a count badge '
          'across the scroll area columns (MzTableRow.cells columnSpan) and a '
          'tri-state group checkbox (MzTableGroup.selected); '
          "MzTableGrouping.decoration puts each cost code's lines in a card "
          'inset by the gutter, rounded at its start '
          '(MzGroupDecoration.card). Under each group row a "Units (LF)" '
          'row (a custom row the delegate adds to every group, '
          'ExtraRows) shows the amounts in linear feet. Two-line '
          'end-aligned headers, linked amounts (painted, blue and '
          'underlined) and rate input cells with their unit '
          '(widget cells). The gutter, selection, Category and Original '
          'Budget columns stay pinned while the other amounts scroll.',
      above: ShowcaseTheme(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const ShowcasePageBar(
              title: 'Forecasting',
              actions: [
                ShowcaseButton(label: 'Edit Curve', icon: Icons.bar_chart),
                ShowcaseButton(
                  label: 'Forecast Overview',
                  icon: Icons.insights_outlined,
                ),
                ShowcaseButton(
                  label: 'Approve',
                  icon: Icons.thumb_up_outlined,
                  filled: true,
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final filter in const [
                    ShowcaseFilter('Period 3 (March 2024)'),
                    ShowcaseFilter('Default Version'),
                    ShowcaseFilter.search('Forecast Breakdown'),
                    ShowcaseFilter.search('Cost Code'),
                    ShowcaseFilter.search('Category'),
                    ShowcaseFilter.columns(),
                  ])
                    ShowcaseChip(filter),
                  SegmentedButton<int>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: 0, label: Text('Monthly')),
                      ButtonSegment(value: 1, label: Text('Weekly')),
                      ButtonSegment(value: 2, label: Text('Daily')),
                    ],
                    selected: {_period},
                    onSelectionChanged: (s) =>
                        setState(() => _period = s.first),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      table: ShowcaseTheme(
        child: MzTableTheme.merge(
          data: showcaseTableTheme(
            context,
            headerHeight: 84,
            pinnedDivider: true,
          ).copyWith(color: c.surfaceBright),
          child: MzTable(
            delegate: _delegate = _units
                ? _rows.rowsWith(
                    ExtraRows<ForecastLine>(
                      underGroup: _oneUnitsRow,
                      builder: (context, row) => _unitsRow(context, row.group!),
                    ),
                  )
                : _rows.rows,
            columns: _columnList,
            controller: _controller,
            // On a phone the pinned columns that do not fit scroll with
            // the body instead of overlapping.
            pinning: MzTablePinning(
              budget: const MzPinBudget(
                minBody: MzPinExtent.pixels(200),
                keepOutermost: false,
              ),
              rowPin: _units && _pinUnits ? _pinUnitsRow : null,
            ),
            header: const MzTableHeader(partsBuilder: showcaseHeaderParts),
            itemExtentBuilder: _rowExtent,
            sorting: _rows.sorting,
            columnResizing: _sizers.resizing(_rebuild),
            selection: _rows.rowSelection(
              checkboxColumn: MzCheckboxColumn(
                width: const MzColumnWidth.fixed(56),
                pin: _pin,
                index: 1,
              ),
            ),
            navigation: const MzTableNavigation.rows(),
            // The lines sit in a white card from the gutter on, its start
            // corners rounded; the gutter beside them is the table's
            // surface-bright.
            grouping: _rows.grouping(
              groupRowBuilder: _groupRow,
              decoration: (_) => showcaseGroupCard(context),
            ),
          ),
        ),
      ),
      controls: [
        ControlSection(
          title: 'Layout',
          children: [
            SwitchControl(
              label: 'Group by cost code',
              help: 'IndexTableData.groupBy',
              value: _grouped,
              onChanged: (v) {
                _grouped = v;
                _rows.groupBy = v ? const ['costCode'] : const [];
                _rebuild();
              },
            ),
            SwitchControl(
              label: 'Units (LF) row in each group',
              help: 'ExtraRows.underGroup: a custom row in every group',
              value: _units,
              onChanged: (v) => setState(() => _units = v),
            ),
            SwitchControl(
              label: 'Pin Units (LF) row',
              help: 'MzTablePinning.rowPin: MzRowPin.leading()',
              value: _pinUnits,
              onChanged: _units ? (v) => setState(() => _pinUnits = v) : null,
            ),
            SwitchControl(
              label: 'Sums on group rows',
              help: 'MzTableGroup.aggregates (the design shows none)',
              value: _groupSums,
              onChanged: (v) => setState(() => _groupSums = v),
            ),
            SwitchControl(
              label: 'Pin selection and Category',
              help: 'MzColumnPin.leading, through Original Budget',
              value: _pinCategory,
              onChanged: (v) {
                setState(() => _pinCategory = v);
                _rebuild();
              },
            ),
            ActionsControl(
              actions: {
                'Collapse all': () => _rows.collapseAll(),
                'Expand all': () => _rows.collapseAll(collapsed: false),
              },
            ),
          ],
        ),
      ],
    );
  }
}

class _InputBox extends StatelessWidget {
  const _InputBox({required this.unit, required this.text});

  final String unit;
  final String text;

  // The design's compact text field: 40px, white, an outline-variant
  // border with 8px corners, the value end-aligned 16px in.
  @override
  Widget build(BuildContext context) {
    final c = ShowcaseColors.of(context);
    return Container(
      height: 40,
      padding: const EdgeInsetsDirectional.only(start: 12, end: 16),
      decoration: BoxDecoration(
        color: c.surfaceContainerLowest,
        border: Border.all(color: c.outlineVariant),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Text(unit, style: TextStyle(color: c.onSurfaceVariant)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              textAlign: TextAlign.end,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
