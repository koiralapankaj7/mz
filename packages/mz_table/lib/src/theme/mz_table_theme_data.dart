/// @docImport 'package:flutter/material.dart';
/// @docImport 'package:mz_table/src/cells/mz_cell_geometry.dart';
/// @docImport 'package:mz_table/src/cells/mz_cell_marks.dart';
/// @docImport 'package:mz_table/src/editing/mz_cell_editors.dart';
/// @docImport 'package:mz_table/src/editing/mz_table_editing.dart';
/// @docImport 'package:mz_table/src/filtering/mz_table_filtering.dart';
/// @docImport 'package:mz_table/src/grouping/mz_table_group_panel.dart';
/// @docImport 'package:mz_table/src/grouping/mz_table_grouping.dart';
/// @docImport 'package:mz_table/src/material/mz_material_table_slots.dart';
/// @docImport 'package:mz_table/src/navigation/mz_table_navigation.dart';
/// @docImport 'package:mz_table/src/rows/mz_table_delegate.dart';
/// @docImport 'package:mz_table/src/rows/mz_table_tree.dart';
/// @docImport 'package:mz_table/src/selection/mz_table_selection.dart';
/// @docImport 'package:mz_table/src/table/mz_sliver_table.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
/// @docImport 'package:mz_table/src/theme/mz_animated_table_theme.dart';
/// @docImport 'package:mz_table/src/theme/mz_table_tokens.dart';
library;

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_slivers/mz_slivers.dart'
    show MzTreeGuideHighlight, MzTreeGuides;
import 'package:mz_table/src/cells/mz_cell_geometry.dart'
    show MzRowSpanAlignment;
import 'package:mz_table/src/cells/mz_cell_style.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/editing/mz_cell_editor_theme.dart';
import 'package:mz_table/src/editing/mz_table_editing.dart'
    show MzCellSavingPainter, MzCellSavingStyle;
import 'package:mz_table/src/header/mz_header_cell.dart';
import 'package:mz_table/src/pinning/mz_pin_shadow.dart';
import 'package:mz_table/src/pinning/mz_table_pinning.dart';
import 'package:mz_table/src/rows/mz_row_decoration.dart';
import 'package:mz_table/src/rows/mz_row_style.dart';
import 'package:mz_table/src/rows/mz_row_swiping.dart';
import 'package:mz_table/src/scrolling/mz_table_scrollbars.dart';
import 'package:mz_table/src/selection/mz_checkbox_column.dart';
import 'package:mz_table/src/theme/mz_table_border.dart';
import 'package:mz_table/src/theme/mz_table_style.dart';
import 'package:mz_table/src/theme/mz_table_theme.dart' show MzTableTheme;
import 'package:mz_table/src/theme/mz_table_tokens.dart'
    show
        MzTableColors,
        MzTableDensity,
        MzTableIconRole,
        MzTableIcons,
        MzTableTokens;

const Object _unset = Object();
T? _opt<T>(Object? value, T? current) =>
    identical(value, _unset) ? current : value as T?;
double? _optDouble(Object? value, double? current) =>
    identical(value, _unset) ? current : (value as num?)?.toDouble();

// ============================================================================
// MzTableTheme — table styling defaults
// ============================================================================
//
// [MzTable] and [MzSliverTable] read it; their own parameters take
// precedence, then the theme, then defaults derived from the design tokens
// ([MzTableTokens]).

/// Visual configuration and styling defaults for [MzTable] and
/// [MzSliverTable].
///
/// Controls surface appearance, row and band heights, row and cell
/// decorations, grid [border] lines, header cells, expand/collapse toggles,
/// selection checkboxes, swipe actions, cell editors, pinned regions, and
/// scrollbars.
///
/// Resolution follows most-specific-first precedence:
///
///  1. Per-table widget parameters (such as [MzTable.style]).
///  2. The nearest enclosing [MzTableTheme].
///  3. Defaults derived by [MzTableThemeData.fromTokens] from the active
///     [MzTableTokens] (either the nearest [MzTableTheme]'s [tokens], or the
///     ambient fallback from [MzTableTokens.of]).
///
/// Material applications can alternatively store this data in
/// [ThemeData.extensions] via [MzTableThemeExtension], which
/// [MzMaterialTableTheme] bridges into [MzTableTheme] and animates across
/// light and dark themes via [lerp].
///
/// ```dart
/// const tableTheme = MzTableThemeData(
///   dataRowHeight: 40,
///   border: MzTableBorder.horizontal(BorderSide(color: Color(0xFFD5D8DC))),
///   stripeDecoration: MzRowDecoration(color: Color(0xFFF8F9FA)),
/// );
/// ```
///
/// See also:
///
///  * [MzTableTheme], which applies this data to a widget subtree.
///  * [MzAnimatedTableTheme], which smoothly animates transitions between
///    [MzTableThemeData] instances.
///  * [MzTableTokens], the design tokens carried in [tokens].
@immutable
class MzTableThemeData with Diagnosticable {
  /// Creates an [MzTableThemeData] with optional visual overrides.
  ///
  /// Null fields fall back to token-derived defaults when resolved through
  /// [MzTableTheme.of].
  const MzTableThemeData({
    this.tokens,
    this.color,
    this.shape,
    this.elevation,
    this.shadowColor,
    this.dataRowHeight,
    this.headerTheme,
    this.footerTheme,
    this.bandTheme,
    this.groupTheme,
    this.filterRowTheme,
    this.groupPanelTheme,
    this.rowDecoration,
    this.stripeDecoration,
    this.rowTextStyle,
    this.cellTheme = const MzTableCellThemeData(),
    this.toggleTheme = const MzTableToggleThemeData(),
    this.selectionCheckbox,
    this.swipeActionTheme,
    this.editorTheme,
    this.cellStyle,
    this.headerCellTheme = const MzTableHeaderCellThemeData(),
    this.border,
    this.pinTheme = const MzTablePinThemeData(),
    this.scrollbars,
  });

  /// Creates an [MzTableThemeData] whose defaults are derived from [tokens].
  ///
  /// Populates row and cell state fills, contrast-adjusted 3:1 focus and
  /// selection rings, dirty/error/warning/info colors, fill-handle and flash
  /// styling, group panel styling, toggle and tree guide colors, selection
  /// checkbox styling, and pin shadows from [MzTableTokens.colors] and
  /// [MzTableTokens.motion], while leaving icon overrides unset so
  /// [MzTableIcons] from [tokens] applies. Non-standard
  /// [MzTableTokens.density] values also apply density-specific heights via
  /// [withDensity]; [MzTableDensity.standard] leaves explicit row heights
  /// unset so [defaultRowHeight] applies.
  factory MzTableThemeData.fromTokens(MzTableTokens tokens) {
    final colors = tokens.colors;
    final focusRing = _mzFocusRing(colors);
    final base = MzTableThemeData(
      tokens: tokens,
      shadowColor: colors.shadow.withValues(alpha: 0.2),
      rowDecoration: WidgetStateProperty.fromMap({
        WidgetState.selected: MzRowDecoration(
          color: colors.selection,
          border: BorderDirectional(
            start: BorderSide(color: focusRing, width: 3),
          ),
        ),
        // The focused row's ring, the focused cell's, the selected row's
        // bar, a checked box and a range's outline show at 3:1 on every row
        // fill (WCAG 1.4.11).
        WidgetState.focused: MzRowDecoration(
          color: colors.focus,
          border: Border.all(color: focusRing, width: 2),
        ),
        WidgetState.hovered: MzRowDecoration(color: colors.hover),
        WidgetState.disabled: MzRowDecoration(color: colors.surfaceVariant),
        MzTableState.highlighted: MzRowDecoration(color: colors.focus),
        MzTableState.editing: MzRowDecoration(
          color: colors.primary.withValues(alpha: 0.06),
        ),
      }),
      groupPanelTheme: MzTableRowThemeData(
        decoration: MzRowDecoration(color: colors.surfaceVariant),
        textStyle: TextStyle(color: colors.onSurface.withValues(alpha: 0.7)),
      ),
      cellTheme: MzTableCellThemeData(
        color: WidgetStateProperty.fromMap({
          WidgetState.selected: colors.selection,
          MzTableState.dirty: colors.success.withValues(alpha: 0.16),
        }),
        noteMarkerColor: colors.warning,
        errorColor: colors.error,
        errorTextStyle: TextStyle(color: colors.error),
        warningColor: colors.warning,
        infoColor: colors.primary,
        fillHandleColor: focusRing,
        placeholderColor: colors.onSurface.withValues(alpha: 0.08),
        flashColor: colors.primary.withValues(alpha: 0.24),
        flashDuration: tokens.motion.long * 2,
        savingColor: colors.primary,
        rowSpanColor: colors.surface,
        // Focus and selection show at 3:1 against the rows (WCAG 1.4.11):
        // a ring and a leading bar in the accent, a darker checkbox outline.
        focusedBorder: BorderSide(color: focusRing, width: 2),
        // A selected range shows by its outline too: its tint alone is
        // under 3:1.
        rangeBorder: BorderSide(color: focusRing, width: 2),
        highlightedColumnDecoration: MzRowDecoration(
          color: colors.onSurface.withValues(alpha: 0.08),
        ),
      ),
      headerCellTheme: MzTableHeaderCellThemeData(focusColor: colors.focus),
      toggleTheme: MzTableToggleThemeData(
        iconColor: colors.onSurface,
        guideColor: colors.outline,
        guideHoverColor: colors.primary,
        guideActiveColor: colors.primary,
        guideStrokeWidth: 1,
      ),
      selectionCheckbox: MzCheckboxStyle(
        activeColor: focusRing,
        checkColor: colors.onPrimary,
        borderColor: Color.lerp(colors.surface, colors.onSurface, 0.6),
      ),
      pinTheme: MzTablePinThemeData(
        shadow: MzPinShadow(color: colors.shadow.withValues(alpha: 0.2)),
      ),
    );
    return switch (tokens.density) {
      MzTableDensity.standard => base,
      final density => base.withDensity(density),
    };
  }

  /// The default data row height (`48.0` logical pixels) used when neither the
  /// table nor the theme specifies [dataRowHeight].
  static const double defaultRowHeight = 48;

  /// The design tokens carried by this theme (colors, typography, spacing,
  /// density, radii, motion, and icons).
  ///
  /// [MzTableTheme.of] derives base styling from [tokens] when non-null, or
  /// falls back to the ambient [MzTableTokens] otherwise. [MzTableTokens.of]
  /// reads this field from the nearest enclosing [MzTableTheme].
  final MzTableTokens? tokens;

  /// The background fill color of the table surface, or `null` for a
  /// transparent surface.
  final Color? color;

  /// The outer shape border of the table surface (for example, a
  /// [RoundedRectangleBorder] with a border side), or `null` for no outer
  /// shape.
  final ShapeBorder? shape;

  /// The shadow elevation depth of the table surface in logical pixels.
  ///
  /// Positive finite values cast a drop shadow tinted with [shadowColor].
  /// Defaults to `null` (no elevation shadow).
  final double? elevation;

  /// The color of the elevation shadow cast when [elevation] is positive.
  ///
  /// Derived from [MzTableColors.shadow] at 20% opacity by
  /// [MzTableThemeData.fromTokens].
  final Color? shadowColor;

