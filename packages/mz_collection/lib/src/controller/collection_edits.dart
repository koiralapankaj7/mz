import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;

import 'package:meta/meta.dart';

import '../core/core.dart';
import 'collection_controller.dart';

/// One field of the items of a collection: how to read it, and how to write it.
///
/// Fields with the same [id] are the same field.
///
/// ```dart
/// final title = ItemField<Task>(
///   id: 'title',
///   read: (task) => task.title,
///   write: (task, value) => task.copyWith(title: value! as String),
/// );
/// ```
@immutable
final class ItemField<T> {
  /// Creates a field.
  const ItemField({required this.id, required this.read, required this.write});

  /// Names the field.
  final Object id;

  /// Returns the value of the field in an item.
  final Object? Function(T item) read;

  /// Returns the item with another value of the field: a copy, or the item
  /// itself when it was changed in place.
  final T Function(T item, Object? value) write;

  /// Whether a field that has [a] keeps its value when it gets [b].
  ///
  /// The two are equal, both not a number, or lists, sets or maps with the same
  /// content. For values of another class without an `==` of its own, only the
  /// very same object is the same value.
  static bool areSame(Object? a, Object? b) =>
      a == b ||
      switch ((a, b)) {
        (final double a, final double b) => a.isNaN && b.isNaN,
        (final List<Object?> a, final List<Object?> b) =>
          a.length == b.length &&
              a.indexed.every((it) => areSame(it.$2, b[it.$1])),
        (final Set<Object?> a, final Set<Object?> b) =>
          a.length == b.length && a.containsAll(b),
        (final Map<Object?, Object?> a, final Map<Object?, Object?> b) =>
          a.length == b.length &&
              a.entries.every(
                (it) => b.containsKey(it.key) && areSame(it.value, b[it.key]),
              ),
        _ => false,
      };

  @override
  bool operator ==(Object other) => other is ItemField<T> && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'ItemField($id)';
}

/// A value to put into one field of one item.
@immutable
final class FieldChange<T> {
  /// Creates a change of [field] of the item keyed [key].
  const FieldChange(this.key, this.field, this.value);

  /// The key of the item.
  final String key;

  /// The field to write.
  final ItemField<T> field;

  /// The value to write.
  final Object? value;

  /// This change of an item that is keyed [key] now.
  FieldChange<T> withKey(String key) => FieldChange(key, field, value);

  @override
  String toString() => 'FieldChange($key, ${field.id}: $value)';
}

