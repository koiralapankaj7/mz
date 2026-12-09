import 'package:mz_core/src/events/event_engine.dart' show OverflowPolicy;
import 'package:mz_core/src/events/event_queue_pump.dart';

/// Bounds pending work while admission callbacks reenter their manager.
///
/// Acquire before constructing or attaching an admission. Release in finally
/// after queue insertion or failure. Reservations count toward pending
/// capacity; active actions do not. Drop-oldest cannot evict a reservation.
class EventAdmissionGate<E extends EventQueueWork> {
  /// Creates a gate sharing its owner's queue and overflow error type.
  EventAdmissionGate({
    required this.pump,
    required this.overflowError,
    this.maxQueueSize,
    this.overflowPolicy = OverflowPolicy.dropNewest,
  }) {
    if (maxQueueSize case final limit? when limit <= 0) {
      throw ArgumentError.value(limit, 'maxQueueSize');
    }
    if (overflowPolicy == OverflowPolicy.dropOldest) {
      pump.enableInsertionOrderTracking();
    }
  }

  /// Dispatch queue owned by this gate's manager.
  final EventQueuePump<E> pump;

  /// Maximum queued plus reserved admissions, or unbounded when `null`.
  final int? maxQueueSize;

  /// Behavior when pending capacity is exhausted.
  final OverflowPolicy overflowPolicy;

  /// Constructs the adapter's existing overflow exception.
  final Object Function(Object candidate, int pendingCount, int limit)
  overflowError;

  int _reservations = 0;

  /// Number of admissions currently running attachment callbacks.
  int get reservationCount => _reservations;

  /// Pending queue membership plus in-progress admission reservations.
  int get pendingCount => pump.queue.length + _reservations;

  /// Reserves capacity, canceling one oldest queued admission if configured.
  ///
  /// A rejected candidate is never constructed or observed. If all capacity is
  /// reserved, drop-oldest rejects the candidate. Reservations are not evicted.
  bool acquire(Object candidate) {
    if (pump.isClosed) return false;
    if (maxQueueSize case final limit? when pendingCount >= limit) {
      switch (overflowPolicy) {
        case OverflowPolicy.dropNewest:
          return false;
        case OverflowPolicy.error:
          Error.throwWithStackTrace(
            overflowError(candidate, pendingCount, limit),
            StackTrace.current,
          );
        case OverflowPolicy.dropOldest:
          if (pump.queue.isEmpty) return false;
          final oldest = pump.removeOldest();
          _reservations++;
          Object? failure;
          StackTrace? failureStack;
          try {
            oldest.setQueued(value: false);
          } on Object catch (error, stackTrace) {
            failure = error;
            failureStack = stackTrace;
          }
          try {
            oldest.cancelQueued('Dropped due to queue overflow');
          } on Object catch (error, stackTrace) {
            failure ??= error;
            failureStack ??= stackTrace;
          }
          if (failure case final error?) {
            release();
            Error.throwWithStackTrace(error, failureStack!);
          }
          if (pump.isClosed) {
            release();
            return false;
          }
          return true;
      }
    }
    _reservations++;
    return true;
  }

  /// Releases one acquired reservation after queue insertion or failure.
  void release() {
    if (_reservations == 0) {
      throw StateError('No event admission reservation to release');
    }
    _reservations--;
  }
}
