// Random edits, alone and in batches, in every shape of a collection, also
// after its query was evaluated again, after it became a tree or a list, and
// while sections are declared and are no longer.
// After each one the controller is what a new controller with the same items
// is, and a copy kept only from the reported changes is the same too.

import 'dart:async';
import 'dart:math' as math;

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

import '_fuzz/fuzz_seeds.dart';

typedef _R = ({
  String id,
  String? parent,
  String? team,
  String size,
  List<String> tags,
  List<String> labels,
  int? n,
});

/// How the items are arranged: the grouping levels, outermost first (tags and
/// labels hold several values per item), of a list or of an item tree.
const _shapes = <({List<String> levels, bool isTree})>[
  (levels: [], isTree: false),
  (levels: ['team'], isTree: false),
  (levels: ['team', 'size'], isTree: false),
  (levels: ['team', 'size', 'parity'], isTree: false),
  (levels: ['tags'], isTree: false),
  (levels: ['team', 'tags'], isTree: false),
  (levels: ['tags', 'team'], isTree: false),
  (levels: ['tags', 'labels'], isTree: false),
  (levels: [], isTree: true),
  (levels: ['team'], isTree: true),
  (levels: ['team', 'size'], isTree: true),
  (levels: ['tags'], isTree: true),
];

/// What makes two controllers alike but for their items. [readsAnew] and
/// [nests] change while a controller lives.
final class _SetUp {
  _SetUp(math.Random random, int seed)
    : levels = _shapes[seed % _shapes.length].levels,
      nests = _shapes[seed % _shapes.length].isTree,
      sorted = random.nextBool(),
      descending = random.nextBool(),
      sortedLevels = [for (var i = 0; i < 3; i++) random.nextInt(3) == 0],
      expanded = random.nextBool(),
      loadMore = random.nextBool() {
    declared = !nests && isGrouped && random.nextInt(4) == 0;
    changesTree = !declared && random.nextInt(3) == 0;
    canNest = nests || changesTree;
  }

  final List<String> levels;
  final bool sorted;
  final bool descending;
  final List<bool> sortedLevels;
  final bool expanded;
  final bool loadMore;
  late final bool declared;

  /// Whether a list becomes a tree or a tree a list.
  late final bool changesTree;
  late final bool canNest;

  /// Whether the items lie below their parents.
  bool nests;

  /// Whether the closures of the query answer differently now.
  bool readsAnew = false;

  bool get isGrouped => levels.isNotEmpty;

  /// Whether the structure is the item tree itself.
  bool get isTree => nests && !isGrouped;
  bool get isGroupedTree => nests && isGrouped;

  String? Function(_R r)? get parentKeyOf => nests ? (r) => r.parent : null;

  int? number(_R r) => readsAnew && r.n != null ? 7 - r.n! : r.n;

  String? team(_R r) => readsAnew && r.team == 't1' ? 't5' : r.team;

  List<String> tags(_R r) => readsAnew ? r.tags.reversed.toList() : r.tags;

  // Few values, so that many groups tie.
  SortOption<V, dynamic>? _sortOf<V extends String?>(int level) =>
      sortedLevels[level] && !declared
      ? ValueSortOption<V, int>(
          id: 'group',
          sortIdentifier: (value) => value!.codeUnits.last ~/ 2,
        )
      : null;

  GroupOption<_R, dynamic> _group(int level, String name) => switch (name) {
    // Some items have no team: they stay above the teams.
    'team' => GroupOption<_R, String?>(
      id: name,
      order: level,
      valueBuilder: team,
      sortOption: _sortOf(level),
    ),
    'size' || 'parity' => GroupOption<_R, String>(
      id: name,
      order: level,
      valueBuilder: (r) => name == 'size' ? r.size : '${(number(r) ?? 0) % 2}',
      sortOption: _sortOf(level),
    ),
    _ => GroupOption<_R, String>.multi(
      id: name,
      order: level,
      valuesBuilder: (r) => name == 'tags' ? tags(r) : r.labels,
      sortOption: _sortOf(level),
    ),
  };

  GroupManager<_R> groups() => GroupManager<_R>(
    options: [
      for (final (level, name) in levels.indexed) _group(level, name),
    ],
  );

