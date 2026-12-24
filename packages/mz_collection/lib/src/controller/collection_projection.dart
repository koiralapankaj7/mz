// Copyright (c) 2025, the MZ Collection project authors.
// Use of this source code is governed by a BSD-style license.

/// @docImport '../../pagination.dart';
library;

import 'dart:collection';
import 'dart:typed_data';

import 'package:meta/meta.dart';

import '../query/aggregation.dart';
import '../query/group_manager.dart';
import '../structure/group_id.dart';
import '../structure/node.dart';
import '../utils/list_utils.dart';
import 'collection_controller.dart';

/// A change to a [CollectionProjection]'s visible positions, reported for
/// the latest notification by [CollectionProjection.changes].
@immutable
sealed class ProjectionChange {
  const ProjectionChange();
}

/// Every position may have changed and readers should re-read the projection.
@immutable
final class ProjectionReset extends ProjectionChange {
  /// Creates a [ProjectionReset].
  const ProjectionReset();

  @override
  bool operator ==(Object other) => other is ProjectionReset;

  @override
  int get hashCode => 0;

  @override
  String toString() => 'ProjectionReset()';
}

/// [count] positions were inserted at [index]; later positions moved down.
@immutable
final class ProjectionInsert extends ProjectionChange {
  /// Creates a [ProjectionInsert] for [count] positions starting at [index].
  const ProjectionInsert(this.index, this.count);

  /// First inserted position.
  final int index;

  /// Number of inserted positions.
  final int count;

  @override
  bool operator ==(Object other) =>
      other is ProjectionInsert && other.index == index && other.count == count;

  @override
  int get hashCode => Object.hash(index, count, 1);

  @override
  String toString() => 'ProjectionInsert($index, $count)';
}

/// [count] positions were removed at [index]; later positions moved up.
@immutable
final class ProjectionRemove extends ProjectionChange {
  /// Creates a [ProjectionRemove] for [count] positions starting at [index].
  const ProjectionRemove(this.index, this.count);

  /// First removed position (in the positions before the removal).
  final int index;

  /// Number of removed positions.
  final int count;

  @override
  bool operator ==(Object other) =>
      other is ProjectionRemove && other.index == index && other.count == count;

  @override
  int get hashCode => Object.hash(index, count, 2);

  @override
  String toString() => 'ProjectionRemove($index, $count)';
}

/// The [count] rows from [index] show new versions of their items (same
/// keys); no position moved.
@immutable
final class ProjectionUpdate extends ProjectionChange {
  /// Creates a [ProjectionUpdate] for [count] positions starting at [index].
  const ProjectionUpdate(this.index, this.count);

  /// First updated position.
  final int index;

  /// Number of updated positions.
  final int count;

  @override
  bool operator ==(Object other) =>
      other is ProjectionUpdate && other.index == index && other.count == count;

  @override
  int get hashCode => Object.hash(index, count, 3);

  @override
  String toString() => 'ProjectionUpdate($index, $count)';
}

// One run of positions: a section header (count 1), a run of a node's
// items, or (in an item tree) one branch item whose children are [branch].
final class _Range<T> {
  _Range({
    required this.node,
    required this.start,
    required this.depth,
    required this.count,
    required this.header,
    this.offset = 0,
    this.branch,
    this.more = false,
    this.tree = -1,
    this.treeBranch = false,
    this.treeOpen = false,
  });

  final Node<T> node;
  int start;
  final int depth;
  int count;
  final bool header;

  // Index in [node] of the run's first item (unfiltered runs); shifts
  // when an item tree edit inserts or removes an earlier sibling.
  int offset;

  // The child node of a tree branch row.
  final Node<T>? branch;

  // A load-more row at the end of [node]'s section.
  final bool more;

  // In a grouped tree ([CollectionController.isGroupedTree]), the tree
  // depth of the run's rows in their section (0 for the section's
  // roots); -1 elsewhere.
  final int tree;

  // In a grouped tree, whether the run's one row has children in its
  // section, and whether they show.
  final bool treeBranch;
  final bool treeOpen;

  // The node whose expansion this run shows, if any.
  Node<T>? get expandable => header ? node : branch;
}

/// A row of an item tree ([CollectionController.isTree]).
@immutable
final class TreeRowInfo {
  /// Creates tree row information.
  const TreeRowInfo({
    required this.depth,
    required this.isBranch,
    required this.isExpanded,
  });

  /// Nesting level; roots are 0.
  final int depth;

  /// Whether the row has (or may load) children and can expand.
  final bool isBranch;

  /// Whether the row's children are shown.
  final bool isExpanded;

  @override
  bool operator ==(Object other) =>
      other is TreeRowInfo &&
      other.depth == depth &&
      other.isBranch == isBranch &&
      other.isExpanded == isExpanded;

  @override
  int get hashCode => Object.hash(depth, isBranch, isExpanded);

  @override
  String toString() =>
      'TreeRowInfo(depth: $depth, branch: $isBranch, expanded: $isExpanded)';
}

/// The kind of row shown at a visible position of a [CollectionProjection].
enum ProjectionSlotKind {
  /// A domain item row ([CollectionProjection.getItem]).
  item,

  /// A structural group header row ([CollectionProjection.headerAt]).
  header,

  /// A per-section load-more trigger row ([CollectionProjection.loadMoreAt]).
  loadMore,
}

/// Structural group information, independent of item wrappers.
final class GroupInfo<T> {
  /// Creates group metadata.
  const GroupInfo({
    required this.node,
    required this.depth,
    required this.itemCount,
    required this.totalCount,
  });

  /// Section reference containing direct domain objects.
  final Node<T> node;

  /// Zero-based section depth.
  final int depth;

  /// Number of direct section items.
  final int itemCount;

  /// Item references across descendants.
  final int totalCount;

  /// Stable group identity.
  String get groupId => node.id;

  /// The display label: the section's own group key, the last of
  /// [CollectionController.groupKeysOf] for [groupId], or the item key of a
  /// tree branch.
  String get label =>
      node.expansion?.role == .group ? groupKeyOf(groupId) : groupId;

  /// Whether the section is collapsed ([Node.isCollapsed]).
  bool get isCollapsed => node.isCollapsed;

  /// The grouping option that made this section, or `null` for sections the
  /// option does not describe.
  GroupOption<T, dynamic>? get option => switch (node.extra) {
    final GroupOption<T, dynamic> option => option,
    _ => null,
  };

  /// The typed value shared by the section's items (the option's
  /// `valueBuilder` of its first item), the declared value of an empty
  /// declared section ([Node.sectionValue]), or [label] for multi-value
  /// options and other empty sections.
  Object? get value {
    final option = this.option;
    if (option == null || option.isMultiValue) return label;
    // By position, not by null: a nullable T's null item may come first.
    final items = (node.isNotEmpty ? node : node.flattenedItems).iterator;
    return items.moveNext()
        ? option.valueBuilder(items.current)
        : node.sectionValue ?? label;
  }
}

/// Indexed visible projection over a [CollectionController]'s flat, grouped,
/// or hierarchical tree structure using direct domain objects `T`.
///
/// Maps flat slot indices to compact section/item runs via binary search in
/// O(log runs) (and O(1) for sequential reads typical of virtualized lists),
/// splicing individual collapse/expand changes and in-place item mutations
/// without copying domain objects. Calling [dispose] detaches listeners from
/// [controller] and [aggregations].
///
/// **Selection notifications:** Selection-only mutations on
/// [CollectionController.selection] do not alter slot layout and therefore do
/// **not** increment [version] or notify [CollectionProjection] listeners.
/// Consumers that need to react to selection changes must subscribe directly to
/// `controller.selection`.
///
/// ```dart
/// final projection = CollectionProjection<Task>(controller: controller);
/// for (var i = 0; i < projection.totalSlots; i++) {
///   final item = projection.getItem(i);
///   // Render header or item...
/// }
/// projection.dispose();
/// ```
///
/// See also:
///
/// * [CollectionController], which owns the items and query managers.
/// * [GroupInfo], which [headerAt] returns for section header slots.
/// * [TreeRowInfo], which [treeAt] returns for item-tree slots.
class CollectionProjection<T> with ChangeListenable {
  /// Creates a [CollectionProjection] observing [controller] and optional
  /// [aggregations].
  ///
  /// [loadMore] defaults to `false`; when `true`, expanded sections with
  /// pagination hints append a [ProjectionSlotKind.loadMore] slot. Calling
  /// [dispose] stops observing [controller] and [aggregations].
  CollectionProjection({
    required this.controller,
    this.aggregations,
    this.loadMore = false,
  }) {
    controller.addChangeListener(_changed);
    aggregations?.addChangeListener(_aggregationsChanged);
    _rebuild();
    if (controller.hasPendingChanges) {
      _rebuildPending = true;
    }
  }

  /// Caller-owned data and query orchestration.
  final CollectionController<T> controller;

  /// Whether expanded sections (group headers and tree branches) that may
  /// load more children ([PaginationState.hasHint], not exhausted) end with a
  /// load-more row ([loadMoreAt]) for a per-section pagination trigger.
  ///
  /// Defaults to `false`.
  final bool loadMore;

  bool _wantsMore(Node<T> node) {
    if (!loadMore || !node.hasParent || node.isCollapsed) return false;
    final paging = controller.pagination;
    return paging.hasHint(node.id) && !paging.isExhausted(node.id);
  }

  /// Caller-owned independent aggregation definitions.
  final AggregationManager<T>? aggregations;

  // The controller's change serial this projection handled last.
  int _handledSerial = -1;

