/// @docImport 'package:material_ui/material_ui.dart';
/// @docImport 'package:mz_table/src/table/mz_sliver_table.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
library;

import 'dart:async' show unawaited;
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/columns/mz_column_plan.dart';
import 'package:mz_table/src/columns/mz_column_width_solve.dart';
import 'package:mz_table/src/pinning/mz_pin_shadow.dart';
import 'package:mz_table/src/pinning/mz_table_pinning.dart';
import 'package:mz_table/src/rendering/mz_row_cell.dart';
import 'package:mz_table/src/rendering/mz_table_node.dart';
import 'package:mz_table/src/scrolling/mz_table_horizontal_scroll.dart';
import 'package:mz_table/src/scrolling/mz_table_scroll_context.dart';
import 'package:mz_table/src/table/mz_table_scope.dart';
import 'package:mz_table/src/theme/mz_table_border.dart';
import 'package:mz_table/src/theme/mz_table_slots.dart';
import 'package:mz_table/src/theme/mz_table_theme_data.dart';
import 'package:mz_table/src/theme/mz_table_tokens.dart' show MzTableTokens;

const Object _unset = Object();
T? _opt<T>(Object? value, T? current) =>
    identical(value, _unset) ? current : value as T?;
double? _optDouble(Object? value, double? current) =>
    identical(value, _unset) ? current : (value as num?)?.toDouble();

/// Signature for a builder that constructs a table scrollbar from [details].
///
/// Serves the same role as [ScrollBehavior.buildScrollbar], receiving the
/// controller, axis, notification predicate, optional [MzScrollbarStyle], and
/// scrolling child. See [MzTableScrollbars.builder] and
/// [MzTableSlots.scrollbarBuilder].
typedef MzScrollbarBuilder = Widget Function(
  BuildContext context,
  MzScrollbarDetails details,
);

/// Scrollbar configuration and child subtree passed to an
/// [MzScrollbarBuilder].
///
/// See also:
///
///  * [MzScrollbarBuilder], which builds a scrollbar widget from these
///    details.
///  * [MzTableScrollbars], which controls scrollbar placement, span, and
///    styling.
@immutable
class MzScrollbarDetails {
  /// Creates an [MzScrollbarDetails] for [controller] scrolling along [axis]
  /// around [child].
  const MzScrollbarDetails({
    required this.controller,
    required this.axis,
    required this.notificationPredicate,
    required this.child,
    this.style,
    this.thickness,
    this.thumbVisibility,
    this.trackVisibility,
    this.padding,
  });

  /// The [ScrollController] observed and driven by the scrollbar.
  final ScrollController controller;

  /// The scroll axis ([Axis.horizontal] or [Axis.vertical]).
  final Axis axis;

  /// Predicate selecting the [ScrollNotification] events handled by this
  /// scrollbar, matching [RawScrollbar.notificationPredicate].
  final ScrollNotificationPredicate notificationPredicate;

  /// The table-specific [MzScrollbarStyle] from [MzTableScrollbars.style], or
  /// `null` to keep the design system's scrollbar defaults.
  final MzScrollbarStyle? style;

  /// The thumb thickness override from [MzTableScrollbars.thickness], or `null`
  /// to fall back to [style] or the scrollbar default.
  final double? thickness;

  /// Whether the thumb remains visible when idle from
  /// [MzTableScrollbars.thumbVisibility], or `null` to fall back to [style] or
  /// the scrollbar default.
  final bool? thumbVisibility;

  /// Whether the track is drawn behind the thumb from
  /// [MzTableScrollbars.trackVisibility], or `null` to fall back to [style] or
  /// the scrollbar default.
  final bool? trackVisibility;

  /// The track insets forwarded to [RawScrollbar.padding] (for example, to
  /// clear pinned columns or pinned rows), or `null` to use ambient media
  /// padding.
  final EdgeInsets? padding;

  /// The scrolling content subtree through which scroll notifications bubble.
  final Widget child;
}

/// Positioning mode of a table scrollbar relative to its rows and outer
/// surface border.
enum MzScrollbarPlacement {
  /// Floats above the table's rows without reserving layout space so rows and
  /// grid borders paint behind the thumb.
  overlay,

  /// Reserves a dedicated gutter strip inside the table's surface and outer
  /// border so the thumb never obscures cell content.
  inside,

  /// Reserves a dedicated gutter strip outside the table's surface and outer
  /// border so the table outline encloses the rows alone.
  outside,
}

/// Horizontal region spanned by a table scrollbar when columns are pinned or
/// placed in pinned scroll areas.
enum MzScrollbarSpan {
  /// Restricts the scrollbar to the scrolling body between pinned columns.
  ///
  ///  * Horizontal: the body track spans only the body columns, and each
  ///    overflowing pinned scroll area renders its own thumb.
  ///  * Vertical: aligns at the trailing edge of the scrolling body,
  ///    immediately before any trailing pinned columns.
  body,

  /// Spans the table's full width or outer trailing edge, including pinned
  /// columns.
  ///
  ///  * Horizontal: renders a single track across the entire table width
  ///    (pinned scroll areas remain scrollable via wheel, trackpad, or keyboard
  ///    without separate thumbs).
  ///  * Vertical: aligns at the table's outer trailing edge (right in LTR,
  ///    left in RTL).
  table,
}

/// Configuration for the vertical and horizontal scrollbars of an [MzTable] or
/// [MzSliverTable].
///
/// By default, scrollbars delegate to the active
/// [MzTableSlots.scrollbarBuilder] (such as Material's [Scrollbar]) or fall
/// back to [RawScrollbar], with any non-null fields of [style] overriding
/// defaults.
///
/// Both bars default to [MzScrollbarPlacement.overlay]: the vertical bar sits
/// at the table's outer trailing edge ([MzScrollbarSpan.table]) clearing
/// pinned header and footer rows ([verticalClearsPinnedRows]), while the
/// horizontal bar sits over the scrolling body ([MzScrollbarSpan.body]) above
/// any pinned footer ([horizontalBeforeFooter]). Either bar can instead
/// reserve a gutter via [MzScrollbarPlacement.inside] or
/// [MzScrollbarPlacement.outside].
///
/// ```dart
/// const MzTableThemeData(
///   scrollbars: MzTableScrollbars(
///     thumbVisibility: true,
///     horizontalPlacement: MzScrollbarPlacement.inside,
///     verticalPlacement: MzScrollbarPlacement.inside,
///     gutterColor: Color(0xFFF1F2F4),
///   ),
/// )
/// ```
///
/// See also:
///
///  * [MzTableThemeData.scrollbars], which applies this configuration to a
///    table.
///  * [MzScrollbarStyle], which customizes thumb and track appearance by
///    [WidgetState].
@immutable
class MzTableScrollbars with Diagnosticable {
  /// Creates an [MzTableScrollbars] configuration.
  ///
  /// Asserts that [gutterExtent] (when non-null) and [gutterSpacing] are
  /// non-negative.
  const MzTableScrollbars({
    this.thickness,
    this.thumbVisibility,
    this.trackVisibility,
    this.vertical = true,
    this.horizontal = true,
    this.horizontalPlacement = MzScrollbarPlacement.overlay,
    this.verticalPlacement = MzScrollbarPlacement.overlay,
    this.horizontalSpan = MzScrollbarSpan.body,
    this.verticalSpan = MzScrollbarSpan.table,
    this.horizontalBeforeFooter = true,
    this.verticalClearsPinnedRows = true,
    this.gutterExtent,
    this.gutterSpacing = 0,
    this.gutterColor,
    this.gutterDecoration,
    this.gutterLines = true,
    this.style,
    this.builder,
  }) : assert(
         gutterExtent == null || gutterExtent >= 0,
         'MzTableScrollbars: gutterExtent must be >= 0',
       ),
       assert(
         gutterSpacing >= 0,
         'MzTableScrollbars: gutterSpacing must be >= 0',
       );

  /// The thickness of both scrollbars in logical pixels, or `null` to defer to
  /// [style] or the scrollbar's default.
  final double? thickness;

  /// Whether scrollbar thumbs remain visible while idle, or `null` to defer to
  /// [style] or the scrollbar's default (fade out when idle).
  final bool? thumbVisibility;

  /// Whether scrollbar tracks are painted behind the thumbs, or `null` to
  /// defer to [style] or the scrollbar's default (hidden).
  final bool? trackVisibility;

  /// Whether the table displays a vertical scrollbar.
  ///
  /// When `false`, also suppresses Flutter's automatic desktop/web vertical
  /// scrollbar. Defaults to `true`.
  final bool vertical;

  /// Whether the table displays a horizontal scrollbar.
  ///
  /// Defaults to `true`.
  final bool horizontal;

  /// The placement of the horizontal scrollbar relative to the table's rows
  /// and outer border.
  ///
  /// Defaults to [MzScrollbarPlacement.overlay].
  final MzScrollbarPlacement horizontalPlacement;

  /// The placement of the vertical scrollbar relative to the table's rows and
  /// outer border.
  ///
  /// Defaults to [MzScrollbarPlacement.overlay].
  final MzScrollbarPlacement verticalPlacement;

  /// The horizontal region spanned by the horizontal scrollbar track when
  /// columns are pinned or in pinned scroll areas.
  ///
  /// Defaults to [MzScrollbarSpan.body].
  final MzScrollbarSpan horizontalSpan;

  /// The horizontal alignment of the vertical scrollbar when trailing columns
  /// are pinned.
  ///
  /// Defaults to [MzScrollbarSpan.table] (the table's outer trailing edge).
  /// [MzScrollbarSpan.body] places the vertical bar immediately before
  /// trailing pinned columns when [verticalPlacement] is
  /// [MzScrollbarPlacement.overlay] or [MzScrollbarPlacement.inside].
  final MzScrollbarSpan verticalSpan;

  /// Whether the horizontal scrollbar sits above a pinned footer and trailing
  /// pinned rows (`true`, the default) or below the footer (`false`).
  ///
  /// Applies when [horizontalPlacement] is [MzScrollbarPlacement.overlay] or
  /// [MzScrollbarPlacement.inside].
  final bool horizontalBeforeFooter;

  /// Whether the vertical scrollbar track clears pinned header/leading rows at
  /// the top and pinned footer/trailing rows at the bottom (`true`, the
  /// default) or spans the table's full height (`false`).
  final bool verticalClearsPinnedRows;

