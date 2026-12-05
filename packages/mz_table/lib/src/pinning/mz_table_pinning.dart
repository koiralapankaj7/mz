/// @docImport 'package:mz_table/src/columns/mz_column_plan.dart';
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/filtering/mz_table_filtering.dart';
import 'package:mz_table/src/footer/mz_table_footer.dart';
import 'package:mz_table/src/header/mz_table_header.dart';
import 'package:mz_table/src/pinning/mz_pin_budget.dart';
import 'package:mz_table/src/pinning/mz_pin_shadow.dart';
import 'package:mz_table/src/rows/mz_table_delegate.dart';
import 'package:mz_table/src/table/mz_sliver_table.dart';
import 'package:mz_table/src/theme/mz_table_theme_data.dart';

// ============================================================================
// Pinning: pinned rows and columns, and how much room pinned columns take
// ============================================================================

/// Where a column is pinned ([MzColumn.pin]): the one pin model of a
/// table's columns.
///
/// [leading] and [trailing] columns stay at the table's edges, as
/// `TableView`'s pinned columns do; [none] columns scroll sideways with
/// the body. The other kinds are pinned columns that also scroll: a
/// [leadingWhenScrolledPast] column scrolls with the body until it reaches
/// the leading edge, then stays pinned there (as a pinned `SliverAppBar`
/// does); a [leadingScrollArea] column is pinned in a pinned scroll area
/// after the [leading] columns, at most [MzTablePinning.leadingExtent]
/// wide, whose columns scroll sideways on their own when they do not fit.
///
/// A [MzPinBudget] releases pinned columns that do not fit a narrow
/// table, so they scroll with the body; a pin that depends on anything
/// else (the window's width, say) is the app's choice of [MzColumn.pin].
enum MzColumnPin {
  /// Scrolls with the body. The default.
  none,

  /// Pinned at the leading edge.
  leading,

  /// Pinned at the trailing edge.
  trailing,

  /// Scrolls with the body until its place reaches the leading edge, then
  /// stays pinned there; several stack at the edge in display order.
  leadingWhenScrolledPast,

  /// Mirror of [leadingWhenScrolledPast] at the trailing edge.
  trailingWhenScrolledPast,

  /// Pinned at the leading edge, after the [leading] columns, in the
  /// leading pinned scroll area: at most
  /// [MzTablePinning.leadingExtent] wide, its columns scroll
  /// sideways on their own when they do not fit. Without that limit the
  /// area shows all its columns, like [leading] columns.
  leadingScrollArea,

  /// Pinned at the trailing edge, before the [trailing] columns, in the
  /// trailing pinned scroll area (see [leadingScrollArea]).
  trailingScrollArea;

  /// Where the column lays out: a scroll area's columns at their edge
  /// ([leading] or [trailing]), every other kind as itself.
  @internal
  MzColumnPin get placement => switch (this) {
    leadingScrollArea => leading,
    trailingScrollArea => trailing,
    _ => this,
  };

  /// Whether the column lays out in the body (it scrolls with it): [none]
  /// and the kinds pinned once scrolled past.
  @internal
  bool get isBodyLaid =>
      this == none ||
      this == leadingWhenScrolledPast ||
      this == trailingWhenScrolledPast;
}

/// The looks of a table's pinned and minimized columns
/// ([MzTableThemeData.pinTheme]): the shadow at a pinned region's edge
/// and the fills under pinned and minimized cells. A null field keeps
/// the table's default.
@immutable
class MzTablePinThemeData with Diagnosticable {
  /// Pin looks; every one is optional.
  const MzTablePinThemeData({this.shadow, this.fill, this.minimizedFill});

  /// Shadow at the pinned sections' inner edges: when it shows
  /// ([MzPinShadow.visibility]), on which
  /// sides, its look, or a painter of its own; [MzPinShadow.none] turns
  /// it off.
  final MzPinShadow? shadow;

  /// Fill behind the cells of pinned and scroll area columns in item rows (and
  /// custom and loading rows; group rows keep their look), to set the
  /// fixed columns apart (a tint, for example
  /// `colors.surfaceVariant.withValues(alpha: 0.5)`). It goes over the row
  /// decoration and under selection, hover and the cells; null (the
  /// default) paints nothing extra.
  final Color? fill;

