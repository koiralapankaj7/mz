import 'dart:async';
import 'dart:collection';

import '../core/core.dart';
import 'collection_controller.dart';

/// Undoable edits of a [CollectionController]'s items, with dirty tracking
/// against the last accepted state.
///
/// Field edits go through [setField] with a `read` / `write` pair (immutable
/// items return a copy from `write`; mutable items may change in place and
/// return themselves). Row additions and removals go through [add] and
/// [remove]. [transaction] groups edits into one undo step and [record] adds
/// custom undoable steps. History is kept in a bounded undo/redo stack;
/// [undo] and [redo] complete asynchronously.
///
/// [undo], [redo] and [revert] run one at a time: one called while another
/// is in flight runs after it (they never throw for overlapping). An edit
/// made meanwhile changes the collection at once and is recorded when the
/// operation in flight finishes, before any queued one runs, so steps are
/// undone in the order they changed the collection: `undo(); undo();
/// remove(k)` without awaiting undoes one step, removes `k`, then undoes
/// that removal.
///
/// [dispose] is terminal: it drops the history and dirty state, and later
/// edits, [record], [transaction], [undo], [redo] and [revert] throw a
/// [StateError] without touching the controller.
class CollectionEdits<T> with ChangeListenable {
  /// Edits of [controller], keeping up to [maxEntries] undo steps.
  CollectionEdits(this.controller, {int maxEntries = 100})
    : _history = _UndoHistory<_Edit<T>>(maxEntries: maxEntries);

  /// The edited collection.
  final CollectionController<T> controller;

  final _UndoHistory<_Edit<T>> _history;

  /// Original values by key and field, for edited fields.
  final Map<String, Map<Object, Object?>> _originals = {};

  /// Keys added since the last [accept] (dirty as whole rows).
  final Set<String> _added = {};

  /// Rows removed since the last [accept], with their original items.
  final Map<String, T> _removed = {};

  List<_Edit<T>>? _transaction;
  bool _disposed = false;
  bool _applying = false;

  /// The last queued undo, redo or revert while one is in flight.
  Future<void>? _operation;

  /// Edits made while an operation is in flight, recorded when it ends.
  final List<_Edit<T>> _deferred = [];

  /// Undo steps between the accepted state and now (negative after undoing
  /// past it).
  int _sinceAccept = 0;

  /// Whether a step can be undone.
  bool get canUndo => _history.undoCount > 0;

  /// Whether an undone step can be redone.
  bool get canRedo => _history.redoCount > 0;

  /// The steps [undo] can undo.
  int get undoCount => _history.undoCount;

  /// The undone steps [redo] can redo.
  int get redoCount => _history.redoCount;

  /// The fields ([setField]'s `field`) the step [undo] undoes next writes,
  /// or with [redo], the step [redo] redoes next; none for a step that
  /// only adds or removes rows ([add], [remove]) or a [record]ed one, and
  /// when there is no step. A host that no longer edits some fields (a
  /// table whose editing was turned off) can leave such a step alone.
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
      _originals.isNotEmpty || _added.isNotEmpty || _removed.isNotEmpty;

  /// Keys of rows with changes since the last [accept].
  Set<String> get dirtyKeys => {..._originals.keys, ..._added};

  /// Keys of rows removed since the last [accept].
  Set<String> get removedKeys => _removed.keys.toSet();

  /// Whether the row [key] (or its [field]) changed since the last
  /// [accept].
  bool isDirtyAt(String key, [Object? field]) {
    if (_added.contains(key)) return true;
    final fields = _originals[key];
    if (fields == null) return false;
    return field == null || fields.containsKey(field);
  }

  /// Fields of row [key] that changed since the last [accept], or an empty
  /// set when the row has no dirty field edits.
  Set<Object> dirtyFieldsOf(String key) {
    final fields = _originals[key];
    if (fields == null || fields.isEmpty) return const <Object>{};
    return Set<Object>.unmodifiable(fields.keys);
  }

