import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:mz_collection/export.dart';
import 'package:mz_collection/mz_collection.dart';
import 'package:mz_collection/src/controller/section_order.dart';
import 'package:mz_collection/src/paging/collection_pager.dart';
import 'package:mz_collection/src/utils/list_utils.dart';
import 'package:test/test.dart';

typedef _Row = ({String id, int group, int sub, int value});
typedef _TreeRow = ({String id, String? parent, int value});

class _MutableScore {
  _MutableScore(this.id, this.score);

  final String id;
  int score;
}

class _FakePagedItems implements PagedItems<String> {
  _FakePagedItems();

  @override
  bool isOpen = true;

  @override
  bool get isTree => true;

  @override
  bool get hasNodes => isTree;

  final Set<String> items = {};
  final Map<String, Set<String>> childrenByParent = {};

  @override
  bool get isEmpty => items.isEmpty;

  @override
  bool containsKey(String key) => items.contains(key);

  @override
  Iterable<String>? nodesBelow(String nodeId) {
    if (nodeId != 'root' && !items.contains(nodeId)) return null;
    final out = <String>[];
    final stack = <String>[...childrenByParent[nodeId] ?? const {}];
    while (stack.isNotEmpty) {
      final current = stack.removeLast();
      out.add(current);
      stack.addAll(childrenByParent[current] ?? const {});
    }
    return out;
  }

  @override
  Set<String> keysBelow(String nodeId) => nodesBelow(nodeId)?.toSet() ?? {};

  @override
  PageRequest requestFor(
    PaginationEdge edge,
    PageToken token,
    int limit,
    String? nodeId,
  ) => PageRequest(
    edge: edge,
    token: token,
    limit: limit,
    extra: nodeId == null ? null : {'nodeId': nodeId},
  );

  @override
  void Function(void Function() store)? startLoad() => null;

  @override
  void replaceAll(List<String> next) {
    items
      ..clear()
      ..addAll(next);
    childrenByParent.clear();
  }

  @override
  void prepend(List<String> next) => items.addAll(next);

  @override
  void append(List<String> next) => items.addAll(next);

  @override
  void putChildren(
    String nodeId,
    List<String> next, {
    required Set<String> dropped,
  }) {
    items
      ..removeAll(dropped)
      ..addAll(next);
    final bucket = childrenByParent[nodeId] ??= {};
    bucket
      ..removeAll(dropped)
      ..addAll(next);
  }
}

/// Decodes the stored-ZIP worksheet XML (`xl/worksheets/sheet1.xml`) written
/// by [ExportGrid.toXlsx].
String _extractSheetXml(Uint8List bytes) {
  final text = latin1.decode(bytes);
  const startMarker = '<worksheet ';
  final start = text.indexOf(startMarker);
  expect(start, greaterThanOrEqualTo(0));
  final end = text.indexOf('</worksheet>', start);
  expect(end, greaterThan(start));
  return utf8.decode(bytes.sublist(start, end + '</worksheet>'.length));
}

