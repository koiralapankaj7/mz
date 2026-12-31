/// @docImport 'package:mz_table/src/table/mz_sliver_table.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
library;

import 'dart:ui' as ui show lerpDouble;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_slivers/mz_slivers.dart' show MzSemanticsAnnotation;
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/columns/mz_column_width.dart';
import 'package:mz_table/src/localizations/mz_table_localizations.dart';
import 'package:mz_table/src/pinning/mz_table_pinning.dart';
import 'package:mz_table/src/rows/mz_table_delegate.dart';
import 'package:mz_table/src/selection/mz_table_selection.dart';
import 'package:mz_table/src/table/mz_table_semantics.dart';
import 'package:mz_table/src/theme/mz_table_style.dart';
import 'package:mz_table/src/theme/mz_table_theme_data.dart';
import 'package:mz_table/src/theme/mz_table_tokens.dart'
    show MzTableColors, MzTableTokens;

const Object _unset = Object();
T? _opt<T>(Object? value, T? current) =>
    identical(value, _unset) ? current : value as T?;

/// Configuration for the built-in row-selection checkbox column of an
/// [MzTable] or [MzSliverTable].
///
/// Supplied via [MzTableSelection.checkboxColumn] on [MzTableSelection.rows].
/// Row checkboxes are painted directly by each row render object without
/// creating per-cell widgets, while the header cell renders an interactive
/// tri-state select-all checkbox when [selectAll] is `true`.
///
/// ```dart
/// MzTableSelection.rows(
///   selected: selectedRows,
///   onChanged: (change) =>
///       setState(() => selectedRows = change.applyTo(selectedRows)),
///   checkboxColumn: const MzCheckboxColumn(),
/// );
/// ```
///
/// See also:
///
///  * [MzCheckboxStyle], which customizes checkbox geometry and colors.
///  * [MzTableSelection.rows], which enables row selection and accepts this
///    configuration.
@immutable
class MzCheckboxColumn with Diagnosticable {
  /// Creates an [MzCheckboxColumn] configuration.
  ///
  /// The [index] must be greater than or equal to `0`.
  const MzCheckboxColumn({
    this.id = 'select',
    this.width = const MzColumnWidth.fixed(40),
    this.pin = MzColumnPin.leading,
    this.index = 0,
    this.title,
    this.style,
    this.selectAll = true,
    this.selectAllLabel,
  }) : assert(index >= 0, 'index must not be negative');

  /// The column identifier assigned to the generated [MzColumn].
  ///
  /// Defaults to `'select'`.
  final Object id;

  /// The width specification for the checkbox column.
  ///
  /// Defaults to `const MzColumnWidth.fixed(40)`.
  final MzColumnWidth width;

  /// The pinned region in which the checkbox column is placed.
  ///
  /// Defaults to [MzColumnPin.leading].
  final MzColumnPin pin;

  /// The zero-based insertion index among the table's top-level columns.
  ///
  /// Defaults to `0` (before the first column). Clamped to the column list
  /// length when greater than the number of columns. Must be non-negative.
  final int index;

  /// The accessible column title displayed in column menus and panels.
  ///
  /// When `null`, falls back to [MzTableLocalizations.selectionColumnTitle].
  final String? title;

  /// Custom checkbox geometry and colors for this column.
  ///
  /// When `null`, uses [MzTableThemeData.selectionCheckbox] (falling back to
  /// `const MzCheckboxStyle()`). Individual `null` color fields on [style]
  /// inherit from [MzTableThemeData.selectionCheckbox].
  final MzCheckboxStyle? style;

  /// Whether the header cell displays a tri-state select-all checkbox.
  ///
  /// It speaks for the rows of [MzTableSelection.selectAll].
  ///
  /// Defaults to `true`.
  final bool selectAll;

  /// The semantics label announced for the header select-all checkbox.
  ///
  /// When `null`, falls back to [MzTableLocalizations.selectAllRows].
  final String? selectAllLabel;

  @override
  bool operator ==(Object other) =>
      other is MzCheckboxColumn &&
      other.id == id &&
      other.width == width &&
      other.pin == pin &&
      other.index == index &&
      other.title == title &&
      other.style == style &&
      other.selectAll == selectAll &&
      other.selectAllLabel == selectAllLabel;

