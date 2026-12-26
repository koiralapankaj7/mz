/// @docImport 'package:mz_table/src/columns/mz_column_plan.dart';
/// @docImport 'package:mz_table/src/grouping/mz_table_grouping.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
/// @docImport 'package:mz_table/src/theme/mz_table_tokens.dart';
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_slivers/mz_slivers.dart' show MzSliverItemKind;
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/filtering/mz_table_filtering.dart';
import 'package:mz_table/src/footer/mz_table_footer.dart';
import 'package:mz_table/src/grouping/mz_table_grouping.dart';
import 'package:mz_table/src/header/mz_table_header.dart';
import 'package:mz_table/src/pinning/mz_pin_budget.dart';
import 'package:mz_table/src/pinning/mz_pin_shadow.dart';
import 'package:mz_table/src/rows/mz_table_delegate.dart';
import 'package:mz_table/src/table/mz_sliver_table.dart';
import 'package:mz_table/src/theme/mz_table_theme_data.dart';

const Object _unset = Object();
T? _opt<T>(Object? value, T? current) =>
    identical(value, _unset) ? current : value as T?;
double? _optDouble(Object? value, double? current) =>
    identical(value, _unset) ? current : (value as num?)?.toDouble();

// ============================================================================
// Pinning: pinned rows and columns, and how much room pinned columns take
// ============================================================================

/// Pinning placement of a column within an [MzTable] or [MzSliverTable],
/// configured on [MzColumn.pin].
///
/// Columns with [leading] or [trailing] remain fixed at the table's horizontal
/// edges, while [none] columns scroll with the body. [leadingWhenScrolledPast]
/// and [trailingWhenScrolledPast] columns scroll with the body until reaching
/// their edge, where they stick in display order. [leadingScrollArea] and
/// [trailingScrollArea] columns live in dedicated pinned regions capped by
/// [MzTablePinning.leadingExtent] and [MzTablePinning.trailingExtent] that
/// scroll horizontally on their own when their content overflows.
///
/// An [MzPinBudget] can automatically release plain pinned columns into the
/// scrolling body when viewport space is narrow.
enum MzColumnPin {
  /// Scrolls horizontally with the table body.
  ///
  /// This is the default placement.
  none,

  /// Remains pinned at the leading horizontal edge.
  leading,

  /// Remains pinned at the trailing horizontal edge.
  trailing,

  /// Scrolls with the body until reaching the leading edge, then sticks there
  /// in display order alongside other scrolled-past leading columns.
  leadingWhenScrolledPast,

  /// Scrolls with the body until reaching the trailing edge, then sticks there
  /// in display order alongside other scrolled-past trailing columns.
  trailingWhenScrolledPast,

  /// Pinned in the leading scroll area immediately after [leading] columns.
  ///
  /// Capped by [MzTablePinning.leadingExtent], scrolling independently when its
  /// columns exceed that cap. Without an extent cap, shows all of its columns
  /// like [leading].
  leadingScrollArea,

  /// Pinned in the trailing scroll area immediately before [trailing] columns.
  ///
  /// Capped by [MzTablePinning.trailingExtent], scrolling independently when
  /// its columns exceed that cap. Without an extent cap, shows all of its
  /// columns like [trailing].
  trailingScrollArea;

  /// The layout edge for this pin mode, mapping scroll-area pins to [leading]
  /// or [trailing] and preserving all other values.
  @internal
  MzColumnPin get placement => switch (this) {
    leadingScrollArea => leading,
    trailingScrollArea => trailing,
    _ => this,
  };

  /// Whether columns with this pin mode are laid out in the horizontally
  /// scrolling body ([none], [leadingWhenScrolledPast], or
  /// [trailingWhenScrolledPast]).
  @internal
  bool get isBodyLaid =>
      this == none ||
      this == leadingWhenScrolledPast ||
      this == trailingWhenScrolledPast;
}

