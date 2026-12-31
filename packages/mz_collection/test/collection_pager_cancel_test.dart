import 'dart:async';

import 'package:meta/meta.dart';
import 'package:mz_collection/mz_collection.dart';
import 'package:mz_collection/pagination.dart' as standalone_pagination;
import 'package:test/test.dart';

typedef _TreeItem = ({String id, String? parent});
typedef _GroupItem = ({String id, String team});
typedef _NestedGroupItem = ({String id, String dept, String team});

@immutable
final class _CustomToken extends PageToken {
  const _CustomToken(this.tag);
  final String tag;

  @override
  bool operator ==(Object other) => other is _CustomToken && other.tag == tag;

  @override
  int get hashCode => tag.hashCode;

  @override
  String toString() => '_CustomToken($tag)';
}

final class _RecordingOverlay<T> implements CollectionOverlay<T> {
  final log = <String>[];

  @override
  bool get isEmpty => false;

  @override
  Map<String, T> lay(Map<String, T> items, {required bool replaces}) => items;

  @override
  void removed(Iterable<String> keys) {}

  @override
  void Function(void Function() store) startLoad() {
    log.add('start');
    return (store) {
      log.add('land');
      store();
      log.add('end');
    };
  }
}

List<String> _treeIds(CollectionController<_TreeItem> controller) => [
  for (final item in controller.sourceItems) item.id,
];

List<String> _groupIds(CollectionController<_GroupItem> controller) => [
  for (final item in controller.sourceItems) item.id,
];

Future<void> _flush() => Future<void>.delayed(Duration.zero);