  /// The height of data rows in logical pixels (or their minimum height when
  /// rows size to their content), analogous to [DataTable.dataRowMinHeight].
  ///
  /// Defaults to `null`, in which case [rowHeight] returns [defaultRowHeight]
  /// (`48.0`).
  final double? dataRowHeight;

  /// The height, decoration, text style, and default cell style for the leaf
  /// header row.
  final MzTableRowThemeData? headerTheme;

  /// The height, decoration, text style, and default cell style for the footer
  /// row.
  final MzTableRowThemeData? footerTheme;

  /// The height, decoration, text style, and default cell style for
  /// column-group header bands.
  ///
  /// Unset height and decoration fall back to [headerTheme].
  final MzTableRowThemeData? bandTheme;

  /// The height, decoration, text style, and default cell style for group
  /// header rows ([MzTableGroup]).
  ///
  /// Unset height falls back to [rowHeight].
  final MzTableRowThemeData? groupTheme;

  /// The height, decoration, text style, and default cell style for the filter
  /// row beneath the header ([MzTableFiltering.filterRow]).
  ///
  /// Unset height and decoration fall back to [headerTheme].
  final MzTableRowThemeData? filterRowTheme;

  /// The height, decoration, text style, and default cell style for the group
  /// panel ([MzTableGroupPanel]).
  ///
  /// Unset height falls back to [rowHeight]. Derived by
  /// [MzTableThemeData.fromTokens] with a [MzTableColors.surfaceVariant] fill
  /// and 70% opacity [MzTableColors.onSurface] hint text.
  final MzTableRowThemeData? groupPanelTheme;

  /// The state-dependent decoration of data rows, analogous to
  /// [DataTable.dataRowColor].
  ///
  /// Resolved independently per state via [rowDecorationFor]:
  ///
  ///  * [WidgetState.selected]: derived from [MzTableColors.selection] with a
  ///    3 px contrast-adjusted leading bar.
  ///  * [WidgetState.focused]: keyboard-focused row while the table has focus;
  ///    derived from [MzTableColors.focus] with a 2 px focus ring.
  ///  * [WidgetState.hovered]: painted by the row without rebuilding; derived
  ///    from [MzTableColors.hover].
  ///  * [WidgetState.disabled]: derived from [MzTableColors.surfaceVariant].
  ///  * [WidgetState.dragged]: slot behind a dragged row during
  ///    [MzTable.rowReordering] (`null` by default).
  ///  * [MzTableState.highlighted]: rows marked by [MzRowStyle.highlighted];
  ///    derived from [MzTableColors.focus].
  ///  * [MzTableState.editing]: row with an active [MzEditMode.row] edit;
  ///    derived from [MzTableColors.primary] at 6% opacity.
  ///
  /// When resolved with [MzTableStates.none] (for example, via
  /// [WidgetState.any]), supplies the resting base decoration beneath state
  /// layers; [stripeDecoration] and [MzRowStyle.decoration] take precedence
  /// over the base, and [MzRowStyle.overlay] paints above state layers.
  final WidgetStateProperty<MzRowDecoration?>? rowDecoration;

  /// Returns the [rowDecoration] overlay for [state] alone (a [WidgetState] or
  /// [MzTableState]), or `null` when it matches the resting base decoration.
  MzRowDecoration? rowDecorationFor(WidgetStatesConstraint state) =>
      rowLayers?.resolve(MzTableStates.of(state));

  /// The resting base decoration resolved from [rowDecoration] with
  /// [MzTableStates.none].
  @internal
  MzRowDecoration? get rowBase => rowDecoration?.resolve(MzTableStates.none);

  /// The state-only overlay layers of [rowDecoration] wrapped in
  /// [MzStateLayers].
  @internal
  WidgetStateProperty<MzRowDecoration?>? get rowLayers =>
      MzStateLayers.of(rowDecoration);

  /// The alternating base decoration applied to odd-indexed data rows for
  /// striped tables.
  ///
  /// Overridden per row by [MzRowStyle.decoration]. Defaults to `null` (no
  /// striping).
  final MzRowDecoration? stripeDecoration;

  /// The state-dependent text style merged over data rows, analogous to
  /// [DataTable.dataTextStyle].
  ///
  /// Resolved with all active row states simultaneously; per-row
  /// [MzRowStyle.textStyle] merges on top. Resolved with [MzTableStates.none],
  /// this style is also used for cell measurement (auto-fit, truncation
  /// tooltips, and text-scale height growth). Defaults to `null`.
  final WidgetStateProperty<TextStyle?>? rowTextStyle;

  /// The default cell style (padding, alignment, fill, border, and state
  /// looks) for data and footer cells whose column does not specify
  /// [MzColumn.cellStyle].
  ///
  /// Also provides fallback state looks where a column's own style resolves to
  /// `null`. Defaults to `null`.
  final MzCellStyle? cellStyle;

  /// The grid line configuration for the table, or `null` for no grid lines.
  final MzTableBorder? border;

  /// The visual styling for data cell states (selection, focus, cell ranges,
  /// dirty marks, notes, validation frames, fill handle, placeholders,
  /// flashes, saving indicators, row spans, highlighted columns, and editable
  /// cell affordances).
  final MzTableCellThemeData cellTheme;

  /// The visual styling for header cells, including label styles, padding,
  /// focus fill, alignment, band layout, and sort/filter/menu icons.
  final MzTableHeaderCellThemeData headerCellTheme;

  /// The visual styling for group and tree row expand/collapse toggles,
  /// indentation, and tree connector guides.
  final MzTableToggleThemeData toggleTheme;

  /// The styling for checkboxes in an [MzCheckboxColumn], or `null` for
  /// token-derived defaults.
  final MzCheckboxStyle? selectionCheckbox;

  /// The styling for row swipe action buttons ([MzRowSwiping]), or `null` to
  /// derive colors from [MzTableTokens].
  final MzSwipeActionThemeData? swipeActionTheme;

  /// The styling for built-in cell editors ([MzCellTextEditor],
  /// [MzCellCheckboxEditor], and [MzCellChoiceEditor]), or `null` for dense
  /// borderless editors.
  final MzCellEditorThemeData? editorTheme;

  /// The visual styling for pinned and minimized columns, including pin edge
  /// shadows and pinned cell background fills.
  final MzTablePinThemeData pinTheme;

  /// The scrollbar configuration for the table.
  ///
  /// When `null`, the table uses scrollbars built by the ambient
  /// [ScrollBehavior] (on desktop and web, vertical and horizontal overlay
  /// bars; none on touch platforms or when [ScrollBehavior.copyWith] sets
  /// `scrollbars: false`).
  final MzTableScrollbars? scrollbars;

  /// Returns a new [MzTableThemeData] with the non-null fields of [other]
  /// layered over this theme.
  ///
  /// Sub-themes (`headerTheme`, `footerTheme`, `bandTheme`, `groupTheme`,
  /// `filterRowTheme`, `groupPanelTheme`, `cellTheme`, `headerCellTheme`,
  /// `toggleTheme`, `selectionCheckbox`, `swipeActionTheme`, `editorTheme`,
  /// `pinTheme`, `cellStyle`) and state properties (`rowDecoration`,
  /// `rowTextStyle`) merge field by field. Returns `this` when [other] is
  /// `null`.
  MzTableThemeData merge(MzTableThemeData? other) {
    if (other == null) return this;
    MzTableRowThemeData? row(MzTableRowThemeData? a, MzTableRowThemeData? b) =>
        a?.merge(b) ?? b;
    return MzTableThemeData(
      tokens: other.tokens ?? tokens,
      color: other.color ?? color,
      shape: other.shape ?? shape,
      elevation: other.elevation ?? elevation,
      shadowColor: other.shadowColor ?? shadowColor,
      dataRowHeight: other.dataRowHeight ?? dataRowHeight,
      headerTheme: row(headerTheme, other.headerTheme),
      footerTheme: row(footerTheme, other.footerTheme),
      bandTheme: row(bandTheme, other.bandTheme),
      groupTheme: row(groupTheme, other.groupTheme),
      filterRowTheme: row(filterRowTheme, other.filterRowTheme),
      groupPanelTheme: row(groupPanelTheme, other.groupPanelTheme),
      rowDecoration: MzStateMerge.of(rowDecoration, other.rowDecoration),
      stripeDecoration: other.stripeDecoration ?? stripeDecoration,
      rowTextStyle: MzTextStyleMerge.of(rowTextStyle, other.rowTextStyle),
      cellStyle: cellStyle?.merge(other.cellStyle) ?? other.cellStyle,
      border: other.border ?? border,
      scrollbars: other.scrollbars ?? scrollbars,
      cellTheme: cellTheme.merge(other.cellTheme),
      headerCellTheme: headerCellTheme.merge(other.headerCellTheme),
      toggleTheme: toggleTheme.merge(other.toggleTheme),
      selectionCheckbox:
          other.selectionCheckbox?.resolveFrom(selectionCheckbox) ??
          selectionCheckbox,
      swipeActionTheme:
          swipeActionTheme?.merge(other.swipeActionTheme) ??
          other.swipeActionTheme,
      editorTheme: editorTheme?.merge(other.editorTheme) ?? other.editorTheme,
      pinTheme: pinTheme.merge(other.pinTheme),
    );
  }

  /// Returns a copy of this theme with [dataRowHeight], [headerTheme] height,
  /// and [groupTheme] height set for [density].
  ///
  /// Replaces any explicit heights already set on those fields:
  ///
  ///  * [MzTableDensity.compact]: `28.0` px rows and group rows, `32.0` px
  ///    header.
  ///  * [MzTableDensity.standard]: `48.0` px ([defaultRowHeight]) for all
  ///    three.
  ///  * [MzTableDensity.comfortable]: `52.0` px rows and group rows, `56.0` px
  ///    header.
  MzTableThemeData withDensity(MzTableDensity density) {
    final (row, header) = switch (density) {
      MzTableDensity.compact => (28.0, 32.0),
      MzTableDensity.standard => (defaultRowHeight, defaultRowHeight),
      MzTableDensity.comfortable => (52.0, 56.0),
    };
    return copyWith(
      dataRowHeight: row,
      headerTheme: (headerTheme ?? const MzTableRowThemeData()).copyWith(
        height: header,
      ),
      groupTheme: (groupTheme ?? const MzTableRowThemeData()).copyWith(
        height: row,
      ),
    );
  }

  /// The effective data row height: [dataRowHeight] or [defaultRowHeight].
  double get rowHeight => dataRowHeight ?? defaultRowHeight;

  /// The effective leaf header row height: `headerTheme?.height` or
  /// [rowHeight].
  double get headerHeight => headerTheme?.height ?? rowHeight;

  /// The effective column-group band height: `bandTheme?.height` or
  /// [headerHeight].
  double get bandHeight => bandTheme?.height ?? headerHeight;

  /// The effective footer row height: `footerTheme?.height` or [rowHeight].
  double get footerHeight => footerTheme?.height ?? rowHeight;

  /// The effective filter row height: `filterRowTheme?.height` or
  /// [headerHeight].
  double get filterRowHeight => filterRowTheme?.height ?? headerHeight;

  /// The effective group panel height: `groupPanelTheme?.height` or
  /// [rowHeight].
  double get groupPanelHeight => groupPanelTheme?.height ?? rowHeight;