/// Visual theme configuration for pinned and minimized columns in
/// [MzTableThemeData.pinTheme].
///
/// Null fields preserve the table's default appearance.
///
/// ```dart
/// const MzTableThemeData(
///   pinTheme: MzTablePinThemeData(
///     shadow: MzPinShadow(width: 8.0),
///     fill: Color(0x0A000000),
///   ),
/// )
/// ```
///
/// See also:
///
///  * [MzPinShadow], which configures the boundary shadow at [shadow].
///  * [MzTableThemeData.pinTheme], where this theme data is supplied.
@immutable
class MzTablePinThemeData with Diagnosticable {
  /// Creates an [MzTablePinThemeData] with optional visual overrides.
  const MzTablePinThemeData({this.shadow, this.fill, this.minimizedFill});

  /// The shadow painted along the inner edges of pinned column regions.
  ///
  /// Setting this to [MzPinShadow.none] disables boundary shadows. When `null`,
  /// falls back to the table theme's token-derived shadow.
  final MzPinShadow? shadow;

  /// The background tint painted behind pinned and scroll-area cells in item,
  /// custom, and loading rows (group rows keep their own styling).
  ///
  /// Layers above row decorations and below selection, hover, and cell content
  /// (for example, `MzTableColors.surfaceVariant` at partial alpha). When
  /// `null` (the default), no extra pinned tint is painted.
  final Color? fill;

  /// The solid background fill painted over a minimized column
  /// ([MzColumnAction.minimize]) from header to bottom, covering row stripes
  /// and lines behind the rotated column label.
  ///
  /// When `null` (the default), underlying row backgrounds remain visible.
  final Color? minimizedFill;

  /// Returns a copy of this theme with non-null fields from [other] layered on
  /// top.
  ///
  /// Returns `this` when [other] is `null`.
  MzTablePinThemeData merge(MzTablePinThemeData? other) {
    if (other == null) return this;
    return MzTablePinThemeData(
      shadow: other.shadow ?? shadow,
      fill: other.fill ?? fill,
      minimizedFill: other.minimizedFill ?? minimizedFill,
    );
  }

  /// Returns a copy of this [MzTablePinThemeData] with the given fields
  /// replaced.
  ///
  /// Pass `null` explicitly for any field to clear it; omit it to preserve the
  /// existing value.
  MzTablePinThemeData copyWith({
    Object? shadow = _unset,
    Object? fill = _unset,
    Object? minimizedFill = _unset,
  }) => MzTablePinThemeData(
    shadow: _opt(shadow, this.shadow),
    fill: _opt(fill, this.fill),
    minimizedFill: _opt(minimizedFill, this.minimizedFill),
  );

  /// Linearly interpolates between [a] and [b] at fraction [t].
  ///
  /// Returns [a] when [a] and [b] are identical or [t] is `0.0`, and [b] when
  /// [t] is `1.0`.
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

/// Vertical pinning behavior for an individual row in an [MzTable] or
/// [MzSliverTable], returned from [MzTablePinning.rowPin].
///
/// All constructors are `const` so [MzTablePinning.rowPin] callbacks can return
/// canonical values without allocation:
///
///  * [none] scrolls with the body (and can unpin an individual group header
///    even when [MzTableGrouping.pinned] is `true`).
///  * [MzRowPin.leading] sticks to the leading (top) edge when scrolled past.
///    Inside a group, it nests below its enclosing group row and pushes off
///    with that group; outside any group, it pins beneath the table header.
///    Rows at the same [level] replace each other, while rows at higher
///    [level] values stack below lower levels.
///    Count levels from 0 up: those of a row and of the groups around it add
///    up, one more for each of these groups, and the sum has to stay below
///    32,767.
///  * [MzRowPin.trailing] pins a section-closing row to the trailing (bottom)
///    edge while its enclosing group (or the table, when ungrouped) is visible.
///
/// ```dart
/// MzTablePinning(
///   rowPin: (index) => index == 0 ? const MzRowPin.leading() : null,
/// )
/// ```
///
/// See also:
///
///  * [MzTablePinning.rowPin], which evaluates per-row pinning.
///  * [MzTableGrouping.pinned], which pins group header rows by default.
@immutable
final class MzRowPin {
  const MzRowPin._(this._edge, this.level);

