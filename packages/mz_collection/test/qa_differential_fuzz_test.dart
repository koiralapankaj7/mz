// Brutal multi-seed differential fuzzer verifying:
// 1. Incremental controller mutations vs fresh oracle rebuild across flat,
//    single/multi-level grouped, sorted/unsorted groups, multi-value groups,
//    declared sections, loadMore hints, item trees, and grouped trees.
// 2. CollectionProjection slot-for-slot equivalence against a fresh oracle.
// 3. ProjectionChange replay onto an independent slot mirror matches
//    projection.
// 4. All C1 invariants (slotIdAt/indexOfSlotId, indexOfKey, itemOrdinalAt/
//    slotOfItemOrdinal, sectionHeaderIndexAt/sectionEndIndexAt, aggregatesAt,
//    totalAggregates, treeAt, loadMoreAt).

import 'dart:math' as math;

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

import '_fuzz/fuzz_seeds.dart';

typedef _Item = ({
  String id,
  String? parent,
  String? g1,
  String? g2,
  List<String> tags,
  double score,
  String label,
  bool active,
});

/// Independent mirror driven strictly by `CollectionProjection.changes`.
final class _SlotMirror<T> {
  _SlotMirror(this.projection) : slots = _snapshot(projection);

  final CollectionProjection<T> projection;
  List<String> slots;

  static List<String> _snapshot<T>(CollectionProjection<T> p) => [
    for (var i = 0; i < p.totalSlots; i++) _describeSlot(p, i),
  ];

  static String _describeSlot<T>(CollectionProjection<T> p, int i) {
    final kind = p.slotKindAt(i);
    final sid = p.slotIdAt(i);
    return switch (kind) {
      ProjectionSlotKind.header => 'H:$sid:${p.headerIdAt(i)}:${p.depthAt(i)}',
      ProjectionSlotKind.loadMore =>
        'M:$sid:${p.loadMoreAt(i)}:${p.depthAt(i)}',
      ProjectionSlotKind.item =>
        'I:$sid:${p.getItem(i)}:${p.depthAt(i)}:'
            '${p.treeAt(i)?.depth}:${p.treeAt(i)?.isBranch}',
    };
  }

  static String _describeSlotFull<T>(CollectionProjection<T> p, int i) {
    final kind = p.slotKindAt(i);
    final sid = p.slotIdAt(i);
    return switch (kind) {
      ProjectionSlotKind.header =>
        'H:$sid:${p.headerIdAt(i)}:${p.depthAt(i)}:'
            '${p.headerAt(i)?.isCollapsed}',
      ProjectionSlotKind.loadMore =>
        'M:$sid:${p.loadMoreAt(i)}:${p.depthAt(i)}',
      ProjectionSlotKind.item =>
        'I:$sid:${p.getItem(i)}:${p.depthAt(i)}:${p.treeAt(i)}',
    };
  }

  void applyChanges(String context) {
    final changes = projection.changes;
    for (final change in changes) {
      switch (change) {
        case ProjectionReset():
          slots = _snapshot(projection);
          return;
        case ProjectionInsert(:final index, :final count):
          expect(
            index,
            inInclusiveRange(0, slots.length),
            reason:
                '$context: Insert($index, $count) out of range ${slots.length}',
          );
          slots.insertAll(index, List.filled(count, '<inserted>'));
        case ProjectionRemove(:final index, :final count):
          expect(
            index >= 0 && index + count <= slots.length,
            isTrue,
            reason:
                '$context: Remove($index, $count) out of range ${slots.length}',
          );
          slots.removeRange(index, index + count);
        case ProjectionUpdate(:final index, :final count):
          expect(
            index >= 0 && index + count <= slots.length,
            isTrue,
            reason:
                '$context: Update($index, $count) out of range ${slots.length}',
          );
          for (var i = index; i < index + count; i++) {
            slots[i] = '<updated>';
          }
      }
    }
    // Refresh only positions touched by Insert/Update and verify untouched slots
    // STILL match the live projection byte-for-byte!
    expect(
      slots.length,
      projection.totalSlots,
      reason:
          '$context: mirror length ${slots.length} != ${projection.totalSlots}',
    );
    for (var i = 0; i < slots.length; i++) {
      final live = _describeSlot(projection, i);
      if (slots[i] == '<inserted>' || slots[i] == '<updated>') {
        slots[i] = live;
      } else {
        expect(
          slots[i],
          live,
          reason: '$context: untouched slot $i drifted (changes=$changes)',
        );
      }
    }
  }
}