  /// Builds the icon widget for [role] using [data] when provided or the
  /// ambient [MzTableTokens.icons] otherwise.
  @internal
  static Widget icon(
    BuildContext context,
    MzTableIconRole role, {
    IconData? data,
    double? size,
    Color? color,
  }) =>
      MzTableTokens.of(context).icons
          .widget(context, role, data: data, size: size, color: color);

  /// Creates a copy of this theme with the given fields replaced.
  ///
  /// Pass `null` explicitly for nullable fields to clear them; omit them to
  /// preserve the existing values.
  MzTableThemeData copyWith({
    Object? tokens = _unset,
    Object? color = _unset,
    Object? shape = _unset,
    Object? elevation = _unset,
    Object? shadowColor = _unset,
    Object? dataRowHeight = _unset,
    Object? headerTheme = _unset,
    Object? footerTheme = _unset,
    Object? bandTheme = _unset,
    Object? groupTheme = _unset,
    Object? filterRowTheme = _unset,
    Object? groupPanelTheme = _unset,
    Object? rowDecoration = _unset,
    Object? stripeDecoration = _unset,
    Object? rowTextStyle = _unset,
    MzTableCellThemeData? cellTheme,
    MzTableToggleThemeData? toggleTheme,
    Object? selectionCheckbox = _unset,
    Object? swipeActionTheme = _unset,
    Object? editorTheme = _unset,
    Object? cellStyle = _unset,
    MzTableHeaderCellThemeData? headerCellTheme,
    Object? border = _unset,
    MzTablePinThemeData? pinTheme,
    Object? scrollbars = _unset,
  }) => MzTableThemeData(
    tokens: _opt(tokens, this.tokens),
    color: _opt(color, this.color),
    shape: _opt(shape, this.shape),
    elevation: _optDouble(elevation, this.elevation),
    shadowColor: _opt(shadowColor, this.shadowColor),
    dataRowHeight: _optDouble(dataRowHeight, this.dataRowHeight),
    headerTheme: _opt(headerTheme, this.headerTheme),
    footerTheme: _opt(footerTheme, this.footerTheme),
    bandTheme: _opt(bandTheme, this.bandTheme),
    groupTheme: _opt(groupTheme, this.groupTheme),
    filterRowTheme: _opt(filterRowTheme, this.filterRowTheme),
    groupPanelTheme: _opt(groupPanelTheme, this.groupPanelTheme),
    rowDecoration: _opt(rowDecoration, this.rowDecoration),
    stripeDecoration: _opt(stripeDecoration, this.stripeDecoration),
    rowTextStyle: _opt(rowTextStyle, this.rowTextStyle),
    cellStyle: _opt(cellStyle, this.cellStyle),
    border: _opt(border, this.border),
    scrollbars: _opt(scrollbars, this.scrollbars),
    cellTheme: cellTheme ?? this.cellTheme,
    headerCellTheme: headerCellTheme ?? this.headerCellTheme,
    toggleTheme: toggleTheme ?? this.toggleTheme,
    selectionCheckbox: _opt(selectionCheckbox, this.selectionCheckbox),
    swipeActionTheme: _opt(swipeActionTheme, this.swipeActionTheme),
    editorTheme: _opt(editorTheme, this.editorTheme),
    pinTheme: pinTheme ?? this.pinTheme,
  );

  /// Linearly interpolates between this theme and [other] at fraction [t].
  ///
  /// Returns `this` when [other] is `null`, `identical(this, other)`, or
  /// `t == 0`, and returns [other] when `t == 1`. Colors, shapes, non-negative
  /// [elevation], row and cell decorations, cell styles, text styles, borders,
  /// scrollbars, toggle/checkbox/swipe/pin sub-themes, and paired [tokens]
  /// interpolate continuously; [editorTheme] and one-sided optional extents or
  /// tokens switch at `t < 0.5` so unset sizes do not animate through zero.
  MzTableThemeData lerp(MzTableThemeData? other, double t) {
    if (other == null || identical(this, other)) return this;
    // A theme animation ends on lerp(a, b, 1): it must be b. Interpolating
    // a value only one side sets fades it out (Color.lerp to null is
    // transparent), which would leave transparent colours where b means
    // the defaults.
    if (t == 0) return this;
    if (t == 1) return other;
    return MzTableThemeData(
      tokens: switch ((tokens, other.tokens)) {
        (final a?, final b?) => a.lerp(b, t),
        (final a, final b) => _pick(a, b, t),
      },
      color: Color.lerp(color, other.color, t),
      shape: ShapeBorder.lerp(shape, other.shape, t),
      elevation: ui
          .lerpDouble(elevation, other.elevation, t)
          ?.clamp(0.0, double.infinity),
      shadowColor: Color.lerp(shadowColor, other.shadowColor, t),
      dataRowHeight: mzLerpExtent(dataRowHeight, other.dataRowHeight, t),
      headerTheme: MzTableRowThemeData.lerp(headerTheme, other.headerTheme, t),
      footerTheme: MzTableRowThemeData.lerp(footerTheme, other.footerTheme, t),
      bandTheme: MzTableRowThemeData.lerp(bandTheme, other.bandTheme, t),
      groupTheme: MzTableRowThemeData.lerp(groupTheme, other.groupTheme, t),
      filterRowTheme: MzTableRowThemeData.lerp(
        filterRowTheme,
        other.filterRowTheme,
        t,
      ),
      groupPanelTheme: MzTableRowThemeData.lerp(
        groupPanelTheme,
        other.groupPanelTheme,
        t,
      ),
      rowDecoration: rowDecoration == other.rowDecoration
          ? rowDecoration
          : WidgetStateProperty.lerp<MzRowDecoration?>(
              rowDecoration,
              other.rowDecoration,
              t,
              MzRowDecoration.lerp,
            ),
      cellStyle: MzCellStyle.lerp(cellStyle, other.cellStyle, t),
      stripeDecoration: MzRowDecoration.lerp(
        stripeDecoration,
        other.stripeDecoration,
        t,
      ),
      rowTextStyle: rowTextStyle == other.rowTextStyle
          ? rowTextStyle
          : WidgetStateProperty.lerp<TextStyle?>(
              rowTextStyle,
              other.rowTextStyle,
              t,
              TextStyle.lerp,
            ),
      border: MzTableBorder.lerp(border, other.border, t),
      scrollbars: MzTableScrollbars.lerp(scrollbars, other.scrollbars, t),
      cellTheme: MzTableCellThemeData.lerp(cellTheme, other.cellTheme, t),
      headerCellTheme: MzTableHeaderCellThemeData.lerp(
        headerCellTheme,
        other.headerCellTheme,
        t,
      ),
      toggleTheme: MzTableToggleThemeData.lerp(
        toggleTheme,
        other.toggleTheme,
        t,
      ),
      selectionCheckbox: MzCheckboxStyle.lerp(
        selectionCheckbox,
        other.selectionCheckbox,
        t,
      ),
      swipeActionTheme: MzSwipeActionThemeData.lerp(
        swipeActionTheme,
        other.swipeActionTheme,
        t,
      ),
      // Styles of shapes and paddings switch halfway, as
      // `InputDecorationTheme` does in `ThemeData.lerp`.
      editorTheme: _pick(editorTheme, other.editorTheme, t),
      pinTheme: MzTablePinThemeData.lerp(pinTheme, other.pinTheme, t),
    );
  }

  /// Returns the opaque background fill painted beneath pinned scrolled-past
  /// cells: [color] when set, otherwise [tokens]'s [MzTableColors.surface].
  @internal
  Color opaqueFill(MzTableTokens tokens) => color ?? tokens.colors.surface;

