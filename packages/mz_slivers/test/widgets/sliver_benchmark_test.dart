@Tags(['perf'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:leak_tracker_flutter_testing/leak_tracker_flutter_testing.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_pinned_section_list_view.dart';
import '../support/test_rows.dart';

// ---- benchmark ----

// Wall-clock micro-benchmarks for MzPinnedSectionListView vs Flutter's
// stdlib alternatives. Run with:
//
//   flutter test test/pinned_list_benchmark_test.dart -r expanded
//
// Notes on what these numbers mean:
//
// * `flutter test` runs synchronously against a fake clock — wall-clock
//   stopwatches measure real Dart compute time of `pump()` (build +
//   layout) on whatever machine you're on. They don't measure raster
//   (no GPU here) or real animation timing. They're a reliable proxy
//   for the *UI thread* cost of each frame.
// * The same dataset is used across implementations so each row builds
//   the same widget. Differences come from the *sliver / element*
//   plumbing layered above the row widgets.
// * Run in `--release` for the most representative numbers; debug-mode
//   timings carry an order-of-magnitude overhead.

const _bmViewportHeight = 600.0;
const _bmScrollPositions = 40; // sampled positions across the scroll range
const _bmItemsPerCountry = 50;
const _bmCountriesPerRegion = 4;

// ============================================================================
// Sample-data factories — same data shape across all impls
// ============================================================================

class _BmHeader extends StatelessWidget {
  const _BmHeader({required this.label, this.depth = 0});
  final String label;
  final int depth;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: depth == 0 ? 44 : 36,
      color: depth == 0 ? Colors.indigo.shade700 : Colors.indigo.shade300,
      padding: EdgeInsets.symmetric(horizontal: 16 + depth * 12),
      alignment: Alignment.centerLeft,
      child: Text(
        label,
        style: TextStyle(color: Colors.white, fontSize: depth == 0 ? 16 : 14),
      ),
    );
  }
}

class _BmRow extends StatelessWidget {
  const _BmRow({required this.label, required this.fixed});
  final String label;
  final bool fixed;

  @override
  Widget build(BuildContext context) {
    if (fixed) {
      return Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 36),
        alignment: Alignment.centerLeft,
        child: Text(label),
      );
    }
    final n = label.length;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 36, vertical: 6 + n % 8),
      alignment: Alignment.centerLeft,
      child: Text(label, style: TextStyle(fontSize: 12 + (n % 4))),
    );
  }
}

class _BmRegion {
  _BmRegion({required this.label, required this.countries});
  final String label;
  final List<_BmCountry> countries;
}

class _BmCountry {
  _BmCountry({required this.label, required this.itemLabels});
  final String label;
  final List<String> itemLabels;
}

class _BmDataset {
  _BmDataset({
    required this.totalRows,
    required this.fixedHeight,
    this.includeFooters = false,
  }) {
    _build();
  }

  final int totalRows;
  final bool fixedHeight;

  /// When true, every region & country gets a matching TestRow.
  /// Adds depth-0 + depth-1 footers — exercises the slide-in path
  /// at two depths simultaneously. Footers are *extra* items; they
  /// don't displace items, so the effective payload is slightly
  /// larger than the no-footer variant of the same `totalRows`.
  final bool includeFooters;

  late final List<TestRow> items;
  late final List<_BmRegion> regions;

