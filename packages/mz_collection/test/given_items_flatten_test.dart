// An owner whose items hold others says what to store for them
// (`CollectionController.flatten`), whatever brings the items.
import 'dart:async';
import 'dart:math';

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

import '_fuzz/fuzz_seeds.dart';

typedef _R = ({String id, String g, List<String> holds});

_R _row(String id, [List<String> holds = const []]) =>
    (id: id, g: 'x', holds: holds);

void main() {
  late Map<String, String> parents;
  late List<bool> asked;

  CollectionController<_R> make({
    DataLoader<_R>? loader,
    bool isGrouped = false,
  }) {
    parents = {};
    asked = [];
    late final CollectionController<_R> controller;
    controller = CollectionController<_R>(
      keyOf: (r) => r.id,
      parentKeyOf: (r) => parents[r.id],
      treeInGroups: true,
      initiallyExpanded: true,
      dataLoader: loader,
      group: isGrouped
          ? GroupManager(
              options: [
                GroupOption<_R, String>(id: 'g', valueBuilder: (r) => r.g),
              ],
            )
          : null,
    );
    controller.flatten = (items, {required replaces}) {
      asked.add(replaces);
      final flat = <_R>[];
      for (final item in items) {
        flat.add(item);
        for (final id in item.holds) {
          parents[id] = item.id;
          if (!controller.containsKey(id)) flat.add(_row(id));
        }
      }
      return (items: flat, nextOf: const {}, movesStored: false);
    };
    addTearDown(controller.dispose);
    return controller;
  }

  final gives = <String, void Function(CollectionController<_R> c)>{
    'add': (c) => expect(c.add(_row('a', ['a1'])), isTrue),
    'addAll': (c) => expect(
      c.addAll([
        _row('a', ['a1']),
      ]),
      2,
    ),
    'prependAll': (c) => expect(
      c.prependAll([
        _row('a', ['a1']),
      ]),
      2,
    ),
    'insert': (c) => expect(c.insert(0, _row('a', ['a1'])), isTrue),
    'upsert': (c) => expect(c.upsert(_row('a', ['a1'])), isTrue),
    'upsertAll': (c) => expect(
      c.upsertAll([
        _row('a', ['a1']),
      ]),
      2,
    ),
    'applyDiff': (c) => c.applyDiff(
      upserts: [
        _row('a', ['a1']),
      ],
    ),
    'update': (c) => c
      ..add(_row('a'))
      ..update('a', (_) => _row('a', ['a1'])),
    'queueUpdate': (c) => c
      ..add(_row('a'))
      ..queueUpdate(_row('a', ['a1']))
      ..flushUpdates(),
    'insertInSection': (c) => expect(
      c.insertInSection('g:x', 0, _row('a', ['a1'])),
      isTrue,
    ),
    'replaceAll': (c) => c.replaceAll([
      _row('a', ['a1']),
      _row('b'),
    ]),
  };
  for (final MapEntry(:key, value: give) in gives.entries) {
    for (final isGrouped in [false, true]) {
      if (key == 'insertInSection' && !isGrouped) continue;
      test('$key stores what an item holds, grouped: $isGrouped', () {
        final controller = make(isGrouped: isGrouped)..add(_row('b'));
        var told = 0;
        controller.addListener(() => told++);
        give(controller);
        expect(
          {for (final item in controller.items) item.id},
          {'a', 'a1', 'b'},
        );
        expect(controller.parentKeyOf(controller['a1']!), 'a');
        expect(told, key == 'update' || key == 'queueUpdate' ? 2 : 1);
        expect(asked.last, key == 'replaceAll');
      });
    }
  }

  test('what is stored under the key already is not looked into', () {
    final controller = make()..add(_row('a'));
    asked.clear();
    expect(controller.add(_row('a', ['a1'])), isFalse);
    expect(controller.insert(0, _row('a', ['a1'])), isFalse);
    expect(
      controller.addAll([
        _row('a', ['a1']),
      ]),
      0,
    );
    expect(controller.items.single.id, 'a');
  });

  test('pages and streams bring what their items hold', () async {
    final controller = make(
      loader: (request) async => PageResponse(
        items: [
          _row('p${asked.length}', ['q${asked.length}']),
        ],
        nextToken: const OffsetToken(1),
      ),
    );
    await controller.load();
    await controller.load();
    expect(
      [for (final item in controller.items) item.id],
      [
        ...['p0', 'q0', 'p1', 'q1'],
      ],
    );
    await controller.refresh();
    expect(asked, [false, false, true]);
    expect([for (final item in controller.items) item.id], ['p2', 'q2']);

    final snapshots = StreamController<List<_R>>(sync: true);
    addTearDown(snapshots.close);
    controller.bindStream(snapshots.stream);
    snapshots.add([
      _row('a', ['a1']),
      _row('b'),
    ]);
    expect(asked.last, isTrue);
    expect([for (final item in controller.items) item.id], ['a', 'a1', 'b']);
  });

  group('a stored item that is nested elsewhere now is shown there', () {
    final moves = <String, void Function(CollectionController<_R> c, _R b)>{
      'add': (c, b) => c.add(b),
      'addAll': (c, b) => c.addAll([b]),
      'addAll, with nothing new': (c, b) => c.addAll([]),
      'prependAll, with nothing new': (c, b) => c.prependAll([]),
      'insert': (c, b) => c.insert(0, b),
      'upsertAll, with nothing new': (c, b) => c.upsertAll([]),
      'applyDiff': (c, b) => c.applyDiff(upserts: [b]),
      'applyDiff, with nothing new': (c, b) => c.applyDiff(),
    };
    for (final MapEntry(:key, value: move) in moves.entries) {
      test(key, () {
        final controller = make()
          ..addAll([
            _row('a', ['a1']),
            _row('d'),
            for (var i = 0; i < 20; i++) _row('o$i'),
          ]);
        controller.flatten = (items, {required replaces}) {
          parents['a1'] = 'd';
          return (items: items, nextOf: const {}, movesStored: true);
        };
        move(controller, _row('b'));
        expect(controller.root.findNode('a')?.keys ?? const [], isEmpty);
        expect(controller.root.findNode('d')!.keys, ['a1']);

        // The structure is the one of the parents again: edits go on in place.
        controller.flatten = null;
        CollectionChange? change;
        controller.addChangeListener(
          () => change = controller.changes.single,
        );
        controller.add(_row('c'));
        expect(change, isA<CollectionItemInserted>());
      });
    }
  });

  test('new items go before the ones their owner names', () {
    for (final seed in fuzzSeeds(200)) {
      final random = Random(seed);
      final kind = random.nextInt(3);
      _R row(int i) => (id: '$i', g: '${random.nextInt(3)}', holds: const []);
      CollectionController<_R> make(List<_R> items) {
        final controller = CollectionController<_R>(
          keyOf: (r) => r.id,
          parentKeyOf: kind == 1
              ? (r) => int.parse(r.id) < 3 ? null : r.g
              : null,
          initiallyExpanded: true,
          group: kind == 2
              ? GroupManager(
                  options: [
                    GroupOption<_R, String>(id: 'g', valueBuilder: (r) => r.g),
                  ],
                )
              : null,
        )..addAll(items);
        addTearDown(controller.dispose);
        return controller;
      }

      final stored = [for (var i = 0; i < 40; i++) row(i)];
      final controller = make(stored);
      for (var step = 0, next = 40; step < 12; step++) {
        final fresh = [
          for (var i = random.nextInt(6); i >= 0; i--) row(next++),
        ];
        final gone = {
          if (random.nextBool()) stored[random.nextInt(stored.length)].id,
        };
        final nextOf = {
          for (final item in fresh)
            if (random.nextInt(4) > 0)
              item.id: stored[random.nextInt(stored.length)].id,
        };
        controller
          ..flatten = (items, {required replaces}) {
            return (items: items, nextOf: nextOf, movesStored: false);
          }
          ..applyDiff(upserts: fresh, removals: gone);
        final at = [
          for (final item in fresh)
            if (nextOf[item.id] case final next?)
              stored.indexWhere((other) => other.id == next)
            else
              stored.length,
        ];
        final expected = [
          for (var i = 0; i <= stored.length; i++) ...[
            for (var j = 0; j < fresh.length; j++)
              if (at[j] == i) fresh[j],
            if (i < stored.length && !gone.contains(stored[i].id)) stored[i],
          ],
        ];
        stored
          ..clear()
          ..addAll(expected);
        Map<String, List<String>> shown(CollectionController<_R> c) => {
          for (final node in [c.root, ...c.root.descendants()])
            node.id: [for (final item in node) item.id],
        };
        final reason = 'seed $seed, step $step, kind $kind';
        expect(controller.sourceItems, expected, reason: reason);
        expect(shown(controller), shown(make(expected)), reason: reason);
      }
    }
  });

  test('items that are read again are not asked about', () {
    final controller = make()..add(_row('a', ['a1']));
    asked.clear();
    controller.setTree((r) => parents[r.id]);
    expect(asked, isEmpty);
    expect(controller.length, 2);
  });
}
