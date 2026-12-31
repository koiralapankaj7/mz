/// @docImport 'package:mz_table/src/columns/mz_column_type.dart';
/// @docImport 'package:mz_table/src/editing/mz_cell_editors.dart';
/// @docImport 'package:mz_table/src/theme/mz_table_slots.dart';
/// @docImport 'package:mz_table/src/theme/mz_table_theme_data.dart';
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/editing/mz_cell_editors.dart'
    show MzCellEditorKind;
import 'package:mz_table/src/theme/mz_table_theme.dart' show MzTableTheme;
import 'package:mz_table/src/theme/mz_table_tokens.dart' show MzTableTokens;

/// Visual styling for a built-in cell editor, including its box decoration,
/// padding, alignment, and text style.
///
/// An [MzCellEditorStyle] holds visual values only; widget replacements such as
/// custom pickers or checkboxes are configured through [MzTableSlots].
///
/// Styles can be configured globally or per editor kind in
/// [MzCellEditorThemeData] (via [MzTableThemeData.editorTheme]), or supplied
/// directly to an editor widget (such as [MzCellTextEditor.editorStyle]) or an
/// [MzColumnType] factory. An editor's own style merges over the theme's style
/// field by field. When neither provides a style, built-in editors render
/// densely without a border.
///
/// ```dart
/// MzTableThemeData(
///   editorTheme: MzCellEditorThemeData(
///     all: MzCellEditorStyle.outlined(
///       padding: const EdgeInsets.all(4.0),
///     ),
///   ),
/// )
/// ```
///
/// See also:
///
///  * [MzCellEditorThemeData], which groups editor styles by
///    [MzCellEditorKind] in an [MzTableThemeData].
///  * [MzCellTextEditor], [MzCellDateEditor], [MzCellChoiceEditor], and
///    [MzCellCheckboxEditor], which consume this style.
@immutable
class MzCellEditorStyle with Diagnosticable {
  /// Creates an [MzCellEditorStyle] with optional overrides.
  ///
  /// Null fields keep default editor styling or fall through to the base style
  /// during [merge].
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

  /// Creates an [MzCellEditorStyle] with a rounded outline border.
  ///
  /// The [border] is a [RoundedRectangleBorder] with corner [radius]
  /// (defaulting to `4.0`). Its stroke color resolves from
  /// [MzTableTokens.colors] (`outline` at rest, `primary` with a 1-pixel wider
  /// stroke when focused) unless [color] or [focusedColor] is provided.
  ///
  /// When [color] is non-null, [enabledBorder] uses [color] with stroke [width]
  /// (defaulting to `1.0`). When [focusedColor] is non-null, [focusedBorder]
  /// uses [focusedColor] with stroke `width + 1`.
  ///
  /// The [width] must be positive, [radius] must be non-negative, and changing
  /// [width] from `1.0` requires at least one of [color] or [focusedColor] to
  /// be non-null.
  ///
  /// The [padding] defaults to
  /// `EdgeInsets.symmetric(horizontal: 4, vertical: 4)` and [contentPadding]
  /// defaults to `EdgeInsets.symmetric(horizontal: 8, vertical: 8)`. Additional
  /// fields can be layered on top with [merge].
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

  /// The text style merged over the table's cell text style.
  ///
  /// When `null`, the ambient cell text style is used unchanged.
  final TextStyle? textStyle;

  /// The outer space between the cell bounds and the editor box.
  ///
  /// When `null`, no outer padding is added around the editor box.
  final EdgeInsetsGeometry? padding;

  /// The alignment of the editor within its cell.
  ///
  /// When `null`, defaults to [AlignmentDirectional.centerStart] for text,
  /// number, date, and choice editors, and [Alignment.center] for checkbox
  /// editors.
  final AlignmentGeometry? alignment;

  /// The inner space between the editor box border and its content.
  ///
  /// When `null`, defaults to `EdgeInsets.symmetric(horizontal: 8)`.
  final EdgeInsetsGeometry? contentPadding;

  /// The fallback border shape used when a state-specific border is `null`.
  ///
  /// When this is an [OutlinedBorder] whose [OutlinedBorder.side] is not
  /// [BorderSide.none], its stroke color adapts to the editor's focus state
  /// using [MzTableTokens.colors] (`outline` at rest, `primary` with
  /// `side.width + 1` when focused). State-specific borders ([enabledBorder],
  /// [focusedBorder], [errorBorder]) are painted without automatic recoloring.
  final ShapeBorder? border;