  /// The [ShapeDecoration] representing the table surface, or `null` when
  /// neither [color], [shape], nor a positive finite [elevation] is set.
  @internal
  ShapeDecoration? get surface {
    final depth = elevation ?? 0;
    final hasShadow = depth.isFinite && depth > 0;
    if (color == null && shape == null && !hasShadow) return null;
    return ShapeDecoration(
      color: color,
      shape: shape ?? const RoundedRectangleBorder(),
      shadows: hasShadow
          ? [
              BoxShadow(
                color:
                    shadowColor ??
                    MzTableColors.neutral.shadow.withValues(alpha: 0.2),
                blurRadius: depth * 2,
                offset: Offset(0, depth / 2),
              ),
            ]
          : null,
    );
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    void prop<T>(String name, T? value, [Object? def]) =>
        properties.add(DiagnosticsProperty<T>(name, value, defaultValue: def));
    prop('tokens', tokens);
    properties
      ..add(ColorProperty('color', color, defaultValue: null))
      ..add(DoubleProperty('elevation', elevation, defaultValue: null))
      ..add(ColorProperty('shadowColor', shadowColor, defaultValue: null))
      ..add(DoubleProperty('dataRowHeight', dataRowHeight, defaultValue: null));
    prop('shape', shape);
    prop('headerTheme', headerTheme);
    prop('footerTheme', footerTheme);
    prop('bandTheme', bandTheme);
    prop('groupTheme', groupTheme);
    prop('filterRowTheme', filterRowTheme);
    prop('groupPanelTheme', groupPanelTheme);
    prop('rowDecoration', rowDecoration);
    prop('stripeDecoration', stripeDecoration);
    prop('rowTextStyle', rowTextStyle);
    prop('cellStyle', cellStyle);
    prop('border', border);
    prop('scrollbars', scrollbars);
    prop('cellTheme', cellTheme, const MzTableCellThemeData());
    prop(
      'headerCellTheme',
      headerCellTheme,
      const MzTableHeaderCellThemeData(),
    );
    prop('toggleTheme', toggleTheme, const MzTableToggleThemeData());
    prop('selectionCheckbox', selectionCheckbox);
    prop('swipeActionTheme', swipeActionTheme);
    prop('editorTheme', editorTheme);
    prop('pinTheme', pinTheme, const MzTablePinThemeData());
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MzTableThemeData &&
          other.border == border &&
          equalsButBorder(other);

  /// Returns whether [other] equals this theme in every field except [border].
  ///
  /// Because rows paint [border] without depending on it during layout,
  /// border-only changes can repaint rows without relayout.
  @internal
  bool equalsButBorder(MzTableThemeData other) =>
      identical(this, other) ||
      other.tokens == tokens &&
          other.pinTheme == pinTheme &&
          other.toggleTheme == toggleTheme &&
          other.selectionCheckbox == selectionCheckbox &&
          other.swipeActionTheme == swipeActionTheme &&
          other.editorTheme == editorTheme &&
          other.headerCellTheme == headerCellTheme &&
          other.cellTheme == cellTheme &&
          other.color == color &&
          other.shape == shape &&
          other.elevation == elevation &&
          other.shadowColor == shadowColor &&
          other.dataRowHeight == dataRowHeight &&
          other.headerTheme == headerTheme &&
          other.footerTheme == footerTheme &&
          other.bandTheme == bandTheme &&
          other.groupTheme == groupTheme &&
          other.filterRowTheme == filterRowTheme &&
          other.groupPanelTheme == groupPanelTheme &&
          other.rowDecoration == rowDecoration &&
          other.stripeDecoration == stripeDecoration &&
          other.rowTextStyle == rowTextStyle &&
          other.cellStyle == cellStyle &&
          other.scrollbars == scrollbars;

  /// Returns whether all layout-affecting fields (heights, paddings,
  /// alignments, icon sizes, indent, density, spacing, and text metrics) match
  /// [other].
  ///
  /// Paint-only fields (colors, borders, shadows, decorations, token colors,
  /// and toggle guide colors) are excluded so [MzAnimatedTableTheme]
  /// transitions can repaint rows without triggering full row relayouts.
  @internal
  bool equalsLayoutForRows(MzTableThemeData other) =>
      identical(this, other) ||
      other.dataRowHeight == dataRowHeight &&
          _sameTokenLayout(tokens, other.tokens) &&
          other.toggleTheme.equalsExceptGuides(toggleTheme) &&
          _sameHeaderCellLayout(headerCellTheme, other.headerCellTheme) &&
          _sameRowThemeLayout(headerTheme, other.headerTheme) &&
          _sameRowThemeLayout(footerTheme, other.footerTheme) &&
          _sameRowThemeLayout(bandTheme, other.bandTheme) &&
          _sameRowThemeLayout(groupTheme, other.groupTheme) &&
          _sameRowThemeLayout(filterRowTheme, other.filterRowTheme) &&
          _sameRowThemeLayout(groupPanelTheme, other.groupPanelTheme) &&
          mzSameStateTextMetrics(rowTextStyle, other.rowTextStyle) &&
          _sameCellStyleLayout(cellStyle, other.cellStyle);

  /// Returns whether text and glyph colors baked into cached [ui.Paragraph]
  /// instances match [other].
  ///
  /// Assumes [equalsLayoutForRows] has already returned `true`.
  @internal
  bool equalsPaintTextForRows(MzTableThemeData other) =>
      identical(this, other) ||
      other.rowTextStyle == rowTextStyle &&
          other.cellStyle?.textStyle == cellStyle?.textStyle &&
          other.toggleTheme.iconColor == toggleTheme.iconColor &&
          other.headerTheme?.textStyle == headerTheme?.textStyle &&
          other.headerTheme?.cellStyle?.textStyle ==
              headerTheme?.cellStyle?.textStyle &&
          other.footerTheme?.textStyle == footerTheme?.textStyle &&
          other.footerTheme?.cellStyle?.textStyle ==
              footerTheme?.cellStyle?.textStyle &&
          other.bandTheme?.textStyle == bandTheme?.textStyle &&
          other.groupTheme?.textStyle == groupTheme?.textStyle &&
          other.groupTheme?.cellStyle?.textStyle ==
              groupTheme?.cellStyle?.textStyle &&
          other.filterRowTheme?.textStyle == filterRowTheme?.textStyle &&
          other.headerCellTheme.labelStyle == headerCellTheme.labelStyle &&
          other.headerCellTheme.style?.textStyle ==
              headerCellTheme.style?.textStyle;

  @override
  int get hashCode => Object.hashAll([
    tokens,
    color,
    shape,
    elevation,
    shadowColor,
    dataRowHeight,
    headerTheme,
    footerTheme,
    bandTheme,
    groupTheme,
    filterRowTheme,
    groupPanelTheme,
    rowDecoration,
    stripeDecoration,
    rowTextStyle,
    cellStyle,
    border,
    scrollbars,
    cellTheme,
    headerCellTheme,
    toggleTheme,
    selectionCheckbox,
    swipeActionTheme,
    editorTheme,
    pinTheme,
  ]);
}

/// Linearly interpolates two optional non-negative theme extents [a] and [b]
/// at fraction [t].
///
/// Uses [ui.lerpDouble] clamped to be non-negative when both extents are
/// non-null, and switches at `t < 0.5` when either is `null` so an unset
/// default height never animates through zero.
@internal
double? mzLerpExtent(double? a, double? b, double t) => a == null || b == null
    ? _pick(a, b, t)
    : ui.lerpDouble(a, b, t.clamp(0, 1))!;

T _pick<T>(T a, T b, double t) => t < 0.5 ? a : b;

const List<Set<WidgetState>> _kTextMetricStates = [
  <WidgetState>{},
  {WidgetState.disabled},
  {WidgetState.selected},
  {WidgetState.hovered},
  {WidgetState.focused},
];

/// Returns whether two text styles share identical layout metrics (ignoring
/// paint-only properties such as color or decoration).
@internal
bool mzSameTextMetrics(TextStyle? a, TextStyle? b) {
  if (a == b) return true;
  if (a == null || b == null) return false;
  return a.inherit == b.inherit &&
      a.fontSize == b.fontSize &&
      a.fontWeight == b.fontWeight &&
      a.fontStyle == b.fontStyle &&
      a.letterSpacing == b.letterSpacing &&
      a.wordSpacing == b.wordSpacing &&
      a.textBaseline == b.textBaseline &&
      a.height == b.height &&
      a.leadingDistribution == b.leadingDistribution &&
      a.locale == b.locale &&
      a.fontFamily == b.fontFamily &&
      listEquals(a.fontFamilyFallback, b.fontFamilyFallback) &&
      listEquals(a.fontFeatures, b.fontFeatures) &&
      listEquals(a.fontVariations, b.fontVariations) &&
      a.overflow == b.overflow;
}

/// Returns whether two state-resolved text styles share identical layout
/// metrics (ignoring paint-only properties such as color or decoration).
@internal
bool mzSameStateTextMetrics(
  WidgetStateProperty<TextStyle?>? a,
  WidgetStateProperty<TextStyle?>? b,
) {
  if (a == b) return true;
  if (a == null || b == null) return false;
  for (final s in _kTextMetricStates) {
    if (!mzSameTextMetrics(a.resolve(s), b.resolve(s))) return false;
  }
  for (final s in MzTableState.values) {
    final ts = MzTableStates.of(s);
    if (!mzSameTextMetrics(a.resolve(ts), b.resolve(ts))) return false;
  }
  return true;
}

bool _sameCellStyleLayout(MzCellStyle? a, MzCellStyle? b) {
  if (a == b) return true;
  if (a == null || b == null) return false;
  return a.padding == b.padding &&
      a.alignment == b.alignment &&
      mzSameStateTextMetrics(a.textStyle, b.textStyle);
}

bool _sameRowThemeLayout(MzTableRowThemeData? a, MzTableRowThemeData? b) {
  if (a == b) return true;
  if (a == null || b == null) return false;
  return a.height == b.height &&
      mzSameTextMetrics(a.textStyle, b.textStyle) &&
      _sameCellStyleLayout(a.cellStyle, b.cellStyle);
}

bool _sameHeaderLabelMetrics(MzHeaderLabelStyle? a, MzHeaderLabelStyle? b) {
  if (a == b) return true;
  if (a == null || b == null) return false;
  return mzSameTextMetrics(a.sorted, b.sorted) &&
      mzSameTextMetrics(a.filtered, b.filtered) &&
      mzSameTextMetrics(a.hovered, b.hovered) &&
      mzSameTextMetrics(a.focused, b.focused);
}

bool _sameHeaderCellLayout(
  MzTableHeaderCellThemeData a,
  MzTableHeaderCellThemeData b,
) =>
    identical(a, b) ||
    _sameCellStyleLayout(a.style, b.style) &&
        a.labelPadding == b.labelPadding &&
        a.alignsWithCells == b.alignsWithCells &&
        a.bandLayout == b.bandLayout &&
        a.sortIconSize == b.sortIconSize &&
        a.sortIconPosition == b.sortIconPosition &&
        a.filterIconSize == b.filterIconSize &&
        a.menuIconSize == b.menuIconSize &&
        _sameHeaderLabelMetrics(a.labelStyle, b.labelStyle);

bool _sameTokenLayout(MzTableTokens? a, MzTableTokens? b) {
  if (a == b) return true;
  if (a == null || b == null) return false;
  return a.spacing == b.spacing &&
      a.density == b.density &&
      a.icons == b.icons &&
      mzSameTextMetrics(a.typography.body, b.typography.body) &&
      mzSameTextMetrics(a.typography.label, b.typography.label) &&
      mzSameTextMetrics(a.typography.caption, b.typography.caption);
}

BorderSide? _lerpSide(BorderSide? a, BorderSide? b, double t) =>
    a == null || b == null ? _pick(a, b, t) : BorderSide.lerp(a, b, t);

// Computes a contrast-adjusted accent color achieving at least a 3:1 contrast
// ratio (WCAG 1.4.11) against surface, selected, focused+selected, and
// hovered+focused+selected row fills by stepping from primary toward onSurface.
Color _mzFocusRing(MzTableColors colors) {
  final selected = Color.alphaBlend(colors.selection, colors.surface);
  final focusedSelected = Color.alphaBlend(colors.focus, selected);
  final fills = [
    colors.surface,
    selected,
    focusedSelected,
    Color.alphaBlend(colors.hover, focusedSelected),
  ];
  double contrast(Color a, Color b) {
    final (x, y) = (a.computeLuminance(), b.computeLuminance());
    return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
  }

  for (var step = 0; step <= 10; step++) {
    final ring = Color.lerp(colors.primary, colors.onSurface, step / 10)!;
    if (fills.every((fill) => contrast(ring, fill) >= 3)) return ring;
  }
  return colors.onSurface;
}

/// Returns [theme] with its row and header heights expanded by the extra
/// vertical height the text scaler around [context] adds to one line of row
/// text.
///
/// Ensures rows without an explicit per-row extent accommodate enlarged system
/// text scales (WCAG 1.4.4), similar to how [ListTile] scales with
/// [MediaQuery]'s [TextScaler].
@internal
MzTableThemeData mzTableThemeWithTextScale(
  MzTableThemeData theme,
  BuildContext context,
) {
  final text = DefaultTextStyle.of(context).style
      .merge(theme.rowTextStyle?.resolve(MzTableStates.none));
  final size = text.fontSize ?? kDefaultFontSize;
  final lineHeight =
      MediaQuery.maybeLineHeightScaleFactorOverrideOf(context) ??
      text.height ??
      1;
  final grow =
      (MediaQuery.textScalerOf(context).scale(size) - size) * lineHeight;
  if (grow <= 0) return theme;
  MzTableRowThemeData grown(MzTableRowThemeData? row, double height) =>
      (row ?? const MzTableRowThemeData()).copyWith(height: height + grow);
  MzTableRowThemeData? own(MzTableRowThemeData? row) => switch (row?.height) {
    final height? => grown(row, height),
    null => row,
  };
  return theme.copyWith(
    dataRowHeight: theme.rowHeight + grow,
    headerTheme: grown(theme.headerTheme, theme.headerHeight),
    footerTheme: own(theme.footerTheme),
    bandTheme: own(theme.bandTheme),
    groupTheme: own(theme.groupTheme),
    filterRowTheme: own(theme.filterRowTheme),
    groupPanelTheme: own(theme.groupPanelTheme),
  );
}

/// Visual styling for a single category of table row (header, footer, column
/// group band, group header, filter row, or group panel).
///
/// ```dart
/// const headerStyle = MzTableRowThemeData(
///   height: 44,
///   decoration: MzRowDecoration(color: Color(0xFFF1F2F4)),
///   textStyle: TextStyle(fontWeight: FontWeight.w600),
/// );
/// ```
///
/// See also:
///
///  * [MzTableThemeData], which holds [MzTableRowThemeData] slots for each
///    structural row category.
@immutable
class MzTableRowThemeData with Diagnosticable {
  /// Creates an [MzTableRowThemeData] with optional height, decoration, text
  /// style, and cell style overrides.
  const MzTableRowThemeData({
    this.height,
    this.decoration,
    this.textStyle,
    this.cellStyle,
  });

