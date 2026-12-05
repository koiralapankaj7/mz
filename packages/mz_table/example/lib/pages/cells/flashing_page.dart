import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/cell_marks.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// Cells that flash when the page changes their value (cell marks:
/// [MzCellMarks.flashesAt]), fed by a simulated live ticker.
class FlashingPage extends StatefulWidget {
  const FlashingPage({super.key});

  @override
  State<FlashingPage> createState() => _FlashingPageState();
}

/// The design token the flash takes its colour from.
enum _FlashToken { primary, success, warning, error }

class _FlashingPageState extends State<FlashingPage> with EmployeeTableData {
  final _random = math.Random(42);
  Timer? _ticker;
  int _ticks = 0;
  int _changes = 0;
  double _intervalMs = 800;
  double _rowsPerTick = 5;
  bool _resortLive = false;
  bool _flashSalary = true;
  bool _flashUtilization = true;
  bool _flashRating = true;
  bool _flashBonus = true;
  bool _reducedMotion = false;
  _FlashToken _token = _FlashToken.primary;
  double _alpha = 0.24;
  bool _customDuration = false;
  double _durationMs = 600;
  MzTableTokens? _tokensSeen;
  late MzTableTokens _reducedTokens;

  /// The flashes; the page starts them as it changes values.
  final _marks = CellMarks(
    markedColumns: const {'salary', 'bonus', 'utilization', 'rating'},
  );

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) {
    final colors = columns.colors;
    return [
      columns.id(),
      columns.name(),
      columns.department(),
      columns.column(
        MzColumn(
          id: 'salary',
          title: 'Salary',
          width: columns.width('salary', 130),
          numeric: true,
          format: (v) => v is num ? v.toStringAsFixed(0) : '',
        ),
        value: (e) => e.salary,
      ),
      columns.column(
        MzColumn(
          id: 'bonus',
          title: 'Bonus %',
          width: columns.width('bonus', 100),
          numeric: true,
          format: (v) => v is num ? v.toStringAsFixed(1) : '',
        ),
        value: (e) => e.bonus,
      ),
      columns.column(
        MzColumn(
          id: 'utilization',
          title: 'Utilization',
          width: columns.width('utilization', 140),
          format: (v) => v is num ? '${(v * 100).round()} %' : '',
          paint: MzCellPaints.progress(
            (row) => columns.item(row)?.utilization ?? 0,
            color: colors.primary,
            track: colors.surfaceVariant,
            textDirection: columns.direction,
          ),
        ),
        value: (e) => e.utilization,
      ),
      columns.column(
        MzColumn(
          id: 'rating',
          title: 'Rating',
          width: columns.width('rating', 120),
          cellStyle: MzCellStyle.from(
            textStyle: TextStyle(color: colors.warning),
          ),
        ),
        value: (e) => e.rating,
        text: (e) => '★' * e.rating,
      ),
      columns.city(),
    ];
  }

  @override
  void didCreateData() => _start();

  @override
  void dispose() {
    _ticker?.cancel();
    _marks.dispose();
    super.dispose();
  }

  bool _flashes(Object columnId) => switch (columnId) {
    'salary' => _flashSalary,
    'bonus' => _flashBonus,
    'utilization' => _flashUtilization,
    _ => _flashRating,
  };

  void _start() {
    _ticker?.cancel();
    _ticker = Timer.periodic(
      Duration(milliseconds: _intervalMs.round()),
      (_) => _tick(),
    );
  }

  void _stop() {
    _ticker?.cancel();
    _ticker = null;
  }

  void _setRunning({required bool running}) {
    setState(running ? _start : _stop);
  }

  /// Changes [_rowsPerTick] random employees in place, as a live feed
  /// would, flashes the cells whose value changed and gives the table
  /// rows with new revisions.
  void _tick() {
    final items = data.items;
    if (items.isEmpty) return;
    final changed = <Employee>{};
    for (var i = 0; i < _rowsPerTick.round(); i++) {
      final e = items[_random.nextInt(items.length)];
      final (column, before, after) = switch (_random.nextInt(4)) {
        0 => (
          'salary',
          e.salary,
          e.salary = (e.salary * (0.97 + _random.nextDouble() * 0.06))
              .roundToDouble(),
        ),
        1 => (
          'utilization',
          e.utilization,
          e.utilization = (e.utilization + _random.nextDouble() * 0.3 - 0.15)
              .clamp(0, 1)
              .toDouble(),
        ),
        2 => ('rating', e.rating, e.rating = 1 + _random.nextInt(5)),
        _ => (
          'bonus',
          e.bonus,
          e.bonus = (_random.nextDouble() * 20 * 10).roundToDouble() / 10,
        ),
      };
      if (before == after) continue;
      changed.add(e);
      if (_flashes(column)) _marks.flash(data.keyOf(e), column);
    }
    _changes += _rowsPerTick.round();
    if (_resortLive && data.sortKeys.isNotEmpty) {
      // Sorts again: rows move to their new places.
      data.requery();
    } else {
      // Only values changed: the rows keep their order.
      data.revised(changed);
    }
    _marks.changed({for (final e in changed) data.keyOf(e)});
    setState(() => _ticks++);
  }

  void _rebuildColumns(VoidCallback change) {
    setState(() {
      change();
      data.columns = buildColumns(columns);
    });
  }

  Color _flashColor(MzTableColors colors) {
    final base = switch (_token) {
      _FlashToken.primary => colors.primary,
      _FlashToken.success => colors.success,
      _FlashToken.warning => colors.warning,
      _FlashToken.error => colors.error,
    };
    return base.withValues(alpha: _alpha);
  }

  /// The app tokens with [MzTableMotion.none], cached per app tokens.
  MzTableTokens _reduced(MzTableTokens tokens) {
    if (!identical(tokens, _tokensSeen)) {
      _tokensSeen = tokens;
      _reducedTokens = tokens.copyWith(motion: MzTableMotion.none);
    }
    return _reducedTokens;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _page(context),
  );

  Widget _page(BuildContext context) {
    final tokens = MzTableTokens.of(context);
    final table = MzTableTheme.merge(
      data: MzTableThemeData(
        cellTheme: MzTableCellThemeData(
          flashColor: _flashColor(tokens.colors),
          flashDuration: _customDuration && !_reducedMotion
              ? Duration(milliseconds: _durationMs.round())
              : null,
        ),
      ),
      child: MzTable(
        delegate: data.rows,
        columns: data.columns,
        columnHiding: columnHiding,
        pinning: tablePinning,
        controller: controller,
        sorting: data.sorting,
        cellMarks: _marks,
      ),
    );
    final running = _ticker != null;
    return GalleryPage(
      title: 'Cell flashing',
      description:
          'A cell flashes when the page changes its value, as trading and '
          'monitoring grids do: the page starts the flash in its cell '
          'marks (MzTable.cellMarks, MzCellMarks.flashesAt, plain Dart '
          'in lib/data/cell_marks.dart); each notification of the marks '
          "starts the table's flash, which paints the highlight "
          '(MzTableCellThemeData.flashColor) and fades it over '
          'flashDuration. A ticker on the right changes random employees '
          'in place and gives the table rows with new revisions (same '
          'order). '
          'Change speed and rows per tick, switch columns off, pick the '
          'colour token, and turn on reduced motion (MzTableMotion.none): '
          'the default duration is twice the long motion, so it stops.',
      table: _reducedMotion
          ? MzTableTheme.merge(
              data: MzTableThemeData(tokens: _reduced(tokens)),
              child: table,
            )
          : table,
      controls: [
        ControlSection(
          title: 'Live ticker',
          children: [
            SwitchControl(
              label: 'Running',
              help: 'Timer.periodic mutates rows, new row revisions',
              value: running,
              onChanged: (v) => _setRunning(running: v),
            ),
            SliderControl(
              label: 'Interval',
              value: _intervalMs,
              min: 100,
              max: 3000,
              divisions: 29,
              format: (v) => '${v.round()} ms',
              onChanged: (v) {
                setState(() => _intervalMs = v);
                if (running) _start();
              },
            ),
            SliderControl(
              label: 'Rows changed per tick',
              value: _rowsPerTick,
              min: 1,
              max: 50,
              divisions: 49,
              onChanged: (v) => setState(() => _rowsPerTick = v),
            ),
            ActionsControl(actions: {'Tick once': _tick}),
            Text('ticks: $_ticks, changes: $_changes'),
          ],
        ),
        ControlSection(
          title: 'Flashing columns',
          children: [
            SwitchControl(
              label: 'Salary',
              help: 'CellMarks.flash(rowKey, columnId)',
              value: _flashSalary,
              onChanged: (v) => _rebuildColumns(() => _flashSalary = v),
            ),
            SwitchControl(
              label: 'Bonus %',
              value: _flashBonus,
              onChanged: (v) => _rebuildColumns(() => _flashBonus = v),
            ),
            SwitchControl(
              label: 'Utilization (painted bar)',
              value: _flashUtilization,
              onChanged: (v) => _rebuildColumns(() => _flashUtilization = v),
            ),
            SwitchControl(
              label: 'Rating',
              value: _flashRating,
              onChanged: (v) => _rebuildColumns(() => _flashRating = v),
            ),
          ],
        ),
        ControlSection(
          title: 'Sorting',
          children: [
            SwitchControl(
              label: 'Re-sort on every tick',
              help:
                  'Off: the rows keep their order. On: the page sorts '
                  'again (data.changed()) while a sort is set.',
              value: _resortLive,
              onChanged: (v) => setState(() => _resortLive = v),
            ),
            ActionsControl(
              actions: {
                'Sort by salary': () => data.sortKeys = const [
                  MzSortKey('salary', MzSortOrder.descending),
                ],
                'Clear sort': () => data.sortKeys = const [],
              },
            ),
          ],
        ),
        ControlSection(
          title: 'Style',
          children: [
            ChoiceControl<_FlashToken>(
              label: 'flashColor token',
              help: 'MzTableCellThemeData.flashColor',
              value: _token,
              options: const {
                _FlashToken.primary: 'primary (default)',
                _FlashToken.success: 'success',
                _FlashToken.warning: 'warning',
                _FlashToken.error: 'error',
              },
              onChanged: (v) => setState(() => _token = v),
            ),
            SliderControl(
              label: 'Flash opacity',
              value: _alpha,
              min: 0.08,
              max: 0.8,
              divisions: 18,
              format: (v) => '${(v * 100).round()} %',
              onChanged: (v) => setState(() => _alpha = v),
            ),
            SwitchControl(
              label: 'Custom duration',
              help:
                  'MzTableCellThemeData.flashDuration (default: motion.long×2)',
              value: _customDuration,
              onChanged: (v) => setState(() => _customDuration = v),
            ),
            if (_customDuration)
              SliderControl(
                label: 'Duration',
                value: _durationMs,
                min: 100,
                max: 3000,
                divisions: 29,
                format: (v) => '${v.round()} ms',
                onChanged: (v) => setState(() => _durationMs = v),
              ),
            SwitchControl(
              label: 'Reduced motion',
              help:
                  'MzTableTheme(data: MzTableThemeData(tokens: ...)) with '
                  'MzTableMotion.none around the table; a zero '
                  'duration turns flashing off',
              value: _reducedMotion,
              onChanged: (v) => setState(() => _reducedMotion = v),
            ),
          ],
        ),
      ],
    );
  }
}
