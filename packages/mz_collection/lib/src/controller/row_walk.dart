// Copyright (c) 2025, the MZ Collection project authors.
// Use of this source code is governed by a BSD-style license.

import '../structure/item_forest.dart';
import '../structure/node.dart';
import 'collection_controller.dart';

/// What a run of a [RowWalk] stands for.
enum RowRunKind {
  /// The header of a section, before everything in it.
  header,

  /// Items that follow each other, or one item with children.
  items,

  /// The end of the rows of an open section or branch. No row.
  end,
}

/// The order a collection shows its rows in, read run by run.
///
/// Sections come before the items next to them, and the children of an item
/// right after it. Whatever asks for that order reads it here: the items of
/// the collection, its projections, totals and searches.
///
/// Reads the structure as it goes and copies nothing. Only a section of a
/// grouped tree is read in full before its first item, as its items are stored
/// flat.
final class RowWalk<T> {
  /// Starts before the rows in [top], which is not a row itself.
  ///
  /// The rows on its first level have the given [depth]. Goes into closed
  /// sections and branches as well when [all] is true.
  RowWalk(this._collection, Node<T> top, {this.all = false, int depth = 0})
    : _root = _collection.root,
      _isTree = _collection.structureIsTree,
      _isGroupedTree = _collection.structureIsGroupedTree {
    _enter(top, depth);
  }

  /// Comes past the own items of [section] only, of its open branches.
  RowWalk.ownItems(this._collection, Node<T> section, {int depth = 0})
    : all = false,
      _root = _collection.root,
      _isTree = _collection.structureIsTree,
      _isGroupedTree = _collection.structureIsGroupedTree {
    _steps.add(_Step(.items, section, depth));
  }

  /// Whether the walk goes into closed sections and branches.
  final bool all;

  final CollectionController<T> _collection;
  final Node<T> _root;
  final bool _isTree;
  final bool _isGroupedTree;

  // What is still to come, the next one last.
  final _steps = <_Step<T>>[];

  /// The kind of the run.
  late RowRunKind kind;

  /// The section of a header or of an end, or the node that holds the items.
  late Node<T> node;

  /// The index in [node] of the first item.
  int offset = 0;

  /// The number of rows.
  int count = 0;

  /// The nesting level of the rows.
  int depth = 0;

  /// The children of the one item of an item tree, if it can have any.
  Node<T>? branch;

  /// The level of the items in the tree their section of a grouped tree shows,
  /// or -1.
  int treeLevel = -1;

  /// Whether the one item of a grouped tree is open, or null without children.
  bool? isTreeOpen;

  /// Goes to the next run. Returns false when there is none.
  bool moveNext() {
    if (!identical(_collection.root, _root)) {
      throw ConcurrentModificationError(_collection);
    }
    while (_steps.isNotEmpty) {
      final step = _steps.removeLast();
      kind = step.kind;
      node = step.node;
      depth = step.depth;
      offset = step.from;
      branch = null;
      treeLevel = -1;
      isTreeOpen = null;
      switch (kind) {
        case RowRunKind.header:
          count = 1;
          if (all || node.isExpanded) _enter(node, depth + 1);
          return true;
        case RowRunKind.end:
          count = 0;
          return true;
        case RowRunKind.items:
          if (step.version != node.version) {
            throw ConcurrentModificationError(_collection);
          }
          if (_isTree ? _treeRun(step) : _sectionRun(step)) return true;
      }
    }
    return false;
  }

  void _enter(Node<T> node, int depth) {
    _steps
      ..add(_Step(RowRunKind.end, node, depth))
      ..add(_Step(RowRunKind.items, node, depth));
    if (_isTree || !node.hasChildren) return;
    for (final child in node.children.toList(growable: false).reversed) {
      _steps.add(_Step(RowRunKind.header, child, depth));
    }
  }

