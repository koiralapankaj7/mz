// An edit changes the structure in place, whatever the shape of the
// collection: flat, grouped (also with several values per item), an item tree
// or a grouped tree, filtered or not. It costs what it changes. What it leaves
// is checked by edits_match_rebuild_fuzz_test.dart.

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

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
  groupedTree,
}

/// Makes collections of one set-up, and counts what they ask of the items.
final class _SetUp {
  _SetUp(
    this.shape, {
    this.sorted = false,
    this.filtered = false,
  });

  final _Shape shape;
  final bool sorted;
  final bool filtered;

  /// How often a callback was asked about an item.
  int reads = 0;

  E _read<E>(E value) {
    reads++;
    return value;
  }

  GroupOption<_R, String> _team() => GroupOption<_R, String>(
    id: 'team',
    valueBuilder: (r) => _read(r.team),
  );

  GroupOption<_R, String> _tags() => GroupOption<_R, String>.multi(
    id: 'tags',
    order: 1,
    valuesBuilder: (r) => _read(r.tags),
  );

  GroupOption<_R, String> _size() => GroupOption<_R, String>(
    id: 'size',
    order: 1,
    valueBuilder: (r) => _read(r.n.isEven ? 'even' : 'odd'),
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
    if (filtered) 'filtered',
  ].join(', ');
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
}
