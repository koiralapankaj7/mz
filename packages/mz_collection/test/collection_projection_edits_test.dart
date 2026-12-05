import 'dart:math' as math;

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

typedef _Row = ({String id, int a, int b});

List<_Row> _rows(int count) => [
  for (var i = 0; i < count; i++) (id: '$i', a: i % 5, b: (i ~/ 5) % 3),
];

({
  CollectionController<_Row> controller,
  GroupManager<_Row> groups,
  FilterManager<_Row> filters,
})
_setup(List<_Row> rows) {
  final groups = GroupManager<_Row>(
    options: [
      GroupOption<_Row, int>(id: 'a', valueBuilder: (r) => r.a),
      GroupOption<_Row, int>(id: 'b', valueBuilder: (r) => r.b, order: 1),
    ],
  );
  final filters = FilterManager<_Row>(
    filters: [
      Filter<_Row, int>(id: 'odd', test: (r, v) => int.parse(r.id).isOdd),
    ],
  );
  final controller = CollectionController<_Row>(
    keyOf: (r) => r.id,
    group: groups,
    filter: filters,
  )..addAll(rows);
  return (controller: controller, groups: groups, filters: filters);
}

/// Every position of [actual] matches a projection rebuilt from scratch.
void _expectMatchesRebuild(CollectionProjection<_Row> actual) {
  final fresh = CollectionProjection<_Row>(controller: actual.controller);
  addTearDown(fresh.dispose);
  expect(actual.totalSlots, fresh.totalSlots);
  for (var i = 0; i < fresh.totalSlots; i++) {
    expect(actual.isHeader(i), fresh.isHeader(i), reason: 'header at $i');
    expect(
      identical(actual.getItem(i), fresh.getItem(i)),
      isTrue,
      reason: 'item at $i',
    );
    expect(actual.depthAt(i), fresh.depthAt(i), reason: 'depth at $i');
    expect(actual.headerAt(i)?.groupId, fresh.headerAt(i)?.groupId);
  }
  final item = fresh.getItem(fresh.totalSlots - 1);
  if (item != null) {
    expect(actual.indexOfKey(item.id), fresh.indexOfKey(item.id));
  }
}

