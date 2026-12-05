import 'dart:async';

import 'package:mz_core/src/events/event_ownership.dart';
import 'package:test/test.dart';

void main() {
  test('close waits for cancellation already started by the caller', () async {
    final cleanup = Completer<void>();
    final source = StreamController<int>(onCancel: () => cleanup.future);
    final pool = EventStreamPool();
    final subscription = pool.listen(source.stream, onData: (_) {});
    final cancellation = subscription.cancel();
    expect(pool.subscriptionCount, 0);
    var closed = false;
    final closing = pool.close().then((_) => closed = true);
    await Future<void>.delayed(Duration.zero);
    expect(closed, isFalse);
    cleanup.complete();
    await cancellation;
    await closing;
    expect(closed, isTrue);
    await source.close();
  });

  test(
    'close waits for every cleanup before reporting an earlier failure',
    () async {
      final failedCleanup = Completer<void>();
      final slowCleanup = Completer<void>();
      final first = StreamController<int>(onCancel: () => failedCleanup.future);
      final second = StreamController<int>(onCancel: () => slowCleanup.future);
      final pool = EventStreamPool();
      final subscription = pool.listen(first.stream, onData: (_) {});
      pool.listen(second.stream, onData: (_) {});
      final failure = Exception('source release');
      final stack = StackTrace.current;
      final cancellation = subscription.cancel();
      final checkedCancellation = expectLater(
        cancellation,
        throwsA(same(failure)),
      );
      var settled = false;
      final closing = pool.close();
      final checkedClosing = expectLater(
        closing.whenComplete(() => settled = true),
        throwsA(same(failure)),
      );
      failedCleanup.completeError(failure, stack);
      await checkedCancellation;
      await Future<void>.delayed(Duration.zero);
      expect(settled, isFalse);
      expect(pool.subscriptionCount, 0);
      slowCleanup.complete();
      await checkedClosing;
      await first.close();
      await second.close();
    },
  );

  test(
    'reentrant close from a source cleanup shares the same completion',
    () async {
      final cleanup = Completer<void>();
      final pool = EventStreamPool();
      Future<void>? reentrant;
      final source = StreamController<int>(
        onCancel: () {
          reentrant = pool.close();
          return cleanup.future;
        },
      );
      pool.listen(source.stream, onData: (_) {});
      final closing = pool.close();
      expect(reentrant, same(closing));
      expect(pool.close(), same(closing));
      cleanup.complete();
      await closing;
      await source.close();
    },
  );

  test(
    'caller cancellation publishes cleanup before source close reentry',
    () async {
      final cleanup = Completer<void>();
      final pool = EventStreamPool();
      var closed = false;
      Future<void>? closing;
      final source = StreamController<int>(
        onCancel: () {
          closing = pool.close().then((_) => closed = true);
          return cleanup.future;
        },
      );
      final subscription = pool.listen(source.stream, onData: (_) {});
      final cancellation = subscription.cancel();
      await Future<void>.delayed(Duration.zero);
      expect(closed, isFalse);
      cleanup.complete();
      await cancellation;
      await closing;
      expect(closed, isTrue);
      await source.close();
    },
  );
}
