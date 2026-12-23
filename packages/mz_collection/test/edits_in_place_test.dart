// An edit changes the structure in place, whatever the shape of the
// collection: flat, grouped (also with several values per item), an item tree
// or a grouped tree, filtered or not. It costs what it changes, and leaves the
// structure and the rows a rebuild makes.

import 'dart:math' as math;

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

import '_fuzz/fuzz_seeds.dart';

typedef _R = ({
  String id,
  String? parent,
  String team,
  List<String> tags,
  int n,
});

enum _Shape {
  flat,
  grouped,
  nested,
  tags,
  teamAndTags,
  tree,
  groupedTree;

  bool get isTree => this == tree;
}

/// Makes collections of one set-up, and counts what they ask of the items.
final class _SetUp {
  _SetUp(
    this.shape, {
    this.sorted = false,
    this.sortedGroups = false,
    this.filtered = false,
  });

  final _Shape shape;
  final bool sorted;
  final bool sortedGroups;
  final bool filtered;

  /// How often a callback was asked about an item.
  int reads = 0;

  E _read<E>(E value) {
    reads++;
    return value;
  }

  // Few values, so that many groups tie.
  SortOption<String, dynamic>? _groupSort() => sortedGroups
      ? ValueSortOption<String, int>(
          id: 'group',
          sortIdentifier: (value) => value.codeUnits.last ~/ 2,
        )
      : null;

  GroupOption<_R, String> _team() => GroupOption<_R, String>(
    id: 'team',
    valueBuilder: (r) => _read(r.team),
    sortOption: _groupSort(),
  );

  GroupOption<_R, String> _tags() => GroupOption<_R, String>.multi(
    id: 'tags',
    order: 1,
    valuesBuilder: (r) => _read(r.tags),
    sortOption: _groupSort(),
  );

  GroupOption<_R, String> _size() => GroupOption<_R, String>(
    id: 'size',
    order: 1,
    valueBuilder: (r) => _read(r.n.isEven ? 'even' : 'odd'),
    sortOption: _groupSort(),
  );

  List<GroupOption<_R, dynamic>> _groups() => switch (shape) {
    .flat || .tree => [],
    .grouped || .groupedTree => [_team()],
    .nested => [_team(), _size()],
    .tags => [_tags()],
    .teamAndTags => [_team(), _tags()],
  };

  CollectionController<_R> make(Iterable<_R> items) {
    final group = GroupManager<_R>(options: _groups());
    final sort = SortManager<_R>(
      options: [
        if (sorted)
          ValueSortOption<_R, int>(id: 'n', sortIdentifier: (r) => r.n),
      ],
    );
    final filter = FilterManager<_R>(
      filters: [
        Filter<_R, int>(id: 'not', test: (r, v) => _read(r.n % 3) != v),
      ],
    );
    if (filtered) filter['not']!.add(1);
    final controller = CollectionController<_R>(
      keyOf: (r) => _read(r.id),
      parentKeyOf: shape == .tree || shape == .groupedTree
          ? (r) => _read(r.parent)
          : null,
      treeInGroups: shape == .groupedTree,
      initiallyExpanded: true,
      group: group,
      sort: sort,
      filter: filter,
    )..addAll(items);
    addTearDown(() {
      controller.dispose();
      group.dispose();
      sort.dispose();
      filter.dispose();
    });
    return controller;
  }

  @override
  String toString() => [
    shape.name,
    if (sorted) 'sorted',
    if (sortedGroups) 'sorted groups',
    if (filtered) 'filtered',
  ].join(', ');
}

/// The structure as nested lists: `id[items](children)`. The order of the
/// branches of a tree shows nowhere, so they go by id.
String _structure(Node<_R> node, {required bool isTree}) {
  final children = [
    for (final child in node.children) _structure(child, isTree: isTree),
  ];
  if (isTree) children.sort();
  return '${node.id}[${[for (final r in node) r.id].join(',')}]'
      '(${children.join(' ')})';
}

/// The slot ids of [projection], kept only from the changes it reports.
final class _Mirror {
  _Mirror(this.projection) : slots = [...projection.slotIds()] {
    projection.addChangeListener(_follow);
  }

  final CollectionProjection<_R> projection;
  List<String> slots;

  void _follow() {
    final changes = projection.changes;
    for (final (n, change) in changes.indexed) {
      switch (change) {
        case ProjectionReset():
          slots = [...projection.slotIds()];
        case ProjectionInsert(:final index, :final count):
          slots.insertAll(index, [
            for (var i = index; i < index + count; i++)
              _slotAfter(changes.skip(n + 1), i),
          ]);
        case ProjectionRemove(:final index, :final count):
          slots.removeRange(index, index + count);
        case ProjectionUpdate(:final index, :final count):
          for (var i = index; i < index + count; i++) {
            slots[i] = _slotAfter(changes.skip(n + 1), i);
          }
      }
    }
  }