void main() {
  test('a read of the version after the controller is disposed sees the '
      'released rows', () {
    final (:controller, groups: _, filters: _) = _setup(_rows(10));
    final projection = CollectionProjection<_Row>(controller: controller);
    addTearDown(projection.dispose);
    final before = projection.version;
    expect(projection.totalSlots, greaterThan(0));
    controller.dispose();
    // The version moves on its own read, before any count is read.
    expect(projection.version, greaterThan(before));
    expect(projection.changesSince(before), isNotNull);
    expect(projection.totalSlots, 0);
  });

  test('a disposed projection reads no rows, and its version says so', () {
    final (:controller, groups: _, filters: _) = _setup(_rows(10));
    addTearDown(controller.dispose);
    final projection = CollectionProjection<_Row>(controller: controller);
    final before = projection.version;
    expect(projection.totalSlots, greaterThan(0));
    projection.dispose();
    expect(projection.version, greaterThan(before));
    expect(projection.totalSlots, 0);
  });

  test('rebuild reports a reset', () {
    final s = _setup(_rows(60));
    final projection = CollectionProjection<_Row>(controller: s.controller);
    addTearDown(projection.dispose);
    expect(projection.changes, [const ProjectionReset()]);
  });

  test('collapse and expand splice one section and report the edit', () {
    final s = _setup(_rows(60));
    final projection = CollectionProjection<_Row>(controller: s.controller);
    addTearDown(projection.dispose);
    final total = projection.totalSlots;
    final header = projection.headerAt(0)!;
    // The first outer group's subtree runs up to the next depth-0 header.
    var end = 1;
    while (end < total && projection.depthAt(end) > 0) {
      end++;
    }
    final hidden = end - 1;

    projection.collapse(header.groupId);
    expect(projection.changes, [ProjectionRemove(1, hidden)]);
    expect(projection.totalSlots, total - hidden);
    _expectMatchesRebuild(projection);

    projection.expand(header.groupId);
    expect(projection.changes, [ProjectionInsert(1, hidden)]);
    expect(projection.totalSlots, total);
    _expectMatchesRebuild(projection);
  });

  test('random collapse/expand sequences match a rebuild', () {
    for (final filtered in [false, true]) {
      final s = _setup(_rows(90));
      if (filtered) s.filters['odd']!.add(1);
      final projection = CollectionProjection<_Row>(controller: s.controller);
      addTearDown(projection.dispose);
      final ids = <String>[
        for (final outer in s.controller.root.children) ...[
          outer.id,
          for (final inner in outer.children) inner.id,
        ],
      ];
      final random = math.Random(filtered ? 2 : 1);
      for (var step = 0; step < 40; step++) {
        final id = ids[random.nextInt(ids.length)];
        final before = projection.totalSlots;
        projection.toggleCollapse(id);
        var length = before;
        for (final change in projection.changes) {
          switch (change) {
            case ProjectionInsert(:final count):
              length += count;
            case ProjectionRemove(:final count):
              length -= count;
            case ProjectionReset():
              fail('toggle must not reset');
            case ProjectionUpdate():
              fail('toggle must not update rows');
          }
        }
        expect(length, projection.totalSlots, reason: 'step $step');
        _expectMatchesRebuild(projection);
      }
    }
  });

  test('toggling a section hidden by a collapsed parent changes nothing', () {
    final s = _setup(_rows(60));
    final projection = CollectionProjection<_Row>(controller: s.controller);
    addTearDown(projection.dispose);
    final outer = s.controller.root.children.first;
    final inner = outer.children.first;
    projection.collapse(outer.id);
    final total = projection.totalSlots;
    var notified = 0;
    projection.addChangeListener(() => notified++);
    projection.collapse(inner.id);
    expect(projection.totalSlots, total);
    expect(projection.changes, isEmpty);
    expect(notified, 1);
    projection.expand(outer.id);
    _expectMatchesRebuild(projection);
  });

  test('sections and slot ids follow the visible group chain', () {
    final s = _setup(_rows(30));
    final projection = CollectionProjection<_Row>(controller: s.controller);
    addTearDown(projection.dispose);
    final outer = projection.headerAt(0)!.groupId;
    final inner = projection.headerAt(1)!.groupId;
    expect(projection.sectionAt(0), isNull);
    expect(projection.sectionAt(1), outer);
    expect(projection.sectionAt(2), inner);
    expect(projection.slotIdAt(0), '\u0000$outer');
    final item = projection.getItem(2)!;
    expect(projection.slotIdAt(2), item.id);
    final ids = {
      for (var i = 0; i < projection.totalSlots; i++) projection.slotIdAt(i),
    };
    expect(ids.length, projection.totalSlots);
  });

  test('slotIds lists every slotIdAt, also with multi-value sections', () {
    final groups = GroupManager<_Row>(
      options: [
        GroupOption<_Row, int>.multi(
          id: 'm',
          valuesBuilder: (r) => [r.a, r.b],
        ),
      ],
    );
    final controller = CollectionController<_Row>(
      keyOf: (r) => r.id,
      group: groups,
    )..addAll(_rows(20));
    final projection = CollectionProjection<_Row>(
      controller: controller,
      loadMore: true,
    );
    addTearDown(() {
      projection.dispose();
      controller.dispose();
      groups.close();
    });
    final expected = [
      for (var i = 0; i < projection.totalSlots; i++) projection.slotIdAt(i),
    ];
    expect(projection.slotIds(), expected);
    final seen = <String>{};
    expect([
      for (final id in expected)
        if (!seen.add(id)) id,
    ], isEmpty);
    expect(expected.where((id) => id.contains('\u0000')), isNotEmpty);
  });

  test('indexOfSlotId inverts slotIdAt, also with multi-value sections', () {
    void expectInverse(CollectionProjection<_Row> projection) {
      for (var i = 0; i < projection.totalSlots; i++) {
        expect(projection.indexOfSlotId(projection.slotIdAt(i)), i);
      }
      expect(projection.indexOfSlotId('\u0000no such section'), -1);
      expect(projection.indexOfSlotId('no such key'), -1);
    }

    final s = _setup(_rows(30));
    final grouped = CollectionProjection<_Row>(
      controller: s.controller,
      loadMore: true,
    );
    addTearDown(grouped.dispose);
    expectInverse(grouped);
    final outer = grouped.headerAt(0)!.groupId;
    final hidden = grouped.slotIdAt(2);
    grouped.collapse(outer);
    expectInverse(grouped);
    expect(grouped.indexOfSlotId(hidden), -1);

    final groups = GroupManager<_Row>(
      options: [
        GroupOption<_Row, int>.multi(
          id: 'm',
          valuesBuilder: (r) => [r.a, r.b],
        ),
      ],
    );
    final controller = CollectionController<_Row>(
      keyOf: (r) => r.id,
      group: groups,
    )..addAll(_rows(20));
    final multi = CollectionProjection<_Row>(
      controller: controller,
      loadMore: true,
    );
    addTearDown(() {
      multi.dispose();
      controller.dispose();
      groups.close();
    });
    expectInverse(multi);
  });
}
