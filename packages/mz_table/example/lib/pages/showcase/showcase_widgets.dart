// Pieces of the screens around the table: the page bar, the search
// and filter row, the pager footer, status dots and avatars. They are plain
// Material widgets; only the table comes from mz_table.

import 'package:flutter/material.dart';
import 'package:mz_slivers/mz_slivers.dart' show MzDropEdge;
import 'package:mz_table/material.dart';
import 'package:mz_table/mz_table.dart';

// ---- Design tokens ----------------------------------------------------------
//
// The design files share one design system ("OMNI", Construct PM 2.0): its
// colour variables (OMNI/sys/light|dark/*, OMNI/status/*, OMNI/icon/*) and
// type scale (Roboto: body/large 16/24, title/medium 16/24 Medium, label/large
// 14/20 Medium ...). Tables are built on a 16px grid: 16px row padding, a
// 32px gap between cells (16px each side of a column here), 72px rows, a
// 76px header (84px with two-line labels), 56px group rows, 16px corners.

/// The OMNI colour roles of one brightness.
@immutable
class ShowcaseColors {
  const ShowcaseColors({
    required this.primary,
    required this.onPrimary,
    required this.primaryContainer,
    required this.onPrimaryContainer,
    required this.secondary,
    required this.secondaryContainer,
    required this.tertiary,
    required this.tertiaryContainer,
    required this.error,
    required this.onError,
    required this.surface,
    required this.surfaceBright,
    required this.surfaceContainerLowest,
    required this.surfaceContainerLow,
    required this.surfaceContainer,
    required this.surfaceContainerHigh,
    required this.surfaceContainerHighest,
    required this.surfaceVariant,
    required this.onSurface,
    required this.onSurfaceVariant,
    required this.outline,
    required this.outlineVariant,
    required this.inverseSurface,
    required this.onInverseSurface,
    required this.selected,
    required this.brightness,
  });

  final Color primary;
  final Color onPrimary;
  final Color primaryContainer;
  final Color onPrimaryContainer;
  final Color secondary;
  final Color secondaryContainer;
  final Color tertiary;
  final Color tertiaryContainer;
  final Color error;
  final Color onError;

  /// Page background.
  final Color surface;

  /// Group rows ("surface-bright").
  final Color surfaceBright;

  /// Table rows (white in light mode).
  final Color surfaceContainerLowest;

  /// Header and footer rows.
  final Color surfaceContainerLow;
  final Color surfaceContainer;
  final Color surfaceContainerHigh;
  final Color surfaceContainerHighest;

  /// Tag chips.
  final Color surfaceVariant;
  final Color onSurface;

  /// Muted labels ("Status", "Cost Code"), checkbox outlines.
  final Color onSurfaceVariant;
  final Color outline;

  /// Row lines, table outline, chip borders.
  final Color outlineVariant;
  final Color inverseSurface;
  final Color onInverseSurface;

  /// Selected rows ("OMNI/sys/light/selected").
  final Color selected;
  final Brightness brightness;

  /// OMNI/sys/light/*.
  static const light = ShowcaseColors(
    primary: Color(0xFF006495),
    onPrimary: Color(0xFFFFFFFF),
    primaryContainer: Color(0xFFCBE6FF),
    onPrimaryContainer: Color(0xFF001E30),
    secondary: Color(0xFF50606F),
    secondaryContainer: Color(0xFFD4E4F6),
    tertiary: Color(0xFF66587B),
    tertiaryContainer: Color(0xFFECDCFF),
    error: Color(0xFFBA1A1A),
    onError: Color(0xFFFFFFFF),
    surface: Color(0xFFF9F9FC),
    surfaceBright: Color(0xFFF9F9FC),
    surfaceContainerLowest: Color(0xFFFFFFFF),
    surfaceContainerLow: Color(0xFFF3F3F6),
    surfaceContainer: Color(0xFFEDEEF1),
    surfaceContainerHigh: Color(0xFFE8E8EB),
    surfaceContainerHighest: Color(0xFFE2E2E5),
    surfaceVariant: Color(0xFFDEE3EA),
    onSurface: Color(0xFF1A1C1E),
    onSurfaceVariant: Color(0xFF41474D),
    outline: Color(0xFF72787E),
    outlineVariant: Color(0xFFC1C7CE),
    inverseSurface: Color(0xFF2F3133),
    onInverseSurface: Color(0xFFF0F0F3),
    selected: Color(0xFFE1EFFF),
    brightness: Brightness.light,
  );

  /// OMNI/sys/dark/* (the Meetings file's dark frames). The design has no
  /// dark "selected" or highest container; those two follow the scale.
  static const dark = ShowcaseColors(
    primary: Color(0xFF8FCDFF),
    onPrimary: Color(0xFF003450),
    primaryContainer: Color(0xFF004B71),
    onPrimaryContainer: Color(0xFFCBE6FF),
    secondary: Color(0xFFB8C8D9),
    secondaryContainer: Color(0xFF394856),
    tertiary: Color(0xFFD0BFE7),
    tertiaryContainer: Color(0xFF4D4162),
    error: Color(0xFFFFB4AB),
    onError: Color(0xFF690005),
    surface: Color(0xFF111416),
    surfaceBright: Color(0xFF37393C),
    surfaceContainerLowest: Color(0xFF0C0E11),
    surfaceContainerLow: Color(0xFF1A1C1E),
    surfaceContainer: Color(0xFF1E2022),
    surfaceContainerHigh: Color(0xFF282A2D),
    surfaceContainerHighest: Color(0xFF333538),
    surfaceVariant: Color(0xFF41474D),
    onSurface: Color(0xFFC6C6C9),
    onSurfaceVariant: Color(0xFFC1C7CE),
    outline: Color(0xFF8B9198),
    outlineVariant: Color(0xFF41474D),
    inverseSurface: Color(0xFFE2E2E5),
    onInverseSurface: Color(0xFF2F3133),
    selected: Color(0xFF1C3A50),
    brightness: Brightness.dark,
  );

  /// The roles for the ambient brightness.
  static ShowcaseColors of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? dark : light;

