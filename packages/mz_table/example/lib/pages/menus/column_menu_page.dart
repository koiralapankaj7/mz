import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/data/index_table_data.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/event_log.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// The header column menu (sort, filter, group, pin, freeze, auto-fit,
/// hide, columns), a builder editing its entries, and the layout methods
/// behind it, callable on their own.
class ColumnMenuPage extends StatefulWidget {
  const ColumnMenuPage({super.key});

  @override
  State<ColumnMenuPage> createState() => _ColumnMenuPageState();
}

class _ColumnMenuPageState extends State<ColumnMenuPage>
    with EmployeeTableData {
  final _log = EventLog();
  bool _columnMenu = true;
  bool _customEntries = true;
  bool _freezeEntries = true;
  Object _target = 'salary';

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => [
    columns.id(),
    columns.name(),
    columns.department(),
    columns.level(),
    columns.city(),
    columns.country(),
    columns.startDate(),
    columns.salary(),
    columns.rating(),
    columns.active(),
  ];

  @override
  void dispose() {
    _log.dispose();
    super.dispose();
  }

  // What the menu reports; the page sorts, filters and groups its rows.

  void _sort(MzSortChange request) {
    data.onSort(request);
    _log.add('onSort: ${_sortText()}');
  }

  void _filter(MzFilterChange change) {
    data.onFilterChanged(change);
    _log.add('onFilterChanged: ${_filtersText()}');
  }

  void _group(MzGroupingChange change) {
    data.groupBy = change.columnIds;
    _log.add('onGroupingChanged: ${_groupingText()}');
  }

  void _logLayout() => _log.add('layout: ${_hiddenText()}; ${_pinsText()}');

  /// The leaf columns in their order, hidden ones too.
  List<MzColumn> get _all => mzLeaves(data.columns);

  String _label(MzColumn c) => c.title ?? '${c.id}';

  String _title(Object id) => switch (data.column(id)) {
    final c? => _label(c),
    null => '$id',
  };

  String _sortText() {
    final keys = [
      for (final k in data.sortKeys) '${_title(k.columnId)} ${k.order.name}',
    ];
    return keys.isEmpty ? 'none' : keys.join(', ');
  }

  String _filtersText() {
    final ids = data.filters.keys.map(_title).toList();
    return ids.isEmpty ? 'none' : ids.join(', ');
  }

  String _groupingText() {
    final ids = data.groupBy.map(_title).toList();
    return ids.isEmpty ? 'none' : ids.join(' > ');
  }

  String _hiddenText() {
    final hidden = [
      for (final c in _all)
        if (c.hidden) _label(c),
    ];
    return 'hidden: ${hidden.isEmpty ? 'none' : hidden.join(', ')}';
  }

  String _pinsText() {
    final pins = [
      for (final c in _all)
        if (c.pin == MzColumnPin.leading)
          '${_label(c)} left'
        else if (c.pin == MzColumnPin.trailing)
          '${_label(c)} right',
    ];
    return 'pins: ${pins.isEmpty ? 'none' : pins.join(', ')}';
  }

  /// Edits the default entries (MzColumnMenu.builder): a section of
  /// the page's own entries first, and the freeze entries removed when
  /// they are off.
  List<List<MzColumnMenuItem>> _menuEntries(
    MzColumnMenuRequest request,
    List<List<MzColumnMenuItem>> defaults,
  ) {
    const freeze = {
      MzColumnMenuAction.pinUpToHere,
      MzColumnMenuAction.unpinLeading,
    };
    final column = request.column;
    return [
      if (_customEntries)
        [
          MzColumnMenuItem.custom(
            'Log "${_label(column)}"',
            onSelected: () => _log.add('custom entry: ${_label(column)}'),
          ),
          MzColumnMenuItem.custom(
            'Sort by this only',
            enabled: data.sortKeys.length > 1,
            onSelected: () => data.sortKeys = [MzSortKey(column.id)],
          ),
        ],
      for (final section in defaults)
        [
          for (final item in section)
            if (_freezeEntries || !freeze.contains(item.action)) item,
        ],
    ];
  }

  void _reset() {
    data
      ..sortKeys = const []
      ..filters = const {}
      ..groupBy = const []
      ..setColumnsVisible([for (final c in data.leaves) c.id], visible: true)
      ..setColumnPins({for (final c in data.leaves) c.id: MzColumnPin.none});
    _logLayout();
  }

  /// "Pin up to here" from code: every shown column up to [id] pinned to
  /// the leading side.
  void _pinUpTo(Object id) {
    final shown = [
      for (final c in data.shownColumns)
        if (c.actions.contains(MzColumnAction.pin)) c.id,
    ];
    final at = shown.indexOf(id);
    if (at < 0) return;
    data.setColumnPins({
      for (final c in shown.take(at + 1)) c: MzColumnPin.leading,
    });
    _logLayout();
  }

  /// "Unpin leading columns" from code.
  void _unpinLeading() {
    data.setColumnPins({
      for (final c in data.leaves)
        if (c.pin == MzColumnPin.leading) c.id: MzColumnPin.none,
    });
    _logLayout();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _buildPage(context),
  );

  Widget _buildPage(BuildContext context) => GalleryPage(
    title: 'Column menu & chooser',
    description:
        'columnMenu: MzColumnMenu(filterDialog: true, columnChooser: true) '
        'gives every header a menu: hover a header for its menu button, or '
        'right-click a header. It sorts ascending / descending (and clears '
        'the sort), opens the filter box (with filtering:), groups by the '
        'column (with grouping:), pins it left or right (or unpins), '
        'freezes every column up to it ("Pin up to here", undone by '
        '"Unpin leading columns"), auto-fits its width to the text, hides it, '
        'and opens the column chooser. MzColumnMenu.builder receives the '
        'defaults and returns the final sections: here it adds two entries '
        'of the page and can drop the freeze entries. Double-click a resize '
        'handle to auto-fit too. Sort, filter and grouping are reported '
        '(onSort, onFilterChanged, onGroupingChanged; the page applies them '
        'to its rows), the layout entries write the controller, whose '
        'methods are public too: freeze, unpinLeading and auto-fit from the '
        'buttons, then watch the read-outs and the log.',
    table: MzTable(
      delegate: data.rows,
      columns: data.columns,
      controller: controller,
      sorting: MzTableSorting(sortKeys: data.sortKeys, onSort: _sort),
      filtering: MzTableFiltering(
        onChanged: _filter,
        filterRow: false,
        inputs: data.filters,
        valuesFor: data.valuesOf,
        countsFor: data.countsOf,
      ),
      grouping: MzTableGrouping(
        groupedColumns: data.groupBy,
        onGroupingChanged: _group,
        onExpansionChanged: data.onExpansionChanged,
      ),
      columnResizing: MzColumnResizing(
        onResize: (event) {
          if (event is MzColumnResizeEnd) _log.add('onResize $event');
          data.onColumnResize(event);
        },
      ),
      columnHiding: MzColumnHiding(
        onChanged: (change) {
          _log.add('onChanged $change');
          data.onColumnHiding(change);
          _logLayout();
        },
      ),
      pinning: MzTablePinning(
        budget: pinBudget,
        onPinChanged: (change) {
          _log.add('data.onPinChanged $change');
          data.onPinChanged(change);
          _logLayout();
        },
      ),
      columnMenu: _columnMenu
          ? MzColumnMenu(
              builder: _menuEntries,
              filterDialog: true,
              columnChooser: true,
            )
          : null,
    ),
    below: EventLogView(log: _log),
    controls: [
      ControlSection(
        title: 'Header menu',
        children: [
          SwitchControl(
            label: 'Column menu on headers',
            help: 'columnMenu (hover / right-click a header)',
            value: _columnMenu,
            onChanged: (v) => setState(() => _columnMenu = v),
          ),
          SwitchControl(
            label: 'Custom entries',
            help: 'MzColumnMenu.builder + MzColumnMenuItem.custom',
            value: _customEntries,
            onChanged: (v) => setState(() => _customEntries = v),
          ),
          SwitchControl(
            label: 'Freeze entries',
            help: 'Pin up to here / Unpin leading columns (default on)',
            value: _freezeEntries,
            onChanged: (v) => setState(() => _freezeEntries = v),
          ),
          const HintControl(
            'Menu actions: sort asc / desc / clear, Filter…, Clear filter, '
            'Group by / Ungroup, Pin to start / end / Unpin, Freeze up to '
            'here / Unpin leading columns, Auto-fit width (sizer columns), Hide '
            'column, Columns… (chooser). Rendered by '
            'MzTableSlots.showColumnMenu.',
          ),
          const HintControl(
            'The 2.0 menu opens from its header; the 1.x functions that '
            'opened it, its filter dialog and the chooser in code '
            '(showMzColumnMenu, showMzColumnFilter, showMzColumnChooser) '
            'are not 2.0 API.',
          ),
        ],
      ),
      ControlSection(
        title: 'Programmatic',
        children: [
          ChoiceControl<Object>(
            label: 'Column',
            value: _target,
            options: {for (final c in _all) c.id: _label(c)},
            onChanged: (v) => setState(() => _target = v),
          ),
          const HintControl(
            'The page pins its columns (MzColumnPinChange.applyTo); the '
            "menu's Auto-fit all columns reports one resize End.",
          ),
          ActionsControl(
            actions: {
              'Freeze up to column': () => _pinUpTo(_target),
              'Unfreeze': _unpinLeading,
            },
          ),
          ActionsControl(actions: {'Reset everything': _reset}),
        ],
      ),
      ControlSection(
        title: 'State',
        children: [
          ReadoutControl(
            listenable: data,
            text: () => [
              'sortKeys: ${_sortText()}',
              'filters: ${_filtersText()}',
              'groupedColumns: ${_groupingText()}',
              _hiddenText(),
              _pinsText(),
            ].join('\n'),
          ),
        ],
      ),
    ],
  );
}
