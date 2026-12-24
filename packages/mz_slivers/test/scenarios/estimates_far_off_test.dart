// Rows whose first screen says nothing about the rest: a jump lands on a view
// full of rows in one frame, with one scroll correction.
@TestOn('vm')
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';

import '../support/test_host.dart';

RenderMzSliver _renderOf(WidgetTester t) =>
    t.renderObject<RenderMzSliver>(find.byType(MzSliver, skipOffstage: false));

/// The rows of the view that are not there, by the list's own positions.
List<int> _missing(RenderMzSliver list) {
  final start = list.constraints.scrollOffset;
  final end = start + list.constraints.remainingPaintExtent;
  return [
    for (var i = 0; i < list.items.placedBefore; i++)
      if (list.items.offsetAt(i) < end - 0.01 &&
          list.items.offsetAt(i) + list.items.extentAt(i) > start + 0.01 &&
          list.itemChildren[i] == null)
        i,
  ];
}

void main() {
  for (final (tall, count) in [(12, 20000), (40, 2000)]) {
    testWidgets('$tall rows of 400 px before $count of 1 px', (t) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await t.pumpWidget(
        testHost(controller: controller, [
          MzSliver.builder(
            itemCount: count,
            itemBuilder: (_, i) => SizedBox(height: i < tall ? 400 : 1),
          ),
        ]),
      );
      final list = _renderOf(t);
      controller.jumpTo(controller.position.maxScrollExtent / 2);
      await t.pump();
      expect(t.takeException(), isNull);
      expect(_missing(list), isEmpty);
      expect(list.debugMostCorrections, 1);
    });
  }
}
