import 'dart:async';
import 'dart:convert';

import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

class _CaptureOutput extends LogOutput {
  final entries = <LogEntry>[];
  final groups = <(LogGroup, List<LogEntry>)>[];
  void Function()? onGroup;

  @override
  void writeEntry(LogEntry entry) => entries.add(entry);

  @override
  void writeGroup(LogGroup group, List<LogEntry> entries) {
    groups.add((group, List<LogEntry>.of(entries)));
    onGroup?.call();
  }

  @override
  Future<void> flush() async {}
}

class _ThrowingGroupOutput extends LogOutput {
  _ThrowingGroupOutput(this.error);
  final Error error;

  @override
  void writeEntry(LogEntry entry) {}

  @override
  void writeGroup(LogGroup group, List<LogEntry> entries) => throw error;

  @override
  Future<void> flush() async {}
}

class _DefaultSchedulerAsyncLogger extends MZLogger with AsyncLogProcessing {
  _DefaultSchedulerAsyncLogger({super.output});

  @override
  int? get maxPendingTasks => null;

  @override
  int get batchSize => 16;
}

void main() {
  group('JsonOutput compact ASCII fast path and fallbacks', () {
    test(
      'encodes pure-ASCII entries with all primitive metadata types and '
      'escapes',
      () {
        final writes = <String>[];
        final output = JsonOutput(prettyPrint: false, writer: writes.add);

        final entries = <LogEntry>[
          LogEntry(
            name: 'ascii-basic',
            level: LogLevel.info,
            timestamp: DateTime.utc(2026, 6, 15, 10, 20, 30, 456, 789),
            id: 'evt-1',
            message: 'plain "quoted" \\slash\\ \b\f\n\r\t \x00\x01\x0B\x1F end',
            duration: const Duration(microseconds: 1234),
            metadata: const {
              'zero': 0,
              'pos': 42,
              'neg': -98765,
              'flagTrue': true,
              'flagFalse': false,
              'ratio': 3.5,
              'nil': null,
              'text': 'hello\nworld',
            },
          ),
          // Exact millisecond duration (rem == 0) and sub-ms variants.
          LogEntry(
            name: 'dur-exact',
            level: LogLevel.debug,
            timestamp: DateTime.utc(2026),
            duration: const Duration(milliseconds: 5),
          ),
          LogEntry(
            name: 'dur-tenth',
            level: LogLevel.debug,
            timestamp: DateTime.utc(2026, 2, 28, 23, 59, 59, 999),
            duration: const Duration(microseconds: 1200),
          ),
          LogEntry(
            name: 'dur-hundredth',
            level: LogLevel.debug,
            timestamp: DateTime.utc(2024, 2, 29, 12, 34, 56, 789),
            duration: const Duration(microseconds: 1230),
          ),
          // Local DateTime timestamp.
          LogEntry(
            name: 'local-ts',
            level: LogLevel.warning,
            timestamp: DateTime(2026, 7, 4, 8, 9, 10, 11, 22),
            message: 'local time',
          ),
          // Empty metadata, no optional fields.
          LogEntry(
            name: 'minimal',
            level: LogLevel.trace,
            timestamp: DateTime.utc(1970),
          ),
        ];

        for (final entry in entries) {
          writes.clear();
          output.writeEntry(entry);
          expect(writes, hasLength(1));
          expect(writes.single, jsonEncode(entry.toJson()));
          expect(jsonDecode(writes.single), entry.toJson());
        }
      },
    );

    test(
      'Hinnant UTC calendar matches DateTime.toIso8601String across edge dates',
      () {
        final writes = <String>[];
        final output = JsonOutput(prettyPrint: false, writer: writes.add);

        final dates = <DateTime>[
          DateTime.utc(1970),
          DateTime.utc(1999, 12, 31, 23, 59, 59, 999),
          DateTime.utc(2000, 2, 29, 12, 0, 0, 1), // leap century
          DateTime.utc(2000, 3),
          DateTime.utc(2024, 2, 29, 23, 59, 59, 999), // leap year
          DateTime.utc(2025),
          DateTime.utc(2100, 2, 28, 23, 59, 59, 999), // non-leap century
          DateTime.utc(2100, 3),
          DateTime.utc(2400, 2, 29, 6, 7, 8, 9), // leap century
          DateTime.utc(9999, 12, 31, 23, 59, 59, 999),
          // Fallback dates outside Hinnant fast-path bounds:
          DateTime.utc(1969, 12, 31, 23, 59, 59, 999), // pre-1970
          DateTime.utc(10000), // post-9999
          DateTime.utc(-5, 6, 15), // negative year
          DateTime(10000), // local post-9999
        ];

        for (final ts in dates) {
          final entry = LogEntry(
            name: 'cal',
            level: LogLevel.info,
            timestamp: ts,
          );
          writes.clear();
          output.writeEntry(entry);
          expect(
            writes.single,
            jsonEncode(entry.toJson()),
            reason: 'date: $ts',
          );
        }
      },
    );

    test(
      'grows internal ASCII buffer for large payloads and dense escapes',
      () {
        final writes = <String>[];
        final output = JsonOutput(prettyPrint: false, writer: writes.add);

        // Exceeds initial 1024-byte buffer with plain text, then with control
        // escapes that expand 1 byte -> 6 bytes (\u0001).
        final largePlain = 'a' * 2500;
        final denseEscapes = List.filled(400, '\x01').join();
        final exactBoundary = '${'x' * 980}"${'y' * 60}';
        for (final msg in [largePlain, denseEscapes, exactBoundary]) {
          final entry = LogEntry(
            name: 'big',
            level: LogLevel.info,
            timestamp: DateTime.utc(2026, 3, 15),
            message: msg,
          );
          writes.clear();
          output.writeEntry(entry);
          expect(writes.single, jsonEncode(entry.toJson()));
        }
      },
    );

    test(
      'falls back cleanly for non-ASCII, negative duration, and big negative '
      'ints',
      () {
        final writes = <String>[];
        final output = JsonOutput(prettyPrint: false, writer: writes.add);

        final entries = <LogEntry>[
          // Non-ASCII in message + all escape characters + id + duration
          // exercises _writeCompactEntry's StringBuffer path thoroughly.
          LogEntry(
            name: 'unicode-msg',
            level: LogLevel.info,
            timestamp: DateTime.utc(2026, 5, 1, 1, 2, 3, 4, 5),
            id: 'id-42',
            message: 'café 🚀 "q" \\b\b\f\n\r\t\x00\x1F',
            duration: const Duration(microseconds: 2500),
            metadata: const {
              'k': 'v',
              'flag': false,
              'num': 7,
              'dbl': 1.25,
              'nil': null,
            },
          ),
          // Non-ASCII in metadata key
          LogEntry(
            name: 'unicode-key',
            level: LogLevel.info,
            timestamp: DateTime.utc(2026, 5),
            metadata: const {'clé': 'val'},
          ),
          // Non-ASCII in metadata value
          LogEntry(
            name: 'unicode-val',
            level: LogLevel.info,
            timestamp: DateTime.utc(2026, 5),
            metadata: const {'k': '日本語'},
          ),
          // Non-ASCII in entry name
          LogEntry(
            name: 'naïve',
            level: LogLevel.info,
            timestamp: DateTime.utc(2026, 5),
          ),
          // Non-ASCII in eventId
          LogEntry(
            name: 'unicode-id',
            level: LogLevel.info,
            timestamp: DateTime.utc(2026, 5),
            id: 'evt-é',
          ),
          // Negative duration forces duration fallback
          LogEntry(
            name: 'neg-dur',
            level: LogLevel.info,
            timestamp: DateTime.utc(2026, 5),
            duration: const Duration(microseconds: -500),
          ),
          // Int below -9007199254740991 forces _writeInt fallback
          LogEntry(
            name: 'huge-neg-int',
            level: LogLevel.info,
            timestamp: DateTime.utc(2026, 5),
            metadata: const {'n': -9007199254740991 - 1024},
          ),
        ];

        for (final entry in entries) {
          writes.clear();
          output.writeEntry(entry);
          expect(writes.single, jsonEncode(entry.toJson()), reason: entry.name);
        }
      },
    );

    test('rejects non-finite doubles in both ASCII and StringBuffer paths', () {
      final writes = <String>[];
      final output = JsonOutput(prettyPrint: false, writer: writes.add);

      final asciiBad = LogEntry(
        name: 'bad-double',
        level: LogLevel.info,
        timestamp: DateTime.utc(2026),
        metadata: const {'v': double.nan},
      );
      expect(
        () => output.writeEntry(asciiBad),
        throwsA(isA<JsonUnsupportedObjectError>()),
      );

      // Force fallback to _writeCompactEntry via non-ASCII key before double.
      final fallbackBad = LogEntry(
        name: 'bad-double-fallback',
        level: LogLevel.info,
        timestamp: DateTime.utc(2026),
        metadata: const {'café': 'ok', 'v': double.infinity},
      );
      expect(
        () => output.writeEntry(fallbackBad),
        throwsA(isA<JsonUnsupportedObjectError>()),
      );
      expect(writes, isEmpty);
    });

    test('handles metadata collisions with canonical keys accurately', () {
      final writes = <String>[];
      final output = JsonOutput(prettyPrint: false, writer: writes.add);

      final cases = <LogEntry>[
        LogEntry(
          name: 'real-name',
          level: LogLevel.info,
          timestamp: DateTime.utc(2026),
          metadata: const {'name': 'spoof', 'extra': 1},
        ),
        LogEntry(
          name: 'real',
          level: LogLevel.error,
          timestamp: DateTime.utc(2026),
          metadata: const {'level': 'trace'},
        ),
        LogEntry(
          name: 'real',
          level: LogLevel.info,
          timestamp: DateTime.utc(2026),
          metadata: const {'timestamp': '1999'},
        ),
        LogEntry(
          name: 'real',
          level: LogLevel.info,
          timestamp: DateTime.utc(2026),
          message: 'real-msg',
          metadata: const {'message': 'spoof'},
        ),
        LogEntry(
          name: 'real',
          level: LogLevel.info,
          timestamp: DateTime.utc(2026),
          id: 'real-id',
          metadata: const {'eventId': 'spoof'},
        ),
        LogEntry(
          name: 'real',
          level: LogLevel.info,
          timestamp: DateTime.utc(2026),
          duration: const Duration(milliseconds: 2),
          metadata: const {'duration': 999},
        ),
        // Non-colliding metadata when optional canonical fields are absent.
        LogEntry(
          name: 'real',
          level: LogLevel.info,
          timestamp: DateTime.utc(2026),
          metadata: const {
            'message': 'kept',
            'eventId': 'kept',
            'duration': 42,
          },
        ),
      ];

      for (final entry in cases) {
        writes.clear();
        output.writeEntry(entry);
        expect(writes.single, jsonEncode(entry.toJson()));
        expect(jsonDecode(writes.single), entry.toJson());
      }
    });

    test('encodes compact multi-entry groups on ASCII and fallback paths', () {
      final writes = <String>[];
      final output = JsonOutput(prettyPrint: false, writer: writes.add);

      const asciiGroup = LogGroup(
        id: 'g-1',
        title: 'Batch',
        description: 'Pure ASCII',
      );
      final e1 = LogEntry(
        name: 'Start',
        level: LogLevel.info,
        timestamp: DateTime.utc(2026, 4),
        message: 'first',
      );
      final e2 = LogEntry(
        name: 'Done',
        level: LogLevel.info,
        timestamp: DateTime.utc(2026, 4, 1, 0, 0, 1),
        duration: const Duration(milliseconds: 10),
        metadata: const {'count': 2},
      );
      output.writeGroup(asciiGroup, [e1, e2]);
      expect(
        writes.single,
        jsonEncode({
          'id': asciiGroup.id,
          'title': asciiGroup.title,
          'description': asciiGroup.description,
          'entries': [e1.toJson(), e2.toJson()],
        }),
      );

      // Non-ASCII in group id / title / description / entry exercises
      // fallbacks.
      for (final g in const [
        LogGroup(id: 'g-é', title: 'T', description: 'D'),
        LogGroup(id: 'g', title: 'T-é', description: 'D'),
        LogGroup(id: 'g', title: 'T', description: 'D-é'),
      ]) {
        writes.clear();
        output.writeGroup(g, [e1]);
        expect(
          writes.single,
          jsonEncode({
            'id': g.id,
            'title': g.title,
            'description': g.description,
            'entries': [e1.toJson()],
          }),
        );
      }

      // Collision inside group entry falls back to full toJson().
      writes.clear();
      final colliding = LogEntry(
        name: 'c',
        level: LogLevel.info,
        timestamp: DateTime.utc(2026),
        metadata: const {'name': 'spoof'},
      );
      output.writeGroup(asciiGroup, [e1, colliding]);
      expect(
        writes.single,
        jsonEncode({
          'id': asciiGroup.id,
          'title': asciiGroup.title,
          'description': asciiGroup.description,
          'entries': [e1.toJson(), colliding.toJson()],
        }),
      );
    });

    test(
      're-entrant writeEntry falls back without corrupting scratch buffer',
      () {
        final writes = <String>[];
        late final JsonOutput output;
        var nestedDone = false;
        output = JsonOutput(
          prettyPrint: false,
          writer: (line) {
            writes.add(line);
            if (!nestedDone) {
              nestedDone = true;
              output.writeEntry(
                LogEntry(
                  name: 'inner',
                  level: LogLevel.debug,
                  timestamp: DateTime.utc(2026),
                ),
              );
            }
          },
        );
        output.writeEntry(
          LogEntry(
            name: 'outer',
            level: LogLevel.info,
            timestamp: DateTime.utc(2026),
          ),
        );
        expect(writes, hasLength(2));
        expect((jsonDecode(writes[0]) as Map)['name'], 'outer');
        expect((jsonDecode(writes[1]) as Map)['name'], 'inner');
      },
    );

    test('ConsoleOutput.flush and JsonOutput.flush complete cleanly', () async {
      await ConsoleOutput().flush();
      await const JsonOutput().flush();
    });

    test(
      'compact and pretty JsonOutput match jsonEncode for JS-int edge numbers, '
      '-0.0, non-finite doubles, and padded buffer growth',
      () {
        final ts = DateTime.utc(2026, 4, 1, 12, 30, 45);
        final edgeNumbers = <num>[
          0,
          -0.0,
          1e21,
          1.2345678901234568e21,
          1e100,
          1e308,
          -1e100,
          -1e308,
        ];
        for (final numVal in edgeNumbers) {
          for (final pad in <String?>[null, 'p' * 960, 'p' * 2048]) {
            final meta = <String, dynamic>{'pad': ?pad, 'v': numVal};
            final entry = LogEntry(
              name: 'NumEdge',
              level: LogLevel.info,
              timestamp: ts,
              metadata: meta,
            );
            final expectedJson = jsonEncode(entry.toJson());

            final compactOut = <String>[];
            JsonOutput(
              prettyPrint: false,
              writer: compactOut.add,
            ).writeEntry(entry);
            expect(
              compactOut.single,
              expectedJson,
              reason: 'compact mismatch for $numVal (pad=${pad?.length})',
            );
            final decodedCompact = jsonDecode(compactOut.single) as Map;
            expect(decodedCompact['v'], numVal);

            // Also verify StringBuffer fallback path via non-ASCII string.
            final unicodeEntry = LogEntry(
              name: 'NumEdge',
              level: LogLevel.info,
              timestamp: ts,
              message: 'ü',
              metadata: meta,
            );
            final expectedUnicode = jsonEncode(unicodeEntry.toJson());
            final fallbackOut = <String>[];
            JsonOutput(
              prettyPrint: false,
              writer: fallbackOut.add,
            ).writeEntry(unicodeEntry);
            expect(
              fallbackOut.single,
              expectedUnicode,
              reason: 'fallback mismatch for $numVal',
            );

            // Pretty output decodes identically and preserves sign/magnitude.
            final prettyOut = <String>[];
            JsonOutput(
              colorize: false,
              writer: prettyOut.add,
            ).writeEntry(entry);
            final decodedPretty = jsonDecode(prettyOut.single) as Map;
            expect(decodedPretty['v'], numVal);
            if (numVal == 0 && numVal.isNegative) {
              expect(prettyOut.single, contains('-0.0'));
            }
          }
        }

        for (final bad in const <double>[
          double.infinity,
          double.negativeInfinity,
          double.nan,
        ]) {
          final entry = LogEntry(
            name: 'NonFinite',
            level: LogLevel.info,
            timestamp: ts,
            metadata: {'pad': 'p' * 960, 'bad': bad},
          );
          expect(
            () => JsonOutput(
              prettyPrint: false,
              writer: (_) {},
            ).writeEntry(entry),
            throwsA(isA<JsonUnsupportedObjectError>()),
            reason: 'compact should reject $bad',
          );
          expect(
            () => JsonOutput(
              colorize: false,
              writer: (_) {},
            ).writeEntry(entry),
            throwsA(isA<JsonUnsupportedObjectError>()),
            reason: 'pretty should reject $bad',
          );
        }
      },
    );
  });

  group('LogFormatter edge cases', () {
    test(
      'formats colored entries with duration, local time, and edge values',
      () {
        final colored = LogFormatter(enableColors: true);
        final entry = LogEntry(
          name: 'Task',
          level: LogLevel.info,
          timestamp: DateTime.utc(2026, 5, 10, 12, 30, 45, 123),
          message: 'finished',
          duration: const Duration(microseconds: 1550),
        );
        final formatted = colored.formatEntry(entry);
        expect(formatted, contains('\x1B['));
        expect(formatted, contains('(1.55 ms)'));
        expect(formatted, contains('finished'));

        // Local timestamp, pre-1970 UTC, and negative duration fallbacks.
        final plain = LogFormatter(enableColors: false);
        final localEntry = LogEntry(
          name: 'Local',
          level: LogLevel.info,
          timestamp: DateTime(2026, 8, 9, 1, 2, 3, 4, 5),
          message: 'local',
          duration: const Duration(microseconds: -250),
        );
        final localFormatted = plain.formatEntry(localEntry);
        expect(localFormatted, contains('2026-08-09 01:02:03.004'));
        expect(localFormatted, contains('(-0.25 ms)'));

        final preEpoch = LogEntry(
          name: 'Old',
          level: LogLevel.info,
          timestamp: DateTime.utc(1969, 12, 31, 23, 59, 59),
          message: 'old',
        );
        expect(plain.formatEntry(preEpoch), contains('1969-12-31'));

        // Group formatting with enableColors: true hits _colorize with color !=
        // null.
        final groupOut = colored.formatGroup(
          const LogGroup(id: 'g', title: 'Colored', description: 'desc'),
          [entry],
        );
        expect(groupOut, contains('\x1B['));
        expect(groupOut, contains('Colored'));
      },
    );
  });

  group('MZLogger and AsyncLogger lifecycle edge cases', () {
    test('guard runs callback only when enabled and not disposed', () {
      final logger = MZLogger(output: _CaptureOutput());
      var calls = 0;
      expect(logger.guard(() => calls++), isTrue);
      expect(calls, 1);

      logger.isEnabled = false;
      expect(logger.guard(() => calls++), isFalse);
      expect(calls, 1);

      logger
        ..isEnabled = true
        ..dispose();
      expect(logger.guard(() => calls++), isFalse);
      expect(calls, 1);
    });

    test(
      'default handleLoggingError prints when no onError handler is set',
      () {
        final printed = <String>[];
        runZoned(
          () {
            MZLogger(
                output: _ThrowingGroupOutput(StateError('sink failed')),
              )
              ..startGroup(const LogGroup(id: 'g', title: 'G', description: ''))
              ..info('entry', groupId: 'g')
              ..completeGroup('g')
              ..dispose();
          },
          zoneSpecification: ZoneSpecification(
            print: (_, _, _, line) => printed.add(line),
          ),
        );
        expect(printed.single, contains('[MZLogger] Error:'));
        expect(printed.single, contains('sink failed'));
      },
    );

    test(
      'group timeout routes expireGroup failure to onError and rethrows '
      'handler errors',
      () async {
        final reported = <Object>[];
        final sawReport = Completer<void>();
        final logger =
            MZLogger(
                output: _ThrowingGroupOutput(StateError('expire boom')),
                groupTimeout: const Duration(milliseconds: 10),
                onError: (e, _) {
                  reported.add(e);
                  if (!sawReport.isCompleted) sawReport.complete();
                },
              )
              ..startGroup(
                const LogGroup(id: 'g1', title: 'G1', description: ''),
              )
              ..info('entry', groupId: 'g1');
        await sawReport.future.timeout(const Duration(seconds: 2));
        expect(reported, hasLength(1));
        expect(reported.single, isA<StateError>());
        logger.dispose();

        // When onError itself throws during timer expiry, the handler error is
        // reported uncaught rather than swallowed by handleLoggingError again.
        final uncaught = <Object>[];
        final done = Completer<void>();
        runZonedGuarded(
          () {
            MZLogger(
                output: _ThrowingGroupOutput(StateError('orig')),
                groupTimeout: const Duration(milliseconds: 10),
                onError: (_, _) => throw ArgumentError('handler boom'),
              )
              ..startGroup(
                const LogGroup(id: 'g2', title: 'G2', description: ''),
              )
              ..info('entry', groupId: 'g2');
          },
          (error, _) {
            uncaught.add(error);
            if (!done.isCompleted) done.complete();
          },
        );
        await done.future.timeout(const Duration(seconds: 2));
        expect(uncaught, hasLength(1));
        expect(uncaught.single, isA<ArgumentError>());
      },
    );

    test(
      'AsyncLogger close exits cleanly if disposed while completing active '
      'groups',
      () async {
        late final AsyncLogger logger;
        final out = _CaptureOutput()
          ..onGroup = () {
            logger.dispose();
          };
        logger = AsyncLogger(output: out)
          ..startGroup(const LogGroup(id: 'g1', title: 'G1', description: ''))
          ..info('e1', groupId: 'g1')
          ..startGroup(const LogGroup(id: 'g2', title: 'G2', description: ''))
          ..info('e2', groupId: 'g2');
        await logger.close();
        expect(logger.isDisposed, isTrue);
        expect(out.groups, hasLength(1));
      },
    );

    test(
      'AsyncLogProcessing default turnScheduler getter works without override',
      () async {
        final out = _CaptureOutput();
        final logger = _DefaultSchedulerAsyncLogger(output: out)..info('hello');
        await logger.close();
        expect(out.entries, hasLength(1));
        expect(out.entries.single.message, 'hello');
      },
    );
  });
}