/// Undoable edits over a [CollectionController]'s items with dirty tracking
/// against the last accepted baseline.
///
/// Field edits flow through [setFields], or [setField] for one of them
/// (immutable items return a copy from [ItemField.write]; mutable items may
/// mutate in place and return themselves). Row additions and removals flow
/// through [add], [insert], and [remove]. [transaction] groups multiple edits
/// into one undo step, and [record] appends custom undoable steps. History is
/// bounded by `maxEntries`.
///
/// An [undo] puts back what the fields of the step held when it was made, and
/// a [redo] what they held when it was undone. [revert] puts back what each
/// field held when it was changed first since the last [accept]. These are new
/// values, written over whatever is there by then, also over one of somebody
/// else.
///
/// Edits, [undo], [redo] and [revert] put the values of fields into the rows
/// through one function. An application that saves its edits passes its own, so
/// that undoing an edit saves the value from before, and tells with [settle]
/// and [forget] what became of each. An edit that was refused counts as if it
/// had never been made: it is no step, and what was made on it was made on what
/// was there before. Nothing else that a server answers or sends changes where
/// a step leads.
///
/// An [undo], [redo], or [revert] is done when the call returns, and its future
/// is complete. One asked for by a callback or a listener of a running one, or
/// of an edit or a [transaction] that is being made, follows as soon as that
/// one is done. When a callback throws, the future has its error, and the steps
/// of its [transaction] that were done before it are put back, so it can be
/// tried again as a whole.
///
/// An edit that a listener of [controller] makes of another one belongs to its
/// step, and so does one that a callback or a listener of an [undo] or a [redo]
/// makes: it is no step of its own.
///
/// The edits of a row that goes on under another key
/// ([CollectionController.rekey]) go on with it.
///
/// Calling [dispose] is terminal and idempotent: it releases undo history and
/// dirty tracking, and subsequent writes, [record], [transaction], [undo],
/// [redo], or [revert] throw a [StateError] without mutating [controller].
///
/// ```dart
/// final edits = CollectionEdits<Task>(controller);
/// final title = ItemField<Task>(
///   id: 'title',
///   read: (t) => t.title,
///   write: (t, v) => (id: t.id, title: v! as String),
/// );
/// edits.setFields([FieldChange('t1', title, 'Updated')]);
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
  /// [maxEntries] must be positive and defaults to `100`. [write] puts the
  /// values of fields into the rows, instead of this tracker doing so. What
  /// becomes of them is told with [settle] and [forget].
  CollectionEdits(
    this.controller, {
    int maxEntries = 100,
    void Function(List<FieldChange<T>> changes)? write,
  }) : _writer = write,
       _history = _UndoHistory<T>(maxEntries: maxEntries) {
    if (!controller.isDisposed) controller.addKeyListener(_onKeyChanged);
  }

  /// The [CollectionController] mutated by this edit tracker.
  final CollectionController<T> controller;

  final void Function(List<FieldChange<T>> changes)? _writer;
  final _UndoHistory<T> _history;

  // What puts the accepted value back into each edited field, by item key and
  // field.
  final Map<String, Map<Object, FieldChange<T>>> _originals = {};

  // Keys added since the last accept (dirty as whole rows).
  final Set<String> _added = {};

  // Rows removed since the last accept, paired with their original items and
  // pre-removal original fields.
  final Map<String, (T, Map<Object, FieldChange<T>>?)> _removed = {};
  final Map<String, (T, Map<Object, FieldChange<T>>?)> _replaced = {};

  // Accepted rows removed and put back since the last accept, perhaps in
  // another place.
  final Set<String> _returned = {};

  // Every key in the accepted source order, taken before the first row is
  // added or removed.
  List<String>? _acceptedOrder;

  // The rows that a callback or a listener of an undo or a redo edited. That
  // is no step.
  final _editedByCallbacks = <String>{};

  // Whether a custom step was recorded or replayed since the last accept.
  bool _hadCustom = false;

  void _keepAcceptedOrder() => _acceptedOrder ??= [
    for (final item in controller.sourceItems) controller.keyOf(item),
  ];

  void _clearTracking() {
    _originals.clear();
    _added.clear();
    _removed.clear();
    _replaced.clear();
    _returned.clear();
    _acceptedOrder = null;
    _editedByCallbacks.clear();
    _hadCustom = false;
    _invalidateCache();
  }

  // The edits of the step that is being made.
  List<_Edit<T>>? _transaction;

  // The changes that are being written now, and what became of some already.
  final _beingWritten = <FieldChange<T>>{};
  final _told = <bool Function()>[];

  // The changes of each field that can still be refused, by item key and field.
  final Map<String, Map<Object, _Unsettled<T>>> _unsettled = {};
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

  // Monotonic step order for original user steps and revert waves.
  int _stepOrder = 0;
  int _revertOrder = 0;
  int _activeRevertGroup = 0;
  bool _maybeIdle = false;

  // Monotonic counter bumped on any edit-state change, paired with
  // [CollectionController.dataVersion] to cache the next undo and redo steps.
  int _editsVersion = 0;
  int _undoCacheData = -1;
  int _undoCacheEdits = -1;
  _Edit<T>? _cachedUndo;
  int _redoCacheData = -1;
  int _redoCacheEdits = -1;
  _Edit<T>? _cachedRedo;

  void _invalidateCache() {
    _editsVersion++;
    _cachedUndo = null;
    _cachedRedo = null;
  }

  static bool _sameValue(Object? a, Object? b) => ItemField.areSame(a, b);

  /// Whether at least one step can be undone.
  bool get canUndo => _next(redo: false) != null;

  /// Whether at least one undone step can be redone.
  bool get canRedo => _next(redo: true) != null;

  /// Number of steps currently available to [undo].
  int get undoCount => _count(redo: false);

  /// Number of undone steps currently available to [redo].
  int get redoCount => _count(redo: true);

  /// Returns the fields touched by the next [undo] step, or by the next [redo]
  /// step when [redo] is `true`.
  ///
  /// Yields nothing for row-only steps ([add], [insert], [remove]), custom
  /// [record] steps, or when no step is available.
  Iterable<Object> nextStepFields({bool redo = false}) sync* {
    final edit = _next(redo: redo);
    if (edit == null) return;
    yield* {
      for (final step in _fieldsEditsIn(edit))
        for (final edit in step.left.values) edit.field.id,
    };
  }

  // The step that the next undo or, with [redo], the next redo comes to. It
  // passes those that would change nothing, as an edit that was refused.
  _Edit<T>? _next({required bool redo}) {
    final dataVersion = controller.dataVersion;
    final editsVersion = _editsVersion;
    if (redo) {
      if (_redoCacheData == dataVersion && _redoCacheEdits == editsVersion) {
        return _cachedRedo;
      }
      final step = _findNext(redo: true);
      _redoCacheData = dataVersion;
      _redoCacheEdits = editsVersion;
      return _cachedRedo = step;
    }
    if (_undoCacheData == dataVersion && _undoCacheEdits == editsVersion) {
      return _cachedUndo;
    }
    final step = _findNext(redo: false);
    _undoCacheData = dataVersion;
    _undoCacheEdits = editsVersion;
    return _cachedUndo = step;
  }

  _Edit<T>? _findNext({required bool redo}) => _history
      .side(redo: redo)
      .where((step) => _changesRows(step, redo: redo))
      .firstOrNull;

  int _count({required bool redo}) => _history
      .side(redo: redo)
      .skipWhile((step) => !_changesRows(step, redo: redo))
      .where((step) => !_isIdle(step))
      .length;

  bool _changesRows(_Edit<T> step, {required bool redo}) => _editsIn(step).any(
    (edit) => edit is! _FieldsEdit<T> || _changesFields(edit, redo: redo),
  );

  bool _changesFields(_FieldsEdit<T> step, {required bool redo}) {
    final left = step.left;
    if (left.isEmpty || controller.isSourceEmpty) return false;
    final membership = controller.membershipVersion;
    if (step._absentAt == membership) return false;
    if (step._hint case final cell?) {
      if (left[cell] case final edit?) {
        if (_changesRow(cell.$1, edit, redo: redo)) return true;
      } else {
        step._hint = null;
      }
    }
    var hasPresent = false;
    for (final MapEntry(key: cell, value: edit) in left.entries) {
      if (!controller.containsKey(cell.$1)) continue;
      hasPresent = true;
      if (_changesRow(cell.$1, edit, redo: redo)) {
        step._hint = cell;
        return true;
      }
    }
    if (!hasPresent) {
      step._hint = null;
      step._absentAt = membership;
    }
    return false;
  }

  bool _changesRow(String key, _FieldEdit<T> edit, {required bool redo}) {
    if (edit.isOut || !controller.containsKey(key)) return false;
    final shown = _shownIn(key, edit.field);
    if (shown == null) return false;
    final to = (redo ? edit.after : edit.before).now;
    return !_sameValue(shown.now.value, to.value);
  }

  static bool _isIdle<T>(_Edit<T> step) => _editsIn(step).every(
    (edit) =>
        edit is _FieldsEdit<T> && edit.left.values.every((it) => it.isIdle),
  );

  bool _isFieldDirty(String key, FieldChange<T> original) {
    if (controller.isDisposed) return true;
    final row = _find(key);
    if (row == null) return true;
    final accepted =
        _unsettled[key]?[original.field.id]?.accepted.now.value ??
        original.value;
    return !_sameValue(original.field.read(row.item), accepted);
  }

  /// Whether anything changed since the last [accept].
  bool get isDirty =>
      _added.isNotEmpty ||
      _removed.isNotEmpty ||
      _replaced.isNotEmpty ||
      _originals.entries.any(
        (row) => row.value.values.any((it) => _isFieldDirty(row.key, it)),
      );

  /// Keys of rows with changes since the last [accept].
  Set<String> get dirtyKeys => {
    for (final MapEntry(:key, value: fields) in _originals.entries)
      if (fields.values.any((it) => _isFieldDirty(key, it))) key,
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
    if (field != null) {
      final original = fields[field];
      return original != null && _isFieldDirty(key, original);
    }
    return fields.values.any((it) => _isFieldDirty(key, it));
  }

  /// Returns an unmodifiable set of fields on row [key] modified since the
  /// last [accept], or an empty set when none exist.
  Set<Object> dirtyFieldsOf(String key) {
    final fields = _originals[key];
    if (fields == null || fields.isEmpty) return const <Object>{};
    final dirty = {
      for (final MapEntry(key: id, value: original) in fields.entries)
        if (_isFieldDirty(key, original)) id,
    };
    return dirty.isEmpty ? const <Object>{} : Set<Object>.unmodifiable(dirty);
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
  }) => setFields([
    FieldChange(key, ItemField(id: field, read: read, write: write), value),
  ]);

  /// Makes [changes] as one undoable step.
  ///
  /// Changes of absent items and changes to the value a field has already are
  /// left out. Returns `false` when none is left. A field can go on showing a
  /// value that was refused. That one can be set again.
  bool setFields(Iterable<FieldChange<T>> changes) {
    ensureActive();
    final last = _transaction?.lastOrNull;
    final step = last is _FieldsEdit<T>
        ? last
        : _FieldsEdit<T>(order: ++_stepOrder);
    // The last change of a field is the one that counts.
    final byField = {
      for (final change in changes) (change.key, change.field.id): change,
    };
    final written = <_StepChange<T>>[];
    for (final FieldChange(:key, :field, :value) in byField.values) {
      final row = _find(key);
      if (row == null) continue;
      final shown = field.read(row.item);
      final unsettled = _unsettled[key]?[field.id];
      if (_sameValue(shown, value) && !(unsettled?.isRefused(shown) ?? false)) {
        continue;
      }
      final over = unsettled?.showing(shown) ?? _Value(shown);
      written.add(_StepChange(key, field, _Turn.edit(value, over: over)));
    }
    if (written.isEmpty) return false;
    _edit(() {
      _write(written);
      if (_disposed) return;
      // What a callback of an undo or a redo changes is no step.
      if (_applying) {
        _editedByCallbacks.addAll([for (final change in written) change.key]);
      } else {
        written.forEach(step.add);
        if (!identical(step, last)) _transaction!.add(step);
      }
      _settleTold();
    });
    return true;
  }

  // The row keyed [key], or `null` when there is none. A nullable T can hold a
  // null item.
  ({T item})? _find(String key) => switch (controller[key]) {
    final item? => (item: item),
    null when null is T && controller.containsKey(key) => (item: null as T),
    null => null,
  };

  // What a field shows, or `null` when its row is absent.
  _Value<T>? _shownIn(String key, ItemField<T> field) {
    final row = _find(key);
    if (row == null) return null;
    final value = field.read(row.item);
    return _unsettled[key]?[field.id]?.showing(value) ?? _Value(value);
  }

  // Puts [changes] into the rows and tracks which fields differ from the
  // accepted ones. Nobody told yet what became of them.
  void _write(List<_StepChange<T>> changes) {
    final before = _valuesOf(changes);
    final unsettled = [for (final change in changes) _unsettledOf(change)];
    _beingWritten.addAll(changes);
    try {
      if (_writer case final write?) {
        _batched(() => write(changes));
      } else {
        _batched(() => _writeRows(changes, before));
      }
    } finally {
      _beingWritten.removeAll(changes);
    }
    if (_disposed) return;
    for (final (index, change) in changes.indexed) {
      if (before[index] case (:final value)) {
        _track(change, before: value);
      }
      if (_writer == null) {
        change.turn.end(_TurnState.stored);
      } else {
        final ofField = unsettled[index]..add(change.turn);
        (_unsettled[change.key] ??= {})[change.field.id] = ofField;
        _sort((change.key, change.field.id), change.turn);
      }
    }
    _trackShown(changes);
    _invalidateCache();
  }

  // The turns of the field of [change], which is not made yet.
  _Unsettled<T> _unsettledOf(_StepChange<T> change) {
    final _StepChange(:key, :field, :turn) = change;
    final ofField = _unsettled[key]?[field.id];
    final shown = _shownIn(key, field);
    if (ofField != null) return ofField..start(shown);
    final accepted = _originals[key]?[field.id];
    final from = shown ?? turn.shows;
    return _Unsettled(
      key,
      field,
      from,
      accepted: accepted == null ? from : _Value(accepted.value),
      hasChanged: accepted != null,
    );
  }

  // What the fields of [changes] hold now, with `null` for an absent row.
  List<({Object? value})?> _valuesOf(List<FieldChange<T>> changes) => [
    for (final FieldChange(:key, :field) in changes)
      if (_find(key) case (:final item)) (value: field.read(item)) else null,
  ];

  // Writes [changes], each row once. When a callback throws, the fields that
  // were written get their values from [before] back.
  void _writeRows(
    List<FieldChange<T>> changes,
    List<({Object? value})?> before,
  ) {
    final byRow = <String, List<int>>{};
    for (final (index, change) in changes.indexed) {
      (byRow[change.key] ??= []).add(index);
    }
    final written = <String, List<int>>{};
    try {
      for (final MapEntry(:key, value: fields) in byRow.entries) {
        controller.update(
          key,
          (item) => fields.fold(item, (item, i) {
            final result = changes[i].field.write(item, changes[i].value);
            (written[key] ??= []).add(i);
            return result;
          }),
        );
      }
    } on Object {
      if (controller.isDisposed) rethrow;
      for (final MapEntry(:key, value: fields) in [
        ...written.entries,
      ].reversed) {
        try {
          controller.update(
            key,
            (item) => fields.reversed.fold(
              item,
              (item, i) => changes[i].field.write(item, before[i]?.value),
            ),
          );
        } on Object catch (error, stack) {
          Zone.current.handleUncaughtError(error, stack);
        }
      }
      rethrow;
    }
  }

  // Remembers the accepted value of the field that [change] wrote, which held
  // [before]. An added or a replaced row has none: it is dirty as a whole.
  void _track(FieldChange<T> change, {required Object? before}) {
    final FieldChange(:key, :field, :value) = change;
    if (_added.contains(key) || _replaced.containsKey(key)) return;
    final fields = _originals[key] ??= {};
    final accepted = fields[field.id] ??= FieldChange(key, field, before);
    if (_sameValue(accepted.value, value)) {
      fields.remove(field.id);
      if (fields.isEmpty) _originals.remove(key);
    }
  }

  /// Takes back [changes] that were refused. [restore] puts the values into
  /// the rows that they show without them. For a change that a newer one lies
  /// on there is nothing to put back.
  ///
  /// Call it for each refused change, whenever its answer comes: also after
  /// [settle] was told that it was given up, and after a newer one was stored.
  ///
  /// They are the very changes that the function given to this tracker had to
  /// write, or what [FieldChange.withKey] made of them once their row got
  /// another key: an equal change says nothing about a step. A refused edit is
  /// no step any more, unless an undo or a redo stored its value or can still
  /// do so. A refused [undo] or [redo] can be done again, unless another change
  /// of the field followed it.
  ///
  /// When the refusal [isFinal], as of a value that its row cannot hold, doing
  /// it again would do nothing. So the field leaves the step: the next [undo]
  /// goes on with the step before, and [canUndo] is `false` without one. The
  /// row differs from the accepted one all the same, so [isDirty] stays `true`.
  ///
  /// Pass [isOpen] when the changes timed out and the server may still have
  /// stored them; call [settle] or [forget] (without [isOpen]) again when the
  /// answer comes. Until then another value shown by the row does not count as
  /// accepted.
  ///
  /// See also [settle], which is told of the other ones.
  void forget(
    Iterable<FieldChange<T>> changes, {
    required void Function() restore,
    bool isFinal = false,
    bool isOpen = false,
  }) {
    ensureActive();
    final refused = [for (final change in changes) _ofRowNow(change)];
    _batched(restore);
    if (_disposed || refused.isEmpty) return;
    final state = isOpen ? _TurnState.givenUp : _TurnState.refused;
    _tell(() {
      final deferred = <_PendingRestore<T>>[];
      for (final change in refused) {
        _settle(
          change,
          state,
          isFinal: isFinal,
          isTimedOut: isOpen,
          deferred: deferred,
        );
      }
      _flushDeferred(deferred);
      _trackShown(refused);
      return true;
    });
  }

  /// Tells that [changes], which the function given to this tracker had to
  /// write, were stored or, when they are not [isStored], that each was given
  /// up for a newer change of its field. [forget] is told of refused ones, also
  /// when newer ones lie on them.
  ///
  /// Call it once the rows show what was stored. That can be another value than
  /// the one that was sent, such as a text without the spaces around it. It
  /// changes no step.
  ///
  /// Pass [isOpen] with those that were given up after they were sent, or that
  /// timed out under a newer one, and tell of each again when its answer comes:
  /// here when it was stored after all, and [forget] when it was refused. A
  /// refused one can still be stored, too, as after a timeout. Then it counts
  /// after all: an edit is a step again, and what an [undo] undid is undone.
  ///
  /// Until then the tracker keeps what it takes to take them back. When all
  /// changes after the last stored one are refused, the history is as it was
  /// after that one. An edit that was given up stays a step under a newer one,
  /// also when no answer ever comes, until it is refused.
  void settle(
    Iterable<FieldChange<T>> changes, {
    required bool isStored,
    bool isOpen = false,
  }) {
    ensureActive();
    final settled = [...changes];
    final state = isStored
        ? _TurnState.stored
        : isOpen
        ? _TurnState.givenUp
        : _TurnState.unsent;
    _tell(() {
      var isChanged = false;
      for (final change in settled) {
        isChanged |= _settle(change, state);
      }
      _trackShown(settled.map(_ofRowNow));
      return isChanged;
    });
  }

  void _tell(bool Function() settle) {
    _told.add(settle);
    // What is being written, done or undone now is not in its place yet.
    if (_beingWritten.isNotEmpty || _applying) return;
    if (_settleTold()) notifyChanged();
  }

  bool _settleTold() {
    if (_applying) return false;
    final told = [..._told];
    _told.clear();
    var isChanged = false;
    for (final settle in told) {
      isChanged |= settle();
    }
    return isChanged;
  }

  // Tracks what the rows of [changes] show now in their fields with unsettled
  // turns. A row can lose the change of another field with one that the two do
  // not go together without, and get it back.
  void _trackShown(Iterable<FieldChange<T>> changes) {
    if (_unsettled.isEmpty) return;
    for (final key in {for (final change in changes) change.key}) {
      final row = _find(key);
      for (final ofField in [...?_unsettled[key]?.values]) {
        final field = ofField.field;
        final shown = row == null ? ofField.shows.value : field.read(row.item);
        // When nothing is left of what was made since the field was accepted,
        // another value in it is of somebody else.
        final isOfOthers =
            ofField.isClean &&
            !ofField.hasTimedOut &&
            !ofField.isRefused(shown);
        final accepted = isOfOthers ? shown : ofField.accepted.now.value;
        _originals[key]?[field.id] = FieldChange(key, field, accepted);
        _track(FieldChange(key, field, shown), before: accepted);
        // One that goes on showing what was refused is not there.
        if (ofField.turns.isEmpty &&
            _sameValue(shown, accepted) &&
            !ofField.isRefused(shown)) {
          ofField.hasChanged = false;
        }
        if (ofField.isDone) _unsettled[key]!.remove(field.id);
      }
      if (_unsettled[key]?.isEmpty ?? false) _unsettled.remove(key);
    }
    _invalidateCache();
  }

  // [change] with the key that its row has now. Who saves it can hold it for
  // longer than the row has the one it was made with.
  FieldChange<T> _ofRowNow(FieldChange<T> change) => switch (change) {
    _StepChange<T>(turn: _Turn(isOf: _Unsettled(:final key)))
        when key != change.key =>
      change.withKey(key),
    _ => change,
  };

  // Returns whether the history may have changed.
  bool _settle(
    FieldChange<T> change,
    _TurnState state, {
    bool isFinal = false,
    bool isTimedOut = false,
    List<_PendingRestore<T>>? deferred,
  }) {
    if (change is! _StepChange<T>) return false;
    final turn = change.turn;
    final ofField = turn.isOf;
    // Without one a callback has made the change, which is no step.
    if (ofField == null) return false;
    final cell = (ofField.key, ofField.field.id);
    final isThere = identical(_unsettled[cell.$1]?[cell.$2], ofField);
    final isLate = turn.isBack && state == _TurnState.stored;
    final isAfter = turn.isAfterStored;
    // One that was stored since lies over it, unless a live done step rests on
    // it.
    if (isLate && !isAfter && !_isUnderDone(cell, turn)) return false;
    if (!turn.end(state)) return false;
    if (isTimedOut) {
      ofField._timedOut.add(turn);
    } else if (state == _TurnState.refused) {
      ofField._timedOut.remove(turn);
    }
    final back = <_Turn<T>>[];
    if (state == _TurnState.stored) {
      if (turn.reverts case final reverted? when !(isLate && isAfter)) {
        ofField._revertedTurns.remove(turn);
        _dropEdits(cell, reverted);
        turn.reverts = null;
      }
      if (ofField._revertedTurns.isNotEmpty) {
        for (final prev in ofField._revertedTurns.toList()) {
          if (prev._origin._isStored ||
              (prev._number < turn._number &&
                  prev._origin._open == 0 &&
                  !prev._isOut)) {
            ofField._revertedTurns.remove(prev);
            if (prev.reverts case final reverted?) {
              _dropEdits(cell, reverted);
              prev.reverts = null;
            }
          }
        }
      }
      ofField.passTo(turn);
      if (isLate && isAfter) ofField.late = turn;
    } else {
      if (isFinal && turn.kind != _TurnKind.edit) _drop(cell, turn);
      back.addAll(ofField.takeBack());
    }
    if (back.isEmpty || (back.length == 1 && identical(back[0], turn))) {
      _sort(cell, turn);
    } else {
      for (final t in {turn, ...back}) {
        _sort(cell, t);
      }
    }
    _invalidateCache();
    // The steps of a row that is gone are out of reach.
    if (!isThere) return true;
    if (back.isNotEmpty) _takeBack(cell, back, deferred: deferred);
    if (ofField._revertedTurns.isNotEmpty) {
      for (final prev in ofField._revertedTurns.toList()) {
        if (prev._isOut) {
          ofField._revertedTurns.remove(prev);
          if (!back.contains(prev) && prev.reverts != null) {
            _restoreEdits(
              cell,
              prev.reverts!,
              redo: false,
              revertGroup: prev.revertGroup,
              deferred: deferred,
            );
          }
        } else if (prev._origin._open == 0 && !prev.isAfterStored) {
          ofField._revertedTurns.remove(prev);
          if (prev.reverts case final reverted?) {
            _dropEdits(cell, reverted);
            prev.reverts = null;
          }
        }
      }
    }
    if (ofField.turns.isEmpty) {
      if (ofField.late case final late?) {
        if (deferred != null && deferred.isNotEmpty) _flushDeferred(deferred);
        _doAgain(cell, late);
      }
      ofField.late = null;
    }
    return true;
  }

  // Looks which edits count, once [turn] can be stored or can not be any more.
  void _sort((String, Object) cell, _Turn<T> turn) {
    void check(_FieldEdit<T> edit) {
      if (edit.isOut && edit.step._side == _HistorySide.undo) _maybeIdle = true;
      edit.step.sort(cell, edit);
    }

    turn.edits.forEach(check);
    if (!identical(turn._origin, turn)) turn._origin.edits.forEach(check);
    if (turn._also case final also?) {
      for (final other in also) {
        other.edits.forEach(check);
      }
    }
  }

  // Moves the steps of [turns], which were refused or given up, back to where
  // they were, the last one first.
  void _takeBack(
    (String, Object) cell,
    List<_Turn<T>> turns, {
    List<_PendingRestore<T>>? deferred,
  }) {
    final moves = <_Turn<T>>[];
    for (final turn in turns) {
      // An undo and the redo after it leave the step where it was.
      final isBoth = moves.lastOrNull?.isOppositeOf(turn) ?? false;
      isBoth ? moves.removeLast() : moves.add(turn);
    }
    for (final turn in moves) {
      if (turn.reverts case final reverted?) {
        _restoreEdits(
          cell,
          reverted,
          redo: false,
          revertGroup: turn.revertGroup,
          deferred: deferred,
        );
      }
      if (turn.kind == _TurnKind.edit) continue;
      final isRedo = turn.kind == _TurnKind.redo;
      if (isRedo && deferred != null && deferred.isNotEmpty) {
        final edit = turn.edits.single;
        final idx = deferred.indexWhere(
          (e) => e.cell == cell && identical(e.edit, edit),
        );
        if (idx >= 0) {
          final later = <_FieldEdit<T>>[];
          for (var i = deferred.length - 1; i >= idx; i--) {
            if (deferred[i].cell == cell) {
              final entry = deferred.removeAt(i);
              if (i > idx) later.add(entry.edit);
            }
          }
          for (final other in later) {
            if (identical(other.step.fields[cell], other) &&
                !_isInHistory(cell, other, redo: true)) {
              _put(cell, other, redo: true);
            }
          }
        }
      }
      _restoreEdits(
        cell,
        turn.edits,
        redo: isRedo,
        revertGroup: isRedo ? 0 : turn.revertGroup,
        deferred: !isRedo && turn.revertGroup != 0 ? deferred : null,
      );
    }
  }

  void _restoreEdits(
    (String, Object) cell,
    List<_FieldEdit<T>> edits, {
    required bool redo,
    required int revertGroup,
    List<_PendingRestore<T>>? deferred,
  }) {
    if (!redo && revertGroup != 0 && deferred != null) {
      for (final edit in edits) {
        deferred.add((cell: cell, edit: edit, revertGroup: revertGroup));
      }
      return;
    }
    for (final edit in edits) {
      final isLeft = identical(edit.step.fields[cell], edit);
      if (isLeft && !_isInHistory(cell, edit, redo: redo)) {
        if (redo) _undoOn(cell, edit);
        _put(cell, edit, redo: redo, revertGroup: revertGroup);
      }
    }
  }

  void _flushDeferred(List<_PendingRestore<T>> deferred) {
    if (deferred.isEmpty) return;
    deferred.sort((a, b) {
      final byGroup = a.revertGroup.compareTo(b.revertGroup);
      return byGroup != 0
          ? byGroup
          : a.edit.step.whole.order.compareTo(b.edit.step.whole.order);
    });
    for (final (:cell, :edit, :revertGroup) in deferred) {
      final isLeft = identical(edit.step.fields[cell], edit);
      if (isLeft && !_isInHistory(cell, edit, redo: false)) {
        _put(cell, edit, redo: false, revertGroup: revertGroup);
      }
    }
    deferred.clear();
  }

  bool _isInHistory(
    (String, Object) cell,
    _FieldEdit<T> edit, {
    required bool redo,
  }) =>
      identical(edit.step.fields[cell], edit) &&
      edit.step._side == (redo ? _HistorySide.redo : _HistorySide.undo);

  // The refused edits that were made on [edit] are undone before it, so that it
  // is done again before one of them that is stored after all.
  void _undoOn((String, Object) cell, _FieldEdit<T> edit) {
    final done = _editsOf(cell, redo: false).toList();
    if (!done.contains(edit)) return;
    for (final later in done.takeWhile((it) => !identical(it, edit))) {
      _put(cell, later, redo: true);
    }
  }

  // [turn] was stored after it was taken back. The edits of the field before
  // where it leads are done, and those after that are undone.
  void _doAgain((String, Object) cell, _Turn<T> turn) {
    if (turn.kind == _TurnKind.revert || turn.reverts != null) {
      final reverted = turn.reverts ?? turn.edits;
      final after = _editsOf(
        cell,
        redo: false,
      ).takeWhile((it) => !reverted.contains(it)).toList();
      if (after.isNotEmpty) after.last.leave(turn.shows, isUndo: false);
      final toDrop = [...turn.edits, ...?turn.reverts];
      turn.isOf?._revertedTurns.remove(turn);
      turn.reverts = null;
      return _dropEdits(cell, toDrop);
    }
    final edit = turn.edits.single;
    final isUndone = turn.kind == _TurnKind.undo;
    final done = _editsOf(cell, redo: false).toList();
    final undone = _editsOf(cell, redo: true).toList();
    if (done.contains(edit)) {
      final after = done.takeWhile((it) => !identical(it, edit));
      for (final it in [...after, if (isUndone) edit]) {
        _put(cell, it, redo: true);
      }
    } else {
      final before = undone.takeWhile((it) => !identical(it, edit));
      final isThere = undone.contains(edit);
      for (final it in [if (isThere) ...before, if (!isUndone) edit]) {
        _put(cell, it, redo: false);
      }
    }
  }

  // Whether a live undone-able edit of [cell] was made on top of [turn].
  bool _isUnderDone((String, Object) cell, _Turn<T> turn) {
    final steps = _history.byCell[cell];
    if (steps == null || steps.isEmpty) return false;
    for (final step in steps) {
      if (step._side != _HistorySide.undo) continue;
      final edit = step.fields[cell];
      if (edit != null && !edit.isOut && turn._isIn(edit.before)) return true;
    }
    return false;
  }

  // The edits of [cell] that are done or, with [redo], undone, the next one
  // first.
  Iterable<_FieldEdit<T>> _editsOf(
    (String, Object) cell, {
    required bool redo,
  }) {
    final steps = _history.byCell[cell];
    if (steps == null || steps.isEmpty) return const [];
    final side = redo ? _HistorySide.redo : _HistorySide.undo;
    _FieldEdit<T>? single;
    var count = 0;
    for (final step in steps) {
      if (step._side != side) continue;
      final edit = step.fields[cell];
      if (edit == null) continue;
      single = edit;
      if (++count > 1) break;
    }
    if (count == 0) return const [];
    if (count == 1) return [single!];
    return _history
        .side(redo: redo)
        .expand((step) => _fieldsEditsIn(step).toList().reversed)
        .map((step) => step.fields[cell])
        .nonNulls;
  }

  // The edits of [turn] are no steps any more.
  void _drop((String, Object) cell, _Turn<T> turn) =>
      _dropEdits(cell, turn.edits);

  void _dropEdits((String, Object) cell, Iterable<_FieldEdit<T>> edits) {
    for (final edit in edits) {
      if (identical(edit.step.fields[cell], edit)) {
        if (edit.step._side == _HistorySide.undo) _maybeIdle = true;
        edit.step.remove(cell);
      }
    }
    _invalidateCache();
  }

  static Iterable<_Edit<T>> _editsIn<T>(_Edit<T> edit) =>
      edit is _Group<T> ? edit.edits.expand(_editsIn<T>) : [edit];

  static Iterable<_FieldsEdit<T>> _fieldsEditsIn<T>(_Edit<T> edit) =>
      _editsIn(edit).whereType();

  // Makes [edit] a step of its own, the next one to undo or, with [redo], to
  // redo, as undoing or redoing it failed. Those of one step stay one.
  void _put(
    (String, Object) cell,
    _FieldEdit<T> edit, {
    required bool redo,
    int revertGroup = 0,
  }) {
    final whole = edit.step.whole;
    if (edit.step._side == _HistorySide.undo) _maybeIdle = true;
    edit.step.remove(cell);
    if (!redo && revertGroup != 0) {
      _putReverted(cell, edit, whole, revertGroup);
      _invalidateCache();
      return;
    }
    var own = _history
        .side(redo: redo)
        .where((step) => step is! _FieldsEdit<T> || step.fields.isNotEmpty)
        .firstOrNull;
    if (own is! _FieldsEdit<T> ||
        !identical(own.whole, whole) ||
        own.fields.containsKey(cell)) {
      own = _FieldsEdit<T>(partOf: whole);
      final change = redo ? -1 : 1;
      if (_sinceAccept * change >= 0) _sinceAccept += change;
      if (!redo) _makeRoom();
      _history.put(own, redo: redo);
    }
    own.put(cell, edit);
    _invalidateCache();
  }

  // Places [edit] from a refused revert back onto the undo stack in its
  // original step order among steps of the same [revertGroup], rejoining
  // sibling cells of [whole].
  void _putReverted(
    (String, Object) cell,
    _FieldEdit<T> edit,
    _FieldsEdit<T> whole,
    int revertGroup,
  ) {
    final undo = _history.undo;
    var ceiling = undo.length - 1;
    // Never place an older restored edit of [cell] above a newer edit of the
    // same [cell] already in the undo stack (e.g. a pre-revert edit restored
    // after a newer edit on that cell was made).
    if ((_history.maxUndoOrder[cell] ?? 0) > whole.order) {
      if (_history.byCell[cell] case final cellSteps?) {
        var hasNewer = false;
        for (final step in cellSteps) {
          if (step._side == _HistorySide.undo && step.order > whole.order) {
            hasNewer = true;
            break;
          }
        }
        if (hasNewer) {
          for (var i = 0; i <= ceiling; i++) {
            final hasNewerAtI = _fieldsEditsIn(
              undo[i],
            ).any((s) => s.fields.containsKey(cell) && s.order > whole.order);
            if (hasNewerAtI) {
              ceiling = i - 1;
              break;
            }
          }
        }
      }
    }
    var topIndex = ceiling;
    while (topIndex >= 0 &&
        undo[topIndex] is _FieldsEdit<T> &&
        (undo[topIndex] as _FieldsEdit<T>).fields.isEmpty) {
      topIndex--;
    }
    final atEnd = ceiling == undo.length - 1;
    // Fast path: merge into top or append after top (O(1)).
    if (topIndex < 0) {
      if (_history.isFull && !atEnd && _findIdleUndo() < 0) return;
      if (_sinceAccept >= 0) _sinceAccept++;
      _makeRoom();
      final own = _FieldsEdit<T>(partOf: whole, revertGroup: revertGroup)
        ..put(cell, edit);
      atEnd ? _history.put(own, redo: false) : _history.insertUndo(0, own);
      return;
    }
    final top = undo[topIndex];
    if (top is! _FieldsEdit<T> || top.revertGroup != revertGroup) {
      if (_sinceAccept >= 0) _sinceAccept++;
      var pos = topIndex + 1;
      final removed = _makeRoom();
      if (removed >= 0 && removed < pos) pos--;
      final own = _FieldsEdit<T>(partOf: whole, revertGroup: revertGroup)
        ..put(cell, edit);
      pos == undo.length
          ? _history.put(own, redo: false)
          : _history.insertUndo(pos, own);
      return;
    }
    if (identical(top.whole, whole) && !top.fields.containsKey(cell)) {
      top.put(cell, edit);
      return;
    }
    if (top.order < whole.order) {
      if (_sinceAccept >= 0) _sinceAccept++;
      var pos = topIndex + 1;
      final removed = _makeRoom();
      if (removed >= 0 && removed < pos) pos--;
      final own = _FieldsEdit<T>(partOf: whole, revertGroup: revertGroup)
        ..put(cell, edit);
      pos == undo.length
          ? _history.put(own, redo: false)
          : _history.insertUndo(pos, own);
      return;
    }
    // Out-of-order arrival within [revertGroup]: locate range of this group.
    var start = topIndex;
    while (start > 0 &&
        undo[start - 1] is _FieldsEdit<T> &&
        (undo[start - 1] as _FieldsEdit<T>).revertGroup == revertGroup) {
      start--;
    }
    // Binary search for first step in [start..topIndex] with
    // order >= whole.order.
    var lo = start;
    var hi = topIndex + 1;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      final step = undo[mid] as _FieldsEdit<T>;
      if (step.order < whole.order) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    // Check for an existing step with identical [whole] at this order.
    for (var i = lo; i <= topIndex; i++) {
      final step = undo[i] as _FieldsEdit<T>;
      if (step.order > whole.order) break;
      if (identical(step.whole, whole) && !step.fields.containsKey(cell)) {
        step.put(cell, edit);
        return;
      }
    }
    // Advance past equal-order steps (e.g. multiple synthetic lost steps).
    var pos = lo;
    while (pos <= topIndex &&
        (undo[pos] as _FieldsEdit<T>).order <= whole.order) {
      pos++;
    }
    // If history is full with newer steps of this same revert group, don't
    // evict a newer step for an older one unless an idle step can make room.
    if (_history.isFull && pos == 0 && start == 0) {
      final idle = _findIdleUndo();
      if (idle < 0) return;
    }
    if (_sinceAccept >= 0) _sinceAccept++;
    final removed = _makeRoom();
    if (removed >= 0 && removed < pos) pos--;
    final own = _FieldsEdit<T>(partOf: whole, revertGroup: revertGroup)
      ..put(cell, edit);
    _history.insertUndo(pos, own);
  }

  int _findIdleUndo() {
    if (!_maybeIdle) return -1;
    final idle = _history.undoIndexWhere(_isIdle);
    if (idle < 0) _maybeIdle = false;
    return idle;
  }

  // When the history is full, a step that leads nowhere makes room for the next
  // one, else the oldest one. Returns the removed index, or -1 if not full.
  int _makeRoom() {
    if (!_history.isFull) return -1;
    final accepted = _history.undoCount - _sinceAccept;
    final idle = _findIdleUndo();
    final isIdle = idle >= 0;
    final removed = isIdle ? idle : 0;
    _history.removeAt(removed);
    if (isIdle && idle >= accepted) _sinceAccept--;
    _invalidateCache();
    return removed;
  }

  // The row keyed [key] is keyed [newKey] from now on, also in the steps made
  // while it was there. When a row with that key was edited too, it is the one
  // that is shown: its edits go on, and the others are no steps any more.
  void _onKeyChanged(String key, String newKey) {
    final steps = _history.steps;
    final done = steps.sublist(0, _history.undoCount);
    final undone = steps.sublist(_history.undoCount);
    final making = [
      for (final edit in _transaction ?? <_Edit<T>>[])
        if (!done.expand(_editsIn).contains(edit)) edit,
    ];
    final isKnown =
        isDirtyAt(newKey) ||
        [
          ...steps,
          ...making,
          ..._toBaseline,
        ].expand(_fieldsEditsIn).any((edit) => edit.rowOf(newKey).isNotEmpty);
    final row = _RenamedRow<T>(
      key,
      newKey,
      now: controller.containsKey(newKey)
          ? (item: controller[newKey] as T)
          : null,
      isKnown: isKnown,
    );

    // The steps to the accepted rows begin so many steps from here.
    final back = _sinceAccept.clamp(0, done.length);
    final ahead = (-_sinceAccept).clamp(0, undone.length);
    final now = row.goBack(making, from: const {});
    final before = row.goBack(done.sublist(done.length - back), from: now);
    row.goBack(done.sublist(0, done.length - back), from: before);
    final after = row.goAhead(undone.sublist(0, ahead), from: now);
    row.goAhead(undone.sublist(ahead), from: after);
    final accepted = row.goAhead(
      _toBaseline,
      from: _sinceAccept < 0 ? after : before,
    );

    _rekeyTracking(key, newKey, row, isAccepted: accepted != null);
    _invalidateCache();
  }

  // Without [isAccepted], the accepted row keyed [key], if there was one, is
  // another one than [row]. It is still missing, and [row] is new.
  void _rekeyTracking(
    String key,
    String newKey,
    _RenamedRow<T> row, {
    required bool isAccepted,
  }) {
    final fields = _originals.remove(key);
    final replaced = _replaced.remove(key);
    final returned = !isAccepted && _returned.remove(key) ? row.added : null;
    if (replaced != null) {
      _removed[key] = replaced;
    } else if (returned != null) {
      _removed[key] = (
        returned,
        {
          for (final MapEntry(key: id, value: change) in {...?fields}.entries)
            if (!_sameValue(change.field.read(returned), change.value))
              id: change,
        },
      );
    } else if (_acceptedOrder case final order? when order.contains(key)) {
      _acceptedOrder = [
        for (final other in order)
          if (other == key) newKey else if (other != newKey) other,
      ];
    }
    final unsettled = _unsettled.remove(key);
    final isAdded = _added.remove(key) || replaced != null || returned != null;
    final isReturned = _returned.remove(key);
    final isEditedByCallback = _editedByCallbacks.remove(key);
    if (row.isKnown) return;
    if (isEditedByCallback) _editedByCallbacks.add(newKey);
    if (isAdded) {
      _added.add(newKey);
    } else if (fields != null) {
      _originals[newKey] = _withKey(fields, newKey)!;
    }
    if (isReturned) _returned.add(newKey);
    if (unsettled == null) return;
    _unsettled[newKey] = unsettled;
    for (final MapEntry(key: field, value: ofField) in unsettled.entries) {
      ofField.key = newKey;
      final turns = {
        ...ofField.turns,
        ...ofField._timedOut,
        ...ofField._revertedTurns,
        ofField.last,
        ?ofField.late,
      };
      for (final edit in turns.expand(
        (turn) => [...turn.edits, ...?turn.reverts],
      )) {
        // One that a newer one pushed out of the history can come back, or that
        // was reverted.
        if (edit.step.remove((key, field)) case final edit?) {
          edit.step.put((newKey, field), edit);
        }
      }
    }
  }

  /// Adds [item] as an undoable step.
  ///
  /// Returns `false` if an item with the same key already exists.
  bool add(T item) => _insert(null, item);

  /// Inserts [item] at source-order [index] as an undoable step.
  ///
  /// Redoing restores [item] at [index]. Returns `false` if an item with the
  /// same key already exists.
  bool insert(int index, T item) => _insert(index, item);

  // Inserts [item] at [index], or as the last one.
  bool _insert(int? index, T item) {
    ensureActive();
    return _edit(() {
      _keepAcceptedOrder();
      final inserted = index == null
          ? controller.add(item)
          : controller.insert(index, item);
      if (!inserted || _disposed) return inserted;
      final key = controller.keyOf(item);
      _trackInsert(key, item);
      _pushRow(_RowEdit<T>(key: key, item: item, added: true, index: index));
      return true;
    });
  }

  /// Removes the row keyed [key] as an undoable step and returns the removed
  /// item, or `null` if absent.
  T? remove(String key) {
    ensureActive();
    return _edit(() {
      _keepAcceptedOrder();
      final index = controller.sourceIndexOf(key);
      final removed = controller.remove(key);
      if (index < 0) return null;
      final item = removed as T; // Null for the null item of a nullable T.
      if (_disposed) return item;
      if (_applying) _lost.add(key);
      // The row's field edits come back with it on undo.
      final fields = _originals[key];
      _trackRemove(key, item, fields: fields);
      _pushRow(
        _RowEdit<T>(
          key: key,
          item: item,
          added: false,
          index: index,
          fields: fields == null ? null : Map.of(fields),
        ),
      );
      return item;
    });
  }

  void _trackInsert(String key, T item) {
    _unsettled.remove(key);
    _lost.remove(key);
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
    Map<Object, FieldChange<T>>? fields,
  }) {
    _unsettled.remove(key);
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
    _edit(() {
      _hadCustom = true;
      _transaction?.add(_CustomEdit<T>(undo: undo, redo: redo));
    });
  }

  /// Executes [body] as a single grouped undo step inside
  /// [CollectionController.batch].
  ///
  /// Undoing or redoing the grouped step also notifies [controller] once.
  void transaction(void Function() body) {
    ensureActive();
    _edit(body);
  }

  // Runs [body], which makes edits, and records them as one step: what a
  // listener of the controller edits then is a part of it. In a step that is
  // being made, undone or redone, the edits belong to that one.
  R _edit<R>(R Function() body) {
    if (_applying || _transaction != null) return body();
    final edits = _transaction = <_Edit<T>>[];
    final epoch = _acceptEpoch;
    _Edit<T>? recorded;
    // The listeners find the step in the history.
    void record() => recorded = _record(edits, epoch, instead: recorded);
    late final R result;
    try {
      _batched(() {
        try {
          result = body();
        } finally {
          record();
        }
      });
    } finally {
      record();
      _transaction = null;
      if (recorded != null && !_disposed) notifyChanged();
      _runSteps();
    }
    return result;
  }

  // Records [edits], made since the accept with [epoch], as one step in the
  // place of [instead], and returns it.
  _Edit<T>? _record(
    List<_Edit<T>> edits,
    int epoch, {
    required _Edit<T>? instead,
  }) {
    if (_disposed) return null;
    edits.removeWhere((edit) => edit is _FieldsEdit<T> && edit.fields.isEmpty);
    final step = switch (edits) {
      [] => null,
      [final edit] => edit,
      _ => _Group<T>([...edits], isDone: true),
    };
    if (instead != null && identical(instead, _history.last(redo: false))) {
      if (identical(instead, step) ||
          instead is _Group<T> && instead.edits.length == edits.length) {
        return instead;
      }
      _history.removeLast();
      if (_acceptEpoch == epoch) _sinceAccept--;
      _invalidateCache();
    }
    if (step == null) return null;
    _captureBranchBaseline();
    _makeRoom();
    _history.record(step);
    if (_acceptEpoch == epoch) _sinceAccept++;
    _invalidateCache();
    return step;
  }

  void _pushRow(_RowEdit<T> edit) =>
      _applying ? _editedByCallbacks.add(edit.key) : _transaction!.add(edit);

  void _captureBranchBaseline() {
    if (_sinceAccept < 0) {
      final steps = _history.side(redo: true).take(-_sinceAccept);
      _toBaseline.insertAll(0, [...steps]);
      _sinceAccept = 0;
    }
  }

  // Runs [step] whole, so that no edit falls into the middle of it: now, or
  // behind the one that is running, or being made, and whose callback or
  // listener asked.
  Future<void> _run(void Function() step) {
    final done = Completer<void>();
    _steps.add((run: step, done: done));
    if (_transaction == null) _runSteps();
    return done.future;
  }

  void _runSteps() {
    if (_stepping) return;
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
  }

  /// Undoes the last step (see the class docs for overlapping calls).
  ///
  /// Edits of rows that are not in [controller] now, as after a change of the
  /// page, are passed. They can be undone once their rows are back.
  Future<void> undo() {
    ensureActive();
    return _runMove(forward: false);
  }

  /// Redoes the last undone step (see the class docs for overlapping calls).
  Future<void> redo() {
    ensureActive();
    return _runMove(forward: true);
  }

  Future<void> _runMove({required bool forward}) => _run(() {
    try {
      _move(forward: forward);
    } finally {
      if (!_disposed) notifyChanged();
    }
  });

  // Goes on to the next step that changes something, if there is one.
  void _move({required bool forward}) {
    final step = _next(redo: forward);
    if (step == null) return;
    var isDone = false;
    try {
      while (!isDone && !_disposed) {
        isDone = identical(_history.last(redo: forward), step);
        _moveOne(forward: forward);
      }
    } finally {
      _putPassed();
    }
  }

  // The edits of rows that are not there, which a step was done or undone
  // without. They go back to the side they were on, and wait for their rows.
  final _passed = <({(String, Object) cell, _FieldEdit<T> edit, bool redo})>[];

  // The rows that a callback of an undo or a redo has removed. That is no step,
  // so nothing brings them back.
  final _lost = <String>{};

  void _putPassed() {
    final passed = [..._passed.reversed];
    _passed.clear();
    if (_disposed) return;
    for (final (:cell, :edit, :redo) in passed) {
      _put(cell, edit, redo: redo);
    }
  }

  void _moveOne({required bool forward}) {
    final epoch = _acceptEpoch;
    final passed = _passed.length;
    final bool moved;
    try {
      moved = _history.move(
        (edit) => _apply(edit, forward: forward),
        forward: forward,
      );
    } on Object {
      _passed.length = passed;
      if (!_disposed) {
        _split(forward: forward, accepted: _acceptEpoch != epoch);
      }
      _invalidateCache();
      rethrow;
    }
    _invalidateCache();
    if (_disposed) return;
    if (moved && _acceptEpoch == epoch) _sinceAccept += forward ? 1 : -1;
    _settleTold();
  }

  // Makes two steps of one that threw and could not be put back either, so that
  // the history knows no half done ones.
  void _split({required bool forward, required bool accepted}) {
    final edit = _history.last(redo: forward);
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
    _FieldsEdit<T>() || _RowEdit<T>() => const [],
  };

  void _apply(_Edit<T> edit, {required bool forward}) {
    final applying = _applying;
    _applying = true;
    try {
      _batched(() => _replay(edit, forward: forward));
    } finally {
      _applying = applying;
      _invalidateCache();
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
        _hadCustom = true;
        forward ? redo() : undo();
      case final _FieldsEdit<T> step:
        final entries = step.fields.entries.toList();
        final changes = <_StepChange<T>>[];
        for (final MapEntry(key: (key, _), value: edit)
            in forward ? entries : entries.reversed) {
          if (_find(key) == null && !_lost.contains(key)) {
            final cell = (key, edit.field.id);
            _passed.add((cell: cell, edit: edit, redo: forward));
          }
          final shown = _shownIn(key, edit.field);
          if (shown == null || edit.isOut) continue;
          final to = (forward ? edit.after : edit.before).now;
          edit.leave(shown, isUndo: !forward);
          if (_sameValue(shown.now.value, to.value)) {
            _carrySame(key, edit.field, shown, to);
            continue;
          }
          final turn = _Turn.again(
            [edit],
            shows: to,
            kind: forward ? _TurnKind.redo : _TurnKind.undo,
            revertGroup: forward ? 0 : _activeRevertGroup,
          );
          changes.add(_StepChange(key, edit.field, turn));
        }
        if (changes.isNotEmpty) _write(changes);
      case final _RowEdit<T> row:
        _keepAcceptedOrder();
        // A callback may have put the row there, or taken it, already.
        final isThere = controller.containsKey(row.key);
        if (isThere == (row.added == forward)) return;
        if (isThere) {
          final item = controller.remove(row.key) as T;
          _trackRemove(row.key, item, fields: _originals[row.key]);
          return;
        }
        final _RowEdit(:index, :item) = row;
        if (index == null || index >= controller.sourceItems.length) {
          controller.add(item);
        } else {
          controller.insert(index, item);
        }
        _trackInsert(row.key, item);
    }
  }

  // When a move skips writing [to] because [shown] already has its value, the
  // open turn(s) saving [shown] stand in for [to] (or keep it if already
  // stored).
  void _carrySame(
    String key,
    ItemField<T> field,
    _Value<T> shown,
    _Value<T> to,
  ) {
    final target = to._by?._origin;
    if (target == null) return;
    final current = shown.now;
    if (current._by == null) {
      target._keep();
      if (target._also case final also?) {
        for (final other in also) {
          other._keep();
        }
      }
      return;
    }
    final currentOrigin = current._by!._origin;
    if (identical(currentOrigin, target)) return;
    final ofField = _unsettled[key]?[field.id];
    if (ofField == null) return;
    final targets = [target, ...?target._also];
    for (final turn in ofField.turns) {
      if (!turn._isClosed && identical(turn._origin, currentOrigin)) {
        targets.forEach(turn._carry);
      }
    }
    _sort((key, field.id), target);
  }

  /// Marks the current collection state as clean while preserving undo
  /// history.
  void accept() {
    ensureActive();
    _clearTracking();
    for (final MapEntry(:key, value: fields) in _unsettled.entries) {
      for (final ofField in fields.values) {
        ofField.accept(_shownIn(key, ofField.field) ?? ofField.shows);
      }
    }
    _sinceAccept = 0;
    _toBaseline.clear();
    _acceptEpoch++;
    notifyChanged();
  }

  /// Restores the last accepted state (edited fields, added and removed
  /// rows) by undoing (or redoing) the steps since then, then clears the
  /// history. [controller] notifies once.
  ///
  /// When a field cannot be put back, as [forget] is told, the edits of it
  /// since the accepted state are steps again. The edits of rows that are not
  /// in [controller] now are forgotten.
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
      if (_disposed) return;
      _settleTold();
      notifyChanged();
    });
  }

  void _restoreAccepted() {
    _activeRevertGroup = ++_revertOrder;
    try {
      if (_onlyFieldsChanged) {
        _writeAcceptedFields();
      } else {
        _undoToAccepted();
      }
    } finally {
      _activeRevertGroup = 0;
    }
    if (_disposed) return;
    // What is refused of it can be undone, so the turns stay.
    _unsettled.removeWhere((key, _) => _find(key) == null);
    _passed.clear();
    _lost.clear();
    _history.clear();
    _maybeIdle = false;
    _sinceAccept = 0;
    _toBaseline.clear();
    _clearTracking();
  }

  // Whether the accepted values of the fields are all it takes to go back. A
  // custom step can have changed a field, too, without telling.
  bool get _onlyFieldsChanged =>
      _added.isEmpty &&
      _removed.isEmpty &&
      _replaced.isEmpty &&
      _returned.isEmpty &&
      !_hasCustomSteps;

  bool get _hasCustomSteps =>
      _hadCustom ||
      _toBaseline.followedBy(_history.steps).expand(_customSteps<T>).isNotEmpty;

  // The field that was edited first is written last, as undoing would.
  void _writeAcceptedFields({Set<String>? only}) {
    final done = _history.undo;
    final since = <(String, Object), List<_FieldEdit<T>>>{};
    final steps = done.skip(math.max(0, done.length - _sinceAccept));
    for (final step in steps.expand(_fieldsEditsIn)) {
      for (final MapEntry(key: cell, value: edit) in step.fields.entries) {
        (since[cell] ??= []).add(edit);
      }
    }
    final changes = <_StepChange<T>>[];
    final ofLost = _FieldsEdit<T>();
    final seen = <(String, Object)>{};
    for (final MapEntry(:key, value: fields) in _originals.entries) {
      final row = _find(key);
      if (row == null || !(only?.contains(key) ?? true)) continue;
      for (final FieldChange(:field, :value)
          in fields.values.toList().reversed) {
        final cell = (key, field.id);
        seen.add(cell);
        final ofField = _unsettled[key]?[field.id];
        final accepted = ofField?.accepted.now ?? _Value(value);
        if (_sameValue(field.read(row.item), accepted.value)) {
          _attachRevertToOpen(cell, ofField, accepted, since[cell], ofLost);
          continue;
        }
        final edits = [...?since[cell]];
        final from = edits.firstOrNull?.before ?? _shownIn(key, field);
        // The history has lost the first ones, or never had them.
        if (from != null && !_sameValue(from.now.value, accepted.value)) {
          final lost = _FieldEdit.lost(accepted, from, field, step: ofLost);
          edits.insert(0, lost);
          ofLost.put(cell, lost);
        }
        final turn = _Turn.again(
          edits,
          shows: accepted,
          kind: _TurnKind.revert,
          revertGroup: _activeRevertGroup,
        );
        changes.add(_StepChange(key, field, turn));
      }
    }
    // Cells already showing the accepted value via an unsettled turn (e.g.
    // edited or redone back to the old value while still saving) were removed
    // from [_originals]; attach their earlier steps so a refusal restores them.
    for (final MapEntry(:key, value: fields) in _unsettled.entries) {
      final row = _find(key);
      if (row == null || !(only?.contains(key) ?? true)) continue;
      for (final ofField in fields.values) {
        final cell = (key, ofField.field.id);
        if (seen.contains(cell) || ofField.turns.isEmpty) continue;
        final accepted = ofField.accepted.now;
        if (_sameValue(ofField.field.read(row.item), accepted.value)) {
          _attachRevertToOpen(cell, ofField, accepted, since[cell], ofLost);
        }
      }
    }
    if (changes.isNotEmpty) _write(changes);
  }

  void _attachRevertToOpen(
    (String, Object) cell,
    _Unsettled<T>? ofField,
    _Value<T> accepted,
    List<_FieldEdit<T>>? since,
    _FieldsEdit<T> ofLost,
  ) {
    if (ofField == null || ofField.turns.isEmpty) return;
    final active = ofField.turns.last;
    if ((active.kind != _TurnKind.edit && active.kind != _TurnKind.redo) ||
        active.reverts != null) {
      return;
    }
    final earlier = <_FieldEdit<T>>[
      if (since != null)
        for (final e in since)
          if (!active.edits.contains(e)) e,
    ];
    final from =
        earlier.firstOrNull?.before ??
        (active.kind == _TurnKind.edit
            ? active.over
            : active.edits.firstOrNull?.before);
    if (from != null && !_sameValue(from.now.value, accepted.value)) {
      final lost = _FieldEdit.lost(accepted, from, ofField.field, step: ofLost);
      earlier.insert(0, lost);
      ofLost.put(cell, lost);
    }
    if (earlier.isNotEmpty) {
      active
        ..reverts = earlier
        ..revertGroup = _activeRevertGroup;
      ofField._revertedTurns.add(active);
    }
  }

  void _undoToAccepted() {
    final hasCustom = _hasCustomSteps;
    while (_sinceAccept > 0 && _history.last(redo: false) != null) {
      _moveOne(forward: false);
    }
    while (_sinceAccept < 0 && _history.last(redo: true) != null) {
      _moveOne(forward: true);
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
    if (!controller.isDisposed) _restoreTracked(hasCustom: hasCustom);
  }

  // Puts back what the steps left: the history holds the last `maxEntries` of
  // them only, and none knows what a callback edited. A row that a callback
  // added or removed also makes the places that later steps know wrong.
  //
  // With [_customSteps] the steps are right where they can be: such a step can
  // have changed a field without telling, so the tracked value may be wrong.
  void _restoreTracked({required bool hasCustom}) {
    for (final key in _added) {
      _unsettled.remove(key);
      controller.remove(key);
    }
    if (_acceptedOrder case final order?) _restoreRows(order);
    final areStepsRight = hasCustom && _sinceAccept == 0;
    _writeAcceptedFields(only: areStepsRight ? _editedByCallbacks : null);
  }

  // Puts every removed, replaced or returned row back behind the row it
  // followed in the accepted [order].
  void _restoreRows(List<String> order) {
    String? previous;
    int place() =>
        previous == null ? 0 : controller.sourceIndexOf(previous) + 1;
    for (final key in order) {
      final accepted = _removed[key] ?? _replaced[key];
      if (accepted != null ||
          _returned.contains(key) && controller.sourceIndexOf(key) != place()) {
        _unsettled.remove(key);
        final current = controller.remove(key);
        final item = accepted == null
            ? current as T
            : _withFields(accepted.$1, accepted.$2);
        controller.insert(place(), item);
      }
      if (controller.containsKey(key)) previous = key;
    }
  }

  T _withFields(T item, Map<Object, FieldChange<T>>? fields) =>
      [...?fields?.values].reversed.fold(
        item,
        (item, change) => change.field.write(item, change.value),
      );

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
    controller.removeKeyListener(_onKeyChanged);
    _history.dispose();
    _transaction = null;
    _told.clear();
    _unsettled.clear();
    _clearTracking();
    _sinceAccept = 0;
    _toBaseline.clear();
    super.dispose();
    close();
  }
}

