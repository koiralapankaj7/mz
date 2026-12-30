/// Shares with the engine how an event is accepted and run: `_accept`,
/// `_EventRun` and `_QueuedEvent`.
part of 'event_engine.dart';

/// {@template mz_core.OptimisticEvent}
/// An event that shows values before the server has stored them.
///
/// It names the [values] to save, how to [read] and [show] the value of a key,
/// and the call that stores them ([commit]). What to show from then on, and
/// which keys to mark as saving or failed, follows from the [ledger], whatever
/// order the replies arrive in:
///
/// | When | What happens |
/// |---|---|
/// | The event is added to a manager | [show] gets the [values] |
/// | [commit] returns, at any time | [show], then [onConfirmed] |
/// | It throws and is not retried ([retryPolicy]) | [show], then [onFailed] |
/// | It takes longer than [timeout] | the same; a late reply still counts |
/// | [show] throws for the [values] | nothing is sent, then [onFailed] |
/// | The event is canceled | [show], then [onFailed] |
/// | A newer event takes its place ([replaces]) | [show] |
/// | The manager is disposed | nothing |
///
/// Writes that share a scope of the [ledger] are sent one after the other, in
/// the order the events were added, in every [ExecutionMode] and whatever their
/// [priority]. An event that waits for that holds up no other work. In a
/// [Keyed] manager an event without a [concurrencyKey] has a key of its own.
///
/// A [BatchEvent] that its [retryPolicy] runs again keeps its place: its writes
/// go before those of events that were added later and have not started.
///
/// Of two calls that run at once, after a timeout or when an event took the
/// place of one that was on its way, only the server knows which it handles
/// last.
///
/// Adding a failed event again, as [BaseError.onRetry] and
/// [OperationTracker.retryKey] do, writes the values that still show as failed,
/// and so does a [BatchEvent] that runs it again. What a later event has
/// written stays. It is canceled when there are none.
///
/// ## Example
///
/// ```dart
/// class RenameItem extends OptimisticEvent<void, String, String> {
///   RenameItem(this.names, this.ledger, this.id, this.name);
///
///   final Map<String, String> names;
///   @override
///   final OptimisticLedger<String, String> ledger;
///   final String id;
///   final String name;
///
///   @override
///   Map<String, String> get values => {id: name};
///
///   @override
///   String read(String key) => names[key]!;
///
///   @override
///   void show(Map<String, String> values) => names.addAll(values);
///
///   @override
///   Future<void> commit(
///     EventManager<void> manager,
///     OptimisticWrite<String, String> write,
///   ) async {
///     // Send write.values to the server.
///   }
/// }
/// ```
///
/// See also:
///
/// * [OptimisticLedger], the record of what is under way and what has failed.
/// * [OperationTracker], which tells how the operation of a key fares.
/// * [BatchEvent], which saves the values of several events as one step.
/// {@endtemplate}
abstract class OptimisticEvent<T, K, V> extends BaseEvent<T> {
  /// Creates an optimistic event with optional debugging key and cancellation
  /// token.
  OptimisticEvent({super.debugKey, super.token});

  /// What this event failed to save the last time, which it is to make good
  /// when it is added again. The reply to it can still come.
  OptimisticWrite<K, V>? _failedWrite;

  /// Whether the last admission of this event left nothing to make good: its
  /// values were stored, or it was given up without a failure.
  bool _isSettled = false;

  @override
  bool get _needsAdmission => true;

  /// The [ledger] says what a save waits for, so without a key it waits for
  /// nothing else.
  @override
  Object? get keylessLane => this;

  /// The record of the values this event writes. All events that write them
  /// share it, and run in one manager.
  OptimisticLedger<K, V> get ledger;

  /// What to save.
  Map<K, V> get values;

  /// The value the application holds for [key] now.
  V read(K key);

  /// Puts [values] on screen.
  ///
  /// They hold every key whose value or mark may have changed. The value can be
  /// the one that is shown already.
  @protected
  void show(Map<K, V> values);

