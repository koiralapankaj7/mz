/// @docImport 'package:mz_table/src/cells/mz_cell_marks.dart';
/// @docImport 'package:mz_table/src/rows/mz_table_app_row.dart';
/// @docImport 'package:mz_table/src/theme/mz_table_style.dart';
/// @docImport 'package:mz_table/src/theme/mz_table_theme_data.dart';
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/theme/mz_table_style.dart';

const Object _unset = Object();
T? _opt<T>(Object? value, T? current) =>
    identical(value, _unset) ? current : value as T?;

/// Visual appearance and content layout configuration for a table cell.
///
/// State-dependent properties are [WidgetStateProperty] values resolved against
/// the cell's [MzTableStates] ([WidgetState.hovered], [WidgetState.focused],
/// [WidgetState.selected], [WidgetState.disabled], and when applicable
/// [MzTableState.columnHighlighted] and [MzTableState.rowHovered]). Leaving a
/// field `null`—or resolving to `null` for a specific state—falls through to
/// lower-precedence table defaults such as [MzTableCellThemeData.color] and
/// [MzTableCellThemeData.focusedBorder].
///
/// [MzCellStyle] is used consistently across every styling layer:
///
///  * [MzColumn.cellStyle] and [MzColumn.headerStyle] for a column's data and
///    header cells.
///  * [MzTableThemeData.cellStyle] for theme-wide defaults.
///  * [MzTableStyle.cell] for table-level per-column overrides.
///  * [MzColumn.cellFormat] and [MzCellMarks.formatAt] for data-driven
///    conditional formatting (resolved with empty state sets).
///
/// ```dart
/// MzCellStyle.from(
///   background: const Color(0xFFF5F7FA),
///   hoveredBackground: const Color(0xFFE8EEF5),
///   textStyle: const TextStyle(fontWeight: FontWeight.w600),
///   padding: const EdgeInsets.symmetric(horizontal: 12),
/// )
/// ```
///
/// See also:
///
///  * [MzCellStyle.from], which builds a style from concrete per-state values.
///  * [MzCellStyle.inputField], which styles editable cells as inset fields.
///  * [MzTableStyle], which applies row, column, and cell styles to a table.
@immutable
class MzCellStyle with Diagnosticable {
  /// Creates an [MzCellStyle] from state-aware properties and layout metrics.
  const MzCellStyle({
    this.background,
    this.gradient,
    this.border,
    this.borderRadius,
    this.textStyle,
    this.cursor,
    this.padding,
    this.alignment,
  });

  /// Creates an [MzCellStyle] from concrete per-state color and border values.
  ///
  /// Background colors resolve in precedence order: [disabledBackground],
  /// [selectedBackground], [focusedBackground], [hoveredBackground], then
  /// [background]. Borders resolve [focusedBorder] when focused and [border]
  /// otherwise. Leaving [selectedBackground], [focusedBackground], or
  /// [focusedBorder] `null` preserves the table theme's selection fill, focus
  /// fill, and focus ring for those states.
  factory MzCellStyle.from({
    Color? background,
    Color? hoveredBackground,
    Color? focusedBackground,
    Color? selectedBackground,
    Color? disabledBackground,
    Gradient? gradient,
    BoxBorder? border,
    BoxBorder? focusedBorder,
    BorderRadius? borderRadius,
    TextStyle? textStyle,
    MouseCursor? cursor,
    EdgeInsetsGeometry? padding,
    AlignmentGeometry? alignment,
  }) => MzCellStyle(
    background:
        (background ??
                hoveredBackground ??
                focusedBackground ??
                selectedBackground ??
                disabledBackground) ==
            null
        ? null
        : WidgetStateProperty<Color?>.fromMap({
            if (disabledBackground != null)
              WidgetState.disabled: disabledBackground,
            WidgetState.selected: selectedBackground,
            WidgetState.focused: focusedBackground,
            if (hoveredBackground != null)
              WidgetState.hovered: hoveredBackground,
            WidgetState.any: background,
          }),
    gradient: gradient,
    border: border == null && focusedBorder == null
        ? null
        : WidgetStateProperty<BoxBorder?>.fromMap({
            WidgetState.focused: focusedBorder,
            WidgetState.any: border,
          }),
    borderRadius: borderRadius,
    textStyle: mzAllStates(textStyle),
    cursor: mzAllStates(cursor),
    padding: padding,
    alignment: alignment,
  );

