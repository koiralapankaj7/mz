import 'dart:async' show AsyncError;

import 'package:mz_collection/pagination.dart';
import 'package:test/test.dart';

void main() {
  group('Paginator factories', () {
    test('Paginator.infinite() builds an InfinitePaginator', () {
      final p = Paginator<int>.infinite();
      expect(p, isA<InfinitePaginator<int>>());
    });

    test('Paginator.manual() builds a ManualPaginator', () {
      final p = Paginator<int>.manual();
      expect(p, isA<ManualPaginator<int>>());
    });

    test('passing an external PageStore reuses it', () {
      final store = PageStore<int>()
        ..addResponse(const PageResponse(items: [1, 2], nextToken: EndToken()));
      final p = Paginator<int>.infinite(store: store);
      // currentOffset reflects the seeded store.
      expect(p.currentOffset, 2);
    });
  });

  group('Paginator lifecycle', () {
    test('onStart bumps generation and flips isLoading', () {
      final p = Paginator<int>.infinite();
      expect(p.isLoading, isFalse);
      final gen = p.onStart(const BasicPaginationRequest());
      expect(gen, isNotNull);
      expect(p.isLoading, isTrue);
    });

    test('onComplete adds items, clears loading, updates hasMore', () {
      final p = Paginator<int>.infinite();
      const request = BasicPaginationRequest();
      final gen = p.onStart(request);
      p.onComplete(
        request,
        const PageResponse(items: [1, 2, 3], nextToken: OffsetToken(3)),
        generation: gen,
      );
      expect(p.isLoading, isFalse);
      expect(p.hasMore, isTrue);
      expect(p.currentOffset, 3);
    });

    test('onComplete with stale generation is dropped', () {
      final p = Paginator<int>.infinite();
      const request = BasicPaginationRequest();
      final firstGen = p.onStart(request);
      // Newer request supersedes the in-flight one.
      p
        ..onStart(request)
        ..onComplete(
          request,
          const PageResponse(items: [42], nextToken: EndToken()),
          generation: firstGen,
        );
      // Stale completion is dropped — no items, still loading.
      expect(p.currentOffset, 0);
      expect(p.isLoading, isTrue);
    });

    test('onComplete with EndToken sets hasMore false', () {
      final p = Paginator<int>.infinite();
      const request = BasicPaginationRequest();
      final gen = p.onStart(request);
      p.onComplete(
        request,
        const PageResponse(items: [1], nextToken: EndToken()),
        generation: gen,
      );
      expect(p.hasMore, isFalse);
    });

    test('onError records the error keyed by edge', () {
      final p = Paginator<int>.infinite();
      const request = BasicPaginationRequest();
      p.onStart(request);
      final err = PageError(
        asyncError: AsyncError('boom', StackTrace.empty),
        request: request,
      );
      p.onError(err);
      expect(p.hasError(key: PaginationEdge.trailing), isTrue);
      expect(p.error(key: PaginationEdge.trailing), err);
      expect(p.isLoading, isFalse);
    });

    test('onError with stale generation is dropped', () {
      final p = Paginator<int>.infinite();
      const request = BasicPaginationRequest();
      final firstGen = p.onStart(request);
      p.onStart(request); // bumps generation
      final err = PageError(
        asyncError: AsyncError('boom', StackTrace.empty),
        request: request,
      );
      p.onError(err, generation: firstGen);
      expect(p.hasError(key: PaginationEdge.trailing), isFalse);
    });

    test('cancel(key) removes pending generation for that key only', () {
      final p = Paginator<int>.infinite();
      const trailing = BasicPaginationRequest();
      const leading = BasicPaginationRequest(edge: PaginationEdge.leading);
      p
        ..onStart(trailing)
        ..onStart(leading)
        ..cancel(key: PaginationEdge.trailing);
      // Subsequent stale `onComplete` for trailing is now dropped,
      // but a stale leading isn't (its generation still matches), so the
      // paginator is still loading.
      expect(p.isLoading, isTrue);
    });

    test('cancel() with no key clears every generation', () {
      final p = Paginator<int>.infinite();
      const request = BasicPaginationRequest();
      p
        ..onStart(request)
        ..cancel();
      expect(p.isLoading, isFalse);
    });

    test('isEnabled reflects hasMore, isLoading, and error state', () {
      final p = Paginator<int>.infinite();
      const request = BasicPaginationRequest();
      final gen = p.onStart(request);
      p.onComplete(
        request,
        const PageResponse(items: [1], nextToken: OffsetToken(1)),
        generation: gen,
      );
      expect(p.isEnabled(request), isTrue);

      // Mark loading — disabled.
      p.onStart(request);
      expect(p.isEnabled(request), isFalse);

      // Exhausted — disabled even when idle.
      final gen2 = p.onStart(request);
      p.onComplete(
        request,
        const PageResponse(items: [], nextToken: EndToken()),
        generation: gen2,
      );
      expect(p.isEnabled(request), isFalse);
    });

    test('reset clears items, errors, generations, and triggers', () {
      final p = Paginator<int>.infinite();
      const request = BasicPaginationRequest();
      final gen = p.onStart(request);
      p
        ..onComplete(
          request,
          const PageResponse(items: [1, 2], nextToken: OffsetToken(2)),
          generation: gen,
        )
        ..onError(
          PageError(
            asyncError: AsyncError('err', StackTrace.empty),
            request: request,
          ),
        );
      p.triggers
        ..register('group-a')
        ..startLoading('group-a');

      p.reset();

      expect(p.currentOffset, 0);
      expect(p.isLoading, isFalse);
      expect(p.hasError(key: PaginationEdge.trailing), isFalse);
      expect(p.triggers.isLoading('group-a'), isFalse);
    });
  });

  group('Paginator.triggers', () {
    test('exposes a PaginationState scoped to trigger ids', () {
      final p = Paginator<int>.infinite();
      expect(p.triggers, isA<PaginationState>());
      p.triggers.register('group-a');
      expect(p.triggers.isRegistered('group-a'), isTrue);
      expect(p.triggers.isRegistered('group-b'), isFalse);
    });

    test('reset clears all trigger states', () {
      final p = Paginator<int>.infinite();
      p.triggers
        ..register('a')
        ..register('b')
        ..startLoading('a');
      p.reset();
      expect(p.triggers.isLoading('a'), isFalse);
    });
  });

  group('InfinitePaginator', () {
    test('direction defaults to trailing', () {
      final p = InfinitePaginator<int>();
      expect(p.direction, PaginationEdge.trailing);
    });

    test('setting direction notifies listeners', () {
      final p = InfinitePaginator<int>();
      var notifications = 0;
      p
        ..addListener(() => notifications++)
        ..direction = PaginationEdge.leading;
      expect(notifications, 1);
      // Setting the same value is a no-op.
      p.direction = PaginationEdge.leading;
      expect(notifications, 1);
    });

    test('hasPrev defaults to true and resets to true', () {
      final p = InfinitePaginator<int>()..reset(isDirty: false);
      expect(p.hasPrev, isTrue);
    });
  });

  group('ManualPaginator', () {
    test('builds a paginator without flat-edge driver fields', () {
      final p = ManualPaginator<int>();
      // Base API still works — manual just doesn't have a direction
      // notion.
      expect(p, isA<Paginator<int>>());
      expect(p.isLoading, isFalse);
      expect(p.hasMore, isFalse);
    });
  });

  group('Paginator.dispose', () {
    test('disposes the triggers PaginationState', () {
      final p = Paginator<int>.infinite();
      p.triggers.register('a');
      p.dispose();
      // After dispose, the underlying paginator is marked disposed.
      // Re-disposing should be a safe no-op (defensive contract).
      expect(p.dispose, returnsNormally);
    });
  });
}