void _verifyProjectionInvariants(
  CollectionProjection<_Item> p,
  String context,
) {
  final n = p.totalSlots;
  var itemOrdinal = 0;
  final seenSlotIds = <String>{};
  for (var i = 0; i < n; i++) {
    final kind = p.slotKindAt(i);
    final sid = p.slotIdAt(i);
    expect(
      seenSlotIds.add(sid),
      isTrue,
      reason: '$context: duplicate slotId $sid at $i',
    );
    expect(
      p.indexOfSlotId(sid),
      i,
      reason: '$context: indexOfSlotId($sid) != $i',
    );
    switch (kind) {
      case ProjectionSlotKind.header:
        expect(p.isHeader(i), isTrue, reason: '$context: isHeader($i)');
        expect(p.getItem(i), isNull, reason: '$context: getItem($i) on header');
        expect(p.loadMoreAt(i), isNull, reason: '$context: loadMoreAt($i)');
        expect(p.treeAt(i), isNull, reason: '$context: treeAt($i) on header');
        expect(p.itemOrdinalAt(i), -1, reason: '$context: ordinal on header');
      case ProjectionSlotKind.loadMore:
        expect(p.isHeader(i), isFalse, reason: '$context: isHeader($i)');
        expect(p.getItem(i), isNull, reason: '$context: getItem($i) on more');
        expect(p.loadMoreAt(i), isNotNull, reason: '$context: loadMoreAt($i)');
        expect(p.treeAt(i), isNull, reason: '$context: treeAt($i) on loadMore');
        expect(p.itemOrdinalAt(i), -1, reason: '$context: ordinal on loadMore');
      case ProjectionSlotKind.item:
        expect(p.isHeader(i), isFalse, reason: '$context: isHeader($i)');
        expect(p.loadMoreAt(i), isNull, reason: '$context: loadMoreAt($i)');
        final item = p.getItem(i)!;
        expect(
          p.itemOrdinalAt(i),
          itemOrdinal,
          reason: '$context: itemOrdinalAt($i)',
        );
        expect(
          p.slotOfItemOrdinal(itemOrdinal),
          i,
          reason: '$context: slotOfItemOrdinal($itemOrdinal)',
        );
        if (!p.hasMultiValueSections) {
          expect(
            p.indexOfKey(item.id),
            i,
            reason: '$context: indexOfKey(${item.id}) != $i',
          );
        } else {
          final found = p.indexOfKey(item.id);
          expect(found, greaterThanOrEqualTo(0));
          expect(p.getItem(found)!.id, item.id);
        }
        itemOrdinal++;
    }
    final secHeader = p.sectionHeaderIndexAt(i);
    final secEnd = p.sectionEndIndexAt(i);
    if (secHeader >= 0) {
      expect(secHeader, lessThan(i), reason: '$context: secHeader >= $i');
      expect(secEnd, greaterThan(i), reason: '$context: secEnd <= $i');
      expect(secEnd, lessThanOrEqualTo(n), reason: '$context: secEnd > $n');
      expect(
        p.headerIdAt(secHeader),
        p.sectionAt(i),
        reason: '$context: headerIdAt($secHeader) != sectionAt($i)',
      );
    } else {
      expect(secEnd, -1, reason: '$context: secEnd without secHeader');
    }
  }
  expect(p.itemSlotCount, itemOrdinal, reason: '$context: itemSlotCount');
  expect(p.slotOfItemOrdinal(-1), -1);
  expect(p.slotOfItemOrdinal(itemOrdinal), -1);
  expect(p.slotIds(), [for (var i = 0; i < n; i++) p.slotIdAt(i)]);
}

