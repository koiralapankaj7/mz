import 'dart:math' as math;
import 'dart:ui' show FramePhase, FrameTiming;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/index_table_data.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// Cell values computed from (row, column): nothing is stored per row
/// but its index.
abstract final class _Cells {
  static const _words = [
    'alpha', 'bravo', 'charlie', 'delta', 'echo', 'foxtrot', 'golf', //
    'hotel', 'india', 'juliet', 'kilo', 'lima', 'mike', 'november',
  ];
  static const _states = ['open', 'active', 'paused', 'review', 'closed'];

  /// A stable pseudo-random number for a cell, below 1,000,003 (exact on
  /// the web, where ints are doubles).
  static int hash(int row, int column) =>
      (row * 2654435761 + column * 40503 + 12345) % 1000003;

  static String text(int row, int column) {
    final h = hash(row, column);
    return switch (column % 5) {
      0 => '${_words[h % _words.length]}-$row',
      1 => '${h % 100000}',
      2 => '${(h % 1000000) ~/ 100}.${(h % 100).toString().padLeft(2, '0')}',
      3 => _states[h % _states.length],
      _ => '${h % 101} %',
    };
  }

  /// The value a column sorts by.
  static double sortKey(int row, int column) {
    final h = hash(row, column);
    return switch (column % 5) {
      0 => (h % _words.length) * 1e7 + row,
      1 => (h % 100000).toDouble(),
      2 => (h % 1000000).toDouble(),
      3 => (h % _states.length).toDouble(),
      _ => (h % 101).toDouble(),
    };
  }

  static double fraction(int row, int column) =>
      (hash(row, column) % 101) / 100;
}

/// Frame build and raster times from SchedulerBinding.addTimingsCallback.
class _FrameStats extends ChangeNotifier {
  final List<FrameTiming> _recent = [];

  void add(List<FrameTiming> timings) {
    _recent.addAll(timings);
    if (_recent.length > 120) _recent.removeRange(0, _recent.length - 120);
    notifyListeners();
  }

  void reset() {
    _recent.clear();
    notifyListeners();
  }

  String describe() {
    if (_recent.isEmpty) return 'no frames yet: scroll the table';
    double ms(Duration d) => d.inMicroseconds / 1000;
    final build = _recent.map((t) => ms(t.buildDuration)).toList();
    final raster = _recent.map((t) => ms(t.rasterDuration)).toList();
    final total = _recent.map((t) => ms(t.totalSpan)).toList();
    double avg(List<double> v) => v.reduce((a, b) => a + b) / v.length;
    final worst = total.reduce(math.max);
    final span =
        _recent.last.timestampInMicroseconds(FramePhase.rasterFinish) -
        _recent.first.timestampInMicroseconds(FramePhase.buildStart);
    final fps = span <= 0 ? 0 : (_recent.length - 1) * 1e6 / span;
    final slow = total.where((t) => t > 16.7).length;
    return 'frames: ${_recent.length} (≈${fps.toStringAsFixed(0)} fps '
        'while busy)\n'
        'build avg ${avg(build).toStringAsFixed(2)} ms\n'
        'raster avg ${avg(raster).toStringAsFixed(2)} ms\n'
        'total avg ${avg(total).toStringAsFixed(2)} ms, '
        'worst ${worst.toStringAsFixed(1)} ms\n'
        'over 16.7 ms: $slow';
  }
}

/// 10k to 250k computed rows by 20 to 100 painted text columns, with pins,
/// column windowing, sorting and a scroll stress run. The rows are indexes
/// in an [IndexTableData]: mz_collection sorts them.
class StressPage extends StatefulWidget {
  const StressPage({super.key});

  @override
  State<StressPage> createState() => _StressPageState();
}