  @override
  int get hashCode => Object.hash(
    id,
    width,
    pin,
    index,
    title,
    style,
    selectAll,
    selectAllLabel,
  );

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(DiagnosticsProperty('id', id, defaultValue: 'select'))
      ..add(DiagnosticsProperty('width', width))
      ..add(DiagnosticsProperty('pin', pin))
      ..add(IntProperty('index', index, defaultValue: 0))
      ..add(StringProperty('title', title, defaultValue: null))
      ..add(DiagnosticsProperty('style', style, defaultValue: null))
      ..add(DiagnosticsProperty<bool>('selectAll', selectAll))
      ..add(
        StringProperty('selectAllLabel', selectAllLabel, defaultValue: null),
      );
  }
}

// Column actions permitted on the generated checkbox column.
const Set<MzColumnAction> _kCheckboxActions = {
  MzColumnAction.pin,
  MzColumnAction.hide,
  MzColumnAction.menu,
};

/// Returns [columns] with the column that [checkbox] describes inserted at
/// [MzCheckboxColumn.index] and painted by [paint], or [columns] without one.
///
/// The string of [checkbox] names a column without [MzCheckboxColumn.title].
@internal
List<MzColumnNode> mzWithCheckboxColumn(
  List<MzColumnNode> columns,
  (MzCheckboxColumn?, String) checkbox,
  MzCellPaintCallback paint,
) {
  final (settings, name) = checkbox;
  if (settings == null) return columns;
  final column = MzColumn(
    id: settings.id,
    width: settings.width,
    pin: settings.pin,
    title: settings.title ?? name,
    actions: _kCheckboxActions,
    paint: paint,
    headerBuilder: settings.selectAll ? _selectAllHeader : _noHeader,
  );
  final at = settings.index.clamp(0, columns.length);
  return [...columns.take(at), column, ...columns.skip(at)];
}

Widget _selectAllHeader(BuildContext context) => const MzSelectAllCheckbox();

Widget _noHeader(BuildContext context) => const SizedBox.shrink();

/// Resolves [style] against [theme]'s [MzTableThemeData.selectionCheckbox]
/// defaults.
@internal
MzCheckboxStyle mzCheckboxStyle(
  MzCheckboxStyle? style,
  MzTableThemeData theme,
) {
  final base = theme.selectionCheckbox ?? const MzCheckboxStyle();
  return style?.resolveFrom(base) ?? base;
}

/// An [InheritedWidget] providing tri-state select-all state, style, label,
/// and toggle callback to [MzSelectAllCheckbox].
@internal
class MzSelectAllCheckboxScope extends InheritedWidget {
  /// Creates an [MzSelectAllCheckboxScope] supplying select-all state to
  /// [child].
  const MzSelectAllCheckboxScope({
    required this.value,
    required this.enabled,
    required this.onToggle,
    required this.style,
    required this.label,
    required super.child,
    super.key,
  });

  /// Creates an [MzSelectAllCheckboxScope] computed from [selection], [rows]
  /// (at their [stamp]), [style], and [theme] via [input].
  factory MzSelectAllCheckboxScope.rows(
    BuildContext context, {
    required MzRowSelectionInput input,
    required MzTableSelection? selection,
    required MzTableDelegate rows,
    required int stamp,
    required MzTableStyle? style,
    required MzTableThemeData theme,
    required Widget child,
  }) {
    final (:value, :enabled) = input.selectAllBox(
      selection,
      rows,
      style,
      stamp: stamp,
    );
    return MzSelectAllCheckboxScope(
      value: value,
      enabled: enabled,
      onToggle: () => input.toggleAll(selection, rows, style, value: value),
      style: mzCheckboxStyle(selection?.checkboxColumn?.style, theme),
      label:
          selection?.checkboxColumn?.selectAllLabel ??
          MzTableLocalizations.of(context).selectAllRows,
      child: child,
    );
  }

  /// The tri-state selection state: `true` for all selected, `false` for none
  /// selected, and `null` for partially selected.
  final bool? value;