  /// The thickness of a dedicated scrollbar gutter strip
  /// ([MzScrollbarPlacement.inside] or [MzScrollbarPlacement.outside]) in
  /// logical pixels.
  ///
  /// Must be non-negative when non-null. When `null`, computed automatically to
  /// fit the hovered thumb thickness (12 px with a visible track, 8 px
  /// otherwise) plus twice the cross-axis margin.
  final double? gutterExtent;

  /// The gap in logical pixels between the table's outer border and an
  /// [MzScrollbarPlacement.outside] scrollbar strip.
  ///
  /// Collapses to `0.0` when the axis does not overflow. Must be non-negative.
  /// Ignored for [MzScrollbarPlacement.overlay] and
  /// [MzScrollbarPlacement.inside]. Defaults to `0.0`.
  final double gutterSpacing;

  /// The solid background color painted behind a dedicated scrollbar gutter
  /// strip ([MzScrollbarPlacement.inside] or [MzScrollbarPlacement.outside]).
  ///
  /// Ignored when [gutterDecoration] is non-null or placement is
  /// [MzScrollbarPlacement.overlay]. Defaults to `null` (transparent).
  final Color? gutterColor;

  /// The [Decoration] painted behind a dedicated scrollbar gutter strip
  /// ([MzScrollbarPlacement.inside] or [MzScrollbarPlacement.outside]), such
  /// as a [BoxDecoration] with rounded corners, borders, or a gradient.
  ///
  /// Takes precedence over [gutterColor] when both are set. Ignored for
  /// [MzScrollbarPlacement.overlay]. Defaults to `null`.
  final Decoration? gutterDecoration;

  /// Whether an [MzScrollbarPlacement.inside] gutter paints its separator line
  /// and continues pinned-column dividers and pin shadows
  /// ([MzTableBorder.pinned], [MzTablePinThemeData.shadow]).
  ///
  /// Defaults to `true`.
  final bool gutterLines;

  /// The visual styling for the table's scrollbars (including pinned scroll
  /// area thumbs).
  ///
  /// Non-null fields override the scrollbar's defaults (such as Material's
  /// [ScrollbarTheme]); `null` fields preserve them.
  final MzScrollbarStyle? style;

  /// Builder that constructs the table's scrollbars (and pinned scroll area
  /// bars), overriding [MzTableSlots.scrollbarBuilder] and the default
  /// [RawScrollbar].
  final MzScrollbarBuilder? builder;

  /// Linearly interpolates between two [MzTableScrollbars] configurations [a]
  /// and [b] at fraction [t].
  ///
  /// Returns [a] when `identical(a, b)` or `t == 0`, [b] when `t == 1`, and
  /// switches at `t < 0.5` when either [a] or [b] is `null`. Non-negative
  /// extents ([thickness], [gutterExtent], [gutterSpacing]), [gutterColor],
  /// [gutterDecoration], and [style] interpolate continuously; booleans,
  /// placements, spans, and [builder] switch at `t < 0.5`.
  static MzTableScrollbars? lerp(
    MzTableScrollbars? a,
    MzTableScrollbars? b,
    double t,
  ) {
    if (identical(a, b) || t == 0) return a;
    if (t == 1) return b;
    if (a == null || b == null) return t < 0.5 ? a : b;
    final near = t < 0.5 ? a : b;
    double? lerpNonNeg(double? x, double? y) =>
        lerpDouble(x, y, t)?.clamp(0.0, double.infinity);
    return near.copyWith(
      thickness: lerpNonNeg(a.thickness, b.thickness),
      gutterExtent: lerpNonNeg(a.gutterExtent, b.gutterExtent),
      gutterSpacing: lerpNonNeg(a.gutterSpacing, b.gutterSpacing),
      gutterColor: Color.lerp(a.gutterColor, b.gutterColor, t),
      gutterDecoration: Decoration.lerp(
        a.gutterDecoration,
        b.gutterDecoration,
        t,
      ),
      style: MzScrollbarStyle.lerp(a.style, b.style, t),
    );
  }

  /// Creates a copy of this configuration with the given fields replaced.
  ///
  /// Pass `null` explicitly for nullable fields to clear them; omit them to
  /// preserve the existing values.
  MzTableScrollbars copyWith({
    Object? thickness = _unset,
    Object? thumbVisibility = _unset,
    Object? trackVisibility = _unset,
    bool? vertical,
    bool? horizontal,
    MzScrollbarPlacement? horizontalPlacement,
    MzScrollbarPlacement? verticalPlacement,
    MzScrollbarSpan? horizontalSpan,
    MzScrollbarSpan? verticalSpan,
    bool? horizontalBeforeFooter,
    bool? verticalClearsPinnedRows,
    Object? gutterExtent = _unset,
    double? gutterSpacing,
    Object? gutterColor = _unset,
    Object? gutterDecoration = _unset,
    bool? gutterLines,
    Object? style = _unset,
    Object? builder = _unset,
  }) => MzTableScrollbars(
    thickness: _optDouble(thickness, this.thickness),
    thumbVisibility: _opt(thumbVisibility, this.thumbVisibility),
    trackVisibility: _opt(trackVisibility, this.trackVisibility),
    vertical: vertical ?? this.vertical,
    horizontal: horizontal ?? this.horizontal,
    horizontalPlacement: horizontalPlacement ?? this.horizontalPlacement,
    verticalPlacement: verticalPlacement ?? this.verticalPlacement,
    horizontalSpan: horizontalSpan ?? this.horizontalSpan,
    verticalSpan: verticalSpan ?? this.verticalSpan,
    horizontalBeforeFooter:
        horizontalBeforeFooter ?? this.horizontalBeforeFooter,
    verticalClearsPinnedRows:
        verticalClearsPinnedRows ?? this.verticalClearsPinnedRows,
    gutterExtent: _optDouble(gutterExtent, this.gutterExtent),
    gutterSpacing: gutterSpacing ?? this.gutterSpacing,
    gutterColor: _opt(gutterColor, this.gutterColor),
    gutterDecoration: _opt(gutterDecoration, this.gutterDecoration),
    gutterLines: gutterLines ?? this.gutterLines,
    style: _opt(style, this.style),
    builder: _opt(builder, this.builder),
  );

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    final a = properties.add;
    void flag(String n, String f, {required bool? v, String? t}) =>
        a(FlagProperty(n, value: v, ifTrue: t, ifFalse: f));
    flag(
      'thumbVisibility',
      'thumb fades',
      v: thumbVisibility,
      t: 'thumb always visible',
    );
    flag(
      'trackVisibility',
      'track hidden',
      v: trackVisibility,
      t: 'track visible',
    );
    flag('vertical', 'no vertical', v: vertical);
    flag('horizontal', 'no horizontal', v: horizontal);
    flag(
      'horizontalBeforeFooter',
      'horizontal after footer',
      v: horizontalBeforeFooter,
    );
    flag(
      'verticalClearsPinnedRows',
      'vertical spans pinned rows',
      v: verticalClearsPinnedRows,
    );
    flag('gutterLines', 'no gutterLines', v: gutterLines);
    void en<E extends Enum>(String n, E v, E d) =>
        a(EnumProperty(n, v, defaultValue: d));
    const ov = MzScrollbarPlacement.overlay;
    en('horizontalPlacement', horizontalPlacement, ov);
    en('verticalPlacement', verticalPlacement, ov);
    en('horizontalSpan', horizontalSpan, MzScrollbarSpan.body);
    en('verticalSpan', verticalSpan, MzScrollbarSpan.table);
    a(DoubleProperty('thickness', thickness, defaultValue: null));
    a(DoubleProperty('gutterExtent', gutterExtent, defaultValue: null));
    a(DoubleProperty('gutterSpacing', gutterSpacing, defaultValue: 0));
    a(ColorProperty('gutterColor', gutterColor, defaultValue: null));
    a(DiagnosticsProperty('gutterDecoration', gutterDecoration));
    a(DiagnosticsProperty('style', style, defaultValue: null));
    a(ObjectFlagProperty<MzScrollbarBuilder>.has('builder', builder));
  }

  Object get _fields => (
    thickness,
    thumbVisibility,
    trackVisibility,
    vertical,
    horizontal,
    horizontalPlacement,
    verticalPlacement,
    horizontalSpan,
    verticalSpan,
    horizontalBeforeFooter,
    verticalClearsPinnedRows,
    gutterExtent,
    gutterSpacing,
    gutterColor,
    gutterDecoration,
    gutterLines,
    style,
    builder,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzTableScrollbars && other._fields == _fields);

  @override
  int get hashCode => _fields.hashCode;
}

/// State-dependent thumb and track styling for table scrollbars, built on
/// `package:flutter/widgets.dart` without Material dependencies.
///
/// Mirrors [ScrollbarThemeData] for [MzTableScrollbars.style] (including
/// pinned scroll area thumbs). Any field left `null` keeps the underlying
/// scrollbar's default.
///
/// ```dart
/// const scrollbarStyle = MzScrollbarStyle(
///   radius: Radius.circular(6),
///   thickness: WidgetStatePropertyAll<double>(8),
///   thumbColor: WidgetStatePropertyAll<Color>(Color(0x664A4F57)),
///   crossAxisMargin: 2,
/// );
/// ```
///
/// See also:
///
///  * [MzTableScrollbars.style], which applies this style to a table's
///    scrollbars.
///  * [ScrollbarThemeData], the Material equivalent that this class parallels.
@immutable
class MzScrollbarStyle with Diagnosticable {
  /// Creates an [MzScrollbarStyle] with optional thumb and track overrides.
  const MzScrollbarStyle({
    this.thumbVisibility,
    this.thickness,
    this.trackVisibility,
    this.radius,
    this.thumbColor,
    this.trackColor,
    this.trackBorderColor,
    this.crossAxisMargin,
    this.mainAxisMargin,
    this.minThumbLength,
    this.interactive,
  });

  /// Whether the scrollbar thumb remains visible while not scrolling, resolved
  /// per [WidgetState].
  final WidgetStateProperty<bool?>? thumbVisibility;

  /// The scrollbar thumb thickness in logical pixels, resolved per
  /// [WidgetState] (such as [WidgetState.hovered] or [WidgetState.dragged]).
  final WidgetStateProperty<double?>? thickness;

  /// Whether the scrollbar track is drawn behind the thumb, resolved per
  /// [WidgetState].
  final WidgetStateProperty<bool?>? trackVisibility;

