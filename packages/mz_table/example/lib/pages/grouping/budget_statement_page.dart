import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/index_table_data.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// A real-world financial statement, as budgeting and ERP tools show
/// one: a spreadsheet-style row-number column, the account columns
/// pinned (or scroll area) at the start, twelve months in collapsible quarter
/// bands (each with a quarter total), the year total, budget and
/// variance pinned at the end, accounts grouped by category with
/// subtotals, and a grand-totals footer. The pinned columns can be
/// tinted and the hovered column highlighted.
class BudgetStatementPage extends StatefulWidget {
  const BudgetStatementPage({super.key});

  @override
  State<BudgetStatementPage> createState() => _BudgetStatementPageState();
}

/// One general-ledger account and its monthly amounts (revenue positive,
/// costs negative).
class _Account {
  _Account(this.id, this.code, this.name, this.category, this.months)
    : budget = months.fold<double>(0, (a, b) => a + b) * 0.97;

  final int id;
  final String code;
  final String name;
  final String category;
  final List<double> months;
  final double budget;

  double get total => months.fold(0, (a, b) => a + b);
  double quarter(int q) =>
      months[q * 3] + months[q * 3 + 1] + months[q * 3 + 2];
  double get variance => total - budget;
}

const _monthNames = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// Accounts by category: (category, sign, [(code, name, monthly base)]).
const _chart = [
  (
    'Revenue',
    1,
    [
      ('4000', 'Contract revenue', 182000.0),
      ('4100', 'Change orders', 24000.0),
      ('4200', 'Service revenue', 31000.0),
      ('4300', 'Equipment rental income', 8600.0),
    ],
  ),
  (
    'Direct costs',
    -1,
    [
      ('5000', 'Labour', 74000.0),
      ('5100', 'Materials', 52000.0),
      ('5200', 'Subcontractors', 38000.0),
      ('5300', 'Equipment', 9100.0),
      ('5400', 'Site overhead', 6200.0),
    ],
  ),
  (
    'Operating expenses',
    -1,
    [
      ('6000', 'Salaries and benefits', 21000.0),
      ('6100', 'Rent and utilities', 7400.0),
      ('6200', 'Insurance', 3900.0),
      ('6300', 'Software and IT', 2600.0),
      ('6400', 'Travel', 1500.0),
      ('6500', 'Professional fees', 2200.0),
      ('6600', 'Marketing', 1800.0),
    ],
  ),
  (
    'Other',
    -1,
    [
      ('7000', 'Interest expense', 1200.0),
      ('7100', 'Depreciation', 4300.0),
      ('7200', 'Income tax provision', 9800.0),
    ],
  ),
];

/// The categories in statement order.
final List<String> _categories = [
  for (final (category, _, _) in _chart) category,
];

List<_Account> _accounts() {
  final random = math.Random(7);
  var id = 0;
  return [
    for (final (category, sign, accounts) in _chart)
      for (final (code, name, base) in accounts)
        _Account(id++, code, name, category, [
          for (var m = 0; m < 12; m++)
            sign *
                (base *
                        (1 +
                            0.15 * math.sin(m / 2) +
                            0.1 * (random.nextDouble() - 0.5)))
                    .roundToDouble(),
        ]),
  ];
}

/// Thousands separators, no decimals; negatives in parentheses, as
/// accountants write them.
String _money(Object? value) {
  if (value is! num) return '';
  final whole = value.abs().round().toString();
  final grouped = whole.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => ',',
  );
  return value < 0 ? '($grouped)' : grouped;
}

/// Where the account columns sit.
enum _Pins {
  pinned('Pinned (always fully shown)'),
  scrollArea('Scroll area (scroll inside their own region)');

  const _Pins(this.label);

  final String label;
}

class _BudgetStatementPageState extends State<BudgetStatementPage> {
  final _controller = MzTableController();

  /// The quarter bands the user folded, by group id.
  final Map<Object, bool> _folds = {};

  /// The accounts, grouped by category, and the page's columns: the
  /// hidden category column, the quarter bands as the user folded them.
  late final _data = IndexTableData<_Account>(
    items: _accounts(),
    keyOf: (a) => '${a.id}',
    columns: _columns(),
    groupBy: const ['category'],
  )..addListener(_changed);

