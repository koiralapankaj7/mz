import 'dart:math';

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

import '_fuzz/fuzz_seeds.dart';

// An undo puts back what each field held when the step was made, a redo what it
// held when the step was undone. An edit that was refused counts as if it had
// never been made. An undo or a redo that was refused can be done again, unless
// another change of the field followed it. The model says that, and random
// programs compare it with CollectionEdits.

typedef _Row = ({String id, int a, int b});

enum _Kind { edit, undo, redo, revert }

enum _Fate { sent, givenUp, unsent, refused, stored }

/// What a cell showed: the value that an edit put there, or one of somebody
/// else.
class _Shown {
  _Shown(this.value, [this.by]);

  final int value;
  final _Write? by;

  _Shown get now => (by?.isOut ?? false) ? by!.over.now : this;
}

/// A change that is saved.
class _Write {
  _Write(this.change, this.number, this.kind);

  final FieldChange<_Row> change;
  final int number;
  final _Kind kind;
  _Fate fate = _Fate.sent;

  /// Whether the cell went back to what it had shown without it.
  bool isBack = false;

  late final _Shown shows;

  /// The edits that it makes, undoes or redoes.
  late final List<_Write> edits;

  // Of an edit: its place among the steps, what the cell showed when it was
  // made, and when it was undone, and what put its value there again.
  num step = 0;
  late final int madeIn;
  late _Shown over;
  late _Shown before;
  late _Shown after;
  final again = <_Write>[];

  /// Whether it was done when a revert found nothing to put back in its cell.
  bool isAccepted = false;

  /// Earlier edits to restore if an open edit/redo write showing accepted
  /// during a revert fails.
  List<_Write>? reverts;
  int revertGroup = 0;
  int restoredGroup = 0;
  final carrying = <_Write>[];
  final carriers = <_Write>[];

  /// Of an edit that takes the place of those that the history has not any
  /// more: the value that they led to.
  _Shown? standsFor;
  bool storedByCarry = false;
  bool refusedByCarry = false;

  bool get isStored =>
      storedByCarry || [this, ...again].any((it) => it.fate == _Fate.stored);

  /// Whether [value] is of this one or falls back to it. Nothing under a value
  /// that was stored shows through.
  bool _isIn(_Shown value) {
    for (var v = value; v.by != null; v = v.by!.over) {
      if (identical(v.by, this)) return true;
      if (v.by!.isStored) return false;
    }
    return false;
  }

  void setBefore(_Shown value) {
    final next = value.now;
    before = next;
    if (!isStored && !_isIn(next)) over = next;
  }

  /// The accepted value of its cell when it was made.
  late final _Shown accepted;

  _Write get origin => shows.by ?? this;

  bool get isOpen => fate.index < _Fate.unsent.index && !isBack;

  bool get hasOpen => [this, ...again, ...carriers].any((it) => it.isOpen);

  /// Whether the value was refused, and no save of it can be stored.
  bool get isOut {
    if (standsFor case final value?) {
      final now = value.now;
      return !identical(now, value) && now.value == over.now.value;
    }
    if (storedByCarry) return false;
    final all = [this, ...again];
    if (all.any((it) => it.isOpen || it.fate == _Fate.stored)) return false;
    if (carriers.any((it) => it.isOpen)) return false;
    return isBack ||
        refusedByCarry ||
        all.any((it) => it.fate == _Fate.refused);
  }
}

class _Cell {
  final writes = <_Write>[];
  final forgotten = <_Write>[];
  Iterable<_Write> get all => forgotten.followedBy(writes);

  _Shown _stored = _Shown(0);
  int _storedNumber = -1;

  /// The edits that are done and those that are undone, the next one last.
  final done = <_Write>[];
  final undone = <_Write>[];

  /// The changes since the cell was as accepted, which was [accepted].
  final _since = <_Write>{};
  final _revertedWrites = <_Write>[];
  _Shown accepted = _Shown(0);

  // One that was stored after it was taken back.
  _Write? _late;

  /// Whether the row is not in the list.
  bool isAway = false;

  _Shown get shown {
    final last = all
        .where((it) => it.fate == _Fate.sent && it.number > _storedNumber)
        .lastOrNull;
    return switch (last) {
      null => _stored,
      _ when forgotten.contains(last) => _Shown(last.shows.value),
      _ => last.shows,
    };
  }

