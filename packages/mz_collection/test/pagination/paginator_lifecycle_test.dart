import 'dart:async' show AsyncError;

import 'package:mz_collection/pagination.dart';
import 'package:test/test.dart';

class _ReentrantPaginator extends Paginator<int> {
  void Function()? application;

  @override
  Object? keyFor(PaginationRequest request) =>
      request.extra?['id'] ?? request.edge;

  @override
  void applyResponse(
    PaginationRequest request,
    PageResponse<int> response, {
    bool isDirty = true,
  }) => application?.call();
}

void main() {
  const request = BasicPaginationRequest();
  const response = PageResponse(
    items: [1],
    nextToken: EndToken(),
    totalCount: 99,
  );

  group('Original post-application lifecycle boundary', () {
    test('reset and new start inside application retain new loading state', () {
      final paginator = _ReentrantPaginator();
      addTearDown(paginator.dispose);
      final generation = paginator.onStart(request);
      paginator
        ..application = () {
          paginator
            ..reset()
            ..onStart(request);
        }
        ..onComplete(request, response, generation: generation);
      expect(paginator.isLoading, isTrue);
      expect(paginator.hasMore, isFalse);
      expect(paginator.maxOffset, isNull);
    });

    test('disposal inside application prevents flat metadata commit', () {
      final paginator = _ReentrantPaginator();
      final generation = paginator.onStart(request);
      paginator
        ..application = paginator.dispose
        ..onComplete(request, response, generation: generation);
      expect(paginator.isDisposed, isTrue);
      expect(paginator.maxOffset, isNull);
    });

    for (final cancel in [false, true]) {
      test('${cancel ? 'cancel all' : 'reset'} fences completion '
          'without generation', () {
        final paginator = _ReentrantPaginator();
        addTearDown(paginator.dispose);
        paginator
          ..application = cancel ? paginator.cancel : paginator.reset
          ..onComplete(request, response);
        expect(paginator.maxOffset, isNull);
        expect(paginator.hasMore, isFalse);
      });
    }

    test(
      'current-key cancellation during application prevents metadata commit',
      () {
        final paginator = _ReentrantPaginator();
        addTearDown(paginator.dispose);
        final generation = paginator.onStart(request);
        paginator
          ..application = () {
            paginator.cancel(key: request.edge);
          }
          ..onComplete(request, response, generation: generation);
        expect(paginator.maxOffset, isNull);
      },
    );

    test('unrelated-key cancellation keeps current application valid', () {
      final paginator = _ReentrantPaginator();
      addTearDown(paginator.dispose);
      const other = BasicPaginationRequest(extra: {'id': 'other'});
      paginator.onStart(other);
      final generation = paginator.onStart(request);
      paginator
        ..application = () {
          paginator.cancel(key: 'other');
        }
        ..onComplete(request, response, generation: generation);
      expect(paginator.maxOffset, 99);
      expect(paginator.hasMore, isFalse);
    });

    test(
      'original store listener reset also fences subsequent completion state',
      () {
        final store = PageStore<int>();
        final paginator = Paginator<int>.manual(store: store);
        addTearDown(store.dispose);
        addTearDown(paginator.dispose);
        store.addListener(() {
          paginator
            ..reset()
            ..onStart(request);
        });
        final generation = paginator.onStart(request);
        paginator.onComplete(request, response, generation: generation);
        expect(store.items, isEmpty);
        expect(paginator.isLoading, isTrue);
        expect(paginator.hasMore, isFalse);
        expect(paginator.maxOffset, isNull);
      },
    );
  });

  group('Use after dispose', () {
    late PageStore<int> store;
    late Paginator<int> paginator;
    late int storeNotifications;

    setUp(() {
      store = PageStore<int>()
        ..addResponse(const PageResponse(items: [1], nextToken: EndToken()));
      storeNotifications = 0;
      store.addListener(() => storeNotifications++);
      paginator = Paginator<int>.manual(store: store)..dispose();
      addTearDown(store.dispose);
    });

    test('onStart returns null and does not start loading', () {
      expect(paginator.onStart(request), isNull);
      expect(paginator.isLoading, isFalse);
    });

    test('onComplete leaves the injected store and metadata untouched', () {
      paginator.onComplete(
        request,
        const PageResponse(items: [2], nextToken: EndToken(), totalCount: 9),
      );
      expect(store.items, [1]);
      expect(storeNotifications, 0);
      expect(paginator.maxOffset, isNull);
      expect(paginator.hasMore, isFalse);
      expect(paginator.isLoading, isFalse);
    });

    test('onError records no error', () {
      paginator.onError(
        PageError(
          asyncError: AsyncError('boom', StackTrace.empty),
          request: request,
        ),
      );
      expect(paginator.hasError(key: request.edge), isFalse);
      expect(paginator.isLoading, isFalse);
    });

    test('reset keeps the injected store and flat state', () {
      paginator.reset();
      expect(store.items, [1]);
      expect(storeNotifications, 0);
      expect(paginator.hasMore, isFalse);
    });

    test('cancel is a no-op', () {
      expect(paginator.cancel, returnsNormally);
      expect(() => paginator.cancel(key: request.edge), returnsNormally);
      expect(paginator.isLoading, isFalse);
      expect(store.items, [1]);
    });

    test('owned store stays empty after a late completion', () {
      final owned = Paginator<int>.manual();
      final generation = owned.onStart(request);
      owned
        ..dispose()
        ..onComplete(request, response, generation: generation);
      expect(owned.currentOffset, 0);
      expect(owned.isLoading, isFalse);
    });
  });
}
