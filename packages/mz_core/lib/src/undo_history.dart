/// @docImport 'events/event_engine.dart';
library;

import 'dart:async';
import 'dart:collection';

import 'package:meta/meta.dart';
import 'package:mz_core/src/scheduling/event_turn.dart';

/// A bounded undo/redo history store whose entries move between stacks only
/// after their undo or redo action succeeds.
///
/// Callers supply the undo and redo actions. Failed actions leave their entry
/// on its original stack. Overlapping history operations throw a [StateError].
/// Clearing during an awaited action invalidates its pending transfer so late
/// completion cannot restore stale history. The running action itself cannot
/// be canceled; its owner coordinates external state changes.
///
/// ```dart
/// final history = UndoHistoryStore<String>(maxEntries: 50);
/// history.record('edit-1');
/// await history.undo((entry) => revertChange(entry));
/// await history.redo((entry) => applyChange(entry));
/// ```
///
/// See also:
///
/// * [UndoRedoManager], which integrates undo/redo directly with
///   [EventManager] and [UndoableEvent].
class UndoHistoryStore<E> {
  /// Creates a history store with positive [maxEntries], [maxBatchSize], and
  /// [turnBudget] bounds.
  ///
  /// [maxEntries] defaults to `100`, [maxBatchSize] defaults to `50`, and
  /// [turnBudget] defaults to 2 milliseconds. Throws [ArgumentError] if any
  /// bound is not positive.
  UndoHistoryStore({
    this.maxEntries = 100,
    this.maxBatchSize = 50,
    this.turnBudget = const Duration(milliseconds: 2),
    void Function()? onChanged,
    this.turnScheduler,
  }) : _onChanged = onChanged {
    if (maxEntries <= 0) {
      throw ArgumentError.value(maxEntries, 'maxEntries', 'Must be positive');
    }
    if (maxBatchSize <= 0) {
      throw ArgumentError.value(maxBatchSize, 'maxBatchSize');
    }
    if (turnBudget <= Duration.zero) {
      throw ArgumentError.value(turnBudget, 'turnBudget');
    }
  }

  /// Maximum number of retained entries across both stacks.
  ///
  /// Defaults to `100`.
  final int maxEntries;

  /// Maximum successful callbacks before yielding to the platform event loop.
  ///
  /// Defaults to `50`.
  final int maxBatchSize;

  /// Elapsed budget checked between callbacks; a callback cannot be preempted.
  ///
  /// Defaults to 2 milliseconds. This provides fairness, not a delivered
  /// frame-rate guarantee.
  final Duration turnBudget;

  /// Optional deferred event-turn scheduler for deterministic testing.
  final void Function() Function(void Function())? turnScheduler;
  void Function()? _cancelTurn;
  Completer<void>? _turnCompleter;
  void Function()? _onChanged;
  final _undo = ListQueue<E>();
  final _redo = ListQueue<E>();
  Stopwatch? _turnClock;
  late final int _turnBudgetMicros = turnBudget.inMicroseconds;
  static final Future<int> _rootFutureZero = Zone.root.run(
    () => (Completer<int>.sync()..complete(0)).future,
  );
  static final Future<int> _rootFutureOne = Zone.root.run(
    () => (Completer<int>.sync()..complete(1)).future,
  );

  int _revision = 0;
  int _redoRevision = 0;
  bool _busy = false;
  bool _recording = false;
  bool _disposed = false;

  /// Whether a callback is currently awaited.
  bool get isBusy => _busy;

  /// Whether this history has released its entries and observer.
  bool get isDisposed => _disposed;

  /// Whether any undo entry is available.
  bool get canUndo => _undo.isNotEmpty;

  /// Whether any redo entry is available.
  bool get canRedo => _redo.isNotEmpty;

  /// Number of undo entries.
  int get undoCount => _undo.length;

  /// Number of redo entries.
  int get redoCount => _redo.length;

  /// Most recent undo entry, or `null` for empty history.
  E? get lastUndo => _undo.isEmpty ? null : _undo.last;

  /// Most recent redo entry, or `null` for empty history.
  E? get lastRedo => _redo.isEmpty ? null : _redo.last;

  /// Snapshot of undo entries, oldest first.
  List<E> get undoEntries => _undo.toList();

  /// Returns whether any entry in the undo stack satisfies [test] without
  /// allocating a snapshot copy.
  @internal
  bool anyUndo(bool Function(E entry) test) {
    for (final entry in _undo) {
      if (test(entry)) return true;
    }
    return false;
  }