  /// Whether the cell shows the value that was refused last as somebody else
  /// put it there. A row can go on showing a refused value, so nobody can tell.
  bool get isUnclear =>
      (writes.lastOrNull?.isBack ?? false) &&
      (shown.value >= 100 || forgotten.isNotEmpty) &&
      shown.by == null &&
      shown.value == writes.last.shows.value;

  bool get _isSettled =>
      !writes.any((it) => it.isOpen && it.number > _storedNumber);

  bool get isDirty => _since.isNotEmpty && shown.value != accepted.now.value;

  void add(_Write write) {
    if (_since.isEmpty) accepted = shown;
    write.accepted = accepted;
    _since.add(write);
    writes.add(write);
  }

  void setByOthers(int value) => _stored = _Shown(value);

  /// Forgets the edits of a row that is not there. What becomes of them still
  /// changes the row, as if somebody else had made them.
  void forget() {
    forgotten.addAll(writes);
    writes.clear();
    _stored = _Shown(_stored.value);
    done.clear();
    undone.clear();
    _since.clear();
    _revertedWrites.clear();
    _late = null;
  }

  /// Whether an edit that is done leads back to the value of [write].
  bool _isUnderDone(_Write write) {
    final origin = write.shows.by;
    return origin != null &&
        done.any((edit) => !edit.isOut && origin._isIn(edit.before));
  }

  void store(_Write write, int value) {
    final wasBack = write.isBack || write.fate == _Fate.refused;
    // One that was stored since lies over it, unless a live done step rests on
    // it.
    if (wasBack && write.number < _storedNumber && !_isUnderDone(write)) {
      return;
    }
    write
      ..fate = _Fate.stored
      ..isBack = false;
    if (write.reverts case final reverted?
        when !(wasBack && write.number > _storedNumber)) {
      _revertedWrites.remove(write);
      done.removeWhere(reverted.contains);
      undone.removeWhere(reverted.contains);
      write.reverts = null;
    }
    for (final prev in _revertedWrites.toList()) {
      final origin = prev.origin;
      if (origin.isStored ||
          (prev.number < write.number && !origin.hasOpen && !origin.isOut)) {
        _revertedWrites.remove(prev);
        if (prev.reverts case final reverted?) {
          done.removeWhere(reverted.contains);
          undone.removeWhere(reverted.contains);
          prev.reverts = null;
        }
      }
    }
    if (!wasBack) {
      for (final target in write.carrying) {
        target.storedByCarry = true;
      }
    }
    if (write.number > _storedNumber) {
      _storedNumber = write.number;
      _stored = value == write.shows.value ? write.shows : _Shown(value);
      if (forgotten.contains(write)) {
        _stored = _Shown(value);
        return;
      }
      // One that counts after all can be the first change of the cell.
      accepted = write.accepted;
      // Nothing is left of what was made here once a save has put the accepted
      // value back.
      if (write.shows.value == accepted.now.value) {
        _since.removeWhere((it) => it.number <= write.number);
      } else {
        _since.add(write);
      }
      _late = wasBack ? write : null;
    }
    _settle();
  }

  void fail(_Write write, _Fate fate) {
    write.fate = fate;
    if (fate == _Fate.refused) {
      for (final target in write.carrying) {
        target.refusedByCarry = true;
      }
    }
    if (forgotten.contains(write)) return;
    final back = <_Write>[];
    for (final write in writes.reversed) {
      if (write.fate case _Fate.sent || _Fate.stored) break;
      if (write.isBack) continue;
      write.isBack = true;
      // An undo and the redo after it leave the edit where it was.
      final other = back.lastOrNull;
      final kinds = {write.kind, other?.kind};
      if (kinds.containsAll([_Kind.undo, _Kind.redo]) &&
          write.edits.single == other!.edits.single) {
        back.removeLast();
      } else {
        back.add(write);
      }
    }
    for (final write in back) {
      if (write.reverts case final reverted?) {
        _moveEdits(reverted, isDone: true, revertGroup: write.revertGroup);
      }
      if (write.kind == _Kind.edit) continue;
      // Those that were made on a redo lie on it on the other side, too.
      if (write.kind == _Kind.redo && done.contains(write.edits.single)) {
        while (done.last != write.edits.single) {
          _put(done.last, isDone: false);
        }
      }
      _moveEdits(
        write.edits,
        isDone: write.kind != _Kind.redo,
        revertGroup: write.kind == _Kind.revert ? write.revertGroup : 0,
      );
    }
    for (final prev in _revertedWrites.toList()) {
      final origin = prev.origin;
      if (origin.isOut) {
        _revertedWrites.remove(prev);
        if (!back.contains(prev) && prev.reverts != null) {
          _moveEdits(
            prev.reverts!,
            isDone: true,
            revertGroup: prev.revertGroup,
          );
        }
      } else if (!origin.hasOpen && prev.number <= _storedNumber) {
        _revertedWrites.remove(prev);
        if (prev.reverts case final reverted?) {
          done.removeWhere(reverted.contains);
          undone.removeWhere(reverted.contains);
          prev.reverts = null;
        }
      }
    }
    _settle();
  }

