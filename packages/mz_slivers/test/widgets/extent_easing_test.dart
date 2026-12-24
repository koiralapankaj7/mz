// Gentle extent corrections (`MzSliver.extentEasing`): over rows that
// measure their own extent, the scrollbar thumb moves only with the user's
// scroll while the rows stay where layout puts them, and a list scrolled to
// its end is laid out from its end.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';
import 'package:mz_slivers/src/widgets/extent_easing.dart';
import 'package:mz_slivers/src/widgets/sliver.dart';

import '../support/test_rows.dart';

const double _viewport = 600;
const int _count = 3000;

/// Rows of three heights by region, none declared: the average of the rows
/// measured first is a poor estimate of the rest.
double _height(int i) => i < 300 ? 40 : (i < 1500 ? 120 : 30);

Widget _host(
  ScrollController controller, {
  MzExtentEasing? easing,
  int count = _count,
  GlobalKey<MzSliverState>? list,
  MzMountPacing? pacing,
}) => Directionality(
  textDirection: TextDirection.ltr,
  child: Center(
    child: SizedBox(
      width: 300,
      height: _viewport,
      child: CustomScrollView(
        controller: controller,
        slivers: [
          MzSliver(
            key: list,
            extentEasing: easing,
            pacing: pacing,
            delegate: testIndexed(
              itemCount: count,
              idAt: (i) => 'r$i',
              itemBuilder: (_, i) =>
                  SizedBox(height: _height(i), child: Text('r$i')),
            ),
          ),
        ],
      ),
    ),
  ),
);

/// The thumb of a scrollbar as long as the viewport: its length and its
/// top, as `ScrollbarPainter` places them (18 px minimum length).
double _thumbLength(ScrollMetrics m) {
  final total = m.maxScrollExtent - m.minScrollExtent + m.viewportDimension;
  return math.max(18, _viewport * m.viewportDimension / total).toDouble();
}

double _thumbTop(ScrollMetrics m, double pixels) {
  final range = m.maxScrollExtent - m.minScrollExtent;
  if (range <= 0) return 0;
  final p = pixels.clamp(m.minScrollExtent, m.maxScrollExtent);
  return (p - m.minScrollExtent) / range * (_viewport - _thumbLength(m));
}

/// What a scroll of `frames` frames of `delta` px each, through a user
/// drag, did to the thumb and the rows.
class _Scroll {
  /// The most the thumb moved in one frame beyond what the user's scroll
  /// moved it with the extent of the frame before.
  double maxJump = 0;

  /// The most a row on screen moved in one frame beyond the user's scroll.
  double maxContentShift = 0;

  /// Whether the thumb ever moved visibly against the scroll.
  bool reversed = false;
}

Future<_Scroll> _scroll(
  WidgetTester tester,
  ScrollController controller,
  double delta,
  int frames,
) async {
  final result = _Scroll();
  final drag = controller.position.drag(DragStartDetails(), () {});
  for (var f = 0; f < frames; f++) {
    final position = controller.position;
    if (delta > 0 && position.pixels >= position.maxScrollExtent) break;
    if (delta < 0 && position.pixels <= 0) break;
    final before = position.copyWith();
    final topBefore = _thumbTop(before, before.pixels);
    final expected = _thumbTop(before, before.pixels + delta);
    // A row in the middle of the viewport, followed through the frame.
    final row = _rowAt(tester, _viewport / 2);
    final rowTop = tester.getTopLeft(find.text('r$row')).dy;
    drag.update(
      DragUpdateDetails(
        globalPosition: Offset.zero,
        delta: Offset(0, -delta),
        primaryDelta: -delta,
      ),
    );
    await tester.pump();
    final after = controller.position;
    final top = _thumbTop(after, after.pixels);
    result.maxJump = math.max(result.maxJump, (top - expected).abs());
    // Sub-pixel steps back (a quarter pixel) do not count.
    if ((top - topBefore) * delta.sign < -0.25) result.reversed = true;
    final moved = tester.getTopLeft(find.text('r$row')).dy - rowTop;
    // The rows follow the drag up to either end of the list (at the end,
    // the list reports its true extent).
    final applied = delta > 0
        ? math.min(delta, after.maxScrollExtent - before.pixels)
        : math.max(delta, -before.pixels);
    result.maxContentShift = math.max(
      result.maxContentShift,
      (moved + applied).abs(),
    );
  }
  drag.end(DragEndDetails(primaryVelocity: 0));
  await tester.pump();
  return result;
}

