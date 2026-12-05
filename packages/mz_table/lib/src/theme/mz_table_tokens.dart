/// @docImport 'package:mz_table/src/theme/mz_table_theme_data.dart';
library;

import 'dart:ui' show lerpDouble;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart' show internal;
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/src/theme/mz_table_theme.dart' show MzTableTheme;

// ============================================================================
// MzTableTokens — design tokens for mz_table
// ============================================================================
//
// Tokens only (colours, typography, spacing, density, radii, motion,
// icons). [MzTableThemeData.fromTokens] derives table defaults from these,
// so an app maps its design system once at the root and every table follows.
// Resolution of the ambient tokens: the nearest [MzTableTheme]'s
// [MzTableThemeData.tokens], else an [MzTableTokens] extension of the
// Material [Theme], else [MzTableTokens.fromMaterial] of that theme, else
// [MzTableTokens.fromCupertino] of a [CupertinoTheme], else the neutral
// [MzTableTokens.fallback].

/// Colour tokens of an [MzTableTokens].
///
/// [selection], [hover] and [focus] derive from [primary] (20 %, 8 % and
/// 12 % opacity) unless set.
@immutable
class MzTableColors {
  /// Creates colour tokens.
  const MzTableColors({
    required this.primary,
    required this.onPrimary,
    required this.surface,
    required this.onSurface,
    required this.surfaceVariant,
    required this.outline,
    required this.error,
    required this.success,
    required this.warning,
    required this.shadow,
    this._selection,
    this._hover,
    this._focus,
  });

  /// Colours from a Material [ColorScheme]; [success] and [warning] (which
  /// Material lacks) can be passed.
  factory MzTableColors.fromColorScheme(
    ColorScheme scheme, {
    Color? success,
    Color? warning,
  }) {
    final dark = scheme.brightness == Brightness.dark;
    return MzTableColors(
      primary: scheme.primary,
      onPrimary: scheme.onPrimary,
      surface: scheme.surface,
      onSurface: scheme.onSurface,
      surfaceVariant: scheme.surfaceContainerHighest,
      outline: scheme.outlineVariant,
      error: scheme.error,
      success:
          success ??
          (dark ? MzTableColors.neutralDark : MzTableColors.neutral).success,
      warning:
          warning ??
          (dark ? MzTableColors.neutralDark : MzTableColors.neutral).warning,
      shadow: scheme.shadow,
    );
  }

  /// Interpolates every colour between [a] and [b].
  ///
  /// A fill ([selection], [hover], [focus]) that neither sets stays derived
  /// from the interpolated [primary] (the same colour), so the result of a
  /// finished theme animation equals its target and its fills still follow
  /// a later [copyWith] of [primary]; a fill either sets is interpolated.
  factory MzTableColors.lerp(MzTableColors a, MzTableColors b, double t) {
    if (identical(a, b)) return a;
    Color c(Color x, Color y) => Color.lerp(x, y, t)!;
    Color? fill(Color? x, Color? y, Color Function(MzTableColors) of) =>
        x == null && y == null ? null : c(of(a), of(b));
    return MzTableColors(
      primary: c(a.primary, b.primary),
      onPrimary: c(a.onPrimary, b.onPrimary),
      surface: c(a.surface, b.surface),
      onSurface: c(a.onSurface, b.onSurface),
      surfaceVariant: c(a.surfaceVariant, b.surfaceVariant),
      outline: c(a.outline, b.outline),
      error: c(a.error, b.error),
      success: c(a.success, b.success),
      warning: c(a.warning, b.warning),
      shadow: c(a.shadow, b.shadow),
      selection: fill(a._selection, b._selection, (x) => x.selection),
      hover: fill(a._hover, b._hover, (x) => x.hover),
      focus: fill(a._focus, b._focus, (x) => x.focus),
    );
  }

  /// Neutral light colours (greys; no brand accent).
  static const neutral = MzTableColors(
    primary: Color(0xff4a4f57),
    onPrimary: Color(0xffffffff),
    surface: Color(0xffffffff),
    onSurface: Color(0xff1d1f22),
    surfaceVariant: Color(0xfff1f2f4),
    outline: Color(0xffd5d8dc),
    error: Color(0xffc62828),
    success: Color(0xff2e7d32),
    warning: Color(0xffb26a00),
    shadow: Color(0xff000000),
  );

