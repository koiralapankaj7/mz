import 'dart:math' as math;

import 'package:mz_collection/mz_collection.dart';
import 'package:mz_collection/src/structure/group_id.dart';
import 'package:test/test.dart';

import '_fuzz/fuzz_seeds.dart';

typedef _Row = ({String id, int a, int b, int v});

/// Groups without a sort go in the order of their first-appearing items:
/// an edit that takes that item out of its group moves the group among
/// its siblings, as a rebuild orders them, without rebuilding.
void main() {
  CollectionController<_Row> make({
    required bool sorted,
    required bool nested,
    List<_Row> rows = const [],
  }) => CollectionController<_Row>(
    keyOf: (r) => r.id,
    group: GroupManager<_Row>(
      options: [
        GroupOption<_Row, int>(id: 'a', valueBuilder: (r) => r.a),
        if (nested)
          GroupOption<_Row, int>(id: 'b', valueBuilder: (r) => r.b, order: 1),
      ],
    ),
    sort: sorted
        ? SortManager<_Row>(
            options: [
              ValueSortOption<_Row, int>(id: 'v', sortIdentifier: (r) => r.v),
            ],
          )
        : null,
  )..addAll(rows);

  /// The sections (ids, in order) and the items of each, from the root.
  List<Object> shape(Node<_Row> node) => [
    if (node.hasParent) groupKeyOf(node.id) else node.id,
    [for (var i = 0; i < node.length; i++) node.at(i).id],
    for (final child in node.children) shape(child),
  ];

  test('removing or moving the first item of a group patches', () {
    final c = make(
      sorted: false,
      nested: false,
      rows: [for (var i = 0; i < 700; i++) (id: 'r$i', a: i % 7, b: 0, v: i)],
    );
    addTearDown(c.dispose);
    final kinds = <List<Type>>[];
    c.addChangeListener(
      () => kinds.add([for (final e in c.changes) e.runtimeType]),
    );
    c
      ..remove('r3') // first of a3: a3 goes after a4..a6
      ..update('r5', (r) => (id: r.id, a: 1, b: 0, v: r.v)); // first of a5
    expect(kinds, [
      [CollectionItemRemoved, CollectionSectionMoved],
      [CollectionItemRemoved, CollectionItemInserted, CollectionSectionMoved],
    ]);
    expect(
      [for (final s in c.root.children) s.id],
      [
        'a:0',
        'a:1',
        'a:2',
        'a:4',
        'a:6',
        'a:3',
        'a:5',
      ],
    );
  });

  test('a filter that answers differently by now hides no group', () {
    var least = 0;
    final c = CollectionController<_Row>(
      keyOf: (r) => r.id,
      group: GroupManager<_Row>(),
      filter: FilterManager<_Row>(
        filters: [
          Filter<_Row, int>(
            id: 'v',
            test: (r, _) => r.v >= least,
            values: const [0],
          ),
        ],
      ),
      sort: SortManager<_Row>(
        options: [
          ValueSortOption<_Row, int>(id: 'v', sortIdentifier: (r) => -r.v),
        ],
      ),
    )..addAll([for (var i = 0; i < 6; i++) (id: 'r$i', a: i ~/ 2, b: 0, v: i)]);
    addTearDown(c.dispose);
    expect(c.root, hasLength(6));
    c.declareSection([2]);
    // Nobody told the collection of it, so it has all of its items still.
    least = 2;
    c.group!.add(GroupOption<_Row, int>(id: 'a', valueBuilder: (r) => r.a));
    expect(
      [for (final s in c.root.children) (s.id, s.length)],
      [('a:2', 2), ('a:1', 2), ('a:0', 2)],
    );
  });

  test('an update of a deeper group keeps the outer group in place', () {
    final c = make(
      sorted: false,
      nested: true,
      rows: [
        for (var i = 0; i < 60; i++) (id: 'r$i', a: i % 3, b: i % 2, v: i),
      ],
    );
    addTearDown(c.dispose);
    final kinds = <List<Type>>[];
    c.addChangeListener(
      () => kinds.add([for (final e in c.changes) e.runtimeType]),
    );
    // r0 is the first item of group a0 and of a0/b0: it moves to a0/b1.
    c.update('r0', (r) => (id: r.id, a: 0, b: 1, v: r.v));
    expect(kinds.single, isNot(contains(CollectionRebuilt)));
    final fresh = make(sorted: false, nested: true, rows: c.sourceItems);
    addTearDown(fresh.dispose);
    expect(shape(c.root), shape(fresh.root));
  });

  for (final (name, sorted, nested) in [
    ('flat', false, false),
    ('nested', false, true),
    ('sorted', true, false),
    ('nested sorted', true, true),
  ]) {
    test('random edits match a rebuild: $name', () {
      final random = math.Random(name.length);
      var next = 0;
      _Row row() => (
        id: '${next++}',
        a: random.nextInt(6),
        b: random.nextInt(3),
        v: random.nextInt(50),
      );
      final c = make(
        sorted: sorted,
        nested: nested,
        rows: [for (var i = 0; i < 80; i++) row()],
      );
      final projection = CollectionProjection<_Row>(controller: c);
      addTearDown(() {
        projection.dispose();
        c.dispose();
      });
      projection.totalSlots;
      var rebuilt = 0;
      c.addChangeListener(() {
        if (c.changes.any((e) => e is CollectionRebuilt)) rebuilt++;
      });
      for (var step = 0; step < 400; step++) {
        final keys = [for (final r in c.sourceItems) r.id];
        final key = keys[random.nextInt(keys.length)];
        switch (random.nextInt(sorted ? 4 : 5)) {
          case 4:
            // Placed before an item of its section: it may come first.
            final added = row();
            final node = c.root.findNode(c.sectionIdOf(key)!)!;
            final at = random.nextInt(node.length + 1);
            if (node.at(0).a == added.a &&
                (!nested || node.at(0).b == added.b)) {
              c.insertInSection(node.id, at, added);
            } else {
              c.add(added);
            }
          case 0:
            c.remove(key);
          case 1:
            c.add(row());
          case 2 || 3:
            c.update(
              key,
              (r) => random.nextBool()
                  ? (id: r.id, a: r.a, b: random.nextInt(3), v: r.v)
                  : (id: r.id, a: random.nextInt(6), b: r.b, v: r.v),
            );
        }
        final fresh = make(sorted: sorted, nested: nested, rows: c.sourceItems);
        expect(shape(c.root), shape(fresh.root), reason: 'step $step');
        final again = CollectionProjection<_Row>(controller: c);
        expect(projection.totalSlots, again.totalSlots, reason: 'step $step');
        for (var i = 0; i < again.totalSlots; i++) {
          expect(
            projection.slotIdAt(i),
            again.slotIdAt(i),
            reason: 'step $step slot $i',
          );
        }
        again.dispose();
        fresh.dispose();
      }
      // Only edits that add or drop a section rebuild.
      expect(rebuilt, lessThan(60));
    });
  }

  // Under a sort each group's first rank is kept as items come and go:
  // sort-only updates, queued flushes, moves of the source order, pages
  // and removals of a group's first item all keep the order a rebuild
  // gives.
  for (final nested in [false, true]) {
    test('sorted edits of every kind match a rebuild (nested: $nested)', () {
      final random = math.Random(nested ? 7 : 3);
      var next = 0;
      _Row row() => (
        id: '${next++}',
        a: random.nextInt(5),
        b: random.nextInt(3),
        v: random.nextInt(40),
      );
      final c = make(
        sorted: true,
        nested: nested,
        rows: [for (var i = 0; i < 120; i++) row()],
      );
      addTearDown(c.dispose);
      var rebuilt = 0;
      c.addChangeListener(() {
        if (c.changes.any((e) => e is CollectionRebuilt)) rebuilt++;
      });
      _Row edit(_Row r) => switch (random.nextInt(4)) {
        0 => (id: r.id, a: random.nextInt(5), b: r.b, v: r.v),
        1 => (id: r.id, a: r.a, b: random.nextInt(3), v: random.nextInt(40)),
        _ => (id: r.id, a: r.a, b: r.b, v: random.nextInt(40)),
      };
      for (var step = 0; step < 400; step++) {
        final keys = [for (final r in c.sourceItems) r.id];
        final key = keys[random.nextInt(keys.length)];
        switch (random.nextInt(7)) {
          case 0:
            c.remove(key);
          case 1:
            c.add(row());
          case 2:
            c.move(
              random.nextInt(keys.length),
              random.nextInt(keys.length),
            );
          case 3:
            c
              ..queueUpdates([
                for (var i = 0; i < 6; i++)
                  edit(c[keys[random.nextInt(keys.length)]]!),
              ])
              ..flushUpdates();
          case 4:
            // The first-appearing item of a group leaves it.
            final first = c.sourceItems.first;
            c.update(
              first.id,
              (r) => (id: r.id, a: (r.a + 1) % 5, b: r.b, v: r.v),
            );
          case 5:
            c.addAll([for (var i = 0; i < 3; i++) row()]);
          default:
            c.update(key, edit);
        }
        final fresh = make(sorted: true, nested: nested, rows: c.sourceItems);
        expect(shape(c.root), shape(fresh.root), reason: 'step $step');
        fresh.dispose();
      }
      expect(rebuilt, lessThan(200), reason: 'most edits patch');
    });
  }

  test('a group goes by the items its inner groups hold now', () {
    final c = make(
      sorted: true,
      nested: true,
      rows: [
        (id: 'old', a: 1, b: 0, v: 0),
        (id: 'gone', a: 1, b: 0, v: 1),
      ],
    );
    addTearDown(c.dispose);
    c
      ..remove('gone')
      ..add((id: 'other', a: 2, b: 0, v: 0))
      ..add((id: 'new', a: 1, b: 0, v: 0))
      ..remove('old');
    expect([for (final s in c.root.children) s.id], ['a:2', 'a:1']);
  });

  test('a group goes before another one whose first item its own moves '
      'before, where no rank is left between the items', () {
    for (var inserts = 0; inserts < 60; inserts++) {
      final c = make(
        sorted: false,
        nested: false,
        rows: [
          (id: 'first', a: 1, b: 0, v: 0),
          (id: 'last of 2', a: 2, b: 0, v: 0),
          for (var i = 0; i < 9; i++) (id: 'r$i', a: 1, b: 0, v: 0),
          (id: 'moved', a: 2, b: 0, v: 0),
        ],
      );
      for (var i = 0; i < inserts; i++) {
        c.insert(1 + i, (id: 'inserted $i', a: 1, b: 0, v: 0));
      }
      c
        ..insert(1 + inserts, (id: 'of 3', a: 3, b: 0, v: 0))
        ..move(c.sourceIndexOf('moved'), c.sourceIndexOf('of 3'));
      final fresh = make(sorted: false, nested: false, rows: c.sourceItems);
      expect(shape(c.root), shape(fresh.root), reason: '$inserts inserts');
      fresh.dispose();
      c.dispose();
    }
  });

  test('few items in nested groups under a sort match a rebuild', () {
    for (final seed in fuzzSeeds(60)) {
      final random = math.Random(seed);
      var next = 0;
      _Row row() => (
        id: '${next++}',
        a: random.nextInt(3),
        b: random.nextInt(2),
        v: random.nextInt(5),
      );
      final c = make(
        sorted: true,
        nested: true,
        rows: [for (var i = 0; i < 4; i++) row()],
      );
      final log = <String>[];
      for (var step = 0; step < 30; step++) {
        final source = c.sourceItems;
        if (source.length < 3 || random.nextInt(2) == 0) {
          final added = row();
          log.add('add $added');
          c.add(added);
        } else {
          final gone = source[random.nextInt(source.length)].id;
          log.add('remove $gone');
          c.remove(gone);
        }
        final fresh = make(sorted: true, nested: true, rows: c.sourceItems);
        expect(shape(c.root), shape(fresh.root), reason: 'seed $seed $log');
        fresh.dispose();
      }
      c.dispose();
    }
  });
}