  /// Snapshot of redo entries, oldest first.
  List<E> get redoEntries => _redo.toList();

  void _checkOpen() {
    if (_disposed) throw StateError('UndoHistoryStore is disposed');
  }

  /// Records an entry and clears redo history.
  ///
  /// [merge] may replace the most recent entry. Returning `null` keeps separate
  /// entries. A throwing merge leaves history unchanged. Recording during an
  /// awaited action and reentrant recording are rejected.
  void record(E entry, {E? Function(E previous, E next)? merge}) {
    _checkOpen();
    if (_recording || _busy) {
      throw StateError('UndoHistoryStore already has an active operation');
    }
    final revision = _revision;
    final redoRevision = _redoRevision;
    E? merged;
    _recording = true;
    try {
      if (_undo.isNotEmpty && merge != null) {
        merged = merge(_undo.last, entry);
      }
      _checkOpen();
      if (_revision != revision || _redoRevision != redoRevision) {
        throw StateError('UndoHistoryStore changed during merge');
      }
      _revision++;
      if (_redo.isNotEmpty) _redo.clear();
      if (merged != null) {
        _undo.removeLast();
      } else if (_undo.length == maxEntries) {
        _undo.removeFirst();
      }
      _undo.addLast(merged ?? entry);
    } finally {
      _recording = false;
    }
    _onChanged?.call();
  }

  /// Runs [action] for up to [count] undo entries.
  ///
  /// Returns the number of callbacks that succeeded. If history is changed or
  /// disposed during a callback, that callback counts but its transfer is
  /// discarded and the batch stops. Negative counts fail with [ArgumentError].
  Future<int> undo(FutureOr<void> Function(E entry) action, {int count = 1}) =>
      _move(_undo, _redo, action, count);

  /// Runs [action] for up to [count] redo entries.
  ///
  /// The ownership and failure rules are the same as [undo].
  Future<int> redo(FutureOr<void> Function(E entry) action, {int count = 1}) =>
      _move(_redo, _undo, action, count);

  Future<int> _move(
    ListQueue<E> source,
    ListQueue<E> destination,
    FutureOr<void> Function(E entry) action,
    int count,
  ) {
    if (_disposed) {
      return Future<int>.error(StateError('UndoHistoryStore is disposed'));
    }
    if (count < 0) {
      return Future<int>.error(
        ArgumentError.value(count, 'count', 'Must be nonnegative'),
      );
    }
    if (_busy || _recording) {
      return Future<int>.error(
        StateError('UndoHistoryStore already has an active operation'),
      );
    }
    if (count == 0 || source.isEmpty) {
      return identical(Zone.current, Zone.root)
          ? _rootFutureZero
          : Future<int>.value(0);
    }

    _busy = true;
    if (count == 1) {
      final revision = _revision;
      final redoRevision = _redoRevision;
      final entry = source.last;
      Object? failure;
      StackTrace? failureStack;
      var changed = false;
      try {
        final result = action(entry);
        if (result is Future<void>) {
          return _continueMoveAsync(
            source: source,
            destination: destination,
            action: action,
            count: 1,
            pending: result,
            entry: entry,
            revision: revision,
            redoRevision: redoRevision,
            completed: 0,
            batchSize: 0,
            changed: false,
            turnClock: null,
          );
        }
        if (!_disposed && revision == _revision) {
          if (identical(source, _redo) && redoRevision != _redoRevision) {
            destination.addLast(entry);
            changed = true;
          } else {
            source.removeLast();
            if (redoRevision == _redoRevision) destination.addLast(entry);
            changed = true;
          }
        }
      } on Object catch (error, stack) {
        failure = error;
        failureStack = stack;
      }
      _busy = false;
      if (changed && !_disposed && _onChanged != null) {
        _notifyChangedIsolated(hasActionFailure: failure != null);
      }
      if (failure case final error?) {
        return Future<int>.error(error, failureStack);
      }
      return identical(Zone.current, Zone.root)
          ? _rootFutureOne
          : Future<int>.value(1);
    }

    var completed = 0;
    var batchSize = 0;
    var changed = false;
    final needsClock = count > 1 && source.length > 1;
    Stopwatch? turnClock;
    if (needsClock) {
      turnClock = (_turnClock ??= Stopwatch())
        ..reset()
        ..start();
    }
    Object? failure;
    StackTrace? failureStack;
    try {
      while (completed < count && source.isNotEmpty && !_disposed) {
        final revision = _revision;
        final redoRevision = _redoRevision;
        final entry = source.last;
        final result = action(entry);
        if (result is Future<void>) {
          return _continueMoveAsync(
            source: source,
            destination: destination,
            action: action,
            count: count,
            pending: result,
            entry: entry,
            revision: revision,
            redoRevision: redoRevision,
            completed: completed,
            batchSize: batchSize,
            changed: changed,
            turnClock: turnClock,
          );
        }
        completed++;
        if (_disposed || revision != _revision) break;
        if (identical(source, _redo) && redoRevision != _redoRevision) {
          // clearRedo dropped the entry; its completed redo stays undoable.
          destination.addLast(entry);
          changed = true;
          break;
        }
        source.removeLast();
        if (redoRevision == _redoRevision) destination.addLast(entry);
        changed = true;
        if (redoRevision != _redoRevision) break;
        batchSize++;
        if (completed < count &&
            source.isNotEmpty &&
            (batchSize >= maxBatchSize ||
                (turnClock != null &&
                    turnClock.elapsedMicroseconds >= _turnBudgetMicros))) {
          return _yieldAndContinueAsync(
            source: source,
            destination: destination,
            action: action,
            count: count,
            revision: revision,
            redoRevision: redoRevision,
            completed: completed,
            changed: changed,
            turnClock: turnClock,
          );
        }
      }
    } on Object catch (error, stack) {
      failure = error;
      failureStack = stack;
    }
    turnClock?.stop();
    _busy = false;
    if (changed && !_disposed) {
      _notifyChangedIsolated(hasActionFailure: failure != null);
    }
    if (failure case final error?) {
      return Future<int>.error(error, failureStack);
    }
    if (identical(Zone.current, Zone.root)) {
      if (completed == 1) return _rootFutureOne;
      if (completed == 0) return _rootFutureZero;
    }
    return Future<int>.value(completed);
  }

