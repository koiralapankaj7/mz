import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/data/index_table_data.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// Two tables with the same columns scrolling sideways in lockstep under
/// one MzTableHorizontalScroll, with a ruler row (MzTableRow.cells) and
/// the scroll's own scrollbar.
class LinkedTablesPage extends StatefulWidget {
  const LinkedTablesPage({super.key});

  @override
  State<LinkedTablesPage> createState() => _LinkedTablesPageState();
}

class _LinkedTablesPageState extends State<LinkedTablesPage>
    with EmployeeTableData {
  /// The shared sideways scroll: the top table, the ruler and the
  /// scrollbar always use it; the bottom table while linked.
  final _shared = ScrollController();

  /// The bottom table's own sideways scroll while unlinked.
  final _bottomOwn = ScrollController();

  final _bottom = MzTableController();

  /// The bottom team, and its own columns while it does not share the
  /// top's.
  late final IndexTableData<Employee> _bottomRows;
  late final List<Employee> _all;
  MzTableColors? _bottomColors;

  bool _linked = true;
  bool _shareWidths = true;
  bool _showRuler = true;
  bool _showScrollbar = true;
  bool _tableScrollbars = false;
  String _topDepartment = EmployeeData.departments[0];
  String _bottomDepartment = EmployeeData.departments[1];

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => [
    columns.id(),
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
  ];

  @override
  void didCreateData() {
    _bottomColors = MzTableTokens.of(context).colors;
    _all = data.items.toList();
    _bottomColumns = EmployeeColumns(
      item: (row) => _bottomRows.itemAt(row),
      colors: _bottomColors!,
      direction: Directionality.of(context),
    );
    _bottomFresh = buildColumns(_bottomColumns);
    _bottomRows = IndexTableData<Employee>(
      items: _team(_bottomDepartment),
      keyOf: (e) => '${e.id}',
      copy: (e) => e.copy(),
      columns: _bottomFresh,
    );
    data.items = _team(_topDepartment);
  }

  /// The column factory of the bottom table: its cells read the bottom
  /// rows (a column reads its cells by row index, from its own table's
  /// rows).
  late final EmployeeColumns _bottomColumns;

  /// The bottom table's columns as declared, in the current look.
  late List<MzColumnNode> _bottomFresh;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The mixin restyled the top columns (and [columns]) already.
    final colors = MzTableTokens.of(context).colors;
    final direction = Directionality.of(context);
    if (_bottomColors != null &&
        (colors != _bottomColors || direction != _bottomColumns.direction)) {
      _bottomColors = colors;
      _bottomColumns
        ..colors = colors
        ..direction = direction;
      _bottomFresh = buildColumns(_bottomColumns);
      _bottomRows.restyle(_bottomFresh);
    }
  }

  @override
  void dispose() {
    _bottomRows.dispose();
    _bottom.dispose();
    // The tables unmounted before this State: the controllers are free.
    _shared.dispose();
    _bottomOwn.dispose();
    super.dispose();
  }

  List<Employee> _team(String department) => [
    for (final e in _all)
      if (e.department == department) e,
  ];

  /// The columns the bottom table shows: while it shares them, its own
  /// columns as the top table's are laid out (widths, pins, order), so a
  /// resize of either table resizes the top's and shows in both.
  List<MzColumnNode> get _bottomShown => _shareWidths
      ? restyleColumns(data.columns, _bottomFresh)
      : _bottomRows.columns;

  ScrollController get _bottomScroll => _linked ? _shared : _bottomOwn;

  MzTableThemeData get _style => _tableScrollbars
      ? const MzTableThemeData(scrollbars: MzTableScrollbars())
      : const MzTableThemeData();

  static String _offsetOf(ScrollController controller) =>
      controller.hasClients ? controller.offset.toStringAsFixed(0) : '-';

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 6, 8, 4),
    child: Text(text, style: Theme.of(context).textTheme.labelLarge),
  );

  Widget _departmentChoice({
    required String label,
    required String value,
    required ValueChanged<String> onChanged,
  }) => ChoiceControl<String>(
    label: label,
    value: value,
    options: {for (final d in EmployeeData.departments) d: d},
    onChanged: onChanged,
  );

  /// A ruler cell: the column's width as the scroll lays it out.
  Widget _tick(BuildContext context, MzColumn column) {
    final colors = MzTableTokens.of(context).colors;
    final style = Theme.of(context).textTheme.labelSmall;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceVariant,
        border: BorderDirectional(start: BorderSide(color: colors.outline)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: LayoutBuilder(
          builder: (context, box) => Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              '${(box.maxWidth + 8).round()} px',
              style: style,
              maxLines: 1,
              overflow: TextOverflow.clip,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([data, _bottomRows]),
    builder: (context, _) => _buildPage(context),
  );

  Widget _buildPage(BuildContext context) {
    final bottomColumns = _bottomShown;
    final topPlan = MzColumnPlan(data.columns, pinning: tablePinning);
    final bottomPlan = MzColumnPlan(bottomColumns);
    final bottomTable = MzTableTheme.merge(
      data: _style,
      child: MzTable(
        delegate: _bottomRows.rows,
        columns: bottomColumns,
        controller: _bottom,
        sorting: _bottomRows.sorting,
        columnResizing: _shareWidths
            ? columnResizing
            : MzColumnResizing(onResize: _bottomRows.onColumnResize),
        horizontalDetails: _linked
            ? null
            : ScrollableDetails.horizontal(controller: _bottomOwn),
        primary: false,
      ),
    );
    // Unlinked, the bottom table scrolls sideways on its own.
    final bottom = _linked
        ? bottomTable
        : MzTableHorizontalScroll.none(child: bottomTable);
    final table = MzTableHorizontalScroll(
      plans: [topPlan, if (_linked) bottomPlan],
      controller: _shared,
      scrollbar: _showScrollbar,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_showRuler)
            MzTableRow.cells(plan: topPlan, height: 24, cellBuilder: _tick),
          _label('Team: $_topDepartment (scroll: shared)'),
          Expanded(
            child: MzTableTheme.merge(
              data: _style,
              child: MzTable(
                delegate: data.rows,
                columns: data.columns,
                columnHiding: columnHiding,
                pinning: tablePinning,
                controller: controller,
                sorting: data.sorting,
                columnResizing: columnResizing,
                primary: false,
              ),
            ),
          ),
          const Divider(height: 1),
          _label(
            'Team: $_bottomDepartment '
            '(scroll: ${_linked ? 'shared' : 'its own'})',
          ),
          Expanded(child: bottom),
        ],
      ),
    );
    return GalleryPage(
      title: 'Linked tables',
      description:
          'Two MzTables with the same column ids under one '
          "MzTableHorizontalScroll (plans: both tables' column plans, "
          'controller: a ScrollController the page owns): scroll either '
          'table sideways (wheel with Shift, trackpad or drag) and the '
          'other follows, headers included. The strip on top is an '
          "MzTableRow.cells over the top table's plan, a row of the "
          "app's own that scrolls with them, pinned columns staying put; "
          "the bar at the bottom is the scroll's own (scrollbar: true). "
          'Both tables also show the same app-owned columns, so dragging '
          'a header edge resizes the column in both. Switch "Linked" off '
          'to give the bottom table its own scroll '
          '(MzTableHorizontalScroll.none), or "Share widths" off to see '
          'the columns drift apart.',
      table: table,
      controls: [
        ControlSection(
          title: 'Linking',
          children: [
            SwitchControl(
              label: 'Linked',
              help:
                  'One MzTableHorizontalScroll for both tables; off: '
                  'MzTableHorizontalScroll.none around the bottom one',
              value: _linked,
              onChanged: (v) => setState(() => _linked = v),
            ),
            SwitchControl(
              label: 'Share column widths',
              help:
                  "The bottom table's columns laid out as the top's "
                  '(restyleColumns)',
              value: _shareWidths,
              onChanged: (v) {
                // Unshared, the bottom table starts from the top's columns.
                setState(() => _shareWidths = v);
                _bottomRows.columns = restyleColumns(
                  data.columns,
                  _bottomFresh,
                );
              },
            ),
            SwitchControl(
              label: 'Ruler row',
              help: 'MzTableRow.cells(plan:, cellBuilder:)',
              value: _showRuler,
              onChanged: (v) => setState(() => _showRuler = v),
            ),
            SwitchControl(
              label: 'Shared scrollbar',
              help: 'MzTableHorizontalScroll(scrollbar: true)',
              value: _showScrollbar,
              onChanged: (v) => setState(() => _showScrollbar = v),
            ),
            SwitchControl(
              label: 'Each table’s own scrollbars',
              help: 'MzTableThemeData.scrollbars',
              value: _tableScrollbars,
              onChanged: (v) => setState(() => _tableScrollbars = v),
            ),
          ],
        ),
        ControlSection(
          title: 'Teams',
          children: [
            _departmentChoice(
              label: 'Top table',
              value: _topDepartment,
              onChanged: (v) {
                setState(() => _topDepartment = v);
                data.items = _team(v);
              },
            ),
            _departmentChoice(
              label: 'Bottom table',
              value: _bottomDepartment,
              onChanged: (v) {
                setState(() => _bottomDepartment = v);
                _bottomRows.items = _team(v);
              },
            ),
          ],
        ),
        ControlSection(
          title: 'Scroll',
          children: [
            ActionsControl(
              actions: {
                'Shared to start': () => _shared.animateTo(
                  0,
                  duration: const Duration(milliseconds: 400),
                  curve: Curves.easeOut,
                ),
                'Shared to end': () => _shared.animateTo(
                  _shared.position.maxScrollExtent,
                  duration: const Duration(milliseconds: 400),
                  curve: Curves.easeOut,
                ),
                'Bottom +300': () {
                  final scroll = _bottomScroll;
                  if (!scroll.hasClients) return;
                  scroll.jumpTo(
                    (scroll.offset + 300).clamp(
                      0,
                      scroll.position.maxScrollExtent,
                    ),
                  );
                },
              },
            ),
            ReadoutControl(
              listenable: Listenable.merge([_shared, _bottomOwn]),
              text: () =>
                  'shared offset: ${_offsetOf(_shared)}\n'
                  'shared positions: ${_shared.positions.length}\n'
                  'bottom offset: ${_offsetOf(_bottomScroll)}\n'
                  'bottom own positions: ${_bottomOwn.positions.length}',
            ),
            const HintControl(
              'The page creates both ScrollControllers outside build and '
              'disposes them in State.dispose, after the tables unmount, '
              'as with any scroll view.',
            ),
          ],
        ),
      ],
    );
  }
}