Map<Object, FieldChange<T>>? _withKey<T>(
  Map<Object, FieldChange<T>>? fields,
  String key,
) => fields?.map((id, change) => MapEntry(id, change.withKey(key)));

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

/// Edits of fields that are done and undone at once.
final class _FieldsEdit<T> extends _Edit<T> {
  _FieldsEdit({_FieldsEdit<T>? partOf, int order = 0, this.revertGroup = 0})
    : _partOf = partOf,
      order = partOf?.order ?? order;

  /// Creation sequence number of the original user step (`0` for synthetic
  /// pre-history edits).
  final int order;

  /// Revert wave that restored this step, or `0` for normal steps.
  final int revertGroup;

  _HistorySide _side = _HistorySide.none;
  Map<(String, Object), Set<_FieldsEdit<T>>>? _index;
  Map<(String, Object), int>? _maxUndoOrder;

  final Map<(String, Object), _FieldEdit<T>> fields = {};

  // The [fields] without those that were refused, once there is one of these.
  Map<(String, Object), _FieldEdit<T>>? _left;

  // Last cell that matched a live row change, checked first on repeated scans.
  (String, Object)? _hint;

  // [CollectionController.membershipVersion] at which every cell in [left] was
  // absent from the controller, or -1 if unknown.
  int _absentAt = -1;

