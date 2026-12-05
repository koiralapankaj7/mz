import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// Conditional formatting ([MzColumn.cellFormat]): per-cell background,
/// text colour and style from the row's values, with rules and
/// thresholds to play with.
class ConditionalFormattingPage extends StatefulWidget {
  const ConditionalFormattingPage({super.key});

  @override
  State<ConditionalFormattingPage> createState() =>
      _ConditionalFormattingPageState();
}

class _ConditionalFormattingPageState extends State<ConditionalFormattingPage>
    with EmployeeTableData {
  bool _salaryBands = true;
  double _lowSalary = 70000;
  double _highSalary = 110000;
  bool _ratingHeat = true;
  bool _greyInactive = true;
  bool _bandDelta = true;
  bool _overbooked = true;
  double _overbookedAt = 0.85;
  bool _bonusBold = true;
  double _bonusAt = 15;
  double _alpha = 0.22;

  /// Midpoint of an employee's salary band (the sample's level base
  /// plus half its spread).
  static double _bandMid(Employee e) => 52000 + e.level.index * 18000 + 15000;

  static double _delta(Employee e) => e.salary - _bandMid(e);

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) {
    final colors = columns.colors;
    final rules = _Rules(state: this, colors: colors);
    MzCellStyle? Function(int row) format(
      MzCellStyle? Function(Employee e) rule,
    ) =>
        (row) => switch (columns.item(row)) {
          final e? => rule(e),
          null => null,
        };
    final base = format(rules.base);
    return [
      columns.column(
        MzColumn(
          id: 'id',
          title: 'ID',
          width: columns.width('id', 72, min: 48),
          cellFormat: base,
          type: MzColumnType.number(value: columns.cell((e) => e.id)),
        ),
        value: (e) => e.id,
      ),
      columns.column(
        MzColumn(
          id: 'name',
          title: 'Name',
          width: columns.width('name', 180),
          cellFormat: base,
        ),
        text: (e) => e.name,
      ),
      columns.column(
        MzColumn(
          id: 'level',
          title: 'Level',
          width: columns.width('level', 110),
          cellFormat: base,
          type: MzColumnType.choice<Level>(
            value: columns.cell((e) => e.level),
            options: Level.values,
            labelOf: (level) => level.label,
          ),
        ),
        value: (e) => e.level.label,
      ),
      columns.column(
        MzColumn(
          id: 'salary',
          title: 'Salary',
          width: columns.width('salary', 130),
          cellFormat: format(rules.salary),
          type: MzColumnType.number(
            value: columns.cell((e) => e.salary),
            decimals: 0,
          ),
        ),
        value: (e) => e.salary,
      ),
      columns.column(
        MzColumn(
          id: 'delta',
          title: 'vs. band mid',
          width: columns.width('delta', 130),
          cellFormat: format(rules.delta),
          type: MzColumnType.number(
            value: columns.cell(_delta),
            format: (v) => '${v > 0 ? '+' : ''}${v.toStringAsFixed(0)}',
          ),
        ),
        value: _delta,
      ),
      columns.column(
        MzColumn(
          id: 'bonus',
          title: 'Bonus %',
          width: columns.width('bonus', 100),
          cellFormat: format(rules.bonus),
          type: MzColumnType.number(
            value: columns.cell((e) => e.bonus),
            decimals: 1,
          ),
        ),
        value: (e) => e.bonus,
      ),
      columns.column(
        MzColumn(
          id: 'rating',
          title: 'Rating',
          width: columns.width('rating', 110),
          cellStyle: const MzCellStyle(alignment: AlignmentDirectional.center),
          cellFormat: format(rules.rating),
        ),
        value: (e) => e.rating,
      ),
      columns.column(
        MzColumn(
          id: 'utilization',
          title: 'Utilization',
          width: columns.width('utilization', 120),
          numeric: true,
          format: (v) => v is num ? '${(v * 100).round()} %' : '',
          cellFormat: format(rules.utilization),
        ),
        value: (e) => e.utilization,
      ),
      columns.column(
        MzColumn(
          id: 'active',
          title: 'Active',
          width: columns.width('active', 80),
          cellStyle: const MzCellStyle(alignment: AlignmentDirectional.center),
          cellFormat: base,
        ),
        value: (e) => e.active,
        text: (e) => e.active ? 'Yes' : 'No',
      ),
      columns.column(
        MzColumn(
          id: 'city',
          title: 'City',
          width: columns.width('city', 130),
          cellFormat: base,
        ),
        text: (e) => e.city,
      ),
    ];
  }

  /// Applies [change] and rebuilds the columns, so every visible cell
  /// re-evaluates its format.
  void _update(VoidCallback change) {
    setState(() {
      change();
      data.columns = buildColumns(columns);
    });
  }

  String _money(double v) => '${(v / 1000).round()}k';

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _page(context),
  );

  Widget _page(BuildContext context) => GalleryPage(
    title: 'Conditional formatting',
    description:
        'MzColumn.cellFormat returns an MzCellStyle.from(background:, '
        'textColor:, textStyle: ) per painted cell from its row index, or null '
        'for none: no widget per cell. Colours here come from MzTableTokens '
        'tokens (success, warning, error, surfaceVariant, onSurface) with '
        'an alpha, so they follow the light / dark theme and brand. Toggle '
        'each rule, drag the thresholds and the tint opacity, sort a '
        'column (the formats follow the rows). Rule changes rebuild the '
        'columns (new column objects through MzTable.columns).',
    table: MzTable(
      delegate: data.rows,
      columns: data.columns,
      columnHiding: columnHiding,
      pinning: tablePinning,
      controller: controller,
      sorting: data.sorting,
    ),
    controls: [
      ControlSection(
        title: 'Salary bands',
        children: [
          SwitchControl(
            label: 'Low / high salary fill',
            help: 'background: error / success tint',
            value: _salaryBands,
            onChanged: (v) => _update(() => _salaryBands = v),
          ),
          SliderControl(
            label: 'Low below',
            value: _lowSalary,
            min: 50000,
            max: 100000,
            divisions: 10,
            format: _money,
            onChanged: (v) => _update(() => _lowSalary = v),
          ),
          SliderControl(
            label: 'High above',
            value: _highSalary,
            min: 80000,
            max: 150000,
            divisions: 14,
            format: _money,
            onChanged: (v) => _update(() => _highSalary = v),
          ),
          SwitchControl(
            label: 'Negative / positive vs. band',
            help: 'textColor: error below 0, success above',
            value: _bandDelta,
            onChanged: (v) => _update(() => _bandDelta = v),
          ),
        ],
      ),
      ControlSection(
        title: 'Heat and thresholds',
        children: [
          SwitchControl(
            label: 'Rating heat colours',
            help: 'background: error → warning → success by rating',
            value: _ratingHeat,
            onChanged: (v) => _update(() => _ratingHeat = v),
          ),
          SwitchControl(
            label: 'Overbooked utilization',
            help: 'background: warning tint + bold text',
            value: _overbooked,
            onChanged: (v) => _update(() => _overbooked = v),
          ),
          SliderControl(
            label: 'Overbooked at',
            value: _overbookedAt,
            min: 0.5,
            max: 1,
            divisions: 10,
            format: (v) => '${(v * 100).round()} %',
            onChanged: (v) => _update(() => _overbookedAt = v),
          ),
          SwitchControl(
            label: 'Bold bonus over threshold',
            help: 'textStyle: bold, textColor: warning',
            value: _bonusBold,
            onChanged: (v) => _update(() => _bonusBold = v),
          ),
          SliderControl(
            label: 'Bonus over',
            value: _bonusAt,
            min: 0,
            max: 20,
            divisions: 20,
            format: (v) => '${v.round()} %',
            onChanged: (v) => _update(() => _bonusAt = v),
          ),
        ],
      ),
      ControlSection(
        title: 'Rows',
        children: [
          SwitchControl(
            label: 'Grey out inactive employees',
            help: 'textColor: onSurface at 40 %, background: surfaceVariant',
            value: _greyInactive,
            onChanged: (v) => _update(() => _greyInactive = v),
          ),
          SliderControl(
            label: 'Tint opacity',
            value: _alpha,
            min: 0.08,
            max: 0.6,
            divisions: 13,
            format: (v) => '${(v * 100).round()} %',
            onChanged: (v) => _update(() => _alpha = v),
          ),
        ],
      ),
    ],
  );
}

