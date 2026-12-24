import 'package:flutter/material.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// Sections of columns like Jira's Scope | Fields: two pinned column
/// groups whose columns resize as a chain (`MzResizeBehavior.cascade`)
/// and can be minimized to a strip (`MzColumnAction.minimize`,
/// `MzColumnMinimizeChange`).
class SectionColumnsPage extends StatefulWidget {
  const SectionColumnsPage({super.key});

  @override
  State<SectionColumnsPage> createState() => _SectionColumnsPageState();
}

class _SectionColumnsPageState extends State<SectionColumnsPage>
    with EmployeeTableData {
  static const MzColumnPin _pin = MzColumnPin.leading;
  static const _fields = ['department', 'role', 'city', 'email'];

  MzResizeBehavior _behavior = MzResizeBehavior.cascade;
  double _extent = 44;

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => [
    MzColumnGroup(
      id: 'scope',
      label: 'Scope',
      children: [
        columns.column(
          MzColumn(
            id: 'name',
            title: 'Name',
            width: columns.width('name', 150, min: 100),
            pin: _pin,
          ),
          text: (e) => e.name,
        ),
      ],
    ),
    MzColumnGroup(
      id: 'fields',
      label: 'Fields',
      children: [
        _field(columns, 'department', 'Department', (e) => e.department),
        _field(columns, 'role', 'Role', (e) => e.role),
        _field(columns, 'city', 'City', (e) => e.city),
        _field(columns, 'email', 'Email', (e) => e.email, width: 150),
      ],
    ),
    columns.level(),
    columns.country(),
  ];

  MzColumn _field(
    EmployeeColumns columns,
    String id,
    String title,
    String Function(Employee e) text, {
    double width = 110,
  }) => columns.column(
    MzColumn(
      id: id,
      title: title,
      width: columns.width(id, width),
      pin: _pin,
      actions: const {
        MzColumnAction.resize,
        MzColumnAction.reorder,
        MzColumnAction.pin,
        MzColumnAction.hide,
        MzColumnAction.minimize,
        MzColumnAction.select,
        MzColumnAction.menu,
      },
    ),
    text: text,
  );

  String _stateText() {
    String widthOf(MzColumn c) => switch (c.width) {
      MzResizableColumnWidth(:final initial) => '${initial.round()} px',
      _ => '-',
    };
    final widths = [
      for (final c in data.leaves)
        if (c.minimized)
          '${c.id}: minimized (${widthOf(c)} kept)'
        else
          '${c.id}: ${widthOf(c)}',
    ];
    return widths.join('\n');
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _page(context),
  );

  Widget _page(BuildContext context) => GalleryPage(
    title: 'Section columns',
    description:
        'Two pinned column groups, like the Scope and Fields sections of a '
        'Jira plan. Under MzResizeBehavior.cascade a column edge moves '
        'along the chain of its siblings: the columns before it grow '
        '(the grabbed one first, then the one before it once it is at '
        'its maximum) while the columns after it give up the width, '
        'nearest first. The last edge of a group has nothing after it, '
        'so dragging it resizes the whole section. Field columns are '
        'MzColumnAction.minimize: use the column menu or the buttons; '
        'the strip shows the name on its side and a tap restores it.',
    table: MzTable(
      delegate: data.rows,
      columns: data.columns,
      columnHiding: columnHiding,
      pinning: MzTablePinning(
        budget: pinBudget,
        minimizedExtent: _extent,
        onPinChanged: data.onPinChanged,
      ),
      controller: controller,
      sorting: data.sorting,
      filtering: data.filtering(filterRow: false),
      columnMenu: const MzColumnMenu(filterDialog: true, columnChooser: true),
      columnResizing: MzColumnResizing(
        behavior: _behavior,
        onResize: data.onColumnResize,
      ),
    ),
    controls: [
      ControlSection(
        title: 'Resizing',
        children: [
          ChoiceControl<MzResizeBehavior>(
            label: 'Behaviour',
            help: 'MzColumnResizing.behavior',
            value: _behavior,
            options: {for (final b in MzResizeBehavior.values) b: b.name},
            onChanged: (v) => setState(() => _behavior = v),
          ),
        ],
      ),
      ControlSection(
        title: 'Minimize',
        children: [
          ActionsControl(
            actions: {
              'Minimize all fields': () => data.onColumnHiding(
                const MzColumnMinimizeChange(_fields, minimized: true),
              ),
              'Restore all': () => data.onColumnHiding(
                const MzColumnMinimizeChange(_fields, minimized: false),
              ),
            },
          ),
          SliderControl(
            label: 'Strip width',
            value: _extent,
            min: 28,
            max: 64,
            divisions: 36,
            format: (v) => '${v.round()} px',
            onChanged: (v) => setState(() => _extent = v),
          ),
          ReadoutControl(listenable: data, text: _stateText),
        ],
      ),
    ],
  );
}