  /// Creates an [MzRowPin] that pins a row to the leading (top) edge when
  /// scrolled past.
  ///
  /// The [level] defaults to `0` and must be non-negative. Within the same
  /// enclosing group (or at top level when ungrouped), a row at a higher
  /// [level] stacks below a lower [level], while a later row at the same
  /// [level] replaces the earlier one.
  const MzRowPin.leading({this.level = 0})
    : assert(level >= 0, 'level must be >= 0'),
      _edge = .leading;

  /// Creates an [MzRowPin] that pins a row to the trailing (bottom) edge while
  /// its enclosing group (or the table when ungrouped) is in view.
  ///
  /// The [level] defaults to `0` and must be non-negative.
  const MzRowPin.trailing({this.level = 0})
    : assert(level >= 0, 'level must be >= 0'),
      _edge = .trailing;

  /// An [MzRowPin] that scrolls with the body and never pins.
  static const MzRowPin none = MzRowPin._(.none, 0);

  final _MzRowPinEdge _edge;

  /// The non-negative stacking depth within the row's enclosing group (or the
  /// table when ungrouped).
  ///
  /// Always `0` for [none].
  final int level;

  /// Whether this row pins to either the leading or trailing edge
  /// ([isLeading] or [isTrailing]).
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

/// The kinds that the slots of a table's rows have in the rows' sliver: what
/// each opens or closes there and whether it pins.
@internal
final class MzRowSlotKinds {
  /// Creates the kinds of the rows of a table from its [MzTableGrouping], or
  /// null when none is a group row, and its [MzTablePinning.rowPin].
  ///
  /// The rows before the first one given pin with the header and have no slot,
  /// so a group row among them opens no section.
  MzRowSlotKinds(this._rows, this._first, this._grouping, this._rowPin);

  final MzTableDelegate _rows;
  final int _first;
  final MzTableGrouping? _grouping;
  final MzRowPinBuilder? _rowPin;

  // One more than the deepest level of a pin: a group row that does not pin
  // takes it, as it replaces no pinned row of the group around it.
  late final int _belowPins = Iterable<int>.generate(_rows.rowCount).fold(
    0,
    (deepest, row) => math.max(deepest, (_rowPin!(row)?.level ?? 0) + 1),
  );

  // Whether a group row with [pin] pins.
  bool _pins(MzRowPin? pin) => pin?.isLeading ?? _grouping?.pinned ?? true;

  // The kind of the group row [group]: deeper by its pin level and by those of
  // the groups around it, which it pins below.
  MzSliverItemKind _headerOf(int group) {
    var at = _rows.rowKindAt(group).level + 1;
    for (int? g = group; _rowPin != null && g != null && g >= _first;) {
      final pin = _rowPin(g);
      at += _pins(pin) ? pin?.level ?? 0 : _belowPins;
      g = _rows.groupRowOf(g);
    }
    return .header(level: at, pinned: _pins(_rowPin?.call(group)));
  }

  /// The kind of the slots of a run of rows of one [kind], at a [level] one
  /// more than that of the group around them and 0 outside every group, where
  /// no row has a pin of its own.
  MzSliverItemKind ofRun(MzTableRowKind kind, int level) {
    final MzTableGrouping(:pinned, :pinFooters) = _grouping!;
    if (kind.isGroupFooter) {
      return .footer(level: kind.level + 1, pinned: pinned && pinFooters);
    }
    final at = (kind.isGroup ? kind.level : level) + 1;
    if (at > 2 || (kind.isGroup && !pinned)) {
      return kind.isGroup ? .header(level: at, pinned: pinned) : .itemAt(at);
    }
    if (kind.isGroup) {
      return at == 1 ? const .header(level: 1) : const .header(level: 2);
    }
    return at == 1 ? const .itemAt(1) : const .itemAt(2);
  }

