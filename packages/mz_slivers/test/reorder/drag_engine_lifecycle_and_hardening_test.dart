// Consolidated reorder tests: drag_engine_lifecycle_and_hardening_test.dart.

// ignore_for_file: public_member_api_docs

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';
import 'package:mz_slivers/src/render/render_parent_data.dart';
import 'package:mz_slivers/src/reorder/drag_engine.dart';
import 'package:mz_slivers/src/reorder/paint_state.dart';
import 'package:mz_slivers/src/reorder/reorderable_item.dart';

import '../support/item_moves.dart';
import '../support/test_host.dart';
import '../support/test_rows.dart';

void main() {
  group('lifecycle cancellation', _runSection0);
  group('cancel during build', _runSection1);
  group('escape cancel', _runSection2);
  group('recognizer disposal', _runSection3);
  group('drag regressions', _runSection4);
  group('Phase 2 hardening', _runSection5);
  group('drag engine coverage edge cases', _runSection6);
  group('drag engine layout switch, auto-scroll & masonry edges', _runSection7);
}

// ---- lifecycle cancellation ----

const _extent = 50.0;
const _ids = ['a', 'b', 'c', 'd', 'e', 'f'];

MzSliverChildDelegate _s0Data(List<String> ids, {Axis axis = Axis.vertical}) =>
    testIndexed(
      itemCount: ids.length,
      idAt: (i) => ids[i],
      extentAt: (_) => _extent,
      itemBuilder: (_, i) => axis == Axis.vertical
          ? SizedBox(height: _extent, child: Text(ids[i]))
          : SizedBox(width: _extent, child: Text(ids[i])),
      dataVersion: Object(),
    );

Widget _app(Widget sliver, {Axis axis = Axis.vertical, Key? scrollKey}) =>
    MaterialApp(
      home: CustomScrollView(
        key: scrollKey,
        scrollDirection: axis,
        slivers: [sliver],
      ),
    );

/// Records every lifecycle callback of a [MzReorderConfig].
class _S0Log {
  final starts = <int>[];
  final ends = <int>[];
  final reorders = <(int, int)>[];
  final intos = <(int, int)>[];
  final announcements = <MzReorderSemanticEvent>[];

  MzReorderConfig config({
    bool displaceDuringDrag = true,
    MzDragSourceMode dragSourceMode = MzDragSourceMode.hidden,
    bool dropInto = false,
  }) => MzReorderConfig(
    motion: MzReorderMotion(displaceDuringDrag: displaceDuringDrag),
    dragSourceMode: dragSourceMode,
    onReorder: dropInto
        ? (drop) => drop.intoIndex == null
              ? reorders.add((drop.fromIndex, drop.toIndex))
              : intos.add((drop.fromIndex, drop.intoIndex!))
        : itemMoves((from, to) => reorders.add((from, to))),
    allowDropInto: dropInto,
    onReorderStart: starts.add,
    onReorderEnd: (end) => ends.add(end.fromIndex),
    semanticAnnouncementBuilder: (event, _, _) {
      announcements.add(event);
      return null;
    },
  );
}

/// Long-presses [label] and nudges the pointer so the drag commits.
Future<TestGesture> _s0PickUp(
  WidgetTester tester,
  String label, {
  Axis axis = Axis.vertical,
}) async {
  final gesture = await tester.startGesture(tester.getCenter(find.text(label)));
  await tester.pump(const Duration(milliseconds: 600));
  await gesture.moveBy(
    axis == Axis.vertical ? const Offset(0, 4) : const Offset(4, 0),
  );
  await tester.pump(const Duration(milliseconds: 16));
  return gesture;
}

/// Moves the pointer by [delta] and lets the gap animation settle.
Future<void> _moveAndSettle(
  WidgetTester tester,
  TestGesture gesture,
  Offset delta,
) async {
  await gesture.moveBy(delta);
  await tester.pump(const Duration(milliseconds: 16));
  await tester.pump(const Duration(milliseconds: 300));
}

Finder _item(String id) => find.ancestor(
  of: find.byKey(ValueKey<String>(id)),
  matching: find.byType(MzReorderableItem),
);

