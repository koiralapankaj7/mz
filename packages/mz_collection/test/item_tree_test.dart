import 'dart:async';
import 'dart:math' as math;

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

import '_fuzz/fuzz_seeds.dart';

typedef _N = ({String id, String? parent, String name});

_N _n(String id, [String? parent, String? name]) =>
    (id: id, parent: parent, name: name ?? id);

/// a           (b, c under a; d under c)
/// ├─ c
/// │  └─ d
/// └─ b
/// e
final List<_N> _tree = [
  _n('a'),
  _n('c', 'a'),
  _n('b', 'a'),
  _n('d', 'c'),
  _n('e'),
];

CollectionController<_N> _controller({
  List<_N>? items,
  bool initiallyExpanded = false,
  FilterManager<_N>? filter,
  SortManager<_N>? sort,
  DataLoader<_N>? dataLoader,
}) {
  final controller = CollectionController<_N>(
    keyOf: (n) => n.id,
    parentKeyOf: (n) => n.parent,
    initiallyExpanded: initiallyExpanded,
    filter: filter,
    sort: sort,
    dataLoader: dataLoader,
  );
  if (items != null) controller.addAll(items);
  addTearDown(controller.dispose);
  return controller;
}

CollectionProjection<_N> _projection(CollectionController<_N> controller) {
  final projection = CollectionProjection<_N>(controller: controller);
  addTearDown(projection.dispose);
  return projection;
}

/// Visible rows as `id@depth` with `+` (collapsed branch) / `-` (expanded).
List<String> _rows(CollectionProjection<_N> p) => [
  for (var i = 0; i < p.totalSlots; i++)
    () {
      final info = p.treeAt(i)!;
      final mark = info.isBranch ? (info.isExpanded ? '-' : '+') : '';
      return '${p.getItem(i)!.id}@${info.depth}$mark';
    }(),
];

