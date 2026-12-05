import 'dart:ui' as ui show lerpDouble;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/columns/mz_column_width.dart';
import 'package:mz_table/src/localizations/mz_table_localizations.dart';
import 'package:mz_table/src/pinning/mz_table_pinning.dart';
import 'package:mz_table/src/rows/mz_table_delegate.dart';
import 'package:mz_table/src/selection/mz_table_selection.dart';
import 'package:mz_table/src/theme/mz_table_style.dart';
import 'package:mz_table/src/theme/mz_table_theme_data.dart';
import 'package:mz_table/src/theme/mz_table_tokens.dart'
    show MzTableColors, MzTableTokens;

/// The settings of a table's checkbox column (`MzTableSelection.rows(
/// checkboxColumn:)`): a column of one checkbox per row, which toggles the
/// row, and a select-all checkbox in its header.
///
/// Follows `DataTable`'s checkbox column (material/data_table.dart, shown
/// with `showCheckboxColumn` when rows have `onSelectChanged`): the boxes
/// are painted by the rows (no widget per cell), the header's is a widget.
///
/// ```dart
/// selection: MzTableSelection.rows(
///   selected: _selected,
///   onChanged: (change) =>
///       setState(() => _selected = change.applyTo(_selected)),
///   checkboxColumn: const MzCheckboxColumn(),
/// ),
/// ```
@immutable
class MzCheckboxColumn with Diagnosticable {
  /// Creates the settings of a checkbox column.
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

  /// The column's id.
  final Object id;

  /// The column's width.
  final MzColumnWidth width;

  /// Where the column pins.
  final MzColumnPin pin;

  /// Where the column goes among the table's own top-level columns (after
  /// [index] of them; after all of them when there are fewer).
  final int index;

  /// The column's name for people; "Select" when null.
  final String? title;

  /// Checkbox look; [MzTableThemeData.selectionCheckbox] when null, and
  /// its colors fill null ones here.
  final MzCheckboxStyle? style;

  /// Whether the header shows the select-all checkbox.
  final bool selectAll;

  /// Semantics label of the header checkbox; "Select all rows" when null.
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

/// The actions a checkbox column allows.
const Set<MzColumnAction> _kCheckboxActions = {
  MzColumnAction.pin,
  MzColumnAction.hide,
  MzColumnAction.menu,
};

/// The table's columns with [settings]' checkbox column among them, at
/// its [MzCheckboxColumn.index]: a plain [MzColumn] that [paint]s each
/// row's box. A pure function of its inputs, made by the table's State
/// when the columns or the settings are other objects (§1 of the design).
@internal
List<MzColumnNode> mzWithCheckboxColumn(
  List<MzColumnNode> columns,
  MzCheckboxColumn settings,
  MzCellPaintCallback paint,
) {
  final column = MzColumn(
    id: settings.id,
    width: settings.width,
    pin: settings.pin,
    title: settings.title ?? 'Select',
    actions: _kCheckboxActions,
    paint: paint,
    headerBuilder: settings.selectAll ? _selectAllHeader : _noHeader,
  );
  final at = settings.index.clamp(0, columns.length);
  return [...columns.take(at), column, ...columns.skip(at)];
}

Widget _selectAllHeader(BuildContext context) => const MzSelectAllCheckbox();

Widget _noHeader(BuildContext context) => const SizedBox.shrink();

/// [style] with its null colors from [theme]'s selection checkbox, or that
/// checkbox when [style] is null.
@internal
MzCheckboxStyle mzCheckboxStyle(
  MzCheckboxStyle? style,
  MzTableThemeData theme,
) {
  final base = theme.selectionCheckbox ?? const MzCheckboxStyle();
  return style?.resolveFrom(base) ?? base;
}

/// What the header checkbox needs from its table: the state of select
/// all, whether it can act, and its toggle. An inherited widget, as
/// `DefaultTextStyle` hands its value down; a new [value] or [enabled]
/// rebuilds the header checkbox only.
@internal
class MzSelectAllCheckboxScope extends InheritedWidget {
  /// Hands select all to [child].
  const MzSelectAllCheckboxScope({
    required this.value,
    required this.enabled,
    required this.onToggle,
    required this.style,
    required this.label,
    required super.child,
    super.key,
  });

  /// Select all of [selection] over [rows] (in [style]) by the table's
  /// row selection [input]: always there, so turning selection on or off
  /// keeps the rows; the box in [theme]'s look, with the checkbox
  /// column's label or the strings'.
  factory MzSelectAllCheckboxScope.rows(
    BuildContext context, {
    required MzRowSelectionInput input,
    required MzTableSelection? selection,
    required MzTableDelegate rows,
    required MzTableStyle? style,
    required MzTableThemeData theme,
    required Widget child,
  }) => MzSelectAllCheckboxScope(
    value: input.selectAllValue(selection, rows, style),
    enabled: input.selectAllEnabled(selection, rows, style),
    onToggle: () => input.toggleAll(selection, rows, style),
    style: mzCheckboxStyle(selection?.checkboxColumn?.style, theme),
    label:
        selection?.checkboxColumn?.selectAllLabel ??
        MzTableLocalizations.of(context).selectAllRows,
    child: child,
  );