  /// The roles as a Material colour scheme.
  ColorScheme get scheme => ColorScheme(
    brightness: brightness,
    primary: primary,
    onPrimary: onPrimary,
    primaryContainer: primaryContainer,
    onPrimaryContainer: onPrimaryContainer,
    secondary: secondary,
    onSecondary: onPrimary,
    secondaryContainer: secondaryContainer,
    onSecondaryContainer: onSurface,
    tertiary: tertiary,
    onTertiary: onPrimary,
    tertiaryContainer: tertiaryContainer,
    onTertiaryContainer: onSurface,
    error: error,
    onError: onError,
    surface: surface,
    onSurface: onSurface,
    onSurfaceVariant: onSurfaceVariant,
    surfaceBright: surfaceBright,
    surfaceContainerLowest: surfaceContainerLowest,
    surfaceContainerLow: surfaceContainerLow,
    surfaceContainer: surfaceContainer,
    surfaceContainerHigh: surfaceContainerHigh,
    surfaceContainerHighest: surfaceContainerHighest,
    outline: outline,
    outlineVariant: outlineVariant,
    inverseSurface: inverseSurface,
    onInverseSurface: onInverseSurface,
    inversePrimary: brightness == Brightness.light
        ? const Color(0xFF8FCDFF)
        : const Color(0xFF006495),
  );
}

/// The OMNI status tones: a container fill (OMNI/status/*) and an icon /
/// outline colour (OMNI/icon/*).
enum ShowcaseTone {
  green(
    Color(0xFFCDECC8),
    Color(0xFF178C15),
    Color(0xFF33612C),
    Color(0xFF76E065),
  ),
  blue(
    Color(0xFFC8DFEC),
    Color(0xFF15618C),
    Color(0xFF2C4D61),
    Color(0xFF65B8E0),
  ),
  red(
    Color(0xFFFEDBDE),
    Color(0xFFBA1A1A),
    Color(0xFF593235),
    Color(0xFFFFB4AB),
  ),
  yellow(
    Color(0xFFECE6C8),
    Color(0xFF8C7915),
    Color(0xFF61582C),
    Color(0xFFE0CD65),
  ),
  grey(
    Color(0xFFE2E2E2),
    Color(0xFF545454),
    Color(0xFF3D3D3D),
    Color(0xFFBDBDBD),
  ),
  cobalt(
    Color(0xFFDBE3FE),
    Color(0xFF15308C),
    Color(0xFF3E4E87),
    Color(0xFF849CF3),
  );

  const ShowcaseTone(this._fill, this._icon, this._darkFill, this._darkIcon);

  final Color _fill;
  final Color _icon;
  final Color _darkFill;
  final Color _darkIcon;

  bool _dark(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark;

  /// The container fill (status pill, status dot).
  Color fill(BuildContext context) => _dark(context) ? _darkFill : _fill;

  /// The icon colour (status dot outline, check / cross icons).
  Color icon(BuildContext context) => _dark(context) ? _darkIcon : _icon;
}

/// The OMNI type scale (Roboto, no letter spacing).
abstract final class ShowcaseText {
  /// The bundled Roboto with its Medium and Bold faces.
  static const family = 'ShowcaseRoboto';

  /// body/large: cells.
  static const body = TextStyle(
    fontFamily: family,
    fontSize: 16,
    height: 24 / 16,
    fontWeight: FontWeight.w400,
    letterSpacing: 0,
  );

  /// title/medium: header labels, group values.
  static const title = TextStyle(
    fontFamily: family,
    fontSize: 16,
    height: 24 / 16,
    fontWeight: FontWeight.w500,
    letterSpacing: 0,
  );

  /// title/large: page bar title.
  static const titleLarge = TextStyle(
    fontFamily: family,
    fontSize: 22,
    height: 28 / 22,
    fontWeight: FontWeight.w400,
    letterSpacing: 0,
  );

  /// body/medium.
  static const bodyMedium = TextStyle(
    fontFamily: family,
    fontSize: 14,
    height: 20 / 14,
    fontWeight: FontWeight.w400,
    letterSpacing: 0,
  );

  /// body/small: subtitles (company under a name).
  static const bodySmall = TextStyle(
    fontFamily: family,
    fontSize: 12,
    height: 16 / 12,
    fontWeight: FontWeight.w400,
    letterSpacing: 0,
  );

  /// label/large: chips, buttons.
  static const label = TextStyle(
    fontFamily: family,
    fontSize: 14,
    height: 20 / 14,
    fontWeight: FontWeight.w500,
    letterSpacing: 0,
  );

  /// label/medium.
  static const labelMedium = TextStyle(
    fontFamily: family,
    fontSize: 12,
    height: 16 / 12,
    fontWeight: FontWeight.w500,
    letterSpacing: 0,
  );

