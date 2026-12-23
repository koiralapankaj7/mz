import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';
import 'package:mz_slivers/src/render/render_parent_data.dart';

import '../support/fuzz_seeds.dart';
import '../support/test_rows.dart';

/// Counts `ClipRectLayer` and `ClipRRectLayer` pushes during a single
/// [RenderMzSliver.paint] call.
final class _LayerCountContext extends PaintingContext {
  _LayerCountContext(super.containerLayer, super.estimatedBounds);

  void finish() => stopRecordingIfNeeded();

  int clipRectCount = 0;
  int clipRRectCount = 0;

  @override
  ClipRectLayer? pushClipRect(
    bool needsCompositing,
    Offset offset,
    Rect clipRect,
    PaintingContextCallback painter, {
    Clip clipBehavior = Clip.hardEdge,
    ClipRectLayer? oldLayer,
  }) {
    clipRectCount++;
    painter(this, offset);
    return null;
  }

  @override
  ClipRRectLayer? pushClipRRect(
    bool needsCompositing,
    Offset offset,
    Rect bounds,
    RRect clipRRect,
    PaintingContextCallback painter, {
    Clip clipBehavior = Clip.antiAlias,
    ClipRRectLayer? oldLayer,
  }) {
    clipRRectCount++;
    painter(this, offset);
    return null;
  }

  @override
  void paintChild(RenderObject child, Offset offset) {}
}

/// Counts `BoxPainter` creations and disposals to verify painter lifecycle.
final class _CountingDecoration extends Decoration {
  const _CountingDecoration(this.onCreate, this.onDispose);

  final VoidCallback onCreate;
  final VoidCallback onDispose;

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) {
    onCreate();
    return _CountingPainter(onDispose);
  }
}

final class _CountingPainter extends BoxPainter {
  _CountingPainter(this.onDispose);
  final VoidCallback onDispose;

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {}

  @override
  void dispose() {
    onDispose();
    super.dispose();
  }
}

final class _KeepAliveTile extends StatefulWidget {
  const _KeepAliveTile({
    super.key,
    required this.height,
    required this.label,
    this.keep = true,
  });

  final double height;
  final String label;
  final bool keep;

  @override
  State<_KeepAliveTile> createState() => _KeepAliveTileState();
}

class _KeepAliveTileState extends State<_KeepAliveTile>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => widget.keep;

  @override
  void didUpdateWidget(covariant _KeepAliveTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.keep != widget.keep) updateKeepAlive();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return SizedBox(height: widget.height, child: Text(widget.label));
  }
}

