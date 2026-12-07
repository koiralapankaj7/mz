import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/data/index_table_data.dart';
import 'package:mz_table_example/pages/pinning/pin_readout.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// Pin any column to the leading or trailing edge, with the pin shadow and
/// the pinned-section divider.
class PinSidesPage extends StatefulWidget {
  const PinSidesPage({super.key});

  @override
  State<PinSidesPage> createState() => _PinSidesPageState();
}

/// The three static pin choices of the chooser.
enum _Side {
  leading('Leading', MzColumnPin.leading),
  none('None', MzColumnPin.none),
  trailing('Trailing', MzColumnPin.trailing);

  const _Side(this.label, this.policy);

  final String label;
  final MzColumnPin policy;

  static _Side of(MzColumnPin pin) => switch (pin) {
    MzColumnPin.leading ||
    MzColumnPin.leadingWhenScrolledPast ||
    MzColumnPin.leadingScrollArea => leading,
    MzColumnPin.trailing ||
    MzColumnPin.trailingWhenScrolledPast ||
    MzColumnPin.trailingScrollArea => trailing,
    MzColumnPin.none => none,
  };
}

class _PinSidesPageState extends State<PinSidesPage> with EmployeeTableData {
  final Map<Object, _Side> _sides = {};
  bool _shadow = true;
  double _shadowWidth = 6;
  double _appearDistance = 12;
  double _shadowOpacity = 0.2;
  bool _divider = true;
  double _dividerWidth = 2;
  bool _dividerPrimary = false;

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => [
    // Initial pins come from the column definitions.
    columns.id(pin: MzColumnPin.leading),
    columns.name(pin: MzColumnPin.leading),
    columns.email(),
    columns.department(),
    columns.role(),
    columns.level(),
    columns.city(),
    columns.country(),
    columns.startDate(),
    columns.salary(),
    columns.bonus(),
    columns.rating(),
    columns.utilization(),
    columns.projects(),
    columns.remote(),
    columns.bio(),
    columns.column(
      MzColumn(
        id: 'status',
        title: 'Status',
        width: columns.width('status', 96),
        pin: MzColumnPin.trailing,
      ),
      text: (e) => e.active ? 'Active' : 'Inactive',
    ),
  ];

  /// The sides come from the column definitions, known from the start.
  @override
  void didCreateData() => _syncSides();

  /// Reads each column's pin back from the page's columns.
  void _syncSides() {
    for (final column in data.leaves.toList()) {
      _sides[column.id] = _Side.of(column.pin);
    }
  }

  void _setSide(Object id, _Side side) {
    data.setColumnPins({id: side.policy});
    setState(() => _sides[id] = side);
  }

  /// Every column to [policy]; null gives each its definition's pin.
  void _setAll(MzColumnPin? policy) {
    final defined = {
      for (final c in mzLeaves(buildColumns(columns))) c.id: c.pin,
    };
    data.setColumnPins({
      for (final c in data.leaves)
        c.id: policy ?? defined[c.id] ?? MzColumnPin.none,
    });
    setState(_syncSides);
  }

  MzTableThemeData _style(BuildContext context) {
    final colors = MzTableTokens.of(context).colors;
    final base = MzTableTheme.of(context).border;
    final pinned = BorderSide(
      color: _dividerPrimary ? colors.primary : colors.outline,
      width: _dividerWidth,
    );
    return MzTableThemeData(
      border: MzTableBorder(
        column: base?.column,
        row: base?.row,
        header: base?.header,
        footer: base?.footer,
        skipFirst: base?.skipFirst ?? false,
        pinned: _divider ? pinned : null,
      ),
      pinTheme: MzTablePinThemeData(
        shadow: MzPinShadow(
          color: colors.shadow.withValues(alpha: _shadow ? _shadowOpacity : 0),
          width: _shadowWidth,
          appearDistance: _appearDistance,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _buildPage(context),
  );

  Widget _buildPage(BuildContext context) {
    final report = PinReport(data.columns, pinning: tablePinning);
    return GalleryPage(
      title: 'Leading & trailing pins',
      description:
          'Pinned columns stay outside the horizontal scroll: leading ones '
          'at the start edge, trailing ones at the end edge. ID and Name '
          'start leading-pinned and Status trailing-pinned from their '
          'column definitions (MzColumn.pin); change any column with the '
          'choosers on the right (data.setColumnPins). Scroll the '
          'table sideways: body cells slide under the pins, the pin shadow '
          'fades in over the first pixels of scroll and the pinned divider '
          'marks the section edge. Tune both below.',
      table: TableWithReadout(
        listenable: data,
        readout: report.describe,
        table: MzTableTheme.merge(
          data: _style(context),
          child: MzTable(
            delegate: data.rows,
            columns: data.columns,
            columnHiding: columnHiding,
            pinning: tablePinning,
            controller: controller,
            sorting: data.sorting,
            columnResizing: columnResizing,
          ),
        ),
      ),
      controls: [
        ControlSection(
          title: 'All columns',
          children: [
            ActionsControl(
              actions: {
                'Reset to definitions': () => _setAll(null),
                'Unpin all': () => _setAll(MzColumnPin.none),
              },
            ),
          ],
        ),
        ControlSection(
          title: 'Pin shadow',
          children: [
            SwitchControl(
              label: 'Pin shadow',
              help: 'MzTablePinThemeData.shadow: MzPinShadow(color: tokens)',
              value: _shadow,
              onChanged: (v) => setState(() => _shadow = v),
            ),
            SliderControl(
              label: 'MzPinShadow.width',
              value: _shadowWidth,
              min: 1,
              max: 32,
              divisions: 31,
              onChanged: (v) => setState(() => _shadowWidth = v),
            ),
            SliderControl(
              label: 'MzPinShadow.appearDistance',
              value: _appearDistance,
              min: 1,
              max: 200,
              onChanged: (v) => setState(() => _appearDistance = v),
            ),
            SliderControl(
              label: 'Shadow opacity (tokens.shadow)',
              value: _shadowOpacity,
              min: 0.05,
              max: 0.6,
              format: (v) => '${(v * 100).round()} %',
              onChanged: (v) => setState(() => _shadowOpacity = v),
            ),
          ],
        ),
        ControlSection(
          title: 'Pinned divider',
          children: [
            SwitchControl(
              label: 'Divider at pinned edges',
              help: 'MzTableThemeData.border: MzTableBorder(pinned: ...)',
              value: _divider,
              onChanged: (v) => setState(() => _divider = v),
            ),
            SwitchControl(
              label: 'Primary colour',
              help: 'tokens.primary instead of tokens.outline',
              value: _dividerPrimary,
              onChanged: (v) => setState(() => _dividerPrimary = v),
            ),
            SliderControl(
              label: 'Divider width',
              value: _dividerWidth,
              min: 1,
              max: 4,
              divisions: 3,
              onChanged: (v) => setState(() => _dividerWidth = v),
            ),
          ],
        ),
        ControlSection(
          title: 'Pin per column',
          children: [
            const HintControl(
              'data.setColumnPins({id: MzColumnPin.leading / .none / '
              ".trailing}): the column's MzColumn.pin.",
            ),
            for (final column in data.leaves.toList())
              ChoiceControl<_Side>(
                label: column.label,
                value: _sides[column.id] ?? _Side.none,
                options: {for (final s in _Side.values) s: s.label},
                onChanged: (side) => _setSide(column.id, side),
              ),
          ],
        ),
      ],
    );
  }
}
