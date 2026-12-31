/// The order of the items of a collection.
library;

import 'package:meta/meta.dart';

import '../query/sort_manager.dart';
import '../structure/node.dart';
import '../utils/list_utils.dart';
import 'source_items.dart';

/// What the items are sorted by here: the local sorts with their directions
/// and, of a custom one, its value.
typedef LocalSorts<T> = List<(SortOption<T, dynamic>, SortOrder, Object?)>;

/// The order of the items of a collection: by its local sorts, and those that
/// tie as they are stored.
///
/// The items of each section are in this order, and so is the list of all
/// items that it keeps ([sorted]).
@internal
final class ItemOrder<T> {
  ItemOrder(this._source, {this.sort});

  final SourceItems<T> _source;

  /// The sorts of the collection, if it has any.
  SortManager<T>? sort;

  /// Every stored item in order, kept while the sorts and the items are
  /// unchanged, so that a change of the filters or groups never sorts again.
  /// Null when nothing sorts them, or when they have to be sorted again.
  List<T>? get sorted => _sorted;
  List<T>? _sorted;

  // What [_sorted] and the sections were sorted by.
  LocalSorts<T>? _sortedBy;

  /// The local sorts as they are now.
  LocalSorts<T> get localSorts => [
    for (final option in sort?.activeSorts ?? <SortOption<T, dynamic>>[])
      if (option.isLocal)
        (
          option,
          option.sortOrder,
          option is CustomSortOption<T> ? option.current : null,
        ),
  ];

  /// Keeps [items], every stored item in order as the sorts are now; null for
  /// nothing.
  void keep(List<T>? items) {
    _sorted = items;
    _sortedBy = items == null ? null : localSorts;
  }

  /// Notes that the sections are sorted anew, as the sorts are now.
  void sectionsSorted() {
    final sorts = localSorts;
    _sortedBy = sorts.isEmpty ? null : sorts;
  }

  /// Forgets the order of the items, as the sorts are others now, and returns
  /// it.
  ({List<T>? sorted, LocalSorts<T>? by}) forget() {
    final before = (sorted: _sorted, by: _sortedBy);
    _sorted = null;
    _sortedBy = null;
    return before;
  }

  /// Takes back [forget].
  void restore(({List<T>? sorted, LocalSorts<T>? by}) before) {
    _sorted = before.sorted;
    _sortedBy = before.by;
  }

  /// Whether the sorts are the ones of [before].
  bool isAs(LocalSorts<T>? before) =>
      before != null && _pairs(before, (now, then) => now == then);

  /// Whether the sorts are the ones of [before], all turned round, and that
  /// turns round the order.
  bool isReverseOf(LocalSorts<T>? before) =>
      before != null &&
      before.isNotEmpty &&
      sort!.canReverseOrder &&
      _pairs(
        before,
        (now, then) => !now.isNone && !then.isNone && now != then,
      );

  // Whether the same options sort as [before], with directions that [test]
  // accepts.
  bool _pairs(
    LocalSorts<T> before,
    bool Function(SortOrder now, SortOrder then) test,
  ) {
    final sorts = localSorts;
    if (sorts.length != before.length) return false;
    for (var i = 0; i < sorts.length; i++) {
      final (option, order, value) = sorts[i];
      final (optionBefore, orderBefore, valueBefore) = before[i];
      if (!identical(option, optionBefore) ||
          !identical(value, valueBefore) ||
          !test(order, orderBefore)) {
        return false;
      }
    }
    return true;
  }

  /// Orders items within a section: local sort, then source order.
  int compare(T a, T b) {
    final result = sort?.compareLocal(a, b) ?? 0;
    if (result != 0) return result;
    return _source.rankOf(a).compareTo(_source.rankOf(b));
  }

  /// The order of any [items], which are in source order.
  List<T> sortAll(List<T> items) => sort?.sort(items) ?? items;

  /// Sorts [items] (stored items) in place in [compare] order,
  /// reading each sort value once per item instead of once per comparison.
  /// Returns [items].
  List<T> sortInPlace(List<T> items) {
    if (items.length < 2) return items;
    final sorted = [for (final i in _positionsOf(items)) items[i]];
    return items..setAll(0, sorted);
  }

  // The positions of [items] (stored items) in [compare] order.
  List<int> _positionsOf(List<T> items) {
    // Source order first: the sort keeps the order of equal items.
    final ranks = [for (final item in items) _source.rankOf(item)];
    final byRank = List<int>.generate(items.length, (i) => i)
      ..sort((a, b) => ranks[a].compareTo(ranks[b]));
    final sort = this.sort;
    if (sort == null) return byRank;
    final positions = sort.sortedPositions([for (final i in byRank) items[i]]);
    return [for (final p in positions) byRank[p]];
  }

