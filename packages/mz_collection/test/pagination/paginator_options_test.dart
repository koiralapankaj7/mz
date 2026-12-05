import 'dart:async' show AsyncError;

import 'package:mz_collection/pagination.dart';
import 'package:test/test.dart';

const _trailing = BasicPaginationRequest();
const _leading = BasicPaginationRequest(edge: PaginationEdge.leading);

PageError _error(PaginationRequest request) => PageError(
  asyncError: AsyncError('boom', StackTrace.empty),
  request: request,
);

/// Keeps its pages in caller-owned storage instead of its [PageStore].
class _OwnStoragePaginator extends ManualPaginator<int> {
  final storage = <int>[];
  final seenOnNotify = <int>[];

  @override
  void applyResponse(
    PaginationRequest request,
    PageResponse<int> response, {
    bool isDirty = true,
  }) => storage.addAll(response.items);

  @override
  void clearStore() => storage.clear();
}

void main() {
  group('singleFlight', () {
    test('defaults to false; the factories and subclasses accept it', () {
      expect(Paginator<int>.manual().singleFlight, isFalse);
      expect(Paginator<int>.infinite().singleFlight, isFalse);
      expect(Paginator<int>.manual(singleFlight: true).singleFlight, isTrue);
      expect(Paginator<int>.infinite(singleFlight: true).singleFlight, isTrue);
      expect(ManualPaginator<int>(singleFlight: true).singleFlight, isTrue);
      expect(InfinitePaginator<int>(singleFlight: true).singleFlight, isTrue);
    });

    test('a start while a request is in flight is ignored', () {
      final paginator = InfinitePaginator<int>(singleFlight: true);
      addTearDown(paginator.dispose);
      var notified = 0;
      paginator
        ..onError(_error(_leading))
        ..addListener(() => notified++);

      final first = paginator.onStart(_trailing);
      expect(first, isNotNull);
      expect(notified, 1);

      expect(paginator.onStart(_leading), isNull);
      expect(paginator.onStart(_trailing), isNull);
      expect(notified, 1);
      // The ignored start left the leading error in place.
      expect(paginator.hasError(key: PaginationEdge.leading), isTrue);

      // The first request is still current.
      paginator.onComplete(
        _trailing,
        const PageResponse(items: [1], nextToken: OffsetToken(1)),
        generation: first,
      );
      expect(paginator.currentOffset, 1);
      expect(paginator.isLoading, isFalse);
    });

    test('completion, failure or invalidation of any key ends it', () {
      final paginator = InfinitePaginator<int>(singleFlight: true);
      addTearDown(paginator.dispose);

      paginator
        ..onStart(_trailing)
        ..onComplete(_leading, null);
      expect(paginator.isLoading, isFalse);

      paginator
        ..onStart(_trailing)
        ..onError(_error(_leading));
      expect(paginator.isLoading, isFalse);
      expect(paginator.hasError(key: PaginationEdge.trailing), isFalse);

      paginator.onStart(_trailing);
      var notified = 0;
      paginator
        ..addListener(() => notified++)
        ..invalidate(_leading);
      expect(paginator.isLoading, isFalse);
      expect(paginator.hasError(key: PaginationEdge.leading), isFalse);
      expect(notified, 1);
    });

    test('without it each key loads on its own', () {
      final paginator = InfinitePaginator<int>();
      addTearDown(paginator.dispose);
      expect(paginator.onStart(_trailing), isNotNull);
      expect(paginator.onStart(_leading), isNotNull);
      paginator.onComplete(_leading, null);
      expect(paginator.isLoading, isTrue);
      paginator.invalidate(_leading);
      expect(paginator.isLoading, isTrue);
    });
  });

  group('invalidate(isDirty: false)', () {
    test('clears loading and the error without notifying', () {
      final paginator = ManualPaginator<int>()
        ..onError(_error(_trailing))
        ..onStart(_leading);
      addTearDown(paginator.dispose);
      var notified = 0;
      paginator
        ..addListener(() => notified++)
        ..invalidate(_trailing, isDirty: false)
        ..invalidate(_leading, isDirty: false);
      expect(notified, 0);
      expect(paginator.hasError(), isFalse);
      expect(paginator.isLoading, isFalse);
    });
  });

  group('reset(reopen:)', () {
    test('reopened edges report more pages until they complete', () {
      final paginator = ManualPaginator<int>()
        ..onComplete(
          _trailing,
          const PageResponse(items: [1], nextToken: EndToken()),
        )
        ..onComplete(
          _leading,
          const PageResponse(items: [0], nextToken: OffsetToken(1)),
        );
      addTearDown(paginator.dispose);
      expect(paginator.isEnabled(_trailing), isFalse);

      paginator.reset(reopen: const [PaginationEdge.trailing]);
      expect(paginator.hasMoreFor(PaginationEdge.trailing), isTrue);
      expect(paginator.hasMoreFor(PaginationEdge.leading), isFalse);
      expect(paginator.hasMore, isTrue);
      expect(paginator.isEnabled(_trailing), isTrue);
      expect(paginator.isEnabled(_leading), isFalse);

      paginator.onComplete(
        _trailing,
        const PageResponse(items: [1], nextToken: EndToken()),
      );
      expect(paginator.hasMore, isFalse);

      // Without reopen every edge is closed.
      paginator.reset();
      expect(paginator.hasMore, isFalse);
    });

    test('InfinitePaginator forwards it', () {
      final paginator = InfinitePaginator<int>()
        ..reset(reopen: const [PaginationEdge.leading]);
      addTearDown(paginator.dispose);
      expect(paginator.hasMoreFor(PaginationEdge.leading), isTrue);
      expect(paginator.hasPrev, isTrue);
    });
  });

  group('clearStore', () {
    test('the default empties the PageStore on reset', () {
      final store = PageStore<int>();
      final paginator = ManualPaginator<int>(store: store)
        ..onComplete(_trailing, const PageResponse(items: [1, 2]));
      addTearDown(paginator.dispose);
      var storeNotified = 0;
      store.addListener(() => storeNotified++);
      paginator.reset();
      expect(store.isEmpty, isTrue);
      expect(storeNotified, 0);
    });

    test('an override empties caller-owned storage before notifying', () {
      final paginator = _OwnStoragePaginator()
        ..onComplete(_trailing, const PageResponse(items: [1, 2]));
      addTearDown(paginator.dispose);
      expect(paginator.storage, [1, 2]);
      paginator
        ..addListener(
          () => paginator.seenOnNotify.add(paginator.storage.length),
        )
        ..reset();
      expect(paginator.storage, isEmpty);
      expect(paginator.seenOnNotify, [0]);
    });
  });
}
