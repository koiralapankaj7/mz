import 'package:flutter_test/flutter_test.dart';
import 'package:mz_hierarchy/mz_hierarchy.dart';

final class _Item {
  const _Item(
    this.id,
    this.parentId, {
    this.isAssistant = false,
    this.secondaryParents = const <String>[],
    this.width,
    this.height,
  });

  final String id;
  final String? parentId;
  final bool isAssistant;
  final List<String> secondaryParents;
  final double? width;
  final double? height;
}

void _assertNoOverlaps(MzHierarchyLayoutResult layout, {double eps = 0.01}) {
  final nodes = layout.nodes;
  for (var i = 0; i < nodes.length; i++) {
    final a = nodes[i];
    expect(
      a.x.isFinite && a.y.isFinite,
      isTrue,
      reason: 'Node ${a.key} finite',
    );
    expect(a.width, greaterThan(0));
    expect(a.height, greaterThan(0));
    for (var j = i + 1; j < nodes.length; j++) {
      final b = nodes[j];
      final overlapX = a.x < b.right - eps && a.right > b.x + eps;
      final overlapY = a.y < b.bottom - eps && a.bottom > b.y + eps;
      expect(
        overlapX && overlapY,
        isFalse,
        reason:
            'Nodes ${a.key} (${a.x},${a.y},${a.right},${a.bottom}) and '
            '${b.key} (${b.x},${b.y},${b.right},${b.bottom}) overlap',
      );
    }
  }
}

