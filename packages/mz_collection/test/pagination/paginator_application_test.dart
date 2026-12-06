import 'dart:async';

import 'package:mz_collection/pagination.dart';
import 'package:test/test.dart';

class _ApplyingPaginator extends Paginator<int> {
  _ApplyingPaginator({super.store, super.triggers});

  final applications = <(PaginationRequest, PageResponse<int>, bool)>[];

  @override
  Object? keyFor(PaginationRequest request) =>
      request.extra?['id'] ?? request.edge;

  @override
  void applyResponse(
    PaginationRequest request,
    PageResponse<int> response, {
    bool isDirty = true,
  }) {
    applications.add((request, response, isDirty));
  }
}

void main() {
  group('Original paginator integration seams', () {
    test('default application retains append/prepend and quiet behavior', () {
      final store = PageStore<int>();
      final paginator = Paginator<int>.manual(store: store);
      addTearDown(store.dispose);
      addTearDown(paginator.dispose);
      paginator
        ..onComplete(
          const BasicPaginationRequest(),
          const PageResponse(items: [2], nextToken: OffsetToken(1)),
        )
        ..onComplete(
          const BasicPaginationRequest(edge: PaginationEdge.leading),
          const PageResponse(items: [1], nextToken: EndToken()),
          isDirty: false,
        );
      expect(store.items, [1, 2]);
    });

    test('factories and infinite subclass retain injected state identity', () {
      final state = PaginationState();
      addTearDown(state.dispose);
      final manual = Paginator<int>.manual(triggers: state);
      final infinite = Paginator<int>.infinite(triggers: state);
      addTearDown(manual.dispose);
      addTearDown(infinite.dispose);
      expect(manual.triggers, same(state));
      expect(infinite.triggers, same(state));
    });

    test('teardown disposes owned state and preserves injected listeners', () {
      final owned = Paginator<int>.manual();
      final ownedState = owned.triggers;
      owned.dispose();
      expect(ownedState.isDisposed, isTrue);
      final external = PaginationState();
      addTearDown(external.dispose);
      var notifications = 0;
      external.addChangeListener(() => notifications++);
      Paginator<int>.manual(triggers: external).dispose();
      external.register('node');
      expect(external.isDisposed, isFalse);
      expect(notifications, 1);
    });

    test(
      'reset leaves external contexts untouched unless explicitly scoped',
      () {
        final state = PaginationState(ids: ['a', 'b']);
        addTearDown(state.dispose);
        state
          ..complete('a', nextToken: const OffsetToken(10))
          ..fail('b', 'failure');
        final paginator = InfinitePaginator<int>(triggers: state);
        addTearDown(paginator.dispose);
        paginator.reset();
        expect(state.getToken('a'), const OffsetToken(10));
        expect(state.hasError('b'), isTrue);
        paginator.reset(triggerIds: ['a']);
        expect(state.getToken('a').isEmpty, isTrue);
        expect(state.hasError('b'), isTrue);
        expect(state.count, 2);
      },
    );

    test('owned default reset still resets every trigger context', () {
      final paginator = Paginator<int>.manual();
      addTearDown(paginator.dispose);
      paginator.triggers
        ..register('a')
        ..register('b')
        ..complete('a', nextToken: const OffsetToken(10))
        ..fail('b', 'failure');
      paginator.reset();
      expect(paginator.triggers.getToken('a').isEmpty, isTrue);
      expect(paginator.triggers.hasError('b'), isFalse);
    });

    test(
      'override applies exact response/request once without store writes',
      () {
        final store = PageStore<int>();
        final state = PaginationState();
        addTearDown(state.dispose);
        final paginator = _ApplyingPaginator(store: store, triggers: state);
        addTearDown(store.dispose);
        addTearDown(paginator.dispose);
        const request = BasicPaginationRequest(extra: {'id': 'node'});
        const response = PageResponse(items: [7], nextToken: OffsetToken(8));
        final generation = paginator.onStart(request);
        paginator.onComplete(
          request,
          response,
          generation: generation,
          isDirty: false,
        );
        expect(paginator.applications, [(request, response, false)]);
        expect(store.items, isEmpty);
        expect(paginator.hasMore, isTrue);
        expect(paginator.isLoading, isFalse);
      },
    );

    test(
      'per-ID cancellation fences applications and errors independently',
      () {
        final paginator = _ApplyingPaginator();
        addTearDown(paginator.dispose);
        const a = BasicPaginationRequest(extra: {'id': 'a'});
        const b = BasicPaginationRequest(extra: {'id': 'b'});
        final aGeneration = paginator.onStart(a);
        final bGeneration = paginator.onStart(b);
        paginator
          ..cancel(key: 'a')
          ..onComplete(
            a,
            const PageResponse(items: [1]),
            generation: aGeneration,
          )
          ..onError(
            PageError(
              request: a,
              asyncError: AsyncError('late', StackTrace.empty),
            ),
            generation: aGeneration,
          )
          ..onComplete(
            b,
            const PageResponse(items: [2]),
            generation: bGeneration,
          );
        expect(paginator.applications.length, 1);
        expect(paginator.applications.single.$1, same(b));
        expect(paginator.hasError(key: 'a'), isFalse);
      },
    );

    test('reset supersession and disposal fence application hook', () {
      final paginator = _ApplyingPaginator();
      const request = BasicPaginationRequest();
      final old = paginator.onStart(request);
      paginator.reset();
      final current = paginator.onStart(request);
      paginator.onComplete(
        request,
        const PageResponse(items: [1]),
        generation: old,
      );
      expect(paginator.applications, isEmpty);
      paginator
        ..dispose()
        ..onComplete(
          request,
          const PageResponse(items: [2]),
          generation: current,
        );
      expect(paginator.applications, isEmpty);
    });
  });
}
