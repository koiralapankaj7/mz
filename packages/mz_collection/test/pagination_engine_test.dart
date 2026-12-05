import 'dart:async';

import 'package:mz_collection/mz_collection.dart';
import 'package:mz_collection/pagination.dart' as paging;
import 'package:test/test.dart';

void main() {
  group('recovered development pagination contracts', () {
    test(
      'node loading forwards its scope and caller context to the loader',
      () async {
        PageRequest? observed;
        final controller = CollectionController<String>(
          keyOf: (item) => item,
          dataLoader: (request) async {
            observed = request;
            return const PageResponse.empty();
          },
        );
        addTearDown(controller.dispose);
        controller.pagination.setHint('group-a', hasMore: true);
        await controller.loadChildren('group-a');
        expect(observed!.extra, {'nodeId': 'group-a'});

        controller.pagination.reset('group-a');
        const context = {'parentId': 'department', 'groupId': 'group-a'};
        await controller.loadChildren('group-a', extra: context);
        expect(observed!.extra, {
          'nodeId': 'group-a',
          'parentId': 'department',
          'groupId': 'group-a',
        });
      },
    );

    test('collection loader receives every active grouping level', () async {
      final groups = GroupManager<String>(
        options: [
          GroupOption<String, String>(
            id: 'department',
            order: 0,
            valueBuilder: (item) => item,
          ),
          GroupOption<String, String>(
            id: 'team',
            order: 1,
            valueBuilder: (item) => item,
          ),
        ],
      );
      addTearDown(groups.dispose);
      PageRequest? observed;
      final controller = CollectionController<String>(
        keyOf: (item) => item,
        group: groups,
        dataLoader: (request) async {
          observed = request;
          return const PageResponse.empty();
        },
      );
      addTearDown(controller.dispose);
      await controller.load();
      expect(observed!.groups, const [
        GroupCriteria(id: 'department'),
        GroupCriteria(id: 'team', order: 1),
      ]);
    });

    test('typed requests satisfy the standalone paginator contract', () {
      const request = PageRequest(
        groups: [GroupCriteria(id: 'department', order: 0)],
        extra: {'parentId': 'department-1', 'triggerId': 'children-1'},
      );
      const paging.PaginationRequest contract = request;
      expect(contract.extra, request.extra);
      expect(contract.edge, request.edge);
      expect(contract.token, request.token);
      expect(contract.limit, 20);
    });

    test('nested grouping query retains every depth in order', () {
      const request = PageRequest(
        groups: [
          GroupCriteria(id: 'department', order: 0),
          GroupCriteria(id: 'team', order: 1),
        ],
      );
      final restored = PageRequest.fromQueryParams(request.toQueryParams());
      expect(restored.groups, request.groups);
      expect(request.toQueryParams()['group'], 'department:0,team:1');
      expect(request.hasGroups, isTrue);
    });

    test('single-group compatibility keeps its existing wire form', () {
      const request = PageRequest(group: GroupCriteria(id: 'department'));
      expect(request.toQueryParams()['group'], 'department');
      expect(request.group, const GroupCriteria(id: 'department'));
      expect(request.hasGroup, isTrue);
    });

    test('copy retains context and independently clears nested groups', () {
      const request = PageRequest(
        groups: [GroupCriteria(id: 'team', order: 1)],
        extra: {'parentId': 'department-1'},
      );
      final next = request.copyWith(token: const OffsetToken(20));
      expect(next.groups, request.groups);
      expect(next.extra, request.extra);
      expect(next.copyWith(clearGroups: true).groups, isNull);
      expect(next.copyWith(clearExtra: true).extra, isNull);
    });

    test(
      'equal context maps have equal hashes regardless of insertion order',
      () {
        const first = PageRequest(extra: {'parent': 'a', 'trigger': 'b'});
        const second = PageRequest(extra: {'trigger': 'b', 'parent': 'a'});
        expect(first, second);
        expect(first.hashCode, second.hashCode);
        expect(first, isNot(const PageRequest(extra: {'parent': 'other'})));
      },
    );

    test('nested depth participates in request identity', () {
      const outer = PageRequest(groups: [GroupCriteria(id: 'team')]);
      const inner = PageRequest(groups: [GroupCriteria(id: 'team', order: 1)]);
      expect(outer, isNot(inner));
    });

    test(
      'collection responses feed the original store with identical objects',
      () {
        final item = Object();
        const empty = PageResponse<Object>.empty();
        final response = PageResponse<Object>(
          items: [item],
          nextToken: const OffsetToken(1),
          consumedCount: 3,
        );
        final store = paging.PageStore<Object>();
        addTearDown(store.dispose);
        store.addResponse(response);
        expect(identical(store.items.single, item), isTrue);
        expect(response.hasMore, isTrue);
        expect(empty.consumedCount, 0);
      },
    );

    test('both libraries share one PageResponse and PageApplication', () {
      // Same declaration through either library: no cast, no subclass.
      const response = PageResponse<int>(
        items: [1],
        application: PageApplication.prepend,
      );
      expect(response, isA<paging.PageResponse<int>>());
      expect(PageResponse<int>, paging.PageResponse<int>);
      expect(PageApplication.replace, paging.PageApplication.replace);
      expect(response.application, PageApplication.prepend);
      expect(response.consumedCount, isNull);
    });
  });

  group('load(skipEmptyPages: true)', () {
    /// A loader that answers [empty] empty pages from memory, then a page
    /// of one item and the end. Logs each request in [log].
    DataLoader<String> loader(List<String> log, {int empty = 3}) =>
        (request) async {
          final at = switch (request.token) {
            OffsetToken(:final offset) => offset,
            _ => 0,
          };
          log.add('page $at');
          if (at < empty) {
            return PageResponse(
              items: const [],
              nextToken: OffsetToken(at + 1),
            );
          }
          return PageResponse(items: ['item $at'], nextToken: PageToken.end);
        };

    test('follows empty pages until one brings items, each in a new turn '
        'of the event loop', () async {
      final log = <String>[];
      final controller = CollectionController<String>(
        keyOf: (item) => item,
        dataLoader: loader(log),
      );
      addTearDown(controller.dispose);
      // A timer set before the load runs before its second page: the
      // empty pages answered from memory do not hold up the event loop.
      Timer.run(() => log.add('timer'));
      await controller.load(skipEmptyPages: true);
      expect(log, ['page 0', 'timer', 'page 1', 'page 2', 'page 3']);
      expect(controller.sourceItems, ['item 3']);
    });

    test('without it, one page', () async {
      final log = <String>[];
      final controller = CollectionController<String>(
        keyOf: (item) => item,
        dataLoader: loader(log),
      );
      addTearDown(controller.dispose);
      await controller.load();
      expect(log, ['page 0']);
    });

    test('stops at the end and at a failure', () async {
      final log = <String>[];
      final ended = CollectionController<String>(
        keyOf: (item) => item,
        dataLoader: (request) async {
          log.add('ended');
          return const PageResponse(items: [], nextToken: PageToken.end);
        },
      );
      addTearDown(ended.dispose);
      await ended.load(skipEmptyPages: true);
      expect(log, ['ended']);

      var calls = 0;
      final failing = CollectionController<String>(
        keyOf: (item) => item,
        dataLoader: (request) async {
          if (++calls == 2) throw StateError('down');
          return const PageResponse(items: [], nextToken: OffsetToken(1));
        },
      );
      addTearDown(failing.dispose);
      await expectLater(failing.load(skipEmptyPages: true), throwsStateError);
      expect(calls, 2);
      expect(failing.pagination.hasError(PaginationEdge.trailing.id), isTrue);
    });

    test('a second ask while the chain runs joins it', () async {
      final log = <String>[];
      final controller = CollectionController<String>(
        keyOf: (item) => item,
        dataLoader: loader(log),
      );
      addTearDown(controller.dispose);
      final joins = <Future<void>>[];
      // A listener that asks again each time a page lands, as a view does.
      controller.pagination.addChangeListener(() {
        if (controller.isDisposed) return;
        joins.add(controller.load(skipEmptyPages: true));
      });
      Timer.run(() => log.add('timer'));
      await controller.load(skipEmptyPages: true);
      await Future.wait(joins);
      expect(log, ['page 0', 'timer', 'page 1', 'page 2', 'page 3']);
    });

    test('a refresh during the chain takes over', () async {
      final log = <String>[];
      final controller = CollectionController<String>(
        keyOf: (item) => item,
        dataLoader: loader(log, empty: 100),
      );
      addTearDown(controller.dispose);
      final chain = controller.load(skipEmptyPages: true);
      await Future<void>(() {});
      final refresh = controller.refresh();
      await Future.wait([chain, refresh]);
      // The refresh began before the chain's second page: the chain asks
      // for none, and the refresh loads its one page.
      expect(log, ['page 0', 'page 0']);
    });
  });
}
