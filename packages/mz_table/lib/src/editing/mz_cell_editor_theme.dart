/// @docImport 'package:mz_table/src/columns/mz_column_type.dart';
/// @docImport 'package:mz_table/src/editing/mz_cell_editors.dart';
/// @docImport 'package:mz_table/src/theme/mz_table_theme_data.dart';
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/editing/mz_cell_editors.dart'
    show MzCellEditorKind;
import 'package:mz_table/src/theme/mz_table_theme.dart' show MzTableTheme;
import 'package:mz_table/src/theme/mz_table_tokens.dart' show MzTableTokens;

/// How a built-in cell editor looks: its box (a border for each state, a
/// fill, padding inside and around it) and its text style, as
/// `InputDecorationTheme` holds a field's look. Values only (blueprint
/// 2.18): the pickers and the checkbox a Material table shows are slots of
/// `package:mz_table/material.dart`, not fields of a style.
///
/// Set one for every editor or per kind in [MzCellEditorThemeData]
/// ([MzTableThemeData.editorTheme]), or pass one to an editor
/// (`editorStyle`, also on the [MzColumnType] factories); the editor's own
/// style goes over the theme's, field by field. Without any style the
/// editors are dense and borderless.
///
/// ```dart
/// MzTableThemeData(
///   editorTheme: MzCellEditorThemeData(
///     all: MzCellEditorStyle.outlined(
///       padding: const EdgeInsets.all(4),
///     ),
///   ),
/// )
/// ```
@immutable
class MzCellEditorStyle with Diagnosticable {
  /// Creates an editor style; null fields keep the defaults (or the
  /// style below in the merge).
  const MzCellEditorStyle({
    this.textStyle,
    this.padding,
    this.alignment,
    this.contentPadding,
    this.border,
    this.enabledBorder,
    this.focusedBorder,
    this.errorBorder,
    this.fillColor,
  });

  /// An outlined box: a rounded [border] with [radius], [contentPadding]
  /// inside and [padding] between the box and the cell's edges. Merge
  /// another style on top ([merge]) for the remaining fields.
  ///
  /// The border's colour follows the state (the theme's outline, its
  /// primary colour when focused); [color] sets the colour of the border
  /// at rest and [focusedColor] the colour of the focused one, [width]
  /// wide (the focused one a pixel wider). [width] applies only to those
  /// borders.
  factory MzCellEditorStyle.outlined({
    Color? color,
    Color? focusedColor,
    double width = 1,
    double radius = 4,
    EdgeInsetsGeometry? padding = const EdgeInsets.symmetric(
      horizontal: 4,
      vertical: 4,
    ),
    EdgeInsetsGeometry contentPadding = const EdgeInsets.symmetric(
      horizontal: 8,
      vertical: 8,
    ),
    Color? fillColor,
    TextStyle? textStyle,
  }) {
    assert(width > 0, 'width must be positive, got $width');
    assert(radius >= 0, 'radius must not be negative, got $radius');
    assert(
      width == 1 || color != null || focusedColor != null,
      'width only applies to the color and focusedColor borders; set one '
      'of them',
    );
    final shape = BorderRadius.circular(radius);
    return MzCellEditorStyle(
      padding: padding,
      contentPadding: contentPadding,
      fillColor: fillColor,
      textStyle: textStyle,
      border: RoundedRectangleBorder(
        borderRadius: shape,
        side: const BorderSide(),
      ),
      enabledBorder: color == null
          ? null
          : RoundedRectangleBorder(
              borderRadius: shape,
              side: BorderSide(color: color, width: width),
            ),
      focusedBorder: focusedColor == null
          ? null
          : RoundedRectangleBorder(
              borderRadius: shape,
              side: BorderSide(color: focusedColor, width: width + 1),
            ),
    );
  }

  /// Merged over the table's cell text style.
  final TextStyle? textStyle;

  /// Space between the cell's edges and the editor; none when null.
  final EdgeInsetsGeometry? padding;

  /// Where the editor sits in the cell: centre start (the checkbox:
  /// centre) when null.
  final AlignmentGeometry? alignment;

  /// Space between the box's border and the text; 8 pixels on either side
  /// when null.
  final EdgeInsetsGeometry? contentPadding;

  /// The box's shape in every state. The side of an [OutlinedBorder] takes
  /// the state's colour (the theme's outline, its primary colour when
  /// focused); the state borders below are drawn as they are.
  final ShapeBorder? border;

  /// The border at rest, drawn as it is; [border] when null.
  final ShapeBorder? enabledBorder;

  /// The border while the editor has the focus; [border] when null.
  final ShapeBorder? focusedBorder;

  /// The border while the value is invalid. Null keeps the table's error
  /// frame ([MzTableCellThemeData.errorColor]) over the editor.
  final ShapeBorder? errorBorder;

  /// Fills the box.
  final Color? fillColor;

  /// This style with [other]'s non-null fields on top.
  MzCellEditorStyle merge(MzCellEditorStyle? other) {
    if (other == null) return this;
    return MzCellEditorStyle(
      textStyle: textStyle?.merge(other.textStyle) ?? other.textStyle,
      padding: other.padding ?? padding,
      alignment: other.alignment ?? alignment,
      contentPadding: other.contentPadding ?? contentPadding,
      border: other.border ?? border,
      enabledBorder: other.enabledBorder ?? enabledBorder,
      focusedBorder: other.focusedBorder ?? focusedBorder,
      errorBorder: other.errorBorder ?? errorBorder,
      fillColor: other.fillColor ?? fillColor,
    );
  }