  /// The corner radius of the scrollbar thumb.
  final Radius? radius;

  /// The fill color of the scrollbar thumb, resolved per [WidgetState].
  final WidgetStateProperty<Color?>? thumbColor;

  /// The fill color of the scrollbar track, resolved per [WidgetState].
  final WidgetStateProperty<Color?>? trackColor;

  /// The border color along the edge of the scrollbar track, resolved per
  /// [WidgetState].
  final WidgetStateProperty<Color?>? trackBorderColor;

  /// The distance in logical pixels between the thumb and the edge it runs
  /// along.
  final double? crossAxisMargin;

  /// The padding in logical pixels at either end of the scrollbar track.
  final double? mainAxisMargin;

  /// The minimum length of the scrollbar thumb in logical pixels.
  final double? minThumbLength;

  /// Whether the scrollbar thumb can be dragged and the track tapped to scroll.
  final bool? interactive;

  /// Creates a copy of this style with the given fields replaced.
  ///
  /// Pass `null` explicitly for any field to clear it; omit it to preserve
  /// the existing value.
  MzScrollbarStyle copyWith({
    Object? thumbVisibility = _unset,
    Object? thickness = _unset,
    Object? trackVisibility = _unset,
    Object? radius = _unset,
    Object? thumbColor = _unset,
    Object? trackColor = _unset,
    Object? trackBorderColor = _unset,
    Object? crossAxisMargin = _unset,
    Object? mainAxisMargin = _unset,
    Object? minThumbLength = _unset,
    Object? interactive = _unset,
  }) => MzScrollbarStyle(
    thumbVisibility: _opt(thumbVisibility, this.thumbVisibility),
    thickness: _opt(thickness, this.thickness),
    trackVisibility: _opt(trackVisibility, this.trackVisibility),
    radius: _opt(radius, this.radius),
    thumbColor: _opt(thumbColor, this.thumbColor),
    trackColor: _opt(trackColor, this.trackColor),
    trackBorderColor: _opt(trackBorderColor, this.trackBorderColor),
    crossAxisMargin: _optDouble(crossAxisMargin, this.crossAxisMargin),
    mainAxisMargin: _optDouble(mainAxisMargin, this.mainAxisMargin),
    minThumbLength: _optDouble(minThumbLength, this.minThumbLength),
    interactive: _opt(interactive, this.interactive),
  );

  /// Linearly interpolates between two [MzScrollbarStyle] values [a] and [b]
  /// at fraction [t], matching [ScrollbarThemeData.lerp].
  ///
  /// Returns [a] when `identical(a, b)` or `t == 0`, and [b] when `t == 1`.
  /// Non-negative extents, [radius] (clamped to [Radius.zero]), and colors
  /// interpolate continuously; [thumbVisibility], [trackVisibility], and
  /// [interactive] switch at `t < 0.5`.
  static MzScrollbarStyle? lerp(
    MzScrollbarStyle? a,
    MzScrollbarStyle? b,
    double t,
  ) {
    if (identical(a, b) || t == 0) return a;
    if (t == 1) return b;
    double? lerpNonNeg(double? x, double? y, double t) =>
        lerpDouble(x, y, t)?.clamp(0.0, double.infinity);
    WidgetStateProperty<Color?>? lerpColor(
      WidgetStateProperty<Color?>? x,
      WidgetStateProperty<Color?>? y,
    ) => WidgetStateProperty.lerp<Color?>(x, y, t, Color.lerp);
    return MzScrollbarStyle(
      thumbVisibility: t < 0.5 ? a?.thumbVisibility : b?.thumbVisibility,
      thickness: WidgetStateProperty.lerp<double?>(
        a?.thickness,
        b?.thickness,
        t,
        lerpNonNeg,
      ),
      trackVisibility: t < 0.5 ? a?.trackVisibility : b?.trackVisibility,
      radius: Radius.lerp(a?.radius, b?.radius, t)?.clamp(minimum: Radius.zero),
      thumbColor: lerpColor(a?.thumbColor, b?.thumbColor),
      trackColor: lerpColor(a?.trackColor, b?.trackColor),
      trackBorderColor: lerpColor(a?.trackBorderColor, b?.trackBorderColor),
      crossAxisMargin: lerpNonNeg(a?.crossAxisMargin, b?.crossAxisMargin, t),
      mainAxisMargin: lerpNonNeg(a?.mainAxisMargin, b?.mainAxisMargin, t),
      minThumbLength: lerpNonNeg(a?.minThumbLength, b?.minThumbLength, t),
      interactive: t < 0.5 ? a?.interactive : b?.interactive,
    );
  }

  /// Returns a new [MzScrollbarStyle] with the non-null fields of [other]
  /// layered over this style.
  ///
  /// Returns `this` when [other] is `null`.
  MzScrollbarStyle merge(MzScrollbarStyle? other) => other == null
      ? this
      : MzScrollbarStyle(
          thumbVisibility: other.thumbVisibility ?? thumbVisibility,
          thickness: other.thickness ?? thickness,
          trackVisibility: other.trackVisibility ?? trackVisibility,
          radius: other.radius ?? radius,
          thumbColor: other.thumbColor ?? thumbColor,
          trackColor: other.trackColor ?? trackColor,
          trackBorderColor: other.trackBorderColor ?? trackBorderColor,
          crossAxisMargin: other.crossAxisMargin ?? crossAxisMargin,
          mainAxisMargin: other.mainAxisMargin ?? mainAxisMargin,
          minThumbLength: other.minThumbLength ?? minThumbLength,
          interactive: other.interactive ?? interactive,
        );

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    for (final (n, v) in [
      ('thumbVisibility', thumbVisibility),
      ('thickness', thickness),
      ('trackVisibility', trackVisibility),
      ('thumbColor', thumbColor),
      ('trackColor', trackColor),
      ('trackBorderColor', trackBorderColor),
      ('radius', radius),
      ('interactive', interactive),
    ]) {
      properties.add(DiagnosticsProperty(n, v, defaultValue: null));
    }
    for (final (n, v) in [
      ('crossAxisMargin', crossAxisMargin),
      ('mainAxisMargin', mainAxisMargin),
      ('minThumbLength', minThumbLength),
    ]) {
      properties.add(DoubleProperty(n, v));
    }
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MzScrollbarStyle &&
          other.thumbVisibility == thumbVisibility &&
          other.thickness == thickness &&
          other.trackVisibility == trackVisibility &&
          other.radius == radius &&
          other.thumbColor == thumbColor &&
          other.trackColor == trackColor &&
          other.trackBorderColor == trackBorderColor &&
          other.crossAxisMargin == crossAxisMargin &&
          other.mainAxisMargin == mainAxisMargin &&
          other.minThumbLength == minThumbLength &&
          other.interactive == interactive;

  @override
  int get hashCode => Object.hash(
    thumbVisibility,
    thickness,
    trackVisibility,
    radius,
    thumbColor,
    trackColor,
    trackBorderColor,
    crossAxisMargin,
    mainAxisMargin,
    minThumbLength,
    interactive,
  );
}

// ============================================================================
// The bars: Flutter's scrollbar over a table's positions
// ============================================================================

/// Builds a scrollbar for [controller] around [child] along [axis] using
/// [bars], delegating to [MzTableScrollbars.builder],
/// [MzTableSlots.scrollbarBuilder], or a token-styled [RawScrollbar].
@internal
Widget mzTableScrollbar({
  required ScrollController controller,
  required MzTableScrollbars bars,
  required Axis axis,
  required Widget child,
  EdgeInsets? padding,
}) {
  bool hears(ScrollNotification notification) =>
      notification.depth == 0 && notification.metrics.axis == axis;
  return Builder(
    builder: (context) {
      final style = bars.style;
      final build =
          bars.builder ?? MzTableSlots.maybeOf(context)?.scrollbarBuilder;
      if (build != null) {
        return build(
          context,
          MzScrollbarDetails(
            controller: controller,
            axis: axis,
            notificationPredicate: hears,
            style: style,
            thickness: bars.thickness,
            thumbVisibility: bars.thumbVisibility,
            trackVisibility: bars.trackVisibility,
            padding: padding,
            child: child,
          ),
        );
      }
      T? res<T>(WidgetStateProperty<T?>? p) => p?.resolve(const {});
      final colors = MzTableTokens.of(context).colors;
      final light = colors.surface.computeLuminance() > 0.5;
      final ink = colors.onSurface;
      final thumb = bars.thumbVisibility ?? res(style?.thumbVisibility);
      return RawScrollbar(
        controller: controller,
        thumbVisibility: thumb,
        trackVisibility: thumb == false
            ? null
            : bars.trackVisibility ?? res(style?.trackVisibility),
        thickness: bars.thickness ?? res(style?.thickness) ?? 8,
        radius: style?.radius ?? const Radius.circular(8),
        thumbColor:
            res(style?.thumbColor) ?? ink.withValues(alpha: light ? 0.1 : 0.3),
        trackColor:
            res(style?.trackColor) ??
            ink.withValues(alpha: light ? 0.03 : 0.05),
        trackBorderColor:
            res(style?.trackBorderColor) ??
            ink.withValues(alpha: light ? 0.1 : 0.25),
        crossAxisMargin: style?.crossAxisMargin ?? 2,
        mainAxisMargin: style?.mainAxisMargin ?? 0,
        minThumbLength: style?.minThumbLength ?? 48,
        interactive: style?.interactive,
        padding: padding,
        scrollbarOrientation: axis == Axis.horizontal
            ? ScrollbarOrientation.bottom
            : null,
        notificationPredicate: hears,
        child: child,
      );
    },
  );
}

/// Returns whether the ambient [ScrollConfiguration] targets a desktop
/// platform where tables display scrollbars by default.
@internal
bool mzIsDesktopScrollPlatform(BuildContext context) =>
    switch (ScrollConfiguration.of(context).getPlatform(context)) {
      TargetPlatform.linux ||
      TargetPlatform.macOS ||
      TargetPlatform.windows => true,
      _ => false,
    };

