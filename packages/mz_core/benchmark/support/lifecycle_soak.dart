import 'dart:async';
import 'dart:typed_data';

import 'package:mz_core/mz_core.dart';

/// Browser/native fixture whose only long-lived records are weak probes.
class LifecycleSoak {
  final _probes = <String, List<WeakReference<Object>>>{};
  final _controls = <Uint8List>[];
  int _cycles = 0;

  void _watch(String kind, Object object) =>
      (_probes[kind] ??= []).add(WeakReference(object));

  /// Retains payloads deliberately so the browser runner can detect a leak.
  int retainControls(int count) {
    for (var index = 0; index < count; index++) {
      final payload = Uint8List(65536)..fillRange(0, 65536, index + 1);
      _controls.add(payload);
      _watch('control', payload);
    }
    return _controls.fold(0, (total, payload) => total + payload.length);
  }

  /// Releases the positive controls before the real soak starts.
  void releaseControls() => _controls.clear();

  /// Reads and prunes weak probes after the runner has forced collection.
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

  /// Repeats full ownership lifecycles and checks cleanup after every cycle.
  Future<Map<String, Object?>> run(int cycles) async {
    if (cycles <= 0 || cycles > 1000) {
      throw RangeError.range(cycles, 1, 1000, 'cycles');
    }
    for (var index = 0; index < cycles; index++) {
      await _cycle();
      _cycles++;
    }
    return {
      'completed_cycles': _cycles,
      'events_per_cycle': 69,
      'remaining_operations': 0,
    };
  }

  Future<void> _cycle() async {
    final payload = Uint8List(65536)..fillRange(0, 65536, 7);
    final source = Controller();
    final value = ValueController<Uint8List>(payload);
    final scope = DisposalScope();
    var notifications = 0;
    scope.listen(source, () => notifications++);
    source.notifyListeners();
    await scope.dispose();
    source.notifyListeners();
    if (notifications != 1 || source.globalListenersCount != 0) {
      throw StateError('Disposed scope retained its listener');
    }
    final logger = EventLogger<void>(
      maxHistorySize: 16,
      output: _DiscardOutput(),
    );
    final manager = EventManager<void>(
      logger: logger,
      mode: const Concurrent(maxConcurrency: 4),
      maxQueueSize: 96,
    );
    final token = EventToken();
    for (final (kind, object) in <(String, Object)>[
      ('payload', payload),
      ('controller', source),
      ('value', value),
      ('scope', scope),
      ('logger', logger),
      ('manager', manager),
      ('token', token),
    ]) {
      _watch(kind, object);
    }
    await Future.wait([
      for (var index = 0; index < 64; index++)
        _submit(manager, _Action(() => Future<int>.value(payload[0]))),
    ]);
    final retried = _Retry(payload);
    _watch('event', retried);
    await manager.enqueue(retried);
    if (retried.attempts != 2) throw StateError('Retry did not settle');

    final cancelled = Completer<Object?>();
    final started = Completer<void>();
    final event = _Action(() {
      started.complete();
      return cancelled.future;
    }, token: token);
    _watch('event', event);
    final logical = Future<Object?>.value(manager.enqueue(event));
    await started.future;
    token.cancel();
    cancelled.completeError(StateError('late cancelled failure'));
    await logical;

    final timedOut = Completer<Object?>();
    await manager.enqueue(
      _Action(
        () => timedOut.future,
        limit: Duration.zero,
      ),
    );
    timedOut.complete(payload[0]);

    final stream = StreamController<_Action>(sync: true);
    _watch('stream', stream);
    manager.addEventStream(stream.stream);
    stream
      ..add(_Action(() => payload[0]))
      ..add(_Action(() => payload[1]));
    await stream.close();
    await manager.disposeAsync();
    if (manager.ownedAdmissionCount != 0 ||
        manager.ownedTokenCount != 0 ||
        manager.ownedStreamCount != 0 ||
        manager.activeEventCount != 0 ||
        manager.physicalActionCount != 0 ||
        manager.queueLength != 0 ||
        logger.trackedEventCount != 0) {
      throw StateError('Disposed manager retained operations');
    }
    logger.dispose();
    if (logger.eventCount != 0) {
      throw StateError('Disposed logger retained history');
    }
    source.dispose();
    value.dispose();
  }

  Future<Object?> _submit(EventManager<void> manager, _Action action) {
    _watch('event', action);
    return Future<Object?>.value(manager.enqueue(action));
  }
}

class _DiscardOutput extends LogOutput {
  @override
  void writeEntry(LogEntry entry) {}
  @override
  void writeGroup(LogGroup group, List<LogEntry> entries) {}
  @override
  Future<void> flush() async {}
}

class _Action extends BaseEvent<void> {
  _Action(this.action, {this.limit, super.token});
  final FutureOr<Object?> Function() action;
  final Duration? limit;
  @override
  Duration? get timeout => limit;
  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) => action();
}

class _Retry extends BaseEvent<void> {
  _Retry(this.payload);
  final Uint8List payload;
  int attempts = 0;
  @override
  RetryPolicy get retryPolicy => const RetryPolicy(
    maxAttempts: 1,
    backoff: RetryBackoff.constant(Duration.zero),
  );
  @override
  Future<int> buildAction(EventManager<void> manager) {
    attempts++;
    return attempts == 1
        ? Future<int>.error(StateError('retry'))
        : Future<int>.value(payload[0]);
  }
}