  @override
  String toString() =>
      '${nests ? 'tree ' : ''}$levels, sorted: $sorted, '
      'descending: $descending, sorted levels: $sortedLevels, '
      'declared: $declared, expanded: $expanded, load more: $loadMore, '
      'reads anew: $readsAnew';
}

/// A controller and what is shown of it.
final class _Collection {
  _Collection(this.setUp, {Set<int> hidden = const {}})
    : _group = setUp.groups(),
      _sort = SortManager<_R>(
        options: [
          if (setUp.sorted)
            ValueSortOption<_R, int>(
              id: 'n',
              sortIdentifier: setUp.number,
              sortOrder: setUp.descending
                  ? SortOrder.descending
                  : SortOrder.ascending,
            ),
        ],
      ),
      _filter = FilterManager<_R>(
        filters: [
          Filter<_R, int>(
            id: 'hide',
            test: (r, v) => (setUp.number(r) ?? 0) % 5 != v,
          ),
        ],
      ),
      _aggregations = AggregationManager<_R>(
        aggregations: [
          Aggregation.count<_R>(id: 'count'),
          Aggregation.sum<_R>(id: 'sum', valueGetter: (r) => r.n),
          Aggregation.min<_R, num>(id: 'min', valueGetter: (r) => r.n),
          Aggregation.max<_R, num>(id: 'max', valueGetter: (r) => r.n),
          Aggregation.first<_R, String>(id: 'first', valueGetter: (r) => r.id),
          Aggregation.last<_R, String>(id: 'last', valueGetter: (r) => r.id),
        ],
      ) {
    hidden.forEach(hide.add);
    controller = CollectionController<_R>(
      keyOf: (r) => r.id,
      parentKeyOf: setUp.parentKeyOf,
      treeInGroups: true,
      initiallyExpanded: setUp.expanded,
      group: _group,
      sort: _sort,
      filter: _filter,
    );
    projection = CollectionProjection<_R>(
      controller: controller,
      aggregations: _aggregations,
      loadMore: setUp.loadMore,
    );
  }

  final _SetUp setUp;
  final GroupManager<_R> _group;
  final SortManager<_R> _sort;
  final FilterManager<_R> _filter;
  final AggregationManager<_R> _aggregations;
  late final CollectionController<_R> controller;
  late final CollectionProjection<_R> projection;

  Filter<_R, dynamic> get hide => _filter['hide']!;

  void dispose() {
    projection.dispose();
    controller.dispose();
    _aggregations.dispose();
    _group.dispose();
    _sort.dispose();
    _filter.dispose();
  }

  /// The sections with their items, open (+) or closed (-). The order of the
  /// branches of a tree shows nowhere, so they go by id.
  String describeSections() {
    String describe(Node<_R> node) {
      final children = [for (final child in node.children) describe(child)];
      if (setUp.isTree) children.sort();
      return '${node.id}${node.isCollapsed ? '-' : '+'}'
          '[${[for (final r in node) r.id].join(',')}](${children.join(' ')})';
    }

    return describe(controller.root);
  }

  String describeRows() {
    String describe(int slot) {
      if (projection.isHeader(slot)) {
        final header = projection.headerAt(slot)!;
        final aggregates = projection.aggregatesAt(slot)?.toMap();
        return '${header.groupId}:${header.value} '
            '${header.itemCount}/${header.totalCount} $aggregates';
      }
      final id = projection.slotIdAt(slot);
      final row = projection.treeAt(slot);
      return row == null
          ? id
          : '$id@${row.depth} branch: ${row.isBranch}, open: ${row.isExpanded}';
    }

    return [
      for (var i = 0; i < projection.totalSlots; i++) describe(i),
      projection.totalAggregates!.toMap(),
      projection.uniqueItemCount,
      projection.itemSlotCount,
    ].join('\n');
  }

  /// Where each of [items] is found.
  String describePlaces(Iterable<_R> items) => [
    for (final id in _idsOf(items))
      [
        id,
        controller.sectionIdOf(id),
        controller.sectionOf(id)?.id,
        controller.sectionIndexOf(id),
        controller.sourceIndexOf(id),
        if (!setUp.isGroupedTree) projection.indexOfKey(id) >= 0,
      ],
  ].join('\n');
}