void _runSection0() {
  group('config and ticker swaps', () {
    testWidgets('turning displaceDuringDrag off mid-drag resets displaced '
        'items; turning it back on re-applies the gap', (tester) async {
      final log = _S0Log();
      final controller = GlobalKey<MzSliverState>();
      final data = _s0Data(_ids);
      var displace = true;
      late StateSetter setHost;
      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            setHost = setState;
            return _app(
              MzSliver(
                delegate: data,
                reorder: log.config(displaceDuringDrag: displace),
                key: controller,
              ),
            );
          },
        ),
      );
      final naturalB = tester.getTopLeft(find.text('b'));
      final gesture = await _s0PickUp(tester, 'a');
      // Proxy top 110 px: the gap opens after 'b', which shifts up.
      await _moveAndSettle(tester, gesture, const Offset(0, 106));
      expect(controller.currentState!.insertIndex, 2);
      expect(tester.getTopLeft(find.text('b')), naturalB - const Offset(0, 50));

      setHost(() => displace = false);
      await tester.pump();
      expect(controller.currentState!.isDragging, isTrue);
      expect(
        controller.currentState!.reorderConfig!.motion.displaceDuringDrag,
        isFalse,
      );
      expect(tester.getTopLeft(find.text('b')), naturalB);

      setHost(() => displace = true);
      await tester.pump();
      expect(controller.currentState!.isDragging, isTrue);
      expect(tester.getTopLeft(find.text('b')), naturalB - const Offset(0, 50));

      await gesture.up();
      await tester.pumpAndSettle();
      expect(log.reorders, [(0, 1)]);
      expect(tester.takeException(), isNull);
    });
  });

  group('drag cancellation', () {
    testWidgets('a pointer cancel ends the drag without reordering', (
      tester,
    ) async {
      final log = _S0Log();
      final controller = GlobalKey<MzSliverState>();
      await tester.pumpWidget(
        _app(
          MzSliver(
            delegate: _s0Data(_ids),
            reorder: log.config(dragSourceMode: MzDragSourceMode.original),
            key: controller,
          ),
        ),
      );
      final gesture = await _s0PickUp(tester, 'b');
      await _moveAndSettle(tester, gesture, const Offset(0, 100));
      expect(controller.currentState!.insertIndex, isNot(1));
      // Source and proxy both show 'b' in original mode.
      expect(find.text('b'), findsNWidgets(2));

      await gesture.cancel();
      await tester.pumpAndSettle();
      expect(controller.currentState!.isDragging, isFalse);
      expect(controller.currentState!.insertIndex, isNull);
      expect(find.text('b'), findsOneWidget);
      expect(log.starts, [1]);
      expect(log.ends, [1]);
      expect(log.reorders, isEmpty);
      expect(log.announcements, [
        MzReorderSemanticEvent.pickup,
        MzReorderSemanticEvent.cancel,
      ]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('changing item ids at the same count mid-drag follows the '
        'dragged row by its key', (tester) async {
      final log = _S0Log();
      final controller = GlobalKey<MzSliverState>();
      var ids = _ids;
      late StateSetter setHost;
      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            setHost = setState;
            return _app(
              MzSliver(
                delegate: _s0Data(ids),
                reorder: log.config(),
                key: controller,
              ),
            );
          },
        ),
      );
      final gesture = await _s0PickUp(tester, 'b');
      await _moveAndSettle(tester, gesture, const Offset(0, 106));
      expect(controller.currentState!.insertIndex, 3);

      // b moves up a row and c down past d: b is found by its key, and the
      // gap stays after c.
      setHost(() => ids = const ['b', 'a', 'd', 'c', 'e', 'f']);
      await tester.pump();
      expect(controller.currentState!.isDragging, isTrue);
      expect(controller.currentState!.sourceIndex, 0);
      expect(controller.currentState!.insertIndex, 4);

      await gesture.up();
      await tester.pumpAndSettle();
      expect(log.reorders, [(0, 3)]);
      expect(log.ends, [0]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('rows that come mid-drag (a page) keep the drag', (
      tester,
    ) async {
      final log = _S0Log();
      final controller = GlobalKey<MzSliverState>();
      var ids = _ids;
      late StateSetter setHost;
      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            setHost = setState;
            return _app(
              MzSliver(
                delegate: _s0Data(ids),
                reorder: log.config(),
                key: controller,
              ),
            );
          },
        ),
      );
      final gesture = await _s0PickUp(tester, 'a');
      await _moveAndSettle(tester, gesture, const Offset(0, 106));
      expect(controller.currentState!.insertIndex, 2);

      setHost(() => ids = [..._ids, 'g', 'h']);
      await tester.pump();
      expect(controller.currentState!.isDragging, isTrue);
      expect(controller.currentState!.insertIndex, 2);

      await gesture.up();
      await tester.pumpAndSettle();
      expect(log.reorders, [(0, 1)]);
      expect(log.ends, [0]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the dragged row gone at the same count mid-drag cancels on '
        'the next pointer move', (tester) async {
      final log = _S0Log();
      final controller = GlobalKey<MzSliverState>();
      var ids = _ids;
      late StateSetter setHost;
      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            setHost = setState;
            return _app(
              MzSliver(
                delegate: _s0Data(ids),
                reorder: log.config(),
                key: controller,
              ),
            );
          },
        ),
      );
      final gesture = await _s0PickUp(tester, 'a');
      await _moveAndSettle(tester, gesture, const Offset(0, 50));

      setHost(() => ids = const ['z', 'b', 'c', 'd', 'e', 'f']);
      await tester.pump();
      await gesture.moveBy(const Offset(0, 10));
      await tester.pump();
      expect(controller.currentState!.isDragging, isFalse);
      expect(log.ends, [0]);

      await gesture.up();
      await tester.pumpAndSettle();
      expect(log.reorders, isEmpty);
      expect(tester.takeException(), isNull);
    });

    for (final fresh in [false, true]) {
      testWidgets('rebuilding with the same item ids mid-drag keeps the drag '
          '(${fresh ? 'a fresh compile' : 'the same data'})', (tester) async {
        final log = _S0Log();
        final controller = GlobalKey<MzSliverState>();
        late StateSetter setHost;
        final data = _s0Data(_ids);
        await tester.pumpWidget(
          StatefulBuilder(
            builder: (context, setState) {
              setHost = setState;
              // A fresh delegate compiles a new index every build: the drag
              // finds its rows in it by their keys.
              return _app(
                MzSliver(
                  delegate: fresh ? _s0Data(List.of(_ids)) : data,
                  reorder: log.config(),
                  key: controller,
                ),
              );
            },
          ),
        );
        final gesture = await _s0PickUp(tester, 'a');
        await _moveAndSettle(tester, gesture, const Offset(0, 106));
        expect(controller.currentState!.insertIndex, 2);

        setHost(() {});
        await tester.pump();
        await _moveAndSettle(tester, gesture, const Offset(0, 50));
        expect(controller.currentState!.isDragging, isTrue);
        expect(controller.currentState!.insertIndex, 3);

        setHost(() {});
        await tester.pump();
        await gesture.up();
        await tester.pumpAndSettle();
        expect(log.reorders, [(0, 2)]);
        expect(log.ends, [0]);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('the dragged row gone while the drop slides home moves '
        'nothing', (tester) async {
      final log = _S0Log();
      final controller = GlobalKey<MzSliverState>();
      var ids = _ids;
      late StateSetter setHost;
      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            setHost = setState;
            return _app(
              MzSliver(
                delegate: _s0Data(ids),
                reorder: log.config(),
                key: controller,
              ),
            );
          },
        ),
      );
      final gesture = await _s0PickUp(tester, 'a');
      await _moveAndSettle(tester, gesture, const Offset(0, 106));
      await gesture.up();
      await tester.pump();
      setHost(() => ids = const ['z', 'b', 'c', 'd', 'e', 'f']);
      await tester.pumpAndSettle();
      expect(log.reorders, isEmpty);
      expect(log.ends, [0]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('rows that move while the drop slides home are followed', (
      tester,
    ) async {
      final log = _S0Log();
      final controller = GlobalKey<MzSliverState>();
      var ids = _ids;
      late StateSetter setHost;
      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            setHost = setState;
            return _app(
              MzSliver(
                delegate: _s0Data(ids),
                reorder: log.config(),
                key: controller,
              ),
            );
          },
        ),
      );
      // a goes after b: the gap before c.
      final gesture = await _s0PickUp(tester, 'a');
      await _moveAndSettle(tester, gesture, const Offset(0, 106));
      expect(controller.currentState!.insertIndex, 2);
      await gesture.up();
      await tester.pump();
      // f comes to the top as the drop slides: a still lands after b.
      setHost(() => ids = const ['f', 'a', 'b', 'c', 'd', 'e']);
      await tester.pumpAndSettle();
      expect(log.reorders, [(1, 2)]);
      expect(log.ends, [1]);
      expect(tester.takeException(), isNull);
    });

    Future<void> removeMidDrag(
      WidgetTester tester,
      MzDragSourceMode mode,
    ) async {
      final log = _S0Log();
      await tester.pumpWidget(
        _app(
          MzSliver(
            delegate: _s0Data(_ids),
            reorder: log.config(dragSourceMode: mode),
          ),
        ),
      );
      final gesture = await _s0PickUp(tester, 'b');
      await _moveAndSettle(tester, gesture, const Offset(0, 100));

      await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
      expect(tester.takeException(), isNull);
      // The overlay drops the entry on the next frame.
      await tester.pump();
      expect(find.text('b'), findsNothing, reason: 'proxy removed');
      // Ended by the list's removal: reported to no one.
      expect(log.ends, isEmpty);
      expect(log.reorders, isEmpty);

      await gesture.up();
      await tester.pumpAndSettle();
      expect(log.ends, isEmpty);
      expect(tester.takeException(), isNull);
    }

    testWidgets(
      'removing the list mid-drag cancels the drag cleanly (original source)',
      (tester) => removeMidDrag(tester, MzDragSourceMode.original),
    );

    group('hidden source', () {
      testWidgets(
        'removing the list mid-drag cancels the drag cleanly',
        (tester) => removeMidDrag(tester, MzDragSourceMode.hidden),
      );
    });

    for (final mode in [MzDragSourceMode.original, MzDragSourceMode.hidden]) {
      testWidgets('reparenting the sliver mid-drag cancels via the renderer '
          'detach hook; the reattached list drags again (${mode.name})', (
        tester,
      ) async {
        final log = _S0Log();
        final controller = GlobalKey<MzSliverState>();
        final data = _s0Data(_ids);
        Widget host(int generation) => _app(
          MzSliver(
            key: controller,
            delegate: data,
            reorder: log.config(dragSourceMode: mode),
          ),
          scrollKey: ValueKey(generation),
        );
        await tester.pumpWidget(host(0));
        final gesture = await _s0PickUp(tester, 'b');
        await _moveAndSettle(tester, gesture, const Offset(0, 100));
        // Both modes keep the source row mounted (preserving State) plus the
        // floating proxy in the overlay.
        expect(find.text('b'), findsNWidgets(2));

        // Same State, new scroll view: only the renderer detaches.
        await tester.pumpWidget(host(1));
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(controller.currentState!.isDragging, isFalse);
        expect(controller.currentState?.mounted ?? false, isTrue);
        expect(find.text('b'), findsOneWidget, reason: 'proxy removed');
        // Ended by the renderer's detach: reported to no one.
        expect(log.ends, isEmpty);
        expect(log.reorders, isEmpty);
        await gesture.up();
        await tester.pumpAndSettle();

        final next = await _s0PickUp(tester, 'a');
        await _moveAndSettle(tester, next, const Offset(0, 106));
        await next.up();
        await tester.pumpAndSettle();
        expect(log.reorders, [(0, 1)]);
        expect(log.ends, [0]);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('pickup and unmount races', () {
    testWidgets('a pickup abandoned before the long-press delay is replaced '
        'by the next pointer', (tester) async {
      final log = _S0Log();
      final controller = GlobalKey<MzSliverState>();
      await tester.pumpWidget(
        _app(
          MzSliver(
            delegate: _s0Data(_ids),
            reorder: log.config(),
            key: controller,
          ),
        ),
      );
      // A short press on 'a' registers a pending pickup that never starts.
      final tap = await tester.startGesture(tester.getCenter(find.text('a')));
      await tester.pump(const Duration(milliseconds: 100));
      await tap.up();
      await tester.pump(const Duration(milliseconds: 600));
      expect(controller.currentState!.isDragging, isFalse);

      final gesture = await _s0PickUp(tester, 'c');
      expect(controller.currentState!.isDragging, isTrue);
      expect(controller.currentState!.sourceIndex, 2);
      await _moveAndSettle(tester, gesture, const Offset(0, 100));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(log.starts, [2]);
      expect(log.ends, [2]);
      expect(log.reorders, [(2, 3)]);

      // The replaced pickup left nothing behind: 'a' still picks up.
      final again = await _s0PickUp(tester, 'a');
      expect(controller.currentState!.sourceIndex, 0);
      await again.up();
      await tester.pumpAndSettle();
      expect(log.starts, [2, 0]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the source scrolling out of view keeps the drag alive', (
      tester,
    ) async {
      final log = _S0Log();
      final controller = GlobalKey<MzSliverState>();
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      final ids = [for (var i = 0; i < 60; i++) 'i$i'];
      await tester.pumpWidget(
        MaterialApp(
          home: CustomScrollView(
            controller: scroll,
            slivers: [
              MzSliver(
                delegate: _s0Data(ids),
                reorder: log.config(displaceDuringDrag: false),
                key: controller,
              ),
            ],
          ),
        ),
      );
      final gesture = await _s0PickUp(tester, 'i0');
      await _moveAndSettle(tester, gesture, const Offset(0, 100));

      scroll.jumpTo(1000);
      await tester.pump();
      expect(_item('i0'), findsNothing, reason: 'source item unmounted');
      expect(controller.currentState!.isDragging, isTrue);
      expect(controller.currentState!.sourceIndex, 0);

      await _moveAndSettle(tester, gesture, const Offset(0, 4));
      // The proxy (108..158 px) starts in i22's top half (100..150 px at
      // offset 1000), so the gap opens before i22.
      expect(controller.currentState!.insertIndex, 22);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(log.reorders, [(0, 21)]);
      expect(log.ends, [0]);
      expect(tester.takeException(), isNull);
    });
  });

  group('semantics actions', () {
    const loc = DefaultWidgetsLocalizations();

    List<String> actionLabels(WidgetTester tester, String id) {
      final ids =
          tester
              .getSemantics(_item(id))
              .getSemanticsData()
              .customSemanticsActionIds ??
          const <int>[];
      return [for (final i in ids) CustomSemanticsAction.getAction(i)!.label!];
    }

    void perform(WidgetTester tester, String id, String label) {
      final node = tester.getSemantics(_item(id));
      node.owner!.performAction(
        node.id,
        SemanticsAction.customAction,
        CustomSemanticsAction.getIdentifier(
          CustomSemanticsAction(label: label),
        ),
      );
    }

    Future<void> expectMoveActions(WidgetTester tester, _S0Log log) async {
      expect(
        actionLabels(tester, 'c'),
        unorderedEquals([
          loc.reorderItemUp,
          loc.reorderItemToStart,
          loc.reorderItemDown,
          loc.reorderItemToEnd,
        ]),
      );
      expect(
        actionLabels(tester, 'a'),
        unorderedEquals([loc.reorderItemDown, loc.reorderItemToEnd]),
      );
      expect(
        actionLabels(tester, 'e'),
        unorderedEquals([loc.reorderItemUp, loc.reorderItemToStart]),
      );

      perform(tester, 'c', loc.reorderItemUp);
      perform(tester, 'c', loc.reorderItemToStart);
      perform(tester, 'c', loc.reorderItemDown);
      perform(tester, 'c', loc.reorderItemToEnd);
      expect(log.reorders, [(2, 1), (2, 0), (2, 3), (2, 4)]);
      expect(log.starts, [2, 2, 2, 2]);
      expect(log.ends, [2, 2, 2, 2]);
    }

    Widget host(_S0Log log) => _app(
      MzSliver(delegate: _s0Data(_ids.sublist(0, 5)), reorder: log.config()),
    );

    testWidgets('move up / down / to start / to end reorder with the right '
        'indices once every item has rebuilt', (tester) async {
      final handle = tester.ensureSemantics();
      try {
        final log = _S0Log();
        await tester.pumpWidget(host(log));
        // New data (and dataVersion) rebuilds every mounted item, so each
        // one reads the draggable bounds of the full registry.
        await tester.pumpWidget(host(log));
        await expectMoveActions(tester, log);
      } finally {
        handle.dispose();
      }
    });

    group('first build', () {
      testWidgets('every item offers the move actions of its position', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        try {
          final log = _S0Log();
          await tester.pumpWidget(host(log));
          await expectMoveActions(tester, log);
        } finally {
          handle.dispose();
        }
      });
    });
  });

  group('horizontal axis', () {
    Widget host(
      _S0Log log,
      GlobalKey<MzSliverState> controller, {
      bool into = false,
    }) => _app(
      MzSliver(
        delegate: _s0Data(_ids, axis: Axis.horizontal),
        reorder: log.config(dropInto: into),
        key: controller,
      ),
      axis: Axis.horizontal,
    );

    testWidgets('a horizontal drag follows the x axis and reorders', (
      tester,
    ) async {
      final log = _S0Log();
      final controller = GlobalKey<MzSliverState>();
      await tester.pumpWidget(host(log, controller));
      final gesture = await _s0PickUp(tester, 'a', axis: Axis.horizontal);
      expect(controller.currentState!.scrollDirection, Axis.horizontal);
      final origin = controller.currentState!.proxyOrigin!;
      // The cross-axis component is dropped.
      await _moveAndSettle(tester, gesture, const Offset(156, 40));
      expect(
        controller.currentState!.proxyOrigin,
        origin + const Offset(156, 0),
      );
      expect(controller.currentState!.insertIndex, 3);
      expect(tester.getTopLeft(find.text('b')).dx, 0);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(log.reorders, [(0, 2)]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('dropping on the middle of an item drops into it', (
      tester,
    ) async {
      final log = _S0Log();
      final controller = GlobalKey<MzSliverState>();
      await tester.pumpWidget(host(log, controller, into: true));
      final gesture = await _s0PickUp(tester, 'b', axis: Axis.horizontal);
      // Pointer from b's centre to d's centre.
      await _moveAndSettle(tester, gesture, const Offset(96, 0));
      expect(
        controller.currentState!.currentTarget,
        const MzReorderTarget(targetIndex: 3, edge: MzDropEdge.onto),
      );
      await gesture.up();
      await tester.pumpAndSettle();
      expect(log.intos, [(1, 3)]);
      expect(log.reorders, isEmpty);
    });
  });

  testWidgets('turning reorder off mid-drag (own controller) ends the drag '
      'once and moves nothing', (tester) async {
    const ids = ['a', 'b', 'c', 'd', 'e', 'f'];
    final ends = <int>[];
    final reorders = <(int, int)>[];
    var on = true;
    late StateSetter setHost;
    final data = testIndexed(
      itemCount: ids.length,
      idAt: (i) => ids[i],
      extentAt: (_) => 50,
      itemBuilder: (_, i) => SizedBox(height: 50, child: Text(ids[i])),
    );
    final config = MzReorderConfig(
      onReorder: itemMoves((f, t) => reorders.add((f, t))),
      onReorderEnd: (end) => ends.add(end.fromIndex),
    );
    await tester.pumpWidget(
      StatefulBuilder(
        builder: (context, setState) {
          setHost = setState;
          return MaterialApp(
            home: CustomScrollView(
              slivers: [MzSliver(delegate: data, reorder: on ? config : null)],
            ),
          );
        },
      ),
    );
    final gesture = await tester.startGesture(tester.getCenter(find.text('b')));
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.moveBy(const Offset(0, 4));
    await tester.pump(const Duration(milliseconds: 16));
    await gesture.moveBy(const Offset(0, 60));
    await tester.pump(const Duration(milliseconds: 116));
    setHost(() => on = false);
    await tester.pump();
    expect(tester.takeException(), isNull);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(reorders, isEmpty);
    // Ended by the configuration: reported to no one.
    expect(ends, isEmpty);
    // The proxy is gone; the row shows once.
    expect(find.text('b'), findsOneWidget);
  });
}

// ---- cancel during build ----

class _Host extends StatefulWidget {
  const _Host({required this.ends});
  final List<int> ends;
  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  bool reorder = true;
  bool showList = true;
  String status = 'idle';

  void update(VoidCallback change) => setState(change);

  @override
  Widget build(BuildContext context) => MaterialApp(
    home: Column(
      children: [
        Text(status),
        Expanded(
          child: CustomScrollView(
            slivers: [
              if (showList)
                MzSliver(
                  delegate: testIndexed(
                    itemCount: 6,
                    idAt: (i) => 'r$i',
                    extentAt: (_) => 50,
                    itemBuilder: (_, i) =>
                        SizedBox(height: 50, child: Text('r$i')),
                  ),
                  reorder: reorder
                      ? MzReorderConfig(
                          onReorder: (_) {},
                          // Like the gallery's event log: setState in the
                          // callback.
                          onReorderEnd: (end) {
                            widget.ends.add(end.fromIndex);
                            setState(() => status = 'ended ${end.fromIndex}');
                          },
                        )
                      : null,
                ),
            ],
          ),
        ),
      ],
    ),
  );
}

Future<TestGesture> _drag(WidgetTester tester) async {
  final gesture = await tester.startGesture(tester.getCenter(find.text('r1')));
  await tester.pump(const Duration(milliseconds: 600));
  await gesture.moveBy(const Offset(0, 80));
  await tester.pump();
  return gesture;
}

void _runSection1() {
  final changes = <String, void Function(_HostState)>{
    'turning reorder off': (s) => s.reorder = false,
    'removing the list': (s) => s.showList = false,
  };
  for (final MapEntry(key: name, value: change) in changes.entries) {
    testWidgets('$name mid-drag ends the drag and reports nothing', (
      tester,
    ) async {
      final ends = <int>[];
      await tester.pumpWidget(_Host(ends: ends));
      final gesture = await _drag(tester);
      final state = tester.state<_HostState>(find.byType(_Host));
      state.update(() => change(state));
      await tester.pump();
      expect(tester.takeException(), isNull);
      await tester.pump();
      expect(ends, isEmpty);
      expect(find.text('idle'), findsOneWidget);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(ends, isEmpty);
    });
  }

  testWidgets('a drag new data cancels shows its row again in that frame', (
    tester,
  ) async {
    await tester.pumpWidget(const _CountHost());
    final gesture = await _drag(tester);
    // The hidden source stays mounted (preserving State) while hidden at the
    // renderer level during the drag.
    final renderSliver = tester.renderObject<RenderMzSliver>(
      find.byType(MzSliver),
    );
    expect(renderSliver.paintsChild(renderSliver.itemChildren[1]!), isFalse);
    final state = tester.state<_CountHostState>(find.byType(_CountHost));
    // Rows of other keys, one more: the drag's rows are gone, and their
    // indices name none of the new rows.
    state.update(() {
      state
        ..count = 7
        ..prefix = 'n';
    });
    await tester.pump();
    expect(renderSliver.paintsChild(renderSliver.itemChildren[1]!), isTrue);
    expect(
      find.descendant(
        of: find.byType(CustomScrollView),
        matching: find.text('r1'),
      ),
      findsOneWidget,
    );
    var rebuilds = 0;
    debugOnRebuildDirtyWidget = (element, _) {
      if (element.widget is MzReorderableItem) rebuilds++;
    };
    addTearDown(() => debugOnRebuildDirtyWidget = null);
    await tester.pump();
    debugOnRebuildDirtyWidget = null;
    // No row was left to rebuild after the frame.
    expect(rebuilds, 0);
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('turning reorder off mid-drag tells no drag callback; the '
      'list reads the drag as it builds', (tester) async {
    final controller = GlobalKey<MzSliverState>();
    var told = 0;
    await tester.pumpWidget(
      _ListenerHost(controller: controller, onChange: () => told++),
    );
    final gesture = await _drag(tester);
    expect(find.text('dragging: true'), findsOneWidget);
    told = 0;
    final state = tester.state<_ListenerHostState>(find.byType(_ListenerHost));
    state.update(() => state.reorder = false);
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(controller.currentState!.isDragging, isFalse);
    await tester.pump();
    expect(told, 0);
    // The next build reads it.
    state.update(() {});
    await tester.pump();
    expect(find.text('dragging: false'), findsOneWidget);
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('cancelReorder from an event reports and tells at once', (
    tester,
  ) async {
    final controller = GlobalKey<MzSliverState>();
    final ends = <int>[];
    await tester.pumpWidget(
      MaterialApp(
        home: CustomScrollView(
          slivers: [
            MzSliver(
              delegate: testIndexed(
                itemCount: 6,
                idAt: (i) => 'r$i',
                extentAt: (_) => 50,
                itemBuilder: (_, i) => SizedBox(height: 50, child: Text('r$i')),
              ),
              reorder: MzReorderConfig(
                onReorder: (_) {},
                onReorderEnd: (end) => ends.add(end.fromIndex),
              ),
              key: controller,
            ),
          ],
        ),
      ),
    );
    final gesture = await _drag(tester);
    controller.currentState!.cancelReorder();
    expect(ends, [1]);
    await tester.pump();
    // The source shows its row again.
    expect(find.text('r1'), findsOneWidget);
    await gesture.up();
    await tester.pumpAndSettle();
  });
}

/// A list whose row count can change mid-drag.
class _CountHost extends StatefulWidget {
  const _CountHost();
  @override
  State<_CountHost> createState() => _CountHostState();
}

class _CountHostState extends State<_CountHost> {
  int count = 6;
  String prefix = 'r';

  void update(VoidCallback change) => setState(change);

  @override
  Widget build(BuildContext context) => MaterialApp(
    home: CustomScrollView(
      slivers: [
        MzSliver(
          delegate: testIndexed(
            itemCount: count,
            idAt: (i) => '$prefix$i',
            extentAt: (_) => 50,
            itemBuilder: (_, i) => SizedBox(height: 50, child: Text('r$i')),
            revisionAt: (_) => 0,
            dataVersion: (count, prefix),
          ),
          reorder: MzReorderConfig(onReorder: (_) {}),
        ),
      ],
    ),
  );
}

/// A list keyed [controller] beside a text that reads its drag as it
/// builds, rebuilt by each drag callback (start, update, end), which
/// [onChange] hears.
class _ListenerHost extends StatefulWidget {
  const _ListenerHost({required this.controller, required this.onChange});
  final GlobalKey<MzSliverState> controller;
  final VoidCallback onChange;
  @override
  State<_ListenerHost> createState() => _ListenerHostState();
}

class _ListenerHostState extends State<_ListenerHost> {
  bool reorder = true;

  void update(VoidCallback change) => setState(change);

  /// A drag callback: tells [_ListenerHost.onChange] and rebuilds the text.
  void _changed() {
    widget.onChange();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    home: Column(
      children: [
        Text('dragging: ${widget.controller.currentState?.isDragging}'),
        Expanded(
          child: CustomScrollView(
            slivers: [
              MzSliver(
                delegate: testIndexed(
                  itemCount: 6,
                  idAt: (i) => 'r$i',
                  extentAt: (_) => 50,
                  itemBuilder: (_, i) =>
                      SizedBox(height: 50, child: Text('r$i')),
                ),
                reorder: reorder
                    ? MzReorderConfig(
                        onReorder: (_) {},
                        onReorderStart: (_) => _changed(),
                        onReorderUpdate: (_) => _changed(),
                        onReorderEnd: (_) => _changed(),
                      )
                    : null,
                key: widget.controller,
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

// ---- escape cancel (from drag_engine_escape_cancel_test.dart) ----

class _S2Log {
  final reorders = <(int, int)>[];
  final ends = <int>[];
  final events = <MzReorderSemanticEvent>[];
}

Widget _s2Host(
  _S2Log log, {
  MzSliverLayout layout = const MzListLayout(),
  GlobalKey<MzSliverState>? controller,
  int count = 8,
  Widget Function(Widget list)? wrap,
}) {
  final list = _s2List(
    log,
    layout: layout,
    controller: controller,
    count: count,
  );
  return MaterialApp(home: wrap?.call(list) ?? list);
}

Widget _s2List(
  _S2Log log, {
  MzSliverLayout layout = const MzListLayout(),
  GlobalKey<MzSliverState>? controller,
  int count = 8,
}) => CustomScrollView(
  slivers: [
    MzSliver(
      layout: layout,
      delegate: testIndexed(
        itemCount: count,
        idAt: (i) => 'i$i',
        extentAt: (_) => 50,
        itemBuilder: (_, i) => SizedBox(height: 50, child: Text('i$i')),
      ),
      reorder: MzReorderConfig(
        onReorder: itemMoves((from, to) => log.reorders.add((from, to))),
        onReorderEnd: (end) => log.ends.add(end.fromIndex),
        semanticAnnouncementBuilder: (event, _, _) {
          log.events.add(event);
          return null;
        },
      ),
      key: controller,
    ),
  ],
);

Future<TestGesture> _s2PickUp(WidgetTester tester, String label) async {
  final gesture = await tester.startGesture(tester.getCenter(find.text(label)));
  await tester.pump(const Duration(milliseconds: 600));
  return gesture;
}

/// The text of [label] in the list itself, not in the drag proxy.
Finder _inList(String label) => find
    .descendant(of: find.byType(CustomScrollView), matching: find.text(label))
    .first;

void _runSection2() {
  testWidgets('Escape that ends a drag does not reach the focused widget, also '
      'when nothing is animated', (tester) async {
    for (final animates in [true, false]) {
      final controller = GlobalKey<MzSliverState>();
      var heard = 0;
      await tester.pumpWidget(
        _s2Host(
          _S2Log(),
          controller: controller,
          wrap: (list) => MediaQuery(
            data: MediaQueryData(disableAnimations: !animates),
            child: Focus(
              autofocus: true,
              onKeyEvent: (_, event) {
                if (event is KeyDownEvent) heard++;
                return KeyEventResult.ignored;
              },
              child: list,
            ),
          ),
        ),
      );
      await tester.pump();
      final gesture = await _s2PickUp(tester, 'i1');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(controller.currentState!.isDragging, isFalse);
      expect(heard, 0, reason: 'animates: $animates');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      expect(heard, 1, reason: 'animates: $animates');
      await gesture.up();
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('Escape held down ends a drag and closes nothing around it', (
    tester,
  ) async {
    for (final animates in [true, false]) {
      final controller = GlobalKey<MzSliverState>();
      await tester.pumpWidget(
        _s2Host(
          _S2Log(),
          controller: controller,
          wrap: (_) => const SizedBox(),
        ),
      );
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      unawaited(
        navigator.push(
          DialogRoute<void>(
            context: navigator.context,
            builder: (_) => MediaQuery(
              data: MediaQueryData(disableAnimations: !animates),
              child: _s2List(_S2Log(), controller: controller),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final gesture = await _s2PickUp(tester, 'i1');
      expect(controller.currentState!.isDragging, isTrue);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(controller.currentState!.isDragging, isFalse);
      for (var i = 0; i < 3; i++) {
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
      await gesture.up();
      expect(controller.currentState, isNotNull, reason: 'animates: $animates');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(controller.currentState, isNull, reason: 'animates: $animates');
    }
  });

  testWidgets('Escape ends a drag also when nothing has the focus', (
    tester,
  ) async {
    final controller = GlobalKey<MzSliverState>();
    await tester.pumpWidget(
      Localizations(
        locale: const Locale('en'),
        delegates: const [DefaultWidgetsLocalizations.delegate],
        child: MediaQuery(
          data: const MediaQueryData(size: Size(800, 600)),
          child: Overlay.wrap(child: _s2List(_S2Log(), controller: controller)),
        ),
      ),
    );
    final gesture = await _s2PickUp(tester, 'i1');
    expect(controller.currentState!.isDragging, isTrue);
    expect(FocusManager.instance.primaryFocus, isNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(controller.currentState!.isDragging, isFalse);
    await gesture.up();
  });

  testWidgets('Escape returns the dragged row and reorders nothing', (
    tester,
  ) async {
    final log = _S2Log();
    final controller = GlobalKey<MzSliverState>();
    await tester.pumpWidget(_s2Host(log, controller: controller));
    final home = tester.getTopLeft(_inList('i1'));
    final gesture = await _s2PickUp(tester, 'i1');
    await gesture.moveBy(const Offset(0, 160));
    await tester.pump(const Duration(milliseconds: 300));
    expect(controller.currentState!.insertIndex, isNot(1));

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    // The gap closes at once while the proxy slides home.
    expect(controller.currentState!.insertIndex, 1);
    await tester.pumpAndSettle();
    expect(controller.currentState!.isDragging, isFalse);
    expect(log.reorders, isEmpty);
    expect(log.ends, [1]);
    expect(log.events.last, MzReorderSemanticEvent.cancel);
    expect(tester.getTopLeft(_inList('i1')), home);
    expect(tester.getTopLeft(_inList('i2')).dy, home.dy + 50);

    // The pointer is still down: moving and releasing it does nothing.
    await gesture.moveBy(const Offset(0, 100));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(log.reorders, isEmpty);
    expect(log.ends, [1]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Escape while auto-scrolling stops the scroll', (tester) async {
    final log = _S2Log();
    final controller = GlobalKey<MzSliverState>();
    await tester.pumpWidget(_s2Host(log, controller: controller, count: 60));
    final gesture = await _s2PickUp(tester, 'i1');
    await gesture.moveTo(const Offset(400, 590));
    for (var f = 0; f < 20; f++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final scrollable = tester.state<ScrollableState>(find.byType(Scrollable));
    expect(scrollable.position.pixels, greaterThan(0));

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    final stopped = scrollable.position.pixels;
    await tester.pumpAndSettle();
    expect(scrollable.position.pixels, stopped);
    expect(controller.currentState!.isDragging, isFalse);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(log.reorders, isEmpty);
    expect(log.ends, [1]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a drag after an Escape drops as usual', (tester) async {
    final log = _S2Log();
    await tester.pumpWidget(_s2Host(log));
    var gesture = await _s2PickUp(tester, 'i1');
    await gesture.moveBy(const Offset(0, 160));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await gesture.up();
    await tester.pumpAndSettle();

    gesture = await _s2PickUp(tester, 'i1');
    await gesture.moveBy(const Offset(0, 160));
    await tester.pump(const Duration(milliseconds: 300));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(log.reorders, hasLength(1));
    expect(log.reorders.single.$1, 1);
  });

  testWidgets('Escape without a drag reaches the focused widget', (
    tester,
  ) async {
    final log = _S2Log();
    var escapes = 0;
    final node = FocusNode();
    addTearDown(node.dispose);
    await tester.pumpWidget(
      _s2Host(
        log,
        wrap: (list) => Focus(
          focusNode: node,
          autofocus: true,
          onKeyEvent: (_, event) {
            if (event is KeyDownEvent &&
                event.logicalKey == LogicalKeyboardKey.escape) {
              escapes++;
            }
            return KeyEventResult.ignored;
          },
          child: list,
        ),
      ),
    );
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(escapes, 1);
    // A finished drag leaves no key handler behind.
    final gesture = await _s2PickUp(tester, 'i1');
    await gesture.moveBy(const Offset(0, 160));
    await gesture.up();
    await tester.pumpAndSettle();
    final handled = await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(escapes, 2);
    expect(handled, isFalse);
    expect(log.reorders, hasLength(1));
  });

  for (final (name, layout) in <(String, MzSliverLayout)>[
    (
      'grid',
      const MzGridLayout(
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
        ),
      ),
    ),
    (
      'masonry',
      const MzMasonryLayout(
        gridDelegate: MzMasonryGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
        ),
      ),
    ),
  ]) {
    testWidgets('Escape returns a $name tile home', (tester) async {
      final log = _S2Log();
      await tester.pumpWidget(_s2Host(log, layout: layout, count: 12));
      final home = tester.getTopLeft(_inList('i1'));
      final gesture = await _s2PickUp(tester, 'i1');
      await gesture.moveTo(tester.getCenter(_inList('i7')));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(log.reorders, isEmpty);
      expect(log.ends, [1]);
      expect(tester.getTopLeft(_inList('i1')), home);
      expect(tester.takeException(), isNull);
    });
  }
}

// ---- recognizer disposal ----

class _RecognizerCounter {
  int created = 0;
  int disposed = 0;

  void _onEvent(ObjectEvent event) {
    if (event.object is! MultiDragGestureRecognizer) return;
    if (event is ObjectCreated) created++;
    if (event is ObjectDisposed) disposed++;
  }

  void start() => FlutterMemoryAllocations.instance.addListener(_onEvent);

  void stop() => FlutterMemoryAllocations.instance.removeListener(_onEvent);
}

Widget _s3Host({required bool Function(int index) canDrag}) => testHost([
  MzSliver(
    delegate: testIndexed(
      itemCount: 6,
      idAt: (i) => 'r$i',
      extentAt: (_) => 50,
      itemBuilder: (_, i) => SizedBox(height: 50, child: Text('r$i')),
    ),
    reorder: MzReorderConfig(
      longPressEnabled: true,
      canDrag: (index) => canDrag(index),
      onReorder: (_) {},
    ),
  ),
]);

Future<void> _dragAndDrop(WidgetTester tester, String label) async {
  final gesture = await tester.startGesture(tester.getCenter(find.text(label)));
  await tester.pump(const Duration(milliseconds: 600));
  await gesture.moveBy(const Offset(0, 80));
  await tester.pump(const Duration(milliseconds: 16));
  await gesture.up();
  await tester.pumpAndSettle();
}

void _runSection3() {
  testWidgets('every drag disposes its recognizer', (tester) async {
    final counter = _RecognizerCounter()..start();
    addTearDown(counter.stop);
    await tester.pumpWidget(_s3Host(canDrag: (_) => true));
    for (var i = 0; i < 3; i++) {
      await _dragAndDrop(tester, 'r1');
    }
    expect(counter.created, 3);
    expect(counter.disposed, 3);
  });

  testWidgets('a vetoed pickup disposes its recognizer', (tester) async {
    final counter = _RecognizerCounter()..start();
    addTearDown(counter.stop);
    // canDrag lets the pointer down start a pickup, then vetoes it when the
    // long press is recognized.
    var veto = false;
    await tester.pumpWidget(_s3Host(canDrag: (index) => !veto));
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('r2')),
    );
    veto = true;
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.moveBy(const Offset(0, 80));
    await tester.pump(const Duration(milliseconds: 16));
    await gesture.up();
    await tester.pumpAndSettle();
    // As in SliverReorderableList, a recognizer is not disposed inside its
    // own onStart: the vetoed one waits for the next pickup or the list.
    expect(counter.created, 1);
    veto = false;
    await _dragAndDrop(tester, 'r1');
    expect(counter.created, 2);
    expect(counter.disposed, 2);
    // A vetoed pickup the list outlives goes with the list.
    final again = await tester.startGesture(tester.getCenter(find.text('r2')));
    veto = true;
    await tester.pump(const Duration(milliseconds: 600));
    await again.moveBy(const Offset(0, 80));
    await again.up();
    await tester.pumpWidget(const SizedBox());
    expect(counter.created, 3);
    expect(counter.disposed, 3);
  });

  testWidgets('an item canDrag rejects creates no recognizer', (tester) async {
    final counter = _RecognizerCounter()..start();
    addTearDown(counter.stop);
    // canDrag is asked when the pointer goes down.
    var veto = false;
    await tester.pumpWidget(_s3Host(canDrag: (index) => !veto));
    veto = true;
    await _dragAndDrop(tester, 'r2');
    expect(counter.created, 0);
    expect(counter.disposed, 0);
  });

  testWidgets(
    'onReorderStart synchronously cancelling or disposing frees recognizer '
    '(immediate and delayed)',
    (tester) async {
      final counter = _RecognizerCounter()..start();
      addTearDown(counter.stop);
      final sliverKey = GlobalKey<MzSliverState>();
      var mounted = true;
      late StateSetter setHostState;
      var cancelOnStart = true;

      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            setHostState = setState;
            return testHost([
              if (mounted)
                MzSliver(
                  key: sliverKey,
                  delegate: testIndexed(
                    itemCount: 4,
                    idAt: (i) => 'r$i',
                    extentAt: (_) => 50,
                    itemBuilder: (_, i) => Row(
                      children: [
                        MzDragHandle(
                          key: ValueKey('h$i'),
                          child: const SizedBox(width: 30, height: 50),
                        ),
                        Expanded(child: Text('r$i')),
                      ],
                    ),
                  ),
                  reorder: MzReorderConfig(
                    longPressEnabled: true,
                    onReorder: (_) {},
                    onReorderStart: (_) {
                      if (cancelOnStart) {
                        sliverKey.currentState?.cancelReorder();
                      } else {
                        setHostState(() => mounted = false);
                      }
                    },
                  ),
                ),
            ]);
          },
        ),
      );

      // 1. Immediate handle + synchronous cancelReorder() in onReorderStart.
      final g1 = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('h1'))),
      );
      await g1.moveBy(const Offset(0, 30));
      await tester.pump();
      await g1.up();
      await tester.pump();
      expect(sliverKey.currentState!.isDragging, isFalse);
      expect(counter.created, greaterThanOrEqualTo(1));
      expect(counter.disposed, counter.created);

      // 2. Delayed long-press + synchronous cancelReorder() in onReorderStart.
      final before2 = counter.created;
      final g2 = await tester.startGesture(tester.getCenter(find.text('r1')));
      await tester.pump(const Duration(milliseconds: 600));
      await g2.moveBy(const Offset(0, 30));
      await tester.pump();
      await g2.up();
      await tester.pump();
      expect(sliverKey.currentState!.isDragging, isFalse);
      expect(counter.created, greaterThan(before2));
      expect(counter.disposed, counter.created);

      // 3. Delayed long-press + synchronous unmount/dispose in onReorderStart.
      final before3 = counter.created;
      cancelOnStart = false;
      final g3 = await tester.startGesture(tester.getCenter(find.text('r1')));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump();
      await g3.up();
      await tester.pump();
      expect(counter.created, greaterThan(before3));
      expect(counter.disposed, counter.created);
    },
  );
}

// ---- drag regressions (from drag_engine_drag_regressions_test.dart) ----

MzSliverChildDelegate _s4Data(List<String> ids, {double extent = 50}) =>
    testIndexed(
      itemCount: ids.length,
      idAt: (i) => ids[i],
      extentAt: (_) => extent,
      itemBuilder: (_, i) => SizedBox(height: extent, child: Text(ids[i])),
      dataVersion: Object(),
    );

void _runSection4() {
  _globalKeyRowTests();
  _dropKeyCheckTests();
  testWidgets('a drag under pinned chains that fill the viewport does not '
      'trip the auto-scroller', (tester) async {
    // Three nested 65px headers pin 195px of a 230px viewport; the drag
    // target grown by that chain is taller than the viewport.
    final ids = ['A', 'B', 'C', for (var i = 0; i < 40; i++) 'r$i'];
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final reorder = GlobalKey<MzSliverState>();
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            height: 230,
            child: CustomScrollView(
              controller: controller,
              slivers: [
                MzSliver(
                  delegate: testIndexed(
                    itemCount: ids.length,
                    idAt: (i) => ids[i],
                    kindAt: (i) =>
                        i < 3 ? TestRowKind.header : TestRowKind.item,
                    sectionIdAt: (i) => switch (i) {
                      0 => null,
                      1 => 'A',
                      2 => 'B',
                      _ => 'C',
                    },
                    extentAt: (i) => i < 3 ? 65 : 40,
                    itemBuilder: (_, i) =>
                        SizedBox(height: i < 3 ? 65 : 40, child: Text(ids[i])),
                  ),
                  reorder: MzReorderConfig(onReorder: (_) {}),
                  key: reorder,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    controller.jumpTo(480);
    await tester.pump();
    final row = find.text('r12');
    expect(tester.getTopLeft(row).dy, 195);
    final gesture = await tester.startGesture(tester.getCenter(row));
    await tester.pump(const Duration(milliseconds: 600));
    expect(reorder.currentState!.isDragging, isTrue);
    await gesture.moveBy(const Offset(0, -5));
    await tester.pump(const Duration(milliseconds: 50));
    await gesture.moveBy(const Offset(0, 10));
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.takeException(), isNull);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
  testWidgets('a same-count data change before release follows the rows', (
    tester,
  ) async {
    final calls = <(int, int)>[];
    final config = MzReorderConfig(
      onReorder: itemMoves((f, t) => calls.add((f, t))),
    );
    Widget host(List<String> ids) => MaterialApp(
      home: CustomScrollView(
        slivers: [MzSliver(delegate: _s4Data(ids), reorder: config)],
      ),
    );
    await tester.pumpWidget(host(['a', 'b', 'c', 'd', 'e']));
    final gesture = await tester.startGesture(tester.getCenter(find.text('b')));
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.moveBy(const Offset(0, 110));
    await tester.pump(const Duration(milliseconds: 16));

    await tester.pumpWidget(host(['e', 'a', 'b', 'c', 'd']));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    // b, picked at 1 and shown between c and d, is at 2 now: it still
    // lands between c and d.
    expect(calls, [(2, 3)]);
  });

  for (final tells in [true, false]) {
    testWidgets('rows that get other keys in a drag stay in it when the list '
        'is told: $tells', (tester) async {
      final drops = <MzReorderDrop>[];
      final list = GlobalKey<MzSliverState>();
      Widget host(List<String> ids) => MaterialApp(
        home: CustomScrollView(
          slivers: [
            MzSliver(
              key: list,
              delegate: _s4Data(ids),
              reorder: MzReorderConfig(
                dragSetOf: (i) => [i, i + 1],
                onReorder: drops.add,
              ),
            ),
          ],
        ),
      );
      await tester.pumpWidget(host(['a', 'b', 'c', 'd', 'e']));
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('b')),
      );
      await tester.pump(const Duration(milliseconds: 600));
      await gesture.moveBy(const Offset(0, 60));
      await tester.pump(const Duration(milliseconds: 16));

      final names = {
        const ValueKey('b'): const ValueKey('b2'),
        const ValueKey('c'): const ValueKey('c2'),
      };
      if (tells) list.currentState!.rekeyItems((key) => names[key] ?? key);
      await tester.pumpWidget(host(['f', 'a', 'b2', 'c2', 'd', 'e']));
      await tester.pump();
      expect(list.currentState!.isDragging, tells);
      await gesture.moveBy(const Offset(0, 160));
      await tester.pump(const Duration(milliseconds: 16));
      await gesture.up();
      await tester.pumpAndSettle();
      if (tells) expect(drops.single.indices, [2, 3]);
    });
  }

  testWidgets('shrinking the list never asks canDrag about stale indices', (
    tester,
  ) async {
    var ids = [for (var i = 0; i < 40; i++) 'r$i'];
    final asked = <int>[];
    Widget host() => MaterialApp(
      home: CustomScrollView(
        slivers: [
          MzSliver(
            delegate: _s4Data(ids),
            reorder: MzReorderConfig(
              onReorder: (_) {},
              canDrag: (i) {
                asked.add(i);
                // Callers index their own data, which already shrank.
                return ids[i].isNotEmpty;
              },
            ),
          ),
        ],
      ),
    );
    await tester.pumpWidget(host());
    ids = ids.sublist(0, 5);
    asked.clear();
    await tester.pumpWidget(host());
    expect(tester.takeException(), isNull);
    expect(asked, everyElement(lessThan(5)));
    expect(find.text('r4'), findsOneWidget);
  });

  for (final reverse in [false, true]) {
    testWidgets('auto-scroll keeps the insert index under the pointer '
        '(reverse: $reverse)', (tester) async {
      final ids = [for (var i = 0; i < 80; i++) 'i$i'];
      final controller = GlobalKey<MzSliverState>();
      await tester.pumpWidget(
        MaterialApp(
          home: CustomScrollView(
            reverse: reverse,
            scrollCacheExtent: const ScrollCacheExtent.pixels(10000),
            slivers: [
              MzSliver(
                delegate: _s4Data(ids),
                reorder: MzReorderConfig(
                  onReorder: (_) {},
                  motion: const MzReorderMotion(displaceDuringDrag: false),
                ),
                key: controller,
              ),
            ],
          ),
        ),
      );
      final start = tester.getCenter(find.text('i0'));
      final gesture = await tester.startGesture(start);
      await tester.pump(const Duration(milliseconds: 600));
      // Hold 20px from the far edge so the list auto-scrolls.
      final viewport = tester.getSize(find.byType(CustomScrollView));
      final edgeY = reverse ? 20.0 : viewport.height - 20;
      await gesture.moveTo(Offset(start.dx, edgeY));
      var mismatches = 0;
      for (var frame = 0; frame < 60; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        final insert = controller.currentState!.insertIndex;
        if (insert == null) continue;
        var under = -1;
        for (var i = 0; i < ids.length; i++) {
          final rect = tester.getRect(
            find.descendant(
              of: find.byType(MzReorderableItem),
              matching: find.text('i$i'),
            ),
          );
          if (rect.top <= edgeY && edgeY < rect.bottom) under = i;
        }
        if (under >= 0 && insert != under && insert != under + 1) {
          mismatches++;
        }
      }
      expect(mismatches, lessThan(15));
      await gesture.up();
      await tester.pumpAndSettle();
    });
  }

  testWidgets('releasing at the edge stops the auto-scroll', (tester) async {
    final ids = [for (var i = 0; i < 80; i++) 'i$i'];
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    int? dropped;
    await tester.pumpWidget(
      MaterialApp(
        home: CustomScrollView(
          controller: scroll,
          slivers: [
            MzSliver(
              delegate: _s4Data(ids),
              reorder: MzReorderConfig(
                onReorder: itemMoves((_, to) => dropped = to),
              ),
            ),
          ],
        ),
      ),
    );
    final start = tester.getCenter(find.text('i0'));
    final gesture = await tester.startGesture(start);
    await tester.pump(const Duration(milliseconds: 600));
    final height = tester.getSize(find.byType(CustomScrollView)).height;
    await gesture.moveTo(Offset(start.dx, height - 10));
    for (var frame = 0; frame < 20; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(scroll.offset, greaterThan(0));
    await gesture.up();
    await tester.pump();
    final released = scroll.offset;
    await tester.pumpAndSettle();
    expect(scroll.offset, released);
    expect(dropped, isNotNull);
  });

  testWidgets('rows that go away under the auto-scroll leave the list in '
      'range', (tester) async {
    // The rows shrink to fewer than fill the view while an auto-scroll step
    // runs, and the pointer leaves the edge: the step stops overscrolled.
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    Widget host(List<String> ids) => MaterialApp(
      home: CustomScrollView(
        controller: scroll,
        slivers: [
          MzSliver(
            delegate: _s4Data(ids),
            reorder: MzReorderConfig(onReorder: (_) {}),
          ),
        ],
      ),
    );
    await tester.pumpWidget(host([for (var i = 0; i < 80; i++) 'i$i']));
    final start = tester.getCenter(find.text('i0'));
    final gesture = await tester.startGesture(start);
    await tester.pump(const Duration(milliseconds: 600));
    final height = tester.getSize(find.byType(CustomScrollView)).height;
    await gesture.moveTo(Offset(start.dx, height - 10));
    for (var frame = 0; frame < 20; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(scroll.position.isScrollingNotifier.value, isTrue);
    expect(scroll.offset, greaterThan(100));
    await tester.pumpWidget(host(['i0', 'i1', 'i2']));
    await gesture.moveTo(Offset(start.dx, height / 2));
    for (var frame = 0; frame < 20; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pumpAndSettle();
    expect(scroll.position.maxScrollExtent, 0);
    expect(scroll.offset, 0);
    expect(find.text('i2'), findsOneWidget);
  });

  testWidgets('a drag whose source goes away under the auto-scroll, ending '
      'while the tree builds, leaves the list in range', (tester) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    Widget host(List<String> ids) => MaterialApp(
      home: CustomScrollView(
        controller: scroll,
        slivers: [
          MzSliver(
            delegate: _s4Data(ids),
            reorder: MzReorderConfig(onReorder: (_) {}),
          ),
        ],
      ),
    );
    await tester.pumpWidget(host([for (var i = 0; i < 80; i++) 'i$i']));
    final start = tester.getCenter(find.text('i0'));
    final gesture = await tester.startGesture(start);
    await tester.pump(const Duration(milliseconds: 600));
    final height = tester.getSize(find.byType(CustomScrollView)).height;
    await gesture.moveTo(Offset(start.dx, height - 10));
    for (var frame = 0; frame < 20; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(scroll.offset, greaterThan(100));
    // The dragged row goes away: the drag ends in this frame's build, and
    // the step in flight has already moved past the new end. The list goes
    // back from there, never further out.
    await tester.pumpWidget(
      host(['i1', 'i2', 'i3']),
      duration: const Duration(milliseconds: 16),
    );
    var last = scroll.offset;
    for (var frame = 0; frame < 60; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(scroll.offset, lessThanOrEqualTo(last));
      last = scroll.offset;
    }
    await tester.pumpAndSettle();
    expect(scroll.offset, 0);
    expect(find.text('i3'), findsOneWidget);
    await gesture.up();
  });

  for (final dropped in [true, false]) {
    testWidgets(
      'a drag that ends ${dropped ? 'with a drop' : 'while the '
                'tree builds'} leaves alone a scroll another finger is doing',
      (tester) async {
        final scroll = ScrollController();
        addTearDown(scroll.dispose);
        Widget host(List<String> ids) => MaterialApp(
          home: CustomScrollView(
            controller: scroll,
            physics: const BouncingScrollPhysics(),
            slivers: [
              MzSliver(
                delegate: _s4Data(ids),
                reorder: MzReorderConfig(onReorder: (_) {}),
              ),
            ],
          ),
        );
        final ids = [for (var i = 0; i < 80; i++) 'i$i'];
        await tester.pumpWidget(host(ids));
        final drag = await tester.startGesture(
          tester.getCenter(find.text('i3')),
          pointer: 1,
        );
        await tester.pump(const Duration(milliseconds: 600));
        await drag.moveBy(const Offset(0, 20));
        await tester.pump();
        // A second finger pulls the list down past its start, and holds it.
        final other = await tester.startGesture(
          tester.getCenter(find.text('i8')),
          pointer: 2,
        );
        for (var i = 0; i < 10; i++) {
          await other.moveBy(const Offset(0, 20));
          await tester.pump(const Duration(milliseconds: 16));
        }
        final held = scroll.offset;
        expect(held, lessThan(-50));
        if (dropped) {
          await drag.up();
        } else {
          await tester.pumpWidget(host(ids.sublist(4)));
        }
        for (var i = 0; i < 30; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(scroll.offset, held);
        await other.moveBy(const Offset(0, 20));
        await tester.pump(const Duration(milliseconds: 16));
        expect(scroll.offset, lessThan(held));
        await other.up();
        if (!dropped) await drag.up();
        await tester.pumpAndSettle();
        expect(scroll.offset, 0);
      },
    );
  }
}

/// The hidden drag source must not stay mounted while the proxy builds the
/// same row: rows holding a GlobalKey would be in the tree twice.
void _globalKeyRowTests() {
  for (final mode in MzDragSourceMode.values) {
    testWidgets('a row with a GlobalKey drags and drops (${mode.name})', (
      tester,
    ) async {
      final keys = [for (var i = 0; i < 5; i++) GlobalKey()];
      final calls = <(int, int)>[];
      await tester.pumpWidget(
        MaterialApp(
          home: CustomScrollView(
            slivers: [
              MzSliver(
                delegate: testIndexed(
                  itemCount: 5,
                  idAt: (i) => 'k$i',
                  extentAt: (_) => 50,
                  itemBuilder: (_, i) =>
                      SizedBox(key: keys[i], height: 50, child: Text('k$i')),
                ),
                reorder: MzReorderConfig(
                  dragSourceMode: mode,
                  onReorder: itemMoves((f, t) => calls.add((f, t))),
                ),
              ),
            ],
          ),
        ),
      );
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('k1')),
      );
      await tester.pump(const Duration(milliseconds: 600));
      await gesture.moveBy(const Offset(0, 110));
      await tester.pump(const Duration(milliseconds: 16));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(calls, hasLength(1));
    });
  }

  testWidgets('a row dropped while the data moves it to another index is '
      'built again, not left as the drag placeholder', (tester) async {
    var ids = ['a', 'b', 'c', 'd', 'e'];
    var version = 0;
    final config = MzReorderConfig(onReorder: (_) {});
    Widget build() => MaterialApp(
      home: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 300,
          height: 400,
          child: CustomScrollView(
            slivers: [
              MzSliver(
                reorder: config,
                delegate: testIndexed(
                  itemCount: ids.length,
                  idAt: (i) => ids[i],
                  extentAt: (_) => 40,
                  itemBuilder: (_, i) =>
                      SizedBox(height: 40, child: Text(ids[i])),
                  dataVersion: ++version,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpWidget(build());
    final gesture = await tester.startGesture(tester.getCenter(find.text('d')));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 100));
    await gesture.up();
    // 'b' moves to the end while 'd' slides back: 'd' goes from 3 to 2.
    ids = ['a', 'c', 'd', 'e', 'b'];
    await tester.pumpWidget(build());
    await tester.pumpAndSettle();
    expect(find.text('d'), findsOneWidget);
    expect(tester.getTopLeft(find.text('d')).dy, 80);
  });

  group('rows parked while displaced', () {
    final ids = [for (var i = 0; i < 30; i++) 'r$i'];
    late ScrollController controller;
    late GlobalKey<MzSliverState> reorder;
    Widget build() => MaterialApp(
      home: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 300,
          height: 400,
          child: CustomScrollView(
            controller: controller,
            scrollCacheExtent: const ScrollCacheExtent.pixels(0),
            slivers: [
              MzSliver(
                pacing: const MzMountPacing(chunkedMountBudget: 1),
                reorder: MzReorderConfig(onReorder: (_) {}),
                key: reorder,
                delegate: testIndexed(
                  itemCount: ids.length,
                  idAt: (i) => ids[i],
                  extentAt: (_) => 40,
                  itemBuilder: (_, i) =>
                      SizedBox(height: 40, child: Text(ids[i])),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    /// Picks up r9 and holds it over r0: r0 to r8 shift down a row.
    Future<TestGesture> dragUp(WidgetTester tester) async {
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('r9')),
      );
      await tester.pump(const Duration(milliseconds: 600));
      for (var k = 1; k <= 6; k++) {
        await gesture.moveBy(const Offset(0, -60));
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.getTopLeft(find.text('r3')).dy, 160);
      return gesture;
    }

    setUp(() {
      controller = ScrollController();
      reorder = GlobalKey<MzSliverState>();
    });
    tearDown(() {
      controller.dispose();
    });

    testWidgets('keep their displacement while the drag runs', (tester) async {
      await tester.pumpWidget(build());
      final gesture = await dragUp(tester);
      controller.jumpTo(800);
      await tester.pump();
      controller.jumpTo(0);
      await tester.pump();
      await tester.pump();
      expect(tester.getTopLeft(find.text('r3')).dy, 160);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('come back undisplaced after the drag ends', (tester) async {
      await tester.pumpWidget(build());
      final gesture = await dragUp(tester);
      controller.jumpTo(800);
      await tester.pump();
      // Cancelled at once, before the parked rows unmount.
      reorder.currentState!.cancelReorder();
      await gesture.up();
      controller.jumpTo(0);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      for (var i = 0; i < 10; i++) {
        expect(tester.getTopLeft(find.text('r$i')).dy, i * 40.0, reason: 'r$i');
      }
    });
  });
}

void _dropKeyCheckTests() {
  // Keyed rows a key lookup does not place: as the drop updates the data, the
  // list checks the key each row builds at its old index, in the row's
  // context. The drag's copy of the picked row built last and leaves the
  // tree as the drag ends, inactive in that frame: the check never builds
  // there.
  for (final mode in MzDragSourceMode.values) {
    testWidgets('a drop that reorders keyed rows its key lookup does not place '
        'builds no row in the drag copy (${mode.name})', (tester) async {
      var ids = [for (var i = 0; i < 8; i++) 'r$i'];
      final ends = <MzReorderEnd>[];
      late StateSetter rebuild;
      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            return MaterialApp(
              home: Material(
                child: CustomScrollView(
                  slivers: [
                    MzSliver(
                      delegate: MzSliverChildBuilderDelegate(
                        childCount: ids.length,
                        itemKindBuilder: (_) => MzSliverItemKind.item,
                        // A lookup that places no key (as a table without
                        // indexOfRowKey): each row is checked at its index.
                        findChildIndexCallback: (_) => null,
                        // Measured rows: the list carries their sizes over
                        // by the keys the rows build.
                        // An inherited read, as most rows make.
                        builder: (context, i) => SizedBox(
                          key: ValueKey(ids[i]),
                          height: 50,
                          child: Text(
                            ids[i],
                            textDirection: Directionality.of(context),
                          ),
                        ),
                      ),
                      reorder: MzReorderConfig(
                        dragSourceMode: mode,
                        motion: const MzReorderMotion(
                          displaceDuringDrag: false,
                        ),
                        onReorder: (_) {},
                        onReorderEnd: (end) {
                          ends.add(end);
                          if (end.drop case final drop?) {
                            setState(() {
                              final moved = ids.removeAt(drop.fromIndex);
                              ids = [...ids]..insert(drop.toIndex, moved);
                            });
                          }
                        },
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      );
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('r1')),
      );
      await tester.pump(const Duration(milliseconds: 600));
      for (var i = 0; i < 8; i++) {
        await gesture.moveBy(const Offset(0, 10));
        await tester.pump(const Duration(milliseconds: 16));
      }
      // A rebuild during the drag: the copy builds the picked row again.
      rebuild(() {});
      await tester.pump();
      for (var i = 0; i < 8; i++) {
        await gesture.moveBy(const Offset(0, 10));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await gesture.up();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(ends, hasLength(1));
      expect(ends.single.dropped, isTrue);
      final shown = [for (final id in ids) tester.getTopLeft(find.text(id)).dy];
      expect(shown, [for (var i = 0; i < ids.length; i++) i * 50.0]);
      expect(ids.indexOf('r1'), greaterThan(1));
    });
  }
}

// ---- Phase 2 hardening (from drag_engine_hardening_test.dart) ----

class _ScopedBadgeRow extends StatelessWidget {
  const _ScopedBadgeRow({required this.label, super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    final info = MzReorderableItemInfo.of(context);
    final maybeInfo = MzReorderableItemInfo.maybeOf(context);
    final sliver = MzSliver.of(context);
    final maybeSliver = MzSliver.maybeOf(context);
    assert(maybeInfo != null, 'maybeOf must resolve inside drag proxy too');
    assert(
      identical(sliver, maybeSliver),
      'MzSliver.of/maybeOf must match inside drag proxy',
    );
    return SizedBox(
      height: 50,
      child: Row(
        children: [
          MzDragHandle(
            key: ValueKey('handle:$label'),
            child: const SizedBox(width: 32, height: 50),
          ),
          Text('$label@#${info.index}'),
        ],
      ),
    );
  }
}

void _runSection5() {
  group(
    'P0 #1 — Overlay proxy MzReorderableItemInfo & MzSliver scope + live index',
    () {
      testWidgets(
        'dragged proxy resolves MzReorderableItemInfo.of and MzSliver.of and '
        'updates live index when _followRows shifts session.index mid-drag',
        (tester) async {
          final sliverKey = GlobalKey<MzSliverState>();
          final items = ['A', 'B', 'C', 'D'];
          late StateSetter update;
          int? decoratorObservedIndex;
          bool? decoratorHadSliverScope;

          await tester.pumpWidget(
            StatefulBuilder(
              builder: (context, setState) {
                update = setState;
                return testHost([
                  MzSliver(
                    key: sliverKey,
                    delegate: testIndexed(
                      itemCount: items.length,
                      idAt: (i) => items[i],
                      extentAt: (_) => 50,
                      itemBuilder: (_, i) => _ScopedBadgeRow(
                        key: ValueKey(items[i]),
                        label: items[i],
                      ),
                    ),
                    reorder: MzReorderConfig(
                      longPressEnabled: false,
                      onReorder: (_) {},
                      proxyDecorator: (child, index, animation) {
                        decoratorObservedIndex = index;
                        return Builder(
                          builder: (ctx) {
                            decoratorHadSliverScope =
                                MzSliver.maybeOf(ctx) != null &&
                                MzReorderableItemInfo.maybeOf(ctx)?.index ==
                                    index;
                            return child;
                          },
                        );
                      },
                    ),
                  ),
                ]);
              },
            ),
          );

          expect(find.text('B@#1'), findsOneWidget);

          // Pick up 'B' (index 1).
          final gesture = await tester.startGesture(
            tester.getCenter(find.byKey(const ValueKey('handle:B'))),
          );
          await gesture.moveBy(const Offset(0, 20));
          await tester.pump();

          expect(sliverKey.currentState!.isDragging, isTrue);
          expect(decoratorObservedIndex, 1);
          expect(decoratorHadSliverScope, isTrue);
          // The floating proxy in Overlay renders 'B@#1' without throwing.
          expect(
            find.descendant(
              of: find.byType(MzDragProxy),
              matching: find.text('B@#1'),
            ),
            findsOneWidget,
          );

          // Insert 'Z' above 'B' so _followRows shifts B 1 -> 2.
          update(() => items.insert(0, 'Z'));
          await tester.pump();
          // Next pointer move flushes proxyDirty and rebuilds MzDragCopy at 2.
          await gesture.moveBy(const Offset(0, 4));
          await tester.pump();

          expect(decoratorObservedIndex, 2);
          expect(decoratorHadSliverScope, isTrue);
          expect(
            find.descendant(
              of: find.byType(MzDragProxy),
              matching: find.text('B@#2'),
            ),
            findsOneWidget,
          );

          await gesture.up();
          await tester.pumpAndSettle();
        },
      );
    },
  );

  group('P0 #2 — Re-entrant cancelReorder / dispose inside callbacks', () {
    testWidgets(
      'cancelReorder() inside onReorderUpdate (normal and drop-into exit) '
      'never throws',
      (tester) async {
        final sliverKey = GlobalKey<MzSliverState>();
        var cancelNextUpdate = true;
        var updates = 0;

        await tester.pumpWidget(
          testHost([
            MzSliver(
              key: sliverKey,
              delegate: testIndexed(
                itemCount: 5,
                idAt: (i) => 'r$i',
                extentAt: (_) => 50,
                itemBuilder: (_, i) => Row(
                  children: [
                    MzDragHandle(
                      key: ValueKey('h$i'),
                      child: const SizedBox(width: 30, height: 50),
                    ),
                    Expanded(child: Text('r$i')),
                  ],
                ),
              ),
              reorder: MzReorderConfig(
                longPressEnabled: false,
                allowDropInto: true,
                onReorder: (_) {},
                onReorderUpdate: (_) {
                  updates++;
                  if (cancelNextUpdate) {
                    sliverKey.currentState?.cancelReorder();
                  }
                },
              ),
            ),
          ]),
        );

        // 1. Cancel on drop-into entry inside onReorderUpdate.
        final g1 = await tester.startGesture(
          tester.getCenter(find.byKey(const ValueKey('h0'))),
        );
        await g1.moveBy(const Offset(0, 50));
        await tester.pump();
        expect(updates, greaterThanOrEqualTo(1));
        expect(sliverKey.currentState!.isDragging, isFalse);
        await g1.up();
        await tester.pump();

        // 2. Enter drop-into, then cancel on drop-into EXIT in onReorderUpdate.
        cancelNextUpdate = false;
        final g2 = await tester.startGesture(
          tester.getCenter(find.byKey(const ValueKey('h0'))),
        );
        await g2.moveBy(const Offset(0, 50));
        await tester.pump();
        expect(sliverKey.currentState!.currentDrop?.intoIndex, 1);

        cancelNextUpdate = true;
        // Exits drop-into -> onReorderUpdate cancels -> must not throw.
        await g2.moveBy(const Offset(0, 30));
        await tester.pump();
        expect(sliverKey.currentState!.isDragging, isFalse);
        await g2.up();
        await tester.pump();
      },
    );

    testWidgets(
      'cancelReorder() inside canDropTo and onDropIntoHover never throws',
      (tester) async {
        final sliverKey = GlobalKey<MzSliverState>();
        var cancelInCanDropTo = true;
        var cancelInHover = false;

        await tester.pumpWidget(
          testHost([
            MzSliver(
              key: sliverKey,
              delegate: testIndexed(
                itemCount: 4,
                idAt: (i) => 'r$i',
                extentAt: (_) => 50,
                itemBuilder: (_, i) => Row(
                  children: [
                    MzDragHandle(
                      key: ValueKey('h$i'),
                      child: const SizedBox(width: 30, height: 50),
                    ),
                    Expanded(child: Text('r$i')),
                  ],
                ),
              ),
              reorder: MzReorderConfig(
                longPressEnabled: false,
                allowDropInto: true,
                motion: const MzReorderMotion(
                  dropIntoHoverDuration: Duration(milliseconds: 50),
                ),
                canDropTo: (_) {
                  if (cancelInCanDropTo) {
                    sliverKey.currentState?.cancelReorder();
                    return false;
                  }
                  return true;
                },
                onDropIntoHover: (_) {
                  if (cancelInHover) {
                    sliverKey.currentState?.cancelReorder();
                  }
                },
                onReorder: (_) {},
              ),
            ),
          ]),
        );

        // Cancel inside canDropTo.
        final g1 = await tester.startGesture(
          tester.getCenter(find.byKey(const ValueKey('h0'))),
        );
        await g1.moveBy(const Offset(0, 20)); // cross slop -> pickup
        await tester.pump();
        await g1.moveBy(const Offset(0, 30)); // over item 1 -> calls canDropTo
        await tester.pump();
        expect(sliverKey.currentState!.isDragging, isFalse);
        await g1.up();
        await tester.pump();

        // Cancel inside onDropIntoHover.
        cancelInCanDropTo = false;
        cancelInHover = true;
        final g2 = await tester.startGesture(
          tester.getCenter(find.byKey(const ValueKey('h0'))),
        );
        await g2.moveBy(const Offset(0, 20)); // cross slop -> pickup
        await tester.pump();
        await g2.moveBy(const Offset(0, 30)); // hover middle of item 1
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));
        expect(sliverKey.currentState!.isDragging, isFalse);
        await g2.up();
        await tester.pump();
      },
    );

    testWidgets('unmounting sliver inside onReorder does not throw', (
      tester,
    ) async {
      var mounted = true;
      late StateSetter update;
      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            update = setState;
            return testHost([
              if (mounted)
                MzSliver(
                  delegate: testIndexed(
                    itemCount: 4,
                    idAt: (i) => 'r$i',
                    extentAt: (_) => 50,
                    itemBuilder: (_, i) => Row(
                      children: [
                        MzDragHandle(
                          key: ValueKey('h$i'),
                          child: const SizedBox(width: 30, height: 50),
                        ),
                        Expanded(child: Text('r$i')),
                      ],
                    ),
                  ),
                  reorder: MzReorderConfig(
                    longPressEnabled: false,
                    onReorder: (_) => update(() => mounted = false),
                  ),
                ),
            ]);
          },
        ),
      );

      final g = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('h0'))),
      );
      await g.moveBy(const Offset(0, 120));
      await tester.pump();
      await g.up();
      await tester.pumpAndSettle();
      expect(mounted, isFalse);
    });
  });

  group('P0 #3 — GlobalKey snapshot safety in ghost/original modes', () {
    testWidgets(
      'GlobalKey row in ghost and original modes drags safely even with '
      'addRepaintBoundaries: false',
      (tester) async {
        for (final mode in [
          MzDragSourceMode.ghost,
          MzDragSourceMode.original,
        ]) {
          final gk = GlobalKey();
          final sliverKey = GlobalKey<MzSliverState>();
          await tester.pumpWidget(
            testHost([
              MzSliver(
                key: sliverKey,
                addRepaintBoundaries: false,
                delegate: testIndexed(
                  itemCount: 3,
                  idAt: (i) => 'r$i',
                  extentAt: (_) => 50,
                  itemBuilder: (_, i) => SizedBox(
                    key: i == 0 ? gk : ValueKey('row$i'),
                    height: 50,
                    child: Row(
                      children: [
                        MzDragHandle(
                          key: ValueKey('h$i'),
                          child: const SizedBox(width: 30, height: 50),
                        ),
                        Expanded(child: Text('r$i')),
                      ],
                    ),
                  ),
                ),
                reorder: MzReorderConfig(
                  longPressEnabled: false,
                  dragSourceMode: mode,
                  onReorder: (_) {},
                ),
              ),
            ]),
          );

          final g = await tester.startGesture(
            tester.getCenter(find.byKey(const ValueKey('h0'))),
          );
          await g.moveBy(const Offset(0, 60));
          await tester.pump();
          expect(sliverKey.currentState!.isDragging, isTrue);
          await g.up();
          await tester.pumpAndSettle();
          expect(sliverKey.currentState!.isDragging, isFalse);
        }
      },
    );
  });

  group('P0 #5 — OffsetLayer immediate release & paint_state dispose', () {
    testWidgets(
      'setItemDisplacement(i, 0, 0) releases OffsetLayer immediately even '
      'without a repaint and dispose() clears drag state',
      (tester) async {
        final sliverKey = GlobalKey<MzSliverState>();
        await tester.pumpWidget(
          testHost([
            MzSliver(
              key: sliverKey,
              delegate: testIndexed(
                itemCount: 8,
                idAt: (i) => 'r$i',
                extentAt: (_) => 50,
                itemBuilder: (_, i) => Row(
                  children: [
                    MzDragHandle(
                      key: ValueKey('h$i'),
                      child: const SizedBox(width: 30, height: 50),
                    ),
                    Expanded(child: Text('r$i')),
                  ],
                ),
              ),
              reorder: MzReorderConfig(
                longPressEnabled: false,
                onReorder: (_) {},
              ),
            ),
          ]),
        );

        final render = tester.renderObject<RenderMzSliver>(
          find.byKey(sliverKey),
        );
        final paint = MzSliverReorderPaint(render)
          ..setItemDisplacement(1, 0, 40);
        await tester.pump();
        final child1 = render.itemChildren[1]!;
        final pd1 = child1.parentData! as MzSliverParentData;
        // Simulate paint creating the displaceLayer handle, then zeroing it.
        pd1.displaceLayer.layer = OffsetLayer(offset: const Offset(0, 40));
        expect(pd1.displaceLayerOrNull?.layer, isNotNull);

        // Zeroing displacement must immediately release the OffsetLayer
        // without waiting for a repaint (critical for cacheExtent/KeepAlive).
        paint.setItemDisplacement(1, 0, 0);
        expect(pd1.displaceLayerOrNull?.layer, isNull);

        // Even if displacement was already (0, 0) while a layer lingered,
        // calling setItemDisplacement(1, 0, 0) still releases it immediately.
        pd1.displaceLayer.layer = OffsetLayer();
        paint
          ..setItemDisplacement(1, 0, 0)
          ..dispose();
        expect(pd1.displaceLayerOrNull?.layer, isNull);
        expect(pd1.displacementDx, 0);
        expect(pd1.displacementDy, 0);
      },
    );
  });

  group(
    'P1 #7 — Spring-loaded onDropIntoHover timer survives _followRows shift',
    () {
      testWidgets(
        'inserting a row above the hovered target preserves dwell timer and '
        'fires once with the shifted live index',
        (tester) async {
          final items = ['A', 'B', 'C', 'D'];
          final hovered = <int>[];
          late StateSetter update;

          await tester.pumpWidget(
            StatefulBuilder(
              builder: (context, setState) {
                update = setState;
                return testHost([
                  MzSliver(
                    delegate: testIndexed(
                      itemCount: items.length,
                      idAt: (i) => items[i],
                      extentAt: (_) => 50,
                      itemBuilder: (_, i) => Row(
                        key: ValueKey(items[i]),
                        children: [
                          MzDragHandle(
                            key: ValueKey('h:${items[i]}'),
                            child: const SizedBox(width: 30, height: 50),
                          ),
                          Expanded(child: Text(items[i])),
                        ],
                      ),
                    ),
                    reorder: MzReorderConfig(
                      longPressEnabled: false,
                      allowDropInto: true,
                      motion: const MzReorderMotion(
                        dropIntoHoverDuration: Duration(milliseconds: 200),
                      ),
                      onDropIntoHover: hovered.add,
                      onReorder: (_) {},
                    ),
                  ),
                ]);
              },
            ),
          );

          // Drag 'A' (0) onto middle of 'C' (2).
          final g = await tester.startGesture(
            tester.getCenter(find.byKey(const ValueKey('h:A'))),
          );
          await g.moveBy(const Offset(0, 100));
          await tester.pump();

          // Wait half the dwell, then insert 'Z' at 0 -> 'C' shifts 2 -> 3.
          await tester.pump(const Duration(milliseconds: 100));
          expect(hovered, isEmpty);
          update(() => items.insert(0, 'Z'));
          await tester.pump();

          // Dwell timer was rescheduled for shifted index 3 and fires once.
          await tester.pump(const Duration(milliseconds: 210));
          expect(hovered, [3]);

          // Inserting another row after it already fired must NOT double-fire.
          update(() => items.insert(0, 'Y'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 250));
          expect(hovered, [3]);

          await g.up();
          await tester.pumpAndSettle();
        },
      );
    },
  );

  group('P1 #8 — Pinned footers not pointer-draggable by default', () {
    testWidgets(
      'canDrag == null blocks pinned footer drag (handle and long-press), '
      'allows pinned headers and items, and explicit canDrag overrides',
      (tester) async {
        Future<bool> tryDragFooter({MzReorderDragPredicate? canDrag}) async {
          final sliverKey = GlobalKey<MzSliverState>();
          await tester.pumpWidget(
            testHost([
              MzSliver(
                key: sliverKey,
                delegate: MzSliverChildBuilderDelegate(
                  builder: (_, i) => SizedBox(
                    key: ValueKey('r$i'),
                    height: 50,
                    child: Row(
                      children: [
                        MzDragHandle(
                          key: ValueKey('h$i'),
                          child: const SizedBox(width: 30, height: 50),
                        ),
                        Expanded(child: Text('r$i')),
                      ],
                    ),
                  ),
                  childCount: 4,
                  itemExtent: 50,
                  itemKindBuilder: (i) => switch (i) {
                    0 => const MzSliverItemKind.header(level: 0),
                    3 => const MzSliverItemKind.footer(level: 0),
                    _ => MzSliverItemKind.item,
                  },
                ),
                reorder: MzReorderConfig(
                  longPressEnabled: true,
                  canDrag: canDrag,
                  onReorder: (_) {},
                ),
              ),
            ]),
          );

          // Try immediate handle drag on pinned footer (index 3).
          final g = await tester.startGesture(
            tester.getCenter(find.byKey(const ValueKey('h3'))),
          );
          await g.moveBy(const Offset(0, -40));
          await tester.pump();
          final dragged = sliverKey.currentState!.isDragging;
          await g.up();
          await tester.pumpAndSettle();
          return dragged;
        }

        // Default (canDrag == null): pinned footer is NOT draggable.
        expect(await tryDragFooter(), isFalse);
        // Explicit override: pinned footer IS draggable.
        expect(await tryDragFooter(canDrag: (_) => true), isTrue);
      },
    );
  });

  group(
    'P1 #10 — 120 Hz pointer moves do not rebuild proxyDecorator/itemBuilder',
    () {
      testWidgets(
        '25 pointer moves during active drag invoke proxyDecorator and '
        'MzDragCopy itemBuilder 0 extra times after pickup',
        (tester) async {
          var decoratorBuilds = 0;
          var item0Builds = 0;
          final sliverKey = GlobalKey<MzSliverState>();

          await tester.pumpWidget(
            testHost([
              MzSliver(
                key: sliverKey,
                delegate: testIndexed(
                  itemCount: 8,
                  idAt: (i) => 'r$i',
                  extentAt: (_) => 50,
                  itemBuilder: (_, i) {
                    if (i == 0) item0Builds++;
                    return SizedBox(
                      height: 50,
                      child: Row(
                        children: [
                          MzDragHandle(
                            key: ValueKey('h$i'),
                            child: const SizedBox(width: 30, height: 50),
                          ),
                          Expanded(child: Text('r$i')),
                        ],
                      ),
                    );
                  },
                ),
                reorder: MzReorderConfig(
                  longPressEnabled: false,
                  onReorder: (_) {},
                  proxyDecorator: (child, index, animation) {
                    decoratorBuilds++;
                    return MzProxyDecorators.elevated(child, index, animation);
                  },
                ),
              ),
            ]),
          );

          final g = await tester.startGesture(
            tester.getCenter(find.byKey(const ValueKey('h0'))),
          );
          await g.moveBy(const Offset(0, 20));
          await tester.pump();
          expect(sliverKey.currentState!.isDragging, isTrue);

          final decoratorAfterPickup = decoratorBuilds;
          final item0AfterPickup = item0Builds;

          // 25 pointer moves across items (simulating 120 Hz pointer stream).
          for (var k = 0; k < 25; k++) {
            await g.moveBy(const Offset(0, 4));
            await tester.pump(const Duration(milliseconds: 8));
          }

          expect(decoratorBuilds, decoratorAfterPickup);
          expect(item0Builds, item0AfterPickup);

          await g.up();
          await tester.pumpAndSettle();
        },
      );
    },
  );

  group(
    'P2 #11 — Loose header section drag, finiteness assertions & teardown',
    () {
      testWidgets('unpinned/loose header moves its whole section when '
          'headerDragMovesSection is true', (tester) async {
        final drops = <MzReorderDrop>[];
        final sliverKey = GlobalKey<MzSliverState>();

        await tester.pumpWidget(
          testHost([
            MzSliver(
              key: sliverKey,
              delegate: MzSliverChildBuilderDelegate(
                builder: (_, i) => SizedBox(
                  key: ValueKey('r$i'),
                  height: 50,
                  child: Row(
                    children: [
                      MzDragHandle(
                        key: ValueKey('h$i'),
                        child: const SizedBox(width: 30, height: 50),
                      ),
                      Expanded(child: Text('r$i')),
                    ],
                  ),
                ),
                childCount: 6,
                itemExtent: 50,
                itemKindBuilder: (i) => i == 0 || i == 3
                    ? const MzSliverItemKind.header(level: 0, pinned: false)
                    : MzSliverItemKind.item,
              ),
              reorder: MzReorderConfig(
                longPressEnabled: false,
                onReorder: drops.add,
              ),
            ),
          ]),
        );

        // Drag loose header 0 (section [0, 1, 2]) below section 1 ([3..5]).
        final g = await tester.startGesture(
          tester.getCenter(find.byKey(const ValueKey('h0'))),
        );
        await g.moveBy(const Offset(0, 260));
        await tester.pump();
        await g.up();
        await tester.pumpAndSettle();

        expect(drops, hasLength(1));
        expect(drops.single.fromIndex, 0);
        expect(drops.single.indices, [0, 1, 2]);
        expect(drops.single.toIndex, 3);
      });

      test('finiteness assertions on MzReorderMotion & MzProxyDecorators', () {
        expect(
          () => MzReorderMotion(autoScrollerVelocityScalar: double.infinity),
          throwsAssertionError,
        );
        expect(
          () => MzReorderMotion(autoScrollerVelocityScalar: double.nan),
          throwsAssertionError,
        );
        expect(
          () => MzProxyDecorators.elevatedWith(elevation: double.infinity),
          throwsAssertionError,
        );
        expect(
          () => MzProxyDecorators.elevatedWith(elevation: double.nan),
          throwsAssertionError,
        );
      });

      testWidgets('semantics toggle off clears bounds cache and dispose with '
          'enabled: false cleans up cleanly', (tester) async {
        final semantics = tester.ensureSemantics();
        final sliverKey = GlobalKey<MzSliverState>();
        await tester.pumpWidget(
          testHost([
            MzSliver(
              key: sliverKey,
              delegate: testIndexed(
                itemCount: 4,
                idAt: (i) => 'r$i',
                extentAt: (_) => 50,
                itemBuilder: (_, i) => SizedBox(height: 50, child: Text('r$i')),
              ),
              reorder: MzReorderConfig(enabled: false, onReorder: (_) {}),
            ),
          ]),
        );
        semantics.dispose();
        await tester.pump();
        await tester.pumpWidget(const SizedBox());
      });
    },
  );
}

void _runSection6() {
  testWidgets(
    'mid-drag config updates reset rejected gap, clear sectionDropIndicator, '
    'clear drop-into when disabled, and flush proxyDirty on auto-scroll',
    (tester) async {
      final sliverKey = GlobalKey<MzSliverState>();
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      var allowGap = true;
      var allowInto = true;
      var hasSectionIndicator = true;
      var sourceMode = MzDragSourceMode.hidden;
      ReorderItemProxyDecorator? decorator;
      late StateSetter update;

      final delegate = MzSliverChildBuilderDelegate(
        builder: (_, i) => SizedBox(
          key: ValueKey('cfg$i'),
          height: 50,
          child: Row(
            children: [
              MzDragHandle(
                key: ValueKey('cfgh$i'),
                child: const SizedBox(width: 30, height: 50),
              ),
              Text('cfg$i'),
            ],
          ),
        ),
        childCount: 20,
        itemExtent: 50,
        itemKindBuilder: (i) => i == 0 || i == 6
            ? const MzSliverItemKind.header(level: 0)
            : MzSliverItemKind.item,
      );

      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            update = setState;
            return MaterialApp(
              home: Scaffold(
                body: SizedBox(
                  width: 320,
                  height: 300,
                  child: CustomScrollView(
                    controller: scroll,
                    slivers: [
                      MzSliver(
                        key: sliverKey,
                        delegate: delegate,
                        reorder: MzReorderConfig(
                          longPressEnabled: false,
                          allowDropInto: allowInto,
                          dragSourceMode: sourceMode,
                          proxyDecorator: decorator,
                          canDropTo: (_) => allowGap,
                          sectionDropIndicator: hasSectionIndicator
                              ? (_) => const MzSectionDropIndicator()
                              : null,
                          onReorder: (_) {},
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      );

      final g = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('cfgh1'))),
      );
      await g.moveBy(const Offset(0, 20));
      await tester.pump();
      // Move to top edge of item 3 (y=152: outside middle half 162.5..187.5).
      await g.moveTo(const Offset(15, 152));
      await tester.pump();
      expect(sliverKey.currentState!.insertIndex, isNot(1));

      // 1. Reject current gap via canDropTo update -> resets gap to source.
      //    Also clear sectionDropIndicator (non-null -> null).
      update(() {
        allowGap = false;
        hasSectionIndicator = false;
      });
      await tester.pump();
      expect(sliverKey.currentState!.insertIndex, 1);

      // 2. Re-enable gap, hover middle of item 2 (y=125), then turn off
      //    allowDropInto & update proxyDecorator (marks proxyDirty).
      update(() => allowGap = true);
      await tester.pump();
      await g.moveTo(const Offset(15, 125));
      await tester.pump();
      expect(sliverKey.currentState!.currentDrop?.intoIndex, 2);

      // Move near bottom edge for auto-scroll while toggling decorator.
      update(() {
        allowInto = false;
        sourceMode = MzDragSourceMode.ghost;
        decorator = MzProxyDecorators.original;
      });
      await tester.pump();
      await g.moveTo(const Offset(15, 290));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 50));

      await g.up();
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'mid-drag data changes follow multi-item dragSetOf (MzIndexRange and '
    'List<int>) and pending drop-into during drop slide',
    (tester) async {
      // 1. Contiguous MzIndexRange dragSetOf followed across prefix insert.
      var items1 = ['a', 'b', 'c', 'd', 'e', 'f'];
      final drops1 = <MzReorderDrop>[];
      late StateSetter update1;
      final key1 = GlobalKey<MzSliverState>();

      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            update1 = setState;
            final snap = items1;
            return testHost([
              MzSliver(
                key: key1,
                delegate: testIndexed(
                  itemCount: snap.length,
                  idAt: (i) => snap[i],
                  extentAt: (_) => 50,
                  itemBuilder: (_, i) => Row(
                    key: ValueKey(snap[i]),
                    children: [
                      MzDragHandle(
                        key: ValueKey('rh:${snap[i]}'),
                        child: const SizedBox(width: 30, height: 50),
                      ),
                      Text(snap[i]),
                    ],
                  ),
                ),
                reorder: MzReorderConfig(
                  longPressEnabled: false,
                  dragSetOf: (i) => MzIndexRange(i, 2),
                  onReorder: drops1.add,
                ),
              ),
            ]);
          },
        ),
      );

      final g1 = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('rh:b'))),
      );
      await g1.moveBy(const Offset(0, 20));
      await tester.pump();
      // Insert 'z' before 'b' -> range [1, 2] shifts cleanly to [2, 3].
      update1(() => items1 = ['z', ...items1]);
      await tester.pump();
      await g1.moveBy(const Offset(0, 200));
      await tester.pump();
      await g1.up();
      await tester.pumpAndSettle();
      expect(drops1, hasLength(1));
      expect(drops1.single.indices, [2, 3]);

      // 2. Non-contiguous List<int> dragSetOf followed across prefix insert.
      var items2 = ['a', 'b', 'c', 'd', 'e', 'f'];
      final drops2 = <MzReorderDrop>[];
      late StateSetter update2;
      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            update2 = setState;
            final snap = items2;
            return testHost([
              MzSliver(
                delegate: testIndexed(
                  itemCount: snap.length,
                  idAt: (i) => snap[i],
                  extentAt: (_) => 50,
                  itemBuilder: (_, i) => Row(
                    key: ValueKey(snap[i]),
                    children: [
                      MzDragHandle(
                        key: ValueKey('nh:${snap[i]}'),
                        child: const SizedBox(width: 30, height: 50),
                      ),
                      Text(snap[i]),
                    ],
                  ),
                ),
                reorder: MzReorderConfig(
                  longPressEnabled: false,
                  dragSetOf: (i) => [i, i + 2],
                  onReorder: drops2.add,
                ),
              ),
            ]);
          },
        ),
      );

      final g2 = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('nh:b'))),
      );
      await g2.moveBy(const Offset(0, 20));
      await tester.pump();
      // Insert 'z' at 0 -> [1, 3] follows to [2, 4].
      update2(() => items2 = ['z', ...items2]);
      await tester.pump();
      await g2.moveBy(const Offset(0, 160));
      await tester.pump();
      await g2.up();
      await tester.pumpAndSettle();
      expect(drops2, hasLength(1));
      expect(drops2.single.indices, [2, 4]);

      // 3. Pending drop-into followed during drop-slide animation.
      var items3 = ['a', 'b', 'c', 'd', 'e'];
      final drops3 = <MzReorderDrop>[];
      late StateSetter update3;
      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            update3 = setState;
            final snap = items3;
            return testHost([
              MzSliver(
                delegate: testIndexed(
                  itemCount: snap.length,
                  idAt: (i) => snap[i],
                  extentAt: (_) => 50,
                  itemBuilder: (_, i) => Row(
                    key: ValueKey(snap[i]),
                    children: [
                      MzDragHandle(
                        key: ValueKey('ih:${snap[i]}'),
                        child: const SizedBox(width: 30, height: 50),
                      ),
                      Text(snap[i]),
                    ],
                  ),
                ),
                reorder: MzReorderConfig(
                  longPressEnabled: false,
                  allowDropInto: true,
                  onReorder: drops3.add,
                ),
              ),
            ]);
          },
        ),
      );

      final g3 = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('ih:a'))),
      );
      await g3.moveBy(const Offset(0, 20));
      await tester.pump();
      await g3.moveTo(tester.getCenter(find.byKey(const ValueKey('ih:c'))));
      await tester.pump(const Duration(milliseconds: 250));
      // Release to start drop-slide with pendingDrop.intoIndex == 2.
      await g3.up();
      await tester.pump(const Duration(milliseconds: 50));
      // Insert 'z' at 0 mid-slide -> pendingDrop.intoIndex shifts 2 -> 3.
      update3(() => items3 = ['z', ...items3]);
      await tester.pumpAndSettle();
      expect(drops3, hasLength(1));
      expect(drops3.single.intoIndex, 3);
    },
  );

  testWidgets(
    'mzReorderKey falls back to Scrollable axis when hostRenderer is absent '
    'and unregisterItem cancels when list shrinks past source',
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
              itemBuilder: (_, i) => Text('r$i'),
            ),
            reorder: MzReorderConfig(onReorder: (_) {}),
          ),
        ]),
      );
      final engine = MzReorderEngine(sliverKey.currentState!)
        ..attach(MzReorderConfig(onReorder: (_) {}));
      addTearDown(engine.dispose);
      final focus = FocusNode();
      addTearDown(focus.dispose);
      // Unmount sliver first so host.mounted == false -> hostRenderer == null.
      await tester.pumpWidget(const SizedBox());

      // Mount standalone MzReorderableItem inside a Scrollable without an
      // ancestor RenderMzSliver so mzReorderKey exercises Scrollable fallback.
      await tester.pumpWidget(
        MaterialApp(
          home: SingleChildScrollView(
            child: MzReorderableItem(
              key: const ValueKey('solo'),
              index: 0,
              kind: MzSliverItemKind.item,
              engine: engine,
              builder: (_) =>
                  Focus(focusNode: focus, child: const SizedBox(height: 50)),
            ),
          ),
        ),
      );
      focus.requestFocus();
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      final res = mzReorderKey(
        engine,
        const KeyDownEvent(
          physicalKey: PhysicalKeyboardKey.arrowDown,
          logicalKey: LogicalKeyboardKey.arrowDown,
          timeStamp: Duration.zero,
        ),
      );
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      expect(res, KeyEventResult.ignored);
    },
  );
}

void _runSection7() {
  testWidgets(
    'mid-drag layout switch (list with spacing -> grid) resyncs twoAxis, '
    'clears drop-into, and auto-scroll flushes proxyDirty',
    (tester) async {
      final sliverKey = GlobalKey<MzSliverState>();
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      MzSliverLayout layout = const MzListLayout(spacing: 8);
      ReorderItemProxyDecorator? decorator;
      late StateSetter update;
      final delegate = testIndexed(
        itemCount: 25,
        idAt: (i) => 'sw$i',
        extentAt: (_) => 50,
        itemBuilder: (_, i) => SizedBox(
          height: 50,
          child: Row(
            children: [
              MzDragHandle(
                key: ValueKey('swh$i'),
                child: const SizedBox(width: 30, height: 50),
              ),
              Text('sw$i'),
            ],
          ),
        ),
      );

      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            update = setState;
            return MaterialApp(
              home: Scaffold(
                body: SizedBox(
                  width: 320,
                  height: 300,
                  child: CustomScrollView(
                    controller: scroll,
                    slivers: [
                      MzSliver(
                        key: sliverKey,
                        layout: layout,
                        delegate: delegate,
                        reorder: MzReorderConfig(
                          longPressEnabled: false,
                          allowDropInto: true,
                          proxyDecorator: decorator,
                          onReorder: (_) {},
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      );

      // 1. Pick up item 0 in MzListLayout(spacing: 8), open gap (hits spacing),
      //    then hover middle of item 2 (drop-into).
      final g = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('swh0'))),
      );
      await g.moveBy(const Offset(0, 42));
      await tester.pump();
      await g.moveTo(const Offset(15, 141)); // middle of item 2 (y=116..166)
      await tester.pump();

      // 2. Switch layout from list -> grid mid-drag (hits _syncSessionLayout).
      update(
        () => layout = const MzGridLayout(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            mainAxisExtent: 60,
          ),
        ),
      );
      await tester.pump();
      expect(sliverKey.currentState!.isDragging, isTrue);

      // 3. Move near bottom edge to start auto-scroll, then mark proxyDirty
      //    WITHOUT moving pointer so _onAutoScrolled flushes proxyDirty!
      await g.moveTo(const Offset(15, 290));
      await tester.pump(const Duration(milliseconds: 20));
      update(() => decorator = MzProxyDecorators.original);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      await tester.pump(const Duration(milliseconds: 80));

      await g.up();
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'scrolled-off empty _items falls back to host.context on mode change, '
    'and section drag follows prefix insert',
    (tester) async {
      final scroll = ScrollController(initialScrollOffset: 1200);
      addTearDown(scroll.dispose);
      var mode = MzDragSourceMode.hidden;
      late StateSetter update;
      final delegate = testIndexed(
        itemCount: 4,
        idAt: (i) => 'off$i',
        extentAt: (_) => 50,
        itemBuilder: (_, i) => Row(
          children: [
            MzDragHandle(
              key: ValueKey('offh$i'),
              child: const SizedBox(width: 30, height: 50),
            ),
            Text('off$i'),
          ],
        ),
      );

      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            update = setState;
            return MaterialApp(
              home: Scaffold(
                body: SizedBox(
                  width: 320,
                  height: 300,
                  child: CustomScrollView(
                    controller: scroll,
                    scrollCacheExtent: const ScrollCacheExtent.pixels(0),
                    slivers: [
                      const SliverToBoxAdapter(child: SizedBox(height: 1200)),
                      MzSliver(
                        delegate: delegate,
                        reorder: MzReorderConfig(
                          longPressEnabled: false,
                          dragSourceMode: mode,
                          onReorder: (_) {},
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      );

      final g = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('offh0'))),
      );
      await g.moveBy(const Offset(0, 20));
      await tester.pump();
      // Jump to top so MzSliver unmounts every item (_items.isEmpty).
      scroll.jumpTo(0);
      await tester.pump();
      update(() => mode = MzDragSourceMode.ghost);
      await tester.pump();
      await g.up();
      await tester.pumpAndSettle();

      // Section drag follows prefix insert (_followDragSet sectionEnd != null).
      var rows = <(String, bool)>[
        ('h0', true),
        ('a0', false),
        ('h1', true),
        ('a1', false),
      ];
      final sectionDrops = <MzReorderDrop>[];
      late StateSetter updateSec;
      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            updateSec = setState;
            final snap = rows;
            return testHost([
              MzSliver(
                delegate: testIndexed(
                  itemCount: snap.length,
                  idAt: (i) => snap[i].$1,
                  kindAt: (i) =>
                      snap[i].$2 ? TestRowKind.header : TestRowKind.item,
                  extentAt: (_) => 50,
                  itemBuilder: (_, i) => SizedBox(
                    height: 50,
                    child: Row(
                      children: [
                        MzDragHandle(
                          key: ValueKey('sh:${snap[i].$1}'),
                          child: const SizedBox(width: 30, height: 50),
                        ),
                        Text(snap[i].$1),
                      ],
                    ),
                  ),
                ),
                reorder: MzReorderConfig(
                  longPressEnabled: false,
                  onReorder: sectionDrops.add,
                ),
              ),
            ]);
          },
        ),
      );

      final gs = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('sh:h0'))),
      );
      await gs.moveBy(const Offset(0, 20));
      await tester.pump();
      updateSec(() => rows = [('hz', true), ('az', false), ...rows]);
      await tester.pump();
      await gs.moveBy(const Offset(0, 220));
      await tester.pump();
      await gs.up();
      await tester.pumpAndSettle();
      expect(sectionDrops, hasLength(1));
      expect(sectionDrops.single.indices, [2, 3]);
    },
  );

  testWidgets(
    'masonry auto-scroll mounts new items mid-drag and canDropTo cancel '
    'during reflow is safe',
    (tester) async {
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      final sliverKey = GlobalKey<MzSliverState>();
      var cancelOnDropCheck = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 300,
              height: 250,
              child: CustomScrollView(
                controller: scroll,
                slivers: [
                  MzSliver(
                    key: sliverKey,
                    layout: MzMasonryLayout.count(crossAxisCount: 2),
                    delegate: testIndexed(
                      itemCount: 30,
                      idAt: (i) => 'ma$i',
                      itemBuilder: (_, i) => SizedBox(
                        height: 60 + (i % 3) * 20,
                        child: MzDragHandle(
                          key: ValueKey('mah$i'),
                          child: Center(child: Text('ma$i')),
                        ),
                      ),
                    ),
                    reorder: MzReorderConfig(
                      longPressEnabled: false,
                      canDropTo: (_) {
                        if (cancelOnDropCheck) {
                          sliverKey.currentState?.cancelReorder();
                          return false;
                        }
                        return true;
                      },
                      onReorder: (_) {},
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      // Auto-scroll masonry mid-drag so new tiles mount with reflowShifts.
      final g = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('mah0'))),
      );
      await g.moveBy(const Offset(160, 40));
      await tester.pump();
      await g.moveTo(const Offset(150, 240));
      for (var k = 0; k < 8; k++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await g.up();
      await tester.pumpAndSettle();

      // Cancel inside canDropTo during masonry reflow refinement.
      cancelOnDropCheck = true;
      final g2 = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('mah4'))),
      );
      await g2.moveTo(tester.getCenter(find.byKey(const ValueKey('mah7'))));
      await tester.pump();
      expect(sliverKey.currentState!.isDragging, isFalse);
      await g2.up();
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'non-previewing 2-axis layout in ghost mode uses twoAxisShiftDelta and '
    'unpinned drop landing',
    (tester) async {
      final drops = <MzReorderDrop>[];
      await tester.pumpWidget(
        testHost([
          MzSliver(
            layout: const _NoPreviewGridLayout(),
            delegate: testIndexed(
              itemCount: 6,
              idAt: (i) => 'np$i',
              extentAt: (_) => 70,
              itemBuilder: (_, i) => MzDragHandle(
                key: ValueKey('nph$i'),
                child: Center(child: Text('np$i')),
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
        tester.getCenter(find.byKey(const ValueKey('nph0'))),
      );
      await g.moveTo(tester.getCenter(find.byKey(const ValueKey('nph4'))));
      await tester.pump();
      await g.up();
      await tester.pumpAndSettle();
      expect(drops, hasLength(1));
      expect(drops.single.toIndex, 4);
    },
  );

  testWidgets(
    'MzDragSourceMode.hidden preserves child StatefulWidget state on pickup, '
    'mid-drag mode toggle, and drop without rebuilding row content',
    (tester) async {
      final sliverKey = GlobalKey<MzSliverState>();
      final initCounts = <String, int>{};
      final items = ['s0', 's1', 's2', 's3'];
      var mode = MzDragSourceMode.hidden;
      late StateSetter update;

      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            update = setState;
            return testHost([
              MzSliver(
                key: sliverKey,
                delegate: testIndexed(
                  itemCount: items.length,
                  idAt: (i) => items[i],
                  extentAt: (_) => 50,
                  itemBuilder: (_, i) => _StatefulCounterRow(
                    key: ValueKey('row:${items[i]}'),
                    id: items[i],
                    onInit: () =>
                        initCounts[items[i]] = (initCounts[items[i]] ?? 0) + 1,
                  ),
                ),
                reorder: MzReorderConfig(
                  longPressEnabled: false,
                  dragSourceMode: mode,
                  onReorder: (drop) => setState(() {
                    items.insert(drop.toIndex, items.removeAt(drop.fromIndex));
                  }),
                ),
              ),
            ]);
          },
        ),
      );

      final sourceFinder = find.descendant(
        of: find.byType(MzReorderableItem),
        matching: find.byKey(const ValueKey('row:s1')),
      );
      final stateBefore = tester.state<_StatefulCounterRowState>(sourceFinder)
        ..bump();
      await tester.pump();
      expect(stateBefore.count, 1);
      expect(initCounts['s1'], 1);

      final renderSliver = tester.renderObject<RenderMzSliver>(
        find.byType(MzSliver),
      );
      expect(renderSliver.paintsChild(renderSliver.itemChildren[1]!), isTrue);

      // Pick up s1 in default hidden mode and cross s2's midpoint.
      final g = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('handle:s1'))),
      );
      await g.moveBy(const Offset(0, 35));
      await tester.pump();
      expect(sliverKey.currentState!.isDragging, isTrue);

      // Source row is hidden at renderer level, NOT unmounted!
      expect(renderSliver.paintsChild(renderSliver.itemChildren[1]!), isFalse);
      expect(
        tester.state<_StatefulCounterRowState>(sourceFinder),
        same(stateBefore),
      );
      expect(stateBefore.count, 1);

      // Toggling hidden -> ghost -> hidden mid-drag keeps the exact same State.
      update(() => mode = MzDragSourceMode.ghost);
      await tester.pump();
      expect(renderSliver.paintsChild(renderSliver.itemChildren[1]!), isTrue);
      update(() => mode = MzDragSourceMode.hidden);
      await tester.pump();
      expect(renderSliver.paintsChild(renderSliver.itemChildren[1]!), isFalse);
      expect(
        tester.state<_StatefulCounterRowState>(sourceFinder),
        same(stateBefore),
      );

      // Drop s1 at index 2 — State instance and count survive the reorder!
      await g.up();
      await tester.pumpAndSettle();
      expect(items, ['s0', 's2', 's1', 's3']);
      expect(
        tester.state<_StatefulCounterRowState>(sourceFinder),
        same(stateBefore),
      );
      expect(stateBefore.count, 1);
      expect(renderSliver.paintsChild(renderSliver.itemChildren[2]!), isTrue);
    },
  );

  testWidgets(
    'moveItem and moveSection assert while dragging and do not fire moves',
    (tester) async {
      final sliverKey = GlobalKey<MzSliverState>();
      final drops = <MzReorderDrop>[];
      await tester.pumpWidget(
        testHost([
          MzSliver(
            key: sliverKey,
            delegate: testIndexed(
              itemCount: 4,
              idAt: (i) => 'm$i',
              extentAt: (_) => 50,
              kindAt: (i) =>
                  i == 0 || i == 2 ? TestRowKind.header : TestRowKind.item,
              itemBuilder: (_, i) => MzDragHandle(
                key: ValueKey('mh$i'),
                child: SizedBox(height: 50, child: Text('m$i')),
              ),
            ),
            reorder: MzReorderConfig(
              longPressEnabled: false,
              onReorder: drops.add,
            ),
          ),
        ]),
      );

      final g = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('mh1'))),
      );
      await g.moveBy(const Offset(0, 20));
      await tester.pump();
      expect(sliverKey.currentState!.isDragging, isTrue);

      expect(
        () => sliverKey.currentState!.moveItem(1, 3),
        throwsAssertionError,
      );
      expect(
        () => sliverKey.currentState!.moveSection(0, 2),
        throwsAssertionError,
      );
      expect(drops, isEmpty);

      await g.up();
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    're-entrant cancelReorder inside canDropTo does not poison _gapAccepted or '
    '_intoAccepted caches for the next drag',
    (tester) async {
      final sliverKey = GlobalKey<MzSliverState>();
      var cancelOnGap = true;
      final drops = <MzReorderDrop>[];
      await tester.pumpWidget(
        testHost([
          MzSliver(
            key: sliverKey,
            delegate: testIndexed(
              itemCount: 4,
              idAt: (i) => 'p$i',
              extentAt: (_) => 50,
              itemBuilder: (_, i) => MzDragHandle(
                key: ValueKey('ph$i'),
                child: SizedBox(height: 50, child: Text('p$i')),
              ),
            ),
            reorder: MzReorderConfig(
              longPressEnabled: false,
              canDropTo: (_) {
                if (cancelOnGap) {
                  sliverKey.currentState?.cancelReorder();
                  return false;
                }
                return true;
              },
              onReorder: drops.add,
            ),
          ),
        ]),
      );

      // Drag 1: canDropTo cancels and returns false for gap 2 (proxy bottom at
      // y=85 crosses item 1's midpoint y=75).
      final g1 = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('ph0'))),
      );
      await g1.moveBy(const Offset(0, 35));
      await tester.pump();
      expect(sliverKey.currentState!.isDragging, isFalse);
      await g1.up();
      await tester.pumpAndSettle();

      // Drag 2: gap 2 must be re-queried and accepted (cache not poisoned!).
      cancelOnGap = false;
      final g2 = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('ph0'))),
      );
      await g2.moveBy(const Offset(0, 35));
      await tester.pump();
      expect(sliverKey.currentState!.isDragging, isTrue);
      await g2.up();
      await tester.pumpAndSettle();
      expect(drops, hasLength(1));
      expect(drops.single.toIndex, 1);
    },
  );

  testWidgets(
    'mid-drag dataVersion bump on lazy-indexed delegate keeps drag alive '
    'across reentrant readItems in _followRows',
    (tester) async {
      final sliverKey = GlobalKey<MzSliverState>();
      final items = List.generate(100, (i) => i);
      final drops = <MzReorderDrop>[];
      final ends = <MzReorderEnd>[];
      var version = 0;
      late StateSetter setHost;

      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            setHost = setState;
            return testHost([
              MzSliver(
                key: sliverKey,
                delegate: MzSliverChildBuilderDelegate(
                  childCount: items.length,
                  dataVersion: version,
                  itemKindBuilder: (_) => MzSliverItemKind.item,
                  findChildIndexCallback: (key) {
                    if (key is ValueKey<int>) return items.indexOf(key.value);
                    return null;
                  },
                  builder: (_, i) => SizedBox(
                    key: ValueKey<int>(items[i]),
                    height: 50,
                    child: Row(
                      children: [
                        MzDragHandle(
                          key: ValueKey('lazy-h-${items[i]}'),
                          child: const SizedBox(width: 40, height: 50),
                        ),
                        Text('row ${items[i]}'),
                      ],
                    ),
                  ),
                ),
                reorder: MzReorderConfig(
                  longPressEnabled: false,
                  onReorder: drops.add,
                  onReorderEnd: ends.add,
                ),
              ),
            ]);
          },
        ),
      );

      final gesture = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('lazy-h-2'))),
      );
      await tester.pump();
      await gesture.moveBy(const Offset(0, 60));
      await tester.pump();
      expect(sliverKey.currentState!.isDragging, isTrue);

      // Replacing dataVersion creates an unread lazy index; _followRows reads
      // the dragged row via _ensureRead (triggering a reentrant
      // _onIndexReplaced) and must still record the post-read index as
      // session.shownIndex.
      setHost(() => version++);
      await tester.pump();
      expect(sliverKey.currentState!.isDragging, isTrue);

      await gesture.moveBy(const Offset(0, 60));
      await tester.pump();
      expect(sliverKey.currentState!.isDragging, isTrue);

      await gesture.up();
      await tester.pumpAndSettle();
      expect(drops, hasLength(1));
      expect(ends, hasLength(1));
      expect(ends.single.cancelled, isFalse);
      expect(ends.single.drop, isNotNull);
    },
  );
}

