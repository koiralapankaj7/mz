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

/// A selection as plain sets of keys, beside the one of a collection.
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
    )..addAll(_rows(0, 8));
    _next = 8;
  }

  final Random random;
  final bool grouped;
  final GroupManager<_Row>? group;
  final cat = Filter<_Row, int>(id: 'cat', test: (row, v) => row.cat != v);
  late final filter = FilterManager<_Row>(filters: [cat]);
  late final CollectionController<_Row> controller;
  late int _next;

  /// The selected keys of each scope.
  final Map<Object?, Set<String>> ticks = {null: {}, 'tab': {}};

  /// The keys selected together with their item, or kept with it.
  final Set<String> own = {};

  SelectionManager get selection => controller.selection;

  Set<String> get held => {for (final row in controller.sourceItems) row.id};

  void dispose() {
    controller.dispose();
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

  void _gone(Iterable<String> keys, {bool deleted = true}) {
    for (final keysOfScope in ticks.values) {
      keysOfScope.removeWhere(
        (key) => keys.contains(key) && (deleted || !own.contains(key)),
      );
    }
  }

  String step() {
    final scope = random.nextInt(3) == 0 ? 'tab' : null;
    final mine = ticks[scope]!;
    switch (random.nextInt(18)) {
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
        _gone([key]);
        return 'remove $key';
      case 12:
        final keys = {_key(), _key()};
        final row = _fresh();
        random.nextBool()
            ? controller.applyDiff(upserts: [row], removals: keys)
            : controller.removeAll(keys);
        _gone(keys);
        return 'remove $keys';
      case 13 || 14:
        final keep = random.nextBool();
        final before = held;
        final next = [
          for (final row in controller.sourceItems)
            if (random.nextInt(4) > 0) row,
          _fresh(),
          if (random.nextBool()) _row(_key()),
        ];
        controller.replaceAll(next, keepSelection: keep);
        final missing = before.difference(held);
        if (keep) {
          own.addAll([
            for (final key in missing)
              if (ticks.values.any((keys) => keys.contains(key))) key,
          ]);
        }
        _gone(missing, deleted: false);
        return 'replaced${keep ? ', ticks kept' : ''}: $held';
      case 15 || 16:
        final value = random.nextInt(3);
        cat.contains(value) ? cat.remove(value) : cat.add(value);
        return 'filter ${cat.values}';
      default:
        final state = controller.captureState();
        selection.clearAll();
        own.clear();
        controller.restoreState(state);
        ticks[null]!.retainAll(held);
        ticks['tab']!.clear();
        return 'saved and restored';
    }
  }

  void check(String log) {
    own.removeWhere((key) => !ticks.values.any((keys) => keys.contains(key)));
    for (final MapEntry(key: scope, value: keys) in ticks.entries) {
      expect(selection.allSelectedIn(scope: scope), keys, reason: log);
      expect(selection.selectedKeys(scope: scope), hasLength(keys.length));
      expect(selection.countAllIn(scope: scope), keys.length, reason: log);
      expect(selection.isInverted(scope: scope), isFalse);
      final all = {for (var i = 0; i < _next + 2; i++) 'r$i'};
      expect(selection.selectedIn(all, scope: scope), keys, reason: log);
      if (controller.keysLeftOut(scope: scope) case final left?) {
        expect(left, held.difference(keys), reason: '$log\nleft out');
      }
    }
    for (var i = 0; i < _next; i++) {
      final item = selection.itemOf('r$i');
      expect(item != null, own.contains('r$i'), reason: '$log\nitem of r$i');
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
}
