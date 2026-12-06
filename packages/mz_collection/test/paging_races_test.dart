// Regressions found by paging_race_fuzz_test.dart.
import 'dart:async';

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

typedef _R = ({String id, int cat, String? parent});

_R _row(String id, {int cat = 0, String? parent}) =>
    (id: id, cat: cat, parent: parent);

/// A loader whose answers the test sends one by one.
class _Server {
  final calls = <(PageRequest, Completer<PageResponse<_R>>)>[];

  Future<PageResponse<_R>> load(PageRequest request) {
    final completer = Completer<PageResponse<_R>>();
    calls.add((request, completer));
    return completer.future;
  }

  PageRequest get lastRequest => calls.last.$1;

  /// Answers the oldest request; every top-level row may have children.
  void answer(List<_R> items, {PageToken? next}) {
    final (_, completer) = calls.removeAt(0);
    completer.complete(
      PageResponse(
        items: items,
        nextToken: next ?? PageToken.end,
        childHints: {
          for (final item in items)
            if (item.parent == null) item.id: true,
        },
      ),
    );
  }

  void fail() {
    final (_, completer) = calls.removeAt(0);
    completer.completeError(StateError('server down'));
  }
}

Future<void> _flush() => Future<void>.delayed(Duration.zero);

List<String> _ids(CollectionController<_R> c) => [
  for (final r in c.sourceItems) r.id,
];