  /// Creates an inset outlined or [underlined] input-field [MzCellStyle] for
  /// resting, hovered, and disabled editable cells.
  ///
  /// Commonly assigned to [MzTableCellThemeData.editableCellStyle].
  /// [borderWidth] defaults to `1`, [underlined] defaults to `false`, and
  /// [cursor] defaults to [SystemMouseCursors.text].
  factory MzCellStyle.inputField({
    Color? fillColor,
    Color? hoverFillColor,
    Color? disabledFillColor,
    Color? borderColor,
    Color? hoverBorderColor,
    Color? disabledBorderColor,
    BorderRadius? borderRadius,
    double borderWidth = 1,
    bool underlined = false,
    EdgeInsetsGeometry? padding,
    TextStyle? textStyle,
    MouseCursor? cursor = SystemMouseCursors.text,
  }) {
    BoxBorder makeBorder(Color color) {
      final side = BorderSide(color: color, width: borderWidth);
      return underlined ? Border(bottom: side) : Border.fromBorderSide(side);
    }

    return MzCellStyle(
      background:
          fillColor == null &&
              hoverFillColor == null &&
              disabledFillColor == null
          ? null
          : WidgetStateProperty<Color?>.fromMap({
              if (disabledFillColor != null)
                WidgetState.disabled: disabledFillColor,
              if (hoverFillColor != null) WidgetState.hovered: hoverFillColor,
              WidgetState.any: fillColor,
            }),
      border:
          borderColor == null &&
              hoverBorderColor == null &&
              disabledBorderColor == null
          ? null
          : WidgetStateProperty<BoxBorder?>.fromMap({
              if (disabledBorderColor != null)
                WidgetState.disabled: makeBorder(disabledBorderColor),
              if (hoverBorderColor != null)
                WidgetState.hovered: makeBorder(hoverBorderColor),
              if (borderColor != null) WidgetState.any: makeBorder(borderColor),
            }),
      borderRadius: borderRadius,
      padding: padding,
      textStyle: mzAllStates(textStyle),
      cursor: mzAllStates(cursor),
    );
  }

  /// The solid fill color painted behind the cell's content.
  ///
  /// Ignored when [gradient] is non-null.
  final WidgetStateProperty<Color?>? background;

  /// The gradient fill painted behind the cell's content in place of
  /// [background].
  final Gradient? gradient;

  /// The border painted around the cell.
  ///
  /// While the cell is focused, this border is painted above the cell's
  /// content as a focus ring.
  final WidgetStateProperty<BoxBorder?>? border;

  /// The corner radius applied to [background] and uniform-color [Border]
  /// borders.
  final BorderRadius? borderRadius;

  /// The text style merged over the row's default style and beneath cell-level
  /// span or widget styles.
  ///
  /// State changes repaint painted text and update text styles around mounted
  /// widgets without altering row height.
  final WidgetStateProperty<TextStyle?>? textStyle;

  /// The mouse cursor displayed while hovering the cell.
  ///
  /// When `null` or [MouseCursor.defer], inherits the row's cursor.
  final WidgetStateProperty<MouseCursor?>? cursor;

  /// The interior padding inset around the cell's content.
  ///
  /// Directional insets resolve against the row's [TextDirection].
  final EdgeInsetsGeometry? padding;

  /// The alignment of the cell's content inside its padded bounds.
  ///
  /// When `null`, content is constrained tightly to the padded bounds.
  final AlignmentGeometry? alignment;

  /// Whether any of the paint looks is set.
  @internal
  bool get paints => background != null || gradient != null || border != null;

  /// Whether a hover may change what the cell paints or its cursor: the
  /// row then tracks the mouse over the cell.
  @internal
  bool get followsHover =>
      cursor != null ||
      _answersHover(background) ||
      _answersHover(border) ||
      _answersHover(textStyle);

