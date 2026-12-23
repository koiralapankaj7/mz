import 'dart:async';
import 'dart:collection';

import '../core/core.dart';
import 'collection_controller.dart';

/// Undoable edits over a [CollectionController]'s items with dirty tracking
/// against the last accepted baseline.
///
/// Field edits flow through [setField] with a `read`/`write` pair (immutable
/// items return a copy from `write`; mutable items may mutate in place and
/// return themselves). Row additions and removals flow through [add],
/// [insert], and [remove]. [transaction] groups multiple edits into one undo
/// step, and [record] appends custom undoable steps. History is bounded by
/// `maxEntries`; [undo], [redo], and [revert] run asynchronously and serialize
/// overlapping calls so steps always undo in exact mutation order.
///
/// Calling [dispose] is terminal and idempotent: it releases undo history and
/// dirty tracking, and subsequent writes, [record], [transaction], [undo],
/// [redo], or [revert] throw a [StateError] without mutating [controller].
///
/// ```dart
/// final edits = CollectionEdits<Task>(controller);
/// edits.setField(
///   't1',
///   'title',
///   'Updated',
///   read: (t) => t.title,
///   write: (t, v) => (id: t.id, title: v! as String),
/// );
/// await edits.undo();
/// edits.dispose();
/// ```
///
/// See also:
///
/// * [CollectionController], which owns the items mutated by this editor.
class CollectionEdits<T> with ChangeListenable {
  /// Creates a [CollectionEdits] tracker bound to [controller], retaining up
  /// to [maxEntries] undo steps.
  ///
  /// [maxEntries] must be positive and defaults to `100`.
  CollectionEdits(this.controller, {int maxEntries = 100})
    : _history = _UndoHistory<_Edit<T>>(maxEntries: maxEntries);

  /// The [CollectionController] mutated by this edit tracker.
  final CollectionController<T> controller;

  final _UndoHistory<_Edit<T>> _history;

  // Original field values by item key and field for edited fields.
  final Map<String, Map<Object, Object?>> _originals = {};

  // Field writer callbacks captured on setField so revert() can restore all
  // dirty fields even after undo history evicts entries past maxEntries.
  final Map<String, Map<Object, T Function(T item, Object? value)>> _writers =
      {};

  // Keys added since the last accept (dirty as whole rows).
  final Set<String> _added = {};

  // Rows removed since the last accept, paired with their original items and
  // pre-removal original fields.
  final Map<String, (T, Map<Object, Object?>?)> _removed = {};
  final Map<String, (T, Map<Object, Object?>?)> _replaced = {};

  // Accepted rows removed and put back since the last accept, perhaps in
  // another place.
  final Set<String> _returned = {};

  // Every key in the accepted source order, taken before the first row is
  // added or removed.
  List<String>? _acceptedOrder;

  void _keepAcceptedOrder() => _acceptedOrder ??= [
    for (final item in controller.sourceItems) controller.keyOf(item),
  ];

  void _clearTracking() {
    _originals.clear();
    _writers.clear();
    _added.clear();
    _removed.clear();
    _replaced.clear();
    _returned.clear();
    _acceptedOrder = null;
  }

  List<_Edit<T>>? _transaction;
  bool _disposed = false;
  bool _applying = false;

  // Tail future of queued undo, redo, or revert operations.
  Future<void>? _operation;

  // Edits made while an async operation is in flight, recorded once it ends.
  final List<(int, _Edit<T>)> _deferred = [];

  // Signed undo steps between the accepted baseline (or latest branch point)
  // and the current state.
  int _sinceAccept = 0;

  // Redo steps saved when a new edit branches below the accepted baseline, so
  // [revert] can replay from the branch point back to the accepted baseline.
  final List<_Edit<T>> _toBaseline = [];

  // Epoch incremented by accept so in-flight undo/redo cannot drift baseline.
  int _acceptEpoch = 0;

  static bool _sameValue(Object? a, Object? b) =>
      a == b || (a is double && b is double && a.isNaN && b.isNaN);

  /// Whether at least one step can be undone.
  bool get canUndo => _history.undoCount > 0;

  /// Whether at least one undone step can be redone.
  bool get canRedo => _history.redoCount > 0;