/// The page's formatting rules as [MzColumn.cellFormat] callbacks, read
/// from the page state when a cell paints.
class _Rules {
  _Rules({required this.state, required this.colors});

  final _ConditionalFormattingPageState state;
  final MzTableColors colors;

  Color _tint(Color color) => color.withValues(alpha: state._alpha);

  /// Inactive rows: muted text on a surface-variant fill.
  MzCellStyle? base(Employee e) => state._greyInactive && !e.active
      ? MzCellStyle.from(
          background: colors.surfaceVariant,
          textStyle: (const TextStyle(fontStyle: FontStyle.italic))
              .copyWith(color: colors.onSurface.withValues(alpha: 0.4)),
        )
      : null;

  MzCellStyle? salary(Employee e) {
    if (base(e) case final inactive?) return inactive;
    if (!state._salaryBands) return null;
    if (e.salary < state._lowSalary) {
      return MzCellStyle.from(background: _tint(colors.error));
    }
    if (e.salary > state._highSalary) {
      return MzCellStyle.from(
        background: _tint(colors.success),
        textStyle: const TextStyle(fontWeight: FontWeight.w600),
      );
    }
    return null;
  }

  MzCellStyle? delta(Employee e) {
    if (base(e) case final inactive?) return inactive;
    if (!state._bandDelta) return null;
    final delta = _ConditionalFormattingPageState._delta(e);
    return MzCellStyle.from(
      textStyle: TextStyle(color: delta < 0 ? colors.error : colors.success),
    );
  }

  MzCellStyle? bonus(Employee e) {
    if (base(e) case final inactive?) return inactive;
    if (!state._bonusBold || e.bonus <= state._bonusAt) return null;
    return MzCellStyle.from(
      textStyle: (const TextStyle(fontWeight: FontWeight.bold))
          .copyWith(color: colors.warning),
    );
  }

  MzCellStyle? rating(Employee e) {
    if (base(e) case final inactive?) return inactive;
    if (!state._ratingHeat) return null;
    final t = (e.rating - 1) / 4;
    final heat = t < 0.5
        ? Color.lerp(colors.error, colors.warning, t * 2)!
        : Color.lerp(colors.warning, colors.success, (t - 0.5) * 2)!;
    return MzCellStyle.from(background: _tint(heat));
  }

  MzCellStyle? utilization(Employee e) {
    if (base(e) case final inactive?) return inactive;
    if (!state._overbooked || e.utilization < state._overbookedAt) {
      return null;
    }
    return MzCellStyle.from(
      background: _tint(colors.warning),
      textStyle: const TextStyle(fontWeight: FontWeight.bold),
    );
  }
}
