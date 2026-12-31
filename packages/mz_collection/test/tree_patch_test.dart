import 'dart:math' as math;

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

import '_fuzz/fuzz_seeds.dart';

typedef _N = ({String id, String? parent, int value});

/// The tree as nested text: each node's items in order, then its branches
/// (sorted by id; branch order does not affect rows), with expansion.
String _describe(Node<_N> node) {
  final branches = node.children.toList()..sort((a, b) => a.id.compareTo(b.id));
  return '${node.id}${node.hasParent && node.isCollapsed ? '-' : '+'}'
      '[${[for (final item in node) item.id].join(',')}]'
      '{${branches.map(_describe).join(';')}}';
}

void main() {
  for (final (name, sorted, expanded) in [
    ('unsorted', false, false),
    ('sorted', true, false),
    ('sorted, expanded', true, true),
  ]) {
    for (final seed in fuzzSeeds(8)) {
      test('random tree patches match a rebuild: $name, seed $seed', () {
        final random = math.Random(seed * 17 + name.length);
        final sort = SortManager<_N>(
          options: [
            if (sorted)
              ValueSortOption<_N, int>(id: 'v', sortIdentifier: (n) => n.value),
          ],
        );
        CollectionController<_N> make() => CollectionController<_N>(
          keyOf: (n) => n.id,
          parentKeyOf: (n) => n.parent,
          initiallyExpanded: expanded,
          sort: sort,
        );
        var next = 0;
        String? anyKey(CollectionController<_N> c) {
          final keys = [for (final n in c.sourceItems) n.id];
          return keys.isEmpty ? null : keys[random.nextInt(keys.length)];
        }

        _N fresh(CollectionController<_N> c) {
          final roll = random.nextInt(10);
          return (
            id: 'n${next++}',
            // Mostly under an existing item; sometimes a root or an orphan.
            parent: roll < 7
                ? anyKey(c)
                : roll < 9
                ? null
                : 'missing${random.nextInt(3)}',
            value: random.nextInt(8),
          );
        }

        final patched = make();
        for (var i = 0; i < 30; i++) {
          patched.add(fresh(patched));
        }
        final rebuilt = make();
        final root = patched.root;
        var patches = 0;
        // A projection following the edits, and a mirror of its rows kept
        // only from the reported changes.
        final live = CollectionProjection<_N>(controller: patched);
        List<String> rows(CollectionProjection<_N> p) => [
          for (var i = 0; i < p.totalSlots; i++)
            [
              '${p.slotIdAt(i)}@${p.treeAt(i)?.depth}',
              if (p.treeAt(i)?.isBranch ?? false) 'B',
            ].join(),
        ];
        var mirror = rows(live);
        var resets = 0;
        live.addChangeListener(() {
          for (final change in live.changes) {
            switch (change) {
              case ProjectionReset():
                resets++;
                mirror = rows(live);
              case ProjectionInsert(:final index, :final count):
                mirror.insertAll(index, [
                  for (var i = index; i < index + count; i++) rows(live)[i],
                ]);
              case ProjectionRemove(:final index, :final count):
                mirror.removeRange(index, index + count);
              case ProjectionUpdate(:final index, :final count):
                for (var i = index; i < index + count; i++) {
                  mirror[i] = rows(live)[i];
                }
            }
          }
        });
        addTearDown(() {
          live.dispose();
          patched.dispose();
          rebuilt.dispose();
          sort.close();
        });
        for (var step = 0; step < 300; step++) {
          final key = anyKey(patched);
          final before = patched.root;
          switch (random.nextInt(4)) {
            case 0:
              patched.add(fresh(patched));
            case 1 when key != null:
              patched.remove(key);
            case 2 when key != null:
              patched.update(
                key,
                (n) => (id: n.id, parent: n.parent, value: random.nextInt(8)),
              );
            case _ when key != null:
              // Move under another item (or to the roots); a move under
              // the item itself or a descendant is rejected unchanged.
              final parent = random.nextBool() ? anyKey(patched) : null;
              var cycle = false;
              for (var a = parent; a != null; a = patched[a]?.parent) {
                if (a != key) continue;
                cycle = true;
                break;
              }
              _N moved(_N n) => (id: n.id, parent: parent, value: n.value);
              if (!cycle) {
                patched.update(key, moved);
              } else {
                final items = patched.sourceItems.toList();
                expect(() => patched.update(key, moved), throwsArgumentError);
                expect(patched.sourceItems, items);
                expect(identical(patched.root, before), isTrue);
              }
          }
          if (identical(patched.root, before)) patches++;
          rebuilt.replaceAll(patched.sourceItems.toList());
          expect(
            _describe(patched.root),
            _describe(rebuilt.root),
            reason: '$name step $step',
          );
          final view = CollectionProjection<_N>(controller: rebuilt);
          expect(rows(live), rows(view), reason: '$name step $step rows');
          view.dispose();
          expect(mirror, rows(live), reason: '$name step $step (edits)');
        }
        expect(identical(patched.root, root) || patches > 0, isTrue);
        // Most edits patch the tree in place.
        expect(patches, greaterThan(150), reason: '$name patches');
        // Leaf edits reach the projection as splices, not resets.
        expect(resets, lessThan(250), reason: '$name resets');
      });
    }
  }

  group('a sorted branch re-sorted among its siblings', () {
    // The playground's shape: every 100th row a root, every 10th a branch
    // under it, the rest leaves; sorted by value.
    _N row(int i, int value, int rootEvery) => (
      id: 'r$i',
      parent: i % rootEvery == 0
          ? null
          : i % 10 == 0
          ? 'r${i - i % rootEvery}'
          : 'r${i - i % 10}',
      value: value,
    );

    List<String> rows(CollectionProjection<_N> p) => [
      for (var i = 0; i < p.totalSlots; i++)
        [
          '${p.slotIdAt(i)}@${p.treeAt(i)?.depth}',
          if (p.treeAt(i)?.isBranch ?? false) 'B',
        ].join(),
    ];

    /// Moves rows by [moves] (key, new value), each checked against a
    /// rebuild; returns the controller rebuilds and projection resets.
    (int, int) run(
      int n,
      List<(String, int)> moves, {
      bool expanded = true,
      List<String> collapse = const [],
      int rootEvery = 100,
    }) {
      final sort = SortManager<_N>(
        options: [
          ValueSortOption<_N, int>(id: 'v', sortIdentifier: (n) => n.value),
        ],
      );
      CollectionController<_N> make() => CollectionController<_N>(
        keyOf: (n) => n.id,
        parentKeyOf: (n) => n.parent,
        initiallyExpanded: expanded,
        sort: sort,
      );
      final controller = make()
        ..addAll([
          for (var i = 0; i < n; i++) row(i, (i * 7919) % 1000, rootEvery),
        ]);
      for (final key in collapse) {
        controller.setExpanded(key, expanded: false);
      }
      final live = CollectionProjection<_N>(controller: controller);
      var mirror = rows(live);
      var rebuilt = 0;
      var resets = 0;
      controller.addChangeListener(() {
        if (controller.changes.any((c) => c is CollectionRebuilt)) rebuilt++;
      });
      live.addChangeListener(() {
        List<String>? read;
        for (final change in live.changes) {
          switch (change) {
            case ProjectionReset():
              resets++;
              mirror = rows(live);
            case ProjectionInsert(:final index, :final count):
              // Read where they end up (each moved row is inserted at
              // its final place).
              final now = read ??= rows(live);
              mirror.insertAll(index, now.sublist(index, index + count));
            case ProjectionRemove(:final index, :final count):
              mirror.removeRange(index, index + count);
            case ProjectionUpdate():
              break;
          }
        }
      });
      final oracle = make();
      addTearDown(() {
        live.dispose();
        controller.dispose();
        oracle.dispose();
        sort.close();
      });
      for (final (key, value) in moves) {
        controller.update(
          key,
          (r) => (id: r.id, parent: r.parent, value: value),
        );
        oracle.replaceAll(controller.sourceItems.toList());
        for (final key in collapse) {
          oracle.setExpanded(key, expanded: false);
        }
        final view = CollectionProjection<_N>(controller: oracle);
        expect(rows(live), rows(view), reason: 'after $key -> $value');
        view.dispose();
        expect(mirror, rows(live), reason: 'edits after $key -> $value');
      }
      return (rebuilt, resets);
    }

    final moves = [
      // A branch to the first and the last place among its siblings.
      ('r110', -1), ('r110', 5000), ('r150', 500),
      // A root to the first, the last and a middle place.
      ('r200', -1), ('r0', 5000), ('r300', 499),
      // A leaf, between branches.
      ('r111', -1), ('r112', 5000),
    ];

    test('moves its rows, no rebuild', () {
      final (rebuilt, resets) = run(1000, moves);
      expect(rebuilt, 0);
      expect(resets, 0);
    });

    test('collapsed or under a collapsed branch, no rebuild', () {
      final (rebuilt, resets) = run(
        1000,
        moves,
        collapse: ['r110', 'r300', 'r100'],
      );
      expect(rebuilt, 0);
      expect(resets, 0);
    });

    test('a root of 500 rows, no rebuild', () {
      final (rebuilt, resets) = run(
        2000,
        [('r0', 5000), ('r1000', -1), ('r500', 700)],
        rootEvery: 500,
      );
      expect(rebuilt, 0);
      expect(resets, 0);
    });

    test('collapsed tree, no rebuild', () {
      final (rebuilt, resets) = run(1000, moves, expanded: false);
      expect(rebuilt, 0);
      expect(resets, 0);
    });

    test('at 10k and 100k rows the same', () {
      for (final n in [10000, 100000]) {
        final (rebuilt, resets) = run(n, [
          ('r${n ~/ 2 + 10}', -1),
          ('r${n ~/ 2 + 50}', 5000),
          ('r${n ~/ 2}', -1),
          ('r${n ~/ 2 + 100}', 5000),
        ]);
        expect((rebuilt, resets), (0, 0), reason: '$n rows');
      }
    });
  });

  test('an item that ties with others leaves a sorted tree that was grouped '
      'before', () {
    final group = GroupManager<_N>(
      options: [GroupOption<_N, int>(id: 'v', valueBuilder: (n) => n.value)],
    );
    final controller =
        CollectionController<_N>(
          keyOf: (n) => n.id,
          parentKeyOf: (n) => n.parent,
          treeInGroups: true,
          group: group,
          sort: SortManager<_N>(
            options: [
              ValueSortOption<_N, int>(id: 'v', sortIdentifier: (n) => n.value),
            ],
          ),
        )..addAll([
          for (var i = 0; i < 4; i++) (id: '$i', parent: null, value: 1),
        ]);
    addTearDown(controller.dispose);
    addTearDown(group.close);
    group['v']!.enabled = false;
    controller.remove('1');
    expect([for (final n in controller.root) n.id], ['0', '2', '3']);
  });
}
