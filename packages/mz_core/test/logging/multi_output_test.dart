import 'dart:async';

import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

class ProbeOutput extends LogOutput {
  ProbeOutput({this.write, this.onFlush});
  final void Function()? write;
  final Future<void> Function()? onFlush;
  int entries = 0;
  int groups = 0;
  int flushes = 0;
  @override
  void writeEntry(LogEntry entry) {
    entries++;
    write?.call();
  }

  @override
  void writeGroup(LogGroup group, List<LogEntry> entries) {
    groups++;
    write?.call();
  }

  @override
  Future<void> flush() {
    flushes++;
    return onFlush?.call() ?? Future<void>.value();
  }
}

void main() {
  test('is buffered unless a destination writes at once', () {
    final queue = QueuedLogOutput(writeBatch: (_) {});
    expect(const MultiOutput([]).isBuffered, isTrue);
    expect(MultiOutput([queue]).isBuffered, isTrue);
    expect(MultiOutput([queue, ProbeOutput()]).isBuffered, isFalse);
    expect(ConsoleOutput().isBuffered, isFalse);
  });

  final entry = LogEntry(
    name: 'entry',
    level: LogLevel.info,
    timestamp: DateTime.utc(2026),
  );
  const group = LogGroup(id: 'g', title: 'g', description: '');
  for (final grouped in [false, true]) {
    test(
      'failed ${grouped ? 'group' : 'entry'} still reaches healthy destination',
      () {
        final failure = StateError('failed destination');
        final broken = ProbeOutput(write: () => throw failure);
        final healthy = ProbeOutput();
        final output = MultiOutput([broken, healthy]);
        expect(
          () => grouped
              ? output.writeGroup(group, [entry])
              : output.writeEntry(entry),
          throwsA(same(failure)),
        );
        expect(grouped ? healthy.groups : healthy.entries, 1);
      },
    );
  }
  test('synchronous flush failure does not skip later destinations', () async {
    final failure = StateError('sync flush failure');
    final broken = ProbeOutput(onFlush: () => throw failure);
    final healthy = ProbeOutput();
    await expectLater(
      MultiOutput([broken, healthy]).flush(),
      throwsA(same(failure)),
    );
    expect(healthy.flushes, 1);
  });
  for (final grouped in [false, true]) {
    test(
      '${grouped ? 'group' : 'entry'} failures retain ordered details',
      () {
        final first = StateError('first');
        final second = ArgumentError('second');
        final stack = StackTrace.fromString('destination stack');
        final healthy = ProbeOutput();
        final output = MultiOutput([
          ProbeOutput(write: () => Error.throwWithStackTrace(first, stack)),
          healthy,
          ProbeOutput(write: () => Error.throwWithStackTrace(second, stack)),
        ]);
        try {
          if (grouped) {
            output.writeGroup(group, [entry]);
          } else {
            output.writeEntry(entry);
          }
          fail('Expected all destination failures');
        } on MultiOutputException catch (error) {
          expect(error.failures.map((failure) => failure.index), [0, 2]);
          expect(error.failures.map((failure) => failure.error), [
            same(first),
            same(second),
          ]);
          expect(
            error.failures.every(
              (failure) =>
                  failure.stackTrace.toString().contains('destination stack'),
            ),
            isTrue,
          );
          expect(error.failures.clear, throwsUnsupportedError);
        }
        expect(grouped ? healthy.groups : healthy.entries, 1);
      },
    );

    test(
      '${grouped ? 'group' : 'entry'} snapshots destination changes',
      () {
        final destinations = <LogOutput>[];
        final original = ProbeOutput();
        final replacement = ProbeOutput();
        destinations.addAll([
          ProbeOutput(write: () => destinations[1] = replacement),
          original,
        ]);
        final output = MultiOutput(destinations);
        for (var attempt = 0; attempt < 2; attempt++) {
          if (grouped) {
            output.writeGroup(group, [entry]);
          } else {
            output.writeEntry(entry);
          }
        }
        expect(grouped ? original.groups : original.entries, 1);
        expect(grouped ? replacement.groups : replacement.entries, 1);
      },
    );
  }

  test(
    'flush awaits healthy destination after a synchronous failure',
    () async {
      final gate = Completer<void>();
      final failure = StateError('failed');
      final output = MultiOutput([
        ProbeOutput(onFlush: () => throw failure),
        ProbeOutput(onFlush: () => gate.future),
      ]);
      var settled = false;
      final future = output.flush();
      final observed = future.then<void>(
        (_) => settled = true,
        onError: (Object _, StackTrace _) => settled = true,
      );
      final checked = expectLater(future, throwsA(same(failure)));
      await Future<void>.delayed(Duration.zero);
      expect(settled, isFalse);
      gate.complete();
      await checked;
      await observed;
      expect(settled, isTrue);
    },
  );

  test(
    'flush failures are ordered by slot rather than completion order',
    () async {
      final first = Completer<void>();
      final second = Completer<void>();
      final a = StateError('a');
      final b = StateError('b');
      final healthy = ProbeOutput();
      final future = MultiOutput([
        ProbeOutput(onFlush: () => first.future),
        healthy,
        ProbeOutput(onFlush: () => second.future),
      ]).flush();
      final checked = expectLater(
        future,
        throwsA(
          isA<MultiOutputException>()
              .having(
                (error) =>
                    error.failures.map((failure) => failure.index).toList(),
                'ordered slots',
                [0, 2],
              )
              .having(
                (error) =>
                    error.failures.map((failure) => failure.error).toList(),
                'original exceptions',
                [same(a), same(b)],
              ),
        ),
      );
      second.completeError(b, StackTrace.current);
      await Future<void>.delayed(Duration.zero);
      expect(healthy.flushes, 1);
      first.completeError(a, StackTrace.current);
      await checked;
    },
  );

  test('flush snapshots mutations while starting destinations', () async {
    final original = ProbeOutput();
    final replacement = ProbeOutput();
    final destinations = <LogOutput>[];
    destinations.addAll([
      ProbeOutput(
        onFlush: () {
          destinations[1] = replacement;
          return Future<void>.value();
        },
      ),
      original,
    ]);
    final output = MultiOutput(destinations);
    await output.flush();
    expect((original.flushes, replacement.flushes), (1, 0));
    await output.flush();
    expect((original.flushes, replacement.flushes), (1, 1));
  });

  test('duplicate destination slots each receive the operation', () async {
    final destination = ProbeOutput();
    final output = MultiOutput([destination, destination])
      ..writeEntry(entry)
      ..writeGroup(group, [entry]);
    await output.flush();
    expect(
      (destination.entries, destination.groups, destination.flushes),
      (2, 2, 2),
    );
  });

  test('empty fan-out accepts all operations', () async {
    final output = const MultiOutput([])
      ..writeEntry(entry)
      ..writeGroup(group, [entry]);
    await expectLater(output.flush(), completes);
  });

  test('single write failure retains its original stack trace', () {
    final failure = StateError('failed');
    final stack = StackTrace.fromString('original destination marker');
    final output = MultiOutput([
      ProbeOutput(write: () => Error.throwWithStackTrace(failure, stack)),
      ProbeOutput(),
    ]);
    try {
      output.writeEntry(entry);
      fail('Expected original error');
    } on Object catch (error, trace) {
      expect(error, same(failure));
      expect(trace.toString(), contains('original destination marker'));
    }
  });

  test(
    'async logger reports one aggregate and still delivers healthy output',
    () async {
      final healthy = ProbeOutput();
      final reports = <Object>[];
      final logger = AsyncLogger(
        output: MultiOutput([
          ProbeOutput(write: () => throw StateError('a')),
          healthy,
          ProbeOutput(write: () => throw StateError('b')),
        ]),
        onError: (error, _) => reports.add(error),
      );
      addTearDown(logger.dispose);
      logger.logEntry(entry);
      await logger.close();
      expect(healthy.entries, 1);
      expect(reports.single, isA<MultiOutputException>());
      expect(logger.pendingCount, 0);
    },
  );
}
