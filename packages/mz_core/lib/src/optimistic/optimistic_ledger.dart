/// Where an [OptimisticWrite] stands for the person who made it.
enum OptimisticWriteStatus {
  /// The write is on its way.
  pending,

  /// The server has stored the write.
  confirmed,

  /// The write was refused or timed out.
  failed,

  /// The write was given up: canceled, or replaced by a newer one.
  abandoned,
}

/// One save request of an [OptimisticLedger], for one or more keys.
final class OptimisticWrite<K, V> {
  OptimisticWrite._(this.sequence, this.values, {required this.keepsFailure});

  /// The order in which the writes were accepted.
  final int sequence;

  /// What to save. Send exactly these values.
  final Map<K, V> values;

  /// Whether a failed write stays on screen, marked, instead of going back to
  /// the confirmed value.
  final bool keepsFailure;

  /// Where this write stands.
  OptimisticWriteStatus get status => _status;
  OptimisticWriteStatus _status = OptimisticWriteStatus.pending;

  /// Why this write failed, or `null`.
  Object? get error => _error;
  Object? _error;

  /// Whether the server can still say what became of this write.
  bool get isOpen => _isOpen;
  bool _isOpen = true;

  @override
  String toString() =>
      'OptimisticWrite#$sequence($values, ${status.name}'
      '${isOpen ? ', open' : ''})';
}

/// What an [OptimisticLedger] knows about one key.
final class OptimisticRecord<K, V> {
  OptimisticRecord._(this._ledger, this.key, this._confirmed);

  final OptimisticLedger<K, V> _ledger;

  /// The key of this record.
  final K key;

  /// The last value the server is known to hold.
  V get confirmed => _confirmed;
  V _confirmed;

  // The write that set the confirmed value. Only later writes count.
  int _confirmedBy = 0;

  // When that was, on the clock that also numbers the writes.
  int _confirmedAt = 0;

  final _writes = <OptimisticWrite<K, V>>[];

  /// The value to show.
  V get shown => switch (_shownWrite) {
    final write? => write.values[key] as V,
    null => _confirmed,
  };

  /// Whether a value of this key is on its way to the server.
  bool get isPending =>
      _writes.any((write) => write._status == OptimisticWriteStatus.pending);

  /// The failed write to mark, or `null`.
  ///
  /// This is the write whose value is shown or, when that one was taken back,
  /// the newest failed one.
  OptimisticWrite<K, V>? get failure {
    final newest = _writes.lastOrNull;
    return newest != null &&
            newest._status == OptimisticWriteStatus.failed &&
            !_ledger._equals(newest.values[key] as V, _confirmed)
        ? newest
        : null;
  }

  OptimisticWrite<K, V>? get _shownWrite {
    for (final write in _writes.reversed) {
      if (write._status == OptimisticWriteStatus.pending ||
          write.keepsFailure) {
        return write;
      }
    }
    return null;
  }
}

/// What changed on screen when a write was stored.
typedef OptimisticReply<K, V> = ({
  /// The value to show from now on for each key of the write, and for each key
  /// with a record in [newestScopes].
  Map<K, V> shown,

  /// The scopes for which the returned state is the newest one. There it
  /// replaces what the application holds, with [shown] laid over it.
  Set<Object?> newestScopes,
});

final class _Scope<K, V> {
  final records = <K, OptimisticRecord<K, V>>{};
  final open = <OptimisticWrite<K, V>>{};
  int newestReply = 0;
}

/// The one record of values that are shown before the server has stored them.
///
/// For each key it holds the value the server is known to hold and the writes
/// made on top of it, in the order they were accepted. What to show, and what
/// to mark as saving or failed, follows from that, so it is right whatever
/// order the replies arrive in, and also for replies to writes that timed out
/// or were given up in the meantime.
///
/// ```dart
/// final write = ledger.begin({cell: 'new'}, before: {cell: 'old'});
/// show(write.values);
/// try {
///   await save(write.values);
///   show(ledger.succeed(write).shown);
/// } on Exception catch (error) {
///   show(ledger.fail(write, error));
/// }
/// ```
///
/// Every operation returns the values to show from now on.
///
/// A key has a record only while a write of it has failed or a reply that
/// concerns it is still to come. Without one, the value the application holds
/// is the confirmed one.
final class OptimisticLedger<K, V> {
  /// Creates an empty ledger.
  ///
  /// [scopeOf] names the thing on the server that a key is part of, such as
  /// the row of a cell. A reply that carries a whole row can only be applied as
  /// a whole when no newer reply was applied to that row.
  OptimisticLedger({
    Object? Function(K key)? scopeOf,
    bool Function(V a, V b)? equals,
  }) : _scopeOf = scopeOf ?? _ownScope,
       _equals = equals ?? _areEqual;