  // Whether the controller is reporting changes this projection has not
  // handled yet, or holds them in a batch ([CollectionController.batch])
  // that will report them: a [rebuild] asked for meanwhile waits for them.
  bool get _midDispatch =>
      controller.hasPendingChanges ||
      controller.changes.isNotEmpty &&
          controller.changeSerial != _handledSerial;

  final _ranges = <_Range<T>>[];

  // The run [_rangeIndex] found last (reads are mostly sequential).
  int _lastRun = 0;
  List<ProjectionChange> _changes = const [ProjectionReset()];

  // The sections and branches with a visible header, by identity: ids
  // can repeat (a tree branch keyed `'root'`).
  final _nodes = Set<Node<T>>.identity();
  final _keyIndices = <String, int>{};
  final _sectionKeyIndices = <Node<T>, Map<String, int>>{};

  // Item index within its section by key (for [indexOfKey]).
  final _sectionLocals = <Node<T>, Map<String, int>>{};
  bool _keyIndicesReady = false;
  bool _closed = false;
  int _count = 0;
  int _version = 0;
  int _layoutVersion = 0;

  // Visible positions; none once the controller is disposed (its sections
  // are gone, so the indexes are released on first read).
  int get _length {
    _follow();
    if (controller.isDisposed && !_closed && _ranges.isNotEmpty) {
      _release();
      _stepFrom = _version;
      _changes = const [ProjectionReset()];
      _version++;
      _layoutVersion++;
    }
    return _count;
  }

  void _release() {
    _ranges.clear();
    _treeRuns = null;
    _nodes.clear();
    _tallies.clear();
    _headerStarts = null;
    _headerEnds = null;
    _headerStartsVersion = -1;
    _resetKeyIndices();
    _count = 0;
    _grouped = false;
    _multiValue = false;
  }

  /// Visible header and item positions.
  int get totalSlots => _length;

  /// Current index revision: changes with every change of the rows,
  /// in-place updates included.
  int get version {
    // Through [_length]: a disposed controller's rows are released first,
    // as for any read.
    _length;
    return _version;
  }

  /// The revision of the rows' places: changes when rows are added,
  /// removed, moved, expanded, collapsed or rebuilt, but not when items
  /// change in place ([ProjectionUpdate] alone), so a position read at one
  /// [layoutVersion] still holds the same key while it lasts.
  int get layoutVersion {
    _length;
    return _layoutVersion;
  }

  /// List of [ProjectionChange] entries describing how visible positions
  /// changed in the latest notification.
  ///
  /// Contains a [ProjectionReset] after a full rebuild, or ordered
  /// [ProjectionInsert], [ProjectionRemove], and [ProjectionUpdate] edits
  /// after incremental patches so renderers can update without re-indexing.
  List<ProjectionChange> get changes {
    _length;
    return _changes;
  }

  /// Whether no positions are visible.
  bool get isEmpty => _length == 0;

  /// Whether at least one position is visible.
  bool get isNotEmpty => _length != 0;

  /// Unique logical item identities, including collapsed descendants.
  int get uniqueItemCount {
    _follow();
    if (_closed || controller.isDisposed) return 0;
    if (!_multiValueSections &&
        !(controller.structureIsTree &&
            (controller.filter?.hasActiveLocalFilters ?? false))) {
      return controller.length;
    }
    return {
      for (final item in controller.root.flattenedItems)
        if (controller.filter?.apply(item) ?? true) controller.keyOf(item),
    }.length;
  }

  int _rangeIndex(int index) {
    if (index < 0 || index >= _length) return -1;
    final ranges = _ranges;
    final run = _lastRun;
    if (run < ranges.length) {
      final range = ranges[run];
      final offset = index - range.start;
      if (offset >= 0 && offset < range.count) return run;
      // The next run with positions (reads go forward).
      var next = run + 1;
      while (next < ranges.length && ranges[next].count == 0) {
        next++;
      }
      if (offset >= range.count &&
          next < ranges.length &&
          index < ranges[next].start + ranges[next].count) {
        return _lastRun = next;
      }
    }
    // The last run starting at or before [index]: runs without positions
    // share their start with the next run, so it is never one of them.
    var low = 0;
    var high = ranges.length - 1;
    while (low < high) {
      final mid = (low + high + 1) >> 1;
      if (ranges[mid].start <= index) {
        low = mid;
      } else {
        high = mid - 1;
      }
    }
    return _lastRun = low;
  }

  /// The kind of row at visible position [index] in a single range probe.
  ///
  /// Throws a [RangeError] when [index] is out of bounds
  /// (`0 <= index < totalSlots`).
  ProjectionSlotKind slotKindAt(int index) {
    final rangeIndex = _rangeIndex(index);
    if (rangeIndex < 0) throw RangeError.range(index, 0, _length - 1, 'index');
    final range = _ranges[rangeIndex];
    if (range.header) return ProjectionSlotKind.header;
    if (range.more) return ProjectionSlotKind.loadMore;
    return ProjectionSlotKind.item;
  }

  /// Returns whether visible position [index] is a structural group header.
  bool isHeader(int index) {
    final range = _rangeIndex(index);
    return range >= 0 && _ranges[range].header;
  }

  /// Returns the direct domain object at visible position [index], or `null`
  /// for headers, load-more rows, or out-of-bounds indices.
  T? getItem(int index) {
    final rangeIndex = _rangeIndex(index);
    if (rangeIndex < 0) return null;
    final range = _ranges[rangeIndex];
    if (range.header || range.more) return null;
    return range.node.at(range.offset + index - range.start);
  }

  /// Returns the section ID ([Node.id]) whose load-more trigger sits at
  /// [index], or `null` if [index] is not a load-more slot.
  String? loadMoreAt(int index) {
    final rangeIndex = _rangeIndex(index);
    if (rangeIndex < 0) return null;
    final range = _ranges[rangeIndex];
    return range.more ? range.node.id : null;
  }

  /// Returns the ID of the innermost visible section header enclosing [index],
  /// or `null` at top level, in item trees, or out of bounds.
  ///
  /// For a header slot, returns its parent section's ID so renderers can pin
  /// nested header chains.
  String? sectionAt(int index) {
    final rangeIndex = _rangeIndex(index);
    return rangeIndex < 0 ? null : _sectionOf(_ranges[rangeIndex]);
  }

  String? _sectionOf(_Range<T> range) => _sectionNodeOf(range)?.id;

  Node<T>? _sectionNodeOf(_Range<T> range) {
    if (controller.structureIsTree) return null;
    final node = range.header ? range.node.parent : range.node;
    if (node == null || !node.hasParent) return null;
    return node;
  }

  /// The position of the header of the innermost section enclosing
  /// [index] (the section [sectionAt] names: for a header, its parent
  /// section's header), or -1 at top level, in item trees and out of
  /// bounds.
  ///
  /// A renderer that pins the headers above the rows it shows, or finds
  /// the group of a row, asks it instead of reading back to the header.
  /// O(1) for reads near the previous one (O(log runs) otherwise); the
  /// first read after a change of the positions ([layoutVersion]) indexes
  /// the headers' positions once, O(headers).
  int sectionHeaderIndexAt(int index) {
    final run = _rangeIndex(index);
    if (run < 0) return -1;
    final section = _sectionNodeOf(_ranges[run]);
    if (section == null) return -1;
    _indexHeaders();
    return _headerStarts![section] ?? -1;
  }

  /// The exclusive end position of the innermost section enclosing [index]
  /// (mirroring [sectionHeaderIndexAt]: for a header, its parent section's
  /// exclusive end), or -1 at top level, in item trees and out of bounds.
  ///
  /// O(1) for reads near the previous one (O(log runs) otherwise); shares the
  /// per-[layoutVersion] header index with [sectionHeaderIndexAt].
  int sectionEndIndexAt(int index) {
    final run = _rangeIndex(index);
    if (run < 0) return -1;
    final section = _sectionNodeOf(_ranges[run]);
    if (section == null) return -1;
    _indexHeaders();
    return _headerEnds![section] ?? -1;
  }

  // The position and exclusive end of each visible header by section, for
  // the [layoutVersion] it was read at.
  Map<Node<T>, int>? _headerStarts;
  Map<Node<T>, int>? _headerEnds;
  int _headerStartsVersion = -1;

  void _indexHeaders() {
    if (_headerStarts != null && _headerStartsVersion == _layoutVersion) {
      return;
    }
    final starts = Map<Node<T>, int>.identity();
    final ends = Map<Node<T>, int>.identity();
    final open = <(Node<T>, int)>[];
    for (final range in _ranges) {
      if (range.count == 0) continue;
      while (open.isNotEmpty && range.depth <= open.last.$2) {
        ends[open.removeLast().$1] = range.start;
      }
      if (range.header) {
        starts[range.node] = range.start;
        open.add((range.node, range.depth));
      }
    }
    while (open.isNotEmpty) {
      ends[open.removeLast().$1] = _count;
    }
    _headerStarts = starts;
    _headerEnds = ends;
    _headerStartsVersion = _layoutVersion;
  }

  /// Calls [visit] for each run of consecutive positions sharing a kind and an
  /// enclosing section ([sectionAt]) in slot order.
  ///
  /// Lets renderers index positions per run rather than iterating slot by slot.
  void forEachRun(
    void Function(
      int start,
      int count, {
      required bool header,
      required String? section,
    })
    visit,
  ) {
    if (_length == 0) return;
    for (final range in _ranges) {
      if (range.count == 0) continue;
      visit(
        range.start,
        range.count,
        header: range.header,
        section: _sectionOf(range),
      );
    }
  }

