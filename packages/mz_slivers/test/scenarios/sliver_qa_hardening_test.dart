import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show PictureRecorder;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/data/mz_sliver_index.dart';
import 'package:mz_slivers/src/layout/item_extents.dart';
import 'package:mz_slivers/src/layout/item_places.dart';
import 'package:mz_slivers/src/render/layout_transition.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';
import 'package:mz_slivers/src/reorder/drop_geometry.dart';

import '../support/leak_probes.dart';
import '../support/test_rows.dart';

final class _BadUniformDelegate extends MzSliverChildDelegate {
  const _BadUniformDelegate(this._extent);
  final double _extent;

  @override
  int get childCount => 5;

  @override
  bool get uniformItems => true;

  @override
  double? get itemExtent => _extent;

  @override
  Widget build(BuildContext context, int index) => const SizedBox.shrink();
}

final class _LosingPixelsOffset extends ViewportOffset {
  bool _hasPixels = true;
  double _pixels = 0;

  @override
  bool get hasPixels => _hasPixels;

  @override
  double get pixels => _pixels;

  @override
  bool applyViewportDimension(double viewportDimension) => true;

  @override
  bool applyContentDimensions(double minScrollExtent, double maxScrollExtent) =>
      true;

  @override
  void correctBy(double correction) => _pixels += correction;

  @override
  Future<void> animateTo(
    double to, {
    required Duration duration,
    required Curve curve,
  }) async {
    _hasPixels = false;
  }

  @override
  void jumpTo(double pixels) => _pixels = pixels;

  @override
  ScrollDirection get userScrollDirection => ScrollDirection.idle;

  @override
  bool get allowImplicitScrolling => false;
}

