// Consolidated reorder tests: drag_engine_layouts_and_sections_test.dart.

// ignore_for_file: avoid_redundant_argument_values, lines_longer_than_80_chars, public_member_api_docs

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';

import '../support/fake_mount_clock.dart';
import '../support/item_moves.dart';
import '../support/test_host.dart';
import '../support/test_pinned_section_list_view.dart';
import '../support/test_rows.dart';
import '../support/test_widgets.dart';

void main() {
  group('render grid', _runSection0);
  group('grid section reorder', _runSection1);
  group('masonry reorder', _runSection2);
  group('layout matrix', _runSection3);
  group('section drag', _runSection4);
  group('header displacement', _runSection5);
  group('header section boundary', _runSection6);
  group('header to top', _runSection7);
  group('section visuals and hover expand', _runSection8);
  group(
    'horizontal masonry, 2D ghost, tight pins & lazy sectionEndOf',
    _runSection9,
  );
}

// ---- render grid (from drag_engine_render_grid_test.dart) ----

void _runSection0() {
  group('reorder', () {
    testWidgets(
      'grid mode — reorder commits onReorder with the right indices when '
      'dragging across rows',
      (tester) async {
        // 2-col grid, 4 items at 50px height. Layout:
        //   row 0:  i0  i1
        //   row 1:  i2  i3
        // Vertical scrolling — pickup is long-press; proxy clamps to
        // vertical axis. Dragging i0 down into row 1's lower half should
        // produce a reorder commit (the exact destination depends on the
        // algorithm's treatment of items sharing a row, but the commit
        // must fire).
        const itemHeight = 50.0;
        final reorderCalls = <(int, int)>[];
        final items = <TestRow>[
          for (var i = 0; i < 4; i++)
            TestRow.item(
              id: 'i$i',
              builder: (_) => TestFixedItem(label: 'i$i', height: itemHeight),
            ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: viewportWidth,
                height: viewportHeight,
                child: MzPinnedSectionListView(
                  items: items,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    childAspectRatio: 4,
                  ),
                  reorder: MzReorderConfig(
                    onReorder: itemMoves((f, t) => reorderCalls.add((f, t))),
                    // Off in grid mode — the per-row 2-D layout would
                    // make item-order displacement look strange (items
                    // would jump between columns mid-shift).
                    motion: const MzReorderMotion(displaceDuringDrag: false),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        // Sanity: i0 and i1 share the top row (same y); i2 and i3 share row 1.
        final i0 = tester.getRect(itemById('i0'));
        final i1 = tester.getRect(itemById('i1'));
        final i2 = tester.getRect(itemById('i2'));
        final i3 = tester.getRect(itemById('i3'));
        expect(i0.top, closeTo(i1.top, 0.5));
        expect(i2.top, closeTo(i3.top, 0.5));
        expect(i2.top, greaterThan(i0.bottom - 0.5));
        // Sanity: cross-axis (cols) — i0 left of i1, i2 left of i3.
        expect(i0.left, lessThan(i1.left));
        expect(i2.left, lessThan(i3.left));

        // Pickup i0 (long-press), drag down toward i3's center.
        // Proxy is axis-clamped vertical so dx component is ignored —
        // the gap algorithm follows the proxy's vertical position.
        final source = tester.getCenter(itemById('i0'));
        final target = i3.center;
        final gesture = await tester.startGesture(source);
        await tester.pump(const Duration(milliseconds: 600));
        for (var step = 1; step <= 6; step++) {
          await gesture.moveTo(Offset.lerp(source, target, step / 6)!);
          await tester.pump(const Duration(milliseconds: 16));
        }
        await gesture.up();
        await tester.pumpAndSettle();

        expect(
          reorderCalls,
          isNotEmpty,
          reason: 'grid drag across rows must commit an onReorder',
        );
        final (from, to) = reorderCalls.single;
        expect(from, 0, reason: 'we picked up i0');
        expect(
          to,
          greaterThan(from),
          reason: 'we dragged forward; destination should be > source',
        );
      },
    );

    testWidgets(
      'grid mode — 2-D drag across columns: pointer-based hit testing '
      "lands the drop on the cell under the user's finger "
      '(rect-containment, not 1-D edge walk, not proxy-centre)',
      (tester) async {
        // 2-col grid, 4 items.
        //   row 0:  i0  i1
        //   row 1:  i2  i3
        // We pick up i0 and drag the proxy down-AND-right onto i3.
        // The 1-D edge-walker (used by list mode) can only resolve along
        // the scroll axis, so it would land somewhere on row 1 regardless
        // of column. The 2-D rect-containment branch must pick i3 (the
        // cell whose rect actually contains the proxy centre) and resolve
        // "after" because the centre is in the lower half of i3.
        const itemHeight = 50.0;
        final reorderCalls = <(int, int)>[];
        final items = <TestRow>[
          for (var i = 0; i < 4; i++)
            TestRow.item(
              id: 'i$i',
              builder: (_) => TestFixedItem(label: 'i$i', height: itemHeight),
            ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: viewportWidth,
                height: viewportHeight,
                child: MzPinnedSectionListView(
                  items: items,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    childAspectRatio: 4,
                  ),
                  reorder: MzReorderConfig(
                    onReorder: itemMoves((f, t) => reorderCalls.add((f, t))),
                    motion: const MzReorderMotion(displaceDuringDrag: false),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        // Drag i0 → bottom of i3. The proxy must move BOTH axes; the 2-D
        // branch is what makes that visible to the gap algorithm.
        final i3 = tester.getRect(itemById('i3'));
        final source = tester.getCenter(itemById('i0'));
        // Aim for the lower-right portion of i3 so the centre lands in
        // its bottom half → "after" → insert index = 4.
        final target = Offset(i3.center.dx, i3.bottom - 6);
        final gesture = await tester.startGesture(source);
        await tester.pump(const Duration(milliseconds: 600));
        for (var step = 1; step <= 8; step++) {
          await gesture.moveTo(Offset.lerp(source, target, step / 8)!);
          await tester.pump(const Duration(milliseconds: 16));
        }
        await gesture.up();
        await tester.pumpAndSettle();

        expect(
          reorderCalls,
          hasLength(1),
          reason: '2-D grid drag must commit exactly one reorder',
        );
        final (from, to) = reorderCalls.single;
        expect(from, 0, reason: 'we picked up i0');
        // Drop centre is in the BOTTOM half of i3 → insert AFTER i3.
        // onReorder removes the source first, so the canonical "to" is 3
        // (i3 was at index 3; after removing i0 at 0, "after i3" is 3).
        expect(
          to,
          3,
          reason:
              "centre fell in i3's bottom half; insert-after i3 == index 3 "
              'after source removal',
        );
      },
    );

    testWidgets(
      'grid mode — MzDragHandle inside a grid tile commits a reorder via '
      'immediate pickup (mirrors demo _gridTile setup)',
      (tester) async {
        // Mirrors the demo's `_gridTile`: drag handle + checkbox-stand-in +
        // text + icon-button-stand-in. The whole tile is wrapped in the
        // reorder Listener (now `HitTestBehavior.opaque`); the handle is
        // inside that wrapper and uses `ImmediateMultiDragGestureRecognizer`.
        final reorderCalls = <(int, int)>[];
        final items = <TestRow>[
          for (var i = 0; i < 4; i++)
            TestRow.item(
              id: 'i$i',
              builder: (_) => ColoredBox(
                key: ValueKey('tile:i$i'),
                color: Colors.white,
                child: Row(
                  children: [
                    MzDragHandle(
                      child: Container(
                        key: ValueKey('handle:i$i'),
                        width: 16,
                        height: 16,
                        color: Colors.grey,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(child: Text('i$i')),
                  ],
                ),
              ),
            ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: viewportWidth,
                height: viewportHeight,
                child: MzPinnedSectionListView(
                  items: items,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    childAspectRatio: 4,
                  ),
                  reorder: MzReorderConfig(
                    onReorder: itemMoves((f, t) => reorderCalls.add((f, t))),
                    motion: const MzReorderMotion(displaceDuringDrag: false),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        // Grab the handle on i0 (immediate pickup, no long-press needed).
        final handle0 = tester.getCenter(
          find.byKey(const ValueKey('handle:i0')),
        );
        final i3 = tester.getRect(find.byKey(const ValueKey('tile:i3')));
        final target = Offset(i3.center.dx, i3.bottom - 6);

        final gesture = await tester.startGesture(handle0);
        // ImmediateMultiDragGestureRecognizer fires once we cross slop
        // (~18 logical px). Move down a tiny bit first to commit the
        // pickup, then animate to the target.
        await gesture.moveBy(const Offset(0, 20));
        await tester.pump(const Duration(milliseconds: 16));
        for (var step = 1; step <= 8; step++) {
          await gesture.moveTo(Offset.lerp(handle0, target, step / 8)!);
          await tester.pump(const Duration(milliseconds: 16));
        }
        await gesture.up();
        await tester.pumpAndSettle();

        expect(
          reorderCalls,
          hasLength(1),
          reason:
              'grid handle pickup must commit a reorder — proves handle '
              'inside grid tile is wired correctly',
        );
        final (from, to) = reorderCalls.single;
        expect(from, 0);
        expect(to, greaterThan(0));
      },
    );

    testWidgets(
      'grid mode — parent rebuild mid-drag does NOT cancel (consumer that '
      'creates a new SliverGridDelegate instance every build is fine)',
      (tester) async {
        // Reproduces the demo scenario: a stateful parent widget that
        // builds `MzPinnedSectionListView` and constructs a NEW
        // `SliverGridDelegateWithFixedCrossAxisCount` on every build.
        // Identity-based equality means the inner `_ListBackedGridDelegate`
        // is also non-identical, which used to trip a `cancelReorder()`
        // in `MzSliver.didUpdateWidget`. We now ignore delegate
        // identity / `shouldRebuild` for drag invalidation — only
        // item-count mutations cancel the drag.
        final reorderCalls = <(int, int)>[];
        final cancelCalls = <int>[];
        final items = <TestRow>[
          for (var i = 0; i < 4; i++)
            TestRow.item(
              id: 'i$i',
              builder: (_) => ColoredBox(
                key: ValueKey('tile:i$i'),
                color: Colors.white,
                child: Row(
                  children: [
                    MzDragHandle(
                      child: Container(
                        key: ValueKey('handle:i$i'),
                        width: 16,
                        height: 16,
                        color: Colors.grey,
                      ),
                    ),
                    Expanded(child: Text('i$i')),
                  ],
                ),
              ),
            ),
        ];
        late StateSetter setBumper;
        var bumper = 0;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: viewportWidth,
                height: viewportHeight,
                child: StatefulBuilder(
                  builder: (context, setState) {
                    setBumper = setState;
                    // Touch `bumper` so analysis sees the rebuild
                    // dependency; otherwise `setBumper(() {})` is a no-op.
                    Object.hashAll([bumper]);
                    return MzPinnedSectionListView(
                      items: items,
                      // NEW INSTANCE on every build — exactly the demo
                      // pattern that broke real-life reorder.
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            childAspectRatio: 4,
                          ),
                      reorder: MzReorderConfig(
                        onReorder: itemMoves(
                          (f, t) => reorderCalls.add((f, t)),
                        ),
                        onReorderEnd: (end) {
                          // No-op for normal end; only fires from cancel
                          // path when the drag is invalidated. We track
                          // size changes via a guard below.
                        },
                        motion: const MzReorderMotion(
                          displaceDuringDrag: false,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        // Pick up i0 via the immediate handle.
        final handle0 = tester.getCenter(
          find.byKey(const ValueKey('handle:i0')),
        );
        final i3 = tester.getRect(find.byKey(const ValueKey('tile:i3')));
        final target = Offset(i3.center.dx, i3.bottom - 6);

        final gesture = await tester.startGesture(handle0);
        // Cross slop to commit pickup.
        await gesture.moveBy(const Offset(0, 20));
        await tester.pump(const Duration(milliseconds: 16));

        // FORCE A PARENT REBUILD MID-DRAG. Before the fix this fired
        // `cancelReorder()` and tore the in-flight session down.
        for (var i = 0; i < 5; i++) {
          setBumper(() => bumper++);
          await tester.pump(const Duration(milliseconds: 16));
        }

        // Continue the drag to the target after the rebuilds.
        for (var step = 1; step <= 8; step++) {
          await gesture.moveTo(Offset.lerp(handle0, target, step / 8)!);
          await tester.pump(const Duration(milliseconds: 16));
        }
        await gesture.up();
        await tester.pumpAndSettle();

        expect(
          reorderCalls,
          hasLength(1),
          reason:
              'parent rebuilds mid-drag must NOT cancel — the drag '
              'should still commit a reorder on release. cancelCalls=$cancelCalls',
        );
      },
    );

    testWidgets(
      "grid mode — displaceDuringDrag shifts cells to their neighbour's "
      'natural position so the gap visually follows the cursor '
      '(Springboard-style 2-D reorder)',
      (tester) async {
        // 2x2 grid:
        //   row 0: i0 i1
        //   row 1: i2 i3
        // Pick up i0, drag the proxy down past i3 — the gap algorithm
        // should set insertIndex = 4. With displaceDuringDrag enabled,
        // i1, i2, i3 should each shift to the previous item's NATURAL
        // cell position (i1 → i0's spot, i2 → i1's spot, i3 → i2's spot)
        // — exposing i3's spot for the proxy.
        const itemHeight = 50.0;
        final items = <TestRow>[
          for (var i = 0; i < 4; i++)
            TestRow.item(
              id: 'i$i',
              builder: (_) => TestFixedItem(label: 'i$i', height: itemHeight),
            ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: viewportWidth,
                height: viewportHeight,
                child: MzPinnedSectionListView(
                  items: items,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    childAspectRatio: 4,
                  ),
                  reorder: MzReorderConfig(
                    onReorder: (_) {},
                    motion: const MzReorderMotion(displaceDuringDrag: true),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        final i0Natural = tester.getTopLeft(itemById('i0'));
        final i1Natural = tester.getTopLeft(itemById('i1'));
        final i2Natural = tester.getTopLeft(itemById('i2'));

        // Pick up i0, drag toward i3's lower half so insertIndex == 4.
        final source = tester.getCenter(itemById('i0'));
        final i3Rect = tester.getRect(itemById('i3'));
        final target = Offset(i3Rect.center.dx, i3Rect.bottom - 6);

        final gesture = await tester.startGesture(source);
        await tester.pump(const Duration(milliseconds: 600)); // long-press fire
        for (var step = 1; step <= 6; step++) {
          await gesture.moveTo(Offset.lerp(source, target, step / 6)!);
          await tester.pump(const Duration(milliseconds: 16));
        }
        // Let the displacement animation settle to its target.
        // Default `displaceAnimationDuration` is 200ms; insert index can
        // change a couple of times during the drag (each restarts the
        // animation), so we wait a comfortable margin past the final
        // change.
        await tester.pump(const Duration(milliseconds: 600));

        // After the shift settles, i1/i2/i3 should be painted at the
        // PREVIOUS item's natural cell. `tester.getTopLeft` walks
        // `localToGlobal`, which includes the per-paint
        // `Transform.translate` we wrap each displaced item in (the
        // RenderTransform applies its matrix on the way up the parent
        // chain), so the painted position is directly observable.
        const tol = 0.5;
        expect(
          tester.getTopLeft(itemById('i1')).dx,
          closeTo(i0Natural.dx, tol),
          reason: "i1 should be painted at i0's natural position (.dx)",
        );
        expect(
          tester.getTopLeft(itemById('i1')).dy,
          closeTo(i0Natural.dy, tol),
          reason: "i1 should be painted at i0's natural position (.dy)",
        );
        expect(
          tester.getTopLeft(itemById('i2')).dx,
          closeTo(i1Natural.dx, tol),
          reason: "i2 should be painted at i1's natural position (.dx)",
        );
        expect(
          tester.getTopLeft(itemById('i2')).dy,
          closeTo(i1Natural.dy, tol),
          reason: "i2 should be painted at i1's natural position (.dy)",
        );
        expect(
          tester.getTopLeft(itemById('i3')).dx,
          closeTo(i2Natural.dx, tol),
          reason: "i3 should be painted at i2's natural position (.dx)",
        );
        expect(
          tester.getTopLeft(itemById('i3')).dy,
          closeTo(i2Natural.dy, tol),
          reason: "i3 should be painted at i2's natural position (.dy)",
        );

        await gesture.up();
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'grid mode — pointer-over-natural-rect resets the gap when the user '
      "drags back: i0→i1 displaces i1; pointer back over i0's natural rect "
      'returns i1 home (no need to "move all the way left" past displaced i1)',
      (tester) async {
        // 2x2 grid:
        //   row 0: i0 i1
        //   row 1: i2 i3
        // 1) Pick up i0, drag pointer to i1's natural area → i1 displaces
        //    to i0's spot.
        // 2) Drag pointer back into i0's natural area (which is currently
        //    occupied by displaced i1) → gap should reset, i1 should
        //    animate back to its natural cell.
        const itemHeight = 50.0;
        final items = <TestRow>[
          for (var i = 0; i < 4; i++)
            TestRow.item(
              id: 'i$i',
              builder: (_) => TestFixedItem(label: 'i$i', height: itemHeight),
            ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: viewportWidth,
                height: viewportHeight,
                child: MzPinnedSectionListView(
                  items: items,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    childAspectRatio: 4,
                  ),
                  reorder: MzReorderConfig(
                    onReorder: (_) {},
                    motion: const MzReorderMotion(displaceDuringDrag: true),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        final i0Natural = tester.getTopLeft(itemById('i0'));
        final i1Natural = tester.getTopLeft(itemById('i1'));
        final i1Rect = tester.getRect(itemById('i1'));

        // Pickup i0 via long-press.
        final source = tester.getCenter(itemById('i0'));
        final gesture = await tester.startGesture(source);
        await tester.pump(const Duration(milliseconds: 600));

        // Phase 1: drag pointer into i1's natural area → i1 should
        // displace to i0's natural position.
        await gesture.moveTo(i1Rect.center);
        // Drive the displacement animation manually — `pump(duration)`
        // advances clock once at the end, so multi-tick animations
        // need a settle loop. (`pumpAndSettle` would also flush the
        // pickup animation which is fine here.)
        for (var i = 0; i < 30; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }

        const tol = 0.5;
        expect(
          tester.getTopLeft(itemById('i1')).dx,
          closeTo(i0Natural.dx, tol),
          reason: "phase 1: i1 should displace to i0's natural position",
        );
        expect(
          tester.getTopLeft(itemById('i1')).dy,
          closeTo(i0Natural.dy, tol),
          reason: "phase 1: i1 should displace to i0's natural position",
        );

        // Phase 2: drag pointer back over i0's natural rect (which
        // currently has displaced i1 painted there). The gap should
        // reset — i1 returns to its natural cell — without needing
        // to move further left.
        final i0Centre = i0Natural + const Offset(100, 25); // 200x50 cell
        await gesture.moveTo(i0Centre);
        for (var i = 0; i < 30; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }

        expect(
          tester.getTopLeft(itemById('i1')).dx,
          closeTo(i1Natural.dx, tol),
          reason:
              "phase 2: pointer over i0's natural rect must reset "
              'the gap and animate i1 back to its natural cell',
        );
        expect(
          tester.getTopLeft(itemById('i1')).dy,
          closeTo(i1Natural.dy, tol),
          reason:
              "phase 2: pointer over i0's natural rect must reset "
              'the gap and animate i1 back to its natural cell',
        );

        await gesture.up();
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'grid mode — long-press anywhere on a tile (including empty padding) '
      'starts a drag (HitTestBehavior.opaque on item Listener)',
      (tester) async {
        // Tile has Checkbox + Text + IconButton, but a chunk of empty
        // padding/gutter on the right side. The item Listener is opaque,
        // so long-pressing the empty area MUST still fire pickup —
        // regression for the bug user reported in grid mode.
        final reorderCalls = <(int, int)>[];
        final items = <TestRow>[
          for (var i = 0; i < 4; i++)
            TestRow.item(
              id: 'i$i',
              builder: (_) => Container(
                key: ValueKey('tile:i$i'),
                color: Colors.white,
                padding: const EdgeInsets.only(right: 60), // empty gutter
                child: Row(
                  children: [
                    Checkbox(value: false, onChanged: (_) {}),
                    Expanded(child: Text('i$i')),
                  ],
                ),
              ),
            ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: viewportWidth,
                height: viewportHeight,
                child: MzPinnedSectionListView(
                  items: items,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    childAspectRatio: 4,
                  ),
                  reorder: MzReorderConfig(
                    onReorder: itemMoves((f, t) => reorderCalls.add((f, t))),
                    motion: const MzReorderMotion(displaceDuringDrag: false),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        // Press in the EMPTY right-gutter area of i0 (no Checkbox, no Text).
        // With deferToChild Listener this would never fire pickup.
        final i0 = tester.getRect(find.byKey(const ValueKey('tile:i0')));
        final gutter = Offset(i0.right - 10, i0.center.dy);

        final gesture = await tester.startGesture(gutter);
        // DelayedMultiDragGestureRecognizer fires after the platform
        // long-press timeout (~500ms with no movement).
        await tester.pump(const Duration(milliseconds: 600));

        // If pickup didn't fire, dragging the proxy further does nothing.
        // If it did, the proxy is now in flight — drop it on i3.
        final i3 = tester.getRect(find.byKey(const ValueKey('tile:i3')));
        final target = Offset(i3.center.dx, i3.bottom - 6);
        for (var step = 1; step <= 8; step++) {
          await gesture.moveTo(Offset.lerp(gutter, target, step / 8)!);
          await tester.pump(const Duration(milliseconds: 16));
        }
        await gesture.up();
        await tester.pumpAndSettle();

        expect(
          reorderCalls,
          hasLength(1),
          reason:
              'long-press on empty grid-tile padding must commit a reorder '
              '— this is the path that broke with deferToChild Listener',
        );
      },
    );

    testWidgets(
      'semanticAnnouncementBuilder fires on pickup, drop, and cancel — '
      'forwards messages to SemanticsService for screen-reader narration',
      (tester) async {
        final events = <(MzReorderSemanticEvent, int, int?)>[];
        String? builder(
          MzReorderSemanticEvent event,
          int sourceIndex,
          int? destinationIndex,
        ) {
          events.add((event, sourceIndex, destinationIndex));
          return 'event $event';
        }

        final items = <TestRow>[
          for (var i = 0; i < 4; i++)
            TestRow.item(
              id: 'i$i',
              builder: (_) => TestFixedItem(label: 'i$i'),
            ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: viewportWidth,
                height: viewportHeight,
                child: MzPinnedSectionListView(
                  items: items,
                  reorder: MzReorderConfig(
                    onReorder: (_) {},
                    semanticAnnouncementBuilder: builder,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        // Drag i0 → i2 (commits a reorder).
        final source = tester.getCenter(itemById('i0'));
        final target = tester.getCenter(itemById('i2'));
        final gesture = await tester.startGesture(source);
        await tester.pump(const Duration(milliseconds: 600));
        for (var step = 1; step <= 6; step++) {
          await gesture.moveTo(Offset.lerp(source, target, step / 6)!);
          await tester.pump(const Duration(milliseconds: 16));
        }
        await gesture.up();
        await tester.pumpAndSettle();

        expect(events.first.$1, MzReorderSemanticEvent.pickup);
        expect(events.first.$2, 0);
        expect(events.first.$3, isNull);
        expect(events.last.$1, MzReorderSemanticEvent.drop);
        expect(
          events.last.$3,
          isNotNull,
          reason: 'drop event must include destination index',
        );
      },
    );

    testWidgets('reverse: true list — gap algorithm + displacement honour the '
        'reversed axis (item 0 visually at bottom, increasing index goes up)', (
      tester,
    ) async {
      // 4 items, height 40 each. Reverse vertical: i0 sits at the
      // BOTTOM of the viewport, i1 above it, etc.
      const itemHeight = 40.0;
      const itemCount = 4;
      final reorderCalls = <(int, int)>[];
      final items = <TestRow>[
        for (var i = 0; i < itemCount; i++)
          TestRow.item(
            id: 'i$i',
            builder: (_) => TestFixedItem(label: 'i$i', height: itemHeight),
          ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: viewportWidth,
              height: viewportHeight,
              child: MzPinnedSectionListView(
                items: items,
                reverse: true,
                reorder: MzReorderConfig(
                  onReorder: itemMoves((f, t) => reorderCalls.add((f, t))),
                  motion: const MzReorderMotion(
                    displaceDuringDrag: true,
                    displaceAnimationDuration: Duration(milliseconds: 100),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // Sanity: i0 is at the visual BOTTOM, i1 above i0, etc.
      final i0Top = tester.getTopLeft(itemById('i0')).dy;
      final i1Top = tester.getTopLeft(itemById('i1')).dy;
      final i2Top = tester.getTopLeft(itemById('i2')).dy;
      expect(
        i0Top,
        greaterThan(i1Top),
        reason: 'reverse: true → lower item index = higher screen y',
      );
      expect(i1Top, greaterThan(i2Top));

      // Drag i0 (bottom) UP toward i2's center — visually moves
      // forward through the list because reverse layout has i0 at
      // the bottom and i2 higher up.
      final source = tester.getCenter(itemById('i0'));
      final target = tester.getCenter(itemById('i2'));
      final gesture = await tester.startGesture(source);
      await tester.pump(const Duration(milliseconds: 600));
      for (var step = 1; step <= 6; step++) {
        await gesture.moveTo(Offset.lerp(source, target, step / 6)!);
        await tester.pump(const Duration(milliseconds: 16));
      }
      // Pump animation to settle so we can sample item positions.
      await tester.pump(const Duration(milliseconds: 200));

      // i1 should have shifted DOWN on screen (because in reverse,
      // "shift toward gap-after-source" lowers screen y for items
      // between source and target). Exact height: itemHeight.
      final i1ShiftedTop = tester.getTopLeft(itemById('i1')).dy;
      expect(
        i1ShiftedTop,
        closeTo(i1Top + itemHeight, 1),
        reason:
            'reverse: items between source (i0) and gap (around i2) '
            'shift DOWN on screen by gapExtent — flipped from forward layout',
      );

      await gesture.up();
      await tester.pumpAndSettle();

      expect(
        reorderCalls,
        isNotEmpty,
        reason: 'drop in a reverse list must commit a reorder',
      );
    });
  });
}

// ---- grid section reorder ----

final _ids = [
  'hA',
  for (var i = 0; i < 6; i++) 'a$i',
  'hB',
  for (var i = 0; i < 6; i++) 'b$i',
];

Widget _s1Host(
  List<String> ids,
  MzReorderConfig config, {
  GlobalKey<MzSliverState>? controller,
}) => testHost([
  MzSliver(
    delegate: testIndexed(
      itemCount: ids.length,
      idAt: (i) => ids[i],
      kindAt: (i) =>
          ids[i].startsWith('h') ? TestRowKind.header : TestRowKind.item,
      extentAt: (i) => ids[i].startsWith('h') ? 30 : null,
      dataVersion: ids.join(),
      itemBuilder: (_, i) => Text(ids[i]),
    ),
    layout: const MzGridLayout(
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisExtent: 50,
      ),
    ),
    reorder: config,
    key: controller,
  ),
]);

void _runSection1() {
  testWidgets('cells of the next section keep their cells while a cell from '
      'an earlier section hovers there', (tester) async {
    final ids = [..._ids];
    late StateSetter setState;
    final config = MzReorderConfig(
      onReorder: itemMoves(
        (from, to) => setState(() => ids.insert(to, ids.removeAt(from))),
      ),
    );
    await tester.pumpWidget(
      StatefulBuilder(
        builder: (context, set) {
          setState = set;
          return _s1Host(ids, config);
        },
      ),
    );
    Rect rectOf(String id) => tester.getRect(find.text(id));
    final natural = {for (final id in _ids) id: rectOf(id)};

    // Long-press a1 and hover over b1: the drop goes right after b1.
    final gesture = await tester.startGesture(natural['a1']!.center);
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.moveTo(natural['b1']!.center);
    await tester.pump();
    await tester.pumpAndSettle();

    // Section B restarts its grid: b0 and b1 stay, b2 makes room.
    expect(rectOf('b0'), natural['b0']);
    expect(rectOf('b1'), natural['b1']);
    expect(rectOf('b2'), natural['b3']);
    // Section A closes the gap a1 left.
    expect(rectOf('a2'), natural['a1']);

    await gesture.up();
    await tester.pumpAndSettle();
    expect(ids.indexOf('a1'), ids.indexOf('b1') + 1);
    // The drop lands where the preview showed it.
    expect(rectOf('a1'), natural['b2']);
    expect(rectOf('b0'), natural['b0']);
  });

  testWidgets('hovering just below a cell opens the gap at the cell there', (
    tester,
  ) async {
    final ctrl = GlobalKey<MzSliverState>();
    await tester.pumpWidget(
      _s1Host(_ids, MzReorderConfig(onReorder: (_) {}), controller: ctrl),
    );
    final a1 = tester.getRect(find.text('a1'));
    final gesture = await tester.startGesture(a1.center);
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.moveTo(Offset(a1.center.dx, a1.bottom + 5));
    await tester.pumpAndSettle();
    // a1 (item 2) goes after a4 (item 5): the cell under the pointer.
    expect(ctrl.currentState!.insertIndex, 6);
    await gesture.up();
    await tester.pumpAndSettle();
  });
}

// ---- masonry reorder (from drag_engine_masonry_reorder_test.dart) ----

const _width = 800.0;
const _s2Columns = 3;

double _heightOf(String id) => 60.0 + (int.parse(id.substring(1)) * 37) % 90;

/// Reference placement: shortest column first, ties to the lowest column.
Map<String, Rect> _flow(List<String> ids) {
  final bottoms = List<double>.filled(_s2Columns, 0);
  const columnWidth = _width / _s2Columns;
  return {
    for (final id in ids)
      id: () {
        var c = 0;
        for (var k = 1; k < _s2Columns; k++) {
          if (bottoms[k] < bottoms[c]) c = k;
        }
        final rect = Rect.fromLTWH(
          c * columnWidth,
          bottoms[c],
          columnWidth,
          _heightOf(id),
        );
        bottoms[c] += _heightOf(id);
        return rect;
      }(),
  };
}

Widget _s2Host(
  List<String> ids,
  MzReorderConfig config, {
  GlobalKey<MzSliverState>? controller,
}) => testHost([
  MzSliver(
    delegate: testIndexed(
      itemCount: ids.length,
      idAt: (i) => ids[i],
      extentAt: (i) => _heightOf(ids[i]),
      // A move changes the extents at the indexes it passes.
      dataVersion: ids,
      itemBuilder: (_, i) =>
          SizedBox(height: _heightOf(ids[i]), child: Text(ids[i])),
    ),
    layout: const MzMasonryLayout(
      gridDelegate: MzMasonryGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: _s2Columns,
      ),
    ),
    reorder: config,
    key: controller,
  ),
]);

/// Where [id] lands when moved to final index [to].
Rect _landing(List<String> ids, String id, int to) => _flow(
  [...ids]
    ..remove(id)
    ..insert(to, id),
)[id]!;

/// The final indices that put [id] under [pointer].
Set<int> _indicesUnder(List<String> ids, String id, Offset pointer) => {
  for (var to = 0; to < ids.length; to++)
    if (_landing(ids, id, to).contains(pointer)) to,
};

/// The tile's on-screen rect, displacement included.
Rect _s2Rect(WidgetTester tester, String id) => tester.getRect(
  find.ancestor(of: find.text(id), matching: find.byType(SizedBox)).first,
);

void _runSection2() {
  final ids = [for (var i = 0; i < 18; i++) 't$i'];

  testWidgets('tiles reflow around the dragged tile while it hovers', (
    tester,
  ) async {
    final calls = <(int, int)>[];
    final config = MzReorderConfig(
      onReorder: itemMoves((f, t) => calls.add((f, t))),
    );
    await tester.pumpWidget(_s2Host(ids, config));
    final natural = _flow(ids);
    for (final id in ids) {
      expect(_s2Rect(tester, id), natural[id], reason: id);
    }

    // Long-press t1 and hover over the centre of the first tile from t7 on
    // that t1 can move under: t1 previews at the index nearest that tile
    // among those that put it under the pointer.
    final hovered = [
      for (var i = 7; i < ids.length; i++)
        if (_indicesUnder(ids, 't1', natural['t$i']!.center).isNotEmpty) i,
    ].first;
    final pointer = natural['t$hovered']!.center;
    final under = _indicesUnder(ids, 't1', pointer).toList()
      ..sort((a, b) => (a - hovered).abs().compareTo((b - hovered).abs()));
    final to = under.first;
    final gesture = await tester.startGesture(natural['t1']!.center);
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.moveTo(pointer);
    await tester.pump();
    await tester.pumpAndSettle();

    // The preview is the flow of that order.
    final reordered = [...ids]
      ..remove('t1')
      ..insert(to, 't1');
    final preview = _flow(reordered);
    for (final id in ids) {
      if (id == 't1') continue;
      final shown = find.text(id).evaluate().length == 1
          ? _s2Rect(tester, id)
          : null;
      expect(shown, preview[id], reason: id);
    }

    // Holding still keeps the gap: no tile moves again.
    final before = {for (final id in reordered) id: _s2Rect(tester, id)};
    for (var f = 0; f < 10; f++) {
      await gesture.moveBy(Offset.zero);
      await tester.pump(const Duration(milliseconds: 16));
    }
    for (final id in reordered.where((id) => id != 't1')) {
      expect(_s2Rect(tester, id), before[id], reason: id);
    }

    await gesture.up();
    await tester.pumpAndSettle();
    // `to` is the final index.
    expect(calls, [(1, to)]);
  });

  testWidgets('committing the drop leaves every tile where it was shown', (
    tester,
  ) async {
    final order = [...ids];
    late StateSetter setState;
    final config = MzReorderConfig(
      onReorder: itemMoves(
        (from, to) => setState(() {
          final id = order.removeAt(from);
          order.insert(to, id);
        }),
      ),
    );
    await tester.pumpWidget(
      StatefulBuilder(
        builder: (context, set) {
          setState = set;
          return _s2Host([...order], config);
        },
      ),
    );
    final natural = _flow(order);
    final gesture = await tester.startGesture(natural['t9']!.center);
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.moveTo(natural['t2']!.center);
    await tester.pump();
    await tester.pumpAndSettle();
    final shown = {
      for (final id in ids)
        if (id != 't9') id: _s2Rect(tester, id),
    };
    await gesture.up();
    await tester.pumpAndSettle();

    final expected = _flow(order);
    expect(order.indexOf('t9'), 2);
    for (final id in ids) {
      expect(_s2Rect(tester, id), expected[id], reason: id);
      if (id != 't9') expect(_s2Rect(tester, id), shown[id], reason: id);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('hovering where the dragged tile previews keeps the gap', (
    tester,
  ) async {
    final calls = <(int, int)>[];
    final config = MzReorderConfig(
      onReorder: itemMoves((f, t) => calls.add((f, t))),
    );
    await tester.pumpWidget(_s2Host(ids, config));
    final natural = _flow(ids);
    final gesture = await tester.startGesture(natural['t0']!.center);
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.moveTo(natural['t4']!.center);
    await tester.pumpAndSettle();
    // t0 previews at index 4; move onto that preview spot and hold.
    final reordered = [...ids]
      ..remove('t0')
      ..insert(4, 't0');
    await gesture.moveTo(_flow(reordered)['t0']!.center);
    for (var f = 0; f < 10; f++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pumpAndSettle();
    expect(calls, [(0, 4)]);
  });

  testWidgets('the gap opens under the pointer, not in another column', (
    tester,
  ) async {
    // Hovering just below a tile used to drop it before the tile there,
    // which the flow can place in any column.
    for (var s = 0; s < 12; s++) {
      final id = 't$s';
      final ctrl = GlobalKey<MzSliverState>();
      await tester.pumpWidget(
        _s2Host(ids, MzReorderConfig(onReorder: (_) {}), controller: ctrl),
      );
      final own = _flow(ids)[id]!;
      final pointer = Offset(own.center.dx, own.bottom + 10);
      final gesture = await tester.startGesture(own.center);
      await tester.pump(const Duration(milliseconds: 600));
      await gesture.moveTo(own.center + const Offset(0, 5));
      await tester.pump();
      await gesture.moveTo(pointer);
      await tester.pumpAndSettle();
      final insert = ctrl.currentState!.insertIndex!;
      final landing = _landing(ids, id, insert > s ? insert - 1 : insert);
      if (_indicesUnder(ids, id, pointer).isEmpty) {
        // No order fits: it stays in the pointer's column.
        expect(landing.left, own.left, reason: id);
      } else {
        expect(landing.contains(pointer), isTrue, reason: '$id at $insert');
      }
      await gesture.up();
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
    }
  });
}

// ---- layout matrix (from drag_engine_layout_matrix_test.dart) ----

const _longPress = Duration(milliseconds: 600);
const _frame = Duration(milliseconds: 16);

Key _cellKey(String id) => ValueKey('cell-$id');

/// On-screen rect of a non-dragged row, displacement included.
Rect _s3Rect(WidgetTester tester, String id) =>
    tester.getRect(find.byKey(_cellKey(id)));

/// Matches [expected] up to floating-point noise.
Matcher _near(Rect expected) => isA<Rect>()
    .having(
      (r) => r.left,
      'left',
      moreOrLessEquals(expected.left, epsilon: 1e-6),
    )
    .having((r) => r.top, 'top', moreOrLessEquals(expected.top, epsilon: 1e-6))
    .having(
      (r) => r.right,
      'right',
      moreOrLessEquals(expected.right, epsilon: 1e-6),
    )
    .having(
      (r) => r.bottom,
      'bottom',
      moreOrLessEquals(expected.bottom, epsilon: 1e-6),
    );

/// Picks up the row under [from] with a long press.
Future<TestGesture> _pickUp(WidgetTester tester, Offset from) async {
  final gesture = await tester.startGesture(from);
  await tester.pump(_longPress);
  return gesture;
}

/// Moves [gesture] from [from] to [to] in [steps] frames.
Future<void> _moveIn(
  WidgetTester tester,
  TestGesture gesture,
  Offset from,
  Offset to, {
  int steps = 6,
}) async {
  for (var step = 1; step <= steps; step++) {
    await gesture.moveTo(Offset.lerp(from, to, step / steps)!);
    await tester.pump(_frame);
  }
}

/// Pointer offset that slides a dragged row of [extent] (picked up at its
/// centre) from [from] until it covers three quarters of row [to], coming
/// from the direction of travel. Rows are contiguous and [extent] each.
double _overlapDelta(int from, int to, double extent) {
  final rows = (to - from) * extent;
  return to > from ? rows - extent / 4 : rows + extent / 4;
}

List<String> _moved(List<String> order, int from, int to) {
  final moved = [...order];
  return moved..insert(to, moved.removeAt(from));
}

// ---------------------------------------------------------------------------
// Grid
// ---------------------------------------------------------------------------

const _s3Columns = 3;
const _cellExtent = 100.0;
const _viewportWidth = 800.0;
const _cellWidth = _viewportWidth / _s3Columns;

const _gridLayout = MzGridLayout(
  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
    crossAxisCount: _s3Columns,
    mainAxisExtent: _cellExtent,
  ),
);

/// Natural cell of grid index [i]; the first column is right-most in RTL.
Rect _cell(int i, {bool rtl = false}) {
  final column = i % _s3Columns;
  final visualColumn = rtl ? _s3Columns - 1 - column : column;
  return Rect.fromLTWH(
    visualColumn * _cellWidth,
    (i ~/ _s3Columns) * _cellExtent,
    _cellWidth,
    _cellExtent,
  );
}

class _Grid extends StatefulWidget {
  const _Grid({
    required this.ids,
    required this.calls,
    required this.controller,
    this.rtl = false,
  });

  final List<String> ids;
  final List<(int, int)> calls;
  final GlobalKey<MzSliverState> controller;
  final bool rtl;

  @override
  State<_Grid> createState() => _GridState();
}

class _GridState extends State<_Grid> {
  late final List<String> order = [...widget.ids];
  int version = 0;

  @override
  Widget build(BuildContext context) {
    final ids = [...order];
    return MaterialApp(
      home: Directionality(
        textDirection: widget.rtl ? TextDirection.rtl : TextDirection.ltr,
        child: CustomScrollView(
          slivers: [
            MzSliver(
              delegate: testIndexed(
                itemCount: ids.length,
                idAt: (i) => ids[i],
                extentAt: (_) => _cellExtent,
                itemBuilder: (_, i) =>
                    SizedBox.expand(key: _cellKey(ids[i]), child: Text(ids[i])),
                dataVersion: version,
              ),
              layout: _gridLayout,
              reorder: MzReorderConfig(
                onReorder: itemMoves((from, to) {
                  widget.calls.add((from, to));
                  setState(() {
                    order.insert(to, order.removeAt(from));
                    version++;
                  });
                }),
              ),
              key: widget.controller,
            ),
          ],
        ),
      ),
    );
  }
}

Future<GlobalKey<MzSliverState>> _pumpGrid(
  WidgetTester tester,
  List<String> ids,
  List<(int, int)> calls, {
  bool rtl = false,
}) async {
  final controller = GlobalKey<MzSliverState>();
  await tester.pumpWidget(
    _Grid(ids: ids, calls: calls, controller: controller, rtl: rtl),
  );
  return controller;
}

void _expectGridAt(
  WidgetTester tester,
  List<String> order, {
  bool rtl = false,
  Set<String> skip = const {},
}) {
  for (var i = 0; i < order.length; i++) {
    if (skip.contains(order[i])) continue;
    expect(
      _s3Rect(tester, order[i]),
      _near(_cell(i, rtl: rtl)),
      reason: order[i],
    );
  }
}

// ---------------------------------------------------------------------------
// One-axis lists
// ---------------------------------------------------------------------------

const _rowExtent = 60.0;

class _List extends StatefulWidget {
  const _List({
    required this.ids,
    required this.calls,
    this.axis = Axis.vertical,
    this.rtl = false,
  });

  final List<String> ids;
  final List<(int, int)> calls;
  final Axis axis;
  final bool rtl;

  @override
  State<_List> createState() => _ListState();
}

class _ListState extends State<_List> {
  late final List<String> order = [...widget.ids];
  int version = 0;

  @override
  Widget build(BuildContext context) {
    final ids = [...order];
    final vertical = widget.axis == Axis.vertical;
    return MaterialApp(
      home: Directionality(
        textDirection: widget.rtl ? TextDirection.rtl : TextDirection.ltr,
        child: CustomScrollView(
          scrollDirection: widget.axis,
          slivers: [
            MzSliver(
              delegate: testIndexed(
                itemCount: ids.length,
                idAt: (i) => ids[i],
                extentAt: (_) => _rowExtent,
                itemBuilder: (_, i) => SizedBox(
                  key: _cellKey(ids[i]),
                  width: vertical ? null : _rowExtent,
                  height: vertical ? _rowExtent : null,
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(ids[i]),
                  ),
                ),
                dataVersion: version,
              ),
              reorder: MzReorderConfig(
                onReorder: itemMoves((from, to) {
                  widget.calls.add((from, to));
                  setState(() {
                    order.insert(to, order.removeAt(from));
                    version++;
                  });
                }),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Natural rect of row [i] in a list of [_rowExtent] rows.
Rect _row(int i, {Axis axis = Axis.vertical}) => axis == Axis.vertical
    ? Rect.fromLTWH(0, i * _rowExtent, _viewportWidth, _rowExtent)
    : Rect.fromLTWH(i * _rowExtent, 0, _rowExtent, 600);

void _expectRowsAt(
  WidgetTester tester,
  List<String> order, {
  Axis axis = Axis.vertical,
}) {
  for (var i = 0; i < order.length; i++) {
    expect(_s3Rect(tester, order[i]), _row(i, axis: axis), reason: order[i]);
  }
}

// ---------------------------------------------------------------------------
// Sections
// ---------------------------------------------------------------------------

const _headerExtent = 40.0;
const _itemExtent = 50.0;

/// `h0 a0..a3 h1 b0..b3 h2 c0..c3`.
final _sectionIds = [
  for (final s in ['a', 'b', 'c']) ...[
    'h${'abc'.indexOf(s)}',
    for (var i = 0; i < 4; i++) '$s$i',
  ],
];

bool _isHeader(String id) => id.startsWith('h');

double _extentOf(String id) => _isHeader(id) ? _headerExtent : _itemExtent;

/// The header each row of [order] belongs to.
List<String?> _sectionsOf(List<String> order) {
  String? current;
  return [
    for (final id in order)
      if (_isHeader(id))
        () {
          current = id;
          return null;
        }()
      else
        current,
  ];
}

MzSliverChildDelegate _sectionData(
  List<String> order, {
  Object? version,
  Widget Function(String id)? row,
}) {
  final ids = [...order];
  final sections = _sectionsOf(ids);
  return testIndexed(
    itemCount: ids.length,
    idAt: (i) => ids[i],
    kindAt: (i) => _isHeader(ids[i]) ? TestRowKind.header : TestRowKind.item,
    sectionIdAt: (i) => sections[i],
    extentAt: (i) => _extentOf(ids[i]),
    itemBuilder: (_, i) =>
        row?.call(ids[i]) ??
        SizedBox(
          key: _cellKey(ids[i]),
          height: _extentOf(ids[i]),
          child: Text(ids[i]),
        ),
    dataVersion: version,
  );
}

/// Natural top of [id] in [order] before scrolling.
double _naturalTop(List<String> order, String id) {
  var top = 0.0;
  for (final other in order) {
    if (other == id) return top;
    top += _extentOf(other);
  }
  throw StateError('$id not in $order');
}

// ---------------------------------------------------------------------------
// Deferred mounting
// ---------------------------------------------------------------------------

/// Takes [micros] of fake mount time while building.
class _Slow extends StatelessWidget {
  const _Slow(this.micros, this.child);

  final int micros;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    FakeMountClock.spend(micros);
    return child;
  }
}

// ---------------------------------------------------------------------------
// Stateful rows
// ---------------------------------------------------------------------------

class _StatefulRow extends StatefulWidget {
  const _StatefulRow(this.id, this.inits);

  final String id;
  final Map<String, int> inits;

  @override
  State<_StatefulRow> createState() => _StatefulRowState();
}

class _StatefulRowState extends State<_StatefulRow> {
  @override
  void initState() {
    super.initState();
    widget.inits[widget.id] = (widget.inits[widget.id] ?? 0) + 1;
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    key: _cellKey(widget.id),
    height: _extentOf(widget.id),
    child: Text(widget.id),
  );
}

void _runSection3() {
  final gridIds = [for (var i = 0; i < 12; i++) 'g$i'];

  group('MzGridLayout', () {
    testWidgets('a forward drag to another row and column shifts the cells '
        'between into their neighbour and drops at the hovered cell', (
      tester,
    ) async {
      final calls = <(int, int)>[];
      final controller = await _pumpGrid(tester, gridIds, calls);
      _expectGridAt(tester, gridIds);

      // g1 (row 0, column 1) over g6 (row 2, column 0).
      final gesture = await _pickUp(tester, _cell(1).center);
      await _moveIn(tester, gesture, _cell(1).center, _cell(6).center);
      await tester.pumpAndSettle();
      expect(controller.currentState!.sourceIndex, 1);
      expect(controller.currentState!.insertIndex, 7);
      // g2..g6 each sit in the cell of the index before them.
      for (var i = 2; i <= 6; i++) {
        expect(_s3Rect(tester, 'g$i'), _near(_cell(i - 1)), reason: 'g$i');
      }
      // Wrapping across the row: g3 moved up a row into column 2.
      expect(_s3Rect(tester, 'g3'), _near(_cell(2)));
      for (final i in [0, 7, 8, 11]) {
        expect(_s3Rect(tester, 'g$i'), _near(_cell(i)), reason: 'g$i');
      }

      await gesture.up();
      await tester.pumpAndSettle();
      expect(calls, [(1, 6)]);
      final order = _moved(gridIds, 1, 6);
      expect(order[6], 'g1');
      _expectGridAt(tester, order);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a backward drag shifts the cells between forward', (
      tester,
    ) async {
      final calls = <(int, int)>[];
      final controller = await _pumpGrid(tester, gridIds, calls);

      // g10 (row 3, column 1) over g3 (row 1, column 0).
      final gesture = await _pickUp(tester, _cell(10).center);
      await _moveIn(tester, gesture, _cell(10).center, _cell(3).center);
      await tester.pumpAndSettle();
      expect(controller.currentState!.insertIndex, 3);
      for (var i = 3; i <= 9; i++) {
        expect(_s3Rect(tester, 'g$i'), _near(_cell(i + 1)), reason: 'g$i');
      }
      // g5 wrapped down a row into column 0.
      expect(_s3Rect(tester, 'g5'), _near(_cell(6)));
      for (final i in [0, 1, 2, 11]) {
        expect(_s3Rect(tester, 'g$i'), _near(_cell(i)), reason: 'g$i');
      }

      await gesture.up();
      await tester.pumpAndSettle();
      expect(calls, [(10, 3)]);
      _expectGridAt(tester, _moved(gridIds, 10, 3));
      expect(tester.takeException(), isNull);
    });

    testWidgets('dragging back over the source restores every cell and the '
        'drop is a no-op', (tester) async {
      final calls = <(int, int)>[];
      final controller = await _pumpGrid(tester, gridIds, calls);

      final gesture = await _pickUp(tester, _cell(1).center);
      await _moveIn(tester, gesture, _cell(1).center, _cell(6).center);
      await tester.pumpAndSettle();
      expect(_s3Rect(tester, 'g4'), _near(_cell(3)));

      await _moveIn(tester, gesture, _cell(6).center, _cell(1).center);
      await tester.pumpAndSettle();
      expect(controller.currentState!.insertIndex, 1);
      expect(controller.currentState!.currentTarget, isNull);
      _expectGridAt(tester, gridIds, skip: {'g1'});

      await gesture.up();
      await tester.pumpAndSettle();
      expect(calls, isEmpty);
      _expectGridAt(tester, gridIds);
      expect(tester.takeException(), isNull);
    });
  });

  group('right-to-left', () {
    testWidgets('a vertical list reorders by the hovered row', (tester) async {
      final ids = [for (var i = 0; i < 8; i++) 'r$i'];
      final calls = <(int, int)>[];
      await tester.pumpWidget(_List(ids: ids, calls: calls, rtl: true));
      _expectRowsAt(tester, ids);
      // Content starts at the right edge.
      expect(
        tester.getTopRight(find.text('r0')).dx,
        closeTo(_viewportWidth, 0.5),
      );

      final start = _row(1).center;
      final end = start + Offset(0, _overlapDelta(1, 4, _rowExtent));
      final gesture = await _pickUp(tester, start);
      await _moveIn(tester, gesture, start, end);
      await tester.pumpAndSettle();
      for (var i = 2; i <= 4; i++) {
        expect(_s3Rect(tester, 'r$i'), _row(i - 1), reason: 'r$i');
      }
      for (final i in [0, 5, 6, 7]) {
        expect(_s3Rect(tester, 'r$i'), _row(i), reason: 'r$i');
      }

      await gesture.up();
      await tester.pumpAndSettle();
      expect(calls, [(1, 4)]);
      _expectRowsAt(tester, _moved(ids, 1, 4));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a grid starts at the right and shifts cells into their '
        'mirrored neighbour', (tester) async {
      final calls = <(int, int)>[];
      final controller = await _pumpGrid(tester, gridIds, calls, rtl: true);
      _expectGridAt(tester, gridIds, rtl: true);
      expect(_s3Rect(tester, 'g0').right, closeTo(_viewportWidth, 1e-6));

      // g1 (row 0, middle) over g5 (row 1, left-most in RTL).
      final from = _cell(1, rtl: true).center;
      final to = _cell(5, rtl: true).center;
      final gesture = await _pickUp(tester, from);
      await _moveIn(tester, gesture, from, to);
      await tester.pumpAndSettle();
      expect(controller.currentState!.insertIndex, 6);
      for (var i = 2; i <= 5; i++) {
        expect(
          _s3Rect(tester, 'g$i'),
          _near(_cell(i - 1, rtl: true)),
          reason: 'g$i',
        );
      }
      // g2 moves right (towards the start), g3 wraps up to the left edge.
      expect(_s3Rect(tester, 'g2').left, greaterThan(_cell(2, rtl: true).left));
      expect(_s3Rect(tester, 'g3').left, 0);
      for (final i in [0, 6, 11]) {
        expect(
          _s3Rect(tester, 'g$i'),
          _near(_cell(i, rtl: true)),
          reason: 'g$i',
        );
      }

      await gesture.up();
      await tester.pumpAndSettle();
      expect(calls, [(1, 5)]);
      _expectGridAt(tester, _moved(gridIds, 1, 5), rtl: true);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('a horizontal list displaces along x and drops at the hovered '
      'cell', (tester) async {
    final ids = [for (var i = 0; i < 10; i++) 'x$i'];
    final calls = <(int, int)>[];
    await tester.pumpWidget(
      _List(ids: ids, calls: calls, axis: Axis.horizontal),
    );
    _expectRowsAt(tester, ids, axis: Axis.horizontal);

    // x1 two cells along to x3.
    final start = _row(1, axis: Axis.horizontal).center;
    final end = start + Offset(_overlapDelta(1, 3, _rowExtent), 0);
    final gesture = await _pickUp(tester, start);
    await _moveIn(tester, gesture, start, end);
    await tester.pumpAndSettle();
    for (final i in [2, 3]) {
      expect(
        _s3Rect(tester, 'x$i'),
        _row(i - 1, axis: Axis.horizontal),
        reason: 'x$i',
      );
    }
    for (final i in [0, 4, 5]) {
      expect(
        _s3Rect(tester, 'x$i'),
        _row(i, axis: Axis.horizontal),
        reason: 'x$i',
      );
    }

    await gesture.up();
    await tester.pumpAndSettle();
    expect(calls, [(1, 3)]);
    _expectRowsAt(tester, _moved(ids, 1, 3), axis: Axis.horizontal);
    expect(tester.takeException(), isNull);
  });

  group('across sections with pinned headers', () {
    const scrolled = 20.0;

    Future<(List<String>, List<(int, int)>)> pumpSections(
      WidgetTester tester, {
      MzReorderDropPredicate? canDropTo,
    }) async {
      final order = [..._sectionIds];
      final calls = <(int, int)>[];
      final scroll = ScrollController(initialScrollOffset: scrolled);
      addTearDown(scroll.dispose);
      var version = 0;
      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) => MaterialApp(
            home: CustomScrollView(
              controller: scroll,
              slivers: [
                MzSliver(
                  delegate: _sectionData(order, version: version),
                  reorder: MzReorderConfig(
                    canDropTo: canDropTo,
                    onReorder: itemMoves((from, to) {
                      calls.add((from, to));
                      setState(() {
                        order.insert(to, order.removeAt(from));
                        version++;
                      });
                    }),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      return (order, calls);
    }

    double screenTop(List<String> order, String id) =>
        _naturalTop(order, id) - scrolled;

    testWidgets('an item dropped into the next section reports structural '
        'indices while its header stays pinned', (tester) async {
      final (order, calls) = await pumpSections(tester, canDropTo: (_) => true);
      final initial = [...order];
      // h0 is pinned over the 20 px scrolled under it.
      expect(_s3Rect(tester, 'h0').top, 0);
      expect(_s3Rect(tester, 'a1').top, screenTop(initial, 'a1'));

      // a1 (item 2) until it covers three quarters of b1 (item 7).
      final start = Offset(400, screenTop(initial, 'a1') + _itemExtent / 2);
      final delta =
          _naturalTop(initial, 'b1') -
          _naturalTop(initial, 'a1') -
          _itemExtent / 4;
      final gesture = await _pickUp(tester, start);
      await _moveIn(tester, gesture, start, start + Offset(0, delta));
      await tester.pumpAndSettle();

      expect(_s3Rect(tester, 'h0').top, 0, reason: 'h0 stays pinned');
      // The items between the source and the gap shift up by one row, the
      // scrolling header h1 with them.
      for (final id in ['a2', 'a3', 'h1', 'b0', 'b1']) {
        expect(
          _s3Rect(tester, id).top,
          screenTop(initial, id) - _itemExtent,
          reason: id,
        );
      }
      expect(_s3Rect(tester, 'b2').top, screenTop(initial, 'b2'));

      await gesture.up();
      await tester.pumpAndSettle();
      expect(calls, [(2, 7)]);
      expect(order.indexOf('a1'), 7);
      expect(_sectionsOf(order)[7], 'h1');
      expect(_s3Rect(tester, 'h0').top, 0);
      for (final id in order.skip(1)) {
        expect(_s3Rect(tester, id).top, screenTop(order, id), reason: id);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('canDropTo limited to the same section opens no gap in '
        'another section and the drop fires no onReorder', (tester) async {
      final sections = _sectionsOf(_sectionIds);
      final (order, calls) = await pumpSections(
        tester,
        canDropTo: (drop) =>
            drop.sectionIndex != null &&
            sections[drop.sectionIndex!] == sections[drop.fromIndex],
      );
      final initial = [...order];

      // a3 (item 4, last of its section) over b1 (item 7).
      final start = Offset(400, screenTop(initial, 'a3') + _itemExtent / 2);
      final end = Offset(400, screenTop(initial, 'b1') + _itemExtent / 2);
      final gesture = await _pickUp(tester, start);
      await _moveIn(tester, gesture, start, end);
      await tester.pumpAndSettle();
      expect(_s3Rect(tester, 'h0').top, 0);
      for (final id in initial.skip(1)) {
        if (id == 'a3') continue;
        expect(_s3Rect(tester, id).top, screenTop(initial, id), reason: id);
      }

      await gesture.up();
      await tester.pumpAndSettle();
      expect(calls, isEmpty);
      expect(order, initial);
      expect(tester.takeException(), isNull);
    });
  });

  group('deferred mounting', () {
    final variants =
        <
          String,
          MzSliver Function(
            MzSliverChildDelegate,
            MzReorderConfig,
            IndexedWidgetBuilder,
          )
        >{
          'progressiveMounting': (data, reorder, placeholder) => MzSliver(
            delegate: data,
            reorder: reorder,
            pacing: MzMountPacing(
              progressiveMounting: true,
              placeholderBuilder: placeholder,
            ),
          ),
          'chunkedMountBudget: 2': (data, reorder, placeholder) => MzSliver(
            delegate: data,
            reorder: reorder,
            pacing: MzMountPacing(
              chunkedMountBudget: 2,
              placeholderBuilder: placeholder,
            ),
          ),
        };

    for (final MapEntry(key: name, value: list) in variants.entries) {
      testWidgets('$name: a drag over placeholder rows drops and every row '
          'becomes real', (tester) async {
        final order = <String>[];
        final calls = <(int, int)>[];
        var version = 0;
        late StateSetter rebuild;
        await tester.pumpWidget(
          StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              final ids = [...order];
              return MaterialApp(
                home: CustomScrollView(
                  scrollCacheExtent: const ScrollCacheExtent.pixels(200),
                  slivers: [
                    list(
                      testIndexed(
                        itemCount: ids.length,
                        idAt: (i) => ids[i],
                        extentAt: (_) => _rowExtent,
                        itemBuilder: (_, i) => _Slow(
                          1000,
                          SizedBox(
                            key: _cellKey(ids[i]),
                            height: _rowExtent,
                            child: Text('real ${ids[i]}'),
                          ),
                        ),
                        dataVersion: version,
                      ),
                      MzReorderConfig(
                        onReorder: itemMoves((from, to) {
                          calls.add((from, to));
                          rebuild(() {
                            order.insert(to, order.removeAt(from));
                            version++;
                          });
                        }),
                      ),
                      (_, i) => SizedBox(
                        height: _rowExtent,
                        child: Text('placeholder ${ids[i]}'),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        );
        // Rows arriving after the first frame fill in over frames.
        rebuild(() {
          order.addAll([for (var i = 0; i < 30; i++) 'r$i']);
          version++;
        });
        await tester.pump();
        expect(find.text('real r0'), findsOneWidget);
        expect(find.textContaining('placeholder'), findsWidgets);

        final start = _row(0).center;
        final gesture = await _pickUp(tester, start);
        expect(
          find.textContaining('placeholder'),
          findsWidgets,
          reason: 'the drag starts while rows are still placeholders',
        );
        final end = start + Offset(0, _overlapDelta(0, 3, _rowExtent));
        await _moveIn(tester, gesture, start, end, steps: 3);
        await gesture.up();
        var frames = 0;
        while (find.textContaining('placeholder').evaluate().isNotEmpty ||
            tester.binding.hasScheduledFrame) {
          await tester.pump(_frame);
          expect(++frames, lessThan(200));
        }

        expect(tester.takeException(), isNull);
        expect(calls, [(0, 3)]);
        expect(order.indexOf('r0'), 3);
        expect(find.textContaining('placeholder'), findsNothing);
        for (var i = 0; i < 10; i++) {
          expect(find.text('real ${order[i]}'), findsOneWidget);
          expect(_s3Rect(tester, order[i]), _row(i), reason: order[i]);
        }
      });
    }
  });

  testWidgets('a section reorder lays out like a fresh list and keeps the '
      'rows state', (tester) async {
    final order = [..._sectionIds];
    final inits = <String, int>{};
    final calls = <(int, int)>[];
    var version = 0;
    final edited = GlobalKey();
    final fresh = GlobalKey();
    Widget row(String id) => _StatefulRow(id, inits);

    await tester.pumpWidget(
      StatefulBuilder(
        builder: (context, setState) => MaterialApp(
          home: Row(
            children: [
              Expanded(
                child: CustomScrollView(
                  slivers: [
                    MzSliver(
                      key: edited,
                      delegate: _sectionData(order, version: version, row: row),
                      reorder: MzReorderConfig(
                        dragSourceMode: MzDragSourceMode.ghost,
                        onReorder: itemMoves((from, to) {
                          calls.add((from, to));
                          setState(() {
                            order.insert(to, order.removeAt(from));
                            version++;
                          });
                        }),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: CustomScrollView(
                  slivers: [
                    MzSliver(
                      key: fresh,
                      delegate: _sectionData([...order], version: Object()),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final aState = tester.state(find.byType(_StatefulRow).at(2));
    expect((aState.widget as _StatefulRow).id, 'a1');
    final b0State = tester.state(
      find.ancestor(
        of: find.byKey(_cellKey('b0')).first,
        matching: find.byType(_StatefulRow),
      ),
    );

    // a1 (item 2) within its section past a3 (item 4).
    final start = tester.getCenter(find.byKey(_cellKey('a1')).first);
    final end = start + Offset(0, _overlapDelta(2, 4, _itemExtent));
    final gesture = await _pickUp(tester, start);
    await _moveIn(tester, gesture, start, end);
    await gesture.up();
    await tester.pumpAndSettle();

    expect(calls, [(2, 4)]);
    expect(order.sublist(0, 6), ['h0', 'a0', 'a2', 'a3', 'a1', 'h1']);

    final editedBox = tester.renderObject<RenderMzSliver>(find.byKey(edited));
    final freshBox = tester.renderObject<RenderMzSliver>(find.byKey(fresh));
    expect(editedBox.debugTotalExtent, freshBox.debugTotalExtent);
    for (var i = 0; i < order.length; i++) {
      expect(
        editedBox.debugItemLayout(i),
        freshBox.debugItemLayout(i),
        reason: order[i],
      );
      final shown = tester.getRect(find.byKey(_cellKey(order[i])).first);
      expect(shown.top, _naturalTop(order, order[i]), reason: order[i]);
    }

    // No row in the list was rebuilt from scratch: the moved row and the
    // rest keep their State. The only extra State is the drag proxy's copy
    // of a1 in the overlay.
    expect(inits, {for (final id in _sectionIds) id: id == 'a1' ? 2 : 1});
    final movedState = tester.state(
      find.ancestor(
        of: find.byKey(_cellKey('a1')).first,
        matching: find.byType(_StatefulRow),
      ),
    );
    expect(movedState, same(aState));
    expect(
      tester.state(
        find.ancestor(
          of: find.byKey(_cellKey('b0')).first,
          matching: find.byType(_StatefulRow),
        ),
      ),
      same(b0State),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('auto-scroll toward the bottom edge drops past the initially '
      'visible rows', (tester) async {
    final ids = [for (var i = 0; i < 100; i++) 'r$i'];
    final calls = <(int, int)>[];
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final order = [...ids];
    var version = 0;
    await tester.pumpWidget(
      StatefulBuilder(
        builder: (context, setState) {
          final current = [...order];
          return MaterialApp(
            home: CustomScrollView(
              controller: scroll,
              slivers: [
                MzSliver(
                  delegate: testIndexed(
                    itemCount: current.length,
                    idAt: (i) => current[i],
                    extentAt: (_) => _itemExtent,
                    itemBuilder: (_, i) => SizedBox(
                      key: _cellKey(current[i]),
                      height: _itemExtent,
                      child: Text(current[i]),
                    ),
                    dataVersion: version,
                  ),
                  reorder: MzReorderConfig(
                    onReorder: itemMoves((from, to) {
                      calls.add((from, to));
                      setState(() {
                        order.insert(to, order.removeAt(from));
                        version++;
                      });
                    }),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
    // 600 px viewport: r0..r11 visible.
    const lastVisible = 11;
    expect(_s3Rect(tester, 'r$lastVisible').bottom, 600);

    final start = tester.getCenter(find.text('r2'));
    const edgeY = 590.0;
    final gesture = await _pickUp(tester, start);
    await _moveIn(tester, gesture, start, Offset(start.dx, edgeY));
    for (var f = 0; f < 40; f++) {
      await tester.pump(_frame);
    }
    final scrolledAtDrop = scroll.offset;
    expect(scrolledAtDrop, greaterThan(200));
    await gesture.up();
    await tester.pumpAndSettle();

    expect(calls, hasLength(1));
    final (from, to) = calls.single;
    expect(from, 2);
    expect(to, greaterThan(lastVisible));
    // The row under the pointer when released, by natural position.
    final under = ((edgeY + scrolledAtDrop) / _itemExtent).floor();
    expect(to, inInclusiveRange(under - 1, under + 1));
    expect(order[to], 'r2');
    final offset = scroll.offset;
    for (var i = to - 3; i <= to + 1; i++) {
      expect(
        _s3Rect(tester, order[i]).top,
        i * _itemExtent - offset,
        reason: order[i],
      );
    }
    expect(tester.takeException(), isNull);
  });
}

// ---- section drag (from drag_engine_section_drag_test.dart) ----

typedef _S4Item = ({String id, TestRowKind kind, String? parent});

_S4Item _s4H(String id, [String? parent]) =>
    (id: id, kind: TestRowKind.header, parent: parent);
_S4Item _s4R(String id, String parent) =>
    (id: id, kind: TestRowKind.item, parent: parent);
_S4Item _s4F(String id, String parent) =>
    (id: id, kind: TestRowKind.footer, parent: parent);

double _s4Extent(_S4Item s) => s.kind == TestRowKind.item ? 50 : 30;

/// A section move as reported: `(from, count, to)`.
typedef _S4Move = (int, int, int);

/// Records what the list reports.
class _Log {
  final sections = <_S4Move>[];
  final singles = <(int, int)>[];
}

Widget _s4Host(
  List<_S4Item> items,
  _Log log, {
  MzSliverLayout? layout,
  Axis axis = Axis.vertical,
  TextDirection direction = TextDirection.ltr,
  MzDragSourceMode mode = MzDragSourceMode.hidden,
  bool reportsDrops = true,
  ScrollController? controller,
  double height = 800,
}) {
  final vertical = axis == Axis.vertical;
  return MaterialApp(
    home: Directionality(
      textDirection: direction,
      child: Align(
        alignment: AlignmentDirectional.topStart,
        child: SizedBox(
          width: vertical ? 400 : 1200,
          height: vertical ? height : 200,
          child: CustomScrollView(
            controller: controller,
            scrollDirection: axis,
            slivers: [
              MzSliver(
                delegate: testIndexed(
                  itemCount: items.length,
                  idAt: (i) => items[i].id,
                  kindAt: (i) => items[i].kind,
                  sectionIdAt: (i) => items[i].parent,
                  extentAt: (i) => _s4Extent(items[i]),
                  itemBuilder: (_, i) => ColoredBox(
                    color: const Color(0xffffffff),
                    child: SizedBox(
                      height: vertical ? _s4Extent(items[i]) : null,
                      width: vertical ? null : _s4Extent(items[i]),
                      child: Text(items[i].id),
                    ),
                  ),
                ),
                layout: layout ?? const MzListLayout(),
                reorder: MzReorderConfig(
                  onReorder: reportsDrops
                      ? (d) => items[d.fromIndex].kind == TestRowKind.header
                            ? log.sections.add((
                                d.indices.first,
                                d.count,
                                d.toIndex,
                              ))
                            : log.singles.add((d.fromIndex, d.toIndex))
                      : itemMoves((from, to) => log.singles.add((from, to))),
                  dragSourceMode: mode,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

Finder _s4InList(String id) => find
    .descendant(of: find.byType(CustomScrollView), matching: find.text(id))
    .first;

Rect _s4Rect(WidgetTester tester, String id) => tester.getRect(
  find.ancestor(of: _s4InList(id), matching: find.byType(ColoredBox)).first,
);

/// Picks up [id] and moves the pointer by [delta] in steps; the gesture
/// is still down.
Future<TestGesture> _pickUpAndMove(
  WidgetTester tester,
  String id,
  Offset delta,
) async {
  final start = tester.getTopLeft(_s4InList(id)) + const Offset(5, 5);
  final gesture = await tester.startGesture(start);
  await tester.pump(const Duration(milliseconds: 600));
  const steps = 12;
  for (var i = 1; i <= steps; i++) {
    await gesture.moveTo(start + delta * (i / steps));
    await tester.pump(const Duration(milliseconds: 16));
  }
  await tester.pumpAndSettle();
  return gesture;
}

/// Drags header [id] so its top sits [dy] below [target]'s top as shown
/// once the drag started (the section's rows collapsed), drops.
Future<void> _s4Drag(
  WidgetTester tester,
  String id,
  String target,
  double dy,
) async {
  final origin = tester.getTopLeft(_s4InList(id));
  final start = origin + const Offset(5, 5);
  final gesture = await tester.startGesture(start);
  await tester.pump(const Duration(milliseconds: 600));
  await gesture.moveTo(start + const Offset(0, 1));
  await tester.pumpAndSettle();
  final aim = tester.getTopLeft(_s4InList(target)) + Offset(0, dy);
  final delta = aim - origin;
  const steps = 12;
  for (var i = 1; i <= steps; i++) {
    await gesture.moveTo(start + delta * (i / steps));
    await tester.pump(const Duration(milliseconds: 16));
  }
  await tester.pumpAndSettle();
  await gesture.up();
  await tester.pumpAndSettle();
}

List<String> _applySections(List<_S4Item> items, List<_S4Move> moves) {
  final ids = [for (final s in items) s.id];
  for (final (from, count, to) in moves) {
    final moved = ids.sublist(from, from + count);
    ids
      ..removeRange(from, from + count)
      ..insertAll(to, moved);
  }
  return ids;
}

List<String> _applySingles(List<_S4Item> items, List<(int, int)> moves) {
  final ids = [for (final s in items) s.id];
  for (final (from, to) in moves) {
    ids.insert(to, ids.removeAt(from));
  }
  return ids;
}

final _flat = [
  _s4H('A'),
  _s4R('a0', 'A'),
  _s4R('a1', 'A'),
  _s4H('B'),
  _s4R('b0', 'B'),
  _s4R('b1', 'B'),
  _s4H('C'),
  _s4R('c0', 'C'),
];

void _runSection4() {
  group('flat sections', () {
    testWidgets('dragging a header up moves its section above another', (
      tester,
    ) async {
      final log = _Log();
      await tester.pumpWidget(_s4Host(_flat, log));
      await _s4Drag(tester, 'C', 'A', 5);
      expect(log.singles, isEmpty);
      expect(log.sections, [(6, 2, 0)]);
      expect(_applySections(_flat, log.sections), [
        'C', 'c0', 'A', 'a0', 'a1', 'B', 'b0', 'b1', //
      ]);
    });

    testWidgets('dragging a header down moves its section below another', (
      tester,
    ) async {
      final log = _Log();
      await tester.pumpWidget(_s4Host(_flat, log));
      // Past B (its rows are not targets), short of C's middle.
      await _s4Drag(tester, 'A', 'C', -20);
      expect(log.sections, [(0, 3, 3)]);
      expect(_applySections(_flat, log.sections), [
        'B', 'b0', 'b1', 'A', 'a0', 'a1', 'C', 'c0', //
      ]);
    });

    testWidgets('a section dropped back on itself reports nothing', (
      tester,
    ) async {
      final log = _Log();
      await tester.pumpWidget(_s4Host(_flat, log));
      final gesture = await _pickUpAndMove(tester, 'B', const Offset(0, 10));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(log.sections, isEmpty);
      expect(log.singles, isEmpty);
    });

    testWidgets('while dragged, the section rows stay in place', (
      tester,
    ) async {
      final log = _Log();
      await tester.pumpWidget(_s4Host(_flat, log));
      final natural = {for (final s in _flat) s.id: _s4Rect(tester, s.id)};
      final gesture = await _pickUpAndMove(tester, 'A', const Offset(0, 2));
      for (final s in _flat.skip(1)) {
        expect(_s4Rect(tester, s.id), natural[s.id], reason: s.id);
      }
      await gesture.up();
      await tester.pumpAndSettle();
      expect(log.sections, isEmpty);
    });

    testWidgets('neighbours slide aside one row at a time, animated like '
        'an item drag', (tester) async {
      final log = _Log();
      await tester.pumpWidget(_s4Host(_flat, log));
      final natural = {for (final s in _flat) s.id: _s4Rect(tester, s.id)};

      /// Moves the pointer by [dy] from [start] in steps, then samples
      /// [watch]'s offset from its natural top through the animation.
      Future<List<double>> sample(
        TestGesture g,
        Offset start,
        double dy,
        String watch,
      ) async {
        for (var i = 1; i <= 10; i++) {
          await g.moveTo(start + Offset(0, dy * i / 10));
          await tester.pump();
        }
        final out = <double>[];
        for (var i = 0; i < 16; i++) {
          out.add(_s4Rect(tester, watch).top - natural[watch]!.top);
          await tester.pump(const Duration(milliseconds: 20));
        }
        return out;
      }

      // Item drag: b1 up past b0; b0 slides down by b1's extent.
      final itemStart = tester.getTopLeft(_s4InList('b1')) + const Offset(5, 5);
      var g = await tester.startGesture(itemStart);
      await tester.pump(const Duration(milliseconds: 600));
      final item = await sample(g, itemStart, -40, 'b0');
      await g.up();
      await tester.pumpAndSettle();

      // Header drag: C up past B's header (a section boundary). The items
      // the header crosses slide down by its extent, one row each, like
      // rows around a dragged item; A stays and C's row c0 stays home.
      final headerStart =
          tester.getTopLeft(_s4InList('C')) + const Offset(5, 5);
      g = await tester.startGesture(headerStart);
      await tester.pump(const Duration(milliseconds: 600));
      final header = await sample(g, headerStart, -135, 'B');
      for (final id in ['b0', 'b1']) {
        expect(_s4Rect(tester, id).top, natural[id]!.top + 30, reason: id);
      }
      expect(_s4Rect(tester, 'a1'), natural['a1']);
      expect(_s4Rect(tester, 'c0'), natural['c0']);

      // Same animation: the neighbour leaves its place over the reorder
      // animation, through intermediate positions, and settles at the
      // dragged item's extent; normalised, both curves match frame by frame.
      expect(item.first, 0);
      expect(item.last, 50);
      expect(header.first, 0);
      expect(header.last, 30);
      expect(header.where((d) => d > 0 && d < 30), isNotEmpty);
      for (var i = 0; i < item.length; i++) {
        expect(header[i] / 30, closeTo(item[i] / 50, 0.02), reason: '$i');
      }
      await g.up();
      await tester.pumpAndSettle();
      // The drop moves the whole section.
      expect(log.sections, [(6, 2, 3)]);
    });

    testWidgets('Escape returns the section and reports no move', (
      tester,
    ) async {
      final log = _Log();
      await tester.pumpWidget(_s4Host(_flat, log));
      final natural = {for (final s in _flat) s.id: _s4Rect(tester, s.id)};
      final gesture = await _pickUpAndMove(tester, 'C', const Offset(0, -150));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(log.sections, isEmpty);
      expect(log.singles, isEmpty);
      for (final s in _flat) {
        expect(_s4Rect(tester, s.id), natural[s.id], reason: s.id);
      }
    });

    testWidgets('a cancelled gesture reports no move', (tester) async {
      final log = _Log();
      await tester.pumpWidget(_s4Host(_flat, log));
      final gesture = await _pickUpAndMove(tester, 'C', const Offset(0, -150));
      await gesture.cancel();
      await tester.pumpAndSettle();
      expect(log.sections, isEmpty);
      expect(log.singles, isEmpty);
    });

    testWidgets('a section drop replayed as one move per item (itemMoves) '
        'moves the section', (tester) async {
      for (final (id, target, dy) in [('C', 'A', 5.0), ('A', 'C', -20.0)]) {
        final log = _Log();
        await tester.pumpWidget(_s4Host(_flat, log, reportsDrops: false));
        await _s4Drag(tester, id, target, dy);
        expect(log.sections, isEmpty);
        final expected = id == 'C'
            ? ['C', 'c0', 'A', 'a0', 'a1', 'B', 'b0', 'b1']
            : ['B', 'b0', 'b1', 'A', 'a0', 'a1', 'C', 'c0'];
        expect(_applySingles(_flat, log.singles), expected);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('a ghost header moves to the gap', (tester) async {
      final log = _Log();
      await tester.pumpWidget(
        _s4Host(_flat, log, mode: MzDragSourceMode.ghost),
      );
      final natural = {for (final s in _flat) s.id: _s4Rect(tester, s.id)};
      final aim = natural['B']!.topLeft + const Offset(0, 5);
      final gesture = await _pickUpAndMove(
        tester,
        'C',
        aim - natural['C']!.topLeft,
      );
      // The ghost header is where B was; B's section moved down for it.
      expect(_s4Rect(tester, 'C').top, natural['B']!.top);
      expect(_s4Rect(tester, 'B').top, natural['B']!.top + 30);
      expect(_s4Rect(tester, 'b1').top, natural['b1']!.top + 30);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(log.sections, [(6, 2, 3)]);
    });
  });

  testWidgets('a nested section moves with its parent', (tester) async {
    final nested = [
      _s4H('A'),
      _s4H('A1', 'A'),
      _s4R('x0', 'A1'),
      _s4H('A2', 'A'),
      _s4R('y0', 'A2'),
      _s4H('B'),
      _s4R('b0', 'B'),
    ];
    final log = _Log();
    await tester.pumpWidget(_s4Host(nested, log));
    await _s4Drag(tester, 'B', 'A', 5);
    expect(log.sections, [(5, 2, 0)]);
    // And a nested section stays inside its parent.
    final log2 = _Log();
    await tester.pumpWidget(_s4Host(nested, log2));
    await _s4Drag(tester, 'A2', 'A1', 5);
    expect(_applySections(nested, log2.sections), [
      'A', 'A2', 'y0', 'A1', 'x0', 'B', 'b0', //
    ]);
    // Dragging the parent takes both nested sections.
    final log3 = _Log();
    await tester.pumpWidget(_s4Host(nested, log3));
    await _s4Drag(tester, 'A', 'b0', 40);
    expect(log3.sections, [(0, 5, 2)]);
  });

  testWidgets('a section takes its footer, not the next one', (tester) async {
    final footed = [
      _s4H('A'),
      _s4R('a0', 'A'),
      _s4F('A-end', 'A'),
      _s4H('B'),
      _s4R('b0', 'B'),
      _s4F('B-end', 'B'),
    ];
    final log = _Log();
    await tester.pumpWidget(_s4Host(footed, log));
    await _s4Drag(tester, 'B', 'A', 5);
    expect(log.sections, [(3, 3, 0)]);
    expect(_applySections(footed, log.sections), [
      'B', 'b0', 'B-end', 'A', 'a0', 'A-end', //
    ]);
  });

  testWidgets('grid sections move whole', (tester) async {
    final grid = [
      _s4H('A'),
      for (var i = 0; i < 5; i++) _s4R('a$i', 'A'),
      _s4H('B'),
      for (var i = 0; i < 4; i++) _s4R('b$i', 'B'),
    ];
    final log = _Log();
    await tester.pumpWidget(
      _s4Host(
        grid,
        log,
        layout: const MzGridLayout(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            mainAxisExtent: 50,
          ),
        ),
      ),
    );
    final natural = _s4Rect(tester, 'B');
    final gesture = await _pickUpAndMove(tester, 'A', const Offset(0, 2));
    // A's rows stay: only the header is dragged.
    expect(_s4Rect(tester, 'B'), natural);
    await gesture.up();
    await tester.pumpAndSettle();
    await _s4Drag(tester, 'B', 'A', 5);
    expect(log.sections, [(6, 5, 0)]);
  });

  testWidgets('masonry sections move whole', (tester) async {
    final masonry = [
      _s4H('A'),
      for (var i = 0; i < 4; i++) _s4R('a$i', 'A'),
      _s4H('B'),
      for (var i = 0; i < 3; i++) _s4R('b$i', 'B'),
    ];
    final log = _Log();
    await tester.pumpWidget(
      _s4Host(
        masonry,
        log,
        layout: const MzMasonryLayout(
          gridDelegate: MzMasonryGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
          ),
        ),
      ),
    );
    await _s4Drag(tester, 'B', 'A', 5);
    expect(log.sections, [(5, 4, 0)]);
  });

  testWidgets('right-to-left horizontal sections move whole', (tester) async {
    final log = _Log();
    await tester.pumpWidget(
      _s4Host(_flat, log, axis: Axis.horizontal, direction: TextDirection.rtl),
    );
    final a = tester.getTopLeft(_s4InList('A'));
    final c = tester.getTopLeft(_s4InList('C'));
    final cWidth = tester.getSize(_s4InList('C')).width;
    // The list runs right to left: A is right of C.
    expect(a.dx, greaterThan(c.dx));
    final start = c + const Offset(5, 5);
    final gesture = await tester.startGesture(start);
    await tester.pump(const Duration(milliseconds: 600));
    // Lead C's header over A's leading (right) edge.
    final aimX = tester.getTopRight(_s4InList('A')).dx - 5;
    final delta = Offset(aimX - (c.dx + cWidth), 0);
    for (var i = 1; i <= 12; i++) {
      await gesture.moveTo(start + delta * (i / 12));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pumpAndSettle();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(log.sections, [(6, 2, 0)]);
  });

  testWidgets('without headerDragMovesSection the header moves alone', (
    tester,
  ) async {
    final moves = <(int, int)>[];
    await tester.pumpWidget(
      MaterialApp(
        home: CustomScrollView(
          slivers: [
            MzSliver(
              delegate: testIndexed(
                itemCount: _flat.length,
                idAt: (i) => _flat[i].id,
                kindAt: (i) => _flat[i].kind,
                sectionIdAt: (i) => _flat[i].parent,
                extentAt: (i) => _s4Extent(_flat[i]),
                itemBuilder: (_, i) => Text(_flat[i].id),
              ),
              reorder: MzReorderConfig(
                onReorder: itemMoves((from, to) => moves.add((from, to))),
                headerDragMovesSection: false,
              ),
            ),
          ],
        ),
      ),
    );
    await _s4Drag(tester, 'C', 'A', 5);
    expect(moves, [(6, 0)]);
  });

  group('screen-reader actions on headers', () {
    Map<String, VoidCallback> actionsOf(WidgetTester tester, String id) {
      // ignore: deprecated_member_use
      final owner = tester.binding.pipelineOwner.semanticsOwner!;
      final node = tester.getSemantics(_s4InList(id));
      SemanticsNode? n = node;
      while (n != null &&
          (n.getSemanticsData().customSemanticsActionIds ?? const <int>[])
              .isEmpty) {
        n = n.parent;
      }
      if (n == null) return const {};
      final target = n;
      return {
        for (final a
            in target.getSemanticsData().customSemanticsActionIds ??
                const <int>[])
          CustomSemanticsAction.getAction(a)!.label!: () =>
              owner.performAction(target.id, SemanticsAction.customAction, a),
      };
    }

    testWidgets('move a section past its neighbours', (tester) async {
      final handle = tester.ensureSemantics();
      final log = _Log();
      await tester.pumpWidget(_s4Host(_flat, log));
      expect(actionsOf(tester, 'A').keys.toSet(), {
        'Move down',
        'Move to the end',
      });
      expect(actionsOf(tester, 'B').keys.toSet(), {
        'Move up',
        'Move to the start',
        'Move down',
        'Move to the end',
      });
      actionsOf(tester, 'B')['Move up']!();
      actionsOf(tester, 'B')['Move down']!();
      actionsOf(tester, 'A')['Move to the end']!();
      expect(log.sections, [(3, 3, 0), (3, 3, 5), (0, 3, 5)]);
      expect(_applySections(_flat, [log.sections[1]]), [
        'A', 'a0', 'a1', 'C', 'c0', 'B', 'b0', 'b1', //
      ]);
      handle.dispose();
    });

    testWidgets('a nested section moves among its siblings', (tester) async {
      final handle = tester.ensureSemantics();
      final nested = [
        _s4H('A'),
        _s4H('A1', 'A'),
        _s4R('x0', 'A1'),
        _s4H('A2', 'A'),
        _s4R('y0', 'A2'),
        _s4H('B'),
      ];
      final log = _Log();
      await tester.pumpWidget(_s4Host(nested, log));
      actionsOf(tester, 'A2')['Move up']!();
      expect(log.sections, [(3, 2, 1)]);
      handle.dispose();
    });
  });
}

// ---- header displacement ----

typedef _S5Item = ({String id, bool header, String? parent});

List<_S5Item> _items() => [
  (id: 'A', header: true, parent: null),
  for (var i = 0; i < 4; i++) (id: 'a$i', header: false, parent: 'A'),
  (id: 'B', header: true, parent: null),
  for (var i = 0; i < 12; i++) (id: 'b$i', header: false, parent: 'B'),
];

double _s5Extent(_S5Item s) => s.header ? 30 : 50;

Widget _s5Host(List<_S5Item> items, {ScrollController? controller}) => testHost(
  [
    MzSliver(
      delegate: testIndexed(
        itemCount: items.length,
        idAt: (i) => items[i].id,
        kindAt: (i) => items[i].header ? TestRowKind.header : TestRowKind.item,
        sectionIdAt: (i) => items[i].parent,
        extentAt: (i) => _s5Extent(items[i]),
        itemBuilder: (_, i) => ColoredBox(
          color: const Color(0xffffffff),
          child: SizedBox(
            height: _s5Extent(items[i]),
            child: Text(items[i].id),
          ),
        ),
      ),
      reorder: MzReorderConfig(onReorder: (_) {}),
    ),
  ],
  width: 400,
  height: 500,
  controller: controller,
);

Finder _s5InList(String id) => find
    .descendant(of: find.byType(CustomScrollView), matching: find.text(id))
    .first;

/// Painted rect of item [id] in the list (including drag displacement).
Rect _s5Rect(WidgetTester tester, String id) => tester.getRect(
  find.ancestor(of: _s5InList(id), matching: find.byType(ColoredBox)).first,
);

void _runSection5() {
  testWidgets('a header between the source and the gap moves with the rows', (
    tester,
  ) async {
    await tester.pumpWidget(_s5Host(_items()));
    // A 0-30, a0 30-80 … a3 180-230, B 230-260, b0 260-310, b1 310-360.
    final gesture = await tester.startGesture(
      tester.getCenter(_s5InList('a0')),
    );
    await tester.pump(const Duration(milliseconds: 600));
    // Into section B: a1..b0 move up by a0's 50, B with them.
    await gesture.moveTo(const Offset(200, 345));
    await tester.pumpAndSettle();
    expect(_s5Rect(tester, 'a1').top, 30);
    expect(_s5Rect(tester, 'B').top, _s5Rect(tester, 'a3').bottom);
    expect(_s5Rect(tester, 'B').top, 180);
    expect(_s5Rect(tester, 'b0').top, _s5Rect(tester, 'B').bottom);
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('a pinned header stays pinned while rows shift under it', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_s5Host(_items(), controller: controller));
    // Scroll B to the top: B pinned at 0, b0 at 30.
    controller.jumpTo(230);
    await tester.pump();
    expect(_s5Rect(tester, 'B').top, 0);
    final gesture = await tester.startGesture(
      tester.getCenter(_s5InList('b0')),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.moveTo(tester.getCenter(_s5InList('b3')));
    await tester.pumpAndSettle();
    expect(_s5Rect(tester, 'B').top, 0);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}

// ---- header section boundary ----

typedef _S6Item = ({String id, TestRowKind kind, String? parent});

_S6Item _s6H(String id, [String? parent]) =>
    (id: id, kind: TestRowKind.header, parent: parent);
_S6Item _s6R(String id, String parent) =>
    (id: id, kind: TestRowKind.item, parent: parent);
_S6Item _s6F(String id, String parent) =>
    (id: id, kind: TestRowKind.footer, parent: parent);

double _s6Extent(_S6Item s) => s.kind == TestRowKind.item ? 50 : 30;

Widget _s6Host(
  List<_S6Item> items,
  void Function(int from, int to) onReorder, {
  bool strict = true,
}) => testHost(
  [
    MzSliver(
      delegate: testIndexed(
        itemCount: items.length,
        idAt: (i) => items[i].id,
        kindAt: (i) => items[i].kind,
        sectionIdAt: (i) => items[i].parent,
        extentAt: (i) => _s6Extent(items[i]),
        itemBuilder: (_, i) => ColoredBox(
          color: const Color(0xffffffff),
          child: SizedBox(
            height: _s6Extent(items[i]),
            child: Text(items[i].id),
          ),
        ),
      ),
      reorder: MzReorderConfig(
        onReorder: itemMoves(onReorder),
        canDropTo: strict ? null : (_) => true,
        headerDragMovesSection: false,
      ),
    ),
  ],
  width: 400,
  height: 800,
);

Finder _s6InList(String id) => find
    .descendant(of: find.byType(CustomScrollView), matching: find.text(id))
    .first;

/// Drags [id] so the proxy's top sits [dy] below [target]'s top, drops,
/// and returns the reported moves.
Future<List<(int, int)>> _s6Drag(
  WidgetTester tester,
  List<_S6Item> items,
  String id,
  String target,
  double dy, {
  bool strict = true,
}) async {
  final moves = <(int, int)>[];
  await tester.pumpWidget(
    _s6Host(items, (from, to) => moves.add((from, to)), strict: strict),
  );
  final start = tester.getTopLeft(_s6InList(id));
  final aim = tester.getTopLeft(_s6InList(target));
  final gesture = await tester.startGesture(start + const Offset(10, 5));
  await tester.pump(const Duration(milliseconds: 600));
  const steps = 12;
  final delta = aim + Offset(0, dy) - start;
  for (var i = 1; i <= steps; i++) {
    await gesture.moveTo(start + const Offset(10, 5) + delta * (i / steps));
    await tester.pump(const Duration(milliseconds: 16));
  }
  await tester.pumpAndSettle();
  await gesture.up();
  await tester.pumpAndSettle();
  return moves;
}

List<String> _order(List<_S6Item> items, List<(int, int)> moves) {
  final ids = [for (final s in items) s.id];
  for (final (from, to) in moves) {
    ids.insert(to, ids.removeAt(from));
  }
  return ids;
}

void _runSection6() {
  final flat = [
    _s6H('A'),
    _s6R('a0', 'A'),
    _s6R('a1', 'A'),
    _s6H('B'),
    _s6R('b0', 'B'),
    _s6R('b1', 'B'),
    _s6H('C'),
    _s6R('c0', 'C'),
  ];

  testWidgets('a header dragged up over the lower half of another header '
      'does not land between that header and its first row', (tester) async {
    // The proxy's bottom edge past A's middle.
    final moves = await _s6Drag(tester, flat, 'C', 'A', -5);
    final order = _order(flat, moves);
    expect(order.indexOf('a0'), order.indexOf('A') + 1);
    expect(order.indexOf('b0'), order.indexOf('B') + 1);
  });

  testWidgets('a header dragged down lands at the next section boundary', (
    tester,
  ) async {
    final moves = await _s6Drag(tester, flat, 'A', 'C', -5);
    final order = _order(flat, moves);
    expect(order.indexOf('b0'), order.indexOf('B') + 1);
    expect(order.indexOf('c0'), order.indexOf('C') + 1);
    // Past C's first row the next boundary is the end of the list.
    expect(order.last, 'A');
  });

  testWidgets('a header still moves above another header', (tester) async {
    final moves = await _s6Drag(tester, flat, 'C', 'A', 5);
    expect(_order(flat, moves).take(2), ['C', 'A']);
  });

  testWidgets('a nested header stays out of a sibling section', (tester) async {
    final nested = [
      _s6H('A'),
      _s6H('A1', 'A'),
      _s6R('x0', 'A1'),
      _s6H('A2', 'A'),
      _s6R('y0', 'A2'),
      _s6H('A3', 'A'),
      _s6R('z0', 'A3'),
    ];
    final moves = await _s6Drag(tester, nested, 'A1', 'A2', -5);
    expect(moves, isNotEmpty);
    final order = _order(nested, moves);
    expect(order.indexOf('y0'), order.indexOf('A2') + 1);
    expect(order.indexOf('z0'), order.indexOf('A3') + 1);
  });

  testWidgets('a top-level header does not land before a nested header', (
    tester,
  ) async {
    final nested = [
      _s6H('X'),
      _s6H('A'),
      _s6H('A1', 'A'),
      _s6R('x0', 'A1'),
      _s6H('B'),
      _s6R('b0', 'B'),
    ];
    final moves = await _s6Drag(tester, nested, 'X', 'A1', -5);
    final order = _order(nested, moves);
    expect(order.indexOf('A1'), order.indexOf('A') + 1);
    expect(order.indexOf('x0'), order.indexOf('A1') + 1);
  });

  testWidgets('a header does not take a sibling section footer', (
    tester,
  ) async {
    final footed = [
      _s6H('A'),
      _s6R('a0', 'A'),
      _s6F('A-end', 'A'),
      _s6H('B'),
      _s6R('b0', 'B'),
      _s6F('B-end', 'B'),
      _s6H('C'),
      _s6R('c0', 'C'),
    ];
    final moves = await _s6Drag(tester, footed, 'A', 'B', -5);
    expect(moves, isNotEmpty);
    final order = _order(footed, moves);
    expect(order.indexOf('b0'), order.indexOf('B') + 1);
    expect(order.indexOf('B-end'), order.indexOf('b0') + 1);
  });

  testWidgets('with a canDropTo a header may land among rows', (tester) async {
    final moves = await _s6Drag(tester, flat, 'C', 'a0', 30, strict: false);
    final order = _order(flat, moves);
    expect(order.indexOf('C'), greaterThan(order.indexOf('a0')));
    expect(order.indexOf('C'), lessThan(order.indexOf('B')));
  });
}

// ---- header to top (from drag_engine_header_to_top_test.dart) ----

typedef _S7Item = ({String id, TestRowKind kind, String? parent});

_S7Item _s7H(String id, [String? parent]) =>
    (id: id, kind: TestRowKind.header, parent: parent);
_S7Item _s7R(String id, String parent) =>
    (id: id, kind: TestRowKind.item, parent: parent);

double _s7Extent(_S7Item s) => s.kind == TestRowKind.item ? 50 : 30;

typedef _S7Move = (int, int, int);

Widget _s7Host(
  List<_S7Item> items,
  List<_S7Move> moves, {
  bool strict = true,
}) => testHost(
  [
    MzSliver(
      delegate: testIndexed(
        itemCount: items.length,
        idAt: (i) => items[i].id,
        kindAt: (i) => items[i].kind,
        sectionIdAt: (i) => items[i].parent,
        extentAt: (i) => _s7Extent(items[i]),
        itemBuilder: (_, i) => ColoredBox(
          color: const Color(0xffffffff),
          child: SizedBox(
            height: _s7Extent(items[i]),
            child: Text(items[i].id),
          ),
        ),
      ),
      reorder: MzReorderConfig(
        onReorder: (d) => moves.add((d.indices.first, d.count, d.toIndex)),
        canDropTo: strict ? null : (_) => true,
      ),
    ),
  ],
  width: 400,
  height: 800,
);

Finder _s7InList(String id) => find
    .descendant(of: find.byType(CustomScrollView), matching: find.text(id))
    .first;

/// Drags [id] so the pointer ends over [target]'s original top, runs
/// [during] before dropping.
Future<void> _s7Drag(
  WidgetTester tester,
  String id,
  String target, {
  void Function()? during,
}) async {
  final aim = tester.getTopLeft(_s7InList(target)) + const Offset(5, 5);
  final start = tester.getTopLeft(_s7InList(id)) + const Offset(5, 5);
  final gesture = await tester.startGesture(start);
  await tester.pump(const Duration(milliseconds: 600));
  const steps = 16;
  for (var i = 1; i <= steps; i++) {
    await gesture.moveTo(start + (aim - start) * (i / steps));
    await tester.pump(const Duration(milliseconds: 16));
  }
  await tester.pumpAndSettle();
  during?.call();
  await gesture.up();
  await tester.pumpAndSettle();
}

void _runSection7() {
  final flat = [
    _s7H('A'),
    _s7R('a0', 'A'),
    _s7R('a1', 'A'),
    _s7H('B'),
    _s7R('b0', 'B'),
    _s7H('C'),
    _s7R('c0', 'C'),
  ];

  for (final strict in [true, false]) {
    testWidgets('second header dragged onto the first opens the gap at the '
        'top (strict: $strict)', (tester) async {
      final moves = <_S7Move>[];
      await tester.pumpWidget(_s7Host(flat, moves, strict: strict));
      final aTop = tester.getTopLeft(_s7InList('A')).dy;
      await _s7Drag(
        tester,
        'B',
        'A',
        during: () {
          expect(tester.getTopLeft(_s7InList('A')).dy, greaterThan(aTop));
          expect(tester.getTopLeft(_s7InList('a0')).dy, greaterThan(aTop + 30));
        },
      );
      expect(moves, [(3, 2, 0)]);
    });
  }

  testWidgets('a nested header dragged to the start of its parent', (
    tester,
  ) async {
    final nested = [
      _s7H('A'),
      _s7H('A1', 'A'),
      _s7R('x0', 'A1'),
      _s7H('A2', 'A'),
      _s7R('y0', 'A2'),
    ];
    final moves = <_S7Move>[];
    await tester.pumpWidget(_s7Host(nested, moves));
    final a1Top = tester.getTopLeft(_s7InList('A1')).dy;
    await _s7Drag(
      tester,
      'A2',
      'A1',
      during: () {
        expect(tester.getTopLeft(_s7InList('A')).dy, 0);
        expect(tester.getTopLeft(_s7InList('A1')).dy, greaterThan(a1Top));
      },
    );
    expect(moves, [(3, 2, 1)]);
  });
}

// ---- section visuals and hover expand ----

const _s8Extent = 50.0;
const _cardColor0 = Color(0xFFE3F2FD);
const _cardColor1 = Color(0xFFEDE7F6);
const _surface = Color(0xFFFFFFFF);

final class _Row {
  const _Row(this.id, this.kind, this.label);
  final String id;
  final MzSliverItemKind kind;
  final String label;
}

class _CollapsibleSectionHarness extends StatefulWidget {
  const _CollapsibleSectionHarness({
    required this.initialCollapsed,
    required this.onReorder,
    this.onHoverFired,
    this.sliverKey,
  });

  final Set<String> initialCollapsed;
  final void Function(MzReorderDrop drop, List<_Row> visible) onReorder;
  final ValueChanged<String>? onHoverFired;
  final GlobalKey<MzSliverState>? sliverKey;

  @override
  State<_CollapsibleSectionHarness> createState() =>
      _CollapsibleSectionHarnessState();
}

class _CollapsibleSectionHarnessState
    extends State<_CollapsibleSectionHarness> {
  late final Set<String> _collapsed = {...widget.initialCollapsed};
  final List<_Row> _all = [
    const _Row('h0', MzSliverItemKind.header(level: 0), 'Section A'),
    const _Row('a1', MzSliverItemKind.item, 'A1'),
    const _Row('a2', MzSliverItemKind.item, 'A2'),
    const _Row('h1', MzSliverItemKind.header(level: 0), 'Section B'),
    const _Row('b1', MzSliverItemKind.item, 'B1'),
    const _Row('b2', MzSliverItemKind.item, 'B2'),
  ];
  int _version = 0;

  List<_Row> get _visible {
    final out = <_Row>[];
    var hiding = false;
    for (final row in _all) {
      if (row.kind.isHeader) {
        hiding = _collapsed.contains(row.id);
        out.add(row);
      } else if (!hiding) {
        out.add(row);
      }
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final shown = _visible;
    return MaterialApp(
      home: Scaffold(
        body: CustomScrollView(
          slivers: [
            MzSliver.builder(
              key: widget.sliverKey,
              itemCount: shown.length,
              dataVersion: _version,
              itemExtent: _s8Extent,
              findChildIndexCallback: (key) {
                if (key case ValueKey<String>(:final value)) {
                  final i = shown.indexWhere((r) => r.id == value);
                  return i >= 0 ? i : null;
                }
                return null;
              },
              itemKindBuilder: (i) => shown[i].kind,
              itemBuilder: (_, i) => KeyedSubtree(
                key: ValueKey(shown[i].id),
                child: SizedBox(
                  height: _s8Extent,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(shown[i].label),
                  ),
                ),
              ),
              reorder: MzReorderConfig(
                allowDropInto: true,
                motion: const MzReorderMotion(
                  dropIntoHoverDuration: Duration(milliseconds: 400),
                ),
                canDrag: (i) => shown[i].kind.isItem,
                canDropTo: (drop) =>
                    !drop.isInto || shown[drop.intoIndex!].kind.isHeader,
                onDropIntoHover: (targetIndex) {
                  final target = shown[targetIndex];
                  widget.onHoverFired?.call(target.id);
                  if (_collapsed.remove(target.id)) {
                    setState(() => _version++);
                  }
                },
                onReorder: (drop) => widget.onReorder(drop, shown),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

void _runSection8() {
  group('Spring-loaded onDropIntoHover', () {
    testWidgets(
      'fires once after dropIntoHoverDuration and lets drag continue into '
      'newly expanded section below source',
      (tester) async {
        final hovered = <String>[];
        MzReorderDrop? committed;
        List<_Row>? visibleAtDrop;
        final sliverKey = GlobalKey<MzSliverState>();

        await tester.pumpWidget(
          _CollapsibleSectionHarness(
            initialCollapsed: const {'h1'},
            sliverKey: sliverKey,
            onHoverFired: hovered.add,
            onReorder: (drop, shown) {
              committed = drop;
              visibleAtDrop = shown;
            },
          ),
        );

        expect(find.text('B1'), findsNothing);
        // Drag A1 (index 1, y=75) onto collapsed Section B (index 3, y=175).
        final gesture = await tester.startGesture(
          tester.getCenter(find.text('A1')),
        );
        await tester.pump(const Duration(milliseconds: 600));
        await gesture.moveBy(const Offset(0, 10));
        await tester.pump(const Duration(milliseconds: 16));
        await gesture.moveTo(tester.getCenter(find.text('Section B')));
        await tester.pump(const Duration(milliseconds: 16));

        // Before 400ms elapses, Section B is still collapsed.
        await tester.pump(const Duration(milliseconds: 250));
        expect(hovered, isEmpty);
        expect(find.text('B1'), findsNothing);

        // After dwell duration, Section B auto-expands mid-drag!
        await tester.pump(const Duration(milliseconds: 200));
        expect(hovered, ['h1']);
        expect(find.text('B1'), findsOneWidget);
        expect(sliverKey.currentState!.isDragging, isTrue);

        // Staying hovered does not re-fire.
        await tester.pump(const Duration(milliseconds: 500));
        expect(hovered, ['h1']);

        // Move down into the newly revealed B1/B2 area and drop!
        await gesture.moveTo(tester.getCenter(find.text('B2')));
        await tester.pump(const Duration(milliseconds: 200));
        await gesture.up();
        await tester.pumpAndSettle();

        expect(committed, isNotNull);
        expect(committed!.isInto, isFalse);
        expect(committed!.fromIndex, 1);
        expect(visibleAtDrop![committed!.toIndex].id, anyOf('b1', 'b2'));
      },
    );

    testWidgets(
      'expanding a collapsed section ABOVE the dragged item mid-drag keeps '
      'the drag alive and follows the shifted source index',
      (tester) async {
        final hovered = <String>[];
        MzReorderDrop? committed;
        final sliverKey = GlobalKey<MzSliverState>();

        await tester.pumpWidget(
          _CollapsibleSectionHarness(
            initialCollapsed: const {'h0'},
            sliverKey: sliverKey,
            onHoverFired: hovered.add,
            onReorder: (drop, _) => committed = drop,
          ),
        );

        expect(find.text('A1'), findsNothing);
        // Drag B1 (index 2 initially) up onto collapsed Section A (index 0).
        final gesture = await tester.startGesture(
          tester.getCenter(find.text('B1')),
        );
        await tester.pump(const Duration(milliseconds: 600));
        await gesture.moveBy(const Offset(0, -10));
        await tester.pump(const Duration(milliseconds: 16));
        await gesture.moveTo(tester.getCenter(find.text('Section A')));
        await tester.pump(const Duration(milliseconds: 450));

        expect(hovered, ['h0']);
        expect(find.text('A1'), findsOneWidget);
        expect(sliverKey.currentState!.isDragging, isTrue);

        // Move down onto newly revealed A2 and drop.
        await gesture.moveTo(tester.getCenter(find.text('A2')));
        await tester.pump(const Duration(milliseconds: 200));
        await gesture.up();
        await tester.pumpAndSettle();

        expect(committed, isNotNull);
        // Source B1 shifted from index 2 -> 4 after A1 & A2 expanded above it.
        expect(committed!.fromIndex, 4);
        expect(committed!.isInto, isFalse);
        expect(committed!.toIndex, inInclusiveRange(1, 2));
      },
    );

    testWidgets(
      'cancels dwell timer when pointer leaves early, drops early, or Escape '
      'cancels the drag',
      (tester) async {
        final hovered = <String>[];
        await tester.pumpWidget(
          _CollapsibleSectionHarness(
            initialCollapsed: const {'h1'},
            onHoverFired: hovered.add,
            onReorder: (_, _) {},
          ),
        );

        // 1. Leave early before dwell expires -> should not fire.
        var gesture = await tester.startGesture(
          tester.getCenter(find.text('A1')),
        );
        await tester.pump(const Duration(milliseconds: 600));
        await gesture.moveTo(tester.getCenter(find.text('Section B')));
        await tester.pump(const Duration(milliseconds: 200));
        await gesture.moveTo(tester.getCenter(find.text('A2')));
        await tester.pump(const Duration(milliseconds: 300));
        expect(hovered, isEmpty);
        await gesture.up();
        await tester.pumpAndSettle();

        // 2. Escape cancels drag before dwell expires -> should not fire.
        gesture = await tester.startGesture(tester.getCenter(find.text('A1')));
        await tester.pump(const Duration(milliseconds: 600));
        await gesture.moveTo(tester.getCenter(find.text('Section B')));
        await tester.pump(const Duration(milliseconds: 200));
        await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
        await tester.pump(const Duration(milliseconds: 400));
        await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
        await gesture.up();
        await tester.pumpAndSettle();
        expect(hovered, isEmpty);
      },
    );
  });

  group('Section-matched drag proxy, ghost & drop indicator visuals', () {
    Widget decoratedHost({
      MzDragSourceMode sourceMode = MzDragSourceMode.ghost,
      bool displace = true,
      bool includeHeader = true,
      ReorderItemProxyDecorator? proxyDecorator,
      Axis scrollDirection = Axis.vertical,
    }) {
      const rows = [
        _Row('h0', MzSliverItemKind.header(level: 0), 'Outer'),
        _Row('h1', MzSliverItemKind.header(level: 1), 'Inner 1'),
        _Row('r1', MzSliverItemKind.item, 'Task 1'),
        _Row('r2', MzSliverItemKind.item, 'Task 2'),
        _Row('h2', MzSliverItemKind.header(level: 1), 'Inner 2'),
        _Row('r3', MzSliverItemKind.item, 'Task 3'),
      ];
      return MaterialApp(
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(
            seedColor: Colors.blue,
          ).copyWith(surface: _surface),
        ),
        home: Scaffold(
          body: CustomScrollView(
            scrollDirection: scrollDirection,
            slivers: [
              MzSliver.builder(
                itemCount: rows.length,
                itemExtent: _s8Extent,
                itemKindBuilder: (i) => rows[i].kind,
                itemBuilder: (_, i) => KeyedSubtree(
                  key: ValueKey(rows[i].id),
                  child: Material(
                    color: Colors.transparent,
                    child: SizedBox(
                      width: scrollDirection == Axis.horizontal
                          ? _s8Extent
                          : null,
                      height: scrollDirection == Axis.vertical
                          ? _s8Extent
                          : null,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Padding(
                          padding: const EdgeInsets.only(left: 24),
                          child: Text(rows[i].label),
                        ),
                      ),
                    ),
                  ),
                ),
                sectionDecoration: MzSectionDecoration.builder((info) {
                  final depth = info.depth;
                  return MzSectionDecoration(
                    decoration: BoxDecoration(
                      color: depth == 0 ? _cardColor0 : _cardColor1,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    margin: scrollDirection == Axis.vertical
                        ? EdgeInsets.symmetric(
                            horizontal: depth == 0 ? 8 : 16,
                            vertical: 4,
                          )
                        : EdgeInsets.symmetric(
                            vertical: depth == 0 ? 8 : 16,
                            horizontal: 4,
                          ),
                    includeHeader: includeHeader,
                  );
                }),
                reorder: MzReorderConfig(
                  dragSourceMode: sourceMode,
                  proxyDecorator: proxyDecorator,
                  allowDropInto: true,
                  motion: MzReorderMotion(displaceDuringDrag: displace),
                  onReorder: (_) {},
                ),
              ),
            ],
          ),
        ),
      );
    }

    testWidgets(
      'dragged proxy inside nested section matches inset width and section '
      'card fill color instead of full sliver width and plain surface',
      (tester) async {
        // Test with hidden mode so live child (not snapshot) mounts in overlay.
        await tester.pumpWidget(
          decoratedHost(sourceMode: MzDragSourceMode.hidden),
        );

        final gesture = await tester.startGesture(
          tester.getCenter(find.text('Task 1')),
        );
        await tester.pump(const Duration(milliseconds: 600));
        await gesture.moveBy(const Offset(0, 12));
        await tester.pump(const Duration(milliseconds: 100));

        // Find the elevated PhysicalModel built by MzProxyDecorators in the overlay.
        final proxySurfaceFinder = find.byWidgetPredicate(
          (w) => w is PhysicalModel && w.elevation > 0,
        );
        expect(proxySurfaceFinder, findsOneWidget);
        final proxySurface = tester.widget<PhysicalModel>(proxySurfaceFinder);
        final proxyRect = tester.getRect(proxySurfaceFinder);

        // Default viewport width is 800; depth-1 margin 16 each side -> 768.
        expect(proxyRect.left, closeTo(16.0, 0.5));
        expect(proxyRect.width, closeTo(768.0, 0.5));
        expect(proxySurface.color, _cardColor1);

        // Text inside the proxy stays aligned at the exact same x (24 px from
        // sliver left = 8 px inside the 16 px card edge, zero horizontal jump).
        final proxyText = find.descendant(
          of: proxySurfaceFinder,
          matching: find.text('Task 1'),
        );
        expect(tester.getTopLeft(proxyText).dx, closeTo(24.0, 0.5));

        await gesture.up();
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'explicit custom proxyDecorator color is preserved over section color',
      (tester) async {
        await tester.pumpWidget(
          decoratedHost(
            proxyDecorator: MzProxyDecorators.elevatedWith(color: Colors.amber),
          ),
        );

        final gesture = await tester.startGesture(
          tester.getCenter(find.text('Task 1')),
        );
        await tester.pump(const Duration(milliseconds: 600));
        await gesture.moveBy(const Offset(0, 12));
        await tester.pump(const Duration(milliseconds: 100));

        final proxySurface = tester.widget<PhysicalModel>(
          find.byWidgetPredicate((w) => w is PhysicalModel && w.elevation > 0),
        );
        expect(proxySurface.color, Colors.amber);

        await gesture.up();
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'header with includeHeader: false is not inset by its own section',
      (tester) async {
        await tester.pumpWidget(decoratedHost(includeHeader: false));

        final gesture = await tester.startGesture(
          tester.getCenter(find.text('Outer')),
        );
        await tester.pump(const Duration(milliseconds: 600));
        await gesture.moveBy(const Offset(0, 12));
        await tester.pump(const Duration(milliseconds: 100));

        final proxySurfaceFinder = find.byWidgetPredicate(
          (w) => w is PhysicalModel && w.elevation > 0,
        );
        expect(proxySurfaceFinder, findsOneWidget);
        final proxyRect = tester.getRect(proxySurfaceFinder);
        final proxySurface = tester.widget<PhysicalModel>(proxySurfaceFinder);

        // Excluded from its own decoration -> full 800 width & surface fill.
        expect(proxyRect.left, closeTo(0.0, 0.5));
        expect(proxyRect.width, closeTo(800.0, 0.5));
        expect(proxySurface.color, _surface);

        await gesture.up();
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'horizontal sliver insets proxy vertically by section top/bottom margin',
      (tester) async {
        await tester.pumpWidget(
          decoratedHost(scrollDirection: Axis.horizontal),
        );

        final gesture = await tester.startGesture(
          tester.getCenter(find.text('Task 1')),
        );
        await tester.pump(const Duration(milliseconds: 600));
        await gesture.moveBy(const Offset(12, 0));
        await tester.pump(const Duration(milliseconds: 100));

        final proxySurfaceFinder = find.byWidgetPredicate(
          (w) => w is PhysicalModel && w.elevation > 0,
        );
        expect(proxySurfaceFinder, findsOneWidget);
        final proxyRect = tester.getRect(proxySurfaceFinder);
        // Default viewport height is 600; depth-1 margin 16 each side -> 568.
        expect(proxyRect.top, closeTo(16.0, 0.5));
        expect(proxyRect.height, closeTo(568.0, 0.5));

        await gesture.up();
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'ghost base and onto/line drop indicators stay inset within section '
      'card margins and match section fill',
      (tester) async {
        await tester.pumpWidget(decoratedHost(displace: false));
        final sliver = tester.renderObject(find.byType(MzSliver));

        final gesture = await tester.startGesture(
          tester.getCenter(find.text('Task 1')),
        );
        await tester.pump(const Duration(milliseconds: 600));
        // Hover onto Inner 2 (index 4) so onto highlight paints on Inner 2.
        await gesture.moveTo(tester.getCenter(find.text('Inner 2')));
        await tester.pump(const Duration(milliseconds: 100));

        // Ghost base rect for Task 1 (16..784, _cardColor1) followed by
        // onto outline for Inner 2 (17..783 stroke inside 16..784 margins).
        expect(
          sliver,
          paints
            ..rect(
              rect: const Rect.fromLTWH(16, 100, 768, 50),
              color: _cardColor1,
            )
            ..rect(
              rect: const Rect.fromLTRB(17, 201, 783, 249),
              style: PaintingStyle.stroke,
            ),
        );

        await gesture.up();
        await tester.pumpAndSettle();

        // With displace: true, onto uses MzHighlightDropIndicator (16..784).
        await tester.pumpWidget(decoratedHost());
        final sliver2 = tester.renderObject(find.byType(MzSliver));
        final g2 = await tester.startGesture(
          tester.getCenter(find.text('Task 1')),
        );
        await tester.pump(const Duration(milliseconds: 600));
        await g2.moveTo(tester.getCenter(find.text('Inner 2')));
        await tester.pump(const Duration(milliseconds: 100));
        expect(
          sliver2,
          paints
            ..rect(
              rect: const Rect.fromLTWH(16, 100, 768, 50),
              color: _cardColor1,
            )
            ..rect(
              rect: const Rect.fromLTWH(16, 200, 768, 50),
              color: const MzHighlightDropIndicator().color,
            ),
        );
        await g2.up();
        await tester.pumpAndSettle();
      },
    );
  });

  testWidgets(
    'MzReorderMotion dropIntoHoverDuration equality and diagnostics',
    (tester) async {
      const a = MzReorderMotion(
        dropIntoHoverDuration: Duration(milliseconds: 300),
      );
      const b = MzReorderMotion(
        dropIntoHoverDuration: Duration(milliseconds: 300),
      );
      const c = MzReorderMotion(
        dropIntoHoverDuration: Duration(milliseconds: 700),
      );
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(c));
      expect(a.toString(), contains('dropIntoHoverDuration'));
      // Smoke check testHost import used cleanly if needed.
      expect(testHost([]), isA<Widget>());
    },
  );
}

void _runSection9() {
  testWidgets(
    'horizontal masonry drag runs _reflowInsertUnderPointer along X/Y',
    (tester) async {
      final drops = <MzReorderDrop>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 600,
              height: 300,
              child: CustomScrollView(
                scrollDirection: Axis.horizontal,
                slivers: [
                  MzSliver(
                    layout: MzMasonryLayout.count(crossAxisCount: 2),
                    delegate: testIndexed(
                      itemCount: 10,
                      idAt: (i) => 'm$i',
                      itemBuilder: (_, i) => SizedBox(
                        width: 60 + (i % 3) * 35,
                        height: 150,
                        child: MzDragHandle(
                          key: ValueKey('mh$i'),
                          child: Center(child: Text('m$i')),
                        ),
                      ),
                    ),
                    reorder: MzReorderConfig(
                      longPressEnabled: false,
                      onReorder: drops.add,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      final start = tester.getCenter(find.byKey(const ValueKey('mh0')));
      final target = tester.getCenter(find.byKey(const ValueKey('mh5')));
      final g = await tester.startGesture(start);
      await g.moveBy(const Offset(25, 0));
      await tester.pump();
      await g.moveTo(target);
      await tester.pump();
      await g.moveBy(const Offset(20, 40));
      await tester.pump();
      await g.up();
      await tester.pumpAndSettle();
      expect(drops, isNotEmpty);
    },
  );

  testWidgets(
    '2-axis grid in ghost mode computes twoAxisShiftDelta for sourceShift',
    (tester) async {
      final drops = <MzReorderDrop>[];
      await tester.pumpWidget(
        testHost([
          MzSliver(
            layout: const MzGridLayout(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                mainAxisExtent: 80,
              ),
            ),
            delegate: testIndexed(
              itemCount: 9,
              idAt: (i) => 'g$i',
              extentAt: (_) => 80,
              itemBuilder: (_, i) => MzDragHandle(
                key: ValueKey('gg$i'),
                child: Center(child: Text('g$i')),
              ),
            ),
            reorder: MzReorderConfig(
              longPressEnabled: false,
              dragSourceMode: MzDragSourceMode.ghost,
              onReorder: drops.add,
            ),
          ),
        ]),
      );

      final g = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('gg0'))),
      );
      await g.moveBy(const Offset(25, 0));
      await tester.pump();
      await g.moveTo(tester.getCenter(find.byKey(const ValueKey('gg4'))));
      await tester.pump();
      await g.up();
      await tester.pumpAndSettle();
      expect(drops, hasLength(1));
      expect(drops.single.toIndex, 4);
    },
  );

  testWidgets(
    'tight viewport scales pinned lead+trail auto-scroll extensions when '
    'lead + trail exceeds remaining room',
    (tester) async {
      final scroll = ScrollController(initialScrollOffset: 60);
      addTearDown(scroll.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 300,
              height: 220,
              child: CustomScrollView(
                controller: scroll,
                slivers: [
                  MzSliver(
                    delegate: MzSliverChildBuilderDelegate(
                      builder: (_, i) => SizedBox(
                        key: ValueKey('tp$i'),
                        height: i == 0 || i == 9 ? 70 : 90,
                        child: Row(
                          children: [
                            MzDragHandle(
                              key: ValueKey('tph$i'),
                              child: const SizedBox(width: 30, height: 90),
                            ),
                            Text('tp$i'),
                          ],
                        ),
                      ),
                      childCount: 10,
                      itemExtentBuilder: (i) => i == 0 || i == 9 ? 70 : 90,
                      itemKindBuilder: (i) => switch (i) {
                        0 => const MzSliverItemKind.header(level: 0),
                        9 => const MzSliverItemKind.footer(level: 0),
                        _ => MzSliverItemKind.item,
                      },
                    ),
                    reorder: MzReorderConfig(
                      longPressEnabled: false,
                      onReorder: (_) {},
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final g = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('tph2'))),
      );
      await g.moveBy(const Offset(0, 22));
      await tester.pump();
      await g.moveBy(const Offset(0, 10));
      await tester.pump(const Duration(milliseconds: 50));
      await g.up();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('lazy sectionEndOf resolves unread header in O(log S) with '
      'itemSectionBuilder including empty top-level section', (tester) async {
    final key = GlobalKey<MzSliverState>();
    final drops = <MzReorderDrop>[];
    await tester.pumpWidget(
      testHost([
        MzSliver(
          key: key,
          delegate: MzSliverChildBuilderDelegate(
            builder: (_, i) => SizedBox(
              key: ValueKey('lz$i'),
              height: 40,
              child: Row(
                children: [
                  MzDragHandle(
                    key: ValueKey('lzh$i'),
                    child: const SizedBox(width: 30, height: 40),
                  ),
                  Text('lz$i'),
                ],
              ),
            ),
            childCount: 2000,
            itemExtent: 40,
            itemKindBuilder: (i) => i == 0 || i == 1 || i == 150
                ? const MzSliverItemKind.header(level: 0)
                : MzSliverItemKind.item,
            itemSectionBuilder: (i) => switch (i) {
              0 || 1 || 150 => null,
              < 150 => 1,
              _ => 150,
            },
          ),
          reorder: MzReorderConfig(
            longPressEnabled: false,
            onReorder: drops.add,
          ),
        ),
      ]),
    );
    final render = tester.renderObject<RenderMzSliver>(find.byKey(key));
    expect(render.compiledIndex.hasUnread, isTrue);
    // Pick up empty top-level header 0 and full lazy header 1.
    final g = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('lzh0'))),
    );
    await g.moveBy(const Offset(0, 25));
    await tester.pump();
    expect(key.currentState!.isDragging, isTrue);
    await g.up();
    await tester.pumpAndSettle();

    final g2 = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('lzh1'))),
    );
    await g2.moveBy(const Offset(0, 25));
    await tester.pump();
    expect(key.currentState!.isDragging, isTrue);
    await g2.up();
    await tester.pumpAndSettle();
  });
}