/// The items and children of each section, kept only from the changes that the
/// controller reports.
final class _SectionsCopy {
  _SectionsCopy(this.controller) {
    _reset();
    controller.addChangeListener(_follow);
  }

  final CollectionController<_R> controller;
  final _items = <String, List<String>>{};
  final _children = <String, List<String>>{};

  void _reset() {
    _items.clear();
    _children.clear();
    void read(Node<_R> node) {
      _items[node.id] = [for (final r in node) r.id];
      _children[node.id] = [for (final child in node.children) child.id];
      node.children.forEach(read);
    }

    read(controller.root);
  }

  void _follow() {
    for (final change in controller.changes) {
      switch (change) {
        case CollectionRebuilt():
          return _reset();
        case CollectionItemInserted(:final nodeId, :final index, :final entry):
          _items[nodeId]!.insert(index, (entry!.$1! as _R).id);
        case CollectionItemRemoved(:final nodeId, :final index, :final key):
          expect(_items[nodeId]!.removeAt(index), key, reason: '$change');
        case CollectionItemUpdated(
          :final nodeId,
          :final index,
          :final replacement,
        ):
          expect(
            _items[nodeId]![index],
            (replacement!.$2! as _R).id,
            reason: '$change',
          );
        case CollectionSectionMoved(:final nodeId, :final from, :final to):
          final siblings = _children.values.firstWhere(
            (children) => children.contains(nodeId),
          );
          expect(siblings.removeAt(from), nodeId, reason: '$change');
          siblings.insert(to, nodeId);
        case CollectionPagingChanged() || CollectionExpansionChanged():
          break;
      }
    }
  }

  String describe([String id = 'root']) =>
      '$id[${_items[id]!.join(',')}]'
      '(${_children[id]!.map(describe).join(' ')})';

  /// The same of the controller itself.
  static String describeOf(Node<_R> node) =>
      '${node.id}[${[for (final r in node) r.id].join(',')}]'
      '(${node.children.map(describeOf).join(' ')})';
}

/// The slot ids, kept only from the changes that the projection reports.
final class _SlotsCopy {
  _SlotsCopy(this.projection) : slots = [...projection.slotIds()] {
    projection.addChangeListener(_follow);
  }

  final CollectionProjection<_R> projection;
  List<String> slots;

  void _follow() {
    final changes = projection.changes;
    for (final (n, change) in changes.indexed) {
      switch (change) {
        case ProjectionReset():
          slots = [...projection.slotIds()];
        case ProjectionInsert(:final index, :final count):
          slots.insertAll(index, [
            for (var i = index; i < index + count; i++)
              _slotAfter(changes.skip(n + 1), i),
          ]);
        case ProjectionRemove(:final index, :final count):
          slots.removeRange(index, index + count);
        case ProjectionUpdate(:final index, :final count):
          for (var i = index; i < index + count; i++) {
            slots[i] = _slotAfter(changes.skip(n + 1), i);
          }
      }
    }
  }

  // The slot at [position], where the [later] changes leave it.
  String _slotAfter(Iterable<ProjectionChange> later, int position) {
    var at = position;
    for (final change in later) {
      switch (change) {
        case ProjectionInsert(:final index, :final count):
          if (index <= at) at += count;
        case ProjectionRemove(:final index, :final count):
          if (index <= at && at < index + count) return '(removed later)';
          if (index <= at) at -= count;
        case ProjectionReset() || ProjectionUpdate():
          break;
      }
    }
    return projection.slotIdAt(at);
  }
}

Set<String> _idsOf(Iterable<_R> items) => {for (final r in items) r.id};

/// Whether some item of [items] is its own ancestor.
bool _hasCycle(Iterable<_R> items) {
  final parents = {for (final r in items) r.id: r.parent};
  return parents.keys.any((id) {
    var steps = 0;
    for (var at = parents[id]; at != null; at = parents[at]) {
      if (steps++ > parents.length) return true;
    }
    return false;
  });
}

/// Makes random items and random edits of them.
final class _Source {
  _Source(this.random);

  final math.Random random;
  int created = 0;

  List<String> _some(List<String> values, int oneIn) => [
    for (final value in [...values]..shuffle(random))
      if (random.nextInt(oneIn) == 0) value,
  ];