  /// A stable id for the position, unique among visible positions: the
  /// item key (prefixed by its section with multi-value grouping, which
  /// shows an item in several sections) or the header's group id.
  String slotIdAt(int index) {
    final rangeIndex = _rangeIndex(index);
    if (rangeIndex < 0) throw RangeError.range(index, 0, _length - 1, 'index');
    final range = _ranges[rangeIndex];
    return _slotId(range, index - range.start, _multiValueSections);
  }

  /// The position whose [slotIdAt] is [id], or -1 when no visible
  /// position has it: the inverse of [slotIdAt], for a list that finds its
  /// rows again by key after a change (a `findChildIndexCallback`).
  ///
  /// An item key costs what [indexOfKey] costs; header, page-trigger and
  /// multi-value ids are found through a table of the runs, built once per
  /// layout.
  int indexOfSlotId(String id) {
    if (_closed || _length == 0) return -1;
    if (id.startsWith('\u0000')) return _runSlots()[id] ?? -1;
    if (id.startsWith('\u0001\u0000')) return indexOfKey(id.substring(2));
    if (_multiValueSections) {
      if (id.startsWith('\u0001')) {
        final split = id.indexOf('\u0000', 1);
        if (split > 1) {
          final len = int.tryParse(id.substring(1, split));
          if (len != null && len >= 0 && split + 1 + len <= id.length) {
            _runSlots();
            final sectionId = id.substring(split + 1, split + 1 + len);
            return _indexInRun(_itemRuns[sectionId], id, split + len);
          }
        }
      }
      final split = id.indexOf('\u0000');
      if (split > 0) {
        _runSlots();
        return _indexInRun(_itemRuns[id.substring(0, split)], id, split);
      }
    }
    return indexOfKey(id);
  }

  // Header and page-trigger positions by slot id, and the item run of
  // each section by section id ([_itemRuns]); null until read after a
  // change of the runs.
  Map<String, int>? _runSlotIds;
  final _itemRuns = <String, _Range<T>>{};

  Map<String, int> _runSlots() {
    if (_runSlotIds case final ids?) return ids;
    final ids = <String, int>{};
    _itemRuns.clear();
    for (final range in _ranges) {
      if (range.count == 0) continue;
      if (range.header) {
        ids.putIfAbsent('\u0000${range.node.id}', () => range.start);
      } else if (range.more) {
        ids.putIfAbsent('\u0000more\u0000${range.node.id}', () => range.start);
      } else {
        _itemRuns.putIfAbsent(range.node.id, () => range);
      }
    }
    return _runSlotIds = ids;
  }

  // The position of the item whose prefixed slot id is [id] (its key
  // after [split]) in [range], or -1.
  int _indexInRun(_Range<T>? range, String id, int split) {
    if (range == null) return -1;
    final key = id.substring(split + 1);
    final indices = _sectionKeyIndices[range.node] ??= _keyPositionsOf(
      range,
      _version,
    );
    return indices[key] ?? -1;
  }

  // The position of each item of [range]'s node, by key: the items of
  // [range], or in a grouped tree (a section shows its items in several
  // runs, in tree order) the items of all of the node's runs.
  Map<String, int> _keyPositionsOf(_Range<T> range, int revision) {
    final runs = controller.structureIsGroupedTree
        ? [
            for (final i in (_treeRuns ??= _indexTreeRuns())[range.node]!)
              _ranges[i],
          ]
        : [range];
    final staged = <String, int>{};
    for (final run in runs) {
      for (var local = 0; local < run.count; local++) {
        final item = run.node.at(run.offset + local);
        final identity = controller.keyOf(item);
        _checkLookupRevision(revision);
        staged.putIfAbsent(identity, () => run.start + local);
      }
    }
    return staged;
  }

  /// [slotIdAt] for every position, in order (one pass over the runs).
  List<String> slotIds() {
    final ids = List<String>.filled(_length, '');
    final multiValue = _multiValueSections;
    for (final range in _ranges) {
      for (var local = 0; local < range.count; local++) {
        ids[range.start + local] = _slotId(range, local, multiValue);
      }
    }
    return ids;
  }

  String _slotId(_Range<T> range, int local, bool multiValue) {
    if (range.header) return '\u0000${range.node.id}';
    if (range.more) return '\u0000more\u0000${range.node.id}';
    final section = range.node;
    final key = controller.keyOf(section.at(range.offset + local));
    // Only multi-value grouping shows an item in several sections; prefix
    // the section there so ids stay unique. Length-prefix empty or
    // control-containing section ids with `\u0001<len>\u0000` so they never
    // collide with header ids (`\u0000...`) or embedded `\u0000` separators.
    if (multiValue && section.hasParent) {
      final sectionId = section.id;
      return sectionId.isEmpty ||
              sectionId.contains('\u0000') ||
              sectionId.startsWith('\u0001')
          ? '\u0001${sectionId.length}\u0000$sectionId$key'
          : '$sectionId\u0000$key';
    }
    if (key.startsWith('\u0000') ||
        key.startsWith('\u0001') ||
        (multiValue && key.contains('\u0000'))) {
      return '\u0001\u0000$key';
    }
    return key;
  }

  /// Whether the structure currently projected is grouped with structural
  /// section headers.
  ///
  /// Read from the active projected structure rather than the group manager so
  /// readers stay consistent while a sliced rebuild
  /// ([CollectionController.isRebuilding]) is in flight. `false` in item trees
  /// and when grouping produces no sections.
  bool get isGrouped {
    _length;
    return _grouped;
  }

  bool _grouped = false;

  bool get _multiValueSections => _multiValue;

  /// Whether the projected structure groups by a multi-value option at any
  /// level ([GroupOption.multi]).
  ///
  /// When `true`, one item can appear at multiple positions with distinct
  /// [slotIdAt] values. Read from the active projected structure like
  /// [isGrouped].
  bool get hasMultiValueSections {
    _length;
    return _multiValue;
  }

  // Whether a level of the structure shown groups by a multi-value option
  // (an item may show in several sections), as [_readShape] read it.
  bool _multiValue = false;

  // Reads [isGrouped] and [_multiValueSections] from the structure this
  // projection shows now ([CollectionController.hasMultiValueSections]).
  // O(1). Called whenever the
  // projection takes a change of the structure.
  void _readShape() {
    _grouped =
        !controller.structureIsTree &&
        !controller.isDisposed &&
        controller.root.hasChildren;
    _multiValue = controller.hasMultiValueSections;
  }

  /// Tree information for the row at [index] of an item tree, or `null` for
  /// out of bounds, structural headers and collections that are not trees.
  TreeRowInfo? treeAt(int index) {
    if (controller.structureIsGroupedTree) {
      final rangeIndex = _rangeIndex(index);
      if (rangeIndex < 0) return null;
      final range = _ranges[rangeIndex];
      if (range.tree < 0) return null;
      return TreeRowInfo(
        depth: range.tree,
        isBranch: range.treeBranch,
        isExpanded: range.treeOpen,
      );
    }
    if (!controller.structureIsTree) return null;
    final rangeIndex = _rangeIndex(index);
    if (rangeIndex < 0) return null;
    final range = _ranges[rangeIndex];
    if (range.header || range.more) return null;
    final branch = range.branch;
    return TreeRowInfo(
      depth: range.depth,
      isBranch: branch != null,
      isExpanded: branch?.isExpanded ?? false,
    );
  }

  /// The items that the closed sections and tree branches at the positions from
  /// [start] up to [end] hide, in no order to rely on.
  ///
  /// Over all positions these are, with the items shown, the
  /// [CollectionController.items]: a "select all" that speaks for closed
  /// sections too takes both. An item in several sections is listed for each.
  /// Costs the runs read and the items listed.
  Iterable<T> hiddenItems(int start, int end) sync* {
    RangeError.checkValidRange(start, end, _length);
    if (start == end) return;
    // The section of a grouped tree being read: its items by index and level
    // with every branch open, and how far they are read.
    Node<T>? section;
    final rows = <(int, int)>[];
    var at = 0;
    for (
      var run = _rangeIndex(start);
      run < _ranges.length && _ranges[run].start < end;
      run++
    ) {
      final range = _ranges[run];
      if (range.expandable case final node?) {
        if (node.isCollapsed) yield* node.flattenedItems;
        continue;
      }
      if (!range.treeBranch || range.treeOpen) continue;
      if (!identical(section, range.node)) {
        section = range.node;
        rows.clear();
        at = 0;
        controller.visitSectionTree(
          range.node,
          (i, level, {isOpen}) => rows.add((i, level)),
          all: true,
        );
      }
      while (rows[at].$1 != range.offset) {
        at++;
      }
      for (at++; at < rows.length && rows[at].$2 > range.tree; at++) {
        yield range.node.at(rows[at].$1);
      }
    }
  }

  // ---------------------------------------------------------------------------
  // Item ordinals (rows without headers)

  // Per item run (a run of items or a tree row, not a header or load-more
  // row) in position order: its first position, the ordinal of its first
  // item and its run index. Read again after a change, on first use.
  Int32List _ordinalSlots = Int32List(0);
  Int32List _ordinalStarts = Int32List(0);
  Int32List _runOrdinals = Int32List(0);
  int _ordinalCount = 0;
  int _ordinalVersion = -1;

  void _readOrdinals() {
    if (_ordinalVersion == _version) return;
    _ordinalVersion = _version;
    final runs = _ranges.length;
    final slots = Int32List(runs);
    final starts = Int32List(runs);
    final ordinals = Int32List(runs);
    var count = 0;
    var ordinal = 0;
    for (var i = 0; i < runs; i++) {
      final range = _ranges[i];
      ordinals[i] = ordinal;
      if (range.header || range.more || range.count == 0) continue;
      slots[count] = range.start;
      starts[count] = ordinal;
      count++;
      ordinal += range.count;
    }
    _ordinalSlots = slots;
    _ordinalStarts = starts;
    _runOrdinals = ordinals;
    _ordinalCount = count;
    _itemSlots = ordinal;
  }

