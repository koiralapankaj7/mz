import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// The essential table: a delegate over the page's rows, the columns and
/// the settings it shows, with the table-level switches every table has.
class QuickStartPage extends StatefulWidget {
  const QuickStartPage({super.key});

  @override
  State<QuickStartPage> createState() => _QuickStartPageState();
}

class _QuickStartPageState extends State<QuickStartPage>
    with EmployeeTableData {
  bool _header = true;
  bool _footer = true;
  bool _empty = false;
  bool _scrollbars = true;
  bool _windowed = true;
  bool _zebra = false;

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => columns.all();

  MzTableFooter get _totals => MzTableFooter(
    cellBuilder: (context, column) {
      final value = data.totals[column.id];
      final text = switch (column.id) {
        'name' => 'Total (${data.shownCount})',
        _ when value == null => '',
        _ =>
          '${column.aggregate?.name}: ${column.format?.call(value) ?? value}',
      };
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: Text(text, overflow: TextOverflow.ellipsis),
        ),
      );
    },
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _page(context),
  );

  Widget _page(BuildContext context) {
    final tokens = MzTableTokens.of(context);
    return GalleryPage(
      title: 'Quick start',
      description:
          'An MzTable over employees. The page owns all the data state '
          'in one IndexTableData (lib/data, over mz_collection): the rows with '
          'their sort and filters, and the columns with their widths, '
          'order, pins and visibility. The table shows them and reports '
          'what the user does, one event per callback (onSort, onResize, '
          'onReorder, onPinChanged, onChanged); the data applies it and the '
          'page builds again. The look comes from the app-root MzTableTheme. '
          'Click a header to sort (Shift+click adds a key), drag a header '
          'edge to resize, drag a header to reorder, hover a header for its '
          'menu (pin, hide), scroll both ways: Name stays pinned. Toggle '
          'the sections on the right.',
      table: MzTableTheme.merge(
        data: MzTableThemeData(
          scrollbars: MzTableScrollbars(thumbVisibility: _scrollbars),
          stripeDecoration: _zebra
              ? MzRowDecoration(color: tokens.colors.surfaceVariant)
              : null,
        ),
        child: MzTable(
          delegate: data.rows,
          columns: data.columns,
          controller: controller,
          sorting: data.sorting,
          filtering: data.filtering(filterRow: false),
          columnResizing: MzColumnResizing(onResize: data.onColumnResize),
          columnReordering: MzColumnReordering(onReorder: data.onColumnReorder),
          // On a phone the pinned columns that do not fit scroll with the
          // body instead of overlapping.
          pinning: MzTablePinning(
            budget: const MzPinBudget(keepOutermost: false),
            onPinChanged: data.onPinChanged,
          ),
          columnHiding: MzColumnHiding(onChanged: data.onColumnHiding),
          columnMenu: const MzColumnMenu(
            filterDialog: true,
            columnChooser: true,
          ),
          header: _header ? const MzTableHeader() : null,
          footer: _footer ? _totals : null,
          emptyBuilder: (context) => const Center(child: Text('No employees')),
          performance: MzTablePerformance(
            columnCacheExtent: _windowed ? 200 : double.infinity,
          ),
        ),
      ),
      controls: [
        ControlSection(
          title: 'Sections',
          children: [
            SwitchControl(
              label: 'Header',
              help: 'MzTable.header (null: none)',
              value: _header,
              onChanged: (v) => setState(() => _header = v),
            ),
            SwitchControl(
              label: 'Footer totals',
              help: 'MzTable.footer + MzColumn.aggregate',
              value: _footer,
              onChanged: (v) => setState(() => _footer = v),
            ),
            SwitchControl(
              label: 'Filter out every row',
              help: 'MzTable.emptyBuilder shows when no row is left',
              value: _empty,
              onChanged: (v) {
                setState(() => _empty = v);
                data.where = v ? (_) => false : null;
              },
            ),
            SwitchControl(
              label: 'Zebra rows',
              help: 'MzTableThemeData.stripeDecoration',
              value: _zebra,
              onChanged: (v) => setState(() => _zebra = v),
            ),
          ],
        ),
        ControlSection(
          title: 'Rendering',
          children: [
            SwitchControl(
              label: 'Scrollbar thumbs always visible',
              help: 'MzTableThemeData.scrollbars',
              value: _scrollbars,
              onChanged: (v) => setState(() => _scrollbars = v),
            ),
            SwitchControl(
              label: 'Column windowing',
              help: 'columnCacheExtent: 200 (infinity mounts every cell)',
              value: _windowed,
              onChanged: (v) => setState(() => _windowed = v),
            ),
          ],
        ),
        ControlSection(
          title: 'Rows and controller',
          children: [
            ActionsControl(
              actions: {
                'Clear sort': () => data.sortKeys = const [],
                // Name is pinned: only the rows scroll.
                'Reveal last row': () =>
                    controller.revealCell(data.rows.rowCount - 1, 'name'),
                'Reveal first row': () => controller.revealCell(0, 'name'),
              },
            ),
            ReadoutControl(
              listenable: data,
              text: () {
                final keys = [
                  for (final k in data.sortKeys)
                    '${k.columnId} ${k.order.name}',
                ];
                return 'sortKeys: ${keys.join(', ')}';
              },
            ),
          ],
        ),
      ],
    );
  }
}