  void _build() {
    items = <TestRow>[];
    regions = <_BmRegion>[];
    var idx = 0;
    var regionIdx = 0;
    while (idx < totalRows) {
      final regionLabel = 'Region $regionIdx';
      items.add(
        TestRow.header(
          id: 'r$regionIdx',
          builder: (ctx) => _BmHeader(label: regionLabel),
        ),
      );
      final region = _BmRegion(label: regionLabel, countries: []);
      regions.add(region);
      idx++;
      for (var c = 0; c < _bmCountriesPerRegion && idx < totalRows; c++) {
        final countryLabel = 'Country $regionIdx.$c';
        items.add(
          TestRow.header(
            id: 'r${regionIdx}c$c',
            builder: (ctx) => _BmHeader(label: countryLabel, depth: 1),
          ),
        );
        final itemLabels = <String>[];
        idx++;
        for (var i = 0; i < _bmItemsPerCountry && idx < totalRows; i++) {
          final n = idx;
          final lbl = 'Row $n';
          items.add(
            TestRow.item(
              id: 'i$n',
              extent: fixedHeight ? 40 : null,
              builder: (ctx) => _BmRow(label: lbl, fixed: fixedHeight),
            ),
          );
          itemLabels.add(lbl);
          idx++;
        }
        if (includeFooters) {
          items.add(
            TestRow.footer(
              id: 'r${regionIdx}c${c}f',
              builder: (ctx) => _BmHeader(label: '$countryLabel · summary'),
            ),
          );
        }
        region.countries.add(
          _BmCountry(label: countryLabel, itemLabels: itemLabels),
        );
      }
      if (includeFooters) {
        items.add(
          TestRow.footer(
            id: 'r${regionIdx}f',
            builder: (ctx) => _BmHeader(label: 'End of $regionLabel'),
          ),
        );
      }
      regionIdx++;
    }
  }
}

// ============================================================================
// Implementations under test
// ============================================================================

Widget _bmBuildPinnedSection(_BmDataset ds, ScrollController c) {
  return MzPinnedSectionListView(items: ds.items, controller: c);
}

Widget _bmBuildSliverList(_BmDataset ds, ScrollController c) {
  return CustomScrollView(
    controller: c,
    slivers: [
      SliverList.builder(
        itemCount: ds.items.length,
        itemBuilder: (ctx, i) => ds.items[i].build(ctx),
      ),
    ],
  );
}

Widget _bmBuildMultiSliver(_BmDataset ds, ScrollController c) {
  final slivers = <Widget>[];
  for (final region in ds.regions) {
    final children = <Widget>[
      PinnedHeaderSliver(child: _BmHeader(label: region.label)),
      for (final country in region.countries) ...[
        PinnedHeaderSliver(child: _BmHeader(label: country.label, depth: 1)),
        SliverList.builder(
          itemCount: country.itemLabels.length,
          itemBuilder: (ctx, i) =>
              _BmRow(label: country.itemLabels[i], fixed: ds.fixedHeight),
        ),
      ],
    ];
    slivers.add(SliverMainAxisGroup(slivers: children));
  }
  return CustomScrollView(controller: c, slivers: slivers);
}

// ============================================================================
// Benchmark harness
// ============================================================================

class _BmBenchResult {
  _BmBenchResult({
    required this.label,
    required this.dataBuildMs,
    required this.initialPumpMs,
    required this.scrollPumpsMs,
    required this.maxScroll,
  });

  final String label;
  final double dataBuildMs;
  final double initialPumpMs;
  final List<double> scrollPumpsMs;
  final double maxScroll;

  double get totalScrollMs =>
      scrollPumpsMs.isEmpty ? 0 : scrollPumpsMs.reduce((a, b) => a + b);
  double get avgPumpMs =>
      scrollPumpsMs.isEmpty ? 0 : totalScrollMs / scrollPumpsMs.length;

  double get p50 => _pct(scrollPumpsMs, 0.5);
  double get p95 => _pct(scrollPumpsMs, 0.95);
  double get p99 => _pct(scrollPumpsMs, 0.99);
  double get maxPump =>
      scrollPumpsMs.isEmpty ? 0 : scrollPumpsMs.reduce((a, b) => a > b ? a : b);

  static double _pct(List<double> xs, double q) {
    if (xs.isEmpty) return 0;
    final s = List<double>.of(xs)..sort();
    final i = ((s.length - 1) * q).round().clamp(0, s.length - 1);
    return s[i];
  }
}

