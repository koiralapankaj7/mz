// Leak tests for MzTimelinePainter GPU shaders (striped bars & progress
// tracks) and bounded _onBarStyles cache.

import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/extension.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/timeline.dart';

import '../support/leak_probes.dart';

void main() {
  enableLeakTracking();

  testWidgets(
    'striped and progress bars dispose evicted and cached shaders on dispose',
    (tester) async {
      final controller = MzTimelineController(
        start: DateTime(2026),
        end: DateTime(2026, 6, 30),
        today: DateTime(2026, 1, 15),
      );
      addTearDown(controller.dispose);
      final cache = MzTextCache();
      addTearDown(cache.dispose);

      final painter = controller.painter
        ..use(
          MzTimelineThemeData.fallback,
          TextScaler.noScaling,
          TextDirection.ltr,
          cache,
        );
      const rect = Rect.fromLTWH(0, 0, 1200, 40);
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);

      // Paint 30 distinct colors (> 16 shader cache limit) for both striped
      // bars and progress tracks, forcing eviction & disposal of old shaders.
      for (var i = 0; i < 30; i++) {
        final color = Color.fromARGB(255, (i * 9) % 256, 80, 180);
        painter.paintBar(
          canvas,
          rect,
          rect,
          MzTimelineBar(
            start: DateTime(2026, 1, 2),
            end: DateTime(2026, 1, 20),
            color: color,
            striped: true,
            progress: 0.5,
            label: 'Task $i',
          ),
          opacity: 0.5 + (i % 5) * 0.1,
        );
      }
      recorder.endRecording().dispose();
      // Disposing painter must dispose all remaining cached shaders.
      painter.dispose();
    },
  );

  testWidgets(
    'striped and progress bars in a mounted table leave no leaked shaders',
    (tester) async {
      final timeline = MzTimelineController(
        start: DateTime(2026),
        end: DateTime(2026, 6, 30),
        today: DateTime(2026, 1, 10),
      );
      addTearDown(timeline.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox(
            width: 800,
            height: 400,
            child: MzTable.builder(
              controller: timeline,
              rowCount: 24,
              rowKey: (i) => i,
              itemExtent: 40,
              columns: [
                MzTimeline.column(
                  controller: timeline,
                  barOf: (i) => MzTimelineBar(
                    start: DateTime(2026, 1, 3 + (i % 10)),
                    end: DateTime(2026, 1, 20 + (i % 10)),
                    color: Color.fromARGB(255, (i * 11) % 256, 70, 140),
                    striped: i.isEven,
                    progress: (i % 5) / 4,
                    label: 'Row $i',
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pumpWidget(const SizedBox());
    },
  );
}