  /// label/small: count badges.
  static const labelSmall = TextStyle(
    fontFamily: family,
    fontSize: 11,
    height: 16 / 11,
    fontWeight: FontWeight.w500,
    letterSpacing: 0,
  );
}

final Map<(Brightness, VisualDensity), ThemeData> _showcaseThemes = {};

/// The Material theme of the screens for [brightness].
ThemeData showcaseThemeData(Brightness brightness, VisualDensity density) =>
    _showcaseThemes[(brightness, density)] ??= () {
      final colors = brightness == Brightness.dark
          ? ShowcaseColors.dark
          : ShowcaseColors.light;
      const text = TextTheme(
        displayLarge: TextStyle(fontSize: 57, height: 64 / 57),
        displayMedium: TextStyle(fontSize: 45, height: 52 / 45),
        displaySmall: TextStyle(fontSize: 36, height: 44 / 36),
        headlineLarge: TextStyle(fontSize: 32, height: 40 / 32),
        headlineMedium: TextStyle(fontSize: 28, height: 36 / 28),
        headlineSmall: TextStyle(fontSize: 24, height: 32 / 24),
        titleLarge: ShowcaseText.titleLarge,
        titleMedium: ShowcaseText.title,
        titleSmall: ShowcaseText.label,
        bodyLarge: ShowcaseText.body,
        bodyMedium: ShowcaseText.bodyMedium,
        bodySmall: ShowcaseText.bodySmall,
        labelLarge: ShowcaseText.label,
        labelMedium: ShowcaseText.labelMedium,
        labelSmall: ShowcaseText.labelSmall,
      );
      return ThemeData(
        colorScheme: colors.scheme,
        fontFamily: ShowcaseText.family,
        visualDensity: density,
        scaffoldBackgroundColor: colors.surface,
        textTheme: text.apply(
          fontFamily: ShowcaseText.family,
          bodyColor: colors.onSurface,
          displayColor: colors.onSurface,
        ),
      );
    }();

/// Puts its [child] in the look: the OMNI colours and type, and the
/// [MzTableTokens] tokens derived from them (the gallery's density and icons
/// kept). The gallery's light / dark switch picks the OMNI light or dark
/// roles.
class ShowcaseTheme extends StatelessWidget {
  const ShowcaseTheme({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context);
    final theme = showcaseThemeData(base.brightness, base.visualDensity);
    final ambient = MzTableTokens.of(context);
    return Theme(
      data: theme,
      child: MzTableTheme.merge(
        data: MzTableThemeData(
          tokens: mzTableTokensFromMaterial(theme)
              .copyWith(density: ambient.density, icons: ambient.icons),
        ),
        child: DefaultTextStyle.merge(
          style: theme.textTheme.bodyLarge,
          child: child,
        ),
      ),
    );
  }
}

/// The table look (Figma: OMNI tables): white rows with an
/// outline-variant line between them, a surface-container-low header with
/// Medium 16/24 labels, a 16px rounded outline, 16px of padding at each
/// side of every cell, 18px checkboxes with a 2px outline, and the sorted
/// header in primary with a 16px arrow right after the label.
MzTableThemeData showcaseTableTheme(
  BuildContext context, {
  double rowHeight = 72,
  double headerHeight = 76,
  double groupHeight = 56,
  double footerHeight = 60,
  bool alwaysShowScrollbars = true,
  bool pinnedDivider = false,
}) {
  final c = ShowcaseColors.of(context);
  final line = BorderSide(color: c.outlineVariant);
  final header = MzRowDecoration(color: c.surfaceContainerLow);
  return MzTableThemeData(
    color: c.surfaceContainerLowest,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: line,
    ),
    dataRowHeight: rowHeight,
    rowTextStyle: WidgetStatePropertyAll(
      ShowcaseText.body.copyWith(color: c.onSurface),
    ),
    headerTheme: MzTableRowThemeData(
      height: headerHeight,
      decoration: header,
      textStyle: ShowcaseText.title.copyWith(color: c.onSurface),
    ),
    footerTheme: MzTableRowThemeData(
      height: footerHeight,
      decoration: header,
      textStyle: ShowcaseText.title.copyWith(color: c.onSurface),
    ),
    groupTheme: MzTableRowThemeData(
      height: groupHeight,
      decoration: MzRowDecoration(color: c.surfaceBright),
      textStyle: ShowcaseText.title.copyWith(color: c.onSurface),
    ),
    // With [pinnedDivider], scroll area columns end at a 1px outline-variant
    // line with a soft 6px shadow over the scrolling columns, scrolled or
    // not (the IT'S LOG and Forecasting designs).
    border: MzTableBorder(
      row: line,
      header: line,
      footer: line,
      pinned: pinnedDivider ? line : null,
    ),
    // 16px each side of a cell (the design's 32px gap between cells).
    cellStyle: MzCellStyle.from(
      padding: const EdgeInsets.symmetric(horizontal: 16),
    ),
    rowDecoration: WidgetStateProperty.fromMap({
      WidgetState.selected: MzRowDecoration(color: c.selected),
    }),
    selectionCheckbox: MzCheckboxStyle(
      size: 18,
      radius: 2,
      borderWidth: 2,
      activeColor: c.primary,
      checkColor: c.onPrimary,
      borderColor: c.onSurfaceVariant,
    ),
    // The design: the horizontal scrollbar stays visible whenever columns
    // are cut off, without hovering first.
    scrollbars: MzTableScrollbars(thumbVisibility: alwaysShowScrollbars),
    headerCellTheme: MzTableHeaderCellThemeData(
      style: MzCellStyle.from(
        padding: const EdgeInsets.symmetric(horizontal: 8),
      ),
      sortIconPosition: MzSortIconPosition.afterLabel,
      sortIconColor: c.primary,
      sortIconSize: 16,
      labelStyle: MzHeaderLabelStyle(sorted: TextStyle(color: c.primary)),
    ),
    pinTheme: MzTablePinThemeData(
      shadow: pinnedDivider
          ? const MzPinShadow(
              color: Color(0x1F000000),
              visibility: MzPinShadowVisibility.always,
              trailing: false,
            )
          : null,
    ),
    toggleTheme: MzTableToggleThemeData(
      iconColor: c.onSurfaceVariant,
      iconSize: 24,
    ),
  );
}

/// Width of a column whose content is [content] wide in the design: the
/// content and 16px each side.
double showcaseColumnWidth(double content) => content + 32;

/// The light-blue page bar (64px, primary-container) with a title
/// (title/large) and actions.
class ShowcasePageBar extends StatelessWidget {
  const ShowcasePageBar({
    required this.title,
    this.actions = const [],
    this.leading,
    this.titleWidget,
    super.key,
  });

  final String title;
  final List<Widget> actions;

  /// In place of the [title] text (breadcrumbs).
  final Widget? titleWidget;

  /// Before the title (a back arrow).
  final Widget? leading;