Future<_BmBenchResult> _bmBench({
  required WidgetTester tester,
  required String label,
  required _BmDataset ds,
  required Widget Function(_BmDataset, ScrollController) builder,
  required double dataBuildMs,
}) async {
  final controller = ScrollController();
  final pumpSw = Stopwatch()..start();
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SizedBox(
          height: _bmViewportHeight,
          child: builder(ds, controller),
        ),
      ),
    ),
  );
  pumpSw.stop();
  // One settle pump for any residual layout (e.g. SliverList caches).
  await tester.pump();

  final maxScroll = controller.position.maxScrollExtent;
  final scrollPumpsMs = <double>[];
  if (maxScroll > 0) {
    final step = maxScroll / _bmScrollPositions;
    for (var i = 1; i <= _bmScrollPositions; i++) {
      controller.jumpTo(step * i);
      final sw = Stopwatch()..start();
      await tester.pump();
      sw.stop();
      scrollPumpsMs.add(sw.elapsedMicroseconds / 1000);
    }
  }
  controller.dispose();

  return _BmBenchResult(
    label: label,
    dataBuildMs: dataBuildMs,
    initialPumpMs: pumpSw.elapsedMicroseconds / 1000,
    scrollPumpsMs: scrollPumpsMs,
    maxScroll: maxScroll,
  );
}

void _bmPrintRow(_BmBenchResult r) {
  // Right-aligned columns for terminal scanning.
  String f(double v, [int p = 2]) => v.toStringAsFixed(p).padLeft(8);
  // ignore: avoid_print, the numbers are the result
  print(
    '${r.label.padRight(48)}  '
    'data ${f(r.dataBuildMs, 1)} | '
    'init ${f(r.initialPumpMs, 1)} | '
    'pump avg ${f(r.avgPumpMs)} '
    'p50 ${f(r.p50)} '
    'p95 ${f(r.p95)} '
    'p99 ${f(r.p99)} '
    'max ${f(r.maxPump)} | '
    'scroll ${f(r.maxScroll, 0)} px',
  );
}

void _bmPrintHeader() {
  // ignore: avoid_print, the numbers are the result
  print(
    '${"scenario".padRight(48)}  '
    '${"data ms".padLeft(13)} | '
    '${"init ms".padLeft(13)} | '
    '${"pump ms (40 samples)".padLeft(60)} | '
    'extent',
  );
  // ignore: avoid_print, the numbers are the result
  print('-' * 160);
}

// ============================================================================
// Tests
// ============================================================================

// ---- realistic size benchmark ----

// Wall-clock micro-benchmarks for MzSliver focused on
// realistic item counts (50–500 items). These cover ~95% of production
// list sizes — forms, settings panels, dashboards, contact lists, etc.
//
// Run with:
//   flutter test test/widgets/sliver_benchmark_test.dart \
//     -r expanded
//
// Notes on what these numbers mean:
//
// * `flutter test` runs synchronously against a fake clock — wall-clock
//   stopwatches measure real Dart compute time of `pump()` (build +
//   layout) on whatever machine you're on. They don't measure raster
//   (no GPU here) or real animation timing. They're a reliable proxy
//   for the *UI thread* cost of each frame.
// * Each scenario jumps the scroll position to 40 evenly-spaced offsets
//   across the full scroll range and times the pump at each. p95/p99
//   capture the worst real-world frames during scroll.
// * Run in `--release` for the most representative numbers; debug-mode
//   timings carry an order-of-magnitude overhead.
// * Same data shape across implementations so each row builds the same
//   widget. Differences come from the sliver / element plumbing.

const _rbViewportHeight = 600.0;
const _rbScrollPositions = 40;
const _rbItemsPerCountry = 25;
const _rbCountriesPerRegion = 4;

// ============================================================================
// Sample-data factories — same data shape as the large-scale benchmark
// (widgets/sliver_benchmark_test.dart) but scaled for realistic counts.
// ============================================================================

class _RbHeader extends StatelessWidget {
  const _RbHeader({required this.label, this.depth = 0});
  final String label;
  final int depth;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: depth == 0 ? 44 : 36,
      color: depth == 0 ? Colors.indigo.shade700 : Colors.indigo.shade300,
      padding: EdgeInsets.symmetric(horizontal: 16 + depth * 12),
      alignment: Alignment.centerLeft,
      child: Text(
        label,
        style: TextStyle(color: Colors.white, fontSize: depth == 0 ? 16 : 14),
      ),
    );
  }
}

class _RbRow extends StatelessWidget {
  const _RbRow({required this.label, required this.fixed});
  final String label;
  final bool fixed;

