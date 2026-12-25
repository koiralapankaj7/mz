/// What a collection tells its listeners.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:meta/meta.dart';

import 'collection_change.dart';

/// The changes a collection reports: it numbers them, holds them back during a
/// batch and tells them as one, and keeps those that no listener was told of
/// for the readers that follow by number.
@internal
final class ChangeReports {
  ChangeReports({
    required void Function() tell,
    required bool Function() isSilent,
    required List<CollectionChange> Function(
      List<List<CollectionChange>> lists,
    )
    merge,
  }) : _tell = tell,
       _isSilent = isSilent,
       _merge = merge;

  // Calls the listeners.
  final void Function() _tell;

  // Whether a change moves the numbers only: the state is configured.
  final bool Function() _isSilent;

  // The changes to report for those of a batch.
  final List<CollectionChange> Function(List<List<CollectionChange>> lists)
  _merge;

  /// The changes being told.
  List<CollectionChange> get current => _current;
  List<CollectionChange> _current = const [];

  /// The number of the last change.
  int get serial => _serial;
  int _serial = 0;

  // The [serial] of the change being told, or -1.
  int _telling = -1;

  // The changes that were not told since the last one that was, oldest first:
  // entry `i` made serial `_logBase + i + 1`.
  final List<List<CollectionChange>> _log = [];

  // The [serial] before the first entry of [_log].
  int _logBase = 0;

  // Most changes kept for readers that have not read them: a reader further
  // behind reads everything again.
  static const _maxLog = 16;

  // How many batches are open, one in the other.
  int _depth = 0;

  // The changes held back, in order.
  List<List<CollectionChange>>? _held;

  // Whether anything was to be told since the outermost batch began.
  bool _isDue = false;

  final _afterwards = <void Function()>[];

  /// Reports [changes], now or when the batch in progress ends.
  void report(List<CollectionChange> changes) {
    if (isHeld) {
      if (changes.isNotEmpty) (_held ??= []).add(changes);
      _isDue = true;
      return;
    }
    _serial++;
    final unmodifiable = changes.isEmpty
        ? const <CollectionChange>[]
        : List<CollectionChange>.unmodifiable(changes);
    if (_isSilent()) {
      // Recorded for the readers, told to no one.
      _record(unmodifiable);
      _tell();
      return;
    }
    final telling = _telling;
    final previous = _current;
    _telling = _serial;
    _current = unmodifiable;
    try {
      _tell();
    } finally {
      _current = previous;
      _telling = telling;
      // Every listener heard the recorded changes before this one with it
      // ([since]).
      if (telling < 0) {
        _log.clear();
        _logBase = _serial;
        callWaiting();
      }
    }
  }

  void _record(List<CollectionChange> changes) {
    if (_log.isEmpty) _logBase = _serial - 1;
    _log.add(changes);
    if (_log.length > _maxLog) {
      _log.removeAt(0);
      _logBase++;
    }
  }

  /// The changes since [serial], merged, or null when they are not known any
  /// more.
  List<CollectionChange>? since(int serial) {
    if (serial == _serial) return const [];
    if (serial > _serial || serial < _logBase) return null;
    final log = _log;
    final logEnd = _logBase + log.length;
    final lists = <List<CollectionChange>>[
      if (serial < logEnd) ...log.sublist(serial - _logBase),
    ];
    final after = _serial - (serial > logEnd ? serial : logEnd);
    if (after == 1 && _telling == _serial) {
      lists.add(_current);
    } else if (after != 0) {
      return null;
    }
    if (lists.length == 1) return lists.first;
    final changed = [
      for (final list in lists)
        if (list.isNotEmpty) list,
    ];
    if (changed.isEmpty) return const [];
    if (changed.length == 1) {
      return List<CollectionChange>.unmodifiable(changed.first);
    }
    return List<CollectionChange>.unmodifiable(_merge(changed));
  }

  /// Forgets the changes that were not told.
  void dropLog() => _log.clear();

  /// Whether a batch is in progress.
  bool get isHeld => _depth > 0;

  /// Whether changes are held back.
  bool get hasHeld => _held != null;

  /// Holds back what is reported, until as many calls of [release].
  void hold() => _depth++;

  /// Ends one [hold] and returns whether it was the last one: [flush] or [drop]
  /// comes next, then [callWaiting].
  bool release() => --_depth == 0;

  /// Whether the listeners are not to be called now; they are called when the
  /// batch ends then.
  bool holdNotification() {
    if (!isHeld) return false;
    return _isDue = true;
  }

  /// Reports what was held back as one change.
  void flush() {
    final lists = _held;
    if (!_isDue) return;
    drop();
    report(lists == null ? const [] : _merge(lists));
  }

  /// Drops what was held back.
  void drop() {
    _held = null;
    _isDue = false;
  }

  // Whether every listener has been told of all changes.
  bool get _isSettled => !isHeld && _telling < 0;

  /// Calls [callback] once every listener has been told of all changes.
  void afterwards(void Function() callback) =>
      _isSettled ? callback() : _afterwards.add(callback);

  /// Calls who waits ([afterwards]), unless there still is something to tell.
  void callWaiting() {
    if (!_isSettled) return;
    final callbacks = [..._afterwards];
    _afterwards.clear();
    for (final callback in callbacks) {
      try {
        callback();
      } on Object catch (error, stackTrace) {
        Zone.current.handleUncaughtError(error, stackTrace);
      }
    }
  }
}