  int _itemSlots = 0;

  /// Number of positions that show an item (every position but headers and
  /// load-more rows).
  int get itemSlotCount {
    if (_length == 0) return 0;
    _readOrdinals();
    return _itemSlots;
  }

  /// The ordinal of the item at position [slot] among the positions that
  /// show an item (0 for the first item, whatever headers come before it),
  /// or -1 for a header, a load-more row or out of bounds.
  ///
  /// O(1) after the first call since the last change (which reads the runs
  /// once, O(runs)). The inverse of [slotOfItemOrdinal].
  int itemOrdinalAt(int slot) {
    final run = _rangeIndex(slot);
    if (run < 0) return -1;
    final range = _ranges[run];
    if (range.header || range.more) return -1;
    _readOrdinals();
    return _runOrdinals[run] + slot - range.start;
  }

  /// Returns the visible slot index of the item at [ordinal] (inverse of
  /// [itemOrdinalAt]), or `-1` when out of bounds.
  ///
  /// Runs in O(log runs) after the first call since the last change.
  int slotOfItemOrdinal(int ordinal) {
    if (ordinal < 0 || _length == 0) return -1;
    _readOrdinals();
    if (ordinal >= _itemSlots) return -1;
    // The last item run whose first ordinal is at or before [ordinal].
    var low = 0;
    var high = _ordinalCount - 1;
    while (low < high) {
      final mid = (low + high + 1) >> 1;
      if (_ordinalStarts[mid] <= ordinal) {
        low = mid;
      } else {
        high = mid - 1;
      }
    }
    return _ordinalSlots[low] + ordinal - _ordinalStarts[low];
  }

  /// Structural depth at a position, or -1 when absent.
  int depthAt(int index) {
    final range = _rangeIndex(index);
    return range < 0 ? -1 : _ranges[range].depth;
  }

  /// Returns the section ID ([Node.id]) whose header is at [index], or `null`
  /// when [index] is not a header.
  ///
  /// Unlike [headerAt], avoids counting descendants and runs in O(1) for
  /// sequential reads.
  String? headerIdAt(int index) {
    final rangeIndex = _rangeIndex(index);
    if (rangeIndex < 0) return null;
    final range = _ranges[rangeIndex];
    return range.header ? range.node.id : null;
  }

  /// Structural section metadata at a header, otherwise `null`.
  GroupInfo<T>? headerAt(int index) {
    final rangeIndex = _rangeIndex(index);
    if (rangeIndex < 0) return null;
    final range = _ranges[rangeIndex];
    if (!range.header) return null;
    return _infoOf(range.node, range.depth);
  }

  GroupInfo<T> _infoOf(Node<T> node, int depth) => GroupInfo(
    node: node,
    depth: depth,
    itemCount: node.length,
    totalCount: node.flattenedLength,
  );

  /// Aggregates over the items of a section and its subsections, each item
  /// once: with a multi-value group option below the section an item shown
  /// in several subsections still counts once (unlike
  /// [GroupInfo.totalCount], which counts references).
  ///
  /// The first read of a section computes its aggregates over its items;
  /// later reads reuse them, and an item inserted, removed or updated in
  /// place updates the aggregates of its section and the sections above it
  /// that were read, through each [Aggregation.accumulator] (an
  /// aggregation without one is computed again over the section when next
  /// read). A rebuild of the structure, a multi-value grouping change or a
  /// change of [aggregations] starts over.
  AggregateResult? aggregatesAt(int index) {
    final info = headerAt(index);
    if (info == null || (aggregations?.isEmpty ?? true)) return null;
    return _aggregatesOf(info.node);
  }

  /// Aggregates over every filtered item held by [controller], or `null` when
  /// [aggregations] is `null` or empty.
  ///
  /// Each unique item is counted once as in [aggregatesAt] and updated
  /// incrementally as items change.
  AggregateResult? get totalAggregates {
    _follow();
    if (_closed || controller.isDisposed) return null;
    if (aggregations?.isEmpty ?? true) return null;
    return _aggregatesOf(controller.root);
  }

  // The aggregates read since their section last needed a pass, kept as
  // its items change, by section.
  final _tallies = Map<Node<T>, AggregateTally<T>>.identity();

  // The [AggregationManager.version] the kept aggregates are of.
  int? _aggregationsSeen;

  AggregateResult _aggregatesOf(Node<T> node) {
    // Aggregations configured since tell nobody: the kept ones start over
    // as they are read. O(1) otherwise.
    final version = aggregations!.version;
    if (version != _aggregationsSeen) {
      _aggregationsSeen = version;
      _tallies.clear();
    }
    Iterable<T> items() {
      final items = node.flattenedItems;
      if (!_multiValueSections) return items;
      final seen = <String>{};
      return items.where((item) => seen.add(controller.keyOf(item)));
    }

    // The structure is ahead of this projection: compute, keep nothing.
    if (_midDispatch) return aggregations!.aggregate(items().toList());
    final tally = _tallies[node] ??= AggregateTally<T>(
      aggregations!.aggregations.toList(),
      items().toList(),
    );
    return tally.result(items);
  }

  // Brings the read aggregates in step with the controller's [changes].
  void _followTallies(List<CollectionChange> changes) {
    if (_tallies.isEmpty) return;
    if (_multiValueSections) {
      if (changes.every(
        (c) =>
            c is CollectionExpansionChanged ||
            c is CollectionPagingChanged ||
            (c is CollectionRebuilt &&
                c.cause == CollectionRebuildCause.expansion),
      )) {
        return;
      }
      // An item counts once in sections that show it several times.
      _tallies.clear();
      return;
    }
    Object? lastRemoved;
    for (final change in changes) {
      switch (change) {
        case CollectionItemUpdated(
          :final Node<T> section,
          replacement: (final previous, final item),
        ):
          lastRemoved = null;
          if (identical(previous, item)) {
            _invalidateTallies(section);
          } else {
            _eachTally(section, (t) => t.replace(previous as T, item as T));
          }
        case CollectionItemInserted(
          :final Node<T> section,
          entry: (final item,),
        ):
          final sameMutated = item != null && identical(lastRemoved, item);
          lastRemoved = null;
          if (sameMutated) {
            _invalidateTallies(section);
          } else {
            _eachTally(section, (t) => t.add(item as T));
          }
        case CollectionItemRemoved(
          :final Node<T> section,
          entry: (final item,),
        ):
          lastRemoved = item;
          _eachTally(section, (t) => t.remove(item as T));
        case CollectionSectionMoved(:final Node<T> section):
          lastRemoved = null;
          if (section.parent case final parent?) {
            _eachTally(parent, (t) => t.markOrderStale());
          }
        case CollectionExpansionChanged() || CollectionPagingChanged():
          lastRemoved = null;
        default:
          _tallies.clear();
          return;
      }
    }
  }

  // Drops cached tallies for [section] and its ancestors so they recompute
  // fresh on the next read (needed after an in-place mutation of a mutable
  // object where `previous` and `item` are the same instance).
  void _invalidateTallies(Node<T> section) {
    for (Node<T>? node = section; node != null; node = node.parent) {
      _tallies.remove(node);
    }
  }

  // Applies [change] to the tallies of [section] and the sections above.
  void _eachTally(
    Node<T> section,
    void Function(AggregateTally<T> tally) change,
  ) {
    for (Node<T>? node = section; node != null; node = node.parent) {
      if (_tallies[node] case final tally?) change(tally);
    }
  }

  /// First visible position for a stable identity, or -1 when hidden/removed.
  ///
  /// keyOf must satisfy the controller's unique/stable identity contract.
  /// An observed membership mismatch has a defensive full-scan fallback, but
  /// unannounced identity changes in unread sections are not supported.
  int indexOfKey(String key) {
    if (_closed || _length == 0) return -1;
    final cached = _keyIndices[key];
    if (cached != null) return cached;
    final direct = _indexInSection(key);
    if (direct != null) {
      if (direct >= 0) _keyIndices[key] = direct;
      return direct;
    }
    if (_keyIndicesReady) return -1;
    final revision = _version;
    for (final range in _ranges) {
      if (range.header || range.more || !range.node.containsKey(key)) continue;
      final indices = _sectionKeyIndices[range.node] ??= _keyPositionsOf(
        range,
        revision,
      );
      final position = indices[key];
      if (position != null) {
        _keyIndices[key] = position;
        return position;
      }
    }
    // A callback may expose a different identity than stored node membership.
    // Defensively scan observed mismatches before returning absence. This
    // does not support unannounced identity changes in unread sections.
    // Publish only a completely validated scan.
    final staged = <String, int>{};
    for (final range in _ranges) {
      if (range.header || range.more) continue;
      for (var local = 0; local < range.count; local++) {
        final item = range.node.at(range.offset + local);
        final identity = controller.keyOf(item);
        _checkLookupRevision(revision);
        staged.putIfAbsent(identity, () => range.start + local);
      }
    }
    _keyIndices
      ..clear()
      ..addAll(staged);
    _keyIndicesReady = true;
    return _keyIndices[key] ?? -1;
  }

