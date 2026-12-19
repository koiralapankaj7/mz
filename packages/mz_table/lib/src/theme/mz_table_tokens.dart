/// @docImport 'package:material_ui/material_ui.dart';
/// @docImport 'package:mz_table/src/material/mz_material_table_slots.dart';
/// @docImport 'package:mz_table/src/theme/mz_table_theme_data.dart';
library;

import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart' show internal;
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/theme/mz_table_theme.dart' show MzTableTheme;

const Object _unset = Object();
T? _opt<T>(Object? value, T? current) =>
    identical(value, _unset) ? current : value as T?;

// ============================================================================
// MzTableTokens — design tokens for mz_table
// ============================================================================
//
// Tokens only (colors, typography, spacing, density, radii, motion,
// icons). MzTableThemeData.fromTokens derives table defaults from these,
// so an app maps its design system once at the root and every table follows.
// Resolution of the ambient tokens: the nearest MzTableTheme's
// MzTableThemeData.tokens, else the neutral MzTableTokens.fallback (or
// MzTableTokens.fallbackDark under a dark platform brightness). Material
// apps derive tokens from ThemeData via MzMaterialTableTheme or
// mzTableTokensFromMaterial in package:mz_table/material.dart.

/// Color palette tokens for an [MzTableTokens].
///
/// The interactive state fills ([selection], [hover], and [focus]) default to
/// translucent tints of [primary] (20%, 8%, and 12% opacity, respectively)
/// when omitted.
///
/// ```dart
/// final brandColors = MzTableColors.neutral.copyWith(
///   primary: const Color(0xFF005AC1),
///   onPrimary: const Color(0xFFFFFFFF),
/// );
/// ```
///
/// See also:
///
///  * [MzTableTokens.colors], which carries these colors in a token set.
///  * [mzTableColorsFromColorScheme], which maps a Material [ColorScheme] to
///    an [MzTableColors].
@immutable
class MzTableColors {
  /// Creates an [MzTableColors] with the required semantic colors and optional
  /// interactive fill overrides.
  ///
  /// When [selection], [hover], or [focus] is omitted, its getter derives a
  /// translucent tint from [primary].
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

  /// Creates an [MzTableColors] by linearly interpolating every color between
  /// [a] and [b] at fraction [t].
  ///
  /// Returns [a] directly when `identical(a, b)`. An optional state fill
  /// ([selection], [hover], or [focus]) left unset on both [a] and [b] remains
  /// derived from the interpolated [primary], preserving value equality at the
  /// animation target and allowing subsequent [copyWith] updates to [primary]
  /// to propagate. If either [a] or [b] sets an explicit fill, the effective
  /// fills are interpolated via [Color.lerp].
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

  /// Neutral light-mode color palette with grayscale accents.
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

  /// Neutral dark-mode color palette with grayscale accents.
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

  /// The accent color used for interactive controls, selection indicators, and
  /// focus highlights.
  final Color primary;

  /// The foreground color for text and icons rendered on top of [primary].
  final Color onPrimary;

  /// The primary background color for table surfaces, lists, and menus.
  final Color surface;

  /// The primary foreground color for text and icons rendered on [surface].
  final Color onSurface;

  /// The muted surface color used for secondary regions such as headers,
  /// group panels, and disabled rows.
  final Color surfaceVariant;

  /// The color used for grid lines, dividers, and tree connector guides.
  final Color outline;

  /// The color used for validation errors and invalid inputs.
  final Color error;

  /// The color used for positive feedback, saved indicators, and dirty cell
  /// tints.
  final Color success;

  /// The color used for validation warnings and cell note corner markers.
  final Color warning;

  /// The base color used for drop shadows and pin edge shadows (typically
  /// applied with reduced opacity).
  final Color shadow;

  final Color? _selection;
  final Color? _hover;
  final Color? _focus;

  /// The fill color for selected rows and cells.
  ///
  /// Defaults to [primary] at 20% opacity when not explicitly provided.
  Color get selection => _selection ?? primary.withValues(alpha: 0.2);

  /// The fill color for hovered rows and interactive targets.
  ///
  /// Defaults to [primary] at 8% opacity when not explicitly provided.
  Color get hover => _hover ?? primary.withValues(alpha: 0.08);

  /// The fill color for keyboard-focused rows, headers, and highlighted items.
  ///
  /// Defaults to [primary] at 12% opacity when not explicitly provided.
  Color get focus => _focus ?? primary.withValues(alpha: 0.12);

