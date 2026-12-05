import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// How the Salary number column formats its values.
enum _NumberFormat {
  decimals0('decimals: 0'),
  decimals2('decimals: 2'),
  currency(r'format: $ with thousands');

  const _NumberFormat(this.label);

  final String label;
}

/// How the Start date column formats its dates.
enum _DateFormat {
  iso('null (ISO yyyy-MM-dd)'),
  dayMonth('format: d MMM yyyy'),
  slashes('format: dd/MM/yyyy');

  const _DateFormat(this.label);

  final String label;
}

/// The glyph pairs offered for boolean columns.
enum _Glyphs {
  check('✓', ''),
  yesNo('Yes', 'No'),
  dots('●', '○');

  const _Glyphs(this.checked, this.unchecked);

  final String checked;
  final String unchecked;

  String get label => "'$checked' / '$unchecked'";
}

/// Number, date, boolean and choice presets, editable, with their parse
/// helpers.
class TypedColumnsPage extends StatefulWidget {
  const TypedColumnsPage({super.key});

  @override
  State<TypedColumnsPage> createState() => _TypedColumnsPageState();
}

class _TypedColumnsPageState extends State<TypedColumnsPage>
    with EmployeeTableData {
  static const _months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  final _parseInput = TextEditingController(text: '1,234.5');

  _NumberFormat _numberFormat = _NumberFormat.decimals0;
  _DateFormat _dateFormat = _DateFormat.iso;
  _Glyphs _glyphs = _Glyphs.check;
  bool _validate = true;
  bool _filterRow = false;
  bool _cellNavigation = false;

  @override
  bool get editable => true;

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => [
    columns.column(
      MzColumn(
        id: 'id',
        title: 'ID',
        width: columns.width('id', 64, min: 48),
        type: MzColumnType.number(value: columns.cell((e) => e.id)),
      ),
      value: (e) => e.id,
    ),
    columns.name(),
    columns.column(
      MzColumn(
        id: 'salary',
        title: 'Salary',
        width: columns.width('salary', 130),
        type: MzColumnType.number(
          value: columns.cell((e) => e.salary),
          decimals: switch (_numberFormat) {
            _NumberFormat.decimals0 => 0,
            _NumberFormat.decimals2 => 2,
            _NumberFormat.currency => null,
          },
          format: _numberFormat == _NumberFormat.currency ? _currency : null,
          editable: editable,
          validate: _validate
              ? (row, v) => v == null || v < 30000 || v > 400000
                    ? 'Salary is 30,000 to 400,000'
                    : null
              : null,
        ),
      ),
      value: (e) => e.salary,
      write: (e, v) => e..salary = ((v as num?) ?? e.salary).toDouble(),
    ),
    columns.column(
      MzColumn(
        id: 'projects',
        title: 'Projects',
        width: columns.width('projects', 100),
        type: MzColumnType.number(
          value: columns.cell((e) => e.projects),
          editable: editable,
          validate: _validate
              ? (row, v) => v == null || v < 0 || v != v.roundToDouble()
                    ? 'A whole number, 0 or more'
                    : null
              : null,
        ),
      ),
      value: (e) => e.projects,
      write: (e, v) => e..projects = ((v as num?) ?? e.projects).toInt(),
    ),
    columns.column(
      MzColumn(
        id: 'start',
        title: 'Start date',
        width: columns.width('start', 130),
        type: MzColumnType.date(
          value: columns.cell((e) => e.startDate),
          format: switch (_dateFormat) {
            _DateFormat.iso => null,
            _DateFormat.dayMonth =>
              (d) =>
                  '${d.day} ${_months[d.month - 1]} '
                  '${d.year}',
            _DateFormat.slashes =>
              (d) =>
                  '${_two(d.day)}/${_two(d.month)}/'
                  '${d.year}',
          },
          firstDate: DateTime(2015),
          lastDate: EmployeeData.today,
          editable: editable,
        ),
      ),
      value: (e) => e.startDate,
      write: (e, v) => e..startDate = v as DateTime? ?? e.startDate,
    ),
    columns.column(
      MzColumn(
        id: 'active',
        title: 'Active',
        width: columns.width('active', 84),
        type: MzColumnType.boolean(
          value: columns.cell((e) => e.active),
          checked: _glyphs.checked,
          unchecked: _glyphs.unchecked,
          editable: editable,
        ),
      ),
      value: (e) => e.active,
      write: (e, v) => e..active = v as bool? ?? e.active,
    ),
    columns.column(
      MzColumn(
        id: 'remote',
        title: 'Remote',
        width: columns.width('remote', 84),
        type: MzColumnType.boolean(
          value: columns.cell((e) => e.remote),
          checked: _glyphs.checked,
          unchecked: _glyphs.unchecked,
          editable: editable,
        ),
      ),
      value: (e) => e.remote,
      write: (e, v) => e..remote = v as bool? ?? e.remote,
    ),
    columns.column(
      MzColumn(
        id: 'level',
        title: 'Level',
        width: columns.width('level', 120),
        type: MzColumnType.choice<Level>(
          value: columns.cell((e) => e.level),
          options: Level.values,
          labelOf: (level) => level.label,
          editable: editable,
        ),
      ),
      value: (e) => e.level,
      write: (e, v) => e..level = v as Level? ?? e.level,
    ),
    columns.column(
      MzColumn(
        id: 'department',
        title: 'Department',
        width: columns.width('department', 140),
        type: MzColumnType.choice<String>(
          value: columns.cell((e) => e.department),
          options: EmployeeData.departments,
          editable: editable,
        ),
      ),
      value: (e) => e.department,
      write: (e, v) => e..department = v as String? ?? e.department,
    ),
  ];

  @override
  void dispose() {
    _parseInput.dispose();
    super.dispose();
  }

  static String _two(int n) => n.toString().padLeft(2, '0');

  static String _currency(num value) {
    final whole = value.round().abs().toString();
    final groups = <String>[];
    for (var end = whole.length; end > 0; end -= 3) {
      groups.insert(0, whole.substring(end < 3 ? 0 : end - 3, end));
    }
    return '${value < 0 ? '-' : ''}\$${groups.join(',')}';
  }

  void _update(VoidCallback change) {
    setState(() {
      change();
      data.columns = buildColumns(columns);
    });
  }

  String _parseText() {
    final text = _parseInput.text;
    String attempt(Object? Function() parse) {
      try {
        return '${parse()}';
      } on FormatException catch (error) {
        return 'FormatException: ${error.message}';
      }
    }

    return 'parseNumber: ${attempt(() => MzColumnType.parseNumber(text))}\n'
        'parseIsoDate: '
        '${attempt(() => MzColumnType.parseIsoDate(text))}\n'
        'isoDate(today): ${MzColumnType.isoDate(EmployeeData.today)}';
  }

  String _stateText() {
    final sort = [
      for (final k in data.sortKeys) '${k.columnId} ${k.order.name}',
    ].join(', ');
    final filters = data.filters.keys.join(', ');
    return 'sortKeys: ${sort.isEmpty ? '-' : sort}\n'
        'canUndo: ${data.canUndo}, canRedo: ${data.canRedo}\n'
        'errors: ${data.errors.length} rows\n'
        'filtered columns: ${filters.isEmpty ? '-' : filters}\n'
        'rows shown: ${data.shown.length} of ${data.items.length}';
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _page(context),
  );

  Widget _page(BuildContext context) => GalleryPage(
    title: 'Typed columns',
    description:
        'MzColumnType builds columns for typed values: number (end '
        'aligned, decimals or format, parsed with thousands separators, '
        'validated), date (format, date picker between firstDate and '
        'lastDate), boolean (checked / unchecked glyphs, a checkbox editor) '
        'and choice (options shown with labelOf, a list editor). Every '
        'column here writes, so tap a cell to open its editor: type '
        '"12,5x" into Salary to see a parse error, or 10 for a validation '
        'error. Click headers: values sort by type (choice columns sort by '
        'their label). Turn on the filter row for the matching typed '
        'filter inputs (MzTableFiltering.inputFor). The page writes each '
        'edit (TableData.onEdit, with undo).',
    table: MzTable(
      delegate: data.rows,
      columns: data.columns,
      columnHiding: columnHiding,
      pinning: tablePinning,
      controller: controller,
      sorting: data.sorting,
      filtering: data.filtering(filterRow: _filterRow),
      navigation: _cellNavigation
          ? const MzTableNavigation.cells()
          : const MzTableNavigation.rows(),
      editing: data.editing(),
    ),
    controls: [
      ControlSection(
        title: 'Number (Salary, Projects)',
        children: [
          ChoiceControl<_NumberFormat>(
            label: 'Salary display',
            help: 'MzColumnType.number decimals / format',
            value: _numberFormat,
            options: {for (final f in _NumberFormat.values) f: f.label},
            onChanged: (v) => _update(() => _numberFormat = v),
          ),
          SwitchControl(
            label: 'Validate',
            help: 'MzColumnType.number(validate:)',
            value: _validate,
            onChanged: (v) => _update(() => _validate = v),
          ),
        ],
      ),
      ControlSection(
        title: 'Date (Start date)',
        children: [
          ChoiceControl<_DateFormat>(
            label: 'Date format',
            help: 'MzColumnType.date(format:), picker 2015 to today',
            value: _dateFormat,
            options: {for (final f in _DateFormat.values) f: f.label},
            onChanged: (v) => _update(() => _dateFormat = v),
          ),
        ],
      ),
      ControlSection(
        title: 'Boolean (Active, Remote)',
        children: [
          ChoiceControl<_Glyphs>(
            label: 'Glyphs',
            help: 'MzColumnType.boolean(checked:, unchecked:)',
            value: _glyphs,
            options: {for (final g in _Glyphs.values) g: g.label},
            onChanged: (v) => _update(() => _glyphs = v),
          ),
        ],
      ),
      ControlSection(
        title: 'Table',
        children: [
          SwitchControl(
            label: 'Filter row',
            help: 'MzTableFiltering.filterRow (inputs by column kind)',
            value: _filterRow,
            onChanged: (v) => setState(() => _filterRow = v),
          ),
          SwitchControl(
            label: 'Keyboard cell mode',
            help: 'MzTableNavigation.cells() (Enter / F2 edits)',
            value: _cellNavigation,
            onChanged: (v) => setState(() => _cellNavigation = v),
          ),
          ActionsControl(
            actions: {
              'Undo': data.canUndo ? data.undo : null,
              'Redo': data.canRedo ? data.redo : null,
            },
          ),
          ReadoutControl(listenable: data, text: _stateText),
        ],
      ),
      ControlSection(
        title: 'Parse helpers',
        children: [
          TextField(
            key: const ValueKey('parse-input'),
            controller: _parseInput,
            decoration: const InputDecoration(
              labelText: 'Text to parse',
              isDense: true,
              border: OutlineInputBorder(),
            ),
          ),
          ReadoutControl(listenable: _parseInput, text: _parseText),
          const HintControl(
            'MzColumnType.parseNumber, parseIsoDate and isoDate: the '
            "presets' own parsers. Try 2026-10-01, 1,234 or abc.",
          ),
        ],
      ),
    ],
  );
}
