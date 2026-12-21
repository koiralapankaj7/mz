// How a timeline looks: its style and the theme that gives it.

import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/mz_table.dart' show MzTableColors, MzTableTokens;

const Object _unset = Object();
T? _opt<T>(Object? value, T? current) =>
    identical(value, _unset) ? current : value as T?;
double? _optDouble(Object? value, double? current) =>
    identical(value, _unset) ? current : (value as num?)?.toDouble();

const Color _kDarkInk = Color(0xFF1D1F22);
const Color _kPureBlack = Color(0xFF000000);
const Color _kPureWhite = Color(0xFFFFFFFF);

/// Computes the WCAG 2.1 contrast ratio between [a] and [b] (1.0 to 21.0),
/// compositing translucent colours over [backdrop] (defaulting to white).
@internal
double mzTimelineContrastRatio(Color a, Color b, {Color? backdrop}) {
  final base = backdrop ?? _kPureWhite;
  final ea = a.a < 1.0 ? Color.alphaBlend(a, base) : a;
  final eb = b.a < 1.0 ? Color.alphaBlend(b, base) : b;
  final la = ea.computeLuminance();
  final lb = eb.computeLuminance();
  final lighter = la > lb ? la : lb;
  final darker = la > lb ? lb : la;
  return (lighter + 0.05) / (darker + 0.05);
}

/// Whether [color] (composited over [backdrop] when translucent) is dark, so
/// that light ink yields stronger contrast.
@internal
bool mzTimelineIsDarkColor(Color color, {Color? backdrop}) {
  final bg = color.a < 1.0
      ? Color.alphaBlend(color, backdrop ?? _kPureWhite)
      : color;
  final luminance = bg.computeLuminance();
  return (luminance + 0.05) * (luminance + 0.05) <= 0.15;
}

/// Returns an ink colour guaranteed to achieve WCAG AA (>= 4.5:1) contrast
/// over [fill] (composited over [backdrop] when translucent).
///
/// Keeps [preferred] when it already achieves >= 4.5:1 over [fill]; otherwise
/// selects a dark or white ink maximizing WCAG contrast.
@internal
Color mzTimelineContrastInk(Color fill, {Color? preferred, Color? backdrop}) {
  final bg = fill.a < 1.0
      ? Color.alphaBlend(fill, backdrop ?? _kPureWhite)
      : fill;
  if (preferred != null) {
    final effPref = preferred.a < 1.0
        ? Color.alphaBlend(preferred, bg)
        : preferred;
    if (mzTimelineContrastRatio(effPref, bg) >= 4.5) return preferred;
  }
  final cWhite = mzTimelineContrastRatio(_kPureWhite, bg);
  final cDark = mzTimelineContrastRatio(_kDarkInk, bg);
  if (cDark >= cWhite && cDark >= 4.5) return _kDarkInk;
  if (cWhite >= 4.5 && cWhite >= mzTimelineContrastRatio(_kPureBlack, bg)) {
    return _kPureWhite;
  }
  final cBlack = mzTimelineContrastRatio(_kPureBlack, bg);
  return cBlack >= cWhite ? _kPureBlack : _kPureWhite;
}

/// Adjusts [fill] toward [target] (and if needed toward high-contrast ink)
/// until its WCAG contrast ratio against [surface] is at least [minRatio].
@internal
Color mzTimelineEnsureSurfaceContrast(
  Color fill,
  Color surface,
  Color target, {
  double minRatio = 3.0,
}) {
  final opaqueSurface = surface.a < 1.0
      ? Color.alphaBlend(surface, _kPureWhite)
      : surface;
  final effectiveFill = fill.a < 1.0
      ? Color.alphaBlend(fill, opaqueSurface)
      : fill;
  if (mzTimelineContrastRatio(effectiveFill, opaqueSurface) >= minRatio) {
    return fill;
  }
  final effectiveTarget = target.a < 1.0
      ? Color.alphaBlend(target, opaqueSurface)
      : target;
  final goal =
      mzTimelineContrastRatio(effectiveTarget, opaqueSurface) >= minRatio
      ? effectiveTarget
      : mzTimelineContrastInk(opaqueSurface);
  var lo = 0.0;
  var hi = 1.0;
  for (var i = 0; i < 12; i++) {
    final mid = (lo + hi) / 2;
    final candidate = Color.lerp(effectiveFill, goal, mid)!;
    if (mzTimelineContrastRatio(candidate, opaqueSurface) >= minRatio) {
      hi = mid;
    } else {
      lo = mid;
    }
  }
  return Color.lerp(effectiveFill, goal, hi)!;
}

