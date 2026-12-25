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

/// The change of a field from the value before it.
typedef _Move<T> = ({FieldChange<T> change, Object? before});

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
/// Edits, [undo], [redo] and [revert] put the values of fields into the rows
/// through one function. An application that saves its edits passes its own, so
/// that undoing an edit saves the value from before, and calls [forget] for a
/// value that the server refused, and [rebase] for one of somebody else.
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
  ///
  /// With thousands of steps, being told that a [revert] was refused takes
  /// long: each step is looked at again for each field.
  CollectionEdits(
    this.controller, {
    int maxEntries = 100,
    void Function(List<FieldChange<T>> changes)? write,
  }) : _writer = write,
       _history = _UndoHistory<_Edit<T>>(maxEntries: maxEntries) {
    if (!controller.isDisposed) controller.addKeyListener(_onKeyChanged);
  }

  /// The [CollectionController] mutated by this edit tracker.
  final CollectionController<T> controller;

  final void Function(List<FieldChange<T>> changes)? _writer;
  final _UndoHistory<_Edit<T>> _history;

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

  // Rows edited by a callback or a listener of an undo or a redo, or by an edit
  // that is no step, or whose undo was refused after an edit: the steps to the
  // accepted rows do not know of it, so the values they hold may be wrong.
  final Set<String> _editedByCallbacks = {};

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

  static bool _sameValue(Object? a, Object? b) => ItemField.areSame(a, b);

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
    final edit = _history.last(redo: redo);
    if (edit == null) return;
    yield* {
      for (final step in _fieldsEditsIn(edit))
        for (final edit in step.fields.values) edit.field.id,
    };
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
  }) => setFields([
    FieldChange(key, ItemField(id: field, read: read, write: write), value),
  ]);

  /// Makes [changes] as one undoable step.
  ///
  /// Changes of absent items and changes to the value a field has already are
  /// left out. Returns `false` when none is left.
  ///
  /// [again] has the changes to a value that was refused before, each with the
  /// value that is stored, which is the one it is undone to. The field can
  /// still show the refused one. It is a step once it is stored, and no longer
  /// than it can be.
  ///
  /// [over] has the last value of a field that its row does not show, as it
  /// cannot hold that together with the value of another field. A change is
  /// undone to that one, not to the older one that shows instead.
  bool setFields(
    Iterable<FieldChange<T>> changes, {
    Map<FieldChange<T>, Object?> again = const {},
    Map<FieldChange<T>, Object?> over = const {},
  }) {
    ensureActive();
    final last = _transaction?.lastOrNull;
    final step = last is _FieldsEdit<T> ? last : _FieldsEdit<T>();
    final written = <_StepChange<T>>[];
    final before = <({Object? value, bool isAgain})>[];
    // The last change of a field is the one that counts.
    final byField = {
      for (final change in changes) (change.key, change.field.id): change,
    };
    for (final change in byField.values) {
      final FieldChange(:key, :field, :value) = change;
      if (_find(key) case (:final item)) {
        final isAgain = again.containsKey(change);
        final previous = isAgain ? again[change] : field.read(item);
        if (_sameValue(previous, value)) continue;
        final isOver =
            !isAgain &&
            over.containsKey(change) &&
            !_sameValue(over[change], value);
        before.add((
          value: isOver ? over[change] : previous,
          isAgain: isAgain,
        ));
        written.add(_StepChange(key, field, value));
      }
    }
    if (written.isEmpty) return false;
    _edit(() {
      _write(written);
      if (_disposed) return;
      if (_applying) {
        _editedByCallbacks.addAll([for (final change in written) change.key]);
      } else {
        for (final (index, change) in written.indexed) {
          final (value: previous, :isAgain) = before[index];
          if (isAgain) _takeBackUndoTo(change);
          final lastTurn = _lastTurnOf(change.key, change.field.id);
          final last = lastTurn?.leadsTo;
          final edit = step.add(
            change,
            before: previous,
            // A custom step can have changed the field in between.
            previous: last != null && _sameValue(last.after, previous)
                ? last
                : null,
          );
          if (edit != null) {
            final undone = _undoneTo(previous, change.key, change.field.id);
            if (undone != null) edit.startAt(undone);
          }
          if (isAgain && edit != null) {
            edit.refuse();
            // The undo to a value that was refused did not make it.
            if (last != null &&
                !lastTurn!.isUndo &&
                _sameValue(last.after, change.value)) {
              _replace(last, by: edit);
            }
          }
          _takenBackAs(change)?.again = edit;
          change.turn
            ..edit = edit
            ..leadsTo = edit;
        }
        _expect(written, [
          for (final (:value, isAgain: _) in before) (value: value),
        ]);
        if (!identical(step, last)) _transaction!.add(step);
      }
      _settleTold();
    });
    return true;
  }

  // The value of [change] was refused before. When it was an undo that led to
  // it, or several, the edits that these were to undo are done.
  void _takeBackUndoTo(FieldChange<T> change) {
    final FieldChange(:key, :field, :value) = change;
    for (;;) {
      final turn = _lastTurnOf(key, field.id);
      if (turn == null || !turn.isUndo) return;
      if (!_sameValue(turn.after, value)) return;
      turn.end(_TurnState.givenUp);
      _takeBackLast((key, field.id));
    }
  }

  // The row keyed [key], or `null` when there is none. A nullable T can hold a
  // null item.
  ({T item})? _find(String key) => switch (controller[key]) {
    final item? => (item: item),
    null when null is T && controller.containsKey(key) => (item: null as T),
    null => null,
  };

  // Puts [changes] into the rows and tracks which fields differ from the
  // accepted ones. Returns what they held before.
  List<({Object? value})?> _write(List<FieldChange<T>> changes) {
    final before = _valuesOf(changes);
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
    if (_disposed) return before;
    for (final (index, change) in changes.indexed) {
      if (before[index] case (:final value)) {
        _track((change: change, before: value));
      }
    }
    _trackUnsettled(changes);
    return before;
  }

  // What the fields of [changes] hold now, with `null` for an absent row.
  List<({Object? value})?> _valuesOf(List<FieldChange<T>> changes) => [
    for (final FieldChange(:key, :field) in changes)
      if (_find(key) case (:final item)) (value: field.read(item)) else null,
  ];

  // How the fields of [changes] got from [before] to what they hold now.
  List<_Move<T>> _movesOf(
    List<FieldChange<T>> changes,
    List<({Object? value})?> before,
  ) => [
    for (final (index, now) in _valuesOf(changes).indexed)
      if ((before[index], now) case (final before?, final now?))
        (
          change: FieldChange(
            changes[index].key,
            changes[index].field,
            now.value,
          ),
          before: before.value,
        ),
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

  // Remembers the accepted value of the field that [move] wrote. An added or a
  // replaced row has none: it is dirty as a whole.
  void _track(_Move<T> move) {
    final (change: FieldChange(:key, :field, :value), :before) = move;
    if (_added.contains(key) || _replaced.containsKey(key)) return;
    final fields = _originals[key] ??= {};
    final unsettled = _unsettled[key]?[field.id];
    final accepted = fields[field.id] ??= switch (unsettled?.accepted) {
      (:final value) => FieldChange(key, field, value),
      null => FieldChange(key, field, before),
    };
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
  /// another key, in that order: an equal change says nothing about a step. A
  /// refused edit is no step any more, unless an undo or a redo stored its
  /// value or can still do so, or it was undone before: then [redo] tries it
  /// again. A refused [undo] or [redo] can be done again, unless another edit
  /// of the field followed it.
  ///
  /// When the refusal [isFinal], as of a value that its row cannot hold, doing
  /// it again would do nothing. So the field leaves the step: the next [undo]
  /// goes on with the step before, and [canUndo] is `false` without one. The
  /// row differs from the accepted one all the same, so [isDirty] stays `true`.
  ///
  /// See also [settle], which is told of the other ones, and [rebase], which is
  /// told of the values of somebody else.
  void forget(
    Iterable<FieldChange<T>> changes, {
    required void Function() restore,
    bool isFinal = false,
  }) {
    ensureActive();
    final refused = [for (final change in changes) _ofRowNow(change)];
    final cells = {
      for (final change in refused) (change.key, change.field.id): change,
    }.values.toList();
    // What is being written counts as written, so also when it was refused
    // before its row had it.
    final before = [
      for (final (index, held) in _valuesOf(cells).indexed)
        if (held != null && _beingWritten.contains(cells[index]))
          (value: cells[index].value)
        else
          held,
    ];
    _batched(restore);
    if (_disposed || refused.isEmpty) return;
    final moves = _movesOf(cells, before);
    _tell(() {
      moves.forEach(_track);
      for (final change in refused) {
        _settle(change, _TurnState.refused, isFinal: isFinal);
      }
      _trackUnsettled(refused);
      return true;
    });
  }

  /// Tells that [changes], which the function given to this tracker had to
  /// write, were stored or, when they are not [isStored], that each was given
  /// up for a newer change of its field. [forget] is told of refused ones, also
  /// when newer ones lie on them.
  ///
  /// Pass [isOpen] with those that were given up after they were sent, or that
  /// timed out under a newer one, and tell of each again when its answer comes:
  /// here when it was stored after all, and [forget] when it was refused. A
  /// refused one can still be stored, too, as after a timeout.
  ///
  /// Until then the tracker keeps what it takes to take them back. When all
  /// changes after the last stored one are refused, the history is as it was
  /// after that one. An edit that was given up stays a step under a newer one,
  /// also when no answer ever comes, until it is refused.
  ///
  /// A server can store another value than it was sent, such as a text without
  /// the spaces around it. [storedAs] holds that value for each such change.
  /// When it had come to [rebase] before, it was not of somebody else. Give
  /// what came back also when it was read after a later change was stored.
  ///
  /// The answer can show that an [undo] made before it has led to a value
  /// that was no one else's. Then the right one is written after it, together
  /// with that of the other fields of the row, once the answers to these cannot
  /// show the same. When the row is not there, or the undo was stored before
  /// the answer came, so that nothing tells what the server has made of the
  /// edit, the edit is a step again instead.
  void settle(
    Iterable<FieldChange<T>> changes, {
    required bool isStored,
    bool isOpen = false,
    Map<FieldChange<T>, Object?> storedAs = const {},
  }) {
    ensureActive();
    final settled = [
      for (final change in changes)
        (
          change,
          stored: storedAs.containsKey(change)
              ? storedAs[change]
              : change.value,
        ),
    ];
    final state = isStored
        ? _TurnState.stored
        : isOpen
        ? _TurnState.givenUp
        : _TurnState.unsent;
    _tell(() {
      var isChanged = false;
      for (final (change, :stored) in settled) {
        isChanged |= _settle(change, state, stored: stored);
      }
      _trackUnsettled(settled.map((it) => _ofRowNow(it.$1)));
      return isChanged;
    });
  }

  /// Tells that [changes] came from elsewhere: somebody else has put the values
  /// into the fields. The rows need not show them, or be there: they can lie
  /// under changes that the function given to this tracker had to write.
  ///
  /// Such a change is made on that value from now on, so that is what [undo]
  /// and [revert] lead to. One that is stored already is undone to the value
  /// from before it, also when somebody else has changed the field since. The
  /// same holds for a value that comes after a later change was stored, but
  /// before the answer to an earlier one: nothing tells which was there first.
  ///
  /// The server can also send back what it has just stored, before its answer.
  /// So a value that one of the changes on their way has counts for nothing
  /// until that one is refused, and [settle] takes back one that a change was
  /// stored as, also for an edit that later ones have replaced since.
  void rebase(Iterable<FieldChange<T>> changes) {
    ensureActive();
    final given = [...changes];
    _tell(() {
      var isChanged = false;
      for (final FieldChange(:key, :field, :value) in given) {
        final unsettled = _unsettled[key]?[field.id];
        if (unsettled == null) continue;
        unsettled.receive(value);
        isChanged |= _layNewsOn(key, field, unsettled);
      }
      _trackUnsettled(given);
      return isChanged;
    });
  }

  // Puts the last news of [unsettled] under its turns, unless one of them can
  // have stored that value. Returns whether it did.
  bool _layNewsOn(String key, ItemField<T> field, _Unsettled<T> unsettled) {
    final news = unsettled.newsOfOthers;
    if (news == null) return false;
    // Those that were stored late never showed.
    final _Unsettled(:held, :before, :late) = unsettled;
    final from = late.isEmpty ? held : before;
    final hasMoved = _moveAccepted(
      key,
      field,
      unsettled,
      from: from,
      to: news.value,
      isShown: unsettled.turns.isEmpty,
    );
    if (hasMoved) news.accepted = (value: from);
    unsettled.lay(news);
    return true;
  }

  // [turn] was stored as [value]. When that came from elsewhere before, it was
  // no value of somebody else. Returns whether it had been taken for one.
  //
  // Unless [isSure], a later turn can have put it there. Then all that came
  // while [turn] was on its way can be what the server has made of that, when
  // [value] [isNew].
  bool _takeNewsOff(
    String key,
    ItemField<T> field,
    _Turn<T> turn,
    Object? value, {
    required bool isSure,
    required bool isNew,
  }) {
    final unsettled = _unsettled[key]?[field.id];
    final news = {
      ...turn.edit!.now.newsOf(turn, value, orAny: isNew),
      ...?unsettled?.newsOf(turn, value, orAny: isNew),
      // A later one can have been stored before it, also when it was refused.
      if (turn.isPassed)
        for (final edit in _editsOf(key, field.id))
          ...edit.newsOf(turn, value, orAny: isNew),
    };
    if (news.isEmpty) return false;
    if (!isNew) turn.seenIn(news.first);
    for (final it in news) {
      it.isOwn = true;
    }
    if (turn.leadsTo case final made?
        when news.any((it) => unsettled?.isMisledBy(it) ?? false)) {
      unsettled!.misled = (made: made, isSure: isSure);
      _misled.add(key);
    }
    for (final it in news.toList().reversed) {
      // What came after the last of them lies over what [turn] has made.
      final isLast = identical(it, news.last);
      _takeOff(key, field, turn, it, isUnderLater: isSure && isLast);
    }
    return true;
  }

  void _takeOff(
    String key,
    ItemField<T> field,
    _Turn<T> turn,
    _News<T> news, {
    required bool isUnderLater,
  }) {
    final unsettled = _unsettled[key]?[field.id];
    final later = unsettled?.takeOff(news) ?? const [];
    if (isUnderLater) {
      for (final it in later) {
        it.comesAfter(turn);
      }
    }
    final accepted = news.accepted;
    if (accepted == null) return;
    final moved = [...later.where((it) => it.accepted != null)];
    if (moved.isNotEmpty && unsettled!.hasUndone(turn)) {
      moved.first.accepted = accepted;
      return;
    }
    for (final it in moved) {
      it.accepted = null;
    }
    _moveAccepted(
      key,
      field,
      unsettled,
      from: (moved.lastOrNull ?? news).value,
      to: accepted.value,
    );
  }

  // The rows with fields that are [_Unsettled.misled].
  final _misled = <String>{};

  // Undoes again what is left of those that are [_Unsettled.misled], unless
  // something else has followed. Edits that cannot be undone now, or perhaps
  // need not be, are steps again.
  //
  // The values of a row can belong together, so they are written together: once
  // no other field of it can still turn out to be one of them.
  void _undoAgain() {
    final changes = <_StepChange<T>>[];
    for (final key in [..._misled]) {
      final fields = [...?_unsettled[key]?.values];
      if (fields.any((it) => it.canBeMisled)) continue;
      _misled.remove(key);
      // The field that was edited first is written last, as undoing would.
      for (final ofField in fields.reversed) {
        final misled = ofField.misled;
        if (misled == null) continue;
        if (ofField.isUnderOther) {
          _misled.add(key);
          continue;
        }
        ofField.misled = null;
        final _Unsettled(:field, lastSettling: last, :isMisled) = ofField;
        final cell = (key, field.id);
        if (isMisled) {
          final edits = last!.mislead(misled.made);
          if (misled.isSure && _find(key) != null) {
            final again = _Turn<T>.revert(edits);
            changes.add(_StepChange(key, field, again.after, turn: again));
            continue;
          }
          ofField.leadTo(misled.made);
          for (final edit in edits) {
            _giveBackEdit(cell, edit);
          }
        }
        _letGo(cell);
      }
    }
    if (changes.isNotEmpty) {
      _applying = true;
      try {
        _batched(() => _expect(changes, _write(changes)));
      } finally {
        _applying = false;
      }
      if (_disposed) return;
      _settleTold();
    }
    notifyChanged();
  }

  // Makes [to] the accepted value of the field, if [from] is. Returns whether
  // it was. With [isShown] there is nothing over [to].
  bool _moveAccepted(
    String key,
    ItemField<T> field,
    _Unsettled<T>? unsettled, {
    required Object? from,
    required Object? to,
    bool isShown = false,
  }) {
    // The row can be away, or get the value only after this.
    final (:shown, :isUntouched) = switch ((unsettled?.turns, _find(key))) {
      _ when isShown => (shown: to, isUntouched: true),
      (_, (:final item)?) => (shown: field.read(item), isUntouched: false),
      ([..., final last], null) => (shown: last.after, isUntouched: false),
      ([] || null, null) => (shown: from, isUntouched: true),
    };
    final accepted = _originals[key]?[field.id];
    final isAccepted = switch ((unsettled?.accepted, accepted)) {
      ((:final value), _) => _sameValue(value, from),
      (null, final accepted?) => _sameValue(accepted.value, from),
      (null, null) => isUntouched || _sameValue(shown, from),
    };
    if (!isAccepted) return false;
    if (unsettled?.accepted != null) unsettled!.accepted = (value: to);
    _originals[key]?.remove(field.id);
    _track((change: FieldChange(key, field, shown), before: to));
    return true;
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
    if (_misled.isNotEmpty) {
      unawaited(_run(_undoAgain));
    }
    return isChanged;
  }

  // The [changes] were written over what the fields held [before], and nobody
  // told what became of them.
  void _expect(
    List<_StepChange<T>> changes,
    List<({Object? value})?> before,
  ) {
    if (_writer == null) return;
    for (final (index, change) in changes.indexed) {
      final _StepChange(:key, :field, :turn) = change;
      if (turn.edit == null) {
        _editedByCallbacks.add(key);
        continue;
      }
      final unsettled = (_unsettled[key] ??= {})[field.id] ??= _Unsettled(
        key,
        field,
      );
      if (unsettled.turns.isEmpty) {
        final accepted = _originals[key]?[field.id] ?? change;
        unsettled.accepted = (value: accepted.value);
        final held = before[index];
        unsettled.startFrom(held == null ? turn.before : held.value);
      }
      unsettled.add(turn..value = change.value);
      turn.begin();
    }
  }

  // Tracks what the rows of [changes] show now in their fields with unsettled
  // turns. A row can lose the change of another field with one that the two do
  // not go together without, and get it back.
  void _trackUnsettled(Iterable<FieldChange<T>> changes) {
    if (_unsettled.isEmpty) return;
    for (final key in {for (final change in changes) change.key}) {
      final row = _find(key);
      if (row == null) continue;
      for (final _Unsettled<T>(:field, :accepted) in [
        ...?_unsettled[key]?.values,
      ]) {
        if (accepted == null) continue;
        final shown = FieldChange(key, field, field.read(row.item));
        _track((change: shown, before: accepted.value));
      }
    }
  }

  // The last change of a field, when that one can still be refused.
  _Turn<T>? _lastTurnOf(String key, Object field) =>
      _unsettled[key]?[field]?.turns.lastOrNull;

  // The edit that the last change of a field has undone, if that is where the
  // field got [value] from. What the server has made of that edit can still
  // come.
  _FieldEdit<T>? _undoneTo(Object? value, String key, Object field) =>
      switch (_unsettled[key]?[field]?.last) {
        _Turn(isUndo: true, isDone: true, value: final written, :final edits)
            when _sameValue(written, value) =>
          edits.firstOrNull,
        _ => null,
      };

  // The edit that had the value of [change] last, when that was taken back. Its
  // answer can still come: that it was stored, also after it was refused.
  _FieldEdit<T>? _takenBackAs(FieldChange<T> change) {
    final FieldChange(:key, :field, :value) = change;
    final last = _unsettled[key]?[field.id]?.last;
    if (last == null || last.isUndo || !last.isTakenBack) return null;
    final edit = last.leadsTo;
    return edit != null && _sameValue(edit.after, value) ? edit : null;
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
    Object? stored,
    bool isFinal = false,
  }) {
    if (change is! _StepChange<T> || change.turn.edit == null) return false;
    final _StepChange(:field, :turn) = change;
    final FieldChange(:key) = _ofRowNow(change);
    final cell = (key, field.id);
    final unsettled = _unsettled[key]?[field.id];
    final isNews = turn.end(state);
    if (state == _TurnState.stored) {
      if (turn.leadsTo case final edit?) {
        if (edit.again case final again? when !again.isDropped) {
          edit.standFor(again);
        }
      }
      turn.isOf!.leaveOut(turn, stored);
      final isSure = !turn.isOf!.isOfOther(turn, stored);
      final hadNews = _takeNewsOff(
        key,
        field,
        turn,
        stored,
        isSure: isSure,
        isNew: !isSure && !turn.isOf!.isSeenFirst(turn, stored),
      );
      for (final other in turn.isOf!.answeredWith(turn, stored)) {
        _takeNewsOff(key, field, other, stored, isSure: false, isNew: true);
      }
      final isOfLater =
          !(hadNews && isSure) && turn.isOf!.isOfLater(turn, stored);
      final held = isOfLater ? change.value : stored;
      isOfLater ? turn.leadsTo?.store() : turn.leadsTo?.storeAs(stored);
      if (turn.isTakenBack) {
        turn.isOf!.passTo(change, stored: held);
        if (unsettled?.turns.isNotEmpty ?? false) {
          unsettled!.late.add(change);
          return false;
        }
        final had = _doAgain(cell, change);
        turn.isOf!.held = held;
        _track((change: FieldChange(key, field, held), before: had));
        _letGo(cell);
        return true;
      }
      if (!(unsettled?.turns.contains(turn) ?? false)) {
        _letGo(cell);
        return hadNews;
      }
      unsettled!.passTo(change, stored: held);
      if (isOfLater) unsettled.doubted = (value: stored);
      if (turn.leadsTo case final edit? when edit.isDropped && !edit.isFinal) {
        // It was refused before, so it is no step any more.
        unsettled.late.add(change);
      }
    } else {
      if (!isNews) return false;
      if (isFinal) _giveUp(cell, turn);
      if (unsettled != null) {
        unsettled
          ..hasLost = true
          ..endDoubt()
          ..followBase();
        _takeBackLast(cell);
        _layNewsOn(key, field, unsettled);
      }
      if (turn.leadsTo case final edit? when !edit.isPossible) {
        if (!_undone.contains(edit.step)) _drop(cell, edit);
      }
    }
    final isSettled = unsettled?.turns.isEmpty ?? true;
    final hasLost = unsettled?.hasLost ?? true;
    if (unsettled != null && isSettled) {
      for (final change in unsettled.late) {
        _doAgain(cell, change);
      }
      final _Unsettled(:held, :heldAs) = unsettled;
      if (heldAs != null) {
        // It was accepted before the server had made another value of it.
        _moveAccepted(
          key,
          field,
          unsettled,
          from: heldAs.value,
          to: held,
          isShown: true,
        );
        unsettled.heldAs = null;
      }
      // What somebody else has put there since is no change to take back.
      if (!_editedByCallbacks.contains(key)) {
        final isStored = state == _TurnState.stored && !unsettled.isUnderNews;
        final shown = isStored ? stored : held;
        _track((change: FieldChange(key, field, shown), before: held));
      }
      unsettled
        ..late.clear()
        ..hasLost = false
        ..accepted = null;
      _letGo(cell);
    }
    // A row can go on showing what was refused.
    final now = switch ((_unsettled[key]?[field.id], _find(key))) {
      (final unsettled?, _) =>
        unsettled.isAnswered ? (value: unsettled.held) : null,
      (_, (:final item)?) => (value: field.read(item)),
      _ => null,
    };
    // The server can have made what was there before of an edit.
    final isIdle =
        isSettled &&
        now != null &&
        turn.leadsTo != null &&
        _sameValue(turn.leadsTo!.before, now.value);
    if (!hasLost && !isIdle) return false;
    _dropIdle(cell, isSettled ? now : null);
    return true;
  }

  // Forgets the turns of [cell] once none of them counts any more.
  void _letGo((String, Object) cell) {
    final (key, field) = cell;
    final fields = _unsettled[key];
    if (!(fields?[field]?.isDone ?? false)) return;
    fields!.remove(field);
    if (fields.isEmpty) _unsettled.remove(key);
  }

  // Takes back the last turns of [cell] that were refused or given up.
  void _takeBackLast((String, Object) cell) {
    final turns = _unsettled[cell.$1]![cell.$2]!.takeBack();
    for (var i = 0; i < turns.length; i++) {
      // An undo and the redo after it leave the step where it was.
      if (i + 1 < turns.length && turns[i].isOppositeOf(turns[i + 1])) {
        i++;
      } else {
        _takeBack(cell, turns[i]);
      }
    }
  }

  // Does the opposite of [turn], the last one of [cell].
  void _takeBack((String, Object) cell, _Turn<T> turn) {
    for (final edit in turn.edits) {
      _takeBackEdit(cell, turn, edit);
    }
  }

  void _takeBackEdit(
    (String, Object) cell,
    _Turn<T> turn,
    _FieldEdit<T> edit,
  ) {
    if (!identical(edit.step.fields[cell], edit)) return;
    if (turn.isEdit) {
      // One that made it before can have stored it, or can still show.
      final isThere = identical(_unsettled[cell.$1]?[cell.$2]?.leadsTo, edit);
      if (!isThere) _drop(cell, edit);
    } else if (turn.isUndo && !edit.isPossible) {
      _drop(cell, edit);
    } else if (turn.isUndo || _isNext(edit.step, cell, redo: false)) {
      _giveBack(edit.step, cell, forward: turn.isRedo);
    }
  }

  void _giveBackEdit((String, Object) cell, _FieldEdit<T> edit) {
    if (!identical(edit.step.fields[cell], edit)) return;
    _giveBack(edit.step, cell, forward: false);
  }

  // [change] was stored after it was taken back. It is what undoing or redoing
  // the next step leads to, or a new step. Returns the value from before it.
  Object? _doAgain((String, Object) cell, _StepChange<T> change) {
    final _StepChange(:field, :value, :turn) = change;
    final edits = _history.steps.expand(_fieldsEditsIn);
    final undone = {..._undone};
    bool hasCell(_FieldsEdit<T> step) => step.fields.containsKey(cell);
    final last = edits
        .where((step) => hasCell(step) && !undone.contains(step))
        .lastOrNull;
    final next = undone.whereType<_FieldsEdit<T>>().where(hasCell).firstOrNull;
    final lastEdit = last?.fields[cell];
    final nextEdit = next?.fields[cell];
    final ofField = turn.isOf!;
    final _Unsettled(before: now, :previous) = ofField;
    ofField
      ..startAt(value, null)
      ..held = value;
    // Else somebody else has changed the field after it.
    final isLast = last != null && _sameValue(lastEdit!.after, now);
    // The server can have made what is there of it.
    if (turn.leadsTo?.isStoredAs(now) ?? false) return now;
    // An edit that led to it before is a step whatever becomes of its own save.
    if (_sameValue(now, value) || isLast && lastEdit.isStoredAs(value)) {
      if (isLast) lastEdit.store();
      return now;
    }
    if (isLast && _sameValue(lastEdit.before, value)) {
      lastEdit.previous?.store();
      _giveBack(last, cell, forward: true);
      return now;
    }
    if (next != null &&
        _sameValue(nextEdit!.before, now) &&
        _sameValue(nextEdit.after, value)) {
      nextEdit.store();
      _giveBack(next, cell, forward: false);
      return now;
    }
    for (final step in undone.whereType<_FieldsEdit<T>>()) {
      if (step.fields[cell] case final edit?) _drop(cell, edit);
    }
    final own = turn.edit!.step;
    final step = hasCell(own) ? _FieldsEdit<T>() : own;
    step.fields[cell] =
        _FieldEdit(
            field,
            now,
            step: step,
            previous: isLast ? lastEdit : previous,
          )
          ..after = value
          ..store();
    _giveBack(step, cell, forward: false);
    return now;
  }

  // The row does not take the value of [turn], so it cannot be done again.
  void _giveUp((String, Object) cell, _Turn<T> turn) {
    if (turn.edits.isEmpty) return;
    final edit = turn.edit!;
    if (!turn.isEdit) {
      final neighbour = _nextTo(edit.step, cell, forward: turn.isRedo);
      if (turn.isRedo) {
        neighbour?.startAt(edit);
      } else {
        // What it made stays there.
        neighbour?.after = edit.after;
      }
    }
    for (final edit in turn.edits) {
      edit.isFinal = turn.isUndo;
      _drop(cell, edit);
    }
  }

  void _drop((String, Object) cell, _FieldEdit<T> edit) {
    if (!identical(edit.step.fields[cell], edit)) return;
    edit
      ..isDropped = true
      ..step.fields.remove(cell);
    final unsettled = _unsettled[cell.$1]?[cell.$2];
    if (identical(unsettled?.previous, edit)) {
      unsettled!.startAt(unsettled.before, edit);
    }
    _removeIfEmpty(edit.step);
  }

  // [by] is [edit] made again, and takes its place.
  void _replace(_FieldEdit<T> edit, {required _FieldEdit<T> by}) {
    if (identical(edit, by)) return;
    by.startAt(edit);
    final cell = edit.step.fields.entries
        .where((entry) => identical(entry.value, edit))
        .firstOrNull;
    if (cell != null) _drop(cell.key, edit);
    edit.standFor(by);
  }

  // Drops the edits of [cell] that lead nowhere without the refused ones. The
  // edit before one of them has its value, and is what becomes of it.
  void _dropIdle((String, Object) cell, ({Object? value})? now) {
    for (final step in _history.steps.expand(_fieldsEditsIn)) {
      final edit = step.fields[cell];
      if (edit == null || !_sameValue(edit.before, edit.after)) continue;
      final previous = edit.previous;
      _drop(cell, edit);
      if (previous != null) edit.standFor(previous);
    }
    if (now == null) return;
    final done = _history.steps.take(_history.undoCount).expand(_editsIn);
    for (final step in done.toList().reversed) {
      if (!_concerns(step, cell)) continue;
      final edit = step is _FieldsEdit<T> ? step.fields[cell] : null;
      if (edit == null || !_sameValue(edit.before, now.value)) return;
      _drop(cell, edit);
    }
  }

  Iterable<_Edit<T>> get _undone =>
      _history.steps.skip(_history.undoCount).expand(_editsIn);

  // Whether the edit of [cell] in [step] is the first one that undoing or, with
  // [redo], redoing one step after the other comes to.
  bool _isNext(
    _FieldsEdit<T> step,
    (String, Object) cell, {
    required bool redo,
  }) =>
      (redo
              ? _undone
              : _history.steps
                    .take(_history.undoCount)
                    .expand(_editsIn)
                    .toList()
                    .reversed)
          .takeWhile((edit) => !_concerns(edit, cell) || identical(edit, step))
          .contains(step);

  // The edits of a field that are steps.
  Iterable<_FieldEdit<T>> _editsOf(String key, Object field) => _history.steps
      .expand(_fieldsEditsIn)
      .map((step) => step.fields[(key, field)])
      .nonNulls;

  // The edit of [cell] after the one in [step] or, without [forward], before
  // it. What was there before the row was added or removed is another item.
  _FieldEdit<T>? _nextTo(
    _FieldsEdit<T> step,
    (String, Object) cell, {
    required bool forward,
  }) {
    final edits = [..._history.steps.expand(_editsIn)];
    final at = edits.indexOf(step);
    if (at < 0) return null;
    final next =
        (forward ? edits.skip(at + 1) : edits.take(at).toList().reversed)
            .where((edit) => _concerns(edit, cell))
            .firstOrNull;
    return next is _FieldsEdit<T> ? next.fields[cell] : null;
  }

  static bool _concerns<T>(_Edit<T> edit, (String, Object) cell) =>
      switch (edit) {
        _FieldsEdit<T>(:final fields) => fields.containsKey(cell),
        _RowEdit<T>(:final key) => key == cell.$1,
        _CustomEdit<T>() || _Group<T>() => false,
      };

  // Removes [step], or the one it is a part of, when nothing is left in it.
  void _removeIfEmpty(_FieldsEdit<T> step) {
    if (step.fields.isNotEmpty) return;
    final whole = _history.steps
        .where((edit) => _editsIn(edit).contains(step))
        .firstOrNull;
    if (whole == null) return;
    final isEmpty = _editsIn(
      whole,
    ).every((edit) => edit is _FieldsEdit<T> && edit.fields.isEmpty);
    if (!isEmpty) return;
    final accepted = _history.undoCount - _sinceAccept;
    final at = _history.remove(whole);
    _sinceAccept = _history.undoCount - accepted + (at < accepted ? 1 : 0);
  }

  static Iterable<_Edit<T>> _editsIn<T>(_Edit<T> edit) =>
      edit is _Group<T> ? edit.edits.expand(_editsIn<T>) : [edit];

  static Iterable<_FieldsEdit<T>> _fieldsEditsIn<T>(_Edit<T> edit) =>
      _editsIn(edit).whereType();

  // Undoing (or, with [forward], redoing) the edit of [cell] in [step] failed.
  // It becomes a step of its own that can be undone (or redone) next.
  void _giveBack(
    _FieldsEdit<T> step,
    (String, Object) cell, {
    required bool forward,
  }) {
    // The steps to the accepted rows do not have it any more.
    if (_toBaseline.isNotEmpty) _editedByCallbacks.add(cell.$1);
    final change = forward ? -1 : 1;
    final isPastAccepted = _sinceAccept * change >= 0;
    var refused = step.refused;
    if (refused == null ||
        refused.fields.containsKey(cell) ||
        !_isNext(refused, cell, redo: forward)) {
      refused = step.refused = _FieldsEdit<T>();
      _history.put(refused, redo: forward);
      if (isPastAccepted) _sinceAccept += change;
    }
    refused.fields[cell] = step.fields.remove(cell)!..step = refused;
    _removeIfEmpty(step);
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
    row.emptied.forEach(_removeIfEmpty);
    _rekeyTracking(key, newKey, row, isAccepted: accepted != null);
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
    if (isAdded) {
      _added.add(newKey);
    } else if (fields != null) {
      _originals[newKey] = _withKey(fields, newKey)!;
    }
    if (isReturned) _returned.add(newKey);
    if (isEditedByCallback) _editedByCallbacks.add(newKey);
    if (unsettled == null) return;
    _unsettled[newKey] = unsettled;
    if (_misled.remove(key)) _misled.add(newKey);
    for (final MapEntry(key: field, value: ofField) in unsettled.entries) {
      ofField.key = newKey;
      for (final edit in ofField.turns.expand((turn) => turn.edits)) {
        // One that a newer one pushed out of the history can come back, or that
        // was reverted.
        final fields = edit.step.fields;
        if (fields.remove((key, field)) case final edit?) {
          fields[(newKey, field)] = edit;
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
    _edit(() => _transaction?.add(_CustomEdit<T>(undo: undo, redo: redo)));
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
      _history.remove(instead);
      if (_acceptEpoch == epoch) _sinceAccept--;
    }
    if (step == null) return null;
    _captureBranchBaseline();
    _history.record(step);
    if (_acceptEpoch == epoch) _sinceAccept++;
    return step;
  }

  void _pushRow(_RowEdit<T> edit) =>
      _applying ? _editedByCallbacks.add(edit.key) : _transaction!.add(edit);

  void _captureBranchBaseline() {
    if (_sinceAccept < 0) {
      final steps = _history.peek(-_sinceAccept, redo: true);
      _toBaseline.insertAll(0, steps);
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
    _settleTold();
    if (notify) notifyChanged();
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
      case final _FieldsEdit<T> step:
        final entries = step.fields.entries.toList();
        final changes = [
          for (final MapEntry(key: (key, _), value: edit)
              in forward ? entries : entries.reversed)
            _StepChange(
              key,
              edit.field,
              forward ? edit.after : edit.before,
              turn: _Turn.again(edit, isRedo: forward),
            ),
        ];
        final before = _write(changes);
        if (forward) {
          for (final (index, change) in changes.indexed) {
            if (before[index] case (:final value)?) {
              change.turn.edit!.startFrom(
                value,
                previous: _lastTurnOf(change.key, change.field.id)?.leadsTo,
              );
            }
          }
        }
        _expect(changes, before);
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

  /// Marks the current collection state as clean while preserving undo
  /// history.
  void accept() {
    ensureActive();
    _clearTracking();
    for (final MapEntry(:key, value: fields) in _unsettled.entries) {
      for (final unsettled in fields.values) {
        if (unsettled.turns.isEmpty) continue;
        unsettled.accepted = switch (_find(key)) {
          (:final item) => (value: unsettled.field.read(item)),
          null => (value: unsettled.turns.last.after),
        };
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
  /// since the accepted state are steps again.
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
    if (_onlyFieldsChanged) {
      _writeAcceptedFields();
    } else {
      _undoToAccepted();
    }
    if (_disposed) return;
    // What is refused of it can be undone, so the turns stay.
    _history.clear();
    _editedByCallbacks.clear();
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
      _toBaseline.followedBy(_history.steps).expand(_customSteps<T>).isEmpty;

  // The field that was edited first is written last, as undoing would.
  void _writeAcceptedFields({Set<String>? only}) {
    final done = _history.steps.take(_history.undoCount).toList();
    final since = <(String, Object), List<_FieldEdit<T>>>{};
    if (_toBaseline.isEmpty) {
      final steps = done.skip(math.max(0, done.length - _sinceAccept));
      for (final step in steps.expand(_fieldsEditsIn)) {
        for (final MapEntry(key: cell, value: edit) in step.fields.entries) {
          (since[cell] ??= []).add(edit);
        }
      }
    }
    final changes = <_StepChange<T>>[];
    final lost = _FieldsEdit<T>();
    for (final MapEntry(:key, value: fields) in _originals.entries) {
      if (!(only?.contains(key) ?? true)) continue;
      for (final FieldChange(:field, :value)
          in fields.values.toList().reversed) {
        final cell = (key, field.id);
        final edits = [...?since[cell]];
        final from = edits.isNotEmpty
            ? (value: edits.first.before)
            : switch (_find(key)) {
                (:final item) => (value: field.read(item)),
                null => null,
              };
        // The history has lost the first ones, or never had them.
        if (from != null && !_sameValue(from.value, value)) {
          final first = _FieldEdit<T>(field, value, step: lost, previous: null)
            ..after = from.value
            ..store();
          lost.fields[cell] = first;
          edits.insert(0, first);
        }
        final turn = edits.isEmpty ? null : _Turn.revert(edits);
        changes.add(_StepChange(key, field, value, turn: turn));
      }
    }
    _expect(changes, _write(changes));
  }

  void _undoToAccepted() {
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
    if (!controller.isDisposed) _restoreTracked();
  }

  // Puts back what the steps left: the history holds the last `maxEntries` of
  // them only, and none knows what a callback edited. A row that a callback
  // added or removed also makes the places that later steps know wrong.
  void _restoreTracked() {
    for (final key in _added) {
      _unsettled.remove(key);
      controller.remove(key);
    }
    if (_acceptedOrder case final order?) _restoreRows(order);
    _writeAcceptedFields();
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
    _editedByCallbacks.clear();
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
  final Map<(String, Object), _FieldEdit<T>> fields = {};

  /// The step that took over the edits whose undo or redo was refused.
  _FieldsEdit<T>? refused;

  /// The cells of the row keyed [key].
  List<(String, Object)> rowOf(String key) => [
    for (final cell in fields.keys)
      if (cell.$1 == key) cell,
  ];

  /// Adds [change] and returns the edit of its field, or `null` when that leads
  /// nowhere.
  _FieldEdit<T>? add(
    FieldChange<T> change, {
    required Object? before,
    required _FieldEdit<T>? previous,
  }) {
    final cell = (change.key, change.field.id);
    final edit = fields[cell] ??= _FieldEdit(
      change.field,
      before,
      step: this,
      previous: previous,
    );
    edit.after = change.value;
    if (!CollectionEdits._sameValue(edit.before, edit.after)) return edit;
    fields.remove(cell);
    return null;
  }
}

final class _FieldEdit<T> {
  _FieldEdit(
    this.field,
    this._before, {
    required this.step,
    required _FieldEdit<T>? previous,
  }) : _previous = previous;

  final ItemField<T> field;

  /// The step that it is a part of.
  _FieldsEdit<T> step;
  Object? _before;
  Object? after;

  // The one it was made on top of, when that could still be refused.
  _FieldEdit<T>? _previous;

  /// How many turns lead to it that can still be stored.
  int hopes = 0;
  bool isStored = false;
  bool _wasRefused = false;

  /// Whether its value was stored or can still be, or nobody has refused it.
  /// Else it was never there, and it is no step unless it can be redone.
  bool get isPossible => isStored || hopes > 0 || !_wasRefused;
  bool isDropped = false;

  /// Whether its row cannot take back what was before it. So it is no step, but
  /// its value stays.
  bool isFinal = false;

  /// Whether its value is not there any more.
  bool get isGone => isDropped && !(isFinal && isPossible);

  // What came from elsewhere under it since it was made, and the turn that it
  // lies under. A redo that was refused has not put the value over it.
  List<({_News<T> news, _Turn<T> turn})> _news = const [];

  /// What came from elsewhere under it, the oldest first: also under one that
  /// it was made on and that is no more.
  Iterable<_News<T>> get news => switch (_previous) {
    _FieldEdit<T>(isGone: true, :final news) => news.followedBy(_ownNews),
    _ => _ownNews,
  };

  Iterable<_News<T>> get _ownNews => [
    for (final (:news, :turn) in _news)
      if (!news.isOver(turn) &&
          (turn.isEdit || turn._state != _TurnState.refused))
        news,
  ];

  /// The last one that this field did not send itself. It counts instead of
  /// what it was made on.
  _News<T>? get lastNews => news.where((news) => !news.isOwn).lastOrNull;

  /// The one it is made on top of, when that can still be refused.
  _FieldEdit<T>? get previous => switch (_previous) {
    _ when lastNews != null => null,
    _FieldEdit<T>(isGone: true, :final previous) => previous,
    _FieldEdit<T>(isStored: true) => null,
    final previous => previous,
  };

  Object? get before => switch ((lastNews, _previous)) {
    (final news?, _) => news.value,
    (_, _FieldEdit<T>(isGone: true, :final before)) => before,
    (_, _FieldEdit<T>(_storedAs: (:final value))) => value,
    _ => _before,
  };

  /// Starts from where [other], the one before it, did.
  void startAt(_FieldEdit<T> other) {
    _news = const [];
    _startUnder(other);
  }

  void _startUnder(_FieldEdit<T> other) {
    _before = other._before;
    _previous = other._previous;
    if (other._news.isNotEmpty) _news = [...other._news, ..._news];
  }

  /// Those of the news it lies on that [turn] has put there, although it lies
  /// on them: it was stored as [value].
  Iterable<_News<T>> newsOf(
    _Turn<T> turn,
    Object? value, {
    bool orAny = false,
  }) => news.where((news) => news.isMadeBy(turn, value, orAny: orAny));

  /// With [turn] it is made on [news], which came from elsewhere.
  void lieOn(_News<T> news, _Turn<T> turn) {
    if (CollectionEdits._sameValue(before, news.value)) return;
    _news = [..._news, (news: news, turn: turn)];
  }

  /// It is made on [value], which [previous] or somebody else has put there.
  void startFrom(Object? value, {_FieldEdit<T>? previous}) {
    if (CollectionEdits._sameValue(before, value)) return;
    final isOfPrevious =
        previous != null && CollectionEdits._sameValue(previous.after, value);
    _before = value;
    _previous = isOfPrevious ? previous : null;
    _news = const [];
  }

  // What the server has made of its value, if that is another one.
  ({Object? value})? _storedAs;

  /// Whether the server has made [value] of its value.
  bool isStoredAs(Object? value) => switch (_storedAs) {
    (value: final stored) => CollectionEdits._sameValue(stored, value),
    null => false,
  };

  /// Its value was stored, as [value].
  void storeAs(Object? value) {
    _storedAs = CollectionEdits._sameValue(value, after)
        ? null
        : (value: value);
    // The answer to the one before it can have this value, too. Then it says
    // nothing about that one.
    if (_previous case final previous?) {
      if (previous._storedAs case (
        value: final other,
      ) when CollectionEdits._sameValue(value, other)) {
        previous._storedAs = null;
      }
    }
    store();
  }

  /// Its value was stored, so it stays on top of the one before it.
  void store() {
    isStored = true;
    if (_previous?.isGone ?? false) _startUnder(_previous!);
  }

  /// Its value was refused, for one of the turns that lead to it.
  void refuse() => _wasRefused = true;

  /// The one that has tried its value again after it was taken back. When it
  /// was stored after all the two are one.
  _FieldEdit<T>? again;

  _FieldEdit<T>? _other;

  /// The one that has its value: another one when it was dropped for that.
  _FieldEdit<T> get now => _other?.now ?? this;

  /// Leaves its value to [other], which has the same one. What becomes of this
  /// one becomes of that one, too.
  void standFor(_FieldEdit<T> other) {
    _other = other;
    other.hopes += hopes;
    if (isStored) other.store();
  }
}

/// A change that does, undoes or redoes an edit.
final class _StepChange<T> extends FieldChange<T> {
  _StepChange(super.key, super.field, super.value, {_Turn<T>? turn})
    : turn = turn ?? _Turn();

  final _Turn<T> turn;

  /// The history may no longer follow the row, so this tells it the new key.
  @override
  _StepChange<T> withKey(String key) {
    turn.isOf?.key = key;
    return _StepChange(key, field, value, turn: turn);
  }
}

/// What a change does in the history of its field.
final class _Turn<T> {
  /// Makes an edit.
  _Turn() : isEdit = true, isRedo = false;

  /// Undoes [edit] or, when it [isRedo], redoes it.
  _Turn.again(_FieldEdit<T> this.edit, {required this.isRedo})
    : isEdit = false,
      _leadsTo = isRedo ? edit : edit.previous;

  /// Undoes [edits] at once, the oldest one first.
  _Turn.revert(List<_FieldEdit<T>> edits)
    : isEdit = false,
      isRedo = false,
      edit = edits.first,
      _later = edits.sublist(1),
      _leadsTo = edits.first.previous;

  final bool isEdit;
  final bool isRedo;
  bool get isUndo => !isEdit && !isRedo;
  _FieldEdit<T>? edit;
  List<_FieldEdit<T>> _later = const [];
  _FieldEdit<T>? _leadsTo;

  /// All that it makes, undoes or redoes, the oldest one first.
  Iterable<_FieldEdit<T>> get edits =>
      _isMisled ? const [] : [?edit, ..._later];

  /// The last edit that is done after it, when that can still be refused.
  _FieldEdit<T>? get leadsTo => _leadsTo?.now;
  set leadsTo(_FieldEdit<T>? edit) => _leadsTo = edit;

  /// The value that the field has before it, and after it.
  Object? get before => isUndo ? edits.last.after : edit!.before;
  Object? get after => switch (this) {
    _ when _isMisled => leadsTo!.after,
    _ => isUndo ? edit!.before : edit!.after,
  };

  /// Whether it was stored, or can still be, as far as is known.
  bool get isDone => isOpen || _state == _TurnState.stored;

  /// What it wrote.
  Object? value;

  bool _isMisled = false;

  /// It has undone nothing: what it wrote is the value of [made]. Returns the
  /// edits that are still to be undone, the oldest one first.
  List<_FieldEdit<T>> mislead(_FieldEdit<T> made) {
    final left = _leftUndoneTo(made);
    if (isOpen) {
      leadsTo?.hopes--;
      made.hopes++;
    }
    _isMisled = true;
    _leadsTo = made;
    return left;
  }

  // The edits from the first one that this undoes to [made], which another undo
  // before this one can have undone.
  List<_FieldEdit<T>> _leftUndoneTo(_FieldEdit<T> made) {
    final own = [...edits];
    final at = own.indexWhere((edit) => identical(edit.now, made));
    if (at >= 0) return [...own.take(at), made];
    final left = [made];
    while (!CollectionEdits._sameValue(left.first.before, after)) {
      final previous = left.first._previous?.now;
      if (previous == null || left.contains(previous)) return [...own, made];
      left.insert(0, previous);
    }
    return left;
  }

  /// Whether one of the two undoes what the other one does or redoes, which was
  /// there before.
  bool isOppositeOf(_Turn<T> other) =>
      !isEdit &&
      !other.isEdit &&
      isRedo != other.isRedo &&
      _later.isEmpty &&
      other._later.isEmpty &&
      identical(edit, other.edit) &&
      edit!.isPossible;

  _TurnState _state = _TurnState.made;

  /// Whether it was refused or given up.
  bool get isOver => _state.index > _TurnState.sent.index;

  /// Whether it can still be stored, as far as is known.
  bool get isOpen => _state.isOpen;

  /// Whether its answer is still to come, as far as is known.
  bool get isWaiting => _state == _TurnState.sent;

  /// The turns that it is or was one of, and its number there.
  _Unsettled<T>? isOf;
  int _number = 0;

  // The number of the last one there was when what the server has made of it
  // came from elsewhere.
  int? _seenAt;

  /// [news] is what the server has made of it.
  void seenIn(_News<T> news) =>
      _seenAt = math.min(_seenAt ?? news.after, news.after);

  /// Whether that came before [later] was there, which so has not put it there.
  bool isSeenBefore(_Turn<T> later) =>
      _seenAt != null && _seenAt! < later._number;

  /// Whether a later one was stored.
  bool get isPassed => _number < isOf!._stored;

  /// Whether it was taken back, and no later one was stored since. Then it
  /// counts when it is stored after all.
  bool get isTakenBack => _wasTakenBack && _number > isOf!._stored;
  bool _wasTakenBack = false;

  /// It was sent.
  void begin() {
    _state = _TurnState.sent;
    leadsTo?.hopes++;
  }

  /// It is [state] now. Returns whether that is news.
  bool end(_TurnState state) {
    if (state.index <= _state.index) return false;
    if (state == _TurnState.refused) leadsTo?.refuse();
    if (_state.isOpen && !state.isOpen) leadsTo?.hopes--;
    _state = state;
    return true;
  }
}

/// What is known of a turn. Each one says more than those before it.
enum _TurnState {
  made,
  sent,

  /// It was given up or timed out, and can still be stored.
  givenUp,

  /// It was given up before it was sent.
  unsent,
  refused,
  stored;

  /// Whether it can still be stored, as far as is known.
  bool get isOpen => this == sent || this == givenUp;
}

/// The turns of a field, the oldest one first, that are not known to be stored
/// and those before one of them.
///
/// Together with the [_News] and the edits under them they are the only record
/// of what happened to the field: what was written and what came from
/// elsewhere, in that order. What an undo leads to, what the field is compared
/// with to be dirty, and where the history leads are read from it with every
/// answer, and are not kept beside it.
///
/// Each entry counts as what the server has made of it:
///
///  * a turn that was stored as another value counts as that one,
///  * one that was refused, or given up without an answer, as if it had never
///    been, so that what lies on it lies on what is under it, and
///  * a value from elsewhere that a turn was stored as is that turn.
final class _Unsettled<T> {
  _Unsettled(this.key, this.field);

  /// The key of the row.
  String key;
  final ItemField<T> field;

  /// The accepted value while there are [turns], also when the field shows it.
  ({Object? value})? accepted;
  final turns = <_Turn<T>>[];

  /// The value that the history leads to without [turns], and the last edit
  /// that is done then, when that one can still be refused.
  Object? before;
  _FieldEdit<T>? previous;

  /// The last edit that is done, when one of [turns] or [previous] made it.
  _FieldEdit<T>? get leadsTo =>
      turns.isEmpty ? previous?.now : turns.last.leadsTo;

  /// Without [turns] the history leads to [value] now, which [edit] made. When
  /// that one was dropped, it leads to what was there before it.
  void startAt(Object? value, _FieldEdit<T>? edit) {
    final isGone = edit?.isGone ?? false;
    before = isGone ? edit!.before : value;
    previous = isGone ? edit!.previous : edit;
  }

  /// Without [turns] the field holds [value], which somebody else can have put
  /// there.
  void startFrom(Object? value) {
    held = value;
    heldAs = null;
    if (!CollectionEdits._sameValue(before, value)) startAt(value, null);
  }

  // What came from elsewhere, each until those of [turns] that were there then
  // are stored.
  final _news = <_News<T>>[];

  /// Whether [lastSettling] is an undo that leads to another value now than the
  /// one it wrote, and nobody else has changed the field since.
  bool get isMisled => switch (lastSettling) {
    final last? when last.isUndo && last.isDone =>
      !CollectionEdits._sameValue(last.value, last.after) && !_isLost(last),
    _ => false,
  };

  // Whether the field has another value than the one that [last], the last of
  // the turns, wrote.
  bool _isLost(_Turn<T> last) {
    bool isOther(Object? value) =>
        !CollectionEdits._sameValue(value, last.value);
    return last.isOpen
        ? _news.any(
            (news) =>
                news.isLaid &&
                !news.isOwn &&
                news.after >= last._number &&
                isOther(news.value),
          )
        : isOther((heldAs ?? (value: held)).value);
  }

  /// Set once [lastSettling] has undone nothing: it wrote what the server had
  /// made of this edit, which was taken for somebody else's value. Unless that
  /// is sure, it can also be what the undo has put there.
  ({_FieldEdit<T> made, bool isSure})? misled;

  /// Whether it [isMisled] since [news], whose value it wrote, turned out to be
  /// what the server has made of an edit.
  bool isMisledBy(_News<T> news) =>
      isMisled && CollectionEdits._sameValue(lastSettling!.value, news.value);

  /// Whether one lies over the one that is [misled] that can still be refused.
  bool get isUnderOther => switch (lastDone) {
    final last? when last.isOpen => !last.isUndo || !isMisled,
    _ => false,
  };

  /// Whether the answer to a save can still show that it [isMisled].
  bool get canBeMisled => switch (lastDone) {
    final last? when last.isUndo && last.isDone =>
      _passedNews
          .followedBy(_news)
          .any(
            (news) =>
                news.isLaid &&
                !news.isOwn &&
                CollectionEdits._sameValue(news.value, last.value) &&
                turns
                    .followedBy(_givenUp)
                    .followedBy(_passed)
                    .any((turn) => turn.isWaiting && news.isSince(turn)),
          ),
    _ => false,
  };

  /// Whether the field shows what somebody else has put over the last one that
  /// was stored.
  bool get isUnderNews => turns.isEmpty && _laid != null;

  /// Whether one of the later ones undoes what [turn] has made.
  bool hasUndone(_Turn<T> turn) => turns
      .followedBy([?last])
      .any(
        (it) =>
            it.isUndo &&
            it.isDone &&
            it._number > turn._number &&
            it.edits.any((edit) => identical(edit.now, turn.leadsTo)),
      );

  /// The last of the turns turned out to lead to [made].
  void leadTo(_FieldEdit<T> made) {
    if (turns.isEmpty) startAt(made.after, made);
  }

  // What lay under those of [_passed].
  final _passedNews = <_News<T>>[];

  /// [value] came from elsewhere.
  void receive(Object? value) => _news.add(
    _News(value, isOf: this, from: _stored, after: _lastNumber),
  );

  /// What came last from elsewhere, if it does not lie under the [turns] yet
  /// and nothing that can still be stored has put it there.
  _News<T>? get newsOfOthers => switch (_news.lastOrNull) {
    final news?
        when !news.isLaid &&
            !turns
                .followedBy(_givenUp)
                .any((turn) => turn.isOpen && news.canBeOf(turn, turn.value)) =>
      news,
    _ => null,
  };

  /// What came from elsewhere and lies under [turn], although that one has put
  /// it there, or can have: see [_News.isMadeBy].
  Iterable<_News<T>> newsOf(
    _Turn<T> turn,
    Object? value, {
    bool orAny = false,
  }) => _passedNews
      .followedBy(_news)
      .where((news) => news.isMadeBy(turn, value, orAny: orAny));

  /// [turn] was stored as [value], so what came from elsewhere with that value
  /// is of nobody else, also when none of the [turns] can have put it there.
  void leaveOut(_Turn<T> turn, Object? value) => _news.removeWhere(
    (news) => !news.isLaid && news.canBeOf(turn, value),
  );

  /// Puts [news] under the [turns] and over the [late] ones.
  void lay(_News<T> news) {
    news
      ..isLaid = true
      ..base = (
        held: held,
        before: before,
        previous: previous,
        late: [...late],
      );
    startFrom(news.value);
    late.clear();
    _laid = news;
    followBase();
  }

  /// Takes [news] off again, and returns what came after them.
  List<_News<T>> takeOff(_News<T> news) {
    final index = _news.indexOf(news);
    if (index < 0) return const [];
    final later = _news.sublist(index + 1);
    _news.removeAt(index);
    if (news.base case final base?) {
      if (later.where((it) => it.base != null).firstOrNull case final next?) {
        next.base = base;
      } else {
        startAt(base.before, base.previous);
        held = base.held;
        late.addAll(base.late);
        _laid = _news.where((it) => it.base != null).lastOrNull;
      }
    }
    return later;
  }

  // The last of [_news] that was put under the [turns], unless one of them was
  // stored since.
  _News<T>? _laid;

  /// Makes those of [turns] that no other one can lie under changes of what
  /// somebody else has put there.
  void followBase() {
    final news = _laid;
    if (news == null) return;
    var isOnBase = true;
    for (final turn in turns.where((it) => !news.isOver(it))) {
      if (isOnBase && !turn.isUndo) turn.edit!.now.lieOn(news, turn);
      final leadsThere = turn.leadsTo?.isPossible ?? false;
      isOnBase = turn.isUndo
          ? !turn.isOpen && !leadsThere
          : isOnBase && !leadsThere;
    }
  }

  /// What the field held then, or has got from the last one that was stored
  /// since. The history does not lead there when a row could not take back what
  /// was before it.
  Object? held;

  /// What was sent for [held], when the server has made another value of it.
  ({Object? value})? heldAs;

  /// What came back for [held], while a later one can have put that there.
  ({Object? value})? doubted;

  // The last one that was stored.
  _Turn<T>? _storedLast;

  /// Once no later one can have put it there, the server has made what is
  /// [doubted] of the one that it came back for.
  void endDoubt() {
    if ((doubted, _storedLast) case (
      (:final value)?,
      final turn?,
    ) when !isOfLater(turn, value)) {
      turn.leadsTo?.storeAs(value);
      heldAs = (value: held);
      _answered.last = (turn: turn, made: value);
      held = value;
      doubted = null;
    }
  }

  // The numbers of the last one there was, of the last one that was taken back
  // and of the last one that was stored. Who saves a turn can hold it for long
  // after it was taken back, but it is not held here.
  int _lastNumber = 0;
  int _takenBack = 0;
  int _stored = 0;

  /// The last one there was.
  _Turn<T>? last;

  /// The last one that was stored, or can still be and was not taken back.
  _Turn<T>? get lastDone => _lastOf((turn) => turn.isOpen);

  /// The last one that is there when none of the edits over it is stored.
  _Turn<T>? get lastSettling => _lastOf((turn) => turn.isOpen && turn.isUndo);

  _Turn<T>? _lastOf(bool Function(_Turn<T> turn) isIt) => turns
      .where(isIt)
      .fold(
        _storedLast,
        (last, turn) =>
            last == null || last._number < turn._number ? turn : last,
      );

  // Those that a later one was stored before. What the server has made of them
  // can still be news.
  final _passed = <_Turn<T>>[];

  /// Whether no answer can say any more what lies under the last one.
  bool get isAnswered =>
      turns.isEmpty && misled == null && !_passed.any((turn) => turn.isOpen);

  /// Whether none of them counts any more, whatever becomes of it.
  bool get isDone => isAnswered && _takenBack <= _stored;

  // What was sent for those that were stored, and what the server has made of
  // that. Of those before the last one while an earlier one can be stored.
  final _answered = <({_Turn<T> turn, Object? made})>[];

  /// Whether [value], which came back for [turn], can be what the server holds
  /// since it has stored a later one. It makes the same of the same value.
  bool isOfOther(_Turn<T> turn, Object? value) {
    bool isSent(Object? other) => CollectionEdits._sameValue(turn.value, other);
    bool isValue(Object? other) => CollectionEdits._sameValue(value, other);
    if (isSent(value)) return false;
    if (_answered.any((it) => isSent(it.turn.value) && isValue(it.made))) {
      return false;
    }
    if (_answered.any(
      (it) => it.turn._number > turn._number && isValue(it.made),
    )) {
      return true;
    }
    return _isOfOpen(turn, value) && _seenAt(turn, value) == null;
  }

  /// Whether [value] was there for [turn] before a later one put it there.
  bool isSeenFirst(_Turn<T> turn, Object? value) {
    final seen = _seenAt(turn, value);
    return seen != null &&
        !_answered.any(
          (it) =>
              it.turn._number > turn._number &&
              it.turn._number <= seen &&
              CollectionEdits._sameValue(it.made, value),
        );
  }

  // The number of the last one there was when [value], which came back for
  // [turn], came from elsewhere first.
  int? _seenAt(_Turn<T> turn, Object? value) => newsOf(turn, value)
      .followedBy(turn.edit!.now.newsOf(turn, value))
      .map((news) => news.after)
      .fold(null, (first, at) => math.min(first ?? at, at));

  /// Those before [turn] that the server has given [value] for, too: what it
  /// has made of this one, as is known now. When that is what was sent, it says
  /// nothing about them.
  List<_Turn<T>> answeredWith(_Turn<T> turn, Object? value) => [
    for (final (turn: other, :made) in _answered)
      if (!CollectionEdits._sameValue(turn.value, value) &&
          other._number < turn._number &&
          !other.isSeenBefore(turn) &&
          CollectionEdits._sameValue(made, value) &&
          !CollectionEdits._sameValue(other.value, value) &&
          !CollectionEdits._sameValue(other.value, turn.value))
        other,
  ];

  /// Whether [value], which came back for [turn], can say nothing about it: a
  /// later one puts that there, or was stored before the answer came.
  bool isOfLater(_Turn<T> turn, Object? value) =>
      turn._number < _stored || _isOfOpen(turn, value);

  bool _isOfOpen(_Turn<T> turn, Object? value) => turns
      .followedBy(_givenUp)
      .any(
        (other) =>
            other.isOpen &&
            other._number > turn._number &&
            CollectionEdits._sameValue(other.value, value),
      );

  // Those that were taken back when they could still be stored.
  final _givenUp = <_Turn<T>>[];

  /// Those that were taken back and stored after all, while [turns] lie on
  /// them.
  final late = <_StepChange<T>>[];

  /// Whether one of them was refused or given up.
  bool hasLost = false;

  void add(_Turn<T> turn) {
    turn
      ..isOf = this
      .._number = ++_lastNumber;
    turns.add(turn);
    last = turn;
  }

  /// Takes back the last ones that are over, and returns them, the last one
  /// first.
  List<_Turn<T>> takeBack() {
    final last = turns.lastIndexWhere((turn) => !turn.isOver) + 1;
    final over = turns.sublist(last);
    turns.length = last;
    _givenUp
      ..removeWhere((turn) => !turn.isOpen)
      ..addAll(over.where((turn) => turn.isOpen));
    for (final turn in over) {
      turn._wasTakenBack = true;
      _takenBack = math.max(_takenBack, turn._number);
    }
    return [...over.reversed];
  }

  /// [change] was stored, as the value [stored], so nothing before it counts
  /// any more.
  void passTo(_StepChange<T> change, {required Object? stored}) {
    final _StepChange(:turn, :value) = change;
    _laid = null;
    for (final news in _news) {
      news.base = null;
    }
    final over = [..._news.where((it) => it.isLaid && it.isOver(turn))];
    _news.removeWhere((news) {
      if (news.isOver(turn)) return false;
      final isOver = news.after <= turn._number || news.canBeOf(turn, stored);
      if (isOver && news.isLaid) _passedNews.add(news);
      return isOver;
    });
    _stored = math.max(_stored, turn._number);
    if (_passed.isEmpty) _answered.clear();
    _answered.add((turn: turn, made: stored));
    turns.removeWhere((other) {
      if (other._number > turn._number) return false;
      startAt(other.after, other.leadsTo);
      if (other.isOpen) _passed.add(other);
      return true;
    });
    _givenUp.removeWhere((other) => other._number <= turn._number);
    _passed.removeWhere((other) => !other.isOpen);
    if (_passed.isEmpty) _passedNews.clear();
    held = stored;
    heldAs = CollectionEdits._sameValue(value, stored) ? null : (value: value);
    doubted = null;
    _storedLast = turn;
    late.removeWhere((other) => other.turn._number < turn._number);
    over.forEach(lay);
  }
}

/// A value that came from elsewhere into a field with unsettled turns.
final class _News<T> {
  _News(
    this.value, {
    required this.isOf,
    required this.from,
    required this.after,
  });

  final Object? value;

  /// The turns that there were then, and the numbers of the last one that is
  /// known to have been stored and of the last one.
  final _Unsettled<T> isOf;
  int from;
  final int after;

  /// Whether [turn] was stored before it came, so that it lies over that one.
  bool isOver(_Turn<T> turn) =>
      identical(turn.isOf, isOf) && turn._number <= from;

  /// It has turned out that it [isOver] this [turn].
  void comesAfter(_Turn<T> turn) => from = math.max(from, turn._number);

  /// Whether it was put under the turns, as somebody else's.
  bool isLaid = false;

  /// Whether it has turned out to be what one of the turns has put there.
  bool isOwn = false;

  /// What the turns lay on before, until one of them is stored.
  _Base<T>? base;

  /// The accepted value whose place it has taken, if it has.
  ({Object? value})? accepted;

  /// Whether [turn] can have put it there, stored as [stored].
  bool canBeOf(_Turn<T> turn, Object? stored) =>
      isSince(turn) && CollectionEdits._sameValue(value, stored);

  /// Whether it came when [turn] was there, and no later one was stored.
  bool isSince(_Turn<T> turn) =>
      identical(turn.isOf, isOf) && !isOver(turn) && turn._number <= after;

  /// Whether it was taken for somebody else's, and [turn] has put it there: it
  /// was stored as [stored] [orAny] other value.
  bool isMadeBy(_Turn<T> turn, Object? stored, {required bool orAny}) =>
      isLaid && !isOwn && (orAny ? isSince(turn) : canBeOf(turn, stored));
}

typedef _Base<T> = ({
  Object? held,
  Object? before,
  _FieldEdit<T>? previous,
  List<_StepChange<T>> late,
});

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

  /// The steps that have edits less now.
  final emptied = <_FieldsEdit<T>>[];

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
        final change = edit.fields.remove(cell)!;
        if (!isKnown) edit.fields[(newKey, cell.$2)] = change;
      }
      if (cells.isNotEmpty && isKnown) emptied.add(edit);
      for (final cell in edit.rowOf(newKey)) {
        final _FieldEdit(:field, :before, :after) = edit.fields[cell]!;
        values[field.id] = FieldChange(newKey, field, isAhead ? after : before);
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

  /// The next step to undo or, with [redo], to redo.
  E? last({required bool redo}) => (redo ? _redo : _undo).lastOrNull;

  /// All steps in the order they were made.
  List<E> get steps => [..._undo, ..._redo.toList().reversed];

  /// Up to the next [count] steps to undo or, with [redo], to redo, the next
  /// one first.
  List<E> peek(int count, {required bool redo}) => [
    ...(redo ? _redo : _undo).toList().reversed.take(count),
  ];

  /// Makes [entry] the next step to undo, or with [redo] to redo. The oldest
  /// step to undo makes room for it when there is none.
  void put(E entry, {required bool redo}) {
    if (!redo && _undo.length >= maxEntries) _undo.removeFirst();
    (redo ? _redo : _undo).addLast(entry);
  }

  /// Removes [entry] and returns where it was in [steps], or `-1`.
  int remove(E entry) {
    final at = steps.indexOf(entry);
    if (!_undo.remove(entry)) _redo.remove(entry);
    return at;
  }

  /// Adds [entry] and returns the one it leaves no room for, if there is one.
  E? record(E entry) {
    if (_disposed) throw StateError('Undo history is disposed');
    _redo.clear();
    final oldest = _undo.length >= maxEntries ? _undo.removeFirst() : null;
    _undo.addLast(entry);
    return oldest;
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