  // Position of [key] found through its section (O(section size)), -1
  // when it is not visible, or null when the controller cannot say which
  // section holds it.
  int? _indexInSection(String key) {
    if (_multiValueSections) return null;
    final item = controller[key];
    // Not stored (a nullable T's null item reads as null too, and is): shown
    // nowhere, without a scan, so a lookup of a row just removed reads no
    // rows; unless the identities changed unannounced (keyOf no longer
    // gives a shown item its stored key), where the defensive scan decides.
    if (item == null && !controller.containsKey(key)) {
      return _identitiesHold() ? -1 : null;
    }
    final revision = _version;
    // May build the section's key index through keyOf callbacks.
    final node = controller.sectionCandidate(key);
    _checkLookupRevision(revision);
    if (node == null) return -1;
    // A collapsed or hidden section/branch shows none of its own items.
    if (node.hasParent && (node.isCollapsed || !_nodes.contains(node))) {
      return -1;
    }
    // By the section's local index by key, else found in the section's
    // order, else by a local index built once per section per revision.
    var locals = _sectionLocals[node];
    var ordered = -1;
    if (locals == null) {
      ordered = controller.orderedIndexIn(node, item as T, key);
      _checkLookupRevision(revision);
    }
    if (ordered < 0 && locals == null) {
      // Filtered out of its section (an update the filters now hide): the
      // section's key index, which the section keeps through patches (and
      // costs no more to build than this local index), says so; the local
      // index would read every row it shows again after each change.
      if (!node.containsKey(key)) return -1;
      locals = <String, int>{};
      debugCountScans(node.length);
      for (var i = 0; i < node.length; i++) {
        locals[node.keyOf(node.at(i))] = i;
      }
      _checkLookupRevision(revision);
      _sectionLocals[node] = locals;
    }
    final local = ordered >= 0 ? ordered : locals![key] ?? -1;
    // Absent or filtered out of its section.
    if (local < 0 || !identical(node.at(local), item)) return -1;
    // Trees and groups have a run per section or leaf block (about 20,000
    // in a 100k-row tree): find the node's run through the run index. A
    // flat list has one run and needs no index.
    if (controller.structureIsTree || controller.group != null) {
      return _treePosition(node, local);
    }
    for (var i = 0; i < _ranges.length; i++) {
      final range = _ranges[i];
      if (range.header || range.more || !identical(range.node, node)) continue;
      if (local >= range.offset && local < range.offset + range.count) {
        debugCountScans(i + 1);
        return range.start + local - range.offset;
      }
    }
    debugCountScans(_ranges.length);
    return -1;
  }

  // Whether the first shown item is stored under the key `keyOf` gives
  // it now: one key read that observes an unannounced identity change.
  bool _identitiesHold() {
    for (final range in _ranges) {
      if (range.header || range.more || range.count == 0) continue;
      final item = range.node.at(range.offset);
      final key = controller.keyOf(item);
      return identical(controller[key], item) ||
          item == null && controller.containsKey(key);
    }
    return true;
  }

  void _checkLookupRevision(int revision) {
    if (_closed || controller.isDisposed || revision != _version) {
      throw StateError('Projection changed during identity lookup');
    }
  }

  /// Next visible object, skipping structural headers and load-more rows;
  /// `null` when there is none (or when it is a nullable [T]'s `null` item).
  T? nextItemAfter(int index) => _itemAt(_itemSlotFrom(index + 1, 1));

  /// Previous visible object, skipping structural headers and load-more
  /// rows; `null` when there is none (or when it is a nullable [T]'s `null`
  /// item).
  T? prevItemBefore(int index) => _itemAt(_itemSlotFrom(index - 1, -1));

  /// Nearest visible neighbor, preferring the following object; `null` when
  /// there is none (or when it is a nullable [T]'s `null` item).
  T? adjacentItem(String key) {
    final index = indexOfKey(key);
    if (index < 0) return null;
    final next = _itemSlotFrom(index + 1, 1);
    return _itemAt(next >= 0 ? next : _itemSlotFrom(index - 1, -1));
  }

  // The first item slot from [index] on in direction [step] (1 or -1),
  // or -1. Reads slots, not items: a nullable [T]'s null item is an item.
  int _itemSlotFrom(int index, int step) {
    for (var i = index; i >= 0 && i < _length; i += step) {
      final range = _rangeIndex(i);
      if (range >= 0 && !_ranges[range].header && !_ranges[range].more) {
        return i;
      }
    }
    return -1;
  }

  T? _itemAt(int slot) => slot < 0 ? null : getItem(slot);

  /// Toggles a section's expansion; hidden sections retain their logical state.
  /// An item in several groups of a grouped tree gets the opposite of its state
  /// in the first one ([CollectionController.setBranchExpanded] sets either).
  ///
  /// Expansion lives in the controller's sections: this and the other
  /// expansion methods go through [controller]
  /// ([CollectionController.setExpanded]), so every projection of it and
  /// its other listeners follow.
  void toggleCollapse(String groupId) {
    if (_closed || controller.isDisposed) return;
    if (controller.root.findNode(groupId) != null ||
        (controller.structureIsGroupedTree &&
            controller.containsKey(groupId))) {
      _collapse(groupId, controller.isExpanded(groupId));
    }
  }

  /// Hides descendants while preserving the section header.
  void collapse(String groupId) => _collapse(groupId, true);

  /// Reveals descendants while honoring their own expansion states.
  void expand(String groupId) => _collapse(groupId, false);
  void _collapse(String groupId, bool value) {
    if (_closed || controller.isDisposed) return;
    // The controller reports the change to every listener, this projection
    // included (see _changed).
    controller.setExpanded(groupId, expanded: !value);
  }

  // Splices [node]'s descendants out (collapsed) or in (expanded) to match
  // its current state; returns the position edits.
  List<ProjectionChange> _applyExpansion(Node<T> node) {
    final header = _headerRange(node);
    if (header < 0) {
      // Hidden under a collapsed ancestor: no visible position changes.
      _version++;
      _layoutVersion++;
      _resetKeyIndices();
      return const [];
    }
    final first = header + 1;
    final shown =
        first < _ranges.length && _ranges[first].depth > _ranges[header].depth;
    final collapsed = node.isCollapsed;
    if (collapsed == !shown) return const [];
    if (collapsed) {
      // Descendant runs follow the header and are deeper than it.
      var end = first;
      final depth = _ranges[header].depth;
      while (end < _ranges.length && _ranges[end].depth > depth) {
        end++;
      }
      return _splice(first, end, const []);
    }
    final runs = <_Range<T>>[];
    final depth = _ranges[header].depth + 1;
    if (controller.structureIsTree) {
      _appendTree(runs, node, depth, 0);
    } else {
      _appendChildren(runs, node, depth, 0);
    }
    return _splice(first, first, runs);
  }

  // Run index of [node]'s header, or -1 when it is not visible.
  int _headerRange(Node<T> node) {
    if (!_nodes.contains(node)) return -1;
    // O(runs), not items.
    for (var i = 0; i < _ranges.length; i++) {
      if (identical(_ranges[i].expandable, node)) return i;
    }
    return -1;
  }

  // Replaces runs [first]..[end] with [runs] and shifts later positions;
  // returns the position edits.
  List<ProjectionChange> _splice(int first, int end, List<_Range<T>> runs) {
    final at = first < _ranges.length ? _ranges[first].start : _length;
    var removed = 0;
    for (var i = first; i < end; i++) {
      removed += _ranges[i].count;
    }
    var inserted = 0;
    for (final run in runs) {
      run.start = at + inserted;
      inserted += run.count;
    }
    final delta = inserted - removed;
    for (var i = end; i < _ranges.length; i++) {
      _ranges[i].start += delta;
    }
    for (var i = first; i < end; i++) {
      if (_ranges[i].expandable case final node?) _nodes.remove(node);
    }
    _ranges.replaceRange(first, end, runs);
    _treeRuns = null;
    for (final run in runs) {
      if (run.expandable case final node?) _nodes.add(node);
    }
    _count = _length + delta;
    _version++;
    _layoutVersion++;
    _resetKeyIndices();
    return [
      if (removed > 0) ProjectionRemove(at, removed),
      if (inserted > 0) ProjectionInsert(at, inserted),
    ];
  }

  // Grows (+1) or shrinks (-1) item run [run] at position [at] and shifts
  // later positions. O(runs).
  void _resizeRun(int run, int at, int delta) {
    assert(at >= _ranges[run].start, 'position $at before run $run');
    _ranges[run].count += delta;
    for (var i = run + 1; i < _ranges.length; i++) {
      _ranges[i].start += delta;
    }
    _count = _length + delta;
  }

  // The run of [node]'s own items when they are visible; -2 when
  // [node]'s items are hidden; -1 when the run cannot be patched (also
  // when [node] shows no items of its own: its load-more row is not one).
  int _itemRun(Node<T> node) {
    if (node.hasParent && (!_nodes.contains(node) || node.isCollapsed)) {
      return -2;
    }
    for (var i = 0; i < _ranges.length; i++) {
      final range = _ranges[i];
      if (!range.header &&
          !range.more &&
          range.branch == null &&
          identical(range.node, node)) {
        return i;
      }
    }
    return -1;
  }

