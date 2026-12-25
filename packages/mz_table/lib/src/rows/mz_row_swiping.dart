/// @docImport 'package:mz_table/src/table/mz_sliver_table.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
/// @docImport 'package:mz_table/src/theme/mz_table_slots.dart';
/// @docImport 'package:mz_table/src/theme/mz_table_theme_data.dart';
/// @docImport 'package:mz_table/src/theme/mz_table_tokens.dart';
library;

import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

const Object _unset = Object();
T? _opt<T>(Object? value, T? current) =>
    identical(value, _unset) ? current : value as T?;
double? _optDouble(Object? value, double? current) =>
    identical(value, _unset) ? current : (value as num?)?.toDouble();

/// The horizontal edge of a table row on which swipe actions appear.
///
/// See also:
///
///  * [MzRowSwiping], which configures swipe actions for both edges.
enum MzSwipeSide {
  /// The leading edge (left in left-to-right text), revealed by dragging the
  /// row toward the trailing edge.
  start,

  /// The trailing edge (right in left-to-right text), revealed by dragging the
  /// row toward the leading edge.
  end,
}

/// An individual action button revealed by swiping a table row.
///
/// Each action is also registered as a custom semantics action on the row so
/// assistive technologies can trigger it even when horizontal swiping is
/// disabled.
///
/// See also:
///
///  * [MzRowSwiping], which attaches lists of [MzSwipeAction] objects to the
///    leading and trailing edges of table rows.
///  * [MzSwipeActionThemeData], which controls default colors, width, and text
///    style for swipe actions.
@immutable
class MzSwipeAction {
  /// Creates an [MzSwipeAction] that calls [onPressed] with the swiped row's
  /// delegate index.
  const MzSwipeAction({
    required this.label,
    required this.onPressed,
    this.icon,
    this.destructive = false,
    this.color,
    this.foregroundColor,
  });

  /// The localized label shown on the action button and exposed as the row's
  /// semantics action name.
  final String label;

  /// Callback called with the row's index in the delegate after the swiped row
  /// closes.
  final ValueChanged<int> onPressed;

  /// The icon displayed above [label], or `null` for a text-only button.
  final IconData? icon;

  /// Whether this action removes or discards data.
  ///
  /// Defaults to `false`. When `true` and [color] is `null`, the button uses
  /// [MzSwipeActionThemeData.destructiveColor] instead of
  /// [MzSwipeActionThemeData.color].
  final bool destructive;

  /// The background fill color for this action button.
  ///
  /// When `null`, falls back to [MzSwipeActionThemeData.destructiveColor] if
  /// [destructive] is `true`, or [MzSwipeActionThemeData.color] otherwise.
  final Color? color;

  /// The icon and label color for this action button.
  ///
  /// When `null`, falls back to [MzSwipeActionThemeData.foregroundColor].
  final Color? foregroundColor;

  Object get _fields =>
      (label, onPressed, icon, destructive, color, foregroundColor);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzSwipeAction && other._fields == _fields);

  @override
  int get hashCode => _fields.hashCode;
}

/// Configuration for touch-driven horizontal swipe actions on data rows of an
/// [MzTable] or [MzSliverTable].
///
/// On touch devices, dragging a row toward the trailing edge reveals [start]
/// actions and dragging toward the leading edge reveals [end] actions. A fast
/// fling or a drag past halfway settles the strip open; tapping the row or
/// opening another row closes it, and tapping an action closes the row before
/// running [MzSwipeAction.onPressed].
///
/// Horizontal swiping activates only when all columns fit within the table
/// viewport (so swipe gestures never conflict with horizontal scrolling) and
/// ignores mouse drags. Every action is also exposed as a custom semantics
/// action on its row regardless of horizontal scrolling; duplicate labels are
/// disambiguated with a numeric suffix (such as `"Move"`, `"Move (2)"`) via
/// [semanticsLabel].
///
/// ```dart
/// MzTable.builder(
///   rowCount: orders.length,
///   columns: columns,
///   rowSwiping: MzRowSwiping(
///     end: [
///       MzSwipeAction(
///         label: 'Delete',
///         destructive: true,
///         onPressed: (index) => deleteOrder(orders[index]),
///       ),
///     ],
///   ),
/// );
/// ```
///
/// See also:
///
///  * [MzSwipeAction], which defines an individual swipe button.
///  * [MzSwipeActionThemeData], which styles the revealed action strip.
///  * [MzSliverTable.rowSwiping], the table property that accepts this
///    configuration.
@immutable
class MzRowSwiping with Diagnosticable {
  /// Creates an [MzRowSwiping] configuration with optional [start] and [end]
  /// action lists and a [canSwipe] predicate.
  const MzRowSwiping({
    this.start = const [],
    this.end = const [],
    this.canSwipe,
    this.supportedDevices,
  });