  static double _measureSpan(InlineSpan span, TextScaler scaler) {
    final painter = TextPainter(
      text: span,
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  static double _measureText(String text, TextStyle style, TextScaler scaler) =>
      _measureSpan(TextSpan(text: text, style: style), scaler);

  static double _actionWidth(
    Widget action,
    TextScaler scaler,
    TextStyle defaultStyle,
  ) => switch (action) {
    ShowcaseButton(:final label, :final icon) =>
      2 +
          16 +
          (icon == null ? 0 : 18 + 8) +
          _measureText(label, ShowcaseText.label, scaler) +
          24 +
          4,
    Text(:final data?, :final style, :final textScaler) => _measureText(
      data,
      defaultStyle.merge(style),
      textScaler ?? scaler,
    ),
    Text(:final textSpan?, :final style, :final textScaler) => _measureSpan(
      TextSpan(style: defaultStyle.merge(style), children: [textSpan]),
      textScaler ?? scaler,
    ),
    IconButton() => 48,
    _ => 140 * scaler.scale(1),
  };

  @override
  Widget build(BuildContext context) {
    final c = ShowcaseColors.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final defaultStyle = DefaultTextStyle.of(context).style;
    final titlePart =
        titleWidget ??
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: ShowcaseText.titleLarge.copyWith(color: c.onSurface),
        );
    final titleRow = Row(
      spacing: 16,
      children: [
        ?leading,
        Expanded(child: titlePart),
      ],
    );
    return Container(
      constraints: const BoxConstraints(minHeight: 64),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      color: c.primaryContainer,
      alignment: AlignmentDirectional.centerStart,
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (actions.isEmpty) return titleRow;
          var actionsWidth = 12.0 * (actions.length - 1);
          for (final action in actions) {
            actionsWidth += _actionWidth(action, scaler, defaultStyle);
          }
          final titleMinWidth =
              (leading != null ? 64.0 : 0.0) +
              _measureText(
                title,
                ShowcaseText.titleLarge,
                scaler,
              ).clamp(120.0, 260.0) +
              16.0;
          if (constraints.maxWidth < 720) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                titleRow,
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: actions,
                ),
              ],
            );
          }
          if (titleMinWidth + actionsWidth <= constraints.maxWidth) {
            return Row(
              spacing: 16,
              children: [
                ?leading,
                Expanded(child: titlePart),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 12,
                  children: actions,
                ),
              ],
            );
          }
          return Row(
            spacing: 16,
            children: [
              ?leading,
              Expanded(child: titlePart),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: (constraints.maxWidth - titleMinWidth).clamp(
                    0,
                    constraints.maxWidth,
                  ),
                ),
                child: Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: actions,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// A page bar button: filled (primary) or outlined (primary label on a
/// primary outline), 40px, fully rounded, label/large, 18px icon.
class ShowcaseButton extends StatelessWidget {
  const ShowcaseButton({
    required this.label,
    this.icon,
    this.filled = false,
    this.tonal = false,
    this.onPressed,
    super.key,
  });

  final String label;
  final IconData? icon;
  final bool filled;

  /// Secondary-container fill (the design's tonal buttons).
  final bool tonal;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final c = ShowcaseColors.of(context);
    final fg = filled ? c.onPrimary : c.primary;
    final style = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size(0, 40)),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      padding: const WidgetStatePropertyAll(
        EdgeInsetsDirectional.only(start: 16, end: 24, top: 8, bottom: 8),
      ),
      textStyle: const WidgetStatePropertyAll(ShowcaseText.label),
      foregroundColor: WidgetStatePropertyAll(fg),
      iconColor: WidgetStatePropertyAll(fg),
      iconSize: const WidgetStatePropertyAll(18),
      backgroundColor: WidgetStatePropertyAll(
        filled
            ? c.primary
            : tonal
            ? c.secondaryContainer
            : Colors.transparent,
      ),
      side: WidgetStatePropertyAll(
        filled || tonal ? BorderSide.none : BorderSide(color: c.primary),
      ),
      shape: const WidgetStatePropertyAll(StadiumBorder()),
    );
    return TextButton.icon(
      style: style,
      onPressed: onPressed ?? () {},
      icon: icon == null ? null : Icon(icon),
      label: Text(label),
    );
  }
}

/// What a toolbar chip does: opens a menu (a caret), searches (a
/// magnifier), picks dates (a calendar) or toggles (a check when on).
enum ShowcaseChipKind { dropdown, search, date, toggle }

/// One chip of the search and filter row.
@immutable
class ShowcaseFilter {
  const ShowcaseFilter(
    this.label, {
    this.kind = ShowcaseChipKind.dropdown,
    this.icon,
    this.count = 0,
    this.selected = false,
  });

  /// A field searched by name ("Location 🔍").
  const ShowcaseFilter.search(this.label)
    : kind = ShowcaseChipKind.search,
      icon = null,
      count = 0,
      selected = false;

  /// A date range ("Date Created 📅").
  const ShowcaseFilter.date(this.label)
    : kind = ShowcaseChipKind.date,
      icon = null,
      count = 0,
      selected = false;

  /// The grouping picker.
  const ShowcaseFilter.grouping()
    : label = 'Grouping',
      kind = ShowcaseChipKind.dropdown,
      icon = Icons.category_outlined,
      count = 0,
      selected = false;

  /// The column chooser.
  const ShowcaseFilter.columns()
    : label = 'Columns',
      kind = ShowcaseChipKind.dropdown,
      icon = Icons.view_column_outlined,
      count = 0,
      selected = false;

  final String label;
  final ShowcaseChipKind kind;

  /// A leading icon.
  final IconData? icon;

  /// Active filter count, as a badge after the label (none for 0).
  final int count;

  /// A toggle chip that is on.
  final bool selected;
}

/// The design's "suggestion / filter chip": 40px, surface-variant with an
/// outline-variant border, 8px corners, label/large, 18px icons.
class ShowcaseChip extends StatelessWidget {
  const ShowcaseChip(this.filter, {this.onPressed, super.key});

  final ShowcaseFilter filter;
  final VoidCallback? onPressed;

  static const _iconSize = 18.0;

