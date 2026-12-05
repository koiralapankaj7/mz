import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// Painted cells with styled runs: [MzColumn.richText] keeps the painted
/// fast path (no widget per cell) while one cell mixes bold, grey and
/// coloured text.
class RichTextPage extends StatefulWidget {
  const RichTextPage({super.key});

  @override
  State<RichTextPage> createState() => _RichTextPageState();
}

class _RichTextPageState extends State<RichTextPage> with EmployeeTableData {
  bool _rich = true;
  int _lines = 2;
  bool _ellipsis = true;
  bool _end = false;
  bool _autoHeight = false;

  // Shared styles: equal spans share the painted text cache.
  static const _bold = TextStyle(fontWeight: FontWeight.w600);

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => [
    columns.name(pin: MzColumnPin.leading),
    _profile(),
    _pay(),
    columns.city(),
  ];

  /// Role in bold, level and place muted on the next line.
  MzColumn _profile() {
    final muted = TextStyle(color: columns.colors.outline);
    return columns.column(
      MzColumn(
        id: 'profile',
        title: 'Profile',
        width: columns.width('profile', 220, min: 80),
        richText: _rich
            ? columns.cell(
                (e) => TextSpan(
                  children: [
                    TextSpan(text: e.role, style: _bold),
                    TextSpan(text: ' · ${e.level.label}', style: muted),
                    TextSpan(text: '\n${e.city}, ${e.country}', style: muted),
                  ],
                ),
              )
            : null,
        maxLines: _lines,
        textOverflow: _ellipsis ? TextOverflow.ellipsis : TextOverflow.clip,
        cellStyle: MzCellStyle(
          alignment: _end
              ? AlignmentDirectional.centerEnd
              : AlignmentDirectional.centerStart,
        ),
        overflowTooltip: true,
      ),
      value: (e) => e.role,
      text: (e) => '${e.role} · ${e.level.label}\n${e.city}, ${e.country}',
    );
  }

  /// Salary, then the bonus in green (or grey at zero).
  MzColumn _pay() {
    final colors = columns.colors;
    final up = TextStyle(color: colors.success, fontWeight: FontWeight.w600);
    final zero = TextStyle(color: colors.outline);
    String salary(Employee e) => e.salary.toStringAsFixed(0);
    String bonus(Employee e) => '+${e.bonus.toStringAsFixed(1)} %';
    return columns.column(
      MzColumn(
        id: 'pay',
        title: 'Salary & bonus',
        width: columns.width('pay', 170, min: 80),
        richText: _rich
            ? columns.cell(
                (e) => TextSpan(
                  children: [
                    TextSpan(text: salary(e)),
                    TextSpan(
                      text: '  ${bonus(e)}',
                      style: e.bonus == 0 ? zero : up,
                    ),
                  ],
                ),
              )
            : null,
        numeric: true,
        overflowTooltip: true,
      ),
      value: (e) => e.salary,
      text: (e) => '${salary(e)}  ${bonus(e)}',
    );
  }

  void _set(VoidCallback change) {
    setState(() {
      change();
      data.columns = buildColumns(columns);
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _page(context),
  );

  Widget _page(BuildContext context) => GalleryPage(
    title: 'Rich text cells',
    description:
        'MzColumn.richText returns a TextSpan per row: the row paints its '
        'styled runs (bold role, muted level and place, a green or grey '
        "bonus) with no widget per cell, under the column's textStyle. "
        'maxLines, textOverflow, textAlignment, rows sized to their '
        'content (no itemExtent) and fixed row heights work as for plain '
        'text; a cut-off cell shows its plain text (MzColumn.text) as a '
        'tooltip (MzCellTooltips), and copy and sort read text and value. '
        'A cell painter (MzTableStyle.painter) can paint any cell its '
        'own way. Plain text cells keep '
        'their cached single line; rich cells are laid out per span and '
        'width (cached), so use them where styles differ inside a cell.',
    table: MzTable(
      delegate: data.rows,
      columns: data.columns,
      columnHiding: columnHiding,
      columnResizing: columnResizing,
      pinning: tablePinning,
      controller: controller,
      sorting: data.sorting,
      tooltips: const MzCellTooltips(),
      itemExtent: _autoHeight ? null : 24.0 + 18 * _lines,
    ),
    controls: [
      ControlSection(
        title: 'Rich text',
        children: [
          SwitchControl(
            label: 'Rich text',
            help: 'MzColumn.richText (off: MzColumn.text)',
            value: _rich,
            onChanged: (v) => _set(() => _rich = v),
          ),
          ChoiceControl<int>(
            label: 'Profile lines',
            help: 'MzColumn.maxLines',
            value: _lines,
            options: const {1: '1', 2: '2', 3: '3'},
            onChanged: (v) => _set(() => _lines = v),
          ),
          SwitchControl(
            label: 'Ellipsis',
            help: 'MzColumn.textOverflow (off: clip)',
            value: _ellipsis,
            onChanged: (v) => _set(() => _ellipsis = v),
          ),
          SwitchControl(
            label: 'Align to the end',
            help: 'MzColumn.textAlignment',
            value: _end,
            onChanged: (v) => _set(() => _end = v),
          ),
          SwitchControl(
            label: 'Size rows to content',
            help: 'MzTable.itemExtent: null (off: 24 + 18 per line)',
            value: _autoHeight,
            onChanged: (v) => setState(() => _autoHeight = v),
          ),
          const HintControl(
            'Narrow the Profile column to see ellipsis, clipping and the '
            'tooltip with the plain text.',
          ),
        ],
      ),
    ],
  );
}
