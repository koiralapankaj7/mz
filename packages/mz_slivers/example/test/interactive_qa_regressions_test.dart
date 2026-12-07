import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_sliver_example/data/section_plan.dart';
import 'package:mz_sliver_example/pages/common/rows.dart';
import 'package:mz_slivers/mz_slivers.dart';

import 'support/gallery_harness.dart';

/// Whether the sliver child hosting [element] is currently pinned by its
/// enclosing `MzSliver`.
bool _isPinnedSliverChild(Element element) {
  var ro = element.renderObject;
  while (ro != null && ro.parent is! RenderSliver) {
    ro = ro.parent;
  }
  return ro != null && ro.parentData.toString().contains('; pinned');
}

/// Finds the [MzDragHandle] inside the row displaying [label].
Finder _handleFor(String label) => find.descendant(
  of: find
      .ancestor(of: inDemo(find.text(label)), matching: find.byType(Row))
      .first,
  matching: find.byType(MzDragHandle),
);

/// Starts a drag from [start] to [end] in incremental pointer moves, leaving
/// the pointer down when [release] is false.
Future<TestGesture> _dragStepwise(
  WidgetTester tester,
  Offset start,
  Offset end, {
  int steps = 12,
  Duration holdBeforeRelease = Duration.zero,
  bool release = true,
}) async {
  final gesture = await tester.startGesture(start);
  await tester.pump();
  for (var i = 1; i <= steps; i++) {
    await gesture.moveTo(Offset.lerp(start, end, i / steps)!);
    await tester.pump(const Duration(milliseconds: 20));
  }
  if (holdBeforeRelease > Duration.zero) {
    await tester.pump(holdBeforeRelease);
  }
  if (release) {
    await gesture.up();
    await tester.pumpAndSettle();
  }
  return gesture;
}