  /// The actions revealed on the leading edge, ordered from the start edge
  /// inward.
  ///
  /// Defaults to an empty list.
  final List<MzSwipeAction> start;

  /// The actions revealed on the trailing edge, ordered from the start of the
  /// revealed strip toward the end edge.
  ///
  /// Defaults to an empty list.
  final List<MzSwipeAction> end;

  /// Predicate that determines whether the data row at `index` exposes swipe
  /// actions.
  ///
  /// When `null`, every data row exposes the configured [start] and [end]
  /// actions.
  final bool Function(int index)? canSwipe;

  /// Pointer device kinds permitted to trigger horizontal row swiping.
  ///
  /// When `null`, defaults to touch and stylus devices
  /// (`{PointerDeviceKind.touch, PointerDeviceKind.stylus,
  /// PointerDeviceKind.invertedStylus}`) so desktop mouse drags do not conflict
  /// with horizontal scrolling or cell-range selection. Include
  /// [ui.PointerDeviceKind.mouse] to allow mouse-driven swiping on web and
  /// desktop when columns fit within the viewport.
  final Set<ui.PointerDeviceKind>? supportedDevices;

  /// All configured swipe actions in a newly created list, with [start]
  /// actions followed by [end] actions.
  List<MzSwipeAction> get actions => [...start, ...end];

  /// Returns the configured list of swipe actions for [side].
  List<MzSwipeAction> actionsOn(MzSwipeSide side) => switch (side) {
    MzSwipeSide.start => start,
    MzSwipeSide.end => end,
  };

  /// Returns the unique semantics action label for the action at [index] on
  /// [side].
  ///
  /// If earlier actions (scanning [start] before [end]) share the same
  /// [MzSwipeAction.label], appends `' (n)'` where `n` is the 1-based
  /// occurrence count so screen readers can distinguish actions by label.
  String semanticsLabel(MzSwipeSide side, int index) {
    final label = actionsOn(side)[index].label;
    final n =
        1 +
        start
            .take(side == .start ? index : start.length)
            .where((a) => a.label == label)
            .length +
        (side == .end
            ? end.take(index).where((a) => a.label == label).length
            : 0);
    return n == 1 ? label : '$label ($n)';
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MzRowSwiping &&
          listEquals(other.start, start) &&
          listEquals(other.end, end) &&
          other.canSwipe == canSwipe &&
          setEquals(other.supportedDevices, supportedDevices);

  @override
  int get hashCode => Object.hash(
    Object.hashAll(start),
    Object.hashAll(end),
    canSwipe,
    supportedDevices == null
        ? null
        : Object.hashAllUnordered(supportedDevices!),
  );

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(
        IterableProperty<MzSwipeAction>('start', start, defaultValue: const []),
      )
      ..add(IterableProperty<MzSwipeAction>('end', end, defaultValue: const []))
      ..add(ObjectFlagProperty<Function>.has('canSwipe', canSwipe));
  }
}

/// Parameters passed to an [MzSwipeActionsBuilder] to render the revealed
/// action strip of a swiped row.
///
/// See also:
///
///  * [MzTableSlots.swipeActionsBuilder], which customizes how the action
///    strip is built.
@immutable
class MzSwipeActionsDetails {
  /// Creates an [MzSwipeActionsDetails] for the [actions] revealed on [side].
  const MzSwipeActionsDetails({
    required this.side,
    required this.actions,
    required this.actionWidth,
    required this.perform,
    this.theme,
  });

  /// The horizontal edge of the row on which this strip sits.
  final MzSwipeSide side;

  /// The actions in this strip, ordered from the start of the strip.
  final List<MzSwipeAction> actions;

  /// The logical pixel width allocated to each action button.
  ///
  /// The strip's total width is `actions.length * actionWidth` and its height
  /// matches the swiped row.
  final double actionWidth;

  /// The active [MzTableThemeData.swipeActionTheme], if configured.
  final MzSwipeActionThemeData? theme;

  /// Callback that closes the swiped row and runs the action at the given
  /// index in [actions].
  final ValueChanged<int> perform;
}

/// Signature for a builder that creates the revealed action strip of a swiped
/// row.
///
/// See also:
///
///  * [MzTableSlots.swipeActionsBuilder], which accepts this builder.
///  * [MzSwipeActionsDetails], the payload passed to the builder.
typedef MzSwipeActionsBuilder = Widget Function(
  BuildContext context,
  MzSwipeActionsDetails details,
);

