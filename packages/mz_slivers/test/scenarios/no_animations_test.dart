// While the platform or the app asks for no animations, everything of the
// list that would move over time is at its end at once: the glow of the tree
// guides, a layout transition, a drag and a reveal. The list hears the
// request, and its end, without a rebuild from above.
@TestOn('vm')
library;

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';

import '../support/test_host.dart';

void main() {
  void askForNone(WidgetTester tester, {required bool none}) {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        FakeAccessibilityFeatures(disableAnimations: none);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  }

  Widget tree() => testHost([
    MzSliver.builder(
      itemCount: 30,
      treeGuides: const MzTreeGuides.solid(
        activeIndex: 3,
        highlight: MzTreeGuideHighlight(repeat: true),
      ),
      treeInfoBuilder: (i) => MzTreeItemInfo(depth: i % 5),
      itemBuilder: (_, i) => SizedBox(height: 50, child: Text('$i')),
    ),
  ]);

  Future<bool> animates(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    return tester.binding.hasScheduledFrame;
  }

  testWidgets('a glow that repeats stops and goes on as the platform asks', (
    tester,
  ) async {
    await tester.pumpWidget(tree());
    expect(await animates(tester), isTrue);
    askForNone(tester, none: true);
    expect(await animates(tester), isFalse);
    askForNone(tester, none: false);
    expect(await animates(tester), isTrue);
  });

  testWidgets('a glow keeps still where the MediaQuery of the app asks', (
    tester,
  ) async {
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: tree(),
      ),
    );
    expect(await animates(tester), isFalse);
  });

  group('a layout transition', () {
    Widget list({required bool grid}) => testHost([
      MzSliver.builder(
        itemCount: 30,
        layout: grid
            ? MzGridLayout.count(crossAxisCount: 3)
            : const MzListLayout(),
        layoutTransition: const AnimationStyle(duration: Duration(seconds: 1)),
        itemBuilder: (_, i) => SizedBox(height: 50, child: Text('$i')),
      ),
    ]);
    bool slides(WidgetTester tester) => tester
        .renderObject<RenderMzSliver>(find.byType(MzSliver))
        .transitionActive;

    testWidgets('does not start', (tester) async {
      askForNone(tester, none: true);
      await tester.pumpWidget(list(grid: false));
      await tester.pumpWidget(list(grid: true));
      expect(slides(tester), isFalse);
    });

    testWidgets('that slides lands', (tester) async {
      await tester.pumpWidget(list(grid: false));
      await tester.pumpWidget(list(grid: true));
      await tester.pump(const Duration(milliseconds: 300));
      expect(slides(tester), isTrue);
      askForNone(tester, none: true);
      await tester.pump();
      expect(slides(tester), isFalse);
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isFalse);
    });
  });

  testWidgets('a drag moves the rows aside and lands at once', (tester) async {
    askForNone(tester, none: true);
    final drops = <(int, int)>[];
    await tester.pumpWidget(
      testHost(scaffold: true, [
        MzSliver.builder(
          itemCount: 8,
          itemExtent: 50,
          reorder: MzReorderConfig(
            motion: const MzReorderMotion(
              pickupAnimationDuration: Duration(seconds: 1),
              displaceAnimationDuration: Duration(seconds: 1),
            ),
            onReorder: (drop) => drops.add((drop.fromIndex, drop.toIndex)),
          ),
          itemBuilder: (_, i) => MzDragHandle(
            key: ValueKey(i),
            child: SizedBox(height: 50, child: Text('$i')),
          ),
        ),
      ]),
    );
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('1')),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(const Offset(0, 10));
    }
    await tester.pump();
    await tester.pump();
    expect(tester.getTopLeft(find.text('2')).dy, 50);
    await gesture.up();
    await tester.pump();
    expect(drops, [(1, 3)]);
  });

  testWidgets('a reveal is there in the next frame', (tester) async {
    askForNone(tester, none: true);
    final list = GlobalKey<MzSliverState>();
    await tester.pumpWidget(
      testHost([
        MzSliver.builder(
          key: list,
          itemCount: 200,
          itemExtent: 50,
          itemBuilder: (_, i) => Text('$i'),
        ),
      ]),
    );
    list.currentState!
        .revealIndex(100, alignment: 0, duration: const Duration(seconds: 1))
        .ignore();
    await tester.pump();
    expect(tester.getTopLeft(find.text('100')).dy, 0);
  });
}