  bool _rowNumbers = true;
  bool _tint = true;
  bool _hoverColumn = true;
  bool _totals = true;
  bool _budget = true;
  _Pins _pins = _Pins.pinned;

  /// The hover look of every column: the crosshair with the row's hover.
  MzColumnStyle? _hoverSpan;

  Color _errorColor = MzTableColors.neutral.error;
  late MzCellStyle _negative = MzCellStyle.from(
    textStyle: TextStyle(color: _errorColor),
  );

  void _changed() => setState(() {});

  @override
  void dispose() {
    _data.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _rebuildColumns() => setState(() {
    var columns = _columns();
    for (final MapEntry(:key, :value) in _folds.entries) {
      columns = MzColumnFoldChange(key, expanded: value).applyTo(columns);
    }
    _data.columns = columns;
  });

  void _onFoldChanged(MzColumnFoldChange change) {
    _folds[change.groupId] = change.expanded;
    _rebuildColumns();
  }

  MzColumnStyle? _columnSpan(Object column) => _hoverSpan;

  MzColumn _amount(
    String id,
    String title,
    double Function(_Account a) value, {
    MzColumnPin pin = MzColumnPin.none,
    MzColumnGroupShow groupShow = MzColumnGroupShow.always,
    TextStyle? style,
    double width = 104,
  }) => _column(
    MzColumn(
      id: id,
      title: title,
      width: MzColumnWidth.fixed(width),
      pin: pin,
      format: _money,
      aggregate: MzAggregate.sum,
      cellStyle: MzCellStyle.from(
        alignment: AlignmentDirectional.centerEnd,
        textStyle: style,
      ),
      headerStyle: const MzCellStyle(alignment: AlignmentDirectional.centerEnd),
      groupShow: groupShow,
      cellFormat: (row) => switch (_data.itemAt(row)) {
        final a? when value(a) < 0 => _negative,
        _ => null,
      },
    ),
    value: value,
  );

  /// [column] with its reads per account ([withItemReads]).
  MzColumn _column(
    MzColumn column, {
    String Function(_Account a)? text,
    Object? Function(_Account a)? value,
  }) => withItemReads<_Account>(
    // Late: the data's own columns are made as it is.
    (row) => _data.itemAt(row),
    column,
    text: text,
    value: value,
  );

  List<MzColumnNode> _columns() {
    final lead = _pins == _Pins.pinned
        ? MzColumnPin.leading
        : MzColumnPin.leadingScrollArea;
    const bold = TextStyle(fontWeight: FontWeight.w600);
    return [
      if (_rowNumbers) MzColumn.rowNumber(),
      _column(
        MzColumn(
          id: 'code',
          title: 'Account',
          width: const MzColumnWidth.fixed(84),
          pin: lead,
        ),
        text: (a) => a.code,
      ),
      _column(
        MzColumn(
          id: 'name',
          title: 'Description',
          width: const MzColumnWidth.fixed(200),
          pin: lead,
        ),
        text: (a) => a.name,
      ),
      _column(
        MzColumn(
          id: 'category',
          title: 'Category',
          width: const MzColumnWidth.fixed(150),
          hidden: true,
          format: (v) => v is int ? _categories[v] : '',
        ),
        // Groups sort by the chart's order (revenue first), shown by name.
        value: (a) => _categories.indexOf(a.category),
        text: (a) => a.category,
      ),
      for (var q = 0; q < 4; q++)
        MzColumnGroup(
          id: 'q$q',
          label: 'Q${q + 1} 2026',
          collapsible: true,
          children: [
            for (var m = q * 3; m < q * 3 + 3; m++)
              _amount(
                'm$m',
                _monthNames[m],
                (a) => a.months[m],
                groupShow: MzColumnGroupShow.open,
              ),
            _amount('q${q}t', 'Q${q + 1}', (a) => a.quarter(q), style: bold),
          ],
        ),
      _amount(
        'total',
        'FY 2026',
        (a) => a.total,
        pin: MzColumnPin.trailing,
        style: bold,
        width: 116,
      ),
      if (_budget) ...[
        _amount(
          'budget',
          'Budget',
          (a) => a.budget,
          pin: MzColumnPin.trailing,
          width: 116,
        ),
        _amount(
          'variance',
          'Variance',
          (a) => a.variance,
          pin: MzColumnPin.trailing,
        ),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final colors = MzTableTokens.of(context).colors;
    if (colors.error != _errorColor) {
      _errorColor = colors.error;
      _negative = MzCellStyle.from(textStyle: TextStyle(color: _errorColor));
    }
    _hoverSpan = _hoverColumn
        ? MzColumnStyle(
            decoration: WidgetStateProperty.fromMap({
              WidgetState.hovered: MzRowDecoration(
                color: colors.primary.withValues(alpha: 0.07),
              ),
            }),
          )
        : null;
    return GalleryPage(
      title: 'Real world: budget statement',
      description:
          'A financial statement as budgeting and ERP tools lay it out: '
          'spreadsheet row numbers, the account columns pinned at the '
          'start, twelve months in collapsible quarter bands (click a '
          "band's toggle to see just the quarter total), the year total, "
          'budget and variance pinned at the end, accounts grouped by '
          'category with subtotals (each amount column sums its group: '
          'MzColumn.aggregate, computed by the page), and a grand-totals '
          'footer. The pinned columns carry a tint, and the column under '
          'the mouse lights up with the row to form a crosshair '
          '(MzTableStyle.column: an MzColumnStyle with a hovered decoration).',
      table: MzTableTheme.merge(
        data: MzTableThemeData(
          pinTheme: MzTablePinThemeData(
            fill: _tint ? colors.surfaceVariant.withValues(alpha: 0.55) : null,
            shadow: const MzPinShadow(
              visibility: MzPinShadowVisibility.always,
              scrollArea: true,
            ),
          ),
        ),
        child: MzTable(
          delegate: _data.rows,
          columns: _data.columns,
          controller: _controller,
          // On a phone the pinned columns that do not fit scroll with the
          // body instead of overlapping.
          pinning: const MzTablePinning(
            budget: MzPinBudget(keepOutermost: false),
          ),
          header: MzTableHeader(onFoldChanged: _onFoldChanged),
          sorting: _data.sorting,
          grouping: _data.grouping(),
          style: MzTableStyle(column: _columnSpan),
          footer: _totals
              ? MzTableFooter.totals(
                  totals: _data.totals,
                  label: 'Net income',
                  labelColumn: 'name',
                )
              : null,
        ),
      ),
      controls: [
        ControlSection(
          title: 'Layout',
          children: [
            SwitchControl(
              label: 'Row numbers',
              help: 'MzColumn.rowNumber()',
              value: _rowNumbers,
              onChanged: (v) {
                _rowNumbers = v;
                _rebuildColumns();
              },
            ),
            ChoiceControl<_Pins>(
              label: 'Account columns',
              help: 'MzColumnPin.leading / leadingScrollArea',
              value: _pins,
              options: {for (final p in _Pins.values) p: p.label},
              onChanged: (v) {
                _pins = v;
                _rebuildColumns();
              },
            ),
            SwitchControl(
              label: 'Budget and variance',
              help: 'Trailing-pinned columns',
              value: _budget,
              onChanged: (v) {
                _budget = v;
                _rebuildColumns();
              },
            ),
            SwitchControl(
              label: 'Group by category',
              help: "MzTableGrouping(groupedColumns: ['category'])",
              value: _data.groupBy.isNotEmpty,
              onChanged: (v) =>
                  _data.groupBy = v ? const ['category'] : const [],
            ),
            SwitchControl(
              label: 'Grand-totals footer',
              help: "MzTableFooter.totals(labelColumn: 'name')",
              value: _totals,
              onChanged: (v) => setState(() => _totals = v),
            ),
          ],
        ),
        ControlSection(
          title: 'Look',
          children: [
            SwitchControl(
              label: 'Tint pinned columns',
              help: 'MzTablePinThemeData.fill',
              value: _tint,
              onChanged: (v) => setState(() => _tint = v),
            ),
            SwitchControl(
              label: 'Highlight the hovered column',
              help: '(i) => MzColumnStyle(decoration: {hovered: ...})',
              value: _hoverColumn,
              onChanged: (v) => setState(() => _hoverColumn = v),
            ),
          ],
        ),
      ],
    );
  }
}