  /// Number of steps currently available to [undo].
  int get undoCount => _history.undoCount;

  /// Number of undone steps currently available to [redo].
  int get redoCount => _history.redoCount;

  /// Returns the fields touched by the next [undo] step, or by the next [redo]
  /// step when [redo] is `true`.
  ///
  /// Yields nothing for row-only steps ([add], [insert], [remove]), custom
  /// [record] steps, or when no step is available.
  Iterable<Object> nextStepFields({bool redo = false}) sync* {
    final edit = redo ? _history.lastRedo : _history.lastUndo;
    if (edit != null) yield* _fieldsOf(edit);
  }

  static Iterable<Object> _fieldsOf<T>(_Edit<T> edit) sync* {
    switch (edit) {
      case _FieldEdit<T>(:final field):
        yield field;
      case _Group<T>(:final edits):
        for (final edit in edits) {
          yield* _fieldsOf(edit);
        }
      case _CustomEdit<T>() || _RowEdit<T>():
        break;
    }
  }

  /// Whether anything changed since the last [accept].
  bool get isDirty =>
      _originals.isNotEmpty ||
      _added.isNotEmpty ||
      _removed.isNotEmpty ||
      _replaced.isNotEmpty;

  /// Keys of rows with changes since the last [accept].
  Set<String> get dirtyKeys => {
    ..._originals.keys,
    ..._added,
    ..._replaced.keys,
  };

  /// Keys of rows removed since the last [accept].
  Set<String> get removedKeys => _removed.keys.toSet();

  /// Returns whether row [key] (or specifically its [field]) has uncommitted
  /// changes since the last [accept].
  bool isDirtyAt(String key, [Object? field]) {
    if (_added.contains(key) || _replaced.containsKey(key)) return true;
    final fields = _originals[key];
    if (fields == null) return false;
    return field == null || fields.containsKey(field);
  }

  /// Returns an unmodifiable set of fields on row [key] modified since the
  /// last [accept], or an empty set when none exist.
  Set<Object> dirtyFieldsOf(String key) {
    final fields = _originals[key];
    if (fields == null || fields.isEmpty) return const <Object>{};
    return Set<Object>.unmodifiable(fields.keys);
  }

  /// Updates [field] of the item keyed [key] to [value] as an undoable step.
  ///
  /// [read] extracts the current field value and [write] returns the updated
  /// item. Returns `false` when the item is absent or the value is unchanged.
  bool setField(
    String key,
    Object field,
    Object? value, {
    required Object? Function(T item) read,
    required T Function(T item, Object? value) write,
  }) {
    ensureActive();
    final found = controller[key];
    final T item;
    if (found != null) {
      item = found;
    } else if (null is T && controller.containsKey(key)) {
      item = null as T; // A nullable T's null item.
    } else {
      return false;
    }
    final previous = read(item);
    if (_sameValue(previous, value)) return false;
    _writeField(key, field, value, read: read, write: write);
    if (_disposed) return true;
    _push(
      _FieldEdit<T>(
        key: key,
        field: field,
        before: previous,
        after: value,
        read: read,
        write: write,
      ),
    );
    return true;
  }

  void _writeField(
    String key,
    Object field,
    Object? value, {
    required Object? Function(T item) read,
    required T Function(T item, Object? value) write,
  }) {
    final found = controller[key];
    final T item;
    if (found != null) {
      item = found;
    } else if (null is T && controller.containsKey(key)) {
      item = null as T; // A nullable T's null item.
    } else {
      return;
    }
    final previous = read(item);
    final next = write(item, value);
    // In-place writes return the same instance; update re-positions it.
    controller.update(key, (_) => next);
    if (_disposed) return;
    _trackField(key, field, before: previous, after: value, write: write);
  }

  // Remembers the accepted value of [field]. An added or a replaced row has
  // none: it is dirty as a whole.
  void _trackField(
    String key,
    Object field, {
    required Object? before,
    required Object? after,
    required T Function(T item, Object? value) write,
  }) {
    if (_added.contains(key) || _replaced.containsKey(key)) return;
    final fields = _originals.putIfAbsent(key, () => {});
    if (!fields.containsKey(field)) {
      fields[field] = before;
      (_writers[key] ??= {})[field] = write;
    }
    if (_sameValue(fields[field], after)) {
      fields.remove(field);
      if (fields.isEmpty) _originals.remove(key);
    }
  }