/// Computes the cross-axis extent of a dedicated scrollbar strip for [bars],
/// returning [MzTableScrollbars.gutterExtent] when set or room for a hovered
/// thumb and its margins otherwise.
@internal
double mzScrollbarStripExtent(MzTableScrollbars? bars) {
  if (bars?.gutterExtent case final extent?) return extent;
  final style = bars?.style;
  final track =
      bars?.trackVisibility ??
      style?.trackVisibility?.resolve(const {WidgetState.hovered}) ??
      false;
  final thumb =
      bars?.thickness ??
      style?.thickness?.resolve(const {WidgetState.hovered}) ??
      (track ? 12.0 : 8.0);
  return thumb + 2 * (style?.crossAxisMargin ?? 2);
}

typedef _StripState = ({
  MzColumnPlan plan,
  MzTableThemeData theme,
  MzTableHorizontalOffsets horizontal,
  Map<MzTableScrollRegion, ScrollController> controllers,
  List<GlobalKey> barKeys,
  bool rtl,
  bool visible,
  MzScrollbarPlacement placement,
});

/// Layout-time channel connecting an [MzSliverTable] to its enclosing
/// [MzTableScrollbarHost].
@internal
final class MzScrollbarHostSlot extends ChangeNotifier {
  _StripState? _state;
  int _version = 0;
  Listenable? _preview;

  /// Monotonically increasing revision bumped whenever published state or a
  /// drag preview changes.
  int get version => _version;

  void _bump() {
    _version++;
    notifyListeners();
  }

  /// Publishes the sliver's current scrollbar state; no-op when unchanged.
  void publish({
    required MzColumnPlan plan,
    required MzTableThemeData theme,
    required MzTableHorizontalOffsets horizontal,
    required Map<MzTableScrollRegion, ScrollController> controllers,
    required List<GlobalKey> barKeys,
    required bool rtl,
    required bool visible,
    required MzScrollbarPlacement horizontalPlacement,
  }) {
    final next = (
      plan: plan,
      theme: theme,
      horizontal: horizontal,
      controllers: controllers,
      barKeys: barKeys,
      rtl: rtl,
      visible: visible,
      placement: horizontalPlacement,
    );
    if (next == _state) return;
    if (!identical(plan.preview, _preview)) {
      _preview?.removeListener(_bump);
      _preview = plan.preview?..addListener(_bump);
    }
    _state = next;
    _bump();
  }

  @override
  void dispose() {
    _preview?.removeListener(_bump);
    _preview = null;
    super.dispose();
  }
}

/// Provides the enclosing [MzTableScrollbarHost]'s [slot], shared
/// [inlineStrip], and horizontal strip ownership to descendant slivers.
@internal
class MzScrollbarHostScope extends InheritedWidget {
  /// Creates an [MzScrollbarHostScope] exposing host scrollbar channels to
  /// [child].
  const MzScrollbarHostScope({
    required this.slot,
    required this.inlineStrip,
    required this.handlesHorizontal,
    required this.hitsScrollbarAt,
    required super.child,
    super.key,
  });

  /// The live layout-time channel publishing sliver scrollbar metrics.
  final MzScrollbarHostSlot slot;

  /// The hosted horizontal scrollbar strip mounted inline when placement is
  /// [MzScrollbarPlacement.inside].
  final Widget inlineStrip;

  /// Whether the enclosing host positions the horizontal strip outside the
  /// sliver's inline flow.
  final bool handlesHorizontal;

  /// Callback returning whether a global pointer offset hits an active hosted
  /// scrollbar.
  final bool Function(Offset globalPosition) hitsScrollbarAt;

  /// Returns the closest [MzScrollbarHostScope] above [context], or `null`.
  static MzScrollbarHostScope? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<MzScrollbarHostScope>();

  @override
  bool updateShouldNotify(MzScrollbarHostScope oldWidget) => false;
}

/// Strip holding a table's horizontal scrollbars for the body and any
/// overflowing pinned scroll areas.
@internal
class MzTableScrollbarStrip extends StatelessWidget {
  /// Creates an inline [MzTableScrollbarStrip] backed by [controllers] and
  /// [barKeys].
  const MzTableScrollbarStrip({
    required Map<MzTableScrollRegion, ScrollController> this.controllers,
    required List<GlobalKey> this.barKeys,
    super.key,
  }) : slot = null;

  /// Creates a hosted [MzTableScrollbarStrip] driven by [slot].
  const MzTableScrollbarStrip.hosted({
    required MzScrollbarHostSlot this.slot,
    super.key,
  }) : controllers = null,
       barKeys = null;

  /// The region scroll controllers in inline mode, or `null` in hosted mode.
  final Map<MzTableScrollRegion, ScrollController>? controllers;

  /// The notification context keys per region in inline mode, or `null` in
  /// hosted mode.
  final List<GlobalKey>? barKeys;

  /// The host slot supplying live table state in hosted mode, or `null` in
  /// inline mode.
  final MzScrollbarHostSlot? slot;

  @override
  Widget build(BuildContext context) {
    if (slot case final hostSlot?) {
      return _MzStripBuilder(
        slot: hostSlot,
        builder: (context, info) => _layout(info.$1, hostSlot._state),
      );
    }
    final scope = MzTableScope.of(context);
    final inline = (
      plan: scope.plan,
      theme: scope.theme,
      horizontal: scope.horizontal,
      controllers: controllers!,
      barKeys: barKeys!,
      rtl:
          (scope.textDirection ?? Directionality.of(context)) ==
          TextDirection.rtl,
      visible: true,
      placement: MzScrollbarPlacement.inside,
    );
    final strip = _MzStripBuilder(
      inline: inline,
      builder: (context, info) => _layout(info.$1, inline),
    );
    return switch (scope.plan.preview) {
      final preview? => ListenableBuilder(
        listenable: preview,
        builder: (_, _) => strip,
      ),
      null => strip,
    };
  }

  Widget _layout(BoxConstraints constraints, _StripState? s) {
    final w = constraints.maxWidth;
    if (s == null ||
        !s.visible ||
        s.controllers.isEmpty ||
        !w.isFinite ||
        w <= 0) {
      return const SizedBox(width: double.infinity);
    }
    final sol = s.plan.solve(w);
    if (!_overflows(sol, s.controllers)) {
      return const SizedBox(width: double.infinity);
    }
    final bars = s.theme.scrollbars;
    final extent = mzScrollbarStripExtent(bars);
    if (constraints.hasBoundedHeight && constraints.maxHeight < extent) {
      return SizedBox(width: w, height: 0);
    }
    final whole = bars?.horizontalSpan == MzScrollbarSpan.table;
    final (lead, trail) = whole
        ? (0.0, 0.0)
        : (sol.leadingPinnedWidth, sol.trailingPinnedWidth);
    final bodyPad = lead + trail < w
        ? EdgeInsets.only(
            left: s.rtl ? trail : lead,
            right: s.rtl ? lead : trail,
          )
        : EdgeInsets.zero;
    final dec = s.placement != .overlay ? _gutterDecorationOf(bars) : null;
    return Padding(
      padding: EdgeInsets.only(
        top: s.placement == .outside ? (bars?.gutterSpacing ?? 0) : 0,
      ),
      child: DecoratedBox(
        decoration: dec ?? const BoxDecoration(),
        child: SizedBox(
          height: extent,
          width: w,
          child: Stack(
            children: [
              for (final MapEntry(key: r, value: c) in s.controllers.entries)
                if (r == .body || !whole)
                  _bar(
                    c,
                    s.barKeys[r.index],
                    switch (r) {
                      .body => (0, w),
                      .leading => (
                        sol.leadingScrollAreaStart,
                        sol.leadingScrollAreaWidth,
                      ),
                      .trailing => (
                        sol.trailingScrollAreaStart,
                        sol.trailingScrollAreaWidth,
                      ),
                    },
                    w,
                    s.rtl,
                    bars: bars,
                    padding: r == .body ? bodyPad : null,
                  ),
            ],
          ),
        ),
      ),
    );
  }

  static bool _overflows(
    MzColumnSolution s,
    Map<MzTableScrollRegion, ScrollController> c,
  ) =>
      (c.containsKey(MzTableScrollRegion.body) &&
          s.leadingPinnedWidth + s.bodyContentWidth + s.trailingPinnedWidth >
              s.viewportWidth + kMzEdgeTolerance) ||
      s.leadingScrollAreaContentWidth >
          s.leadingScrollAreaWidth + kMzEdgeTolerance ||
      s.trailingScrollAreaContentWidth >
          s.trailingScrollAreaWidth + kMzEdgeTolerance;

  Widget _bar(
    ScrollController controller,
    GlobalKey key,
    (double, double) span,
    double width,
    bool rtl, {
    required MzTableScrollbars? bars,
    EdgeInsets? padding,
  }) {
    final (start, extent) = span;
    final end = start + extent;
    return Positioned(
      left: rtl ? width - end : start,
      right: rtl ? start : width - end,
      top: 0,
      bottom: 0,
      child: mzTableScrollbar(
        controller: controller,
        bars: bars ?? const MzTableScrollbars(),
        axis: .horizontal,
        padding: padding,
        child: SizedBox.expand(key: key),
      ),
    );
  }
}

// Layout builder for MzTableScrollbarStrip supporting intrinsics, dry layout,
// and direct painting of gutter lines and pinned edges.
class _MzStripBuilder extends AbstractLayoutBuilder<(BoxConstraints, int)> {
  const _MzStripBuilder({required this.builder, this.slot, this.inline});

  @override
  final Widget Function(BuildContext context, (BoxConstraints, int) layoutInfo)
  builder;

  final MzScrollbarHostSlot? slot;
  final _StripState? inline;

  @override
  bool updateShouldRebuild(_MzStripBuilder oldWidget) => slot == null;

  @override
  _RenderMzStrip createRenderObject(BuildContext context) =>
      _RenderMzStrip(this);

  @override
  void updateRenderObject(BuildContext context, _RenderMzStrip renderObject) =>
      renderObject.update(this);
}

