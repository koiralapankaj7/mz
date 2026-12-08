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

// ============================================================================
// MzTableTheme — table styling defaults
// ============================================================================
//
// [MzTable] and [MzSliverTable] read it; their own parameters take
// precedence, then the theme, then defaults derived from the design tokens
// ([MzTableTokens]).

/// Styling defaults for `MzTable` and `MzSliverTable`: rows, cells,
/// header, pins, toggles, the fill handle, and the column drag and resize
/// looks.
///
/// Resolution, most specific first: the widget's own parameter (for
/// example `MzTable.style`), the nearest [MzTableTheme], then
/// [MzTableThemeData.fromTokens] of the tokens in scope (the nearest
/// [MzTableTheme]'s [tokens], else the ambient [MzTableTokens], see
/// [MzTableTokens.of]), whose neutral fallback has no brand colours. See
/// [MzTableTheme.of].
///
/// A Material app can keep it in `ThemeData.extensions` instead, as an
/// `MzTableThemeExtension` (`package:mz_table/material.dart`), which
/// `MzMaterialTableTheme` provides to the tables below it and which
/// animates between light and dark themes ([lerp]).
///
/// See also:
///
///  * [MzTableTheme], which provides this data to a subtree, and
///    [MzTableTheme.merge], which adds to the data already in scope.
///  * [MzTableTokens], the design tokens carried in [tokens].
@immutable
class MzTableThemeData with Diagnosticable {
  /// Creates table theme data.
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

  /// Defaults derived from design [tokens]: selected, focused and hovered
  /// rows, selection, dirty and error marks, fill handle, drop indicator,
  /// resize and reorder feedback, shadows and toggle colours from
  /// [MzTableTokens.colors]; row heights from
  /// [MzTableTokens.density] ([withDensity]; standard keeps the table's
  /// default heights). Icons stay null so the tokens'
  /// [MzTableIcons] (and its builder) apply.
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

  /// Data row height when neither the table nor the theme sets one.
  static const double defaultRowHeight = 48;

  /// Design tokens carried by this theme (colours, typography, spacing,
  /// density, radii, motion and icons).
  ///
  /// [MzTableTheme.of] derives default table styling from [tokens] when set,
  /// otherwise from the ambient Material, Cupertino or neutral fallback
  /// [MzTableTokens]; [MzTableTokens.of] reads it directly from the nearest
  /// [MzTableTheme].
  final MzTableTokens? tokens;

  /// Table surface color.
  final Color? color;

  /// Table surface shape (for example rounded corners with a border).
  final ShapeBorder? shape;

  /// Shadow depth of the table surface.
  final double? elevation;

  /// Shadow color of the table surface.
  final Color? shadowColor;

  /// The height of data rows (their least height when they size to their
  /// content), as Flutter's `DataTable.dataRowHeight`; null uses
  /// [defaultRowHeight]. [rowHeight] reads it. The data rows' looks are
  /// [rowDecoration], [rowTextStyle] and [cellStyle].
  final double? dataRowHeight;

  /// Leaf header row.
  final MzTableRowThemeData? headerTheme;

  /// Footer row.
  final MzTableRowThemeData? footerTheme;

  /// Column-group bands; height and decoration default to [headerTheme].
  final MzTableRowThemeData? bandTheme;

  /// Group header rows (`MzTableGroup`); height defaults to the
  /// row height.
  final MzTableRowThemeData? groupTheme;

  /// The filter row under the header (`MzTableFiltering.filterRow`); height and
  /// decoration default to [headerTheme].
  final MzTableRowThemeData? filterRowTheme;

  /// The group panel (`MzTableGroupPanel`): its height (the row height
  /// when null), fill and hint text style (tokens: muted surface fill,
  /// on-surface hint at 70 %, 4.5:1 text contrast).
  final MzTableRowThemeData? groupPanelTheme;

