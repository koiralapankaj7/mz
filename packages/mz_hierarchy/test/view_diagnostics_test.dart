import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_hierarchy/mz_hierarchy.dart';

import 'support/org_chart.dart';

List<String> _described(Widget widget) {
  final properties = DiagnosticPropertiesBuilder();
  widget.debugFillProperties(properties);
  return [
    for (final p in properties.properties)
      if (!p.isFiltered(DiagnosticLevel.info)) p.toString(),
  ];
}

void main() {
  test('a chart tells the inspector what it shows', () {
    expect(
      _described(
        MzHierarchyView<Person>(
          items: org(3),
          keyOf: (p) => p.id,
          parentKeyOf: (p) => p.boss,
          nodeBuilder: personCard,
        ),
      ),
      ['itemCount: 4', 'orientation: topDown'],
    );
  });

  test('and what is set apart from the defaults', () {
    expect(
      _described(
        MzHierarchyView<Person>.indexed(
          itemCount: 1,
          itemAt: (_) => const Person('root'),
          keyOf: (p) => p.id,
          parentKeyOf: (p) => p.boss,
          nodeBuilder: personCard,
          orientation: MzHierarchyOrientation.leftRight,
          nodeSize: const Size(100, 50),
          maxScale: 4,
          zoomEnabled: false,
          expandedKeys: const {'root'},
          selectedKeys: const {'root'},
          focusedKey: 'root',
          dataVersion: 7,
        ),
      ),
      [
        'itemCount: 1',
        'orientation: leftRight',
        'nodeSize: Size(100.0, 50.0)',
        'maxScale: 4.0',
        'cannot zoom',
        'expandedKeys: root',
        'selectedKeys: root',
        'focusedKey: "root"',
        'dataVersion: 7',
      ],
    );
  });
}