  /// The chip's width for [filter] (to lay the row out without building).
  static double widthOf(ShowcaseFilter filter, TextScaler scaler) {
    final painter = TextPainter(
      text: TextSpan(text: filter.label, style: ShowcaseText.label),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    final text = painter.width;
    painter.dispose();
    final leading = filter.icon != null || filter.selected;
    final hasTrailing = filter.kind != ShowcaseChipKind.toggle;
    return 2 + // border
        (leading ? 8 + _iconSize + 8 : 16) +
        text +
        (filter.count > 0 ? 4 + 16 : 0) +
        (hasTrailing ? 8 + _iconSize + 8 : 16);
  }

  @override
  Widget build(BuildContext context) {
    final c = ShowcaseColors.of(context);
    final trailing = switch (filter.kind) {
      ShowcaseChipKind.dropdown => Icons.arrow_drop_down,
      ShowcaseChipKind.search => Icons.search,
      ShowcaseChipKind.date => Icons.calendar_month_outlined,
      ShowcaseChipKind.toggle => null,
    };
    final leading = filter.selected ? Icons.check : filter.icon;
    return Material(
      color: filter.selected ? c.selected : c.surfaceVariant,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: c.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPressed ?? () {},
        child: SizedBox(
          height: 40,
          child: Padding(
            padding: EdgeInsetsDirectional.only(
              start: leading == null ? 16 : 8,
              end: trailing == null ? 16 : 8,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 8,
              children: [
                if (leading != null)
                  Icon(leading, size: _iconSize, color: c.onSurface),
                Flexible(
                  child: Text(
                    filter.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ShowcaseText.label.copyWith(color: c.onSurface),
                  ),
                ),
                if (filter.count > 0) ...[
                  const SizedBox(width: 0),
                  ShowcaseBadge(filter.count),
                ],
                if (trailing != null)
                  Icon(
                    trailing,
                    size: _iconSize,
                    color: trailing == Icons.arrow_drop_down
                        ? c.onSurface
                        : c.primary,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The search and filter row: view toggle and a search bar that takes the
/// room the chips leave (at least 360px), then the chips; when they do
/// not fit beside it the chips wrap under it (the design's medium
/// breakpoint).
class ShowcaseSearchRow extends StatelessWidget {
  const ShowcaseSearchRow({
    required this.hint,
    required this.filters,
    this.onSearch,
    this.leading = const [],
    this.trailing = const [],
    this.trailingWidth,
    this.padding = const EdgeInsets.only(top: 24, bottom: 24),
    super.key,
  });

  final String hint;
  final List<ShowcaseFilter> filters;
  final ValueChanged<String>? onSearch;

  /// Before the search bar (the view toggle).
  final List<Widget> leading;

  /// After the chips (a saved-view picker, a settings button).
  final List<Widget> trailing;

  /// The total width of [trailing], for the one-line check; with
  /// trailing widgets and no width the chips always wrap.
  final double? trailingWidth;
  final EdgeInsets padding;

  /// Widths of [leading] widgets the row knows ([ShowcaseViewToggle]).
  static double _widthOf(Widget w) => w is ShowcaseViewToggle ? 96 : 0;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final search = ShowcaseSearchBar(hint: hint, onChanged: onSearch);
    final chips = [for (final f in filters) ShowcaseChip(f)];
    return Padding(
      padding: padding,
      child: LayoutBuilder(
        builder: (context, constraints) {
          var chipsWidth = 0.0;
          for (final f in filters) {
            chipsWidth += ShowcaseChip.widthOf(f, scaler) + 8;
          }
          for (final w in leading) {
            chipsWidth += _widthOf(w) + 8;
          }
          final trailingWidth = trailing.isEmpty
              ? 0.0
              : (this.trailingWidth ?? double.infinity) + 8 * trailing.length;
          final oneLine =
              constraints.maxWidth - chipsWidth - trailingWidth >= 360;
          if (oneLine) {
            return Row(
              spacing: 8,
              children: [
                ...leading,
                Expanded(child: search),
                ...chips,
                ...trailing,
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              Row(
                spacing: 8,
                children: [
                  ...leading,
                  Expanded(child: search),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [...chips, ...trailing],
              ),
            ],
          );
        },
      ),
    );
  }
}

/// The search bar: 40px, surface-container-high, fully rounded, a 24px
/// magnifier and the hint in on-surface-variant body/large.
class ShowcaseSearchBar extends StatelessWidget {
  const ShowcaseSearchBar({required this.hint, this.onChanged, super.key});

  final String hint;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    final c = ShowcaseColors.of(context);
    return SizedBox(
      height: 40,
      child: TextField(
        onChanged: onChanged,
        style: ShowcaseText.body.copyWith(color: c.onSurface),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: ShowcaseText.body.copyWith(color: c.onSurfaceVariant),
          prefixIcon: Padding(
            padding: const EdgeInsetsDirectional.only(start: 12, end: 8),
            child: Icon(Icons.search, size: 24, color: c.onSurfaceVariant),
          ),
          prefixIconConstraints: const BoxConstraints(minWidth: 44),
          filled: true,
          fillColor: c.surfaceContainerHigh,
          contentPadding: const EdgeInsetsDirectional.only(end: 16),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(28),
            borderSide: BorderSide.none,
          ),
        ),
      ),
    );
  }
}

/// List / grid view toggle: a 96x40 segmented button, the list segment
/// selected (OMNI selected fill), 18px icons.
class ShowcaseViewToggle extends StatelessWidget {
  const ShowcaseViewToggle({super.key});

  @override
  Widget build(BuildContext context) {
    final c = ShowcaseColors.of(context);
    Widget segment(IconData icon, {required bool start}) => Expanded(
      child: Container(
        decoration: BoxDecoration(
          color: start ? c.selected : null,
          border: Border.all(color: c.outlineVariant),
          borderRadius: BorderRadiusDirectional.horizontal(
            start: start ? const Radius.circular(100) : Radius.zero,
            end: start ? Radius.zero : const Radius.circular(100),
          ),
        ),
        alignment: Alignment.center,
        child: Icon(icon, size: 18, color: c.onSurface),
      ),
    );
    return SizedBox(
      width: 96,
      height: 40,
      child: Row(
        children: [
          segment(Icons.list_alt, start: true),
          segment(Icons.grid_on, start: false),
        ],
      ),
    );
  }
}

/// "< [1] of 17 pages >" and "Showing [10] items per page".
class ShowcasePager extends StatelessWidget {
  const ShowcasePager({
    required this.page,
    required this.pageCount,
    required this.pageSize,
    required this.onPage,
    required this.onPageSize,
    super.key,
  });

  final int page;
  final int pageCount;
  final int pageSize;
  final ValueChanged<int> onPage;
  final ValueChanged<int> onPageSize;

  @override
  Widget build(BuildContext context) {
    final c = ShowcaseColors.of(context);
    final style = ShowcaseText.body.copyWith(color: c.onSurface);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: DefaultTextStyle.merge(
        style: style,
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 24,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: const Icon(Icons.chevron_left),
                  onPressed: page > 0 ? () => onPage(page - 1) : null,
                ),
                _Box('${page + 1}'),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    'of $pageCount pages',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.chevron_right),
                  onPressed: page < pageCount - 1
                      ? () => onPage(page + 1)
                      : null,
                ),
              ],
            ),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text('Showing '),
                DropdownButton<int>(
                  value: pageSize,
                  style: style,
                  underline: const SizedBox.shrink(),
                  items: [
                    for (final size in const [10, 25, 50])
                      DropdownMenuItem(value: size, child: Text('$size')),
                  ],
                  onChanged: (v) => onPageSize(v!),
                ),
                const Text(' items per page'),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Box extends StatelessWidget {
  const _Box(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    width: 40,
    height: 40,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      border: Border.all(color: ShowcaseColors.of(context).outline),
      borderRadius: BorderRadius.circular(4),
    ),
    child: Text(text),
  );
}

/// A status: a 24px dot in the tone's fill with a 1px ring in its icon
/// colour, 8px, then the label (body/large).
class ShowcaseStatus extends StatelessWidget {
  const ShowcaseStatus({required this.label, required this.tone, super.key});

  final String label;
  final ShowcaseTone tone;

  @override
  Widget build(BuildContext context) => Row(
    spacing: 8,
    children: [
      ShowcaseStatusDot(tone),
      Flexible(
        child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
    ],
  );
}

/// The 24px status dot of [ShowcaseStatus].
class ShowcaseStatusDot extends StatelessWidget {
  const ShowcaseStatusDot(this.tone, {this.size = 24, super.key});

  final ShowcaseTone tone;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: tone.fill(context),
      border: Border.all(color: tone.icon(context)),
    ),
  );
}

/// A person: a 40px avatar (initials; the design uses photos) then the
/// name, and an optional [subtitle] (body/small, on-surface-variant)
/// under it.
class ShowcasePerson extends StatelessWidget {
  const ShowcasePerson(
    this.name, {
    this.maxLines = 1,
    this.subtitle,
    this.avatarSize = 40,
    super.key,
  });

  final String name;
  final int maxLines;
  final String? subtitle;
  final double avatarSize;

  @override
  Widget build(BuildContext context) {
    final c = ShowcaseColors.of(context);
    final initials = name
        .split(RegExp(r'[\s-]+'))
        .where((w) => w.isNotEmpty)
        .take(2)
        .map((w) => w[0])
        .join();
    final hue = (name.hashCode % 360).toDouble();
    final dark = c.brightness == Brightness.dark;
    final label = Text(
      name,
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
    );
    return Row(
      spacing: 8,
      children: [
        Container(
          width: avatarSize,
          height: avatarSize,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: HSLColor.fromAHSL(1, hue, 0.35, dark ? 0.35 : 0.8).toColor(),
          ),
          child: Text(
            initials,
            style: ShowcaseText.label.copyWith(color: c.onSurface),
          ),
        ),
        Flexible(
          child: subtitle == null
              ? label
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    label,
                    Text(
                      subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ShowcaseText.bodySmall.copyWith(
                        color: c.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
        ),
      ],
    );
  }
}

const _showcaseMonths = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// "Jul 23, 2023".
String showcaseDate(DateTime d) {
  final day = d.day.toString().padLeft(2, '0');
  return '${_showcaseMonths[d.month - 1]} $day, ${d.year}';
}

final _showcaseDateText = RegExp(r'^([A-Za-z]{3})\s+(\d{1,2}),?\s+(\d{4})$');

/// Reads [showcaseDate] text ("Jul 23, 2023", month case ignored) or an ISO
/// date; null for blank text. Throws a [FormatException] for other text.
DateTime? parseShowcaseDate(String text) {
  final trimmed = text.trim();
  final match = _showcaseDateText.firstMatch(trimmed);
  if (match == null) return MzColumnType.parseIsoDate(trimmed);
  final name = match.group(1)!.toLowerCase();
  final month = _showcaseMonths.indexWhere((m) => m.toLowerCase() == name) + 1;
  final day = int.parse(match.group(2)!);
  final year = int.parse(match.group(3)!);
  final date = DateTime(year, month, day);
  if (month == 0 || date.month != month || date.day != day) {
    throw FormatException('Not a date: $text');
  }
  return date;
}

/// "125,000.00".
String showcaseMoney(num value, {int decimals = 2}) {
  final fixed = value.toStringAsFixed(decimals);
  final parts = fixed.split('.');
  final whole = parts[0].replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => ',',
  );
  return parts.length > 1 ? '$whole.${parts[1]}' : whole;
}

/// One resizable width per column id, the page's own: a resize the user
/// ends keeps its widths here ([resizing]) and the page builds its columns
/// again with them.
class ShowcaseSizers {
  final Map<Object, double> _widths = {};

  /// The width of the column stored under [id], [initial] until a resize.
  MzColumnWidth width(Object id, double initial, {double min = 80}) =>
      MzColumnWidth.resizable(
        _widths[id] ?? initial,
        minExtent: min,
        maxExtent: 800,
      );

  /// The resize settings: the end of a resize keeps the new widths (under
  /// [keyOf] of each column id, the id itself by default), then
  /// [rebuild]s the page's columns.
  MzColumnResizing resizing(
    VoidCallback rebuild, {
    Object Function(Object id)? keyOf,
  }) => MzColumnResizing(
    onResize: (event) {
      if (event is! MzColumnResizeEnd || event.cancelled) return;
      for (final MapEntry(:key, :value) in event.widths.entries) {
        _widths[keyOf?.call(key) ?? key] = value;
      }
      rebuild();
    },
  );
}

/// A filled, fully rounded status pill: the tone's fill, 40px high, as
/// wide as its cell, the label centred in body/large.
class ShowcasePill extends StatelessWidget {
  const ShowcasePill({
    required this.label,
    required this.tone,
    this.trailing,
    super.key,
  });

  final String label;
  final ShowcaseTone tone;

  /// After the label (a dropdown caret while editing).
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Container(
    height: 40,
    padding: const EdgeInsets.all(8),
    decoration: BoxDecoration(
      color: tone.fill(context),
      borderRadius: BorderRadius.circular(28),
    ),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      spacing: 4,
      children: [
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: ShowcaseText.body.copyWith(
              color: ShowcaseColors.of(context).onSurface,
            ),
          ),
        ),
        ?trailing,
      ],
    ),
  );
}

