import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';
import 'package:mz_slivers/src/widgets/sliver.dart';

const _restColor = Color(0xff94a3b8);
const _hoverColor = Color(0xfff59e0b);
const _activeColor = Color(0xff2563eb);
const _glowColor = Color(0xff38bdf8);

Widget _interactiveTreeApp({
  required List<(String id, MzTreeItemInfo info)> nodes,
  MzTreeGuides? treeGuides,
  void Function(int index)? onRowTap,
  void Function(int index)? onBuild,
  TextDirection direction = TextDirection.ltr,
  double rowHeight = 40,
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
          slivers: [
            MzSliver.builder(
              itemCount: nodes.length,
              itemExtent: rowHeight,
              treeInfoBuilder: (i) => nodes[i].$2,
              treeGuides: treeGuides,
              itemBuilder: (context, index) {
                onBuild?.call(index);
                final (id, info) = nodes[index];
                return GestureDetector(
                  key: ValueKey('row:$id'),
                  behavior: HitTestBehavior.opaque,
                  onTap: onRowTap == null ? null : () => onRowTap(index),
                  child: SizedBox(
                    height: rowHeight,
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Padding(
                        padding: EdgeInsetsDirectional.only(
                          start: 8.0 + info.depth * 24.0,
                        ),
                        child: Text(id),
                      ),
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
  final nodes = <(String, MzTreeItemInfo)>[
    ('root', const MzTreeItemInfo(hasChildren: true, expanded: true)),
    (
      'branch',
      const MzTreeItemInfo(
        depth: 1,
        hasChildren: true,
        expanded: true,
        ancestorLines: [true],
      ),
    ),
    ('leafA', const MzTreeItemInfo(depth: 2, ancestorLines: [true, true])),
    (
      'leafB',
      const MzTreeItemInfo(
        depth: 2,
        isLastSibling: true,
        ancestorLines: [true, false],
      ),
    ),
    ('sibling', const MzTreeItemInfo(depth: 1, isLastSibling: true)),
  ];

  group('Zero-widget guide interaction', () {
    testWidgets(
      'O(1) gutter tap resolves (index, level) and leaves row clicks intact',
      (tester) async {
        final taps = <(int, int)>[];
        final rowTaps = <int>[];

        await tester.pumpWidget(
          _interactiveTreeApp(
            nodes: nodes,
            onRowTap: rowTaps.add,
            treeGuides: MzTreeGuides.rail(
              color: _restColor,
              indent: 24,
              onGuideTap: (index, level) => taps.add((index, level)),
            ),
          ),
        );

        // Row 2 ('leafA') at y = 80..120, depth = 2 (rails at 0..24, 24..48).
        await tester.tapAt(const Offset(12, 100));
        await tester.pump();
        expect(taps, [(2, 0)]);
        expect(
          rowTaps,
          isEmpty,
          reason: 'rail tap should not leak to row body',
        );

        await tester.tapAt(const Offset(36, 100));
        await tester.pump();
        expect(taps, [(2, 0), (2, 1)]);

        // Tap outside rails (x = 120): should reach row GestureDetector.
        await tester.tapAt(const Offset(120, 100));
        await tester.pump();
        expect(rowTaps, [2]);
        expect(taps, [(2, 0), (2, 1)]);
      },
    );

    testWidgets('RTL gutter tap mirrors levels from right edge', (
      tester,
    ) async {
      final taps = <(int, int)>[];
      await tester.pumpWidget(
        _interactiveTreeApp(
          nodes: nodes,
          direction: TextDirection.rtl,
          treeGuides: MzTreeGuides.rail(
            color: _restColor,
            indent: 24,
            onGuideTap: (index, level) => taps.add((index, level)),
          ),
        ),
      );

      // Width 400 -> level 0 at [376..400), level 1 at [352..376).
      await tester.tapAt(const Offset(388, 100));
      await tester.pump();
      await tester.tapAt(const Offset(364, 100));
      await tester.pump();
      expect(taps, [(2, 0), (2, 1)]);
    });

    testWidgets(
      'zero-widget onGuideHover fires deduplicated events without rebuilds',
      (tester) async {
        final hovers = <(int?, int?)>[];
        var builds = 0;

        await tester.pumpWidget(
          _interactiveTreeApp(
            nodes: nodes,
            onBuild: (_) => builds++,
            treeGuides: MzTreeGuides.rail(
              color: _restColor,
              hoverColor: _hoverColor,
              indent: 24,
              onGuideHover: (index, level) => hovers.add((index, level)),
            ),
          ),
        );

        final sliver = _rawSliverRender(tester);
        final initialBuilds = builds;
        final initialLayouts = sliver.debugFullLayouts;

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: Offset.zero);
        await tester.pump();

        // Move onto rail 0 of row 2 ('leafA').
        await mouse.moveTo(const Offset(12, 100));
        await tester.pump();
        expect(hovers, [(2, 0)]);

        // Move 2px inside same rail 0: must not emit duplicate hover callback.
        await mouse.moveTo(const Offset(14, 102));
        await tester.pump();
        expect(hovers, [(2, 0)]);

        // Move to rail 1 of row 2.
        await mouse.moveTo(const Offset(36, 100));
        await tester.pump();
        expect(hovers, [(2, 0), (2, 1)]);

        // Hover color should now be painting on hovered rail 1!
        expect(
          _sliverRender(tester),
          paints
            ..line(color: _restColor)
            ..line(color: _restColor)
            ..line(color: _hoverColor),
        );

        // Move to body of row 2 (outside guide gutter): level becomes null.
        await mouse.moveTo(const Offset(120, 100));
        await tester.pump();
        expect(hovers.last, (2, null));

        // Move outside viewport completely: resets to (null, null).
        await mouse.moveTo(const Offset(500, 700));
        await tester.pump();
        expect(hovers.last, (null, null));

        expect(
          builds,
          initialBuilds,
          reason: 'hover must never rebuild children',
        );
        expect(
          sliver.debugFullLayouts,
          initialLayouts,
          reason: 'hover must never trigger layout',
        );
      },
    );
  });

  group('Gradients, active states & directional branch glow', () {
    testWidgets(
      'gradients and active states paint with Shader and activeColor/strokeWidth',
      (tester) async {
        const restGradient = LinearGradient(
          colors: [Color(0xff64748b), Color(0xff94a3b8)],
        );
        const activeGradient = LinearGradient(
          colors: [Color(0xff2563eb), Color(0xff38bdf8)],
        );
        final paintedDetails = <MzTreeGuideDetails>[];

        await tester.pumpWidget(
          _interactiveTreeApp(
            nodes: nodes,
            treeGuides: MzTreeGuides(
              indent: 24,
              color: _restColor,
              gradient: restGradient,
              activeColor: _activeColor,
              activeGradient: activeGradient,
              activeStrokeWidth: 3,
              activeIndex: 2,
              activeLevel: 1,
              painter: (canvas, gutterRect, details) {
                paintedDetails.add(details);
                MzTreeGuides.paintDefaultGuides(canvas, gutterRect, details);
              },
            ),
          ),
        );

        expect(paintedDetails[2].activeIndex, 2);
        expect(paintedDetails[2].activeLevel, 1);
        expect(paintedDetails[2].isActive, isTrue);
        expect(
          _sliverRender(tester),
          paints
            ..line(strokeWidth: 1.5)
            ..line(strokeWidth: 1.5)
            ..line(strokeWidth: 1.5)
            ..line(strokeWidth: 3),
        );
      },
    );

    testWidgets('paintOrder behindItems paints guides before child items', (
      tester,
    ) async {
      await tester.pumpWidget(
        _interactiveTreeApp(
          nodes: nodes,
          treeGuides: const MzTreeGuides.solid(
            color: _restColor,
            indent: 24,
            paintOrder: MzTreeGuidePaintOrder.behindItems,
          ),
        ),
      );
      expect(_sliverRender(tester), paints..line(color: _restColor));
    });

    for (final direction in MzTreeGlowDirection.values) {
      testWidgets(
        'branch highlight glow ($direction) animates in paint with 0 rebuilds',
        (tester) async {
          final recordedProgress = <double>[];
          var builds = 0;

          await tester.pumpWidget(
            _interactiveTreeApp(
              nodes: nodes,
              onBuild: (_) => builds++,
              treeGuides: MzTreeGuides.custom(
                indent: 24,
                color: _restColor,
                activeColor: _activeColor,
                highlight: MzTreeGuideHighlight(
                  direction: direction,
                  color: _activeColor,
                  glowColor: _glowColor,
                  blurRadius: 4,
                  duration: const Duration(milliseconds: 600),
                ),
                painter: (canvas, gutterRect, details) {
                  if (details.isBranchHovered || details.isHovered) {
                    recordedProgress.add(details.glowProgress);
                  }
                  MzTreeGuides.paintDefaultGuides(canvas, gutterRect, details);
                },
              ),
            ),
          );

          final sliver = _rawSliverRender(tester);
          final initialBuilds = builds;
          final initialLayouts = sliver.debugFullLayouts;

          final mouse = await tester.createGesture(
            kind: PointerDeviceKind.mouse,
          );
          addTearDown(mouse.removePointer);
          await mouse.addPointer(location: Offset.zero);
          await mouse.moveTo(const Offset(36, 100)); // hover rail 1 of row 2
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 150));
          await tester.pump(const Duration(milliseconds: 150));

          expect(recordedProgress, isNotEmpty);
          expect(recordedProgress.last, greaterThan(recordedProgress.first));
          expect(builds, initialBuilds);
          expect(sliver.debugFullLayouts, initialLayouts);

          // Moving pointer away stops hover glow and disposes cleanly.
          await mouse.moveTo(const Offset(500, 700));
          await tester.pump();
          await tester.pumpWidget(const SizedBox.shrink());
        },
      );
    }

    testWidgets('non-repeating glow completes and disposes without leaks', (
      tester,
    ) async {
      await tester.pumpWidget(
        _interactiveTreeApp(
          nodes: nodes,
          treeGuides: const MzTreeGuides.solid(
            color: _restColor,
            indent: 24,
            activeIndex: 3,
            highlight: MzTreeGuideHighlight(
              direction: MzTreeGlowDirection.childToParent,
              glowColor: _glowColor,
              duration: Duration(milliseconds: 300),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // Remove highlight & unmount cleanly -> leak_tracker verifies 0 active tickers/controllers.
      await tester.pumpWidget(_interactiveTreeApp(nodes: nodes));
      await tester.pumpAndSettle();
    });

    testWidgets(
      'default glow is idle without interaction, sweeps once on hover, and '
      'alwaysGlowWhen glows matching rows conditionally',
      (tester) async {
        final hoveredProgress = <double>[];
        await tester.pumpWidget(
          _interactiveTreeApp(
            nodes: nodes,
            treeGuides: MzTreeGuides.custom(
              color: _restColor,
              indent: 24,
              highlight: const MzTreeGuideHighlight(
                glowColor: _glowColor,
                duration: Duration(milliseconds: 200),
              ),
              painter: (canvas, gutterRect, details) {
                if (details.isBranchHovered) {
                  hoveredProgress.add(details.glowProgress);
                }
                MzTreeGuides.paintDefaultGuides(canvas, gutterRect, details);
              },
            ),
          ),
        );
        await tester.pump();
        // Idle at rest: no scheduled animation frames.
        expect(tester.binding.hasScheduledFrame, isFalse);

        // Hover row 1 triggers a single sweep that completes cleanly.
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: const Offset(500, 700));
        await mouse.moveTo(const Offset(60, 60));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pump();
        expect(hoveredProgress, isNotEmpty);
        expect(hoveredProgress.last, closeTo(1.0, 1e-3));
        // Completed single sweep stops ticking.
        expect(tester.binding.hasScheduledFrame, isFalse);

        // Moving hover to another row restarts a fresh sweep from 0.
        hoveredProgress.clear();
        await mouse.moveTo(const Offset(60, 100));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 80));
        expect(hoveredProgress, isNotEmpty);
        expect(hoveredProgress.first, lessThan(0.5));
        await mouse.moveTo(const Offset(500, 700));
        await tester.pump();

        // Conditional alwaysGlowWhen keeps matching rows glowing at rest.
        final glowingRows = <int>{};
        await tester.pumpWidget(
          _interactiveTreeApp(
            nodes: nodes,
            treeGuides: MzTreeGuides.custom(
              color: _restColor,
              indent: 24,
              highlight: MzTreeGuideHighlight(
                glowColor: _glowColor,
                duration: const Duration(milliseconds: 300),
                alwaysGlowWhen: (i, info) => info.hasChildren && info.depth > 0,
              ),
              painter: (canvas, gutterRect, details) {
                if (details.isBranchActive) {
                  glowingRows.add(details.index);
                }
                MzTreeGuides.paintDefaultGuides(canvas, gutterRect, details);
              },
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 120));
        expect(glowingRows, contains(1));
        expect(glowingRows, isNot(contains(2)));

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'MzTreeGuides.custom calling paintDefaultGuides paints both resting '
      'gradient and animated in-line glow',
      (tester) async {
        Rect? seenGradientRect;
        await tester.pumpWidget(
          _interactiveTreeApp(
            nodes: nodes,
            treeGuides: MzTreeGuides.custom(
              style: MzTreeGuideStyle.rounded,
              indent: 24,
              activeIndex: 1,
              gradient: const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFF06B6D4), Color(0xFFEC4899)],
              ),
              activeColor: _activeColor,
              highlight: const MzTreeGuideHighlight(
                glowColor: Color(0xFFFFFFFF),
                duration: Duration(milliseconds: 300),
              ),
              painter: (canvas, gutterRect, details) {
                seenGradientRect ??= details.gradientRect;
                MzTreeGuides.paintDefaultGuides(canvas, gutterRect, details);
              },
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 120));
        expect(seenGradientRect, isNotNull);
        expect(seenGradientRect!.height, greaterThan(40));
        // Both the base active stroke (_activeColor) and the traveling comet
        // sub-segment strokes are painted by paintDefaultGuides.
        expect(
          _sliverRender(tester),
          paints
            ..path(color: _activeColor)
            ..line(),
        );
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    for (final effect in MzTreeGlowEffect.values) {
      testWidgets(
        'MzTreeGlowEffect.$effect paints across rounded dashed & solid '
        'branches in all directions',
        (tester) async {
          for (final dir in MzTreeGlowDirection.values) {
            await tester.pumpWidget(
              _interactiveTreeApp(
                nodes: nodes,
                treeGuides: MzTreeGuides.dashed(
                  indent: 24,
                  cornerRadius: 8,
                  activeIndex: 2,
                  activeColor: _activeColor,
                  highlight: MzTreeGuideHighlight(
                    direction: dir,
                    effect: effect,
                    pulseLength: 0.3,
                    glowColor: _glowColor,
                    duration: const Duration(milliseconds: 300),
                  ),
                ),
              ),
            );
            await tester.pump(const Duration(milliseconds: 120));
            expect(tester.takeException(), isNull);
          }
          await tester.pumpWidget(const SizedBox.shrink());
        },
      );
    }

    testWidgets(
      'MzTreeGuideHighlight.effectBuilder drives custom traveling color '
      'effects without Canvas boilerplate',
      (tester) async {
        final seenPositions = <double>[];
        final seenProgress = <double>[];
        await tester.pumpWidget(
          _interactiveTreeApp(
            nodes: nodes,
            treeGuides: MzTreeGuides.rounded(
              indent: 24,
              activeIndex: 2,
              highlight: MzTreeGuideHighlight(
                duration: const Duration(milliseconds: 300),
                curve: Curves.easeOutCubic,
                effectBuilder: (pos, progress) {
                  seenPositions.add(pos);
                  seenProgress.add(progress);
                  final dist = (pos - progress).abs();
                  if (dist > 0.25) return null;
                  return const Color(
                    0xFFEC4899,
                  ).withValues(alpha: (1 - dist / 0.25).clamp(0.0, 1.0));
                },
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 120));
        expect(seenPositions, isNotEmpty);
        expect(seenPositions.every((p) => p >= 0 && p <= 1), isTrue);
        expect(seenProgress.any((p) => p > 0 && p < 1), isTrue);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  });
}