  /// Neutral dark colours.
  static const neutralDark = MzTableColors(
    primary: Color(0xffc3c8d0),
    onPrimary: Color(0xff1d1f22),
    surface: Color(0xff1d1f22),
    onSurface: Color(0xffe6e8eb),
    surfaceVariant: Color(0xff2a2d31),
    outline: Color(0xff464b52),
    error: Color(0xffef9a9a),
    success: Color(0xffa5d6a7),
    warning: Color(0xffffcc80),
    shadow: Color(0xff000000),
  );

  /// Accent of interactive and selected things.
  final Color primary;

  /// Content on [primary].
  final Color onPrimary;

  /// Background of surfaces (tables, lists, menus).
  final Color surface;

  /// Content on [surface].
  final Color onSurface;

  /// Muted surface (headers, bands, stripes).
  final Color surfaceVariant;

  /// Lines and borders.
  final Color outline;

  /// Errors and invalid input.
  final Color error;

  /// Success and saved changes.
  final Color success;

  /// Warnings.
  final Color warning;

  /// Shadows (used with an opacity).
  final Color shadow;

  final Color? _selection;
  final Color? _hover;
  final Color? _focus;

  /// Fill of selected things; [primary] at 20 % when not set.
  Color get selection => _selection ?? primary.withValues(alpha: 0.2);

  /// Fill of hovered things; [primary] at 8 % when not set.
  Color get hover => _hover ?? primary.withValues(alpha: 0.08);

  /// Fill of focused things; [primary] at 12 % when not set.
  Color get focus => _focus ?? primary.withValues(alpha: 0.12);

  /// A copy with the given colours replaced.
  MzTableColors copyWith({
    Color? primary,
    Color? onPrimary,
    Color? surface,
    Color? onSurface,
    Color? surfaceVariant,
    Color? outline,
    Color? error,
    Color? success,
    Color? warning,
    Color? shadow,
    Color? selection,
    Color? hover,
    Color? focus,
  }) => MzTableColors(
    primary: primary ?? this.primary,
    onPrimary: onPrimary ?? this.onPrimary,
    surface: surface ?? this.surface,
    onSurface: onSurface ?? this.onSurface,
    surfaceVariant: surfaceVariant ?? this.surfaceVariant,
    outline: outline ?? this.outline,
    error: error ?? this.error,
    success: success ?? this.success,
    warning: warning ?? this.warning,
    shadow: shadow ?? this.shadow,
    selection: selection ?? _selection,
    hover: hover ?? _hover,
    focus: focus ?? _focus,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MzTableColors &&
          other.primary == primary &&
          other.onPrimary == onPrimary &&
          other.surface == surface &&
          other.onSurface == onSurface &&
          other.surfaceVariant == surfaceVariant &&
          other.outline == outline &&
          other.error == error &&
          other.success == success &&
          other.warning == warning &&
          other.shadow == shadow &&
          other._selection == _selection &&
          other._hover == _hover &&
          other._focus == _focus;

  @override
  int get hashCode => Object.hash(
    primary,
    onPrimary,
    surface,
    onSurface,
    surfaceVariant,
    outline,
    error,
    success,
    warning,
    shadow,
    _selection,
    _hover,
    _focus,
  );
}

/// Text style tokens of an [MzTableTokens]; null styles use the ambient
/// [DefaultTextStyle].
@immutable
class MzTableTypography {
  /// Creates typography tokens.
  const MzTableTypography({this.body, this.label, this.caption});

  /// Typography from a Material [TextTheme] (`bodyMedium`, `labelLarge`,
  /// `bodySmall`).
  factory MzTableTypography.fromTextTheme(TextTheme theme) => MzTableTypography(
    body: theme.bodyMedium,
    label: theme.labelLarge,
    caption: theme.bodySmall,
  );

  /// Interpolates between [a] and [b].
  factory MzTableTypography.lerp(
    MzTableTypography a,
    MzTableTypography b,
    double t,
  ) => identical(a, b)
      ? a
      : MzTableTypography(
          body: TextStyle.lerp(a.body, b.body, t),
          label: TextStyle.lerp(a.label, b.label, t),
          caption: TextStyle.lerp(a.caption, b.caption, t),
        );