  /// Adds [item] as an undoable step.
  ///
  /// Returns `false` if an item with the same key already exists.
  bool add(T item) {
    ensureActive();
    _keepAcceptedOrder();
    if (!controller.add(item)) return false;
    if (_disposed) return true;
    final key = controller.keyOf(item);
    _trackInsert(key, item);
    _push(_RowEdit<T>(key: key, item: item, added: true, index: null));
    return true;
  }

  /// Inserts [item] at source-order [index] as an undoable step.
  ///
  /// Redoing restores [item] at [index]. Returns `false` if an item with the
  /// same key already exists.
  bool insert(int index, T item) {
    ensureActive();
    _keepAcceptedOrder();
    if (!controller.insert(index, item)) return false;
    if (_disposed) return true;
    final key = controller.keyOf(item);
    _trackInsert(key, item);
    _push(_RowEdit<T>(key: key, item: item, added: true, index: index));
    return true;
  }

  /// Removes the row keyed [key] as an undoable step and returns the removed
  /// item, or `null` if absent.
  T? remove(String key) {
    ensureActive();
    _keepAcceptedOrder();
    final index = controller.sourceIndexOf(key);
    final removed = controller.remove(key);
    final T item;
    if (removed != null) {
      item = removed;
    } else if (index >= 0) {
      item = null as T; // A nullable T's null item.
    } else {
      return null;
    }
    if (_disposed) return item;
    // The row's field edits come back with it on undo.
    final fields = _originals[key];
    _trackRemove(key, item, fields: fields);
    _push(
      _RowEdit<T>(
        key: key,
        item: item,
        added: false,
        index: index,
        fields: fields == null ? null : Map.of(fields),
      ),
    );
    return item;
  }

  void _trackInsert(String key, T item) {
    if (_removed.containsKey(key)) {
      final (baseline, baselineFields) = _removed.remove(key)!;
      _returned.add(key);
      if (baseline != item) {
        _replaced[key] = (baseline, baselineFields);
      } else if (baselineFields != null && baselineFields.isNotEmpty) {
        _originals[key] = Map.of(baselineFields);
      }
    } else {
      _added.add(key);
    }
  }

  void _trackRemove(
    String key,
    T item, {
    Map<Object, Object?>? fields,
  }) {
    _returned.remove(key);
    if (_replaced.containsKey(key)) {
      _removed[key] = _replaced.remove(key)!;
      _originals.remove(key);
    } else if (!_added.remove(key)) {
      _removed.putIfAbsent(
        key,
        () => (item, fields == null ? null : Map.of(fields)),
      );
      _originals.remove(key);
    }
  }

  /// Adds a custom undoable step whose [redo] has already been done.
  void record({required void Function() undo, required void Function() redo}) {
    ensureActive();
    _push(_CustomEdit<T>(undo: undo, redo: redo));
  }

  /// Executes [body] as a single grouped undo step inside
  /// [CollectionController.batch].
  ///
  /// Undoing or redoing the grouped step also notifies [controller] once.
  void transaction(void Function() body) {
    ensureActive();
    if (_transaction != null) {
      body();
      return;
    }
    final edits = _transaction = <_Edit<T>>[];
    var finalized = false;
    var recorded = false;
    void commitTransaction() {
      if (finalized) return;
      finalized = true;
      _transaction = null;
      if (edits.isNotEmpty && !isDisposed) {
        _record(edits.length == 1 ? edits.single : _Group<T>(edits));
        recorded = true;
      }
    }

    try {
      _batched(() {
        try {
          body();
        } finally {
          commitTransaction();
        }
      });
    } finally {
      commitTransaction();
      if (recorded && !isDisposed) notifyChanged();
    }
  }

  void _push(_Edit<T> edit) {
    if (_applying) return;
    final transaction = _transaction;
    if (transaction != null) {
      transaction.add(edit);
      return;
    }
    _record(edit);
    notifyChanged();
  }

  void _record(_Edit<T> edit) {
    if (_operation != null) {
      _deferred.add((_acceptEpoch, edit));
      return;
    }
    _captureBranchBaseline();
    _history.record(edit);
    _sinceAccept++;
  }

