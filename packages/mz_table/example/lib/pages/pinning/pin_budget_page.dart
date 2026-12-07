import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/pages/pinning/pin_readout.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// Caps the width of the pinned regions; pinned columns beyond the cap
/// are released one by one, in a configurable order.
class PinBudgetPage extends StatefulWidget {
  const PinBudgetPage({super.key});

  @override
  State<PinBudgetPage> createState() => _PinBudgetPageState();
}

/// One limit of the budget as the controls edit it.
class _Limit {
  _Limit({required this.enabled, required this.fraction, this.pixels = 400});

  bool enabled;

  /// Whether the limit is [MzPinExtent.fraction] (else pixels).
  bool fraction;
  double pixels;
  double share = 0.4;

  MzPinExtent? get extent => !enabled
      ? null
      : fraction
      ? MzPinExtent.fraction(share)
      : MzPinExtent.pixels(pixels);

  String get code => !enabled
      ? 'null'
      : fraction
      ? 'MzPinExtent.fraction(${share.toStringAsFixed(2)})'
      : 'MzPinExtent.pixels(${pixels.round()})';
}

class _PinBudgetPageState extends State<PinBudgetPage> with EmployeeTableData {
  final _maxLeading = _Limit(enabled: false, fraction: true);
  final _maxTrailing = _Limit(enabled: false, fraction: false, pixels: 220);
  final _minBody = _Limit(enabled: true, fraction: false, pixels: 300);
  var _order = _Order.trailingFirst;
  var _keepOutermost = true;
  var _rtl = false;

  static const _leading = ['id', 'name', 'email', 'department', 'role'];
  static const _trailing = ['rating', 'active', 'remote'];

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => [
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
    columns.utilization(),
    columns.projects(),
    columns.bio(),
    columns.rating(),
    columns.active(),
    columns.remote(),
  ];

  /// Pins set by id on the page's columns.
  @override
  void didCreateData() => data.setColumnPins({
    for (final id in _leading) id: MzColumnPin.leading,
    for (final id in _trailing) id: MzColumnPin.trailing,
  });

  bool _budgetOn = true;

  MzPinBudget? get _budget => !_budgetOn
      ? null
      : MzPinBudget(
          maxLeading: _maxLeading.extent,
          maxTrailing: _maxTrailing.extent,
          minBody: _minBody.extent,
          order: _order.order,
          keepOutermost: _keepOutermost,
        );

  void _edit(VoidCallback change) => setState(() {
    change();
    _budgetOn = true;
  });

  List<Widget> _limitControls(String name, _Limit limit) => [
    SwitchControl(
      label: name,
      help: 'MzPinBudget.$name: ${limit.code}',
      value: limit.enabled,
      onChanged: (v) => _edit(() => limit.enabled = v),
    ),
    if (limit.enabled)
      ChoiceControl<bool>(
        label: '$name unit',
        value: limit.fraction,
        options: const {
          false: 'MzPinExtent.pixels',
          true: 'MzPinExtent.fraction',
        },
        onChanged: (v) => _edit(() => limit.fraction = v),
      ),
    // One slider that stays mounted (disabled while the limit is off): a
    // Material Slider adds an overlay entry, and mounting one moves the
    // web semantics tree under the focused switch, which drops its focus.
    if (limit.fraction)
      SliderControl(
        id: name,
        label: '$name fraction',
        value: limit.share,
        min: 0,
        max: 1,
        divisions: 20,
        format: (v) => '${(v * 100).round()} % of the viewport',
        onChanged: limit.enabled ? (v) => _edit(() => limit.share = v) : null,
      )
    else
      SliderControl(
        id: name,
        label: '$name pixels',
        value: limit.pixels,
        min: 0,
        max: 1200,
        divisions: 48,
        format: (v) => '${v.round()} px',
        onChanged: limit.enabled ? (v) => _edit(() => limit.pixels = v) : null,
      ),
  ];

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _buildPage(context),
  );

  Widget _buildPage(BuildContext context) {
    final report = PinReport(
      data.columns,
      pinning: MzTablePinning(budget: _budget),
    );
    return GalleryPage(
      title: 'Pin budget',
      description:
          'Five columns are pinned leading (ID to Role) and three trailing '
          '(Rating, Active, Remote): far too wide for a narrow window. '
          'MzPinBudget (MzTablePinning.budget) releases pins '
          'by width: as the window narrows, pinned columns that no longer '
          'fit are released one by one, and pinned again as it widens. '
          'minBody keeps room for the scrolling body; maxLeading and '
          'maxTrailing cap each side. The order picks which column goes '
          'next (by default the trailing side, innermost first: the right '
          'side in a left-to-right table, the left side in a right-to-left '
          'one). A released column scrolls like any other, so the '
          'scrolling body always stays visible. Resize the window and '
          'scroll sideways; the read-out shows which pins are kept and '
          'which were released.',
      table: TableWithReadout(
        listenable: data,
        readout: (width) {
          final demoted = report.demoted(width);
          return [
            report.describe(width),
            'released: ${demoted.isEmpty ? '-' : demoted.join(', ')}',
          ].join('\n');
        },
        table: Directionality(
          textDirection: _rtl ? TextDirection.rtl : TextDirection.ltr,
          child: MzTable(
            delegate: data.rows,
            columns: data.columns,
            columnHiding: columnHiding,
            pinning: MzTablePinning(
              budget: _budget,
              onPinChanged: data.onPinChanged,
            ),
            controller: controller,
            sorting: data.sorting,
            columnResizing: columnResizing,
          ),
        ),
      ),
      controls: [
        ControlSection(
          title: 'Budget',
          children: [
            ..._limitControls('maxLeading', _maxLeading),
            ..._limitControls('maxTrailing', _maxTrailing),
            ..._limitControls('minBody', _minBody),
            ChoiceControl<_Order>(
              label: 'Release order',
              help: 'MzPinBudget.order: ${_order.code}',
              value: _order,
              options: {for (final o in _Order.values) o: o.label},
              onChanged: (v) => _edit(() => _order = v),
            ),
            SwitchControl(
              label: 'Keep outermost pinned',
              help: 'MzPinBudget.keepOutermost: $_keepOutermost',
              value: _keepOutermost,
              onChanged: (v) => _edit(() => _keepOutermost = v),
            ),
            SwitchControl(
              label: 'Right-to-left',
              help: 'Directionality(textDirection: TextDirection.rtl)',
              value: _rtl,
              onChanged: (v) => setState(() => _rtl = v),
            ),
            ActionsControl(
              actions: {
                'No budget (budget: null)': () => setState(() {
                  _maxLeading.enabled = false;
                  _maxTrailing.enabled = false;
                  _minBody.enabled = false;
                  _budgetOn = false;
                }),
              },
            ),
            const HintControl(
              "With 'Keep outermost pinned', a region's outermost column "
              'stays pinned even when it alone exceeds its budget.',
            ),
          ],
        ),
      ],
    );
  }
}

/// The release orders the page offers.
enum _Order {
  trailingFirst(
    'trailing first',
    'MzPinReleaseOrder.trailingFirst()',
    MzPinReleaseOrder.trailingFirst(),
  ),
  leadingFirst(
    'leading first',
    'MzPinReleaseOrder.leadingFirst()',
    MzPinReleaseOrder.leadingFirst(),
  ),
  priority(
    'Email, then Rating first',
    "MzPinReleaseOrder.priority(['email', 'rating'])",
    MzPinReleaseOrder.priority(['email', 'rating']),
  );

  const _Order(this.label, this.code, this.order);

  final String label;
  final String code;
  final MzPinReleaseOrder order;
}