/// A count badge (OMNI badge): a 16px primary circle with the count in
/// label/small; nothing for zero.
class ShowcaseBadge extends StatelessWidget {
  const ShowcaseBadge(this.count, {this.size = 16, super.key});
  final int count;

  /// Diameter (the Meetings tables use 24).
  final double size;

  @override
  Widget build(BuildContext context) {
    if (count == 0) return const SizedBox.shrink();
    final c = ShowcaseColors.of(context);
    return Container(
      constraints: BoxConstraints(minWidth: size, minHeight: size),
      padding: EdgeInsets.symmetric(horizontal: size > 16 ? 6 : 3),
      decoration: BoxDecoration(
        color: c.primary,
        borderRadius: BorderRadius.circular(size / 2),
      ),
      // As wide as the count, not the cell.
      child: Center(
        widthFactor: 1,
        heightFactor: 1,
        child: Text(
          '$count',
          style:
              (size > 16 ? ShowcaseText.labelMedium : ShowcaseText.labelSmall)
                  .copyWith(color: c.onPrimary),
        ),
      ),
    );
  }
}

/// The dark-blue contextual bar that replaces the page bar while rows are
/// selected: "✕  N Selected" (title/large) and outlined bulk actions.
class ShowcaseSelectionBar extends StatelessWidget {
  const ShowcaseSelectionBar({
    required this.count,
    required this.onClear,
    required this.actions,
    this.icons = const {},
    this.showClear = false,
    super.key,
  });