class _RenderMzStrip extends RenderBox
    with
        RenderObjectWithChildMixin<RenderBox>,
        RenderObjectWithLayoutCallbackMixin,
        RenderAbstractLayoutBuilderMixin<(BoxConstraints, int), RenderBox>
    implements GestureArenaMember {
  _RenderMzStrip(this._w);

  _MzStripBuilder _w;
  MzColumnSolution? _solution;
  MzPinEdgePainter? _edges;
  MzTableHorizontalOffsets? _listenedHorizontal;
  int? _pendingPointer;
  MzTableScrollRegion? _pendingRegion;
  double _pendingLocalX = 0;

  _StripState? get _state => _w.slot?._state ?? _w.inline;

  bool _paintsGutterLines(_StripState s) =>
      s.placement == MzScrollbarPlacement.inside &&
      (s.theme.scrollbars?.gutterLines ?? true);

  @override
  (BoxConstraints, int) get layoutInfo => (constraints, _w.slot?.version ?? 0);

  void _listen(MzTableHorizontalOffsets h, {required bool add}) {
    for (final o in [h.body, ?h.leading, ?h.trailing]) {
      add ? o.addListener(markNeedsPaint) : o.removeListener(markNeedsPaint);
    }
  }

  void _syncHorizontalListeners() {
    final s = _state;
    final want = attached && s != null && _paintsGutterLines(s)
        ? s.horizontal
        : null;
    if (want == _listenedHorizontal) return;
    if (_listenedHorizontal case final old?) _listen(old, add: false);
    _listenedHorizontal = want;
    if (want != null) _listen(want, add: true);
  }

  void _onSlotChanged() {
    _syncHorizontalListeners();
    markNeedsLayout();
  }

  void update(_MzStripBuilder next) {
    final old = _w;
    if (attached && !identical(old.slot, next.slot)) {
      old.slot?.removeListener(_onSlotChanged);
      next.slot?.addListener(_onSlotChanged);
    }
    _w = next;
    _syncHorizontalListeners();
    if (next.slot == null && next.inline != old.inline) markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _w.slot?.addListener(_onSlotChanged);
    _syncHorizontalListeners();
  }

  @override
  void detach() {
    _pendingPointer = null;
    _pendingRegion = null;
    _w.slot?.removeListener(_onSlotChanged);
    if (_listenedHorizontal case final old?) {
      _listen(old, add: false);
      _listenedHorizontal = null;
    }
    super.detach();
  }

  MzColumnSolution? _solveIfOverflows(double width) {
    final s = _state;
    if (s == null || !s.visible || !width.isFinite) return null;
    final solved = s.plan.solve(width);
    return MzTableScrollbarStrip._overflows(solved, s.controllers)
        ? solved
        : null;
  }

  double _heightAt(double width) {
    if (_solveIfOverflows(width) == null) return 0;
    final s = _state!;
    final bars = s.theme.scrollbars;
    return mzScrollbarStripExtent(bars) +
        (s.placement == .outside ? (bars?.gutterSpacing ?? 0) : 0);
  }

  @override
  double computeMinIntrinsicWidth(double height) => 0;

  @override
  double computeMaxIntrinsicWidth(double height) => 0;

  @override
  double computeMinIntrinsicHeight(double width) => _heightAt(width);

  @override
  double computeMaxIntrinsicHeight(double width) => _heightAt(width);

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.constrain(
    Size(constraints.maxWidth, _heightAt(constraints.maxWidth)),
  );

  @override
  void performLayout() {
    final next = _solveIfOverflows(constraints.maxWidth);
    if (!identical(next, _solution)) {
      _solution = next;
      markNeedsPaint();
    }
    runLayoutCallback();
    if (child case final child?) {
      child.layout(constraints, parentUsesSize: true);
      size = constraints.constrain(child.size);
    } else {
      size = constraints.biggest;
    }
  }

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) =>
      child?.getDistanceToActualBaseline(baseline) ??
      super.computeDistanceToActualBaseline(baseline);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      child?.hitTest(result, position: position) ?? false;

  (RenderCustomPaint, ScrollbarPainter)? _findPainterForKey(GlobalKey key) {
    for (
      var node = key.currentContext?.findRenderObject()?.parent;
      node != null && !identical(node, this);
      node = node.parent
    ) {
      if (node is RenderCustomPaint &&
          node.attached &&
          node.hasSize &&
          node.foregroundPainter is ScrollbarPainter) {
        return (node, node.foregroundPainter! as ScrollbarPainter);
      }
    }
    return null;
  }

  static ScrollPosition? _scrollablePosition(ScrollController? controller) {
    if (controller == null ||
        !controller.hasClients ||
        controller.positions.length != 1) {
      return null;
    }
    final p = controller.position;
    if (!p.hasPixels ||
        !p.hasViewportDimension ||
        !p.hasContentDimensions ||
        p.maxScrollExtent <= p.minScrollExtent ||
        !p.physics.shouldAcceptUserOffset(p)) {
      return null;
    }
    return p;
  }

  // Intercepts primary taps on horizontal scrollbar tracks before
  // RawScrollbar's track-tap recognizer runs because MzTableScrollContext
  // positions have no horizontal Scrollable ancestor.
  @override
  void handleEvent(PointerEvent event, BoxHitTestEntry entry) {
    if (event is! PointerDownEvent || event.buttons != kPrimaryButton) return;
    final s = _state;
    if (s == null || s.theme.scrollbars?.style?.interactive == false) return;
    const regions = [
      MzTableScrollRegion.trailing,
      MzTableScrollRegion.leading,
      MzTableScrollRegion.body,
    ];
    for (final region in regions) {
      if (_scrollablePosition(s.controllers[region]) == null) continue;
      final found = _findPainterForKey(s.barKeys[region.index]);
      if (found == null) continue;
      final (paintBox, painter) = found;
      final local = paintBox.globalToLocal(event.position);
      if (painter.hitTestInteractive(local, event.kind) &&
          !painter.hitTestOnlyThumbInteractive(local, event.kind)) {
        _pendingPointer = event.pointer;
        _pendingRegion = region;
        _pendingLocalX = local.dx;
        GestureBinding.instance.gestureArena
            .add(event.pointer, this)
            .resolve(GestureDisposition.accepted);
        return;
      }
    }
  }

  @override
  void acceptGesture(int pointer) {
    if (pointer != _pendingPointer) return;
    final region = _pendingRegion;
    _pendingPointer = null;
    _pendingRegion = null;
    final s = _state;
    if (s == null || region == null) return;
    final position = _scrollablePosition(s.controllers[region]);
    final found = _findPainterForKey(s.barKeys[region.index]);
    if (position == null || found == null) return;
    final (paintBox, painter) = found;
    final pad = painter.padding.resolve(
      painter.textDirection ?? TextDirection.ltr,
    );
    final mainMargin = painter.mainAxisMargin;
    final trackStart = pad.left + mainMargin;
    final trackEnd = paintBox.size.width - pad.right - mainMargin;
    final trackExtent = math.max<double>(0, trackEnd - trackStart);
    final minExtent = position.minScrollExtent;
    final maxExtent = position.maxScrollExtent;
    final range = maxExtent - minExtent;
    if (range <= 0 || trackExtent <= 0) return;
    final totalContent = range + position.viewportDimension;
    final fraction = totalContent > 0
        ? (position.viewportDimension / totalContent).clamp(0.0, 1.0)
        : 1.0;
    final minThumb = math.min(painter.minLength, trackExtent);
    final thumbExtent = (trackExtent * fraction).clamp(minThumb, trackExtent);
    final scrollableTrack = math.max<double>(0, trackExtent - thumbExtent);
    final scrolled = ((position.pixels - minExtent) / range).clamp(0.0, 1.0);
    final reversed = axisDirectionIsReversed(position.axisDirection);
    final thumbStart = reversed
        ? trackEnd - scrolled * scrollableTrack - thumbExtent
        : trackStart + scrolled * scrollableTrack;
    final thumbCenter = thumbStart + thumbExtent / 2;
    final forward = reversed
        ? _pendingLocalX < thumbCenter
        : _pendingLocalX > thumbCenter;
    final delta = math.min(position.viewportDimension, trackExtent) * 0.8;
    final target = (position.pixels + (forward ? delta : -delta)).clamp(
      minExtent,
      maxExtent,
    );
    if (target != position.pixels) {
      unawaited(
        position.animateTo(
          target,
          duration: const Duration(milliseconds: 100),
          curve: Curves.easeInOut,
        ),
      );
    }
  }

  @override
  void rejectGesture(int pointer) {
    if (pointer == _pendingPointer) {
      _pendingPointer = null;
      _pendingRegion = null;
    }
  }

  @override
  void dispose() {
    _edges = null;
    super.dispose();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final s = _state;
    final sol = _solution;
    final rect = offset & size;
    if (child case final c?) context.paintChild(c, offset);
    if (s == null ||
        sol == null ||
        size.height <= 0 ||
        !_paintsGutterLines(s)) {
      _edges = null;
      return;
    }
    final border = s.theme.border;
    final top = border?.row ?? border?.footer ?? border?.header;
    if (top != null && top.style != BorderStyle.none && top.width > 0) {
      final y = rect.top + top.width / 2;
      context.canvas.drawLine(
        Offset(rect.left, y),
        Offset(rect.right, y),
        top.toPaint(),
      );
    }
    if (!sol.hasAnyPinning) {
      _edges = null;
      return;
    }
    final h = s.horizontal;
    (_edges ??= MzPinEdgePainter()).paint(
      () => context.canvas,
      rect,
      sol,
      shadow: s.theme.pinTheme.shadow ?? const MzPinShadow(),
      line: border?.pinned,
      rtl: s.rtl,
      body: mzPixelsOf(h.body),
      leading: mzPixelsOf(h.leading),
      trailing: mzPixelsOf(h.trailing),
    );
  }
}

/// [ScrollBehavior] that delegates to [parent] while building table-styled
/// scrollbars along [axis] on every platform.
@internal
class MzTableScrollBehavior extends ScrollBehavior {
  /// Creates an [MzTableScrollBehavior] wrapping [parent] with [bars] along
  /// [axis].
  const MzTableScrollBehavior(
    this.parent,
    this.bars, {
    this.axis = Axis.vertical,
    this.top = 0,
    this.padding,
    this.scrollbar = true,
  });

  /// The ambient [ScrollBehavior] delegated to for physics, overscroll, and
  /// non-table scrollbars.
  final ScrollBehavior parent;

  /// The table scrollbar configuration applied along [axis], or `null`.
  final MzTableScrollbars? bars;

  /// The scroll axis handled by this behavior.
  final Axis axis;

  /// The top track inset used when [padding] is `null`.
  final double top;

  /// Explicit scrollbar track padding, or `null` to derive from [MediaQuery]
  /// padding with [top].
  final EdgeInsets? padding;

  /// Scrollbar mode: `true` builds the table's bar, `false` suppresses bars,
  /// and `null` delegates to [parent].
  final bool? scrollbar;