  /// Whether the select-all checkbox can currently be toggled.
  final bool enabled;

  /// Callback that toggles select-all state when activated.
  final VoidCallback onToggle;

  /// The resolved [MzCheckboxStyle] for painting the checkbox.
  final MzCheckboxStyle style;

  /// The semantics label announced for the checkbox.
  final String label;

  @override
  bool updateShouldNotify(MzSelectAllCheckboxScope oldWidget) =>
      value != oldWidget.value ||
      enabled != oldWidget.enabled ||
      style != oldWidget.style ||
      label != oldWidget.label;
}

// Local shortcuts activating the focused header checkbox with Space or Enter.
const Map<ShortcutActivator, Intent> _kActivate = {
  SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
  SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
  SingleActivator(LogicalKeyboardKey.numpadEnter): ActivateIntent(),
};

/// Focusable tri-state select-all checkbox rendered in the checkbox column's
/// header cell.
@internal
class MzSelectAllCheckbox extends StatefulWidget {
  /// Creates an [MzSelectAllCheckbox] driven by the enclosing
  /// [MzSelectAllCheckboxScope].
  const MzSelectAllCheckbox({super.key});

  @override
  State<MzSelectAllCheckbox> createState() => _MzSelectAllCheckboxState();
}

class _MzSelectAllCheckboxState extends State<MzSelectAllCheckbox> {
  bool _focused = false;

  void _toggle() => context
      .getInheritedWidgetOfExactType<MzSelectAllCheckboxScope>()
      ?.onToggle();

  @override
  Widget build(BuildContext context) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<MzSelectAllCheckboxScope>();
    if (scope == null) return const SizedBox.shrink();
    final enabled = scope.enabled;
    final value = scope.value;
    final label = scope.label;
    final dir = Directionality.maybeOf(context) ?? TextDirection.ltr;
    final resolver = MzTableSemantics.maybeOf(context);
    final scopeId = MzTableSemantics.scopeIdOf(context);
    return MzSemanticsAnnotation<MzTableSemanticTarget>(
      resolver: resolver,
      target: MzTableHeaderCheckboxTarget(scopeId: scopeId),
      baseSignature: (label, value, enabled, dir),
      preserveBoundary: true,
      textDirection: dir,
      describeBase: (config) {
        config
          ..isSemanticBoundary = true
          ..label = label
          ..textDirection = dir
          ..isChecked = value ?? false
          ..isCheckStateMixed = value == null
          ..isEnabled = enabled;
        if (enabled) config.onTap = _toggle;
      },
      child: FocusableActionDetector(
        enabled: enabled,
        shortcuts: _kActivate,
        mouseCursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
        onShowFocusHighlight: (on) => setState(() => _focused = on),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) => _toggle(),
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTap: enabled ? _toggle : null,
          child: CustomPaint(
            size: Size.infinite,
            painter: MzCheckboxPainter(
              value: value,
              style: scope.style,
              focusColor: _focused
                  ? MzTableTokens.of(context).colors.focus
                  : null,
            ),
          ),
        ),
      ),
    );
  }
}

/// A [CustomPainter] that paints a single tri-state checkbox and optional
/// focus halo for the header select-all control.
@internal
class MzCheckboxPainter extends CustomPainter {
  /// Creates an [MzCheckboxPainter] rendering [value] with [style].
  MzCheckboxPainter({
    required this.value,
    required this.style,
    this.focusColor,
  });

  /// The tri-state checkbox value: `true` for checked, `false` for unchecked,
  /// and `null` for indeterminate.
  final bool? value;

  /// The resolved [MzCheckboxStyle] used to paint the checkbox.
  final MzCheckboxStyle style;

  /// Optional circular focus halo fill painted behind the checkbox when
  /// focused.
  final Color? focusColor;

  final Paint _fill = Paint();
  final Paint _stroke = Paint()..style = PaintingStyle.stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    if (focusColor case final color?) {
      canvas.drawCircle(rect.center, style.size * 0.9, _fill..color = color);
    }
    mzPaintCheckbox(canvas, rect, style, _fill, _stroke, value: value);
  }

  @override
  bool shouldRepaint(MzCheckboxPainter oldDelegate) =>
      oldDelegate.value != value ||
      oldDelegate.style != style ||
      oldDelegate.focusColor != focusColor;
}

