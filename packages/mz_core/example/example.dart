import 'dart:async';
import 'dart:io';

import 'package:mz_core/mz_core.dart';

/// Concise showcase of `mz_core` primitives for `pub.dev`'s Example tab.
Future<void> main() async {
  // 1. Keyed Controller & ValueController + deterministic DisposalScope.
  final scope = DisposalScope();
  final controller = Controller();
  final counter = ValueController<int>(0);
  scope
    ..add(controller.dispose)
    ..add(counter.dispose)
    ..add(
      controller
          .listenPayload(
            (key, value) => stdout.writeln('Controller[$key] => $value'),
            key: 'status',
          )
          .dispose,
    )
    ..add(
      counter.addValueListener(
        (v) => stdout.writeln('Counter: ${counter.previousValue} -> $v'),
      ),
    );

  controller.notifyListeners(key: 'status', value: 'ready');
  counter.value = 1;

  // 2. EventManager with priority FIFO execution.
  final manager = EventManager<void>();
  scope.add(manager.disposeAsync);
  final result = await manager.enqueue(_GreetEvent('mz_core'));
  stdout.writeln('EventManager result: $result');

  // 3. Owner-scoped Debouncer & Throttler.
  final debouncer = Debouncer(const Duration(milliseconds: 20));
  final throttler = Throttler(const Duration(milliseconds: 20));
  scope
    ..add(debouncer.dispose)
    ..add(throttler.dispose);

  final debounced = Completer<void>();
  debouncer(() => stdout.writeln('Superseded'));
  debouncer(() {
    stdout.writeln('Debouncer fired latest callback');
    debounced.complete();
  });
  throttler(() => stdout.writeln('Throttler fired immediately'));
  await debounced.future;

  // 4. Bounded LRU MemoizationCache with TTL.
  final cache = MemoizationCache<String, int>(maxEntries: 64);
  scope.add(cache.dispose);
  final computed = await cache.run(
    'answer',
    () => 42,
    ttl: const Duration(minutes: 1),
  );
  stdout.writeln('MemoizationCache[answer] => $computed');

  // 5. Structured logging with MZLogger + sanitized compact JsonOutput.
  final logger = MZLogger(
    output: JsonOutput(
      prettyPrint: false,
      sanitizer: const LogSanitizer(),
      writer: stdout.writeln,
    ),
  );
  scope.add(logger.dispose);
  await logger.group<void>('demo', 'Demo Session', () async {
    logger.info(
      'Finished showcase',
      groupId: 'demo',
      metadata: const <String, dynamic>{'apiKey': 'secret-123', 'ok': true},
    );
  });

  // Deterministic LIFO teardown of all registered resources.
  await scope.dispose();
}

final class _GreetEvent extends BaseEvent<void> {
  _GreetEvent(this.target);

  final String target;

  @override
  Future<String> buildAction(EventManager<void> manager) async =>
      'Hello, $target!';
}
