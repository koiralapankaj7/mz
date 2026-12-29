import 'dart:async';

import 'package:mz_collection/mz_collection.dart';
import 'package:mz_collection/src/paging/collection_pager.dart';
import 'package:test/test.dart';

typedef _TreeItem = ({String id, String? parent});
typedef _GroupItem = ({String id, String team});

final class _FakePagedItems implements PagedItems<String> {
  _FakePagedItems();

  @override
  bool isOpen = true;

  @override
  bool get isTree => true;

  @override
  bool get hasNodes => isTree;

  final List<String> items = [];
  final Map<String, Set<String>> childrenByParent = {};
  final List<String> calls = [];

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
    calls.add('replaceAll:${next.join(",")}');
    items
      ..clear()
      ..addAll(next);
    childrenByParent.clear();
  }

  @override
  void prepend(List<String> next) {
    calls.add('prepend:${next.join(",")}');
    items.insertAll(0, next);
  }

  @override
  void append(List<String> next) {
    calls.add('append:${next.join(",")}');
    for (final item in next) {
      if (!items.contains(item)) items.add(item);
    }
  }

  @override
  void putChildren(
    String nodeId,
    List<String> next, {
    required Set<String> dropped,
  }) {
    calls.add(
      'putChildren($nodeId,dropped=${dropped.length}):${next.join(",")}',
    );
    items.removeWhere(dropped.contains);
    for (final item in next) {
      if (!items.contains(item)) items.add(item);
    }
    final bucket = childrenByParent[nodeId] ??= {};
    bucket
      ..removeAll(dropped)
      ..addAll(next);
  }
}

List<String> _treeIds(CollectionController<_TreeItem> controller) => [
  for (final item in controller.sourceItems) item.id,
];

List<String> _groupIds(CollectionController<_GroupItem> controller) => [
  for (final item in controller.sourceItems) item.id,
];