void main() {
  group('1. LinkManager incoming direction & BFS Queue', () {
    test('incoming links index under target outgoing and source incoming', () {
      final links = LinkManager();
      addTearDown(links.dispose);

      const link1 = NodeLink(
        id: 'l1',
        sourceId: 'a',
        targetId: 'b',
        type: 'ref',
        direction: LinkDirection.incoming,
      );
      const link2 = NodeLink(
        id: 'l2',
        sourceId: 'b',
        targetId: 'c',
        type: 'ref',
        direction: LinkDirection.incoming,
      );

      links
        ..add(link1)
        ..addAll([link2]);

      // Incoming link source='a', target='b' traverses b -> a.
      expect(links.getOutgoingLinks('b').map((l) => l.id), ['l1']);
      expect(links.getOutgoingLinks('a'), isEmpty);
      expect(links.getIncomingLinks('a').map((l) => l.id), ['l1']);
      expect(links.getIncomingLinks('b').map((l) => l.id), ['l2']);
      expect(links.getOutgoingLinks('c').map((l) => l.id), ['l2']);
      expect(links.sourceNodes, {'b', 'c'});
      expect(links.targetNodes, {'a', 'b'});
      expect(links.getLinkedNodeIds('c'), ['b']);
      expect(links.getLinkedNodeIds('b'), ['a']);
      expect(links.getLinkedNodeIds('a'), isEmpty);

      // Traversal respects incoming direction across multiple hops.
      expect(links.getReachableNodes('c'), {'b', 'a'});
      expect(links.getReachableNodes('a'), isEmpty);
      expect(links.findPath('c', 'a'), ['c', 'b', 'a']);
      expect(links.findPath('a', 'c'), isNull);

      // Replacing direction updates indices cleanly.
      links.add(link1.copyWith(direction: LinkDirection.outgoing));
      expect(links.getOutgoingLinks('a').map((l) => l.id), ['l1']);
      expect(links.getOutgoingLinks('b'), isEmpty);
      expect(links.getIncomingLinks('b').map((l) => l.id), contains('l1'));
      expect(links.getIncomingLinks('a'), isEmpty);

      // Removing incoming link clears all indices.
      links.remove('l2');
      expect(links.getOutgoingLinks('c'), isEmpty);
      expect(links.sourceNodes, {'a'});
      expect(links.targetNodes, {'b'});
      expect(links.linkedNodes, {'a', 'b'});
    });

    test('removeAllForNode removes incoming links from either endpoint', () {
      for (final nodeToRemove in ['src', 'dst']) {
        final links = LinkManager()
          ..add(
            const NodeLink(
              id: 'inc',
              sourceId: 'src',
              targetId: 'dst',
              type: 'dep',
              direction: LinkDirection.incoming,
            ),
          );
        links.removeAllForNode(nodeToRemove);
        expect(links.isEmpty, isTrue);
        expect(links.sourceNodes, isEmpty);
        expect(links.targetNodes, isEmpty);
        expect(links.linkedNodes, isEmpty);
        links.dispose();
      }
    });

    test('Queue BFS handles maxDepth edge cases and long chains', () {
      final links = LinkManager();
      addTearDown(links.dispose);

      const length = 2000;
      links.addAll([
        for (var i = 0; i < length; i++)
          NodeLink(
            id: 'e$i',
            sourceId: 'n$i',
            targetId: 'n${i + 1}',
            type: 'next',
          ),
      ]);

      expect(links.getReachableNodes('n0', maxDepth: 0), isEmpty);
      expect(
        links.getReachableNodes('n0', maxDepth: 0, includeStart: true),
        {'n0'},
      );
      expect(
        links.getReachableNodes('n0', maxDepth: -1, includeStart: true),
        isEmpty,
      );
      expect(links.getReachableNodes('n0', maxDepth: 2), {'n1', 'n2'});

      final reachable = links.getReachableNodes('n0');
      expect(reachable.length, length);
      expect(reachable.contains('n$length'), isTrue);

      final path = links.findPath('n0', 'n$length');
      expect(path, isNotNull);
      expect(path!.length, length + 1);
      expect(path.first, 'n0');
      expect(path.last, 'n$length');
    });
  });

  group('2. CollectionProjection _treeRuns and _nodeRuns incremental sync', () {
    void assertMatchesFresh<T>(
      CollectionController<T> controller,
      CollectionProjection<T> live,
      String Function(T) keyOf,
      String step,
    ) {
      final fresh = CollectionProjection<T>(controller: controller);
      try {
        expect(live.totalSlots, fresh.totalSlots, reason: '$step totalSlots');
        for (var i = 0; i < fresh.totalSlots; i++) {
          expect(live.slotKindAt(i), fresh.slotKindAt(i), reason: '$step @$i');
          expect(live.headerIdAt(i), fresh.headerIdAt(i), reason: '$step @$i');
          expect(live.getItem(i), fresh.getItem(i), reason: '$step @$i');
          expect(live.treeAt(i), fresh.treeAt(i), reason: '$step @$i');
          expect(
            live.sectionHeaderIndexAt(i),
            fresh.sectionHeaderIndexAt(i),
            reason: '$step sectionHeader @$i',
          );
          expect(
            live.sectionEndIndexAt(i),
            fresh.sectionEndIndexAt(i),
            reason: '$step sectionEnd @$i',
          );
        }
        for (final item in controller.items) {
          final key = keyOf(item);
          expect(
            live.indexOfKey(key),
            fresh.indexOfKey(key),
            reason: '$step indexOfKey($key)',
          );
        }
      } finally {
        fresh.dispose();
      }
    }

    test('tree inserts, removes, branch moves, and expansion keep indices '
        'synced without rescanning all runs', () {
      final sort = SortManager<_TreeRow>(
        options: [
          ValueSortOption<_TreeRow, int>(
            id: 'value',
            sortIdentifier: (r) => r.value,
          ),
        ],
      );
      final controller =
          CollectionController<_TreeRow>(
            keyOf: (r) => r.id,
            parentKeyOf: (r) => r.parent,
            initiallyExpanded: true,
            sort: sort,
          )..addAll([
            for (var r = 0; r < 10; r++) ...[
              (id: 'root$r', parent: null, value: r * 100),
              for (var b = 0; b < 5; b++) ...[
                (id: 'b${r}_$b', parent: 'root$r', value: b * 10),
                for (var l = 0; l < 4; l++)
                  (id: 'l${r}_${b}_$l', parent: 'b${r}_$b', value: l * 10 + 5),
              ],
            ],
          ]);
      final projection = CollectionProjection<_TreeRow>(controller: controller);
      addTearDown(() {
        projection.dispose();
        controller.dispose();
        sort.close();
      });

      assertMatchesFresh(controller, projection, (r) => r.id, 'initial');

      // Warm up _treeRuns via a leaf insert.
      controller.add((id: 'leafA', parent: 'b3_2', value: 12));
      assertMatchesFresh(controller, projection, (r) => r.id, 'leafA');

      // Repeated leaf edits in expanded branches reuse _treeRuns (0 scans).
      debugScannedElements = 0;
      for (var i = 0; i < 20; i++) {
        controller.add((id: 'extra$i', parent: 'b${i % 10}_1', value: 12 + i));
      }
      expect(debugScannedElements, 0);
      assertMatchesFresh(controller, projection, (r) => r.id, 'extra leaves');

      // Re-sort a branch among its siblings (exercises _moveTreeBranch).
      controller.update('b3_2', (r) => (id: r.id, parent: r.parent, value: 99));
      assertMatchesFresh(controller, projection, (r) => r.id, 'move branch dn');

      // Collapse and re-expand the moved branch (verifies _nodeRuns updated).
      controller.setExpanded('b3_2', expanded: false);
      assertMatchesFresh(controller, projection, (r) => r.id, 'collapse moved');
      controller.setExpanded('b3_2', expanded: true);
      assertMatchesFresh(controller, projection, (r) => r.id, 'expand moved');

      // Move branch back up and collapse another branch after it.
      controller.update('b3_2', (r) => (id: r.id, parent: r.parent, value: -5));
      assertMatchesFresh(controller, projection, (r) => r.id, 'move branch up');
      controller.setExpanded('b3_4', expanded: false);
      assertMatchesFresh(controller, projection, (r) => r.id, 'collapse b3_4');

      // Remove leaves and verify exact sync.
      controller.remove('extra0');
      controller.remove('leafA');
      assertMatchesFresh(controller, projection, (r) => r.id, 'remove leaves');
    });

    test('grouped section moves, expansions, and edits keep header run '
        'indices synced', () {
      final sort = SortManager<_Row>(
        options: [
          ValueSortOption<_Row, int>(
            id: 'value',
            sortIdentifier: (r) => r.value,
          ),
        ],
      );
      final group = GroupManager<_Row>(
        options: [
          GroupOption<_Row, int>(id: 'g', valueBuilder: (r) => r.group),
          GroupOption<_Row, int>(id: 's', valueBuilder: (r) => r.sub),
        ],
      );
      final controller =
          CollectionController<_Row>(
            keyOf: (r) => r.id,
            group: group,
            sort: sort,
          )..addAll([
            for (var g = 0; g < 15; g++)
              for (var s = 0; s < 4; s++)
                for (var i = 0; i < 3; i++)
                  (id: 'r_${g}_${s}_$i', group: g, sub: s, value: i * 10),
          ]);
      final projection = CollectionProjection<_Row>(controller: controller);
      addTearDown(() {
        projection.dispose();
        controller.dispose();
        group.dispose();
        sort.close();
      });

      assertMatchesFresh(controller, projection, (r) => r.id, 'grouped init');

      // Collapse several sections in one batch, then edit hidden & visible.
      controller.batch(() {
        controller.setExpanded('g:2', expanded: false);
        controller.setExpanded('g:5/s:1', expanded: false);
        controller.setExpanded('g:10', expanded: false);
      });
      assertMatchesFresh(controller, projection, (r) => r.id, 'batch collapse');

      // Insert, update, and remove across visible and collapsed sections.
      controller
        ..add((id: 'new_vis', group: 7, sub: 2, value: 15))
        ..add((id: 'new_hid', group: 2, sub: 0, value: 15))
        ..update('r_7_2_0', (r) => (id: r.id, group: 7, sub: 2, value: 99))
        ..remove('r_7_2_1');
      assertMatchesFresh(controller, projection, (r) => r.id, 'grouped edits');

      // Re-expand in reverse order.
      controller.batch(() {
        controller.setExpanded('g:10', expanded: true);
        controller.setExpanded('g:2', expanded: true);
        controller.setExpanded('g:5/s:1', expanded: true);
      });
      assertMatchesFresh(controller, projection, (r) => r.id, 'batch expand');
    });
  });

  group('3. sortByDisplayOrder matches compareDisplayOrder without rescan', () {
    test('orders nested sections children-before-parent matching '
        'compareDisplayOrder', () {
      final root = Node<String>(id: 'root', keyOf: (s) => s);
      addTearDown(root.dispose);

      final nodes = <Node<String>>[root];
      for (var i = 0; i < 40; i++) {
        final parent = Node<String>(id: 'p$i', keyOf: (s) => s);
        root.addChild(parent, notify: false);
        nodes.add(parent);
        for (var j = 0; j < 10; j++) {
          final child = Node<String>(id: 'p${i}_c$j', keyOf: (s) => s);
          parent.addChild(child, notify: false);
          nodes.add(child);
        }
      }

      final reversed = nodes.reversed.toList();
      final byCompare = [...reversed]..sort(compareDisplayOrder);
      final byBatch = [...reversed];
      sortByDisplayOrder(byBatch, (n) => n);

      expect(byBatch.map((n) => n.id).toList(), byCompare.map((n) => n.id));
    });

    test('batch moving rows across many sections produces consistent '
        'insertion indices', () {
      final group = GroupManager<_Row>(
        options: [
          GroupOption<_Row, int>(id: 'g', valueBuilder: (r) => r.group),
        ],
      );
      final controller =
          CollectionController<_Row>(
            keyOf: (r) => r.id,
            group: group,
          )..addAll([
            for (var g = 0; g < 150; g++) ...[
              (id: 'a$g', group: g, sub: 0, value: g),
              (id: 'b$g', group: g, sub: 0, value: g + 1000),
            ],
          ]);
      final projection = CollectionProjection<_Row>(controller: controller);
      addTearDown(() {
        projection.dispose();
        controller.dispose();
        group.dispose();
      });

      // Move 60 rows across sections in reverse section order.
      controller.queueUpdates([
        for (var g = 59; g >= 0; g--)
          (id: 'b$g', group: 149 - g, sub: 0, value: g + 2000),
      ]);
      controller.flushUpdates();

      final fresh = CollectionProjection<_Row>(controller: controller);
      addTearDown(fresh.dispose);
      expect(projection.totalSlots, fresh.totalSlots);
      for (var i = 0; i < fresh.totalSlots; i++) {
        expect(projection.getItem(i), fresh.getItem(i));
        expect(projection.headerIdAt(i), fresh.headerIdAt(i));
      }
    });
  });

  group('4. CollectionPager._nodeAdapters lifecycle & memory bounds', () {
    test('reset() disposes and clears node adapters safely with in-flight '
        'loads', () async {
      final items = _FakePagedItems()..items.addAll(['n1', 'n2', 'n3']);
      final pagination = PaginationState()
        ..setHints({'n1': true, 'n2': true, 'n3': true});
      final pending = <String, Completer<PageResponse<String>>>{};
      final pager = CollectionPager<String>(
        items,
        pagination,
        loader: (request) {
          final nodeId = request.extra?['nodeId'] as String? ?? 'edge';
          return (pending[nodeId] = Completer<PageResponse<String>>()).future;
        },
        pageSize: 10,
      );
      addTearDown(() {
        pager.dispose();
        pagination.dispose();
      });

      // Start loads for n1 (done), n2 (in-flight ok), n3 (in-flight error).
      final f1 = pager.loadChildren('n1', PaginationEdge.none);
      pending['n1']!.complete(
        const PageResponse(items: ['c1'], nextToken: PageToken.offset(1)),
      );
      await f1;

      final f2 = pager.loadChildren('n2', PaginationEdge.none);
      final f3 = pager.loadChildren('n3', PaginationEdge.none);
      expect(pager.debugNodeAdapterCount, 3);

      // Reset disposes and clears all node adapters.
      pager.reset();
      expect(pager.debugNodeAdapterCount, 0);
      await Future.wait([f2, f3]);

      // Late completion/failure of retired loads must not crash or mutate items.
      pending['n2']!.complete(const PageResponse(items: ['stale2']));
      pending['n3']!.completeError(StateError('late error'));
      await Future<void>.delayed(Duration.zero);

      expect(items.items.contains('stale2'), isFalse);
      expect(pager.debugNodeAdapterCount, 0);
    });

    test('replacing page disposes idle node adapters while keeping in-flight '
        'first-page node load', () async {
      final items = _FakePagedItems()..items.addAll(['n1', 'n2']);
      final pagination = PaginationState()..setHints({'n1': true, 'n2': true});
      final pending = <String, Completer<PageResponse<String>>>{};
      final pager = CollectionPager<String>(
        items,
        pagination,
        loader: (request) {
          final key = request.extra?['nodeId'] as String? ?? request.edge.id;
          return (pending[key] = Completer<PageResponse<String>>()).future;
        },
        pageSize: 10,
      );
      addTearDown(() {
        pager.dispose();
        pagination.dispose();
      });

      // Load n1 completely so its adapter becomes idle.
      final f1 = pager.loadChildren('n1', PaginationEdge.none);
      pending['n1']!.complete(
        const PageResponse(items: ['n1_c'], nextToken: PageToken.end),
      );
      await f1;
      expect(pager.debugNodeAdapterCount, 1);

      // Start refresh; while in flight, start a first-page load of n2.
      final refreshFuture = pager.refresh(PaginationEdge.trailing);
      final f2 = pager.loadChildren('n2', PaginationEdge.none);
      expect(pager.debugNodeAdapterCount, 2);

      // Refresh lands with replace -> idle n1 adapter disposed & removed,
      // while in-flight first page n2 is retained.
      pending[PaginationEdge.trailing.id]!.complete(
        const PageResponse(items: ['n2'], nextToken: PageToken.end),
      );
      await refreshFuture;
      expect(pager.debugNodeAdapterCount, 1);

      // n2's first page finishes cleanly after replacement.
      pending['n2']!.complete(
        const PageResponse(items: ['n2_c'], nextToken: PageToken.end),
      );
      await f2;
      expect(items.items, containsAll(['n2', 'n2_c']));
    });

    test('tree node removed while loading disposes and removes its adapter '
        'when response lands', () async {
      final items = _FakePagedItems()..items.add('vanishing');
      final pagination = PaginationState()..setHints({'vanishing': true});
      final loadCompleter = Completer<PageResponse<String>>();
      final pager = CollectionPager<String>(
        items,
        pagination,
        loader: (_) => loadCompleter.future,
        pageSize: 10,
      );
      addTearDown(() {
        pager.dispose();
        pagination.dispose();
      });

      final future = pager.loadChildren('vanishing', PaginationEdge.none);
      expect(pager.debugNodeAdapterCount, 1);

      // Node leaves collection before its page resolves.
      items.items.remove('vanishing');
      loadCompleter.complete(
        const PageResponse(items: ['orphan'], nextToken: PageToken.end),
      );
      await future;

      expect(pager.debugNodeAdapterCount, 0);
      expect(items.items.contains('orphan'), isFalse);
      expect(pagination.getToken('vanishing').isEmpty, isTrue);

      // Re-adding the node allows loading again with a fresh adapter.
      items.items.add('vanishing');
      pagination.setHints({'vanishing': true});
      final secondCompleter = Completer<PageResponse<String>>();
      pager.loader = (_) => secondCompleter.future;
      final second = pager.loadChildren('vanishing', PaginationEdge.none);
      expect(pager.debugNodeAdapterCount, 1);
      secondCompleter.complete(
        const PageResponse(items: ['child'], nextToken: PageToken.end),
      );
      await second;
      expect(items.items, contains('child'));
    });
  });

  group('5. HighlightRules bulk (>32) & pure move-pair fast paths', () {
    test('bulk batch >32 lazily clears stats without per-change reads', () {
      var reads = 0;
      final controller = CollectionController<_Row>(keyOf: (r) => r.id)
        ..addAll([
          for (var i = 0; i < 200; i++) (id: 'r$i', group: 0, sub: 0, value: i),
        ]);
      final rules = HighlightRules<_Row, String>.collection(
        controller,
        valueOf: (row, _) {
          reads++;
          return row.value;
        },
        rules: const [
          HighlightRule(
            field: 'value',
            condition: HighlightCondition.top(1),
            style: 'top',
          ),
        ],
      );
      addTearDown(() {
        rules.dispose();
        controller.dispose();
      });

      // Prime _stats.
      expect(rules.rulesAt(controller['r199']!, 'value'), isNotEmpty);

      // Batch > 32 updates: _apply clears _stats lazily with 0 reads.
      reads = 0;
      controller.queueUpdates([
        for (var i = 0; i < 50; i++)
          (id: 'r$i', group: 0, sub: 0, value: 1000 + i),
      ]);
      controller.flushUpdates();
      expect(reads, 0);

      // Next read rebuilds stats accurately.
      expect(rules.rulesAt(controller['r49']!, 'value'), isNotEmpty);
      expect(rules.rulesAt(controller['r199']!, 'value'), isEmpty);
    });

    test('non-data batch >32 (expansion only) keeps stats and does not '
        'spuriously notify', () {
      var reads = 0;
      final group = GroupManager<_Row>(
        options: [
          GroupOption<_Row, int>(id: 'g', valueBuilder: (r) => r.group),
        ],
      );
      final controller =
          CollectionController<_Row>(
            keyOf: (r) => r.id,
            group: group,
          )..addAll([
            for (var i = 0; i < 50; i++)
              (id: 'r$i', group: i, sub: 0, value: i),
          ]);
      final rules = HighlightRules<_Row, String>.collection(
        controller,
        valueOf: (row, _) {
          reads++;
          return row.value;
        },
        rules: const [
          HighlightRule(
            field: 'value',
            condition: HighlightCondition.top(1),
            style: 'top',
          ),
        ],
      );
      addTearDown(() {
        rules.dispose();
        controller.dispose();
        group.dispose();
      });

      expect(rules.rulesAt(controller['r49']!, 'value'), isNotEmpty);
      var notifications = 0;
      rules.addChangeListener(() => notifications++);
      reads = 0;

      controller.batch(() {
        for (var i = 0; i < 40; i++) {
          controller.setExpanded('g:$i', expanded: false);
        }
      });

      expect(notifications, 0);
      expect(rules.rulesAt(controller['r49']!, 'value'), isNotEmpty);
      expect(reads, 1, reason: 'only the queried cell was read; stats kept');
    });

    test('pure same-object move pair skips removeAt/reads before clearing '
        'stats', () {
      var reads = 0;
      final sort = SortManager<_MutableScore>(
        options: [
          ValueSortOption<_MutableScore, int>(
            id: 'score',
            sortIdentifier: (item) => item.score,
          ),
        ],
      );
      final items = [for (var i = 0; i < 100; i++) _MutableScore('m$i', i)];
      final controller = CollectionController<_MutableScore>(
        keyOf: (item) => item.id,
        sort: sort,
      )..addAll(items);
      final rules = HighlightRules<_MutableScore, String>.collection(
        controller,
        valueOf: (item, _) {
          reads++;
          return item.score;
        },
        rules: const [
          HighlightRule(
            field: 'score',
            condition: HighlightCondition.top(1),
            style: 'top',
          ),
        ],
      );
      addTearDown(() {
        rules.dispose();
        controller.dispose();
        sort.close();
      });

      expect(rules.rulesAt(items[99], 'score'), isNotEmpty);
      reads = 0;

      // Mutate in place and update with the identical object -> emits
      // [CollectionItemRemoved(item), CollectionItemInserted(item)].
      items[0].score = 500;
      controller.update('m0', (existing) => existing);
      expect(reads, 0, reason: 'lookahead cleared stats without removeAt');

      expect(rules.rulesAt(items[0], 'score'), isNotEmpty);
      expect(rules.rulesAt(items[99], 'score'), isEmpty);
    });
  });

  group('6. P1 perf & correctness cleanups in mz_collection', () {
    test('Node _positions, childIndex, and expandToThis notifications', () {
      final root = Node<String?>(id: 'root', keyOf: (s) => s ?? '<null>');
      final mid = Node<String?>(id: 'mid', keyOf: (s) => s ?? '<null>');
      final leaf = Node<String?>(id: 'leaf', keyOf: (s) => s ?? '<null>');
      final sibling = Node<String?>(id: 'sib', keyOf: (s) => s ?? '<null>');
      root
        ..addChild(sibling, notify: false)
        ..addChild(mid, notify: false);
      mid.addChild(leaf, notify: false);
      addTearDown(root.dispose);

      // childIndex without keys.toList()
      expect(root.childIndex, -1);
      expect(sibling.childIndex, 0);
      expect(mid.childIndex, 1);
      expect(leaf.childIndex, 0);

      // _positions across add, indexOf, replaceByKey, remove (tail & mid), null
      root
        ..add('a')
        ..add(null)
        ..add('c');
      expect(root.indexOf('a'), 0);
      expect(root.indexOf(null), 1);
      expect(root.indexOf('c'), 2);
      expect(root.indexOf('missing'), -1);

      // Popping tail keeps _positions valid.
      expect(root.remove('c'), 'c');
      expect(root.indexOf('a'), 0);
      expect(root.indexOf(null), 1);
      expect(root.indexOf('c'), -1);

      // replaceByKey keeps _positions valid.
      expect(root.replaceByKey('a', 'a2'), isTrue);
      expect(root.indexOf('a2'), 0);
      expect(root.indexOf('a'), -1);

      // Removing null item works via removeByKey.
      expect(root.removeByKey('<null>'), isNull);
      expect(root.length, 1);
      expect(root.indexOf(null), -1);

      // expandToThis notifies ONLY changed ancestors, root-down.
      // Leave root expanded; collapse only mid.
      mid.collapse(state: Tristate.yes, notify: false);
      final notified = <String>[];
      root.addChangeListener(() => notified.add('root'));
      mid.addChangeListener(() => notified.add('mid'));

      leaf.expandToThis();
      expect(notified, ['mid'], reason: 'already-expanded root not notified');
      expect(mid.isExpanded, isTrue);

      // When both are collapsed, notifies root then mid (root-down).
      notified.clear();
      root.collapse(state: Tristate.yes, notify: false);
      mid.collapse(state: Tristate.yes, notify: false);
      leaf.expandToThis();
      expect(notified, ['root', 'mid']);
    });

    test('SortManager.sortSliced matches SortManager.sort with stability '
        'and honors keepGoing cancellation', () async {
      final items = [
        for (var i = 0; i < 1500; i++)
          (
            id: 'r$i',
            group: (i * 37) % 100,
            sub: i,
            value: (i * 97) % 250,
          ),
      ];

      for (final order in [SortOrder.ascending, SortOrder.descending]) {
        final numSort = SortManager<_Row>(
          options: [
            ValueSortOption<_Row, int>(
              id: 'value',
              sortIdentifier: (r) => r.value,
              sortOrder: order,
            ),
          ],
        );
        final strSort = SortManager<_Row>(
          options: [
            ValueSortOption<_Row, String>(
              id: 'str',
              sortIdentifier: (r) => 'k${r.value.toString().padLeft(3, '0')}',
              sortOrder: order,
            ),
          ],
        );
        addTearDown(() {
          numSort.close();
          strSort.close();
        });

        final expectedNum = numSort.sort(items);
        final slicedNum = await numSort.sortSliced(items, () async => true);
        expect(slicedNum, expectedNum);

        final expectedStr = strSort.sort(items);
        final slicedStr = await strSort.sortSliced(items, () async => true);
        expect(slicedStr, expectedStr);

        // Aborting immediately after insertion-sort runs returns null.
        var calls = 0;
        final aborted = await numSort.sortSliced(items, () async {
          calls++;
          return calls == 0; // returns false on first check
        });
        expect(aborted, isNull);
      }
    });

    test('_followSnapshot fast monotonic path handles negative prepended '
        'ranks and single-item moves', () async {
      final controller = CollectionController<_Row>(keyOf: (r) => r.id)
        ..addAll([
          (id: 'b', group: 0, sub: 0, value: 2),
          (id: 'c', group: 0, sub: 0, value: 3),
        ]);
      // Prepend gives 'a' a negative source rank.
      controller.prependAll([(id: 'a', group: 0, sub: 0, value: 1)]);
      final stream = StreamController<CollectionStreamEvent<_Row>>();
      addTearDown(() async {
        controller.dispose();
        await stream.close();
      });

      controller.bindEvents(stream.stream);

      // 1. Monotonic order (with negative-ranked 'a'), updating 'b', add 'd'.
      stream.add(
        const CollectionStreamReplace([
          (id: 'a', group: 0, sub: 0, value: 1),
          (id: 'b', group: 0, sub: 0, value: 20),
          (id: 'c', group: 0, sub: 0, value: 3),
          (id: 'd', group: 0, sub: 0, value: 4),
        ], diff: true),
      );
      await Future<void>.delayed(Duration.zero);
      expect(controller.items.map((r) => (r.id, r.value)).toList(), [
        ('a', 1),
        ('b', 20),
        ('c', 3),
        ('d', 4),
      ]);

      // 2. Single misplaced item moved to index 0 (singleMisplacedIndex).
      stream.add(
        const CollectionStreamReplace([
          (id: 'd', group: 0, sub: 0, value: 4),
          (id: 'a', group: 0, sub: 0, value: 1),
          (id: 'b', group: 0, sub: 0, value: 20),
          (id: 'c', group: 0, sub: 0, value: 3),
        ], diff: true),
      );
      await Future<void>.delayed(Duration.zero);
      expect(controller.items.map((r) => r.id).toList(), ['d', 'a', 'b', 'c']);
    });

    test('CellSearch case-sensitive (!fold) uses exact substring and '
        'whole-word matching', () {
      final rows = [
        (id: '1', text: 'foobar bar'),
        (id: '2', text: 'Bar BAR'),
        (id: '3', text: 'foobar'),
      ];
      final search = CellSearch<({String id, String text})>(
        rows: () => rows,
        keyOf: (r) => r.id,
        textOf: (r, _) => r.text,
      );
      addTearDown(search.dispose);

      search.search('bar', fields: const ['text'], caseSensitive: true);
      expect(search.matches.map((m) => m.key).toList(), ['1', '3']);

      search.search(
        'bar',
        fields: const ['text'],
        caseSensitive: true,
        wholeWord: true,
      );
      expect(search.matches.map((m) => m.key).toList(), ['1']);

      search.search(
        'BAR',
        fields: const ['text'],
        caseSensitive: true,
        wholeWord: true,
      );
      expect(search.matches.map((m) => m.key).toList(), ['2']);
    });

    test('ExportGrid streams CSV/TSV/HTML and precomputes XLSX columns & '
        'fast-path XML escaping', () {
      final wideHeaders = [for (var i = 0; i < 30; i++) 'H$i'];
      final grid = ExportGrid(
        header: wideHeaders,
        rows: [
          [
            const ExportCell('plain'),
            const ExportCell('a & b < c > "d"'),
            const ExportCell('emoji 😀 ok'),
            // Unpaired high surrogate + control char U+0007 stripped by XML.
            const ExportCell('bad\u0007\uD800end'),
            const ExportCell('=SUM(A1)', '=SUM(A1)'),
            const ExportCell('-42', -42),
            for (var i = 6; i < 31; i++) ExportCell('v$i'), // ragged row
          ],
          const [ExportCell.empty],
        ],
      );

      final csv = grid.toCsv(bom: true);
      expect(csv.startsWith(ExportGrid.byteOrderMark), isTrue);
      expect(csv, contains("'=SUM(A1)"));
      expect(csv, contains(',-42,'));
      expect(csv.endsWith('\r\n\r\n'), isTrue);

      final tsv = grid.toTsv();
      expect(tsv, contains("'=SUM(A1)"));
      expect(tsv.endsWith('\n\n'), isTrue);

      final html = grid.toHtml();
      expect(html, contains('<th>H0</th>'));
      expect(html, contains('<td>a &amp; b &lt; c &gt; &quot;d&quot;</td>'));

      final xlsx = grid.toXlsx(sheetName: 'Sales[2026]:Q1/Q2\x00');
      final sheetXml = _extractSheetXml(xlsx);
      // Column 0=A, 25=Z, 26=AA, 29=AD, 30=AE (ragged extra cell).
      expect(sheetXml, contains('<c r="A1"'));
      expect(sheetXml, contains('<c r="Z1"'));
      expect(sheetXml, contains('<c r="AA1"'));
      expect(sheetXml, contains('<c r="AD1"'));
      expect(sheetXml, contains('<c r="AE2"'));
      expect(sheetXml, contains('plain</t>'));
      expect(sheetXml, contains('a &amp; b &lt; c &gt; &quot;d&quot;</t>'));
      expect(sheetXml, contains('emoji 😀 ok</t>'));
      expect(sheetXml, contains('badend</t>'));
    });

    test('FilterCriteria.fromQueryParams parses multiple params with hoisted '
        'RegExp', () {
      final criteria = FilterCriteria.fromQueryParams({
        'filter[status]': 'open,closed',
        'filter[owner]': 'alice,%null',
        'page': '2',
      });
      expect(criteria, hasLength(2));
      expect(criteria[0].id, 'status');
      expect(criteria[0].values, {'open', 'closed'});
      expect(criteria[1].id, 'owner');
      expect(criteria[1].values, {'alice', null});
    });
  });
}
