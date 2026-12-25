import 'dart:collection';
import 'dart:math';

import 'package:meta/meta.dart';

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
  OptimisticWrite._(
    this.sequence,
    this._values, {
    required this.keepsFailure,
    required this.tag,
  });

  /// The order in which the writes were accepted.
  final int sequence;

  /// What to save. Send exactly these values.
  Map<K, V> get values => _values;
  Map<K, V> _values;

  /// Whether a failed write stays on screen, marked, instead of going back to
  /// the confirmed value.
  final bool keepsFailure;

  /// What [OptimisticLedger.begin] was given to find with this write, such as
  /// the event that sends it.
  final Object? tag;

  /// Where this write stands.
  OptimisticWriteStatus get status => _status;
  OptimisticWriteStatus _status = OptimisticWriteStatus.pending;

  /// Why this write failed, also when that was after it was given up, or
  /// `null`.
  Object? get error => _error;
  Object? _error;

  /// Whether the server can still say what became of this write.
  bool get isOpen => _isOpen;
  bool _isOpen = true;

  // What it says about each scope, while it is open.
  final _parts = <Object?, _Part<K, V>>{};

  // For how many keys it is a failed write that counts, and for how many of
  // them that shows.
  int _refusals = 0;
  int _marks = 0;

  /// Whether a value of it was refused and neither taken back nor replaced
  /// since.
  @internal
  bool get isRefused => _refusals > 0;

  /// Whether that is so for a key with an [OptimisticRecord.failure], of this
  /// write or of an earlier one.
  @internal
  bool get isMarked => _marks > 0;

  /// The scopes of its keys, while [isOpen].
  Iterable<Object?> get scopes => _parts.keys;

  @override
  String toString() =>
      'OptimisticWrite#$sequence($values, ${status.name}'
      '${isOpen ? ', open' : ''})';
}

/// What an [OptimisticLedger] knows about one key.
final class OptimisticRecord<K, V> {
  OptimisticRecord._(this._ledger, this._key, this._confirmed);

  final OptimisticLedger<K, V> _ledger;

  /// The key of this record.
  K get key => _key;
  K _key;

  /// The last value the server is known to hold.
  V get confirmed => _confirmed;
  V _confirmed;

  // The write that set the confirmed value. Only later writes count.
  OptimisticWrite<K, V>? _confirmedBy;

  // When that was, on the clock that also numbers the writes.
  int _confirmedAt = 0;
  late final _Confirmation<K, V> _confirmation = _Confirmation(this);

  // The writes that count, oldest first.
  final _writes = <OptimisticWrite<K, V>>[];

  // How many writes of this key can still be answered.
  int _open = 0;

  // The failed writes that this record is counted in, and in how many of them,
  // from the last one on, as marked.
  List<OptimisticWrite<K, V>> _countedIn = const [];
  int _marked = 0;

  /// The value to show.
  V get shown => switch (_shownWrite) {
    final write? => write.values[key] as V,
    null => _confirmed,
  };

  /// The [OptimisticWrite.sequence] of the write that [shown] comes from, or 0
  /// when it comes from none that this record has seen.
  int get shownBy => (_shownWrite ?? _confirmedBy)?.sequence ?? 0;

  /// Whether the value of this key was confirmed after [read] was sent, so
  /// that what it brings can be older.
  bool isNewerThan(OptimisticRead read) => _confirmedAt > read._sequence;

  /// Whether a value of this key is on its way to the server.
  bool get isPending =>
      _writes.any((write) => write._status == OptimisticWriteStatus.pending);

  /// The failed writes that [OptimisticLedger.revert] drops, oldest first.
  Iterable<OptimisticWrite<K, V>> get failedWrites => _writes.where(
    (write) => write._status == OptimisticWriteStatus.failed,
  );

  /// The failed write to mark, or `null`.
  ///
  /// This is the write whose value is shown or, when the confirmed value is
  /// shown again, the newest failed one.
  OptimisticWrite<K, V>? get failure {
    final write = _shownWrite ?? _writes.lastOrNull;
    return write != null &&
            write._status == OptimisticWriteStatus.failed &&
            !_ledger._equals(key, write.values[key] as V, _confirmed)
        ? write
        : null;
  }

