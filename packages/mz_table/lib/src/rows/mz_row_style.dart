/// @docImport 'package:mz_table/src/navigation/mz_table_navigation.dart';
/// @docImport 'package:mz_table/src/table/mz_sliver_table.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/rows/mz_row_decoration.dart';
import 'package:mz_table/src/theme/mz_table_style.dart';
import 'package:mz_table/src/theme/mz_table_theme_data.dart';

const Object _unset = Object();
T? _opt<T>(Object? value, T? current) =>
    identical(value, _unset) ? current : value as T?;

/// Signature for a builder that returns the [MzRowStyle] for the data row at
/// [index].
///
/// Returning `null` leaves the row with the table theme's defaults.
///
/// See also:
///
///  * [MzTableStyle.row], which accepts this builder.
typedef MzRowStyleBuilder = MzRowStyle? Function(int index);

/// Per-row visual overrides and interaction state for a single data row in an
/// [MzTable] or [MzSliverTable].
///
/// Applied on top of the theme's row defaults ([MzTableThemeData.rowDecoration]
/// and [MzTableThemeData.rowTextStyle]) through [MzTableStyle.row].
///
/// State-dependent properties use [WidgetStateProperty], resolved against the
/// row's active states: [WidgetState.selected], [WidgetState.focused] (in
/// [MzTableNavigation.rows] mode), [WidgetState.disabled] (when [enabled] is
/// `false`), [MzTableState.highlighted] (when [highlighted] is `true`),
/// [MzTableState.editing] (when a row edit is open), and—painted directly by
/// the row render object without rebuilding—[WidgetState.hovered] and
/// [WidgetState.pressed]. Any `null` property falls back to the table's theme.
///
/// ```dart
/// MzTableStyle(
///   row: (index) => MzRowStyle(
///     enabled: !orders[index].isLocked,
///     highlighted: orders[index].isUrgent,
///     decoration: WidgetStateProperty.all(
///       const MzRowDecoration(color: Color(0x0D000000)),
///     ),
///   ),
/// );
/// ```
///
/// See also:
///
///  * [MzRowDecoration], which defines the fill, gradient, border, and scope
///    painted behind a row.
///  * [MzTableStyle.row], which attaches an [MzRowStyleBuilder] to a table.
@immutable
class MzRowStyle with Diagnosticable {
  /// Creates an [MzRowStyle] with optional visual overrides, pointer
  /// callbacks, and row state flags.
  const MzRowStyle({
    this.decoration,
    this.overlay,
    this.textStyle,
    this.cursor,
    this.padding,
    this.onEnter,
    this.onExit,
    this.enabled = true,
    this.highlighted = false,
  });

  /// The base decoration resolved with all of the row's current states.
  ///
  /// Replaces [MzTableThemeData.stripeDecoration] and the row theme's base
  /// decoration. While the mouse hovers the row, this property is resolved
  /// again with [WidgetState.hovered] included. The table's horizontal row
  /// lines are still drawn unless the resolved decoration supplies its own
  /// [MzRowDecoration.border].
  final WidgetStateProperty<MzRowDecoration?>? decoration;

  /// State overlay layers painted on top of [decoration].
  ///
  /// Each active state (such as [WidgetState.hovered] or
  /// [WidgetState.pressed]) is resolved independently, overriding
  /// [MzTableThemeData.rowDecoration] for that state. Resolving to `null`
  /// falls back to the theme's layer; returning an empty
  /// `const MzRowDecoration()` suppresses the layer.
  final WidgetStateProperty<MzRowDecoration?>? overlay;

  /// The text style merged over the row's painted and widget cells after
  /// [MzTableThemeData.rowTextStyle].
  ///
  /// Resolved with all of the row's current states.
  final WidgetStateProperty<TextStyle?>? textStyle;

  /// The mouse cursor displayed when the pointer hovers over the row.
  ///
  /// When `null`, the table's default cursor applies.
  final MouseCursor? cursor;

  /// Additional space inset around the row inside its vertical extent and
  /// outside its [decoration].
  final EdgeInsetsGeometry? padding;

  /// Callback called when a mouse pointer enters the row.
  final PointerEnterEventListener? onEnter;

  /// Callback called when a mouse pointer exits the row.
  final PointerExitEventListener? onExit;

  /// Whether the row participates in table interactions.
  ///
  /// Defaults to `true`. When `false`, the row receives the
  /// [WidgetState.disabled] state and cannot be selected, edited, dragged, or
  /// activated.
  final bool enabled;

  /// Whether the row displays the [MzTableState.highlighted] visual state.
  ///
  /// Defaults to `false`.
  final bool highlighted;

  /// Creates a copy of this style with the given fields replaced.
  ///
  /// Pass `null` explicitly for nullable fields to clear them; omit them to
  /// preserve the existing values.
  MzRowStyle copyWith({
    Object? decoration = _unset,
    Object? overlay = _unset,
    Object? textStyle = _unset,
    Object? cursor = _unset,
    Object? padding = _unset,
    Object? onEnter = _unset,
    Object? onExit = _unset,
    bool? enabled,
    bool? highlighted,
  }) => MzRowStyle(
    decoration: _opt(decoration, this.decoration),
    overlay: _opt(overlay, this.overlay),
    textStyle: _opt(textStyle, this.textStyle),
    cursor: _opt(cursor, this.cursor),
    padding: _opt(padding, this.padding),
    onEnter: _opt(onEnter, this.onEnter),
    onExit: _opt(onExit, this.onExit),
    enabled: enabled ?? this.enabled,
    highlighted: highlighted ?? this.highlighted,
  );

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    for (final (n, v) in [
      ('decoration', decoration),
      ('overlay', overlay),
      ('textStyle', textStyle),
      ('cursor', cursor),
      ('padding', padding),
    ]) {
      properties.add(DiagnosticsProperty(n, v, defaultValue: null));
    }
    properties
      ..add(FlagProperty('enabled', value: enabled, ifFalse: 'disabled'))
      ..add(
        FlagProperty('highlighted', value: highlighted, ifTrue: 'highlighted'),
      );
  }

  Object get _fields => (
    decoration,
    overlay,
    textStyle,
    cursor,
    padding,
    onEnter,
    onExit,
    enabled,
    highlighted,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzRowStyle && other._fields == _fields);

  @override
  int get hashCode => _fields.hashCode;
}