/// How a timeline looks: its grid, bars, header, lanes and dependency
/// lines.
///
/// Like Flutter's component themes, every field is nullable and a null
/// field takes its value from the defaults. The defaults derive from the
/// shared design tokens ([MzTimelineThemeData.fromTokens] of
/// [MzTableTokens.of]), so timelines follow the app's light or dark theme.
///
/// Put one in an [MzTimelineTheme] and every timeline below that is not
/// given a style of its own uses it. Only its non-null fields replace the
/// defaults, so `MzTimelineTheme(data: MzTimelineThemeData(barHeight: 16))`
/// changes the bar height and keeps the colours of the tokens. A Material
/// app can keep it in `ThemeData.extensions` instead, as an
/// `MzTimelineThemeExtension` that an `MzMaterialTimelineTheme` above the
/// timelines hands down (`package:mz_table/timeline_material.dart`), which
/// animates with the app theme.
/// [MzTimelineThemeData.of] returns the resolved style in scope, with every
/// field set.
@immutable
class MzTimelineThemeData with Diagnosticable {
  /// Creates a style. Null fields take their value from the style it is
  /// merged onto: the defaults derived from the design tokens in scope
  /// (see [MzTimelineThemeData.of]).
  const MzTimelineThemeData({
    this.gridColor,
    this.majorGridColor,
    this.weekendColor,
    this.todayColor,
    this.barColor,
    this.barHeight,
    this.barRadius,
    this.barTextStyle,
    this.progressColor,
    this.progressTrackColor,
    this.baselineColor,
    this.headerColor,
    this.headerTextStyle,
    this.headerMinorTextStyle,
    this.laneColor,
    this.laneTextStyle,
    this.linkColor,
    this.linkConflictColor,
    this.linkCriticalColor,
    this.linkWidth,
  }) : assert(
         barHeight == null || (barHeight > 0 && barHeight < double.infinity),
         'barHeight must be finite and positive, got $barHeight',
       ),
       assert(
         barRadius == null || (barRadius >= 0 && barRadius < double.infinity),
         'barRadius must be finite and non-negative, got $barRadius',
       ),
       assert(
         linkWidth == null || (linkWidth > 0 && linkWidth < double.infinity),
         'linkWidth must be finite and positive, got $linkWidth',
       );