  /// Cell and item text.
  final TextStyle? body;

  /// Headers, buttons and menu items.
  final TextStyle? label;

  /// Secondary text (counts, hints, status).
  final TextStyle? caption;

  /// A copy with the given styles replaced.
  MzTableTypography copyWith({
    TextStyle? body,
    TextStyle? label,
    TextStyle? caption,
  }) => MzTableTypography(
    body: body ?? this.body,
    label: label ?? this.label,
    caption: caption ?? this.caption,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MzTableTypography &&
          other.body == body &&
          other.label == label &&
          other.caption == caption;

  @override
  int get hashCode => Object.hash(body, label, caption);
}

/// Corner radius tokens of an [MzTableTokens].
@immutable
class MzTableRadii {
  /// Creates radius tokens.
  const MzTableRadii({this.small = 2, this.medium = 4, this.large = 8});

  /// Interpolates between [a] and [b].
  factory MzTableRadii.lerp(MzTableRadii a, MzTableRadii b, double t) =>
      MzTableRadii(
        small: lerpDouble(a.small, b.small, t)!,
        medium: lerpDouble(a.medium, b.medium, t)!,
        large: lerpDouble(a.large, b.large, t)!,
      );

  /// Small elements (cells, chips, handles).
  final double small;

  /// Medium elements (inputs, menus).
  final double medium;

  /// Large elements (surfaces, dialogs).
  final double large;

  /// A copy with the given radii replaced.
  MzTableRadii copyWith({double? small, double? medium, double? large}) =>
      MzTableRadii(
        small: small ?? this.small,
        medium: medium ?? this.medium,
        large: large ?? this.large,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MzTableRadii &&
          other.small == small &&
          other.medium == medium &&
          other.large == large;

  @override
  int get hashCode => Object.hash(small, medium, large);
}

/// Animation tokens of an [MzTableTokens].
@immutable
class MzTableMotion {
  /// Creates motion tokens.
  const MzTableMotion({
    this.short = const Duration(milliseconds: 120),
    this.medium = const Duration(milliseconds: 200),
    this.long = const Duration(milliseconds: 300),
    this.curve = Curves.easeOutCubic,
  });

  /// Interpolates the durations between [a] and [b]; the curve switches
  /// at the midpoint.
  factory MzTableMotion.lerp(MzTableMotion a, MzTableMotion b, double t) {
    Duration d(Duration x, Duration y) => Duration(
      microseconds: lerpDouble(x.inMicroseconds, y.inMicroseconds, t)!.round(),
    );
    return MzTableMotion(
      short: d(a.short, b.short),
      medium: d(a.medium, b.medium),
      long: d(a.long, b.long),
      curve: t < 0.5 ? a.curve : b.curve,
    );
  }

  /// No animation (reduced motion, tests).
  static const none = MzTableMotion(
    short: Duration.zero,
    medium: Duration.zero,
    long: Duration.zero,
    curve: Curves.linear,
  );

  /// Hover, highlight and small state changes.
  final Duration short;

  /// Drag feedback, expansion.
  final Duration medium;

  /// Larger movements (reorder settle, panels).
  final Duration long;

  /// Easing of the transitions.
  final Curve curve;

  /// A copy with the given values replaced.
  MzTableMotion copyWith({
    Duration? short,
    Duration? medium,
    Duration? long,
    Curve? curve,
  }) => MzTableMotion(
    short: short ?? this.short,
    medium: medium ?? this.medium,
    long: long ?? this.long,
    curve: curve ?? this.curve,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MzTableMotion &&
          other.short == short &&
          other.medium == medium &&
          other.long == long &&
          other.curve == curve;

  @override
  int get hashCode => Object.hash(short, medium, long, curve);
}

/// How tightly components lay out their rows and controls.
enum MzTableDensity {
  /// Dense data.
  compact,

  /// Each component's own default.
  standard,

  /// Touch-friendly.
  comfortable,
}

/// The icons a table shows, by role.
enum MzTableIconRole {
  /// Expands a collapsed group, tree node or detail row.
  expand,

  /// Collapses an expanded group, tree node or detail row.
  collapse,

  /// Column sorted ascending.
  sortAscending,

  /// Column sorted descending.
  sortDescending,

  /// Active filter.
  filter,

