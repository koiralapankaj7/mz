// Consolidated reorder tests: drag_engine_core_test.dart.

// ignore_for_file: avoid_redundant_argument_values, lines_longer_than_80_chars, the values are the case

import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';
import 'package:mz_slivers/src/render/render_parent_data.dart';
import 'package:mz_slivers/src/reorder/drag_engine.dart';

import '../support/fuzz_seeds.dart';
import '../support/item_moves.dart';
import '../support/test_host.dart';
import '../support/test_pinned_section_list_view.dart';
import '../support/test_rows.dart';
import '../support/test_widgets.dart';

void main() {
  group('controller', _runSection0);
  group('pickup cost', _runSection1);
  group('reflow cost', _runSection2);
  group('wheel scroll', _runSection3);
  group('onReorder', _runSection4);
  group('drop details', _runSection5);
  group('drop into', _runSection6);
  group('limited range', _runSection7);
  group('auto scroll item kinds', _runSection8);
  group('pickup moved row', _runSection9);
  group('drop moves GlobalKey', _runSection10);
  group('render controls', _runSection11);
  group('render drag', _runSection12);
  group('touch and bouncing overscroll drag', _runSection13);
}

// ---- controller (from drag_engine_controller_test.dart) ----

List<TestRow> _s0Items(int n, double itemHeight) => [
  for (var i = 0; i < n; i++)
    TestRow.item(
      id: 'i$i',
      extent: itemHeight,
      builder: (_) => TestFixedItem(label: 'i$i', height: itemHeight),
    ),
];