  /// Stores the values of [write].
  ///
  /// Returning means that the server has stored them, also when the event was
  /// canceled in the meantime. Throw when it has not.
  @protected
  FutureOr<Object?> commit(
    EventManager<T> manager,
    OptimisticWrite<K, V> write,
  );

  /// What [result] says about whole scopes of the [ledger]: for each of them,
  /// what reads the value of a key from it.
  ///
  /// Override it when the server returns the new state, such as the saved row.
  @protected
  Map<Object?, V Function(K key)> returned(Object? result) => const {};

  /// Shows what [reply] changed, with the [result] of [commit] at hand.
  ///
  /// Override it to take over what [result] holds besides the values of the
  /// [ledger], for the `newestScopes` of [reply].
  @protected
  void showReply(OptimisticReply<K, V> reply, Object? result) =>
      show(reply.shown);

  /// Shows [values] after a save that failed or was canceled.
  ///
  /// Override it to know which change of what is shown is due to that. It is
  /// not called when a newer event took the place of this one. After a timeout
  /// or a cancel it is called again when the late answer is that the values
  /// were refused, whether or not a newer event took the place of this one.
  @protected
  void showRefused(Map<K, V> values) => show(values);

  /// Whether a value that the server refused stays on screen, marked, instead
  /// of going back to the confirmed one.
  ///
  /// [OperationTracker.dismissKey] and [OptimisticLedger.revert] show the
  /// confirmed one after all.
  bool get keepsFailure => false;

  /// The save that this event failed with the last time, as long as one of the
  /// refused values is still there: neither taken back nor stored or replaced
  /// since.
  @protected
  OptimisticWrite<K, V>? get refusedWrite => switch (_failedWrite) {
    final write? when write.isRefused => write,
    _ => null,
  };

  bool _marks(K key, OptimisticWrite<K, V> write) =>
      _refuses(key, write) &&
      switch (ledger[key]!.failure) {
        final failure? => failure.sequence <= write.sequence,
        null => false,
      };

  /// Whether the refused value of [write] for [key] was neither taken back nor
  /// replaced since.
  bool _refuses(K key, OptimisticWrite<K, V> write) =>
      ledger[key]?.failedWrites.contains(write) ?? false;

  void _takeBack(OptimisticWrite<K, V> write, EventManager<T> manager) {
    final refused = [
      for (final key in write.values.keys)
        if (_refuses(key, write)) key,
    ];
    final unmarked = {
      for (final key in refused)
        if (!_marks(key, write)) key: ledger[key]!.shown,
    };
    _changing(manager, refused, () {
      final values =
          {
            for (final key in refused) ...ledger.revert(key, only: write),
          }..removeWhere(
            (key, value) =>
                unmarked.containsKey(key) && identical(unmarked[key], value),
          );
      if (values.isNotEmpty) showRefused(values);
    });
  }

  /// What to save when this event is added again after its save failed.
  ///
  /// [failed] holds its values that still show as failed. Override this when
  /// one of them has others in it that may have changed since, such as a row
  /// that has its cells.
  @protected
  Map<K, V> valuesForRetry(Map<K, V> failed) => failed;

  /// Whether [write], which is what this event saves now, decides about the
  /// value of [key].
  ///
  /// With [KeyConflictPolicy.supersede] it takes the place of an earlier write
  /// that has not been stored when that is so for every key of that write.
  @protected
  bool replaces(OptimisticWrite<K, V> write, K key) =>
      write.values.containsKey(key);

  /// Called when the values were stored, unless a newer event took the place of
  /// this one. After a timeout or a cancel that can be later than [onFailed].
  @protected
  void onConfirmed(EventManager<T> manager, Object? result) {}

  /// Called when the event failed for good, timed out or was canceled, unless a
  /// newer event took its place.
  @protected
  void onFailed(EventManager<T> manager, BaseError error) {}

