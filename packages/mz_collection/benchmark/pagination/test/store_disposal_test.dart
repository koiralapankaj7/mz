import 'dart:typed_data';

import 'package:mz_collection/pagination.dart';
import 'package:test/test.dart';

void main() {
  test(
    'held closed store and its live read view release all direct entities',
    () {
      final store = PageStore<Uint8List>();
      final payload = Uint8List(65536);
      store.addResponse(PageResponse(items: [payload]));
      final view = store.items;
      var notifications = 0;
      store
        ..addListener(() => notifications++)
        ..dispose()
        ..dispose();
      expect(store.isDisposed, isTrue);
      expect(store.itemCount, 0);
      expect(view, isEmpty);
      expect(notifications, 0);
      expect(store.hasListeners, isFalse);
    },
  );
  test('late writes never repopulate a retired store', () {
    final store = PageStore<int>()
      ..dispose()
      ..addResponse(const PageResponse(items: [1]))
      ..addResponse(const PageResponse(items: [2]), prepend: true)
      ..clear();
    expect(store.items, isEmpty);
  });
  test(
    'default paginator releases store and ignores late success and error',
    () {
      final owner = Paginator<int>.manual();
      const request = BasicPaginationRequest();
      final generation = owner.onStart(request);
      owner
        ..onComplete(request, const PageResponse(items: [1]))
        ..dispose()
        ..onComplete(
          request,
          const PageResponse(items: [2]),
          generation: generation,
        );
      expect(owner.currentOffset, 0);
    },
  );
  test('borrowed store survives paginator disposal until caller closes it', () {
    final store = PageStore<int>();
    final owner = Paginator<int>.manual(store: store)
      ..onComplete(
        const BasicPaginationRequest(),
        const PageResponse(items: [1]),
      )
      ..dispose();
    expect(owner.isDisposed, isTrue);
    expect(store.isDisposed, isFalse);
    expect(store.items, [1]);
    store.addResponse(const PageResponse(items: [2]));
    expect(store.items, [1, 2]);
    store.dispose();
    expect(store.items, isEmpty);
  });
}
