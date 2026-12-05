import 'dart:async';

import 'package:mz_core/mz_core.dart';

/// Exercises queue cancellation, retries and token ownership without Flutter.
Future<void> main() async {
  final logger = EventLogger<void>()..isEnabled = false;
  final manager = _Manager(logger)..pauseEvents();
  final order = <int>[];
  final token = EventToken();
  var attempts = 0;
  try {
    final cancelled = manager.enqueue(_Event(() => order.add(0), token: token));
    token.cancel(retriable: false);
    final first = manager.enqueue(_Event(() => order.add(1)));
    final retry = manager.enqueue(
      _Event(
        () {
          attempts++;
          if (attempts == 1) throw StateError('Transient example failure');
          order.add(2);
          return 2;
        },
        policy: const RetryPolicy(
          maxAttempts: 1,
          backoff: RetryBackoff.constant(Duration(milliseconds: 1)),
        ),
      ),
    );
    final last = manager.enqueue(_Event(() => order.add(3)));
    manager.resumeEvents();
    final results = await Future.wait([
      Future<Object?>.value(cancelled),
      Future<Object?>.value(first),
      Future<Object?>.value(retry),
      Future<Object?>.value(last),
    ]);
    if (order.join(',') != '1,2,3' ||
        attempts != 2 ||
        results.first != null ||
        manager.ownedTokenCount != 0 ||
        manager.queueLength != 0 ||
        manager.activeEventCount != 0) {
      throw StateError('Queue ownership or ordering contract failed');
    }
    // Standalone example output is intentional.
    // ignore: avoid_print
    print(
      'Events: ${order.join(',')} / cancelled 1 / retry attempts $attempts',
    );
  } finally {
    manager.dispose();
    logger.dispose();
  }
}

class _Manager extends EventManager<void> {
  _Manager(EventLogger<void> logger) : super(logger: logger, maxBatchSize: 1);
}

class _Event extends BaseEvent<void> {
  _Event(this.action, {super.token, this.policy});

  final FutureOr<Object?> Function() action;
  final RetryPolicy? policy;

  @override
  RetryPolicy? get retryPolicy => policy;

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) => action();
}