  /// Fill of a minimized column ([MzColumn.actions]) from its header
  /// down: one plain background over the row stripes and lines, with
  /// the column's label on its side. Null (the default) leaves the rows
  /// showing through.
  final Color? minimizedFill;

  /// This theme with the non-null fields of [other] on top.
  MzTablePinThemeData merge(MzTablePinThemeData? other) {
    if (other == null) return this;
    return MzTablePinThemeData(
      shadow: other.shadow ?? shadow,
      fill: other.fill ?? fill,
      minimizedFill: other.minimizedFill ?? minimizedFill,
    );
  }

  /// A copy with the given fields replaced.
  MzTablePinThemeData copyWith({
    MzPinShadow? shadow,
    Color? fill,
    Color? minimizedFill,
  }) => MzTablePinThemeData(
    shadow: shadow ?? this.shadow,
    fill: fill ?? this.fill,
    minimizedFill: minimizedFill ?? this.minimizedFill,
  );

  /// Interpolates between [a] and [b]; [a] at 0 and [b] at 1.
  // Flutter's lerp convention, like `DataTableThemeData.lerp`.
  // ignore: prefer_constructors_over_static_methods
  static MzTablePinThemeData lerp(
    MzTablePinThemeData a,
    MzTablePinThemeData b,
    double t,
  ) {
    if (identical(a, b) || t == 0) return a;
    if (t == 1) return b;
    return MzTablePinThemeData(
      shadow: MzPinShadow.lerp(a.shadow, b.shadow, t),
      fill: Color.lerp(a.fill, b.fill, t),
      minimizedFill: Color.lerp(a.minimizedFill, b.minimizedFill, t),
    );
  }

  Object get _fields => (shadow, fill, minimizedFill);

  @override
  bool operator ==(Object other) =>
      other is MzTablePinThemeData && other._fields == _fields;

  @override
  int get hashCode => _fields.hashCode;

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(DiagnosticsProperty('shadow', shadow, defaultValue: null))
      ..add(ColorProperty('fill', fill, defaultValue: null))
      ..add(ColorProperty('minimizedFill', minimizedFill, defaultValue: null));
  }
}

/// Where a row of an [MzSliverTable] or `MzTable` pins while the table
/// scrolls ([MzTablePinning.rowPin]).
///
/// Every value is canonical (`const`), so a [MzTablePinning.rowPin] callback
/// can return them without allocating.
///
/// - [none] scrolls with the body (can unpin an individual group row when
///   `MzTableGrouping.pinned` is true).
/// - [MzRowPin.leading] sticks to the leading (top) edge when scrolled past.
///   Inside a group, it nests under its enclosing group row and pushes off
///   with that group; outside any group (or without grouping), it pins under
///   the table header. Rows at the same [level] replace one another; rows at
///   increasing [level] (`0`, `1`, ...) stack together.
/// - [MzRowPin.trailing] pins a section-closing row to the trailing (bottom)
///   edge while its enclosing group (or the table, when outside any group) is
///   in view.
@immutable
final class MzRowPin {
  const MzRowPin._(this._edge, this.level);

  /// Pins to the leading (top) edge when scrolled past.
  ///
  /// Within the same enclosing group (or at top level when ungrouped), a row
  /// at a higher [level] stacks below a row at a lower [level], while a later
  /// row at the same [level] replaces the earlier one.
  const MzRowPin.leading({this.level = 0})
    : assert(level >= 0, 'level must be >= 0'),
      _edge = .leading;

  /// Pins to the trailing (bottom) edge while its enclosing group (or the
  /// table, when outside any group) is in view.
  const MzRowPin.trailing({this.level = 0})
    : assert(level >= 0, 'level must be >= 0'),
      _edge = .trailing;

  /// Scrolls with the body; never pins.
  static const MzRowPin none = MzRowPin._(.none, 0);

  final _MzRowPinEdge _edge;

  /// Stacking depth within the row's enclosing group (or the table when
  /// ungrouped). Zero for [none].
  final int level;

  /// Whether this row pins ([isLeading] or [isTrailing]).
  bool get isPinned => _edge != .none;

  /// Whether this row pins to the leading (top) edge.
  bool get isLeading => _edge == .leading;

  /// Whether this row pins to the trailing (bottom) edge.
  bool get isTrailing => _edge == .trailing;

  @override
  bool operator ==(Object other) =>
      other is MzRowPin && other._edge == _edge && other.level == level;

  @override
  int get hashCode => Object.hash(_edge, level);

