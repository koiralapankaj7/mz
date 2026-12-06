import 'package:mz_collection/pagination.dart';
import 'package:test/test.dart';

void main() {
  group('Recovered paginator lifecycle regressions', () {
    test('legacy close retires listeners and remains idempotent', () {
      final state = PaginationState();
      var notifications = 0;
      state
        ..addChangeListener(() => notifications++)
        ..register('node');
      expect(notifications, 1);
      state
        ..close()
        ..notifyChanged()
        ..close();
      expect(notifications, 1);
      expect(state.isDisposed, isTrue);
    });

    for (final reset in [false, true]) {
      test('${reset ? 'reset' : 'cancel'} cannot revive an old generation', () {
        final paginator = Paginator<int>.manual();
        addTearDown(paginator.dispose);
        const request = BasicPaginationRequest();
        final oldGeneration = paginator.onStart(request);
        if (reset) {
          paginator.reset();
        } else {
          paginator.cancel();
        }
        final generation = paginator.onStart(request);
        paginator.onComplete(
          request,
          const PageResponse(items: [99], nextToken: EndToken()),
          generation: oldGeneration,
        );
        expect(paginator.currentOffset, 0);
        expect(paginator.isLoading, isTrue);
        paginator.onComplete(
          request,
          const PageResponse(items: [1], nextToken: EndToken()),
          generation: generation,
        );
        expect(paginator.currentOffset, 1);
      });
    }

    test('quiet completion mutates without store or paginator delivery', () {
      final store = PageStore<int>();
      final paginator = Paginator<int>.manual(store: store);
      addTearDown(store.dispose);
      addTearDown(paginator.dispose);
      var storeNotifications = 0;
      var paginatorNotifications = 0;
      store.addListener(() => storeNotifications++);
      paginator
        ..addListener(() => paginatorNotifications++)
        ..onComplete(
          const BasicPaginationRequest(),
          const PageResponse(items: [1], nextToken: EndToken()),
          isDirty: false,
        );
      expect(store.items, [1]);
      expect(storeNotifications, 0);
      expect(paginatorNotifications, 0);
    });

    test('leading completion updates independent previous exhaustion', () {
      final paginator = InfinitePaginator<int>();
      addTearDown(paginator.dispose);
      paginator.onComplete(
        const BasicPaginationRequest(edge: PaginationEdge.leading),
        const PageResponse(items: [1], nextToken: EndToken()),
      );
      expect(paginator.hasPrev, isFalse);
      paginator.reset();
      expect(paginator.hasPrev, isTrue);
    });

    test('store exposes a live unmodifiable item view', () {
      final store = PageStore<int>();
      addTearDown(store.dispose);
      final items = store.items;
      store.addResponse(const PageResponse(items: [1]));
      expect(items, [1]);
      if (items case final List<int> list) {
        expect(() => list.add(2), throwsUnsupportedError);
      }
      expect(store.items, [1]);
    });

    test('caller supplied store survives paginator teardown', () {
      final store = PageStore<int>();
      addTearDown(store.dispose);
      Paginator<int>.manual(store: store).dispose();
      expect(store.isDisposed, isFalse);
      store.addResponse(const PageResponse(items: [1]));
      expect(store.items, [1]);
    });
  });
}
