// A/B benchmark: MzSliver with vs without a global `itemExtent`
// hint. Items all use `TestRow.extent: null` (fully dynamic content)
// so the renderer is forced through its measurement path either way.
// The variable is whether the consumer provides a `48` starting
// estimate or `null` (bootstrap measurement seeds the cache instead).
//
// What the benchmark measures:
//   * data build time (item construction)
//   * initial pump (first layout — bootstrap fires here when null)
//   * 40 scroll-position pumps over the full content length
//
// Headers + items both lack declared heights so the bootstrap +
// running-average path is fully exercised.

// ignore_for_file: avoid_print, the numbers are the result

@Tags(['perf'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:leak_tracker_flutter_testing/leak_tracker_flutter_testing.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_pinned_section_list_view.dart';
import '../support/test_rows.dart';

const double _viewportHeight = 720;
const int _scrollPositions = 40;

// -----------------------------------------------------------------------------
// Dataset — region/country/items, all variable-height (no declared heights
// on items or headers). Mirrors the realistic case where the consumer
// hasn't pre-computed extents.

class _Dataset {
  _Dataset({required this.totalRows}) {
    _build();
  }

  final int totalRows;
  final List<TestRow> items = [];

  void _build() {
    // ~20 items per country, 5 countries per region — keeps the
    // depth-0 and depth-1 header chain interesting.
    const itemsPerCountry = 20;
    const countriesPerRegion = 5;
    const itemsPerRegion = itemsPerCountry * countriesPerRegion;
    final regions = (totalRows / itemsPerRegion).ceil();
    var produced = 0;
    for (var r = 0; r < regions; r++) {
      items.add(
        TestRow.header(
          id: 'r$r',
          builder: (_) => _Header(label: 'Region $r'),
        ),
      );
      for (var c = 0; c < countriesPerRegion; c++) {
        items.add(
          TestRow.header(
            id: 'r$r-c$c',
            builder: (_) => _Header(label: 'Country $c', depth: 1),
          ),
        );
        for (var i = 0; i < itemsPerCountry && produced < totalRows; i++) {
          items.add(
            TestRow.item(
              id: 'r$r-c$c-i$i',
              // No declared height — dynamic content.
              builder: (_) => _Row(index: produced),
            ),
          );
          produced++;
        }
        if (produced >= totalRows) break;
      }
      if (produced >= totalRows) break;
    }
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.label, this.depth = 0});
  final String label;
  final int depth;
  @override
  Widget build(BuildContext context) {
    return Container(
      height: depth == 0 ? 44 : 36,
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      color: depth == 0 ? Colors.blue.shade50 : Colors.green.shade50,
      child: Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.index});
  final int index;
  @override
  Widget build(BuildContext context) {
    return Container(
      height: 56,
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Text('Row $index'),
    );
  }
}

// -----------------------------------------------------------------------------
// Bench harness.

class _BenchResult {
  _BenchResult({
    required this.label,
    required this.dataBuildMs,
    required this.initialPumpMs,
    required this.scrollPumpsMs,
    required this.maxScroll,
    required this.finalMaxScroll,
  });

  final String label;
  final double dataBuildMs;
  final double initialPumpMs;
  final List<double> scrollPumpsMs;
  final double maxScroll;
  final double finalMaxScroll;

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

Future<_BenchResult> _bench({
  required WidgetTester tester,
  required String label,
  required _Dataset ds,
  required double? itemExtent,
  required double dataBuildMs,
}) async {
  // First pump an empty tree so the previous bench's render object is
  // disposed. Without this, sequential `pumpWidget` calls would reuse
  // the same `RenderMzSliver` instance and the second
  // bench would inherit the first's measurement caches — defeating
  // the A/B.
  await tester.pumpWidget(const SizedBox.shrink());
  final controller = ScrollController();
  final pumpSw = Stopwatch()..start();
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SizedBox(
          height: _viewportHeight,
          child: MzPinnedSectionListView(
            items: ds.items,
            controller: controller,
            itemExtent: itemExtent,
          ),
        ),
      ),
    ),
  );
  pumpSw.stop();
  // One settle pump for any post-bootstrap reconciliation.
  await tester.pump();

  final maxScroll = controller.position.maxScrollExtent;
  final scrollPumpsMs = <double>[];
  if (maxScroll > 0) {
    final step = maxScroll / _scrollPositions;
    for (var i = 1; i <= _scrollPositions; i++) {
      controller.jumpTo(step * i);
      final sw = Stopwatch()..start();
      await tester.pump();
      sw.stop();
      scrollPumpsMs.add(sw.elapsedMicroseconds / 1000);
    }
  }
  final finalMaxScroll = controller.position.maxScrollExtent;
  controller.dispose();

  return _BenchResult(
    label: label,
    dataBuildMs: dataBuildMs,
    initialPumpMs: pumpSw.elapsedMicroseconds / 1000,
    scrollPumpsMs: scrollPumpsMs,
    maxScroll: maxScroll,
    finalMaxScroll: finalMaxScroll,
  );
}