  // The slot at [position], where the [later] changes leave it.
  String _slotAfter(Iterable<ProjectionChange> later, int position) {
    var at = position;
    for (final change in later) {
      switch (change) {
        case ProjectionInsert(:final index, :final count):
          if (index <= at) at += count;
        case ProjectionRemove(:final index, :final count):
          if (index <= at && at < index + count) return '(removed later)';
          if (index <= at) at -= count;
        case ProjectionReset() || ProjectionUpdate():
          break;
      }
    }
    return projection.slotIdAt(at);
  }
}

/// Whether some item of [items] is its own ancestor.
bool _hasCycle(Iterable<_R> items) {
  final parents = {for (final r in items) r.id: r.parent};
  return parents.keys.any((id) {
    var steps = 0;
    for (var at = parents[id]; at != null; at = parents[at]) {
      if (steps++ > parents.length) return true;
    }
    return false;
  });
}

void _randomEdits(int seed) {
  final random = math.Random(seed);
  final setUp = _SetUp(
    _Shape.values[seed % _Shape.values.length],
    sorted: random.nextBool(),
    sortedGroups: random.nextBool(),
    filtered: random.nextBool(),
  );
  final isTree = setUp.shape.isTree;
  var next = 0;
  var items = <_R>[];
  _R change(String id) => (
    id: id,
    // Mostly a stored item; sometimes a root, or one that waits for its parent.
    parent: switch (random.nextInt(6)) {
      < 3 when items.isNotEmpty => items[random.nextInt(items.length)].id,
      3 => '${next + random.nextInt(4)}',
      _ => null,
    },
    team: 't${random.nextInt(5)}',
    tags: [
      for (final tag in ['x', 'y', 'z', 'w']..shuffle(random))
        if (random.nextInt(3) == 0) tag,
    ],
    n: random.nextInt(12),
  );
  _R fresh() => change('${next++}');
  _R edited(_R r) {
    final to = change(r.id);
    return (
      id: r.id,
      parent: random.nextBool() ? r.parent : to.parent,
      team: random.nextBool() ? r.team : to.team,
      tags: random.nextBool() ? r.tags : to.tags,
      n: to.n,
    );
  }

  for (var i = 0; i < 24; i++) {
    items.add(fresh());
  }
  while (_hasCycle(items)) {
    items = [
      for (final r in items)
        (id: r.id, parent: null, team: r.team, tags: r.tags, n: r.n),
    ];
  }
  final controller = setUp.make(items);
  final projection = CollectionProjection<_R>(controller: controller);
  addTearDown(projection.dispose);
  final mirror = _Mirror(projection);
  // Items whose children are not all loaded: they keep an empty branch.
  final hinted = <String>{};
  for (var step = 0; step < 30; step++) {
    if (isTree && random.nextInt(5) == 0) {
      final id = '${random.nextInt(next + 2)}';
      if (!hinted.remove(id)) hinted.add(id);
      controller.pagination.setHint(id, hasMore: hinted.contains(id));
    }
    final many = 1 + random.nextInt(4);
    final some = ([...items]..shuffle(random)).take(many).toList();
    final batch = [for (var i = 0; i < many; i++) fresh()];
    final at = random.nextInt(items.length + 1);
    Set<String> ids(Iterable<_R> items) => {for (final r in items) r.id};
    List<_R> without(Iterable<_R> gone) => [
      for (final r in items)
        if (!ids(gone).contains(r.id)) r,
    ];
    List<_R> replaced(Iterable<_R> updates, [Iterable<_R>? base]) {
      final byId = {for (final r in updates) r.id: r};
      return [for (final r in base ?? items) byId[r.id] ?? r];
    }

    final (
      String name,
      List<_R> expected,
      void Function() edit,
    ) = switch (random.nextInt(items.isEmpty ? 4 : 11)) {
      0 => (
        'add',
        [...items, batch.first],
        () => controller.add(batch.first),
      ),
      1 => (
        'addAll',
        [...items, ...batch],
        () => controller.addAll(batch),
      ),
      2 => (
        'prependAll',
        [...batch, ...items],
        () => controller.prependAll(batch),
      ),
      3 => (
        'insert at $at',
        [...items]..insert(at, batch.first),
        () => controller.insert(at, batch.first),
      ),
      4 => (
        'remove',
        without([some.first]),
        () => controller.remove(some.first.id),
      ),
      5 => (
        'removeAll',
        without(some),
        () => controller.removeAll(ids(some)),
      ),
      6 => () {
        final to = random.nextInt(items.length);
        final from = random.nextInt(items.length);
        final moved = [...items];
        moved.insert(to, moved.removeAt(from));
        return ('move', moved, () => controller.move(from, to));
      }(),
      7 => () {
        final update = edited(some.first);
        return (
          'update to $update',
          replaced([update]),
          () => controller.update(update.id, (_) => update),
        );
      }(),
      8 => () {
        final updates = [for (final r in some) edited(r)];
        return (
          'upsertAll $updates and $batch',
          [...replaced(updates), ...batch],
          () => controller.upsertAll([...updates, ...batch]),
        );
      }(),
      _ => () {
        final gone = some.take(many ~/ 2).toList();
        final updates = [for (final r in some.skip(gone.length)) edited(r)];
        return (
          'applyDiff - ${ids(gone)} ~ $updates + $batch',
          [...replaced(updates, without(gone)), ...batch],
          () => controller.applyDiff(
            removals: ids(gone),
            upserts: [...updates, ...batch],
          ),
        );
      }(),
    };
    final reason = 'seed $seed ($setUp), step $step: $name';
    if (isTree && _hasCycle(expected)) {
      // Items a filter hides may name each other.
      if (setUp.filtered) continue;
      final before = _structure(controller.root, isTree: isTree);
      expect(edit, throwsArgumentError, reason: reason);
      expect(_structure(controller.root, isTree: isTree), before);
    } else {
      edit();
      items = expected;
    }
    expect(controller.sourceItems, items, reason: reason);
    final rebuilt = setUp.make(items);
    for (final id in hinted) {
      rebuilt.pagination.setHint(id, hasMore: true);
    }
    expect(
      _structure(controller.root, isTree: isTree),
      _structure(rebuilt.root, isTree: isTree),
      reason: reason,
    );
    final rows = CollectionProjection<_R>(controller: rebuilt);
    expect(projection.slotIds(), rows.slotIds(), reason: reason);
    expect(mirror.slots, projection.slotIds(), reason: '$reason (changes)');
    rows.dispose();
  }
}

