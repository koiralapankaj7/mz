import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

class _Output extends LogOutput {
  final groups = <LogGroup>[];
  final entries = <LogEntry>[];
  bool disposed = false;

  @override
  void writeEntry(LogEntry entry) => entries.add(entry);

  @override
  void writeGroup(LogGroup group, List<LogEntry> entries) {
    groups.add(group);
    this.entries.addAll(entries);
  }

  @override
  Future<void> flush() async {}

  void dispose() => disposed = true;
}

class _DownOutput extends LogOutput {
  @override
  void writeEntry(LogEntry entry) => throw StateError('disk full');

  @override
  Future<void> flush() async {}
}

class _Event extends BaseEvent<void> {
  @override
  void buildAction(EventManager<void> manager) {}
}

class _Work extends BaseEvent<int> {
  _Work(this.action, {super.token});

  final FutureOr<int> Function() action;

  @override
  FutureOr<int> buildAction(EventManager<int> manager) => action();
}

class _FailingDetachLogger extends EventLogger<void> {
  _FailingDetachLogger({super.observer, super.onError})
    : super(output: _Output());
  final failure = StateError('detach');

  @override
  void Function() observeEvent(BaseEvent<void> event, StateListener listener) {
    final cancel = super.observeEvent(event, listener);
    return () {
      cancel();
      throw failure;
    };
  }
}

