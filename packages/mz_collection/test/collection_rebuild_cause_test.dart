// Every notification says what happened: a rebuild carries its cause
// (CollectionRebuilt.cause), and an insertion that ends a move says so
// (CollectionItemInserted.isNew), so a listener tells rows that arrived
// from rows that moved, and an expansion from a sort, without guessing.

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

typedef _R = ({String id, String dept, int n, String? parent});

_R _r(String id, {String dept = '', int n = 0, String? parent}) =>
    (id: id, dept: dept, n: n, parent: parent);

final _byN = ValueSortOption<_R, int>(id: 'n', sortIdentifier: (r) => r.n);

final _byDept = GroupOption<_R, String>(
  id: 'dept',
  valueBuilder: (r) => r.dept,
);

class _Fx {
  _Fx({bool sorted = false, bool grouped = false, bool tree = false}) {
    sort = SortManager<_R>();
    if (sorted) sort.setCurrent(_byN);
    filter = FilterManager<_R>(
      filters: [Filter<_R, int>(id: 'min', test: (r, v) => r.n >= v)],
    );
    group = GroupManager<_R>(options: grouped ? [_byDept] : const []);
    controller = CollectionController<_R>(
      keyOf: (r) => r.id,
      parentKeyOf: tree ? (r) => r.parent : null,
      sort: sort,
      filter: filter,
      group: tree ? null : group,
    );
    controller.addChangeListener(() => seen.add(controller.changes));
  }

  late final SortManager<_R> sort;
  late final FilterManager<_R> filter;
  late final GroupManager<_R> group;
  late final CollectionController<_R> controller;
  final seen = <List<CollectionChange>>[];

  /// The changes of the notifications [change] makes, in order.
  List<CollectionChange> run(void Function() change) {
    seen.clear();
    change();
    expect(seen, isNotEmpty);
    return [for (final changes in seen) ...changes];
  }

  void dispose() {
    controller.dispose();
    sort.close();
    filter.close();
    group.close();
  }
}

/// The causes of the rebuilds in [changes].
Set<CollectionRebuildCause> _causes(List<CollectionChange> changes) => {
  for (final change in changes)
    if (change is CollectionRebuilt) change.cause,
};

List<_R> _items(int count, {String dept = ''}) => [
  for (var i = 0; i < count; i++) _r('$dept$i', dept: dept, n: i * 2),
];