void main() {
  group('an edit reads the items it changes, not the ones that are stored', () {
    const count = 8000;
    _R row(int i) => (
      id: '$i',
      parent: i < 40 ? null : '${i ~/ 10}',
      team: 't${i % 40}',
      tags: ['x${i % 40}', 'all'],
      n: i,
    );
    _R fresh(int i) => (
      id: 'new$i',
      parent: '7',
      team: 't7',
      tags: ['x7', 'all'],
      n: 701,
    );
    _R other(int i) => (
      id: '$i',
      parent: '9',
      team: 't9',
      tags: ['x9', 'all'],
      n: i - 50,
    );
    final edits = <String, void Function(CollectionController<_R>)>{
      'add': (c) => c.add(fresh(0)),
      'addAll': (c) => c.addAll([fresh(0), fresh(1)]),
      'insert': (c) => c.insert(20, fresh(0)),
      'prependAll': (c) => c.prependAll([fresh(0), fresh(1)]),
      'remove': (c) => c.remove('7001'),
      'removeAll': (c) => c.removeAll(['7001', '7002', '6011']),
      'move': (c) => c.move(4000, 4010),
      'update': (c) => c.update('7001', (_) => other(7001)),
      'upsertAll': (c) => c.upsertAll([other(7001), other(7003)]),
      'applyDiff': (c) => c.applyDiff(
        removals: ['7001'],
        upserts: [other(7003), fresh(0)],
      ),
    };
    for (final shape in _Shape.values) {
      for (final (sorted, filtered) in [
        (false, false),
        (false, true),
        (true, true),
      ]) {
        final name = _SetUp(shape, sorted: sorted, filtered: filtered);
        test('$name', () {
          final reads = <String, int>{};
          final rebuilt = <String>[];
          for (final MapEntry(key: edit, value: run) in edits.entries) {
            final setUp = _SetUp(shape, sorted: sorted, filtered: filtered);
            final controller = setUp.make([
              for (var i = 0; i < count; i++) row(i),
            ]);
            controller.addChangeListener(() {
              if (controller.changes.any((e) => e is CollectionRebuilt)) {
                rebuilt.add(edit);
              }
            });
            // What is read once after a rebuild, and then kept.
            controller
              ..add(fresh(9))
              ..remove('new9');
            setUp.reads = 0;
            run(controller);
            reads[edit] = setUp.reads;
          }
          expect(
            {
              for (final MapEntry(key: edit, value: reads) in reads.entries)
                // A rebuild asks for each key twice.
                if (reads > count ~/ 3) edit: reads,
            },
            isEmpty,
          );
          expect(rebuilt, isEmpty);
        });
      }
    }
  });

  test('random edits leave what a rebuild makes', () {
    for (final seed in fuzzSeeds(280)) {
      try {
        _randomEdits(seed);
      } catch (_) {
        printOnFailure('seed $seed');
        rethrow;
      }
    }
  });
}
