import 'package:material_ui/material_ui.dart';
import 'package:mz_table/src/timeline/mz_timeline_theme.dart';

/// A timeline style kept in a Material [ThemeData.extensions], so that it
/// switches and animates with the app's light and dark themes.
///
/// [MzMaterialTimelineTheme] gives it to the timelines below it (as an
/// [MzTimelineTheme]). Only its non-null fields replace the defaults, so
/// `MzTimelineThemeExtension(MzTimelineThemeData(barHeight: 16))` changes the
/// bar height and keeps the colours.
@immutable
class MzTimelineThemeExtension
    extends ThemeExtension<MzTimelineThemeExtension> {
  /// Keeps [data] in a Material theme.
  const MzTimelineThemeExtension(this.data);

  /// The timeline style.
  final MzTimelineThemeData data;

  @override
  MzTimelineThemeExtension copyWith({MzTimelineThemeData? data}) =>
      MzTimelineThemeExtension(data ?? this.data);

  @override
  MzTimelineThemeExtension lerp(MzTimelineThemeExtension? other, double t) =>
      other == null ? this : MzTimelineThemeExtension(data.lerp(other.data, t));

  @override
  bool operator ==(Object other) =>
      other is MzTimelineThemeExtension && other.data == data;

  @override
  int get hashCode => data.hashCode;
}

/// Gives the timelines in [child] a style derived from the ambient Material
/// [Theme] (layered with any [MzTimelineThemeExtension] in
/// [ThemeData.extensions], under any [MzTimelineTheme] already in scope);
/// and provides timeline styles from a Material theme ([fromTheme]).
///
/// As `MzMaterialTableTheme` does for tables (the two go together in
/// `MaterialApp.builder`): the timeline itself reads only
/// [MzTimelineTheme], and this widget turns the Material theme into it,
/// even when no explicit [MzTimelineThemeExtension] is registered.
class MzMaterialTimelineTheme extends StatelessWidget {
  /// Gives the timelines in [child] the theme's timeline style.
  const MzMaterialTimelineTheme({required this.child, super.key});

  /// An app-wide [MzMaterialTimelineTheme], for `MaterialApp.builder`.
  static Widget builder(BuildContext context, Widget? child) =>
      MzMaterialTimelineTheme(child: child ?? const SizedBox.shrink());

  /// The subtree.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final highContrast = MediaQuery.maybeHighContrastOf(context) ?? false;
    final extension = theme.extension<MzTimelineThemeExtension>();
    final base = fromTheme(theme, highContrast: highContrast);
    final resolved = extension == null ? base : base.merge(extension.data);
    final ambient = context
        .dependOnInheritedWidgetOfExactType<MzTimelineTheme>()
        ?.data;
    return MzTimelineTheme(
      data: ambient == null ? resolved : resolved.merge(ambient),
      child: child,
    );
  }

  /// A complete style from [theme]'s colour scheme and its small body
  /// text (whose size and colour are replaced), adapted for [highContrast]
  /// and meeting WCAG AA contrast minimums.
  static MzTimelineThemeData fromTheme(
    ThemeData theme, {
    bool highContrast = false,
  }) {
    final scheme = theme.colorScheme;
    final ink = scheme.onSurface;
    TextStyle font(double size, Color color, [FontWeight? weight]) =>
        (theme.textTheme.bodySmall ?? const TextStyle()).copyWith(
          fontSize: size,
          color: color,
          fontWeight: weight,
          height: 1.2,
        );
    final barFill = mzTimelineEnsureSurfaceContrast(
      scheme.primaryContainer,
      scheme.surface,
      scheme.primary,
      minRatio: highContrast ? 4.5 : 3.0,
    );
    final laneFill = highContrast
        ? mzTimelineEnsureSurfaceContrast(
            scheme.secondaryContainer,
            scheme.surface,
            scheme.secondary,
          )
        : scheme.secondaryContainer;
    final barInk = mzTimelineContrastInk(
      barFill,
      preferred: scheme.onPrimaryContainer,
      backdrop: scheme.surface,
    );
    final laneInk = mzTimelineContrastInk(
      laneFill,
      preferred: scheme.onSecondaryContainer,
      backdrop: scheme.surface,
    );
    final minSurfaceRatio = highContrast ? 4.5 : 3.0;
    final baseline = mzTimelineEnsureSurfaceContrast(
      ink.withValues(alpha: highContrast ? 0.85 : 0.6),
      scheme.surface,
      ink,
      minRatio: minSurfaceRatio,
    );
    final link = mzTimelineEnsureSurfaceContrast(
      ink.withValues(alpha: highContrast ? 0.85 : 0.6),
      scheme.surface,
      ink,
      minRatio: minSurfaceRatio,
    );
    final today = mzTimelineEnsureSurfaceContrast(
      scheme.tertiary,
      scheme.surface,
      ink,
      minRatio: minSurfaceRatio,
    );
    final linkConflict = mzTimelineEnsureSurfaceContrast(
      scheme.error,
      scheme.surface,
      ink,
      minRatio: minSurfaceRatio,
    );
    final linkCritical = mzTimelineEnsureSurfaceContrast(
      scheme.tertiary,
      scheme.surface,
      ink,
      minRatio: minSurfaceRatio,
    );
    return MzTimelineThemeData(
      gridColor: ink.withValues(alpha: highContrast ? 0.25 : 0.08),
      majorGridColor: ink.withValues(alpha: highContrast ? 0.48 : 0.16),
      weekendColor: ink.withValues(alpha: highContrast ? 0.12 : 0.04),
      todayColor: today,
      barColor: barFill,
      barHeight: 20,
      barRadius: 4,
      barTextStyle: font(12, barInk, FontWeight.w500),
      progressColor: scheme.primary,
      progressTrackColor: ink.withValues(alpha: highContrast ? 0.45 : 0.2),
      baselineColor: baseline,
      headerColor: scheme.surface,
      headerTextStyle: font(
        12,
        highContrast ? ink : scheme.onSurfaceVariant,
        FontWeight.w600,
      ),
      headerMinorTextStyle: font(
        11,
        highContrast ? ink : scheme.onSurfaceVariant,
      ),
      laneColor: laneFill,
      laneTextStyle: font(11, laneInk),
      linkColor: link,
      linkConflictColor: linkConflict,
      linkCriticalColor: linkCritical,
      linkWidth: highContrast ? 2.0 : 1.5,
    );
  }
}