void main() {
  group('CollectionPager.restore edge vs node classification', () {
    test('restoring a snapshot that resets a child node pruned by _replacing '
        'does not reset top-level edges or wipe items on next load', () async {
      final requests = <PageRequest>[];
      var generation = 0;
      final controller = CollectionController<_TreeItem>(
        keyOf: (r) => r.id,
        parentKeyOf: (r) => r.parent,
        defaultPageSize: 2,
        dataLoader: (request) async {
          requests.add(request);
          final nodeId = request.extra?['nodeId'] as String?;
          final offset = switch (request.token) {
            OffsetToken(:final offset) => offset,
            _ => 0,
          };
          if (nodeId == 'folderA') {
            return PageResponse(
              items: [
                (id: 'a_${generation}_$offset', parent: 'folderA'),
                (id: 'a_${generation}_${offset + 1}', parent: 'folderA'),
              ],
              nextToken: PageToken.offset(offset + 2),
            );
          }
          if (offset == 0) {
            return const PageResponse(
              items: [
                (id: 'folderA', parent: null),
                (id: 'folderB', parent: null),
              ],
              nextToken: PageToken.offset(2),
              childHints: {'folderA': true},
            );
          }
          return const PageResponse(
            items: [
              (id: 'folderC', parent: null),
              (id: 'folderD', parent: null),
            ],
            nextToken: PageToken.end,
          );
        },
      );
      addTearDown(controller.dispose);

      // Load top-level page 1 and folderA children.
      await controller.load();
      await controller.loadChildren('folderA');
      expect(_treeIds(controller), ['folderA', 'folderB', 'a_0_0', 'a_0_1']);
      final snapWithFolder = controller.captureState();
      expect(snapWithFolder.pagination?.offsets, {'trailing': 2, 'folderA': 2});

      // Refresh triggers _replacing(), pruning idle _nodeAdapters['folderA'].
      generation = 1;
      await controller.refresh();
      expect(_treeIds(controller), ['folderA', 'folderB']);
      expect(controller.pagination.getToken('trailing'), const OffsetToken(2));

      // Re-add an existing child under folderA and restore the snapshot that
      // had folderA loaded, then restore a snapshot that omits folderA.
      controller.add((id: 'stale_child', parent: 'folderA'));
      controller.restoreState(snapWithFolder);
      controller.restoreState(
        CollectionSnapshot(
          pagination: PaginationSnapshot.fromOffsets(const {'trailing': 2}),
        ),
      );

      // Top-level trailing edge must NOT be reset!
      expect(controller.pagination.getToken('trailing'), const OffsetToken(2));
      expect(controller.pagination.getToken('folderA'), PageToken.empty);

      // Next trailing load must append page 2 at offset 2, NOT wipe items.
      requests.clear();
      await controller.load();
      expect(requests, hasLength(1));
      expect(requests.single.token, const OffsetToken(2));
      expect(_treeIds(controller), [
        'folderA',
        'folderB',
        'stale_child',
        'folderC',
        'folderD',
      ]);

      // Meanwhile folderA itself IS stale (tree node) and replaces its child.
      await controller.loadChildren('folderA');
      expect(_treeIds(controller), [
        'folderA',
        'folderB',
        'a_1_0',
        'a_1_1',
        'folderC',
        'folderD',
      ]);
    });

    test('restoring a snapshot that resets a child node pruned by reset() '
        'does not reset top-level edges or wipe items', () async {
      final items = _FakePagedItems();
      final pagination = PaginationState();
      final requests = <PageRequest>[];
      final pager = CollectionPager<String>(
        items,
        pagination,
        loader: (request) async {
          requests.add(request);
          final nodeId = request.extra?['nodeId'] as String?;
          if (nodeId == 'folderA') {
            return const PageResponse(
              items: ['a1', 'a2'],
              nextToken: PageToken.offset(2),
            );
          }
          if (request.token.isEmpty) {
            return const PageResponse(
              items: ['folderA', 'folderB'],
              nextToken: PageToken.offset(2),
              childHints: {'folderA': true},
            );
          }
          return const PageResponse(
            items: ['folderC', 'folderD'],
            nextToken: PageToken.end,
          );
        },
        pageSize: 2,
      );
      addTearDown(() {
        pager.dispose();
        pagination.dispose();
      });

      await pager.load(PaginationEdge.trailing, skipEmptyPages: false);
      await pager.loadChildren('folderA', PaginationEdge.none);
      expect(pager.debugNodeAdapterCount, 1);

      // reset() clears and disposes _nodeAdapters.
      pager.reset();
      expect(pager.debugNodeAdapterCount, 0);

      // Reload page 1, restore snapshot with folderA, then reset folderA.
      items.items.clear();
      await pager.load(PaginationEdge.trailing, skipEmptyPages: false);
      expect(items.items, ['folderA', 'folderB']);
      pager.restore(
        PaginationSnapshot.fromOffsets(const {'trailing': 2, 'folderA': 2}),
      );
      pager.restore(PaginationSnapshot.fromOffsets(const {'trailing': 2}));

      expect(pagination.getToken('trailing'), const OffsetToken(2));

      items.calls.clear();
      requests.clear();
      await pager.load(PaginationEdge.trailing, skipEmptyPages: false);
      expect(requests.single.token, const OffsetToken(2));
      expect(items.calls, ['append:folderC,folderD']);
      expect(items.items, ['folderA', 'folderB', 'folderC', 'folderD']);
    });

    test('cold-start restore resetting child nodes (plain and '
        'node:trailing) does not reset edges or wipe items', () async {
      final requests = <PageRequest>[];
      final controller = CollectionController<_TreeItem>(
        keyOf: (r) => r.id,
        parentKeyOf: (r) => r.parent,
        defaultPageSize: 2,
        dataLoader: (request) async {
          requests.add(request);
          final offset = switch (request.token) {
            OffsetToken(:final offset) => offset,
            _ => 0,
          };
          if (offset == 0) {
            return const PageResponse(
              items: [
                (id: 'folderA', parent: null),
                (id: 'trailing', parent: null),
              ],
              nextToken: PageToken.offset(2),
            );
          }
          return const PageResponse(
            items: [(id: 'folderC', parent: null)],
            nextToken: PageToken.end,
          );
        },
      );
      addTearDown(controller.dispose);

      // Load top-level page 1 only; loadChildren is NEVER called (cold start).
      await controller.load();
      expect(_treeIds(controller), ['folderA', 'trailing']);

      final trailingNodeId = PaginationEdge.node('trailing').id;
      expect(trailingNodeId, 'node:trailing');

      // Cold-start restore populates node offsets with no _nodeAdapters entry.
      controller.restoreState(
        CollectionSnapshot(
          pagination: PaginationSnapshot.fromOffsets({
            'trailing': 2,
            PaginationEdge.node('folderA').id: 4,
            trailingNodeId: 6,
          }),
        ),
      );

      // Next restore omits both child nodes while keeping trailing at 2.
      controller.restoreState(
        CollectionSnapshot(
          pagination: PaginationSnapshot.fromOffsets(const {'trailing': 2}),
        ),
      );

      expect(controller.pagination.getToken('trailing'), const OffsetToken(2));
      expect(controller.pagination.getToken('folderA'), PageToken.empty);
      expect(controller.pagination.getToken(trailingNodeId), PageToken.empty);

      requests.clear();
      await controller.load();
      expect(requests.single.token, const OffsetToken(2));
      expect(_treeIds(controller), ['folderA', 'trailing', 'folderC']);
    });

    test('cold-start EndToken on child node followed by capture/restore '
        'does not reset top-level edges or wipe items', () async {
      final controller = CollectionController<_TreeItem>(
        keyOf: (r) => r.id,
        parentKeyOf: (r) => r.parent,
        defaultPageSize: 2,
        dataLoader: (request) async {
          final offset = switch (request.token) {
            OffsetToken(:final offset) => offset,
            _ => 0,
          };
          if (offset == 0) {
            return const PageResponse(
              items: [
                (id: 'folderA', parent: null),
                (id: 'folderB', parent: null),
              ],
              nextToken: PageToken.offset(2),
            );
          }
          return const PageResponse(
            items: [(id: 'folderC', parent: null)],
            nextToken: PageToken.end,
          );
        },
      );
      addTearDown(controller.dispose);

      await controller.load();
      // Mark folderA exhausted without ever creating a node adapter.
      controller.pagination.register(
        PaginationEdge.node('folderA').id,
        initialToken: PageToken.end,
      );

      // captureState() omits EndToken, so restoreState() resets folderA only.
      controller.restoreState(controller.captureState());
      expect(controller.pagination.getToken('trailing'), const OffsetToken(2));

      await controller.load();
      expect(_treeIds(controller), ['folderA', 'folderB', 'folderC']);
    });

    test('restoring after nested refreshChildren pruned descendant adapter '
        'does not reset top-level edges', () async {
      final controller = CollectionController<_TreeItem>(
        keyOf: (r) => r.id,
        parentKeyOf: (r) => r.parent,
        initiallyExpanded: true,
        defaultPageSize: 2,
        dataLoader: (request) async {
          final nodeId = request.extra?['nodeId'] as String?;
          final offset = switch (request.token) {
            OffsetToken(:final offset) => offset,
            _ => 0,
          };
          if (nodeId == 'parent') {
            return const PageResponse(
              items: [(id: 'childA', parent: 'parent')],
              nextToken: PageToken.offset(1),
              childHints: {'childA': true},
            );
          }
          if (nodeId == 'childA') {
            return const PageResponse(
              items: [(id: 'gc1', parent: 'childA')],
              nextToken: PageToken.offset(1),
            );
          }
          if (offset == 0) {
            return const PageResponse(
              items: [(id: 'parent', parent: null)],
              nextToken: PageToken.offset(1),
              childHints: {'parent': true},
            );
          }
          return const PageResponse(
            items: [(id: 'parent2', parent: null)],
            nextToken: PageToken.end,
          );
        },
      );
      addTearDown(controller.dispose);

      await controller.load();
      await controller.loadChildren('parent');
      await controller.loadChildren('childA');
      final snap = controller.captureState();

      // refreshChildren('parent') replaces children and prunes childA adapter.
      await controller.refreshChildren('parent');
      controller.restoreState(snap);
      controller.restoreState(
        CollectionSnapshot(
          pagination: PaginationSnapshot.fromOffsets(const {
            'trailing': 1,
            'parent': 1,
          }),
        ),
      );

      expect(controller.pagination.getToken('trailing'), const OffsetToken(1));
      await controller.load();
      expect(_treeIds(controller), ['parent', 'childA', 'parent2']);
    });

    test(
      'restoring a snapshot that resets a genuine top-level edge '
      '(trailing) marks edges stale and replaces items on next load',
      () async {
        var generation = 0;
        final controller = CollectionController<_TreeItem>(
          keyOf: (r) => r.id,
          defaultPageSize: 2,
          dataLoader: (request) async {
            final offset = switch (request.token) {
              OffsetToken(:final offset) => offset,
              _ => 0,
            };
            return PageResponse(
              items: [
                (id: 'g${generation}_$offset', parent: null),
                (id: 'g${generation}_${offset + 1}', parent: null),
              ],
              nextToken: PageToken.offset(offset + 2),
            );
          },
        );
        addTearDown(controller.dispose);

        await controller.load();
        expect(_treeIds(controller), ['g0_0', 'g0_1']);

        // Snapshot omits trailing -> trailing is reset -> edges become stale.
        controller.restoreState(
          const CollectionSnapshot(pagination: PaginationSnapshot.empty()),
        );
        expect(controller.pagination.getToken('trailing'), PageToken.empty);

        generation = 1;
        await controller.load();
        expect(_treeIds(controller), ['g1_0', 'g1_1']);
      },
    );

    test('cold-start restore resetting a built-in edge (leading) resets '
        'other built-in edges (trailing) and replaces items', () async {
      final requests = <PageRequest>[];
      final controller = CollectionController<_TreeItem>(
        keyOf: (r) => r.id,
        defaultPageSize: 2,
        dataLoader: (request) async {
          requests.add(request);
          return const PageResponse(
            items: [(id: 'fresh1', parent: null), (id: 'fresh2', parent: null)],
            nextToken: PageToken.offset(2),
          );
        },
      );
      addTearDown(controller.dispose);

      // Cold start: neither trailing nor leading has ever loaded yet.
      controller.addAll(const [
        (id: 'old1', parent: null),
        (id: 'old2', parent: null),
      ]);
      controller.restoreState(
        CollectionSnapshot(
          pagination: PaginationSnapshot.fromOffsets(const {
            'trailing': 2,
            'leading': 4,
          }),
        ),
      );
      // Resetting leading must mark edges stale and reset trailing too.
      controller.restoreState(
        CollectionSnapshot(
          pagination: PaginationSnapshot.fromOffsets(const {'trailing': 2}),
        ),
      );

      expect(controller.pagination.getToken('trailing'), PageToken.empty);
      expect(controller.pagination.getToken('leading'), PageToken.empty);

      await controller.load();
      expect(requests.single.token, PageToken.empty);
      expect(_treeIds(controller), ['fresh1', 'fresh2']);
    });

    test('custom top-level edge reset marks edges stale both before and '
        'after reset()', () async {
      const customEdge = PaginationEdge('ancestors');
      var generation = 0;
      final requests = <PageRequest>[];
      final controller = CollectionController<_TreeItem>(
        keyOf: (r) => r.id,
        defaultPageSize: 2,
        dataLoader: (request) async {
          requests.add(request);
          return PageResponse(
            items: [(id: '${request.edge.id}_g$generation', parent: null)],
            nextToken: const PageToken.offset(1),
          );
        },
      );
      addTearDown(controller.dispose);

      // 1. Active custom edge + trailing edge.
      await controller.load(edge: customEdge);
      await controller.load();
      expect(_treeIds(controller), ['ancestors_g0', 'trailing_g0']);

      // Resetting customEdge must reset trailing and replace items on load.
      controller.restoreState(
        CollectionSnapshot(
          pagination: PaginationSnapshot.fromOffsets(const {'trailing': 1}),
        ),
      );
      expect(controller.pagination.getToken('trailing'), PageToken.empty);
      expect(controller.pagination.getToken(customEdge.id), PageToken.empty);

      generation = 1;
      requests.clear();
      await controller.load(edge: customEdge);
      expect(requests.single.token, PageToken.empty);
      expect(_treeIds(controller), ['ancestors_g1']);

      // 2. After controller.clear() (pager.reset()), customEdge is still known
      // as a top-level edge.
      controller.clear();
      generation = 2;
      await controller.load();
      expect(_treeIds(controller), ['trailing_g2']);

      controller.restoreState(
        CollectionSnapshot(
          pagination: PaginationSnapshot.fromOffsets({
            'trailing': 1,
            customEdge.id: 3,
          }),
        ),
      );
      controller.restoreState(
        CollectionSnapshot(
          pagination: PaginationSnapshot.fromOffsets(const {'trailing': 1}),
        ),
      );
      expect(controller.pagination.getToken('trailing'), PageToken.empty);

      generation = 3;
      requests.clear();
      await controller.load();
      expect(requests.single.token, PageToken.empty);
      expect(_treeIds(controller), ['trailing_g3']);
    });

    test('grouped partial section reset after pruning neither wipes '
        'top-level items nor replaces section rows', () async {
      final group = GroupManager<_GroupItem>(
        options: [
          GroupOption<_GroupItem, String>(
            id: 'team',
            valueBuilder: (r) => r.team,
          ),
        ],
      );
      final requests = <PageRequest>[];
      final controller = CollectionController<_GroupItem>(
        keyOf: (r) => r.id,
        group: group,
        defaultPageSize: 2,
        dataLoader: (request) async {
          requests.add(request);
          final section = request.extra?['nodeId'] as String?;
          final offset = switch (request.token) {
            OffsetToken(:final offset) => offset,
            _ => 0,
          };
          if (section == 'team:a') {
            return PageResponse(
              items: [(id: 'a_extra_$offset', team: 'a')],
              nextToken: PageToken.offset(offset + 1),
            );
          }
          if (offset == 0) {
            return const PageResponse(
              items: [(id: 'a0', team: 'a'), (id: 'b0', team: 'b')],
              nextToken: PageToken.offset(2),
              childHints: {'team:a': true},
            );
          }
          return const PageResponse(
            items: [(id: 'c0', team: 'c')],
            nextToken: PageToken.end,
          );
        },
      );
      addTearDown(() {
        controller.dispose();
        group.close();
      });

      // Top-level page gives a0 (team:a is a partial section, not whole).
      await controller.load();
      await controller.loadChildren('team:a');
      expect(_groupIds(controller), ['a0', 'b0', 'a_extra_0']);

      // Refresh prunes team:a from _nodeAdapters and restores top-level page 1.
      await controller.refresh();
      expect(_groupIds(controller), ['a0', 'b0']);

      // Restore team:a offset then reset team:a only.
      controller.restoreState(
        CollectionSnapshot(
          pagination: PaginationSnapshot.fromOffsets(const {
            'trailing': 2,
            'team:a': 1,
          }),
        ),
      );
      controller.restoreState(
        CollectionSnapshot(
          pagination: PaginationSnapshot.fromOffsets(const {'trailing': 2}),
        ),
      );

      // Trailing edge must stay at offset 2 and append c0 without wiping.
      expect(controller.pagination.getToken('trailing'), const OffsetToken(2));
      requests.clear();
      await controller.load();
      expect(requests.single.token, const OffsetToken(2));
      expect(_groupIds(controller), ['a0', 'b0', 'c0']);

      // Partial section team:a must append after a0, NOT wipe a0.
      await controller.loadChildren('team:a');
      expect(_groupIds(controller), ['a0', 'b0', 'c0', 'a_extra_0']);
    });

    test(
      'grouped whole section reset replaces only that section without '
      'resetting top-level edges, and pruning resets whole-section status',
      () async {
        final group = GroupManager<_GroupItem>(
          options: [
            GroupOption<_GroupItem, String>(
              id: 'team',
              valueBuilder: (r) => r.team,
            ),
          ],
        );
        var sectionGen = 0;
        var seedSectionAOnRefresh = false;
        final controller = CollectionController<_GroupItem>(
          keyOf: (r) => r.id,
          group: group,
          defaultPageSize: 2,
          dataLoader: (request) async {
            final section = request.extra?['nodeId'] as String?;
            final offset = switch (request.token) {
              OffsetToken(:final offset) => offset,
              _ => 0,
            };
            if (section == 'team:a') {
              return PageResponse(
                items: [(id: 'a_g${sectionGen}_0', team: 'a')],
                nextToken: PageToken.end,
              );
            }
            if (section == 'team:b') {
              return PageResponse(
                items: [(id: 'b_$offset', team: 'b')],
                nextToken: PageToken.offset(offset + 1),
              );
            }
            if (offset == 0) {
              return PageResponse(
                items: seedSectionAOnRefresh
                    ? const [(id: 'a_seed', team: 'a')]
                    : const [],
                nextToken: const PageToken.offset(1),
                childHints: const {'team:a': true, 'team:b': true},
              );
            }
            return const PageResponse(
              items: [(id: 'c_top', team: 'c')],
              nextToken: PageToken.end,
            );
          },
        );
        addTearDown(() {
          controller.dispose();
          group.close();
        });

        // Top-level page 1 leaves team:a and team:b empty (whole sections).
        await controller.load();
        await controller.loadChildren('team:a');
        await controller.loadChildren('team:b');
        expect(_groupIds(controller), ['a_g0_0', 'b_0']);

        // team:a is exhausted (EndToken) so capture/restore resets ONLY team:a.
        controller.restoreState(controller.captureState());
        expect(
          controller.pagination.getToken('trailing'),
          const OffsetToken(1),
        );
        expect(controller.pagination.getToken('team:b'), const OffsetToken(1));
        expect(controller.pagination.getToken('team:a'), PageToken.empty);

        // Next loadChildren('team:a') replaces team:a's rows without affecting
        // team:b or trailing.
        sectionGen = 1;
        await controller.loadChildren('team:a');
        expect(_groupIds(controller), ['a_g1_0', 'b_0']);

        // Top-level trailing load appends c_top at offset 1 without wiping.
        await controller.load();
        expect(_groupIds(controller), ['a_g1_0', 'b_0', 'c_top']);

        // Now refresh returns a_seed in team:a -> prunes team:a from
        // _nodeAdapters AND _wholeSectionIds.
        seedSectionAOnRefresh = true;
        await controller.refresh();
        expect(_groupIds(controller), ['a_seed']);

        // Restore team:a offset then reset team:a: it is now a partial
        // section, so loadChildren appends after a_seed and trailing stays.
        controller.restoreState(
          CollectionSnapshot(
            pagination: PaginationSnapshot.fromOffsets(const {
              'trailing': 1,
              'team:a': 1,
            }),
          ),
        );
        controller.restoreState(
          CollectionSnapshot(
            pagination: PaginationSnapshot.fromOffsets(const {'trailing': 1}),
          ),
        );
        expect(
          controller.pagination.getToken('trailing'),
          const OffsetToken(1),
        );

        sectionGen = 2;
        await controller.loadChildren('team:a');
        expect(_groupIds(controller), ['a_seed', 'a_g2_0']);
      },
    );

    test('cold-start restored tree node is marked stale on failed refresh '
        'and reset on replacing edge page', () async {
      var failRefresh = true;
      final controller = CollectionController<_TreeItem>(
        keyOf: (r) => r.id,
        parentKeyOf: (r) => r.parent,
        defaultPageSize: 2,
        dataLoader: (request) async {
          final nodeId = request.extra?['nodeId'] as String?;
          if (nodeId == 'folderA') {
            return const PageResponse(
              items: [(id: 'a_fresh', parent: 'folderA')],
              nextToken: PageToken.end,
            );
          }
          if (failRefresh) {
            throw StateError('offline');
          }
          return const PageResponse(
            items: [(id: 'folderA', parent: null)],
            nextToken: PageToken.offset(1),
            childHints: {'folderA': true},
          );
        },
      );
      addTearDown(controller.dispose);

      // Cold-start data + restored offsets (no _nodeAdapters entry yet).
      controller.addAll(const [
        (id: 'folderA', parent: null),
        (id: 'a_old', parent: 'folderA'),
      ]);
      controller.restoreState(
        CollectionSnapshot(
          pagination: PaginationSnapshot.fromOffsets(const {
            'trailing': 1,
            'folderA': 1,
          }),
        ),
      );

      // Failed refresh resets folderA and marks it stale even without a prior
      // node adapter, so loadChildren('folderA') replaces a_old.
      await expectLater(controller.refresh(), throwsStateError);
      await controller.loadChildren('folderA');
      expect(_treeIds(controller), ['folderA', 'a_fresh']);

      // Cold-start restored offset is also reset when a replacing top-level
      // edge page lands.
      controller.restoreState(
        CollectionSnapshot(
          pagination: PaginationSnapshot.fromOffsets(const {'folderB': 5}),
        ),
      );
      expect(controller.pagination.getToken('folderB'), const OffsetToken(5));
      failRefresh = false;
      await controller.load();
      expect(controller.pagination.getToken('folderB'), PageToken.empty);
      expect(_treeIds(controller), ['folderA']);
    });

    test('all built-in edges are edges on cold start while '
        'PaginationEdge.node counterparts are nodes', () async {
      const builtInEdges = [
        PaginationEdge.leading,
        PaginationEdge.trailing,
        PaginationEdge.top,
        PaginationEdge.bottom,
        PaginationEdge.left,
        PaginationEdge.right,
        PaginationEdge.none,
      ];

      for (final edge in builtInEdges) {
        final otherEdge = edge == PaginationEdge.trailing
            ? PaginationEdge.leading
            : PaginationEdge.trailing;
        final nodeId = PaginationEdge.node(edge.id).id;
        expect(nodeId, 'node:${edge.id}');

        // 1. Resetting the node counterpart must NOT reset otherEdge.
        final nodeItems = _FakePagedItems();
        final nodePagination = PaginationState();
        final nodePager = CollectionPager<String>(
          nodeItems,
          nodePagination,
          loader: (_) async => const PageResponse(
            items: ['next'],
            nextToken: PageToken.end,
          ),
          pageSize: 2,
        );
        nodeItems.items.add('existing');
        nodePager.restore(
          PaginationSnapshot.fromOffsets({otherEdge.id: 2, nodeId: 4}),
        );
        nodePager.restore(PaginationSnapshot.fromOffsets({otherEdge.id: 2}));
        expect(
          nodePagination.getToken(otherEdge.id),
          const OffsetToken(2),
          reason: 'resetting $nodeId must not reset ${otherEdge.id}',
        );
        await nodePager.load(otherEdge, skipEmptyPages: false);
        final expectedCall = otherEdge == PaginationEdge.leading
            ? 'prepend:next'
            : 'append:next';
        expect(
          nodeItems.calls,
          [expectedCall],
          reason: 'resetting $nodeId must not cause replace on ${otherEdge.id}',
        );
        nodePager.dispose();
        nodePagination.dispose();

        // 2. Resetting the built-in edge itself MUST reset otherEdge & replace.
        final edgeItems = _FakePagedItems();
        final edgePagination = PaginationState();
        final edgePager = CollectionPager<String>(
          edgeItems,
          edgePagination,
          loader: (_) async => const PageResponse(
            items: ['fresh'],
            nextToken: PageToken.end,
          ),
          pageSize: 2,
        );
        edgeItems.items.add('existing');
        edgePager.restore(
          PaginationSnapshot.fromOffsets({otherEdge.id: 2, edge.id: 4}),
        );
        edgePager.restore(PaginationSnapshot.fromOffsets({otherEdge.id: 2}));
        expect(
          edgePagination.getToken(otherEdge.id),
          PageToken.empty,
          reason: 'resetting ${edge.id} must reset ${otherEdge.id}',
        );
        await edgePager.load(otherEdge, skipEmptyPages: false);
        expect(
          edgeItems.calls,
          ['replaceAll:fresh'],
          reason: 'resetting ${edge.id} must replace on ${otherEdge.id}',
        );
        edgePager.dispose();
        edgePagination.dispose();
      }
    });

    test('restoring a non-empty offset for a node already marked stale by a '
        'failed refreshChildren resets it back to page 1 without touching '
        'top-level edges', () async {
      var failChild = false;
      final childTokens = <PageToken>[];
      final controller = CollectionController<_TreeItem>(
        keyOf: (r) => r.id,
        parentKeyOf: (r) => r.parent,
        defaultPageSize: 2,
        dataLoader: (request) async {
          final nodeId = request.extra?['nodeId'] as String?;
          if (nodeId == 'folderA') {
            childTokens.add(request.token);
            if (failChild) throw StateError('child down');
            return const PageResponse(
              items: [(id: 'a_fresh', parent: 'folderA')],
              nextToken: PageToken.offset(1),
            );
          }
          if (request.token.isEmpty) {
            return const PageResponse(
              items: [(id: 'folderA', parent: null)],
              nextToken: PageToken.offset(1),
              childHints: {'folderA': true},
            );
          }
          return const PageResponse(
            items: [(id: 'folderB', parent: null)],
            nextToken: PageToken.end,
          );
        },
      );
      addTearDown(controller.dispose);

      await controller.load();
      await controller.loadChildren('folderA');
      final snap = controller.captureState();

      failChild = true;
      await expectLater(
        controller.refreshChildren('folderA'),
        throwsStateError,
      );

      // Restoring old snapshot must keep trailing at offset 1, while forcing
      // stale folderA back to EmptyToken so loadChildren never sends offset 1
      // with replace: true.
      controller.restoreState(snap);
      expect(controller.pagination.getToken('trailing'), const OffsetToken(1));
      expect(controller.pagination.getToken('folderA'), PageToken.empty);

      failChild = false;
      childTokens.clear();
      await controller.loadChildren('folderA');
      expect(childTokens, [PageToken.empty]);
      await controller.load();
      expect(_treeIds(controller), ['folderA', 'a_fresh', 'folderB']);
    });
  });

  group('CollectionPager Round-3 regressions', () {
    test('R3-1a: load(skipEmptyPages: true) + dataLoader = null in flight '
        'does not throw TypeError and leaves edge idle', () async {
      final pending = <Completer<PageResponse<_TreeItem>>>[];
      final controller = CollectionController<_TreeItem>(
        keyOf: (r) => r.id,
        defaultPageSize: 2,
        dataLoader: (request) {
          final c = Completer<PageResponse<_TreeItem>>();
          pending.add(c);
          return c.future;
        },
      );
      addTearDown(controller.dispose);

      // Case 1: dataLoader = null while page 1 is in flight.
      final load1 = controller.load(skipEmptyPages: true);
      expect(pending, hasLength(1));
      controller.dataLoader = null;
      await load1;
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(controller.pagination.isLoading('trailing'), isFalse);
      expect(controller.pagination.hasError('trailing'), isFalse);
      expect(controller.pagination.getToken('trailing'), PageToken.empty);
      expect(pending, hasLength(1));

      // Late completion of retired request is ignored.
      pending.single.complete(
        const PageResponse(items: [], nextToken: PageToken.offset(2)),
      );
      await Future<void>.delayed(Duration.zero);
      expect(pending, hasLength(1));

      // Case 2: dataLoader = null between two empty pages (event-loop turn).
      var calls = 0;
      controller.dataLoader = (request) async {
        calls++;
        return const PageResponse(items: [], nextToken: PageToken.offset(2));
      };
      final load2 = controller.load(skipEmptyPages: true);
      // Let page 1 complete so _loadPastEmptyPages pauses at the turn yield.
      await Future<void>.microtask(() {});
      await Future<void>.microtask(() {});
      controller.dataLoader = null;
      await load2;
      await Future<void>.delayed(Duration.zero);

      expect(calls, 1);
      expect(controller.pagination.isLoading('trailing'), isFalse);
      expect(controller.pagination.hasError('trailing'), isFalse);
      expect(controller.pagination.getToken('trailing'), PageToken.empty);
    });

    test('R3-1b: load(skipEmptyPages: true) + clear() in flight fires zero '
        'phantom reloads and allows immediate fresh load', () async {
      final pending = <Completer<PageResponse<_TreeItem>>>[];
      final controller = CollectionController<_TreeItem>(
        keyOf: (r) => r.id,
        defaultPageSize: 2,
        dataLoader: (request) {
          final c = Completer<PageResponse<_TreeItem>>();
          pending.add(c);
          return c.future;
        },
      );
      addTearDown(controller.dispose);

      // Case 1: clear() while page 1 is in flight -> no phantom reload.
      final load1 = controller.load(skipEmptyPages: true);
      expect(pending, hasLength(1));
      controller.clear();
      await load1;
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(pending, hasLength(1));
      expect(controller.pagination.isLoading('trailing'), isFalse);
      expect(controller.pagination.hasError('trailing'), isFalse);

      // Case 2: clear() between empty pages -> no phantom reload.
      var calls = 0;
      controller.dataLoader = (request) async {
        calls++;
        return const PageResponse(items: [], nextToken: PageToken.offset(2));
      };
      final load2 = controller.load(skipEmptyPages: true);
      await Future<void>.microtask(() {});
      await Future<void>.microtask(() {});
      controller.clear();
      await load2;
      await Future<void>.delayed(Duration.zero);
      expect(calls, 1);

      // Case 3: immediate synchronous load(skipEmptyPages: true) after clear()
      // starts a fresh chain rather than joining the aborted one.
      final freshPending = <Completer<PageResponse<_TreeItem>>>[];
      controller.dataLoader = (request) {
        final c = Completer<PageResponse<_TreeItem>>();
        freshPending.add(c);
        return c.future;
      };
      final aborted = controller.load(skipEmptyPages: true);
      controller.clear();
      final restarted = controller.load(skipEmptyPages: true);
      expect(freshPending, hasLength(2));
      freshPending[1].complete(
        const PageResponse(
          items: [(id: 'fresh', parent: null)],
          nextToken: PageToken.end,
        ),
      );
      await Future.wait([aborted, restarted]);
      expect(_treeIds(controller), ['fresh']);
    });

    test('R3-2a: restoreState retires in-flight top-level edge load for both '
        'empty-token page 1 and non-empty-token page 2+', () async {
      final requests = <(PageRequest, Completer<PageResponse<_TreeItem>>)>[];
      final controller = CollectionController<_TreeItem>(
        keyOf: (r) => r.id,
        defaultPageSize: 2,
        dataLoader: (request) {
          final c = Completer<PageResponse<_TreeItem>>();
          requests.add((request, c));
          return c.future;
        },
      );
      addTearDown(controller.dispose);

      // 1. Page 1 (EmptyToken) in flight when restoreState sets offset 20.
      final stalePage1 = controller.load();
      expect(requests, hasLength(1));
      expect(requests[0].$1.token, PageToken.empty);

      controller.restoreState(
        CollectionSnapshot(
          pagination: PaginationSnapshot.fromOffsets(const {'trailing': 20}),
        ),
      );
      await stalePage1;
      expect(controller.pagination.isLoading('trailing'), isFalse);
      expect(controller.pagination.getToken('trailing'), const OffsetToken(20));

      // Next load MUST issue a fresh request at offset 20.
      final restoredLoad = controller.load();
      expect(requests, hasLength(2));
      expect(requests[1].$1.token, const OffsetToken(20));

      // Stale page 1 settles late: must NOT apply rows or clobber token.
      requests[0].$2.complete(
        const PageResponse(
          items: [(id: 'stale_p1', parent: null)],
          nextToken: PageToken.offset(2),
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(_treeIds(controller), isEmpty);
      expect(controller.pagination.isLoading('trailing'), isTrue);

      // Restored request at offset 20 lands cleanly.
      requests[1].$2.complete(
        const PageResponse(
          items: [(id: 'row_20', parent: null)],
          nextToken: PageToken.offset(22),
        ),
      );
      await restoredLoad;
      expect(_treeIds(controller), ['row_20']);
      expect(controller.pagination.getToken('trailing'), const OffsetToken(22));

      // 2. Page 2+ (non-empty token 22) in flight when restoreState sets 50.
      final stalePage2 = controller.load();
      expect(requests, hasLength(3));
      expect(requests[2].$1.token, const OffsetToken(22));

      controller.restoreState(
        CollectionSnapshot(
          pagination: PaginationSnapshot.fromOffsets(const {'trailing': 50}),
        ),
      );
      await stalePage2;
      expect(controller.pagination.getToken('trailing'), const OffsetToken(50));

      // Stale page 2 settles BEFORE next load: must NOT apply or clobber 50.
      requests[2].$2.complete(
        const PageResponse(
          items: [(id: 'stale_p2', parent: null)],
          nextToken: PageToken.offset(24),
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(_treeIds(controller), ['row_20']);
      expect(controller.pagination.getToken('trailing'), const OffsetToken(50));

      // Next load requests offset 50.
      final load50 = controller.load();
      expect(requests, hasLength(4));
      expect(requests[3].$1.token, const OffsetToken(50));
      requests[3].$2.complete(
        const PageResponse(
          items: [(id: 'row_50', parent: null)],
          nextToken: PageToken.offset(52),
        ),
      );
      await load50;
      expect(_treeIds(controller), ['row_20', 'row_50']);
      expect(controller.pagination.getToken('trailing'), const OffsetToken(52));

      // 3. Stale failure on a retired in-flight edge load does not set error.
      final staleErrLoad = controller.load();
      expect(requests, hasLength(5));
      controller.restoreState(
        CollectionSnapshot(
          pagination: PaginationSnapshot.fromOffsets(const {'trailing': 60}),
        ),
      );
      await staleErrLoad;
      requests[4].$2.completeError(StateError('stale failure'));
      await Future<void>.delayed(Duration.zero);
      expect(controller.pagination.hasError('trailing'), isFalse);
      expect(controller.pagination.getToken('trailing'), const OffsetToken(60));
    });

    test('R3-2b: restoreState retires in-flight loadChildren for both '
        'empty-token page 1 and non-empty-token page 2+', () async {
      final requests = <(PageRequest, Completer<PageResponse<_TreeItem>>)>[];
      final controller = CollectionController<_TreeItem>(
        keyOf: (r) => r.id,
        parentKeyOf: (r) => r.parent,
        defaultPageSize: 2,
        dataLoader: (request) {
          final c = Completer<PageResponse<_TreeItem>>();
          requests.add((request, c));
          return c.future;
        },
      );
      addTearDown(controller.dispose);

      // Seed root node with child hint.
      final initLoad = controller.load();
      requests
          .removeAt(0)
          .$2
          .complete(
            const PageResponse(
              items: [(id: 'folderA', parent: null)],
              nextToken: PageToken.offset(1),
              childHints: {'folderA': true},
            ),
          );
      await initLoad;

      // 1. Child page 1 (EmptyToken) in flight when restoreState sets 20.
      final staleChild1 = controller.loadChildren('folderA');
      expect(requests, hasLength(1));
      expect(requests[0].$1.token, PageToken.empty);
      expect(requests[0].$1.extra?['nodeId'], 'folderA');

      controller.restoreState(
        CollectionSnapshot(
          pagination: PaginationSnapshot.fromOffsets(const {
            'trailing': 1,
            'folderA': 20,
          }),
        ),
      );
      await staleChild1;
      expect(controller.pagination.isLoading('folderA'), isFalse);
      expect(controller.pagination.getToken('folderA'), const OffsetToken(20));

      final restoredChild = controller.loadChildren('folderA');
      expect(requests, hasLength(2));
      expect(requests[1].$1.token, const OffsetToken(20));
      expect(requests[1].$1.extra?['nodeId'], 'folderA');

      // Stale child page 1 resolves late: must NOT apply or clobber token.
      requests[0].$2.complete(
        const PageResponse(
          items: [(id: 'stale_c1', parent: 'folderA')],
          nextToken: PageToken.offset(2),
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(_treeIds(controller), ['folderA']);

      requests[1].$2.complete(
        const PageResponse(
          items: [(id: 'c_20', parent: 'folderA')],
          nextToken: PageToken.offset(22),
        ),
      );
      await restoredChild;
      expect(_treeIds(controller), ['folderA', 'c_20']);
      expect(controller.pagination.getToken('folderA'), const OffsetToken(22));

      // 2. Child page 2 (OffsetToken 22) in flight when restoreState sets 40.
      final staleChild2 = controller.loadChildren('folderA');
      expect(requests, hasLength(3));
      expect(requests[2].$1.token, const OffsetToken(22));

      controller.restoreState(
        CollectionSnapshot(
          pagination: PaginationSnapshot.fromOffsets(const {
            'trailing': 1,
            'folderA': 40,
          }),
        ),
      );
      await staleChild2;
      expect(controller.pagination.getToken('folderA'), const OffsetToken(40));

      requests[2].$2.complete(
        const PageResponse(
          items: [(id: 'stale_c2', parent: 'folderA')],
          nextToken: PageToken.offset(24),
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(_treeIds(controller), ['folderA', 'c_20']);
      expect(controller.pagination.getToken('folderA'), const OffsetToken(40));

      final child40 = controller.loadChildren('folderA');
      expect(requests, hasLength(4));
      expect(requests[3].$1.token, const OffsetToken(40));
      requests[3].$2.complete(
        const PageResponse(
          items: [(id: 'c_40', parent: 'folderA')],
          nextToken: PageToken.offset(42),
        ),
      );
      await child40;
      expect(_treeIds(controller), ['folderA', 'c_20', 'c_40']);
      expect(controller.pagination.getToken('folderA'), const OffsetToken(42));
    });

    test(
      'R3-2c: restoreState invalidates in-flight skipEmptyPages chain '
      'and allows immediate load(skipEmptyPages: true) at restored offset',
      () async {
        final requests = <(PageRequest, Completer<PageResponse<_TreeItem>>)>[];
        final controller = CollectionController<_TreeItem>(
          keyOf: (r) => r.id,
          defaultPageSize: 2,
          dataLoader: (request) {
            final c = Completer<PageResponse<_TreeItem>>();
            requests.add((request, c));
            return c.future;
          },
        );
        addTearDown(controller.dispose);

        final staleChain = controller.load(skipEmptyPages: true);
        expect(requests, hasLength(1));

        controller.restoreState(
          CollectionSnapshot(
            pagination: PaginationSnapshot.fromOffsets(const {'trailing': 10}),
          ),
        );
        final freshChain = controller.load(skipEmptyPages: true);
        expect(requests, hasLength(2));
        expect(requests[1].$1.token, const OffsetToken(10));

        // Stale page resolves empty -> must not trigger extra requests.
        requests[0].$2.complete(
          const PageResponse(items: [], nextToken: PageToken.offset(2)),
        );
        // Fresh chain skips empty offset 10, then lands at offset 12.
        requests[1].$2.complete(
          const PageResponse(items: [], nextToken: PageToken.offset(12)),
        );
        // Let the completion microtasks schedule _loadPastEmptyPages's turn
        // yield, then let that turn fire the offset-12 request.
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        expect(requests, hasLength(3));
        expect(requests[2].$1.token, const OffsetToken(12));
        requests[2].$2.complete(
          const PageResponse(
            items: [(id: 'hit_12', parent: null)],
            nextToken: PageToken.end,
          ),
        );
        await Future.wait([staleChain, freshChain]);
        expect(_treeIds(controller), ['hit_12']);
      },
    );

    test('R3-3a: cold-start custom top-level edge + stale edges resets token '
        'before replace: true (even in grouped/tree collections)', () async {
      const ancestors = PaginationEdge('ancestors');
      final requests = <PageRequest>[];
      final controller = CollectionController<_TreeItem>(
        keyOf: (r) => r.id,
        parentKeyOf: (r) => r.parent,
        defaultPageSize: 2,
        dataLoader: (request) async {
          requests.add(request);
          return PageResponse(
            items: [
              (id: '${request.edge.id}_p1', parent: null),
            ],
            nextToken: const PageToken.offset(1),
          );
        },
      );
      addTearDown(controller.dispose);

      // Fresh tree controller with initial items; ancestors has never loaded.
      controller.addAll(const [
        (id: 'old1', parent: null),
        (id: 'old2', parent: null),
      ]);
      controller.restoreState(
        CollectionSnapshot(
          pagination: PaginationSnapshot.fromOffsets(const {
            'trailing': 2,
            'ancestors': 20,
          }),
        ),
      );
      // Omitting 'trailing' marks _edgesStale = true.
      controller.restoreState(
        CollectionSnapshot(
          pagination: PaginationSnapshot.fromOffsets(const {'ancestors': 20}),
        ),
      );

      // Loading ancestors MUST reset its token to EmptyToken before replace!
      await controller.load(edge: ancestors);
      expect(requests, hasLength(1));
      expect(requests.single.edge, ancestors);
      expect(requests.single.token, PageToken.empty);
      expect(_treeIds(controller), ['ancestors_p1']);
      expect(controller.pagination.getToken('ancestors'), const OffsetToken(1));
    });

    test('R3-3b: cold-start flat collection with custom edges only marks '
        '_edgesStale and resets sibling custom edge on restore', () async {
      const ancestors = PaginationEdge('ancestors');
      const descendants = PaginationEdge('descendants');
      final requests = <PageRequest>[];
      final controller = CollectionController<_TreeItem>(
        keyOf: (r) => r.id,
        defaultPageSize: 2,
        dataLoader: (request) async {
          requests.add(request);
          return PageResponse(
            items: [(id: '${request.edge.id}_fresh', parent: null)],
            nextToken: const PageToken.offset(1),
          );
        },
      );
      addTearDown(controller.dispose);

      // Cold-start flat collection (no tree, no grouping) with initial rows.
      controller.addAll(const [
        (id: 'old1', parent: null),
        (id: 'old2', parent: null),
      ]);
      controller.restoreState(
        CollectionSnapshot(
          pagination: PaginationSnapshot.fromOffsets({
            ancestors.id: 10,
            descendants.id: 20,
          }),
        ),
      );

      // Omitting 'ancestors' must classify it as a top-level edge, mark
      // _edgesStale = true, and reset sibling custom edge 'descendants'.
      controller.restoreState(
        CollectionSnapshot(
          pagination: PaginationSnapshot.fromOffsets({descendants.id: 20}),
        ),
      );
      expect(controller.pagination.getToken(ancestors.id), PageToken.empty);
      expect(controller.pagination.getToken(descendants.id), PageToken.empty);

      // Next load on descendants must request EmptyToken and replace old rows.
      await controller.load(edge: descendants);
      expect(requests, hasLength(1));
      expect(requests.single.edge, descendants);
      expect(requests.single.token, PageToken.empty);
      expect(_treeIds(controller), ['descendants_fresh']);
    });

    test('R3-polish: failed refreshChildren on outer group does not mark '
        'nested partial group section stale, while keeping nested whole '
        'section stale', () async {
      final group = GroupManager<({String id, String team, String sub})>(
        options: [
          GroupOption<({String id, String team, String sub}), String>(
            id: 'team',
            valueBuilder: (r) => r.team,
          ),
          GroupOption<({String id, String team, String sub}), String>(
            id: 'sub',
            valueBuilder: (r) => r.sub,
          ),
        ],
      );
      var failOuter = false;
      var gen = 0;
      final controller =
          CollectionController<({String id, String team, String sub})>(
            keyOf: (r) => r.id,
            group: group,
            defaultPageSize: 2,
            dataLoader: (request) async {
              final section = request.extra?['nodeId'] as String?;
              if (section == 'team:a') {
                if (failOuter) throw StateError('outer failed');
                return const PageResponse(items: [], nextToken: PageToken.end);
              }
              if (section == 'team:a/sub:partial') {
                return PageResponse(
                  items: [
                    (id: 'partial_extra_$gen', team: 'a', sub: 'partial'),
                  ],
                  nextToken: PageToken.offset(gen + 1),
                );
              }
              if (section == 'team:a/sub:whole') {
                return PageResponse(
                  items: [(id: 'whole_row_$gen', team: 'a', sub: 'whole')],
                  nextToken: PageToken.offset(gen + 1),
                );
              }
              // Top-level page seeds team:a/sub:partial (making it partial) and
              // leaves team:a/sub:whole empty (making it a whole section).
              return const PageResponse(
                items: [(id: 'seed_partial', team: 'a', sub: 'partial')],
                nextToken: PageToken.end,
                childHints: {
                  'team:a': true,
                  'team:a/sub:partial': true,
                  'team:a/sub:whole': true,
                },
              );
            },
          );
      addTearDown(() {
        controller.dispose();
        group.close();
      });

      await controller.load();
      await controller.loadChildren('team:a/sub:partial');
      await controller.loadChildren('team:a/sub:whole');
      expect(
        [for (final r in controller.sourceItems) r.id],
        ['seed_partial', 'partial_extra_0', 'whole_row_0'],
      );

      // Outer group refreshChildren fails: nested partial section MUST NOT be
      // marked stale, while nested whole section IS marked stale.
      failOuter = true;
      await expectLater(
        controller.refreshChildren('team:a'),
        throwsStateError,
      );

      gen = 1;
      await controller.loadChildren('team:a/sub:partial');
      expect(
        [for (final r in controller.sourceItems) r.id],
        containsAll(['seed_partial', 'partial_extra_0', 'partial_extra_1']),
      );

      await controller.loadChildren('team:a/sub:whole');
      final ids = [for (final r in controller.sourceItems) r.id];
      expect(
        ids,
        containsAll(['seed_partial', 'partial_extra_1', 'whole_row_1']),
      );
      expect(ids, isNot(contains('whole_row_0')));
    });
  });

  group('CollectionPager Round-4 regressions', () {
    for (final override in [PageApplication.append, PageApplication.prepend]) {
      test('R4-2a: refresh() and stale restore() whose loader overrides '
          'PageResponse.application to ${override.name} clear _edgesStale so '
          'page 2 advances cleanly', () async {
        final tokens = <PageToken>[];
        var seq = 0;
        var overrideNext = false;
        final controller = CollectionController<_TreeItem>(
          keyOf: (r) => r.id,
          defaultPageSize: 10,
          dataLoader: (request) async {
            tokens.add(request.token);
            seq++;
            if (request.token.isEmpty) {
              final app = overrideNext ? override : null;
              overrideNext = false;
              return PageResponse(
                items: [(id: 'p1_$seq', parent: null)],
                nextToken: const PageToken.offset(10),
                application: app,
              );
            }
            if (request.token == const OffsetToken(10)) {
              return PageResponse(
                items: [(id: 'p2_$seq', parent: null)],
                nextToken: const PageToken.offset(20),
              );
            }
            throw StateError('Unexpected token: ${request.token}');
          },
        );
        addTearDown(controller.dispose);

        // Initial load populates page 1.
        await controller.load();
        expect(_treeIds(controller), ['p1_1']);
        expect(
          controller.pagination.getToken('trailing'),
          const OffsetToken(10),
        );

        // 1. refresh() whose response overrides application to append/prepend.
        tokens.clear();
        overrideNext = true;
        await controller.refresh();
        expect(tokens, [PageToken.empty]);
        expect(
          controller.pagination.getToken('trailing'),
          const OffsetToken(10),
        );
        expect(
          _treeIds(controller),
          override == PageApplication.prepend
              ? ['p1_2', 'p1_1']
              : ['p1_1', 'p1_2'],
        );

        // Page 2 MUST load from OffsetToken(10) rather than resetting to empty!
        await controller.load();
        expect(tokens, [PageToken.empty, const OffsetToken(10)]);
        expect(
          controller.pagination.getToken('trailing'),
          const OffsetToken(20),
        );
        expect(
          _treeIds(controller),
          override == PageApplication.prepend
              ? ['p1_2', 'p1_1', 'p2_3']
              : ['p1_1', 'p1_2', 'p2_3'],
        );

        // 2. Stale restore() (omitting trailing) whose page 1 overrides
        // application to append/prepend.
        controller.restoreState(
          const CollectionSnapshot(pagination: PaginationSnapshot.empty()),
        );
        tokens.clear();
        overrideNext = true;
        await controller.load();
        expect(tokens, [PageToken.empty]);
        expect(
          controller.pagination.getToken('trailing'),
          const OffsetToken(10),
        );

        // Next load MUST request OffsetToken(10), not PageToken.empty!
        await controller.load();
        expect(tokens, [PageToken.empty, const OffsetToken(10)]);
        expect(
          controller.pagination.getToken('trailing'),
          const OffsetToken(20),
        );
        expect(_treeIds(controller), contains('p2_5'));
      });
    }

    test('R4-2b: empty page 1 with application: PageApplication.append after '
        'stale restore/refresh under skipEmptyPages: true advances to page 2 '
        'instead of infinite looping', () async {
      final tokens = <PageToken>[];
      final controller = CollectionController<_TreeItem>(
        keyOf: (r) => r.id,
        defaultPageSize: 10,
        dataLoader: (request) async {
          tokens.add(request.token);
          if (tokens.length > 5) {
            throw StateError('Infinite loop detected: $tokens');
          }
          if (request.token.isEmpty) {
            return const PageResponse(
              items: [],
              nextToken: PageToken.offset(10),
              application: PageApplication.append,
            );
          }
          if (request.token == const OffsetToken(10)) {
            return const PageResponse(
              items: [(id: 'row_10', parent: null)],
              nextToken: PageToken.offset(20),
            );
          }
          return const PageResponse(items: [], nextToken: PageToken.end);
        },
      );
      addTearDown(controller.dispose);

      // Put pager into _edgesStale = true via stale restore on an empty list.
      controller.restoreState(
        CollectionSnapshot(
          pagination: PaginationSnapshot.fromOffsets(const {'trailing': 10}),
        ),
      );
      controller.restoreState(
        const CollectionSnapshot(pagination: PaginationSnapshot.empty()),
      );

      await controller.load(skipEmptyPages: true);
      expect(tokens, [PageToken.empty, const OffsetToken(10)]);
      expect(_treeIds(controller), ['row_10']);
      expect(controller.pagination.getToken('trailing'), const OffsetToken(20));

      // Also verify after failed refresh() leaving _edgesStale = true.
      controller.clear();
      var failOnce = true;
      tokens.clear();
      controller.dataLoader = (request) async {
        tokens.add(request.token);
        if (tokens.length > 5) {
          throw StateError('Infinite loop detected: $tokens');
        }
        if (failOnce) {
          failOnce = false;
          throw StateError('transient');
        }
        if (request.token.isEmpty) {
          return const PageResponse(
            items: [],
            nextToken: PageToken.offset(10),
            application: PageApplication.prepend,
          );
        }
        return const PageResponse(
          items: [(id: 'row_after_refresh', parent: null)],
          nextToken: PageToken.offset(20),
        );
      };
      await expectLater(controller.refresh(), throwsStateError);
      tokens.clear();

      await controller.load(skipEmptyPages: true);
      expect(tokens, [PageToken.empty, const OffsetToken(10)]);
      expect(_treeIds(controller), ['row_after_refresh']);
      expect(controller.pagination.getToken('trailing'), const OffsetToken(20));
    });

    test('R4-3a: cold-start grouped restore followed by switching to ungrouped '
        'preserves trailing offset and items', () async {
      final teamOption = GroupOption<_GroupItem, String>(
        id: 'team',
        valueBuilder: (r) => r.team,
      );
      final group = GroupManager<_GroupItem>(options: [teamOption]);
      final requests = <PageRequest>[];
      final controller = CollectionController<_GroupItem>(
        keyOf: (r) => r.id,
        group: group,
        defaultPageSize: 20,
        dataLoader: (request) async {
          requests.add(request);
          final offset = switch (request.token) {
            OffsetToken(:final offset) => offset,
            _ => 0,
          };
          if (offset == 0) {
            return const PageResponse(
              items: [(id: 'a0', team: 'a'), (id: 'b0', team: 'b')],
              nextToken: PageToken.offset(20),
            );
          }
          return PageResponse(
            items: [(id: 'row_$offset', team: 'c')],
            nextToken: PageToken.offset(offset + 20),
          );
        },
      );
      addTearDown(() {
        controller.dispose();
        group.close();
      });

      await controller.load();
      expect(_groupIds(controller), ['a0', 'b0']);

      // 1. Cold-start grouped restore, then restoreState switching to
      // ungrouped while omitting 'team:a'.
      controller.restoreState(
        CollectionSnapshot(
          pagination: PaginationSnapshot.fromOffsets(const {
            'trailing': 20,
            'team:a': 10,
          }),
        ),
      );
      controller.restoreState(
        CollectionSnapshot(
          group: const GroupSnapshot.empty(),
          pagination: PaginationSnapshot.fromOffsets(const {'trailing': 20}),
        ),
      );

      expect(controller.pagination.getToken('trailing'), const OffsetToken(20));
      expect(controller.pagination.getToken('team:a'), PageToken.empty);

      requests.clear();
      await controller.load();
      expect(requests, hasLength(1));
      expect(requests.single.token, const OffsetToken(20));
      expect(_groupIds(controller), ['a0', 'b0', 'row_20']);

      // 2. Start flat (ungrouped), restore grouped snapshot with 'team:b',
      // then manually ungroup and restore flat pagination.
      final groupedSnap = CollectionSnapshot(
        group: GroupSnapshot.fromData(activeIds: const ['team']),
        pagination: PaginationSnapshot.fromOffsets(const {
          'trailing': 40,
          'team:b': 15,
        }),
      );
      controller.restoreState(groupedSnap);
      teamOption.enabled = false;
      controller.restoreState(
        CollectionSnapshot(
          pagination: PaginationSnapshot.fromOffsets(const {'trailing': 40}),
        ),
      );

      expect(controller.pagination.getToken('trailing'), const OffsetToken(40));
      expect(controller.pagination.getToken('team:b'), PageToken.empty);

      requests.clear();
      await controller.load();
      expect(requests, hasLength(1));
      expect(requests.single.token, const OffsetToken(40));
      expect(_groupIds(controller), ['a0', 'b0', 'row_20', 'row_40']);
    });

    test('R4-3b: tree restore with node:trailing and folderA followed by '
        'setTree(null) and flat restore preserves trailing offset and '
        'items', () async {
      final requests = <PageRequest>[];
      final controller = CollectionController<_TreeItem>(
        keyOf: (r) => r.id,
        parentKeyOf: (r) => r.parent,
        defaultPageSize: 20,
        dataLoader: (request) async {
          requests.add(request);
          final offset = switch (request.token) {
            OffsetToken(:final offset) => offset,
            _ => 0,
          };
          if (offset == 0) {
            return const PageResponse(
              items: [
                (id: 'folderA', parent: null),
                (id: 'trailing', parent: null),
              ],
              nextToken: PageToken.offset(20),
            );
          }
          return PageResponse(
            items: [(id: 'row_$offset', parent: null)],
            nextToken: PageToken.offset(offset + 20),
          );
        },
      );
      addTearDown(controller.dispose);

      await controller.load();
      expect(_treeIds(controller), ['folderA', 'trailing']);

      // Cold-start tree restore with both 'node:trailing' and 'folderA'.
      controller.restoreState(
        CollectionSnapshot(
          pagination: PaginationSnapshot.fromOffsets(const {
            'trailing': 20,
            'node:trailing': 5,
            'folderA': 5,
          }),
        ),
      );

      // Leave tree mode -> collection is now flat (!hasNodes).
      controller.setTree(null);
      expect(controller.isTree, isFalse);

      // Flat restore omits 'node:trailing' and 'folderA': MUST NOT mark edges
      // stale or reset 'trailing'.
      controller.restoreState(
        CollectionSnapshot(
          pagination: PaginationSnapshot.fromOffsets(const {'trailing': 20}),
        ),
      );
      expect(controller.pagination.getToken('trailing'), const OffsetToken(20));
      expect(controller.pagination.getToken('node:trailing'), PageToken.empty);
      expect(controller.pagination.getToken('folderA'), PageToken.empty);

      requests.clear();
      await controller.load();
      expect(requests, hasLength(1));
      expect(requests.single.token, const OffsetToken(20));
      expect(_treeIds(controller), ['folderA', 'trailing', 'row_20']);

      // Also verify a pure flat collection (never tree, never grouped) never
      // treats 'node:...' prefixed ids as top-level edges.
      final flatRequests = <PageRequest>[];
      final flat = CollectionController<_TreeItem>(
        keyOf: (r) => r.id,
        defaultPageSize: 20,
        dataLoader: (request) async {
          flatRequests.add(request);
          return const PageResponse(
            items: [(id: 'flat_20', parent: null)],
            nextToken: PageToken.offset(40),
          );
        },
      );
      addTearDown(flat.dispose);
      flat.add(const (id: 'flat_0', parent: null));
      flat.restoreState(
        CollectionSnapshot(
          pagination: PaginationSnapshot.fromOffsets(const {
            'trailing': 20,
            'node:trailing': 5,
          }),
        ),
      );
      flat.restoreState(
        CollectionSnapshot(
          pagination: PaginationSnapshot.fromOffsets(const {'trailing': 20}),
        ),
      );
      expect(flat.pagination.getToken('trailing'), const OffsetToken(20));
      await flat.load();
      expect(flatRequests.single.token, const OffsetToken(20));
      expect(_treeIds(flat), ['flat_0', 'flat_20']);
    });
  });

  group('CollectionPager & restoreState Round-5 regressions', () {
    test('R5-1a: Flat -> Grouped restoreState preserves restored group '
        'offsets instead of wiping them in _resetEdges()', () async {
      for (final sliced in [false, true]) {
        final teamOption = GroupOption<_GroupItem, String>(
          id: 'team',
          valueBuilder: (r) => r.team,
          enabled: false,
        );
        final group = GroupManager<_GroupItem>(options: [teamOption]);
        final requests = <PageRequest>[];
        final controller = CollectionController<_GroupItem>(
          keyOf: (r) => r.id,
          group: group,
          defaultPageSize: 20,
          sliceThreshold: sliced ? 0 : null,
          sliceBudget: Duration.zero,
          dataLoader: (request) async {
            requests.add(request);
            final nodeId = request.extra?['nodeId'] as String?;
            if (nodeId == 'team:a') {
              return const PageResponse(
                items: [(id: 'a_from_10', team: 'a')],
                nextToken: PageToken.offset(20),
              );
            }
            return const PageResponse(
              items: [(id: 'a0', team: 'a'), (id: 'b0', team: 'b')],
              nextToken: PageToken.offset(20),
              childHints: {'team:a': true},
            );
          },
        );
        addTearDown(() {
          controller.dispose();
          group.close();
        });

        // Start flat and load page 1 so 'trailing' is at OffsetToken(20).
        await controller.load();
        expect(controller.group!.hasActiveGroups, isFalse);
        expect(
          controller.pagination.getToken('trailing'),
          const OffsetToken(20),
        );

        // Flat -> Grouped restoreState omitting 'trailing' while restoring
        // 'team:a' at OffsetToken(10).
        controller.restoreState(
          CollectionSnapshot(
            group: GroupSnapshot.fromData(activeIds: const ['team']),
            pagination: PaginationSnapshot.fromOffsets(const {'team:a': 10}),
          ),
        );

        expect(controller.pagination.getToken('trailing'), PageToken.empty);
        expect(
          controller.pagination.getToken('team:a'),
          const OffsetToken(10),
          reason: 'sliced=$sliced',
        );

        // Loading children for 'team:a' MUST resume from OffsetToken(10).
        requests.clear();
        await controller.loadChildren('team:a');
        expect(requests, hasLength(1));
        expect(requests.single.extra?['nodeId'], 'team:a');
        expect(requests.single.token, const OffsetToken(10));

        // Top-level trailing edge was omitted -> next load() still replaces.
        requests.clear();
        await controller.load();
        expect(requests, hasLength(1));
        expect(requests.single.token, PageToken.empty);
        expect(_groupIds(controller), ['a0', 'b0']);

        if (sliced) await controller.whenSettled();
      }
    });

    test(
      'R5-1b: Grouped -> Flat restoreState with custom flat edge '
      'does not poison _knownNodeIds and replaces on subsequent omit',
      () async {
        for (final sliced in [false, true]) {
          final teamOption = GroupOption<_GroupItem, String>(
            id: 'team',
            valueBuilder: (r) => r.team,
          );
          final group = GroupManager<_GroupItem>(options: [teamOption]);
          final requests = <PageRequest>[];
          var generation = 0;
          final controller = CollectionController<_GroupItem>(
            keyOf: (r) => r.id,
            group: group,
            defaultPageSize: 20,
            sliceThreshold: sliced ? 0 : null,
            sliceBudget: Duration.zero,
            dataLoader: (request) async {
              requests.add(request);
              generation++;
              return PageResponse(
                items: [(id: 'fresh_$generation', team: 'a')],
                nextToken: const PageToken.offset(20),
              );
            },
          );
          addTearDown(() {
            controller.dispose();
            group.close();
          });

          controller.addAll(const [
            (id: 'seed_a', team: 'a'),
            (id: 'seed_b', team: 'b'),
          ]);
          // While grouped, only 'team:a' has an offset (no 'trailing').
          controller.restoreState(
            CollectionSnapshot(
              pagination: PaginationSnapshot.fromOffsets(const {'team:a': 10}),
            ),
          );
          // Grouped -> Flat restoreState: drops 'team:a' (known node, NOT
          // stale) and sets custom flat edge 'feed': 20 (NOT poisoned in
          // _knownNodeIds).
          controller.restoreState(
            CollectionSnapshot(
              group: const GroupSnapshot.empty(),
              pagination: PaginationSnapshot.fromOffsets(const {'feed': 20}),
            ),
          );
          expect(controller.pagination.getToken('feed'), const OffsetToken(20));

          // Flat restore omitting 'feed' MUST classify 'feed' as a top-level
          // edge, set _edgesStale = true, and replace rows on next
          // load(edge: PaginationEdge('feed')).
          controller.restoreState(
            const CollectionSnapshot(pagination: PaginationSnapshot.empty()),
          );
          expect(controller.pagination.getToken('feed'), PageToken.empty);

          requests.clear();
          await controller.load(edge: const PaginationEdge('feed'));
          expect(requests, hasLength(1));
          expect(requests.single.edge, const PaginationEdge('feed'));
          expect(requests.single.token, PageToken.empty);
          expect(
            _groupIds(controller),
            ['fresh_$generation'],
            reason: 'stale rows must be replaced (sliced=$sliced)',
          );

          if (sliced) await controller.whenSettled();
        }
      },
    );

    test('R5-1 polish: manual ungrouping records directly-registered group '
        'nodes before rebuilding', () async {
      final teamOption = GroupOption<_GroupItem, String>(
        id: 'team',
        valueBuilder: (r) => r.team,
      );
      final group = GroupManager<_GroupItem>(options: [teamOption]);
      final requests = <PageRequest>[];
      final controller = CollectionController<_GroupItem>(
        keyOf: (r) => r.id,
        group: group,
        defaultPageSize: 20,
        dataLoader: (request) async {
          requests.add(request);
          return const PageResponse(
            items: [(id: 'row_20', team: 'b')],
            nextToken: PageToken.offset(40),
          );
        },
      );
      addTearDown(() {
        controller.dispose();
        group.close();
      });

      controller.add(const (id: 'a0', team: 'a'));
      // Register 'team:a' directly on pagination (bypassing restoreState).
      controller.pagination.restoreState(
        PaginationSnapshot.fromOffsets(const {'trailing': 20, 'team:a': 10}),
      );

      // Manual ungroup fires _onGroupChanged() -> records 'team:a'.
      teamOption.enabled = false;

      // Flat restore omitting 'team:a' must NOT treat 'team:a' as a top-level
      // edge or wipe 'trailing'.
      controller.restoreState(
        CollectionSnapshot(
          pagination: PaginationSnapshot.fromOffsets(const {'trailing': 20}),
        ),
      );
      expect(controller.pagination.getToken('trailing'), const OffsetToken(20));

      await controller.load();
      expect(requests.single.token, const OffsetToken(20));
      expect(_groupIds(controller), ['a0', 'row_20']);
    });

    test('R5-2a: restoreState inside batch() and configure() preserves '
        'restored inverted selection on remote filter change, fires refresh, '
        'and clears on subsequent remote filter mutation', () async {
      for (final mode in ['batch', 'configure']) {
        final status = Filter<_GroupItem, String>(
          id: 'status',
          test: (r, v) => r.team == v,
          source: TransformSource.remote,
        );
        final filter = FilterManager<_GroupItem>(filters: [status]);
        final loadedFilters = <Set<Object?>>[];
        var refreshCallbacks = 0;
        var listenerCalls = 0;
        final controller = CollectionController<_GroupItem>(
          keyOf: (r) => r.id,
          filter: filter,
          dataLoader: (request) async {
            final values =
                request.filters
                    ?.where((f) => f.id == 'status')
                    .expand((f) => f.values)
                    .toSet() ??
                const <Object?>{};
            loadedFilters.add(values);
            return const PageResponse(
              items: [(id: 'r1', team: 'closed'), (id: 'r2', team: 'closed')],
              nextToken: PageToken.end,
            );
          },
        );
        addTearDown(() {
          controller.dispose();
          filter.close();
        });

        controller.addAll(const [
          (id: 'r1', team: 'open'),
          (id: 'r2', team: 'open'),
        ]);
        status.add('open');
        await Future<void>.delayed(Duration.zero);
        loadedFilters.clear();

        // Also seed an inverted selection on a non-default scope to verify it
        // is still cleared when the remote filter changes.
        controller.selection.selectAllExcept(
          except: const {'r2'},
          scope: 'other',
        );

        controller
          ..addRemoteRefreshListener((_) => refreshCallbacks++)
          ..addChangeListener(() => listenerCalls++);

        final snapshot = CollectionSnapshot(
          filter: FilterSnapshot.fromValues(const {
            'status': ['closed'],
          }),
          selection: SelectionSnapshot.allExcept(const {'r1'}),
        );

        void runInMode(void Function() fn) {
          if (mode == 'batch') {
            controller.batch(fn);
          } else {
            controller.configure(fn);
          }
        }

        listenerCalls = 0;
        runInMode(() => controller.restoreState(snapshot));

        if (mode == 'configure') {
          expect(listenerCalls, 0, reason: 'configure must not notify');
        }
        expect(
          controller.selection.isInverted(),
          isTrue,
          reason: '$mode must preserve restored inverted selection',
        );
        expect(controller.selection.excludedKeys(), const {'r1'});
        expect(
          controller.selection.isInverted(scope: 'other'),
          isFalse,
          reason: '$mode must still clear non-default stale inverted scopes',
        );
        expect(
          refreshCallbacks,
          1,
          reason: '$mode must still fire remote refresh',
        );

        await Future<void>.delayed(Duration.zero);
        expect(loadedFilters, [
          const {'closed'},
        ]);
        // Selection stays intact after the remote refresh response lands.
        expect(controller.selection.isInverted(), isTrue);
        expect(controller.selection.excludedKeys(), const {'r1'});

        // Now verify a subsequent remote filter change inside the SAME outer
        // batch/configure STILL clears the restored inverted selection!
        loadedFilters.clear();
        refreshCallbacks = 0;
        final snap2 = CollectionSnapshot(
          filter: FilterSnapshot.fromValues(const {
            'status': ['pending'],
          }),
          selection: SelectionSnapshot.allExcept(const {'r2'}),
        );
        runInMode(() {
          controller.restoreState(snap2);
          status.replaceAll(const ['archived']);
        });

        expect(
          controller.selection.isInverted(),
          isFalse,
          reason: '$mode: later remote filter change must clear selection',
        );
        expect(controller.selection.isEmpty, isTrue);
        expect(refreshCallbacks, 1);

        await Future<void>.delayed(Duration.zero);
        expect(loadedFilters, [
          const {'archived'},
        ]);

        // Also verify reverting back to the pre-batch remote filter in the
        // same outer batch clears the selection restored for the intermediate
        // filter without a redundant refresh.
        loadedFilters.clear();
        refreshCallbacks = 0;
        runInMode(() {
          controller.restoreState(
            CollectionSnapshot(
              filter: FilterSnapshot.fromValues(const {
                'status': ['draft'],
              }),
              selection: SelectionSnapshot.allExcept(const {'r1'}),
            ),
          );
          status.replaceAll(const ['archived']);
        });
        expect(
          controller.selection.isInverted(),
          isFalse,
          reason:
              '$mode: reverting remote filter after restore must clear '
              'restored inverted selection',
        );
        expect(refreshCallbacks, 0);
      }
    });

    test('R5-2b: configure(() => restoreState(snapshot)) on a tree with local '
        'filter preserves CollapseSnapshot.decidedInFilter', () async {
      for (final nested in [false, true]) {
        FilterManager<_TreeItem> makeFilter() => FilterManager<_TreeItem>(
          filters: [
            Filter<_TreeItem, String>(
              id: 'match',
              test: (r, v) => r.id.startsWith(v),
            ),
          ],
        );

        const items = <_TreeItem>[
          (id: 'parentA', parent: null),
          (id: 'hit_A', parent: 'parentA'),
          (id: 'parentB', parent: null),
          (id: 'hit_B', parent: 'parentB'),
        ];

        final sourceFilter = makeFilter();
        final source = CollectionController<_TreeItem>(
          keyOf: (r) => r.id,
          parentKeyOf: (r) => r.parent,
          filter: sourceFilter,
        )..addAll(items);
        addTearDown(() {
          source.dispose();
          sourceFilter.close();
        });

        // Activate local filter -> both parentA and parentB auto-expand.
        sourceFilter['match']!.add('hit_');
        expect(source.isExpanded('parentA'), isTrue);
        expect(source.isExpanded('parentB'), isTrue);

        // Manually collapse parentA under the active filter.
        source.setExpanded('parentA', expanded: false);
        expect(source.isExpanded('parentA'), isFalse);
        expect(source.isExpanded('parentB'), isTrue);

        final snapshot = source.captureState();
        expect(snapshot.collapse?.decidedInFilter, contains('parentA'));

        // Restore into a fresh tree controller inside configure().
        final targetFilter = makeFilter();
        final target = CollectionController<_TreeItem>(
          keyOf: (r) => r.id,
          parentKeyOf: (r) => r.parent,
          filter: targetFilter,
        )..addAll(items);
        addTearDown(() {
          target.dispose();
          targetFilter.close();
        });

        var notifications = 0;
        target.addChangeListener(() => notifications++);

        if (nested) {
          target.configure(
            () => target.configure(() => target.restoreState(snapshot)),
          );
        } else {
          target.configure(() => target.restoreState(snapshot));
        }

        expect(notifications, 0);
        expect(
          target.isExpanded('parentA'),
          isFalse,
          reason:
              'decidedInFilter must keep parentA collapsed (nested=$nested)',
        );
        expect(target.isExpanded('parentB'), isTrue);
        expect(
          [for (final item in target.visibleItems) item.id],
          ['parentA', 'parentB', 'hit_B'],
        );
      }
    });

    test('Polish: mid-restoreState disposal by a listener does not throw', () {
      // 1. Controller listener disposes synchronously during batch flush.
      final filter1 = FilterManager<_GroupItem>(
        filters: [
          Filter<_GroupItem, String>(id: 'team', test: (r, v) => r.team == v),
        ],
      );
      final controller1 = CollectionController<_GroupItem>(
        keyOf: (r) => r.id,
        filter: filter1,
      )..addAll(const [(id: 'a', team: 'x'), (id: 'b', team: 'y')]);
      addTearDown(() {
        controller1.dispose();
        filter1.close();
      });

      controller1.addChangeListener(controller1.dispose);
      expect(
        () => controller1.restoreState(
          CollectionSnapshot(
            filter: FilterSnapshot.fromValues(const {
              'team': ['x'],
            }),
            selection: SelectionSnapshot.fromKeys(const {'a'}),
            collapse: const CollapseSnapshot.empty(),
          ),
        ),
        returnsNormally,
      );
      expect(controller1.isDisposed, isTrue);

      // 2. Filter listener disposes synchronously mid-batch in restoreState.
      final filter2 = FilterManager<_GroupItem>(
        filters: [
          Filter<_GroupItem, String>(id: 'team', test: (r, v) => r.team == v),
        ],
      );
      final controller2 = CollectionController<_GroupItem>(
        keyOf: (r) => r.id,
        filter: filter2,
      )..addAll(const [(id: 'a', team: 'x')]);
      addTearDown(() {
        controller2.dispose();
        filter2.close();
      });

      filter2.addChangeListener(controller2.dispose);
      expect(
        () => controller2.restoreState(
          CollectionSnapshot(
            filter: FilterSnapshot.fromValues(const {
              'team': ['x'],
            }),
            pagination: PaginationSnapshot.fromOffsets(const {'trailing': 10}),
            selection: SelectionSnapshot.fromKeys(const {'a'}),
          ),
        ),
        returnsNormally,
      );
      expect(controller2.isDisposed, isTrue);
    });

    test('Polish: throwing keyOf on replacing page keeps _edgesStale true so '
        'retry replaces stale rows', () async {
      var throwOnBadKey = false;
      var pageNumber = 0;
      final controller = CollectionController<_TreeItem>(
        keyOf: (r) {
          if (throwOnBadKey && r.id == 'bad') {
            throw StateError('bad key');
          }
          return r.id;
        },
        defaultPageSize: 2,
        dataLoader: (request) async {
          pageNumber++;
          if (pageNumber == 1) {
            return const PageResponse(
              items: [
                (id: 'stale_1', parent: null),
                (id: 'stale_2', parent: null),
              ],
              nextToken: PageToken.offset(2),
            );
          }
          if (pageNumber == 2) {
            return const PageResponse(
              items: [(id: 'bad', parent: null)],
              nextToken: PageToken.offset(2),
            );
          }
          return const PageResponse(
            items: [(id: 'fresh_1', parent: null)],
            nextToken: PageToken.offset(2),
          );
        },
      );
      addTearDown(controller.dispose);

      await controller.load();
      expect(_treeIds(controller), ['stale_1', 'stale_2']);

      // refresh() brings a page whose keyOf throws: stale rows remain and
      // _edgesStale MUST stay true!
      throwOnBadKey = true;
      await expectLater(controller.refresh(), throwsStateError);
      expect(_treeIds(controller), ['stale_1', 'stale_2']);
      expect(controller.pagination.getToken('trailing'), PageToken.empty);

      // Retry load(): MUST replace ['stale_1', 'stale_2'] with ['fresh_1']
      // instead of appending!
      throwOnBadKey = false;
      await controller.load();
      expect(_treeIds(controller), ['fresh_1']);
      expect(controller.pagination.getToken('trailing'), const OffsetToken(2));
    });
  });

  group('CollectionPager & restoreState Round-6 regressions', () {
    test(
      'R6-1a: failed refreshChildren putChildren (cycle, reserved root, '
      'throwing keyOf) keeps folder and descendant stale for retry',
      () async {
        for (final mode in ['cycle', 'reserved_root', 'throwing_keyOf']) {
          var failFolder = false;
          var throwOnBadKey = false;
          var folderGen = 0;
          var stale1Gen = 0;
          final controller = CollectionController<_TreeItem>(
            keyOf: (r) {
              if (throwOnBadKey && r.id == 'bad_key') {
                throw StateError('bad key');
              }
              return r.id;
            },
            parentKeyOf: (r) => r.parent,
            initiallyExpanded: true,
            defaultPageSize: 2,
            dataLoader: (request) async {
              final nodeId = request.extra?['nodeId'] as String?;
              if (nodeId == 'folder') {
                if (failFolder) {
                  return switch (mode) {
                    'cycle' => const PageResponse(
                      items: [(id: 'bad', parent: 'bad')],
                      nextToken: PageToken.offset(1),
                    ),
                    'reserved_root' => const PageResponse(
                      items: [(id: 'root', parent: 'folder')],
                      nextToken: PageToken.offset(1),
                    ),
                    _ => const PageResponse(
                      items: [(id: 'bad_key', parent: 'folder')],
                      nextToken: PageToken.offset(1),
                    ),
                  };
                }
                folderGen++;
                if (folderGen == 1) {
                  return const PageResponse(
                    items: [(id: 'stale_1', parent: 'folder')],
                    nextToken: PageToken.offset(1),
                    childHints: {'stale_1': true},
                  );
                }
                return PageResponse(
                  items: [(id: 'fresh_$folderGen', parent: 'folder')],
                  nextToken: const PageToken.offset(1),
                );
              }
              if (nodeId == 'stale_1') {
                stale1Gen++;
                if (stale1Gen == 1) {
                  return const PageResponse(
                    items: [(id: 'stale_gc1', parent: 'stale_1')],
                    nextToken: PageToken.offset(1),
                  );
                }
                return PageResponse(
                  items: [(id: 'fresh_gc_$stale1Gen', parent: 'stale_1')],
                  nextToken: const PageToken.offset(1),
                );
              }
              return const PageResponse(
                items: [(id: 'folder', parent: null)],
                nextToken: PageToken.offset(1),
                childHints: {'folder': true},
              );
            },
          );
          addTearDown(controller.dispose);

          await controller.load();
          await controller.loadChildren('folder');
          await controller.loadChildren('stale_1');
          expect(_treeIds(controller), ['folder', 'stale_1', 'stale_gc1']);

          // 1. refreshChildren('folder') fails inside putChildren: stale rows
          // must remain AND both 'folder' and 'stale_1' must remain stale.
          failFolder = true;
          throwOnBadKey = mode == 'throwing_keyOf';
          await expectLater(
            controller.refreshChildren('folder'),
            throwsA(anything),
            reason: 'mode=$mode must throw from putChildren',
          );
          failFolder = false;
          throwOnBadKey = false;
          expect(
            _treeIds(controller),
            ['folder', 'stale_1', 'stale_gc1'],
            reason: 'mode=$mode must roll back rows',
          );
          expect(controller.pagination.getToken('folder'), PageToken.empty);
          expect(controller.pagination.getToken('stale_1'), PageToken.empty);

          // 2. Retrying loadChildren('stale_1') BEFORE retrying 'folder' must
          // STILL replace 'stale_gc1' cleanly instead of appending onto it.
          await controller.loadChildren('stale_1');
          expect(
            _treeIds(controller),
            ['folder', 'stale_1', 'fresh_gc_2'],
            reason: 'mode=$mode: stale_1 must replace stale grandchildren',
          );

          // 3. Now retrying loadChildren('folder') must STILL replace 'stale_1'
          // and its descendants with only ['fresh_2']!
          await controller.loadChildren('folder');
          expect(
            _treeIds(controller),
            ['folder', 'fresh_2'],
            reason: 'mode=$mode: folder retry must replace all stale rows',
          );
          expect(
            controller.pagination.getToken('folder'),
            const OffsetToken(1),
          );
        }
      },
    );

    test('R6-1a (direct retry): failed refreshChildren on folder retried '
        'immediately replaces stale children and grandchildren', () async {
      var failFolder = false;
      var folderGen = 0;
      final controller = CollectionController<_TreeItem>(
        keyOf: (r) => r.id,
        parentKeyOf: (r) => r.parent,
        initiallyExpanded: true,
        defaultPageSize: 2,
        dataLoader: (request) async {
          final nodeId = request.extra?['nodeId'] as String?;
          if (nodeId == 'folder') {
            if (failFolder) {
              return const PageResponse(
                items: [(id: 'bad', parent: 'bad')],
                nextToken: PageToken.offset(1),
              );
            }
            folderGen++;
            if (folderGen == 1) {
              return const PageResponse(
                items: [(id: 'stale_1', parent: 'folder')],
                nextToken: PageToken.offset(1),
                childHints: {'stale_1': true},
              );
            }
            return const PageResponse(
              items: [(id: 'fresh_1', parent: 'folder')],
              nextToken: PageToken.offset(1),
            );
          }
          if (nodeId == 'stale_1') {
            return const PageResponse(
              items: [(id: 'stale_gc1', parent: 'stale_1')],
              nextToken: PageToken.offset(1),
            );
          }
          return const PageResponse(
            items: [(id: 'folder', parent: null)],
            nextToken: PageToken.offset(1),
            childHints: {'folder': true},
          );
        },
      );
      addTearDown(controller.dispose);

      await controller.load();
      await controller.loadChildren('folder');
      await controller.loadChildren('stale_1');
      expect(_treeIds(controller), ['folder', 'stale_1', 'stale_gc1']);

      failFolder = true;
      await expectLater(
        controller.refreshChildren('folder'),
        throwsArgumentError,
      );
      expect(_treeIds(controller), ['folder', 'stale_1', 'stale_gc1']);

      failFolder = false;
      await controller.loadChildren('folder');
      expect(_treeIds(controller), ['folder', 'fresh_1']);
    });

    test('R6-1b: grouped whole-section refreshChildren failure inside '
        'putChildren keeps section stale so retry replaces cleanly', () async {
      final group = GroupManager<_GroupItem>(
        options: [
          GroupOption<_GroupItem, String>(
            id: 'team',
            valueBuilder: (r) => r.team,
          ),
        ],
      );
      var failTeamA = false;
      var throwOnBadKey = false;
      var teamAGen = 0;
      final controller = CollectionController<_GroupItem>(
        keyOf: (r) {
          if (throwOnBadKey && r.id == 'bad_a') {
            throw StateError('bad group key');
          }
          return r.id;
        },
        group: group,
        defaultPageSize: 2,
        dataLoader: (request) async {
          final section = request.extra?['nodeId'] as String?;
          if (section == 'team:a') {
            if (failTeamA) {
              return const PageResponse(
                items: [(id: 'bad_a', team: 'a')],
                nextToken: PageToken.offset(1),
              );
            }
            teamAGen++;
            if (teamAGen == 1) {
              return const PageResponse(
                items: [
                  (id: 'a_stale_1', team: 'a'),
                  (id: 'a_stale_2', team: 'a'),
                ],
                nextToken: PageToken.offset(2),
              );
            }
            return const PageResponse(
              items: [(id: 'a_fresh_1', team: 'a')],
              nextToken: PageToken.offset(1),
            );
          }
          if (section == 'team:b') {
            return const PageResponse(
              items: [(id: 'b_keep', team: 'b')],
              nextToken: PageToken.offset(1),
            );
          }
          return const PageResponse(
            items: [],
            nextToken: PageToken.offset(1),
            childHints: {'team:a': true, 'team:b': true},
          );
        },
      );
      addTearDown(() {
        controller.dispose();
        group.close();
      });

      // Both team:a and team:b start empty -> whole sections.
      await controller.load();
      await controller.loadChildren('team:a');
      await controller.loadChildren('team:b');
      expect(_groupIds(controller), ['a_stale_1', 'a_stale_2', 'b_keep']);

      // refreshChildren('team:a') fails inside putChildren.
      failTeamA = true;
      throwOnBadKey = true;
      await expectLater(
        controller.refreshChildren('team:a'),
        throwsStateError,
      );
      expect(_groupIds(controller), ['a_stale_1', 'a_stale_2', 'b_keep']);
      expect(controller.pagination.getToken('team:a'), PageToken.empty);

      // Retry loadChildren('team:a') MUST replace stale team:a items without
      // touching team:b.
      failTeamA = false;
      throwOnBadKey = false;
      await controller.loadChildren('team:a');
      expect(_groupIds(controller), ['a_fresh_1', 'b_keep']);
      expect(controller.pagination.getToken('team:a'), const OffsetToken(1));
    });

    test('R6-1c: synchronous change listener calling refreshChildren during '
        'replaceAll or putChildren preserves its fresh stale flag', () async {
      // 1. Re-entrant refreshChildren during top-level replaceAll.
      {
        var topGen = 0;
        var failFolderRefresh = false;
        var triggered = false;
        Future<Object?>? reentrantError;
        final controller = CollectionController<_TreeItem>(
          keyOf: (r) => r.id,
          parentKeyOf: (r) => r.parent,
          initiallyExpanded: true,
          defaultPageSize: 2,
          dataLoader: (request) async {
            final nodeId = request.extra?['nodeId'] as String?;
            if (nodeId == 'folder') {
              if (failFolderRefresh) {
                throw StateError('folder refresh failed');
              }
              return const PageResponse(
                items: [(id: 'inner_fresh', parent: 'folder')],
                nextToken: PageToken.offset(1),
              );
            }
            topGen++;
            if (topGen == 1) {
              return const PageResponse(
                items: [
                  (id: 'folder', parent: null),
                  (id: 'initial_child', parent: 'folder'),
                ],
                nextToken: PageToken.offset(2),
                childHints: {'folder': true},
              );
            }
            return const PageResponse(
              items: [
                (id: 'folder', parent: null),
                (id: 'outer_child', parent: 'folder'),
              ],
              nextToken: PageToken.offset(2),
              childHints: {'folder': true},
            );
          },
        );
        addTearDown(controller.dispose);

        await controller.load();
        expect(_treeIds(controller), ['folder', 'initial_child']);

        // During the top-level refresh's replaceAll, fire a re-entrant
        // refreshChildren('folder') that fails.
        failFolderRefresh = true;
        controller.addChangeListener(() {
          if (!triggered && controller.containsKey('outer_child')) {
            triggered = true;
            reentrantError = controller
                .refreshChildren('folder')
                .then<Object?>((_) => null, onError: (Object error) => error);
          }
        });

        await controller.refresh();
        expect(triggered, isTrue);
        expect(await reentrantError, isA<StateError>());
        expect(_treeIds(controller), ['folder', 'outer_child']);

        // Because outer replaceAll must NOT clear the fresh stale flag from the
        // re-entrant refreshChildren('folder'), retrying loadChildren('folder')
        // replaces 'outer_child' with 'inner_fresh'!
        failFolderRefresh = false;
        await controller.loadChildren('folder');
        expect(_treeIds(controller), ['folder', 'inner_fresh']);
      }

      // 2. Re-entrant refreshChildren(same nodeId) during putChildren.
      {
        var folderCall = 0;
        var triggered = false;
        Future<Object?>? reentrantError;
        final controller = CollectionController<_TreeItem>(
          keyOf: (r) => r.id,
          parentKeyOf: (r) => r.parent,
          initiallyExpanded: true,
          defaultPageSize: 2,
          dataLoader: (request) async {
            final nodeId = request.extra?['nodeId'] as String?;
            if (nodeId == 'folder') {
              folderCall++;
              if (folderCall == 1) {
                return const PageResponse(
                  items: [(id: 'stale_0', parent: 'folder')],
                  nextToken: PageToken.offset(1),
                );
              }
              if (folderCall == 2) {
                return const PageResponse(
                  items: [(id: 'outer_child', parent: 'folder')],
                  nextToken: PageToken.offset(1),
                );
              }
              if (folderCall == 3) {
                throw StateError('reentrant folder refresh failed');
              }
              return const PageResponse(
                items: [(id: 'inner_fresh', parent: 'folder')],
                nextToken: PageToken.offset(1),
              );
            }
            return const PageResponse(
              items: [(id: 'folder', parent: null)],
              nextToken: PageToken.offset(1),
              childHints: {'folder': true},
            );
          },
        );
        addTearDown(controller.dispose);

        await controller.load();
        await controller.loadChildren('folder');
        expect(_treeIds(controller), ['folder', 'stale_0']);

        controller.addChangeListener(() {
          if (!triggered && controller.containsKey('outer_child')) {
            triggered = true;
            reentrantError = controller
                .refreshChildren('folder')
                .then<Object?>((_) => null, onError: (Object error) => error);
          }
        });

        await controller.refreshChildren('folder');
        expect(triggered, isTrue);
        expect(await reentrantError, isA<StateError>());
        expect(_treeIds(controller), ['folder', 'outer_child']);

        await controller.loadChildren('folder');
        expect(_treeIds(controller), ['folder', 'inner_fresh']);
      }

      // 3. Re-entrant refreshChildren(child in belowIds) during putChildren.
      {
        var folderCall = 0;
        var childCall = 0;
        var triggered = false;
        Future<Object?>? reentrantError;
        final controller = CollectionController<_TreeItem>(
          keyOf: (r) => r.id,
          parentKeyOf: (r) => r.parent,
          initiallyExpanded: true,
          defaultPageSize: 2,
          dataLoader: (request) async {
            final nodeId = request.extra?['nodeId'] as String?;
            if (nodeId == 'folder') {
              folderCall++;
              if (folderCall == 1) {
                return const PageResponse(
                  items: [(id: 'child', parent: 'folder')],
                  nextToken: PageToken.offset(1),
                  childHints: {'child': true},
                );
              }
              return const PageResponse(
                items: [
                  (id: 'child', parent: 'folder'),
                  (id: 'outer_gc', parent: 'child'),
                ],
                nextToken: PageToken.offset(2),
                childHints: {'child': true},
              );
            }
            if (nodeId == 'child') {
              childCall++;
              if (childCall == 1) {
                return const PageResponse(
                  items: [(id: 'old_gc', parent: 'child')],
                  nextToken: PageToken.offset(1),
                );
              }
              if (childCall == 2) {
                throw StateError('reentrant child refresh failed');
              }
              return const PageResponse(
                items: [(id: 'fresh_gc', parent: 'child')],
                nextToken: PageToken.offset(1),
              );
            }
            return const PageResponse(
              items: [(id: 'folder', parent: null)],
              nextToken: PageToken.offset(1),
              childHints: {'folder': true},
            );
          },
        );
        addTearDown(controller.dispose);

        await controller.load();
        await controller.loadChildren('folder');
        await controller.loadChildren('child');
        expect(_treeIds(controller), ['folder', 'child', 'old_gc']);

        controller.addChangeListener(() {
          if (!triggered && controller.containsKey('outer_gc')) {
            triggered = true;
            reentrantError = controller
                .refreshChildren('child')
                .then<Object?>((_) => null, onError: (Object error) => error);
          }
        });

        await controller.refreshChildren('folder');
        expect(triggered, isTrue);
        expect(await reentrantError, isA<StateError>());
        expect(_treeIds(controller), ['folder', 'child', 'outer_gc']);

        // Outer _replacing(belowIds) must NOT have cleared 'child''s fresh
        // stale mark, so retry replaces 'outer_gc' with 'fresh_gc'.
        await controller.loadChildren('child');
        expect(_treeIds(controller), ['folder', 'child', 'fresh_gc']);
      }
    });

    test('Polish 1: non-inverted SelectionSnapshot restored in batch() + '
        'filter revert + selectAllExcept preserves new inverted '
        'selection', () async {
      for (final mode in ['batch', 'configure']) {
        final status = Filter<_GroupItem, String>(
          id: 'status',
          test: (r, v) => r.team == v,
          source: TransformSource.remote,
        );
        final filter = FilterManager<_GroupItem>(filters: [status]);
        var refreshCallbacks = 0;
        final controller = CollectionController<_GroupItem>(
          keyOf: (r) => r.id,
          filter: filter,
          dataLoader: (request) async => const PageResponse(
            items: [(id: 'r1', team: 'open'), (id: 'r2', team: 'open')],
            nextToken: PageToken.end,
          ),
        );
        addTearDown(() {
          controller.dispose();
          filter.close();
        });

        controller.addAll(const [
          (id: 'r1', team: 'open'),
          (id: 'r2', team: 'open'),
        ]);
        status.add('open');
        await Future<void>.delayed(Duration.zero);

        controller.addRemoteRefreshListener((_) => refreshCallbacks++);

        void runInMode(void Function() fn) {
          if (mode == 'batch') {
            controller.batch(fn);
          } else {
            controller.configure(fn);
          }
        }

        // Restore a NON-inverted selection under an intermediate remote filter,
        // then revert back to 'open' and create a new inverted selection.
        runInMode(() {
          controller.restoreState(
            CollectionSnapshot(
              filter: FilterSnapshot.fromValues(const {
                'status': ['closed'],
              }),
              selection: SelectionSnapshot.fromKeys(const {'r1'}),
            ),
          );
          status.replaceAll(const ['open']);
          controller.selection.selectAllExcept(except: const {'r2'});
        });

        expect(
          controller.selection.isInverted(),
          isTrue,
          reason: '$mode must preserve newly created inverted selection',
        );
        expect(controller.selection.excludedKeys(), const {'r2'});
        expect(refreshCallbacks, 0);
      }
    });

    test('Polish 2: throwing parentKeyOf mid-child-page rolls back '
        'loadedParents for earlier items in the same page', () async {
      var throwOnC2 = false;
      final controller = CollectionController<_TreeItem>(
        keyOf: (r) => r.id,
        parentKeyOf: (r) {
          if (throwOnC2 && r.id == 'c2') {
            throw StateError('parentKeyOf failed on c2');
          }
          return r.parent;
        },
        initiallyExpanded: true,
        defaultPageSize: 4,
        dataLoader: (request) async {
          final nodeId = request.extra?['nodeId'] as String?;
          if (nodeId == 'folderA') {
            return const PageResponse(
              items: [(id: 'existing', parent: null)],
              nextToken: PageToken.offset(1),
            );
          }
          if (nodeId == 'folderB') {
            return const PageResponse(
              items: [
                (id: 'c1', parent: null),
                (id: 'existing', parent: null),
                (id: 'c2', parent: null),
              ],
              nextToken: PageToken.offset(3),
            );
          }
          return const PageResponse(
            items: [
              (id: 'folderA', parent: null),
              (id: 'folderB', parent: null),
            ],
            nextToken: PageToken.offset(2),
            childHints: {'folderA': true, 'folderB': true},
          );
        },
      );
      addTearDown(controller.dispose);

      await controller.load();
      // Record 'existing' under 'folderA' via loadedParents.
      await controller.loadChildren('folderA');
      expect(
        controller.parentKeyOf(const (id: 'existing', parent: null)),
        'folderA',
      );
      expect(controller.parentKeyOf(const (id: 'c1', parent: null)), isNull);

      // Loading children of 'folderB' visits 'c1' and 'existing' (mutating
      // loadedParents) before throwing on 'c2'.
      throwOnC2 = true;
      await expectLater(controller.loadChildren('folderB'), throwsStateError);
      throwOnC2 = false;

      // Both 'c1' (previously absent) and 'existing' (previously 'folderA')
      // must be cleanly rolled back!
      expect(controller.parentKeyOf(const (id: 'c1', parent: null)), isNull);
      expect(
        controller.parentKeyOf(const (id: 'existing', parent: null)),
        'folderA',
      );

      // Adding 'c1' directly must keep it as a root item, NOT parented under
      // 'folderB'.
      controller.add(const (id: 'c1', parent: null));
      expect(controller.root.map((item) => item.id), contains('c1'));
      expect(
        controller.root.findNode('folderB')?.flattenedKeys ?? const <String>[],
        isNot(contains('c1')),
      );
    });
  });

  group('Round 7 regressions', () {
    test('R7-1a: synchronous PaginationState and CollectionController '
        'listeners calling clear/refresh/refreshChildren/remove during '
        'PageResponse with childHints cannot corrupt state', () async {
      // 1. PaginationState listener calling clear() during top-level load()
      //    with childHints leaves collection and hints empty (no resurrected
      //    items).
      {
        var cleared = false;
        final controller = CollectionController<_TreeItem>(
          keyOf: (r) => r.id,
          parentKeyOf: (r) => r.parent,
          initiallyExpanded: true,
          defaultPageSize: 2,
          dataLoader: (_) async => const PageResponse(
            items: [(id: 'folder', parent: null)],
            nextToken: PageToken.offset(1),
            childHints: {'folder': true},
          ),
        );
        addTearDown(controller.dispose);

        controller.pagination.addChangeListener(() {
          if (!cleared && controller.pagination.hasHint('folder')) {
            cleared = true;
            controller.clear();
          }
        });

        await controller.load();
        expect(cleared, isTrue);
        expect(controller.items, isEmpty);
        expect(controller.length, 0);
        expect(controller.pagination.hintedIds, isEmpty);
      }

      // 2. PaginationState listener calling clear() during loadChildren() with
      //    childHints leaves collection and hints empty.
      {
        var cleared = false;
        final controller = CollectionController<_TreeItem>(
          keyOf: (r) => r.id,
          parentKeyOf: (r) => r.parent,
          initiallyExpanded: true,
          defaultPageSize: 2,
          dataLoader: (request) async {
            if (request.extra?['nodeId'] == 'folder') {
              return const PageResponse(
                items: [(id: 'child', parent: 'folder')],
                nextToken: PageToken.offset(1),
                childHints: {'child': true},
              );
            }
            return const PageResponse(
              items: [(id: 'folder', parent: null)],
              nextToken: PageToken.offset(1),
              childHints: {'folder': true},
            );
          },
        );
        addTearDown(controller.dispose);

        await controller.load();
        controller.pagination.addChangeListener(() {
          if (!cleared && controller.pagination.hasHint('child')) {
            cleared = true;
            controller.clear();
          }
        });

        await controller.loadChildren('folder');
        expect(cleared, isTrue);
        expect(controller.items, isEmpty);
        expect(controller.pagination.hintedIds, isEmpty);
      }

      // 3. PaginationState listener calling failing refresh() on a page with
      //    childHints preserves fresh _edgesStale so the next load() replaces.
      {
        var topCalls = 0;
        var triggered = false;
        Future<Object?>? reentrantError;
        final controller = CollectionController<_TreeItem>(
          keyOf: (r) => r.id,
          parentKeyOf: (r) => r.parent,
          initiallyExpanded: true,
          defaultPageSize: 2,
          dataLoader: (_) async {
            topCalls++;
            if (topCalls == 1) {
              return const PageResponse(
                items: [(id: 'old_folder', parent: null)],
                nextToken: PageToken.offset(1),
                childHints: {'old_folder': true},
              );
            }
            if (topCalls == 2) {
              throw StateError('reentrant refresh failed');
            }
            return const PageResponse(
              items: [(id: 'fresh_folder', parent: null)],
              nextToken: PageToken.offset(1),
            );
          },
        );
        addTearDown(controller.dispose);

        controller.pagination.addChangeListener(() {
          if (!triggered && controller.pagination.hasHint('old_folder')) {
            triggered = true;
            reentrantError = controller.refresh().then<Object?>(
              (_) => null,
              onError: (Object error) => error,
            );
          }
        });

        await controller.load();
        expect(triggered, isTrue);
        expect(await reentrantError, isA<StateError>());
        expect(_treeIds(controller), ['old_folder']);

        await controller.load();
        expect(_treeIds(controller), ['fresh_folder']);
      }

      // 4. PaginationState listener calling failing refreshChildren('folder')
      //    during refreshChildren('folder') with childHints preserves the fresh
      //    stale flag so retry replaces instead of appending.
      {
        var folderCalls = 0;
        var triggered = false;
        Future<Object?>? reentrantError;
        final controller = CollectionController<_TreeItem>(
          keyOf: (r) => r.id,
          parentKeyOf: (r) => r.parent,
          initiallyExpanded: true,
          defaultPageSize: 2,
          dataLoader: (request) async {
            if (request.extra?['nodeId'] == 'folder') {
              folderCalls++;
              if (folderCalls == 1) {
                return const PageResponse(
                  items: [(id: 'c0', parent: 'folder')],
                  nextToken: PageToken.offset(1),
                );
              }
              if (folderCalls == 2) {
                return const PageResponse(
                  items: [(id: 'outer_c', parent: 'folder')],
                  nextToken: PageToken.offset(1),
                  childHints: {'outer_c': true},
                );
              }
              if (folderCalls == 3) {
                throw StateError('reentrant folder refresh failed');
              }
              return const PageResponse(
                items: [(id: 'fresh_c', parent: 'folder')],
                nextToken: PageToken.offset(1),
              );
            }
            return const PageResponse(
              items: [(id: 'folder', parent: null)],
              nextToken: PageToken.offset(1),
              childHints: {'folder': true},
            );
          },
        );
        addTearDown(controller.dispose);

        await controller.load();
        await controller.loadChildren('folder');
        expect(_treeIds(controller), ['folder', 'c0']);

        controller.pagination.addChangeListener(() {
          if (!triggered && controller.pagination.hasHint('outer_c')) {
            triggered = true;
            reentrantError = controller
                .refreshChildren('folder')
                .then<Object?>((_) => null, onError: (Object error) => error);
          }
        });

        await controller.refreshChildren('folder');
        expect(triggered, isTrue);
        expect(await reentrantError, isA<StateError>());
        expect(_treeIds(controller), ['folder', 'outer_c']);

        await controller.loadChildren('folder');
        expect(_treeIds(controller), ['folder', 'fresh_c']);
      }

      // 5. PaginationState listener removing 'folder' (and its descendants)
      //    when childHints arrives does NOT observe hints before putChildren
      //    and never leaves orphaned children inserted afterwards.
      {
        var removed = false;
        var childAlreadyPresentWhenHintNotified = false;
        final controller = CollectionController<_TreeItem>(
          keyOf: (r) => r.id,
          parentKeyOf: (r) => r.parent,
          initiallyExpanded: true,
          defaultPageSize: 2,
          dataLoader: (request) async {
            if (request.extra?['nodeId'] == 'folder') {
              return const PageResponse(
                items: [(id: 'child', parent: 'folder')],
                nextToken: PageToken.offset(1),
                childHints: {'child': true},
              );
            }
            return const PageResponse(
              items: [(id: 'folder', parent: null)],
              nextToken: PageToken.offset(1),
              childHints: {'folder': true},
            );
          },
        );
        addTearDown(controller.dispose);

        await controller.load();
        controller.pagination.addChangeListener(() {
          if (!removed && controller.pagination.hasHint('child')) {
            removed = true;
            childAlreadyPresentWhenHintNotified = controller.containsKey(
              'child',
            );
            controller.removeAll([
              'folder',
              ...controller.descendantKeysOf('folder'),
            ]);
          }
        });

        await controller.loadChildren('folder');
        expect(removed, isTrue);
        expect(childAlreadyPresentWhenHintNotified, isTrue);
        expect(controller.items, isEmpty);
      }

      // 6. CollectionController listener calling clear() during top-level
      //    load() with childHints leaves collection and hints cleanly empty.
      {
        var cleared = false;
        final controller = CollectionController<_TreeItem>(
          keyOf: (r) => r.id,
          parentKeyOf: (r) => r.parent,
          initiallyExpanded: true,
          defaultPageSize: 2,
          dataLoader: (_) async => const PageResponse(
            items: [(id: 'folder', parent: null)],
            nextToken: PageToken.offset(1),
            childHints: {'folder': true},
          ),
        );
        addTearDown(controller.dispose);

        controller.addChangeListener(() {
          if (!cleared && controller.containsKey('folder')) {
            cleared = true;
            controller.clear();
          }
        });

        await controller.load();
        expect(cleared, isTrue);
        expect(controller.items, isEmpty);
        expect(controller.pagination.hintedIds, isEmpty);
      }

      // 7. Unregistering the active edge mid-flight still delivers hint
      //    notification and rebuilds tree branches when response has
      //    childHints and empty items.
      {
        final gate = Completer<PageResponse<_TreeItem>>();
        final controller = CollectionController<_TreeItem>(
          keyOf: (r) => r.id,
          parentKeyOf: (r) => r.parent,
          initiallyExpanded: true,
          defaultPageSize: 2,
          dataLoader: (_) => gate.future,
        )..add(const (id: 'folder', parent: null));
        addTearDown(controller.dispose);

        var paginationNotifs = 0;
        controller.pagination.addChangeListener(() => paginationNotifs++);

        final pending = controller.load();
        controller.pagination.unregister(PaginationEdge.trailing.id);
        final notifsBeforeComplete = paginationNotifs;

        gate.complete(
          const PageResponse(
            items: [],
            nextToken: PageToken.end,
            childHints: {'folder': true},
          ),
        );
        await pending;

        expect(paginationNotifs, greaterThan(notifsBeforeComplete));
        expect(controller.mayHaveChildren('folder'), isTrue);
        expect(controller.root.findNode('folder'), isNotNull);
      }
    });

    test('R7-1b: failing putChildren and replaceAll roll back childHints '
        'cleanly with zero spurious hint notifications', () async {
      for (final failureKind in ['cycle', 'reservedRoot', 'throwingKeyOf']) {
        for (final op in ['putChildren', 'replaceAll']) {
          var throwKey = false;
          var topCalls = 0;
          final controller = CollectionController<_TreeItem>(
            keyOf: (r) {
              if (throwKey && r.id == 'bad_key') {
                throw StateError('keyOf boom');
              }
              return r.id;
            },
            parentKeyOf: (r) => r.parent,
            initiallyExpanded: true,
            defaultPageSize: 4,
            dataLoader: (request) async {
              final nodeId = request.extra?['nodeId'] as String?;
              if (op == 'putChildren' && nodeId == 'folderA') {
                return PageResponse(
                  items: switch (failureKind) {
                    'cycle' => const [
                      (id: 'cyc1', parent: 'cyc2'),
                      (id: 'cyc2', parent: 'cyc1'),
                    ],
                    'reservedRoot' => const [(id: 'root', parent: 'folderA')],
                    _ => const [(id: 'bad_key', parent: 'folderA')],
                  },
                  nextToken: const PageToken.offset(2),
                  childHints: const {'folderA': false, 'ghost': true},
                );
              }
              topCalls++;
              if (op == 'replaceAll' && topCalls > 1) {
                return PageResponse(
                  items: switch (failureKind) {
                    'cycle' => const [
                      (id: 'cyc1', parent: 'cyc2'),
                      (id: 'cyc2', parent: 'cyc1'),
                    ],
                    'reservedRoot' => const [(id: 'root', parent: null)],
                    _ => const [(id: 'bad_key', parent: null)],
                  },
                  nextToken: const PageToken.offset(2),
                  childHints: const {'folderA': false, 'ghost': true},
                );
              }
              return const PageResponse(
                items: [(id: 'folderA', parent: null)],
                nextToken: PageToken.offset(1),
                childHints: {'folderA': true},
              );
            },
          );
          addTearDown(controller.dispose);

          await controller.load();
          expect(controller.mayHaveChildren('folderA'), isTrue);
          expect(controller.pagination.getHint('folderA'), isTrue);
          expect(controller.pagination.hintedIds, isNot(contains('ghost')));

          var sawLeakedGhostHint = false;
          var sawClearedFolderAHint = false;
          controller.pagination.addChangeListener(() {
            if (controller.pagination.hasHint('ghost')) {
              sawLeakedGhostHint = true;
            }
            if (controller.pagination.getHint('folderA') == false) {
              sawClearedFolderAHint = true;
            }
          });

          throwKey = failureKind == 'throwingKeyOf';
          final future = op == 'putChildren'
              ? controller.loadChildren('folderA')
              : controller.refresh();
          await expectLater(
            future,
            failureKind == 'throwingKeyOf'
                ? throwsStateError
                : throwsArgumentError,
            reason: '$op / $failureKind must throw',
          );
          throwKey = false;

          expect(
            sawLeakedGhostHint,
            isFalse,
            reason: '$op / $failureKind must not notify leaked ghost hint',
          );
          expect(
            sawClearedFolderAHint,
            isFalse,
            reason: '$op / $failureKind must not notify cleared folderA hint',
          );
          expect(
            controller.mayHaveChildren('folderA'),
            isTrue,
            reason: '$op / $failureKind must restore folderA hint',
          );
          expect(
            controller.pagination.getHint('folderA'),
            isTrue,
            reason: '$op / $failureKind must keep folderA hint true',
          );
          expect(
            controller.pagination.hintedIds,
            isNot(contains('ghost')),
            reason: '$op / $failureKind must remove ghost from hintedIds',
          );
          expect(
            controller.pagination.hasHint('ghost'),
            isFalse,
            reason: '$op / $failureKind must not keep ghost hint',
          );
          expect(_treeIds(controller), ['folderA']);
        }
      }
    });

    test('R7-2: refreshChildren works on empty/exhausted tree folders, '
        'folders whose children are hidden by a local filter, filtered-out '
        'descendant handover, and filtered root refresh', () async {
      // 1. Empty/exhausted tree folder (PageToken.end clears hint and TreeBuild
      //    omits a branch Node for 'inbox').
      {
        var inboxCalls = 0;
        final controller = CollectionController<_TreeItem>(
          keyOf: (r) => r.id,
          parentKeyOf: (r) => r.parent,
          initiallyExpanded: true,
          defaultPageSize: 4,
          dataLoader: (request) async {
            if (request.extra?['nodeId'] == 'inbox') {
              inboxCalls++;
              if (inboxCalls == 1) {
                return const PageResponse(items: [], nextToken: PageToken.end);
              }
              return const PageResponse(
                items: [(id: 'msg_1', parent: 'inbox')],
                nextToken: PageToken.end,
              );
            }
            return const PageResponse(
              items: [(id: 'inbox', parent: null)],
              nextToken: PageToken.end,
              childHints: {'inbox': true},
            );
          },
        );
        addTearDown(controller.dispose);

        await controller.load();
        await controller.loadChildren('inbox');
        expect(controller.root.findNode('inbox'), isNull);
        expect(controller.pagination.isExhausted('inbox'), isTrue);

        await controller.refreshChildren('inbox');
        expect(inboxCalls, 2);
        expect(_treeIds(controller), ['inbox', 'msg_1']);
      }

      // 2. Visible folder whose loaded children are ALL hidden by a local
      //    filter (root.findNode('inbox') == null).
      {
        var inboxCalls = 0;
        final tagFilter = Filter<_TreeItem, String>(
          id: 'tag',
          test: (item, value) => item.id.startsWith(value),
        );
        final filterManager = FilterManager<_TreeItem>(filters: [tagFilter]);
        final controller = CollectionController<_TreeItem>(
          keyOf: (r) => r.id,
          parentKeyOf: (r) => r.parent,
          filter: filterManager,
          initiallyExpanded: true,
          defaultPageSize: 4,
          dataLoader: (request) async {
            if (request.extra?['nodeId'] == 'inbox') {
              inboxCalls++;
              if (inboxCalls == 1) {
                return const PageResponse(
                  items: [(id: 'hidden_old', parent: 'inbox')],
                  nextToken: PageToken.end,
                );
              }
              return const PageResponse(
                items: [(id: 'inbox_new', parent: 'inbox')],
                nextToken: PageToken.end,
              );
            }
            return const PageResponse(
              items: [(id: 'inbox', parent: null)],
              nextToken: PageToken.end,
              childHints: {'inbox': true},
            );
          },
        );
        addTearDown(() {
          controller.dispose();
          filterManager.close();
        });

        await controller.load();
        await controller.loadChildren('inbox');
        expect(_treeIds(controller), ['inbox', 'hidden_old']);

        // Filter keeps 'inbox' visible, hides 'hidden_old', so TreeBuild omits
        // the branch node for 'inbox'.
        tagFilter.add('inbox');
        expect(controller.items.map((r) => r.id).toList(), ['inbox']);
        expect(controller.root.findNode('inbox'), isNull);

        await controller.refreshChildren('inbox');
        expect(inboxCalls, 2);
        expect(controller.items.map((r) => r.id).toList(), [
          'inbox',
          'inbox_new',
        ]);

        // Clearing filter proves 'hidden_old' was dropped and replaced.
        tagFilter.clear();
        expect(_treeIds(controller), ['inbox', 'inbox_new']);
        expect(controller.containsKey('hidden_old'), isFalse);
      }

      // 3. Filtered-out descendant with in-flight loadChildren is handed over
      //    when ancestor calls refreshChildren, and its late response is
      //    dropped.
      {
        final hiddenSubGate = Completer<PageResponse<_TreeItem>>();
        final inboxRefreshGate = Completer<PageResponse<_TreeItem>>();
        var inboxCalls = 0;
        final nameFilter = Filter<_TreeItem, String>(
          id: 'name',
          test: (item, value) => item.id.contains(value),
        );
        final filterManager = FilterManager<_TreeItem>(filters: [nameFilter]);
        final controller = CollectionController<_TreeItem>(
          keyOf: (r) => r.id,
          parentKeyOf: (r) => r.parent,
          filter: filterManager,
          initiallyExpanded: true,
          defaultPageSize: 4,
          dataLoader: (request) {
            final nodeId = request.extra?['nodeId'] as String?;
            if (nodeId == 'sub_hidden') return hiddenSubGate.future;
            if (nodeId == 'inbox') {
              inboxCalls++;
              if (inboxCalls == 1) {
                return Future.value(
                  const PageResponse(
                    items: [
                      (id: 'sub_visible', parent: 'inbox'),
                      (id: 'sub_hidden', parent: 'inbox'),
                    ],
                    nextToken: PageToken.end,
                    childHints: {'sub_hidden': true},
                  ),
                );
              }
              return inboxRefreshGate.future;
            }
            return Future.value(
              const PageResponse(
                items: [(id: 'inbox', parent: null)],
                nextToken: PageToken.end,
                childHints: {'inbox': true},
              ),
            );
          },
        );
        addTearDown(() {
          controller.dispose();
          filterManager.close();
        });

        await controller.load();
        await controller.loadChildren('inbox');
        nameFilter.add('visible');
        expect(controller.items.map((r) => r.id).toList(), [
          'inbox',
          'sub_visible',
        ]);
        expect(controller.root.findNode('sub_hidden'), isNull);

        // Start loadChildren on the filtered-out descendant.
        var hiddenSettled = false;
        final hiddenLoad = controller.loadChildren('sub_hidden').then((_) {
          hiddenSettled = true;
        });
        expect(controller.pagination.isLoading('sub_hidden'), isTrue);

        // Refresh ancestor 'inbox': must hand over 'sub_hidden' so it settles
        // with the refresh and its stale late page is dropped.
        final refreshFuture = controller.refreshChildren('inbox');
        expect(hiddenSettled, isFalse);

        inboxRefreshGate.complete(
          const PageResponse(
            items: [(id: 'sub_visible_fresh', parent: 'inbox')],
            nextToken: PageToken.end,
          ),
        );
        await refreshFuture;
        await hiddenLoad;
        expect(hiddenSettled, isTrue);

        // Late completion from the retired 'sub_hidden' load must be ignored.
        hiddenSubGate.complete(
          const PageResponse(
            items: [(id: 'stale_grandchild', parent: 'sub_hidden')],
            nextToken: PageToken.end,
          ),
        );
        await Future<void>.delayed(Duration.zero);

        nameFilter.clear();
        expect(_treeIds(controller), ['inbox', 'sub_visible_fresh']);
        expect(controller.containsKey('stale_grandchild'), isFalse);
      }

      // 4. refreshChildren('root') under a local filter drops hidden items too.
      {
        var rootCalls = 0;
        final keepFilter = Filter<_TreeItem, String>(
          id: 'keep',
          test: (item, value) => item.id.startsWith(value),
        );
        final filterManager = FilterManager<_TreeItem>(filters: [keepFilter]);
        final controller = CollectionController<_TreeItem>(
          keyOf: (r) => r.id,
          parentKeyOf: (r) => r.parent,
          filter: filterManager,
          initiallyExpanded: true,
          defaultPageSize: 4,
          dataLoader: (_) async {
            rootCalls++;
            if (rootCalls == 1) {
              return const PageResponse(
                items: [
                  (id: 'keep_old', parent: null),
                  (id: 'hidden_old', parent: null),
                ],
                nextToken: PageToken.end,
              );
            }
            return const PageResponse(
              items: [(id: 'keep_new', parent: null)],
              nextToken: PageToken.end,
            );
          },
        );
        addTearDown(() {
          controller.dispose();
          filterManager.close();
        });

        await controller.load();
        keepFilter.add('keep');
        expect(controller.items.map((r) => r.id).toList(), ['keep_old']);

        await controller.refreshChildren('root');
        expect(controller.items.map((r) => r.id).toList(), ['keep_new']);

        keepFilter.clear();
        expect(_treeIds(controller), ['keep_new']);
        expect(controller.containsKey('hidden_old'), isFalse);
      }

      // 5. Grouped mode (!isTree) keeps root.findNode(nodeId) semantics intact.
      {
        var loaderCalls = 0;
        final group = GroupManager<_GroupItem>(
          options: [
            GroupOption<_GroupItem, String>(
              id: 'team',
              valueBuilder: (r) => r.team,
            ),
          ],
        );
        final controller = CollectionController<_GroupItem>(
          keyOf: (r) => r.id,
          group: group,
          dataLoader: (request) async {
            loaderCalls++;
            return PageResponse(
              items: [(id: 'fresh_$loaderCalls', team: 'a')],
              nextToken: PageToken.end,
            );
          },
        )..add(const (id: 'a1', team: 'a'));
        addTearDown(() {
          controller.dispose();
          group.close();
        });

        await controller.refreshChildren('team:missing');
        expect(loaderCalls, 0);

        await controller.refreshChildren('team:a');
        expect(loaderCalls, 1);
        expect(controller.items.map((r) => r.id).toList(), ['fresh_1']);
      }
    });

    test('Tiny polish: _applyChildPage skips overlay-omitted additions in '
        'loadedParents and guards rollback against mid-_commitItems '
        'disposal', () async {
      // 1. Overlay-omitted item must not leak into loadedParents.
      {
        final overlay = _OmitTreeOverlay({'omitted'});
        final controller = CollectionController<_TreeItem>(
          keyOf: (r) => r.id,
          parentKeyOf: (r) => r.parent,
          overlay: overlay,
          initiallyExpanded: true,
          defaultPageSize: 4,
          dataLoader: (request) async {
            if (request.extra?['nodeId'] == 'folderA') {
              return const PageResponse(
                items: [
                  (id: 'omitted', parent: null),
                  (id: 'kept', parent: null),
                ],
                nextToken: PageToken.end,
              );
            }
            return const PageResponse(
              items: [(id: 'folderA', parent: null)],
              nextToken: PageToken.end,
              childHints: {'folderA': true},
            );
          },
        );
        addTearDown(controller.dispose);

        await controller.load();
        await controller.loadChildren('folderA');

        expect(controller.containsKey('omitted'), isFalse);
        expect(controller.containsKey('kept'), isTrue);
        expect(
          controller.parentKeyOf(const (id: 'kept', parent: null)),
          'folderA',
        );
        expect(
          controller.parentKeyOf(const (id: 'omitted', parent: null)),
          isNull,
        );

        // Once the overlay stops omitting 'omitted', adding it directly must
        // keep it at root rather than parenting it under 'folderA'.
        overlay.omitted.clear();
        controller.add(const (id: 'omitted', parent: null));
        expect(controller.root.map((item) => item.id), contains('omitted'));
        expect(
          controller.root.findNode('folderA')?.flattenedKeys ??
              const <String>[],
          isNot(contains('omitted')),
        );
      }

      // 2. Disposing inside _commitItems must not re-insert priorParents into
      //    loadedParents on rollback.
      {
        late CollectionController<_TreeItem> controller;
        var disposeInFilter = false;
        final triggerFilter = Filter<_TreeItem, String>(
          id: 'trigger',
          test: (item, value) {
            if (disposeInFilter && item.id == 'existing') {
              disposeInFilter = false;
              controller.dispose();
            }
            return true;
          },
          values: const ['any'],
        );
        final filterManager = FilterManager<_TreeItem>(
          filters: [triggerFilter],
        );
        controller = CollectionController<_TreeItem>(
          keyOf: (r) => r.id,
          parentKeyOf: (r) => r.parent,
          filter: filterManager,
          initiallyExpanded: true,
          defaultPageSize: 4,
          dataLoader: (request) async {
            final nodeId = request.extra?['nodeId'] as String?;
            if (nodeId == 'folderA') {
              return const PageResponse(
                items: [(id: 'existing', parent: null)],
                nextToken: PageToken.end,
              );
            }
            if (nodeId == 'folderB') {
              return const PageResponse(
                items: [(id: 'existing', parent: null)],
                nextToken: PageToken.end,
              );
            }
            return const PageResponse(
              items: [
                (id: 'folderA', parent: null),
                (id: 'folderB', parent: null),
              ],
              nextToken: PageToken.end,
              childHints: {'folderA': true, 'folderB': true},
            );
          },
        );
        addTearDown(() {
          if (!controller.isDisposed) controller.dispose();
          filterManager.close();
        });

        await controller.load();
        await controller.loadChildren('folderA');
        expect(
          controller.parentKeyOf(const (id: 'existing', parent: null)),
          'folderA',
        );

        disposeInFilter = true;
        // Mid-_commitItems disposal retires the adapter cleanly and triggers
        // _applyChildPage's catch block, which must NOT re-insert 'folderA'
        // into _places.loadedParents on the disposed controller.
        await controller.loadChildren('folderB');
        expect(controller.isDisposed, isTrue);
        expect(
          controller.parentKeyOf(const (id: 'existing', parent: null)),
          isNull,
        );
      }
    });
  });
}

final class _OmitTreeOverlay implements CollectionOverlay<_TreeItem> {
  _OmitTreeOverlay(this.omitted);

  final Set<String> omitted;

  @override
  bool get isEmpty => omitted.isEmpty;

  @override
  Map<String, _TreeItem> lay(
    Map<String, _TreeItem> items, {
    required bool replaces,
  }) => {
    for (final MapEntry(:key, :value) in items.entries)
      if (!omitted.contains(key)) key: value,
  };

  @override
  void removed(Iterable<String> keys) => omitted.removeAll(keys);

  @override
  void Function(void Function() store) startLoad() =>
      (store) => store();
}
