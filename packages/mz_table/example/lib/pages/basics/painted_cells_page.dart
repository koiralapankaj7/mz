import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/event_log.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// Which table-level painter describes the painted cells.
enum _PainterMode {
  none('None (columns paint their text / paint)'),
  cellPainter('MzTableStyle.painter');

  const _PainterMode(this.label);

  final String label;
}

/// Text-first painted columns, custom paint, a table cell painter and
/// widget cells side by side.
class PaintedCellsPage extends StatefulWidget {
  const PaintedCellsPage({super.key});

  @override
  State<PaintedCellsPage> createState() => _PaintedCellsPageState();
}

class _PaintedCellsPageState extends State<PaintedCellsPage>
    with EmployeeTableData {
  final _log = EventLog();

  _PainterMode _painter = _PainterMode.none;
  bool _windowed = true;
  bool _autoRowHeight = false;
  bool _boldNames = true;
  int? _bioMaxLines = 1;
  TextOverflow _bioOverflow = TextOverflow.ellipsis;
  AlignmentGeometry _bioAlignment = AlignmentDirectional.centerStart;

  static const _maxLines = <int?, String>{
    1: '1',
    2: '2',
    3: '3',
    null: 'null (no limit)',
  };

  static const _overflows = <TextOverflow, String>{
    TextOverflow.ellipsis: 'ellipsis',
    TextOverflow.clip: 'clip',
    TextOverflow.fade: 'fade',
    TextOverflow.visible: 'visible',
  };

  static final _alignments = <AlignmentGeometry, String>{
    AlignmentDirectional.centerStart: 'centerStart',
    AlignmentDirectional.center: 'center',
    AlignmentDirectional.centerEnd: 'centerEnd',
    AlignmentDirectional.topStart: 'topStart',
  };

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) {
    final colors = columns.colors;
    return [
      columns.id(),
      columns.column(
        MzColumn(
          id: 'name',
          title: 'Name',
          width: columns.width('name', 170),
          cellStyle: MzCellStyle.from(
            textStyle: _boldNames
                ? const TextStyle(fontWeight: FontWeight.w600)
                : null,
          ),
        ),
        text: (e) => e.name,
      ),
      columns.column(
        MzColumn(
          id: 'active',
          title: 'Status',
          width: columns.width('active', 76),
          paint: _icon(
            (e) => e.active ? Icons.check_circle : Icons.cancel,
            color: (e) => e.active ? colors.success : colors.error,
          ),
          tooltip: columns.cell((e) => e.active ? 'Active' : 'Inactive'),
        ),
        value: (e) => e.active ? 1 : 0,
      ),
      columns.column(
        MzColumn(
          id: 'remote',
          title: 'Office',
          width: columns.width('remote', 76),
          paint: _icon(
            (e) => e.remote ? Icons.home_outlined : Icons.apartment,
            color: (e) => colors.onSurface,
            size: 20,
          ),
          tooltip: columns.cell((e) => e.remote ? 'Remote' : 'In office'),
        ),
        value: (e) => e.remote ? 1 : 0,
      ),
      columns.column(
        MzColumn(
          id: 'utilization',
          title: 'Utilization',
          width: columns.width('utilization', 140),
          paint: MzCellPaints.progress(
            (row) => columns.item(row)?.utilization ?? 0,
            color: colors.primary,
            track: colors.surfaceVariant,
            textDirection: columns.direction,
            thickness: 8,
          ),
          tooltip: columns.cell(
            (e) => '${(e.utilization * 100).round()} % booked',
          ),
        ),
        value: (e) => e.utilization,
      ),
      columns.column(
        MzColumn(
          id: 'salary',
          title: 'Salary',
          width: columns.width('salary', 120),
          type: MzColumnType.number(
            value: columns.cell((e) => e.salary),
            decimals: 0,
          ),
        ),
        value: (e) => e.salary,
      ),
      columns.column(
        MzColumn(
          id: 'level',
          title: 'Level',
          width: columns.width('level', 120),
          // The painter mode's senior levels mount a Chip: a widget
          // column, whose other cells show the level in the Material
          // theme's small body text, read from the row's context.
          cellBuilder: _painter == _PainterMode.cellPainter ? _levelCell : null,
        ),
        text: (e) => e.level.label,
        value: (e) => e.level.index,
      ),
      columns.column(
        MzColumn(
          id: 'team',
          title: 'Team (widget)',
          width: columns.width('team', 150),
          cellBuilder: (context, cell) {
            final e = columns.item(cell.row);
            if (e == null) return const SizedBox.shrink();
            return Align(
              alignment: AlignmentDirectional.centerStart,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: ActionChip(
                  label: Text(e.department, overflow: TextOverflow.ellipsis),
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  onPressed: () => _log.add('ActionChip ${e.department}'),
                ),
              ),
            );
          },
        ),
        text: (e) => e.department,
      ),
      MzColumn(
        id: 'promote',
        title: 'Action (widget)',
        width: columns.width('promote', 120),
        cellBuilder: (context, cell) {
          final e = columns.item(cell.row);
          if (e == null) return const SizedBox.shrink();
          return Center(
            child: TextButton.icon(
              onPressed: () => _log.add('Promote ${e.name}'),
              icon: const Icon(Icons.trending_up, size: 18),
              label: const Text('Promote'),
            ),
          );
        },
      ),
      columns.column(
        MzColumn(
          id: 'bio',
          title: 'Bio',
          width: columns.width('bio', 260),
          maxLines: _bioMaxLines,
          textOverflow: _bioOverflow,
          cellStyle: MzCellStyle(alignment: _bioAlignment),
        ),
        text: (e) => e.bio,
      ),
    ];
  }

  @override
  void dispose() {
    _log.dispose();
    for (final painter in _glyphs.values) {
      painter.dispose();
    }
    super.dispose();
  }

  void _setColumnOption(VoidCallback change) {
    setState(() {
      change();
      data.columns = buildColumns(columns);
    });
  }

  /// The laid-out icon glyphs, by icon, colour and size (a handful).
  final _glyphs = <(IconData, Color, double), TextPainter>{};

  /// An [MzColumn.paint] that draws `icon(e)` in `color(e)`, centred in
  /// the cell, as an `Icon` paints its font glyph: no widget per cell.
  MzCellPaintCallback _icon(
    IconData? Function(Employee e) icon, {
    required Color Function(Employee e) color,
    double size = 18,
  }) => (canvas, rect, row) {
    final e = columns.item(row);
    final data = e == null ? null : icon(e);
    if (e == null || data == null) return;
    final glyph = _glyphs.putIfAbsent(
      (data, color(e), size),
      () => TextPainter(
        textDirection: TextDirection.ltr,
        text: TextSpan(
          text: String.fromCharCode(data.codePoint),
          style: TextStyle(
            fontFamily: data.fontFamily,
            package: data.fontPackage,
            fontSize: size,
            height: 1,
            color: color(e),
          ),
        ),
      )..layout(),
    );
    glyph.paint(
      canvas,
      rect.center - Offset(glyph.width / 2, glyph.height / 2),
    );
  };

  /// The level cell of the painter mode: a Chip for senior levels, the
  /// label in the Material theme's small body text for the rest.
  Widget _levelCell(BuildContext context, MzTableVicinity cell) {
    final e = columns.item(cell.row);
    if (e == null) return const SizedBox.shrink();
    if (e.level.index >= Level.lead.index) {
      return Align(
        alignment: AlignmentDirectional.centerStart,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Chip(
            avatar: const Icon(Icons.star, size: 16),
            label: Text(e.level.label),
            visualDensity: VisualDensity.compact,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
        ),
      );
    }
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Text(
          e.level.label,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
    );
  }

  /// Paints [text] in [style] into [inner], [align]ed, at most
  /// [maxLines] lines with an ellipsis, centred vertically, as a
  /// `RenderParagraph` lays out and paints its `TextPainter`.
  static void _paintText(
    Canvas canvas,
    Rect inner,
    String text,
    TextStyle style,
    TextAlign align,
    int maxLines,
    MzCellPaintDetails details,
  ) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textAlign: align,
      textDirection: details.textDirection,
      textScaler: details.textScaler,
      maxLines: maxLines,
      ellipsis: '…',
    )..layout(minWidth: inner.width, maxWidth: inner.width);
    painter
      ..paint(canvas, Offset(inner.left, inner.center.dy - painter.height / 2))
      ..dispose();
  }

  /// MzTableStyle.painter: salary bands with a token background and end
  /// alignment, bio as a justified two-line paragraph; every other column
  /// paints its own text (false).
  bool _cellPainter(Canvas canvas, Rect rect, MzCellPaintDetails details) {
    final e = columns.item(details.row);
    if (e == null) return false;
    final colors = columns.colors;
    switch (details.column.id) {
      case 'salary':
        final band = e.salary >= 110000
            ? colors.success.withValues(alpha: 0.18)
            : e.salary < 70000
            ? colors.warning.withValues(alpha: 0.18)
            : null;
        if (band != null) canvas.drawRect(rect, Paint()..color = band);
        final inner = const EdgeInsets.symmetric(horizontal: 8)
            .deflateRect(rect);
        if (inner.width <= 0) return true;
        _paintText(
          canvas,
          inner,
          MzColumn.defaultFormat(e.salary),
          details.textStyle.merge(
            const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
          ),
          TextAlign.end,
          1,
          details,
        );
        return true;
      case 'bio':
        final inner = const EdgeInsets.symmetric(
          horizontal: 8,
          vertical: 2,
        ).deflateRect(rect);
        if (inner.width <= 0) return true;
        canvas
          ..save()
          ..clipRect(rect);
        _paintText(
          canvas,
          inner,
          e.bio,
          details.textStyle,
          TextAlign.justify,
          2,
          details,
        );
        canvas.restore();
        return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _page(context),
  );

  Widget _page(BuildContext context) => GalleryPage(
    title: 'Painted & widget cells',
    description:
        'Most cells are painted by the row, with no widget per cell: '
        'MzColumn.text (with textStyle, textAlignment, maxLines and '
        'textOverflow), MzColumn.paint with an icon glyph (Status, Office) '
        'and MzCellPaints.progress (Utilization). Team and Action are '
        'widget cells (MzColumn.cellBuilder): click them. Switch the '
        'painter to MzTableStyle.painter (salary bands, justified bio; it '
        'returns false to let a column paint its own text); in that mode '
        'the Level column is a widget column whose Lead and Principal '
        'cells mount a Chip. '
        'Change the Bio options and row height, and '
        'turn column windowing off (an infinite columnCacheExtent lays out '
        'every cell).',
    table: MzTable(
      delegate: data.rows,
      columns: data.columns,
      columnHiding: columnHiding,
      pinning: tablePinning,
      controller: controller,
      sorting: data.sorting,
      tooltips: const MzCellTooltips(),
      // Null: each row fits its tallest cell (at least the theme's
      // height).
      itemExtent: _autoRowHeight ? null : MzTableTheme.of(context).rowHeight,
      performance: MzTablePerformance(
        columnCacheExtent: _windowed ? 200 : double.infinity,
      ),
      style: MzTableStyle(
        painter: _painter == _PainterMode.cellPainter ? _cellPainter : null,
      ),
    ),
    below: EventLogView(log: _log, height: 80),
    controls: [
      ControlSection(
        title: 'Table painter',
        children: [
          ChoiceControl<_PainterMode>(
            label: 'Painter',
            help: "paints a cell, or false for the column's own text",
            value: _painter,
            options: {for (final m in _PainterMode.values) m: m.label},
            onChanged: (v) => _setColumnOption(() => _painter = v),
          ),
          const HintControl(
            'style.painter: Salary gets a background (success / warning '
            'tokens) and end alignment; Bio wraps to 2 justified lines '
            '(maxLines, ellipsis, TextAlign.justify); the Level column '
            'becomes a cellBuilder: a Chip for senior levels, the Material '
            'theme text read from the row context for the rest.',
          ),
        ],
      ),
      ControlSection(
        title: 'Bio column (MzColumn.text)',
        children: [
          ChoiceControl<int?>(
            label: 'maxLines',
            help: 'MzColumn.maxLines',
            value: _bioMaxLines,
            options: _maxLines,
            onChanged: (v) => _setColumnOption(() => _bioMaxLines = v),
          ),
          ChoiceControl<TextOverflow>(
            label: 'textOverflow',
            help: 'MzColumn.textOverflow',
            value: _bioOverflow,
            options: _overflows,
            onChanged: (v) => _setColumnOption(() => _bioOverflow = v),
          ),
          ChoiceControl<AlignmentGeometry>(
            label: 'textAlignment',
            help: 'MzColumn.textAlignment',
            value: _bioAlignment,
            options: _alignments,
            onChanged: (v) => _setColumnOption(() => _bioAlignment = v),
          ),
          SwitchControl(
            label: 'Bold names',
            help: 'MzColumn.cellStyle: MzCellStyle.from(textStyle: …)',
            value: _boldNames,
            onChanged: (v) => _setColumnOption(() => _boldNames = v),
          ),
          SwitchControl(
            label: 'Auto row height',
            help: 'MzTable.itemExtent: null (rows grow to maxLines)',
            value: _autoRowHeight,
            onChanged: (v) => setState(() => _autoRowHeight = v),
          ),
        ],
      ),
      ControlSection(
        title: 'Rendering',
        children: [
          SwitchControl(
            label: 'Column windowing',
            help: 'columnCacheExtent: 200 (off = infinity)',
            value: _windowed,
            onChanged: (v) => setState(() => _windowed = v),
          ),
          const HintControl(
            'With windowing off every cell of a row lays out and paints, '
            'whether it is in view or not; widget cells mount.',
          ),
          ActionsControl(actions: {'Clear log': _log.clear}),
        ],
      ),
    ],
  );
}
