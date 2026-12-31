// The rows on screen stay where they are as the rows around them measure: rows
// that measure move the ones below them, a new average moves the estimate of
// every row not measured yet, and a header that becomes the pinned one is
// measured last. All of it in one layout, which moves the scroll offset by
// what it moved the rows on screen.
@TestOn('vm')
library;

import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';

import '../support/fuzz_seeds.dart';
import '../support/test_host.dart';

void main() {
  testWidgets('a pinned header back in its place leaves the rows in theirs', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      testHost(controller: controller, [
        MzSliver.builder(
          itemCount: 90,
          itemKindBuilder: (i) =>
              i % 30 == 0 ? const .header(level: 0) : MzSliverItemKind.item,
          // The first row of a section is a high one.
          itemBuilder: (_, i) =>
              SizedBox(key: ValueKey(i), height: i % 30 == 1 ? 200 : 40),
        ),
      ]),
    );
    final list = tester.renderObject<RenderMzSliver>(find.byType(MzSliver));
    double top(int i) => tester.getTopLeft(find.byKey(ValueKey(i))).dy;

    // The rows under the header are above the cache area, and not measured.
    controller.jumpTo(list.items.offsetAt(30) + 400);
    await tester.pump();
    expect(top(30), 0);
    expect(list.items.estimatedAt(31), isTrue);

    final row = top(41);
    controller.jumpTo(controller.offset - 380);
    await tester.pump();
    expect(list.items.estimatedAt(31), isFalse);
    expect(top(41), moreOrLessEquals(row + 380));
  });

  testWidgets('a scroll moves the rows on screen by what was scrolled', (
    tester,
  ) async {
    for (final seed in fuzzSeeds(30)) {
      final random = math.Random(seed);
      final run = _Run(tester, random);
      await run.show();
      for (var step = 0; step < 30; step++) {
        if (random.nextInt(6) == 0) {
          run.controller.jumpTo(
            random.nextDouble() * run.controller.position.maxScrollExtent,
          );
          await tester.pump();
          continue;
        }
        final before = run.tops();
        // Past the cache area of 250 too.
        final by = random.nextInt(760) - 380.0;
        final offset = run.controller.offset;
        if (offset + by < 0 ||
            offset + by > run.controller.position.maxScrollExtent) {
          continue;
        }
        run.controller.jumpTo(offset + by);
        await tester.pump();
        run.check(before, by, 'seed $seed, step $step, $offset by $by');
      }
      await tester.pumpWidget(const SizedBox());
      run.controller.dispose();
    }
  });

  testWidgets('another spacing and other heights at once hold the first row', (
    tester,
  ) async {
    for (final seed in fuzzSeeds(20)) {
      final random = math.Random(seed);
      final run = _Run(tester, random);
      await run.show();
      for (var step = 0; step < 12; step++) {
        run.controller.jumpTo(
          random.nextDouble() * run.controller.position.maxScrollExtent,
        );
        await tester.pump();
        await tester.pump();
        final before = run.tops();
        run
          ..gap = random.nextInt(4) * 16.0
          ..grown = {
            // Those in the cache area above the view too, but no header: one
            // that is the first row grows down over the rows below it.
            for (
              var row = before.keys.first - 15;
              row < before.keys.last;
              row++
            )
              if (!run.headers.contains(row) && random.nextInt(3) == 0)
                row: random.nextInt(80).toDouble(),
          };
        await run.show();
        run.check(before, 0, 'seed $seed, step $step', firstOnly: true);
      }
      await tester.pumpWidget(const SizedBox());
      run.controller.dispose();
    }
  });
}

class _Run {
  _Run(this.tester, math.Random random) {
    // Regions of low and of high rows, so that the average drifts.
    while (extents.length < 3000) {
      final high = random.nextBool();
      for (var s = random.nextInt(6); s >= 0; s--) {
        headers.add(extents.length);
        extents.add(20.0 + random.nextInt(100));
        for (var i = random.nextInt(30); i >= 0; i--) {
          extents.add((high ? 90.0 : 20.0) + random.nextInt(30));
        }
      }
    }
  }

  static const _viewport = 400.0;

  final WidgetTester tester;
  final controller = ScrollController();
  final extents = <double>[];
  final headers = <int>{};
  double gap = 0;
  Map<int, double> grown = {};

  Future<void> show() {
    final gap = this.gap;
    return tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            height: _viewport,
            child: CustomScrollView(
              controller: controller,
              slivers: [
                MzSliver.builder(
                  itemCount: extents.length,
                  dataVersion: 0,
                  sectionSpacing: MzSectionSpacing.builder(
                    (_) => MzSectionSpacing(before: gap),
                  ),
                  itemKindBuilder: (i) => headers.contains(i)
                      ? const .header(level: 0)
                      : MzSliverItemKind.item,
                  itemBuilder: (_, i) => SizedBox(
                    key: ValueKey(i),
                    height: extents[i] + (grown[i] ?? 0),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The tops of the rows on screen that scroll, from the first.
  Map<int, double> tops() {
    final rows = find.byWidgetPredicate((w) => w.key is ValueKey<int>);
    final tops = <int, double>{};
    for (final element in rows.evaluate()) {
      final row = (element.widget.key! as ValueKey<int>).value;
      final box = element.renderObject! as RenderBox;
      final top = box.localToGlobal(Offset.zero).dy;
      if (!headers.contains(row) && top + box.size.height > 0) {
        if (top < _viewport) tops[row] = top;
      }
    }
    return {for (final row in tops.keys.toList()..sort()) row: tops[row]!};
  }

  /// Checks that the rows of [before] that are still on screen moved up [by].
  ///
  /// With [firstOnly] that is the first one, below which the list can have
  /// become shorter: at its end the view ends with it, and the row moves down.
  void check(
    Map<int, double> before,
    double by,
    String reason, {
    bool firstOnly = false,
  }) {
    final after = tops();
    final position = controller.position;
    final isAtEnd = firstOnly && position.pixels == position.maxScrollExtent;
    for (final row in firstOnly ? before.keys.take(1) : before.keys) {
      if (after[row] case final top?) {
        final held = before[row]! - by;
        expect(
          top,
          isAtEnd
              ? greaterThanOrEqualTo(held - 0.01)
              : moreOrLessEquals(held, epsilon: 0.01),
          reason: '$reason, row $row',
        );
      }
    }
  }
}
