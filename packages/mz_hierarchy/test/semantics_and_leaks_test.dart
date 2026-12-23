import 'dart:async';
import 'dart:ui' show Tristate;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_hierarchy/mz_hierarchy.dart';

void _collectSemantics(SemanticsNode node, List<SemanticsNode> out) {
  out.add(node);
  node.visitChildren((child) {
    _collectSemantics(child, out);
    return true;
  });
}

void main() {
  group('Semantics, sentinel copyWith, and lifecycle leaks', () {
    testWidgets('resolves viewport, node, and toggle targets in AXTree', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      try {
        final resolver = MzHierarchySemanticsResolver.identifiers(
          (target) => switch (target) {
            MzHierarchyViewportTarget(:final scopeId) =>
              '${scopeId ?? 'org'}.viewport',
            MzHierarchyNodeTarget(:final scopeId, :final nodeKey) =>
              '${scopeId ?? 'org'}.node.$nodeKey',
            MzHierarchyToggleTarget(:final scopeId, :final nodeKey) =>
              '${scopeId ?? 'org'}.toggle.$nodeKey',
          },
          identity: 'org-ids',
        );

        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: MzHierarchySemantics(
              scopeId: 'acme',
              resolver: resolver,
              child: SizedBox(
                width: 800,
                height: 600,
                child: MzHierarchyView<(String, String?)>(
                  items: const <(String, String?)>[
                    ('ceo', null),
                    ('cto', 'ceo'),
                  ],
                  selectedKeys: const <String>{'ceo'},
                  keyOf: (e) => e.$1,
                  parentKeyOf: (e) => e.$2,
                  semanticLabelBuilder: (item, info) =>
                      'Employee ${item.$1} at depth ${info.depth}',
                  nodeBuilder: (ctx, e, info) => Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      Text(e.$1),
                      if (info.hasChildren)
                        MzHierarchyExpandToggle(
                          info: info,
                          child: const Text('Toggle'),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );

        final rootSem = tester.getSemantics(
          find.byType(MzHierarchyView<(String, String?)>),
        );
        final allNodes = <SemanticsNode>[];
        _collectSemantics(rootSem, allNodes);

        final ids = allNodes
            .map((n) => n.identifier)
            .where((id) => id.isNotEmpty);
        expect(ids, contains('acme.viewport'));
        expect(ids, contains('acme.node.ceo'));
        expect(ids, contains('acme.node.cto'));
        expect(ids, contains('acme.toggle.ceo'));

        final ceoSem = allNodes.firstWhere(
          (n) => n.identifier == 'acme.node.ceo',
        );
        expect(ceoSem.label, contains('Employee ceo at depth 0'));
        expect(ceoSem.flagsCollection.isSelected, Tristate.isTrue);
        expect(ceoSem.flagsCollection.isExpanded, Tristate.isTrue);

        final toggleSem = allNodes.firstWhere(
          (n) => n.identifier == 'acme.toggle.ceo',
        );
        expect(toggleSem.flagsCollection.isButton, isTrue);
        expect(toggleSem.flagsCollection.isExpanded, Tristate.isTrue);
      } finally {
        handle.dispose();
      }
    });

    testWidgets('panning updates child semantics transform accurately', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final controller = MzHierarchyController(
        panOffset: const Offset(100, 50),
      );
      addTearDown(controller.dispose);
      try {
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: MzHierarchySemantics(
              resolver: MzHierarchySemanticsResolver.identifiers(
                (t) => switch (t) {
                  MzHierarchyNodeTarget(:final nodeKey) => 'n.$nodeKey',
                  _ => null,
                },
                identity: 'pan-sem',
              ),
              child: SizedBox(
                width: 800,
                height: 600,
                child: MzHierarchyView<(String, String?)>(
                  items: const <(String, String?)>[('ceo', null)],
                  controller: controller,
                  keyOf: (e) => e.$1,
                  parentKeyOf: (e) => e.$2,
                  nodeBuilder: (ctx, e, info) => Text(e.$1),
                ),
              ),
            ),
          ),
        );

        SemanticsNode findCeoSem() {
          final root = tester.getSemantics(
            find.byType(MzHierarchyView<(String, String?)>),
          );
          final list = <SemanticsNode>[];
          _collectSemantics(root, list);
          return list.firstWhere((n) => n.identifier == 'n.ceo');
        }

        final beforeTx = findCeoSem().transform!.getTranslation().x;
        controller.panBy(const Offset(120, 40));
        await tester.pump();
        final afterTx = findCeoSem().transform!.getTranslation().x;
        expect(afterTx - beforeTx, closeTo(120, 0.5));
      } finally {
        handle.dispose();
      }
    });

    testWidgets('MzHierarchySemantics.merge layers overrides and disabled', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: MzHierarchySemantics(
              scopeId: 'parent',
              resolver: MzHierarchySemanticsResolver.identifiers(
                (target) => switch (target) {
                  MzHierarchyViewportTarget(:final scopeId) => '$scopeId.vp',
                  MzHierarchyNodeTarget(:final scopeId, :final nodeKey) =>
                    '$scopeId.n.$nodeKey',
                  MzHierarchyToggleTarget() => null,
                },
                identity: 'parent-r',
              ),
              child: MzHierarchySemantics.merge(
                resolver: const MzHierarchySemanticsResolver.identifiers(
                  _overrideNodeOnly,
                  identity: 'child-r',
                ),
                child: SizedBox(
                  width: 600,
                  height: 400,
                  child: MzHierarchyView<(String, String?)>(
                    items: const <(String, String?)>[('ceo', null)],
                    keyOf: (e) => e.$1,
                    parentKeyOf: (e) => e.$2,
                    nodeBuilder: (ctx, e, info) => Text(e.$1),
                  ),
                ),
              ),
            ),
          ),
        );

        final rootSem = tester.getSemantics(
          find.byType(MzHierarchyView<(String, String?)>),
        );
        final allNodes = <SemanticsNode>[];
        _collectSemantics(rootSem, allNodes);
        final ids = allNodes.map((n) => n.identifier).toSet();
        expect(ids, contains('parent.vp'));
        expect(ids, contains('override.ceo'));
      } finally {
        handle.dispose();
      }
    });

    test('MzHierarchyStyle.copyWith supports sentinel null clearing', () {
      const styled = MzHierarchyStyle(backgroundColor: Color(0xFF112233));
      expect(styled.backgroundColor, const Color(0xFF112233));

      // Omitting backgroundColor preserves it.
      final preserved = styled.copyWith(edgeStrokeWidth: 2.5);
      expect(preserved.backgroundColor, const Color(0xFF112233));
      expect(preserved.edgeStrokeWidth, 2.5);

      // Explicitly passing null clears backgroundColor.
      final cleared = styled.copyWith(backgroundColor: null);
      expect(cleared.backgroundColor, isNull);
      expect(cleared, isNot(equals(styled)));
    });

    testWidgets('controller/focusNode swaps and rapid unmounts leak zero '
        'objects', (tester) async {
      final externalA = MzHierarchyController();
      final externalB = MzHierarchyController();
      final focusA = FocusNode();
      addTearDown(() {
        externalA.dispose();
        externalB.dispose();
        focusA.dispose();
      });

      Widget buildView({
        MzHierarchyController? controller,
        FocusNode? focusNode,
        MzHierarchyOrientation orientation = MzHierarchyOrientation.topDown,
      }) => Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 700,
          height: 500,
          child: MzHierarchyView<(String, String?)>(
            items: const <(String, String?)>[
              ('r', null),
              ('c1', 'r'),
              ('c2', 'r'),
            ],
            controller: controller,
            focusNode: focusNode,
            orientation: orientation,
            keyOf: (e) => e.$1,
            parentKeyOf: (e) => e.$2,
            nodeBuilder: (ctx, e, info) => Text(e.$1),
          ),
        ),
      );

      // Internal controller -> externalA -> externalB -> internal -> unmounted.
      await tester.pumpWidget(buildView());
      await tester.pumpWidget(
        buildView(controller: externalA, focusNode: focusA),
      );
      unawaited(
        externalA.fitToScreen(duration: const Duration(milliseconds: 200)),
      );
      await tester.pump(const Duration(milliseconds: 40));

      await tester.pumpWidget(
        buildView(
          controller: externalB,
          orientation: MzHierarchyOrientation.leftRight,
        ),
      );
      unawaited(
        externalB.centerOn('c2', duration: const Duration(milliseconds: 200)),
      );
      await tester.pump(const Duration(milliseconds: 40));

      await tester.pumpWidget(buildView());
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  });
}

String? _overrideNodeOnly(MzHierarchySemanticsTarget target) =>
    switch (target) {
      MzHierarchyNodeTarget(:final nodeKey) => 'override.$nodeKey',
      _ => null,
    };