  void _settle() {
    if (!_isSettled) return;
    if (_late case final write?) _follow(write);
    _late = null;
    if (!isDirty || !_since.any((it) => it.fate == _Fate.stored)) {
      _since.clear();
    }
  }

  // Puts [edits] next to the ones that are done or undone.
  void _moveEdits(
    List<_Write> edits, {
    required bool isDone,
    int revertGroup = 0,
  }) {
    for (final edit in edits) {
      if (!(isDone ? done : undone).contains(edit)) {
        _put(edit, isDone: isDone, revertGroup: revertGroup);
      }
    }
  }

  void _put(_Write edit, {required bool isDone, int revertGroup = 0}) {
    if (isDone) edit.isAccepted = false;
    (isDone ? undone : done).remove(edit);
    edit
      ..restoredGroup = isDone ? revertGroup : 0
      ..step = _placeOf(edit, isDone, revertGroup: revertGroup);
    final target = isDone ? done : undone;
    if (isDone && revertGroup != 0) {
      final index = target.indexWhere((it) => it.step > edit.step);
      index < 0 ? target.add(edit) : target.insert(index, edit);
    } else {
      target.add(edit);
    }
  }

  // [write] was stored after it was taken back: what was made before the place
  // that it leads to is done, and what was made after that is undone.
  void _follow(_Write write) {
    if (write.kind == _Kind.revert || write.reverts != null) {
      final reverted = write.reverts ?? write.edits;
      final after = done.reversed
          .takeWhile((it) => !reverted.contains(it))
          .toList();
      if (after.isNotEmpty) after.last.setBefore(write.shows);
      final toDrop = {...write.edits, ...?write.reverts};
      _revertedWrites.remove(write);
      write.reverts = null;
      done.removeWhere(toDrop.contains);
      return undone.removeWhere(toDrop.contains);
    }
    final edit = write.edits.single;
    final isUndone = write.kind == _Kind.undo;
    while (done.contains(edit) && (isUndone || done.last != edit)) {
      _put(done.last, isDone: false);
    }
    while (undone.contains(edit) && (!isUndone || undone.last != edit)) {
      _put(undone.last, isDone: true);
    }
    if (!isUndone && !done.contains(edit)) _put(edit, isDone: true);
  }

  late final num Function(_Write edit, bool isDone, {int revertGroup}) _placeOf;

  /// The edits that lead back to the accepted value: the ones that are done,
  /// and before them one that nobody made here, if it takes that. That one is
  /// [madeIn] a step of its own.
  List<_Write> allSinceAccepted({required int madeIn}) {
    final since = [...done.where((it) => !it.isAccepted)];
    final from = (since.firstOrNull?.before ?? shown).now;
    if (from.value == accepted.now.value) return since;
    final other = _Write(writes.last.change, -1, _Kind.edit)
      ..fate = _Fate.stored
      ..madeIn = madeIn
      ..over = accepted.now
      ..before = accepted.now
      ..after = from
      ..standsFor = from;
    return [other, ...since];
  }

