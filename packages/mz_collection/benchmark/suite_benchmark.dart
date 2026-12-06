// Pure-Dart benchmark suite for mz_collection (10k–100k workloads).
// Run VM JIT: dart run benchmark/suite_benchmark.dart
// Run AOT:
//   dart compile exe benchmark/suite_benchmark.dart -o /tmp/mz_bench &&
//   /tmp/mz_bench
// ignore_for_file: avoid_print

import 'dart:async';

import 'package:mz_collection/mz_collection.dart';
import 'package:mz_collection/pagination.dart';

const int _measuredRuns = 7;
const int _warmupRuns = 2;

int _sink = 0;

typedef _Row = ({String id, int group, int subGroup, int amount, String name});
typedef _TreeNode = ({String id, String? parent, int value});

final class _BenchResult {
  const _BenchResult(this.name, this.nsPerOp, this.opsPerSec);
  final String name;
  final double nsPerOp;
  final double opsPerSec;
}

_BenchResult _runSync(
  String name,
  int opsPerRun,
  void Function(int ops) body, {
  int warmupRuns = _warmupRuns,
  int measuredRuns = _measuredRuns,
}) {
  for (var i = 0; i < warmupRuns; i++) {
    body(opsPerRun);
  }
  final samplesNs = <double>[];
  final sw = Stopwatch();
  for (var i = 0; i < measuredRuns; i++) {
    sw
      ..reset()
      ..start();
    body(opsPerRun);
    sw.stop();
    samplesNs.add((sw.elapsedMicroseconds * 1000.0) / opsPerRun);
  }
  samplesNs.sort();
  final medianNs = samplesNs[measuredRuns ~/ 2];
  final opsPerSec = medianNs > 0 ? 1e9 / medianNs : double.infinity;
  return _BenchResult(name, medianNs, opsPerSec);
}

Future<_BenchResult> _runAsync(
  String name,
  int opsPerRun,
  Future<void> Function(int ops) body, {
  int warmupRuns = _warmupRuns,
  int measuredRuns = _measuredRuns,
}) async {
  for (var i = 0; i < warmupRuns; i++) {
    await body(opsPerRun);
  }
  final samplesNs = <double>[];
  final sw = Stopwatch();
  for (var i = 0; i < measuredRuns; i++) {
    sw
      ..reset()
      ..start();
    await body(opsPerRun);
    sw.stop();
    samplesNs.add((sw.elapsedMicroseconds * 1000.0) / opsPerRun);
  }
  samplesNs.sort();
  final medianNs = samplesNs[measuredRuns ~/ 2];
  final opsPerSec = medianNs > 0 ? 1e9 / medianNs : double.infinity;
  return _BenchResult(name, medianNs, opsPerSec);
}

List<_Row> _generateRows(int count) => List<_Row>.generate(
  count,
  (i) => (
    id: '$i',
    group: i % 100,
    subGroup: i % 10,
    amount: (i * 7919) % count,
    name: 'item_${(i * 977) % 10000}',
  ),
);

List<_TreeNode> _generateTree100k() {
  final items = <_TreeNode>[];
  for (var r = 0; r < 1000; r++) {
    items.add((id: 'r$r', parent: null, value: r));
    for (var c = 0; c < 9; c++) {
      items.add((id: 'r$r.$c', parent: 'r$r', value: c));
      for (var g = 0; g < 10; g++) {
        items.add((id: 'r$r.$c.$g', parent: 'r$r.$c', value: g));
      }
    }
  }
  return items;
}