  /// The height of this row category in logical pixels, or `null` to inherit
  /// the fallback height from [MzTableThemeData].
  final double? height;

  /// The background and border decoration painted across this row category, or
  /// `null` to inherit the default.
  final MzRowDecoration? decoration;

  /// The text style merged onto the ambient text style for this row category,
  /// or `null` for no text style override.
  final TextStyle? textStyle;

  /// The default cell style (padding, alignment, fill, border, and state
  /// looks) for cells in this row category whose column sets no
  /// [MzColumn.cellStyle].
  ///
  /// For data rows this overrides [MzTableThemeData.cellStyle]; for header
  /// rows this overrides [MzTableHeaderCellThemeData.style]. Defaults to
  /// `null`.
  final MzCellStyle? cellStyle;

  /// Creates a copy of this row theme with the given fields replaced.
  ///
  /// Pass `null` explicitly for any field to clear it; omit it to preserve
  /// the existing value.
  MzTableRowThemeData copyWith({
    Object? height = _unset,
    Object? decoration = _unset,
    Object? textStyle = _unset,
    Object? cellStyle = _unset,
  }) => MzTableRowThemeData(
    height: _optDouble(height, this.height),
    decoration: _opt(decoration, this.decoration),
    textStyle: _opt(textStyle, this.textStyle),
    cellStyle: _opt(cellStyle, this.cellStyle),
  );

  /// Returns a new [MzTableRowThemeData] with the non-null fields of [other]
  /// layered over this theme.
  ///
  /// [textStyle] and [cellStyle] merge recursively. Returns `this` when
  /// [other] is `null`.
  MzTableRowThemeData merge(MzTableRowThemeData? other) => other == null
      ? this
      : MzTableRowThemeData(
          height: other.height ?? height,
          decoration: other.decoration ?? decoration,
          textStyle: textStyle?.merge(other.textStyle) ?? other.textStyle,
          cellStyle: cellStyle?.merge(other.cellStyle) ?? other.cellStyle,
        );

  /// Linearly interpolates between two [MzTableRowThemeData] values [a] and
  /// [b] at fraction [t].
  ///
  /// Returns [a] when `identical(a, b)` or `t == 0`, and [b] when `t == 1`.
  /// [height] interpolates only when both sides set a value (switching at
  /// `t < 0.5` otherwise so unset heights do not animate through zero).
  /// [decoration], [textStyle], and [cellStyle] interpolate via their
  /// respective `lerp` methods.
  static MzTableRowThemeData? lerp(
    MzTableRowThemeData? a,
    MzTableRowThemeData? b,
    double t,
  ) {
    if (identical(a, b)) return a;
    // The ends are the themes themselves (see MzTableThemeData.lerp).
    if (t == 0) return a;
    if (t == 1) return b;
    return MzTableRowThemeData(
      height: mzLerpExtent(a?.height, b?.height, t),
      decoration: MzRowDecoration.lerp(a?.decoration, b?.decoration, t),
      textStyle: TextStyle.lerp(a?.textStyle, b?.textStyle, t),
      cellStyle: MzCellStyle.lerp(a?.cellStyle, b?.cellStyle, t),
    );
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(DoubleProperty('height', height, defaultValue: null))
      ..add(DiagnosticsProperty('decoration', decoration, defaultValue: null))
      ..add(DiagnosticsProperty('textStyle', textStyle, defaultValue: null))
      ..add(DiagnosticsProperty('cellStyle', cellStyle, defaultValue: null));
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MzTableRowThemeData &&
          other.height == height &&
          other.decoration == decoration &&
          other.textStyle == textStyle &&
          other.cellStyle == cellStyle;

  @override
  int get hashCode => Object.hash(height, decoration, textStyle, cellStyle);
}

/// Visual styling for expand/collapse toggles and tree connector guides on
/// group and tree rows.
///
/// Any field left `null` falls back to the table's default derived from
/// [MzTableTokens].
///
/// ```dart
/// const toggleTheme = MzTableToggleThemeData(
///   indent: 20,
///   iconSize: 18,
///   guideStrokeWidth: 1.5,
/// );
/// ```
///
/// See also:
///
///  * [MzTableThemeData.toggleTheme], which applies this sub-theme to a table.
///  * [MzTableTree.guides], which overrides [guides] for a specific tree table.
@immutable
class MzTableToggleThemeData with Diagnosticable {
  /// Creates an [MzTableToggleThemeData] with optional toggle and tree guide
  /// overrides.
  const MzTableToggleThemeData({
    this.indent,
    this.labelPadding,
    this.iconColor,
    this.iconSize,
    this.guides,
    this.guideColor,
    this.guideHoverColor,
    this.guideActiveColor,
    this.guideStrokeWidth,
    this.guideHighlight,
  });

  /// The horizontal indent per nesting level for group and tree row labels, in
  /// logical pixels.
  ///
  /// Defaults to `16.0` when `null`.
  final double? indent;

  /// The padding applied to group row labels before the nesting indent.
  ///
  /// Defaults to `8.0` on each horizontal side when `null`.
  final EdgeInsetsGeometry? labelPadding;

  /// The color of the expand and collapse toggle icons.
  ///
  /// Derived from [MzTableColors.onSurface] by [MzTableThemeData.fromTokens].
  final Color? iconColor;

  /// The size of the expand and collapse toggle icons in logical pixels.
  ///
  /// Defaults to `16.0` when `null`.
  final double? iconSize;

  /// The default paint-only tree connector configuration applied when a
  /// table's [MzTableTree.guides] is `null`.
  final MzTreeGuides? guides;

  /// The resting color for tree connector guide lines whose [MzTreeGuides]
  /// name no color.
  ///
  /// Derived from [MzTableColors.outline] by [MzTableThemeData.fromTokens].
  final Color? guideColor;

  /// The default color for hovered tree guide rails and branches.
  ///
  /// Derived from [MzTableColors.primary] by [MzTableThemeData.fromTokens].
  final Color? guideHoverColor;

  /// The default color for active tree guide rails and branches.
  ///
  /// Derived from [MzTableColors.primary] by [MzTableThemeData.fromTokens].
  final Color? guideActiveColor;

  /// The default stroke thickness of tree connector guide lines in logical
  /// pixels.
  ///
  /// Derived as `1.0` by [MzTableThemeData.fromTokens].
  final double? guideStrokeWidth;

  /// The default branch highlight and traveling glow effect applied to tree
  /// guides when [MzTreeGuides.highlight] is `null`.
  final MzTreeGuideHighlight? guideHighlight;

  /// Returns whether layout-affecting toggle geometry ([indent],
  /// [labelPadding], and [iconSize]) matches [other], ignoring paint-only icon
  /// and guide visuals.
  @internal
  bool equalsExceptGuides(MzTableToggleThemeData other) =>
      other.indent == indent &&
      other.labelPadding == labelPadding &&
      other.iconSize == iconSize;

  /// Returns a new [MzTableToggleThemeData] with the non-null fields of
  /// [other] layered over this theme.
  ///
  /// Returns `this` when [other] is `null`.
  MzTableToggleThemeData merge(MzTableToggleThemeData? other) {
    if (other == null) return this;
    return MzTableToggleThemeData(
      indent: other.indent ?? indent,
      labelPadding: other.labelPadding ?? labelPadding,
      iconColor: other.iconColor ?? iconColor,
      iconSize: other.iconSize ?? iconSize,
      guides: other.guides ?? guides,
      guideColor: other.guideColor ?? guideColor,
      guideHoverColor: other.guideHoverColor ?? guideHoverColor,
      guideActiveColor: other.guideActiveColor ?? guideActiveColor,
      guideStrokeWidth: other.guideStrokeWidth ?? guideStrokeWidth,
      guideHighlight: other.guideHighlight ?? guideHighlight,
    );
  }

  /// Creates a copy of this toggle theme with the given fields replaced.
  ///
  /// Pass `null` explicitly for any field to clear it; omit it to preserve
  /// the existing value.
  MzTableToggleThemeData copyWith({
    Object? indent = _unset,
    Object? labelPadding = _unset,
    Object? iconColor = _unset,
    Object? iconSize = _unset,
    Object? guides = _unset,
    Object? guideColor = _unset,
    Object? guideHoverColor = _unset,
    Object? guideActiveColor = _unset,
    Object? guideStrokeWidth = _unset,
    Object? guideHighlight = _unset,
  }) => MzTableToggleThemeData(
    indent: _optDouble(indent, this.indent),
    labelPadding: _opt(labelPadding, this.labelPadding),
    iconColor: _opt(iconColor, this.iconColor),
    iconSize: _optDouble(iconSize, this.iconSize),
    guides: _opt(guides, this.guides),
    guideColor: _opt(guideColor, this.guideColor),
    guideHoverColor: _opt(guideHoverColor, this.guideHoverColor),
    guideActiveColor: _opt(guideActiveColor, this.guideActiveColor),
    guideStrokeWidth: _optDouble(guideStrokeWidth, this.guideStrokeWidth),
    guideHighlight: _opt(guideHighlight, this.guideHighlight),
  );