  /// Creates a copy of this color palette with the given fields replaced.
  ///
  /// Pass `null` explicitly for [selection], [hover], or [focus] to reset them
  /// to their [primary]-derived defaults; omit them to preserve the existing
  /// overrides.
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
    Object? selection = _unset,
    Object? hover = _unset,
    Object? focus = _unset,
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
    selection: _opt(selection, _selection),
    hover: _opt(hover, _hover),
    focus: _opt(focus, _focus),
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

/// Text style tokens for an [MzTableTokens].
///
/// Any style left `null` falls back to the ambient [DefaultTextStyle].
///
/// See also:
///
///  * [MzTableTokens.typography], which carries these styles in a token set.
///  * [mzTableTypographyFromTextTheme], which maps a Material [TextTheme] to an
///    [MzTableTypography].
@immutable
class MzTableTypography {
  /// Creates an [MzTableTypography] with optional [body], [label], and
  /// [caption] text styles.
  const MzTableTypography({this.body, this.label, this.caption});

  /// Creates an [MzTableTypography] by linearly interpolating between [a] and
  /// [b] at fraction [t] using [TextStyle.lerp].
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

  /// The text style for data cell content and body items, or `null` to use the
  /// ambient [DefaultTextStyle].
  final TextStyle? body;

  /// The text style for column headers, pager controls, buttons, and menu
  /// items, or `null` to use the ambient [DefaultTextStyle].
  final TextStyle? label;

  /// The text style for secondary metadata such as counts, hints, and status
  /// bar labels, or `null` to use the ambient [DefaultTextStyle].
  final TextStyle? caption;