  _R _item(String id, List<_R> items) => (
    id: id,
    // Mostly a stored item; sometimes a root, or one that waits for its parent.
    parent: switch (random.nextInt(6)) {
      < 3 when items.isNotEmpty => items[random.nextInt(items.length)].id,
      3 => 'k${created + random.nextInt(4)}',
      _ => null,
    },
    team: random.nextInt(8) == 0 ? null : 't${random.nextInt(4)}',
    size: 's${random.nextInt(3)}',
    tags: _some(['w', 'x', 'y', 'z'], 3),
    labels: _some(['a', 'b', 'c'], 2),
    n: random.nextInt(9) == 0 ? null : random.nextInt(8),
  );

  _R create(List<_R> items) => _item('k${created++}', items);

  _R _edited(_R r, List<_R> items) {
    final to = _item(r.id, items);
    E either<E>(E a, E b) => random.nextBool() ? a : b;
    return (
      id: r.id,
      parent: either(r.parent, to.parent),
      team: either(r.team, to.team),
      size: either(r.size, to.size),
      tags: either(r.tags, to.tags),
      labels: either(r.labels, to.labels),
      n: either(r.n, to.n),
    );
  }

  /// One edit of [items]: its name, the items it leaves, and how to do it.
  (String, List<_R>, void Function(CollectionController<_R>)) edit(
    List<_R> items,
  ) {
    final many = 1 + random.nextInt(random.nextInt(6) == 0 ? 20 : 4);
    final some = ([...items]..shuffle(random)).take(many).toList();
    final batch = [for (var i = 0; i < many; i++) create(items)];
    List<_R> without(Iterable<_R> gone) {
      final ids = _idsOf(gone);
      return [
        for (final r in items)
          if (!ids.contains(r.id)) r,
      ];
    }

    List<_R> replaced(Iterable<_R> updates, [Iterable<_R>? base]) {
      final byId = {for (final r in updates) r.id: r};
      return [for (final r in base ?? items) byId[r.id] ?? r];
    }

    switch (random.nextInt(items.isEmpty ? 4 : 15)) {
      case 0:
        return ('add', [...items, batch.first], (c) => c.add(batch.first));
      case 1:
        return ('addAll', [...items, ...batch], (c) => c.addAll(batch));
      case 2:
        return ('prependAll', [...batch, ...items], (c) => c.prependAll(batch));
      case 3:
        final at = random.nextInt(items.length + 1);
        return (
          'insert at $at',
          [...items]..insert(at, batch.first),
          (c) => c.insert(at, batch.first),
        );
      case 4:
        final gone = some.first;
        return ('remove $gone', without([gone]), (c) => c.remove(gone.id));
      case 5:
        return ('removeAll', without(some), (c) => c.removeAll(_idsOf(some)));
      case 6:
        final from = random.nextInt(items.length);
        final to = random.nextInt(items.length);
        final moved = [...items];
        moved.insert(to, moved.removeAt(from));
        return ('move $from to $to', moved, (c) => c.move(from, to));
      case 7:
        final update = _edited(some.first, items);
        return (
          'update ${some.first} to $update',
          replaced([update]),
          (c) => c.update(update.id, (_) => update),
        );
      case 8:
        final update = _edited(some.first, items);
        return (
          'upsert ${some.first} to $update',
          replaced([update]),
          (c) => c.upsert(update),
        );
      case 9:
        final ids = _idsOf(some);
        return (
          'removeWhere',
          without(some),
          (c) => c.removeWhere((r) => ids.contains(r.id)),
        );
      case 10:
        final updates = [for (final r in some) _edited(r, items)];
        return (
          'upsertAll $updates and $batch',
          [...replaced(updates), ...batch],
          (c) => c.upsertAll([...updates, ...batch]),
        );
      case 11 || 12:
        // Mostly rows that are the same, elsewhere.
        final updates = [
          for (final r in some)
            if (random.nextInt(4) == 0) _edited(r, items),
        ];
        final next = random.nextInt(4) == 0
            ? without([some.first])
            : replaced(updates);
        for (var i = 0; i < many && next.isNotEmpty; i++) {
          final item = next.removeAt(random.nextInt(next.length));
          next.insert(random.nextInt(next.length + 1), item);
        }
        if (random.nextInt(4) == 0) {
          next.insert(random.nextInt(next.length + 1), batch.first);
        }
        return (
          'snapshot ${[for (final r in next) r.id]} with $updates',
          next,
          (c) {
            final snapshots = StreamController<List<_R>>(sync: true);
            (Object, StackTrace)? thrown;
            runZonedGuarded(() {
              c.bindStream(snapshots.stream);
              snapshots.add(next);
            }, (error, stack) => thrown = (error, stack));
            c.unbindStreams();
            unawaited(snapshots.close());
            if (thrown case (final error, final stack)) {
              Error.throwWithStackTrace(error, stack);
            }
          },
        );
      default:
        final gone = some.take(many ~/ 2).toList();
        final updates = [
          for (final r in some.skip(gone.length)) _edited(r, items),
        ];
        return (
          'applyDiff - ${_idsOf(gone)} ~ $updates + $batch',
          [...replaced(updates, without(gone)), ...batch],
          (c) => c.applyDiff(
            removals: _idsOf(gone),
            upserts: [...updates, ...batch],
          ),
        );
    }
  }
}

