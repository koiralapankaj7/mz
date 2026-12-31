import 'dart:async';
import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

class _GreetEvent extends BaseEvent<void> {
  _GreetEvent(this.target);

  final String target;

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) => 'Hello, $target';
}

class _ReadmeSaveCellEvent extends OptimisticEvent<void, String, String> {
  _ReadmeSaveCellEvent(
    this.ledger,
    this.store,
    this.cellKey,
    this.nextValue,
    this.persist,
  );

  @override
  final OptimisticLedger<String, String> ledger;
  final Map<String, String> store;
  final String cellKey;
  final String nextValue;
  final Future<String> Function(String value) persist;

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
  ) => persist(nextValue);
}

void main() {
  group('README quick-start snippets', () {
    test('ValueController.addValueListener and DisposalScope.disposeSync', () {
      final scope = DisposalScope();
      final counter = ValueController<int>(0);
      scope.add(counter.dispose);

      final observed = <int>[];
      final unsubscribe = counter.addValueListener(observed.add);
      scope.add(unsubscribe);

      counter
        ..value = 1
        ..value = 1;
      expect(counter.update(2), isTrue);
      expect(observed, [1, 2]);
      expect(counter.previousValue, 1);

      scope.disposeSync();
      expect(scope.isDisposed, isTrue);
      expect(counter.isDisposed, isTrue);
      expect(counter.update(3), isFalse);
      expect(observed, [1, 2]);
    });

    test(
      'EventManager default unlogged, enqueue, and BaseEvent.listen',
      () async {
        final manager = EventManager<void>();
        expect(manager.logger, isNull);

        try {
          final event = _GreetEvent('Dart');
          Object? completed;

          final cancelListener = event.listen(
            onDone: (data) => completed = data,
          );

          final result = await manager.enqueue(event);
          cancelListener();
          cancelListener();

          expect(result, 'Hello, Dart');
          expect(completed, 'Hello, Dart');
        } finally {
          await manager.disposeAsync();
        }
      },
    );

    test(
      'Keyed ExecutionMode, OptimisticEvent, and OperationTracker recipe',
      () async {
        final store = <String, String>{'A1': 'draft', 'B1': 'draft'};
        final ledger = OptimisticLedger<String, String>();
        final manager = EventManager<void>(
          mode: const ExecutionMode.keyed(
            maxConcurrency: 4,
            defaultConflict: KeyConflictPolicy.supersede,
          ),
        );
        final transitions = <OperationStatus>[];
        void onA1() =>
            transitions.add(manager.operations.statusOf('A1').status);
        manager.operations.addKeyListener('A1', onA1);

        try {
          final saveA1 = manager.enqueue(
            _ReadmeSaveCellEvent(ledger, store, 'A1', 'final', (v) async => v),
          );
          final saveB1 = manager.enqueue(
            _ReadmeSaveCellEvent(ledger, store, 'B1', 'ready', (v) async => v),
          );
          expect(store['A1'], 'final');
          expect(store['B1'], 'ready');

          await Future.wait([
            Future<Object?>.value(saveA1),
            Future<Object?>.value(saveB1),
          ]);
          expect(
            manager.operations.statusOf('A1').status,
            OperationStatus.idle,
          );
          expect(
            transitions,
            containsAllInOrder([
              OperationStatus.queued,
              OperationStatus.running,
              OperationStatus.idle,
            ]),
          );
        } finally {
          manager.operations.removeKeyListener('A1', onA1);
          await manager.disposeAsync();
        }
      },
    );

    test(
      'Controller keyed/multi-key notifications, predicates, and subscriptions',
      () {
        final controller = Controller();
        final seen = <(Object?, Object?)>[];
        var highPriorityHits = 0;
        var plainHits = 0;

        void plainListener() => plainHits++;
        controller.addListener(plainListener, key: 'row:1');

        final payloadSub = controller.listenPayload(
          (key, value) => seen.add((key, value)),
          key: ['row:1', 'row:2'],
        );
        final filteredSub = controller.listen(
          () => highPriorityHits++,
          key: 'row:1',
          predicate: (_, value) => value == 'urgent',
        );

        controller
          ..notifyListeners(key: 'row:3', value: 'ignored')
          ..notifyListeners(key: 'row:1', value: 'normal')
          ..notifyListeners(key: ['row:1', 'row:2'], value: 'urgent');

        expect(plainHits, 2);
        expect(highPriorityHits, 1);
        expect(seen, hasLength(2));
        expect(seen[0], ('row:1', 'normal'));
        expect(seen[1].$1, ['row:1', 'row:2']);
        expect(seen[1].$2, 'urgent');

        payloadSub.dispose();
        filteredSub.dispose();

        // Direct addPayloadListener / removePayloadListener lifecycle.
        final directSeen = <Object?>[];
        void directPayload(Object? key, Object? value) => directSeen.add(value);
        controller
          ..addPayloadListener(directPayload, key: 'row:2')
          ..notifyListeners(key: 'row:2', value: 'direct')
          ..removePayloadListener(directPayload, key: 'row:2')
          ..notifyListeners(key: 'row:2', value: 'removed')
          ..removeListener(plainListener, key: 'row:1')
          ..notifyListeners(key: 'row:1', value: 'after-dispose')
          ..dispose();

        expect(directSeen, ['direct']);
        expect(seen, hasLength(2));
        expect(highPriorityHits, 1);
        expect(plainHits, 2);
        expect(controller.isDisposed, isTrue);
      },
    );

    test('Owner-scoped and static tag Debouncer and Throttler', () {
      fakeAsync((async) {
        final scope = DisposalScope();
        final searchDebouncer = Debouncer(const Duration(milliseconds: 200));
        final scrollThrottler = Throttler(const Duration(milliseconds: 100));
        scope
          ..add(searchDebouncer.dispose)
          ..add(scrollThrottler.dispose);

        var queries = 0;
        searchDebouncer(() => queries++);
        expect(searchDebouncer.isPending, isTrue);
        searchDebouncer.cancelPending();
        expect(searchDebouncer.isPending, isFalse);

        searchDebouncer(() => queries++);
        async.elapse(const Duration(milliseconds: 200));
        expect(queries, 1);
        expect(searchDebouncer.isPending, isFalse);

        var frames = 0;
        scrollThrottler(() => frames++);
        scrollThrottler(() => frames++);
        expect(frames, 1);
        expect(scrollThrottler.isPending, isTrue);
        async.elapse(const Duration(milliseconds: 100));
        expect(frames, 2);

        // Static tag APIs coordinate across call sites.
        var taggedDebounce = 0;
        Debouncer.debounce(
          'readme-debounce',
          const Duration(milliseconds: 150),
          () => taggedDebounce++,
        );
        expect(Debouncer.isActive('readme-debounce'), isTrue);
        Debouncer.cancel('readme-debounce');
        expect(Debouncer.isActive('readme-debounce'), isFalse);

        var taggedThrottle = 0;
        Throttler.throttle(
          'readme-throttle',
          const Duration(milliseconds: 100),
          () => taggedThrottle++,
        );
        expect(taggedThrottle, 1);
        expect(Throttler.isBusy('readme-throttle'), isTrue);
        Throttler.cancel('readme-throttle');
        expect(Throttler.isActive('readme-throttle'), isFalse);

        async.elapse(const Duration(milliseconds: 300));
        expect(taggedDebounce, 0);

        scope.disposeSync();
        expect(searchDebouncer.isDisposed, isTrue);
        expect(scrollThrottler.isDisposed, isTrue);
      });
    });

    test(
      'MemoizationCache deduplicates concurrent in-flight callers',
      () async {
        final cache = MemoizationCache<String, String>(maxEntries: 64);
        var calls = 0;

        try {
          final results = await Future.wait([
            cache.run(
              'profile:42',
              () async {
                calls++;
                return 'Ada';
              },
              ttl: const Duration(minutes: 5),
            ),
            cache.run(
              'profile:42',
              () async {
                calls++;
                return 'Ada';
              },
              ttl: const Duration(minutes: 5),
            ),
          ]);

          expect(calls, 1);
          expect(results, ['Ada', 'Ada']);
        } finally {
          cache.dispose();
        }
      },
    );

    test('MZLogger + MZLoggerX metadata sanitization via JsonOutput', () {
      final lines = <String>[];
      final callerMetadata = <String, dynamic>{
        'userId': 'u-42',
        'apiToken': 'secret-value',
      };
      final logger =
          MZLogger(
              minimumLevel: LogLevel.debug,
              output: JsonOutput(
                prettyPrint: false,
                sanitizer: const LogSanitizer(),
                writer: lines.add,
              ),
            )
            ..info(
              'Session initialized',
              name: 'Auth',
              metadata: callerMetadata,
            )
            ..dispose();

      expect(logger.isDisposed, isTrue);
      expect(lines, hasLength(1));
      final decoded = jsonDecode(lines.single) as Map<String, dynamic>;
      expect(decoded['name'], 'Auth');
      expect(decoded['userId'], 'u-42');
      expect(decoded['apiToken'], isNot('secret-value'));
      expect(callerMetadata['apiToken'], 'secret-value');
    });
  });
}
