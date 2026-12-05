import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/data/index_table_data.dart';

/// The gallery's employee columns for the rebuilt table
/// (`package:mz_table/mz_table.dart`), built once per page.
///
/// The rebuilt table reads its cells by row index: each column finds its
/// row's employee through [item] (`IndexTableData.itemAt`), and carries
/// the same reads per employee ([ItemReads], made by [withItemReads]), which
/// the page's [IndexTableData] reads to sort, filter, group, search, total
/// and write.
///
/// Every column has an [MzColumnWidth.resizable] width the app owns: a
/// resize's `MzColumnResizeEnd.applyTo` sets the new one. Colours of
/// painted extras (progress bars, rating stars) come from [colors], the
/// app-root [MzTableTokens] tokens.
class EmployeeColumns {
  EmployeeColumns({
    required this.item,
    required this.colors,
    this.editable = false,
    this.direction = TextDirection.ltr,
  });

  /// The employee a table row shows (null for a row without one).
  final Employee? Function(int row) item;

  /// Design tokens of the app root ([MzTableTokens.of]); rebuild the columns
  /// after changing them (theme switch).
  MzTableColors colors;

  /// The ambient [Directionality]; painted progress bars fill from its
  /// start side. Rebuild the columns after changing it.
  TextDirection direction;

  /// Whether columns get writers and editors.
  final bool editable;

  /// A resizable width for column [id], starting at [initial].
  MzColumnWidth width(Object id, double initial, {double min = 60}) =>
      MzColumnWidth.resizable(initial, minExtent: min, maxExtent: 640);

  /// [column] with its reads per employee ([withItemReads]).
  MzColumn column(
    MzColumn column, {
    String Function(Employee e)? text,
    Object? Function(Employee e)? value,
    Employee Function(Employee e, Object? value)? write,
    Object? Function(Employee e, Object? value)? validate,
  }) => withItemReads<Employee>(
    item,
    column,
    text: text,
    value: value,
    write: editable ? write : null,
    validate: validate,
  );

  /// A read of a row's employee, for a column's cell callbacks.
  R? Function(int row) cell<R>(R? Function(Employee e) read) => (row) {
    final e = item(row);
    return e == null ? null : read(e);
  };

  /// The text editor of an editable column.
  MzCellEditorBuilder? get textEditor => editable ? employeeTextEditor : null;

  MzColumn id({MzColumnPin pin = MzColumnPin.none}) => column(
    MzColumn(
      id: 'id',
      title: 'ID',
      width: width('id', 72, min: 48),
      pin: pin,
      type: MzColumnType.number(value: cell((e) => e.id)),
    ),
    value: (e) => e.id,
  );

  MzColumn name({MzColumnPin pin = MzColumnPin.none, bool notes = true}) =>
      column(
        MzColumn(
          id: 'name',
          title: 'Name',
          width: width('name', 180),
          pin: pin,
          overflowTooltip: true,
          noteOf: notes ? cell((e) => e.note) : null,
          editor: textEditor,
        ),
        text: (e) => e.name,
        validate: (e, value) =>
            '${value ?? ''}'.trim().isEmpty ? 'Name is required' : null,
        write: (e, value) => e..name = '${value ?? ''}',
      );

  MzColumn email() => column(
    MzColumn(
      id: 'email',
      title: 'Email',
      width: width('email', 240),
      overflowTooltip: true,
      editor: textEditor,
    ),
    text: (e) => e.email,
    validate: (e, value) =>
        '${value ?? ''}'.contains('@') ? null : 'Enter an email address',
    write: (e, value) => e..email = '${value ?? ''}',
  );

  MzColumn department() => column(
    MzColumn(
      id: 'department',
      title: 'Department',
      width: width('department', 140),
      type: MzColumnType.choice<String>(
        value: cell((e) => e.department),
        options: EmployeeData.departments,
        editable: editable,
      ),
    ),
    value: (e) => e.department,
    write: (e, value) => e..department = value as String? ?? '',
  );

  MzColumn role() => column(
    MzColumn(
      id: 'role',
      title: 'Role',
      width: width('role', 160),
      editor: textEditor,
    ),
    text: (e) => e.role,
    write: (e, value) => e..role = '${value ?? ''}',
  );

  MzColumn level() => column(
    MzColumn(
      id: 'level',
      title: 'Level',
      width: width('level', 110),
      type: MzColumnType.choice<Level>(
        value: cell((e) => e.level),
        options: Level.values,
        labelOf: (level) => level.label,
        editable: editable,
      ),
    ),
    // A choice sorts and filters by its label.
    value: (e) => e.level.label,
    write: (e, value) => e
      ..level = switch (value) {
        final Level level => level,
        final String label => Level.values.firstWhere(
          (l) => l.label.toLowerCase() == label.trim().toLowerCase(),
          orElse: () => e.level,
        ),
        _ => e.level,
      },
  );

  MzColumn city() => column(
    MzColumn(
      id: 'city',
      title: 'City',
      width: width('city', 130),
      editor: textEditor,
    ),
    text: (e) => e.city,
    write: (e, value) => e..city = '${value ?? ''}',
  );