void main() {
  test('parent items are rows; branches start collapsed', () {
    final p = _projection(_controller(items: _tree));
    expect(p.controller.isTree, isTrue);
    expect(_rows(p), ['a@0+', 'e@0']);
    expect(p.controller.length, 5);
  });

  test('initiallyExpanded shows the tree in pre-order', () {
    final p = _projection(_controller(items: _tree, initiallyExpanded: true));
    expect(_rows(p), ['a@0-', 'c@1-', 'd@2', 'b@1', 'e@0']);
  });

  test('expand and collapse splice rows and report edits', () {
    final p = _projection(_controller(items: _tree));
    p.expand('a');
    expect(_rows(p), ['a@0-', 'c@1+', 'b@1', 'e@0']);
    expect(p.changes, [const ProjectionInsert(1, 2)]);
    p.expand('c');
    expect(_rows(p), ['a@0-', 'c@1-', 'd@2', 'b@1', 'e@0']);
    expect(p.changes, [const ProjectionInsert(2, 1)]);
    p.collapse('a');
    expect(_rows(p), ['a@0+', 'e@0']);
    expect(p.changes, [const ProjectionRemove(1, 3)]);
    p.expand('a');
    // c keeps its own expansion.
    expect(_rows(p), ['a@0-', 'c@1-', 'd@2', 'b@1', 'e@0']);
  });

  test('expansion is kept by key across data changes', () {
    final controller = _controller(items: _tree);
    final p = _projection(controller);
    p
      ..expand('a')
      ..expand('c');
    controller.add(_n('f', 'c'));
    expect(_rows(p), ['a@0-', 'c@1-', 'd@2', 'f@2', 'b@1', 'e@0']);
  });

  test('siblings are sorted within each level', () {
    final sort = SortManager<_N>(
      options: [
        ValueSortOption<_N, String>(id: 'name', sortIdentifier: (n) => n.name),
      ],
    );
    addTearDown(sort.close);
    final p = _projection(
      _controller(items: _tree, sort: sort, initiallyExpanded: true),
    );
    expect(_rows(p), ['a@0-', 'b@1', 'c@1-', 'd@2', 'e@0']);
  });

  test('filters keep and expand ancestors, then restore expansion', () {
    final filter = FilterManager<_N>(
      filters: [Filter<_N, String>(id: 'q', test: (n, v) => n.name == v)],
    );
    addTearDown(filter.close);
    final controller = _controller(items: _tree, filter: filter);
    final p = _projection(controller);
    filter['q']!.add('d');
    expect(_rows(p), ['a@0-', 'c@1-', 'd@2']);
    filter['q']!.clear();
    expect(_rows(p), ['a@0+', 'e@0']);
  });

  for (final initiallyExpanded in [false, true]) {
    test('setAllExpanded under a filter holds once the filter goes '
        '(initiallyExpanded: $initiallyExpanded)', () {
      final filter = FilterManager<_N>(
        filters: [Filter<_N, String>(id: 'q', test: (n, v) => n.name == v)],
      );
      addTearDown(filter.close);
      final controller = _controller(
        items: _tree,
        filter: filter,
        initiallyExpanded: initiallyExpanded,
      );
      final p = _projection(controller);
      filter['q']!.add('b');
      controller.setAllExpanded(expanded: true);
      filter['q']!.clear();
      expect(_rows(p), ['a@0-', 'c@1-', 'd@2', 'b@1', 'e@0']);
      filter['q']!.add('b');
      controller.setAllExpanded(expanded: false);
      filter['q']!.clear();
      expect(_rows(p), ['a@0+', 'e@0']);
    });
  }

  test('a branch collapsed under a filter stays collapsed until the filter '
      'changes', () {
    final filter = FilterManager<_N>(
      filters: [
        Filter<_N, String>(
          id: 'not',
          test: (n, v) => n.name != v,
          mode: FilterMode.all,
        ),
      ],
    );
    addTearDown(filter.close);
    final sort = SortManager<_N>(
      options: [
        ValueSortOption<_N, String>(id: 'name', sortIdentifier: (n) => n.name),
      ],
    );
    addTearDown(sort.close);
    final controller = _controller(items: _tree, filter: filter, sort: sort);
    final p = _projection(controller);
    filter['not']!.add('e');
    expect(_rows(p), ['a@0-', 'b@1', 'c@1-', 'd@2']);
    controller.setExpanded('c', expanded: false);
    // Edits and a new sort order rebuild the filtered tree; c stays
    // collapsed.
    controller
      ..add(_n('f', 'a'))
      ..update('d', (n) => _n('d', 'c', 'D'));
    expect(_rows(p), ['a@0-', 'b@1', 'c@1+', 'f@1']);
    sort.setSortOrder(SortOrder.descending);
    expect(_rows(p), ['a@0-', 'f@1', 'c@1+', 'b@1']);
    // A new filter value shows its matches again.
    filter['not']!.add('b');
    expect(_rows(p), ['a@0-', 'f@1', 'c@1-', 'd@2']);
  });

  test('items whose parent is missing are roots', () {
    final p = _projection(_controller(items: [_n('x', 'missing'), _n('y')]));
    expect(_rows(p), ['x@0', 'y@0']);
  });

  test('random toggles match a rebuilt projection', () {
    final random = math.Random(3);
    final items = <_N>[
      for (var i = 0; i < 200; i++)
        _n('$i', i == 0 ? null : '${random.nextInt(i)}'),
    ];
    final controller = _controller(items: items);
    final p = _projection(controller);
    final branches = [
      for (final item in items)
        if (items.any((other) => other.parent == item.id)) item.id,
    ];
    for (var step = 0; step < 60; step++) {
      p.toggleCollapse(branches[random.nextInt(branches.length)]);
      final fresh = CollectionProjection<_N>(controller: controller);
      expect(_rows(p), _rows(fresh), reason: 'step $step');
      fresh.dispose();
    }
  });

  test('lazy children are recorded under their parent once', () async {
    final controller = _controller(
      dataLoader: (request) async {
        final nodeId = request.extra?['nodeId'];
        return PageResponse(
          items: nodeId == null
              ? [_n('root1'), _n('root2')]
              : [_n('$nodeId.1'), _n('$nodeId.2')],
          childHints: nodeId == null ? {'root1': true} : null,
        );
      },
    );
    final p = _projection(controller);
    await controller.load();
    expect(controller.mayHaveChildren('root1'), isTrue);
    expect(_rows(p), ['root1@0+', 'root2@0']);
    p.expand('root1');
    await controller.loadChildren('root1');
    expect(_rows(p), ['root1@0-', 'root1.1@1', 'root1.2@1', 'root2@0']);
    expect(controller.length, 4);
    expect(controller.parentKeyOf(controller['root1.2']!), 'root1');
  });

  group('refresh starts loaded children over', () {
    /// Two pages of two children under 'top'; [gate] holds child pages.
    CollectionController<_N> paged(List<Completer<void>> gates) => _controller(
      initiallyExpanded: true,
      dataLoader: (request) async {
        final nodeId = request.extra?['nodeId'];
        if (nodeId == null) {
          return PageResponse(
            items: [_n('top')],
            childHints: const {'top': true},
            nextToken: const EndToken(),
          );
        }
        final gate = Completer<void>();
        gates.add(gate);
        await gate.future;
        final offset = switch (request.token) {
          OffsetToken(:final offset) => offset,
          _ => 0,
        };
        return PageResponse(
          items: [_n('c$offset'), _n('c${offset + 1}')],
          nextToken: offset == 0 ? const PageToken.offset(2) : PageToken.end,
        );
      },
    );

    Future<void> open(List<Completer<void>> gates, Future<void> load) async {
      await Future<void>.delayed(Duration.zero);
      gates.last.complete();
      await load;
    }

    test('after a page of children loaded', () async {
      final gates = <Completer<void>>[];
      final controller = paged(gates);
      await controller.load();
      await open(gates, controller.loadChildren('top'));
      expect(controller.childKeysOf('top'), ['c0', 'c1']);

      await controller.refresh();
      expect(controller.childKeysOf('top'), isEmpty);
      await open(gates, controller.loadChildren('top'));

      expect(controller.childKeysOf('top'), ['c0', 'c1']);
    });

    test('while a page of children is in flight', () async {
      final gates = <Completer<void>>[];
      final controller = paged(gates);
      await controller.load();
      final late = controller.loadChildren('top');
      await Future<void>.delayed(Duration.zero);
      final refreshed = controller.refresh();
      gates.last.complete();
      await late;
      await refreshed;
      expect(controller.childKeysOf('top'), isEmpty);

      await open(gates, controller.loadChildren('top'));
      expect(controller.childKeysOf('top'), ['c0', 'c1']);
    });
  });

  test('refreshChildren starts nested children over', () async {
    // Every node has two children per page, two pages; all are folders.
    final controller = _controller(
      initiallyExpanded: true,
      dataLoader: (request) async {
        final nodeId = request.extra?['nodeId'] as String?;
        final offset = switch (request.token) {
          OffsetToken(:final offset) => offset,
          _ => 0,
        };
        final ids = nodeId == null
            ? ['top']
            : ['$nodeId.$offset', '$nodeId.${offset + 1}'];
        return PageResponse(
          items: [for (final id in ids) _n(id)],
          childHints: {for (final id in ids) id: true},
          nextToken: nodeId != null && offset == 0
              ? const PageToken.offset(2)
              : PageToken.end,
        );
      },
    );
    await controller.load();
    await controller.loadChildren('top');
    await controller.loadChildren('top.0');
    expect(controller.childKeysOf('top.0'), ['top.0.0', 'top.0.1']);

    await controller.refreshChildren('top');
    expect(controller.childKeysOf('top'), ['top.0', 'top.1']);
    await controller.loadChildren('top.0');

    expect(controller.childKeysOf('top.0'), ['top.0.0', 'top.0.1']);
  });

  test('refreshChildren passes extra to the loader', () async {
    final extras = <Map<String, dynamic>?>[];
    final controller = _controller(
      dataLoader: (request) async {
        extras.add(request.extra);
        return PageResponse(
          items: request.extra?['nodeId'] == null
              ? [_n('top')]
              : [_n('child', 'top')],
          childHints: const {'top': true},
        );
      },
    );
    await controller.load();
    await controller.refreshChildren('top');
    expect(extras.last, {'nodeId': 'top'});
    // Like loadChildren, a caller's extra replaces the default context.
    await controller.refreshChildren(
      'top',
      extra: {'nodeId': 'top', 'reason': 'pull'},
    );
    expect(extras.last, {'nodeId': 'top', 'reason': 'pull'});
  });

  test('selectTree cascades and reports tri-state', () {
    final controller = _controller(items: _tree);
    controller.selectTree('c');
    expect(controller.selection.isSelected('d'), isTrue);
    expect(controller.treeSelectionStateOf('a'), SelectionState.partial);
    controller.selectTree('a');
    expect(controller.treeSelectionStateOf('a'), SelectionState.all);
    controller.selectTree('a', state: Tristate.toggle);
    expect(controller.treeSelectionStateOf('a'), SelectionState.none);
    expect(controller.childKeysOf('a'), ['c', 'b']);
  });

  test("the key 'root' is reserved in trees", () {
    final controller = _controller();
    expect(() => controller.add(_n('root')), throwsArgumentError);
  });

  group('parent cycles are rejected and leave the tree unchanged', () {
    Matcher cycleError(String keys) => isA<ArgumentError>()
        .having((e) => e.name, 'name', 'parentKeyOf')
        .having((e) => '${e.message}', 'message', contains(keys));

    test('update that moves an item under its own descendant', () {
      final controller = _controller(items: _tree, initiallyExpanded: true);
      final p = _projection(controller);
      final before = _rows(p);
      expect(
        () => controller.update('a', (n) => _n('a', 'd')),
        throwsA(
          cycleError('a -> d -> c -> a (items unreachable from the root: 4)'),
        ),
      );
      expect(controller['a']!.parent, isNull);
      expect(controller.length, 5);
      expect(_rows(p), before);
      // The tree still accepts valid moves afterwards.
      controller.update('b', (n) => _n('b', 'd'));
      expect(_rows(p), ['a@0-', 'c@1-', 'd@2-', 'b@3', 'e@0']);
    });

    test('update that makes an item its own parent', () {
      final controller = _controller(items: _tree);
      expect(
        () => controller.update('e', (n) => _n('e', 'e')),
        throwsA(cycleError('e -> e (items unreachable from the root: 1)')),
      );
      expect(controller['e']!.parent, isNull);
    });

    test('upsert, with a filter active', () {
      final controller = _controller(
        items: _tree,
        filter: FilterManager<_N>(
          filters: [
            Filter<_N, String>(id: 'name', test: (n, v) => n.name == v)
              ..add('d'),
          ],
        ),
      );
      expect(
        () => controller.upsert(_n('c', 'd')),
        throwsA(cycleError('c -> d -> c')),
      );
      expect(controller['c']!.parent, 'a');
    });

    test('bulk data that contains a cycle', () {
      final controller = _controller(items: _tree);
      expect(
        () => controller.addAll([_n('x', 'y'), _n('y', 'x')]),
        throwsA(cycleError('x -> y -> x')),
      );
      expect(controller.containsKey('x'), isFalse);
      expect(controller.length, 5);
    });

    test('of items that a filter hides as well', () {
      bool isTree(Map<String, _N> items) => items.keys.every((key) {
        final above = <String>{};
        for (String? at = key; at != null; at = items[at]?.parent) {
          if (!above.add(at)) return false;
        }
        return true;
      });

      for (final seed in fuzzSeeds(300)) {
        final random = math.Random(seed);
        String key() => 'k${random.nextInt(8)}';
        final shown = Filter<_N, String>(
          id: 'name',
          test: (n, v) => n.name == v,
        )..add(key());
        final controller = _controller(
          filter: FilterManager<_N>(filters: [shown]),
        );
        var items = <String, _N>{};
        for (var step = 0; step < 25; step++) {
          final given = <String, _N>{
            for (var i = random.nextInt(3); i >= 0; i--)
              if (key() case final id)
                id: _n(id, random.nextInt(3) == 0 ? null : key()),
          };
          final first = given.values.first;
          final (next, edit) = switch (random.nextInt(4)) {
            0 => (given, () => controller.replaceAll(given.values.toList())),
            1 => (
              {...items}..remove(first.id),
              () => controller.remove(first.id),
            ),
            2 => (
              {...items, first.id: first},
              () => controller.upsert(first),
            ),
            _ => (
              {...items, ...given},
              () => controller.upsertAll(given.values),
            ),
          };
          if (isTree(next)) {
            edit();
            items = next;
          } else {
            expect(edit, throwsArgumentError, reason: 'seed $seed');
          }
          expect(
            controller.sourceItems.toSet(),
            items.values.toSet(),
            reason: 'seed $seed',
          );
        }
        shown.clear();
        expect(controller.sourceItems, hasLength(items.length));
      }
    });
  });

  test('roots start collapsed when the first data arrives', () {
    final p = _projection(_controller(items: [_n('top'), _n('leaf', 'top')]));
    expect(_rows(p), ['top@0+']);
  });

  test(
    'load-more rows close hinted sections until they are exhausted',
    () async {
      final controller = _controller(
        initiallyExpanded: true,
        dataLoader: (request) async {
          final nodeId = request.extra?['nodeId'];
          return PageResponse(
            items: nodeId == null ? [_n('top')] : [_n('$nodeId.1')],
            childHints: nodeId == null ? {'top': true} : null,
            nextToken: const EndToken(),
          );
        },
      );
      final p = CollectionProjection<_N>(
        controller: controller,
        loadMore: true,
      );
      addTearDown(p.dispose);
      await controller.load();
      List<String> shown() => [
        for (var i = 0; i < p.totalSlots; i++)
          switch (p.loadMoreAt(i)) {
            final id? => 'more:$id',
            null => p.getItem(i)!.id,
          },
      ];
      expect(shown(), ['top', 'more:top']);
      await controller.loadChildren('top');
      expect(shown(), ['top', 'top.1']);
    },
  );
}