  /// The edits that undoing or redoing one after the other comes to, with what
  /// that leads to. Those that change nothing are passed.
  Iterable<(_Write, _Shown)> next(_Kind kind) sync* {
    if (isAway) return;
    var now = shown.now.value;
    for (final edit in (kind == _Kind.undo ? done : undone).reversed) {
      final to = (kind == _Kind.undo ? edit.before : edit.after).now;
      if (edit.isOut || to.value == now) continue;
      yield (edit, to);
      now = to.value;
    }
  }
}

/// Rows that are saved. A cell shows its newest value that is on its way, else
/// the one that was stored last.
class _Saves {
  _Saves(this.random, {required this.hasPages}) {
    rows.addAll([for (var i = 0; i < 2; i++) (id: '$i', a: 0, b: 0)]);
    edits = CollectionEdits(rows, maxEntries: 1000, write: _save);
    for (final cell in cells.values) {
      cell._placeOf = _placeOf;
    }
  }

  static final List<ItemField<_Row>> _fields = [
    ItemField<_Row>(
      id: 'a',
      read: (row) => row.a,
      write: (row, value) => (id: row.id, a: value! as int, b: row.b),
    ),
    ItemField<_Row>(
      id: 'b',
      read: (row) => row.b,
      write: (row, value) => (id: row.id, a: row.a, b: value! as int),
    ),
  ];

  final Random random;

  /// Whether rows leave the list and come back.
  final bool hasPages;
  final rows = CollectionController<_Row>(keyOf: (row) => row.id);
  late final CollectionEdits<_Row> edits;
  final Map<(String, ItemField<_Row>), _Cell> cells = {
    for (final key in ['0', '1'])
      for (final field in _fields) (key, field): _Cell(),
  };
  final log = <String>[];
  _Kind _kind = _Kind.edit;
  int _count = 0;
  int _revertCount = 0;
  int _activeRevertGroup = 0;
  int _ofOthers = 100;

  T oneOf<T>(Iterable<T> all) => all.elementAt(random.nextInt(all.length));

  Iterable<_Write> where(bool Function(_Write write) test) =>
      cells.values.expand((cell) => cell.all).where(test);

  // The place of a step between those that are done and those that are undone.
  num _between() {
    final done = cells.values.expand((cell) => cell.done);
    final undone = cells.values.expand((cell) => cell.undone);
    final last = done.fold<num>(-1000, (last, it) => max(last, it.step));
    final next = undone.fold<num>(last + 2, (next, it) => min(next, it.step));
    return (last + next) / 2;
  }

  // The place of [edit], which is the next one to undo or to redo. Those that
  // were made in one step stay one.
  num _placeOf(_Write edit, bool isDone, {int revertGroup = 0}) {
    if (isDone && revertGroup != 0) {
      return _placeOfReverted(edit, revertGroup);
    }
    final cells = this.cells.values;
    final all = cells.map((it) => (isDone ? it.done : it.undone).lastOrNull);
    final steps = all.nonNulls.map((it) => it.step);
    final last = steps.isEmpty ? null : steps.reduce(isDone ? max : min);
    final there = all.nonNulls.where((it) => it.step == last);
    final isWhole =
        there.isNotEmpty &&
        there.every(
          (it) =>
              it.madeIn == edit.madeIn &&
              (it.change.key, it.change.field) !=
                  (edit.change.key, edit.change.field),
        );
    return isWhole ? last! : _between();
  }

  num _placeOfReverted(_Write edit, int revertGroup) {
    final cellKey = (edit.change.key, edit.change.field);
    final cell = cells[cellKey]!;
    final doneAll = [
      for (final c in cells.values) ...c.done,
    ]..sort((a, b) => a.step.compareTo(b.step));
    num? ceiling;
    for (final other in cell.done) {
      if (other.madeIn > edit.madeIn &&
          (ceiling == null || other.step < ceiling)) {
        ceiling = other.step;
      }
    }
    final below = [
      for (final other in doneAll)
        if (ceiling == null || other.step < ceiling) other,
    ];
    // Locate the contiguous suffix of [below] belonging to [revertGroup].
    var start = below.length;
    while (start > 0 && below[start - 1].restoredGroup == revertGroup) {
      start--;
    }
    final group = below.sublist(start);
    // Rejoin sibling cells of the same multi-cell step within [revertGroup].
    final byStep = <num, List<_Write>>{};
    for (final other in group) {
      (byStep[other.step] ??= []).add(other);
    }
    for (final MapEntry(:key, value: atStep) in byStep.entries) {
      if (atStep.every(
        (it) =>
            it.madeIn == edit.madeIn &&
            (it.change.key, it.change.field) != cellKey,
      )) {
        return key;
      }
    }
    var hi = ceiling;
    for (final other in group) {
      if (other.madeIn > edit.madeIn && (hi == null || other.step < hi)) {
        hi = other.step;
      }
    }
    if (hi == null) {
      final undone = cells.values.expand((it) => it.undone);
      final last = doneAll.fold<num>(-1000, (a, it) => max(a, it.step));
      final next = undone.fold<num>(last + 2, (a, it) => min(a, it.step));
      return (last + next) / 2;
    }
    final beforeHi = [
      for (final other in doneAll)
        if (other.step < hi) other.step,
    ];
    final lo = beforeHi.isEmpty ? -1000 : beforeHi.reduce(max);
    return (lo + hi) / 2;
  }

