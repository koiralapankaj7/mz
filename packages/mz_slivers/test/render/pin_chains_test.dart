import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/rendering.dart' as rendering show ScrollCacheExtent;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/data/mz_sliver_index.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';

import '../support/fuzz_seeds.dart';
import '../support/test_pinned_section_list_view.dart';
import '../support/test_rows.dart';
import '../support/test_widgets.dart';

void main() {
  group('footer without header', _footerWithoutHeaderTests);
  group('active chain', _activeChainTests);
  group('pinning', _pinningTests);
  group('item span', _itemSpanTests);
  group('coming into view', _enteringTests);
  group('footer pinning', _footerPinningTests);
  group('pin changes', _pinChangesTests);
  group('many lists', _manyListsTests);
  group('pin chain edge coverage', _pinChainEdgeCoverageTests);
}

void _itemSpanTests() {
  testWidgets('tells where each item is, pinned or scrolled', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            height: 200,
            child: CustomScrollView(
              controller: controller,
              slivers: [
                MzSliver.builder(
                  itemCount: 40,
                  itemKindBuilder: (i) => switch (i % 10) {
                    0 => const MzSliverItemKind.header(level: 0),
                    9 => const MzSliverItemKind.footer(level: 0),
                    _ => MzSliverItemKind.item,
                  },
                  itemExtentBuilder: (_) => 30,
                  itemBuilder: (_, i) => SizedBox(key: ValueKey(i)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final list = tester.state<MzSliverState>(find.byType(MzSliver));
    for (final offset in [0.0, 45.0, 250.0, 700.0]) {
      controller.jumpTo(offset);
      await tester.pump();
      for (var i = 0; i < 40; i++) {
        final row = find.byKey(ValueKey(i));
        if (row.evaluate().isEmpty) continue;
        final at = tester.getRect(row);
        expect(list.itemSpan(i), (start: at.top, end: at.bottom), reason: '$i');
      }
      expect(
        list.itemSpan(offset > 300 ? 1 : 39)?.start,
        (offset > 300 ? 30 : 39 * 30) - offset,
        reason: 'an item outside the part that shows',
      );
    }
    expect(list.itemSpan(-1), isNull);
    expect(list.itemSpan(40), isNull);
  });
}

void _pinChainEdgeCoverageTests() {
  testWidgets('non-monotonic nested header walks back to root header', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    // Header 0 (depth 0), header 1 (depth 0, closes 0 before item 2),
    // header 2 (depth 1, explicitly parented to 0 via sectionOf) -> forces
    // _seedLeadingChain(2) to see boundary 1 < 2 and walk back to root 0.
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 300,
          height: 200,
          child: CustomScrollView(
            controller: controller,
            slivers: [
              MzSliver(
                delegate: MzSliverChildBuilderDelegate(
                  childCount: 30,
                  itemKindBuilder: (i) => switch (i) {
                    0 || 1 => const MzSliverItemKind.header(level: 0),
                    2 => const MzSliverItemKind.header(level: 1),
                    _ => MzSliverItemKind.item,
                  },
                  itemExtentBuilder: (_) => 40,
                  builder: (_, i) => SizedBox(height: 40, child: Text('m$i')),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    controller.jumpTo(160);
    await tester.pump();
    final render = tester.renderObject<RenderMzSliver>(find.byType(MzSliver));
    expect(render.pinnedHeaders, isNotEmpty);
  });

  testWidgets(
    'placePins drops colliding footer when recovered header grows on measure',
    (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      // Viewport 250px, cacheExtent: 0. Items 0..9 estimate 100px each (actual
      // 30px!), header 10 estimates 40px (actual 180px!), footer 29 is 90px.
      // At scroll=320:
      //  - Phase 1: header 10 is estimated at 1000 (> 320, NOT active).
      //  - Phase 2: items 0..9 measure 30px -> header 10 shifts up to 300!
      //  - Line 2569 re-runs computeActiveChains: header 10 (still unmeasured,
      //    estimate 40) AND footer 29 (40 + 90 < 250) BOTH active!
      //  - Phase 4 _recoverActivePins builds & measures header 10 at 180px!
      //  - Phase 5 placePins sees that 180 + 90 > 250.
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              height: 250,
              child: CustomScrollView(
                controller: controller,
                scrollCacheExtent: const rendering.ScrollCacheExtent.pixels(0),
                slivers: [
                  MzSliver(
                    layout: const MzListLayout(
                      estimatedItemExtent: 100,
                      estimatedHeaderExtent: 40,
                    ),
                    delegate: MzSliverChildBuilderDelegate(
                      childCount: 30,
                      itemKindBuilder: (i) => switch (i) {
                        10 => const MzSliverItemKind.header(level: 0),
                        29 => const MzSliverItemKind.footer(level: 0),
                        _ => MzSliverItemKind.item,
                      },
                      itemExtentBuilder: (i) => i == 29 ? 90 : null,
                      builder: (_, i) => SizedBox(
                        height: i == 10
                            ? 180
                            : (i == 29 ? 90 : (i < 10 ? 30 : 40)),
                        child: Text('p$i'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      controller.jumpTo(320);
      await tester.pump();
      await tester.pump();
      final render = tester.renderObject<RenderMzSliver>(find.byType(MzSliver));
      expect(render.pinnedHeaders, [10]);
      expect(render.pinnedFooters, isEmpty);
    },
  );

  testWidgets('a header that measures too tall to pin gives way at once', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            height: 250,
            child: CustomScrollView(
              controller: controller,
              scrollCacheExtent: const rendering.ScrollCacheExtent.pixels(0),
              slivers: [
                MzSliver.builder(
                  itemCount: 30,
                  layout: const MzListLayout(
                    estimatedItemExtent: 100,
                    estimatedHeaderExtent: 40,
                  ),
                  itemKindBuilder: (i) =>
                      i == 10 ? const .header(level: 0) : MzSliverItemKind.item,
                  itemBuilder: (_, i) => SizedBox(
                    height: i == 10 ? 250 : (i < 10 ? 30 : 40),
                    child: Text('$i'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    controller.jumpTo(320);
    await tester.pump();
    final render = tester.renderObject<RenderMzSliver>(find.byType(MzSliver));
    expect(render.itemChildren.keys, contains(10));
    expect(render.pinnedHeaders, isEmpty);
    final offset = controller.offset;
    for (final at in [offset, offset + 400, offset]) {
      controller.jumpTo(at);
      await tester.pump();
      expect(render.pinnedHeaders, isEmpty, reason: '$at');
    }
  });

  testWidgets('consecutive pinned footers extend section pinEnd past all', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 300,
          height: 240,
          child: CustomScrollView(
            controller: controller,
            slivers: [
              MzSliver(
                delegate: MzSliverChildBuilderDelegate(
                  childCount: 20,
                  itemKindBuilder: (i) => switch (i) {
                    0 => const MzSliverItemKind.header(level: 0),
                    1 => const MzSliverItemKind.header(level: 1),
                    10 => const MzSliverItemKind.footer(level: 1),
                    11 => const MzSliverItemKind.footer(level: 0),
                    _ => MzSliverItemKind.item,
                  },
                  itemExtentBuilder: (_) => 40,
                  builder: (_, i) => SizedBox(height: 40, child: Text('c$i')),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final render = tester.renderObject<RenderMzSliver>(find.byType(MzSliver));
    expect(render.pinEndOf(1), greaterThanOrEqualTo(11));
    controller.jumpTo(120);
    await tester.pump();
    expect(render.pinnedHeaders, isNotEmpty);
  });
}

// ---- footer without header ----

void _footerWithoutHeaderTests() {
  testWidgets('a footer outside any section pins at the bottom', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    const count = 41;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 200,
            height: 300,
            child: CustomScrollView(
              controller: controller,
              slivers: [
                MzSliver(
                  delegate: testIndexed(
                    itemCount: count,
                    idAt: (i) => i == count - 1 ? 'footer' : 'item $i',
                    kindAt: (i) =>
                        i == count - 1 ? TestRowKind.footer : TestRowKind.item,
                    extentAt: (i) => 30,
                    itemBuilder: (_, i) => SizedBox(
                      height: 30,
                      child: Text(i == count - 1 ? 'footer' : 'item $i'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(tester.getTopLeft(find.text('footer')).dy, 270);
    controller.jumpTo(400);
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(tester.getTopLeft(find.text('footer')).dy, 270);
  });
}

// ---- active chain ----

typedef _Item = ({String id, TestRowKind kind, String? parent, double h});

/// Random three-level sections with headers and footers of varied heights.
List<_Item> _randomItems(math.Random random) {
  final items = <_Item>[];
  var next = 0;
  void section(String? parent, int depth) {
    final id = 's${next++}';
    items.add((
      id: id,
      kind: TestRowKind.header,
      parent: parent,
      h: 20.0 + random.nextInt(4) * 10,
    ));
    for (var i = random.nextInt(6); i > 0; i--) {
      items.add((id: 'i${next++}', kind: TestRowKind.item, parent: id, h: 30));
    }
    if (depth < 2) {
      for (var i = random.nextInt(3); i > 0; i--) {
        section(id, depth + 1);
      }
    }
    if (random.nextBool()) {
      items.add((
        id: '$id-f',
        kind: TestRowKind.footer,
        parent: id,
        h: 15.0 + random.nextInt(3) * 10,
      ));
    }
  }

  for (var i = 0; i < 120; i++) {
    section(null, 0);
  }
  return items;
}

/// A full walk over every header and footer.
(List<int>, List<int>) _reference(
  MzSliverIndex index,
  RenderMzSliver renderer,
  double scroll,
  double viewport,
) {
  double offset(int i) => renderer.debugItemLayout(i).$1;
  double height(int i) => renderer.debugItemLayout(i).$2;
  final maxDepth = index.maxPinDepth;
  final leading = List.filled(maxDepth + 1, -1);
  final trailing = List.filled(maxDepth + 1, -1);
  for (final i in index.headerIndices) {
    final depth = index.depthAt(i);
    // A nested header pins only below its own parent.
    if (depth > 0 && leading[depth - 1] != index.pinParentAt(i)) continue;
    var stackedTop = 0.0;
    for (var d = 0; d < depth; d++) {
      if (leading[d] >= 0) stackedTop += height(leading[d]);
    }
    if (offset(i) <= scroll + stackedTop) {
      for (var d = depth; d <= maxDepth; d++) {
        leading[d] = -1;
      }
      leading[depth] = i;
    }
  }
  var stackedTop = 0.0;
  var coveredBottom = 0.0;
  for (var d = 0; d <= maxDepth; d++) {
    final header = leading[d];
    if (header < 0) continue;
    final nextBoundary = index.nextHeaderBoundaryOf(header);
    final end = renderer.sectionEnd(index, header);
    final closedEarly = end < index.itemCount && end != nextBoundary;
    if (closedEarly && offset(end) - scroll <= coveredBottom) {
      for (var e = d; e <= maxDepth; e++) {
        leading[e] = -1;
      }
      break;
    }
    final double pushY;
    if (renderer.isOwnFooter(header, end - 1)) {
      pushY = offset(end - 1);
    } else {
      final b = nextBoundary >= 0 && nextBoundary < end ? nextBoundary : end;
      pushY = b < index.itemCount ? offset(b) : double.infinity;
    }
    final h = height(header);
    final bottom = pushY.isFinite
        ? math.min(stackedTop + h, pushY - scroll)
        : stackedTop + h;
    coveredBottom = math.max(coveredBottom, bottom);
    stackedTop += h;
  }
  // Each active footer takes the room it covers at the bottom: all of its
  // height when pinned there, less while its own header holds it lower.
  final room = List<double>.filled(maxDepth + 1, 0);
  for (final depth in index.sortedFooterDepths) {
    var stackedBottom = 0.0;
    for (var d = 0; d < depth; d++) {
      if (trailing[d] >= 0) stackedBottom += room[d];
    }
    final visibleBottom = scroll + viewport - stackedBottom;
    var candidate = -1;
    for (final f in index.footersByDepth![depth]!) {
      if (offset(index.anchorOfFooter![f]!) < visibleBottom) candidate = f;
    }
    if (candidate >= 0 &&
        offset(candidate) >= visibleBottom - height(candidate)) {
      trailing[depth] = candidate;
      final anchor = index.anchorOfFooter![candidate]!;
      final top = math.max(
        visibleBottom - height(candidate),
        offset(anchor) + height(anchor),
      );
      room[depth] = (visibleBottom - top).clamp(0.0, height(candidate));
    }
  }
  return (leading, trailing);
}

void _activeChainTests() {
  for (final seed in fuzzSeeds(3, first: 1)) {
    testWidgets('active chains match the full walk (seed $seed)', (
      tester,
    ) async {
      final random = math.Random(seed);
      final items = _randomItems(random);
      final data = testIndexed(
        itemCount: items.length,
        idAt: (i) => items[i].id,
        kindAt: (i) => items[i].kind,
        sectionIdAt: (i) => items[i].parent,
        extentAt: (i) => items[i].h,
        itemBuilder: (_, i) =>
            SizedBox(height: items[i].h, child: Text(items[i].id)),
      );
      final index = MzSliverIndex.of(data);
      final controller = ScrollController();
      addTearDown(controller.dispose);
      final key = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              height: 500,
              child: CustomScrollView(
                controller: controller,
                slivers: [
                  MzSliver(
                    key: key,
                    delegate: testIndexed(
                      itemCount: items.length,
                      idAt: (i) => items[i].id,
                      kindAt: (i) => items[i].kind,
                      sectionIdAt: (i) => items[i].parent,
                      extentAt: (i) => items[i].h,
                      itemBuilder: (_, i) => SizedBox(
                        height: items[i].h,
                        child: Text(items[i].id),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      final renderer = tester.renderObject<RenderMzSliver>(find.byKey(key));
      final max = controller.position.maxScrollExtent;
      for (var step = 0; step < 300; step++) {
        final scroll = step.isEven
            ? random.nextDouble() * max
            : (step * 37.0) % max;
        controller.jumpTo(scroll);
        await tester.pump();
        final actual = renderer.debugActiveChains;
        final expected = _reference(index, renderer, scroll, 500);
        expect(actual.$1, expected.$1, reason: 'headers at $scroll');
        expect(actual.$2, expected.$2, reason: 'footers at $scroll');
      }
    });
  }

  group('a chain that leaves no room for rows gives way', () {
    // Two sections of 20 rows (40 tall) under a 60 tall outer header and a
    // 50 tall inner one: 110 together.
    final items = <_Item>[
      (id: 'top', kind: TestRowKind.header, parent: null, h: 60),
      for (final s in ['a', 'b']) ...[
        (id: s, kind: TestRowKind.header, parent: 'top', h: 50),
        for (var i = 0; i < 20; i++)
          (id: '$s$i', kind: TestRowKind.item, parent: s, h: 40),
      ],
    ];
    int itemOf(String id) => items.indexWhere((s) => s.id == id);

    Future<(RenderMzSliver, ScrollController)> pump(
      WidgetTester tester,
      double height, {
      (GlobalKey, ScrollController)? of,
    }) async {
      final (key, controller) = of ?? (GlobalKey(), ScrollController());
      if (of == null) addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              height: height,
              child: CustomScrollView(
                controller: controller,
                slivers: [
                  MzSliver(
                    key: key,
                    delegate: testIndexed(
                      itemCount: items.length,
                      idAt: (i) => items[i].id,
                      kindAt: (i) => items[i].kind,
                      sectionIdAt: (i) => items[i].parent,
                      extentAt: (i) => items[i].h,
                      itemBuilder: (_, i) => SizedBox(
                        height: items[i].h,
                        child: Text(items[i].id),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      return (tester.renderObject<RenderMzSliver>(find.byKey(key)), controller);
    }

    testWidgets('a viewport with one pixel below the chain pins it all', (
      tester,
    ) async {
      final (renderer, controller) = await pump(tester, 111);
      controller.jumpTo(400);
      await tester.pump();
      expect(renderer.debugActiveChains.$1, [itemOf('top'), itemOf('a')]);
      expect(tester.getTopLeft(find.text('a')).dy, 60);
    });

    testWidgets('one the chain fills: the inner header scrolls with its rows', (
      tester,
    ) async {
      final (renderer, controller) = await pump(tester, 110);
      controller.jumpTo(400);
      await tester.pump();
      expect(renderer.debugActiveChains.$1, [itemOf('top'), -1]);
      expect(tester.getTopLeft(find.text('top')).dy, 0);
      expect(find.text('a'), findsNothing);
      // Rows show below the outer header.
      expect(tester.getTopLeft(find.text('a9')).dy, 60 + 50 + 9 * 40 - 400);

      // A reveal and showOnScreen place a row under the header that pins.
      unawaited(
        MzSliver.of(tester.element(find.text('top')))
            .revealIndex(itemOf('b5'), alignment: 0),
      );
      await tester.pump();
      expect(tester.getTopLeft(find.text('b5')).dy, 60);
      controller.jumpTo(0);
      await tester.pump();
      tester.renderObject(find.text('a2')).showOnScreen();
      await tester.pump();
      expect(tester.getTopLeft(find.text('a2')).dy, 70);
      expect(tester.getBottomLeft(find.text('a2')).dy, 110);
    });

    for (final height in [45.0, 60.0]) {
      testWidgets('one of $height px, which any header fills, pins none', (
        tester,
      ) async {
        final (renderer, controller) = await pump(tester, height);
        controller.jumpTo(400);
        await tester.pump();
        expect(renderer.debugActiveChains.$1, [-1, -1]);
        expect(find.text('top'), findsNothing);
      });
    }

    testWidgets('a resize forth and back and a rebuild pin the same', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      final list = (GlobalKey(), controller);
      final chains = <double, List<int>>{};
      for (final height in [111.0, 110.0, 61.0, 60.0, 61.0, 110.0, 111.0]) {
        final (renderer, _) = await pump(tester, height, of: list);
        for (final offset in [400.0, 90.0, 400.0]) {
          controller.jumpTo(offset);
          await tester.pump();
        }
        final chain = [...renderer.debugActiveChains.$1];
        expect(chains.putIfAbsent(height, () => chain), chain);
        await pump(tester, height, of: list);
        expect(renderer.debugActiveChains.$1, chain, reason: '$height');
      }
      expect(chains, {
        111.0: [itemOf('top'), itemOf('a')],
        110.0: [itemOf('top'), -1],
        61.0: [itemOf('top'), -1],
        60.0: [-1, -1],
      });
    });

    for (final (scale, pinned) in [(1.0, true), (2.9, true), (3.0, false)]) {
      testWidgets('text scale $scale ${pinned ? 'pins' : 'releases'} a header '
          'that measures', (tester) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        final key = GlobalKey();
        await tester.pumpWidget(
          MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 300,
                  height: 120,
                  child: CustomScrollView(
                    controller: controller,
                    slivers: [
                      MzSliver.builder(
                        key: key,
                        itemCount: 50,
                        itemKindBuilder: (i) => i == 0
                            ? const .header(level: 0)
                            : MzSliverItemKind.item,
                        itemBuilder: (_, i) => Text(
                          '$i',
                          style: const TextStyle(fontSize: 40, height: 1),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        final renderer = tester.renderObject<RenderMzSliver>(find.byKey(key));
        for (final offset in [500.0, 700.0, 500.0]) {
          controller.jumpTo(offset);
          await tester.pump();
          expect(renderer.pinnedHeaders, pinned ? [0] : isEmpty);
        }
      });
    }

    for (final (height, headers, footers) in [
      (91.0, [0], [21]),
      (90.0, [0], <int>[]),
      (41.0, [0], <int>[]),
      (40.0, <int>[], <int>[]),
    ]) {
      testWidgets('a header of 40 and a footer of 50 in $height px', (
        tester,
      ) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        final key = GlobalKey();
        Widget host() => Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              height: height,
              child: CustomScrollView(
                controller: controller,
                slivers: [
                  MzSliver.builder(
                    key: key,
                    itemCount: 22,
                    itemKindBuilder: (i) => switch (i) {
                      0 => const .header(level: 0),
                      21 => const .footer(level: 0),
                      _ => MzSliverItemKind.item,
                    },
                    itemBuilder: (_, i) => SizedBox(
                      height: switch (i) {
                        0 => 40,
                        21 => 50,
                        _ => 30,
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpWidget(host());
        final renderer = tester.renderObject<RenderMzSliver>(find.byKey(key));
        for (final offset in [200.0, 300.0, 200.0]) {
          controller.jumpTo(offset);
          await tester.pump();
          expect(renderer.pinnedHeaders, headers, reason: '$offset');
          expect(renderer.pinnedFooters, footers, reason: '$offset');
          await tester.pumpWidget(host());
          expect(renderer.pinnedHeaders, headers, reason: 'rebuilt $offset');
          expect(renderer.pinnedFooters, footers, reason: 'rebuilt $offset');
        }
      });
    }

    // Under a bar of 56 that pins, 120 tall at rest with [expanded].
    for (final expanded in [false, true]) {
      testWidgets('beside a pinned bar ${expanded ? 'that shrinks ' : ''}the '
          'same rows pin at rest and scrolled, and a reveal shows its row', (
        tester,
      ) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        final key = GlobalKey<MzSliverState>();
        Widget host(double height) => Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              height: height,
              child: CustomScrollView(
                controller: controller,
                slivers: [
                  SliverPersistentHeader(
                    pinned: true,
                    delegate: _Bar(expanded ? 120 : 56),
                  ),
                  MzSliver.builder(
                    key: key,
                    itemCount: 60,
                    itemKindBuilder: (i) => switch (i) {
                      < 2 => .header(level: i),
                      59 => const .footer(level: 0),
                      _ => MzSliverItemKind.item,
                    },
                    itemExtentBuilder: (i) => i == 59 ? 30 : 48,
                    itemBuilder: (_, i) => Text('$i'),
                  ),
                ],
              ),
            ),
          ),
        );
        for (var height = 60.0; height <= 260; height++) {
          await tester.pumpWidget(host(height));
          final renderer =
              key.currentContext!.findRenderObject()! as RenderMzSliver;
          final span = height - 56;
          final headers = [if (span > 48) 0, if (span > 96) 1];
          final footers = [if (span > headers.length * 48 + 30) 59];
          for (var offset = 0.0; offset <= 240; offset += 16) {
            controller.jumpTo(offset);
            await tester.pump();
            final reason = '$height px at $offset';
            if (!renderer.geometry!.visible) continue;
            expect(renderer.pinnedHeaders, headers, reason: reason);
            expect(renderer.pinnedFooters, footers, reason: reason);
          }
          for (final from in [0.0, 1000.0]) {
            controller.jumpTo(from);
            await tester.pump();
            unawaited(key.currentState!.revealIndex(2));
            await tester.pump();
            await tester.pump();
            final row = tester.getRect(find.text('2'));
            final top = 56.0 + headers.length * 48;
            final bottom = height - footers.length * 30;
            final shown = math.min(row.bottom, bottom) - math.max(row.top, top);
            expect(
              shown,
              moreOrLessEquals(math.min(48, bottom - top)),
              reason: '$height px from $from',
            );
          }
        }
      });
    }

    for (final (first, declared) in [
      (573.0, true),
      (573.0, false),
      (2000.0, true),
      (2000.0, false),
    ]) {
      testWidgets('a first row of $first px '
          '(${declared ? 'declared' : 'measured'}) changes nothing', (
        tester,
      ) async {
        final extents = [24.0, 18.0, first, for (var i = 0; i < 40; i++) 50.0];
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: CustomScrollView(
              controller: controller,
              slivers: [
                MzSliver.builder(
                  itemCount: extents.length,
                  itemKindBuilder: (i) =>
                      i < 2 ? .header(level: i) : MzSliverItemKind.item,
                  itemExtentBuilder: declared ? (i) => extents[i] : null,
                  itemBuilder: (_, i) =>
                      SizedBox(height: extents[i], child: Text('$i')),
                ),
              ],
            ),
          ),
        );
        for (var offset = 0.0; offset <= first + 200; offset += 50) {
          controller.jumpTo(offset);
          await tester.pump();
          expect(tester.getTopLeft(find.text('0')).dy, 0, reason: '$offset');
          expect(tester.getTopLeft(find.text('1')).dy, 24, reason: '$offset');
        }
      });
    }
  });
}

void _enteringTests() {
  final taps = <int>[];
  Widget view({
    required ScrollController controller,
    required double height,
    required List<Widget> before,
    required List<MzSliverItemKind> kinds,
    required double Function(int index) extentOf,
  }) => Directionality(
    textDirection: TextDirection.ltr,
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 300,
        height: height,
        child: CustomScrollView(
          controller: controller,
          slivers: [
            ...before,
            MzSliver.builder(
              itemCount: kinds.length,
              itemKindBuilder: (i) => kinds[i],
              itemExtentBuilder: extentOf,
              itemBuilder: (_, i) => GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => taps.add(i),
                child: SizedBox.expand(key: ValueKey(i)),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  // What stands before the list, and how much of it shows at an offset.
  final fronts = <String, (List<Widget>, double Function(double offset))>{
    'a box': (
      const [SliverToBoxAdapter(child: SizedBox(height: 300))],
      (offset) => math.max(0, 300 - offset),
    ),
    'a bar that shrinks': (
      [const SliverPersistentHeader(pinned: true, delegate: _Bar(300))],
      (offset) => math.max(56, 300 - offset),
    ),
  };
  for (final MapEntry(key: name, value: (before, shownOf)) in fronts.entries) {
    testWidgets('a pinned footer stays below the pinned headers while the list '
        'comes into view under $name', (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        view(
          controller: controller,
          height: 420,
          before: before,
          kinds: [
            const .header(level: 0),
            const .header(level: 1),
            for (var i = 0; i < 40; i++) MzSliverItemKind.item,
            const .footer(level: 0),
          ],
          extentOf: (_) => 48,
        ),
      );
      final list = tester.state<MzSliverState>(find.byType(MzSliver));
      final renderer = tester.renderObject<RenderMzSliver>(
        find.byType(MzSliver),
      );
      for (var offset = 0.0; offset <= 320; offset++) {
        controller.jumpTo(offset);
        await tester.pump();
        final front = shownOf(offset);
        final footer = tester.getRect(find.byKey(const ValueKey(42)));
        final headersEnd = front + 96;
        expect(footer.top, math.max(headersEnd, 372), reason: '$offset');
        final start = 420 - renderer.constraints.remainingPaintExtent;
        expect(list.itemSpan(42)!.start + start, footer.top);
        expect(
          renderer.activeTrailingExtent,
          420 - footer.top,
          reason: '$offset',
        );
        taps.clear();
        await tester.tapAt(Offset(150, headersEnd - 1));
        expect(taps, [1], reason: '$offset');
      }
    });
  }

  testWidgets('the footers of the next section show once its header has', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    const height = 200.0;
    await tester.pumpWidget(
      view(
        controller: controller,
        height: height,
        before: const [SliverToBoxAdapter(child: SizedBox(height: 300))],
        kinds: [
          for (var section = 0; section < 2; section++) ...const [
            .header(level: 0),
            .header(level: 1),
            MzSliverItemKind.item,
            MzSliverItemKind.item,
            .footer(level: 1),
            .footer(level: 0),
          ],
        ],
        extentOf: (_) => 30,
      ),
    );
    double top(int i) {
      final item = find.byKey(ValueKey(i), skipOffstage: false);
      return tester.any(item) ? tester.getTopLeft(item).dy : height;
    }

    final end = controller.position.maxScrollExtent;
    for (var offset = 0.0; offset <= end; offset += 5) {
      controller.jumpTo(offset);
      await tester.pump();
      for (final (header, footer) in [(0, 5), (1, 4), (6, 11), (7, 10)]) {
        if (top(header) + 30 <= height) continue;
        expect(
          top(footer),
          greaterThanOrEqualTo(height),
          reason: 'footer $footer before header $header at $offset',
        );
      }
    }
  });

  testWidgets('pinned footers never cover a pinned header, nor jump '
      'while the list comes into view', (tester) async {
    for (final seed in fuzzSeeds(40)) {
      final random = math.Random(seed);
      final kinds = <MzSliverItemKind>[];
      for (var group = 0; group < 3; group++) {
        kinds.add(const .header(level: 0));
        for (var inner = random.nextInt(3); inner >= 0; inner--) {
          kinds.add(const .header(level: 1));
          for (var i = random.nextInt(9); i >= 0; i--) {
            kinds.add(MzSliverItemKind.item);
          }
          if (random.nextBool()) kinds.add(const .footer(level: 1));
        }
        if (random.nextBool()) kinds.add(const .footer(level: 0));
      }
      final extents = [for (final _ in kinds) 20.0 + random.nextInt(40)];
      final front = 60.0 + random.nextInt(240);
      final height = 160.0 + random.nextInt(260);
      final controller = ScrollController();
      await tester.pumpWidget(
        view(
          controller: controller,
          height: height,
          before: [
            if (random.nextBool())
              SliverPersistentHeader(pinned: true, delegate: _Bar(front))
            else
              SliverToBoxAdapter(child: SizedBox(height: front)),
          ],
          kinds: kinds,
          extentOf: (i) => extents[i],
        ),
      );
      final renderer = tester.renderObject<RenderMzSliver>(
        find.byType(MzSliver, skipOffstage: false),
      );
      final items = find.byWidgetPredicate(
        (widget) => widget.key is ValueKey<int>,
        skipOffstage: false,
      );
      var last = <int, double>{};
      final step = 1.0 + random.nextInt(6);
      final end = controller.position.maxScrollExtent;
      for (var offset = 0.0; offset <= math.min(end, 900); offset += step) {
        controller.jumpTo(offset);
        await tester.pump();
        final reason = 'seed $seed at $offset';
        // One walk of the tree a frame, not one for each item asked for.
        final boxes = [
          for (final item in items.evaluate())
            (item.widget.key, item.renderObject! as RenderBox),
        ];
        Rect at(int i) {
          final box = boxes.singleWhere((box) => box.$1 == ValueKey(i)).$2;
          return box.localToGlobal(Offset.zero) & box.size;
        }

        // Where each footer shows: one out of the view, or behind the pinned
        // footer of the section around its own, may be anywhere there.
        double shownTop(int footer) {
          final outer = kinds.indexWhere((kind) => kind.level == 0, footer + 1);
          return [
            height,
            at(footer).top,
            if (renderer.pinnedFooters.contains(outer)) at(outer).top,
          ].reduce(math.min);
        }

        final tops = {
          for (final i in renderer.itemChildren.keys)
            if (kinds[i].isFooter) i: shownTop(i),
        };
        for (final MapEntry(key: footer, value: top) in tops.entries) {
          final pinned = renderer.pinnedFooters.contains(footer);
          for (final header in renderer.pinnedHeaders) {
            if (!pinned) break;
            expect(
              at(footer).top,
              greaterThanOrEqualTo(at(header).bottom - 0.01),
              reason: '$reason: footer $footer, header $header',
            );
          }
          if (last[footer] case final was? when offset <= front) {
            expect(
              (top - was).abs(),
              lessThanOrEqualTo(step + 0.01),
              reason: '$reason: footer $footer',
            );
          }
        }
        last = tops;
      }
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    }
  });
}

// A pinned bar of 56, [maxExtent] tall at rest.
class _Bar extends SliverPersistentHeaderDelegate {
  const _Bar(this.maxExtent);

  @override
  final double maxExtent;

  @override
  double get minExtent => 56;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlaps) =>
      const SizedBox.expand();

  @override
  bool shouldRebuild(_Bar old) => maxExtent != old.maxExtent;
}

// ---- pinning ----

// ignore_for_file: avoid_redundant_argument_values, lines_longer_than_80_chars, the values are the case

// RenderMzSliver behaviour: rendering, parity with SliverList, pinning, hit-testing and variable item heights. Split from the former
// render_internals_test.dart; runs against the public surface
// (`MzPinnedSectionListView` from the test fixture).

void _pinningTests() {
  group('rendering', () {
    testWidgets('renders empty when items is empty', (tester) async {
      await pumpListView(tester, items: []);
      expect(find.byType(MzPinnedSectionListView), findsOneWidget);
      // No spurious row widgets.
      expect(find.byType(TestFixedItem), findsNothing);
      expect(find.byType(TestHeader), findsNothing);
    });

    testWidgets('renders all items when content fits viewport', (tester) async {
      final items = flatItems(sections: 2, itemsPerSection: 3);
      await pumpListView(tester, items: items);
      // 2 headers, 6 items.
      expect(find.text('S0'), findsOneWidget);
      expect(find.text('S1'), findsOneWidget);
      expect(find.text('0.0'), findsOneWidget);
      expect(find.text('1.2'), findsOneWidget);
      expect(find.byType(TestFixedItem), findsNWidgets(6));
    });
  });

  group('parity with SliverList', () {
    testWidgets('total scrollExtent equals sum of item heights', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      final items = flatItems(sections: 5, itemsPerSection: 10);
      await pumpListView(tester, items: items, controller: controller);

      // 5 headers × 40 + 5 × 10 items × 40 = 200 + 2000 = 2200.
      const expectedExtent = 5 * 40 + 5 * 10 * 40;
      // maxScrollExtent + viewport == total content extent.
      final reported = controller.position.maxScrollExtent + viewportHeight;
      expect(reported, closeTo(expectedExtent.toDouble(), 0.5));
    });

    testWidgets('virtualizes items below cache zone', (tester) async {
      // 50 sections × 30 items = 1500 items + 50 headers = 1550 items.
      // Viewport 600 + cache extent 250 ≈ 850 px → ~21 items in zone.
      // Anything past index ~22 should NOT be in the render tree.
      final items = flatItems(sections: 50, itemsPerSection: 30);
      await pumpListView(tester, items: items);

      // Far-below items aren't built.
      expect(find.text('20.5'), findsNothing);
      expect(find.text('49.0'), findsNothing);
      // Mounted-children count is small and bounded by cache zone,
      // not by total item count.
      final mounted = find.byType(TestFixedItem).evaluate().length;
      expect(mounted, lessThan(50));
    });

    testWidgets('scrolling reveals out-of-zone items and unmounts above', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      final items = flatItems(sections: 50, itemsPerSection: 30);
      await pumpListView(tester, items: items, controller: controller);

      expect(find.text('0.0'), findsOneWidget);

      // Jump deep into the list.
      controller.jumpTo(controller.position.maxScrollExtent / 2);
      await tester.pump();

      // Top items unmounted.
      expect(find.text('0.0'), findsNothing);
      // Some far-down item is now in zone.
      final mountedNow = find.byType(TestFixedItem).evaluate().length;
      expect(mountedNow, greaterThan(0));
      expect(mountedNow, lessThan(50));
    });

    testWidgets(
      'reaches `maxScrollExtent` exactly without leaving content past viewport',
      (tester) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        final items = flatItems(sections: 5, itemsPerSection: 10);
        await pumpListView(tester, items: items, controller: controller);

        controller.jumpTo(controller.position.maxScrollExtent);
        await tester.pump();

        // The very last item should be inside the viewport.
        expect(find.text('4.9'), findsOneWidget);
      },
    );

    testWidgets('updating item list updates rendering', (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      var items = flatItems(sections: 1, itemsPerSection: 3);
      await pumpListView(tester, items: items, controller: controller);

      expect(find.text('0.2'), findsOneWidget);
      expect(find.text('S1'), findsNothing);

      // Add a new section.
      items = flatItems(sections: 2, itemsPerSection: 3);
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: viewportWidth,
                height: viewportHeight,
                child: MzPinnedSectionListView(
                  items: items,
                  controller: controller,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('S1'), findsOneWidget);
    });
  });

  group('pinning', () {
    testWidgets('depth-0 header pins at viewport top after scrolling past', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      final items = flatItems(sections: 3, itemsPerSection: 20);
      final listY = await pumpListView(
        tester,
        items: items,
        controller: controller,
      );

      // Initially S0 is at the top.
      expect(viewportYOf(tester, itemById('h0'), listY), 0);

      // Scroll past S0's natural item (40 px header) into its body.
      controller.jumpTo(200);
      await tester.pump();

      // S0 should still be at viewport y = 0 — pinned.
      expect(viewportYOf(tester, itemById('h0'), listY), 0);
    });

    testWidgets('handover from S0 to S1 happens at the right moment', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      final items = flatItems(sections: 3, itemsPerSection: 5);
      final listY = await pumpListView(
        tester,
        items: items,
        controller: controller,
      );

      // S0 occupies content y [0..40], its 5 items occupy [40..240], so
      // the next section header S1 starts at content y = 240.
      // While scrollOffset < 240, S0 is pinned.
      controller.jumpTo(150);
      await tester.pump();
      expect(viewportYOf(tester, itemById('h0'), listY), 0);

      // After scrolling past S1's start, S1 takes over.
      controller.jumpTo(280);
      await tester.pump();
      expect(viewportYOf(tester, itemById('h1'), listY), 0);
    });

    testWidgets('multi-level: depth-1 stacks below depth-0', (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      final items = <TestRow>[
        TestRow.header(
          id: 'r0',
          builder: (_) => const TestHeader(label: 'R0', height: 40),
        ),
        TestRow.header(
          id: 'r0c0',
          parent: 'r0',
          builder: (_) =>
              const TestHeader(label: 'R0.C0', depth: 1, height: 32),
        ),
        for (var i = 0; i < 20; i++)
          TestRow.item(
            id: 'i0$i',
            extent: 40,
            builder: (_) => TestFixedItem(label: '0.$i'),
          ),
        TestRow.header(
          id: 'r0c1',
          parent: 'r0',
          builder: (_) =>
              const TestHeader(label: 'R0.C1', depth: 1, height: 32),
        ),
        for (var i = 0; i < 20; i++)
          TestRow.item(
            id: 'i1$i',
            extent: 40,
            builder: (_) => TestFixedItem(label: '1.$i'),
          ),
      ];
      final listY = await pumpListView(
        tester,
        items: items,
        controller: controller,
      );

      // Scroll deep into R0.C0's content. R0 should pin at y=0,
      // R0.C0 at y=40 (just under R0).
      controller.jumpTo(300);
      await tester.pump();

      expect(viewportYOf(tester, itemById('r0'), listY), 0);
      expect(viewportYOf(tester, itemById('r0c0'), listY), 40);
    });

    testWidgets('push transition: child header slides up under parent', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      final items = <TestRow>[
        TestRow.header(
          id: 'r0',
          builder: (_) => const TestHeader(label: 'R0', height: 40),
        ),
        TestRow.header(
          id: 'r0c0',
          parent: 'r0',
          builder: (_) =>
              const TestHeader(label: 'R0.C0', depth: 1, height: 32),
        ),
        for (var i = 0; i < 5; i++)
          TestRow.item(
            id: 'a$i',
            extent: 40,
            builder: (_) => TestFixedItem(label: 'A$i'),
          ),
        TestRow.header(
          id: 'r0c1',
          parent: 'r0',
          builder: (_) =>
              const TestHeader(label: 'R0.C1', depth: 1, height: 32),
        ),
        for (var i = 0; i < 5; i++)
          TestRow.item(
            id: 'b$i',
            extent: 40,
            builder: (_) => TestFixedItem(label: 'B$i'),
          ),
      ];
      final listY = await pumpListView(
        tester,
        items: items,
        controller: controller,
      );

      // R0.C0 sits at content y=40, A0..A4 at 72..272, R0.C1 at 272.
      // While R0.C0 is active, scroll until R0.C1 enters its item.
      // Item top for depth-1 = R0.height (40). R0.C1 reaches that
      // item when R0.C1.naturalY (= 272) - scrollOffset == 40
      //   ⇒ scrollOffset == 232.
      controller.jumpTo(232);
      await tester.pump();
      // At exactly the activation boundary, R0.C1 is at y=40.
      expect(viewportYOf(tester, itemById('r0c1'), listY), closeTo(40, 0.5));

      // Just before activation, R0.C0 is being pushed up under R0.
      controller.jumpTo(220);
      await tester.pump();
      final c0Y = viewportYOf(tester, itemById('r0c0'), listY);
      // R0.C0's pinned item is y=40. Pushed up means y < 40.
      expect(c0Y, lessThan(40));
    });
  });

  group('hit-testing', () {
    testWidgets('tap on pinned header reaches the header (not buried items)', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      var headerTaps = 0;
      var itemTapsAtPinnedY = 0;

      final items = <TestRow>[
        TestRow.header(
          id: 'h0',
          builder: (_) => GestureDetector(
            onTap: () => headerTaps++,
            child: const TestHeader(label: 'H', height: 40),
          ),
        ),
        for (var i = 0; i < 40; i++)
          TestRow.item(
            id: 'i$i',
            extent: 40,
            builder: (_) => GestureDetector(
              onTap: () => itemTapsAtPinnedY++,
              child: TestFixedItem(label: 'I$i'),
            ),
          ),
      ];

      final listY = await pumpListView(
        tester,
        items: items,
        controller: controller,
      );

      controller.jumpTo(400); // pin header H, an item naturally beneath it
      await tester.pump();

      // Tap inside the pinned-header band (viewport y = 0..40).
      await tester.tapAt(Offset(viewportWidth / 2, listY + 20));
      await tester.pump();

      expect(headerTaps, 1);
      expect(itemTapsAtPinnedY, 0);
    });
  });

  group('variable item heights', () {
    testWidgets(
      'items without declared height get measured and offsets reconcile',
      (tester) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        final items = <TestRow>[
          TestRow.header(
            id: 'h',
            builder: (_) => const TestHeader(label: 'H', height: 40),
          ),
          for (var i = 0; i < 30; i++)
            TestRow.item(
              // height intentionally null — sliver must measure & reconcile.
              id: 'i$i',
              builder: (_) => TestVariableItem(label: 'I$i', lines: i % 3 + 1),
            ),
        ];
        await pumpListView(
          tester,
          items: items,
          controller: controller,
          itemExtent: 48,
        );

        // Settle a couple of pumps so reconciliation completes.
        await tester.pump();
        await tester.pump();

        // The reported maxScrollExtent should grow to a reasonable
        // approximation of the sum of measured heights — definitely
        // larger than the estimate (30 × 48 = 1440 + 40 header = 1480),
        // but the test only asserts non-trivially > 0 and that scroll
        // reaches the bottom and reveals the last item.
        expect(controller.position.maxScrollExtent, greaterThan(0));

        controller.jumpTo(controller.position.maxScrollExtent);
        await tester.pump();
        await tester.pump();
        expect(find.text('I29\nI29\nI29'), findsOneWidget);
      },
    );
  });
}

// ---- footer pinning ----

// RenderMzSliver behaviour: footer pinning. Split from the former
// render_internals_test.dart; runs against the public surface
// (`MzPinnedSectionListView` from the test fixture).

void _footerPinningTests() {
  group('footer pinning', () {
    testWidgets('footer pins at viewport bottom while section is in view', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      final items = <TestRow>[
        TestRow.header(
          id: 'h0',
          builder: (_) => const TestHeader(label: 'A', height: 40),
        ),
        for (var i = 0; i < 30; i++)
          TestRow.item(
            id: 'a$i',
            extent: 40,
            builder: (_) => TestFixedItem(label: 'A$i'),
          ),
        TestRow.footer(
          id: 'f0',
          builder: (_) => const TestHeader(label: 'A-foot', height: 40),
        ),
      ];
      final listY = await pumpListView(
        tester,
        items: items,
        controller: controller,
      );

      // At scroll = 0, viewport [0..600]. Footer's natural y = 40 + 30×40
      // = 1240, which is below the viewport bottom (600) — so the
      // footer pins at viewport bottom (y = 560 in viewport coords).
      expect(
        viewportYOf(tester, itemById('f0'), listY),
        closeTo(viewportHeight - 40, 0.5),
      );

      // Scroll deeper into the section. Footer is still below natural
      // viewport bottom, still pinned.
      controller.jumpTo(400);
      await tester.pump();
      expect(
        viewportYOf(tester, itemById('f0'), listY),
        closeTo(viewportHeight - 40, 0.5),
      );
    });

    testWidgets('footer transitions to natural position when reached', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      final items = <TestRow>[
        TestRow.header(
          id: 'h0',
          builder: (_) => const TestHeader(label: 'A', height: 40),
        ),
        for (var i = 0; i < 20; i++)
          TestRow.item(
            id: 'a$i',
            extent: 40,
            builder: (_) => TestFixedItem(label: 'A$i'),
          ),
        TestRow.footer(
          id: 'f0',
          builder: (_) => const TestHeader(label: 'A-foot', height: 40),
        ),
        for (var i = 0; i < 30; i++)
          TestRow.item(
            id: 'b$i',
            extent: 40,
            builder: (_) => TestFixedItem(label: 'B$i'),
          ),
      ];
      final listY = await pumpListView(
        tester,
        items: items,
        controller: controller,
      );

      // Footer natural y = 40 + 20×40 = 840. At scroll where natural
      // matches pinned item exactly, the footer transitions out of
      // pinned.
      // Pinned item top in viewport = viewport - 40 = 560.
      // Natural top in viewport = 840 - scrollOffset.
      // Equal at scrollOffset = 840 - 560 = 280.
      controller.jumpTo(280);
      await tester.pump();
      expect(viewportYOf(tester, itemById('f0'), listY), closeTo(560, 0.5));

      // Past that, the footer should be at its natural position (no
      // longer pinned), moving up through the viewport.
      controller.jumpTo(400);
      await tester.pump();
      // Natural top = 840 - 400 = 440.
      expect(viewportYOf(tester, itemById('f0'), listY), closeTo(440, 0.5));
    });

    testWidgets('multi-level: depth-1 footer stacks above depth-0 footer', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      final items = <TestRow>[
        TestRow.header(
          id: 'r',
          builder: (_) => const TestHeader(label: 'R', height: 40),
        ),
        TestRow.header(
          id: 'r-c',
          parent: 'r',
          builder: (_) => const TestHeader(label: 'R-C', depth: 1, height: 32),
        ),
        for (var i = 0; i < 30; i++)
          TestRow.item(
            id: 'i$i',
            extent: 40,
            builder: (_) => TestFixedItem(label: 'I$i'),
          ),
        TestRow.footer(
          id: 'r-c-f',
          parent: 'r-c',
          builder: (_) =>
              const TestHeader(label: 'R-C-foot', depth: 1, height: 32),
        ),
        TestRow.footer(
          id: 'r-f',
          parent: 'r',
          builder: (_) => const TestHeader(label: 'R-foot', height: 40),
        ),
      ];
      final listY = await pumpListView(
        tester,
        items: items,
        controller: controller,
      );

      // At scroll = 0, both footers are well below viewport, both
      // pinned. depth-0 (R-foot) at viewport bottom; depth-1 (R-C-foot)
      // stacks above it.
      expect(
        viewportYOf(tester, itemById('r-f'), listY),
        closeTo(viewportHeight - 40, 0.5),
      );
      expect(
        viewportYOf(tester, itemById('r-c-f'), listY),
        closeTo(viewportHeight - 40 - 32, 0.5),
      );
    });

    testWidgets(
      'next section pulls its footer into the bottom item as soon as its header enters the viewport, even before it takes over leading',
      (tester) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        final items = <TestRow>[
          TestRow.header(
            id: 'h0',
            builder: (_) => const TestHeader(label: 'A', height: 40),
          ),
          for (var i = 0; i < 25; i++)
            TestRow.item(
              id: 'a$i',
              extent: 40,
              builder: (_) => TestFixedItem(label: 'A$i'),
            ),
          TestRow.footer(
            id: 'fa',
            builder: (_) => const TestHeader(label: 'A-foot', height: 40),
          ),
          TestRow.header(
            id: 'h1',
            builder: (_) => const TestHeader(label: 'B', height: 40),
          ),
          for (var i = 0; i < 5; i++)
            TestRow.item(
              id: 'b$i',
              extent: 40,
              builder: (_) => TestFixedItem(label: 'B$i'),
            ),
          TestRow.footer(
            id: 'fb',
            builder: (_) => const TestHeader(label: 'B-foot', height: 40),
          ),
        ];
        final listY = await pumpListView(
          tester,
          items: items,
          controller: controller,
        );

        // Layout: h0(0..40) + 25×a(40..1040) + fa(1040..1080) + h1(1080..1120)
        //   + 5×b(1120..1320) + fb(1320..1360).
        //
        // At scroll=600, viewportBottom=1200. h1.naturalY=1080 ≤ 1200,
        // i.e. B's header has entered the viewport from below — so B's
        // section is "in view" — but h1 has not reached the activation
        // point at the top yet (that needs scroll ≥ 1080). Leading is
        // still h0; the footer item must already belong to B (pulled
        // in by B's boundary). This mirrors the NY/SF screenshot.
        controller.jumpTo(600);
        await tester.pump();

        // h0 still pinned at the top.
        expect(viewportYOf(tester, itemById('h0'), listY), 0);

        // fb is the active footer — pinned at the bottom even though
        // h1 hasn't taken over leading.
        expect(
          viewportYOf(tester, itemById('fb'), listY),
          closeTo(viewportHeight - 40, 0.5),
        );
      },
    );

    testWidgets(
      "next section's footer slides in from below tracking its anchor; never snaps into the pin item",
      (tester) async {
        // Layout: h0(0..40) + 25a(40..1040) + fa(1040..1080) + h1(1080..1120)
        //   + 5b(1120..1320) + fb(1320..1360).
        // Pin item for depth-0: viewport-y 560..600 (height 40).
        //
        // fa transitions out at scroll>480 (its natural top crosses
        // pinItemTop and it falls back to natural rendering).
        //
        // fb activates as soon as h1's top crosses visibleBottom
        // (h1.naturalY=1080 < scroll+600 ⇒ scroll>480), but its
        // pinned position rides h1's bottom: pinnedTop = max(560,
        // h1.bottom - scroll) = max(560, 1120 - scroll). So fb
        // initially sits at 1120-scroll (below pinItemTop, often
        // below the viewport), and slides up 1:1 with the scroll
        // until 1120-scroll ≤ 560 (scroll ≥ 560), at which point fb
        // settles at pinItemTop.
        final controller = ScrollController();
        addTearDown(controller.dispose);
        final items = <TestRow>[
          TestRow.header(
            id: 'h0',
            builder: (_) => const TestHeader(label: 'A', height: 40),
          ),
          for (var i = 0; i < 25; i++)
            TestRow.item(
              id: 'a$i',
              extent: 40,
              builder: (_) => TestFixedItem(label: 'A$i'),
            ),
          TestRow.footer(
            id: 'fa',
            builder: (_) => const TestHeader(label: 'A-foot', height: 40),
          ),
          TestRow.header(
            id: 'h1',
            builder: (_) => const TestHeader(label: 'B', height: 40),
          ),
          for (var i = 0; i < 5; i++)
            TestRow.item(
              id: 'b$i',
              extent: 40,
              builder: (_) => TestFixedItem(label: 'B$i'),
            ),
          TestRow.footer(
            id: 'fb',
            builder: (_) => const TestHeader(label: 'B-foot', height: 40),
          ),
        ];
        final listY = await pumpListView(
          tester,
          items: items,
          controller: controller,
        );

        // 1. Before h1 has entered the freely-scrolling region:
        // fa is pinned, fb is dormant at its natural offset.
        controller.jumpTo(479);
        await tester.pump();
        expect(
          viewportYOf(tester, itemById('fa'), listY),
          closeTo(560, 0.5),
          reason: 'fa pinned at item top while its natural is still below it',
        );

        // 2. AT the boundary scroll=480: fa still pinned (natural ==
        // pinItemTop), fb still inactive (h1.naturalY=1080 not <
        // visibleBottom=1080).
        controller.jumpTo(480);
        await tester.pump();
        expect(
          viewportYOf(tester, itemById('fa'), listY),
          closeTo(560, 0.5),
          reason: 'at boundary: fa pinned at 560 (natural ≥ pinItemTop)',
        );

        // 3. Just past the boundary: fa un-pins, fb activates and
        // sits at h1.bottom-in-viewport (= 1120-481 = 639), well
        // below the viewport bottom — i.e. invisible, but already
        // "attached" to its anchor for the upcoming slide-in.
        controller.jumpTo(481);
        await tester.pump();
        expect(
          viewportYOf(tester, itemById('fa'), listY),
          closeTo(1040 - 481, 0.5),
          reason: 'fa renders naturally past pinItemTop',
        );
        expect(
          viewportYOf(tester, itemById('fb'), listY),
          closeTo(1120 - 481, 0.5),
          reason: 'fb tracks h1.bottom (off-screen below at this point)',
        );

        // 4. Mid-slide: fb's top is at viewport bottom edge (just
        // entering visibility) when h1.bottom = viewport bottom
        // (scroll = 520).
        controller.jumpTo(520);
        await tester.pump();
        expect(
          viewportYOf(tester, itemById('fb'), listY),
          closeTo(600, 0.5),
          reason: 'fb top at viewport bottom edge as h1.bottom reaches it',
        );

        // 5. Half-way: at scroll=540, h1.bottom-in-viewport = 580 ⇒
        // fb's top = 580 (20px above viewport bottom; 20px visible).
        controller.jumpTo(540);
        await tester.pump();
        expect(
          viewportYOf(tester, itemById('fb'), listY),
          closeTo(580, 0.5),
          reason: 'fb continues sliding up with h1 — 1:1 with scroll',
        );

        // 6. Settled: h1.bottom-in-viewport = 560 ⇒ pinnedTop =
        // max(560, 560) = 560. fb is at the pin item top.
        controller.jumpTo(560);
        await tester.pump();
        expect(
          viewportYOf(tester, itemById('fb'), listY),
          closeTo(560, 0.5),
          reason: 'fb settles at pinItemTop once h1.bottom reaches it',
        );

        // 7. Steady state: scroll past the slide window. fb stays
        // pinned at 560.
        controller.jumpTo(600);
        await tester.pump();
        expect(
          viewportYOf(tester, itemById('fb'), listY),
          closeTo(560, 0.5),
          reason: 'fb stays pinned at item top in steady state',
        );
      },
    );

    testWidgets(
      'depth-2 footer stays with the active city while the next city header is partially obscured by the bottom pin stack',
      (tester) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        final items = <TestRow>[
          TestRow.header(
            id: 'h_region',
            builder: (_) => const TestHeader(label: 'R', height: 40),
          ),
          TestRow.header(
            id: 'h_country',
            parent: 'h_region',
            builder: (_) =>
                const TestHeader(label: 'R-C', depth: 1, height: 32),
          ),
          TestRow.header(
            id: 'h_cityA',
            parent: 'h_country',
            builder: (_) => const TestHeader(label: 'A', depth: 2, height: 32),
          ),
          for (var i = 0; i < 25; i++)
            TestRow.item(
              id: 'a$i',
              extent: 40,
              builder: (_) => TestFixedItem(label: 'A$i'),
            ),
          TestRow.footer(
            id: 'f_cityA',
            parent: 'h_cityA',
            builder: (_) =>
                const TestHeader(label: 'A-foot', depth: 2, height: 28),
          ),
          TestRow.header(
            id: 'h_cityB',
            parent: 'h_country',
            builder: (_) => const TestHeader(label: 'B', depth: 2, height: 32),
          ),
          for (var i = 0; i < 5; i++)
            TestRow.item(
              id: 'b$i',
              extent: 40,
              builder: (_) => TestFixedItem(label: 'B$i'),
            ),
          TestRow.footer(
            id: 'f_cityB',
            parent: 'h_cityB',
            builder: (_) =>
                const TestHeader(label: 'B-foot', depth: 2, height: 28),
          ),
          TestRow.footer(
            id: 'f_country',
            parent: 'h_country',
            builder: (_) =>
                const TestHeader(label: 'R-C-foot', depth: 1, height: 32),
          ),
          TestRow.footer(
            id: 'f_region',
            parent: 'h_region',
            builder: (_) => const TestHeader(label: 'R-foot', height: 40),
          ),
        ];
        final listY = await pumpListView(
          tester,
          items: items,
          controller: controller,
        );

        // Layout: r(0..40) r-c(40..72) cityA(72..104) 25×a(104..1104)
        //   f_cityA(1104..1132) cityB(1132..1164) 5×b(1164..1364)
        //   f_cityB(1364..1392) f_country(1392..1424) f_region(1424..1464).
        //
        // At scroll=600, viewportBottom=1200. stackedBottom for depth-2
        // = 40 (region) + 32 (country) = 72, so visibleBottom = 1128.
        //
        // h_cityB.naturalY=1132 ≤ 1200 (B's header has entered the
        // viewport) but h_cityB.bottom=1164 > 1128 (B's header is
        // sitting behind the pinned country/region footers — not yet
        // fully revealed). The depth-2 item must stay with A's footer;
        // the flip to B happens only once h_cityB.bottom ≤
        // visibleBottom (scroll ≥ 636).
        controller.jumpTo(600);
        await tester.pump();

        // f_cityA still occupies the depth-2 pin item.
        expect(
          viewportYOf(tester, itemById('f_cityA'), listY),
          closeTo(viewportHeight - 40 - 32 - 28, 0.5),
        );
        // f_cityB must NOT have taken over the depth-2 pin item — its
        // header isn't clear of the bottom pin stack yet.
        final fbFinder = itemById('f_cityB');
        if (fbFinder.evaluate().isNotEmpty) {
          expect(
            viewportYOf(tester, fbFinder, listY),
            isNot(closeTo(viewportHeight - 40 - 32 - 28, 1)),
          );
        }
      },
    );

    testWidgets(
      "future section's footer must NOT pin until that section's header has entered the viewport from below",
      (tester) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        final items = <TestRow>[
          TestRow.header(
            id: 'h0',
            builder: (_) => const TestHeader(label: 'A', height: 40),
          ),
          for (var i = 0; i < 30; i++)
            TestRow.item(
              id: 'a$i',
              extent: 40,
              builder: (_) => TestFixedItem(label: 'A$i'),
            ),
          TestRow.footer(
            id: 'fa',
            builder: (_) => const TestHeader(label: 'A-foot', height: 40),
          ),
          TestRow.header(
            id: 'h1',
            builder: (_) => const TestHeader(label: 'B', height: 40),
          ),
          for (var i = 0; i < 30; i++)
            TestRow.item(
              id: 'b$i',
              extent: 40,
              builder: (_) => TestFixedItem(label: 'B$i'),
            ),
          TestRow.footer(
            id: 'fb',
            builder: (_) => const TestHeader(label: 'B-foot', height: 40),
          ),
        ];
        final listY = await pumpListView(
          tester,
          items: items,
          controller: controller,
        );

        // Layout: h0(0..40) + 30×a(40..1240) + fa(1240..1280) + h1(1280..1320)
        //   + 30×b(1320..2520) + fb(2520..2560).
        //
        // At scroll=600, viewportBottom=1200. h1.naturalY=1280 > 1200 —
        // B's header has NOT yet entered the viewport. The active
        // depth-0 footer is still fa (A's section); fb is in a future
        // section and must not pin in fa's place.
        controller.jumpTo(600);
        await tester.pump();

        // fa pins at the bottom — A is the only visible depth-0 section.
        // fa naturalY=1240, threshold=viewportBottom-40=1160 ⇒ pins.
        expect(
          viewportYOf(tester, itemById('fa'), listY),
          closeTo(viewportHeight - 40, 0.5),
        );

        // fb belongs to a not-yet-visible section. It must not pin at
        // the bottom item. Out of the cache zone it isn't built; if it
        // happens to be alive, it must be at its natural position
        // (well below the viewport).
        final fbFinder = itemById('fb');
        if (fbFinder.evaluate().isNotEmpty) {
          expect(
            viewportYOf(tester, fbFinder, listY),
            isNot(closeTo(viewportHeight - 40, 1)),
          );
        }
      },
    );

    testWidgets(
      "footer of a previous section disappears when next section's header takes over",
      (tester) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        final items = <TestRow>[
          TestRow.header(
            id: 'h0',
            builder: (_) => const TestHeader(label: 'A', height: 40),
          ),
          for (var i = 0; i < 5; i++)
            TestRow.item(
              id: 'a$i',
              extent: 40,
              builder: (_) => TestFixedItem(label: 'A$i'),
            ),
          TestRow.footer(
            id: 'fa',
            builder: (_) => const TestHeader(label: 'A-foot', height: 40),
          ),
          TestRow.header(
            id: 'h1',
            builder: (_) => const TestHeader(label: 'B', height: 40),
          ),
          for (var i = 0; i < 30; i++)
            TestRow.item(
              id: 'b$i',
              extent: 40,
              builder: (_) => TestFixedItem(label: 'B$i'),
            ),
          TestRow.footer(
            id: 'fb',
            builder: (_) => const TestHeader(label: 'B-foot', height: 40),
          ),
        ];
        final listY = await pumpListView(
          tester,
          items: items,
          controller: controller,
        );

        // Layout: h0(0..40) + 5×a(40..240) + fa(240..280) + h1(280..320)
        // + 30×b(320..1520) + fb(1520..1560).
        //
        // Past A's footer entirely (well past A's section): only B's
        // footer should pin.
        controller.jumpTo(400);
        await tester.pump();

        // B's footer pinned at the bottom item.
        expect(
          viewportYOf(tester, itemById('fb'), listY),
          closeTo(viewportHeight - 40, 0.5),
        );
        // A's footer no longer pins: it scrolled away above the viewport
        // with its rows (it stays mounted in the cache area, like them).
        expect(viewportYOf(tester, itemById('fa'), listY), -160);
      },
    );

    testWidgets(
      'header docks flush above its own footer on exit and scrolls off with it without colliding',
      (tester) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        // Layout: h0(0..40) + 10×a(40..440) + fa(440..480) + h1(480..520) + 20×b(520..1320).
        final items = <TestRow>[
          TestRow.header(
            id: 'h0',
            builder: (_) => const TestHeader(label: 'A', height: 40),
          ),
          for (var i = 0; i < 10; i++)
            TestRow.item(
              id: 'a$i',
              extent: 40,
              builder: (_) => TestFixedItem(label: 'A$i'),
            ),
          TestRow.footer(
            id: 'fa',
            builder: (_) => const TestHeader(label: 'A-foot', height: 40),
          ),
          TestRow.header(
            id: 'h1',
            builder: (_) => const TestHeader(label: 'B', height: 40),
          ),
          for (var i = 0; i < 20; i++)
            TestRow.item(
              id: 'b$i',
              extent: 40,
              builder: (_) => TestFixedItem(label: 'B$i'),
            ),
        ];
        final listY = await pumpListView(
          tester,
          items: items,
          controller: controller,
        );

        // Before fa reaches h0's bottom (y=40): at scroll=380, fa is at y=60,
        // h0 stays pinned at y=0.
        controller.jumpTo(380);
        await tester.pump();
        expect(viewportYOf(tester, itemById('h0'), listY), closeTo(0, 0.5));
        expect(viewportYOf(tester, itemById('fa'), listY), closeTo(60, 0.5));

        // Exact docking point: at scroll=400, fa top is at y=40 == h0 bottom.
        controller.jumpTo(400);
        await tester.pump();
        expect(viewportYOf(tester, itemById('h0'), listY), closeTo(0, 0.5));
        expect(viewportYOf(tester, itemById('fa'), listY), closeTo(40, 0.5));

        // Past docking: at scroll=420, fa is at y=20..60 and pushes h0 to
        // y=-20..20 — flush above fa, zero overlap!
        controller.jumpTo(420);
        await tester.pump();
        expect(viewportYOf(tester, itemById('fa'), listY), closeTo(20, 0.5));
        expect(viewportYOf(tester, itemById('h0'), listY), closeTo(-20, 0.5));
      },
    );

    testWidgets(
      'nested header docks with its own footer and exits before the outer footer docks with the outer header',
      (tester) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        // Layout:
        //   w0(0..50) + s0(50..90) + 10×a(90..490) + sf0(490..520)
        //   + wf0(520..560) + w1(560..610) + 20×b(610..1410).
        final items = <TestRow>[
          TestRow.header(
            id: 'w0',
            builder: (_) => const TestHeader(label: 'W0', height: 50),
          ),
          TestRow.header(
            id: 's0',
            parent: 'w0',
            builder: (_) => const TestHeader(label: 'S0', depth: 1, height: 40),
          ),
          for (var i = 0; i < 10; i++)
            TestRow.item(
              id: 'a$i',
              extent: 40,
              builder: (_) => TestFixedItem(label: 'A$i'),
            ),
          TestRow.footer(
            id: 'sf0',
            parent: 's0',
            builder: (_) =>
                const TestHeader(label: 'S0-foot', depth: 1, height: 30),
          ),
          TestRow.footer(
            id: 'wf0',
            parent: 'w0',
            builder: (_) => const TestHeader(label: 'W0-foot', height: 40),
          ),
          TestRow.header(
            id: 'w1',
            builder: (_) => const TestHeader(label: 'W1', height: 50),
          ),
          for (var i = 0; i < 20; i++)
            TestRow.item(
              id: 'b$i',
              extent: 40,
              builder: (_) => TestFixedItem(label: 'B$i'),
            ),
        ];
        final listY = await pumpListView(
          tester,
          items: items,
          controller: controller,
        );

        // At scroll=420: w0 at 0..50, sf0 at 70..100, s0 docked flush above sf0
        // at 30..70 (sliding behind w0, zero collision with sf0!), wf0 at 100..140.
        controller.jumpTo(420);
        await tester.pump();
        expect(viewportYOf(tester, itemById('w0'), listY), closeTo(0, 0.5));
        expect(viewportYOf(tester, itemById('s0'), listY), closeTo(30, 0.5));
        expect(viewportYOf(tester, itemById('sf0'), listY), closeTo(70, 0.5));
        expect(viewportYOf(tester, itemById('wf0'), listY), closeTo(100, 0.5));

        // At scroll=490: sf0 (0..30) is completely behind w0, s0 has exited,
        // and wf0 (30..70) is docked flush below w0 (-20..30) pushing w0 off!
        controller.jumpTo(490);
        await tester.pump();
        expect(viewportYOf(tester, itemById('wf0'), listY), closeTo(30, 0.5));
        expect(viewportYOf(tester, itemById('w0'), listY), closeTo(-20, 0.5));
      },
    );
  });
}

// ---- pin changes ----

// Regression tests for `lib/src/render/render_mz_sliver.dart`
// (`RenderMzSliver`): headers and footers whose pinning changes within
// one layout, and footers pinning below content that precedes the list.

typedef _PinChangeItem = ({
  String id,
  TestRowKind kind,
  String? parent,
  double height,
  double? declared,
});

_PinChangeItem _item(
  String id,
  double height, {
  TestRowKind kind = TestRowKind.item,
  String? parent,
  bool declared = false,
}) => (
  id: id,
  kind: kind,
  parent: parent,
  height: height,
  declared: declared ? height : null,
);

/// Counts the paints and taps of each item by id.
class _Probe {
  final paints = <String, int>{};
  final taps = <String, int>{};
}

class _CountingPainter extends CustomPainter {
  _CountingPainter(this.onPaint);

  final VoidCallback onPaint;

  @override
  void paint(Canvas canvas, Size size) => onPaint();

  @override
  bool shouldRepaint(_CountingPainter oldDelegate) => false;
}

MzSliver _list(List<_PinChangeItem> items, _Probe probe) => MzSliver(
  delegate: testIndexed(
    itemCount: items.length,
    idAt: (i) => items[i].id,
    kindAt: (i) => items[i].kind,
    sectionIdAt: (i) => items[i].parent,
    extentAt: (i) => items[i].declared,
    itemBuilder: (_, i) {
      final item = items[i];
      return GestureDetector(
        onTap: () =>
            probe.taps.update(item.id, (n) => n + 1, ifAbsent: () => 1),
        child: CustomPaint(
          painter: _CountingPainter(
            () => probe.paints.update(item.id, (n) => n + 1, ifAbsent: () => 1),
          ),
          child: SizedBox(height: item.height, child: Text(item.id)),
        ),
      );
    },
  ),
);

Widget _scroll(List<Widget> slivers, {ScrollController? controller}) =>
    Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: SizedBox(
          width: 300,
          height: 600,
          child: CustomScrollView(controller: controller, slivers: slivers),
        ),
      ),
    );

void _pinChangesTests() {
  group('pinning changed by measurements', () {
    testWidgets('a footer that stops pinning paints and hit-tests', (
      tester,
    ) async {
      final probe = _Probe();
      // The first sampled item is tall, so the estimates put the footer far
      // below the viewport (pinned); measured, the section ends on screen.
      final items = [
        _item('H', 40, kind: TestRowKind.header, declared: true),
        _item('i0', 200, parent: 'H'),
        for (var i = 1; i < 15; i++) _item('i$i', 20, parent: 'H'),
        _item('F', 30, kind: TestRowKind.footer, parent: 'H'),
      ];
      await tester.pumpWidget(_scroll([_list(items, probe)]));
      // 40 + 200 + 14 * 20 = 520: the footer ends at 550, on screen.
      expect(tester.getTopLeft(find.text('F')).dy, 520);
      expect(find.text('F'), findsOneWidget);
      expect(probe.paints['F'], isNotNull, reason: 'footer painted');
      await tester.tap(find.text('F'));
      expect(probe.taps['F'], 1);
    });

    testWidgets('a nested header that stops pinning paints and hit-tests', (
      tester,
    ) async {
      final probe = _Probe();
      // Estimated at the first item's 40 px, item b puts H1 under the pin
      // line of H0; measured at 200 px, it pushes H1 down into the rows.
      final items = [
        _item('H0', 40, kind: TestRowKind.header, declared: true),
        _item('a', 40, parent: 'H0'),
        _item('b', 200, parent: 'H0'),
        _item('H1', 40, kind: TestRowKind.header, parent: 'H0', declared: true),
        for (var i = 0; i < 20; i++)
          _item('r$i', 50, parent: 'H1', declared: true),
      ];
      final controller = ScrollController(initialScrollOffset: 90);
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _scroll([_list(items, probe)], controller: controller),
      );
      expect(controller.offset, 90);
      // H1 laid out at 280, 190 px into the viewport.
      expect(tester.getTopLeft(find.text('H1')).dy, 190);
      expect(probe.paints['H1'], isNotNull, reason: 'header painted');
      await tester.tap(find.text('H1'));
      expect(probe.taps['H1'], 1);
    });
  });

  group('content before the list', () {
    testWidgets('a footer below the screen pins at its bottom', (tester) async {
      final probe = _Probe();
      final items = [
        _item('H', 40, kind: TestRowKind.header, declared: true),
        for (var i = 0; i < 10; i++)
          _item('i$i', 30, parent: 'H', declared: true),
        _item('F', 30, kind: TestRowKind.footer, parent: 'H'),
        _item('H2', 40, kind: TestRowKind.header, declared: true),
        for (var i = 0; i < 30; i++)
          _item('j$i', 30, parent: 'H2', declared: true),
      ];
      await tester.pumpWidget(
        _scroll([
          const SliverToBoxAdapter(child: SizedBox(height: 300)),
          _list(items, probe),
        ]),
      );
      // The list shows 300 px under the box; its section ends 340 px in,
      // below the screen, so the footer pins at the bottom edge.
      expect(tester.getTopLeft(find.text('F')).dy, 600 - 30);
      expect(probe.paints['F'], isNotNull, reason: 'footer painted');
      await tester.tap(find.text('F'));
      expect(probe.taps['F'], 1);
    });
  });

  // A held dataVersion keeps the structure off screen; the rows on screen
  // are read again, kind included, as mz_table reads its rows.
  for (final held in [false, true]) {
    testWidgets('a row on screen that becomes a header pins, '
        '${held ? 'under a held version' : 'with no version'}', (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      Widget host(int header) => Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: SizedBox(
            height: 400,
            width: 300,
            child: CustomScrollView(
              controller: controller,
              slivers: [
                MzSliver.builder(
                  itemCount: 200,
                  // Every row declares 40: only the kind changes.
                  itemExtentBuilder: (_) => 40,
                  dataVersion: held ? 'v1' : null,
                  itemKindBuilder: (i) => i == header
                      ? const MzSliverItemKind.header(level: 0)
                      : MzSliverItemKind.item,
                  itemBuilder: (_, i) => SizedBox(
                    key: ValueKey('r$i'),
                    height: 40,
                    child: Text('$i'),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpWidget(host(-1));
      await tester.pumpWidget(host(3));
      controller.jumpTo(600);
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('r3'))).dy,
        tester.getTopLeft(find.byType(CustomScrollView)).dy,
      );
    });
  }
}

void _manyListsTests() {
  // Lists of 10 rows of 40 px, their row [header] a pinned header, below a
  // pinned bar.
  Future<List<RenderMzSliver>> pump(
    WidgetTester tester,
    ScrollController controller,
    List<int?> headers, {
    void Function(int list)? onHeader,
  }) async {
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: CustomScrollView(
          controller: controller,
          slivers: [
            const SliverAppBar(pinned: true),
            for (final (n, header) in headers.indexed)
              MzSliver(
                delegate: MzSliverChildBuilderDelegate(
                  childCount: 10,
                  itemKindBuilder: (i) => i == header
                      ? const MzSliverItemKind.header(level: 0)
                      : MzSliverItemKind.item,
                  itemExtentBuilder: (_) => 40,
                  builder: (_, i) {
                    if (i == header) onHeader?.call(n);
                    return const SizedBox();
                  },
                ),
              ),
          ],
        ),
      ),
    );
    return tester
        .renderObjectList<RenderMzSliver>(
          find.byType(MzSliver, skipOffstage: false),
        )
        .toList();
  }

  testWidgets('only those on screen look at the slivers before them', (
    tester,
  ) async {
    final controller = ScrollController();
    final lists = await pump(tester, controller, List.filled(200, 0));
    for (final offset in [0.0, 10.0, 40000.0, 40010.0, 79000.0, 79010.0]) {
      for (final list in lists) {
        list.debugSliversVisited = 0;
      }
      if (offset > 0) controller.jumpTo(offset);
      await tester.pump();
      for (final (n, list) in lists.indexed) {
        expect(
          list.debugSliversVisited,
          lessThanOrEqualTo(list.geometry!.paintExtent > 0 ? n + 1 : 0),
          reason: 'list $n at $offset',
        );
      }
    }
  });

  testWidgets('build their pinned header as they come into view', (
    tester,
  ) async {
    for (final seed in fuzzSeeds(20)) {
      final random = math.Random(seed);
      final built = <int>{};
      final controller = ScrollController();
      final lists = await pump(tester, controller, [
        for (var n = 0; n < 60; n++)
          if (random.nextInt(3) == 0) null else random.nextInt(9),
      ], onHeader: built.add);
      for (var step = 0; step < 8; step++) {
        final near = {
          for (final (n, list) in lists.indexed)
            if (list.geometry!.cacheExtent > 0) n,
        };
        final reason = 'seed $seed, step $step';
        expect(near.containsAll(built), isTrue, reason: '$reason: $built');
        for (final (n, list) in lists.indexed) {
          final shown = list.geometry!.paintExtent > 0;
          final (leading, _) = list.debugActiveChains;
          if (!shown && leading.isNotEmpty) {
            expect(leading[0], -1, reason: '$reason, list $n');
          }
        }
        built.clear();
        controller.jumpTo(
          random.nextDouble() * controller.position.maxScrollExtent,
        );
        await tester.pump();
      }
      await tester.pumpWidget(const SizedBox());
    }
  });
}
