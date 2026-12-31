// A logger that writes in a later turn writes what one that writes at once
// does.
import 'dart:async';
import 'dart:math';

import 'package:fake_async/fake_async.dart';
import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

import '../_fuzz/fuzz_seeds.dart';

class _Output extends LogOutput {
  final lines = <String>[];

  @override
  void writeEntry(LogEntry entry) => lines.add(entry.name);

  @override
  void writeGroup(LogGroup group, List<LogEntry> entries) => lines.add(
    '${group.title}: ${entries.map((entry) => entry.name).join(', ')}',
  );

  @override
  Future<void> flush() async {}
}

class _EachEntry extends LogOutput {
  _EachEntry(this.written);

  final List<String> written;

  @override
  void writeEntry(LogEntry entry) => written.add('${entry.id} ${entry.name}');

  @override
  void writeGroup(LogGroup group, List<LogEntry> entries) =>
      entries.forEach(writeEntry);

  @override
  Future<void> flush() async {}
}

class _LaterLogger extends EventLogger<void> with AsyncLogProcessing {
  _LaterLogger({
    required this.batchSize,
    this.maxPendingTasks,
    super.output,
    super.onError,
    super.maxHistorySize,
  });

  /// Each entry that was accepted, as the output writes it.
  final accepted = <String>[];

  @override
  final int? maxPendingTasks;
  @override
  final int batchSize;
  @override
  LogTurnScheduler get turnScheduler =>
      (callback) => Timer(const Duration(milliseconds: 1), callback).cancel;

  @override
  bool logEntry(LogEntry entry, {String? groupId}) {
    final isAccepted = super.logEntry(entry, groupId: groupId);
    if (isAccepted) accepted.add('${entry.id} ${entry.name}');
    return isAccepted;
  }
}

class _Work extends BaseEvent<void> {
  _Work(this.id, {this.duration, this.fails = false})
    : super(debugKey: 'work $id');

  final int id;
  final Duration? duration;
  final bool fails;

  Object? _end() => fails ? throw StateError('no') : null;

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) =>
      duration == null ? _end() : Future.delayed(duration!, _end);
}

/// What is written of a random session, and the failures of the logger.
(List<String>, List<Object>) _session(int seed, {required bool later}) {
  final random = Random(seed);
  final output = _Output();
  final errors = <Object>[];
  final maxHistorySize = random.nextInt(3) == 0 ? 1 + random.nextInt(4) : null;
  final batchSize = 1 + random.nextInt(8);
  void onError(Object error, StackTrace? _) => errors.add(error);
  fakeAsync((clock) {
    final logger = later
        ? _LaterLogger(
            output: output,
            onError: onError,
            maxHistorySize: maxHistorySize,
            batchSize: batchSize,
          )
        : EventLogger<void>(
            output: output,
            onError: onError,
            maxHistorySize: maxHistorySize,
          );
    final manager = EventManager<void>(
      logger: logger,
      turnScheduler: _timerTurn,
      mode: random.nextBool() ? const Sequential() : const Concurrent(),
    );
    final events = <_Work>[];
    for (var step = 0; step < 20; step++) {
      switch (random.nextInt(8)) {
        case < 5:
          final event = _Work(
            step,
            duration: random.nextBool()
                ? Duration(milliseconds: random.nextInt(30))
                : null,
            fails: random.nextInt(4) == 0,
          );
          events.add(event);
          unawaited(
            Future<Object?>.value(
              manager.addEventToQueue(event, onError: (_) {}),
            ),
          );
        case 5 when events.isNotEmpty:
          events[random.nextInt(events.length)].cancel();
        case 6 when random.nextInt(4) == 0:
          logger.clear();
        case _:
          clock.elapse(Duration(milliseconds: random.nextInt(20)));
      }
    }
    clock.elapse(const Duration(seconds: 2));
    expect(manager.hasEvents, isFalse);
    expect(logger.activeGroupCount, 0, reason: 'seed $seed');
    manager.dispose();
    logger.dispose();
  });
  return (output.lines, errors);
}

void main() {
  test('writes each event with all its entries', () {
    for (final seed in fuzzSeeds(300)) {
      final (expected, _) = _session(seed, later: false);
      final (written, errors) = _session(seed, later: true);
      expect(written, expected, reason: 'seed $seed');
      expect(errors, isEmpty, reason: 'seed $seed');
    }
  });

  for (final isBounded in [false, true]) {
    test('writes all it accepted before it is closed, bounded: $isBounded', () {
      for (final seed in fuzzSeeds(300)) {
        final random = Random(seed);
        final written = <String>[];
        void session(FakeAsync clock) {
          final logger = _LaterLogger(
            output: _EachEntry(written),
            batchSize: 1 + random.nextInt(4),
            maxPendingTasks: isBounded ? 1 + random.nextInt(20) : null,
          );
          final manager = EventManager<void>(
            logger: logger,
            turnScheduler: _timerTurn,
            mode: random.nextBool() ? const Sequential() : const Concurrent(),
            onUnhandledError: (_) {},
          );
          for (var id = 0; id < 10; id++) {
            final duration = Duration(milliseconds: random.nextInt(30));
            unawaited(
              Future<Object?>.value(
                manager.addEventToQueue(
                  _Work(id, duration: duration, fails: random.nextInt(4) == 0),
                  onError: (_) {},
                ),
              ),
            );
            clock.elapse(Duration(milliseconds: random.nextInt(5)));
          }
          List<String>? writtenAtClose;
          unawaited(
            logger.close().then((_) => writtenAtClose = written.toList()),
          );
          clock.elapse(const Duration(seconds: 2));
          expect(
            writtenAtClose,
            unorderedEquals(logger.accepted),
            reason: 'seed $seed',
          );
          manager.dispose();
        }

        // What finds no room is refused with an error.
        fakeAsync(
          (clock) => runZonedGuarded(() => session(clock), (error, stack) {
            if (error is! StateError) Error.throwWithStackTrace(error, stack);
          }),
        );
      }
    });
  }
}

/// A turn on the fake clock: in a browser the default one is no timer.
void Function() _timerTurn(void Function() callback) =>
    Timer(Duration.zero, callback).cancel;
