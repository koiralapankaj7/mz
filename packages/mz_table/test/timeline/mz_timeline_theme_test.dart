// The timeline's style values, in the new tree (lib/src/timeline/).
//
// Ports: the value cases of test/legacy/timeline/mz_timeline_theme_test.dart
// (factories, merge, lerp), its table cases (the rows take the style in
// scope and the column's; its Material extension cases are in
// timeline/material/mz_material_timeline_theme_test.dart; the pinch outside the
// timeline is in mz_timeline_wheel_zoom_test.dart) and of
// test/legacy/timeline/mz_timeline_theme_values_test.dart (its light and
// dark styles from MzTimelineThemeData.fromTokens; the Material factory,
// MzMaterialTimelineTheme, is in
// timeline/material/mz_material_timeline_theme_test.dart).

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/timeline/mz_timeline_theme.dart'
    show mzTimelineContrastInk, mzTimelineContrastRatio, mzTimelineIsDarkColor;
import 'package:mz_table/timeline.dart';

import '../support/value_semantics.dart';

const _red = Color(0xFFFF0000);

void main() {
  group('MzTimelineThemeData', () {
    final light = MzTimelineThemeData.fromTokens(MzTableTokens.fallback);
    final dark = MzTimelineThemeData.fromTokens(MzTableTokens.fallbackDark);

    test('factories are complete; the constructor sets nothing', () {
      expect(const MzTimelineThemeData().isComplete, isFalse);
      expect(
        MzTimelineThemeData.fromTokens(MzTableTokens.fallback).isComplete,
        true,
      );
      expect(
        MzTimelineThemeData.fromTokens(MzTableTokens.fallbackDark).isComplete,
        isTrue,
      );
    });

    test('merge keeps the fields the other style leaves null', () {
      final dark = MzTimelineThemeData.fromTokens(MzTableTokens.fallbackDark);
      final merged = dark.merge(
        const MzTimelineThemeData(
          barHeight: 16,
          barTextStyle: TextStyle(fontSize: 20),
        ),
      );
      expect(merged.barHeight, 16);
      expect(merged.headerColor, dark.headerColor);
      expect(merged.gridColor, dark.gridColor);
      expect(merged.barTextStyle!.fontSize, 20);
      expect(merged.barTextStyle!.color, dark.barTextStyle!.color);
      expect(merged.isComplete, isTrue);
      expect(dark.merge(null), same(dark));
    });

    test('lerp handles null fields', () {
      const a = MzTimelineThemeData(barHeight: 10);
      const b = MzTimelineThemeData(barHeight: 20, barColor: _red);
      final mid = a.lerp(b, 0.5);
      expect(mid.barHeight, 15);
      expect(mid.barColor, isNotNull);
      expect(mid.gridColor, isNull);
    });

    test('a lerp starts at its origin and ends at its target', () {
      // AnimatedTheme ends on lerp(a, b, 1); it must equal b, or every
      // timeline row repaints once more after a theme switch.
      expect(light.lerp(dark, 0), light);
      expect(light.lerp(dark, 1), dark);
      expect(light.lerp(dark, 1).hashCode, dark.hashCode);
      expect(light.lerp(null, 0.5), same(light));
      expect(light.lerp(light, 0.5), same(light));
      final mid = light.lerp(dark, 0.5);
      expect(mid.gridColor, Color.lerp(light.gridColor, dark.gridColor, 0.5));
      expect(mid.isComplete, isTrue);
    });

    test('a lerp to a partial style ends on it, not on faded colours', () {
      // Colours the target leaves to the defaults must not end transparent.
      const partial = MzTimelineThemeData(barHeight: 12);
      expect(light.lerp(partial, 1), partial);
      expect(partial.lerp(light, 0), partial);
      expect(light.lerp(partial, 1).gridColor, isNull);
      expect(light.lerp(partial, 0.5).gridColor, isNotNull);
    });

    test('lerp clamps overshoot curves (t < 0) to valid bounds', () {
      const a = MzTimelineThemeData(barHeight: 4, barRadius: 1, linkWidth: 1);
      const b = MzTimelineThemeData(barHeight: 24, barRadius: 8, linkWidth: 6);
      final under = a.lerp(b, -0.5);
      expect(under.barHeight, greaterThan(0));
      expect(under.barRadius, greaterThanOrEqualTo(0));
      expect(under.linkWidth, greaterThan(0));
    });

    test('copyWith replaces one field and compares by value', () {
      const t = TextStyle(fontSize: 31);
      expectValueSemantics(
        light,
        light.copyWith(),
        changed: {
          'gridColor': light.copyWith(gridColor: _red),
          'majorGridColor': light.copyWith(majorGridColor: _red),
          'weekendColor': light.copyWith(weekendColor: _red),
          'todayColor': light.copyWith(todayColor: _red),
          'barColor': light.copyWith(barColor: _red),
          'barHeight': light.copyWith(barHeight: 31),
          'barRadius': light.copyWith(barRadius: 31),
          'barTextStyle': light.copyWith(barTextStyle: t),
          'progressColor': light.copyWith(progressColor: _red),
          'progressTrackColor': light.copyWith(progressTrackColor: _red),
          'baselineColor': light.copyWith(baselineColor: _red),
          'headerColor': light.copyWith(headerColor: _red),
          'headerTextStyle': light.copyWith(headerTextStyle: t),
          'headerMinorTextStyle': light.copyWith(headerMinorTextStyle: t),
          'laneColor': light.copyWith(laneColor: _red),
          'laneTextStyle': light.copyWith(laneTextStyle: t),
          'linkColor': light.copyWith(linkColor: _red),
          'linkConflictColor': light.copyWith(linkConflictColor: _red),
          'linkCriticalColor': light.copyWith(linkCriticalColor: _red),
          'linkWidth': light.copyWith(linkWidth: 31),
        },
      );
      expect(light.copyWith(linkWidth: 3).linkWidth, 3);
      expect(light.copyWith(linkWidth: 3).gridColor, light.gridColor);
    });

    test('merge lays every set field of the other style over this one', () {
      expect(light.merge(dark), dark);
      expect(dark.merge(light), light);
      expect(light.merge(light), same(light));
      expect(const MzTimelineThemeData().merge(dark), dark);
    });

    test('describes its values', () {
      final text = light.toDiagnosticsNode().toStringDeep();
      expect(text, contains('gridColor'));
      expect(text, contains('barHeight'));
      expect(text, contains('linkWidth'));
      expect(
        const MzTimelineThemeData().toDiagnosticsNode().toStringDeep(),
        isNot(contains('gridColor')),
      );
    });

    test('copyWith clears nullable overrides with explicit null', () {
      final cleared = light.copyWith(
        gridColor: null,
        barColor: null,
        barHeight: null,
        barRadius: null,
        barTextStyle: null,
        linkWidth: null,
      );
      expect(cleared.gridColor, isNull);
      expect(cleared.barColor, isNull);
      expect(cleared.barHeight, isNull);
      expect(cleared.barRadius, isNull);
      expect(cleared.barTextStyle, isNull);
      expect(cleared.linkWidth, isNull);
      expect(cleared.headerColor, light.headerColor);
    });

    test('lerp guards non-finite t safely', () {
      expect(light.lerp(dark, double.nan), same(light));
      expect(light.lerp(dark, double.infinity), same(light));
      expect(light.lerp(dark, double.negativeInfinity), same(light));
    });

    test('WCAG AA text (>=4.5:1) and non-text (>=3:1) contrast guarantees', () {
      for (final tokens in [
        MzTableTokens.fallback,
        MzTableTokens.fallbackDark,
      ]) {
        final s = MzTimelineThemeData.fromTokens(tokens);
        final surface = tokens.colors.surface;
        expect(
          mzTimelineContrastRatio(s.barColor!, surface),
          greaterThanOrEqualTo(3),
        );
        expect(
          mzTimelineContrastRatio(s.linkColor!, surface, backdrop: surface),
          greaterThanOrEqualTo(3),
        );
        expect(
          mzTimelineContrastRatio(s.baselineColor!, surface, backdrop: surface),
          greaterThanOrEqualTo(3),
        );
        expect(
          mzTimelineContrastRatio(
            s.barTextStyle!.color!,
            s.barColor!,
            backdrop: surface,
          ),
          greaterThanOrEqualTo(4.5),
        );
        final todayInk = mzTimelineContrastInk(
          s.todayColor!,
          backdrop: surface,
        );
        expect(
          mzTimelineContrastRatio(todayInk, s.todayColor!, backdrop: surface),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          mzTimelineContrastRatio(
            s.progressColor!,
            s.barColor!,
            backdrop: surface,
          ),
          greaterThanOrEqualTo(3),
        );
        expect(
          mzTimelineContrastRatio(
            s.laneTextStyle!.color!,
            surface,
            backdrop: surface,
          ),
          greaterThanOrEqualTo(4.5),
        );
        final hc = MzTimelineThemeData.fromTokens(tokens, highContrast: true);
        expect(
          mzTimelineContrastRatio(
            hc.progressColor!,
            hc.barColor!,
            backdrop: surface,
          ),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          mzTimelineContrastRatio(
            hc.laneTextStyle!.color!,
            hc.laneColor!,
            backdrop: surface,
          ),
          greaterThanOrEqualTo(4.5),
        );
      }

      // Light custom yellow in dark mode and dark navy in light mode both pass.
      const pastelYellow = Color(0xFFFFEB3B);
      const darkNavy = Color(0xFF1A237E);
      final inkOnYellow = mzTimelineContrastInk(
        pastelYellow,
        preferred: const Color(0xFFEADDFF),
      );
      expect(
        mzTimelineContrastRatio(inkOnYellow, pastelYellow),
        greaterThanOrEqualTo(4.5),
      );
      final inkOnNavy = mzTimelineContrastInk(
        darkNavy,
        preferred: const Color(0xFF1D1F22),
      );
      expect(
        mzTimelineContrastRatio(inkOnNavy, darkNavy),
        greaterThanOrEqualTo(4.5),
      );
      // Translucent black over white is light, not dark.
      expect(
        mzTimelineIsDarkColor(
          const Color(0x20000000),
          backdrop: const Color(0xFFFFFFFF),
        ),
        isFalse,
      );
    });

    testWidgets('highContrast MediaQuery strengthens defaults', (tester) async {
      late MzTimelineThemeData normal;
      late MzTimelineThemeData high;
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(),
          child: Builder(
            builder: (context) {
              normal = MzTimelineThemeData.of(context);
              return MediaQuery(
                data: const MediaQueryData(highContrast: true),
                child: Builder(
                  builder: (context) {
                    high = MzTimelineThemeData.of(context);
                    return const SizedBox();
                  },
                ),
              );
            },
          ),
        ),
      );
      expect(high.linkWidth, greaterThan(normal.linkWidth!));
      expect(high.gridColor!.a, greaterThan(normal.gridColor!.a));
      expect(
        mzTimelineContrastRatio(
          high.barColor!,
          MzTableTokens.fallback.colors.surface,
        ),
        greaterThanOrEqualTo(4.5),
      );
    });
  });

  group('painted rows', () {
    MzTimelineController timeline() {
      final timeline = MzTimelineController(
        start: DateTime(2026, 3),
        end: DateTime(2026, 4),
        today: DateTime(2026, 3, 15),
      );
      addTearDown(timeline.dispose);
      return timeline;
    }

    Widget table(
      MzTimelineController timeline, {
      MzTimelineThemeData? style,
      bool header = true,
    }) => MzTable.builder(
      controller: timeline,
      rowCount: 1,
      rowKey: (i) => i,
      header: header ? const MzTableHeader() : null,
      columns: [
        MzTimeline.column(
          controller: timeline,
          style: style,
          barOf: (i) => MzTimelineBar(
            start: DateTime(2026, 3, 2),
            end: DateTime(2026, 3, 6),
          ),
        ),
      ],
    );

    testWidgets('take the timeline theme in scope', (tester) async {
      final t = timeline();
      await tester.pumpWidget(
        MaterialApp(
          home: MzTimelineTheme(
            data: const MzTimelineThemeData(barColor: _red),
            child: table(t),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(MzTable), paints..rrect(color: _red));
    });

    testWidgets('without a header take the style given to the column', (
      tester,
    ) async {
      // Rewritten: each row cell resolves the theme in its own context, so
      // a partial style (or none) without a header follows the theme
      // (legacy asserted, its rows took the style through the header).
      final t = timeline();
      await tester.pumpWidget(
        MaterialApp(
          home: table(
            t,
            header: false,
            style: const MzTimelineThemeData(barColor: _red),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      // The style the rows painted with (no header: nothing is attached,
      // and the recording canvas cannot give the rows their clip).
      expect(t.painter.style.barColor, _red);
      expect(t.painter.style.isComplete, isTrue);
    });
  });

  group('controller', () {
    test('gridUnit is what the rows draw', () {
      final weeks = MzTimeScale.forZoom(MzTimeZoom.weeks);
      expect(weeks.gridUnit, MzTimeUnit.day);
      final years = MzTimeScale.forZoom(MzTimeZoom.years);
      expect(
        years.gridUnit!.typicalDays * years.dayExtent,
        greaterThanOrEqualTo(6),
      );
    });

    testWidgets('a pinned column resized moves the visible part and tells '
        'no listener', (tester) async {
      final timeline = MzTimelineController(
        start: DateTime(2026, 3),
        end: DateTime(2026, 4),
      );
      addTearDown(timeline.dispose);
      var width = 200.0;
      late StateSetter rebuild;
      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox(
            width: 800,
            // The app rebuilds the table with the width it keeps.
            child: StatefulBuilder(
              builder: (context, setState) {
                rebuild = setState;
                return MzTable.builder(
                  controller: timeline,
                  rowCount: 1,
                  rowKey: (i) => i,
                  columns: [
                    MzColumn(
                      id: 'name',
                      width: MzColumnWidth.fixed(width),
                      pin: MzColumnPin.leading,
                      text: (i) => '$i',
                    ),
                    MzTimeline.column(controller: timeline, barOf: (_) => null),
                  ],
                );
              },
            ),
          ),
        ),
      );
      expect(timeline.visibleExtent!.end - timeline.visibleExtent!.start, 600);
      var notified = 0;
      timeline.addListener(() => notified++);
      rebuild(() => width = 300);
      await tester.pump();
      expect(timeline.visibleExtent!.end - timeline.visibleExtent!.start, 500);
      expect(notified, 0);
    });
  });
}