  /// Counts this record anew in its failed writes, after a change of them, of
  /// where they stand or of the confirmed value.
  void _count({bool isGone = false}) {
    if (_countedIn.isEmpty && failedWrites.isEmpty) return;
    for (final (i, write) in _countedIn.reversed.indexed) {
      write._refusals--;
      if (i < _marked) write._marks--;
    }
    _countedIn = isGone ? const [] : [...failedWrites];
    _marked = 0;
    final marked = _countedIn.isEmpty ? null : failure;
    for (final write in _countedIn.reversed) {
      write._refusals++;
      if (marked == null || write.sequence < marked.sequence) continue;
      write._marks++;
      _marked++;
    }
  }

  /// Whether a later write than [write] was stored.
  bool _isStoredAfter(OptimisticWrite<K, V> write) =>
      (_confirmedBy?.sequence ?? 0) > write.sequence;

  /// Tells that [write] was refused or given up under a later one, if there is
  /// one.
  void _tellReplaced(OptimisticWrite<K, V> write) {
    final by = _isStoredAfter(write)
        ? _confirmedBy
        : _writes.where((other) => other.sequence > write.sequence).firstOrNull;
    if (by == null) return;
    _ledger._onSettled?.call(key, write, by, write.values[key] as V);
  }

  /// Drops the failed writes that never count again, because a later one was
  /// refused as well.
  void _dropHidden() {
    var hasFailed = false;
    var hasKept = false;
    for (var i = _writes.length - 1; i >= 0; i--) {
      final write = _writes[i];
      if (write._status != OptimisticWriteStatus.failed) continue;
      if (hasKept || hasFailed && !write.keepsFailure) {
        _writes.removeAt(i);
        if (write.keepsFailure) _tellReplaced(write);
        continue;
      }
      // Until its reply has come, a failed write can still be given up.
      if (write._isOpen) continue;
      hasFailed = true;
      hasKept = write.keepsFailure;
    }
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

/// A load that was started and has not ended, from
/// [OptimisticLedger.startRead].
final class OptimisticRead extends LinkedListEntry<OptimisticRead> {
  OptimisticRead._(this._sequence);

  final int _sequence;
}

final class _Scope<K, V> {
  _Scope(this.id, {required this.number});

  Object? id;

  /// Which of the scopes it is, in the order they began.
  final int number;
  final records = <K, OptimisticRecord<K, V>>{};

  // The writes that can still be answered, oldest first.
  final open = LinkedList<_Part<K, V>>();

  // The confirmations that an open write or read is older than, oldest first.
  // The reply to it can hold the value from before.
  final confirmations = LinkedList<_Confirmation<K, V>>();

  int newestReply = 0;
}

/// What a write says about one scope.
final class _Part<K, V> extends LinkedListEntry<_Part<K, V>> {
  _Part(this.scope, this.write);

  final _Scope<K, V> scope;
  final OptimisticWrite<K, V> write;
  final records = <OptimisticRecord<K, V>>[];

  /// Whether no reply to a later write has come for the scope.
  bool get isNewestReply => scope.newestReply < write.sequence;

  /// No further reply is to come.
  void close() {
    unlink();
    for (final record in records) {
      record._open--;
    }
  }
}

final class _Confirmation<K, V> extends LinkedListEntry<_Confirmation<K, V>> {
  _Confirmation(this.record);

  final OptimisticRecord<K, V> record;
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
  ///
  /// A refused value is no failure when the server holds an equal one. [equals]
  /// compares two values of a key. Without it `==` does, which is not enough
  /// when that compares only a part of a value, such as the id of a row.
  ///
  /// [onSettled] is told of a value that was stored, without a `by`. Then the
  /// `value` is what came back for the key, or the one of the write when
  /// nothing did. The server can have read it after it stored a newer one, so
  /// it need not be what has become of this one. It is also told of one that is
  /// not shown or marked again because of a newer write `by` of its key: it was
  /// refused or given up while `by` lies on it or after `by` was stored, or it
  /// was marked until `by` was stored or refused as well. The
  /// [OptimisticWrite.status] says which. While the write
  /// [OptimisticWrite.isOpen], as after a timeout or when it was given up, the
  /// value can still be stored or refused, and is told of again then. When it
  /// was refused after it was given up it stays
  /// [OptimisticWriteStatus.abandoned], and [OptimisticWrite.error] says why.
  /// Of a value without a newer one it is told, without a `by`, that it was
  /// stored, or that it was refused and will never be marked, because the
  /// server holds an equal one. Else who calls [fail], [abandon] or [revert]
  /// knows.
  ///
  /// [onRebased] is told of a value from elsewhere that takes the place of the
  /// confirmed one under the writes of its key: [rebase] brought it, or the
  /// scope that came back with a write of other keys. It can be what the server
  /// has just stored for one of the writes, sent before the reply to that.
  ///
  /// Both are called while the ledger changes, so they must not use the ledger.
  OptimisticLedger({
    Object? Function(K key)? scopeOf,
    bool Function(K key, V a, V b)? equals,
    void Function(
      K key,
      OptimisticWrite<K, V> write,
      OptimisticWrite<K, V>? by,
      V value,
    )?
    onSettled,
    void Function(K key, V value)? onRebased,
  }) : _onSettled = onSettled,
       _onRebased = onRebased,
       _scopeOf = scopeOf ?? _ownScope,
       _equals = equals ?? _areEqual;

  final Object? Function(K key) _scopeOf;
  final bool Function(K key, V a, V b) _equals;
  final void Function(
    K key,
    OptimisticWrite<K, V> write,
    OptimisticWrite<K, V>? by,
    V value,
  )?
  _onSettled;
  final void Function(K key, V value)? _onRebased;
  final _scopes = <Object?, _Scope<K, V>>{};
  final _reads = LinkedList<OptimisticRead>();

  // The scopes with a confirmation that a read is older than, and when it came,
  // oldest first.
  final _heldByReads = Queue<({_Scope<K, V> scope, int at})>();
  int _clock = 0;
  int _lastScope = 0;

  static Object? _ownScope(Object? key) => key;

  static bool _areEqual(Object? key, Object? a, Object? b) =>
      a == b || a is double && b is double && a.isNaN && b.isNaN;

  /// The record of [key], or `null` when nothing is under way for it.
  OptimisticRecord<K, V>? operator [](K key) =>
      _scopes[_scopeOf(key)]?.records[key];

  /// All records at this moment.
  Iterable<OptimisticRecord<K, V>> get records sync* {
    for (final scope in _scopes.values) {
      yield* scope.records.values;
    }
  }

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
  /// on screen, marked, when the write fails. [tag] is kept with the write.
  OptimisticWrite<K, V> begin(
    Map<K, V> values, {
    required Map<K, V> before,
    bool keepsFailure = false,
    Object? tag,
  }) {
    assert(
      values.keys.every(before.containsKey),
      'before must hold a value for every key that is written',
    );
    // [_scopeOf] is code of the application and can throw, and [before] can
    // lack a value. So both are read before anything changes.
    final scopes = {for (final key in values.keys) key: _scopeOf(key)};
    final confirmed = {for (final key in values.keys) key: before[key] as V};
    final write = OptimisticWrite<K, V>._(
      ++_clock,
      Map.unmodifiable(values),
      keepsFailure: keepsFailure,
      tag: tag,
    );
    for (final MapEntry(:key, value: id) in scopes.entries) {
      final part = write._parts[id] ??= _partFor(write, id);
      final record = part.scope.records[key] ??= OptimisticRecord._(
        this,
        key,
        confirmed[key] as V,
      );
      part.records.add(record);
      record
        .._writes.add(write)
        .._open += 1
        .._count();
    }
    return write;
  }

  /// The keys of [write] whose scopes were not removed since. Only these are
  /// still to be sent.
  Iterable<K> keysOf(OptimisticWrite<K, V> write) => [
    for (final part in _partsOf(write))
      for (final record in part.records) record.key,
  ];

  /// The writes of [key] that can still be answered, and the failed ones that
  /// can show.
  Iterable<OptimisticWrite<K, V>> writesOf(K key) => {
    for (final part in _scopes[_scopeOf(key)]?.open ?? <_Part<K, V>>[])
      if (part.write.values.containsKey(key)) part.write,
    ...?this[key]?._writes,
  };

  /// The writes of [scope] that were accepted before [write] and are still
  /// pending, the newest first.
  ///
  /// Send [write] when there are none in any of its [OptimisticWrite.scopes],
  /// so that the server gets the writes of a scope in the order they were
  /// accepted.
  Iterable<OptimisticWrite<K, V>> pendingBefore(
    OptimisticWrite<K, V> write, {
    required Object? scope,
  }) => openBefore(
    write,
    scope: scope,
  ).where((earlier) => earlier._status == OptimisticWriteStatus.pending);

  /// The writes of [scope] that were accepted before [write] and that the
  /// server can still answer, the newest first.
  ///
  /// Besides those of [pendingBefore] these are the ones that timed out or were
  /// given up after they were sent. The server may have stored them.
  Iterable<OptimisticWrite<K, V>> openBefore(
    OptimisticWrite<K, V> write, {
    required Object? scope,
  }) sync* {
    final part = write._parts[scope];
    if (!identical(_scopes[scope], part?.scope)) return;
    for (var earlier = part?.previous; earlier != null;) {
      final before = earlier.previous;
      yield earlier.write;
      earlier = before;
    }
  }

  /// The server has stored [write].
  ///
  /// When the reply carries the state of whole scopes, [returned] holds, for
  /// each of them, what reads the value of a key from it. When that throws,
  /// nothing has changed and the reply is still to be given.
  OptimisticReply<K, V> succeed(
    OptimisticWrite<K, V> write, {
    Map<Object?, V Function(K key)> returned = const {},
  }) {
    // [returned] is code of the application: it can throw, or change this
    // ledger. So everything is read before anything changes.
    final stored = <OptimisticRecord<K, V>, V>{
      for (final part in [..._partsOf(write)])
        for (final record in [
          ...returned.containsKey(part.scope.id) && part.isNewestReply
              ? part.scope.records.values
              : part.records,
        ])
          record: switch (returned[part.scope.id]) {
            final read? => read(record.key),
            null => write.values[record.key] as V,
          },
    };
    final shown = <K, V>{};
    final newest = <Object?>{};
    final reply = (shown: shown, newestScopes: newest);
    if (!write._isOpen) return reply;
    write
      .._status = OptimisticWriteStatus.confirmed
      .._error = null
      .._isOpen = false;
    for (final part in _partsOf(write)) {
      final scope = part.scope;
      var changed = part.records;
      if (part.isNewestReply) {
        scope.newestReply = write.sequence;
        if (returned.containsKey(scope.id)) {
          newest.add(scope.id);
          changed = [...scope.records.values];
          for (final record in changed) {
            // The server may have read the state before it stored a value
            // that was confirmed after this write was sent. A record that began
            // while the reply was read has no value in it.
            if (record._confirmedAt < write.sequence &&
                stored.containsKey(record)) {
              final value = stored[record] as V;
              part.records.contains(record)
                  ? record._confirmed = value
                  : _rebase(record, value);
            }
          }
        }
      }
      for (final record in part.records) {
        for (final other in record.failedWrites) {
          if (other.keepsFailure && other.sequence < write.sequence) {
            final value = other.values[record.key] as V;
            _onSettled?.call(record.key, other, write, value);
          }
        }
        final value = stored[record] as V;
        _onSettled?.call(record.key, write, null, value);
        if (record._isStoredAfter(write)) continue;
        record
          .._confirmedBy = write
          .._confirmedAt = ++_clock
          .._confirmed = value
          .._writes.removeWhere((other) => other.sequence <= write.sequence);
        if (record._confirmation.list != null) record._confirmation.unlink();
        scope.confirmations.add(record._confirmation);
      }
      if (_reads.isNotEmpty) _heldByReads.add((scope: scope, at: _clock));
      part.close();
      shown.addAll(_show(scope, changed));
    }
    write._parts.clear();
    return reply;
  }

  /// [write] was refused, or it timed out.
  ///
  /// Pass [isOpen] when the server may still answer, as after a timeout; call
  /// [succeed] or [fail] again when it does.
  ///
  /// Call it also for a write that was given up. That one stays
  /// [OptimisticWriteStatus.abandoned] and nothing else is shown.
  ///
  /// The `onSettled` of this ledger is told of the values that a newer write
  /// lies on, and again with the reply when that can still come.
  Map<K, V> fail(
    OptimisticWrite<K, V> write,
    Object error, {
    bool isOpen = false,
  }) {
    if (!write._isOpen) return const {};
    final wasPending = write._status == OptimisticWriteStatus.pending;
    write
      .._error = error
      .._isOpen = isOpen;
    if (wasPending) write._status = OptimisticWriteStatus.failed;
    if (wasPending || !isOpen) {
      for (final part in _partsOf(write)) {
        for (final record in part.records) {
          final canShow = write.keepsFailure && record._writes.contains(write);
          if (!canShow) record._tellReplaced(write);
        }
      }
    }
    return _settle(write);
  }

  /// Gives [write] up: its values are no longer shown.
  ///
  /// Leave [isOpen] `false` only when the server never got it. Otherwise call
  /// [succeed] or [fail] when the reply arrives, because the server may have
  /// stored it all the same.
  ///
  /// The `onSettled` of this ledger is told now of the values that a newer
  /// write lies on, and again with the reply.
  Map<K, V> abandon(OptimisticWrite<K, V> write, {bool isOpen = false}) {
    if (!write._isOpen) return const {};
    final wasPending = write._status == OptimisticWriteStatus.pending;
    write
      .._status = OptimisticWriteStatus.abandoned
      .._isOpen = isOpen;
    for (final part in _partsOf(write)) {
      for (final record in part.records) {
        final couldShow = record._writes.remove(write) && write.keepsFailure;
        if (wasPending || couldShow) record._tellReplaced(write);
      }
    }
    return _settle(write);
  }

  /// A load of values from the server is sent now.
  ///
  /// What it brings can be older than a value that is confirmed before it ends.
  /// Pass the result to [rebase] with the values, and then to [endRead].
  OptimisticRead startRead() {
    final read = OptimisticRead._(++_clock);
    _reads.add(read);
    return read;
  }

  /// The values that [read] brought were passed to [rebase], or it failed.
  ///
  /// Returns the scopes whose records may be gone now, because no other read is
  /// older than what was confirmed for them.
  Set<Object?> endRead(OptimisticRead read) {
    if (read.list == null) return const {};
    read.unlink();
    final oldest = _oldestRead;
    final scopes = <Object?>{};
    while (_heldByReads.isNotEmpty && _heldByReads.first.at < oldest) {
      final (:scope, at: _) = _heldByReads.removeFirst();
      if (!identical(_scopes[scope.id], scope)) continue;
      _show(scope, const []);
      scopes.add(scope.id);
    }
    return scopes;
  }

  int get _oldestRead => _reads.isEmpty ? _clock + 1 : _reads.first._sequence;

  /// The application got [value] for [key] from elsewhere, such as a poll.
  ///
  /// Writes under way stay on top of it, and their replies still count. When it
  /// comes [from] a load that was sent before the value of [key] was confirmed,
  /// it says nothing. Returns the value to show.
  V rebase(K key, V value, {OptimisticRead? from}) {
    final scope = _scopes[_scopeOf(key)];
    final record = scope?.records[key];
    if (record == null) return value;
    if (from == null || !record.isNewerThan(from)) _rebase(record, value);
    _show(scope!, [record]);
    return record.shown;
  }

  void _rebase(OptimisticRecord<K, V> record, V value) {
    final isNews = !_equals(record.key, record._confirmed, value);
    record._confirmed = value;
    if (isNews) _onRebased?.call(record.key, value);
  }

  /// Forgets everything about [scope], because it was removed.
  ///
  /// Replies to its writes are ignored, also when it is added again.
  void removeScope(Object? scope) {
    final records = _scopes.remove(scope)?.records.values;
    for (final record in [...?records]) {
      record._count(isGone: true);
    }
  }

  /// Goes on with other keys, because the application calls the same things by
  /// other names now.
  ///
  /// [newKeyOf] gives the new key for each key of a record or a write. Keys of
  /// one scope must stay together in one. When two scopes become the same, only
  /// the one that began first goes on.
  ///
  /// When only the keys of some [scopes] change, name these: it costs by them
  /// then, and not by all that is recorded. One of them that gets the name of a
  /// scope that is not among them ends, and that one goes on.
  void rename(K Function(K key) newKeyOf, {Iterable<Object?>? scopes}) {
    final renamed = [
      for (final id in {...scopes ?? _scopes.keys}) ?_scopes[id],
    ]..sort((a, b) => a.number.compareTo(b.number));
    final writes = {
      for (final scope in renamed) ...[
        for (final part in scope.open) part.write,
        for (final record in scope.records.values) ...record._writes,
      ],
    };
    // This is code of the application, and can throw. So all is read before
    // anything changes.
    final keys = {
      for (final scope in renamed)
        for (final key in scope.records.keys) key: newKeyOf(key),
      for (final write in writes)
        for (final key in write.values.keys) key: newKeyOf(key),
    };
    final ids = {
      for (final scope in renamed)
        scope: _scopeOf(keys[scope.records.keys.first] as K),
    };
    final before = {
      for (final key in keys.keys) key: _scopes[_scopeOf(key)],
    };

    for (final scope in renamed) {
      _scopes.remove(scope.id);
    }
    for (final scope in renamed) {
      final records = [...scope.records.values];
      scope
        ..id = ids[scope]
        ..records.clear();
      for (final record in records) {
        record._key = keys[record.key] as K;
        scope.records[record.key] = record;
      }
      _scopes.putIfAbsent(scope.id, () => scope);
    }
    for (final write in writes) {
      // A key of a removed scope, or of one that ends here, can get the name of
      // one that goes on.
      bool goesOn(K key) {
        final scope = _scopes[_scopeOf(keys[key] as K)];
        return scope == null || identical(scope, before[key]);
      }

      write._values = Map.unmodifiable({
        for (final MapEntry(:key, :value) in write.values.entries)
          if (goesOn(key)) keys[key] as K: value,
      });
      final parts = [..._partsOf(write)];
      write._parts
        ..clear()
        ..addAll({for (final part in parts) part.scope.id: part});
    }
    for (final scope in renamed) {
      final isGone = !identical(_scopes[scope.id], scope);
      for (final record in scope.records.values) {
        record._count(isGone: isGone);
      }
    }
  }

  /// The values of [write] that still show as failed.
  Map<K, V> failedValuesOf(OptimisticWrite<K, V> write) => {
    for (final MapEntry(:key, :value) in write.values.entries)
      if (identical(this[key]?.failure, write)) key: value,
  };

  /// Writes the [failedValuesOf] [write] again, or returns `null` when there
  /// are none.
  ///
  /// The new write lies on top of the failed one, so [write] is marked again
  /// when the new one is given up. [tag] is kept with it, else the one of
  /// [write].
  OptimisticWrite<K, V>? retry(OptimisticWrite<K, V> write, {Object? tag}) {
    final values = failedValuesOf(write);
    if (values.isEmpty) return null;
    return begin(
      values,
      before: {for (final key in values.keys) key: this[key]!.confirmed},
      keepsFailure: write.keepsFailure,
      tag: tag ?? write.tag,
    );
  }

  /// Drops the failed writes of [key], so its confirmed value is shown.
  ///
  /// With [only] the others stay, and the one before it can show again.
  Map<K, V> revert(K key, {OptimisticWrite<K, V>? only}) {
    final scope = _scopes[_scopeOf(key)];
    final record = scope?.records[key];
    if (record == null) return const {};
    final reverted = [
      for (final write in record.failedWrites)
        if (only == null || identical(write, only)) write,
    ];
    record._writes.removeWhere(reverted.contains);
    for (final write in reverted) {
      if (write.keepsFailure) record._tellReplaced(write);
    }
    return _show(scope!, [record]);
  }

  /// Makes the scope [id] wait for the reply to [write].
  _Part<K, V> _partFor(OptimisticWrite<K, V> write, Object? id) {
    final scope = _scopes[id] ??= _Scope(id, number: ++_lastScope);
    scope.open.add(_Part<K, V>(scope, write));
    return scope.open.last;
  }

  /// What [write] says about the scopes that were not removed since.
  Iterable<_Part<K, V>> _partsOf(OptimisticWrite<K, V> write) => write
      ._parts
      .values
      .where((part) => identical(_scopes[part.scope.id], part.scope));

  Map<K, V> _settle(OptimisticWrite<K, V> write) {
    final shown = <K, V>{};
    for (final part in _partsOf(write)) {
      if (!write._isOpen) part.close();
      for (final record in part.records) {
        record._dropHidden();
      }
      shown.addAll(_show(part.scope, part.records));
    }
    if (!write._isOpen) write._parts.clear();
    return shown;
  }

  /// Returns the values to show for [changed], after removing what no longer
  /// says more than the application knows.
  Map<K, V> _show(
    _Scope<K, V> scope,
    List<OptimisticRecord<K, V>> changed,
  ) {
    final confirmations = scope.confirmations;
    final oldest = min(
      scope.open.isEmpty ? _clock + 1 : scope.open.first.write.sequence,
      _oldestRead,
    );
    while (confirmations.isNotEmpty) {
      final record = confirmations.first.record;
      if (oldest < record._confirmedAt) break;
      record._confirmation.unlink();
      _tidy(scope, record);
    }
    final shown = <K, V>{};
    for (final record in changed) {
      _tidy(scope, record);
      shown[record.key] = record.shown;
    }
    if (scope.records.isEmpty) _scopes.remove(scope.id);
    return shown;
  }

  void _tidy(_Scope<K, V> scope, OptimisticRecord<K, V> record) {
    if (record._open == 0 && record.failure == null) {
      // The server holds what the last refused write asked for, or there is
      // none.
      final refused = [...record.failedWrites.where((it) => it.keepsFailure)];
      record._writes.clear();
      for (final write in refused) {
        final value = write.values[record.key] as V;
        _onSettled?.call(record.key, write, null, value);
      }
      if (record._confirmation.list == null) scope.records.remove(record.key);
    }
    record._count();
  }
}