/// The row whose box holds the viewport offset [y] (its center line).
int _rowAt(WidgetTester tester, double y) {
  final origin = tester.getTopLeft(find.byType(CustomScrollView)).dy;
  for (final element in find.byType(Text).evaluate()) {
    final box = element.renderObject! as RenderBox;
    if (!box.attached || !box.hasSize) continue;
    final parent = box.parent! as RenderBox;
    final top = parent.localToGlobal(Offset.zero).dy - origin;
    if (top <= y && top + parent.size.height > y) {
      return int.parse((element.widget as Text).data!.substring(1));
    }
  }
  throw StateError('no row at $y');
}

RenderMzSliver _render(WidgetTester tester) =>
    tester.renderObject(find.byType(RawMzSliver));

Rect _rowRect(WidgetTester tester, int index) {
  final origin = tester.getTopLeft(find.byType(CustomScrollView));
  return tester.getRect(find.text('r$index')).shift(-origin);
}

void main() {
  group('tuning bounds', () {
    // One frame of [state]'s layout at [offset], [remaining] of the
    // viewport left, the true extent [before] as it begins and [after] as
    // it ends (rows measured).
    double frame(
      MzExtentEasingState state, {
      required double offset,
      required double remaining,
      required double before,
      double? after,
    }) {
      state.beginPass(
        scrollOffset: offset,
        remaining: remaining,
        total: before,
      );
      return state.finish(
        scrollOffset: offset,
        remaining: remaining,
        total: after ?? before,
      );
    }

    test('minRatio: rows measured far taller', () {
      final state = MzExtentEasingState();
      frame(state, offset: 1000, remaining: 100, before: 10000);
      frame(state, offset: 1000, remaining: 100, before: 10000, after: 100000);
      expect(state.ratio, MzExtentEasingState.minRatio);
    });

    test('maxRatio: rows measured far shorter', () {
      final state = MzExtentEasingState();
      frame(state, offset: 1000, remaining: 10, before: 10000);
      frame(state, offset: 1000, remaining: 10, before: 10000, after: 1500);
      expect(state.ratio, MzExtentEasingState.maxRatio);
    });

    MzExtentEasingState eased() {
      final state = MzExtentEasingState();
      frame(state, offset: 1000, remaining: 100, before: 10000);
      frame(state, offset: 1000, remaining: 100, before: 10000, after: 100000);
      return state;
    }

    test('fadePerViewport: a short scroll fades the ratio in proportion', () {
      final state = eased();
      frame(state, offset: 1001, remaining: 100, before: 100000);
      const fade = 0.9 * MzExtentEasingState.fadePerViewport * 1 / 100;
      expect(fade, lessThan(MzExtentEasingState.maxFade));
      expect(state.ratio, closeTo(MzExtentEasingState.minRatio + fade, 1e-12));
    });

    test('maxFade: a long scroll fades the ratio by at most maxFade', () {
      final state = eased();
      frame(state, offset: 11000, remaining: 100, before: 100000);
      expect(
        state.ratio,
        closeTo(
          MzExtentEasingState.minRatio + MzExtentEasingState.maxFade,
          1e-12,
        ),
      );
    });
  });

  group('thumb', () {
    testWidgets('without easing, the thumb jumps as rows are measured', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(_host(controller));
      final result = await _scroll(tester, controller, 30, 1200);
      // The estimate of the rows below moves by 10 % at a time.
      expect(result.maxJump, greaterThan(5));
      expect(result.reversed, isTrue);
    });

    testWidgets('scrolling down from the top, the thumb never jumps', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _host(controller, easing: const MzExtentEasing()),
      );
      final result = await _scroll(tester, controller, 30, 1200);
      expect(result.maxJump, lessThan(1));
      expect(result.reversed, isFalse);
      expect(result.maxContentShift, lessThan(1e-6));
    });

    testWidgets('after a far jump, scrolling either way never jumps', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _host(controller, easing: const MzExtentEasing()),
      );
      controller.jumpTo(controller.position.maxScrollExtent / 2);
      await tester.pump();
      final down = await _scroll(tester, controller, 30, 600);
      expect(down.maxJump, lessThan(1));
      expect(down.reversed, isFalse);
      expect(down.maxContentShift, lessThan(1e-6));

      controller.jumpTo(controller.position.maxScrollExtent / 2);
      await tester.pump();
      final up = await _scroll(tester, controller, -30, 600);
      expect(up.maxJump, lessThan(1));
      expect(up.reversed, isFalse);
      expect(up.maxContentShift, lessThan(1e-6));
    });

    testWidgets('far jumps leave the thumb where they put it', (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _host(controller, easing: const MzExtentEasing()),
      );
      // A scroll that leaves the reported extent off the true one.
      await _scroll(tester, controller, 30, 400);
      expect(_render(tester).debugExtentEasing!.ratio, isNot(0));
      final random = math.Random(1);
      var most = 0.0;
      // Measures the frame after `move`, then three more frames.
      Future<void> frames(void Function() move) async {
        for (var frame = 0; frame < 4; frame++) {
          final before = controller.position.copyWith();
          if (frame == 0) move();
          final expected = _thumbTop(before, controller.position.pixels);
          await tester.pump();
          final after = controller.position;
          most = math.max(
            most,
            (_thumbTop(after, after.pixels) - expected).abs(),
          );
        }
      }

      for (var jump = 0; jump < 20; jump++) {
        // Short of the very end, which lays the list out from its end.
        final target =
            random.nextDouble() * 0.95 * controller.position.maxScrollExtent;
        await frames(() => controller.jumpTo(target));
      }
      // The same through a user drag (a scrollbar thumb drag).
      final drag = controller.position.drag(DragStartDetails(), () {});
      for (var jump = 0; jump < 20; jump++) {
        final target =
            random.nextDouble() * 0.95 * controller.position.maxScrollExtent;
        final delta = target - controller.position.pixels;
        await frames(
          () => drag.update(
            DragUpdateDetails(
              globalPosition: Offset.zero,
              delta: Offset(0, -delta),
              primaryDelta: -delta,
            ),
          ),
        );
      }
      drag.end(DragEndDetails(primaryVelocity: 0));
      await tester.pump();
      expect(most, lessThan(1));
    });

    testWidgets('the thumb reaches the end of its track with the last row', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _host(controller, count: 900, easing: const MzExtentEasing()),
      );
      final result = await _scroll(tester, controller, 60, 5000);
      expect(result.maxJump, lessThan(1));
      expect(result.reversed, isFalse);
      expect(result.maxContentShift, lessThan(1e-6));
      final position = controller.position;
      expect(position.pixels, position.maxScrollExtent);
      expect(_rowRect(tester, 899).bottom, moreOrLessEquals(_viewport));
      // At the end the list reports its true extent.
      expect(
        _render(tester).geometry!.scrollExtent,
        moreOrLessEquals(position.maxScrollExtent + _viewport),
      );
    });

    testWidgets('flings into the end show no gap below the last row', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _host(controller, count: 900, easing: const MzExtentEasing()),
      );
      await _scroll(tester, controller, 30, 200);
      var lowest = double.infinity;
      for (var fling = 0; fling < 12; fling++) {
        await tester.fling(
          find.byType(CustomScrollView),
          const Offset(0, -2000),
          8000,
        );
        for (var frame = 0; frame < 300; frame++) {
          await tester.pump(const Duration(milliseconds: 16));
          if (find.text('r899').evaluate().isNotEmpty) {
            lowest = math.min(lowest, _rowRect(tester, 899).bottom);
          }
          if (!tester.binding.hasScheduledFrame) break;
        }
      }
      final position = controller.position;
      expect(position.pixels, position.maxScrollExtent);
      expect(lowest, moreOrLessEquals(_viewport));
    });

    testWidgets('rows that all declare their extent report it as before', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      Widget host(MzExtentEasing? easing) => Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          height: _viewport,
          child: CustomScrollView(
            controller: controller,
            slivers: [
              MzSliver(
                extentEasing: easing,
                delegate: testIndexed(
                  itemCount: 500,
                  idAt: (i) => 'r$i',
                  extentAt: (i) => i.isEven ? 40 : 60,
                  itemBuilder: (_, i) => Text('r$i'),
                ),
              ),
            ],
          ),
        ),
      );
      await tester.pumpWidget(host(const MzExtentEasing()));
      expect(controller.position.maxScrollExtent, 25000 - _viewport);
      controller.jumpTo(12000);
      await tester.pump();
      expect(controller.position.maxScrollExtent, 25000 - _viewport);
      controller.jumpTo(controller.position.maxScrollExtent);
      await tester.pump();
      expect(controller.position.pixels, 25000 - _viewport);
    });
  });

  group('jump to the end', () {
    Future<void> expectEndInFirstFrame(
      WidgetTester tester,
      ScrollController controller,
      int last,
      MzSliverCounters counters,
    ) async {
      final position = controller.position;
      expect(position.pixels, position.maxScrollExtent);
      expect(_rowRect(tester, last).bottom, moreOrLessEquals(_viewport));
      // One correction, in the same frame: no spring back, no second
      // correction frame.
      expect(counters.layouts, lessThanOrEqualTo(2));
      final pixels = position.pixels;
      await tester.pumpAndSettle();
      expect(controller.position.pixels, pixels);
      expect(_rowRect(tester, last).bottom, moreOrLessEquals(_viewport));
    }

    testWidgets('without easing, jumpTo(maxScrollExtent) lands at the end '
        'the rows measured', (tester) async {
      // The rows measured at the end are shorter than the estimate: the
      // list's end comes up, and the corrections stop the position there,
      // within its range (no blank past the end springing back). The
      // scroll extent drops at once, so the scrollbar thumb jumps, which
      // easing avoids.
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(_host(controller));
      final estimated = controller.position.maxScrollExtent;
      controller.jumpTo(estimated);
      await tester.pump();
      final position = controller.position;
      expect(position.maxScrollExtent, lessThan(estimated - 100));
      expect(position.pixels, position.maxScrollExtent);
      expect(_rowRect(tester, _count - 1).bottom, moreOrLessEquals(_viewport));
      final pixels = position.pixels;
      await tester.pumpAndSettle();
      expect(controller.position.pixels, pixels);
    });

    testWidgets('jumpTo(maxScrollExtent) shows the last row at the bottom', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _host(controller, easing: const MzExtentEasing()),
      );
      final counters = debugMzSliverCounters = MzSliverCounters();
      addTearDown(() => debugMzSliverCounters = null);
      controller.jumpTo(controller.position.maxScrollExtent);
      await tester.pump();
      await expectEndInFirstFrame(tester, controller, _count - 1, counters);
    });

    testWidgets('a thumb drag to the bottom shows the last row there', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _host(
          controller,
          easing: const MzExtentEasing(),
          // Jumps while the user drags mount placeholders.
          pacing: const MzMountPacing(progressiveJumps: true),
        ),
      );
      final counters = debugMzSliverCounters = MzSliverCounters();
      addTearDown(() => debugMzSliverCounters = null);
      final drag = controller.position.drag(DragStartDetails(), () {});
      final distance = controller.position.maxScrollExtent;
      drag.update(
        DragUpdateDetails(
          globalPosition: Offset.zero,
          delta: Offset(0, -distance),
          primaryDelta: -distance,
        ),
      );
      await tester.pump();
      final position = controller.position;
      expect(position.pixels, position.maxScrollExtent);
      expect(_rowRect(tester, _count - 1).bottom, moreOrLessEquals(_viewport));
      expect(counters.layouts, lessThanOrEqualTo(2));
      drag.end(DragEndDetails(primaryVelocity: 0));
      await tester.pumpAndSettle();
      expect(_rowRect(tester, _count - 1).bottom, moreOrLessEquals(_viewport));
    });

    testWidgets('the end after an eased scroll is the true end', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _host(controller, easing: const MzExtentEasing()),
      );
      await _scroll(tester, controller, 30, 400);
      // The scroll left the reported extent off the true one.
      expect(_render(tester).debugExtentEasing!.ratio, isNot(0));
      final counters = debugMzSliverCounters = MzSliverCounters();
      addTearDown(() => debugMzSliverCounters = null);
      controller.jumpTo(controller.position.maxScrollExtent);
      await tester.pump();
      await expectEndInFirstFrame(tester, controller, _count - 1, counters);
    });

    testWidgets('revealing the last row shows it at the bottom', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      final key = GlobalKey<MzSliverState>();
      await tester.pumpWidget(
        _host(controller, list: key, easing: const MzExtentEasing()),
      );
      unawaited(key.currentState!.revealIndex(_count - 1));
      await tester.pump();
      final position = controller.position;
      expect(position.pixels, position.maxScrollExtent);
      expect(_rowRect(tester, _count - 1).bottom, moreOrLessEquals(_viewport));
    });

    testWidgets('rows added below the end leave the rows on screen in place', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _host(controller, count: 100, easing: const MzExtentEasing()),
      );
      controller.jumpTo(controller.position.maxScrollExtent);
      await tester.pump();
      final pixels = controller.position.pixels;
      final bottom = _rowRect(tester, 99).bottom;
      await tester.pumpWidget(
        _host(controller, count: 140, easing: const MzExtentEasing()),
      );
      expect(controller.position.pixels, pixels);
      expect(_rowRect(tester, 99).bottom, bottom);
    });

    test('MzExtentEasing value equality, hashCode, and mid-frame trailing', () {
      // Non-const invocation exercises constructor + hashCode directly.
      // ignore: prefer_const_constructors
      final a = MzExtentEasing();
      // ignore: prefer_const_constructors, a new instance on purpose
      final b = MzExtentEasing();
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      final state = MzExtentEasingState();
      expect(
        state.beginPass(scrollOffset: 400, remaining: 600, total: 1000),
        isTrue,
      );
      // A second pass in the same frame where a trailing sliver appears
      // disables end pinning.
      expect(
        state.beginPass(
          scrollOffset: 400,
          remaining: 600,
          total: 1000,
          hasTrailing: true,
        ),
        isFalse,
      );
      expect(state.pinnedToReported, isFalse);
    });
  });
}