  /// Linearly interpolates between two [MzTableToggleThemeData] values [a] and
  /// [b] at fraction [t].
  ///
  /// Returns [a] when `identical(a, b)` or `t == 0`, and [b] when `t == 1`.
  /// Colors, padding, guides, and guide highlights interpolate continuously;
  /// optional extents ([indent], [iconSize], [guideStrokeWidth]) interpolate
  /// when both sides define them and switch at `t < 0.5` otherwise.
  // Flutter's lerp convention, like `DataTableThemeData.lerp`.
  // ignore: prefer_constructors_over_static_methods
  static MzTableToggleThemeData lerp(
    MzTableToggleThemeData a,
    MzTableToggleThemeData b,
    double t,
  ) {
    if (identical(a, b) || t == 0) return a;
    if (t == 1) return b;
    return MzTableToggleThemeData(
      indent: mzLerpExtent(a.indent, b.indent, t),
      labelPadding: EdgeInsetsGeometry.lerp(
        a.labelPadding,
        b.labelPadding,
        t.clamp(0, 1),
      ),
      iconColor: Color.lerp(a.iconColor, b.iconColor, t),
      iconSize: mzLerpExtent(a.iconSize, b.iconSize, t),
      guides: MzTreeGuides.lerp(a.guides, b.guides, t),
      guideColor: Color.lerp(a.guideColor, b.guideColor, t),
      guideHoverColor: Color.lerp(a.guideHoverColor, b.guideHoverColor, t),
      guideActiveColor: Color.lerp(a.guideActiveColor, b.guideActiveColor, t),
      guideStrokeWidth: mzLerpExtent(a.guideStrokeWidth, b.guideStrokeWidth, t),
      guideHighlight: MzTreeGuideHighlight.lerp(
        a.guideHighlight,
        b.guideHighlight,
        t,
      ),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is MzTableToggleThemeData &&
      other.indent == indent &&
      other.labelPadding == labelPadding &&
      other.iconColor == iconColor &&
      other.iconSize == iconSize &&
      other.guides == guides &&
      other.guideColor == guideColor &&
      other.guideHoverColor == guideHoverColor &&
      other.guideActiveColor == guideActiveColor &&
      other.guideStrokeWidth == guideStrokeWidth &&
      other.guideHighlight == guideHighlight;

  @override
  int get hashCode => Object.hash(
    indent,
    labelPadding,
    iconColor,
    iconSize,
    guides,
    guideColor,
    guideHoverColor,
    guideActiveColor,
    guideStrokeWidth,
    guideHighlight,
  );

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(DoubleProperty('indent', indent, defaultValue: null))
      ..add(
        DiagnosticsProperty('labelPadding', labelPadding, defaultValue: null),
      )
      ..add(ColorProperty('iconColor', iconColor, defaultValue: null))
      ..add(DoubleProperty('iconSize', iconSize, defaultValue: null))
      ..add(
        DiagnosticsProperty<MzTreeGuides>('guides', guides, defaultValue: null),
      )
      ..add(ColorProperty('guideColor', guideColor, defaultValue: null))
      ..add(
        ColorProperty('guideHoverColor', guideHoverColor, defaultValue: null),
      )
      ..add(
        ColorProperty('guideActiveColor', guideActiveColor, defaultValue: null),
      )
      ..add(
        DoubleProperty(
          'guideStrokeWidth',
          guideStrokeWidth,
          defaultValue: null,
        ),
      )
      ..add(
        DiagnosticsProperty<MzTreeGuideHighlight>(
          'guideHighlight',
          guideHighlight,
          defaultValue: null,
        ),
      );
  }
}

/// Visual styling for column header cells and column-group bands.
///
/// Configures default header cell style, state-dependent label styles, label
/// padding, keyboard focus fill, cell-alignment matching, band layout, sort,
/// filter, and menu icon sizing, and column-reorder drag shadows. Any field
/// left `null` keeps the table's default.
///
/// ```dart
/// const headerCells = MzTableHeaderCellThemeData(
///   bandLayout: MzBandLayout.spanned,
///   sortIconPosition: MzSortIconPosition.afterLabel,
/// );
/// ```
///
/// See also:
///
///  * [MzTableThemeData.headerCellTheme], which applies this sub-theme to a
///    table.
///  * [MzTableThemeData.headerTheme], which configures the header row height
///    and row-level decoration.
@immutable
class MzTableHeaderCellThemeData with Diagnosticable {
  /// Creates an [MzTableHeaderCellThemeData] with optional header cell
  /// overrides.
  const MzTableHeaderCellThemeData({
    this.style,
    this.labelStyle,
    this.labelPadding,
    this.focusColor,
    this.alignsWithCells,
    this.bandLayout,
    this.sortIconColor,
    this.sortIconSize,
    this.sortIconPosition,
    this.filterIconSize,
    this.menuIconSize,
    this.reorderShadowColor,
  });

  /// The default [MzCellStyle] applied to header cells whose column sets no
  /// [MzColumn.headerStyle].
  final MzCellStyle? style;

  /// The state-dependent header label text styles (sorted, filtered, hovered,
  /// and focused) merged over [MzTableThemeData.headerTheme]'s text style.
  final MzHeaderLabelStyle? labelStyle;

  /// The padding around each default painted header label.
  ///
  /// Defaults to `8.0` on each horizontal side when `null`. A column's
  /// [MzColumn.headerStyle] padding overrides this value for that column.
  final EdgeInsetsGeometry? labelPadding;

  /// The overlay fill painted over a header cell that holds keyboard focus.
  ///
  /// Derived from [MzTableColors.focus] by [MzTableThemeData.fromTokens].
  final Color? focusColor;

  /// Whether default header labels inherit their column's
  /// [MzColumn.textAlignment] so right-aligned numeric columns display
  /// right-aligned headers.
  ///
  /// A column's own [MzColumn.headerAlignment] takes precedence. Defaults to
  /// `true` when `null`.
  final bool? alignsWithCells;

  /// The layout strategy for column-group header bands: one horizontal band
  /// per nesting level ([MzBandLayout.levels], the default when `null`) or
  /// groups stacked directly above their children with shallower cells
  /// spanning upward ([MzBandLayout.spanned]).
  final MzBandLayout? bandLayout;

  /// The color of the sort direction indicator icon, or `null` to inherit the
  /// header text color.
  final Color? sortIconColor;

  /// The size of the sort direction indicator icon in logical pixels, or
  /// `null` for the default size.
  final double? sortIconSize;

  /// The placement of the sort indicator within header cells (at the cell's
  /// trailing end by default when `null`, immediately after the label, or at
  /// the start).
  ///
  /// Overridden per column by [MzColumn.sortIconPosition].
  final MzSortIconPosition? sortIconPosition;

  /// The size of the active filter indicator icon on filtered column headers,
  /// in logical pixels.
  ///
  /// Defaults to `14.0` when `null`.
  final double? filterIconSize;

  /// The size of the column menu trigger icon on header cells, in logical
  /// pixels.
  ///
  /// Defaults to `16.0` when `null`.
  final double? menuIconSize;

  /// The shadow color cast beneath the lifted header cell while dragging a
  /// column during [MzSliverTable.columnReordering].
  ///
  /// Defaults to [MzTableColors.shadow] from the active tokens when `null`.
  final Color? reorderShadowColor;

  /// Returns a new [MzTableHeaderCellThemeData] with the non-null fields of
  /// [other] layered over this theme.
  ///
  /// [style] and [labelStyle] merge recursively. Returns `this` when [other]
  /// is `null`.
  MzTableHeaderCellThemeData merge(MzTableHeaderCellThemeData? other) {
    if (other == null) return this;
    return MzTableHeaderCellThemeData(
      style: style?.merge(other.style) ?? other.style,
      labelStyle: labelStyle?.merge(other.labelStyle) ?? other.labelStyle,
      labelPadding: other.labelPadding ?? labelPadding,
      focusColor: other.focusColor ?? focusColor,
      alignsWithCells: other.alignsWithCells ?? alignsWithCells,
      bandLayout: other.bandLayout ?? bandLayout,
      sortIconColor: other.sortIconColor ?? sortIconColor,
      sortIconSize: other.sortIconSize ?? sortIconSize,
      sortIconPosition: other.sortIconPosition ?? sortIconPosition,
      filterIconSize: other.filterIconSize ?? filterIconSize,
      menuIconSize: other.menuIconSize ?? menuIconSize,
      reorderShadowColor: other.reorderShadowColor ?? reorderShadowColor,
    );
  }

  /// Creates a copy of this header cell theme with the given fields replaced.
  ///
  /// Pass `null` explicitly for any field to clear it; omit it to preserve
  /// the existing value.
  MzTableHeaderCellThemeData copyWith({
    Object? style = _unset,
    Object? labelStyle = _unset,
    Object? labelPadding = _unset,
    Object? focusColor = _unset,
    Object? alignsWithCells = _unset,
    Object? bandLayout = _unset,
    Object? sortIconColor = _unset,
    Object? sortIconSize = _unset,
    Object? sortIconPosition = _unset,
    Object? filterIconSize = _unset,
    Object? menuIconSize = _unset,
    Object? reorderShadowColor = _unset,
  }) => MzTableHeaderCellThemeData(
    style: _opt(style, this.style),
    labelStyle: _opt(labelStyle, this.labelStyle),
    labelPadding: _opt(labelPadding, this.labelPadding),
    focusColor: _opt(focusColor, this.focusColor),
    alignsWithCells: _opt(alignsWithCells, this.alignsWithCells),
    bandLayout: _opt(bandLayout, this.bandLayout),
    sortIconColor: _opt(sortIconColor, this.sortIconColor),
    sortIconSize: _optDouble(sortIconSize, this.sortIconSize),
    sortIconPosition: _opt(sortIconPosition, this.sortIconPosition),
    filterIconSize: _optDouble(filterIconSize, this.filterIconSize),
    menuIconSize: _optDouble(menuIconSize, this.menuIconSize),
    reorderShadowColor: _opt(reorderShadowColor, this.reorderShadowColor),
  );

