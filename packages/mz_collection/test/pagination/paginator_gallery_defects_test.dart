import 'dart:async';

import 'package:mz_collection/pagination.dart';
import 'package:test/test.dart';

const _trailing = BasicPaginationRequest(token: OffsetToken(0));
const _leading = BasicPaginationRequest(edge: PaginationEdge.leading);

PageError _errorFor(PaginationRequest request, [Object error = 'boom']) =>
    PageError(
      request: request,
      asyncError: AsyncError(error, StackTrace.empty),
    );

void main() {
  group('hasMore per edge', () {
    test('a leading page that ends keeps the trailing edge open', () {
      final paginator = Paginator<int>.infinite();
      addTearDown(paginator.dispose);
      paginator
        ..onComplete(
          _trailing,
          const PageResponse(items: [1, 2], nextToken: OffsetToken(2)),
        )
        ..onComplete(_leading, const PageResponse(items: [0]));

      expect(paginator.hasMoreFor(PaginationEdge.trailing), isTrue);
      expect(paginator.hasMoreFor(PaginationEdge.leading), isFalse);
      expect(paginator.hasMore, isTrue);
      expect(paginator.isEnabled(_trailing), isTrue);
      expect(paginator.isEnabled(_leading), isFalse);
    });

    test('hasMore is false once every completed edge has ended', () {
      final paginator = Paginator<int>.infinite();
      addTearDown(paginator.dispose);
      paginator
        ..onComplete(_trailing, const PageResponse(items: [1]))
        ..onComplete(_leading, const PageResponse(items: [0]));
      expect(paginator.hasMore, isFalse);
    });

    test('an edge that never completed has no known further pages', () {
      final paginator = Paginator<int>.manual();
      addTearDown(paginator.dispose);
      expect(paginator.hasMoreFor(PaginationEdge.trailing), isFalse);
    });
  });

  group('offsets follow loaded pages', () {
    test('loading every item moves first and last offset flags', () {
      final paginator = Paginator<int>.manual();
      addTearDown(paginator.dispose);
      expect(paginator.isFirstOffset, isTrue);
      expect(paginator.isLastOffset, isFalse);

      paginator.onComplete(
        _trailing,
        const PageResponse(items: [1, 2], totalCount: 2),
      );

      expect(paginator.isFirstOffset, isFalse);
      expect(paginator.isLastOffset, isTrue);
    });

    test('partial loads are neither first nor last', () {
      final paginator = Paginator<int>.manual();
      addTearDown(paginator.dispose);
      paginator.onComplete(
        _trailing,
        const PageResponse(
          items: [1, 2],
          nextToken: OffsetToken(2),
          totalCount: 5,
        ),
      );
      expect(paginator.isFirstOffset, isFalse);
      expect(paginator.isLastOffset, isFalse);
    });

    test('offsets follow the request token when application is custom', () {
      final paginator = _ReplacingPaginator();
      addTearDown(paginator.dispose);
      paginator.onComplete(
        const BasicPaginationRequest(token: OffsetToken(4)),
        const PageResponse(items: [5, 6], totalCount: 6),
      );
      expect(paginator.currentOffset, 0);
      expect(paginator.isFirstOffset, isFalse);
      expect(paginator.isLastOffset, isTrue);

      paginator.onComplete(
        const BasicPaginationRequest(token: OffsetToken(0)),
        const PageResponse(
          items: [1, 2],
          nextToken: OffsetToken(2),
          totalCount: 6,
        ),
      );
      expect(paginator.isLastOffset, isFalse);
    });

    test('reset returns to the first offset', () {
      final paginator = Paginator<int>.manual()
        ..onComplete(
          _trailing,
          const PageResponse(items: [1, 2], totalCount: 2),
        )
        ..reset();
      addTearDown(paginator.dispose);
      expect(paginator.isFirstOffset, isTrue);
      expect(paginator.isLastOffset, isFalse);
    });
  });

  group('default error key', () {
    test('error() and hasError() report the most recent error of any edge', () {
      final paginator = Paginator<int>.infinite();
      addTearDown(paginator.dispose);
      expect(paginator.hasError(), isFalse);
      expect(paginator.error(), isNull);

      final trailingError = _errorFor(_trailing);
      paginator.onError(trailingError);
      expect(paginator.hasError(), isTrue);
      expect(paginator.error(), same(trailingError));

      final leadingError = _errorFor(_leading);
      paginator.onError(leadingError);
      expect(paginator.error(), same(leadingError));

      paginator.invalidate(_leading);
      expect(paginator.error(), same(trailingError));
      paginator.invalidate(_trailing);
      expect(paginator.hasError(), isFalse);
    });
  });

  group('invalidate', () {
    test('notifies listeners when it clears state', () {
      final paginator = Paginator<int>.manual();
      addTearDown(paginator.dispose);
      var notifications = 0;
      paginator
        ..onError(_errorFor(_trailing))
        ..addListener(() => notifications++)
        ..invalidate(_trailing);
      expect(paginator.hasError(key: _trailing.edge), isFalse);
      expect(notifications, 1);
    });

    test('is ignored after dispose', () {
      final paginator = Paginator<int>.manual()..dispose();
      expect(() => paginator.invalidate(_trailing), returnsNormally);
    });
  });

  group('invalidateGeneration', () {
    test('clears only the generation that is still current', () {
      final paginator = Paginator<int>.manual();
      addTearDown(paginator.dispose);
      final older = paginator.onStart(_trailing)!;
      final newer = paginator.onStart(_trailing)!;
      var notifications = 0;
      paginator.addListener(() => notifications++);

      expect(paginator.invalidateGeneration(_trailing, older), isFalse);
      expect(paginator.isLoading, isTrue, reason: 'the newer load is kept');
      expect(notifications, 0);

      expect(paginator.invalidateGeneration(_trailing, newer), isTrue);
      expect(paginator.isLoading, isFalse);
      expect(notifications, 1);
    });

    test('clears the error its own generation recorded', () {
      final paginator = Paginator<int>.manual();
      addTearDown(paginator.dispose);
      final generation = paginator.onStart(_trailing)!;
      paginator.onError(_errorFor(_trailing), generation: generation);

      expect(paginator.invalidateGeneration(_trailing, generation), isTrue);
      expect(paginator.hasError(key: _trailing.edge), isFalse);
    });

    test('leaves other keys alone', () {
      final paginator = Paginator<int>.manual();
      addTearDown(paginator.dispose);
      final trailing = paginator.onStart(_trailing)!;
      paginator.onStart(_leading);

      expect(paginator.invalidateGeneration(_trailing, trailing), isTrue);
      expect(paginator.isLoading, isTrue, reason: 'leading still loads');
    });

    test('is a no-op once reset, cancel or dispose retired it', () {
      final reset = Paginator<int>.manual();
      addTearDown(reset.dispose);
      final beforeReset = reset.onStart(_trailing)!;
      reset.reset();
      final afterReset = reset.onStart(_trailing)!;
      expect(reset.invalidateGeneration(_trailing, beforeReset), isFalse);
      expect(reset.isLoading, isTrue);
      expect(afterReset, isNot(beforeReset));

      final cancelled = Paginator<int>.manual();
      addTearDown(cancelled.dispose);
      final generation = cancelled.onStart(_trailing)!;
      cancelled.cancel(key: _trailing.edge);
      expect(cancelled.invalidateGeneration(_trailing, generation), isFalse);

      final disposed = Paginator<int>.manual();
      final last = disposed.onStart(_trailing)!;
      disposed.dispose();
      expect(disposed.invalidateGeneration(_trailing, last), isFalse);
    });
  });

  group('hasMore before the first response', () {
    test('a fresh paginator and a reset paginator agree', () {
      final fresh = Paginator<int>.manual();
      addTearDown(fresh.dispose);
      final reset = Paginator<int>.manual()
        ..onComplete(
          _trailing,
          const PageResponse(items: [1], nextToken: OffsetToken(1)),
        )
        ..reset();
      addTearDown(reset.dispose);
      expect(fresh.hasMore, isFalse);
      expect(reset.hasMore, fresh.hasMore);
      expect(reset.isEnabled(_trailing), fresh.isEnabled(_trailing));
    });
  });

  group('cancel(key:)', () {
    test('keeps isLoading while another edge is in flight', () {
      final paginator = Paginator<int>.infinite();
      addTearDown(paginator.dispose);
      paginator
        ..onStart(_trailing)
        ..onStart(_leading)
        ..cancel(key: PaginationEdge.trailing);
      expect(paginator.isLoading, isTrue);
      paginator.cancel(key: PaginationEdge.leading);
      expect(paginator.isLoading, isFalse);
    });

    test('completing one edge keeps the other loading', () {
      final paginator = Paginator<int>.infinite();
      addTearDown(paginator.dispose);
      final trailing = paginator.onStart(_trailing);
      paginator
        ..onStart(_leading)
        ..onComplete(
          _trailing,
          const PageResponse(items: [1], nextToken: OffsetToken(1)),
          generation: trailing,
        );
      expect(paginator.isLoading, isTrue);
    });
  });

  group('PaginationState.restoreState after close', () {
    test('rejects the late write', () {
      final state = PaginationState(ids: ['a']);
      var notifications = 0;
      state
        ..addChangeListener(() => notifications++)
        ..close()
        ..restoreState(PaginationSnapshot.fromOffsets(const {'b': 4}));
      expect(state.ids, isEmpty);
      expect(state.captureState().isEmpty, isTrue);
      expect(notifications, 0);
    });
  });

  group('PaginationSnapshot', () {
    test('equal snapshots in any key order share a hashCode', () {
      final ab = PaginationSnapshot.fromOffsets(const {'a': 1, 'b': 2});
      final ba = PaginationSnapshot.fromOffsets(const {'b': 2, 'a': 1});
      expect(ab, ba);
      expect(ab.hashCode, ba.hashCode);
      expect({ab, ba}, hasLength(1));
    });

    test('fromQueryString skips malformed percent-encoding', () {
      final snapshot = PaginationSnapshot.fromQueryString(
        'page.trailing=90&page.bad=%zz&page.new=5&page.%zz=3'
        '&page.cut=%4&page.utf=%FF&page.é=7&page.x=é',
      );
      expect(snapshot.offsets, {'trailing': 90, 'new': 5});
    });

    test('fromQueryString decodes encoded ids', () {
      final snapshot = PaginationSnapshot.fromOffsets(const {'a b&c': 4});
      expect(
        PaginationSnapshot.fromQueryString(snapshot.toQueryString()),
        snapshot,
      );
    });
  });
}

class _ReplacingPaginator extends ManualPaginator<int> {
  List<int> visible = const [];

  @override
  void applyResponse(
    PaginationRequest request,
    PageResponse<int> response, {
    bool isDirty = true,
  }) {
    visible = response.items;
  }
}