  @override
  Widget buildScrollbar(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    if (scrollbar == false) return child;
    if (scrollbar == null) {
      return parent.buildScrollbar(context, child, details);
    }
    final bars = this.bars;
    final controller = details.controller;
    if (bars == null ||
        (axis == Axis.vertical && !bars.vertical) ||
        controller == null ||
        axisDirectionToAxis(details.direction) != axis) {
      return child;
    }
    return mzTableScrollbar(
      controller: controller,
      bars: bars,
      axis: axis,
      padding: padding ?? MediaQuery.paddingOf(context).copyWith(top: top),
      child: child,
    );
  }

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) => parent.buildOverscrollIndicator(context, child, details);

  @override
  Set<PointerDeviceKind> get dragDevices => parent.dragDevices;

  @override
  Set<LogicalKeyboardKey> get pointerAxisModifiers =>
      parent.pointerAxisModifiers;

  @override
  MultitouchDragStrategy getMultitouchDragStrategy(BuildContext context) =>
      parent.getMultitouchDragStrategy(context);

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      parent.getScrollPhysics(context);

  @override
  TargetPlatform getPlatform(BuildContext context) =>
      parent.getPlatform(context);

  @override
  GestureVelocityTrackerBuilder velocityTrackerBuilder(BuildContext context) =>
      parent.velocityTrackerBuilder(context);

  @override
  ScrollViewKeyboardDismissBehavior getKeyboardDismissBehavior(
    BuildContext context,
  ) => parent.getKeyboardDismissBehavior(context);

  @override
  bool shouldNotify(covariant ScrollBehavior oldDelegate) =>
      oldDelegate is! MzTableScrollBehavior ||
      parent.runtimeType != oldDelegate.parent.runtimeType ||
      parent.shouldNotify(oldDelegate.parent) ||
      (bars, axis, top, padding, scrollbar) !=
          (
            oldDelegate.bars,
            oldDelegate.axis,
            oldDelegate.top,
            oldDelegate.padding,
            oldDelegate.scrollbar,
          );
}

/// Hosts an [MzTable]'s scrollbars across [MzScrollbarPlacement.overlay],
/// [MzScrollbarPlacement.inside], and [MzScrollbarPlacement.outside], as well
/// as [MzScrollbarSpan.body] vertical alignment before trailing pinned
/// columns.
@internal
class MzTableScrollbarHost extends StatefulWidget {
  /// Creates an [MzTableScrollbarHost] wrapping the table's scroll view and
  /// surface.
  const MzTableScrollbarHost({
    required this.theme,
    required this.rowsBehavior,
    required this.customScrollBehavior,
    required this.verticalController,
    required this.primary,
    required this.topInset,
    required this.bottomInset,
    required this.hasTrailingPin,
    required this.hasScrollArea,
    required this.shrinkWrap,
    required this.surfaceBuilder,
    required this.scrollViewBuilder,
    this.headerInset = 0,
    this.autoHeader = false,
    super.key,
  });

  final MzTableThemeData theme;
  final ScrollBehavior rowsBehavior;
  final ScrollBehavior? customScrollBehavior;
  final ScrollController? verticalController;
  final bool? primary;
  final double topInset;
  final double headerInset;
  final double bottomInset;
  final bool autoHeader;
  final bool hasTrailingPin;
  final bool hasScrollArea;
  final bool shrinkWrap;
  final Widget Function(Widget child) surfaceBuilder;
  final Widget Function({
    ScrollController? controller,
    bool? primary,
    ScrollBehavior? behavior,
  })
  scrollViewBuilder;

  @override
  State<MzTableScrollbarHost> createState() => _MzTableScrollbarHostState();
}

class _MzTableScrollbarHostState extends State<MzTableScrollbarHost> {
  final _slot = MzScrollbarHostSlot();
  final GlobalKey _stripKey = GlobalKey();
  final GlobalKey _scrollViewKey = GlobalKey();
  final GlobalKey _vBarKey = GlobalKey();
  final GlobalKey _vScrollbarKey = GlobalKey();
  late final Widget _stripWidget = MzTableScrollbarStrip.hosted(
    key: _stripKey,
    slot: _slot,
  );
  late final Widget _hostedStrip = RepaintBoundary(
    child: _MzStripViewport(child: _stripWidget),
  );
  ScrollController? _fallbackVertical;
  bool _vOverflows = false;
  double _vViewportHeight = 0;
  double? _liveHeaderHeight;
  bool? _liveTrailingPin;

