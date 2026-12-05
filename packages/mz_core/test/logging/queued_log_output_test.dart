import 'dart:async';

import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

LogEntry _entry(int id) => LogEntry(
  name: '$id',
  timestamp: DateTime.utc(2026),
  level: LogLevel.info,
  message: 'entry $id',
);

void main() {
  test('FIFO batching drains arrivals and shares active flush', () async {
    final gate = Completer<void>();
    final batches = <List<String>>[];
    final output =
        QueuedLogOutput(
            capacity: 8,
            batchSize: 2,
            writeBatch: (entries) async {
              batches.add(entries.map((e) => e.name).toList());
              expect(() => entries.clear(), throwsUnsupportedError);
              if (batches.length == 1) await gate.future;
            },
          )
          ..writeEntry(_entry(1))
          ..writeEntry(_entry(2));
    final first = output.flush();
    expect(identical(first, output.flush()), isTrue);
    await Future<void>.value();
    output.writeEntry(_entry(3));
    expect(output.pendingCount, 3);
    gate.complete();
    await first;
    expect(batches, [
      ['1', '2'],
      ['3'],
    ]);
    expect(output.pendingCount, 0);
    await output.close();
  });

  test('synchronous destinations yield before draining every batch', () async {
    final heartbeat = Completer<int>();
    var batches = 0;
    final output = QueuedLogOutput(
      capacity: 100,
      batchSize: 1,
      writeBatch: (_) {
        batches++;
      },
    );
    for (var i = 0; i < 100; i++) {
      output.writeEntry(_entry(i));
    }
    Timer.run(() => heartbeat.complete(batches));
    final flushing = output.flush();
    expect(await heartbeat.future, allOf(greaterThan(0), lessThan(100)));
    await flushing;
    expect(batches, 100);
    expect(output.pendingCount, 0);
    await output.close();
  });

  test(
    'close during a yielded drain shares completion and keeps FIFO',
    () async {
      final names = <String>[];
      final closingStarted = Completer<void>();
      final output = QueuedLogOutput(
        capacity: 100,
        batchSize: 1,
        writeBatch: (entries) =>
            names.addAll(entries.map((entry) => entry.name)),
      );
      for (var i = 0; i < 100; i++) {
        output.writeEntry(_entry(i));
      }
      final flushing = output.flush();
      Timer.run(() {
        final closing = output.close();
        expect(identical(closing, output.close()), isTrue);
        expect(output.isClosed, isFalse);
        expect(() => output.writeEntry(_entry(101)), throwsStateError);
        closingStarted.complete(closing);
      });
      await closingStarted.future;
      await flushing;
      expect(output.isClosed, isTrue);
      expect(names, [for (var i = 0; i < 100; i++) '$i']);
      expect(output.pendingCount, 0);
    },
  );

  test(
    'a later batch failure preserves only undelivered FIFO entries',
    () async {
      final names = <String>[];
      var failSecond = true;
      final output =
          QueuedLogOutput(
              capacity: 3,
              batchSize: 1,
              writeBatch: (entries) {
                if (failSecond && entries.single.name == '2') {
                  throw StateError('second');
                }
                names.add(entries.single.name);
              },
            )
            ..writeEntry(_entry(1))
            ..writeEntry(_entry(2))
            ..writeEntry(_entry(3));
      await expectLater(output.flush(), throwsStateError);
      expect(names, ['1']);
      expect(output.pendingCount, 2);
      failSecond = false;
      await output.close();
      expect(names, ['1', '2', '3']);
      expect(output.pendingCount, 0);
    },
  );

  test('drop-oldest bounds the waiting queue', () async {
    final written = <String>[];
    final output = QueuedLogOutput(
      capacity: 2,
      batchSize: 2,
      writeBatch: (entries) => written.addAll(entries.map((e) => e.name)),
    );
    for (var i = 0; i < 10; i++) {
      expect(output.tryWrite(_entry(i)), isTrue);
      expect(output.pendingCount, lessThanOrEqualTo(2));
    }
    await output.close();
    expect(written, ['8', '9']);
    expect(output.droppedCount, 8);
  });

  test(
    'drop-newest and reject policies do not mutate accepted entries',
    () async {
      for (final policy in [
        LogOverflowPolicy.dropNewest,
        LogOverflowPolicy.reject,
      ]) {
        final written = <String>[];
        final output = QueuedLogOutput(
          capacity: 1,
          batchSize: 1,
          overflowPolicy: policy,
          writeBatch: (entries) => written.addAll(entries.map((e) => e.name)),
        )..writeEntry(_entry(1));
        if (policy == LogOverflowPolicy.reject) {
          expect(
            () => output.tryWrite(_entry(2)),
            throwsA(isA<LogQueueOverflow>()),
          );
          expect(output.droppedCount, 0);
        } else {
          expect(output.tryWrite(_entry(2)), isFalse);
          expect(output.droppedCount, 1);
        }
        await output.close();
        expect(written, ['1']);
      }
    },
  );

  test('active batches cannot be evicted', () async {
    final gate = Completer<void>();
    final output = QueuedLogOutput(
      capacity: 1,
      batchSize: 1,
      writeBatch: (_) => gate.future,
    )..writeEntry(_entry(1));
    final flush = output.flush();
    await Future<void>.value();
    expect(output.tryWrite(_entry(2)), isFalse);
    expect(output.pendingCount, 1);
    gate.complete();
    await flush;
    expect(output.droppedCount, 1);
    await output.close();
  });

  test('failed batch is restored before arrivals and can retry', () async {
    final gate = Completer<void>();
    final written = <String>[];
    var fail = true;
    final output =
        QueuedLogOutput(
            capacity: 3,
            batchSize: 2,
            writeBatch: (entries) async {
              if (fail) await gate.future;
              written.addAll(entries.map((e) => e.name));
            },
          )
          ..writeEntry(_entry(1))
          ..writeEntry(_entry(2));
    final failed = expectLater(output.flush(), throwsStateError);
    await Future<void>.value();
    output.writeEntry(_entry(3));
    gate.completeError(StateError('writer'));
    await failed;
    expect(output.pendingCount, 3);
    fail = false;
    await output.flush();
    expect(written, ['1', '2', '3']);
    await output.close();
  });

  test('automatic failure reports once and waits for explicit retry', () async {
    var failures = 0;
    var attempts = 0;
    var fail = true;
    final reported = Completer<void>();
    final output = QueuedLogOutput(
      capacity: 2,
      batchSize: 1,
      writeBatch: (_) {
        attempts++;
        if (fail) throw StateError('writer');
      },
      onError: (_, _) {
        failures++;
        reported.complete();
      },
    )..writeEntry(_entry(1));
    await reported.future;
    output.writeEntry(_entry(2));
    await Future<void>.value();
    expect(attempts, 1);
    expect(failures, 1);
    fail = false;
    await output.close();
    expect(output.pendingCount, 0);
  });

  test(
    'close rejects writes, shares completion and retries failures',
    () async {
      var fail = true;
      final output = QueuedLogOutput(
        writeBatch: (_) {
          if (fail) throw StateError('close');
        },
      )..writeEntry(_entry(1));
      final closing = output.close();
      expect(identical(closing, output.close()), isTrue);
      expect(() => output.writeEntry(_entry(2)), throwsStateError);
      await expectLater(closing, throwsStateError);
      expect(output.isClosed, isFalse);
      expect(output.pendingCount, 1);
      fail = false;
      await output.close();
      expect(output.isClosed, isTrue);
      expect(output.pendingCount, 0);
      expect(identical(output.close(), output.close()), isTrue);
    },
  );

  test(
    'group writes flatten in order and invalid capacity is rejected',
    () async {
      expect(
        () => QueuedLogOutput(capacity: 0, writeBatch: (_) {}),
        throwsArgumentError,
      );
      expect(
        () => QueuedLogOutput(capacity: 2, batchSize: 3, writeBatch: (_) {}),
        throwsArgumentError,
      );
      final names = <String>[];
      final output =
          QueuedLogOutput(
            writeBatch: (entries) => names.addAll(entries.map((e) => e.name)),
          )..writeGroup(
            const LogGroup(id: 'g', title: 'group', description: ''),
            [_entry(1), _entry(2)],
          );
      await output.close();
      expect(names, ['1', '2']);
    },
  );

  test('repeated owners release pending entries at close', () async {
    for (var i = 0; i < 100; i++) {
      final output = QueuedLogOutput(
        capacity: 8,
        batchSize: 4,
        writeBatch: (_) {},
      );
      for (var j = 0; j < 100; j++) {
        output.writeEntry(_entry(j));
        expect(output.pendingCount, lessThanOrEqualTo(8));
      }
      await output.close();
      expect(output.pendingCount, 0);
    }
  });
  test('automatic failure without handler reaches the owning zone', () async {
    final error = StateError('zone');
    final reported = Completer<Object>();
    var fail = true;
    final output = QueuedLogOutput(
      batchSize: 1,
      writeBatch: (_) {
        if (fail) throw error;
      },
    );
    runZonedGuarded(
      () => output.writeEntry(_entry(1)),
      (failure, _) => reported.complete(failure),
    );
    expect(await reported.future, same(error));
    expect(output.pendingCount, 1);
    fail = false;
    await output.close();
  });

  test('shared formatter retains width and color override contracts', () {
    expect(
      LogFormatter.detectTerminalWidthFrom(
        hasTerminal: () => true,
        terminalColumns: () => 20,
      ),
      40,
    );
    expect(
      LogFormatter.detectTerminalWidthFrom(
        hasTerminal: () => true,
        terminalColumns: () => 500,
      ),
      200,
    );
    expect(
      LogFormatter.detectColorSupportFrom(
        hasNoColor: () => true,
        hasTerminal: () => true,
        supportsAnsiEscapes: () => true,
      ),
      isFalse,
    );
    final formatter = LogFormatter(enableColors: false);
    expect(formatter.formatEntry(_entry(1)), contains('entry 1'));
  });

  test(
    'Pass 12 P1-7: tryWrite returns false and leaves pendingCount == 0 when '
    'sanitizer closes output during sanitizeEntry',
    () async {
      late final QueuedLogOutput output;
      Future<void>? closing;
      final written = <LogEntry>[];
      output = QueuedLogOutput(
        sanitizer: _ClosingSanitizer(() {
          closing = output.close();
        }),
        writeBatch: written.addAll,
      );
      expect(output.tryWrite(_entry(1)), isFalse);
      await closing;
      expect(output.isClosed, isTrue);
      expect(output.pendingCount, 0);
      expect(written, isEmpty);
    },
  );
}

class _ClosingSanitizer extends LogSanitizer {
  _ClosingSanitizer(this.onSanitize);

  final void Function() onSanitize;

  @override
  LogEntry sanitizeEntry(LogEntry entry) {
    onSanitize();
    return entry;
  }
}