  /// The kind of the slot of row [index], as the rows tell it.
  MzSliverItemKind of(int index) {
    final kind = _grouping == null
        ? MzTableRowKind.row
        : _rows.rowKindAt(index);
    final own = kind.isGroup ? _headerOf(index) : null;
    if (own != null && _rowPin == null) return own;
    final pin = own == null ? _rowPin?.call(index) : null;
    final pins = pin != null && pin.isPinned;
    if (_grouping == null && !pins) return .item;
    final grouped = _grouping != null;
    final group = grouped ? _rows.groupRowOf(index) : null;
    late final header = group != null && group >= _first && group < index
        ? _headerOf(group)
        : null;
    if (kind.isGroupFooter) {
      final all = _grouping!.pinned && _grouping.pinFooters;
      return .footer(
        level: header?.level ?? kind.level + 1,
        pinned: (pin?.isTrailing ?? all) && (header?.pinned ?? true),
      );
    }
    // Only a row that comes after another group closes what that opened: a
    // pinned row above in the same group stays pinned over this one.
    final before = grouped && index > _first ? _groupAfter(index - 1) : group;
    final returns = before != group;
    if (!pins && !returns) return own ?? .item;
    // The level of what is right in the row's group. Level 0 is the header's.
    final around = group == null ? 0 : _rows.rowKindAt(group).level + 1;
    final inside = (header?.level ?? around) + 1;
    // A row after a nested group ends that group and what pins in it: the
    // pinned rows of its own group that the nested one stacked under stay.
    var ended = inside;
    for (var left = returns ? before : null; left != null;) {
      final around = _rows.groupRowOf(left);
      if (around == group && left >= _first) ended = _headerOf(left).level!;
      left = around;
    }
    if (own == null && !pins) return .itemAt(ended);
    // Its level only stacks it: right in its group, it is in no nested one.
    final closes = returns ? ended : null;
    if (pin == null || pin.isLeading) {
      final level = own?.level ?? inside + pin!.level;
      final from = closes?.clamp(0, level);
      return .header(level: level, pinned: own?.pinned ?? true, closes: from);
    }
    // The row that ends a group is its footer. Another one pins for the table:
    // no header has its level, so it ends no pinned row above it.
    final ends =
        (header?.pinned ?? false) &&
        (index + 1 == _rows.rowCount || _rows.groupRowOf(index + 1) != group) &&
        (returns || !(_rowPin!(index - 1)?.isTrailing ?? false));
    if (ends) return .footer(level: inside - 1);
    return .footer(level: 32767, closes: closes);
  }

  // The group row of the innermost group open below row [index], or null.
  int? _groupAfter(int index) {
    final kind = _rows.rowKindAt(index);
    if (kind.isGroup) return index;
    final group = _rows.groupRowOf(index);
    if (!kind.isGroupFooter || group == null) return group;
    return _rows.groupRowOf(group);
  }
}

/// Signature for callbacks configured on [MzTablePinning.rowPin] that override
/// vertical pinning for delegate row [index].
///
/// Returning `null` preserves the table's default behavior for that row (group
/// headers follow [MzTableGrouping.pinned], group footers follow
/// [MzTableGrouping.pinFooters], and other rows scroll normally).
typedef MzRowPinBuilder = MzRowPin? Function(int index);

/// Configuration for pinned rows, pinned column budgets, pinned scroll areas,
/// minimized column widths, and interactive column pinning in an [MzTable] or
/// [MzSliverTable].
///
/// Individual columns declare their pin mode on [MzColumn.pin].
/// [leadingRowCount] and [trailingRowCount] pin fixed counts of rows at the top
/// and bottom of the delegate, while [rowPin] provides per-row sticky pinning.
/// The column header, its filter row and the leading rows pin together, as long
/// as they leave some of the viewport free for the other rows.
///
/// [budget] releases plain pinned columns into the scrolling body (or minimizes
/// them first) when the viewport narrows. [leadingExtent], [trailingExtent],
/// [fit], [leadingFit], and [trailingFit] configure independent pinned scroll
/// areas ([MzColumnPin.leadingScrollArea] and
/// [MzColumnPin.trailingScrollArea]). [minimizedExtent] sets the strip width of
/// minimized columns.
///
/// ```dart
/// MzTable.builder(
///   rowCount: orders.length,
///   columns: orderColumns,
///   pinning: const MzTablePinning(
///     leadingRowCount: 1,
///     budget: MzPinBudget(minBody: MzPinExtent.fraction(0.4)),
///   ),
/// )
/// ```
///
/// See also:
///
///  * [MzColumnPin], which sets each column's pin mode on [MzColumn.pin].
///  * [MzPinBudget], which constrains how wide pinned regions may grow.
///  * [MzTablePinThemeData], which styles pin shadows and background fills.
@immutable
class MzTablePinning with Diagnosticable {
  /// Creates an [MzTablePinning] configuration.
  ///
  /// [leadingRowCount] and [trailingRowCount] must be non-negative, and
  /// [minimizedExtent] must be positive and finite when non-null.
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