  @override
  String toString() => switch (_edge) {
    .none => 'MzRowPin.none',
    .leading => 'MzRowPin.leading(level: $level)',
    .trailing => 'MzRowPin.trailing(level: $level)',
  };
}

enum _MzRowPinEdge { none, leading, trailing }

/// Decides how row [index] of an [MzSliverTable] or `MzTable` pins
/// ([MzTablePinning.rowPin]); returning null keeps the table's default for
/// that row (groups follow `MzTableGrouping.pinned`, group footers follow
/// `MzTableGrouping.pinFooters`, other rows scroll).
typedef MzRowPinBuilder = MzRowPin? Function(int index);

/// A table's pinned rows and how much of its width its pinned columns may
/// take (`MzSliverTable.pinning`).
///
/// A column is pinned by its own [MzColumn.pin] (the one pin model).
/// [leadingRowCount] and [trailingRowCount] keep the delegate's first and
/// last rows at its top and bottom, like `TableView`'s `pinnedRowCount`.
/// The table's column plan ([MzColumnPlan]) reads the other settings as
/// it solves the widths.
///
/// [budget] releases pinned columns (they scroll with the others) that do
/// not fit, so a narrow window never shows only pinned columns. Scroll
/// areas
/// ([MzColumnPin.leadingScrollArea] / [MzColumnPin.trailingScrollArea]
/// columns) are pinned areas at most [leadingExtent] / [trailingExtent]
/// wide whose columns scroll sideways on their own; [fit] sizes them.
/// [MzColumn.actions] columns shrink to strips [minimizedExtent] wide
/// (from the column menu, or [MzPinBudget.minimizeFirst]).
///
/// ```dart
/// MzTable.builder(
///   rowCount: orders.length,
///   columns: orderColumns,
///   // Each column's `pin:` pins it, MzColumnPin.leading say.
///   pinning: const MzTablePinning(
///     budget: MzPinBudget(minBody: MzPinExtent.fraction(0.4)),
///   ),
/// )
/// ```
///
/// Like `DataTable`'s settings, it is a value: a table given a new one
/// makes a new column plan.
@immutable
class MzTablePinning with Diagnosticable {
  /// Pinning settings; every one is optional.
  const MzTablePinning({
    this.leadingRowCount = 0,
    this.trailingRowCount = 0,
    this.rowPin,
    this.budget,
    this.fit,
    this.leadingExtent,
    this.trailingExtent,
    this.leadingFit,
    this.trailingFit,
    this.minimizedExtent,
    this.onPinChanged,
  }) : assert(leadingRowCount >= 0, 'leadingRowCount must be >= 0'),
       assert(trailingRowCount >= 0, 'trailingRowCount must be >= 0'),
       assert(
         minimizedExtent == null ||
             (minimizedExtent > 0 && minimizedExtent < double.infinity),
         'minimizedExtent must be finite and > 0',
       );

  /// How many of the delegate's first rows stay at the top, under the
  /// header.
  final int leadingRowCount;

  /// How many of the delegate's last rows stay at the bottom.
  final int trailingRowCount;

  /// Optional per-row pinning override ([MzRowPin]): pins any data, custom,
  /// or group row to the leading or trailing edge (or unpins an individual
  /// group row with [MzRowPin.none]). Returning null keeps the table's
  /// default for that row.
  ///
  /// Pass a stable tear-off when row pins do not change across builds to
  /// avoid re-scanning row kinds; left out of [operator ==] so a fresh
  /// closure never triggers a column-plan rebuild.
  final MzRowPinBuilder? rowPin;

  /// How wide the pinned regions may grow before pinned columns are
  /// released.
  final MzPinBudget? budget;

  /// How wide a scroll area narrower than its cap is
  /// (the default [MzScrollAreaFit.content]).
  final MzScrollAreaFit? fit;

  /// The cap of the leading scroll area.
  final MzPinExtent? leadingExtent;

  /// The cap of the trailing scroll area.
  final MzPinExtent? trailingExtent;

  /// [fit] for the leading scroll area only.
  final MzScrollAreaFit? leadingFit;

  /// [fit] for the trailing scroll area only.
  final MzScrollAreaFit? trailingFit;

  /// The width of a minimized column; 44 when null
  /// ([MzColumnPlan.minimizedExtent]).
  final double? minimizedExtent;

