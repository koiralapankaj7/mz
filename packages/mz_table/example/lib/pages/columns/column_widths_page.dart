import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/data/index_table_data.dart';
import 'package:mz_table_example/pages/pinning/pin_readout.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// The [MzColumnWidth] kinds a column can use on this page.
enum _WidthMode {
  fixed('MzColumnWidth.fixed'),
  flex('MzColumnWidth.flex'),
  percent('MzColumnWidth.fraction'),
  sizer('MzColumnWidth.resizable'),
  autoFit('MzColumnWidth.fit');

  const _WidthMode(this.label);

  final String label;
}

/// The width settings of one column, edited in the control panel.
class _WidthSpec {
  _WidthSpec(this.mode, {this.fixed = 140});

  _WidthMode mode;
  double fixed;
  double flex = 1;
  double flexMin = 80;
  double flexMax = 400;
  double percent = 0.15;
  double sizerMin = 60;
  double sizerMax = 400;
  int sampleSize = 100;
  double padding = 16;
  bool resizable = true;
}

/// One demo column: its id, title and display text.
class _ColumnDef {
  const _ColumnDef(this.id, this.title, this.text, {this.end = false});

  final String id;
  final String title;
  final String Function(Employee e) text;
  final bool end;
}

/// Every [MzColumnWidth] kind, per column, with the table's resize options.
class ColumnWidthsPage extends StatefulWidget {
  const ColumnWidthsPage({super.key});

  @override
  State<ColumnWidthsPage> createState() => _ColumnWidthsPageState();
}