  /// Insertion index of [item] among [node]'s items (after equal items).
  int placeOf(Node<T> node, T item) => _placeIn(node.at, node.length, item);

  // Where [item] goes among [length] items ordered by [compare]
  // (read through [at]): after the items it ties with.
  int _placeIn(T Function(int index) at, int length, T item) {
    var low = 0;
    var high = length;
    while (low < high) {
      final mid = (low + high) >> 1;
      if (compare(at(mid), item) <= 0) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    return low;
  }

  /// The index [item] takes when it replaces the item at [from] among
  /// [length] items ordered by [compare] (read through [at]) and
  /// moves to its sorted place: its place among the others, so an item
  /// changed in place (the one at [from]), or one whose rank changed, moves
  /// too.
  int movedIndex(T Function(int index) at, int length, int from, T item) =>
      _placeIn((i) => at(i < from ? i : i + 1), length - 1, item);

  /// Whether [item] can take index [index] among [length] items ordered by
  /// [compare] (read through [at]) without breaking the order.
  bool fitsAt(T Function(int index) at, int length, int index, T item) =>
      (index == 0 || compare(at(index - 1), item) < 0) &&
      (index == length - 1 || compare(item, at(index + 1)) < 0);

  /// [item]'s index among [node]'s items (by reference), or -1: a binary
  /// search when [node] is ordered by [compare] and [item] still
  /// sorts where it was, otherwise a scan.
  int indexOf(Node<T> node, T item) {
    final index = _indexIn(node.at, node.length, item);
    return index >= 0 ? index : indexByScan(node, item);
  }

  // Index of [item] among [length] items ordered by [compare]
  // (read through [at]), or -1.
  int _indexIn(T Function(int index) at, int length, T item) {
    var low = 0;
    var high = length;
    while (low < high) {
      final mid = (low + high) >> 1;
      if (compare(at(mid), item) < 0) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    return low < length && identical(at(low), item) ? low : -1;
  }

  /// The index of [item] with [key] in [node], or -1 when it is not where the
  /// order has it.
  int indexOfKeyed(Node<T> node, T item, String key) {
    final rank = _source.rankOfKey(key);
    if (rank == null) return -1;
    final sort = this.sort;
    var low = 0;
    var high = node.length;
    while (low < high) {
      final mid = (low + high) >> 1;
      final other = node.at(mid);
      var result = sort?.compareLocal(other, item) ?? 0;
      if (result == 0) {
        // A key that changed since the item was stored: not found so.
        final otherRank = _source.rankOfKey(_source.keyOf(other));
        if (otherRank == null) return -1;
        result = otherRank.compareTo(rank);
      }
      if (result < 0) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    return low < node.length && identical(node.at(low), item) ? low : -1;
  }

  /// Gives the [changed] items of [node], `(index, stored, new)`, their new
  /// values and places, and tells [moved] where the entry `i` was and is at
  /// that time. Returns false when it merged more than [maxMerged] in
  /// instead: it does not tell of these.
  bool changeIn(
    Node<T> node,
    List<(int, T, T)> changed,
    void Function(int i, int from, int to) moved, {
    required int maxMerged,
  }) {
    if (changed.length > 1 && _fitInPlace(node, changed)) {
      for (var i = 0; i < changed.length; i++) {
        final (index, _, item) = changed[i];
        node.replaceAtUnique(index, item);
        moved(i, index, index);
      }
      return true;
    }
    if (_moveEach(node.at, node.length, changed, (i, from, to) {
      final item = changed[i].$3;
      if (from == to) {
        node.replaceAtUnique(from, item);
      } else {
        node.moveUnique(from, to, item);
      }
      moved(i, from, to);
    })) {
      return true;
    }
    final movers = <int>[];
    for (var i = 0; i < changed.length; i++) {
      final (index, _, item) = changed[i];
      if (fitsAt(node.at, node.length, index, item)) {
        node.replaceAtUnique(index, item);
        moved(i, index, index);
      } else {
        movers.add(i);
      }
    }
    movers.sort((a, b) => changed[a].$1 - changed[b].$1);
    final from = [for (final i in movers) changed[i].$1];
    node
      ..removeIndicesUnique(from)
      ..mergeUnique(
        sortInPlace([for (final i in movers) changed[i].$3]),
        compare,
      );
    if (movers.length > maxMerged) return false;
    _tellMoves(
      from,
      [for (final i in movers) indexOf(node, changed[i].$3)],
      (move, from, to) => moved(movers[move], from, to),
    );
    return true;
  }

  // Tells [moved] of the items that went [from] these indexes, which ascend,
  // [to] these ones in one step, as if they had gone there one by one.
  void _tellMoves(
    List<int> from,
    List<int> to,
    void Function(int move, int from, int to) moved,
  ) {
    for (var i = 0; i < from.length; i++) {
      // The ones after it are still where they were, all of them behind it.
      var place = to[i];
      for (var j = i + 1; j < to.length; j++) {
        if (to[j] < to[i]) place--;
      }
      if (place != from[i]) {
        for (var j = i + 1; j < from.length && from[j] <= place; j++) {
          from[j]--;
          place++;
        }
      }
      moved(i, from[i], place);
    }
  }

  // Whether every one of [changed] still sorts at its index in [node] with the
  // others applied.
  bool _fitInPlace(Node<T> node, List<(int, T, T)> changed) {
    final replaced = <int, T>{
      for (final (index, _, item) in changed) index: item,
    };
    T at(int i) => replaced.containsKey(i) ? replaced[i] as T : node.at(i);
    return changed.every((e) => fitsAt(at, node.length, e.$1, e.$3));
  }

  // Gives each `(index, stored, new)` of [changed] its place among the [length]
  // items read through [at] (ordered by [compare]), one [move] at a
  // time (of the entry `i`), so the cost is the items moved past rather than
  // the whole list. Returns false, changing nothing, when several moves would
  // shift more items than [length] in all (one merge is cheaper).
  bool _moveEach(
    T Function(int index) at,
    int length,
    List<(int, T, T)> changed,
    void Function(int i, int from, int to) move,
  ) {
    if (changed.length > 1) {
      var shifts = 0;
      for (final (index, _, item) in changed) {
        shifts += (movedIndex(at, length, index, item) - index).abs();
        if (shifts > length) return false;
      }
    }
    for (var i = 0; i < changed.length; i++) {
      final (index, stored, item) = changed[i];
      var from = index;
      if (i > 0) {
        // The items moved so far sit at their sorted places among the stored
        // ones, so the order still finds each stored item.
        from = _indexIn(at, length, stored);
        if (from < 0) {
          from = 0;
          while (!identical(at(from), stored)) {
            from++;
          }
        }
      }
      move(
        i,
        from,
        fitsAt(at, length, from, item)
            ? from
            : movedIndex(at, length, from, item),
      );
    }
    return true;
  }

  /// The index of [item] in [sorted], or -1.
  int indexInSorted(T item) => switch (_sorted) {
    final sorted? => _indexIn((i) => sorted[i], sorted.length, item),
    null => -1,
  };

  /// Moves [item], which was at [from] in [sorted] ([indexInSorted]) and has
  /// another rank now.
  void moveInSorted(int from, T item) {
    final sorted = _sorted;
    if (sorted == null) return;
    if (from < 0) return dropSorted();
    final to = movedIndex((i) => sorted[i], sorted.length, from, item);
    moveWithin(sorted, from, to, item);
  }

  /// Puts the items that [hasMoved] and have other ranks now in their places in
  /// [sorted].
  void moveAllInSorted(bool Function(T item) hasMoved) {
    final sorted = _sorted;
    if (sorted == null) return;
    final again = <T>[];
    sorted.removeWhere((item) {
      if (!hasMoved(item)) return false;
      again.add(item);
      return true;
    });
    mergeOrdered(sorted, sortInPlace(again), compare);
  }

  /// Drops [sorted], which no longer has the stored items. The sections still
  /// are in order.
  void dropSorted() => _sorted = null;

  /// Keeps [sorted] in step with an edit, or drops it.
  void editSorted(List<T> removed, List<(T, T)> updates, List<T> added) {
    final sorted = _sorted;
    if (sorted == null) return;
    T at(int index) => sorted[index];
    int placeAt(T item) => _indexIn(at, sorted.length, item);
    final changed = [
      for (final (stored, item) in updates) (placeAt(stored), stored, item),
    ];
    if (changed.any((e) => e.$1 < 0)) {
      _sorted = null;
      return;
    }
    if (!_moveEach(
      at,
      sorted.length,
      changed,
      (i, from, to) => moveWithin(sorted, from, to, changed[i].$3),
    )) {
      compactRemove(
        sorted,
        [for (final (index, _, _) in changed) index]..sort(),
      );
      mergeOrdered(
        sorted,
        sortInPlace([for (final (_, item) in updates) item]),
        compare,
      );
    }
    final gone = [for (final item in removed) placeAt(item)]..sort();
    if (gone.isNotEmpty && gone.first < 0) {
      _sorted = null;
      return;
    }
    compactRemove(sorted, gone);
    mergeOrdered(sorted, sortInPlace([...added]), compare);
  }
}

/// The index of [item] among [node]'s items (by reference), or -1.
int indexByScan<T>(Node<T> node, T item) {
  for (var i = 0; i < node.length; i++) {
    if (identical(node.at(i), item)) {
      debugCountScans(i + 1);
      return i;
    }
  }
  debugCountScans(node.length);
  return -1;
}
