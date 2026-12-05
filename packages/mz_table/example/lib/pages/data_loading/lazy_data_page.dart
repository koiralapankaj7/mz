import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/data/index_table_data.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/event_log.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// Lazy rows: the table knows how many rows there are and paints a
/// placeholder for each row that has not arrived; the table asks the
/// delegate for each placeholder row it shows, which fetches its block from
/// a simulated server that answers after a delay.
class LazyDataPage extends StatefulWidget {
  const LazyDataPage({super.key});

  @override
  State<LazyDataPage> createState() => _LazyDataPageState();
}

/// The design token unloaded rows' skeleton bars take their colour from.
enum _SkeletonToken { onSurface, primary, outline }

class _LazyDataPageState extends State<LazyDataPage> with EmployeeTableData {
  final _log = EventLog();

  /// The keys of the rows that arrived.
  final _loaded = <String>{};
  final _inFlight = <int>{};
  final _timers = <Timer>{};
  int _version = 0;
  int _requests = 0;
  int _served = 0;
  double _latencyMs = 800;
  double _blockSize = 25;
  bool _customPlaceholder = false;
  _SkeletonToken _skeleton = _SkeletonToken.onSurface;
  double _skeletonAlpha = 0.08;

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => columns.compact();

  @override
  void didCreateData() {
    // Sorting changes the server's answer: drop the cache.
    _layout = data.projection.layoutVersion;
    data.projection.addChangeListener(_queryChanged);
  }

  @override
  void dispose() {
    data.projection.removeChangeListener(_queryChanged);
    _cancelAll();
    _log.dispose();
    super.dispose();
  }

  /// The projection's layout the cache was filled for.
  int _layout = -1;

  int get _block => _blockSize.round();

  void _cancelAll() {
    for (final timer in _timers) {
      timer.cancel();
    }
    _timers.clear();
    _inFlight.clear();
  }

  void _queryChanged() {
    final layout = data.projection.layoutVersion;
    if (layout == _layout) return;
    _layout = layout;
    _log.add('sort changed: cache reset');
    _resetCache();
  }

  void _resetCache() {
    setState(() {
      _cancelAll();
      _loaded.clear();
      _version++;
    });
  }

  /// Fetches the block of the unloaded row at [index] unless it is in
  /// flight. The table calls it as it lays out the row, so it only starts
  /// the request: what it reports comes with the answer.
  void _need(int index) {
    final b = index ~/ _block;
    if (!_inFlight.contains(b)) _fetch(b, _block);
  }

  void _fetch(int blockIndex, int block) {
    final from = blockIndex * block;
    final to = (from + block).clamp(0, data.shownCount);
    _inFlight.add(blockIndex);
    _requests++;
    late final Timer timer;
    timer = Timer(Duration(milliseconds: _latencyMs.round()), () {
      _timers.remove(timer);
      if (!mounted || !_inFlight.remove(blockIndex)) return;
      setState(() {
        for (var i = from; i < to && i < data.shownCount; i++) {
          if (data.rowKeyAt(i) case final key?) _loaded.add(key);
        }
        _served += to - from;
        // New rows: new keys, so a new version.
        _version++;
      });
      _log.add('GET rows $from–${to - 1}: 200 after ${_latencyMs.round()} ms');
    });
    _timers.add(timer);
  }

  /// Every row of the server, a placeholder until it arrived
  /// ([ExtraRows.kindOf]).
  MzTableDelegate get _delegate => data.rowsWith(
    ExtraRows<Employee>(
      kindOf: (e) =>
          _loaded.contains(data.keyOf(e)) ? null : MzTableRowKind.placeholder,
      // The table asks for the placeholder rows it shows: each fetches its
      // block; null paints the skeleton bars.
      builder: (context, row) {
        _need(row.index);
        return _customPlaceholder ? _placeholder(context, row.index) : null;
      },
      version: (_version, _customPlaceholder),
    ),
  );

  Color _skeletonColor(MzTableColors colors) => switch (_skeleton) {
    _SkeletonToken.onSurface => colors.onSurface,
    _SkeletonToken.primary => colors.primary,
    _SkeletonToken.outline => colors.outline,
  }.withValues(alpha: _skeletonAlpha);

