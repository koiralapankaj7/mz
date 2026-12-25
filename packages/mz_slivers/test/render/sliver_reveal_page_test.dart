// MzSliverState.revealPage: pages follow one another without a gap, whatever
// the extents, between what is pinned.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_slivers/mz_slivers.dart';

import '../support/fuzz_seeds.dart';
import '../support/test_host.dart';
import '../support/test_rows.dart';

/// A list of rows of the given extents in a view of 300 by 300.
class _Pages {
  final list = GlobalKey<MzSliverState>();
  final scroll = ScrollController();

  Future<void> pump(
    WidgetTester tester,
    List<TestRow> rows, {
    Axis axis = Axis.vertical,
    bool reverse = false,
    MzSliverLayout layout = const MzListLayout(),
    MzMountPacing? pacing,
  }) async {
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      testHost(
        [
          MzSliver(
            key: list,
            delegate: testRows(rows),
            layout: layout,
            pacing: pacing,
          ),
        ],
        controller: scroll,
        axis: axis,
        reverse: reverse,
        width: 300,
        height: 300,
      ),
    );
    await tester.pumpAndSettle();
  }

  /// The items of the page after [index]; null when there is none.
  Future<List<int>?> next(WidgetTester tester, int index) =>
      _reveal(tester, index, forward: true);

  /// The items of the page before [index]; null when there is none.
  Future<List<int>?> previous(WidgetTester tester, int index) =>
      _reveal(tester, index, forward: false);

  Future<List<int>?> _reveal(
    WidgetTester tester,
    int index, {
    required bool forward,
  }) async {
    final page = list.currentState!.revealPage(index, forward: forward);
    if (page == null) return null;
    List<int>? items;
    unawaited(page.then((found) => items = found));
    await tester.pumpAndSettle();
    return items!;
  }
}

TestRow _row(int index, double extent, {Axis axis = Axis.vertical}) =>
    TestRow.item(
      id: 'r$index',
      builder: (_) => axis == Axis.vertical
          ? SizedBox(height: extent, child: const Placeholder())
          : SizedBox(width: extent, child: const Placeholder()),
    );

