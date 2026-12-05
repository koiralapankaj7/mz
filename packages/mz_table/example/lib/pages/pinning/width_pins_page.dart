import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/pages/pinning/pin_readout.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// Pins that apply only while the table is wide enough.
class WidthPinsPage extends StatefulWidget {
  const WidthPinsPage({super.key});

  @override
  State<WidthPinsPage> createState() => _WidthPinsPageState();
}

class _WidthPinsPageState extends State<WidthPinsPage> with EmployeeTableData {
  double _boxWidth = 1100;
  double _threshold = 800;
  double _scrolledPastThreshold = 600;
  bool _scrolledPastFallback = true;

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => [
    columns.id(),
    columns.name(),
    columns.email(),
    columns.department(),
    columns.role(),
    columns.level(),
    columns.city(),
    columns.country(),
    columns.startDate(),
    columns.salary(),
    columns.rating(),
    columns.active(),
  ];

  bool _wide(double width) => width >= _threshold;

  /// The pin the app picks for column [id] in a table [width] wide.
  MzColumnPin _pinOf(Object id, double width) => switch (id) {
    'id' => _wide(width) ? MzColumnPin.leading : MzColumnPin.none,
    'name' =>
      _wide(width)
          ? MzColumnPin.leading
          : _scrolledPastFallback
          ? MzColumnPin.leadingWhenScrolledPast
          : MzColumnPin.none,
    'department' =>
      width >= _scrolledPastThreshold
          ? MzColumnPin.leadingWhenScrolledPast
          : MzColumnPin.none,
    'active' => _wide(width) ? MzColumnPin.trailing : MzColumnPin.none,
    _ => MzColumnPin.none,
  };

  List<MzColumnNode>? _shown;
  Object? _shownPins;

  /// The columns with the pins picked for [width]: a new list only when a
  /// pin changes, so the table keeps its columns while the width moves.
  List<MzColumnNode> _columnsAt(double width) {
    final pins = [for (final id in _ids) _pinOf(id, width)];
    final shown = _shown;
    if (shown != null && _samePins(pins)) return shown;
    _shownPins = pins;
    return _shown = [
      for (final node in data.columns)
        if (node case final MzColumn column)
          column.copyWith(pin: _pinOf(column.id, width))
        else
          node,
    ];
  }

  static const _ids = ['id', 'name', 'department', 'active'];

  bool _samePins(List<MzColumnPin> pins) {
    final old = _shownPins;
    if (old is! List<MzColumnPin>) return false;
    for (var i = 0; i < pins.length; i++) {
      if (old[i] != pins[i]) return false;
    }
    return true;
  }

  void _edit(VoidCallback change) => setState(change);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _buildPage(context),
  );

  Widget _buildPage(BuildContext context) {
    final fallback = _scrolledPastFallback ? 'leadingWhenScrolledPast' : 'none';
    return GalleryPage(
      title: 'Pins by table width',
      description:
          "A pin that depends on the width is the app's choice of "
          'MzColumn.pin: here a LayoutBuilder picks each pin from the '
          'table width. ID and Name pin leading and Active pins trailing '
          'only while the table is at least the threshold wide; below it '
          'ID and Active scroll and Name is pinned once scrolled past. '
          'Department is pinned once scrolled past on wide tables and '
          'scrolls on narrow ones. (To release pins that do not fit, '
          'MzTablePinning.budget does it for you.) Drag "Table box width" '
          'across the thresholds (or resize the window) and watch the pins '
          'switch.',
      // The table and its read-out from one width and one set of columns.
      table: LayoutBuilder(
        builder: (context, constraints) {
          final width = math.min(_boxWidth, constraints.maxWidth);
          final state = _wide(width) ? 'ON' : 'OFF';
          final shown = _columnsAt(width);
          final report = PinReport(shown);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: SizedBox(
                  width: width,
                  child: MzTable(
                    delegate: data.rows,
                    columns: shown,
                    controller: controller,
                    sorting: data.sorting,
                    columnResizing: columnResizing,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: (constraints.maxHeight * 0.4).clamp(64.0, 180.0),
                  ),
                  child: SingleChildScrollView(
                    child: ReadoutControl(
                      listenable: data,
                      text: () =>
                          'pins $state (${width.round()} vs '
                          '${_threshold.round()})\n${report.describe(width)}',
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
      controls: [
        ControlSection(
          title: 'Width',
          children: [
            SliderControl(
              label: 'Table box width',
              value: _boxWidth,
              min: 320,
              max: 1600,
              divisions: 64,
              format: (v) => '${v.round()} px (capped by the window)',
              onChanged: (v) => setState(() => _boxWidth = v),
            ),
            SliderControl(
              label: 'Pin threshold',
              value: _threshold,
              min: 300,
              max: 1500,
              divisions: 48,
              format: (v) => 'width >= ${v.round()}',
              onChanged: (v) => _edit(() => _threshold = v),
            ),
            SliderControl(
              label: 'Scrolled-past threshold (Department)',
              value: _scrolledPastThreshold,
              min: 300,
              max: 1500,
              divisions: 48,
              format: (v) => 'width >= ${v.round()}',
              onChanged: (v) => _edit(() => _scrolledPastThreshold = v),
            ),
            SwitchControl(
              label: 'Name pinned once scrolled past when narrow',
              help: 'narrow: MzColumnPin.$fallback',
              value: _scrolledPastFallback,
              onChanged: (v) => _edit(() => _scrolledPastFallback = v),
            ),
          ],
        ),
        const ControlSection(
          title: 'Pins',
          children: [
            HintControl(
              'id, active: leading / trailing when width >= threshold, '
              'else none\n'
              'name: leading when wide, else leadingWhenScrolledPast (or '
              'none)\n'
              'department: leadingWhenScrolledPast when width >= '
              'its threshold, else none\n'
              'Picked in a LayoutBuilder and given as MzColumn.pin '
              '(column.copyWith(pin: ...)).',
            ),
          ],
        ),
      ],
    );
  }
}
