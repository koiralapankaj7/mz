import 'dart:async';

import 'package:mz_core/src/events/event_ownership.dart';
import 'package:test/test.dart';

class _Provider extends Stream<int> {
  _Provider({Future<void> Function()? cleanup})
    : _source = StreamController<int>(onCancel: cleanup);
  final StreamController<int> _source;
  void Function(int)? _data;
  Function? _error;
  void Function()? _done;

  @override
  StreamSubscription<int> listen(
    void Function(int)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    _data = onData;
    _error = onError;
    _done = onDone;
    return _source.stream.listen(null);
  }

  void data() => _data?.call(42);
  void done() => _done?.call();
  void error() {
    if (_error case final void Function(Object, StackTrace) callback) {
      callback(Exception('provider error'), StackTrace.current);
    }
  }

  Future<void> dispose() => _source.close();
}

void main() {
  for (final terminal in ['cancel', 'done', 'error']) {
    test('$terminal cannot reactivate through replacement handlers', () async {
      final pool = EventStreamPool();
      final provider = _Provider();
      final original = <String>[];
      final subscription = pool.listen(
        provider,
        onData: (_) => original.add('data'),
        onDone: () => original.add('done'),
        onError: (_, _) => original.add('error'),
        cancelOnError: terminal == 'error',
      );
      provider.data();
      switch (terminal) {
        case 'cancel':
          await subscription.cancel();
        case 'done':
          provider.done();
        case 'error':
          provider.error();
      }
      expect(pool.subscriptionCount, 0);
      final retired = <String>[];
      subscription
        ..onData((_) => retired.add('data'))
        ..onDone(() => retired.add('done'))
        ..onError((Object _, StackTrace _) => retired.add('error'));
      provider
        ..data()
        ..done()
        ..error();
      expect(retired, isEmpty);
      expect(original, ['data', if (terminal != 'cancel') terminal]);
      await subscription.cancel();
      await pool.close();
      await provider.dispose();
    });
  }

  test('late errors stay inert during pending source cleanup', () async {
    final cleanup = Completer<void>();
    final provider = _Provider(cleanup: () => cleanup.future);
    final pool = EventStreamPool();
    final subscription = pool.listen(provider, onData: (_) {});
    final cancellation = subscription.cancel();
    final closing = pool.close();
    final errors = <Object>[];
    runZoned(
      () => provider
        ..data()
        ..done()
        ..error(),
      zoneSpecification: ZoneSpecification(
        handleUncaughtError: (_, _, _, error, _) => errors.add(error),
      ),
    );
    expect(errors, isEmpty);
    cleanup.complete();
    await cancellation;
    await closing;
    await provider.dispose();
  });

  test(
    'asFuture after termination cannot complete through late signals',
    () async {
      final provider = _Provider();
      final pool = EventStreamPool();
      final subscription = pool.listen(provider, onData: (_) {});
      await subscription.cancel();
      var completed = false;
      final future = subscription.asFuture<String>('value');
      unawaited(future.then((_) => completed = true));
      provider.done();
      await Future<void>.delayed(Duration.zero);
      expect(completed, isFalse);
      expect(subscription.asFuture<String>, throwsArgumentError);
      await pool.close();
      await provider.dispose();
    },
  );

  test('active replacement and first completion continue to work', () async {
    final provider = _Provider();
    final pool = EventStreamPool();
    final received = <String>[];
    final subscription = pool.listen(provider, onData: (_) {})
      ..onData((_) => received.add('data'))
      ..onError((Object _) => received.add('error'));
    provider.data();
    final result = subscription.asFuture<String>('done');
    provider.done();
    expect(await result, 'done');
    expect(received, ['data']);
    expect(pool.subscriptionCount, 0);
    await subscription.cancel();
    await pool.close();
    await provider.dispose();
  });
}
