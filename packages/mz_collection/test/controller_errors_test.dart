// Contract errors of CollectionController leave the collection unchanged.
import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

typedef _R = ({String id, int n});

void main() {
  CollectionController<_R> make() {
    final controller = CollectionController<_R>(keyOf: (r) => r.id)
      ..addAll([(id: 'a', n: 1), (id: 'b', n: 2)]);
    addTearDown(controller.dispose);
    return controller;
  }

  List<String> ids(CollectionController<_R> c) => [
    for (final r in c.sourceItems) r.id,
  ];

  test('a page size below one is rejected', () {
    expect(
      () => CollectionController<_R>(keyOf: (r) => r.id, defaultPageSize: 0),
      throwsArgumentError,
    );
  });

  test('out-of-range indices throw and change nothing', () {
    final controller = make();
    expect(() => controller.insert(3, (id: 'c', n: 3)), throwsRangeError);
    expect(() => controller.move(0, 2), throwsRangeError);
    expect(() => controller.move(-1, 0), throwsRangeError);
    expect(ids(controller), ['a', 'b']);
  });

  test('an updater or predicate that edits the collection is rejected', () {
    final controller = make();
    expect(
      () => controller.update('a', (r) {
        controller.add((id: 'z', n: 0));
        return (id: 'a', n: 9);
      }),
      throwsStateError,
    );
    // The nested edit stands; the rejected update does not.
    expect(ids(controller), ['a', 'b', 'z']);
    expect(controller['a']!.n, 1);
    expect(
      () => controller.removeWhere((r) {
        if (r.id == 'a') controller.remove('z');
        return true;
      }),
      throwsStateError,
    );
    expect(ids(controller), ['a', 'b']);
  });

  test('a throwing keyOf admits nothing', () {
    var fail = false;
    final controller = CollectionController<_R>(
      keyOf: (r) => fail && r.id == 'bad' ? throw StateError('no key') : r.id,
    )..add((id: 'a', n: 1));
    addTearDown(controller.dispose);
    fail = true;
    expect(
      () => controller.addAll([(id: 'c', n: 3), (id: 'bad', n: 0)]),
      throwsStateError,
    );
    expect(ids(controller), ['a']);
    expect(controller.containsKey('c'), isFalse);
  });

  test('a failed load reports the error and a retry succeeds', () async {
    var attempts = 0;
    final controller = CollectionController<_R>(
      keyOf: (r) => r.id,
      dataLoader: (request) async {
        if (++attempts == 1) throw StateError('offline');
        return const PageResponse(
          items: [(id: 'a', n: 1)],
          nextToken: PageToken.end,
        );
      },
    );
    addTearDown(controller.dispose);
    await expectLater(controller.load(), throwsStateError);
    final edge = PaginationEdge.trailing.id;
    expect(controller.pagination.getError(edge), isA<StateError>());
    expect(controller.length, 0);
    await controller.load();
    expect(controller.pagination.getError(edge), isNull);
    expect(controller.length, 1);
    expect(controller.pagination.canLoad(edge), isFalse);
  });

  test('a loader that throws synchronously fails the load', () async {
    final controller = CollectionController<_R>(
      keyOf: (r) => r.id,
      dataLoader: (request) => throw ArgumentError('bad request'),
    );
    addTearDown(controller.dispose);
    await expectLater(controller.load(), throwsArgumentError);
    expect(controller.length, 0);
  });
}