void main() {
  group('PlaygroundPage interactive coverage', () {
    testWidgets('empty 0-rows state works on initial load and via toolbar', (
      tester,
    ) async {
      await pumpPage(tester, 'playground', sampleCount: 0);
      await tester.pumpAndSettle();
      expect(inDemo(find.text('Workspace 1')), findsNothing);
      expect(tester.takeException(), isNull);

      // Switch to 10 rows then back to 0 rows via the toolbar menu.
      await tester.tap(find.byKey(const ValueKey('toolbar:count')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('10 rows').last);
      await tester.pumpAndSettle();
      expect(inDemo(find.text('Workspace 1')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('toolbar:count')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('0 rows').last);
      await tester.pumpAndSettle();
      expect(inDemo(find.text('Workspace 1')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('tapping a task repeatedly increments its click chip', (
      tester,
    ) async {
      await pumpPage(tester, 'playground', sampleCount: 18);
      await tester.pumpAndSettle();
      await tester.tap(inDemo(find.text('Task #1')));
      await tester.pumpAndSettle();
      expect(inDemo(find.text('1')), findsOneWidget);
      await tester.tap(inDemo(find.text('Task #1')));
      await tester.pumpAndSettle();
      expect(inDemo(find.text('2')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('collapsing a pinned header while scrolled down works', (
      tester,
    ) async {
      await pumpPage(tester, 'playground', sampleCount: 72);
      await tester.pumpAndSettle();
      // Scroll so Workspace 1 is pinned at the top under the SliverAppBar.
      await tester.drag(demoScrollView, const Offset(0, -300));
      await tester.pumpAndSettle();
      final viewport = tester.getRect(demoScrollView);
      final ws1Rect = tester.getRect(inDemo(find.text('Workspace 1')));
      expect(ws1Rect.top, greaterThanOrEqualTo(viewport.top));

      await tester.tap(inDemo(find.text('Workspace 1')));
      await tester.pumpAndSettle();
      expect(inDemo(find.text('Sprint 1.1')), findsNothing);
      expect(inDemo(find.text('Workspace 2')), findsOneWidget);

      // Collapsing at scrollOffset > collapsed height leaves Workspace 1
      // above the viewport; scroll back up to reveal and re-expand it.
      await tester.drag(demoScrollView, const Offset(0, 400));
      await tester.pumpAndSettle();
      await tester.tap(inDemo(find.text('Workspace 1')));
      await tester.pumpAndSettle();
      expect(inDemo(find.text('Sprint 1.1')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('spring-loaded hover auto-expands a collapsed section', (
      tester,
    ) async {
      await pumpPage(
        tester,
        'playground',
        sampleCount: 18,
        size: const Size(1600, 1400),
      );
      await tester.pumpAndSettle();
      // Collapse Sprint 1.2 so Task #4..#6 are hidden.
      await tester.tap(inDemo(find.text('Sprint 1.2')));
      await tester.pumpAndSettle();
      expect(inDemo(find.text('Task #4')), findsNothing);

      // Drag Task #1 onto collapsed Sprint 1.2 and hover past hover duration.
      final start = tester.getCenter(_handleFor('Task #1'));
      final target = tester.getCenter(inDemo(find.text('Sprint 1.2')));
      final gesture = await _dragStepwise(
        tester,
        start,
        target,
        holdBeforeRelease: const Duration(milliseconds: 800),
        release: false,
      );
      // Hover timer expanded Sprint 1.2 while the drag is still in flight.
      expect(inDemo(find.text('Task #4')), findsOneWidget);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Auto-expanded Sprint 1.2 on drag hover'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('dragging a section header moves its entire section', (
      tester,
    ) async {
      await pumpPage(
        tester,
        'playground',
        sampleCount: 18,
        size: const Size(1600, 1400),
      );
      await tester.pumpAndSettle();
      // Collapse both sprints so moving Sprint 1.1 below Sprint 1.2 is compact.
      await tester.tap(inDemo(find.text('Sprint 1.1')));
      await tester.pumpAndSettle();
      await tester.tap(inDemo(find.text('Sprint 1.2')));
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(inDemo(find.text('Sprint 1.1'))).dy,
        lessThan(tester.getTopLeft(inDemo(find.text('Sprint 1.2'))).dy),
      );

      final start = tester.getCenter(_handleFor('Sprint 1.1'));
      final target = tester
          .getRect(inDemo(find.text('Sprint 1.2')))
          .bottomCenter;
      await _dragStepwise(tester, start, target + const Offset(0, 16));
      expect(
        tester.getTopLeft(inDemo(find.text('Sprint 1.1'))).dy,
        greaterThan(tester.getTopLeft(inDemo(find.text('Sprint 1.2'))).dy),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('horizontal drag reorders items along the horizontal axis', (
      tester,
    ) async {
      await pumpPage(tester, 'playground', sampleCount: 18);
      await tester.pumpAndSettle();
      await tapControl(
        tester,
        find.byKey(const ValueKey('switch:Horizontal axis')),
      );
      await tester.pumpAndSettle();

      final start = tester.getCenter(_handleFor('Task #1'));
      final target = tester.getCenter(inDemo(find.text('Task #2')));
      await _dragStepwise(tester, start, target + const Offset(60, 0));
      expect(
        tester.getTopLeft(inDemo(find.text('Task #1'))).dx,
        greaterThan(tester.getTopLeft(inDemo(find.text('Task #2'))).dx),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('reverse scroll drag reorders items cleanly', (tester) async {
      await pumpPage(tester, 'playground', sampleCount: 18);
      await tester.pumpAndSettle();
      await tapControl(
        tester,
        find.byKey(const ValueKey('switch:Reverse scroll')),
      );
      await tester.pumpAndSettle();

      final beforeY = tester.getTopLeft(inDemo(find.text('Task #1'))).dy;
      final start = tester.getCenter(_handleFor('Task #1'));
      final target = tester.getCenter(inDemo(find.text('Task #3')));
      await _dragStepwise(tester, start, target);
      expect(
        tester.getTopLeft(inDemo(find.text('Task #1'))).dy,
        lessThan(beforeY),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('RTL drag reorders items cleanly', (tester) async {
      await pumpPage(tester, 'playground', sampleCount: 18);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('toolbar:direction')));
      await tester.pumpAndSettle();

      final beforeY = tester.getTopLeft(inDemo(find.text('Task #1'))).dy;
      final start = tester.getCenter(_handleFor('Task #1'));
      final target = tester.getCenter(inDemo(find.text('Task #3')));
      await _dragStepwise(tester, start, target);
      expect(
        tester.getTopLeft(inDemo(find.text('Task #1'))).dy,
        greaterThan(beforeY),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('toggling followsPin and clipRows while scrolled is clean', (
      tester,
    ) async {
      await pumpPage(tester, 'playground', sampleCount: 36);
      await tester.pumpAndSettle();
      await tester.drag(demoScrollView, const Offset(0, -350));
      await tester.pumpAndSettle();

      for (final key in const [
        ValueKey('switch:Decoration follows pin'),
        ValueKey('switch:Clip rows under pins'),
        ValueKey('switch:Decoration follows pin'),
        ValueKey('switch:Clip rows under pins'),
      ]) {
        await tapControl(tester, find.byKey(key));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$key');
      }
    });
  });

  group('Phase 1 live-QA defect regressions', () {
    testWidgets(
      'ReorderListPage: lifted drag proxy retains MzReorderableItemInfo badge',
      (tester) async {
        await pumpPage(tester, 'reorder-list', sampleCount: 30);
        await tester.pumpAndSettle();
        expect(find.text('item 1'), findsOneWidget);

        // Pick up item 1 (Ravi Silva) and hold mid-drag in hidden source mode:
        // the hidden source stays mounted inside MzSliver (to preserve state),
        // while the lifted overlay proxy renders a second copy through the
        // sliver's OverlayPortal that must retain its `item 1` badge via
        // MzReorderableItemInfo.
        final handle = find.descendant(
          of: find
              .ancestor(
                of: inDemo(find.text('item 1')),
                matching: find.byType(PersonRow),
              )
              .first,
          matching: find.byType(MzDragHandle),
        );
        final start = tester.getCenter(handle);
        final gesture = await _dragStepwise(
          tester,
          start,
          start + const Offset(0, 120),
          release: false,
        );
        expect(
          find.descendant(
            of: find.byType(OverlayPortal),
            matching: find.text('item 1'),
          ),
          findsOneWidget,
        );
        expect(find.text('item 1'), findsNWidgets(2));
        await gesture.up();
        await tester.pumpAndSettle();
        expect(find.text('item 1'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'FocusPage: ArrowDown/ArrowUp moves focus across TextField rows in '
      'List and Grid',
      (tester) async {
        await pumpPage(tester, 'focus', sampleCount: 40);
        await tester.pumpAndSettle();

        // List mode: focus first name field, press ArrowDown, then ArrowUp.
        await tester.tap(inDemo(find.byType(TextField)).first);
        await tester.pumpAndSettle();
        expect(find.text('Ravi Silva · name'), findsOneWidget);

        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
        expect(find.text('Hugo Hughes · name'), findsOneWidget);

        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await tester.pumpAndSettle();
        expect(find.text('Ravi Silva · name'), findsOneWidget);

        // Grid mode (3 columns): ArrowDown stays in column 0 (row 0 -> row 3).
        await tapControl(
          tester,
          find.byKey(const ValueKey('switch:Grid layout')),
        );
        await tester.pumpAndSettle();
        await tester.tap(inDemo(find.byType(TextField)).first);
        await tester.pumpAndSettle();
        expect(find.text('Ravi Silva · name'), findsOneWidget);

        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
        expect(find.text('Marco Müller · name'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'PinnedHeadersPage: tight 360h viewport never overlaps pinned headers '
      'and pinned footers',
      (tester) async {
        await pumpPage(
          tester,
          'pinned-headers',
          sampleCount: 100,
          size: const Size(1440, 360),
        );
        await tester.pumpAndSettle();

        var sawBothPinned = false;
        for (final dragDy in const [-200.0, -200.0, -300.0, -500.0]) {
          await tester.drag(demoScrollView, Offset(0, dragDy));
          await tester.pumpAndSettle();

          final pinnedHeaders = [
            for (final element in inDemo(find.byType(GroupHeader)).evaluate())
              if (_isPinnedSliverChild(element))
                tester.getRect(find.byWidget(element.widget)),
          ];
          final pinnedFooters = [
            for (final element in inDemo(find.byType(GroupFooter)).evaluate())
              if (_isPinnedSliverChild(element))
                tester.getRect(find.byWidget(element.widget)),
          ];

          expect(pinnedHeaders, isNotEmpty);
          if (pinnedFooters.isNotEmpty) sawBothPinned = true;
          for (final h in pinnedHeaders) {
            for (final f in pinnedFooters) {
              expect(
                h.bottom <= f.top + 0.5,
                isTrue,
                reason: 'Pinned header $h overlapped pinned footer $f',
              );
            }
          }
          expect(tester.takeException(), isNull);
        }
        expect(sawBothPinned, isTrue);
      },
    );

    test('SectionPlan singular/plural countLabel formats 1 person cleanly', () {
      const single = ItemEntry(
        id: 'h0',
        kind: MzSliverItemKind.header(level: 0),
        depth: 0,
        count: 1,
      );
      const plural = ItemEntry(
        id: 'h1',
        kind: MzSliverItemKind.header(level: 0),
        depth: 0,
        count: 12,
      );
      expect(single.countLabel, '1 person');
      expect(plural.countLabel, '12 people');
    });
  });
}