  @override
  Widget build(BuildContext context) {
    if (fixed) {
      return Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 36),
        alignment: Alignment.centerLeft,
        child: Text(label),
      );
    }
    final n = label.length;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 36, vertical: 6 + n % 8),
      alignment: Alignment.centerLeft,
      child: Text(label, style: TextStyle(fontSize: 12 + (n % 4))),
    );
  }
}

class _RbRegion {
  _RbRegion({required this.label, required this.countries});
  final String label;
  final List<_RbCountry> countries;
}

class _RbCountry {
  _RbCountry({required this.label, required this.itemLabels});
  final String label;
  final List<String> itemLabels;
}

class _RbDataset {
  _RbDataset({
    required this.totalRows,
    required this.fixedHeight,
    this.includeFooters = false,
    this.includeHeaders = true,
  }) {
    _build();
  }

  final int totalRows;
  final bool fixedHeight;

  /// When true, every region & country gets a matching TestRow.
  final bool includeFooters;

  /// When false, builds a pure-items list (no `TestRow` / `TestRow`)
  /// — exercises the `_hasPinnedItems` fast path where every pinned
  /// code branch in the renderer is skipped.
  final bool includeHeaders;

  late final List<TestRow> items;
  late final List<_RbRegion> regions;

  void _build() {
    items = <TestRow>[];
    regions = <_RbRegion>[];
    // Pure-items mode: a single bag of items, no pinning. Exercises
    // the no-pin fast path in the renderer.
    if (!includeHeaders) {
      for (var n = 0; n < totalRows; n++) {
        items.add(
          TestRow.item(
            id: 'i$n',
            extent: fixedHeight ? 40 : null,
            builder: (ctx) => _RbRow(label: 'Row $n', fixed: fixedHeight),
          ),
        );
      }
      return;
    }
    var idx = 0;
    var regionIdx = 0;
    while (idx < totalRows) {
      final regionLabel = 'Region $regionIdx';
      items.add(
        TestRow.header(
          id: 'r$regionIdx',
          builder: (ctx) => _RbHeader(label: regionLabel),
        ),
      );
      final region = _RbRegion(label: regionLabel, countries: []);
      regions.add(region);
      idx++;
      for (var c = 0; c < _rbCountriesPerRegion && idx < totalRows; c++) {
        final countryLabel = 'Country $regionIdx.$c';
        items.add(
          TestRow.header(
            id: 'r${regionIdx}c$c',
            builder: (ctx) => _RbHeader(label: countryLabel, depth: 1),
          ),
        );
        final itemLabels = <String>[];
        idx++;
        for (var i = 0; i < _rbItemsPerCountry && idx < totalRows; i++) {
          final n = idx;
          final lbl = 'Row $n';
          items.add(
            TestRow.item(
              id: 'i$n',
              extent: fixedHeight ? 40 : null,
              builder: (ctx) => _RbRow(label: lbl, fixed: fixedHeight),
            ),
          );
          itemLabels.add(lbl);
          idx++;
        }
        if (includeFooters) {
          items.add(
            TestRow.footer(
              id: 'r${regionIdx}c${c}f',
              builder: (ctx) =>
                  _RbHeader(label: '$countryLabel · summary', depth: 1),
            ),
          );
        }
        region.countries.add(
          _RbCountry(label: countryLabel, itemLabels: itemLabels),
        );
      }
      if (includeFooters) {
        items.add(
          TestRow.footer(
            id: 'r${regionIdx}f',
            builder: (ctx) => _RbHeader(label: 'End of $regionLabel'),
          ),
        );
      }
      regionIdx++;
    }
  }
}

// ============================================================================
// Implementations under test
// ============================================================================

Widget _rbBuildPinnedSection(_RbDataset ds, ScrollController c) {
  return MzPinnedSectionListView(items: ds.items, controller: c);
}

Widget _rbBuildSliverList(_RbDataset ds, ScrollController c) {
  return CustomScrollView(
    controller: c,
    slivers: [
      SliverList.builder(
        itemCount: ds.items.length,
        itemBuilder: (ctx, i) => ds.items[i].build(ctx),
      ),
    ],
  );
}