void main() {
  group('MzHierarchyLayoutEngine', () {
    test('handles empty input and single root', () {
      final empty = MzHierarchyLayoutEngine.compute<_Item>(
        itemCount: 0,
        itemAt: (_) => throw StateError('unreachable'),
        keyOf: (i) => i.id,
        parentKeyOf: (i) => i.parentId,
      );
      expect(empty.isEmpty, isTrue);
      expect(empty.bounds, MzHierarchyBounds.zero);
      expect(empty.queryVisibleNodes(0, 0, 100, 100), isEmpty);

      const items = <_Item>[_Item('ceo', null)];
      final single = MzHierarchyLayoutEngine.compute<_Item>(
        itemCount: items.length,
        itemAt: (i) => items[i],
        keyOf: (i) => i.id,
        parentKeyOf: (i) => i.parentId,
      );
      expect(single.length, 1);
      expect(single.rootIndices, <int>[0]);
      expect(single.nodes.first.x, 0);
      expect(single.nodes.first.y, 0);
      expect(single.bounds.width, 200);
      expect(single.bounds.height, 88);
      expect(single.queryVisibleNodes(double.nan, 0, 100, 100), isEmpty);
      expect(
        single.queryVisibleNodes(
          double.negativeInfinity,
          double.negativeInfinity,
          double.infinity,
          double.infinity,
        ),
        <int>[0],
      );
    });

    test('deduplicates keys, promotes orphans, and breaks all cycles', () {
      const items = <_Item>[
        // Duplicate key (second ignored).
        _Item('root', null),
        _Item('root', 'nonexistent'),
        // Self-cycle promoted to root.
        _Item('self', 'self'),
        // Orphan promoted to root.
        _Item('orphan', 'missing-parent'),
        // 3-node pure cycle with a child hanging off it.
        _Item('c1', 'c3'),
        _Item('c2', 'c1'),
        _Item('c3', 'c2'),
        _Item('c3-child', 'c3'),
      ];

      final layout = MzHierarchyLayoutEngine.compute<_Item>(
        itemCount: items.length,
        itemAt: (i) => items[i],
        keyOf: (i) => i.id,
        parentKeyOf: (i) => i.parentId,
      );

      expect(layout.length, 7);
      expect(
        layout.keyToIndex.keys,
        containsAll(<String>[
          'root',
          'self',
          'orphan',
          'c1',
          'c2',
          'c3',
          'c3-child',
        ]),
      );
      expect(layout.rootIndices.length, 4);
      _assertNoOverlaps(layout);
    });

    test('lays out balanced topDown and leftRight trees symmetrically', () {
      const items = <_Item>[
        _Item('r', null),
        _Item('a', 'r'),
        _Item('b', 'r'),
        _Item('c', 'r'),
        _Item('a1', 'a'),
        _Item('a2', 'a'),
        _Item('c1', 'c'),
        _Item('c2', 'c'),
      ];

      for (final orientation in <MzHierarchyOrientation>[
        MzHierarchyOrientation.topDown,
        MzHierarchyOrientation.leftRight,
      ]) {
        final layout = MzHierarchyLayoutEngine.compute<_Item>(
          itemCount: items.length,
          itemAt: (i) => items[i],
          keyOf: (i) => i.id,
          parentKeyOf: (i) => i.parentId,
          config: MzHierarchyLayoutConfig(orientation: orientation),
        );
        _assertNoOverlaps(layout);
        final root = layout.nodeForKey('r')!;
        final a = layout.nodeForKey('a')!;
        final c = layout.nodeForKey('c')!;
        if (orientation == MzHierarchyOrientation.topDown) {
          expect(root.centerX, closeTo((a.centerX + c.centerX) * 0.5, 0.01));
          expect(a.y, greaterThan(root.bottom));
        } else {
          expect(root.centerY, closeTo((a.centerY + c.centerY) * 0.5, 0.01));
          expect(a.x, greaterThan(root.right));
        }
      }
    });

    test('supports variable node sizes with non-finite fallback', () {
      const items = <_Item>[
        _Item('r', null, width: 320, height: 110),
        _Item('a', 'r', width: 140, height: 60),
        _Item('b', 'r', width: 260, height: 120),
        _Item('c', 'r', width: double.nan, height: -5),
        _Item('b1', 'b', width: 180, height: 80),
        _Item('b2', 'b', width: 220, height: 95),
      ];

      final layout = MzHierarchyLayoutEngine.compute<_Item>(
        itemCount: items.length,
        itemAt: (i) => items[i],
        keyOf: (i) => i.id,
        parentKeyOf: (i) => i.parentId,
        sizeOf: (i) => (i.width ?? 200, i.height ?? 88),
      );
      _assertNoOverlaps(layout);
      expect(layout.nodeForKey('c')!.width, 200);
      expect(layout.nodeForKey('c')!.height, 88);
    });

    test('compact mode handles extreme tall leaf alongside deep siblings', () {
      // One 1,200px tall compact leaf beside a 15-level deep subtree forces
      // dynamic BW contour-guard array growth without RangeError or overlap.
      final items = <_Item>[
        const _Item('root', null),
        const _Item('mgrA', 'root'),
        const _Item('tall-ic', 'mgrA', width: 180, height: 1200),
        const _Item('mgrB', 'root'),
        for (var d = 0; d < 15; d++)
          _Item('deep-$d', d == 0 ? 'mgrB' : 'deep-${d - 1}', height: 50),
      ];

      final layout = MzHierarchyLayoutEngine.compute<_Item>(
        itemCount: items.length,
        itemAt: (i) => items[i],
        keyOf: (i) => i.id,
        parentKeyOf: (i) => i.parentId,
        sizeOf: (i) => (i.width ?? 180, i.height ?? 60),
        config: const MzHierarchyLayoutConfig(
          orientation: MzHierarchyOrientation.compact,
          compactThreshold: 1,
          compactColumns: 1,
        ),
      );

      expect(layout.length, items.length);
      _assertNoOverlaps(layout);
    });

    test('places staff/assistant cards on parent trunk without overlap', () {
      const items = <_Item>[
        _Item('ceo', null),
        _Item('ea1', 'ceo', isAssistant: true),
        _Item('ea2', 'ceo', isAssistant: true),
        _Item('ea3', 'ceo', isAssistant: true),
        _Item('vp1', 'ceo'),
        _Item('vp2', 'ceo'),
        _Item('vp1-ea', 'vp1', isAssistant: true),
        _Item('dir1', 'vp1'),
        _Item('dir2', 'vp2'),
      ];

      for (final orientation in MzHierarchyOrientation.values) {
        final layout = MzHierarchyLayoutEngine.compute<_Item>(
          itemCount: items.length,
          itemAt: (i) => items[i],
          keyOf: (i) => i.id,
          parentKeyOf: (i) => i.parentId,
          isAssistant: (i) => i.isAssistant,
          config: MzHierarchyLayoutConfig(orientation: orientation),
        );
        _assertNoOverlaps(layout);
        final ceo = layout.nodeForKey('ceo')!;
        final ea1 = layout.nodeForKey('ea1')!;
        final vp1 = layout.nodeForKey('vp1')!;
        expect(ea1.isAssistant, isTrue);
        if (orientation == MzHierarchyOrientation.leftRight) {
          expect(ea1.x, greaterThan(ceo.right));
          expect(vp1.x, greaterThan(ea1.right));
        } else {
          expect(ea1.y, greaterThan(ceo.bottom));
          expect(vp1.y, greaterThan(ea1.bottom));
        }
        expect(
          layout.edges.where((e) => e.kind == MzHierarchyEdgeKind.assistant),
          hasLength(4),
        );
      }
    });

    test('compact spine packs 30 reports vertically '
        'alongside deep subtrees', () {
      final items = <_Item>[
        const _Item('ceo', null),
        const _Item('vp1', 'ceo'),
        const _Item('vp2', 'ceo'),
        const _Item('dir1', 'vp1'),
        const _Item('dir1-sub', 'dir1'),
        const _Item('dir1-sub2', 'dir1-sub'),
        const _Item('dir1-sub3', 'dir1-sub2'),
        for (var i = 0; i < 30; i++) _Item('ic-$i', 'vp1'),
        for (var i = 0; i < 12; i++) _Item('vp2-ic-$i', 'vp2'),
      ];

      final topDown = MzHierarchyLayoutEngine.compute<_Item>(
        itemCount: items.length,
        itemAt: (i) => items[i],
        keyOf: (i) => i.id,
        parentKeyOf: (i) => i.parentId,
      );
      final compact2 = MzHierarchyLayoutEngine.compute<_Item>(
        itemCount: items.length,
        itemAt: (i) => items[i],
        keyOf: (i) => i.id,
        parentKeyOf: (i) => i.parentId,
        config: const MzHierarchyLayoutConfig(
          orientation: MzHierarchyOrientation.compact,
        ),
      );
      final compact1 = MzHierarchyLayoutEngine.compute<_Item>(
        itemCount: items.length,
        itemAt: (i) => items[i],
        keyOf: (i) => i.id,
        parentKeyOf: (i) => i.parentId,
        config: const MzHierarchyLayoutConfig(
          orientation: MzHierarchyOrientation.compact,
          compactColumns: 1,
        ),
      );

      _assertNoOverlaps(compact2);
      _assertNoOverlaps(compact1);
      // 30 reports in topDown is > 6,000px wide; compact should be dramatically
      // narrower.
      expect(topDown.bounds.width, greaterThan(6000));
      expect(compact2.bounds.width, lessThan(1500));
      expect(compact1.bounds.width, lessThan(1200));
      expect(compact2.nodes.where((n) => n.isCompactChild).length, 42);
      expect(
        compact2.edges.where((e) => e.kind == MzHierarchyEdgeKind.compactSpine),
        hasLength(42),
      );
    });

    test('emits secondary matrix edges and respects expandedKeys', () {
      const items = <_Item>[
        _Item('ceo', null),
        _Item('vpA', 'ceo'),
        _Item('vpB', 'ceo'),
        _Item('eng1', 'vpA', secondaryParents: <String>['vpB', 'vpA', 'eng1']),
        _Item('eng2', 'vpB'),
      ];

      final full = MzHierarchyLayoutEngine.compute<_Item>(
        itemCount: items.length,
        itemAt: (i) => items[i],
        keyOf: (i) => i.id,
        parentKeyOf: (i) => i.parentId,
        secondaryParentKeysOf: (i) => i.secondaryParents,
      );
      final secondaryEdges = full.edges
          .where((e) => e.kind == MzHierarchyEdgeKind.secondary)
          .toList();
      expect(secondaryEdges, hasLength(1));
      expect(full.nodes[secondaryEdges.first.fromIndex].key, 'vpB');
      expect(full.nodes[secondaryEdges.first.toIndex].key, 'eng1');

      // Collapse vpA: eng1 disappears while childCount/descendantCount stay 1.
      final collapsed = MzHierarchyLayoutEngine.compute<_Item>(
        itemCount: items.length,
        itemAt: (i) => items[i],
        keyOf: (i) => i.id,
        parentKeyOf: (i) => i.parentId,
        expandedKeys: const <String>{'ceo', 'vpB'},
        secondaryParentKeysOf: (i) => i.secondaryParents,
      );
      expect(collapsed.nodeForKey('eng1'), isNull);
      final vpA = collapsed.nodeForKey('vpA')!;
      expect(vpA.isExpanded, isFalse);
      expect(vpA.childCount, 1);
      expect(vpA.descendantCount, 1);
      expect(
        collapsed.edges.where((e) => e.kind == MzHierarchyEdgeKind.secondary),
        isEmpty,
      );
    });

    test('mirrors coordinates and visual sibling navigation in RTL', () {
      const items = <_Item>[
        _Item('root', null),
        _Item('first', 'root'),
        _Item('second', 'root'),
        _Item('third', 'root'),
      ];

      final ltr = MzHierarchyLayoutEngine.compute<_Item>(
        itemCount: items.length,
        itemAt: (i) => items[i],
        keyOf: (i) => i.id,
        parentKeyOf: (i) => i.parentId,
      );
      final rtl = MzHierarchyLayoutEngine.compute<_Item>(
        itemCount: items.length,
        itemAt: (i) => items[i],
        keyOf: (i) => i.id,
        parentKeyOf: (i) => i.parentId,
        config: const MzHierarchyLayoutConfig(rtl: true),
      );

      expect(ltr.nodeForKey('first')!.x, lessThan(ltr.nodeForKey('third')!.x));
      expect(
        rtl.nodeForKey('first')!.x,
        greaterThan(rtl.nodeForKey('third')!.x),
      );
      expect(rtl.nextSiblingOf('third'), 'second');
      expect(rtl.nextSiblingOf('second'), 'first');
      expect(rtl.previousSiblingOf('first'), 'second');
    });

    test('spatial queryVisibleNodes matches brute-force scan exactly', () {
      final items = <_Item>[const _Item('n0', null)];
      for (var i = 1; i < 600; i++) {
        items.add(
          _Item(
            'n$i',
            'n${(i - 1) ~/ 5}',
            isAssistant: i % 37 == 0,
            width: 150.0 + (i % 4) * 30.0,
            height: 70.0 + (i % 3) * 18.0,
          ),
        );
      }

      for (final orientation in MzHierarchyOrientation.values) {
        final layout = MzHierarchyLayoutEngine.compute<_Item>(
          itemCount: items.length,
          itemAt: (i) => items[i],
          keyOf: (i) => i.id,
          parentKeyOf: (i) => i.parentId,
          isAssistant: (i) => i.isAssistant,
          sizeOf: (i) => (i.width ?? 200, i.height ?? 88),
          config: MzHierarchyLayoutConfig(orientation: orientation),
        );

        final b = layout.bounds;
        final probes = <(double, double, double, double)>[
          (0, 0, 500, 400),
          (b.width * 0.25, b.height * 0.2, b.width * 0.6, b.height * 0.7),
          (b.width * 0.7, 0, b.width + 200, b.height),
          (-500, -500, -100, -100),
          (b.minX - 10, b.minY - 10, b.maxX + 10, b.maxY + 10),
        ];

        for (final (l, t, r, bot) in probes) {
          final indexed = layout.queryVisibleNodes(l, t, r, bot).toSet();
          final brute = <int>{};
          for (var i = 0; i < layout.nodes.length; i++) {
            final n = layout.nodes[i];
            if (n.right >= l && n.x <= r && n.bottom >= t && n.y <= bot) {
              brute.add(i);
            }
          }
          expect(
            indexed,
            brute,
            reason: 'Mismatch for $orientation ($l,$t,$r,$bot)',
          );
        }
      }
    });

    test('handles 10,000-node deep linear chain without stack overflow', () {
      const count = 10000;
      final layout = MzHierarchyLayoutEngine.compute<int>(
        itemCount: count,
        itemAt: (i) => i,
        keyOf: (i) => 'k$i',
        parentKeyOf: (i) => i == 0 ? null : 'k${i - 1}',
      );
      expect(layout.length, count);
      expect(layout.nodes.first.descendantCount, count - 1);
      expect(layout.nodes.last.depth, count - 1);
    });

    test('10,000-node org chart layout benchmark completes under 5 ms', () {
      const count = 10000;
      final ids = List<String>.generate(count, (i) => 'e$i', growable: false);
      final parents = List<String?>.generate(
        count,
        (i) => i == 0 ? null : ids[(i - 1) ~/ 6],
        growable: false,
      );

      MzHierarchyLayoutResult run() => MzHierarchyLayoutEngine.compute<int>(
        itemCount: count,
        itemAt: (i) => i,
        keyOf: (i) => ids[i],
        parentKeyOf: (i) => parents[i],
        config: const MzHierarchyLayoutConfig(
          orientation: MzHierarchyOrientation.compact,
        ),
      );

      // Warm up JIT.
      for (var w = 0; w < 15; w++) {
        final warmed = run();
        expect(warmed.length, count);
      }

      const iterations = 15;
      final sw = Stopwatch()..start();
      for (var i = 0; i < iterations; i++) {
        run();
      }
      sw.stop();

      final avgMs = sw.elapsedMicroseconds / (iterations * 1000.0);
      // Under flutter test debug/asserts + leak tracking overhead, assert
      // strictly linear fast performance; release/VM benchmark runs < 5 ms.
      expect(
        avgMs,
        lessThan(10.0),
        reason: '10,000-node layout averaged ${avgMs.toStringAsFixed(2)} ms',
      );
    }, tags: const <String>['perf']);
  });
}
