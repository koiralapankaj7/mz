import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/index_table_data.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/event_log.dart';
import 'package:mz_table_example/shell/gallery_page.dart';
import 'package:mz_table_example/shell/gallery_settings.dart';

/// Sort state, header sorting, comparators and sorting plain lists.
class SortingPage extends StatefulWidget {
  const SortingPage({super.key});

  @override
  State<SortingPage> createState() => _SortingPageState();
}

/// Sort keys the controller starts with.
enum _Initial {
  none('none', []),
  salary('salary desc', [MzSortKey('salary', MzSortOrder.descending)]),
  departmentName('department, name', [
    MzSortKey('department'),
    MzSortKey('name'),
  ]);

  const _Initial(this.label, this.keys);

  final String label;
  final List<MzSortKey> keys;
}

/// How the Name column orders rows.
enum _NameOrder {
  full('Full name (value)'),
  last('Last name (compare)'),
  length('Name length (compare)');

  const _NameOrder(this.label);

  final String label;

  Comparator<Employee>? get compare => switch (this) {
    full => null,
    last => (a, b) => _last(a).compareTo(_last(b)),
    length => (a, b) => a.name.length.compareTo(b.name.length),
  };

  static String _last(Employee e) => e.name.substring(e.name.indexOf(' ') + 1);
}

class _SortingPageState extends State<SortingPage> {
  final _log = EventLog();
  late EmployeeColumns _columns;
  late IndexTableData<Employee> _rows;
  MzTableColors? _colors;

