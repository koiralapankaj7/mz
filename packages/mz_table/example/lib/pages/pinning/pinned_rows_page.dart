import 'package:material_ui/material_ui.dart';
import 'package:mz_table/material.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/data/index_table_data.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/event_log.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// Rows pinned under the header (favourites, totals) and above the footer.
class PinnedRowsPage extends StatefulWidget {
  const PinnedRowsPage({super.key});

  @override
  State<PinnedRowsPage> createState() => _PinnedRowsPageState();
}

class _PinnedRowsPageState extends State<PinnedRowsPage>
    with EmployeeTableData {
  final _log = EventLog();
  final List<Employee> _top = [];
  final List<Employee> _bottom = [];
  bool _tapPins = true;
  bool _totalsTop = true;
  bool _averageBottom = true;
  bool _hidePinned = false;

  /// Ids of the summary rows, which are not employees.
  static const _totalsId = -1;
  static const _averageId = -2;

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => [
    columns.id(pin: MzColumnPin.leading),
    columns.name(pin: MzColumnPin.leading),
    columns.department(),
    columns.level(),
    columns.city(),
    columns.salary(),
    columns.bonus(),
    columns.rating(),
    columns.projects(),
    columns.active(),
  ];

  @override
  void dispose() {
    _log.dispose();
    super.dispose();
  }

  bool _isSummary(Employee e) => e.id < 0;

  /// The rows the table shows: the pins around the body.
  _PinnedRows? _rows;

  @override
  Employee? itemAt(int row) => _rows?.itemAt(row);

  /// A synthetic row: the shown employees' sums (or averages).
  Employee _summary({required bool average}) {
    final shown = data.shown;
    final n = shown.isEmpty ? 1 : shown.length;
    double sum(num Function(Employee e) of) =>
        shown.fold<double>(0, (total, e) => total + of(e));
    final divisor = average ? n : 1;
    return EmployeeData.blank(average ? _averageId : _totalsId)
      ..name = average ? 'Average' : 'Total (${shown.length})'
      ..email = ''
      ..department = ''
      ..role = ''
      ..city = ''
      ..country = ''
      ..salary = sum((e) => e.salary) / divisor
      ..bonus = sum((e) => e.bonus) / n
      ..rating = (sum((e) => e.rating) / n).round()
      ..projects = (sum((e) => e.projects) / divisor).round()
      ..active = true;
  }

  void _pin(Employee e, List<Employee> to) {
    if (_isSummary(e)) return;
    setState(() {
      _top.remove(e);
      _bottom.remove(e);
      to.add(e);
    });
    _syncFilter();
  }

  void _unpin(Employee e) {
    setState(() {
      _top.remove(e);
      _bottom.remove(e);
    });
    _syncFilter();
  }

  /// Hides pinned employees from the scrolled body when asked (a filter
  /// of the page's data layer, `TableData.where`).
  void _syncFilter() {
    final pinned = {
      for (final e in [..._top, ..._bottom]) e.id,
    };
    data.where = _hidePinned && pinned.isNotEmpty
        ? (e) => !pinned.contains(e.id)
        : null;
  }

  /// The rows above the body: the totals row and the favourites.
  List<Employee> get _pinnedTop => [
    if (_totalsTop) _summary(average: false),
    ..._top,
  ];

  /// The rows below the body: the bottom pins and the average row.
  List<Employee> get _pinnedBottom => [
    ..._bottom,
    if (_averageBottom) _summary(average: true),
  ];

  /// The index of a row among the body's rows, or -1 for a pinned row.
  int _bodyIndex(int index, int top) =>
      index < top || index >= top + data.shown.length ? -1 : index - top;

  void _onRowTap(MzRowTapDetails tap) {
    final index = tap.index;
    final e = _rows!.itemAt(index);
    _log.add(
      'onRowTap(${e.name}, index: ${_bodyIndex(index, _pinnedTop.length)})',
    );
    if (!_tapPins || _isSummary(e)) return;
    if (_top.contains(e)) {
      _unpin(e);
    } else {
      _pin(e, _top);
    }
  }

  Widget _menu(
    BuildContext context,
    MzTableContextMenuDetails details,
    int top,
  ) {
    final e = _rows!.itemAt(details.index);
    _log.add(
      'contextMenu(${e.name}, index: ${_bodyIndex(details.index, top)})',
    );
    if (_isSummary(e)) return const SizedBox.shrink();
    void then(VoidCallback action) {
      details.hide();
      action();
    }

    return MzTableMaterialContextMenu(
      details: details,
      buttonItems: [
        if (!_top.contains(e))
          ContextMenuButtonItem(
            label: 'Pin to top',
            onPressed: () => then(() => _pin(e, _top)),
          ),
        if (!_bottom.contains(e))
          ContextMenuButtonItem(
            label: 'Pin to bottom',
            onPressed: () => then(() => _pin(e, _bottom)),
          ),
        if (_top.contains(e) || _bottom.contains(e))
          ContextMenuButtonItem(
            label: 'Unpin',
            onPressed: () => then(() => _unpin(e)),
          ),
      ],
    );
  }

  /// The table: the pinned rows are the first and last rows of its
  /// delegate (`MzTablePinning.leadingRowCount`,
  /// `MzTablePinning.trailingRowCount`), the body the data layer's rows
  /// between them.
  Widget _table(BuildContext context) {
    final top = _pinnedTop;
    final bottom = _pinnedBottom;
    final surface = MzTableTokens.of(context).colors.surfaceVariant;
    return MzTable(
      delegate: _rows = _PinnedRows(top, data.shown, bottom),
      columns: data.columns,
      columnHiding: columnHiding,
      controller: controller,
      sorting: data.sorting,
      columnResizing: columnResizing,
      pinning: MzTablePinning(
        budget: pinBudget,
        leadingRowCount: top.length,
        trailingRowCount: bottom.length,
      ),
      contextMenuBuilder: (context, details) =>
          _menu(context, details, top.length),
      gestures: MzTableGestures(
        onRowTap: (tap) {
          _onRowTap(tap);
          return .forwarded;
        },
      ),
      style: MzTableStyle(
        row: (row) => _isSummary(_rows!.itemAt(row))
            ? MzRowStyle(
                decoration: WidgetStatePropertyAll(
                  MzRowDecoration(color: surface),
                ),
              )
            : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _buildPage(context),
  );

  Widget _buildPage(BuildContext context) => GalleryPage(
    title: 'Pinned rows',
    description:
        'MzTablePinning.leadingRowCount and .trailingRowCount show the '
        'first and last rows of the delegate outside the vertical scroll: '
        'under the header and above the footer. Click a '
        'row to pin it to the top as a favourite (click it again to unpin), '
        'or right-click a row for Pin to top / Pin to bottom / Unpin. A '
        '"Total" row pinned at the top and an "Average" row at the bottom '
        'follow the filtered rows. Pinned rows are not part of the data: '
        'their row index in callbacks is -1, as the event log shows when '
        'you click or right-click one. Scroll down: the pinned rows stay.',
    table: _table(context),
    below: EventLogView(log: _log),
    controls: [
      ControlSection(
        title: 'Pinned top',
        children: [
          SwitchControl(
            label: 'Click pins / unpins a favourite',
            help:
                'MzTable.onRowTap -> a row before the body '
                '(MzTablePinning.leadingRowCount)',
            value: _tapPins,
            onChanged: (v) => setState(() => _tapPins = v),
          ),
          SwitchControl(
            label: 'Totals row on top',
            help: 'a synthetic item first among the pinned rows',
            value: _totalsTop,
            onChanged: (v) => setState(() => _totalsTop = v),
          ),
        ],
      ),
      ControlSection(
        title: 'Pinned bottom',
        children: [
          SwitchControl(
            label: 'Average row at the bottom',
            help: 'a synthetic item last (MzTablePinning.trailingRowCount)',
            value: _averageBottom,
            onChanged: (v) => setState(() => _averageBottom = v),
          ),
        ],
      ),
      ControlSection(
        title: 'Body',
        children: [
          SwitchControl(
            label: 'Hide pinned rows from the body',
            help: "TableData.where: a filter of the page's data layer",
            value: _hidePinned,
            onChanged: (v) {
              setState(() => _hidePinned = v);
              _syncFilter();
            },
          ),
          ActionsControl(
            actions: {
              'Pin first 3 to top': () {
                for (final e in data.shown.take(3).toList()) {
                  _pin(e, _top);
                }
              },
              'Pin last to bottom': data.shown.isEmpty
                  ? null
                  : () => _pin(data.shown.last, _bottom),
              'Unpin all': () {
                setState(() {
                  _top.clear();
                  _bottom.clear();
                });
                _syncFilter();
              },
            },
          ),
          ReadoutControl(
            listenable: data,
            text: () => [
              'pinnedTop ids: ${_top.map((e) => e.id).join(', ')}',
              'pinnedBottom ids: ${_bottom.map((e) => e.id).join(', ')}',
            ].join('\n'),
          ),
        ],
      ),
    ],
  );
}

/// The pinned rows around the body's: keys of their own, so an employee
/// pinned and also in the body is two rows.
final class _PinnedRows extends ItemRows<Employee> {
  _PinnedRows(this.top, this.body, this.bottom);

  final List<Employee> top;
  final List<Employee> body;
  final List<Employee> bottom;

  @override
  int get rowCount => top.length + body.length + bottom.length;

  @override
  Employee itemAt(int index) => switch (index - top.length) {
    < 0 => top[index],
    final i when i < body.length => body[i],
    final i => bottom[i - body.length],
  };

  @override
  Object? rowKey(int index) => switch (index - top.length) {
    < 0 => ('top', top[index].id),
    final i when i < body.length => body[i].id,
    final i => ('bottom', bottom[i - body.length].id),
  };

  @override
  int? indexOfRowKey(Object key) {
    for (var i = 0; i < rowCount; i++) {
      if (rowKey(i) == key) return i;
    }
    return null;
  }
}
