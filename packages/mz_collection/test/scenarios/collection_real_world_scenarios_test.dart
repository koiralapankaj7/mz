// Enterprise real-life stateful scenarios and seeded chaos-monkey fuzzer for
// mz_collection: exercises the full unmocked stack (CollectionController,
// CollectionProjection, FilterManager, SearchFilter, SortManager, GroupManager,
// tree + treeInGroups, SelectionManager, CollectionEdits, CellSearch,
// HighlightRules, AggregationManager, PaginationState, sliced async rebuilds,
// and CollectionSnapshot JSON/query-string persistence) against strict oracles.

import 'dart:async';
import 'dart:math' as math;

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

typedef _Row = ({
  String id,
  String? parentId,
  String team,
  String status,
  int priority,
  int score,
  String title,
});

const _teams = ['Apollo', 'Borealis', 'Cascade', 'Dynamo'];
const _statuses = ['todo', 'doing', 'review', 'done'];

List<_Row> _buildSeedRows({int count = 48, bool withTree = true}) {
  final rows = <_Row>[];
  for (var i = 0; i < count; i++) {
    final team = _teams[i % _teams.length];
    String? parentId;
    if (withTree && i >= 8) {
      // Same-team parent so treeInGroups builds genuine multi-level trees
      // inside each group section (depth 0 -> 1 -> 2).
      final sameTeamCandidates = [
        for (var j = 0; j < i; j++)
          if (rows[j].team == team) rows[j].id,
      ];
      if (sameTeamCandidates.isNotEmpty) {
        parentId = sameTeamCandidates[i % sameTeamCandidates.length];
      }
    }
    rows.add((
      id: 'r$i',
      parentId: parentId,
      team: team,
      status: _statuses[(i ~/ 2) % _statuses.length],
      priority: (i % 4) + 1,
      score: ((i * 13) % 100) + 1,
      title: 'Item $i $team ${_statuses[(i ~/ 2) % _statuses.length]}',
    ));
  }
  return rows;
}

/// Shadow list that replays [ProjectionChange] deltas emitted by a
/// [CollectionProjection] and verifies 1:1 parity with live slots and a
/// freshly constructed oracle projection.
class _ProjectionOracle {
  _ProjectionOracle(this.projection) {
    _syncFromFull();
    projection.addChangeListener(_onChange);
  }

  final CollectionProjection<_Row> projection;
  List<String> _shadowSlotIds = [];
  int changeEvents = 0;

  void _syncFromFull() {
    _shadowSlotIds = [
      for (var i = 0; i < projection.totalSlots; i++) projection.slotIdAt(i),
    ];
  }

  void _onChange() {
    changeEvents++;
    for (final change in projection.changes) {
      switch (change) {
        case ProjectionReset():
          _syncFromFull();
          return;
        case ProjectionInsert(:final index, :final count):
          _shadowSlotIds.insertAll(
            index,
            List<String>.filled(count, '__pending__'),
          );
          for (var i = index; i < index + count; i++) {
            _shadowSlotIds[i] = projection.slotIdAt(i);
          }
        case ProjectionRemove(:final index, :final count):
          _shadowSlotIds.removeRange(index, index + count);
        case ProjectionUpdate(:final index, :final count):
          for (var i = index; i < index + count; i++) {
            _shadowSlotIds[i] = projection.slotIdAt(i);
          }
      }
    }
  }

  /// Verifies:
  /// 1. Replayed incremental slot IDs equal current [projection].
  /// 2. [projection] is 100% identical to a freshly created oracle projection.
  /// 3. Section header/end bounds, `slotIdAt`/`indexOfSlotId`, `indexOfKey`,
  ///    and `loadMoreAt` invariants hold for every visible slot.
  void verify(String step, {bool checkFreshOracle = true}) {
    final total = projection.totalSlots;
    expect(
      _shadowSlotIds.length,
      total,
      reason: '[$step] shadow slot length drifted from projection.totalSlots',
    );
    for (var i = 0; i < total; i++) {
      final slotId = projection.slotIdAt(i);
      expect(
        _shadowSlotIds[i],
        slotId,
        reason: '[$step] replayed slotId mismatch at $i',
      );
      expect(
        projection.indexOfSlotId(slotId),
        i,
        reason: '[$step] indexOfSlotId inverse broken at $i ($slotId)',
      );

      final kind = projection.slotKindAt(i);
      final headerIdx = projection.sectionHeaderIndexAt(i);
      final endIdx = projection.sectionEndIndexAt(i);
      if (headerIdx >= 0) {
        expect(
          projection.isHeader(headerIdx),
          isTrue,
          reason: '[$step] sectionHeaderIndexAt($i)=$headerIdx is not a header',
        );
        expect(
          endIdx,
          greaterThan(headerIdx),
          reason: '[$step] sectionEndIndexAt($i)=$endIdx <= header $headerIdx',
        );
        expect(
          endIdx,
          lessThanOrEqualTo(total),
          reason: '[$step] sectionEndIndexAt($i)=$endIdx > totalSlots $total',
        );
        expect(
          i,
          greaterThan(headerIdx),
          reason:
              '[$step] slot $i not strictly after enclosing header $headerIdx',
        );
        expect(
          i,
          lessThan(endIdx),
          reason: '[$step] slot $i not strictly before section end $endIdx',
        );
        if (endIdx < total) {
          final enclosingDepth = projection.headerAt(headerIdx)!.depth;
          final boundaryHeader = projection.headerAt(endIdx);
          if (boundaryHeader != null) {
            expect(
              boundaryHeader.depth,
              lessThanOrEqualTo(enclosingDepth),
              reason:
                  '[$step] section end $endIdx depth ${boundaryHeader.depth} > '
                  'enclosing depth $enclosingDepth',
            );
          } else {
            // A non-header boundary slot (e.g., an ancestor section's or
            // root's loadMore/direct-item row) must exit the inner section and
            // belong to a strictly outer ancestor (or top level -1).
            final boundaryEnclosing = projection.sectionHeaderIndexAt(endIdx);
            expect(
              boundaryEnclosing,
              isNot(headerIdx),
              reason:
                  '[$step] section end $endIdx still enclosed by header '
                  '$headerIdx',
            );
            if (boundaryEnclosing >= 0) {
              expect(
                projection.headerAt(boundaryEnclosing)!.depth,
                lessThan(enclosingDepth),
                reason:
                    '[$step] non-header section end $endIdx enclosing depth '
                    'not strictly less than $enclosingDepth',
              );
            }
          }
        }
      } else {
        expect(
          endIdx,
          -1,
          reason: '[$step] headerIdx is -1 but endIdx is $endIdx at $i',
        );
      }

      if (kind == ProjectionSlotKind.item) {
        final item = projection.getItem(i);
        expect(item, isNotNull, reason: '[$step] null item at item slot $i');
        expect(projection.loadMoreAt(i), isNull);
        if (!projection.hasMultiValueSections) {
          final key = projection.controller.keyOf(item!);
          expect(
            projection.indexOfKey(key),
            i,
            reason: '[$step] indexOfKey($key) != $i',
          );
        }
      } else if (kind == ProjectionSlotKind.header) {
        expect(projection.headerAt(i), isNotNull);
        expect(projection.getItem(i), isNull);
      } else if (kind == ProjectionSlotKind.loadMore) {
        expect(projection.loadMoreAt(i), isNotNull);
        expect(projection.getItem(i), isNull);
      }
    }

    if (checkFreshOracle && !projection.controller.isRebuilding) {
      final fresh = CollectionProjection<_Row>(
        controller: projection.controller,
        aggregations: projection.aggregations,
        loadMore: projection.loadMore,
      );
      try {
        expect(
          projection.totalSlots,
          fresh.totalSlots,
          reason: '[$step] incremental totalSlots != fresh oracle',
        );
        for (var i = 0; i < fresh.totalSlots; i++) {
          expect(
            projection.slotKindAt(i),
            fresh.slotKindAt(i),
            reason: '[$step] slotKindAt($i) != fresh oracle',
          );
          expect(
            projection.slotIdAt(i),
            fresh.slotIdAt(i),
            reason: '[$step] slotIdAt($i) != fresh oracle',
          );
          expect(
            projection.getItem(i),
            fresh.getItem(i),
            reason: '[$step] getItem($i) != fresh oracle',
          );
          expect(
            projection.loadMoreAt(i),
            fresh.loadMoreAt(i),
            reason: '[$step] loadMoreAt($i) != fresh oracle',
          );
          expect(
            projection.sectionAt(i),
            fresh.sectionAt(i),
            reason: '[$step] sectionAt($i) != fresh oracle',
          );
          expect(
            projection.sectionHeaderIndexAt(i),
            fresh.sectionHeaderIndexAt(i),
            reason: '[$step] sectionHeaderIndexAt($i) != fresh oracle',
          );
          expect(
            projection.sectionEndIndexAt(i),
            fresh.sectionEndIndexAt(i),
            reason: '[$step] sectionEndIndexAt($i) != fresh oracle',
          );
          expect(
            projection.treeAt(i),
            fresh.treeAt(i),
            reason: '[$step] treeAt($i) != fresh oracle',
          );
        }
      } finally {
        fresh.dispose();
      }
    }
  }