  /// Opens a menu.
  menu,

  /// Drag handle.
  dragHandle,

  /// First page.
  firstPage,

  /// Previous page.
  previousPage,

  /// Next page.
  nextPage,

  /// Last page.
  lastPage,

  /// Search field.
  search,

  /// Clears a field or removes a value.
  clear,
}

/// Builds the widget of an icon [role] (for an icon font or SVG set of
/// another design system); [data] is the [MzTableIcons]' glyph for it.
typedef MzTableIconBuilder = Widget Function(
  BuildContext context,
  MzTableIconRole role,
  IconData data, {
  double? size,
  Color? color,
});

/// Icon tokens of an [MzTableTokens]: one glyph per [MzTableIconRole], and an
/// optional [builder] that replaces the [Icon] widgets.
///
/// Painted icons (for example the expand markers of painted table cells)
/// always use the glyphs, since they are drawn without widgets.
@immutable
class MzTableIcons {
  /// Creates an icon set; the defaults are Material icon glyphs.
  const MzTableIcons({
    this.expand = Icons.chevron_right,
    this.collapse = Icons.expand_more,
    this.sortAscending = Icons.arrow_upward,
    this.sortDescending = Icons.arrow_downward,
    this.filter = Icons.filter_alt,
    this.menu = Icons.more_vert,
    this.dragHandle = Icons.drag_indicator,
    this.firstPage = Icons.first_page,
    this.previousPage = Icons.chevron_left,
    this.nextPage = Icons.chevron_right,
    this.lastPage = Icons.last_page,
    this.search = Icons.search,
    this.clear = Icons.close,
    this.builder,
  });

  /// See [MzTableIconRole.expand].
  final IconData expand;

  /// See [MzTableIconRole.collapse].
  final IconData collapse;

  /// See [MzTableIconRole.sortAscending].
  final IconData sortAscending;

  /// See [MzTableIconRole.sortDescending].
  final IconData sortDescending;

  /// See [MzTableIconRole.filter].
  final IconData filter;

  /// See [MzTableIconRole.menu].
  final IconData menu;

  /// See [MzTableIconRole.dragHandle].
  final IconData dragHandle;

  /// See [MzTableIconRole.firstPage].
  final IconData firstPage;

  /// See [MzTableIconRole.previousPage].
  final IconData previousPage;

  /// See [MzTableIconRole.nextPage].
  final IconData nextPage;

  /// See [MzTableIconRole.lastPage].
  final IconData lastPage;

  /// See [MzTableIconRole.search].
  final IconData search;

  /// See [MzTableIconRole.clear].
  final IconData clear;

  /// Replaces the default [Icon] widget; null uses [Icon].
  final MzTableIconBuilder? builder;

  /// The glyph of [role].
  IconData operator [](MzTableIconRole role) => switch (role) {
    MzTableIconRole.expand => expand,
    MzTableIconRole.collapse => collapse,
    MzTableIconRole.sortAscending => sortAscending,
    MzTableIconRole.sortDescending => sortDescending,
    MzTableIconRole.filter => filter,
    MzTableIconRole.menu => menu,
    MzTableIconRole.dragHandle => dragHandle,
    MzTableIconRole.firstPage => firstPage,
    MzTableIconRole.previousPage => previousPage,
    MzTableIconRole.nextPage => nextPage,
    MzTableIconRole.lastPage => lastPage,
    MzTableIconRole.search => search,
    MzTableIconRole.clear => clear,
  };

  /// The widget of [role]: [data] (or this set's glyph) through [builder],
  /// or an [Icon].
  Widget widget(
    BuildContext context,
    MzTableIconRole role, {
    IconData? data,
    double? size,
    Color? color,
  }) {
    final glyph = data ?? this[role];
    return builder?.call(context, role, glyph, size: size, color: color) ??
        Icon(glyph, size: size, color: color);
  }

