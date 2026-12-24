/// Changes the structure of a collection in place.
library;

import 'dart:collection';
import 'dart:math' as math;

import 'package:meta/meta.dart';

import '../structure/group_build.dart';
import '../structure/node.dart';
import 'built_structure.dart';
import 'collection_change.dart';
import 'item_order.dart';
import 'item_places.dart';
import 'section_order.dart';
import 'source_items.dart';

/// What an edit changes in the structure: the items that leave a node, those
/// that stay in one, and those that join one.
@internal
final class StructureEdit<T> {
  /// The items that leave a node, by it, each with its index there.
  final leaving = LinkedHashMap<Node<T>, List<(int, T)>>.identity();

  /// The items that stay in a node with another value, by it, each as `(index,
  /// stored, new)`.
  final staying = LinkedHashMap<Node<T>, List<(int, T, T)>>.identity();

  /// The items that join a place, by the id of its node (null for the root).
  final joining = <String?, (List<String>, List<T>)>{};

  /// The nodes [joining] names that are missing.
  final OpenedSections<T> opened = LinkedHashMap.identity();

  /// The places of the items that name their groups in another order now.
  final reordered = <List<String>>[];

  /// The items of a grouped tree that get another parent. In the tree their
  /// section shows they move, also when they keep their index in the section.
  final reparented = <String>{};

  /// Whether [item] gets another parent.
  bool isReparented(T item, String Function(T item) keyOf) =>
      reparented.isNotEmpty && reparented.contains(keyOf(item));

  /// In a tree, the missing parent each item waits for now, null for none.
  final waits = <String, String?>{};

  /// How many items leave or join a node.
  int get moves =>
      leaving.values.fold(0, (sum, items) => sum + items.length) +
      joining.values.fold(0, (sum, join) => sum + join.$2.length);

  /// The id of [node] as [joining] has it.
  static String? idOf(Node<Object?> node) => node.hasParent ? node.id : null;

  /// Has [item] leave [node], where it is at [index].
  void leave(Node<T> node, int index, T item) =>
      (leaving[node] ??= []).add((index, item));

  /// Has [stored], at [index] in [node], become [item] there.
  void stay(Node<T> node, int index, T stored, T item) =>
      (staying[node] ??= []).add((index, stored, item));

  /// Has [item] join the node at [place].
  void join(List<String> place, T item) =>
      (joining[place.lastOrNull] ??= (place, [])).$2.add(item);
}

/// Finds what an edit of the items changes in the structure ([plan]) and
/// changes it ([apply]), which leaves exactly the structure a rebuild builds.
///
/// What asks the callbacks of the collection comes before [apply], in the order
/// of the members here: when one throws, nothing has changed.
@internal
final class StructurePatcher<T> {
  StructurePatcher(
    this._source,
    this._places,
    this._order,
    this._sections,
    this._structure,
  );

  final SourceItems<T> _source;
  final ItemPlaces<T> _places;
  final ItemOrder<T> _order;
  final SectionOrder<T> _sections;
  final BuiltStructure<T> _structure;

  // The items among the roots whose parent is not stored, read on the first
  // edit that adds an item and then kept by the edits until the tree is
  // built anew.
  _Waiting<T>? _waiting;

  _Waiting<T>? get _knownWaiting =>
      identical(_waiting?.root, _structure.root) ? _waiting : null;

  /// What changes when the [removed] items leave, each `(stored, new)` of
  /// [updates] takes its new value and the [added] ones join; null when only a
  /// rebuild finds it.
  StructureEdit<T>? plan(
    List<T> removed,
    List<(T, T)> updates,
    List<T> added,
  ) => _places.isTree
      ? _treeEdit(removed, updates, added)
      : _groupEdit(removed, updates, added);