  /// Creates a copy of this typography set with the given styles replaced.
  ///
  /// Pass `null` explicitly for any style to clear it; omit it to preserve the
  /// existing value.
  MzTableTypography copyWith({
    Object? body = _unset,
    Object? label = _unset,
    Object? caption = _unset,
  }) => MzTableTypography(
    body: _opt(body, this.body),
    label: _opt(label, this.label),
    caption: _opt(caption, this.caption),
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

/// Corner radius tokens (in logical pixels) for an [MzTableTokens].
///
/// See also:
///
///  * [MzTableTokens.radii], which carries these radii in a token set.
@immutable
class MzTableRadii {
  /// Creates an [MzTableRadii] with [small], [medium], and [large] corner
  /// radii.
  ///
  /// Defaults to `2.0`, `4.0`, and `8.0` logical pixels, respectively.
  const MzTableRadii({this.small = 2, this.medium = 4, this.large = 8});

  /// Creates an [MzTableRadii] by linearly interpolating between [a] and [b]
  /// at fraction [t], clamping each resulting radius to be non-negative.
  factory MzTableRadii.lerp(MzTableRadii a, MzTableRadii b, double t) =>
      MzTableRadii(
        small: lerpDouble(a.small, b.small, t)!.clamp(0.0, double.infinity),
        medium: lerpDouble(a.medium, b.medium, t)!.clamp(0.0, double.infinity),
        large: lerpDouble(a.large, b.large, t)!.clamp(0.0, double.infinity),
      );

  /// The corner radius for small elements such as cells, chips, and handles.
  ///
  /// Defaults to `2.0` logical pixels.
  final double small;

  /// The corner radius for medium elements such as inputs and menus.
  ///
  /// Defaults to `4.0` logical pixels.
  final double medium;

  /// The corner radius for large elements such as surfaces and dialogs.
  ///
  /// Defaults to `8.0` logical pixels.
  final double large;

  /// Creates a copy of this radius set with the given values replaced by the
  /// non-null argument values.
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

/// Animation duration and easing curve tokens for an [MzTableTokens].
///
/// See also:
///
///  * [MzTableMotion.none], which disables animations for reduced-motion
///    environments or deterministic tests.
///  * [MzTableTokens.motion], which carries these values in a token set.
@immutable
class MzTableMotion {
  /// Creates an [MzTableMotion] with [short], [medium], and [long] durations
  /// and an easing [curve].
  ///
  /// Defaults to 120 ms, 200 ms, and 300 ms with [Curves.easeOutCubic].
  const MzTableMotion({
    this.short = const Duration(milliseconds: 120),
    this.medium = const Duration(milliseconds: 200),
    this.long = const Duration(milliseconds: 300),
    this.curve = Curves.easeOutCubic,
  });

  /// Creates an [MzTableMotion] by linearly interpolating durations between
  /// [a] and [b] at fraction [t] (clamped to non-negative values) and
  /// switching [curve] at `t < 0.5`.
  factory MzTableMotion.lerp(MzTableMotion a, MzTableMotion b, double t) {
    Duration d(Duration x, Duration y) => Duration(
      microseconds: lerpDouble(
        x.inMicroseconds,
        y.inMicroseconds,
        t,
      )!.clamp(0.0, double.infinity).round(),
    );
    return MzTableMotion(
      short: d(a.short, b.short),
      medium: d(a.medium, b.medium),
      long: d(a.long, b.long),
      curve: t < 0.5 ? a.curve : b.curve,
    );
  }

  /// Zero-duration motion tokens using [Curves.linear] for reduced-motion
  /// preferences or tests.
  static const none = MzTableMotion(
    short: Duration.zero,
    medium: Duration.zero,
    long: Duration.zero,
    curve: Curves.linear,
  );

  /// The duration for brief transitions such as hover and highlight changes.
  ///
  /// Defaults to 120 milliseconds.
  final Duration short;

  /// The duration for mid-length transitions such as drag feedback and
  /// expansion.
  ///
  /// Defaults to 200 milliseconds.
  final Duration medium;

  /// The duration for larger transitions such as reorder settle and side
  /// panels.
  ///
  /// Defaults to 300 milliseconds.
  final Duration long;

  /// The easing curve applied to table transitions.
  ///
  /// Defaults to [Curves.easeOutCubic].
  final Curve curve;

  /// Creates a copy of these motion tokens with the given values replaced by
  /// the non-null argument values.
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

/// Visual compactness presets that govern row and header heights in
/// [MzTableThemeData.withDensity].
enum MzTableDensity {
  /// Tight spacing suited for dense desktop data grids (28 px rows, 32 px
  /// header).
  compact,

  /// Balanced spacing matching the table's default heights (48 px rows and
  /// header).
  standard,

  /// Generous touch-friendly spacing (52 px rows, 56 px header).
  comfortable,
}

/// Semantic icon roles rendered across table chrome, headers, and pagination
/// controls.
///
/// Resolved to glyphs or custom widgets via [MzTableIcons].
enum MzTableIconRole {
  /// Icon for expanding a collapsed group, tree node, or detail row.
  expand,

  /// Icon for collapsing an expanded group, tree node, or detail row.
  collapse,

  /// Icon indicating a column is sorted in ascending order.
  sortAscending,

  /// Icon indicating a column is sorted in descending order.
  sortDescending,

  /// Icon indicating a column has an active filter.
  filter,

  /// Icon for opening a column or overflow menu.
  menu,

  /// Icon for a drag handle used to reorder rows or columns.
  dragHandle,

  /// Icon for navigating to the first page in a pager.
  firstPage,

  /// Icon for navigating to the previous page in a pager.
  previousPage,

  /// Icon for navigating to the next page in a pager.
  nextPage,

  /// Icon for navigating to the last page in a pager.
  lastPage,

  /// Icon for a search or quick-filter input field.
  search,

  /// Icon for clearing a field or removing a chip or value.
  clear,
}

/// Signature for a builder that produces a custom widget for an
/// [MzTableIconRole] (for example, using an SVG set or custom icon font).
///
/// Receives the default [IconData] glyph [data] from [MzTableIcons] along with
/// optional [size] and [color] overrides.
typedef MzTableIconBuilder = Widget Function(
  BuildContext context,
  MzTableIconRole role,
  IconData data, {
  double? size,
  Color? color,
});

/// Icon tokens for an [MzTableTokens], mapping each [MzTableIconRole] to an
/// [IconData] glyph and an optional widget [builder].
///
/// Default glyphs correspond to Material Icons code points defined as pure
/// [IconData] constants so core table widgets remain independent of Material
/// imports. Canvas-painted indicators (such as expand markers on painted rows)
/// always render the [IconData] glyphs directly because no widget is built.
///
/// See also:
///
///  * [MzTableIconRole], the roles indexed by this icon set.
///  * [MzTableTokens.icons], which carries these icons in a token set.
@immutable
class MzTableIcons {
  /// Creates an [MzTableIcons] with default Material icon glyphs and an
  /// optional custom [builder].
  const MzTableIcons({
    this.expand = _kChevronRight,
    this.collapse = _kExpandMore,
    this.sortAscending = _kArrowUpward,
    this.sortDescending = _kArrowDownward,
    this.filter = _kFilterAlt,
    this.menu = _kMoreVert,
    this.dragHandle = _kDragIndicator,
    this.firstPage = _kFirstPage,
    this.previousPage = _kChevronLeft,
    this.nextPage = _kChevronRight,
    this.lastPage = _kLastPage,
    this.search = _kSearch,
    this.clear = _kClose,
    this.builder,
  });

  static const IconData _kChevronRight = IconData(
    0xe15f,
    fontFamily: 'MaterialIcons',
    matchTextDirection: true,
  );
  static const IconData _kExpandMore = IconData(
    0xe246,
    fontFamily: 'MaterialIcons',
  );
  static const IconData _kArrowUpward = IconData(
    0xe0a0,
    fontFamily: 'MaterialIcons',
  );
  static const IconData _kArrowDownward = IconData(
    0xe097,
    fontFamily: 'MaterialIcons',
  );
  static const IconData _kFilterAlt = IconData(
    0xe27a,
    fontFamily: 'MaterialIcons',
  );
  static const IconData _kMoreVert = IconData(
    0xe404,
    fontFamily: 'MaterialIcons',
  );
  static const IconData _kDragIndicator = IconData(
    0xe207,
    fontFamily: 'MaterialIcons',
  );
  static const IconData _kFirstPage = IconData(
    0xe28b,
    fontFamily: 'MaterialIcons',
    matchTextDirection: true,
  );
  static const IconData _kChevronLeft = IconData(
    0xe15e,
    fontFamily: 'MaterialIcons',
    matchTextDirection: true,
  );
  static const IconData _kLastPage = IconData(
    0xe36b,
    fontFamily: 'MaterialIcons',
    matchTextDirection: true,
  );
  static const IconData _kSearch = IconData(
    0xe567,
    fontFamily: 'MaterialIcons',
  );
  static const IconData _kClose = IconData(0xe16a, fontFamily: 'MaterialIcons');

  /// The glyph for [MzTableIconRole.expand] (defaults to a direction-aware
  /// chevron right).
  final IconData expand;

  /// The glyph for [MzTableIconRole.collapse] (defaults to an expand-more
  /// chevron).
  final IconData collapse;

  /// The glyph for [MzTableIconRole.sortAscending] (defaults to an upward
  /// arrow).
  final IconData sortAscending;

  /// The glyph for [MzTableIconRole.sortDescending] (defaults to a downward
  /// arrow).
  final IconData sortDescending;

  /// The glyph for [MzTableIconRole.filter] (defaults to a filter funnel).
  final IconData filter;

  /// The glyph for [MzTableIconRole.menu] (defaults to a vertical more icon).
  final IconData menu;

  /// The glyph for [MzTableIconRole.dragHandle] (defaults to a drag indicator).
  final IconData dragHandle;

  /// The glyph for [MzTableIconRole.firstPage] (defaults to a direction-aware
  /// first-page icon).
  final IconData firstPage;

  /// The glyph for [MzTableIconRole.previousPage] (defaults to a
  /// direction-aware chevron left).
  final IconData previousPage;

  /// The glyph for [MzTableIconRole.nextPage] (defaults to a direction-aware
  /// chevron right).
  final IconData nextPage;

  /// The glyph for [MzTableIconRole.lastPage] (defaults to a direction-aware
  /// last-page icon).
  final IconData lastPage;

  /// The glyph for [MzTableIconRole.search] (defaults to a magnifying glass).
  final IconData search;

  /// The glyph for [MzTableIconRole.clear] (defaults to a close icon).
  final IconData clear;

  /// Builder that overrides the default [Icon] widget rendered by [widget].
  ///
  /// Defaults to `null`, which builds a standard [Icon] from the resolved
  /// glyph.
  final MzTableIconBuilder? builder;

  /// Returns the [IconData] glyph configured for [role].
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

  /// Builds a widget displaying [role], using [data] when provided or this
  /// icon set's glyph for [role] otherwise.
  ///
  /// Delegates to [builder] if non-null, or returns an [Icon] sized to [size]
  /// and tinted with [color].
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

  /// Creates a copy of this icon set with the given fields replaced.
  ///
  /// Pass `null` explicitly for [builder] to clear it; omit it to preserve the
  /// existing builder.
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
    Object? builder = _unset,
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
    builder: _opt(builder, this.builder),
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

/// Design-system tokens consumed by table widgets to derive default styling.
///
/// Supplied to descendant tables through [MzTableTheme] via
/// [MzTableThemeData.tokens] or [MzTableThemeData.fromTokens]. Material
/// applications can derive tokens automatically from [ThemeData] using
/// [MzMaterialTableTheme] or [mzTableTokensFromMaterial]. Without an enclosing
/// [MzTableTheme] carrying tokens, [MzTableTokens.of] resolves to
/// [MzTableTokens.fallback] (or [MzTableTokens.fallbackDark] when the ambient
/// platform brightness is [Brightness.dark]).
///
/// ```dart
/// MzTableTheme(
///   data: MzTableThemeData.fromTokens(
///     MzTableTokens(
///       colors: MzTableColors.neutral.copyWith(
///         primary: const Color(0xFF005AC1),
///       ),
///       density: MzTableDensity.compact,
///     ),
///   ),
///   child: table,
/// )
/// ```
///
/// See also:
///
///  * [MzTableThemeData.fromTokens], which converts tokens into a full table
///    theme.
///  * [MzTableTheme], which propagates tokens down the widget tree.
///  * [MzMaterialTableTheme], which derives tokens from Material [ThemeData].
@immutable
class MzTableTokens {
  /// Creates an [MzTableTokens] with optional token group overrides.
  ///
  /// Unspecified groups default to neutral light colors
  /// ([MzTableColors.neutral]), ambient typography, `4.0` spacing,
  /// [MzTableDensity.standard], default radii, default motion, and Material
  /// icon glyphs.
  const MzTableTokens({
    this.colors = MzTableColors.neutral,
    this.typography = const MzTableTypography(),
    this.spacing = 4,
    this.density = MzTableDensity.standard,
    this.radii = const MzTableRadii(),
    this.motion = const MzTableMotion(),
    this.icons = const MzTableIcons(),
  });

  /// Neutral light-mode fallback tokens.
  static const fallback = MzTableTokens();

  /// Neutral dark-mode fallback tokens using [MzTableColors.neutralDark].
  static const fallbackDark = MzTableTokens(colors: MzTableColors.neutralDark);

  /// Returns [MzTableThemeData.tokens] from the closest [MzTableTheme]
  /// ancestor enclosing [context], or `null` if none is set.
  ///
  /// Registers [context] as a dependent of the ancestor [MzTableTheme].
  static MzTableTokens? maybeOf(BuildContext context) =>
      MzTableTheme.maybeOf(context)?.tokens;

  /// Returns the effective [MzTableTokens] for [context].
  ///
  /// Uses [maybeOf] when available, otherwise falls back to
  /// [MzTableTokens.fallbackDark] when the ambient platform brightness is
  /// [Brightness.dark] or [MzTableTokens.fallback] otherwise.
  static MzTableTokens of(BuildContext context) =>
      MzTableTheme.maybeOf(context)?.tokens ?? mzAmbientTableTokensOf(context);

  /// The color palette tokens.
  final MzTableColors colors;

  /// The text style tokens.
  final MzTableTypography typography;

  /// The base spacing unit in logical pixels; table paddings and gaps scale as
  /// multiples of this value.
  ///
  /// Defaults to `4.0`.
  final double spacing;

  /// The layout density preset governing default row and header heights.
  ///
  /// Defaults to [MzTableDensity.standard].
  final MzTableDensity density;

  /// The corner radius tokens.
  final MzTableRadii radii;

  /// The animation duration and curve tokens.
  final MzTableMotion motion;

  /// The icon glyphs and optional widget builder.
  final MzTableIcons icons;

  /// Creates a copy of these tokens with the given groups replaced by the
  /// non-null argument values.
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

  /// Linearly interpolates between this token set and [other] at fraction [t].
  ///
  /// Returns `this` when [other] is `null` or `identical(this, other)`.
  /// Interpolates [colors], [typography], [spacing] (clamped to be
  /// non-negative), [radii], and [motion]; [density] and [icons] switch at
  /// `t < 0.5`.
  MzTableTokens lerp(MzTableTokens? other, double t) {
    if (other == null || identical(this, other)) return this;
    return MzTableTokens(
      colors: MzTableColors.lerp(colors, other.colors, t),
      typography: MzTableTypography.lerp(typography, other.typography, t),
      spacing: lerpDouble(
        spacing,
        other.spacing,
        t,
      )!.clamp(0.0, double.infinity),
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

/// Returns the neutral fallback [MzTableTokens] matching the ambient platform
/// brightness of [context], ignoring any enclosing [MzTableTheme].
@internal
MzTableTokens mzAmbientTableTokensOf(BuildContext context) =>
    MediaQuery.maybePlatformBrightnessOf(context) == Brightness.dark
    ? MzTableTokens.fallbackDark
    : MzTableTokens.fallback;