  /// Linearly interpolates between two [MzTableHeaderCellThemeData] values [a]
  /// and [b] at fraction [t].
  ///
  /// Returns [a] when `identical(a, b)` or `t == 0`, and [b] when `t == 1`.
  /// Colors, padding, [style], and [labelStyle] interpolate continuously;
  /// icon sizes interpolate when set on both sides and switch at `t < 0.5`
  /// otherwise; [alignsWithCells], [bandLayout], and [sortIconPosition] switch
  /// at `t < 0.5`.
  // Flutter's lerp convention, like `DataTableThemeData.lerp`.
  // ignore: prefer_constructors_over_static_methods
  static MzTableHeaderCellThemeData lerp(
    MzTableHeaderCellThemeData a,
    MzTableHeaderCellThemeData b,
    double t,
  ) {
    if (identical(a, b) || t == 0) return a;
    if (t == 1) return b;
    return MzTableHeaderCellThemeData(
      style: MzCellStyle.lerp(a.style, b.style, t),
      labelStyle: MzHeaderLabelStyle.lerp(a.labelStyle, b.labelStyle, t),
      labelPadding: EdgeInsetsGeometry.lerp(
        a.labelPadding,
        b.labelPadding,
        t.clamp(0, 1),
      ),
      focusColor: Color.lerp(a.focusColor, b.focusColor, t),
      alignsWithCells: _pick(a.alignsWithCells, b.alignsWithCells, t),
      bandLayout: _pick(a.bandLayout, b.bandLayout, t),
      sortIconColor: Color.lerp(a.sortIconColor, b.sortIconColor, t),
      sortIconSize: mzLerpExtent(a.sortIconSize, b.sortIconSize, t),
      sortIconPosition: _pick(a.sortIconPosition, b.sortIconPosition, t),
      filterIconSize: mzLerpExtent(a.filterIconSize, b.filterIconSize, t),
      menuIconSize: mzLerpExtent(a.menuIconSize, b.menuIconSize, t),
      reorderShadowColor: Color.lerp(
        a.reorderShadowColor,
        b.reorderShadowColor,
        t,
      ),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is MzTableHeaderCellThemeData &&
      other.style == style &&
      other.labelStyle == labelStyle &&
      other.labelPadding == labelPadding &&
      other.focusColor == focusColor &&
      other.alignsWithCells == alignsWithCells &&
      other.bandLayout == bandLayout &&
      other.sortIconColor == sortIconColor &&
      other.sortIconSize == sortIconSize &&
      other.sortIconPosition == sortIconPosition &&
      other.filterIconSize == filterIconSize &&
      other.menuIconSize == menuIconSize &&
      other.reorderShadowColor == reorderShadowColor;

  @override
  int get hashCode => Object.hash(
    style,
    labelStyle,
    labelPadding,
    focusColor,
    alignsWithCells,
    bandLayout,
    sortIconColor,
    sortIconSize,
    sortIconPosition,
    filterIconSize,
    menuIconSize,
    reorderShadowColor,
  );

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(DiagnosticsProperty('style', style, defaultValue: null))
      ..add(DiagnosticsProperty('labelStyle', labelStyle, defaultValue: null))
      ..add(
        DiagnosticsProperty('labelPadding', labelPadding, defaultValue: null),
      )
      ..add(ColorProperty('focusColor', focusColor, defaultValue: null))
      ..add(
        DiagnosticsProperty<bool>(
          'alignsWithCells',
          alignsWithCells,
          defaultValue: null,
        ),
      )
      ..add(EnumProperty('bandLayout', bandLayout, defaultValue: null))
      ..add(ColorProperty('sortIconColor', sortIconColor, defaultValue: null))
      ..add(DoubleProperty('sortIconSize', sortIconSize, defaultValue: null))
      ..add(
        EnumProperty('sortIconPosition', sortIconPosition, defaultValue: null),
      )
      ..add(
        DoubleProperty('filterIconSize', filterIconSize, defaultValue: null),
      )
      ..add(DoubleProperty('menuIconSize', menuIconSize, defaultValue: null))
      ..add(
        ColorProperty(
          'reorderShadowColor',
          reorderShadowColor,
          defaultValue: null,
        ),
      );
  }
}

/// Visual styling for data cell states, marks, validation frames, saving
/// indicators, merged row spans, highlighted columns, and editable cell
/// affordances.
///
/// Any field left `null` keeps the table's default derived from
/// [MzTableTokens].
///
/// ```dart
/// MzTableCellThemeData(
///   focusedBorder: const BorderSide(color: Color(0xFF005AC1), width: 2),
///   savingStyle: MzCellSavingStyle.spinner,
///   editableCellStyle: MzCellStyle.inputField(
///     borderColor: const Color(0xFFD5D8DC),
///   ),
/// )
/// ```
///
/// See also:
///
///  * [MzTableThemeData.cellTheme], which applies this sub-theme to a table.
///  * [MzCellStyle], which configures resting and interactive cell appearance.
@immutable
class MzTableCellThemeData with Diagnosticable {
  /// Creates an [MzTableCellThemeData] with optional data cell styling
  /// overrides.
  ///
  /// Both [savingThickness] and [savingSize], when non-null, must be finite
  /// and strictly positive.
  const MzTableCellThemeData({
    this.color,
    this.focusedBorder,
    this.rangeBorder,
    this.noteMarkerColor,
    this.errorColor,
    this.errorTextStyle,
    this.warningColor,
    this.infoColor,
    this.fillHandleColor,
    this.placeholderColor,
    this.flashColor,
    this.flashDuration,
    this.savingColor,
    this.savingStyle,
    this.savingAlignment,
    this.savingThickness,
    this.savingSize,
    this.savingPeriod,
    this.savingPainter,
    this.rowSpanColor,
    this.rowSpanAlignment,
    this.highlightedColumnDecoration,
    this.editableCellStyle,
    this.editableCellInset,
  }) : assert(
         savingThickness == null ||
             (savingThickness > 0 && savingThickness < double.infinity),
         'savingThickness must be finite and positive.',
       ),
       assert(
         savingSize == null || (savingSize > 0 && savingSize < double.infinity),
         'savingSize must be finite and positive.',
       );

  /// The state-dependent background fill of data cells, analogous to
  /// [DataTable.dataRowColor].
  ///
  /// Each state is resolved independently via [colorFor]:
  ///
  ///  * [WidgetState.selected]: selected cells and cell ranges when the cell's
  ///    own style does not specify a selected fill (derived from
  ///    [MzTableColors.selection]).
  ///  * [WidgetState.focused]: keyboard-focused cell under
  ///    [MzTableNavigation.cells] in columns without an overriding focus fill
  ///    in [MzColumn.cellStyle].
  ///  * [MzTableState.dirty]: cells edited since the last accepted state
  ///    ([MzTableEditing]) or marked dirty ([MzCellMarks]); derived from
  ///    [MzTableColors.success] at 16% opacity.
  final WidgetStateProperty<Color?>? color;

  /// Returns the fill resolved from [color] for [state] alone (a [WidgetState]
  /// or [MzTableState]), or `null` when unset.
  Color? colorFor(WidgetStatesConstraint state) =>
      color?.resolve(MzTableStates.of(state));

  /// The outline drawn around the keyboard-focused cell under
  /// [MzTableNavigation.cells] (when [MzColumn.cellStyle] does not provide its
  /// own focused border) and around focused header cells.
  ///
  /// Derived as a 2 px contrast-adjusted primary side by
  /// [MzTableThemeData.fromTokens]; `null` draws no focus ring.
  final BorderSide? focusedBorder;

  /// The outline drawn around each selected cell range
  /// ([MzTableSelection.cells] with `range: true`).
  ///
  /// Derived as a 2 px contrast-adjusted primary side by
  /// [MzTableThemeData.fromTokens]; `null` draws no range border.
  final BorderSide? rangeBorder;

  /// The corner indicator color for cells carrying a note ([MzColumn.noteOf]).
  ///
  /// Derived from [MzTableColors.warning] by [MzTableThemeData.fromTokens].
  final Color? noteMarkerColor;

  /// The border frame color for cells with a validation error.
  ///
  /// Derived from [MzTableColors.error] by [MzTableThemeData.fromTokens].
  final Color? errorColor;

  /// The text style for validation error messages shown by
  /// [MzCellTextEditor].
  ///
  /// Derived with [MzTableColors.error] by [MzTableThemeData.fromTokens].
  final TextStyle? errorTextStyle;

  /// The border frame color for cells whose validation produced
  /// [MzValidation.warning].
  ///
  /// Derived from [MzTableColors.warning] by [MzTableThemeData.fromTokens].
  final Color? warningColor;

  /// The border frame color for cells whose validation produced
  /// [MzValidation.info].
  ///
  /// Derived from [MzTableColors.primary] by [MzTableThemeData.fromTokens].
  final Color? infoColor;

  /// The fill color of the drag-to-fill handle on the active cell range.
  ///
  /// Derived as the contrast-adjusted primary focus ring color by
  /// [MzTableThemeData.fromTokens].
  final Color? fillHandleColor;

  /// The fill color for skeleton placeholder bars in unloaded rows
  /// ([MzTableRowKind.placeholder]).
  ///
  /// Derived from [MzTableColors.onSurface] at 8% opacity by
  /// [MzTableThemeData.fromTokens].
  final Color? placeholderColor;

  /// The transient highlight color flashed on cells whose value changed
  /// ([MzCellMarks]), fading out over [flashDuration].
  ///
  /// Derived from [MzTableColors.primary] at 24% opacity by
  /// [MzTableThemeData.fromTokens].
  final Color? flashColor;

  /// The duration over which a cell change flash fades out.
  ///
  /// Derived as twice [MzTableMotion.long] by [MzTableThemeData.fromTokens],
  /// so [MzTableMotion.none] disables cell flashing automatically.
  final Duration? flashDuration;

  /// The color of the saving indicator painted on cells currently saving
  /// ([MzTableEditing.saving] or [MzCellMarks.isSavingAt]).
  ///
  /// Derived from [MzTableColors.primary] by [MzTableThemeData.fromTokens].
  final Color? savingColor;

  /// The built-in indicator style painted on saving cells.
  ///
  /// Defaults to [MzCellSavingStyle.line] when `null`. Ignored when
  /// [savingPainter] is non-null.
  final MzCellSavingStyle? savingStyle;

  /// The placement of the saving indicator within a cell, resolved with the
  /// table's [TextDirection].
  ///
  /// Defaults to the bottom edge for [MzCellSavingStyle.line] and
  /// [AlignmentDirectional.topEnd] for [MzCellSavingStyle.spinner] and
  /// [MzCellSavingStyle.dot].
  final AlignmentGeometry? savingAlignment;

  /// The stroke thickness of the [MzCellSavingStyle.line] and
  /// [MzCellSavingStyle.spinner] saving indicators in logical pixels.
  ///
  /// Must be finite and positive when non-null. Defaults to `2.0` when `null`.
  final double? savingThickness;

  /// The diameter of the [MzCellSavingStyle.spinner] (`12.0` by default) and
  /// [MzCellSavingStyle.dot] (`6.0` by default) saving indicators in logical
  /// pixels.
  ///
  /// Must be finite and positive when non-null.
  final double? savingSize;

  /// The animation cycle duration for animated saving indicators.
  ///
  /// Defaults to `1200` milliseconds when `null`.
  final Duration? savingPeriod;

  /// Callback that custom-paints the saving indicator directly onto the
  /// canvas, overriding [savingStyle] when non-null.
  final MzCellSavingPainter? savingPainter;

  /// The opaque background fill painted behind cells merged vertically across
  /// multiple rows ([MzColumn.spanRows]), covering the underlying row
  /// decorations.
  ///
  /// Derived from [MzTableColors.surface] by [MzTableThemeData.fromTokens].
  final Color? rowSpanColor;

  /// The vertical placement of a merged cell's content within its row span
  /// ([MzColumn.spanRows], [MzColumn.spanRowsWhen], and
  /// [MzMergedCells.mergesDown]).
  ///
  /// Defaults to [MzRowSpanAlignment.sticky] when `null`.
  final MzRowSpanAlignment? rowSpanAlignment;

  /// The background decoration painted across every row for columns marked as
  /// highlighted by [MzTableStyle.column] without their own decoration.
  ///
  /// Its [MzRowDecoration.scope] is ignored. Derived from
  /// [MzTableColors.onSurface] at 8% opacity by [MzTableThemeData.fromTokens];
  /// falls back to a faint tint of the ambient text color when `null`.
  final MzRowDecoration? highlightedColumnDecoration;

  /// The canvas-painted resting and hover affordance drawn on enabled editable
  /// cells while no editor is active (for example, [MzCellStyle.inputField]).
  ///
  /// Defaults to `null`, which paints nothing.
  final MzCellStyle? editableCellStyle;

  /// The inset inside each editable cell's bounds used to paint
  /// [editableCellStyle].
  ///
  /// Defaults to `EdgeInsets.symmetric(horizontal: 4, vertical: 4)` when
  /// `null`.
  final EdgeInsetsGeometry? editableCellInset;

  /// Returns a new [MzTableCellThemeData] with the non-null fields of [other]
  /// layered over this theme.
  ///
  /// [color], [errorTextStyle], and [editableCellStyle] merge recursively.
  /// Returns `this` when [other] is `null`.
  MzTableCellThemeData merge(MzTableCellThemeData? other) {
    if (other == null) return this;
    return MzTableCellThemeData(
      color: MzStateMerge.of(color, other.color),
      focusedBorder: other.focusedBorder ?? focusedBorder,
      rangeBorder: other.rangeBorder ?? rangeBorder,
      noteMarkerColor: other.noteMarkerColor ?? noteMarkerColor,
      errorColor: other.errorColor ?? errorColor,
      errorTextStyle:
          errorTextStyle?.merge(other.errorTextStyle) ?? other.errorTextStyle,
      warningColor: other.warningColor ?? warningColor,
      infoColor: other.infoColor ?? infoColor,
      fillHandleColor: other.fillHandleColor ?? fillHandleColor,
      placeholderColor: other.placeholderColor ?? placeholderColor,
      flashColor: other.flashColor ?? flashColor,
      flashDuration: other.flashDuration ?? flashDuration,
      savingColor: other.savingColor ?? savingColor,
      savingStyle: other.savingStyle ?? savingStyle,
      savingAlignment: other.savingAlignment ?? savingAlignment,
      savingThickness: other.savingThickness ?? savingThickness,
      savingSize: other.savingSize ?? savingSize,
      savingPeriod: other.savingPeriod ?? savingPeriod,
      savingPainter: other.savingPainter ?? savingPainter,
      rowSpanColor: other.rowSpanColor ?? rowSpanColor,
      rowSpanAlignment: other.rowSpanAlignment ?? rowSpanAlignment,
      highlightedColumnDecoration:
          other.highlightedColumnDecoration ?? highlightedColumnDecoration,
      editableCellStyle:
          editableCellStyle?.merge(other.editableCellStyle) ??
          other.editableCellStyle,
      editableCellInset: other.editableCellInset ?? editableCellInset,
    );
  }

