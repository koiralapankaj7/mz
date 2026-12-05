import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// Fixed, per-item and content-sized row heights.
class RowHeightPage extends StatefulWidget {
  const RowHeightPage({super.key});

  @override
  State<RowHeightPage> createState() => _RowHeightPageState();
}

enum _HeightMode {
  fixed('One height (MzTable.itemExtent)'),
  perItem('Per row (MzTable.itemExtentBuilder)'),
  auto('Fit content (no itemExtent)');

  const _HeightMode(this.label);
  final String label;
}

class _RowHeightPageState extends State<RowHeightPage> with EmployeeTableData {
  _HeightMode _mode = _HeightMode.auto;
  double _height = 40;
  double _leadFactor = 2;
  int? _maxLines = 2;
  TextOverflow _overflow = TextOverflow.ellipsis;
  bool _tagsDrive = true;
  bool _windowed = true;

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => [
    columns.id(),
    columns.name(pin: MzColumnPin.leading),
    columns.level(),
    columns.column(
      MzColumn(
        id: 'bio',
        title: 'Bio (maxLines: ${_maxLines ?? 'null'})',
        width: columns.width('bio', 260),
        maxLines: _maxLines,
        textOverflow: _overflow,
        overflowTooltip: true,
      ),
      text: (e) => e.bio,
    ),
    MzColumn(
      id: 'tags',
      title: 'Tags (widget)',
      width: columns.width('tags', 170),
      drivesHeight: _tagsDrive ? null : false,
      cellBuilder: (context, cell) => switch (data.itemAt(cell.row)) {
        final e? => _Tags(
          tags: [
            e.department,
            e.city,
            if (e.remote) 'Remote',
            if (!e.active) 'Inactive',
          ],
        ),
        null => const SizedBox.shrink(),
      },
    ),
    columns.role(),
    columns.city(),
    columns.salary(),
  ];

  /// Rebuilds the columns after a column option changed, keeping widths,
  /// order and pins.
  void _rebuildColumns(VoidCallback change) {
    setState(() {
      change();
      data.columns = buildColumns(columns);
    });
  }

  bool _isLead(Employee e) => e.level.index >= Level.lead.index;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _buildPage(context),
  );

  Widget _buildPage(BuildContext context) => GalleryPage(
    title: 'Row height & auto height',
    description:
        'Rows take one height (MzTable.itemExtent), a height per row '
        '(MzTable.itemExtentBuilder: here leads and principals are taller), '
        'or, with neither, fit their content, at least the theme row '
        'height (MzTableThemeData.dataRowHeight): Bio '
        'wraps up to MzColumn.maxLines and the Tags widget column gets its '
        'natural height. Auto rows keep column windowing: wrapped text is '
        'measured from its paint metrics; widget columns that drive the '
        'height (MzColumn.drivesHeight) stay mounted in every row. Switch '
        'Tags to drivesHeight: false and its chips clip to the text '
        'height. Resize the Bio column to see rows re-wrap.',
    table: MzTableTheme.merge(
      data: MzTableThemeData(dataRowHeight: _height),
      child: MzTable(
        delegate: data.rows,
        columns: data.columns,
        columnHiding: columnHiding,
        pinning: tablePinning,
        controller: controller,
        sorting: data.sorting,
        columnResizing: columnResizing,
        itemExtent: _mode == _HeightMode.fixed ? _height : null,
        itemExtentBuilder: _mode == _HeightMode.perItem
            ? (i) => switch (data.itemAt(i)) {
                final e? when _isLead(e) => _height * _leadFactor,
                _ => _height,
              }
            : null,
        performance: MzTablePerformance(
          columnCacheExtent: _windowed ? 200 : double.infinity,
        ),
      ),
    ),
    controls: [
      ControlSection(
        title: 'Height',
        children: [
          ChoiceControl<_HeightMode>(
            label: 'Row height from',
            value: _mode,
            options: {for (final m in _HeightMode.values) m: m.label},
            onChanged: (v) => setState(() => _mode = v),
          ),
          SliderControl(
            label: 'Row height (theme minimum when fitting content)',
            value: _height,
            min: 28,
            max: 80,
            divisions: 26,
            onChanged: (v) => setState(() => _height = v),
          ),
          if (_mode == _HeightMode.perItem)
            SliderControl(
              label: 'Lead / principal rows ×',
              value: _leadFactor,
              min: 1,
              max: 3,
              divisions: 8,
              format: (v) => v.toStringAsFixed(2),
              onChanged: (v) => setState(() => _leadFactor = v),
            ),
          const HintControl(
            'MzTableTheme.merge(data: MzTableThemeData(dataRowHeight: '
            '…)); itemExtentBuilder: (i) => '
            'isLead(rows[i]) ? h × factor : h.',
          ),
        ],
      ),
      ControlSection(
        title: 'Bio text',
        children: [
          ChoiceControl<int?>(
            label: 'Bio max lines',
            help: 'MzColumn.maxLines (null: no limit)',
            value: _maxLines,
            options: const {1: '1', 2: '2', 3: '3', null: 'null (all)'},
            onChanged: (v) => _rebuildColumns(() => _maxLines = v),
          ),
          ChoiceControl<TextOverflow>(
            label: 'Bio overflow',
            help: 'MzColumn.textOverflow',
            value: _overflow,
            options: const {
              TextOverflow.ellipsis: 'ellipsis',
              TextOverflow.clip: 'clip',
              TextOverflow.fade: 'fade',
            },
            onChanged: (v) => _rebuildColumns(() => _overflow = v),
          ),
        ],
      ),
      ControlSection(
        title: 'Widget column',
        children: [
          SwitchControl(
            label: 'Tags drive the row height',
            help: 'MzColumn.drivesHeight: null (default) vs false',
            value: _tagsDrive,
            onChanged: (v) => _rebuildColumns(() => _tagsDrive = v),
          ),
          SwitchControl(
            label: 'Column windowing',
            help:
                'MzTable.columnCacheExtent: 200 (infinite lays out every '
                'cell)',
            value: _windowed,
            onChanged: (v) => setState(() => _windowed = v),
          ),
        ],
      ),
    ],
  );
}

/// Small chips that wrap onto more lines in a narrow cell.
class _Tags extends StatelessWidget {
  const _Tags({required this.tags});

  final List<String> tags;

  @override
  Widget build(BuildContext context) {
    final colors = MzTableTokens.of(context).colors;
    final style = Theme.of(context).textTheme.labelSmall
        ?.copyWith(color: colors.onSurface);
    return ClipRect(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              for (final tag in tags)
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.surfaceVariant,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    child: Text(tag, style: style),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
