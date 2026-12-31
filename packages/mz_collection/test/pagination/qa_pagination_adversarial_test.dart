// Adversarial QA hardening tests for standalone
// `package:mz_collection/pagination.dart`.
// Intentionally imports ONLY `pagination.dart` to prove zero dependency on
// collection internals.

import 'dart:async';

import 'package:mz_collection/pagination.dart';
import 'package:test/test.dart';

void main() {
  group('PageToken equality & value semantics', () {
    test('non-const EmptyToken and EndToken equal PageToken constants', () {
      // Intentionally construct non-const instances to test value equality.
      // ignore: prefer_const_constructors
      EmptyToken makeEmpty() => EmptyToken();
      // Intentionally construct non-const instances to test value equality.
      // ignore: prefer_const_constructors
      EndToken makeEnd() => EndToken();

      final e1 = makeEmpty();
      final e2 = makeEmpty();
      expect(e1, equals(PageToken.empty));
      expect(e1, equals(e2));
      expect(e1.hashCode, equals(PageToken.empty.hashCode));

      final end1 = makeEnd();
      final end2 = makeEnd();
      expect(end1, equals(PageToken.end));
      expect(end1, equals(end2));
      expect(end1.hashCode, equals(PageToken.end.hashCode));

      final tokens = <PageToken>{e1, e2, PageToken.empty, end1, PageToken.end};
      expect(tokens, hasLength(2));
    });
  });

  group('Paginator stale generation & singleFlight races', () {
    test('late onComplete and onError after cancel() are rejected', () {
      final store = PageStore<int>();
      final paginator = Paginator<int>.manual(store: store);
      addTearDown(() {
        paginator.dispose();
        store.dispose();
      });

      const req = BasicPaginationRequest();
      final gen = paginator.onStart(req)!;
      expect(paginator.isLoading, isTrue);

      paginator.cancel(key: req.edge);
      expect(paginator.isLoading, isFalse);

      // Late completion for cancelled generation MUST be ignored.
      paginator.onComplete(
        req,
        const PageResponse(items: [999], nextToken: OffsetToken(1)),
        generation: gen,
      );
      expect(store.items, isEmpty);
      expect(paginator.currentOffset, 0);

      // Late error for cancelled generation MUST be ignored.
      paginator.onError(
        PageError(
          asyncError: AsyncError(StateError('stale'), StackTrace.empty),
          request: req,
        ),
        generation: gen,
      );
      expect(paginator.hasError(), isFalse);
    });

    test(
      'invalidateGeneration() clears current error without touching newer '
      'generations, and rejects cancelled generations',
      () {
        final store = PageStore<int>();
        final paginator = Paginator<int>.manual(store: store);
        addTearDown(() {
          paginator.dispose();
          store.dispose();
        });

        const req = BasicPaginationRequest();
        final gen1 = paginator.onStart(req)!;
        paginator.onError(
          PageError(
            asyncError: AsyncError(StateError('fail-1'), StackTrace.empty),
            request: req,
          ),
          generation: gen1,
        );
        expect(paginator.hasError(), isTrue);
        expect(paginator.invalidateGeneration(req, gen1), isTrue);
        expect(paginator.hasError(), isFalse);

        // Newer generation supersedes gen1; stale invalidateGeneration is a
        // no-op.
        final gen2 = paginator.onStart(req)!;
        expect(paginator.invalidateGeneration(req, gen1), isFalse);
        expect(paginator.isLoading, isTrue);

        // cancel() retires gen2 so invalidateGeneration returns false and
        // late completion is dropped.
        paginator.cancel(key: req.edge);
        expect(paginator.invalidateGeneration(req, gen2), isFalse);
        paginator.onComplete(
          req,
          const PageResponse(items: [42], nextToken: OffsetToken(1)),
          generation: gen2,
        );
        expect(store.items, isEmpty);
      },
    );

    test(
      'onError retires active generation so late onComplete/onError are '
      'dropped while invalidateGeneration still clears its error once',
      () {
        final store = PageStore<int>();
        final paginator = Paginator<int>.manual(store: store);
        addTearDown(() {
          paginator.dispose();
          store.dispose();
        });

        const req = BasicPaginationRequest();
        final gen = paginator.onStart(req)!;
        final err1 = PageError(
          asyncError: AsyncError(StateError('err-1'), StackTrace.empty),
          request: req,
        );
        final err2 = PageError(
          asyncError: AsyncError(StateError('err-2'), StackTrace.empty),
          request: req,
        );
        paginator.onError(err1, generation: gen);
        expect(paginator.isLoading, isFalse);
        expect(paginator.error(), equals(err1));

        // Late onComplete for failed generation MUST be rejected.
        paginator.onComplete(
          req,
          const PageResponse(items: [99], nextToken: OffsetToken(1)),
          generation: gen,
        );
        expect(store.items, isEmpty);
        expect(paginator.error(), equals(err1));

        // Duplicate onError for failed generation MUST NOT overwrite err1.
        paginator.onError(err2, generation: gen);
        expect(paginator.error(), equals(err1));

        // First invalidateGeneration clears err1; second returns false.
        expect(paginator.invalidateGeneration(req, gen), isTrue);
        expect(paginator.hasError(), isFalse);
        expect(paginator.invalidateGeneration(req, gen), isFalse);

        // Late callbacks AFTER invalidateGeneration MUST still be rejected.
        paginator.onComplete(
          req,
          const PageResponse(items: [100], nextToken: OffsetToken(1)),
          generation: gen,
        );
        paginator.onError(err2, generation: gen);
        expect(store.items, isEmpty);
        expect(paginator.hasError(), isFalse);

        // cancel() also clears settled error generation.
        final genCancel = paginator.onStart(req)!;
        paginator.onError(err1, generation: genCancel);
        paginator.cancel(key: req.edge);
        expect(paginator.invalidateGeneration(req, genCancel), isFalse);
      },
    );

    test(
      'duplicate onComplete or late onError after onComplete is rejected',
      () {
        final store = PageStore<int>();
        final paginator = Paginator<int>.manual(store: store);
        addTearDown(() {
          paginator.dispose();
          store.dispose();
        });

        const req = BasicPaginationRequest();
        final gen = paginator.onStart(req)!;
        paginator.onComplete(
          req,
          const PageResponse(items: [1, 2], nextToken: OffsetToken(2)),
          generation: gen,
        );
        expect(store.items, [1, 2]);

        // Duplicate onComplete with same generation MUST be ignored.
        paginator.onComplete(
          req,
          const PageResponse(items: [1, 2], nextToken: OffsetToken(4)),
          generation: gen,
        );
        expect(store.items, [1, 2]);
        expect(paginator.currentOffset, 2);

        // Late onError with same already-completed generation MUST be ignored.
        paginator.onError(
          PageError(
            asyncError: AsyncError(StateError('late'), StackTrace.empty),
            request: req,
          ),
          generation: gen,
        );
        expect(paginator.hasError(), isFalse);
      },
    );

    test(
      'singleFlight mode rejects stale completion from superseded edge and '
      'preserves active loading state',
      () {
        final store = PageStore<int>();
        final paginator = Paginator<int>.manual(
          store: store,
          singleFlight: true,
        );
        addTearDown(() {
          paginator.dispose();
          store.dispose();
        });

        const leading = BasicPaginationRequest(edge: PaginationEdge.leading);
        const trailing = BasicPaginationRequest(edge: PaginationEdge.trailing);

        final genLeading = paginator.onStart(leading)!;
        paginator.onComplete(
          leading,
          const PageResponse(items: [1], nextToken: OffsetToken(1)),
          generation: genLeading,
        );
        final genTrailing = paginator.onStart(trailing)!;
        expect(paginator.isLoading, isTrue);

        // Stale duplicate completion from leading MUST NOT clear trailing's
        // loading state or corrupt the store!
        paginator.onComplete(
          leading,
          const PageResponse(items: [999], nextToken: EndToken()),
          generation: genLeading,
        );
        expect(store.items, [1]);
        expect(paginator.isLoading, isTrue);

        // Real trailing completion lands cleanly.
        paginator.onComplete(
          trailing,
          const PageResponse(items: [2], nextToken: OffsetToken(2)),
          generation: genTrailing,
        );
        expect(store.items, [1, 2]);
        expect(paginator.isLoading, isFalse);
      },
    );

    test(
      'bidirectional concurrent fetches complete out of order without '
      'corrupting edges or items',
      () {
        final store = PageStore<int>();
        final paginator = InfinitePaginator<int>(store: store);
        addTearDown(() {
          paginator.dispose();
          store.dispose();
        });

        const leadReq = BasicPaginationRequest(edge: PaginationEdge.leading);
        const trailReq = BasicPaginationRequest(edge: PaginationEdge.trailing);

        final gTrail = paginator.onStart(trailReq)!;
        final gLead = paginator.onStart(leadReq)!;
        expect(paginator.isLoading, isTrue);

        // Leading completes first, trailing completes second.
        paginator.onComplete(
          leadReq,
          const PageResponse(
            items: [1, 2],
            nextToken: OffsetToken(2),
            application: PageApplication.prepend,
          ),
          generation: gLead,
        );
        expect(paginator.isLoading, isTrue);
        expect(store.items, [1, 2]);

        paginator.onComplete(
          trailReq,
          const PageResponse(
            items: [3, 4],
            nextToken: EndToken(),
            application: PageApplication.append,
          ),
          generation: gTrail,
        );
        expect(paginator.isLoading, isFalse);
        expect(store.items, [1, 2, 3, 4]);
        expect(paginator.hasMoreFor(PaginationEdge.trailing), isFalse);
        expect(paginator.hasMoreFor(PaginationEdge.leading), isTrue);
      },
    );

    test(
      'reset() clears store and offset before notifying trigger listeners',
      () {
        final store = PageStore<int>();
        final triggers = PaginationState();
        final paginator = Paginator<int>.manual(
          store: store,
          triggers: triggers,
        );
        addTearDown(() {
          paginator.dispose();
          triggers.close();
          store.dispose();
        });

        const req = BasicPaginationRequest();
        final gen = paginator.onStart(req)!;
        paginator.onComplete(
          req,
          const PageResponse(items: [1, 2, 3], nextToken: OffsetToken(3)),
          generation: gen,
        );
        triggers
          ..register('node-1')
          ..complete('node-1', nextToken: const OffsetToken(5));

        int? seenStoreLength;
        bool? seenFirstOffset;
        triggers.addListener(() {
          seenStoreLength = store.items.length;
          seenFirstOffset = paginator.isFirstOffset;
        });

        paginator.reset(triggerIds: const ['node-1']);
        expect(seenStoreLength, 0);
        expect(seenFirstOffset, isTrue);
      },
    );

    test('reset(reopen: [...]) reopens named edges while rejecting stale', () {
      final store = PageStore<int>();
      final paginator = Paginator<int>.manual(store: store);
      addTearDown(() {
        paginator.dispose();
        store.dispose();
      });

      const req = BasicPaginationRequest();
      final g1 = paginator.onStart(req)!;
      paginator.onComplete(
        req,
        const PageResponse(items: [1], nextToken: EndToken()),
        generation: g1,
      );
      expect(paginator.hasMore, isFalse);

      final g2 = paginator.onStart(req)!;
      paginator.reset(reopen: const [PaginationEdge.trailing]);
      expect(paginator.hasMoreFor(PaginationEdge.trailing), isTrue);
      expect(store.items, isEmpty);

      // Late completion from before reset is rejected.
      paginator.onComplete(
        req,
        const PageResponse(items: [9], nextToken: OffsetToken(1)),
        generation: g2,
      );
      expect(store.items, isEmpty);
    });

    test('InfinitePaginator.direction setter is a no-op after dispose', () {
      final paginator = InfinitePaginator<int>();
      var notifications = 0;
      paginator.addListener(() => notifications++);
      paginator.dispose();

      paginator.direction = PaginationEdge.leading;
      expect(paginator.direction, PaginationEdge.trailing);
      expect(paginator.hasPrev, isFalse);
      expect(notifications, 0);
    });

    test('dispose while requests are in flight ignores all late callbacks', () {
      final store = PageStore<int>();
      final paginator = Paginator<int>.manual(store: store);
      addTearDown(store.dispose);

      const req = BasicPaginationRequest();
      final gen = paginator.onStart(req)!;
      paginator.dispose();

      expect(paginator.isDisposed, isTrue);
      expect(paginator.isLoading, isFalse);
      expect(paginator.hasMore, isFalse);

      paginator.onComplete(
        req,
        const PageResponse(items: [1, 2], nextToken: OffsetToken(2)),
        generation: gen,
      );
      paginator.onError(
        PageError(
          asyncError: AsyncError(StateError('late'), StackTrace.empty),
          request: req,
        ),
        generation: gen,
      );
      expect(store.items, isEmpty);
      expect(paginator.hasError(), isFalse);
      expect(paginator.onStart(req), isNull);
    });

    test('PageStore clear() and addResponse() after dispose are safe', () {
      final store = PageStore<int>();
      store.addResponse(const PageResponse(items: [1, 2, 3]));
      expect(store.items, [1, 2, 3]);

      store.dispose();
      expect(store.isDisposed, isTrue);
      expect(store.items, isEmpty);

      store.clear();
      store.addResponse(const PageResponse(items: [4, 5]));
      expect(store.items, isEmpty);
    });
  });
}
