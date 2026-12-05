import 'dart:async';

import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

class _CaptureOutput extends LogOutput {
  final entries = <LogEntry>[];

  @override
  void writeEntry(LogEntry entry) => entries.add(entry);

  @override
  Future<void> flush() async {}
}

class _FailingOutput extends LogOutput {
  _FailingOutput(this.error);
  final Exception error;

  @override
  void writeEntry(LogEntry entry) => throw error;

  @override
  Future<void> flush() async => throw error;
}

void main() {
  group('LogLevel, LogEntry, LogGroup & LogFormatterSymbols', () {
    test('LogLevel comparisons and Comparable ordering', () {
      expect(LogLevel.trace < LogLevel.debug, isTrue);
      expect(LogLevel.debug <= LogLevel.debug, isTrue);
      expect(LogLevel.error > LogLevel.warning, isTrue);
      expect(LogLevel.fatal >= LogLevel.fatal, isTrue);
      final levels = [LogLevel.fatal, LogLevel.trace, LogLevel.info]..sort();
      expect(levels, [LogLevel.trace, LogLevel.info, LogLevel.fatal]);
    });

    test(
      'LogEntry equality, hashCode, deep metadata, and canonical toJson',
      () {
        final ts = DateTime.utc(2026, 4);
        final a = LogEntry(
          name: 'req',
          level: LogLevel.info,
          timestamp: ts,
          id: '1',
          message: 'ok',
          color: '\x1B[32m',
          duration: const Duration(milliseconds: 5),
          metadata: const {
            'tags': ['a', 'b'],
            'nested': {'k': 1},
            // Attempting to spoof canonical fields must not override them.
            'level': 'spoofed',
            'name': 'spoofed',
          },
        );
        final b = LogEntry(
          name: 'req',
          level: LogLevel.info,
          timestamp: ts,
          id: '1',
          message: 'ok',
          color: '\x1B[32m',
          duration: const Duration(milliseconds: 5),
          metadata: const {
            'tags': ['a', 'b'],
            'nested': {'k': 1},
            'level': 'spoofed',
            'name': 'spoofed',
          },
        );
        final diffColor = LogEntry(
          name: 'req',
          level: LogLevel.info,
          timestamp: ts,
          id: '1',
          message: 'ok',
          color: '\x1B[31m',
          duration: const Duration(milliseconds: 5),
          metadata: a.metadata,
        );
        final diffList = LogEntry(
          name: 'req',
          level: LogLevel.info,
          timestamp: ts,
          id: '1',
          message: 'ok',
          color: '\x1B[32m',
          duration: const Duration(milliseconds: 5),
          metadata: const {
            'tags': ['a', 'c'],
            'nested': {'k': 1},
            'level': 'spoofed',
            'name': 'spoofed',
          },
        );
        final diffMapLen = LogEntry(
          name: 'req',
          level: LogLevel.info,
          timestamp: ts,
          id: '1',
          message: 'ok',
          color: '\x1B[32m',
          duration: const Duration(milliseconds: 5),
          metadata: const {'only': 1},
        );
        final diffListLen = LogEntry(
          name: 'req',
          level: LogLevel.info,
          timestamp: ts,
          id: '1',
          message: 'ok',
          color: '\x1B[32m',
          duration: const Duration(milliseconds: 5),
          metadata: const {
            'tags': ['a'],
            'nested': {'k': 1},
            'level': 'spoofed',
            'name': 'spoofed',
          },
        );

        expect(a, equals(b));
        expect(a.hashCode, equals(b.hashCode));
        expect(a, isNot(equals(diffColor)));
        expect(a, isNot(equals(diffList)));
        expect(a, isNot(equals(diffMapLen)));
        expect(a, isNot(equals(diffListLen)));

        final json = a.toJson();
        expect(json['name'], 'req');
        expect(json['level'], 'info');
      },
    );

    test('LogGroup equality and hashCode compare by id', () {
      const g1 = LogGroup(id: 'g1', title: 'A', description: 'desc A');
      const g2 = LogGroup(id: 'g1', title: 'B', description: 'desc B');
      const g3 = LogGroup(id: 'g2', title: 'A', description: 'desc A');
      expect(g1, equals(g2));
      expect(g1.hashCode, equals(g2.hashCode));
      expect(g1, isNot(equals(g3)));
    });

    test('LogSanitizer rejects empty sensitive field names', () {
      const sanitizer = LogSanitizer(sensitiveFields: {''});
      expect(() => sanitizer.sanitizeJson({'a': 'b'}), throwsArgumentError);
    });

    test('LogFormatterSymbols copyWith, equality, hashCode, and formatter '
        'enableColors + level color', () {
      const base = LogFormatterSymbols();
      final sameCopy = base.copyWith();
      final custom = base.copyWith(vertical: '!');
      expect(sameCopy, equals(base));
      expect(sameCopy.hashCode, equals(base.hashCode));
      expect(custom, isNot(equals(base)));

      final colored = LogFormatter(enableColors: true);
      expect(colored.enableColors, isTrue);
      final formatted = colored.formatEntry(
        LogEntry(
          name: 'err',
          message: 'bad',
          level: LogLevel.error,
          timestamp: DateTime.utc(2026),
        ),
      );
      expect(formatted, contains('\x1B['));
    });
  });

  group('MZLogger, MZLoggerX, MultiOutput & QueuedLogOutput hardening', () {
    test('MZLogger rejects negative groupTimeout and exposes isDisposed', () {
      expect(
        () => MZLogger(groupTimeout: const Duration(milliseconds: -1)),
        throwsArgumentError,
      );
      final logger = MZLogger(output: _CaptureOutput());
      expect(logger.isDisposed, isFalse);
      logger.dispose();
      expect(logger.isDisposed, isTrue);
    });

    test('MZLoggerX convenience methods honor level, metadata, and '
        'disposal guard', () {
      final capture = _CaptureOutput();
      final logger = MZLogger(
        output: capture,
        minimumLevel: LogLevel.trace,
      );
      expect(logger.trace('t', metadata: const {'k': 1}), isTrue);
      expect(logger.debug('d'), isTrue);
      expect(logger.info('i'), isTrue);
      expect(logger.warning('w'), isTrue);
      expect(logger.error('e'), isTrue);
      expect(logger.fatal('f'), isTrue);
      expect(capture.entries.map((e) => e.level).toList(), [
        LogLevel.trace,
        LogLevel.debug,
        LogLevel.info,
        LogLevel.warning,
        LogLevel.error,
        LogLevel.fatal,
      ]);
      expect(capture.entries.first.metadata, const {'k': 1});

      final errorOnly = MZLogger(
        output: capture,
        minimumLevel: LogLevel.error,
      );
      expect(errorOnly.info('filtered'), isFalse);
      errorOnly.dispose();

      logger.dispose();
      expect(logger.fatal('after-dispose'), isFalse);
    });

    test('MultiOutputException.toString includes count and first error', () {
      final multi = MultiOutput([
        _FailingOutput(const FormatException('one')),
        _FailingOutput(const FormatException('two')),
      ]);
      expect(
        () => multi.writeEntry(
          LogEntry(
            name: 'x',
            level: LogLevel.info,
            timestamp: DateTime.utc(2026),
          ),
        ),
        throwsA(
          isA<MultiOutputException>().having(
            (e) => e.toString(),
            'toString',
            allOf(contains('2 destinations failed'), contains('one')),
          ),
        ),
      );
    });

    test(
      'QueuedLogOutput exposes LogQueueOverflow.toString and isClosing',
      () async {
        const overflow = LogQueueOverflow(5);
        expect(overflow.toString(), 'LogQueueOverflow(capacity: 5)');

        final queue = QueuedLogOutput(
          writeBatch: (_) async {},
          batchSize: 2,
          capacity: 4,
        );
        expect(queue.isClosing, isFalse);
        await queue.close();
        expect(queue.isClosing, isTrue);
      },
    );
  });
}