  /// Called when the user pins or unpins columns: the column menu's pin
  /// entries and the column panel's pin choice. A pin the app sets is not
  /// reported. The pins are the app's ([MzColumn.pin]): it keeps a change
  /// by passing columns with it ([MzColumnPinChange.applyTo]). Null shows
  /// no pin entries.
  ///
  /// Read when the user pins, so it is left out of [operator ==] (a new
  /// closure each build lays nothing out again).
  final ValueChanged<MzColumnPinChange>? onPinChanged;

  /// A copy with the given fields replaced.
  MzTablePinning copyWith({
    int? leadingRowCount,
    int? trailingRowCount,
    MzRowPinBuilder? rowPin,
    MzPinBudget? budget,
    MzScrollAreaFit? fit,
    MzPinExtent? leadingExtent,
    MzPinExtent? trailingExtent,
    MzScrollAreaFit? leadingFit,
    MzScrollAreaFit? trailingFit,
    double? minimizedExtent,
    ValueChanged<MzColumnPinChange>? onPinChanged,
  }) => MzTablePinning(
    leadingRowCount: leadingRowCount ?? this.leadingRowCount,
    trailingRowCount: trailingRowCount ?? this.trailingRowCount,
    rowPin: rowPin ?? this.rowPin,
    budget: budget ?? this.budget,
    fit: fit ?? this.fit,
    leadingExtent: leadingExtent ?? this.leadingExtent,
    trailingExtent: trailingExtent ?? this.trailingExtent,
    leadingFit: leadingFit ?? this.leadingFit,
    trailingFit: trailingFit ?? this.trailingFit,
    minimizedExtent: minimizedExtent ?? this.minimizedExtent,
    onPinChanged: onPinChanged ?? this.onPinChanged,
  );

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    final a = properties.add;
    void opt(String n, Object? v) =>
        a(DiagnosticsProperty(n, v, defaultValue: null));
    void en<T extends Enum>(String n, T? v) =>
        a(EnumProperty(n, v, defaultValue: null));
    a(IntProperty('leadingRowCount', leadingRowCount, defaultValue: 0));
    a(IntProperty('trailingRowCount', trailingRowCount, defaultValue: 0));
    a(ObjectFlagProperty<Function>.has('rowPin', rowPin));
    a(DoubleProperty('minimizedExtent', minimizedExtent, defaultValue: null));
    a(ObjectFlagProperty<Function>.has('onPinChanged', onPinChanged));
    opt('budget', budget);
    opt('leadingExtent', leadingExtent);
    opt('trailingExtent', trailingExtent);
    en('fit', fit);
    en('leadingFit', leadingFit);
    en('trailingFit', trailingFit);
  }

  Object get _fields => (
    leadingRowCount,
    trailingRowCount,
    budget,
    fit,
    leadingExtent,
    trailingExtent,
    leadingFit,
    trailingFit,
    minimizedExtent,
  );

  @override
  bool operator ==(Object other) =>
      other is MzTablePinning && other._fields == _fields;

  @override
  int get hashCode => _fields.hashCode;
}

/// The user pinned or unpinned columns ([MzTablePinning.onPinChanged]): the
/// column menu's pin entries ("Pin up to here" pins several, unpins others
/// and may move the newly pinned ones to the front, [order]) and the column
/// panel's pin choice.
@immutable
class MzColumnPinChange {
  /// Columns now pinned as [pins] says, by column id, in [order] when it
  /// is given.
  const MzColumnPinChange(this.pins, {this.order});

  /// The new pin of every column that changed, by column id.
  final Map<Object, MzColumnPin> pins;

  /// The ids of every leaf column in their new order, when the change
  /// moves columns; null when it moves none.
  final List<Object>? order;

  /// The ids of the columns that changed.
  Iterable<Object> get columnIds => pins.keys;

  /// [columns] with the new [pins] (and [order]): a pure function, as
  /// `TextEditingDelta.apply` is. Groups are kept.
  List<MzColumnNode> applyTo(List<MzColumnNode> columns) {
    final pinned = mzMapLeaves(columns, (c) {
      final pin = pins[c.id];
      return pin == null || pin == c.pin ? c : c.copyWith(pin: pin);
    });
    final order = this.order;
    return order == null ? pinned : mzOrderLeaves(pinned, order);
  }

  @override
  String toString() =>
      'MzColumnPinChange($pins${order == null ? '' : ', $order'})';
}