  final int count;

  /// Clears the selection ([showClear]'s button, Escape).
  final VoidCallback onClear;

  /// Label → action; a null action shows disabled.
  final Map<String, VoidCallback?> actions;

  /// Label → the icon before it (Figma: 18px).
  final Map<String, IconData> icons;

  /// A close button before the count (the designs have none; the header
  /// checkbox clears).
  final bool showClear;

  @override
  Widget build(BuildContext context) {
    final c = ShowcaseColors.of(context);
    final fg = c.onPrimary;
    return Container(
      height: 64,
      padding: EdgeInsetsDirectional.only(start: showClear ? 4 : 28, end: 16),
      color: c.primary,
      child: LayoutBuilder(
        builder: (context, constraints) => Row(
          children: [
            if (showClear) ...[
              IconButton(
                tooltip: 'Clear selection',
                icon: Icon(Icons.close, color: fg),
                onPressed: onClear,
              ),
              const SizedBox(width: 4),
            ],
            Expanded(
              child: Text(
                '$count Selected',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: ShowcaseText.titleLarge.copyWith(color: fg),
              ),
            ),
            if (actions.isNotEmpty)
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: (constraints.maxWidth - (showClear ? 160 : 120))
                      .clamp(0, constraints.maxWidth),
                ),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  reverse: true,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final MapEntry(:key, :value) in actions.entries)
                        Padding(
                          padding: const EdgeInsetsDirectional.only(start: 16),
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: fg,
                              disabledForegroundColor: fg.withValues(
                                alpha: 0.38,
                              ),
                              minimumSize: const Size(0, 40),
                              textStyle: ShowcaseText.label,
                              iconSize: 18,
                              padding: EdgeInsetsDirectional.only(
                                start: icons.containsKey(key) ? 16 : 24,
                                end: 24,
                              ),
                              side: BorderSide(color: fg),
                            ),
                            onPressed: value,
                            icon: icons[key] == null ? null : Icon(icons[key]),
                            label: Text(key),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The chip that follows the pointer while rows are dragged
/// ([MzRowReordering.feedbackBuilder]), such as "Move 5 Lines Here".
class ShowcaseDragChip extends StatelessWidget {
  const ShowcaseDragChip({required this.label, super.key});

  /// What the drop will do.
  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Padding(
        padding: const EdgeInsetsDirectional.only(start: 8),
        child: Material(
          elevation: 6,
          color: scheme.inverseSurface,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.drag_handle,
                  size: 18,
                  color: scheme.onInverseSurface,
                ),
                const SizedBox(width: 8),
                Text(label, style: TextStyle(color: scheme.onInverseSurface)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The dashed drop zone shown in place of an empty group's rows.
class ShowcaseDropZone extends StatelessWidget {
  const ShowcaseDropZone({required this.label, this.indent = 0, super.key});

  final String label;

  /// Space before the zone (to line it up inside a group card).
  final double indent;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(indent + 8, 8, 16, 8),
      child: CustomPaint(
        painter: _DashedBorderPainter(color: scheme.outline, radius: 8),
        child: Center(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: scheme.onSurfaceVariant),
          ),
        ),
      ),
    );
  }
}

/// Outlines the group a drag would land in with a dashed line and a tint
/// ([MzRowReordering.groupDropIndicator]).
class ShowcaseDashedDropIndicator extends MzDropIndicator {
  const ShowcaseDashedDropIndicator({required this.color, this.inset = 2});

  final Color color;

  /// How far the outline sits inside the group's edges.
  final double inset;

  @override
  void paint(
    Canvas canvas,
    Rect itemRect,
    MzDropEdge edge,
    AxisDirection axisDirection,
  ) {
    final rect = RRect.fromRectAndRadius(
      itemRect.deflate(inset),
      const Radius.circular(8),
    );
    canvas.drawRRect(rect, Paint()..color = color.withValues(alpha: 0.06));
    _paintDashed(canvas, rect, color, 1.5);
  }
}

class _DashedBorderPainter extends CustomPainter {
  const _DashedBorderPainter({required this.color, required this.radius});

  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) => _paintDashed(
    canvas,
    RRect.fromRectAndRadius(
      (Offset.zero & size).deflate(0.5),
      Radius.circular(radius),
    ),
    color,
    1,
  );

  @override
  bool shouldRepaint(_DashedBorderPainter old) =>
      old.color != color || old.radius != radius;
}

void _paintDashed(Canvas canvas, RRect rect, Color color, double width) {
  const dash = 6.0;
  const gap = 4.0;
  final paint = Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = width;
  final path = Path()..addRRect(rect);
  for (final metric in path.computeMetrics()) {
    for (var d = 0.0; d < metric.length; d += dash + gap) {
      canvas.drawPath(metric.extractPath(d, d + dash), paint);
    }
  }
}

/// A header label as the table draws one, with [padding] in place of its
/// 8px: for a column whose own [MzColumn.cellStyle] places it (the
/// design's columns with extra room before the content), or two-line,
/// end-aligned labels ([maxLines], [end]), or labels centred over
/// centred content ([center]).
WidgetBuilder showcaseHeader(
  String title, {
  bool end = false,
  bool center = false,
  int maxLines = 1,
  EdgeInsetsGeometry padding = const EdgeInsetsDirectional.only(end: 8),
}) =>
    (context) => Padding(
      padding: padding,
      child: Align(
        alignment: center
            ? AlignmentDirectional.center
            : end
            ? AlignmentDirectional.centerEnd
            : AlignmentDirectional.centerStart,
        widthFactor: 1,
        child: Text(
          title,
          maxLines: maxLines,
          textAlign: center
              ? TextAlign.center
              : end
              ? TextAlign.end
              : TextAlign.start,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );

/// Header cells of end-aligned columns (Figma: Size, amounts) keep the
/// label and its sort arrow together at the end; others keep the table's
/// arrangement. For [MzTableHeader.partsBuilder].
Widget? showcaseHeaderParts(BuildContext context, MzHeaderCellParts parts) {
  final sort = parts.sortIcon;
  if (sort == null ||
      parts.column.textAlignment != AlignmentDirectional.centerEnd) {
    return null;
  }
  return Row(
    mainAxisAlignment: MainAxisAlignment.end,
    children: [
      Flexible(child: parts.label),
      sort,
      ?parts.filterIcon,
      if (parts.menuShown) ?parts.menuButton,
    ],
  );
}

/// A cell style with [start] / [end] padding in place of the theme's
/// 16 / 16, and the cells' [alignment] and [textStyle].
MzCellStyle showcaseCellStyle({
  double start = 16,
  double end = 16,
  double top = 0,
  double bottom = 0,
  AlignmentGeometry? alignment,
  TextStyle? textStyle,
}) => MzCellStyle.from(
  padding: EdgeInsetsDirectional.only(
    start: start,
    end: end,
    top: top,
    bottom: bottom,
  ),
  alignment: alignment,
  textStyle: textStyle,
);

/// A group row's label (Figma: grouped tables): a muted [label] such as
/// "Status" or "Cost Code", 32px on the group's [value] and 16px on a
/// count badge.
class ShowcaseGroupLabel extends StatelessWidget {
  const ShowcaseGroupLabel({
    required this.label,
    required this.value,
    required this.count,
    super.key,
  });

  final String label;
  final String value;
  final int count;

  @override
  Widget build(BuildContext context) {
    final c = ShowcaseColors.of(context);
    // A spanned widget cell has no cell padding of its own: 16px here,
    // tightened when narrow (e.g. a phone at 1.5x text scale).
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 200;
        final lead = compact ? 8.0 : 16.0;
        final gap = compact ? 8.0 : 32.0;
        final badgeGap = compact ? 6.0 : 16.0;
        return Row(
          children: [
            SizedBox(width: lead),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: ShowcaseText.title.copyWith(
                  color: c.onSurfaceVariant,
                  fontWeight: FontWeight.w400,
                ),
              ),
            ),
            SizedBox(width: gap),
            Flexible(
              flex: 2,
              child: Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: ShowcaseText.title.copyWith(color: c.onSurface),
              ),
            ),
            SizedBox(width: badgeGap),
            ShowcaseBadge(count),
          ],
        );
      },
    );
  }
}