  static bool _answersHover<V>(WidgetStateProperty<V?>? p) =>
      p != null &&
      p is! WidgetStatePropertyAll<V?> &&
      (p.resolve(MzTableStates.of(WidgetState.hovered)) !=
              p.resolve(MzTableStates.none) ||
          p.resolve(const {WidgetState.selected, WidgetState.hovered}) !=
              p.resolve(MzTableStates.of(WidgetState.selected)));

  /// Returns a copy of this style with the provided fields replaced.
  ///
  /// Pass `null` explicitly for any field to clear it; omit it to preserve
  /// the existing value.
  MzCellStyle copyWith({
    Object? background = _unset,
    Object? gradient = _unset,
    Object? border = _unset,
    Object? borderRadius = _unset,
    Object? textStyle = _unset,
    Object? cursor = _unset,
    Object? padding = _unset,
    Object? alignment = _unset,
  }) => MzCellStyle(
    background: _opt(background, this.background),
    gradient: _opt(gradient, this.gradient),
    border: _opt(border, this.border),
    borderRadius: _opt(borderRadius, this.borderRadius),
    textStyle: _opt(textStyle, this.textStyle),
    cursor: _opt(cursor, this.cursor),
    padding: _opt(padding, this.padding),
    alignment: _opt(alignment, this.alignment),
  );

  /// Returns a new [MzCellStyle] with [other] layered on top of this style.
  ///
  /// For every [WidgetStateProperty], [other] is resolved first and falls back
  /// to this style where [other] resolves to `null`; [textStyle] entries are
  /// merged. Returns `this` when [other] is `null`.
  MzCellStyle merge(MzCellStyle? other) {
    if (other == null) return this;
    return MzCellStyle(
      background: MzStateMerge.of(background, other.background),
      gradient: other.gradient ?? gradient,
      border: MzStateMerge.of(border, other.border),
      borderRadius: other.borderRadius ?? borderRadius,
      textStyle: MzTextStyleMerge.of(textStyle, other.textStyle),
      cursor: MzStateMerge.of(cursor, other.cursor),
      padding: other.padding ?? padding,
      alignment: other.alignment ?? alignment,
    );
  }

  /// Linearly interpolates between [a] and [b] at fraction [t].
  ///
  /// Returns [a] at `t == 0` and [b] at `t == 1`.
  static MzCellStyle? lerp(MzCellStyle? a, MzCellStyle? b, double t) {
    if (identical(a, b)) return a;
    // The ends are the styles themselves (see MzTableThemeData.lerp).
    if (t == 0) return a;
    if (t == 1) return b;
    return MzCellStyle(
      background: _lerp(a?.background, b?.background, t, Color.lerp),
      gradient: Gradient.lerp(a?.gradient, b?.gradient, t),
      border: _lerp(a?.border, b?.border, t, BoxBorder.lerp),
      borderRadius: BorderRadius.lerp(a?.borderRadius, b?.borderRadius, t),
      textStyle: _lerp(a?.textStyle, b?.textStyle, t, TextStyle.lerp),
      cursor: t < 0.5 ? a?.cursor : b?.cursor,
      padding: EdgeInsetsGeometry.lerp(a?.padding, b?.padding, t.clamp(0, 1)),
      alignment: AlignmentGeometry.lerp(a?.alignment, b?.alignment, t),
    );
  }

  // Wrapper around WidgetStateProperty.lerp that preserves shared references.
  static WidgetStateProperty<V?>? _lerp<V>(
    WidgetStateProperty<V?>? a,
    WidgetStateProperty<V?>? b,
    double t,
    V? Function(V?, V?, double) lerp,
  ) => a == b ? a : WidgetStateProperty.lerp<V?>(a, b, t, lerp);

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    void prop(String name, Object? value) =>
        properties.add(DiagnosticsProperty(name, value, defaultValue: null));
    prop('background', background);
    prop('gradient', gradient);
    prop('border', border);
    prop('borderRadius', borderRadius);
    prop('textStyle', textStyle);
    prop('cursor', cursor);
    prop('padding', padding);
    prop('alignment', alignment);
  }

  Object get _fields => (
    background,
    gradient,
    border,
    borderRadius,
    textStyle,
    cursor,
    padding,
    alignment,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzCellStyle && other._fields == _fields);

  @override
  int get hashCode => _fields.hashCode;
}

