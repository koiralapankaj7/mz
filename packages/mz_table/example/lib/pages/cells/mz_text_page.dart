import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// The table's text path: painted cells laid out through the table's own
/// text cache, as paragraphs.
class MzTextPage extends StatefulWidget {
  const MzTextPage({super.key});

  @override
  State<MzTextPage> createState() => _MzTextPageState();
}

class _MzTextPageState extends State<MzTextPage> with EmployeeTableData {
  double _fontSize = 14;
  bool _bold = false;

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => [
    columns.id(pin: MzColumnPin.leading),
    columns.name(pin: MzColumnPin.leading),
    columns.department(),
    columns.role(),
    columns.city(),
    columns.country(),
    columns.salary(),
    columns.email(),
  ];

  void _touch(VoidCallback change) => setState(change);

  TextStyle get _style => TextStyle(
    fontSize: _fontSize,
    fontWeight: _bold ? FontWeight.w700 : FontWeight.w400,
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _page(context),
  );

  Widget _page(BuildContext context) {
    return GalleryPage(
      title: 'Text drawing',
      description:
          "A table lays its painted cells' text out through its own "
          'text cache: a value a row scrolled away from and back to is '
          'not laid out again. Try: change the font while scrolling, '
          'narrow a column to see the ellipsis.',
      table: DefaultTextStyle.merge(
        style: _style,
        child: MzTable(
          delegate: data.rows,
          columns: data.columns,
          columnResizing: columnResizing,
          controller: controller,
          sorting: data.sorting,
        ),
      ),
      controls: [
        ControlSection(
          title: 'Text',
          children: [
            SliderControl(
              label: 'Font size',
              value: _fontSize,
              min: 10,
              max: 28,
              divisions: 18,
              onChanged: (v) => _touch(() => _fontSize = v),
            ),
            SwitchControl(
              label: 'Bold',
              value: _bold,
              onChanged: (v) => _touch(() => _bold = v),
            ),
          ],
        ),
      ],
    );
  }
}