  void _save(List<FieldChange<_Row>> changes) {
    final (step, madeIn) = (_between(), _count);
    final before = {for (final cell in cells.values) cell: cell.shown};
    // A move passes those that are refused when it begins.
    final out = {
      for (final cell in cells.values)
        ...cell.done.followedBy(cell.undone).where((it) => it.isOut),
    };
    final made = <_Write>[];
    for (final change in changes) {
      final cell = cells[(change.key, change.field)]!;
      final write = _Write(change, _count++, _kind);
      final shown = cell.shown;
      if (_kind == _Kind.edit) {
        write
          ..shows = _Shown(change.value! as int, write)
          ..edits = [write]
          ..step = step
          ..madeIn = madeIn
          ..over = shown
          ..before = shown
          ..after = write.shows;
      } else if (_kind == _Kind.revert) {
        write
          ..shows = cell.accepted.now
          ..edits = cell.allSinceAccepted(madeIn: madeIn)
          ..revertGroup = _activeRevertGroup;
      } else {
        final (edit, to) = cell.next(_kind).first;
        write
          ..shows = to
          ..edits = [edit];
      }
      expect(change.value, write.shows.value, reason: '$change: $log');
      if (write.shows.by case final origin?) {
        origin.again.add(write);
        if (!origin.isBack && !origin.isStored) {
          for (final target in origin.carrying) {
            if (!identical(target, origin) &&
                !write.carrying.contains(target)) {
              write.carrying.add(target);
              target.carriers.add(write);
            }
          }
        }
      }
      made.add(write);
      cell.add(write);
    }
    _moveSteps(
      made.expand((write) => write.edits).map((edit) => edit.step),
      shown: before,
      out: out,
    );
    if (_kind == _Kind.edit) {
      for (final write in made) {
        cells[(write.change.key, write.change.field)]!.done.add(write);
      }
    }
    _show();
  }