/// Signature for [MzTableStyle.cell] returning a table-level [MzCellStyle]
/// override for [column].
///
/// Returning `null` retains [MzColumn.cellStyle]. Because styles returned here
/// are resolved once per column and state set across all rows, row-dependent
/// styling belongs in [MzColumn.cellFormat], [MzTableStyle.row], or
/// [MzTableStyle.painter].
typedef MzCellStyleBuilder = MzCellStyle? Function(MzColumn column);

/// Semantic state overrides for an individual cell inside an [MzTableRow.cells]
/// row.
///
/// Any `null` field inherits the enclosing row's semantic defaults (enabled,
/// unselected, unfocused).
///
/// See also:
///
///  * [MzTableRow.cells], which accepts per-cell [MzCellSemantics] metadata.
@immutable
class MzCellSemantics {
  /// Creates an [MzCellSemantics] with optional state and action overrides.
  const MzCellSemantics({
    this.enabled,
    this.selected,
    this.focused,
    this.actions,
  });

  /// Whether the cell accepts user interaction.
  final bool? enabled;

  /// Whether the cell is currently selected.
  final bool? selected;

  /// Whether the cell currently holds keyboard focus.
  final bool? focused;

  /// Custom accessibility actions exposed on this cell to assistive
  /// technologies.
  final Map<CustomSemanticsAction, VoidCallback>? actions;

  @override
  bool operator ==(Object other) =>
      other is MzCellSemantics &&
      other.enabled == enabled &&
      other.selected == selected &&
      other.focused == focused &&
      mapEquals(other.actions, actions);

  @override
  int get hashCode => Object.hash(
    enabled,
    selected,
    focused,
    actions == null ? null : Object.hashAllUnordered(actions!.keys),
  );
}

/// Built-in canvas cell painters for [MzColumn.paint].
///
/// Each factory returns an [MzCellPaintCallback] that paints directly onto the
/// row canvas without mounting per-cell widgets.
abstract final class MzCellPaints {
  /// Returns an [MzCellPaintCallback] that paints a horizontal progress bar
  /// for each row's normalized [value] (clamped to `[0.0, 1.0]`).
  ///
  /// The bar is vertically centered inside [padding] (defaulting to
  /// `EdgeInsets.symmetric(horizontal: 8)`), drawn at [thickness] logical
  /// pixels (defaulting to `6`), and fills from the start edge of
  /// [textDirection] (defaulting to [TextDirection.ltr]). When [track] is
  /// `null`, the track defaults to [color] at 24% of its alpha. Non-positive
  /// or non-finite [thickness] values return a no-op painter.
  ///
  /// Because painters do not receive a [BuildContext], theme colors can be
  /// supplied directly via [color] and [track] when constructing the column.
  static MzCellPaintCallback progress(
    double Function(int row) value, {
    Color color = const Color(0xff2196f3),
    Color? track,
    double thickness = 6,
    EdgeInsets padding = const EdgeInsets.symmetric(horizontal: 8),
    TextDirection textDirection = TextDirection.ltr,
  }) {
    if (!(thickness > 0) || !thickness.isFinite) return (_, _, _) {};
    final trackPaint = Paint()
      ..color = track ?? color.withValues(alpha: color.a * 0.24);
    final barPaint = Paint()..color = color;
    final radius = Radius.circular(thickness / 2);
    return (canvas, rect, row) {
      final inner = padding.deflateRect(rect);
      if (!(inner.width > 0)) return;
      final top = inner.center.dy - thickness / 2;
      final bar = Rect.fromLTWH(inner.left, top, inner.width, thickness);
      canvas.drawRRect(RRect.fromRectAndRadius(bar, radius), trackPaint);
      final fraction = value(row).clamp(0.0, 1.0);
      if (!(fraction > 0)) return;
      final filled = bar.width * fraction;
      final x = textDirection == TextDirection.rtl
          ? bar.right - filled
          : bar.left;
      canvas.drawRRect(
        RRect.fromLTRBR(x, top, x + filled, top + thickness, radius),
        barPaint,
      );
    };
  }
}