  void _captureBranchBaseline() {
    if (_sinceAccept < 0) {
      final steps = _history.peekRedo(-_sinceAccept);
      _toBaseline.insertAll(0, steps);
      _sinceAccept = 0;
    }
  }

  // Serializes operation behind any currently running undo, redo, or revert.
  Future<void> _enqueue(Future<void> Function() operation) {
    Future<void> run() async {
      if (_disposed) return;
      try {
        await operation();
      } finally {
        _recordDeferred();
      }
    }

    final previous = _operation;
    final completer = Completer<void>();
    final next = completer.future;
    // Publish `_operation` before starting `run()` synchronously so any
    // re-entrant `undo`/`redo`/`revert` from a listener queues behind `next`
    // instead of running concurrently against the same history entry.
    _operation = next;
    void track(Future<void> future) {
      future
          .then(
            (_) {
              if (identical(_operation, next)) _operation = null;
              completer.complete();
            },
            onError: (Object error, StackTrace stack) {
              if (identical(_operation, next)) _operation = null;
              completer.completeError(error, stack);
            },
          )
          .ignore();
    }

    if (previous == null) {
      track(run());
    } else {
      track(previous.then((_) => run(), onError: (Object _) => run()));
    }
    return next;
  }

  void _recordDeferred() {
    while (_deferred.isNotEmpty && !_disposed) {
      final pending = List<(int, _Edit<T>)>.of(_deferred);
      _deferred.clear();
      for (final (epoch, edit) in pending) {
        if (epoch == _acceptEpoch) _captureBranchBaseline();
        _history.record(edit);
        if (epoch == _acceptEpoch) _sinceAccept++;
      }
      notifyChanged();
    }
  }

  /// Undoes the last step (see the class docs for overlapping calls).
  Future<void> undo() {
    ensureActive();
    return _enqueue(_undoNow);
  }

  /// Redoes the last undone step (see the class docs for overlapping calls).
  Future<void> redo() {
    ensureActive();
    return _enqueue(_redoNow);
  }

  Future<void> _undoNow() async {
    final epoch = _acceptEpoch;
    final undone = await _history.undo(
      (edit) => _apply(edit, forward: false),
    );
    if (_acceptEpoch == epoch && !_disposed) {
      _sinceAccept -= undone;
    }
    if (!_disposed) notifyChanged();
  }

  Future<void> _redoNow() async {
    final epoch = _acceptEpoch;
    final redone = await _history.redo(
      (edit) => _apply(edit, forward: true),
    );
    if (_acceptEpoch == epoch && !_disposed) {
      _sinceAccept += redone;
    }
    if (!_disposed) notifyChanged();
  }

  // Runs body inside controller.batch while controller is active.
  void _batched(void Function() body) =>
      controller.isDisposed ? body() : controller.batch(body);

  static Iterable<_Edit<T>> _customSteps<T>(_Edit<T> edit) => switch (edit) {
    _CustomEdit<T>() => [edit],
    _Group<T>(:final edits) => edits.expand(_customSteps<T>),
    _FieldEdit<T>() || _RowEdit<T>() => const [],
  };

  void _applyForward(_Edit<T> edit) => _apply(edit, forward: true);

  void _apply(_Edit<T> edit, {required bool forward}) {
    _applying = true;
    try {
      _batched(() => _replay(edit, forward: forward));
    } finally {
      _applying = false;
    }
  }

  void _replay(_Edit<T> edit, {required bool forward}) {
    switch (edit) {
      case _Group(:final edits):
        for (final step in forward ? edits : edits.reversed) {
          _replay(step, forward: forward);
        }
      case _CustomEdit(:final undo, :final redo):
        forward ? redo() : undo();
      case final _FieldEdit<T> field:
        _writeField(
          field.key,
          field.field,
          forward ? field.after : field.before,
          read: field.read,
          write: field.write,
        );
      case final _RowEdit<T> row:
        _keepAcceptedOrder();
        final insert = row.added == forward;
        if (insert) {
          final index = row.index;
          if (index == null || index >= controller.sourceItems.length) {
            controller.add(row.item);
          } else {
            controller.insert(index, row.item);
          }
          _trackInsert(row.key, row.item);
        } else {
          controller.remove(row.key);
          _trackRemove(row.key, row.item, fields: _originals[row.key]);
        }
    }
  }