void main() {
  testWidgets('a page starts where the item ends', (tester) async {
    final pages = _Pages();
    await pages.pump(tester, [for (var i = 0; i < 30; i++) _row(i, 50)]);
    expect(await pages.next(tester, 0), [6, 5, 4, 3, 2, 1]);
    expect(pages.scroll.offset, 50);
    expect((await pages.next(tester, 6))!.first, 12);
    expect(pages.scroll.offset, 350);
    expect((await pages.previous(tester, 12))!.first, 6);
    expect(pages.scroll.offset, 300);
  });

  testWidgets('an item cut off is shown whole, a tall one goes on', (
    tester,
  ) async {
    final pages = _Pages();
    // 0..200, 200..400, 400..1100, 1100..1300 ...
    await pages.pump(tester, [
      for (final (i, extent) in [200, 200, 700, 200, 200, 200].indexed)
        _row(i, extent.toDouble()),
    ]);
    expect(await pages.next(tester, 0), [1, 2]);
    expect(pages.scroll.offset, 200);
    expect(await pages.next(tester, 1), [2]);
    expect(pages.scroll.offset, 400);
    expect(await pages.next(tester, 2), isEmpty);
    expect(pages.scroll.offset, 700);
    expect(await pages.next(tester, 2), [3]);
    expect(pages.scroll.offset, 1000);
  });

  testWidgets('there is no page after the last item or before the first', (
    tester,
  ) async {
    final pages = _Pages();
    await pages.pump(tester, [for (var i = 0; i < 9; i++) _row(i, 50)]);
    expect(await pages.previous(tester, 0), isNull);
    // The rest of the items shows in the last page.
    expect((await pages.next(tester, 0))!.first, 6);
    expect((await pages.next(tester, 6))!.first, 8);
    expect(await pages.next(tester, 8), isNull);
    expect(pages.scroll.offset, 150);
    expect(await pages.next(tester, 9), isNull);
    expect(await pages.next(tester, -1), isNull);
  });

  testWidgets('the items ahead in the column of the item come first', (
    tester,
  ) async {
    final pages = _Pages();
    await pages.pump(
      tester,
      [for (var i = 0; i < 60; i++) _row(i, 50)],
      layout: const MzGridLayout(
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          mainAxisExtent: 50,
        ),
      ),
    );
    // Lines of three: the page is lines 1 to 6.
    expect((await pages.next(tester, 1))!.take(3), [19, 16, 13]);
    expect(pages.scroll.offset, 50);
  });

  testWidgets('an item that is cut off comes after those that show whole', (
    tester,
  ) async {
    final pages = _Pages();
    await pages.pump(tester, [for (var i = 0; i < 30; i++) _row(i, 80)]);
    // 80..380: three whole items and a part of the next.
    expect(await pages.next(tester, 0), [3, 2, 1, 4]);
  });

  testWidgets('a jump that mounts rows over several frames arrives', (
    tester,
  ) async {
    final pages = _Pages();
    await pages.pump(
      tester,
      [for (var i = 0; i < 100; i++) _row(i, 20.0 + i % 7 * 10)],
      pacing: const MzMountPacing(
        chunkedMountBudget: 1,
        progressiveJumps: true,
      ),
    );
    var index = 0;
    while (index < 99) {
      final page = await pages.next(tester, index);
      expect(page!.first, greaterThan(index));
      index = page.first;
    }
  });

  // Rows of any height under pinned headers: what the view shows between the
  // headers covers every item on the way to the end and back.
  for (final seed in fuzzSeeds(30)) {
    testWidgets('random rows, seed $seed', (tester) async {
      final random = math.Random(seed);
      final axis = Axis.values[random.nextInt(2)];
      final extents = [
        for (var i = 0; i < 20 + random.nextInt(40); i++)
          10.0 + random.nextInt(random.nextInt(6) == 0 ? 900 : 120),
      ];
      final isHeader = [
        for (var i = 0; i < extents.length; i++)
          i == 0 || random.nextInt(6) == 0,
      ];
      const header = 25.0;
      final hasHeaders = random.nextBool();
      final starts = <double>[];
      var end = 0.0;
      for (final (i, extent) in extents.indexed) {
        starts.add(end);
        end += hasHeaders && isHeader[i] ? header : extent;
      }
      double extentOf(int i) => hasHeaders && isHeader[i] ? header : extents[i];
      final pages = _Pages();
      await pages.pump(
        tester,
        [
          for (var i = 0; i < extents.length; i++)
            if (hasHeaders && isHeader[i])
              TestRow.header(
                id: 'r$i',
                builder: (_) => SizedBox.fromSize(
                  size: axis == Axis.vertical
                      ? const Size.fromHeight(header)
                      : const Size.fromWidth(header),
                ),
              )
            else
              _row(i, extents[i], axis: axis),
        ],
        axis: axis,
        reverse: random.nextBool(),
      );
      final top = hasHeaders ? header : 0.0;
      for (final forward in [true, false]) {
        // What was seen, as spans of the list.
        final seen = <(double, double)>[];
        void look() => seen.add((
          pages.scroll.offset + top,
          pages.scroll.offset + 300,
        ));
        look();
        var index = forward ? 0 : extents.length - 1;
        for (var step = 0; ; step++) {
          expect(step, lessThan(4 * extents.length), reason: 'seed $seed');
          final before = (index, pages.scroll.offset);
          final page = await pages._reveal(tester, index, forward: forward);
          if (page == null) break;
          index =
              page.where((i) => !hasHeaders || !isHeader[i]).firstOrNull ??
              index;
          look();
          if ((index, pages.scroll.offset) == before) break;
        }
        seen.sort((a, b) => a.$1.compareTo(b.$1));
        for (var i = 0; i < extents.length; i++) {
          if (hasHeaders && isHeader[i]) continue;
          var to = starts[i];
          for (final (from, until) in seen) {
            if (from <= to + 0.01) to = math.max(to, until);
          }
          expect(
            to,
            greaterThanOrEqualTo(starts[i] + extentOf(i) - 0.01),
            reason: 'seed $seed: item $i, forward $forward',
          );
        }
      }
    });
  }
}
