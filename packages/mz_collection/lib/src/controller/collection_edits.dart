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
/// `maxEntries`.
///
/// An [undo], [redo], or [revert] is done when the call returns, and its future
/// is complete. One asked for by a callback or a listener of a running one
/// follows as soon as that one is done. When a callback throws, the future has
/// its error, and the steps of its [transaction] that were done before it are
/// put back, so it can be tried again as a whole.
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

  // The undos, redos and reverts asked for and not begun yet.
  final _steps = Queue<({void Function() run, Completer<void> done})>();
  bool _stepping = false;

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
        _record(
          edits.length == 1 ? edits.single : _Group<T>(edits, isDone: true),
        );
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

  // Runs [step] whole, so that no edit falls into the middle of it: now, or
  // behind the one that is running and whose callback or listener asked.
  Future<void> _run(void Function() step) {
    final done = Completer<void>();
    _steps.add((run: step, done: done));
    if (_stepping) return done.future;
    _stepping = true;
    while (_steps.isNotEmpty) {
      final (:run, :done) = _steps.removeFirst();
      try {
        if (!_disposed) run();
        done.complete();
      } on Object catch (error, stack) {
        done.completeError(error, stack);
      }
    }
    _stepping = false;
    return done.future;
  }

  /// Undoes the last step (see the class docs for overlapping calls).
  Future<void> undo() {
    ensureActive();
    return _run(() => _move(forward: false, notify: true));
  }

  /// Redoes the last undone step (see the class docs for overlapping calls).
  Future<void> redo() {
    ensureActive();
    return _run(() => _move(forward: true, notify: true));
  }

  void _move({required bool forward, bool notify = false}) {
    final epoch = _acceptEpoch;
    final bool moved;
    try {
      moved = _history.move(
        (edit) => _apply(edit, forward: forward),
        forward: forward,
      );
    } on Object {
      if (!_disposed) {
        _split(forward: forward, accepted: _acceptEpoch != epoch);
        if (notify) notifyChanged();
      }
      rethrow;
    }
    if (_disposed) return;
    if (moved && _acceptEpoch == epoch) _sinceAccept += forward ? 1 : -1;
    if (notify) notifyChanged();
  }

  // Makes two steps of one that threw and could not be put back either, so that
  // the history knows no half done ones.
  void _split({required bool forward, required bool accepted}) {
    final edit = forward ? _history.lastRedo : _history.lastUndo;
    if (edit is! _Group<T> || edit.isWhole) return;
    final _Group(:edits, :done) = edit;
    _history.split(
      _Group(edits.sublist(0, done), isDone: true),
      _Group(edits.sublist(done), isDone: false),
      forward: forward,
    );
    if (accepted) return;
    if (forward ? _sinceAccept >= 0 : _sinceAccept <= 0) {
      _sinceAccept += forward ? 1 : -1;
    }
  }

  // Runs body inside controller.batch while controller is active.
  void _batched(void Function() body) =>
      controller.isDisposed ? body() : controller.batch(body);

  // The custom steps in [edit].
  static Iterable<_Edit<T>> _customSteps<T>(_Edit<T> edit) => switch (edit) {
    _CustomEdit<T>() => [edit],
    _Group<T>(:final edits) => edits.expand(_customSteps<T>),
    _FieldEdit<T>() || _RowEdit<T>() => const [],
  };

  void _apply(_Edit<T> edit, {required bool forward}) {
    final applying = _applying;
    _applying = true;
    try {
      _batched(() => _replay(edit, forward: forward));
    } finally {
      _applying = applying;
    }
  }

  void _replay(_Edit<T> edit, {required bool forward}) {
    switch (edit) {
      case _Group(:final edits):
        void moveTo(int end) {
          while (edit.done != end) {
            final forward = edit.done < end;
            _replay(
              edits[forward ? edit.done : edit.done - 1],
              forward: forward,
            );
            edit.done += forward ? 1 : -1;
          }
        }

        final start = edit.done;
        try {
          moveTo(forward ? edits.length : 0);
        } on Object {
          // Back to a whole step, so that the rows and the history agree.
          try {
            moveTo(start);
          } on Object catch (error, stack) {
            Zone.current.handleUncaughtError(error, stack);
          }
          rethrow;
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
  /// history. [controller] notifies once.
  Future<void> revert() {
    ensureActive();
    return _run(() {
      _batched(() {
        _applying = true;
        try {
          _restoreAccepted();
        } finally {
          _applying = false;
        }
      });
      if (!_disposed) notifyChanged();
    });
  }

  void _restoreAccepted() {
    while (_sinceAccept > 0 && canUndo) {
      _move(forward: false);
    }
    while (_sinceAccept < 0 && canRedo) {
      _move(forward: true);
    }
    // With steps missing from the history the rows are not at the branch
    // point, so rows and fields come from the tracked state below. Custom
    // steps are known to their own callbacks only.
    if (_sinceAccept != 0) {
      final custom = [..._toBaseline.expand(_customSteps<T>)];
      _toBaseline
        ..clear()
        ..addAll(custom);
    }
    while (_toBaseline.isNotEmpty) {
      final next = _toBaseline.first;
      try {
        _apply(next, forward: true);
      } on Object {
        if (next is _Group<T> && !next.isWhole && _toBaseline.isNotEmpty) {
          _toBaseline.first = _Group(
            next.edits.sublist(next.done),
            isDone: false,
          );
        }
        rethrow;
      }
      if (_disposed) return;
      // A callback that accepts clears these steps. One that throws leaves its
      // own for the next revert, but not those done before it.
      if (_toBaseline.isNotEmpty) _toBaseline.removeAt(0);
    }
    if (_disposed) return;
    // The history holds the last `maxEntries` steps only.
    if (_sinceAccept != 0 && !controller.isDisposed) _restoreTracked();
    _history.clear();
    _sinceAccept = 0;
    _toBaseline.clear();
    _clearTracking();
  }

  void _restoreTracked() {
    _added.forEach(controller.remove);
    if (_acceptedOrder case final order?) _restoreRows(order);
    for (final MapEntry(:key, value: fields) in _originals.entries) {
      if (!controller.containsKey(key)) continue;
      controller.update(key, (current) => _withFields(key, current, fields));
    }
  }

  // Puts every removed, replaced or returned row back behind the row it
  // followed in the accepted [order].
  void _restoreRows(List<String> order) {
    String? previous;
    for (final key in order) {
      final accepted = _removed[key] ?? _replaced[key];
      if (accepted != null || _returned.contains(key)) {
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
  _Group(this.edits, {required bool isDone}) : done = isDone ? edits.length : 0;
  final List<_Edit<T>> edits;

  // How many of them are done: all or none, but while a step runs or after a
  // callback threw and those before it could not be put back either.
  int done;

  bool get isWhole => done == 0 || done == edits.length;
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
    _redo.clear();
    if (_undo.length >= maxEntries) {
      _undo.removeFirst();
    }
    _undo.addLast(entry);
  }

  /// Moves the last undo step, or with [forward] the last redo step, to the
  /// other side once [action] has applied it. Returns whether it did.
  bool move(void Function(E entry) action, {required bool forward}) {
    if (_disposed) throw StateError('Undo history is disposed');
    final (source, destination) = forward ? (_redo, _undo) : (_undo, _redo);
    if (source.isEmpty) return false;
    final entry = source.last;
    action(entry);
    if (_disposed) return false;
    source.removeLast();
    destination.addLast(entry);
    return true;
  }

  /// Puts two steps in the place of the last undo step, or with [forward] of
  /// the last redo step: [done], to undo, and [undone], to redo.
  void split(E done, E undone, {required bool forward}) {
    (forward ? _redo : _undo).removeLast();
    _undo.addLast(done);
    _redo.addLast(undone);
  }

  void clear() {
    if (_disposed) return;
    _undo.clear();
    _redo.clear();
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _undo.clear();
    _redo.clear();
  }
}
