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
    test('a default $kind writes at once and leaves no timer', () {
      fakeAsync((clock) {
        final destination = _Destination(kind, flushInterval: Duration.zero);
        final logger = MZLogger(output: destination.output)
          ..info('one')
          ..info('two');
        clock.flushMicrotasks();
        expect(destination.batches, [
          ['one', 'two'],
        ]);
        logger
          ..info('three')
          ..info('four');
        clock.flushMicrotasks();
        expect(destination.batches, hasLength(1), reason: 'still busy');
        destination.finishBatch();
        clock.elapse(Duration.zero);
        expect(destination.batches.last, ['three', 'four']);
        destination.finishBatch();
        clock.flushMicrotasks();
        expect(clock.pendingTimers, isEmpty);
      });
    });

    test('$kind writes in order and on time, with a timer only while '
        'something waits for it', () {
      final failed = <String>[];
      for (final seed in fuzzSeeds(300)) {
        fakeAsync((clock) {
          final failure = _walk(kind, Random(seed), clock);
          if (failure != null) failed.add('seed $seed: $failure');
        });
      }
      expect(failed, isEmpty);
    });
  }

  test('a default RotatingFileOutput writes at once without a timer', () async {
    final directory = Directory.systemTemp.createTempSync('mz_core_flush_');
    addTearDown(() => directory.deleteSync(recursive: true));
    final file = File('${directory.path}/app.log');
    var timers = 0;
    final output = runZoned(
      () {
        final output = RotatingFileOutput(file.path);
        MZLogger(output: output).info('hello');
        return output;
      },
      zoneSpecification: ZoneSpecification(
        createTimer: (self, parent, zone, duration, callback) {
          timers++;
          return parent.createTimer(zone, duration, callback);
        },
        createPeriodicTimer: (self, parent, zone, duration, callback) {
          timers++;
          return parent.createPeriodicTimer(zone, duration, callback);
        },
      ),
    );
    while (output.pendingCount > 0) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    expect(file.readAsStringSync(), contains('hello'));
    expect(timers, 0);
    await output.dispose();
  });
}

/// Writes at random moments to a destination of random speed, and returns what
/// is wrong first.
String? _walk(_Kind kind, Random random, FakeAsync clock) {
  final intervals = [
    Duration.zero,
    const Duration(milliseconds: 10),
    if (kind == _Kind.queuedOutput) null,
  ];
  final interval = intervals[random.nextInt(intervals.length)];
  final destination = _Destination(kind, flushInterval: interval);
  final logger = MZLogger(output: destination.output);
  final arrivals = <Duration>[];
  for (var step = 0; step < 80; step++) {
    switch (random.nextInt(6)) {
      case 0 || 1 || 2:
        arrivals.add(clock.elapsed);
        logger.info('${arrivals.length - 1}');
      case 3 || 4 when destination.isBusy:
        destination.finishBatch();
      default:
        clock.elapse(Duration(milliseconds: random.nextInt(8)));
    }
    clock.elapse(Duration.zero);
    final begun = destination.batches.expand((batch) => batch).toList();
    if (begun.join() != [for (var i = 0; i < begun.length; i++) i].join()) {
      return 'step $step: wrote $begun';
    }
    final waiting = arrivals.length - begun.length;
    if (clock.pendingTimers.isNotEmpty &&
        (waiting == 0 || interval == null || interval == Duration.zero)) {
      return 'step $step: a timer for $waiting waiting, interval $interval';
    }
    if (destination.isBusy || waiting == 0) continue;
    final age = clock.elapsed - arrivals[begun.length];
    if (interval == null ? waiting >= _batchSize : age >= interval) {
      return 'step $step: $waiting wait since $age, interval $interval';
    }
  }
  return null;
}

const _batchSize = 3;

enum _Kind { queuedOutput, fileOutput }

final class _Destination implements IOSink {
  _Destination(_Kind kind, {required Duration? flushInterval}) {
    // An interval of zero is what an output has unless it is given another.
    output = switch (kind) {
      _Kind.queuedOutput when flushInterval == Duration.zero => QueuedLogOutput(
        writeBatch: _writeBatch,
        batchSize: _batchSize,
      ),
      _Kind.queuedOutput => QueuedLogOutput(
        writeBatch: _writeBatch,
        batchSize: _batchSize,
        flushInterval: flushInterval,
      ),
      _Kind.fileOutput when flushInterval == Duration.zero =>
        BufferedFileOutput(this, bufferSize: _batchSize),
      _Kind.fileOutput => BufferedFileOutput(
        this,
        bufferSize: _batchSize,
        flushInterval: flushInterval!,
      ),
    };
  }

  late final LogOutput output;
  final batches = <List<String>>[];
  final _lines = <String>[];
  Completer<void>? _batch;

  bool get isBusy => _batch != null;

  void finishBatch() {
    final batch = _batch;
    _batch = null;
    batch!.complete();
  }

  Future<void> _writeBatch(List<LogEntry> entries) {
    batches.add([for (final entry in entries) entry.message!]);
    return (_batch = Completer<void>()).future;
  }

  @override
  void writeln([Object? line = '']) =>
      _lines.add(RegExp(r'\[Info\] (\w+)').firstMatch('$line')![1]!);

  @override
  Future<void> flush() {
    batches.add([..._lines]);
    _lines.clear();
    return (_batch = Completer<void>()).future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
