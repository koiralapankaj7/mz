import 'package:mz_collection/pagination.dart';
import 'package:test/test.dart';

void main() {
  group('PageStore', () {
    test('starts empty', () {
      final store = PageStore<int>();
      expect(store.itemCount, 0);
      expect(store.isEmpty, isTrue);
      expect(store.isNotEmpty, isFalse);
      expect(store.items, isEmpty);
    });

    test('addResponse appends items in order', () {
      final store = PageStore<int>()
        ..addResponse(
          const PageResponse(items: [1, 2, 3], nextToken: EndToken()),
        );
      expect(store.items, [1, 2, 3]);
      expect(store.itemCount, 3);
      expect(store.isNotEmpty, isTrue);
    });

    test('addResponse with prepend inserts at the start', () {
      final store = PageStore<int>()
        ..addResponse(const PageResponse(items: [3, 4], nextToken: EndToken()))
        ..addResponse(
          const PageResponse(items: [1, 2], nextToken: EndToken()),
          prepend: true,
        );
      expect(store.items, [1, 2, 3, 4]);
    });

    test('addResponse notifies listeners by default', () {
      final store = PageStore<int>();
      var notifications = 0;
      store
        ..addListener(() => notifications++)
        ..addResponse(const PageResponse(items: [1], nextToken: EndToken()));
      expect(notifications, 1);
    });

    test('addResponse with isDirty=false suppresses notification', () {
      final store = PageStore<int>();
      var notifications = 0;
      store
        ..addListener(() => notifications++)
        ..addResponse(
          const PageResponse(items: [1], nextToken: EndToken()),
          isDirty: false,
        );
      expect(notifications, 0);
      expect(store.items, [1]);
    });

    test('clear empties the store and notifies', () {
      final store = PageStore<int>()
        ..addResponse(
          const PageResponse(items: [1, 2, 3], nextToken: EndToken()),
        );
      var cleared = 0;
      store
        ..addListener(() => cleared++)
        ..clear();
      expect(store.isEmpty, isTrue);
      expect(cleared, 1);
    });

    test('clear with isDirty=false suppresses notification', () {
      final store = PageStore<int>()
        ..addResponse(const PageResponse(items: [1], nextToken: EndToken()));
      var notifications = 0;
      store
        ..addListener(() => notifications++)
        ..clear(isDirty: false);
      expect(store.isEmpty, isTrue);
      expect(notifications, 0);
    });

    test('items is iterable view of internal list', () {
      final store = PageStore<int>()
        ..addResponse(const PageResponse(items: [1, 2], nextToken: EndToken()));
      // Iterable contract — same items, same order.
      expect(store.items.toList(), [1, 2]);
    });

    group('after dispose', () {
      test('addResponse is ignored and the store stays empty', () {
        final store = PageStore<int>()
          ..addResponse(const PageResponse(items: [1], nextToken: EndToken()))
          ..dispose()
          ..addResponse(const PageResponse(items: [2], nextToken: EndToken()))
          ..addResponse(
            const PageResponse(items: [3], nextToken: EndToken()),
            prepend: true,
          );
        expect(store.items, isEmpty);
        expect(store.itemCount, 0);
        expect(store.isEmpty, isTrue);
      });

      test('clear is a no-op and notifies no retired listener', () {
        final store = PageStore<int>()
          ..addResponse(const PageResponse(items: [1], nextToken: EndToken()));
        var notifications = 0;
        store
          ..addListener(() => notifications++)
          ..dispose()
          ..clear()
          ..clear(isDirty: false);
        expect(store.items, isEmpty);
        expect(notifications, 0);
      });

      test('addListener is rejected and dispose is repeatable', () {
        final store = PageStore<int>()..dispose();
        expect(() => store.addListener(() {}), returnsNormally);
        expect(store.hasListeners, isFalse);
        expect(store.dispose, returnsNormally);
        expect(store.isDisposed, isTrue);
      });
    });
  });
}