  // What an edit changes in the sections of a collection that is not a tree;
  // null when only a rebuild finds it.
  StructureEdit<T>? _groupEdit(
    List<T> removed,
    List<(T, T)> updates,
    List<T> added,
  ) {
    final edit = StructureEdit<T>();
    for (final item in removed) {
      final shown = _structure.shownIn(item);
      if (shown == null) return null;
      for (final (node, index) in shown) {
        edit.leave(node, index, item);
      }
    }
    for (final (stored, item) in updates) {
      final shown = _structure.shownIn(stored);
      if (shown == null) return null;
      if (_places.isGroupedTree &&
          _places.parentOf(stored) != _places.parentOf(item)) {
        edit.reparented.add(_source.keyOf(item));
      }
      final places = {
        if (_places.passes(item))
          for (final place in _places.placesOf(item)) place.lastOrNull: place,
      };
      // Sections it opens go by the order of its groups, on every level: the
      // ones above a section it leaves can change places as well.
      if (places.length > 1 &&
          (places.length != shown.length ||
              places.keys.indexed.any(
                (place) => place.$2 != StructureEdit.idOf(shown[place.$1].$1),
              ))) {
        edit.reordered.addAll(places.values);
      }
      for (final (node, index) in shown) {
        if (places.remove(StructureEdit.idOf(node)) == null) {
          edit.leave(node, index, stored);
        } else {
          edit.stay(node, index, stored, item);
        }
      }
      for (final place in places.values) {
        edit.join(place, item);
      }
    }
    for (final item in added) {
      if (!_places.passes(item)) continue;
      for (final place in _places.placesOf(item)) {
        edit.join(place, item);
      }
    }
    return _places.declared.isNotEmpty && _movesDeclared(edit) ? null : edit;
  }

  // Whether [edit] opens a section or leaves one without items while there are
  // declared ones: those without items go after the others, in the order they
  // were declared in.
  bool _movesDeclared(StructureEdit<T> edit) =>
      edit.joining.values.any((join) {
        final node = _structure.nodeAt(join.$1);
        return node == null || node.hasParent && !holdsItems(node);
      }) ||
      edit.leaving.entries.any(
        (left) =>
            left.key.hasParent &&
            left.value.length == left.key.length &&
            !left.key.children.any(holdsItems),
      );

  // What an edit changes in the branches of the item tree; null when only a
  // rebuild finds it (or finds the parent cycle it makes).
  //
  // The children of an item that is removed become roots, and the items that
  // waited for an added one among the roots go under it. With a filter the
  // tree shows the items that pass and the ones above them, so an item can
  // show or hide the ones above it: deeper items are decided first.
  StructureEdit<T>? _treeEdit(
    List<T> removed,
    List<(T, T)> updates,
    List<T> added,
  ) {
    final edit = StructureEdit<T>();
    final gone = {for (final item in removed) _source.keyOf(item)};
    final next = <String, T>{
      for (final (_, item) in updates) _source.keyOf(item): item,
      for (final item in added) _source.keyOf(item): item,
    };
    // The key names the root node: a rebuild refuses it.
    if (next.containsKey('root')) return null;
    (T,)? find(String key) => next.containsKey(key)
        ? (next[key] as T,)
        : gone.contains(key)
        ? null
        : _source.find(key);

    // Only an item that is added ends the wait of another one.
    final waiting = added.isNotEmpty ? _readWaiting() : _knownWaiting;

    // Where the items that may move are shown now, as they are stored.
    final shown = <String, (Node<T>, int, T)?>{};
    bool look(String key, T stored) {
      final at = _structure.shownIn(stored);
      if (at == null) return false;
      shown[key] = at.isEmpty ? null : (at.single.$1, at.single.$2, stored);
      return true;
    }

    for (final item in removed) {
      if (!look(_source.keyOf(item), item)) return null;
    }
    for (final (stored, item) in updates) {
      if (!look(_source.keyOf(item), stored)) return null;
    }
    for (final item in added) {
      shown[_source.keyOf(item)] = null;
    }

    final places = <String, List<String>>{};
    final byDepth = <Set<String>>[];
    // How many more children each branch has after the edit.
    final growth = <String?, int>{};
    var broken = false;

    // Decides on the item with [key], which may move or hide.
    void place(String key) {
      if (broken || places.containsKey(key)) return;
      final item = find(key)!.$1;
      if (!shown.containsKey(key) && !look(key, item)) {
        broken = true;
        return;
      }
      final above = _places.ancestorsOf(item, find);
      if (above == null) {
        broken = true;
        return;
      }
      places[key] = above;
      if (waiting != null) {
        edit.waits[key] = above.isEmpty ? _places.parentOf(item) : null;
      }
      while (byDepth.length <= above.length) {
        byDepth.add({});
      }
      byDepth[above.length].add(key);
    }

    // A filter hides or shows the item of a branch with its children.
    void grow(String? branch, int by) {
      growth[branch] = (growth[branch] ?? 0) + by;
      if (_structure.isFiltered && branch != null && find(branch) != null) {
        place(branch);
      }
    }

    void leave((Node<T>, int, T) at) {
      edit.leave(at.$1, at.$2, at.$3);
      grow(StructureEdit.idOf(at.$1), -1);
    }

    for (final key in gone) {
      final at = shown[key];
      if (at == null) continue;
      leave(at);
      final branch = at.$1.child(key);
      for (var i = 0; branch != null && i < branch.length; i++) {
        final child = _source.keyOf(branch.at(i));
        if (gone.contains(child)) continue;
        shown[child] ??= (branch, i, branch.at(i));
        place(child);
      }
    }
    for (final parent in next.keys) {
      for (final key in waiting?.byParent[parent] ?? const <String>{}) {
        if (!gone.contains(key)) place(key);
      }
    }
    for (final key in gone) {
      edit.waits[key] = null;
    }
    next.keys.forEach(place);
    // The branch an item leaves for another one loses it, shown or not.
    for (final key in [...places.keys]) {
      final at = shown[key];
      if (at == null || StructureEdit.idOf(at.$1) == places[key]!.lastOrNull) {
        continue;
      }
      leave(at);
    }
    for (var depth = byDepth.length - 1; depth >= 0; depth--) {
      for (final key in byDepth[depth]) {
        final item = find(key)!.$1;
        final above = places[key]!;
        final at = shown[key];
        final stays =
            at != null && StructureEdit.idOf(at.$1) == above.lastOrNull;
        if (_structure.isFiltered && !_places.passes(item)) {
          final children = at?.$1.child(key)?.length ?? 0;
          if (children + (growth[key] ?? 0) == 0) {
            if (stays) leave(at);
            continue;
          }
        }
        if (!stays) {
          edit.join(above, item);
          grow(above.lastOrNull, 1);
        } else if (!identical(at.$3, item)) {
          edit.stay(at.$1, at.$2, at.$3, item);
        }
      }
    }
    return broken ? null : edit;
  }

