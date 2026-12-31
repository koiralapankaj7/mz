/// Where the items of a collection belong in its structure.
library;

import 'dart:math' as math;

import 'package:meta/meta.dart';

import '../query/filter_manager.dart';
import '../query/group_manager.dart';
import '../structure/group_build.dart' show SectionDeclaration;
import '../structure/group_id.dart';
import 'source_items.dart';

/// What decides which items of a collection show and where: its filters, its
/// groups with the sections declared for them, and the parents of its items.
///
/// An item has places: the ids of the nodes from the top level down to the
/// section (or tree branch) that holds it. There is one in a flat or grouped
/// collection and in a tree, one per group with a multi-value option, and none
/// while a filter hides the item.
@internal
final class ItemPlaces<T> {
  ItemPlaces(
    this._source, {
    required this.filter,
    required this.group,
    required this.givenParentOf,
    required this.treeInGroups,
  });

  final SourceItems<T> _source;

  /// The filters, if there are any.
  FilterManager<T>? filter;

  /// The groups, if there are any.
  GroupManager<T>? group;

  /// The key of an item's parent, for an item tree.
  String? Function(T item)? givenParentOf;

  /// Whether an active grouping groups the items of a tree.
  bool treeInGroups;

  /// The parents of the items that were loaded as children of another one and
  /// do not name it ([givenParentOf]), by key.
  final loadedParents = <String, String>{};

  // The sections that exist without items as well, in the order they were
  // declared in, each with the ids of the options they were declared under.
  final _declared = <({SectionDeclaration section, List<String> options})>[];

  List<String> get _optionIds => [
    for (final option in group?.options ?? <GroupOption<T, dynamic>>[])
      option.id,
  ];

  // Whether each of the [values] names a group of the level that it was
  // declared for, as far as there was and is one.
  static bool _isFor(
    ({SectionDeclaration section, List<String> options}) declared,
    List<String> optionIds,
  ) {
    final (:section, :options) = declared;
    final levels = math.min(section.values.length, options.length);
    for (var i = 0; i < math.min(levels, optionIds.length); i++) {
      if (options[i] != optionIds[i]) return false;
    }
    return true;
  }

  /// The sections of the current grouping that exist without items as well, in
  /// the order they were declared in.
  List<SectionDeclaration> get declared {
    if (_declared.isEmpty) return const [];
    final optionIds = _optionIds;
    return [
      for (final declared in _declared)
        if (_isFor(declared, optionIds)) declared.section,
    ];
  }

  /// Declares [sections] for the current grouping after the ones before, or in
  /// place of all with [replace]. Returns whether that changed anything.
  bool declare(Iterable<SectionDeclaration> sections, {required bool replace}) {
    final options = _optionIds;
    var isChanged = replace && _declared.isNotEmpty;
    if (replace) _declared.clear();
    for (final section in sections) {
      final index = _indexOfDeclared(section.values, options);
      if (index < 0) {
        _declared.add((section: section, options: options));
      } else if (_declared[index].section.totalCount != section.totalCount) {
        _declared[index] = (
          section: section,
          options: _declared[index].options,
        );
      } else {
        continue;
      }
      isChanged = true;
    }
    return isChanged;
  }

  /// Forgets the section of the current grouping with [values]. Returns whether
  /// there was one.
  bool undeclare(List<Object?> values) {
    final index = _indexOfDeclared(values, _optionIds);
    if (index < 0) return false;
    _declared.removeAt(index);
    return true;
  }

  /// Forgets the declared sections of every grouping. Returns whether there
  /// were any.
  bool undeclareAll() {
    if (_declared.isEmpty) return false;
    _declared.clear();
    return true;
  }

  /// Whether the items are grouped, if they are not a tree.
  bool get isGrouped => group?.hasActiveGroups ?? false;

  /// Whether the items are grouped and each section shows a tree.
  bool get isGroupedTree => treeInGroups && givenParentOf != null && isGrouped;

  /// Whether the items are a tree.
  bool get isTree => givenParentOf != null && !isGroupedTree;

  /// Whether a filter is active.
  bool get isFiltered => filter?.isNotEmpty ?? false;

  /// The key of [item]'s parent, or null for none.
  String? parentOf(T item) {
    final givenParentOf = this.givenParentOf;
    if (givenParentOf == null) return null;
    return givenParentOf(item) ??
        (loadedParents.isEmpty ? null : loadedParents[_source.keyOf(item)]);
  }

  /// Whether no filter hides [item].
  bool passes(T item) {
    final filter = this.filter;
    return filter == null || filter.isEmpty || filter.apply(item);
  }

  /// The local filter's test when it removes anything, else null.
  bool Function(T item)? get filterTest {
    final filter = this.filter;
    return filter != null && filter.hasActiveLocalFilters ? filter.apply : null;
  }

  /// Those of [items] that no local filter hides; [items] itself without one.
  List<T> filtered(List<T> items) {
    final passes = filterTest;
    if (passes == null) return items;
    // A plain loop: no lazy iterator or growth copies on 100k-item passes.
    final kept = <T>[];
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      if (passes(item)) kept.add(item);
    }
    return kept;
  }

  /// The places a rebuild gives [item] while no filter hides it, when the
  /// collection is not a tree: one per combination of its group keys, level by
  /// level, until a level gives none (the item then stays at that level).
  List<List<String>> placesOf(T item) {
    var places = [const <String>[]];
    for (final option in group?.options ?? <GroupOption<T, dynamic>>[]) {
      final keys = option.isMultiValue
          ? option.groupKeysFor(item)
          : [?option.groupKeyFor(item)];
      if (keys.isEmpty) break;
      places = [
        for (final place in places)
          for (final key in keys)
            [...place, groupIdOf(place.lastOrNull, option.id, key)],
      ];
    }
    return places;
  }

  /// The keys of the items above [item] in the tree, topmost first, as [find]
  /// finds them (by default, as they are stored); null when they form a cycle.
  List<String>? ancestorsOf(T item, [(T,)? Function(String key)? find]) {
    final above = <String>[];
    final seen = {_source.keyOf(item)};
    var current = item;
    while (true) {
      final parent = parentOf(current);
      if (parent == null) break;
      final found = find == null ? _source.find(parent) : find(parent);
      if (found == null) break;
      if (!seen.add(parent)) return null;
      above.add(parent);
      current = found.$1;
    }
    return above.reversed.toList(growable: false);
  }

  int _indexOfDeclared(List<Object?> values, List<String> optionIds) =>
      _declared.indexWhere(
        (declared) =>
            _isSame(declared.section.values, values) &&
            _isFor(declared, optionIds),
      );

  static bool _isSame(List<Object?> a, List<Object?> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
