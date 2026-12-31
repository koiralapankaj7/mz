import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

class _Output extends LogOutput {
  final names = <String>[];
  @override
  void writeEntry(LogEntry entry) => names.add(entry.name);
  @override
  void writeGroup(LogGroup group, List<LogEntry> entries) =>
      names.add('${group.id}:${entries.map((e) => e.name).join(',')}');
  @override
  Future<void> flush() async {}
}

class _DownOutput extends LogOutput {
  @override
  void writeEntry(LogEntry entry) => throw StateError('disk full');
  @override
  Future<void> flush() async {}
}

LogEntry _entry(String name) =>
    LogEntry(name: name, level: LogLevel.info, timestamp: DateTime.utc(2026));

void main() {
  test('results say whether the output has taken the entries', () {
    for (final (output, isTaken, observer) in [
      (_Output(), true, null),
      (_DownOutput(), false, null),
      (_DownOutput(), false, (LogEntry _, LogGroup? _) {}),
    ]) {
      final errors = <Object>[];
      final logger = MZLogger(
        output: output,
        observer: observer,
        onError: (error, _) => errors.add(error),
      );
      addTearDown(logger.dispose);
      const group = LogGroup(id: 'g', title: 'g', description: 'g');

      expect(logger.logEntry(_entry('alone')), isTaken);
      logger.startGroup(group);
      expect(logger.logEntry(_entry('first'), groupId: 'g'), isTrue);
      expect(logger.completeGroup('g'), isTaken);
      logger.startGroup(group);
      expect(logger.completeGroup('g'), isTrue, reason: 'nothing to write');
      expect(errors, hasLength(isTaken ? 0 : 2));
    }
  });

  test('observer does not see entries for an unknown group', () {
    final observed = <String>[];
    final output = _Output();
    final logger = MZLogger(
      output: output,
      observer: (entry, group) => observed.add(entry.name),
    );
    addTearDown(logger.dispose);

    expect(logger.logEntry(_entry('lost'), groupId: 'missing'), isFalse);
    expect(observed, isEmpty);
    expect(output.names, isEmpty);
  });

  test('filter is not consulted for an unknown group', () {
    var filtered = 0;
    final logger = MZLogger(
      output: _Output(),
      filter: (entry, group) {
        filtered++;
        return false;
      },
    );
    addTearDown(logger.dispose);

    expect(logger.logEntry(_entry('lost'), groupId: 'missing'), isFalse);
    expect(filtered, 0);
  });

  test('observer sees entries for active groups and ungrouped entries', () {
    final observed = <String>[];
    final output = _Output();
    final logger = MZLogger(
      output: output,
      observer: (entry, group) => observed.add('${group?.id}:${entry.name}'),
    );
    addTearDown(logger.dispose);
    logger
      ..startGroup(const LogGroup(id: 'g', title: 'g', description: 'g'))
      ..logEntry(_entry('inside'), groupId: 'g')
      ..logEntry(_entry('outside'))
      ..completeGroup('g');

    expect(observed, ['g:inside', 'null:outside']);
    expect(output.names, ['outside', 'g:inside']);
  });
}