Widget _rbBuildMultiSliver(_RbDataset ds, ScrollController c) {
  final slivers = <Widget>[];
  for (final region in ds.regions) {
    final children = <Widget>[
      PinnedHeaderSliver(child: _RbHeader(label: region.label)),
      for (final country in region.countries) ...[
        PinnedHeaderSliver(child: _RbHeader(label: country.label, depth: 1)),
        SliverList.builder(
          itemCount: country.itemLabels.length,
          itemBuilder: (ctx, i) =>
              _RbRow(label: country.itemLabels[i], fixed: ds.fixedHeight),
        ),
      ],
    ];
    slivers.add(SliverMainAxisGroup(slivers: children));
  }
  return CustomScrollView(controller: c, slivers: slivers);
}

// ============================================================================
// Benchmark harness
// ============================================================================

class _RbBenchResult {
  _RbBenchResult({
    required this.label,
    required this.dataBuildMs,
    required this.initialPumpMs,
    required this.scrollPumpsMs,
    required this.maxScroll,
  });

  final String label;
  final double dataBuildMs;
  final double initialPumpMs;
  final List<double> scrollPumpsMs;
  final double maxScroll;

  double get totalScrollMs =>
      scrollPumpsMs.isEmpty ? 0 : scrollPumpsMs.reduce((a, b) => a + b);
  double get avgPumpMs =>
      scrollPumpsMs.isEmpty ? 0 : totalScrollMs / scrollPumpsMs.length;
  double get p50 => _pct(scrollPumpsMs, 0.5);
  double get p95 => _pct(scrollPumpsMs, 0.95);
  double get p99 => _pct(scrollPumpsMs, 0.99);
  double get maxPump =>
      scrollPumpsMs.isEmpty ? 0 : scrollPumpsMs.reduce((a, b) => a > b ? a : b);

  static double _pct(List<double> xs, double q) {
    if (xs.isEmpty) return 0;
    final s = List<double>.of(xs)..sort();
    final i = ((s.length - 1) * q).round().clamp(0, s.length - 1);
    return s[i];
  }
}

Future<_RbBenchResult> _rbBench({
  required WidgetTester tester,
  required String label,
  required _RbDataset ds,
  required Widget Function(_RbDataset, ScrollController) builder,
  required double dataBuildMs,
}) async {
  final controller = ScrollController();
  final pumpSw = Stopwatch()..start();
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SizedBox(
          height: _rbViewportHeight,
          child: builder(ds, controller),
        ),
      ),
    ),
  );
  pumpSw.stop();
  await tester.pump();

  final maxScroll = controller.position.maxScrollExtent;
  final scrollPumpsMs = <double>[];
  if (maxScroll > 0) {
    final step = maxScroll / _rbScrollPositions;
    for (var i = 1; i <= _rbScrollPositions; i++) {
      controller.jumpTo(step * i);
      final sw = Stopwatch()..start();
      await tester.pump();
      sw.stop();
      scrollPumpsMs.add(sw.elapsedMicroseconds / 1000);
    }
  }
  controller.dispose();

  return _RbBenchResult(
    label: label,
    dataBuildMs: dataBuildMs,
    initialPumpMs: pumpSw.elapsedMicroseconds / 1000,
    scrollPumpsMs: scrollPumpsMs,
    maxScroll: maxScroll,
  );
}

void _rbPrintRow(_RbBenchResult r) {
  String f(double v, [int p = 2]) => v.toStringAsFixed(p).padLeft(8);
  // ignore: avoid_print, the numbers are the result
  print(
    '${r.label.padRight(46)}  '
    'data ${f(r.dataBuildMs, 1)} | '
    'init ${f(r.initialPumpMs, 1)} | '
    'pump avg ${f(r.avgPumpMs)} '
    'p50 ${f(r.p50)} '
    'p95 ${f(r.p95)} '
    'p99 ${f(r.p99)} '
    'max ${f(r.maxPump)} | '
    'scroll ${f(r.maxScroll, 0)} px',
  );
}