  /// The [fields] that were not refused. They are known apart, so that what is
  /// left of a large step is found at once while its answers come one by one.
  Map<(String, Object), _FieldEdit<T>> get left => _left ?? fields;

  void attach(
    _HistorySide side,
    Map<(String, Object), Set<_FieldsEdit<T>>> index,
    Map<(String, Object), int> maxUndoOrder,
  ) {
    _side = side;
    _maxUndoOrder = maxUndoOrder;
    final alreadyIndexed = identical(_index, index);
    if (!alreadyIndexed) _index = index;
    for (final cell in fields.keys) {
      if (!alreadyIndexed) (index[cell] ??= {}).add(this);
      if (side == _HistorySide.undo && order > (maxUndoOrder[cell] ?? 0)) {
        maxUndoOrder[cell] = order;
      }
    }
  }

  void detach() {
    if (_index case final index?) {
      for (final cell in fields.keys) {
        final set = index[cell];
        if (set != null) {
          set.remove(this);
          if (set.isEmpty) index.remove(cell);
        }
      }
    }
    _index = null;
    _maxUndoOrder = null;
    _side = _HistorySide.none;
  }

  void put((String, Object) cell, _FieldEdit<T> edit) {
    fields[cell] = edit..step = this;
    if (_index case final index?) (index[cell] ??= {}).add(this);
    if (_side == _HistorySide.undo && _maxUndoOrder != null) {
      if (order > (_maxUndoOrder![cell] ?? 0)) _maxUndoOrder![cell] = order;
    }
    sort(cell, edit);
  }

