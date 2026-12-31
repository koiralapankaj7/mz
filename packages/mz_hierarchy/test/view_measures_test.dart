import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_hierarchy/mz_hierarchy.dart';

import 'support/org_chart.dart';

void main() {
  Widget ofItems({Size nodeSize = const Size(9, 9), double cacheExtent = 0}) =>
      MzHierarchyView<Person>(
        items: org(1),
        keyOf: (p) => p.id,
        parentKeyOf: (p) => p.boss,
        nodeBuilder: personCard,
        nodeSize: nodeSize,
        cacheExtent: cacheExtent,
      );
  Widget indexed({Size nodeSize = const Size(9, 9), double cacheExtent = 0}) =>
      MzHierarchyView<Person>.indexed(
        itemCount: 1,
        itemAt: (_) => const Person('root'),
        keyOf: (p) => p.id,
        parentKeyOf: (p) => p.boss,
        nodeBuilder: personCard,
        nodeSize: nodeSize,
        cacheExtent: cacheExtent,
      );

  for (final (name, make) in [('items', ofItems), ('indexed', indexed)]) {
    test('a chart of $name takes measures that it can lay out', () {
      expect(make, returnsNormally);
      for (final size in const [
        Size(double.infinity, 9),
        Size(9, double.infinity),
        Size(double.nan, 9),
        Size(0, 9),
        Size(9, -1),
      ]) {
        expect(
          () => make(nodeSize: size),
          throwsAssertionError,
          reason: '$size',
        );
      }
      for (final extent in const [double.infinity, double.nan, -1.0]) {
        expect(
          () => make(cacheExtent: extent),
          throwsAssertionError,
          reason: '$extent',
        );
      }
    });
  }
}