void _compareWithOracle({
  required CollectionController<_Item> live,
  required CollectionProjection<_Item> liveProj,
  required GroupManager<_Item> Function() buildGroup,
  required SortManager<_Item> Function() buildSort,
  required FilterManager<_Item> Function() buildFilter,
  required AggregationManager<_Item> Function() buildAggs,
  required bool treeMode,
  required bool treeInGroups,
  required bool loadMore,
  required String context,
}) {
  final oGroup = buildGroup();
  final oSort = buildSort();
  final oFilter = buildFilter();
  final oAggs = buildAggs();
  final oracle = CollectionController<_Item>(
    keyOf: (r) => r.id,
    parentKeyOf: treeMode || treeInGroups ? (r) => r.parent : null,
    treeInGroups: treeInGroups,
    group: oGroup,
    sort: oSort,
    filter: oFilter,
  );
  live.declaredSections.forEach(oracle.declareSection);
  oracle.addAll(live.sourceItems);
  // Mirror hints and expansion state.
  for (final id in live.pagination.hintedIds) {
    if (live.pagination.hasHint(id)) {
      oracle.pagination.setHint(id, hasMore: true);
    }
  }
  if (live.isGroupedTree) {
    for (final item in live.sourceItems) {
      oracle.setExpanded(item.id, expanded: live.isExpanded(item.id));
    }
  }
  for (final node in live.root.descendants()) {
    if (node.hasParent) {
      oracle.setExpanded(node.id, expanded: !node.isCollapsed);
    }
  }
  final oracleProj = CollectionProjection<_Item>(
    controller: oracle,
    aggregations: oAggs,
    loadMore: loadMore,
  );
  try {
    expect(
      liveProj.totalSlots,
      oracleProj.totalSlots,
      reason:
          '$context: totalSlots ${liveProj.totalSlots} != '
          '${oracleProj.totalSlots}',
    );
    for (var i = 0; i < liveProj.totalSlots; i++) {
      expect(
        _SlotMirror._describeSlotFull(liveProj, i),
        _SlotMirror._describeSlotFull(oracleProj, i),
        reason: '$context: slot $i differs from oracle',
      );
      if (liveProj.isHeader(i)) {
        final la = liveProj.aggregatesAt(i)?.toMap();
        final oa = oracleProj.aggregatesAt(i)?.toMap();
        _expectAggMapsEqual(la, oa, '$context: aggregatesAt($i)');
      }
    }
    _expectAggMapsEqual(
      liveProj.totalAggregates?.toMap(),
      oracleProj.totalAggregates?.toMap(),
      '$context: totalAggregates',
    );
  } finally {
    oracleProj.dispose();
    oracle.dispose();
    oGroup.close();
    oSort.close();
    oFilter.close();
    oAggs.close();
  }
}

void _expectAggMapsEqual(
  Map<String, dynamic>? a,
  Map<String, dynamic>? b,
  String reason,
) {
  expect(a?.keys, b?.keys, reason: reason);
  if (a == null || b == null) return;
  for (final k in a.keys) {
    final av = a[k];
    final bv = b[k];
    if (av is double && bv is double) {
      if (av.isNaN && bv.isNaN) continue;
      expect(av, closeTo(bv, 1e-6), reason: '$reason[$k]');
    } else {
      expect(av, bv, reason: '$reason[$k]');
    }
  }
}