  _FieldEdit<T>? remove((String, Object) cell) {
    if (_hint == cell) _hint = null;
    _left?.remove(cell);
    final removed = fields.remove(cell);
    if (removed != null && _index != null) {
      final set = _index![cell];
      if (set != null) {
        set.remove(this);
        if (set.isEmpty) _index!.remove(cell);
      }
    }
    return removed;
  }

  /// Looks whether [edit], which can be the one of [cell], was refused or
  /// counts after all.
  void sort((String, Object) cell, _FieldEdit<T> edit) {
    if (!identical(fields[cell], edit)) return;
    if (edit.isOut) {
      if (_hint == cell) _hint = null;
      (_left ??= {...fields}).remove(cell);
    } else {
      _absentAt = -1;
      _left?[cell] = edit;
    }
  }

  // The step that these were made in, when the undo or redo of the others was
  // not refused with theirs.
  final _FieldsEdit<T>? _partOf;
  _FieldsEdit<T> get whole => _partOf ?? this;

  /// The cells of the row keyed [key].
  List<(String, Object)> rowOf(String key) => [
    for (final cell in fields.keys)
      if (cell.$1 == key) cell,
  ];

  /// Adds [change], unless that leads back to where the step began.
  void add(_StepChange<T> change) {
    final _StepChange(:key, :field, :turn) = change;
    final cell = (key, field.id);
    final edit = fields[cell] ?? _FieldEdit(field, turn, step: this);
    edit.make(turn);
    edit.isIdle &&
            CollectionEdits._sameValue(edit.before.value, edit.after.value)
        ? remove(cell)
        : put(cell, edit);
  }
}