  final Object? Function(K key) _scopeOf;
  final bool Function(V a, V b) _equals;
  final _scopes = <Object?, _Scope<K, V>>{};
  int _clock = 0;

  static Object? _ownScope(Object? key) => key;

  static bool _areEqual(Object? a, Object? b) =>
      a == b || a is double && b is double && a.isNaN && b.isNaN;

  /// The record of [key], or `null` when nothing is under way for it.
  OptimisticRecord<K, V>? operator [](K key) =>
      _scopes[_scopeOf(key)]?.records[key];

  /// The records of the keys in [scope] at this moment.
  List<OptimisticRecord<K, V>> recordsIn(Object? scope) => [
    ...?_scopes[scope]?.records.values,
  ];

  /// Whether nothing is under way and nothing has failed.
  bool get isEmpty => _scopes.isEmpty;

  /// Accepts a write of [values], which are shown from now on.
  ///
  /// [before] holds the value the application has for each key; it counts as
  /// confirmed for the keys without a record. [keepsFailure] keeps the values
  /// on screen, marked, when the write fails.
  OptimisticWrite<K, V> begin(
    Map<K, V> values, {
    required Map<K, V> before,
    bool keepsFailure = false,
  }) {
    assert(
      values.keys.every(before.containsKey),
      'before must hold a value for every key that is written',
    );
    final write = OptimisticWrite<K, V>._(
      ++_clock,
      Map.unmodifiable(values),
      keepsFailure: keepsFailure,
    );
    for (final key in write.values.keys) {
      final scope = _scopes[_scopeOf(key)] ??= _Scope<K, V>();
      final record = scope.records[key] ??= OptimisticRecord._(
        this,
        key,
        before[key] as V,
      );
      record._writes.add(write);
      scope.open.add(write);
    }
    return write;
  }

  /// The server has stored [write].
  ///
  /// When the reply carries the state of whole scopes, [returned] reads the
  /// value of a key from it.
  OptimisticReply<K, V> succeed(
    OptimisticWrite<K, V> write, {
    V Function(K key)? returned,
  }) {
    final shown = <K, V>{};
    final newest = <Object?>{};
    final reply = (shown: shown, newestScopes: newest);
    if (!write._isOpen) return reply;
    write
      .._status = OptimisticWriteStatus.confirmed
      .._error = null
      .._isOpen = false;
    for (final (id, scope, keys) in _scopesOf(write)) {
      if (scope.newestReply < write.sequence) {
        scope.newestReply = write.sequence;
        if (returned != null) {
          newest.add(id);
          for (final record in scope.records.values) {
            // The server may have read the state before it stored a value
            // that was confirmed after this write was sent.
            if (record._confirmedAt < write.sequence) {
              record._confirmed = returned(record.key);
            }
          }
        }
      }
      for (final key in keys) {
        final record = scope.records[key]!;
        if (record._confirmedBy > write.sequence) continue;
        record
          .._confirmedBy = write.sequence
          .._confirmedAt = ++_clock
          .._confirmed = returned == null
              ? write.values[key] as V
              : returned(key)
          .._writes.removeWhere((other) => other.sequence <= write.sequence);
      }
      scope.open.remove(write);
      shown.addAll(
        _tidy(
          id,
          scope,
          newest.contains(id) ? scope.records.keys.toList() : keys,
        ),
      );
    }
    return reply;
  }

  /// [write] was refused, or it timed out.
  ///
  /// Pass [isOpen] when the server may still answer, as after a timeout; call
  /// [succeed] or [fail] again when it does.
  Map<K, V> fail(
    OptimisticWrite<K, V> write,
    Object error, {
    bool isOpen = false,
  }) {
    if (!write._isOpen) return const {};
    write._error = error;
    if (write._status == OptimisticWriteStatus.pending) {
      write._status = OptimisticWriteStatus.failed;
    }
    return _settle(write, isOpen: isOpen);
  }