  // Applies [changes] from the controller in place; null to rebuild.
  List<ProjectionChange>? _applyControllerChanges(
    List<CollectionChange> changes,
  ) {
    if (controller.structureIsTree) {
      if (changes.every((c) => c is CollectionPagingChanged)) {
        return loadMore ? null : const [];
      }
      final edits = <ProjectionChange>[];
      for (var n = 0; n < changes.length; n++) {
        final change = changes[n];
        // A branch row the controller re-sorted among its siblings: the
        // removal and insertion of its item, with its branch kept.
        if (change case CollectionItemRemoved(
          :final nodeId,
          :final index,
          :final section,
          :final key?,
        ) when n + 1 < changes.length) {
          final node = _nodeOf(section, nodeId);
          final branch = node?.child(key);
          if (branch != null) {
            if (changes[n + 1]
                case CollectionItemInserted(
                  nodeId: final toId,
                  index: final to,
                  section: final toSection,
                )
                when identical(_nodeOf(toSection, toId), node) &&
                    to < node!.length &&
                    node.keyOf(node.at(to)) == key) {
              final edit = _moveTreeBranch(node, branch, index, to);
              if (edit == null) return null;
              edits.addAll(edit);
              n++;
              continue;
            }
          }
        }
        switch (change) {
          case CollectionRebuilt() || CollectionSectionMoved():
            return null;
          case CollectionPagingChanged():
            if (loadMore) return null;
          case CollectionExpansionChanged(:final nodeId, :final section):
            if (_nodeOf(section, nodeId) case final node?) {
              edits.addAll(_applyExpansion(node));
            }
          case CollectionItemInserted(
            :final nodeId,
            :final index,
            :final section,
          ):
            final edit = _treeItemEdit(_nodeOf(section, nodeId), index, 1);
            if (edit == null) return null;
            edits.addAll(edit);
          case CollectionItemRemoved(
            :final nodeId,
            :final index,
            :final section,
          ):
            final edit = _treeItemEdit(_nodeOf(section, nodeId), index, -1);
            if (edit == null) return null;
            edits.addAll(edit);
          case CollectionItemUpdated(
            :final nodeId,
            :final index,
            :final section,
          ):
            final node = _nodeOf(section, nodeId);
            if (node == null || index >= node.length) return null;
            final at = _treePosition(node, index);
            if (at >= 0) edits.add(ProjectionUpdate(at, 1));
        }
      }
      _version++;
      if (!changes.every(_keepsKeys)) {
        _layoutVersion++;
        _resetKeyIndices();
      }
      return edits;
    }
    final edits = <ProjectionChange>[];
    // The sections of a grouped tree whose items change.
    final trees = LinkedHashSet<Node<T>>.identity();
    for (final change in changes) {
      switch (change) {
        case CollectionRebuilt():
          return null;
        case CollectionPagingChanged():
          // Load-more rows follow loading state.
          if (loadMore) return null;
        case CollectionExpansionChanged(:final nodeId, :final section):
          final node = _nodeOf(section, nodeId);
          if (node != null) edits.addAll(_applyExpansion(node));
        case CollectionItemInserted(
          :final nodeId,
          :final index,
          :final section,
        ):
          final node = _nodeOf(section, nodeId);
          if (node == null) return null;
          if (controller.structureIsGroupedTree) {
            trees.add(node);
            continue;
          }
          final run = _itemRun(node);
          if (run == -2) continue;
          if (run < 0) return null;
          final at = _ranges[run].start + index;
          _resizeRun(run, at, 1);
          edits.add(ProjectionInsert(at, 1));
        case CollectionItemRemoved(:final nodeId, :final index, :final section):
          final node = _nodeOf(section, nodeId);
          if (node == null) return null;
          if (controller.structureIsGroupedTree) {
            trees.add(node);
            continue;
          }
          final run = _itemRun(node);
          if (run == -2) continue;
          if (run < 0) return null;
          if (_ranges[run].count <= 1) return null;
          final at = _ranges[run].start + index;
          _resizeRun(run, at, -1);
          edits.add(ProjectionRemove(at, 1));
        case CollectionSectionMoved(
          :final nodeId,
          :final from,
          :final to,
          :final section,
        ):
          final node = _nodeOf(section, nodeId);
          if (node == null) return null;
          final edit = _moveSection(node, from, to);
          if (edit == null) return null;
          edits.addAll(edit);
        case CollectionItemUpdated(:final nodeId, :final index, :final section):
          final node = _nodeOf(section, nodeId);
          if (node == null) return null;
          if (controller.structureIsGroupedTree) {
            trees.add(node);
            continue;
          }
          final run = _itemRun(node);
          if (run == -2) continue;
          if (run < 0) return null;
          edits.add(ProjectionUpdate(_ranges[run].start + index, 1));
      }
    }
    if (!trees.every(_layoutSectionTree)) return null;
    _version++;
    // Updates keep every key at its position.
    if (!changes.every(_keepsKeys)) {
      _layoutVersion++;
      _resetKeyIndices();
    }
    return trees.isEmpty ? edits : const [ProjectionReset()];
  }

  // Lays out the rows of [section] of a grouped tree again: one item that
  // comes, goes or gets another parent can move any other one there. False when
  // only a rebuild shows its rows.
  bool _layoutSectionTree(Node<T> section) {
    final first = _itemRun(section);
    if (first == -2) return true;
    if (first < 0 || section.isEmpty) return false;
    var end = first + 1;
    while (end < _ranges.length &&
        identical(_ranges[end].node, section) &&
        !_ranges[end].more) {
      end++;
    }
    final runs = <_Range<T>>[];
    _appendSectionTree(runs, section, _ranges[first].depth, 0);
    _splice(first, end, runs);
    return true;
  }

  static bool _keepsKeys(CollectionChange change) =>
      change is CollectionItemUpdated;

  // Moves the rows of section [node] (its header and everything under it)
  // from child [from] to child [to] of its parent's rows, as the
  // controller moved it; null when the rows do not match (rebuild).
  List<ProjectionChange>? _moveSection(Node<T> node, int from, int to) {
    final parent = node.parent;
    if (parent == null) return null;
    // The parent's rows: everything when it is the root, else the runs
    // after its header that are deeper than it.
    var first = 0;
    var end = _ranges.length;
    var depth = 0;
    if (parent.hasParent) {
      final header = _headerRange(parent);
      if (header < 0 || parent.isCollapsed) {
        // Hidden: no visible position changes.
        return const [];
      }
      depth = _ranges[header].depth + 1;
      first = header + 1;
      end = first;
      while (end < _ranges.length && _ranges[end].depth >= depth) {
        end++;
      }
    }
    // The run index each child's rows start at, and where they end.
    final starts = <int>[];
    for (var i = first; i < end; i++) {
      final range = _ranges[i];
      if (range.header && range.depth == depth) starts.add(i);
    }
    if (starts.length != parent.childCount ||
        from >= starts.length ||
        to >= starts.length ||
        !identical(_ranges[starts[from]].node, node)) {
      return null;
    }
    int endOf(int start) {
      var i = start + 1;
      while (i < end && _ranges[i].depth > depth) {
        i++;
      }
      return i;
    }

    final start = starts[from];
    final stop = endOf(start);
    final runs = _ranges.sublist(start, stop);
    final target = to < from ? starts[to] : endOf(starts[to]) - runs.length;
    return [
      ..._splice(start, stop, const []),
      ..._splice(target, target, runs),
    ];
  }

  // The runs of each node's own items (a section's item run; a tree
  // node's leaf runs and branch rows), as indexes into [_ranges] in item
  // order; built on the first tree update or keyed lookup after the runs
  // were replaced, so that it finds its row without a pass over every
  // run. Resizing a run keeps it.
  Map<Node<T>, List<int>>? _treeRuns;