  void dispose() {
    projection.removeChangeListener(_onChange);
  }
}

void _verifyCellSearchOracle(
  CellSearch<_Row> cellSearch,
  CollectionController<_Row> ctrl,
  String step,
) {
  if (cellSearch.query.isEmpty || cellSearch.patternError != null) return;
  final fresh =
      CellSearch<_Row>(
        rows: () => ctrl.items,
        keyOf: ctrl.keyOf,
        textOf: cellSearch.textOf,
      )..search(
        cellSearch.query,
        fields: cellSearch.fields,
        caseSensitive: cellSearch.caseSensitive,
        wholeWord: cellSearch.wholeWord,
        regex: cellSearch.regex,
      );
  try {
    expect(
      cellSearch.count,
      fresh.count,
      reason: '[$step] CellSearch count drifted from brute-force oracle',
    );
    expect(
      cellSearch.matches,
      fresh.matches,
      reason: '[$step] CellSearch matches drifted from brute-force oracle',
    );
  } finally {
    fresh.dispose();
  }
}

void main() {
  group('Real-life stateful scenarios for mz_collection', () {
    test(
      'Scenario 1: Everything-active enterprise stack (Filter + Search + '
      'multi-Sort + multi-Group + treeInGroups + Selection + Edits + '
      'CellSearch + HighlightRules + Aggregation + Projection)',
      () async {
        final teamFilter = Filter<_Row, String>(
          id: 'team',
          test: (r, v) => r.team == v,
        );
        final statusFilter = Filter<_Row, String>(
          id: 'status',
          test: (r, v) => r.status == v,
        );
        final search = SearchFilter<_Row>(
          valuesRetriever: (r) => [r.title, r.team, r.status],
        );
        final filter = FilterManager<_Row>(
          filters: [teamFilter, statusFilter, search],
        );
        final sortPriority = ValueSortOption<_Row, int>(
          id: 'priority',
          sortIdentifier: (r) => r.priority,
        );
        final sortScore = ValueSortOption<_Row, int>(
          id: 'score',
          sortIdentifier: (r) => r.score,
        );
        final sort = SortManager<_Row>(options: [sortPriority, sortScore]);
        final groupTeam = GroupOption<_Row, String>(
          id: 'team',
          valueBuilder: (r) => r.team,
        );
        final groupStatus = GroupOption<_Row, String>(
          id: 'status',
          valueBuilder: (r) => r.status,
          order: 1,
        );
        final group = GroupManager<_Row>(options: [groupTeam, groupStatus]);
        final aggregations = AggregationManager<_Row>(
          aggregations: [
            Aggregation.sum<_Row>(id: 'score', valueGetter: (r) => r.score),
            Aggregation.count<_Row>(id: 'count'),
          ],
        );
        final ctrl = CollectionController<_Row>(
          keyOf: (r) => r.id,
          parentKeyOf: (r) => r.parentId,
          treeInGroups: true,
          filter: filter,
          sort: sort,
          group: group,
        );
        final projection = CollectionProjection<_Row>(
          controller: ctrl,
          aggregations: aggregations,
          loadMore: true,
        );
        final oracle = _ProjectionOracle(projection);
        final edits = CollectionEdits<_Row>(ctrl);
        final cellSearch = CellSearch<_Row>.collection(
          ctrl,
          textOf: (r, field) => switch (field) {
            'title' => r.title,
            'team' => r.team,
            'status' => r.status,
            _ => null,
          },
        );
        final highlights = HighlightRules<_Row, String>.collection(
          ctrl,
          rules: const [
            HighlightRule<String>(
              field: 'score',
              condition: HighlightCondition.value(
                ValueCompareFilter(ValueOperator.greaterThan, 75),
              ),
              style: 'hot',
            ),
            HighlightRule<String>(
              field: 'score',
              condition: HighlightCondition.aboveAverage(),
              style: 'above-avg',
            ),
          ],
          valueOf: (r, field) => field == 'score' ? r.score : null,
        );

        try {
          // 1. Seed 48 hierarchical items across 4 teams.
          ctrl.addAll(_buildSeedRows());
          oracle.verify('initial addAll');

          // 2. Enable multi-level sort + 1-level group (treeInGroups active) +
          //    live CellSearch + Selection + HighlightRules.
          sort
            ..add(sortPriority)
            ..add(sortScore);
          sortPriority.toggle();
          sortScore
            ..toggle()
            ..toggle();
          group.add(groupTeam);
          cellSearch.search('Apollo', fields: const ['title', 'team']);
          ctrl.selection.select('r0');
          ctrl.selection.select('r4');
          oracle.verify('sort + groupTeam + treeInGroups');
          _verifyCellSearchOracle(cellSearch, ctrl, 'initial cellSearch');

          // Evaluate HighlightRules (including column-level AverageCondition).
          final initialRules = highlights.rulesAt(ctrl['r0']!, 'score');
          expect(initialRules, isA<List<HighlightRule<String>>>());
          expect(highlights.barFraction(ctrl['r0']!, 'score'), isNotNull);

          // 3. Interleave CollectionEdits field writes, transactions, undo,
          //    redo with Filter & Search & Group collapses.
          edits.transaction(() {
            edits.setField(
              'r0',
              'score',
              99,
              read: (r) => r.score,
              write: (r, v) => (
                id: r.id,
                parentId: r.parentId,
                team: r.team,
                status: r.status,
                priority: r.priority,
                score: v! as int,
                title: r.title,
              ),
            );
            edits.setField(
              'r4',
              'title',
              'Updated Apollo Hero',
              read: (r) => r.title,
              write: (r, v) => (
                id: r.id,
                parentId: r.parentId,
                team: r.team,
                status: r.status,
                priority: r.priority,
                score: r.score,
                title: v! as String,
              ),
            );
          });
          expect(edits.isDirtyAt('r0', 'score'), isTrue);
          expect(
            highlights.rulesAt(ctrl['r0']!, 'score').map((r) => r.style),
            contains('hot'),
          );
          oracle.verify('after edits.transaction');
          _verifyCellSearchOracle(cellSearch, ctrl, 'after edits.transaction');

          // 4. Add second group level (team -> status), filter, search,
          //    collapse a header and a tree branch, then mutate items!
          group.add(groupStatus);
          teamFilter.add('Apollo');
          teamFilter.add('Borealis');
          search.query = 'Item';
          oracle.verify('2-level group + filter + search');
          _verifyCellSearchOracle(cellSearch, ctrl, '2-level group + filter');

          // Collapse first visible header, add/update/remove/applyDiff items.
          final firstHeader = projection.headerAt(0)!;
          projection.collapse(firstHeader.groupId);
          oracle.verify('collapse first header');

          ctrl.applyDiff(
            upserts: const [
              (
                id: 'r100',
                parentId: 'r0',
                team: 'Apollo',
                status: 'doing',
                priority: 1,
                score: 88,
                title: 'Item 100 Apollo doing',
              ),
              (
                id: 'r0',
                parentId: null,
                team: 'Borealis',
                status: 'review',
                priority: 2,
                score: 95,
                title: 'Item 0 Borealis moved',
              ),
            ],
            removals: const ['r4', 'r8'],
          );
          oracle.verify('applyDiff moving root across groups + removing nodes');
          _verifyCellSearchOracle(cellSearch, ctrl, 'after applyDiff');

          // 5. Undo & redo CollectionEdits while filter/sort/group are active!
          await edits.undo();
          oracle.verify('after edits.undo');
          _verifyCellSearchOracle(cellSearch, ctrl, 'after edits.undo');

          await edits.redo();
          oracle.verify('after edits.redo');
          _verifyCellSearchOracle(cellSearch, ctrl, 'after edits.redo');

          // 6. Test SelectionManager selectAll (allExcept mode) + removal!
          ctrl.selection.selectAllExcept();
          ctrl.remove('r1');
          ctrl.selection.select('r2', state: Tristate.no);
          expect(ctrl.selection.isSelected('r2'), isFalse);

          // 7. Clear filters & search, expand all, replaceAll.
          filter.clear();
          projection.expandAll();
          oracle.verify('clear filters + expandAll');
          _verifyCellSearchOracle(cellSearch, ctrl, 'clear filters');

          ctrl.replaceAll(_buildSeedRows(count: 20));
          oracle.verify('replaceAll');
          _verifyCellSearchOracle(cellSearch, ctrl, 'replaceAll');
        } finally {
          oracle.dispose();
          projection.dispose();
          highlights.dispose();
          cellSearch.dispose();
          edits.dispose();
          ctrl.dispose();
          aggregations.dispose();
          filter.close();
          sort.close();
          group.close();
        }
      },
    );

    test(
      'Scenario 2: CollectionProjection sectionHeaderIndexAt / '
      'sectionEndIndexAt / loadMore / treeInGroups incremental diff parity',
      () {
        final groupTeam = GroupOption<_Row, String>(
          id: 'team',
          valueBuilder: (r) => r.team,
        );
        final groupStatus = GroupOption<_Row, String>(
          id: 'status',
          valueBuilder: (r) => r.status,
          order: 1,
        );
        final group = GroupManager<_Row>(options: [groupTeam, groupStatus])
          ..add(groupTeam)
          ..add(groupStatus);
        final ctrl = CollectionController<_Row>(
          keyOf: (r) => r.id,
          parentKeyOf: (r) => r.parentId,
          treeInGroups: true,
          group: group,
        )..addAll(_buildSeedRows(count: 32));

        // Hint pagination on outer AND inner sections.
        final groupIds = <String>[];
        void collectIds(Node<_Row> node) {
          for (final child in node.children) {
            groupIds.add(child.id);
            collectIds(child);
          }
        }

        collectIds(ctrl.root);
        expect(groupIds.length, greaterThan(4));
        for (var i = 0; i < groupIds.length; i++) {
          if (i.isEven) {
            ctrl.pagination.setHint(groupIds[i], hasMore: true);
          }
        }

        final projection = CollectionProjection<_Row>(
          controller: ctrl,
          loadMore: true,
        );
        final oracle = _ProjectionOracle(projection);

        try {
          oracle.verify('initial 2-level grouped tree with loadMore hints');

          // Confirm loadMore rows appear for hinted expanded sections.
          final loadMoreSections = [
            for (var i = 0; i < projection.totalSlots; i++)
              ?projection.loadMoreAt(i),
          ];
          expect(loadMoreSections, isNotEmpty);

          // Collapse each hinted section -> its loadMore row must disappear;
          // re-expand -> its loadMore row must reappear in exact order!
          for (final id in groupIds.take(6)) {
            projection.collapse(id);
            oracle.verify('collapse $id');
            expect(
              [
                for (var i = 0; i < projection.totalSlots; i++)
                  if (projection.loadMoreAt(i) == id) i,
              ],
              isEmpty,
              reason: 'collapsed section $id must not emit loadMore slot',
            );
          }

          // Mark one collapsed section exhausted BEFORE re-expanding it!
          final exhaustedId = groupIds.first;
          ctrl.pagination
            ..register(exhaustedId)
            ..complete(exhaustedId, nextToken: const EndToken());
          for (final id in groupIds.take(6)) {
            projection.expand(id);
            oracle.verify('expand $id');
          }
          expect(
            [
              for (var i = 0; i < projection.totalSlots; i++)
                if (projection.loadMoreAt(i) == exhaustedId) i,
            ],
            isEmpty,
            reason: 'exhausted section must not emit loadMore after expand',
          );

          // Collapse & expand tree branches inside groups.
          for (var i = 0; i < projection.totalSlots; i++) {
            final treeInfo = projection.treeAt(i);
            if (treeInfo != null && treeInfo.isBranch) {
              final item = projection.getItem(i)!;
              projection.collapse(item.id);
              oracle.verify('collapse tree branch ${item.id} inside group');
              projection.expand(item.id);
              oracle.verify('expand tree branch ${item.id} inside group');
              break;
            }
          }
        } finally {
          oracle.dispose();
          projection.dispose();
          ctrl.dispose();
          group.close();
        }
      },
    );

    test(
      'Scenario 3: Sliced async rebuild interrupted mid-slice by mutations, '
      'filter/sort/group changes, restoreState, replaceAll, and dispose',
      () async {
        final sliceGates = <Completer<void>>[];
        Future<void> controlledYield() {
          final gate = Completer<void>();
          sliceGates.add(gate);
          return gate.future;
        }

        void releaseOneSlice() {
          if (sliceGates.isNotEmpty) {
            sliceGates.removeAt(0).complete();
          }
        }

        Future<void> drainAllSlices(CollectionController<_Row> ctrl) async {
          var guard = 0;
          while (ctrl.isRebuilding || sliceGates.isNotEmpty) {
            expect(guard++, lessThan(500), reason: 'sliced rebuild hung!');
            if (sliceGates.isNotEmpty) {
              releaseOneSlice();
            }
            await Future<void>.delayed(Duration.zero);
          }
        }

        final teamFilter = Filter<_Row, String>(
          id: 'team',
          test: (r, v) => r.team == v,
        );
        final filter = FilterManager<_Row>(filters: [teamFilter]);
        final sortScore = ValueSortOption<_Row, int>(
          id: 'score',
          sortIdentifier: (r) => r.score,
        );
        final sort = SortManager<_Row>(options: [sortScore]);
        final groupTeam = GroupOption<_Row, String>(
          id: 'team',
          valueBuilder: (r) => r.team,
        );
        final group = GroupManager<_Row>(options: [groupTeam]);

        final ctrl = CollectionController<_Row>(
          keyOf: (r) => r.id,
          filter: filter,
          sort: sort,
          group: group,
          sliceThreshold: 20,
          sliceBudget: Duration.zero,
          yieldSlice: controlledYield,
        );
        final projection = CollectionProjection<_Row>(controller: ctrl);
        final oracle = _ProjectionOracle(projection);
        final cellSearch = CellSearch<_Row>.collection(
          ctrl,
          textOf: (r, f) => f == 'title' ? r.title : null,
        );

        try {
          // Seed 60 rows -> triggers sliced rebuild.
          ctrl.addAll(_buildSeedRows(count: 60, withTree: false));
          await drainAllSlices(ctrl);
          oracle.verify('initial sliced settle');

          // Capture snapshot in grouped + sorted + collapsed state.
          sortScore
            ..toggle()
            ..toggle();
          group.add(groupTeam);
          await drainAllSlices(ctrl);
          projection.collapse('team:Apollo');
          final savedSnapshot = ctrl.captureState();
          oracle.verify('snapshot captured');

          // Start a fresh sliced rebuild by changing filter & disabling group.
          groupTeam.enabled = false;
          teamFilter.add('Borealis');
          await Future<void>.delayed(Duration.zero);
          expect(ctrl.isRebuilding, isTrue);

          // Pause mid-slice and bombard with mutations + reads!
          releaseOneSlice();
          await Future<void>.delayed(Duration.zero);
          ctrl.add(
            const (
              id: 'mid-1',
              parentId: null,
              team: 'Borealis',
              status: 'doing',
              priority: 1,
              score: 999,
              title: 'Mid-slice insert Borealis',
            ),
          );
          ctrl.remove('r1');
          ctrl.upsert(
            const (
              id: 'r5',
              parentId: null,
              team: 'Apollo',
              status: 'done',
              priority: 1,
              score: 500,
              title: 'Mid-slice upsert Apollo',
            ),
          );
          cellSearch.search('Mid-slice', fields: const ['title']);
          // Reading projection & cellSearch mid-slice must not crash!
          expect(projection.totalSlots, greaterThanOrEqualTo(0));

          // Interrupt mid-slice with restoreState(savedSnapshot)!
          ctrl.restoreState(savedSnapshot);
          await Future<void>.delayed(Duration.zero);

          // Let slices finish and verify exact parity with fresh oracle!
          await drainAllSlices(ctrl);
          oracle.verify('after mid-slice mutations + restoreState');
          _verifyCellSearchOracle(cellSearch, ctrl, 'after mid-slice restore');

          // Confirm Apollo collapse from deferred _pendingCollapse applied!
          final apolloNode = ctrl.root.child('team:Apollo');
          expect(apolloNode?.isCollapsed, isTrue);

          // Trigger another sliced rebuild and interrupt with replaceAll!
          teamFilter.add('Cascade');
          await Future<void>.delayed(Duration.zero);
          ctrl.replaceAll(_buildSeedRows(count: 35, withTree: false));
          await drainAllSlices(ctrl);
          oracle.verify('after mid-slice replaceAll');

          // Trigger one final sliced rebuild and DISPOSE mid-slice!
          sort.clearSorts();
          teamFilter.clear();
          final settledFuture = ctrl.whenSettled();
          await Future<void>.delayed(Duration.zero);
          ctrl.dispose();
          await settledFuture.timeout(const Duration(seconds: 2));
          // Release remaining pending slice gates after dispose -> no crash!
          while (sliceGates.isNotEmpty) {
            releaseOneSlice();
          }
          await Future<void>.delayed(Duration.zero);
          expect(projection.totalSlots, 0);
        } finally {
          oracle.dispose();
          projection.dispose();
          cellSearch.dispose();
          if (!ctrl.isDisposed) ctrl.dispose();
          filter.close();
          sort.close();
          group.close();
        }
      },
    );

    test(
      'Scenario 4: Backend-grouped pagination concurrent edge/section loads, '
      'error -> retry, collapse mid-fetch, and resetAll/refresh race drops '
      'stale responses',
      () async {
        final pendingRequests = <String, Completer<PageResponse<_Row>>>{};
        final requestedIds = <String>[];

        Future<PageResponse<_Row>> loader(PageRequest request) {
          requestedIds.add(request.edge.id);
          final completer = Completer<PageResponse<_Row>>();
          pendingRequests['${request.edge.id}#${requestedIds.length}'] =
              completer;
          return completer.future;
        }

        final groupTeam = GroupOption<_Row, String>(
          id: 'team',
          valueBuilder: (r) => r.team,
        );
        final group = GroupManager<_Row>(options: [groupTeam])..add(groupTeam);
        final ctrl = CollectionController<_Row>(
          keyOf: (r) => r.id,
          group: group,
          dataLoader: loader,
          defaultPageSize: 4,
        );
        final projection = CollectionProjection<_Row>(
          controller: ctrl,
          loadMore: true,
        );
        final oracle = _ProjectionOracle(projection);

        try {
          // 1. Initial trailing page with section hints for Apollo & Borealis.
          final initialFuture = ctrl.load();
          expect(pendingRequests.length, 1);
          pendingRequests.values.first.complete(
            const PageResponse<_Row>(
              items: [
                (
                  id: 'a1',
                  parentId: null,
                  team: 'Apollo',
                  status: 'todo',
                  priority: 1,
                  score: 10,
                  title: 'Apollo 1',
                ),
                (
                  id: 'b1',
                  parentId: null,
                  team: 'Borealis',
                  status: 'todo',
                  priority: 2,
                  score: 20,
                  title: 'Borealis 1',
                ),
              ],
              nextToken: OffsetToken(2),
              childHints: {
                'team:Apollo': true,
                'team:Borealis': true,
                'team:Cascade': true,
              },
            ),
          );
          await initialFuture;
          oracle.verify('initial paged load with hints');

          // 2. Fire concurrent loads on Apollo AND Borealis simultaneously!
          final apolloKeyBefore = pendingRequests.length;
          final apolloFuture = ctrl.loadChildren('team:Apollo');
          final borealisFuture = ctrl.loadChildren('team:Borealis');
          expect(pendingRequests.length, apolloKeyBefore + 2);
          expect(ctrl.pagination.isLoading('team:Apollo'), isTrue);
          expect(ctrl.pagination.isLoading('team:Borealis'), isTrue);

          final keys = pendingRequests.keys.toList();
          final apolloCompleter = pendingRequests[keys[apolloKeyBefore]]!;
          final borealisCompleter = pendingRequests[keys[apolloKeyBefore + 1]]!;

          // Collapse Apollo MID-FETCH!
          projection.collapse('team:Apollo');
          oracle.verify('collapse Apollo mid-fetch');

          // Complete Apollo while collapsed & FAIL Borealis!
          apolloCompleter.complete(
            const PageResponse<_Row>(
              items: [
                (
                  id: 'a2',
                  parentId: null,
                  team: 'Apollo',
                  status: 'doing',
                  priority: 1,
                  score: 30,
                  title: 'Apollo 2',
                ),
              ],
              nextToken: EndToken(),
            ),
          );
          borealisCompleter.completeError(Exception('Borealis 503'));
          await apolloFuture;
          await expectLater(borealisFuture, throwsException);

          expect(ctrl.pagination.isExhausted('team:Apollo'), isTrue);
          expect(ctrl.pagination.hasError('team:Borealis'), isTrue);

          // Re-expand Apollo -> a2 appears and Apollo loadMore slot is gone!
          projection.expand('team:Apollo');
          oracle.verify('expand Apollo after mid-fetch completion');
          expect(ctrl['a2'], isNotNull);

          // Retry Borealis -> succeeds!
          final retryIdx = pendingRequests.length;
          final retryFuture = ctrl.loadChildren('team:Borealis');
          pendingRequests[pendingRequests.keys.elementAt(retryIdx)]!.complete(
            const PageResponse<_Row>(
              items: [
                (
                  id: 'b2',
                  parentId: null,
                  team: 'Borealis',
                  status: 'done',
                  priority: 1,
                  score: 40,
                  title: 'Borealis 2',
                ),
              ],
              nextToken: EndToken(),
            ),
          );
          await retryFuture;
          expect(ctrl.pagination.hasError('team:Borealis'), isFalse);
          expect(ctrl['b2'], isNotNull);
          oracle.verify('Borealis retry succeeded');

          // 3. Race: start trailing load -> call refresh() mid-flight ->
          //    complete stale trailing load LATE -> verify stale items dropped!
          final staleIdx = pendingRequests.length;
          final staleTrailing = ctrl.load();
          final staleCompleter =
              pendingRequests[pendingRequests.keys.elementAt(staleIdx)]!;

          final refreshIdx = pendingRequests.length;
          final refreshFuture = ctrl.refresh();
          final refreshCompleter =
              pendingRequests[pendingRequests.keys.elementAt(refreshIdx)]!;

          // Stale response arrives BEFORE refresh completes; refresh handed
          // over staleTrailing so it settles only once refresh completes, and
          // the stale page's items must never land.
          staleCompleter.complete(
            const PageResponse<_Row>(
              items: [
                (
                  id: 'stale-ghost',
                  parentId: null,
                  team: 'Apollo',
                  status: 'todo',
                  priority: 4,
                  score: 1,
                  title: 'Stale Ghost',
                ),
              ],
              nextToken: OffsetToken(99),
            ),
          );
          await Future<void>.delayed(Duration.zero);
          expect(ctrl['stale-ghost'], isNull);

          // Fresh refresh completes cleanly.
          refreshCompleter.complete(
            const PageResponse<_Row>(
              items: [
                (
                  id: 'fresh-1',
                  parentId: null,
                  team: 'Apollo',
                  status: 'done',
                  priority: 1,
                  score: 100,
                  title: 'Fresh 1',
                ),
              ],
              nextToken: EndToken(),
            ),
          );
          await Future.wait([staleTrailing, refreshFuture]);
          expect(ctrl['stale-ghost'], isNull);
          expect(ctrl['fresh-1'], isNotNull);
          expect(ctrl.length, 1);
          oracle.verify('after stale trailing + refresh race');
        } finally {
          oracle.dispose();
          projection.dispose();
          ctrl.dispose();
          group.close();
        }
      },
    );

    test(
      'Scenario 5: CollectionSnapshot JSON & query-string round-trip and '
      'resilience under corrupted / partial / malformed payloads',
      () {
        final teamFilter = Filter<_Row, String>(
          id: 'team',
          test: (r, v) => r.team == v,
        );
        final filter = FilterManager<_Row>(filters: [teamFilter]);
        final sortScore = ValueSortOption<_Row, int>(
          id: 'score',
          sortIdentifier: (r) => r.score,
        );
        final sort = SortManager<_Row>(options: [sortScore]);
        final groupTeam = GroupOption<_Row, String>(
          id: 'team',
          valueBuilder: (r) => r.team,
        );
        final group = GroupManager<_Row>(options: [groupTeam]);
        final ctrl = CollectionController<_Row>(
          keyOf: (r) => r.id,
          filter: filter,
          sort: sort,
          group: group,
        )..addAll(_buildSeedRows(count: 16, withTree: false));

        try {
          teamFilter.add('Apollo');
          sortScore
            ..toggle()
            ..toggle();
          group.add(groupTeam);
          ctrl.selection.select('r0');
          ctrl.root.child('team:Apollo')?.collapse();

          final snap = ctrl.captureState();
          final jsonRoundTrip = CollectionSnapshot.fromJson(snap.toJson());
          final queryRoundTrip = CollectionSnapshot.fromQueryString(
            snap.toQueryString(),
          );
          expect(jsonRoundTrip.toJson(), snap.toJson());
          expect(queryRoundTrip.filter, isNotNull);

          // Adversarial corrupted / partial / wrong-type JSON payloads must
          // never crash with uncaught TypeError!
          final corruptPayloads = <Map<String, dynamic>>[
            <String, dynamic>{},
            <String, dynamic>{
              'filter': 'not-a-map',
              'sort': 123,
              'group': ['unexpected'],
              'selection': true,
              'collapse': 4.5,
              'pagination': 'garbage',
            },
            <String, dynamic>{
              'filter': <Object?, Object?>{
                'team': ['Apollo'],
                'bad': 'not-a-list',
                7: ['ignored'],
              },
              'sort': <Object?, Object?>{
                'sorts': [
                  'bad-entry',
                  <Object?, Object?>{'id': 42, 'order': 'asc'},
                  <Object?, Object?>{'id': 'score', 'order': 123},
                  <Object?, Object?>{'id': 'score', 'order': 'desc'},
                ],
              },
              'group': <Object?, Object?>{
                'activeIds': [1, null, 'team'],
                'orders': <Object?, Object?>{'team': 0, 'bad': 'x', 7: 1},
                'sortOrders': <Object?, Object?>{'team': 'desc', 'bad': 99},
              },
              'selection': <Object?, Object?>{
                'keys': [null, 42, 'r0'],
                'inverted': 'yes',
              },
              'collapse': <Object?, Object?>{
                'collapsedIds': [null, 123, 'Apollo'],
              },
              'pagination': <Object?, Object?>{
                'offsets': <Object?, Object?>{'trailing': 'bad', 'a': 5},
              },
            },
            <String, dynamic>{
              'sort': <String, dynamic>{'sorts': 'not-a-list'},
              'group': <String, dynamic>{
                'activeIds': 'not-a-list',
                'orders': 'not-a-map',
              },
              'selection': <String, dynamic>{
                'inverted': true,
                'excluded': [123, null, 'r1'],
              },
              'collapse': <String, dynamic>{'collapsedIds': 'not-a-list'},
            },
            <String, dynamic>{
              'selection': <String, dynamic>{
                'inverted': true,
                'excluded': 'not-a-list',
              },
            },
          ];

          for (final payload in corruptPayloads) {
            final parsed = CollectionSnapshot.fromJson(payload);
            ctrl.restoreState(parsed);
          }

          // Verify valid sub-entries survive alongside malformed siblings.
          final mixed = CollectionSnapshot.fromJson(corruptPayloads[2]);
          expect(mixed.filter?['team'], ['Apollo']);
          expect(mixed.sort?.entries.map((e) => e.id).toList(), [
            'score',
            'score',
          ]);
          expect(mixed.group?.activeIds, ['team']);
          expect(mixed.group?.orders['team'], 0);
          expect(mixed.selection?.keys, {'r0'});
          expect(mixed.collapse?.collapsedIds, {'Apollo'});
          expect(mixed.pagination?['a'], 5);

          final invertedMixed = CollectionSnapshot.fromJson(corruptPayloads[3]);
          expect(invertedMixed.selection?.inverted, isTrue);
          expect(invertedMixed.selection?.keys, {'r1'});

          // Corrupted query strings must also parse & restore safely.
          for (final badQuery in const [
            '',
            '===&&&???',
            'filter=%ZZinvalid&sort=score:unknown_dir&page=-999',
            'collapse=a,b,&sel=r0,r999999&group=unknown_group',
          ]) {
            final parsed = CollectionSnapshot.fromQueryString(badQuery);
            ctrl.restoreState(parsed);
          }
        } finally {
          ctrl.dispose();
          filter.close();
          sort.close();
          group.close();
        }
      },
    );

    test(
      'Scenario 6: Deterministic 500-step seeded chaos-monkey fuzzer across '
      'all managers with full Projection + CellSearch oracle',
      () async {
        final rng = math.Random(20261207);
        final teamFilter = Filter<_Row, String>(
          id: 'team',
          test: (r, v) => r.team == v,
        );
        final statusFilter = Filter<_Row, String>(
          id: 'status',
          test: (r, v) => r.status == v,
        );
        final search = SearchFilter<_Row>(
          valuesRetriever: (r) => [r.title, r.team],
        );
        final filter = FilterManager<_Row>(
          filters: [teamFilter, statusFilter, search],
        );
        final sortPriority = ValueSortOption<_Row, int>(
          id: 'priority',
          sortIdentifier: (r) => r.priority,
        );
        final sortScore = ValueSortOption<_Row, int>(
          id: 'score',
          sortIdentifier: (r) => r.score,
        );
        final sort = SortManager<_Row>(options: [sortPriority, sortScore]);
        final groupTeam = GroupOption<_Row, String>(
          id: 'team',
          valueBuilder: (r) => r.team,
        );
        final groupStatus = GroupOption<_Row, String>(
          id: 'status',
          valueBuilder: (r) => r.status,
          order: 1,
        );
        final group = GroupManager<_Row>(options: [groupTeam, groupStatus]);
        final ctrl = CollectionController<_Row>(
          keyOf: (r) => r.id,
          parentKeyOf: (r) => r.parentId,
          treeInGroups: true,
          filter: filter,
          sort: sort,
          group: group,
        )..addAll(_buildSeedRows(count: 30));

        final projection = CollectionProjection<_Row>(
          controller: ctrl,
          loadMore: true,
        );
        final oracle = _ProjectionOracle(projection);
        final edits = CollectionEdits<_Row>(ctrl);
        final cellSearch = CellSearch<_Row>.collection(
          ctrl,
          textOf: (r, field) => switch (field) {
            'title' => r.title,
            'team' => r.team,
            'status' => r.status,
            _ => null,
          },
        );
        var nextId = 100;
        CollectionSnapshot? saved;

        _Row randomRow({String? id}) {
          final team = _teams[rng.nextInt(_teams.length)];
          final status = _statuses[rng.nextInt(_statuses.length)];
          String? parentId;
          if (ctrl.sourceItems.isNotEmpty && rng.nextInt(3) == 0) {
            final candidates = ctrl.sourceItems
                .where((r) => r.team == team && r.id != id)
                .toList();
            if (candidates.isNotEmpty) {
              parentId = candidates[rng.nextInt(candidates.length)].id;
            }
          }
          final rowId = id ?? 'c${nextId++}';
          return (
            id: rowId,
            parentId: parentId,
            team: team,
            status: status,
            priority: rng.nextInt(4) + 1,
            score: rng.nextInt(100) + 1,
            title: 'Chaos $rowId $team $status',
          );
        }

        try {
          for (var step = 0; step < 500; step++) {
            final op = rng.nextInt(18);
            switch (op) {
              case 0: // add
                ctrl.add(randomRow());
              case 1: // upsert existing or new
                final existing = ctrl.sourceItems.isEmpty || rng.nextBool()
                    ? null
                    : ctrl.sourceItems
                          .elementAt(rng.nextInt(ctrl.sourceItems.length))
                          .id;
                ctrl.upsert(randomRow(id: existing));
              case 2: // remove
                if (ctrl.sourceItems.isNotEmpty) {
                  final target = ctrl.sourceItems
                      .elementAt(rng.nextInt(ctrl.sourceItems.length))
                      .id;
                  ctrl.remove(target);
                }
              case 3: // move
                if (ctrl.sourceItems.length >= 2) {
                  final from = rng.nextInt(ctrl.sourceItems.length);
                  final to = rng.nextInt(ctrl.sourceItems.length);
                  ctrl.move(from, to);
                }
              case 4: // applyDiff
                final removals = <String>[
                  if (ctrl.sourceItems.isNotEmpty)
                    ctrl.sourceItems
                        .elementAt(rng.nextInt(ctrl.sourceItems.length))
                        .id,
                ];
                ctrl.applyDiff(
                  upserts: [randomRow(), randomRow()],
                  removals: removals,
                );
              case 5: // toggle team filter
                final team = _teams[rng.nextInt(_teams.length)];
                if (teamFilter.values.contains(team)) {
                  teamFilter.remove(team);
                } else {
                  teamFilter.add(team);
                }
              case 6: // toggle status filter or clear
                if (rng.nextBool()) {
                  statusFilter.clear();
                } else {
                  statusFilter.add(_statuses[rng.nextInt(_statuses.length)]);
                }
              case 7: // search query
                search.query = const [
                  '',
                  'Apollo',
                  'Chaos',
                  'done',
                  'zzz_no_match',
                ][rng.nextInt(5)];
              case 8: // sort mutation
                switch (rng.nextInt(3)) {
                  case 0:
                    sortPriority.toggle();
                  case 1:
                    sortScore.toggle();
                  default:
                    sort.clearSorts();
                }
              case 9: // group mutation
                switch (rng.nextInt(4)) {
                  case 0:
                    if (!group.options.contains(groupTeam)) {
                      group.add(groupTeam);
                    }
                  case 1:
                    if (!group.options.contains(groupStatus)) {
                      group.add(groupStatus);
                    }
                  case 2:
                    if (group.options.isNotEmpty) {
                      group.remove(group.options.last.id);
                    }
                  default:
                    group.clear();
                }
              case 10: // collapse/expand visible header or tree branch
                if (projection.totalSlots > 0) {
                  final idx = rng.nextInt(projection.totalSlots);
                  if (projection.headerAt(idx) case final h?) {
                    projection.toggleCollapse(h.groupId);
                  } else if (projection.treeAt(idx)?.isBranch ?? false) {
                    projection.toggleCollapse(projection.getItem(idx)!.id);
                  }
                }
              case 11: // expandAll / collapseAll
                if (rng.nextBool()) {
                  projection.expandAll();
                } else {
                  projection.collapseAll();
                }
              case 12: // selection
                if (ctrl.items.isNotEmpty) {
                  final key = ctrl.keyOf(
                    ctrl.items.elementAt(rng.nextInt(ctrl.items.length)),
                  );
                  switch (rng.nextInt(4)) {
                    case 0:
                      ctrl.selection.select(key);
                    case 1:
                      if (ctrl.selection.isSelected(key)) {
                        ctrl.selection.select(key, state: Tristate.no);
                      } else {
                        ctrl.selection.select(key);
                      }
                    case 2:
                      ctrl.selection.selectAllExcept();
                    default:
                      ctrl.selection.clear();
                  }
                }
              case 13: // CollectionEdits setField
                if (ctrl.sourceItems.isNotEmpty) {
                  final key = ctrl.sourceItems
                      .elementAt(rng.nextInt(ctrl.sourceItems.length))
                      .id;
                  edits.setField(
                    key,
                    'score',
                    rng.nextInt(100) + 1,
                    read: (r) => r.score,
                    write: (r, v) => (
                      id: r.id,
                      parentId: r.parentId,
                      team: r.team,
                      status: r.status,
                      priority: r.priority,
                      score: v! as int,
                      title: r.title,
                    ),
                  );
                }
              case 14: // edits undo / redo / accept
                if (edits.canUndo && rng.nextBool()) {
                  await edits.undo();
                } else if (edits.canRedo && rng.nextBool()) {
                  await edits.redo();
                } else {
                  edits.accept();
                }
              case 15: // CellSearch query & step
                cellSearch.search(
                  const ['', 'Apollo', 'Chaos', 'doing', 'Item'][rng.nextInt(
                    5,
                  )],
                  fields: const ['title', 'team', 'status'],
                );
                if (cellSearch.count > 0) {
                  cellSearch.next();
                  cellSearch.previous();
                }
              case 16: // snapshot capture / restore
                if (saved == null || rng.nextBool()) {
                  saved = ctrl.captureState();
                } else {
                  ctrl.restoreState(saved);
                }
              default: // batch mutation + pagination hint toggle
                ctrl.batch(() {
                  ctrl.add(randomRow());
                  if (ctrl.sourceItems.length > 5) {
                    ctrl.remove(ctrl.sourceItems.first.id);
                  }
                });
                final hintTarget = _teams[rng.nextInt(_teams.length)];
                if (rng.nextBool()) {
                  ctrl.pagination
                    ..reset(hintTarget)
                    ..setHint(hintTarget, hasMore: true);
                } else {
                  ctrl.pagination
                    ..register(hintTarget)
                    ..complete(hintTarget, nextToken: const EndToken());
                }
            }

            // Every 5 steps run full fresh oracle; every step check replayed
            // delta parity & section invariants!
            oracle.verify(
              'chaos step $step (op=$op)',
              checkFreshOracle: step % 5 == 0,
            );
            if (step % 10 == 0) {
              _verifyCellSearchOracle(cellSearch, ctrl, 'chaos step $step');
            }
          }
          // Final full oracle verification.
          oracle.verify('chaos final', checkFreshOracle: true);
          _verifyCellSearchOracle(cellSearch, ctrl, 'chaos final');
        } finally {
          oracle.dispose();
          projection.dispose();
          cellSearch.dispose();
          edits.dispose();
          ctrl.dispose();
          filter.close();
          sort.close();
          group.close();
        }
      },
    );

    test(
      'Scenario 7: Multi-value GroupOption.multi + Projection + CellSearch + '
      'HighlightRules (top/aboveAverage/barFraction) + AggregationManager '
      'under live tag mutations',
      () {
        final tagsById = <String, List<String>>{
          'r0': ['ui', 'perf'],
          'r1': ['perf', 'p0'],
          'r2': ['ui', 'p0', 'security'],
          'r3': ['security'],
          'r4': ['ui', 'perf', 'p0'],
          'r5': [],
        };
        final rows = [
          for (var i = 0; i < 6; i++)
            (
              id: 'r$i',
              parentId: null,
              team: _teams[i % _teams.length],
              status: _statuses[i % _statuses.length],
              priority: (i % 4) + 1,
              score: (i + 1) * 100,
              title: 'Tagged ticket #$i',
            ),
        ];

        final tagsGroup = GroupOption<_Row, String>.multi(
          id: 'tags',
          valuesBuilder: (r) => tagsById[r.id] ?? const [],
        );
        final group = GroupManager<_Row>(options: [tagsGroup]);
        final sortScore = SortOption<_Row, int>(
          id: 'score',
          sortIdentifier: (r) => r.score,
        )..toggle();
        final sort = SortManager<_Row>(options: [sortScore]);
        final aggregations = AggregationManager<_Row>(
          aggregations: [
            Aggregation.sum<_Row>(
              id: 'totalScore',
              valueGetter: (r) => r.score,
            ),
            Aggregation.count<_Row>(id: 'count'),
          ],
        );

        final ctrl = CollectionController<_Row>(
          keyOf: (r) => r.id,
          sort: sort,
          group: group,
        );
        final projection = CollectionProjection<_Row>(
          controller: ctrl,
          aggregations: aggregations,
        );
        final oracle = _ProjectionOracle(projection);
        final cellSearch = CellSearch<_Row>.collection(
          ctrl,
          textOf: (r, f) => f == 'title' ? r.title : null,
        );
        final highlights = HighlightRules<_Row, String>.collection(
          ctrl,
          valueOf: (r, f) => f == 'score' ? r.score : null,
          rules: [
            const HighlightRule<String>(
              field: 'score',
              condition: HighlightCondition.top(2),
              style: 'top2',
            ),
            const HighlightRule<String>(
              field: 'score',
              condition: HighlightCondition.aboveAverage(),
              style: 'aboveAvg',
            ),
          ],
        );

        try {
          ctrl.addAll(rows);
          expect(projection.hasMultiValueSections, isTrue);
          oracle.verify('multi-value initial');

          // r2 appears in 3 sections (ui, p0, security).
          final r2Slots = [
            for (var i = 0; i < projection.totalSlots; i++)
              if (projection.getItem(i)?.id == 'r2') i,
          ];
          expect(r2Slots.length, 3);

          // HighlightRules top(2) + aboveAverage + barFraction checks.
          expect(
            highlights.rulesAt(ctrl['r5']!, 'score').map((r) => r.style),
            containsAll(['top2', 'aboveAvg']),
          );
          expect(highlights.barFraction(ctrl['r5']!, 'score'), 1.0);
          expect(
            highlights.barFraction(ctrl['r0']!, 'score'),
            closeTo(100 / 600, 1e-9),
          );

          // CellSearch across multi-value grouped items finds each visible
          // occurrence (3 sections: ui, p0, security).
          cellSearch.search('ticket #2', fields: const ['title']);
          expect(cellSearch.count, 3);
          _verifyCellSearchOracle(cellSearch, ctrl, 'multi-value search');

          // Mutate r2's tags live: remove 'p0', add 'infra', and bump score!
          tagsById['r2'] = ['ui', 'security', 'infra'];
          ctrl.update(
            'r2',
            (r) => (
              id: r.id,
              parentId: null,
              team: r.team,
              status: r.status,
              priority: 1,
              score: 9999,
              title: 'Tagged ticket #2 promoted',
            ),
          );
          oracle.verify('multi-value tag mutation + score bump');
          _verifyCellSearchOracle(cellSearch, ctrl, 'after tag mutation');
          expect(highlights.barFraction(ctrl['r2']!, 'score'), 1.0);
          expect(
            highlights.rulesAt(ctrl['r2']!, 'score').map((r) => r.style),
            containsAll(['top2', 'aboveAvg']),
          );

          // Collapse one section while same item remains visible in others.
          projection.collapse('tags:ui');
          oracle.verify('multi-value collapse ui');

          // Remove r4 (in 3 sections) & add r6 with 2 tags.
          tagsById['r6'] = ['infra', 'p0'];
          ctrl.applyDiff(
            upserts: const [
              (
                id: 'r6',
                parentId: null,
                team: 'Apollo',
                status: 'todo',
                priority: 1,
                score: 50,
                title: 'Tagged ticket #6',
              ),
            ],
            removals: const ['r4'],
          );
          oracle.verify('multi-value applyDiff');
          _verifyCellSearchOracle(cellSearch, ctrl, 'after multi-value diff');

          // Verify summary aggregates deduplicate multi-value items (each item
          // counted once, matching sourceItems, not flattened multi-group rows)
          final summary = projection.totalAggregates;
          expect(summary, isNotNull);
          expect(summary!['count'], ctrl.sourceItems.length);
          expect(
            summary['totalScore'],
            ctrl.sourceItems.fold<int>(0, (sum, r) => sum + r.score),
          );
        } finally {
          oracle.dispose();
          projection.dispose();
          cellSearch.dispose();
          highlights.dispose();
          aggregations.close();
          ctrl.dispose();
          sort.close();
          group.close();
        }
      },
    );

    test(
      'Scenario 8: CollectionEdits overlapping unawaited undo/redo/revert, '
      'nested transactions, re-entrant listener edits, external removals, '
      'and dispose mid-queue',
      () async {
        final ctrl = CollectionController<_Row>(keyOf: (r) => r.id);
        final edits = CollectionEdits<_Row>(ctrl);
        final projection = CollectionProjection<_Row>(controller: ctrl);
        final oracle = _ProjectionOracle(projection);

        try {
          ctrl.addAll(_buildSeedRows(count: 10, withTree: false));
          oracle.verify('edits seed');

          // Nested transactions collapse into a single undoable step.
          void setScore(String id, int score) {
            edits.setField(
              id,
              'score',
              score,
              read: (r) => r.score,
              write: (r, v) => (
                id: r.id,
                parentId: r.parentId,
                team: r.team,
                status: r.status,
                priority: r.priority,
                score: v! as int,
                title: r.title,
              ),
            );
          }

          edits.transaction(() {
            setScore('r0', 1001);
            edits.transaction(() {
              setScore('r1', 2002);
              edits.add(
                const (
                  id: 'tx-added',
                  parentId: null,
                  team: 'Apollo',
                  status: 'todo',
                  priority: 1,
                  score: 3003,
                  title: 'Added in nested tx',
                ),
              );
            });
          });
          expect(ctrl['r0']!.score, 1001);
          expect(ctrl['r1']!.score, 2002);
          expect(ctrl['tx-added'], isNotNull);
          expect(edits.dirtyKeys, containsAll(['r0', 'r1', 'tx-added']));
          oracle.verify('after nested transaction');

          // Accept clean baseline, then make 3 edits and fire overlapping
          // unawaited undo/redo/undo/revert calls in rapid succession!
          edits.accept();
          expect(edits.isDirty, isFalse);

          for (var step = 1; step <= 3; step++) {
            setScore('r2', 5000 + step);
          }
          expect(ctrl['r2']!.score, 5003);

          // Re-entrant listener that performs an edit when first undo notifies.
          var reentered = false;
          void listener() {
            if (!reentered) {
              reentered = true;
              setScore('r3', 7777);
            }
          }

          edits.addChangeListener(listener);
          final f1 = edits.undo();
          final f2 = edits.undo();
          final f3 = edits.redo();
          await Future.wait([f1, f2, f3]);
          edits.removeChangeListener(listener);
          expect(reentered, isTrue);
          expect(ctrl['r3']!.score, 7777);
          oracle.verify('after overlapping undo/redo + re-entrant edit');

          // Externally remove r2 directly on controller, then revert!
          ctrl.remove('r2');
          await edits.revert();
          expect(ctrl['r3']!.score, isNot(7777));
          expect(edits.isDirty, isFalse);
          oracle.verify('after external removal + revert');

          // Queue overlapping operations and dispose mid-queue -> must settle
          // cleanly without throwing unhandled errors!
          setScore('r4', 8888);
          final pendingUndo = edits.undo();
          final pendingRedo = edits.redo();
          edits.dispose();
          await Future.wait([pendingUndo, pendingRedo]);
        } finally {
          oracle.dispose();
          projection.dispose();
          if (!edits.isDisposed) edits.dispose();
          ctrl.dispose();
        }
      },
    );

    test(
      'Scenario 9: Live bindStream & bindEvents with coalescing, errors, '
      'replacement by id, dispose mid-burst + item-tree cycles, late parent '
      'arrival, and reparenting under descendant',
      () async {
        // Part A: Stream bindings (bindStream + bindEvents with coalescing).
        final snapshotStream = StreamController<Iterable<_Row>>();
        final eventStream = StreamController<CollectionStreamEvent<_Row>>();
        final errors = <Object>[];

        final ctrl = CollectionController<_Row>(
          keyOf: (r) => r.id,
          parentKeyOf: (r) => r.parentId,
        );
        final projection = CollectionProjection<_Row>(controller: ctrl);
        final oracle = _ProjectionOracle(projection);

        try {
          var notifyCount = 0;
          ctrl.addChangeListener(() => notifyCount++);

          ctrl
            ..bindStream(
              snapshotStream.stream,
              id: 'feed',
              coalesce: const Duration(milliseconds: 15),
              onError: (e, _) => errors.add(e),
            )
            ..bindEvents(
              eventStream.stream,
              id: 'deltas',
              coalesce: const Duration(milliseconds: 15),
              onError: (e, _) => errors.add(e),
            );

          // Burst 5 snapshots + 1 error inside coalesce window -> only last
          // snapshot applies in a single notification!
          for (var i = 1; i <= 5; i++) {
            snapshotStream.add([
              (
                id: 'n1',
                parentId: null,
                team: 'Apollo',
                status: 'todo',
                priority: 1,
                score: i * 10,
                title: 'Root v$i',
              ),
              // Orphan child whose parent 'n2' hasn't arrived yet!
              (
                id: 'n3',
                parentId: 'n2',
                team: 'Apollo',
                status: 'todo',
                priority: 2,
                score: 30,
                title: 'Orphan waiting for n2',
              ),
            ]);
          }
          snapshotStream.addError(StateError('transient blip'));
          await Future<void>.delayed(const Duration(milliseconds: 40));

          expect(errors, hasLength(1));
          expect(ctrl['n1']!.score, 50);
          expect(ctrl['n3'], isNotNull);
          expect(notifyCount, 1);
          oracle.verify('after coalesced snapshot burst + orphan');

          // Burst delta events: late parent 'n2' arrives -> 'n3' attaches!
          eventStream
            ..add(
              const CollectionStreamUpsert([
                (
                  id: 'n2',
                  parentId: 'n1',
                  team: 'Apollo',
                  status: 'doing',
                  priority: 1,
                  score: 20,
                  title: 'Late parent n2',
                ),
              ]),
            )
            ..add(
              const CollectionStreamDiff(
                upsert: [
                  (
                    id: 'n4',
                    parentId: 'n3',
                    team: 'Apollo',
                    status: 'done',
                    priority: 3,
                    score: 40,
                    title: 'Grandchild n4',
                  ),
                ],
                remove: ['nonexistent-key'],
              ),
            );
          await Future<void>.delayed(const Duration(milliseconds: 40));

          expect(ctrl.length, 4);
          oracle.verify('after late parent arrival (n1 -> n2 -> n3 -> n4)');

          // Part B: Item-tree cycle & self-loop rejection with atomic rollback!
          // Attempting to reparent n1 under its descendant n4 creates a cycle
          // (n1 -> n4 -> n3 -> n2 -> n1): must throw ArgumentError AND leave
          // controller + projection atomically rolled back and uncorrupted!
          expect(
            () => ctrl.update(
              'n1',
              (_) => const (
                id: 'n1',
                parentId: 'n4',
                team: 'Apollo',
                status: 'todo',
                priority: 1,
                score: 50,
                title: 'Cyclic root n1 -> n4',
              ),
            ),
            throwsArgumentError,
          );
          expect(ctrl['n1']!.parentId, isNull);
          expect(ctrl.length, 4);
          oracle.verify('after atomic rollback of cycle n1 -> n4');

          // Self-parented node (self-loop -> self-loop) also rejected
          // atomically without corrupting existing items!
          expect(
            () => ctrl.add(
              const (
                id: 'self-loop',
                parentId: 'self-loop',
                team: 'Apollo',
                status: 'todo',
                priority: 1,
                score: 1,
                title: 'Self loop',
              ),
            ),
            throwsArgumentError,
          );
          expect(ctrl['self-loop'], isNull);
          oracle.verify('after atomic rollback of self-loop node');

          // Remove intermediate parent n2 -> descendants n3/n4 do not crash.
          ctrl.remove('n2');
          oracle.verify('after removing intermediate parent n2');

          // Emit another burst into coalesce buffer and DISPOSE immediately!
          eventStream.add(const CollectionStreamClear());
          ctrl.dispose();
          await Future<void>.delayed(const Duration(milliseconds: 40));
          expect(ctrl.isDisposed, isTrue);
        } finally {
          oracle.dispose();
          projection.dispose();
          if (!ctrl.isDisposed) ctrl.dispose();
          await snapshotStream.close();
          await eventStream.close();
        }
      },
    );
  });
}
