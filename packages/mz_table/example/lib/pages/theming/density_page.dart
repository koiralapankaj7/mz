import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/gallery_page.dart';
import 'package:mz_table_example/shell/gallery_settings.dart';

/// Row and header heights from a density: per table with
/// [MzTableThemeData.withDensity], or app-wide through the tokens'
/// [MzTableTokens.density].
class DensityPage extends StatefulWidget {
  const DensityPage({super.key});

  @override
  State<DensityPage> createState() => _DensityPageState();
}

class _DensityPageState extends State<DensityPage> with EmployeeTableData {
  /// The page-local density; null follows the app root.
  MzTableDensity? _local;
  bool _compare = false;
  bool _grouped = false;
  bool _filterRow = false;

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => columns.compact();

  MzTableThemeData? get _style => switch (_local) {
    final density? => const MzTableThemeData().withDensity(density),
    null => null,
  };

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _buildPage(context),
  );

  Widget _buildPage(BuildContext context) {
    final settings = GallerySettingsScope.of(context);
    final resolved = MzTableTheme.of(context).merge(_style);
    final source = switch (_local) {
      final local? => 'local style (${local.name})',
      null => 'tokens (${settings.density.name})',
    };
    final table = _compare
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final density in MzTableDensity.values) ...[
                if (density != MzTableDensity.values.first)
                  const VerticalDivider(width: 8),
                Expanded(child: _DensityTable(density: density)),
              ],
            ],
          )
        : MzTableTheme.merge(
            data: _style ?? const MzTableThemeData(),
            child: MzTable(
              delegate: data.rows,
              columns: data.columns,
              columnHiding: columnHiding,
              pinning: tablePinning,
              controller: controller,
              sorting: data.sorting,
              filtering: data.filtering(filterRow: _filterRow),
              grouping: data.grouping(),
              columnResizing: columnResizing,
            ),
          );
    return GalleryPage(
      title: 'Density',
      description:
          'Two ways to set row and header heights. (1) App-wide: the '
          'tokens carry an MzTableDensity (MzTableTokens.density; the gallery '
          'sets it from the density button in the top bar or the "App root" '
          'choice here) and MzTableThemeData.fromTokens turns it into '
          'heights, so EVERY table of the gallery follows. (2) Per table: '
          'style: MzTableThemeData().withDensity(MzTableDensity.compact) '
          'sets dataRowHeight and headerTheme / groupTheme heights for this '
          'table only and wins over the app root. MzTableDensity presets: '
          'compact 28 / 32, standard 48 / 48, comfortable 52 / 56 px '
          '(row / header). Switch "Compare side by side" to see the three '
          'presets at once.',
      table: table,
      controls: [
        ControlSection(
          title: 'App root (every table)',
          children: [
            ChoiceControl<MzTableDensity>(
              label: 'Token density',
              help: 'GallerySettings.density → MzTableTokens.density',
              value: settings.density,
              options: {for (final d in MzTableDensity.values) d: d.name},
              onChanged: (v) => settings.density = v,
            ),
          ],
        ),
        ControlSection(
          title: 'This table only',
          children: [
            ChoiceControl<int>(
              label: 'Local density',
              help: 'MzTable.style: MzTableThemeData().withDensity(...)',
              value: _local?.index ?? -1,
              options: {
                -1: 'none (follow the app root)',
                for (final d in MzTableDensity.values) d.index: _label(d),
              },
              onChanged: (v) => setState(
                () => _local = v < 0 ? null : MzTableDensity.values[v],
              ),
            ),
            SwitchControl(
              label: 'Compare side by side',
              help: 'three tables, one per MzTableDensity',
              value: _compare,
              onChanged: (v) => setState(() => _compare = v),
            ),
            SwitchControl(
              label: 'Group by Department',
              help: 'group rows use groupTheme.height',
              value: _grouped,
              onChanged: (v) {
                setState(() => _grouped = v);
                data.groupBy = v ? ['department'] : [];
              },
            ),
            SwitchControl(
              label: 'Filter row',
              help: 'filterRowHeight follows the header height',
              value: _filterRow,
              onChanged: (v) => setState(() => _filterRow = v),
            ),
          ],
        ),
        ControlSection(
          title: 'Resolved heights',
          children: [
            HintControl(
              'rowHeight ${resolved.rowHeight.round()}, headerHeight '
              '${resolved.headerHeight.round()}, group row '
              '${(resolved.groupTheme?.height ?? resolved.rowHeight).round()}'
              ', filterRowHeight ${resolved.filterRowHeight.round()} px\n'
              'from: $source',
            ),
          ],
        ),
      ],
    );
  }
}

/// A small table at one [density], for the side-by-side comparison.
class _DensityTable extends StatefulWidget {
  const _DensityTable({required this.density});

  final MzTableDensity density;

  @override
  State<_DensityTable> createState() => _DensityTableState();
}

class _DensityTableState extends State<_DensityTable> with EmployeeTableData {
  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => [
    columns.name(),
    columns.department(),
    columns.salary(),
  ];

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.all(8),
        child: Text(
          'withDensity(MzTableDensity.${widget.density.name})',
          style: Theme.of(context).textTheme.labelMedium,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      Expanded(
        child: MzTableTheme.merge(
          data: const MzTableThemeData().withDensity(widget.density),
          child: MzTable(
            delegate: data.rows,
            columns: data.columns,
            columnHiding: columnHiding,
            pinning: tablePinning,
            controller: controller,
            sorting: data.sorting,
          ),
        ),
      ),
    ],
  );
}

/// A density's name and its row / header heights.
String _label(MzTableDensity density) {
  final theme = const MzTableThemeData().withDensity(density);
  return '${density.name} (${theme.rowHeight.round()} / '
      '${theme.headerHeight.round()})';
}