  /// The box of an editor in this style around [child], drawn with
  /// widgets: the border of the state ([focused], [error]) and the fill,
  /// with [contentPadding] inside.
  @internal
  Widget box(
    BuildContext context,
    Widget child, {
    bool focused = false,
    bool error = false,
  }) {
    var shape =
        (error ? errorBorder : null) ??
        (focused ? focusedBorder : enabledBorder);
    if (shape == null) {
      final base = border;
      if (base is OutlinedBorder && base.side != BorderSide.none) {
        final colors = MzTableTokens.of(context).colors;
        shape = base.copyWith(
          side: base.side.copyWith(
            color: focused ? colors.primary : colors.outline,
            width: focused ? base.side.width + 1 : null,
          ),
        );
      } else {
        shape = base;
      }
    }
    final fill = fillColor;
    return Container(
      padding: contentPadding ?? const EdgeInsets.symmetric(horizontal: 8),
      decoration: shape == null && fill == null
          ? null
          : ShapeDecoration(
              shape: shape ?? const RoundedRectangleBorder(),
              color: fill,
            ),
      child: child,
    );
  }

  /// Wraps an editor [child] in [padding] and [alignment] ([fallback] when
  /// unset).
  @internal
  Widget place(
    Widget child, {
    AlignmentGeometry fallback = AlignmentDirectional.centerStart,
  }) {
    final space = padding;
    return Align(
      alignment: alignment ?? fallback,
      child: space == null ? child : Padding(padding: space, child: child),
    );
  }

  /// The style of a [kind] editor at [context]: the theme's
  /// ([MzTableThemeData.editorTheme]) with [own] on top; null when neither
  /// sets one (the editor keeps its default look).
  static MzCellEditorStyle? of(
    BuildContext context,
    MzCellEditorKind kind, [
    MzCellEditorStyle? own,
  ]) {
    final theme = MzTableTheme.of(context).editorTheme?.styleOf(kind);
    return theme?.merge(own) ?? own;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MzCellEditorStyle &&
          other.textStyle == textStyle &&
          other.padding == padding &&
          other.alignment == alignment &&
          other.contentPadding == contentPadding &&
          other.border == border &&
          other.enabledBorder == enabledBorder &&
          other.focusedBorder == focusedBorder &&
          other.errorBorder == errorBorder &&
          other.fillColor == fillColor;

  @override
  int get hashCode => Object.hash(
    textStyle,
    padding,
    alignment,
    contentPadding,
    border,
    enabledBorder,
    focusedBorder,
    errorBorder,
    fillColor,
  );

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    for (final (name, value) in [
      ('textStyle', textStyle),
      ('padding', padding),
      ('alignment', alignment),
      ('contentPadding', contentPadding),
      ('border', border),
      ('enabledBorder', enabledBorder),
      ('focusedBorder', focusedBorder),
      ('errorBorder', errorBorder),
    ]) {
      properties.add(DiagnosticsProperty(name, value, defaultValue: null));
    }
    properties.add(ColorProperty('fillColor', fillColor, defaultValue: null));
  }
}

/// Styles of the built-in cell editors in a table theme
/// ([MzTableThemeData.editorTheme]), as `InputDecorationTheme` styles a
/// theme's fields: [all] for the text, number, date and choice editors,
/// with a per-kind style on top of it. The checkbox editor takes only
/// [checkbox] (an outlined box rarely suits a check).
@immutable
class MzCellEditorThemeData with Diagnosticable {
  /// Creates editor styles; null entries keep the defaults.
  const MzCellEditorThemeData({
    this.all,
    this.text,
    this.number,
    this.date,
    this.choice,
    this.checkbox,
  });

  /// The text, number, date and choice editors.
  final MzCellEditorStyle? all;

  /// Text editors, over [all].
  final MzCellEditorStyle? text;

  /// Number editors, over [all].
  final MzCellEditorStyle? number;

  /// Date editors, over [all].
  final MzCellEditorStyle? date;

  /// Choice editors, over [all].
  final MzCellEditorStyle? choice;

  /// Checkbox editors ([all] does not apply).
  final MzCellEditorStyle? checkbox;

  /// The style of [kind] editors, or null for the default look.
  MzCellEditorStyle? styleOf(MzCellEditorKind kind) => switch (kind) {
    .checkbox => checkbox,
    .text => all?.merge(text) ?? text,
    .number => all?.merge(number) ?? number,
    .date => all?.merge(date) ?? date,
    .choice => all?.merge(choice) ?? choice,
  };

  /// This theme with [other]'s styles merged on top, kind by kind.
  MzCellEditorThemeData merge(MzCellEditorThemeData? other) {
    if (other == null) return this;
    MzCellEditorStyle? m(MzCellEditorStyle? a, MzCellEditorStyle? b) =>
        a?.merge(b) ?? b;
    return MzCellEditorThemeData(
      all: m(all, other.all),
      text: m(text, other.text),
      number: m(number, other.number),
      date: m(date, other.date),
      choice: m(choice, other.choice),
      checkbox: m(checkbox, other.checkbox),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MzCellEditorThemeData &&
          other.all == all &&
          other.text == text &&
          other.number == number &&
          other.date == date &&
          other.choice == choice &&
          other.checkbox == checkbox;

  @override
  int get hashCode => Object.hash(all, text, number, date, choice, checkbox);

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    for (final (name, style) in [
      ('all', all),
      ('text', text),
      ('number', number),
      ('date', date),
      ('choice', choice),
      ('checkbox', checkbox),
    ]) {
      properties.add(DiagnosticsProperty(name, style, defaultValue: null));
    }
  }
}
