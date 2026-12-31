// Tests for MzTimelineSemantics, all 10 sealed MzTimelineSemanticTarget
// subtypes, mzWrapTimelineSemantics, lazy MzTimelineHeader semantics (0 calls
// when off, live enable, visible/occluded span filtering, identifier flush),
// and MzTimelineWheelZoom keyboard shortcuts & semantics actions/announcements.
// ignore_for_file: prefer_const_constructors

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/timeline/mz_timeline_semantics.dart'
    show mzWrapTimelineSemantics;
import 'package:mz_table/timeline.dart';

import '../support/value_semantics.dart';

void main() {
  group('MzTimelineSemanticTarget', () {
    test(
      'all 10 sealed subtypes implement equality, hashCode, and toString',
      () {
        final targets = <MzTimelineSemanticTarget>[
          MzTimelineRootTarget(scopeId: 'g1'),
          MzTimelineHeaderTarget(columnId: 'tl', scopeId: 'g1'),
          MzTimelineLaneTarget(
            columnId: 'tl',
            laneIndex: 0,
            label: 'Sprints',
            scopeId: 'g1',
          ),
          MzTimelineSpanTarget(
            columnId: 'tl',
            laneIndex: 0,
            spanIndex: 1,
            label: 'Sprint 2',
            scopeId: 'g1',
          ),
          MzTimelineCellTarget(
            rowIndex: 2,
            columnId: 'tl',
            rowKey: 'k2',
            hasBar: true,
            scopeId: 'g1',
          ),
          MzTimelineBarTarget(
            rowIndex: 2,
            columnId: 'tl',
            rowKey: 'k2',
            milestone: false,
            scopeId: 'g1',
          ),
          MzTimelineOffscreenArrowTarget(
            rowIndex: 2,
            columnId: 'tl',
            rowKey: 'k2',
            forward: true,
            scopeId: 'g1',
          ),
          MzTimelineLinksOverlayTarget(columnId: 'tl', scopeId: 'g1'),
          MzTimelineLinkTarget(
            columnId: 'tl',
            linkIndex: 0,
            from: 'a',
            to: 'b',
            type: MzTimelineLinkType.finishToStart,
            critical: true,
            conflict: false,
            scopeId: 'g1',
          ),
          MzTimelineHoverCardTarget(
            rowIndex: 2,
            columnId: 'tl',
            rowKey: 'k2',
            scopeId: 'g1',
          ),
        ];
        expect(targets, hasLength(10));
        for (final t in targets) {
          final tag = switch (t) {
            MzTimelineRootTarget() => 'root',
            MzTimelineHeaderTarget() => 'header',
            MzTimelineLaneTarget() => 'lane',
            MzTimelineSpanTarget() => 'span',
            MzTimelineCellTarget() => 'cell',
            MzTimelineBarTarget() => 'bar',
            MzTimelineOffscreenArrowTarget() => 'arrow',
            MzTimelineLinksOverlayTarget() => 'links',
            MzTimelineLinkTarget() => 'link',
            MzTimelineHoverCardTarget() => 'hover',
          };
          expect(tag, isNotEmpty);
          expect(t.toString(), contains('g1'));
        }

        expectValueSemantics(
          MzTimelineRootTarget(scopeId: 'a'),
          MzTimelineRootTarget(scopeId: 'a'),
          changed: {'scopeId': MzTimelineRootTarget(scopeId: 'b')},
        );
        expectValueSemantics(
          MzTimelineHeaderTarget(columnId: 'tl', scopeId: 'a'),
          MzTimelineHeaderTarget(columnId: 'tl', scopeId: 'a'),
          changed: {
            'columnId': MzTimelineHeaderTarget(columnId: 'x', scopeId: 'a'),
            'scopeId': MzTimelineHeaderTarget(columnId: 'tl', scopeId: 'b'),
          },
        );
        expectValueSemantics(
          MzTimelineLaneTarget(
            columnId: 'tl',
            laneIndex: 0,
            label: 'S',
            scopeId: 'a',
          ),
          MzTimelineLaneTarget(
            columnId: 'tl',
            laneIndex: 0,
            label: 'S',
            scopeId: 'a',
          ),
          changed: {
            'laneIndex': MzTimelineLaneTarget(
              columnId: 'tl',
              laneIndex: 1,
              label: 'S',
              scopeId: 'a',
            ),
            'label': MzTimelineLaneTarget(
              columnId: 'tl',
              laneIndex: 0,
              label: 'R',
              scopeId: 'a',
            ),
          },
        );
        expectValueSemantics(
          MzTimelineSpanTarget(
            columnId: 'tl',
            laneIndex: 0,
            spanIndex: 0,
            label: 'S1',
          ),
          MzTimelineSpanTarget(
            columnId: 'tl',
            laneIndex: 0,
            spanIndex: 0,
            label: 'S1',
          ),
          changed: {
            'spanIndex': MzTimelineSpanTarget(
              columnId: 'tl',
              laneIndex: 0,
              spanIndex: 1,
              label: 'S1',
            ),
          },
        );
        expectValueSemantics(
          MzTimelineCellTarget(
            rowIndex: 0,
            columnId: 'tl',
            rowKey: 1,
            hasBar: true,
          ),
          MzTimelineCellTarget(
            rowIndex: 0,
            columnId: 'tl',
            rowKey: 1,
            hasBar: true,
          ),
          changed: {
            'hasBar': MzTimelineCellTarget(
              rowIndex: 0,
              columnId: 'tl',
              rowKey: 1,
              hasBar: false,
            ),
          },
        );
        expectValueSemantics(
          MzTimelineBarTarget(
            rowIndex: 0,
            columnId: 'tl',
            rowKey: 1,
            milestone: false,
          ),
          MzTimelineBarTarget(
            rowIndex: 0,
            columnId: 'tl',
            rowKey: 1,
            milestone: false,
          ),
          changed: {
            'milestone': MzTimelineBarTarget(
              rowIndex: 0,
              columnId: 'tl',
              rowKey: 1,
              milestone: true,
            ),
          },
        );
        expectValueSemantics(
          MzTimelineOffscreenArrowTarget(
            rowIndex: 0,
            columnId: 'tl',
            forward: true,
          ),
          MzTimelineOffscreenArrowTarget(
            rowIndex: 0,
            columnId: 'tl',
            forward: true,
          ),
          changed: {
            'forward': MzTimelineOffscreenArrowTarget(
              rowIndex: 0,
              columnId: 'tl',
              forward: false,
            ),
          },
        );
        expectValueSemantics(
          MzTimelineLinksOverlayTarget(columnId: 'tl'),
          MzTimelineLinksOverlayTarget(columnId: 'tl'),
          changed: {'columnId': MzTimelineLinksOverlayTarget(columnId: 'x')},
        );
        expectValueSemantics(
          MzTimelineLinkTarget(
            columnId: 'tl',
            linkIndex: 0,
            from: 1,
            to: 2,
            type: MzTimelineLinkType.finishToStart,
            critical: false,
            conflict: false,
          ),
          MzTimelineLinkTarget(
            columnId: 'tl',
            linkIndex: 0,
            from: 1,
            to: 2,
            type: MzTimelineLinkType.finishToStart,
            critical: false,
            conflict: false,
          ),
          changed: {
            'conflict': MzTimelineLinkTarget(
              columnId: 'tl',
              linkIndex: 0,
              from: 1,
              to: 2,
              type: MzTimelineLinkType.finishToStart,
              critical: false,
              conflict: true,
            ),
          },
        );
        expectValueSemantics(
          MzTimelineHoverCardTarget(rowIndex: 0, columnId: 'tl', rowKey: 1),
          MzTimelineHoverCardTarget(rowIndex: 0, columnId: 'tl', rowKey: 1),
          changed: {
            'rowKey': MzTimelineHoverCardTarget(
              rowIndex: 0,
              columnId: 'tl',
              rowKey: 2,
            ),
          },
        );
      },
    );
  });

  group('MzTimelineSemantics InheritedTheme', () {
    testWidgets(
      'of, maybeOf, scopeIdOf, merge, wrap, and zero-overhead helper',
      (tester) async {
        late MzTimelineSemanticsResolver resolved;
        late MzTimelineSemanticsResolver? maybe;
        late String? scope;
        late Widget wrapped;
        const leaf = SizedBox();

        await tester.pumpWidget(
          Builder(
            builder: (context) {
              resolved = MzTimelineSemantics.of(context);
              maybe = MzTimelineSemantics.maybeOf(context);
              scope = MzTimelineSemantics.scopeIdOf(context);
              wrapped = mzWrapTimelineSemantics(
                context,
                target: (s) => MzTimelineRootTarget(scopeId: s),
                child: leaf,
              );
              return leaf;
            },
          ),
        );
        expect(resolved.isDisabled, isTrue);
        expect(maybe, isNull);
        expect(scope, isNull);
        expect(wrapped, same(leaf));

        final parent = MzTimelineSemanticsResolver.identifiers(
          (t) => switch (t) {
            MzTimelineRootTarget(:final scopeId) => 'parent.${scopeId ?? ''}',
            _ => null,
          },
          identity: 'p',
        );
        final child = MzTimelineSemanticsResolver.identifiers(
          (t) => switch (t) {
            MzTimelineHeaderTarget(:final scopeId, :final columnId) =>
              'child.${scopeId ?? ''}.$columnId',
            _ => null,
          },
          identity: 'c',
        );
        await tester.pumpWidget(
          MzTimelineSemantics(
            resolver: parent,
            scopeId: 'board',
            child: MzTimelineSemantics.merge(
              resolver: child,
              child: Builder(
                builder: (context) {
                  resolved = MzTimelineSemantics.of(context);
                  scope = MzTimelineSemantics.scopeIdOf(context);
                  return wrapped = mzWrapTimelineSemantics(
                    context,
                    target: (s) => MzTimelineRootTarget(scopeId: s),
                    child: leaf,
                  );
                },
              ),
            ),
          ),
        );
        expect(scope, 'board');
        expect(wrapped, isNot(same(leaf)));
        expect(
          resolved.resolve(MzTimelineRootTarget(scopeId: 'board'))?.identifier,
          'parent.board',
        );
        expect(
          resolved
              .resolve(MzTimelineHeaderTarget(columnId: 'tl', scopeId: 'board'))
              ?.identifier,
          'child.board.tl',
        );
      },
    );
  });

  group('MzTimelineHeader lazy semantics', () {
    testWidgets(
      '0 resolver calls when semantics off; live-enables header, visible lanes '
      'and visible spans while excluding occluded spans',
      semanticsEnabled: false,
      (tester) async {
        var calls = 0;
        final resolver = MzTimelineSemanticsResolver.identifiers((target) {
          calls++;
          return switch (target) {
            MzTimelineRootTarget(:final scopeId) => 'root.$scopeId',
            MzTimelineHeaderTarget(:final scopeId, :final columnId) =>
              'header.$scopeId.$columnId',
            MzTimelineLaneTarget(:final laneIndex) => 'lane.$laneIndex',
            MzTimelineSpanTarget(:final laneIndex, :final spanIndex) =>
              'span.$laneIndex.$spanIndex',
            _ => null,
          };
        }, identity: 'header-test');
        final ctrl = MzTimelineController(
          start: DateTime(2026),
          end: DateTime(2026, 12, 31),
          today: DateTime(2026, 1, 10),
          initialDate: DateTime(2026, 1, 10),
        );
        addTearDown(ctrl.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: SizedBox(
              width: 600,
              height: 300,
              child: MzTimeline(
                controller: ctrl,
                semantics: resolver,
                semanticsId: 'plan',
                child: MzTable.builder(
                  controller: ctrl,
                  rowCount: 1,
                  rowKey: (i) => i,
                  columns: [
                    MzTimeline.column(
                      controller: ctrl,
                      title: 'Roadmap',
                      lanes: [
                        MzTimelineLane(
                          label: 'Sprints',
                          spans: [
                            MzTimelineSpan(
                              start: DateTime(2026, 1, 5),
                              end: DateTime(2026, 1, 14),
                              label: 'Sprint 1',
                            ),
                            MzTimelineSpan(
                              start: DateTime(2026, 11),
                              end: DateTime(2026, 11, 14),
                              label: 'Sprint Far',
                            ),
                          ],
                        ),
                      ],
                      barOf: (_) => MzTimelineBar(
                        start: DateTime(2026, 1, 6),
                        end: DateTime(2026, 1, 12),
                        label: 'Alpha',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        // Zero resolver calls while semantics are disabled.
        expect(calls, 0);

        // Enable semantics live and verify lazy activation.
        final semantics = tester.ensureSemantics();
        try {
          await tester.pump();
          expect(calls, greaterThan(0));

          expect(find.semantics.byLabel(RegExp('Roadmap')), findsOneWidget);
          expect(find.semantics.byLabel(RegExp('Sprints')), findsOneWidget);
          expect(find.semantics.byLabel(RegExp('Sprint 1')), findsOneWidget);
          // Occluded far-right span is excluded from semantics.
          expect(find.semantics.byLabel(RegExp('Sprint Far')), findsNothing);
          expect(
            find.semantics.byPredicate(
              (n) => n.identifier == 'header.plan.mz-timeline',
            ),
            findsOneWidget,
          );
          expect(
            find.semantics.byPredicate((n) => n.identifier == 'lane.0'),
            findsOneWidget,
          );
          expect(
            find.semantics.byPredicate((n) => n.identifier == 'span.0.0'),
            findsOneWidget,
          );
        } finally {
          semantics.dispose();
        }
      },
    );
  });

  group('MzTimelineWheelZoom keyboard & semantics actions', () {
    testWidgets('Ctrl/Cmd + +/-/0 zooms and semantics actions trigger zoom', (
      tester,
    ) async {
      final ctrl = MzTimelineController(
        start: DateTime(2026),
        end: DateTime(2026, 12, 31),
        today: DateTime(2026, 1, 10),
        initialDate: DateTime(2026, 1, 10),
      );
      addTearDown(ctrl.dispose);
      final focusNode = FocusNode();
      addTearDown(focusNode.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox(
            width: 800,
            height: 300,
            child: MzTimeline(
              controller: ctrl,
              child: MzTimelineWheelZoom(
                child: Focus(
                  focusNode: focusNode,
                  autofocus: true,
                  child: Builder(
                    builder: (context) => MzTable.builder(
                      controller: ctrl,
                      rowCount: 2,
                      rowKey: (i) => i,
                      columns: [
                        MzTimeline.column(
                          controller: MzTimeline.of(context),
                          barOf: (i) => MzTimelineBar(
                            start: DateTime(2026, 1, 5 + i),
                            end: DateTime(2026, 1, 10 + i),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(focusNode.hasFocus, isTrue);
      final initial = ctrl.dayExtent;

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.equal);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(ctrl.dayExtent, greaterThan(initial));

      final zoomedIn = ctrl.dayExtent;
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.minus);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(ctrl.dayExtent, lessThan(zoomedIn));

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit0);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(ctrl.zoom, MzTimeZoom.weeks);
      expect(ctrl.dayExtent, 28);

      // Verify lazy custom semantics actions exist when semantics turn on.
      final semantics = tester.ensureSemantics();
      try {
        await tester.pump();

        final owner = tester.binding.renderViews.first.owner!.semanticsOwner!;
        SemanticsNode? findNodeWithAction(SemanticsNode node, String label) {
          final data = node.getSemanticsData();
          final ids = data.customSemanticsActionIds;
          if (ids != null) {
            for (final id in ids) {
              if (CustomSemanticsAction.getAction(id)?.label == label) {
                return node;
              }
            }
          }
          SemanticsNode? hit;
          node.visitChildren((child) {
            hit ??= findNodeWithAction(child, label);
            return hit == null;
          });
          return hit;
        }

        const labels = DefaultMzTimelineLocalizations();
        final zoomNode = findNodeWithAction(
          owner.rootSemanticsNode!,
          labels.zoomIn,
        );
        expect(zoomNode, isNotNull);
        final before = ctrl.dayExtent;
        final zoomInId = CustomSemanticsAction.getIdentifier(
          CustomSemanticsAction(label: labels.zoomIn),
        );
        owner.performAction(
          zoomNode!.id,
          SemanticsAction.customAction,
          zoomInId,
        );
        await tester.pump();
        expect(ctrl.dayExtent, greaterThan(before));
      } finally {
        semantics.dispose();
      }
    });

    testWidgets(
      'header span rects stay in header coordinates with stable IDs across '
      'scroll, omits redundant isHeader inside table, and omits offscreen '
      'today',
      (tester) async {
        final ctrl = MzTimelineController(
          start: DateTime(2026),
          end: DateTime(2026, 12, 31),
          today: DateTime(2026, 11, 15),
          initialDate: DateTime(2026, 1, 10),
        );
        addTearDown(ctrl.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: SizedBox(
              width: 600,
              height: 300,
              child: MzTimeline(
                controller: ctrl,
                semantics: MzTimelineSemanticsResolver.identifiers(
                  (t) => switch (t) {
                    MzTimelineHeaderTarget() => 'hdr',
                    MzTimelineSpanTarget(:final spanIndex) => 'sp.$spanIndex',
                    _ => null,
                  },
                  identity: 'rect-test',
                ),
                child: MzTable.builder(
                  controller: ctrl,
                  rowCount: 1,
                  rowKey: (i) => i,
                  columns: [
                    MzTimeline.column(
                      controller: ctrl,
                      title: 'Plan',
                      lanes: [
                        MzTimelineLane(
                          label: 'Sprints',
                          spans: [
                            MzTimelineSpan(
                              start: DateTime(2026, 1, 8),
                              end: DateTime(2026, 1, 18),
                              label: 'Sprint A',
                            ),
                          ],
                        ),
                      ],
                      barOf: (_) => MzTimelineBar(
                        start: DateTime(2026, 1, 9),
                        end: DateTime(2026, 1, 12),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        final semantics = tester.ensureSemantics();
        try {
          await tester.pump();
          final hdrNode = tester.getSemantics(find.byType(MzTimelineHeader));
          // Today (Nov 15) is off-screen so header summary omits Today date.
          expect(hdrNode.label, isNot(contains('Today')));
          // Inside MzTable columnHeader, header omits redundant isHeader.
          expect(hdrNode.getSemanticsData().flagsCollection.isHeader, isFalse);

          final spanBefore = find.semantics
              .byPredicate((n) => n.identifier == 'sp.0')
              .evaluate()
              .single;
          final idBefore = spanBefore.id;
          // Rect y must be in the lane row (below the 3 calendar tiers),
          // NOT double-shifted up to y == 0.
          expect(spanBefore.rect.top, greaterThan(40));
          expect(spanBefore.rect.left, greaterThanOrEqualTo(0));

          // Scroll sideways keeping Sprint A visible; node ID stays stable.
          ctrl.scrollBy(56);
          await tester.pump();
          final spanAfter = find.semantics
              .byPredicate((n) => n.identifier == 'sp.0')
              .evaluate()
              .single;
          expect(spanAfter.id, idBefore);
          expect(spanAfter.rect.top, greaterThan(40));
        } finally {
          semantics.dispose();
        }
      },
    );

    testWidgets(
      'toggling MzTimeline.semantics and MzTimeline.column.semantics preserves '
      'child state (fixed tree shape) and InheritedTheme.capture propagates',
      (tester) async {
        var initCount = 0;
        final ctrl = MzTimelineController(
          start: DateTime(2026),
          end: DateTime(2026, 3, 31),
          today: DateTime(2026, 1, 10),
        );
        addTearDown(ctrl.dispose);

        Widget buildWith(MzTimelineSemanticsResolver? resolver) => MaterialApp(
          home: SizedBox(
            width: 600,
            height: 300,
            child: MzTimeline(
              controller: ctrl,
              semantics: resolver,
              semanticsId: 's1',
              child: _StateCounter(
                onInit: () => initCount++,
                child: MzTable.builder(
                  controller: ctrl,
                  rowCount: 1,
                  rowKey: (i) => i,
                  columns: [
                    MzTimeline.column(
                      controller: ctrl,
                      semantics: resolver,
                      barOf: (_) => MzTimelineBar(
                        start: DateTime(2026, 1, 5),
                        end: DateTime(2026, 1, 10),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        await tester.pumpWidget(buildWith(null));
        expect(initCount, 1);

        final active = MzTimelineSemanticsResolver.identifiers(
          (t) => 'id.${t.scopeId}',
          identity: 'active',
        );
        await tester.pumpWidget(buildWith(active));
        expect(initCount, 1, reason: 'null -> active must not remount child');

        await tester.pumpWidget(buildWith(MzSemanticsResolver.disabled));
        expect(initCount, 1, reason: 'active -> disabled must not remount');

        await tester.pumpWidget(buildWith(null));
        expect(initCount, 1, reason: 'disabled -> null must not remount');

        // Verify InheritedTheme.capture propagates MzTimelineSemantics.
        late CapturedThemes captured;
        await tester.pumpWidget(
          MzTimelineSemantics(
            resolver: active,
            scopeId: 'overlay-scope',
            child: Builder(
              builder: (context) {
                captured = InheritedTheme.capture(from: context, to: null);
                return const SizedBox();
              },
            ),
          ),
        );
        late MzTimelineSemanticsResolver? capturedResolver;
        late String? capturedScope;
        await tester.pumpWidget(
          captured.wrap(
            Builder(
              builder: (context) {
                capturedResolver = MzTimelineSemantics.maybeOf(context);
                capturedScope = MzTimelineSemantics.scopeIdOf(context);
                return const SizedBox();
              },
            ),
          ),
        );
        expect(capturedResolver, active);
        expect(capturedScope, 'overlay-scope');
      },
    );

    testWidgets(
      'two timelines on one screen keep isolated zoom semantic boundaries, '
      'clamped zoom stays silent, and MzTimeline without WheelZoom handles '
      'Ctrl+=/- keyboard zoom',
      (tester) async {
        final c1 = MzTimelineController(
          start: DateTime(2026),
          end: DateTime(2026, 6),
          today: DateTime(2026, 1, 10),
          minDayExtent: 28,
          maxDayExtent: 56,
        );
        final c2 = MzTimelineController(
          start: DateTime(2026),
          end: DateTime(2026, 6),
          today: DateTime(2026, 1, 10),
        );
        addTearDown(c1.dispose);
        addTearDown(c2.dispose);
        final focusNode = FocusNode();
        addTearDown(focusNode.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: Column(
              children: [
                Expanded(
                  child: MzTimeline(
                    controller: c1,
                    child: MzTimelineWheelZoom(
                      labels: const DefaultMzTimelineLocalizations(),
                      child: MzTable.builder(
                        controller: c1,
                        rowCount: 1,
                        rowKey: (i) => i,
                        columns: [
                          MzTimeline.column(
                            controller: c1,
                            barOf: (_) => MzTimelineBar(
                              start: DateTime(2026, 1, 5),
                              end: DateTime(2026, 1, 10),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: MzTimeline(
                    controller: c2,
                    child: Focus(
                      focusNode: focusNode,
                      autofocus: true,
                      child: MzTable.builder(
                        controller: c2,
                        rowCount: 1,
                        rowKey: (i) => i,
                        columns: [
                          MzTimeline.column(
                            controller: c2,
                            barOf: (_) => MzTimelineBar(
                              start: DateTime(2026, 1, 5),
                              end: DateTime(2026, 1, 10),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
        await tester.pump();
        expect(focusNode.hasFocus, isTrue);

        // MzTimeline WITHOUT MzTimelineWheelZoom still supports Ctrl+= zoom.
        final beforeC2 = c2.dayExtent;
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.equal);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
        expect(c2.dayExtent, greaterThan(beforeC2));
        expect(c1.dayExtent, 28, reason: 'c1 remained untouched');

        // Verify dark + highContrast header with lanes meets a11y guidelines,
        // and clamped zoom emits 0 announcements.
        final announcements = <Object?>[];
        tester.binding.defaultBinaryMessenger
            .setMockDecodedMessageHandler<dynamic>(
              SystemChannels.accessibility,
              (message) async {
                if (message is Map && message['type'] == 'announce') {
                  announcements.add(message['data']);
                }
                return null;
              },
            );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger
              .setMockDecodedMessageHandler<dynamic>(
                SystemChannels.accessibility,
                null,
              ),
        );

        final semantics = tester.ensureSemantics();
        try {
          await tester.pump();
          // c1 is already at minDayExtent (28); zoom-out action is clamped
          // and must stay silent.
          final owner = tester.binding.renderViews.first.owner!.semanticsOwner!;
          final zoomNode = find.semantics
              .byPredicate(
                (n) =>
                    n.getSemanticsData().customSemanticsActionIds != null &&
                    n.getSemanticsData().customSemanticsActionIds!.isNotEmpty &&
                    n.label == 'Timeline',
              )
              .evaluate()
              .single;
          final ids = zoomNode.getSemanticsData().customSemanticsActionIds!;
          // Order: zoomIn (0), zoomOut (1), resetZoom (2), jumpToToday (3).
          owner.performAction(
            zoomNode.id,
            SemanticsAction.customAction,
            ids[1],
          );
          await tester.pump();
          expect(announcements, isEmpty);

          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        } finally {
          semantics.dispose();
        }
      },
    );

    testWidgets('dark + highContrast header with lanes meets a11y guidelines', (
      tester,
    ) async {
      final ctrl = MzTimelineController(
        start: DateTime(2026),
        end: DateTime(2026, 3, 31),
        today: DateTime(2026, 1, 10),
      );
      addTearDown(ctrl.dispose);

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(size: Size(600, 300), highContrast: true),
          child: MaterialApp(
            theme: ThemeData.dark(useMaterial3: true),
            home: SizedBox(
              width: 600,
              height: 300,
              child: MzTimeline(
                controller: ctrl,
                child: MzTable.builder(
                  controller: ctrl,
                  rowCount: 1,
                  rowKey: (i) => i,
                  columns: [
                    MzTimeline.column(
                      controller: ctrl,
                      lanes: [
                        MzTimelineLane(
                          label: 'Milestones',
                          spans: [
                            MzTimelineSpan(
                              start: DateTime(2026, 1, 8),
                              end: DateTime(2026, 1, 8),
                              label: 'Launch',
                            ),
                            MzTimelineSpan(
                              start: DateTime(2026, 1, 12),
                              end: DateTime(2026, 1, 18),
                              label: 'Sprint',
                            ),
                          ],
                        ),
                      ],
                      barOf: (_) => MzTimelineBar(
                        start: DateTime(2026, 1, 5),
                        end: DateTime(2026, 1, 12),
                        label: 'Task 1',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      final semantics = tester.ensureSemantics();
      try {
        await tester.pump();
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      } finally {
        semantics.dispose();
      }
    });
  });
}

class _StateCounter extends StatefulWidget {
  const _StateCounter({required this.onInit, required this.child});
  final VoidCallback onInit;
  final Widget child;

  @override
  State<_StateCounter> createState() => _StateCounterState();
}

class _StateCounterState extends State<_StateCounter> {
  @override
  void initState() {
    super.initState();
    widget.onInit();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