  MzColumn country() => column(
    MzColumn(
      id: 'country',
      filterKind: MzFilterInputKind.set,
      title: 'Country',
      width: width('country', 120),
    ),
    text: (e) => e.country,
  );

  MzColumn startDate() => column(
    MzColumn(
      id: 'start',
      title: 'Start date',
      width: width('start', 130),
      type: MzColumnType.date(
        value: cell((e) => e.startDate),
        lastDate: EmployeeData.today,
        editable: editable,
      ),
    ),
    value: (e) => e.startDate,
    write: (e, value) => e..startDate = value as DateTime? ?? e.startDate,
  );

  MzColumn salary({MzAggregate? aggregate = MzAggregate.sum}) => column(
    MzColumn(
      id: 'salary',
      title: 'Salary',
      width: width('salary', 130),
      aggregate: aggregate,
      type: MzColumnType.number(
        value: cell((e) => e.salary),
        decimals: 0,
        editable: editable,
      ),
    ),
    value: (e) => e.salary,
    validate: (e, value) =>
        value is! num || value < 0 ? 'Salary must be positive' : null,
    write: (e, value) => e..salary = (value as num? ?? e.salary).toDouble(),
  );

  MzColumn bonus() => column(
    MzColumn(
      id: 'bonus',
      title: 'Bonus %',
      width: width('bonus', 100),
      aggregate: MzAggregate.avg,
      type: MzColumnType.number(
        value: cell((e) => e.bonus),
        decimals: 1,
        editable: editable,
      ),
    ),
    value: (e) => e.bonus,
    validate: (e, value) =>
        value is! num || value < 0 || value > 50 ? 'Bonus is 0 to 50 %' : null,
    write: (e, value) => e..bonus = (value as num? ?? e.bonus).toDouble(),
  );

  MzColumn rating() => column(
    MzColumn(
      id: 'rating',
      filterKind: MzFilterInputKind.number,
      title: 'Rating',
      width: width('rating', 120),
      cellStyle: MzCellStyle.from(textStyle: TextStyle(color: colors.warning)),
      aggregate: MzAggregate.avg,
      parse: (text) => int.tryParse(text.trim()) ?? text.trim().length,
      editor: textEditor,
    ),
    value: (e) => e.rating,
    text: (e) => '★' * e.rating,
    validate: (e, value) =>
        value is int && value >= 1 && value <= 5 ? null : 'Rating is 1 to 5',
    write: (e, value) => e..rating = value! as int,
  );

  MzColumn utilization() => column(
    MzColumn(
      id: 'utilization',
      filterKind: MzFilterInputKind.number,
      title: 'Utilization',
      width: width('utilization', 140),
      format: (v) => v is num ? '${(v * 100).round()} %' : '',
      paint: MzCellPaints.progress(
        (row) => item(row)?.utilization ?? 0,
        color: colors.primary,
        track: colors.surfaceVariant,
        textDirection: direction,
      ),
      aggregate: MzAggregate.avg,
    ),
    value: (e) => e.utilization,
  );

  MzColumn projects() => column(
    MzColumn(
      id: 'projects',
      title: 'Projects',
      width: width('projects', 100),
      aggregate: MzAggregate.sum,
      type: MzColumnType.number(
        value: cell((e) => e.projects),
        editable: editable,
      ),
    ),
    value: (e) => e.projects,
    write: (e, value) => e..projects = (value as num? ?? e.projects).toInt(),
  );

  MzColumn active() => column(
    MzColumn(
      id: 'active',
      title: 'Active',
      width: width('active', 80),
      type: MzColumnType.boolean(
        value: cell((e) => e.active),
        editable: editable,
      ),
    ),
    value: (e) => e.active,
    write: (e, value) => e..active = value! as bool,
  );

  MzColumn remote() => column(
    MzColumn(
      id: 'remote',
      title: 'Remote',
      width: width('remote', 84),
      type: MzColumnType.boolean(
        value: cell((e) => e.remote),
        editable: editable,
      ),
    ),
    value: (e) => e.remote,
    write: (e, value) => e..remote = value! as bool,
  );

  MzColumn bio({int? maxLines = 1}) => column(
    MzColumn(
      id: 'bio',
      title: 'Bio',
      width: width('bio', 280),
      maxLines: maxLines,
      overflowTooltip: true,
      editor: textEditor,
    ),
    text: (e) => e.bio,
    write: (e, value) => e..bio = '${value ?? ''}',
  );

  /// Every column, name pinned to the leading edge.
  List<MzColumnNode> all() => [
    id(),
    name(pin: MzColumnPin.leading),
    email(),
    department(),
    role(),
    level(),
    city(),
    country(),
    startDate(),
    salary(),
    bonus(),
    rating(),
    utilization(),
    projects(),
    active(),
    remote(),
    bio(),
  ];

  /// A compact set for pages that focus on one feature.
  List<MzColumnNode> compact() => [
    id(),
    name(),
    department(),
    level(),
    city(),
    startDate(),
    salary(),
    rating(),
    active(),
  ];
}

/// The text editor of an editable employee column (a top-level function,
/// so the table sees the same editor on every build).
Widget employeeTextEditor(
  BuildContext context,
  MzTableVicinity cell,
  MzEditDraft draft,
) => MzCellTextEditor(cell: cell, draft: draft);