  /// Decoration of the rows in each state, as Flutter's
  /// `DataTable.dataRowColor`: [WidgetState.selected] (tokens: selection
  /// fill and a 3 px leading bar in primary), [WidgetState.focused] (the
  /// keyboard-focused row while the table has focus; tokens: focus fill
  /// with a primary outline), [WidgetState.hovered] (the row under the
  /// mouse pointer, painted by the row itself as the pointer enters and
  /// leaves, no rebuild; tokens: hover fill), [WidgetState.disabled]
  /// (tokens: muted surface), [WidgetState.dragged] (behind the floating
  /// copy of a dragged row, `MzTable.rowReordering`; none by default),
  /// [MzTableState.highlighted] (rows a row style marks highlighted,
  /// [MzRowStyle.highlighted]; tokens: focus fill) and
  /// [MzTableState.editing] (the row an `MzEditMode.row` edit is open in;
  /// tokens: primary at 6 %). Each state is resolved on its own
  /// ([rowDecorationFor]); a state this resolves to null keeps the theme's
  /// under it ([merge]). A row's [MzRowStyle.overlay] goes over it.
  ///
  /// Resolved with no state ([MzTableStates.none], for example the
  /// `WidgetState.any` entry of a `WidgetStateProperty.fromMap`) it is the
  /// base decoration of the data rows, under the states' layers; a stripe
  /// ([stripeDecoration]) and a row style's decoration win over it.
  final WidgetStateProperty<MzRowDecoration?>? rowDecoration;

  /// The decoration of [rowDecoration] in [state] alone (a [WidgetState]
  /// or an [MzTableState]).
  /// Null where it is the base (the no-state decoration).
  MzRowDecoration? rowDecorationFor(WidgetStatesConstraint state) =>
      rowLayers?.resolve(MzTableStates.of(state));

  /// [rowDecoration] resolved with no state: the data rows' base.
  @internal
  MzRowDecoration? get rowBase => rowDecoration?.resolve(MzTableStates.none);

  /// [rowDecoration]'s states over the base ([MzStateLayers]): the layers
  /// a data row paints.
  @internal
  WidgetStateProperty<MzRowDecoration?>? get rowLayers =>
      MzStateLayers.of(rowDecoration);

  /// Base decoration of every other item row (odd indexes), for striped
  /// tables; a row style's decoration ([MzRowStyle.decoration]) wins.
  /// None when null (default).
  final MzRowDecoration? stripeDecoration;

  /// Text style of item rows in their states (the [MzRowStyle] states:
  /// for example bold selected rows, grey disabled ones), merged
  /// over the row's text style; a row's [MzRowStyle.textStyle] goes over
  /// it. Resolved with all of a row's states at once, as Flutter's
  /// `DataTable.dataTextStyle`'s state properties are. Resolved with no
  /// state, it is the text style the table measures data cells in
  /// (auto-fit, cut-off tooltips, the rows' growth with the text scale).
  /// None when null (default).
  final WidgetStateProperty<TextStyle?>? rowTextStyle;

  /// The style of data and footer cells whose column sets no
  /// [MzColumn.cellStyle] (padding, alignment, fill, border, looks by
  /// state), and the looks by state of cells whose own style resolves
  /// null there. Painted by the row.
  final MzCellStyle? cellStyle;

  /// Grid lines.
  final MzTableBorder? border;

  /// The looks of data cells in their states (selected, focused, in a
  /// range, dirty, noted, with a validation result, flashing, a
  /// placeholder, merged) and of a highlighted column.
  final MzTableCellThemeData cellTheme;

  /// The looks of header cells: label, focus, alignment, band layout and
  /// the sort, filter and menu icons.
  final MzTableHeaderCellThemeData headerCellTheme;

  /// The expand and collapse toggles of group and tree rows: icons, their
  /// colour and size, the indent per level and the label padding.
  final MzTableToggleThemeData toggleTheme;

  /// The look of the checkboxes of a checkbox column (`MzCheckboxColumn`),
  /// as `DataTableThemeData.checkboxHorizontalMargin` and the checkbox
  /// theme style `DataTable`'s.
  final MzCheckboxStyle? selectionCheckbox;

  /// The look of the swipe action buttons (`MzRowSwiping`); null takes
  /// the tokens' colours.
  final MzSwipeActionThemeData? swipeActionTheme;

  /// The looks of the built-in cell editors (`MzCellTextEditor`,
  /// `MzCellCheckboxEditor`, `MzCellChoiceEditor`), for all and per kind;
  /// null keeps them dense and borderless.
  final MzCellEditorThemeData? editorTheme;

  /// The looks of pinned and minimized columns: the shadow at a pinned
  /// region's edge and the fills under pinned and minimized cells.
  final MzTablePinThemeData pinTheme;

  /// The table's own scrollbars. When null, the table shows the ones the
  /// app's [ScrollBehavior] builds (on desktop and web: a vertical one over
  /// the rows below the header, and a horizontal one with it over the
  /// bottom of the rows; none on touch platforms or with
  /// [ScrollBehavior.copyWith] `scrollbars: false`).
  final MzTableScrollbars? scrollbars;

  /// This theme with [other]'s non-null fields on top (sub-themes merge field
  /// by field).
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