  bool _multiSort = true;
  bool _triState = true;
  _Initial _initial = _Initial.none;
  _NameOrder _nameOrder = _NameOrder.full;
  final Map<Object, bool> _sortable = {
    'id': true,
    'name': true,
    'department': true,
    'level': true,
    'city': true,
    'start': true,
    'salary': true,
    'rating': true,
    'active': false,
  };

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final colors = MzTableTokens.of(context).colors;
    final direction = Directionality.of(context);
    if (_colors == null) {
      _colors = colors;
      _columns = EmployeeColumns(
        item: (row) => _rows.itemAt(row),
        colors: colors,
        direction: direction,
      );
      _rows = IndexTableData<Employee>(
        items: EmployeeData.generate(
          GallerySettingsScope.read(context).rowCount,
        ),
        keyOf: (e) => '${e.id}',
        columns: _buildColumns(),
        compare: {'name': ?_nameOrder.compare},
      )..addListener(_changed);
    } else if (colors != _colors || direction != _columns.direction) {
      _colors = colors;
      _columns
        ..colors = colors
        ..direction = direction;
      _rows.columns = _buildColumns();
    }
  }

  @override
  void dispose() {
    _rows.dispose();
    _log.dispose();
    super.dispose();
  }

  void _changed() => setState(() {});

  bool _canSort(MzColumn column) => _sortable[column.id] ?? false;

  List<MzColumnNode> _buildColumns() => [
    _columns.column(
      MzColumn(
        id: 'id',
        title: 'ID',
        width: _columns.width('id', 72, min: 48),
        type: MzColumnType.number(value: _columns.cell((e) => e.id)),
      ),
      value: (e) => e.id,
    ),
    _columns.column(
      MzColumn(id: 'name', title: 'Name', width: _columns.width('name', 180)),
      text: (e) => e.name,
    ),
    _columns.column(
      MzColumn(
        id: 'department',
        title: 'Department',
        width: _columns.width('department', 140),
      ),
      text: (e) => e.department,
    ),
    _columns.column(
      MzColumn(
        id: 'level',
        title: 'Level',
        width: _columns.width('level', 110),
        format: (v) => v is int ? Level.values[v].label : '',
      ),
      text: (e) => e.level.label,
      // The value, not the label, orders the column: by seniority.
      value: (e) => e.level.index,
    ),
    _columns.column(
      MzColumn(id: 'city', title: 'City', width: _columns.width('city', 130)),
      text: (e) => e.city,
    ),
    _columns.column(
      MzColumn(
        id: 'start',
        title: 'Start date',
        width: _columns.width('start', 130),
        type: MzColumnType.date(value: _columns.cell((e) => e.startDate)),
      ),
      value: (e) => e.startDate,
    ),
    _columns.column(
      MzColumn(
        id: 'salary',
        title: 'Salary',
        width: _columns.width('salary', 130),
        type: MzColumnType.number(
          value: _columns.cell((e) => e.salary),
          decimals: 0,
        ),
      ),
      value: (e) => e.salary,
    ),
    _columns.column(
      MzColumn(
        id: 'rating',
        title: 'Rating',
        width: _columns.width('rating', 120),
        cellStyle: MzCellStyle.from(
          textStyle: TextStyle(color: _columns.colors.warning),
        ),
      ),
      value: (e) => e.rating,
      text: (e) => '★' * e.rating,
    ),
    _columns.column(
      MzColumn(
        id: 'active',
        title: 'Active',
        width: _columns.width('active', 80),
        type: MzColumnType.boolean(value: _columns.cell((e) => e.active)),
      ),
      value: (e) => e.active,
    ),
  ];

  /// The header's report: the page applies the new keys to its rows.
  void _onSort(MzSortChange request) {
    _log.add(
      'onSort(${request.columnId}, ${request.order?.name ?? 'off'}'
      '${request.additive ? ', additive' : ''})',
    );
    _rows.onSort(request);
  }

  /// A header click on [id], in code: ascending, descending, then off.
  void _toggle(Object id, {bool additive = false}) {
    final keys = _rows.sortKeys;
    final at = keys.indexWhere((k) => k.columnId == id);
    final next = switch (at < 0 ? null : keys[at].order) {
      null => MzSortKey(id),
      MzSortOrder.ascending => MzSortKey(id, MzSortOrder.descending),
      MzSortOrder.descending => null,
    };
    _rows.sortKeys = [
      if (additive)
        for (final k in keys)
          if (k.columnId != id) k,
      ?next,
    ];
  }

  String _keys() {
    final keys = _rows.sortKeys;
    if (keys.isEmpty) return '[]';
    return [
      for (final (i, k) in keys.indexed)
        '${i + 1}. ${k.columnId} ${k.order.name}',
    ].join(', ');
  }

  /// Sorting a plain list, with no table: the first six items by rating
  /// (highest first), then name.
  String _sample() {
    final sample = _rows.items.take(6).toList()
      ..sort((a, b) {
        final byRating = b.rating.compareTo(a.rating);
        return byRating != 0 ? byRating : a.name.compareTo(b.name);
      });
    return [
      'items.take(6)..sort(rating desc, name):',
      for (final e in sample) '  ${e.name} ${'★' * e.rating}',
    ].join('\n');
  }

  @override
  Widget build(BuildContext context) => GalleryPage(
    title: 'Sorting',
    description:
        'Click a header to sort by it (ascending, descending, then off '
        'with tri-state sort); Shift+click adds the column as the next sort '
        'key, and the headers show 1, 2, 3 badges for the key order. The '
        'table only shows the sort and reports clicks '
        '(MzTableSorting(sortKeys:, onSort:)); the page sorts its list '
        '(TableData in lib/data: a stable sort by the keys), using '
        'its compare for a column that has one (switch Name to "Last '
        'name") and otherwise the column\'s value (Level sorts by '
        'seniority, not alphabetically). Turn multi-sort or tri-state off, '
        'pick a starting sort, make columns unsortable (canSort), or drive '
        'the sort from the buttons.',
    table: MzTable(
      delegate: _rows.rows,
      columns: _rows.columns,
      sorting: MzTableSorting(
        sortKeys: _rows.sortKeys,
        onSort: _onSort,
        multiSort: _multiSort,
        triState: _triState,
        canSort: _canSort,
      ),
      columnResizing: MzColumnResizing(onResize: _rows.onColumnResize),
    ),
    below: EventLogView(log: _log),
    controls: [
      ControlSection(
        title: 'Sort state',
        children: [
          ReadoutControl(listenable: _rows, text: () => 'sortKeys: ${_keys()}'),
          ActionsControl(
            actions: {
              'toggle(salary)': () => _toggle('salary'),
              'toggle(name, additive)': () => _toggle('name', additive: true),
              'sortKeys = [dept, salary desc]': () => _rows.sortKeys = const [
                MzSortKey('department'),
                MzSortKey('salary', MzSortOrder.descending),
              ],
              'sortKeys = [level]': () =>
                  _rows.sortKeys = const [MzSortKey('level')],
              'sortKeys = []': () => _rows.sortKeys = const [],
            },
          ),
        ],
      ),
      ControlSection(
        title: 'Sort options',
        children: [
          SwitchControl(
            label: 'Multi-sort',
            help: 'MzTableSorting.multiSort; Shift+click adds keys',
            value: _multiSort,
            onChanged: (v) => setState(() => _multiSort = v),
          ),
          SwitchControl(
            label: 'Tri-state sort',
            help: 'MzTableSorting.triState; asc, desc, off',
            value: _triState,
            onChanged: (v) => setState(() => _triState = v),
          ),
          ChoiceControl<_Initial>(
            label: 'Starting sort keys',
            help: 'MzTableSorting.sortKeys',
            value: _initial,
            options: {for (final i in _Initial.values) i: i.label},
            onChanged: (v) {
              _initial = v;
              _rows.sortKeys = v.keys;
              _log.add('sortKeys = ${v.label}');
            },
          ),
        ],
      ),
      ControlSection(
        title: 'Columns',
        children: [
          ChoiceControl<_NameOrder>(
            label: 'Name order',
            help: 'IndexTableData.compare',
            value: _nameOrder,
            options: {for (final o in _NameOrder.values) o: o.label},
            onChanged: (v) {
              _nameOrder = v;
              _rows.compare = {'name': ?v.compare};
            },
          ),
          const HintControl('MzTableSorting.canSort per column:'),
          for (final id in _sortable.keys)
            SwitchControl(
              label: '${_rows.column(id)?.label ?? id} sortable',
              value: _sortable[id]!,
              onChanged: (v) => setState(() => _sortable[id] = v),
            ),
        ],
      ),
      ControlSection(
        title: 'Sorting plain lists',
        children: [ReadoutControl(listenable: _rows, text: _sample)],
      ),
    ],
  );
}