  Widget _placeholder(BuildContext context, int index) {
    final colors = MzTableTokens.of(context).colors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          SizedBox.square(
            dimension: 14,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: colors.primary,
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              'Loading row ${index + 1}…',
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: colors.onSurface.withValues(alpha: 0.6)),
            ),
          ),
        ],
      ),
    );
  }

  String _selectionText() {
    final selection = data.selected;
    if (selection.all) {
      return 'selection: all rows except ${selection.keys.length}';
    }
    return 'selection: ${selection.keys.length} rows';
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _page(context),
  );

  Widget _page(BuildContext context) {
    final colors = MzTableTokens.of(context).colors;
    final rowCount = data.shownCount;
    return GalleryPage(
      title: 'Lazy data & placeholders',
      description:
          'A delegate tells the table how many rows there are and which have '
          'not arrived (rowKindAt: MzTableRowKind.placeholder). The table '
          'never reads an unloaded row; MzTablePlaceholder paints skeleton '
          'bars (MzTableCellThemeData.placeholderColor) unless the delegate '
          'builds the row. '
          "Loading is the data layer's: the table asks the delegate for "
          'each placeholder row it shows (buildSpecialRow, as a '
          'SliverChildBuilderDelegate is asked for its children), which '
          'fetches its block '
          'from a simulated server with a delay, skips blocks already in '
          'flight, and passes a new dataVersion when rows arrive. Scroll fast '
          'to see placeholders, raise the latency, click a header (the '
          'server sorts, the cache resets). Click a row, then use the arrow '
          'keys: focus and selection skip unloaded rows; Ctrl/Cmd+A selects '
          'all rows, loaded or not (MzSelectAllScope.all).',
      table: MzTableTheme.merge(
        data: MzTableThemeData(
          cellTheme: MzTableCellThemeData(
            placeholderColor: _skeletonColor(colors),
          ),
        ),
        child: MzTable(
          delegate: _delegate,
          columns: data.columns,
          columnHiding: columnHiding,
          pinning: tablePinning,
          controller: controller,
          sorting: data.sorting,
          // A fixed extent that grows with the text scale, so rows never
          // clip their text at 200%.
          itemExtent: MediaQuery.textScalerOf(context).scale(36),
          selection: data.rowSelection(selectAll: MzSelectAllScope.all),
          navigation: const MzTableNavigation.rows(),
          placeholder: const MzTablePlaceholder(),
        ),
      ),
      below: EventLogView(log: _log),
      controls: [
        ControlSection(
          title: 'Simulated server',
          children: [
            SliderControl(
              label: 'Latency',
              value: _latencyMs,
              min: 0,
              max: 3000,
              divisions: 30,
              format: (v) => '${v.round()} ms',
              onChanged: (v) => setState(() => _latencyMs = v),
            ),
            SliderControl(
              label: 'Block size',
              value: _blockSize,
              min: 5,
              max: 100,
              divisions: 19,
              format: (v) => '${v.round()} rows',
              onChanged: (v) {
                setState(() => _blockSize = v);
                _resetCache();
              },
            ),
            ActionsControl(
              actions: {
                'Reset cache': () {
                  _log.add('cache reset');
                  _resetCache();
                },
                'Reveal last row': () =>
                    controller.revealCell(rowCount - 1, 'id'),
                'Clear selection': () => data.selected = MzSelectedRows.none,
              },
            ),
          ],
        ),
        ControlSection(
          title: 'Placeholders',
          children: [
            SwitchControl(
              label: 'Custom placeholder row',
              help: 'the delegate builds the row (off: painted skeleton)',
              value: _customPlaceholder,
              onChanged: (v) => setState(() => _customPlaceholder = v),
            ),
            ChoiceControl<_SkeletonToken>(
              label: 'Skeleton colour token',
              help: 'MzTableCellThemeData.placeholderColor',
              value: _skeleton,
              options: const {
                _SkeletonToken.onSurface: 'onSurface (default)',
                _SkeletonToken.primary: 'primary',
                _SkeletonToken.outline: 'outline',
              },
              onChanged: (v) => setState(() => _skeleton = v),
            ),
            SliderControl(
              label: 'Skeleton opacity',
              value: _skeletonAlpha,
              min: 0.04,
              max: 0.5,
              divisions: 23,
              format: (v) => '${(v * 100).round()} %',
              onChanged: (v) => setState(() => _skeletonAlpha = v),
            ),
          ],
        ),
        ControlSection(
          title: 'State',
          children: [
            Text(
              'rows: $rowCount, loaded: ${_loaded.length}, '
              'version: $_version\n'
              'requests: $_requests, rows served: $_served, '
              'in flight: ${_inFlight.length}',
            ),
            Text(_selectionText()),
          ],
        ),
      ],
    );
  }
}