  /// A complete style from the shared design tokens: the grid, text and
  /// lines in shades of [MzTableColors.onSurface], bars and lanes tinted
  /// with [MzTableColors.primary], today and the critical path in
  /// [MzTableColors.warning], progress in [MzTableColors.success] and
  /// conflicts in [MzTableColors.error], on [MzTableColors.surface]; the
  /// font is the tokens' caption style. Bars are 20 pixels high with a
  /// 4 pixel radius, and lines 1.5 pixels wide (2.0 in [highContrast]).
  factory MzTimelineThemeData.fromTokens(
    MzTableTokens tokens, {
    bool highContrast = false,
  }) {
    final colors = tokens.colors;
    final ink = colors.onSurface;
    TextStyle font(double size, Color color, [FontWeight? weight]) =>
        (tokens.typography.caption ?? const TextStyle()).copyWith(
          fontSize: size,
          color: color,
          fontWeight: weight,
          height: 1.2,
        );
    Color tint(double alpha) => Color.alphaBlend(
      colors.primary.withValues(alpha: alpha),
      colors.surface,
    );
    final barFill = mzTimelineEnsureSurfaceContrast(
      tint(highContrast ? 0.65 : 0.48),
      colors.surface,
      colors.primary,
      minRatio: highContrast ? 4.5 : 3.0,
    );
    final laneFill = highContrast
        ? mzTimelineEnsureSurfaceContrast(
            tint(0.32),
            colors.surface,
            colors.primary,
          )
        : tint(0.15);
    final barInk = mzTimelineContrastInk(
      barFill,
      preferred: ink,
      backdrop: colors.surface,
    );
    final laneInk = mzTimelineContrastInk(
      laneFill,
      preferred: ink,
      backdrop: colors.surface,
    );
    final baseline = mzTimelineEnsureSurfaceContrast(
      ink.withValues(alpha: highContrast ? 0.85 : 0.6),
      colors.surface,
      ink,
      minRatio: highContrast ? 4.5 : 3.0,
    );
    final link = mzTimelineEnsureSurfaceContrast(
      ink.withValues(alpha: highContrast ? 0.85 : 0.6),
      colors.surface,
      ink,
      minRatio: highContrast ? 4.5 : 3.0,
    );
    final progress = mzTimelineEnsureSurfaceContrast(
      colors.success,
      barFill,
      barInk,
      minRatio: highContrast ? 4.5 : 3.0,
    );
    return MzTimelineThemeData(
      gridColor: ink.withValues(alpha: highContrast ? 0.25 : 0.08),
      majorGridColor: ink.withValues(alpha: highContrast ? 0.48 : 0.16),
      weekendColor: ink.withValues(alpha: highContrast ? 0.12 : 0.04),
      todayColor: colors.warning,
      barColor: barFill,
      barHeight: 20,
      barRadius: 4,
      barTextStyle: font(12, barInk, FontWeight.w500),
      progressColor: progress,
      progressTrackColor: ink.withValues(alpha: highContrast ? 0.45 : 0.2),
      baselineColor: baseline,
      headerColor: colors.surface,
      headerTextStyle: font(12, ink, FontWeight.w600),
      headerMinorTextStyle: font(
        11,
        highContrast ? ink : ink.withValues(alpha: 0.72),
      ),
      laneColor: laneFill,
      laneTextStyle: font(11, laneInk),
      linkColor: link,
      linkConflictColor: colors.error,
      linkCriticalColor: colors.warning,
      linkWidth: highContrast ? 2.0 : 1.5,
    );
  }

  /// The resolved style in scope at [context], with every field set: the
  /// defaults derived from the ambient design tokens
  /// ([MzTimelineThemeData.fromTokens] of [MzTableTokens.of], adapted for
  /// [MediaQuery.maybeHighContrastOf]) merged with the nearest
  /// [MzTimelineTheme], if any.
  // An inherited lookup, like Theme.of.
  // ignore: prefer_constructors_over_static_methods
  static MzTimelineThemeData of(BuildContext context) {
    // Made again on each lookup, as `MzTableTheme.of` and `Theme.of`
    // resolve theirs: whoever keeps the style keeps it while its inputs
    // are the same (§1 of the design, R12), with no cache here.
    final local = context
        .dependOnInheritedWidgetOfExactType<MzTimelineTheme>()
        ?.data;
    final highContrast = MediaQuery.maybeHighContrastOf(context) ?? false;
    final defaults = MzTimelineThemeData.fromTokens(
      MzTableTokens.of(context),
      highContrast: highContrast,
    );
    return local == null ? defaults : defaults.merge(local);
  }

  /// The complete style of the neutral light tokens
  /// ([MzTimelineThemeData.fromTokens] of [MzTableTokens.fallback]), used where
  /// no context is at hand.
  @internal
  static final MzTimelineThemeData fallback = MzTimelineThemeData.fromTokens(
    MzTableTokens.fallback,
  );

