// What a selection does as the items of its collection come, go and are
// replaced.

import 'dart:async';
import 'dart:math';

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

import '_fuzz/fuzz_seeds.dart';

typedef _Row = ({String id, int cat, String? parent});

_Row _row(String id, {int cat = 0, String? parent}) =>
    (id: id, cat: cat, parent: parent);

List<_Row> _rows(int from, int to) => [
  for (var i = from; i < to; i++) _row('r$i', cat: i % 3),
];

/// A loader whose answers the test sends one by one.
class _Server {
  final calls = <Completer<PageResponse<_Row>>>[];

  Future<PageResponse<_Row>> load(PageRequest request) {
    final completer = Completer<PageResponse<_Row>>();
    calls.add(completer);
    return completer.future;
  }

  Future<void> answer(List<_Row> items, {PageToken next = PageToken.end}) {
    calls.removeLast().complete(PageResponse(items: items, nextToken: next));
    calls.clear();
    return Future<void>.delayed(Duration.zero);
  }
}

/// A selection as plain sets of keys, beside the one two collections share.
class _Model {
  _Model(this.random, {required this.grouped})
    : group = grouped
          ? GroupManager(
              options: [
                GroupOption<_Row, int>(
                  id: 'cat',
                  valueBuilder: (row) => row.cat,
                ),
              ],
            )
          : null {
    controller = CollectionController(
      keyOf: (row) => row.id,
      filter: filter,
      group: group,
      selection: selection,
    )..addAll(_rows(0, 8));
    _next = 8;
  }

  final Random random;
  final bool grouped;
  final GroupManager<_Row>? group;
  final cat = Filter<_Row, int>(id: 'cat', test: (row, v) => row.cat != v);
  late final filter = FilterManager<_Row>(filters: [cat]);
  final selection = SelectionManager();
  late final CollectionController<_Row> controller;
  late final other = CollectionController<_Row>(
    keyOf: (row) => row.id,
    selection: selection,
  )..addAll(_rows(4, 8));
  late int _next;

  /// The selected keys of each scope.
  final Map<Object?, Set<String>> ticks = {null: {}, 'tab': {}};

  /// The keys selected together with their item.
  final Set<String> own = {};

  /// The keys kept with their item for the collection that lost it last.
  final Map<String, CollectionController<_Row>> kept = {};

  static Set<String> heldBy(CollectionController<_Row> collection) => {
    for (final row in collection.sourceItems) row.id,
  };

  Set<String> get held => heldBy(controller);

  void dispose() {
    other.dispose();
    controller.dispose();
    selection.dispose();
    filter.dispose();
    group?.dispose();
  }

  String _key() => random.nextInt(5) == 0
      ? 'r${random.nextInt(_next)}'
      : controller.sourceItems.isEmpty
      ? 'r0'
      : controller
            .sourceItems[random.nextInt(controller.sourceItems.length)]
            .id;

  _Row _fresh() => _row('r${_next++}', cat: random.nextInt(3));

  void _deleted(Iterable<String> keys) {
    for (final keysOfScope in ticks.values) {
      keysOfScope.removeAll({...keys}.difference(own));
    }
  }

  /// [collection] lists other rows, without the ones of [keys].
  void _missing(
    CollectionController<_Row> collection,
    Set<String> keys, {
    required bool keep,
  }) {
    for (final key in keys) {
      if (keep) {
        kept[key] = collection;
      } else if (kept[key] == null || kept[key] == collection) {
        _deleted([key]);
      }
    }
  }

  String _replace(CollectionController<_Row> collection) {
    final keep = random.nextBool();
    final before = heldBy(collection);
    collection.replaceAll([
      for (final row in collection.sourceItems)
        if (random.nextInt(4) > 0) row,
      _fresh(),
      if (random.nextBool()) _row(_key()),
      for (final key in kept.keys)
        if (random.nextBool()) _row(key),
    ], keepSelection: keep);
    final held = heldBy(collection);
    _missing(collection, before.difference(held), keep: keep);
    return 'replaced${keep ? ', ticks kept' : ''}: $held';
  }

  String _stepOfOther(Object? scope) {
    switch (random.nextInt(6)) {
      case 0 || 1:
        return 'other ${_replace(other)}';
      case 2:
        final key = _key();
        other.remove(key);
        _deleted([key]);
        return 'other: remove $key';
      case 3:
        other.selectAll(scope: scope);
        ticks[scope]!.addAll(heldBy(other));
        return 'other: select all in $scope';
      case 4:
        final row = _row(_key());
        other.add(row);
        return 'other: add ${row.id}';
      default:
        final before = heldBy(other);
        other.clear();
        _missing(other, before, keep: false);
        return 'other: clear';
    }
  }