/// A group row's chevron in the leading gutter: up while the group is
/// open.
class ShowcaseGroupChevron extends StatelessWidget {
  const ShowcaseGroupChevron({required this.expanded, super.key});

  final bool expanded;

  @override
  Widget build(BuildContext context) => Center(
    child: Icon(
      expanded ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
      size: 24,
      color: ShowcaseColors.of(context).primary,
    ),
  );
}

/// The gutter column's header: expands or collapses every group.
class ShowcaseExpandAll extends StatelessWidget {
  const ShowcaseExpandAll({
    required this.listenable,
    required this.anyCollapsed,
    required this.setAllCollapsed,
    super.key,
  });

  /// Rebuilds the button when the groups' collapsed state changes.
  final Listenable listenable;
  final bool Function() anyCollapsed;
  final void Function({required bool collapsed}) setAllCollapsed;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: listenable,
    builder: (context, _) {
      final collapsed = anyCollapsed();
      return Center(
        child: IconButton(
          tooltip: collapsed ? 'Expand all' : 'Collapse all',
          iconSize: 24,
          color: ShowcaseColors.of(context).primary,
          icon: const Icon(Icons.unfold_more),
          onPressed: () => setAllCollapsed(collapsed: !collapsed),
        ),
      );
    },
  );
}

/// The design's grouped-table card: a group's rows in a white card inset
/// by the [gutter], outlined and rounded at its start corners.
MzGroupDecoration showcaseGroupCard(
  BuildContext context, {
  double gutter = 48,
}) {
  final c = ShowcaseColors.of(context);
  return MzGroupDecoration.card(
    color: c.surfaceContainerLowest,
    side: BorderSide(color: c.outlineVariant),
    borderRadius: const BorderRadiusDirectional.horizontal(
      start: Radius.circular(16),
    ),
    margin: EdgeInsetsDirectional.only(start: gutter),
    // The card's top edge is the only line under the group row (Figma).
    lineUnderGroupRow: false,
    // Keep the card's rounded top corners and outline visible while its
    // rows scroll under the pinned group row.
    followsPin: true,
  );
}

/// Header cells of end-aligned columns (Figma: Size, amounts) keep the
/// label and its sort arrow together at the end: their
/// [MzColumn.sortIconPosition]. Other columns keep the table's arrangement.
const MzSortIconPosition showcaseEndSortIcon = MzSortIconPosition.afterLabel;

/// The design's breadcrumbs in a page bar: earlier folders as primary
/// links, " / " between, the current folder last (title/large).
class ShowcaseBreadcrumbs extends StatelessWidget {
  const ShowcaseBreadcrumbs({required this.names, this.onOpen, super.key});

  final List<String> names;

  /// Opens the folder at an index before the last.
  final ValueChanged<int>? onOpen;

  @override
  Widget build(BuildContext context) {
    final c = ShowcaseColors.of(context);
    final style = ShowcaseText.titleLarge.copyWith(color: c.onSurface);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (i, name) in names.indexed) ...[
            if (i > 0)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  '/',
                  style: style.copyWith(color: c.onSurfaceVariant),
                ),
              ),
            if (i == names.length - 1)
              Text(name, maxLines: 1, style: style)
            else
              MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  onTap: onOpen == null ? null : () => onOpen!(i),
                  child: Text(name, style: style.copyWith(color: c.primary)),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

/// A yes / no mark (Figma: IT'S LOG Public, Meetings Minutes): a 24px
/// circle in the green or red tone with an 18px check or cross, centred.
class ShowcaseCheckMark extends StatelessWidget {
  const ShowcaseCheckMark({required this.value, super.key});

  final bool value;

  @override
  Widget build(BuildContext context) {
    final tone = value ? ShowcaseTone.green : ShowcaseTone.red;
    return Center(
      child: Container(
        width: 24,
        height: 24,
        decoration: BoxDecoration(
          color: tone.fill(context),
          shape: BoxShape.circle,
        ),
        child: Icon(
          value ? Icons.check : Icons.close,
          size: 18,
          color: tone.icon(context),
        ),
      ),
    );
  }
}
