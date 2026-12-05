import 'dart:async';
import 'dart:typed_data';

import 'package:mz_collection/pagination.dart';
import 'package:test/test.dart';

void main() {
  test(
    'held retired paginator releases flat error/request payload without notification',
    () {
      final payload = Uint8List(65536);
      final owner = Paginator<Uint8List>.manual();
      final request = BasicPaginationRequest(extra: {'payload': payload});
      final generation = owner.onStart(request);
      owner.onError(
        PageError(
          request: request,
          asyncError: AsyncError(payload, StackTrace.current),
        ),
        generation: generation,
      );
      var notifications = 0;
      owner
        ..addListener(() => notifications++)
        ..dispose();
      expect(owner.error(key: PaginationEdge.trailing), isNull);
      expect(owner.isLoading, isFalse);
      expect(notifications, 0);
      expect(owner.hasListeners, isFalse);
      owner.onError(
        PageError(
          request: request,
          asyncError: AsyncError(payload, StackTrace.current),
        ),
        generation: generation,
      );
      expect(owner.error(key: PaginationEdge.trailing), isNull);
    },
  );
  test('dispose cancels loading and retires custom generation keys', () {
    final payload = Uint8List(65536);
    final owner = _KeyedOwner();
    final request = BasicPaginationRequest(extra: {'key': payload});
    final generation = owner.onStart(request)!;
    expect(owner.stale(payload, generation), isFalse);
    owner.dispose();
    expect(owner.isLoading, isFalse);
    expect(owner.stale(payload, generation), isTrue);
    expect(owner.onStart(request), isNull);
    owner.onComplete(
      request,
      PageResponse(items: [payload]),
      generation: generation,
    );
    expect(owner.currentOffset, 0);
  });
}

class _KeyedOwner extends ManualPaginator<Uint8List> {
  @override
  Object? keyFor(PaginationRequest request) => request.extra?['key'];
  bool stale(Object key, int generation) => isStale(key, generation);
}