  Future<int> _continueMoveAsync({
    required ListQueue<E> source,
    required ListQueue<E> destination,
    required FutureOr<void> Function(E entry) action,
    required int count,
    required Future<void> pending,
    required E entry,
    required int revision,
    required int redoRevision,
    required int completed,
    required int batchSize,
    required bool changed,
    required Stopwatch? turnClock,
  }) async {
    var done = completed;
    var batch = batchSize;
    var didChange = changed;
    var clock = turnClock;
    Object? failure;
    StackTrace? failureStack;
    try {
      await pending;
      done++;
      var stop = _disposed || revision != _revision;
      if (!stop) {
        if (identical(source, _redo) && redoRevision != _redoRevision) {
          destination.addLast(entry);
          didChange = true;
          stop = true;
        } else {
          source.removeLast();
          if (redoRevision == _redoRevision) destination.addLast(entry);
          didChange = true;
          if (redoRevision != _redoRevision) {
            stop = true;
          } else {
            batch++;
            if (done < count &&
                source.isNotEmpty &&
                (batch >= maxBatchSize ||
                    (clock != null &&
                        clock.elapsedMicroseconds >= _turnBudgetMicros))) {
              await _yieldTurn();
              if (_disposed ||
                  revision != _revision ||
                  redoRevision != _redoRevision) {
                stop = true;
              } else {
                batch = 0;
                clock?.reset();
              }
            }
          }
        }
      }
      if (!stop) {
        if (done < count && source.isNotEmpty && clock == null) {
          clock = (_turnClock ??= Stopwatch())
            ..reset()
            ..start();
        }
        while (done < count && source.isNotEmpty && !_disposed) {
          final rev = _revision;
          final redoRev = _redoRevision;
          final nextEntry = source.last;
          await action(nextEntry);
          done++;
          if (_disposed || rev != _revision) break;
          if (identical(source, _redo) && redoRev != _redoRevision) {
            destination.addLast(nextEntry);
            didChange = true;
            break;
          }
          source.removeLast();
          if (redoRev == _redoRevision) destination.addLast(nextEntry);
          didChange = true;
          if (redoRev != _redoRevision) break;
          batch++;
          if (done < count &&
              source.isNotEmpty &&
              (batch >= maxBatchSize ||
                  (clock != null &&
                      clock.elapsedMicroseconds >= _turnBudgetMicros))) {
            await _yieldTurn();
            if (_disposed || rev != _revision || redoRev != _redoRevision) {
              break;
            }
            batch = 0;
            clock?.reset();
          }
        }
      }
    } on Object catch (error, stack) {
      failure = error;
      failureStack = stack;
    } finally {
      clock?.stop();
      _busy = false;
      if (didChange && !_disposed) {
        _notifyChangedIsolated(hasActionFailure: failure != null);
      }
    }
    if (failure case final error?) {
      Error.throwWithStackTrace(error, failureStack!);
    }
    return done;
  }

