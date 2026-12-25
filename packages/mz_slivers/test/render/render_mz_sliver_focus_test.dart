import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';
import 'package:mz_slivers/src/render/render_parent_data.dart';
import 'package:mz_slivers/src/reorder/paint_state.dart';
import 'package:mz_slivers/src/widgets/sliver.dart';

import '../support/test_host.dart';
import '../support/test_pinned_section_list_view.dart';
import '../support/test_rows.dart';
import '../support/test_widgets.dart';

void main() {
  group('focus', _focusTests);
  group('reveal hit semantics', _revealHitSemanticsTests);
}

// ---- focus ----

// ignore_for_file: avoid_redundant_argument_values, lines_longer_than_80_chars, the values are the case

// RenderMzSliver behaviour: focus and scroll-to-reveal. Split from the former
// render_internals_test.dart; runs against the public surface
// (`MzPinnedSectionListView` from the test fixture).

void _focusTests() {
  group('focus / scroll-to-reveal', () {
    testWidgets(
      'tapping a TextField deep in the list does NOT scroll back to top',
      (tester) async {
        // Reproduces the bug where tapping a focusable descendant
        // (TextField) in a row that's far from the start of the list
        // causes the viewport to scroll back to scroll=0. Root cause is
        // the sliver's missing `getOffsetToReveal` / `childScrollOffset`
        // contract — Flutter's viewport falls back to a 0-offset reveal,
        // and `showInViewport` jumps scroll to the top.
        final controller = ScrollController();
        addTearDown(controller.dispose);
        final items = <TestRow>[
          for (var i = 0; i < 50; i++)
            TestRow.item(
              id: 'row$i',
              extent: 56,
              builder: (_) => SizedBox(
                height: 56,
                child: Row(
                  children: [
                    const SizedBox(width: 8),
                    Expanded(child: Text('row $i')),
                    SizedBox(
                      width: 80,
                      child: TextField(key: ValueKey('field$i')),
                    ),
                  ],
                ),
              ),
            ),
        ];
        await pumpListView(tester, items: items, controller: controller);

        // Scroll deep — row 25 should be near the top of the viewport.
        controller.jumpTo(25 * 56.0);
        await tester.pump();
        final scrollBeforeTap = controller.position.pixels;
        expect(scrollBeforeTap, closeTo(25 * 56.0, 0.5));

        // Tap a visible TextField.
        await tester.tap(find.byKey(const ValueKey('field27')));
        await tester.pumpAndSettle();

        // Scroll must not have jumped to 0.
        expect(
          controller.position.pixels,
          greaterThan(scrollBeforeTap - 200),
          reason:
              'tapping a visible TextField should not auto-scroll to the top',
        );
      },
    );

    testWidgets(
      'focusing into a row behind the trailing footer reveals it above the footer',
      (tester) async {
        // Regression for the trailing-pin reveal bug. Setup: one
        // section with a 60px pinned footer, items below the header
        // such that row 9 sits in the trailing-pin overlap region
        // when the list is scrolled to top. Tapping its TextField
        // should scroll the row above the footer — handled by the
        // pin-aware `FocusTraversalPolicy` installed by `MzSliver`.
        const headerHeight = 40.0;
        const rowHeight = 56.0;
        const footerHeight = 60.0;
        final controller = ScrollController();
        addTearDown(controller.dispose);
        final items = <TestRow>[
          TestRow.header(
            id: 'h0',
            builder: (_) =>
                const TestHeader(label: 'Section', height: headerHeight),
          ),
          for (var i = 0; i < 20; i++)
            TestRow.item(
              id: 'row$i',
              extent: rowHeight,
              builder: (_) => SizedBox(
                height: rowHeight,
                child: Row(
                  children: [
                    Expanded(child: Text('row $i')),
                    SizedBox(
                      width: 80,
                      child: TextField(key: ValueKey('field$i')),
                    ),
                  ],
                ),
              ),
            ),
          TestRow.footer(
            id: 'f0',
            builder: (_) =>
                Container(height: footerHeight, color: Colors.indigo.shade900),
          ),
        ];
        final listY = await pumpListView(
          tester,
          items: items,
          controller: controller,
        );

        // Scroll = 0, so the footer is pinned at the viewport bottom.
        // Row 9 natural y = 40 + 9*56 = 544. Its viewport y is
        // 544..600 — overlapping the trailing pin at 540..600.
        // The user *cannot* tap field9 directly (the footer is on top),
        // so traversal-by-Tab is the only path that exercises the
        // trailing-pin reveal — exactly the case the framework's
        // `getOffsetToReveal` model can't handle and why this fix
        // exists.
        expect(controller.position.pixels, 0);
        // Confirm the precondition: row 9 is partially behind the footer.
        expect(
          viewportYOf(tester, find.byKey(const ValueKey('row9')), listY) +
              rowHeight,
          greaterThan(viewportHeight - footerHeight),
        );

        // Tap into a fully-visible TextField first (row 8 ends at
        // viewport y 544, just above the trailing pin), then Tab
        // forward — focus moves to row 9, the pin-aware traversal
        // policy's `requestFocusCallback` fires, and the row is
        // scrolled above the pin.
        await tester.tap(find.byKey(const ValueKey('field8')));
        await tester.pumpAndSettle();
        FocusManager.instance.primaryFocus!.nextFocus();
        await tester.pumpAndSettle();

        // After reveal: scroll moved so row 9's bottom is at most at
        // viewport.bottom - footerHeight = 540.
        expect(
          controller.position.pixels,
          greaterThan(0),
          reason: 'reveal listener should have scrolled forward',
        );
        final row9BottomVy =
            viewportYOf(tester, find.byKey(const ValueKey('row9')), listY) +
            rowHeight;
        expect(
          row9BottomVy,
          lessThanOrEqualTo(viewportHeight - footerHeight + 0.5),
          reason: 'row 9 should be revealed above the trailing pin',
        );
      },
    );

    testWidgets(
      'MzSliverState.ensureVisible reveals an item above the trailing pin',
      (tester) async {
        // Mirrors the trailing-pin scenario above but exercises the
        // imperative escape-hatch path — `MzSliverState.ensureVisible`
        // — which the consumer calls after a raw `requestFocus()` that
        // bypasses the traversal policy.
        const headerHeight = 40.0;
        const rowHeight = 56.0;
        const footerHeight = 60.0;
        final controller = ScrollController();
        addTearDown(controller.dispose);
        final items = <TestRow>[
          TestRow.header(
            id: 'h0',
            builder: (_) =>
                const TestHeader(label: 'Section', height: headerHeight),
          ),
          for (var i = 0; i < 20; i++)
            TestRow.item(
              id: 'row$i',
              extent: rowHeight,
              builder: (_) =>
                  SizedBox(height: rowHeight, key: ValueKey('inner$i')),
            ),
          TestRow.footer(
            id: 'f0',
            builder: (_) =>
                Container(height: footerHeight, color: Colors.indigo.shade900),
          ),
        ];
        await pumpListView(tester, items: items, controller: controller);

        // Row 9 starts behind the trailing pin (same setup as the
        // policy test above). Call `ensureVisible` directly with
        // row 9's BuildContext — should produce the same reveal.
        expect(controller.position.pixels, 0);
        final row9Context = tester.element(
          find.byKey(const ValueKey('inner9')),
        );
        unawaited(MzSliver.of(row9Context).ensureVisible(row9Context));
        await tester.pumpAndSettle();

        expect(
          controller.position.pixels,
          greaterThan(0),
          reason: 'ensureVisible should have scrolled forward',
        );
      },
    );

    testWidgets('Shift+Tab from a footer focusable lands in the previous item, '
        'not in the leading pin chain', (tester) async {
      // Regression for the focus-traversal item-ordering bug. When
      // the leading pin chain visually covers an item, its
      // focus rect ends up at the SAME viewport y as the pinned
      // header kebabs above. With purely geometric ordering, Shift+
      // Tab from a focusable below the obstructed item would jump
      // past the item and land on a pinned header — wrong by item
      // order. The pin-aware policy must sort by item index so the
      // previous focusable is the LAST control of the previous item.
      const headerHeight = 40.0;
      const rowHeight = 56.0;
      const itemCount = 20;
      final controller = ScrollController();
      addTearDown(controller.dispose);

      final headerNode = FocusNode(debugLabel: 'header-kebab');
      final footerNode = FocusNode(debugLabel: 'footer-plus');
      final itemNodes = [
        for (var i = 0; i < itemCount; i++) FocusNode(debugLabel: 'item-$i'),
      ];
      addTearDown(headerNode.dispose);
      addTearDown(footerNode.dispose);
      addTearDown(() {
        for (final n in itemNodes) {
          n.dispose();
        }
      });

      Widget marker(FocusNode node) =>
          Focus(focusNode: node, child: const SizedBox(width: 24, height: 24));

      final items = <TestRow>[
        TestRow.header(
          id: 'h0',
          builder: (_) => Container(
            height: headerHeight,
            color: Colors.indigo,
            child: Row(
              children: [
                const Expanded(child: Text('Section')),
                // Inline focusable in the pinned header — Shift+Tab
                // MUST NOT skip backward into this from the footer.
                marker(headerNode),
              ],
            ),
          ),
        ),
        for (var i = 0; i < itemCount; i++)
          TestRow.item(
            id: 'row$i',
            extent: rowHeight,
            builder: (_) => SizedBox(
              height: rowHeight,
              child: Row(
                children: [
                  Expanded(child: Text('row $i')),
                  marker(itemNodes[i]),
                ],
              ),
            ),
          ),
        TestRow.footer(
          id: 'f0',
          builder: (_) => SizedBox(
            height: 48,
            child: Align(
              alignment: Alignment.centerRight,
              child: marker(footerNode),
            ),
          ),
        ),
      ];
      await pumpListView(tester, items: items, controller: controller);

      // Scroll so several leading items are visually behind the
      // pinned header (they're still mounted in the cache zone, but
      // their paint rects overlap the header's pinned region).
      controller.jumpTo(viewportHeight * 0.6);
      await tester.pumpAndSettle();

      footerNode.requestFocus();
      await tester.pumpAndSettle();
      expect(footerNode.hasPrimaryFocus, isTrue);

      // Shift+Tab should move to one of the item-control nodes (the
      // previous item's focusable), NOT to the pinned header kebab.
      footerNode.previousFocus();
      await tester.pumpAndSettle();

      expect(
        FocusManager.instance.primaryFocus,
        isIn(itemNodes),
        reason:
            'Shift+Tab from the footer should land in an item '
            'item — the pin-aware policy sorts by item index so '
            'pin-occluded earlier items are reached before the '
            'pinned header.',
      );
      expect(
        FocusManager.instance.primaryFocus,
        isNot(equals(headerNode)),
        reason:
            'pinned header kebab must not be reached by Shift+Tab '
            'from a footer focusable',
      );
    });

    for (final forward in [true, false]) {
      testWidgets('${forward ? 'Tab' : 'Shift+Tab'} onto a control in an item '
          'taller than the view shows the control', (tester) async {
        // Item 1 is twice the view's height, with a control at each end.
        final controller = ScrollController();
        addTearDown(controller.dispose);
        final before = FocusNode(debugLabel: 'before');
        final top = FocusNode(debugLabel: 'top');
        final bottom = FocusNode(debugLabel: 'bottom');
        final after = FocusNode(debugLabel: 'after');
        for (final node in [before, top, bottom, after]) {
          addTearDown(node.dispose);
        }
        Widget marker(FocusNode node) => Focus(
          focusNode: node,
          child: const SizedBox(width: 24, height: 24),
        );
        await pumpListView(
          tester,
          controller: controller,
          items: [
            TestRow.item(id: 'a', extent: 48, builder: (_) => marker(before)),
            TestRow.item(
              id: 'tall',
              extent: viewportHeight * 2,
              builder: (_) => SizedBox(
                height: viewportHeight * 2,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [marker(top), marker(bottom)],
                ),
              ),
            ),
            TestRow.item(id: 'b', extent: 48, builder: (_) => marker(after)),
          ],
        );
        final listTop = tester.getTopLeft(find.byType(MzPinnedSectionListView));
        void expectShown(FocusNode node) {
          final rect = node.rect.shift(-listTop);
          expect(rect.top, greaterThanOrEqualTo(-0.01), reason: '$rect');
          expect(
            rect.bottom,
            lessThanOrEqualTo(viewportHeight + 0.01),
            reason: '$rect',
          );
        }

        if (forward) {
          top.requestFocus();
          await tester.pumpAndSettle();
          // The top control shows; Tab goes to the bottom one.
          top.nextFocus();
          await tester.pumpAndSettle();
          expect(bottom.hasPrimaryFocus, isTrue);
          expectShown(bottom);
        } else {
          controller.jumpTo(controller.position.maxScrollExtent);
          await tester.pumpAndSettle();
          after.requestFocus();
          await tester.pumpAndSettle();
          after.previousFocus();
          await tester.pumpAndSettle();
          expect(bottom.hasPrimaryFocus, isTrue);
          expectShown(bottom);
          bottom.previousFocus();
          await tester.pumpAndSettle();
          expect(top.hasPrimaryFocus, isTrue);
          expectShown(top);
        }
      });
    }

    testWidgets('Down arrow steps across items and column-locks on center-x', (
      tester,
    ) async {
      // Each plain item has THREE inline focusables — leading
      // (checkbox-style), middle (field-style), trailing (delete-
      // style). Down arrow on the trailing column should land on the
      // next item's trailing focusable, not the leading one.
      const rowHeight = 56.0;
      const itemCount = 5;
      final controller = ScrollController();
      addTearDown(controller.dispose);

      final leading = <FocusNode>[];
      final middle = <FocusNode>[];
      final trailing = <FocusNode>[];
      for (var i = 0; i < itemCount; i++) {
        leading.add(FocusNode(debugLabel: 'leading-$i'));
        middle.add(FocusNode(debugLabel: 'middle-$i'));
        trailing.add(FocusNode(debugLabel: 'trailing-$i'));
      }
      addTearDown(() {
        for (final group in [leading, middle, trailing]) {
          for (final n in group) {
            n.dispose();
          }
        }
      });

      Widget cell(FocusNode node) =>
          Focus(focusNode: node, child: const SizedBox(width: 40, height: 40));
      final items = <TestRow>[
        for (var i = 0; i < itemCount; i++)
          TestRow.item(
            id: 'row$i',
            extent: rowHeight,
            builder: (_) => SizedBox(
              height: rowHeight,
              child: Row(
                children: [
                  cell(leading[i]), // ~x = 20
                  const SizedBox(width: 100),
                  cell(middle[i]), // ~x = 160
                  const Expanded(child: SizedBox()),
                  cell(trailing[i]), // ~x = far right
                ],
              ),
            ),
          ),
      ];
      await pumpListView(tester, items: items, controller: controller);

      // Trailing column → Down arrow → next item's trailing.
      trailing[1].requestFocus();
      await tester.pumpAndSettle();
      expect(trailing[1].hasPrimaryFocus, isTrue);
      trailing[1].focusInDirection(TraversalDirection.down);
      await tester.pumpAndSettle();
      expect(
        FocusManager.instance.primaryFocus,
        equals(trailing[2]),
        reason: 'Down should land on the next item, same column',
      );

      // Leading column → Up arrow → previous item's leading.
      leading[3].requestFocus();
      await tester.pumpAndSettle();
      leading[3].focusInDirection(TraversalDirection.up);
      await tester.pumpAndSettle();
      expect(
        FocusManager.instance.primaryFocus,
        equals(leading[2]),
        reason: 'Up should land on the previous item, same column',
      );

      // Middle column → Down arrow → next item's middle.
      middle[0].requestFocus();
      await tester.pumpAndSettle();
      middle[0].focusInDirection(TraversalDirection.down);
      await tester.pumpAndSettle();
      expect(
        FocusManager.instance.primaryFocus,
        equals(middle[1]),
        reason: 'Down should preserve middle column',
      );
    });

    testWidgets(
      'Left / Right arrow falls through to reading-order within an item',
      (tester) async {
        // Up/Down is item-stepping; Left/Right should stay within the
        // current item and traverse its focusables in reading order.
        const rowHeight = 56.0;
        final controller = ScrollController();
        addTearDown(controller.dispose);

        final leading = FocusNode(debugLabel: 'leading');
        final middle = FocusNode(debugLabel: 'middle');
        final trailing = FocusNode(debugLabel: 'trailing');
        addTearDown(leading.dispose);
        addTearDown(middle.dispose);
        addTearDown(trailing.dispose);

        Widget cell(FocusNode node) => Focus(
          focusNode: node,
          child: const SizedBox(width: 40, height: 40),
        );
        final items = <TestRow>[
          TestRow.item(
            id: 'row0',
            extent: rowHeight,
            builder: (_) => SizedBox(
              height: rowHeight,
              child: Row(
                children: [
                  cell(leading),
                  const SizedBox(width: 80),
                  cell(middle),
                  const Expanded(child: SizedBox()),
                  cell(trailing),
                ],
              ),
            ),
          ),
        ];
        await pumpListView(tester, items: items, controller: controller);

        leading.requestFocus();
        await tester.pumpAndSettle();
        leading.focusInDirection(TraversalDirection.right);
        await tester.pumpAndSettle();
        expect(
          FocusManager.instance.primaryFocus,
          equals(middle),
          reason:
              'Right should move to the next focusable in '
              'reading order within the same item',
        );

        middle.focusInDirection(TraversalDirection.right);
        await tester.pumpAndSettle();
        expect(
          FocusManager.instance.primaryFocus,
          equals(trailing),
          reason: 'Right should reach trailing from middle',
        );

        trailing.focusInDirection(TraversalDirection.left);
        await tester.pumpAndSettle();
        expect(
          FocusManager.instance.primaryFocus,
          equals(middle),
          reason: 'Left should walk back through reading order',
        );
      },
    );

    testWidgets('arrowKeysTraverseFocus=true wires arrow KeyDown events to '
        'directional focus traversal', (tester) async {
      // Verifies the flag's wiring end-to-end: arrow key DOWN events
      // synthesized through the framework's keyboard pipeline must
      // route to DirectionalFocusIntent (and through to our policy's
      // `inDirection`). This is what unblocks item-stepping on
      // Flutter Web where WidgetsApp's default arrow → ScrollIntent
      // binding would otherwise consume the event.
      const rowHeight = 56.0;
      final controller = ScrollController();
      addTearDown(controller.dispose);

      final node0 = FocusNode(debugLabel: 'n0');
      final node1 = FocusNode(debugLabel: 'n1');
      final node2 = FocusNode(debugLabel: 'n2');
      addTearDown(node0.dispose);
      addTearDown(node1.dispose);
      addTearDown(node2.dispose);
      Widget cell(FocusNode node) =>
          Focus(focusNode: node, child: const SizedBox(width: 40, height: 40));
      final items = <TestRow>[
        TestRow.item(
          id: 'row0',
          extent: rowHeight,
          builder: (_) => SizedBox(height: rowHeight, child: cell(node0)),
        ),
        TestRow.item(
          id: 'row1',
          extent: rowHeight,
          builder: (_) => SizedBox(height: rowHeight, child: cell(node1)),
        ),
        TestRow.item(
          id: 'row2',
          extent: rowHeight,
          builder: (_) => SizedBox(height: rowHeight, child: cell(node2)),
        ),
      ];
      // Pump directly so we can pass `arrowKeysTraverseFocus: true`
      // to the underlying MzSliver — the test fixture doesn't
      // expose the flag.
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          home: Scaffold(
            body: SizedBox(
              width: viewportWidth,
              height: viewportHeight,
              child: CustomScrollView(
                controller: controller,
                slivers: [
                  MzSliver(
                    focus: const MzSliverFocus(arrowKeyTraversal: true),
                    delegate: testRows(items),
                    layout: const MzListLayout(),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      node0.requestFocus();
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();

      expect(
        FocusManager.instance.primaryFocus,
        equals(node1),
        reason:
            'arrow KeyDown should route to DirectionalFocusIntent '
            'and step to the next item',
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus, equals(node2));

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus, equals(node1));
    });

    testWidgets(
      'Down then Left lands on the previous focusable in the SAME row '
      '(not the leftmost focusable of a different row)',
      (tester) async {
        // Regression for: pressing Down arrow (item-step via our
        // policy) followed by Left arrow was picking a focusable
        // several rows away instead of the same-row sibling. Likely
        // cause: the directional traversal mixin's `_findNextFocusIn
        // Direction` not behaving for our row layout, or stale
        // directional history.
        const rowHeight = 56.0;
        const itemCount = 8;
        final controller = ScrollController();
        addTearDown(controller.dispose);

        final f1 = <FocusNode>[];
        final f2 = <FocusNode>[];
        final f3 = <FocusNode>[];
        final pencil = <FocusNode>[];
        for (var i = 0; i < itemCount; i++) {
          f1.add(FocusNode(debugLabel: 'f1-$i'));
          f2.add(FocusNode(debugLabel: 'f2-$i'));
          f3.add(FocusNode(debugLabel: 'f3-$i'));
          pencil.add(FocusNode(debugLabel: 'pencil-$i'));
        }
        addTearDown(() {
          for (final n in [...f1, ...f2, ...f3, ...pencil]) {
            n.dispose();
          }
        });

        Widget cell(FocusNode node, double w) => Focus(
          focusNode: node,
          child: SizedBox(width: w, height: 40),
        );

        final items = <TestRow>[
          for (var i = 0; i < itemCount; i++)
            TestRow.item(
              id: 'row$i',
              extent: rowHeight,
              builder: (_) => SizedBox(
                height: rowHeight,
                child: Row(
                  children: [
                    cell(f1[i], 60),
                    const SizedBox(width: 8),
                    cell(f2[i], 60),
                    const SizedBox(width: 8),
                    cell(f3[i], 60),
                    const Expanded(child: SizedBox()),
                    cell(pencil[i], 40),
                  ],
                ),
              ),
            ),
        ];
        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: SizedBox(
                width: viewportWidth,
                height: viewportHeight,
                child: CustomScrollView(
                  controller: controller,
                  slivers: [
                    MzSliver(
                      focus: const MzSliverFocus(arrowKeyTraversal: true),
                      delegate: testRows(items),
                      layout: const MzListLayout(),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        // Focus pencil row 0.
        pencil[0].requestFocus();
        await tester.pumpAndSettle();
        expect(pencil[0].hasPrimaryFocus, isTrue);

        // Down arrow — item-step to pencil row 1.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
        expect(
          FocusManager.instance.primaryFocus,
          equals(pencil[1]),
          reason: 'Down should item-step to next row, same column',
        );

        // Left arrow — must land on f3[1] (immediate left neighbour
        // in the SAME row), NOT on a focusable in another row.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
        await tester.pumpAndSettle();
        expect(
          FocusManager.instance.primaryFocus,
          equals(f3[1]),
          reason:
              'Left from pencil row 1 must land on f3 row 1, '
              'not jump to another row',
        );
      },
    );

    testWidgets('Right→Down→Left lands in the new row, not the pre-Down row', (
      tester,
    ) async {
      // Regression for the lab-reported bug: starting on F3 row 0,
      // Right (super, pushes to directional history) → Down (our
      // item-step, does NOT push) → Left (super, pops the stale
      // Right entry and jumps focus BACK to F3 row 0 instead of
      // moving to F3 row 1). The fix is for our item-step to
      // invalidate the directional history so the post-item-step
      // Left does a fresh geometric search.
      const rowHeight = 56.0;
      const itemCount = 5;
      final controller = ScrollController();
      addTearDown(controller.dispose);

      final f3 = <FocusNode>[];
      final pencil = <FocusNode>[];
      for (var i = 0; i < itemCount; i++) {
        f3.add(FocusNode(debugLabel: 'f3-$i'));
        pencil.add(FocusNode(debugLabel: 'pencil-$i'));
      }
      addTearDown(() {
        for (final n in [...f3, ...pencil]) {
          n.dispose();
        }
      });
      Widget cell(FocusNode node) =>
          Focus(focusNode: node, child: const SizedBox(width: 40, height: 40));
      final items = <TestRow>[
        for (var i = 0; i < itemCount; i++)
          TestRow.item(
            id: 'row$i',
            extent: rowHeight,
            builder: (_) => SizedBox(
              height: rowHeight,
              child: Row(
                children: [
                  const Expanded(child: SizedBox()),
                  cell(f3[i]),
                  const SizedBox(width: 16),
                  cell(pencil[i]),
                ],
              ),
            ),
          ),
      ];
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          home: Scaffold(
            body: SizedBox(
              width: viewportWidth,
              height: viewportHeight,
              child: CustomScrollView(
                controller: controller,
                slivers: [
                  MzSliver(
                    focus: const MzSliverFocus(arrowKeyTraversal: true),
                    delegate: testRows(items),
                    layout: const MzListLayout(),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // Focus F3 in row 0.
      f3[0].requestFocus();
      await tester.pumpAndSettle();
      expect(f3[0].hasPrimaryFocus, isTrue);

      // Right → pencil row 0.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus, equals(pencil[0]));

      // Down → pencil row 1 (our item-step).
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus, equals(pencil[1]));

      // Left — the bug was that this would pop the stale "Right
      // F3-row0" history entry and land on F3-row0. After the fix,
      // it should do a fresh geometric search and land on F3-row1.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      expect(
        FocusManager.instance.primaryFocus,
        equals(f3[1]),
        reason:
            'Left after Right→Down must land in the post-Down '
            'row (F3-row1), not pop stale history back to F3-row0',
      );
    });

    testWidgets('Down then Left with TextField rows lands on the previous '
        'TextField in the SAME row', (tester) async {
      // Demo-like setup: each row has 3 inline TextFields + an
      // IconButton (pencil). Mirrors the failure mode from the lab.
      const rowHeight = 56.0;
      const itemCount = 8;
      final pencilNodes = List.generate(itemCount, (_) => FocusNode());
      addTearDown(() {
        for (final node in pencilNodes) {
          node.dispose();
        }
      });
      final controller = ScrollController();
      addTearDown(controller.dispose);

      final f1Keys = [for (var i = 0; i < itemCount; i++) ValueKey('f1-$i')];
      final f2Keys = [for (var i = 0; i < itemCount; i++) ValueKey('f2-$i')];
      final f3Keys = [for (var i = 0; i < itemCount; i++) ValueKey('f3-$i')];
      final pencilKeys = [
        for (var i = 0; i < itemCount; i++) ValueKey('pencil-$i'),
      ];

      Widget tf(Key key) => SizedBox(
        width: 64,
        child: TextField(
          key: key,
          decoration: const InputDecoration(isDense: true),
        ),
      );

      final items = <TestRow>[
        for (var i = 0; i < itemCount; i++)
          TestRow.item(
            id: 'row$i',
            extent: rowHeight,
            builder: (_) => SizedBox(
              height: rowHeight,
              child: Row(
                children: [
                  tf(f1Keys[i]),
                  const SizedBox(width: 8),
                  tf(f2Keys[i]),
                  const SizedBox(width: 8),
                  tf(f3Keys[i]),
                  const Expanded(child: SizedBox()),
                  IconButton(
                    key: pencilKeys[i],
                    focusNode: pencilNodes[i],
                    icon: const Icon(Icons.edit),
                    onPressed: () {},
                  ),
                ],
              ),
            ),
          ),
      ];
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          home: Scaffold(
            body: SizedBox(
              width: viewportWidth,
              height: viewportHeight,
              child: CustomScrollView(
                controller: controller,
                slivers: [
                  MzSliver(
                    focus: const MzSliverFocus(arrowKeyTraversal: true),
                    delegate: testRows(items),
                    layout: const MzListLayout(),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // Focus pencil row 0 via tap (more realistic than requestFocus).
      await tester.tap(find.byKey(pencilKeys[0]));
      // Chrome does not assign button focus on this synthetic tap.
      // Establish the traversal start explicitly on both backends.
      pencilNodes[0].requestFocus();
      await tester.pumpAndSettle();
      // Down arrow — item-step to pencil row 1.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      // Confirm we're on row-1's pencil.
      final pencilFocus = Focus.of(tester.element(find.byKey(pencilKeys[1])));
      expect(
        pencilFocus.hasFocus,
        isTrue,
        reason: 'Down should item-step to next row, same column',
      );

      // Left arrow — should land somewhere in row 1, NOT row 0 or
      // any further row.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();

      final primary = FocusManager.instance.primaryFocus;
      expect(primary, isNotNull);
      // The focused TextField (or its enclosing element)'s rect
      // should overlap row 1's vertical band, NOT row 0's or row 2+.
      final pencilRect = pencilFocus.rect;
      final focusedRect = primary!.rect;
      // Vertical-band overlap with pencil row 1.
      final verticallyOverlapping =
          focusedRect.bottom > pencilRect.top &&
          focusedRect.top < pencilRect.bottom;
      expect(
        verticallyOverlapping,
        isTrue,
        reason:
            'Left from pencil row 1 must reach a focusable in '
            'the same row (vertical band of the pencil), not jump '
            'rows. Focused rect: $focusedRect; pencil row band: '
            '${pencilRect.top} – ${pencilRect.bottom}',
      );
    });
  });
}

// ---- reveal hit semantics ----

// Regression tests for `lib/src/render/render_mz_sliver.dart`
// (`RenderMzSliver`) and `lib/src/widgets/mz_sliver_element.dart`
// (`MzSliverElement`): reveal of a rect inside an item, a stable item
// wrapper shape across mount-pacing settings, semantics of the cache area,
// diagnostics, and hit testing at the painted position (drag displacement,
// layout transition, reversed axes).

const _rowExtent = 50.0;

MzSliverChildDelegate _rows(
  int count, {
  double extent = _rowExtent,
  IndexedWidgetBuilder? builder,
  bool header = false,
}) => testIndexed(
  itemCount: count,
  idAt: (i) => header && i == 0 ? 'h' : 'r$i',
  kindAt: (i) => header && i == 0 ? TestRowKind.header : TestRowKind.item,
  sectionIdAt: (i) => header && i > 0 ? 'h' : null,
  extentAt: (_) => extent,
  // The rows' structure, for a list handed another set of these rows.
  dataVersion: (header, extent),
  itemBuilder:
      builder ??
      (_, i) => SizedBox(
        height: extent,
        width: extent,
        child: Text(header && i == 0 ? 'h' : 'r$i'),
      ),
);

Widget _host(
  Widget sliver, {
  bool reverse = false,
  Axis axis = Axis.vertical,
  ScrollController? controller,
}) => testHost(
  [sliver],
  width: 400,
  height: 600,
  controller: controller,
  reverse: reverse,
  axis: axis,
);

/// The item child (the sliver's direct child) showing [label].
RenderBox _itemChild(WidgetTester tester, String label) {
  var node = tester.renderObject(find.text(label, skipOffstage: false));
  while (node.parentData is! MzSliverParentData) {
    node = node.parent!;
  }
  return node as RenderBox;
}

RenderMzSliver _render(WidgetTester tester) =>
    tester.renderObject<RenderMzSliver>(find.byType(RawMzSliver));

/// Counts `initState` calls, to tell whether a row was remounted.
class _Counted extends StatefulWidget {
  const _Counted(this.label, this.inits);
  final String label;
  final List<String> inits;
  @override
  State<_Counted> createState() => _CountedState();
}

class _CountedState extends State<_Counted> {
  @override
  void initState() {
    super.initState();
    widget.inits.add(widget.label);
  }

  @override
  Widget build(BuildContext context) =>
      SizedBox(height: _rowExtent, child: Text(widget.label));
}

void _revealHitSemanticsTests() {
  testWidgets('a pinned header reports its natural scroll offset', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(
        MzSliver(delegate: _rows(100, header: true)),
        controller: controller,
      ),
    );
    controller.jumpTo(1000);
    await tester.pump();
    final header = _itemChild(tester, 'h');
    final render = _render(tester);
    expect((header.parentData! as MzSliverParentData).isPinned, isTrue);
    // Held at the top while the list scrolled 1000 past it, it still
    // scrolls from offset 0, as Flutter's pinned headers report.
    expect(render.childScrollOffset(header), 0);
    expect(render.childMainAxisPosition(header), 0);
  });

  testWidgets('rows clipped behind a held pinned header are not hit there', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(
        MzSliver(delegate: _rows(100, header: true)),
        controller: controller,
      ),
    );
    controller.jumpTo(1000);
    await tester.pump();
    final render = _render(tester);
    // Rows clip cleanly below the 50px pinned header by default: hit testing
    // skips the entire pinned header band, and hits rows below it.
    expect(render.rowsClippedAt(10, 0.1), isTrue);
    expect(render.rowsClippedAt(10, 49), isTrue);
    expect(render.rowsClippedAt(10, 55), isFalse);
    expect(render.rowsClippedAt(10, 300), isFalse);
  });

  group('showOnScreen', () {
    Widget tallRow(Key target, {bool reverse = false}) => _host(
      MzSliver(
        delegate: testIndexed(
          itemCount: 4,
          idAt: (i) => 'r$i',
          itemBuilder: (_, i) => i == 1
              ? SizedBox(
                  height: 2000,
                  child: Stack(
                    children: [
                      Positioned(
                        top: 900,
                        left: 0,
                        right: 0,
                        height: 40,
                        child: SizedBox(key: target),
                      ),
                    ],
                  ),
                )
              : const SizedBox(height: 100),
        ),
      ),
      reverse: reverse,
    );

    for (final reverse in [false, true]) {
      testWidgets(
        'reveals the descendant, not the whole item, in an item taller than '
        'the viewport${reverse ? ' (reversed)' : ''}',
        (tester) async {
          const target = ValueKey('target');
          await tester.pumpWidget(tallRow(target, reverse: reverse));
          tester.renderObject(find.byKey(target)).showOnScreen();
          await tester.pumpAndSettle();
          final rect = tester.getRect(find.byKey(target));
          expect(rect.top, greaterThanOrEqualTo(0));
          expect(rect.bottom, lessThanOrEqualTo(600));
        },
      );
    }

    testWidgets('a rect inside a pinned header needs no scroll', (
      tester,
    ) async {
      final controller = ScrollController(initialScrollOffset: 300);
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _host(
          MzSliver(delegate: _rows(40, header: true)),
          controller: controller,
        ),
      );
      tester.renderObject(find.text('h')).showOnScreen();
      await tester.pumpAndSettle();
      expect(controller.offset, 300);
    });

    for (final (rows, scrolled, place) in [
      (40, 300.0, Alignment.topCenter),
      (0, 0.0, Alignment.bottomCenter),
    ]) {
      testWidgets('typing into a field of a pinned header scrolls nothing, as '
          'the margin around its caret is no part of the header ($rows rows, '
          'scrolled by $scrolled)', (tester) async {
        final controller = ScrollController(initialScrollOffset: scrolled);
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: CustomScrollView(
                controller: controller,
                slivers: [
                  MzSliver(
                    delegate: testIndexed(
                      itemCount: rows + 1,
                      idAt: (i) => 'r$i',
                      kindAt: (i) =>
                          i == 0 ? TestRowKind.header : TestRowKind.item,
                      itemBuilder: (_, i) => i == 0
                          ? SizedBox(
                              height: 90,
                              child: Align(
                                alignment: place,
                                child: const TextField(),
                              ),
                            )
                          : const SizedBox(height: 50),
                    ),
                  ),
                  const SliverToBoxAdapter(child: SizedBox(height: 900)),
                ],
              ),
            ),
          ),
        );
        await tester.showKeyboard(find.byType(TextField));
        await tester.pumpAndSettle();
        for (final text in ['a', 'ab']) {
          tester.testTextInput.enterText(text);
          await tester.pumpAndSettle();
          expect(controller.offset, scrolled);
        }
      });
    }
  });

  testWidgets('changing mount-pacing settings keeps mounted rows', (
    tester,
  ) async {
    final inits = <String>[];
    Widget build({
      int? chunkedMountBudget,
      Duration? mountTimeBudget,
      bool includesLayout = false,
    }) => _host(
      MzSliver(
        // A fresh data object per build, as apps build it.
        delegate: _rows(60, builder: (_, i) => _Counted('r$i', inits)),
        pacing: MzMountPacing(
          chunkedMountBudget: chunkedMountBudget,
          mountTimeBudget: mountTimeBudget,
          mountBudgetIncludesLayout: includesLayout,
        ),
      ),
    );

    await tester.pumpWidget(build());
    await tester.pumpAndSettle();
    final mounted = inits.length;
    expect(mounted, greaterThan(12));

    await tester.pumpWidget(build(chunkedMountBudget: 100));
    await tester.pumpAndSettle();
    await tester.pumpWidget(
      build(mountTimeBudget: const Duration(milliseconds: 2)),
    );
    await tester.pumpAndSettle();
    await tester.pumpWidget(build());
    await tester.pumpAndSettle();
    expect(inits, hasLength(mounted));

    // Timing layout and paint too remounts nothing either: the list times
    // its rows itself, with no wrapper per row.
    await tester.pumpWidget(build(includesLayout: true));
    await tester.pumpAndSettle();
    final remounted = inits.length;
    expect(remounted, mounted);
    await tester.pumpWidget(
      build(includesLayout: true, chunkedMountBudget: 100),
    );
    await tester.pumpAndSettle();
    await tester.pumpWidget(
      build(
        includesLayout: true,
        mountTimeBudget: const Duration(milliseconds: 2),
      ),
    );
    await tester.pumpAndSettle();
    expect(inits, hasLength(remounted));
  });

  testWidgets('rows with a revision keep their content when the layout '
      'timing toggles', (tester) async {
    final inits = <String>[];
    Widget build({required bool includesLayout, required int revision}) =>
        _host(
          MzSliver(
            delegate: testIndexed(
              itemCount: 60,
              idAt: (i) => 'r$i',
              extentAt: (_) => _rowExtent,
              revisionAt: (_) => revision,
              itemBuilder: (_, i) => _Counted('r$i', inits),
            ),
            pacing: MzMountPacing(mountBudgetIncludesLayout: includesLayout),
          ),
        );

    await tester.pumpWidget(build(includesLayout: false, revision: 0));
    await tester.pumpAndSettle();
    final mounted = inits.length;
    expect(mounted, greaterThan(12));

    // No row remounts, revisioned ones included: the list times its rows
    // itself, with no wrapper per row.
    await tester.pumpWidget(build(includesLayout: true, revision: 0));
    await tester.pumpAndSettle();
    expect(inits, hasLength(mounted));

    // Nor later, on an unrelated update that changes the revisions.
    await tester.pumpWidget(build(includesLayout: true, revision: 1));
    await tester.pumpAndSettle();
    expect(inits, hasLength(mounted));
  });

  testWidgets('semantics visits the rows in the cache area', (tester) async {
    await tester.pumpWidget(_host(MzSliver(delegate: _rows(100))));
    final render = _render(tester);
    final visited = <int>[];
    render.visitChildrenForSemantics((child) {
      visited.add((child.parentData! as MzSliverParentData).itemIndex);
    });
    // Rows 0-11 are visible; 12-16 lie in the default 250 px cache area.
    expect(visited, containsAll(<int>[0, 11, 12, 16]));
    var mounted = 0;
    render.visitChildren((_) => mounted++);
    expect(visited, hasLength(mounted));
  });

  testWidgets('a pinned header is on top of the rows under it for semantics', (
    tester,
  ) async {
    // Assistive technology (and Flutter web with semantics on, which stacks
    // a later node over an earlier one) acts on the node on top at a point:
    // that must be the pinned header the row scrolled under, as painted.
    final semantics = tester.ensureSemantics();
    final taps = <String>[];
    await tester.pumpWidget(
      _host(
        MzSliver(
          delegate: _rows(
            100,
            header: true,
            builder: (_, i) {
              final label = i == 0 ? 'h' : 'r$i';
              return GestureDetector(
                onTap: () => taps.add(label),
                child: SizedBox(height: _rowExtent, child: Text(label)),
              );
            },
          ),
        ),
      ),
    );
    final position = tester.state<ScrollableState>(find.byType(Scrollable));
    position.position.jumpTo(_rowExtent * 3 + 20);
    await tester.pump();
    // r4 is partly under the pinned header.
    final header = tester.getRect(find.text('h'));
    expect(header.top, 0);
    expect(tester.getRect(find.text('r4')).top, lessThan(header.bottom));
    // The semantics root is in physical pixels.
    void tapAt(double y) => tester
        .binding
        .renderViews
        .single
        .owner!
        .semanticsOwner!
        .performActionAt(
          Offset(header.center.dx, y) * tester.view.devicePixelRatio,
          SemanticsAction.tap,
        );
    tapAt(header.bottom - 5);
    expect(taps, ['h']);
    // Below the header, the row there.
    tapAt(header.bottom + 15);
    expect(taps, ['h', 'r4']);
    semantics.dispose();
  });

  testWidgets(
    'semantics excludes non-pinned rows completely occluded behind stacked '
    'sticky headers and footers while preserving emerging and cache rows',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        // Stacked sticky header chain: outer header (item 0, depth 0, 50px) +
        // inner group header (item 1, depth 1, 50px) + data rows 2..48 (50px
        // each) + pinned section footer (item 49, depth 0, 50px).
        // Viewport height is 600px (from _host).
        const count = 50;
        const last = count - 1;
        final delegate = MzSliverChildBuilderDelegate(
          childCount: count,
          itemKindBuilder: (i) => switch (i) {
            0 => const MzSliverItemKind.header(level: 0),
            1 => const MzSliverItemKind.header(level: 1),
            last => const MzSliverItemKind.footer(level: 0),
            _ => MzSliverItemKind.item,
          },
          itemExtent: _rowExtent,
          builder: (_, i) {
            final label = switch (i) {
              0 => 'hdr0',
              1 => 'hdr1',
              last => 'ftr0',
              _ => 'row$i',
            };
            return SizedBox(
              height: _rowExtent,
              child: Semantics(
                container: true,
                label: label,
                child: Text(label),
              ),
            );
          },
        );

        final controller = ScrollController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          _host(MzSliver(delegate: delegate), controller: controller),
        );

        // Scroll by 120px:
        // - hdr0 pins at [0, 50], hdr1 pins at [50, 100] -> pinnedTopEnd = 100.
        // - ftr0 pins at [550, 600] -> pinnedBottomStart = 550.
        // - row2 (natural [100, 150]) -> [-20, 30]: straddles 0, completely
        //   behind hdr0 (childEnd=30 <= 100) -> MUST be excluded!
        // - row3 (natural [150, 200]) -> [30, 80]: completely behind hdr0+hdr1
        //   (childEnd=80 <= 100) -> MUST be excluded!
        // - row4 (natural [200, 250]) -> [80, 130]: partially emerging below
        //   hdr1 (childEnd=130 > 100) -> MUST be visited!
        // - row13 (natural [650, 700]) -> [530, 580]: partially visible above
        //   ftr0 (mainPosition=530 < 550) -> MUST be visited!
        // - row14 (natural [700, 750]) -> [580, 630]: straddles paintExtent=600,
        //   completely behind ftr0 (mainPosition=580 >= 550) -> MUST be excluded!
        // - row15 (natural [750, 800]) -> [630, 680]: offscreen trailing cache
        //   (mainPosition=630 >= 600) -> MUST stay visited for scroll-into-view!
        controller.jumpTo(120);
        await tester.pump();

        final render = _render(tester);
        final visited = <int>[];
        render.visitChildrenForSemantics((child) {
          visited.add((child.parentData! as MzSliverParentData).itemIndex);
        });

        // Completely occluded rows behind sticky headers and footer are excluded.
        expect(visited, isNot(contains(2)));
        expect(visited, isNot(contains(3)));
        expect(visited, isNot(contains(14)));

        // Emerging rows, fully visible rows, pinned headers/footer, and offscreen
        // trailing cache rows remain visited.
        expect(visited, containsAll(<int>[0, 1, count - 1, 4, 5, 13, 15]));

        // Scroll further to 300px so row2 (natural [100, 150] -> [-200, -150])
        // is strictly in the offscreen leading cache area (childEnd <= 0):
        // offscreen cache rows remain visited, while rows completely behind the
        // sticky header [0, 100] (row6 [0, 50], row7 [50, 100]) are excluded!
        controller.jumpTo(300);
        await tester.pump();
        visited.clear();
        render.visitChildrenForSemantics((child) {
          visited.add((child.parentData! as MzSliverParentData).itemIndex);
        });
        expect(visited, contains(2));
        expect(visited, isNot(contains(6)));
        expect(visited, isNot(contains(7)));
        expect(visited, containsAll(<int>[0, 1, count - 1, 8]));

        // SemanticsAction.scrollUp / scrollDown still scroll the viewport cleanly.
        final owner = tester.binding.renderViews.single.owner!.semanticsOwner!;
        SemanticsNode? findActionNode(SemanticsAction action) {
          SemanticsNode? match;
          void walk(SemanticsNode node) {
            if (node.getSemanticsData().hasAction(action)) {
              match = node;
              return;
            }
            node.visitChildren((c) {
              walk(c);
              return match == null;
            });
          }

          walk(owner.rootSemanticsNode!);
          return match;
        }

        final beforeUp = controller.offset;
        owner.performAction(
          findActionNode(SemanticsAction.scrollUp)!.id,
          SemanticsAction.scrollUp,
        );
        await tester.pumpAndSettle();
        expect(controller.offset, greaterThan(beforeUp));

        final beforeDown = controller.offset;
        owner.performAction(
          findActionNode(SemanticsAction.scrollDown)!.id,
          SemanticsAction.scrollDown,
        );
        await tester.pumpAndSettle();
        expect(controller.offset, lessThan(beforeDown));
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets('semantics excludes non-pinned rows completely occluded behind a '
      'preceding pinned sliver overlap', (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox(
            width: 400,
            height: 600,
            child: CustomScrollView(
              controller: controller,
              slivers: [
                const SliverAppBar(
                  pinned: true,
                  toolbarHeight: 80,
                  title: Text('Pinned Bar'),
                ),
                MzSliver(
                  delegate: _rows(
                    40,
                    builder: (_, i) => SizedBox(
                      height: _rowExtent,
                      child: Semantics(
                        container: true,
                        label: 'item$i',
                        child: Text('item$i'),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      // Scroll 120px: SliverAppBar pins at [0, 80] -> constraints.overlap = 80.
      // MzSliver scrollOffset = 40 + overlap = 80:
      // item0 natural [0, 50] -> mainPosition = -40, childEnd = 10 <= 80 -> excluded!
      // item1 natural [50, 100] -> mainPosition = 10, childEnd = 60 <= 80 -> excluded!
      // item2 natural [100, 150] -> mainPosition = 60, childEnd = 110 > 80 -> visited!
      controller.jumpTo(120);
      await tester.pump();

      final render = _render(tester);
      expect(render.constraints.overlap, closeTo(80, 0.5));
      final visited = <int>[];
      render.visitChildrenForSemantics((child) {
        visited.add((child.parentData! as MzSliverParentData).itemIndex);
      });
      expect(visited, isNot(contains(0)));
      expect(visited, isNot(contains(1)));
      expect(visited, containsAll(<int>[2, 3]));
    } finally {
      semantics.dispose();
    }
  });

  group('diagnostics', () {
    testWidgets('the render tree lists the items by index', (tester) async {
      await tester.pumpWidget(_host(MzSliver(delegate: _rows(100))));
      final render = _render(tester);
      final children = render.debugDescribeChildren();
      var mounted = 0;
      render.visitChildren((_) => mounted++);
      expect(children, hasLength(mounted));
      expect(children.first.name, 'child with index 0');
      expect(render.toStringDeep(), contains('child with index 12'));
      expect(
        render.toStringDeep(),
        contains('parentData: itemIndex=3; mainAxisOffset=150.0'),
      );
    });

    testWidgets('debugFillProperties describes the configuration', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(MzSliver(delegate: _rows(10), scrollAnchoring: true)),
      );
      final description = _render(tester).toStringShallow();
      expect(description, contains('sliverLayout: '));
      expect(description, contains('data: '));
      expect(description, contains('scrollAnchoring'));
      expect(description, contains('textDirection: ltr'));
      expect(description, contains('totalExtent: 500.0'));
    });

    testWidgets('the element describes its items and pacing', (tester) async {
      await tester.pumpWidget(_host(MzSliver(delegate: _rows(100))));
      final element = tester.element(find.byType(RawMzSliver));
      final children = element.debugDescribeChildren();
      var mounted = 0;
      element.visitChildren((_) => mounted++);
      expect(children, hasLength(mounted));
      expect(children.first.name, 'item 0');
      expect(element.toStringShallow(), contains('mounted items: $mounted'));
    });

    test('debugAssertAllMzSliverVarsUnset catches a changed variable', () {
      final installed = debugMzSliverMountClock;
      debugMzSliverMountClock = () => 0;
      try {
        expect(
          () => debugAssertAllMzSliverVarsUnset('changed'),
          throwsFlutterError,
        );
      } finally {
        debugMzSliverMountClock = installed;
      }
    });
  });

  group('hit testing follows paint', () {
    Future<RenderMzSliver> pumpReorderable(
      WidgetTester tester, {
      bool reverse = false,
    }) async {
      await tester.pumpWidget(
        _host(MzSliver(delegate: _rows(30)), reverse: reverse),
      );
      final render = _render(tester);
      return render..reorderPaint = MzSliverReorderPaint(render);
    }

    bool hits(WidgetTester tester, Offset at, String label) {
      final target = tester.renderObject(find.text(label));
      final result = HitTestResult();
      tester.binding.hitTestInView(result, at, tester.view.viewId);
      return result.path.any((entry) => identical(entry.target, target));
    }

    testWidgets(
      'a pinned footer yields instead of colliding over a pinned header',
      (tester) async {
        final taps = <String>[];
        final controller = ScrollController();
        addTearDown(controller.dispose);
        Widget bar(String id) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => taps.add(id),
          child: SizedBox(height: 40, child: Text(id)),
        );
        await tester.pumpWidget(
          MaterialApp(
            home: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 400,
                // Shorter than the two bars (80px): the header + a 10px row
                // fit, so the header pins and the footer yields instead of
                // overlapping the header and stealing its hit tests.
                height: 60,
                child: CustomScrollView(
                  controller: controller,
                  slivers: [
                    MzSliver(
                      delegate: testRows([
                        TestRow.header(id: 'h', builder: (_) => bar('h')),
                        for (var i = 0; i < 10; i++)
                          TestRow.item(
                            id: 'r$i',
                            parent: 'h',
                            builder: (_) =>
                                SizedBox(height: 10, child: Text('r$i')),
                          ),
                        TestRow.footer(
                          id: 'f',
                          parent: 'h',
                          builder: (_) => bar('f'),
                        ),
                      ]),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        controller.jumpTo(50);
        await tester.pump();
        expect(tester.getRect(find.text('h')).top, 0);
        expect(tester.getRect(find.text('h')).bottom, 40);
        // Footer yields (stays at natural 90.0), never overlapping header.
        expect(tester.getRect(find.text('f')).top, greaterThanOrEqualTo(40));
        await tester.tapAt(const Offset(200, 30));
        await tester.tapAt(const Offset(200, 10));
        expect(taps, ['h', 'h']);
      },
    );

    testWidgets('a displaced row is hit where it paints', (tester) async {
      final render = await pumpReorderable(tester);
      final r2 = tester.getCenter(find.text('r2'));
      final r3 = tester.getCenter(find.text('r3'));
      // r3 moves up over the lower half of r2 and paints over it.
      render.reorderPaint!.setItemDisplacement(3, 0, -30);
      await tester.pump();
      expect(tester.getCenter(find.text('r3')), r3 - const Offset(0, 30));
      final overlap = r2 + const Offset(0, 10);
      expect(hits(tester, overlap, 'r3'), isTrue);
      expect(hits(tester, overlap, 'r2'), isFalse);
      // Where r3 was laid out but no longer paints, nothing of it is hit.
      expect(hits(tester, r3 + const Offset(0, 20), 'r3'), isFalse);
    });

    testWidgets('semantics rects follow a displaced row', (tester) async {
      final semantics = tester.ensureSemantics();
      final render = await pumpReorderable(tester);
      Rect rectOf(String label) {
        final node = tester.getSemantics(find.text(label));
        return MatrixUtils.transformRect(
          node.transform ?? Matrix4.identity(),
          node.rect,
        );
      }

      final before = rectOf('r3');
      render.reorderPaint!.setItemDisplacement(3, 0, -30);
      await tester.pump();
      expect(rectOf('r3'), before.shift(const Offset(0, -30)));
      // The layer fast path (a change between two non-zero displacements)
      // updates semantics too.
      render.reorderPaint!.setItemDisplacement(3, 0, -20);
      await tester.pump();
      expect(rectOf('r3'), before.shift(const Offset(0, -20)));
      semantics.dispose();
    });

    testWidgets('a hidden drag source is not hit', (tester) async {
      final render = await pumpReorderable(tester);
      final at = tester.getCenter(find.text('r2'));
      expect(hits(tester, at, 'r2'), isTrue);
      render.reorderPaint!.setItemSourceMode(2, MzDragSourceMode.hidden, 1);
      await tester.pump();
      expect(render.paintsChild(_itemChild(tester, 'r2')), isFalse);
      expect(hits(tester, at, 'r2'), isFalse);
    });

    testWidgets('reversed: a row displaced into view at the edge paints', (
      tester,
    ) async {
      final render = await pumpReorderable(tester, reverse: true);
      // Rows 0-11 fill the 600 px viewport from the bottom up; row 13 is
      // mounted in the cache area, 50 px past the top edge.
      final r13 = find.text('r13', skipOffstage: false);
      final child = _itemChild(tester, 'r13');
      expect(render.paintsChild(child), isFalse);
      // Moved 60 px down on screen, it shows its lower 10 px.
      render.reorderPaint!.setItemDisplacement(13, 0, 60);
      await tester.pump();
      expect(render.paintsChild(child), isTrue);
      expect(tester.getRect(r13).bottom, closeTo(10, 0.01));
    });

    testWidgets('reversed: dividers move with their displaced rows', (
      tester,
    ) async {
      const divider = MzSliverDivider(color: Color(0xFF123456));
      await tester.pumpWidget(
        _host(
          MzSliver(
            delegate: _rows(30),
            layout: const MzListLayout(spacing: 10, divider: divider),
          ),
          reverse: true,
        ),
      );
      final render = _render(tester);
      render.reorderPaint = MzSliverReorderPaint(render);
      List<Rect> dividers() {
        final rects = <Rect>[];
        expect(
          render,
          paints..everything((method, arguments) {
            if (method == #drawRect &&
                (arguments[1] as Paint).color.toARGB32() ==
                    divider.color.toARGB32()) {
              rects.add(arguments[0] as Rect);
            }
            return true;
          }),
        );
        return rects..sort((a, b) => a.top.compareTo(b.top));
      }

      final before = dividers();
      render.reorderPaint!.setItemDisplacement(2, 0, 30);
      await tester.pump();
      final after = dividers();
      // Row 2's divider (between rows 2 and 3) moves 30 down on screen,
      // with its row; the others stay.
      final moved = after.where((r) => !before.contains(r)).toList();
      expect(moved, hasLength(1));
      expect(before, contains(moved.single.shift(const Offset(0, -30))));
    });
  });

  group('layout transition', () {
    const grid = MzGridLayout(
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 4,
        mainAxisExtent: 40,
      ),
    );
    Widget transitionHost(MzSliverLayout layout, {bool tickers = true}) =>
        TickerMode(
          enabled: tickers,
          child: _host(
            MzSliver(
              delegate: _rows(40, extent: 40),
              layout: layout,
              layoutTransition: const AnimationStyle(
                duration: Duration(milliseconds: 300),
                curve: Curves.linear,
              ),
            ),
          ),
        );

    testWidgets('hit testing and localToGlobal follow the sliding row', (
      tester,
    ) async {
      await tester.pumpWidget(transitionHost(const MzListLayout()));
      final listPlace = tester.getTopLeft(find.text('r5'));
      await tester.pumpWidget(transitionHost(grid));
      await tester.pump(const Duration(milliseconds: 150));
      final mid = tester.getTopLeft(find.text('r5'));
      // Grid: r5 is row 1, column 1 (cells 100 wide, 40 tall).
      const end = Offset(100, 40);
      expect(mid.dx, closeTo((listPlace.dx + end.dx) / 2, 20));
      expect(mid.dy, closeTo((listPlace.dy + end.dy) / 2, 20));
      final result = HitTestResult();
      tester.binding.hitTestInView(
        result,
        mid + const Offset(5, 5),
        tester.view.viewId,
      );
      final r5 = tester.renderObject(find.text('r5'));
      expect(result.path.any((e) => identical(e.target, r5)), isTrue);
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('r5')), end);
    });

    testWidgets('pauses with TickerMode', (tester) async {
      await tester.pumpWidget(
        transitionHost(const MzListLayout(), tickers: false),
      );
      final listPlace = tester.getTopLeft(find.text('r5'));
      await tester.pumpWidget(transitionHost(grid, tickers: false));
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.binding.transientCallbackCount, 0);
      expect(tester.getTopLeft(find.text('r5')), listPlace);
      await tester.pumpWidget(transitionHost(grid));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('r5')), const Offset(100, 40));
    });

    testWidgets('stops when the list leaves the tree', (tester) async {
      await tester.pumpWidget(transitionHost(const MzListLayout()));
      await tester.pumpWidget(transitionHost(grid));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpWidget(const SizedBox());
      expect(tester.binding.transientCallbackCount, 0);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('the clip layer goes once no item pins', (tester) async {
    await tester.pumpWidget(_host(MzSliver(delegate: _rows(30, header: true))));
    expect(_render(tester).debugSelfClipLayer, isNotNull);
    await tester.pumpWidget(_host(MzSliver(delegate: _rows(30))));
    expect(_render(tester).debugSelfClipLayer, isNull);
  });

  testWidgets('geometry queries before the layout after a data change', (
    tester,
  ) async {
    await tester.pumpWidget(_host(MzSliver(delegate: _rows(10))));
    final render = _render(tester)..data = _rows(20);
    expect(render.itemBox(15).mainEnd, 0);
    final paint = MzSliverReorderPaint(render);
    expect(paint.naturalMainOffsetOf(20), 500);
    expect(paint.constraintsForItemAt(15), isNull);
    await tester.pump();
    expect(render.itemBox(15).main, 750);
  });

  testWidgets('a ghost reuses its opacity layer across drag frames', (
    tester,
  ) async {
    await tester.pumpWidget(_host(MzSliver(delegate: _rows(30))));
    final render = _render(tester);
    render.reorderPaint = MzSliverReorderPaint(render)
      ..setItemSourceMode(2, MzDragSourceMode.ghost, 0.5);
    await tester.pump();
    final data = _itemChild(tester, 'r2').parentData! as MzSliverParentData;
    final layer = data.ghostLayer.layer;
    expect(layer, isNotNull);
    render.markNeedsPaint();
    await tester.pump();
    expect(data.ghostLayer.layer, same(layer));
  });

  testWidgets('a row the pinned slivers leave too little room for shows its '
      'end at the viewport end', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final keys = [for (var i = 0; i < 40; i++) GlobalKey()];
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            height: 100,
            child: CustomScrollView(
              controller: controller,
              slivers: [
                // 80 of the viewport's 100 pinned before the list's rows
                // of 40.
                const PinnedHeaderSliver(child: SizedBox(height: 80)),
                MzSliver.list(
                  children: [
                    for (final key in keys) SizedBox(key: key, height: 40),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    for (final (from, to) in [(1200.0, 26), (400.0, 9)]) {
      controller.jumpTo(from);
      await tester.pump();
      keys[to].currentContext!.findRenderObject()!.showOnScreen();
      await tester.pump();
      // Partly under the pinned sliver, but whole in the viewport.
      expect(tester.getRect(find.byKey(keys[to])).top, 60);
    }
  });
}
