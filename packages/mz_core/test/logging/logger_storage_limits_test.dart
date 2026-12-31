import 'package:fake_async/fake_async.dart';
import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

class RecordingOutput extends LogOutput {
  final delivered = <String>[];
  @override
  void writeEntry(LogEntry entry) => delivered.add(entry.name);
  @override
  void writeGroup(LogGroup group, List<LogEntry> entries) =>
      delivered.addAll(entries.map((entry) => entry.name));
  @override
  Future<void> flush() async {}
}

class StorageProbe extends MZLogger {
  StorageProbe({required super.output, super.maxBufferedEntries})
    : super(maxActiveGroups: 1, maxEntriesPerGroup: 1);
  void discard(String id) => discardLogGroup(id);
}

LogGroup logGroup(String id) => LogGroup(id: id, title: id, description: '');
LogEntry entry(String name) => LogEntry(
  name: name,
  level: LogLevel.info,
  timestamp: DateTime.utc(2026),
);

void main() {
  test('group admission rejects without damaging existing ownership', () {
    final output = RecordingOutput();
    final errors = <Object>[];
    final logger = MZLogger(
      output: output,
      maxActiveGroups: 1,
      onError: (e, _) => errors.add(e),
    );
    addTearDown(logger.dispose);
    logger
      ..startGroup(logGroup('a'))
      ..logEntry(entry('retained'), groupId: 'a')
      ..startGroup(logGroup('b'));
    expect(errors, hasLength(1));
    expect(errors.single, isA<StateError>());
    expect((logger.activeGroupCount, logger.bufferedEntryCount), (1, 1));
    logger.completeGroup('a');
    expect(output.delivered, ['retained']);
    logger.startGroup(logGroup('b'));
    expect((logger.activeGroupCount, logger.bufferedEntryCount), (1, 0));
  });
  test('global record capacity recovers when another group completes', () {
    final output = RecordingOutput();
    final errors = <Object>[];
    final logger = MZLogger(
      output: output,
      maxBufferedEntries: 2,
      onError: (e, _) => errors.add(e),
    );
    addTearDown(logger.dispose);
    logger
      ..startGroup(logGroup('a'))
      ..startGroup(logGroup('b'))
      ..logEntry(entry('a'), groupId: 'a')
      ..logEntry(entry('b'), groupId: 'b');
    expect(logger.logEntry(entry('overflow'), groupId: 'b'), isFalse);
    expect(errors, hasLength(1));
    expect(errors.single, isA<StateError>());
    expect(logger.bufferedEntryCount, 2);
    logger
      ..completeGroup('a')
      ..logEntry(entry('recovered'), groupId: 'b')
      ..completeGroup('b');
    expect(logger.bufferedEntryCount, 0);
    expect(output.delivered, ['a', 'b', 'recovered']);
  });
  test('per-group capacity leaves other groups usable', () {
    final output = RecordingOutput();
    final errors = <Object>[];
    final logger = MZLogger(
      output: output,
      maxEntriesPerGroup: 1,
      onError: (e, _) => errors.add(e),
    );
    addTearDown(logger.dispose);
    logger
      ..startGroup(logGroup('a'))
      ..startGroup(logGroup('b'))
      ..logEntry(entry('a'), groupId: 'a');
    expect(logger.logEntry(entry('overflow'), groupId: 'a'), isFalse);
    expect(errors, hasLength(1));
    expect(errors.single, isA<StateError>());
    logger
      ..logEntry(entry('b'), groupId: 'b')
      ..completeGroup('a')
      ..completeGroup('b');
    expect(output.delivered, ['a', 'b']);
    expect(logger.bufferedEntryCount, 0);
  });
  test('same-ID replacement releases records without needing another slot', () {
    final logger = StorageProbe(
      output: RecordingOutput(),
      maxBufferedEntries: 1,
    );
    addTearDown(logger.dispose);
    final group = logGroup('g');
    for (var i = 0; i < 1000; i++) {
      logger
        ..startGroup(group)
        ..logEntry(entry('$i'), groupId: 'g');
      expect((logger.activeGroupCount, logger.bufferedEntryCount), (1, 1));
    }
    logger.discard('g');
    expect((logger.activeGroupCount, logger.bufferedEntryCount), (0, 0));
    logger.discard('g');
    expect(logger.bufferedEntryCount, 0);
  });
  test('filtered and direct records consume no group storage', () {
    final output = RecordingOutput();
    final logger = MZLogger(
      output: output,
      maxBufferedEntries: 1,
      filter: (item, _) => item.name == 'filtered',
    );
    addTearDown(logger.dispose);
    logger
      ..startGroup(logGroup('g'))
      ..logEntry(entry('retained'), groupId: 'g');
    expect(logger.logEntry(entry('filtered'), groupId: 'g'), isFalse);
    expect(logger.logEntry(entry('direct')), isTrue);
    expect(logger.bufferedEntryCount, 1);
    expect(output.delivered, ['direct']);
  });
  test('observer completion can release storage before current buffering', () {
    final output = RecordingOutput();
    late MZLogger logger;
    logger = MZLogger(
      output: output,
      maxBufferedEntries: 1,
      observer: (item, _) {
        if (item.name == 'b') logger.completeGroup('a');
      },
    );
    addTearDown(logger.dispose);
    logger
      ..startGroup(logGroup('a'))
      ..startGroup(logGroup('b'))
      ..logEntry(entry('a'), groupId: 'a')
      ..logEntry(entry('b'), groupId: 'b')
      ..completeGroup('b');
    expect(output.delivered, ['a', 'b']);
    expect(logger.bufferedEntryCount, 0);
  });
  test(
    'async limits report processing overflow and retain accepted buffers',
    () async {
      final output = RecordingOutput();
      final errors = <Object>[];
      final logger =
          AsyncLogger(
              output: output,
              maxActiveGroups: 1,
              maxBufferedEntries: 1,
              maxEntriesPerGroup: 1,
              onError: (error, _) => errors.add(error),
            )
            ..startGroup(logGroup('a'))
            ..startGroup(logGroup('rejected'))
            ..logEntry(entry('a'), groupId: 'a')
            ..logEntry(entry('overflow'), groupId: 'a')
            ..completeGroup('a')
            ..startGroup(logGroup('b'))
            ..logEntry(entry('b'), groupId: 'b');
      await logger.close();
      expect(errors, hasLength(2));
      expect(errors.every((error) => error is StateError), isTrue);
      expect(output.delivered, ['a', 'b']);
      expect((logger.activeGroupCount, logger.bufferedEntryCount), (0, 0));
    },
  );
  test('disposal releases all storage and keeps counters inert', () {
    final logger = MZLogger(output: RecordingOutput(), maxBufferedEntries: 1)
      ..startGroup(logGroup('g'))
      ..logEntry(entry('g'), groupId: 'g')
      ..dispose()
      ..dispose();
    expect((logger.activeGroupCount, logger.bufferedEntryCount), (0, 0));
    logger.startGroup(logGroup('after'));
    expect(logger.logEntry(entry('after')), isFalse);
    expect((logger.activeGroupCount, logger.bufferedEntryCount), (0, 0));
  });
  test('actual timer expiry releases grouped record counters', () {
    fakeAsync((clock) {
      final output = RecordingOutput();
      final logger =
          MZLogger(
              output: output,
              maxActiveGroups: 1,
              maxBufferedEntries: 1,
              groupTimeout: const Duration(seconds: 1),
            )
            ..startGroup(logGroup('g'))
            ..logEntry(entry('retained'), groupId: 'g');
      clock.elapse(const Duration(seconds: 1));
      expect((logger.activeGroupCount, logger.bufferedEntryCount), (0, 0));
      expect(clock.nonPeriodicTimerCount, 0);
      expect(output.delivered, ['retained']);
      logger.dispose();
    });
  });
  test('output failure releases counters before error reporting', () {
    final errors = <Object>[];
    late MZLogger logger;
    logger = MZLogger(
      output: FailureOutput(),
      maxBufferedEntries: 1,
      onError: (error, _) {
        expect((logger.activeGroupCount, logger.bufferedEntryCount), (0, 0));
        errors.add(error);
      },
    );
    addTearDown(logger.dispose);
    logger
      ..startGroup(logGroup('g'))
      ..logEntry(entry('retained'), groupId: 'g')
      ..completeGroup('g');
    expect(errors, hasLength(1));
  });
  for (final value in [0, -1]) {
    test('invalid storage limits reject eagerly: $value', () {
      expect(() => MZLogger(maxActiveGroups: value), throwsArgumentError);
      expect(() => MZLogger(maxBufferedEntries: value), throwsArgumentError);
      expect(() => MZLogger(maxEntriesPerGroup: value), throwsArgumentError);
      expect(() => AsyncLogger(maxActiveGroups: value), throwsArgumentError);
    });
  }
}

class FailureOutput extends RecordingOutput {
  @override
  void writeGroup(LogGroup group, List<LogEntry> entries) {
    throw StateError('output failure');
  }
}