Future<void> main() async {
  final results = <_BenchResult>[];
  final rows10k = _generateRows(10000);
  final rows100k = _generateRows(100000);

  // ==================== 1. Insert / Update / Remove ====================
  results
    ..add(
      _runSync('add_all_10k', 1, (_) {
        final c = CollectionController<_Row>(keyOf: (r) => r.id)
          ..addAll(rows10k);
        _sink += c.length;
        c.dispose();
      }),
    )
    ..add(
      _runSync('add_all_100k', 1, (_) {
        final c = CollectionController<_Row>(keyOf: (r) => r.id)
          ..addAll(rows100k);
        _sink += c.length;
        c.dispose();
      }),
    );

  // Single steady-state mutations on 100k sorted + grouped collection
  {
    final groups = GroupManager<_Row>(
      options: [GroupOption<_Row, int>(id: 'g', valueBuilder: (r) => r.group)],
    );
    final sort = SortManager<_Row>(
      options: [
        ValueSortOption<_Row, int>(
          id: 'amount',
          sortIdentifier: (r) => r.amount,
        ),
      ],
    );
    final c = CollectionController<_Row>(
      keyOf: (r) => r.id,
      group: groups,
      sort: sort,
    )..addAll(rows100k);
    final proj = CollectionProjection<_Row>(controller: c);
    // Warm up lazy per-section key indexes
    for (final s in c.root.children) {
      s
        ..containsKey(s.at(0).id)
        ..indexOfKey(s.at(0).id);
    }

    var seq = 0;
    results
      ..add(
        _runSync('add_single_100k_grouped_sorted', 200, (ops) {
          final start = seq;
          for (var i = 0; i < ops; i++) {
            final id = 'ins_${start + i}';
            c.add((
              id: id,
              group: i % 100,
              subGroup: i % 10,
              amount: i * 13,
              name: 'n$i',
            ));
          }
          seq += ops;
          _sink += proj.totalSlots;
        }),
      )
      ..add(
        _runSync('update_single_100k_grouped_sorted', 200, (ops) {
          for (var i = 0; i < ops; i++) {
            final key = '${1000 + i}';
            c.update(
              key,
              (r) => (
                id: r.id,
                group: r.group,
                subGroup: r.subGroup,
                amount: r.amount + 1,
                name: r.name,
              ),
            );
          }
          _sink += proj.totalSlots;
        }),
      )
      ..add(
        _runSync('remove_single_100k_grouped_sorted', 200, (ops) {
          final base = seq - ops;
          for (var i = 0; i < ops; i++) {
            c.remove('ins_${base + i}');
          }
          seq = base;
          _sink += proj.totalSlots;
        }),
      );

    // Bulk upsert 100 items in 100k
    final bulk100 = List<_Row>.generate(
      100,
      (i) => (
        id: '${5000 + i}',
        group: i % 100,
        subGroup: i % 10,
        amount: i * 31,
        name: 'bulk_$i',
      ),
    );
    results.add(
      _runSync('upsert_bulk_100_in_100k', 10, (ops) {
        for (var i = 0; i < ops; i++) {
          c.upsertAll(bulk100);
        }
        _sink += proj.totalSlots;
      }),
    );

    proj.dispose();
    c.dispose();
    groups.close();
    sort.close();
  }

  // ==================== 2. Filter (set / clear) ====================
  {
    final filter = FilterManager<_Row>(
      filters: [
        Filter<_Row, String>(
          id: 'name',
          test: (r, q) => r.name.contains(q),
          singleSelect: true,
        ),
      ],
    );
    final c = CollectionController<_Row>(
      keyOf: (r) => r.id,
      filter: filter,
    )..addAll(rows100k);
    final proj = CollectionProjection<_Row>(controller: c);
    final nameFilter = filter['name']! as Filter<_Row, String>;

    results
      ..add(
        _runSync('filter_set_100k', 1, (_) {
          nameFilter.setAll(['item_12']);
          _sink += proj.totalSlots;
        }),
      )
      ..add(
        _runSync('filter_clear_100k', 1, (_) {
          nameFilter.setAll(['item_12']);
          final sw = Stopwatch()..start();
          nameFilter.clear();
          sw.stop();
          _sink += proj.totalSlots + sw.elapsedMicroseconds;
        }),
      );
    // Clean isolated filter_clear measurement
    results.removeLast();
    {
      for (var i = 0; i < _warmupRuns; i++) {
        nameFilter.setAll(['item_12']);
        nameFilter.clear();
      }
      final samplesNs = <double>[];
      final sw = Stopwatch();
      for (var i = 0; i < _measuredRuns; i++) {
        nameFilter.setAll(['item_12']);
        sw
          ..reset()
          ..start();
        nameFilter.clear();
        sw.stop();
        samplesNs.add(sw.elapsedMicroseconds * 1000.0);
        _sink += proj.totalSlots;
      }
      samplesNs.sort();
      final med = samplesNs[_measuredRuns ~/ 2];
      results.add(_BenchResult('filter_clear_100k', med, 1e9 / med));
    }

    proj.dispose();
    c.dispose();
    filter.close();
  }

  // ==================== 3. Sort (numeric + text + toggle) ====================
  {
    final numSort = SortManager<_Row>(
      options: [
        ValueSortOption<_Row, int>(
          id: 'amount',
          sortIdentifier: (r) => r.amount,
        ),
      ],
    );
    results.add(
      _runSync('sort_numeric_100k', 1, (_) {
        final c = CollectionController<_Row>(keyOf: (r) => r.id, sort: numSort)
          ..addAll(rows100k);
        _sink += c.length;
        c.dispose();
      }),
    );

    final textSort = SortManager<_Row>(
      options: [
        ValueSortOption<_Row, String>(
          id: 'name',
          sortIdentifier: (r) => r.name,
        ),
      ],
    );
    results.add(
      _runSync('sort_text_100k', 1, (_) {
        final c = CollectionController<_Row>(keyOf: (r) => r.id, sort: textSort)
          ..addAll(rows100k);
        _sink += c.length;
        c.dispose();
      }),
    );

    // Direction toggle on already-loaded 100k collection
    {
      final c = CollectionController<_Row>(keyOf: (r) => r.id, sort: numSort)
        ..addAll(rows100k);
      final proj = CollectionProjection<_Row>(controller: c);
      var asc = true;
      results.add(
        await _runAsync('sort_toggle_dir_100k', 1, (_) async {
          asc = !asc;
          numSort.setSortOrder(
            asc ? SortOrder.ascending : SortOrder.descending,
          );
          await Future<void>.delayed(Duration.zero);
          await Future<void>.delayed(Duration.zero);
          _sink += proj.totalSlots;
        }),
      );
      proj.dispose();
      c.dispose();
    }
    numSort.close();
    textSort.close();
  }

  // ==================== 4. Group (1-level, 2-level, remove) ================
  {
    final g1 = GroupOption<_Row, int>(id: 'g1', valueBuilder: (r) => r.group);
    final g2 = GroupOption<_Row, int>(
      id: 'g2',
      valueBuilder: (r) => r.subGroup,
    );

    Future<double> measureGroupOp(
      void Function(GroupManager<_Row> gm) setup,
      void Function(GroupManager<_Row> gm) op,
    ) async {
      final samplesNs = <double>[];
      final sw = Stopwatch();
      for (var i = 0; i < _warmupRuns + _measuredRuns; i++) {
        final gm = GroupManager<_Row>();
        final c = CollectionController<_Row>(keyOf: (r) => r.id, group: gm)
          ..addAll(rows100k);
        final proj = CollectionProjection<_Row>(controller: c);
        setup(gm);
        await Future<void>.delayed(Duration.zero);
        sw
          ..reset()
          ..start();
        op(gm);
        await Future<void>.delayed(Duration.zero);
        sw.stop();
        _sink += proj.totalSlots;
        if (i >= _warmupRuns) {
          samplesNs.add(sw.elapsedMicroseconds * 1000.0);
        }
        proj.dispose();
        c.dispose();
        gm.close();
      }
      samplesNs.sort();
      return samplesNs[_measuredRuns ~/ 2];
    }

    final med1 = await measureGroupOp((_) {}, (gm) => gm.add(g1));
    results.add(_BenchResult('group_add_1level_100k', med1, 1e9 / med1));

    final med2 = await measureGroupOp(
      (gm) => gm.add(g1),
      (gm) => gm.add(g2),
    );
    results.add(_BenchResult('group_add_2level_100k', med2, 1e9 / med2));

    final medRem = await measureGroupOp(
      (gm) => gm.add(g1),
      (gm) => gm.remove('g1'),
    );
    results.add(_BenchResult('group_remove_100k', medRem, 1e9 / medRem));
  }

  // ==================== 5. Tree (100k: 1k x 9 x 10) ====================
  {
    final treeItems = _generateTree100k();
    results.add(
      _runSync('tree_build_100k', 1, (_) {
        final c = CollectionController<_TreeNode>(
          keyOf: (n) => n.id,
          parentKeyOf: (n) => n.parent,
        )..addAll(treeItems);
        _sink += c.length;
        c.dispose();
      }),
    );

    final c = CollectionController<_TreeNode>(
      keyOf: (n) => n.id,
      parentKeyOf: (n) => n.parent,
    )..addAll(treeItems);
    final proj = CollectionProjection<_TreeNode>(controller: c);

    // Measure expand / collapse branch
    {
      for (var i = 0; i < _warmupRuns; i++) {
        proj
          ..expand('r500')
          ..collapse('r500');
      }
      final expandNs = <double>[];
      final collapseNs = <double>[];
      final sw = Stopwatch();
      for (var i = 0; i < _measuredRuns; i++) {
        sw
          ..reset()
          ..start();
        proj.expand('r500');
        sw.stop();
        expandNs.add(sw.elapsedMicroseconds * 1000.0);

        sw
          ..reset()
          ..start();
        proj.collapse('r500');
        sw.stop();
        collapseNs.add(sw.elapsedMicroseconds * 1000.0);
        _sink += proj.totalSlots;
      }
      expandNs.sort();
      collapseNs.sort();
      final medExp = expandNs[_measuredRuns ~/ 2];
      final medCol = collapseNs[_measuredRuns ~/ 2];
      results
        ..add(
          _BenchResult(
            'tree_expand_branch_100k',
            medExp,
            medExp > 0 ? 1e9 / medExp : double.infinity,
          ),
        )
        ..add(
          _BenchResult(
            'tree_collapse_branch_100k',
            medCol,
            medCol > 0 ? 1e9 / medCol : double.infinity,
          ),
        );
    }

    // Measure expandAll from collapsed state
    {
      for (var i = 0; i < _warmupRuns; i++) {
        proj
          ..collapseAll()
          ..expandAll();
      }
      final samplesNs = <double>[];
      final sw = Stopwatch();
      for (var i = 0; i < _measuredRuns; i++) {
        proj.collapseAll();
        sw
          ..reset()
          ..start();
        proj.expandAll();
        sw.stop();
        samplesNs.add(sw.elapsedMicroseconds * 1000.0);
        _sink += proj.totalSlots;
      }
      samplesNs.sort();
      final med = samplesNs[_measuredRuns ~/ 2];
      results.add(_BenchResult('tree_expand_all_100k', med, 1e9 / med));
    }

    proj.dispose();
    c.dispose();
  }

  // ==================== 6. Projection (build, lookup, scan) ================
  {
    final gm = GroupManager<_Row>(
      options: [GroupOption<_Row, int>(id: 'g', valueBuilder: (r) => r.group)],
    );
    final c = CollectionController<_Row>(keyOf: (r) => r.id, group: gm)
      ..addAll(rows100k);

    results.add(
      _runSync('projection_build_100k', 1, (_) {
        final p = CollectionProjection<_Row>(controller: c);
        _sink += p.totalSlots;
        p.dispose();
      }),
    );

    final proj = CollectionProjection<_Row>(controller: c);
    // Warm up key lookup index
    proj.indexOfKey('50000');
    final lookupKeys = List<String>.generate(
      1000,
      (i) => '${(i * 97) % 100000}',
    );

    results
      ..add(
        _runSync('projection_index_of_key_100k', 1000, (ops) {
          var acc = 0;
          for (var i = 0; i < ops; i++) {
            acc += proj.indexOfKey(lookupKeys[i]);
          }
          _sink += acc;
        }),
      )
      ..add(
        _runSync('projection_scan_100k', 1, (_) {
          var acc = 0;
          final total = proj.totalSlots;
          for (var i = 0; i < total; i++) {
            final item = proj.getItem(i);
            if (item != null) acc += item.amount;
          }
          _sink += acc;
        }),
      );

    proj.dispose();
    c.dispose();
    gm.close();
  }

  // ==================== 7. Selection / Range Selection ====================
  {
    final sel = SelectionManager();
    final keys10k = List<String>.generate(10000, (i) => '$i');

    results
      ..add(
        _runSync('selection_toggle_single', 100000, (ops) {
          for (var i = 0; i < ops; i++) {
            sel.select('k_${i & 1023}');
          }
          _sink += sel.count;
        }),
      )
      ..add(
        _runSync('selection_range_10k', 1, (_) {
          sel
            ..clear()
            ..selectAll(keys10k);
          _sink += sel.count;
        }),
      );

    sel
      ..clear()
      ..selectAll(keys10k);
    results.add(
      _runSync('selection_state_query_10k', 1, (_) {
        final st = sel.stateOf(keys10k);
        _sink += st.index;
      }),
    );

    sel.close();
  }

  // ==================== 8. Aggregation (100k) ====================
  {
    final agg = AggregationManager<_Row>(
      aggregations: [
        Aggregation.count<_Row>(id: 'count'),
        Aggregation.sum<_Row>(id: 'sum', valueGetter: (r) => r.amount),
        Aggregation.average<_Row>(id: 'avg', valueGetter: (r) => r.amount),
      ],
    );
    results.add(
      _runSync('aggregation_3metrics_100k', 1, (_) {
        final res = agg.aggregate(rows100k);
        _sink += res['count']! as int;
      }),
    );
    agg.close();
  }

  // ==================== 9. Edits / Undo / Redo ====================
  {
    final c = CollectionController<_Row>(keyOf: (r) => r.id)..addAll(rows10k);
    final edits = CollectionEdits<_Row>(c);

    results.add(
      await _runAsync('edits_set_undo_redo_10k', 200, (ops) async {
        for (var i = 0; i < ops; i++) {
          final key = '${i % 10000}';
          edits.setField(
            key,
            'amount',
            i + 1,
            read: (r) => r.amount,
            write: (r, v) => (
              id: r.id,
              group: r.group,
              subGroup: r.subGroup,
              amount: v! as int,
              name: r.name,
            ),
          );
          await edits.undo();
          await edits.redo();
        }
        _sink += edits.dirtyKeys.length;
      }),
    );

    edits.dispose();
    c.dispose();
  }

  // ==================== 10. Pagination (PageStore + Paginator) =============
  {
    final pageItems = List<int>.generate(100, (i) => i);
    final store = PageStore<int>();
    final paginator = Paginator<int>.manual(store: store);
    var offset = 0;

    results.add(
      _runSync('pagination_load_page_100', 1000, (ops) {
        for (var i = 0; i < ops; i++) {
          store.clear(isDirty: false);
          final req = BasicPaginationRequest(
            token: OffsetToken(offset),
            limit: 100,
          );
          final gen = paginator.onStart(req);
          paginator.onComplete(
            req,
            PageResponse<int>(
              items: pageItems,
              nextToken: OffsetToken(offset + 100),
            ),
            generation: gen,
          );
          offset += 100;
        }
        _sink += store.itemCount;
      }),
    );

    results.add(
      _runSync('pagination_reset_1000', 200, (ops) {
        for (var i = 0; i < ops; i++) {
          for (var p = 0; p < 10; p++) {
            final req = BasicPaginationRequest(
              token: OffsetToken(p * 100),
              limit: 100,
            );
            final gen = paginator.onStart(req);
            paginator.onComplete(
              req,
              PageResponse<int>(
                items: pageItems,
                nextToken: OffsetToken((p + 1) * 100),
              ),
              generation: gen,
            );
          }
          paginator.reset();
        }
        _sink += store.itemCount;
      }),
    );

    paginator.dispose();
    store.dispose();
  }

  // ==================== 11. Interactive 120 FPS Benchmarks =================
  {
    // group_expand_collapse_100k & sort_toggle_dir_grouped_100k &
    // projection_viewport_frame_100k & remove_small_batch_100k
    final gm = GroupManager<_Row>(
      options: [GroupOption<_Row, int>(id: 'g', valueBuilder: (r) => r.group)],
    );
    final sm = SortManager<_Row>(
      options: [
        ValueSortOption<_Row, int>(
          id: 'amount',
          sortIdentifier: (r) => r.amount,
        ),
      ],
    );
    final c = CollectionController<_Row>(
      keyOf: (r) => r.id,
      group: gm,
      sort: sm,
    )..addAll(rows100k);
    final proj = CollectionProjection<_Row>(controller: c);
    final groupId = proj.headerIdAt(0)!;

    results.add(
      _runSync('group_expand_collapse_100k', 2, (_) {
        proj
          ..collapse(groupId)
          ..expand(groupId);
        _sink += proj.totalSlots;
      }),
    );

    var asc = true;
    results
      ..add(
        _runSync('sort_toggle_dir_grouped_100k', 1, (_) {
          asc = !asc;
          sm.setSortOrder(asc ? SortOrder.ascending : SortOrder.descending);
          _sink += proj.totalSlots;
        }),
      )
      ..add(
        _runSync('projection_viewport_frame_100k', 1, (_) {
          var acc = 0;
          const start = 50000;
          const end = start + 100;
          for (var i = start; i < end; i++) {
            final kind = proj.slotKindAt(i);
            switch (kind) {
              case ProjectionSlotKind.item:
                acc += proj.getItem(i)?.amount ?? 0;
              case ProjectionSlotKind.header:
                acc += proj.headerAt(i)?.itemCount ?? 0;
              case ProjectionSlotKind.loadMore:
                acc += 1;
            }
            acc += proj.sectionHeaderIndexAt(i) + proj.sectionEndIndexAt(i);
          }
          _sink += acc;
        }),
      );

    // Isolated remove_small_batch_100k (10 keys from 100k)
    {
      final batchKeys = List<String>.generate(10, (i) => '${20000 + i}');
      final batchRows = [for (final k in batchKeys) c[k]!];
      for (var i = 0; i < _warmupRuns; i++) {
        c
          ..removeAll(batchKeys)
          ..addAll(batchRows);
      }
      final samplesNs = <double>[];
      final sw = Stopwatch();
      for (var i = 0; i < _measuredRuns; i++) {
        sw
          ..reset()
          ..start();
        final removed = c.removeAll(batchKeys);
        sw.stop();
        samplesNs.add(sw.elapsedMicroseconds * 1000.0);
        _sink += removed.length + proj.totalSlots;
        c.addAll(batchRows);
      }
      samplesNs.sort();
      final med = samplesNs[_measuredRuns ~/ 2];
      results.add(
        _BenchResult(
          'remove_small_batch_100k',
          med,
          med > 0 ? 1e9 / med : double.infinity,
        ),
      );
    }

    proj.dispose();
    c.dispose();
    gm.close();
    sm.close();
  }

  // filter_search_100k, filter_fuzzy_100k, filter_multi_and_100k
  {
    final search = SearchFilter<_Row>(
      valuesRetriever: (r) => [r.name],
    );
    final fm = FilterManager<_Row>(filters: [search]);
    final c = CollectionController<_Row>(keyOf: (r) => r.id, filter: fm)
      ..addAll(rows100k);
    var toggle = false;
    results.add(
      _runSync('filter_search_100k', 1, (_) {
        toggle = !toggle;
        search.setAll(toggle ? const ['item_12'] : const ['item_34']);
        _sink += c.length;
      }),
    );
    c.dispose();
    fm.close();
  }

  {
    final fuzzy = FuzzySearchFilter<_Row>(
      valuesRetriever: (r) => [r.name],
      maxDistance: 1,
    );
    final fm = FilterManager<_Row>(filters: [fuzzy]);
    final c = CollectionController<_Row>(keyOf: (r) => r.id, filter: fm)
      ..addAll(rows100k);
    var toggle = false;
    results.add(
      _runSync('filter_fuzzy_100k', 1, (_) {
        toggle = !toggle;
        fuzzy.setAll(toggle ? const ['itm_12'] : const ['itm_34']);
        _sink += c.length;
      }),
    );
    c.dispose();
    fm.close();
  }

  {
    final fGroup = Filter<_Row, int>(
      id: 'group',
      test: (r, v) => r.group == v,
    );
    final fSub = Filter<_Row, int>(
      id: 'sub',
      test: (r, v) => r.subGroup == v,
    );
    final fAmt = Filter<_Row, int>(
      id: 'amt',
      test: (r, v) => r.amount >= v,
      singleSelect: true,
    );
    final fm = FilterManager<_Row>(filters: [fGroup, fSub, fAmt]);
    final c = CollectionController<_Row>(keyOf: (r) => r.id, filter: fm)
      ..addAll(rows100k);
    fGroup.setAll([0, 1, 2, 3, 4]);
    fSub.setAll([0, 1, 2]);
    var toggle = false;
    results.add(
      _runSync('filter_multi_and_100k', 1, (_) {
        toggle = !toggle;
        fAmt.setAll(toggle ? const [25000] : const [50000]);
        _sink += c.length;
      }),
    );
    c.dispose();
    fm.close();
  }

  // cell_search_100k & highlight_rules_frame_100k
  {
    final c = CollectionController<_Row>(keyOf: (r) => r.id)..addAll(rows100k);
    final cellSearch = CellSearch<_Row>.collection(
      c,
      textOf: (r, field) => field == 'name' ? r.name : null,
    );
    var toggle = false;
    results.add(
      _runSync('cell_search_100k', 1, (_) {
        toggle = !toggle;
        cellSearch.search(
          toggle ? 'item_12' : 'item_34',
          fields: const ['name'],
        );
        _sink += cellSearch.count;
      }),
    );

    final rules = HighlightRules<_Row, String>.collection(
      c,
      valueOf: (r, field) => switch (field) {
        'amount' => r.amount,
        'group' => r.group,
        'name' => r.name,
        _ => null,
      },
      rules: const [
        HighlightRule<String>(
          field: 'amount',
          condition: HighlightCondition.aboveAverage(),
          style: 'high',
        ),
        HighlightRule<String>(
          field: 'amount',
          condition: HighlightCondition.value(
            ValueFilter.compare(ValueOperator.greaterThan, 75000),
          ),
          style: 'top',
        ),
        HighlightRule<String>(
          field: 'group',
          condition: HighlightCondition.value(
            ValueFilter.compare(ValueOperator.equals, 0),
          ),
          style: 'g0',
          wholeRow: true,
        ),
      ],
    );
    // Warm up column statistics once (frame render reads cached stats).
    rules.rulesAt(rows100k[0], 'amount');
    const fields = ['amount', 'group', 'name'];
    results.add(
      _runSync('highlight_rules_frame_100k', 1, (_) {
        var acc = 0;
        for (var i = 50000; i < 50100; i++) {
          final row = rows100k[i];
          for (final field in fields) {
            acc += rules.rulesAt(row, field).length;
          }
          acc += ((rules.barFraction(row, 'amount') ?? 0) * 100).toInt();
        }
        _sink += acc;
      }),
    );

    rules.dispose();
    cellSearch.dispose();
    c.dispose();
  }

  // Output table
  print(
    '${'Benchmark'.padRight(38)} ${'ns/op'.padLeft(12)} '
    '${'ms/op'.padLeft(10)} ${'ops/s'.padLeft(12)}',
  );
  print('-' * 75);
  for (final r in results) {
    final name = r.name.padRight(38);
    final ns = r.nsPerOp.toStringAsFixed(1).padLeft(12);
    final ms = (r.nsPerOp / 1e6).toStringAsFixed(3).padLeft(10);
    final ops = _formatOps(r.opsPerSec).padLeft(12);
    print('$name $ns $ms $ops');
  }
  print('sink=$_sink');
}

String _formatOps(double ops) {
  if (ops >= 1e9) return '${(ops / 1e9).toStringAsFixed(2)}B';
  if (ops >= 1e6) return '${(ops / 1e6).toStringAsFixed(2)}M';
  if (ops >= 1e3) return '${(ops / 1e3).toStringAsFixed(1)}K';
  return ops.toStringAsFixed(1);
}
