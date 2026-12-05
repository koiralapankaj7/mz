import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Which edge of a row swipe actions sit on; see [MzRowSwiping].
enum MzSwipeSide {
  /// The leading edge (left in left-to-right text), revealed by dragging
  /// the row toward the end.
  start,

  /// The trailing edge, revealed by dragging the row toward the start.
  end,
}

/// A button a row swipe reveals; see [MzRowSwiping].
@immutable
class MzSwipeAction {
  /// Creates a swipe action that calls [onPressed] with the row's index.
  const MzSwipeAction({
    required this.label,
    required this.onPressed,
    this.icon,
    this.destructive = false,
    this.color,
    this.foregroundColor,
  });

  /// Localized text of the button (and of the row's semantics action).
  final String label;

  /// Called with the row's index in the delegate; the row closes first.
  final ValueChanged<int> onPressed;

  /// Glyph over the label, or none.
  final IconData? icon;

  /// Whether the action removes or discards something: it takes
  /// [MzSwipeActionThemeData.destructiveColor] instead of
  /// [MzSwipeActionThemeData.color].
  final bool destructive;

  /// Fill of this button only; the theme's colour when null.
  final Color? color;

  /// Icon and text colour of this button only; the theme's when null.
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

/// Swipe row actions of a table (`MzSliverTable.rowSwiping`): on touch, a
/// row dragged toward the end reveals [start], toward the start reveals
/// [end]. A fast or half-way drag opens the actions, tapping the row or
/// opening another row closes them, and tapping an action closes the row
/// and runs it.
///
/// Follows `Dismissible` (widgets/dismissible.dart): a horizontal drag
/// moves the row by an `AnimationController`, and its end settles it open
/// or closed. Rows swipe only while the columns fit the table's width (no
/// sideways scroll), so the drag never competes with the scroll; mouse
/// drags never swipe. Every action is also a semantics action of its row,
/// so screen readers reach them whether or not rows can swipe; actions
/// that share a label are numbered there ("Move", "Move (2)").
///
/// ```dart
/// rowSwiping: MzRowSwiping(
///   end: [
///     MzSwipeAction(
///       label: 'Delete',
///       destructive: true,
///       onPressed: (index) => delete(orders[index]),
///     ),
///   ],
/// ),
/// ```
@immutable
class MzRowSwiping with Diagnosticable {
  /// Creates swipe actions for a table's rows.
  const MzRowSwiping({
    this.start = const [],
    this.end = const [],
    this.canSwipe,
  });

  /// Actions at the start edge, in order from the edge.
  final List<MzSwipeAction> start;

  /// Actions at the end edge, in order from the start of the strip.
  final List<MzSwipeAction> end;

  /// Whether the data row at an index has its actions; every row when
  /// null.
  final bool Function(int index)? canSwipe;

  /// Every action, [start] first, then [end] (for a context menu, which
  /// the mouse and the keyboard reach).
  List<MzSwipeAction> get actions => [...start, ...end];

  /// The actions on [side].
  List<MzSwipeAction> actionsOn(MzSwipeSide side) => switch (side) {
    MzSwipeSide.start => start,
    MzSwipeSide.end => end,
  };

  /// The label of the semantics action of action [index] on [side]: its
  /// label, numbered (n) when n - 1 actions before it ([start] first) have
  /// the same label, since screen readers key a node's actions by label.
  String semanticsLabel(MzSwipeSide side, int index) {
    final label = actionsOn(side)[index].label;
    final prior = [
      ...start.take(side == MzSwipeSide.start ? index : start.length),
      if (side == MzSwipeSide.end) ...end.take(index),
    ];
    final n = 1 + prior.where((a) => a.label == label).length;
    return n == 1 ? label : '$label ($n)';
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MzRowSwiping &&
          listEquals(other.start, start) &&
          listEquals(other.end, end) &&
          other.canSwipe == canSwipe;

  @override
  int get hashCode =>
      Object.hash(Object.hashAll(start), Object.hashAll(end), canSwipe);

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

/// The action strip a swiped row reveals, as its builder
/// ([MzSwipeActionsBuilder], `MzTableSlots.swipeActionsBuilder`) gets it.
@immutable
class MzSwipeActionsDetails {
  /// The strip of [actions] on [side].
  const MzSwipeActionsDetails({
    required this.side,
    required this.actions,
    required this.actionWidth,
    required this.perform,
    this.theme,
  });

  /// The edge the strip sits on.
  final MzSwipeSide side;

  /// The actions, in order from the start of the strip.
  final List<MzSwipeAction> actions;

  /// The width of each action: the strip is `actions.length *
  /// actionWidth` wide and as tall as the row.
  final double actionWidth;

  /// The table's swipe action theme (`MzTableThemeData.swipeActionTheme`).
  final MzSwipeActionThemeData? theme;

  /// Closes the row and runs the action at an index of [actions].
  final ValueChanged<int> perform;
}

/// Builds the action strip of a swiped row.
typedef MzSwipeActionsBuilder = Widget Function(
  BuildContext context,
  MzSwipeActionsDetails details,
);

/// Look of the swipe action buttons (`MzTableThemeData.swipeActionTheme`).
@immutable
class MzSwipeActionThemeData with Diagnosticable {
  /// Creates a swipe action theme.
  const MzSwipeActionThemeData({
    this.color,
    this.foregroundColor,
    this.destructiveColor,
    this.actionWidth,
    this.textStyle,
  });

  /// Fill of actions (tokens: `MzTableColors.primary`).
  final Color? color;

  /// Icon and text colour of actions (tokens: `MzTableColors.onPrimary`).
  final Color? foregroundColor;

  /// Fill of [MzSwipeAction.destructive] actions (tokens:
  /// `MzTableColors.error`).
  final Color? destructiveColor;

  /// Width of each action button; [defaultActionWidth] when null.
  final double? actionWidth;

  /// Label style (tokens: the label typography).
  final TextStyle? textStyle;

  /// Action width when the theme sets none.
  static const double defaultActionWidth = 80;

  /// A copy of this theme with the given fields replaced.
  MzSwipeActionThemeData copyWith({
    Color? color,
    Color? foregroundColor,
    Color? destructiveColor,
    double? actionWidth,
    TextStyle? textStyle,
  }) => MzSwipeActionThemeData(
    color: color ?? this.color,
    foregroundColor: foregroundColor ?? this.foregroundColor,
    destructiveColor: destructiveColor ?? this.destructiveColor,
    actionWidth: actionWidth ?? this.actionWidth,
    textStyle: textStyle ?? this.textStyle,
  );

  /// This theme with [other]'s non-null fields on top.
  MzSwipeActionThemeData merge(MzSwipeActionThemeData? other) => other == null
      ? this
      : MzSwipeActionThemeData(
          color: other.color ?? color,
          foregroundColor: other.foregroundColor ?? foregroundColor,
          destructiveColor: other.destructiveColor ?? destructiveColor,
          actionWidth: other.actionWidth ?? actionWidth,
          textStyle: textStyle?.merge(other.textStyle) ?? other.textStyle,
        );

  /// Interpolates [a] and [b] at [t].
  static MzSwipeActionThemeData? lerp(
    MzSwipeActionThemeData? a,
    MzSwipeActionThemeData? b,
    double t,
  ) {
    if (identical(a, b)) return a;
    if (t == 0) return a;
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