  KeyConflictPolicy _policyIn(EventManager<T> manager) =>
      conflictPolicy ??
      switch (manager.mode) {
        Keyed(:final defaultConflict) => defaultConflict,
        _ => KeyConflictPolicy.queue,
      };

  /// What to save now.
  Map<K, V> get _toSave => switch (_failedWrite) {
    final failed? => valuesForRetry(ledger.failedValuesOf(failed)),
    null => values,
  };

  /// Whether [KeyConflictPolicy.drop] keeps this event out of [manager].
  bool _isRefusedBy(EventManager<T> manager) {
    if (_policyIn(manager) != KeyConflictPolicy.drop) return false;
    final key = concurrencyKey;
    if (key != null) {
      final pumpKey = manager._effectivePumpKeyForSave(ledger, key);
      if (manager._pump.hasKey(pumpKey) ||
          manager._hasPreDetachWaiter(ledger, key)) {
        return true;
      }
    }
    try {
      return _toSave.keys.any((key) => ledger[key]?.isPending ?? false);
    } on Object {
      // It is accepted, and fails with this when it begins.
      return false;
    }
  }

  void _changing(
    EventManager<T> manager,
    Iterable<K> keys,
    void Function() change,
  ) {
    if (manager._isLedgerDetached(ledger)) {
      change();
      return;
    }
    switch (manager._operations) {
      case final operations?:
        operations.changeLedger(ledger, keys, change);
      case null:
        change();
    }
  }

  @override
  BaseEvent<T> _forRetry() {
    final next = cloneForRetry();
    if (next is OptimisticEvent<T, K, V>) {
      next
        .._failedWrite = _failedWrite
        .._isSettled = _isSettled;
    }
    return next;
  }

  @override
  _OptimisticSave<T, K, V> _accept(
    _QueuedEvent<T, BaseEvent<T>> admission,
    EventManager<T> manager,
  ) => _OptimisticSave<T, K, V>(this, admission, manager);

  @override
  FutureOr<Object?> buildAction(EventManager<T> manager) {
    final admission = _currentAdmissionOwner;
    if (admission is! _QueuedEvent<T, BaseEvent<T>>) {
      throw StateError('A save only runs when it is added to a manager');
    }
    return (admission._run! as _OptimisticSave<T, K, V>).commit();
  }
}

/// One admission of an [OptimisticEvent], and the reply to its call.
class _OptimisticSave<T, K, V> implements _EventRun<T> {
  _OptimisticSave(this._event, this._admission, this._manager);

  final OptimisticEvent<T, K, V> _event;
  final _QueuedEvent<T, BaseEvent<T>> _admission;
  final EventManager<T> _manager;

  /// `null` when there was nothing to write.
  OptimisticWrite<K, V>? _write;

  /// The failed write that [_write] is to make good.
  OptimisticWrite<K, V>? _failed;
  bool _isCalling = false;
  bool _hasEnded = false;
  Object? _result;

  /// The events that go before this one although they were accepted later.
  final _overtakenBy = <_QueuedEvent<T, BaseEvent<T>>>[];

  /// Why the values were not stored, once it has ended without a reply.
  late BaseError _error;

  /// What code of the application threw when the values were to be shown. The
  /// event then fails as when its call does, but nothing is sent.
  AsyncError? _showError;

  OptimisticLedger<K, V> get _ledger => _event.ledger;

  @override
  void begin() {
    assert(
      _isOnlyManagerOf(_ledger),
      'The events of an OptimisticLedger must all run in the same manager',
    );
    if (_admission.batch != null && _event._isRefusedBy(_manager)) {
      return _giveUp('Dropped for the event under way');
    }
    try {
      if (!_show()) return _giveUp('Nothing left to save');
    } on Object catch (error, stackTrace) {
      final showError = _showError = AsyncError(error, stackTrace);
      if (_write case final write?) _failUnshown(write, showError);
      return;
    }
    final write = _write!;
    _overtake();
    if (_event._policyIn(_manager) != KeyConflictPolicy.supersede) return;
    _manager._supersede([
      for (final scope in write.scopes)
        for (final earlier in _ledger.pendingBefore(write, scope: scope))
          if (earlier.values.keys.every((key) => _event.replaces(write, key)))
            ?_admissionOf(earlier),
    ], incomingToken: _event.token);
  }