  /// This theme with the row, header and group heights of [density]
  /// (explicit heights in this theme are replaced): compact 28 px rows and
  /// a 32 px header, standard 48 and 48 (the heights a table has when
  /// neither it nor its theme sets one, [defaultRowHeight]), comfortable 52
  /// and 56.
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

  /// Data row height.
  double get rowHeight => dataRowHeight ?? defaultRowHeight;

  /// Leaf header row height.
  double get headerHeight => headerTheme?.height ?? rowHeight;

  /// Column-group band height.
  double get bandHeight => bandTheme?.height ?? headerHeight;

  /// Footer row height.
  double get footerHeight => footerTheme?.height ?? rowHeight;

  /// Filter row height.
  double get filterRowHeight => filterRowTheme?.height ?? headerHeight;

  /// Group panel height.
  double get groupPanelHeight => groupPanelTheme?.height ?? rowHeight;

  /// The icon widget of [role]: [data] when given, else the [MzTableIcons]
  /// of [MzTableTokens.of] (through its builder).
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

  /// A copy with the given fields replaced.
  MzTableThemeData copyWith({
    MzTableTokens? tokens,
    Color? color,
    ShapeBorder? shape,
    double? elevation,
    Color? shadowColor,
    double? dataRowHeight,
    MzTableRowThemeData? headerTheme,
    MzTableRowThemeData? footerTheme,
    MzTableRowThemeData? bandTheme,
    MzTableRowThemeData? groupTheme,
    MzTableRowThemeData? filterRowTheme,
    MzTableRowThemeData? groupPanelTheme,
    WidgetStateProperty<MzRowDecoration?>? rowDecoration,
    MzRowDecoration? stripeDecoration,
    WidgetStateProperty<TextStyle?>? rowTextStyle,
    MzTableCellThemeData? cellTheme,
    MzTableToggleThemeData? toggleTheme,
    MzCheckboxStyle? selectionCheckbox,
    MzSwipeActionThemeData? swipeActionTheme,
    MzCellEditorThemeData? editorTheme,
    MzCellStyle? cellStyle,
    MzTableHeaderCellThemeData? headerCellTheme,
    MzTableBorder? border,
    MzTablePinThemeData? pinTheme,
    MzTableScrollbars? scrollbars,
  }) => MzTableThemeData(
    tokens: tokens ?? this.tokens,
    color: color ?? this.color,
    shape: shape ?? this.shape,
    elevation: elevation ?? this.elevation,
    shadowColor: shadowColor ?? this.shadowColor,
    dataRowHeight: dataRowHeight ?? this.dataRowHeight,
    headerTheme: headerTheme ?? this.headerTheme,
    footerTheme: footerTheme ?? this.footerTheme,
    bandTheme: bandTheme ?? this.bandTheme,
    groupTheme: groupTheme ?? this.groupTheme,
    filterRowTheme: filterRowTheme ?? this.filterRowTheme,
    groupPanelTheme: groupPanelTheme ?? this.groupPanelTheme,
    rowDecoration: rowDecoration ?? this.rowDecoration,
    stripeDecoration: stripeDecoration ?? this.stripeDecoration,
    rowTextStyle: rowTextStyle ?? this.rowTextStyle,
    cellStyle: cellStyle ?? this.cellStyle,
    border: border ?? this.border,
    scrollbars: scrollbars ?? this.scrollbars,
    cellTheme: cellTheme ?? this.cellTheme,
    headerCellTheme: headerCellTheme ?? this.headerCellTheme,
    toggleTheme: toggleTheme ?? this.toggleTheme,
    selectionCheckbox: selectionCheckbox ?? this.selectionCheckbox,
    swipeActionTheme: swipeActionTheme ?? this.swipeActionTheme,
    editorTheme: editorTheme ?? this.editorTheme,
    pinTheme: pinTheme ?? this.pinTheme,
  );

  /// Interpolates colours, sizes, shapes, paddings, text styles, lines,
  /// scrollbars, the checkbox and pin shadow looks and row heights;
  /// decorations, icons and the editor theme switch at the midpoint.
  ///
  /// A size that only one side sets (a row height, an indent, an icon
  /// size) switches at the midpoint instead of animating from zero, since
  /// an unset size means the table's default, not zero.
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

  /// The fill under stuck scrolled-past cells: the table [color], else
  /// the tokens' surface.
  @internal
  Color opaqueFill(MzTableTokens tokens) => color ?? tokens.colors.surface;

  /// The table surface decoration, or null when nothing is set.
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

