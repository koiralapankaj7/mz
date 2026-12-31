import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

typedef _R = ({String id, int a, int amount});

void main() {
  CollectionController<_R> make({bool grouped = false, bool sorted = false}) {
    final controller = CollectionController<_R>(
      keyOf: (r) => r.id,
      group: GroupManager<_R>(
        options: [
          if (grouped) GroupOption<_R, int>(id: 'a', valueBuilder: (r) => r.a),
        ],
      ),
      sort: SortManager<_R>(
        options: [
          if (sorted)
            ValueSortOption<_R, int>(
              id: 'amount',
              sortIdentifier: (r) => r.amount,
            ),
        ],
      ),
    );
    controller.addAll([
      for (var i = 0; i < 20; i++) (id: '$i', a: i % 2, amount: i * 10),
    ]);
    addTearDown(controller.dispose);
    return controller;
  }

  test('an update that keeps its place reports CollectionItemUpdated', () {
    final controller = make(grouped: true, sorted: true);
    final projection = CollectionProjection<_R>(controller: controller);
    addTearDown(projection.dispose);
    final position = projection.indexOfKey('5');
    List<CollectionChange>? seen;
    List<ProjectionChange>? edits;
    controller.addChangeListener(() => seen = controller.changes);
    projection.addChangeListener(() => edits = projection.changes);

    controller.update('5', (r) => (id: r.id, a: r.a, amount: r.amount + 1));

    expect(seen, hasLength(1));
    final change = seen!.single as CollectionItemUpdated;
    expect(change.nodeId, isNot('root'));
    expect(change.index, 2);
    expect(edits, [ProjectionUpdate(position, 1)]);
    expect(projection.indexOfKey('5'), position);
    expect(projection.getItem(position)!.amount, 51);
  });

  test('an update that moves reports a removal and an insertion', () {
    final controller = make(sorted: true);
    List<CollectionChange>? seen;
    controller.addChangeListener(() => seen = controller.changes);

    controller.update('5', (r) => (id: r.id, a: r.a, amount: 999));

    expect(seen!.whereType<CollectionItemRemoved>(), hasLength(1));
    expect(seen!.whereType<CollectionItemInserted>(), hasLength(1));
    expect(controller.items.last.id, '5');
  });

  test('upsertAll with in-place updates reports one change per item', () {
    final controller = make(grouped: true);
    List<CollectionChange>? seen;
    controller.addChangeListener(() => seen = controller.changes);

    controller.upsertAll([
      (id: '3', a: 1, amount: -1),
      (id: '4', a: 0, amount: -1),
    ]);

    expect(seen, everyElement(isA<CollectionItemUpdated>()));
    expect(seen, hasLength(2));
    expect(controller['3']!.amount, -1);
  });

  test('an append into existing sections reports insertions', () {
    final controller = make(grouped: true, sorted: true);
    final projection = CollectionProjection<_R>(controller: controller);
    addTearDown(projection.dispose);
    List<CollectionChange>? seen;
    List<ProjectionChange>? edits;
    controller.addChangeListener(() => seen = controller.changes);
    projection.addChangeListener(() => edits = projection.changes);

    controller.addAll([
      (id: 'x', a: 1, amount: 15),
      (id: 'y', a: 0, amount: 999),
    ]);

    // In display order: section 0 before section 1.
    expect(seen, [
      isA<CollectionItemInserted>()
          .having((c) => c.nodeId, 'nodeId', 'a:0')
          .having((c) => c.index, 'index', 10),
      isA<CollectionItemInserted>()
          .having((c) => c.nodeId, 'nodeId', 'a:1')
          .having((c) => c.index, 'index', 1),
    ]);
    expect(edits, everyElement(isA<ProjectionInsert>()));
    final fresh = CollectionProjection<_R>(controller: controller);
    addTearDown(fresh.dispose);
    expect(
      [for (var i = 0; i < projection.totalSlots; i++) projection.slotIdAt(i)],
      [for (var i = 0; i < fresh.totalSlots; i++) fresh.slotIdAt(i)],
    );
  });

  test('an append that creates a section, or adds many, rebuilds', () {
    final controller = make(grouped: true);
    List<CollectionChange>? seen;
    controller.addChangeListener(() => seen = controller.changes);

    controller.add((id: 'x', a: 7, amount: 0));
    expect(seen, [isA<CollectionRebuilt>()]);

    controller.upsertAll([
      for (var i = 0; i < 17; i++) (id: 'n$i', a: i % 2, amount: i),
    ]);
    expect(seen, [isA<CollectionRebuilt>()]);
  });

  test('a prepend into existing sections reports insertions', () {
    final controller = make(sorted: true);
    List<CollectionChange>? seen;
    controller.addChangeListener(() => seen = controller.changes);

    controller.prependAll([(id: 'p', a: 0, amount: 5)]);

    expect(seen, [
      isA<CollectionItemInserted>().having((c) => c.index, 'index', 1),
    ]);
    expect(controller.items.elementAt(1).id, 'p');
  });

  test('an item mutated in place (identical) is still found', () {
    final controller = make(sorted: true);
    final projection = CollectionProjection<_R>(controller: controller);
    addTearDown(projection.dispose);
    List<CollectionChange>? seen;
    controller.addChangeListener(() => seen = controller.changes);

    controller.update('7', (r) => r);

    expect(seen, [isA<CollectionItemUpdated>()]);
    expect(projection.indexOfKey('7'), 7);
  });

  test('an item changed in place moves to its sorted place on update', () {
    final items = [
      for (final s in [30, 10, 20, 40]) _Box(s),
    ];
    final controller = CollectionController<_Box>(
      keyOf: (b) => '${items.indexOf(b)}',
      sort: SortManager<_Box>(
        options: [
          ValueSortOption<_Box, int>(id: 's', sortIdentifier: (b) => b.s),
        ],
      ),
    )..addAll(items);
    addTearDown(controller.dispose);
    expect(controller.items.map((b) => b.s), [10, 20, 30, 40]);

    items.first.s = 1;
    controller.update('0', (b) => b);
    expect(controller.items.map((b) => b.s), [1, 10, 20, 40]);

    items.last.s = 15;
    controller.update('3', (b) => b);
    expect(controller.items.map((b) => b.s), [1, 10, 15, 20]);
  });

  test('the object held already is unchanged for upsertAll and applyDiff', () {
    final held = _Box(1);
    final controller = CollectionController<_Box>(keyOf: (b) => '${b.s}')
      ..addAll([held, _Box(2)]);
    addTearDown(controller.dispose);
    final seen = <List<CollectionChange>>[];
    controller.addChangeListener(() => seen.add(controller.changes));

    controller
      ..upsertAll([held])
      ..applyDiff(upserts: [held]);
    expect(seen, isEmpty);

    expect(controller.upsertAll([held, _Box(3)]), 1);
    expect(seen.single.whereType<CollectionItemUpdated>(), isEmpty);
    controller.update('1', (b) => b);
    expect(seen.last.single, isA<CollectionItemUpdated>());
  });
}

class _Box {
  _Box(this.s);
  int s;
}
