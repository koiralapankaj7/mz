import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/index_table_data.dart';
import 'package:mz_table_example/pages/editing/editing_widgets.dart';
import 'package:mz_table_example/pages/editing/fill_series.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/event_log.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// The fill handle of a cell range, continuing series with [fillSeries].
class FillSeriesPage extends StatefulWidget {
  const FillSeriesPage({super.key});

  @override
  State<FillSeriesPage> createState() => _FillSeriesPageState();
}

/// A sheet row with one column per kind of series.
class _Line {
  _Line(
    this.id, {
    this.item = '',
    this.qty,
    this.price,
    this.date,
    this.weekday = '',
    this.month = '',
    this.code = '',
    this.tag = '',
  });

  final int id;
  String item;
  int? qty;
  double? price;
  DateTime? date;
  String weekday;
  String month;
  String code;
  String tag;

  /// Two seed rows to fill from, then empty rows.
  static List<_Line> sample(int count) => [
    _Line(
      1,
      item: 'Item 1',
      qty: 1,
      price: 9.99,
      date: DateTime(2026, 1, 30),
      weekday: 'Monday',
      month: 'Jan',
      code: 'A-007',
      tag: 'x',
    ),
    _Line(
      2,
      item: 'Item 2',
      qty: 2,
      price: 10.49,
      date: DateTime(2026, 1, 31),
      weekday: 'Tuesday',
      month: 'Feb',
      code: 'A-008',
      tag: 'y',
    ),
    for (var id = 3; id <= count; id++) _Line(id),
  ];
}

class _FillSeriesPageState extends State<FillSeriesPage> {
  static const _rowCount = 40;

  final _log = EventLog();
  final _seeds = TextEditingController(text: 'Mon, Wed');

  /// The fill reads and sets its selection.
  final _controller = MzTableController();

  /// The sheet's data: its lines, columns (widths a resize sets) and
  /// undoable writes.
  final _data = IndexTableData<_Line>(
    items: _Line.sample(_rowCount),
    keyOf: (line) => '${line.id}',
  );
  bool _oneStep = true;
  double _count = 6;
  TokenColor _handle = TokenColor.primary;

  @override
  void initState() {
    super.initState();
    _data.columns = _columns();
  }

  @override
  void dispose() {
    _seeds.dispose();
    _data.dispose();
    _controller.dispose();
    _log.dispose();
    super.dispose();
  }

  MzColumnWidth _width(Object id, double initial) =>
      MzColumnWidth.resizable(initial, minExtent: 48, maxExtent: 400);

  static Widget _textEditor(
    BuildContext context,
    MzTableVicinity cell,
    MzEditDraft draft,
  ) => MzCellTextEditor(cell: cell, draft: draft);

  MzColumn _text(
    String id,
    String title,
    String Function(_Line line) read,
    void Function(_Line line, String value) write,
  ) => _data.itemColumn(
    MzColumn(id: id, title: title, width: _width(id, 110), editor: _textEditor),
    text: read,
    write: (line, value) {
      write(line, '${value ?? ''}');
      return line;
    },
  );

  List<MzColumnNode> _columns() => [
    _data.itemColumn(
      MzColumn(
        id: 'id',
        title: '#',
        width: _width('id', 56),
        type: MzColumnType.number(value: _data.cell((line) => line.id)),
      ),
      value: (line) => line.id,
    ),
    _text('item', 'Item', (l) => l.item, (l, v) => l.item = v),
    _data.itemColumn(
      MzColumn(
        id: 'qty',
        title: 'Qty',
        width: _width('qty', 80),
        type: MzColumnType.number(
          value: _data.cell((line) => line.qty),
          editable: true,
        ),
      ),
      value: (line) => line.qty,
      write: (line, value) => line..qty = (value as num?)?.toInt(),
    ),
    _data.itemColumn(
      MzColumn(
        id: 'price',
        title: 'Price',
        width: _width('price', 90),
        type: MzColumnType.number(
          decimals: 2,
          value: _data.cell((line) => line.price),
          editable: true,
        ),
      ),
      value: (line) => line.price,
      write: (line, value) => line..price = (value as num?)?.toDouble(),
    ),
    _data.itemColumn(
      MzColumn(
        id: 'date',
        title: 'Date',
        width: _width('date', 120),
        type: MzColumnType.date(
          value: _data.cell((line) => line.date),
          editable: true,
        ),
      ),
      value: (line) => line.date,
      write: (line, value) => line..date = value as DateTime?,
    ),
    _text('weekday', 'Weekday', (l) => l.weekday, (l, v) => l.weekday = v),
    _text('month', 'Month', (l) => l.month, (l, v) => l.month = v),
    _text('code', 'Code', (l) => l.code, (l, v) => l.code = v),
    _text('tag', 'Tag (repeats)', (l) => l.tag, (l, v) => l.tag = v),
  ];

