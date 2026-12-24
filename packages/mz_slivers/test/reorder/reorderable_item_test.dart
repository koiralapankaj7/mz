// Consolidated reorder tests: reorderable_item_test.dart.

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/reorder/drag_engine.dart';
import 'package:mz_slivers/src/reorder/reorderable_item.dart';
import 'package:mz_slivers/src/widgets/sliver.dart';

import '../support/item_moves.dart';
import '../support/test_host.dart';
import '../support/test_pinned_section_list_view.dart';
import '../support/test_rows.dart';
import '../support/test_widgets.dart';

void main() {
  group('reorderable item', _runSection0);
  group('reorderable item config', _runSection1);
  group('keyboard reorder', _runSection2);
  group('drop semantics', _runSection3);
  group('drag announcements', _runSection4);
  group('reorderable item edge branches', _runSection5);
}

// ---- reorderable item (from reorderable_item_test.dart) ----

List<SemanticsNode> _actionableNodes(WidgetTester tester) {
  // `rootPipelineOwner.semanticsOwner` is `null` in Flutter's test binding
  // (only the test's child pipeline owner has one). The legacy
  // `tester.binding.pipelineOwner` still resolves to that child, so it
  // remains the canonical access path in tests.
  // ignore: deprecated_member_use
  final root = tester.binding.pipelineOwner.semanticsOwner!.rootSemanticsNode!;
  final out = <SemanticsNode>[];
  void visit(SemanticsNode n) {
    final ids = n.getSemanticsData().customSemanticsActionIds ?? const <int>[];
    if (ids.isNotEmpty) out.add(n);
    n.visitChildren((c) {
      visit(c);
      return true;
    });
  }

  visit(root);
  return out;
}

/// Recursively checks whether [node] or any descendant has a semantic
/// label containing [needle].
bool _subtreeContainsLabel(SemanticsNode node, String needle) {
  if (node.getSemanticsData().label.contains(needle)) return true;
  var hit = false;
  node.visitChildren((c) {
    if (hit) return false;
    if (_subtreeContainsLabel(c, needle)) {
      hit = true;
      return false;
    }
    return true;
  });
  return hit;
}

/// Wraps `MzPinnedSectionListView` with a [StatefulBuilder] that exposes
/// a `setReorder` callback. Used by tests that want to toggle the
/// `reorder:` parameter without reconstructing the outer widget tree
/// (which would naturally remount the inner item State).
class _ReorderToggleHost extends StatefulWidget {
  const _ReorderToggleHost({required this.initialReorder, required this.items});
  final MzReorderConfig? initialReorder;
  final List<TestRow> items;
  @override
  State<_ReorderToggleHost> createState() => _ReorderToggleHostState();
}

class _ReorderToggleHostState extends State<_ReorderToggleHost> {
  late MzReorderConfig? _reorder;
  @override
  void initState() {
    super.initState();
    _reorder = widget.initialReorder;
  }

  void setReorder(MzReorderConfig? next) => setState(() => _reorder = next);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: viewportWidth,
          height: viewportHeight,
          child: MzPinnedSectionListView(
            items: widget.items,
            reorder: _reorder,
          ),
        ),
      ),
    );
  }
}