  /// A copy with the given icons replaced.
  MzTableIcons copyWith({
    IconData? expand,
    IconData? collapse,
    IconData? sortAscending,
    IconData? sortDescending,
    IconData? filter,
    IconData? menu,
    IconData? dragHandle,
    IconData? firstPage,
    IconData? previousPage,
    IconData? nextPage,
    IconData? lastPage,
    IconData? search,
    IconData? clear,
    MzTableIconBuilder? builder,
  }) => MzTableIcons(
    expand: expand ?? this.expand,
    collapse: collapse ?? this.collapse,
    sortAscending: sortAscending ?? this.sortAscending,
    sortDescending: sortDescending ?? this.sortDescending,
    filter: filter ?? this.filter,
    menu: menu ?? this.menu,
    dragHandle: dragHandle ?? this.dragHandle,
    firstPage: firstPage ?? this.firstPage,
    previousPage: previousPage ?? this.previousPage,
    nextPage: nextPage ?? this.nextPage,
    lastPage: lastPage ?? this.lastPage,
    search: search ?? this.search,
    clear: clear ?? this.clear,
    builder: builder ?? this.builder,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MzTableIcons &&
          other.expand == expand &&
          other.collapse == collapse &&
          other.sortAscending == sortAscending &&
          other.sortDescending == sortDescending &&
          other.filter == filter &&
          other.menu == menu &&
          other.dragHandle == dragHandle &&
          other.firstPage == firstPage &&
          other.previousPage == previousPage &&
          other.nextPage == nextPage &&
          other.lastPage == lastPage &&
          other.search == search &&
          other.clear == clear &&
          other.builder == builder;

  @override
  int get hashCode => Object.hash(
    expand,
    collapse,
    sortAscending,
    sortDescending,
    filter,
    menu,
    dragHandle,
    firstPage,
    previousPage,
    nextPage,
    lastPage,
    search,
    clear,
    builder,
  );
}

/// Design tokens for mz_table widgets.
///
/// Provide it through [MzTableTheme] (`MzTableTheme(data:
/// MzTableThemeData(tokens: ...))` or `MzTableThemeData.fromTokens(...)`) or
/// as a Material theme extension
/// (`ThemeData(extensions: [MzTableTokens(...)])`); without either, tables
/// derive it from the ambient Material or Cupertino theme
/// ([MzTableTokens.fromMaterial], [MzTableTokens.fromCupertino]) or use the
/// neutral [MzTableTokens.fallback]. Map another design system with a
/// factory of your own at the app root.
@immutable
class MzTableTokens extends ThemeExtension<MzTableTokens> {
  /// Creates design tokens; unset groups are neutral.
  const MzTableTokens({
    this.colors = MzTableColors.neutral,
    this.typography = const MzTableTypography(),
    this.spacing = 4,
    this.density = MzTableDensity.standard,
    this.radii = const MzTableRadii(),
    this.motion = const MzTableMotion(),
    this.icons = const MzTableIcons(),
  });

  /// Tokens of a Material [theme]: its colour scheme, text theme and
  /// density. Cached per [ThemeData] instance.
  factory MzTableTokens.fromMaterial(ThemeData theme) =>
      _fromMaterial[theme] ??= MzTableTokens(
        colors: MzTableColors.fromColorScheme(theme.colorScheme),
        typography: MzTableTypography.fromTextTheme(theme.textTheme),
        density: switch (theme.visualDensity.vertical) {
          < 0 => MzTableDensity.compact,
          > 0 => MzTableDensity.comfortable,
          _ => MzTableDensity.standard,
        },
      );

  /// Tokens of a resolved Cupertino [theme] (as from
  /// `CupertinoTheme.of(context)`).
  factory MzTableTokens.fromCupertino(CupertinoThemeData theme) {
    final dark = theme.brightness == Brightness.dark;
    Color pick(CupertinoDynamicColor color) =>
        dark ? color.darkColor : color.color;
    // High-contrast Cupertino shades keep error text >= 4.5:1 on surface and
    // error/success/warning marks >= 3:1 on surface and selected rows (WCAG AA).
    Color pickContrast(CupertinoDynamicColor color) =>
        dark ? color.darkHighContrastColor : color.highContrastColor;
    final neutral = dark ? MzTableColors.neutralDark : MzTableColors.neutral;
    return MzTableTokens(
      colors: MzTableColors(
        primary: theme.primaryColor,
        onPrimary: theme.primaryContrastingColor,
        surface: theme.scaffoldBackgroundColor,
        onSurface: theme.textTheme.textStyle.color ?? neutral.onSurface,
        surfaceVariant: theme.barBackgroundColor,
        outline: pick(CupertinoColors.separator),
        error: pickContrast(CupertinoColors.systemRed),
        success: pickContrast(CupertinoColors.systemGreen),
        warning: pickContrast(CupertinoColors.systemOrange),
        shadow: neutral.shadow,
      ),
      typography: MzTableTypography(
        body: theme.textTheme.textStyle,
        label: theme.textTheme.actionTextStyle,
        caption: theme.textTheme.tabLabelTextStyle,
      ),
    );
  }