  /// Creates a copy of this cell theme with the given fields replaced.
  ///
  /// Pass `null` explicitly for any field to clear it; omit it to preserve
  /// the existing value.
  MzTableCellThemeData copyWith({
    Object? color = _unset,
    Object? focusedBorder = _unset,
    Object? rangeBorder = _unset,
    Object? noteMarkerColor = _unset,
    Object? errorColor = _unset,
    Object? errorTextStyle = _unset,
    Object? warningColor = _unset,
    Object? infoColor = _unset,
    Object? fillHandleColor = _unset,
    Object? placeholderColor = _unset,
    Object? flashColor = _unset,
    Object? flashDuration = _unset,
    Object? savingColor = _unset,
    Object? savingStyle = _unset,
    Object? savingAlignment = _unset,
    Object? savingThickness = _unset,
    Object? savingSize = _unset,
    Object? savingPeriod = _unset,
    Object? savingPainter = _unset,
    Object? rowSpanColor = _unset,
    Object? rowSpanAlignment = _unset,
    Object? highlightedColumnDecoration = _unset,
    Object? editableCellStyle = _unset,
    Object? editableCellInset = _unset,
  }) => MzTableCellThemeData(
    color: _opt(color, this.color),
    focusedBorder: _opt(focusedBorder, this.focusedBorder),
    rangeBorder: _opt(rangeBorder, this.rangeBorder),
    noteMarkerColor: _opt(noteMarkerColor, this.noteMarkerColor),
    errorColor: _opt(errorColor, this.errorColor),
    errorTextStyle: _opt(errorTextStyle, this.errorTextStyle),
    warningColor: _opt(warningColor, this.warningColor),
    infoColor: _opt(infoColor, this.infoColor),
    fillHandleColor: _opt(fillHandleColor, this.fillHandleColor),
    placeholderColor: _opt(placeholderColor, this.placeholderColor),
    flashColor: _opt(flashColor, this.flashColor),
    flashDuration: _opt(flashDuration, this.flashDuration),
    savingColor: _opt(savingColor, this.savingColor),
    savingStyle: _opt(savingStyle, this.savingStyle),
    savingAlignment: _opt(savingAlignment, this.savingAlignment),
    savingThickness: _optDouble(savingThickness, this.savingThickness),
    savingSize: _optDouble(savingSize, this.savingSize),
    savingPeriod: _opt(savingPeriod, this.savingPeriod),
    savingPainter: _opt(savingPainter, this.savingPainter),
    rowSpanColor: _opt(rowSpanColor, this.rowSpanColor),
    rowSpanAlignment: _opt(rowSpanAlignment, this.rowSpanAlignment),
    highlightedColumnDecoration: _opt(
      highlightedColumnDecoration,
      this.highlightedColumnDecoration,
    ),
    editableCellStyle: _opt(editableCellStyle, this.editableCellStyle),
    editableCellInset: _opt(editableCellInset, this.editableCellInset),
  );

  /// Linearly interpolates between two [MzTableCellThemeData] values [a] and
  /// [b] at fraction [t].
  ///
  /// Returns [a] when `identical(a, b)` or `t == 0`, and [b] when `t == 1`.
  /// Colors, text styles, alignments, insets, [editableCellStyle], and numeric
  /// indicator sizes interpolate continuously; [focusedBorder] and
  /// [rangeBorder] interpolate when both sides are non-null and switch at
  /// `t < 0.5` otherwise; [flashDuration], [savingStyle], [savingPeriod],
  /// [savingPainter], [rowSpanAlignment], and [highlightedColumnDecoration]
  /// switch at `t < 0.5`.
  // Flutter's lerp convention, like `DataTableThemeData.lerp`.
  // ignore: prefer_constructors_over_static_methods
  static MzTableCellThemeData lerp(
    MzTableCellThemeData a,
    MzTableCellThemeData b,
    double t,
  ) {
    if (identical(a, b) || t == 0) return a;
    if (t == 1) return b;
    return MzTableCellThemeData(
      color: a.color == b.color
          ? a.color
          : WidgetStateProperty.lerp<Color?>(a.color, b.color, t, Color.lerp),
      focusedBorder: _lerpSide(a.focusedBorder, b.focusedBorder, t),
      rangeBorder: _lerpSide(a.rangeBorder, b.rangeBorder, t),
      noteMarkerColor: Color.lerp(a.noteMarkerColor, b.noteMarkerColor, t),
      errorColor: Color.lerp(a.errorColor, b.errorColor, t),
      errorTextStyle: TextStyle.lerp(a.errorTextStyle, b.errorTextStyle, t),
      warningColor: Color.lerp(a.warningColor, b.warningColor, t),
      infoColor: Color.lerp(a.infoColor, b.infoColor, t),
      fillHandleColor: Color.lerp(a.fillHandleColor, b.fillHandleColor, t),
      placeholderColor: Color.lerp(a.placeholderColor, b.placeholderColor, t),
      flashColor: Color.lerp(a.flashColor, b.flashColor, t),
      flashDuration: _pick(a.flashDuration, b.flashDuration, t),
      savingColor: Color.lerp(a.savingColor, b.savingColor, t),
      savingStyle: _pick(a.savingStyle, b.savingStyle, t),
      savingAlignment: AlignmentGeometry.lerp(
        a.savingAlignment,
        b.savingAlignment,
        t,
      ),
      savingThickness: mzLerpExtent(a.savingThickness, b.savingThickness, t),
      savingSize: mzLerpExtent(a.savingSize, b.savingSize, t),
      savingPeriod: _pick(a.savingPeriod, b.savingPeriod, t),
      savingPainter: _pick(a.savingPainter, b.savingPainter, t),
      rowSpanColor: Color.lerp(a.rowSpanColor, b.rowSpanColor, t),
      rowSpanAlignment: _pick(a.rowSpanAlignment, b.rowSpanAlignment, t),
      highlightedColumnDecoration: _pick(
        a.highlightedColumnDecoration,
        b.highlightedColumnDecoration,
        t,
      ),
      editableCellStyle: MzCellStyle.lerp(
        a.editableCellStyle,
        b.editableCellStyle,
        t,
      ),
      editableCellInset: EdgeInsetsGeometry.lerp(
        a.editableCellInset,
        b.editableCellInset,
        t.clamp(0, 1),
      ),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is MzTableCellThemeData &&
      other.color == color &&
      other.focusedBorder == focusedBorder &&
      other.rangeBorder == rangeBorder &&
      other.noteMarkerColor == noteMarkerColor &&
      other.errorColor == errorColor &&
      other.errorTextStyle == errorTextStyle &&
      other.warningColor == warningColor &&
      other.infoColor == infoColor &&
      other.fillHandleColor == fillHandleColor &&
      other.placeholderColor == placeholderColor &&
      other.flashColor == flashColor &&
      other.flashDuration == flashDuration &&
      other.savingColor == savingColor &&
      other.savingStyle == savingStyle &&
      other.savingAlignment == savingAlignment &&
      other.savingThickness == savingThickness &&
      other.savingSize == savingSize &&
      other.savingPeriod == savingPeriod &&
      other.savingPainter == savingPainter &&
      other.rowSpanColor == rowSpanColor &&
      other.rowSpanAlignment == rowSpanAlignment &&
      other.highlightedColumnDecoration == highlightedColumnDecoration &&
      other.editableCellStyle == editableCellStyle &&
      other.editableCellInset == editableCellInset;

  @override
  int get hashCode => Object.hashAll([
    color,
    focusedBorder,
    rangeBorder,
    noteMarkerColor,
    errorColor,
    errorTextStyle,
    warningColor,
    infoColor,
    fillHandleColor,
    placeholderColor,
    flashColor,
    flashDuration,
    savingColor,
    savingStyle,
    savingAlignment,
    savingThickness,
    savingSize,
    savingPeriod,
    savingPainter,
    rowSpanColor,
    rowSpanAlignment,
    highlightedColumnDecoration,
    editableCellStyle,
    editableCellInset,
  ]);

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(DiagnosticsProperty('color', color, defaultValue: null))
      ..add(
        DiagnosticsProperty('focusedBorder', focusedBorder, defaultValue: null),
      )
      ..add(DiagnosticsProperty('rangeBorder', rangeBorder, defaultValue: null))
      ..add(
        ColorProperty('noteMarkerColor', noteMarkerColor, defaultValue: null),
      )
      ..add(ColorProperty('errorColor', errorColor, defaultValue: null))
      ..add(
        DiagnosticsProperty(
          'errorTextStyle',
          errorTextStyle,
          defaultValue: null,
        ),
      )
      ..add(ColorProperty('warningColor', warningColor, defaultValue: null))
      ..add(ColorProperty('infoColor', infoColor, defaultValue: null))
      ..add(
        ColorProperty('fillHandleColor', fillHandleColor, defaultValue: null),
      )
      ..add(
        ColorProperty('placeholderColor', placeholderColor, defaultValue: null),
      )
      ..add(ColorProperty('flashColor', flashColor, defaultValue: null))
      ..add(
        DiagnosticsProperty('flashDuration', flashDuration, defaultValue: null),
      )
      ..add(ColorProperty('savingColor', savingColor, defaultValue: null))
      ..add(EnumProperty('savingStyle', savingStyle, defaultValue: null))
      ..add(
        DiagnosticsProperty(
          'savingAlignment',
          savingAlignment,
          defaultValue: null,
        ),
      )
      ..add(
        DoubleProperty('savingThickness', savingThickness, defaultValue: null),
      )
      ..add(DoubleProperty('savingSize', savingSize, defaultValue: null))
      ..add(
        DiagnosticsProperty('savingPeriod', savingPeriod, defaultValue: null),
      )
      ..add(ObjectFlagProperty<Function>.has('savingPainter', savingPainter))
      ..add(ColorProperty('rowSpanColor', rowSpanColor, defaultValue: null))
      ..add(
        EnumProperty('rowSpanAlignment', rowSpanAlignment, defaultValue: null),
      )
      ..add(
        DiagnosticsProperty(
          'highlightedColumnDecoration',
          highlightedColumnDecoration,
          defaultValue: null,
        ),
      )
      ..add(
        DiagnosticsProperty(
          'editableCellStyle',
          editableCellStyle,
          defaultValue: null,
        ),
      )
      ..add(
        DiagnosticsProperty(
          'editableCellInset',
          editableCellInset,
          defaultValue: null,
        ),
      );
  }
}
