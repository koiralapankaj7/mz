@TestOn('vm')
library;

import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:fake_async/fake_async.dart';
import 'package:mz_core/logging_io.dart';
import 'package:test/test.dart';

import '../_fuzz/fuzz_seeds.dart';

void main() {
  for (final kind in _Kind.values) {
    test('$kind tries a failed write again, each time later', () {
      fakeAsync((clock) {
        final destination = _Destination(kind, clock)..isBroken = true;
        MZLogger(output: destination.output).info('0');
        clock.elapse(const Duration(minutes: 2));
        final waits = [
          for (final (i, time) in destination.attempts.indexed.skip(1))
            (time - destination.attempts[i - 1]).inMilliseconds,
        ];
        expect(waits.take(5), [20, 40, 80, 160, 320]);
        expect(waits.skip(11), everyElement(30000));
        expect(waits.length, greaterThan(12));
        expect(destination.errors, hasLength(destination.attempts.length));

        destination.isBroken = false;
        clock.elapse(const Duration(seconds: 30));
        expect(destination.written, ['0']);
        expect(clock.pendingTimers, isEmpty);
      });
    });

    test('$kind writes on its own again after a flush that failed', () {
      fakeAsync((clock) {
        final destination = _Destination(kind, clock)..isBroken = true;
        final logger = MZLogger(output: destination.output)..info('0');
        Object? error;
        destination.output.flush().catchError((Object e) => error = e).ignore();
        clock.elapse(Duration.zero);
        expect(error, isStateError);
        expect(destination.errors, isEmpty, reason: 'the caller was told');

        destination.isBroken = false;
        logger.info('1');
        clock.elapse(const Duration(seconds: 1));
        expect(destination.written, ['0', '1']);
      });
    });

    test('$kind waits for a flush without a retry delay', () {
      fakeAsync((clock) {
        final destination = _Destination(kind, clock, retryDelay: null)
          ..isBroken = true;
        final logger = MZLogger(output: destination.output)..info('0');
        clock.elapse(Duration.zero);
        destination.isBroken = false;
        logger.info('1');
        clock.elapse(const Duration(hours: 1));
        expect(destination.attempts, hasLength(1));
        destination.output.flush().ignore();
        clock.elapse(Duration.zero);
        expect(destination.written, ['0', '1']);
      });
    });

    test('$kind loses nothing that it took, in random trouble', () {
      for (final seed in fuzzSeeds(300)) {
        fakeAsync((clock) {
          final random = Random(seed);
          final destination = _Destination(
            kind,
            clock,
            flushInterval: Duration(milliseconds: random.nextInt(2) * 50),
          );
          final logger = MZLogger(output: destination.output);
          var count = 0;
          for (var step = 0; step < 60; step++) {
            switch (random.nextInt(6)) {
              case 0:
                destination.isBroken = !destination.isBroken;
              case 1:
                destination.output.flush().ignore();
              case 2:
                clock.elapse(Duration(milliseconds: random.nextInt(500)));
              default:
                logger.info('${count++}');
            }
            clock.elapse(Duration.zero);
          }
          destination.isBroken = false;
          clock.elapse(const Duration(seconds: 31));
          expect(destination.written, [
            for (var i = 0; i < count; i++) '$i',
          ], reason: 'seed $seed');
          expect(clock.pendingTimers, isEmpty, reason: 'seed $seed');
        });
      }
    });
  }

  test('a file output keeps the newest lines while it cannot write', () {
    fakeAsync((clock) {
      final destination = _Destination(_Kind.fileOutput, clock)
        ..isBroken = true;
      final output = destination.output as BufferedFileOutput;
      final logger = MZLogger(output: output);
      for (var i = 0; i < 25000; i++) {
        logger.info('$i');
        if (i % 1000 == 0) clock.elapse(const Duration(seconds: 1));
      }
      expect(output.pendingCount, 10000);
      expect(output.droppedCount, 15000);

      destination.isBroken = false;
      clock.elapse(const Duration(seconds: 30));
      expect(destination.written, [for (var i = 15000; i < 25000; i++) '$i']);
      expect(output.pendingCount, 0);
    });
  });

  test('a file output that works keeps every line of a burst', () {
    fakeAsync((clock) {
      final destination = _Destination(_Kind.fileOutput, clock);
      final logger = MZLogger(output: destination.output);
      for (var i = 0; i < 25000; i++) {
        logger.info('$i');
      }
      clock.elapse(Duration.zero);
      expect(destination.written, hasLength(25000));
    });
  });

  test('a rotating file output goes on when its folder is back', () async {
    final root = Directory.systemTemp.createTempSync('mz_core_failing_');
    addTearDown(() => root.deleteSync(recursive: true));
    // A file where the folder should be.
    final blocker = File('${root.path}/logs')..createSync();
    final file = File('${root.path}/logs/app.log');
    final failed = Completer<void>();
    final output = RotatingFileOutput(
      file.path,
      onError: (_, _) => failed.isCompleted ? null : failed.complete(),
    );
    final logger = MZLogger(output: output)..info('before');
    await failed.future;
    blocker.deleteSync();
    logger.fatal('after');
    while (output.pendingCount > 0) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    expect(
      file.readAsStringSync(),
      stringContainsInOrder(['before', 'after']),
    );
    await output.dispose();
  });
}

enum _Kind { queuedOutput, fileOutput }

/// Fails while it [isBroken], before it takes anything of a batch.
final class _Destination implements IOSink {
  _Destination(
    _Kind kind,
    this._clock, {
    Duration flushInterval = Duration.zero,
    Duration? retryDelay = const Duration(milliseconds: 20),
  }) {
    void onError(Object error, StackTrace? _) => errors.add(error);
    output = switch (kind) {
      _Kind.queuedOutput => QueuedLogOutput(
        writeBatch: (entries) =>
            _write([for (final entry in entries) entry.message!]),
        flushInterval: flushInterval,
        retryDelay: retryDelay,
        onError: onError,
      ),
      _Kind.fileOutput => BufferedFileOutput(
        this,
        flushInterval: flushInterval,
        retryDelay: retryDelay,
        onError: onError,
      ),
    };
  }

  late final LogOutput output;
  bool isBroken = false;
  final attempts = <Duration>[];
  final errors = <Object>[];
  final written = <String>[];
  final _lines = <String>[];
  final FakeAsync _clock;

  void _write(List<String> messages) {
    attempts.add(_clock.elapsed);
    if (isBroken) throw StateError('broken');
    written.addAll(messages);
  }

  @override
  void writeln([Object? line = '']) =>
      _lines.add(RegExp(r'\[Info\] (\w+)').firstMatch('$line')![1]!);

  @override
  Future<void> flush() async {
    final lines = [..._lines];
    _lines.clear();
    _write(lines);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
