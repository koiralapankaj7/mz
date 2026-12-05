import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

LogEntry entry(String name) => LogEntry(
  name: name,
  level: LogLevel.info,
  timestamp: DateTime.utc(2026),
);

class RecordingOutput extends LogOutput {
  final events = <String>[];
  int flushes = 0;
  bool failFlush = false;
  @override
  void writeEntry(LogEntry entry) => events.add(entry.name);
  @override
  void writeGroup(LogGroup group, List<LogEntry> entries) =>
      events.add('${group.title}:${entries.map((e) => e.name).join(',')}');
  @override
  Future<void> flush() async {
    flushes++;
    if (failFlush) throw StateError('flush');
  }
}

class ExpiryProbe extends AsyncLogger {
  ExpiryProbe({required super.output, super.onError})
    : super(
        maxPendingTasks: 1,
        batchSize: 1,
        groupTimeout: const Duration(days: 1),
      );
  bool active(String id) => hasActiveLogGroup(id);
  void expire(LogGroup group) => expireGroup(group);
}

// Native virtual-time fixtures drive Timer-based log turns. The web scheduler
// uses MessageChannel; logger_live_scheduler_test.dart covers it without mocks.
void main() {
  test(
    'FIFO includes starts and completions when a group ID is reused',
    () async {
      final output = RecordingOutput();
      final logger = AsyncLogger(output: output, batchSize: 1)
        ..startGroup(const LogGroup(id: 'g', title: 'first', description: ''))
        ..logEntry(entry('a'), groupId: 'g')
        ..completeGroup('g')
        ..startGroup(const LogGroup(id: 'g', title: 'second', description: ''))
        ..logEntry(entry('b'), groupId: 'g');
      final close = logger.close();
      expect(identical(close, logger.close()), isTrue);
      expect(logger.logEntry(entry('late')), isFalse);
      await close;
      expect(output.events, ['first:a', 'second:b']);
      expect(output.flushes, 1);
      expect(logger.pendingCount, 0);
      expect(identical(close, logger.close()), isTrue);
    },
  );

  test(
    'accepted entries survive disable and filtering runs exactly once',
    () async {
      final output = RecordingOutput();
      var filters = 0;
      var observed = 0;
      final logger =
          AsyncLogger(
              output: output,
              filter: (entry, group) {
                filters++;
                return entry.name == 'skip';
              },
              observer: (entry, group) => observed++,
            )
            ..logEntry(entry('keep'))
            ..logEntry(entry('skip'))
            ..isEnabled = false;
      await logger.close();
      expect(filters, 2);
      expect(observed, 1);
      expect(output.events, ['keep']);
    },
  );

  test(
    'bounded admission rejects overflow without losing accepted work',
    () async {
      final output = RecordingOutput();
      final logger = AsyncLogger(output: output, maxPendingTasks: 2)
        ..logEntry(entry('a'))
        ..logEntry(entry('b'));
      expect(() => logger.logEntry(entry('overflow')), throwsStateError);
      await logger.close();
      expect(output.events, ['a', 'b']);
    },
  );

  test('batches yield and immediate disposal discards queued commands', () {
    fakeAsync((clock) {
      final output = RecordingOutput();
      final logger = AsyncLogger(output: output, batchSize: 1)
        ..logEntry(entry('a'))
        ..logEntry(entry('b'));
      Timer.run(() => output.events.add('other event'));
      clock.elapse(Duration.zero);
      expect(output.events, ['a', 'other event', 'b']);
      logger
        ..logEntry(entry('discard'))
        ..dispose();
      clock.elapse(const Duration(minutes: 10));
      expect(output.events, ['a', 'other event', 'b']);
      expect(logger.logEntry(entry('after dispose')), isFalse);
      expect(clock.nonPeriodicTimerCount, 0);
    });
  }, testOn: 'vm');

  test('output flush failure is awaitable and close can retry', () async {
    final output = RecordingOutput()..failFlush = true;
    final logger = AsyncLogger(output: output)..logEntry(entry('a'));
    await expectLater(logger.close(), throwsStateError);
    output.failFlush = false;
    await logger.close();
    expect(output.events, ['a']);
    expect(output.flushes, 2);
  });

  test(
    'observer errors report once and later commands still deliver',
    () async {
      final errors = <Object>[];
      final output = RecordingOutput();
      final logger =
          AsyncLogger(
              output: output,
              observer: (entry, group) {
                if (entry.name == 'bad') throw StateError('observer');
              },
              onError: (error, stack) => errors.add(error),
            )
            ..logEntry(entry('bad'))
            ..logEntry(entry('good'));
      await logger.close();
      expect(errors, hasLength(1));
      expect(output.events, ['good']);
    },
  );

  test(
    'reentrant entries drain and reentrant disposal stops callbacks',
    () async {
      final output = RecordingOutput();
      late AsyncLogger logger;
      logger = AsyncLogger(
        output: output,
        observer: (item, group) {
          if (item.name == 'a') logger.logEntry(entry('b'));
        },
      )..logEntry(entry('a'));
      // Let the first event turn enqueue its reentrant entry before closing.
      await Future<void>.delayed(Duration.zero);
      await logger.close();
      expect(output.events, ['a', 'b']);
    },
  );

  test('replacement cancels the old group timeout', () {
    fakeAsync((clock) {
      final output = RecordingOutput();
      final logger = MZLogger(
        output: output,
        groupTimeout: const Duration(seconds: 2),
      )..startGroup(const LogGroup(id: 'g', title: 'old', description: ''));
      clock.elapse(const Duration(seconds: 1));
      logger
        ..startGroup(const LogGroup(id: 'g', title: 'new', description: ''))
        ..logEntry(entry('new'), groupId: 'g');
      clock.elapse(const Duration(seconds: 1));
      expect(output.events, isEmpty);
      clock.elapse(const Duration(seconds: 1));
      expect(output.events, ['new:new']);
      logger.dispose();
      expect(clock.nonPeriodicTimerCount, 0);
    });
  });

  test('group helper preserves operation failure after timeout', () async {
    final output = RecordingOutput();
    final logger = MZLogger(output: output, groupTimeout: Duration.zero);
    final operation = Completer<int>();
    final result = logger.group('g', 'group', () => operation.future);
    final error = StateError('operation');
    final assertion = expectLater(result, throwsA(same(error)));
    await Future<void>.delayed(Duration.zero);
    operation.completeError(error);
    await assertion;
    logger.dispose();
  });

  test('synchronous filtering reports rejection and disposal stays inert', () {
    final output = RecordingOutput();
    final logger = MZLogger(output: output, filter: (entry, group) => true);
    expect(logger.logEntry(entry('filtered')), isFalse);
    logger
      ..dispose()
      ..isEnabled = true;
    expect(logger.guard(() => fail('disposed callback')), isFalse);
    expect(logger.logEntry(entry('disposed')), isFalse);
  });

  test(
    'sampling applies once to admission, not again during delivery',
    () async {
      final output = RecordingOutput();
      final logger = AsyncLogger(output: output, sampleRate: 0.5);
      var accepted = 0;
      for (var i = 0; i < 1000; i++) {
        if (logger.logEntry(entry('$i'))) accepted++;
      }
      await logger.close();
      expect(output.events, hasLength(accepted));
      expect(accepted, greaterThan(0));
      expect(accepted, lessThan(1000));
    },
  );

  test('disabled group timeout releases its timer and entries', () {
    fakeAsync((clock) {
      final output = RecordingOutput();
      final logger =
          AsyncLogger(
              output: output,
              groupTimeout: const Duration(seconds: 1),
            )
            ..startGroup(const LogGroup(id: 'g', title: 'g', description: ''))
            ..logEntry(entry('a'), groupId: 'g');
      clock.elapse(Duration.zero);
      logger.isEnabled = false;
      clock.elapse(const Duration(seconds: 2));
      expect(output.events, ['g:a']);
      expect(clock.nonPeriodicTimerCount, 0);
      logger.dispose();
    });
  }, testOn: 'vm');

  test('reentrant disposal cancels pending and current delivery', () async {
    final output = RecordingOutput();
    late AsyncLogger logger;
    logger =
        AsyncLogger(
            output: output,
            observer: (item, group) => logger.dispose(),
          )
          ..logEntry(entry('first'))
          ..logEntry(entry('second'));
    await logger.close();
    expect(output.events, isEmpty);
    expect(logger.pendingCount, 0);
  });

  test('invalid async limits fail eagerly', () {
    expect(() => AsyncLogger(batchSize: 0), throwsArgumentError);
    expect(() => AsyncLogger(maxPendingTasks: 0), throwsArgumentError);
  });

  test('full queue defers expiry and delivers accepted group entry', () {
    fakeAsync((clock) {
      final output = RecordingOutput();
      final errors = <Object>[];
      final logger = AsyncLogger(
        output: output,
        maxPendingTasks: 1,
        batchSize: 1,
        groupTimeout: const Duration(seconds: 1),
        onError: (error, _) => errors.add(error),
      );
      Timer(
        const Duration(seconds: 1),
        () => logger.logEntry(entry('edge'), groupId: 'g'),
      );
      logger.startGroup(const LogGroup(id: 'g', title: 'g', description: ''));
      clock
        ..elapse(Duration.zero)
        ..elapse(const Duration(seconds: 1));
      expect(errors, isEmpty);
      expect(output.events, ['g:edge']);
      expect(logger.pendingCount, 0);
      expect(clock.nonPeriodicTimerCount, 0);
      var closed = false;
      unawaited(logger.close().then((_) => closed = true));
      clock.flushMicrotasks();
      expect(closed, isTrue);
      expect(output.events, ['g:edge']);
    });
  }, testOn: 'vm');

  test(
    'multiple deferred expirations stay FIFO within command capacity',
    () {
      fakeAsync((clock) {
        final output = RecordingOutput();
        final errors = <Object>[];
        late AsyncLogger logger;
        logger = AsyncLogger(
          output: output,
          maxPendingTasks: 1,
          batchSize: 1,
          groupTimeout: const Duration(seconds: 1),
          observer: (_, _) => expect(logger.pendingCount, lessThanOrEqualTo(1)),
          onError: (error, _) => errors.add(error),
        );
        Timer(
          const Duration(seconds: 1),
          () => logger.logEntry(entry('edge'), groupId: 'g0'),
        );
        for (var i = 0; i < 3; i++) {
          logger.startGroup(LogGroup(id: 'g$i', title: 'g$i', description: ''));
          clock.elapse(Duration.zero);
          logger.logEntry(entry('item$i'), groupId: 'g$i');
          clock.elapse(Duration.zero);
        }
        clock.elapse(const Duration(seconds: 1));
        expect(errors, isEmpty);
        expect(output.events, ['g0:item0,edge', 'g1:item1', 'g2:item2']);
        expect(logger.pendingCount, 0);
        expect(clock.nonPeriodicTimerCount, 0);
        logger.dispose();
      });
    },
    testOn: 'vm',
  );

  test('disposal clears queued work and deferred expiry ownership', () {
    fakeAsync((clock) {
      final output = RecordingOutput();
      final errors = <Object>[];
      final logger = AsyncLogger(
        output: output,
        maxPendingTasks: 1,
        batchSize: 1,
        groupTimeout: const Duration(seconds: 1),
        onError: (error, _) => errors.add(error),
      );
      Timer(
        const Duration(seconds: 1),
        () => logger.logEntry(entry('edge'), groupId: 'g'),
      );
      logger.startGroup(const LogGroup(id: 'g', title: 'g', description: ''));
      clock.elapse(Duration.zero);
      Timer(const Duration(seconds: 1), logger.dispose);
      clock.elapse(const Duration(seconds: 2));
      expect(errors, isEmpty);
      expect(output.events, isEmpty);
      expect(logger.pendingCount, 0);
      expect(clock.nonPeriodicTimerCount, 0);
    });
  }, testOn: 'vm');

  test('deferred old expiry cannot complete a replacement group', () {
    fakeAsync((clock) {
      final output = RecordingOutput();
      final errors = <Object>[];
      final logger = AsyncLogger(
        output: output,
        maxPendingTasks: 1,
        batchSize: 1,
        groupTimeout: const Duration(seconds: 1),
        onError: (error, _) => errors.add(error),
      );
      Timer(
        const Duration(seconds: 1),
        () => logger.startGroup(
          const LogGroup(id: 'g', title: 'new', description: ''),
        ),
      );
      logger.startGroup(const LogGroup(id: 'g', title: 'old', description: ''));
      clock
        ..elapse(Duration.zero)
        ..elapse(const Duration(seconds: 1));
      expect(output.events, isEmpty);
      logger.logEntry(entry('new'), groupId: 'g');
      clock
        ..elapse(Duration.zero)
        ..elapse(const Duration(seconds: 1));
      expect(errors, isEmpty);
      expect(output.events, ['new:new']);
      expect(logger.pendingCount, 0);
      expect(clock.nonPeriodicTimerCount, 0);
      logger.dispose();
    });
  }, testOn: 'vm');

  test(
    'live expiry drains through the platform event-loop scheduler',
    () async {
      final output = RecordingOutput();
      final errors = <Object>[];
      final logger = ExpiryProbe(
        output: output,
        onError: (error, _) => errors.add(error),
      );
      const group = LogGroup(id: 'g', title: 'g', description: '');
      try {
        logger.startGroup(group);
        for (var i = 0; i < 100 && !logger.active('g'); i++) {
          await Future<void>.delayed(const Duration(milliseconds: 1));
        }
        expect(logger.active('g'), isTrue);
        logger.logEntry(entry('retained'), groupId: 'g');
        expect(logger.pendingCount, 1);
        logger.expire(group);
        expect(logger.pendingCount, 1);
        await logger.close();
        expect(errors, isEmpty);
        expect(output.events, ['g:retained']);
        expect(logger.active('g'), isFalse);
        expect(logger.pendingCount, 0);
      } finally {
        logger.dispose();
      }
    },
  );

  for (final route in ['output', 'observer', 'group']) {
    test('throwing error handler reports once for $route', () async {
      final originalFailure = StateError(route);
      final hookFailure = StateError('hook');
      final reports = <Object>[];
      final zoneErrors = <Object>[];
      final done = Completer<void>();
      final output = QueuedFailureOutput(originalFailure, route);
      unawaited(
        runZonedGuarded(() async {
          final logger = AsyncLogger(
            output: output,
            batchSize: 1,
            observer: (item, _) {
              if (route == 'observer' && item.name == 'bad') {
                throw originalFailure;
              }
            },
            onError: (error, _) {
              reports.add(error);
              throw hookFailure;
            },
          );
          if (route == 'group') {
            logger
              ..startGroup(const LogGroup(id: 'g', title: 'g', description: ''))
              ..logEntry(entry('bad'), groupId: 'g')
              ..completeGroup('g');
          } else {
            logger.logEntry(entry('bad'));
          }
          logger.logEntry(entry('good'));
          await logger.close();
          done.complete();
        }, (error, _) => zoneErrors.add(error)),
      );
      await done.future;
      expect(reports, [same(originalFailure)]);
      expect(zoneErrors, [same(hookFailure)]);
      expect(output.events, ['good']);
    });
  }
}

class QueuedFailureOutput extends RecordingOutput {
  QueuedFailureOutput(this.failure, this.route);
  final StateError failure;
  final String route;
  @override
  void writeEntry(LogEntry entry) {
    if (route == 'output' && entry.name == 'bad') throw failure;
    super.writeEntry(entry);
  }

  @override
  void writeGroup(LogGroup group, List<LogEntry> entries) {
    if (route == 'group') throw failure;
    super.writeGroup(group, entries);
  }
}
