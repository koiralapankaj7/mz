import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

/// Demo colours every page reads from the app theme, derived from the
/// colour scheme so light, dark and every seed colour stay consistent.
@immutable
class GalleryPalette extends ThemeExtension<GalleryPalette> {
  /// Creates a palette.
  const GalleryPalette({
    required this.headerBackgrounds,
    required this.headerForegrounds,
    required this.sectionTints,
    required this.tileColors,
    required this.divider,
    required this.placeholder,
    required this.dropLine,
    required this.dropHighlight,
    required this.rowBackground,
    required this.cornerRadius,
  });

  /// Derives the palette from [scheme].
  factory GalleryPalette.fromScheme(ColorScheme scheme) {
    final dark = scheme.brightness == Brightness.dark;
    final hue = HSLColor.fromColor(scheme.primary).hue;
    return GalleryPalette(
      headerBackgrounds: [
        scheme.primary,
        scheme.primaryContainer,
        scheme.secondaryContainer,
        scheme.surfaceContainerHighest,
      ],
      headerForegrounds: [
        scheme.onPrimary,
        scheme.onPrimaryContainer,
        scheme.onSecondaryContainer,
        scheme.onSurface,
      ],
      sectionTints: [
        scheme.primary.withValues(alpha: dark ? 0.10 : 0.05),
        scheme.tertiary.withValues(alpha: dark ? 0.14 : 0.07),
        scheme.secondary.withValues(alpha: dark ? 0.16 : 0.08),
      ],
      tileColors: [
        for (var i = 0; i < 8; i++)
          HSLColor.fromAHSL(
            1,
            (hue + i * 45) % 360,
            dark ? 0.35 : 0.55,
            dark ? 0.28 : 0.86,
          ).toColor(),
      ],
      divider: scheme.outlineVariant,
      placeholder: scheme.surfaceContainerHigh,
      dropLine: scheme.primary,
      dropHighlight: scheme.primary.withValues(alpha: 0.18),
      rowBackground: scheme.surface,
      cornerRadius: 10,
    );
  }

  /// Header fill per nesting depth.
  final List<Color> headerBackgrounds;

  /// Header text per nesting depth.
  final List<Color> headerForegrounds;

  /// Section background per nesting depth.
  final List<Color> sectionTints;

  /// Tile fills for grids and masonry.
  final List<Color> tileColors;

  /// Painted divider colour.
  final Color divider;

  /// Placeholder and skeleton fill.
  final Color placeholder;

  /// Reorder line indicator.
  final Color dropLine;

  /// Reorder highlight indicator.
  final Color dropHighlight;

  /// Opaque row fill, so pinned rows hide what scrolls beneath.
  final Color rowBackground;

  /// Corner radius of tiles and cards.
  final double cornerRadius;

  /// The palette of the nearest theme.
  static GalleryPalette of(BuildContext context) =>
      Theme.of(context).extension<GalleryPalette>()!;

  /// Header fill for [depth], clamped to the deepest defined level.
  Color headerBackground(int depth) =>
      headerBackgrounds[depth.clamp(0, headerBackgrounds.length - 1)];

  /// Header text for [depth].
  Color headerForeground(int depth) =>
      headerForegrounds[depth.clamp(0, headerForegrounds.length - 1)];

  /// Section tint for [depth].
  Color sectionTint(int depth) => sectionTints[depth % sectionTints.length];

  /// Tile fill for [index].
  Color tile(int index) => tileColors[index % tileColors.length];

  @override
  GalleryPalette copyWith({
    List<Color>? headerBackgrounds,
    List<Color>? headerForegrounds,
    List<Color>? sectionTints,
    List<Color>? tileColors,
    Color? divider,
    Color? placeholder,
    Color? dropLine,
    Color? dropHighlight,
    Color? rowBackground,
    double? cornerRadius,
  }) => GalleryPalette(
    headerBackgrounds: headerBackgrounds ?? this.headerBackgrounds,
    headerForegrounds: headerForegrounds ?? this.headerForegrounds,
    sectionTints: sectionTints ?? this.sectionTints,
    tileColors: tileColors ?? this.tileColors,
    divider: divider ?? this.divider,
    placeholder: placeholder ?? this.placeholder,
    dropLine: dropLine ?? this.dropLine,
    dropHighlight: dropHighlight ?? this.dropHighlight,
    rowBackground: rowBackground ?? this.rowBackground,
    cornerRadius: cornerRadius ?? this.cornerRadius,
  );

  @override
  GalleryPalette lerp(GalleryPalette? other, double t) {
    if (other == null) return this;
    List<Color> lerpList(List<Color> a, List<Color> b) => [
      for (var i = 0; i < a.length; i++) Color.lerp(a[i], b[i % b.length], t)!,
    ];
    return GalleryPalette(
      headerBackgrounds: lerpList(headerBackgrounds, other.headerBackgrounds),
      headerForegrounds: lerpList(headerForegrounds, other.headerForegrounds),
      sectionTints: lerpList(sectionTints, other.sectionTints),
      tileColors: lerpList(tileColors, other.tileColors),
      divider: Color.lerp(divider, other.divider, t)!,
      placeholder: Color.lerp(placeholder, other.placeholder, t)!,
      dropLine: Color.lerp(dropLine, other.dropLine, t)!,
      dropHighlight: Color.lerp(dropHighlight, other.dropHighlight, t)!,
      rowBackground: Color.lerp(rowBackground, other.rowBackground, t)!,
      cornerRadius: lerpDouble(cornerRadius, other.cornerRadius, t)!,
    );
  }
}

/// Builds the gallery's [ThemeData] for [brightness] from [seed].
ThemeData buildGalleryTheme(Brightness brightness, Color seed) {
  final scheme = ColorScheme.fromSeed(seedColor: seed, brightness: brightness);
  // Material's focus overlay alone barely changes chips and buttons,
  // especially in dark mode: a focused one also gets a primary outline.
  final focusSide = WidgetStateBorderSide.resolveWith(
    (states) => states.contains(WidgetState.focused)
        ? BorderSide(color: scheme.primary, width: 2)
        : null,
  );
  // Chips repeat Material 3's default sides instead of resolving to null:
  // ChipThemeData.lerp throws when both themes' sides resolve to null, and
  // every theme change (dark, RTL) animates through that lerp.
  final chipSide = WidgetStateBorderSide.resolveWith((states) {
    if (states.contains(WidgetState.focused)) {
      return BorderSide(color: scheme.primary, width: 2);
    }
    if (states.contains(WidgetState.selected)) {
      return const BorderSide(color: Colors.transparent);
    }
    if (states.contains(WidgetState.disabled)) {
      return BorderSide(color: scheme.onSurface.withValues(alpha: 0.12));
    }
    return BorderSide(color: scheme.outlineVariant);
  });
  final focusStyle = ButtonStyle(side: focusSide);
  return ThemeData(
    colorScheme: scheme,
    visualDensity: VisualDensity.compact,
    extensions: [GalleryPalette.fromScheme(scheme)],
    chipTheme: ChipThemeData(side: chipSide),
    textButtonTheme: TextButtonThemeData(style: focusStyle),
    outlinedButtonTheme: OutlinedButtonThemeData(style: focusStyle),
    filledButtonTheme: FilledButtonThemeData(style: focusStyle),
    iconButtonTheme: IconButtonThemeData(style: focusStyle),
    listTileTheme: const ListTileThemeData(dense: true),
    inputDecorationTheme: const InputDecorationTheme(isDense: true),
    dividerTheme: DividerThemeData(color: scheme.outlineVariant, space: 1),
  );
}
