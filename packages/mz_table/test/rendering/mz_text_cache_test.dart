// Consolidated tests for rendering/mz_text_cache_test.dart.

import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rendering/mz_text_cache.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/rows/raw_mz_table_row.dart';
import 'package:mz_table/src/table/mz_table_scope.dart';

import '../support/perf_harness.dart';

// ---- core (mz_text_cache_test.dart) ----
// MzTextCache: a table's own least-recently-used cache of laid-out lines
// (R20: owned by the table State, no process-wide instance).

const _style = TextStyle(fontSize: 14);

MzCachedParagraph _line(MzTextCache cache, String text) =>
    cache.paragraph(text, _style, TextDirection.ltr, TextScaler.noScaling);

// ---- dropPaths (mz_text_cache_drop_paths_test.dart) ----
// The paragraph refcount on every path that drops a row's text: scroll
// out, new row data (same rows, new text), rows removed, columns replaced,
// unmount. Each path drops more distinct paragraphs than the text cache
// holds. Budget, while the table is still mounted: undisposed paragraphs
// <= the cache capacity + the paragraphs painted now; after unmount: <= the
// capacity.
//
// The 1:1 port of test/legacy/text/mz_text_cache_drop_paths_test.dart
// (rows by index; new row data is a new dataVersion of the delegate, the
// rows' revision; the new table has one text cache, of
// MzTablePerformance.textCacheSize).

List<MzColumnNode> _columns(int round, List<List<String>> Function() rows) => [
  for (var c = 0; c < columnCountBig; c++)
    MzColumn(
      id: 'c$c-$round',
      title: 'C$c',
      width: const MzColumnWidth.fixed(120),
      text: (r) => '${rows()[r][c]} k$round',
    ),
];

// ---- overflowCost (mz_text_cache_overflow_cost_test.dart) ----
// Text wider than its cell, ellipsized on one line, is laid out once as the
// cell first shows (not at its own width first, then again ellipsized at
// the cell's).
//
// The 1:1 port of test/legacy/cells/mz_painted_cell_overflow_perf_test.dart
// (rows by index). The legacy painted cell's layouts were the fitted-text
// layouts plus the text cache's misses; the new rows lay their text out
// through the table's text cache only, so its misses are the layouts.

// ---- release (mz_text_cache_release_test.dart) ----
// The text cache disposes the paragraphs it evicts, and the rows release
// the ones they drop: after the table is gone, at most the cache's
// capacity of the paragraphs it laid out is still undisposed.
// Control: a short scroll (fewer paragraphs than the capacity).
//
// The 1:1 port of test/legacy/text/mz_text_cache_release_test.dart (rows
// by index; the new table has one text cache, MzTextCache, of
// MzTablePerformance.textCacheSize, so the budget is that capacity; the
// legacy one had a second, smaller fitted-text cache under it).

final _cols = <MzColumnNode>[
  for (var c = 0; c < columnCountBig; c++)
    MzColumn(
      id: 'c$c',
      title: 'Column $c',
      width: const MzColumnWidth.fixed(125),
      text: (row) => bigRows[row].at(c),
    ),
];

/// [table] in a [viewSize] view.
Future<void> pumpBigTable(WidgetTester tester, Widget table) async {
  tester.view
    ..physicalSize = viewSize
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    Directionality(textDirection: TextDirection.ltr, child: table),
  );
}