class _StatefulCounterRow extends StatefulWidget {
  const _StatefulCounterRow({
    required this.id,
    required this.onInit,
    super.key,
  });

  final String id;
  final VoidCallback onInit;

  @override
  State<_StatefulCounterRow> createState() => _StatefulCounterRowState();
}

class _StatefulCounterRowState extends State<_StatefulCounterRow> {
  int count = 0;

  void bump() => setState(() => count++);

  @override
  void initState() {
    super.initState();
    widget.onInit();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 50,
    child: Row(
      children: [
        MzDragHandle(
          key: ValueKey('handle:${widget.id}'),
          child: const SizedBox(width: 30, height: 50),
        ),
        Text('${widget.id}:$count'),
      ],
    ),
  );
}

final class _NoPreviewGridLayout extends MzSliverLayout {
  const _NoPreviewGridLayout();

  static const _inner = MzGridLayout(
    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: 3,
      mainAxisExtent: 70,
    ),
  );

  @override
  bool get supportsTwoAxisReorder => true;

  @override
  double computeLayout({
    required SliverConstraints constraints,
    required TextDirection textDirection,
    required int itemCount,
    required MzItemExtentSource items,
    required MzItemLayoutSink sink,
  }) => _inner.computeLayout(
    constraints: constraints,
    textDirection: textDirection,
    itemCount: itemCount,
    items: items,
    sink: sink,
  );

  @override
  bool shouldRelayout(covariant MzSliverLayout oldLayout) => false;
}