  /// The border painted when the editor is unfocused and valid.
  ///
  /// Painted as provided. Falls back to [border] when `null`.
  final ShapeBorder? enabledBorder;

  /// The border painted while the editor has focus and is valid.
  ///
  /// Painted as provided. Falls back to [border] when `null`.
  final ShapeBorder? focusedBorder;

  /// The border painted while the editor holds a validation error.
  ///
  /// When `null`, the active non-error border is used and the table paints its
  /// default error frame using [MzTableCellThemeData.errorColor] around the
  /// editor.
  final ShapeBorder? errorBorder;

  /// The background color painted inside the editor box.
  ///
  /// When `null`, no background fill is painted.
  final Color? fillColor;

  /// Returns a copy of this style with non-null fields from [other] applied on
  /// top.
  ///
  /// If [other] is `null`, returns `this`. Both [textStyle] values are combined
  /// with [TextStyle.merge].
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

  /// Wraps [child] in this style's decorated box for the given [focused] and
  /// [error] states, applying [contentPadding] inside the border.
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
    final padding = contentPadding ?? const EdgeInsets.symmetric(horizontal: 8);
    return Container(
      decoration: shape == null && fill == null
          ? null
          : ShapeDecoration(
              shape: shape ?? const RoundedRectangleBorder(),
              color: fill,
            ),
      child: ClipRect(
        child: MzEditorContentPadding(padding: padding, child: child),
      ),
    );
  }

  /// Aligns [child] using [alignment] (falling back to [fallback]) and wraps it
  /// in [padding] when non-null.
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

  /// Returns the resolved [MzCellEditorStyle] for [kind] in [context], with
  /// [own] merged on top.
  ///
  /// Reads [MzTableThemeData.editorTheme] from the nearest [MzTableTheme].
  /// Returns `null` when neither the theme nor [own] provides a style for
  /// [kind], leaving the editor with its default appearance.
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

/// Theme configuration holding [MzCellEditorStyle] overrides for built-in cell
/// editors in [MzTableThemeData.editorTheme].
///
/// The [all] style serves as the base for [text], [number], [date], and
/// [choice] editors, with each per-kind style merged over [all] in [styleOf].
/// Checkbox editors read [checkbox] exclusively because box borders rarely suit
/// a checkbox control.
///
/// ```dart
/// MzCellEditorThemeData(
///   all: MzCellEditorStyle.outlined(),
///   number: const MzCellEditorStyle(
///     alignment: AlignmentDirectional.centerEnd,
///   ),
/// )
/// ```
///
/// See also:
///
///  * [MzCellEditorStyle], which defines the visual properties for each kind.
///  * [MzTableThemeData.editorTheme], where this theme data is supplied.
@immutable
class MzCellEditorThemeData with Diagnosticable {
  /// Creates an [MzCellEditorThemeData] with optional per-kind editor styles.
  ///
  /// Null entries keep default editor styling.
  const MzCellEditorThemeData({
    this.all,
    this.text,
    this.number,
    this.date,
    this.choice,
    this.checkbox,
  });

  /// The base style applied to [MzCellEditorKind.text],
  /// [MzCellEditorKind.number], [MzCellEditorKind.date], and
  /// [MzCellEditorKind.choice] editors.
  ///
  /// Does not apply to [MzCellEditorKind.checkbox].
  final MzCellEditorStyle? all;

  /// The style override for [MzCellEditorKind.text] editors, merged over [all].
  final MzCellEditorStyle? text;

  /// The style override for [MzCellEditorKind.number] editors, merged over
  /// [all].
  final MzCellEditorStyle? number;

  /// The style override for [MzCellEditorKind.date] editors, merged over [all].
  final MzCellEditorStyle? date;

  /// The style override for [MzCellEditorKind.choice] editors, merged over
  /// [all].
  final MzCellEditorStyle? choice;

  /// The style for [MzCellEditorKind.checkbox] editors.
  ///
  /// Evaluated independently of [all].
  final MzCellEditorStyle? checkbox;

  /// Returns the effective [MzCellEditorStyle] for [kind], or `null` when
  /// neither [all] nor the per-kind override is set.
  ///
  /// For [MzCellEditorKind.checkbox], returns [checkbox] without merging [all].
  MzCellEditorStyle? styleOf(MzCellEditorKind kind) => switch (kind) {
    .checkbox => checkbox,
    .text => all?.merge(text) ?? text,
    .number => all?.merge(number) ?? number,
    .date => all?.merge(date) ?? date,
    .choice => all?.merge(choice) ?? choice,
  };