  @override
  void didUpdateWidget(MzTableScrollbarHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.autoHeader) _liveHeaderHeight = null;
    if (!widget.hasTrailingPin) _liveTrailingPin = null;
  }

  bool _readLiveMetrics() {
    if (!widget.autoHeader && !widget.hasTrailingPin) return false;
    final ro = _scrollViewKey.currentContext?.findRenderObject();
    if (ro is! RenderBox || !ro.attached || !ro.hasSize) return false;
    var changed = false;
    if (widget.autoHeader) {
      RenderMzTableNode? node;
      void find(RenderObject c) => node != null
          ? null
          : c is RenderMzTableNode
          ? node = c
          : c.visitChildren(find);
      find(ro);
      final h = node?.headerMetrics()?.height;
      if (h != null &&
          (_liveHeaderHeight == null || (h - _liveHeaderHeight!).abs() > 0.5)) {
        _liveHeaderHeight = h;
        changed = true;
      }
    }
    if (widget.hasTrailingPin && _slot._state != null) {
      final live =
          _slot._state!.plan.solve(ro.size.width).trailingPinnedWidth > 0;
      if (live != _liveTrailingPin) {
        _liveTrailingPin = live;
        changed = true;
      }
    }
    return changed;
  }

  bool _vInStack = false;
  double _vPadTop = 0;
  double _vPadBottom = 0;
  bool _rtl = false;

  bool _hitsScrollbarAt(Offset globalPosition) {
    if (_stripKey.currentContext?.findRenderObject() case final RenderBox strip
        when strip.attached &&
            strip.hasSize &&
            !strip.size.isEmpty &&
            strip.paintBounds.contains(strip.globalToLocal(globalPosition))) {
      return true;
    }
    if (_vInStack && _vOverflows) {
      if (_vScrollbarKey.currentContext?.findRenderObject()
          case final RenderBox bar when bar.attached && bar.hasSize) {
        final local = bar.globalToLocal(globalPosition);
        if (bar.paintBounds.contains(local) &&
            local.dy >= _vPadTop &&
            local.dy <= bar.size.height - _vPadBottom) {
          final hitW = math.max(
            mzScrollbarStripExtent(widget.theme.scrollbars),
            16,
          );
          if (bar.size.width <= hitW ||
              (_rtl ? local.dx <= hitW : local.dx >= bar.size.width - hitW)) {
            return true;
          }
        }
      }
    }
    return false;
  }

  @override
  void dispose() {
    _slot.dispose();
    _fallbackVertical?.dispose();
    super.dispose();
  }

  double get _effectiveTop => widget.autoHeader && _liveHeaderHeight != null
      ? math.max(0, widget.topInset - widget.headerInset + _liveHeaderHeight!)
      : widget.topInset;

  bool _onScrollNotification(Notification n) {
    final m = switch (n) {
      ScrollNotification(:final depth, :final metrics) ||
      ScrollMetricsNotification(
        :final depth,
        :final metrics,
      ) when depth == 0 && metrics.axis == Axis.vertical => metrics,
      _ => null,
    };
    if (m != null) {
      final overflows =
          m.maxScrollExtent > m.minScrollExtent + kMzEdgeTolerance;
      final h = m.viewportDimension;
      final probe =
          n is ScrollMetricsNotification ||
          (widget.autoHeader && _liveHeaderHeight == null) ||
          (widget.hasTrailingPin && _liveTrailingPin == null);
      final live = probe && _readLiveMetrics();
      if (overflows != _vOverflows || h != _vViewportHeight || live) {
        final bars = widget.theme.scrollbars;
        final nonOverlay = (bars?.verticalPlacement ?? .overlay) != .overlay;
        final insets = _effectiveTop + widget.bottomInset;
        final clamp =
            (bars?.verticalClearsPinnedRows ?? true) &&
            (insets > h || (_vViewportHeight > 0 && insets > _vViewportHeight));
        final rebuild =
            live ||
            (overflows != _vOverflows && nonOverlay) ||
            (h != _vViewportHeight &&
                (clamp || (nonOverlay && widget.shrinkWrap)));
        _vOverflows = overflows;
        _vViewportHeight = h;
        if (rebuild) setState(() {});
      }
      if (_vBarKey.currentContext case final t? when t.mounted) n.dispatch(t);
    }
    return false;
  }

  (ScrollController, bool?) _resolveVertical(BuildContext context) {
    if (widget.verticalController case final c?) return (c, widget.primary);
    final inherit =
        widget.primary ??
        PrimaryScrollController.shouldInherit(context, Axis.vertical);
    if (inherit) {
      if (PrimaryScrollController.maybeOf(context) case final primary?) {
        return (primary, widget.primary);
      }
    }
    return (_fallbackVertical ??= ScrollController(), false);
  }

  Widget _verticalBar(
    ScrollController controller,
    MzTableScrollbars bars,
    EdgeInsets padding, {
    required bool inside,
    required bool active,
    required bool rtl,
    bool opaqueFallback = false,
    double topLine = 0,
    double bottomLine = 0,
  }) {
    final decoration = active
        ? _gutterDecorationOf(
            bars,
            fallbackColor: opaqueFallback
                ? widget.theme.opaqueFill(MzTableTokens.of(context))
                : null,
          )
        : null;
    final border = active && inside && bars.gutterLines
        ? widget.theme.border
        : null;
    // Keep DecoratedBox, CustomPaint and NotificationListener keyed so
    // RawScrollbar keeps its synced metrics across live transitions.
    return DecoratedBox(
      decoration: decoration ?? const BoxDecoration(),
      child: CustomPaint(
        painter: border != null
            ? _MzGutterPainter(border, topLine, bottomLine, rtl: rtl)
            : null,
        child: NotificationListener<Notification>(
          key: _vScrollbarKey,
          onNotification: (n) =>
              n is ScrollNotification || n is ScrollMetricsNotification,
          child: mzTableScrollbar(
            controller: controller,
            bars: bars,
            axis: Axis.vertical,
            padding: padding,
            child: KeyedSubtree(key: _vBarKey, child: const SizedBox.expand()),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bars = widget.theme.scrollbars;
    final hPlace = bars?.horizontalPlacement ?? .overlay;
    final vPlace = bars?.verticalPlacement ?? .overlay;
    final vBody = bars?.verticalSpan == .body;
    final effectiveTop = _effectiveTop;
    final clears = bars?.verticalClearsPinnedRows ?? true;
    final (vTop, vBottom) = clears
        ? (effectiveTop, widget.bottomInset)
        : (0.0, 0.0);
    final hEnabled =
        (bars?.horizontal ?? mzIsDesktopScrollPlatform(context)) &&
        (MzTableHorizontalScroll.maybePositionOf(context) == null ||
            widget.hasScrollArea);
    final showOverlayH = hEnabled && hPlace == .overlay;
    final showOutsideH = hEnabled && hPlace == .outside;
    final vEnabled = bars?.vertical ?? false;
    final vInsideBody =
        vEnabled &&
        vPlace == .inside &&
        vBody &&
        widget.hasTrailingPin &&
        (_liveTrailingPin ?? true);
    final vInsideEdge = vEnabled && vPlace == .inside && !vInsideBody;
    final vOutside = vEnabled && vPlace == .outside;
    final vInStack = vEnabled && (vPlace == .overlay || vInsideBody);

    var vScrollController = widget.verticalController;
    var effectivePrimary = widget.primary;
    ScrollController? vController;
    if (vEnabled) {
      final (resolved, primary) = _resolveVertical(context);
      vController = resolved;
      effectivePrimary = primary;
      if (widget.verticalController == null &&
          identical(resolved, _fallbackVertical)) {
        vScrollController = resolved;
      }
      if (resolved.hasClients &&
          resolved.positions.length == 1 &&
          resolved.position.hasContentDimensions) {
        final pos = resolved.position;
        _vOverflows =
            pos.maxScrollExtent > pos.minScrollExtent + kMzEdgeTolerance;
        _vViewportHeight = pos.viewportDimension;
      }
    }

    Widget content = KeyedSubtree(
      key: _scrollViewKey,
      child: widget.scrollViewBuilder(
        controller: vScrollController,
        primary: effectivePrimary,
        behavior: bars == null
            ? widget.customScrollBehavior
            : MzTableScrollBehavior(
                widget.rowsBehavior,
                bars.copyWith(vertical: false),
              ),
      ),
    );
    if (vEnabled) {
      content = NotificationListener<Notification>(
        onNotification: _onScrollNotification,
        child: content,
      );
    }

    final gutterExtent = mzScrollbarStripExtent(bars);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final safeTop = _vViewportHeight > 0
        ? math.min(vTop, _vViewportHeight)
        : vTop;
    final vPadding = EdgeInsets.only(
      top: safeTop,
      bottom: _vViewportHeight > 0
          ? math.min(vBottom, math.max<double>(0, _vViewportHeight - safeTop))
          : vBottom,
    );

    if (showOverlayH || vInStack) {
      Widget? stackVertical;
      if (vInStack && vController != null) {
        final bar = _verticalBar(
          vController,
          bars!,
          vInsideBody ? EdgeInsets.zero : vPadding,
          inside: vInsideBody,
          active: vInsideBody && _vOverflows,
          opaqueFallback: vInsideBody,
          rtl: rtl,
        );
        stackVertical = Positioned.fill(
          child: vBody
              ? CustomSingleChildLayout(
                  delegate: _MzBodyVerticalDelegate(
                    _slot,
                    vInsideBody ? effectiveTop : vTop,
                    vInsideBody ? widget.bottomInset : vBottom,
                    gutterExtent,
                    insideGutter: vInsideBody,
                    clearsInlineStrip:
                        vInsideBody && hEnabled && hPlace == .inside,
                    overflows: _vOverflows,
                    rtl: rtl,
                  ),
                  child: bar,
                )
              : bar,
        );
      }
      final hBottom = (bars?.horizontalBeforeFooter ?? true)
          ? widget.bottomInset
          : 0.0;
      content = _MzOverlayStack(
        absorbOpaqueVertical: vInsideBody && _vOverflows,
        children: [
          content,
          ?stackVertical,
          if (showOverlayH)
            Positioned(
              left: 0,
              right: 0,
              top: effectiveTop,
              bottom: hBottom,
              child: Align(
                alignment: Alignment.bottomCenter,
                child: _hostedStrip,
              ),
            ),
        ],
      );
    }

    final vEdgeWidth = (vInsideEdge || vOutside) && _vOverflows
        ? gutterExtent
        : 0.0;
    final vOutsideGap = vOutside && _vOverflows ? bars!.gutterSpacing : 0.0;
    Widget edgeRow(Widget main, {required bool inside}) {
      final bar = _verticalBar(
        vController!,
        bars!,
        vPadding,
        inside: inside,
        active: _vOverflows,
        topLine: vTop,
        bottomLine: vBottom,
        rtl: rtl,
      );
      if (widget.shrinkWrap) {
        return _MzShrinkEdgeBar(
          barWidth: vEdgeWidth,
          gap: inside ? 0.0 : vOutsideGap,
          rtl: rtl,
          main: main,
          bar: bar,
        );
      }
      return CustomMultiChildLayout(
        delegate: _MzEdgeBarLayout(
          barWidth: vEdgeWidth,
          gap: inside ? 0.0 : vOutsideGap,
          rtl: rtl,
        ),
        children: [
          LayoutId(id: _MzHostSlot.main, child: main),
          LayoutId(id: _MzHostSlot.bar, child: bar),
        ],
      );
    }

    if (vInsideEdge) content = edgeRow(content, inside: true);
    var boxed = widget.surfaceBuilder(content);
    if (vOutside) boxed = edgeRow(boxed, inside: false);

    if (showOutsideH) {
      final corner = vEdgeWidth + vOutsideGap;
      if (widget.shrinkWrap) {
        boxed = _MzShrinkOutsideStrip(
          corner: corner,
          rtl: rtl,
          main: boxed,
          strip: _hostedStrip,
        );
      } else {
        boxed = CustomMultiChildLayout(
          delegate: _MzOutsideStripLayout(corner: corner, rtl: rtl),
          children: [
            LayoutId(id: _MzHostSlot.main, child: boxed),
            LayoutId(id: _MzHostSlot.bar, child: _hostedStrip),
          ],
        );
      }
    }

    _vInStack = vInStack;
    _vPadTop = vInsideBody ? 0 : vPadding.top;
    _vPadBottom = vInsideBody ? 0 : vPadding.bottom;
    _rtl = rtl;
    return MzScrollbarHostScope(
      slot: _slot,
      inlineStrip: _stripWidget,
      handlesHorizontal: hPlace != MzScrollbarPlacement.inside,
      hitsScrollbarAt: _hitsScrollbarAt,
      child: boxed,
    );
  }
}

// Positions a body-aligned vertical scrollbar before trailing pinned columns
// at layout time without creating a LayoutBuilder scope.
class _MzBodyVerticalDelegate extends SingleChildLayoutDelegate {
  _MzBodyVerticalDelegate(
    this.slot,
    this.topInset,
    this.bottomInset,
    this.gutterExtent, {
    required this.insideGutter,
    required this.clearsInlineStrip,
    required this.overflows,
    required this.rtl,
  }) : super(relayout: slot);

  final MzScrollbarHostSlot slot;
  final double topInset;
  final double bottomInset;
  final double gutterExtent;
  final bool insideGutter;
  final bool clearsInlineStrip;
  final bool overflows;
  final bool rtl;

  double _trailOf(double w) => slot._state != null && w.isFinite
      ? slot._state!.plan.solve(w).trailingPinnedWidth
      : 0.0;

  double _inlineStripExtent(double w) {
    if (!clearsInlineStrip || !w.isFinite) return 0;
    final s = slot._state;
    if (s == null || !s.visible) return 0;
    final sol = s.plan.solve(w);
    return MzTableScrollbarStrip._overflows(sol, s.controllers)
        ? gutterExtent
        : 0;
  }

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints c) => insideGutter
      ? BoxConstraints.tightFor(
          width: overflows ? gutterExtent : 0,
          height: math.max(
            0,
            c.maxHeight -
                topInset -
                bottomInset -
                _inlineStripExtent(c.maxWidth),
          ),
        )
      : BoxConstraints.tightFor(
          width: math.max(0, c.maxWidth - _trailOf(c.maxWidth)),
          height: c.maxHeight,
        );

  @override
  Offset getPositionForChild(Size s, Size child) {
    final trail = _trailOf(s.width);
    return insideGutter
        ? Offset(
            rtl ? trail : math.max(0, s.width - trail - child.width),
            topInset,
          )
        : Offset(rtl ? trail : 0, 0);
  }

  @override
  bool shouldRelayout(_MzBodyVerticalDelegate o) =>
      !identical(slot, o.slot) ||
      (
            topInset,
            bottomInset,
            insideGutter,
            clearsInlineStrip,
            overflows,
            gutterExtent,
            rtl,
          ) !=
          (
            o.topInset,
            o.bottomInset,
            o.insideGutter,
            o.clearsInlineStrip,
            o.overflows,
            o.gutterExtent,
            o.rtl,
          );
}

// Stack whose hit test visits every overlapping child (topmost first) so
// overlay scrollbars keep hover/drag priority while wheel signals reach the
// scroll view underneath, absorbing hits over opaque body-aligned gutters.
class _MzOverlayStack extends Stack {
  const _MzOverlayStack({
    required super.children,
    this.absorbOpaqueVertical = false,
  });

  final bool absorbOpaqueVertical;

  @override
  RenderStack createRenderObject(BuildContext context) => _RenderMzOverlayStack(
    textDirection: Directionality.maybeOf(context),
    absorbOpaqueVertical: absorbOpaqueVertical,
  );

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderMzOverlayStack renderObject,
  ) {
    super.updateRenderObject(context, renderObject);
    renderObject.absorbOpaqueVertical = absorbOpaqueVertical;
  }
}

class _RenderMzOverlayStack extends RenderStack {
  _RenderMzOverlayStack({
    super.textDirection,
    this.absorbOpaqueVertical = false,
  });

  bool absorbOpaqueVertical;

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    var hit = false;
    for (var child = lastChild; child != null;) {
      final pd = child.parentData! as StackParentData;
      final childHit = result.addWithPaintOffset(
        offset: pd.offset,
        position: position,
        hitTest: (r, p) => child!.hitTest(r, position: p),
      );
      if (childHit) hit = true;
      if (absorbOpaqueVertical && child is RenderCustomSingleChildLayoutBox) {
        if (child.child case final RenderBox gutter?
            when !gutter.size.isEmpty) {
          final local = position - pd.offset;
          final gutterPd = gutter.parentData! as BoxParentData;
          if ((gutterPd.offset & gutter.size).contains(local)) {
            if (!childHit) result.add(BoxHitTestEntry(this, position));
            return true;
          }
        }
      }
      child = pd.previousSibling;
    }
    return hit;
  }
}

