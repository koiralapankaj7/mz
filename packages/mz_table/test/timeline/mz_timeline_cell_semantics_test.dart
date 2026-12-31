// Semantics, MzSemanticsResolver, MzLazySemanticsMixin, and WCAG guideline
// tests for MzTimelineRowCell and MzTimelineEditableCell.

import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/timeline.dart';

FinderBase<SemanticsNode> _byIdentifier(String id) =>
    find.semantics.byPredicate((node) => node.identifier == id);

void main() {
  testWidgets(
    'MzTimelineSemantics resolver is never called while semantics are off '
    'and activates live when semantics turn on',
    (tester) async {
      final seen = <MzTimelineSemanticTarget>[];
      final resolver = MzTimelineSemanticsResolver.identifiers((target) {
        seen.add(target);
        return switch (target) {
          MzTimelineCellTarget(:final rowIndex, :final hasBar) =>
            'cell.$rowIndex.${hasBar ? 'bar' : 'empty'}',
          MzTimelineBarTarget(:final rowIndex, :final milestone) =>
            'bar.$rowIndex.${milestone ? 'ms' : 'span'}',
          MzTimelineOffscreenArrowTarget(:final rowIndex, :final forward) =>
            'arrow.$rowIndex.${forward ? 'next' : 'prev'}',
          _ => null,
        };
      }, identity: 'lazy-test');

      final timeline = MzTimelineController(
        start: DateTime(2026),
        end: DateTime(2026, 12, 31),
        today: DateTime(2026, 1, 5),
        initialDate: DateTime(2026, 1, 5),
      );
      addTearDown(timeline.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox(
            width: 800,
            height: 280,
            child: MzTimelineSemantics(
              resolver: resolver,
              scopeId: 'gantt',
              child: MzTimeline(
                controller: timeline,
                child: MzTable.builder(
                  controller: timeline,
                  rowCount: 3,
                  rowKey: (i) => 'r$i',
                  itemExtent: 48,
                  columns: [
                    MzTimeline.column(
                      controller: timeline,
                      barOf: (i) => switch (i) {
                        0 => MzTimelineBar(
                          start: DateTime(2026, 1, 5),
                          end: DateTime(2026, 1, 12),
                          label: 'Alpha',
                        ),
                        1 => null,
                        _ => MzTimelineBar(
                          start: DateTime(2026, 11),
                          end: DateTime(2026, 11, 10),
                          label: 'Far',
                        ),
                      },
                      editing: MzTimelineEditing(
                        onChanged: (_) {},
                        onCreated: (_) {},
                        onTap: (_) {},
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
      // Semantics are off: resolver MUST have 0 invocations.
      expect(seen, isEmpty);

      // Turn semantics on live: MzLazySemanticsMixin wakes cells.
      final semantics = tester.ensureSemantics();
      try {
        await tester.pump();

        expect(seen, isNotEmpty);
        expect(
          seen.whereType<MzTimelineCellTarget>().any(
            (t) => t.rowIndex == 1 && !t.hasBar && t.scopeId == 'gantt',
          ),
          isTrue,
        );
        expect(
          seen.whereType<MzTimelineBarTarget>().any(
            (t) => t.rowIndex == 0 && !t.milestone && t.scopeId == 'gantt',
          ),
          isTrue,
        );
        expect(
          seen.whereType<MzTimelineOffscreenArrowTarget>().any(
            (t) => t.rowIndex == 2 && t.forward && t.scopeId == 'gantt',
          ),
          isTrue,
        );
        expect(_byIdentifier('bar.0.span'), findsOne);
        expect(_byIdentifier('cell.0.bar'), findsOne);
        expect(_byIdentifier('cell.1.empty'), findsOne);
        expect(_byIdentifier('cell.2.bar'), findsOne);
        expect(_byIdentifier('bar.2.span'), findsOne);
        expect(_byIdentifier('arrow.2.next'), findsOne);

        // Verify cell container is non-button and hosts bar + offscreen arrow
        // as siblings (no button > button nesting and no target clobbering).
        final cell2 = _byIdentifier('cell.2.bar').evaluate().single;
        final bar2 = _byIdentifier('bar.2.span').evaluate().single;
        final arrow2 = _byIdentifier('arrow.2.next').evaluate().single;
        expect(cell2.getSemanticsData().flagsCollection.isButton, isFalse);
        expect(bar2.parent, same(cell2));
        expect(arrow2.parent, same(cell2));
      } finally {
        semantics.dispose();
      }
    },
    semanticsEnabled: false,
  );

  testWidgets(
    'identifier-only update flushes cleanly and disabled resolver opts out',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        var prefix = 'v1';
        MzTimelineSemanticsResolver? resolver =
            MzTimelineSemanticsResolver.identifiers(
              (target) => switch (target) {
                MzTimelineBarTarget(:final rowIndex) => '$prefix.bar.$rowIndex',
                _ => null,
              },
              identity: prefix,
            );

        final timeline = MzTimelineController(
          start: DateTime(2026),
          end: DateTime(2026, 4),
          today: DateTime(2026, 1, 5),
        );
        addTearDown(timeline.dispose);

        late StateSetter rebuild;
        await tester.pumpWidget(
          MaterialApp(
            home: StatefulBuilder(
              builder: (context, setState) {
                rebuild = setState;
                return SizedBox(
                  width: 800,
                  height: 200,
                  child: MzTimelineSemantics(
                    resolver: resolver ?? MzSemanticsResolver.disabled,
                    child: MzTimeline(
                      controller: timeline,
                      child: MzTable.builder(
                        controller: timeline,
                        rowCount: 1,
                        rowKey: (i) => i,
                        itemExtent: 48,
                        columns: [
                          MzTimeline.column(
                            controller: timeline,
                            barOf: (_) => MzTimelineBar(
                              start: DateTime(2026, 1, 5),
                              end: DateTime(2026, 1, 10),
                              label: 'Build',
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        );
        await tester.pump();
        expect(_byIdentifier('v1.bar.0'), findsOne);

        // Update identifier only (identity changes): must flush.
        rebuild(() {
          prefix = 'v2';
          resolver = MzTimelineSemanticsResolver.identifiers(
            (target) => switch (target) {
              MzTimelineBarTarget(:final rowIndex) => '$prefix.bar.$rowIndex',
              _ => null,
            },
            identity: prefix,
          );
        });
        await tester.pump();
        expect(_byIdentifier('v2.bar.0'), findsOne);

        // Disabled resolver suppresses identifiers.
        rebuild(() => resolver = MzSemanticsResolver.disabled);
        await tester.pump();
        expect(_byIdentifier('v2.bar.0'), findsNothing);
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'cell semantics report empty cells, bar metadata, readOnly, button, '
    'focused state, and offscreen arrow tap',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        final created = <MzTimelineBarChange>[];
        final tapped = <MzTableVicinity>[];
        final timeline = MzTimelineController(
          start: DateTime(2026),
          end: DateTime(2026, 12, 31),
          today: DateTime(2026, 1, 5),
        );
        addTearDown(timeline.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: SizedBox(
              width: 800,
              height: 360,
              child: MzTimeline(
                controller: timeline,
                child: MzTable.builder(
                  controller: timeline,
                  rowCount: 4,
                  rowKey: (i) => i,
                  itemExtent: 48,
                  columns: [
                    MzTimeline.column(
                      controller: timeline,
                      barOf: (i) => switch (i) {
                        0 => MzTimelineBar(
                          start: DateTime(2026, 1, 5),
                          end: DateTime(2026, 1, 12),
                          label: 'Design',
                          progress: 0.75,
                          striped: true,
                          baselineStart: DateTime(2026, 1, 3),
                          baselineEnd: DateTime(2026, 1, 10),
                        ),
                        1 => null,
                        2 => MzTimelineBar(
                          start: DateTime(2026, 1, 6),
                          end: DateTime(2026, 1, 14),
                          label: 'Locked',
                        ),
                        _ => MzTimelineBar(
                          start: DateTime(2026, 11, 2),
                          end: DateTime(2026, 11, 8),
                          label: 'Later',
                        ),
                      },
                      editing: MzTimelineEditing(
                        canEdit: (row) => row != 2,
                        onChanged: (_) {},
                        onCreated: created.add,
                        onTap: tapped.add,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        // Row 0: progress, baseline, striped, button + onTap.
        final designNode = find.semantics
            .byLabel(RegExp(r'^Design\b'))
            .evaluate()
            .single;
        final designData = designNode.getSemanticsData();
        expect(designData.label, contains('75% complete'));
        expect(designData.label, contains('baseline'));
        expect(designData.label, contains('estimated'));
        expect(designData.flagsCollection.isButton, isTrue);
        expect(designData.hasAction(SemanticsAction.tap), isTrue);
        designNode.owner!.performAction(designNode.id, SemanticsAction.tap);
        expect(tapped.map((c) => c.row), [0]);

        // Row 1: empty editable cell has label + onTap that creates a bar.
        final emptyNode = find.semantics.byLabel('No bar').evaluate().single;
        final emptyData = emptyNode.getSemanticsData();
        expect(emptyData.flagsCollection.isButton, isTrue);
        expect(emptyData.hasAction(SemanticsAction.tap), isTrue);
        emptyNode.owner!.performAction(emptyNode.id, SemanticsAction.tap);
        expect(created, hasLength(1));
        expect(created.single.cell.row, 1);

        // Row 2: !canEdit -> readOnly.
        final lockedData = find.semantics
            .byLabel(RegExp(r'^Locked\b'))
            .evaluate()
            .single
            .getSemanticsData();
        expect(lockedData.flagsCollection.isReadOnly, isTrue);

        // Focus row 0 via Tab -> isFocused is true!
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        final focusedData = find.semantics
            .byLabel(RegExp(r'^Design\b'))
            .evaluate()
            .single
            .getSemanticsData();
        expect(focusedData.flagsCollection.isFocused, ui.Tristate.isTrue);

        // Row 3: offscreen bar reports direction and emits offscreen arrow
        // child button whose tap scrolls to the bar.
        final laterData = find.semantics
            .byLabel(RegExp(r'^Later\b'))
            .evaluate()
            .single
            .getSemanticsData();
        expect(laterData.label, contains('Bar is later off screen'));
        final arrowNode = find.semantics
            .byLabel('Scroll forward to bar')
            .evaluate()
            .single;
        expect(arrowNode.getSemanticsData().flagsCollection.isButton, isTrue);
        arrowNode.owner!.performAction(arrowNode.id, SemanticsAction.tap);
        await tester.pumpAndSettle();
        expect(timeline.visibleExtent!.start, greaterThan(28 * 250));
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets('meets accessibility tap target and contrast guidelines', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      final timeline = MzTimelineController(
        start: DateTime(2026),
        end: DateTime(2026, 12, 31),
        today: DateTime(2026, 1, 5),
        initialDate: DateTime(2026, 1, 5),
      );
      addTearDown(timeline.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox(
            width: 800,
            height: 360,
            child: MzTimeline(
              controller: timeline,
              child: MzTable.builder(
                controller: timeline,
                rowCount: 3,
                rowKey: (i) => i,
                itemExtent: 48,
                columns: [
                  MzTimeline.column(
                    controller: timeline,
                    barOf: (i) => switch (i) {
                      0 => MzTimelineBar(
                        start: DateTime(2026, 1, 5),
                        end: DateTime(2026, 1, 15),
                        label: 'Build',
                      ),
                      1 => null,
                      _ => MzTimelineBar(
                        start: DateTime(2026, 11, 2),
                        end: DateTime(2026, 11, 8),
                        label: 'Ship',
                      ),
                    },
                    editing: MzTimelineEditing(
                      onChanged: (_) {},
                      onCreated: (_) {},
                      onTap: (_) {},
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
    } finally {
      semantics.dispose();
    }
  });

  testWidgets(
    'meets accessibility guidelines in dark theme and high-contrast mode',
    (tester) async {
      for (final (theme, highContrast) in [
        (ThemeData.dark(), false),
        (ThemeData.light(), true),
        (ThemeData.dark(), true),
      ]) {
        final semantics = tester.ensureSemantics();
        try {
          final timeline = MzTimelineController(
            start: DateTime(2026),
            end: DateTime(2026, 12, 31),
            today: DateTime(2026, 1, 5),
            initialDate: DateTime(2026, 1, 5),
          );
          try {
            await tester.pumpWidget(
              MediaQuery(
                data: MediaQueryData(highContrast: highContrast),
                child: MaterialApp(
                  theme: theme,
                  home: SizedBox(
                    width: 800,
                    height: 360,
                    child: MzTimeline(
                      controller: timeline,
                      child: MzTable.builder(
                        controller: timeline,
                        rowCount: 3,
                        rowKey: (i) => i,
                        itemExtent: 48,
                        columns: [
                          MzTimeline.column(
                            controller: timeline,
                            barOf: (i) => switch (i) {
                              0 => MzTimelineBar(
                                start: DateTime(2026, 1, 5),
                                end: DateTime(2026, 1, 15),
                                label: 'Build',
                              ),
                              1 => null,
                              _ => MzTimelineBar(
                                start: DateTime(2026, 11, 2),
                                end: DateTime(2026, 11, 8),
                                label: 'Ship',
                              ),
                            },
                            editing: MzTimelineEditing(
                              onChanged: (_) {},
                              onCreated: (_) {},
                              onTap: (_) {},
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
            await expectLater(
              tester,
              meetsGuideline(labeledTapTargetGuideline),
            );
            await expectLater(
              tester,
              meetsGuideline(androidTapTargetGuideline),
            );
            await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
            await expectLater(tester, meetsGuideline(textContrastGuideline));
          } finally {
            await tester.pumpWidget(const SizedBox.shrink());
            timeline.dispose();
          }
        } finally {
          semantics.dispose();
        }
      }
    },
  );

  testWidgets(
    'const MzTimelineEditing() and onTap-only bars report isReadOnly = true',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        for (final editing in [
          const MzTimelineEditing(),
          MzTimelineEditing(onTap: (_) {}),
        ]) {
          final timeline = MzTimelineController(
            start: DateTime(2026),
            end: DateTime(2026, 6),
            today: DateTime(2026, 1, 5),
          );
          try {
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
                      itemExtent: 48,
                      columns: [
                        MzTimeline.column(
                          controller: timeline,
                          barOf: (_) => MzTimelineBar(
                            start: DateTime(2026, 1, 5),
                            end: DateTime(2026, 1, 12),
                            label: 'Inspect',
                          ),
                          editing: editing,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
            await tester.pump();
            final data = find.semantics
                .byLabel(RegExp(r'^Inspect\b'))
                .evaluate()
                .single
                .getSemanticsData();
            expect(data.flagsCollection.isReadOnly, isTrue);
            expect(data.flagsCollection.isButton, editing.onTap != null);
          } finally {
            await tester.pumpWidget(const SizedBox.shrink());
            timeline.dispose();
          }
        }
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'textScaler change updates cell semantics cleanly and custom hover card '
    'preserves interactive child semantics',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        var scale = 1.0;
        var customCard = false;
        late StateSetter rebuild;
        final timeline = MzTimelineController(
          start: DateTime(2026),
          end: DateTime(2026, 6),
          today: DateTime(2026, 1, 5),
        );
        addTearDown(timeline.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: StatefulBuilder(
              builder: (context, setState) {
                rebuild = setState;
                return MediaQuery(
                  data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                  child: SizedBox(
                    width: 800,
                    height: 240,
                    child: MzTimeline(
                      controller: timeline,
                      child: MzTable.builder(
                        controller: timeline,
                        rowCount: 1,
                        rowKey: (i) => i,
                        itemExtent: 56,
                        columns: [
                          MzTimeline.column(
                            controller: timeline,
                            barOf: (_) => MzTimelineBar(
                              start: DateTime(2026, 1, 5),
                              end: DateTime(2026, 1, 12),
                              label: 'CardTask',
                            ),
                            editing: MzTimelineEditing(
                              onChanged: (_) {},
                              hoverCardBuilder: customCard
                                  ? (_, _, _) => Semantics(
                                      button: true,
                                      child: const Text('Inspect details'),
                                    )
                                  : null,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        );
        await tester.pump();

        // Focus row 0 so default hover card appears; default card excludes
        // semantics so dates are not duplicated.
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(find.semantics.byLabel(RegExp('8 days')), findsNothing);

        // Switch to 200% textScaler and custom interactive hoverCardBuilder.
        rebuild(() {
          scale = 2.0;
          customCard = true;
        });
        await tester.pump();
        expect(find.semantics.byLabel('Inspect details'), findsOne);
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'occluded timeline column in horizontal cache area emits no offscreen '
    'arrow or negative-width SemanticsNode',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        final timeline = MzTimelineController(
          start: DateTime(2026),
          end: DateTime(2026, 12, 31),
          today: DateTime(2026, 1, 5),
        );
        addTearDown(timeline.dispose);
        final horizontal = ScrollController();
        addTearDown(horizontal.dispose);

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
                  itemExtent: 48,
                  horizontalDetails: ScrollableDetails.horizontal(
                    controller: horizontal,
                  ),
                  columns: [
                    MzColumn(
                      id: 'wide',
                      width: const MzColumnWidth.fixed(900),
                      text: (_) => 'Leading',
                    ),
                    MzTimeline.column(
                      controller: timeline,
                      barOf: (_) => MzTimelineBar(
                        start: DateTime(2026, 11, 2),
                        end: DateTime(2026, 11, 8),
                        label: 'FarAway',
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
        // Scroll back to 0 so the 900 px leading column fills the 800 px
        // viewport and the timeline column sits occluded off-screen to the
        // right (visibleExtent.end <= 0).
        horizontal.jumpTo(0);
        await tester.pump();
        expect(timeline.visibleExtent!.end, lessThanOrEqualTo(0));

        // While the timeline column sits completely off-screen to the right,
        // no offscreen arrow node is emitted and no SemanticsNode has a
        // negative width.
        expect(find.semantics.byLabel('Scroll forward to bar'), findsNothing);
        expect(find.semantics.byLabel('Scroll back to bar'), findsNothing);
        void checkNonNegative(SemanticsNode node) {
          expect(node.rect.width, greaterThanOrEqualTo(0));
          expect(node.rect.height, greaterThanOrEqualTo(0));
          node.visitChildren((child) {
            checkNonNegative(child);
            return true;
          });
        }

        final root = tester
            .renderObject(find.byType(MaterialApp))
            .owner!
            .semanticsOwner!
            .rootSemanticsNode!;
        checkNonNegative(root);
        for (final node
            in find.semantics.byLabel(RegExp(r'^FarAway\b')).evaluate()) {
          expect(
            node.getSemanticsData().label,
            isNot(contains('Bar is later off screen')),
          );
        }

        // Scroll right so the timeline column enters the viewport -> arrow
        // appears with a valid positive rect.
        horizontal.jumpTo(500);
        await tester.pump();
        final arrow = find.semantics
            .byLabel('Scroll forward to bar')
            .evaluate()
            .single;
        expect(arrow.rect.width, greaterThan(0));
        expect(arrow.rect.height, greaterThan(0));
      } finally {
        semantics.dispose();
      }
    },
  );
}
