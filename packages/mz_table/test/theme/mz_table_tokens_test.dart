import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';

const _red = Color(0xffff0000);
const _blue = Color(0xff0000ff);

final _custom = MzTableTokens(
  colors: MzTableColors.neutral.copyWith(primary: _red),
  spacing: 8,
);

/// Pumps a probe and returns the tokens [MzTableTokens.of] resolves under it.
Future<MzTableTokens> _resolve(
  WidgetTester tester,
  Widget Function(Widget) wrap,
) async {
  late MzTableTokens data;
  await tester.pumpWidget(
    wrap(
      Builder(
        builder: (context) {
          data = MzTableTokens.of(context);
          return const SizedBox();
        },
      ),
    ),
  );
  return data;
}

void main() {
  group('MzTableColors', () {
    test('selection, hover and focus derive from primary unless set', () {
      const tokens = MzTableColors.neutral;
      expect(tokens.selection, tokens.primary.withValues(alpha: 0.2));
      expect(tokens.hover, tokens.primary.withValues(alpha: 0.08));
      expect(tokens.focus, tokens.primary.withValues(alpha: 0.12));
      final set = tokens.copyWith(selection: _blue);
      expect(set.selection, _blue);
      expect(set == tokens, isFalse);
      expect(tokens.copyWith(), tokens);
    });

    test('fromColorScheme maps the scheme', () {
      final scheme = ColorScheme.fromSeed(seedColor: _blue);
      final tokens = MzTableColors.fromColorScheme(scheme, success: _red);
      expect(tokens.primary, scheme.primary);
      expect(tokens.surface, scheme.surface);
      expect(tokens.outline, scheme.outlineVariant);
      expect(tokens.error, scheme.error);
      expect(tokens.success, _red);
      expect(tokens.warning, MzTableColors.neutral.warning);
    });
  });

  group('MzTableTokens', () {
    test('copyWith and equality', () {
      expect(MzTableTokens.fallback.copyWith(), MzTableTokens.fallback);
      expect(_custom.copyWith(spacing: 4) == _custom, isFalse);
      expect(_custom.copyWith(spacing: 8), _custom);
      expect(_custom.hashCode, _custom.copyWith().hashCode);
    });

    test('lerp interpolates colours, spacing, radii and motion', () {
      const a = MzTableTokens(
        radii: MzTableRadii(small: 0, medium: 0, large: 0),
        motion: MzTableMotion(
          short: Duration.zero,
          medium: Duration.zero,
          long: Duration.zero,
        ),
      );
      final b = MzTableTokens(
        colors: MzTableColors.neutral.copyWith(primary: _blue),
        spacing: 8,
        density: MzTableDensity.compact,
        radii: const MzTableRadii(small: 4, medium: 8, large: 16),
        motion: const MzTableMotion(
          short: Duration(milliseconds: 100),
          long: Duration(milliseconds: 400),
        ),
      );
      final mid = a.lerp(b, 0.5);
      expect(
        mid.colors.primary,
        Color.lerp(MzTableColors.neutral.primary, _blue, 0.5),
      );
      expect(mid.spacing, 6);
      expect(mid.radii, const MzTableRadii());
      expect(mid.motion.long, const Duration(milliseconds: 200));
      expect(a.lerp(b, 0.4).density, MzTableDensity.standard);
      expect(a.lerp(b, 0.6).density, MzTableDensity.compact);
      expect(a.lerp(null, 0.5), same(a));
      expect(a.lerp(b, 1).colors.primary, _blue);
    });

    test('a lerp ends at its target and starts at its origin', () {
      // A theme animation (AnimatedTheme) ends on lerp(a, b, 1), not on b.
      final dark = MzTableTokens.fromMaterial(ThemeData.dark());
      final light = MzTableTokens.fromMaterial(ThemeData.light());
      expect(light.lerp(dark, 1), dark);
      expect(light.lerp(dark, 0), light);
      expect(light.lerp(dark, 1).hashCode, dark.hashCode);
      // Derived fills keep following the primary colour afterwards.
      final recoloured = light.lerp(dark, 1).colors.copyWith(primary: _red);
      expect(recoloured.selection, _red.withValues(alpha: 0.2));
      expect(recoloured.hover, _red.withValues(alpha: 0.08));
      expect(recoloured.focus, _red.withValues(alpha: 0.12));
    });

    test('a lerp keeps explicit fills and blends them', () {
      final a = MzTableColors.neutral.copyWith(selection: _red);
      const b = MzTableColors.neutral;
      final mid = MzTableColors.lerp(a, b, 0.5);
      expect(mid.selection, Color.lerp(_red, b.selection, 0.5));
      expect(MzTableColors.lerp(a, b, 0).selection, _red);
      // Only the explicit fill is pinned; hover and focus stay derived.
      expect(
        MzTableColors.lerp(a, b, 0.5).copyWith(primary: _blue).hover,
        _blue.withValues(alpha: 0.08),
      );
    });

    test('typography interpolates its styles', () {
      const a = MzTableTypography(
        body: TextStyle(fontSize: 10),
        label: TextStyle(fontSize: 20),
      );
      const b = MzTableTypography(
        body: TextStyle(fontSize: 20),
        label: TextStyle(fontSize: 40),
        caption: TextStyle(fontSize: 8),
      );
      final mid = MzTableTypography.lerp(a, b, 0.5);
      expect(mid.body!.fontSize, 15);
      expect(mid.label!.fontSize, 30);
      expect(mid.caption, TextStyle.lerp(null, b.caption, 0.5));
      expect(MzTableTypography.lerp(a, a, 0.5), same(a));
      expect(MzTableTypography.lerp(a, b, 1), b);
    });

    test('each token group copies and compares by value', () {
      const typography = MzTableTypography(body: TextStyle(fontSize: 10));
      expect(typography.copyWith(), typography);
      expect(typography.copyWith().hashCode, typography.hashCode);
      expect(
        typography.copyWith(caption: const TextStyle(fontSize: 9)),
        const MzTableTypography(
          body: TextStyle(fontSize: 10),
          caption: TextStyle(fontSize: 9),
        ),
      );
      expect(
        typography.copyWith(label: const TextStyle()) == typography,
        false,
      );

      const radii = MzTableRadii();
      expect(radii.copyWith(large: 12), const MzTableRadii(large: 12));
      expect(
        radii.copyWith(large: 12).hashCode,
        const MzTableRadii(large: 12).hashCode,
      );
      expect(radii.copyWith(small: 0) == radii, false);

      const motion = MzTableMotion();
      final slower = motion.copyWith(long: const Duration(seconds: 1));
      expect(slower, const MzTableMotion(long: Duration(seconds: 1)));
      expect(
        slower.hashCode,
        const MzTableMotion(long: Duration(seconds: 1)).hashCode,
      );
      expect(slower == motion, false);
      expect(motion.copyWith(curve: Curves.linear) == motion, false);
      expect(MzTableMotion.lerp(motion, slower, 0.4).curve, motion.curve);

      const icons = MzTableIcons();
      expect(icons.copyWith(), icons);
      expect(icons.copyWith().hashCode, icons.hashCode);
      for (final role in MzTableIconRole.values) {
        final changed = _withIcon(icons, role, Icons.star);
        expect(changed == icons, false, reason: role.name);
        expect(changed[role], Icons.star, reason: role.name);
        expect(changed, _withIcon(icons, role, Icons.star), reason: role.name);
      }
    });

    test('fromMaterial maps the theme and is cached per instance', () {
      final theme = ThemeData(
        colorSchemeSeed: _red,
        visualDensity: VisualDensity.compact,
      );
      final tokens = MzTableTokens.fromMaterial(theme);
      expect(tokens.colors.primary, theme.colorScheme.primary);
      expect(tokens.typography.body, theme.textTheme.bodyMedium);
      expect(tokens.density, MzTableDensity.compact);
      expect(MzTableTokens.fromMaterial(theme), same(tokens));
    });

    test('fromCupertino maps a resolved theme', () {
      const theme = CupertinoThemeData(
        brightness: Brightness.dark,
        primaryColor: _blue,
      );
      final tokens = MzTableTokens.fromCupertino(theme);
      expect(tokens.colors.primary, _blue);
      expect(
        tokens.colors.error,
        CupertinoColors.systemRed.darkHighContrastColor,
      );
      expect(
        tokens.colors.success,
        CupertinoColors.systemGreen.darkHighContrastColor,
      );
      expect(
        tokens.colors.warning,
        CupertinoColors.systemOrange.darkHighContrastColor,
      );
    });

    testWidgets(
      'fromCupertino meets WCAG AA contrast for error, success, and warning '
      'in Light and Dark',
      (tester) async {
        double contrast(Color a, Color b) {
          final la = a.computeLuminance();
          final lb = b.computeLuminance();
          return la > lb
              ? (la + 0.05) / (lb + 0.05)
              : (lb + 0.05) / (la + 0.05);
        }

        for (final brightness in Brightness.values) {
          final tokens = await _resolve(
            tester,
            (child) => CupertinoApp(
              theme: CupertinoThemeData(brightness: brightness),
              home: child,
            ),
          );
          final theme = MzTableThemeData.fromTokens(tokens);
          final surface = tokens.colors.surface;
          final selectedRow = Color.alphaBlend(
            theme.rowDecorationFor(WidgetState.selected)!.color!,
            surface,
          );
          final errorTextColor = theme.cellTheme.errorTextStyle!.color!;
          final errorColor = theme.cellTheme.errorColor!;
          final successColor = tokens.colors.success;
          final warningColor = theme.cellTheme.warningColor!;

          expect(
            contrast(errorTextColor, surface),
            greaterThanOrEqualTo(4.5),
            reason: '$brightness errorTextStyle on surface >= 4.5:1',
          );
          expect(
            contrast(errorColor, selectedRow),
            greaterThanOrEqualTo(3.0),
            reason: '$brightness errorColor on selectedRow >= 3.0:1',
          );
          expect(
            contrast(successColor, surface),
            greaterThanOrEqualTo(3.0),
            reason: '$brightness success on surface >= 3.0:1',
          );
          expect(
            contrast(warningColor, surface),
            greaterThanOrEqualTo(3.0),
            reason: '$brightness warningColor on surface >= 3.0:1',
          );
        }
      },
    );
  });

  group('MzTableTokens resolution', () {
    testWidgets('MzTableTheme(fromTokens) wins over the Material theme', (
      tester,
    ) async {
      final data = await _resolve(
        tester,
        (child) => MaterialApp(
          theme: ThemeData(extensions: const [MzTableTokens.fallbackDark]),
          home: MzTableTheme(
            data: MzTableThemeData.fromTokens(_custom),
            child: child,
          ),
        ),
      );
      expect(data, _custom);
    });

    testWidgets('MzTableTheme.merge carries tokens with overrides', (
      tester,
    ) async {
      late MzTableThemeData theme;
      late MzTableTokens tokens;
      await tester.pumpWidget(
        MaterialApp(
          home: MzTableTheme(
            data: MzTableThemeData(tokens: _custom),
            child: MzTableTheme.merge(
              data: const MzTableThemeData(dataRowHeight: 36),
              child: Builder(
                builder: (context) {
                  theme = MzTableTheme.of(context);
                  tokens = MzTableTokens.of(context);
                  return const SizedBox();
                },
              ),
            ),
          ),
        ),
      );
      expect(tokens, _custom);
      expect(theme.tokens, _custom);
      expect(theme.rowHeight, 36);
    });

    testWidgets('a Material theme extension comes next', (tester) async {
      final data = await _resolve(
        tester,
        (child) => MaterialApp(
          theme: ThemeData(extensions: [_custom]),
          home: child,
        ),
      );
      expect(data, _custom);
    });

    testWidgets('then tokens derived from the Material theme', (tester) async {
      final theme = ThemeData(colorSchemeSeed: _blue);
      final data = await _resolve(
        tester,
        (child) => MaterialApp(theme: theme, home: child),
      );
      expect(data.colors.primary, theme.colorScheme.primary);
    });

    testWidgets('then tokens derived from a Cupertino theme', (tester) async {
      final data = await _resolve(
        tester,
        (child) => CupertinoApp(
          theme: const CupertinoThemeData(primaryColor: _red),
          home: child,
        ),
      );
      expect(data.colors.primary, _red);
    });

    testWidgets('then the neutral fallback, dark under dark brightness', (
      tester,
    ) async {
      expect(
        await _resolve(
          tester,
          (child) =>
              Directionality(textDirection: TextDirection.ltr, child: child),
        ),
        MzTableTokens.fallback,
      );
      expect(
        await _resolve(
          tester,
          (child) => MediaQuery(
            data: const MediaQueryData(platformBrightness: Brightness.dark),
            child: child,
          ),
        ),
        MzTableTokens.fallbackDark,
      );
      expect(
        await _resolve(
          tester,
          (child) => Builder(
            builder: (context) {
              expect(MzTableTokens.maybeOf(context), isNull);
              return child;
            },
          ),
        ),
        MzTableTokens.fallback,
      );
    });

    testWidgets('wrap carries the tokens into captured themes', (tester) async {
      late Widget captured;
      await tester.pumpWidget(
        MzTableTheme(
          data: MzTableThemeData(tokens: _custom),
          child: Builder(
            builder: (context) {
              captured = InheritedTheme.captureAll(
                context,
                Builder(
                  builder: (context) => Text(
                    '${MzTableTokens.of(context).spacing}',
                    textDirection: TextDirection.ltr,
                  ),
                ),
              );
              return const SizedBox();
            },
          ),
        ),
      );
      await tester.pumpWidget(captured);
      expect(find.text('8.0'), findsOneWidget);
    });

    testWidgets('equal tokens do not rebuild dependents', (tester) async {
      var builds = 0;
      // One probe instance: only the theme can rebuild it.
      final probe = _CountingProbe(onBuild: () => builds++);
      Widget host(MzTableTokens data) => MzTableTheme(
        data: MzTableThemeData(tokens: data),
        child: probe,
      );
      await tester.pumpWidget(host(_custom));
      // An equal copy (as a parent rebuild makes) notifies no one.
      await tester.pumpWidget(host(_custom.copyWith()));
      await tester.pumpWidget(
        host(
          MzTableTokens(
            colors: MzTableColors.neutral.copyWith(primary: _red),
            spacing: 8,
          ),
        ),
      );
      expect(builds, 1);
      await tester.pumpWidget(host(_custom.copyWith(spacing: 6)));
      expect(builds, 2);
    });

    testWidgets('dependents rebuild when the tokens change', (tester) async {
      Widget host(MzTableTokens data) => MzTableTheme(
        data: MzTableThemeData(tokens: data),
        child: Builder(
          builder: (context) => Text(
            '${MzTableTokens.of(context).spacing}',
            textDirection: TextDirection.ltr,
          ),
        ),
      );
      await tester.pumpWidget(host(MzTableTokens.fallback));
      expect(find.text('4.0'), findsOneWidget);
      await tester.pumpWidget(host(_custom));
      expect(find.text('8.0'), findsOneWidget);
    });
  });

  group('MzTableIcons', () {
    test('looks up glyphs by role', () {
      const icons = MzTableIcons();
      for (final role in MzTableIconRole.values) {
        expect(icons[role], isA<IconData>());
      }
      expect(icons[MzTableIconRole.filter], Icons.filter_alt);
      expect(
        icons.copyWith(filter: Icons.search)[MzTableIconRole.filter],
        Icons.search,
      );
    });

    testWidgets("builds an Icon, or the builder's widget", (tester) async {
      Widget icon(MzTableIcons icons) => Directionality(
        textDirection: TextDirection.ltr,
        child: Builder(
          builder: (context) => icons.widget(
            context,
            MzTableIconRole.menu,
            size: 12,
            color: _red,
          ),
        ),
      );
      await tester.pumpWidget(icon(const MzTableIcons()));
      final widget = tester.widget<Icon>(find.byType(Icon));
      expect(widget.icon, Icons.more_vert);
      expect(widget.size, 12);
      expect(widget.color, _red);

      await tester.pumpWidget(
        icon(
          MzTableIcons(
            builder: (context, role, data, {size, color}) =>
                Text(role.name, textDirection: TextDirection.ltr),
          ),
        ),
      );
      expect(find.text('menu'), findsOneWidget);
    });
  });
}

