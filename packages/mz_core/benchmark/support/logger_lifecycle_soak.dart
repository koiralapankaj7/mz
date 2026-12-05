import 'dart:async';
import 'dart:typed_data';

import 'package:mz_core/mz_core.dart';

/// Exercises logger ownership while retaining only weak references to fixtures.
class LoggerLifecycleSoak {
  final _probes = <String, List<WeakReference<Object>>>{};
  final _controls = <Uint8List>[];
  var _cycles = 0;

  void _watch(String kind, Object object) =>
      (_probes[kind] ??= []).add(WeakReference(object));

  /// Deliberately retains backing storage to calibrate the browser detector.
  int retainControls(int count) {
    for (var i = 0; i < count; i++) {
      final bytes = Uint8List(65536)..fillRange(0, 65536, i + 1);
      _controls.add(bytes);
      _watch('control', bytes);
    }
    return _controls.length * 65536;
  }

  /// Releases the deliberate strong references before measurement.
  void releaseControls() => _controls.clear();

  /// Reads/prunes weak references without returning objects to browser tooling.
  Map<String, int> readProbes() {
    final alive = {
      for (final MapEntry(:key, :value) in _probes.entries)
        key: value.where((probe) => probe.target != null).length,
    };
    for (final probes in _probes.values) {
      probes.removeWhere((probe) => probe.target == null);
    }
    _probes.removeWhere((_, probes) => probes.isEmpty);
    return alive;
  }

  /// Runs complete cycles; no owner/payload is returned to the caller.
  Future<Map<String, Object>> run(int cycles) async {
    if (cycles <= 0 || cycles > 1000) {
      throw RangeError.range(cycles, 1, 1000, 'cycles');
    }
    for (var i = 0; i < cycles; i++) {
      await _cycle();
      _cycles++;
    }
    return {
      'workload': 'logging',
      'completed_cycles': _cycles,
      'delivered_records': _cycles * 3,
      'remaining_operations': 0,
    };
  }

  Future<void> _cycle() async {
    final payload = Uint8List(65536)..fillRange(0, 65536, 7);
    final group = LogGroup(id: 'g', title: 'cycle $_cycles', description: '');
    _watch('payload', payload);
    _watch('group', group);
    var errors = 0;
    void observer(LogEntry entry, LogGroup? group) {
      if (payload.first != 7) throw StateError('Payload changed');
    }

    void onError(Object error, StackTrace? stack) {
      if (payload.last != 7) throw StateError('Payload changed');
      errors++;
    }

    _watch('observer', observer);
    _watch('error_handler', onError);
    LogEntry record(String name) {
      final entry = LogEntry(
        name: name,
        level: LogLevel.info,
        timestamp: DateTime.utc(2026),
        metadata: {'payload': payload},
      );
      _watch('entry', entry);
      return entry;
    }

    _Sink sink() {
      final output = _Sink(payload);
      _watch('output', output);
      return output;
    }

    final syncOutput = sink();
    final sync = _SyncLogger(
      output: syncOutput,
      observer: observer,
      onError: onError,
    );
    _watch('logger', sync);
    sync
      ..startGroup(group)
      ..logEntry(record('replaced'), groupId: group.id)
      ..startGroup(group)
      ..logEntry(record('discarded'), groupId: group.id)
      ..discard(group.id)
      ..startGroup(group)
      ..logEntry(record('completed'), groupId: group.id)
      ..completeGroup(group.id)
      ..dispose();
    _check(sync);
    if (syncOutput.count != 1) throw StateError('Sync ownership failed');

    final closedOutput = sink();
    final closed = AsyncLogger(
      output: closedOutput,
      observer: observer,
      onError: onError,
      maxPendingTasks: 4,
      maxActiveGroups: 1,
      maxBufferedEntries: 1,
      maxEntriesPerGroup: 1,
      batchSize: 1,
    );
    _watch('logger', closed);
    closed
      ..startGroup(group)
      ..logEntry(record('retained'), groupId: group.id)
      ..logEntry(record('rejected'), groupId: group.id);
    await closed.close();
    _check(closed);
    if (closedOutput.count != 1 || errors != 1) {
      throw StateError('Async overflow/close ownership failed');
    }

    final cancelledOutput = sink();
    final cancelled = AsyncLogger(
      output: cancelledOutput,
      observer: observer,
      onError: onError,
      maxPendingTasks: 2,
      maxActiveGroups: 1,
      maxBufferedEntries: 1,
      maxEntriesPerGroup: 1,
    );
    _watch('logger', cancelled);
    cancelled
      ..startGroup(group)
      ..logEntry(record('cancelled'), groupId: group.id)
      ..dispose();
    _check(cancelled);

    final expiredOutput = sink();
    final expired = _ExpiryLogger(
      output: expiredOutput,
      observer: observer,
      onError: onError,
    );
    _watch('logger', expired);
    expired.startGroup(group);
    for (var i = 0; i < 1000 && expired.activeGroupCount == 0; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    if (expired.activeGroupCount != 1) {
      throw StateError('Group start did not run');
    }
    expired
      ..logEntry(record('expired'), groupId: group.id)
      ..expire(group);
    await expired.close();
    _check(expired);
    if (expiredOutput.count != 1 || cancelledOutput.count != 0 || errors != 1) {
      throw StateError('Expiry/cancellation ownership failed');
    }
  }

  void _check(MZLogger logger) {
    if (logger.activeGroupCount != 0 ||
        logger.bufferedEntryCount != 0 ||
        (logger is AsyncLogger && logger.pendingCount != 0)) {
      throw StateError('MZLogger retained owned state');
    }
  }
}

class _Sink extends LogOutput {
  _Sink(this.payload);
  final Uint8List payload;
  int count = 0;
  @override
  void writeEntry(LogEntry entry) {
    if (payload.first != 7) throw StateError('Output payload changed');
    count++;
  }

  @override
  void writeGroup(LogGroup group, List<LogEntry> entries) {
    if (payload.last != 7) throw StateError('Output payload changed');
    count += entries.length;
  }

  @override
  Future<void> flush() async {}
}

class _SyncLogger extends MZLogger {
  _SyncLogger({required super.output, super.observer, super.onError})
    : super(maxActiveGroups: 1, maxBufferedEntries: 1, maxEntriesPerGroup: 1);
  void discard(String id) => discardLogGroup(id);
}

class _ExpiryLogger extends AsyncLogger {
  _ExpiryLogger({required super.output, super.observer, super.onError})
    : super(
        maxPendingTasks: 1,
        maxActiveGroups: 1,
        maxBufferedEntries: 1,
        maxEntriesPerGroup: 1,
        batchSize: 1,
      );
  void expire(LogGroup group) => expireGroup(group);
}