  /// Whether [other] equals this theme in every field but [border], the
  /// one a row paints and never lays out with: a change of only the
  /// border repaints the rows.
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

  /// Whether layout-affecting fields (heights, paddings, alignments, icon
  /// sizes, indent, density, spacing, and text metrics) match [other].
  ///
  /// Paint-only fields (colors, borders, shadows, row/stripe decorations,
  /// token colors, toggle icon/guide colors) are excluded so
  /// `MzAnimatedTableTheme` transitions repaint rows at 120 FPS without
  /// triggering full row relayouts.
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
          _sameStateTextMetrics(rowTextStyle, other.rowTextStyle) &&
          _sameCellStyleLayout(cellStyle, other.cellStyle);

  /// Whether text and glyph colors baked into cached `Paragraph`s match
  /// [other] (assumed called when [equalsLayoutForRows] is true).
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

/// Interpolates two extents of a theme that may be unset: like
/// [ui.lerpDouble] when both are set, else the one of the nearer side, so
/// an unset extent (the table's default) never animates through zero.
@internal
double? mzLerpExtent(double? a, double? b, double t) => a == null || b == null
    ? _pick(a, b, t)
    : math.max(0, ui.lerpDouble(a, b, t)!);

T _pick<T>(T a, T b, double t) => t < 0.5 ? a : b;

const List<Set<WidgetState>> _kTextMetricStates = [
  <WidgetState>{},
  {WidgetState.disabled},
  {WidgetState.selected},
  {WidgetState.hovered},
  {WidgetState.focused},
];

bool _sameTextMetrics(TextStyle? a, TextStyle? b) {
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

bool _sameStateTextMetrics(
  WidgetStateProperty<TextStyle?>? a,
  WidgetStateProperty<TextStyle?>? b,
) {
  if (a == b) return true;
  if (a == null || b == null) return false;
  for (final s in _kTextMetricStates) {
    if (!_sameTextMetrics(a.resolve(s), b.resolve(s))) return false;
  }
  return true;
}

bool _sameCellStyleLayout(MzCellStyle? a, MzCellStyle? b) {
  if (a == b) return true;
  if (a == null || b == null) return false;
  return a.padding == b.padding &&
      a.alignment == b.alignment &&
      _sameStateTextMetrics(a.textStyle, b.textStyle);
}

bool _sameRowThemeLayout(MzTableRowThemeData? a, MzTableRowThemeData? b) {
  if (a == b) return true;
  if (a == null || b == null) return false;
  return a.height == b.height &&
      _sameTextMetrics(a.textStyle, b.textStyle) &&
      _sameCellStyleLayout(a.cellStyle, b.cellStyle);
}

bool _sameHeaderLabelMetrics(MzHeaderLabelStyle? a, MzHeaderLabelStyle? b) {
  if (a == b) return true;
  if (a == null || b == null) return false;
  return _sameTextMetrics(a.sorted, b.sorted) &&
      _sameTextMetrics(a.filtered, b.filtered) &&
      _sameTextMetrics(a.hovered, b.hovered) &&
      _sameTextMetrics(a.focused, b.focused);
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
      _sameTextMetrics(a.typography.body, b.typography.body) &&
      _sameTextMetrics(a.typography.label, b.typography.label) &&
      _sameTextMetrics(a.typography.caption, b.typography.caption);
}

BorderSide? _lerpSide(BorderSide? a, BorderSide? b, double t) =>
    a == null || b == null ? _pick(a, b, t) : BorderSide.lerp(a, b, t);

/// The one colour of every mark that must show at 3:1 on a row (the
/// focus rings, the selected row's bar, a checked box, a range's outline):
/// the accent, darkened toward the text colour until it shows at 3:1
/// against the fills it is drawn on (the surface, a selected row, a
/// selected and focused row, that row hovered), as some accents (iOS's
/// system blue) do not.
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

/// [theme] with its row and header heights grown by what [scaler] adds to
/// one line of the rows' text, so rows without an extent of their own keep
/// a large system text size in them (WCAG 1.4.4), as `MediaQuery`'s text
/// scaler grows a `ListTile`.
@internal
MzTableThemeData mzTableThemeWithTextScale(
  MzTableThemeData theme,
  TextStyle ambient,
  TextScaler scaler,
) {
  final text = ambient.merge(theme.rowTextStyle?.resolve(MzTableStates.none));
  final size = text.fontSize ?? kDefaultFontSize;
  final grow = (scaler.scale(size) - size) * (text.height ?? 1);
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

/// Style of one kind of table row (data, header, footer or group band).
///
/// See also:
///
///  * [MzTableThemeData], whose row, header, footer, band, group, filter
///    row and group panel themes are of this type.
@immutable
class MzTableRowThemeData with Diagnosticable {
  /// Creates a row theme.
  const MzTableRowThemeData({
    this.height,
    this.decoration,
    this.textStyle,
    this.cellStyle,
  });

  /// Row height.
  final double? height;

  /// Row decoration.
  final MzRowDecoration? decoration;

  /// Text style merged into the rows' default text style.
  final TextStyle? textStyle;

  /// The style (padding, alignment, fill, border, looks by state) of the
  /// cells of this kind of row whose column sets no [MzColumn.cellStyle].
  /// For data rows it replaces [MzTableThemeData.cellStyle], for the
  /// header [MzTableHeaderCellThemeData.style]. Null keeps those.
  final MzCellStyle? cellStyle;

  /// A copy with the given fields replaced.
  MzTableRowThemeData copyWith({
    double? height,
    MzRowDecoration? decoration,
    TextStyle? textStyle,
    MzCellStyle? cellStyle,
  }) => MzTableRowThemeData(
    height: height ?? this.height,
    decoration: decoration ?? this.decoration,
    textStyle: textStyle ?? this.textStyle,
    cellStyle: cellStyle ?? this.cellStyle,
  );

  /// This theme with [other]'s non-null fields on top.
  MzTableRowThemeData merge(MzTableRowThemeData? other) => other == null
      ? this
      : MzTableRowThemeData(
          height: other.height ?? height,
          decoration: other.decoration ?? decoration,
          textStyle: textStyle?.merge(other.textStyle) ?? other.textStyle,
          cellStyle: cellStyle?.merge(other.cellStyle) ?? other.cellStyle,
        );

  /// Linearly interpolates between two row themes.
  ///
  /// The [height] interpolates only when both sides set one; otherwise it
  /// switches at the midpoint, so an unset height (the table's default)
  /// never animates through zero. The [textStyle] interpolates; the
  /// decorations switch at the midpoint.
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

/// The looks of the expand and collapse toggles of a table's group and
/// tree rows ([MzTableThemeData.toggleTheme]): the icons, their colour
/// and size, the indent per nesting level, the padding of the label
/// after them, and optional paint-only tree connector guides. A null field
/// keeps the table's default.
@immutable
class MzTableToggleThemeData with Diagnosticable {
  /// Toggle looks; every one is optional.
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

  /// Indent per nesting level of group row labels; 16 when null.
  final double? indent;

  /// Padding of group row labels before the nesting indent; 8 on each
  /// side when null.
  final EdgeInsetsGeometry? labelPadding;

  /// Color of the expand / collapse markers (tokens: on-surface).
  final Color? iconColor;

  /// Size of the expand / collapse markers; 16 when null.
  final double? iconSize;

  /// Default paint-only tree connector configuration applied when a table's
  /// `MzTableTree.guides` is null.
  final MzTreeGuides? guides;

  /// Default resting color for tree connector lines (tokens: outline).
  final Color? guideColor;

  /// Default color for hovered tree guide rails/branches (tokens: primary).
  final Color? guideHoverColor;

  /// Default color for active tree guide rails/branches (tokens: primary).
  final Color? guideActiveColor;

  /// Default stroke thickness for tree connector lines; 1 when from tokens.
  final double? guideStrokeWidth;

  /// Default paint-only branch highlight and traveling glow effect applied to
  /// tree guides when `MzTreeGuides.highlight` is null.
  final MzTreeGuideHighlight? guideHighlight;

  /// Whether toggle geometry fields excluding paint-only icon/guide visuals
  /// match [other].
  @internal
  bool equalsExceptGuides(MzTableToggleThemeData other) =>
      other.indent == indent &&
      other.labelPadding == labelPadding &&
      other.iconSize == iconSize;

  /// This theme with the non-null fields of [other] on top.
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

  /// A copy with the given fields replaced.
  MzTableToggleThemeData copyWith({
    double? indent,
    EdgeInsetsGeometry? labelPadding,
    Color? iconColor,
    double? iconSize,
    MzTreeGuides? guides,
    Color? guideColor,
    Color? guideHoverColor,
    Color? guideActiveColor,
    double? guideStrokeWidth,
    MzTreeGuideHighlight? guideHighlight,
  }) => MzTableToggleThemeData(
    indent: indent ?? this.indent,
    labelPadding: labelPadding ?? this.labelPadding,
    iconColor: iconColor ?? this.iconColor,
    iconSize: iconSize ?? this.iconSize,
    guides: guides ?? this.guides,
    guideColor: guideColor ?? this.guideColor,
    guideHoverColor: guideHoverColor ?? this.guideHoverColor,
    guideActiveColor: guideActiveColor ?? this.guideActiveColor,
    guideStrokeWidth: guideStrokeWidth ?? this.guideStrokeWidth,
    guideHighlight: guideHighlight ?? this.guideHighlight,
  );

  /// Interpolates between [a] and [b]; [a] at 0 and [b] at 1.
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
      labelPadding: EdgeInsetsGeometry.lerp(a.labelPadding, b.labelPadding, t),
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

/// The looks of a table's header cells: their decoration, label style
/// and padding, focus colour, alignment with the cells, band layout, the
/// sort, filter and menu icons and the shadow of a header cell a column
/// move lifts ([MzTableThemeData.headerCellTheme]),
/// like a sub-theme of `ThemeData`. A null field keeps the table's
/// default.
@immutable
class MzTableHeaderCellThemeData with Diagnosticable {
  /// Header cell looks; every one is optional.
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

  /// Header cells of columns without their own style.
  final MzCellStyle? style;

  /// Header label text styles by column state (sorted, filtered, hovered,
  /// focused), merged over [MzTableThemeData.headerTheme]'s text style.
  final MzHeaderLabelStyle? labelStyle;

  /// Padding around each default header label; 8 on each side when null.
  /// A column's [MzColumn.headerStyle] with a padding pads the cell in its
  /// place.
  final EdgeInsetsGeometry? labelPadding;

  /// Overlay of a header cell with keyboard focus (tokens: focus).
  final Color? focusColor;

  /// Whether default header labels take their column's
  /// [MzColumn.textAlignment], so a right-aligned number column gets a
  /// right-aligned header. A column's [MzColumn.headerAlignment] (its
  /// header style's alignment, or the end of a numeric column) wins.
  /// On (matches cell alignment) when null.
  final bool? alignsWithCells;

  /// How the header lays out the bands of column groups: one band per
  /// level ([MzBandLayout.levels], the default) or groups sitting on their
  /// children with shallower cells grown upward ([MzBandLayout.spanned]).
  final MzBandLayout? bandLayout;

  /// Color of the sort indicator.
  final Color? sortIconColor;

  /// Size of the sort indicator.
  final double? sortIconSize;

  /// Where header cells put the sort indicator: at the cell's end (the
  /// default), right after the label, or at the start. A column's own
  /// [MzColumn.sortIconPosition] wins.
  final MzSortIconPosition? sortIconPosition;

  /// Size of the filter marker of a filtered column header; 14 when
  /// null.
  final double? filterIconSize;

  /// Size of the column menu button of a header cell; 16 when null.
  final double? menuIconSize;

  /// The shadow of the lifted copy of a header cell a column move drags
  /// (`MzSliverTable.columnReordering`); the design tokens' shadow
  /// (`MzTableColors.shadow`) when null.
  final Color? reorderShadowColor;

  /// This theme with the non-null fields of [other] on top.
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

  /// A copy with the given fields replaced.
  MzTableHeaderCellThemeData copyWith({
    MzCellStyle? style,
    MzHeaderLabelStyle? labelStyle,
    EdgeInsetsGeometry? labelPadding,
    Color? focusColor,
    bool? alignsWithCells,
    MzBandLayout? bandLayout,
    Color? sortIconColor,
    double? sortIconSize,
    MzSortIconPosition? sortIconPosition,
    double? filterIconSize,
    double? menuIconSize,
    Color? reorderShadowColor,
  }) => MzTableHeaderCellThemeData(
    style: style ?? this.style,
    labelStyle: labelStyle ?? this.labelStyle,
    labelPadding: labelPadding ?? this.labelPadding,
    focusColor: focusColor ?? this.focusColor,
    alignsWithCells: alignsWithCells ?? this.alignsWithCells,
    bandLayout: bandLayout ?? this.bandLayout,
    sortIconColor: sortIconColor ?? this.sortIconColor,
    sortIconSize: sortIconSize ?? this.sortIconSize,
    sortIconPosition: sortIconPosition ?? this.sortIconPosition,
    filterIconSize: filterIconSize ?? this.filterIconSize,
    menuIconSize: menuIconSize ?? this.menuIconSize,
    reorderShadowColor: reorderShadowColor ?? this.reorderShadowColor,
  );

  /// Interpolates between [a] and [b]; [a] at 0 and [b] at 1.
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
      labelPadding: EdgeInsetsGeometry.lerp(a.labelPadding, b.labelPadding, t),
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

/// The looks a table gives its data cells by state: selected, focused, in
/// the active range, dirty, with a note, with a validation result, the
/// fill handle, placeholders, flashes, merged cells and highlighted
/// columns ([MzTableThemeData.cellTheme]), like a sub-theme of
/// `ThemeData`. A null field keeps the table's default.
@immutable
class MzTableCellThemeData with Diagnosticable {
  /// Cell looks; every one is optional.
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

  /// Fill of data cells in each state, as Flutter's
  /// `DataTable.dataRowColor` is for rows: [WidgetState.selected]
  /// (selected cells and cell ranges when the cell decoration sets no
  /// `selectionColor`; tokens: [MzTableColors.selection]),
  /// [WidgetState.focused] (the keyboard-focused cell with
  /// `MzTableNavigation.cells`, in columns without their own
  /// [MzColumn.cellStyle], whose decoration sets its own
  /// `focusColor`; tokens: focus) and [MzTableState.dirty] (cells edited
  /// since the last accepted state, `MzTableEditing`, or marked dirty,
  /// `MzCellMarks`; tokens: [MzTableColors.success] at 16 %). Each state is
  /// resolved on its own ([colorFor]).
  final WidgetStateProperty<Color?>? color;

  /// The fill of [color] in [state] alone (a [WidgetState] or an
  /// [MzTableState]).
  Color? colorFor(WidgetStatesConstraint state) =>
      color?.resolve(MzTableStates.of(state));

  /// A ring around the keyboard-focused cell with
  /// `MzTableNavigation.cells`,
  /// in columns without their own [MzColumn.cellStyle] (a column's
  /// decoration sets its own `focusBorder`), and around a focused header
  /// cell. By default 2 px in the tokens' primary colour; none when null.
  final BorderSide? focusedBorder;

  /// An outline drawn around each selected cell range
  /// (`MzTableSelection.cells(range: true)`), Excel style. None when null.
  final BorderSide? rangeBorder;

  /// Corner mark of cells with a note ([MzColumn.noteOf]; tokens:
  /// [MzTableColors.warning]).
  final Color? noteMarkerColor;

  /// Frame of cells with a validation error (tokens:
  /// [MzTableColors.error]).
  final Color? errorColor;

  /// Validation message of `MzCellTextEditor` (tokens: error colour).
  final TextStyle? errorTextStyle;

  /// Frame of cells whose validation returned a warning
  /// (`MzValidation.warning`; tokens: [MzTableColors.warning]).
  final Color? warningColor;

  /// Frame of cells whose validation returned an info note
  /// (`MzValidation.info`; tokens: [MzTableColors.primary]).
  final Color? infoColor;

  /// Fill handle of the active cell range (tokens: primary).
  final Color? fillHandleColor;

  /// Skeleton bars of rows that have not loaded yet
  /// (`MzTableRowKind.placeholder`; tokens: on-surface at 8 %).
  final Color? placeholderColor;

  /// Brief highlight of a flashing cell (`MzCellMarks`) whose value
  /// changed (tokens: primary at 24 %); it fades out over [flashDuration].
  final Color? flashColor;

  /// How long a changed cell flashes (tokens: twice the long motion, so
  /// reduced motion, `MzTableMotion.none`, turns flashing off).
  final Duration? flashDuration;

  /// Colour of the saving indicator painted on cells currently saving
  /// (`MzTableEditing.saving` or `MzCellMarks.isSavingAt`; tokens: primary).
  final Color? savingColor;

  /// Built-in indicator style for saving cells; defaults to
  /// [MzCellSavingStyle.line] when null.
  final MzCellSavingStyle? savingStyle;

  /// Placement of the saving indicator within the cell (resolved with the
  /// table's [TextDirection]): defaults to bottom edge for
  /// [MzCellSavingStyle.line] and [AlignmentDirectional.topEnd] for
  /// [MzCellSavingStyle.spinner] and [MzCellSavingStyle.dot].
  final AlignmentGeometry? savingAlignment;

  /// Stroke thickness of the [MzCellSavingStyle.line] and
  /// [MzCellSavingStyle.spinner] saving indicators; defaults to `2.0`.
  final double? savingThickness;

  /// Diameter of the [MzCellSavingStyle.spinner] (default `12.0`) and
  /// [MzCellSavingStyle.dot] (default `6.0`) saving indicators.
  final double? savingSize;

  /// Cycle duration of animated saving indicators; defaults to `1200ms`.
  final Duration? savingPeriod;

  /// Optional custom canvas painter overriding [savingStyle] for saving cells.
  final MzCellSavingPainter? savingPainter;

  /// Fill of a cell merged over several rows ([MzColumn.spanRows]),
  /// painted over the row decorations it covers (tokens: surface).
  final Color? rowSpanColor;

  /// Vertical placement of a merged cell's content within its row span
  /// ([MzColumn.spanRows], [MzColumn.spanRowsWhen],
  /// `MzMergedCells.mergesDown`); defaults to [MzRowSpanAlignment.sticky]
  /// when null.
  final MzRowSpanAlignment? rowSpanAlignment;

  /// Fill of the cells of highlighted columns (`MzTableStyle.column`
  /// styles that are highlighted without a decoration) across every row
  /// (its scope is ignored); tokens: on-surface at 8 % (a faint tint of
  /// the ambient text color when null).
  final MzRowDecoration? highlightedColumnDecoration;

  /// Optional canvas-painted resting and hover affordance drawn on enabled
  /// editable cells when no editor is open (for example
  /// [MzCellStyle.inputField]). Null (the default) paints nothing at zero
  /// cost.
  final MzCellStyle? editableCellStyle;

  /// Inset inside each editable cell's bounds used to paint
  /// [editableCellStyle]; defaults to `EdgeInsets.symmetric(horizontal: 4,
  /// vertical: 4)` when null.
  final EdgeInsetsGeometry? editableCellInset;

  /// This theme with the non-null fields of [other] on top.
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

  /// A copy with the given fields replaced.
  MzTableCellThemeData copyWith({
    WidgetStateProperty<Color?>? color,
    BorderSide? focusedBorder,
    BorderSide? rangeBorder,
    Color? noteMarkerColor,
    Color? errorColor,
    TextStyle? errorTextStyle,
    Color? warningColor,
    Color? infoColor,
    Color? fillHandleColor,
    Color? placeholderColor,
    Color? flashColor,
    Duration? flashDuration,
    Color? savingColor,
    MzCellSavingStyle? savingStyle,
    AlignmentGeometry? savingAlignment,
    double? savingThickness,
    double? savingSize,
    Duration? savingPeriod,
    MzCellSavingPainter? savingPainter,
    Color? rowSpanColor,
    MzRowSpanAlignment? rowSpanAlignment,
    MzRowDecoration? highlightedColumnDecoration,
    MzCellStyle? editableCellStyle,
    EdgeInsetsGeometry? editableCellInset,
  }) => MzTableCellThemeData(
    color: color ?? this.color,
    focusedBorder: focusedBorder ?? this.focusedBorder,
    rangeBorder: rangeBorder ?? this.rangeBorder,
    noteMarkerColor: noteMarkerColor ?? this.noteMarkerColor,
    errorColor: errorColor ?? this.errorColor,
    errorTextStyle: errorTextStyle ?? this.errorTextStyle,
    warningColor: warningColor ?? this.warningColor,
    infoColor: infoColor ?? this.infoColor,
    fillHandleColor: fillHandleColor ?? this.fillHandleColor,
    placeholderColor: placeholderColor ?? this.placeholderColor,
    flashColor: flashColor ?? this.flashColor,
    flashDuration: flashDuration ?? this.flashDuration,
    savingColor: savingColor ?? this.savingColor,
    savingStyle: savingStyle ?? this.savingStyle,
    savingAlignment: savingAlignment ?? this.savingAlignment,
    savingThickness: savingThickness ?? this.savingThickness,
    savingSize: savingSize ?? this.savingSize,
    savingPeriod: savingPeriod ?? this.savingPeriod,
    savingPainter: savingPainter ?? this.savingPainter,
    rowSpanColor: rowSpanColor ?? this.rowSpanColor,
    rowSpanAlignment: rowSpanAlignment ?? this.rowSpanAlignment,
    highlightedColumnDecoration:
        highlightedColumnDecoration ?? this.highlightedColumnDecoration,
    editableCellStyle: editableCellStyle ?? this.editableCellStyle,
    editableCellInset: editableCellInset ?? this.editableCellInset,
  );

  /// Interpolates between [a] and [b]; [a] at 0 and [b] at 1.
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
      savingThickness: ui.lerpDouble(a.savingThickness, b.savingThickness, t),
      savingSize: ui.lerpDouble(a.savingSize, b.savingSize, t),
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
        t,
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