void main() {
  test('a failed refresh started by a remote filter change is not an '
      'uncaught error', () async {
    final server = _Server();
    final cat = Filter<_R, int>(
      id: 'cat',
      test: (r, v) => r.cat == v,
      source: TransformSource.remote,
    );
    final controller = CollectionController<_R>(
      keyOf: (r) => r.id,
      filter: FilterManager(filters: [cat]),
      dataLoader: server.load,
    );
    addTearDown(controller.dispose);
    cat.add(1);
    await _flush();
    server.fail();
    await _flush();
    expect(controller.pagination.hasError('trailing'), isTrue);
  });

  test('a failed refresh started by a remote sort change is not an '
      'uncaught error', () async {
    final server = _Server();
    final sort = ValueSortOption<_R, int>(
      id: 'cat',
      sortIdentifier: (r) => r.cat,
      source: TransformSource.remote,
    );
    final controller = CollectionController<_R>(
      keyOf: (r) => r.id,
      sort: SortManager(options: [sort]),
      dataLoader: server.load,
    );
    addTearDown(controller.dispose);
    sort.sortOrder = SortOrder.descending;
    await _flush();
    server.fail();
    await _flush();
    expect(controller.pagination.hasError('trailing'), isTrue);
  });

  // A listener of the paging never sees the edge reset and idle in the
  // middle of a refresh: one that loads the first page when nothing loads
  // (a view) would ask for a page the refresh already asks for, and,
  // running after the refresh's page landed, load the second.
  test(
    'a refresh tells the paging once, with its first page loading',
    () async {
      final server = _Server();
      final controller = CollectionController<_R>(
        keyOf: (r) => r.id,
        dataLoader: server.load,
        defaultPageSize: 2,
      );
      addTearDown(controller.dispose);
      unawaited(controller.load());
      server.answer([_row('a'), _row('b')], next: const OffsetToken(2));
      await _flush();
      final seen = <bool>[];
      void listener() =>
          seen.add(controller.pagination.isLoading(PaginationEdge.trailing.id));
      controller.pagination.addChangeListener(listener);
      addTearDown(() => controller.pagination.removeChangeListener(listener));
      unawaited(controller.refresh());
      expect(seen, [true]);
      server.answer([_row('c'), _row('d')], next: const OffsetToken(2));
      await _flush();
      expect(_ids(controller), ['c', 'd']);
      expect(seen.last, isFalse);
    },
  );

  test('load after a failed refresh replaces the stale rows', () async {
    final server = _Server();
    final controller = CollectionController<_R>(
      keyOf: (r) => r.id,
      dataLoader: server.load,
      defaultPageSize: 2,
    );
    addTearDown(controller.dispose);
    unawaited(controller.load());
    server.answer([_row('a'), _row('b')], next: const OffsetToken(2));
    await _flush();
    final refreshed = controller.refresh();
    server.fail();
    await expectLater(refreshed, throwsStateError);
    unawaited(controller.load());
    expect(server.lastRequest.token, PageToken.empty);
    server.answer([_row('c'), _row('d')], next: const OffsetToken(2));
    await _flush();
    expect(_ids(controller), ['c', 'd']);
  });

  test('a leading load after a failed refresh replaces the stale rows, '
      'and the trailing first page then extends it', () async {
    final server = _Server();
    final controller = CollectionController<_R>(
      keyOf: (r) => r.id,
      dataLoader: server.load,
      defaultPageSize: 2,
    );
    addTearDown(controller.dispose);
    unawaited(controller.load());
    server.answer([_row('a'), _row('b')], next: const OffsetToken(2));
    await _flush();
    final refreshed = controller.refresh();
    server.fail();
    await expectLater(refreshed, throwsStateError);
    unawaited(controller.load(edge: PaginationEdge.leading));
    unawaited(controller.load());
    // The leading page lands first and replaces the stale rows ...
    server.answer([_row('x'), _row('y')], next: const OffsetToken(1));
    await _flush();
    expect(_ids(controller), ['x', 'y']);
    // ... and the trailing first page extends it instead of dropping it.
    server.answer([_row('c'), _row('d')], next: const OffsetToken(5));
    await _flush();
    expect(_ids(controller), ['x', 'y', 'c', 'd']);
  });

  test('restoring a reset edge resets the other edge too', () async {
    final server = _Server();
    final controller = CollectionController<_R>(
      keyOf: (r) => r.id,
      dataLoader: server.load,
      defaultPageSize: 2,
    );
    addTearDown(controller.dispose);
    unawaited(controller.load());
    server.answer([_row('c'), _row('d')], next: const OffsetToken(5));
    await _flush();
    unawaited(controller.load(edge: PaginationEdge.leading));
    server.answer([_row('a'), _row('b')]);
    await _flush();
    // The exhausted leading edge restores as reset, so the rows are
    // replaced on the next load and the trailing edge starts over too.
    controller.restoreState(controller.captureState());
    expect(controller.pagination.getToken('trailing'), PageToken.empty);
    unawaited(controller.load(edge: PaginationEdge.leading));
    server.answer([_row('a'), _row('b')], next: const OffsetToken(1));
    await _flush();
    unawaited(controller.load());
    expect(server.lastRequest.token, PageToken.empty);
    server.answer([_row('c'), _row('d')], next: const OffsetToken(5));
    await _flush();
    expect(_ids(controller), ['a', 'b', 'c', 'd']);
  });

  CollectionController<_R> tree(_Server server, {FilterManager<_R>? filter}) {
    final controller = CollectionController<_R>(
      keyOf: (r) => r.id,
      parentKeyOf: (r) => r.parent,
      dataLoader: server.load,
      filter: filter,
      defaultPageSize: 2,
    );
    addTearDown(controller.dispose);
    return controller;
  }

  test('loadChildren after a failed refreshChildren replaces the stale '
      'children', () async {
    final server = _Server();
    final controller = tree(server);
    unawaited(controller.load());
    server.answer([_row('p')]);
    await _flush();
    unawaited(controller.loadChildren('p'));
    server.answer([
      _row('p1', parent: 'p'),
      _row('p2', parent: 'p'),
    ], next: const OffsetToken(2));
    await _flush();
    final refreshed = controller.refreshChildren('p');
    server.fail();
    await expectLater(refreshed, throwsStateError);
    unawaited(controller.loadChildren('p'));
    server.answer([_row('p3', parent: 'p')]);
    await _flush();
    expect(_ids(controller), ['p', 'p3']);
  });

  test('children loaded while a refresh is in flight are reloaded after '
      'it lands', () async {
    final server = _Server();
    final controller = tree(server);
    unawaited(controller.load());
    server.answer([_row('p')]);
    await _flush();
    unawaited(controller.refresh());
    unawaited(controller.loadChildren('p'));
    // The children's page lands first; the refresh's first page then
    // replaces every row, children included.
    server.calls.add(server.calls.removeAt(0));
    server.answer([
      _row('p1', parent: 'p'),
      _row('p2', parent: 'p'),
    ], next: const OffsetToken(2));
    await _flush();
    server.answer([_row('p')]);
    await _flush();
    expect(_ids(controller), ['p']);
    expect(controller.pagination.getToken('p'), PageToken.empty);
    unawaited(controller.loadChildren('p'));
    expect(server.lastRequest.token, PageToken.empty);
  });

  test('a child page for a node that is gone is dropped', () async {
    final server = _Server();
    final controller = tree(server);
    unawaited(controller.load());
    server.answer([_row('p'), _row('q')]);
    await _flush();
    unawaited(controller.loadChildren('p'));
    controller.remove('p');
    server.answer([_row('p1', parent: 'p')]);
    await _flush();
    expect(_ids(controller), ['q']);
    expect(controller.pagination.isLoading('p'), isFalse);
    expect(controller.pagination.getToken('p'), PageToken.empty);
  });

  test('refreshChildren drops children hidden by a local filter', () async {
    final server = _Server();
    final cat = Filter<_R, int>(id: 'cat', test: (r, v) => r.cat == v);
    final controller = tree(server, filter: FilterManager(filters: [cat]));
    unawaited(controller.load());
    server.answer([_row('p')]);
    await _flush();
    unawaited(controller.loadChildren('p'));
    server.answer([_row('p1', parent: 'p'), _row('p2', cat: 1, parent: 'p')]);
    await _flush();
    cat.add(0);
    unawaited(controller.refreshChildren('p'));
    server.answer([_row('p1', parent: 'p')]);
    await _flush();
    expect(_ids(controller), ['p', 'p1']);
  });

  test(
    'refreshChildren puts the children in the order of the new page',
    () async {
      final server = _Server();
      final controller = tree(server);
      unawaited(controller.load());
      server.answer([_row('p'), _row('q')]);
      await _flush();
      unawaited(controller.loadChildren('p'));
      server.answer([_row('p1', parent: 'p'), _row('p2', parent: 'p')]);
      await _flush();
      unawaited(controller.refreshChildren('p'));
      server.answer([
        _row('p3', parent: 'p'),
        _row('p2', parent: 'p'),
        _row('p1', parent: 'p'),
      ]);
      await _flush();
      expect(_ids(controller), ['p', 'q', 'p3', 'p2', 'p1']);
      expect(
        [for (final r in controller.root.findNode('p')!) r.id],
        ['p3', 'p2', 'p1'],
      );
    },
  );

  test(
    'a later child page in flight when a refresh lands is retired',
    () async {
      final server = _Server();
      final controller = tree(server);
      unawaited(controller.load());
      server.answer([_row('p')]);
      await _flush();
      unawaited(controller.refresh());
      unawaited(controller.loadChildren('p'));
      // The children's first page lands, the second is asked for, then the
      // refresh replaces every row: the second page must not land alone.
      server.calls.add(server.calls.removeAt(0));
      server.answer([
        _row('p1', parent: 'p'),
        _row('p2', parent: 'p'),
      ], next: const OffsetToken(2));
      await _flush();
      unawaited(controller.loadChildren('p'));
      server.answer([_row('p')]);
      await _flush();
      server.answer([_row('p3', parent: 'p')]);
      await _flush();
      expect(_ids(controller), ['p']);
      expect(controller.pagination.getToken('p'), PageToken.empty);
    },
  );

  test('load after restoring an exhausted edge replaces its rows', () async {
    final server = _Server();
    final controller = CollectionController<_R>(
      keyOf: (r) => r.id,
      dataLoader: server.load,
      defaultPageSize: 2,
    );
    addTearDown(controller.dispose);
    unawaited(controller.load());
    server.answer([_row('a'), _row('b')], next: const OffsetToken(2));
    await _flush();
    unawaited(controller.load());
    server.answer([_row('c')]);
    await _flush();
    // A snapshot keeps offsets only: the exhausted edge restarts.
    controller.restoreState(controller.captureState());
    expect(controller.pagination.getToken('trailing'), PageToken.empty);
    unawaited(controller.load());
    server.answer([_row('a'), _row('b')], next: const OffsetToken(2));
    await _flush();
    expect(_ids(controller), ['a', 'b']);
  });

  test('a group page after a failed refresh keeps the rows the first page '
      'gave the group', () async {
    final server = _Server();
    final group = GroupManager<_R>(
      options: [
        GroupOption<_R, int>(id: 'cat', valueBuilder: (r) => r.cat),
      ],
    );
    final controller = CollectionController<_R>(
      keyOf: (r) => r.id,
      group: group,
      dataLoader: server.load,
      defaultPageSize: 2,
    );
    addTearDown(() {
      controller.dispose();
      group.close();
    });
    // The first page holds the first rows of every group; a group's own
    // pages continue after them.
    unawaited(controller.load());
    server.answer([_row('a'), _row('b', cat: 1)]);
    await _flush();
    controller.pagination.setHint('0', hasMore: true);
    unawaited(controller.loadChildren('0'));
    server.answer([_row('c')], next: const OffsetToken(2));
    await _flush();
    final refreshed = controller.refresh();
    server.fail();
    await expectLater(refreshed, throwsStateError);
    unawaited(controller.loadChildren('0'));
    server.answer([_row('c')], next: const OffsetToken(2));
    await _flush();
    expect(_ids(controller), ['a', 'b', 'c']);
  });

  test('restoring a snapshot does not mark group sections stale', () async {
    final server = _Server();
    final group = GroupManager<_R>(
      options: [
        GroupOption<_R, int>(id: 'cat', valueBuilder: (r) => r.cat),
      ],
    );
    final controller = CollectionController<_R>(
      keyOf: (r) => r.id,
      group: group,
      dataLoader: server.load,
      defaultPageSize: 2,
    );
    addTearDown(() {
      controller.dispose();
      group.close();
    });
    unawaited(controller.load());
    server.answer([_row('a'), _row('b', cat: 1)]);
    await _flush();
    controller.pagination.setHint('0', hasMore: true);
    unawaited(controller.loadChildren('0'));
    server.answer([_row('c')], next: const OffsetToken(2));
    await _flush();
    controller.restoreState(
      CollectionSnapshot(pagination: PaginationSnapshot.fromOffsets(const {})),
    );
    unawaited(controller.loadChildren('0'));
    server.answer([_row('d')]);
    await _flush();
    expect(_ids(controller), ['a', 'b', 'c', 'd']);
  });

  group('a refresh while a first page is loading', () {
    // A refresh asks for the rows as of now: it starts over (the page in
    // flight may predate the change that prompted it), so each refresh
    // sends its own first-page request and the earlier pages never land.
    // Whoever awaits an earlier load waits for the rows that replace it.
    late _Server server;
    late CollectionController<_R> controller;
    late List<String> done;

    void track(String name, Future<void> load) {
      unawaited(
        load.then((_) => done.add(name), onError: (_) => done.add('$name!')),
      );
    }

    setUp(() {
      server = _Server();
      done = [];
      controller = CollectionController<_R>(
        keyOf: (r) => r.id,
        dataLoader: server.load,
      );
      addTearDown(controller.dispose);
      track('load', controller.load());
      track('refresh 1', controller.refresh());
      track('refresh 2', controller.refresh());
    });

    test('supersedes it: one request each, only the last page lands', () async {
      expect(server.calls, hasLength(3));
      expect(
        [for (final (r, _) in server.calls) r.token],
        [
          PageToken.empty,
          PageToken.empty,
          PageToken.empty,
        ],
      );
      server
        ..answer([_row('first')])
        ..answer([_row('second')]);
      await _flush();
      expect(_ids(controller), isEmpty);
      expect(done, isEmpty);
      expect(controller.pagination.isLoading('trailing'), isTrue);
      server.answer([_row('third')]);
      await _flush();
      expect(_ids(controller), ['third']);
      expect(done, unorderedEquals(['load', 'refresh 1', 'refresh 2']));
      expect(controller.pagination.isLoading('trailing'), isFalse);
    });

    test('an earlier page arriving after the last is dropped', () async {
      final (_, last) = server.calls.removeLast();
      last.complete(
        PageResponse(items: [_row('third')], nextToken: PageToken.end),
      );
      await _flush();
      expect(_ids(controller), ['third']);
      expect(done, unorderedEquals(['load', 'refresh 1', 'refresh 2']));
      server
        ..answer([_row('first')])
        ..answer([_row('second')]);
      await _flush();
      expect(_ids(controller), ['third']);
    });

    test('a failure of the last is reported by it alone', () async {
      server
        ..answer([_row('first')])
        ..answer([_row('second')])
        ..fail();
      await _flush();
      expect(_ids(controller), isEmpty);
      expect(done, unorderedEquals(['load', 'refresh 1', 'refresh 2!']));
      expect(controller.pagination.hasError('trailing'), isTrue);
    });
  });

  test('refreshChildren while children are loading supersedes the load, '
      'whose future waits for the new children', () async {
    final server = _Server();
    final controller = CollectionController<_R>(
      keyOf: (r) => r.id,
      parentKeyOf: (r) => r.parent,
      dataLoader: server.load,
    );
    addTearDown(controller.dispose);
    unawaited(controller.load());
    server.answer([_row('a')]);
    await _flush();
    final done = <String>[];
    unawaited(controller.loadChildren('a').then((_) => done.add('load')));
    unawaited(controller.refreshChildren('a').then((_) => done.add('refresh')));
    expect(server.calls, hasLength(2));
    server.answer([_row('old', parent: 'a')]);
    await _flush();
    expect(done, isEmpty);
    server.answer([_row('new', parent: 'a')]);
    await _flush();
    expect(_ids(controller), ['a', 'new']);
    expect(done, unorderedEquals(['load', 'refresh']));
  });
}
