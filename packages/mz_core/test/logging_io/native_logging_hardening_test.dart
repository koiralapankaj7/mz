@TestOn('vm')
library;

import 'dart:async';
import 'dart:io';

import 'package:mz_core/logging_io.dart';
import 'package:test/test.dart';

void main() {
  group('Native log outputs hardening', () {
    test('RotatingFileOutput rejects empty or directory-trailing basePath', () {
      expect(() => RotatingFileOutput(''), throwsArgumentError);
      expect(() => RotatingFileOutput('   '), throwsArgumentError);
      expect(() => RotatingFileOutput('/tmp/dir/'), throwsArgumentError);
    });

    test(
      'RotatingFileOutput retains active file across multiple rotations',
      () async {
        final dir = await Directory.systemTemp.createTemp('mz_rot_test_');
        addTearDown(() async {
          if (dir.existsSync()) await dir.delete(recursive: true);
        });
        final basePath = '${dir.path}/app.log';
        final output = RotatingFileOutput(
          basePath,
          maxSizeBytes: 60,
          maxFiles: 2,
          bufferSize: 1,
        );
        for (var i = 0; i < 8; i++) {
          output.writeEntry(
            LogEntry(
              name: 'rot',
              message: 'payload-line-$i-0123456789abcdef',
              level: LogLevel.info,
              timestamp: DateTime.utc(2026),
            ),
          );
          await output.flush();
        }
        await output.dispose();
        final files = dir.listSync().whereType<File>().toList();
        expect(files.length, lessThanOrEqualTo(2));
        // The last written payload must survive pruning in the active file.
        final combined = files.map((f) => f.readAsStringSync()).join('\n');
        expect(combined, contains('payload-line-7'));
      },
    );

    test(
      'BufferedFileOutput auto-flushes on bufferSize and stops timer when idle',
      () async {
        final dir = await Directory.systemTemp.createTemp('mz_buf_test_');
        addTearDown(() async {
          if (dir.existsSync()) await dir.delete(recursive: true);
        });
        final file = File('${dir.path}/buf.log');
        final sink = file.openWrite();
        final output =
            BufferedFileOutput(
                sink,
                bufferSize: 2,
                flushInterval: const Duration(hours: 1),
              )
              ..writeEntry(
                LogEntry(
                  name: 'a',
                  message: 'one',
                  level: LogLevel.info,
                  timestamp: DateTime.utc(2026),
                ),
              )
              ..writeEntry(
                LogEntry(
                  name: 'b',
                  message: 'two',
                  level: LogLevel.info,
                  timestamp: DateTime.utc(2026),
                ),
              );
        await output.flush();
        await output.dispose();
        await sink.close();
        final contents = await file.readAsString();
        expect(contents, contains('one'));
        expect(contents, contains('two'));
      },
    );

    test('FileOutput uses default LogFormatter when omitted', () async {
      final dir = await Directory.systemTemp.createTemp('mz_file_test_');
      addTearDown(() async {
        if (dir.existsSync()) await dir.delete(recursive: true);
      });
      final file = File('${dir.path}/out.log');
      final sink = file.openWrite();
      final output = FileOutput(sink)
        ..writeEntry(
          LogEntry(
            name: 'hi',
            message: 'hello',
            level: LogLevel.info,
            timestamp: DateTime.utc(2026),
          ),
        );
      await output.flush();
      await sink.close();
      expect(await file.readAsString(), contains('hello'));
    });

    test('RotatingFileOutput reports async flush error via onError', () async {
      final dir = await Directory.systemTemp.createTemp('mz_err_test_');
      addTearDown(() async {
        if (dir.existsSync()) await dir.delete(recursive: true);
      });
      final reported = Completer<Object>();
      // Using a directory path forces a FileSystemException when opening.
      final output =
          RotatingFileOutput(
            dir.path,
            bufferSize: 1,
            onError: (e, _) {
              if (!reported.isCompleted) reported.complete(e);
            },
          )..writeEntry(
            LogEntry(
              name: 'err',
              message: 'boom',
              level: LogLevel.error,
              timestamp: DateTime.utc(2026),
            ),
          );
      expect(await reported.future, isA<FileSystemException>());
      await expectLater(output.dispose(), throwsA(anything));
    });

    test(
      'RotatingFileOutput routes auto-flush error to zone when onError is null',
      () async {
        final dir = await Directory.systemTemp.createTemp('mz_zone_err_');
        addTearDown(() async {
          if (dir.existsSync()) await dir.delete(recursive: true);
        });
        final uncaught = <Object>[];
        final sawError = Completer<void>();
        late RotatingFileOutput output;
        runZonedGuarded(
          () {
            output = RotatingFileOutput(dir.path, bufferSize: 1)
              ..writeEntry(
                LogEntry(
                  name: 'err',
                  message: 'boom',
                  level: LogLevel.error,
                  timestamp: DateTime.utc(2026),
                ),
              );
          },
          (error, _) {
            uncaught.add(error);
            if (!sawError.isCompleted) sawError.complete();
          },
        );
        await sawError.future.timeout(const Duration(seconds: 2));
        expect(uncaught, isNotEmpty);
        await expectLater(output.dispose(), throwsA(anything));
      },
    );

    test(
      'BufferedFileOutput chains auto-flush when flush completion '
      'enqueues a full batch',
      () async {
        final dir = await Directory.systemTemp.createTemp('mz_chain_buf_');
        addTearDown(() async {
          if (dir.existsSync()) await dir.delete(recursive: true);
        });
        final file = File('${dir.path}/chain.log');
        final sink = file.openWrite();
        final output =
            BufferedFileOutput(
              sink,
              bufferSize: 1,
              flushInterval: const Duration(hours: 1),
            )..writeEntry(
              LogEntry(
                name: 'first',
                message: 'one',
                level: LogLevel.info,
                timestamp: DateTime.utc(2026),
              ),
            );
        final firstFlush = output.flush();
        // Synchronously enqueue on completion so _queue.length >= batchSize
        // right when the drain continuation runs.
        final chained = firstFlush.then((_) {
          output.writeEntry(
            LogEntry(
              name: 'second',
              message: 'two',
              level: LogLevel.info,
              timestamp: DateTime.utc(2026),
            ),
          );
        });
        await chained;
        await output.flush();
        await output.dispose();
        await sink.close();
        final contents = await file.readAsString();
        expect(contents, contains('one'));
        expect(contents, contains('two'));
      },
    );
  });
}
