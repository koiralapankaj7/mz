import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

class RecordingOutput extends LogOutput {
  final delivered = <String>[];
  @override
  void writeEntry(LogEntry entry) => delivered.add(entry.name);
  @override
  void writeGroup(LogGroup group, List<LogEntry> entries) =>
      delivered.add('${group.title}:${entries.map((e) => e.name).join(',')}');
  @override
  Future<void> flush() async {}
}

class GroupProbe extends AsyncLogger {
  GroupProbe({required super.output, super.onError})
    : super(maxPendingTasks: 1, batchSize: 1);
  bool active(String id) => hasActiveLogGroup(id);
}

LogEntry entry(String name) => LogEntry(
  name: name,
  level: LogLevel.info,
  timestamp: DateTime.utc(2026),
);

Future<void> waitUntil(bool Function() ready) async {
  for (var i = 0; i < 1000 && !ready(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 1));
  }
  expect(ready(), isTrue);
}

void main() {
  test('immediate result survives cleanup when start fills capacity', () async {
    final logger = GroupProbe(output: RecordingOutput());
    addTearDown(logger.dispose);
    expect(await logger.group('g', 'g', () async => 42), 42);
    await waitUntil(() => logger.pendingCount == 0 && !logger.active('g'));
    await logger.close();
  });
  test('operation error and stack survive a full cleanup queue', () async {
    final logger = GroupProbe(output: RecordingOutput());
    addTearDown(logger.dispose);
    final failure = StateError('operation');
    final originalStack = StackTrace.fromString('operation stack');
    Object? caught;
    StackTrace? caughtStack;
    try {
      await logger.group<int>(
        'g',
        'g',
        () => Future<int>.error(failure, originalStack),
      );
    } on Object catch (error, stack) {
      caught = error;
      caughtStack = stack;
    }
    expect(caught, same(failure));
    expect(caughtStack.toString(), originalStack.toString());
    await logger.close();
    expect(logger.active('g'), isFalse);
  });
  test(
    'synchronous operation throw does not mask its original error',
    () async {
      final logger = GroupProbe(output: RecordingOutput());
      addTearDown(logger.dispose);
      final failure = StateError('synchronous operation');
      await expectLater(
        logger.group<int>('g', 'g', () => throw failure),
        throwsA(same(failure)),
      );
      await logger.close();
    },
  );
  for (final disable in [false, true]) {
    test(
      'accepted helper cleans up a full queue with enabled=${!disable}',
      () async {
        final output = RecordingOutput();
        final errors = <Object>[];
        final logger = GroupProbe(
          output: output,
          onError: (error, _) => errors.add(error),
        );
        addTearDown(logger.dispose);
        final value = await logger.group('g', 'g', () async {
          await waitUntil(() => logger.active('g'));
          logger.logEntry(entry('retained'), groupId: 'g');
          expect(logger.pendingCount, 1);
          if (disable) logger.isEnabled = false;
          return 42;
        });
        expect(value, 42);
        await waitUntil(() => output.delivered.isNotEmpty);
        expect(output.delivered, ['g:retained']);
        expect(logger.active('g'), isFalse);
        expect(errors, isEmpty);
        await logger.close();
        expect(output.delivered, ['g:retained']);
      },
    );
  }
  test('old helper cleanup cannot close its queued replacement', () async {
    final output = RecordingOutput();
    final logger = GroupProbe(output: output);
    addTearDown(logger.dispose);
    final result = await logger.group('g', 'old', () async {
      await waitUntil(() => logger.active('g'));
      logger.startGroup(
        const LogGroup(id: 'g', title: 'new', description: ''),
      );
      return 42;
    });
    expect(result, 42);
    await waitUntil(() => logger.pendingCount == 0);
    expect(logger.active('g'), isTrue);
    logger.logEntry(entry('new record'), groupId: 'g');
    await logger.close();
    expect(output.delivered, ['new:new record']);
  });
  for (final shutdown in ['close', 'dispose']) {
    test(
      '$shutdown during operation makes late helper cleanup inert',
      () async {
        final output = RecordingOutput();
        final logger = GroupProbe(output: output);
        addTearDown(logger.dispose);
        final operation = Completer<int>();
        final result = logger.group('g', 'g', () => operation.future);
        await waitUntil(() => logger.active('g'));
        if (shutdown == 'close') {
          await logger.close();
        } else {
          logger.dispose();
        }
        operation.complete(42);
        expect(await result, 42);
        expect(logger.active('g'), isFalse);
        expect(logger.pendingCount, 0);
        expect(output.delivered, isEmpty);
      },
    );
  }
  test(
    'disabled helper does not create a group if operation enables logging',
    () async {
      final output = RecordingOutput();
      final errors = <Object>[];
      final logger = GroupProbe(
        output: output,
        onError: (error, _) => errors.add(error),
      )..isEnabled = false;
      addTearDown(logger.dispose);
      expect(
        await logger.group('g', 'g', () async {
          logger.isEnabled = true;
          return 42;
        }),
        42,
      );
      expect(logger.pendingCount, 0);
      await logger.close();
      expect(errors, isEmpty);
    },
  );
  test('start admission failure does not execute the operation', () async {
    final logger = GroupProbe(output: RecordingOutput())
      ..logEntry(entry('occupies queue'));
    addTearDown(logger.dispose);
    var invoked = false;
    await expectLater(
      logger.group('g', 'g', () async {
        invoked = true;
        return 42;
      }),
      throwsStateError,
    );
    expect(invoked, isFalse);
    await logger.close();
  });

  test(
    'MZLogger.group cleans up active group, buffers, and timer when disabled '
    'inside fn (FakeAsync + real timer)',
    () async {
      // 1. Deterministic timer verification via FakeAsync.
      fakeAsync((clock) {
        final output = RecordingOutput();
        final logger = MZLogger(output: output);
        Object? result;
        unawaited(
          logger
              .group('g', 'Group G', () async {
                // Yield a microtask so the deferred 5-minute group timer arms.
                await Future<void>.value();
                expect(clock.nonPeriodicTimerCount, 1);
                logger
                  ..logEntry(entry('retained'), groupId: 'g')
                  ..isEnabled = false;
                return 42;
              })
              .then((v) => result = v),
        );
        clock.flushMicrotasks();
        expect(result, 42);
        expect(logger.activeGroupCount, 0);
        expect(logger.bufferedEntryCount, 0);
        expect(clock.nonPeriodicTimerCount, 0);
        expect(output.delivered, ['Group G:retained']);
        logger.dispose();
      });

      // 2. Real async execution (works on VM, Chrome JS, and Chrome WASM).
      final output = RecordingOutput();
      final logger = MZLogger(
        output: output,
        groupTimeout: const Duration(milliseconds: 20),
      );
      addTearDown(logger.dispose);
      final value = await logger.group('real', 'Real Group', () async {
        await Future<void>.delayed(Duration.zero);
        logger
          ..logEntry(entry('first'), groupId: 'real')
          ..isEnabled = false;
        return 'ok';
      });
      expect(value, 'ok');
      expect(logger.activeGroupCount, 0);
      expect(logger.bufferedEntryCount, 0);
      expect(output.delivered, ['Real Group:first']);

      // Wait past groupTimeout to ensure no lingering timer fires or throws.
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(logger.activeGroupCount, 0);
      expect(logger.bufferedEntryCount, 0);
      expect(output.delivered, ['Real Group:first']);
    },
  );
}
