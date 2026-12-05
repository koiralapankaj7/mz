import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/pages/pinning/pin_readout.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// Columns in the middle of a wide table that scroll with the body, then
/// stick to an edge once scrolled past.
class ScrolledPastPinsPage extends StatefulWidget {
  const ScrolledPastPinsPage({super.key});

  @override
  State<ScrolledPastPinsPage> createState() => _ScrolledPastPinsPageState();
}

/// The scrolled-past choices of the chooser.
enum _ScrolledPast {
  none('Scrolls', MzColumnPin.none),
  leading('leadingWhenScrolledPast', MzColumnPin.leadingWhenScrolledPast),
  trailing('trailingWhenScrolledPast', MzColumnPin.trailingWhenScrolledPast);

  const _ScrolledPast(this.label, this.policy);

  final String label;
  final MzColumnPin policy;
}

class _ScrolledPastPinsPageState extends State<ScrolledPastPinsPage>
    with EmployeeTableData {
  bool _pinId = true;

  /// Columns offered in the chooser, with their starting choice.
  final Map<Object, _ScrolledPast> _pinned = {
    'department': _ScrolledPast.leading,
    'role': _ScrolledPast.none,
    'city': _ScrolledPast.leading,
    'salary': _ScrolledPast.none,
    'rating': _ScrolledPast.trailing,
    'utilization': _ScrolledPast.none,
    'remote': _ScrolledPast.trailing,
  };

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => [
    columns.id(pin: MzColumnPin.leading),
    columns.name(),
    columns.email(),
    columns.department(),
    columns.role(),
    columns.level(),
    columns.city(),
    columns.country(),
    columns.startDate(),
    columns.salary(),
    columns.bonus(),
    columns.projects(),
    columns.bio(),
    columns.rating(),
    columns.utilization(),
    columns.active(),
    columns.remote(),
  ];

  /// Pins set by id on the page's columns.
  @override
  void didCreateData() => data.setColumnPins({
    for (final MapEntry(:key, :value) in _pinned.entries) key: value.policy,
  });

  void _set(Object id, _ScrolledPast choice) {
    data.setColumnPins({id: choice.policy});
    setState(() => _pinned[id] = choice);
  }

  void _setAll(_ScrolledPast choice) {
    for (final id in _pinned.keys.toList()) {
      _set(id, choice);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _buildPage(context),
  );

  Widget _buildPage(BuildContext context) {
    final report = PinReport(data.columns, pinning: tablePinning);
    String title(Object id) => data.plan.columnById(id)?.label ?? '$id';
    return GalleryPage(
      title: 'Pinned once scrolled past',
      description:
          'A scrolled-past column lays out in the scrolling body like any '
          'other column, but once scrolling would carry it past an edge it '
          'stays pinned there (MzColumnPin.leadingWhenScrolledPast / '
          'trailingWhenScrolledPast): the '
          'horizontal sibling of a pinned sliver header. Scroll the table '
          'right: Department sticks at the start, next to the pinned ID, '
          'then City stacks beside it. Rating and Remote sit far right and '
          'stick at the end edge until you scroll to them. Change which '
          'columns stick with the choosers.',
      table: TableWithReadout(
        listenable: data,
        readout: report.describe,
        table: MzTable(
          delegate: data.rows,
          columns: data.columns,
          columnHiding: columnHiding,
          pinning: tablePinning,
          controller: controller,
          sorting: data.sorting,
          columnResizing: columnResizing,
        ),
      ),
      controls: [
        ControlSection(
          title: 'Leading pin',
          children: [
            SwitchControl(
              label: 'Pin ID to the leading edge',
              help:
                  'setPin("id", MzColumnPin.leading); scrolled-past '
                  'columns stack after it',
              value: _pinId,
              onChanged: (v) {
                data.setColumnPins({
                  'id': v ? MzColumnPin.leading : MzColumnPin.none,
                });
                setState(() => _pinId = v);
              },
            ),
          ],
        ),
        ControlSection(
          title: 'Scrolled-past columns',
          children: [
            const HintControl(
              'MzColumn.pin: MzColumnPin.leadingWhenScrolledPast'
              ' / .trailingWhenScrolledPast / .none. Several scrolled-past '
              'columns stack in column order.',
            ),
            for (final id in _pinned.keys)
              ChoiceControl<_ScrolledPast>(
                label: title(id),
                value: _pinned[id]!,
                options: {for (final s in _ScrolledPast.values) s: s.label},
                onChanged: (choice) => _set(id, choice),
              ),
            ActionsControl(
              actions: {
                'All leadingWhenScrolledPast': () =>
                    _setAll(_ScrolledPast.leading),
                'All trailingWhenScrolledPast': () =>
                    _setAll(_ScrolledPast.trailing),
                'None scrolled-past': () => _setAll(_ScrolledPast.none),
              },
            ),
          ],
        ),
        const ControlSection(
          title: 'Body',
          children: [
            HintControl(
              'Scrolled-past columns count in the body: they take scroll space '
              'and only paint stuck.',
            ),
          ],
        ),
      ],
    );
  }
}