  /// Whether every field is set (as in a style from [MzTimelineThemeData.of],
  /// [MzTimelineThemeData.fromTokens]).
  bool get isComplete =>
      gridColor != null &&
      majorGridColor != null &&
      weekendColor != null &&
      todayColor != null &&
      barColor != null &&
      barHeight != null &&
      barRadius != null &&
      barTextStyle != null &&
      progressColor != null &&
      progressTrackColor != null &&
      baselineColor != null &&
      headerColor != null &&
      headerTextStyle != null &&
      headerMinorTextStyle != null &&
      laneColor != null &&
      laneTextStyle != null &&
      linkColor != null &&
      linkConflictColor != null &&
      linkCriticalColor != null &&
      linkWidth != null;

  /// Lines between the narrowest header units.
  final Color? gridColor;

  /// Lines between the widest header units.
  final Color? majorGridColor;

  /// Shading of non-working days.
  final Color? weekendColor;

  /// Today's line and label.
  final Color? todayColor;

  /// Bars without their own colour.
  final Color? barColor;

  /// Height of a bar.
  final double? barHeight;

  /// Corner radius of a bar.
  final double? barRadius;

  /// Text on and beside bars.
  final TextStyle? barTextStyle;

  /// The done part of a progress line.
  final Color? progressColor;

  /// The rest of a progress line.
  final Color? progressTrackColor;

  /// The planned dates' line.
  final Color? baselineColor;

  /// The header's background.
  final Color? headerColor;

  /// Labels of the header's widest units.
  final TextStyle? headerTextStyle;

  /// Labels of the header's other units.
  final TextStyle? headerMinorTextStyle;

  /// Spans in header lanes without their own colour.
  final Color? laneColor;

  /// Text in header lanes.
  final TextStyle? laneTextStyle;

  /// Dependency lines (`MzTimelineLinks`).
  final Color? linkColor;

  /// Dependency lines whose dates don't fit (the next item starts before
  /// the one it waits for ends).
  final Color? linkConflictColor;

  /// Dependency lines on the critical path.
  final Color? linkCriticalColor;

  /// Width of dependency lines; critical ones are a pixel wider.
  final double? linkWidth;

  /// This style with the non-null fields of [other] replacing its own.
  ///
  /// Text styles are merged ([TextStyle.merge]), so an [other] text style
  /// that only sets a font size keeps this style's colour. Returns this
  /// style when [other] is null.
  MzTimelineThemeData merge(MzTimelineThemeData? other) {
    if (other == null || identical(other, this)) return this;
    TextStyle? text(TextStyle? a, TextStyle? b) => a?.merge(b) ?? b;
    return MzTimelineThemeData(
      gridColor: other.gridColor ?? gridColor,
      majorGridColor: other.majorGridColor ?? majorGridColor,
      weekendColor: other.weekendColor ?? weekendColor,
      todayColor: other.todayColor ?? todayColor,
      barColor: other.barColor ?? barColor,
      barHeight: other.barHeight ?? barHeight,
      barRadius: other.barRadius ?? barRadius,
      barTextStyle: text(barTextStyle, other.barTextStyle),
      progressColor: other.progressColor ?? progressColor,
      progressTrackColor: other.progressTrackColor ?? progressTrackColor,
      baselineColor: other.baselineColor ?? baselineColor,
      headerColor: other.headerColor ?? headerColor,
      headerTextStyle: text(headerTextStyle, other.headerTextStyle),
      headerMinorTextStyle: text(
        headerMinorTextStyle,
        other.headerMinorTextStyle,
      ),
      laneColor: other.laneColor ?? laneColor,
      laneTextStyle: text(laneTextStyle, other.laneTextStyle),
      linkColor: other.linkColor ?? linkColor,
      linkConflictColor: other.linkConflictColor ?? linkConflictColor,
      linkCriticalColor: other.linkCriticalColor ?? linkCriticalColor,
      linkWidth: other.linkWidth ?? linkWidth,
    );
  }

