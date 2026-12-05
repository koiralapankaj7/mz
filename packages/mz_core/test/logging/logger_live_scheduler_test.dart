import 'dart:async';

import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

class RecordingOutput extends LogOutput {
  final delivered = <String>[];
  @override
  void writeEntry(LogEntry entry) => delivered.add(entry.name);
  @override
  void writeGroup(LogGroup group, List<LogEntry> entries) =>
      delivered.add('${group.title}:${entries.map((e) => e.name).join(',')}');
  @override
  Future<void> flush() async {}
}

class ExpiryProbe extends AsyncLogger {
  ExpiryProbe({required super.output, super.onError, super.observer})
    : super(
        maxPendingTasks: 1,
        batchSize: 1,
        groupTimeout: const Duration(days: 1),
      );
  bool active(String id) => hasActiveLogGroup(id);
  void expire(LogGroup group) => expireGroup(group);
}

LogEntry entry(String name) => LogEntry(
  name: name,
  level: LogLevel.info,
  timestamp: DateTime.utc(2026),
);

Future<void> waitUntil(bool Function() ready) async {
  for (var i = 0; i < 2000 && !ready(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 1));
  }
  expect(ready(), isTrue);
}

void main() {
  test(
    'live batches yield before the next batch and disposal cancels work',
    () async {
      final output = RecordingOutput();
      final logger =
          AsyncLogger(
              output: output,
              batchSize: 1,
              observer: (item, _) {
                if (item.name == 'a') {
                  scheduleMicrotask(
                    () => output.delivered.add('between turns'),
                  );
                }
              },
            )
            ..logEntry(entry('a'))
            ..logEntry(entry('b'));
      await logger.close();
      expect(output.delivered, ['a', 'between turns', 'b']);
      final cancelled = AsyncLogger(output: output)
        ..logEntry(entry('discard'))
        ..dispose();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(cancelled.pendingCount, 0);
      expect(output.delivered, ['a', 'between turns', 'b']);
    },
  );
  test('live actual timeout delivers after logging is disabled', () async {
    final output = RecordingOutput();
    final errors = <Object>[];
    final accepted = Completer<void>();
    final logger =
        AsyncLogger(
            output: output,
            groupTimeout: const Duration(milliseconds: 50),
            observer: (_, _) => accepted.complete(),
            onError: (error, _) => errors.add(error),
          )
          ..startGroup(const LogGroup(id: 'g', title: 'g', description: ''))
          ..logEntry(entry('retained'), groupId: 'g');
    addTearDown(logger.dispose);
    await accepted.future;
    logger.isEnabled = false;
    await waitUntil(() => output.delivered.isNotEmpty);
    expect(output.delivered, ['g:retained']);
    expect(errors, isEmpty);
    await logger.close();
    expect(output.delivered, ['g:retained']);
  });
  test(
    'live expiry retains accepted entries at full command capacity',
    () async {
      final output = RecordingOutput();
      final errors = <Object>[];
      final logger = ExpiryProbe(
        output: output,
        onError: (error, _) => errors.add(error),
      );
      addTearDown(logger.dispose);
      const group = LogGroup(id: 'g', title: 'g', description: '');
      logger.startGroup(group);
      await waitUntil(() => logger.active('g'));
      logger
        ..logEntry(entry('edge'), groupId: 'g')
        ..expire(group);
      expect(logger.pendingCount, 1);
      await waitUntil(() => output.delivered.isNotEmpty);
      expect(logger.active('g'), isFalse);
      expect(output.delivered, ['g:edge']);
      expect(errors, isEmpty);
      await logger.close();
    },
  );
  test('live multiple expirations retain FIFO and command capacity', () async {
    final output = RecordingOutput();
    final errors = <Object>[];
    late ExpiryProbe logger;
    logger = ExpiryProbe(
      output: output,
      observer: (_, _) => expect(logger.pendingCount, lessThanOrEqualTo(1)),
      onError: (error, _) => errors.add(error),
    );
    addTearDown(logger.dispose);
    final groups = [
      for (var i = 0; i < 3; i++)
        LogGroup(id: 'g$i', title: 'g$i', description: ''),
    ];
    for (final (index, group) in groups.indexed) {
      logger.startGroup(group);
      await waitUntil(() => logger.active(group.id));
      logger.logEntry(entry('item$index'), groupId: group.id);
      await waitUntil(() => logger.pendingCount == 0);
    }
    logger.logEntry(entry('edge'), groupId: 'g0');
    for (final group in groups) {
      logger.expire(group);
      expect(logger.pendingCount, 1);
    }
    await waitUntil(() => output.delivered.length == 3);
    expect(output.delivered, ['g0:item0,edge', 'g1:item1', 'g2:item2']);
    expect(groups.any((group) => logger.active(group.id)), isFalse);
    expect(errors, isEmpty);
    await logger.close();
  });
  test(
    'live disposal clears work and pending expiry before delivery',
    () async {
      final output = RecordingOutput();
      final errors = <Object>[];
      final logger = ExpiryProbe(
        output: output,
        onError: (error, _) => errors.add(error),
      );
      const group = LogGroup(id: 'g', title: 'g', description: '');
      logger.startGroup(group);
      await waitUntil(() => logger.active('g'));
      logger
        ..logEntry(entry('discard'), groupId: 'g')
        ..expire(group)
        ..dispose();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(output.delivered, isEmpty);
      expect(errors, isEmpty);
      expect(logger.pendingCount, 0);
      expect(logger.active('g'), isFalse);
    },
  );
  test('live deferred expiry cannot close a queued replacement', () async {
    final output = RecordingOutput();
    final errors = <Object>[];
    final logger = ExpiryProbe(
      output: output,
      onError: (error, _) => errors.add(error),
    );
    addTearDown(logger.dispose);
    const original = LogGroup(id: 'g', title: 'old', description: '');
    logger.startGroup(original);
    await waitUntil(() => logger.active('g'));
    logger
      ..startGroup(const LogGroup(id: 'g', title: 'new', description: ''))
      ..expire(original);
    expect(logger.pendingCount, 1);
    await waitUntil(() => logger.pendingCount == 0);
    expect(logger.active('g'), isTrue);
    logger.logEntry(entry('replacement'), groupId: 'g');
    await logger.close();
    expect(output.delivered, ['new:replacement']);
    expect(errors, isEmpty);
  });
}