/// The edit of a field in a step: undoing it leads to [before], redoing it to
/// [after].
final class _FieldEdit<T> {
  _FieldEdit(this.field, this._first, {required this.step})
    : before = _first.over,
      after = _first.shows,
      _made = _first.shows;

  /// Stands for the edits between [from] and [to] that the history has not.
  _FieldEdit.lost(
    _Value<T> from,
    _Value<T> to,
    this.field, {
    required this.step,
  }) : _first = _Turn.edit(to.now.value, over: from)..end(_TurnState.stored),
       before = from.now,
       after = to.now,
       _made = to;

  final ItemField<T> field;

  /// The step that it is a part of.
  _FieldsEdit<T> step;

  // The change that began it, and what the last one made.
  final _Turn<T> _first;
  _Value<T> _made;

  _Value<T> before;
  _Value<T> after;

  void make(_Turn<T> turn) {
    turn.edits.add(this);
    after = _made = turn.shows;
  }

  /// Whether nothing of it is left, as it was refused.
  bool get isOut =>
      _made.isOut &&
      CollectionEdits._sameValue(_made.now.value, _first.over.now.value);

  /// Whether it leads nowhere.
  bool get isIdle =>
      isOut || CollectionEdits._sameValue(before.now.value, after.now.value);

  /// It is undone now or, unless [isUndo], redone, and the field shows [shown].
  /// That is what the opposite leads back to.
  void leave(_Value<T> shown, {required bool isUndo}) {
    final value = shown.now;
    if (isUndo) {
      after = value;
    } else {
      before = value;
      if (!_first._isStored && !_first._isIn(value)) _first.over = value;
    }
  }
}