  /// Sets [field] of the item with [key] to [value]: [read] gives the
  /// field's current value, [write] returns the item with the new value.
  /// Returns false when the item is absent or the value is unchanged.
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
    if (previous == value) return false;
    _writeField(key, field, value, read: read, write: write);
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
    if (!_added.contains(key)) {
      final fields = _originals.putIfAbsent(key, () => {});
      if (!fields.containsKey(field)) fields[field] = previous;
      if (fields[field] == value) {
        fields.remove(field);
        if (fields.isEmpty) _originals.remove(key);
      }
    }
    final next = write(item, value);
    // In-place writes return the same instance; update re-positions it.
    controller.update(key, (_) => next);
  }

  /// Adds [item] as an undoable step. Returns false for a duplicate key.
  bool add(T item) {
    ensureActive();
    if (!controller.add(item)) return false;
    final key = controller.keyOf(item);
    if (!_unremove(key)) _added.add(key);
    _push(_RowEdit<T>(key: key, item: item, added: true, index: null));
    return true;
  }

  /// Inserts [item] at [index] of the source order as an undoable step (a
  /// redo puts it back there). Returns false for a duplicate key.
  bool insert(int index, T item) {
    ensureActive();
    if (!controller.insert(index, item)) return false;
    final key = controller.keyOf(item);
    if (!_unremove(key)) _added.add(key);
    _push(_RowEdit<T>(key: key, item: item, added: true, index: index));
    return true;
  }

  /// Removes the row [key] as an undoable step; returns the removed item.
  T? remove(String key) {
    ensureActive();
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
    // The row's field edits come back with it on undo.
    final fields = _originals[key];
    if (!_added.remove(key)) {
      _removed.putIfAbsent(key, () => item);
      _originals.remove(key);
    }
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

  /// Takes [key] out of the removed rows; whether it was there (by count:
  /// a nullable T's null item is removed as null).
  bool _unremove(String key) {
    final count = _removed.length;
    _removed.remove(key);
    return _removed.length != count;
  }

  /// Adds a custom undoable step whose [redo] has already been done.
  void record({required void Function() undo, required void Function() redo}) {
    ensureActive();
    _push(_CustomEdit<T>(undo: undo, redo: redo));
  }

  /// Runs [body]; its edits become one undo step, and the [controller]
  /// notifies once for them ([CollectionController.batch]). Undoing or
  /// redoing the step notifies once too.
  void transaction(void Function() body) {
    ensureActive();
    if (_transaction != null) {
      body();
      return;
    }
    final edits = _transaction = <_Edit<T>>[];
    try {
      _batched(body);
    } finally {
      _transaction = null;
      if (edits.isNotEmpty && !isDisposed) {
        _record(edits.length == 1 ? edits.single : _Group<T>(edits));
      }
      notifyChanged();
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
      _deferred.add(edit);
      return;
    }
    _history.record(edit);
    _sinceAccept++;
  }

  /// Runs [operation] now, or after the operations already queued.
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
    final next = previous == null
        ? run()
        : previous.then((_) => run(), onError: (Object _) => run());
    _operation = next;
    void done() {
      if (identical(_operation, next)) _operation = null;
    }

    // The caller gets the error; the queue only needs to know it ended.
    next.then((_) => done(), onError: (Object _) => done()).ignore();
    return next;
  }

  void _recordDeferred() {
    if (_deferred.isEmpty || _disposed) return;
    for (final edit in _deferred) {
      _history.record(edit);
      _sinceAccept++;
    }
    _deferred.clear();
    notifyChanged();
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
    _sinceAccept -= await _history.undo(
      (edit) => _apply(edit, forward: false),
    );
    notifyChanged();
  }

  Future<void> _redoNow() async {
    _sinceAccept += await _history.redo(
      (edit) => _apply(edit, forward: true),
    );
    notifyChanged();
  }

  /// Runs [body] as one change of the [controller] while it is open.
  void _batched(void Function() body) =>
      controller.isDisposed ? body() : controller.batch(body);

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
        final insert = row.added == forward;
        if (insert) {
          final index = row.index;
          if (index == null || index >= controller.sourceItems.length) {
            controller.add(row.item);
          } else {
            controller.insert(index, row.item);
          }
          if (!_unremove(row.key)) _added.add(row.key);
          if (row.fields case final fields? when !_added.contains(row.key)) {
            _originals[row.key] = Map.of(fields);
          }
        } else {
          controller.remove(row.key);
          if (!_added.remove(row.key)) {
            _removed[row.key] = row.item;
            _originals.remove(row.key);
          }
        }
    }
  }

  /// Makes the current state the clean state: no row is dirty. Undo history
  /// is kept.
  void accept() {
    _originals.clear();
    _added.clear();
    _removed.clear();
    _sinceAccept = 0;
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
    _history.clear();
    _sinceAccept = 0;
    _originals.clear();
    _added.clear();
    _removed.clear();
    notifyChanged();
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _history.dispose();
    _transaction = null;
    _deferred.clear();
    _originals.clear();
    _added.clear();
    _removed.clear();
    _sinceAccept = 0;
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

  /// The row's edited fields' original values when it was removed.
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