  _Waiting<T> _readWaiting() {
    if (_knownWaiting case final waiting?) return waiting;
    final waiting = _Waiting<T>(_structure.root);
    for (var i = 0; i < _structure.root.length; i++) {
      final item = _structure.root.at(i);
      if (_places.parentOf(item) case final parent?) {
        waiting.put(_source.keyOf(item), parent);
      }
    }
    return _waiting = waiting;
  }

  /// Compares each item that moves in [edit] with one it goes next to, and
  /// sorts the ones that join a node: a sort value that cannot be compared
  /// shows now.
  void checkOrder(StructureEdit<T> edit) {
    for (final (place, items) in edit.joining.values) {
      _order.sortInPlace(items);
      final node = _structure.nodeAt(place);
      if (node == null || node.isEmpty) {
        _order.compare(items.first, items.first);
      } else {
        _order.placeOf(node, items.first);
      }
    }
    for (final MapEntry(key: node, value: changed) in edit.staying.entries) {
      for (final (index, _, item) in changed) {
        _order.fitsAt(node.at, node.length, index, item);
      }
    }
  }

  /// [SectionOrder.sortedOrders] once [edit], whose joining items are in order,
  /// is applied.
  SectionOrders<T> ordersAfter(StructureEdit<T> edit) {
    if (_places.isTree ||
        _structure.levels.every((o) => o.sortOption == null)) {
      return const {};
    }
    final joining = LinkedHashMap<Node<T>, List<T>>.identity();
    for (final (place, items) in edit.joining.values) {
      joining[_openNode(place, edit.opened)] = items;
    }
    final firsts = LinkedHashMap<Node<T>, (T,)?>.identity();
    for (final node
        in LinkedHashSet<Node<T>>.identity()
          ..addAll(edit.leaving.keys)
          ..addAll(edit.staying.keys)
          ..addAll(joining.keys)) {
      final staying = edit.staying[node] ?? const [];
      final changed = {
        for (final (index, _) in edit.leaving[node] ?? <(int, T)>[]) index,
        for (final (index, _, _) in staying) index,
      };
      var index = 0;
      while (changed.contains(index)) {
        index++;
      }
      // Of the items that neither leave nor change.
      var first = index < node.length ? (node.at(index),) : null;
      var isOther = index > 0;
      for (final item in [
        for (final (_, _, item) in staying) item,
        ...?joining[node]?.take(1),
      ]) {
        if (first == null || _order.compare(item, first.$1) < 0) {
          first = (item,);
          isOther = true;
        }
      }
      if (isOther) firsts[node] = first;
    }
    return _sections.sortedOrders(firsts, edit.opened);
  }