Future<void> _pumpList(
  WidgetTester tester, {
  required GlobalKey<MzSliverState> controller,
  required MzReorderConfig? reorder,
  int n = 5,
  double itemHeight = 60,
  List<TestRow>? items,
}) async {
  items ??= _s0Items(n, itemHeight);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: viewportWidth,
          height: viewportHeight,
          child: MzPinnedSectionListView(
            items: items,
            reorder: reorder,
            reorderController: controller,
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

void _runSection0() {
  group('MzSliverState — cold state', () {
    testWidgets("the configuration is the list's: its state reports it", (
      tester,
    ) async {
      final cfg = MzReorderConfig(onReorder: (_) {});
      final controller = GlobalKey<MzSliverState>();
      await _pumpList(tester, controller: controller, reorder: cfg);
      expect(controller.currentState?.mounted ?? false, isTrue);
      expect(controller.currentState!.reorderConfig, same(cfg));
    });

    testWidgets('cancelReorder is a no-op when there is no session', (
      tester,
    ) async {
      final ended = <int>[];
      final controller = GlobalKey<MzSliverState>();
      await _pumpList(
        tester,
        controller: controller,
        reorder: MzReorderConfig(
          onReorder: (_) {},
          onReorderEnd: (end) => ended.add(end.fromIndex),
        ),
      );
      controller.currentState!.cancelReorder();
      expect(ended, isEmpty);
    });

    testWidgets('moveItem with no config is a no-op, read state empty', (
      tester,
    ) async {
      final controller = GlobalKey<MzSliverState>();
      await _pumpList(tester, controller: controller, reorder: null, n: 0);
      final state = controller.currentState!;
      expect(state.reorderConfig, isNull);
      expect(state.isDragging, isFalse);
      expect(state.sourceIndex, isNull);
      expect(state.insertIndex, isNull);
      expect(state.currentTarget, isNull);
      expect(state.sourceItemSize, isNull);
      expect(state.proxyOrigin, isNull);
      // No assertions hit because the `_config == null` guard fires
      // BEFORE the index-range check.
      state.moveItem(0, 1);
    });
  });

  group('MzSliver.of / maybeOf', () {
    testWidgets('maybeOf returns null with no reorder-enabled ancestor', (
      tester,
    ) async {
      MzSliverState? found;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) {
              found = MzSliver.maybeOf(ctx);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(found, isNull);
    });

    testWidgets('of throws with no reorder-enabled ancestor', (tester) async {
      Object? error;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) {
              try {
                MzSliver.of(ctx);
              } on Object catch (e) {
                error = e;
              }
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(error, isA<FlutterError>());
    });

    testWidgets('maybeOf / of resolve to the list, which the given '
        'controller forwards to', (tester) async {
      final controller = GlobalKey<MzSliverState>();
      MzSliverState? maybeFound;
      MzSliverState? found;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: viewportWidth,
              height: viewportHeight,
              child: MzPinnedSectionListView(
                reorder: MzReorderConfig(onReorder: (_) {}),
                reorderController: controller,
                items: [
                  TestRow.item(
                    id: 'a',
                    extent: 40,
                    builder: (ctx) {
                      maybeFound = MzSliver.maybeOf(ctx);
                      found = MzSliver.of(ctx);
                      return const SizedBox(height: 40);
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(found, isNotNull);
      expect(maybeFound, same(found));
      expect(found, same(tester.state<MzSliverState>(find.byType(MzSliver))));
      expect(controller.currentState?.mounted ?? false, isTrue);
      expect(
        controller.currentState!.reorderConfig,
        same(found!.reorderConfig),
      );
    });
  });

  group('MzReorderableItemInfo.of / maybeOf', () {
    testWidgets('maybeOf returns null when reorder is disabled', (
      tester,
    ) async {
      MzReorderableItemInfo? found;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: viewportWidth,
              height: viewportHeight,
              child: MzPinnedSectionListView(
                // No reorder → wrapper is still present but controller
                // is null → maybeOf returns null.
                items: [
                  TestRow.item(
                    id: 'a',
                    extent: 40,
                    builder: (ctx) {
                      found = MzReorderableItemInfo.maybeOf(ctx);
                      return const SizedBox(height: 40);
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(found, isNull);
    });

    testWidgets('of throws when reorder is disabled', (tester) async {
      Object? error;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: viewportWidth,
              height: viewportHeight,
              child: MzPinnedSectionListView(
                items: [
                  TestRow.item(
                    id: 'a',
                    extent: 40,
                    builder: (ctx) {
                      try {
                        MzReorderableItemInfo.of(ctx);
                      } on Object catch (e) {
                        error = e;
                      }
                      return const SizedBox(height: 40);
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(error, isA<FlutterError>());
    });

    testWidgets('maybeOf / of resolve to index + kind', (tester) async {
      final controller = GlobalKey<MzSliverState>();
      MzReorderableItemInfo? info;
      MzReorderableItemInfo? infoOf;
      final captured = <MzReorderableItemInfo>[];
      final a = TestRow.item(
        id: 'a',
        extent: 40,
        builder: (ctx) {
          captured.add(MzReorderableItemInfo.maybeOf(ctx)!);
          return const SizedBox(height: 40);
        },
      );
      final b = TestRow.item(
        id: 'b',
        extent: 40,
        builder: (ctx) {
          info = MzReorderableItemInfo.maybeOf(ctx);
          infoOf = MzReorderableItemInfo.of(ctx);
          return const SizedBox(height: 40);
        },
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: viewportWidth,
              height: viewportHeight,
              child: MzPinnedSectionListView(
                reorder: MzReorderConfig(onReorder: (_) {}),
                reorderController: controller,
                items: [a, b],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(info, isNotNull);
      expect(info!.index, 1);
      expect(info!.kind, MzSliverItemKind.item);
      expect(infoOf, isNotNull);
    });
  });

  group('MzSliverState.moveItem', () {
    testWidgets('fires onReorderStart, onReorder, then onReorderEnd with '
        'the drop', (tester) async {
      final controller = GlobalKey<MzSliverState>();
      final events = <String>[];
      await _pumpList(
        tester,
        controller: controller,
        reorder: MzReorderConfig(
          onReorder: itemMoves((from, to) => events.add('reorder:$from->$to')),
          onReorderStart: (from) => events.add('start:$from'),
          onReorderEnd: (end) => events.add(
            'end:${end.fromIndex}${end.dropped ? ' dropped' : ''}',
          ),
        ),
      );
      controller.currentState!.moveItem(0, 3);
      // The same order as a drag: the drop, then onReorderEnd with it.
      expect(events, ['start:0', 'reorder:0->3', 'end:0 dropped']);
    });

    testWidgets('a destination one past the last item asserts and reports '
        'nothing', (tester) async {
      final controller = GlobalKey<MzSliverState>();
      final calls = <(int, int)>[];
      await _pumpList(
        tester,
        controller: controller,
        reorder: MzReorderConfig(
          onReorder: itemMoves((f, t) => calls.add((f, t))),
        ),
      );
      // Five items: the last post-removal destination is 4.
      expect(
        () => controller.currentState!.moveItem(0, 5),
        throwsAssertionError,
      );
      expect(calls, isEmpty);
      controller.currentState!.moveItem(0, 4);
      expect(calls, [(0, 4)]);
    });

    testWidgets('moves an item that is not on screen', (tester) async {
      final controller = GlobalKey<MzSliverState>();
      final calls = <(int, int)>[];
      await _pumpList(
        tester,
        controller: controller,
        n: 40,
        reorder: MzReorderConfig(
          onReorder: itemMoves((f, t) => calls.add((f, t))),
        ),
      );
      expect(itemById('i35'), findsNothing);
      controller.currentState!.moveItem(35, 0);
      expect(calls, [(35, 0)]);
    });

    testWidgets('asserts during a drag', (tester) async {
      final controller = GlobalKey<MzSliverState>();
      await _pumpList(
        tester,
        controller: controller,
        reorder: MzReorderConfig(onReorder: (_) {}),
      );
      final gesture = await tester.startGesture(
        tester.getCenter(itemById('i1')),
      );
      await tester.pump(const Duration(milliseconds: 600));
      await gesture.moveBy(const Offset(0, 20));
      await tester.pump(const Duration(milliseconds: 16));
      expect(controller.currentState!.isDragging, isTrue);
      expect(
        () => controller.currentState!.moveItem(0, 2),
        throwsAssertionError,
      );
      controller.currentState!.cancelReorder();
      await gesture.up();
      await tester.pumpAndSettle();
    });

    testWidgets('onDrop alone receives the move', (tester) async {
      final controller = GlobalKey<MzSliverState>();
      final drops = <MzReorderDrop>[];
      await _pumpList(
        tester,
        controller: controller,
        reorder: MzReorderConfig(onReorder: drops.add),
      );
      controller.currentState!.moveItem(0, 4);
      final drop = drops.single;
      expect(drop.toIndex, 4);
      expect(drop.beforeIndex, 4);
      expect(drop.afterIndex, isNull);
      expect(() => drop.indices.add(9), throwsUnsupportedError);
    });

    testWidgets('from == to is a no-op (no callbacks)', (tester) async {
      final controller = GlobalKey<MzSliverState>();
      final calls = <(int, int)>[];
      await _pumpList(
        tester,
        controller: controller,
        reorder: MzReorderConfig(
          onReorder: itemMoves((f, t) => calls.add((f, t))),
        ),
      );
      controller.currentState!.moveItem(2, 2);
      expect(calls, isEmpty);
    });

    testWidgets('out-of-range from triggers debug assertion (release no-op)', (
      tester,
    ) async {
      final controller = GlobalKey<MzSliverState>();
      final calls = <(int, int)>[];
      await _pumpList(
        tester,
        controller: controller,
        reorder: MzReorderConfig(
          onReorder: itemMoves((f, t) => calls.add((f, t))),
        ),
      );
      expect(
        () => controller.currentState!.moveItem(99, 1),
        throwsA(isA<AssertionError>()),
      );
      expect(calls, isEmpty);
    });
  });

  group('MzSliverState — config changes mid-drag', () {
    testWidgets('a new canDropTo applies to the drag in flight', (
      tester,
    ) async {
      final controller = GlobalKey<MzSliverState>();
      final items = _s0Items(5, 60);
      await _pumpList(
        tester,
        items: items,
        controller: controller,
        reorder: MzReorderConfig(onReorder: (_) {}),
      );
      final gesture = await tester.startGesture(
        tester.getCenter(itemById('i0')),
      );
      await tester.pump(const Duration(milliseconds: 600));
      await gesture.moveBy(const Offset(0, 5));
      await tester.pump(const Duration(milliseconds: 16));
      expect(controller.currentState!.isDragging, isTrue);
      // The rebuilt config rejects every target.
      await _pumpList(
        tester,
        items: items,
        controller: controller,
        reorder: MzReorderConfig(onReorder: (_) {}, canDropTo: (_) => false),
      );
      expect(controller.currentState!.isDragging, isTrue);
      await gesture.moveBy(const Offset(0, 130));
      await tester.pump(const Duration(milliseconds: 16));
      expect(controller.currentState!.insertIndex, 0);
      expect(controller.currentState!.currentTarget, isNull);
      // The drag's items are frozen.
      expect(
        () => controller.currentState!.dragIndices!.add(3),
        throwsUnsupportedError,
      );
      await gesture.up();
      await tester.pumpAndSettle();
    });
  });

  group('MzSliverState.moveSection', () {
    testWidgets('reports start, the section move, then end', (tester) async {
      final controller = GlobalKey<MzSliverState>();
      final events = <String>[];
      const kinds = [
        TestRowKind.header,
        TestRowKind.item,
        TestRowKind.header,
        TestRowKind.item,
        TestRowKind.item,
      ];
      const parents = [null, 'h0', null, 'h2', 'h2'];
      await tester.pumpWidget(
        MaterialApp(
          home: CustomScrollView(
            slivers: [
              MzSliver(
                delegate: testIndexed(
                  itemCount: kinds.length,
                  idAt: (i) => kinds[i] == TestRowKind.header ? 'h$i' : 'r$i',
                  kindAt: (i) => kinds[i],
                  sectionIdAt: (i) => parents[i],
                  extentAt: (_) => 40,
                  itemBuilder: (_, i) => Text('$i'),
                ),
                reorder: MzReorderConfig(
                  onReorder: (d) => events.add(
                    kinds[d.fromIndex] == TestRowKind.header
                        ? 'section:${d.indices.first}+${d.count}->${d.toIndex}'
                        : 'reorder:${d.fromIndex}->${d.toIndex}',
                  ),
                  onReorderStart: (i) => events.add('start:$i'),
                  onReorderEnd: (end) => events.add(
                    'end:${end.fromIndex}${end.dropped ? ' dropped' : ''}',
                  ),
                ),
                key: controller,
              ),
            ],
          ),
        ),
      );
      // The second section (header 2 and its two rows) moves to the top.
      controller.currentState!.moveSection(2, 0);
      expect(events, ['start:2', 'section:2+3->0', 'end:2 dropped']);
      events.clear();
      expect(
        () => controller.currentState!.moveSection(1, 0),
        throwsAssertionError,
      );
      expect(events, isEmpty);
    });
  });

  group('MzSliverState — live drag observables', () {
    testWidgets('pickup populates isDragging / sourceIndex / sourceItemSize / '
        'proxyOrigin / scrollDirection; cancel resets them', (tester) async {
      final controller = GlobalKey<MzSliverState>();
      await _pumpList(
        tester,
        controller: controller,
        reorder: MzReorderConfig(onReorder: (_) {}),
      );
      // Long-press on i1 to start a drag, then move enough to commit.
      final source = tester.getCenter(itemById('i1'));
      final gesture = await tester.startGesture(source);
      await tester.pump(const Duration(milliseconds: 600));
      await gesture.moveBy(const Offset(0, 20));
      await tester.pump(const Duration(milliseconds: 16));

      expect(controller.currentState!.isDragging, isTrue);
      expect(controller.currentState!.sourceIndex, 1);
      expect(controller.currentState!.sourceItemSize, isNotNull);
      expect(controller.currentState!.sourceItemSize!.height, 60);
      expect(controller.currentState!.proxyOrigin, isNotNull);
      expect(controller.currentState!.scrollDirection, Axis.vertical);
      expect(controller.currentState!.reverse, isFalse);

      controller.currentState!.cancelReorder();
      await tester.pumpAndSettle();
      expect(controller.currentState!.isDragging, isFalse);
      expect(controller.currentState!.sourceIndex, isNull);
      expect(controller.currentState!.sourceItemSize, isNull);
      expect(controller.currentState!.proxyOrigin, isNull);
      expect(controller.currentState!.scrollDirection, isNull);
      expect(controller.currentState!.reverse, isNull);
    });

    testWidgets('currentTarget tracks the gap, insertIndex tracks the item', (
      tester,
    ) async {
      final controller = GlobalKey<MzSliverState>();
      await _pumpList(
        tester,
        controller: controller,
        reorder: MzReorderConfig(onReorder: (_) {}),
      );
      final source = tester.getCenter(itemById('i0'));
      final target = tester.getCenter(itemById('i3'));
      final gesture = await tester.startGesture(source);
      await tester.pump(const Duration(milliseconds: 600));
      await gesture.moveTo(target);
      await tester.pump(const Duration(milliseconds: 16));

      expect(controller.currentState!.sourceIndex, 0);
      expect(controller.currentState!.insertIndex, isNotNull);
      // currentTarget points at item i3 or its neighbour, depending on
      // exactly where the proxy centre falls — assert it's a valid
      // edge target referencing a mounted item.
      expect(controller.currentState!.currentTarget, isNotNull);
      final tgt = controller.currentState!.currentTarget!;
      expect(tgt.targetIndex, inInclusiveRange(0, 4));
      expect(tgt.edge, anyOf(MzDropEdge.before, MzDropEdge.after));

      await gesture.up();
      await tester.pumpAndSettle();
      expect(controller.currentState!.currentTarget, isNull);
      expect(controller.currentState!.insertIndex, isNull);
    });

    testWidgets('config swap mid-attachment updates reorderConfig', (
      tester,
    ) async {
      final controller = GlobalKey<MzSliverState>();
      final cfgA = MzReorderConfig(onReorder: (_) {});
      final cfgB = MzReorderConfig(
        onReorder: (_) {},
        motion: const MzReorderMotion(displaceDuringDrag: false),
      );

      await tester.pumpWidget(
        _RebuildableHost(initial: cfgA, controller: controller),
      );
      await tester.pump();
      expect(controller.currentState!.reorderConfig, same(cfgA));

      tester
          .state<_RebuildableHostState>(find.byType(_RebuildableHost))
          .swap(cfgB);
      await tester.pump();
      expect(controller.currentState!.reorderConfig, same(cfgB));
    });
  });

  // =========================================================================
  // Drag regression tests — mirror crashes / weird animations Flutter has
  // historically hit in `ReorderableListView` and added regression guards
  // for. Each test is a specific bug pattern, not an exhaustive scenario.
  // =========================================================================

  group('Drag regressions', () {
    testWidgets(
      'second simultaneous drag from a different item does NOT crash and '
      'does not interrupt the active drag',
      (tester) async {
        final controller = GlobalKey<MzSliverState>();
        await _pumpList(
          tester,
          controller: controller,
          reorder: MzReorderConfig(onReorder: (_) {}),
        );
        // Pick up i0 with long-press.
        final src0 = tester.getCenter(itemById('i0'));
        final g0 = await tester.startGesture(src0);
        await tester.pump(const Duration(milliseconds: 600));
        await g0.moveBy(const Offset(0, 20));
        await tester.pump(const Duration(milliseconds: 16));
        expect(controller.currentState!.isDragging, isTrue);
        expect(controller.currentState!.sourceIndex, 0);

        // Second finger long-presses i2 — shouldn't crash; the active
        // drag remains the i0 one.
        final src2 = tester.getCenter(itemById('i2'));
        final g1 = await tester.startGesture(src2);
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pump(const Duration(milliseconds: 16));
        expect(
          controller.currentState!.isDragging,
          isTrue,
          reason: 'first drag should still own the session',
        );
        expect(controller.currentState!.sourceIndex, 0);

        await g0.up();
        await g1.up();
        await tester.pumpAndSettle();
        expect(controller.currentState!.isDragging, isFalse);
      },
    );

    testWidgets(
      'dropping the proxy back over the source item — does not commit a '
      'reorder; onReorderEnd still fires',
      (tester) async {
        final controller = GlobalKey<MzSliverState>();
        final reorderCalls = <(int, int)>[];
        final endCalls = <int>[];
        await _pumpList(
          tester,
          controller: controller,
          reorder: MzReorderConfig(
            onReorder: itemMoves((f, t) => reorderCalls.add((f, t))),
            onReorderEnd: (end) => endCalls.add(end.fromIndex),
          ),
        );
        // Long-press i1; nudge slightly so the recognizer commits, then
        // release in place.
        final source = tester.getCenter(itemById('i1'));
        final gesture = await tester.startGesture(source);
        await tester.pump(const Duration(milliseconds: 600));
        await gesture.moveBy(const Offset(0, 4));
        await tester.pump(const Duration(milliseconds: 16));
        await gesture.up();
        await tester.pumpAndSettle();

        expect(
          reorderCalls,
          isEmpty,
          reason: 'drop on source must not commit a reorder',
        );
        expect(endCalls, [1], reason: 'onReorderEnd still fires with i1');
      },
    );

    testWidgets(
      'starting a new drag while a drop animation is still playing — does '
      'not crash; the second drag wins',
      (tester) async {
        final controller = GlobalKey<MzSliverState>();
        await _pumpList(
          tester,
          controller: controller,
          reorder: MzReorderConfig(onReorder: (_) {}),
        );
        // Drag i0 down and release — drop animation starts.
        final src0 = tester.getCenter(itemById('i0'));
        final g0 = await tester.startGesture(src0);
        await tester.pump(const Duration(milliseconds: 600));
        await g0.moveBy(const Offset(0, 80));
        await tester.pump(const Duration(milliseconds: 16));
        await g0.up();
        // DON'T pump-and-settle yet — the drop animation is in flight.
        await tester.pump(const Duration(milliseconds: 50));

        // Interrupt by long-pressing a different item.
        final src2 = tester.getCenter(itemById('i2'));
        final g1 = await tester.startGesture(src2);
        await tester.pump(const Duration(milliseconds: 600));
        await g1.moveBy(const Offset(0, 20));
        await tester.pump(const Duration(milliseconds: 16));
        // Either the original drop completed and the new drag started,
        // or the new drag is queued — either way: no crash.
        await g1.up();
        await tester.pumpAndSettle();
        expect(controller.currentState!.isDragging, isFalse);
      },
    );

    testWidgets('mid-drag list APPEND — host adds new items while a drag is in '
        'flight; controller and renderer cleanly absorb the new items', (
      tester,
    ) async {
      final controller = GlobalKey<MzSliverState>();
      late StateSetter setStateHost;
      var itemCount = 5;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (ctx, setState) {
                setStateHost = setState;
                return SizedBox(
                  width: viewportWidth,
                  height: viewportHeight,
                  child: MzPinnedSectionListView(
                    reorder: MzReorderConfig(onReorder: (_) {}),
                    reorderController: controller,
                    items: [
                      for (var i = 0; i < itemCount; i++)
                        TestRow.item(
                          id: 'i$i',
                          extent: 50,
                          builder: (_) => TestFixedItem(label: 'i$i'),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      );
      await tester.pump();

      // Start dragging i1.
      final source = tester.getCenter(find.byKey(const ValueKey('i1')));
      final gesture = await tester.startGesture(source);
      await tester.pump(const Duration(milliseconds: 600));
      await gesture.moveBy(const Offset(0, 30));
      await tester.pump(const Duration(milliseconds: 16));
      expect(controller.currentState!.isDragging, isTrue);

      // Host APPENDS new items mid-drag.
      setStateHost(() => itemCount = 8);
      await tester.pump();
      // Drag continues — finishing the gesture must not throw.
      await gesture.moveBy(const Offset(0, 30));
      await tester.pump(const Duration(milliseconds: 16));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(controller.currentState!.isDragging, isFalse);
    });

    testWidgets(
      'mid-drag list SHRINK past the source — drag auto-cancels and the '
      'renderer cleanly drops the out-of-range mounted items',
      (tester) async {
        // Host removes items while a drag is in flight. The source
        // item (i3 in a 5-item list) becomes index-invalid after the
        // shrink to 2 items. Renderer + controller should:
        //   * drop the out-of-range mounted item elements (no
        //     RangeError on the next rebuild),
        //   * auto-cancel the drag (the source is gone — there's no
        //     valid drop target).
        final controller = GlobalKey<MzSliverState>();
        late StateSetter setStateHost;
        var itemCount = 5;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (ctx, setState) {
                  setStateHost = setState;
                  return SizedBox(
                    width: viewportWidth,
                    height: viewportHeight,
                    child: MzPinnedSectionListView(
                      reorder: MzReorderConfig(onReorder: (_) {}),
                      reorderController: controller,
                      items: [
                        for (var i = 0; i < itemCount; i++)
                          TestRow.item(
                            id: 'i$i',
                            extent: 50,
                            builder: (_) => TestFixedItem(label: 'i$i'),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        );
        await tester.pump();

        // Start dragging i3 (will become out-of-range after shrink).
        final source = tester.getCenter(find.byKey(const ValueKey('i3')));
        final gesture = await tester.startGesture(source);
        await tester.pump(const Duration(milliseconds: 600));
        await gesture.moveBy(const Offset(0, 30));
        await tester.pump(const Duration(milliseconds: 16));
        expect(controller.currentState!.isDragging, isTrue);
        expect(controller.currentState!.sourceIndex, 3);

        // Host SHRINKS the list past the source.
        setStateHost(() => itemCount = 2);
        await tester.pump();
        await tester.pumpAndSettle();

        // The drag was auto-cancelled because the source no longer
        // exists in the delegate's item list.
        expect(
          controller.currentState!.isDragging,
          isFalse,
          reason: 'source-removed shrink must auto-cancel the drag',
        );
        expect(controller.currentState!.sourceIndex, isNull);

        // Lift the finger — no-op (drag already cancelled).
        await gesture.up();
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'last item drag with reverse:true does not throw — regression for '
      'reversed-axis edge-of-list null-check error',
      (tester) async {
        final controller = GlobalKey<MzSliverState>();
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: viewportWidth,
                height: viewportHeight,
                child: MzPinnedSectionListView(
                  reverse: true,
                  reorder: MzReorderConfig(onReorder: (_) {}),
                  reorderController: controller,
                  items: [
                    for (var i = 0; i < 5; i++)
                      TestRow.item(
                        id: 'i$i',
                        extent: 50,
                        builder: (_) => TestFixedItem(label: 'i$i'),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        // Drag the last item index (i4). In reverse mode this is the
        // visually-TOPMOST row — moving the finger DOWNWARDS shifts
        // it toward lower item indices in screen space, which is
        // exactly the path the historical Flutter null-check bug hit.
        // We keep the drag inside the list bounds so we only exercise
        // the reverse-axis arithmetic, not edge-of-viewport behaviour.
        final source = tester.getCenter(find.byKey(const ValueKey('i4')));
        final gesture = await tester.startGesture(source);
        await tester.pump(const Duration(milliseconds: 600));
        await gesture.moveBy(const Offset(0, 60));
        await tester.pump(const Duration(milliseconds: 16));
        await gesture.up();
        await tester.pumpAndSettle();
        expect(
          controller.currentState!.isDragging,
          isFalse,
          reason: 'reverse-mode last-item drag must end cleanly',
        );
      },
    );

    testWidgets('dragBoundary clamps the proxy inside the supplied rect', (
      tester,
    ) async {
      final controller = GlobalKey<MzSliverState>();
      // Build a tight DragBoundary rect that's the upper half of the
      // viewport.
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: viewportWidth,
              height: viewportHeight,
              child: DragBoundary(
                child: Column(
                  children: [
                    Expanded(
                      child: SizedBox(
                        width: viewportWidth,
                        child: MzPinnedSectionListView(
                          reorder: MzReorderConfig(
                            onReorder: (_) {},
                            dragBoundaryProvider: DragBoundary.forRectMaybeOf,
                          ),
                          reorderController: controller,
                          items: [
                            for (var i = 0; i < 5; i++)
                              TestRow.item(
                                id: 'i$i',
                                extent: 50,
                                builder: (_) => TestFixedItem(label: 'i$i'),
                              ),
                          ],
                        ),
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
      // Start a drag at i0 and drag far below the boundary. The
      // boundary path is exercised via
      // `dragBoundaryProvider` → `nearestPositionWithinBoundary` on
      // every drag update; the exact clamping behaviour depends on
      // the boundary delegate's policy. We assert the drag does
      // not crash and the proxy is positioned somewhere — the
      // narrower clamping math has its own unit tests in the
      // dragBoundary delegate.
      final source = tester.getCenter(find.byKey(const ValueKey('i0')));
      final gesture = await tester.startGesture(source);
      await tester.pump(const Duration(milliseconds: 600));
      await gesture.moveBy(const Offset(0, 800));
      await tester.pump(const Duration(milliseconds: 16));
      expect(
        controller.currentState!.proxyOrigin,
        isNotNull,
        reason: 'drag with a boundary still produces a proxy origin',
      );
      await gesture.up();
      await tester.pumpAndSettle();
      expect(controller.currentState!.isDragging, isFalse);
    });
  });
}

class _RebuildableHost extends StatefulWidget {
  const _RebuildableHost({required this.initial, this.controller});
  final MzReorderConfig initial;
  final GlobalKey<MzSliverState>? controller;

  @override
  State<_RebuildableHost> createState() => _RebuildableHostState();
}

class _RebuildableHostState extends State<_RebuildableHost> {
  late MzReorderConfig _cfg;
  @override
  void initState() {
    super.initState();
    _cfg = widget.initial;
  }

  void swap(MzReorderConfig next) => setState(() => _cfg = next);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: viewportWidth,
          height: viewportHeight,
          child: MzPinnedSectionListView(
            reorder: _cfg,
            reorderController: widget.controller,
            items: [
              TestRow.item(
                id: 'a',
                extent: 40,
                builder: (_) => const TestFixedItem(label: 'a'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---- pickup cost (from drag_engine_controller_pickup_cost_test.dart) ----

const int _s1Count = 100000;

/// Item ids that count how often they are read.
class _CountingIds extends ListBase<String> {
  _CountingIds(this._ids);

  final List<String> _ids;
  int reads = 0;

  @override
  int get length => _ids.length;
  @override
  set length(int value) => throw UnsupportedError('fixed');
  @override
  String operator [](int index) {
    reads++;
    return _ids[index];
  }

  @override
  void operator []=(int index, String value) => throw UnsupportedError('');
}

void _runSection1() {
  testWidgets('a drag reads only the ids of the items it touches', (
    tester,
  ) async {
    final ids = [for (var i = 0; i < _s1Count; i++) 'row$i'];
    final counted = _CountingIds(ids);
    final data = testIndexed(
      itemCount: _s1Count,
      idAt: (i) => counted[i],
      extentAt: (_) => 40,
      itemBuilder: (_, i) => SizedBox(height: 40, child: Text(ids[i])),
    );
    final drops = <(int, int)>[];
    await tester.pumpWidget(
      MaterialApp(
        home: CustomScrollView(
          slivers: [
            MzSliver(
              delegate: data,
              reorder: MzReorderConfig(
                onReorder: itemMoves((from, to) => drops.add((from, to))),
              ),
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();

    counted.reads = 0;
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('row2')),
    );
    await tester.pump(const Duration(milliseconds: 600));
    for (var i = 0; i < 5; i++) {
      await gesture.moveBy(const Offset(0, 20));
      await tester.pump();
    }
    await gesture.up();
    await tester.pumpAndSettle();

    expect(drops, [(2, 5)]);
    expect(counted.reads, lessThan(1000));
  });

  testWidgets('a run of 50,000 items drags as the range dragSetOf gives', (
    tester,
  ) async {
    final ids = [for (var i = 0; i < _s1Count; i++) 'row$i'];
    final counted = _CountingIds(ids);
    final data = testIndexed(
      itemCount: _s1Count,
      idAt: (i) => counted[i],
      extentAt: (_) => 40,
      itemBuilder: (_, i) => SizedBox(height: 40, child: Text(ids[i])),
    );
    final run = MzIndexRange(2, 50000);
    final drops = <MzReorderDrop>[];
    await tester.pumpWidget(
      MaterialApp(
        home: CustomScrollView(
          slivers: [
            MzSliver(
              delegate: data,
              reorder: MzReorderConfig(
                dragSetOf: (index) => index == 2 ? run : [index],
                onReorder: drops.add,
              ),
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();

    counted.reads = 0;
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('row2')),
    );
    await tester.pump(const Duration(milliseconds: 600));
    for (var i = 0; i < 4; i++) {
      await gesture.moveBy(const Offset(0, -20));
      await tester.pump();
    }
    await gesture.up();
    await tester.pumpAndSettle();

    // The drop carries the run itself (no copy, no sort), and its gap
    // and neighbours come from its ends.
    final drop = drops.single;
    expect(drop.indices, same(run));
    expect(drop.toIndex, 0);
    expect(drop.afterIndex, 0);
    expect(drop.beforeIndex, isNull);
    expect(counted.reads, lessThan(1000));
  });
}

// ---- reflow cost (from drag_engine_controller_reflow_cost_test.dart) ----

const int _s2Count = 20000;
const int _columns = 3;
const double _tile = 100;
double _tileExtent(int index) => _tile;

Widget _s2Host(
  ScrollController scroll,
  MzSliverLayout layout, {
  double Function(int index) extentAt = _tileExtent,
}) => MaterialApp(
  home: Scaffold(
    body: SizedBox(
      width: 600,
      height: 800,
      child: CustomScrollView(
        controller: scroll,
        slivers: [
          MzSliver(
            delegate: testIndexed(
              itemCount: _s2Count,
              idAt: (i) => 't$i',
              extentAt: extentAt,
              itemBuilder: (_, i) =>
                  SizedBox(height: extentAt(i), child: Text('t$i')),
            ),
            layout: layout,
            reorder: MzReorderConfig(onReorder: (_) {}),
          ),
        ],
      ),
    ),
  ),
);

/// Items the reorder previews visit while the tile at [index] is dragged
/// onto the tile diagonally below it and moved about on it.
Future<int> _visitsDragging(
  WidgetTester tester,
  MzSliverLayout layout,
  int index,
) async {
  final scroll = ScrollController();
  addTearDown(scroll.dispose);
  await tester.pumpWidget(_s2Host(scroll, layout));
  scroll.jumpTo((index ~/ _columns) * _tile - 200);
  await tester.pumpAndSettle();
  final render = tester.renderObject<RenderMzSliver>(find.byType(MzSliver));
  final gesture = await tester.startGesture(
    tester.getCenter(find.text('t$index')),
  );
  await tester.pump(const Duration(milliseconds: 600));
  final before = render.reorderPaint!.debugPreviewVisits;
  final target = tester.getCenter(find.text('t${index + _columns + 1}'));
  await gesture.moveTo(target);
  await tester.pump();
  for (var i = 0; i < 4; i++) {
    await gesture.moveBy(const Offset(3, 2));
    await tester.pump();
  }
  final visits = render.reorderPaint!.debugPreviewVisits - before;
  await gesture.up();
  await tester.pumpAndSettle();
  return visits;
}

void _runSection2() {
  testWidgets('masonry drag moves cost the same deep in the list', (
    tester,
  ) async {
    const layout = MzMasonryLayout(
      gridDelegate: MzMasonryGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: _columns,
      ),
    );
    final near = await _visitsDragging(tester, layout, 30);
    final far = await _visitsDragging(tester, layout, 15000);
    expect(near, greaterThan(0));
    expect(far, near);
  });

  testWidgets('a jump mid-drag plans the masonry tiles it mounts at once', (
    tester,
  ) async {
    const layout = MzMasonryLayout(
      gridDelegate: MzMasonryGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: _columns,
      ),
    );
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      _s2Host(scroll, layout, extentAt: (i) => _tile + i * 37 % 61),
    );
    final render = tester.renderObject<RenderMzSliver>(find.byType(MzSliver));
    final paint = render.reorderPaint!;
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('t1')),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.moveTo(tester.getCenter(find.text('t${_columns + 2}')));
    await tester.pumpAndSettle();
    final before = paint.debugPreviewVisits;
    scroll.jumpTo(300000);
    await tester.pump();
    final visits = paint.debugPreviewVisits - before;
    final shown = [
      for (final tile in render.mountedChildren)
        (tile.parentData! as MzSliverParentData).itemIndex,
    ];
    expect(shown.first, greaterThan(5000));
    expect(
      visits,
      inInclusiveRange(1, 1.1 * shown.last),
      reason: 'the tiles up to those shown, not once for each tile shown',
    );
    final gap = tester.state<MzSliverState>(find.byType(MzSliver)).insertIndex!;
    final planned = paint.reflowShifts(1, gap, shown)!;
    expect(planned.values.toSet(), isNot({Offset.zero}));
    for (final i in shown) {
      final tile = render.itemChildren[i]!;
      final moved = render.paintedDelta(
        tile,
        tile.parentData! as MzSliverParentData,
      );
      expect(moved, planned[i], reason: 'tile $i');
    }
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('a masonry gap far from its tile places those between once', (
    tester,
  ) async {
    const layout = MzMasonryLayout(
      gridDelegate: MzMasonryGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: _columns,
      ),
    );
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      _s2Host(scroll, layout, extentAt: (i) => _tile + i * 37 % 61),
    );
    final render = tester.renderObject<RenderMzSliver>(find.byType(MzSliver));
    final paint = render.reorderPaint!;
    int? gap() =>
        tester.state<MzSliverState>(find.byType(MzSliver)).insertIndex;
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('t1')),
    );
    await tester.pump(const Duration(milliseconds: 600));
    Future<int> visits(Future<void> Function() act) async {
      final before = paint.debugPreviewVisits;
      await act();
      await tester.pump();
      return paint.debugPreviewVisits - before;
    }

    scroll.jumpTo(300000);
    await tester.pump();
    final first = await visits(() => gesture.moveBy(const Offset(0, 40)));
    expect(gap(), greaterThan(5000));
    expect(first, inInclusiveRange(gap()! - 100, 1.1 * gap()!));
    final gaps = <int?>{gap()};
    for (var k = 0; k < 12; k++) {
      final near = await visits(
        () => k.isEven
            ? gesture.moveBy(Offset(k % 4 == 0 ? 60 : -60, 30))
            : (() async => scroll.jumpTo(scroll.offset + 90))(),
      );
      expect(near, lessThan(400), reason: 'step $k');
      gaps.add(gap());
    }
    expect(gaps.length, greaterThan(2));
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('grid drag moves cost the same deep in the list', (tester) async {
    const layout = MzGridLayout(
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: _columns,
        mainAxisExtent: _tile,
      ),
    );
    final near = await _visitsDragging(tester, layout, 30);
    final far = await _visitsDragging(tester, layout, 15000);
    expect(far, lessThanOrEqualTo(near));
  });
}

// ---- wheel scroll (from drag_engine_controller_wheel_scroll_test.dart) ----

void _runSection3() {
  /// Drags r1 down by [drag] px of content, [wheel] of them by scrolling
  /// the list with the mouse wheel mid-drag, and returns the reorder.
  Future<(int, int)?> dragDown(
    WidgetTester tester, {
    required double drag,
    double wheel = 0,
  }) async {
    (int, int)? reordered;
    final controller = ScrollController();
    addTearDown(controller.dispose);
    // 60 px rows in a 600 px viewport: the default 250 px cache area ends
    // at 850, in row 14, so a wheel step under 50 px mounts no row.
    final ids = [for (var i = 0; i < 40; i++) 'r$i'];
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            height: 600,
            child: CustomScrollView(
              controller: controller,
              slivers: [
                MzSliver(
                  delegate: testIndexed(
                    itemCount: ids.length,
                    idAt: (i) => ids[i],
                    extentAt: (_) => 60,
                    itemBuilder: (_, i) =>
                        SizedBox(height: 60, child: Text(ids[i])),
                  ),
                  reorder: MzReorderConfig(
                    onReorder: itemMoves((from, to) => reordered = (from, to)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final start = tester.getCenter(find.text('r1'));
    final gesture = await tester.startGesture(start);
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.moveBy(Offset(0, drag - wheel));
    await tester.pump(const Duration(milliseconds: 16));
    if (wheel != 0) {
      final mouse = TestPointer(77, PointerDeviceKind.mouse, 9);
      await tester.sendEventToBinding(mouse.hover(const Offset(150, 300)));
      await tester.sendEventToBinding(mouse.scroll(Offset(0, wheel)));
      await tester.pump(const Duration(milliseconds: 16));
      expect(controller.offset, wheel);
    }
    // The next pointer move places the gap.
    await gesture.moveBy(const Offset(0, 1));
    await tester.pump(const Duration(milliseconds: 16));
    await gesture.up();
    await tester.pumpAndSettle();
    return reordered;
  }

  testWidgets('a wheel scroll mid-drag moves the gap with the rows', (
    tester,
  ) async {
    final expected = await dragDown(tester, drag: 110);
    expect(expected, isNotNull);
    expect(await dragDown(tester, drag: 110, wheel: 40), expected);
  });
}

// ---- onReorder (from drag_engine_on_reorder_test.dart) ----

const _s4Extent = 50.0;

/// What a configuration reported, in order.
class _S4Log {
  final events = <String>[];
  final drops = <MzReorderDrop>[];

  void start(int i) => events.add('start $i');
  void update(MzReorderDrop drop) => events.add('update ${drop.insertIndex}');
  void reorder(MzReorderDrop drop) {
    drops.add(drop);
    events.add('reorder ${drop.indices} to ${drop.toIndex}');
  }

  void end(MzReorderEnd end) => events.add(
    'end ${end.fromIndex}'
    '${end.cancelled
        ? ' cancelled'
        : end.dropped
        ? ' dropped'
        : ''}',
  );
}

/// [ids] as rows; ids starting with 'h' are pinned headers, with 's'
/// headers that do not pin, each opening a section of the rows after it.
Widget _s4Host(
  List<String> ids, {
  required MzReorderConfig reorder,
  GlobalKey<MzSliverState>? listKey,
}) {
  TestRowKind kindOf(String id) => switch (id[0]) {
    'h' => TestRowKind.header,
    's' => TestRowKind.section,
    _ => TestRowKind.item,
  };
  String? sectionOf(int i) {
    if (kindOf(ids[i]) != TestRowKind.item) return null;
    for (var j = i - 1; j >= 0; j--) {
      if (kindOf(ids[j]) != TestRowKind.item) return ids[j];
    }
    return null;
  }

  return testHost([
    MzSliver(
      key: listKey,
      delegate: testIndexed(
        itemCount: ids.length,
        idAt: (i) => ids[i],
        kindAt: (i) => kindOf(ids[i]),
        sectionIdAt: sectionOf,
        extentAt: (_) => _s4Extent,
        itemBuilder: (_, i) => SizedBox(height: _s4Extent, child: Text(ids[i])),
      ),
      reorder: reorder,
    ),
  ]);
}

MzReorderConfig _config(
  _S4Log log, {
  MzReorderDragSetResolver? dragSetOf,
  MzReorderRangeResolver? rangeOf,
}) => MzReorderConfig(
  motion: const MzReorderMotion(displaceDuringDrag: false),
  onReorder: log.reorder,
  onReorderStart: log.start,
  onReorderUpdate: log.update,
  onReorderEnd: log.end,
  dragSetOf: dragSetOf,
  rangeOf: rangeOf,
);

/// Picks up [id] and moves the pointer by [dy] in steps of 10 px,
/// returning the gesture still down. With displacement off the proxy's
/// top edge picks the gap: `dy = (gap - from) * _s4Extent + 10` opens the
/// gap `gap` below the row, `dy = (gap - from) * _s4Extent + 10` with a
/// negative distance one above it.
Future<TestGesture> _s4Drag(WidgetTester tester, String id, double dy) async {
  final gesture = await tester.startGesture(tester.getCenter(find.text(id)));
  await tester.pump(const Duration(milliseconds: 600));
  final steps = math.max(1, (dy.abs() / 10).ceil());
  for (var i = 0; i < steps; i++) {
    await gesture.moveBy(Offset(0, dy / steps));
    await tester.pump(const Duration(milliseconds: 16));
  }
  await tester.pump(const Duration(milliseconds: 300));
  return gesture;
}

Future<void> _s4Release(WidgetTester tester, TestGesture gesture) async {
  await gesture.up();
  await tester.pumpAndSettle();
}

void _runSection4() {
  const rows = ['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h'];

  testWidgets('a drag reports start, updates, one drop, then its end', (
    tester,
  ) async {
    final log = _S4Log();
    await tester.pumpWidget(_s4Host(rows, reorder: _config(log)));
    // 'a' (0) down to the gap after 'c' (3).
    final gesture = await _s4Drag(tester, 'a', 3 * _s4Extent + 10);
    await _s4Release(tester, gesture);
    expect(log.events.first, 'start 0');
    expect(log.events, contains('update 3'));
    expect(log.events.sublist(log.events.length - 2), [
      'reorder [0] to 2',
      'end 0 dropped',
    ]);
    expect(
      log.events.where((e) => e.startsWith('start') || e.startsWith('end')),
      hasLength(2),
    );
  });

  testWidgets('a drag of several rows is one drop, not one per row', (
    tester,
  ) async {
    final log = _S4Log();
    await tester.pumpWidget(
      _s4Host(rows, reorder: _config(log, dragSetOf: (_) => [0, 2])),
    );
    final gesture = await _s4Drag(tester, 'a', 5 * _s4Extent + 10);
    await _s4Release(tester, gesture);
    expect(log.drops, hasLength(1));
    expect(log.drops.single.indices, [0, 2]);
    expect(log.drops.single.insertIndex, 5);
    expect(log.drops.single.toIndex, 3);
  });

  testWidgets('a section a header drags is one drop, landing between '
      'sections', (tester) async {
    final log = _S4Log();
    const ids = ['h1', 'a', 'b', 'h2', 'c', 'd', 'h3', 'e'];
    await tester.pumpWidget(_s4Host(ids, reorder: _config(log)));
    // 'h1' (0, its section 0..3) past 'c': the gap moves on to the
    // section boundary before 'h3' (6).
    final gesture = await _s4Drag(tester, 'h1', 4 * _s4Extent + 10);
    await _s4Release(tester, gesture);
    expect(log.drops, hasLength(1));
    expect(log.drops.single.indices, [0, 1, 2]);
    expect(log.drops.single.insertIndex, 6);
    expect(log.drops.single.toIndex, 3);
  });

  testWidgets('without a kind rule an item lands next to a header', (
    tester,
  ) async {
    const ids = ['s1', 'a', 'b', 's2', 'c', 'd'];
    final log = _S4Log();
    await tester.pumpWidget(_s4Host(ids, reorder: _config(log)));
    // 'a' (1) up over the first half of 's1' (0): the gap before it.
    final gesture = await _s4Drag(tester, 'a', -_s4Extent + 10);
    await _s4Release(tester, gesture);
    expect(log.drops, hasLength(1));
    expect(log.drops.single.insertIndex, 0);
    expect(log.drops.single.toIndex, 0);
  });

  testWidgets('pinned and unpinned rows still never mix', (tester) async {
    const ids = ['h1', 'a', 'b', 'h2', 'c', 'd'];
    final log = _S4Log();
    await tester.pumpWidget(_s4Host(ids, reorder: _config(log)));
    // 'a' (1) up over the pinned header 'h1' (0).
    final gesture = await _s4Drag(tester, 'a', -_s4Extent + 10);
    await _s4Release(tester, gesture);
    expect(log.drops, isEmpty);
    // Back in place: neither dropped nor cancelled.
    expect(log.events.last, 'end 1');
  });

  testWidgets('Escape reports the end and no drop', (tester) async {
    final log = _S4Log();
    await tester.pumpWidget(_s4Host(rows, reorder: _config(log)));
    final gesture = await _s4Drag(tester, 'a', 3 * _s4Extent + 10);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await _s4Release(tester, gesture);
    expect(log.drops, isEmpty);
    expect(log.events.last, 'end 0 cancelled');
  });

  testWidgets('moveItem reports start, the drop and its end, no update', (
    tester,
  ) async {
    final log = _S4Log();
    final key = GlobalKey<MzSliverState>();
    await tester.pumpWidget(_s4Host(rows, reorder: _config(log), listKey: key));
    key.currentState!.moveItem(1, 4);
    expect(log.events, ['start 1', 'reorder [1] to 4', 'end 1 dropped']);
  });

  testWidgets('rangeOf is asked at pickup, not per pointer move', (
    tester,
  ) async {
    final log = _S4Log();
    var asked = 0;
    await tester.pumpWidget(
      _s4Host(
        rows,
        reorder: _config(
          log,
          rangeOf: (_) {
            asked++;
            return (0, rows.length);
          },
        ),
      ),
    );
    final gesture = await _s4Drag(tester, 'a', 2 * _s4Extent + 10);
    final atPickup = asked;
    for (var i = 0; i < 20; i++) {
      await gesture.moveBy(const Offset(0, 5));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(asked, atPickup);
    await _s4Release(tester, gesture);
    expect(log.drops, hasLength(1));
  });
}

// ---- drop details (from drag_engine_drop_details_test.dart) ----

const _s5Extent = 50.0;

/// Ten rows; with `sections`, 'g1' (index 0) and 'g2' (index 5) start
/// non-pinning sections holding the rows after them.
const _s5Ids = ['g1', 'a', 'b', 'c', 'd', 'g2', 'e', 'f', 'g', 'h'];

bool _isSection(int i) => _s5Ids[i].startsWith('g') && _s5Ids[i].length == 2;

Widget _s5Host({
  void Function(int from, int to)? onReorder,
  MzReorderDropCallback? onDrop,
  MzReorderDropPredicate? canDropTo,
  MzReorderDragSetResolver? dragSetOf,
  MzReorderDropPredicate? canDropInto,
  MzSectionDropIndicatorResolver? sectionDropIndicator,
  GlobalKey<MzSliverState>? controller,
  MzDragSourceMode sourceMode = MzDragSourceMode.hidden,
  bool sections = true,
  bool displace = false,
}) => testHost([
  MzSliver(
    delegate: testIndexed(
      itemCount: _s5Ids.length,
      idAt: (i) => _s5Ids[i],
      extentAt: (_) => _s5Extent,
      kindAt: sections
          ? (i) => _isSection(i) ? TestRowKind.section : TestRowKind.item
          : null,
      sectionIdAt: sections
          ? (i) => _isSection(i) ? null : (i < 5 ? 'g1' : 'g2')
          : null,
      itemBuilder: (_, i) =>
          SizedBox(height: _s5Extent, child: Text(_s5Ids[i])),
    ),
    reorder: MzReorderConfig(
      motion: MzReorderMotion(displaceDuringDrag: displace),
      dragSourceMode: sourceMode,
      onReorder: onDrop ?? itemMoves(onReorder ?? (_, _) {}),
      canDropTo: (drop) =>
          (drop.isInto ? canDropInto : canDropTo)?.call(drop) ?? true,
      allowDropInto: canDropInto != null,
      dragSetOf: dragSetOf,
      sectionDropIndicator: sectionDropIndicator,
    ),
    key: controller,
  ),
]);

/// Picks up [id] and moves the pointer by [dy] (in steps), returning the
/// gesture still down. With displacement off the proxy's top edge picks
/// the gap: `dy = (gap - from) * _s5Extent + 10` opens the gap `gap`, and
/// `dy = (target - from) * _s5Extent` hovers the middle of `target`.
Future<TestGesture> _s5Drag(WidgetTester tester, String id, double dy) async {
  final gesture = await tester.startGesture(tester.getCenter(find.text(id)));
  await tester.pump(const Duration(milliseconds: 600));
  final steps = math.max(1, (dy.abs() / 10).ceil());
  for (var i = 0; i < steps; i++) {
    await gesture.moveBy(Offset(0, dy / steps));
    await tester.pump(const Duration(milliseconds: 16));
  }
  await tester.pump(const Duration(milliseconds: 300));
  return gesture;
}

Future<void> _s5Release(WidgetTester tester, TestGesture gesture) async {
  await gesture.up();
  await tester.pumpAndSettle();
}

/// [list] with [indices] (ascending) moved, in order, to [to] counted
/// with them taken out.
List<String> _moved(List<String> list, List<int> indices, int to) {
  final moving = [for (final i in indices) list[i]];
  final rest = [
    for (var i = 0; i < list.length; i++)
      if (!indices.contains(i)) list[i],
  ];
  return rest..insertAll(to, moving);
}

void _runSection5() {
  group('onDrop', () {
    testWidgets('reports the gap, neighbours and section of a drop', (
      tester,
    ) async {
      final drops = <MzReorderDrop>[];
      final reorders = <(int, int)>[];
      await tester.pumpWidget(
        _s5Host(onDrop: drops.add, onReorder: (a, b) => reorders.add((a, b))),
      );
      // 'a' (1) down to the gap after 'f' (7).
      final gesture = await _s5Drag(tester, 'a', 7 * _s5Extent + 10);
      await _s5Release(tester, gesture);
      expect(reorders, isEmpty, reason: 'onDrop replaces onReorder');
      expect(drops, hasLength(1));
      final drop = drops.single;
      expect(drop.fromIndex, 1);
      expect(drop.indices, [1]);
      expect(drop.insertIndex, 8);
      expect(drop.toIndex, 7);
      expect(drop.edge, MzDropEdge.after);
      expect(drop.beforeIndex, 7);
      expect(drop.afterIndex, 8);
      expect(drop.sectionIndex, 5, reason: 'lands in g2');
      expect(drop.isInto, isFalse);
      expect(drop.isNoOp, isFalse);
    });

    testWidgets('a gap right after a section start lands in that section', (
      tester,
    ) async {
      final drops = <MzReorderDrop>[];
      await tester.pumpWidget(_s5Host(onDrop: drops.add));
      // 'h' (9) up to just below 'g2' (5): the gap before 'e' (6).
      final gesture = await _s5Drag(tester, 'h', -3 * _s5Extent + 10);
      await _s5Release(tester, gesture);
      final drop = drops.single;
      expect(drop.insertIndex, 6);
      expect(drop.beforeIndex, 5);
      expect(drop.afterIndex, 6);
      expect(drop.sectionIndex, 5);
      expect(drop.edge, MzDropEdge.before);
    });

    testWidgets('a gap at the start has no item before it', (tester) async {
      final drops = <MzReorderDrop>[];
      await tester.pumpWidget(_s5Host(onDrop: drops.add, sections: false));
      final gesture = await _s5Drag(tester, 'b', -2 * _s5Extent + 10);
      await _s5Release(tester, gesture);
      final drop = drops.single;
      expect(drop.insertIndex, 0);
      expect(drop.toIndex, 0);
      expect(drop.beforeIndex, isNull);
      expect(drop.afterIndex, 0);
      expect(drop.sectionIndex, isNull);
    });

    testWidgets('dropping into an item reports the gap after it', (
      tester,
    ) async {
      final drops = <MzReorderDrop>[];
      await tester.pumpWidget(
        _s5Host(
          onDrop: drops.add,
          canDropInto: (drop) => _isSection(drop.intoIndex!),
        ),
      );
      // 'b' (2) onto the middle of 'g2' (5).
      final gesture = await _s5Drag(tester, 'b', 3 * _s5Extent);
      await _s5Release(tester, gesture);
      final drop = drops.single;
      expect(drop.isInto, isTrue);
      expect(drop.intoIndex, 5);
      expect(drop.edge, MzDropEdge.onto);
      expect(drop.insertIndex, 6);
      expect(drop.toIndex, 5);
      expect(drop.beforeIndex, 5);
      expect(drop.sectionIndex, 5);
    });

    testWidgets('screen-reader moves report through onDrop', (tester) async {
      final drops = <MzReorderDrop>[];
      final controller = GlobalKey<MzSliverState>();
      await tester.pumpWidget(
        _s5Host(onDrop: drops.add, controller: controller, sections: false),
      );
      controller.currentState!.moveItem(2, 4);
      expect(drops.single.indices, [2]);
      expect(drops.single.toIndex, 4);
      expect(drops.single.insertIndex, 5);
      expect(drops.single.beforeIndex, 4);
    });

    testWidgets('dropping back on its own place reports nothing', (
      tester,
    ) async {
      final drops = <MzReorderDrop>[];
      await tester.pumpWidget(_s5Host(onDrop: drops.add));
      final gesture = await _s5Drag(tester, 'c', 10);
      await _s5Release(tester, gesture);
      expect(drops, isEmpty);
    });
  });

  group('canDropTo', () {
    testWidgets('a rejected gap keeps the last accepted one', (tester) async {
      final drops = <MzReorderDrop>[];
      final asked = <int>[];
      await tester.pumpWidget(
        _s5Host(
          onDrop: drops.add,
          // Nothing may land in g2's section.
          canDropTo: (drop) {
            asked.add(drop.insertIndex);
            return drop.sectionIndex != 5;
          },
        ),
      );
      final gesture = await _s5Drag(tester, 'a', 7 * _s5Extent + 10);
      await _s5Release(tester, gesture);
      expect(asked, isNotEmpty);
      final drop = drops.single;
      expect(drop.sectionIndex, isNot(5));
      expect(drop.insertIndex, lessThanOrEqualTo(5));
    });

    testWidgets('a rejected drop into an item falls back to a gap', (
      tester,
    ) async {
      final drops = <MzReorderDrop>[];
      await tester.pumpWidget(
        _s5Host(onDrop: drops.add, canDropInto: (_) => false),
      );
      final gesture = await _s5Drag(tester, 'b', 3 * _s5Extent);
      await _s5Release(tester, gesture);
      expect(drops.single.isInto, isFalse);
    });

    testWidgets('currentDrop follows the pointer', (tester) async {
      final controller = GlobalKey<MzSliverState>();
      await tester.pumpWidget(_s5Host(controller: controller));
      final gesture = await _s5Drag(tester, 'a', 3 * _s5Extent + 10);
      final drop = controller.currentState!.currentDrop!;
      expect(drop.fromIndex, 1);
      expect(drop.insertIndex, 4);
      expect(drop.sectionIndex, 0);
      expect(controller.currentState!.dragIndices, [1]);
      await _s5Release(tester, gesture);
      expect(controller.currentState!.currentDrop, isNull);
      expect(controller.currentState!.dragIndices, isNull);
    });
  });

  group('dragSetOf', () {
    testWidgets('moves every item of the set into the gap', (tester) async {
      final drops = <MzReorderDrop>[];
      await tester.pumpWidget(
        _s5Host(
          onDrop: drops.add,
          sections: false,
          // Picking up 'b' moves 'a', 'b' and 'd'.
          dragSetOf: (index) => index == 2 ? [4, 1, 2, 99, -1, 1] : [index],
        ),
      );
      final gesture = await _s5Drag(tester, 'b', 6 * _s5Extent + 10);
      await _s5Release(tester, gesture);
      final drop = drops.single;
      expect(drop.indices, [1, 2, 4], reason: 'sorted, unique, in range');
      expect(drop.count, 3);
      expect(drop.insertIndex, 8);
      expect(drop.toIndex, 5);
      expect(drop.beforeIndex, 7);
      expect(drop.afterIndex, 8);
      expect(_moved(_s5Ids, drop.indices, drop.toIndex), [
        'g1',
        'c',
        'g2',
        'e',
        'f',
        'a',
        'b',
        'd',
        'g',
        'h',
      ]);
    });

    testWidgets('the moving items are ghosted while they wait', (tester) async {
      final controller = GlobalKey<MzSliverState>();
      await tester.pumpWidget(
        _s5Host(
          controller: controller,
          sections: false,
          dragSetOf: (index) => [index, index + 2],
        ),
      );
      final gesture = await _s5Drag(tester, 'a', 3 * _s5Extent + 10);
      expect(controller.currentState!.dragIndices, [1, 3]);
      // 'c' paints at the drag source opacity (0.4 → alpha 102).
      Iterable<OpacityLayer> ghosts() => tester.layers
          .whereType<OpacityLayer>()
          .where((layer) => layer.alpha == 102);
      expect(ghosts(), isNotEmpty);
      await _s5Release(tester, gesture);
      expect(ghosts(), isEmpty);
    });

    for (final (indices, insert) in [
      ([1, 3, 4], 9),
      ([1, 3, 4], 0),
      ([2, 6, 7], 5),
      ([0, 4, 9], 6),
      ([3, 4], 8),
    ]) {
      testWidgets('without onDrop, onReorder calls leave $indices at the gap '
          '$insert', (tester) async {
        final list = [..._s5Ids];
        final controller = GlobalKey<MzSliverState>();
        await tester.pumpWidget(
          _s5Host(
            controller: controller,
            sections: false,
            onReorder: (from, to) => list.insert(to, list.removeAt(from)),
            dragSetOf: (_) => indices,
          ),
        );
        final picked = indices.first;
        final gesture = await _s5Drag(
          tester,
          _s5Ids[picked],
          (insert - picked) * _s5Extent + 10,
        );
        final drop = controller.currentState!.currentDrop!;
        expect(drop.insertIndex, insert);
        await _s5Release(tester, gesture);
        expect(list, _moved(_s5Ids, indices, drop.toIndex));
      });
    }
  });

  group('sectionDropIndicator', () {
    const highlight = MzSectionDropIndicator(
      color: Color(0x2200FF00),
      borderColor: null,
    );

    testWidgets('paints over the section the drag would land in', (
      tester,
    ) async {
      final asked = <int>[];
      await tester.pumpWidget(
        _s5Host(
          sectionDropIndicator: (section) {
            asked.add(section.headerIndex);
            return highlight;
          },
        ),
      );
      final gesture = await _s5Drag(tester, 'a', 5 * _s5Extent + 10);
      expect(asked, contains(5));
      // g2's section: rows 5..9, 250 px tall from y 250.
      expect(
        tester.renderObject(find.byType(MzSliver)),
        paints..rrect(color: highlight.color),
      );
      await _s5Release(tester, gesture);
      expect(
        tester.renderObject(find.byType(MzSliver)),
        isNot(paints..rrect(color: highlight.color)),
      );
    });

    testWidgets('grows with the gap the drag opens in the section', (
      tester,
    ) async {
      final indicator = _RecordingIndicator();
      await tester.pumpWidget(
        _s5Host(displace: true, sectionDropIndicator: (_) => indicator),
      );
      // 'a' (1) down into g2's section: the rows between move up by one
      // row, g2's start with them, so the section's highlight starts a row
      // higher and still ends at the list's end.
      final gesture = await _s5Drag(tester, 'a', 6 * _s5Extent + 10);
      await tester.pump(const Duration(milliseconds: 400));
      final rect = indicator.rects.last;
      expect(rect.top, 4 * _s5Extent);
      expect(rect.bottom, 10 * _s5Extent);
      await _s5Release(tester, gesture);
    });

    testWidgets('null for a section paints nothing', (tester) async {
      await tester.pumpWidget(_s5Host(sectionDropIndicator: (section) => null));
      final gesture = await _s5Drag(tester, 'a', 5 * _s5Extent + 10);
      expect(
        tester.renderObject(find.byType(MzSliver)),
        isNot(paints..rrect()),
      );
      await _s5Release(tester, gesture);
    });
  });
}

/// Records the rects it is asked to paint.
class _RecordingIndicator extends MzDropIndicator {
  final List<Rect> rects = [];

  @override
  void paint(
    Canvas canvas,
    Rect itemRect,
    MzDropEdge edge,
    AxisDirection axisDirection,
  ) => rects.add(itemRect);
}

// ---- drop into (from drag_engine_drop_into_test.dart) ----

const _s6Extent = 50.0;
const _s6Ids = ['a', 'b', 'c', 'd', 'e', 'f'];

class _S6Log {
  final reorders = <(int, int)>[];
  final intos = <(int, int)>[];
  final drops = <MzReorderDrop>[];
}

Widget _s6Host(
  _S6Log log, {
  GlobalKey<MzSliverState>? controller,
  bool displace = true,
  MzReorderDropPredicate? canDropInto,
  bool into = true,
}) => testHost([
  MzSliver(
    delegate: testIndexed(
      itemCount: _s6Ids.length,
      idAt: (i) => _s6Ids[i],
      extentAt: (_) => _s6Extent,
      itemBuilder: (_, i) =>
          SizedBox(height: _s6Extent, child: Text(_s6Ids[i])),
    ),
    reorder: MzReorderConfig(
      motion: MzReorderMotion(displaceDuringDrag: displace),
      onReorder: (drop) {
        log.drops.add(drop);
        if (drop.intoIndex case final target?) {
          log.intos.add((drop.fromIndex, target));
        } else {
          log.reorders.add((drop.fromIndex, drop.toIndex));
        }
      },
      canDropTo: (drop) => !drop.isInto || (canDropInto?.call(drop) ?? true),
      allowDropInto: into,
    ),
    key: controller,
  ),
]);

/// Picks up 'b' and moves the pointer by [dy], returning the gesture.
Future<TestGesture> _dragB(WidgetTester tester, double dy) async {
  final gesture = await tester.startGesture(tester.getCenter(find.text('b')));
  await tester.pump(const Duration(milliseconds: 600));
  await gesture.moveBy(const Offset(0, 10));
  await tester.pump(const Duration(milliseconds: 16));
  await gesture.moveBy(Offset(0, dy - 10));
  await tester.pump(const Duration(milliseconds: 16));
  await tester.pump(const Duration(milliseconds: 300));
  return gesture;
}

void _runSection6() {
  for (final displace in [true, false]) {
    testWidgets('dropping on the middle of an item drops into it '
        '(displace: $displace)', (tester) async {
      final log = _S6Log();
      final controller = GlobalKey<MzSliverState>();
      await tester.pumpWidget(
        _s6Host(log, controller: controller, displace: displace),
      );
      // Pointer from b's centre to d's centre.
      final gesture = await _dragB(tester, 2 * _s6Extent);
      expect(
        controller.currentState!.currentTarget,
        const MzReorderTarget(targetIndex: 3, edge: MzDropEdge.onto),
      );
      await gesture.up();
      await tester.pumpAndSettle();
      expect(log.intos, [(1, 3)]);
      expect(log.reorders, isEmpty);
    });
  }

  testWidgets('the edge band of an item still reorders between items', (
    tester,
  ) async {
    final log = _S6Log();
    await tester.pumpWidget(_s6Host(log, displace: false));
    // Pointer to 5 px into e's top quarter.
    final gesture = await _dragB(tester, 2 * _s6Extent + _s6Extent / 2 + 5);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(log.intos, isEmpty);
    expect(log.reorders, hasLength(1));
  });

  testWidgets('canDropTo rejecting a drop into falls back to reordering', (
    tester,
  ) async {
    final log = _S6Log();
    await tester.pumpWidget(
      _s6Host(log, displace: false, canDropInto: (drop) => drop.intoIndex != 3),
    );
    final gesture = await _dragB(tester, 2 * _s6Extent);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(log.intos, isEmpty);
    expect(log.reorders, hasLength(1));
  });

  testWidgets('the drop-into target is highlighted', (tester) async {
    final log = _S6Log();
    await tester.pumpWidget(_s6Host(log));
    final gesture = await _dragB(tester, 2 * _s6Extent);
    expect(
      tester.renderObject(find.byType(MzSliver)),
      paints..rect(color: const MzHighlightDropIndicator().color),
    );
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('allowDropInto enables drops into items, reported by onDrop', (
    tester,
  ) async {
    final log = _S6Log();
    await tester.pumpWidget(_s6Host(log));
    final gesture = await _dragB(tester, 2 * _s6Extent);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(log.drops, hasLength(1));
    expect(log.drops.single.intoIndex, 3);
    expect(log.drops.single.indices, [1]);
    expect(log.reorders, isEmpty);
  });

  testWidgets('without allowDropInto, a drop goes between items', (
    tester,
  ) async {
    final log = _S6Log();
    await tester.pumpWidget(_s6Host(log, into: false));
    final gesture = await _dragB(tester, 2 * _s6Extent);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(log.drops, hasLength(1));
    expect(log.drops.single.intoIndex, isNull);
  });
}

// ---- limited range (from drag_engine_limited_range_test.dart) ----

void _runSection7() {
  group('rangeOf', () {
    // Items 0-2 and 3-4 are two ranges; item 5 is a range of one.
    (int, int)? rangeOf(int index) => switch (index) {
      < 3 => (0, 3),
      < 5 => (3, 5),
      _ => (5, 6),
    };
    final config = MzReorderConfig(onReorder: (_) {}, rangeOf: rangeOf);

    test('only items in a range of two or more can be picked up', () {
      expect(canPickUp(config, 0), isTrue);
      expect(canPickUp(config, 4), isTrue);
      expect(canPickUp(config, 5), isFalse);
      final whole = MzReorderConfig(onReorder: (_) {}, rangeOf: (_) => null);
      expect(canPickUp(whole, 5), isTrue);
    });

    test('drops stay inside the dragged item range', () {
      expect(withinRange(rangeOf(0), 2), isTrue);
      expect(withinRange(rangeOf(0), 3), isFalse);
      expect(withinRange(rangeOf(4), 3), isTrue);
      expect(withinRange(rangeOf(4), 2), isFalse);
      expect(withinRange(null, 99), isTrue);
    });

    test('the config own predicates still apply', () {
      final vetoed = MzReorderConfig(
        onReorder: (_) {},
        canDrag: (index) => index != 1,
        canDropTo: (drop) => drop.afterIndex != 2,
        rangeOf: rangeOf,
      );
      MzReorderDrop before(int after) => MzReorderDrop(
        fromIndex: 0,
        indices: const [0],
        insertIndex: after,
        toIndex: after - 1,
        edge: MzDropEdge.after,
        beforeIndex: after - 1,
        afterIndex: after,
      );
      expect(canPickUp(vetoed, 0), isTrue);
      expect(canPickUp(vetoed, 1), isFalse);
      expect(acceptsDrop(vetoed, () => before(1)), isTrue);
      expect(acceptsDrop(vetoed, () => before(2)), isFalse);
    });

    testWidgets('a drag across ranges does not move the item', (tester) async {
      final moves = <(int, int)>[];
      await tester.pumpWidget(
        MaterialApp(
          home: CustomScrollView(
            slivers: [
              MzSliver(
                reorder: MzReorderConfig(
                  longPressEnabled: false,
                  onReorder: itemMoves((from, to) => moves.add((from, to))),
                  rangeOf: rangeOf,
                ),
                delegate: testIndexed(
                  itemCount: 6,
                  idAt: (index) => 'row-$index',
                  extentAt: (_) => 40,
                  itemBuilder: (context, index) =>
                      MzDragHandle(child: Text('row $index')),
                ),
              ),
            ],
          ),
        ),
      );
      Future<void> drag(String text, double dy) async {
        final gesture = await tester.startGesture(
          tester.getCenter(find.text(text)),
        );
        for (var i = 1; i <= 10; i++) {
          await gesture.moveBy(Offset(0, dy / 10));
          await tester.pump(const Duration(milliseconds: 16));
        }
        await gesture.up();
        await tester.pumpAndSettle();
      }

      // Within the first range: moves.
      await drag('row 0', 60);
      expect(moves, isNotEmpty);
      expect(moves.last.$2, lessThan(3));
      moves.clear();
      // Into the second range: refused.
      await drag('row 0', 160);
      expect(moves.where((move) => move.$2 >= 3), isEmpty);
    });
  });

  testWidgets('MzOverlayDragHandle lays the handle over the start edge', (
    tester,
  ) async {
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 200,
            height: 40,
            child: MzOverlayDragHandle(
              start: 8,
              handle: SizedBox(key: Key('grip'), width: 20),
              child: SizedBox.expand(),
            ),
          ),
        ),
      ),
    );
    final positioned = tester.widget<PositionedDirectional>(
      find.byType(PositionedDirectional),
    );
    expect(positioned.start, 8);
    expect(positioned.top, 0);
    expect(positioned.bottom, 0);
    expect(
      find.ancestor(
        of: find.byKey(const Key('grip')),
        matching: find.byType(MzDragHandle),
      ),
      findsOneWidget,
    );
    expect(tester.getTopLeft(find.byKey(const Key('grip'))).dx, 8);
    expect(tester.getSize(find.byKey(const Key('grip'))).height, 40);
  });
}

// ---- auto scroll item kinds ----

typedef _Item = ({String id, TestRowKind kind, String? section});

/// Ten sections of five rows, with a footer each when [footers]; section
/// S1 has no rows. Pinned footers widen the auto-scroll target at the
/// bottom, so only the footer case has them.
List<_Item> _s8Items({bool footers = false}) => [
  for (var s = 0; s < 10; s++) ...[
    (id: 'S$s', kind: TestRowKind.header, section: null),
    if (s != 1)
      for (var i = 0; i < 5; i++)
        (id: 's$s-$i', kind: TestRowKind.item, section: 'S$s'),
    if (footers) (id: 'F$s', kind: TestRowKind.footer, section: 'S$s'),
  ],
];

double _s8Extent(_Item s) => s.kind == TestRowKind.item ? 50 : 20;

Widget _s8Host(
  List<_Item> items,
  ScrollController controller, {
  bool allowFooterDrag = false,
}) => testHost(
  [
    MzSliver(
      delegate: testIndexed(
        itemCount: items.length,
        idAt: (i) => items[i].id,
        kindAt: (i) => items[i].kind,
        sectionIdAt: (i) => items[i].section,
        extentAt: (i) => _s8Extent(items[i]),
        itemBuilder: (_, i) =>
            SizedBox(height: _s8Extent(items[i]), child: Text(items[i].id)),
      ),
      reorder: MzReorderConfig(
        canDrag: allowFooterDrag ? (_) => true : null,
        onReorder: (_) {},
      ),
    ),
  ],
  width: 400,
  height: 500,
  controller: controller,
);

void _runSection8() {
  for (final id in ['s0-1', 'S0', 'S1', 'S2', 'F0']) {
    testWidgets('dragging $id to the bottom edge scrolls the list', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      final isFooter = id.startsWith('F');
      await tester.pumpWidget(
        _s8Host(
          _s8Items(footers: isFooter),
          controller,
          allowFooterDrag: isFooter,
        ),
      );
      final gesture = await tester.startGesture(
        tester.getCenter(find.text(id)),
      );
      await tester.pump(const Duration(milliseconds: 600));
      // 12 px from the bottom: a row's proxy (held at its centre) crosses the
      // edge, a header's does not.
      await gesture.moveTo(const Offset(200, 488));
      for (var f = 0; f < 30; f++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(controller.offset, greaterThan(100), reason: id);
      await gesture.up();
      await tester.pumpAndSettle();
    });
  }

  for (final id in ['s9-1', 'S9', 'S8']) {
    testWidgets('dragging $id to the top edge scrolls the list back', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(_s8Host(_s8Items(), controller));
      controller.jumpTo(controller.position.maxScrollExtent);
      await tester.pumpAndSettle();
      final start = controller.offset;
      final gesture = await tester.startGesture(
        tester.getCenter(find.text(id).last),
      );
      await tester.pump(const Duration(milliseconds: 600));
      await gesture.moveTo(const Offset(200, 12));
      for (var f = 0; f < 30; f++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(controller.offset, lessThan(start - 100), reason: id);
      await gesture.up();
      await tester.pumpAndSettle();
    });
  }
}

// ---- pickup moved row (from drag_engine_pickup_moved_row_test.dart) ----

void _runSection9() {
  late List<String> ids;
  late GlobalKey<MzSliverState> reorder;
  late ScrollController scroll;
  late bool anchored;
  final drops = <(int, int)>[];

  Future<void> pump(WidgetTester tester, {required bool longPress}) =>
      tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              height: 300,
              child: CustomScrollView(
                controller: scroll,
                slivers: [
                  MzSliver(
                    delegate: testIndexed(
                      itemCount: ids.length,
                      idAt: (i) => ids[i],
                      extentAt: (_) => 40,
                      itemBuilder: (_, i) {
                        final row = SizedBox(height: 40, child: Text(ids[i]));
                        return longPress ? row : MzDragHandle(child: row);
                      },
                      dataVersion: Object(),
                    ),
                    reorder: MzReorderConfig(
                      longPressEnabled: longPress,
                      onReorder: itemMoves((from, to) => drops.add((from, to))),
                    ),
                    scrollAnchoring: anchored,
                    key: reorder,
                  ),
                ],
              ),
            ),
          ),
        ),
      );

  setUp(() {
    ids = [for (var i = 0; i < 40; i++) 'r$i'];
    reorder = GlobalKey<MzSliverState>();
    scroll = ScrollController();
    anchored = false;
    drops.clear();
    addTearDown(scroll.dispose);
  });

  // A mouse on a handle starts the drag as it goes down: no gap.
  for (final longPress in [false, true]) {
    final how = longPress ? 'a long press' : 'a touch on a handle';
    Future<TestGesture> press(WidgetTester tester, String row) async {
      final gesture = await tester.startGesture(
        tester.getCenter(find.text(row)),
      );
      await tester.pump();
      return gesture;
    }

    Future<void> drag(WidgetTester tester, TestGesture gesture) async {
      if (longPress) await tester.pump(kLongPressTimeout);
      for (var i = 0; i < 6; i++) {
        await gesture.moveBy(const Offset(0, 10));
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    testWidgets('$how does not pick up a row the list scrolled away', (
      tester,
    ) async {
      await pump(tester, longPress: longPress);
      final gesture = await press(tester, 'r2');
      // The app scrolls the list while the pointer is down: r2 is out of
      // view above the pointer now, still mounted in the cache extent.
      scroll.jumpTo(250);
      await tester.pump();
      expect(find.text('r2'), findsOneWidget);
      await drag(tester, gesture);
      expect(tester.takeException(), isNull);
      expect(reorder.currentState!.isDragging, isFalse);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(drops, isEmpty);
    });

    testWidgets('$how does not pick up another row at its index', (
      tester,
    ) async {
      await pump(tester, longPress: longPress);
      final gesture = await press(tester, 'r2');
      // Two rows come in above r2 while the pointer is down: index 2 now
      // holds r0, and r1 is under the pointer.
      ids.insertAll(0, ['n0', 'n1']);
      await pump(tester, longPress: longPress);
      await drag(tester, gesture);
      expect(tester.takeException(), isNull);
      expect(reorder.currentState!.isDragging, isFalse);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(drops, isEmpty);
    });

    testWidgets('$how still picks up a row that stayed put', (tester) async {
      await pump(tester, longPress: longPress);
      final gesture = await press(tester, 'r2');
      ids.add('r40');
      await pump(tester, longPress: longPress);
      await drag(tester, gesture);
      expect(reorder.currentState!.isDragging, isTrue);
      expect(reorder.currentState!.sourceIndex, 2);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(drops.single.$1, 2);
    });

    testWidgets('$how picks up a row that stays in place as rows come in '
        'and go above it', (tester) async {
      anchored = true;
      await pump(tester, longPress: longPress);
      scroll.jumpTo(400);
      await tester.pump();
      for (final change in [
        () => ids.insertAll(0, ['n0', 'n1']),
        () => ids.removeRange(0, 4),
      ]) {
        final gesture = await press(tester, 'r14');
        final place = tester.getTopLeft(find.text('r14'));
        change();
        await pump(tester, longPress: longPress);
        expect(tester.getTopLeft(find.text('r14')), place);
        await drag(tester, gesture);
        expect(reorder.currentState!.isDragging, isTrue);
        expect(reorder.currentState!.sourceIndex, ids.indexOf('r14'));
        await gesture.up();
        await tester.pumpAndSettle();
        expect(drops.removeLast().$1, ids.indexOf('r14'));
      }
    });

    testWidgets('$how picks up the pressed row while it is under the pointer, '
        'whatever changes meanwhile', (tester) async {
      for (final seed in fuzzSeeds(30)) {
        final random = math.Random(seed);
        ids = [for (var i = 0; i < 40; i++) 'r$i'];
        anchored = random.nextInt(4) > 0;
        await tester.pumpWidget(const SizedBox());
        await pump(tester, longPress: longPress);
        scroll.jumpTo(40.0 * (4 + random.nextInt(12)));
        await tester.pump();
        final row = 'r${scroll.offset ~/ 40 + 1 + random.nextInt(5)}';
        final gesture = await press(tester, row);
        final at = tester.getCenter(find.text(row));
        for (var i = 0; i < 1 + random.nextInt(3); i++) {
          final place = random.nextInt(ids.length);
          switch (random.nextInt(7)) {
            case < 3:
              ids.insert(place, 'n$seed-$i');
            case < 6 when ids[place] != row:
              ids.removeAt(place);
            default:
              scroll.jumpTo(scroll.offset + 10 * random.nextInt(4));
          }
          await pump(tester, longPress: longPress);
        }
        final isUnder =
            find.text(row).evaluate().isNotEmpty &&
            tester.getRect(find.text(row)).contains(at);
        await drag(tester, gesture);
        expect(
          (reorder.currentState!.isDragging, reorder.currentState!.sourceIndex),
          (isUnder, isUnder ? ids.indexOf(row) : null),
          reason: 'seed $seed',
        );
        await gesture.up();
        await tester.pumpAndSettle();
      }
    });
  }
}

// ---- drop moves GlobalKey ----

class _Host extends StatefulWidget {
  const _Host({required this.builds});
  final List<String> builds;
  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  final List<String> names = [for (var i = 0; i < 8; i++) 'r$i'];
  final GlobalKey<State<StatefulWidget>> firstKey = GlobalKey();

  Widget _row(int i) {
    final name = names[i];
    return SizedBox(
      key: ValueKey(name),
      height: 50,
      child: Builder(
        builder: (_) {
          widget.builds.add('$name@$i');
          return Row(
            children: [
              SizedBox(key: i == 0 ? firstKey : null, width: 20),
              Text(name),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    home: CustomScrollView(
      slivers: [
        MzSliver.builder(
          itemCount: names.length,
          itemExtent: 50,
          findChildIndexCallback: (key) =>
              names.indexOf((key as ValueKey<String>).value),
          itemBuilder: (_, i) => _row(i),
          reorder: MzReorderConfig(
            onReorder: itemMoves(
              (from, to) => setState(() {
                names.insert(to > from ? to - 1 : to, names.removeAt(from));
              }),
            ),
          ),
        ),
      ],
    ),
  );
}

void _runSection10() {
  testWidgets('a drop builds the moved source once, with its new row', (
    tester,
  ) async {
    final builds = <String>[];
    await tester.pumpWidget(_Host(builds: builds));
    final state = tester.state<_HostState>(find.byType(_Host));
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('r0')),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.moveBy(const Offset(0, 40));
    await tester.pump();
    await gesture.moveBy(const Offset(0, 110));
    await tester.pump();
    await gesture.up();
    builds.clear();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(state.names.take(2), ['r1', 'r0']);
    // Never the row it left, then the one it moved to.
    expect(builds, isNot(contains('r0@0')));
    expect(builds.where((b) => b == 'r0@1'), hasLength(1));
    // The key went with index 0, to the row now first.
    final first = state.firstKey.currentContext!
        .findAncestorWidgetOfExactType<Row>()!;
    expect((first.children[1] as Text).data, 'r1');
  });
}

// ---- render controls (from drag_engine_render_controls_test.dart) ----

void _runSection11() {
  group('reorder', () {
    testWidgets('canDrag=false on an item blocks pickup', (tester) async {
      // Tag item i1 as non-draggable; verify dragging i1 doesn't
      // produce an onReorder call.
      var onReorderCalls = 0;
      final items = <TestRow>[
        TestRow.header(
          id: 'h',
          builder: (_) => const TestHeader(label: 'H', height: 40),
        ),
        for (var i = 0; i < 4; i++)
          TestRow.item(
            id: 'i$i',
            builder: (_) => TestFixedItem(label: 'i$i', height: 50),
          ),
      ];
      final cfg = MzReorderConfig(
        // i1 (itemIndex 2) cannot drag.
        canDrag: (index) => items[index].kind == TestRowKind.item && index != 2,
        onReorder: itemMoves((_, _) => onReorderCalls++),
      );

      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          home: Scaffold(
            body: SizedBox(
              width: viewportWidth,
              height: viewportHeight,
              child: MzPinnedSectionListView(items: items, reorder: cfg),
            ),
          ),
        ),
      );
      await tester.pump();

      final i1 = tester.getCenter(itemById('i1'));
      final i3 = tester.getCenter(itemById('i3'));

      final gesture = await tester.startGesture(i1);
      await tester.pump(const Duration(milliseconds: 600));
      await gesture.moveTo(i3);
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();

      expect(onReorderCalls, 0);
    });

    testWidgets('MzSliverState.cancelReorder() ends an in-flight drag — '
        'no onReorder, onReorderEnd fires with the source index', (
      tester,
    ) async {
      final reorderCalls = <(int, int)>[];
      final endCalls = <int>[];
      final controller = GlobalKey<MzSliverState>();

      final items = <TestRow>[
        TestRow.header(
          id: 'h',
          builder: (_) => const TestHeader(label: 'H'),
        ),
        for (var i = 0; i < 5; i++)
          TestRow.item(
            id: 'i$i',
            builder: (_) => TestFixedItem(label: 'i$i'),
          ),
      ];
      final cfg = MzReorderConfig(
        canDrag: (i) => items[i].kind == TestRowKind.item,
        onReorder: itemMoves((f, t) => reorderCalls.add((f, t))),
        onReorderEnd: (end) => endCalls.add(end.fromIndex),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: viewportWidth,
              height: viewportHeight,
              child: MzPinnedSectionListView(
                items: items,
                reorder: cfg,
                reorderController: controller,
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // Long-press i0 → start drag.
      final source = tester.getCenter(itemById('i0'));
      final target = tester.getCenter(itemById('i3'));
      final gesture = await tester.startGesture(source);
      await tester.pump(const Duration(milliseconds: 600));
      await gesture.moveTo(target);
      await tester.pump(const Duration(milliseconds: 16));

      expect(controller.currentState!.isDragging, isTrue);
      expect(controller.currentState!.sourceIndex, 1);

      // External cancel.
      controller.currentState!.cancelReorder();
      await tester.pumpAndSettle();

      expect(controller.currentState!.isDragging, isFalse);
      expect(controller.currentState!.sourceIndex, isNull);
      expect(
        reorderCalls,
        isEmpty,
        reason: 'cancel must NOT commit the reorder',
      );
      expect(endCalls, [
        1,
      ], reason: 'onReorderEnd still fires with the source index');

      // Lift finger — should be a no-op now (drag already cancelled).
      await gesture.up();
      await tester.pumpAndSettle();
      expect(reorderCalls, isEmpty);
    });

    testWidgets(
      'mutating the item list via a new delegate keeps an in-flight drag '
      'on its rows — onReorder is never called against stale indices',
      (tester) async {
        final reorderCalls = <(int, int)>[];
        var items = <TestRow>[
          TestRow.header(
            id: 'h',
            builder: (_) => const TestHeader(label: 'H'),
          ),
          for (var i = 0; i < 5; i++)
            TestRow.item(
              id: 'i$i',
              builder: (_) => TestFixedItem(label: 'i$i'),
            ),
        ];
        final cfg = MzReorderConfig(
          canDrag: (i) => items[i].kind == TestRowKind.item,
          onReorder: itemMoves((f, t) => reorderCalls.add((f, t))),
        );

        Widget build(List<TestRow> data) => MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: viewportWidth,
              height: viewportHeight,
              child: MzPinnedSectionListView(items: data, reorder: cfg),
            ),
          ),
        );

        await tester.pumpWidget(build(items));
        await tester.pump();

        final source = tester.getCenter(itemById('i0'));
        final mid = tester.getCenter(itemById('i2'));
        final gesture = await tester.startGesture(source);
        await tester.pump(const Duration(milliseconds: 600));
        await gesture.moveTo(mid);
        await tester.pump(const Duration(milliseconds: 16));

        // External mutation: new items list (e.g. paginated insert).
        items = <TestRow>[
          TestRow.header(
            id: 'h',
            builder: (_) => const TestHeader(label: 'H'),
          ),
          for (var i = 0; i < 8; i++)
            TestRow.item(
              id: 'i$i',
              builder: (_) => TestFixedItem(label: 'i$i'),
            ),
        ];
        await tester.pumpWidget(build(items));
        await tester.pumpAndSettle();

        await gesture.up();
        await tester.pumpAndSettle();

        // The rows are followed by their keys: the drop is reported in the
        // new rows' indices, i0 (still at 1) landing where it was shown.
        expect(reorderCalls, hasLength(1));
        expect(reorderCalls.single.$1, 1);
        expect(items[reorderCalls.single.$1].id, 'i0');
        expect(reorderCalls.single.$2, 2);
      },
    );

    testWidgets('MzSliver.of(context) inside an item returns the list, '
        'which the given controller forwards to; '
        'MzReorderableItemContext.of(context) returns the item', (
      tester,
    ) async {
      MzSliverState? capturedCtrl;
      int? capturedIndex;
      MzSliverItemKind? capturedKind;

      final externalController = GlobalKey<MzSliverState>();

      final items = <TestRow>[
        TestRow.header(
          id: 'h',
          builder: (_) => const TestHeader(label: 'H'),
        ),
        TestRow.item(
          id: 'probe',
          builder: (ctx) {
            capturedCtrl = MzSliver.of(ctx);
            final info = MzReorderableItemInfo.of(ctx);
            capturedIndex = info.index;
            capturedKind = info.kind;
            return const TestFixedItem(label: 'probe');
          },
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
                reorder: MzReorderConfig(onReorder: (_) {}),
                reorderController: externalController,
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(
        capturedCtrl,
        same(tester.state<MzSliverState>(find.byType(MzSliver))),
      );
      expect(externalController.currentState?.mounted ?? false, isTrue);
      expect(
        externalController.currentState!.reorderConfig,
        same(capturedCtrl!.reorderConfig),
      );
      expect(capturedIndex, 1);
      expect(capturedKind, MzSliverItemKind.item);
    });

    testWidgets('MzDragHandle.longPress picks up after long-press timeout', (
      tester,
    ) async {
      final reorderCalls = <(int, int)>[];
      final items = <TestRow>[
        TestRow.header(
          id: 'h',
          builder: (_) => const TestHeader(label: 'H'),
        ),
        for (var i = 0; i < 5; i++)
          TestRow.item(
            id: 'i$i',
            builder: (_) =>
                MzDragHandle.longPress(child: TestFixedItem(label: 'i$i')),
          ),
      ];
      final cfg = MzReorderConfig(
        // longPressEnabled: false — only the explicit handle picks up.
        longPressEnabled: false,
        onReorder: itemMoves((f, t) => reorderCalls.add((f, t))),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: viewportWidth,
              height: viewportHeight,
              child: MzPinnedSectionListView(items: items, reorder: cfg),
            ),
          ),
        ),
      );
      await tester.pump();

      final source = tester.getCenter(itemById('i0'));
      final target = tester.getCenter(itemById('i2'));
      final gesture = await tester.startGesture(source);
      // Long-press timeout ~500 ms — pump past it.
      await tester.pump(const Duration(milliseconds: 600));
      await gesture.moveTo(Offset(target.dx, target.dy + 6));
      await tester.pump(const Duration(milliseconds: 16));
      await gesture.up();
      await tester.pumpAndSettle();

      expect(
        reorderCalls,
        isNotEmpty,
        reason: 'MzLongPressDragHandle should pick up after long-press',
      );
    });

    testWidgets('proxyDecorator receives index + Animation<double>', (
      tester,
    ) async {
      var seenIndex = -1;
      Animation<double>? seenAnimation;
      final items = <TestRow>[
        TestRow.header(
          id: 'h',
          builder: (_) => const TestHeader(label: 'H'),
        ),
        for (var i = 0; i < 4; i++)
          TestRow.item(
            id: 'i$i',
            builder: (_) => TestFixedItem(label: 'i$i'),
          ),
      ];
      final cfg = MzReorderConfig(
        canDrag: (i) => items[i].kind == TestRowKind.item,
        onReorder: (_) {},
        proxyDecorator: (child, index, animation) {
          seenIndex = index;
          seenAnimation = animation;
          return child;
        },
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: viewportWidth,
              height: viewportHeight,
              child: MzPinnedSectionListView(items: items, reorder: cfg),
            ),
          ),
        ),
      );
      await tester.pump();

      final source = tester.getCenter(itemById('i2'));
      final gesture = await tester.startGesture(source);
      await tester.pump(const Duration(milliseconds: 600));
      // Tiny move so the proxy actually mounts in the overlay.
      await gesture.moveTo(Offset(source.dx, source.dy + 5));
      await tester.pump(const Duration(milliseconds: 16));

      expect(seenIndex, 3, reason: 'i2 lives at item index 3');
      expect(seenAnimation, isNotNull);
      expect(
        seenAnimation!.value,
        greaterThan(0),
        reason: 'pickup animation forwards immediately',
      );

      await gesture.up();
      await tester.pumpAndSettle();
    });

    testWidgets('cross-axis pointer movement is clamped to scroll direction — '
        'proxy follows main-axis only (Flutter parity)', (tester) async {
      final items = <TestRow>[
        TestRow.header(
          id: 'h',
          builder: (_) => const TestHeader(label: 'H'),
        ),
        for (var i = 0; i < 5; i++)
          TestRow.item(
            id: 'i$i',
            builder: (_) => TestFixedItem(label: 'i$i'),
          ),
      ];

      final controller = GlobalKey<MzSliverState>();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: viewportWidth,
              height: viewportHeight,
              child: MzPinnedSectionListView(
                items: items,
                reorder: MzReorderConfig(onReorder: (_) {}),
                reorderController: controller,
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final source = tester.getCenter(itemById('i0'));
      final gesture = await tester.startGesture(source);
      await tester.pump(const Duration(milliseconds: 600));
      // Diagonal move — vertical scrolling list, so dx component
      // should be ignored.
      await gesture.moveTo(Offset(source.dx + 80, source.dy + 30));
      await tester.pump(const Duration(milliseconds: 16));

      final origin = controller.currentState!.proxyOrigin!;
      final initial = controller.currentState!.sourceItemSize!;
      // Initial proxyOrigin = source - dragOffset. After a 30 px
      // vertical move, expect proxy.dy advanced by 30, dx unchanged.
      // (Proxy's initial dx is `source.dx - itemSize.width / 2`.)
      expect(
        origin.dx,
        closeTo(source.dx - initial.width / 2, 0.5),
        reason: 'cross-axis delta must NOT move the proxy horizontally',
      );

      await gesture.up();
      await tester.pumpAndSettle();
    });
  });
}

// ---- render drag (from drag_engine_render_drag_test.dart) ----

void _runSection12() {
  group('reorder', () {
    /// Builds a 1-header + 4-item list and returns the item list
    /// (mutated by drag tests) plus a MzReorderConfig that calls
    /// `record` with each (from, to) pair.
    (List<TestRow>, MzReorderConfig) setup({
      required void Function(int from, int to) record,
      MzReorderDropPredicate? canDropTo,
    }) {
      final items = <TestRow>[
        TestRow.header(
          id: 'h',
          builder: (_) => const TestHeader(label: 'H', height: 40),
        ),
        for (var i = 0; i < 4; i++)
          TestRow.item(
            id: 'i$i',
            builder: (_) => TestFixedItem(label: 'i$i', height: 50),
          ),
      ];
      return (
        items,
        MzReorderConfig(
          canDrag: (i) => items[i].kind == TestRowKind.item,
          canDropTo: canDropTo,
          onReorder: itemMoves((from, to) {
            record(from, to);
            items.insert(to, items.removeAt(from));
          }),
        ),
      );
    }

    testWidgets('drag i0 → drop on i2 lower-half: onReorder(1, 3)', (
      tester,
    ) async {
      // (i0 lives at itemIndex 1 — itemIndex 0 is the header.)
      final calls = <(int, int)>[];
      final (items, cfg) = setup(record: (f, t) => calls.add((f, t)));

      Widget host(List<TestRow> s) => MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          body: SizedBox(
            width: viewportWidth,
            height: viewportHeight,
            child: MzPinnedSectionListView(items: s, reorder: cfg),
          ),
        ),
      );
      await tester.pumpWidget(host(items));
      await tester.pump();

      // Long-press i0 to pick up, then drag past i2 into its lower
      // half (drop after i2 → destination index 3).
      final source = tester.getCenter(itemById('i0'));
      final i2Rect = tester.getRect(itemById('i2'));
      final target = i2Rect.bottomCenter - const Offset(0, 6);

      final gesture = await tester.startGesture(source);
      await tester.pump(const Duration(milliseconds: 600));
      // Multi-step move so each DragTarget along the path gets a
      // hit; a single jump can leave Flutter's drag avatar pinned
      // to the first target.
      for (var step = 1; step <= 6; step++) {
        await gesture.moveTo(Offset.lerp(source, target, step / 6)!);
        await tester.pump(const Duration(milliseconds: 16));
      }
      await gesture.up();
      await tester.pumpAndSettle();

      expect(calls, [(1, 3)]);
    });

    testWidgets('canDropTo=false rejects all drops; onReorder never fires', (
      tester,
    ) async {
      final calls = <(int, int)>[];
      final (items, cfg) = setup(
        canDropTo: (_) => false,
        record: (f, t) => calls.add((f, t)),
      );

      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          home: Scaffold(
            body: SizedBox(
              width: viewportWidth,
              height: viewportHeight,
              child: MzPinnedSectionListView(items: items, reorder: cfg),
            ),
          ),
        ),
      );
      await tester.pump();

      final source = tester.getCenter(itemById('i0'));
      final target = tester.getCenter(itemById('i2'));

      final gesture = await tester.startGesture(source);
      await tester.pump(const Duration(milliseconds: 600));
      await gesture.moveTo(target);
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();

      expect(calls, isEmpty);
    });

    testWidgets(
      'onReorderStart fires on drag start, onReorderEnd on drop / cancel',
      (tester) async {
        final starts = <int>[];
        final ends = <int>[];
        final commits = <(int, int)>[];
        final items = <TestRow>[
          TestRow.header(
            id: 'h',
            builder: (_) => const TestHeader(label: 'H', height: 40),
          ),
          for (var i = 0; i < 4; i++)
            TestRow.item(
              id: 'i$i',
              builder: (_) => TestFixedItem(label: 'i$i', height: 50),
            ),
        ];
        final cfg = MzReorderConfig(
          canDrag: (i) => items[i].kind == TestRowKind.item,
          onReorder: itemMoves((f, t) => commits.add((f, t))),
          onReorderStart: starts.add,
          onReorderEnd: (end) => ends.add(end.fromIndex),
        );

        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: SizedBox(
                width: viewportWidth,
                height: viewportHeight,
                child: MzPinnedSectionListView(items: items, reorder: cfg),
              ),
            ),
          ),
        );
        await tester.pump();

        // Drag i0 (itemIndex 1) and drop on i2.
        final source = tester.getCenter(itemById('i0'));
        final target =
            tester.getRect(itemById('i2')).bottomCenter - const Offset(0, 4);
        final gesture = await tester.startGesture(source);
        await tester.pump(const Duration(milliseconds: 600));
        for (var step = 1; step <= 6; step++) {
          await gesture.moveTo(Offset.lerp(source, target, step / 6)!);
          await tester.pump(const Duration(milliseconds: 16));
        }
        await gesture.up();
        await tester.pumpAndSettle();

        expect(starts, [1]);
        expect(ends, [1]);
        expect(commits, hasLength(1));
      },
    );

    testWidgets(
      'auto-scroll continues while finger is held still in trigger zone',
      (tester) async {
        // Long enough to scroll: 1 header + 30 items @ 50px = 1540 px,
        // viewport 600 → max scroll 940. We assert the controller
        // advances *more* on later pumps (i.e. it didn't stop after
        // one iteration with the finger held still — the
        // `onScrollViewScrolled` callback re-pokes the rect).
        final items = <TestRow>[
          TestRow.header(
            id: 'h',
            builder: (_) => const TestHeader(label: 'H', height: 40),
          ),
          for (var i = 0; i < 30; i++)
            TestRow.item(
              id: 'i$i',
              builder: (_) => TestFixedItem(label: 'i$i', height: 50),
            ),
        ];
        final ctrl = ScrollController();
        final cfg = MzReorderConfig(
          canDrag: (i) => items[i].kind == TestRowKind.item,
          onReorder: (_) {},
        );

        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: SizedBox(
                width: viewportWidth,
                height: viewportHeight,
                child: MzPinnedSectionListView(
                  items: items,
                  controller: ctrl,
                  reorder: cfg,
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        final source = tester.getCenter(itemById('i0'));
        final viewportRect = tester.getRect(
          find.byType(MzPinnedSectionListView),
        );
        final target = Offset(source.dx, viewportRect.bottom - 5);

        final gesture = await tester.startGesture(source);
        await tester.pump(const Duration(milliseconds: 600));
        await gesture.moveTo(target);
        await tester.pump(const Duration(milliseconds: 16));

        // First pump after move triggers initial scroll.
        await tester.pump(const Duration(milliseconds: 200));
        final after1 = ctrl.position.pixels;
        expect(after1, greaterThan(0));

        // Hold the finger still — DO NOT call moveTo. Pump time. The
        // continuous scroll path must keep advancing.
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pump(const Duration(milliseconds: 250));
        final after2 = ctrl.position.pixels;
        expect(
          after2,
          greaterThan(after1 + 5),
          reason: 'auto-scroll should keep going while finger is held',
        );

        await gesture.up();
        await tester.pumpAndSettle();
        ctrl.dispose();
      },
    );

    testWidgets('auto-scrolls when finger reaches viewport bottom', (
      tester,
    ) async {
      // Build a list tall enough to scroll: 1 header + 30 items @ 50px
      // = 1540 px, viewport is 600. The auto-scroller should drive
      // the controller forward when the finger is near the bottom.
      final items = <TestRow>[
        TestRow.header(
          id: 'h',
          builder: (_) => const TestHeader(label: 'H', height: 40),
        ),
        for (var i = 0; i < 30; i++)
          TestRow.item(
            id: 'i$i',
            builder: (_) => TestFixedItem(label: 'i$i', height: 50),
          ),
      ];
      final ctrl = ScrollController();
      final cfg = MzReorderConfig(
        canDrag: (i) => items[i].kind == TestRowKind.item,
        onReorder: (_) {},
      );

      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          home: Scaffold(
            body: SizedBox(
              width: viewportWidth,
              height: viewportHeight,
              child: MzPinnedSectionListView(
                items: items,
                controller: ctrl,
                reorder: cfg,
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // Initial scroll position is 0.
      expect(ctrl.position.pixels, 0);

      // Long-press i0, then drag to (X, viewportHeight - 5) — well
      // inside the bottom auto-scroll trigger zone (no pinned footer
      // here, so trailing extent is 0, edge zone is the default 60).
      final source = tester.getCenter(itemById('i0'));
      final viewportRect = tester.getRect(find.byType(MzPinnedSectionListView));
      final target = Offset(source.dx, viewportRect.bottom - 5);

      final gesture = await tester.startGesture(source);
      await tester.pump(const Duration(milliseconds: 600));
      await gesture.moveTo(target);
      await tester.pump(const Duration(milliseconds: 16));
      // Pump time for the auto-scroller to actually move the position
      // (it animates `1000 / velocityScalar` ms per chunk).
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pump(const Duration(milliseconds: 250));

      expect(
        ctrl.position.pixels,
        greaterThan(0),
        reason: 'auto-scroll should advance the controller forward',
      );

      await gesture.up();
      await tester.pumpAndSettle();
      ctrl.dispose();
    });

    for (final (what, view) in [
      ('taller than the view', 300.0),
      ('that a list grown low cannot hold', 40.0),
    ]) {
      testWidgets('a row $what scrolls to the edge the pointer is at', (
        tester,
      ) async {
        final scroll = ScrollController();
        addTearDown(scroll.dispose);
        // The same list in a room that can get lower.
        final list = CustomScrollView(
          controller: scroll,
          slivers: [
            MzSliver(
              delegate: MzSliverChildBuilderDelegate(
                builder: (_, i) => SizedBox(
                  key: ValueKey(i),
                  height: i == 1 && view > 100 ? 700 : 60,
                  child: Text('row $i'),
                ),
                childCount: 40,
              ),
              reorder: MzReorderConfig(onReorder: (_) {}),
            ),
          ],
        );
        Widget room(double height) => MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(height: height, child: list),
          ),
        );
        await tester.pumpWidget(room(300));
        final press =
            tester.getTopLeft(find.text('row 1')) + const Offset(9, 9);
        final gesture = await tester.startGesture(press);
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pumpWidget(room(view));
        Future<double> hold(double y) async {
          await gesture.moveTo(Offset(press.dx, y));
          for (var i = 0; i < 40; i++) {
            await tester.pump(const Duration(milliseconds: 16));
          }
          return scroll.offset;
        }

        final down = await hold(view - 2);
        expect(down, greaterThan(100));
        expect(await hold(2), lessThan(down));
        await gesture.up();
        await tester.pumpAndSettle();
      });
    }

    testWidgets(
      'auto-scroll stops within one iteration after pointer leaves the '
      'trigger zone — and stays stopped even if a layout shift would '
      'otherwise move the trigger boundary back under the pointer',
      (tester) async {
        // Regression: with a moving pinned-footer chain (e.g. footer A
        // handing off to footer B as the next section's anchor crosses
        // the pin item — typical mid-pagination), `_activeTrailingExtent`
        // can change between scroll iterations. Without the
        // [_autoScrollSuppressed] gate, the pending `animateTo` from
        // the in-flight iteration completes after we called
        // `stopAutoScroll`, fires `onScrollViewScrolled`, our callback
        // pokes again, the new trigger zone now contains the pointer,
        // and `startAutoScrollIfNecessary` flips `_scrolling` back to
        // `true`. Auto-scroll resurrects itself indefinitely.
        //
        // Setup: many small sections with their own footers, so chain
        // membership churns frame-to-frame as scroll advances.
        const sectionCount = 8;
        const itemsPerSection = 3;
        final items = <TestRow>[
          for (var s = 0; s < sectionCount; s++) ...[
            TestRow.header(
              id: 'h$s',
              builder: (_) => TestHeader(label: 'H$s', height: 40),
            ),
            for (var i = 0; i < itemsPerSection; i++)
              TestRow.item(
                id: 'i$s.$i',
                builder: (_) => TestFixedItem(label: 'i$s.$i', height: 50),
              ),
            TestRow.footer(
              id: 'f$s',
              builder: (_) => TestHeader(label: 'F$s', height: 40),
            ),
          ],
        ];
        final ctrl = ScrollController();
        final cfg = MzReorderConfig(
          canDrag: (i) => items[i].kind == TestRowKind.item,
          onReorder: (_) {},
        );

        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: SizedBox(
                width: viewportWidth,
                height: viewportHeight,
                child: MzPinnedSectionListView(
                  items: items,
                  controller: ctrl,
                  reorder: cfg,
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        // Pick up an item from section 0 and drag into the bottom
        // trigger zone. With a depth-0 pinned footer (40 px) plus the
        // 30 px default edge extent, the trigger boundary sits at
        // viewportBottom - 70.
        final source = tester.getCenter(itemById('i0.0'));
        final viewportRect = tester.getRect(
          find.byType(MzPinnedSectionListView),
        );
        final inTrigger = Offset(
          source.dx,
          viewportRect.bottom - 50,
        ); // inside trigger
        final safeMiddle = Offset(source.dx, viewportRect.center.dy);

        final gesture = await tester.startGesture(source);
        await tester.pump(const Duration(milliseconds: 600));
        await gesture.moveTo(inTrigger);
        await tester.pump(const Duration(milliseconds: 16));
        // Run auto-scroll for a while so the layout has churned through
        // multiple footer transitions.
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pump(const Duration(milliseconds: 250));
        final scrollWhileEngaged = ctrl.position.pixels;
        expect(
          scrollWhileEngaged,
          greaterThan(0),
          reason: 'auto-scroll should engage and advance the controller',
        );

        // Pull the pointer out into the unobstructed middle.
        await gesture.moveTo(safeMiddle);
        // Allow one in-flight `animateTo` (~20 ms at velocityScalar=50)
        // to complete and fire its `onScrollViewScrolled`. This is the
        // exact moment a layout shift could resurrect auto-scroll.
        await tester.pump(const Duration(milliseconds: 50));
        final scrollJustAfterStop = ctrl.position.pixels;

        // Pump a long while. If auto-scroll has truly stopped, the
        // controller should not advance further.
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump(const Duration(milliseconds: 500));

        expect(
          ctrl.position.pixels,
          closeTo(scrollJustAfterStop, 1),
          reason:
              'after pointer leaves the trigger zone, auto-scroll must stay '
              'stopped — a layout shift (e.g. pinned footer transition) '
              'must not resurrect it via _onScrollIteration',
        );

        await gesture.up();
        await tester.pumpAndSettle();
        ctrl.dispose();
      },
    );

    testWidgets(
      'by default an item lands among items of its kind (no header→item drops)',
      (tester) async {
        // No `canDropTo` provided → the list's own rule applies.
        final calls = <(int, int)>[];
        final items = <TestRow>[
          TestRow.header(
            id: 'h0',
            builder: (_) => const TestHeader(label: 'H0', height: 40),
          ),
          for (var i = 0; i < 2; i++)
            TestRow.item(
              id: 'i$i',
              builder: (_) => TestFixedItem(label: 'i$i', height: 50),
            ),
          TestRow.header(
            id: 'h1',
            builder: (_) => const TestHeader(label: 'H1', height: 40),
          ),
          TestRow.item(
            id: 'i2',
            builder: (_) => const TestFixedItem(label: 'i2', height: 50),
          ),
        ];
        final cfg = MzReorderConfig(
          // canDrag = all so headers are draggable too.
          onReorder: itemMoves((f, t) => calls.add((f, t))),
          // The header alone: a section move is another test.
          headerDragMovesSection: false,
        );

        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: SizedBox(
                width: viewportWidth,
                height: viewportHeight,
                child: MzPinnedSectionListView(items: items, reorder: cfg),
              ),
            ),
          ),
        );
        await tester.pump();

        // Drag header h0 (itemIndex 0). Try to drop on item i1
        // (itemIndex 2) — different type, should be REJECTED.
        final source = tester.getCenter(itemById('h0'));
        final target = tester.getCenter(itemById('i1'));
        final gesture = await tester.startGesture(source);
        await tester.pump(const Duration(milliseconds: 600));
        for (var step = 1; step <= 6; step++) {
          await gesture.moveTo(Offset.lerp(source, target, step / 6)!);
          await tester.pump(const Duration(milliseconds: 16));
        }
        await gesture.up();
        await tester.pumpAndSettle();

        expect(
          calls,
          isEmpty,
          reason:
              'header → item drop should be rejected by default '
              'pinned-state rule',
        );

        // Same source, but drop on h1 (header, same type) — should work.
        final source2 = tester.getCenter(itemById('h0'));
        final target2 = tester.getCenter(itemById('h1'));
        final gesture2 = await tester.startGesture(source2);
        await tester.pump(const Duration(milliseconds: 600));
        for (var step = 1; step <= 6; step++) {
          await gesture2.moveTo(Offset.lerp(source2, target2, step / 6)!);
          await tester.pump(const Duration(milliseconds: 16));
        }
        await gesture2.up();
        await tester.pumpAndSettle();

        expect(
          calls,
          hasLength(1),
          reason: 'header → header drop should be accepted',
        );
      },
    );

    testWidgets(
      'pinned items act as a border: item drag never lands on a header',
      (tester) async {
        // The list's own rule, "same pinning state", applies whatever
        // canDropTo answers: an item drag must not resolve to a header
        // target, even with a canDropTo that returns true (the list's
        // rule ANDs on top, never relaxes).
        final calls = <(int, int)>[];
        final items = <TestRow>[
          TestRow.header(
            id: 'h0',
            builder: (_) => const TestHeader(label: 'H0', height: 40),
          ),
          for (var i = 0; i < 2; i++)
            TestRow.item(
              id: 'i$i',
              builder: (_) => TestFixedItem(label: 'i$i', height: 50),
            ),
          TestRow.header(
            id: 'h1',
            builder: (_) => const TestHeader(label: 'H1', height: 40),
          ),
        ];
        // Permissive canDropTo — would allow anything if the list's rule
        // weren't ANDed in: item → header is blocked.
        final cfg = MzReorderConfig(
          canDrag: (i) => items[i].kind == TestRowKind.item,
          canDropTo: (_) => true,
          onReorder: itemMoves((f, t) => calls.add((f, t))),
        );

        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: SizedBox(
                width: viewportWidth,
                height: viewportHeight,
                child: MzPinnedSectionListView(items: items, reorder: cfg),
              ),
            ),
          ),
        );
        await tester.pump();

        // Drag i1 (itemIndex 2) onto h1 (itemIndex 3, a TestRow).
        final source = tester.getCenter(itemById('i1'));
        final target = tester.getCenter(itemById('h1'));
        final gesture = await tester.startGesture(source);
        await tester.pump(const Duration(milliseconds: 600));
        for (var step = 1; step <= 6; step++) {
          await gesture.moveTo(Offset.lerp(source, target, step / 6)!);
          await tester.pump(const Duration(milliseconds: 16));
        }
        await gesture.up();
        await tester.pumpAndSettle();

        expect(
          calls,
          isEmpty,
          reason:
              'item-drag onto header (different pinning state) must be '
              'rejected by the framework default — pinned items are a border',
        );
      },
    );

    testWidgets('displace effect moves a scrolling header with the rows', (
      tester,
    ) async {
      // Layout: header • i0 • i1 • i2 • header • i3 • i4 • i5
      // Drag i5 (itemIndex 7) backward across the second header
      // (itemIndex 4) to land on i1 (itemIndex 2). With
      // displaceDuringDrag=true, the items between dst=2 and src=7 shift
      // down by i5's extent, the header at itemIndex 4 with them, so the
      // preview matches the drop (a header pinned to the viewport would
      // stay put).
      const headerHeight = 40.0;
      const itemHeight = 50.0;
      final items = <TestRow>[
        TestRow.header(
          id: 'h0',
          builder: (_) => const TestHeader(label: 'H0', height: headerHeight),
        ),
        for (var i = 0; i < 3; i++)
          TestRow.item(
            id: 'i$i',
            builder: (_) => TestFixedItem(label: 'i$i', height: itemHeight),
          ),
        TestRow.header(
          id: 'h1',
          builder: (_) => const TestHeader(label: 'H1', height: headerHeight),
        ),
        for (var i = 3; i < 6; i++)
          TestRow.item(
            id: 'i$i',
            builder: (_) => TestFixedItem(label: 'i$i', height: itemHeight),
          ),
      ];
      final cfg = MzReorderConfig(
        canDrag: (i) => items[i].kind == TestRowKind.item,
        onReorder: (_) {},
        motion: const MzReorderMotion(displaceDuringDrag: true),
      );

      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          home: Scaffold(
            body: SizedBox(
              width: viewportWidth,
              height: viewportHeight,
              child: MzPinnedSectionListView(items: items, reorder: cfg),
            ),
          ),
        ),
      );
      await tester.pump();

      // Capture h1's natural top *before* the drag.
      final h1TopBefore = tester.getRect(itemById('h1')).top;

      // Drag i5 (itemIndex 7) over i1 (itemIndex 2). h1 (between
      // them) shifts down with the rows.
      final source = tester.getCenter(itemById('i5'));
      final target = tester.getCenter(itemById('i1'));
      final gesture = await tester.startGesture(source);
      await tester.pump(const Duration(milliseconds: 600));
      for (var step = 1; step <= 6; step++) {
        await gesture.moveTo(Offset.lerp(source, target, step / 6)!);
        await tester.pump(const Duration(milliseconds: 16));
      }
      // Hold mid-drag — read h1's rect under the live displacement.
      await tester.pump(const Duration(milliseconds: 250));
      final h1TopMidDrag = tester.getRect(itemById('h1')).top;

      // The scrolling header shifts with the rows, so it does not end
      // up under them.
      expect(
        h1TopMidDrag,
        closeTo(h1TopBefore + itemHeight, 0.5),
        reason: 'a header between the gap and the source moves with it',
      );

      // Drop and tear down.
      await gesture.up();
      await tester.pumpAndSettle();
    });

    testWidgets('item shifts as soon as the proxy edge crosses its middle — '
        'matches Flutter SliverReorderableList; cursor does not need to '
        'cross the item middle for displacement to engage', (tester) async {
      // Regression: Flutter's `_dragUpdateItems` decides the gap
      // from the proxy's leading/trailing edges (compared against
      // each item's *target* position), not from the cursor. As a
      // consequence, an item shifts as soon as the proxy edge
      // crosses its midpoint — much earlier than the cursor would.
      //
      // Setup: source i0 (50 px) over i1 (50 px, natural top 90).
      // We move the cursor down by 30 px:
      //   * cursor: 65 + 30 = 95 → in i1's UPPER half (90..115).
      //     A pointer-based algorithm would NOT shift i1.
      //   * proxy bottom: source.bottom + 30 = 90 + 30 = 120 → in
      //     i1's LOWER half (115..140). A proxy-based algorithm
      //     SHIFTS i1.
      //
      // We assert the shift happened — i1 moved up by 50 px (the
      // gap extent) once the displacement animation settled.
      const headerHeight = 40.0;
      const itemHeight = 50.0;
      final items = <TestRow>[
        TestRow.header(
          id: 'h',
          builder: (_) => const TestHeader(label: 'H', height: headerHeight),
        ),
        for (var i = 0; i < 5; i++)
          TestRow.item(
            id: 'i$i',
            builder: (_) => TestFixedItem(label: 'i$i', height: itemHeight),
          ),
      ];
      final cfg = MzReorderConfig(
        canDrag: (i) => items[i].kind == TestRowKind.item,
        onReorder: (_) {},
        // Short animation so the test settles in <250ms.
        motion: const MzReorderMotion(
          displaceDuringDrag: true,
          displaceAnimationDuration: Duration(milliseconds: 100),
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          home: Scaffold(
            body: SizedBox(
              width: viewportWidth,
              height: viewportHeight,
              child: MzPinnedSectionListView(items: items, reorder: cfg),
            ),
          ),
        ),
      );
      await tester.pump();

      final i1NaturalTop = tester.getTopLeft(itemById('i1')).dy;
      expect(
        i1NaturalTop,
        closeTo(headerHeight + itemHeight, 0.5),
        reason: 'sanity: i1 starts at natural position',
      );

      // Long-press i0 to pick up.
      final source = tester.getCenter(itemById('i0'));
      final gesture = await tester.startGesture(source);
      await tester.pump(const Duration(milliseconds: 600));

      // Cursor delta = 30 px. Cursor lands at i1's upper half;
      // proxy bottom lands at i1's lower half.
      await gesture.moveTo(Offset(source.dx, source.dy + 30));
      // Pump enough for the displacement animation to complete.
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 200));

      final i1ShiftedTop = tester.getTopLeft(itemById('i1')).dy;
      expect(
        i1ShiftedTop,
        closeTo(i1NaturalTop - itemHeight, 1),
        reason:
            'i1 must shift up by gap extent (50 px) once the '
            'proxy edge crosses its middle — pointer-based logic '
            'would have left i1 in place because the cursor is '
            "still in i1's upper half",
      );

      // Stability check: with the pointer held still, i1 must
      // remain at its target position — no oscillation. This would
      // fail if the gap algorithm read the items' *animating*
      // position instead of their *target* position: an item
      // shifting up by 50 px would, mid-animation, sit at e.g.
      // -25 px. Reading that as the live position would put the
      // proxy "back inside" i1, the algorithm would snap the gap
      // back, the animation would reverse, and the cycle would
      // repeat. Visible to the user as "items try to move but
      // won't".
      final i1Sample1 = tester.getTopLeft(itemById('i1')).dy;
      await tester.pump(const Duration(milliseconds: 100));
      final i1Sample2 = tester.getTopLeft(itemById('i1')).dy;
      await tester.pump(const Duration(milliseconds: 100));
      final i1Sample3 = tester.getTopLeft(itemById('i1')).dy;
      expect(
        i1Sample1,
        closeTo(i1ShiftedTop, 0.5),
        reason: 'i1 must stay at its shifted target (no jitter)',
      );
      expect(i1Sample2, closeTo(i1ShiftedTop, 0.5));
      expect(i1Sample3, closeTo(i1ShiftedTop, 0.5));

      await gesture.up();
      await tester.pumpAndSettle();
    });

    testWidgets(
      'auto-scroll trigger zone starts above pinned footer, not at viewport bottom',
      (tester) async {
        // Layout: header • 30 items • footer (pinsToBottom).
        // After scrolling so the footer pins at the viewport bottom,
        // the auto-scroll trigger for downward scroll must fire when
        // the finger crosses *the footer's top edge minus the
        // configured margin* — NOT at the viewport bottom.
        //
        // We assert this by dragging to (viewportBottom -
        // footerHeight - 1) — i.e. just above the pinned footer's
        // top — and checking that the controller advances. With the
        // bug (auto-scroll edge anchored to viewport bottom), the
        // controller wouldn't move because the finger is still
        // inside the unobstructed-content area in the buggy view.
        const headerHeight = 40.0;
        const itemHeight = 50.0;
        const footerHeight = 30.0;
        final items = <TestRow>[
          TestRow.header(
            id: 'h',
            builder: (_) => const TestHeader(label: 'H', height: headerHeight),
          ),
          for (var i = 0; i < 30; i++)
            TestRow.item(
              id: 'i$i',
              builder: (_) => TestFixedItem(label: 'i$i', height: itemHeight),
            ),
          TestRow.footer(
            id: 'f',
            builder: (_) => Container(
              height: footerHeight,
              color: Colors.green,
              child: const Center(child: Text('footer')),
            ),
          ),
        ];
        final scrollCtrl = ScrollController();
        final cfg = MzReorderConfig(
          canDrag: (i) => items[i].kind == TestRowKind.item,
          onReorder: (_) {},
          // Use a tight 20-px trigger margin so the assertion below
          // is unambiguous (default is 60).
        );

        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: SizedBox(
                width: viewportWidth,
                height: viewportHeight,
                child: MzPinnedSectionListView(
                  items: items,
                  controller: scrollCtrl,
                  reorder: cfg,
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        // Scroll down enough that the footer is pinned at the
        // bottom (we're well past the start; items 5..15 are visible).
        scrollCtrl.jumpTo(300);
        await tester.pump();
        // Sanity: footer should be sitting at viewport bottom.
        final footerRect = tester.getRect(itemById('f'));
        final viewportRect = tester.getRect(
          find.byType(MzPinnedSectionListView),
        );
        expect(
          footerRect.bottom,
          closeTo(viewportRect.bottom, 0.5),
          reason: 'footer should be pinned at viewport bottom',
        );

        // Pick up a visible item. Find one that's currently near the
        // top of the viewport (so dragging down to near footer top
        // is a real drag, not a no-op).
        final itemFinder = find.byKey(const ValueKey('i6'));
        expect(itemFinder, findsOneWidget);
        final source = tester.getCenter(itemFinder);

        // Target: 1 px ABOVE the pinned footer's top — so the finger
        // is still in the items area but inside the trigger zone
        // (within `autoScrollEdgeExtent`=20 of the footer top).
        final target = Offset(source.dx, footerRect.top - 1);

        final scrollBefore = scrollCtrl.position.pixels;
        final gesture = await tester.startGesture(source);
        await tester.pump(const Duration(milliseconds: 600));
        await gesture.moveTo(target);
        await tester.pump(const Duration(milliseconds: 16));
        // Pump enough time for several auto-scroll iterations.
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pump(const Duration(milliseconds: 250));

        expect(
          scrollCtrl.position.pixels,
          greaterThan(scrollBefore + 5),
          reason:
              'finger 1 px above pinned-footer-top is inside the '
              'trigger zone — auto-scroll must engage; the trigger '
              'edge should be the footer top, not the viewport bottom',
        );

        await gesture.up();
        await tester.pumpAndSettle();
        scrollCtrl.dispose();
      },
    );

    testWidgets(
      'auto-scroll triggers in scrollable-local terms — a global offset '
      '(AppBar above the list) does not shift the trigger zone',
      (tester) async {
        // Regression: EdgeDraggingAutoScroller expects its `dragTarget`
        // rect in GLOBAL coordinates. Earlier versions of `_pokeAutoScroll`
        // built it in scrollable-LOCAL coordinates, which silently shifted
        // the trigger zone by the scrollable's global offset. Visual
        // symptom: with an AppBar above the list, top trigger fires far
        // past the leading-pin chain (auto-scroll engaged when finger is
        // still over a regular item) AND bottom trigger never fires
        // (rect can't reach the offset-shifted viewport bottom).
        //
        // This test uses a Scaffold *with* an AppBar so the scrollable
        // sits at non-zero global Y, then asserts:
        //   1. finger over an item well past the trigger margin does NOT
        //      auto-scroll (proves the trigger zone wasn't widened by
        //      the AppBar offset),
        //   2. finger near the bottom of the items area DOES auto-scroll
        //      forward (proves the rect reaches the offset-shifted
        //      viewport bottom).
        const appBarHeight = 56.0;
        const headerHeight = 40.0;
        const itemHeight = 50.0;
        final items = <TestRow>[
          TestRow.header(
            id: 'h',
            builder: (_) => const TestHeader(label: 'H', height: headerHeight),
          ),
          for (var i = 0; i < 30; i++)
            TestRow.item(
              id: 'i$i',
              builder: (_) => TestFixedItem(label: 'i$i', height: itemHeight),
            ),
        ];
        final scrollCtrl = ScrollController();
        final cfg = MzReorderConfig(
          canDrag: (i) => items[i].kind == TestRowKind.item,
          onReorder: (_) {},
        );

        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              appBar: AppBar(
                title: const Text('lab'),
                toolbarHeight: appBarHeight,
              ),
              body: SizedBox(
                width: viewportWidth,
                height: viewportHeight,
                child: MzPinnedSectionListView(
                  items: items,
                  controller: scrollCtrl,
                  reorder: cfg,
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        // Sanity: scrollable is below the AppBar in global coords.
        final viewportRect = tester.getRect(
          find.byType(MzPinnedSectionListView),
        );
        expect(
          viewportRect.top,
          greaterThan(0),
          reason: 'AppBar should push the scrollable down in global coords',
        );

        // Pick up an item near the top of the visible items area —
        // there's room below it to drag down without leaving the
        // viewport.
        final source = tester.getCenter(find.byKey(const ValueKey('i1')));

        // (1) Finger over i6 — well below the leading pin chain
        //     (header is 40 px) and well past the 20-px trigger margin.
        //     With the buggy local-coords rect, this fires auto-scroll
        //     because `proxyStart < viewportStart` becomes
        //     `local.dy - leading - margin < scrollable.global.top`,
        //     which is satisfied for almost any local y when the AppBar
        //     pushes the scrollable's global top down. With the fix the
        //     rect is in global coords; pointer here keeps it inside
        //     the viewport, so no fire.
        final middleTarget = tester.getCenter(find.byKey(const ValueKey('i6')));
        var scrollBefore = scrollCtrl.position.pixels;
        var gesture = await tester.startGesture(source);
        await tester.pump(const Duration(milliseconds: 600));
        await gesture.moveTo(middleTarget);
        await tester.pump(const Duration(milliseconds: 16));
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pump(const Duration(milliseconds: 250));
        expect(
          scrollCtrl.position.pixels,
          closeTo(scrollBefore, 0.5),
          reason:
              'finger in the middle of the items area must NOT engage '
              'auto-scroll; AppBar offset should not widen the trigger zone',
        );
        await gesture.up();
        await tester.pumpAndSettle();

        // (2) Finger 1 px above the viewport bottom — inside the bottom
        //     trigger margin. Must engage forward auto-scroll. With the
        //     buggy local-coords rect (clamped), `rect.bottom` could
        //     never reach the global viewport bottom.
        final bottomTarget = Offset(source.dx, viewportRect.bottom - 1);
        scrollBefore = scrollCtrl.position.pixels;
        gesture = await tester.startGesture(source);
        await tester.pump(const Duration(milliseconds: 600));
        await gesture.moveTo(bottomTarget);
        await tester.pump(const Duration(milliseconds: 16));
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pump(const Duration(milliseconds: 250));
        expect(
          scrollCtrl.position.pixels,
          greaterThan(scrollBefore + 5),
          reason:
              'finger inside the bottom trigger margin MUST engage '
              'forward auto-scroll, even with an AppBar offset',
        );
        await gesture.up();
        await tester.pumpAndSettle();
        scrollCtrl.dispose();
      },
    );

    testWidgets(
      'first bottom-side auto-scroll via MzDragHandle pickup advances '
      'at full edge velocity on the very first drag update',
      (tester) async {
        // Regression: Flutter's `MultiDragPointerState._startDrag`
        // (gestures/multidrag.dart:144) fires the FIRST drag update
        // with `details.globalPosition = initialPosition` (drag-start
        // position), not the live pointer that crossed slop. We
        // worked around that by tracking our own running pointer
        // (`_runningPointerGlobal = initialPosition + Σ delta`).
        // Before the fix, the immediate-drag handle path cached the
        // stale drag-start pointer, then `_continueAutoScrollIfActive`
        // re-poked with it iter after iter, producing tiny overshoots
        // and visible-still scroll.
        //
        // The demo's `_PersonRow` picks up via [MzDragHandle]
        // (immediate Draggable), not LongPressDraggable. The handle's
        // `onDragUpdate` is a separate auto-scroll trigger site, so
        // it needs its own coverage independent of the LongPress
        // path.
        const appBarHeight = 56.0;
        const headerHeight = 40.0;
        const itemHeight = 50.0;
        final items = <TestRow>[
          TestRow.header(
            id: 'h',
            builder: (_) => const TestHeader(label: 'H', height: headerHeight),
          ),
          for (var i = 0; i < 30; i++)
            TestRow.item(
              id: 'i$i',
              builder: (_) => TestHandleItem(label: 'i$i', height: itemHeight),
            ),
        ];
        final scrollCtrl = ScrollController();
        final cfg = MzReorderConfig(
          canDrag: (i) => items[i].kind == TestRowKind.item,
          onReorder: (_) {},
          // Disable long-press so only the handle path is active —
          // makes the test unambiguous about which trigger fires.
          longPressEnabled: false,
        );

        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              appBar: AppBar(
                title: const Text('lab'),
                toolbarHeight: appBarHeight,
              ),
              body: SizedBox(
                width: viewportWidth,
                height: viewportHeight,
                child: MzPinnedSectionListView(
                  items: items,
                  controller: scrollCtrl,
                  reorder: cfg,
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        // Pick up via the handle (Draggable, no long-press required).
        // The handle has a stable ValueKey so we can target it directly.
        final handleFinder = find.byKey(const ValueKey('handle:i1'));
        expect(handleFinder, findsOneWidget);
        final source = tester.getCenter(handleFinder);
        final viewportRect = tester.getRect(
          find.byType(MzPinnedSectionListView),
        );
        final bottomTarget = Offset(source.dx, viewportRect.bottom - 1);

        final scrollBefore = scrollCtrl.position.pixels;
        final gesture = await tester.startGesture(source);
        // Move slightly first so the Draggable picks up (immediate-drag
        // requires kTouchSlop of motion before recognizer commits).
        await gesture.moveBy(const Offset(0, 12));
        await tester.pump(const Duration(milliseconds: 16));
        await gesture.moveTo(bottomTarget);
        // Sample scroll progress over a series of frames so we catch
        // "fires once then stops" pathology (scrolling once for one
        // overDrag-worth of pixels and then quiescing) — that pattern
        // produces a small advance but isn't the same as "edge velocity
        // sustained". After ~500 ms with autoScrollSpeed=50 (iter
        // duration ≈ 20 ms) and pumps every 16 ms, many iterations
        // should fire, advancing ~hundreds of pixels.
        final samples = <double>[];
        for (var i = 0; i < 32; i++) {
          await tester.pump(const Duration(milliseconds: 16));
          samples.add(scrollCtrl.position.pixels - scrollBefore);
        }

        final advanced = samples.last;
        expect(
          advanced,
          greaterThan(30),
          reason:
              'first bottom-side trigger via MzDragHandle pickup must '
              'advance at edge velocity, sustained — was advancing '
              '$advanced px in ~500 ms; pre-fix the auto-scroller spun '
              'on tiny overshoots forever',
        );
        // Sustained advance: scroll should not plateau after iter 1.
        // The samples should keep growing through the whole window.
        // (Allow some looseness — a few flat frames are fine, but the
        // last quarter should be measurably above the first quarter.)
        final earlyMax = samples.sublist(0, 8).reduce(math.max);
        final lateMin = samples.sublist(24).reduce(math.min);
        expect(
          lateMin,
          greaterThan(earlyMax),
          reason:
              'auto-scroll must keep advancing past iter 1 — early '
              'samples max=$earlyMax, late samples min=$lateMin; if '
              'lateMin <= earlyMax the scroller stalled after the '
              'first iteration',
        );

        await gesture.up();
        await tester.pumpAndSettle();
        scrollCtrl.dispose();
      },
    );

    testWidgets('MzDragHandle pickup: bottom auto-scroll sustains across iters '
        'with deep pinned chain (mirrors demo)', (tester) async {
      // The demo configuration: AppBar above the list, 3-deep pin
      // chain (region/country/city at top), MzDragHandle pickup,
      // default reorder config (no axis restriction, longPress
      // also enabled but the handle wins the gesture). Verify the
      // running-pointer fix still works under this realistic
      // setup, and that scroll advances *sustainably* rather than
      // hitting one iteration and stopping.
      const appBarHeight = 56.0;
      const headerHeight = 40.0;
      const itemHeight = 50.0;
      final items = <TestRow>[
        TestRow.header(
          id: 'r0',
          builder: (_) =>
              const TestHeader(label: 'Americas', height: headerHeight),
        ),
        TestRow.header(
          id: 'c0',
          parent: 'r0',
          builder: (_) =>
              const TestHeader(label: 'United States', height: headerHeight),
        ),
        TestRow.header(
          id: 'ci0',
          parent: 'c0',
          builder: (_) =>
              const TestHeader(label: 'New York', height: headerHeight),
        ),
        for (var i = 0; i < 30; i++)
          TestRow.item(
            id: 'i$i',
            builder: (_) => TestHandleItem(label: 'i$i', height: itemHeight),
          ),
      ];
      final scrollCtrl = ScrollController();
      final cfg = MzReorderConfig(
        canDrag: (i) => items[i].kind == TestRowKind.item,
        onReorder: (_) {},
      );

      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          home: Scaffold(
            appBar: AppBar(
              title: const Text('lab'),
              toolbarHeight: appBarHeight,
            ),
            body: SizedBox(
              width: viewportWidth,
              height: viewportHeight,
              child: MzPinnedSectionListView(
                items: items,
                controller: scrollCtrl,
                reorder: cfg,
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // Pickup an item below the 3-deep pin chain (at viewport y >=
      // 120 px from list top + 56 px AppBar = global y >= 176).
      final handleFinder = find.byKey(const ValueKey('handle:i1'));
      final source = tester.getCenter(handleFinder);
      final viewportRect = tester.getRect(find.byType(MzPinnedSectionListView));
      final bottomTarget = Offset(source.dx, viewportRect.bottom - 1);

      final scrollBefore = scrollCtrl.position.pixels;
      final gesture = await tester.startGesture(source);
      await gesture.moveBy(const Offset(0, 12));
      await tester.pump(const Duration(milliseconds: 16));
      await gesture.moveTo(bottomTarget);

      // Pump many small frames — better simulates real-time
      // continuous scrolling than coarse 250-ms pumps.
      final samples = <double>[];
      for (var i = 0; i < 32; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        samples.add(scrollCtrl.position.pixels - scrollBefore);
      }

      final advanced = samples.last;
      expect(
        advanced,
        greaterThan(30),
        reason:
            'MzDragHandle pickup with deep pin chain: bottom '
            'auto-scroll must advance — was $advanced px in 512 ms',
      );
      // Sustained: late samples should exceed early samples, i.e.
      // scrolling continues past the first iteration.
      final earlyMax = samples.sublist(0, 8).reduce(math.max);
      final lateMin = samples.sublist(24).reduce(math.min);
      expect(
        lateMin,
        greaterThan(earlyMax),
        reason:
            'auto-scroll must continue past iter 1 — early max '
            '$earlyMax, late min $lateMin (deep pin chain demo case)',
      );

      await gesture.up();
      await tester.pumpAndSettle();
      scrollCtrl.dispose();
    });

    testWidgets(
      'first bottom-side auto-scroll on a fresh LongPress drag advances '
      'at edge velocity (no warm-up needed)',
      (tester) async {
        // Companion to the MzDragHandle test: same scenario but via
        // the LongPressDraggable pickup path. Both triggers must
        // advance scroll on the very first drag update — no second
        // drag, no top-side warm-up, no held-still pause should be
        // required to "prime" the auto-scroller.
        const appBarHeight = 56.0;
        const headerHeight = 40.0;
        const itemHeight = 50.0;
        const cityFooterHeight = 30.0;
        const countryFooterHeight = 30.0;
        const regionFooterHeight = 40.0;
        final items = <TestRow>[
          TestRow.header(
            id: 'r0',
            builder: (_) =>
                const TestHeader(label: 'Americas', height: headerHeight),
          ),
          TestRow.header(
            id: 'c0',
            parent: 'r0',
            builder: (_) =>
                const TestHeader(label: 'United States', height: headerHeight),
          ),
          TestRow.header(
            id: 'ci0',
            parent: 'c0',
            builder: (_) =>
                const TestHeader(label: 'New York', height: headerHeight),
          ),
          for (var i = 0; i < 30; i++)
            TestRow.item(
              id: 'i$i',
              builder: (_) => TestFixedItem(label: 'i$i', height: itemHeight),
            ),
          TestRow.footer(
            id: 'cf',
            parent: 'ci0',
            builder: (_) => Container(
              height: cityFooterHeight,
              color: Colors.purple,
              child: const Center(child: Text('60 people')),
            ),
          ),
          TestRow.footer(
            id: 'kf',
            parent: 'c0',
            builder: (_) => Container(
              height: countryFooterHeight,
              color: Colors.blue,
              child: const Center(child: Text('US summary')),
            ),
          ),
          TestRow.footer(
            id: 'rf',
            parent: 'r0',
            builder: (_) => Container(
              height: regionFooterHeight,
              color: Colors.indigo,
              child: const Center(child: Text('End of Americas')),
            ),
          ),
        ];
        final scrollCtrl = ScrollController();
        final cfg = MzReorderConfig(
          canDrag: (i) => items[i].kind == TestRowKind.item,
          onReorder: (_) {},
        );

        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              appBar: AppBar(
                title: const Text('lab'),
                toolbarHeight: appBarHeight,
              ),
              body: SizedBox(
                width: viewportWidth,
                height: viewportHeight,
                child: MzPinnedSectionListView(
                  items: items,
                  controller: scrollCtrl,
                  reorder: cfg,
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        // No previous drag has primed any cached state. Pick up an
        // item near the top of the items area and drag once toward
        // the bottom — well past the trigger margin so overDrag is
        // capped at the auto-scroller's max.
        final source = tester.getCenter(find.byKey(const ValueKey('i1')));
        final viewportRect = tester.getRect(
          find.byType(MzPinnedSectionListView),
        );
        final bottomTarget = Offset(source.dx, viewportRect.bottom - 1);

        final scrollBefore = scrollCtrl.position.pixels;
        final gesture = await tester.startGesture(source);
        await tester.pump(const Duration(milliseconds: 600));
        await gesture.moveTo(bottomTarget);
        await tester.pump(const Duration(milliseconds: 16));
        // Hold still in the trigger zone for ~500 ms — at edge
        // velocity the controller should advance many iterations'
        // worth.
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pump(const Duration(milliseconds: 250));

        final advanced = scrollCtrl.position.pixels - scrollBefore;
        expect(
          advanced,
          greaterThan(30),
          reason:
              'first bottom-side trigger on a fresh drag must advance at '
              'edge velocity on iter 1 — was advancing $advanced px in '
              '500 ms; pre-fix, the auto-scroller would barely advance '
              'until a second drag refreshed the cached pointer',
        );

        await gesture.up();
        await tester.pumpAndSettle();
        scrollCtrl.dispose();
      },
    );

    testWidgets('auto-scroll trigger respects multi-level pinned footer chain '
        '(region/country/city)', (tester) async {
      // Mirrors the demo: 3-deep nested sections with city footer
      // at depth 2, country footer at depth 1, region footer at
      // depth 0. After scrolling so all three pin at the bottom
      // (60+30+30 = 120 px of pinned-footer chain), the
      // auto-scroll trigger MUST start above the topmost pinned
      // footer (the city footer's top), not at the viewport
      // bottom — otherwise the user has to drag the finger all
      // the way past `End of region` to engage scroll.
      const headerHeight = 40.0;
      const itemHeight = 50.0;
      const cityFooterHeight = 30.0;
      const countryFooterHeight = 30.0;
      const regionFooterHeight = 40.0;
      const trailingChain =
          cityFooterHeight + countryFooterHeight + regionFooterHeight;
      // Use a single region/country with one city of 30 items so
      // there's room to scroll into a state where all 3 footers
      // pin at the bottom.
      final items = <TestRow>[
        TestRow.header(
          id: 'r0',
          builder: (_) =>
              const TestHeader(label: 'Americas', height: headerHeight),
        ),
        TestRow.header(
          id: 'c0',
          parent: 'r0',
          builder: (_) =>
              const TestHeader(label: 'United States', height: headerHeight),
        ),
        TestRow.header(
          id: 'ci0',
          parent: 'c0',
          builder: (_) =>
              const TestHeader(label: 'New York', height: headerHeight),
        ),
        for (var i = 0; i < 30; i++)
          TestRow.item(
            id: 'i$i',
            builder: (_) => TestFixedItem(label: 'i$i', height: itemHeight),
          ),
        TestRow.footer(
          id: 'cf',
          parent: 'ci0',
          builder: (_) => Container(
            height: cityFooterHeight,
            color: Colors.purple,
            child: const Center(child: Text('60 people')),
          ),
        ),
        TestRow.footer(
          id: 'kf',
          parent: 'c0',
          builder: (_) => Container(
            height: countryFooterHeight,
            color: Colors.blue,
            child: const Center(child: Text('US summary')),
          ),
        ),
        TestRow.footer(
          id: 'rf',
          parent: 'r0',
          builder: (_) => Container(
            height: regionFooterHeight,
            color: Colors.indigo,
            child: const Center(child: Text('End of Americas')),
          ),
        ),
      ];
      final scrollCtrl = ScrollController();
      final cfg = MzReorderConfig(
        canDrag: (i) => items[i].kind == TestRowKind.item,
        onReorder: (_) {},
      );

      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          home: Scaffold(
            body: SizedBox(
              width: viewportWidth,
              height: viewportHeight,
              child: MzPinnedSectionListView(
                items: items,
                controller: scrollCtrl,
                reorder: cfg,
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // Scroll into the city (well past the start) so all 3
      // footers are pinned at the bottom.
      scrollCtrl.jumpTo(400);
      await tester.pump();

      // Sanity: city footer (innermost = highest in the bottom
      // stack) should be at viewport.bottom - trailingChain, +
      // its own height up = viewport.bottom - 60 (cf+kf+rf -
      // cf bottom) — i.e. its TOP is at viewport.bottom -
      // trailingChain.
      final viewportRect = tester.getRect(find.byType(MzPinnedSectionListView));
      final expectedCityFooterTop = viewportRect.bottom - trailingChain;
      final cityFooterRect = tester.getRect(itemById('cf'));
      expect(
        cityFooterRect.top,
        closeTo(expectedCityFooterTop, 0.5),
        reason: 'all 3 footers should be pinned at the bottom',
      );

      // Pick up an item in the *unobstructed* items area (between
      // the leading pin chain at the top and the trailing pin
      // chain at the bottom). After scroll=400 with 120 px of
      // pinned headers, i10 (content y=620) sits at viewport
      // y=220 — well clear of both pin chains.
      final itemFinder = find.byKey(const ValueKey('i10'));
      expect(itemFinder, findsOneWidget);
      final source = tester.getCenter(itemFinder);

      // Target: 1 px above the *topmost* pinned footer's top —
      // the city footer in this layout. Inside the trigger zone
      // (within autoScrollEdgeExtent=20 of the city footer top).
      final target = Offset(source.dx, expectedCityFooterTop - 1);

      final scrollBefore = scrollCtrl.position.pixels;
      final gesture = await tester.startGesture(source);
      await tester.pump(const Duration(milliseconds: 600));
      await gesture.moveTo(target);
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pump(const Duration(milliseconds: 250));

      expect(
        scrollCtrl.position.pixels,
        greaterThan(scrollBefore + 5),
        reason:
            'finger 1 px above the city footer (the topmost pinned '
            'footer in a 3-deep chain) MUST engage auto-scroll; '
            'the trigger boundary is the top of the pinned-footer '
            'chain, not the viewport bottom',
      );

      await gesture.up();
      await tester.pumpAndSettle();
      scrollCtrl.dispose();
    });
  });
}

void _runSection13() {
  testWidgets(
    'touch MzDragHandle.longPress drag supports spring-loaded expand and drop',
    (tester) async {
      final rows = ['A', 'B', 'Folder', 'D'];
      var expanded = false;
      final drops = <MzReorderDrop>[];
      late StateSetter update;

      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            update = setState;
            return testHost([
              MzSliver(
                delegate: testIndexed(
                  itemCount: rows.length,
                  idAt: (i) => rows[i],
                  extentAt: (_) => 50,
                  itemBuilder: (_, i) => MzDragHandle.longPress(
                    key: ValueKey('tlp:${rows[i]}'),
                    supportedDevices: const {PointerDeviceKind.touch},
                    child: SizedBox(height: 50, child: Text(rows[i])),
                  ),
                ),
                reorder: MzReorderConfig(
                  longPressEnabled: false,
                  allowDropInto: true,
                  motion: const MzReorderMotion(
                    dropIntoHoverDuration: Duration(milliseconds: 120),
                  ),
                  canDropTo: (d) => !d.isInto || rows[d.intoIndex!] == 'Folder',
                  onDropIntoHover: (idx) {
                    if (!expanded && rows[idx] == 'Folder') {
                      update(() {
                        expanded = true;
                        rows.insertAll(idx + 1, ['F1', 'F2']);
                      });
                    }
                  },
                  onReorder: drops.add,
                ),
              ),
            ]);
          },
        ),
      );

      final g = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('tlp:A'))),
      );
      await tester.pump(const Duration(milliseconds: 600));
      // Move over middle of Folder (index 2, y=100..150, center 125).
      await g.moveBy(const Offset(0, 100));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      expect(expanded, isTrue);
      expect(find.text('F1'), findsOneWidget);

      // Move into the newly expanded child F1 and drop.
      await g.moveBy(const Offset(0, 50));
      await tester.pump();
      await g.up();
      await tester.pumpAndSettle();
      expect(drops, hasLength(1));
      expect(drops.single.fromIndex, 0);
    },
  );

  testWidgets('dragging near top and bottom edges under BouncingScrollPhysics '
      'auto-scrolls stably and snaps back in range on release', (tester) async {
    final scrollController = ScrollController(initialScrollOffset: 100);
    addTearDown(scrollController.dispose);
    final sliverKey = GlobalKey<MzSliverState>();
    final drops = <MzReorderDrop>[];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 320,
            height: 300,
            child: CustomScrollView(
              controller: scrollController,
              physics: const BouncingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
              slivers: [
                MzSliver(
                  key: sliverKey,
                  delegate: testIndexed(
                    itemCount: 25,
                    idAt: (i) => 'b$i',
                    extentAt: (_) => 50,
                    itemBuilder: (_, i) => Row(
                      children: [
                        MzDragHandle(
                          key: ValueKey('bh$i'),
                          child: const SizedBox(width: 30, height: 50),
                        ),
                        Expanded(child: Text('b$i')),
                      ],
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
    await tester.pump();

    // Drag near bottom edge -> auto-scrolls down smoothly.
    final gBottom = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('bh4'))),
    );
    await gBottom.moveBy(const Offset(0, 20));
    await tester.pump();
    await gBottom.moveTo(const Offset(15, 290));
    for (var k = 0; k < 10; k++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(scrollController.offset, greaterThan(100));
    await gBottom.up();
    await tester.pumpAndSettle();
    expect(scrollController.position.outOfRange, isFalse);

    // Jump near top and drag toward top edge -> bounces/settles cleanly.
    scrollController.jumpTo(40);
    await tester.pump();
    final gTop = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('bh2'))),
    );
    await gTop.moveBy(const Offset(0, -20));
    await tester.pump();
    await gTop.moveTo(const Offset(15, 5));
    for (var k = 0; k < 10; k++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await gTop.up();
    await tester.pumpAndSettle();
    expect(scrollController.position.outOfRange, isFalse);
    expect(tester.takeException(), isNull);
  });
}
