@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:mz_core/logging_io.dart';
import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

LogEntry _entry(String message) => LogEntry(
  name: 'native',
  level: LogLevel.info,
  timestamp: DateTime.utc(2026),
  message: message,
);

class _PlainFormatter extends LogFormatter {
  @override
  String formatEntry(LogEntry entry) => entry.message!;
}

void main() {
  test(
    'buffered flush shares completion and preserves arriving writes',
    () async {
      final sink = _ControlledSink();
      final output = BufferedFileOutput(sink)..writeEntry(_entry('first'));
      final flushing = output.flush();
      expect(identical(flushing, output.flush()), isTrue);
      expect(sink.lines.single, contains('first'));
      output.writeEntry(_entry('second'));
      sink.gates.removeAt(0).complete();
      await Future<void>.value();
      await Future<void>.value();
      expect(sink.lines, hasLength(2));
      sink.gates.removeAt(0).complete();
      await flushing;
      expect(output.pendingCount, 0);
      final closing = output.dispose();
      expect(identical(closing, output.dispose()), isTrue);
      await closing;
      expect(sink.closed, isFalse);
      expect(() => output.writeEntry(_entry('closed')), throwsStateError);
      await sink.close();
    },
  );

  test(
    'buffered disposal waits for an active flush and stops admission',
    () async {
      final sink = _ControlledSink();
      final output = BufferedFileOutput(sink)..writeEntry(_entry('record'));
      final closing = output.dispose();
      var completed = false;
      unawaited(closing.then((_) => completed = true));
      expect(completed, isFalse);
      expect(() => output.writeEntry(_entry('late')), throwsStateError);
      sink.gates.removeAt(0).complete();
      await closing;
      expect(completed, isTrue);
      expect(output.pendingCount, 0);
    },
  );

  test(
    'failed buffered flush retains uncertain writes for explicit retry',
    () async {
      final sink = _ControlledSink();
      final output = BufferedFileOutput(sink)..writeEntry(_entry('record'));
      final failed = expectLater(output.flush(), throwsStateError);
      sink.gates.removeAt(0).completeError(StateError('flush'));
      await failed;
      expect(output.pendingCount, 1);
      final retry = output.flush();
      sink.gates.removeAt(0).complete();
      await retry;
      expect(output.pendingCount, 0);
      expect(sink.lines, hasLength(2));
      await output.dispose();
    },
  );

  test(
    'optional capacity includes active records and rejects overflow',
    () async {
      final sink = _ControlledSink();
      final output = BufferedFileOutput(sink, maxPendingEntries: 1)
        ..writeEntry(_entry('accepted'));
      expect(output.pendingCount, 1);
      expect(
        () => output.writeEntry(_entry('overflow')),
        throwsA(isA<LogQueueOverflow>()),
      );
      sink.gates.removeAt(0).complete();
      await output.dispose();
    },
  );

  test('low flush thresholds coalesce arrivals into one next batch', () async {
    final sink = _ControlledSink();
    final output = BufferedFileOutput(sink, bufferSize: 1)
      ..writeEntry(_entry('first'));
    for (var i = 0; i < 50; i++) {
      output.writeEntry(_entry('arrival $i'));
    }
    final flushing = output.flush();
    sink.gates.removeAt(0).complete();
    await Future<void>.value();
    await Future<void>.value();
    expect(sink.lines, hasLength(51));
    expect(sink.gates, hasLength(1));
    sink.gates.removeAt(0).complete();
    await flushing;
    expect(sink.gates, isEmpty);
    await output.dispose();
  });

  test(
    'after a background failure new records wait with the failed ones',
    () async {
      final sink = _ControlledSink();
      final error = StateError('automatic flush');
      final reported = Completer<Object>();
      final output = BufferedFileOutput(
        sink,
        bufferSize: 1,
        onError: (failure, _) => reported.complete(failure),
      )..writeEntry(_entry('first'));
      sink.gates.removeAt(0).completeError(error);
      expect(await reported.future, same(error));
      output.writeEntry(_entry('second'));
      expect(sink.gates, isEmpty);
      expect(output.pendingCount, 2);
      final closing = output.dispose();
      sink.gates.removeAt(0).complete();
      await closing;
      expect(output.pendingCount, 0);
    },
  );

  test('invalid buffer, interval and file limits are rejected', () {
    final sink = _ControlledSink();
    expect(() => BufferedFileOutput(sink, bufferSize: 0), throwsArgumentError);
    expect(
      () =>
          BufferedFileOutput(sink, flushInterval: const Duration(seconds: -1)),
      throwsArgumentError,
    );
    expect(
      () => RotatingFileOutput(
        'unused',
        flushInterval: const Duration(seconds: -1),
      ),
      throwsArgumentError,
    );
    expect(
      () => BufferedFileOutput(sink, maxPendingEntries: 0),
      throwsArgumentError,
    );
    expect(
      () => RotatingFileOutput('unused', maxSizeBytes: 0),
      throwsArgumentError,
    );
    expect(
      () => RotatingFileOutput('unused', maxFiles: 0),
      throwsArgumentError,
    );
    expect(
      () => RotatingFileOutput('unused', bufferSize: 0),
      throwsArgumentError,
    );
  });

  group('native rotation', () {
    late Directory directory;
    late String path;
    setUp(() async {
      directory = await Directory.systemTemp.createTemp('mz_native_log_');
      path = '${directory.path}/events.log';
    });
    tearDown(() => directory.delete(recursive: true));

    test('rotation counts UTF8 and newline bytes', () async {
      final output =
          RotatingFileOutput(
              path,
              formatter: _PlainFormatter(),
              maxSizeBytes: 6,
              maxFiles: 4,
            )
            ..writeEntry(_entry('éé'))
            ..writeEntry(_entry('a'));
      await output.dispose();
      expect(await File(path).readAsBytes(), utf8.encode('éé\n'));
      expect(await File('$path.1').readAsString(), 'a\n');
    });

    test('oversized records do not create empty leading files', () async {
      final output = RotatingFileOutput(
        path,
        formatter: _PlainFormatter(),
        maxSizeBytes: 3,
      )..writeEntry(_entry('oversized'));
      await output.dispose();
      expect(await File(path).readAsString(), 'oversized\n');
      expect(directory.listSync(), hasLength(1));
    });

    test('file retention includes the base and honors maxFiles one', () async {
      final output = RotatingFileOutput(
        path,
        formatter: _PlainFormatter(),
        maxSizeBytes: 2,
        maxFiles: 1,
      );
      for (var i = 0; i < 20; i++) {
        output.writeEntry(_entry('$i'));
      }
      await output.dispose();
      final files = directory.listSync().whereType<File>().toList();
      expect(files, hasLength(1));
      expect(await files.single.readAsString(), '19\n');
    });

    test('restart resumes newest file and its actual byte length', () async {
      await File(path).writeAsString('a\n');
      await File('$path.3').writeAsString('éé\n');
      final unrelated = File('$path.backup')..writeAsStringSync('keep');
      final zeroSuffix = File('$path.0')..writeAsStringSync('unmanaged zero');
      final paddedSuffix = File('$path.03')
        ..writeAsStringSync('unmanaged padded');
      final output = RotatingFileOutput(
        path,
        formatter: _PlainFormatter(),
        maxSizeBytes: 6,
        maxFiles: 2,
      )..writeEntry(_entry('b'));
      await output.dispose();
      expect(await File('$path.4').readAsString(), 'b\n');
      expect(await File('$path.3').readAsString(), 'éé\n');
      expect(File(path).existsSync(), isFalse);
      expect(await unrelated.readAsString(), 'keep');
      expect(await zeroSuffix.readAsString(), 'unmanaged zero');
      expect(await paddedSuffix.readAsString(), 'unmanaged padded');
    });

    test('disposal is shared and rejects future writes', () async {
      final output = RotatingFileOutput(path)..writeEntry(_entry('record'));
      final first = output.dispose();
      expect(identical(first, output.dispose()), isTrue);
      expect(() => output.writeEntry(_entry('late')), throwsStateError);
      await first;
      expect(output.pendingCount, 0);
      expect(identical(first, output.dispose()), isTrue);
    });

    test('explicit flush reopens failed sink after path repair', () async {
      final blocker = File('${directory.path}/repair')..createSync();
      final path = '${directory.path}/repair/records.log';
      final output = RotatingFileOutput(path, formatter: _PlainFormatter())
        ..writeEntry(_entry('retained'));
      await expectLater(output.flush(), throwsA(isA<FileSystemException>()));
      expect(output.pendingCount, 1);
      await blocker.delete();
      await output.flush();
      expect(output.pendingCount, 0);
      expect(await File(path).readAsString(), 'retained\n');
      output.writeEntry(_entry('later'));
      await output.dispose();
      expect(await File(path).readAsString(), 'retained\nlater\n');
    });

    test(
      'an explicit flush after a background failure writes at once',
      () async {
        final blocker = File('${directory.path}/automatic')..createSync();
        final path = '${directory.path}/automatic/records.log';
        final reported = Completer<Object>();
        var failures = 0;
        final output = RotatingFileOutput(
          path,
          bufferSize: 1,
          formatter: _PlainFormatter(),
          onError: (error, _) {
            failures++;
            reported.complete(error);
          },
        )..writeEntry(_entry('first'));
        expect(await reported.future, isA<FileSystemException>());
        await blocker.delete();
        output.writeEntry(_entry('second'));
        await Future<void>.delayed(Duration.zero);
        expect(failures, 1);
        expect(output.pendingCount, 2);
        await output.flush();
        expect(output.pendingCount, 0);
        expect(await File(path).readAsString(), 'first\nsecond\n');
        await output.dispose();
      },
    );

    test(
      'file open failure propagates and can retry after path repair',
      () async {
        final blocker = File('${directory.path}/missing')..createSync();
        final missingPath = '${directory.path}/missing/events.log';
        final output = RotatingFileOutput(missingPath)
          ..writeEntry(_entry('retained'));
        await expectLater(
          output.dispose(),
          throwsA(
            anyOf(
              isA<FileSystemException>(),
              isA<DisposalException>().having(
                (failure) => failure.failures.any(
                  (item) => item.error is FileSystemException,
                ),
                'underlying filesystem failure',
                isTrue,
              ),
            ),
          ),
        );
        expect(output.pendingCount, 1);
        await blocker.delete();
        await output.dispose();
        expect(await File(missingPath).readAsString(), contains('retained'));
        expect(output.pendingCount, 0);
      },
    );
  });
}

class _ControlledSink implements IOSink {
  final lines = <String>[];
  final gates = <Completer<void>>[];
  bool closed = false;

  @override
  void writeln([Object? value = '']) => lines.add('$value');

  @override
  Future<void> flush() {
    final gate = Completer<void>();
    gates.add(gate);
    return gate.future;
  }

  @override
  Future<void> close() async => closed = true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