  /// The first ranks of the unsorted sections that may appear elsewhere in
  /// source order after [edit]: those an item leaves, and those one joins that
  /// is not among [newest], the keys of items that come after every stored one.
  Map<Node<T>, int> firstRanksAround(
    StructureEdit<T> edit,
    Set<String> newest,
  ) {
    final ranks = LinkedHashMap<Node<T>, int>.identity();
    for (final node in edit.leaving.keys) {
      _sections.readFirstRanks(node, ranks);
    }
    for (final (place, items) in edit.joining.values) {
      if (items.every((item) => newest.contains(_source.keyOf(item)))) continue;
      // The part of the place that exists.
      var node = _structure.root;
      for (final id in place) {
        node = node.child(id) ?? node;
      }
      _sections.readFirstRanks(node, ranks);
    }
    return ranks;
  }

  /// Applies [edit] to the structure and returns the changes to report, each at
  /// the index it had or has once the ones before it are applied, or null when
  /// these are more than a reader follows one by one ([maxReportedMoves]) or a
  /// section or branch came or went. [sorted] ([ordersAfter]) and [ranks]
  /// ([firstRanksAround]) are from before the edit; [isNew] tells the keys of
  /// added items.
  List<CollectionChange>? apply(
    StructureEdit<T> edit,
    SectionOrders<T> sorted,
    Map<Node<T>, int> ranks, {
    required bool Function(String key) isNew,
  }) {
    if (_knownWaiting case final waiting?) edit.waits.forEach(waiting.put);
    var rebuilt = edit.moves > maxReportedMoves;

    // The branches of the items that leave: each goes where its item goes.
    final branches = <String, Node<T>>{};
    final removals = <CollectionChange>[];
    for (final MapEntry(key: node, value: items) in edit.leaving.entries) {
      items.sort((a, b) => a.$1.compareTo(b.$1));
      final firstRank = _sections.keptFirstRank(node);
      final keepsFirst =
          firstRank != null &&
          !items.any((e) => _source.rankOf(e.$2) == firstRank.rank);
      node.removeIndicesUnique([for (final (index, _) in items) index]);
      if (keepsFirst) _sections.keepFirstRank(node, firstRank);
      if (rebuilt && !_places.isTree) continue;
      for (final (index, item) in items.reversed) {
        final key = _source.keyOf(item);
        removals.add(CollectionItemRemoved.inSection(node, index, key, item));
        if (!_places.isTree) continue;
        if (node.removeChild(key, notify: false) case final branch?) {
          branches[key] = branch;
          rebuilt = true;
        }
      }
    }

    final joined = [
      for (final (place, items) in edit.joining.values)
        (_openNode(place, edit.opened, branches), items),
    ];
    if (edit.opened.isNotEmpty) rebuilt = true;
    edit.opened.forEach((parent, nodes) {
      for (final node in nodes.values) {
        parent.addChild(node, notify: false);
      }
    });
    for (final (node, items) in joined) {
      // Rows that come to a node without any have no index to follow.
      if (node.isEmpty && items.length > 1) rebuilt = true;
      final firstRank = _sections.keptFirstRank(node);
      node.mergeUnique(items, _order.compare);
      if (firstRank != null) {
        final ranks = [for (final item in items) _source.rankOf(item)];
        _sections.keepFirstRank(
          node,
          firstRank,
          joined: ranks.reduce(math.min),
        );
      }
    }
    if (_places.isTree && _attachBranches(joined, branches)) rebuilt = true;
    for (var node in edit.leaving.keys) {
      while (_isLeftOver(node)) {
        final parent = node.parent!..removeChild(node.id, notify: false);
        node.dispose();
        node = parent;
        rebuilt = true;
      }
    }
    // In display order, so each index also counts the rows that come before it
    // in other sections.
    if (joined.length > 1 && !rebuilt) {
      joined.sort((a, b) => compareDisplayOrder(a.$1, b.$1));
    }
    final insertions = <CollectionChange>[
      if (!rebuilt)
        for (final (node, items) in joined)
          for (final item in items)
            CollectionItemInserted.inSection(
              node,
              _order.indexOf(node, item),
              item,
              isNew: isNew(_source.keyOf(item)),
            ),
    ];

    final moves = <CollectionChange>[];
    final updated = <(Node<T>, T, T)>[];
    for (final MapEntry(key: node, value: items) in edit.staying.entries) {
      final shifted =
          edit.leaving.containsKey(node) ||
          joined.any((join) => identical(join.$1, node));
      final firstRank = _sections.keptFirstRank(node);
      final followed = _order.changeIn(
        node,
        shifted
            ? [
                for (final (_, stored, item) in items)
                  (_order.indexOf(node, stored), stored, item),
              ]
            : items,
        (i, from, to) {
          final (_, stored, item) = items[i];
          if (from == to && !edit.isReparented(item, _source.keyOf)) {
            updated.add((node, stored, item));
            return;
          }
          final key = _source.keyOf(item);
          moves
            ..add(CollectionItemRemoved.inSection(node, from, key, stored))
            ..add(
              CollectionItemInserted.inSection(node, to, item, isNew: false),
            );
        },
      );
      if (!followed) rebuilt = true;
      _sections.keepFirstRank(node, firstRank);
    }

    final sections = _sections.settle(
      sorted,
      _places.isTree ? const [] : _unsettled(edit, ranks),
    );
    if (rebuilt || sections == null || moves.length > 2 * maxReportedMoves) {
      return null;
    }
    return [
      ...removals,
      ...insertions,
      ...moves,
      ...sections,
      for (final (node, stored, item) in updated)
        CollectionItemUpdated.inSection(
          node,
          _order.indexOf(node, item),
          stored,
          item,
        ),
    ];
  }