/// The changes that one notification reports for the change [lists] of a batch
/// in a collection of [itemCount] items.
@internal
List<CollectionChange> mergeChanges(
  List<List<CollectionChange>> lists, {
  required bool isTree,
  required int itemCount,
}) {
  if (lists.length == 1) return lists.single;
  var paging = false;
  var moves = 0;
  var rebuild = false;
  for (final list in lists) {
    for (final change in list) {
      switch (change) {
        case CollectionItemUpdated():
          break;
        case CollectionPagingChanged():
          paging = true;
        case CollectionItemInserted() ||
                CollectionItemRemoved() ||
                CollectionSectionMoved()
            when !isTree:
          moves++;
        default:
          // A rebuild, an expansion (readers check it against the
          // final structure), or a tree edit (whose readers find
          // updated items in the final structure): re-read.
          rebuild = true;
      }
    }
  }
  if (rebuild || moves > maxMergedMoves(itemCount)) {
    return _mergedRebuilt(lists);
  }
  if (moves > 0) {
    // Each edit's indexes count the structure the edits before it left,
    // as the changes of one edit count the ones before them: a reader
    // that applies them in order ends at the final structure. Sections
    // came and went in none of them (that reports a rebuild).
    return [
      for (final list in lists)
        for (final change in list)
          if (change is! CollectionPagingChanged) change,
      if (paging) const CollectionPagingChanged(),
    ];
  }
  // Updates move nothing, so their indexes hold in the final structure.
  // A position updated twice reports one update, from the first version
  // to the last.
  // Positions are told apart by section (ids can repeat).
  final at = <(Object, int), int>{};
  final merged = <CollectionChange>[];
  for (final list in lists) {
    for (final change in list) {
      if (change is! CollectionItemUpdated) continue;
      final slot = (change.section ?? change.nodeId, change.index);
      final first = at[slot];
      if (first == null) {
        at[slot] = merged.length;
        merged.add(change);
        continue;
      }
      final earlier = merged[first] as CollectionItemUpdated;
      if (earlier.replacement case (
        final from,
        final mid,
      ) when identical(from, mid)) {
        // Keep an in-place mutation event separate from a later replacement
        // so downstream tallies see `identical(from, mid)` and invalidate.
        merged.add(change);
        continue;
      }
      merged[first] = switch ((earlier, change)) {
        (
          CollectionItemUpdated(
            :final section?,
            replacement: (final from, _),
          ),
          CollectionItemUpdated(replacement: (_, final to)),
        ) =>
          CollectionItemUpdated.inSection(section, earlier.index, from, to),
        // The controller reports every update with its section.
        _ => earlier,
      };
    }
  }
  return [...merged, if (paging) const CollectionPagingChanged()];
}

/// Most items the notification of a batch moves (inserts, removes or moves
/// sections) one by one in a collection of [itemCount]; a batch that moves more
/// reports a rebuild, which a reader handles in one pass.
@internal
int maxMergedMoves(int itemCount) => math.min(256, itemCount ~/ 4);

// The rebuilds that stand for a batch's change [lists]: one per cause
// of the changes they merge, in the order the causes came. An item the
// batch added counts as added, one removed as removed, one updated (in
// place, or moved by its sort, group or tree parent) as updated, a
// group or branch expanded or collapsed as expansion. O(changes).
List<CollectionChange> _mergedRebuilt(
  List<List<CollectionChange>> lists,
) {
  final causes = <CollectionRebuildCause>{};
  for (final list in lists) {
    for (var i = 0; i < list.length; i++) {
      final cause = switch (list[i]) {
        CollectionRebuilt(:final cause) => cause,
        CollectionItemInserted(:final isNew) =>
          isNew ? CollectionRebuildCause.added : CollectionRebuildCause.updated,
        // The first half of a move: the insertion after it tells.
        CollectionItemRemoved() when _movesOn(list, i) => null,
        CollectionItemRemoved() => CollectionRebuildCause.removed,
        CollectionItemUpdated() => CollectionRebuildCause.updated,
        CollectionExpansionChanged() => CollectionRebuildCause.expansion,
        // Follows the item change that made it, unless a source move that
        // left every item at its index in its section did ([move]).
        CollectionSectionMoved()
            when list.every((c) => c is CollectionSectionMoved) =>
          CollectionRebuildCause.moved,
        CollectionSectionMoved() || CollectionPagingChanged() => null,
      };
      if (cause != null) causes.add(cause);
    }
  }
  if (causes.isEmpty) causes.add(CollectionRebuildCause.updated);
  final reread = [for (final list in lists) ...rereadOf(list)];
  return [
    for (final cause in causes) CollectionRebuilt.of(cause, reread: reread),
  ];
}

/// The items that [changes] tell to read again, whatever was kept of them.
@internal
Iterable<Object?> rereadOf(List<CollectionChange> changes) => changes.expand(
  (change) => switch (change) {
    CollectionRebuilt(:final reread) => reread,
    CollectionItemUpdated(replacement: (_, final item)) ||
    CollectionItemInserted(entry: (final item,)) => [item],
    _ => const [],
  },
);

// Whether the change after [list]'s change at [i] (a removal) is the
// insertion that ends its move.
bool _movesOn(List<CollectionChange> list, int i) =>
    i + 1 < list.length &&
    switch (list[i + 1]) {
      CollectionItemInserted(:final isNew) => !isNew,
      _ => false,
    };
