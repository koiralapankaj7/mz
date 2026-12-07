// Tests for lib/src/reorder/handle.dart:
// MzDragHandle (immediate-drag pickup) and MzDragHandle.longPress.
// Both widgets walk to the enclosing `MzReorderableItem` State via
// `findAncestorStateOfType`; outside that context they pass through
// the `child` verbatim.

// ignore_for_file: public_member_api_docs

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart' show MouseTrackerAnnotation;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';

import '../support/test_pinned_section_list_view.dart';
import '../support/test_rows.dart';
import '../support/test_widgets.dart';

/// Builds a list with an item containing both an [MzDragHandle] and
/// an [MzDragHandle.longPress]; useful for verifying that the handle's
/// gesture wiring fires the drag controller when reorder is enabled.
Future<void> _pumpWithHandles(
  WidgetTester tester, {
  required MzReorderConfig? reorder,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: viewportWidth,
          height: viewportHeight,
          child: MzPinnedSectionListView(
            reorder: reorder,
            items: [
              TestRow.item(
                id: 'a',
                extent: 60,
                builder: (_) => const Row(
                  children: [
                    MzDragHandle(
                      key: ValueKey('imm'),
                      child: SizedBox(width: 32, height: 32),
                    ),
                    MzDragHandle.longPress(
                      key: ValueKey('lp'),
                      child: SizedBox(width: 32, height: 32),
                    ),
                    Expanded(child: TestFixedItem(label: 'row', height: 60)),
                  ],
                ),
              ),
              TestRow.item(
                id: 'b',
                extent: 60,
                builder: (_) => const TestFixedItem(label: 'b', height: 60),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

/// The mouse cursor the drag handle keyed [key] shows, or null while it
/// is inert (no mouse annotation): the handle is one render object, a
/// listener and a mouse region in one, the same whether or not it picks up.
MouseCursor? _cursorOf(WidgetTester tester, Key key) {
  final box = tester.renderObject(
    find
        .descendant(
          of: find.byKey(key),
          matching: find.byWidgetPredicate(
            (w) => w.runtimeType.toString() == '_MzHandleBox',
          ),
        )
        .first,
  );
  final annotation = box as MouseTrackerAnnotation;
  return annotation.validForMouseTracker ? annotation.cursor : null;
}

void main() {
  group('MzDragHandle — no ancestor', () {
    testWidgets(
      'without a ReorderableItem ancestor renders the child verbatim',
      (tester) async {
        const childKey = Key('plain-child');
        const outerKey = Key('outer');
        await tester.pumpWidget(
          const MaterialApp(
            home: MzDragHandle(
              key: outerKey,
              child: SizedBox(key: childKey, width: 30, height: 30),
            ),
          ),
        );
        expect(find.byKey(childKey), findsOneWidget);
        // Pass-through: no cursor, nothing listened to.
        expect(_cursorOf(tester, outerKey), isNull);
      },
    );
  });

  group('MzDragHandle.longPress — no ancestor', () {
    testWidgets(
      'without a ReorderableItem ancestor renders the child verbatim',
      (tester) async {
        const childKey = Key('lp-child');
        const outerKey = Key('lp-outer');
        await tester.pumpWidget(
          const MaterialApp(
            home: MzDragHandle.longPress(
              key: outerKey,
              child: SizedBox(key: childKey, width: 30, height: 30),
            ),
          ),
        );
        expect(find.byKey(childKey), findsOneWidget);
        expect(_cursorOf(tester, outerKey), isNull);
      },
    );
  });

  group(
    'MzDragHandle / MzDragHandle.longPress — inside list, reorder disabled',
    () {
      testWidgets('controller is null → handles stay inert (pass-through)', (
        tester,
      ) async {
        await _pumpWithHandles(tester, reorder: null);

        // Handles are rendered (the StatelessWidget itself), but since
        // controller is null both build paths return `child` directly:
        // no MouseRegion wrap is inserted by the handle.
        expect(find.byKey(const ValueKey('imm')), findsOneWidget);
        expect(find.byKey(const ValueKey('lp')), findsOneWidget);
        expect(_cursorOf(tester, const ValueKey('imm')), isNull);
      });
    },
  );

  group('disabled handles', () {
    testWidgets('build their child alone and pick nothing up', (tester) async {
      final controller = GlobalKey<MzSliverState>();
      await tester.pumpWidget(
        MaterialApp(
          home: CustomScrollView(
            slivers: [
              MzSliver(
                delegate: testIndexed(
                  itemCount: 3,
                  idAt: (i) => 'r$i',
                  extentAt: (_) => 60,
                  itemBuilder: (_, i) => Row(
                    children: [
                      MzDragHandle(
                        key: ValueKey('imm$i'),
                        enabled: false,
                        child: const SizedBox(width: 32, height: 32),
                      ),
                      MzDragHandle.longPress(
                        key: ValueKey('lp$i'),
                        enabled: false,
                        child: const SizedBox(width: 32, height: 32),
                      ),
                      Expanded(child: Text('r$i')),
                    ],
                  ),
                ),
                reorder: MzReorderConfig(
                  longPressEnabled: false,
                  onReorder: (_) {},
                ),
                key: controller,
              ),
            ],
          ),
        ),
      );
      for (final key in ['imm1', 'lp1']) {
        expect(_cursorOf(tester, ValueKey(key)), isNull);
      }
      final gesture = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('imm1'))),
      );
      await gesture.moveBy(const Offset(0, 40));
      await tester.pump();
      expect(controller.currentState!.isDragging, isFalse);
      await gesture.up();
      await tester.pumpAndSettle();
    });
  });

  group('MzDragHandle — inside list, reorder enabled', () {
    testWidgets('shows the grab cursor and routes pointer down', (
      tester,
    ) async {
      final controller = GlobalKey<MzSliverState>();
      var startCount = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: viewportWidth,
              height: viewportHeight,
              child: MzPinnedSectionListView(
                reorder: MzReorderConfig(
                  onReorder: (_) {},
                  onReorderStart: (_) => startCount++,
                ),
                reorderController: controller,
                items: [
                  for (var i = 0; i < 3; i++)
                    TestRow.item(
                      id: 'i$i',
                      extent: 60,
                      builder: (_) => Container(
                        key: ValueKey('tile:i$i'),
                        height: 60,
                        color: Colors.white,
                        child: Row(
                          children: [
                            MzDragHandle(
                              child: Container(
                                key: ValueKey('handle:i$i'),
                                width: 24,
                                height: 24,
                                color: Colors.grey,
                              ),
                            ),
                            Expanded(child: Text('i$i')),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // No cursor on the handle: the grab default, now that the
      // MzReorderableItem ancestor exists.
      final box = tester.renderObject(
        find
            .ancestor(
              of: find.byKey(const ValueKey('handle:i0')),
              matching: find.byWidgetPredicate(
                (w) => w.runtimeType.toString() == '_MzHandleBox',
              ),
            )
            .first,
      );
      expect((box as MouseTrackerAnnotation).cursor, SystemMouseCursors.grab);

      // Pointer-down on the handle starts the drag immediately
      // once we cross the gesture slop.
      final gesture = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('handle:i0'))),
      );
      await gesture.moveBy(const Offset(0, 20));
      await tester.pump(const Duration(milliseconds: 16));
      expect(controller.currentState!.isDragging, isTrue);
      expect(startCount, 1);

      await gesture.up();
      await tester.pumpAndSettle();
      expect(controller.currentState!.isDragging, isFalse);
    });

    testWidgets('supportedDevices leaves other pointers to the list', (
      tester,
    ) async {
      final controller = GlobalKey<MzSliverState>();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: viewportWidth,
              height: viewportHeight,
              child: MzPinnedSectionListView(
                reorder: MzReorderConfig(
                  onReorder: (_) {},
                  longPressEnabled: false,
                ),
                reorderController: controller,
                items: [
                  for (var i = 0; i < 3; i++)
                    TestRow.item(
                      id: 'i$i',
                      extent: 60,
                      builder: (_) => MzDragHandle(
                        supportedDevices: const {PointerDeviceKind.mouse},
                        child: SizedBox(
                          key: ValueKey('row:i$i'),
                          height: 60,
                          child: Text('i$i'),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      Future<void> drag(PointerDeviceKind kind) async {
        final gesture = await tester.startGesture(
          tester.getCenter(find.byKey(const ValueKey('row:i0'))),
          kind: kind,
        );
        await gesture.moveBy(const Offset(0, 20));
        await tester.pump(const Duration(milliseconds: 16));
        final dragging = controller.currentState!.isDragging;
        await gesture.up();
        await tester.pumpAndSettle();
        expect(dragging, kind == PointerDeviceKind.mouse, reason: kind.name);
      }

      await drag(PointerDeviceKind.touch);
      await drag(PointerDeviceKind.stylus);
      await drag(PointerDeviceKind.mouse);
    });

    testWidgets('a tap another recognizer won leaves no pickup behind: a '
        'later press with the same pointer id still drags', (tester) async {
      final controller = GlobalKey<MzSliverState>();
      var taps = 0;
      var starts = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: viewportWidth,
              height: viewportHeight,
              child: MzPinnedSectionListView(
                reorder: MzReorderConfig(
                  onReorder: (_) {},
                  onReorderStart: (_) => starts++,
                ),
                reorderController: controller,
                items: [
                  for (var i = 0; i < 3; i++)
                    TestRow.item(
                      id: 'i$i',
                      extent: 60,
                      builder: (_) => MzDragHandle(
                        // A row that also takes taps, as a selecting
                        // table row does: the tap wins the click's arena.
                        child: GestureDetector(
                          onTap: () => taps++,
                          child: SizedBox(
                            key: ValueKey('row:i$i'),
                            height: 60,
                            child: Text('i$i'),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // One gesture, so both presses carry the same pointer id.
      final gesture = await tester.createGesture();
      await gesture.down(
        tester.getCenter(find.byKey(const ValueKey('row:i2'))),
      );
      await gesture.up();
      await tester.pump(const Duration(milliseconds: 500));
      expect(taps, 1);

      await gesture.down(
        tester.getCenter(find.byKey(const ValueKey('row:i0'))),
      );
      for (var i = 0; i < 4; i++) {
        await gesture.moveBy(const Offset(0, 10));
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(controller.currentState!.isDragging, isTrue);
      expect(starts, 1);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(controller.currentState!.isDragging, isFalse);
    });

    testWidgets('a handle shows its own cursor', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: viewportWidth,
              height: viewportHeight,
              child: MzPinnedSectionListView(
                reorder: MzReorderConfig(onReorder: (_) {}),
                items: [
                  TestRow.item(
                    id: 'a',
                    extent: 40,
                    builder: (_) => const MzDragHandle(
                      key: ValueKey('imm'),
                      cursor: SystemMouseCursors.move,
                      child: SizedBox(width: 24, height: 24),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(_cursorOf(tester, const ValueKey('imm')), SystemMouseCursors.move);
    });

    testWidgets(
      'falls back to SystemMouseCursors.grab when nothing overrides',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: viewportWidth,
                height: viewportHeight,
                child: MzPinnedSectionListView(
                  reorder: MzReorderConfig(onReorder: (_) {}),
                  items: [
                    TestRow.item(
                      id: 'a',
                      extent: 40,
                      builder: (_) => const MzDragHandle(
                        key: ValueKey('imm'),
                        child: SizedBox(width: 24, height: 24),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(
          _cursorOf(tester, const ValueKey('imm')),
          SystemMouseCursors.grab,
        );
      },
    );
  });

  group('MzDragHandle.longPress — inside list, reorder enabled', () {
    testWidgets('no cursor override / no config cursor → no mouse annotation', (
      tester,
    ) async {
      await _pumpWithHandles(
        tester,
        reorder: MzReorderConfig(onReorder: (_) {}),
      );
      // MzDragHandle.longPress shows a cursor only when it has one:
      // with none, no mouse annotation.
      expect(_cursorOf(tester, const ValueKey('lp')), isNull);
    });

    testWidgets('shows the cursor the handle has', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: viewportWidth,
              height: viewportHeight,
              child: MzPinnedSectionListView(
                reorder: MzReorderConfig(onReorder: (_) {}),
                items: [
                  TestRow.item(
                    id: 'a',
                    extent: 40,
                    builder: (_) => const MzDragHandle.longPress(
                      key: ValueKey('lp'),
                      cursor: SystemMouseCursors.click,
                      child: SizedBox(width: 24, height: 24),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(_cursorOf(tester, const ValueKey('lp')), SystemMouseCursors.click);
    });

    testWidgets(
      'long-press on handle drives onReorderStart through the controller',
      (tester) async {
        var pickupCount = 0;
        await _pumpWithHandles(
          tester,
          reorder: MzReorderConfig(
            onReorder: (_) {},
            onReorderStart: (_) => pickupCount++,
          ),
        );

        final gesture = await tester.startGesture(
          tester.getCenter(find.byKey(const ValueKey('lp'))),
        );
        // Hold past the platform long-press timeout, then move so the
        // recognizer transitions to accepted.
        await tester.pump(const Duration(milliseconds: 600));
        await gesture.moveBy(const Offset(0, 6));
        await tester.pump();
        await gesture.up();
        await tester.pump();
        expect(pickupCount, greaterThanOrEqualTo(1));
      },
    );
  });

  // Audit 4 CORE-L2: a row's shape is the same whether or not its list's
  // reorder is on, and a handle's whether or not it picks up, so turning
  // reorder on and off (MzReorderConfig.enabled) keeps the row's state (an
  // open field, its undo history). Giving or removing the configuration
  // itself changes the row's widget (a reorder wrapper only with reorder,
  // as SliverReorderableList wraps its items and SliverList does not), so
  // the rows mount again, as a new addRepaintBoundaries does (wave 4, W8).
  testWidgets('turning reorder on and off keeps the rows and handles', (
    tester,
  ) async {
    MzReorderConfig? reorder = MzReorderConfig(
      enabled: false,
      onReorder: (_) {},
    );
    late StateSetter update;
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: StatefulBuilder(
            builder: (context, setState) {
              update = setState;
              return CustomScrollView(
                slivers: [
                  MzSliver(
                    delegate: testIndexed(
                      itemCount: 3,
                      idAt: (i) => 'r$i',
                      extentAt: (_) => 60,
                      itemBuilder: (_, i) => Row(
                        children: [
                          MzDragHandle(
                            child: SizedBox(
                              width: 120,
                              child: TextField(key: ValueKey('f$i')),
                            ),
                          ),
                        ],
                      ),
                    ),
                    reorder: reorder,
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
    final before = tester.state(find.byKey(const ValueKey('f1')));
    for (final config in [
      MzReorderConfig(onReorder: (_) {}),
      MzReorderConfig(enabled: false, onReorder: (_) {}),
      MzReorderConfig(onReorder: (_) {}),
    ]) {
      update(() => reorder = config);
      await tester.pump();
      expect(tester.state(find.byKey(const ValueKey('f1'))), same(before));
    }
    // Removing the configuration mounts the rows again, without reorder
    // wrappers, and giving one back mounts them again with them.
    update(() => reorder = null);
    await tester.pump();
    final without = tester.state(find.byKey(const ValueKey('f1')));
    expect(without, isNot(same(before)));
    update(() => reorder = MzReorderConfig(onReorder: (_) {}));
    await tester.pump();
    expect(
      tester.state(find.byKey(const ValueKey('f1'))),
      isNot(same(without)),
    );
  });

  group('MzDragHandle.longPress supportedDevices & diagnostics', () {
    testWidgets('longPress supportedDevices rejects touch and accepts mouse', (
      tester,
    ) async {
      final controller = GlobalKey<MzSliverState>();
      var starts = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: CustomScrollView(
            slivers: [
              MzSliver(
                key: controller,
                delegate: testIndexed(
                  itemCount: 3,
                  idAt: (i) => 'r$i',
                  extentAt: (_) => 60,
                  itemBuilder: (_, i) => MzDragHandle.longPress(
                    key: ValueKey('lp-dev-$i'),
                    supportedDevices: const {PointerDeviceKind.mouse},
                    child: SizedBox(height: 60, child: Text('r$i')),
                  ),
                ),
                reorder: MzReorderConfig(
                  longPressEnabled: false,
                  onReorder: (_) {},
                  onReorderStart: (_) => starts++,
                ),
              ),
            ],
          ),
        ),
      );

      final center = tester.getCenter(find.byKey(const ValueKey('lp-dev-0')));
      // Touch pointer is rejected.
      final touch = await tester.startGesture(center);
      await tester.pump(const Duration(milliseconds: 600));
      await touch.moveBy(const Offset(0, 60));
      await tester.pump();
      expect(controller.currentState!.isDragging, isFalse);
      expect(starts, 0);
      await touch.up();
      await tester.pump();

      // Mouse pointer is accepted.
      final mouse = await tester.startGesture(
        center,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump(const Duration(milliseconds: 600));
      await mouse.moveBy(const Offset(0, 60));
      await tester.pump();
      expect(controller.currentState!.isDragging, isTrue);
      expect(starts, 1);
      await mouse.up();
      await tester.pumpAndSettle();
    });

    test('MzDragHandle & MzOverlayDragHandle diagnostics and assertions', () {
      const h = MzDragHandle.longPress(
        enabled: false,
        cursor: SystemMouseCursors.click,
        supportedDevices: {PointerDeviceKind.mouse},
        child: SizedBox(),
      );
      expect(h.toStringShort(), contains('MzDragHandle'));
      final desc = h.toDiagnosticsNode().toStringDeep();
      expect(desc, contains('disabled'));
      expect(desc, contains('long press'));
      expect(desc, contains('supportedDevices'));

      const overlay = MzOverlayDragHandle(
        start: 12,
        enabled: false,
        cursor: SystemMouseCursors.grab,
        handle: SizedBox(),
        child: SizedBox(),
      );
      final oDesc = overlay.toDiagnosticsNode().toStringDeep();
      expect(oDesc, contains('start: 12.0'));
      expect(oDesc, contains('disabled'));

      expect(
        () => MzOverlayDragHandle(
          start: -1,
          handle: const SizedBox(),
          child: const SizedBox(),
        ),
        throwsAssertionError,
      );
      expect(
        () => MzOverlayDragHandle(
          start: double.infinity,
          handle: const SizedBox(),
          child: const SizedBox(),
        ),
        throwsAssertionError,
      );
      expect(
        () => MzOverlayDragHandle(
          start: double.nan,
          handle: const SizedBox(),
          child: const SizedBox(),
        ),
        throwsAssertionError,
      );
    });

    testWidgets('MzOverlayDragHandle picks up item and MzDragHandle activates '
        'on GlobalKey reparent', (tester) async {
      final controller = GlobalKey<MzSliverState>();
      final handleKey = GlobalKey();
      var owner = 0;
      late StateSetter update;
      var started = -1;
      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) {
              update = setState;
              return CustomScrollView(
                slivers: [
                  MzSliver(
                    key: controller,
                    delegate: testIndexed(
                      itemCount: 3,
                      idAt: (i) => 'r$i',
                      extentAt: (_) => 60,
                      itemBuilder: (_, i) => i == 2
                          ? const MzOverlayDragHandle(
                              start: 4,
                              handle: SizedBox(
                                key: ValueKey('ov2'),
                                width: 24,
                                height: 60,
                              ),
                              child: SizedBox(
                                height: 60,
                                child: Align(
                                  alignment: Alignment.centerRight,
                                  child: Text('r2'),
                                ),
                              ),
                            )
                          : Row(
                              children: [
                                if (i == owner)
                                  MzDragHandle(
                                    key: handleKey,
                                    child: const SizedBox(
                                      width: 24,
                                      height: 60,
                                    ),
                                  ),
                                Expanded(child: Text('r$i')),
                              ],
                            ),
                    ),
                    reorder: MzReorderConfig(
                      longPressEnabled: false,
                      onReorder: (_) {},
                      onReorderStart: (i) => started = i,
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      );

      // Reparent MzDragHandle GlobalKey from item 0 to item 1 (activate()).
      update(() => owner = 1);
      await tester.pump();

      final g = await tester.startGesture(
        tester.getCenter(find.byKey(handleKey)),
      );
      await g.moveBy(const Offset(0, 20));
      await tester.pump();
      expect(started, 1);
      await g.up();
      await tester.pumpAndSettle();

      // Overlay drag handle picks up item 2 too.
      final g2 = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('ov2'))),
      );
      await g2.moveBy(const Offset(0, -30));
      await tester.pump();
      expect(started, 2);
      await g2.up();
      await tester.pumpAndSettle();
    });

    testWidgets(
      'touch MzDragHandle.longPress supports drag, move, drop and cancel',
      (tester) async {
        final drops = <MzReorderDrop>[];
        final ends = <MzReorderEnd>[];
        final controller = GlobalKey<MzSliverState>();
        await tester.pumpWidget(
          MaterialApp(
            home: CustomScrollView(
              slivers: [
                MzSliver(
                  key: controller,
                  delegate: testIndexed(
                    itemCount: 4,
                    idAt: (i) => 't$i',
                    extentAt: (_) => 60,
                    itemBuilder: (_, i) => MzDragHandle.longPress(
                      key: ValueKey('tlp$i'),
                      supportedDevices: const {PointerDeviceKind.touch},
                      child: SizedBox(height: 60, child: Text('t$i')),
                    ),
                  ),
                  reorder: MzReorderConfig(
                    longPressEnabled: false,
                    onReorder: drops.add,
                    onReorderEnd: ends.add,
                  ),
                ),
              ],
            ),
          ),
        );

        // Touch long-press drag item 0 down past item 2 and drop.
        final g1 = await tester.startGesture(
          tester.getCenter(find.byKey(const ValueKey('tlp0'))),
        );
        await tester.pump(const Duration(milliseconds: 600));
        await g1.moveBy(const Offset(0, 100));
        await tester.pump();
        expect(controller.currentState!.isDragging, isTrue);
        await g1.up();
        await tester.pumpAndSettle();
        expect(drops, hasLength(1));
        expect(drops.single.fromIndex, 0);
        expect(drops.single.toIndex, 2);

        // Touch long-press drag item 1 and cancel via pointer cancel.
        final g2 = await tester.startGesture(
          tester.getCenter(find.byKey(const ValueKey('tlp1'))),
        );
        await tester.pump(const Duration(milliseconds: 600));
        await g2.moveBy(const Offset(0, 60));
        await tester.pump();
        expect(controller.currentState!.isDragging, isTrue);
        await g2.cancel();
        await tester.pumpAndSettle();
        expect(ends.last.cancelled, isTrue);
      },
    );
  });

  group('MzDragHandle cursor UX', () {
    testWidgets(
      'shows grab only when draggable, grabbing while dragging, and default '
      'cursor on non-draggable items and pinned footers',
      (tester) async {
        final controller = GlobalKey<MzSliverState>();
        var allowItem1 = false;
        late StateSetter update;

        await tester.pumpWidget(
          StatefulBuilder(
            builder: (context, setState) {
              update = setState;
              return MaterialApp(
                home: Scaffold(
                  body: SizedBox(
                    width: 300,
                    height: 400,
                    child: CustomScrollView(
                      slivers: [
                        MzSliver(
                          key: controller,
                          delegate: testIndexed(
                            itemCount: 4,
                            idAt: (i) => 'r$i',
                            extentAt: (_) => 60,
                            kindAt: (i) => switch (i) {
                              0 => TestRowKind.header,
                              3 => TestRowKind.footer,
                              _ => TestRowKind.item,
                            },
                            itemBuilder: (_, i) => Row(
                              children: [
                                MzDragHandle(
                                  key: ValueKey('h$i'),
                                  child: const SizedBox(width: 32, height: 60),
                                ),
                                Expanded(child: Text('r$i')),
                              ],
                            ),
                          ),
                          reorder: MzReorderConfig(
                            longPressEnabled: false,
                            canDrag: allowItem1
                                ? null
                                : (i) => i == 0 || i == 2,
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
        await tester.pump();

        // Header (0) and item 2 are draggable -> grab; item 1 and footer 3
        // -> null.
        expect(
          _cursorOf(tester, const ValueKey('h0')),
          SystemMouseCursors.grab,
        );
        expect(_cursorOf(tester, const ValueKey('h1')), isNull);
        expect(
          _cursorOf(tester, const ValueKey('h2')),
          SystemMouseCursors.grab,
        );
        expect(_cursorOf(tester, const ValueKey('h3')), isNull);

        // Switching canDrag to null makes item 1 draggable (grab) while pinned
        // footer 3 stays non-draggable (null) by default.
        update(() => allowItem1 = true);
        await tester.pump();
        expect(
          _cursorOf(tester, const ValueKey('h1')),
          SystemMouseCursors.grab,
        );
        expect(_cursorOf(tester, const ValueKey('h3')), isNull);

        // While actively dragging item 1, both the source handle and the
        // overlay proxy's handle show SystemMouseCursors.grabbing.
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        final h1Center = tester.getCenter(find.byKey(const ValueKey('h1')));
        await mouse.addPointer(location: h1Center);
        await tester.pump();
        expect(
          tester.binding.mouseTracker.debugDeviceActiveCursor(1),
          SystemMouseCursors.grab,
        );

        await mouse.down(h1Center);
        await mouse.moveBy(const Offset(0, 20));
        await tester.pump();
        expect(controller.currentState!.isDragging, isTrue);

        final h1Boxes = tester
            .renderObjectList(
              find.descendant(
                of: find.byKey(const ValueKey('h1')),
                matching: find.byWidgetPredicate(
                  (w) => w.runtimeType.toString() == '_MzHandleBox',
                ),
              ),
            )
            .cast<MouseTrackerAnnotation>()
            .toList();
        expect(h1Boxes, hasLength(2));
        for (final box in h1Boxes) {
          expect(box.validForMouseTracker, isTrue);
          expect(box.cursor, SystemMouseCursors.grabbing);
        }
        expect(
          tester.binding.mouseTracker.debugDeviceActiveCursor(1),
          SystemMouseCursors.grabbing,
        );

        await mouse.up();
        await tester.pumpAndSettle();
        expect(controller.currentState!.isDragging, isFalse);
        expect(
          _cursorOf(tester, const ValueKey('h1')),
          SystemMouseCursors.grab,
        );
      },
    );
  });
}