  static final _fromMaterial = Expando<MzTableTokens>('MzTableTokens');

  /// Neutral light tokens.
  static const fallback = MzTableTokens();

  /// Neutral dark tokens.
  static const fallbackDark = MzTableTokens(colors: MzTableColors.neutralDark);

  /// The nearest [MzTableTheme]'s [MzTableThemeData.tokens], or the Material
  /// [Theme]'s [MzTableTokens] extension, or null.
  static MzTableTokens? maybeOf(BuildContext context) =>
      MzTableTheme.maybeOf(context)?.tokens ??
      Theme.of(context).extension<MzTableTokens>();

  /// The tokens in effect: [maybeOf], else derived from the ambient
  /// Material theme ([MzTableTokens.fromMaterial]) or Cupertino theme
  /// ([MzTableTokens.fromCupertino]), else [MzTableTokens.fallback] (or
  /// [MzTableTokens.fallbackDark] under a dark platform brightness).
  static MzTableTokens of(BuildContext context) =>
      MzTableTheme.maybeOf(context)?.tokens ?? mzAmbientTableTokensOf(context);

  /// Colours.
  final MzTableColors colors;

  /// Text styles.
  final MzTableTypography typography;

  /// Base spacing unit in logical pixels; paddings are multiples of it.
  final double spacing;

  /// Layout density.
  final MzTableDensity density;

  /// Corner radii.
  final MzTableRadii radii;

  /// Animation durations and curve.
  final MzTableMotion motion;

  /// Icons.
  final MzTableIcons icons;

  @override
  MzTableTokens copyWith({
    MzTableColors? colors,
    MzTableTypography? typography,
    double? spacing,
    MzTableDensity? density,
    MzTableRadii? radii,
    MzTableMotion? motion,
    MzTableIcons? icons,
  }) => MzTableTokens(
    colors: colors ?? this.colors,
    typography: typography ?? this.typography,
    spacing: spacing ?? this.spacing,
    density: density ?? this.density,
    radii: radii ?? this.radii,
    motion: motion ?? this.motion,
    icons: icons ?? this.icons,
  );

  @override
  MzTableTokens lerp(covariant MzTableTokens? other, double t) {
    if (other == null || identical(this, other)) return this;
    return MzTableTokens(
      colors: MzTableColors.lerp(colors, other.colors, t),
      typography: MzTableTypography.lerp(typography, other.typography, t),
      spacing: lerpDouble(spacing, other.spacing, t)!,
      density: t < 0.5 ? density : other.density,
      radii: MzTableRadii.lerp(radii, other.radii, t),
      motion: MzTableMotion.lerp(motion, other.motion, t),
      icons: t < 0.5 ? icons : other.icons,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MzTableTokens &&
          other.colors == colors &&
          other.typography == typography &&
          other.spacing == spacing &&
          other.density == density &&
          other.radii == radii &&
          other.motion == motion &&
          other.icons == icons;

  @override
  int get hashCode =>
      Object.hash(colors, typography, spacing, density, radii, motion, icons);
}

/// The ambient tokens from the Material or Cupertino theme, or the neutral
/// fallback, ignoring any enclosing [MzTableTheme].
@internal
MzTableTokens mzAmbientTableTokensOf(BuildContext context) {
  if (Theme.of(context).extension<MzTableTokens>() case final data?) {
    return data;
  }
  if (context.findAncestorWidgetOfExactType<Theme>() != null) {
    return MzTableTokens.fromMaterial(Theme.of(context));
  }
  if (context.findAncestorWidgetOfExactType<CupertinoTheme>() != null) {
    return MzTableTokens.fromCupertino(CupertinoTheme.of(context));
  }
  return MediaQuery.maybePlatformBrightnessOf(context) == Brightness.dark
      ? MzTableTokens.fallbackDark
      : MzTableTokens.fallback;
}