  /// A copy with the given fields replaced.
  ///
  /// Pass `null` explicitly for any field to clear it; omit it to keep the
  /// current value.
  MzTimelineThemeData copyWith({
    Object? gridColor = _unset,
    Object? majorGridColor = _unset,
    Object? weekendColor = _unset,
    Object? todayColor = _unset,
    Object? barColor = _unset,
    Object? barHeight = _unset,
    Object? barRadius = _unset,
    Object? barTextStyle = _unset,
    Object? progressColor = _unset,
    Object? progressTrackColor = _unset,
    Object? baselineColor = _unset,
    Object? headerColor = _unset,
    Object? headerTextStyle = _unset,
    Object? headerMinorTextStyle = _unset,
    Object? laneColor = _unset,
    Object? laneTextStyle = _unset,
    Object? linkColor = _unset,
    Object? linkConflictColor = _unset,
    Object? linkCriticalColor = _unset,
    Object? linkWidth = _unset,
  }) => MzTimelineThemeData(
    gridColor: _opt(gridColor, this.gridColor),
    majorGridColor: _opt(majorGridColor, this.majorGridColor),
    weekendColor: _opt(weekendColor, this.weekendColor),
    todayColor: _opt(todayColor, this.todayColor),
    barColor: _opt(barColor, this.barColor),
    barHeight: _optDouble(barHeight, this.barHeight),
    barRadius: _optDouble(barRadius, this.barRadius),
    barTextStyle: _opt(barTextStyle, this.barTextStyle),
    progressColor: _opt(progressColor, this.progressColor),
    progressTrackColor: _opt(progressTrackColor, this.progressTrackColor),
    baselineColor: _opt(baselineColor, this.baselineColor),
    headerColor: _opt(headerColor, this.headerColor),
    headerTextStyle: _opt(headerTextStyle, this.headerTextStyle),
    headerMinorTextStyle: _opt(headerMinorTextStyle, this.headerMinorTextStyle),
    laneColor: _opt(laneColor, this.laneColor),
    laneTextStyle: _opt(laneTextStyle, this.laneTextStyle),
    linkColor: _opt(linkColor, this.linkColor),
    linkConflictColor: _opt(linkConflictColor, this.linkConflictColor),
    linkCriticalColor: _opt(linkCriticalColor, this.linkCriticalColor),
    linkWidth: _optDouble(linkWidth, this.linkWidth),
  );