  /// Fills the rows the handle was dragged over: per column, the source
  /// cells' texts continue through [fillSeries]; each text goes through
  /// the column's parse and is written by the rows, all in one batch (one
  /// undo step) unless switched off.
  void _fill(MzCellFill fill) {
    final MzCellFill(:source, :target) = fill;
    final shown = _data.shown;
    // The ranges are by row index (the sheet shows no group rows).
    int indexOf(int row) => row < shown.length ? row : -1;
    final a = indexOf(source.anchorRow);
    final b = indexOf(source.focusRow);
    final to = indexOf(target.focusRow);
    final leaves = _data.shownColumns;
    final c0 = leaves.indexWhere((c) => c.id == source.anchorColumn);
    final c1 = leaves.indexWhere((c) => c.id == source.focusColumn);
    if (a < 0 || b < 0 || to < 0 || c0 < 0 || c1 < 0) return;
    final top = math.min(a, b);
    final bottom = math.max(a, b);
    final down = to > bottom;
    final targets = [
      if (down)
        for (var i = bottom + 1; i <= to; i++) i
      else
        for (var i = top - 1; i >= to; i--) i,
    ];
    if (targets.isEmpty) return;
    final columns = leaves.sublist(math.min(c0, c1), math.max(c0, c1) + 1);
    var written = 0;
    void apply() {
      for (final column in columns) {
        if (_data.readsOf(column.id)?.write == null) continue;
        final seeds = [
          for (var i = top; i <= bottom; i++) _data.textOf(column.id, shown[i]),
        ];
        final texts = fillSeries(
          down ? seeds : seeds.reversed.toList(),
          targets.length,
        );
        for (var k = 0; k < targets.length; k++) {
          Object? value = texts[k];
          if (column.parse case final parse?) {
            try {
              value = parse(texts[k]);
            } on FormatException {
              continue;
            }
          }
          _data.write(shown[targets[k]], column.id, value);
          written++;
        }
      }
    }

    if (_oneStep) {
      _data.batch(apply);
    } else {
      apply();
    }
    final first = columns.first.id;
    final last = columns.last.id;
    _controller.range.setRange(
      MzCellRange(down ? top : bottom, first, to, last),
    );
    _log.add(
      'onFill rows ${top + 1}-${bottom + 1} → ${to + 1} '
      '(${columns.length} columns): $written cells'
      '${_oneStep ? ' in one batch' : ''}',
    );
  }

  String get _playground {
    final seeds = [
      for (final part in _seeds.text.split(','))
        if (part.trim().isNotEmpty) part.trim(),
    ];
    final out = fillSeries(seeds, _count.round());
    return 'fillSeries($seeds, ${_count.round()})\n→ ${out.join(', ')}';
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_data, _seeds]),
    builder: (context, _) => _buildPage(context),
  );

  Widget _buildPage(BuildContext context) {
    final colors = MzTableTokens.of(context).colors;
    return GalleryPage(
      title: 'Fill handle & series',
      description:
          'With MzTableSelection.cells and MzTableEditing.onFill, the '
          'active range gets a small square at its bottom corner (the fill '
          'handle). Drag over rows 1-2 with the mouse to select both seed '
          'rows (all columns), then drag the handle down: numbers keep '
          'their step and decimals, dates their day step, weekday and '
          'month names their cycle and case, "Item 2" and "A-008" their '
          'number, other text repeats. Dragging up continues backwards. '
          'The table only reports the drag (MzCellFill); the page '
          'computes the values with fillSeries (plain Dart, '
          'lib/pages/editing/fill_series.dart) and writes them with '
          'column.parse + data.write inside data.batch; Ctrl/Cmd+Z '
          '(MzTableEditing.onUndo) undoes the whole fill.',
      table: MzTableTheme.merge(
        data: MzTableThemeData(
          cellTheme: MzTableCellThemeData(fillHandleColor: _handle.of(colors)),
        ),
        child: MzTable(
          delegate: _data.rows,
          columns: _data.columns,
          controller: _controller,
          columnResizing: MzColumnResizing(onResize: _data.onColumnResize),
          navigation: const MzTableNavigation.cells(),
          selection: const MzTableSelection.cells(),
          editing: _data.editing(onFill: _fill),
        ),
      ),
      below: EventLogView(log: _log, height: 90),
      controls: [
        ControlSection(
          title: 'Fill',
          children: [
            SwitchControl(
              label: 'One undo step per fill',
              help: 'data.batch(() => … data.write …)',
              value: _oneStep,
              onChanged: (v) => setState(() => _oneStep = v),
            ),
            ActionsControl(
              actions: {
                'Undo': _data.canUndo ? _data.undo : null,
                'Redo': _data.canRedo ? _data.redo : null,
                'Reset sheet': () => _data.items = _Line.sample(_rowCount),
                'Select seed rows': () {
                  final leaves = _data.shownColumns;
                  _controller.range.setRange(
                    MzCellRange(0, leaves.first.id, 1, leaves.last.id),
                  );
                },
              },
            ),
            ReadoutControl(
              listenable: _controller.range,
              text: () => switch (_controller.range.ranges) {
                [] => 'selection.ranges: none',
                [..., final last] => 'active range: $last',
              },
            ),
          ],
        ),
        ControlSection(
          title: 'fillSeries playground',
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: TextField(
                key: const ValueKey('fill-seeds'),
                controller: _seeds,
                decoration: const InputDecoration(
                  labelText: 'Seeds (comma separated)',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            ActionsControl(
              actions: {
                for (final preset in const [
                  '1, 2',
                  '1.5, 2.0',
                  '2026-01-30',
                  'Friday',
                  'jan, mar',
                  'NOV',
                  'Item 9',
                  'A-007',
                  'x, y',
                ])
                  preset: () => _seeds.text = preset,
              },
            ),
            SliderControl(
              label: 'count',
              value: _count,
              min: 1,
              max: 12,
              divisions: 11,
              onChanged: (v) => setState(() => _count = v),
            ),
            ReadoutControl(listenable: _seeds, text: () => _playground),
          ],
        ),
        ControlSection(
          title: 'Look (theme)',
          children: [
            ChoiceControl<TokenColor>(
              label: 'Fill handle colour',
              help: 'MzTableCellThemeData.fillHandleColor',
              value: _handle,
              options: TokenColor.options,
              onChanged: (v) => setState(() => _handle = v),
            ),
          ],
        ),
      ],
    );
  }
}