/// Visual geometry and colors for checkboxes painted in an [MzCheckboxColumn].
///
/// Any `null` color falls back to [MzTableThemeData.selectionCheckbox] (which
/// derives defaults from [MzTableTokens]), and ultimately to
/// [MzTableColors.neutral] when [paint] is called on an unresolved style.
///
/// See also:
///
///  * [MzCheckboxColumn.style], which overrides the theme's checkbox style for
///    one column.
///  * [MzTableThemeData.selectionCheckbox], which sets the default checkbox
///    style for tables in a theme.
@immutable
class MzCheckboxStyle with Diagnosticable {
  /// Creates an [MzCheckboxStyle].
  ///
  /// The [size] must be strictly positive (`> 0`), and [radius] and
  /// [borderWidth] must be non-negative (`>= 0`).
  const MzCheckboxStyle({
    this.size = 16,
    this.radius = 3,
    this.borderWidth = 1.5,
    this.activeColor,
    this.checkColor,
    this.borderColor,
  }) : assert(size > 0, 'MzCheckboxStyle: size must be > 0'),
       assert(radius >= 0, 'MzCheckboxStyle: radius must be >= 0'),
       assert(borderWidth >= 0, 'MzCheckboxStyle: borderWidth must be >= 0');

  /// The width and height of the checkbox square in logical pixels.
  ///
  /// Defaults to `16.0`. Must be greater than `0`.
  final double size;

  /// The corner radius of the checkbox in logical pixels.
  ///
  /// Defaults to `3.0`. Must be greater than or equal to `0`.
  final double radius;

  /// The stroke width of the unchecked border in logical pixels.
  ///
  /// Defaults to `1.5`. The check mark and indeterminate dash stroke width is
  /// `borderWidth * 1.4`. Must be greater than or equal to `0`.
  final double borderWidth;

  /// The background fill color when checked or indeterminate.
  ///
  /// When `null`, falls back to [MzTableThemeData.selectionCheckbox] or
  /// [MzTableColors.neutral]'s primary color.
  final Color? activeColor;

  /// The stroke color of the check mark and indeterminate dash.
  ///
  /// When `null`, falls back to [MzTableThemeData.selectionCheckbox] or
  /// [MzTableColors.neutral]'s `onPrimary` color.
  final Color? checkColor;

  /// The outline border color of an unchecked box.
  ///
  /// When `null`, falls back to [MzTableThemeData.selectionCheckbox] or
  /// [MzTableColors.neutral]'s outline color.
  final Color? borderColor;

  /// Returns a copy of this style whose `null` color fields are filled from
  /// [defaults], or `this` when [defaults] is `null`.
  MzCheckboxStyle resolveFrom(MzCheckboxStyle? defaults) => defaults == null
      ? this
      : MzCheckboxStyle(
          size: size,
          radius: radius,
          borderWidth: borderWidth,
          activeColor: activeColor ?? defaults.activeColor,
          checkColor: checkColor ?? defaults.checkColor,
          borderColor: borderColor ?? defaults.borderColor,
        );

  /// Creates a copy of this style with the given fields replaced.
  ///
  /// Pass `null` explicitly for [activeColor], [checkColor], or [borderColor]
  /// to clear them; omit them to preserve the existing values.
  MzCheckboxStyle copyWith({
    double? size,
    double? radius,
    double? borderWidth,
    Object? activeColor = _unset,
    Object? checkColor = _unset,
    Object? borderColor = _unset,
  }) => MzCheckboxStyle(
    size: size ?? this.size,
    radius: radius ?? this.radius,
    borderWidth: borderWidth ?? this.borderWidth,
    activeColor: _opt(activeColor, this.activeColor),
    checkColor: _opt(checkColor, this.checkColor),
    borderColor: _opt(borderColor, this.borderColor),
  );