/// The largest declared [MzColumn.headerExtent] and column-group band depth
/// across the visible leaves of [nodes], matching `MzColumnPlan.headerExtent`
/// and `MzColumnPlan.bandDepth` without allocating a plan in the common flat
/// case.
@internal
({double headerExtent, int bandDepth}) mzHeaderMetricsOf(
  List<MzColumnNode> nodes,
) {
  var extent = 0.0;
  var depth = 0;
  void record(MzColumn c, int level) {
    if (level > depth) depth = level;
    if (c.headerExtent case final h? when h > extent) extent = h;
  }

  ({bool anyShown, (MzColumn, int)? first}) walk(
    List<MzColumnNode> list,
    int level, {
    bool? open,
  }) {
    var anyShown = false;
    (MzColumn, int)? first;
    for (final node in list) {
      if (node case MzColumn(:final hidden, :final groupShow) when !hidden) {
        first ??= (node, level);
        if (mzGroupShows(groupShow, open: open)) {
          anyShown = true;
          record(node, level);
        }
      } else if (node case MzColumnGroup(
        :final children,
        :final collapsible,
        :final expanded,
      )) {
        final inner = walk(
          children,
          level + 1,
          open: open == false ? false : (collapsible ? expanded : open),
        );
        first ??= inner.first;
        if (inner.anyShown) {
          anyShown = true;
        } else if (collapsible && (open ?? true) && inner.first != null) {
          anyShown = true;
          record(inner.first!.$1, inner.first!.$2);
        }
      }
    }
    return (anyShown: anyShown, first: first);
  }

  walk(nodes, 0);
  return (headerExtent: extent, bandDepth: depth);
}

/// The height of the rows at a table's top, from what they declare: the
/// header row ([MzTableHeader.height], else [theme]'s header height or
/// [headerExtent] at [scaler]), the [bandDepth] bands of column groups over
/// it, the filter row of [filtering] and the first [leadingRows] rows'
/// extents. [theme] is at the text scale ([mzTableThemeWithTextScale]). A
/// header or band whose cells set its height ([MzTableHeader.autoHeight])
/// counts at its declared least, as a `SliverFixedExtentList` counts its
/// items: the box form's vertical bar starts under it (O14), and the
/// foreground ([MzSliverTable.foregroundBuilder]) too.
@internal
double mzPinnedTopExtent({
  required MzTableHeader? header,
  required MzTableFiltering? filtering,
  required double headerExtent,
  required int bandDepth,
  required MzTableThemeData theme,
  required TextScaler scaler,
  required MzTableDelegate delegate,
  required int leadingRows,
  required double? itemExtent,
  required MzTableItemExtentBuilder? itemExtentBuilder,
}) {
  var top = 0.0;
  if (header != null) {
    top +=
        header.height ??
        (headerExtent == 0
            ? theme.headerHeight
            : math.max(theme.headerHeight, scaler.scale(headerExtent)));
    top += bandDepth * theme.bandHeight;
  }
  if (filtering != null && filtering.filterRow) {
    top += filtering.height ?? theme.filterRowHeight;
  }
  for (var i = 0; i < leadingRows; i++) {
    top += _rowExtent(theme, delegate, itemExtent, itemExtentBuilder, i);
  }
  return top;
}

/// The height of the rows pinned at a table's bottom (footer + trailing rows).
@internal
double mzPinnedBottomExtent({
  required MzTableFooter? footer,
  required MzTableThemeData theme,
  required MzTableDelegate delegate,
  required int trailingRows,
  required double? itemExtent,
  required MzTableItemExtentBuilder? itemExtentBuilder,
}) {
  if (footer == null && trailingRows == 0) return 0;
  var bottom = footer == null ? 0.0 : (footer.height ?? theme.footerHeight);
  final n = delegate.rowCount;
  for (var i = n - trailingRows; i < n; i++) {
    bottom += _rowExtent(theme, delegate, itemExtent, itemExtentBuilder, i);
  }
  return bottom;
}

double _rowExtent(
  MzTableThemeData theme,
  MzTableDelegate delegate,
  double? itemExtent,
  MzTableItemExtentBuilder? itemExtentBuilder,
  int i,
) =>
    itemExtent ??
    itemExtentBuilder?.call(i) ??
    (delegate.rowKindAt(i).isRow
        ? theme.rowHeight
        : theme.groupTheme?.height ?? theme.rowHeight);
