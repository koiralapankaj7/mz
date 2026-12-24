import 'dart:typed_data';

import 'package:meta/meta.dart';

/// The trees that the items of one list form, each item by its index there.
///
/// Siblings keep the order of the list. Of items whose parents form a cycle,
/// and those below them, the first in the list becomes a root until every item
/// is below one.
@internal
final class ItemForest {
  /// Reads the trees of [count] items: [parentOf] gives the index of the
  /// parent of an item, or -1 for a root. O([count]).
  ItemForest(int count, int Function(int index) parentOf)
    : _parents = Int32List(count),
      _firstChildren = Int32List(count)..fillRange(0, count, -1),
      _nextSiblings = Int32List(count)..fillRange(0, count, -1) {
    for (var i = count - 1; i >= 0; i--) {
      final parent = parentOf(i);
      _parents[i] = parent == i ? -1 : parent;
      if (_parents[i] < 0) continue;
      _nextSiblings[i] = _firstChildren[parent];
      _firstChildren[parent] = i;
    }
    _cutCycles();
    for (var i = count - 1; i >= 0; i--) {
      if (_parents[i] >= 0) continue;
      _nextSiblings[i] = _firstRoot;
      _firstRoot = i;
    }
  }

  final Int32List _parents;
  final Int32List _firstChildren;
  final Int32List _nextSiblings;
  int _firstRoot = -1;

  /// The parent of the item at [index], or -1 for a root.
  int parentOf(int index) => _parents[index];

  /// Whether the item at [index] has children.
  bool hasChildren(int index) => _firstChildren[index] >= 0;

  /// A walk over all items, before the first.
  ItemForestWalk walk() => ItemForestWalk._(this, _firstRoot);

  /// A walk over the items below the one at [index], before the first.
  ItemForestWalk walkBelow(int index) =>
      ItemForestWalk._(this, _firstChildren[index], top: index);

  void _cutCycles() {
    const underRoot = 1;
    const underCycle = 2;
    final marks = Uint8List(_parents.length);
    for (var i = 0; i < marks.length; i++) {
      var above = i;
      while (above >= 0 && marks[above] == 0) {
        marks[above] = underCycle;
        above = _parents[above];
      }
      if (above >= 0 && marks[above] == underCycle) continue;
      for (var j = i; j != above; j = _parents[j]) {
        marks[j] = underRoot;
      }
    }
    for (var i = 0; i < marks.length; i++) {
      if (marks[i] == underRoot) continue;
      // The first child its parent still has: those before it were cut too.
      _firstChildren[_parents[i]] = _nextSiblings[i];
      _nextSiblings[i] = _parents[i] = -1;
      marks[i] = underRoot;
      final below = walkBelow(i);
      while (below.moveNext()) {
        marks[below.index] = underRoot;
      }
    }
  }
}

/// A walk over items of an [ItemForest], each before its children.
@internal
final class ItemForestWalk {
  ItemForestWalk._(this._forest, this._next, {int top = -1}) : _top = top;

  final ItemForest _forest;
  final int _top;
  int _next;
  int _nextLevel = 0;

  /// The item the walk is at.
  int index = -1;

  /// The number of items around it in this walk.
  int level = 0;

  /// Goes to the next item. Returns false when there is none.
  bool moveNext() {
    if (_next < 0) return false;
    index = _next;
    level = _nextLevel;
    final child = _forest._firstChildren[index];
    if (child < 0) {
      skipChildren();
    } else {
      _next = child;
      _nextLevel = level + 1;
    }
    return true;
  }

  /// Leaves out what is below the item the walk is at.
  void skipChildren() {
    var from = index;
    _nextLevel = level;
    while (_forest._nextSiblings[from] < 0) {
      from = _forest._parents[from];
      if (from == _top || from < 0) {
        _next = -1;
        return;
      }
      _nextLevel--;
    }
    _next = _forest._nextSiblings[from];
  }
}