void main() {
  group('0-extent freeze/OOM and extreme boundary guards', () {
    testWidgets('10k measured zero-height items settle scrollExtent to 0', (
      tester,
    ) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: CustomScrollView(
            slivers: [
              MzSliver(
                delegate: MzSliverChildBuilderDelegate(
                  childCount: 10000,
                  builder: (_, i) => const SizedBox.shrink(),
                ),
              ),
            ],
          ),
        ),
      );
      final r = tester.renderObject<RenderMzSliver>(
        find.byType(MzSliver, skipOffstage: false),
      );
      expect(r.itemChildren.length, lessThanOrEqualTo(300));
      expect(r.geometry!.scrollExtent, 0);
    });

    testWidgets('10 leading zero-height rows then 50px rows stay bounded', (
      tester,
    ) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: CustomScrollView(
            slivers: [
              MzSliver(
                delegate: MzSliverChildBuilderDelegate(
                  childCount: 10000,
                  builder: (_, i) => i < 10
                      ? const SizedBox.shrink()
                      : SizedBox(height: 50, child: Text('row-$i')),
                ),
              ),
            ],
          ),
        ),
      );
      final r = tester.renderObject<RenderMzSliver>(
        find.byType(MzSliver, skipOffstage: false),
      );
      expect(r.itemChildren.length, lessThan(80));
      expect(find.text('row-10'), findsOneWidget);
    });

    testWidgets('MzListLayout(itemExtent: 0) with 10k items stays bounded', (
      tester,
    ) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: CustomScrollView(
            slivers: [
              MzSliver(
                layout: const MzListLayout(itemExtent: 0),
                delegate: MzSliverChildBuilderDelegate(
                  childCount: 10000,
                  builder: (_, i) => const SizedBox.shrink(),
                ),
              ),
            ],
          ),
        ),
      );
      final r = tester.renderObject<RenderMzSliver>(
        find.byType(MzSliver, skipOffstage: false),
      );
      expect(r.itemChildren.length, lessThanOrEqualTo(260));
    });

    testWidgets(
      '0x0 viewport across list, grid, and masonry with 1k items stays bounded',
      (tester) async {
        for (final layout in const <MzSliverLayout>[
          MzListLayout(),
          MzGridLayout(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
            ),
          ),
          MzMasonryLayout(
            gridDelegate: MzMasonryGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
            ),
          ),
        ]) {
          await tester.pumpWidget(
            Directionality(
              textDirection: TextDirection.ltr,
              child: Align(
                alignment: Alignment.topLeft,
                child: SizedBox.square(
                  dimension: 0,
                  child: CustomScrollView(
                    slivers: [
                      MzSliver(
                        layout: layout,
                        delegate: MzSliverChildBuilderDelegate(
                          childCount: 1000,
                          builder: (_, i) =>
                              SizedBox(height: 40, child: Text('$i')),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
          final r = tester.renderObject<RenderMzSliver>(
            find.byType(MzSliver, skipOffstage: false),
          );
          expect(r.itemChildren.length, lessThan(60));
        }
      },
    );
  });

  group('sectionDecoration clip batching and painter lifecycle', () {
    testWidgets(
      'rows inset by layout padding push 0 ClipRRectLayers for middle rows',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: SizedBox(
              width: 400,
              height: 600,
              child: CustomScrollView(
                slivers: [
                  MzSliver(
                    layout: const MzListLayout(
                      itemExtent: 30,
                      padding: EdgeInsets.symmetric(horizontal: 16),
                    ),
                    delegate: MzSliverChildBuilderDelegate(
                      childCount: 40,
                      itemKindBuilder: (i) => i == 0
                          ? const MzSliverItemKind.header(level: 0)
                          : MzSliverItemKind.item,
                      builder: (_, i) =>
                          SizedBox(height: 30, child: Text('$i')),
                    ),
                    sectionDecoration: MzSectionDecoration(
                      decoration: BoxDecoration(
                        color: const Color(0x220000FF),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      margin: const EdgeInsets.symmetric(horizontal: 12),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        final r = tester.renderObject<RenderMzSliver>(find.byType(MzSliver));
        final layer = OffsetLayer();
        final ctx = _LayerCountContext(
          layer,
          const Rect.fromLTWH(0, 0, 400, 600),
        );
        r.paint(ctx, Offset.zero);
        ctx.finish();
        layer.dispose();
        // Only the top/header corner (and at most bottom if visible) needs a
        // ClipRRectLayer — middle rows do not overflow horizontally at all.
        expect(ctx.clipRRectCount, lessThanOrEqualTo(2));
      },
    );

    testWidgets('rows overflowing card margin batch into 1 ClipRectLayer', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox(
            width: 400,
            height: 600,
            child: CustomScrollView(
              slivers: [
                MzSliver(
                  layout: const MzListLayout(itemExtent: 30),
                  delegate: MzSliverChildBuilderDelegate(
                    childCount: 40,
                    itemKindBuilder: (i) => i == 0
                        ? const MzSliverItemKind.header(level: 0)
                        : MzSliverItemKind.item,
                    builder: (_, i) => SizedBox(height: 30, child: Text('$i')),
                  ),
                  sectionDecoration: MzSectionDecoration(
                    decoration: BoxDecoration(
                      color: const Color(0x220000FF),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    margin: const EdgeInsets.symmetric(horizontal: 16),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      final r = tester.renderObject<RenderMzSliver>(find.byType(MzSliver));
      final layer = OffsetLayer();
      final ctx = _LayerCountContext(
        layer,
        const Rect.fromLTWH(0, 0, 400, 600),
      );
      r.paint(ctx, Offset.zero);
      ctx.finish();
      layer.dispose();
      // ~20 visible rows in 1 section: at most 2 corner ClipRRectLayers +
      // 1 batched ClipRectLayer for all middle rows (+ 1 selfClip).
      expect(ctx.clipRRectCount, lessThanOrEqualTo(2));
      expect(ctx.clipRectCount, lessThanOrEqualTo(3));
    });

    testWidgets(
      'empty or headerless sliver disposes BoxPainters and clears row clip',
      (tester) async {
        var created = 0;
        var disposed = 0;
        final dec = MzSectionDecoration(
          decoration: _CountingDecoration(() => created++, () => disposed++),
          margin: const EdgeInsets.all(24),
          includeHeader: false,
          followsPin: true,
        );
        final controller = ScrollController();
        addTearDown(controller.dispose);
        final taps = <int>[];

        Widget buildSliver({required bool withHeaders, required int count}) =>
            MaterialApp(
              home: SizedBox(
                width: 400,
                height: 300,
                child: CustomScrollView(
                  controller: controller,
                  slivers: [
                    MzSliver(
                      sectionDecoration: dec,
                      delegate: MzSliverChildBuilderDelegate(
                        childCount: count,
                        dataVersion: (withHeaders, count),
                        itemKindBuilder: (i) {
                          if (withHeaders && i == 0) {
                            return const MzSliverItemKind.header(level: 0);
                          }
                          if (i == count - 1 && count > 0) {
                            return const MzSliverItemKind.footer(level: 0);
                          }
                          return MzSliverItemKind.item;
                        },
                        builder: (_, i) => GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => taps.add(i),
                          child: SizedBox(height: 50, child: Text('r-$i')),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );

        await tester.pumpWidget(buildSliver(withHeaders: true, count: 20));
        controller.jumpTo(80);
        await tester.pump();
        expect(created, greaterThan(0));
        expect(disposed, 0);

        // Remove all headers while keeping a pinned footer: BoxPainters must
        // dispose and stale _tightStart must not block hits near top.
        controller.jumpTo(0);
        await tester.pumpWidget(buildSliver(withHeaders: false, count: 20));
        expect(disposed, created);

        await tester.tapAt(const Offset(200, 10));
        expect(taps, [0]);

        // Also empty sliver releases everything cleanly.
        await tester.pumpWidget(buildSliver(withHeaders: true, count: 0));
        expect(disposed, created);
      },
    );
  });

  group('MzSectionSpacing.builder with lazy itemSectionBuilder', () {
    testWidgets(
      'reading child section later invalidates cached parent spacing',
      (tester) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        // Header 0 starts at 0; a nested sub-header sits at index 30 (unread
        // initially until scrolled into view).
        await tester.pumpWidget(
          MaterialApp(
            home: SizedBox(
              width: 400,
              height: 300,
              child: CustomScrollView(
                controller: controller,
                slivers: [
                  MzSliver(
                    layout: const MzListLayout(itemExtent: 40),
                    sectionSpacing: MzSectionSpacing.builder(
                      (info) => MzSectionSpacing(
                        afterHeader: info.isInnermost ? 10 : 40,
                      ),
                    ),
                    delegate: MzSliverChildBuilderDelegate(
                      childCount: 60,
                      itemKindBuilder: (i) {
                        if (i == 0) {
                          return const MzSliverItemKind.header(level: 0);
                        }
                        if (i == 30) {
                          return const MzSliverItemKind.header(level: 1);
                        }
                        return MzSliverItemKind.item;
                      },
                      itemSectionBuilder: (i) {
                        if (i == 0) return null;
                        if (i <= 30) return 0;
                        return 30;
                      },
                      builder: (_, i) =>
                          SizedBox(height: 40, child: Text('$i')),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        final r = tester.renderObject<RenderMzSliver>(find.byType(MzSliver));
        // Before reading 30, header 0 appears innermost -> afterHeader 10.
        expect(r.spacingForSection(0)?.afterHeader, 10);

        // Scroll to read index 30 (sub-header inside section 0).
        controller.jumpTo(1200);
        await tester.pump();
        expect(r.spacingForSection(0)?.afterHeader, 40);
      },
    );
  });

  group('Pinned footer collision clamping and visibleRange', () {
    testWidgets('3 headers + 3 footers in 200px sliver leave room for rows', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      final taps = <String>[];
      Widget tile(String id, double h) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => taps.add(id),
        child: SizedBox(height: h, child: Text(id)),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 400,
              height: 200,
              child: CustomScrollView(
                controller: controller,
                slivers: [
                  MzSliver(
                    delegate: testRows([
                      TestRow.header(id: 'h0', builder: (_) => tile('h0', 36)),
                      TestRow.header(
                        id: 'h1',
                        parent: 'h0',
                        builder: (_) => tile('h1', 36),
                      ),
                      TestRow.header(
                        id: 'h2',
                        parent: 'h1',
                        builder: (_) => tile('h2', 36),
                      ),
                      for (var i = 0; i < 12; i++)
                        TestRow.item(
                          id: 'r$i',
                          parent: 'h2',
                          builder: (_) => tile('r$i', 52),
                        ),
                      TestRow.footer(
                        id: 'f2',
                        parent: 'h2',
                        builder: (_) => tile('f2', 30),
                      ),
                      TestRow.footer(
                        id: 'f1',
                        parent: 'h1',
                        builder: (_) => tile('f1', 30),
                      ),
                      TestRow.footer(
                        id: 'f0',
                        parent: 'h0',
                        builder: (_) => tile('f0', 30),
                      ),
                    ]),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      controller.jumpTo(200);
      await tester.pump();
      final r = tester.renderObject<RenderMzSliver>(find.byType(MzSliver));
      // 3 headers = 108px, leaving 92px: f0 (170..200) and f1 (140..170) fit
      // with 30px free above each; f2 would leave 2px, so it yields.
      expect(r.pinnedHeaders.length, 3);
      expect(r.pinnedFooters.length, 2);
      expect(r.activeLeadingExtent, closeTo(108, 0.5));
      expect(r.activeTrailingExtent, closeTo(60, 0.5));
      expect(tester.getRect(find.text('h2')).bottom, closeTo(108, 0.5));
      expect(tester.getRect(find.text('f1')).top, closeTo(140, 0.5));

      // Tapping lower half of h2 (y=100) hits h2, never a footer!
      await tester.tapAt(const Offset(200, 100));
      expect(taps, ['h2']);
    });

    testWidgets('single pinned footer taller than viewport yields cleanly', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 400,
              height: 200,
              child: CustomScrollView(
                slivers: [
                  MzSliver(
                    delegate: testRows([
                      TestRow.header(
                        id: 'h0',
                        builder: (_) => const SizedBox(height: 40),
                      ),
                      for (var i = 0; i < 10; i++)
                        TestRow.item(
                          id: 'r$i',
                          parent: 'h0',
                          builder: (_) => const SizedBox(height: 50),
                        ),
                      TestRow.footer(
                        id: 'f0',
                        parent: 'h0',
                        builder: (_) => const SizedBox(height: 300),
                      ),
                    ]),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      final r = tester.renderObject<RenderMzSliver>(find.byType(MzSliver));
      expect(r.pinnedFooters, isEmpty);
      expect(r.activeTrailingExtent, 0);
    });

    testWidgets('visibleRange returns null when pinned headers fill sliver', (
      tester,
    ) async {
      final sliverKey = GlobalKey<MzSliverState>();
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 400,
              height: 100,
              child: CustomScrollView(
                slivers: [
                  const SliverAppBar(pinned: true, toolbarHeight: 100),
                  MzSliver(
                    key: sliverKey,
                    delegate: testRows([
                      for (var i = 0; i < 10; i++)
                        TestRow.item(
                          id: 'r$i',
                          builder: (_) => const SizedBox(height: 50),
                        ),
                    ]),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      expect(sliverKey.currentState!.visibleRange(), isNull);
    });
  });

  group('KeepAlive recovery, ParentData.detach, and pre-paint hitTest', () {
    testWidgets(
      'KeepAlive row pulled in by shrinking rows above unbuckets cleanly',
      (tester) async {
        var tall = true;
        final controller = ScrollController();
        addTearDown(controller.dispose);
        late StateSetter setHostState;

        await tester.pumpWidget(
          MaterialApp(
            home: StatefulBuilder(
              builder: (context, setState) {
                setHostState = setState;
                return SizedBox(
                  width: 400,
                  height: 200,
                  child: CustomScrollView(
                    controller: controller,
                    scrollCacheExtent: const ScrollCacheExtent.pixels(0),
                    slivers: [
                      MzSliver(
                        delegate: MzSliverChildBuilderDelegate(
                          childCount: 20,
                          dataVersion: tall,
                          builder: (_, i) => _KeepAliveTile(
                            key: ValueKey('k-$i'),
                            height: i < 5 ? (tall ? 200 : 20) : 50,
                            label: 'tile-$i',
                            keep: i == 6,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        );
        final r = tester.renderObject<RenderMzSliver>(find.byType(MzSliver));
        // Scroll to mount kept-alive tile 6, then back to 0 so tile 6 buckets.
        controller.jumpTo(1000);
        await tester.pump();
        controller.jumpTo(0);
        await tester.pump();
        expect(r.keptAliveChildren.length, 1);

        // Shrink items 0..4 (1000px -> 100px) so tile 6 enters the 200px view
        // during _fillUncovered: it must be unbucketed, laid out, and visible!
        setHostState(() => tall = false);
        await tester.pump();
        expect(r.keptAliveChildren, isEmpty);
        final child6 = r.itemChildren[6]!;
        expect(pdOf(child6).keptAlive, isFalse);
        expect(r.mountedChildren, contains(child6));
        expect(r.isLaidOut(child6), isTrue);
      },
    );

    testWidgets('MzSliverParentData.detach releases drag layers', (
      tester,
    ) async {
      final pd = MzSliverParentData();
      pd.displaceLayer.layer = OffsetLayer();
      pd.ghostLayer.layer = OpacityLayer();
      expect(pd.displaceLayerOrNull?.layer, isNotNull);
      pd.detach();
      expect(pd.displaceLayerOrNull?.layer, isNull);
      expect(pd.ghostLayer.layer, isNull);
    });

    testWidgets(
      'pinnedClippedAt and rowsClippedAt use live paintExtent before paint',
      (tester) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        var height = 200.0;
        late StateSetter setHostState;

        await tester.pumpWidget(
          MaterialApp(
            home: StatefulBuilder(
              builder: (_, setState) {
                setHostState = setState;
                return Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: 400,
                    height: height,
                    child: CustomScrollView(
                      controller: controller,
                      slivers: [
                        MzSliver(
                          delegate: testRows([
                            TestRow.header(
                              id: 'h0',
                              builder: (_) => const SizedBox(height: 30),
                            ),
                            TestRow.header(
                              id: 'h1',
                              parent: 'h0',
                              builder: (_) => const SizedBox(height: 30),
                            ),
                            for (var i = 0; i < 15; i++)
                              TestRow.item(
                                id: 'r$i',
                                parent: 'h1',
                                builder: (_) => const SizedBox(height: 40),
                              ),
                            TestRow.footer(
                              id: 'f1',
                              parent: 'h1',
                              builder: (_) => const SizedBox(height: 30),
                            ),
                            TestRow.footer(
                              id: 'f0',
                              parent: 'h0',
                              builder: (_) => const SizedBox(height: 30),
                            ),
                          ]),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        );
        final r = tester.renderObject<RenderMzSliver>(find.byType(MzSliver));
        // Grow viewport to 400px: nested footer f1 pins at y=340..370 (> old
        // _extent=200). Before paint runs, pinnedClippedAt must still allow it.
        setHostState(() => height = 400);
        await tester.pumpWidget(
          MaterialApp(
            home: StatefulBuilder(
              builder: (_, setState) {
                setHostState = setState;
                return Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: 400,
                    height: height,
                    child: CustomScrollView(
                      controller: controller,
                      slivers: [
                        MzSliver(
                          delegate: testRows([
                            TestRow.header(
                              id: 'h0',
                              builder: (_) => const SizedBox(height: 30),
                            ),
                            TestRow.header(
                              id: 'h1',
                              parent: 'h0',
                              builder: (_) => const SizedBox(height: 30),
                            ),
                            for (var i = 0; i < 15; i++)
                              TestRow.item(
                                id: 'r$i',
                                parent: 'h1',
                                builder: (_) => const SizedBox(height: 40),
                              ),
                            TestRow.footer(
                              id: 'f1',
                              parent: 'h1',
                              builder: (_) => const SizedBox(height: 30),
                            ),
                            TestRow.footer(
                              id: 'f0',
                              parent: 'h0',
                              builder: (_) => const SizedBox(height: 30),
                            ),
                          ]),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        );
        // Find paint-order index of f1 (k = pinnedHeaders.length + 0).
        expect(r.pinnedFooters.length, 2);
        final f1PaintK = r.pinnedHeaders.length;
        expect(r.pinnedClippedAt(f1PaintK, 355), isFalse);
      },
    );

    testWidgets('debugFillProperties lists clipRowsAtPinnedEdges & easing', (
      tester,
    ) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: CustomScrollView(
            slivers: [
              MzSliver(
                pinning: const MzSliverPinning(clipRows: false),
                extentEasing: const MzExtentEasing(),
                delegate: MzSliverChildBuilderDelegate(
                  childCount: 5,
                  builder: (_, i) => const SizedBox(height: 40),
                ),
              ),
            ],
          ),
        ),
      );
      final r = tester.renderObject<RenderMzSliver>(find.byType(MzSliver));
      final props = DiagnosticPropertiesBuilder();
      r.debugFillProperties(props);
      final names = props.properties.map((p) => p.name).toSet();
      expect(names, contains('clipRowsAtPinnedEdges'));
      expect(names, contains('extentEasing'));
    });

    testWidgets(
      'dispose mid-layoutTransition and mid-reveal leaves zero errors',
      (tester) async {
        final key = GlobalKey<MzSliverState>();
        var grid = false;
        late StateSetter setHostState;

        await tester.pumpWidget(
          MaterialApp(
            home: StatefulBuilder(
              builder: (_, setState) {
                setHostState = setState;
                return CustomScrollView(
                  slivers: [
                    MzSliver(
                      key: key,
                      layoutTransition: const AnimationStyle(
                        duration: Duration(milliseconds: 300),
                      ),
                      layout: grid
                          ? const MzGridLayout(
                              gridDelegate:
                                  SliverGridDelegateWithFixedCrossAxisCount(
                                    crossAxisCount: 2,
                                  ),
                            )
                          : const MzListLayout(itemExtent: 50),
                      delegate: MzSliverChildBuilderDelegate(
                        childCount: 50,
                        builder: (_, i) =>
                            SizedBox(height: 50, child: Text('$i')),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        );
        setHostState(() => grid = true);
        await tester.pump(const Duration(milliseconds: 50));
        final reveal = key.currentState!.revealIndex(
          40,
          duration: const Duration(milliseconds: 200),
        );
        await tester.pump(const Duration(milliseconds: 16));
        // Unmount mid-animation and mid-reveal.
        await tester.pumpWidget(const SizedBox.shrink());
        await reveal;
        await tester.pump(const Duration(milliseconds: 300));
      },
    );
  });

  group('Seeded stateful render fuzz invariants', () {
    for (final seed in fuzzSeeds(6)) {
      testWidgets('seed $seed: pinning, KeepAlive, decoration, resize', (
        tester,
      ) async {
        final rng = math.Random(seed);
        final controller = ScrollController();
        addTearDown(controller.dispose);

        var viewportH = 260.0;
        var viewportW = 360.0;
        var clipRows = true;
        var withDec = true;
        var withSpace = true;
        var layoutIdx = 0;
        var version = 0;
        var rows = _randomSections(rng, 24);
        late StateSetter setHostState;

        MzSliverLayout makeLayout() => switch (layoutIdx % 3) {
          0 => const MzListLayout(estimatedItemExtent: 44),
          1 => const MzGridLayout(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
            ),
          ),
          _ => const MzMasonryLayout(
            gridDelegate: MzMasonryGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
            ),
          ),
        };

        await tester.pumpWidget(
          MaterialApp(
            home: StatefulBuilder(
              builder: (_, setState) {
                setHostState = setState;
                return Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: viewportW,
                    height: viewportH,
                    child: CustomScrollView(
                      controller: controller,
                      slivers: [
                        MzSliver(
                          layout: makeLayout(),
                          pinning: MzSliverPinning(clipRows: clipRows),
                          sectionDecoration: withDec
                              ? MzSectionDecoration(
                                  decoration: BoxDecoration(
                                    color: const Color(0x180000FF),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: const Color(0x440000FF),
                                    ),
                                  ),
                                  margin: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 4,
                                  ),
                                  followsPin: seed.isEven,
                                  includeHeader: version.isEven,
                                  includeFooter: version % 3 != 0,
                                )
                              : null,
                          sectionSpacing: withSpace
                              ? MzSectionSpacing.builder(
                                  (info) => MzSectionSpacing(
                                    before: 4,
                                    afterHeader: info.isInnermost ? 4 : 8,
                                    after: 6,
                                  ),
                                )
                              : null,
                          delegate: MzSliverChildBuilderDelegate(
                            childCount: rows.length,
                            dataVersion: version,
                            itemKindBuilder: (i) => rows[i].kind,
                            builder: (_, i) => _KeepAliveTile(
                              key: ValueKey(rows[i].id),
                              height: rows[i].h,
                              label: rows[i].id,
                              keep: rows[i].keepAlive,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        );

        final r = tester.renderObject<RenderMzSliver>(
          find.byType(MzSliver, skipOffstage: false),
        );

        for (var step = 0; step < 25; step++) {
          final op = rng.nextInt(7);
          if (op == 0 && controller.hasClients) {
            final max = controller.position.maxScrollExtent;
            controller.jumpTo(max <= 0 ? 0 : rng.nextDouble() * max);
          } else if (op == 1) {
            setHostState(() {
              viewportH = const [
                0.0,
                90.0,
                160.0,
                260.0,
                420.0,
              ][rng.nextInt(5)];
              viewportW = const [0.0, 120.0, 360.0][rng.nextInt(3)];
            });
          } else if (op == 2) {
            setHostState(() => clipRows = !clipRows);
          } else if (op == 3) {
            setHostState(() {
              withDec = !withDec;
              withSpace = rng.nextBool();
            });
          } else if (op == 4) {
            setHostState(() => layoutIdx++);
          } else {
            setHostState(() {
              version++;
              rows = rng.nextInt(6) == 0
                  ? const []
                  : _randomSections(rng, 4 + rng.nextInt(30));
            });
          }
          await tester.pump();

          // Invariant 1: No pinned header overlaps any pinned footer.
          if (r.pinnedHeaders.isNotEmpty && r.pinnedFooters.isNotEmpty) {
            var maxHeaderBottom = -double.infinity;
            for (final h in r.pinnedHeaders) {
              final c = r.itemChildren[h];
              expect(c, isNotNull);
              expect(pdOf(c!).keptAlive, isFalse);
              final top = pdOf(c).mainAxisOffset - r.constraints.scrollOffset;
              maxHeaderBottom = math.max(
                maxHeaderBottom,
                top + r.items.extentAt(h),
              );
            }
            for (final f in r.pinnedFooters) {
              final c = r.itemChildren[f];
              expect(c, isNotNull);
              expect(pdOf(c!).keptAlive, isFalse);
              final top = pdOf(c).mainAxisOffset - r.constraints.scrollOffset;
              expect(
                top,
                greaterThanOrEqualTo(maxHeaderBottom - 0.5),
                reason: 'seed $seed step $step: footer $f overlapped header',
              );
            }
          }

          // Invariant 2: Semantics only visits laid-out non-keptAlive children.
          r.visitChildrenForSemantics((child) {
            final box = child as RenderBox;
            expect(r.isLaidOut(box), isTrue);
            expect(pdOf(box).keptAlive, isFalse);
          });

          // Invariant 3: Hit test works cleanly at multiple positions.
          if (r.geometry!.visible && viewportW > 0 && viewportH > 0) {
            final res = SliverHitTestResult();
            r.hitTestChildren(
              res,
              mainAxisPosition: viewportH * 0.5,
              crossAxisPosition: viewportW * 0.5,
            );
          }
        }
      });
    }
  });

  group('Real-world scroll containers and iOS physics', () {
    testWidgets(
      'BouncingScrollPhysics top & bottom overscroll with pins & decorations',
      (tester) async {
        for (final clipRows in [true, false]) {
          for (final followsPin in [true, false]) {
            final controller = ScrollController();
            addTearDown(controller.dispose);
            await tester.pumpWidget(
              MaterialApp(
                home: Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    key: ValueKey('bounce-$clipRows-$followsPin'),
                    width: 360,
                    height: 300,
                    child: CustomScrollView(
                      controller: controller,
                      physics: const BouncingScrollPhysics(
                        parent: AlwaysScrollableScrollPhysics(),
                      ),
                      slivers: [
                        MzSliver(
                          pinning: MzSliverPinning(clipRows: clipRows),
                          sectionDecoration: MzSectionDecoration(
                            decoration: BoxDecoration(
                              color: Colors.blue.shade50,
                              border: Border.all(color: Colors.blue),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            margin: const EdgeInsets.symmetric(horizontal: 12),
                            followsPin: followsPin,
                          ),
                          delegate: MzSliverChildBuilderDelegate(
                            childCount: 30,
                            itemKindBuilder: (i) => switch (i) {
                              0 ||
                              15 => const MzSliverItemKind.header(level: 0),
                              14 ||
                              29 => const MzSliverItemKind.footer(level: 0),
                              _ => MzSliverItemKind.item,
                            },
                            itemExtentBuilder: (_) => 44,
                            builder: (_, i) =>
                                SizedBox(height: 44, child: Text('b$i')),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
            // Top overscroll (negative pixels).
            final topGesture = await tester.startGesture(
              const Offset(180, 150),
            );
            await topGesture.moveBy(const Offset(0, 140));
            await tester.pump();
            expect(controller.offset, lessThan(0));
            await topGesture.up();
            await tester.pumpAndSettle();

            // Bottom overscroll (past maxScrollExtent).
            controller.jumpTo(controller.position.maxScrollExtent);
            await tester.pump();
            final botGesture = await tester.startGesture(
              const Offset(180, 150),
            );
            await botGesture.moveBy(const Offset(0, -160));
            await tester.pump();
            expect(
              controller.offset,
              greaterThan(controller.position.maxScrollExtent),
            );
            await botGesture.up();
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
          }
        }
      },
    );

    testWidgets(
      'NestedScrollView with SliverOverlapAbsorber/Injector, pins, and reveal',
      (tester) async {
        final key = GlobalKey<MzSliverState>();
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: NestedScrollView(
                headerSliverBuilder: (context, innerBoxIsScrolled) => [
                  SliverOverlapAbsorber(
                    handle: NestedScrollView.sliverOverlapAbsorberHandleFor(
                      context,
                    ),
                    sliver: const SliverAppBar(
                      pinned: true,
                      expandedHeight: 120,
                      title: Text('Nested Header'),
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
                      MzSliver(
                        key: key,
                        delegate: MzSliverChildBuilderDelegate(
                          childCount: 50,
                          itemKindBuilder: (i) => i % 10 == 0
                              ? const MzSliverItemKind.header(level: 0)
                              : MzSliverItemKind.item,
                          itemExtentBuilder: (_) => 48,
                          builder: (_, i) =>
                              SizedBox(height: 48, child: Text('n$i')),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        // Drag down to collapse SliverAppBar & scroll inner MzSliver.
        await tester.drag(find.byType(NestedScrollView), const Offset(0, -300));
        await tester.pumpAndSettle();
        // Trigger revealIndex so _obstructionBefore inspects overlap injector.
        final revealDone = key.currentState!.revealIndex(25);
        await tester.pumpAndSettle();
        await revealDone;
        expect(find.text('n25'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('TabBarView switches tabs with KeepAlive and clean dispose', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: DefaultTabController(
            length: 3,
            child: Scaffold(
              appBar: const TabBar(
                tabs: [
                  Tab(text: 'A'),
                  Tab(text: 'B'),
                  Tab(text: 'C'),
                ],
              ),
              body: TabBarView(
                children: [
                  for (var tab = 0; tab < 3; tab++)
                    CustomScrollView(
                      key: PageStorageKey('tab-$tab'),
                      slivers: [
                        MzSliver(
                          delegate: MzSliverChildBuilderDelegate(
                            childCount: 30,
                            itemKindBuilder: (i) => i == 0
                                ? const MzSliverItemKind.header(level: 0)
                                : MzSliverItemKind.item,
                            itemExtentBuilder: (_) => 44,
                            builder: (_, i) => _TabKeepAliveTile(
                              label: 'T$tab-$i',
                              keepAlive: i == 1,
                            ),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ),
      );
      expect(find.text('T0-0'), findsOneWidget);
      await tester.tap(find.text('B'));
      await tester.pumpAndSettle();
      expect(find.text('T1-0'), findsOneWidget);
      await tester.tap(find.text('C'));
      await tester.pumpAndSettle();
      expect(find.text('T2-0'), findsOneWidget);
      await tester.tap(find.text('A'));
      await tester.pumpAndSettle();
      expect(find.text('T0-0'), findsOneWidget);
      // Unmount whole TabBarView cleanly.
      await tester.pumpWidget(const SizedBox.shrink());
      expect(tester.takeException(), isNull);
    });

    testWidgets('RefreshIndicator pull-to-refresh over MzSliver with pins', (
      tester,
    ) async {
      var refreshes = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RefreshIndicator(
              onRefresh: () async {
                refreshes++;
              },
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  MzSliver(
                    sectionDecoration: const MzSectionDecoration(
                      decoration: BoxDecoration(color: Color(0xFFE3F2FD)),
                      followsPin: true,
                    ),
                    delegate: MzSliverChildBuilderDelegate(
                      childCount: 25,
                      itemKindBuilder: (i) => i % 8 == 0
                          ? const MzSliverItemKind.header(level: 0)
                          : MzSliverItemKind.item,
                      itemExtentBuilder: (_) => 48,
                      builder: (_, i) =>
                          SizedBox(height: 48, child: Text('r$i')),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.fling(
        find.byType(CustomScrollView),
        const Offset(0, 320),
        800,
      );
      await tester.pumpAndSettle();
      expect(refreshes, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('PageView hosting MzSliver pages scrolls & swipes cleanly', (
      tester,
    ) async {
      final pageController = PageController();
      addTearDown(pageController.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PageView.builder(
              controller: pageController,
              itemCount: 3,
              itemBuilder: (_, page) => CustomScrollView(
                slivers: [
                  MzSliver(
                    delegate: MzSliverChildBuilderDelegate(
                      childCount: 25,
                      itemKindBuilder: (i) => i == 0
                          ? const MzSliverItemKind.header(level: 0)
                          : MzSliverItemKind.item,
                      itemExtentBuilder: (_) => 44,
                      builder: (_, i) =>
                          SizedBox(height: 44, child: Text('P$page-$i')),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      expect(find.text('P0-0'), findsOneWidget);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -150));
      await tester.pump();
      pageController.jumpToPage(1);
      await tester.pumpAndSettle();
      expect(find.text('P1-0'), findsOneWidget);
      pageController.jumpToPage(2);
      await tester.pumpAndSettle();
      expect(find.text('P2-0'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}

class _TabKeepAliveTile extends StatefulWidget {
  const _TabKeepAliveTile({required this.label, required this.keepAlive});
  final String label;
  final bool keepAlive;

  @override
  State<_TabKeepAliveTile> createState() => _TabKeepAliveTileState();
}

class _TabKeepAliveTileState extends State<_TabKeepAliveTile>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => widget.keepAlive;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return SizedBox(height: 44, child: Text(widget.label));
  }
}

List<({String id, MzSliverItemKind kind, double h, bool keepAlive})>
_randomSections(math.Random rng, int count) {
  final out =
      <({String id, MzSliverItemKind kind, double h, bool keepAlive})>[];
  var inOuter = false;
  var inInner = false;
  for (var i = 0; i < count; i++) {
    final roll = rng.nextInt(10);
    MzSliverItemKind kind;
    if (i == 0 || roll == 0) {
      kind = const MzSliverItemKind.header(level: 0);
      inOuter = true;
      inInner = false;
    } else if (inOuter && roll == 1) {
      kind = const MzSliverItemKind.header(level: 1);
      inInner = true;
    } else if (inInner && roll == 2) {
      kind = const MzSliverItemKind.footer(level: 1);
      inInner = false;
    } else if (inOuter && !inInner && roll == 3) {
      kind = const MzSliverItemKind.footer(level: 0);
      inOuter = false;
    } else {
      kind = MzSliverItemKind.item;
    }
    out.add((
      id: 's$i-${rng.nextInt(1000)}',
      kind: kind,
      h: 24.0 + rng.nextInt(40),
      keepAlive: rng.nextInt(4) == 0,
    ));
  }
  return out;
}