void main() {
  group('PageLoadCancelled export and PaginationState.restoreEntry', () {
    test('PageLoadCancelled is exported identically by both barrels', () {
      const a = PageLoadCancelled('x');
      const b = standalone_pagination.PageLoadCancelled('x');
      expect(a.runtimeType, b.runtimeType);
      expect(a, isA<standalone_pagination.PageLoadCancelled>());
      expect(b, isA<PageLoadCancelled>());
    });

    test('restoreEntry restores, removes, preserves hints, batches, and '
        'ignores disposal', () {
      final state = PaginationState();
      addTearDown(state.dispose);
      var notifications = 0;
      state.addListener(() => notifications++);

      state.setHint('nodeA', hasMore: true);
      notifications = 0;

      // Removing a missing key is a no-op.
      state.restoreEntry('nodeA', null);
      expect(notifications, 0);
      expect(state.hasHint('nodeA'), isTrue);

      // Register and fail to create rich EdgeState.
      state.register('nodeA', initialToken: const CursorToken('c1'));
      state.fail('nodeA', StateError('boom'));
      final savedError = state.getState('nodeA')!;
      expect(savedError.hasError, isTrue);
      expect(savedError.retryCount, 1);

      state.startLoading('nodeA');
      notifications = 0;

      // Restore exact prior error state.
      state.restoreEntry('nodeA', savedError);
      expect(notifications, 1);
      expect(state.getState('nodeA'), savedError);
      expect(state.hasHint('nodeA'), isTrue);

      // Restoring equal state does not notify.
      state.restoreEntry('nodeA', savedError);
      expect(notifications, 1);

      // Removing entry notifies once and preserves hint.
      state.restoreEntry('nodeA', null);
      expect(notifications, 2);
      expect(state.isRegistered('nodeA'), isFalse);
      expect(state.getState('nodeA'), isNull);
      expect(state.hasHint('nodeA'), isTrue);

      // Coalesces inside batch.
      notifications = 0;
      state.batch(() {
        state.restoreEntry('a', const EdgeState(token: CursorToken('ca')));
        state.restoreEntry('b', const EdgeState(token: OffsetToken(10)));
      });
      expect(notifications, 1);

      // Silent during applyConfigured.
      notifications = 0;
      state.applyConfigured(() {
        state.restoreEntry('a', const EdgeState(token: CursorToken('ca2')));
      });
      expect(notifications, 0);
      expect(state.getToken('a'), const CursorToken('ca2'));

      // Ignored after dispose.
      state.dispose();
      state.restoreEntry('a', const EdgeState(token: CursorToken('after')));
      expect(state.getState('a'), isNull);
    });
  });

  group('load() cancellation rollback', () {
    for (final syncThrow in [false, true]) {
      final mode = syncThrow ? 'sync' : 'async';

      test('restores CursorToken, OffsetToken, custom token, error+retryCount, '
          'and unregistered edge ($mode)', () async {
        final requests = <PageRequest>[];
        var cancelNext = false;
        var failNext = false;
        PageResponse<String> Function(PageRequest)? respond;

        final overlay = _RecordingOverlay<String>();
        final controller = CollectionController<String>(
          keyOf: (s) => s,
          overlay: overlay,
          dataLoader: (request) {
            requests.add(request);
            if (cancelNext) {
              cancelNext = false;
              if (syncThrow) throw const PageLoadCancelled('aborted');
              return Future.error(const PageLoadCancelled('aborted'));
            }
            if (failNext) {
              failNext = false;
              if (syncThrow) throw StateError('net');
              return Future.error(StateError('net'));
            }
            return Future.value(respond!(request));
          },
        );
        addTearDown(controller.dispose);

        final seenStatuses = <LoadingStatus?>[];
        controller.pagination.addListener(() {
          seenStatuses.add(controller.pagination.getState('trailing')?.status);
        });

        // 1. Unregistered edge cancelled -> returns to unregistered.
        cancelNext = true;
        await expectLater(
          controller.load(),
          throwsA(
            isA<PageLoadCancelled>().having(
              (e) => e.reason,
              'reason',
              'aborted',
            ),
          ),
        );
        expect(controller.pagination.isRegistered('trailing'), isFalse);
        expect(controller.pagination.getState('trailing'), isNull);
        expect(seenStatuses, [LoadingStatus.loading, null]);
        expect(overlay.log, ['start', 'land', 'end']);

        // 2. CursorToken restored cleanly and next load appends with it.
        overlay.log.clear();
        seenStatuses.clear();
        respond = (_) => const PageResponse(
          items: ['a', 'b'],
          nextToken: CursorToken('cursor-2'),
        );
        await controller.load();
        expect(controller.sourceItems, ['a', 'b']);
        expect(
          controller.pagination.getToken('trailing'),
          const CursorToken('cursor-2'),
        );

        overlay.log.clear();
        seenStatuses.clear();
        cancelNext = true;
        await expectLater(controller.load(), throwsA(isA<PageLoadCancelled>()));
        expect(
          controller.pagination.getState('trailing'),
          const EdgeState(token: CursorToken('cursor-2')),
        );
        expect(seenStatuses, [LoadingStatus.loading, LoadingStatus.idle]);
        expect(seenStatuses, isNot(contains(LoadingStatus.error)));
        expect(overlay.log, ['start', 'land', 'end']);

        // Immediate subsequent load sends cursor-2 and appends.
        requests.clear();
        respond = (_) => const PageResponse(
          items: ['c'],
          nextToken: OffsetToken(3, total: 10),
        );
        await controller.load();
        expect(requests.single.token, const CursorToken('cursor-2'));
        expect(controller.sourceItems, ['a', 'b', 'c']);

        // 3. OffsetToken (with total) restored cleanly.
        seenStatuses.clear();
        cancelNext = true;
        await expectLater(controller.load(), throwsA(isA<PageLoadCancelled>()));
        expect(
          controller.pagination.getState('trailing'),
          const EdgeState(token: OffsetToken(3, total: 10)),
        );
        expect(seenStatuses, [LoadingStatus.loading, LoadingStatus.idle]);

        // 4. Custom token restored cleanly.
        controller.pagination.register(
          'trailing',
          initialToken: const _CustomToken('v7'),
        );
        cancelNext = true;
        await expectLater(controller.load(), throwsA(isA<PageLoadCancelled>()));
        expect(
          controller.pagination.getState('trailing'),
          const EdgeState(token: _CustomToken('v7')),
        );

        // 5. Prior error + retryCount restored without bumping retryCount.
        failNext = true;
        await expectLater(controller.load(), throwsStateError);
        final priorError = controller.pagination.getState('trailing')!;
        expect(priorError.status, LoadingStatus.error);
        expect(priorError.retryCount, 1);
        expect(priorError.token, const _CustomToken('v7'));

        cancelNext = true;
        await expectLater(controller.load(), throwsA(isA<PageLoadCancelled>()));
        expect(controller.pagination.getState('trailing'), priorError);
        expect(controller.pagination.getState('trailing')!.retryCount, 1);
      });
    }

    test(
      'allows immediate synchronous re-load from listener on cancel',
      () async {
        var calls = 0;
        late final CollectionController<String> controller;
        Future<void>? retryFuture;
        controller = CollectionController<String>(
          keyOf: (s) => s,
          dataLoader: (request) async {
            calls++;
            if (calls == 1) throw const PageLoadCancelled();
            return const PageResponse(items: ['ok'], nextToken: PageToken.end);
          },
        );
        addTearDown(controller.dispose);

        var sawLoading = false;
        controller.pagination.addListener(() {
          if (controller.pagination.isLoading('trailing')) {
            sawLoading = true;
          } else if (sawLoading && retryFuture == null) {
            retryFuture = controller.load();
          }
        });

        await expectLater(controller.load(), throwsA(isA<PageLoadCancelled>()));
        expect(retryFuture, isNotNull);
        await retryFuture;
        expect(calls, 2);
        expect(controller.sourceItems, ['ok']);
      },
    );
  });

  group('loadChildren() cancellation rollback', () {
    for (final syncThrow in [false, true]) {
      final mode = syncThrow ? 'sync' : 'async';

      test('restores exact node token, preserves hints, and allows '
          'subsequent append ($mode)', () async {
        final requests = <PageRequest>[];
        var cancelNext = false;
        final controller = CollectionController<_TreeItem>(
          keyOf: (r) => r.id,
          parentKeyOf: (r) => r.parent,
          dataLoader: (request) {
            requests.add(request);
            final nodeId = request.extra?['nodeId'] as String?;
            if (nodeId == 'p' && cancelNext) {
              cancelNext = false;
              if (syncThrow) throw const PageLoadCancelled();
              return Future.error(const PageLoadCancelled());
            }
            if (nodeId == 'p') {
              return Future.value(
                switch (request.token) {
                  EmptyToken() => const PageResponse(
                    items: [(id: 'c1', parent: 'p')],
                    nextToken: CursorToken('p-cur-1'),
                  ),
                  CursorToken(cursor: 'p-cur-1') => const PageResponse(
                    items: [(id: 'c2', parent: 'p')],
                    nextToken: PageToken.end,
                  ),
                  _ => throw StateError('unexpected token ${request.token}'),
                },
              );
            }
            return Future.value(
              const PageResponse(
                items: [(id: 'p', parent: null)],
                nextToken: PageToken.end,
                childHints: {'p': true},
              ),
            );
          },
        );
        addTearDown(controller.dispose);

        await controller.load();
        expect(controller.pagination.hasHint('p'), isTrue);
        expect(controller.pagination.isRegistered('p'), isFalse);

        // Cancel initial child load: unregistered stays unregistered and hint
        // stays intact.
        cancelNext = true;
        await expectLater(
          controller.loadChildren('p'),
          throwsA(isA<PageLoadCancelled>()),
        );
        expect(controller.pagination.isRegistered('p'), isFalse);
        expect(controller.pagination.hasHint('p'), isTrue);
        expect(controller.pagination.canLoad('p'), isTrue);

        // Load page 1 of p -> CursorToken('p-cur-1').
        await controller.loadChildren('p');
        expect(_treeIds(controller), ['p', 'c1']);
        expect(
          controller.pagination.getToken('p'),
          const CursorToken('p-cur-1'),
        );

        // Cancel page 2 of p -> restores CursorToken('p-cur-1'), no error.
        final statuses = <LoadingStatus?>[];
        controller.pagination.addListener(
          () => statuses.add(controller.pagination.getState('p')?.status),
        );
        cancelNext = true;
        await expectLater(
          controller.loadChildren('p'),
          throwsA(isA<PageLoadCancelled>()),
        );
        expect(
          controller.pagination.getState('p'),
          const EdgeState(token: CursorToken('p-cur-1')),
        );
        expect(statuses, [LoadingStatus.loading, LoadingStatus.idle]);

        // Next loadChildren appends c2 using p-cur-1.
        requests.clear();
        await controller.loadChildren('p');
        expect(requests.single.token, const CursorToken('p-cur-1'));
        expect(_treeIds(controller), ['p', 'c1', 'c2']);
        expect(controller.pagination.isExhausted('p'), isTrue);
      });
    }
  });

  group('refresh() cancellation rollback', () {
    for (final syncThrow in [false, true]) {
      final mode = syncThrow ? 'sync' : 'async';

      test('restores CursorToken, OffsetToken, EndToken, tree nodes, and '
          'clears _edgesStale so next load appends ($mode)', () async {
        final requests = <PageRequest>[];
        var cancelRefresh = false;
        final overlay = _RecordingOverlay<_TreeItem>();

        final controller = CollectionController<_TreeItem>(
          keyOf: (r) => r.id,
          parentKeyOf: (r) => r.parent,
          overlay: overlay,
          dataLoader: (request) {
            requests.add(request);
            if (cancelRefresh &&
                request.edge == PaginationEdge.trailing &&
                request.extra == null) {
              cancelRefresh = false;
              if (syncThrow) throw const PageLoadCancelled('user cancelled');
              return Future.error(const PageLoadCancelled('user cancelled'));
            }
            final nodeId = request.extra?['nodeId'] as String?;
            if (nodeId == 'p1') {
              return Future.value(
                switch (request.token) {
                  EmptyToken() => const PageResponse(
                    items: [(id: 'p1_c1', parent: 'p1')],
                    nextToken: OffsetToken(1),
                  ),
                  OffsetToken(offset: 1) => const PageResponse(
                    items: [(id: 'p1_c2', parent: 'p1')],
                    nextToken: PageToken.end,
                  ),
                  _ => throw StateError('unexpected p1 token ${request.token}'),
                },
              );
            }
            if (nodeId == 'trailing') {
              return Future.value(
                switch (request.token) {
                  EmptyToken() => const PageResponse(
                    items: [(id: 't_c1', parent: 'trailing')],
                    nextToken: CursorToken('tc-1'),
                  ),
                  CursorToken(cursor: 'tc-1') => const PageResponse(
                    items: [(id: 't_c2', parent: 'trailing')],
                    nextToken: PageToken.end,
                  ),
                  _ => throw StateError('unexpected trailing node token'),
                },
              );
            }
            if (request.edge == PaginationEdge.leading) {
              return Future.value(
                const PageResponse(
                  items: [(id: 'lead0', parent: null)],
                  nextToken: PageToken.end,
                ),
              );
            }
            return Future.value(
              switch (request.token) {
                EmptyToken() => const PageResponse(
                  items: [
                    (id: 'p1', parent: null),
                    (id: 'trailing', parent: null),
                  ],
                  nextToken: CursorToken('page-2'),
                  childHints: {'p1': true, 'trailing': true},
                ),
                CursorToken(cursor: 'page-2') => const PageResponse(
                  items: [(id: 'p2', parent: null)],
                  nextToken: CursorToken('page-3'),
                ),
                CursorToken(cursor: 'page-3') => const PageResponse(
                  items: [(id: 'p3', parent: null)],
                  nextToken: PageToken.end,
                ),
                _ => throw StateError('unexpected token ${request.token}'),
              },
            );
          },
        );
        addTearDown(controller.dispose);

        // Load trailing pages 1 & 2, exhaust leading, load p1 & node:trailing.
        await controller.load();
        await controller.load();
        await controller.load(edge: PaginationEdge.leading);
        await controller.loadChildren('p1');
        await controller.loadChildren('trailing');
        expect(_treeIds(controller), [
          'lead0',
          'p1',
          'trailing',
          'p2',
          'p1_c1',
          't_c1',
        ]);
        expect(
          controller.pagination.getToken('trailing'),
          const CursorToken('page-3'),
        );
        expect(controller.pagination.isExhausted('leading'), isTrue);
        expect(controller.pagination.getToken('p1'), const OffsetToken(1));
        final trailingNodeStateId = PaginationEdge.node('trailing').id;
        expect(
          controller.pagination.getToken(trailingNodeStateId),
          const CursorToken('tc-1'),
        );

        final seenErrors = <bool>[];
        controller.pagination.addListener(() {
          seenErrors.add(controller.pagination.hasError('trailing'));
        });
        overlay.log.clear();

        // Cancel refresh!
        cancelRefresh = true;
        await expectLater(
          controller.refresh(),
          throwsA(isA<PageLoadCancelled>()),
        );
        expect(seenErrors, everyElement(isFalse));
        expect(overlay.log, ['start', 'land', 'end']);

        // All states cleanly rolled back!
        expect(
          controller.pagination.getState('trailing'),
          const EdgeState(token: CursorToken('page-3')),
        );
        expect(
          controller.pagination.getState('leading'),
          const EdgeState(token: EndToken(), status: LoadingStatus.exhausted),
        );
        expect(controller.pagination.canLoad('leading'), isFalse);
        expect(
          controller.pagination.getState('p1'),
          const EdgeState(token: OffsetToken(1)),
        );
        expect(
          controller.pagination.getState(trailingNodeStateId),
          const EdgeState(token: CursorToken('tc-1')),
        );

        // Next trailing load sends page-3 and APPENDS p3 without wiping.
        requests.clear();
        await controller.load();
        expect(requests.single.token, const CursorToken('page-3'));
        expect(_treeIds(controller), [
          'lead0',
          'p1',
          'trailing',
          'p2',
          'p1_c1',
          't_c1',
          'p3',
        ]);

        // Next loadChildren on p1 and trailing node APPEND cleanly (not stale).
        requests.clear();
        await controller.loadChildren('p1');
        await controller.loadChildren('trailing');
        expect(requests.map((r) => r.token).toList(), [
          const OffsetToken(1),
          const CursorToken('tc-1'),
        ]);
        expect(_treeIds(controller), [
          'lead0',
          'p1',
          'trailing',
          'p2',
          'p1_c1',
          't_c1',
          'p3',
          'p1_c2',
          't_c2',
        ]);
      });
    }

    test(
      'refresh on unregistered edge cancelled leaves edge unregistered',
      () async {
        final controller = CollectionController<String>(
          keyOf: (s) => s,
          dataLoader: (_) async => throw const PageLoadCancelled(),
        );
        addTearDown(controller.dispose);

        await expectLater(
          controller.refresh(),
          throwsA(isA<PageLoadCancelled>()),
        );
        expect(controller.pagination.isRegistered('trailing'), isFalse);
      },
    );

    test('superseded refresh #1 -> refresh #2 cancelled restores pre-#1 '
        'tokens and _edgesStale == false', () async {
      final calls = <(PageRequest, Completer<PageResponse<_TreeItem>>)>[];
      final controller = CollectionController<_TreeItem>(
        keyOf: (r) => r.id,
        parentKeyOf: (r) => r.parent,
        dataLoader: (request) {
          final c = Completer<PageResponse<_TreeItem>>();
          calls.add((request, c));
          return c.future;
        },
      );
      addTearDown(controller.dispose);

      // Load trailing page 1 (CursorToken('c2')), exhaust leading, load nodeA.
      final f1 = controller.load();
      calls
          .removeAt(0)
          .$2
          .complete(
            const PageResponse(
              items: [(id: 'nodeA', parent: null)],
              nextToken: CursorToken('c2'),
              childHints: {'nodeA': true},
            ),
          );
      await f1;

      final fLead = controller.load(edge: PaginationEdge.leading);
      calls
          .removeAt(0)
          .$2
          .complete(
            const PageResponse(
              items: [(id: 'lead1', parent: null)],
              nextToken: PageToken.end,
            ),
          );
      await fLead;

      final fChild = controller.loadChildren('nodeA');
      calls
          .removeAt(0)
          .$2
          .complete(
            const PageResponse(
              items: [(id: 'a1', parent: 'nodeA')],
              nextToken: CursorToken('a-next'),
            ),
          );
      await fChild;

      // Start refresh #1, supersede with refresh #2, then refresh #3.
      final r1 = controller.refresh();
      final r1Completer = calls.removeAt(0).$2;
      final r2 = controller.refresh();
      final r2Completer = calls.removeAt(0).$2;
      final r3 = controller.refresh();
      final r3Completer = calls.removeAt(0).$2;

      // Cancel refresh #3!
      r3Completer.completeError(const PageLoadCancelled('abort-3'));
      await expectLater(r3, throwsA(isA<PageLoadCancelled>()));
      // Handed-over refreshes #1 and #2 settle cleanly without throwing.
      await r1;
      await r2;

      // Late responses from retired #1 and #2 are ignored.
      r1Completer.complete(
        const PageResponse(
          items: [(id: 'stale1', parent: null)],
          nextToken: PageToken.end,
        ),
      );
      r2Completer.completeError(StateError('late2'));
      await _flush();

      // Pre-#1 state fully restored!
      expect(
        controller.pagination.getState('trailing'),
        const EdgeState(token: CursorToken('c2')),
      );
      expect(
        controller.pagination.getState('leading'),
        const EdgeState(token: EndToken(), status: LoadingStatus.exhausted),
      );
      expect(
        controller.pagination.getState('nodeA'),
        const EdgeState(token: CursorToken('a-next')),
      );
      expect(_treeIds(controller), ['lead1', 'nodeA', 'a1']);

      // Next load sends c2 and appends without wiping!
      final fNext = controller.load();
      expect(calls.single.$1.token, const CursorToken('c2'));
      calls
          .removeAt(0)
          .$2
          .complete(
            const PageResponse(
              items: [(id: 'page2', parent: null)],
              nextToken: PageToken.end,
            ),
          );
      await fNext;
      expect(_treeIds(controller), ['lead1', 'nodeA', 'a1', 'page2']);

      // Next loadChildren('nodeA') sends a-next and appends without wiping!
      final fChildNext = controller.loadChildren('nodeA');
      expect(calls.single.$1.token, const CursorToken('a-next'));
      calls
          .removeAt(0)
          .$2
          .complete(
            const PageResponse(
              items: [(id: 'a2', parent: 'nodeA')],
              nextToken: PageToken.end,
            ),
          );
      await fChildNext;
      expect(_treeIds(controller), ['lead1', 'nodeA', 'a1', 'page2', 'a2']);
    });

    test('superseded refresh #1 -> loadChildren(nodeA) lands -> refresh #2 '
        'cancelled preserves nodeA new state while rolling back edges & '
        'untouched nodeB', () async {
      final calls = <(PageRequest, Completer<PageResponse<_TreeItem>>)>[];
      final controller = CollectionController<_TreeItem>(
        keyOf: (r) => r.id,
        parentKeyOf: (r) => r.parent,
        dataLoader: (request) {
          final c = Completer<PageResponse<_TreeItem>>();
          calls.add((request, c));
          return c.future;
        },
      );
      addTearDown(controller.dispose);

      // Load top-level + nodeA + nodeB.
      final f1 = controller.load();
      calls
          .removeAt(0)
          .$2
          .complete(
            const PageResponse(
              items: [(id: 'nodeA', parent: null), (id: 'nodeB', parent: null)],
              nextToken: CursorToken('top-2'),
              childHints: {'nodeA': true, 'nodeB': true},
            ),
          );
      await f1;

      final fa = controller.loadChildren('nodeA');
      calls
          .removeAt(0)
          .$2
          .complete(
            const PageResponse(
              items: [(id: 'a_old', parent: 'nodeA')],
              nextToken: OffsetToken(10),
            ),
          );
      await fa;

      final fb = controller.loadChildren('nodeB');
      calls
          .removeAt(0)
          .$2
          .complete(
            const PageResponse(
              items: [(id: 'b_old', parent: 'nodeB')],
              nextToken: OffsetToken(20),
            ),
          );
      await fb;

      // Refresh #1 starts.
      final r1 = controller.refresh();
      calls.removeAt(0); // keep pending

      // Meanwhile loadChildren('nodeA') runs and lands with fresh children!
      final faNew = controller.loadChildren('nodeA');
      expect(calls.last.$1.token, PageToken.empty);
      calls
          .removeAt(0)
          .$2
          .complete(
            const PageResponse(
              items: [(id: 'a_new', parent: 'nodeA')],
              nextToken: OffsetToken(1),
            ),
          );
      await faNew;
      expect(_treeIds(controller), ['nodeA', 'nodeB', 'a_new', 'b_old']);

      // Refresh #2 supersedes #1, then cancels!
      final r2 = controller.refresh();
      calls.removeAt(0).$2.completeError(const PageLoadCancelled());
      await expectLater(r2, throwsA(isA<PageLoadCancelled>()));
      await r1;

      // Trailing & nodeB rolled back to pre-#1; nodeA kept landed OffsetToken.
      expect(
        controller.pagination.getToken('trailing'),
        const CursorToken('top-2'),
      );
      expect(controller.pagination.getToken('nodeB'), const OffsetToken(20));
      expect(controller.pagination.getToken('nodeA'), const OffsetToken(1));
    });

    test('refresh cancelled after a prior FAILED refresh preserves '
        '_edgesStale == true and stale nodes', () async {
      final calls = <(PageRequest, Completer<PageResponse<_TreeItem>>)>[];
      final controller = CollectionController<_TreeItem>(
        keyOf: (r) => r.id,
        parentKeyOf: (r) => r.parent,
        dataLoader: (request) {
          final c = Completer<PageResponse<_TreeItem>>();
          calls.add((request, c));
          return c.future;
        },
      );
      addTearDown(controller.dispose);

      // Load page 1 + nodeA children.
      final f1 = controller.load();
      calls
          .removeAt(0)
          .$2
          .complete(
            const PageResponse(
              items: [(id: 'nodeA', parent: null)],
              nextToken: CursorToken('c2'),
              childHints: {'nodeA': true},
            ),
          );
      await f1;

      final fc = controller.loadChildren('nodeA');
      calls
          .removeAt(0)
          .$2
          .complete(
            const PageResponse(
              items: [(id: 'a_old', parent: 'nodeA')],
              nextToken: OffsetToken(1),
            ),
          );
      await fc;

      // Refresh #1 FAILS (real error) -> _edgesStale = true, nodeA stale.
      final r1 = controller.refresh();
      calls.removeAt(0).$2.completeError(StateError('server down'));
      await expectLater(r1, throwsStateError);
      expect(controller.pagination.hasError('trailing'), isTrue);
      expect(controller.pagination.getState('trailing')!.retryCount, 1);

      // Refresh #2 is CANCELLED -> preserves error, retryCount, _edgesStale,
      // and stale nodeA.
      final r2 = controller.refresh();
      calls.removeAt(0).$2.completeError(const PageLoadCancelled());
      await expectLater(r2, throwsA(isA<PageLoadCancelled>()));
      expect(controller.pagination.hasError('trailing'), isTrue);
      expect(controller.pagination.getState('trailing')!.retryCount, 1);
      expect(controller.pagination.getToken('trailing'), PageToken.empty);

      // Next loadChildren('nodeA') still replaces a_old (nodeA stayed stale).
      final fc2 = controller.loadChildren('nodeA');
      expect(calls.single.$1.token, PageToken.empty);
      calls
          .removeAt(0)
          .$2
          .complete(
            const PageResponse(
              items: [(id: 'a_fresh', parent: 'nodeA')],
              nextToken: PageToken.end,
            ),
          );
      await fc2;
      expect(_treeIds(controller), ['nodeA', 'a_fresh']);

      // Next load() still sends EmptyToken and replaces stale rows.
      final f2 = controller.load();
      expect(calls.single.$1.token, PageToken.empty);
      calls
          .removeAt(0)
          .$2
          .complete(
            const PageResponse(
              items: [(id: 'fresh_root', parent: null)],
              nextToken: PageToken.end,
            ),
          );
      await f2;
      expect(_treeIds(controller), ['fresh_root']);
    });

    test('refresh cancelled when other edges/nodes were loading before refresh '
        'restores them to idle with their original tokens (never stranded in '
        'loading)', () async {
      final calls = <(PageRequest, Completer<PageResponse<_TreeItem>>)>[];
      final controller = CollectionController<_TreeItem>(
        keyOf: (r) => r.id,
        parentKeyOf: (r) => r.parent,
        dataLoader: (request) {
          final c = Completer<PageResponse<_TreeItem>>();
          calls.add((request, c));
          return c.future;
        },
      );
      addTearDown(controller.dispose);

      // Seed trailing at c2, leading at l1, nodeA at OffsetToken(2).
      final f1 = controller.load();
      calls
          .removeAt(0)
          .$2
          .complete(
            const PageResponse(
              items: [(id: 'nodeA', parent: null)],
              nextToken: CursorToken('c2'),
              childHints: {'nodeA': true},
            ),
          );
      await f1;

      final fLead1 = controller.load(edge: PaginationEdge.leading);
      calls
          .removeAt(0)
          .$2
          .complete(
            const PageResponse(
              items: [(id: 'lead1', parent: null)],
              nextToken: CursorToken('l1'),
            ),
          );
      await fLead1;

      final fNode1 = controller.loadChildren('nodeA');
      calls
          .removeAt(0)
          .$2
          .complete(
            const PageResponse(
              items: [(id: 'a1', parent: 'nodeA')],
              nextToken: OffsetToken(2),
            ),
          );
      await fNode1;

      // Start in-flight loads on trailing, leading, and nodeA.
      final inFlightTrailing = controller.load();
      final trailingComp = calls.removeAt(0).$2;
      final inFlightLeading = controller.load(edge: PaginationEdge.leading);
      final leadingComp = calls.removeAt(0).$2;
      final inFlightNode = controller.loadChildren('nodeA');
      final nodeComp = calls.removeAt(0).$2;

      expect(controller.pagination.isLoading('trailing'), isTrue);
      expect(controller.pagination.isLoading('leading'), isTrue);
      expect(controller.pagination.isLoading('nodeA'), isTrue);

      // Start refresh (hands over all three), then cancel refresh!
      final r = controller.refresh();
      calls.removeAt(0).$2.completeError(const PageLoadCancelled());
      await expectLater(r, throwsA(isA<PageLoadCancelled>()));
      await Future.wait([inFlightTrailing, inFlightLeading, inFlightNode]);

      // None stranded in loading; all idle with their pre-refresh tokens!
      expect(
        controller.pagination.getState('trailing'),
        const EdgeState(token: CursorToken('c2')),
      );
      expect(
        controller.pagination.getState('leading'),
        const EdgeState(token: CursorToken('l1')),
      );
      expect(
        controller.pagination.getState('nodeA'),
        const EdgeState(token: OffsetToken(2)),
      );
      expect(controller.pagination.isAnyLoading, isFalse);

      // Retired in-flight responses arriving late are ignored.
      trailingComp.complete(
        const PageResponse(items: [(id: 'late_t', parent: null)]),
      );
      leadingComp.complete(
        const PageResponse(items: [(id: 'late_l', parent: null)]),
      );
      nodeComp.complete(
        const PageResponse(items: [(id: 'late_n', parent: 'nodeA')]),
      );
      await _flush();
      expect(_treeIds(controller), ['lead1', 'nodeA', 'a1']);

      // All three can immediately load again with their preserved tokens.
      final retryLead = controller.load(edge: PaginationEdge.leading);
      expect(calls.last.$1.token, const CursorToken('l1'));
      calls
          .removeAt(0)
          .$2
          .complete(
            const PageResponse(
              items: [(id: 'lead0', parent: null)],
              nextToken: PageToken.end,
            ),
          );
      await retryLead;

      final retryNode = controller.loadChildren('nodeA');
      expect(calls.last.$1.token, const OffsetToken(2));
      calls
          .removeAt(0)
          .$2
          .complete(
            const PageResponse(
              items: [(id: 'a2', parent: 'nodeA')],
              nextToken: PageToken.end,
            ),
          );
      await retryNode;
      expect(_treeIds(controller), ['lead0', 'lead1', 'nodeA', 'a1', 'a2']);
    });

    test('refresh cancelled while concurrent load(leading) is still in flight '
        'never clobbers live leading load or _edgesStale', () async {
      final calls = <(PageRequest, Completer<PageResponse<String>>)>[];
      final controller = CollectionController<String>(
        keyOf: (s) => s,
        dataLoader: (request) {
          final c = Completer<PageResponse<String>>();
          calls.add((request, c));
          return c.future;
        },
      );
      addTearDown(controller.dispose);

      // Load initial page.
      final f1 = controller.load();
      calls
          .removeAt(0)
          .$2
          .complete(
            const PageResponse(
              items: ['old1', 'old2'],
              nextToken: CursorToken('c2'),
            ),
          );
      await f1;

      // Start refresh(trailing), then concurrent load(leading).
      final r = controller.refresh();
      final refreshComp = calls.removeAt(0).$2;
      final lead = controller.load(edge: PaginationEdge.leading);
      final leadComp = calls.removeAt(0).$2;

      // Cancel refresh while leading is still in flight.
      refreshComp.completeError(const PageLoadCancelled());
      await expectLater(r, throwsA(isA<PageLoadCancelled>()));

      // Leading stays loading; trailing is idle at EmptyToken (not c2 or
      // loading).
      expect(controller.pagination.isLoading('leading'), isTrue);
      expect(controller.pagination.getState('trailing'), const EdgeState());

      // When leading lands, it MUST replace stale old1/old2!
      leadComp.complete(
        const PageResponse(items: ['new_lead'], nextToken: OffsetToken(1)),
      );
      await lead;
      expect(controller.sourceItems, ['new_lead']);
      expect(controller.pagination.getToken('leading'), const OffsetToken(1));

      // Next trailing load extends new_lead from EmptyToken.
      final f2 = controller.load();
      expect(calls.single.$1.token, PageToken.empty);
      calls
          .removeAt(0)
          .$2
          .complete(
            const PageResponse(items: ['new_trail'], nextToken: PageToken.end),
          );
      await f2;
      expect(controller.sourceItems, ['new_lead', 'new_trail']);
    });

    test(
      'refresh cancelled AFTER concurrent load(leading) already landed '
      'never clobbers leading and never strands trailing in loading',
      () async {
        final calls = <(PageRequest, Completer<PageResponse<String>>)>[];
        final controller = CollectionController<String>(
          keyOf: (s) => s,
          dataLoader: (request) {
            final c = Completer<PageResponse<String>>();
            calls.add((request, c));
            return c.future;
          },
        );
        addTearDown(controller.dispose);

        // Load initial page.
        final f1 = controller.load();
        calls
            .removeAt(0)
            .$2
            .complete(
              const PageResponse(items: ['old1'], nextToken: CursorToken('c2')),
            );
        await f1;

        // Start refresh(trailing), then load(leading) which LANDS first!
        final r = controller.refresh();
        final refreshComp = calls.removeAt(0).$2;
        final lead = controller.load(edge: PaginationEdge.leading);
        calls
            .removeAt(0)
            .$2
            .complete(
              const PageResponse(
                items: ['fresh_lead'],
                nextToken: CursorToken('l2'),
              ),
            );
        await lead;
        expect(controller.sourceItems, ['fresh_lead']);
        expect(controller.pagination.isLoading('trailing'), isTrue);

        // Now refresh(trailing) cancels!
        refreshComp.completeError(const PageLoadCancelled());
        await expectLater(r, throwsA(isA<PageLoadCancelled>()));

        // Trailing must not be stuck in loading, and leading is preserved.
        expect(controller.pagination.isLoading('trailing'), isFalse);
        expect(controller.pagination.getState('trailing'), const EdgeState());
        expect(
          controller.pagination.getState('leading'),
          const EdgeState(token: CursorToken('l2')),
        );
        expect(controller.sourceItems, ['fresh_lead']);

        // Subsequent trailing load appends to fresh_lead cleanly!
        final f2 = controller.load();
        expect(calls.single.$1.token, PageToken.empty);
        calls
            .removeAt(0)
            .$2
            .complete(
              const PageResponse(
                items: ['fresh_trail'],
                nextToken: PageToken.end,
              ),
            );
        await f2;
        expect(controller.sourceItems, ['fresh_lead', 'fresh_trail']);
      },
    );

    test('refresh cancelled while concurrent loadChildren(nodeA) or '
        'refreshChildren(nodeA) ran preserves nodeA while rolling back '
        'untouched nodes', () async {
      final calls = <(PageRequest, Completer<PageResponse<_TreeItem>>)>[];
      final controller = CollectionController<_TreeItem>(
        keyOf: (r) => r.id,
        parentKeyOf: (r) => r.parent,
        dataLoader: (request) {
          final c = Completer<PageResponse<_TreeItem>>();
          calls.add((request, c));
          return c.future;
        },
      );
      addTearDown(controller.dispose);

      // Setup: root has nodeA (with childA1), nodeB, nodeC.
      final f1 = controller.load();
      calls
          .removeAt(0)
          .$2
          .complete(
            const PageResponse(
              items: [
                (id: 'nodeA', parent: null),
                (id: 'nodeB', parent: null),
                (id: 'nodeC', parent: null),
              ],
              nextToken: CursorToken('top-2'),
              childHints: {'nodeA': true, 'nodeB': true, 'nodeC': true},
            ),
          );
      await f1;

      final fA = controller.loadChildren('nodeA');
      calls
          .removeAt(0)
          .$2
          .complete(
            const PageResponse(
              items: [(id: 'childA1', parent: 'nodeA')],
              nextToken: CursorToken('a-old'),
              childHints: {'childA1': true},
            ),
          );
      await fA;

      final fA1 = controller.loadChildren('childA1');
      calls
          .removeAt(0)
          .$2
          .complete(
            const PageResponse(
              items: [(id: 'gcA1', parent: 'childA1')],
              nextToken: OffsetToken(5),
            ),
          );
      await fA1;

      final fB = controller.loadChildren('nodeB');
      calls
          .removeAt(0)
          .$2
          .complete(
            const PageResponse(
              items: [(id: 'b1', parent: 'nodeB')],
              nextToken: CursorToken('b-old'),
            ),
          );
      await fB;

      final fC = controller.loadChildren('nodeC');
      calls
          .removeAt(0)
          .$2
          .complete(
            const PageResponse(
              items: [(id: 'c1', parent: 'nodeC')],
              nextToken: CursorToken('c-old'),
            ),
          );
      await fC;

      // Start top-level refresh.
      final r = controller.refresh();
      final refreshComp = calls.removeAt(0).$2;

      // Concurrent refreshChildren('nodeA') starts (stays in flight; resets
      // childA1).
      final rA = controller.refreshChildren('nodeA');
      final rAComp = calls.removeAt(0).$2;

      // Concurrent loadChildren('nodeB') runs and LANDS!
      final lB = controller.loadChildren('nodeB');
      calls
          .removeAt(0)
          .$2
          .complete(
            const PageResponse(
              items: [(id: 'b_new', parent: 'nodeB')],
              nextToken: CursorToken('b-new'),
            ),
          );
      await lB;

      // Cancel top-level refresh!
      refreshComp.completeError(const PageLoadCancelled());
      await expectLater(r, throwsA(isA<PageLoadCancelled>()));

      // Top-level trailing & untouched nodeC rolled back!
      expect(
        controller.pagination.getToken('trailing'),
        const CursorToken('top-2'),
      );
      expect(
        controller.pagination.getToken('nodeC'),
        const CursorToken('c-old'),
      );

      // nodeB keeps its newer landed token!
      expect(
        controller.pagination.getToken('nodeB'),
        const CursorToken('b-new'),
      );

      // nodeA is still loading its refreshChildren, and descendant childA1
      // was NOT clobbered back to OffsetToken(5) (still reset & stale for rA).
      expect(controller.pagination.isLoading('nodeA'), isTrue);
      expect(controller.pagination.getState('childA1'), const EdgeState());

      // Finish refreshChildren('nodeA') cleanly.
      rAComp.complete(
        const PageResponse(
          items: [(id: 'childA2', parent: 'nodeA')],
          nextToken: PageToken.end,
        ),
      );
      await rA;
      expect(_treeIds(controller), [
        'nodeA',
        'nodeB',
        'nodeC',
        'childA2',
        'b_new',
        'c1',
      ]);
    });
  });

  group('refreshChildren() cancellation rollback', () {
    for (final syncThrow in [false, true]) {
      final mode = syncThrow ? 'sync' : 'async';

      test('restores node + descendant tokens and _staleNodes so next '
          'loadChildren appends ($mode)', () async {
        final requests = <PageRequest>[];
        var cancelRefreshP = false;

        final controller = CollectionController<_TreeItem>(
          keyOf: (r) => r.id,
          parentKeyOf: (r) => r.parent,
          dataLoader: (request) {
            requests.add(request);
            final nodeId = request.extra?['nodeId'] as String?;
            if (nodeId == 'p' && cancelRefreshP) {
              cancelRefreshP = false;
              if (syncThrow) throw const PageLoadCancelled('p-cancelled');
              return Future.error(const PageLoadCancelled('p-cancelled'));
            }
            if (nodeId == 'p') {
              return Future.value(
                switch (request.token) {
                  EmptyToken() => const PageResponse(
                    items: [(id: 'c1', parent: 'p')],
                    nextToken: CursorToken('p-2'),
                    childHints: {'c1': true},
                  ),
                  CursorToken(cursor: 'p-2') => const PageResponse(
                    items: [(id: 'c2', parent: 'p')],
                    nextToken: PageToken.end,
                  ),
                  _ => throw StateError('unexpected p token ${request.token}'),
                },
              );
            }
            if (nodeId == 'c1') {
              return Future.value(
                switch (request.token) {
                  EmptyToken() => const PageResponse(
                    items: [(id: 'gc1', parent: 'c1')],
                    nextToken: OffsetToken(1),
                    childHints: {'gc1': true},
                  ),
                  OffsetToken(offset: 1) => const PageResponse(
                    items: [(id: 'gc2', parent: 'c1')],
                    nextToken: PageToken.end,
                  ),
                  _ => throw StateError('unexpected c1 token ${request.token}'),
                },
              );
            }
            if (nodeId == 'gc1') {
              return Future.value(
                const PageResponse(
                  items: [(id: 'ggc1', parent: 'gc1')],
                  nextToken: PageToken.end,
                ),
              );
            }
            return Future.value(
              const PageResponse(
                items: [(id: 'p', parent: null), (id: 'q', parent: null)],
                nextToken: PageToken.end,
                childHints: {'p': true},
              ),
            );
          },
        );
        addTearDown(controller.dispose);

        await controller.load();
        await controller.loadChildren('p');
        await controller.loadChildren('c1');
        await controller.loadChildren('gc1');
        expect(_treeIds(controller), ['p', 'q', 'c1', 'gc1', 'ggc1']);

        // Cancel refreshChildren('p')!
        cancelRefreshP = true;
        await expectLater(
          controller.refreshChildren('p'),
          throwsA(isA<PageLoadCancelled>()),
        );

        // Node p and all descendants restored cleanly.
        expect(
          controller.pagination.getState('p'),
          const EdgeState(token: CursorToken('p-2')),
        );
        expect(
          controller.pagination.getState('c1'),
          const EdgeState(token: OffsetToken(1)),
        );
        expect(
          controller.pagination.getState('gc1'),
          const EdgeState(token: EndToken(), status: LoadingStatus.exhausted),
        );

        // Next loadChildren on p and c1 APPEND without wiping!
        requests.clear();
        await controller.loadChildren('p');
        await controller.loadChildren('c1');
        expect(requests.map((r) => r.token).toList(), [
          const CursorToken('p-2'),
          const OffsetToken(1),
        ]);
        expect(_treeIds(controller), [
          'p',
          'q',
          'c1',
          'gc1',
          'ggc1',
          'c2',
          'gc2',
        ]);
      });
    }

    test('superseded refreshChildren #1 -> #2 cancelled restores pre-#1 '
        'tokens and clears _staleNodes', () async {
      final calls = <(PageRequest, Completer<PageResponse<_TreeItem>>)>[];
      final controller = CollectionController<_TreeItem>(
        keyOf: (r) => r.id,
        parentKeyOf: (r) => r.parent,
        dataLoader: (request) {
          final c = Completer<PageResponse<_TreeItem>>();
          calls.add((request, c));
          return c.future;
        },
      );
      addTearDown(controller.dispose);

      final fRoot = controller.load();
      calls
          .removeAt(0)
          .$2
          .complete(
            const PageResponse(
              items: [(id: 'p', parent: null)],
              nextToken: PageToken.end,
              childHints: {'p': true},
            ),
          );
      await fRoot;

      final fP = controller.loadChildren('p');
      calls
          .removeAt(0)
          .$2
          .complete(
            const PageResponse(
              items: [(id: 'c1', parent: 'p')],
              nextToken: CursorToken('p-2'),
              childHints: {'c1': true},
            ),
          );
      await fP;

      final fC1 = controller.loadChildren('c1');
      calls
          .removeAt(0)
          .$2
          .complete(
            const PageResponse(
              items: [(id: 'gc1', parent: 'c1')],
              nextToken: OffsetToken(3),
            ),
          );
      await fC1;

      final r1 = controller.refreshChildren('p');
      calls.removeAt(0);
      final r2 = controller.refreshChildren('p');
      calls.removeAt(0).$2.completeError(const PageLoadCancelled());

      await expectLater(r2, throwsA(isA<PageLoadCancelled>()));
      await r1;

      expect(controller.pagination.getToken('p'), const CursorToken('p-2'));
      expect(controller.pagination.getToken('c1'), const OffsetToken(3));

      final fNext = controller.loadChildren('p');
      expect(calls.single.$1.token, const CursorToken('p-2'));
      calls
          .removeAt(0)
          .$2
          .complete(
            const PageResponse(
              items: [(id: 'c2', parent: 'p')],
              nextToken: PageToken.end,
            ),
          );
      await fNext;
      expect(_treeIds(controller), ['p', 'c1', 'gc1', 'c2']);
    });

    test('refreshChildren cancelled after prior failed refreshChildren '
        'preserves error and stale replacement behavior', () async {
      final calls = <(PageRequest, Completer<PageResponse<_TreeItem>>)>[];
      final controller = CollectionController<_TreeItem>(
        keyOf: (r) => r.id,
        parentKeyOf: (r) => r.parent,
        dataLoader: (request) {
          final c = Completer<PageResponse<_TreeItem>>();
          calls.add((request, c));
          return c.future;
        },
      );
      addTearDown(controller.dispose);

      final fRoot = controller.load();
      calls
          .removeAt(0)
          .$2
          .complete(
            const PageResponse(
              items: [(id: 'p', parent: null)],
              nextToken: PageToken.end,
              childHints: {'p': true},
            ),
          );
      await fRoot;

      final fP = controller.loadChildren('p');
      calls
          .removeAt(0)
          .$2
          .complete(
            const PageResponse(
              items: [(id: 'old_c', parent: 'p')],
              nextToken: OffsetToken(1),
            ),
          );
      await fP;

      // First refreshChildren fails -> p is error + stale.
      final r1 = controller.refreshChildren('p');
      calls.removeAt(0).$2.completeError(StateError('down'));
      await expectLater(r1, throwsStateError);
      expect(controller.pagination.hasError('p'), isTrue);

      // Second refreshChildren cancels -> keeps error + stale.
      final r2 = controller.refreshChildren('p');
      calls.removeAt(0).$2.completeError(const PageLoadCancelled());
      await expectLater(r2, throwsA(isA<PageLoadCancelled>()));
      expect(controller.pagination.hasError('p'), isTrue);
      expect(controller.pagination.getState('p')!.retryCount, 1);

      // Next loadChildren('p') replaces old_c!
      final fRetry = controller.loadChildren('p');
      expect(calls.single.$1.token, PageToken.empty);
      calls
          .removeAt(0)
          .$2
          .complete(
            const PageResponse(
              items: [(id: 'new_c', parent: 'p')],
              nextToken: PageToken.end,
            ),
          );
      await fRetry;
      expect(_treeIds(controller), ['p', 'new_c']);
    });

    test(
      'refreshChildren cancelled AFTER outer refresh replaced all rows '
      'does not restore stale token and does not strand node in loading',
      () async {
        final calls = <(PageRequest, Completer<PageResponse<_TreeItem>>)>[];
        final controller = CollectionController<_TreeItem>(
          keyOf: (r) => r.id,
          parentKeyOf: (r) => r.parent,
          dataLoader: (request) {
            final c = Completer<PageResponse<_TreeItem>>();
            calls.add((request, c));
            return c.future;
          },
        );
        addTearDown(controller.dispose);

        final fRoot = controller.load();
        calls
            .removeAt(0)
            .$2
            .complete(
              const PageResponse(
                items: [(id: 'p', parent: null)],
                nextToken: PageToken.end,
                childHints: {'p': true},
              ),
            );
        await fRoot;

        final fP = controller.loadChildren('p');
        calls
            .removeAt(0)
            .$2
            .complete(
              const PageResponse(
                items: [(id: 'old_c', parent: 'p')],
                nextToken: CursorToken('p-old'),
              ),
            );
        await fP;

        // Start outer refresh and concurrent refreshChildren('p').
        final rTop = controller.refresh();
        final rTopComp = calls.removeAt(0).$2;
        final rP = controller.refreshChildren('p');
        final rPComp = calls.removeAt(0).$2;

        // Outer refresh lands first, replacing everything (dropping old_c).
        rTopComp.complete(
          const PageResponse(
            items: [(id: 'p', parent: null)],
            nextToken: PageToken.end,
            childHints: {'p': true},
          ),
        );
        await rTop;
        expect(_treeIds(controller), ['p']);
        expect(controller.pagination.isLoading('p'), isTrue);

        // Now refreshChildren('p') cancels!
        rPComp.completeError(const PageLoadCancelled());
        await expectLater(rP, throwsA(isA<PageLoadCancelled>()));

        // p MUST NOT be stuck in loading and MUST NOT restore p-old!
        expect(controller.pagination.isLoading('p'), isFalse);
        expect(controller.pagination.getToken('p'), PageToken.empty);
        expect(controller.pagination.canLoad('p'), isTrue);
      },
    );

    test('refreshChildren on grouped whole section cancelled restores '
        'token without wiping rows on next loadChildren', () async {
      final group = GroupManager<_GroupItem>(
        options: [
          GroupOption<_GroupItem, String>(
            id: 'team',
            valueBuilder: (r) => r.team,
          ),
        ],
      );
      var cancelNext = false;
      final requests = <PageRequest>[];
      final controller = CollectionController<_GroupItem>(
        keyOf: (r) => r.id,
        group: group,
        dataLoader: (request) async {
          requests.add(request);
          final section = request.extra?['nodeId'] as String?;
          if (section == 'team:a') {
            if (cancelNext) {
              cancelNext = false;
              throw const PageLoadCancelled();
            }
            return switch (request.token) {
              EmptyToken() => const PageResponse(
                items: [(id: 'a1', team: 'a')],
                nextToken: CursorToken('sec-a-2'),
              ),
              CursorToken(cursor: 'sec-a-2') => const PageResponse(
                items: [(id: 'a2', team: 'a')],
                nextToken: PageToken.end,
              ),
              _ => throw StateError('unexpected ${request.token}'),
            };
          }
          return const PageResponse(
            items: [],
            nextToken: PageToken.end,
            childHints: {'team:a': true},
          );
        },
      );
      addTearDown(() {
        controller.dispose();
        group.close();
      });

      await controller.load();
      await controller.loadChildren('team:a');
      expect(_groupIds(controller), ['a1']);

      cancelNext = true;
      await expectLater(
        controller.refreshChildren('team:a'),
        throwsA(isA<PageLoadCancelled>()),
      );
      expect(
        controller.pagination.getToken('team:a'),
        const CursorToken('sec-a-2'),
      );

      requests.clear();
      await controller.loadChildren('team:a');
      expect(requests.single.token, const CursorToken('sec-a-2'));
      expect(_groupIds(controller), ['a1', 'a2']);
    });

    test('refreshChildren cancelled preserves concurrent descendant load and '
        'restores loading descendant to idle', () async {
      final calls = <(PageRequest, Completer<PageResponse<_TreeItem>>)>[];
      final controller = CollectionController<_TreeItem>(
        keyOf: (r) => r.id,
        parentKeyOf: (r) => r.parent,
        dataLoader: (request) {
          final c = Completer<PageResponse<_TreeItem>>();
          calls.add((request, c));
          return c.future;
        },
      );
      addTearDown(controller.dispose);

      final fRoot = controller.load();
      calls
          .removeAt(0)
          .$2
          .complete(
            const PageResponse(
              items: [(id: 'p', parent: null)],
              nextToken: PageToken.end,
              childHints: {'p': true},
            ),
          );
      await fRoot;

      final fP = controller.loadChildren('p');
      calls
          .removeAt(0)
          .$2
          .complete(
            const PageResponse(
              items: [(id: 'c1', parent: 'p'), (id: 'c2', parent: 'p')],
              nextToken: CursorToken('p-2'),
              childHints: {'c1': true, 'c2': true},
            ),
          );
      await fP;

      final fC1 = controller.loadChildren('c1');
      calls
          .removeAt(0)
          .$2
          .complete(
            const PageResponse(
              items: [(id: 'gc1', parent: 'c1')],
              nextToken: OffsetToken(2),
            ),
          );
      await fC1;

      final fC2 = controller.loadChildren('c2');
      calls
          .removeAt(0)
          .$2
          .complete(
            const PageResponse(
              items: [(id: 'gc2', parent: 'c2')],
              nextToken: OffsetToken(4),
            ),
          );
      await fC2;

      // Put c2 in LoadingStatus.loading before refreshChildren('p').
      final oldC2Load = controller.loadChildren('c2');
      calls.removeAt(0); // handed over by refreshChildren('p')
      expect(controller.pagination.isLoading('c2'), isTrue);

      // Start refreshChildren('p'), then concurrently load c1 to completion!
      final rP = controller.refreshChildren('p');
      final rPComp = calls.removeAt(0).$2;
      final newC1 = controller.loadChildren('c1');
      calls
          .removeAt(0)
          .$2
          .complete(
            const PageResponse(
              items: [(id: 'gc1_new', parent: 'c1')],
              nextToken: CursorToken('c1-new'),
            ),
          );
      await newC1;

      // Cancel refreshChildren('p')!
      rPComp.completeError(const PageLoadCancelled());
      await expectLater(rP, throwsA(isA<PageLoadCancelled>()));
      await oldC2Load;

      // p rolled back; c1 kept its new landed state; c2 restored to idle with
      // OffsetToken(4) (never stranded in loading).
      expect(
        controller.pagination.getState('p'),
        const EdgeState(token: CursorToken('p-2')),
      );
      expect(
        controller.pagination.getState('c1'),
        const EdgeState(token: CursorToken('c1-new')),
      );
      expect(
        controller.pagination.getState('c2'),
        const EdgeState(token: OffsetToken(4)),
      );
      expect(controller.pagination.isAnyLoading, isFalse);
    });

    test('refresh cancelled on grouped whole and partial sections restores '
        'all section tokens without marking them stale', () async {
      final group = GroupManager<_GroupItem>(
        options: [
          GroupOption<_GroupItem, String>(
            id: 'team',
            valueBuilder: (r) => r.team,
          ),
        ],
      );
      var cancelTopRefresh = false;
      final requests = <PageRequest>[];
      final controller = CollectionController<_GroupItem>(
        keyOf: (r) => r.id,
        group: group,
        dataLoader: (request) async {
          requests.add(request);
          final section = request.extra?['nodeId'] as String?;
          if (section == 'team:whole') {
            return switch (request.token) {
              EmptyToken() => const PageResponse(
                items: [(id: 'w1', team: 'whole')],
                nextToken: CursorToken('w-2'),
              ),
              CursorToken(cursor: 'w-2') => const PageResponse(
                items: [(id: 'w2', team: 'whole')],
                nextToken: PageToken.end,
              ),
              _ => throw StateError('unexpected ${request.token}'),
            };
          }
          if (section == 'team:partial') {
            return switch (request.token) {
              EmptyToken() => const PageResponse(
                items: [(id: 'p2', team: 'partial')],
                nextToken: CursorToken('p-2'),
              ),
              CursorToken(cursor: 'p-2') => const PageResponse(
                items: [(id: 'p3', team: 'partial')],
                nextToken: PageToken.end,
              ),
              _ => throw StateError('unexpected ${request.token}'),
            };
          }
          if (cancelTopRefresh) {
            cancelTopRefresh = false;
            throw const PageLoadCancelled();
          }
          return const PageResponse(
            items: [(id: 'p1', team: 'partial')],
            nextToken: CursorToken('top-2'),
            childHints: {'team:whole': true, 'team:partial': true},
          );
        },
      );
      addTearDown(() {
        controller.dispose();
        group.close();
      });

      await controller.load();
      await controller.loadChildren('team:whole');
      await controller.loadChildren('team:partial');
      expect(_groupIds(controller), ['p1', 'w1', 'p2']);

      cancelTopRefresh = true;
      await expectLater(
        controller.refresh(),
        throwsA(isA<PageLoadCancelled>()),
      );

      expect(
        controller.pagination.getToken('trailing'),
        const CursorToken('top-2'),
      );
      expect(
        controller.pagination.getToken('team:whole'),
        const CursorToken('w-2'),
      );
      expect(
        controller.pagination.getToken('team:partial'),
        const CursorToken('p-2'),
      );

      // Next loadChildren on both whole and partial sections append cleanly!
      requests.clear();
      await controller.loadChildren('team:whole');
      await controller.loadChildren('team:partial');
      expect(requests.map((r) => r.token).toList(), [
        const CursorToken('w-2'),
        const CursorToken('p-2'),
      ]);
      expect(_groupIds(controller), ['p1', 'w1', 'p2', 'w2', 'p3']);
    });
  });

  group('skipEmptyPages cancellation and paused-chain handling', () {
    test('cancelling a paused skipEmptyPages chain followed synchronously by '
        'load(skipEmptyPages: true) starts a fresh load instead of joining '
        'the doomed chain', () async {
      final requests = <PageRequest>[];
      final page1 = Completer<PageResponse<String>>();
      final page2 = Completer<PageResponse<String>>();
      var call = 0;

      final controller = CollectionController<String>(
        keyOf: (s) => s,
        dataLoader: (request) {
          requests.add(request);
          call++;
          if (call == 1) return page1.future;
          if (call == 2) return page2.future;
          return Future.value(
            const PageResponse(items: ['unexpected'], nextToken: PageToken.end),
          );
        },
      );
      addTearDown(controller.dispose);

      // Start first skipEmptyPages load; page 1 returns empty with next token.
      final first = controller.load(skipEmptyPages: true);
      expect(requests, hasLength(1));
      page1.complete(
        const PageResponse(items: [], nextToken: CursorToken('p2')),
      );

      // Pump microtasks only (NOT timers / event-loop turns) so the first
      // chain finishes page 1 and pauses at `await Future<void>(() {})`.
      await Future<void>.microtask(() {});
      await Future<void>.microtask(() {});
      await Future<void>.microtask(() {});
      expect(requests, hasLength(1));
      expect(
        controller.pagination.getToken('trailing'),
        const CursorToken('p2'),
      );

      // Invalidate/reset the paused chain, then synchronously call
      // load(skipEmptyPages: true) in the same turn!
      controller.pagination.reset('trailing');
      final second = controller.load(skipEmptyPages: true);

      // Must have started a fresh request immediately rather than joining the
      // doomed first chain!
      expect(requests, hasLength(2));
      expect(requests[1].token, PageToken.empty);

      page2.complete(
        const PageResponse(items: ['fresh'], nextToken: PageToken.end),
      );
      await Future.wait([first, second]);
      expect(controller.sourceItems, ['fresh']);
      expect(requests, hasLength(2));
    });

    test('PageLoadCancelled on page 2 of skipEmptyPages restores page 1 '
        'token without error and allows immediate next load', () async {
      final requests = <PageRequest>[];
      var cancelSecond = true;

      final controller = CollectionController<String>(
        keyOf: (s) => s,
        dataLoader: (request) async {
          requests.add(request);
          return switch (request.token) {
            EmptyToken() => const PageResponse(
              items: [],
              nextToken: CursorToken('after-empty-1'),
            ),
            CursorToken(cursor: 'after-empty-1') =>
              cancelSecond
                  ? throw const PageLoadCancelled('stop-paging')
                  : const PageResponse(
                      items: ['found'],
                      nextToken: PageToken.end,
                    ),
            _ => throw StateError('unexpected ${request.token}'),
          };
        },
      );
      addTearDown(controller.dispose);

      await expectLater(
        controller.load(skipEmptyPages: true),
        throwsA(isA<PageLoadCancelled>()),
      );
      expect(
        controller.pagination.getState('trailing'),
        const EdgeState(token: CursorToken('after-empty-1')),
      );
      expect(controller.pagination.hasError('trailing'), isFalse);

      // Next skipEmptyPages load resumes cleanly from after-empty-1!
      cancelSecond = false;
      requests.clear();
      await controller.load(skipEmptyPages: true);
      expect(requests.single.token, const CursorToken('after-empty-1'));
      expect(controller.sourceItems, ['found']);
    });
  });

  group('Round-9 Blocker 1: _replacing prunes wiped descendants from '
      'rollbacks', () {
    for (final useRefreshChildren in [false, true]) {
      final mode = useRefreshChildren ? 'refreshChildren' : 'loadChildren';
      test('outer refresh + concurrent $mode(A) wiping B -> cancel refresh '
          'leaves B at empty EdgeState instead of resurrecting exhausted/stale '
          'state', () async {
        final calls = <(PageRequest, Completer<PageResponse<_TreeItem>>)>[];
        final controller = CollectionController<_TreeItem>(
          keyOf: (r) => r.id,
          parentKeyOf: (r) => r.parent,
          dataLoader: (request) {
            final c = Completer<PageResponse<_TreeItem>>();
            calls.add((request, c));
            return c.future;
          },
        );
        addTearDown(controller.dispose);

        final fRoot = controller.load();
        calls
            .removeAt(0)
            .$2
            .complete(
              const PageResponse(
                items: [(id: 'A', parent: null)],
                nextToken: CursorToken('top-2'),
                childHints: {'A': true},
              ),
            );
        await fRoot;

        final fA = controller.loadChildren('A');
        calls
            .removeAt(0)
            .$2
            .complete(
              const PageResponse(
                items: [(id: 'B', parent: 'A')],
                nextToken: CursorToken('a-2'),
                childHints: {'B': true},
              ),
            );
        await fA;

        final fB = controller.loadChildren('B');
        calls
            .removeAt(0)
            .$2
            .complete(
              const PageResponse(
                items: [(id: 'gc1', parent: 'B')],
                nextToken: PageToken.end,
              ),
            );
        await fB;
        expect(controller.pagination.isExhausted('B'), isTrue);

        // Start outer refresh (captures B as exhausted).
        final rTop = controller.refresh();
        final rTopComp = calls.removeAt(0).$2;

        // Concurrent replacing load on A drops gc1 and replaces B.
        final fAConc = useRefreshChildren
            ? controller.refreshChildren('A')
            : controller.loadChildren('A');
        calls
            .removeAt(0)
            .$2
            .complete(
              const PageResponse(
                items: [(id: 'B', parent: 'A')],
                nextToken: CursorToken('a-new'),
                childHints: {'B': true},
              ),
            );
        await fAConc;
        expect(_treeIds(controller), ['A', 'B']);
        expect(controller.pagination.getState('B'), const EdgeState());

        // Cancel outer refresh: must NOT resurrect B's exhausted state!
        rTopComp.completeError(const PageLoadCancelled());
        await expectLater(rTop, throwsA(isA<PageLoadCancelled>()));

        expect(controller.pagination.getState('B'), const EdgeState());
        expect(controller.pagination.isExhausted('B'), isFalse);
        expect(controller.pagination.canLoad('B'), isTrue);
        expect(
          controller.pagination.getToken('A'),
          const CursorToken('a-new'),
        );
        expect(
          controller.pagination.getToken('trailing'),
          const CursorToken('top-2'),
        );

        // Next loadChildren('B') starts cleanly from PageToken.empty.
        final fBNext = controller.loadChildren('B');
        expect(calls.single.$1.token, PageToken.empty);
        calls
            .removeAt(0)
            .$2
            .complete(
              const PageResponse(
                items: [(id: 'gc2', parent: 'B')],
                nextToken: PageToken.end,
              ),
            );
        await fBNext;
        expect(_treeIds(controller), ['A', 'B', 'gc2']);
      });
    }

    test(
      'outer refresh + concurrent loadChildren(A) wiping previously-stale '
      'B does not resurrect B in _staleNodes or OffsetToken on cancel',
      () async {
        final calls = <(PageRequest, Completer<PageResponse<_TreeItem>>)>[];
        final controller = CollectionController<_TreeItem>(
          keyOf: (r) => r.id,
          parentKeyOf: (r) => r.parent,
          dataLoader: (request) {
            final c = Completer<PageResponse<_TreeItem>>();
            calls.add((request, c));
            return c.future;
          },
        );
        addTearDown(controller.dispose);

        final fRoot = controller.load();
        calls
            .removeAt(0)
            .$2
            .complete(
              const PageResponse(
                items: [(id: 'A', parent: null)],
                nextToken: CursorToken('top-2'),
                childHints: {'A': true},
              ),
            );
        await fRoot;

        final fA = controller.loadChildren('A');
        calls
            .removeAt(0)
            .$2
            .complete(
              const PageResponse(
                items: [(id: 'B', parent: 'A')],
                nextToken: CursorToken('a-2'),
                childHints: {'B': true},
              ),
            );
        await fA;

        final fB = controller.loadChildren('B');
        calls
            .removeAt(0)
            .$2
            .complete(
              const PageResponse(
                items: [(id: 'gc1', parent: 'B')],
                nextToken: OffsetToken(5),
              ),
            );
        await fB;

        // Make B stale via a failed refreshChildren('B') before outer refresh.
        final failedB = controller.refreshChildren('B');
        calls.removeAt(0).$2.completeError(StateError('b-down'));
        await expectLater(failedB, throwsStateError);
        expect(controller.pagination.hasError('B'), isTrue);

        // Start outer refresh (captures B's error state & staleNodes entry).
        final rTop = controller.refresh();
        final rTopComp = calls.removeAt(0).$2;

        // Concurrent loadChildren('A') wipes B's children and adds gc_inline.
        final fAConc = controller.loadChildren('A');
        calls
            .removeAt(0)
            .$2
            .complete(
              const PageResponse(
                items: [
                  (id: 'B', parent: 'A'),
                  (id: 'gc_inline', parent: 'B'),
                ],
                nextToken: CursorToken('a-new'),
                childHints: {'B': true},
              ),
            );
        await fAConc;

        // Cancel outer refresh: B must NOT be resurrected as error or stale!
        rTopComp.completeError(const PageLoadCancelled());
        await expectLater(rTop, throwsA(isA<PageLoadCancelled>()));

        expect(controller.pagination.getState('B'), const EdgeState());
        expect(controller.pagination.hasError('B'), isFalse);
        expect(controller.pagination.canLoad('B'), isTrue);

        // Loading B now appends (does NOT wipe gc_inline as a stale replace).
        final fBNext = controller.loadChildren('B');
        expect(calls.single.$1.token, PageToken.empty);
        calls
            .removeAt(0)
            .$2
            .complete(
              const PageResponse(
                items: [(id: 'gc_more', parent: 'B')],
                nextToken: PageToken.end,
              ),
            );
        await fBNext;
        expect(_treeIds(controller), ['A', 'B', 'gc_inline', 'gc_more']);
      },
    );

    test('superseded refresh (r1 -> concurrent loadChildren(A) wipes B -> r2 '
        'supersedes r1 -> cancel r2) keeps B at empty EdgeState', () async {
      final calls = <(PageRequest, Completer<PageResponse<_TreeItem>>)>[];
      final controller = CollectionController<_TreeItem>(
        keyOf: (r) => r.id,
        parentKeyOf: (r) => r.parent,
        dataLoader: (request) {
          final c = Completer<PageResponse<_TreeItem>>();
          calls.add((request, c));
          return c.future;
        },
      );
      addTearDown(controller.dispose);

      final fRoot = controller.load();
      calls
          .removeAt(0)
          .$2
          .complete(
            const PageResponse(
              items: [(id: 'A', parent: null)],
              nextToken: CursorToken('top-2'),
              childHints: {'A': true},
            ),
          );
      await fRoot;

      final fA = controller.loadChildren('A');
      calls
          .removeAt(0)
          .$2
          .complete(
            const PageResponse(
              items: [(id: 'B', parent: 'A')],
              nextToken: CursorToken('a-2'),
              childHints: {'B': true},
            ),
          );
      await fA;

      final fB = controller.loadChildren('B');
      calls
          .removeAt(0)
          .$2
          .complete(
            const PageResponse(
              items: [(id: 'gc1', parent: 'B')],
              nextToken: PageToken.end,
            ),
          );
      await fB;

      // r1 starts; concurrent loadChildren(A) wipes B; r2 supersedes r1.
      final r1 = controller.refresh();
      calls.removeAt(0); // superseded by r2
      final fAConc = controller.loadChildren('A');
      calls
          .removeAt(0)
          .$2
          .complete(
            const PageResponse(
              items: [(id: 'B', parent: 'A')],
              nextToken: CursorToken('a-new'),
              childHints: {'B': true},
            ),
          );
      await fAConc;

      final r2 = controller.refresh();
      calls.removeAt(0).$2.completeError(const PageLoadCancelled());
      await expectLater(r2, throwsA(isA<PageLoadCancelled>()));
      await r1;

      expect(controller.pagination.getState('B'), const EdgeState());
      expect(controller.pagination.isExhausted('B'), isFalse);
      expect(controller.pagination.canLoad('B'), isTrue);
      expect(controller.pagination.getToken('A'), const CursorToken('a-new'));
      expect(
        controller.pagination.getToken('trailing'),
        const CursorToken('top-2'),
      );
    });

    for (final supersede in [false, true]) {
      for (final useRefreshChildren in [false, true]) {
        final mode = useRefreshChildren ? 'refreshChildren' : 'loadChildren';
        final label = supersede ? 'superseded' : 'direct';
        test('ancestor refreshChildren(A) ($label) + concurrent $mode(B) '
            'wiping C -> cancel keeps C at empty EdgeState', () async {
          final calls = <(PageRequest, Completer<PageResponse<_TreeItem>>)>[];
          final controller = CollectionController<_TreeItem>(
            keyOf: (r) => r.id,
            parentKeyOf: (r) => r.parent,
            dataLoader: (request) {
              final c = Completer<PageResponse<_TreeItem>>();
              calls.add((request, c));
              return c.future;
            },
          );
          addTearDown(controller.dispose);

          final fRoot = controller.load();
          calls
              .removeAt(0)
              .$2
              .complete(
                const PageResponse(
                  items: [(id: 'A', parent: null)],
                  nextToken: PageToken.end,
                  childHints: {'A': true},
                ),
              );
          await fRoot;

          final fA = controller.loadChildren('A');
          calls
              .removeAt(0)
              .$2
              .complete(
                const PageResponse(
                  items: [(id: 'B', parent: 'A')],
                  nextToken: CursorToken('a-2'),
                  childHints: {'B': true},
                ),
              );
          await fA;

          final fB = controller.loadChildren('B');
          calls
              .removeAt(0)
              .$2
              .complete(
                const PageResponse(
                  items: [(id: 'C', parent: 'B')],
                  nextToken: CursorToken('b-2'),
                  childHints: {'C': true},
                ),
              );
          await fB;

          final fC = controller.loadChildren('C');
          calls
              .removeAt(0)
              .$2
              .complete(
                const PageResponse(
                  items: [(id: 'ggc1', parent: 'C')],
                  nextToken: OffsetToken(7),
                ),
              );
          await fC;

          final rA1 = controller.refreshChildren('A');
          final rA1Comp = calls.removeAt(0).$2;

          // Concurrent replacing load on B wipes C's children.
          final fBConc = useRefreshChildren
              ? controller.refreshChildren('B')
              : controller.loadChildren('B');
          calls
              .removeAt(0)
              .$2
              .complete(
                const PageResponse(
                  items: [(id: 'C', parent: 'B')],
                  nextToken: CursorToken('b-new'),
                  childHints: {'C': true},
                ),
              );
          await fBConc;
          expect(controller.pagination.getState('C'), const EdgeState());

          if (supersede) {
            final rA2 = controller.refreshChildren('A');
            calls.removeAt(0).$2.completeError(const PageLoadCancelled());
            await expectLater(rA2, throwsA(isA<PageLoadCancelled>()));
            await rA1;
          } else {
            rA1Comp.completeError(const PageLoadCancelled());
            await expectLater(rA1, throwsA(isA<PageLoadCancelled>()));
          }

          expect(controller.pagination.getState('C'), const EdgeState());
          expect(controller.pagination.canLoad('C'), isTrue);
          expect(
            controller.pagination.getToken('B'),
            const CursorToken('b-new'),
          );
          expect(
            controller.pagination.getToken('A'),
            const CursorToken('a-2'),
          );
        });
      }
    }

    test('multi-level grouped sections: outer refresh + concurrent '
        'refreshChildren(outerGroup) wiping outerGroup/innerGroup -> cancel '
        'refresh keeps innerGroup at empty EdgeState', () async {
      final group = GroupManager<_NestedGroupItem>(
        options: [
          GroupOption<_NestedGroupItem, String>(
            id: 'dept',
            valueBuilder: (r) => r.dept,
          ),
          GroupOption<_NestedGroupItem, String>(
            id: 'team',
            valueBuilder: (r) => r.team,
          ),
        ],
      );
      final calls =
          <(PageRequest, Completer<PageResponse<_NestedGroupItem>>)>[];
      final controller = CollectionController<_NestedGroupItem>(
        keyOf: (r) => r.id,
        group: group,
        dataLoader: (request) {
          final c = Completer<PageResponse<_NestedGroupItem>>();
          calls.add((request, c));
          return c.future;
        },
      );
      addTearDown(() {
        controller.dispose();
        group.close();
      });

      final fTop = controller.load();
      calls
          .removeAt(0)
          .$2
          .complete(
            const PageResponse(
              items: [],
              nextToken: CursorToken('top-2'),
              childHints: {
                'dept:eng': true,
                'dept:eng/team:core': true,
              },
            ),
          );
      await fTop;

      final fInner = controller.loadChildren('dept:eng/team:core');
      calls
          .removeAt(0)
          .$2
          .complete(
            const PageResponse(
              items: [(id: 'c1', dept: 'eng', team: 'core')],
              nextToken: PageToken.end,
            ),
          );
      await fInner;
      expect(controller.pagination.isExhausted('dept:eng/team:core'), isTrue);

      // Start outer refresh (captures dept:eng/team:core as exhausted).
      final rTop = controller.refresh();
      final rTopComp = calls.removeAt(0).$2;

      // Concurrent refreshChildren on outer group replaces its descendants.
      final fOuter = controller.refreshChildren('dept:eng');
      calls
          .removeAt(0)
          .$2
          .complete(
            const PageResponse(
              items: [(id: 'i1', dept: 'eng', team: 'infra')],
              nextToken: CursorToken('eng-new'),
              childHints: {'dept:eng/team:core': true},
            ),
          );
      await fOuter;
      expect(
        controller.pagination.getState('dept:eng/team:core'),
        const EdgeState(),
      );

      // Cancel outer refresh: inner section must stay empty EdgeState!
      rTopComp.completeError(const PageLoadCancelled());
      await expectLater(rTop, throwsA(isA<PageLoadCancelled>()));

      expect(
        controller.pagination.getState('dept:eng/team:core'),
        const EdgeState(),
      );
      expect(controller.pagination.isExhausted('dept:eng/team:core'), isFalse);
      expect(controller.pagination.canLoad('dept:eng/team:core'), isTrue);
      expect(
        controller.pagination.getToken('dept:eng'),
        const CursorToken('eng-new'),
      );
      expect(
        controller.pagination.getToken('trailing'),
        const CursorToken('top-2'),
      );

      final fInnerNext = controller.loadChildren('dept:eng/team:core');
      expect(calls.single.$1.token, PageToken.empty);
      calls
          .removeAt(0)
          .$2
          .complete(
            const PageResponse(
              items: [(id: 'c2', dept: 'eng', team: 'core')],
              nextToken: PageToken.end,
            ),
          );
      await fInnerNext;
      expect(
        controller.sourceItems.map((r) => r.id).toList(),
        containsAll(['i1', 'c2']),
      );
    });
  });

  group('Round-9 Blocker 2: synchronous startLoad and loader throws', () {
    test('synchronous StateError from overlay.startLoad does not deadlock '
        'load/refresh or leak an unhandled Zone error', () async {
      final uncaught = <Object>[];
      var throwOnStart = true;
      final overlay = _ThrowingStartOverlay<String>(() {
        if (throwOnStart) throw StateError('overlay-boom');
      });
      final controller = CollectionController<String>(
        keyOf: (s) => s,
        overlay: overlay,
        dataLoader: (request) async => const PageResponse(
          items: ['ok'],
          nextToken: PageToken.end,
        ),
      );
      addTearDown(controller.dispose);

      await runZonedGuarded(
        () async {
          final f = controller.load();
          // Synchronously cleaned up on throw.
          expect(controller.pagination.isLoading('trailing'), isFalse);
          expect(controller.pagination.hasError('trailing'), isTrue);
          await expectLater(f, throwsStateError);

          // Subsequent load succeeds cleanly once startLoad stops throwing.
          throwOnStart = false;
          await controller.load();
          expect(controller.sourceItems, ['ok']);
          expect(controller.pagination.hasError('trailing'), isFalse);
        },
        (error, _) => uncaught.add(error),
      );
      await _flush();
      expect(uncaught, isEmpty);
    });

    test('synchronous PageLoadCancelled from overlay.startLoad restores prior '
        'state cleanly without deadlock or Zone leak', () async {
      final uncaught = <Object>[];
      var cancelOnStart = false;
      final overlay = _ThrowingStartOverlay<String>(() {
        if (cancelOnStart) throw const PageLoadCancelled('overlay-cancel');
      });
      final controller = CollectionController<String>(
        keyOf: (s) => s,
        overlay: overlay,
        dataLoader: (request) async => switch (request.token) {
          EmptyToken() => const PageResponse(
            items: ['a'],
            nextToken: CursorToken('p2'),
          ),
          CursorToken(cursor: 'p2') => const PageResponse(
            items: ['b'],
            nextToken: PageToken.end,
          ),
          _ => throw StateError('unexpected ${request.token}'),
        },
      );
      addTearDown(controller.dispose);

      await runZonedGuarded(
        () async {
          await controller.load();
          expect(
            controller.pagination.getToken('trailing'),
            const CursorToken('p2'),
          );

          cancelOnStart = true;
          final f = controller.refresh();
          expect(controller.pagination.isLoading('trailing'), isFalse);
          expect(controller.pagination.hasError('trailing'), isFalse);
          expect(
            controller.pagination.getToken('trailing'),
            const CursorToken('p2'),
          );
          await expectLater(f, throwsA(isA<PageLoadCancelled>()));

          // Subsequent load continues cleanly from p2.
          cancelOnStart = false;
          await controller.load();
          expect(controller.sourceItems, ['a', 'b']);
        },
        (error, _) => uncaught.add(error),
      );
      await _flush();
      expect(uncaught, isEmpty);
    });

    test('synchronous PageLoadCancelled thrown from loader clears isLoading '
        'and closes overlay synchronously before any microtask', () async {
      final uncaught = <Object>[];
      final overlay = _RecordingOverlay<String>();
      var syncCancel = false;
      final controller = CollectionController<String>(
        keyOf: (s) => s,
        overlay: overlay,
        dataLoader: (request) {
          if (syncCancel) throw const PageLoadCancelled('sync');
          return Future.value(
            switch (request.token) {
              EmptyToken() => const PageResponse(
                items: ['a'],
                nextToken: CursorToken('p2'),
              ),
              CursorToken(cursor: 'p2') => const PageResponse(
                items: ['b'],
                nextToken: PageToken.end,
              ),
              _ => throw StateError('unexpected ${request.token}'),
            },
          );
        },
      );
      addTearDown(controller.dispose);

      await runZonedGuarded(
        () async {
          await controller.load();
          overlay.log.clear();

          // Synchronous throw on load(): isLoading cleared & overlay closed
          // immediately before awaiting.
          syncCancel = true;
          final loadFuture = controller.load();
          expect(controller.pagination.isLoading('trailing'), isFalse);
          expect(controller.pagination.hasError('trailing'), isFalse);
          expect(
            controller.pagination.getToken('trailing'),
            const CursorToken('p2'),
          );
          expect(overlay.log, ['start', 'land', 'end']);
          await expectLater(loadFuture, throwsA(isA<PageLoadCancelled>()));

          // Synchronous throw on refresh(): rolls back synchronously too!
          overlay.log.clear();
          final refreshFuture = controller.refresh();
          expect(controller.pagination.isLoading('trailing'), isFalse);
          expect(controller.pagination.hasError('trailing'), isFalse);
          expect(
            controller.pagination.getToken('trailing'),
            const CursorToken('p2'),
          );
          expect(overlay.log, ['start', 'land', 'end']);
          await expectLater(refreshFuture, throwsA(isA<PageLoadCancelled>()));

          // Next load resumes from p2 cleanly.
          syncCancel = false;
          await controller.load();
          expect(controller.sourceItems, ['a', 'b']);
        },
        (error, _) => uncaught.add(error),
      );
      await _flush();
      expect(uncaught, isEmpty);
    });
  });
}

final class _ThrowingStartOverlay<T> implements CollectionOverlay<T> {
  _ThrowingStartOverlay(this._onStart);

  final void Function() _onStart;

  @override
  bool get isEmpty => false;

  @override
  Map<String, T> lay(Map<String, T> items, {required bool replaces}) => items;

  @override
  void removed(Iterable<String> keys) {}

  @override
  void Function(void Function() store) startLoad() {
    _onStart();
    return (store) => store();
  }
}