  /// Returns a copy of this theme with non-null styles from [other] merged on
  /// top, kind by kind.
  ///
  /// Returns `this` when [other] is `null`.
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

/// Applies horizontal [padding] strictly while allowing vertical [padding] to
/// yield and vertically center [child] when bounded height is tight, so tall
/// single-line text (e.g. CJK or large text scales) never collides with the
/// editor border.
@internal
class MzEditorContentPadding extends SingleChildRenderObjectWidget {
  /// Creates an [MzEditorContentPadding] around [child].
  const MzEditorContentPadding({
    required this.padding,
    super.key,
    this.expand = false,
    super.child,
  });

  /// The preferred inner padding around [child].
  final EdgeInsetsGeometry padding;

  /// Whether to fill available bounded height (used for plain borderless
  /// editors so taps anywhere in the cell hit the editor).
  final bool expand;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderMzEditorContentPadding(
        padding: padding,
        textDirection: Directionality.maybeOf(context) ?? TextDirection.ltr,
        expand: expand,
      );

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderMzEditorContentPadding)
      ..padding = padding
      ..textDirection = Directionality.maybeOf(context) ?? TextDirection.ltr
      ..expand = expand;
  }
}

class _RenderMzEditorContentPadding extends RenderShiftedBox {
  _RenderMzEditorContentPadding({
    required this._padding,
    required this._textDirection,
    required this._expand,
  }) : super(null);

  EdgeInsetsGeometry _padding;
  EdgeInsets? _resolved;
  EdgeInsetsGeometry get padding => _padding;
  set padding(EdgeInsetsGeometry value) {
    if (_padding == value) return;
    _padding = value;
    _resolved = null;
    markNeedsLayout();
  }

  TextDirection _textDirection;
  TextDirection get textDirection => _textDirection;
  set textDirection(TextDirection value) {
    if (_textDirection == value) return;
    _textDirection = value;
    _resolved = null;
    markNeedsLayout();
  }

  bool _expand;
  bool get expand => _expand;
  set expand(bool value) {
    if (_expand == value) return;
    _expand = value;
    markNeedsLayout();
  }

  EdgeInsets get _pad => _resolved ??= _padding.resolve(_textDirection);

  BoxConstraints _childConstraints(BoxConstraints c, EdgeInsets pad) {
    final maxW = math.max<double>(0, c.maxWidth - pad.horizontal);
    final minW = math.min(
      maxW,
      math.max<double>(0, c.minWidth - pad.horizontal),
    );
    return BoxConstraints(
      minWidth: minW,
      maxWidth: maxW,
      maxHeight: c.maxHeight,
    );
  }

  @override
  double computeMinIntrinsicWidth(double height) =>
      (child?.getMinIntrinsicWidth(height) ?? 0) + _pad.horizontal;

  @override
  double computeMaxIntrinsicWidth(double height) =>
      (child?.getMaxIntrinsicWidth(height) ?? 0) + _pad.horizontal;

  @override
  double computeMinIntrinsicHeight(double width) =>
      (child?.getMinIntrinsicHeight(math.max(0, width - _pad.horizontal)) ??
          0) +
      _pad.vertical;

  @override
  double computeMaxIntrinsicHeight(double width) =>
      (child?.getMaxIntrinsicHeight(math.max(0, width - _pad.horizontal)) ??
          0) +
      _pad.vertical;

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final pad = _pad;
    final c = child;
    if (c == null) {
      return constraints.constrain(Size(pad.horizontal, pad.vertical));
    }
    final childSize = c.getDryLayout(_childConstraints(constraints, pad));
    final h = _expand && constraints.hasBoundedHeight
        ? constraints.maxHeight
        : childSize.height + pad.vertical;
    return constraints.constrain(Size(childSize.width + pad.horizontal, h));
  }

  @override
  void performLayout() {
    final pad = _pad;
    final c = child;
    if (c == null) {
      size = constraints.constrain(Size(pad.horizontal, pad.vertical));
      return;
    }
    c.layout(_childConstraints(constraints, pad), parentUsesSize: true);
    final h = _expand && constraints.hasBoundedHeight
        ? constraints.maxHeight
        : c.size.height + pad.vertical;
    size = constraints.constrain(Size(c.size.width + pad.horizontal, h));
    final extraY = size.height - c.size.height;
    final dy = pad.vertical <= 0
        ? extraY / 2
        : extraY >= pad.vertical
        ? pad.top + (extraY - pad.vertical) / 2
        : extraY * (pad.top / pad.vertical);
    (c.parentData! as BoxParentData).offset = Offset(pad.left, dy);
  }
}