  // The sections on the levels without a group sort that may go elsewhere among
  // their siblings now that [edit] is applied: the ones it opened, those with
  // another first rank than in [ranks], and those of an item that names its
  // groups in another order.
  Set<Node<T>> _unsettled(StructureEdit<T> edit, Map<Node<T>, int> ranks) {
    final sections = LinkedHashSet<Node<T>>.identity();
    for (final nodes in edit.opened.values) {
      sections.addAll(nodes.values);
    }
    for (final place in edit.reordered) {
      sections.addAll(sectionsUpFrom(_structure.nodeAt(place)!));
    }
    sections.removeWhere(isSortedSection);
    ranks.forEach((section, rank) {
      if (section.hasParent && _sections.firstRankOf(section) != rank) {
        sections.add(section);
      }
    });
    return sections;
  }

  // The node at [place]. The ones that are missing are added to [opened], after
  // the others there: a branch of [branches] when one has the id, else a new
  // one.
  Node<T> _openNode(
    List<String> place,
    OpenedSections<T> opened, [
    Map<String, Node<T>>? branches,
  ]) {
    final levels = _structure.levels;
    var node = _structure.root;
    for (var level = 0; level < place.length; level++) {
      final id = place[level];
      node =
          node.child(id) ??
          ((opened[node] ??= {})[id] ??=
              branches?.remove(id) ??
              Node<T>(
                id: id,
                keyOf: _source.keyOf,
                extra: _places.isTree ? null : levels[level],
                expansion: _places.isTree
                    ? _structure.branchExpansion
                    : groupExpansionOf(_structure.expansion, levels[level]),
              ));
    }
    return node;
  }

  // Puts the [branches] of the items that [joined] a node next to them, opens
  // the ones a paging hint asks for and drops the others, which are empty.
  // Returns whether it opened one.
  bool _attachBranches(
    List<(Node<T>, List<T>)> joined,
    Map<String, Node<T>> branches,
  ) {
    var opened = false;
    for (final (node, items) in joined) {
      for (final item in items) {
        final key = _source.keyOf(item);
        final hinted = _structure.isHinted(key);
        if (node.child(key) != null) continue;
        final branch = branches.remove(key);
        if (branch == null && !hinted) continue;
        if (branch != null && branch.isEmpty && !hinted) {
          branch.dispose();
          continue;
        }
        node.addChild(
          branch ??
              Node<T>(
                id: key,
                keyOf: _source.keyOf,
                expansion: _structure.branchExpansion,
              ),
          notify: false,
        );
        opened = true;
      }
    }
    for (final branch in branches.values) {
      branch.dispose();
    }
    return opened;
  }

  // Whether a rebuild would not build [node]: it holds nothing and no paging
  // hint asks for it.
  bool _isLeftOver(Node<T> node) =>
      node.hasParent &&
      node.isEmpty &&
      !node.hasChildren &&
      !(_places.isTree && _structure.isHinted(node.id));
}

// The items among the roots of the tree under [root] whose parent is not
// stored.
final class _Waiting<T> {
  _Waiting(this.root);

  final Node<T> root;
  final _parents = <String, String>{};
  final byParent = <String, Set<String>>{};

  // Notes that the item with [key] waits for [parent], or no longer waits.
  void put(String key, String? parent) {
    if (_parents.remove(key) case final before?) {
      final others = byParent[before]!..remove(key);
      if (others.isEmpty) byParent.remove(before);
    }
    if (parent == null) return;
    _parents[key] = parent;
    (byParent[parent] ??= {}).add(key);
  }
}
