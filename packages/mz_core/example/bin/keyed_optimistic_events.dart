import 'dart:async';

import 'package:mz_core/mz_core.dart';

/// Demonstrates `ExecutionMode.keyed`, `KeyConflictPolicy`, `OptimisticEvent`,
/// keyless 0-Future sync bypass, and lazy per-key `OperationTracker` recovery.
Future<void> main() async {
  final store = <String, String>{'A1': 'init', 'B1': 'init'};
  final manager = EventManager<void>(
    mode: const ExecutionMode.keyed(
      maxConcurrency: 4,
      defaultConflict: KeyConflictPolicy.supersede,
    ),
  );
  final ops = manager.operations;
  final a1Statuses = <OperationStatus>[];
  var b1Notifications = 0;
  void onA1() => a1Statuses.add(ops.statusOf('A1').status);
  void onB1() => b1Notifications++;
  ops
    ..addKeyListener('A1', onA1)
    ..addKeyListener('B1', onB1);

  try {
    // 1. Rapid supersede on A1: stale attempt fails late and is ignored.
    final staleGate = Completer<String>();
    final latestGate = Completer<String>();
    var staleRolledBack = false;

    final firstA1 = manager.enqueue(
      _CellEditEvent(
        store: store,
        cellKey: 'A1',
        nextValue: 'stale-v1',
        onCommit: () => staleGate.future,
        onRollback: () => staleRolledBack = true,
      ),
    );
    final secondA1 = manager.enqueue(
      _CellEditEvent(
        store: store,
        cellKey: 'A1',
        nextValue: 'final-v2',
        onCommit: () => latestGate.future,
      ),
    );

    // Keyless sync event runs immediately (0 Futures) while A1 is in flight.
    final syncResult = manager.enqueue(_SyncReadEvent(() => store['A1']!));
    if (syncResult is Future || syncResult != 'final-v2') {
      throw StateError('Expected 0-Future keyless sync bypass');
    }
    if (b1Notifications != 0) {
      throw StateError('Scoped listener for B1 should not fire on A1 updates');
    }

    staleGate.completeError(StateError('stale network error'));
    latestGate.complete('final-v2');
    await Future.wait([
      Future<Object?>.value(firstA1),
      Future<Object?>.value(secondA1),
    ]);
    if (staleRolledBack || store['A1'] != 'final-v2') {
      throw StateError('Superseded event must not roll back latest value');
    }

    // 2. Failure + manual retry via OperationTracker.retryKey without
    //    re-running applyOptimistic.
    var failOnce = true;
    var applyCalls = 0;
    await manager.enqueue(
      _CellEditEvent(
        store: store,
        cellKey: 'B1',
        nextValue: 'saved-b1',
        onApply: () => applyCalls++,
        onCommit: () async {
          if (failOnce) {
            failOnce = false;
            throw StateError('offline');
          }
          return 'saved-b1';
        },
      ),
    );
    if (!ops.hasErrorFor('B1') || applyCalls != 1) {
      throw StateError('Expected failed status for B1');
    }

    final recovered = await ops.retryKey('B1');
    if (recovered != 'saved-b1' ||
        store['B1'] != 'saved-b1' ||
        applyCalls != 1 ||
        ops.hasFailed) {
      throw StateError('Expected retryKey to recover without double apply');
    }

    // Standalone example output is intentional.
    // ignore: avoid_print
    print(
      'Keyed+Optimistic OK: store=$store, A1 transitions=$a1Statuses, '
      'B1 applies=$applyCalls',
    );
  } finally {
    ops
      ..removeKeyListener('A1', onA1)
      ..removeKeyListener('B1', onB1);
    await manager.disposeAsync();
  }
}

final class _SyncReadEvent extends BaseEvent<void> {
  _SyncReadEvent(this._read);

  final String Function() _read;

  @override
  String buildAction(EventManager<void> manager) => _read();
}

final class _CellEditEvent extends OptimisticEvent<void> {
  _CellEditEvent({
    required this.store,
    required this.cellKey,
    required this.nextValue,
    required this.onCommit,
    this.onApply,
    this.onRollback,
  });

  final Map<String, String> store;
  final String cellKey;
  final String nextValue;
  final FutureOr<String> Function() onCommit;
  final void Function()? onApply;
  final void Function()? onRollback;

  @override
  Object get concurrencyKey => cellKey;

  @override
  BaseEvent<void> cloneForRetry() {
    final clone = _CellEditEvent(
      store: store,
      cellKey: cellKey,
      nextValue: nextValue,
      onCommit: onCommit,
      onApply: onApply,
      onRollback: onRollback,
    );
    copyOptimisticStateTo(clone);
    return clone;
  }

  @override
  Object? applyOptimistic(EventManager<void> manager) {
    onApply?.call();
    final previous = store[cellKey];
    store[cellKey] = nextValue;
    return previous;
  }

  @override
  FutureOr<Object?> commit(EventManager<void> manager) => onCommit();

  @override
  void onConfirmed(EventManager<void> manager, Object? result) {
    if (result is String) store[cellKey] = result;
  }

  @override
  void rollback(EventManager<void> manager, Object? snapshot, BaseError error) {
    if (snapshot is String) store[cellKey] = snapshot;
    onRollback?.call();
  }
}
