/// The items a collection stores.
library;

import 'dart:math' as math;

import 'package:meta/meta.dart';

import '../utils/list_utils.dart';

/// The items of a collection as they are stored: in source order, by key, each
/// with a rank.
///
/// Ranks ascend in source order and break the ties of a sort, so an edit of one
/// item orders it exactly as a rebuild does. Neighbours are ranked apart: an
/// item that goes between two takes a rank between theirs, and no stored item
/// needs another one.
@internal
final class SourceItems<T> {
  SourceItems(String Function(T item) this._keyOf);

  static const int _step = 1 << 16;

  String Function(T item)? _keyOf;

  /// The items in source order. Only this class changes the list.
  final List<T> items = [];

  /// The items by key. Only this class changes the map.
  Map<String, T> get byKey => _byKey;
  Map<String, T> _byKey = {};

  Map<String, int> _ranks = {};

  // The lowest rank given.
  int _firstRank = 0;

  /// The rank of the next item that goes after all.
  int get nextRank => _nextRank;
  int _nextRank = 0;

  /// Changes whenever stored items get other ranks.
  int get rankEpoch => _rankEpoch;
  int _rankEpoch = 0;

  // Whether null is a T: a nullable T can store a null item, which a read
  // by key returns as it returns an absent key.
  final bool _holdsNulls = null is T;

  /// The key of an item.
  String Function(T item) get keyOf =>
      _keyOf ?? (throw StateError('CollectionController is disposed'));

  /// The item with [key], or null when there is none (or it is a null item, see
  /// [find]).
  T? operator [](String key) => _byKey[key];

  /// Whether an item with [key] is stored.
  bool containsKey(String key) => _byKey.containsKey(key);

  /// The item with [key], or null when there is none.
  ///
  /// Asks for a null item only after the read by [key] gave null, so where T is
  /// not nullable a miss costs one field read and a hit nothing.
  (T,)? find(String key) => switch (_byKey[key]) {
    final item? => (item,),
    null => _holdsNulls && _byKey.containsKey(key) ? (null as T,) : null,
  };

  /// The item [replacements] holds for [item]'s key, or [item] when it holds
  /// none (a null item of a nullable T is a replacement too).
  T replacedBy(Map<String, T> replacements, T item) {
    final key = keyOf(item);
    final replacement = replacements[key];
    if (replacement != null) return replacement;
    return _holdsNulls && replacements.containsKey(key) ? null as T : item;
  }

  /// The rank of the stored [item].
  int rankOf(T item) => _ranks[keyOf(item)]!;

  /// The rank of the item with [key], or null when there is none.
  int? rankOfKey(String key) => _ranks[key];

  /// The index in [items] of the stored [item], by its rank.
  int indexOf(T item) => indexOfRank(rankOf(item));

