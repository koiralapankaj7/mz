// CollectionProjection.sectionHeaderIndexAt: the header position of the
// section around a position, the inverse a table needs to pin group rows
// and find a row's group without reading back to its header.
import 'dart:math' as math;

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

typedef _R = ({String id, String a, String b});

void main() {
  late CollectionController<_R> controller;
  late CollectionProjection<_R> projection;
  late GroupManager<_R> group;

  setUp(() {
    group = GroupManager<_R>(
      options: [
        GroupOption<_R, String>(id: 'a', valueBuilder: (r) => r.a),
        GroupOption<_R, String>(id: 'b', valueBuilder: (r) => r.b, order: 1),
      ],
    );
    controller = CollectionController<_R>(keyOf: (r) => r.id, group: group)
      ..addAll([
        for (var i = 0; i < 12; i++) (id: '$i', a: 'a${i % 2}', b: 'b${i % 3}'),
      ]);
    projection = CollectionProjection<_R>(controller: controller);
    addTearDown(() {
      projection.dispose();
      controller.dispose();
      group.close();
    });
  });

  /// The header of the section around [index], by reading back to it.
  int walkBack(int index) {
    final depth = projection.depthAt(index);
    // A header's section and an item's both head one level out.
    final want = depth - 1;
    if (want < 0) return -1;
    for (var i = index - 1; i >= 0; i--) {
      if (projection.isHeader(i) && projection.depthAt(i) == want) return i;
    }
    return -1;
  }

  void expectOracle() {
    for (var i = 0; i < projection.totalSlots; i++) {
      expect(
        projection.sectionHeaderIndexAt(i),
        walkBack(i),
        reason: 'position $i of ${projection.slotIds()}',
      );
    }
  }

  test('items name their innermost header, headers their parent', () {
    // a0 / b0 / items..., the first header is a top-level section.
    expect(projection.isHeader(0), isTrue);
    expect(projection.sectionHeaderIndexAt(0), -1);
    expect(projection.isHeader(1), isTrue);
    expect(projection.sectionHeaderIndexAt(1), 0);
    expect(projection.isHeader(2), isFalse);
    expect(projection.sectionHeaderIndexAt(2), 1);
    expect(projection.sectionHeaderIndexAt(-1), -1);
    expect(projection.sectionHeaderIndexAt(projection.totalSlots), -1);
    expectOracle();
  });

  test('follows collapse, expand, inserts, removes and rebuilds', () {
    final random = math.Random(3);
    var next = 100;
    for (var step = 0; step < 60; step++) {
      switch (random.nextInt(4)) {
        case 0:
          final headers = [
            for (var i = 0; i < projection.totalSlots; i++)
              ?projection.headerIdAt(i),
          ];
          projection.toggleCollapse(headers[random.nextInt(headers.length)]);
        case 1:
          final i = next++;
          controller.add((id: '$i', a: 'a${i % 3}', b: 'b${i % 2}'));
        case 2:
          final keys = [for (final r in controller.items) r.id];
          if (keys.length > 2) {
            controller.remove(keys[random.nextInt(keys.length)]);
          }
        case _:
          final key = controller.items.first.id;
          controller.update(key, (r) => (id: r.id, a: r.b, b: r.a));
      }
      expectOracle();
    }
  });

  test('no sections: -1 everywhere (flat list and item tree)', () {
    group.clear();
    expect(projection.isGrouped, isFalse);
    for (var i = 0; i < projection.totalSlots; i++) {
      expect(projection.sectionHeaderIndexAt(i), -1);
    }
    final tree = CollectionController<_R>(
      keyOf: (r) => r.id,
      parentKeyOf: (r) => r.a.isEmpty ? null : r.a,
      initiallyExpanded: true,
    )..addAll([(id: 'p', a: '', b: ''), (id: 'c', a: 'p', b: '')]);
    final rows = CollectionProjection<_R>(controller: tree);
    addTearDown(() {
      rows.dispose();
      tree.dispose();
    });
    expect(rows.totalSlots, 2);
    expect(rows.sectionHeaderIndexAt(0), -1);
    expect(rows.sectionHeaderIndexAt(1), -1);
  });
}
