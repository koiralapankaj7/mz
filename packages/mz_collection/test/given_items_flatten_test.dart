// An owner whose items hold others says what to store for them
// (`CollectionController.flatten`), whatever brings the items.
import 'dart:async';

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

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
    controller.flatten = (items, {required replaces}) sync* {
      asked.add(replaces);
      for (final item in items) {
        yield item;
        for (final id in item.holds) {
          parents[id] = item.id;
          if (!controller.containsKey(id)) yield _row(id);
        }
      }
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

  test('items that are read again are not asked about', () {
    final controller = make()..add(_row('a', ['a1']));
    asked.clear();
    controller.setTree((r) => parents[r.id]);
    expect(asked, isEmpty);
    expect(controller.length, 2);
  });
}