/// Visual theme properties for swipe action buttons configured in
/// [MzTableThemeData.swipeActionTheme].
///
/// Any `null` property falls back to values derived from [MzTableTokens] (or
/// [defaultActionWidth] for [actionWidth]).
@immutable
class MzSwipeActionThemeData with Diagnosticable {
  /// Creates an [MzSwipeActionThemeData] with optional color, width, and text
  /// style overrides.
  const MzSwipeActionThemeData({
    this.color,
    this.foregroundColor,
    this.destructiveColor,
    this.actionWidth,
    this.textStyle,
  });

  /// The default background fill color for non-destructive actions.
  ///
  /// Falls back to [MzTableColors.primary] from [MzTableTokens] when `null`.
  final Color? color;

  /// The default icon and label color for action buttons.
  ///
  /// Falls back to [MzTableColors.onPrimary] from [MzTableTokens] when `null`.
  final Color? foregroundColor;

  /// The default background fill color for [MzSwipeAction.destructive]
  /// actions.
  ///
  /// Falls back to [MzTableColors.error] from [MzTableTokens] when `null`.
  final Color? destructiveColor;

  /// The logical pixel width of each action button.
  ///
  /// Defaults to [defaultActionWidth] (`80.0`) when `null`.
  final double? actionWidth;

  /// The text style applied to action labels.
  ///
  /// Falls back to the label typography from [MzTableTokens] when `null`.
  final TextStyle? textStyle;

  /// The fallback width in logical pixels of each action button when
  /// [actionWidth] is `null`.
  static const double defaultActionWidth = 80;

  /// Creates a copy of this theme with the given fields replaced.
  ///
  /// Pass `null` explicitly for any field to clear it; omit it to preserve
  /// the existing value.
  MzSwipeActionThemeData copyWith({
    Object? color = _unset,
    Object? foregroundColor = _unset,
    Object? destructiveColor = _unset,
    Object? actionWidth = _unset,
    Object? textStyle = _unset,
  }) => MzSwipeActionThemeData(
    color: _opt(color, this.color),
    foregroundColor: _opt(foregroundColor, this.foregroundColor),
    destructiveColor: _opt(destructiveColor, this.destructiveColor),
    actionWidth: _optDouble(actionWidth, this.actionWidth),
    textStyle: _opt(textStyle, this.textStyle),
  );

  /// Returns a new [MzSwipeActionThemeData] combining this theme with the
  /// non-null properties of [other].
  ///
  /// Returns `this` unchanged when [other] is `null`. The [textStyle] field is
  /// merged via [TextStyle.merge].
  MzSwipeActionThemeData merge(MzSwipeActionThemeData? other) => other == null
      ? this
      : MzSwipeActionThemeData(
          color: other.color ?? color,
          foregroundColor: other.foregroundColor ?? foregroundColor,
          destructiveColor: other.destructiveColor ?? destructiveColor,
          actionWidth: other.actionWidth ?? actionWidth,
          textStyle: textStyle?.merge(other.textStyle) ?? other.textStyle,
        );

  /// Linearly interpolates between two [MzSwipeActionThemeData] objects.
  ///
  /// Returns [a] when [t] is `0.0` and [b] when [t] is `1.0`. If either [a] or
  /// [b] is `null`, switches at `t < 0.5`. The interpolated [actionWidth] is
  /// clamped to be non-negative.
  static MzSwipeActionThemeData? lerp(
    MzSwipeActionThemeData? a,
    MzSwipeActionThemeData? b,
    double t,
  ) {
    if (identical(a, b) || t == 0) return a;
    if (t == 1) return b;
    if (a == null || b == null) return t < 0.5 ? a : b;
    return MzSwipeActionThemeData(
      color: Color.lerp(a.color, b.color, t),
      foregroundColor: Color.lerp(a.foregroundColor, b.foregroundColor, t),
      destructiveColor: Color.lerp(a.destructiveColor, b.destructiveColor, t),
      actionWidth: ui
          .lerpDouble(a.actionWidth, b.actionWidth, t)
          ?.clamp(0.0, double.infinity),
      textStyle: TextStyle.lerp(a.textStyle, b.textStyle, t),
    );
  }

  Object get _fields =>
      (color, foregroundColor, destructiveColor, actionWidth, textStyle);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzSwipeActionThemeData && other._fields == _fields);

  @override
  int get hashCode => _fields.hashCode;

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    for (final (n, c) in [
      ('color', color),
      ('foregroundColor', foregroundColor),
      ('destructiveColor', destructiveColor),
    ]) {
      properties.add(ColorProperty(n, c, defaultValue: null));
    }
    properties
      ..add(DoubleProperty('actionWidth', actionWidth, defaultValue: null))
      ..add(DiagnosticsProperty('textStyle', textStyle, defaultValue: null));
  }
}
