import 'dart:async';

import 'package:mz_core/mz_core.dart';
import 'package:mz_core/src/events/event_ownership.dart';
import 'package:test/test.dart';

class _ImmediateStream extends Stream<int> {
  _ImmediateStream({this.data = false});
  final bool data;

  @override
  StreamSubscription<int> listen(
    void Function(int)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    if (data) {
      onData?.call(42);
    } else {
      onDone?.call();
    }
    return const Stream<int>.empty().listen(null);
  }
}

void main() {
  test('ownership indexes cancellation by the exact registered token', () {
    final cancelled = <Object>[];
    final first = Object();
    final second = Object();
    final a = EventToken();
    final b = EventToken();
    var changes = 0;
    final owner =
        EventOwnership<Object>(
            onCancelled: cancelled.add,
            onChanged: () => changes++,
          )
          ..attach(first, a)
          ..attach(second, b)
          ..attach(first, b);
    expect(owner.admissionCount, 2);
    expect(owner.tokenCount, 2);
    a.cancel();
    expect(cancelled, [first]);
    owner.detach(first);
    expect(owner.tokenCount, 1);
    a.cancel();
    expect(changes, 1);
    owner.close((_) {});
    b.cancel();
    expect(cancelled, [first]);
  });

  test('one failing cancellation does not strand other admissions', () {
    final first = Object();
    final second = Object();
    final token = EventToken();
    final failure = StateError('cancel');
    final cancelled = <Object>[];
    var changes = 0;
    final owner =
        EventOwnership<Object>(
            onCancelled: (admission) {
              cancelled.add(admission);
              if (identical(admission, first)) throw failure;
            },
            onChanged: () => changes++,
          )
          ..attach(first, token)
          ..attach(second, token);
    expect(token.cancel, throwsA(same(failure)));
    expect(cancelled, unorderedEquals([first, second]));
    expect(changes, 1);
    owner.close((_) {});
    expect(owner.admissionCount, 0);
    expect(owner.tokenCount, 0);
  });

  test('close attempts all releases and rejects reentrant admission', () {
    final token = EventToken();
    final owner =
        EventOwnership<Object>(
            onCancelled: (_) {},
            onChanged: () {},
          )
          ..attach(Object(), token)
          ..attach(Object(), token);
    var calls = 0;
    expect(
      () => owner.close((admission) {
        calls++;
        owner.attach(Object(), token);
      }),
      throwsStateError,
    );
    expect(calls, 2);
    expect(owner.admissionCount, 0);
    expect(owner.tokenCount, 0);
    owner.close((_) => fail('closed twice'));
  });

  test('manual stream cancellation releases ownership immediately', () async {
    final source = StreamController<int>();
    final pool = EventStreamPool();
    final subscription = pool.listen(source.stream, onData: (_) {});
    expect(pool.subscriptionCount, 1);
    await subscription.cancel();
    expect(pool.subscriptionCount, 0);
    await pool.close();
    await source.close();
  });

  test('replacing stream handlers keeps completion ownership', () async {
    final source = StreamController<int>();
    final pool = EventStreamPool();
    final received = <int>[];
    final subscription = pool.listen(source.stream, onData: (_) {});
    final done = Completer<void>();
    subscription
      ..onData(received.add)
      ..onDone(done.complete);
    source.add(42);
    await source.close();
    await done.future;
    await subscription.cancel();
    expect(received, [42]);
    expect(pool.subscriptionCount, 0);
    await pool.close();
  });

  test('asFuture preserves terminal removal and supplied value', () async {
    final pool = EventStreamPool();
    final subscription = pool.listen(
      Stream<int>.fromIterable([1, 2]),
      onData: (_) {},
    );
    expect(await subscription.asFuture<String>('ready'), 'ready');
    await subscription.cancel();
    expect(pool.subscriptionCount, 0);
    await pool.close();
  });

  test(
    'asFuture cancels on errors and propagates the original error',
    () async {
      final source = StreamController<int>();
      final pool = EventStreamPool();
      final subscription = pool.listen(source.stream, onData: (_) {});
      final failure = StateError('source');
      final result = subscription.asFuture<void>();
      final checked = expectLater(result, throwsA(same(failure)));
      source.addError(failure);
      await checked;
      await subscription.cancel();
      expect(pool.subscriptionCount, 0);
      await source.close();
      await pool.close();
    },
  );

  test(
    'pool close attempts all asynchronous cancellation and reports failure',
    () async {
      final failure = StateError('release');
      final first = StreamController<int>(onCancel: () => throw failure);
      var released = false;
      final second = StreamController<int>(onCancel: () => released = true);
      final pool = EventStreamPool()
        ..listen(first.stream, onData: (_) {})
        ..listen(second.stream, onData: (_) {});
      await expectLater(pool.close(), throwsA(same(failure)));
      expect(released, isTrue);
      expect(pool.subscriptionCount, 0);
      expect(
        () => pool.listen(const Stream<int>.empty(), onData: (_) {}),
        throwsStateError,
      );
      await first.close();
      await second.close();
    },
  );

  test(
    'cancelOnError releases ownership before delivering the error',
    () async {
      final source = StreamController<int>();
      final pool = EventStreamPool();
      final done = Completer<void>();
      final subscription = pool.listen(
        source.stream,
        onData: (_) {},
        cancelOnError: true,
        onError: (error, stack) {
          expect(pool.subscriptionCount, 0);
          done.complete();
        },
      );
      source.addError(StateError('source'));
      await done.future;
      await subscription.cancel();
      await source.close();
      await pool.close();
    },
  );
  test(
    'synchronous stream completion does not retain an unattached subscription',
    () async {
      final pool = EventStreamPool();
      var done = false;
      final subscription = pool.listen(
        _ImmediateStream(),
        onData: (_) {},
        onDone: () => done = true,
      );
      expect(done, isTrue);
      expect(pool.subscriptionCount, 0);
      await subscription.cancel();
      await pool.close();
    },
  );

  test(
    'pool closure during listen cancels after subscription attachment',
    () async {
      final pool = EventStreamPool();
      Future<void>? closing;
      final subscription = pool.listen(
        _ImmediateStream(data: true),
        onData: (_) => closing = pool.close(),
      );
      await closing;
      expect(pool.subscriptionCount, 0);
      await subscription.cancel();
    },
  );

  test(
    'replacement one-argument error handlers retain stream ownership',
    () async {
      final source = StreamController<int>();
      final pool = EventStreamPool();
      final subscription = pool.listen(source.stream, onData: (_) {});
      final reported = Completer<Object>();
      subscription.onError(reported.complete);
      final failure = StateError('source');
      source.addError(failure);
      expect(await reported.future, same(failure));
      expect(pool.subscriptionCount, 1);
      await subscription.cancel();
      await source.close();
      await pool.close();
    },
  );

  test(
    'pause and resume preserve delivery through the owned subscription',
    () async {
      final source = StreamController<int>();
      final pool = EventStreamPool();
      final received = <int>[];
      final subscription = pool.listen(source.stream, onData: received.add)
        ..pause();
      source.add(42);
      await Future<void>.delayed(Duration.zero);
      expect(received, isEmpty);
      expect(subscription.isPaused, isTrue);
      subscription.resume();
      await Future<void>.delayed(Duration.zero);
      expect(received, [42]);
      await subscription.cancel();
      await source.close();
      await pool.close();
    },
  );
}