  String step() {
    final scope = random.nextInt(3) == 0 ? 'tab' : null;
    final mine = ticks[scope]!;
    switch (random.nextInt(24)) {
      case 0 || 1 || 2:
        final key = _key();
        selection.select(key, scope: scope);
        if (!mine.remove(key)) mine.add(key);
        return 'toggle $key in $scope';
      case 3:
        final key = _key();
        selection.select(
          key,
          item: controller[key] ?? _row(key),
          scope: scope,
          state: Tristate.yes,
        );
        mine.add(key);
        own.add(key);
        return 'select $key with its item in $scope';
      case 4 || 5 || 6:
        final odd = random.nextBool();
        controller.selectAll(
          where: odd ? (row) => row.id != 'r1' && row.id != 'r4' : null,
          scope: scope,
        );
        mine.addAll([
          for (final row in controller.sourceItems)
            if (filter.apply(row))
              if (!odd || row.id != 'r1' && row.id != 'r4') row.id,
        ]);
        return 'select all in $scope${odd ? ' but r1 and r4' : ''}';
      case 7:
        final keys = {_key(), _key(), _key()};
        final state = random.nextBool() ? Tristate.yes : Tristate.no;
        selection.selectAll(keys, scope: scope, state: state);
        state == Tristate.yes ? mine.addAll(keys) : mine.removeAll(keys);
        return '${state.name} for $keys in $scope';
      case 8 when random.nextInt(3) == 0:
        selection.clear(scope: scope);
        mine.clear();
        return 'clear $scope';
      case 9:
        final row = _fresh();
        final at = random.nextInt(controller.sourceItems.length + 1);
        controller.insert(at, row);
        return 'insert ${row.id} at $at';
      case 10:
        final rows = [_fresh(), _fresh()];
        random.nextBool()
            ? controller.addAll(rows)
            : controller.upsertAll(rows);
        return 'add $rows';
      case 11:
        final key = _key();
        controller.remove(key);
        _deleted([key]);
        return 'remove $key';
      case 12:
        final keys = {_key(), _key()};
        final row = _fresh();
        random.nextBool()
            ? controller.applyDiff(upserts: [row], removals: keys)
            : controller.removeAll(keys);
        _deleted(keys);
        return 'remove $keys';
      case 13 || 14:
        return _replace(controller);
      case 15 || 16:
        final value = random.nextInt(3);
        cat.contains(value) ? cat.remove(value) : cat.add(value);
        return 'filter ${cat.values}';
      case 17 || 18 || 19 || 20:
        return _stepOfOther(scope);
      case 21 when random.nextInt(3) == 0:
        selection.clearAll(keepGiven: true);
        for (final keys in ticks.values) {
          keys.retainAll(own);
        }
        return 'clear all but what was given';
      case 22 when random.nextInt(3) == 0:
        final before = held;
        controller.clear();
        _missing(controller, before, keep: false);
        return 'clear the items';
      default:
        final state = controller.captureState();
        selection.clearAll();
        own.clear();
        kept.clear();
        controller.restoreState(state);
        // With no items yet, the ones saved may still come.
        if (held.isNotEmpty) ticks[null]!.retainAll(held);
        ticks['tab']!.clear();
        return 'saved and restored';
    }
  }

  void check(String log) {
    bool isTicked(String key) => ticks.values.any((keys) => keys.contains(key));
    own.removeWhere((key) => !isTicked(key));
    kept.removeWhere((key, _) => !isTicked(key));
    for (final MapEntry(key: scope, value: keys) in ticks.entries) {
      expect(selection.allSelectedIn(scope: scope), keys, reason: log);
      expect(selection.selectedKeys(scope: scope), hasLength(keys.length));
      expect(selection.countAllIn(scope: scope), keys.length, reason: log);
      expect(selection.isInverted(scope: scope), isFalse);
      final all = {for (var i = 0; i < _next + 2; i++) 'r$i'};
      expect(selection.selectedIn(all, scope: scope), keys, reason: log);
      for (final collection in [controller, other]) {
        if (collection.keysLeftOut(scope: scope) case final left?) {
          final held = heldBy(collection);
          expect(left, held.difference(keys), reason: '$log\nleft out');
          expect(keys, held.difference(left), reason: '$log\nselected');
        }
      }
    }
    for (var i = 0; i < _next; i++) {
      final item = selection.itemOf('r$i');
      expect(
        item != null,
        own.contains('r$i') || kept.containsKey('r$i'),
        reason: '$log\nitem of r$i',
      );
    }
    expect(
      selection.captureState().keys,
      ticks[null],
      reason: '$log\nto save',
    );
  }
}