  /// Records what to save and shows it. Returns whether there is anything.
  bool _show() {
    // It has failed before that, and is only now tried again because of it.
    if (_admission.isAgain && _event._isSettled) return false;
    _failed = _event._failedWrite;
    final values = _event._toSave;
    if (values.isEmpty) return false;
    _event._changing(_manager, values.keys, () {
      final write = _write = _ledger.begin(
        values,
        before: {for (final key in values.keys) key: _event.read(key)},
        keepsFailure: _event.keepsFailure,
        tag: _event,
      );
      _event.show(write.values);
    });
    return true;
  }

  /// Marks the values of [write] as failed. They are not kept on screen, as
  /// they never got there.
  void _failUnshown(OptimisticWrite<K, V> write, AsyncError error) {
    _event._changing(_manager, write.values.keys, () {
      final before = _ledger.abandon(write);
      final unshown = _write = _ledger.begin(
        {for (final key in before.keys) key: write.values[key] as V},
        before: before,
        tag: _event,
      );
      final failure = BaseError(asyncError: error, debugKey: _event.debugKey);
      final shown = _ledger.fail(unshown, failure, isOpen: true);
      _report(() => _event.show(shown));
    });
  }

  void _giveUp(String reason) => _admission.terminate(
    _manager,
    state: _admission.cancelState(reason: reason, retriable: false),
  );

  /// Whether there was something to save.
  bool get _isSave => _write != null || _showError != null;

  static final _managers = Expando<EventManager<dynamic>>();

  bool _isOnlyManagerOf(OptimisticLedger<K, V> ledger) {
    final manager = _managers[ledger];
    if (manager == null || manager._closed) _managers[ledger] = _manager;
    return identical(_managers[ledger], _manager);
  }

  /// The admission that [write] waits in or runs in, if it was made by an
  /// event.
  static _QueuedEvent<T, BaseEvent<T>>? _admissionOf<T>(
    OptimisticWrite<Object?, Object?> write,
  ) => switch (write.tag) {
    OptimisticEvent<T, Object?, Object?>(
      _currentAdmissionOwner: final _QueuedEvent<T, BaseEvent<T>> admission,
    ) =>
      admission,
    _ => null,
  };

  /// The nearest event before this one in each scope of what it writes. It
  /// comes after the others there itself.
  Iterable<_QueuedEvent<T, BaseEvent<T>>> get _before sync* {
    final write = _write;
    if (write?.status != OptimisticWriteStatus.pending) return;
    yield* _overtakenBy.where((other) => !other.isTerminated);
    for (final scope in [...write!.scopes]) {
      for (final other in _othersBefore(write, scope)) {
        if (!other.precedes(_admission) && !other.isRunning) continue;
        yield other;
        break;
      }
    }
  }

  Iterable<_QueuedEvent<T, BaseEvent<T>>> _othersBefore(
    OptimisticWrite<K, V> write,
    Object? scope,
  ) => _ledger.pendingBefore(write, scope: scope).map(_admissionOf<T>).nonNulls;

  /// Lets this go first where a later event has not started: a batch that runs
  /// again keeps its place, but makes new writes.
  void _overtake() {
    final write = _write!;
    for (final scope in write.scopes) {
      for (final other in _othersBefore(write, scope)) {
        if (other.precedes(_admission)) break;
        if (other._run case final _OptimisticSave<T, Object?, Object?> save
            when !other.isRunning) {
          save._overtakenBy.add(_admission);
        }
      }
    }
  }

  @override
  Future<void>? get turn => _before
      .where((other) => !identical(other.outermost, _admission.outermost))
      .firstOrNull
      ?.waitFor(_admission);

  @override
  FutureOr<Object?> inTurn(FutureOr<Object?> Function() action) =>
      _before.isEmpty ? action() : _afterOthers(action);