void main() {
  test('listeners hear of every group that ends, written or not', () {
    final logger = EventLogger<void>(
      output: MultiOutput([_Output(), _DownOutput()]),
      onError: (_, _) {},
    );
    addTearDown(logger.dispose);
    final ended = <Object?>[];
    logger
      ..addPayloadListener((key, _) => ended.add(key))
      ..startGroup(const LogGroup(id: 'g', title: 'g', description: 'g'))
      ..logEntry(
        LogEntry(name: 'a', level: LogLevel.info, timestamp: DateTime.utc(1)),
        groupId: 'g',
      );
    expect(logger.completeGroup('g'), isFalse);
    expect(ended, ['a', 'g']);
    logger.isEnabled = false;
    expect(logger.completeGroup('g'), isFalse);
    expect(ended, ['a', 'g']);
  });

  test('history validates positive capacity at runtime', () {
    expect(() => EventLogger<void>(maxHistorySize: 0), throwsArgumentError);
    expect(() => EventLogger<void>(maxHistorySize: -1), throwsArgumentError);
  });

  test('eviction detaches the evicted event and keeps bounded admissions', () {
    final output = _Output();
    final logger = EventLogger<void>(maxHistorySize: 1, output: output);
    addTearDown(logger.dispose);
    final first = _Event();
    final second = _Event();
    logger.addEvent(first);
    first.stateController.value = EventState.queue();
    logger.addEvent(second);
    expect(first.stateController.listenerCount, 0);
    expect(second.stateController.listenerCount, 1);
    expect(logger.events, [second]);
    expect(logger.trackedEventCount, 1);
    first.stateController.value = EventState.complete();
    expect(output.groups, isEmpty);
  });

  test('clear removes owned subscriptions and preserves caller listeners', () {
    final logger = EventLogger<void>(output: _Output());
    addTearDown(logger.dispose);
    final event = _Event();
    var callerNotifications = 0;
    event.stateController.addListener((_) => callerNotifications++);
    logger
      ..addEvent(event)
      ..clear();
    expect(event.stateController.listenerCount, 1);
    expect(logger.trackedEventCount, 0);
    expect(logger.eventCount, 0);
    event.stateController.value = EventState.queue();
    expect(callerNotifications, 1);
  });

  test('dispose reaches base resources and cancels group timeout output', () {
    fakeAsync((clock) {
      final output = _Output();
      final logger = EventLogger<void>(output: output);
      final event = _Event();
      logger.addEvent(event);
      event.stateController.value = EventState.queue();
      logger
        ..dispose()
        ..dispose();
      expect(event.stateController.listenerCount, 0);
      expect(logger.eventCount, 0);
      expect(logger.trackedEventCount, 0);
      expect(logger.guard(() => fail('disposed guard')), isFalse);
      logger.startGroup(
        const LogGroup(id: 'late', title: 'late', description: 'late'),
      );
      clock.elapse(const Duration(minutes: 6));
      expect(output.groups, isEmpty);
      expect(output.disposed, isFalse);
    });
  });

  test('terminal event detaches logging while preserving retained history', () {
    final output = _Output();
    final logger = EventLogger<void>(output: output);
    addTearDown(logger.dispose);
    final event = _Event();
    logger.addEvent(event);
    event.stateController
      ..value = EventState.queue()
      ..value = EventState.complete();
    expect(event.stateController.listenerCount, 0);
    expect(logger.trackedEventCount, 0);
    expect(logger.events, [event]);
    expect(output.groups, hasLength(1));
  });

  test(
    'reusing an event creates fresh groups without retaining subscriptions',
    () {
      final output = _Output();
      final logger = EventLogger<void>(output: output);
      addTearDown(logger.dispose);
      final event = _Event();
      for (var iteration = 0; iteration < 2; iteration++) {
        logger.addEvent(event);
        event.stateController
          ..value = EventState.queue()
          ..value = EventState.complete();
      }
      expect(output.groups, hasLength(2));
      expect(output.groups[0].id, isNot(output.groups[1].id));
      expect(event.stateController.listenerCount, 0);
      expect(logger.eventCount, 2);
    },
  );

  test('two loggers independently track the same event', () {
    final firstOutput = _Output();
    final secondOutput = _Output();
    final first = EventLogger<void>(output: firstOutput);
    final second = EventLogger<void>(output: secondOutput);
    addTearDown(first.dispose);
    addTearDown(second.dispose);
    final event = _Event();
    first.addEvent(event);
    second.addEvent(event);
    event.stateController
      ..value = EventState.queue()
      ..value = EventState.complete();
    expect(firstOutput.groups, hasLength(1));
    expect(secondOutput.groups, hasLength(1));
    expect(firstOutput.groups.single.id, isNot(secondOutput.groups.single.id));
    expect(event.stateController.listenerCount, 0);
  });

  test('expired group can be recreated for subsequent event states', () {
    fakeAsync((clock) {
      final output = _Output();
      final logger = EventLogger<void>(output: output);
      final event = _Event();
      logger.addEvent(event);
      event.stateController.value = EventState.queue();
      clock.elapse(const Duration(minutes: 6));
      event.stateController
        ..value = EventState.start()
        ..value = EventState.complete();
      expect(output.groups, hasLength(2));
      expect(logger.trackedEventCount, 0);
      logger.dispose();
    });
  });

  test(
    'disabled terminal delivery still releases subscriptions and groups',
    () {
      fakeAsync((clock) {
        final output = _Output();
        final logger = EventLogger<void>(output: output);
        final event = _Event();
        logger.addEvent(event);
        event.stateController.value = EventState.queue();
        logger.isEnabled = false;
        event.stateController.value = EventState.complete();
        expect(event.stateController.listenerCount, 0);
        expect(logger.trackedEventCount, 0);
        logger.isEnabled = true;
        clock.elapse(const Duration(minutes: 6));
        expect(output.groups, isEmpty);
        logger.dispose();
      });
    },
  );

  test(
    'observer can clear during terminal logging without stale group errors',
    () {
      late EventLogger<void> logger;
      final event = _Event();
      logger = EventLogger<void>(
        output: _Output(),
        observer: (entry, _) {
          if (entry.name == 'Completed') logger.clear();
        },
      );
      addTearDown(logger.dispose);
      logger.addEvent(event);
      event.stateController
        ..value = EventState.queue()
        ..value = EventState.complete();
      expect(logger.eventCount, 0);
      expect(logger.trackedEventCount, 0);
      expect(event.stateController.listenerCount, 0);
    },
  );

  test('observer disposal prevents further output and late subscriptions', () {
    late EventLogger<void> logger;
    final output = _Output();
    final event = _Event();
    logger = EventLogger<void>(
      output: output,
      observer: (_, _) => logger.dispose(),
    )..addEvent(event);
    event.stateController.value = EventState.queue();
    // Disposal closes admission before the attempted rewatch.
    logger.addEvent(_Event());
    expect(logger.isDisposed, isTrue);
    expect(logger.guard(() => fail('disposed callback')), isFalse);
    expect(event.stateController.listenerCount, 0);
    expect(logger.eventCount, 0);
    expect(output.groups, isEmpty);
  });

  test('duplicate admissions keep exactly one active observation', () {
    final logger = EventLogger<void>(maxHistorySize: 2, output: _Output());
    addTearDown(logger.dispose);
    final event = _Event();
    logger
      ..addEvent(event)
      ..addEvent(event)
      ..addEvent(event);
    expect(event.stateController.listenerCount, 1);
    expect(logger.trackedEventCount, 1);
    expect(logger.eventCount, 2);
    event.stateController.value = EventState.complete();
    expect(event.stateController.listenerCount, 0);
  });

  test(
    'clear attempts every detach and notifies despite a teardown failure',
    () {
      final logger = _FailingDetachLogger();
      final first = _Event();
      final second = _Event();
      logger
        ..addEvent(first)
        ..addEvent(second);
      var notifications = 0;
      logger.addListener(() => notifications++);
      expect(logger.clear, throwsA(same(logger.failure)));
      expect(first.stateController.listenerCount, 0);
      expect(second.stateController.listenerCount, 0);
      expect(logger.trackedEventCount, 0);
      expect(logger.eventCount, 0);
      expect(notifications, 1);
      logger.dispose();
    },
  );

  test('disposal completes all layers before rethrowing detach failure', () {
    final logger = _FailingDetachLogger();
    final event = _Event();
    logger.addEvent(event);
    expect(logger.dispose, throwsA(same(logger.failure)));
    expect(logger.isDisposed, isTrue);
    expect(logger.guard(() => fail('disposed')), isFalse);
    expect(logger.trackedEventCount, 0);
    expect(event.stateController.listenerCount, 0);
    logger.dispose();
  });

  test('terminal observer error wins over a subsequent detach failure', () {
    final observerFailure = StateError('observer');
    final logger = _FailingDetachLogger(
      observer: (_, _) => throw observerFailure,
      onError: (error, stack) => Error.throwWithStackTrace(
        error,
        stack ?? StackTrace.current,
      ),
    );
    final event = _Event();
    logger.addEvent(event);
    expect(
      () => event.stateController.value = EventState.complete(),
      throwsA(same(observerFailure)),
    );
    expect(event.stateController.listenerCount, 0);
    expect(logger.trackedEventCount, 0);
    logger.dispose();
  });

  test('a sanitized log keeps failures and cancellations', () async {
    final lines = <String>[];
    final manager = EventManager<int>(
      logger: EventLogger<int>(
        output: JsonOutput(
          prettyPrint: false,
          sanitizer: const LogSanitizer(),
          writer: lines.add,
        ),
      ),
    );
    addTearDown(manager.dispose);

    await manager.enqueue(
      _Work(
        () => throw StateError('refused, password: hunter2'),
      ),
    );
    final token = EventToken();
    final held = manager.enqueue(
      _Work(() => Completer<int>().future, token: token),
    );
    token.cancel(reason: const Duration(seconds: 1));
    await held;

    final text = lines.join('\n');
    expect(text, contains('refused, password: ********'));
    expect(text, isNot(contains('hunter2')));
    expect(text, contains('0:00:01.000000'));
  });
}
