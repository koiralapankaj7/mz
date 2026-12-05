/// @docImport 'package:mz_table/src/theme/mz_table_style.dart';
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/rows/mz_row_decoration.dart';
import 'package:mz_table/src/theme/mz_table_style.dart';
import 'package:mz_table/src/theme/mz_table_theme_data.dart';

/// The look of the data row at [index] ([MzTableStyle.row]),
/// like `TableView`'s `rowBuilder`; null keeps the theme's.
typedef MzRowStyleBuilder = MzRowStyle? Function(int index);

/// How one data row looks and reacts ([MzTableStyle.row]), over the
/// theme's row looks ([MzTableThemeData.rowDecoration],
/// [MzTableThemeData.rowTextStyle]), as Flutter's `DataRow.color` is over
/// `DataTable.dataRowColor`.
///
/// The state looks are [WidgetStateProperty]s, resolved with the row's
/// states: [WidgetState.selected], [WidgetState.focused] (the keyboard row
/// focus, `MzTableNavigation.rows`), [WidgetState.disabled] ([enabled]
/// false), [MzTableState.highlighted] ([highlighted]),
/// [MzTableState.editing] (a row edit is open in it), and, painted by the
/// row's render object without a rebuild, [WidgetState.hovered] and
/// [WidgetState.pressed]. Every null field keeps what the table would
/// paint without it.
@immutable
class MzRowStyle with Diagnosticable {
  /// Creates a row style.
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

  /// The row's base decoration, resolved with all of its states, in place
  /// of the stripe ([MzTableThemeData.stripeDecoration]) and the row
  /// theme's; while the mouse is over the row it is resolved again with
  /// [WidgetState.hovered] (a row whose own background changes with hover).
  /// The table's row lines are added unless it has its own border.
  final WidgetStateProperty<MzRowDecoration?>? decoration;

  /// The layers painted over [decoration], each of the row's states
  /// resolved on its own, in place of the theme's
  /// [MzTableThemeData.rowDecoration] (as Flutter's
  /// `ButtonStyle.overlayColor`): [WidgetState.hovered] while the mouse is
  /// over the row, [WidgetState.pressed] while it is pressed. A state this
  /// resolves to null keeps the theme's; `MzRowDecoration()` paints none.
  final WidgetStateProperty<MzRowDecoration?>? overlay;

  /// Merged over the row's text style (painted and mounted cells), after
  /// [MzTableThemeData.rowTextStyle]; resolved with all of the row's states.
  final WidgetStateProperty<TextStyle?>? textStyle;

  /// The mouse cursor over the row.
  final MouseCursor? cursor;

  /// Space around the row inside its extent, outside its decoration.
  final EdgeInsetsGeometry? padding;

  /// Called when a mouse enters the row.
  final PointerEnterEventListener? onEnter;

  /// Called when a mouse leaves the row.
  final PointerExitEventListener? onExit;

  /// Whether the row takes part in the table's features: a disabled row
  /// shows its [WidgetState.disabled] look and is never selected, edited or
  /// activated.
  final bool enabled;

  /// Whether the row shows as highlighted (the app's or its view's
  /// highlighted row): its [MzTableState.highlighted] look.
  final bool highlighted;

  /// A copy with the given fields replaced.
  MzRowStyle copyWith({
    WidgetStateProperty<MzRowDecoration?>? decoration,
    WidgetStateProperty<MzRowDecoration?>? overlay,
    WidgetStateProperty<TextStyle?>? textStyle,
    MouseCursor? cursor,
    EdgeInsetsGeometry? padding,
    PointerEnterEventListener? onEnter,
    PointerExitEventListener? onExit,
    bool? enabled,
    bool? highlighted,
  }) => MzRowStyle(
    decoration: decoration ?? this.decoration,
    overlay: overlay ?? this.overlay,
    textStyle: textStyle ?? this.textStyle,
    cursor: cursor ?? this.cursor,
    padding: padding ?? this.padding,
    onEnter: onEnter ?? this.onEnter,
    onExit: onExit ?? this.onExit,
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