class _StressPageState extends State<StressPage>
    with SingleTickerProviderStateMixin {
  static const _rowCounts = [10000, 100000, 250000];
  static const _columnCounts = [20, 50, 100];
  static const _stressDuration = Duration(seconds: 8);

  /// The table's scroll, which the stress run drives (the data is
  /// [_data]'s).
  final _vertical = ScrollController();
  final _horizontal = ScrollController();
  late final IndexTableData<int> _data;
  final _stats = _FrameStats();
  late final Ticker _ticker = createTicker(_onTick);
  MzTableColors? _colors;
  TextDirection _direction = TextDirection.ltr;

  int _rowCount = 100000;
  int _columnCount = 50;
  bool _windowed = true;
  double _cacheExtent = 200;
  bool _pins = true;

  String _sortInfo = 'unsorted';

  @override
  void initState() {
    super.initState();
    SchedulerBinding.instance.addTimingsCallback(_stats.add);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final colors = MzTableTokens.of(context).colors;
    final direction = Directionality.of(context);
    if (_colors == null) {
      _colors = colors;
      _direction = direction;
      _data = IndexTableData<int>(keyOf: (row) => '$row', items: _indexes());
      _data.columns = _columns();
    } else if (colors != _colors || direction != _direction) {
      _colors = colors;
      _direction = direction;
      _data.restyle(_columns());
    }
  }

  @override
  void dispose() {
    SchedulerBinding.instance.removeTimingsCallback(_stats.add);
    _ticker.dispose();
    _vertical.dispose();
    _horizontal.dispose();
    _data.dispose();
    _stats.dispose();
    super.dispose();
  }

  /// [column] with cells read from the row index the table row shows
  /// (the data sorts the indexes).
  MzColumn _column(
    MzColumn column, {
    required String Function(int row) text,
    required Object? Function(int row) value,
  }) => _data.itemColumn(column, text: text, value: value);

  List<MzColumnNode> _columns() {
    final colors = _colors!;
    // A thin bar under the percentage (the cell's text paints over it).
    final progress = MzCellPaints.progress(
      (index) => switch (_data.itemAt(index)) {
        final row? => _Cells.fraction(row, 4),
        null => 0,
      },
      color: colors.primary,
      track: colors.surfaceVariant,
      thickness: 3,
      padding: const EdgeInsets.fromLTRB(8, 30, 8, 2),
      textDirection: _direction,
    );
    return [
      _column(
        MzColumn(
          id: 'row',
          title: 'Row',
          width: const MzColumnWidth.fixed(90),
          pin: _pins ? MzColumnPin.leading : MzColumnPin.none,
        ),
        text: (row) => '#${row + 1}',
        value: _identity,
      ),
      for (var c = 1; c < _columnCount - 1; c++)
        _column(
          MzColumn(
            id: c,
            title: 'C$c',
            width: MzColumnWidth.fixed(c % 5 == 0 ? 130 : 100),
            cellStyle: MzCellStyle(
              alignment: c % 5 == 0 || c % 5 == 3
                  ? AlignmentDirectional.centerStart
                  : AlignmentDirectional.centerEnd,
            ),
          ),
          text: (row) => _Cells.text(row, c),
          value: (row) => _Cells.sortKey(row, c),
        ),
      _column(
        MzColumn(
          id: 'load',
          title: 'Load',
          width: const MzColumnWidth.fixed(120),
          pin: _pins ? MzColumnPin.trailing : MzColumnPin.none,
          paint: progress,
        ),
        text: (row) => '${(_Cells.fraction(row, 4) * 100).round()} %',
        value: (row) => _Cells.sortKey(row, 4),
      ),
    ];
  }

  List<int> _indexes() => List<int>.generate(_rowCount, _identity);

  static int _identity(int i) => i;

  /// Sorts by the first of [keys] through the data (mz_collection's sort),
  /// timed.
  void _sortBy(List<MzSortKey> keys) {
    final watch = Stopwatch()..start();
    _data.sortKeys = keys.take(1).toList();
    watch.stop();
    setState(() {
      _sortInfo = switch (keys.firstOrNull) {
        null => 'unsorted',
        final key =>
          'sorted ${key.columnId} ${key.order.name}: $_rowCount rows in '
              '${watch.elapsedMilliseconds} ms',
      };
    });
  }

  void _setRowCount(int value) {
    setState(() => _rowCount = value);
    _data.collection.replaceAll(_indexes());
  }

  void _setColumns(VoidCallback change) {
    setState(change);
    _data.columns = _columns();
  }

  void _toggleStress() {
    if (_ticker.isActive) {
      _ticker.stop();
    } else {
      _stats.reset();
      _ticker.start();
    }
    setState(() {});
  }

  /// One frame of the stress run: scrolls down through every row and
  /// sweeps sideways, through the table's scroll controllers.
  void _onTick(Duration elapsed) {
    if (!_vertical.hasClients || elapsed > _stressDuration) {
      _ticker.stop();
      if (mounted) setState(() {});
      return;
    }
    final t = elapsed.inMicroseconds / _stressDuration.inMicroseconds;
    _vertical.jumpTo(_vertical.position.maxScrollExtent * t);
    if (_horizontal.hasClients) {
      _horizontal.jumpTo(
        _horizontal.position.maxScrollExtent *
            (0.5 - 0.5 * math.cos(t * 6 * math.pi)),
      );
    }
  }

  String _format(int n) => n.toString().replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => ',',
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _data,
    builder: (context, _) => _page(context),
  );

  Widget _page(BuildContext context) {
    final running = _ticker.isActive;
    return GalleryPage(
      title: '100k-row stress test',
      description:
          'Rows are indexes in an IndexTableData (lib/data, over '
          'mz_collection), '
          'given as MzTable(delegate: data.rows), and every cell is '
          'computed from its row and column index when painted: no row '
          'objects exist. Text columns (MzColumn.text) are painted, not '
          'mounted, and columnCacheExtent windows the columns, so a frame '
          'only touches the visible cells. Fling or drag the scrollbars, '
          'click a header to sort (mz_collection sorts the indexes once), '
          'press "Scroll stress" and watch the frame read-out. Run '
          '`flutter run --profile` (or --release) for real numbers: debug '
          'builds are several times slower.',
      table: MzTableTheme.merge(
        data: const MzTableThemeData(scrollbars: MzTableScrollbars()),
        child: MzTable(
          delegate: _data.rows,
          columns: _data.columns,
          verticalDetails: ScrollableDetails.vertical(controller: _vertical),
          horizontalDetails: ScrollableDetails.horizontal(
            controller: _horizontal,
          ),
          sorting: MzTableSorting(
            sortKeys: _data.sortKeys,
            onSort: (change) => _sortBy(change.keys),
            multiSort: false,
          ),
          performance: MzTablePerformance(
            columnCacheExtent: _windowed ? _cacheExtent : double.infinity,
          ),
        ),
      ),
      controls: [
        ControlSection(
          title: 'Size',
          children: [
            ChoiceControl<int>(
              label: 'Rows',
              help: 'IndexTableData.collection.replaceAll',
              value: _rowCount,
              options: {for (final n in _rowCounts) n: _format(n)},
              onChanged: _setRowCount,
            ),
            ChoiceControl<int>(
              label: 'Columns',
              help: 'MzColumn.text: painted cells',
              value: _columnCount,
              options: {for (final n in _columnCounts) n: '$n'},
              onChanged: (v) => _setColumns(() => _columnCount = v),
            ),
            SwitchControl(
              label: 'Leading + trailing pins',
              help: 'MzColumnPin.leading / MzColumnPin.trailing',
              value: _pins,
              onChanged: (v) => _setColumns(() => _pins = v),
            ),
            HintControl(
              '${_format(_rowCount * _columnCount)} cells, none stored.',
            ),
          ],
        ),
        ControlSection(
          title: 'Rendering',
          children: [
            SwitchControl(
              label: 'Column windowing',
              help: 'MzTable.columnCacheExtent (off: infinite lays out all)',
              value: _windowed,
              onChanged: (v) => setState(() => _windowed = v),
            ),
            if (_windowed)
              SliderControl(
                label: 'columnCacheExtent',
                value: _cacheExtent,
                min: 0,
                max: 1000,
                divisions: 20,
                format: (v) => '${v.round()} px',
                onChanged: (v) => setState(() => _cacheExtent = v),
              ),
          ],
        ),
        ControlSection(
          title: 'Sort',
          children: [
            ActionsControl(
              actions: {
                'Sort C2 descending': () =>
                    _sortBy(const [MzSortKey(2, MzSortOrder.descending)]),
                'Clear sort': () => _sortBy(const []),
              },
            ),
            HintControl(_sortInfo),
          ],
        ),
        ControlSection(
          title: 'Scroll stress',
          children: [
            ActionsControl(
              actions: {
                running ? 'Stop' : 'Scroll stress (8 s)': _toggleStress,
                'Reset timings': _stats.reset,
              },
            ),
            ReadoutControl(listenable: _stats, text: _stats.describe),
            const HintControl(
              'Timings come from SchedulerBinding.addTimingsCallback '
              '(FrameTiming build and raster durations), the last 120 '
              'frames.',
            ),
          ],
        ),
      ],
    );
  }
}