/// [icons] with [role]'s glyph set to [data], through [MzTableIcons.copyWith].
MzTableIcons _withIcon(
  MzTableIcons icons,
  MzTableIconRole role,
  IconData data,
) => switch (role) {
  MzTableIconRole.expand => icons.copyWith(expand: data),
  MzTableIconRole.collapse => icons.copyWith(collapse: data),
  MzTableIconRole.sortAscending => icons.copyWith(sortAscending: data),
  MzTableIconRole.sortDescending => icons.copyWith(sortDescending: data),
  MzTableIconRole.filter => icons.copyWith(filter: data),
  MzTableIconRole.menu => icons.copyWith(menu: data),
  MzTableIconRole.dragHandle => icons.copyWith(dragHandle: data),
  MzTableIconRole.firstPage => icons.copyWith(firstPage: data),
  MzTableIconRole.previousPage => icons.copyWith(previousPage: data),
  MzTableIconRole.nextPage => icons.copyWith(nextPage: data),
  MzTableIconRole.lastPage => icons.copyWith(lastPage: data),
  MzTableIconRole.search => icons.copyWith(search: data),
  MzTableIconRole.clear => icons.copyWith(clear: data),
};

/// Depends on [MzTableTokens] and counts its builds.
class _CountingProbe extends StatelessWidget {
  const _CountingProbe({required this.onBuild});

  final VoidCallback onBuild;

  @override
  Widget build(BuildContext context) {
    MzTableTokens.of(context);
    onBuild();
    return const SizedBox();
  }
}