void _runSection0() {
  group('MzReorderableItem wrapper shape', () {
    testWidgets('a row carries its move actions on its own node, with no '
        'node added for them', (tester) async {
      final handle = tester.ensureSemantics();
      Widget host(MzReorderConfig? reorder) => MaterialApp(
        home: CustomScrollView(
          slivers: [
            MzSliver(
              delegate: testIndexed(
                itemCount: 3,
                idAt: (i) => 'r$i',
                extentAt: (_) => 40,
                itemBuilder: (_, i) => Text('r$i'),
              ),
              reorder: reorder,
            ),
          ],
        ),
      );
      // The row's node (its semantic index, its label) and how deep it
      // sits: the same with reorder on or off.
      (int depth, int actions) row() {
        final node = tester.getSemantics(find.text('r1'));
        var depth = 0;
        for (var parent = node.parent; parent != null; parent = parent.parent) {
          depth++;
        }
        return (
          depth,
          node.getSemanticsData().customSemanticsActionIds?.length ?? 0,
        );
      }

      await tester.pumpWidget(
        host(MzReorderConfig(enabled: false, onReorder: (_) {})),
      );
      final (depth, actions) = row();
      expect(actions, 0);
      await tester.pumpWidget(host(MzReorderConfig(onReorder: (_) {})));
      expect(row(), (depth, 4));
      await tester.pumpWidget(
        host(MzReorderConfig(onReorder: (_) {}, canDrag: (_) => false)),
      );
      expect(row(), (depth, 0));
      handle.dispose();
    });

    testWidgets('pickupOf tells how a press moves an item', (tester) async {
      final pickups = <String, MzItemPickup?>{};
      Widget host(MzReorderConfig? reorder) => MaterialApp(
        home: CustomScrollView(
          slivers: [
            MzSliver(
              delegate: testIndexed(
                itemCount: 2,
                idAt: (i) => 'r$i',
                extentAt: (_) => 40,
                itemBuilder: (context, i) => Listener(
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: (event) => pickups['r$i'] =
                      MzReorderableItemInfo.pickupOf(context, event),
                  child: Row(
                    children: [
                      SizedBox(width: 60, height: 40, child: Text('r$i')),
                      MzDragHandle(
                        child: SizedBox(width: 60, child: Text('drag $i')),
                      ),
                      MzDragHandle.longPress(
                        child: SizedBox(width: 60, child: Text('hold $i')),
                      ),
                    ],
                  ),
                ),
              ),
              reorder: reorder,
            ),
          ],
        ),
      );
      // How a press on the row, on its handle and on its handle that waits for
      // a long press picks up each of the two rows.
      Future<List<List<MzItemPickup?>>> presses(
        MzReorderConfig? reorder, [
        PointerDeviceKind kind = PointerDeviceKind.touch,
      ]) async {
        await tester.pumpWidget(host(reorder));
        final result = <List<MzItemPickup?>>[];
        for (final i in [0, 1]) {
          final row = <MzItemPickup?>[];
          for (final part in ['r$i', 'drag $i', 'hold $i']) {
            pickups.clear();
            final gesture = await tester.startGesture(
              tester.getCenter(find.text(part)),
              kind: kind,
            );
            row.add(pickups['r$i']);
            await gesture.up();
            await tester.pumpAndSettle();
          }
          result.add(row);
        }
        return result;
      }

      const drag = MzItemPickup.drag;
      const hold = MzItemPickup.longPress;
      const nothing = [null, null, null];
      for (final kind in [PointerDeviceKind.touch, PointerDeviceKind.stylus]) {
        expect(
          await presses(
            MzReorderConfig(onReorder: (_) {}, longPressEnabled: true),
            kind,
          ),
          [
            [hold, drag, hold],
            [hold, drag, hold],
          ],
        );
      }
      expect(
        await presses(
          MzReorderConfig(
            onReorder: (_) {},
            longPressEnabled: true,
            canDrag: (index) => index == 1,
          ),
        ),
        [
          nothing,
          [hold, drag, hold],
        ],
      );
      expect(
        await presses(
          MzReorderConfig(onReorder: (_) {}, longPressEnabled: false),
        ),
        [
          [null, drag, hold],
          [null, drag, hold],
        ],
      );
      expect(
        await presses(
          MzReorderConfig(
            onReorder: (_) {},
            longPressEnabled: true,
            enabled: false,
          ),
        ),
        [nothing, nothing],
      );
      expect(await presses(null), [nothing, nothing]);
    });

    testWidgets('MzReorderableItemInfo is a value', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: CustomScrollView(
            slivers: [
              MzSliver(
                delegate: testIndexed(
                  itemCount: 2,
                  idAt: (i) => 'r$i',
                  extentAt: (_) => 40,
                  itemBuilder: (_, i) => Text('r$i'),
                ),
                reorder: MzReorderConfig(onReorder: (_) {}),
              ),
            ],
          ),
        ),
      );
      final element = tester.element(find.text('r1'));
      final first = MzReorderableItemInfo.of(element);
      final second = MzReorderableItemInfo.of(element);
      expect(first, second);
      expect(first.hashCode, second.hashCode);
      expect(first.index, 1);
      expect(first.toString(), contains('index: 1'));
    });

    testWidgets(
      'toggling reorder on/off in-place does NOT remount child State',
      (tester) async {
        var inits = 0;
        final items = [
          TestRow.item(
            id: 'i0',
            extent: 40,
            builder: (_) => CountInitsCell(onInit: () => inits++),
          ),
        ];
        await tester.pumpWidget(
          _ReorderToggleHost(
            initialReorder: MzReorderConfig(onReorder: (_) {}),
            items: items,
          ),
        );
        await tester.pump();
        expect(inits, 1);

        final state = tester.state<_ReorderToggleHostState>(
          find.byType(_ReorderToggleHost),
        );

        // Reorder OFF through a disabled config: the wrapper stays in the
        // tree (stable shape).
        // ignore: cascade_invocations
        state.setReorder(MzReorderConfig(enabled: false, onReorder: (_) {}));
        await tester.pump();
        expect(inits, 1);

        // Reorder back ON.
        state.setReorder(MzReorderConfig(onReorder: (_) {}));
        await tester.pump();
        expect(inits, 1);
      },
    );

    testWidgets(
      'reorder off keeps user widget passed through (no Listener wrap)',
      (tester) async {
        const childKey = Key('user-widget');
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: viewportWidth,
                height: viewportHeight,
                child: MzPinnedSectionListView(
                  items: [
                    TestRow.item(
                      id: 'i0',
                      extent: 40,
                      builder: (_) => const SizedBox(key: childKey, height: 40),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        // User widget mounts unchanged.
        expect(find.byKey(childKey), findsOneWidget);
      },
    );
  });

  group('Semantic actions', () {
    testWidgets('reorder disabled — items expose no custom Move actions', (
      tester,
    ) async {
      final semanticsHandle = tester.ensureSemantics();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: viewportWidth,
              height: viewportHeight,
              child: MzPinnedSectionListView(
                items: [
                  for (var i = 0; i < 3; i++)
                    TestRow.item(
                      id: 'i$i',
                      extent: 40,
                      builder: (_) => TestFixedItem(label: 'i$i'),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(_actionableNodes(tester), isEmpty);
      semanticsHandle.dispose();
    });

    testWidgets('reorder enabled — items expose Move-style custom actions', (
      tester,
    ) async {
      final semanticsHandle = tester.ensureSemantics();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: viewportWidth,
              height: viewportHeight,
              child: MzPinnedSectionListView(
                reorder: MzReorderConfig(onReorder: (_) {}),
                items: [
                  for (var i = 0; i < 5; i++)
                    TestRow.item(
                      id: 'i$i',
                      extent: 40,
                      builder: (_) => TestFixedItem(label: 'i$i'),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // At least one action node should exist with at least one
      // Move-style label registered.
      final nodes = _actionableNodes(tester);
      expect(nodes, isNotEmpty);
      final allLabels = <String>{};
      for (final n in nodes) {
        for (final id
            in n.getSemanticsData().customSemanticsActionIds ?? const <int>[]) {
          final l = CustomSemanticsAction.getAction(id)?.label;
          if (l != null) allLabels.add(l);
        }
      }
      // The plumbing wires all four labels via WidgetsLocalizations.
      expect(allLabels, contains('Move up'));
      expect(allLabels, contains('Move to the start'));
      semanticsHandle.dispose();
    });

    testWidgets(
      'invoking a Move action through the semantic owner fires onReorder',
      (tester) async {
        final semanticsHandle = tester.ensureSemantics();

        final calls = <(int, int)>[];
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: viewportWidth,
                height: viewportHeight,
                child: MzPinnedSectionListView(
                  reorder: MzReorderConfig(
                    onReorder: itemMoves((f, t) => calls.add((f, t))),
                  ),
                  items: [
                    for (var i = 0; i < 5; i++)
                      TestRow.item(
                        id: 'i$i',
                        extent: 40,
                        builder: (_) => TestFixedItem(label: 'i$i'),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        // Locate the first node carrying a Move-up action and invoke it.
        final nodes = _actionableNodes(tester);
        SemanticsNode? target;
        int? actionId;
        for (final n in nodes) {
          for (final id
              in n.getSemanticsData().customSemanticsActionIds ??
                  const <int>[]) {
            if (CustomSemanticsAction.getAction(id)?.label == 'Move up') {
              target = n;
              actionId = id;
              break;
            }
          }
          if (target != null) break;
        }
        expect(
          target,
          isNotNull,
          reason: 'expected at least one Move-up action',
        );
        // ignore: deprecated_member_use, no other way in this Flutter version
        tester.binding.pipelineOwner.semanticsOwner!.performAction(
          target!.id,
          SemanticsAction.customAction,
          actionId,
        );
        expect(
          calls,
          hasLength(1),
          reason: 'invoking Move-up must fire onReorder once',
        );
        final (from, to) = calls.single;
        expect(to, from - 1);
        semanticsHandle.dispose();
      },
    );

    for (final (label, from, to) in [
      ('Move to the end', 2, 59),
      ('Move to the start', 57, 0),
    ]) {
      testWidgets('$label scrolls to the moved row, which keeps the focus', (
        tester,
      ) async {
        final semanticsHandle = tester.ensureSemantics();
        final items = [for (var i = 0; i < 60; i++) 'i$i'];
        final nodes = {for (final id in items) id: FocusNode(debugLabel: id)};
        addTearDown(() {
          for (final node in nodes.values) {
            node.dispose();
          }
        });
        final controller = ScrollController(
          initialScrollOffset: from > 10 ? from * 40.0 - 100 : 0,
        );
        addTearDown(controller.dispose);
        late StateSetter setState;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: viewportWidth,
                height: 400,
                child: StatefulBuilder(
                  builder: (context, set) {
                    setState = set;
                    return MzPinnedSectionListView(
                      controller: controller,
                      cacheExtent: 0,
                      reorder: MzReorderConfig(
                        onReorder: itemMoves(
                          (f, t) => setState(
                            () => items.insert(t, items.removeAt(f)),
                          ),
                        ),
                      ),
                      items: [
                        for (final id in items)
                          TestRow.item(
                            id: id,
                            extent: 40,
                            builder: (_) => Focus(
                              focusNode: nodes[id],
                              child: TestFixedItem(label: id),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final id = 'i$from';
        expect(find.text(id), findsOneWidget);
        nodes[id]!.requestFocus();
        await tester.pump();
        final target = _actionableNodes(tester)
            .firstWhere((n) => _subtreeContainsLabel(n, id));
        final action = target
            .getSemanticsData()
            .customSemanticsActionIds!
            .firstWhere(
              (a) => CustomSemanticsAction.getAction(a)!.label == label,
            );
        // ignore: deprecated_member_use, no other way in this Flutter version
        tester.binding.pipelineOwner.semanticsOwner!.performAction(
          target.id,
          SemanticsAction.customAction,
          action,
        );
        await tester.pump();
        expect(items.indexOf(id), to);
        final shown = find.text(id);
        expect(shown, findsOneWidget);
        final rect = tester.getRect(shown);
        expect(rect.top, greaterThanOrEqualTo(0));
        expect(rect.bottom, lessThanOrEqualTo(400));
        expect(nodes[id]!.hasPrimaryFocus, isTrue);
        await tester.pumpAndSettle();
        expect(nodes[id]!.hasPrimaryFocus, isTrue);
        semanticsHandle.dispose();
      });
    }

    testWidgets('a lone section header carries no move actions', (
      tester,
    ) async {
      final semanticsHandle = tester.ensureSemantics();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: viewportWidth,
              height: viewportHeight,
              child: MzPinnedSectionListView(
                reorder: MzReorderConfig(onReorder: (_) {}),
                items: [
                  TestRow.header(
                    id: 'h',
                    builder: (_) => const TestHeader(label: 'HEADERTOKEN'),
                  ),
                  for (var i = 0; i < 3; i++)
                    TestRow.item(
                      id: 'i$i',
                      extent: 40,
                      builder: (_) => TestFixedItem(label: 'i$i'),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      final nodes = _actionableNodes(tester);
      for (final n in nodes) {
        expect(
          _subtreeContainsLabel(n, 'HEADERTOKEN'),
          isFalse,
          reason: 'no other section to move past',
        );
      }
      semanticsHandle.dispose();
    });

    testWidgets('Move actions are offered only for moves canDropTo accepts', (
      tester,
    ) async {
      final semanticsHandle = tester.ensureSemantics();
      final calls = <(int, int)>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: viewportWidth,
              height: viewportHeight,
              child: MzPinnedSectionListView(
                reorder: MzReorderConfig(
                  onReorder: itemMoves((f, t) => calls.add((f, t))),
                  // No move lands at items 0 and 1.
                  canDropTo: (drop) => drop.toIndex >= 2,
                ),
                items: [
                  for (var i = 0; i < 5; i++)
                    TestRow.item(
                      id: 'i$i',
                      extent: 40,
                      builder: (_) => TestFixedItem(label: 'ITEM$i'),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      Set<String> labelsOf(String item) {
        final node = _actionableNodes(tester)
            .firstWhere((n) => _subtreeContainsLabel(n, item));
        return {
          for (final id
              in node.getSemanticsData().customSemanticsActionIds ??
                  const <int>[])
            CustomSemanticsAction.getAction(id)!.label!,
        };
      }

      expect(labelsOf('ITEM2'), {'Move down', 'Move to the end'});
      expect(labelsOf('ITEM3'), {'Move up', 'Move down', 'Move to the end'});
      semanticsHandle.dispose();
    });

    // Rows kept in their section (by canDropTo, as a grouped list keeps
    // them): "Move to the start/end" aim at the section's ends, and with
    // rangeOf at the range's ends (a tree row's siblings).
    Future<void Function(String item, String label)> pumpSections(
      WidgetTester tester,
      List<List<String>> sections, {
      MzReorderRangeResolver? rangeOf,
    }) async {
      late StateSetter setState;
      final sectionOf = <int, int>{};
      final headerOf = <int, int>{};
      List<TestRow> items() {
        final out = <TestRow>[];
        sectionOf.clear();
        for (var s = 0; s < sections.length; s++) {
          headerOf[s] = out.length;
          out.add(
            TestRow.header(
              id: 'h$s',
              builder: (_) => TestHeader(label: 'H$s'),
            ),
          );
          for (final id in sections[s]) {
            sectionOf[out.length] = s;
            out.add(
              TestRow.item(
                id: id,
                extent: 30,
                parent: 'h$s',
                builder: (_) => TestFixedItem(label: id),
              ),
            );
          }
        }
        return out;
      }

      int section(int item) => sectionOf[item] ?? -1;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: viewportWidth,
              height: 2000,
              child: StatefulBuilder(
                builder: (context, set) {
                  setState = set;
                  final flat = items();
                  return MzPinnedSectionListView(
                    reorder: MzReorderConfig(
                      canDrag: (index) => flat[index].kind == TestRowKind.item,
                      canDropTo: (drop) =>
                          drop.sectionIndex ==
                          headerOf[section(drop.fromIndex)],
                      rangeOf: rangeOf,
                      onReorder: itemMoves(
                        (f, t) => setState(() {
                          final s = section(f);
                          final list = sections[s];
                          final start = flat.indexWhere(
                            (item) => item.id == list.first,
                          );
                          list.insert(t - start, list.removeAt(f - start));
                        }),
                      ),
                    ),
                    items: flat,
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      void act(String item, String label) {
        final target = _actionableNodes(tester)
            .firstWhere((n) => _subtreeContainsLabel(n, 'ITEM$item'));
        final action = target
            .getSemanticsData()
            .customSemanticsActionIds!
            .firstWhere(
              (a) => CustomSemanticsAction.getAction(a)!.label == label,
            );
        // ignore: deprecated_member_use, no other way in this Flutter version
        tester.binding.pipelineOwner.semanticsOwner!.performAction(
          target.id,
          SemanticsAction.customAction,
          action,
        );
      }

      return act;
    }

    Set<String> labelsOf(WidgetTester tester, String item) {
      final node = _actionableNodes(tester)
          .firstWhere((n) => _subtreeContainsLabel(n, 'ITEM$item'));
      return {
        for (final id
            in node.getSemanticsData().customSemanticsActionIds ??
                const <int>[])
          CustomSemanticsAction.getAction(id)!.label!,
      };
    }

    testWidgets("a row kept in a middle section moves to its section's "
        'start and end', (tester) async {
      final semanticsHandle = tester.ensureSemantics();
      final sections = [
        ['a0', 'a1', 'a2'],
        ['b0', 'b1', 'b2', 'b3'],
        ['c0', 'c1', 'c2'],
      ];
      final act = await pumpSections(tester, [
        for (final s in sections) [for (final id in s) 'ITEM$id'],
      ]);
      const all = {
        'Move up',
        'Move down',
        'Move to the start',
        'Move to the end',
      };
      expect(labelsOf(tester, 'b1'), all);
      expect(labelsOf(tester, 'a1'), all);
      expect(labelsOf(tester, 'c1'), all);
      expect(labelsOf(tester, 'b0'), {'Move down', 'Move to the end'});
      expect(labelsOf(tester, 'b3'), {'Move up', 'Move to the start'});
      act('b2', 'Move to the start');
      await tester.pumpAndSettle();
      expect(labelsOf(tester, 'b2'), {'Move down', 'Move to the end'});
      act('b2', 'Move to the end');
      await tester.pumpAndSettle();
      expect(labelsOf(tester, 'b2'), {'Move up', 'Move to the start'});
      semanticsHandle.dispose();
    });

    testWidgets('rangeOf sets the ends a row moves to', (tester) async {
      final semanticsHandle = tester.ensureSemantics();
      // One section: its header at item 0, r0 to r5 at items 1 to 6; the
      // rows at items 2 to 4 (r1 to r3) move only among themselves.
      final act = await pumpSections(tester, [
        [for (var i = 0; i < 6; i++) 'ITEMr$i'],
      ], rangeOf: (index) => index >= 2 && index <= 4 ? (2, 5) : null);
      expect(labelsOf(tester, 'r1'), {'Move down', 'Move to the end'});
      expect(labelsOf(tester, 'r2'), {
        'Move up',
        'Move down',
        'Move to the start',
        'Move to the end',
      });
      // Without a range: the list's ends.
      expect(labelsOf(tester, 'r0'), {'Move down', 'Move to the end'});
      act('r2', 'Move to the end');
      await tester.pumpAndSettle();
      // r2 went to item 4 (the range's last), not the list's last (6).
      expect(labelsOf(tester, 'r2'), {'Move up', 'Move to the start'});
      expect(labelsOf(tester, 'r3'), {
        'Move up',
        'Move down',
        'Move to the start',
        'Move to the end',
      });
      semanticsHandle.dispose();
    });

    testWidgets('canDrag false on every item suppresses all actions', (
      tester,
    ) async {
      final semanticsHandle = tester.ensureSemantics();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: viewportWidth,
              height: viewportHeight,
              child: MzPinnedSectionListView(
                reorder: MzReorderConfig(
                  onReorder: (_) {},
                  canDrag: (_) => false,
                ),
                items: [
                  for (var i = 0; i < 3; i++)
                    TestRow.item(
                      id: 'i$i',
                      extent: 40,
                      builder: (_) => TestFixedItem(label: 'i$i'),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(_actionableNodes(tester), isEmpty);
      semanticsHandle.dispose();
    });
  });

  // =========================================================================
  // MzDragProxy — the floating overlay widget rendered under the finger.
  // =========================================================================

  group('MzDragProxy', () {
    testWidgets(
      'inherits DefaultTextStyle / IconTheme from the source item context',
      (tester) async {
        // We wrap the list in a Theme + DefaultTextStyle so an item
        // built INSIDE the list inherits those values. When the user
        // picks up the item, the proxy renders the item's captured
        // child in the overlay — which lives ABOVE these inherited
        // wrappers. The proxy uses `InheritedTheme.captureAll` so the
        // captured child still resolves the same Theme / DefaultTextStyle.
        // Verify by reading TextStyle inside the proxy.
        const sourceTextColor = Color(0xFFAA0000);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: viewportWidth,
                height: viewportHeight,
                child: DefaultTextStyle(
                  style: const TextStyle(color: sourceTextColor),
                  child: MzPinnedSectionListView(
                    reorder: MzReorderConfig(
                      onReorder: (_) {},
                      // Original mode keeps the source widget visible —
                      // makes it easy to find the proxy's captured copy
                      // (there will be two Text widgets with the same
                      // label).
                      dragSourceMode: MzDragSourceMode.original,
                    ),
                    items: [
                      for (var i = 0; i < 3; i++)
                        TestRow.item(
                          id: 'i$i',
                          extent: 60,
                          builder: (_) => SizedBox(
                            key: ValueKey('cell:i$i'),
                            height: 60,
                            child: Text('label:i$i'),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        final source = tester.getCenter(find.byKey(const ValueKey('cell:i0')));
        final gesture = await tester.startGesture(source);
        await tester.pump(const Duration(milliseconds: 600));
        await gesture.moveBy(const Offset(0, 30));
        await tester.pump(const Duration(milliseconds: 16));

        // Two 'label:i0' texts now: the original (still painted in
        // original mode) and the proxy.
        final textWidgets = tester.widgetList<Text>(find.text('label:i0'));
        expect(
          textWidgets.length,
          greaterThanOrEqualTo(2),
          reason: 'proxy renders a captured copy of the source child',
        );
        // Every captured Text inherits the same DefaultTextStyle.
        for (final textWidget in textWidgets) {
          // Walk up from each Text's element to its inherited
          // DefaultTextStyle and confirm it resolves to our colour.
          final element = tester.elementList(find.byWidget(textWidget)).first;
          final style = DefaultTextStyle.of(element).style;
          expect(
            style.color,
            sourceTextColor,
            reason: "proxy must see the source item's DefaultTextStyle",
          );
        }

        await gesture.up();
        await tester.pumpAndSettle();
      },
    );

    // The proxy keeps the size its row had when it was picked up: its
    // content keeps the text scale it had then too, the row's own (a
    // MediaQuery nearer the list than the overlay's), so a text scale
    // change during the drag cannot overflow it.
    for (final nearList in [false, true]) {
      testWidgets('shows the text scale its row had at pick-up '
          '(${nearList ? 'a scale around the list' : 'the app scale changes '
                    'during the drag'})', (tester) async {
        final scale = ValueNotifier<double>(1.5);
        addTearDown(scale.dispose);
        Widget scaled(Widget child) => ValueListenableBuilder<double>(
          valueListenable: scale,
          builder: (context, value, _) => MediaQuery(
            data: (MediaQuery.maybeOf(context) ?? const MediaQueryData())
                .copyWith(textScaler: TextScaler.linear(value)),
            child: child,
          ),
        );
        final list = MzSliver(
          delegate: testIndexed(
            itemCount: 5,
            idAt: (i) => 'r$i',
            extentAt: (_) => 56,
            itemBuilder: (_, i) => Text('r$i'),
          ),
          reorder: MzReorderConfig(onReorder: (_) {}),
        );
        final scrollView = CustomScrollView(slivers: [list]);
        await tester.pumpWidget(
          nearList
              ? MaterialApp(home: Scaffold(body: scaled(scrollView)))
              : scaled(MaterialApp(home: Scaffold(body: scrollView))),
        );
        final gesture = await tester.startGesture(
          tester.getCenter(find.text('r1')),
        );
        await tester.pump(const Duration(milliseconds: 600));
        await gesture.moveBy(const Offset(0, 80));
        await tester.pump();
        TextScaler proxyScaler() => tester
            .widget<RichText>(
              find.descendant(
                of: find.byType(MzDragProxy),
                matching: find.byType(RichText),
              ),
            )
            .textScaler;
        expect(proxyScaler(), const TextScaler.linear(1.5));
        scale.value = 3;
        await tester.pump();
        await gesture.moveBy(const Offset(0, 10));
        await tester.pump();
        expect(proxyScaler(), const TextScaler.linear(1.5));
        await gesture.up();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          tester.widget<RichText>(find.byType(RichText).first).textScaler,
          const TextScaler.linear(3),
        );
      });
    }
  });
}

// ---- reorderable item config (from reorderable_item_config_test.dart) ----

int _rowBuilds = 0;

/// Five rows; a test keeps one instance across rebuilds.
MzSliverChildDelegate _data({bool handles = false}) => testRows([
  for (var i = 0; i < 5; i++)
    TestRow.item(
      id: 'i$i',
      extent: 60,
      builder: (_) {
        _rowBuilds++;
        return SizedBox(
          height: 60,
          child: Row(
            children: [
              if (handles)
                const MzDragHandle(child: SizedBox(width: 24, height: 24)),
              Text('i$i'),
            ],
          ),
        );
      },
    ),
]);

Widget _s1Host(
  MzSliverChildDelegate data,
  MzReorderConfig config, {
  GlobalKey<MzSliverState>? controller,
}) => testHost([
  MzSliver(delegate: data, reorder: config, key: controller),
], scaffold: true);

/// The number of custom semantics actions on the row showing [label].
int _moveActions(WidgetTester tester, String label) =>
    tester
        .getSemantics(find.text(label))
        .getSemanticsData()
        .customSemanticsActionIds
        ?.length ??
    0;

/// Long-presses the row showing [label] and moves it a little; returns
/// whether that started a drag.
Future<bool> _longPressDrags(
  WidgetTester tester,
  GlobalKey<MzSliverState> controller,
  String label,
) async {
  final gesture = await tester.startGesture(tester.getCenter(find.text(label)));
  await tester.pump(const Duration(milliseconds: 600));
  await gesture.moveBy(const Offset(0, 20));
  await tester.pump();
  final dragging = controller.currentState!.isDragging;
  await gesture.up();
  await tester.pumpAndSettle();
  return dragging;
}

void _runSection1() {
  testWidgets('longPressEnabled reaches the mounted items', (tester) async {
    final data = _data();
    final controller = GlobalKey<MzSliverState>();
    MzReorderConfig config({required bool longPress}) =>
        MzReorderConfig(longPressEnabled: longPress, onReorder: (_) {});
    await tester.pumpWidget(
      _s1Host(data, config(longPress: true), controller: controller),
    );
    final builds = _rowBuilds;

    await tester.pumpWidget(
      _s1Host(data, config(longPress: false), controller: controller),
    );
    // The items' wrappers rebuilt; their rows did not.
    expect(_rowBuilds, builds);
    expect(await _longPressDrags(tester, controller, 'i1'), isFalse);

    await tester.pumpWidget(
      _s1Host(data, config(longPress: true), controller: controller),
    );
    expect(await _longPressDrags(tester, controller, 'i1'), isTrue);
  });

  testWidgets('canDrag reaches the move actions and the long press', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final data = _data();
    final controller = GlobalKey<MzSliverState>();
    MzReorderConfig config(MzReorderDragPredicate? canDrag) =>
        MzReorderConfig(canDrag: canDrag, onReorder: (_) {});
    await tester.pumpWidget(
      _s1Host(data, config(null), controller: controller),
    );
    expect(_moveActions(tester, 'i1'), 4);

    await tester.pumpWidget(
      _s1Host(data, config((_) => false), controller: controller),
    );
    for (var i = 0; i < 5; i++) {
      expect(_moveActions(tester, 'i$i'), 0, reason: 'i$i');
    }
    expect(await _longPressDrags(tester, controller, 'i1'), isFalse);

    // Row 0 locked: the first draggable row is now row 1, which can only
    // move down; row 2 keeps all four actions (its start is row 1).
    await tester.pumpWidget(
      _s1Host(data, config((index) => index != 0), controller: controller),
    );
    expect(_moveActions(tester, 'i0'), 0);
    expect(_moveActions(tester, 'i1'), 2);
    expect(_moveActions(tester, 'i2'), 4);
    handle.dispose();
  });

  testWidgets('canDrag reaches the items with new data every build', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final items = [
      for (var i = 0; i < 5; i++)
        TestRow.item(
          id: 'i$i',
          extent: 60,
          builder: (_) => SizedBox(height: 60, child: Text('i$i')),
        ),
    ];
    final controller = GlobalKey<MzSliverState>();
    for (final reuse in [false, true]) {
      // With revisions, the list keeps the mounted items' widgets.
      MzSliverChildDelegate data() =>
          testRows(items, revisionAt: reuse ? (_) => 0 : null);
      MzReorderConfig config({required bool draggable}) =>
          MzReorderConfig(canDrag: (_) => draggable, onReorder: (_) {});
      await tester.pumpWidget(
        _s1Host(data(), config(draggable: true), controller: controller),
      );
      expect(_moveActions(tester, 'i1'), 4, reason: 'reuse: $reuse');
      // In the frame of the new data and configuration.
      await tester.pumpWidget(
        _s1Host(data(), config(draggable: false), controller: controller),
      );
      expect(_moveActions(tester, 'i1'), 0, reason: 'reuse: $reuse');
      expect(await _longPressDrags(tester, controller, 'i1'), isFalse);
    }
    handle.dispose();
  });

  testWidgets('canDropTo reaches the move actions', (tester) async {
    final handle = tester.ensureSemantics();
    final data = _data();
    final controller = GlobalKey<MzSliverState>();
    MzReorderConfig config(MzReorderDropPredicate? canDropTo) =>
        MzReorderConfig(canDropTo: canDropTo, onReorder: (_) {});
    await tester.pumpWidget(
      _s1Host(data, config(null), controller: controller),
    );
    expect(_moveActions(tester, 'i1'), 4);
    // Nothing may land at the top: "up" and "to the start" go.
    await tester.pumpWidget(
      _s1Host(
        data,
        config((drop) => drop.toIndex != 0),
        controller: controller,
      ),
    );
    expect(_moveActions(tester, 'i1'), 2);
    handle.dispose();
  });

  testWidgets('semanticActionsOnChild hands the move actions to the child', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final moves = <(int, int)>[];
    final seen = <String, Map<CustomSemanticsAction, VoidCallback>?>{};
    final data = testRows([
      for (var i = 0; i < 3; i++)
        TestRow.item(
          id: 'c$i',
          extent: 60,
          builder: (context) => ValueListenableBuilder(
            valueListenable: MzReorderSemanticActions.maybeOf(context)!,
            builder: (context, actions, _) => Semantics(
              container: true,
              label: 'c$i',
              customSemanticsActions: seen['c$i'] = actions,
              child: const SizedBox(height: 60),
            ),
          ),
        ),
    ]);
    final controller = GlobalKey<MzSliverState>();
    await tester.pumpWidget(
      _s1Host(
        data,
        MzReorderConfig(
          semanticActionsOnChild: true,
          onReorder: itemMoves((from, to) => moves.add((from, to))),
        ),
        controller: controller,
      ),
    );
    expect(seen['c1']!.keys.map((a) => a.label), contains('Move down'));
    // The child's node carries them: no node of the item's own above it.
    final node = tester.getSemantics(find.bySemanticsLabel('c1'));
    expect(node.getSemanticsData().customSemanticsActionIds, hasLength(4));
    expect(node.parent!.getSemanticsData().customSemanticsActionIds, isEmpty);
    final down = node.getSemanticsData().customSemanticsActionIds!.firstWhere(
      (id) => CustomSemanticsAction.getAction(id)?.label == 'Move down',
    );
    node.owner!.performAction(node.id, SemanticsAction.customAction, down);
    await tester.pumpAndSettle();
    expect(moves, hasLength(1));
    expect(moves.single.$1, 1);
    handle.dispose();
  });

  testWidgets('a displaceAnimationDuration changed mid-drag applies to the '
      'next drag', (tester) async {
    final data = _data();
    final controller = GlobalKey<MzSliverState>();
    MzReorderConfig config(Duration duration) => MzReorderConfig(
      motion: MzReorderMotion(displaceAnimationDuration: duration),
      onReorder: (_) {},
    );
    const first = Duration(milliseconds: 200);
    const second = Duration(milliseconds: 450);
    await tester.pumpWidget(
      _s1Host(data, config(first), controller: controller),
    );
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('i1')),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.moveBy(const Offset(0, 20));
    await tester.pump();
    expect(
      tester
          .widget<RawMzSliver>(find.byType(RawMzSliver))
          .reorderEngine!
          .displaceAnim!
          .duration,
      first,
    );
    await tester.pumpWidget(
      _s1Host(data, config(second), controller: controller),
    );
    // The drag in flight keeps its duration.
    expect(
      tester
          .widget<RawMzSliver>(find.byType(RawMzSliver))
          .reorderEngine!
          .displaceAnim!
          .duration,
      first,
    );
    await gesture.up();
    await tester.pumpAndSettle();

    expect(await _longPressDrags(tester, controller, 'i2'), isTrue);
    expect(
      tester
          .widget<RawMzSliver>(find.byType(RawMzSliver))
          .reorderEngine!
          .displaceAnim!
          .duration,
      second,
    );
  });

  // Wave 4 (W7): the list's state owns its reorder; a controller only
  // forwards to it. Disposing the controller detaches it, and the list
  // keeps reordering by its own configuration.

  testWidgets(
    'the move actions follow a configuration installed while semantics was '
    'off',
    (tester) async {
      final data = _data();
      final controller = GlobalKey<MzSliverState>();
      MzReorderConfig config(MzReorderDropPredicate? canDropTo) =>
          MzReorderConfig(canDropTo: canDropTo, onReorder: (_) {});
      await tester.pumpWidget(
        _s1Host(data, config(null), controller: controller),
      );
      // No screen reader: the items are not asked about new callbacks.
      final builds = _rowBuilds;
      await tester.pumpWidget(
        _s1Host(
          data,
          config((drop) => drop.toIndex != 0),
          controller: controller,
        ),
      );
      expect(_rowBuilds, builds);

      // Turning semantics on refreshes the move actions.
      final handle = tester.ensureSemantics();
      await tester.pump();
      expect(_moveActions(tester, 'i1'), 2);
      expect(_moveActions(tester, 'i2'), 3);
      await tester.pumpWidget(
        _s1Host(data, config(null), controller: controller),
      );
      expect(_moveActions(tester, 'i1'), 4);
      handle.dispose();
    },
    semanticsEnabled: false,
  );

  testWidgets(
    'semantics turned on while the tree builds gives the rows their move '
    'actions in that frame',
    (tester) async {
      final data = _data();
      final controller = GlobalKey<MzSliverState>();
      final list = _s1Host(
        data,
        MzReorderConfig(onReorder: (_) {}),
        controller: controller,
      );
      await tester.pumpWidget(Column(children: [Expanded(child: list)]));
      // A widget that turns semantics on as it mounts, beside the list,
      // which does not rebuild.
      await tester.pumpWidget(
        Column(
          children: [
            Expanded(child: list),
            const _EnsuresSemantics(),
          ],
        ),
      );
      expect(_moveActions(tester, 'i1'), 4);
      await tester.pumpWidget(Column(children: [Expanded(child: list)]));
    },
    semanticsEnabled: false,
  );
}

/// Holds a [SemanticsHandle] while it is mounted.
class _EnsuresSemantics extends StatefulWidget {
  const _EnsuresSemantics();

  @override
  State<_EnsuresSemantics> createState() => _EnsuresSemanticsState();
}

class _EnsuresSemanticsState extends State<_EnsuresSemantics> {
  late final SemanticsHandle _handle;

  @override
  void initState() {
    super.initState();
    _handle = SemanticsBinding.instance.ensureSemantics();
  }

  @override
  void dispose() {
    _handle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

// ---- keyboard reorder (from drag_engine_keyboard_test.dart) ----

Widget _row(String id) => Focus(
  debugLabel: id,
  child: Builder(
    builder: (context) => SizedBox(
      height: 50,
      width: 80,
      child: Text(id + (Focus.of(context).hasFocus ? '*' : '')),
    ),
  ),
);

/// A reorderable list of five rows that applies its moves, in a scroll view
/// along [direction].
class _Host extends StatefulWidget {
  const _Host({
    this.direction = AxisDirection.down,
    this.announce = false,
    this.rowBuilder = _row,
    this.canDropTo,
    this.canMoveTo,
  });

  final AxisDirection direction;
  final bool announce;
  final Widget Function(String id) rowBuilder;
  final MzReorderDropPredicate? canDropTo;
  final MzReorderMovePredicate? canMoveTo;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  final ids = ['r0', 'r1', 'r2', 'r3', 'r4'];
  final moves = <(int, int)>[];

  @override
  Widget build(BuildContext context) => MaterialApp(
    home: CustomScrollView(
      scrollDirection: axisDirectionToAxis(widget.direction),
      reverse: axisDirectionIsReversed(widget.direction),
      slivers: [
        MzSliver(
          delegate: testIndexed(
            itemCount: ids.length,
            idAt: (i) => ids[i],
            extentAt: (_) => 50,
            itemBuilder: (_, i) => widget.rowBuilder(ids[i]),
          ),
          reorder: MzReorderConfig(
            canDropTo: widget.canDropTo,
            canMoveTo: widget.canMoveTo,
            semanticAnnouncementBuilder: widget.announce
                ? MzReorderConfig.englishAnnouncements
                : null,
            onReorder: itemMoves(
              (from, to) => setState(() {
                moves.add((from, to));
                ids.insert(to, ids.removeAt(from));
              }),
            ),
          ),
        ),
      ],
    ),
  );
}

/// Focuses the row labelled [id].
Future<void> _focus(WidgetTester tester, String id) async {
  Focus.of(tester.element(find.text(id))).requestFocus();
  await tester.pump();
}

/// Presses [key] with Alt (and [shift]) held; returns whether a handler
/// took it.
Future<bool> _alt(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  bool shift = false,
}) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  final handled = await tester.sendKeyEvent(key);
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
  await tester.pumpAndSettle();
  return handled;
}

/// Moves [gesture] down by [distance] in steps of 20, a frame each.
Future<void> _dragBy(
  WidgetTester tester,
  TestGesture gesture,
  double distance,
) async {
  for (var moved = 0.0; moved < distance; moved += 20) {
    await gesture.moveBy(const Offset(0, 20));
    await tester.pump(const Duration(milliseconds: 16));
  }
}

List<String> _order(WidgetTester tester) =>
    tester.state<_HostState>(find.byType(_Host)).ids;

List<(int, int)> _moves(WidgetTester tester) =>
    tester.state<_HostState>(find.byType(_Host)).moves;

void _runSection2() {
  testWidgets('Alt+Arrow moves the focused row, which keeps the focus', (
    tester,
  ) async {
    await tester.pumpWidget(const _Host());
    await _focus(tester, 'r1');
    expect(await _alt(tester, LogicalKeyboardKey.arrowDown), isTrue);
    expect(_order(tester), ['r0', 'r2', 'r1', 'r3', 'r4']);
    expect(find.text('r1*'), findsOneWidget);
    expect(await _alt(tester, LogicalKeyboardKey.arrowUp), isTrue);
    expect(await _alt(tester, LogicalKeyboardKey.arrowUp), isTrue);
    expect(_order(tester), ['r1', 'r0', 'r2', 'r3', 'r4']);
    expect(_moves(tester), [(1, 2), (2, 1), (1, 0)]);
    expect(find.text('r1*'), findsOneWidget);
  });

  testWidgets('Alt+Home and Alt+End move to the ends', (tester) async {
    await tester.pumpWidget(const _Host());
    await _focus(tester, 'r2');
    expect(await _alt(tester, LogicalKeyboardKey.end), isTrue);
    expect(_order(tester), ['r0', 'r1', 'r3', 'r4', 'r2']);
    expect(await _alt(tester, LogicalKeyboardKey.home), isTrue);
    expect(_order(tester), ['r2', 'r0', 'r1', 'r3', 'r4']);
  });

  testWidgets('a key that moves nothing goes on to the handlers above', (
    tester,
  ) async {
    await tester.pumpWidget(const _Host());
    await _focus(tester, 'r0');
    // At the start already.
    expect(await _alt(tester, LogicalKeyboardKey.arrowUp), isFalse);
    expect(await _alt(tester, LogicalKeyboardKey.home), isFalse);
    // The other axis.
    expect(await _alt(tester, LogicalKeyboardKey.arrowRight), isFalse);
    // Not Alt alone.
    expect(
      await _alt(tester, LogicalKeyboardKey.arrowDown, shift: true),
      isFalse,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(_moves(tester), isEmpty);
  });

  testWidgets('canDropTo limits the keys as it limits a drag', (tester) async {
    await tester.pumpWidget(_Host(canDropTo: (drop) => drop.toIndex < 3));
    await _focus(tester, 'r1');
    expect(await _alt(tester, LogicalKeyboardKey.arrowDown), isTrue);
    expect(await _alt(tester, LogicalKeyboardKey.arrowDown), isFalse);
    expect(await _alt(tester, LogicalKeyboardKey.end), isFalse);
    expect(_order(tester), ['r0', 'r2', 'r1', 'r3', 'r4']);
  });

  testWidgets('canMoveTo decides the key moves instead of canDropTo', (
    tester,
  ) async {
    final asked = <(int, int)>[];
    await tester.pumpWidget(
      _Host(
        // No drop is accepted, but the key moves follow their own rule.
        canDropTo: (_) => false,
        canMoveTo: (from, to) {
          asked.add((from, to));
          return to >= 1 && to < 3;
        },
      ),
    );
    await _focus(tester, 'r1');
    expect(await _alt(tester, LogicalKeyboardKey.arrowDown), isTrue);
    expect(await _alt(tester, LogicalKeyboardKey.arrowDown), isFalse);
    expect(await _alt(tester, LogicalKeyboardKey.home), isFalse);
    expect(await _alt(tester, LogicalKeyboardKey.end), isFalse);
    expect(await _alt(tester, LogicalKeyboardKey.arrowUp), isTrue);
    expect(_order(tester), ['r0', 'r1', 'r2', 'r3', 'r4']);
    expect(asked, containsAll([(1, 2), (2, 3), (2, 0), (2, 4), (2, 1)]));
  });

  testWidgets('the arrows follow the scroll direction', (tester) async {
    // A list that scrolls up starts at the bottom: up is toward the next.
    await tester.pumpWidget(const _Host(direction: AxisDirection.up));
    await _focus(tester, 'r1');
    expect(await _alt(tester, LogicalKeyboardKey.arrowUp), isTrue);
    expect(_order(tester), ['r0', 'r2', 'r1', 'r3', 'r4']);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(const _Host(direction: AxisDirection.right));
    await _focus(tester, 'r1');
    expect(await _alt(tester, LogicalKeyboardKey.arrowDown), isFalse);
    expect(await _alt(tester, LogicalKeyboardKey.arrowLeft), isTrue);
    expect(_order(tester), ['r1', 'r0', 'r2', 'r3', 'r4']);

    // Right to left, a horizontal list scrolls left.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(const _Host(direction: AxisDirection.left));
    await _focus(tester, 'r1');
    expect(await _alt(tester, LogicalKeyboardKey.arrowLeft), isTrue);
    expect(_order(tester), ['r0', 'r2', 'r1', 'r3', 'r4']);
  });

  testWidgets('a move is announced as a drop', (tester) async {
    final sent = <String>[];
    tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<Object?>(
      SystemChannels.accessibility,
      (message) async {
        final map = message! as Map<Object?, Object?>;
        if (map['type'] == 'announce') {
          sent.add(
            (map['data']! as Map<Object?, Object?>)['message']! as String,
          );
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger
          .setMockDecodedMessageHandler<Object?>(
            SystemChannels.accessibility,
            null,
          ),
    );
    await tester.pumpWidget(const _Host(announce: true));
    await _focus(tester, 'r1');
    await _alt(tester, LogicalKeyboardKey.arrowDown);
    expect(sent, ['Moved item to position 3']);
  });

  testWidgets('a text field keeps its Alt+Arrow', (tester) async {
    final field = TextEditingController(text: 'one two');
    addTearDown(field.dispose);
    await tester.pumpWidget(
      _Host(
        rowBuilder: (id) => id == 'r1'
            ? SizedBox(
                height: 50,
                child: Material(child: TextField(controller: field)),
              )
            : _row(id),
      ),
    );
    await tester.tap(find.byType(TextField));
    await tester.pump();
    await _alt(tester, LogicalKeyboardKey.arrowDown);
    expect(_moves(tester), isEmpty);
  });

  group('a reorderable list in a row of another', () {
    late List<String> outer;
    late List<String> inner;
    // Moves change the extents at the indexes they pass ('nest' is 150).
    var outerVersion = 0;

    Widget host() => MaterialApp(
      home: StatefulBuilder(
        builder: (context, setState) => CustomScrollView(
          slivers: [
            MzSliver(
              delegate: testIndexed(
                itemCount: outer.length,
                idAt: (i) => outer[i],
                extentAt: (i) => outer[i] == 'nest' ? 150 : 50,
                dataVersion: outerVersion,
                itemBuilder: (_, i) => outer[i] != 'nest'
                    ? _row(outer[i])
                    : SizedBox(
                        height: 150,
                        child: CustomScrollView(
                          slivers: [
                            MzSliver(
                              delegate: testIndexed(
                                itemCount: inner.length,
                                idAt: (j) => inner[j],
                                extentAt: (_) => 50,
                                itemBuilder: (_, j) => Builder(
                                  builder: (context) {
                                    // The drag proxy builds its row
                                    // outside the list.
                                    final info = MzReorderableItemInfo.maybeOf(
                                      context,
                                    );
                                    return _row('${inner[j]}@${info?.index}');
                                  },
                                ),
                              ),
                              reorder: MzReorderConfig(
                                longPressEnabled: true,
                                onReorder: itemMoves(
                                  (from, to) => setState(
                                    () =>
                                        inner.insert(to, inner.removeAt(from)),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
              ),
              reorder: MzReorderConfig(
                longPressEnabled: true,
                onReorder: itemMoves(
                  (from, to) => setState(() {
                    outer.insert(to, outer.removeAt(from));
                    outerVersion++;
                  }),
                ),
              ),
            ),
          ],
        ),
      ),
    );

    setUp(() {
      outer = ['o0', 'nest', 'o2'];
      inner = ['i0', 'i1', 'i2'];
    });

    testWidgets('a row finds its own list', (tester) async {
      await tester.pumpWidget(host());
      expect(find.text('i1@1'), findsOneWidget);
      final outerRow = tester.element(find.byType(CustomScrollView).last);
      expect(MzReorderableItemInfo.of(outerRow).index, 1);
      final innerRow = tester.element(find.text('i1@1'));
      expect(MzReorderableItemInfo.of(innerRow).index, 1);
      expect(MzSliver.of(innerRow), isNot(same(MzSliver.of(outerRow))));
    });

    testWidgets('the keys move the inner row only', (tester) async {
      await tester.pumpWidget(host());
      await _focus(tester, 'i0@0');
      expect(await _alt(tester, LogicalKeyboardKey.arrowDown), isTrue);
      expect(inner, ['i1', 'i0', 'i2']);
      expect(outer, ['o0', 'nest', 'o2']);
      await _alt(tester, LogicalKeyboardKey.end);
      expect(inner, ['i1', 'i2', 'i0']);
      // At the inner end: the outer row does not move instead.
      expect(await _alt(tester, LogicalKeyboardKey.arrowDown), isFalse);
      expect(outer, ['o0', 'nest', 'o2']);
    });

    testWidgets('a long press drags the inner row, not the outer one', (
      tester,
    ) async {
      await tester.pumpWidget(host());
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('i0@0')),
      );
      await tester.pump(const Duration(milliseconds: 600));
      await _dragBy(tester, gesture, 60);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(inner, ['i1', 'i0', 'i2']);
      expect(outer, ['o0', 'nest', 'o2']);
    });

    testWidgets('a long press on an outer row drags it past the nested one', (
      tester,
    ) async {
      await tester.pumpWidget(host());
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('o0')),
      );
      await tester.pump(const Duration(milliseconds: 600));
      await _dragBy(tester, gesture, 160);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(outer, ['nest', 'o0', 'o2']);
      expect(inner, ['i0', 'i1', 'i2']);
    });
  });
}

// ---- drop semantics (from drag_engine_drop_semantics_test.dart) ----

Map<String, int> _nodes(WidgetTester tester) {
  final nodes = <String, int>{};
  bool visit(SemanticsNode node) {
    if (node.label.isNotEmpty) nodes[node.label] = node.id;
    node.visitChildren(visit);
    return true;
  }

  final owner = tester.binding.renderViews.first.owner!.semanticsOwner!;
  visit(owner.rootSemanticsNode!);
  return nodes;
}

void _runSection3() {
  // The hidden source empties its node's label during the drag. The web
  // engine does not render a label added to an existing empty node, so the
  // dropped item must come back as a fresh node.
  testWidgets('a hidden source returns with a fresh labelled semantics node', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final ids = ['h', 'a', 'b', 'c', 'd', 'e'];
    late StateSetter setState;
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, set) {
            setState = set;
            return CustomScrollView(
              slivers: [
                MzSliver(
                  delegate: testIndexed(
                    itemCount: ids.length,
                    idAt: (i) => ids[i],
                    kindAt: (i) =>
                        ids[i] == 'h' ? TestRowKind.header : TestRowKind.item,
                    dataVersion: ids.join(),
                    itemBuilder: (_, i) => SizedBox(
                      height: 50,
                      child: Row(
                        children: [
                          const MzDragHandle(child: Icon(Icons.drag_handle)),
                          Expanded(child: Text(ids[i])),
                        ],
                      ),
                    ),
                  ),
                  reorder: MzReorderConfig(
                    onReorder: itemMoves(
                      (from, to) =>
                          setState(() => ids.insert(to, ids.removeAt(from))),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
    final before = _nodes(tester)['a'];
    expect(before, isNotNull);

    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(MzDragHandle).at(1)),
      kind: PointerDeviceKind.mouse,
    );
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(const Offset(0, 16));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pumpAndSettle();

    expect(ids.indexOf('a'), greaterThan(1));
    final after = _nodes(tester);
    expect(after.keys, containsAll(ids));
    expect(after['a'], isNot(before));
    semantics.dispose();
  });
}

// ---- drag announcements (from drag_engine_drag_announcements_test.dart) ----

Widget _s4Host(
  MzReorderConfig Function(BuildContext) config, {
  TextDirection direction = TextDirection.ltr,
  GlobalKey<MzSliverState>? controller,
}) => MaterialApp(
  home: Directionality(
    textDirection: direction,
    child: Builder(
      builder: (context) => CustomScrollView(
        slivers: [
          MzSliver(
            delegate: testIndexed(
              itemCount: 8,
              idAt: (i) => 'r$i',
              extentAt: (_) => 50,
              itemBuilder: (_, i) => Text('r$i'),
            ),
            reorder: config(context),
            key: controller,
          ),
        ],
      ),
    ),
  ),
);

/// Records the messages sent to the platform's announcement channel.
List<String> _listen(WidgetTester tester, {List<int>? directions}) {
  final sent = <String>[];
  tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<Object?>(
    SystemChannels.accessibility,
    (message) async {
      final map = message! as Map<Object?, Object?>;
      if (map['type'] == 'announce') {
        final data = map['data']! as Map<Object?, Object?>;
        sent.add(data['message']! as String);
        directions?.add(data['textDirection']! as int);
      }
      return null;
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger
        .setMockDecodedMessageHandler<Object?>(
          SystemChannels.accessibility,
          null,
        ),
  );
  return sent;
}

MzReorderConfig _defaults(BuildContext context) => MzReorderConfig(
  onReorder: (_) {},
  semanticAnnouncementBuilder: MzReorderConfig.englishAnnouncements,
);

void _runSection4() {
  testWidgets('announces pickup, the settled target once, then the drop', (
    tester,
  ) async {
    final sent = _listen(tester);
    await tester.pumpWidget(_s4Host(_defaults));

    final gesture = await tester.startGesture(
      tester.getCenter(find.text('r1')),
    );
    await tester.pump(const Duration(milliseconds: 600));
    expect(sent, ['Picked up item at position 2']);

    // Sweep down over several rows without pausing: no announcement for
    // the targets passed on the way.
    for (var step = 0; step < 6; step++) {
      await gesture.moveBy(const Offset(0, 25));
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(sent, hasLength(1));

    // Holding still announces where the drop would land.
    await tester.pump(const Duration(milliseconds: 600));
    expect(sent, hasLength(2));
    expect(sent.last, startsWith('Moving to position '));
    final position = sent.last.substring('Moving to position '.length);

    // Holding longer repeats nothing.
    await tester.pump(const Duration(seconds: 2));
    expect(sent, hasLength(2));

    await gesture.up();
    await tester.pumpAndSettle();
    expect(sent.last, 'Moved item to position $position');
  });

  testWidgets('a drop before the target settles skips the move', (
    tester,
  ) async {
    final sent = _listen(tester);
    await tester.pumpWidget(_s4Host(_defaults));
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('r1')),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.moveBy(const Offset(0, 100));
    await tester.pump(const Duration(milliseconds: 50));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(sent, hasLength(2));
    expect(sent.first, 'Picked up item at position 2');
    expect(sent.last, startsWith('Moved item to position '));
  });

  testWidgets('cancelling announces the return to the start', (tester) async {
    final sent = _listen(tester);
    await tester.pumpWidget(_s4Host(_defaults));
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('r1')),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.moveBy(const Offset(0, 100));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(sent.last, 'Reorder cancelled, item returned to position 2');
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('a drop back on its own place announces a drop there', (
    tester,
  ) async {
    final sent = _listen(tester);
    await tester.pumpWidget(_s4Host(_defaults));
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('r1')),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.moveBy(const Offset(0, 4));
    await tester.pump(const Duration(milliseconds: 50));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(sent, ['Picked up item at position 2', 'Moved item to position 2']);
  });

  testWidgets("announcements use the item's text direction", (tester) async {
    final directions = <int>[];
    final sent = _listen(tester, directions: directions);
    await tester.pumpWidget(_s4Host(_defaults, direction: TextDirection.rtl));
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('r1')),
    );
    await tester.pump(const Duration(milliseconds: 600));
    expect(sent, ['Picked up item at position 2']);
    expect(directions, [TextDirection.rtl.index]);
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('without semantics nothing is built or announced', (
    tester,
  ) async {
    final sent = _listen(tester);
    final events = <MzReorderSemanticEvent>[];
    await tester.pumpWidget(
      _s4Host(
        (_) => MzReorderConfig(
          onReorder: (_) {},
          semanticAnnouncementBuilder: (event, _, _) {
            events.add(event);
            return 'x';
          },
        ),
      ),
    );
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('r1')),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.moveBy(const Offset(0, 100));
    await tester.pump(const Duration(seconds: 1));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(events, isEmpty);
    expect(sent, isEmpty);
  }, semanticsEnabled: false);

  testWidgets('a programmatic move announces the drop only', (tester) async {
    final sent = _listen(tester);
    final controller = GlobalKey<MzSliverState>();
    await tester.pumpWidget(
      _s4Host(
        (_) => MzReorderConfig(
          onReorder: (_) {},
          semanticAnnouncementBuilder: MzReorderConfig.englishAnnouncements,
        ),
        controller: controller,
      ),
    );
    controller.currentState!.moveItem(3, 2);
    await tester.pump();
    expect(sent, ['Moved item to position 3']);
  });

  testWidgets('a multi-item drag announces where the picked item lands', (
    tester,
  ) async {
    final sent = _listen(tester);
    final drops = <MzReorderDrop>[];
    await tester.pumpWidget(
      _s4Host(
        (_) => MzReorderConfig(
          // r5 carries r1 along: one moved item comes before the picked one.
          dragSetOf: (index) => index == 5 ? [1, 5] : [index],
          onReorder: drops.add,
          semanticAnnouncementBuilder: MzReorderConfig.englishAnnouncements,
        ),
      ),
    );
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('r5')),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.moveBy(const Offset(0, 40));
    await tester.pump(const Duration(milliseconds: 16));
    await gesture.moveBy(const Offset(0, 90));
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.up();
    await tester.pumpAndSettle();

    expect(drops, hasLength(1));
    final drop = drops.single;
    expect(drop.indices, [1, 5]);
    expect(drop.insertIndex, greaterThan(6));
    // The picked item lands one after the first moved item (r1).
    final picked = drop.toIndex + 1;
    expect(sent, [
      'Picked up item at position 6',
      'Moving to position ${picked + 1}',
      'Moved item to position ${picked + 1}',
    ]);
  });
}

void _runSection5() {
  testWidgets(
    'MzDragCopy falls back to SizedBox when index is out of range and '
    'snapshotStartOffset snaps directly when displaceAnim is null',
    (tester) async {
      final sliverKey = GlobalKey<MzSliverState>();
      await tester.pumpWidget(
        testHost([
          MzSliver(
            key: sliverKey,
            delegate: testIndexed(
              itemCount: 3,
              idAt: (i) => 'r$i',
              extentAt: (_) => 50,
              itemBuilder: (_, i) => SizedBox(
                height: 50,
                child: Row(
                  children: [
                    MzDragHandle(
                      key: ValueKey('eh$i'),
                      child: const SizedBox(width: 24, height: 50),
                    ),
                    Text('r$i'),
                  ],
                ),
              ),
            ),
            reorder: MzReorderConfig(
              longPressEnabled: false,
              onReorder: (_) {},
            ),
          ),
        ]),
      );

      // 1. snapshotStartOffset before any drag (displaceAnim == null).
      final itemState = tester.state<MzReorderableItemState>(
        find.byType(MzReorderableItem).first,
      );
      expect(itemState.engine.displaceAnim, isNull);
      itemState
        ..startOffset = Offset.zero
        ..targetOffset = const Offset(0, 30)
        ..snapshotStartOffset();
      expect(itemState.startOffset, const Offset(0, 30));
      itemState.resetGap();

      // 2. MzDragCopy with out-of-range session.index renders SizedBox.
      final session = MzDragSession(
        engine: itemState.engine,
        itemState: itemState,
        initialPosition: const Offset(10, 10),
        scrollDirection: Axis.vertical,
        reverse: false,
        twoAxis: false,
        shownIndex: null,
        vsync: const TestVSync(),
      )..index = 999;

      await tester.pumpWidget(
        MaterialApp(
          home: MzDragProxyScope(
            session: session,
            index: 999,
            kind: MzSliverItemKind.item,
            child: MzDragCopy(session: session),
          ),
        ),
      );
      final box = tester.widget<SizedBox>(find.byType(SizedBox).first);
      expect(box.height, 50);
      session.dispose();
    },
  );

  testWidgets('MzReorderEngine.requireConfig throws when detached', (
    tester,
  ) async {
    final sliverKey = GlobalKey<MzSliverState>();
    await tester.pumpWidget(
      testHost([
        MzSliver(
          key: sliverKey,
          delegate: testIndexed(
            itemCount: 3,
            idAt: (i) => 'r$i',
            extentAt: (_) => 50,
            itemBuilder: (_, i) => Text('r$i'),
          ),
          reorder: MzReorderConfig(onReorder: (_) {}),
        ),
      ]),
    );
    final engine = MzReorderEngine(sliverKey.currentState!)
      ..attach(MzReorderConfig(onReorder: (_) {}));
    expect(engine.requireConfig(), isNotNull);
    engine.detach();
    expect(engine.requireConfig, throwsFlutterError);
    engine.dispose();
  });
}
