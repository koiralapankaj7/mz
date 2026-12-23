// Seeded random walks feeding the same group and entry commands to an MZLogger
// and an AsyncLogger: once the async queue drains, both write the same
// output and hold the same buffered state.
import 'dart:async';
import 'dart:math';

import 'package:fake_async/fake_async.dart';
import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

import '../_fuzz/fuzz_seeds.dart';

class _Recording extends LogOutput {
  final written = <String>[];

  @override
  void writeEntry(LogEntry entry) => written.add(entry.name);

  @override
  void writeGroup(LogGroup group, List<LogEntry> entries) =>
      written.add('${group.title}[${entries.map((e) => e.name).join(',')}]');

  @override
  Future<void> flush() async {}
}

const _ids = ['g1', 'g2', 'g3'];

var _written = 0;
var _rejected = 0;

List<String> _walk(int seed) {
  final random = Random(seed);
  final failures = <String>[];
  fakeAsync((clock) {
    final syncOut = _Recording();
    final asyncOut = _Recording();
    final limits = random.nextBool();
    var titles = 0;
    var rejected = 0;
    var entries = 0;
    final syncLogger = MZLogger(
      output: syncOut,
      minimumLevel: LogLevel.debug,
      groupTimeout: const Duration(milliseconds: 100),
      maxActiveGroups: limits ? 2 : null,
      maxEntriesPerGroup: limits ? 3 : null,
      onError: (e, _) {
        if (e is StateError) rejected++;
      },
    );
    final asyncLogger = AsyncLogger(
      output: asyncOut,
      minimumLevel: LogLevel.debug,
      groupTimeout: const Duration(milliseconds: 100),
      maxActiveGroups: limits ? 2 : null,
      maxEntriesPerGroup: limits ? 3 : null,
      batchSize: 1 + random.nextInt(3),
      turnScheduler: (callback) => Timer(Duration.zero, callback).cancel,
      onError: (_, _) {},
    );
    for (var step = 0; step < 150 && failures.isEmpty; step++) {
      final id = _ids[random.nextInt(_ids.length)];
      switch (random.nextInt(10)) {
        case 0 || 1:
          final group = LogGroup(
            id: id,
            title: '$id#${titles++}',
            description: '',
          );
          for (final logger in [syncLogger, asyncLogger]) {
            try {
              logger.startGroup(group);
              // The sync logger throws when the active group limit is hit.
              // ignore: avoid_catching_errors
            } on StateError {
              rejected++;
            }
          }
        case 2 || 3 || 4 || 5:
          final entry = LogEntry(
            name: 'e${entries++}',
            level: LogLevel.values[random.nextInt(LogLevel.values.length)],
            timestamp: DateTime.utc(2026),
          );
          final groupId = random.nextBool() ? id : null;
          for (final logger in [syncLogger, asyncLogger]) {
            try {
              logger.logEntry(entry, groupId: groupId);
              // The sync logger throws when the per-group limit is hit.
              // ignore: avoid_catching_errors
            } on StateError {
              rejected++;
            }
          }
        case 6:
          try {
            syncLogger.completeGroup(id);
          } on Exception {
            // Completing an unknown group throws.
          }
          asyncLogger.completeGroup(id);
        case 7 when random.nextInt(4) == 0:
          final enabled = random.nextBool();
          syncLogger.isEnabled = enabled;
          asyncLogger.isEnabled = enabled;
        default:
          clock.elapse(Duration(milliseconds: random.nextInt(60)));
      }
      clock.elapse(Duration.zero);
      if (syncOut.written.join('|') != asyncOut.written.join('|')) {
        final syncTail = syncOut.written.skip(
          max(0, syncOut.written.length - 3),
        );
        final asyncTail = asyncOut.written.skip(
          max(0, asyncOut.written.length - 3),
        );
        failures.add('step $step: sync $syncTail async $asyncTail');
      }
      if (syncLogger.activeGroupCount != asyncLogger.activeGroupCount ||
          syncLogger.bufferedEntryCount != asyncLogger.bufferedEntryCount) {
        failures.add('step $step: group state differs');
      }
    }
    _written += syncOut.written.length;
    _rejected += rejected;
    syncLogger.dispose();
    asyncLogger.dispose();
  });
  return failures;
}

void main() {
  test('MZLogger and AsyncLogger agree on random command sequences', () {
    final failed = <String>[];
    for (final seed in fuzzSeeds(400)) {
      final failures = _walk(seed);
      if (failures.isNotEmpty) failed.add('seed $seed: ${failures.first}');
    }
    expect(failed, isEmpty);
    expect(_written, greaterThan(5000));
    expect(_rejected, greaterThan(0));
  });
}