void main() {
  for (final mode in const [
    'flat',
    'grouped-sorted',
    'grouped-unsorted-2lvl',
    'grouped-multi',
    'grouped-declared',
    'grouped-declared-unsorted',
    'tree-loadmore',
    'grouped-tree',
  ]) {
    for (final seed in fuzzSeeds(4, first: 1)) {
      test('differential fuzz [$mode] seed=$seed', () {
        final rng = math.Random(seed * 997 + mode.hashCode);
        var nextId = 0;

        final useTree = mode == 'tree-loadmore';
        final useGroupedTree = mode == 'grouped-tree';
        final useLoadMore = const [
          'tree-loadmore',
          'grouped-sorted',
          'grouped-declared-unsorted',
        ].contains(mode);

        var sortDesc = rng.nextBool();
        var sortActive = rng.nextBool();
        var filterActive = rng.nextBool();
        var searchQuery = '';

        GroupManager<_Item> makeGroup() => GroupManager<_Item>(
          options: switch (mode) {
            'grouped-sorted' => [
              GroupOption<_Item, String?>(
                id: 'g1',
                valueBuilder: (r) => r.g1,
                sortOption: ValueSortOption<String?, String>(
                  id: 'gs',
                  sortIdentifier: (v) => v,
                  sortOrder: SortOrder.ascending,
                ),
              ),
            ],
            'grouped-unsorted-2lvl' || 'grouped-declared-unsorted' => [
              GroupOption<_Item, String?>(id: 'g1', valueBuilder: (r) => r.g1),
              GroupOption<_Item, String?>(
                id: 'g2',
                valueBuilder: (r) => r.g2,
                order: 1,
              ),
            ],
            'grouped-multi' => [
              GroupOption<_Item, String>.multi(
                id: 'tags',
                valuesBuilder: (r) => r.tags,
              ),
            ],
            'grouped-declared' => [
              GroupOption<_Item, String?>(
                id: 'g1',
                valueBuilder: (r) => r.g1,
                sortOption: ValueSortOption<String?, String>(
                  id: 'gd',
                  sortIdentifier: (v) => v,
                ),
              ),
            ],
            'grouped-tree' => [
              GroupOption<_Item, String?>(id: 'g1', valueBuilder: (r) => r.g1),
            ],
            _ => const [],
          },
        );

        SortManager<_Item> makeSort() {
          final opt = ValueSortOption<_Item, double>(
            id: 'score',
            sortIdentifier: (r) => r.score,
            sortOrder: sortDesc ? SortOrder.descending : SortOrder.ascending,
          );
          final m = SortManager<_Item>(options: [opt]);
          if (!sortActive) m.clearSorts();
          return m;
        }

        FilterManager<_Item> makeFilter() => FilterManager<_Item>(
          filters: [
            Filter<_Item, bool>(
              id: 'active',
              test: (r, v) => r.active == v,
              values: filterActive ? const [true] : null,
            ),
            SearchFilter<_Item>(
              id: 'q',
              valuesRetriever: (r) => [r.label],
              query: searchQuery,
            ),
          ],
        );

        AggregationManager<_Item> makeAggs() => AggregationManager<_Item>(
          aggregations: [
            Aggregation.count<_Item>(id: 'cnt'),
            Aggregation.sum<_Item>(id: 'sum', valueGetter: (r) => r.score),
            Aggregation.min<_Item, num>(id: 'min', valueGetter: (r) => r.score),
            Aggregation.max<_Item, num>(id: 'max', valueGetter: (r) => r.score),
          ],
        );

        final group = makeGroup();
        final sort = makeSort();
        final filter = makeFilter();
        final aggs = makeAggs();

        final controller = CollectionController<_Item>(
          keyOf: (r) => r.id,
          parentKeyOf: useTree || useGroupedTree ? (r) => r.parent : null,
          treeInGroups: useGroupedTree,
          group: group,
          sort: sort,
          filter: filter,
        );
        final declares = mode.startsWith('grouped-declared');
        if (declares) {
          controller
            ..declareSection(const ['a'])
            ..declareSection(const ['c']);
        }

        final existingIds = <String>[];
        _Item makeItem({String? id, String? parentOverride}) {
          final key = id ?? 'k${nextId++}';
          const g1Pool = ['a', 'b', 'c', null];
          const g2Pool = ['x', 'y', null];
          const tagPool = ['t1', 't2', 't3'];
          final tagCount = rng.nextInt(3);
          final tags = [
            for (var i = 0; i < tagCount; i++) tagPool[rng.nextInt(3)],
          ];
          var parent = parentOverride;
          if (parent == null &&
              (useTree || useGroupedTree) &&
              existingIds.isNotEmpty &&
              rng.nextInt(3) > 0) {
            final cand = existingIds[rng.nextInt(existingIds.length)];
            if (cand != key) parent = cand;
          }
          // Include occasional -0.0 / infinity in score (avoid NaN in sum closeTo).
          final rawScore = switch (rng.nextInt(20)) {
            0 => -0.0,
            1 => 0.0,
            _ => (rng.nextInt(15) - 5).toDouble(),
          };
          return (
            id: key,
            parent: parent,
            g1: g1Pool[rng.nextInt(g1Pool.length)],
            g2: g2Pool[rng.nextInt(g2Pool.length)],
            tags: tags,
            score: rawScore,
            label: const ['alpha', 'beta', 'gamma', 'delta'][rng.nextInt(4)],
            active: rng.nextInt(4) > 0,
          );
        }

        final initial = <_Item>[];
        for (var i = 0; i < 18; i++) {
          final item = makeItem();
          initial.add(item);
          existingIds.add(item.id);
        }
        controller.addAll(initial);

        final projection = CollectionProjection<_Item>(
          controller: controller,
          aggregations: aggs,
          loadMore: useLoadMore,
        );
        final mirror = _SlotMirror<_Item>(projection);
        projection.addChangeListener(
          () => mirror.applyChanges('$mode/s$seed/notify'),
        );

        addTearDown(() {
          projection.dispose();
          controller.dispose();
          group.close();
          sort.close();
          filter.close();
          aggs.close();
        });

        final log = <String>[];

        bool wouldCycle(String key, String? newParent) {
          var cur = newParent;
          final seen = <String>{key};
          while (cur != null) {
            if (!seen.add(cur)) return true;
            cur = controller[cur]?.parent;
          }
          return false;
        }

        void stepOnce(int step) {
          final keys = [for (final it in controller.sourceItems) it.id];
          existingIds
            ..clear()
            ..addAll(keys);
          if (keys.isEmpty) {
            final item = makeItem();
            log.add('$step:add(${item.id})');
            controller.add(item);
            return;
          }
          String pick() => keys[rng.nextInt(keys.length)];
          final op = rng.nextInt(18);
          switch (op) {
            case 0:
              final item = makeItem();
              log.add('$step:add(${item.id})');
              controller.add(item);
            case 1:
              final items = [
                for (var i = 0; i < 1 + rng.nextInt(3); i++) makeItem(),
              ];
              log.add('$step:addAll(${items.length})');
              controller.addAll(items);
            case 2:
              final idx = rng.nextInt(keys.length + 1);
              final item = makeItem();
              log.add('$step:insert($idx, ${item.id})');
              controller.insert(idx, item);
            case 3:
              final k = pick();
              log.add('$step:remove($k)');
              controller.remove(k);
            case 4:
              final toRm = {
                for (var i = 0; i < 1 + rng.nextInt(3); i++) pick(),
              };
              log.add('$step:removeAll($toRm)');
              controller.removeAll(toRm);
            case 5:
              final k = pick();
              final old = controller[k]!;
              var next = makeItem(id: k);
              if ((useTree || useGroupedTree) && wouldCycle(k, next.parent)) {
                next = (
                  id: next.id,
                  parent: old.parent,
                  g1: next.g1,
                  g2: next.g2,
                  tags: next.tags,
                  score: next.score,
                  label: next.label,
                  active: next.active,
                );
              }
              log.add('$step:update($k)');
              controller.update(k, (_) => next);
            case 6:
              final batchItems = <_Item>[];
              for (var i = 0; i < 1 + rng.nextInt(3); i++) {
                if (rng.nextBool()) {
                  batchItems.add(makeItem());
                } else {
                  final k = pick();
                  final old = controller[k]!;
                  var next = makeItem(id: k);
                  if ((useTree || useGroupedTree) &&
                      wouldCycle(k, next.parent)) {
                    next = (
                      id: next.id,
                      parent: old.parent,
                      g1: next.g1,
                      g2: next.g2,
                      tags: next.tags,
                      score: next.score,
                      label: next.label,
                      active: next.active,
                    );
                  }
                  batchItems.add(next);
                }
              }
              log.add('$step:upsertAll(${batchItems.length})');
              controller.upsertAll(batchItems);
            case 7:
              final rms = {for (var i = 0; i < rng.nextInt(3); i++) pick()};
              final ups = [makeItem()];
              log.add('$step:applyDiff(-${rms.length},+${ups.length})');
              controller.applyDiff(removals: rms, upserts: ups);
            case 8:
              final from = rng.nextInt(keys.length);
              final to = rng.nextInt(keys.length);
              log.add('$step:move($from,$to)');
              controller.move(from, to);
            case 9:
              // Expand / collapse a section or grouped-tree item
              if (useGroupedTree && rng.nextBool()) {
                final k = pick();
                log.add('$step:toggleItem($k)');
                controller.setExpanded(k, expanded: !controller.isExpanded(k));
              } else {
                final nodes = controller.root
                    .descendants()
                    .where((n) => n.hasParent)
                    .toList();
                if (nodes.isNotEmpty) {
                  final node = nodes[rng.nextInt(nodes.length)];
                  log.add('$step:setExpanded(${node.id},${node.isCollapsed})');
                  controller.setExpanded(node.id, expanded: node.isCollapsed);
                }
              }
            case 10:
              // Batch mixing 2-3 mutations
              log.add('$step:batch');
              controller.batch(() {
                controller.add(makeItem());
                if (controller.sourceItems.length > 2) {
                  final k = controller
                      .sourceItems[rng.nextInt(controller.sourceItems.length)]
                      .id;
                  final old = controller[k]!;
                  controller.update(
                    k,
                    (_) => (
                      id: old.id,
                      parent: old.parent,
                      g1: old.g1,
                      g2: old.g2,
                      tags: old.tags,
                      score: old.score + 3,
                      label: old.label,
                      active: old.active,
                    ),
                  );
                }
              });
            case 11:
              // Toggle sort direction or active state
              if (rng.nextBool()) {
                sortActive = !sortActive;
                if (sortActive) {
                  sort.setCurrent(sort['score']);
                  sort['score']!.sortOrder = sortDesc
                      ? SortOrder.descending
                      : SortOrder.ascending;
                } else {
                  sort.clearSorts();
                }
                log.add('$step:sortActive=$sortActive');
              } else if (sortActive) {
                sortDesc = !sortDesc;
                sort['score']!.sortOrder = sortDesc
                    ? SortOrder.descending
                    : SortOrder.ascending;
                log.add('$step:sortDesc=$sortDesc');
              }
            case 12:
              filterActive = !filterActive;
              if (filterActive) {
                filter['active']!.add(true);
              } else {
                filter['active']!.clear();
              }
              log.add('$step:filterActive=$filterActive');
            case 13:
              searchQuery = const ['', 'al', 'be', 'ga'][rng.nextInt(4)];
              (filter['q']! as SearchFilter<_Item>).query = searchQuery;
              log.add('$step:search=$searchQuery');
            case 14:
              // Queued updates + flush
              final k = pick();
              final old = controller[k]!;
              controller.queueUpdate((
                id: old.id,
                parent: old.parent,
                g1: old.g1,
                g2: old.g2,
                tags: old.tags,
                score: old.score - 2,
                label: old.label,
                active: old.active,
              ));
              controller.flushUpdates();
              log.add('$step:queueFlush($k)');
            case 15:
              if (useLoadMore) {
                final nodes = controller.root
                    .descendants()
                    .where((n) => n.hasParent)
                    .toList();
                if (nodes.isNotEmpty) {
                  final id = nodes[rng.nextInt(nodes.length)].id;
                  final has = controller.pagination.hasHint(id);
                  controller.pagination.setHint(id, hasMore: !has);
                  log.add('$step:hint($id,${!has})');
                }
              }
            case 16:
              if (declares) {
                final cand = [
                  const ['a', 'b', 'c', 'd'][rng.nextInt(4)],
                  if (mode == 'grouped-declared-unsorted' && rng.nextBool())
                    const ['x', 'y', 'z'][rng.nextInt(3)],
                ];
                if (rng.nextBool()) {
                  controller.declareSection(cand);
                  log.add('$step:declare($cand)');
                } else {
                  controller.undeclareSection(cand);
                  log.add('$step:undeclare($cand)');
                }
              } else if (!useTree && !sortActive) {
                final item = makeItem();
                controller.prependAll([item]);
                log.add('$step:prepend(${item.id})');
              }
            default:
              final exp = rng.nextBool();
              controller.setAllExpanded(expanded: exp);
              log.add('$step:setAllExpanded($exp)');
          }
        }

        for (var step = 0; step < 50; step++) {
          stepOnce(step);
          final ctx = '$mode seed=$seed step=$step\n${log.join(', ')}';
          _verifyProjectionInvariants(projection, ctx);
          _compareWithOracle(
            live: controller,
            liveProj: projection,
            buildGroup: makeGroup,
            buildSort: makeSort,
            buildFilter: makeFilter,
            buildAggs: makeAggs,
            treeMode: useTree,
            treeInGroups: useGroupedTree,
            loadMore: useLoadMore,
            context: ctx,
          );
        }
      });
    }
  }
}