/// A value that a field showed.
final class _Value<T> {
  _Value(this.value, {_Turn<T>? by}) : _by = by;

  final Object? value;

  // The edit that put it there, as long as that can be refused.
  _Turn<T>? _by;

  /// Whether it was refused.
  bool get isOut => _by?._isOut ?? false;

  /// This one or, once it was refused, the one that was there before it.
  _Value<T> get now {
    var value = this;
    while (value.isOut) {
      value = value._by!._origin.over;
    }
    return value;
  }
}

/// A change that does, undoes or redoes an edit.
final class _StepChange<T> extends FieldChange<T> {
  _StepChange(String key, ItemField<T> field, this.turn)
    : super(key, field, turn.shows.value);

  const _StepChange._(super.key, super.field, super.value, this.turn);

  final _Turn<T> turn;

  /// The history may no longer follow the row, so this tells it the new key.
  @override
  _StepChange<T> withKey(String key) {
    turn.isOf?.key = key;
    return _StepChange._(key, field, value, turn);
  }
}

typedef _PendingRestore<T> = ({
  (String, Object) cell,
  _FieldEdit<T> edit,
  int revertGroup,
});

enum _HistorySide { none, undo, redo }

enum _TurnKind { edit, undo, redo, revert }

/// What a change does in the history of its field, and what became of it.
final class _Turn<T> {
  /// Puts [value] into a field that shows [over].
  _Turn.edit(Object? value, {required this.over})
    : kind = _TurnKind.edit,
      edits = [],
      _first = null {
    shows = _Value(value, by: this);
    _open = 1;
  }

  /// Undoes [edits] at once, the oldest one first, or redoes the only one. The
  /// field [shows] a value again that was there before.
  _Turn.again(
    this.edits, {
    required this.shows,
    required this.kind,
    this.revertGroup = 0,
  }) : over = shows,
       _first = shows._by?._origin {
    _origin._open++;
    if (_first case final first? when !first.isBack) {
      if (first._also case final also?) {
        also.forEach(_carry);
      }
    }
  }

  final _TurnKind kind;
  final List<_FieldEdit<T>> edits;

  /// Earlier edits to restore if an open edit/redo turn showing the accepted
  /// value during a [CollectionEdits.revert] fails.
  List<_FieldEdit<T>>? reverts;

  /// Revert wave associated with this turn's restored edits, or `0` for none.
  int revertGroup = 0;

  /// What the field shows by it.
  late final _Value<T> shows;

  /// What the field showed before an edit.
  _Value<T> over;

  // The edit that had put its value there before. That one knows whether the
  // value was stored or refused, and how many changes that put it there can
  // still be stored.
  final _Turn<T>? _first;
  List<_Turn<T>>? _also;
  int _open = 0;
  bool _isStored = false;
  bool _isRefused = false;

  _Turn<T> get _origin => _first ?? this;

  void _carry(_Turn<T> target) {
    final origin = target._origin;
    if (identical(origin, _origin) || origin._isStored) return;
    final also = _also ??= [];
    if (also.any((other) => identical(other, origin))) return;
    also.add(origin);
    if (!_isClosed) {
      origin._open++;
    } else if (_state == _TurnState.stored && !isBack) {
      origin._keep();
    }
  }

  /// Whether [_origin] appears in the unwrap chain of [value].
  bool _isIn(_Value<T> value) {
    final origin = _origin;
    var v = value;
    while (true) {
      final turn = v._by?._origin;
      if (turn == null) return false;
      if (identical(turn, origin)) return true;
      v = turn.over;
    }
  }

  bool get _isOut {
    final _Turn(:_open, :_isStored, :_isRefused) = _origin;
    return _isRefused && !_isStored && _open == 0;
  }

  void _keep() {
    if (_isStored) return;
    _isStored = true;
    shows._by = null;
  }

  _TurnState _state = _TurnState.sent;

  /// Whether it was refused or given up.
  bool get isOver => _state.index > _TurnState.sent.index;

  /// Whether one of the two redoes what the other one undoes.
  bool isOppositeOf(_Turn<T> other) =>
      {kind, other.kind}.containsAll([_TurnKind.undo, _TurnKind.redo]) &&
      identical(edits.single, other.edits.single);

  /// The turns that it is or was one of, and its number there.
  _Unsettled<T>? isOf;
  int _number = 0;

  /// The accepted value of the field when it was made.
  late _Value<T> accepted;

  /// Whether no later one was stored.
  bool get isAfterStored => _number > isOf!._stored;

  /// Whether it was refused or given up when no later one lay on it.
  bool isTakenBack = false;
  bool _isClosed = false;

  /// Whether its step is not where it leads, as it was refused or taken back.
  bool get isBack => isTakenBack || _state == _TurnState.refused;

  /// It is [state] now. Returns whether that is news.
  bool end(_TurnState state) {
    if (state.index <= _state.index) return false;
    final wasBack = isBack;
    _state = state;
    if (state != _TurnState.givenUp) _close();
    if (state == _TurnState.refused) {
      _origin._isRefused = true;
      if (_also case final also?) {
        for (final other in also) {
          other._isRefused = true;
        }
      }
    }
    if (state == _TurnState.stored) {
      _origin._keep();
      if (!wasBack) {
        if (_also case final also?) {
          for (final other in also) {
            other._keep();
          }
        }
      }
    }
    return true;
  }

  /// It was refused or given up, and no later one lies on it.
  void takeBack() {
    isTakenBack = true;
    _close();
    if (kind == _TurnKind.edit) _origin._isRefused = true;
  }

  void _close() {
    if (_isClosed) return;
    _isClosed = true;
    _origin._open--;
    if (_also case final also?) {
      for (final other in also) {
        other._open--;
      }
    }
  }
}

/// What is known of a turn. Each one says more than those before it.
enum _TurnState {
  sent,

  /// It was given up or timed out, and can still be stored.
  givenUp,

  /// It was given up before it was sent.
  unsent,
  refused,
  stored,
}

/// The turns of a field, the oldest one first, since the last one that was
/// stored.
final class _Unsettled<T> {
  _Unsettled(
    this.key,
    this.field,
    this._from, {
    required this.accepted,
    required this.hasChanged,
  });

  /// The key of the row.
  String key;
  final ItemField<T> field;

  /// The accepted value, also when the field shows it.
  _Value<T> accepted;

  /// Whether the field had another value than the [accepted] one before the
  /// [turns].
  bool hasChanged;

