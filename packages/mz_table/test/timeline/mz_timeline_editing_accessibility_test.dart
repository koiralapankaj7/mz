// Keyboard accessibility, read-only Alt+J, Escape cancelling linkFrom,
// non-interactive activation guard, milestone semantics guard, centerDate bar
// creation, external tableController binding, announcements, reduced motion,
// and MzTimelineEditing assertions/diagnostics tests.

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/timeline.dart';

import '../support/timeline_harness.dart';

void main() {
  testWidgets('tappable-only bar is focusable and activates on Enter & Space', (
    tester,
  ) async {
    final tapped = <int>[];
    final timeline = MzTimelineController(
      start: DateTime(2026),
      end: DateTime(2026, 4),
      today: DateTime(2026, 1, 5),
    );
    addTearDown(timeline.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 800,
          height: 200,
          child: MzTimeline(
            controller: timeline,
            child: MzTable.builder(
              controller: timeline,
              rowCount: 1,
              rowKey: (i) => i,
              itemExtent: 40,
              columns: [
                MzTimeline.column(
                  controller: timeline,
                  barOf: (_) => MzTimelineBar(
                    start: DateTime(2026, 1, 5),
                    end: DateTime(2026, 1, 10),
                    label: 'TapOnly',
                  ),
                  editing: MzTimelineEditing(
                    onTap: (cell) => tapped.add(cell.row),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(tapped, [0, 0]);
  });

  testWidgets(
    'Enter does not activate non-interactive cell in cell navigation',
    (tester) async {
      final timeline = MzTimelineController(
        start: DateTime(2026),
        end: DateTime(2026, 4),
        today: DateTime(2026, 1, 5),
      );
      addTearDown(timeline.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox(
            width: 800,
            height: 200,
            child: MzTimeline(
              controller: timeline,
              child: MzTable.builder(
                controller: timeline,
                rowCount: 1,
                rowKey: (i) => i,
                itemExtent: 40,
                navigation: const MzTableNavigation.cells(),
                columns: [
                  MzTimeline.column(
                    controller: timeline,
                    barOf: (_) => MzTimelineBar(
                      start: DateTime(2026, 1, 5),
                      end: DateTime(2026, 1, 10),
                      label: 'ReadOnly',
                    ),
                    editing: MzTimelineEditing(
                      canEdit: (_) => false,
                      onChanged: (_) {},
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(timeline.cursor.value?.active, isNot(isTrue));
    },
  );

  testWidgets('Escape clears pending keyboard linkFrom', (tester) async {
    final h = await pumpTimeline(
      tester,
      navigation: const MzTableNavigation.rows(),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    for (
      var i = 0;
      i < 4 && h.table.cursor.value?.rowKey != h.rows[0].id;
      i++
    ) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
    }
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pump();
    expect(h.timeline.linkFrom.value, isNotNull);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(h.timeline.linkFrom.value, isNull);
  });

  testWidgets('Alt+J scrolls to bar on read-only timeline (editing == null)', (
    tester,
  ) async {
    final timeline = MzTimelineController(
      start: DateTime(2026),
      end: DateTime(2026, 12, 31),
      today: DateTime(2026),
      initialDate: DateTime(2026),
    );
    addTearDown(timeline.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 800,
          height: 240,
          child: MzTimeline(
            controller: timeline,
            child: MzTable.builder(
              controller: timeline,
              rowCount: 1,
              rowKey: (i) => i,
              itemExtent: 40,
              navigation: const MzTableNavigation.rows(),
              columns: [
                MzTimeline.column(
                  controller: timeline,
                  barOf: (_) => MzTimelineBar(
                    start: DateTime(2026, 11),
                    end: DateTime(2026, 11, 10),
                    label: 'Far',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pumpAndSettle();
    expect(timeline.visibleExtent!.start, greaterThan(28 * 250));
  });

  testWidgets('keyboard create places new bar at visible centerDate', (
    tester,
  ) async {
    final created = <MzTimelineBarChange>[];
    final timeline = MzTimelineController(
      start: DateTime(2024),
      end: DateTime(2028, 12, 31),
      today: DateTime(2026),
      initialDate: DateTime(2024, 3, 15),
    );
    addTearDown(timeline.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 800,
          height: 200,
          child: MzTimeline(
            controller: timeline,
            child: MzTable.builder(
              controller: timeline,
              rowCount: 1,
              rowKey: (i) => i,
              itemExtent: 40,
              columns: [
                MzTimeline.column(
                  controller: timeline,
                  barOf: (_) => null,
                  editing: MzTimelineEditing(
                    newBarDays: 5,
                    onCreated: created.add,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final center = timeline.centerDate!;

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();

    expect(created, hasLength(1));
    expect(mzDayOf(created.single.start), mzDayOf(center));
  });

  testWidgets('non-1-day milestone hides shorten/start-later actions', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      final timeline = MzTimelineController(
        start: DateTime(2026),
        end: DateTime(2026, 4),
        today: DateTime(2026, 1, 5),
      );
      addTearDown(timeline.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox(
            width: 800,
            height: 200,
            child: MzTimeline(
              controller: timeline,
              child: MzTable.builder(
                controller: timeline,
                rowCount: 1,
                rowKey: (i) => i,
                itemExtent: 40,
                columns: [
                  MzTimeline.column(
                    controller: timeline,
                    barOf: (_) => MzTimelineBar(
                      start: DateTime(2026, 1, 5),
                      end: DateTime(2026, 1, 12),
                      milestone: true,
                      label: 'WideMilestone',
                    ),
                    editing: MzTimelineEditing(onChanged: (_) {}),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      final node = find.semantics
          .byLabel(RegExp(r'^WideMilestone\b'))
          .evaluate()
          .single;
      final labels = [
        for (final id
            in node.getSemanticsData().customSemanticsActionIds ??
                const <int>[])
          CustomSemanticsAction.getAction(id)!.label!,
      ];
      expect(labels, contains('Move a day later'));
      expect(labels, isNot(contains('Shorten by a day')));
      expect(labels, isNot(contains('Start a day later')));
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('keyboard editing works with bound external MzTableController', (
    tester,
  ) async {
    final table = MzTableController();
    addTearDown(table.dispose);
    final timeline = MzTimelineController(
      start: DateTime(2026),
      end: DateTime(2026, 4),
      today: DateTime(2026, 1, 5),
      tableController: table,
    );
    addTearDown(timeline.dispose);
    final changes = <MzTimelineBarChange>[];

    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 800,
          height: 200,
          child: MzTimeline(
            controller: timeline,
            child: MzTable.builder(
              controller: table,
              rowCount: 1,
              rowKey: (i) => i,
              itemExtent: 40,
              navigation: const MzTableNavigation.rows(),
              columns: [
                MzTimeline.column(
                  controller: timeline,
                  barOf: (_) => MzTimelineBar(
                    start: DateTime(2026, 1, 5),
                    end: DateTime(2026, 1, 10),
                    label: 'Bound',
                  ),
                  editing: MzTimelineEditing(onChanged: changes.add),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pump();
    expect(changes, hasLength(1));
    expect(mzDayOf(changes.single.start), mzDayOf(DateTime(2026, 1, 6)));
  });

  testWidgets('emits screen reader announcements when semantics are enabled', (
    tester,
  ) async {
    final announcements = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockDecodedMessageHandler<Object?>(SystemChannels.accessibility, (
          message,
        ) async {
          if (message is Map<Object?, Object?> &&
              message['type'] == 'announce') {
            final data = message['data'] as Map<Object?, Object?>?;
            if (data?['message'] case final String text) {
              announcements.add(text);
            }
          }
          return null;
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockDecodedMessageHandler<Object?>(
            SystemChannels.accessibility,
            null,
          );
    });

    final h = await pumpTimeline(
      tester,
      rows: [
        TimelineRow(0, DateTime(2026, 1, 5), DateTime(2026, 1, 5)),
        TimelineRow(1, null, null),
        TimelineRow(2, DateTime(2026, 1, 10), DateTime(2026, 1, 15)),
      ],
    );

    // Semantics off -> zero announcements.
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pump();
    expect(announcements, isEmpty);

    // Enable semantics -> move, clamp refusal, link start & Escape cancel.
    final semantics = tester.ensureSemantics();
    try {
      await tester.pump();

      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      // Row 0 is 1-day bar -> shorten (Alt+Shift+Left) is refused & announced.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      // Start dependency with Alt+L then cancel with Escape.
      await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();

      expect(
        announcements.any((m) => m.contains('moved to')),
        isTrue,
        reason: 'announcements: $announcements',
      );
      expect(
        announcements.any((m) => m.contains('Minimum bar length')),
        isTrue,
        reason: 'announcements: $announcements',
      );
      expect(
        announcements.any((m) => m.contains('Dependency started')),
        isTrue,
        reason: 'announcements: $announcements',
      );
      expect(
        announcements.any((m) => m.contains('Dependency cancelled')),
        isTrue,
        reason: 'announcements: $announcements',
      );
      expect(h.timeline.linkFrom.value, isNull);
    } finally {
      semantics.dispose();
    }
  }, semanticsEnabled: false);

  testWidgets(
    'custom semantics actions, semantic taps, and drag completion announce',
    (tester) async {
      final announcements = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockDecodedMessageHandler<Object?>(SystemChannels.accessibility, (
            message,
          ) async {
            if (message is Map<Object?, Object?> &&
                message['type'] == 'announce') {
              final data = message['data'] as Map<Object?, Object?>?;
              if (data?['message'] case final String text) {
                announcements.add(text);
              }
            }
            return null;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockDecodedMessageHandler<Object?>(
              SystemChannels.accessibility,
              null,
            );
      });

      final semantics = tester.ensureSemantics();
      try {
        final h = await pumpTimeline(
          tester,
          rows: [
            TimelineRow(0, DateTime(2026, 1, 5), DateTime(2026, 1, 10)),
            TimelineRow(1, null, null),
            TimelineRow(2, DateTime(2026, 11, 2), DateTime(2026, 11, 8)),
          ],
        );

        void invokeCustom(SemanticsNode node, String label) {
          final ids = node.getSemanticsData().customSemanticsActionIds!;
          final id = ids.firstWhere(
            (id) => CustomSemanticsAction.getAction(id)?.label == label,
          );
          node.owner!.performAction(node.id, SemanticsAction.customAction, id);
        }

        // 1. Custom semantics action on bar 0: Move a day later.
        final bar0 = find.semantics.byLabel(RegExp(r'^B0\b')).evaluate().single;
        invokeCustom(bar0, 'Move a day later');
        await tester.pump();
        expect(
          announcements.any((m) => m.contains('moved to')),
          isTrue,
          reason: 'announcements: $announcements',
        );

        // 2. Custom semantics action: Start dependency on row 0.
        invokeCustom(
          find.semantics.byLabel(RegExp(r'^B0\b')).evaluate().single,
          'Start dependency',
        );
        await tester.pump();
        expect(
          announcements.any((m) => m.contains('Dependency started')),
          isTrue,
          reason: 'announcements: $announcements',
        );

        // 3. Semantic tap on empty row 1 creates a bar and announces.
        final empty1 = find.semantics.byLabel('No bar').evaluate().single;
        empty1.owner!.performAction(empty1.id, SemanticsAction.tap);
        await tester.pump();
        expect(
          announcements.any((m) => m.contains('added')),
          isTrue,
          reason: 'announcements: $announcements',
        );

        // 4. Offscreen arrow semantic tap scrolls and announces.
        final arrow2 = find.semantics
            .byLabel('Scroll forward to bar')
            .evaluate()
            .single;
        arrow2.owner!.performAction(arrow2.id, SemanticsAction.tap);
        await tester.pumpAndSettle();
        expect(
          announcements.any((m) => m.contains('Scrolled to')),
          isTrue,
          reason: 'announcements: $announcements',
        );

        // 5. Pointer drag completion announces moved bar.
        announcements.clear();
        final bar2Drag = await tester.startGesture(
          TimelineHarness.at(DateTime(2026, 11, 5), 2) -
              Offset(h.scroll.offset, 0),
          kind: PointerDeviceKind.mouse,
        );
        await bar2Drag.moveBy(const Offset(28, 0));
        await tester.pump();
        await bar2Drag.up();
        await tester.pump();
        expect(
          announcements.any((m) => m.contains('moved to')),
          isTrue,
          reason: 'announcements: $announcements',
        );
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'showBar jumps without animation when disableAnimations is true',
    (tester) async {
      final timeline = MzTimelineController(
        start: DateTime(2026),
        end: DateTime(2026, 12, 31),
        today: DateTime(2026),
        initialDate: DateTime(2026),
      );
      addTearDown(timeline.dispose);

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: MaterialApp(
            home: SizedBox(
              width: 800,
              height: 200,
              child: MzTimeline(
                controller: timeline,
                child: MzTable.builder(
                  controller: timeline,
                  rowCount: 1,
                  rowKey: (i) => i,
                  itemExtent: 40,
                  navigation: const MzTableNavigation.rows(),
                  columns: [
                    MzTimeline.column(
                      controller: timeline,
                      barOf: (_) => MzTimelineBar(
                        start: DateTime(2026, 11, 2),
                        end: DateTime(2026, 11, 8),
                        label: 'Jump',
                      ),
                      editing: MzTimelineEditing(onChanged: (_) {}),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();

      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      // Single pump (0ms) already jumped to the bar with no animation running.
      await tester.pump();
      expect(timeline.visibleExtent!.start, greaterThan(28 * 250));
      expect(tester.binding.hasScheduledFrame, isFalse);
    },
  );

  test('MzTimelineEditing assertions and debugFillProperties', () {
    expect(() => MzTimelineEditing(handleWidth: 0), throwsAssertionError);
    expect(() => MzTimelineEditing(handleWidth: -4), throwsAssertionError);
    expect(
      () => MzTimelineEditing(handleWidth: double.nan),
      throwsAssertionError,
    );
    expect(
      () => MzTimelineEditing(handleWidth: double.infinity),
      throwsAssertionError,
    );

    const editing = MzTimelineEditing(
      hoverCardWaitDuration: Duration(milliseconds: 500),
      offscreenArrows: false,
    );
    final builder = DiagnosticPropertiesBuilder();
    editing.debugFillProperties(builder);
    final names = builder.properties.map((p) => p.name).toSet();
    expect(names, contains('hoverCardWaitDuration'));
    expect(names, contains('offscreenArrows'));
  });
}