  /// The index in [items] of the item with [rank].
  int indexOfRank(int rank) {
    var low = 0;
    var high = items.length;
    while (low < high) {
      final mid = (low + high) >> 1;
      if (rankOf(items[mid]) < rank) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    return low;
  }

  /// The index in [items] of the item with [key], also of one that has another
  /// key since it changed in place; null when there is none.
  int? positionOf(String key) {
    final found = find(key);
    if (found == null) return null;
    final (item,) = found;
    // Source order is rank order: binary search by rank.
    if (_ranks.containsKey(key)) {
      final index = indexOf(item);
      if (index < items.length && identical(items[index], item)) {
        return index;
      }
    }
    for (var index = 0; index < items.length; index++) {
      if (identical(items[index], item)) return index;
    }
    return null;
  }

  /// [next] by key and ranked, as [replaceAll] takes them.
  ({Map<String, T> byKey, Map<String, int> ranks}) index(List<T> next) {
    final keyOf = this.keyOf;
    final byKey = <String, T>{};
    final ranks = <String, int>{};
    for (var index = 0; index < next.length; index++) {
      final item = next[index];
      final key = keyOf(item);
      if (byKey.containsKey(key)) {
        throw ArgumentError('Duplicate identity: $key');
      }
      byKey[key] = item;
      ranks[key] = index * _step;
    }
    return (byKey: byKey, ranks: ranks);
  }

  /// Stores [next] instead of all items, as [index]ed.
  void replaceAll(
    List<T> next,
    ({Map<String, T> byKey, Map<String, int> ranks}) indexed,
  ) {
    items
      ..clear()
      ..addAll(next);
    _byKey = indexed.byKey;
    _ranks = indexed.ranks;
    _ranked();
  }

  /// Ranks the stored items as [next] lists them, until [reorder] puts them in
  /// that order; returns what takes the ranks back instead.
  void Function() rankAs(List<T> next) {
    final before = _ranks;
    _ranks = {for (final (i, item) in next.indexed) keyOf(item): i * _step};
    return () => _ranks = before;
  }

  /// Puts the items in the order of [next], as which they are ranked
  /// ([rankAs]).
  void reorder(List<T> next) {
    items.setAll(0, next);
    _ranked();
  }

  // The items took ranks of their own, in steps from zero.
  void _ranked() {
    _rankEpoch++;
    _nextRank = items.length * _step;
    _firstRank = 0;
  }

  /// Moves the item at [from] to [to] (its index after removal) and returns the
  /// rank it takes there.
  int move(int from, int to) {
    final item = items[from];
    moveWithin(items, from, to, item);
    _rankEpoch++;
    final int rank;
    if (to == items.length - 1) {
      rank = _nextRank;
      _nextRank += _step;
    } else {
      rank = _rankBefore(to, skip: to);
    }
    return _ranks[keyOf(item)] = rank;
  }

  /// Stores [item] at [index] instead of the one there, which has its key.
  void replaceAt(int index, T item) {
    items[index] = item;
    _byKey[keyOf(item)] = item;
  }

  /// Ranks the items with [keys], which are to be stored next ([insert]).
  void rank(List<String> keys, List<int> ranks) {
    for (var i = 0; i < keys.length; i++) {
      _ranks[keys[i]] = ranks[i];
    }
  }

  /// Takes back [rank].
  void unrank(List<String> keys) => keys.forEach(_ranks.remove);

  /// Stores [added], which have [keys] and [ranks] that ascend, each before the
  /// item at its index in [places].
  void insert(
    List<int> places,
    List<String> keys,
    List<int> ranks,
    List<T> added,
  ) {
    if (added.isEmpty) return;
    for (var i = 0; i < keys.length; i++) {
      _byKey[keys[i]] = added[i];
    }
    insertEach(items, places, added);
    _firstRank = math.min(_firstRank, ranks.first);
    _nextRank = math.max(_nextRank, ranks.last + _step);
  }

  /// Takes [removed] out of [items]. Their keys and ranks are known until
  /// [forget].
  void takeOut(List<T> removed) {
    if (removed.isEmpty) return;
    compactRemove(items, [for (final item in removed) indexOf(item)]..sort());
  }

  /// Drops the keys and ranks of items that are taken out ([takeOut]).
  void forget(Iterable<String> keys) {
    for (final key in keys) {
      _byKey.remove(key);
      _ranks.remove(key);
    }
  }

  /// Drops everything, the key callback as well.
  void release() {
    items.clear();
    _byKey.clear();
    _ranks.clear();
    _keyOf = null;
  }

  // A free source rank for an item that goes at [position] of the source
  // list (before the item there), between the ranks of its neighbours. Without
  // one, the items around it are ranked anew: the fewest that can get ranks as
  // far apart as they are many, so that the next inserts there find room. The
  // cost of many inserts at one place grows with the logarithm of their number.
  //
  // With [skip], the source list holds at that index an item that is not
  // counted (one that moves there: [move]); [position] counts the others.
  int _rankBefore(int position, {int skip = -1}) {
    final length = skip < 0 ? items.length : items.length - 1;
    String keyAt(int index) =>
        keyOf(items[skip < 0 || index < skip ? index : index + 1]);
    int rankAt(int index) => _ranks[keyAt(index)]!;
    var low = position;
    var high = position;
    while (true) {
      final count = high - low + 1;
      final before = low == 0 ? null : rankAt(low - 1);
      final after = high == length ? null : rankAt(high);
      var step = _step;
      if (before != null && after != null) {
        step = (after - before) ~/ (count + 1);
        if (step < count) {
          low = math.max(low - count, 0);
          high = math.min(high + count, length);
          continue;
        }
      }
      final first = before != null
          ? before + step
          : after != null
          ? after - count * step
          : 0;
      if (count > 1) {
        _rankEpoch++;
        for (var i = low; i < high; i++) {
          final place = i < position ? i - low : i - low + 1;
          _ranks[keyAt(i)] = first + place * step;
        }
      }
      _firstRank = math.min(_firstRank, first);
      _nextRank = math.max(_nextRank, first + count * step);
      return first + (position - low) * step;
    }
  }

  /// Free ranks for items that go before the indices [places] of [items], which
  /// ascend; null when there are too few between the ones there.
  List<int>? ranksBefore(List<int> places) {
    final last = items.length;
    if (places.length == 1 && places.single < last) {
      return [_rankBefore(places.single)];
    }
    final ranks = <int>[];
    while (ranks.length < places.length) {
      final place = places[ranks.length];
      final count = places
          .skip(ranks.length)
          .takeWhile((p) => p == place)
          .length;
      var step = _step;
      final int first;
      if (place == last) {
        first = _nextRank;
      } else if (place == 0) {
        first = _firstRank - count * step;
      } else {
        final previous = rankOf(items[place - 1]);
        step = (rankOf(items[place]) - previous) ~/ (count + 1);
        if (step == 0) return null;
        first = previous + step;
      }
      for (var i = 0; i < count; i++) {
        ranks.add(first + i * step);
      }
    }
    return ranks;
  }
}
