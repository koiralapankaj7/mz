/// @docImport 'package:mz_table/src/rows/mz_table_app_row.dart';
/// @docImport 'package:mz_table/src/theme/mz_table_style.dart';
/// @docImport 'package:mz_table/src/theme/mz_table_theme_data.dart';
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/theme/mz_table_style.dart';

/// How a cell looks and lays its content out, as Flutter's `ButtonStyle`
/// is for a button: the looks are [WidgetStateProperty]s, resolved with
/// the cell's states ([MzTableStates]: [WidgetState.hovered],
/// [WidgetState.focused], [WidgetState.selected], [WidgetState.disabled],
/// and, where a table resolves it, [MzTableState.columnHighlighted] and
/// [MzTableState.rowHovered]); a null field, or a property that resolves
/// to null in a state, keeps what the cell would paint without it.
///
/// The one cell look of the table, wherever it comes from:
///
///  * [MzColumn.cellStyle] and [MzColumn.headerStyle], a column's cells
///    and header cell;
///  * [MzTableThemeData.cellStyle] (and the row and header themes'),
///    the cells whose column sets none;
///  * [MzTableStyle.cell], a table's look of each column's cells over
///    theirs;
///  * [MzColumn.cellFormat] and `MzCellMarks.formatAt`, a look from the
///    cell's data (conditional formatting), resolved with no states.
///
/// A state a property answers for hides the table's own look in that
/// state ([MzTableCellThemeData.color] for a selected or focused cell,
/// [MzTableCellThemeData.focusedBorder] for the focus ring): resolve null
/// there to keep it, as `DataRow.color` does over `DataTable`'s.
@immutable
class MzCellStyle with Diagnosticable {
  /// Creates a cell style.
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

  /// A style from plain values, as `TextButton.styleFrom` is for a button:
  /// [background] and [border] at rest, the [hoveredBackground],
  /// [focusedBackground], [selectedBackground] and [disabledBackground] of
  /// those states (in that order of precedence: disabled, selected,
  /// focused, hovered), and the [focusedBorder] drawn as the focus ring.
  ///
  /// A selected or focused cell given no look of that state keeps the
  /// table's (the theme's selection and focus fills and focus ring), over
  /// [background] and in place of [border].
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

  /// An input-field resting, hover, and disabled style for editable cells
  /// ([MzTableCellThemeData.editableCellStyle]): paints an inset outlined or
  /// [underlined] box with optional [fillColor] / [hoverFillColor] /
  /// [disabledFillColor], [borderColor] / [hoverBorderColor] /
  /// [disabledBorderColor] (at [borderWidth]), [borderRadius], [padding],
  /// [textStyle], and mouse [cursor] (defaults to [SystemMouseCursors.text]).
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

  /// Fill of the whole cell, under its content. Ignored where [gradient]
  /// is set.
  final WidgetStateProperty<Color?>? background;

  /// Gradient fill of the cell, in place of [background].
  final Gradient? gradient;

  /// Border drawn around the cell. While the cell is focused it is drawn
  /// over the cell's content, as a focus ring.
  final WidgetStateProperty<BoxBorder?>? border;

  /// Rounds [border] and [background] for a [Border] with one color.
  final BorderRadius? borderRadius;

  /// Text style of the cell, merged over the row's, under the cell's own
  /// (a painted cell's span styles, or a mounted widget's own style). A
  /// change of
  /// state repaints painted text and rebuilds only the text style around a
  /// mounted cell; the row height does not follow it.
  final WidgetStateProperty<TextStyle?>? textStyle;

  /// Mouse cursor while the cell is hovered; null (or [MouseCursor.defer])
  /// keeps the row's.
  final WidgetStateProperty<MouseCursor?>? cursor;

  /// Inset of the cell's content: it is laid out in the cell less this.
  /// Directional insets follow the row's text direction.
  final EdgeInsetsGeometry? padding;

  /// Where the content sits in the padded cell; null lays it out tight to
  /// the padded cell.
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

  /// A copy with the given fields replaced.
  MzCellStyle copyWith({
    WidgetStateProperty<Color?>? background,
    Gradient? gradient,
    WidgetStateProperty<BoxBorder?>? border,
    BorderRadius? borderRadius,
    WidgetStateProperty<TextStyle?>? textStyle,
    WidgetStateProperty<MouseCursor?>? cursor,
    EdgeInsetsGeometry? padding,
    AlignmentGeometry? alignment,
  }) => MzCellStyle(
    background: background ?? this.background,
    gradient: gradient ?? this.gradient,
    border: border ?? this.border,
    borderRadius: borderRadius ?? this.borderRadius,
    textStyle: textStyle ?? this.textStyle,
    cursor: cursor ?? this.cursor,
    padding: padding ?? this.padding,
    alignment: alignment ?? this.alignment,
  );

  /// This style with [other] over it, as `ButtonStyle.merge`: each of
  /// [other]'s properties answers first in every state, this style's where
  /// it answers null; text styles merge.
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

  /// Interpolates between [a] and [b] at [t], as `ButtonStyle.lerp`.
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
      padding: EdgeInsetsGeometry.lerp(a?.padding, b?.padding, t),
      alignment: AlignmentGeometry.lerp(a?.alignment, b?.alignment, t),
    );
  }

  /// [WidgetStateProperty.lerp], keeping a property the ends share.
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

/// The look of [column]'s cells in a table ([MzTableStyle.cell]), over the
/// column's own ([MzColumn.cellStyle]); null keeps the column's. It gets no
/// row: its answers are shared by every row (resolved once per column and
/// set of states), so a row scrolled into view finds its cells' looks
/// without calling it. A look that depends on the row's item belongs in
/// [MzColumn.cellFormat], `MzTableStyle.row` or the cell's painter.
typedef MzCellStyleBuilder = MzCellStyle? Function(MzColumn column);

/// What a screen reader hears of one cell's state in an app's row
/// ([MzTableRow.cells] `cellSemantics`), as `Semantics(enabled:,
/// selected:, focused:)` says it of a widget. A null field keeps the
/// row's: enabled, not selected, not focused.
@immutable
class MzCellSemantics {
  /// A cell's semantics state.
  const MzCellSemantics({
    this.enabled,
    this.selected,
    this.focused,
    this.actions,
  });

  /// Whether the cell takes input.
  final bool? enabled;

  /// Whether the cell is selected.
  final bool? selected;

  /// Whether the cell has the keyboard focus.
  final bool? focused;

  /// The cell's own actions a screen reader offers (an "Edit").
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

/// Ready-made [MzColumn.paint] drawings, painted by the row with no widget,
/// as a `CustomPainter` paints.
abstract final class MzCellPaints {
  /// A horizontal progress bar of `value(row)` (clamped to 0..1), centered
  /// vertically inside [padding]. The bar fills from the start side of
  /// [textDirection]: from the right in [TextDirection.rtl].
  ///
  /// The bar is [color] on a [track] of the same color at 24% opacity (as
  /// Material's `LinearProgressIndicator`), which shows on light and dark
  /// rows alike. The callback paints without a context: to follow the
  /// app's theme, pass its colors (for example
  /// `color: Theme.of(context).colorScheme.primary` where the columns are
  /// built).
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