  // The position of item [index] of node [node], or -1 when it is not
  // shown (in a collapsed section or branch). O(log runs of [node]).
  int _treePosition(Node<T> node, int index) {
    final runs = _treeRuns ??= _indexTreeRuns();
    final own = runs[node];
    if (own == null) return -1;
    // The last run starting at or before [index].
    var low = 0;
    var high = own.length;
    while (low < high) {
      final mid = (low + high) >> 1;
      if (_ranges[own[mid]].offset <= index) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    if (low == 0) return -1;
    final range = _ranges[own[low - 1]];
    return index < range.offset + range.count
        ? range.start + index - range.offset
        : -1;
  }

  Map<Node<T>, List<int>> _indexTreeRuns() {
    debugCountScans(_ranges.length);
    final runs = LinkedHashMap<Node<T>, List<int>>.identity();
    for (var i = 0; i < _ranges.length; i++) {
      final range = _ranges[i];
      if (range.header || range.more) continue;
      (runs[range.node] ??= <int>[]).add(i);
    }
    // A grouped tree shows a section's items in tree order: its runs by
    // their first item, for the search above.
    if (controller.structureIsGroupedTree) {
      for (final own in runs.values) {
        own.sort((a, b) => _ranges[a].offset - _ranges[b].offset);
      }
    }
    return runs;
  }

  // Splices one leaf item inserted ([delta] 1) at, or removed (-1) from,
  // index [index] of tree node [node] into the leaf run that holds its
  // neighbours; null when that needs a rebuild (no such run, a branch row,
  // or a run appearing or disappearing).
  List<ProjectionChange>? _treeItemEdit(Node<T>? node, int index, int delta) {
    if (node == null) return null;
    final runs = [
      for (var i = 0; i < _ranges.length; i++)
        if (!_ranges[i].header &&
            !_ranges[i].more &&
            identical(_ranges[i].node, node))
          i,
    ];
    if (runs.isEmpty) {
      // Hidden under a collapsed branch, unless the node was empty before.
      return delta > 0 && node.length == 1 ? null : const [];
    }
    int? target;
    for (final run in runs) {
      final range = _ranges[run];
      if (range.branch != null) continue;
      final end = range.offset + range.count;
      if (index >= range.offset && index < end) {
        target = run;
        break;
      }
      // An insertion right after a run of leaves extends it.
      if (delta > 0 && index == end) target = run;
    }
    if (target == null) {
      return delta > 0 ? _insertLeaf(node, index, runs) : null;
    }
    // The branch that lost its last item is a leaf now.
    if (node.isEmpty) return null;
    final range = _ranges[target];
    for (final run in runs) {
      if (run > target) _ranges[run].offset += delta;
    }
    if (delta < 0 && range.count <= 1) {
      return _splice(target, target + 1, const []);
    }
    final at = range.start + index - range.offset;
    _resizeRun(target, at, delta);
    return [
      if (delta > 0) ProjectionInsert(at, 1) else ProjectionRemove(at, 1),
    ];
  }

  // Shows item [index] of tree node [node], a leaf between branches, in a run
  // of its own among the [runs] of the node; null when it is a branch.
  List<ProjectionChange>? _insertLeaf(Node<T> node, int index, List<int> runs) {
    if (index >= node.length ||
        node.child(node.keyOf(node.at(index))) != null) {
      return null;
    }
    final after = runs.where((run) => _ranges[run].offset >= index);
    final depth = _ranges[runs.last].depth;
    var at = after.firstOrNull ?? runs.last + 1;
    if (after.isEmpty) {
      // Below the rows of the last branch.
      while (at < _ranges.length && _ranges[at].depth > depth) {
        at++;
      }
    }
    for (final run in after) {
      _ranges[run].offset++;
    }
    return _splice(at, at, [
      _Range(
        node: node,
        start: 0,
        depth: depth,
        count: 1,
        header: false,
        offset: index,
      ),
    ]);
  }

  // Rows a branch move reports one by one ([ProjectionRemove] and
  // [ProjectionInsert] of one row each, which a reader takes as moves
  // that keep each row); a larger subtree is reported as one removal and
  // one insertion.
  static const _maxMovedRows = 128;

  // Moves the rows of [branch]'s item (its row and every row under it)
  // from item [from] to item [to] of tree node [node], as the controller
  // re-sorted it among its siblings; null when the runs do not match
  // (rebuild). O(runs), like a leaf's edit.
  List<ProjectionChange>? _moveTreeBranch(
    Node<T> node,
    Node<T> branch,
    int from,
    int to,
  ) {
    final ranges = _ranges;
    var first = -1;
    var shown = false;
    for (var i = 0; i < ranges.length; i++) {
      final range = ranges[i];
      if (range.header || range.more || !identical(range.node, node)) continue;
      shown = true;
      if (identical(range.branch, branch)) {
        first = i;
        break;
      }
    }
    // Hidden under a collapsed branch: no row moves.
    if (first < 0) return shown ? null : const [];
    final depth = ranges[first].depth;
    if (ranges[first].offset != from) return null;
    var end = first + 1;
    while (end < ranges.length && ranges[end].depth > depth) {
      end++;
    }
    final rowFrom = ranges[first].start;
    final count = (end < ranges.length ? ranges[end].start : _count) - rowFrom;
    bool ownRun(_Range<T> range) =>
        !range.header &&
        !range.more &&
        range.branch == null &&
        identical(range.node, node);
    bool own(_Range<T> range) =>
        !range.header && !range.more && identical(range.node, node);

    // Take the block out; the item's later siblings move up by one.
    final block = ranges.sublist(first, end);
    ranges.removeRange(first, end);
    for (var i = first; i < ranges.length; i++) {
      final range = ranges[i];
      range.start -= count;
      if (own(range) && range.offset > from) range.offset--;
    }
    // The leaves on both sides of it join, as a rebuild runs them.
    if (first > 0 &&
        first < ranges.length &&
        ownRun(ranges[first - 1]) &&
        ownRun(ranges[first])) {
      ranges[first - 1].count += ranges[first].count;
      ranges.removeAt(first);
    }

    // Put it back before the row of item [to] (its later siblings move
    // down by one), splitting the leaf run that holds that place.
    var at = -1;
    var last = -1;
    for (var i = 0; i < ranges.length; i++) {
      final range = ranges[i];
      if (!own(range)) continue;
      if (range.offset >= to) {
        at = i;
        break;
      }
      last = i;
      if (range.branch == null && to < range.offset + range.count) {
        final split = _Range<T>(
          node: node,
          start: range.start + to - range.offset,
          depth: range.depth,
          count: range.offset + range.count - to,
          header: false,
          offset: to,
        );
        range.count = to - range.offset;
        ranges.insert(i + 1, split);
        at = i + 1;
        break;
      }
    }
    if (at < 0) {
      if (last < 0) {
        // Its siblings show no rows: it goes back where it was.
        at = first;
      } else {
        // After the last sibling's rows, before the node's load-more row.
        at = last + 1;
        while (at < ranges.length && ranges[at].depth > depth) {
          at++;
        }
      }
    }
    for (var i = at; i < ranges.length; i++) {
      final range = ranges[i];
      if (own(range) && range.offset >= to) range.offset++;
    }
    final rowTo = at < ranges.length ? ranges[at].start : _count - count;
    for (final range in block) {
      range.start += rowTo - rowFrom;
    }
    block.first.offset = to;
    for (var i = at; i < ranges.length; i++) {
      ranges[i].start += count;
    }
    ranges.insertAll(at, block);
    _treeRuns = null;
    if (rowTo == rowFrom) return const [];
    if (count > _maxMovedRows) {
      return [ProjectionRemove(rowFrom, count), ProjectionInsert(rowTo, count)];
    }
    // One row at a time, in an order where each comes back at its final
    // place: from the last row down when the block moves down, from the
    // first up when it moves up.
    return [
      if (rowTo > rowFrom)
        for (var i = count - 1; i >= 0; i--) ...[
          ProjectionRemove(rowFrom + i, 1),
          ProjectionInsert(rowTo + i, 1),
        ]
      else
        for (var i = 0; i < count; i++) ...[
          ProjectionRemove(rowFrom + i, 1),
          ProjectionInsert(rowTo + i, 1),
        ],
    ];
  }

  Node<T>? _section(String id) =>
      id == controller.root.id ? controller.root : controller.root.findNode(id);

  // The node a change happened in: the [section] the controller named, by
  // identity (ids can repeat), else the one with [id].
  Node<T>? _nodeOf(Node<Object?>? section, String id) =>
      section is Node<T> ? section : _section(id);

  void _resetKeyIndices() {
    _runSlotIds = null;
    _itemRuns.clear();
    _keyIndices.clear();
    _sectionKeyIndices.clear();
    _sectionLocals.clear();
    _keyIndicesReady = false;
  }

  /// Collapses sections at or beyond a depth ([GroupInfo.depth], zero for
  /// top-level sections) and expands the shallower ones.
  void collapseToLevel(int level) {
    if (_closed || controller.isDisposed) return;
    controller.collapseToLevel(level);
  }

  /// Expands any collapsed ancestor sections or tree branches enclosing [key]
  /// and returns its visible slot index, or -1 if absent or filtered out.
  int revealKey(String key) {
    if (_closed || controller.isDisposed) return -1;
    controller.expandToKey(key);
    return indexOfKey(key);
  }

  /// Expands every section.
  void expandAll() {
    if (_closed || controller.isDisposed) return;
    controller.setAllExpanded(expanded: true);
  }

  /// Collapses every section.
  void collapseAll() {
    if (_closed || controller.isDisposed) return;
    controller.setAllExpanded(expanded: false);
  }

  /// Collapses matching structural sections.
  void collapseWhere(bool Function(GroupInfo<T> info) predicate) =>
      _where(predicate, collapse: true);

  /// Expands matching structural sections.
  void expandWhere(bool Function(GroupInfo<T> info) predicate) =>
      _where(predicate, collapse: false);
  void _where(
    bool Function(GroupInfo<T> info) predicate, {
    required bool collapse,
  }) {
    if (_closed || controller.isDisposed) return;
    final matching = [
      for (final node in controller.root.descendants())
        if (node.hasParent && predicate(_infoOf(node, node.depth - 1))) node.id,
    ];
    controller.batch(() {
      for (final id in matching) {
        controller.setExpanded(id, expanded: !collapse);
      }
    });
  }

  /// Refreshes after caller-owned tree changes without copying domain objects.
  ///
  /// Called while the controller reports a change this projection has not
  /// handled yet (from another of its listeners), the rebuild happens when
  /// that change reaches the projection, instead of the change's edits.
  void rebuild() {
    if (_closed) return;
    if (_midDispatch) {
      _rebuildPending = true;
      return;
    }
    _rebuild();
    notifyChanged();
  }

  // A [rebuild] asked for while the controller's change was pending.
  bool _rebuildPending = false;

  // Aggregate definitions changed: header values change, so re-read.
  void _aggregationsChanged() {
    if (_closed) return;
    if (_midDispatch) {
      _rebuildPending = true;
      return;
    }
    _rebuild();
    notifyChanged();
  }

  /// Applies any in-progress change from [controller] that has not yet been
  /// delivered to this projection.
  ///
  /// Ensures readers notified before this projection see positions matching
  /// [controller]'s latest items. Does nothing when already caught up or while
  /// a [CollectionController.batch] is open. Runs in O(1) when already current.
  void catchUp() {
    if (_closed ||
        controller.changeSerial == _handledSerial ||
        controller.hasPendingChanges) {
      return;
    }
    if (controller.changes.isEmpty) {
      // Configured changes ([CollectionController.configure]): applied
      // quietly, as any read applies them.
      _follow();
      return;
    }
    final serial = controller.changeSerial;
    final changes = controller.changes;
    _changed();
    _caughtUp = (serial, changes);
  }

  // Applies the controller's configured changes
  // ([CollectionController.configure]) this projection has not applied,
  // telling no one: they were made where nothing may be told (a widget's
  // settings handed over as it builds), and readers compare [version].
  // Every read calls it; O(1) when there is nothing to apply. A change the
  // controller is telling, or holds in a batch, reaches the projection
  // through its notification instead.
  void _follow() {
    if (_closed ||
        controller.changeSerial == _handledSerial ||
        controller.hasPendingChanges ||
        controller.changes.isNotEmpty) {
      return;
    }
    _step(controller.changesSince(_handledSerial));
  }

  // The [version] before the latest step (a change applied, a rebuild):
  // [changes] lead from it to [version].
  int _stepFrom = 0;

  /// How the positions changed since [version] (a reader's last one): an
  /// empty list when they did not, [changes] when [version] is the one
  /// before the latest step, `null` when the reader is further behind and
  /// reads every position again (as after a [ProjectionReset]).
  ///
  /// A reader that is not told of configured changes reads it as it builds
  /// (with [version]); a listener reads it as it is told.
  List<ProjectionChange>? changesSince(int version) {
    if (version == this.version) return const [];
    return version == _stepFrom ? _changes : null;
  }

  // Applies the controller changes since [_handledSerial] ([changes]
  // null: read everything again).
  void _step(List<CollectionChange>? changes) {
    _stepFrom = _version;
    _handledSerial = controller.changeSerial;
    if (_rebuildPending || changes == null) {
      _rebuild();
      return;
    }
    if (changes.isEmpty) {
      // Selection or loading state only: positions are unchanged.
      _changes = const [];
      return;
    }
    final edits = _applyControllerChanges(changes);
    if (edits == null) {
      final expansionOnly =
          changes.isNotEmpty &&
          changes.every(
            (c) =>
                c is CollectionExpansionChanged ||
                c is CollectionPagingChanged ||
                (c is CollectionRebuilt &&
                    c.cause == CollectionRebuildCause.expansion),
          );
      _rebuild(keepTallies: expansionOnly);
    } else {
      // A section the changes added or removed may group the rows or
      // stop grouping them.
      _readShape();
      _followTallies(changes);
      _changes = edits.isEmpty
          ? const []
          : List<ProjectionChange>.unmodifiable(edits);
    }
  }

  // The controller's change serial and changes [catchUp] applied before
  // their notification reached the projection.
  (int, List<CollectionChange>)? _caughtUp;

  void _changed() {
    if (_closed) return;
    if (_caughtUp case (final serial, final changes)?) {
      _caughtUp = null;
      // The change [catchUp] applied already.
      if (serial == controller.changeSerial &&
          identical(changes, controller.changes)) {
        return;
      }
    }
    // The configured changes this projection has not applied come first
    // ([CollectionController.changesSince]).
    final before = _version;
    _step(controller.changesSince(_handledSerial));
    if (_version != before) notifyChanged();
  }

  void _rebuild({bool keepTallies = false}) {
    _stepFrom = _version;
    // The structure read now holds every change made so far.
    _handledSerial = controller.changeSerial;
    _ranges.clear();
    _treeRuns = null;
    _nodes.clear();
    if (!keepTallies) _tallies.clear();
    _resetKeyIndices();
    _rebuildPending = false;
    if (controller.structureIsTree) {
      _appendTree(_ranges, controller.root, 0, 0);
    } else {
      _appendChildren(_ranges, controller.root, 0, 0);
    }
    _count = _ranges.isEmpty ? 0 : _ranges.last.start + _ranges.last.count;
    _lastRun = 0;
    for (final range in _ranges) {
      if (range.expandable case final node?) _nodes.add(node);
    }
    _readShape();
    _changes = const [ProjectionReset()];
    _version++;
    _layoutVersion++;
  }

  // Appends the visible rows of an item tree under [node] (its items in
  // order, each expanded branch followed by its own rows) starting at
  // position [start], with depth [depth]. The controller already filtered
  // the tree (keeping ancestors of matches), so items are not re-filtered.
  void _appendTree(List<_Range<T>> out, Node<T> node, int depth, int start) {
    var position = start;
    final frames = <({Node<T> node, int depth, int index})>[];
    var current = (node: node, depth: depth, index: 0);
    var runStart = 0;
    void flush(int end) {
      if (end <= runStart) return;
      out.add(
        _Range(
          node: current.node,
          start: position,
          depth: current.depth,
          count: end - runStart,
          header: false,
          offset: runStart,
        ),
      );
      position += end - runStart;
    }

    void more(Node<T> section, int depth) {
      if (!_wantsMore(section)) return;
      out.add(
        _Range(
          node: section,
          start: position++,
          depth: depth,
          count: 1,
          header: false,
          more: true,
        ),
      );
    }

    while (true) {
      final items = current.node;
      var index = current.index;
      Node<T>? branch;
      if (!items.hasChildren) {
        index = items.length;
      } else {
        for (; index < items.length; index++) {
          branch = items.child(items.keyOf(items.at(index)));
          if (branch != null) break;
        }
      }
      flush(index);
      if (branch == null) {
        // The section's rows are done: its load-more row closes it.
        more(current.node, current.depth);
        if (frames.isEmpty) break;
        current = frames.removeLast();
        runStart = current.index;
        continue;
      }
      out.add(
        _Range(
          node: items,
          start: position++,
          depth: current.depth,
          count: 1,
          header: false,
          offset: index,
          branch: branch,
        ),
      );
      final resume = (node: items, depth: current.depth, index: index + 1);
      if (branch.isExpanded && branch.isNotEmpty) {
        frames.add(resume);
        current = (node: branch, depth: current.depth + 1, index: 0);
        runStart = 0;
      } else {
        if (branch.isExpanded) more(branch, current.depth + 1);
        current = resume;
        runStart = index + 1;
      }
    }
  }

  // Appends the rows of [section]'s items in a grouped tree
  // ([CollectionController.isGroupedTree]) at position [start], with
  // depth [depth]; returns the position after them.
  int _appendSectionTree(
    List<_Range<T>> out,
    Node<T> section,
    int depth,
    int start,
  ) {
    var position = start;
    _Range<T>? last;
    controller.visitSectionTree(section, (i, tree, {isOpen}) {
      final run = last;
      if (isOpen == null &&
          run != null &&
          !run.treeBranch &&
          run.tree == tree &&
          run.offset + run.count == i) {
        run.count++;
      } else {
        out.add(
          last = _Range(
            node: section,
            start: position,
            depth: depth,
            count: 1,
            header: false,
            offset: i,
            tree: tree,
            treeBranch: isOpen != null,
            treeOpen: isOpen ?? false,
          ),
        );
      }
      position++;
    });
    return position;
  }

  // Appends the visible runs under [node] (its child sections, then its
  // items; not [node]'s own header) starting at position [start], with
  // depth [depth].
  void _appendChildren(
    List<_Range<T>> out,
    Node<T> node,
    int depth,
    int start,
  ) => _appendFrames(out, [
    if (_wantsMore(node)) (node: node, depth: depth, kind: 2),
    (node: node, depth: depth, kind: 1),
    if (node.hasChildren)
      for (final child in node.children.toList(growable: false).reversed)
        (node: child, depth: depth, kind: 0),
  ], start);

  // Appends the runs of [stack]'s frames (popped from the end) starting
  // at position [start].
  void _appendFrames(
    List<_Range<T>> out,
    List<({Node<T> node, int depth, int kind})> stack,
    int start,
  ) {
    var position = start;
    // Frame kinds: 0 header (and its content), 1 items, 2 load-more row.
    while (stack.isNotEmpty) {
      final frame = stack.removeLast();
      final current = frame.node;
      if (frame.kind == 2) {
        out.add(
          _Range(
            node: current,
            start: position++,
            depth: frame.depth,
            count: 1,
            header: false,
            more: true,
          ),
        );
        continue;
      }
      if (frame.kind == 1) {
        if (controller.structureIsGroupedTree) {
          position = _appendSectionTree(out, current, frame.depth, position);
          continue;
        }
        // The controller builds sections from filtered items already.
        final count = current.length;
        if (count > 0) {
          out.add(
            _Range(
              node: current,
              start: position,
              depth: frame.depth,
              count: count,
              header: false,
            ),
          );
          position += count;
        }
        continue;
      }
      out.add(
        _Range(
          node: current,
          start: position++,
          depth: frame.depth,
          count: 1,
          header: true,
        ),
      );
      if (current.isCollapsed) continue;
      final childDepth = frame.depth + 1;
      if (_wantsMore(current)) {
        stack.add((node: current, depth: childDepth, kind: 2));
      }
      stack.add((node: current, depth: childDepth, kind: 1));
      if (current.hasChildren) {
        final kids = current.children.toList(growable: false);
        for (var i = kids.length - 1; i >= 0; i--) {
          stack.add((node: kids[i], depth: childDepth, kind: 0));
        }
      }
    }
  }

  /// Whether canonical ownership has ended.
  @override
  bool get isDisposed => _closed;

  @override
  void addChangeListener(ChangeListener listener) {
    if (_closed) throw StateError('Owner has been disposed');
    super.addChangeListener(listener);
  }

  /// Permanently closes this projection via [close], detaches from borrowed
  /// [controller] and [aggregations], and releases all cached runs and indices.
  ///
  /// Borrowed [controller] and [aggregations] remain open for their owners.
  /// Idempotent when called more than once; after disposal this projection
  /// reports zero slots and rejects new listener registrations.
  @override
  void dispose() {
    if (_closed) return;
    _closed = true;
    controller.removeChangeListener(_changed);
    aggregations?.removeChangeListener(_aggregationsChanged);
    // A reader that still holds it reads no rows, and its version says so.
    _release();
    _stepFrom = _version;
    _changes = const [ProjectionReset()];
    _version++;
    _layoutVersion++;
    super.dispose();
    close();
  }
}