void _printRow(_BenchResult r) {
  String f(double v, [int p = 2]) => v.toStringAsFixed(p).padLeft(8);
  print(
    '${r.label.padRight(48)}  '
    'data ${f(r.dataBuildMs, 1)} | '
    'init ${f(r.initialPumpMs, 1)} | '
    'pump avg ${f(r.avgPumpMs)} '
    'p50 ${f(r.p50)} '
    'p95 ${f(r.p95)} '
    'p99 ${f(r.p99)} '
    'max ${f(r.maxPump)} | '
    'scroll i=${f(r.maxScroll, 0)} f=${f(r.finalMaxScroll, 0)} px',
  );
}

void _printHeader() {
  print('-' * 160);
  print(
    '${"scenario".padRight(48)}  '
    '${"data ms".padLeft(13)} | '
    '${"init ms".padLeft(13)} | '
    '${"pump ms (40 samples)".padLeft(60)} | '
    'extent',
  );
  print('-' * 160);
}

void main() {
  // Without the suite's leak tracker, which records every object made and
  // would slow the times measured here.
  LeakTesting.settings = LeakTesting.settings.withIgnoredAll();
  TestWidgetsFlutterBinding.ensureInitialized();

  group('MzSliver itemExtent A/B benchmark', () {
    setUpAll(_printHeader);
    tearDownAll(() => print('-' * 160));

    Future<void> runPair(WidgetTester tester, int rows) async {
      // A/B for the rigid contract: `itemExtent: 56` matches the
      // item's intrinsic height so both variants produce the same
      // visual + the same `scrollExtent`. Only the renderer path
      // differs — RIGID skips Phase 3 measurement / `applyExtentChanges`
      // / scroll correction; SOFT runs the full measure-and-reconcile
      // sweep.
      //
      // Each variant pumps an empty tree first inside `_bench` so the
      // previous bench's render object is disposed — otherwise the
      // second bench would inherit the first's measurement cache.
      //
      // Note on order: whichever variant runs first pays a JIT
      // warm-up cost (much higher `init ms`). For an apples-to-apples
      // comparison of steady-state pump times, look at the larger
      // scenarios (10k / 50k) where the warm-up cost is amortised.
      final dsA = _Dataset(totalRows: rows);
      final aSw = Stopwatch()..start();
      final dsADataMs = aSw.elapsedMicroseconds / 1000;
      aSw.stop();
      final withExtent = await _bench(
        tester: tester,
        label: 'RIGID itemExtent=56 × $rows × var',
        ds: dsA,
        itemExtent: 56,
        dataBuildMs: dsADataMs,
      );
      _printRow(withExtent);

      final dsB = _Dataset(totalRows: rows);
      final bSw = Stopwatch()..start();
      final dsBDataMs = bSw.elapsedMicroseconds / 1000;
      bSw.stop();
      final withoutExtent = await _bench(
        tester: tester,
        label: 'SOFT  itemExtent=null × $rows × var',
        ds: dsB,
        itemExtent: null,
        dataBuildMs: dsBDataMs,
      );
      _printRow(withoutExtent);
      print('');
    }

    for (final rows in const [1000, 10000, 50000]) {
      testWidgets('itemExtent A/B × $rows × var', (tester) async {
        await runPair(tester, rows);
      });
    }
  });
}