void main() {
  test('a rebuild made outside the controller has no named cause', () {
    expect(const CollectionRebuilt().cause, CollectionRebuildCause.other);
  });

  group('items', () {
    test('many items added at once: added', () {
      final fx = _Fx(sorted: true);
      addTearDown(fx.dispose);
      fx.controller.addAll(_items(10));
      final changes = fx.run(
        () => fx.controller.addAll([
          for (var i = 0; i < 40; i++) _r('new$i', n: 2 * i + 1),
        ]),
      );
      expect(_causes(changes), {CollectionRebuildCause.added});
    });

    test('a few items added: insertions, none a move', () {
      final fx = _Fx(sorted: true);
      addTearDown(fx.dispose);
      fx.controller.addAll(_items(10));
      final changes = fx.run(
        () => fx.controller.addAll([_r('a', n: 3), _r('b', n: 7)]),
      );
      final inserted = changes.whereType<CollectionItemInserted>().toList();
      expect(inserted, hasLength(2));
      expect(inserted.every((change) => change.isNew), isTrue);
    });

    test('an update its sort moves: a removal, then a moved insertion', () {
      final fx = _Fx(sorted: true);
      addTearDown(fx.dispose);
      fx.controller.addAll(_items(10));
      final changes = fx.run(
        () => fx.controller.update('2', (r) => _r(r.id, n: 99)),
      );
      expect(changes.first, isA<CollectionItemRemoved>());
      expect(changes.whereType<CollectionItemInserted>().single.isNew, isFalse);
    });

    test('many updates its sort moves: updated', () {
      final fx = _Fx(sorted: true);
      addTearDown(fx.dispose);
      fx.controller.addAll(_items(40));
      final changes = fx.run(
        () => fx.controller.upsertAll([
          for (var i = 0; i < 6; i++) _r('$i', n: 1000 - i),
        ]),
      );
      expect(_causes(changes), {CollectionRebuildCause.updated});
    });

    test('a page of upserts that adds items: added', () {
      final fx = _Fx(sorted: true);
      addTearDown(fx.dispose);
      fx.controller.addAll(_items(10));
      final changes = fx.run(
        () => fx.controller.upsertAll([
          _r('0', n: 1),
          for (var i = 0; i < 30; i++) _r('new$i', n: i),
        ]),
      );
      expect(_causes(changes), {CollectionRebuildCause.added});
    });

    test('many removed: removed', () {
      final fx = _Fx(sorted: true);
      addTearDown(fx.dispose);
      fx.controller.addAll(_items(40));
      final changes = fx.run(
        () => fx.controller.removeAll([for (var i = 0; i < 20; i++) '$i']),
      );
      expect(_causes(changes), {CollectionRebuildCause.removed});
    });

    test('replaced and cleared', () {
      final fx = _Fx();
      addTearDown(fx.dispose);
      fx.controller.addAll(_items(10));
      expect(_causes(fx.run(() => fx.controller.replaceAll(_items(12)))), {
        CollectionRebuildCause.replaced,
      });
      expect(_causes(fx.run(fx.controller.clear)), {
        CollectionRebuildCause.removed,
      });
    });

    test('a source move: moved', () {
      final fx = _Fx();
      addTearDown(fx.dispose);
      fx.controller.addAll(_items(10));
      final changes = fx.run(() => fx.controller.move(0, 5));
      // Patched (a removal, then a moved insertion), or a moved rebuild.
      expect(
        _causes(changes).difference({CollectionRebuildCause.moved}),
        isEmpty,
      );
      expect(
        changes.whereType<CollectionItemInserted>().every((c) => !c.isNew),
        isTrue,
      );
      expect(changes, isNotEmpty);
    });

    test('an add that opens a new group: added', () {
      final fx = _Fx(grouped: true);
      addTearDown(fx.dispose);
      fx.controller.addAll(_items(3, dept: 'A'));
      expect(_causes(fx.run(() => fx.controller.add(_r('B0', dept: 'B')))), {
        CollectionRebuildCause.added,
      });
    });

    test('a remove that empties a group: removed', () {
      final fx = _Fx(grouped: true);
      addTearDown(fx.dispose);
      fx.controller.addAll([..._items(3, dept: 'A'), _r('B0', dept: 'B')]);
      expect(_causes(fx.run(() => fx.controller.remove('B0'))), {
        CollectionRebuildCause.removed,
      });
    });

    test('a tree: a new branch row is added, a re-parent is updated', () {
      final fx = _Fx(tree: true);
      addTearDown(fx.dispose);
      fx.controller.addAll([_r('a'), _r('b')]);
      expect(_causes(fx.run(() => fx.controller.add(_r('a1', parent: 'a')))), {
        CollectionRebuildCause.added,
      });
      expect(
        _causes(
          fx.run(
            () => fx.controller.update('a1', (r) => _r('a1', parent: 'b')),
          ),
        ),
        {CollectionRebuildCause.updated},
      );
    });

    test('a page appended by the loader: added', () async {
      final sort = SortManager<_R>()..setCurrent(_byN);
      var page = 0;
      final controller = CollectionController<_R>(
        keyOf: (r) => r.id,
        sort: sort,
        dataLoader: (request) async {
          final first = page++ * 30;
          return PageResponse(
            items: [for (var i = 0; i < 30; i++) _r('${first + i}', n: -i)],
            nextToken: const PageToken.offset(1),
          );
        },
      );
      addTearDown(() {
        controller.dispose();
        sort.close();
      });
      await controller.load();
      final seen = <List<CollectionChange>>[];
      controller.addChangeListener(() => seen.add(controller.changes));
      await controller.load();
      expect(
        seen.map(_causes).expand((causes) => causes),
        contains(CollectionRebuildCause.added),
      );
      expect(
        seen.map(_causes).expand((causes) => causes),
        isNot(contains(CollectionRebuildCause.replaced)),
      );
    });
  });

  group('query and structure', () {
    test('sort, filter and grouping', () {
      final fx = _Fx(grouped: true);
      addTearDown(fx.dispose);
      fx.controller.addAll([..._items(4, dept: 'A'), ..._items(4, dept: 'B')]);
      expect(_causes(fx.run(() => fx.sort.setCurrent(_byN))), {
        CollectionRebuildCause.sort,
      });
      expect(_causes(fx.run(() => fx.filter['min']!.add(4))), {
        CollectionRebuildCause.filter,
      });
      expect(_causes(fx.run(() => fx.group.setAll(const []))), {
        CollectionRebuildCause.group,
      });
    });

    test('expansion of every group: expansion', () {
      final fx = _Fx(grouped: true);
      addTearDown(fx.dispose);
      fx.controller.addAll([..._items(4, dept: 'A'), ..._items(4, dept: 'B')]);
      expect(
        _causes(fx.run(() => fx.controller.setAllExpanded(expanded: false))),
        {CollectionRebuildCause.expansion},
      );
    });

    test('a restored state: restored', () {
      final fx = _Fx(grouped: true);
      addTearDown(fx.dispose);
      fx.controller.addAll(_items(4, dept: 'A'));
      final snapshot = fx.controller.captureState();
      // The managers it restores report their own changes first.
      expect(
        _causes(fx.run(() => fx.controller.restoreState(snapshot))),
        contains(CollectionRebuildCause.restored),
      );
    });
  });

  test('a sliced rebuild reports the causes it took', () async {
    final sort = SortManager<_R>();
    final filter = FilterManager<_R>(
      filters: [Filter<_R, int>(id: 'min', test: (r, v) => r.n >= v)],
    );
    final controller = CollectionController<_R>(
      keyOf: (r) => r.id,
      sort: sort,
      filter: filter,
      sliceThreshold: 10,
      sliceBudget: Duration.zero,
    )..addAll(_items(50));
    addTearDown(() {
      controller.dispose();
      sort.close();
      filter.close();
    });
    final seen = <List<CollectionChange>>[];
    controller.addChangeListener(() => seen.add(controller.changes));
    sort.setCurrent(_byN);
    filter['min']!.add(4);
    await controller.whenSettled();
    expect(seen.map(_causes).expand((causes) => causes).toSet(), {
      CollectionRebuildCause.sort,
      CollectionRebuildCause.filter,
    });
  });

  group('batches', () {
    test('a batch reports a rebuild per cause it merged', () {
      final fx = _Fx(sorted: true, grouped: true);
      addTearDown(fx.dispose);
      fx.controller.addAll([..._items(4, dept: 'A'), ..._items(4, dept: 'B')]);
      final changes = fx.run(
        () => fx.controller.batch(() {
          fx.controller.setAllExpanded(expanded: false);
          fx.controller.add(_r('A9', dept: 'A', n: 1));
        }),
      );
      expect(_causes(changes), {
        CollectionRebuildCause.expansion,
        CollectionRebuildCause.added,
      });
    });

    test('a batch of moves keeps a move a move', () {
      final fx = _Fx(sorted: true);
      addTearDown(fx.dispose);
      fx.controller.addAll(_items(40));
      final changes = fx.run(
        () => fx.controller.batch(() {
          fx.controller.update('2', (r) => _r(r.id, n: 99));
          fx.controller.update('3', (r) => _r(r.id, n: 101));
        }),
      );
      expect(_causes(changes), isEmpty);
      expect(
        changes.whereType<CollectionItemInserted>().every((c) => !c.isNew),
        isTrue,
      );
    });

    test('a batch that must rebuild after moves reports them as updated', () {
      final fx = _Fx(sorted: true, grouped: true);
      addTearDown(fx.dispose);
      fx.controller.addAll([
        ..._items(10, dept: 'A'),
        ..._items(10, dept: 'B'),
      ]);
      final changes = fx.run(
        () => fx.controller.batch(() {
          fx.controller.update('A2', (r) => _r(r.id, dept: 'A', n: 99));
          fx.controller.setExpanded('dept:B', expanded: false);
        }),
      );
      expect(_causes(changes), {
        CollectionRebuildCause.updated,
        CollectionRebuildCause.expansion,
      });
    });
  });
}
