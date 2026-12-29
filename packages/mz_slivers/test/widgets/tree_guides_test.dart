import 'dart:math' as math;
import 'dart:ui' show PictureRecorder;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';
import 'package:mz_slivers/src/widgets/sliver.dart';

import '../support/test_rows.dart';

const _gray = Color(0xff888888);
const _blue = Color(0xff2563eb);
const _green = Color(0xff16a34a);

Widget _treeApp({
  required List<(String id, MzTreeItemInfo info, double height)> nodes,
  MzTreeGuides? treeGuides,
  MzSliverLayout layout = const MzListLayout(),
  TextDirection direction = TextDirection.ltr,
  void Function(int index)? onBuild,
  ScrollController? controller,
}) => Directionality(
  textDirection: direction,
  child: MediaQuery(
    data: const MediaQueryData(size: Size(400, 600)),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 400,
        height: 600,
        child: CustomScrollView(
          controller: controller,
          slivers: [
            MzSliver.builder(
              itemCount: nodes.length,
              itemExtentBuilder: (i) => nodes[i].$3,
              treeInfoBuilder: (i) => nodes[i].$2,
              treeGuides: treeGuides,
              layout: layout,
              itemBuilder: (context, index) {
                onBuild?.call(index);
                final (id, info, height) = nodes[index];
                return SizedBox(
                  key: ValueKey(id),
                  height: height,
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Padding(
                      padding: EdgeInsetsDirectional.only(
                        start: 8.0 + info.depth * 24.0,
                      ),
                      child: Text(id),
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    ),
  ),
);

RenderObject _sliverRender(WidgetTester tester) =>
    tester.renderObject(find.byType(MzSliver));

RenderMzSliver _rawSliverRender(WidgetTester tester) =>
    tester.renderObject<RenderMzSliver>(find.byType(RawMzSliver));

void main() {
  group('MzTreeItemInfo', () {
    test('defaults, ancestorLines helper, equality and diagnostics', () {
      final anc = <bool>[true, true];
      final a = MzTreeItemInfo(
        depth: 2,
        hasChildren: true,
        expanded: true,
        ancestorLines: anc,
      );
      final b = MzTreeItemInfo(
        depth: 2,
        hasChildren: true,
        expanded: true,
        ancestorLines: anc,
      );
      expect(a, equals(b));
      expect(a.copyWith(), equals(a));
      expect(a.hashCode, equals(b.hashCode));
      expect(a.hasAncestorLineAt(0), isTrue);
      expect(a.hasAncestorLineAt(1), isTrue);
      expect(a.hasAncestorLineAt(-1), isFalse);
      expect(a.hasAncestorLineAt(2), isFalse);

      final last = a.copyWith(isLastSibling: true, ancestorLines: [false]);
      expect(last.hasAncestorLineAt(0), isFalse);
      expect(last.hasAncestorLineAt(1), isFalse);
      expect(last, isNot(equals(a)));

      final builder = DiagnosticPropertiesBuilder();
      a.debugFillProperties(builder);
      expect(
        builder.properties.map((p) => p.name),
        containsAll(['depth', 'hasChildren', 'expanded', 'isLastSibling']),
      );
    });
  });

  group('MzTreeGuideHighlight', () {
    test('copyWith, lerp, equality and diagnostics', () {
      const a = MzTreeGuideHighlight(
        color: Color(0xff000000),
        glowColor: Color(0x44000000),
        strokeWidth: 2,
        glowWidth: 4,
        blurRadius: 2,
        duration: Duration(milliseconds: 600),
      );
      const b = MzTreeGuideHighlight(
        direction: MzTreeGlowDirection.childToParent,
        color: Color(0xffffffff),
        glowColor: Color(0x88ffffff),
        strokeWidth: 4,
        glowWidth: 8,
        blurRadius: 10,
        duration: Duration(milliseconds: 1000),
      );
      final mid = MzTreeGuideHighlight.lerp(a, b, 0.5)!;
      expect(mid.strokeWidth, closeTo(3.0, 1e-6));
      expect(mid.glowWidth, closeTo(6.0, 1e-6));
      expect(mid.blurRadius, closeTo(6.0, 1e-6));
      expect(mid.color, equals(Color.lerp(a.color, b.color, 0.5)));
      expect(mid.direction, MzTreeGlowDirection.childToParent);

      final copy = a.copyWith(direction: MzTreeGlowDirection.bidirectional);
      expect(copy.direction, MzTreeGlowDirection.bidirectional);
      expect(copy, isNot(equals(a)));

      // Null-endpoint lerp & t=0/t=1 short-circuits.
      expect(MzTreeGuideHighlight.lerp(null, null, 0.5), isNull);
      expect(MzTreeGuideHighlight.lerp(a, b, 0), a);
      expect(MzTreeGuideHighlight.lerp(a, b, 1), b);
      final fromNull = MzTreeGuideHighlight.lerp(null, b, 0.5)!;
      expect(fromNull.blurRadius, closeTo(5.0, 1e-6));
      final toNull = MzTreeGuideHighlight.lerp(a, null, 0.5)!;
      expect(toNull.blurRadius, closeTo(1.0, 1e-6));
      expect(a.hashCode, equals(a.copyWith().hashCode));

      final builder = DiagnosticPropertiesBuilder();
      a.debugFillProperties(builder);
      expect(
        builder.properties.map((p) => p.name),
        containsAll(['direction', 'glowWidth', 'blurRadius', 'duration']),
      );
    });

    test(
      'MzTreeGuideDetails equality, hashCode, geometry helpers & diagnostics',
      () {
        const guides = MzTreeGuides.solid(
          color: _gray,
          indent: 24,
          connectorLength: 10,
        );
        const info = MzTreeItemInfo(
          depth: 2,
          hasChildren: true,
          expanded: true,
          ancestorLines: [true, true],
        );
        final idx2 = [2].first;
        final d1 = MzTreeGuideDetails(
          index: idx2,
          info: info,
          itemRect: const Rect.fromLTWH(0, 80, 200, 40),
          gutterRect: const Rect.fromLTWH(0, 80, 200, 40),
          guides: guides,
          hoveredIndex: 2,
          hoveredLevel: 1,
          activeIndex: 2,
          activeLevel: 1,
          glowProgress: 0.4,
          glowDirection: MzTreeGlowDirection.parentToChild,
          isHovered: true,
          isActive: true,
          isBranchHovered: true,
          isBranchActive: true,
          branchRect: const Rect.fromLTWH(0, 0, 200, 160),
          gradientRect: const Rect.fromLTWH(0, 0, 200, 600),
          highlightedLevelBits: 2,
          isPinned: true,
        );
        final d2 = MzTreeGuideDetails(
          index: idx2,
          info: info,
          itemRect: const Rect.fromLTWH(0, 80, 200, 40),
          gutterRect: const Rect.fromLTWH(0, 80, 200, 40),
          guides: guides,
          hoveredIndex: 2,
          hoveredLevel: 1,
          activeIndex: 2,
          activeLevel: 1,
          glowProgress: 0.4,
          glowDirection: MzTreeGlowDirection.parentToChild,
          isHovered: true,
          isActive: true,
          isBranchHovered: true,
          isBranchActive: true,
          branchRect: const Rect.fromLTWH(0, 0, 200, 160),
          gradientRect: const Rect.fromLTWH(0, 0, 200, 600),
          highlightedLevelBits: 2,
          isPinned: true,
        );
        expect(d1, equals(d2));
        expect(d1.hashCode, equals(d2.hashCode));
        expect(d1.elbowEndX(), closeTo(d1.xForLevel(1) + 10, 1e-6));

        const dRtl = MzTreeGuideDetails(
          index: 2,
          info: info,
          itemRect: Rect.fromLTWH(0, 80, 200, 40),
          gutterRect: Rect.fromLTWH(0, 80, 200, 40),
          guides: guides,
          textDirection: TextDirection.rtl,
        );
        expect(dRtl.elbowEndX(), closeTo(dRtl.xForLevel(1) - 10, 1e-6));

        const dHoriz = MzTreeGuideDetails(
          index: 2,
          info: info,
          itemRect: Rect.fromLTWH(80, 0, 40, 200),
          gutterRect: Rect.fromLTWH(80, 0, 40, 200),
          guides: guides,
          axis: Axis.horizontal,
        );
        expect(dHoriz.elbowEndX(), closeTo(dHoriz.xForLevel(1) + 10, 1e-6));
        expect(dHoriz.yForAnchor(), closeTo(100, 1e-6));

        final diag = DiagnosticPropertiesBuilder();
        d1.debugFillProperties(diag);
        expect(
          diag.properties.map((p) => p.name),
          containsAll(['index', 'info', 'itemRect', 'gutterRect', 'isPinned']),
        );

        // MzTreeGuides null-endpoint lerp, copyWith, == and hashCode.
        expect(MzTreeGuides.lerp(null, null, 0.5), isNull);
        expect(
          MzTreeGuides.lerp(guides, null, 0.5)!.strokeWidth,
          closeTo(0.75, 1e-6),
        );
        expect(
          MzTreeGuides.lerp(null, guides, 0.5)!.strokeWidth,
          closeTo(0.75, 1e-6),
        );
        expect(guides.copyWith(), equals(guides));
        expect(guides.copyWith().hashCode, equals(guides.hashCode));
      },
    );
  });

  group('MzTreeGuides value semantics & geometry', () {
    test('presets, lerp, copyWith, hitTestLevel LTR/RTL and diagnostics', () {
      const solid = MzTreeGuides.solid(color: _gray, indent: 20);
      const dashed = MzTreeGuides.dashed(color: _gray, dashLength: 5);
      const rounded = MzTreeGuides.rounded(color: _gray, cornerRadius: 8);
      const rail = MzTreeGuides.rail(color: _gray, railWidth: 3);
      const thread = MzTreeGuides.thread(color: _blue);
      void customPainter(Canvas c, Rect r, MzTreeGuideDetails d) {}
      final custom = MzTreeGuides.custom(painter: customPainter);

      expect(solid.style, MzTreeGuideStyle.solid);
      expect(dashed.style, MzTreeGuideStyle.dashed);
      expect(rounded.style, MzTreeGuideStyle.rounded);
      expect(rail.style, MzTreeGuideStyle.rail);
      expect(thread.style, MzTreeGuideStyle.thread);
      expect(thread.anchorX, 28);
      expect(custom.painter, same(customPainter));

      final lerped = MzTreeGuides.lerp(solid, rounded, 0.5)!;
      expect(lerped.indent, 22.0);
      expect(lerped.cornerRadius, closeTo(4.0, 1e-6));

      const ltrInfo = MzTreeItemInfo(depth: 2, ancestorLines: [true]);
      const gutter = Rect.fromLTWH(0, 0, 400, 40);
      expect(
        solid.hitTestLevel(
          localPosition: const Offset(10, 20),
          gutterRect: gutter,
          info: ltrInfo,
        ),
        0,
      );
      expect(
        solid.hitTestLevel(
          localPosition: const Offset(30, 20),
          gutterRect: gutter,
          info: ltrInfo,
        ),
        1,
      );
      expect(
        solid.hitTestLevel(
          localPosition: const Offset(80, 20),
          gutterRect: gutter,
          info: ltrInfo,
        ),
        isNull,
      );

      // RTL mirrors from right edge: [380..400) -> level 0, [360..380) -> 1.
      expect(
        solid.hitTestLevel(
          localPosition: const Offset(390, 20),
          gutterRect: gutter,
          info: ltrInfo,
          textDirection: TextDirection.rtl,
        ),
        0,
      );
      expect(
        solid.hitTestLevel(
          localPosition: const Offset(370, 20),
          gutterRect: gutter,
          info: ltrInfo,
          textDirection: TextDirection.rtl,
        ),
        1,
      );

      final builder = DiagnosticPropertiesBuilder();
      solid.debugFillProperties(builder);
      expect(
        builder.properties.map((p) => p.name),
        containsAll(['style', 'indent', 'color', 'strokeWidth']),
      );
    });

    test('a color nobody named stays open, and shows on light and dark', () {
      const presets = [
        MzTreeGuides(),
        MzTreeGuides.solid(),
        MzTreeGuides.dashed(),
        MzTreeGuides.rounded(),
        MzTreeGuides.rail(),
        MzTreeGuides.thread(),
      ];
      for (final guides in presets) {
        expect(guides.color, isNull, reason: guides.style.name);
      }
      const open = MzTreeGuides.solid();
      for (final background in const [
        Color(0xffffffff),
        Color(0xff121318),
        Color(0xff000000),
      ]) {
        final line = Color.alphaBlend(open.restingColor, background);
        final a = line.computeLuminance() + 0.05;
        final b = background.computeLuminance() + 0.05;
        expect(math.max(a, b) / math.min(a, b), greaterThan(1.2));
      }

      const named = MzTreeGuides.solid(color: _blue);
      expect(named.restingColor, _blue);
      expect(open.copyWith(color: _blue), named);
      expect(named.copyWith(color: null), open);
      expect(named.copyWith(indent: 3).color, _blue);

      expect(
        MzTreeGuides.lerp(open, open.copyWith(indent: 9), 0.5)!.color,
        null,
      );
      expect(MzTreeGuides.lerp(open, null, 0.5)!.color, null);
      expect(MzTreeGuides.lerp(null, open, 0.5)!.color, null);
      expect(
        MzTreeGuides.lerp(open, named, 0.5)!.color,
        Color.lerp(open.restingColor, _blue, 0.5),
      );
    });
  });

  group('MzSliver tree guides painting', () {
    final sampleTree = <(String, MzTreeItemInfo, double)>[
      ('root', const MzTreeItemInfo(hasChildren: true, expanded: true), 40),
      (
        'childA',
        const MzTreeItemInfo(
          depth: 1,
          hasChildren: true,
          expanded: true,
          ancestorLines: [true],
        ),
        40,
      ),
      (
        'leaf1',
        const MzTreeItemInfo(
          depth: 2,
          isLastSibling: true,
          ancestorLines: [true, false],
        ),
        40,
      ),
      ('childB', const MzTreeItemInfo(depth: 1, isLastSibling: true), 40),
    ];

    testWidgets(
      'fast path when null reads zero treeInfoOf and paints zero guides',
      (tester) async {
        var infoReads = 0;
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: CustomScrollView(
              slivers: [
                MzSliver.builder(
                  itemCount: sampleTree.length,
                  itemExtent: 40,
                  treeInfoBuilder: (i) {
                    infoReads++;
                    return sampleTree[i].$2;
                  },
                  itemBuilder: (_, i) =>
                      SizedBox(height: 40, child: Text(sampleTree[i].$1)),
                ),
              ],
            ),
          ),
        );
        expect(infoReads, 0);
        expect(_sliverRender(tester), isNot(paints..line(color: _gray)));
        expect(_sliverRender(tester), isNot(paints..path(color: _gray)));
      },
    );

    testWidgets('solid style paints vertical trunk and elbow lines', (
      tester,
    ) async {
      await tester.pumpWidget(
        _treeApp(
          nodes: sampleTree,
          treeGuides: const MzTreeGuides.solid(color: _gray, indent: 24),
        ),
      );
      // Level 0 at x=12, Level 1 at x=36; childA (40..80), leaf1 (80..120)
      expect(
        _sliverRender(tester),
        paints
          ..line(
            p1: const Offset(12, 40),
            p2: const Offset(12, 80),
            color: _gray,
          )
          ..line(
            p1: const Offset(12, 60),
            p2: const Offset(24, 60),
            color: _gray,
          )
          ..line(
            p1: const Offset(12, 80),
            p2: const Offset(12, 120),
            color: _gray,
          )
          ..line(
            p1: const Offset(36, 80),
            p2: const Offset(36, 100),
            color: _gray,
          )
          ..line(
            p1: const Offset(36, 100),
            p2: const Offset(48, 100),
            color: _gray,
          )
          ..line(
            p1: const Offset(12, 120),
            p2: const Offset(12, 140),
            color: _gray,
          )
          ..line(
            p1: const Offset(12, 140),
            p2: const Offset(24, 140),
            color: _gray,
          ),
      );
    });

    testWidgets('dashed style paints segmented dashes cleanly', (tester) async {
      await tester.pumpWidget(
        _treeApp(
          nodes: sampleTree,
          treeGuides: const MzTreeGuides.dashed(
            color: _gray,
            indent: 24,
            dashGap: 4,
          ),
        ),
      );
      // Dashed connector emits multiple small segments or a dashed Path.
      expect(_sliverRender(tester), paints..path(color: _gray));
    });

    testWidgets('rounded style paints curved Bezier elbows', (tester) async {
      await tester.pumpWidget(
        _treeApp(
          nodes: sampleTree,
          treeGuides: const MzTreeGuides.rounded(color: _gray, indent: 24),
        ),
      );
      expect(_sliverRender(tester), paints..path(color: _gray));
    });

    testWidgets(
      'rail style spans continuous vertical bars across spacing gaps',
      (tester) async {
        await tester.pumpWidget(
          _treeApp(
            nodes: sampleTree,
            layout: const MzListLayout(spacing: 8),
            treeGuides: const MzTreeGuides.rail(
              color: _gray,
              indent: 24,
              railWidth: 2,
            ),
          ),
        );
        // root 0..40, gap 40..48, childA 48..88, gap 88..96, leaf1 96..136,
        // gap 136..144, childB 144..184.
        // Rail level 0 continues across gaps 88..96 and 136..144!
        expect(
          _sliverRender(tester),
          paints
            ..line(
              p1: const Offset(12, 48),
              p2: const Offset(12, 96),
              color: _gray,
              strokeWidth: 2,
            )
            ..line(
              p1: const Offset(12, 96),
              p2: const Offset(12, 144),
              color: _gray,
              strokeWidth: 2,
            ),
        );
      },
    );

    testWidgets(
      'thread style connects avatar anchorX across variable heights and gaps',
      (tester) async {
        final threadNodes = <(String, MzTreeItemInfo, double)>[
          ('t0', const MzTreeItemInfo(connectsToNext: true), 64),
          (
            't1',
            const MzTreeItemInfo(
              connectsToPrevious: true,
              connectsToNext: true,
            ),
            92,
          ),
          ('t2', const MzTreeItemInfo(connectsToPrevious: true), 56),
        ];
        await tester.pumpWidget(
          _treeApp(
            nodes: threadNodes,
            layout: const MzListLayout(spacing: 12),
            treeGuides: const MzTreeGuides.thread(
              color: _blue,
              anchorY: 28,
              anchorGap: 32, // skips [28-16..28+16] around avatar center
            ),
          ),
        );
        // t0: 0..64 -> bottom stem 44..64 + gap 64..76
        // t1: 76..168 -> top 76..88 (104-16), bottom 120..168 + gap 168..180
        // t2: 180..236 -> top stem 180..192 (208-16)
        expect(
          _sliverRender(tester),
          paints
            ..line(
              p1: const Offset(28, 44),
              p2: const Offset(28, 64),
              color: _blue,
              strokeWidth: 2,
            )
            ..line(
              p1: const Offset(28, 64),
              p2: const Offset(28, 76),
              color: _blue,
              strokeWidth: 2,
            )
            ..line(
              p1: const Offset(28, 76),
              p2: const Offset(28, 88),
              color: _blue,
              strokeWidth: 2,
            )
            ..line(
              p1: const Offset(28, 120),
              p2: const Offset(28, 168),
              color: _blue,
              strokeWidth: 2,
            )
            ..line(
              p1: const Offset(28, 168),
              p2: const Offset(28, 180),
              color: _blue,
              strokeWidth: 2,
            )
            ..line(
              p1: const Offset(28, 180),
              p2: const Offset(28, 192),
              color: _blue,
              strokeWidth: 2,
            ),
        );
      },
    );

    testWidgets('RTL mirrors lines and elbows from right edge', (tester) async {
      await tester.pumpWidget(
        _treeApp(
          nodes: sampleTree,
          direction: TextDirection.rtl,
          treeGuides: const MzTreeGuides.solid(color: _gray, indent: 24),
        ),
      );
      // Width 400 -> Level 0 at 400 - 12 = 388, Level 1 at 400 - 36 = 364.
      expect(
        _sliverRender(tester),
        paints
          ..line(
            p1: const Offset(388, 40),
            p2: const Offset(388, 80),
            color: _gray,
          )
          ..line(
            p1: const Offset(388, 60),
            p2: const Offset(376, 60),
            color: _gray,
          )
          ..line(
            p1: const Offset(388, 80),
            p2: const Offset(388, 120),
            color: _gray,
          )
          ..line(
            p1: const Offset(364, 80),
            p2: const Offset(364, 100),
            color: _gray,
          )
          ..line(
            p1: const Offset(364, 100),
            p2: const Offset(352, 100),
            color: _gray,
          ),
      );
    });

    testWidgets('custom Canvas painter receives exact gutterRect and details', (
      tester,
    ) async {
      final recorded = <MzTreeGuideDetails>[];
      await tester.pumpWidget(
        _treeApp(
          nodes: sampleTree,
          layout: const MzListLayout(spacing: 6),
          treeGuides: MzTreeGuides.custom(
            indent: 20,
            painter: (canvas, gutterRect, details) {
              recorded.add(details);
              canvas.drawCircle(
                Offset(
                  details.xForLevel(details.info.depth),
                  gutterRect.center.dy,
                ),
                3,
                Paint()..color = _green,
              );
            },
          ),
        ),
      );
      expect(recorded.length, sampleTree.length);
      expect(recorded[1].index, 1);
      expect(recorded[1].nextGap, 6);
      expect(recorded[1].nextInfo, sampleTree[2].$2);
      expect(_sliverRender(tester), paints..circle(color: _green, radius: 3));
    });

    testWidgets(
      'repaint Listenable triggers paint-only without builds or layouts',
      (tester) async {
        final repaint = ValueNotifier<int>(0);
        addTearDown(repaint.dispose);
        var builds = 0;
        var tickColor = _gray;

        await tester.pumpWidget(
          _treeApp(
            nodes: sampleTree,
            onBuild: (_) => builds++,
            treeGuides: MzTreeGuides.custom(
              repaint: repaint,
              painter: (canvas, gutterRect, details) {
                if (details.info.depth > 0) {
                  canvas.drawLine(
                    Offset(details.xForLevel(0), gutterRect.top),
                    Offset(details.xForLevel(0), gutterRect.bottom),
                    Paint()..color = tickColor,
                  );
                }
              },
            ),
          ),
        );
        final sliver = _rawSliverRender(tester);
        final initialBuilds = builds;
        final initialLayouts = sliver.debugFullLayouts;
        expect(_sliverRender(tester), paints..line(color: _gray));

        tickColor = _blue;
        repaint.value++;
        await tester.pump();

        expect(
          builds,
          initialBuilds,
          reason: 'repaint must not rebuild children',
        );
        expect(
          sliver.debugFullLayouts,
          initialLayouts,
          reason: 'repaint must not relayout',
        );
        expect(_sliverRender(tester), paints..line(color: _blue));
      },
    );

    testWidgets(
      'pinned header + MzSectionDecoration clips scrolled guides under pin',
      (tester) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        final delegate = testIndexed(
          itemCount: 16,
          idAt: (i) => i == 0 ? 'h0' : 'r$i',
          kindAt: (i) => i == 0 ? TestRowKind.header : TestRowKind.item,
          sectionIdAt: (i) => i == 0 ? null : 'h0',
          extentAt: (_) => 40,
          itemBuilder: (_, i) =>
              SizedBox(height: 40, child: Text(i == 0 ? 'h0' : 'r$i')),
        );
        await tester.pumpWidget(
          MaterialApp(
            home: CustomScrollView(
              controller: controller,
              slivers: [
                MzSliver(
                  delegate: _TreeTestDelegate(
                    delegate,
                    (i) => i == 0
                        ? const MzTreeItemInfo(
                            hasChildren: true,
                            expanded: true,
                          )
                        : MzTreeItemInfo(depth: 1, isLastSibling: i == 15),
                  ),
                  sectionDecoration: MzSectionDecoration(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: _gray),
                    ),
                    clipBehavior: Clip.antiAlias,
                  ),
                  treeGuides: const MzTreeGuides.solid(
                    color: _blue,
                    indent: 24,
                  ),
                ),
              ],
            ),
          ),
        );
        controller.jumpTo(55);
        await tester.pump();

        // Pinned header occupies [0..40]; non-pinned guides clip to y >= 40.
        expect(
          _sliverRender(tester),
          paints
            ..clipRect(rect: const Rect.fromLTRB(0, 0, 800, 585))
            ..clipRect(rect: const Rect.fromLTRB(0, 40, 800, 585))
            ..line(color: _blue),
        );
      },
    );

    testWidgets(
      'rounded and dashed styles combine orthogonally (LTR & RTL) and '
      'resting gradient uses opaque shader color',
      (tester) async {
        const defaultHighlight = MzTreeGuideHighlight();
        expect(defaultHighlight.glowWidth, isNull);
        expect(defaultHighlight.blurRadius, 0.0);
        expect(defaultHighlight.repeat, isFalse);
        expect(defaultHighlight.alwaysGlowWhen, isNull);

        const dashedRounded = MzTreeGuides.dashed(
          color: _gray,
          indent: 24,
          cornerRadius: 8,
        );
        expect(dashedRounded.style, MzTreeGuideStyle.dashed);
        expect(dashedRounded.cornerRadius, 8.0);

        const roundedDashed = MzTreeGuides.rounded(
          color: _gray,
          indent: 24,
          dashed: true,
        );
        expect(roundedDashed.style, MzTreeGuideStyle.dashed);
        expect(roundedDashed.cornerRadius, 6.0);

        const solidRounded = MzTreeGuides.solid(
          color: _gray,
          indent: 24,
          cornerRadius: 8,
        );
        expect(solidRounded.style, MzTreeGuideStyle.solid);
        expect(solidRounded.cornerRadius, 8.0);

        for (final dir in TextDirection.values) {
          await tester.pumpWidget(
            _treeApp(
              nodes: sampleTree,
              direction: dir,
              treeGuides: dashedRounded,
            ),
          );
          expect(_sliverRender(tester), paints..path(color: _gray));
        }

        // Resting gradient must render with opaque white Paint.color so Skia
        // does not alpha-multiply the shader by the translucent default color.
        await tester.pumpWidget(
          _treeApp(
            nodes: sampleTree,
            treeGuides: const MzTreeGuides.solid(
              indent: 24,
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFF06B6D4), Color(0xFFEC4899)],
              ),
            ),
          ),
        );
        expect(
          _sliverRender(tester),
          paints..line(color: const Color(0xFFFFFFFF)),
        );
      },
    );

    test('computeBranchBits thread chains, multi-level ancestor walking, '
        'glowGradient transforms, and sharp/horizontal/halo paint paths', () {
      // 1. Thread chain scanning (upward + downward) with and without
      // explicit targetLevel.
      final threadInfos = <MzTreeItemInfo>[
        const MzTreeItemInfo(connectsToNext: true),
        const MzTreeItemInfo(connectsToPrevious: true, connectsToNext: true),
        const MzTreeItemInfo(connectsToPrevious: true),
        const MzTreeItemInfo(depth: 1, connectsToNext: true),
        const MzTreeItemInfo(depth: 1, connectsToPrevious: true),
      ];
      final bits = List<int>.filled(threadInfos.length, 0);
      final spanWithLevel = MzTreeGuides.computeBranchBits(
        itemCount: threadInfos.length,
        rangeStart: 0,
        rangeEnd: threadInfos.length - 1,
        treeInfoAt: (i) => threadInfos[i],
        targetIndex: 1,
        targetLevel: 0,
        style: MzTreeGuideStyle.thread,
        outBits: bits,
      );
      expect(spanWithLevel, (0, 2));
      expect(bits.sublist(0, 3), [1, 1, 1]);

      bits.fillRange(0, bits.length, 0);
      final spanAuto = MzTreeGuides.computeBranchBits(
        itemCount: threadInfos.length,
        rangeStart: 0,
        rangeEnd: threadInfos.length - 1,
        treeInfoAt: (i) => threadInfos[i],
        targetIndex: 1,
        targetLevel: null,
        style: MzTreeGuideStyle.thread,
        outBits: bits,
      );
      expect(spanAuto, (0, 2));
      expect(bits[0], 1);

      // Multi-level tree ancestor walk (depth 3 -> depth 2 -> depth 1).
      final deepTree = <MzTreeItemInfo>[
        const MzTreeItemInfo(hasChildren: true, expanded: true),
        const MzTreeItemInfo(depth: 1, hasChildren: true, expanded: true),
        const MzTreeItemInfo(
          depth: 2,
          hasChildren: true,
          expanded: true,
          ancestorLines: [true, true],
        ),
        const MzTreeItemInfo(
          depth: 3,
          isLastSibling: true,
          ancestorLines: [true, true, false],
        ),
      ];
      final deepBits = List<int>.filled(deepTree.length, 0);
      final deepSpan = MzTreeGuides.computeBranchBits(
        itemCount: deepTree.length,
        rangeStart: 0,
        rangeEnd: deepTree.length - 1,
        treeInfoAt: (i) => deepTree[i],
        targetIndex: 3,
        targetLevel: null,
        style: MzTreeGuideStyle.solid,
        outBits: deepBits,
      );
      expect(deepSpan, (0, 3));
      expect(deepBits[1], isNonZero);
      expect(deepBits[2], isNonZero);
      expect(deepBits[3], isNonZero);

      // 2. buildBranchShaders with LinearGradient (_BranchPulseTransform
      // across all 3 directions + vertical/horizontal) & RadialGradient.
      const linearGlow = LinearGradient(
        colors: [Color(0x0038BDF8), Color(0xFF38BDF8), Color(0x0038BDF8)],
      );
      const radialGlow = RadialGradient(
        colors: [Color(0xFF38BDF8), Color(0x0038BDF8)],
      );
      for (final axis in Axis.values) {
        for (final dir in MzTreeGlowDirection.values) {
          final res = MzTreeGuides.buildBranchShaders(
            branchBounds: const Rect.fromLTWH(0, 0, 120, 120),
            highlight: MzTreeGuideHighlight(
              direction: dir,
              glowGradient: linearGlow,
            ),
            glowProgress: 0.4,
            anchorRatio: 0.5,
            axis: axis,
            baseColor: _blue,
          );
          expect(res.glowShader, isNotNull);
          res.glowShader!.dispose();
          res.activeShader?.dispose();
        }
        // Non-linear glowGradient + empty bounds guard.
        final rad = MzTreeGuides.buildBranchShaders(
          branchBounds: const Rect.fromLTWH(0, 0, 100, 100),
          highlight: const MzTreeGuideHighlight(glowGradient: radialGlow),
          glowProgress: 0.5,
          anchorRatio: 0.5,
          axis: axis,
          baseColor: _blue,
        );
        expect(rad.glowShader, isNotNull);
        rad.glowShader!.dispose();
        rad.activeShader?.dispose();
      }
      // Zero-extent bounds triggers _BranchPulseTransform span <= 0 guard.
      final emptyRes = MzTreeGuides.buildBranchShaders(
        branchBounds: Rect.zero,
        highlight: const MzTreeGuideHighlight(glowGradient: linearGlow),
        glowProgress: 0.5,
        anchorRatio: 0.5,
        axis: Axis.vertical,
        baseColor: _blue,
      );
      emptyRes.glowShader?.dispose();
      emptyRes.activeShader?.dispose();

      // 3. Direct paintRowWithScratch exercising:
      // - sharp dashed & solid elbows (non-last & last sibling) with glow
      // - horizontal sharp & rounded elbows + horizontal outer halo
      // - outer halo (blurRadius > 0, glowWidth > strokeWidth) on solid,
      //   dashed, rounded & thread
      // - custom glowGradient shader on thread, dashed & solid
      // - beam fade-out tail (glowProgress = 0.96)
      // - effectBuilder in childToParent & bidirectional directions
      // - zero-length segment degenerate dash guard (connectorLength: 0)
      final recorder = PictureRecorder();
      final canvas = Canvas(recorder);
      final linePaint = Paint();
      final glowPaint = Paint();
      final scratch = Path();

      void paintSample({
        required MzTreeGuides guides,
        required MzTreeItemInfo info,
        MzTreeItemInfo? nextInfo,
        Axis axis = Axis.vertical,
        double glowProgress = 0.5,
        int bits = 3,
        Shader? glowShader,
      }) {
        final rect = axis == Axis.vertical
            ? const Rect.fromLTWH(0, 40, 200, 40)
            : const Rect.fromLTWH(40, 0, 40, 200);
        final details = MzTreeGuideDetails(
          index: 1,
          info: info,
          itemRect: rect,
          gutterRect: rect,
          guides: guides,
          nextGap: 8,
          nextInfo: nextInfo,
          glowProgress: glowProgress,
          glowDirection: guides.highlight?.direction,
          isActive: true,
          isBranchActive: true,
          axis: axis,
          branchRect: axis == Axis.vertical
              ? const Rect.fromLTWH(0, 0, 200, 160)
              : const Rect.fromLTWH(0, 0, 160, 200),
          gradientRect: rect,
          highlightedLevelBits: bits,
        );
        guides.paintRowWithScratch(
          canvas: canvas,
          gutterRect: rect,
          details: details,
          linePaint: linePaint,
          glowPaint: glowPaint,
          scratchPath: scratch,
          glowShader: glowShader,
        );
      }

      const midChild = MzTreeItemInfo(depth: 2, ancestorLines: [true, true]);
      const lastChild = MzTreeItemInfo(
        depth: 2,
        isLastSibling: true,
        ancestorLines: [true, false],
      );
      const threadMid = MzTreeItemInfo(
        connectsToPrevious: true,
        connectsToNext: true,
      );

      // Sharp dashed (r == 0) + solid (r == 0) + rounded + thread with outer
      // halo & glowGradient shader across both axes and beam fade-out tail.
      final glowShader = linearGlow.createShader(
        const Rect.fromLTWH(0, 0, 200, 160),
      );
      for (final styleGuides in [
        const MzTreeGuides.dashed(
          indent: 24,
          highlight: MzTreeGuideHighlight(
            glowColor: _blue,
            glowWidth: 5,
            blurRadius: 4,
            effect: MzTreeGlowEffect.beam,
          ),
        ),
        const MzTreeGuides.dashed(
          indent: 24,
          highlight: MzTreeGuideHighlight(
            glowGradient: linearGlow,
            glowWidth: 4,
            blurRadius: 3,
          ),
        ),
        const MzTreeGuides.solid(
          indent: 24,
          highlight: MzTreeGuideHighlight(
            glowColor: _blue,
            glowWidth: 5,
            blurRadius: 4,
            effect: MzTreeGlowEffect.beam,
          ),
        ),
        const MzTreeGuides.solid(
          indent: 24,
          connectorLength: 0,
          highlight: MzTreeGuideHighlight(glowGradient: linearGlow),
        ),
        const MzTreeGuides.rounded(
          indent: 24,
          highlight: MzTreeGuideHighlight(
            glowColor: _blue,
            glowWidth: 5,
            blurRadius: 4,
          ),
        ),
        const MzTreeGuides.thread(
          indent: 24,
          highlight: MzTreeGuideHighlight(
            glowColor: _blue,
            glowWidth: 5,
            blurRadius: 4,
          ),
        ),
        const MzTreeGuides.thread(
          indent: 24,
          highlight: MzTreeGuideHighlight(glowGradient: linearGlow),
        ),
      ]) {
        final isThread = styleGuides.style == MzTreeGuideStyle.thread;
        final shader = styleGuides.highlight?.glowGradient != null
            ? glowShader
            : null;
        for (final axis in Axis.values) {
          paintSample(
            guides: styleGuides,
            info: isThread ? threadMid : midChild,
            nextInfo: isThread ? threadMid : lastChild,
            axis: axis,
            glowProgress: 0.96,
            glowShader: shader,
          );
          paintSample(
            guides: styleGuides,
            info: isThread ? threadMid : lastChild,
            axis: axis,
            glowProgress: 0.45,
            glowShader: shader,
          );
        }
      }
      // Horizontal non-highlighted sharp & rounded elbows + zero-length dash,
      // plus rounded/dashed-rounded with clamped r == 0 (connectorLength: 0)
      // and dashed-rounded lastChild with traveling glow.
      paintSample(
        guides: const MzTreeGuides.solid(indent: 24),
        info: lastChild,
        axis: Axis.horizontal,
        bits: 0,
      );
      paintSample(
        guides: const MzTreeGuides.rounded(indent: 24),
        info: lastChild,
        axis: Axis.horizontal,
        bits: 0,
      );
      paintSample(
        guides: const MzTreeGuides.rounded(indent: 24, cornerRadius: 0),
        info: lastChild,
        axis: Axis.horizontal,
        bits: 0,
      );
      paintSample(
        guides: const MzTreeGuides.dashed(indent: 24, connectorLength: 0),
        info: lastChild,
        bits: 0,
      );
      for (final clamped in [
        const MzTreeGuides.rounded(
          indent: 24,
          cornerRadius: 0,
          highlight: MzTreeGuideHighlight(glowColor: _blue),
        ),
        const MzTreeGuides.dashed(
          indent: 24,
          cornerRadius: 6,
          connectorLength: 0,
          highlight: MzTreeGuideHighlight(glowColor: _blue),
        ),
        const MzTreeGuides.dashed(
          indent: 24,
          cornerRadius: 6,
          highlight: MzTreeGuideHighlight(glowColor: _blue),
        ),
      ]) {
        paintSample(guides: clamped, info: midChild);
        paintSample(guides: clamped, info: lastChild);
      }

      // effectBuilder in childToParent & bidirectional directions.
      for (final dir in [
        MzTreeGlowDirection.childToParent,
        MzTreeGlowDirection.bidirectional,
      ]) {
        paintSample(
          guides: MzTreeGuides.solid(
            indent: 24,
            highlight: MzTreeGuideHighlight(
              direction: dir,
              effectBuilder: (pos, progress) =>
                  _blue.withValues(alpha: 1 - (pos - progress).abs()),
            ),
          ),
          info: midChild,
        );
      }

      glowShader.dispose();
      recorder.endRecording().dispose();
    });

    test('buildBranchShaders skips glowShader in default inline mode', () {
      const bounds = Rect.fromLTWH(0, 0, 200, 120);
      final inline = MzTreeGuides.buildBranchShaders(
        branchBounds: bounds,
        highlight: const MzTreeGuideHighlight(
          glowColor: _blue,
          duration: Duration(milliseconds: 500),
        ),
        glowProgress: 0.4,
        anchorRatio: 0.5,
        axis: Axis.vertical,
        baseColor: _blue,
      );
      expect(inline.activeShader, isNull);
      expect(inline.glowShader, isNull);

      final halo = MzTreeGuides.buildBranchShaders(
        branchBounds: bounds,
        highlight: const MzTreeGuideHighlight(
          glowColor: _blue,
          blurRadius: 4,
          duration: Duration(milliseconds: 500),
        ),
        glowProgress: 0.4,
        anchorRatio: 0.5,
        axis: Axis.vertical,
        baseColor: _blue,
      );
      expect(halo.glowShader, isNotNull);
      halo.glowShader!.dispose();

      final grad = MzTreeGuides.buildBranchShaders(
        branchBounds: bounds,
        highlight: const MzTreeGuideHighlight(
          glowGradient: LinearGradient(colors: [_blue, _gray]),
          duration: Duration(milliseconds: 500),
        ),
        glowProgress: 0.4,
        anchorRatio: 0.5,
        axis: Axis.vertical,
        baseColor: _blue,
      );
      expect(grad.glowShader, isNotNull);
      grad.glowShader!.dispose();
    });

    test('horizontal rounded last-sibling elbow has no spike and reversed axes '
        'bridge gaps toward index + 1', () {
      // 1. Horizontal rounded last-sibling elbow: stem must stop at
      // midMain - r (no spike to midMain).
      final hPaths = <Path>[];
      final hRecorder = PictureRecorder();
      final hCanvas = Canvas(hRecorder);
      const hGuides = MzTreeGuides.rounded(color: _gray, indent: 24);
      const hRect = Rect.fromLTWH(0, 0, 60, 100);
      const lastInfo = MzTreeItemInfo(depth: 1, isLastSibling: true);
      const hDetails = MzTreeGuideDetails(
        index: 1,
        info: lastInfo,
        itemRect: hRect,
        gutterRect: hRect,
        guides: hGuides,
        axis: Axis.horizontal,
      );
      final scratch = Path();
      final linePaint = Paint();
      final glowPaint = Paint();
      hGuides.paintRowWithScratch(
        canvas: hCanvas,
        gutterRect: hRect,
        details: hDetails,
        linePaint: linePaint,
        glowPaint: glowPaint,
        scratchPath: scratch,
      );
      hPaths.add(Path.from(scratch));
      // midMain = 30, lx = 12, r = 6 -> corner curves from (24, 12) to
      // (30, 18), so the sharp corner point (30, 12) is NOT on the curve.
      final bounds = hPaths.single.getBounds();
      expect(bounds.left, closeTo(0, 0.5));
      expect(bounds.right, closeTo(30, 0.5));
      expect(bounds.top, closeTo(12, 0.5));
      expect(bounds.bottom, closeTo(24, 0.5));
      // Verify metrics length equals stem(24) + quarter-arc(~9.42) + arm(6)
      // (~39.42) rather than having a 6px spike (~45.42).
      final metricLen = hPaths.single.computeMetrics().fold<double>(
        0,
        (sum, m) => sum + m.length,
      );
      expect(metricLen, lessThan(41.5));
      hRecorder.endRecording().dispose();

      // 2. Reversed vertical & horizontal gap bridging + outer halo clip.
      for (final axis in Axis.values) {
        final revRecorder = PictureRecorder();
        final revCanvas = Canvas(revRecorder);
        const itemRect = Rect.fromLTWH(20, 40, 80, 40);
        final details = MzTreeGuideDetails(
          index: 1,
          info: const MzTreeItemInfo(
            depth: 2,
            ancestorLines: [true, true],
            connectsToPrevious: true,
            connectsToNext: true,
          ),
          itemRect: itemRect,
          gutterRect: itemRect,
          guides: const MzTreeGuides.rounded(
            color: _gray,
            indent: 20,
            cornerRadius: 4,
            highlight: MzTreeGuideHighlight(
              glowColor: _blue,
              blurRadius: 3,
              duration: Duration(milliseconds: 200),
            ),
          ),
          nextGap: 12,
          axis: axis,
          isReversed: true,
          isBranchActive: true,
          highlightedLevelBits: 0x3,
          glowProgress: 0.5,
        );
        details.guides.paintDefault(revCanvas, itemRect, details);
        const MzTreeGuides.thread(
          color: _gray,
          indent: 20,
          anchorGap: 8,
        ).paintDefault(revCanvas, itemRect, details);
        revRecorder.endRecording().dispose();
      }
    });

    test('MzTreeGuides.lerp and MzTreeGuideHighlight.lerp clamp overshooting '
        'curves and interpolate null-endpoint gradients/strokeWidths', () {
      const gradA = LinearGradient(colors: [_gray, _blue]);
      const gradB = LinearGradient(colors: [_blue, _gray]);
      const hlA = MzTreeGuideHighlight(
        pulseLength: 0.1,
        color: _gray,
        gradient: gradA,
        strokeWidth: 0,
        glowColor: _gray,
        glowGradient: gradA,
        glowWidth: 0,
      );
      const hlB = MzTreeGuideHighlight(
        pulseLength: 1,
        color: _blue,
        gradient: gradB,
        strokeWidth: 4,
        glowColor: _blue,
        glowGradient: gradB,
        glowWidth: 8,
        blurRadius: 6,
      );
      const guidesA = MzTreeGuides(
        indent: 0,
        color: _gray,
        gradient: gradA,
        hoverColor: _gray,
        hoverGradient: gradA,
        activeColor: _gray,
        activeGradient: gradA,
        strokeWidth: 0,
        hoverStrokeWidth: 0,
        activeStrokeWidth: 0,
        dashLength: 0.5,
        dashGap: 0,
        cornerRadius: 0,
        connectorLength: 0,
        railWidth: 0,
        highlight: hlA,
      );
      const guidesB = MzTreeGuides(
        indent: 32,
        startIndent: 12,
        anchorGap: 10,
        color: _blue,
        gradient: gradB,
        hoverColor: _blue,
        hoverGradient: gradB,
        activeColor: _blue,
        activeGradient: gradB,
        strokeWidth: 3,
        hoverStrokeWidth: 4,
        activeStrokeWidth: 5,
        dashLength: 8,
        dashGap: 6,
        cornerRadius: 10,
        connectorLength: 16,
        railWidth: 4,
        highlight: hlB,
      );

      for (final t in [-0.35, 1.35]) {
        final lerped = MzTreeGuides.lerp(guidesA, guidesB, t)!;
        expect(lerped.indent, greaterThanOrEqualTo(0));
        expect(lerped.startIndent, greaterThanOrEqualTo(0));
        expect(lerped.anchorGap, greaterThanOrEqualTo(0));
        expect(lerped.strokeWidth, greaterThanOrEqualTo(0));
        expect(lerped.hoverStrokeWidth, greaterThanOrEqualTo(0));
        expect(lerped.activeStrokeWidth, greaterThanOrEqualTo(0));
        expect(lerped.dashLength, greaterThan(0));
        expect(lerped.dashGap, greaterThanOrEqualTo(0));
        expect(lerped.cornerRadius, greaterThanOrEqualTo(0));
        expect(lerped.connectorLength, greaterThanOrEqualTo(0));
        expect(lerped.railWidth, greaterThanOrEqualTo(0));
        expect(lerped.highlight!.pulseLength, inInclusiveRange(1e-4, 1.0));
        expect(lerped.highlight!.strokeWidth, greaterThanOrEqualTo(0));
        expect(lerped.highlight!.glowWidth, greaterThanOrEqualTo(0));
        expect(lerped.highlight!.blurRadius, greaterThanOrEqualTo(0));
      }

      // Null-endpoint branches interpolate gradients and nullable widths too.
      final fromNull = MzTreeGuides.lerp(null, guidesB, 0.5)!;
      expect(fromNull.gradient, isNotNull);
      expect(fromNull.hoverGradient, isNotNull);
      expect(fromNull.activeGradient, isNotNull);
      expect(fromNull.hoverStrokeWidth, closeTo(2, 1e-6));
      expect(fromNull.activeStrokeWidth, closeTo(2.5, 1e-6));
      expect(fromNull.railWidth, closeTo(2, 1e-6));
      expect(fromNull.highlight!.strokeWidth, closeTo(2, 1e-6));
      expect(fromNull.highlight!.gradient, isNotNull);
      expect(fromNull.highlight!.glowGradient, isNotNull);

      final toNull = MzTreeGuides.lerp(guidesB, null, 0.5)!;
      expect(toNull.gradient, isNotNull);
      expect(toNull.hoverStrokeWidth, closeTo(2, 1e-6));
      expect(toNull.activeStrokeWidth, closeTo(2.5, 1e-6));
      expect(toNull.railWidth, closeTo(2, 1e-6));
      expect(toNull.highlight!.strokeWidth, closeTo(2, 1e-6));

      // Overshooting null-endpoint lerp never throws.
      expect(MzTreeGuides.lerp(null, guidesB, -0.2)!.strokeWidth, 0);
      expect(MzTreeGuides.lerp(guidesB, null, 1.2)!.strokeWidth, 0);
    });

    test('hitTestLevel honors anchorX for ancestor columns', () {
      const gutter = Rect.fromLTWH(0, 0, 200, 40);
      const info = MzTreeItemInfo(
        depth: 2,
        ancestorLines: [true, true],
        connectsToPrevious: true,
        connectsToNext: true,
      );

      // Thread mode: indent=24, anchorX=28 -> centers at 28, 52, 76.
      const threadGuides = MzTreeGuides.thread(indent: 24);
      expect(
        threadGuides.hitTestLevel(
          localPosition: const Offset(28, 20),
          gutterRect: gutter,
          info: info,
        ),
        0,
      );
      expect(
        threadGuides.hitTestLevel(
          localPosition: const Offset(52, 20),
          gutterRect: gutter,
          info: info,
        ),
        1,
      );
      expect(
        threadGuides.hitTestLevel(
          localPosition: const Offset(76, 20),
          gutterRect: gutter,
          info: info,
        ),
        2,
      );
      expect(
        threadGuides.hitTestLevel(
          localPosition: const Offset(4, 20),
          gutterRect: gutter,
          info: info,
        ),
        isNull,
      );

      // Custom anchorX rail: startIndent=8, indent=24, anchorX=4 -> 12, 36.
      const customAnchor = MzTreeGuides.rail(
        indent: 24,
        startIndent: 8,
        anchorX: 4,
      );
      expect(
        customAnchor.hitTestLevel(
          localPosition: const Offset(12, 20),
          gutterRect: gutter,
          info: info,
        ),
        0,
      );
      expect(
        customAnchor.hitTestLevel(
          localPosition: const Offset(36, 20),
          gutterRect: gutter,
          info: info,
        ),
        1,
      );
    });

    test('named constructors validate invariants and needsPointerHitTesting '
        'respects traceOnHover', () {
      expect(() => MzTreeGuides(railWidth: -1), throwsAssertionError);
      expect(() => MzTreeGuides(connectorLength: -1), throwsAssertionError);
      expect(() => MzTreeGuides.solid(strokeWidth: -1), throwsAssertionError);
      expect(() => MzTreeGuides.dashed(dashLength: 0), throwsAssertionError);
      expect(
        () => MzTreeGuides.rounded(cornerRadius: -1),
        throwsAssertionError,
      );
      expect(() => MzTreeGuides.rail(railWidth: -1), throwsAssertionError);
      expect(() => MzTreeGuides.thread(anchorGap: -1), throwsAssertionError);
      expect(
        () => MzTreeGuides.custom(
          painter: MzTreeGuides.paintDefaultGuides,
          hoverStrokeWidth: -1,
        ),
        throwsAssertionError,
      );

      // Active-only highlight does not require pointer hit-testing.
      const activeOnly = MzTreeGuides.solid(
        activeIndex: 1,
        highlight: MzTreeGuideHighlight(traceOnHover: false),
      );
      expect(activeOnly.needsPointerHitTesting, isFalse);

      // Hover-tracing highlight enables pointer hit-testing.
      const hoverHighlight = MzTreeGuides.solid(
        highlight: MzTreeGuideHighlight(),
      );
      expect(hoverHighlight.needsPointerHitTesting, isTrue);
    });

    test('30-level bitmask cap is JS-safe and MzTreeGuideDetails tracks '
        'isReversed', () {
      const detailsA = MzTreeGuideDetails(
        index: 0,
        info: MzTreeItemInfo(depth: 35),
        itemRect: Rect.fromLTWH(0, 0, 100, 40),
        gutterRect: Rect.fromLTWH(0, 0, 100, 40),
        highlightedLevelBits: 1,
      );
      const detailsB = MzTreeGuideDetails(
        index: 0,
        info: MzTreeItemInfo(depth: 35),
        itemRect: Rect.fromLTWH(0, 0, 100, 40),
        gutterRect: Rect.fromLTWH(0, 0, 100, 40),
        isReversed: true,
        highlightedLevelBits: 1,
      );
      expect(detailsA.isLevelHighlighted(0), isTrue);
      expect(detailsA.isLevelHighlighted(30), isFalse);
      expect(detailsA.isLevelHighlighted(32), isFalse);
      expect(detailsA == detailsB, isFalse);
      expect(detailsB.toDiagnosticsNode().toStringDeep(), contains('reversed'));

      final outBits = [0, 0];
      final span = MzTreeGuides.computeBranchBits(
        itemCount: 2,
        rangeStart: 0,
        rangeEnd: 1,
        treeInfoAt: (i) => MzTreeItemInfo(depth: i == 0 ? 31 : 32),
        targetIndex: 1,
        targetLevel: null,
        style: MzTreeGuideStyle.solid,
        outBits: outBits,
      );
      expect(span, (0, 1));
      expect(outBits, [0, 0]);
    });

    test('MzTreeGuides.rail honors strokeWidth without railWidth override', () {
      const defaults = MzTreeGuides.rail();
      expect(defaults.strokeWidth, 2.5);
      expect(defaults.railWidth, isNull);

      const explicitStroke = MzTreeGuides.rail(strokeWidth: 4);
      expect(explicitStroke.strokeWidth, 4);
      expect(explicitStroke.railWidth, isNull);

      const explicitRail = MzTreeGuides.rail(railWidth: 3.5);
      expect(explicitRail.railWidth, 3.5);

      expect(
        const MzTreeGuides.solid().toString(),
        isNot(contains('cornerRadius: 0.0')),
      );
      expect(
        const MzTreeGuides.rounded().toString(),
        isNot(contains('cornerRadius: 6.0')),
      );
    });

    test(
      'paintDefault uses hoverColor baseColor when active (traceOnActive: '
      'false) and hovered (traceOnHover: true) overlap',
      () async {
        const pureBlue = Color(0xff0000ff);
        const pureGreen = Color(0xff00ff00);
        const guides = MzTreeGuides.solid(
          indent: 24,
          color: _gray,
          activeColor: pureBlue,
          hoverColor: pureGreen,
          highlight: MzTreeGuideHighlight(
            traceOnActive: false,
            glowWidth: 10,
            duration: Duration(milliseconds: 400),
          ),
        );
        const details = MzTreeGuideDetails(
          index: 1,
          info: MzTreeItemInfo(depth: 2, ancestorLines: [true, true]),
          itemRect: Rect.fromLTWH(0, 0, 100, 40),
          gutterRect: Rect.fromLTWH(0, 0, 100, 40),
          guides: guides,
          glowProgress: 0.5,
          isBranchActive: true,
          isBranchHovered: true,
          highlightedLevelBits: 0x3,
        );

        final recorder = PictureRecorder();
        final canvas = Canvas(recorder);
        guides.paintDefault(canvas, details.gutterRect, details);
        final picture = recorder.endRecording();
        final image = picture.toImageSync(60, 40);
        final bytes = (await image.toByteData())!;
        image.dispose();
        picture.dispose();

        // Sample (x = 39, y = 10): 3px off rail 1 (x = 36), above the
        // horizontal elbow at y = 20, strictly in the 10px halo glow built
        // from baseColor.
        const offset = (10 * 60 + 39) * 4;
        final g = bytes.getUint8(offset + 1);
        final b = bytes.getUint8(offset + 2);
        final a = bytes.getUint8(offset + 3);
        expect(a, greaterThan(0));
        expect(
          g,
          greaterThan(b),
          reason:
              'paintDefault must build hover glowShader with hoverColor '
              '(green), not activeColor (blue)',
        );
      },
    );

    test(
      'paintDefaultGuides does not leak highlight.gradient onto non-glowing '
      'active lines on overlapping hover, and still applies it when glowing',
      () {
        const pureRed = Color(0xffff0000);
        const pureBlue = Color(0xff0000ff);
        const pureGreen = Color(0xff00ff00);
        const rect = Rect.fromLTWH(0, 0, 100, 40);
        const info = MzTreeItemInfo(depth: 2, ancestorLines: [true, true]);

        // 1. Overlapping active (traceOnActive: false, activeGradient: null)
        // + hovered (traceOnHover: true) with highlight.gradient != null:
        // active rail must NOT inherit highlight.gradient, while hover glow
        // halo still receives a non-null glowShader that is disposed in
        // finally.
        var hlGradCalls = 0;
        final hlGrad = _CountingGradient(
          const [pureRed, pureRed],
          onCreate: () => hlGradCalls++,
        );
        final overlapGuides = MzTreeGuides.solid(
          indent: 24,
          color: _gray,
          activeColor: pureBlue,
          hoverColor: pureGreen,
          highlight: MzTreeGuideHighlight(
            traceOnActive: false,
            gradient: hlGrad,
            glowWidth: 10,
            duration: const Duration(milliseconds: 400),
          ),
        );
        final overlapDetails = MzTreeGuideDetails(
          index: 1,
          info: info,
          itemRect: rect,
          gutterRect: rect,
          guides: overlapGuides,
          glowProgress: 0.5,
          isBranchActive: true,
          isBranchHovered: true,
          highlightedLevelBits: 0x3,
        );
        final overlapPaints = <Paint>[];
        MzTreeGuides.paintDefaultGuides(
          _LinePaintCanvas(overlapPaints, x: 12),
          rect,
          overlapDetails,
        );
        expect(
          hlGradCalls,
          0,
          reason:
              'paintDefaultGuides must not build highlight.gradient for a '
              'non-glowing active line overlapping hover',
        );
        final linePaints = overlapPaints
            .where((p) => p.strokeWidth < 5)
            .toList();
        final haloPaints = overlapPaints
            .where((p) => p.strokeWidth >= 5)
            .toList();
        expect(linePaints, isNotEmpty);
        expect(
          linePaints.every(
            (p) =>
                p.shader == null && p.color.toARGB32() == pureBlue.toARGB32(),
          ),
          isTrue,
          reason:
              'non-glowing active line must keep solid activeColor with '
              'null shader',
        );
        expect(haloPaints, isNotEmpty);
        expect(
          haloPaints.every((p) => p.shader != null),
          isTrue,
          reason: 'overlapping hover halo must still paint with glowShader',
        );
        expect(
          haloPaints.every((p) => p.shader!.debugDisposed),
          isTrue,
          reason: 'paintDefault must dispose glowShader in finally',
        );

        // 2. Same overlap with explicit activeGradient: uses activeGradient,
        // still never builds highlight.gradient.
        var activeGradCalls = 0;
        final activeGrad = _CountingGradient(
          const [pureBlue, pureBlue],
          onCreate: () => activeGradCalls++,
        );
        final explicitGuides = overlapGuides.copyWith(
          activeGradient: activeGrad,
        );
        final explicitPaints = <Paint>[];
        MzTreeGuides.paintDefaultGuides(
          _LinePaintCanvas(explicitPaints, x: 12),
          rect,
          MzTreeGuideDetails(
            index: 1,
            info: info,
            itemRect: rect,
            gutterRect: rect,
            guides: explicitGuides,
            glowProgress: 0.5,
            isBranchActive: true,
            isBranchHovered: true,
            highlightedLevelBits: 0x3,
          ),
        );
        expect(hlGradCalls, 0);
        expect(activeGradCalls, 1);
        final explicitLines = explicitPaints
            .where((p) => p.strokeWidth < 5)
            .toList();
        expect(explicitLines, isNotEmpty);
        expect(explicitLines.every((p) => p.shader != null), isTrue);
        expect(explicitLines.every((p) => p.shader!.debugDisposed), isTrue);

        // 3. Positive case: traceOnActive: true still applies
        // highlight.gradient and disposes the shader in finally.
        hlGradCalls = 0;
        final traceActiveGuides = MzTreeGuides.solid(
          indent: 24,
          color: _gray,
          activeColor: pureBlue,
          highlight: MzTreeGuideHighlight(
            gradient: hlGrad,
            duration: const Duration(milliseconds: 400),
          ),
        );
        final traceActivePaints = <Paint>[];
        MzTreeGuides.paintDefaultGuides(
          _LinePaintCanvas(traceActivePaints, x: 12),
          rect,
          MzTreeGuideDetails(
            index: 1,
            info: info,
            itemRect: rect,
            gutterRect: rect,
            guides: traceActiveGuides,
            glowProgress: 0.5,
            isBranchActive: true,
            highlightedLevelBits: 0x3,
          ),
        );
        expect(hlGradCalls, 1);
        expect(traceActivePaints, isNotEmpty);
        expect(traceActivePaints.any((p) => p.shader != null), isTrue);
        expect(
          traceActivePaints
              .where((p) => p.shader != null)
              .every((p) => p.shader!.debugDisposed),
          isTrue,
        );

        // 4. Positive case: alwaysGlowWhen with traceOnActive: false still
        // applies highlight.gradient in paintDefaultGuides and disposes it.
        hlGradCalls = 0;
        final alwaysGuides = MzTreeGuides.solid(
          indent: 24,
          color: _gray,
          activeColor: pureBlue,
          hoverColor: pureGreen,
          highlight: MzTreeGuideHighlight(
            traceOnActive: false,
            gradient: hlGrad,
            duration: const Duration(milliseconds: 400),
            alwaysGlowWhen: (i, _) => i == 1,
          ),
        );
        final alwaysPaints = <Paint>[];
        MzTreeGuides.paintDefaultGuides(
          _LinePaintCanvas(alwaysPaints, x: 12),
          rect,
          MzTreeGuideDetails(
            index: 1,
            info: info,
            itemRect: rect,
            gutterRect: rect,
            guides: alwaysGuides,
            glowProgress: 0.5,
            isBranchActive: true,
            isBranchHovered: true,
            highlightedLevelBits: 0x3,
          ),
        );
        expect(hlGradCalls, 1);
        expect(alwaysPaints, isNotEmpty);
        expect(alwaysPaints.any((p) => p.shader != null), isTrue);
        expect(
          alwaysPaints
              .where((p) => p.shader != null)
              .every((p) => p.shader!.debugDisposed),
          isTrue,
        );

        // 5. Positive case: hovered-only (not active) with traceOnHover: true
        // still applies highlight.gradient.
        hlGradCalls = 0;
        final hoverOnlyPaints = <Paint>[];
        MzTreeGuides.paintDefaultGuides(
          _LinePaintCanvas(hoverOnlyPaints, x: 12),
          rect,
          MzTreeGuideDetails(
            index: 1,
            info: info,
            itemRect: rect,
            gutterRect: rect,
            guides: overlapGuides,
            glowProgress: 0.5,
            isBranchHovered: true,
            highlightedLevelBits: 0x3,
          ),
        );
        expect(hlGradCalls, 1);
        expect(
          hoverOnlyPaints
              .where((p) => p.strokeWidth < 5)
              .every((p) => p.shader != null && p.shader!.debugDisposed),
          isTrue,
        );

        // 6. Positive case: lit-only (highlightedLevelBits != 0 without active
        // or hover flags) still applies highlight.gradient.
        hlGradCalls = 0;
        final litOnlyPaints = <Paint>[];
        MzTreeGuides.paintDefaultGuides(
          _LinePaintCanvas(litOnlyPaints, x: 12),
          rect,
          MzTreeGuideDetails(
            index: 1,
            info: info,
            itemRect: rect,
            gutterRect: rect,
            guides: overlapGuides,
            glowProgress: 0.5,
            highlightedLevelBits: 0x3,
          ),
        );
        expect(hlGradCalls, 1);
        expect(
          litOnlyPaints
              .where((p) => p.strokeWidth < 5)
              .every((p) => p.shader != null && p.shader!.debugDisposed),
          isTrue,
        );
      },
    );

    test(
      'AlignmentDirectional LinearGradient and RadialGradient resolve cleanly '
      'in paintDefault and buildBranchShaders across LTR and RTL',
      () {
        const dirLinear = LinearGradient(
          begin: AlignmentDirectional.centerStart,
          end: AlignmentDirectional.centerEnd,
          colors: [Color(0xFF64748B), _blue],
        );
        const dirRadial = RadialGradient(
          center: AlignmentDirectional.topStart,
          focal: AlignmentDirectional.bottomEnd,
          colors: [_blue, Color(0xFF06B6D4)],
        );
        const rect = Rect.fromLTWH(0, 0, 200, 40);
        const info = MzTreeItemInfo(depth: 1, ancestorLines: [true]);

        // Public buildBranchShaders must not throw for AlignmentDirectional.
        for (final glow in <Gradient>[dirLinear, dirRadial]) {
          final shaders = MzTreeGuides.buildBranchShaders(
            branchBounds: rect,
            highlight: MzTreeGuideHighlight(
              gradient: dirRadial,
              glowGradient: glow,
            ),
            glowProgress: 0.4,
            anchorRatio: 0.5,
            axis: Axis.vertical,
            baseColor: _blue,
            activeGradient: dirLinear,
          );
          expect(shaders.activeShader, isNotNull);
          expect(shaders.glowShader, isNotNull);
          shaders.activeShader!.dispose();
          shaders.glowShader!.dispose();
        }

        // paintDefault in both LTR and RTL across resting, active, hover, and
        // highlight.gradient / highlight.glowGradient (linear & radial).
        for (final direction in TextDirection.values) {
          for (final glowGrad in <Gradient>[dirLinear, dirRadial]) {
            for (final isActive in [true, false]) {
              final guides = MzTreeGuides.solid(
                indent: 24,
                gradient: direction == TextDirection.ltr
                    ? dirLinear
                    : dirRadial,
                activeGradient: dirLinear,
                hoverGradient: dirRadial,
                highlight: MzTreeGuideHighlight(
                  gradient: dirLinear,
                  glowGradient: glowGrad,
                  blurRadius: 3,
                ),
              );
              final captured = <Paint>[];
              MzTreeGuides.paintDefaultGuides(
                _LinePaintCanvas(
                  captured,
                  x: direction == TextDirection.ltr ? 12 : 188,
                ),
                rect,
                MzTreeGuideDetails(
                  index: 1,
                  info: info,
                  itemRect: rect,
                  gutterRect: rect,
                  guides: guides,
                  textDirection: direction,
                  glowProgress: 0.5,
                  isActive: isActive,
                  isBranchActive: isActive,
                  isHovered: !isActive,
                  isBranchHovered: !isActive,
                  highlightedLevelBits: 1,
                ),
              );
              expect(captured, isNotEmpty);
              expect(
                captured
                    .where((p) => p.shader != null)
                    .every((p) => p.shader!.debugDisposed),
                isTrue,
                reason:
                    'paintDefault must dispose every directional shader '
                    '($direction, isActive=$isActive)',
              );
            }
          }
        }
      },
    );
  });
}

