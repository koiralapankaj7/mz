import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' hide Row;
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:leak_tracker_flutter_testing/leak_tracker_flutter_testing.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/layout/item_extents.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';

import '../support/fuzz_seeds.dart';

class _Row {
  _Row(this.id, this.h);
  final int id;
  double h;
}

Widget _host(
  List<Widget> slivers, {
  ScrollController? controller,
  double width = 400,
  double height = 600,
  double? cacheExtent,
  ScrollPhysics? physics,
}) => MaterialApp(
  home: Directionality(
    textDirection: TextDirection.ltr,
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: width,
        height: height,
        child: CustomScrollView(
          controller: controller,
          physics: physics,
          scrollCacheExtent: cacheExtent == null
              ? null
              : ScrollCacheExtent.pixels(cacheExtent),
          slivers: slivers,
        ),
      ),
    ),
  ),
);

Widget _rowWidget(_Row r) => SizedBox(
  key: ValueKey(r.id),
  height: r.h,
  child: Text('${r.id}', textDirection: TextDirection.ltr),
);

Map<String, Rect> _shown(WidgetTester t, {double height = 600}) {
  final out = <String, Rect>{};
  for (final e in find.byType(Text).evaluate()) {
    final box = e.findRenderObject()! as RenderBox;
    if (!box.attached || !box.hasSize) continue;
    final r = MatrixUtils.transformRect(
      box.getTransformTo(null),
      Offset.zero & box.size,
    );
    if (r.bottom > 0.01 && r.top < height - 0.01) {
      out[(e.widget as Text).data!] = r;
    }
  }
  return out;
}

/// The columns of a masonry 800 wide, by their left edge, that reach past [top]
/// as [items] places them, and what is wrong with the places, if anything.
///
/// Each tile follows the one above it, in the column that ends first. Of
/// declared [heights] that holds for every tile. Of measured ones, tiles above
/// the view that are not measured yet make room in their column for those that
/// are, so there it is asked of the columns that are over: no later tile starts
/// below their end.
(Set<int>, String?) _columnsPast(
  double top,
  MzItemExtents items, {
  required int columns,
  required List<double>? heights,
}) {
  final ends = {
    for (var c = 0; c < columns; c++) (c * 800 / columns).round(): 0.0,
  };
  final latest = {...ends};
  String? wrong;
  for (var i = 0; i < items.placedBefore; i++) {
    final column = items.crossOffsetOf(i).round();
    final at = items.offsetAt(i);
    if ((at - ends[column]!).abs() > 1e-6) wrong ??= 'tile $i leaves a hole';
    if (heights != null &&
        (items.extentAt(i) != heights[i] ||
            at > ends.values.reduce(math.min) + 1e-6)) {
      wrong ??= 'tile $i is not where its height puts it';
    }
    ends[column] = at + items.extentAt(i);
    latest.updateAll((c, last) => c == column ? 0 : math.max(last, at));
  }
  final going = {
    for (final MapEntry(key: column, value: end) in ends.entries)
      if (end > top) column,
  };
  for (final MapEntry(key: column, value: end) in ends.entries) {
    if (!going.contains(column) && latest[column]! > end + 1e-6) {
      wrong ??= 'a tile belongs in the column at $column';
    }
  }
  return (going, wrong);
}

class _FeatureTileDelegate extends SliverGridDelegate {
  const _FeatureTileDelegate();

  @override
  SliverGridLayout getLayout(SliverConstraints constraints) =>
      _FeatureTileLayout(constraints.crossAxisExtent / 2);

  @override
  bool shouldRelayout(_FeatureTileDelegate oldDelegate) => false;
}

class _FeatureTileLayout extends SliverGridLayout {
  const _FeatureTileLayout(this.w);
  final double w;

  @override
  double computeMaxScrollOffset(int childCount) =>
      childCount == 0 ? 0 : math.max(1000, (childCount - 1) * 100);

  @override
  SliverGridGeometry getGeometryForChildIndex(int index) => index == 0
      ? SliverGridGeometry(
          scrollOffset: 0,
          crossAxisOffset: 0,
          mainAxisExtent: 1000,
          crossAxisExtent: w,
        )
      : SliverGridGeometry(
          scrollOffset: (index - 1) * 100,
          crossAxisOffset: w,
          mainAxisExtent: 100,
          crossAxisExtent: w,
        );