// Increments ScrollNotification.depth above a hosted horizontal strip so
// sideways notifications leave MzTable at depth 1 while the strip's own
// RawScrollbar still observes depth 0.
class _MzStripViewport extends SingleChildRenderObjectWidget {
  const _MzStripViewport({required super.child});

  @override
  SingleChildRenderObjectElement createElement() =>
      _MzStripViewportElement(this);

  @override
  RenderProxyBox createRenderObject(BuildContext context) => RenderProxyBox();
}

class _MzStripViewportElement extends SingleChildRenderObjectElement
    with NotifiableElementMixin, ViewportElementMixin {
  _MzStripViewportElement(_MzStripViewport super.widget);
}

Decoration? _gutterDecorationOf(
  MzTableScrollbars? bars, {
  Color? fallbackColor,
}) =>
    bars?.gutterDecoration ??
    switch (bars?.gutterColor ?? fallbackColor) {
      final c? => BoxDecoration(color: c),
      null => null,
    };

class _MzGutterPainter extends CustomPainter {
  const _MzGutterPainter(
    this.border,
    this.topInset,
    this.bottomInset, {
    required this.rtl,
  });

  final MzTableBorder border;
  final double topInset;
  final double bottomInset;
  final bool rtl;

  static void _drawSide(Canvas canvas, BorderSide? s, Offset a, Offset b) {
    if (s != null && s.style != BorderStyle.none && s.width > 0) {
      canvas.drawLine(a, b, s.toPaint());
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    if (border.column ?? border.pinned ?? border.row case final v?) {
      final x = rtl ? size.width - v.width / 2 : v.width / 2;
      _drawSide(canvas, v, Offset(x, 0), Offset(x, size.height));
    }
    void hLine(BorderSide? s, double y) =>
        _drawSide(canvas, s, Offset(0, y), Offset(size.width, y));
    if (topInset > 0 && topInset <= size.height) {
      if (border.header ?? border.row case final h?) {
        hLine(h, topInset - h.width / 2);
      }
    }
    if (bottomInset > 0 && size.height - bottomInset >= topInset) {
      if (border.footer ?? border.row case final f?) {
        hLine(f, size.height - bottomInset + f.width / 2);
      }
    }
  }

  @override
  bool shouldRepaint(_MzGutterPainter o) =>
      (border, topInset, bottomInset, rtl) !=
      (o.border, o.topInset, o.bottomInset, o.rtl);
}

enum _MzHostSlot { main, bar }

final class _MzEdgeBarLayout extends MultiChildLayoutDelegate {
  _MzEdgeBarLayout({
    required this.barWidth,
    required this.gap,
    required this.rtl,
  });

  final double barWidth;
  final double gap;
  final bool rtl;

  @override
  void performLayout(Size size) {
    final needed = barWidth + gap;
    final fits = barWidth > 0 && size.width >= needed;
    final effBar = fits ? barWidth : 0.0;
    final effGap = fits ? gap : 0.0;
    final mainW = math.max<double>(0, size.width - effBar - effGap);
    layoutChild(
      _MzHostSlot.main,
      BoxConstraints.tightFor(width: mainW, height: size.height),
    );
    layoutChild(
      _MzHostSlot.bar,
      BoxConstraints.tightFor(width: effBar, height: size.height),
    );
    if (rtl) {
      positionChild(_MzHostSlot.bar, Offset.zero);
      positionChild(_MzHostSlot.main, Offset(effBar + effGap, 0));
    } else {
      positionChild(_MzHostSlot.main, Offset.zero);
      positionChild(_MzHostSlot.bar, Offset(mainW + effGap, 0));
    }
  }

  @override
  bool shouldRelayout(_MzEdgeBarLayout oldDelegate) =>
      barWidth != oldDelegate.barWidth ||
      gap != oldDelegate.gap ||
      rtl != oldDelegate.rtl;
}

final class _MzOutsideStripLayout extends MultiChildLayoutDelegate {
  _MzOutsideStripLayout({required this.corner, required this.rtl});

  final double corner;
  final bool rtl;

  @override
  void performLayout(Size size) {
    final effCorner = size.width >= corner ? corner : 0.0;
    final stripW = math.max<double>(0, size.width - effCorner);
    final barSize = layoutChild(
      _MzHostSlot.bar,
      BoxConstraints(
        minWidth: stripW,
        maxWidth: stripW,
        maxHeight: size.height,
      ),
    );
    final barH = barSize.height <= size.height ? barSize.height : 0.0;
    final mainH = math.max<double>(0, size.height - barH);
    layoutChild(
      _MzHostSlot.main,
      BoxConstraints.tightFor(width: size.width, height: mainH),
    );
    positionChild(_MzHostSlot.main, Offset.zero);
    positionChild(_MzHostSlot.bar, Offset(rtl ? effCorner : 0, mainH));
  }

  @override
  bool shouldRelayout(_MzOutsideStripLayout oldDelegate) =>
      corner != oldDelegate.corner || rtl != oldDelegate.rtl;
}

final class _MzShrinkEdgeBar extends MultiChildRenderObjectWidget {
  _MzShrinkEdgeBar({
    required this.barWidth,
    required this.gap,
    required this.rtl,
    required Widget main,
    required Widget bar,
  }) : super(children: [main, bar]);

  final double barWidth;
  final double gap;
  final bool rtl;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderMzShrinkEdgeBar(barWidth: barWidth, gap: gap, rtl: rtl);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderMzShrinkEdgeBar renderObject,
  ) => renderObject.update(barWidth: barWidth, gap: gap, rtl: rtl);
}

final class _MzShrinkEdgeParentData extends ContainerBoxParentData<RenderBox> {}

final class _RenderMzShrinkEdgeBar extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _MzShrinkEdgeParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _MzShrinkEdgeParentData> {
  _RenderMzShrinkEdgeBar({
    required this._barWidth,
    required this._gap,
    required this._rtl,
  });

  double _barWidth;
  double _gap;
  bool _rtl;

  void update({
    required double barWidth,
    required double gap,
    required bool rtl,
  }) {
    if (_barWidth == barWidth && _gap == gap && _rtl == rtl) return;
    _barWidth = barWidth;
    _gap = gap;
    _rtl = rtl;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _MzShrinkEdgeParentData) {
      child.parentData = _MzShrinkEdgeParentData();
    }
  }

  @override
  void performLayout() {
    final main = firstChild!;
    final bar = childAfter(main)!;
    final maxW = constraints.maxWidth;
    final needed = _barWidth + _gap;
    final fits = _barWidth > 0 && maxW >= needed;
    final effBar = fits ? _barWidth : 0.0;
    final effGap = fits ? _gap : 0.0;
    final mainW = math.max<double>(0, maxW - effBar - effGap);
    main.layout(
      BoxConstraints(
        minWidth: mainW,
        maxWidth: mainW,
        minHeight: constraints.minHeight,
        maxHeight: constraints.maxHeight,
      ),
      parentUsesSize: true,
    );
    final h = main.size.height;
    bar.layout(BoxConstraints.tightFor(width: effBar, height: fits ? h : 0));
    final mainData = main.parentData! as _MzShrinkEdgeParentData;
    final barData = bar.parentData! as _MzShrinkEdgeParentData;
    if (_rtl) {
      barData.offset = Offset.zero;
      mainData.offset = Offset(effBar + effGap, 0);
    } else {
      mainData.offset = Offset.zero;
      barData.offset = Offset(mainW + effGap, 0);
    }
    size = constraints.constrain(Size(maxW, h));
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);
}

final class _MzShrinkOutsideStrip extends MultiChildRenderObjectWidget {
  _MzShrinkOutsideStrip({
    required this.corner,
    required this.rtl,
    required Widget main,
    required Widget strip,
  }) : super(children: [main, strip]);

  final double corner;
  final bool rtl;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderMzShrinkOutsideStrip(corner: corner, rtl: rtl);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderMzShrinkOutsideStrip renderObject,
  ) => renderObject.update(corner: corner, rtl: rtl);
}

final class _RenderMzShrinkOutsideStrip extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _MzShrinkEdgeParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _MzShrinkEdgeParentData> {
  _RenderMzShrinkOutsideStrip({required this._corner, required this._rtl});

  double _corner;
  bool _rtl;

  void update({required double corner, required bool rtl}) {
    if (_corner == corner && _rtl == rtl) return;
    _corner = corner;
    _rtl = rtl;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _MzShrinkEdgeParentData) {
      child.parentData = _MzShrinkEdgeParentData();
    }
  }

  @override
  void performLayout() {
    final main = firstChild!;
    final strip = childAfter(main)!;
    final maxW = constraints.maxWidth;
    final effCorner = maxW >= _corner ? _corner : 0.0;
    final stripW = math.max<double>(0, maxW - effCorner);
    strip.layout(
      BoxConstraints(
        minWidth: stripW,
        maxWidth: stripW,
        maxHeight: constraints.maxHeight,
      ),
      parentUsesSize: true,
    );
    final stripH = strip.size.height <= constraints.maxHeight
        ? strip.size.height
        : 0.0;
    final maxMainH = constraints.hasBoundedHeight
        ? math.max<double>(0, constraints.maxHeight - stripH)
        : double.infinity;
    main.layout(
      BoxConstraints(minWidth: maxW, maxWidth: maxW, maxHeight: maxMainH),
      parentUsesSize: true,
    );
    final mainH = main.size.height;
    (main.parentData! as _MzShrinkEdgeParentData).offset = Offset.zero;
    (strip.parentData! as _MzShrinkEdgeParentData).offset = Offset(
      _rtl ? effCorner : 0,
      mainH,
    );
    size = constraints.constrain(Size(maxW, mainH + stripH));
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);
}