  Future<Object?> _afterOthers(FutureOr<Object?> Function() action) async {
    for (
      var other = _before.firstOrNull;
      other != null;
      other = _before.firstOrNull
    ) {
      await other.whenEnded;
    }
    // Its batch is about to end, and cancels what has not started.
    if (_admission.batch?.isStopped ?? false) return null;
    return action();
  }

  FutureOr<Object?> commit() {
    if (_showError case AsyncError(:final error, :final stackTrace)) {
      Error.throwWithStackTrace(error, stackTrace);
    }
    _isCalling = true;
    final FutureOr<Object?> reply;
    try {
      reply = _event.commit(_manager, _write!);
    } on Object {
      _isCalling = false;
      rethrow;
    }
    if (reply is! Future<Object?>) {
      _stored(reply);
      return reply;
    }
    return reply.then(
      (result) {
        _stored(result);
        return result;
      },
      onError: (Object error, StackTrace stackTrace) {
        _refused(error, stackTrace);
        Error.throwWithStackTrace(error, stackTrace);
      },
    );
  }

  void _stored(Object? result) {
    _isCalling = false;
    final write = _write!;
    if (_manager._closed || !write.isOpen) return;
    _result = result;
    var returned = <Object?, V Function(K key)>{};
    _report(() => returned = _event.returned(result));
    final keys = {
      ...write.values.keys,
      for (final scope in returned.keys)
        for (final record in _ledger.recordsIn(scope)) record.key,
    };
    _event._changing(_manager, keys, () {
      OptimisticReply<K, V>? reply;
      _report(() => reply = _ledger.succeed(write, returned: returned));
      // The values are stored, whatever is wrong with the state that came back.
      final known = reply ?? _ledger.succeed(write);
      _report(() => _event.showReply(known, result));
    });
    if (_hasEnded) _report(ended);
  }

  void _refused(Object error, StackTrace stackTrace) {
    _isCalling = false;
    // Until it has ended, the engine decides whether to try again.
    if (!_hasEnded || _manager._closed) return;
    final write = _write!;
    _event._changing(_manager, write.values.keys, () {
      _report(() {
        final failure = _event.buildError(error, stackTrace, _manager);
        _event.showRefused(_ledger.fail(write, failure));
      });
    });
  }

  /// Runs code of the application whose failure says nothing about the save.
  static void _report(void Function() callback) {
    try {
      callback();
    } on Object catch (error, stackTrace) {
      Zone.current.handleUncaughtError(error, stackTrace);
    }
  }

  @override
  void end(EventState? state) {
    _hasEnded = true;
    if (!_isSave || _manager._closed) return;
    final failure = state is EventError ? state.error : _admission.failure;
    _error = failure ?? _canceled(state ?? _event.state);
    final write = _write;
    _event
      .._failedWrite = switch (state) {
        EventComplete() => null,
        _ => failure == null ? _failed : write ?? _failed,
      }
      .._isSettled = failure == null && _event._failedWrite == null;
    if (write == null || !write.isOpen) return;
    _event._changing(_manager, write.values.keys, () {
      final values = failure != null
          ? _ledger.fail(write, failure, isOpen: _isCalling)
          : _ledger.abandon(write, isOpen: _isCalling);
      _admission._superseded ? _event.show(values) : _event.showRefused(values);
    });
  }

  BaseError _canceled(EventState? state) {
    final reason = state is EventCancel ? state.reason : null;
    return BaseError(
      asyncError: AsyncError(
        StateError('${reason ?? 'Event cancelled'}'),
        StackTrace.current,
      ),
      debugKey: _event.debugKey,
    );
  }

  @override
  void ended() {
    if (!_isSave || _manager._closed || _admission._superseded) return;
    if (_write?.status == OptimisticWriteStatus.confirmed) {
      _event.onConfirmed(_manager, _result);
    } else {
      _event.onFailed(_manager, _error);
    }
  }
}
