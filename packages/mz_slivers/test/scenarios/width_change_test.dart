// A new cross-axis extent makes the measured extents of items that are not
// mounted stale: they take the estimate again, and the first row on screen
// stays where it is.

import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';

import '../support/test_host.dart';

/// The first items are far taller at a narrow width, as wrapped text is.
double _heightAt(int i, double width) =>
    (i < 40 ? 24000 : 14000 + i % 7 * 1000) / width;

void main() {
  for (final (name, declared, dataVersion) in [
    ('measured rows', false, 0),
    ('measured rows rebuilt without a data version', false, null),
    ('declared rows', true, 0),
  ]) {
    testWidgets('$name: the first row on screen stays at a new width', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      Widget host(double width) => testHost(
        [
          MzSliver.builder(
            itemCount: 500,
            dataVersion: dataVersion,
            itemExtentBuilder: declared ? (i) => 30.0 + i % 9 : null,
            itemBuilder: (_, i) => SizedBox(
              key: ValueKey(i),
              height: _heightAt(i, width),
              child: Text('$i'),
            ),
          ),
        ],
        controller: controller,
        width: width,
        height: 600,
      );
      ({String row, double top}) first() {
        final rows = [
          for (final element in find.byType(Text).evaluate())
            if (tester.getRect(find.byWidget(element.widget)) case final rect
                when rect.bottom > 0)
              (row: (element.widget as Text).data!, top: rect.top),
        ]..sort((a, b) => a.top.compareTo(b.top));
        return rows.first;
      }

      await tester.pumpWidget(host(400));
      for (var k = 0; k < 40; k++) {
        controller.jumpTo(controller.offset + 200);
        await tester.pump();
      }
      final before = first();
      final render = tester.renderObject<RenderMzSliver>(find.byType(MzSliver));
      final mounted = render.itemChildren.keys.toSet();
      await tester.pumpWidget(host(300));
      expect(first(), before);
      await tester.pumpAndSettle();
      expect(first(), before);

      expect(
        mounted.union(render.itemChildren.keys.toSet()),
        containsAll(render.items.measuredItems()),
        reason: 'only the rows mounted since then',
      );
    });
  }

  testWidgets('a masonry keeps no measurement of another column width', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    Widget host(int columns) => testHost(
      [
        MzSliver.builder(
          itemCount: 500,
          dataVersion: 0,
          layout: MzMasonryLayout.count(crossAxisCount: columns),
          itemBuilder: (_, i) =>
              SizedBox(height: 40 + math.pow(i % 7, 2) * 3, child: Text('$i')),
        ),
      ],
      controller: controller,
      width: 400,
      height: 600,
    );
    await tester.pumpWidget(host(4));
    controller.jumpTo(3000);
    await tester.pump();
    final render = tester.renderObject<RenderMzSliver>(find.byType(MzSliver));
    final measured = render.items.measuredItemCount;
    await tester.pumpWidget(host(2));
    expect(render.items.measuredItemCount, lessThan(measured));
  });
}