void main() {
  group('Data layer hardening', () {
    test(
      'MzSliverChildBuilderDelegate.structureChanged detects section builders',
      () {
        const version = Object();
        final base = MzSliverChildBuilderDelegate(
          childCount: 10,
          dataVersion: version,
          itemKindBuilder: (i) => i == 0
              ? const MzSliverItemKind.header(level: 0)
              : MzSliverItemKind.item,
          builder: (_, i) => Text('$i'),
        );
        final withSection = MzSliverChildBuilderDelegate(
          childCount: 10,
          dataVersion: version,
          itemKindBuilder: (i) => i == 0
              ? const MzSliverItemKind.header(level: 0)
              : MzSliverItemKind.item,
          itemSectionBuilder: (i) => i == 0 ? -1 : 0,
          builder: (_, i) => Text('$i'),
        );
        final withSectionEnd = MzSliverChildBuilderDelegate(
          childCount: 10,
          dataVersion: version,
          itemKindBuilder: (i) => i == 0
              ? const MzSliverItemKind.header(level: 0)
              : MzSliverItemKind.item,
          itemSectionBuilder: (i) => i == 0 ? -1 : 0,
          itemSectionEndBuilder: (_) => -1,
          builder: (_, i) => Text('$i'),
        );

        expect(withSection.structureChanged(base), isTrue);
        expect(base.structureChanged(withSection), isTrue);
        expect(withSectionEnd.structureChanged(withSection), isTrue);
        expect(withSection.structureChanged(withSectionEnd), isTrue);
      },
    );

    test(
      'MzSliverChildListDelegate.sectionEndOf returns own index for top-level '
      'footer',
      () {
        final delegate = MzSliverChildListDelegate(const [
          Text('item 0'),
          MzSliverFooter(child: Text('top footer')),
        ]);
        expect(delegate.kindOf(1).isFooter, isTrue);
        expect(delegate.sectionOf(1), -1);
        expect(delegate.sectionEndOf(1), 1);
      },
    );

    test(
      'MzSliverIndex.of validates itemExtent on custom uniformItems delegate',
      () {
        for (final bad in [-1.0, double.nan, double.infinity]) {
          expect(
            () => MzSliverIndex.of(_BadUniformDelegate(bad)),
            throwsAssertionError,
          );
        }
      },
    );

    test('MzSliverIndex.readItems asserts cleanly if sectionOf points to plain '
        'item', () {
      final unread = MzSliverIndex.unread(5);
      expect(
        () => unread.readItems(
          3,
          3,
          kindOf: (_) => MzSliverItemKind.item,
          extentOf: (_) => 40,
          // Invalid hint: item 1 is a plain item, not a header.
          sectionOf: (i) => i == 3 ? 1 : -1,
        ),
        throwsAssertionError,
      );
    });
  });

  group('Layout & geometry hardening', () {
    test('MzItemExtents.lastIntersecting & firstIntersecting handle '
        'single-column absorbed slack within placed items', () {
      final store = MzItemExtents()..ensureSized(10);
      // Simulate masonry offsets where item 4 (already placed) was pulled up
      // to 110 below item 3 (at 150) by single-column absorption (slack 60).
      final offsets = <double>[0, 40, 80, 150, 110, 200, 240, 280, 320, 360];
      for (var i = 0; i < 10; i++) {
        store.offsetStore[i] = offsets[i];
        store.extents[i] = 40;
      }
      store.noteOffsetSlack(60);

      expect(store.lastIntersecting(120, 10), 4);
      expect(store.firstIntersecting(120, 10, monotonic: false), 3);
    });

    testWidgets(
      'visibleRange returns null when leading padding pushes all items '
      'below viewport or when crossAxisExtent is 0 in grid',
      (tester) async {
        final listKey = GlobalKey<MzSliverState>();
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 300,
                height: 200,
                child: CustomScrollView(
                  slivers: [
                    MzSliver.builder(
                      key: listKey,
                      itemCount: 10,
                      itemExtent: 40,
                      layout: const MzListLayout(
                        padding: EdgeInsets.only(top: 500),
                      ),
                      itemBuilder: (_, i) => Text('p$i'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        expect(listKey.currentState!.visibleRange(), isNull);

        final gridKey = GlobalKey<MzSliverState>();
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 0,
                height: 200,
                child: CustomScrollView(
                  slivers: [
                    MzSliver.builder(
                      key: gridKey,
                      itemCount: 10,
                      layout: MzGridLayout.count(crossAxisCount: 2),
                      itemBuilder: (_, i) => Text('g$i'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        expect(gridKey.currentState!.visibleRange(), isNull);
      },
    );

    testWidgets(
      'layoutTransition cleared to null after capture does not start ticker',
      (tester) async {
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: SizedBox(
              width: 300,
              height: 300,
              child: CustomScrollView(
                slivers: [
                  MzSliver.builder(
                    itemCount: 20,
                    layoutTransition: const AnimationStyle(
                      duration: Duration(milliseconds: 300),
                    ),
                    itemBuilder: (_, i) =>
                        SizedBox(height: 40, child: Text('$i')),
                  ),
                ],
              ),
            ),
          ),
        );
        final render = tester.renderObject<RenderMzSliver>(
          find.byType(MzSliver),
        );
        final transition = MzLayoutTransition(render)
          ..configure(const Duration(milliseconds: 300), Curves.easeInOut)
          ..capture();
        addTearDown(transition.dispose);
        // Disable transition after capture() and before start(): must cancel
        // the pending capture instead of launching a ticker with null duration.
        transition.configure(null, Curves.easeInOut);
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: SizedBox(
              width: 300,
              height: 300,
              child: CustomScrollView(
                slivers: [
                  MzSliver.builder(
                    itemCount: 20,
                    layout: MzGridLayout.count(crossAxisCount: 2),
                    itemBuilder: (_, i) =>
                        SizedBox(height: 40, child: Text('$i')),
                  ),
                ],
              ),
            ),
          ),
        );
        transition.start();
        expect(transition.active, isFalse);
      },
    );

    testWidgets(
      'eager zero-extent prefix before visible items caps treeGuides & '
      'skeleton paint work',
      (tester) async {
        var treeReads = 0;
        await tester.pumpWidget(
          MaterialApp(
            home: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 300,
                height: 200,
                child: CustomScrollView(
                  scrollCacheExtent: const ScrollCacheExtent.pixels(0),
                  slivers: [
                    MzSliver.builder(
                      itemCount: 5000,
                      skeleton: const MzSliverSkeleton(),
                      treeInfoBuilder: (i) {
                        treeReads++;
                        return const MzTreeItemInfo(depth: 1);
                      },
                      treeGuides: const MzTreeGuides.rail(indent: 16),
                      itemExtentBuilder: (i) => i < 4990 ? 0.0 : 40.0,
                      itemBuilder: (_, i) => SizedBox(
                        height: i < 4990 ? 0.0 : 40.0,
                        child: Text('$i'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        // Must cap zero-extent run instead of scanning 4,995 items per paint!
        expect(treeReads, lessThan(300));
      },
    );
  });

  group('Reveal & maxAnimatedViewports hardening', () {
    testWidgets(
      'revealIndex & ensureVisible reject negative duration and release-mode '
      'non-finite alignment cannot corrupt scroll position to NaN',
      (tester) async {
        final key = GlobalKey<MzSliverState>();
        final controller = ScrollController();
        addTearDown(controller.dispose);
        BuildContext? row0Ctx;

        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: SizedBox(
              width: 300,
              height: 300,
              child: CustomScrollView(
                controller: controller,
                slivers: [
                  MzSliver.builder(
                    key: key,
                    itemCount: 100,
                    itemExtent: 50,
                    itemBuilder: (ctx, i) {
                      if (i == 0) row0Ctx = ctx;
                      return Text('r$i');
                    },
                  ),
                ],
              ),
            ),
          ),
        );

        expect(
          () => key.currentState!.revealIndex(
            50,
            duration: const Duration(milliseconds: -10),
          ),
          throwsAssertionError,
        );
        expect(
          () => key.currentState!.ensureVisible(
            row0Ctx!,
            duration: const Duration(milliseconds: -10),
          ),
          throwsAssertionError,
        );

        // Simulate release mode (calling RenderMzSliver.revealItem directly
        // bypassing MzSliverState debug asserts) with non-finite alignment.
        final render = tester.renderObject<RenderMzSliver>(
          find.byType(MzSliver),
        );
        final f = render.revealItem(50, alignment: double.nan);
        await tester.pumpAndSettle();
        await f;
        expect(controller.offset.isFinite, isTrue);

        final fInf = render.revealItem(50, alignment: double.infinity);
        await tester.pumpAndSettle();
        await fInf;
        expect(controller.offset.isFinite, isTrue);
      },
    );

    testWidgets(
      'unmounting sliver mid-reveal animation with maxAnimatedViewports does '
      'not throw or leak',
      (tester) async {
        final key = GlobalKey<MzSliverState>();
        final controller = ScrollController();
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: SizedBox(
              width: 300,
              height: 300,
              child: CustomScrollView(
                controller: controller,
                slivers: [
                  MzSliver.builder(
                    key: key,
                    itemCount: 2000,
                    itemExtent: 50,
                    itemBuilder: (_, i) => Text('u$i'),
                  ),
                ],
              ),
            ),
          ),
        );

        final future = key.currentState!.revealIndex(
          1500,
          duration: const Duration(milliseconds: 400),
          maxAnimatedViewports: 2,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        // Unmount mid-animation!
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await future;
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'animated reveal completes cleanly if ViewportOffset loses hasPixels '
      'before animation finishes',
      (tester) async {
        final offset = _LosingPixelsOffset();
        addTearDown(offset.dispose);
        final key = GlobalKey<MzSliverState>();

        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: SizedBox(
              width: 300,
              height: 200,
              child: Viewport(
                offset: offset,
                slivers: [
                  MzSliver.builder(
                    key: key,
                    itemCount: 100,
                    itemExtent: 40,
                    itemBuilder: (_, i) => Text('lp$i'),
                  ),
                ],
              ),
            ),
          ),
        );

        var completed = false;
        unawaited(
          key.currentState!
              .revealIndex(50, duration: const Duration(milliseconds: 100))
              .then((_) => completed = true),
        );
        await tester.pumpAndSettle();
        expect(completed, isTrue);
      },
    );
  });

  group('Tree guides & item reuse hardening', () {
    testWidgets(
      'treeGuides does not invoke onGuideTap with out-of-bounds index when '
      'data shrinks between pointer down and pointer up',
      (tester) async {
        final taps = <(int, int)>[];
        var count = 10;
        Widget build() => MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              height: 400,
              child: CustomScrollView(
                slivers: [
                  MzSliver.builder(
                    itemCount: count,
                    itemExtent: 40,
                    treeInfoBuilder: (i) => const MzTreeItemInfo(depth: 1),
                    treeGuides: MzTreeGuides.rail(
                      indent: 24,
                      onGuideTap: (index, level) => taps.add((index, level)),
                    ),
                    itemBuilder: (_, i) => Text('t$i'),
                  ),
                ],
              ),
            ),
          ),
        );

        await tester.pumpWidget(build());
        // Row 8 is at y = 8 * 40 + 20 = 340, rail level 0 at x = 12.
        final gesture = await tester.startGesture(
          const Offset(12, 340),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        // Shrink list to 2 items BEFORE pointer up!
        count = 2;
        await tester.pumpWidget(build());
        await gesture.up();
        await tester.pumpAndSettle();
        expect(taps, isEmpty);
      },
    );

    testWidgets(
      'itemReuse evicts stale pooled keys when rotating keys fill the pool',
      (tester) async {
        Widget host(int batch) => MaterialApp(
          home: Scaffold(
            body: CustomScrollView(
              scrollCacheExtent: const ScrollCacheExtent.pixels(0),
              slivers: [
                MzSliver(
                  itemReuse: MzSliverItemReuse(
                    maxPooled: 4,
                    reuseKeyOf: (i) => 'k-$batch-$i',
                  ),
                  delegate: testIndexed(
                    itemCount: 10,
                    idAt: (i) => 'r-$batch-$i',
                    extentAt: (_) => 40,
                    itemBuilder: (_, i) =>
                        SizedBox(height: 40, child: Text('r-$batch-$i')),
                    dataVersion: batch,
                  ),
                ),
              ],
            ),
          ),
        );

        await tester.pumpWidget(host(0));
        final firstBatch = weakAll(
          tester.renderObjectList(find.textContaining('r-0-')),
        );
        expect(firstBatch, isNotEmpty);
        for (var b = 1; b <= 3; b++) {
          await tester.pumpWidget(host(b));
          await tester.pumpAndSettle();
        }
        // Batch 0 rows must NOT stay wedged in the pool forever while sliver
        // stays mounted!
        await expectFreed(tester, firstBatch);
      },
    );
  });

  group('Extreme constraints, compositions & fuzz equivalence', () {
    testWidgets(
      'extreme constraints (0px height, 0px/1px width, padding > width) '
      'across list, grid, masonry with pins and decorations',
      (tester) async {
        for (final size in const [
          Size(300, 0),
          Size(0, 300),
          Size(1, 300),
          Size.zero,
        ]) {
          for (final layout in <MzSliverLayout>[
            const MzListLayout(
              padding: EdgeInsets.all(24),
              spacing: 6,
              divider: MzSliverDivider(color: Colors.black12, indent: 12),
            ),
            MzGridLayout.count(
              crossAxisCount: 3,
              mainAxisSpacing: 4,
              crossAxisSpacing: 4,
              padding: const EdgeInsets.all(24),
            ),
            MzMasonryLayout.count(
              crossAxisCount: 3,
              mainAxisSpacing: 4,
              crossAxisSpacing: 4,
              padding: const EdgeInsets.all(24),
            ),
          ]) {
            await tester.pumpWidget(
              MaterialApp(
                home: Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: size.width,
                    height: size.height,
                    child: CustomScrollView(
                      slivers: [
                        MzSliver.builder(
                          itemCount: 30,
                          layout: layout,
                          sectionSpacing: const MzSectionSpacing(
                            before: 8,
                            afterHeader: 4,
                            beforeFooter: 4,
                            after: 8,
                          ),
                          sectionDecoration: const MzSectionDecoration(
                            decoration: BoxDecoration(
                              color: Colors.black12,
                              borderRadius: BorderRadius.all(
                                Radius.circular(8),
                              ),
                            ),
                            followsPin: true,
                          ),
                          itemKindBuilder: (i) => switch (i % 10) {
                            0 => const MzSliverItemKind.header(level: 0),
                            3 => const MzSliverItemKind.header(level: 1),
                            9 => const MzSliverItemKind.footer(level: 0),
                            _ => MzSliverItemKind.item,
                          },
                          itemBuilder: (_, i) => SizedBox(
                            height: 24 + (i % 4) * 10,
                            child: Text('x$i'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
            expect(tester.takeException(), isNull);
          }
        }
      },
    );

    testWidgets('composes cleanly inside SliverConstrainedCrossAxis, '
        'SliverCrossAxisGroup, SliverMainAxisGroup, NestedScrollView, and '
        'shrinkWrap', (tester) async {
      final keyMain = GlobalKey<MzSliverState>();
      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox(
            width: 400,
            height: 400,
            child: CustomScrollView(
              slivers: [
                SliverConstrainedCrossAxis(
                  maxExtent: 200,
                  sliver: MzSliver.builder(
                    itemCount: 20,
                    itemExtent: 30,
                    itemKindBuilder: (i) => i == 0
                        ? const MzSliverItemKind.header(level: 0)
                        : MzSliverItemKind.item,
                    itemBuilder: (_, i) => Text('c$i'),
                  ),
                ),
                SliverCrossAxisGroup(
                  slivers: [
                    SliverCrossAxisExpanded(
                      flex: 1,
                      sliver: MzSliver.builder(
                        itemCount: 15,
                        itemExtent: 32,
                        itemBuilder: (_, i) => Text('l$i'),
                      ),
                    ),
                    SliverCrossAxisExpanded(
                      flex: 1,
                      sliver: MzSliver.builder(
                        itemCount: 15,
                        layout: MzGridLayout.count(crossAxisCount: 2),
                        itemBuilder: (_, i) => Text('r$i'),
                      ),
                    ),
                  ],
                ),
                SliverMainAxisGroup(
                  slivers: [
                    MzSliver.builder(
                      key: keyMain,
                      itemCount: 25,
                      itemExtent: 36,
                      itemKindBuilder: (i) => i == 0
                          ? const MzSliverItemKind.header(level: 0)
                          : i == 24
                          ? const MzSliverItemKind.footer(level: 0)
                          : MzSliverItemKind.item,
                      itemBuilder: (_, i) => Text('m$i'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
      final f = keyMain.currentState!.revealIndex(20);
      await tester.pumpAndSettle();
      await f;
      expect(find.text('m20'), findsOneWidget);

      // shrinkWrap
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              height: 300,
              child: CustomScrollView(
                shrinkWrap: true,
                slivers: [
                  MzSliver.builder(
                    itemCount: 6,
                    itemExtent: 30,
                    itemKindBuilder: (i) => i == 0
                        ? const MzSliverItemKind.header(level: 0)
                        : MzSliverItemKind.item,
                    itemBuilder: (_, i) => Text('sw$i'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      expect(find.text('sw5'), findsOneWidget);

      // NestedScrollView with overlap absorber/injector
      final innerKey = GlobalKey<MzSliverState>();
      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox(
            width: 320,
            height: 400,
            child: NestedScrollView(
              headerSliverBuilder: (context, innerScrolled) => [
                SliverOverlapAbsorber(
                  handle: NestedScrollView.sliverOverlapAbsorberHandleFor(
                    context,
                  ),
                  sliver: const SliverAppBar(
                    pinned: true,
                    expandedHeight: 120,
                    title: Text('Nested'),
                  ),
                ),
              ],
              body: Builder(
                builder: (context) => CustomScrollView(
                  slivers: [
                    SliverOverlapInjector(
                      handle: NestedScrollView.sliverOverlapAbsorberHandleFor(
                        context,
                      ),
                    ),
                    MzSliver.builder(
                      key: innerKey,
                      itemCount: 40,
                      itemExtent: 44,
                      itemKindBuilder: (i) => i % 10 == 0
                          ? const MzSliverItemKind.header(level: 0)
                          : MzSliverItemKind.item,
                      itemBuilder: (_, i) => Text('n$i'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      final fn = innerKey.currentState!.revealIndex(25, alignment: 0);
      await tester.pumpAndSettle();
      await fn;
      expect(find.text('n25'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      '100k -> 0 -> 100k mid-scroll shrink, reverse toggle, all 4 '
      'AxisDirections + RTL + 2.0x textScale + tiny viewport pinned overlap',
      (tester) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        var count = 100000;
        var reverse = false;
        var version = 0;

        Widget buildLarge() => MaterialApp(
          home: SizedBox(
            width: 320,
            height: 400,
            child: CustomScrollView(
              controller: controller,
              reverse: reverse,
              slivers: [
                MzSliver.builder(
                  itemCount: count,
                  dataVersion: version,
                  itemExtent: 40,
                  itemKindBuilder: (i) => i % 50 == 0
                      ? const MzSliverItemKind.header(level: 0)
                      : MzSliverItemKind.item,
                  itemSectionBuilder: (i) => i % 50 == 0 ? -1 : (i ~/ 50) * 50,
                  itemBuilder: (_, i) => Text('big$i'),
                ),
              ],
            ),
          ),
        );

        await tester.pumpWidget(buildLarge());
        controller.jumpTo(2000000);
        await tester.pump();
        expect(tester.takeException(), isNull);

        // Shrink 100k -> 0 mid-scroll!
        count = 0;
        version++;
        await tester.pumpWidget(buildLarge());
        await tester.pumpAndSettle();
        expect(controller.offset, 0);

        // Grow 0 -> 100k and toggle reverse!
        count = 100000;
        reverse = true;
        version++;
        await tester.pumpWidget(buildLarge());
        controller.jumpTo(500000);
        await tester.pump();
        expect(tester.takeException(), isNull);

        // All 4 AxisDirections + RTL + 2.0x textScale + viewport smaller than
        // sum of 3 pinned headers (120px) + 2 pinned footers (80px) in 90px!
        for (final dir in AxisDirection.values) {
          final vertical = dir == AxisDirection.down || dir == AxisDirection.up;
          final rev = dir == AxisDirection.up || dir == AxisDirection.left;
          final c = ScrollController();
          addTearDown(c.dispose);
          final k = GlobalKey<MzSliverState>();
          await tester.pumpWidget(
            MaterialApp(
              home: MediaQuery(
                data: const MediaQueryData(textScaler: TextScaler.linear(2)),
                child: Directionality(
                  textDirection: TextDirection.rtl,
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: SizedBox(
                      width: vertical ? 240 : 90,
                      height: vertical ? 90 : 240,
                      child: CustomScrollView(
                        controller: c,
                        scrollDirection: vertical
                            ? Axis.vertical
                            : Axis.horizontal,
                        reverse: rev,
                        slivers: [
                          MzSliver.builder(
                            key: k,
                            itemCount: 30,
                            itemExtent: 40,
                            sectionDecoration: const MzSectionDecoration(
                              decoration: BoxDecoration(color: Colors.black12),
                              followsPin: true,
                            ),
                            sectionSpacing: const MzSectionSpacing(
                              before: 6,
                              afterHeader: 4,
                              beforeFooter: 4,
                              after: 6,
                            ),
                            itemKindBuilder: (i) => switch (i) {
                              0 => const MzSliverItemKind.header(level: 0),
                              1 => const MzSliverItemKind.header(level: 1),
                              2 => const MzSliverItemKind.header(level: 2),
                              28 => const MzSliverItemKind.footer(level: 1),
                              29 => const MzSliverItemKind.footer(level: 0),
                              _ => MzSliverItemKind.item,
                            },
                            itemBuilder: (_, i) => SizedBox(
                              width: 40,
                              height: 40,
                              child: Text('d$i'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          c.jumpTo(400);
          await tester.pump();
          c.jumpTo(100);
          await tester.pump();
          final fr = k.currentState!.revealIndex(
            20,
            duration: const Duration(milliseconds: 120),
            maxAnimatedViewports: 1.5,
          );
          await tester.pumpAndSettle();
          await fr;
          expect(c.offset.isFinite, isTrue);
          expect(tester.takeException(), isNull);
        }
      },
    );

    test(
      'randomized fuzz: MzSliverIndex lazy readItems matches eager compile',
      () {
        final rng = math.Random(42);
        for (var trial = 0; trial < 40; trial++) {
          final n = 1 + rng.nextInt(80);
          final kinds = <MzSliverItemKind>[];
          final extents = <double?>[];
          final stack = <int>[];
          final sections = List<int>.filled(n, -1);
          final footers = List<int>.filled(n, -1);
          for (var i = 0; i < n; i++) {
            final roll = rng.nextInt(10);
            if (roll == 0) {
              final lvl = rng.nextInt(4);
              final pinned = rng.nextBool();
              kinds.add(MzSliverItemKind.header(level: lvl, pinned: pinned));
              while (stack.isNotEmpty && kinds[stack.last].level! >= lvl) {
                stack.removeLast();
              }
              sections[i] = stack.isEmpty ? -1 : stack.last;
              stack.add(i);
            } else if (roll == 1 && stack.isNotEmpty) {
              final targetLvl = kinds[stack.last].level!;
              final pinned = kinds[stack.last].pinned && rng.nextBool();
              kinds.add(
                MzSliverItemKind.footer(level: targetLvl, pinned: pinned),
              );
              final sec = stack.removeLast();
              sections[i] = sec;
              footers[sec] = i;
              footers[i] = i;
            } else {
              kinds.add(MzSliverItemKind.item);
              sections[i] = stack.isEmpty ? -1 : stack.last;
            }
            extents.add(
              rng.nextBool() ? (10 + rng.nextInt(60)).toDouble() : null,
            );
          }

          final eager = MzSliverIndex.of(
            MzSliverChildBuilderDelegate(
              childCount: n,
              itemKindBuilder: (i) => kinds[i],
              itemExtentBuilder: (i) => extents[i],
              builder: (_, _) => const SizedBox.shrink(),
            ),
          );

          var lazy = MzSliverIndex.unread(n);
          // Read random windows until all items are read.
          for (var step = 0; step < 25; step++) {
            final a = rng.nextInt(n);
            final b = math.min(n - 1, a + rng.nextInt(15));
            final res = lazy.readItems(
              a,
              b,
              kindOf: (i) => kinds[i],
              extentOf: (i) => extents[i],
              sectionOf: (i) => sections[i],
              sectionEndOf: (i) {
                final sec = kinds[i].isHeader ? i : sections[i];
                if (kinds[i].isFooter) return i;
                return sec >= 0 ? footers[sec] : -1;
              },
            );
            if (res != null) lazy = res.index;
          }
          final finalRes = lazy.readItems(
            0,
            n - 1,
            kindOf: (i) => kinds[i],
            extentOf: (i) => extents[i],
            sectionOf: (i) => sections[i],
            sectionEndOf: (i) {
              final sec = kinds[i].isHeader ? i : sections[i];
              if (kinds[i].isFooter) return i;
              return sec >= 0 ? footers[sec] : -1;
            },
          );
          if (finalRes != null) lazy = finalRes.index;

          expect(lazy.hasUnread, isFalse);
          for (var i = 0; i < n; i++) {
            expect(lazy.flagsAt(i), eager.flagsAt(i), reason: 't=$trial i=$i');
            expect(
              lazy.sectionParentAt(i),
              eager.sectionParentAt(i),
              reason: 't=$trial i=$i',
            );
            expect(
              lazy.pinParentAt(i),
              eager.pinParentAt(i),
              reason: 't=$trial i=$i',
            );
            expect(
              lazy.anchorOfFooter?[i],
              eager.anchorOfFooter?[i],
              reason: 't=$trial i=$i',
            );
            final le = lazy.declaredExtentAt(i);
            final ee = eager.declaredExtentAt(i);
            expect(le, ee, reason: 't=$trial i=$i');
          }
        }
      },
    );

    test('randomized fuzz: MzItemPlaces.splice matches fresh layOut across '
        'incremental unread index reads', () {
      final rng = math.Random(99);
      const pad = (lead: 8.0, trail: 12.0, start: 6.0, cross: 12.0);
      const n = 50;
      final kinds = List<MzSliverItemKind>.generate(
        n,
        (i) => i % 9 == 0
            ? const MzSliverItemKind.header(level: 0)
            : MzSliverItemKind.item,
      );
      final extents = List<double?>.generate(
        n,
        (_) => rng.nextBool() ? (20 + rng.nextInt(50)).toDouble() : null,
      );

      var idx = MzSliverIndex.unread(n);
      final splicedStore = MzItemExtents()
        ..index = idx
        ..estimates.setAll(0, [40, 48, 36, 48])
        ..ensureSized(n);
      double readExtent(MzSliverIndex cur, int i) =>
          cur.declaredExtentAt(i) ?? 40.0;

      final spliced = MzItemPlaces(splicedStore)
        ..layOut(
          (i) => readExtent(idx, i),
          (i) => idx.flagsAt(i) != 0,
          pad: pad,
          spacing: 4,
          cellCross: 288,
          crossExtent: 300,
        );

      for (var step = 0; step < 30; step++) {
        final from = rng.nextInt(n);
        final to = math.min(n - 1, from + rng.nextInt(8));
        final res = idx.readItems(
          from,
          to,
          kindOf: (i) => kinds[i],
          extentOf: (i) => extents[i],
          sectionOf: (i) => i % 9 == 0 ? -1 : (i ~/ 9) * 9,
        );
        if (res == null) continue;
        idx = res.index;
        splicedStore.index = idx;
        spliced.splice(idx, res.start, res.end, const <int>[]);

        final freshStore = MzItemExtents()
          ..index = idx
          ..estimates.setAll(0, [40, 48, 36, 48])
          ..ensureSized(n);
        final fresh = MzItemPlaces(freshStore)
          ..layOut(
            (i) => readExtent(idx, i),
            (i) => idx.flagsAt(i) != 0,
            pad: pad,
            spacing: 4,
            cellCross: 288,
            crossExtent: 300,
          );

        expect(
          spliced.totalExtent,
          moreOrLessEquals(fresh.totalExtent, epsilon: 1e-6),
          reason: 'step=$step',
        );
        for (var i = 0; i < n; i++) {
          expect(
            spliced.offsetOf(i),
            moreOrLessEquals(fresh.offsetOf(i), epsilon: 1e-6),
            reason: 'step=$step i=$i',
          );
          expect(
            spliced.extentAt(i),
            moreOrLessEquals(fresh.extentAt(i), epsilon: 1e-6),
            reason: 'step=$step i=$i',
          );
        }
      }
    });

    testWidgets(
      'revealIndex overlapping calls, invalid/fractional maxAnimatedViewports, '
      'and data shrink mid-animation',
      (tester) async {
        final key = GlobalKey<MzSliverState>();
        final controller = ScrollController();
        addTearDown(controller.dispose);
        var count = 500;
        var version = 0;

        Widget build() => MaterialApp(
          home: SizedBox(
            width: 300,
            height: 300,
            child: CustomScrollView(
              controller: controller,
              slivers: [
                MzSliver.builder(
                  key: key,
                  itemCount: count,
                  dataVersion: version,
                  layout: MzMasonryLayout.count(crossAxisCount: 2),
                  itemBuilder: (_, i) =>
                      SizedBox(height: 30 + (i % 7) * 15, child: Text('m$i')),
                ),
              ],
            ),
          ),
        );

        await tester.pumpWidget(build());
        for (final bad in [0.0, -1.0, double.nan, double.infinity]) {
          expect(
            () => key.currentState!.revealIndex(
              100,
              duration: const Duration(milliseconds: 200),
              maxAnimatedViewports: bad,
            ),
            throwsAssertionError,
          );
        }

        // Overlapping animated reveals with fractional maxAnimatedViewports.
        final f1 = key.currentState!.revealIndex(
          400,
          duration: const Duration(milliseconds: 300),
          maxAnimatedViewports: 0.5,
        );
        await tester.pump(const Duration(milliseconds: 50));
        final f2 = key.currentState!.revealIndex(
          250,
          duration: const Duration(milliseconds: 200),
          maxAnimatedViewports: 0.75,
        );
        await tester.pumpAndSettle();
        await Future.wait([f1, f2]);
        expect(find.text('m250'), findsOneWidget);

        // Shrink data past reveal target mid-animation!
        final f3 = key.currentState!.revealIndex(
          450,
          duration: const Duration(milliseconds: 300),
          maxAnimatedViewports: 1,
        );
        await tester.pump(const Duration(milliseconds: 50));
        count = 10;
        version++;
        await tester.pumpWidget(build());
        await tester.pumpAndSettle();
        await f3;
        expect(controller.offset.isFinite, isTrue);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Reorder hardening (Attack Vector 3)', () {
    testWidgets(
      'shrinking data mid-drag with inline canDropTo/rangeOf closures does '
      'not throw RangeError during didUpdateWidget',
      (tester) async {
        var items = List<String>.generate(10, (i) => 'item-$i');
        var version = 0;
        final key = GlobalKey<MzSliverState>();
        late StateSetter setOuterState;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  setOuterState = setState;
                  return SizedBox(
                    width: 300,
                    height: 500,
                    child: CustomScrollView(
                      slivers: [
                        MzSliver.builder(
                          key: key,
                          itemCount: items.length,
                          dataVersion: version,
                          itemExtent: 40,
                          reorder: MzReorderConfig(
                            rangeOf: (i) {
                              // Accesses items[i] — throws RangeError if called
                              // with stale index 7 after shrink to 3!
                              final _ = items[i];
                              return (0, items.length);
                            },
                            canDropTo: (drop) {
                              final _ = items[drop.fromIndex];
                              return true;
                            },
                            onReorder: (_) {},
                          ),
                          itemBuilder: (_, i) => MzDragHandle(
                            key: ValueKey(items[i]),
                            child: Text(items[i]),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        );

        final gesture = await tester.startGesture(
          tester.getCenter(find.text('item-7')),
        );
        await tester.pump();
        await gesture.moveBy(const Offset(0, -80));
        await tester.pump();
        expect(key.currentState!.isDragging, isTrue);

        // Shrink list to 3 items mid-drag!
        setOuterState(() {
          items = items.sublist(0, 3);
          version++;
        });
        await tester.pumpAndSettle();
        await gesture.up();
        await tester.pumpAndSettle();
        expect(key.currentState!.isDragging, isFalse);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'exception in onReorderStart cleans up engine and allows subsequent drag',
      (tester) async {
        final key = GlobalKey<MzSliverState>();
        var shouldThrow = true;
        var reordered = false;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 300,
                height: 400,
                child: CustomScrollView(
                  slivers: [
                    MzSliver.builder(
                      key: key,
                      itemCount: 5,
                      itemExtent: 50,
                      reorder: MzReorderConfig(
                        onReorderStart: (_) {
                          if (shouldThrow) throw StateError('boom');
                        },
                        onReorder: (_) => reordered = true,
                      ),
                      itemBuilder: (_, i) => MzDragHandle(
                        key: ValueKey('e$i'),
                        child: Text('e$i'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        final g1 = await tester.startGesture(tester.getCenter(find.text('e0')));
        await tester.pump();
        await g1.moveBy(const Offset(0, 40));
        expect(tester.takeException(), isA<StateError>());
        await g1.up();
        await tester.pumpAndSettle();
        // Engine must NOT be permanently bricked in isDragging == true!
        expect(key.currentState!.isDragging, isFalse);

        shouldThrow = false;
        final g2 = await tester.startGesture(tester.getCenter(find.text('e0')));
        await tester.pump();
        await g2.moveBy(const Offset(0, 120));
        await tester.pump();
        expect(key.currentState!.isDragging, isTrue);
        await g2.up();
        await tester.pumpAndSettle();
        expect(reordered, isTrue);
      },
    );

    testWidgets(
      'dragBoundaryProvider throw or cancelReorder+throw in onReorderStart '
      'preserves original exception and cleans up cleanly',
      (tester) async {
        final key = GlobalKey<MzSliverState>();
        var mode = 0; // 0: boundary throws, 1: cancel+throw, 2: normal
        var reordered = false;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 300,
                height: 400,
                child: CustomScrollView(
                  slivers: [
                    MzSliver.builder(
                      key: key,
                      itemCount: 5,
                      itemExtent: 50,
                      reorder: MzReorderConfig(
                        dragBoundaryProvider: (_) {
                          if (mode == 0) throw StateError('boundary boom');
                          return null;
                        },
                        onReorderStart: (_) {
                          if (mode == 1) {
                            key.currentState!.cancelReorder();
                            throw StateError('cancel then boom');
                          }
                        },
                        onReorder: (_) => reordered = true,
                      ),
                      itemBuilder: (_, i) => MzDragHandle(
                        key: ValueKey('b$i'),
                        child: Text('b$i'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        // Repro A: dragBoundaryProvider throws before session is created.
        final g0 = await tester.startGesture(tester.getCenter(find.text('b0')));
        await tester.pump();
        await g0.moveBy(const Offset(0, 40));
        final err0 = tester.takeException();
        expect(err0, isA<StateError>());
        expect('$err0', contains('boundary boom'));
        await g0.up();
        await tester.pumpAndSettle();
        expect(key.currentState!.isDragging, isFalse);

        // Repro B: onReorderStart calls cancelReorder() then throws.
        mode = 1;
        final g1 = await tester.startGesture(tester.getCenter(find.text('b0')));
        await tester.pump();
        await g1.moveBy(const Offset(0, 40));
        final err1 = tester.takeException();
        expect(err1, isA<StateError>());
        expect('$err1', contains('cancel then boom'));
        await g1.up();
        await tester.pumpAndSettle();
        expect(key.currentState!.isDragging, isFalse);

        // Engine remains healthy for subsequent drag.
        mode = 2;
        final g2 = await tester.startGesture(tester.getCenter(find.text('b0')));
        await tester.pump();
        await g2.moveBy(const Offset(0, 120));
        await tester.pump();
        await g2.up();
        await tester.pumpAndSettle();
        expect(reordered, isTrue);
      },
    );

    testWidgets('exception in onReorder still fires paired onReorderEnd', (
      tester,
    ) async {
      final key = GlobalKey<MzSliverState>();
      var ended = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 300,
              height: 400,
              child: CustomScrollView(
                slivers: [
                  MzSliver.builder(
                    key: key,
                    itemCount: 5,
                    itemExtent: 50,
                    reorder: MzReorderConfig(
                      onReorder: (_) => throw StateError('drop boom'),
                      onReorderEnd: (_) => ended = true,
                    ),
                    itemBuilder: (_, i) => Text('r$i'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      expect(() => key.currentState!.moveItem(0, 3), throwsStateError);
      expect(ended, isTrue);
    });

    testWidgets(
      '1-D to 2-D layout swap while hovering allowDropInto with setState in '
      'onReorderUpdate does not throw setState-during-build',
      (tester) async {
        final key = GlobalKey<MzSliverState>();
        var grid = false;
        late StateSetter setOuterState;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  setOuterState = setState;
                  return SizedBox(
                    width: 300,
                    height: 400,
                    child: CustomScrollView(
                      slivers: [
                        MzSliver.builder(
                          key: key,
                          itemCount: 6,
                          layout: grid
                              ? MzGridLayout.count(crossAxisCount: 2)
                              : const MzListLayout(itemExtent: 60),
                          reorder: MzReorderConfig(
                            allowDropInto: true,
                            onReorderUpdate: (_) => setState(() {}),
                            onReorder: (_) {},
                          ),
                          itemBuilder: (_, i) => MzDragHandle(
                            key: ValueKey('g$i'),
                            child: SizedBox(height: 60, child: Text('g$i')),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        );

        final gesture = await tester.startGesture(
          tester.getCenter(find.text('g0')),
        );
        await tester.pump();
        // Move directly over center of g2 to trigger drop-into.
        await gesture.moveTo(tester.getCenter(find.text('g2')));
        await tester.pump();
        expect(key.currentState!.currentDrop?.intoIndex, 2);

        // Swap to 2-D grid while hovering drop-into!
        setOuterState(() => grid = true);
        await tester.pump();
        await gesture.up();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'semanticIndexCallback receives non-null index on first build with '
      'reorder',
      (tester) async {
        final handle = tester.ensureSemantics();
        try {
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: SizedBox(
                  width: 300,
                  height: 300,
                  child: CustomScrollView(
                    slivers: [
                      MzSliver.builder(
                        itemCount: 4,
                        itemExtent: 50,
                        semanticIndexCallback: (_, index) => index + 10,
                        reorder: MzReorderConfig(onReorder: (_) {}),
                        itemBuilder: (_, i) => Text('sem$i'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );

          expect(
            [
              for (var i = 0; i < 4; i++)
                tester.getSemantics(find.text('sem$i')).indexInParent,
            ],
            [10, 11, 12, 13],
          );
        } finally {
          handle.dispose();
        }
      },
    );

    testWidgets(
      'pushing a ModalRoute mid-drag ends drag cleanly so Escape works on '
      'pushed route and drag does not hang',
      (tester) async {
        final key = GlobalKey<MzSliverState>();
        final navKey = GlobalKey<NavigatorState>();

        await tester.pumpWidget(
          MaterialApp(
            navigatorKey: navKey,
            home: Scaffold(
              body: SizedBox(
                width: 300,
                height: 400,
                child: CustomScrollView(
                  slivers: [
                    MzSliver.builder(
                      key: key,
                      itemCount: 5,
                      itemExtent: 50,
                      reorder: MzReorderConfig(onReorder: (_) {}),
                      itemBuilder: (_, i) => MzDragHandle(
                        key: ValueKey('m$i'),
                        child: Text('m$i'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        final g = await tester.startGesture(tester.getCenter(find.text('m0')));
        await tester.pump();
        await g.moveBy(const Offset(0, 60));
        await tester.pump();
        expect(key.currentState!.isDragging, isTrue);

        unawaited(
          navKey.currentState!.push(
            MaterialPageRoute<void>(
              builder: (_) => const Scaffold(body: Text('pushed')),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('pushed'), findsOneWidget);
        expect(key.currentState!.isDragging, isFalse);
        await g.up();
        await tester.pumpAndSettle();
      },
    );

    test(
      'MzDropGeometry.insertIndex prioritizes pinned footer over occluded cell',
      () {
        const probe = (
          source: 0,
          gap: 0,
          axis: Axis.vertical,
          reverse: false,
          twoAxis: true,
          pointer: Offset(50, 260),
          proxy: Rect.fromLTWH(20, 240, 60, 40),
        );
        final items = MzDropItems()
          ..add(1, 0, 240, 100, 40, accepts: true)
          ..add(5, 0, 240, 200, 40, pinned: true, accepts: true);
        // Pinned footer at index 5 paints over cell 1; drop must target 5 (+1),
        // not occluded cell 1 (+1=2).
        expect(MzDropGeometry.insertIndex(probe, items), 6);
      },
    );

    test('MzReorderConfig supports == and hashCode, and MzLineDropIndicator '
        'guards empty deflated rect and zero DPR', () {
      void onDrop(MzReorderDrop _) {}
      final a = MzReorderConfig(onReorder: onDrop);
      final b = MzReorderConfig(onReorder: onDrop);
      expect(a, b);
      expect(a.hashCode, b.hashCode);

      const indicator = MzLineDropIndicator(thickness: 10);
      // Must not throw or produce NaN on zero-height item or zero DPR.
      final recorder = PictureRecorder();
      final canvas = Canvas(recorder);
      indicator
        ..paint(
          canvas,
          const Rect.fromLTWH(0, 0, 100, 2),
          MzDropEdge.onto,
          AxisDirection.down,
        )
        ..paintAligned(
          canvas,
          const Rect.fromLTWH(0, 0, 100, 2),
          MzDropEdge.after,
          AxisDirection.down,
          0,
        );
      recorder.endRecording().dispose();
    });
  });

  group('Focus traversal & tree guides hardening (Attack Vector 5)', () {
    testWidgets(
      'arrow-up to offscreen zero-height focusable item does not hang in '
      'infinite markNeedsLayout loop',
      (tester) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        final nodes = List<FocusNode>.generate(
          20,
          (i) => FocusNode(debugLabel: 'z$i'),
        );
        addTearDown(() {
          for (final n in nodes) {
            n.dispose();
          }
        });

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 300,
                height: 200,
                child: CustomScrollView(
                  controller: controller,
                  scrollCacheExtent: const ScrollCacheExtent.pixels(0),
                  slivers: [
                    MzSliver.builder(
                      itemCount: 20,
                      focus: const MzSliverFocus(arrowKeyTraversal: true),
                      itemExtentBuilder: (i) => i == 0 ? 0.0 : 50.0,
                      itemBuilder: (_, i) => Focus(
                        focusNode: nodes[i],
                        child: SizedBox(
                          height: i == 0 ? 0.0 : 50.0,
                          child: i == 0 ? null : Text('z$i'),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        controller.jumpTo(50);
        await tester.pump();
        nodes[1].requestFocus();
        await tester.pump();
        // Press ArrowUp toward offscreen 0-height item 0 — must never hang!
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'ensureVisible on unmounted BuildContext returns cleanly without '
      'throwing',
      (tester) async {
        final key = GlobalKey<MzSliverState>();
        BuildContext? captured;
        await tester.pumpWidget(
          MaterialApp(
            home: CustomScrollView(
              slivers: [
                MzSliver.builder(
                  key: key,
                  itemCount: 5,
                  itemExtent: 40,
                  itemBuilder: (ctx, i) {
                    if (i == 4) captured = ctx;
                    return Text('u$i');
                  },
                ),
              ],
            ),
          ),
        );
        // Shrink so item 4 unmounts, leaving captured unmounted.
        await tester.pumpWidget(
          MaterialApp(
            home: CustomScrollView(
              slivers: [
                MzSliver.builder(
                  key: key,
                  itemCount: 2,
                  itemExtent: 40,
                  itemBuilder: (_, i) => Text('u$i'),
                ),
              ],
            ),
          ),
        );
        await key.currentState!.ensureVisible(captured!);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'unhandled arrow key at sliver boundary propagates to ancestor handler',
      (tester) async {
        var ancestorSawUp = false;
        final nodes = List<FocusNode>.generate(
          3,
          (i) => FocusNode(debugLabel: 'b$i'),
        );
        addTearDown(() {
          for (final n in nodes) {
            n.dispose();
          }
        });

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Focus(
                onKeyEvent: (_, event) {
                  if (event is KeyDownEvent &&
                      event.logicalKey == LogicalKeyboardKey.arrowUp) {
                    ancestorSawUp = true;
                    return KeyEventResult.handled;
                  }
                  return KeyEventResult.ignored;
                },
                child: CustomScrollView(
                  slivers: [
                    MzSliver.builder(
                      itemCount: 3,
                      itemExtent: 40,
                      focus: const MzSliverFocus(arrowKeyTraversal: true),
                      itemBuilder: (_, i) =>
                          Focus(focusNode: nodes[i], child: Text('b$i')),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        nodes[0].requestFocus();
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await tester.pump();
        expect(ancestorSawUp, isTrue);
      },
    );

    testWidgets(
      'treeGuides bidirectional glow with Curves.easeInBack does not throw '
      'or leak shaders, and dashed/computeBranchBits/lerp handle edge inputs',
      (tester) async {
        // 1. Overshooting curve in bidirectional glow must not throw.
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 300,
                height: 200,
                child: CustomScrollView(
                  slivers: [
                    MzSliver.builder(
                      itemCount: 4,
                      itemExtent: 40,
                      treeInfoBuilder: (i) =>
                          MzTreeItemInfo(depth: i == 0 ? 0 : 1),
                      treeGuides: const MzTreeGuides.solid(
                        activeIndex: 2,
                        highlight: MzTreeGuideHighlight(
                          direction: MzTreeGlowDirection.bidirectional,
                          curve: Curves.easeInBack,
                          blurRadius: 4,
                          duration: Duration(milliseconds: 200),
                        ),
                      ),
                      itemBuilder: (_, i) => Text('tg$i'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 30));
        expect(tester.takeException(), isNull);

        // 2. computeBranchBits guards undersized outBits, negative rangeStart,
        //    negative targetLevel.
        expect(
          MzTreeGuides.computeBranchBits(
            itemCount: 10,
            rangeStart: 0,
            rangeEnd: 5,
            outBits: List<int>.filled(2, 0),
            targetIndex: 4,
            targetLevel: null,
            style: MzTreeGuideStyle.solid,
            treeInfoAt: (_) => const MzTreeItemInfo(depth: 1),
          ),
          isNull,
        );
        expect(
          MzTreeGuides.computeBranchBits(
            itemCount: 10,
            rangeStart: 0,
            rangeEnd: 5,
            outBits: List<int>.filled(6, 0),
            targetIndex: 4,
            targetLevel: -1,
            style: MzTreeGuideStyle.solid,
            treeInfoAt: (_) => const MzTreeItemInfo(depth: 1),
          ),
          isNull,
        );

        // 3. lerp and hitTestLevel survive NaN / Infinity.
        const g1 = MzTreeGuides.solid(color: Colors.red);
        const g2 = MzTreeGuides.solid(color: Colors.blue);
        expect(MzTreeGuides.lerp(g1, g2, double.nan), isNotNull);
        expect(MzTreeGuides.lerp(g1, g2, double.infinity), isNotNull);
        expect(
          MzTreeGuideHighlight.lerp(
            const MzTreeGuideHighlight(),
            const MzTreeGuideHighlight(glowWidth: 4),
            double.nan,
          ),
          isNotNull,
        );
        expect(
          g1.hitTestLevel(
            localPosition: const Offset(double.nan, 10),
            gutterRect: const Rect.fromLTWH(0, 0, 200, 40),
            info: const MzTreeItemInfo(depth: 2),
          ),
          isNull,
        );

        // 4. Dashed with dashGap == 0 paints as solid without hanging.
        const zeroGap = MzTreeGuides.dashed(dashLength: 0.002, dashGap: 0);
        final rec = PictureRecorder();
        zeroGap.paintDefault(
          Canvas(rec),
          const Rect.fromLTWH(0, 0, 200, 500),
          const MzTreeGuideDetails(
            index: 1,
            info: MzTreeItemInfo(depth: 2, ancestorLines: [true]),
            itemRect: Rect.fromLTWH(0, 0, 200, 500),
            gutterRect: Rect.fromLTWH(0, 0, 200, 500),
            guides: zeroGap,
          ),
        );
        rec.endRecording().dispose();
      },
    );
  });
}
