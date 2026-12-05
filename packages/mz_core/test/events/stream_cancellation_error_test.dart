import 'dart:async';

import 'package:mz_core/src/events/event_ownership.dart';
import 'package:test/test.dart';

Future<(Object, StackTrace)> _capture(Future<void> action) => action.then(
  (_) => throw StateError('Expected cleanup failure'),
  onError: (Object error, StackTrace stack) => (error, stack),
);

class _CustomStack implements StackTrace {
  _CustomStack({this.throwOnFormat = false, this.onFormat});
  final bool throwOnFormat;
  final void Function()? onFormat;
  int formats = 0;

  @override
  String toString() {
    formats++;
    onFormat?.call();
    if (throwOnFormat) throw const FormatException('stack formatter');
    return 'source cleanup stack';
  }
}

class _SynchronousDataStream extends Stream<int> {
  _SynchronousDataStream(this.inner);
  final Stream<int> inner;

  @override
  StreamSubscription<int> listen(
    void Function(int)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    onData?.call(0);
    return inner.listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
  }
}

void main() {
  for (final throwOnFormat in [false, true]) {
    test(
      'cleanup preserves error and stack, formatter throws: $throwOnFormat',
      () async {
        final cleanup = Completer<void>();
        final source = StreamController<int>(onCancel: () => cleanup.future);
        final pool = EventStreamPool();
        final subscription = pool.listen(source.stream, onData: (_) {});
        final error = Exception('cleanup');
        final stack = _CustomStack(throwOnFormat: throwOnFormat);
        final cancellation = subscription.cancel();
        final first = _capture(cancellation);
        final closing = _capture(pool.close());
        expect(subscription.cancel(), same(cancellation));
        cleanup.completeError(error, stack);
        for (final result in [await first, await closing]) {
          expect(result.$1, same(error));
          expect(result.$2, same(stack));
        }
        final repeated = await _capture(subscription.cancel());
        expect(repeated.$1, same(error));
        expect(repeated.$2, same(stack));
        expect(
          stack.formats,
          const bool.fromEnvironment('dart.library.js_interop') ? 1 : 0,
        );
        expect(pool.subscriptionCount, 0);
        await source.close();
      },
    );
  }

  test(
    'stack materialization can reenter close without changing completion',
    () async {
      final cleanup = Completer<void>();
      final source = StreamController<int>(onCancel: () => cleanup.future);
      final pool = EventStreamPool();
      final subscription = pool.listen(source.stream, onData: (_) {});
      final error = Exception('cleanup');
      final closing = pool.close();
      final checked = _capture(closing);
      Future<void>? reentrant;
      final stack = _CustomStack(onFormat: () => reentrant = pool.close());
      cleanup.completeError(error, stack);
      final (reported, reportedStack) = await checked;
      expect(reported, same(error));
      expect(reportedStack, same(stack));
      if (const bool.fromEnvironment('dart.library.js_interop')) {
        expect(reentrant, same(closing));
      }
      final repeated = await _capture(subscription.cancel());
      expect(repeated.$1, same(error));
      await source.close();
    },
  );
  test(
    'pre-attachment cancellation preserves a failing source stack',
    () async {
      final error = Exception('cleanup');
      final stack = _CustomStack(throwOnFormat: true);
      final source = StreamController<int>(
        onCancel: () => Future<void>.error(error, stack),
      );
      final pool = EventStreamPool();
      Future<void>? closing;
      final subscription = pool.listen(
        _SynchronousDataStream(source.stream),
        onData: (_) => closing = pool.close(),
      );
      final (reported, reportedStack) = await _capture(closing!);
      expect(reported, same(error));
      expect(reportedStack, same(stack));
      final (repeated, repeatedStack) = await _capture(subscription.cancel());
      expect(repeated, same(error));
      expect(repeatedStack, same(stack));
      expect(
        stack.formats,
        const bool.fromEnvironment('dart.library.js_interop') ? 1 : 0,
      );
      await source.close();
    },
  );
}