  /// Whether all (true), none (false) or some (null) of the rows are
  /// selected.
  final bool? value;

  /// Whether select all can act.
  final bool enabled;

  /// Asks for the rows select all selects (or for none).
  final VoidCallback onToggle;

  /// The box's look.
  final MzCheckboxStyle style;

  /// The box's semantics label.
  final String label;

  @override
  bool updateShouldNotify(MzSelectAllCheckboxScope oldWidget) =>
      value != oldWidget.value ||
      enabled != oldWidget.enabled ||
      style != oldWidget.style ||
      label != oldWidget.label;
}

/// Space and Enter activate the focused control ([ActivateIntent]), nearer
/// than the table's own shortcuts.
const Map<ShortcutActivator, Intent> _kActivate = {
  SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
  SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
  SingleActivator(LogicalKeyboardKey.numpadEnter): ActivateIntent(),
};

/// The tri-state select-all checkbox in a checkbox column's header, as
/// `DataTable`'s heading checkbox (`Checkbox(tristate: true)`). Focusable:
/// Enter or Space toggles it.
@internal
class MzSelectAllCheckbox extends StatefulWidget {
  /// The checkbox of the [MzSelectAllCheckboxScope] above it.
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
    return Semantics(
      container: true,
      label: scope.label,
      checked: value ?? false,
      mixed: value == null,
      enabled: enabled,
      onTap: enabled ? _toggle : null,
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

/// Paints one checkbox (the header's), as a `CustomPainter`.
@internal
class MzCheckboxPainter extends CustomPainter {
  /// A painter of a checkbox in [value]'s state, drawn in [style].
  MzCheckboxPainter({
    required this.value,
    required this.style,
    this.focusColor,
  });

  /// Whether the box is checked; null for the mixed state.
  final bool? value;

  /// The look of the box.
  final MzCheckboxStyle style;

  /// Fill of a disc behind the box that shows keyboard focus.
  final Color? focusColor;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    if (focusColor case final color?) {
      canvas.drawCircle(rect.center, style.size * 0.9, Paint()..color = color);
    }
    style.paint(canvas, rect, value: value);
  }

  @override
  bool shouldRepaint(MzCheckboxPainter oldDelegate) =>
      oldDelegate.value != value ||
      oldDelegate.style != style ||
      oldDelegate.focusColor != focusColor;
}

/// Look of the checkboxes of a checkbox column (`MzCheckboxColumn`); null
/// colors come from [MzTableThemeData.selectionCheckbox], whose defaults
/// derive from the [MzTableTokens] tokens (primary fill, onPrimary mark,
/// outline border).
///
/// See also:
///
///  * `MzCheckboxColumn.style`, a checkbox column's own checkbox look.
///  * [MzTableThemeData.selectionCheckbox], the look of every selection
///    column without its own.
@immutable
class MzCheckboxStyle with Diagnosticable {
  /// Creates a checkbox look.
  ///
  /// The [size] must be positive; the [radius] and [borderWidth] must not
  /// be negative.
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

  /// Side of the box in logical pixels.
  final double size;

  /// Corner radius of the box.
  final double radius;

  /// Width of the unchecked box's border and of the mark's stroke.
  final double borderWidth;

  /// Fill of a checked or partly checked box.
  final Color? activeColor;

  /// Color of the check mark and of the partial dash.
  final Color? checkColor;

  /// Border of an unchecked box.
  final Color? borderColor;

  /// This style with null colors taken from [defaults].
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

  /// A copy with the given fields replaced.
  MzCheckboxStyle copyWith({
    double? size,
    double? radius,
    double? borderWidth,
    Color? activeColor,
    Color? checkColor,
    Color? borderColor,
  }) => MzCheckboxStyle(
    size: size ?? this.size,
    radius: radius ?? this.radius,
    borderWidth: borderWidth ?? this.borderWidth,
    activeColor: activeColor ?? this.activeColor,
    checkColor: checkColor ?? this.checkColor,
    borderColor: borderColor ?? this.borderColor,
  );

  /// Linearly interpolates between two checkbox looks.
  ///
  /// When either side is null, the other one is taken at the midpoint.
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

  /// Paints a checkbox centered in [rect]: checked for true, unchecked for
  /// false, partly checked (a dash) for null. Expects a resolved style
  /// ([resolveFrom]); null colors fall back to the neutral
  /// [MzTableColors].
  void paint(Canvas canvas, Rect rect, {required bool? value}) {
    final box = RRect.fromRectAndRadius(
      Rect.fromCenter(center: rect.center, width: size, height: size),
      Radius.circular(radius),
    );
    if (value == false) {
      canvas.drawRRect(
        box.deflate(borderWidth / 2),
        // Made per paint, as Flutter's checkbox painter makes its paints
        // (no state shared between tables).
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = borderWidth
          ..color = borderColor ?? MzTableColors.neutral.outline,
      );
      return;
    }
    canvas.drawRRect(
      box,
      Paint()..color = activeColor ?? MzTableColors.neutral.primary,
    );
    final mark = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = borderWidth * 1.4
      ..color = checkColor ?? MzTableColors.neutral.onPrimary;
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