void _randomEdits(int seed) {
  final random = math.Random(seed);
  final setUp = _SetUp(random, seed);
  final source = _Source(random);
  var items = <_R>[];
  if (random.nextInt(3) > 0) {
    for (var i = 0; i < 30; i++) {
      final item = source.create(items);
      if (!_hasCycle([...items, item])) items.add(item);
    }
  }
  final collection = _Collection(setUp);
  final (controller, projection) = (
    collection.controller..addAll(items),
    collection.projection,
  );
  // Sections that stay without items: one that has some, one that has none.
  final declared = <SectionDeclaration>[
    if (setUp.declared)
      for (final value
          in setUp.levels.first == 'tags' ? ['x', 'v'] : ['t1', 't9'])
        SectionDeclaration([value]),
  ];
  controller.declareSections(declared);
  // A section of any level, which can have items or not.
  List<Object?> somePath() => [
    for (final name in setUp.levels.take(
      1 + random.nextInt(setUp.levels.length),
    ))
      switch (name) {
        'team' => 't${random.nextInt(6)}',
        'size' => 's${random.nextInt(4)}',
        'parity' => '${random.nextInt(2)}',
        'tags' => 'vwxyz'[random.nextInt(5)],
        _ => 'abcd'[random.nextInt(4)],
      },
  ];
  final sections = _SectionsCopy(controller);
  final slots = _SlotsCopy(projection);
  final hidden = <int>{};
  // Items whose children are not all loaded: they keep an empty branch. And
  // sections, which count what they were declared with then.
  final hinted = <String>{};
  final selected = <String>{};

  for (var step = 0; step < 30; step++) {
    if (setUp.isTree && random.nextInt(5) == 0) {
      final id = 'k${random.nextInt(source.created + 2)}';
      if (!hinted.remove(id)) hinted.add(id);
      controller.pagination.setHint(id, hasMore: hinted.contains(id));
    }
    if (random.nextInt(8) == 0) {
      final value = random.nextInt(5);
      if (hidden.remove(value)) {
        collection.hide.remove(value);
      } else {
        hidden.add(value);
        collection.hide.add(value);
      }
    }
    if (setUp.declared && random.nextInt(4) == 0) {
      final path = somePath();
      if (declared.isNotEmpty && random.nextBool()) {
        final gone = declared.removeAt(random.nextInt(declared.length));
        controller.undeclareSection(gone.values);
      } else {
        final count = random.nextBool() ? random.nextInt(20) : null;
        if (controller.declareSection(path, totalCount: count)) {
          declared.add(SectionDeclaration(path, totalCount: count));
        } else {
          final at = declared.indexWhere((d) => '${d.values}' == '$path');
          declared[at] = SectionDeclaration(path, totalCount: count);
        }
      }
      if (random.nextBool()) {
        final id = controller.groupIdFor(path);
        if (!hinted.remove(id)) hinted.add(id);
        controller.pagination.setHint(
          PaginationEdge.node(id).id,
          hasMore: hinted.contains(id),
        );
      }
    }
    if (random.nextInt(8) == 0) {
      setUp.readsAnew = !setUp.readsAnew;
      controller.reevaluate();
    }
    if (setUp.changesTree && random.nextInt(8) == 0) {
      setUp.nests = !setUp.nests;
      final others = random.nextBool();
      if (others) {
        items = [
          for (final r in [...items]..shuffle(random))
            if (random.nextInt(6) > 0) r,
        ];
        final item = source.create(items);
        if (!_hasCycle([...items, item])) items.add(item);
        selected.retainAll(_idsOf(items));
      }
      controller.setTree(setUp.parentKeyOf, items: others ? items : null);
    }
    if (random.nextInt(5) == 0) {
      final nodes = [...controller.root.descendants().skip(1)];
      if (nodes.isNotEmpty) {
        controller.setExpanded(
          nodes[random.nextInt(nodes.length)].id,
          expanded: random.nextBool(),
        );
      }
    }
    if (random.nextInt(25) == 0) {
      controller.setAllExpanded(expanded: random.nextBool());
    }
    if (random.nextInt(5) == 0 && items.isNotEmpty) {
      final id = items[random.nextInt(items.length)].id;
      if (selected.add(id)) controller.selection.select(id);
    }

    final names = <String>[];
    final edits = <void Function(CollectionController<_R>)>[];
    var expected = items;
    var makesCycle = false;
    for (var i = random.nextInt(6) == 0 ? 3 : 1; i > 0; i--) {
      final (name, left, edit) = source.edit(expected);
      names.add(name);
      edits.add(edit);
      expected = left;
      makesCycle |= setUp.canNest && _hasCycle(expected);
    }
    final reason =
        'seed $seed ($setUp $declared, hidden: $hidden), step $step: $names';
    if (makesCycle) {
      // A tree that hides items finds a cycle among those it shows only, and
      // a grouped one cuts it.
      if (!setUp.isTree || edits.length > 1 || hidden.isNotEmpty) continue;
      final before = collection.describeSections();
      expect(
        () => edits.single(controller),
        throwsArgumentError,
        reason: reason,
      );
      expect(controller.sourceItems, items, reason: reason);
      expect(collection.describeSections(), before, reason: reason);
      continue;
    }
    if (edits.length == 1) {
      edits.single(controller);
    } else {
      controller.batch(() {
        for (final edit in edits) {
          edit(controller);
        }
      });
    }
    items = expected;
    selected.retainAll(_idsOf(items));

    expect(controller.sourceItems, items, reason: reason);
    expect(slots.slots, projection.slotIds(), reason: '$reason (changes)');
    expect(
      sections.describe(),
      _SectionsCopy.describeOf(controller.root),
      reason: '$reason (changes)',
    );
    expect(
      {
        for (final r in items)
          if (controller.selection.isSelected(r.id)) r.id,
      },
      selected,
      reason: reason,
    );

    final fresh = _Collection(setUp, hidden: hidden);
    for (final id in controller.pagination.hintedIds) {
      fresh.controller.pagination.setHint(
        id,
        hasMore: controller.pagination.hasHint(id),
      );
    }
    fresh.controller.declareSections(declared);
    fresh.controller.addAll(items);
    for (final node in controller.root.descendants().skip(1)) {
      final other = fresh.controller.root.findNode(node.id);
      if (other != null && other.isCollapsed != node.isCollapsed) {
        fresh.controller.setExpanded(node.id, expanded: !node.isCollapsed);
      }
    }
    expect(
      collection.describeSections(),
      fresh.describeSections(),
      reason: reason,
    );
    // Which branches of a grouped tree are open is not in its sections.
    if (!setUp.isGroupedTree) {
      expect(projection.slotIds(), fresh.projection.slotIds(), reason: reason);
      expect(collection.describeRows(), fresh.describeRows(), reason: reason);
    }
    expect(
      collection.describePlaces(items),
      fresh.describePlaces(items),
      reason: reason,
    );
    fresh.dispose();
  }
  collection.dispose();
}

void main() {
  for (final seed in fuzzSeeds(120)) {
    test('random edits match a rebuild, seed $seed', () => _randomEdits(seed));
  }
}