void main() {
  for (final grouped in [false, true]) {
    for (final seed in fuzzSeeds(40)) {
      test('a selection is the keys chosen, '
          '${grouped ? 'grouped' : 'flat'}, seed $seed', () {
        final model = _Model(Random(seed), grouped: grouped);
        addTearDown(model.dispose);
        final log = StringBuffer('seed $seed');
        for (var i = 0; i < 60; i++) {
          log.write('\n${model.step()}');
          model.check('$log');
        }
      });
    }
  }

  group('selectAll', () {
    test('keeps what it leaves out, not a key per item', () {
      final controller = CollectionController<_Row>(keyOf: (row) => row.id)
        ..addAll(_rows(0, 100));
      addTearDown(controller.dispose);
      controller.selectAll();
      expect(controller.keysLeftOut(), isEmpty);
      expect(controller.selection.countAllIn(), 100);
      controller.selection.select('r7');
      expect(controller.keysLeftOut(), {'r7'});
      controller.add(_row('new'));
      expect(controller.selection.isSelected('new'), isFalse);
      expect(controller.keysLeftOut(), {'r7', 'new'});
    });

    test('tells nobody when nothing is new', () {
      final controller = CollectionController<_Row>(keyOf: (row) => row.id)
        ..addAll(_rows(0, 5))
        ..selectAll();
      addTearDown(controller.dispose);
      final version = controller.selection.version;
      controller.selectAll();
      expect(controller.selection.version, version);
      controller
        ..selection.clear()
        ..selectAll(where: (_) => false);
      expect(controller.selection.isEmpty, isTrue);
    });

    test('adds to every row of the query', () {
      final controller = CollectionController<_Row>(keyOf: (row) => row.id)
        ..addAll(_rows(0, 5))
        ..selection.selectAllExcept(except: ['r1', 'r9'])
        ..selectAll();
      addTearDown(controller.dispose);
      expect(controller.selection.isInverted(), isTrue);
      expect(controller.selection.excludedKeys(), {'r9'});
    });

    test('of a tree selects the items of open and closed branches', () {
      final controller = CollectionController<_Row>(
        keyOf: (row) => row.id,
        parentKeyOf: (row) => row.parent,
      )..addAll([_row('a'), _row('b', parent: 'a')]);
      addTearDown(controller.dispose);
      controller.selectAll();
      expect(controller.selection.allSelected, {'a', 'b'});
    });

    test('outlives the collection in a selection of the app', () {
      final selection = SelectionManager();
      addTearDown(selection.dispose);
      final controller =
          CollectionController<_Row>(
              keyOf: (row) => row.id,
              selection: selection,
            )
            ..addAll(_rows(0, 3))
            ..selectAll();
      final version = selection.version;
      expect(controller.keysLeftOut(), isEmpty);
      controller.dispose();
      expect(selection.allSelected, {'r0', 'r1', 'r2'});
      expect(controller.keysLeftOut(), isNull);
      expect(selection.version, isNot(version));
    });
  });

  group('every row of the query', () {
    late _Server server;
    late Filter<_Row, int> cat;
    late CollectionController<_Row> controller;
    setUp(() async {
      server = _Server();
      cat = Filter(
        id: 'cat',
        test: (row, v) => row.cat == v,
        source: TransformSource.remote,
      );
      controller = CollectionController(
        keyOf: (row) => row.id,
        filter: FilterManager(filters: [cat]),
        dataLoader: server.load,
      );
      unawaited(controller.load());
      await server.answer(_rows(0, 4), next: const PageToken.offset(4));
    });
    tearDown(() => controller.dispose());

    test('leaves a row out until it comes again', () async {
      controller.selection.selectAllExcept(except: ['r3']);
      unawaited(controller.refresh());
      await server.answer(_rows(0, 2), next: const PageToken.offset(2));
      expect(controller.selection.isInverted(), isTrue);
      unawaited(controller.load());
      await server.answer(_rows(2, 4));
      expect(controller.selection.isSelected('r2'), isTrue);
      expect(controller.selection.isSelected('r3'), isFalse);
    });

    test('ends with the query', () async {
      controller.selection.selectAllExcept();
      cat.add(1);
      expect(controller.selection.isEmpty, isTrue);
      await server.answer(_rows(0, 1));

      controller.selection.selectAllExcept();
      controller.batch(() {
        cat
          ..add(2)
          ..remove(2);
      });
      expect(controller.selection.isInverted(), isTrue, reason: 'the same');
      controller.batch(() => cat.add(2));
      expect(controller.selection.isEmpty, isTrue);
      await server.answer(_rows(0, 1));
    });

    test('leaves out what a saved state left out, here or not', () {
      final local = CollectionController<_Row>(keyOf: (row) => row.id)
        ..addAll(_rows(0, 2))
        ..selection.selectAllExcept(except: ['r1', 'r5']);
      addTearDown(local.dispose);
      local
        ..restoreState(local.captureState())
        ..addAll(_rows(2, 6));
      expect(local.selection.isSelected('r4'), isTrue);
      expect(local.selection.isSelected('r5'), isFalse);
    });

    test('a page that answers another query keeps the selected rows', () async {
      controller.selection.selectAll(['r1', 'r3']);
      cat.add(1);
      await server.answer(_rows(0, 2));
      expect(controller.selection.allSelected, {'r1', 'r3'});
      expect(controller.selection.itemOf('r3'), _row('r3'));
      expect(controller.selection.itemOf('r1'), isNull, reason: 'it is here');
      // The same query again: a row that is missing now is gone.
      unawaited(controller.refresh());
      await server.answer(_rows(0, 1));
      expect(controller.selection.allSelected, {'r3'});
    });
  });

  group('collections that share a selection', () {
    late SelectionManager selection;
    CollectionController<_Row> collection(List<_Row> rows) {
      final controller = CollectionController<_Row>(
        keyOf: (row) => row.id,
        selection: selection,
      )..addAll(rows);
      addTearDown(controller.dispose);
      return controller;
    }

    setUp(() {
      selection = SelectionManager();
      addTearDown(selection.dispose);
    });

    test('do not select what the user left out when one of them loses it', () {
      final a = collection(_rows(0, 3))..selectAll();
      final b = collection(_rows(0, 3));
      selection.select('r1', state: Tristate.no);
      b.replaceAll([_row('r0'), _row('r2')]);
      expect(selection.allSelected, {'r0', 'r2'});
      b.replaceAll([_row('r0')]);
      expect(selection.allSelected, {'r0'});
      expect(a.keysLeftOut(), {'r1', 'r2'});
    });

    test('lose only the ticks of the items that one of them clears', () {
      collection(_rows(0, 2));
      final b = collection(_rows(5, 7));
      selection
        ..select('r0')
        ..select('r5')
        ..select('r1', scope: 'tab')
        ..select('r6', scope: 'tab');
      b.clear();
      expect(selection.allSelectedIn(), {'r0'});
      expect(selection.allSelectedIn(scope: 'tab'), {'r1'});
    });

    test('are told the keys left out of their own items only', () {
      final a = collection(_rows(0, 3))..selectAll();
      final b = collection(_rows(5, 7));
      expect(a.keysLeftOut(), isEmpty);
      expect(b.keysLeftOut(), isNull);
      selection.selectAllExcept(except: ['r6']);
      expect(a.keysLeftOut(), {'r6'});
      expect(b.keysLeftOut(), {'r6'});
    });
  });

  group('a row kept while the collection lists others', () {
    test('goes once it was back and is deleted', () {
      final controller = CollectionController<_Row>(keyOf: (row) => row.id)
        ..addAll(_rows(0, 3))
        ..selection.selectAll(['r0', 'r1'])
        ..selection.select('r2', item: _row('r2'))
        ..replaceAll(_rows(5, 6), keepSelection: true)
        ..replaceAll(_rows(0, 3), keepSelection: true);
      addTearDown(controller.dispose);
      expect(controller.selection.allSelected, {'r0', 'r1', 'r2'});
      controller.replaceAll(_rows(1, 2));
      expect(controller.selection.allSelected, {'r1', 'r2'});
      controller.clear();
      expect(controller.selection.allSelected, {'r2'}, reason: 'given');
    });

    test('goes too when another collection had kept it, which is gone', () {
      final selection = SelectionManager();
      addTearDown(selection.dispose);
      CollectionController<_Row> build() => CollectionController<_Row>(
        keyOf: (row) => row.id,
        selection: selection,
      );
      final first = build()
        ..addAll(_rows(0, 2))
        ..selectAll()
        ..replaceAll(_rows(5, 6), keepSelection: true);
      final next = build()..addAll(first.sourceItems);
      addTearDown(next.dispose);
      first.dispose();
      expect(selection.allSelected, {'r0', 'r1'});
      next
        ..replaceAll(_rows(0, 2), keepSelection: true)
        ..replaceAll(_rows(1, 2));
      expect(selection.allSelected, {'r1'});
    });

    test('goes when a refresh no longer brings it', () async {
      var stored = _rows(0, 3);
      final cat = Filter<_Row, int>(
        id: 'cat',
        test: (row, v) => row.cat == v,
        source: TransformSource.remote,
      );
      final controller = CollectionController<_Row>(
        keyOf: (row) => row.id,
        filter: FilterManager(filters: [cat]),
        dataLoader: (_) async => PageResponse(
          items: [
            for (final row in stored)
              if (cat.values.isEmpty || cat.values.contains(row.cat)) row,
          ],
          nextToken: PageToken.end,
        ),
      );
      addTearDown(controller.dispose);
      await controller.load();
      controller.selection.select('r1');
      cat.add(2);
      await pumpEventQueue();
      expect(controller.length, 1);
      cat.clear();
      await pumpEventQueue();
      expect(controller.selection.allSelected, {'r1'});
      stored = [_row('r0'), _row('r2', cat: 2)];
      await controller.refresh();
      expect(controller.selection.isEmpty, isTrue);
    });
  });

  test('a row deleted by its key is not selected, here or not', () {
    final controller = CollectionController<_Row>(keyOf: (row) => row.id)
      ..addAll(_rows(0, 4))
      ..selection.selectAll(['r1', 'r2'])
      ..replaceAll(_rows(2, 6), keepSelection: true);
    addTearDown(controller.dispose);
    expect(controller.selection.allSelected, {'r1', 'r2'});
    var told = 0;
    controller
      ..addChangeListener(() => told++)
      ..remove('r1');
    expect(controller.selection.allSelected, {'r2'});
    expect(told, 1);
    controller.remove('r2');
    expect(controller.selection.isEmpty, isTrue);
    expect(told, 2);
  });

  test('a stream that lists other rows keeps the items it was given', () async {
    final controller = CollectionController<_Row>(keyOf: (row) => row.id);
    final rows = StreamController<List<_Row>>();
    addTearDown(controller.dispose);
    addTearDown(rows.close);
    controller.bindStream(rows.stream);
    rows.add(_rows(0, 4));
    await Future<void>.delayed(Duration.zero);
    controller.selection
      ..select('r1', item: controller['r1'])
      ..select('r2');
    rows.add(_rows(3, 6));
    await Future<void>.delayed(Duration.zero);
    expect(controller.selection.allSelected, {'r1'});
  });

  test('clear and another scope keep an item as long as it is selected', () {
    final selection = SelectionManager();
    addTearDown(selection.dispose);
    selection
      ..select('a', item: 'A', scope: 1)
      ..select('a', scope: 2)
      ..clear(scope: 1);
    expect(selection.itemOf('a'), 'A');
    selection.select('a', scope: 2);
    expect(selection.itemOf('a'), isNull);
  });

  group('Round-9 Blocker 4: rekey notification and version tracking', () {
    test('rekeying an excluded key in selectAllExcept bumps version and '
        'notifies SelectionManager listeners', () {
      final controller = CollectionController<_Row>(keyOf: (row) => row.id)
        ..addAll([_row('r0'), _row('draft-1')]);
      addTearDown(controller.dispose);

      controller.selection.selectAllExcept(except: ['draft-1']);
      final beforeVersion = controller.selection.version;
      var notified = 0;
      controller.selection.addChangeListener(() => notified++);

      expect(controller.rekey('draft-1', _row('srv-1')), isTrue);
      expect(controller.selection.version, greaterThan(beforeVersion));
      expect(notified, 1);
      expect(controller.selection.excludedKeys(), {'srv-1'});
      expect(controller.selection.isSelected('draft-1'), isTrue);
      expect(controller.selection.isSelected('srv-1'), isFalse);
      expect(controller.selection.selectedCount(total: 2), 1);
    });

    test('rekeying an excluded key onto another excluded key in '
        'selectAllExcept merges exclusions, bumps version and notifies', () {
      final controller = CollectionController<_Row>(keyOf: (row) => row.id)
        ..addAll([_row('r0'), _row('draft-1'), _row('srv-1')]);
      addTearDown(controller.dispose);

      controller.selection.selectAllExcept(except: ['draft-1', 'srv-1']);
      final beforeVersion = controller.selection.version;
      var notified = 0;
      controller.selection.addChangeListener(() => notified++);

      expect(controller.rekey('draft-1', _row('srv-1')), isTrue);
      expect(controller.selection.version, greaterThan(beforeVersion));
      expect(notified, 1);
      expect(controller.selection.excludedKeys(), {'srv-1'});
      expect(controller.selection.selectedCount(total: 2), 1);
    });

    test('rekeying an excluded key in held selectAll() bumps version and '
        'notifies SelectionManager listeners', () {
      final controller = CollectionController<_Row>(keyOf: (row) => row.id)
        ..addAll([_row('r0'), _row('draft-1')])
        ..selectAll();
      addTearDown(controller.dispose);

      controller.selection.select('draft-1', state: Tristate.no);
      final beforeVersion = controller.selection.version;
      var notified = 0;
      controller.selection.addChangeListener(() => notified++);

      expect(controller.rekey('draft-1', _row('srv-1')), isTrue);
      expect(controller.selection.version, greaterThan(beforeVersion));
      expect(notified, 1);
      expect(controller.selection.isSelected('r0'), isTrue);
      expect(controller.selection.isSelected('srv-1'), isFalse);
      expect(controller.selection.count, 1);
    });

    test('rekeying an unselected item in normal (non-inverted) mode does not '
        'bump version or notify SelectionManager listeners', () {
      final controller = CollectionController<_Row>(keyOf: (row) => row.id)
        ..addAll([_row('r0'), _row('draft-1')]);
      addTearDown(controller.dispose);

      controller.selection.select('r0');
      final beforeVersion = controller.selection.version;
      var notified = 0;
      controller.selection.addChangeListener(() => notified++);

      expect(controller.rekey('draft-1', _row('srv-1')), isTrue);
      expect(controller.selection.version, beforeVersion);
      expect(notified, 0);
      expect(controller.selection.selectedKeys(), {'r0'});
    });
  });

  group(
    'Round-11 Blocker: shared SelectionManager foreign held-scope rekey',
    () {
      for (final aKeys in [
        ['a1'],
        ['a1', 'a2'],
        ['a1', 'a2', 'a3'],
      ]) {
        test('foreign controller rekey leaves held selectAll scope untouched '
            'for ${aKeys.length} item(s)', () {
          final selection = SelectionManager();
          addTearDown(selection.dispose);
          final a = CollectionController<_Row>(
            keyOf: (row) => row.id,
            selection: selection,
          )..addAll([for (final id in aKeys) _row(id)]);
          final b =
              CollectionController<_Row>(
                keyOf: (row) => row.id,
                selection: selection,
              )..addAll([
                _row('draft-1'),
                _row('draft-2'),
                _row('draft-3'),
                _row('draft-4'),
              ]);
          addTearDown(a.dispose);
          addTearDown(b.dispose);

          a.selectAll(scope: 'tabA');
          final versionBefore = selection.version;
          var notified = 0;
          selection.addChangeListener(() => notified++);

          for (var i = 1; i <= 4; i++) {
            expect(b.rekey('draft-$i', _row('srv-$i')), isTrue);
            expect(selection.countAllIn(scope: 'tabA'), aKeys.length);
            expect(selection.allSelectedIn(scope: 'tabA'), aKeys.toSet());
            expect(a.keysLeftOut(scope: 'tabA'), isEmpty);
            expect(selection.isSelected('srv-$i', scope: 'tabA'), isFalse);
            expect(selection.version, versionBefore);
            expect(notified, 0);
          }
        });
      }

      test('foreign controller rekey of a key deselected in another '
          "controller's held selectAll scope keeps it deselected", () {
        final selection = SelectionManager();
        addTearDown(selection.dispose);
        final a = CollectionController<_Row>(
          keyOf: (row) => row.id,
          selection: selection,
        )..addAll([_row('a1'), _row('shared')]);
        final b = CollectionController<_Row>(
          keyOf: (row) => row.id,
          selection: selection,
        )..addAll([_row('shared')]);
        addTearDown(a.dispose);
        addTearDown(b.dispose);

        a.selectAll(scope: 'tabA');
        selection.select('shared', scope: 'tabA', state: Tristate.no);
        final versionBefore = selection.version;
        var notified = 0;
        selection.addChangeListener(() => notified++);

        expect(b.rekey('shared', _row('srv-shared')), isTrue);

        expect(selection.isSelected('shared', scope: 'tabA'), isFalse);
        expect(selection.isSelected('srv-shared', scope: 'tabA'), isFalse);
        expect(selection.isSelected('a1', scope: 'tabA'), isTrue);
        expect(selection.countAllIn(scope: 'tabA'), 1);
        expect(selection.allSelectedIn(scope: 'tabA'), {'a1'});
        expect(a.keysLeftOut(scope: 'tabA'), {'shared'});
        expect(selection.version, versionBefore);
        expect(notified, 0);
      });

      test(
        'foreign controller rekey updates its own normal and query-inverted '
        "scopes while leaving another controller's held scope untouched",
        () {
          final selection = SelectionManager();
          addTearDown(selection.dispose);
          final a = CollectionController<_Row>(
            keyOf: (row) => row.id,
            selection: selection,
          )..addAll([_row('a1'), _row('a2')]);
          final b = CollectionController<_Row>(
            keyOf: (row) => row.id,
            selection: selection,
          )..addAll([_row('draft-1'), _row('b2')]);
          addTearDown(a.dispose);
          addTearDown(b.dispose);

          a.selectAll(scope: 'tabA');
          selection
            ..select('draft-1', scope: 'tabB')
            ..selectAllExcept(except: ['draft-1'], scope: 'query');
          final versionBefore = selection.version;
          var notified = 0;
          selection.addChangeListener(() => notified++);

          expect(b.rekey('draft-1', _row('srv-1')), isTrue);

          expect(selection.allSelectedIn(scope: 'tabA'), {'a1', 'a2'});
          expect(selection.countAllIn(scope: 'tabA'), 2);
          expect(a.keysLeftOut(scope: 'tabA'), isEmpty);
          expect(selection.allSelectedIn(scope: 'tabB'), {'srv-1'});
          expect(selection.excludedKeys(scope: 'query'), {'srv-1'});
          expect(selection.version, greaterThan(versionBefore));
          expect(notified, 1);
        },
      );

      test(
        'owning controller rekeying selected and excluded keys in held '
        'selectAll() still updates selection, bumps version, and notifies',
        () {
          final selection = SelectionManager();
          addTearDown(selection.dispose);
          final a = CollectionController<_Row>(
            keyOf: (row) => row.id,
            selection: selection,
          )..addAll([_row('a1'), _row('sel-draft'), _row('excl-draft')]);
          final b = CollectionController<_Row>(
            keyOf: (row) => row.id,
            selection: selection,
          )..addAll([_row('b1')]);
          addTearDown(a.dispose);
          addTearDown(b.dispose);

          a.selectAll();
          b.selectAll(scope: 'tabB');
          selection.select('excl-draft', state: Tristate.no);

          var notified = 0;
          selection.addChangeListener(() => notified++);

          final v1 = selection.version;
          expect(a.rekey('sel-draft', _row('sel-srv')), isTrue);
          expect(selection.version, greaterThan(v1));
          expect(notified, 1);
          expect(selection.allSelectedIn(), {'a1', 'sel-srv'});
          expect(selection.countAllIn(), 2);
          expect(a.keysLeftOut(), {'excl-draft'});
          expect(selection.allSelectedIn(scope: 'tabB'), {'b1'});
          expect(b.keysLeftOut(scope: 'tabB'), isEmpty);

          final v2 = selection.version;
          expect(a.rekey('excl-draft', _row('excl-srv')), isTrue);
          expect(selection.version, greaterThan(v2));
          expect(notified, 2);
          expect(selection.allSelectedIn(), {'a1', 'sel-srv'});
          expect(selection.countAllIn(), 2);
          expect(a.keysLeftOut(), {'excl-srv'});
          expect(selection.isSelected('excl-srv'), isFalse);
          expect(selection.allSelectedIn(scope: 'tabB'), {'b1'});
          expect(b.keysLeftOut(scope: 'tabB'), isEmpty);
        },
      );
    },
  );

  group(
    'Round-12 Blocker 1: rekey lifecycle guard and foreign held scopes',
    () {
      for (final aKeys in [
        ['a1'],
        ['a1', 'a2'],
      ]) {
        for (final hasNew in [false, true]) {
          test('foreign controller rekey onto key selected in another '
              "controller's held selectAll scope leaves it untouched "
              '(${aKeys.length} item(s), hasNew: $hasNew)', () {
            final selection = SelectionManager();
            addTearDown(selection.dispose);
            final a = CollectionController<_Row>(
              keyOf: (row) => row.id,
              selection: selection,
            )..addAll([for (final id in aKeys) _row(id)]);
            final b = CollectionController<_Row>(
              keyOf: (row) => row.id,
              selection: selection,
            )..addAll([_row('draft-1'), if (hasNew) _row('a1')]);
            addTearDown(a.dispose);
            addTearDown(b.dispose);

            a.selectAll(scope: 'tabA');
            final versionBefore = selection.version;
            var selectionNotified = 0;
            var aNotified = 0;
            selection.addChangeListener(() => selectionNotified++);
            a.addChangeListener(() => aNotified++);

            expect(b.rekey('draft-1', _row('a1', cat: 2)), isTrue);

            expect(selection.isSelected('a1', scope: 'tabA'), isTrue);
            expect(a.keysLeftOut(scope: 'tabA'), isEmpty);
            expect(selection.countAllIn(scope: 'tabA'), aKeys.length);
            expect(selection.allSelectedIn(scope: 'tabA'), aKeys.toSet());
            expect(selection.version, versionBefore);
            expect(selectionNotified, 0);
            expect(aNotified, 0);
          });
        }
      }

      for (final aKeys in [
        ['shared'],
        ['a1', 'shared'],
      ]) {
        test('foreign controller rekey of key shared and selected in another '
            "controller's held selectAll scope leaves it untouched "
            '(${aKeys.length} item(s))', () {
          final selection = SelectionManager();
          addTearDown(selection.dispose);
          final a = CollectionController<_Row>(
            keyOf: (row) => row.id,
            selection: selection,
          )..addAll([for (final id in aKeys) _row(id)]);
          final b = CollectionController<_Row>(
            keyOf: (row) => row.id,
            selection: selection,
          )..addAll([_row('shared')]);
          addTearDown(a.dispose);
          addTearDown(b.dispose);

          a.selectAll(scope: 'tabA');
          final versionBefore = selection.version;
          var selectionNotified = 0;
          var aNotified = 0;
          selection.addChangeListener(() => selectionNotified++);
          a.addChangeListener(() => aNotified++);

          expect(b.rekey('shared', _row('srv-shared')), isTrue);

          expect(selection.isSelected('shared', scope: 'tabA'), isTrue);
          expect(selection.isSelected('srv-shared', scope: 'tabA'), isFalse);
          expect(a.keysLeftOut(scope: 'tabA'), isEmpty);
          expect(selection.countAllIn(scope: 'tabA'), aKeys.length);
          expect(selection.allSelectedIn(scope: 'tabA'), aKeys.toSet());
          expect(selection.version, versionBefore);
          expect(selectionNotified, 0);
          expect(aNotified, 0);
        });
      }

      test('foreign controller rekey with kept item in foreign held scope '
          'leaves kept item and foreign scope untouched', () {
        final selection = SelectionManager();
        addTearDown(selection.dispose);
        final aRow = _row('a1', cat: 1);
        final a = CollectionController<_Row>(
          keyOf: (row) => row.id,
          selection: selection,
        )..addAll([aRow, _row('a2')]);
        final b = CollectionController<_Row>(
          keyOf: (row) => row.id,
          selection: selection,
        )..addAll([_row('draft-1')]);
        addTearDown(a.dispose);
        addTearDown(b.dispose);

        a.selectAll(scope: 'tabA');
        selection.select('a1', item: aRow, scope: 'tabA', state: Tristate.yes);
        final versionBefore = selection.version;
        var notified = 0;
        selection.addChangeListener(() => notified++);

        expect(b.rekey('draft-1', _row('a1', cat: 2)), isTrue);

        expect(selection.itemOf('a1'), aRow);
        expect(selection.allSelectedIn(scope: 'tabA'), {'a1', 'a2'});
        expect(a.keysLeftOut(scope: 'tabA'), isEmpty);
        expect(selection.version, versionBefore);
        expect(notified, 0);
      });

      test('foreign controller rekey on non-patchable (_commitItems) path '
          'keeps foreign held scope untouched and bumps version once for own '
          'held scope', () {
        final selection = SelectionManager();
        addTearDown(selection.dispose);
        final a = CollectionController<_Row>(
          keyOf: (row) => row.id,
          selection: selection,
        )..addAll([_row('a1'), _row('shared')]);
        final sort = SortManager<_Row>(
          options: [
            ValueSortOption<_Row, String>(
              id: 'id',
              sortIdentifier: (row) => row.id,
              source: TransformSource.remote,
            ),
          ],
        )..setSortOrder(SortOrder.ascending);
        addTearDown(sort.dispose);
        final b = CollectionController<_Row>(
          keyOf: (row) => row.id,
          sort: sort,
          selection: selection,
        )..addAll([_row('shared'), _row('b2')]);
        addTearDown(a.dispose);
        addTearDown(b.dispose);

        a.selectAll(scope: 'tabA');
        b.selectAll(scope: 'tabB');
        final versionBefore = selection.version;
        var notified = 0;
        selection.addChangeListener(() => notified++);

        expect(b.rekey('shared', _row('srv-shared')), isTrue);

        expect(selection.allSelectedIn(scope: 'tabA'), {'a1', 'shared'});
        expect(a.keysLeftOut(scope: 'tabA'), isEmpty);
        expect(selection.allSelectedIn(scope: 'tabB'), {'srv-shared', 'b2'});
        expect(b.keysLeftOut(scope: 'tabB'), isEmpty);
        expect(selection.version, versionBefore + 1);
        expect(notified, 1);
      });

      test('single controller rekey (hasNew: false) emits no corrupted '
          'mid-rekey or duplicate notification in selectAllExcept', () {
        final c = CollectionController<_Row>(keyOf: (row) => row.id)
          ..addAll([_row('r0'), _row('draft-1')]);
        addTearDown(c.dispose);

        c.selection.selectAllExcept(except: ['draft-1', 'srv-1']);
        final beforeVersion = c.selection.version;
        final observed = <(Set<String>, bool, bool)>[];
        c.selection.addChangeListener(() {
          observed.add((
            c.selection.excludedKeys(),
            c.containsKey('draft-1'),
            c.containsKey('srv-1'),
          ));
        });

        expect(c.rekey('draft-1', _row('srv-1')), isTrue);

        expect(observed, hasLength(1));
        expect(observed.single.$1, {'srv-1'});
        expect(observed.single.$2, isFalse);
        expect(observed.single.$3, isTrue);
        expect(c.selection.version, beforeVersion + 1);
        expect(c.selection.excludedKeys(), {'srv-1'});
        expect(c.selection.isSelected('draft-1'), isTrue);
        expect(c.selection.isSelected('srv-1'), isFalse);
        expect(c.selection.selectedCount(total: 2), 1);
      });

      test('single controller rekey (hasNew: false) emits no corrupted '
          'mid-rekey or duplicate notification in normal scope', () {
        final c1 = CollectionController<_Row>(keyOf: (row) => row.id)
          ..addAll([_row('r0'), _row('draft-1')]);
        addTearDown(c1.dispose);
        c1.selection.select('srv-1');
        final v1 = c1.selection.version;
        final observed1 = <Set<String>>[];
        c1.selection.addChangeListener(() {
          observed1.add(c1.selection.allSelectedIn());
        });

        expect(c1.rekey('draft-1', _row('srv-1')), isTrue);

        expect(observed1.length, lessThanOrEqualTo(1));
        expect(observed1, isEmpty);
        expect(c1.selection.version, v1);
        expect(c1.selection.selectedKeys(), {'srv-1'});

        final c2 = CollectionController<_Row>(keyOf: (row) => row.id)
          ..addAll([_row('r0'), _row('draft-1')]);
        addTearDown(c2.dispose);
        c2.selection.select('draft-1');
        final v2 = c2.selection.version;
        final observed2 = <(Set<String>, bool, bool)>[];
        c2.selection.addChangeListener(() {
          observed2.add((
            c2.selection.allSelectedIn(),
            c2.containsKey('draft-1'),
            c2.containsKey('srv-1'),
          ));
        });

        expect(c2.rekey('draft-1', _row('srv-1')), isTrue);

        expect(observed2, hasLength(1));
        expect(observed2.single.$1, {'srv-1'});
        expect(observed2.single.$2, isFalse);
        expect(observed2.single.$3, isTrue);
        expect(c2.selection.version, v2 + 1);
        expect(c2.selection.selectedKeys(), {'srv-1'});
      });

      test('single controller rekey of sole selected item in held selectAll '
          'preserves held scope without mid-rekey scope wipe', () {
        final c = CollectionController<_Row>(keyOf: (row) => row.id)
          ..addAll([_row('r0'), _row('draft-1')])
          ..selectAll();
        addTearDown(c.dispose);
        c.selection.select('r0', state: Tristate.no);
        final beforeVersion = c.selection.version;
        final observed = <(Set<String>, Set<String>?)>[];
        c.selection.addChangeListener(() {
          observed.add((c.selection.allSelectedIn(), c.keysLeftOut()));
        });

        expect(c.rekey('draft-1', _row('srv-1')), isTrue);

        expect(observed, hasLength(1));
        expect(observed.single.$1, {'srv-1'});
        expect(observed.single.$2, {'r0'});
        expect(c.selection.version, beforeVersion + 1);
        expect(c.keysLeftOut(), {'r0'});
        expect(c.selection.allSelectedIn(), {'srv-1'});
        expect(c.selection.countAllIn(), 1);
      });

      group('single controller hasNew: true collision matrix', () {
        for (final (oldSelected, newSelected) in const [
          (false, false),
          (true, false),
          (false, true),
          (true, true),
        ]) {
          final expectSelected = oldSelected || newSelected;

          test('normal scope (oldSelected: $oldSelected, '
              'newSelected: $newSelected)', () {
            final c = CollectionController<_Row>(keyOf: (row) => row.id)
              ..addAll([_row('r0'), _row('draft-1'), _row('srv-1')]);
            addTearDown(c.dispose);
            c.selection.select('r0');
            if (oldSelected) c.selection.select('draft-1');
            if (newSelected) c.selection.select('srv-1');

            final observed = <(Set<String>, bool, bool)>[];
            c.selection.addChangeListener(() {
              observed.add((
                c.selection.allSelectedIn(),
                c.containsKey('draft-1'),
                c.containsKey('srv-1'),
              ));
            });

            expect(c.rekey('draft-1', _row('srv-1', cat: 2)), isTrue);

            final expectedKeys = {'r0', if (expectSelected) 'srv-1'};
            expect(c.selection.allSelectedIn(), expectedKeys);
            expect(c.selection.isSelected('draft-1'), isFalse);
            expect(c.selection.isSelected('srv-1'), expectSelected);
            expect(observed.length, lessThanOrEqualTo(1));
            for (final (keys, hasDraft, hasSrv) in observed) {
              expect(keys, expectedKeys);
              expect(hasDraft, isFalse);
              expect(hasSrv, isTrue);
            }
          });

          test('own held selectAll scope (oldSelected: $oldSelected, '
              'newSelected: $newSelected)', () {
            final c = CollectionController<_Row>(keyOf: (row) => row.id)
              ..addAll([_row('r0'), _row('draft-1'), _row('srv-1')])
              ..selectAll();
            addTearDown(c.dispose);
            if (!oldSelected) c.selection.select('draft-1', state: Tristate.no);
            if (!newSelected) c.selection.select('srv-1', state: Tristate.no);

            final beforeVersion = c.selection.version;
            final observed = <(Set<String>, Set<String>?)>[];
            c.selection.addChangeListener(() {
              observed.add((c.selection.allSelectedIn(), c.keysLeftOut()));
            });

            expect(c.rekey('draft-1', _row('srv-1', cat: 2)), isTrue);

            final expectedSelected = {'r0', if (expectSelected) 'srv-1'};
            final expectedLeftOut = {if (!expectSelected) 'srv-1'};
            expect(c.selection.allSelectedIn(), expectedSelected);
            expect(c.keysLeftOut(), expectedLeftOut);
            expect(c.selection.countAllIn(), expectedSelected.length);
            expect(c.selection.isSelected('srv-1'), expectSelected);
            expect(c.selection.version, beforeVersion + 1);
            expect(observed, hasLength(1));
            expect(observed.single.$1, expectedSelected);
            expect(observed.single.$2, expectedLeftOut);
          });

          test('selectAllExcept scope (oldSelected: $oldSelected, '
              'newSelected: $newSelected)', () {
            final c = CollectionController<_Row>(keyOf: (row) => row.id)
              ..addAll([_row('r0'), _row('draft-1'), _row('srv-1')]);
            addTearDown(c.dispose);
            c.selection.selectAllExcept(
              except: [
                if (!oldSelected) 'draft-1',
                if (!newSelected) 'srv-1',
              ],
            );

            final observed = <(Set<String>, bool, bool)>[];
            c.selection.addChangeListener(() {
              observed.add((
                c.selection.excludedKeys(),
                c.containsKey('draft-1'),
                c.containsKey('srv-1'),
              ));
            });

            expect(c.rekey('draft-1', _row('srv-1', cat: 2)), isTrue);

            final expectedExcluded = {if (!expectSelected) 'srv-1'};
            expect(c.selection.excludedKeys(), expectedExcluded);
            expect(c.selection.isSelected('srv-1'), expectSelected);
            expect(
              c.selection.selectedCount(total: 2),
              expectSelected ? 2 : 1,
            );
            expect(observed.length, lessThanOrEqualTo(1));
            for (final (excluded, hasDraft, hasSrv) in observed) {
              expect(excluded, expectedExcluded);
              expect(hasDraft, isFalse);
              expect(hasSrv, isTrue);
            }
          });
        }
      });

      test('rekey whose insert is hidden by overlay replays deferred removals '
          'so held and normal scopes stay consistent', () {
        final overlay = _HideKeyOverlay({'srv-1'});
        final c = CollectionController<_Row>(
          keyOf: (row) => row.id,
          overlay: overlay,
        )..addAll([_row('r0'), _row('draft-1')]);
        addTearDown(c.dispose);

        c.selectAll();
        c.selection
          ..select('draft-1', state: Tristate.no)
          ..select('draft-1', scope: 'normal');

        expect(c.rekey('draft-1', _row('srv-1')), isTrue);

        expect(c.containsKey('draft-1'), isFalse);
        expect(c.containsKey('srv-1'), isFalse);
        expect(c.keysLeftOut(), isEmpty);
        expect(c.selection.countAllIn(), 1);
        expect(c.selection.allSelectedIn(), {'r0'});
        expect(c.selection.allSelectedIn(scope: 'normal'), isEmpty);
      });

      test('single controller rekey (hasNew: false) promotes selected key '
          'over excluded target in selectAllExcept in one notification', () {
        final c = CollectionController<_Row>(keyOf: (row) => row.id)
          ..addAll([_row('r0'), _row('draft-1')]);
        addTearDown(c.dispose);

        c.selection.selectAllExcept(except: ['srv-1']);
        final beforeVersion = c.selection.version;
        final observed = <(Set<String>, bool, bool)>[];
        c.selection.addChangeListener(() {
          observed.add((
            c.selection.excludedKeys(),
            c.containsKey('draft-1'),
            c.containsKey('srv-1'),
          ));
        });

        expect(c.rekey('draft-1', _row('srv-1')), isTrue);

        expect(observed, hasLength(1));
        expect(observed.single.$1, isEmpty);
        expect(observed.single.$2, isFalse);
        expect(observed.single.$3, isTrue);
        expect(c.selection.version, beforeVersion + 1);
        expect(c.selection.excludedKeys(), isEmpty);
        expect(c.selection.isSelected('srv-1'), isTrue);
        expect(c.selection.selectedCount(total: 2), 2);
      });

      test('rekey whose insert throws unwinds rekey guard and replays deferred '
          'removals', () {
        final sort = SortManager<_Row>(
          options: [
            ValueSortOption<_Row, String>(
              id: 'id',
              sortIdentifier: (row) => row.id == 'srv-1'
                  ? throw StateError('insert failed')
                  : row.id,
            ),
          ],
        )..setSortOrder(SortOrder.ascending);
        addTearDown(sort.dispose);
        final c = CollectionController<_Row>(
          keyOf: (row) => row.id,
          sort: sort,
        )..addAll([_row('r0'), _row('draft-1')]);
        addTearDown(c.dispose);

        c.selectAll();
        c.selection
          ..select('draft-1', state: Tristate.no)
          ..select('draft-1', scope: 'normal');
        expect(c.keysLeftOut(), {'draft-1'});

        expect(() => c.rekey('draft-1', _row('srv-1')), throwsStateError);

        expect(c.containsKey('draft-1'), isFalse);
        expect(c.keysLeftOut(), isEmpty);
        expect(c.selection.countAllIn(), 1);
        expect(c.selection.allSelectedIn(), {'r0'});
        expect(c.selection.allSelectedIn(scope: 'normal'), isEmpty);

        // Guard was popped cleanly, so subsequent mutations behave normally.
        c.remove('r0');
        expect(c.selection.isEmpty, isTrue);
      });
    },
  );
}

final class _HideKeyOverlay implements CollectionOverlay<_Row> {
  _HideKeyOverlay(this.hidden);

  final Set<String> hidden;

  @override
  bool get isEmpty => hidden.isEmpty;

  @override
  Map<String, _Row> lay(Map<String, _Row> items, {required bool replaces}) => {
    for (final entry in items.entries)
      if (!hidden.contains(entry.key)) entry.key: entry.value,
  };

  @override
  void removed(Iterable<String> keys) {}

  @override
  void Function(void Function() store) startLoad() =>
      (store) => store();
}