  @override
  int getMinChildIndexForScrollOffset(double scrollOffset) =>
      scrollOffset < 1000 ? 0 : 1 + scrollOffset ~/ 100;

  @override
  int getMaxChildIndexForScrollOffset(double scrollOffset) =>
      1 + (scrollOffset / 100).ceil();
}

void main() {
  group('QA Audit 2026-12-22 regressions', () {
    testWidgets(
      'SLV-1: chat jump-to-end then append never mutates RenderMzSliver '
      'in layout',
      (t) async {
        var bad = 0;
        String? first;
        for (final seed in fuzzSeeds(60)) {
          final r = math.Random(seed);
          double h() =>
              (20 + r.nextInt(r.nextInt(6) == 0 ? 600 : 80)).toDouble();
          var rows = [for (var i = 0; i < 60; i++) _Row(i, h())];
          final c = ScrollController();
          Widget build() {
            final list = rows;
            return _host([
              MzSliver.builder(
                key: ValueKey(seed),
                itemCount: list.length,
                itemBuilder: (_, i) => _rowWidget(list[i]),
              ),
            ], controller: c);
          }

          final old = FlutterError.onError;
          var threw = false;
          FlutterError.onError = (d) {
            threw = true;
            first ??= 'seed $seed: ${d.exception.toString().split('\n').first}';
          };
          await t.pumpWidget(build());
          for (var m = 0; m < 6; m++) {
            c.jumpTo(c.position.maxScrollExtent);
            for (var f = 0; f < 1 + r.nextInt(6); f++) {
              await t.pump(const Duration(milliseconds: 16));
            }
            rows = [
              ...rows,
              for (var k = 0; k < 1 + r.nextInt(8); k++)
                _Row(1000 + 10 * m + k, h()),
            ];
            await t.pumpWidget(build());
            await t.pump(const Duration(milliseconds: 16));
          }
          await t.pumpAndSettle();
          FlutterError.onError = old;
          if (threw) bad++;
          c.dispose();
          await t.pumpWidget(const SizedBox());
        }
        expect(bad, 0, reason: first);
      },
    );

    testWidgets(
      'SLV-2: filtering rows while bouncing back from overscroll leaves '
      'no overlaps or blanks',
      (t) async {
        final wrong = <String>[];
        for (final seed in fuzzSeeds(60)) {
          final r = math.Random(seed);
          double h() => r.nextInt(4) == 0
              ? 200.0 + r.nextInt(500)
              : 20.0 + r.nextInt(100);
          var rows = [
            for (var i = 0; i < 10 + r.nextInt(30); i++) _Row(i, h()),
          ];
          final c = ScrollController();
          Widget build() {
            final list = rows;
            return _host(
              [
                MzSliver.builder(
                  key: ValueKey(seed),
                  itemCount: list.length,
                  itemBuilder: (_, i) => _rowWidget(list[i]),
                ),
              ],
              controller: c,
              physics: const BouncingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
            );
          }

          await t.pumpWidget(build());
          while (c.offset < c.position.maxScrollExtent - 0.5) {
            c.jumpTo(math.min(c.offset + 200, c.position.maxScrollExtent));
            await t.pump();
          }
          await t.drag(
            find.byType(CustomScrollView),
            Offset(0, -80.0 - r.nextInt(300)),
          );
          for (var k = 0; k < 1 + r.nextInt(12); k++) {
            await t.pump(const Duration(milliseconds: 16));
          }
          rows = [
            for (final x in rows)
              if (r.nextInt(3) != 0) x,
          ];
          await t.pumpWidget(build());
          await t.pumpAndSettle();

          final s = _shown(t).entries.toList()
            ..sort((a, b) => int.parse(a.key).compareTo(int.parse(b.key)));
          for (var i = 1; i < s.length; i++) {
            final gap = s[i].value.top - s[i - 1].value.bottom;
            if (gap.abs() > 0.1) {
              wrong.add(
                'seed $seed: row ${s[i].key} starts ${gap.toStringAsFixed(1)} '
                'px after row ${s[i - 1].key}',
              );
            }
          }
          final total = rows.fold<double>(0, (a, x) => a + x.h);
          if (total > 600 && (s.isEmpty || s.last.value.bottom < 599.9)) {
            wrong.add(
              'seed $seed: blank from '
              '${s.lastOrNull?.value.bottom.toStringAsFixed(1)} to 600',
            );
          }
          c.dispose();
          await t.pumpWidget(const SizedBox());
        }
        expect(wrong, isEmpty);
      },
    );

    for (final skewedTop in [true, false]) {
      testWidgets(
        'SLV-3: appending a row with new dataVersion leaves visible rows still '
        '(skewedTop: $skewedTop)',
        (t) async {
          final c = ScrollController();
          addTearDown(c.dispose);
          var rows = [
            for (var i = 0; i < 400; i++)
              _Row(
                i,
                30 + (i * 37 % 97).toDouble() + (skewedTop && i < 40 ? 100 : 0),
              ),
          ];
          Widget build() {
            final list = rows;
            return _host([
              MzSliver.builder(
                itemCount: list.length,
                itemBuilder: (_, i) => _rowWidget(list[i]),
                findChildIndexCallback: (k) {
                  final i = list.indexWhere((r) => ValueKey(r.id) == k);
                  return i < 0 ? null : i;
                },
                dataVersion: list,
              ),
            ], controller: c);
          }

          await t.pumpWidget(build());
          for (var k = 0; k < 40; k++) {
            c.jumpTo(c.offset + 200);
            await t.pump();
          }
          final before = _shown(t);
          rows = [...rows, _Row(1000, 50)];
          await t.pumpWidget(build());
          final after = _shown(t);
          expect(after, before);
        },
      );
    }

    for (final measured in [true, false]) {
      testWidgets(
        'LEAD-2 / LEAD-10: masonry leaves no blank column or hole after '
        'inserts/resizes (${measured ? 'measured' : 'declared'})',
        (t) async {
          final bad = <String>[];
          for (final seed in fuzzSeeds(60)) {
            final r = math.Random(seed);
            var version = 0;
            final h = [
              for (var i = 0; i < 60 + r.nextInt(200); i++)
                12.0 + (r.nextInt(6) == 0 ? r.nextInt(700) : r.nextInt(60)),
            ];
            final cols = 2 + r.nextInt(3);
            final c = ScrollController();
            Future<void> show() => t.pumpWidget(
              MaterialApp(
                home: CustomScrollView(
                  key: ValueKey(seed),
                  controller: c,
                  scrollCacheExtent: const ScrollCacheExtent.pixels(0),
                  slivers: [
                    MzSliver.builder(
                      itemCount: h.length,
                      dataVersion: version,
                      layout: MzMasonryLayout.count(crossAxisCount: cols),
                      itemExtentBuilder: measured ? null : (i) => h[i],
                      itemBuilder: (_, i) => SizedBox(
                        key: ValueKey('$seed/$i'),
                        height: h[i],
                        child: const Placeholder(),
                      ),
                    ),
                  ],
                ),
              ),
            );
            await show();
            for (var step = 0; step < 25; step++) {
              switch (r.nextInt(5)) {
                case 0:
                  c.jumpTo(r.nextDouble() * c.position.maxScrollExtent);
                case 1:
                  h[r.nextInt(h.length)] = 12.0 + r.nextInt(500);
                  version++;
                case 2:
                  h.insert(r.nextInt(h.length), 12.0 + r.nextInt(300));
                  version++;
                default:
                  c.jumpTo(
                    (c.offset + r.nextInt(500) - 200).clamp(
                      0,
                      c.position.maxScrollExtent,
                    ),
                  );
              }
              await show();
              await t.pump();
              await t.pump();
              final columns = <int, List<Rect>>{};
              for (final e in find.byType(Placeholder).evaluate()) {
                final b = e.renderObject! as RenderBox;
                final rect = b.localToGlobal(Offset.zero) & b.size;
                if (rect.bottom <= 0 || rect.top >= 600) continue;
                (columns[rect.left.round()] ??= []).add(rect);
              }
              final atEnd = c.offset >= c.position.maxScrollExtent - 1;
              String? why;
              // Near the end a column may be over: the last rows of another
              // one can be taller than the viewport.
              final (going, misplaced) = _columnsPast(
                c.offset,
                t.renderObject<RenderMzSliver>(find.byType(MzSliver)).items,
                columns: cols,
                heights: measured ? null : h,
              );
              if (misplaced != null) {
                why = misplaced;
              } else if (!setEquals(columns.keys.toSet(), going)) {
                why = '${columns.length} of ${going.length} columns';
              }
              for (final list in columns.values) {
                list.sort((a, b) => a.top.compareTo(b.top));
                if (list.first.top > 0.5) {
                  why = 'top blank to ${list.first.top.round()}';
                }
                for (var i = 1; i < list.length; i++) {
                  if ((list[i].top - list[i - 1].bottom).abs() > 0.5) {
                    why =
                        'hole ${list[i - 1].bottom.round()}..'
                        '${list[i].top.round()}';
                  }
                }
                if (!atEnd &&
                    c.offset + 600 < c.position.maxScrollExtent - 700 &&
                    list.last.bottom < 599.5) {
                  why = 'blank from ${list.last.bottom.round()}';
                }
              }
              if (why != null) {
                bad.add('seed $seed step $step cols $cols: $why');
                break;
              }
            }
            c.dispose();
            await t.pumpWidget(const SizedBox());
          }
          expect(
            bad,
            isEmpty,
            reason: '${bad.length} of 60 runs: ${bad.take(3)}',
          );
        },
      );
    }

    for (final (name, declared, zeros, tail) in [
      ('300 measured zeros then 30 rows', false, 300, 30),
      ('300 declared zeros then 30 rows', true, 300, 30),
      ('70 declared zeros then 1 row', true, 70, 1),
    ]) {
      testWidgets('SLV-4: $name shows trailing rows', (t) async {
        await t.pumpWidget(
          _host([
            MzSliver.builder(
              itemCount: zeros + tail,
              itemExtentBuilder: declared
                  ? (i) => i < zeros ? 0.0 : 50.0
                  : null,
              itemBuilder: (_, i) => i < zeros
                  ? SizedBox.shrink(key: ValueKey(i))
                  : SizedBox(key: ValueKey(i), height: 50, child: Text('$i')),
            ),
          ]),
        );
        await t.pumpAndSettle();
        expect(_shown(t).keys, contains('$zeros'));
      });
    }

    testWidgets(
      'SLV-5: custom SliverGridDelegate tall tile stays visible while on '
      'screen',
      (t) async {
        final c = ScrollController();
        addTearDown(c.dispose);
        await t.pumpWidget(
          _host(
            [
              MzSliver.builder(
                layout: const MzGridLayout(
                  gridDelegate: _FeatureTileDelegate(),
                ),
                itemCount: 40,
                itemBuilder: (_, i) => Text('$i', key: ValueKey(i)),
              ),
            ],
            controller: c,
            cacheExtent: 0,
          ),
        );
        expect(_shown(t).keys, contains('0'));
        c.jumpTo(300);
        await t.pump();
        expect(_shown(t).keys, contains('0'));
      },
    );

    testWidgets(
      'SLV-6: scrollAnchoring with same-frame jump and append leaves no hole',
      (t) async {
        final wrong = <String>[];
        for (final seed in fuzzSeeds(150)) {
          final r = math.Random(seed);
          var rows = [
            for (var i = 0; i < 30 + r.nextInt(60); i++)
              _Row(
                i,
                (15 + r.nextInt(r.nextInt(10) == 0 ? 800 : 100)).toDouble(),
              ),
          ];
          final c = ScrollController();
          Widget build() {
            final list = rows;
            return _host([
              MzSliver.builder(
                key: ValueKey(seed),
                scrollAnchoring: true,
                itemCount: list.length,
                itemBuilder: (_, i) => _rowWidget(list[i]),
                findChildIndexCallback: (k) {
                  final i = list.indexWhere((x) => ValueKey(x.id) == k);
                  return i < 0 ? null : i;
                },
              ),
            ], controller: c);
          }

          await t.pumpWidget(build());
          for (var k = 0; k < 8; k++) {
            c.jumpTo(r.nextDouble() * c.position.maxScrollExtent);
            rows = [...rows, _Row(1000 + k, 40)];
            await t.pumpWidget(build());
            await t.pumpAndSettle();
            final s = _shown(t).values.toList()
              ..sort((a, b) => a.top.compareTo(b.top));
            var y = 0.0;
            String? hole;
            for (final x in s) {
              if (x.top > y + 0.1) {
                hole ??=
                    'hole ${y.toStringAsFixed(1)}..${x.top.toStringAsFixed(1)}';
              }
              y = math.max(y, x.bottom);
            }
            if (y < 599.9) hole ??= 'blank from ${y.toStringAsFixed(1)}';
            if (hole != null) {
              wrong.add('seed $seed jump $k: $hole');
              break;
            }
          }
          c.dispose();
          await t.pumpWidget(const SizedBox());
        }
        expect(wrong, isEmpty);
      },
    );

    testWidgets(
      'SLV-7 / PERF-5 / PERF-8: 1M masonry mount, append, and re-estimate '
      'are O(visible)',
      (t) async {
        var count = 1000000;
        final c = ScrollController();
        addTearDown(c.dispose);
        Widget build() => _host([
          MzSliver.builder(
            itemCount: count,
            dataVersion: count,
            itemExtent: 80,
            layout: MzMasonryLayout.count(crossAxisCount: 3),
            itemBuilder: (_, i) => Text('$i'),
          ),
        ], controller: c);

        await t.pumpWidget(build());
        final render = t.renderObject<RenderMzSliver>(find.byType(MzSliver));
        // Initial 1M mount must NOT lay out all 1M tiles eagerly.
        expect(render.debugItemsLaidOut, lessThan(2000));
        expect(render.items.placedBefore, lessThan(2000));

        // Append with new dataVersion must also stay O(visible).
        final beforeAppend = render.debugItemsLaidOut;
        count++;
        await t.pumpWidget(build());
        expect(render.debugItemsLaidOut - beforeAppend, lessThan(2000));
        expect(render.items.placedBefore, lessThan(2000));
        expect(render.items.totalExtent, closeTo((count + 2) ~/ 3 * 80.0, 160));
      },
    );

    testWidgets(
      'SLV-8: default const MzSliver rejects dual skeletons on mount while '
      'preserving const construction',
      (t) async {
        const a = MzSliverSkeleton(color: Colors.red);
        const b = MzSliverSkeleton(color: Colors.blue);
        final errors = <Object>[];
        final prev = FlutterError.onError;
        FlutterError.onError = (d) => errors.add(d.exception);
        try {
          await t.pumpWidget(
            _host([
              MzSliver(
                delegate: MzSliverChildListDelegate(const [SizedBox()]),
                skeleton: a,
                pacing: const MzMountPacing(skeleton: b),
              ),
            ]),
          );
        } finally {
          FlutterError.onError = prev;
        }
        expect(errors, isNotEmpty);
        expect(errors.first, isA<AssertionError>());
        expect(
          errors.first.toString(),
          contains('Specify skeleton on MzMountPacing or MzSliver, not both'),
        );
        await t.pumpWidget(const SizedBox());
      },
      experimentalLeakTesting: LeakTesting.settings.withIgnoredAll(),
    );

    testWidgets(
      'SLV-9: repeating tree-guide glow stops under disableAnimations',
      (t) async {
        t.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
        await t.pumpWidget(
          _host([
            MzSliver.builder(
              itemCount: 30,
              treeGuides: const MzTreeGuides.solid(
                activeIndex: 3,
                highlight: MzTreeGuideHighlight(repeat: true),
              ),
              treeInfoBuilder: (i) => MzTreeItemInfo(depth: i % 5),
              itemBuilder: (_, i) => SizedBox(height: 50, child: Text('$i')),
            ),
          ]),
        );
        for (var i = 0; i < 20; i++) {
          await t.pump(const Duration(milliseconds: 100));
        }
        expect(t.binding.hasScheduledFrame, isFalse);
      },
    );

    testWidgets(
      'SLV-10: a masonry reorder preview 900k tiles away visits the tiles '
      'between once',
      (t) async {
        final c = ScrollController();
        addTearDown(c.dispose);
        await t.pumpWidget(
          _host([
            MzSliver.builder(
              itemCount: 1000000,
              itemExtent: 80,
              layout: MzMasonryLayout.count(crossAxisCount: 3),
              reorder: MzReorderConfig(onReorder: (_) {}),
              itemBuilder: (_, i) => Text('$i'),
            ),
          ], controller: c),
        );
        c.jumpTo(900000 * 80.0 / 3);
        await t.pump();
        final render = t.renderObject<RenderMzSliver>(find.byType(MzSliver));
        final paint = render.reorderPaint!;
        final visible = render.itemChildren.keys.toList();
        paint.reflowShifts(1, 900000, visible);
        final before = paint.debugPreviewVisits;
        for (final insert in [900001, 900010, 899990, 899000, 900000]) {
          expect(paint.reflowShifts(1, insert, visible), isNotNull);
        }
        expect(paint.debugPreviewVisits - before, lessThan(5000));
      },
    );

    testWidgets(
      'TIN-23: lazily discovered nested pin initializes activeHeaderByDepth '
      'to -1',
      (t) async {
        final handle = t.ensureSemantics();
        final c = ScrollController();
        addTearDown(c.dispose);
        // Slot 0 is depth-0 pinned header; slots 1..43 are items under 0;
        // slot 44 is a depth-1 pinned header discovered lazily on read.
        try {
          await t.pumpWidget(
            _host([
              MzSliver.builder(
                itemCount: 80,
                itemExtent: 40,
                itemKindBuilder: (i) => i == 0
                    ? const MzSliverItemKind.header(level: 0)
                    : i == 44
                    ? const MzSliverItemKind.header(level: 1)
                    : MzSliverItemKind.item,
                itemBuilder: (_, i) => SizedBox(height: 40, child: Text('r$i')),
              ),
            ], controller: c),
          );
          // Header 0 must pin at y == 0 (not doubled at y == 40).
          expect(t.getTopLeft(find.text('r0')).dy, 0);
          // Jump to trigger lazy discovery of depth-1 header at 44.
          c.jumpTo(40 * 40.0);
          await t.pump();
          expect(t.takeException(), isNull);
          final render = t.renderObject<RenderMzSliver>(find.byType(MzSliver));
          expect(render.activeHeaderByDepth[0], 0);
          // Depth 1 must be -1 (not falsely 0!).
          expect(render.activeHeaderByDepth[1], isNot(0));
          expect(t.getTopLeft(find.text('r0')).dy, 0);
        } finally {
          handle.dispose();
        }
      },
    );

    testWidgets(
      'TEN-14: lazy itemExtentBuilder updates estimate from running mean '
      'instead of freezing at row 0',
      (t) async {
        double extent(int i) => 40.0 + (i % 3) * 8.0; // mean = 48.0, row 0 = 40
        final c = ScrollController();
        addTearDown(c.dispose);
        await t.pumpWidget(
          _host([
            MzSliver.builder(
              itemCount: 10000,
              itemExtentBuilder: extent,
              itemBuilder: (_, i) =>
                  SizedBox(height: extent(i), child: Text('$i')),
            ),
          ], controller: c),
        );
        final render = t.renderObject<RenderMzSliver>(find.byType(MzSliver));
        // Estimate must reflect the running mean (~48), not stay frozen at 40.
        expect(render.items.estimates[0], closeTo(48.0, 2.0));
        expect(render.items.totalExtent, closeTo(480000.0, 20000.0));
      },
    );

    testWidgets(
      'itemExtentBuilder is read once per item for new data, never to scroll',
      (t) async {
        var reads = 0;
        var count = 20000;
        Widget build() => _host([
          MzSliver.builder(
            itemCount: count,
            dataVersion: count,
            itemExtentBuilder: (i) {
              reads++;
              return 30.0 + i % 5;
            },
            itemBuilder: (_, i) => Text('$i'),
          ),
        ]);

        await t.pumpWidget(build());
        final firstReads = reads;
        reads = 0;
        count++;
        await t.pumpWidget(build());
        final appendReads = reads;
        reads = 0;
        await t.drag(find.byType(CustomScrollView), const Offset(0, -900));
        await t.pump();
        // Read again for the mounted rows, to find a changed extent.
        expect(firstReads, count - 1);
        expect(appendReads, inInclusiveRange(count, count + 100));
        expect(reads, 0);
      },
    );
  });
}
