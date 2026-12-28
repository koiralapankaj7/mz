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
}
