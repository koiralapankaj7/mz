@TestOn('vm')
library;

import 'dart:async';
import 'dart:io';

import 'package:mz_core/logging_io.dart';
import 'package:test/test.dart';

void main() {
  group('Native logging IO adversarial', () {
    test(
      'L6a: RotatingFileOutput rejects dot-segment paths like "." or "dir/."',
      () {
        expect(() => RotatingFileOutput('.'), throwsArgumentError);
        expect(() => RotatingFileOutput('..'), throwsArgumentError);
        expect(() => RotatingFileOutput('/tmp/dir/.'), throwsArgumentError);
        expect(() => RotatingFileOutput('/tmp/dir/..'), throwsArgumentError);
      },
    );

    test(
      'L6b: RotatingFileOutput does not inflate _files with a failed-to-open '
      'file and prematurely prune valid rotated files',
      () async {
        final dir = await Directory.systemTemp.createTemp('mz_rot_adv_');
        addTearDown(() async {
          if (dir.existsSync()) await dir.delete(recursive: true);
        });
        final blocker = File('${dir.path}/sub')..createSync();
        final subDir = Directory('${dir.path}/sub');
        final basePath = '${subDir.path}/app.log';
        final output = RotatingFileOutput(
          basePath,
          maxSizeBytes: 50,
          maxFiles: 2,
          onError: (_, _) {},
        );
        addTearDown(() async {
          try {
            await output.dispose();
          } on Object {
            // ignore
          }
        });

        // 1. Write while parent path is obstructed by a file -> flush fails.
        output.writeEntry(
          LogEntry(
            name: 'a',
            message: 'first-entry-0123456789abcdef',
            level: LogLevel.info,
            timestamp: DateTime.utc(2026),
          ),
        );
        await expectLater(output.flush(), throwsA(isA<FileSystemException>()));

        // 2. Remove blocker and retry flush -> parent dir & app.log created.
        await blocker.delete();
        await output.flush();

        // 3. Trigger rotation to app.log.1 (both app.log and app.log.1 should
        // be retained since maxFiles == 2).
        output.writeEntry(
          LogEntry(
            name: 'b',
            message: 'second-entry-0123456789abcdef0123456789',
            level: LogLevel.info,
            timestamp: DateTime.utc(2026),
          ),
        );
        await output.flush();
        await output.dispose();

        final files = subDir.listSync().whereType<File>().toList();
        expect(files.length, 2);
      },
    );

    test(
      'L6c: RotatingFileOutput failed rotation does not leave ghost _files '
      'entry that deletes only surviving log file when maxFiles == 1',
      () async {
        final dir = await Directory.systemTemp.createTemp('mz_rot_ghost_');
        addTearDown(() async {
          if (dir.existsSync()) await dir.delete(recursive: true);
        });
        final basePath = '${dir.path}/app.log';
        final output = RotatingFileOutput(
          basePath,
          maxSizeBytes: 50,
          maxFiles: 1,
          onError: (_, _) {},
        );
        addTearDown(() async {
          try {
            await output.dispose();
          } on Object {
            // ignore
          }
        });

        // 1. Write & flush initial file app.log (index 0).
        output.writeEntry(
          LogEntry(
            name: 'a',
            message: 'first-entry-0123456789abcdef',
            level: LogLevel.info,
            timestamp: DateTime.utc(2026),
          ),
        );
        await output.flush();
        expect(File(basePath).existsSync(), isTrue);

        // 2. Block app.log.1 with a directory so rotation open/flush fails!
        final blocker = Directory('$basePath.1')..createSync();
        output.writeEntry(
          LogEntry(
            name: 'b',
            message: 'second-entry-0123456789abcdef0123456789',
            level: LogLevel.info,
            timestamp: DateTime.utc(2026),
          ),
        );
        await expectLater(output.flush(), throwsA(isA<FileSystemException>()));
        // Original app.log MUST still exist since rotation failed!
        expect(File(basePath).existsSync(), isTrue);

        // 3. Remove blocker and retry flush -> rotation succeeds and old file
        // is pruned cleanly.
        await blocker.delete();
        await output.flush();
        await output.dispose();
        expect(File('$basePath.1').existsSync(), isTrue);
        expect(File(basePath).existsSync(), isFalse);
      },
    );

    test(
      'L7: BufferedFileOutput stops periodic flush timer when automatic flush '
      'pauses on failure',
      () async {
        final dir = await Directory.systemTemp.createTemp('mz_buf_timer_');
        addTearDown(() async {
          if (dir.existsSync()) await dir.delete(recursive: true);
        });
        final file = File('${dir.path}/out.log');
        final sink = file.openWrite();
        await sink.close(); // force subsequent flush to fail

        var timerTicks = 0;
        final errors = <Object>[];
        late BufferedFileOutput output;
        Zone.current
            .fork(
              specification: ZoneSpecification(
                createPeriodicTimer: (self, parent, zone, period, f) {
                  return parent.createPeriodicTimer(zone, period, (timer) {
                    timerTicks++;
                    f(timer);
                  });
                },
              ),
            )
            .run(() {
              output =
                  BufferedFileOutput(
                    sink,
                    bufferSize: 1,
                    flushInterval: const Duration(milliseconds: 10),
                    onError: (e, _) => errors.add(e),
                  )..writeEntry(
                    LogEntry(
                      name: 'x',
                      message: 'fail',
                      level: LogLevel.error,
                      timestamp: DateTime.utc(2026),
                    ),
                  );
            });

        await Future<void>.delayed(const Duration(milliseconds: 80));
        expect(errors, isNotEmpty);
        final ticksAfterFailure = timerTicks;
        await Future<void>.delayed(const Duration(milliseconds: 80));
        // Timer must have been stopped after automatic flush failed instead of
        // ticking forever!
        expect(timerTicks, ticksAfterFailure);

        await expectLater(output.dispose(), throwsA(anything));
      },
    );
  });
}