class _CountingGradient extends LinearGradient {
  const _CountingGradient(List<Color> colors, {required this.onCreate})
    : super(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: colors,
      );

  final VoidCallback onCreate;

  @override
  Shader createShader(Rect rect, {TextDirection? textDirection}) {
    onCreate();
    return super.createShader(rect, textDirection: textDirection);
  }
}

class _LinePaintCanvas implements Canvas {
  _LinePaintCanvas(this.paints, {required this.x});

  final List<Paint> paints;
  final double x;

  @override
  void drawLine(Offset p1, Offset p2, Paint paint) {
    if ((p1.dx - x).abs() < 1 && (p2.dx - x).abs() < 1) {
      paints.add(
        Paint()
          ..color = paint.color
          ..strokeWidth = paint.strokeWidth
          ..shader = paint.shader
          ..maskFilter = paint.maskFilter,
      );
    }
  }

  @override
  void noSuchMethod(Invocation invocation) {}
}

class _TreeTestDelegate extends MzSliverChildDelegate {
  _TreeTestDelegate(this.inner, this.treeAt);
  final MzSliverChildDelegate inner;
  final MzTreeItemInfo? Function(int index) treeAt;

  @override
  int get childCount => inner.childCount;
  @override
  Widget build(BuildContext context, int index) => inner.build(context, index);
  @override
  MzSliverItemKind kindOf(int index) => inner.kindOf(index);
  @override
  double? extentOf(int index) => inner.extentOf(index);
  @override
  MzTreeItemInfo? treeInfoOf(int index) => treeAt(index);
}
