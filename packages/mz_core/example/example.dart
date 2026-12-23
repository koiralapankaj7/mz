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

  // 2. Keyed EventManager with OptimisticEvent, keyless sync bypass, and
  //    lazy per-key OperationTracker.
  final store = <String, String>{'A1': 'draft', 'B1': 'draft'};
  final ledger = OptimisticLedger<String, String>();
  final manager = EventManager<void>(
    mode: const ExecutionMode.keyed(
      maxConcurrency: 4,
      defaultConflict: KeyConflictPolicy.supersede,
    ),
  );
  scope.add(manager.disposeAsync);

  void onCellStatus() => stdout.writeln(
    'Operation[A1] => ${manager.operations.statusOf('A1').status.name}',
  );
  manager.operations.addKeyListener('A1', onCellStatus);
  scope.add(() => manager.operations.removeKeyListener('A1', onCellStatus));

  final saveA1 = manager.enqueue(_SaveCellEvent(ledger, store, 'A1', 'final'));
  final saveB1 = manager.enqueue(_SaveCellEvent(ledger, store, 'B1', 'ready'));
  // Keyless sync event bypasses in-flight keyed work with 0 Futures.
  final greeting = manager.enqueue(_GreetEvent('mz_core'));
  stdout.writeln(
    'Sync bypass result: $greeting | optimistic store: $store',
  );
  await Future.wait([
    Future<Object?>.value(saveA1),
    Future<Object?>.value(saveB1),
  ]);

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
  String buildAction(EventManager<void> manager) => 'Hello, $target!';
}

final class _SaveCellEvent extends OptimisticEvent<void, String, String> {
  _SaveCellEvent(this.ledger, this.store, this.cellKey, this.nextValue);

  @override
  final OptimisticLedger<String, String> ledger;
  final Map<String, String> store;
  final String cellKey;
  final String nextValue;

  @override
  Object get concurrencyKey => cellKey;

  @override
  Map<String, String> get values => {cellKey: nextValue};

  @override
  String read(String key) => store[key]!;

  @override
  void show(Map<String, String> values) => store.addAll(values);

  @override
  Future<String> commit(
    EventManager<void> manager,
    OptimisticWrite<String, String> write,
  ) async => nextValue;
}