  /// The number of leading delegate rows pinned at the top beneath the header.
  ///
  /// Defaults to `0` and must be non-negative.
  final int leadingRowCount;

  /// The number of trailing delegate rows pinned at the bottom of the table.
  ///
  /// Defaults to `0` and must be non-negative.
  final int trailingRowCount;

  /// Callback providing a per-row [MzRowPin] override for any delegate row
  /// index.
  ///
  /// Returning `null` retains the table's default pinning for that row.
  /// Excluded from [operator ==] so a new closure does not rebuild the column
  /// plan; supplying a stable tear-off avoids re-scanning row kinds when row
  /// pins are unchanged.
  final MzRowPinBuilder? rowPin;

  /// Responsive width budget limiting how wide pinned regions may grow before
  /// columns are minimized or released into the scrolling body.
  ///
  /// When `null`, pinned columns are never automatically released.
  final MzPinBudget? budget;

  /// Default sizing mode for pinned scroll areas narrower than their extent
  /// cap.
  ///
  /// Defaults to [MzScrollAreaFit.content] when `null`. Overridden per side by
  /// [leadingFit] and [trailingFit].
  final MzScrollAreaFit? fit;

  /// Maximum width of the leading pinned scroll area
  /// ([MzColumnPin.leadingScrollArea]), or `null` for uncapped width.
  final MzPinExtent? leadingExtent;

  /// Maximum width of the trailing pinned scroll area
  /// ([MzColumnPin.trailingScrollArea]), or `null` for uncapped width.
  final MzPinExtent? trailingExtent;

  /// Sizing mode override for the leading pinned scroll area.
  ///
  /// Falls back to [fit] (then [MzScrollAreaFit.content]) when `null`.
  final MzScrollAreaFit? leadingFit;

  /// Sizing mode override for the trailing pinned scroll area.
  ///
  /// Falls back to [fit] (then [MzScrollAreaFit.content]) when `null`.
  final MzScrollAreaFit? trailingFit;

  /// Width in logical pixels of a minimized column strip
  /// ([MzColumnAction.minimize]).
  ///
  /// Must be positive and finite when non-null. Defaults to `44.0`
  /// ([MzColumnPlan.minimizedExtent]) when `null`.
  final double? minimizedExtent;

  /// Callback called when the user pins or unpins columns through the column
  /// menu or column panel.
  ///
  /// Never called for programmatic changes to [MzColumn.pin]. Applications
  /// update their column list via [MzColumnPinChange.applyTo]. When `null`,
  /// interactive pin actions are hidden. Excluded from [operator ==] so fresh
  /// closures do not trigger column-plan relayout.
  final ValueChanged<MzColumnPinChange>? onPinChanged;