  /// Linearly interpolates between two [MzCheckboxStyle] objects.
  ///
  /// Returns [a] when [t] is `0.0` and [b] when [t] is `1.0`. If either [a] or
  /// [b] is `null`, switches at `t < 0.5`. Clamps interpolated [size] to be at
  /// least `1e-6`, and [radius] and [borderWidth] to be non-negative.
  static MzCheckboxStyle? lerp(
    MzCheckboxStyle? a,
    MzCheckboxStyle? b,
    double t,
  ) {
    if (identical(a, b)) return a;
    if (t == 0) return a;
    if (t == 1) return b;
    if (a == null || b == null) return t < 0.5 ? a : b;
    double d(double x, double y, double lo) =>
        ui.lerpDouble(x, y, t)!.clamp(lo, double.infinity);
    return MzCheckboxStyle(
      size: d(a.size, b.size, 1e-6),
      radius: d(a.radius, b.radius, 0),
      borderWidth: d(a.borderWidth, b.borderWidth, 0),
      activeColor: Color.lerp(a.activeColor, b.activeColor, t),
      checkColor: Color.lerp(a.checkColor, b.checkColor, t),
      borderColor: Color.lerp(a.borderColor, b.borderColor, t),
    );
  }

  /// Paints a tri-state checkbox centered inside [rect] on [canvas].
  ///
  /// Draws a checked mark when [value] is `true`, an unchecked outline when
  /// `false`, and an indeterminate horizontal dash when `null`. Any `null`
  /// colors fall back to [MzTableColors.neutral].
  void paint(Canvas canvas, Rect rect, {required bool? value}) =>
      mzPaintCheckbox(canvas, rect, this, Paint(), Paint(), value: value);

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(DoubleProperty('size', size, defaultValue: 16.0))
      ..add(DoubleProperty('radius', radius, defaultValue: 3.0))
      ..add(DoubleProperty('borderWidth', borderWidth, defaultValue: 1.5))
      ..add(ColorProperty('activeColor', activeColor, defaultValue: null))
      ..add(ColorProperty('checkColor', checkColor, defaultValue: null))
      ..add(ColorProperty('borderColor', borderColor, defaultValue: null));
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MzCheckboxStyle &&
          other.size == size &&
          other.radius == radius &&
          other.borderWidth == borderWidth &&
          other.activeColor == activeColor &&
          other.checkColor == checkColor &&
          other.borderColor == borderColor;

  @override
  int get hashCode => Object.hash(
    size,
    radius,
    borderWidth,
    activeColor,
    checkColor,
    borderColor,
  );
}

/// Paints a tri-state checkbox centered inside [rect] on [canvas] using
/// caller-owned reusable [fill] and [stroke] paints to avoid per-row
/// allocations during paint.
@internal
void mzPaintCheckbox(
  Canvas canvas,
  Rect rect,
  MzCheckboxStyle style,
  Paint fill,
  Paint stroke, {
  required bool? value,
}) {
  final box = RRect.fromRectAndRadius(
    Rect.fromCenter(center: rect.center, width: style.size, height: style.size),
    Radius.circular(style.radius),
  );
  if (value == false) {
    canvas.drawRRect(
      box.deflate(style.borderWidth / 2),
      stroke
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.butt
        ..strokeJoin = StrokeJoin.miter
        ..strokeWidth = style.borderWidth
        ..color = style.borderColor ?? MzTableColors.neutral.outline,
    );
    return;
  }
  canvas.drawRRect(
    box,
    fill..color = style.activeColor ?? MzTableColors.neutral.primary,
  );
  final mark = stroke
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..strokeWidth = style.borderWidth * 1.4
    ..color = style.checkColor ?? MzTableColors.neutral.onPrimary;
  final (r, s) = (box.outerRect, box.outerRect.width);
  if (value == null) {
    canvas.drawLine(
      Offset(r.left + s * 0.25, r.center.dy),
      Offset(r.right - s * 0.25, r.center.dy),
      mark,
    );
  } else {
    final b = Offset(r.left + s * 0.42, r.top + s * 0.72);
    canvas
      ..drawLine(Offset(r.left + s * 0.22, r.top + s * 0.52), b, mark)
      ..drawLine(b, Offset(r.left + s * 0.78, r.top + s * 0.3), mark);
  }
}