  // Undoes or redoes all up to [steps] in every cell. The edits of a row that
  // is not there stay on their side, as the next ones.
  void _moveSteps(
    Iterable<num> steps, {
    Map<_Cell, _Shown>? shown,
    Set<_Write> out = const {},
  }) {
    final passed = <_Write>[];
    for (final cell in cells.values) {
      final _Cell(:done, :undone, :isAway) = cell;
      final from = _kind == _Kind.redo ? undone : done;
      final to = isAway ? passed : (_kind == _Kind.redo ? done : undone);
      bool isReached(_Write edit) => switch (_kind) {
        _Kind.undo => edit.step >= steps.reduce(min),
        _Kind.redo => edit.step <= steps.reduce(max),
        _Kind.revert => false,
        _Kind.edit => false,
      };
      while (from.isNotEmpty && isReached(from.last)) {
        final edit = from.removeLast();
        if (!isAway && !out.contains(edit) && shown != null) {
          final value = shown[cell]!.now;
          final target = (_kind == _Kind.undo ? edit.before : edit.after).now;
          _kind == _Kind.undo ? edit.after = value : edit.setBefore(value);
          if (value.value == target.value &&
              target.by != null &&
              !identical(value.by, target.by) &&
              !target.by!.isStored) {
            final targetOrigin = target.by!;
            final vOrigin = value.by;
            if (vOrigin == null || vOrigin.isStored) {
              for (final other in [targetOrigin, ...targetOrigin.carrying]) {
                other.storedByCarry = true;
              }
            } else {
              final targets = [targetOrigin, ...targetOrigin.carrying];
              for (final it in cell.writes) {
                if (it.isOpen &&
                    it.number > cell._storedNumber &&
                    identical(it.shows.by, vOrigin)) {
                  for (final other in targets) {
                    if (!identical(other, vOrigin) &&
                        !it.carrying.contains(other)) {
                      it.carrying.add(other);
                      other.carriers.add(it);
                    }
                  }
                }
              }
            }
          }
        }
        to.add(edit);
      }
      if (_kind == _Kind.revert) {
        final attached = <_Write>{};
        if (!isAway && cell.shown.value == cell.accepted.now.value) {
          final active = cell.writes
              .where((it) => it.isOpen && it.number > cell._storedNumber)
              .lastOrNull;
          if (active != null &&
              (active.kind == _Kind.edit || active.kind == _Kind.redo) &&
              active.reverts == null) {
            final since = [...done.where((it) => !it.isAccepted)];
            final earlier = [
              for (final e in since)
                if (!active.edits.contains(e)) e,
            ];
            final from =
                (earlier.firstOrNull?.before ??
                        (active.kind == _Kind.edit
                            ? active.over
                            : active.edits.first.before))
                    .now;
            if (from.value != cell.accepted.now.value) {
              final other = _Write(active.change, -1, _Kind.edit)
                ..fate = _Fate.stored
                ..madeIn = -1
                ..over = cell.accepted.now
                ..before = cell.accepted.now
                ..after = from
                ..standsFor = from;
              earlier.insert(0, other);
            }
            if (earlier.isNotEmpty) {
              active
                ..reverts = earlier
                ..revertGroup = _activeRevertGroup;
              cell._revertedWrites.add(active);
              attached.addAll(earlier);
            }
          }
        }
        for (final edit in done) {
          edit.isAccepted =
              !steps.contains(edit.step) && !attached.contains(edit);
        }
        done.clear();
      }
      if (_kind == _Kind.revert || _kind == _Kind.edit) undone.clear();
    }
    if (_kind == _Kind.revert) {
      cells.values.where((it) => it.isAway).forEach((it) => it.forget());
    }
    final isRedo = _kind == _Kind.redo;
    passed.sort((a, b) => a.step.compareTo(b.step) * (isRedo ? -1 : 1));
    for (final edit in passed) {
      _cellOf(edit)._put(edit, isDone: !isRedo);
    }
  }

  void _show() {
    for (final MapEntry(key: (key, field), value: cell) in cells.entries) {
      rows.update(key, (row) => field.write(row, cell.shown.value));
    }
  }

  _Cell _cellOf(_Write write) => cells[(write.change.key, write.change.field)]!;

  void store(_Write write) {
    final cell = _cellOf(write);
    final value = switch (random.nextInt(4)) {
      0 => _ofOthers++,
      // Nobody sees that in a row that is not there.
      1 when cell._stored.value >= 100 && !hasPages => cell._stored.value,
      _ => write.shows.value,
    };
    log.add('${write.change} stored as $value');
    cell.store(write, value);
    _show();
    edits.settle([write.change], isStored: true);
  }

  void refuse(_Write write) {
    log.add('${write.change} refused');
    _cellOf(write).fail(write, _Fate.refused);
    edits.forget([write.change], restore: _show);
  }

  /// Gives up an older change of a cell for a newer one.
  void giveUp(_Write write, {required bool isSent}) {
    log.add('${write.change} given up, sent: $isSent');
    _cellOf(write).fail(write, isSent ? _Fate.givenUp : _Fate.unsent);
    edits.settle([write.change], isStored: false, isOpen: isSent);
  }

  void setByOthers() {
    final (key, field) = oneOf(cells.keys);
    log.add('others $key${field.id}=$_ofOthers');
    cells[(key, field)]!.setByOthers(_ofOthers++);
    _show();
  }