  Future<int> _yieldAndContinueAsync({
    required ListQueue<E> source,
    required ListQueue<E> destination,
    required FutureOr<void> Function(E entry) action,
    required int count,
    required int revision,
    required int redoRevision,
    required int completed,
    required bool changed,
    required Stopwatch? turnClock,
  }) async {
    var done = completed;
    var batch = 0;
    var didChange = changed;
    final clock = turnClock;
    Object? failure;
    StackTrace? failureStack;
    try {
      await _yieldTurn();
      if (!_disposed &&
          revision == _revision &&
          redoRevision == _redoRevision) {
        clock?.reset();
        while (done < count && source.isNotEmpty && !_disposed) {
          final rev = _revision;
          final redoRev = _redoRevision;
          final nextEntry = source.last;
          final res = action(nextEntry);
          if (res is Future<void>) await res;
          done++;
          if (_disposed || rev != _revision) break;
          if (identical(source, _redo) && redoRev != _redoRevision) {
            destination.addLast(nextEntry);
            didChange = true;
            break;
          }
          source.removeLast();
          if (redoRev == _redoRevision) destination.addLast(nextEntry);
          didChange = true;
          if (redoRev != _redoRevision) break;
          batch++;
          if (done < count &&
              source.isNotEmpty &&
              (batch >= maxBatchSize ||
                  (clock != null &&
                      clock.elapsedMicroseconds >= _turnBudgetMicros))) {
            await _yieldTurn();
            if (_disposed || rev != _revision || redoRev != _redoRevision) {
              break;
            }
            batch = 0;
            clock?.reset();
          }
        }
      }
    } on Object catch (error, stack) {
      failure = error;
      failureStack = stack;
    } finally {
      clock?.stop();
      _busy = false;
      if (didChange && !_disposed) {
        _notifyChangedIsolated(hasActionFailure: failure != null);
      }
    }
    if (failure case final error?) {
      Error.throwWithStackTrace(error, failureStack!);
    }
    return done;
  }

  void _notifyChangedIsolated({required bool hasActionFailure}) {
    final onChanged = _onChanged;
    if (onChanged == null || _disposed) return;
    try {
      onChanged();
    } on Object catch (error, stack) {
      if (!hasActionFailure) {
        Zone.current.handleUncaughtError(error, stack);
      }
    }
  }

  Future<void> _yieldTurn() {
    final completer = Completer<void>();
    _turnCompleter = completer;
    var settled = false;
    final void Function() cancel;
    try {
      cancel = (turnScheduler ?? scheduleEventTurn)(() {
        settled = true;
        if (identical(_turnCompleter, completer)) {
          _cancelTurn = null;
          _turnCompleter = null;
        }
        if (!completer.isCompleted) completer.complete();
      });
    } on Object {
      if (identical(_turnCompleter, completer)) {
        _cancelTurn = null;
        _turnCompleter = null;
      }
      rethrow;
    }
    if (!settled && identical(_turnCompleter, completer)) {
      _cancelTurn = cancel;
    }
    return completer.future;
  }

  void _cancelPendingTurn() {
    final cancel = _cancelTurn;
    final completer = _turnCompleter;
    _cancelTurn = null;
    _turnCompleter = null;
    try {
      cancel?.call();
    } finally {
      if (completer != null && !completer.isCompleted) {
        completer.complete();
      }
    }
  }

  /// Clears both stacks and invalidates any pending transfer.
  void clear() {
    if (_disposed) return;
    _revision++;
    _cancelPendingTurn();
    final changed = _undo.isNotEmpty || _redo.isNotEmpty;
    _undo.clear();
    _redo.clear();
    if (changed) _onChanged?.call();
  }

  /// Clears redo history, including a transfer pending from an awaited undo.
  ///
  /// A redo action in progress still completes: its entry moves to the undo
  /// stack and the remaining requested redos stop.
  void clearRedo() {
    if (_disposed) return;
    _redoRevision++;
    _cancelPendingTurn();
    final changed = _redo.isNotEmpty;
    _redo.clear();
    if (changed) _onChanged?.call();
  }

  /// Releases entries and the observer without canceling caller-owned actions.
  ///
  /// Idempotent. Pending callbacks cannot restore entries or notify observers.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _revision++;
    _cancelPendingTurn();
    _undo.clear();
    _redo.clear();
    _onChanged = null;
  }
}
