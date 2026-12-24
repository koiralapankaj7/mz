// The pages below an item and those of an edge of the list keep their own
// state, whatever the item is called.

import 'dart:math' as math;

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

import '_fuzz/fuzz_seeds.dart';

typedef _R = ({String id, String? parent});

const List<PaginationEdge> _edges = [
  PaginationEdge.leading,
  PaginationEdge.trailing,
  PaginationEdge.top,
  PaginationEdge.bottom,
  PaginationEdge.left,
  PaginationEdge.right,
  PaginationEdge.none,
];

/// A tree whose loader answers with two items a page, three pages for each
/// edge and each item.
final class _Tree {
  _Tree(List<String> roots) {
    controller = CollectionController<_R>(
      keyOf: (r) => r.id,
      parentKeyOf: (r) => r.parent,
      initiallyExpanded: true,
      dataLoader: (request) async {
        final node = request.extra?['nodeId'] as String?;
        final from = switch (request.token) {
          OffsetToken(:final offset) => offset,
          _ => 0,
        };
        asked.add((request.edge.id, node, from));
        final name = node ?? request.edge.id;
        return PageResponse(
          items: [
            for (var i = from; i < from + 2; i++)
              (id: '$name/${node == null ? 'edge' : 'node'}$i', parent: node),
          ],
          nextToken: from == 4 ? null : PageToken.offset(from + 2),
        );
      },
    )..addAll([for (final id in roots) (id: id, parent: null)]);
    controller.pagination.setHints({
      for (final id in roots) PaginationEdge.node(id).id: true,
    });
    projection = CollectionProjection<_R>(
      controller: controller,
      loadMore: true,
    );
    addTearDown(() {
      projection.dispose();
      controller.dispose();
    });
  }

  late final CollectionController<_R> controller;
  late final CollectionProjection<_R> projection;
  final asked = <(String, String?, int)>[];

  List<String> get rows => projection.slotIds();
}

void main() {
  test('only an item called like an edge gets another id', () {
    for (final edge in _edges) {
      expect(PaginationEdge.node(edge.id), isNot(edge));
    }
    expect(PaginationEdge.node('42').id, '42');
    final ids = ['trailing', 'node:trailing', 'node:node:trailing', 'node:'];
    expect({for (final id in ids) PaginationEdge.node(id).id}, hasLength(4));
  });

  for (final PaginationEdge(:id) in _edges) {
    for (final nodeFirst in [false, true]) {
      test('"$id" pages next to the edge (item first: $nodeFirst)', () async {
        final tree = _Tree([id]);
        final edge = PaginationEdge(id);
        if (nodeFirst) await tree.controller.loadChildren(id);
        await tree.controller.load(edge: edge);
        if (!nodeFirst) await tree.controller.loadChildren(id);
        await tree.controller.loadChildren(id);
        await tree.controller.load(edge: edge);

        expect(
          [
            for (final (_, node, offset) in tree.asked)
              if (node != null) offset,
          ],
          [0, 2],
        );
        expect(
          [
            for (final (_, node, offset) in tree.asked)
              if (node == null) offset,
          ],
          [0, 2],
        );
        expect(
          [
            for (final r in tree.controller.items)
              if (r.parent == id) r.id,
          ],
          [for (var i = 0; i < 4; i++) '$id/node$i'],
        );
      });
    }
  }

  test(
    'the last page of the list leaves the rest of an item to load',
    () async {
      final tree = _Tree(['trailing']);
      for (var i = 0; i < 3; i++) {
        await tree.controller.load();
      }
      expect(tree.controller.pagination.isExhausted('trailing'), isTrue);
      expect(tree.projection.loadMoreAt(1), 'trailing');
      await tree.controller.loadChildren('trailing');
      expect(tree.rows, contains('trailing/node0'));
    },
  );

  test('the name of an item changes nothing', () async {
    for (final seed in fuzzSeeds(60)) {
      final random = math.Random(seed);
      final names = [for (final edge in _edges) edge.id]..shuffle(random);
      final roots = names.take(3).toList();
      final tree = _Tree(roots);
      final other = _Tree([for (final id in roots) 'x$id']);
      for (var step = 0; step < 12; step++) {
        final action = random.nextInt(5);
        final id = roots[random.nextInt(roots.length)];
        final edge = random.nextBool()
            ? PaginationEdge.leading
            : PaginationEdge.trailing;
        for (final (_Tree(:controller), id) in [(tree, id), (other, 'x$id')]) {
          switch (action) {
            case 0 || 1:
              await controller.loadChildren(id);
            case 2 || 3:
              await controller.load(edge: edge);
            case _:
              await controller.refreshChildren(id);
          }
        }
        final reason = 'seed $seed, step $step';
        // The rows to load more carry the id of the item, too.
        String named(String id) =>
            id.replaceFirst(RegExp('(?<=^|\u0000)x'), '');
        expect(
          [
            for (final (edge, node, offset) in other.asked)
              (edge, node == null ? null : named(node), offset),
          ],
          tree.asked,
          reason: reason,
        );
        expect(other.rows.map(named), tree.rows, reason: reason);
      }
    }
  });
}
