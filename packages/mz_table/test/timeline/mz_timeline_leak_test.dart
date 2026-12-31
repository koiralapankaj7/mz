// Port of test/legacy/timeline/mz_timeline_leak_test.dart: a timeline
// column's painted rows (the controller's one painter) and a new style,
// and the editable cells' hover card and drag, leave nothing to dispose.

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/timeline.dart';

import '../support/leak_probes.dart';
import '../support/timeline_harness.dart';

MzTimelineBar _barOf(int i) => MzTimelineBar(
  start: DateTime(2026, 1, 5 + i),
  end: DateTime(2026, 1, 11 + i),
);

void main() {
  enableLeakTracking();

  // `flutter_tester` does not reply to `SystemChannels.accessibility`
  // announcements, which would leave `pendingMessageCount > 0` during
  // `expectAllFreed`'s `_settlePlatformMessages` wait.
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockDecodedMessageHandler<dynamic>(
          SystemChannels.accessibility,
          (_) async => null,
        );
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockDecodedMessageHandler<dynamic>(
          SystemChannels.accessibility,
          null,
        );
  });

  testWidgets('painted rows and a new style leave nothing to dispose', (
    tester,
  ) async {
    final timeline = MzTimelineController(
      start: DateTime(2026),
      end: DateTime(2026, 12, 31),
      today: DateTime(2026),
    );
    addTearDown(timeline.dispose);
    Future<void> pump(double barHeight) => tester.pumpWidget(
      MaterialApp(
        home: MzTable.builder(
          controller: timeline,
          rowCount: 5,
          rowKey: (i) => i,
          columns: [
            MzTimeline.column(
              controller: timeline,
              barOf: _barOf,
              style: MzTimelineThemeData(barHeight: barHeight),
            ),
          ],
        ),
      ),
    );
    await pump(18);
    // Another style for the rows.
    await pump(20);
    final probes = weakTree(tester);
    await expectAllFreed(tester, probes);
  });

  testWidgets('a hover card and a drag in an editable timeline leave '
      'nothing to dispose', (tester) async {
    await pumpTimeline(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(
      location: TimelineHarness.at(DateTime(2026, 1, 8), 0),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await mouse.down(TimelineHarness.at(DateTime(2026, 1, 8), 0));
    await mouse.moveBy(const Offset(60, 0));
    await tester.pump();
    await mouse.up();
    await tester.pump();
    final probes = weakTree(tester);
    await expectAllFreed(tester, probes);
  });

  testWidgets('controller swap (owned -> external -> owned), header, and '
      'wheel zoom dispose cleanly without leaks and release references', (
    tester,
  ) async {
    final external = MzTimelineController(
      start: DateTime(2026),
      end: DateTime(2026, 6),
      today: DateTime(2026, 2),
    );
    addTearDown(external.dispose);

    Widget buildTree(MzTimelineController? ctrl) => MaterialApp(
      home: SizedBox(
        width: 800,
        height: 300,
        child: MzTimeline(
          controller: ctrl,
          start: ctrl == null ? DateTime(2026) : null,
          end: ctrl == null ? DateTime(2026, 6) : null,
          child: MzTimelineWheelZoom(
            child: Builder(
              builder: (context) => MzTable.builder(
                controller: ctrl,
                rowCount: 3,
                rowKey: (i) => i,
                columns: [
                  MzTimeline.column(
                    controller: MzTimeline.of(context),
                    barOf: _barOf,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    await tester.pumpWidget(buildTree(null));
    await tester.pump();
    final firstOwnedProbes = weakAll([
      MzTimeline.of(tester.element(find.byType(MzTable))),
    ]);
    await tester.pumpWidget(buildTree(external));
    await tester.pump();
    await expectFreed(tester, firstOwnedProbes);

    await tester.pumpWidget(buildTree(null));
    await tester.pump();
    final mountedProbes = weakTree(tester);
    await expectAllFreed(tester, mountedProbes);
  });

  testWidgets('MzTimelineLinks empty-list and unmount release all references', (
    tester,
  ) async {
    final timeline = MzTimelineController(
      start: DateTime(2026),
      end: DateTime(2026, 6),
      today: DateTime(2026, 2),
    );
    addTearDown(timeline.dispose);

    Widget buildTree(List<MzTimelineLink> links) => MaterialApp(
      home: SizedBox(
        width: 800,
        height: 300,
        child: MzTimeline(
          controller: timeline,
          child: MzTable.builder(
            controller: timeline,
            rowCount: 3,
            rowKey: (i) => i,
            itemExtent: 40,
            columns: [MzTimeline.column(controller: timeline, barOf: _barOf)],
            foregroundBuilder: (context) => MzTimelineLinks(
              controller: timeline,
              links: links,
              rowExtent: 40,
              rowOf: (key) => switch (key) {
                final int i => (
                  index: i,
                  start: _barOf(i).start,
                  end: _barOf(i).end,
                ),
                _ => null,
              },
            ),
          ),
        ),
      ),
    );

    await tester.pumpWidget(buildTree(const [MzTimelineLink(from: 0, to: 1)]));
    await tester.pump();
    await tester.pumpWidget(buildTree(const []));
    await tester.pump();
    final probes = weakTree(tester);
    await expectAllFreed(tester, probes);
  });

  testWidgets(
    'controller disposed before first layout clears _opening cleanly',
    (tester) async {
      final c = MzTimelineController(
        start: DateTime(2026),
        end: DateTime(2026, 6),
        today: DateTime(2026, 2),
      )..dispose();
      expect(c.hasColumn, isFalse);
    },
  );
}