  /// A row leaves the list, or comes back to it as the server has it.
  void leaveOrReturn() {
    final key = '${random.nextInt(2)}';
    final ofRow = {
      for (final field in _fields) field: cells[(key, field)]!,
    };
    final isAway = !ofRow.values.first.isAway;
    log.add('$key ${isAway ? 'leaves' : 'returns'}');
    for (final cell in ofRow.values) {
      cell.isAway = isAway;
    }
    isAway ? rows.remove(key) : rows.add((id: key, a: 0, b: 0));
    _show();
  }

  void edit() {
    _kind = _Kind.edit;
    final changes = [
      for (var n = random.nextInt(3); n >= 0; n--)
        FieldChange('${random.nextInt(2)}', oneOf(_fields), random.nextInt(4)),
    ];
    log.add('$changes');
    edits.setFields(changes);
  }

  Future<void> move(_Kind kind) async {
    _kind = kind;
    if (kind == _Kind.revert) _activeRevertGroup = ++_revertCount;
    log.add(kind.name);
    try {
      await switch (kind) {
        _Kind.undo => edits.undo(),
        _Kind.redo => edits.redo(),
        _ => edits.revert(),
      };
      // Without a change there was nothing to save.
      if (kind == _Kind.revert) _moveSteps(const []);
    } finally {
      if (kind == _Kind.revert) _activeRevertGroup = 0;
    }
  }

  /// Whether nobody can tell how a cell of the two goes on.
  bool get isUnclear => cells.values.any((cell) => cell.isUnclear);

  void check() {
    if (isUnclear) return;
    bool can(_Kind kind) =>
        cells.values.any((cell) => cell.next(kind).isNotEmpty);
    expect(
      (edits.canUndo, edits.canRedo),
      (can(_Kind.undo), can(_Kind.redo)),
      reason: '$log',
    );
    for (final MapEntry(key: (key, field), value: cell) in cells.entries) {
      expect(
        edits.isDirtyAt(key, field.id),
        cell.isDirty,
        reason: '$key${field.id}: $log',
      );
    }
  }

  /// What the user, the server and somebody else do, in any order.
  Future<void> work() async {
    final hasOthers = random.nextBool();
    final isOneByOne = random.nextBool();
    for (var i = 0; i < 25 && !isUnclear; i++) {
      final open = where((it) => it.fate == _Fate.sent);
      final late = where(
        (it) => it.fate == _Fate.givenUp || it.fate == _Fate.refused,
      );
      switch (random.nextInt(hasPages ? 14 : 12)) {
        case 0 || 1 || 2:
          edit();
        case 3 || 4 when edits.canUndo:
          await move(_Kind.undo);
        case 5 when edits.canRedo:
          await move(_Kind.redo);
        case 6 when random.nextInt(4) == 0:
          await move(_Kind.revert);
        case 7 when hasOthers:
          setByOthers();
        case 8 || 9 when open.isNotEmpty:
          store(oneOf(open));
        case 10 when open.isNotEmpty:
          refuse(oneOf(open));
        case 11 when late.isNotEmpty:
          final write = oneOf(late);
          random.nextBool() ? store(write) : refuse(write);
        case 12 || 13:
          leaveOrReturn();
        case _:
      }
      if (isOneByOne) {
        for (final cell in cells.values) {
          final open = cell.all.where((it) => it.fate == _Fate.sent);
          for (final write in [...open.take(max(0, open.length - 1))]) {
            giveUp(write, isSent: random.nextBool());
          }
        }
      }
      check();
    }
  }

  /// Undoes all there is, redoes it and undoes it again.
  Future<void> moveThrough() async {
    for (final kind in [_Kind.undo, _Kind.redo, _Kind.undo]) {
      while (!isUnclear &&
          (kind == _Kind.undo ? edits.canUndo : edits.canRedo)) {
        await move(kind);
        for (final write in [...where((it) => it.isOpen)]) {
          random.nextInt(4) > 0 ? store(write) : refuse(write);
        }
        check();
      }
    }
  }

  void dispose() {
    edits.dispose();
    rows.dispose();
  }
}

void main() {
  test('undo puts back what was there, whatever comes of the saves', () async {
    for (final seed in fuzzSeeds(3000)) {
      final random = Random(seed);
      final saves = _Saves(random, hasPages: random.nextInt(3) == 0);
      saves.log.add('seed $seed');
      await saves.work();
      await saves.moveThrough();
      saves.dispose();
    }
  });
}
