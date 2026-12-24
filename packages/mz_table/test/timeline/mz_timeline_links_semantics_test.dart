// Accessibility, MzTimelineSemantics / MzSemanticsResolver,
// MzLazySemanticsMixin, and keyboard navigation tests for MzTimelineLinks.

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/timeline.dart';

import '../support/timeline_harness.dart';

List<SemanticsNode> _linkChildNodes(WidgetTester tester) {
  final root = tester.getSemantics(find.byType(MzTimelineLinks));
  final children = <SemanticsNode>[];
  root.visitChildren((child) {
    children.add(child);
    return true;
  });
  return children;
}

void main() {
  testWidgets(
    'MzTimelineSemantics resolver makes zero calls when semantics are off '
    'and resolves overlay + visible links when enabled',
    (tester) async {
      final calls = <MzTimelineSemanticTarget>[];
      final resolver = MzTimelineSemanticsResolver.identifiers((target) {
        calls.add(target);
        return switch (target) {
          MzTimelineLinksOverlayTarget(:final scopeId, :final columnId) =>
            '$scopeId.links.$columnId',
          MzTimelineLinkTarget(
            :final scopeId,
            :final linkIndex,
            :final from,
            :final to,
            :final conflict,
          ) =>
            '$scopeId.link.$linkIndex.$from->$to'
                '${conflict ? '.conflict' : ''}',
          _ => null,
        };
      }, identity: 'links-resolver-v1');

      final h = await pumpTimeline(
        tester,
        rows: defaultTimelineRows(lastStart: DateTime(2026, 1, 14)),
        links: const [MzTimelineLink(from: 0, to: 2, critical: true)],
        around: (table) => MzTimelineSemantics(
          resolver: resolver,
          scopeId: 'gantt',
          child: table,
        ),
      );
      await tester.pump();

      // Zoom and scroll with semantics OFF -> 0 resolver calls!
      h.timeline.zoomBy(1.1);
      await tester.pump();
      h.scroll.jumpTo(20);
      await tester.pump();
      expect(
        calls,
        isEmpty,
        reason: 'MzLazySemanticsMixin must make 0 resolver calls when off',
      );

      // Enable semantics live -> overlay & link nodes materialize!
      final semantics = tester.ensureSemantics();
      try {
        await tester.pump();

        expect(calls.whereType<MzTimelineLinksOverlayTarget>(), hasLength(1));
        final linkTargets = calls.whereType<MzTimelineLinkTarget>().toList();
        expect(linkTargets, hasLength(1));
        expect(linkTargets.single.from, 0);
        expect(linkTargets.single.to, 2);
        expect(linkTargets.single.critical, isTrue);
        expect(linkTargets.single.conflict, isFalse);

        // Inspect the assembled overlay + child SemanticsNodes.
        final overlayNode = tester.getSemantics(find.byType(MzTimelineLinks));
        expect(overlayNode.identifier, 'gantt.links.mz-timeline');

        final children = _linkChildNodes(tester);
        expect(children, hasLength(1));
        final linkNode = children.single;
        expect(linkNode.identifier, 'gantt.link.0.0->2');
        expect(linkNode.label, contains('B0'));
        expect(linkNode.label, contains('B2'));
        expect(linkNode.label, contains('critical'));
        expect(linkNode.flagsCollection.isButton, isTrue);

        // Trigger semantic tap action -> invokes onLinkTap!
        tester
            .renderObject(find.byType(MzTimelineLinks))
            .owner!
            .semanticsOwner!
            .performAction(linkNode.id, SemanticsAction.tap);
        await tester.pump();
        expect(h.log, ['tap link 0']);
      } finally {
        semantics.dispose();
      }
    },
    semanticsEnabled: false,
  );

  testWidgets(
    'identifier-only updates flush cleanly via markDirtyIfIdentifierChanged',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        final timeline = MzTimelineController(
          start: DateTime(2026),
          end: DateTime(2026, 12, 31),
          today: DateTime(2026),
          initialDate: DateTime(2026),
        );
        addTearDown(timeline.dispose);
        var scope = 'v1';
        late StateSetter setHostState;

        await tester.pumpWidget(
          MaterialApp(
            home: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 800,
                height: 300,
                child: StatefulBuilder(
                  builder: (context, setState) {
                    setHostState = setState;
                    return MzTimelineSemantics(
                      scopeId: scope,
                      resolver: MzTimelineSemanticsResolver.identifiers(
                        (t) => switch (t) {
                          MzTimelineLinkTarget(
                            :final scopeId,
                            :final linkIndex,
                          ) =>
                            '$scopeId-link-$linkIndex',
                          _ => null,
                        },
                        identity: scope,
                      ),
                      child: MzTimeline(
                        controller: timeline,
                        child: MzTable.builder(
                          controller: timeline,
                          rowCount: 2,
                          rowKey: (i) => i,
                          itemExtent: 40,
                          foregroundBuilder: (_) => MzTimelineLinks(
                            controller: timeline,
                            rowExtent: 40,
                            links: const [MzTimelineLink(from: 0, to: 1)],
                          ),
                          columns: [
                            MzColumn(
                              id: 'name',
                              width: const MzColumnWidth.fixed(100),
                              pin: MzColumnPin.leading,
                              text: (i) => 'Row $i',
                            ),
                            MzTimeline.column(
                              controller: timeline,
                              barOf: (i) => MzTimelineBar(
                                start: DateTime(2026, 1, 5 + i * 8),
                                end: DateTime(2026, 1, 10 + i * 8),
                              ),
                            ),
                          ],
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
        expect(_linkChildNodes(tester).single.identifier, 'v1-link-0');

        setHostState(() => scope = 'v2');
        await tester.pump();
        expect(_linkChildNodes(tester).single.identifier, 'v2-link-0');
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'link semantics report conflict state, fall back to row key when bar '
    'label is null, and omit button flag when onLinkTap is null',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        final timeline = MzTimelineController(
          start: DateTime(2026),
          end: DateTime(2026, 12, 31),
          today: DateTime(2026),
          initialDate: DateTime(2026),
        );
        addTearDown(timeline.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 800,
                height: 300,
                child: MzTimeline(
                  controller: timeline,
                  child: MzTable.builder(
                    controller: timeline,
                    rowCount: 2,
                    rowKey: (i) => 'TASK-$i',
                    itemExtent: 40,
                    foregroundBuilder: (_) => MzTimelineLinks(
                      controller: timeline,
                      rowExtent: 40,
                      links: const [
                        MzTimelineLink(from: 'TASK-0', to: 'TASK-1'),
                      ],
                      rowOf: (key) => switch (key) {
                        'TASK-0' => (
                          index: 0,
                          start: DateTime(2026, 1, 10),
                          end: DateTime(2026, 1, 16),
                        ),
                        'TASK-1' => (
                          index: 1,
                          start: DateTime(2026, 1, 12),
                          end: DateTime(2026, 1, 18),
                        ),
                        _ => null,
                      },
                    ),
                    columns: [
                      MzColumn(
                        id: 'name',
                        width: const MzColumnWidth.fixed(100),
                        pin: MzColumnPin.leading,
                        text: (i) => 'Task $i',
                      ),
                      MzTimeline.column(
                        controller: timeline,
                        barOf: (i) => i == 0
                            ? MzTimelineBar(
                                start: DateTime(2026, 1, 10),
                                end: DateTime(2026, 1, 16),
                              )
                            : MzTimelineBar(
                                start: DateTime(2026, 1, 12),
                                end: DateTime(2026, 1, 18),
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

        final children = _linkChildNodes(tester);
        expect(children, hasLength(1));
        final linkNode = children.single;
        expect(linkNode.label, contains('TASK-0'));
        expect(linkNode.label, contains('TASK-1'));
        expect(linkNode.label, contains('conflict'));
        expect(linkNode.flagsCollection.isButton, isFalse);
        expect(
          linkNode.getSemanticsData().hasAction(SemanticsAction.tap),
          isFalse,
        );
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets('occluded links outside _bodyClip are excluded from semantics', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      final h = await pumpTimeline(
        tester,
        rows: defaultTimelineRows(lastStart: DateTime(2026, 1, 14)),
        links: const [MzTimelineLink(from: 0, to: 2)],
      );
      await tester.pump();
      expect(_linkChildNodes(tester), hasLength(1));

      // Scroll far past the link so its entire geometry is behind the leading
      // pinned column (occluded outside _bodyClip).
      h.scroll.jumpTo(1200);
      await tester.pump();
      expect(_linkChildNodes(tester), isEmpty);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets(
    'keyboard navigation cycles visible links and Enter activates onLinkTap',
    (tester) async {
      final rows = [
        TimelineRow(0, DateTime(2026, 1, 5), DateTime(2026, 1, 10)),
        TimelineRow(1, DateTime(2026, 1, 12), DateTime(2026, 1, 15)),
        TimelineRow(2, DateTime(2026, 1, 17), DateTime(2026, 1, 20)),
      ];
      final h = await pumpTimeline(
        tester,
        rows: rows,
        links: const [
          MzTimelineLink(from: 0, to: 1),
          MzTimelineLink(from: 1, to: 2),
        ],
      );
      await tester.pump();

      // Locate MzTimelineLinks' FocusNode and focus it (simulating Tab focus).
      final linksNode = FocusManager.instance.rootScope.descendants.firstWhere(
        (n) => n.debugLabel == 'MzTimelineLinks',
      )..requestFocus();
      await tester.pump();
      expect(linksNode.hasFocus, isTrue);

      // Enter activates the first visible link (0 -> 1).
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(h.log, ['tap link 0']);

      // ArrowDown moves focus to the second visible link (1 -> 2), Space
      // activates it.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(h.log, ['tap link 0', 'tap link 1']);

      // Escape releases keyboard focus.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(linksNode.hasFocus, isFalse);
    },
  );

  for (final navigation in [null, const MzTableNavigation.cells()]) {
    testWidgets('Escape held on a link reaches nothing around the table '
        '(${navigation == null ? 'no cursor' : 'cell cursor'})', (
      tester,
    ) async {
      var heard = 0;
      final h = await pumpTimeline(
        tester,
        navigation: navigation,
        rows: [
          TimelineRow(0, DateTime(2026, 1, 5), DateTime(2026, 1, 10)),
          TimelineRow(1, DateTime(2026, 1, 12), DateTime(2026, 1, 15)),
        ],
        links: const [MzTimelineLink(from: 0, to: 1)],
        around: (table) => CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): () => heard++,
          },
          child: table,
        ),
      );
      if (navigation != null) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      }
      await tester.pump();
      final before = FocusManager.instance.primaryFocus;
      final node = FocusManager.instance.rootScope.descendants.firstWhere(
        (n) => n.debugLabel == 'MzTimelineLinks',
      )..requestFocus();
      await tester.pump();
      expect(node.hasFocus, isTrue);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      for (var i = 0; i < 3; i++) {
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
        await tester.pump();
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(heard, 0);
      expect(node.hasFocus, isFalse);
      expect(FocusManager.instance.primaryFocus, before);
      expect(h.log, isEmpty);
    });
  }

  testWidgets(
    'the end of an Escape pressed elsewhere leaves a link its focus',
    (tester) async {
      await pumpTimeline(
        tester,
        rows: [
          TimelineRow(0, DateTime(2026, 1, 5), DateTime(2026, 1, 10)),
          TimelineRow(1, DateTime(2026, 1, 12), DateTime(2026, 1, 15)),
        ],
        links: const [MzTimelineLink(from: 0, to: 1)],
      );
      await tester.pump();
      final node = FocusManager.instance.rootScope.descendants.firstWhere(
        (n) => n.debugLabel == 'MzTimelineLinks',
      );
      await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
      node.requestFocus();
      await tester.pump();
      await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(node.hasFocus, isTrue);
    },
  );

  testWidgets(
    'arrow-key cycling emits announcements, focus paints high-contrast halo, '
    'and child link nodes expose SemanticsAction.focus (#21 P0-7)',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final announcements = <String>[];
      tester.binding.defaultBinaryMessenger
          .setMockDecodedMessageHandler<dynamic>(SystemChannels.accessibility, (
            message,
          ) async {
            if (message is Map && message['type'] == 'announce') {
              final data = message['data'] as Map?;
              final msg = data?['message'] as String?;
              if (msg != null) announcements.add(msg);
            }
            return null;
          });
      addTearDown(
        () => tester.binding.defaultBinaryMessenger
            .setMockDecodedMessageHandler<dynamic>(
              SystemChannels.accessibility,
              null,
            ),
      );
      try {
        FocusManager.instance.highlightStrategy =
            FocusHighlightStrategy.alwaysTraditional;
        addTearDown(
          () => FocusManager.instance.highlightStrategy =
              FocusHighlightStrategy.automatic,
        );
        final rows = [
          TimelineRow(0, DateTime(2026, 1, 5), DateTime(2026, 1, 10)),
          TimelineRow(1, DateTime(2026, 1, 12), DateTime(2026, 1, 15)),
          TimelineRow(2, DateTime(2026, 1, 17), DateTime(2026, 1, 20)),
        ];
        await pumpTimeline(
          tester,
          rows: rows,
          links: const [
            MzTimelineLink(from: 0, to: 1),
            MzTimelineLink(from: 1, to: 2),
          ],
        );
        await tester.pump();

        final children = _linkChildNodes(tester);
        expect(children, hasLength(2));
        expect(
          children.first.getSemanticsData().hasAction(SemanticsAction.focus),
          isTrue,
        );

        final linksNode =
            FocusManager.instance.rootScope.descendants.firstWhere(
              (n) => n.debugLabel == 'MzTimelineLinks',
            )..requestFocus();
        await tester.pump();
        expect(linksNode.hasFocus, isTrue);

        // Focus paints a high-contrast halo wider than standard linkWidth
        // (default linkWidth 1.5 + 6.0 = 7.5).
        final render = tester.renderObject<RenderBox>(
          find.byType(MzTimelineLinks),
        );
        expect(render, paints..path(strokeWidth: 7.5));

        announcements.clear();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        expect(announcements, isNotEmpty);
        expect(announcements.last, contains('B1'));
        expect(announcements.last, contains('B2'));

        // Switch to touch highlight mode -> focus halo hides.
        FocusManager.instance.highlightStrategy =
            FocusHighlightStrategy.alwaysTouch;
        await tester.pump();
        expect(render, isNot(paints..path(strokeWidth: 7.5)));
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'off-screen links disable canRequestFocus to prevent phantom Tab stops '
    '(#21 P0-7)',
    (tester) async {
      final h = await pumpTimeline(
        tester,
        rows: defaultTimelineRows(lastStart: DateTime(2026, 1, 14)),
        links: const [MzTimelineLink(from: 0, to: 2)],
      );
      await tester.pump();

      final linksNode = FocusManager.instance.rootScope.descendants.firstWhere(
        (n) => n.debugLabel == 'MzTimelineLinks',
      );
      expect(linksNode.canRequestFocus, isTrue);

      // Scroll far past all links so _shownCount == 0.
      h.scroll.jumpTo(1200);
      await tester.pump();
      expect(linksNode.canRequestFocus, isFalse);

      // Scroll back into view -> focusable again.
      h.scroll.jumpTo(0);
      await tester.pump();
      expect(linksNode.canRequestFocus, isTrue);
    },
  );

  testWidgets(
    'interactive MzTimelineLinks passes Android, iOS, and labeled tap-target '
    'guidelines (#21 P1-3)',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        final timeline = MzTimelineController(
          start: DateTime(2026),
          end: DateTime(2026, 12, 31),
          today: DateTime(2026),
          initialDate: DateTime(2026),
        );
        addTearDown(timeline.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 800,
                height: 300,
                child: MzTimeline(
                  controller: timeline,
                  child: MzTable.builder(
                    controller: timeline,
                    rowCount: 3,
                    rowKey: (i) => i,
                    itemExtent: 48,
                    foregroundBuilder: (_) => MzTimelineLinks(
                      controller: timeline,
                      rowExtent: 48,
                      links: const [MzTimelineLink(from: 0, to: 2)],
                      onLinkTap: (_, _) {},
                    ),
                    columns: [
                      MzColumn(
                        id: 'name',
                        width: const MzColumnWidth.fixed(100),
                        pin: MzColumnPin.leading,
                        text: (i) => 'Row $i',
                      ),
                      MzTimeline.column(
                        controller: timeline,
                        barOf: (i) => switch (i) {
                          0 => MzTimelineBar(
                            start: DateTime(2026, 1, 5),
                            end: DateTime(2026, 1, 11),
                            label: 'Design',
                          ),
                          2 => MzTimelineBar(
                            start: DateTime(2026, 1, 14),
                            end: DateTime(2026, 1, 20),
                            label: 'Build',
                          ),
                          _ => null,
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        final linkNode = _linkChildNodes(tester).single;
        expect(linkNode.rect.width, greaterThanOrEqualTo(48));
        expect(linkNode.rect.height, greaterThanOrEqualTo(48));

        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'SemanticsAction.focus on second link preserves target focus and Enter '
    'activates link 1 (#49 P0-2)',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        final rows = [
          TimelineRow(0, DateTime(2026, 1, 5), DateTime(2026, 1, 10)),
          TimelineRow(1, DateTime(2026, 1, 12), DateTime(2026, 1, 15)),
          TimelineRow(2, DateTime(2026, 1, 17), DateTime(2026, 1, 20)),
        ];
        final h = await pumpTimeline(
          tester,
          rows: rows,
          links: const [
            MzTimelineLink(from: 0, to: 1),
            MzTimelineLink(from: 1, to: 2),
          ],
        );
        await tester.pump();

        final children = _linkChildNodes(tester);
        expect(children, hasLength(2));

        // Trigger SemanticsAction.focus on the second link (index 1).
        tester
            .renderObject(find.byType(MzTimelineLinks))
            .owner!
            .semanticsOwner!
            .performAction(children[1].id, SemanticsAction.focus);
        await tester.pump();

        final updated = _linkChildNodes(tester);
        expect(updated[0].flagsCollection.isFocused == .isTrue, isFalse);
        expect(updated[1].flagsCollection.isFocused == .isTrue, isTrue);

        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        expect(h.log, ['tap link 1']);
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'initially off-screen links disable canRequestFocus on initial paint '
    '(#49 P1-1)',
    (tester) async {
      // Bars in November 2026 while initialDate is 1 Jan 2026 -> all links
      // start completely off-screen on the very first paint!
      final rows = [
        TimelineRow(0, DateTime(2026, 11, 2), DateTime(2026, 11, 8)),
        TimelineRow(1, DateTime(2026, 11, 10), DateTime(2026, 11, 16)),
      ];
      await pumpTimeline(
        tester,
        rows: rows,
        links: const [MzTimelineLink(from: 0, to: 1)],
      );
      await tester.pump();

      final linksNode = FocusManager.instance.rootScope.descendants.firstWhere(
        (n) => n.debugLabel == 'MzTimelineLinks',
      );
      expect(linksNode.canRequestFocus, isFalse);
    },
  );
}