  /// Marks the current collection state as clean while preserving undo
  /// history.
  void accept() {
    ensureActive();
    _clearTracking();
    _sinceAccept = 0;
    _toBaseline.clear();
    _acceptEpoch++;
    notifyChanged();
  }

  /// Restores the last accepted state (edited fields, added and removed
  /// rows) by undoing (or redoing) the steps since then, then clears the
  /// history.
  Future<void> revert() {
    ensureActive();
    return _enqueue(_revertNow);
  }

  Future<void> _revertNow() async {
    while (_sinceAccept > 0 && canUndo) {
      await _undoNow();
    }
    while (_sinceAccept < 0 && canRedo) {
      await _redoNow();
    }
    if (_disposed) return;
    if (_toBaseline.isNotEmpty) {
      final replay = List<_Edit<T>>.of(_toBaseline);
      _toBaseline.clear();
      for (final step in replay) {
        if (_disposed) return;
        // With steps missing from the history the rows are not at the branch
        // point, so rows and fields come from the tracked state below. Custom
        // steps are known to their own callbacks only.
        if (_sinceAccept == 0) {
          _apply(step, forward: true);
        } else {
          _customSteps(step).forEach(_applyForward);
        }
      }
    }
    if (_disposed) return;
    // When more than `maxEntries` edits occurred since the last accept, undo
    // history stops early with `_sinceAccept != 0`; restore any remaining
    // baseline state for rows not touched by concurrent deferred edits.
    if (_sinceAccept != 0 &&
        (isDirty || _returned.isNotEmpty) &&
        !controller.isDisposed) {
      _applying = true;
      try {
        _batched(_restoreRemainingBaseline);
      } finally {
        _applying = false;
      }
    }
    if (_disposed) return;
    _history.clear();
    _sinceAccept = 0;
    _toBaseline.clear();
    _clearTracking();
    // Preserve dirty tracking for concurrent edits queued while revert ran.
    for (final (epoch, edit) in _deferred) {
      if (epoch == _acceptEpoch) _retrackDirty(edit);
    }
    notifyChanged();
  }

  Set<String> _deferredKeys() {
    if (_deferred.isEmpty) return const {};
    final keys = <String>{};
    void collect(_Edit<T> edit) {
      switch (edit) {
        case _Group(:final edits):
          edits.forEach(collect);
        case _CustomEdit():
          break;
        case final _FieldEdit<T> field:
          keys.add(field.key);
        case final _RowEdit<T> row:
          keys.add(row.key);
      }
    }

    for (final (_, edit) in _deferred) {
      collect(edit);
    }
    return keys;
  }

  void _restoreRemainingBaseline() {
    final skip = _deferredKeys();
    for (final key in List<String>.of(_added)) {
      if (skip.contains(key)) continue;
      controller.remove(key);
    }
    if (_acceptedOrder case final order?) _restoreRows(order, skip);
    for (final MapEntry(:key, value: fields) in _originals.entries) {
      if (skip.contains(key)) continue;
      if (!controller.containsKey(key)) continue;
      controller.update(key, (current) => _withFields(key, current, fields));
    }
  }

  // Puts every removed, replaced or returned row back behind the row it
  // followed in the accepted [order].
  void _restoreRows(List<String> order, Set<String> skip) {
    String? previous;
    for (final key in order) {
      final accepted = _removed[key] ?? _replaced[key];
      if ((accepted != null || _returned.contains(key)) &&
          !skip.contains(key)) {
        final current = controller.remove(key);
        final item = accepted == null
            ? current as T
            : _withFields(key, accepted.$1, accepted.$2);
        final at = previous == null
            ? 0
            : controller.sourceIndexOf(previous) + 1;
        controller.insert(at, item);
      }
      if (controller.containsKey(key)) previous = key;
    }
  }

  T _withFields(String key, T item, Map<Object, Object?>? fields) {
    var restored = item;
    for (final MapEntry(key: field, :value) in (fields ?? const {}).entries) {
      if (_writers[key]?[field] case final write?) {
        restored = write(restored, value);
      }
    }
    return restored;
  }