  /// Interpolates between this style and [other] (a theme animation).
  MzTimelineThemeData lerp(MzTimelineThemeData? other, double t) {
    if (other == null || identical(this, other) || !t.isFinite) return this;
    // A theme animation ends on lerp(a, b, 1): it must be b, not b with
    // the colours only this style sets faded to transparent.
    if (t == 0) return this;
    if (t == 1) return other;
    Color? c(Color? a, Color? b) => Color.lerp(a, b, t);
    double? d(double? a, double? b, double min) =>
        switch (lerpDouble(a, b, t)) {
          final v? when v.isFinite => v < min ? min : v,
          _ => null,
        };
    TextStyle? s(TextStyle? a, TextStyle? b) => TextStyle.lerp(a, b, t);
    return MzTimelineThemeData(
      gridColor: c(gridColor, other.gridColor),
      majorGridColor: c(majorGridColor, other.majorGridColor),
      weekendColor: c(weekendColor, other.weekendColor),
      todayColor: c(todayColor, other.todayColor),
      barColor: c(barColor, other.barColor),
      barHeight: d(barHeight, other.barHeight, 1e-6),
      barRadius: d(barRadius, other.barRadius, 0),
      barTextStyle: s(barTextStyle, other.barTextStyle),
      progressColor: c(progressColor, other.progressColor),
      progressTrackColor: c(progressTrackColor, other.progressTrackColor),
      baselineColor: c(baselineColor, other.baselineColor),
      headerColor: c(headerColor, other.headerColor),
      headerTextStyle: s(headerTextStyle, other.headerTextStyle),
      headerMinorTextStyle: s(headerMinorTextStyle, other.headerMinorTextStyle),
      laneColor: c(laneColor, other.laneColor),
      laneTextStyle: s(laneTextStyle, other.laneTextStyle),
      linkColor: c(linkColor, other.linkColor),
      linkConflictColor: c(linkConflictColor, other.linkConflictColor),
      linkCriticalColor: c(linkCriticalColor, other.linkCriticalColor),
      linkWidth: d(linkWidth, other.linkWidth, 1e-6),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MzTimelineThemeData &&
          other.gridColor == gridColor &&
          other.majorGridColor == majorGridColor &&
          other.weekendColor == weekendColor &&
          other.todayColor == todayColor &&
          other.barColor == barColor &&
          other.barHeight == barHeight &&
          other.barRadius == barRadius &&
          other.barTextStyle == barTextStyle &&
          other.progressColor == progressColor &&
          other.progressTrackColor == progressTrackColor &&
          other.baselineColor == baselineColor &&
          other.headerColor == headerColor &&
          other.headerTextStyle == headerTextStyle &&
          other.headerMinorTextStyle == headerMinorTextStyle &&
          other.laneColor == laneColor &&
          other.laneTextStyle == laneTextStyle &&
          other.linkColor == linkColor &&
          other.linkConflictColor == linkConflictColor &&
          other.linkCriticalColor == linkCriticalColor &&
          other.linkWidth == linkWidth;

  @override
  int get hashCode => Object.hash(
    gridColor,
    majorGridColor,
    weekendColor,
    todayColor,
    barColor,
    barHeight,
    barRadius,
    barTextStyle,
    progressColor,
    progressTrackColor,
    baselineColor,
    headerColor,
    headerTextStyle,
    headerMinorTextStyle,
    laneColor,
    laneTextStyle,
    linkColor,
    linkConflictColor,
    linkCriticalColor,
    linkWidth,
  );

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    void color(String name, Color? value) =>
        properties.add(ColorProperty(name, value, defaultValue: null));
    void number(String name, double? value) =>
        properties.add(DoubleProperty(name, value, defaultValue: null));
    void text(String name, TextStyle? value) => properties.add(
      DiagnosticsProperty<TextStyle>(name, value, defaultValue: null),
    );
    color('gridColor', gridColor);
    color('majorGridColor', majorGridColor);
    color('weekendColor', weekendColor);
    color('todayColor', todayColor);
    color('barColor', barColor);
    number('barHeight', barHeight);
    number('barRadius', barRadius);
    text('barTextStyle', barTextStyle);
    color('progressColor', progressColor);
    color('progressTrackColor', progressTrackColor);
    color('baselineColor', baselineColor);
    color('headerColor', headerColor);
    text('headerTextStyle', headerTextStyle);
    text('headerMinorTextStyle', headerMinorTextStyle);
    color('laneColor', laneColor);
    text('laneTextStyle', laneTextStyle);
    color('linkColor', linkColor);
    color('linkConflictColor', linkConflictColor);
    color('linkCriticalColor', linkCriticalColor);
    number('linkWidth', linkWidth);
  }
}

/// Applies an [MzTimelineThemeData] to the timelines in [child]
/// ([MzTimelineThemeData.of]); a timeline's own `style` goes over it.
class MzTimelineTheme extends InheritedTheme {
  /// Applies [data] to the timelines in [child].
  const MzTimelineTheme({required this.data, required super.child, super.key});

  /// The style.
  final MzTimelineThemeData data;

  @override
  Widget wrap(BuildContext context, Widget child) =>
      MzTimelineTheme(data: data, child: child);

  @override
  bool updateShouldNotify(MzTimelineTheme oldWidget) => data != oldWidget.data;

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(DiagnosticsProperty<MzTimelineThemeData>('data', data));
  }
}