class _ColumnWidthsPageState extends State<ColumnWidthsPage>
    with EmployeeTableData {
  static final _defs = [
    _ColumnDef('id', 'ID', (e) => '${e.id}', end: true),
    _ColumnDef('name', 'Name', (e) => e.name),
    _ColumnDef('department', 'Department', (e) => e.department),
    _ColumnDef('city', 'City', (e) => e.city),
    _ColumnDef(
      'salary',
      'Salary',
      (e) => MzColumn.defaultFormat(e.salary),
      end: true,
    ),
    _ColumnDef('bio', 'Bio', (e) => e.bio),
  ];

  // Every column sorts by its text, also while it is a widget column.
  @override
  IndexTableData<Employee> createData(List<Employee> items) =>
      super.createData(items)
        ..compare = {
          for (final def in _defs)
            def.id: (a, b) => def.text(a).compareTo(def.text(b)),
        };

  final Map<String, _WidthSpec> _specs = {
    'id': _WidthSpec(_WidthMode.fixed, fixed: 64),
    'name': _WidthSpec(_WidthMode.sizer, fixed: 170),
    'department': _WidthSpec(_WidthMode.flex)..flexMin = 110,
    'city': _WidthSpec(_WidthMode.percent),
    'salary': _WidthSpec(_WidthMode.autoFit, fixed: 80),
    'bio': _WidthSpec(_WidthMode.flex)
      ..flex = 2
      ..flexMin = 160
      ..flexMax = 600,
  };

  String _editing = 'name';

  bool _resizeEnabled = true;
  MzResizeBehavior _behavior = MzResizeBehavior.normal;
  MzResizeVicinity _vicinity = MzResizeVicinity.header;
  double _handleWidth = 12;
  bool _indicator = true;

  _WidthSpec get _spec => _specs[_editing]!;

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => [
    for (final def in _defs) _column(def),
  ];

  // A resize the user ends keeps the dragged widths of the resizable
  // columns, so a later width setting starts from them.
  void _onResize(MzColumnResizeEvent event) {
    if (event is MzColumnResizeEnd && !event.cancelled) {
      for (final MapEntry(:key, :value) in event.widths.entries) {
        final spec = _specs[key];
        if (spec != null && spec.mode == _WidthMode.sizer) spec.fixed = value;
      }
    }
    data.onColumnResize(event);
  }

  MzColumnWidth _widthOf(String id) {
    final spec = _specs[id]!;
    return switch (spec.mode) {
      _WidthMode.fixed => MzColumnWidth.fixed(spec.fixed),
      _WidthMode.flex => MzColumnWidth.flex(
        flex: spec.flex,
        minExtent: spec.flexMin,
        maxExtent: spec.flexMax,
      ),
      _WidthMode.percent => MzColumnWidth.fraction(spec.percent),
      _WidthMode.sizer => MzColumnWidth.resizable(
        spec.fixed,
        minExtent: spec.sizerMin,
        maxExtent: spec.sizerMax,
      ),
      _WidthMode.autoFit => MzColumnWidth.fit(
        initial: spec.fixed,
        sampleSize: spec.sampleSize,
        padding: spec.padding,
        minExtent: 40,
        maxExtent: 600,
      ),
    };
  }

  MzColumn _column(_ColumnDef def) {
    final spec = _specs[def.id]!;
    final alignment = def.end
        ? AlignmentDirectional.centerEnd
        : AlignmentDirectional.centerStart;
    final fit = spec.mode == _WidthMode.autoFit;
    return columns.column(
      MzColumn(
        id: def.id,
        title: def.title,
        width: _widthOf(def.id),
        cellStyle: MzCellStyle(alignment: alignment),
        cellBuilder: !fit
            ? null
            : itemCell(
                itemAt,
                (context, e) => Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Align(
                    alignment: alignment,
                    child: Text(def.text(e), maxLines: 1, softWrap: false),
                  ),
                ),
              ),
        measure: !fit
            ? null
            : (measure, row) => switch (itemAt(row)) {
                final e? => measure.text(def.text(e)) + 16,
                null => 0,
              },
        actions: {
          if (spec.resizable) MzColumnAction.resize,
          MzColumnAction.reorder,
          MzColumnAction.pin,
          MzColumnAction.hide,
          MzColumnAction.select,
          MzColumnAction.menu,
        },
      ),
      text: fit ? null : def.text,
    );
  }

  void _update(VoidCallback change) {
    setState(() {
      change();
      data.columns = restyleColumns(
        data.columns,
        buildColumns(columns),
        keepWidths: false,
      );
    });
  }

  // Resizing is the table's setting (MzColumnResizing), its look the
  // resize theme.
  MzColumnResizeThemeData get _resize => MzColumnResizeThemeData(
    handleWidth: _handleWidth,
    indicator: _indicator
        ? BorderSide(color: MzTableTokens.of(context).colors.primary, width: 2)
        : null,
  );

  String _widthsText(double width) {
    // The app's columns solved at the table's width (MzColumnPlan, the
    // pure solver the table lays out with; a fit column shows its initial
    // width, the table alone measures its cells).
    if (width <= 0) return 'Widths appear after the first layout.';
    final result = MzColumnPlan(
      data.columns,
      pinning: tablePinning,
    ).solve(width);
    final tableWidth = result.viewportWidth;
    String line(String id) {
      final mode = _specs[id]!.mode.name.padRight(7);
      final width = (result.widthById[id] ?? 0).toStringAsFixed(1);
      return '${id.padRight(10)} $mode $width';
    }

    return [
      'table width: ${tableWidth.toStringAsFixed(0)}',
      for (final def in _defs) line(def.id),
    ].join('\n');
  }

  List<Widget> _modeControls() {
    final spec = _spec;
    return switch (spec.mode) {
      _WidthMode.fixed => [
        SliderControl(
          label: 'pixels',
          value: spec.fixed,
          min: 40,
          max: 400,
          divisions: 36,
          onChanged: (v) => _update(() => spec.fixed = v),
        ),
      ],
      _WidthMode.flex => [
        SliderControl(
          label: 'flex',
          value: spec.flex,
          min: 1,
          max: 5,
          divisions: 4,
          onChanged: (v) => _update(() => spec.flex = v),
        ),
        SliderControl(
          label: 'minExtent',
          value: spec.flexMin,
          min: 0,
          max: 300,
          divisions: 30,
          onChanged: (v) => _update(() {
            spec
              ..flexMin = v
              ..flexMax = spec.flexMax < v ? v : spec.flexMax;
          }),
        ),
        SliderControl(
          label: 'maxExtent',
          value: spec.flexMax,
          min: 0,
          max: 800,
          divisions: 40,
          onChanged: (v) => _update(() {
            spec
              ..flexMax = v
              ..flexMin = spec.flexMin > v ? v : spec.flexMin;
          }),
        ),
      ],
      _WidthMode.percent => [
        SliderControl(
          label: 'fraction',
          value: spec.percent,
          min: 0.05,
          max: 0.5,
          divisions: 9,
          format: (v) => '${(v * 100).round()} %',
          onChanged: (v) => _update(() => spec.percent = v),
        ),
      ],
      _WidthMode.sizer => [
        SliderControl(
          label: 'resizable minExtent',
          value: spec.sizerMin,
          min: 20,
          max: 200,
          divisions: 18,
          onChanged: (v) => _update(() {
            spec
              ..sizerMin = v
              ..sizerMax = spec.sizerMax < v ? v : spec.sizerMax;
          }),
        ),
        SliderControl(
          label: 'resizable maxExtent',
          value: spec.sizerMax,
          min: 100,
          max: 600,
          divisions: 25,
          onChanged: (v) => _update(() {
            spec
              ..sizerMax = v
              ..sizerMin = spec.sizerMin > v ? v : spec.sizerMin;
          }),
        ),
      ],
      _WidthMode.autoFit => [
        SliderControl(
          label: 'fit sampleSize',
          value: spec.sampleSize.toDouble(),
          min: 1,
          max: 100,
          divisions: 99,
          onChanged: (v) => _update(() => spec.sampleSize = v.round()),
        ),
        SliderControl(
          label: 'fit padding',
          value: spec.padding,
          min: 0,
          max: 48,
          divisions: 12,
          onChanged: (v) => _update(() => spec.padding = v),
        ),
      ],
    };
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _page(context),
  );

  Widget _page(BuildContext context) => GalleryPage(
    title: 'Column widths & resizing',
    description:
        'Each column picks an MzColumnWidth: fixed pixels, flex (shares '
        'the free width, clamped to min / max), percent (a fraction of the '
        'body width), resizable (the app keeps the width a header drag ends '
        'with) or fit (the table sizes it to its sampled cells). Pick a '
        'column, change its mode, then resize the window or drag a header '
        'edge (only resizable and fit columns have handles). Double-click '
        'a handle to auto-fit that column. Try pushAndPull, the column '
        'vicinity (grab anywhere along the edge) and a wider handle.',
    table: TableWithReadout(
      listenable: data,
      readout: _widthsText,
      table: MzTable(
        delegate: data.rows,
        columns: data.columns,
        columnHiding: columnHiding,
        pinning: tablePinning,
        controller: controller,
        sorting: data.sorting,
        columnMenu: const MzColumnMenu(),
        columnResizing: _resizeEnabled
            ? MzColumnResizing(
                onResize: _onResize,
                behavior: _behavior,
                vicinity: _vicinity,
                theme: _resize,
              )
            : null,
      ),
    ),
    controls: [
      ControlSection(
        title: 'Column width',
        children: [
          ChoiceControl<String>(
            label: 'Column',
            value: _editing,
            options: {for (final d in _defs) d.id: d.title},
            onChanged: (v) => setState(() => _editing = v),
          ),
          ChoiceControl<_WidthMode>(
            label: 'Width',
            help: 'MzColumn.width',
            value: _spec.mode,
            options: {for (final m in _WidthMode.values) m: m.label},
            onChanged: (v) => _update(() => _spec.mode = v),
          ),
          ..._modeControls(),
          SwitchControl(
            label: 'Resizable',
            help: 'MzColumnAction.resize (sizer widths only)',
            value: _spec.resizable,
            onChanged: (v) => _update(() => _spec.resizable = v),
          ),
        ],
      ),
      const ControlSection(
        title: 'Live widths',
        children: [
          HintControl(
            'The widths under the table are the columns solved at its width '
            '(MzColumnPlan.solve). Right-click a header: "Auto-fit all '
            'columns" and "Size columns to fit" report one MzColumnResizeEnd '
            '(reason fit) that the page applies.',
          ),
        ],
      ),
      ControlSection(
        title: 'Resizing (MzColumnResizing)',
        children: [
          SwitchControl(
            label: 'Resizing enabled',
            help: 'MzTable.columnResizing (off: null)',
            value: _resizeEnabled,
            onChanged: (v) => setState(() => _resizeEnabled = v),
          ),
          ChoiceControl<MzResizeBehavior>(
            label: 'Behavior',
            help: 'MzColumnResizeThemeData.behavior',
            value: _behavior,
            options: {for (final b in MzResizeBehavior.values) b: b.name},
            onChanged: (v) => setState(() => _behavior = v),
          ),
          ChoiceControl<MzResizeVicinity>(
            label: 'Vicinity',
            help: 'MzColumnResizeThemeData.vicinity',
            value: _vicinity,
            options: {for (final v in MzResizeVicinity.values) v: v.name},
            onChanged: (v) => setState(() => _vicinity = v),
          ),
          SliderControl(
            label: 'handleWidth',
            value: _handleWidth,
            min: 4,
            max: 32,
            divisions: 14,
            onChanged: (v) => setState(() => _handleWidth = v),
          ),
          SwitchControl(
            label: 'Drag indicator line',
            help: 'MzColumnResizeThemeData.indicator (tokens.primary)',
            value: _indicator,
            onChanged: (v) => setState(() => _indicator = v),
          ),
        ],
      ),
    ],
  );
}