void _rbPrintHeader() {
  // ignore: avoid_print, the numbers are the result
  print(
    '${"scenario".padRight(46)}  '
    '${"data ms".padLeft(13)} | '
    '${"init ms".padLeft(13)} | '
    '${"pump ms (40 samples)".padLeft(60)} | '
    'extent',
  );
  // ignore: avoid_print, the numbers are the result
  print('-' * 158);
}

void _printSectionBreak(int rows) {
  final dashes = '-' * (158 - 13 - rows.toString().length);
  // ignore: avoid_print, the numbers are the result
  print('-- $rows items $dashes');
}

// ============================================================================
// Tests — realistic counts: 50, 100, 200, 300, 400, 500
// ============================================================================
//
// Each count exercises three implementations:
//   * MzPinnedSectionListView (the package under test)
//   * MzPinnedSectionListView + footers (depth-0 + depth-1 footers added)
//   * SliverList (Flutter stdlib, no pinning — pure scroll baseline)
//   * SliverMainAxisGroup + PinnedHeaderSliver (Flutter's section-list
//     idiom — closest stdlib equivalent that supports pinning)

void main() {
  group('benchmark', () {
    // Without the suite's leak tracker, which records every object made and
    // would slow the times measured here.
    LeakTesting.settings = LeakTesting.settings.withIgnoredAll();
    // Larger surface so we can lay out tall content without overflow
    // warnings tripping the test reporter.
    TestWidgetsFlutterBinding.ensureInitialized();

    final results = <_BmBenchResult>[];

    group('MzPinnedSectionListView benchmarks', () {
      setUpAll(_bmPrintHeader);
      tearDownAll(() {
        // ignore: avoid_print, the numbers are the result
        print('-' * 160);
      });

      Future<void> runScenario(
        WidgetTester tester, {
        required String impl,
        required int rows,
        required bool fixedHeight,
        required Widget Function(_BmDataset, ScrollController) builder,
        bool includeFooters = false,
      }) async {
        final dataSw = Stopwatch()..start();
        final ds = _BmDataset(
          totalRows: rows,
          fixedHeight: fixedHeight,
          includeFooters: includeFooters,
        );
        dataSw.stop();
        final h = fixedHeight ? 'fixed' : 'var  ';
        final foot = includeFooters ? '+foot' : '     ';
        final result = await _bmBench(
          tester: tester,
          label: '$impl × $rows × $h $foot',
          ds: ds,
          builder: builder,
          dataBuildMs: dataSw.elapsedMicroseconds / 1000,
        );
        results.add(result);
        _bmPrintRow(result);
      }

      for (final rows in const [1000, 10000, 50000]) {
        for (final fixedHeight in const [true, false]) {
          final hLabel = fixedHeight ? 'fixed' : 'var';
          testWidgets('PinnedSectionList × $rows × $hLabel', (tester) async {
            await runScenario(
              tester,
              impl: 'MzPinnedSectionListView     ',
              rows: rows,
              fixedHeight: fixedHeight,
              builder: _bmBuildPinnedSection,
            );
          });

          // Same data shape + matching footers at depth-0 and depth-1.
          // Direct A/B for the footer feature's per-frame cost.
          testWidgets('PinnedSectionList × $rows × $hLabel (with footers)', (
            tester,
          ) async {
            await runScenario(
              tester,
              impl: 'MzPinnedSectionListView     ',
              rows: rows,
              fixedHeight: fixedHeight,
              builder: _bmBuildPinnedSection,
              includeFooters: true,
            );
          });

          testWidgets('SliverList × $rows × $hLabel', (tester) async {
            await runScenario(
              tester,
              impl: 'SliverList (no pinning)   ',
              rows: rows,
              fixedHeight: fixedHeight,
              builder: _bmBuildSliverList,
            );
          });

          // SliverMainAxisGroup gets exponentially worse; skip 50k for it
          // to not dominate the test time.
          if (rows <= 10000) {
            testWidgets('MultiSliver × $rows × $hLabel', (tester) async {
              await runScenario(
                tester,
                impl: 'SliverMainAxisGroup+Pinned',
                rows: rows,
                fixedHeight: fixedHeight,
                builder: _bmBuildMultiSliver,
              );
            });
          }
        }
      }
    });
  });

  group('realistic size benchmark', () {
    // Without the suite's leak tracker, which records every object made and
    // would slow the times measured here.
    LeakTesting.settings = LeakTesting.settings.withIgnoredAll();
    TestWidgetsFlutterBinding.ensureInitialized();

    final results = <_RbBenchResult>[];
    // Test discovery runs `group`'s body eagerly; `setUpAll` runs once.
    // We want the section divider to print between size groups, so use
    // a closure variable to remember the last-printed size.
    var lastPrintedSize = -1;

    group('MzPinnedSectionListView realistic-size benchmarks', () {
      setUpAll(_rbPrintHeader);
      tearDownAll(() {
        // ignore: avoid_print, the numbers are the result
        print('-' * 158);
      });

      Future<void> runScenario(
        WidgetTester tester, {
        required String impl,
        required int rows,
        required bool fixedHeight,
        required Widget Function(_RbDataset, ScrollController) builder,
        bool includeFooters = false,
        bool includeHeaders = true,
      }) async {
        if (rows != lastPrintedSize) {
          _printSectionBreak(rows);
          lastPrintedSize = rows;
        }
        final dataSw = Stopwatch()..start();
        final ds = _RbDataset(
          totalRows: rows,
          fixedHeight: fixedHeight,
          includeFooters: includeFooters,
          includeHeaders: includeHeaders,
        );
        dataSw.stop();
        final h = fixedHeight ? 'fixed' : 'var  ';
        // Tag the "no-pins" variant explicitly so the table is scannable
        // — when `includeHeaders=false` the list is a pure-items bag
        // that hits the renderer's `_hasPinnedItems == false` fast path.
        final foot = !includeHeaders
            ? 'NOPIN'
            : (includeFooters ? '+foot' : '     ');
        final result = await _rbBench(
          tester: tester,
          label: '$impl × ${rows.toString().padLeft(3)} × $h $foot',
          ds: ds,
          builder: builder,
          dataBuildMs: dataSw.elapsedMicroseconds / 1000,
        );
        results.add(result);
        _rbPrintRow(result);
      }

      for (final rows in const [50, 100, 200, 300, 400, 500]) {
        for (final fixedHeight in const [true, false]) {
          final hLabel = fixedHeight ? 'fixed' : 'var';

          testWidgets('PinnedSectionList × $rows × $hLabel', (tester) async {
            await runScenario(
              tester,
              impl: 'MzPinnedSectionListView     ',
              rows: rows,
              fixedHeight: fixedHeight,
              builder: _rbBuildPinnedSection,
            );
          });

          testWidgets('PinnedSectionList × $rows × $hLabel (with footers)', (
            tester,
          ) async {
            await runScenario(
              tester,
              impl: 'MzPinnedSectionListView     ',
              rows: rows,
              fixedHeight: fixedHeight,
              builder: _rbBuildPinnedSection,
              includeFooters: true,
            );
          });

          // No-pins variant: pure TestRow bag, no TestRow / TestRow
          // anywhere. Exercises the renderer's `_hasPinnedItems == false`
          // fast path — chain compute / chain-set clears / paint passes 2-3
          // / hit-test pinned passes / active-chain skip checks all elided.
          testWidgets('PinnedSectionList × $rows × $hLabel (no pins)', (
            tester,
          ) async {
            await runScenario(
              tester,
              impl: 'MzPinnedSectionListView     ',
              rows: rows,
              fixedHeight: fixedHeight,
              builder: _rbBuildPinnedSection,
              includeHeaders: false,
            );
          });

          testWidgets('SliverList × $rows × $hLabel', (tester) async {
            await runScenario(
              tester,
              impl: 'SliverList (no pinning)     ',
              rows: rows,
              fixedHeight: fixedHeight,
              builder: _rbBuildSliverList,
            );
          });

          testWidgets('MultiSliver × $rows × $hLabel', (tester) async {
            await runScenario(
              tester,
              impl: 'SliverMainAxisGroup+Pinned  ',
              rows: rows,
              fixedHeight: fixedHeight,
              builder: _rbBuildMultiSliver,
            );
          });
        }
      }
    });
  });
}