  // What the field showed before the [turns].
  _Value<T> _from;
  final turns = <_Turn<T>>[];

  // Turns that timed out and have neither been stored nor definitively refused.
  final _timedOut = <_Turn<T>>{};

  // Open edit/redo turns that carried pre-revert steps for a revert.
  final _revertedTurns = <_Turn<T>>{};

  /// Whether at least one timed-out turn may still have been stored on the
  /// server.
  bool get hasTimedOut => _timedOut.isNotEmpty;

  /// The last one there was. The field can go on showing its value when it was
  /// refused.
  late _Turn<T> last;

  /// One that was stored after it was taken back, while [turns] lie on it.
  _Turn<T>? late;

  // The numbers of the last one there was, of the last one that was stored, and
  // of the last one before the field was accepted.
  int _count = 0;
  int _stored = 0;
  int _accepted = 0;

  /// What the field shows, as far as can be told without its row.
  _Value<T> get shows => (turns.lastOrNull?.shows ?? _from).now;

  /// What the field shows when its value is [value].
  _Value<T> showing(Object? value) =>
      [shows, last.shows]
          .where((shown) => CollectionEdits._sameValue(shown.value, value))
          .firstOrNull ??
      _Value(value);

  /// Whether the field shows [value] although that was refused.
  bool isRefused(Object? value) =>
      last.isTakenBack &&
      CollectionEdits._sameValue(last.shows.value, value) &&
      !CollectionEdits._sameValue(shows.value, value);

  /// Whether nothing is left of what was made since the field was accepted.
  bool get isClean =>
      turns.isEmpty &&
      (!hasChanged ||
          CollectionEdits._sameValue(_from.now.value, accepted.now.value));

  /// Whether nothing that is still to come concerns the field.
  bool get isDone =>
      turns.isEmpty &&
      !last.isTakenBack &&
      !hasTimedOut &&
      _revertedTurns.isEmpty;

  /// What the field shows is accepted, whatever comes of the [turns].
  void accept(_Value<T> shown) {
    accepted = shown.now;
    _accepted = _count;
    _timedOut.clear();
    for (final turn in _revertedTurns) {
      turn.reverts = null;
    }
    _revertedTurns.clear();
    hasChanged =
        turns.isNotEmpty &&
        !CollectionEdits._sameValue(_from.now.value, accepted.now.value);
  }

  /// The next turn begins with a field that shows [shown].
  void start(_Value<T>? shown) {
    if (shown == null || turns.isNotEmpty || isRefused(shown.value)) return;
    if (isClean && !hasTimedOut) accepted = shown;
    _from = shown;
  }

  void add(_Turn<T> turn) {
    turn
      ..isOf = this
      ..accepted = accepted
      .._number = ++_count;
    turns.add(turn);
    last = turn;
  }

  /// Takes back the last ones that are over, and returns them, the last one
  /// first.
  List<_Turn<T>> takeBack() {
    final start = turns.lastIndexWhere((turn) => !turn.isOver) + 1;
    final over = turns.sublist(start).reversed.toList();
    turns.length = start;
    for (final turn in over) {
      turn.takeBack();
    }
    return over;
  }

  /// [turn] was stored, so nothing before it counts any more.
  void passTo(_Turn<T> turn) {
    turns.removeWhere((other) => other._number <= turn._number);
    _timedOut.removeWhere((other) => other._number <= turn._number);
    turn.isTakenBack = false;
    if (!turn.isAfterStored) return;
    // The field can have been changed anew since that was taken back.
    if (turn._number > _accepted) accepted = turn.accepted;
    _from = turn.shows;
    _stored = turn._number;
    hasChanged = !CollectionEdits._sameValue(
      turn.shows.value,
      accepted.now.value,
    );
    late = null;
  }
}

/// Gives a row its new key in the steps made while it was there. The steps
/// before and after it can be about another row that had the same key.
final class _RenamedRow<T> {
  _RenamedRow(
    this.key,
    this.newKey, {
    required this.now,
    required this.isKnown,
  });

  final String key;
  final String newKey;

  /// The item that is there now.
  final ({T item})? now;

  /// Whether the steps have edits of a row with the new key already, which go
  /// on instead of those of this one.
  final bool isKnown;

  /// The item that the step which it came with added, if one was found.
  T? added;

  /// Goes back over [steps] with the values that the row has after them, and
  /// returns those from before. They are `null` where it is not there.
  Map<Object, FieldChange<T>>? goBack(
    List<_Edit<T>> steps, {
    required Map<Object, FieldChange<T>>? from,
  }) => _follow(
    steps.expand(CollectionEdits._editsIn).toList().reversed,
    from,
    isAhead: false,
  );

  /// Goes on over [steps] with the values that the row has before them, and
  /// returns those from after.
  Map<Object, FieldChange<T>>? goAhead(
    List<_Edit<T>> steps, {
    required Map<Object, FieldChange<T>>? from,
  }) => _follow(steps.expand(CollectionEdits._editsIn), from, isAhead: true);

  Map<Object, FieldChange<T>>? _follow(
    Iterable<_Edit<T>> edits,
    Map<Object, FieldChange<T>>? from, {
    required bool isAhead,
  }) {
    if (from == null) return null;
    final values = {...from};
    for (final edit in edits) {
      if (edit is _RowEdit<T> && edit.key == key) {
        // Else it is about the row before or after this one.
        if (edit.added != isAhead) {
          if (edit.added) added = edit.item;
          if (now case (:final item)?) {
            edit.rekey(newKey, item, [...values.values]);
          }
        }
        return null;
      }
      if (edit is! _FieldsEdit<T>) continue;
      final cells = edit.rowOf(key);
      for (final cell in cells) {
        final change = edit.remove(cell)!;
        if (!isKnown) edit.put((newKey, cell.$2), change);
      }

      for (final cell in edit.rowOf(newKey)) {
        final _FieldEdit(:field, :before, :after) = edit.fields[cell]!;
        final value = (isAhead ? after : before).now.value;
        values[field.id] = FieldChange(newKey, field, value);
      }
    }
    return values;
  }
}

final class _RowEdit<T> extends _Edit<T> {
  _RowEdit({
    required this.key,
    required T item,
    required this.added,
    required this.index,
    this.fields,
  }) : _item = item;
  String key;
  T _item;
  List<FieldChange<T>> _values = const [];

  /// The item to put into the list.
  T get item => _values.fold(
    _item,
    (item, change) => change.field.write(item, change.value),
  );
  final bool added;
  final int? index;

  // What puts the accepted values of the row's edited fields back, captured at
  // removal time.
  Map<Object, FieldChange<T>>? fields;

  void rekey(String key, T item, List<FieldChange<T>> values) {
    this
      ..key = key
      .._item = item
      .._values = values
      ..fields = _withKey(fields, key);
  }
}

class _UndoHistory<T> {
  _UndoHistory({required this.maxEntries}) {
    if (maxEntries <= 0) {
      throw ArgumentError.value(maxEntries, 'maxEntries', 'Must be positive');
    }
  }

  final int maxEntries;
  final _undo = <_Edit<T>>[];
  final _redo = <_Edit<T>>[];
  final Map<(String, Object), Set<_FieldsEdit<T>>> byCell = {};
  final Map<(String, Object), int> maxUndoOrder = {};
  bool _disposed = false;

  int get undoCount => _undo.length;
  int get redoCount => _redo.length;
  List<_Edit<T>> get undo => _undo;

  bool get isFull => _undo.length >= maxEntries;

  /// The steps to undo or, with [redo], to redo, the next one first.
  Iterable<_Edit<T>> side({required bool redo}) =>
      (redo ? _redo : _undo).reversed;

  _Edit<T>? last({required bool redo}) => (redo ? _redo : _undo).lastOrNull;

  /// All steps in the order they were made.
  List<_Edit<T>> get steps => [..._undo, ..._redo.reversed];

  int undoIndexWhere(bool Function(_Edit<T> step) test) {
    for (var i = 0; i < _undo.length; i++) {
      if (test(_undo[i])) return i;
    }
    return -1;
  }

  void _attach(_Edit<T> entry, _HistorySide side) {
    if (entry is _FieldsEdit<T>) {
      return entry.attach(side, byCell, maxUndoOrder);
    }
    if (entry is _Group<T>) {
      for (final step in CollectionEdits._fieldsEditsIn(entry)) {
        step.attach(side, byCell, maxUndoOrder);
      }
    }
  }

  void _detach(_Edit<T> entry) {
    if (entry is _FieldsEdit<T>) return entry.detach();
    if (entry is _Group<T>) {
      for (final step in CollectionEdits._fieldsEditsIn(entry)) {
        step.detach();
      }
    }
  }

  /// Makes [entry] the next step to undo, or with [redo] to redo.
  void put(_Edit<T> entry, {required bool redo}) {
    (redo ? _redo : _undo).add(entry);
    _attach(entry, redo ? _HistorySide.redo : _HistorySide.undo);
  }

  /// Inserts [entry] into the undo stack at [index].
  void insertUndo(int index, _Edit<T> entry) {
    _undo.insert(index, entry);
    _attach(entry, _HistorySide.undo);
  }

  /// Removes the last step to undo.
  void removeLast() => _detach(_undo.removeLast());

  /// Removes the step to undo that was made as number [index].
  void removeAt(int index) => _detach(_undo.removeAt(index));

  /// Adds [entry], made instead of what was undone.
  void record(_Edit<T> entry) {
    if (_disposed) throw StateError('Undo history is disposed');
    _redo
      ..forEach(_detach)
      ..clear();
    _undo.add(entry);
    _attach(entry, _HistorySide.undo);
  }

  /// Moves the last undo step, or with [forward] the last redo step, to the
  /// other side once [action] has applied it. Returns whether it did.
  bool move(void Function(_Edit<T> entry) action, {required bool forward}) {
    if (_disposed) throw StateError('Undo history is disposed');
    final (source, destination) = forward ? (_redo, _undo) : (_undo, _redo);
    if (source.isEmpty) return false;
    final entry = source.last;
    action(entry);
    if (_disposed) return false;
    source.removeLast();
    destination.add(entry);
    _attach(entry, forward ? _HistorySide.undo : _HistorySide.redo);
    return true;
  }

  /// Puts two steps in the place of the last undo step, or with [forward] of
  /// the last redo step: [done], to undo, and [undone], to redo.
  void split(_Edit<T> done, _Edit<T> undone, {required bool forward}) {
    _detach((forward ? _redo : _undo).removeLast());
    _undo.add(done);
    _attach(done, _HistorySide.undo);
    _redo.add(undone);
    _attach(undone, _HistorySide.redo);
  }

  void clear() {
    if (_disposed) return;
    _undo
      ..forEach(_detach)
      ..clear();
    _redo
      ..forEach(_detach)
      ..clear();
    byCell.clear();
    maxUndoOrder.clear();
  }

  void dispose() {
    if (_disposed) return;
    clear();
    _disposed = true;
  }
}