  /// Returns a copy of this [MzTablePinning] with the given fields replaced.
  ///
  /// Pass `null` explicitly for nullable fields to clear them; omit them to
  /// preserve the existing values.
  MzTablePinning copyWith({
    int? leadingRowCount,
    int? trailingRowCount,
    Object? rowPin = _unset,
    Object? budget = _unset,
    Object? fit = _unset,
    Object? leadingExtent = _unset,
    Object? trailingExtent = _unset,
    Object? leadingFit = _unset,
    Object? trailingFit = _unset,
    Object? minimizedExtent = _unset,
    Object? onPinChanged = _unset,
  }) => MzTablePinning(
    leadingRowCount: leadingRowCount ?? this.leadingRowCount,
    trailingRowCount: trailingRowCount ?? this.trailingRowCount,
    rowPin: _opt(rowPin, this.rowPin),
    budget: _opt(budget, this.budget),
    fit: _opt(fit, this.fit),
    leadingExtent: _opt(leadingExtent, this.leadingExtent),
    trailingExtent: _opt(trailingExtent, this.trailingExtent),
    leadingFit: _opt(leadingFit, this.leadingFit),
    trailingFit: _opt(trailingFit, this.trailingFit),
    minimizedExtent: _optDouble(minimizedExtent, this.minimizedExtent),
    onPinChanged: _opt(onPinChanged, this.onPinChanged),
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

/// User request to update column pinning (and optionally leaf column order),
/// delivered to [MzTablePinning.onPinChanged].
///
/// Produced by column menu pin actions (such as "Pin up to here", which may
/// update multiple columns and supply [order] to move newly pinned columns) as
/// well as the column panel.
@immutable
class MzColumnPinChange {
  /// Creates an [MzColumnPinChange] with updated [pins] and optional leaf
  /// [order].
  const MzColumnPinChange(this.pins, {this.order});

  /// Map of changed column identifiers to their requested [MzColumnPin] values.
  final Map<Object, MzColumnPin> pins;

  /// Complete ordered list of leaf column identifiers when the change also
  /// reorders columns, or `null` when column order is unchanged.
  final List<Object>? order;

  /// An iterable of the column identifiers whose pin state changed.
  Iterable<Object> get columnIds => pins.keys;

  /// Returns a new column tree copied from [columns] with [pins] and optional
  /// [order] applied to matching leaf columns while preserving [MzColumnGroup]
  /// structure.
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

/// Computes the maximum declared [MzColumn.headerExtent] and column-group band
/// depth across visible leaves of [nodes], matching [MzColumnPlan.headerExtent]
/// and [MzColumnPlan.bandDepth] without allocating a full [MzColumnPlan].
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
    bool collapsedAncestor = false,
  }) {
    var anyShown = false;
    (MzColumn, int)? first;
    for (final node in list) {
      if (node case MzColumn(:final hidden, :final groupShow) when !hidden) {
        first ??= (node, level);
        if (!collapsedAncestor && mzGroupShows(groupShow, open: open)) {
          anyShown = true;
          record(node, level);
        }
      } else if (node case MzColumnGroup(
        :final children,
        :final collapsible,
        :final expanded,
      )) {
        final collapseSubtree =
            collapsedAncestor || (open == false && collapsible);
        final inner = walk(
          children,
          level + 1,
          open: open == false ? false : (collapsible ? expanded : open),
          collapsedAncestor: collapseSubtree,
        );
        first ??= inner.first;
        if (inner.anyShown) {
          anyShown = true;
        } else if (collapsible &&
            !collapsedAncestor &&
            (open ?? true) &&
            inner.first != null) {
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

/// Computes the total declared height of pinned rows at the top of a table.
///
/// Sums the header row (using [MzTableHeader.height], or [theme]'s header
/// height and scaled [headerExtent] at [scaler]), [bandDepth] column-group
/// bands, the pinned filter row of [filtering], and the first [leadingRows]
/// delegate rows. Auto-sized headers ([MzTableHeader.autoHeight]) contribute
/// their declared minimum height so scrollbars and
/// [MzSliverTable.foregroundBuilder] align consistently.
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

/// Computes the total declared height of pinned rows at the bottom of a table
/// (optional [footer] plus [trailingRows] delegate rows).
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