  void _retrackDirty(_Edit<T> edit) {
    switch (edit) {
      case _Group(:final edits):
        edits.forEach(_retrackDirty);
      case _CustomEdit():
        break;
      case final _FieldEdit<T> field:
        _trackField(
          field.key,
          field.field,
          before: field.before,
          after: field.after,
          write: field.write,
        );
      case final _RowEdit<T> row:
        if (row.added) {
          _trackInsert(row.key, row.item);
        } else {
          _trackRemove(row.key, row.item, fields: row.fields);
        }
    }
  }

  /// Permanently closes this edit buffer via [close], disposes its undo/redo
  /// history, clears pending transactions and dirty state, and removes all
  /// listeners.
  ///
  /// Idempotent when called more than once; borrowed [CollectionController]
  /// remains open for its owner.
  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _history.dispose();
    _transaction = null;
    _deferred.clear();
    _clearTracking();
    _sinceAccept = 0;
    _toBaseline.clear();
    super.dispose();
    close();
  }
}

sealed class _Edit<T> {
  const _Edit();
}

final class _Group<T> extends _Edit<T> {
  const _Group(this.edits);
  final List<_Edit<T>> edits;
}

final class _CustomEdit<T> extends _Edit<T> {
  const _CustomEdit({required this.undo, required this.redo});
  final void Function() undo;
  final void Function() redo;
}

final class _FieldEdit<T> extends _Edit<T> {
  const _FieldEdit({
    required this.key,
    required this.field,
    required this.before,
    required this.after,
    required this.read,
    required this.write,
  });
  final String key;
  final Object field;
  final Object? before;
  final Object? after;
  final Object? Function(T item) read;
  final T Function(T item, Object? value) write;
}

final class _RowEdit<T> extends _Edit<T> {
  const _RowEdit({
    required this.key,
    required this.item,
    required this.added,
    required this.index,
    this.fields,
  });
  final String key;
  final T item;
  final bool added;
  final int? index;

  // Original values of the row's edited fields captured at removal time.
  final Map<Object, Object?>? fields;
}

class _UndoHistory<E> {
  _UndoHistory({required this.maxEntries}) {
    if (maxEntries <= 0) {
      throw ArgumentError.value(maxEntries, 'maxEntries', 'Must be positive');
    }
  }

  final int maxEntries;
  final _undo = ListQueue<E>();
  final _redo = ListQueue<E>();
  int _revision = 0;
  bool _disposed = false;

  int get undoCount => _undo.length;
  int get redoCount => _redo.length;
  E? get lastUndo => _undo.isEmpty ? null : _undo.last;
  E? get lastRedo => _redo.isEmpty ? null : _redo.last;

  /// Returns up to the next [count] redo entries in forward replay order
  /// (top of redo stack first).
  List<E> peekRedo(int count) {
    if (count <= 0 || _redo.isEmpty) return const [];
    final available = count < _redo.length ? count : _redo.length;
    final list = _redo.toList(growable: false);
    return [
      for (var i = 0; i < available; i++) list[list.length - 1 - i],
    ];
  }

  void record(E entry) {
    if (_disposed) throw StateError('Undo history is disposed');
    _revision++;
    _redo.clear();
    if (_undo.length == maxEntries) {
      _undo.removeFirst();
    }
    _undo.addLast(entry);
  }

  Future<int> undo(FutureOr<void> Function(E entry) action) =>
      _move(_undo, _redo, action);

  Future<int> redo(FutureOr<void> Function(E entry) action) =>
      _move(_redo, _undo, action);

  Future<int> _move(
    ListQueue<E> source,
    ListQueue<E> destination,
    FutureOr<void> Function(E entry) action,
  ) async {
    if (_disposed) throw StateError('Undo history is disposed');
    if (source.isEmpty) return 0;
    final revision = _revision;
    final entry = source.last;
    await action(entry);
    if (_disposed || revision != _revision) return 1;
    source.removeLast();
    destination.addLast(entry);
    return 1;
  }

  void clear() {
    if (_disposed) return;
    _revision++;
    _undo.clear();
    _redo.clear();
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _revision++;
    _undo.clear();
    _redo.clear();
  }
}
