import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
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
                return Padding(
                  padding: EdgeInsetsDirectional.only(start: info.depth * 24.0),
                  child: GestureDetector(
                    key: ValueKey('row:$id'),
                    behavior: HitTestBehavior.opaque,
                    onTap: onRowTap == null ? null : () => onRowTap(index),
                    child: SizedBox(
                      height: rowHeight,
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Padding(
                          padding: const EdgeInsetsDirectional.only(start: 8),
                          child: Text(id),
                        ),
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
      'secondary, tertiary, and non-allowed guide rail clicks are ignored '
      'without bricking subsequent primary mouse or touch taps',
      (tester) async {
        final taps = <(int, int)>[];

        await tester.pumpWidget(
          _interactiveTreeApp(
            nodes: nodes,
            treeGuides: MzTreeGuides.rail(
              color: _restColor,
              indent: 24,
              onGuideTap: (index, level) => taps.add((index, level)),
            ),
          ),
        );

        // Right-click (kSecondaryButton) on row 2 rail 0: ignored.
        await tester.tapAt(
          const Offset(12, 100),
          kind: PointerDeviceKind.mouse,
          buttons: kSecondaryButton,
        );
        await tester.pump();
        expect(taps, isEmpty);

        // Subsequent primary mouse left-click on the same guide rail still
        // fires with exact (index, level).
        await tester.tapAt(
          const Offset(12, 100),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        expect(taps, [(2, 0)]);

        // Middle-click (kTertiaryButton) on row 2 rail 1: ignored.
        await tester.tapAt(
          const Offset(36, 100),
          kind: PointerDeviceKind.mouse,
          buttons: kTertiaryButton,
        );
        await tester.pump();
        expect(taps, [(2, 0)]);

        // Chorded click and zero-button press (exercising
        // handleNonAllowedPointer) on row 2 rail 1: ignored without sticking.
        await tester.tapAt(
          const Offset(36, 100),
          kind: PointerDeviceKind.mouse,
          buttons: kPrimaryButton | kSecondaryButton,
        );
        await tester.pump();
        await tester.tapAt(
          const Offset(36, 100),
          kind: PointerDeviceKind.mouse,
          buttons: 0,
        );
        await tester.pump();
        expect(taps, [(2, 0)]);

        // Subsequent primary mouse left-click on the same guide rail (2, 1)
        // and another row's guide rail (3, 0) still fire.
        await tester.tapAt(
          const Offset(36, 100),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        await tester.tapAt(
          const Offset(12, 140),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        expect(taps, [(2, 0), (2, 1), (3, 0)]);

        // Subsequent touch taps on the same rail and another row's rail still
        // fire with exact (index, level).
        await tester.tapAt(const Offset(36, 100));
        await tester.pump();
        await tester.tapAt(const Offset(36, 140));
        await tester.pump();
        expect(taps, [(2, 0), (2, 1), (3, 0), (2, 1), (3, 1)]);
      },
    );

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
        await mouse.addPointer(location: const Offset(500, 500));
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
                  return const Color(0xFFEC4899)
                      .withValues(alpha: (1 - dist / 0.25).clamp(0.0, 1.0));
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

    testWidgets(
      'dynamic updates, repaint swap, hover-disable cleanup, duration change, '
      'resyncVsync, and same-version delegate refresh',
      (tester) async {
        final repaintA = ChangeNotifier();
        final repaintB = ChangeNotifier();
        addTearDown(repaintA.dispose);
        addTearDown(repaintB.dispose);

        final hovers = <(int?, int?)>[];
        final taps = <(int, int)>[];

        Widget buildWith({
          required MzTreeGuides guides,
          Object? dataVersion,
          bool swapTickerMode = false,
        }) => Directionality(
          textDirection: TextDirection.ltr,
          child: MediaQuery(
            data: const MediaQueryData(size: Size(400, 600)),
            child: TickerMode(
              enabled: !swapTickerMode,
              child: SizedBox(
                width: 400,
                height: 600,
                child: CustomScrollView(
                  slivers: [
                    MzSliver(
                      delegate: MzSliverChildBuilderDelegate(
                        builder: (context, index) =>
                            SizedBox(height: 40, child: Text(nodes[index].$1)),
                        childCount: nodes.length,
                        itemExtent: 40,
                        dataVersion: dataVersion,
                        treeInfoBuilder: (i) => nodes[i].$2,
                      ),
                      treeGuides: guides,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        await tester.pumpWidget(
          buildWith(
            dataVersion: 1,
            guides: MzTreeGuides.solid(
              color: _restColor,
              hoverColor: _hoverColor,
              hoverGradient: const LinearGradient(
                colors: [_hoverColor, _glowColor],
              ),
              activeColor: _activeColor,
              activeGradient: const LinearGradient(
                colors: [_activeColor, _glowColor],
              ),
              indent: 24,
              repaint: repaintA,
              onGuideHover: (i, l) => hovers.add((i, l)),
              onGuideTap: (i, l) => taps.add((i, l)),
              highlight: const MzTreeGuideHighlight(
                glowColor: _glowColor,
                blurRadius: 4,
                duration: Duration(milliseconds: 400),
              ),
            ),
          ),
        );

        // Hover over rail 1 of row 2: exercises _GuideRailTarget MouseTracker
        // properties (cursor, onEnter, onExit, validForMouseTracker).
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: Offset.zero);
        await mouse.moveTo(const Offset(36, 100));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 80));
        expect(hovers.last, (2, 1));

        // Move off rail while onGuideTap is still active -> exercises
        // _GuideRailTarget.onExit cleanly.
        await mouse.moveTo(const Offset(120, 100));
        await tester.pump();
        await mouse.moveTo(const Offset(36, 100));
        await tester.pump();

        // Update guides: change blurRadius, repaint listenable, activeIndex,
        // duration, paintOrder, and traceOnHover/traceOnActive flags while
        // keeping hover/active stroke widths (and gradients in next step).
        await tester.pumpWidget(
          buildWith(
            dataVersion: 1,
            guides: MzTreeGuides.solid(
              color: _restColor,
              hoverStrokeWidth: 2.5,
              activeStrokeWidth: 3,
              indent: 24,
              activeIndex: 2,
              activeLevel: 1,
              paintOrder: MzTreeGuidePaintOrder.behindItems,
              repaint: repaintB,
              onGuideHover: (i, l) => hovers.add((i, l)),
              highlight: const MzTreeGuideHighlight(
                glowColor: _glowColor,
                traceOnHover: false,
                traceOnActive: false,
                duration: Duration(milliseconds: 200),
              ),
            ),
          ),
        );
        repaintB.notifyListeners();
        await tester.pump();

        // Hover off rail while onGuideTap is active to exercise
        // _GuideRailTarget.onExit cleanly.
        await mouse.moveTo(const Offset(120, 100));
        await tester.pump();

        // Update with painter != null & no hoverColor/highlight so hover still
        // triggers repaint via _guides.painter != null.
        await tester.pumpWidget(
          buildWith(
            dataVersion: 1,
            guides: MzTreeGuides.custom(
              color: _restColor,
              indent: 24,
              onGuideHover: (i, l) => hovers.add((i, l)),
              painter: MzTreeGuides.paintDefaultGuides,
            ),
          ),
        );
        await mouse.moveTo(const Offset(12, 100));
        await tester.pump();

        // Disable pointer hit testing while hovered: clears hover & notifies
        // old.onGuideHover(null, null).
        await tester.pumpWidget(
          buildWith(
            dataVersion: 1,
            guides: const MzTreeGuides.solid(color: _restColor, indent: 24),
          ),
        );
        await tester.pump();
        expect(hovers.last, (null, null));

        // Now enable a non-repeating active highlight so we can test
        // resyncVsync, detach/attach mid-sweep resume, and highlight removal.
        await tester.pumpWidget(
          buildWith(
            dataVersion: 1,
            guides: const MzTreeGuides.solid(
              color: _restColor,
              indent: 24,
              activeIndex: 1,
              highlight: MzTreeGuideHighlight(
                glowColor: _glowColor,
                duration: Duration(milliseconds: 300),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));

        // Exercise resyncVsync and debugFillProperties on RenderMzSliver.
        final sliver = _rawSliverRender(tester);
        expect(
          sliver.toDiagnosticsNode().toStringDeep(),
          contains('treeGuides'),
        );
        sliver.treeGuidesController?.resyncVsync();

        // Detach + re-attach mid-sweep so non-completed non-repeating glow
        // resumes cleanly, then remove highlight to dispose glow controller.
        sliver.treeGuidesController?.detach();
        sliver.treeGuidesController?.attach();
        await tester.pump(const Duration(milliseconds: 50));

        await tester.pumpWidget(
          buildWith(
            dataVersion: 1,
            guides: const MzTreeGuides.solid(color: _restColor, indent: 24),
          ),
        );
        await tester.pump();

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'pinned items with tree guides paint behind/above, bridge spacing gaps, '
      'and support pinned hover/active/alwaysGlow/custom painter & hit tests',
      (tester) async {
        final pinnedNodes = <(String, MzTreeItemInfo)>[
          (
            'hdr',
            const MzTreeItemInfo(
              depth: 1,
              hasChildren: true,
              expanded: true,
              connectsToNext: true,
              ancestorLines: [true],
            ),
          ),
          ('c1', const MzTreeItemInfo(depth: 1, ancestorLines: [true])),
          ('c2', const MzTreeItemInfo(depth: 1, ancestorLines: [true])),
          (
            'c3',
            const MzTreeItemInfo(
              depth: 1,
              isLastSibling: true,
              ancestorLines: [false],
            ),
          ),
          ...List.generate(
            12,
            (i) => (
              'row$i',
              const MzTreeItemInfo(depth: 1, ancestorLines: [true]),
            ),
          ),
        ];

        final taps = <(int, int)>[];
        final hovers = <(int?, int?)>[];
        final scrollController = ScrollController();
        addTearDown(scrollController.dispose);

        Widget buildPinned(MzTreeGuides guides) => Directionality(
          textDirection: TextDirection.ltr,
          child: MediaQuery(
            data: const MediaQueryData(size: Size(400, 200)),
            child: SizedBox(
              width: 400,
              height: 200,
              child: CustomScrollView(
                controller: scrollController,
                slivers: [
                  MzSliver.builder(
                    itemCount: pinnedNodes.length,
                    itemExtent: 40,
                    sectionSpacing: const MzSectionSpacing(afterHeader: 16),
                    itemKindBuilder: (i) => i == 0
                        ? const MzSliverItemKind.header(level: 0)
                        : MzSliverItemKind.item,
                    treeInfoBuilder: (i) => pinnedNodes[i].$2,
                    treeGuides: guides,
                    itemBuilder: (_, i) =>
                        SizedBox(height: 40, child: Text(pinnedNodes[i].$1)),
                  ),
                ],
              ),
            ),
          ),
        );

        await tester.pumpWidget(
          buildPinned(
            MzTreeGuides.solid(
              color: _restColor,
              hoverColor: _hoverColor,
              hoverGradient: const LinearGradient(
                colors: [_hoverColor, _glowColor],
              ),
              activeColor: _activeColor,
              activeGradient: const LinearGradient(
                colors: [_activeColor, _glowColor],
              ),
              indent: 24,
              activeIndex: 0,
              activeLevel: 0,
              paintOrder: MzTreeGuidePaintOrder.behindItems,
              onGuideTap: (i, l) => taps.add((i, l)),
              onGuideHover: (i, l) => hovers.add((i, l)),
              highlight: MzTreeGuideHighlight(
                glowColor: _glowColor,
                duration: const Duration(milliseconds: 300),
                alwaysGlowWhen: (i, info) => i == 0,
              ),
            ),
          ),
        );

        // Scroll slightly (6px) so pinned header's natural bottom gap (16px)
        // stays visible below the pinned header band.
        scrollController.jumpTo(6);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 80));

        // Hover and tap on the pinned header's guide rail (y = 20, x = 12).
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: Offset.zero);
        await mouse.moveTo(const Offset(12, 20));
        await tester.pump();
        expect(hovers.last, (0, 0));

        await tester.tapAt(const Offset(12, 20));
        await tester.pump();
        expect(taps, [(0, 0)]);

        // Also test custom painter on pinned header with hover-only gradient.
        var customPinnedPainted = false;
        await tester.pumpWidget(
          buildPinned(
            MzTreeGuides.custom(
              color: _restColor,
              hoverGradient: const LinearGradient(
                colors: [_hoverColor, _glowColor],
              ),
              indent: 24,
              onGuideHover: (i, l) => hovers.add((i, l)),
              painter: (canvas, gutterRect, details) {
                if (details.isPinned) customPinnedPainted = true;
                MzTreeGuides.paintDefaultGuides(canvas, gutterRect, details);
              },
            ),
          ),
        );
        await tester.pump();
        expect(customPinnedPainted, isTrue);

        // Non-custom pinned with hoverGradient (no activeIndex) + aboveItems.
        await tester.pumpWidget(
          buildPinned(
            MzTreeGuides.solid(
              color: _restColor,
              hoverGradient: const LinearGradient(
                colors: [_hoverColor, _glowColor],
              ),
              indent: 24,
              onGuideHover: (i, l) => hovers.add((i, l)),
            ),
          ),
        );
        await mouse.moveTo(const Offset(12, 20));
        await tester.pump();

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'horizontal axis, built-in alwaysGlowWhen across styles, mountPacing '
      'unmounted items, null treeInfo hitTest, and base delegate treeInfoOf',
      (tester) async {
        // 1. Base MzSliverChildDelegate.treeInfoOf default returns null.
        final baseDelegate = _MinimalDelegate();
        expect(baseDelegate.treeInfoOf(0), isNull);

        // 2. Horizontal CustomScrollView with pinned header, spacing, gradient,
        // activeIndex, and hover -> covers all horizontal Rect branches
        // including pinned-header trailing gap (15 items > 400px viewport).
        final hNodes = <(String, MzTreeItemInfo)>[
          ...nodes,
          ...List.generate(
            10,
            (i) =>
                ('h$i', const MzTreeItemInfo(depth: 1, ancestorLines: [true])),
          ),
        ];
        final hScroll = ScrollController();
        addTearDown(hScroll.dispose);
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: MediaQuery(
              data: const MediaQueryData(size: Size(400, 200)),
              child: SizedBox(
                width: 400,
                height: 200,
                child: CustomScrollView(
                  scrollDirection: Axis.horizontal,
                  controller: hScroll,
                  slivers: [
                    MzSliver.builder(
                      itemCount: hNodes.length,
                      itemExtent: 60,
                      sectionSpacing: const MzSectionSpacing(afterHeader: 16),
                      itemKindBuilder: (i) => i == 0
                          ? const MzSliverItemKind.header(level: 0)
                          : MzSliverItemKind.item,
                      treeInfoBuilder: (i) => hNodes[i].$2,
                      treeGuides: const MzTreeGuides.solid(
                        color: _restColor,
                        gradient: LinearGradient(
                          colors: [_restColor, _activeColor],
                        ),
                        hoverColor: _hoverColor,
                        activeColor: _activeColor,
                        indent: 24,
                        activeIndex: 2,
                        highlight: MzTreeGuideHighlight(
                          glowColor: _glowColor,
                          duration: Duration(milliseconds: 300),
                        ),
                      ),
                      itemBuilder: (_, i) =>
                          SizedBox(width: 60, child: Text(hNodes[i].$1)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        hScroll.jumpTo(4);
        await tester.pump();
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: Offset.zero);
        await mouse.moveTo(const Offset(150, 24));
        await tester.pump(const Duration(milliseconds: 80));
        expect(tester.takeException(), isNull);

        // 3. Built-in (non-custom) alwaysGlowWhen across thread, rail, and
        // depth-0 connectsToNext -> covers ensureCondShaders & _selfLevelBits.
        final threadNodes = <(String, MzTreeItemInfo)>[
          ('r0', const MzTreeItemInfo(connectsToNext: true)),
          ('c1', const MzTreeItemInfo(depth: 1, ancestorLines: [true])),
          ('c2', const MzTreeItemInfo(depth: 2, ancestorLines: [true, true])),
        ];
        for (final guides in [
          MzTreeGuides.solid(
            color: _restColor,
            indent: 24,
            highlight: MzTreeGuideHighlight(
              glowColor: _glowColor,
              duration: const Duration(milliseconds: 250),
              alwaysGlowWhen: (i, info) => true,
            ),
          ),
          MzTreeGuides.thread(
            color: _restColor,
            indent: 24,
            highlight: MzTreeGuideHighlight(
              glowColor: _glowColor,
              duration: const Duration(milliseconds: 250),
              alwaysGlowWhen: (i, info) => true,
            ),
          ),
          MzTreeGuides.rail(
            color: _restColor,
            indent: 24,
            highlight: MzTreeGuideHighlight(
              glowColor: _glowColor,
              duration: const Duration(milliseconds: 250),
              alwaysGlowWhen: (i, info) => true,
            ),
          ),
        ]) {
          await tester.pumpWidget(
            _interactiveTreeApp(nodes: threadNodes, treeGuides: guides),
          );
          await tester.pump(const Duration(milliseconds: 60));
          expect(tester.takeException(), isNull);
        }

        // 4. Mount pacing leaves trailing visible items unmounted on frame 1
        // (covers synthetic rect branch), plus tapping an item whose
        // treeInfoBuilder returns null (covers hit == null && childHit) and
        // tapping an empty gap (covers hitTestSelf).
        var row0Tapped = false;
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: MediaQuery(
              data: const MediaQueryData(size: Size(400, 300)),
              child: SizedBox(
                width: 400,
                height: 300,
                child: CustomScrollView(
                  slivers: [
                    MzSliver.builder(
                      itemCount: nodes.length,
                      itemExtent: 40,
                      layout: const MzListLayout(spacing: 12),
                      pacing: const MzMountPacing(
                        chunkedMountBudget: 1,
                        firstLayoutFrames: 3,
                        progressiveMounting: true,
                      ),
                      treeInfoBuilder: (i) => i == 0 ? null : nodes[i].$2,
                      treeGuides: MzTreeGuides.solid(
                        color: _restColor,
                        indent: 24,
                        onGuideTap: (_, _) {},
                      ),
                      itemBuilder: (_, i) => GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: i == 0 ? () => row0Tapped = true : null,
                        child: SizedBox(height: 40, child: Text(nodes[i].$1)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        // Frame 1: only item 0 is mounted; items 1..4 paint via synthetic rect.
        await tester.tapAt(const Offset(100, 20));
        // Tap inside the 12px spacing gap between item 0 and item 1 (y = 46).
        await tester.tapAt(const Offset(100, 46));
        await tester.pump();
        expect(row0Tapped, isTrue);

        await tester.pumpAndSettle();
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'resting shader is cached across identical frames and disposed on '
      'change, removal, and detach',
      (tester) async {
        const gradA = LinearGradient(colors: [_restColor, _activeColor]);
        const gradB = LinearGradient(colors: [_hoverColor, _glowColor]);

        await tester.pumpWidget(
          _interactiveTreeApp(
            nodes: nodes,
            treeGuides: const MzTreeGuides.solid(gradient: gradA, indent: 24),
          ),
        );
        final ctrl = _rawSliverRender(tester).treeGuidesController!;
        final shader1 = ctrl.debugCachedRestingShader;
        expect(shader1, isNotNull);

        // Repaint without changing gradient or viewport: reuses exact shader.
        _rawSliverRender(tester).markNeedsPaint();
        await tester.pump();
        expect(identical(ctrl.debugCachedRestingShader, shader1), isTrue);

        // Changing gradient replaces and disposes the old cached shader.
        await tester.pumpWidget(
          _interactiveTreeApp(
            nodes: nodes,
            treeGuides: const MzTreeGuides.solid(gradient: gradB, indent: 24),
          ),
        );
        final shader2 = ctrl.debugCachedRestingShader;
        expect(shader2, isNotNull);
        expect(identical(shader2, shader1), isFalse);

        // Removing gradient clears and disposes the cached shader.
        await tester.pumpWidget(
          _interactiveTreeApp(
            nodes: nodes,
            treeGuides: const MzTreeGuides.solid(color: _restColor, indent: 24),
          ),
        );
        expect(ctrl.debugCachedRestingShader, isNull);

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'hover updates on scroll under stationary cursor and clears on data '
      'shrink and detach',
      (tester) async {
        final scrollController = ScrollController();
        addTearDown(scrollController.dispose);
        final hovers = <(int?, int?)>[];
        final manyNodes = List.generate(
          20,
          (i) => (
            'item$i',
            MzTreeItemInfo(depth: i == 0 ? 0 : 1, ancestorLines: const [true]),
          ),
        );

        Widget buildList(int count) => Directionality(
          textDirection: TextDirection.ltr,
          child: MediaQuery(
            data: const MediaQueryData(size: Size(400, 200)),
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 400,
                height: 200,
                child: CustomScrollView(
                  controller: scrollController,
                  slivers: [
                    MzSliver.builder(
                      itemCount: count,
                      itemExtent: 40,
                      treeInfoBuilder: (i) => manyNodes[i].$2,
                      treeGuides: MzTreeGuides.rail(
                        color: _restColor,
                        hoverColor: _hoverColor,
                        indent: 24,
                        onGuideHover: (i, l) => hovers.add((i, l)),
                      ),
                      itemBuilder: (_, i) =>
                          SizedBox(height: 40, child: Text(manyNodes[i].$1)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        await tester.pumpWidget(buildList(manyNodes.length));
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: const Offset(500, 500));
        await mouse.moveTo(const Offset(12, 100));
        await tester.pump();
        expect(hovers.last, (2, 0));

        // Scroll by 2 rows (80px) without moving the stationary mouse cursor.
        scrollController.jumpTo(80);
        await tester.pump();
        expect(hovers.last, (4, 0));

        // Shrink itemCount below hovered index (4 -> 2): clears hover state.
        await tester.pumpWidget(buildList(2));
        await tester.pump();
        final ctrl = _rawSliverRender(tester).treeGuidesController!;
        expect(ctrl.debugHoveredIndex, isNull);
        expect(hovers.last, (null, null));

        // Hover row 1 and unmount: clears internal hover state without calling
        // onGuideHover(null, null) after dispose (preventing setState after
        // dispose in unmounting parents).
        scrollController.jumpTo(0);
        await tester.pump();
        await mouse.moveTo(const Offset(12, 60));
        await tester.pump();
        expect(hovers.last, (1, 0));

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        expect(ctrl.debugHoveredIndex, isNull);
        expect(ctrl.debugHoveredLevel, isNull);
        expect(hovers.last, (1, 0));
      },
    );

    testWidgets(
      'unmounting a StatefulWidget calling setState in onGuideHover while '
      'hovered does not throw or fire post-frame exit after dispose, while '
      'mounted data shrink and hover disable still fire exit',
      (tester) async {
        final events = <(int?, int?)>[];
        final hostKey = GlobalKey<_TreeGuideHoverHostState>();

        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: MediaQuery(
              data: const MediaQueryData(size: Size(400, 300)),
              child: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 400,
                  height: 300,
                  child: _TreeGuideHoverHost(key: hostKey, events: events),
                ),
              ),
            ),
          ),
        );

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: const Offset(500, 500));

        // 1. Hover row 2 while mounted -> setState updates cleanly.
        final row2Y = tester.getCenter(find.text('r2')).dy;
        await mouse.moveTo(Offset(12, row2Y));
        await tester.pump();
        expect(events.last, (2, 0));
        expect(find.text('hover:2:0'), findsOneWidget);

        // 2. Shrink itemCount below hovered row while mounted -> post-frame
        // hover exit MUST still fire cleanly.
        hostKey.currentState!.setCount(2);
        await tester.pump();
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(events.last, (null, null));
        expect(find.text('hover:null:null'), findsOneWidget);

        // 3. Restore rows, hover row 1, then disable interactive hover while
        // mounted -> post-frame hover exit MUST still fire cleanly.
        hostKey.currentState!.setCount(5);
        await tester.pump();
        final row1Y = tester.getCenter(find.text('r1')).dy;
        await mouse.moveTo(Offset(12, row1Y));
        await tester.pump();
        expect(events.last, (1, 0));

        hostKey.currentState!.setInteractive(interactive: false);
        await tester.pump();
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(events.last, (null, null));

        // 4. Re-enable hover, hover row 1, then unmount the parent
        // StatefulWidget -> MUST NOT throw setState() called after dispose()
        // and MUST NOT invoke onGuideHover(null, null) after disposal.
        hostKey.currentState!.setInteractive(interactive: true);
        await tester.pump();
        await mouse.moveTo(Offset(14, row1Y + 2));
        await tester.pump();
        expect(events.last, (1, 0));
        final countBeforeUnmount = events.length;

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(events.length, countBeforeUnmount);
        expect(events.last, (1, 0));
      },
    );

    testWidgets(
      'hitTest priority: gutter child wins taps, colored row allows guide '
      'taps, transparent hover passes through, multi-touch is safe',
      (tester) async {
        final guideTaps = <(int, int)>[];
        var chevronTaps = 0;

        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: MediaQuery(
              data: const MediaQueryData(size: Size(400, 300)),
              child: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 400,
                  height: 300,
                  child: CustomScrollView(
                    slivers: [
                      MzSliver.builder(
                        itemCount: nodes.length,
                        itemExtent: 40,
                        treeInfoBuilder: (i) => nodes[i].$2,
                        treeGuides: MzTreeGuides.rail(
                          color: _restColor,
                          indent: 24,
                          onGuideTap: (i, l) => guideTaps.add((i, l)),
                        ),
                        itemBuilder: (_, i) {
                          if (i == 2) {
                            // Row 2 has an explicit interactive button inside
                            // the gutter at x = 0..24, and a ColoredBox behind
                            // rail 1 (x = 24..48) with no GestureDetector.
                            return ColoredBox(
                              color: const Color(0xFFF8FAFC),
                              child: Row(
                                children: [
                                  GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () => chevronTaps++,
                                    child: const SizedBox(
                                      width: 24,
                                      height: 40,
                                    ),
                                  ),
                                  const Expanded(child: Text('leafA')),
                                ],
                              ),
                            );
                          }
                          return ColoredBox(
                            color: const Color(0xFFFFFFFF),
                            child: SizedBox(
                              height: 40,
                              child: Text(nodes[i].$1),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );

        // Tap on the gutter child button (x = 12, y = 100): child button wins!
        await tester.tapAt(const Offset(12, 100));
        await tester.pump();
        expect(chevronTaps, 1);
        expect(guideTaps, isEmpty);

        // Tap on rail 1 over ColoredBox (no GestureDetector): guide tap fires!
        await tester.tapAt(const Offset(36, 100));
        await tester.pump();
        expect(guideTaps, [(2, 1)]);

        // Dragging cancels tap candidate cleanly so subsequent taps still fire.
        final drag = await tester.startGesture(const Offset(36, 100));
        await drag.moveBy(const Offset(0, -60));
        await drag.up();
        await tester.pump();
        await tester.tapAt(const Offset(36, 100));
        await tester.pump();
        expect(guideTaps, [(2, 1), (2, 1)]);

        // Multi-touch (non-scrolling view so finger 2 does not win Scrollable
        // drag): finger 1 down on (3, 0), finger 2 down on (3, 1), finger 1 up
        // -> fires (3, 0), never overwritten by finger 2.
        guideTaps.clear();
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: MediaQuery(
              data: const MediaQueryData(size: Size(400, 300)),
              child: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 400,
                  height: 300,
                  child: CustomScrollView(
                    physics: const NeverScrollableScrollPhysics(),
                    slivers: [
                      MzSliver.builder(
                        itemCount: nodes.length,
                        itemExtent: 40,
                        treeInfoBuilder: (i) => nodes[i].$2,
                        treeGuides: MzTreeGuides.rail(
                          color: _restColor,
                          indent: 24,
                          onGuideTap: (i, l) => guideTaps.add((i, l)),
                        ),
                        itemBuilder: (_, i) => ColoredBox(
                          color: const Color(0xFFFFFFFF),
                          child: SizedBox(height: 40, child: Text(nodes[i].$1)),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        final g1 = await tester.startGesture(const Offset(12, 140));
        final g2 = await tester.startGesture(const Offset(36, 140));
        await g1.up();
        await g2.cancel();
        await tester.pump();
        expect(guideTaps, [(3, 0)]);

        // Transparent IgnorePointer child with hover-only guides does not
        // claim an opaque sliver hit.
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: MediaQuery(
              data: const MediaQueryData(size: Size(400, 300)),
              child: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 400,
                  height: 300,
                  child: CustomScrollView(
                    slivers: [
                      MzSliver.builder(
                        itemCount: nodes.length,
                        itemExtent: 40,
                        treeInfoBuilder: (i) => nodes[i].$2,
                        treeGuides: const MzTreeGuides.rail(
                          color: _restColor,
                          hoverColor: _hoverColor,
                          indent: 24,
                        ),
                        itemBuilder: (_, i) => IgnorePointer(
                          child: SizedBox(height: 40, child: Text(nodes[i].$1)),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        final sliver = _rawSliverRender(tester);
        final hitResult = SliverHitTestResult();
        final hitOpaque = sliver.hitTest(
          hitResult,
          mainAxisPosition: 100,
          crossAxisPosition: 120,
        );
        expect(hitOpaque, isFalse);
      },
    );

    testWidgets('glow controller pauses offscreen, scans visible rows only for '
        'alwaysGlowWhen, and stops repeating when repeat flips true -> false', (
      tester,
    ) async {
      final scrollController = ScrollController();
      addTearDown(scrollController.dispose);
      final manyNodes = List.generate(
        30,
        (i) => (
          'n$i',
          MzTreeItemInfo(depth: i == 0 ? 0 : 1, ancestorLines: const [true]),
        ),
      );

      Widget build({
        required bool repeat,
        bool leadingSpacer = false,
        MzTreeGuideGlowPredicate? alwaysGlowWhen,
        int? activeIndex,
      }) => Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: const MediaQueryData(size: Size(400, 200)),
          child: SizedBox(
            width: 400,
            height: 200,
            child: CustomScrollView(
              controller: scrollController,
              slivers: [
                if (leadingSpacer)
                  const SliverToBoxAdapter(child: SizedBox(height: 600)),
                MzSliver.builder(
                  itemCount: manyNodes.length,
                  itemExtent: 40,
                  treeInfoBuilder: (i) => manyNodes[i].$2,
                  treeGuides: MzTreeGuides.solid(
                    color: _restColor,
                    indent: 24,
                    activeIndex: activeIndex,
                    highlight: MzTreeGuideHighlight(
                      glowColor: _glowColor,
                      duration: const Duration(milliseconds: 200),
                      repeat: repeat,
                      alwaysGlowWhen: alwaysGlowWhen,
                    ),
                  ),
                  itemBuilder: (_, i) =>
                      SizedBox(height: 40, child: Text(manyNodes[i].$1)),
                ),
              ],
            ),
          ),
        ),
      );

      // 1. Sliver starts offscreen below a 600px leading spacer -> idle.
      await tester.pumpWidget(
        build(repeat: true, leadingSpacer: true, activeIndex: 1),
      );
      final ctrl1 = tester
          .renderObject<RenderMzSliver>(
            find.byType(RawMzSliver, skipOffstage: false),
          )
          .treeGuidesController!;
      expect(ctrl1.debugIsGlowAnimating, isFalse);

      // Scroll sliver into view -> ticker starts.
      scrollController.jumpTo(600);
      await tester.pump();
      expect(ctrl1.debugIsGlowAnimating, isTrue);

      // Scroll back offscreen -> ticker stops cleanly!
      scrollController.jumpTo(0);
      await tester.pump();
      expect(ctrl1.debugIsGlowAnimating, isFalse);

      // Scroll back in view -> ticker resumes!
      scrollController.jumpTo(600);
      await tester.pump();
      expect(ctrl1.debugIsGlowAnimating, isTrue);

      // Flip repeat: true -> false -> completes single sweep and stops.
      await tester.pumpWidget(
        build(repeat: false, leadingSpacer: true, activeIndex: 1),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(ctrl1.debugIsGlowAnimating, isFalse);

      // 2. alwaysGlowWhen only matches row 1 (depth 1) -> scrolling row 1 out
      // of viewport (still in cache extent) pauses the glow ticker.
      scrollController.jumpTo(0);
      await tester.pumpWidget(
        build(repeat: false, alwaysGlowWhen: (i, _) => i == 1),
      );
      final ctrl2 = _rawSliverRender(tester).treeGuidesController!;
      expect(ctrl2.debugIsGlowAnimating, isTrue);

      scrollController.jumpTo(120);
      await tester.pump();
      expect(ctrl2.debugIsGlowAnimating, isFalse);

      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets(
      'reversed vertical & horizontal CustomScrollViews populate isReversed, '
      'paint-space glowAnchorRatio, and focused level',
      (tester) async {
        for (final scrollDir in Axis.values) {
          final seenDetails = <MzTreeGuideDetails>[];
          await tester.pumpWidget(
            Directionality(
              textDirection: TextDirection.ltr,
              child: MediaQuery(
                data: const MediaQueryData(size: Size(400, 300)),
                child: SizedBox(
                  width: 400,
                  height: 300,
                  child: CustomScrollView(
                    scrollDirection: scrollDir,
                    reverse: true,
                    slivers: [
                      MzSliver.builder(
                        itemCount: nodes.length,
                        itemExtent: 40,
                        layout: const MzListLayout(spacing: 8),
                        treeInfoBuilder: (i) => nodes[i].$2,
                        treeGuides: MzTreeGuides.custom(
                          style: MzTreeGuideStyle.rounded,
                          color: _restColor,
                          indent: 24,
                          activeIndex: 2,
                          activeLevel: 1,
                          highlight: const MzTreeGuideHighlight(
                            direction: MzTreeGlowDirection.bidirectional,
                            glowColor: _glowColor,
                            duration: Duration(milliseconds: 300),
                          ),
                          painter: (canvas, gutterRect, details) {
                            seenDetails.add(details);
                            MzTreeGuides.paintDefaultGuides(
                              canvas,
                              gutterRect,
                              details,
                            );
                          },
                        ),
                        itemBuilder: (_, i) => SizedBox(
                          width: 40,
                          height: 40,
                          child: Text(nodes[i].$1),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 60));
          expect(seenDetails, isNotEmpty);
          expect(seenDetails.every((d) => d.isReversed), isTrue);
          final row2 = seenDetails.firstWhere((d) => d.index == 2);
          expect(row2.level, 1);
          expect(row2.glowAnchorRatio, inInclusiveRange(0.0, 1.0));
        }
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets('set data avoids spurious markNeedsPaint when dataVersion and '
        'treeInfoBuilder are unchanged', (tester) async {
      MzTreeItemInfo? stableInfo(int i) => nodes[i].$2;

      Widget build(int buildNum) => Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: const MediaQueryData(size: Size(400, 300)),
          child: SizedBox(
            width: 400,
            height: 300,
            child: CustomScrollView(
              slivers: [
                MzSliver(
                  delegate: MzSliverChildBuilderDelegate(
                    builder: (_, i) => SizedBox(
                      height: 40,
                      child: Text('${nodes[i].$1}$buildNum'),
                    ),
                    childCount: nodes.length,
                    itemExtent: 40,
                    dataVersion: 1,
                    treeInfoBuilder: stableInfo,
                  ),
                  treeGuides: const MzTreeGuides.solid(
                    color: _restColor,
                    indent: 24,
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      await tester.pumpWidget(build(0));
      final sliver = _rawSliverRender(tester);
      expect(sliver.debugNeedsPaint, isFalse);

      // Re-assign a new delegate with identical dataVersion and
      // treeInfoBuilder directly to exercise set data without extra paints.
      sliver.data = MzSliverChildBuilderDelegate(
        builder: (_, i) => SizedBox(height: 40, child: Text(nodes[i].$1)),
        childCount: nodes.length,
        itemExtent: 40,
        dataVersion: 1,
        treeInfoBuilder: stableInfo,
      );
      expect(sliver.debugNeedsPaint, isFalse);

      // Assigning a delegate with a new treeInfoBuilder DOES trigger paint.
      sliver.data = MzSliverChildBuilderDelegate(
        builder: (_, i) => SizedBox(height: 40, child: Text(nodes[i].$1)),
        childCount: nodes.length,
        itemExtent: 40,
        dataVersion: 1,
        treeInfoBuilder: (i) => nodes[i].$2,
      );
      expect(sliver.debugNeedsPaint, isTrue);
    });

    testWidgets(
      'static active/hover branch shaders are cached across repaints and '
      'resting/branch shaders clear cleanly on change and detach',
      (tester) async {
        const restGrad = LinearGradient(colors: [_restColor, _activeColor]);
        const activeGradA = LinearGradient(colors: [_activeColor, _glowColor]);
        const activeGradB = LinearGradient(colors: [_hoverColor, _glowColor]);
        const hoverGrad = LinearGradient(colors: [_hoverColor, _activeColor]);
        final key = GlobalKey();
        var activeIdx = 2 as int?;
        Gradient? activeGrad = activeGradA;
        var wrapped = false;
        late StateSetter rebuild;

        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: MediaQuery(
              data: const MediaQueryData(size: Size(400, 600)),
              child: StatefulBuilder(
                builder: (context, setState) {
                  rebuild = setState;
                  final list = SizedBox(
                    key: key,
                    width: 400,
                    height: 600,
                    child: CustomScrollView(
                      slivers: [
                        MzSliver.builder(
                          itemCount: nodes.length,
                          itemExtent: 40,
                          treeInfoBuilder: (i) => nodes[i].$2,
                          treeGuides: MzTreeGuides.rail(
                            indent: 24,
                            gradient: restGrad,
                            activeIndex: activeIdx,
                            activeGradient: activeGrad,
                            hoverGradient: hoverGrad,
                          ),
                          itemBuilder: (_, i) => SizedBox(
                            height: 40,
                            child: Text(nodes[i].$1),
                          ),
                        ),
                      ],
                    ),
                  );
                  return wrapped
                      ? ColoredBox(color: _restColor, child: list)
                      : list;
                },
              ),
            ),
          ),
        );

        final sliver = _rawSliverRender(tester);
        final ctrl = sliver.treeGuidesController!;
        final activeShader1 = ctrl.debugCachedActiveShader;
        expect(activeShader1, isNotNull);
        expect(activeShader1!.debugDisposed, isFalse);

        // Repaint without changing bounds or gradient -> reuses exact shader.
        sliver.markNeedsPaint();
        await tester.pump();
        expect(identical(ctrl.debugCachedActiveShader, activeShader1), isTrue);

        // Hover branch -> caches static hover shader across repaints.
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: const Offset(12, 100));
        await tester.pump();
        final hoverShader1 = ctrl.debugCachedHoverShader;
        expect(hoverShader1, isNotNull);
        sliver.markNeedsPaint();
        await tester.pump();
        expect(identical(ctrl.debugCachedHoverShader, hoverShader1), isTrue);

        // Changing activeGradient disposes the old cached shader.
        rebuild(() => activeGrad = activeGradB);
        await tester.pump();
        expect(activeShader1.debugDisposed, isTrue);
        final activeShader2 = ctrl.debugCachedActiveShader;
        expect(activeShader2, isNotNull);
        expect(identical(activeShader2, activeShader1), isFalse);

        // Clearing activeIndex disposes the cached active shader.
        rebuild(() => activeIdx = null);
        await tester.pump();
        expect(activeShader2!.debugDisposed, isTrue);
        expect(ctrl.debugCachedActiveShader, isNull);

        // Direct detach clears resting & hover shaders without leaving a
        // dangling disposed shader reference; reparenting re-attaches cleanly.
        final restBeforeDetach = ctrl.debugCachedRestingShader;
        expect(restBeforeDetach, isNotNull);
        ctrl.detach();
        expect(ctrl.debugCachedRestingShader, isNull);
        expect(ctrl.debugCachedHoverShader, isNull);
        expect(restBeforeDetach!.debugDisposed, isTrue);
        expect(hoverShader1!.debugDisposed, isTrue);
        ctrl.attach();

        // Reparent via GlobalKey and unmount cleanly.
        rebuild(() => wrapped = true);
        await tester.pump();
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'failing Gradient.createShader does not poison resting or branch '
      'shader caches on subsequent paints',
      (tester) async {
        final flakyRest = _FlakyOnceGradient(
          const [Color(0xff94a3b8), Color(0xff64748b)],
        );
        final flakyActive = _FlakyOnceGradient(
          const [Color(0xff2563eb), Color(0xff38bdf8)],
        );

        await tester.pumpWidget(
          _interactiveTreeApp(
            nodes: nodes,
            treeGuides: MzTreeGuides.rail(
              indent: 24,
              gradient: flakyRest,
              activeIndex: 1,
              activeGradient: flakyActive,
            ),
          ),
        );

        final sliver = _rawSliverRender(tester);
        final ctrl = sliver.treeGuidesController!;

        // First paint throws on flakyActive in _lightBranches._shine ->
        // _BranchLight.lineShaderFor must not cache poisoned keys.
        expect(tester.takeException(), isA<StateError>());
        expect(ctrl.debugCachedActiveShader, isNull);

        // Second paint retries flakyActive (succeeds!) and throws on
        // flakyRest in _paintRows -> restingShaderFor must not poison keys.
        sliver.markNeedsPaint();
        await tester.pump();
        expect(tester.takeException(), isA<StateError>());
        expect(ctrl.debugCachedActiveShader, isNotNull);
        expect(ctrl.debugCachedRestingShader, isNull);

        // Third paint retries flakyRest and succeeds cleanly.
        sliver.markNeedsPaint();
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(ctrl.debugCachedActiveShader, isNotNull);
        expect(ctrl.debugCachedRestingShader, isNotNull);
      },
    );

    testWidgets(
      'overlapping active (traceOnActive: false) and hovered '
      '(traceOnHover: true) branches pass non-null glowShader on shared rows',
      (tester) async {
        // Active branch spans rows 0..4 (activeIndex: 4).
        // Hovering rail 1 on row 2 ('leafA') highlights sub-branch rows 1..3.
        // Row 2 (y in 80..120) carries both active rail 0 and hovered rail 1.
        await tester.pumpWidget(
          _interactiveTreeApp(
            nodes: nodes,
            treeGuides: const MzTreeGuides.solid(
              indent: 24,
              color: _restColor,
              activeColor: _activeColor,
              hoverColor: _hoverColor,
              activeIndex: 4,
              highlight: MzTreeGuideHighlight(
                traceOnActive: false,
                glowGradient: LinearGradient(
                  colors: [Color(0xfff59e0b), Color(0xfffef08a)],
                ),
                duration: Duration(milliseconds: 400),
              ),
            ),
          ),
        );

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: Offset.zero);
        // Hover rail 1 of row 2 ('leafA', y = 80..120, rail 1 x = 24..48).
        await mouse.moveTo(const Offset(36, 100));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        final sliver = _rawSliverRender(tester);
        final lines = <(Offset, Offset, Shader?)>[];
        final layer = ContainerLayer();
        addTearDown(layer.dispose);
        sliver.paint(
          _RecordingPaintingContext(
            layer,
            _LineRecordingCanvas(lines),
            const Rect.fromLTWH(0, 0, 400, 600),
          ),
          Offset.zero,
        );

        final row2Lines = lines.where(
          (l) =>
              l.$1.dy >= 80 &&
              l.$1.dy <= 120 &&
              l.$2.dy >= 80 &&
              l.$2.dy <= 120,
        );
        expect(row2Lines, isNotEmpty);
        expect(
          row2Lines.any((l) => l.$3 != null),
          isTrue,
          reason:
              'shared row 2 must paint hovered branch glow with non-null '
              'glowShader even when overlapping active traceOnActive: false '
              'branch',
        );
      },
    );

    testWidgets(
      'pinned header with overlapping active (traceOnActive: false) and '
      'hovered (traceOnHover: true) branches paints non-null glowShader with '
      'hover baseColor',
      (tester) async {
        // Row 1 is a pinned header at depth 2 carrying both:
        // - active ancestor rail at level 0 (from activeIndex: 3 at depth 1)
        // - hovered rail at level 1 (when hovering rail 1 on pinned row 1)
        final pinnedNodes = <(String, MzTreeItemInfo)>[
          ('root', const MzTreeItemInfo(hasChildren: true, expanded: true)),
          (
            'pinnedBranch',
            const MzTreeItemInfo(
              depth: 2,
              hasChildren: true,
              expanded: true,
              ancestorLines: [true, true],
            ),
          ),
          (
            'leafA',
            const MzTreeItemInfo(
              depth: 3,
              isLastSibling: true,
              ancestorLines: [true, true, false],
            ),
          ),
          ('activeSibling', const MzTreeItemInfo(depth: 1)),
          ...List.generate(
            12,
            (i) => (
              'tail$i',
              const MzTreeItemInfo(depth: 1, ancestorLines: [true]),
            ),
          ),
        ];

        final scrollController = ScrollController();
        addTearDown(scrollController.dispose);

        Widget buildSliver(MzTreeGuides guides) => Directionality(
          textDirection: TextDirection.ltr,
          child: MediaQuery(
            data: const MediaQueryData(size: Size(400, 200)),
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 400,
                height: 200,
                child: CustomScrollView(
                  controller: scrollController,
                  slivers: [
                    MzSliver.builder(
                      itemCount: pinnedNodes.length,
                      itemExtent: 40,
                      itemKindBuilder: (i) => i == 1
                          ? const MzSliverItemKind.header(level: 0)
                          : MzSliverItemKind.item,
                      treeInfoBuilder: (i) => pinnedNodes[i].$2,
                      treeGuides: guides,
                      itemBuilder: (_, i) =>
                          SizedBox(height: 40, child: Text(pinnedNodes[i].$1)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        // Part 1: glowGradient must pass a non-null glowShader in
        // paintPinnedChild even when active rail has traceOnActive: false.
        await tester.pumpWidget(
          buildSliver(
            const MzTreeGuides.solid(
              indent: 24,
              color: _restColor,
              activeColor: _activeColor,
              hoverColor: _hoverColor,
              activeIndex: 3,
              highlight: MzTreeGuideHighlight(
                traceOnActive: false,
                glowGradient: LinearGradient(
                  colors: [Color(0xfff59e0b), Color(0xfffef08a)],
                ),
                duration: Duration(milliseconds: 400),
              ),
            ),
          ),
        );

        // Scroll past row 0 and into row 1 so row 1 pins at y = 0..40.
        scrollController.jumpTo(60);
        await tester.pump();

        final sliver = _rawSliverRender(tester);
        expect(sliver.pinnedCount, 1);
        expect(sliver.pinnedInPaintOrder(0), 1);

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: Offset.zero);
        // Hover rail 1 (x = 24..48) of pinned row 1 (pinned at y = 0..40).
        await mouse.moveTo(const Offset(36, 20));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        final pinnedChild = sliver.itemChildren[1]!;
        final lines = <(Offset, Offset, Shader?)>[];
        sliver.treeGuidesController!.paintPinnedChild(
          _LineRecordingCanvas(lines),
          Offset.zero,
          pinnedChild,
        );
        final rail1Lines = lines.where(
          (l) => (l.$1.dx - 36).abs() < 1 && (l.$2.dx - 36).abs() < 1,
        );
        expect(rail1Lines, isNotEmpty);
        expect(
          rail1Lines.any((l) => l.$3 != null),
          isTrue,
          reason:
              'pinned header with overlapping active (traceOnActive: false) '
              'and hovered (traceOnHover: true) glowGradient must paint with '
              'a non-null glowShader',
        );

        // Part 2: halo glow without glowColor/hl.color/glowGradient must build
        // glowShader using hoverColor (green), NOT activeColor (blue).
        const pureBlue = Color(0xff0000ff);
        const pureGreen = Color(0xff00ff00);
        await tester.pumpWidget(
          buildSliver(
            const MzTreeGuides.solid(
              indent: 24,
              color: _restColor,
              activeColor: pureBlue,
              hoverColor: pureGreen,
              activeIndex: 3,
              highlight: MzTreeGuideHighlight(
                traceOnActive: false,
                glowWidth: 10,
                duration: Duration(milliseconds: 400),
                repeat: true,
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 200));

        final haloLines = <(Offset, Offset, Shader?)>[];
        sliver.treeGuidesController!.paintPinnedChild(
          _LineRecordingCanvas(haloLines),
          Offset.zero,
          sliver.itemChildren[1]!,
        );
        expect(
          haloLines.any(
            (l) =>
                (l.$1.dx - 36).abs() < 1 &&
                (l.$2.dx - 36).abs() < 1 &&
                l.$3 != null,
          ),
          isTrue,
        );

        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        sliver.treeGuidesController!.paintPinnedChild(
          canvas,
          Offset.zero,
          sliver.itemChildren[1]!,
        );
        final picture = recorder.endRecording();
        final image = picture.toImageSync(60, 40);
        final bytes = (await tester.runAsync(image.toByteData))!;
        image.dispose();
        picture.dispose();

        // Sample (x = 39, y = 10): 3px off rail 1 (x = 36), above the
        // horizontal elbow at y = 20, outside the 1.5px core stroke and
        // squarely inside the 10px halo glowShader.
        const offset = (10 * 60 + 39) * 4;
        final g = bytes.getUint8(offset + 1);
        final b = bytes.getUint8(offset + 2);
        final a = bytes.getUint8(offset + 3);
        expect(a, greaterThan(0), reason: 'halo glow must paint pixels');
        expect(
          g,
          greaterThan(b),
          reason:
              'pinned header hover glowShader must use hoverColor (green), '
              'not activeColor (blue)',
        );

        // Part 3: overlapping active (traceOnActive: false, activeGradient:
        // null) + hovered (traceOnHover: true) with highlight.gradient != null
        // must not leak highlight.gradient onto the active line shader of a
        // pinned child (matches unpinned and mz_table).
        var gradCalls = 0;
        final grad = _CountingGradient(
          const [Color(0xffff0000), Color(0xffffff00)],
          onCreate: () => gradCalls++,
        );
        await tester.pumpWidget(
          buildSliver(
            MzTreeGuides.solid(
              indent: 24,
              color: _restColor,
              activeColor: pureBlue,
              hoverColor: pureGreen,
              activeIndex: 3,
              highlight: MzTreeGuideHighlight(
                traceOnActive: false,
                gradient: grad,
                duration: const Duration(milliseconds: 400),
                repeat: true,
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 200));

        gradCalls = 0;
        final activeRailPaints = <Paint>[];
        sliver.treeGuidesController!.paintPinnedChild(
          _LinePaintCanvas(activeRailPaints, x: 12),
          Offset.zero,
          sliver.itemChildren[1]!,
        );
        expect(activeRailPaints, isNotEmpty);
        expect(
          gradCalls,
          0,
          reason:
              'pinned active line with traceOnActive: false and '
              'activeGradient: null must not build highlight.gradient shader',
        );
        expect(
          activeRailPaints.every((p) => p.shader == null),
          isTrue,
          reason:
              'pinned active line with traceOnActive: false and '
              'activeGradient: null must not inherit highlight.gradient',
        );
      },
    );

    testWidgets(
      'alwaysGlowWhen does not strip activeColor or spuriously glow '
      'non-matching active rows in MzSliver',
      (tester) async {
        final items = [
          ('root', const MzTreeItemInfo(hasChildren: true, expanded: true)),
          ('r1', const MzTreeItemInfo(depth: 1)),
          ('r2', const MzTreeItemInfo(depth: 1)),
          ('r3', const MzTreeItemInfo(depth: 1, isLastSibling: true)),
        ];
        final guides = MzTreeGuides.solid(
          indent: 24,
          color: _restColor,
          activeColor: _activeColor,
          activeIndex: 1,
          highlight: MzTreeGuideHighlight(
            traceOnActive: false,
            traceOnHover: false,
            effect: MzTreeGlowEffect.trace,
            glowColor: _glowColor,
            duration: const Duration(milliseconds: 400),
            repeat: true,
            alwaysGlowWhen: (i, _) => i == 3,
          ),
        );

        Widget build(double height) => Directionality(
          textDirection: TextDirection.ltr,
          child: MediaQuery(
            data: MediaQueryData(size: Size(400, height)),
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 400,
                height: height,
                child: CustomScrollView(
                  slivers: [
                    MzSliver.builder(
                      itemCount: items.length,
                      itemExtent: 40,
                      treeInfoBuilder: (i) => items[i].$2,
                      treeGuides: guides,
                      itemBuilder: (_, i) =>
                          SizedBox(height: 40, child: Text(items[i].$1)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        // 1. Viewport height 100 -> row 3 (y=120..160) offscreen, progress=0:
        // active row 1 (y=40..80) keeps _activeColor, NOT _restColor.
        await tester.pumpWidget(build(100));
        final sliver = _rawSliverRender(tester);
        final offscreenRow1 = <Paint>[];
        sliver.treeGuidesController!.paintVisibleUnpinned(
          _BandPaintCanvas(offscreenRow1, yMin: 40, yMax: 80),
          Offset.zero,
          clipStart: 0,
          clipEnd: 100,
        );
        expect(offscreenRow1, hasLength(2));
        expect(
          offscreenRow1.every(
            (p) => p.color.toARGB32() == _activeColor.toARGB32(),
          ),
          isTrue,
        );

        // 2. Viewport height 200 -> row 3 visible and glowing: active row 1
        // still paints only its 2 solid _activeColor strokes (no glow/trace).
        await tester.pumpWidget(build(200));
        await tester.pump(const Duration(milliseconds: 200));
        final onscreenRow1 = <Paint>[];
        sliver.treeGuidesController!.paintVisibleUnpinned(
          _BandPaintCanvas(onscreenRow1, yMin: 40, yMax: 80),
          Offset.zero,
          clipStart: 0,
          clipEnd: 200,
        );
        expect(onscreenRow1, hasLength(2));
        expect(
          onscreenRow1.every(
            (p) =>
                p.color.toARGB32() == _activeColor.toARGB32() &&
                p.maskFilter == null,
          ),
          isTrue,
        );
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'unpinned alwaysGlowWhen row preserves gradient and activeColor halo '
      'across hover and non-tracing selection',
      (tester) async {
        const pureRed = Color(0xffff0000);
        const pureGreen = Color(0xff00ff00);
        const pureBlue = Color(0xff0000ff);
        final items = [
          ('root', const MzTreeItemInfo(hasChildren: true, expanded: true)),
          (
            'parent',
            const MzTreeItemInfo(
              depth: 1,
              hasChildren: true,
              expanded: true,
              ancestorLines: [true],
            ),
          ),
          (
            'live',
            const MzTreeItemInfo(
              depth: 2,
              isLastSibling: true,
              ancestorLines: [true, false],
            ),
          ),
          ('other', const MzTreeItemInfo(depth: 1, isLastSibling: true)),
        ];

        Future<(int r, int g, int b, int a)> sampleUnpinnedPixel(
          RenderMzSliver sliver, {
          required int x,
          required int y,
        }) async {
          final recorder = ui.PictureRecorder();
          final canvas = Canvas(recorder);
          sliver.treeGuidesController!.paintVisibleUnpinned(
            canvas,
            Offset.zero,
            clipStart: 0,
            clipEnd: 200,
          );
          final picture = recorder.endRecording();
          final image = picture.toImageSync(80, 200);
          final bytes = (await tester.runAsync(image.toByteData))!;
          image.dispose();
          picture.dispose();
          final offset = (y * 80 + x) * 4;
          return (
            bytes.getUint8(offset),
            bytes.getUint8(offset + 1),
            bytes.getUint8(offset + 2),
            bytes.getUint8(offset + 3),
          );
        }

        Widget buildSliver(MzTreeGuides guides) => Directionality(
          textDirection: TextDirection.ltr,
          child: MediaQuery(
            data: const MediaQueryData(size: Size(400, 200)),
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 400,
                height: 200,
                child: CustomScrollView(
                  slivers: [
                    MzSliver.builder(
                      itemCount: items.length,
                      itemExtent: 40,
                      treeInfoBuilder: (i) => items[i].$2,
                      treeGuides: guides,
                      itemBuilder: (_, i) =>
                          SizedBox(height: 40, child: Text(items[i].$1)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: Offset.zero);

        // Scenario 1a: Hovering an unpinned alwaysGlowWhen row with
        // traceOnHover: false, traceOnActive: false, highlight.gradient:
        // liveGrad keeps liveGrad instead of stripping it via _hoverLight.
        var liveCalls = 0;
        final liveGrad = _CountingGradient(
          const [pureRed, pureRed],
          onCreate: () => liveCalls++,
        );
        await tester.pumpWidget(
          buildSliver(
            MzTreeGuides.solid(
              indent: 24,
              color: _restColor,
              activeColor: pureBlue,
              hoverColor: pureGreen,
              highlight: MzTreeGuideHighlight(
                traceOnHover: false,
                traceOnActive: false,
                gradient: liveGrad,
                duration: const Duration(milliseconds: 400),
                repeat: true,
                alwaysGlowWhen: (i, _) => i == 2,
              ),
            ),
          ),
        );
        // Hover rail 1 (x = 36) of unpinned row 2 (y = 80..120).
        await mouse.moveTo(const Offset(36, 100));
        await tester.pump();

        var sliver = _rawSliverRender(tester);
        liveCalls = 0;
        final hoverHlPaints = <Paint>[];
        sliver.treeGuidesController!.paintVisibleUnpinned(
          _BandPaintCanvas(hoverHlPaints, yMin: 80, yMax: 120, x: 36),
          Offset.zero,
          clipStart: 0,
          clipEnd: 200,
        );
        expect(liveCalls, greaterThan(0));
        expect(hoverHlPaints, isNotEmpty);
        expect(
          hoverHlPaints.every((p) => p.shader != null),
          isTrue,
          reason:
              'hovering unpinned alwaysGlowWhen row must keep '
              'highlight.gradient instead of stripping it',
        );
        final px1a = await sampleUnpinnedPixel(sliver, x: 36, y: 90);
        expect(px1a.$4, greaterThan(0));
        expect(
          px1a.$1,
          greaterThan(px1a.$2),
          reason: 'hovered alwaysGlowWhen row must render liveGrad (red)',
        );

        // Scenario 1b: Hovering an unpinned alwaysGlowWhen row with
        // activeGradient: liveGrad and hoverGradient: null (or green
        // hoverGradient) keeps liveGrad instead of stripping or flipping.
        const hoverGrad = LinearGradient(colors: [pureGreen, pureGreen]);
        for (final hGrad in <Gradient?>[null, hoverGrad]) {
          await tester.pumpWidget(
            buildSliver(
              MzTreeGuides.solid(
                indent: 24,
                color: _restColor,
                activeColor: pureBlue,
                hoverColor: pureGreen,
                activeGradient: liveGrad,
                hoverGradient: hGrad,
                highlight: MzTreeGuideHighlight(
                  traceOnHover: hGrad != null,
                  traceOnActive: false,
                  duration: const Duration(milliseconds: 400),
                  repeat: true,
                  alwaysGlowWhen: (i, _) => i == 2,
                ),
              ),
            ),
          );
          await tester.pump();
          sliver = _rawSliverRender(tester);
          final paints = <Paint>[];
          sliver.treeGuidesController!.paintVisibleUnpinned(
            _BandPaintCanvas(paints, yMin: 80, yMax: 120, x: 36),
            Offset.zero,
            clipStart: 0,
            clipEnd: 200,
          );
          expect(paints, isNotEmpty);
          expect(
            paints.every((p) => p.shader != null),
            isTrue,
            reason:
                'hovering unpinned alwaysGlowWhen row with activeGradient '
                'and hoverGradient=$hGrad must keep activeShader',
          );
          final px = await sampleUnpinnedPixel(sliver, x: 36, y: 90);
          expect(px.$4, greaterThan(0));
          expect(
            px.$1,
            greaterThan(px.$2),
            reason:
                'hovering unpinned alwaysGlowWhen row must keep '
                'activeGradient (red) instead of hoverGradient=$hGrad',
          );
        }

        // Move pointer off the list before testing selection without hover.
        await mouse.moveTo(const Offset(500, 500));
        await tester.pump();

        // Scenario 2: Selecting an unpinned alwaysGlowWhen row (activeIndex:
        // 1 spans both parent row 1 and child row 2) with traceOnActive:
        // false, highlight.gradient: liveGrad, activeGradient: null keeps
        // liveGrad on row 2 without leaking it to non-matching row 1.
        await tester.pumpWidget(
          buildSliver(
            MzTreeGuides.solid(
              indent: 24,
              color: _restColor,
              activeColor: pureBlue,
              activeIndex: 1,
              highlight: MzTreeGuideHighlight(
                traceOnHover: false,
                traceOnActive: false,
                gradient: liveGrad,
                duration: const Duration(milliseconds: 400),
                repeat: true,
                alwaysGlowWhen: (i, _) => i == 2,
              ),
            ),
          ),
        );
        await tester.pump();
        sliver = _rawSliverRender(tester);

        final row2SelectedPaints = <Paint>[];
        sliver.treeGuidesController!.paintVisibleUnpinned(
          _BandPaintCanvas(row2SelectedPaints, yMin: 80, yMax: 120, x: 36),
          Offset.zero,
          clipStart: 0,
          clipEnd: 200,
        );
        expect(row2SelectedPaints, isNotEmpty);
        expect(
          row2SelectedPaints.every((p) => p.shader != null),
          isTrue,
          reason:
              'selected unpinned alwaysGlowWhen row with traceOnActive: false '
              'and activeGradient: null must keep highlight.gradient',
        );
        final px2 = await sampleUnpinnedPixel(sliver, x: 36, y: 90);
        expect(px2.$4, greaterThan(0));
        expect(
          px2.$1,
          greaterThan(px2.$3),
          reason:
              'selected unpinned alwaysGlowWhen row must render liveGrad '
              '(red), not solid activeColor (blue)',
        );

        final row1SelectedPaints = <Paint>[];
        sliver.treeGuidesController!.paintVisibleUnpinned(
          _BandPaintCanvas(row1SelectedPaints, yMin: 40, yMax: 80, x: 12),
          Offset.zero,
          clipStart: 0,
          clipEnd: 200,
        );
        expect(row1SelectedPaints, isNotEmpty);
        expect(
          row1SelectedPaints.every(
            (p) =>
                p.shader == null && p.color.toARGB32() == pureBlue.toARGB32(),
          ),
          isTrue,
          reason:
              'non-matching active row in same branch must stay solid '
              'activeColor without leaking highlight.gradient',
        );

        // Scenario 3: Hovering an unpinned alwaysGlowWhen row with outer halo
        // (blurRadius > 0) and traceOnHover: true keeps activeColor (blue)
        // halo instead of flipping to hoverColor (green).
        await tester.pumpWidget(
          buildSliver(
            MzTreeGuides.solid(
              indent: 24,
              color: _restColor,
              activeColor: pureBlue,
              hoverColor: pureGreen,
              highlight: MzTreeGuideHighlight(
                blurRadius: 4,
                traceOnActive: false,
                duration: const Duration(milliseconds: 400),
                repeat: true,
                alwaysGlowWhen: (i, _) => i == 2,
              ),
            ),
          ),
        );
        await mouse.moveTo(const Offset(36, 100));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        sliver = _rawSliverRender(tester);

        final haloPaints = <Paint>[];
        sliver.treeGuidesController!.paintVisibleUnpinned(
          _BandPaintCanvas(haloPaints, yMin: 80, yMax: 120, x: 36),
          Offset.zero,
          clipStart: 0,
          clipEnd: 200,
        );
        expect(
          haloPaints.any((p) => p.maskFilter != null && p.shader != null),
          isTrue,
          reason: 'outer halo must paint blurred glowShader on row 2',
        );
        // Sample (x = 39, y = 90): 3px right of rail 1 (x = 36), above elbow
        // at y = 100, strictly inside the blurred halo glow.
        final px3 = await sampleUnpinnedPixel(sliver, x: 39, y: 90);
        expect(px3.$4, greaterThan(0), reason: 'halo must paint pixels');
        expect(
          px3.$3,
          greaterThan(px3.$2),
          reason:
              'hovering unpinned alwaysGlowWhen row with outer halo must '
              'keep activeColor (blue) halo, not flip to hoverColor (green)',
        );

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'alwaysGlowWhen highlight.gradient does not leak onto non-tracing '
      'active or hovered sibling rails',
      (tester) async {
        const pureRed = Color(0xffff0000);
        const redGrad = LinearGradient(colors: [pureRed, pureRed]);
        final items = <(String, MzTreeItemInfo)>[
          ('root', const MzTreeItemInfo(hasChildren: true, expanded: true)),
          ('glowing', const MzTreeItemInfo(depth: 1, ancestorLines: [true])),
          ('target', const MzTreeItemInfo(depth: 1, isLastSibling: true)),
        ];

        Future<(int r, int g, int b, int a)> sampleUnpinnedPixel(
          RenderMzSliver sliver, {
          required int x,
          required int y,
        }) async {
          final recorder = ui.PictureRecorder();
          final canvas = Canvas(recorder);
          sliver.treeGuidesController!.paintVisibleUnpinned(
            canvas,
            Offset.zero,
            clipStart: 0,
            clipEnd: 200,
          );
          final picture = recorder.endRecording();
          final image = picture.toImageSync(80, 200);
          final bytes = (await tester.runAsync(image.toByteData))!;
          image.dispose();
          picture.dispose();
          final offset = (y * 80 + x) * 4;
          return (
            bytes.getUint8(offset),
            bytes.getUint8(offset + 1),
            bytes.getUint8(offset + 2),
            bytes.getUint8(offset + 3),
          );
        }

        // Case 1: Active row 2 level 0 with traceOnActive: false and no
        // activeColor/activeGradient must NOT inherit row 1's alwaysGlowWhen
        // highlight.gradient.
        await tester.pumpWidget(
          _interactiveTreeApp(
            nodes: items,
            treeGuides: MzTreeGuides.solid(
              indent: 24,
              color: _restColor,
              activeIndex: 2,
              activeLevel: 0,
              highlight: MzTreeGuideHighlight(
                traceOnActive: false,
                traceOnHover: false,
                gradient: redGrad,
                duration: const Duration(milliseconds: 400),
                repeat: true,
                alwaysGlowWhen: (i, _) => i == 1,
              ),
            ),
          ),
        );
        await tester.pump();

        var sliver = _rawSliverRender(tester);
        final activeRow1Paints = <Paint>[];
        sliver.treeGuidesController!.paintVisibleUnpinned(
          _BandPaintCanvas(activeRow1Paints, yMin: 40, yMax: 80, x: 12),
          Offset.zero,
          clipStart: 0,
          clipEnd: 200,
        );
        expect(activeRow1Paints, isNotEmpty);
        expect(
          activeRow1Paints.every((p) => p.shader != null),
          isTrue,
          reason: 'row 1 matches alwaysGlowWhen and must paint with redGrad',
        );
        final row1ActivePx = await sampleUnpinnedPixel(sliver, x: 12, y: 50);
        expect(row1ActivePx.$4, greaterThan(0));
        expect(row1ActivePx.$1, greaterThan(row1ActivePx.$3));

        final activeRow2Paints = <Paint>[];
        sliver.treeGuidesController!.paintVisibleUnpinned(
          _BandPaintCanvas(activeRow2Paints, yMin: 80, yMax: 120, x: 12),
          Offset.zero,
          clipStart: 0,
          clipEnd: 200,
        );
        expect(activeRow2Paints, isNotEmpty);
        expect(
          activeRow2Paints.every(
            (p) =>
                p.shader == null && p.color.toARGB32() == _restColor.toARGB32(),
          ),
          isTrue,
          reason:
              'non-tracing active row 2 level 0 must stay solid resting color '
              'without leaking row 1 alwaysGlowWhen gradient',
        );

        // Case 2: Hovered row 2 level 0 with onGuideHover, traceOnHover: false,
        // and no hoverColor/hoverGradient must NOT inherit row 1's gradient.
        await tester.pumpWidget(
          _interactiveTreeApp(
            nodes: items,
            treeGuides: MzTreeGuides.solid(
              indent: 24,
              color: _restColor,
              onGuideHover: (_, _) {},
              highlight: MzTreeGuideHighlight(
                traceOnActive: false,
                traceOnHover: false,
                gradient: redGrad,
                duration: const Duration(milliseconds: 400),
                repeat: true,
                alwaysGlowWhen: (i, _) => i == 1,
              ),
            ),
          ),
        );
        await tester.pump();

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: Offset.zero);
        await mouse.moveTo(const Offset(12, 100));
        await tester.pump();

        sliver = _rawSliverRender(tester);
        expect(sliver.treeGuidesController!.debugHoveredIndex, 2);
        expect(sliver.treeGuidesController!.debugHoveredLevel, 0);

        final hoverRow1Paints = <Paint>[];
        sliver.treeGuidesController!.paintVisibleUnpinned(
          _BandPaintCanvas(hoverRow1Paints, yMin: 40, yMax: 80, x: 12),
          Offset.zero,
          clipStart: 0,
          clipEnd: 200,
        );
        expect(hoverRow1Paints, isNotEmpty);
        expect(
          hoverRow1Paints.every((p) => p.shader != null),
          isTrue,
          reason: 'row 1 matches alwaysGlowWhen and must paint with redGrad',
        );
        final row1HoverPx = await sampleUnpinnedPixel(sliver, x: 12, y: 50);
        expect(row1HoverPx.$4, greaterThan(0));
        expect(row1HoverPx.$1, greaterThan(row1HoverPx.$3));

        final hoverRow2Paints = <Paint>[];
        sliver.treeGuidesController!.paintVisibleUnpinned(
          _BandPaintCanvas(hoverRow2Paints, yMin: 80, yMax: 120, x: 12),
          Offset.zero,
          clipStart: 0,
          clipEnd: 200,
        );
        expect(hoverRow2Paints, isNotEmpty);
        expect(
          hoverRow2Paints.every(
            (p) =>
                p.shader == null && p.color.toARGB32() == _restColor.toARGB32(),
          ),
          isTrue,
          reason:
              'non-tracing hovered row 2 level 0 must stay solid resting color '
              'without leaking row 1 alwaysGlowWhen gradient',
        );

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'pinned depth-0 root matching alwaysGlowWhen with no paintable guides '
      'settles without starting an infinite glow repaint loop',
      (tester) async {
        final items = <(String, MzTreeItemInfo)>[
          ('root', const MzTreeItemInfo(hasChildren: true, expanded: true)),
          ('child', const MzTreeItemInfo(depth: 1, isLastSibling: true)),
        ];

        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: MediaQuery(
              data: const MediaQueryData(size: Size(400, 200)),
              child: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 400,
                  height: 200,
                  child: CustomScrollView(
                    slivers: [
                      MzSliver.builder(
                        itemCount: items.length,
                        itemExtent: 40,
                        itemKindBuilder: (i) => i == 0
                            ? const MzSliverItemKind.header(level: 0)
                            : MzSliverItemKind.item,
                        treeInfoBuilder: (i) => items[i].$2,
                        treeGuides: MzTreeGuides.solid(
                          indent: 24,
                          color: _restColor,
                          highlight: MzTreeGuideHighlight(
                            alwaysGlowWhen: (i, info) => info.hasChildren,
                            duration: const Duration(milliseconds: 400),
                          ),
                        ),
                        itemBuilder: (_, i) =>
                            SizedBox(height: 40, child: Text(items[i].$1)),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );

        final sliver = _rawSliverRender(tester);
        expect(sliver.pinnedHeaders, contains(0));

        await tester.pumpAndSettle();
        expect(sliver.treeGuidesController!.debugIsGlowAnimating, isFalse);
        expect(tester.binding.hasScheduledFrame, isFalse);

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'AlignmentDirectional gradients on MzTreeGuides render cleanly in LTR '
      'and RTL, invalidate line shader cache on direction flip, and dispose',
      (tester) async {
        const dirLinear = LinearGradient(
          begin: AlignmentDirectional.centerStart,
          end: AlignmentDirectional.centerEnd,
          colors: [_restColor, _activeColor],
        );
        const dirRadial = RadialGradient(
          center: AlignmentDirectional.topStart,
          focal: AlignmentDirectional.bottomEnd,
          colors: [_activeColor, _hoverColor],
        );
        final activeSeenDirs = <TextDirection?>[];
        final trackedActive = _DirectionalSpyGradient(
          dirLinear,
          activeSeenDirs,
        );
        final items = <(String, MzTreeItemInfo)>[
          ('root', const MzTreeItemInfo(hasChildren: true, expanded: true)),
          ('childA', const MzTreeItemInfo(depth: 1, ancestorLines: [true])),
          ('childB', const MzTreeItemInfo(depth: 1, isLastSibling: true)),
        ];

        Widget buildApp({
          required TextDirection direction,
          required Gradient glowGradient,
          bool includeActiveGradient = true,
        }) => Directionality(
          textDirection: direction,
          child: MediaQuery(
            data: const MediaQueryData(size: Size(400, 200)),
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 400,
                height: 200,
                child: CustomScrollView(
                  slivers: [
                    MzSliver.builder(
                      itemCount: items.length,
                      itemExtent: 40,
                      itemKindBuilder: (i) => i == 0
                          ? const MzSliverItemKind.header(level: 0)
                          : MzSliverItemKind.item,
                      treeInfoBuilder: (i) => items[i].$2,
                      treeGuides: MzTreeGuides.solid(
                        indent: 24,
                        gradient: dirLinear,
                        activeGradient: includeActiveGradient
                            ? trackedActive
                            : null,
                        hoverGradient: dirRadial,
                        activeIndex: 1,
                        onGuideHover: (_, _) {},
                        highlight: MzTreeGuideHighlight(
                          gradient: dirRadial,
                          glowGradient: glowGradient,
                          duration: const Duration(milliseconds: 400),
                          blurRadius: 3,
                        ),
                      ),
                      itemBuilder: (_, i) =>
                          SizedBox(height: 40, child: Text(items[i].$1)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        // 1. Render LTR with AlignmentDirectional LinearGradient glowGradient.
        await tester.pumpWidget(
          buildApp(direction: TextDirection.ltr, glowGradient: dirLinear),
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.takeException(), isNull);
        expect(activeSeenDirs, contains(TextDirection.ltr));

        // Hover childB (row 2, y = 80..120) so hoverGradient (dirRadial) builds
        // its shader in LTR.
        final mouse = await tester.createGesture(
          kind: ui.PointerDeviceKind.mouse,
        );
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: const Offset(12, 100));
        await tester.pump();
        expect(tester.takeException(), isNull);

        // 2. Flip to RTL with AlignmentDirectional RadialGradient glowGradient:
        // _BranchLight.lineShaderFor must invalidate cache and rebuild for RTL.
        activeSeenDirs.clear();
        await tester.pumpWidget(
          buildApp(direction: TextDirection.rtl, glowGradient: dirRadial),
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.takeException(), isNull);
        expect(activeSeenDirs, contains(TextDirection.rtl));

        // Hover childB on the RTL rail edge (x = 400 - 12 = 388) so
        // hoverGradient (dirRadial) rebuilds with RTL.
        await mouse.moveTo(const Offset(388, 100));
        await tester.pump();
        expect(tester.takeException(), isNull);

        // 3. Also exercise highlight.gradient directly (without activeGradient
        // shadowing it) in both RTL and LTR.
        for (final dir in [TextDirection.rtl, TextDirection.ltr]) {
          await tester.pumpWidget(
            buildApp(
              direction: dir,
              glowGradient: dirRadial,
              includeActiveGradient: false,
            ),
          );
          await tester.pump(const Duration(milliseconds: 100));
          expect(tester.takeException(), isNull);
        }

        // 4. Unmount cleanly (verifies leak/shader disposal).
        await tester.pumpWidget(const SizedBox.shrink());
        expect(tester.takeException(), isNull);
      },
    );
  });
}

class _DirectionalSpyGradient extends Gradient {
  const _DirectionalSpyGradient(this._inner, this.seenDirections)
    : super(colors: const [_restColor, _activeColor]);

  final Gradient _inner;
  final List<TextDirection?> seenDirections;

  @override
  Shader createShader(Rect rect, {TextDirection? textDirection}) {
    seenDirections.add(textDirection);
    return _inner.createShader(rect, textDirection: textDirection);
  }

  @override
  Gradient scale(double factor) => this;

  @override
  Gradient withOpacity(double opacity) => this;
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
          ..shader = paint.shader
          ..maskFilter = paint.maskFilter,
      );
    }
  }

  @override
  void noSuchMethod(Invocation invocation) {}
}

class _BandPaintCanvas implements Canvas {
  _BandPaintCanvas(
    this.paints, {
    required this.yMin,
    required this.yMax,
    this.x,
  });

  final List<Paint> paints;
  final double yMin;
  final double yMax;
  final double? x;

  @override
  void drawLine(Offset p1, Offset p2, Paint paint) {
    final midY = (p1.dy + p2.dy) * 0.5;
    if (midY >= yMin &&
        midY <= yMax &&
        (x == null || ((p1.dx - x!).abs() < 1 && (p2.dx - x!).abs() < 1))) {
      paints.add(
        Paint()
          ..color = paint.color
          ..shader = paint.shader
          ..maskFilter = paint.maskFilter,
      );
    }
  }

  @override
  void noSuchMethod(Invocation invocation) {}
}

class _LineRecordingCanvas implements Canvas {
  _LineRecordingCanvas(this.lines);

  final List<(Offset, Offset, Shader?)> lines;

  @override
  void drawLine(Offset p1, Offset p2, Paint paint) {
    lines.add((p1, p2, paint.shader));
  }

  @override
  void noSuchMethod(Invocation invocation) {}
}

class _RecordingPaintingContext extends PaintingContext {
  _RecordingPaintingContext(
    super._containerLayer,
    this._canvas,
    super.estimatedBounds,
  );

  final Canvas _canvas;

  @override
  Canvas get canvas => _canvas;
}

class _FlakyOnceGradient extends Gradient {
  _FlakyOnceGradient(List<Color> colors)
    : _threw = [false],
      super(colors: colors);

  final List<bool> _threw;

  @override
  Shader createShader(Rect rect, {TextDirection? textDirection}) {
    if (!_threw[0]) {
      _threw[0] = true;
      throw StateError('transient shader creation failure');
    }
    return LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: colors,
    ).createShader(rect, textDirection: textDirection);
  }

  @override
  Gradient scale(double factor) => this;

  @override
  Gradient withOpacity(double opacity) => this;
}

class _MinimalDelegate extends MzSliverChildDelegate {
  @override
  int get childCount => 1;

  @override
  Widget build(BuildContext context, int index) => const SizedBox.shrink();
}

class _TreeGuideHoverHost extends StatefulWidget {
  const _TreeGuideHoverHost({required this.events, super.key});

  final List<(int?, int?)> events;

  @override
  State<_TreeGuideHoverHost> createState() => _TreeGuideHoverHostState();
}

class _TreeGuideHoverHostState extends State<_TreeGuideHoverHost> {
  int _count = 5;
  bool _interactive = true;
  (int?, int?) _hovered = (null, null);

  void setCount(int count) => setState(() => _count = count);

  void setInteractive({required bool interactive}) =>
      setState(() => _interactive = interactive);

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Text('hover:${_hovered.$1}:${_hovered.$2}'),
      Expanded(
        child: CustomScrollView(
          slivers: [
            MzSliver.builder(
              itemCount: _count,
              itemExtent: 40,
              treeInfoBuilder: (i) => MzTreeItemInfo(
                depth: i == 0 ? 0 : 1,
                ancestorLines: const [true],
              ),
              treeGuides: _interactive
                  ? MzTreeGuides.rail(
                      color: _restColor,
                      hoverColor: _hoverColor,
                      indent: 24,
                      // Unconditional setState (no `if (mounted)` guard) so any
                      // post-dispose callback surfaces immediately as a
                      // FlutterError.
                      onGuideHover: (i, l) {
                        setState(() {
                          _hovered = (i, l);
                          widget.events.add((i, l));
                        });
                      },
                    )
                  : const MzTreeGuides.rail(color: _restColor, indent: 24),
              itemBuilder: (_, i) => SizedBox(height: 40, child: Text('r$i')),
            ),
          ],
        ),
      ),
    ],
  );
}
