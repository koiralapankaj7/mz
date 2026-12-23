// Material timeline theme tests: WCAG AA contrast compliance, automatic
// bridging of Material ThemeData even without MzTimelineThemeExtension,
// partial extension merging, highContrast adaptation, and widget rendering.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/timeline/mz_timeline_theme.dart'
    show mzTimelineContrastRatio;
import 'package:mz_table/timeline.dart';
import 'package:mz_table/timeline_material.dart';

const _red = Color(0xFFFF0000);

void main() {
  test('the style follows the colour scheme and meets WCAG AA contrast', () {
    final theme = ThemeData(colorSchemeSeed: const Color(0xff336699));
    final scheme = theme.colorScheme;
    final style = MzMaterialTimelineTheme.fromTheme(theme);
    expect(style.isComplete, isTrue);
    expect(style.todayColor, scheme.tertiary);
    expect(
      mzTimelineContrastRatio(style.barColor!, scheme.surface),
      greaterThanOrEqualTo(3),
    );
    expect(
      mzTimelineContrastRatio(
        style.barTextStyle!.color!,
        style.barColor!,
        backdrop: scheme.surface,
      ),
      greaterThanOrEqualTo(4.5),
    );
    expect(
      mzTimelineContrastRatio(
        style.linkColor!,
        scheme.surface,
        backdrop: scheme.surface,
      ),
      greaterThanOrEqualTo(3),
    );
    expect(
      mzTimelineContrastRatio(
        style.baselineColor!,
        scheme.surface,
        backdrop: scheme.surface,
      ),
      greaterThanOrEqualTo(3),
    );
    expect(
      mzTimelineContrastRatio(
        style.progressColor!,
        style.barColor!,
        backdrop: scheme.surface,
      ),
      greaterThanOrEqualTo(3),
    );
    expect(style.headerColor, scheme.surface);
    expect(style.laneColor, scheme.secondaryContainer);
    expect(style.linkConflictColor, scheme.error);
    expect(style.linkCriticalColor, scheme.tertiary);
    expect(style.gridColor, scheme.onSurface.withValues(alpha: 0.08));
    expect(style.majorGridColor, scheme.onSurface.withValues(alpha: 0.16));
    expect(style.barTextStyle?.fontSize, 12);
    expect(style.barTextStyle?.fontWeight, FontWeight.w500);
    expect(
      style.barTextStyle?.fontFamily,
      theme.textTheme.bodySmall?.fontFamily,
    );
    expect(style.headerMinorTextStyle?.fontSize, 11);

    // A dark theme gives a dark style that also passes WCAG AA contrast.
    final darkTheme = ThemeData(brightness: Brightness.dark);
    final dark = MzMaterialTimelineTheme.fromTheme(darkTheme);
    expect(dark.headerColor, isNot(style.headerColor));
    expect(
      mzTimelineContrastRatio(dark.barColor!, darkTheme.colorScheme.surface),
      greaterThanOrEqualTo(3),
    );
    expect(
      mzTimelineContrastRatio(
        dark.barTextStyle!.color!,
        dark.barColor!,
        backdrop: darkTheme.colorScheme.surface,
      ),
      greaterThanOrEqualTo(4.5),
    );
  });

  test('highContrast strengthens bar, grid, link, and baseline contrast', () {
    final theme = ThemeData(colorSchemeSeed: const Color(0xff336699));
    final normal = MzMaterialTimelineTheme.fromTheme(theme);
    final high = MzMaterialTimelineTheme.fromTheme(theme, highContrast: true);
    expect(
      mzTimelineContrastRatio(high.barColor!, theme.colorScheme.surface),
      greaterThanOrEqualTo(4.5),
    );
    expect(
      mzTimelineContrastRatio(
        high.linkColor!,
        theme.colorScheme.surface,
        backdrop: theme.colorScheme.surface,
      ),
      greaterThanOrEqualTo(4.5),
    );
    expect(high.linkWidth, greaterThan(normal.linkWidth!));
    expect(high.gridColor!.a, greaterThan(normal.gridColor!.a));
  });

  test('built-in ColorScheme.highContrastLight and highContrastDark meet WCAG '
      '1.4.11 non-text contrast for today, critical, and conflict colours', () {
    for (final scheme in const [
      ColorScheme.highContrastLight(),
      ColorScheme.highContrastDark(),
    ]) {
      final theme = ThemeData.from(colorScheme: scheme);
      for (final hc in [false, true]) {
        final style = MzMaterialTimelineTheme.fromTheme(
          theme,
          highContrast: hc,
        );
        final minRatio = hc ? 4.5 : 3.0;
        expect(
          mzTimelineContrastRatio(style.todayColor!, scheme.surface),
          greaterThanOrEqualTo(minRatio),
          reason: '${scheme.brightness} hc=$hc todayColor',
        );
        expect(
          mzTimelineContrastRatio(style.linkCriticalColor!, scheme.surface),
          greaterThanOrEqualTo(minRatio),
          reason: '${scheme.brightness} hc=$hc linkCriticalColor',
        );
        expect(
          mzTimelineContrastRatio(style.linkConflictColor!, scheme.surface),
          greaterThanOrEqualTo(minRatio),
          reason: '${scheme.brightness} hc=$hc linkConflictColor',
        );
      }
    }
  });

  test('the extension copies, lerps and compares by its style', () {
    final light = MzMaterialTimelineTheme.fromTheme(ThemeData());
    final dark = MzMaterialTimelineTheme.fromTheme(
      ThemeData(brightness: Brightness.dark),
    );
    final a = MzTimelineThemeExtension(light);
    final b = MzTimelineThemeExtension(dark);
    expect(a, MzTimelineThemeExtension(light));
    expect(a.hashCode, MzTimelineThemeExtension(light).hashCode);
    expect(a, isNot(b));
    expect(a.copyWith(), a);
    expect(a.copyWith(data: dark), b);
    expect(a.lerp(null, 0.5), same(a));
    expect(a.lerp(b, 0.5).data, light.lerp(dark, 0.5));
    // ThemeData carries it.
    final theme = ThemeData(extensions: [a]);
    expect(theme.extension<MzTimelineThemeExtension>(), a);
  });

  test('the Material style is complete', () {
    expect(
      MzMaterialTimelineTheme.fromTheme(ThemeData.dark()).isComplete,
      isTrue,
    );
  });

  testWidgets(
    'bridges Material ThemeData even without manual MzTimelineThemeExtension',
    (tester) async {
      final theme = ThemeData(
        colorSchemeSeed: const Color(0xff006a6a),
        brightness: Brightness.dark,
      );
      late MzTimelineThemeData resolved;
      late MzTimelineThemeData expected;
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          builder: MzMaterialTimelineTheme.builder,
          home: Builder(
            builder: (context) {
              resolved = MzTimelineThemeData.of(context);
              expected = MzMaterialTimelineTheme.fromTheme(Theme.of(context));
              return const SizedBox();
            },
          ),
        ),
      );
      expect(resolved, expected);
    },
  );

  testWidgets('a partial extension merges over the Material dark theme', (
    tester,
  ) async {
    final darkTheme = ThemeData.dark();
    late MzTimelineThemeData resolved;
    late MzTimelineThemeData again;
    late MzTimelineThemeData expected;
    await tester.pumpWidget(
      MaterialApp(
        theme: darkTheme.copyWith(
          extensions: const [
            MzTimelineThemeExtension(MzTimelineThemeData(barHeight: 16)),
          ],
        ),
        builder: MzMaterialTimelineTheme.builder,
        home: Builder(
          builder: (context) {
            resolved = MzTimelineThemeData.of(context);
            again = MzTimelineThemeData.of(context);
            expected = MzMaterialTimelineTheme.fromTheme(Theme.of(context));
            return const SizedBox();
          },
        ),
      ),
    );
    expect(resolved.barHeight, 16);
    expect(resolved.headerColor, expected.headerColor);
    expect(resolved.barTextStyle, expected.barTextStyle);
    expect(resolved.isComplete, isTrue);
    expect(again, resolved);
  });

  testWidgets('responds to MediaQuery highContrast', (tester) async {
    final theme = ThemeData(colorSchemeSeed: const Color(0xff336699));
    late MzTimelineThemeData resolved;
    late MzTimelineThemeData expected;
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: MediaQuery(
          data: const MediaQueryData(highContrast: true),
          child: MzMaterialTimelineTheme(
            child: Builder(
              builder: (context) {
                resolved = MzTimelineThemeData.of(context);
                expected = MzMaterialTimelineTheme.fromTheme(
                  Theme.of(context),
                  highContrast: true,
                );
                return const SizedBox();
              },
            ),
          ),
        ),
      ),
    );
    expect(resolved, expected);
  });

  testWidgets('painted rows take the theme extension through the header', (
    tester,
  ) async {
    final timeline = MzTimelineController(
      start: DateTime(2026, 3),
      end: DateTime(2026, 4),
      today: DateTime(2026, 3, 15),
    );
    addTearDown(timeline.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          extensions: const [
            MzTimelineThemeExtension(MzTimelineThemeData(barColor: _red)),
          ],
        ),
        builder: MzMaterialTimelineTheme.builder,
        home: Material(
          child: MzTable.builder(
            controller: timeline,
            rowCount: 1,
            rowKey: (i) => i,
            columns: [
              MzTimeline.column(
                controller: timeline,
                barOf: (i) => MzTimelineBar(
                  start: DateTime(2026, 3, 2),
                  end: DateTime(2026, 3, 6),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(MzTable), paints..rrect(color: _red));
  });
}