  /// Gives [write] up: its values are no longer shown.
  ///
  /// Leave [isOpen] `false` only when the server never got it. Otherwise call
  /// [succeed] or [fail] when the reply arrives, because the server may have
  /// stored it all the same.
  Map<K, V> abandon(OptimisticWrite<K, V> write, {bool isOpen = false}) {
    if (!write._isOpen) return const {};
    write._status = OptimisticWriteStatus.abandoned;
    for (final (_, scope, keys) in _scopesOf(write)) {
      for (final key in keys) {
        scope.records[key]!._writes.remove(write);
      }
    }
    return _settle(write, isOpen: isOpen);
  }

  /// The application got [value] for [key] from elsewhere, such as a poll.
  ///
  /// Writes under way stay on top of it, and their replies still count.
  /// Returns the value to show.
  V rebase(K key, V value) {
    final scope = _scopes[_scopeOf(key)];
    final record = scope?.records[key];
    if (record == null) return value;
    record._confirmed = value;
    return _tidy(_scopeOf(key), scope!, [key])[key] as V;
  }

  /// Forgets everything about [scope], because it was removed.
  ///
  /// Replies to its writes are ignored, also when it is added again.
  void removeScope(Object? scope) => _scopes.remove(scope);

  /// Writes the values of [write] again that still show it as failed, or
  /// returns `null` when there are none.
  OptimisticWrite<K, V>? retry(OptimisticWrite<K, V> write) {
    final values = <K, V>{
      for (final MapEntry(:key, :value) in write.values.entries)
        if (identical(this[key]?.failure, write)) key: value,
    };
    if (values.isEmpty) return null;
    final again = begin(
      values,
      before: {for (final key in values.keys) key: this[key]!.confirmed},
      keepsFailure: write.keepsFailure,
    );
    for (final key in values.keys) {
      this[key]!._writes.remove(write);
    }
    return again;
  }

  /// Drops the failed writes of [key], so its confirmed value is shown.
  Map<K, V> revert(K key) {
    final scope = _scopes[_scopeOf(key)];
    final record = scope?.records[key];
    if (record == null) return const {};
    record._writes.removeWhere(
      (write) => write._status == OptimisticWriteStatus.failed,
    );
    return _tidy(_scopeOf(key), scope!, [key]);
  }

  /// The scopes that still wait for [write], with its keys in each.
  List<(Object?, _Scope<K, V>, List<K>)> _scopesOf(
    OptimisticWrite<K, V> write,
  ) {
    final keys = <Object?, List<K>>{};
    for (final key in write.values.keys) {
      (keys[_scopeOf(key)] ??= <K>[]).add(key);
    }
    return [
      for (final MapEntry(key: id, value: keys) in keys.entries)
        if (_scopes[id] case final scope? when scope.open.contains(write))
          (id, scope, keys),
    ];
  }

  Map<K, V> _settle(OptimisticWrite<K, V> write, {required bool isOpen}) {
    write._isOpen = isOpen;
    final shown = <K, V>{};
    for (final (id, scope, keys) in _scopesOf(write)) {
      if (!isOpen) scope.open.remove(write);
      shown.addAll(_tidy(id, scope, keys));
    }
    return shown;
  }

  /// Returns the values to show for [keys], after removing every record of the
  /// scope that no longer says more than the application knows.
  Map<K, V> _tidy(Object? id, _Scope<K, V> scope, Iterable<K> keys) {
    final shown = <K, V>{
      for (final key in keys)
        if (scope.records[key] case final record?) key: record.shown,
    };
    scope.records.removeWhere((key, record) {
      record._writes.removeWhere(
        (write) =>
            !write._isOpen &&
            write._status == OptimisticWriteStatus.failed &&
            _equals(write.values[key] as V, record._confirmed),
      );
      // A reply that is still to come must find what was confirmed since.
      return record._writes.isEmpty &&
          !scope.open.any(
            (write) =>
                write.sequence < record._confirmedAt ||
                write.values.containsKey(key),
          );
    });
    if (scope.records.isEmpty && scope.open.isEmpty) _scopes.remove(id);
    return shown;
  }
}
