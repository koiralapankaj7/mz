// The timeline rows' painter (MzTimelinePainter): stripes, progress and
// previews without clips or layers. The 1:1 port of
// test/legacy/timeline/mz_timeline_paint_test.dart (one painter per
// controller, no item type).

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/extension.dart';
import 'package:mz_table/src/timeline/mz_timeline_painter.dart';
import 'package:mz_table/src/timeline/mz_timeline_theme.dart';
import 'package:mz_table/timeline.dart';

void main() {
  // Labels follow font changes, which the painting binding reports.
  TestWidgetsFlutterBinding.ensureInitialized();
  late MzTimelinePainter painter;
  const rect = Rect.fromLTWH(0, 0, 2000, 40);

  setUp(() {
    final controller = MzTimelineController(
      start: DateTime(2026),
      end: DateTime(2026, 12, 31),
    );
    addTearDown(controller.dispose);
    // The labels are laid out through a table's text cache.
    final text = MzTextCache();
    addTearDown(text.dispose);
    painter = controller.painter
      ..use(
        MzTimelineThemeData.fallback,
        TextScaler.noScaling,
        TextDirection.ltr,
        text,
      );
  });

  // Thirty days, wide enough for a hundred stripes.
  MzTimelineBar bar({bool striped = false, double? progress, String? label}) =>
      MzTimelineBar(
        start: DateTime(2026, 1, 5),
        end: DateTime(2026, 2, 3),
        striped: striped,
        progress: progress,
        label: label,
      );

  void paint(Canvas canvas, MzTimelineBar bar, {double opacity = 1}) =>
      painter.paintBar(canvas, rect, rect, bar, opacity: opacity);

  test('a bar label is drawn as one paragraph', () {
    final cache = MzTextCache();
    addTearDown(cache.dispose);
    painter.use(
      MzTimelineThemeData.fallback,
      TextScaler.noScaling,
      TextDirection.ltr,
      cache,
    );
    void labelled(Canvas canvas) => paint(canvas, bar(label: 'Review'));
    expect(labelled, paintsExactlyCountTimes(#drawParagraph, 1));
  });

  test('a striped bar fills once, without lines or a clip', () {
    void striped(Canvas canvas) => paint(canvas, bar(striped: true));
    expect(striped, paintsExactlyCountTimes(#drawLine, 0));
    expect(striped, paintsExactlyCountTimes(#clipRRect, 0));
    expect(striped, paintsExactlyCountTimes(#drawRRect, 1));
    expect(
      striped,
      paints..something((method, arguments) {
        if (method != #drawRRect) return false;
        expect((arguments[1] as Paint).shader, isNotNull);
        return true;
      }),
    );
  });

  test('progress follows the rounded ends without a clip', () {
    // Two pixels into the bar's rounded ends.
    final corner = 2 / painter.barRect(rect, bar()).width;
    for (final progress in [0.0, corner, 0.5, 1 - corner, 1.0]) {
      void bar_(Canvas canvas) => paint(canvas, bar(progress: progress));
      final reason = 'progress $progress';
      expect(bar_, paintsExactlyCountTimes(#clipRRect, 0), reason: reason);
      // A rect clip only where the progress ends in a rounded end.
      expect(
        bar_,
        paintsExactlyCountTimes(
          #clipRect,
          progress == corner || progress == 1 - corner ? 1 : 0,
        ),
        reason: reason,
      );
      // The bar, its track, and the part done.
      expect(
        bar_,
        paintsExactlyCountTimes(#drawRRect, progress == 0 ? 2 : 3),
        reason: reason,
      );
    }
    expect(
      (Canvas canvas) => paint(canvas, bar(progress: 0.5)),
      paints
        ..rrect(color: painter.style.barColor)
        ..something((method, arguments) {
          if (method != #drawRRect) return false;
          expect((arguments[1] as Paint).shader, isNotNull);
          return true;
        }),
    );
  });

  test('a preview fades its colors instead of painting in a layer', () {
    void preview(Canvas canvas) =>
        paint(canvas, bar(progress: 0.5, label: 'Build'), opacity: 0.3);
    expect(preview, paintsExactlyCountTimes(#saveLayer, 0));
    final color = painter.style.barColor!;
    expect(
      preview,
      paints
        ..rrect(color: color.withValues(alpha: color.a * 0.3))
        ..paragraph(),
    );
  });

  test('light custom bar in dark theme chooses WCAG-contrasting dark ink', () {
    final dark = MzTimelineThemeData.fallback.copyWith(
      headerColor: const Color(0xFF121212),
      barColor: const Color(0xFF2C2C2C),
      barTextStyle: const TextStyle(fontSize: 12, color: Color(0xFFE6E8EB)),
    );
    const brightYellow = Color(0xFFFFEB3B);
    final ink = mzTimelineContrastInk(
      brightYellow,
      preferred: dark.barTextStyle!.color,
      backdrop: dark.headerColor,
    );
    expect(
      mzTimelineContrastRatio(ink, brightYellow),
      greaterThanOrEqualTo(4.5),
    );
    expect(mzTimelineIsDark(brightYellow), isFalse);
  });

  test('TextScaler 2.0x scales barHeight and degenerate height stays safe', () {
    final cache = MzTextCache();
    addTearDown(cache.dispose);
    painter.use(
      MzTimelineThemeData.fallback,
      const TextScaler.linear(2),
      TextDirection.ltr,
      cache,
      boldText: true,
    );
    // 20 * 2.0 = 40, clamped to rect.height - 4 = 36 on a 40px row.
    final scaled = painter.barRect(rect, bar());
    expect(scaled.height, 36);

    // Degenerate row height < 4 must never produce negative height or crash.
    const tiny = Rect.fromLTWH(0, 0, 2000, 2);
    final tinyBar = painter.barRect(tiny, bar(label: 'Tiny'));
    expect(tinyBar.height, 0);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    painter.paintBar(canvas, tiny, tiny, bar(label: 'Tiny', progress: 0.5));
    recorder.endRecording().dispose();
  });

  test('grid background handles Float64 offsets past 131k px and caches', () {
    final wide = MzTimelineController(
      start: DateTime(2015),
      end: DateTime(2030, 12, 31),
      zoom: MzTimeZoom.days,
    );
    addTearDown(wide.dispose);
    final cache = MzTextCache();
    addTearDown(cache.dispose);
    final p = wide.painter
      ..use(
        MzTimelineThemeData.fallback,
        TextScaler.noScaling,
        TextDirection.ltr,
        cache,
      );
    // Past 131,072 px (2025 is ~3650 days * 52 px = ~190,000 px).
    final x0 = wide.xOfDate(DateTime(2025, 6));
    expect(x0, greaterThan(131072));
    final full = Rect.fromLTWH(0, 0, wide.contentWidth, 40);
    final clip = Rect.fromLTWH(x0, 0, 800, 40);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    // Paint multiple rows sharing the same frame grid cache.
    for (var row = 0; row < 5; row++) {
      final rowRect = full.shift(Offset(0, row * 40.0));
      final rowClip = clip.shift(Offset(0, row * 40.0));
      p.paintBackground(canvas, rowRect, rowClip);
    }
    recorder.endRecording().dispose();
  });

  test('outside bar labels cull offscreen and paint in RTL without error', () {
    final cache = MzTextCache();
    addTearDown(cache.dispose);
    final shortBar = MzTimelineBar(
      start: DateTime(2026, 1, 5),
      end: DateTime(2026, 1, 5),
      label: 'Long label that sits outside',
    );
    // LTR clipped before the bar's right edge -> culled (0 paragraphs).
    painter.use(
      MzTimelineThemeData.fallback,
      TextScaler.noScaling,
      TextDirection.ltr,
      cache,
    );
    final barBox = painter.barRect(rect, shortBar);
    final leftClip = Rect.fromLTRB(0, 0, barBox.right, 40);
    expect(
      (Canvas canvas) => painter.paintBar(canvas, rect, leftClip, shortBar),
      paintsExactlyCountTimes(#drawParagraph, 0),
    );

    // RTL paints milestone & outside label cleanly.
    painter.use(
      MzTimelineThemeData.fallback,
      TextScaler.noScaling,
      TextDirection.rtl,
      cache,
    );
    final milestone = MzTimelineBar.milestone(
      DateTime(2026, 1, 15),
      label: 'Release',
    );
    expect(
      (Canvas canvas) => painter.paintBar(canvas, rect, rect, milestone),
      paintsExactlyCountTimes(#drawParagraph, 1),
    );
    expect(
      (Canvas canvas) => painter.paintBar(canvas, rect, rect, shortBar),
      paintsExactlyCountTimes(#drawParagraph, 1),
    );
  });

  test('bounded _onBarStyles handles >100 distinct bar colors cleanly', () {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    for (var i = 0; i < 100; i++) {
      final box = painter.paintBar(
        canvas,
        rect,
        rect,
        MzTimelineBar(
          start: DateTime(2026, 1, 5),
          end: DateTime(2026, 2, 3),
          color: Color.fromARGB(255, (i * 5) % 256, (i * 7) % 256, 120),
          label: 'Bar $i',
        ),
      );
      expect(box.isEmpty, isFalse);
    }
    recorder.endRecording().dispose();
  });

  double contrastRatio(Color fg, Color bg) {
    final blended = Color.alphaBlend(fg, bg);
    final l1 = blended.computeLuminance();
    final l2 = bg.computeLuminance();
    return (math.max(l1, l2) + 0.05) / (math.min(l1, l2) + 0.05);
  }

  testWidgets(
    'outside and milestone labels achieve >= 4.5:1 contrast across themes '
    '(Light Neutral, Dark Neutral, Light M3, Dark M3, High Contrast)',
    (tester) async {
      final modes = <(String, ThemeData, bool)>[
        ('Light Neutral', ThemeData.light(), false),
        ('Dark Neutral', ThemeData.dark(), false),
        ('Light M3', ThemeData.light(useMaterial3: true), false),
        ('Dark M3', ThemeData.dark(useMaterial3: true), false),
        ('Light High Contrast', ThemeData.light(), true),
        ('Dark High Contrast', ThemeData.dark(), true),
      ];

      for (final (name, theme, highContrast) in modes) {
        late MzTimelineThemeData resolved;
        await tester.pumpWidget(
          MediaQuery(
            data: MediaQueryData(highContrast: highContrast),
            child: MaterialApp(
              theme: theme,
              home: Builder(
                builder: (context) {
                  resolved = MzTimelineThemeData.of(context);
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        );

        final ctrl = MzTimelineController(
          start: DateTime(2026),
          end: DateTime(2026, 6),
        );
        final cache = MzTextCache();
        try {
          final p = ctrl.painter
            ..use(resolved, TextScaler.noScaling, TextDirection.ltr, cache);
          final surface = resolved.headerColor!;
          final outsideInk = p.contrastInk(
            surface,
            preferred: resolved.barTextStyle?.color,
          );
          expect(
            contrastRatio(outsideInk, surface),
            greaterThanOrEqualTo(4.5),
            reason: '$name outside/milestone ink contrast < 4.5:1',
          );

          // Even if a theme provides a low-contrast barTextStyle color on dark
          // or light surface, contrastInk upgrades it to >= 4.5:1.
          final forcedLowContrast = resolved.copyWith(
            barTextStyle: (resolved.barTextStyle ?? const TextStyle()).copyWith(
              color: surface,
            ),
          );
          p.use(
            forcedLowContrast,
            TextScaler.noScaling,
            TextDirection.ltr,
            cache,
          );
          final upgraded = p.contrastInk(
            surface,
            preferred: forcedLowContrast.barTextStyle?.color,
          );
          expect(
            contrastRatio(upgraded, surface),
            greaterThanOrEqualTo(4.5),
            reason: '$name low-contrast fallback failed to upgrade to >= 4.5:1',
          );

          // Paint a short bar (outside label) and milestone with no errors.
          final recorder = ui.PictureRecorder();
          final canvas = Canvas(recorder);
          p
            ..paintBar(
              canvas,
              rect,
              rect,
              MzTimelineBar(
                start: DateTime(2026, 1, 5),
                end: DateTime(2026, 1, 5),
                label: 'Outside $name',
              ),
            )
            ..paintBar(
              canvas,
              rect,
              rect,
              MzTimelineBar.milestone(
                DateTime(2026, 1, 12),
                label: 'Milestone $name',
              ),
            );
          recorder.endRecording().dispose();
        } finally {
          cache.dispose();
          ctrl.dispose();
        }
      }
    },
  );
}