  // The next items of a tree node: those before one with children, or that one.
  bool _treeRun(_Step<T> step) {
    var next = step.from;
    var child = step.branch;
    if (child == null) {
      if (!node.hasChildren) next = node.length;
      while (next < node.length &&
          (child = node.child(node.keyOf(node.at(next)))) == null) {
        next++;
      }
    }
    if (next > step.from) {
      count = next - step.from;
      if (child != null) {
        _steps.add(_Step(.items, node, depth, from: next, branch: child));
      }
      return true;
    }
    if (child == null) return false;
    count = 1;
    branch = child;
    _steps.add(_Step(.items, node, depth, from: next + 1));
    if (all || child.isExpanded) _enter(child, depth + 1);
    return true;
  }

  // The next items of a section: all of them, or in a grouped tree the next
  // ones on one level that follow each other.
  bool _sectionRun(_Step<T> step) {
    if (!_isGroupedTree) {
      count = node.length;
      return count > 0;
    }
    var forest = step.forest;
    var rows = step.rows;
    if (forest == null || rows == null) {
      forest = _collection.forestOf(node);
      rows = forest.walk();
      if (!rows.moveNext()) return false;
    }
    offset = rows.index;
    treeLevel = rows.level;
    count = 1;
    if (forest.hasChildren(offset)) {
      final isOpen = _collection.isOpenIn(node, offset, treeLevel);
      isTreeOpen = isOpen;
      if (!(all || isOpen)) rows.skipChildren();
    }
    var hasNext = rows.moveNext();
    while (hasNext &&
        isTreeOpen == null &&
        rows.index == offset + count &&
        rows.level == treeLevel &&
        !forest.hasChildren(rows.index)) {
      count++;
      hasNext = rows.moveNext();
    }
    if (hasNext) {
      _steps.add(_Step(.items, node, depth, forest: forest, rows: rows));
    }
    return true;
  }
}

final class _Step<T> {
  _Step(
    this.kind,
    this.node,
    this.depth, {
    this.from = 0,
    this.branch,
    this.forest,
    this.rows,
  }) : version = node.version;

  final RowRunKind kind;
  final Node<T> node;
  final int depth;

  // The next item, but for a grouped tree, where [rows] is at it.
  final int from;

  // The children of the item at [from], when they are known.
  final Node<T>? branch;

  // The tree a section of a grouped tree shows, and a walk over it.
  final ItemForest? forest;
  final ItemForestWalk? rows;
  final int version;
}

/// The items of a [RowWalk], read as they are asked for.
///
/// The collection must not change while they are read, as with a [List].
final class WalkedItems<T> extends Iterable<T> {
  /// The items in [node] of [collection] and in everything below it, those of
  /// closed sections and branches as well when [all] is true.
  const WalkedItems(this.collection, this.node, {required this.all});

  /// The collection the items are of.
  final CollectionController<T> collection;

  /// The node to read.
  final Node<T> node;

  /// Whether the items of closed sections and branches count.
  final bool all;

  @override
  Iterator<T> get iterator =>
      _WalkedItemIterator(RowWalk(collection, node, all: all));

  @override
  int get length {
    if (all) return node.flattenedLength;
    var length = 0;
    final walk = RowWalk(collection, node);
    while (walk.moveNext()) {
      if (walk.kind == .items) length += walk.count;
    }
    return length;
  }
}

final class _WalkedItemIterator<T> implements Iterator<T> {
  _WalkedItemIterator(this._walk);

  final RowWalk<T> _walk;
  late Node<T> _node;
  int _next = 0;
  int _end = 0;
  int _version = 0;
  late T _current;

  @override
  T get current => _current;

  @override
  bool moveNext() {
    while (_next == _end) {
      if (!_walk.moveNext()) return false;
      if (_walk.kind != .items) continue;
      _node = _walk.node;
      _version = _node.version;
      _next = _walk.offset;
      _end = _next + _walk.count;
    }
    if (_node.version != _version) throw ConcurrentModificationError(_node);
    _current = _node.at(_next++);
    return true;
  }
}
