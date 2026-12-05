import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/data/index_table_data.dart';

/// The detail panel of an employee row: bio, a few stats and (optionally)
/// a nested table of the employee's projects.
class EmployeeDetailPanel extends StatelessWidget {
  const EmployeeDetailPanel({
    required this.employee,
    required this.nestedTable,
    super.key,
  });

  final Employee employee;

  /// Whether the projects show in a nested [MzTable].
  final bool nestedTable;

  @override
  Widget build(BuildContext context) {
    final colors = MzTableTokens.of(context).colors;
    final text = Theme.of(context).textTheme;
    final e = employee;
    final stats = <String, String>{
      'Salary': e.salary.toStringAsFixed(0),
      'Bonus': '${e.bonus.toStringAsFixed(1)} %',
      'Rating': '${e.rating} / 5',
      'Utilization': '${(e.utilization * 100).round()} %',
      'Tenure': '${e.tenure} y',
      'Projects': '${e.projects}',
    };
    final summary = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${e.name} · ${e.role}, ${e.level.label}',
          style: text.titleSmall?.copyWith(color: colors.onSurface),
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 4),
        Text(
          e.bio,
          style: text.bodySmall?.copyWith(color: colors.onSurface),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final MapEntry(:key, :value) in stats.entries)
              DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.all(color: colors.outline),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  child: Text(
                    '$key: $value',
                    style: text.labelSmall?.copyWith(color: colors.onSurface),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
    return ColoredBox(
      color: colors.surfaceVariant,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 560;
          return Padding(
            padding: EdgeInsetsDirectional.fromSTEB(wide ? 40 : 16, 8, 12, 8),
            child: nestedTable && e.projects > 0
                ? wide
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              child: SingleChildScrollView(child: summary),
                            ),
                            const SizedBox(width: 12),
                            SizedBox(
                              width: 380,
                              child: ProjectsTable(employee: e),
                            ),
                          ],
                        )
                      : SingleChildScrollView(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              summary,
                              const SizedBox(height: 8),
                              SizedBox(
                                height: 140,
                                child: ProjectsTable(employee: e),
                              ),
                            ],
                          ),
                        )
                : SingleChildScrollView(child: summary),
          );
        },
      ),
    );
  }
}

/// One project of an employee (sample data for the nested table).
class Project {
  const Project(this.id, this.name, this.hours, this.status);

  final int id;
  final String name;
  final int hours;
  final String status;

  static const _names = [
    'Atlas',
    'Borealis',
    'Cobalt',
    'Delta',
    'Ember',
    'Fjord',
    'Granite',
    'Harbor',
  ];
  static const _statuses = ['Planned', 'Active', 'Blocked', 'Done'];

  /// The projects of [employee], derived from its id.
  static List<Project> of(Employee employee) => [
    for (var i = 0; i < employee.projects; i++)
      Project(
        i,
        _names[(employee.id + i) % _names.length],
        8 + (employee.id * 7 + i * 13) % 120,
        _statuses[(employee.id + i) % _statuses.length],
      ),
  ];
}

/// A small nested table of an employee's projects, sortable by its
/// headers (the table reports the sort; [IndexTableData] sorts the list).
class ProjectsTable extends StatefulWidget {
  const ProjectsTable({required this.employee, super.key});

  final Employee employee;

  @override
  State<ProjectsTable> createState() => _ProjectsTableState();
}

class _ProjectsTableState extends State<ProjectsTable> {
  late final _rows = IndexTableData<Project>(
    items: Project.of(widget.employee),
    keyOf: (p) => '${p.id}',
  );

  /// The columns, reading each row's project from [_rows].
  late final List<MzColumnNode> _columns = [
    withItemReads<Project>(
      _rows.itemAt,
      const MzColumn(id: 'name', title: 'Project'),
      text: (p) => p.name,
    ),
    withItemReads<Project>(
      _rows.itemAt,
      MzColumn(
        id: 'hours',
        title: 'Hours',
        width: const MzColumnWidth.fixed(80),
        type: MzColumnType.number(value: (row) => _rows.itemAt(row)?.hours),
      ),
      value: (p) => p.hours,
    ),
    withItemReads<Project>(
      _rows.itemAt,
      const MzColumn(
        id: 'status',
        title: 'Status',
        width: MzColumnWidth.fixed(100),
      ),
      text: (p) => p.status,
    ),
  ];

  @override
  void initState() {
    super.initState();
    _rows
      ..columns = _columns
      ..addListener(_changed);
  }

  void _changed() => setState(() {});

  @override
  void dispose() {
    _rows.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MzTableTheme.merge(
    data: const MzTableThemeData(
      dataRowHeight: 28,
      headerTheme: MzTableRowThemeData(height: 30),
    ),
    child: MzTable(
      delegate: _rows.rows,
      columns: _rows.columns,
      sorting: _rows.sorting,
    ),
  );
}
