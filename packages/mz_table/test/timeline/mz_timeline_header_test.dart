// The timeline header's labels follow font changes. Port of
// test/legacy/timeline/mz_timeline_header_test.dart (the cells paint as
// one leaf render object each, rows by index).

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/extension.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/timeline/mz_timeline_cell.dart'
    show RenderMzTimelineRowCell;
import 'package:mz_table/src/timeline/mz_timeline_header.dart'
    show mzTimelineHeaderMarkerLabelColor;
import 'package:mz_table/src/timeline/mz_timeline_theme.dart'
    show mzTimelineContrastRatio;
import 'package:mz_table/timeline.dart';
import 'package:mz_table/timeline_material.dart';

void main() {
  _fontTests();
}

/// The painted boxes of the widgets of type [T].
List<RenderCustomPaint> _paintsOf<T>(WidgetTester tester) => tester
    .renderObjectList<RenderCustomPaint>(
      find.descendant(of: find.byType(T), matching: find.byType(CustomPaint)),
    )
    .toList();

void _fontTests() {
  // Web fallback fonts (symbols, CJK) that finish loading change the
  // labels: the label cache empties itself, and what paints the labels
  // in widgets of their own paints them again.
  testWidgets('a font change repaints the header and the editable cells', (
    tester,
  ) async {
    final controller = MzTimelineController(
      start: DateTime(2026),
      end: DateTime(2026, 3, 31),
      today: DateTime(2026, 1, 8),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: MzTable.builder(
          controller: controller,
          rowCount: 2,
          columns: [
            MzTimeline.column(
              controller: controller,
              barOf: (row) => MzTimelineBar(
                start: DateTime(2026, 1, 5 + row),
                end: DateTime(2026, 1, 9 + row),
                label: 'Task $row',
              ),
              editing: MzTimelineEditing(onChanged: (_) {}),
            ),
          ],
        ),
      ),
    );
    await tester.pump();
    final painted = <RenderObject>[
      ..._paintsOf<MzTimelineHeader>(tester),
      ...tester.allRenderObjects.whereType<RenderMzTimelineRowCell>(),
    ];
    expect(painted.length, greaterThan(2));
    expect(painted.where((box) => box.debugNeedsPaint), isEmpty);
    await tester.binding.handleSystemMessage(const {'type': 'fontsChange'});
    expect(painted.where((box) => !box.debugNeedsPaint), isEmpty);
  });

  // Moved from the timeline's own label cache (mz_timeline_controller_
  // text_cache_test), which the table's text cache replaces: a font change
  // lays the labels out again.
  testWidgets('a font change lays the labels out again in the table cache', (
    tester,
  ) async {
    final controller = MzTimelineController(
      start: DateTime(2026),
      end: DateTime(2026, 3, 31),
      today: DateTime(2026, 1, 8),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: MzTable.builder(
          controller: controller,
          rowCount: 2,
          columns: [
            MzTimeline.column(
              controller: controller,
              barOf: (row) => MzTimelineBar(
                start: DateTime(2026, 1, 5 + row),
                end: DateTime(2026, 1, 9 + row),
                label: '漢字 $row',
              ),
            ),
          ],
        ),
      ),
    );
    await tester.pump();
    final cache = MzTextCache.maybeOf(
      tester.element(find.byType(MzTimelineHeader)),
    )!;
    final header = _paintsOf<MzTimelineHeader>(tester).single;
    int misses() => cache.misses;
    header.markNeedsPaint();
    await tester.pump();
    final before = misses();
    header.markNeedsPaint();
    await tester.pump();
    expect(misses(), before, reason: 'a repaint finds its labels');
    await tester.binding.handleSystemMessage(const {'type': 'fontsChange'});
    await tester.pump();
    expect(misses(), greaterThan(before), reason: 'laid out again');
  });

  testWidgets('a header outside a table stops following font changes as it '
      'goes', (tester) async {
    final controller = MzTimelineController(
      start: DateTime(2026),
      end: DateTime(2026, 3, 31),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 800,
          height: 60,
          child: MzTimelineHeader(controller: controller),
        ),
      ),
    );
    final header = _paintsOf<MzTimelineHeader>(tester).single;
    await tester.binding.handleSystemMessage(const {'type': 'fontsChange'});
    expect(header.debugNeedsPaint, isTrue, reason: 'a live header hears it');
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    await tester.binding.handleSystemMessage(const {'type': 'fontsChange'});
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('standalone header lays out safely in unbounded constraints', (
    tester,
  ) async {
    final controller = MzTimelineController(
      start: DateTime(2026),
      end: DateTime(2026, 3, 31),
      today: DateTime(2026, 1, 15),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SingleChildScrollView(
            child: MzTimelineHeader(controller: controller),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    final size = tester.getSize(find.byType(MzTimelineHeader));
    expect(size.width, controller.contentWidth);
    expect(size.height, greaterThan(0));
  });

  testWidgets('header renders cleanly at 200% TextScaler, boldText, and RTL', (
    tester,
  ) async {
    final controller = MzTimelineController(
      start: DateTime(2026),
      end: DateTime(2026, 3, 31),
      zoom: MzTimeZoom.days,
      today: DateTime(2026, 1, 10),
      initialDate: DateTime(2026, 1, 10),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: MediaQuery(
            data: const MediaQueryData(
              textScaler: TextScaler.linear(2),
              boldText: true,
            ),
            child: SizedBox(
              width: 800,
              height: 300,
              child: MzTable.builder(
                controller: controller,
                rowCount: 1,
                rowKey: (i) => i,
                columns: [
                  MzTimeline.column(
                    controller: controller,
                    lanes: [
                      MzTimelineLane(
                        label: 'Releases',
                        spans: [
                          MzTimelineSpan(
                            start: DateTime(2026, 1, 5),
                            end: DateTime(2026, 1, 12),
                            label: 'Sprint 1',
                            color: const Color(0xFFFFEB3B),
                          ),
                          MzTimelineSpan(
                            start: DateTime(2026, 1, 10),
                            end: DateTime(2026, 1, 10),
                            label: 'v1.0',
                          ),
                        ],
                      ),
                    ],
                    barOf: (_) => MzTimelineBar(
                      start: DateTime(2026, 1, 8),
                      end: DateTime(2026, 1, 12),
                      label: 'Build',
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
    expect(tester.takeException(), isNull);
  });

  testWidgets('single-day lane marker labels achieve >= 4.5:1 contrast against '
      'headerColor under ColorScheme.highContrastDark and custom themes', (
    tester,
  ) async {
    final controller = MzTimelineController(
      start: DateTime(2026),
      end: DateTime(2026, 3, 31),
      today: DateTime(2026, 1, 10),
      initialDate: DateTime(2026, 1, 10),
    );
    addTearDown(controller.dispose);

    // 1. Flutter's built-in ColorScheme.highContrastDark():
    //    headerColor=#121212, laneColor=#66FFF9, laneTextStyle.color=#000000.
    final hcDark = ThemeData.from(
      colorScheme: const ColorScheme.highContrastDark(),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: hcDark,
        builder: MzMaterialTimelineTheme.builder,
        home: SizedBox(
          width: 800,
          height: 300,
          child: MzTimelineHeader(
            controller: controller,
            lanes: [
              MzTimelineLane(
                label: 'Milestones',
                spans: [
                  MzTimelineSpan(
                    start: DateTime(2026, 1, 10),
                    end: DateTime(2026, 1, 10),
                    label: 'v1.0',
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    final hcPainter = _paintsOf<MzTimelineHeader>(tester).single.painter;
    final hcInk = mzTimelineHeaderMarkerLabelColor(hcPainter)!;
    expect(
      mzTimelineContrastRatio(hcInk, hcDark.colorScheme.surface),
      greaterThanOrEqualTo(4.5),
    );

    // 2. Custom light headerColor + dark laneColor with white laneTextStyle.
    const customStyle = MzTimelineThemeData(
      headerColor: Color(0xFFFFFFFF),
      laneColor: Color(0xFF1A237E),
      laneTextStyle: TextStyle(fontSize: 11, color: Color(0xFFFFFFFF)),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 800,
          height: 300,
          child: MzTimelineHeader(
            controller: controller,
            style: customStyle,
            lanes: [
              MzTimelineLane(
                label: 'Milestones',
                spans: [
                  MzTimelineSpan(
                    start: DateTime(2026, 1, 10),
                    end: DateTime(2026, 1, 10),
                    label: 'GA',
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    final customPainter = _paintsOf<MzTimelineHeader>(tester).single.painter;
    final customInk = mzTimelineHeaderMarkerLabelColor(customPainter)!;
    expect(
      mzTimelineContrastRatio(customInk, const Color(0xFFFFFFFF)),
      greaterThanOrEqualTo(4.5),
    );
  });

  testWidgets(
    'header zoom semantics action announces percentage for intermediate '
    'extents',
    (tester) async {
      final announcements = <String>[];
      tester.binding.defaultBinaryMessenger
          .setMockDecodedMessageHandler<dynamic>(SystemChannels.accessibility, (
            message,
          ) async {
            if (message is Map && message['type'] == 'announce') {
              final data = message['data'] as Map<Object?, Object?>?;
              if (data?['message'] case final String text) {
                announcements.add(text);
              }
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

      final controller = MzTimelineController(
        start: DateTime(2026),
        end: DateTime(2026, 3, 31),
        today: DateTime(2026, 1, 10),
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox(
            width: 600,
            height: 200,
            child: MzTimelineHeader(controller: controller),
          ),
        ),
      );
      final semantics = tester.ensureSemantics();
      try {
        await tester.pump();
        final owner = tester.binding.renderViews.first.owner!.semanticsOwner!;
        final node = tester.getSemantics(find.byType(MzTimelineHeader));
        final ids = node.getSemanticsData().customSemanticsActionIds!;
        // Trigger zoomIn (first custom action): 28 * 1.15 -> 115%.
        owner.performAction(node.id, SemanticsAction.customAction, ids[0]);
        await tester.pump();
        expect(announcements, hasLength(1));
        expect(announcements.single, contains('115%'));
      } finally {
        semantics.dispose();
      }
    },
  );
}