void main() {
  group('core', () {
    test('capacity trims at once and must not be negative', () {
      // The table's own cache (R20), not a shared one.
      final cache = MzTextCache();
      addTearDown(cache.dispose);
      for (var i = 0; i < 4; i++) {
        _line(cache, 't$i');
      }
      expect(cache.length, 4);
      cache.capacity = 1;
      expect(cache.length, 1);
      expect(() => cache.capacity = -1, throwsAssertionError);
    });

    test('a line laid out once is answered from the cache', () {
      final cache = MzTextCache();
      addTearDown(cache.dispose);
      final first = _line(cache, 'alpha');
      expect((cache.hits, cache.misses), (0, 1));
      expect(_line(cache, 'alpha'), same(first));
      expect((cache.hits, cache.misses), (1, 1));
      expect(cache.length, 1);
      expect(first.width, greaterThan(0));
      expect(first.height, greaterThan(0));
    });

    // Moved with the timeline's own label cache, which this cache replaces
    // (mz_timeline draws its labels with the table's).
    test('equal styles share a line', () {
      final cache = MzTextCache();
      addTearDown(cache.dispose);
      final line = cache.paragraph(
        'Q1',
        const TextStyle(fontSize: 12),
        TextDirection.ltr,
        TextScaler.noScaling,
      );
      // A style built again, as a theme merge does on every build.
      final again = const TextStyle(fontSize: 10).copyWith(fontSize: 12);
      expect(
        cache.paragraph('Q1', again, TextDirection.ltr, TextScaler.noScaling),
        same(line),
      );
    });

    test('two caches share nothing', () {
      final a = MzTextCache();
      final b = MzTextCache();
      addTearDown(a.dispose);
      addTearDown(b.dispose);
      expect(_line(a, 'x'), isNot(same(_line(b, 'x'))));
    });

    test('the least recently used line goes first, and a lower capacity '
        'evicts at once', () {
      final cache = MzTextCache(capacity: 2);
      addTearDown(cache.dispose);
      final a = _line(cache, 'a');
      _line(cache, 'b');
      _line(cache, 'a'); // a is now the most recent
      _line(cache, 'c'); // evicts b
      expect(cache.length, 2);
      expect(_line(cache, 'a'), same(a));
      final misses = cache.misses;
      _line(cache, 'b');
      expect(cache.misses, misses + 1);
      cache.capacity = 1;
      expect(cache.length, 1);
    });

    test('capacity zero caches nothing', () {
      final cache = MzTextCache(capacity: 0);
      (_line(cache, 'a')..retain()).release();
      expect(cache.length, 0);
      expect(cache.misses, 1);
    });

    test('a line a painter holds stays alive after eviction and clear', () {
      final cache = MzTextCache(capacity: 1);
      final held = _line(cache, 'held')..retain();
      _line(cache, 'other');
      cache.clear();
      expect(cache.length, 0);
      // Still paintable: its holder has not let go.
      expect(held.paragraph.longestLine, greaterThan(0));
      held.release();
    });

    test('a right-to-left line lays out at its own width', () {
      final cache = MzTextCache();
      addTearDown(cache.dispose);
      final line = cache.paragraph(
        'שלום',
        _style,
        TextDirection.rtl,
        TextScaler.noScaling,
      );
      expect(line.paragraph.width, line.width);
    });

    group('one ellipsized line fitted to a width', () {
      MzCachedParagraph fitted(
        MzTextCache cache,
        String text,
        double width, {
        TextDirection direction = TextDirection.ltr,
      }) => cache.paragraph(
        text,
        _style,
        direction,
        TextScaler.noScaling,
        width: width,
        ellipsis: true,
      );

      test('serves another width it fits in, as TextPainter keeps its '
          'layout', () {
        final cache = MzTextCache();
        addTearDown(cache.dispose);
        final line = fitted(cache, 'alpha', 200);
        expect(line.exceeded, isFalse);
        expect(fitted(cache, 'alpha', 150), same(line));
        expect(fitted(cache, 'alpha', line.width), same(line));
        expect((cache.hits, cache.misses), (2, 1));
        expect(cache.length, 1);
      });

      test('is laid out again where it does not fit, and the cut line only '
          'at its own width', () {
        final cache = MzTextCache();
        addTearDown(cache.dispose);
        final line = fitted(cache, 'alpha beta gamma', 300);
        final cut = fitted(cache, 'alpha beta gamma', 40);
        expect(cut, isNot(same(line)));
        expect(cut.exceeded, isTrue);
        expect(fitted(cache, 'alpha beta gamma', 40), same(cut));
        final cut60 = fitted(cache, 'alpha beta gamma', 60);
        expect(cut60, isNot(same(cut)));
        expect(cache.misses, 3);
        expect(cache.length, 3);
        // All three layouts (un-ellipsized fit + both ellipsized widths)
        // coexist without ping-pong eviction.
        expect(fitted(cache, 'alpha beta gamma', 300), same(line));
        expect(fitted(cache, 'alpha beta gamma', 40), same(cut));
        expect(fitted(cache, 'alpha beta gamma', 60), same(cut60));
        expect(cache.misses, 3);
      });

      test('paints its box from the start edge: a left-to-right line at 0, a '
          'right-to-left one from where it starts in its width', () {
        final cache = MzTextCache();
        addTearDown(cache.dispose);
        expect(fitted(cache, 'alpha', 200).start, 0);
        final rtl = fitted(cache, 'שלום', 200, direction: TextDirection.rtl);
        expect(rtl.start, 200 - rtl.width);
        expect(
          cache
              .paragraph(
                'alpha',
                _style,
                TextDirection.ltr,
                TextScaler.noScaling,
                width: 200,
                textAlign: TextAlign.right,
                ellipsis: true,
              )
              .start,
          0,
        );
      });
    });
  });
  group('dropPaths', () {
    final capacity = const MzTablePerformance().textCacheSize;
    for (final path in ['scroll out', 'new data', 'rows removed', 'columns']) {
      testWidgets('$path: dropped paragraphs are disposed', (tester) async {
        var rows = [
          for (final r in bigRows.take(20000))
            [for (var c = 0; c < columnCountBig; c++) r.at(c)],
        ];
        var version = 0;
        var round = 0;
        var columns = _columns(0, () => rows);
        tester.view
          ..physicalSize = viewSize
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Host(
              builder: (context, host) => MzTable(
                delegate: MzTableBuilderDelegate(
                  rowCount: rows.length,
                  dataVersion: version,
                ),
                itemExtent: rowH,
                columns: columns,
              ),
            ),
          ),
        );
        final host = tester.state<HostState>(find.byType(Host));
        final v = scrollOf(tester, Axis.vertical);
        final seen = <ui.Paragraph>{};
        int painted() {
          var n = 0;
          for (final r
              in tester.allRenderObjects.whereType<RenderMzTableRow>()) {
            for (final p in r.debugParagraphs) {
              seen.add(p.paragraph);
              n++;
            }
          }
          return n;
        }

        painted();
        for (var i = 0; i < 30; i++) {
          round++;
          switch (path) {
            case 'scroll out':
              v.jumpTo(v.pixels + 900);
            case 'new data':
              host.update(() {
                rows = [
                  for (var r = 0; r < rows.length; r++)
                    [for (var c = 0; c < columnCountBig; c++) 'v$round-$r-$c'],
                ];
                version++;
              });
            case 'rows removed':
              host.update(() {
                rows = [...rows]..removeRange(0, 40);
                version++;
              });
            case 'columns':
              host.update(() => columns = _columns(round, () => rows));
          }
          await tester.pump();
          painted();
        }
        final now = painted();
        final liveMounted = seen.where((p) => !p.debugDisposed).length;
        await unmount(tester);
        final liveAfter = seen.where((p) => !p.debugDisposed).length;
        expect(seen.length, greaterThan(capacity * 2));
        expect(
          liveMounted,
          lessThanOrEqualTo(capacity + now),
          reason: 'mounted: of ${seen.length} ($now painted)',
        );
        expect(liveAfter, lessThanOrEqualTo(capacity), reason: 'unmounted');
      });
    }
  });
  group('overflowCost', () {
    testWidgets('a new overflowing cell is laid out once', (tester) async {
      final vc = ScrollController();
      addTearDown(vc.dispose);
      final cols = [
        for (var c = 0; c < columnCountBig; c++)
          MzColumn(
            id: 'c$c',
            title: 'C$c',
            width: const MzColumnWidth.fixed(80),
            text: (r) {
              Calls.text++;
              return 'row ${bigRows[r].id} column $c long text';
            },
          ),
      ];
      tester.view
        ..physicalSize = viewSize
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: MzTable.builder(
            rowCount: rowCountBig,
            rowKey: (i) => bigRows[i].id,
            itemExtent: rowH,
            columns: cols,
            verticalDetails: ScrollableDetails.vertical(controller: vc),
          ),
        ),
      );
      final cache = MzTableScope.of(
        tester.element(find.byType(RawMzTableRow).first),
      ).textCache;
      final misses = cache.misses;
      final texts = Calls.text;
      vc.jumpTo(rowH * 70000);
      await tester.pump();
      final layouts = cache.misses - misses;
      final read = Calls.text - texts;
      expect(read, greaterThan(0));
      expect(layouts, lessThanOrEqualTo(read * 1.1));
    });
  });
  group('release', () {
    for (final screens in [3, 300]) {
      testWidgets('$screens screens scrolled: paragraphs are released', (
        tester,
      ) async {
        await pumpBigTable(
          tester,
          MzTable.builder(
            rowCount: rowCountBig,
            rowKey: (i) => bigRows[i].id,
            itemExtent: rowH,
            columns: _cols,
          ),
        );
        final v = scrollOf(tester, Axis.vertical);
        final seen = <ui.Paragraph>{};
        void collect() {
          for (final r
              in tester.allRenderObjects.whereType<RenderMzTableRow>()) {
            for (final p in r.debugParagraphs) {
              seen.add(p.paragraph);
            }
          }
        }

        collect();
        for (var i = 0; i < screens; i++) {
          v.jumpTo(v.pixels + 900);
          await tester.pump();
          collect();
        }
        await unmount(tester);
        final live = seen.where((p) => !p.debugDisposed).length;
        expect(
          live,
          lessThanOrEqualTo(const MzTablePerformance().textCacheSize),
          reason: 'of ${seen.length}',
        );
      });
    }

    test(
      'cached paragraph baseline, boxed, capacity, and equal style reuse',
      () {
        final cache = MzTextCache(capacity: 2);
        expect(cache.capacity, 2);
        final p1 = cache.paragraph(
          'hello',
          const TextStyle(fontSize: 14),
          TextDirection.ltr,
          TextScaler.noScaling,
        );
        expect(p1.boxed, isTrue);
        expect(p1.baseline, greaterThan(0));
        // Equal but non-identical TextStyle instance hits the same style slot.
        final size = [14.0].single;
        final p2 = cache.paragraph(
          'hello',
          TextStyle(fontSize: size),
          TextDirection.ltr,
          TextScaler.noScaling,
        );
        expect(p2, same(p1));
        final unboxed = cache.paragraph(
          'unboxed',
          TextStyle(fontSize: size),
          TextDirection.ltr,
          TextScaler.noScaling,
          width: 40,
          maxLines: 2,
        );
        expect(unboxed.boxed, isFalse);
        cache.dispose();
      },
    );

    test(
      'style slot equality hits when cache retains key past 16 style slots',
      () {
        final cache = MzTextCache(capacity: 64);
        final s0 = TextStyle(fontSize: [14.0].single);
        final p0 = cache.paragraph(
          'x',
          s0,
          TextDirection.ltr,
          TextScaler.noScaling,
        );
        // Fill > 16 distinct style slots to evict s0 from the slot list while
        // keeping ('x', s0) in the paragraph entries map.
        for (var i = 1; i <= 18; i++) {
          cache.paragraph(
            'k$i',
            TextStyle(fontSize: 14.0 + i),
            TextDirection.ltr,
            TextScaler.noScaling,
          );
        }
        final again = cache.paragraph(
          'x',
          TextStyle(fontSize: [14.0].single),
          TextDirection.ltr,
          TextScaler.noScaling,
        );
        expect(again, same(p0));
        cache.dispose();
      },
    );

    testWidgets('MzTextCache.maybeOf returns null outside a table', (
      tester,
    ) async {
      MzTextCache? found;
      await tester.pumpWidget(
        Builder(
          builder: (context) {
            found = MzTextCache.maybeOf(context);
            return const SizedBox.shrink();
          },
        ),
      );
      expect(found, isNull);
    });

    test('non-start-aligned single-line paragraphs at different widths do not '
        'thrash each other', () {
      final cache = MzTextCache(capacity: 16);
      final a = cache.paragraph(
        '123.45',
        const TextStyle(fontSize: 14),
        TextDirection.ltr,
        TextScaler.noScaling,
        width: 80,
        textAlign: TextAlign.end,
      );
      final b = cache.paragraph(
        '123.45',
        const TextStyle(fontSize: 14),
        TextDirection.ltr,
        TextScaler.noScaling,
        width: 120,
        textAlign: TextAlign.end,
      );
      expect(a, isNot(same(b)));
      expect(
        cache.paragraph(
          '123.45',
          const TextStyle(fontSize: 14),
          TextDirection.ltr,
          TextScaler.noScaling,
          width: 80,
          textAlign: TextAlign.end,
        ),
        same(a),
      );
      expect(
        cache.paragraph(
          '123.45',
          const TextStyle(fontSize: 14),
          TextDirection.ltr,
          TextScaler.noScaling,
          width: 120,
          textAlign: TextAlign.end,
        ),
        same(b),
      );
      cache.dispose();
    });

    test(
      'boxed single-line cells across different column widths coexist without '
      'ping-pong eviction thrash and dispose evicted paragraphs cleanly',
      () {
        final cache = MzTextCache(capacity: 16);
        const text = 'Engineering Department Operations';
        MzCachedParagraph getAt(double width) => cache.paragraph(
          text,
          _style,
          TextDirection.ltr,
          TextScaler.noScaling,
          width: width,
          ellipsis: true,
        );

        // Warm up 3 distinct column widths: wide un-ellipsized + 2 ellipsized.
        final wide = getAt(600);
        final narrow50 = getAt(50);
        final narrow90 = getAt(90);
        expect(wide.exceeded, isFalse);
        expect(narrow50.exceeded, isTrue);
        expect(narrow90.exceeded, isTrue);
        expect(cache.misses, 3);
        expect(cache.length, 3);

        // Alternate across all 3 widths for 50 rows -> 0 additional misses.
        for (var i = 0; i < 50; i++) {
          expect(getAt(600), same(wide));
          expect(getAt(500), same(wide));
          expect(getAt(50), same(narrow50));
          expect(getAt(90), same(narrow90));
        }
        expect(cache.misses, 3);
        expect(cache.hits, 200);

        // Eviction via capacity reduction and dispose releases every Paragraph.
        final pWide = wide.paragraph;
        final p50 = narrow50.paragraph;
        final p90 = narrow90.paragraph;
        cache.capacity = 1;
        expect(cache.length, 1);
        final disposedAfterTrim = [
          pWide,
          p50,
          p90,
        ].where((p) => p.debugDisposed).length;
        expect(disposedAfterTrim, 2);
        cache.dispose();
        expect(pWide.debugDisposed, isTrue);
        expect(p50.debugDisposed, isTrue);
        expect(p90.debugDisposed, isTrue);
      },
    );
  });
}
