/// @docImport 'package:mz_table/src/columns/mz_column_resizing.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/columns/mz_column_plan.dart';
import 'package:mz_table/src/columns/mz_column_width_solve.dart';
import 'package:mz_table/src/pinning/mz_table_pinning.dart';

/// A horizontal width limit or target evaluated against a table's viewport
/// width.
///
/// Used by [MzPinBudget] (`maxLeading`, `maxTrailing`, `minBody`) and
/// [MzTablePinning] (`leadingExtent`, `trailingExtent`).
///
/// ```dart
/// const fixed = MzPinExtent.pixels(240.0);
/// const proportional = MzPinExtent.fraction(0.4);
/// ```
///
/// See also:
///
///  * [MzPinBudget], which constrains pinned region widths.
///  * [MzTablePinning], which caps pinned scroll area widths.
@immutable
sealed class MzPinExtent {
  /// Creates an [MzPinExtent] for const subclasses.
  const MzPinExtent();

  /// Creates an [MzPinExtent] of [value] logical pixels.
  ///
  /// The [value] must be greater than or equal to `0.0`.
  const factory MzPinExtent.pixels(double value) = _MzPinPixels;

  /// Creates an [MzPinExtent] representing a [value] fraction of the viewport
  /// width.
  ///
  /// The [value] must be within `[0.0, 1.0]`. Resolves to `0.0` when [value] is
  /// `0.0` or the viewport width is `double.nan`.
  const factory MzPinExtent.fraction(double value) = _MzPinFraction;

  /// Creates an [MzPinExtent] computed dynamically by [resolve] from the
  /// viewport width.
  ///
  /// Two extents created with [MzPinExtent.resolveWith] compare equal only when
  /// they hold the same [resolve] function reference.
  const factory MzPinExtent.resolveWith(
    double Function(double viewportWidth) resolve,
  ) = _MzPinComputed;

  /// Returns the resolved extent in logical pixels for a viewport of width
  /// [viewportWidth].
  double resolve(double viewportWidth);
}

final class _MzPinPixels extends MzPinExtent {
  const _MzPinPixels(this.value)
    : assert(value >= 0, 'MzPinExtent.pixels: value must be >= 0.');
  final double value;
  @override
  String toString() => 'MzPinExtent.pixels($value)';
  @override
  double resolve(double viewportWidth) => value;
  @override
  bool operator ==(Object other) =>
      other is _MzPinPixels && other.value == value;
  @override
  int get hashCode => Object.hash(_MzPinPixels, value);
}

final class _MzPinComputed extends MzPinExtent {
  const _MzPinComputed(this._resolve);
  final double Function(double viewportWidth) _resolve;
  @override
  String toString() => 'MzPinExtent.resolveWith($_resolve)';
  @override
  double resolve(double viewportWidth) => _resolve(viewportWidth);
  @override
  bool operator ==(Object other) =>
      other is _MzPinComputed && other._resolve == _resolve;
  @override
  int get hashCode => Object.hash(_MzPinComputed, _resolve);
}

final class _MzPinFraction extends MzPinExtent {
  const _MzPinFraction(this.value)
    : assert(
        value >= 0 && value <= 1,
        'MzPinExtent.fraction: value must be within [0, 1].',
      );
  final double value;
  @override
  String toString() => 'MzPinExtent.fraction($value)';
  @override
  double resolve(double viewportWidth) =>
      viewportWidth.isNaN || viewportWidth <= 0 || value == 0
      ? 0
      : value * viewportWidth;
  @override
  bool operator ==(Object other) =>
      other is _MzPinFraction && other.value == value;
  @override
  int get hashCode => Object.hash(_MzPinFraction, value);
}

/// Sizing behavior for a pinned scroll area when its columns are narrower than
/// its configured extent cap ([MzTablePinning.leadingExtent] or
/// [MzTablePinning.trailingExtent]).
enum MzScrollAreaFit {
  /// Shrinks the scroll area to fit its columns, up to its extent cap.
  ///
  /// This is the default behavior.
  content,

  /// Expands the scroll area to its finite extent cap, leaving trailing blank
  /// space if its columns are narrower.
  ///
  /// When the cap resolves to infinity, the region stays as wide as its
  /// columns. Columns exceeding the cap scroll horizontally within the area in
  /// either mode.
  extent,
}

/// Responsive width budget governing how wide pinned column regions may grow
/// before pinned columns are minimized or released into the scrolling body.
///
/// When leading pinned columns exceed [maxLeading] or trailing pinned columns
/// exceed [maxTrailing], plain pinned columns are released back into the
/// scrolling body—innermost first unless [order] specifies otherwise. When the
/// remaining body width drops below [minBody], columns are released from both
/// pinned regions according to [order] (trailing side first by default) until
/// the budget is satisfied.
///
/// With [keepOutermost] enabled (the default), the outermost pinned column on
/// each side always stays pinned even if it exceeds the budget on its own. With
/// [minimizeFirst] enabled, pinned columns permitting [MzColumnAction.minimize]
/// collapse into narrow strips before any column is released.
///
/// Scroll-area columns ([MzColumnPin.leadingScrollArea] and
/// [MzColumnPin.trailingScrollArea]) are never released: once plain pinned
/// columns have been released, an over-budget scroll area shrinks and scrolls
/// horizontally instead (shrinking the leading region first for [minBody]).
///
/// ```dart
/// MzTable.builder(
///   rowCount: rows.length,
///   columns: columns,
///   pinning: const MzTablePinning(
///     budget: MzPinBudget(minBody: MzPinExtent.fraction(0.4)),
///   ),
/// )
/// ```
///
/// See also:
///
///  * [MzTablePinning.budget], where this budget is attached to a table.
///  * [MzPinReleaseOrder], which controls the order in which columns are
///    released.
@immutable
class MzPinBudget with Diagnosticable {
  /// Creates an [MzPinBudget].
  ///
  /// Null limits do not constrain their respective regions. When non-null,
  /// [bodyFloor] must be non-negative and finite.
  const MzPinBudget({
    this.maxLeading,
    this.maxTrailing,
    this.minBody,
    this.order = const MzPinReleaseOrder.trailingFirst(),
    this.keepOutermost = true,
    this.minimizeFirst = false,
    this.collapsibleBody = false,
    this.bodyFloor,
  }) : assert(
         bodyFloor == null || (bodyFloor >= 0 && bodyFloor < double.infinity),
         'bodyFloor must be finite and >= 0',
       );

  /// The maximum width allowed for the leading pinned region, or `null` for no
  /// leading cap.
  final MzPinExtent? maxLeading;

  /// The maximum width allowed for the trailing pinned region, or `null` for no
  /// trailing cap.
  final MzPinExtent? maxTrailing;

  /// The minimum viewport width reserved for the horizontally scrolling body,
  /// or `null` for no minimum.
  final MzPinExtent? minBody;

  /// The order in which pinned columns are minimized or released when a budget
  /// limit is exceeded.
  ///
  /// Defaults to [MzPinReleaseOrder.trailingFirst]. Leading and trailing follow
  /// the table's reading direction.
  final MzPinReleaseOrder order;

  /// Whether the outermost plain pinned column on each side always remains
  /// pinned regardless of budget limits.
  ///
  /// Defaults to `true`. When `false`, every plain pinned column can be
  /// released.
  final bool keepOutermost;

  /// Whether pinned columns supporting [MzColumnAction.minimize] collapse into
  /// narrow strips (following [order]) before any column is released.
  ///
  /// Defaults to `false`. Minimized columns expand automatically once their
  /// full width fits again, and interactive resizes stop once no further
  /// columns past the resized column can be minimized.
  final bool minimizeFirst;

  /// Whether a chained column resize ([MzResizeBehavior.chain]) may grow a
  /// pinned region past [minBody], compressing the scrolling body down to a
  /// single collapsed strip that reopens to [minBody] when tapped.
  ///
  /// Defaults to `false`.
  final bool collapsibleBody;

  /// The reduced body width preserved below [minBody] after a chained resize
  /// under [collapsibleBody], or `null` when the body is not compressed.
  ///
  /// Must be non-negative and finite when non-null. Applications persist the
  /// [MzColumnResizeEnd.bodyFloor] reported by resize events and pass it back
  /// here.
  final double? bodyFloor;

  Object get _fields => (
    maxLeading,
    maxTrailing,
    minBody,
    order,
    keepOutermost,
    minimizeFirst,
    collapsibleBody,
    bodyFloor,
  );

  @override
  bool operator ==(Object other) =>
      other is MzPinBudget && other._fields == _fields;

  @override
  int get hashCode => _fields.hashCode;

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    final a = properties.add;
    const def = MzPinReleaseOrder.trailingFirst();
    a(DiagnosticsProperty('maxLeading', maxLeading, defaultValue: null));
    a(DiagnosticsProperty('maxTrailing', maxTrailing, defaultValue: null));
    a(DiagnosticsProperty('minBody', minBody, defaultValue: null));
    a(DiagnosticsProperty('order', order, defaultValue: def));
    a(
      FlagProperty(
        'keepOutermost',
        value: keepOutermost,
        ifFalse: 'releases outermost',
      ),
    );
    a(
      FlagProperty(
        'minimizeFirst',
        value: minimizeFirst,
        ifTrue: 'minimize first',
      ),
    );
    a(
      FlagProperty(
        'collapsibleBody',
        value: collapsibleBody,
        ifTrue: 'collapsible body',
      ),
    );
    a(DoubleProperty('bodyFloor', bodyFloor, defaultValue: null));
  }
}

/// Signature for callbacks passed to [MzPinReleaseOrder.custom] that pick the
/// next pinned column identifier for an [MzPinBudget] to release.
///
/// Receives the currently releasable column identifiers: [leading] in display
/// order (outermost first) and [trailing] in display order (innermost first),
/// with at least one list non-empty. Must return an identifier present in
/// either [leading] or [trailing]. When the budget constrains only one side,
/// the other list is empty.
typedef MzPinReleasePicker = Object Function(
  List<Object> leading,
  List<Object> trailing,
);

/// Strategy determining which pinned column an [MzPinBudget] minimizes or
/// releases next when pinned regions exceed their width budget.
///
/// Built-in directional strategies ([MzPinReleaseOrder.trailingFirst] and
/// [MzPinReleaseOrder.leadingFirst]) release each region's innermost column
/// (closest to the body) first so remaining pinned columns stay contiguous;
/// [MzPinReleaseOrder.priority] and [MzPinReleaseOrder.custom] can select any
/// releasable column.
///
/// ```dart
/// const order = MzPinReleaseOrder.priority(
///   ['notes', 'status'],
///   then: MzPinReleaseOrder.trailingFirst(),
/// );
/// ```
///
/// See also:
///
///  * [MzPinBudget.order], which applies this release order.
@immutable
sealed class MzPinReleaseOrder {
  /// Creates an [MzPinReleaseOrder] for const subclasses.
  const MzPinReleaseOrder();

  /// Creates an [MzPinReleaseOrder] that releases trailing pinned columns
  /// (innermost first) before leading pinned columns (innermost first).
  const factory MzPinReleaseOrder.trailingFirst() = _MzReleaseTrailingFirst;

  /// Creates an [MzPinReleaseOrder] that releases leading pinned columns
  /// (innermost first) before trailing pinned columns (innermost first).
  const factory MzPinReleaseOrder.leadingFirst() = _MzReleaseLeadingFirst;

  /// Creates an [MzPinReleaseOrder] that releases columns listed in [ids] in
  /// order before delegating remaining columns to [then] (defaulting to
  /// [MzPinReleaseOrder.trailingFirst]).
  const factory MzPinReleaseOrder.priority(
    List<Object> ids, {
    MzPinReleaseOrder then,
  }) = _MzReleasePriority;

  /// Creates an [MzPinReleaseOrder] backed by the custom [pick] callback.
  const factory MzPinReleaseOrder.custom(MzPinReleasePicker pick) =
      _MzReleaseCustom;

  /// Returns the identifier of the next column to release from [leading]
  /// (outermost first) and [trailing] (innermost first).
  ///
  /// At least one of [leading] or [trailing] must be non-empty.
  Object next(List<Object> leading, List<Object> trailing);
}

final class _MzReleaseTrailingFirst extends MzPinReleaseOrder {
  const _MzReleaseTrailingFirst();
  @override
  Object next(List<Object> leading, List<Object> trailing) =>
      trailing.isNotEmpty ? trailing.first : leading.last;
  @override
  bool operator ==(Object other) => other is _MzReleaseTrailingFirst;
  @override
  int get hashCode => (_MzReleaseTrailingFirst).hashCode;
  @override
  String toString() => 'MzPinReleaseOrder.trailingFirst()';
}

final class _MzReleaseLeadingFirst extends MzPinReleaseOrder {
  const _MzReleaseLeadingFirst();
  @override
  Object next(List<Object> leading, List<Object> trailing) =>
      leading.isNotEmpty ? leading.last : trailing.first;
  @override
  bool operator ==(Object other) => other is _MzReleaseLeadingFirst;
  @override
  int get hashCode => (_MzReleaseLeadingFirst).hashCode;
  @override
  String toString() => 'MzPinReleaseOrder.leadingFirst()';
}

final class _MzReleasePriority extends MzPinReleaseOrder {
  const _MzReleasePriority(
    this.ids, {
    this.then = const MzPinReleaseOrder.trailingFirst(),
  });
  final List<Object> ids;
  final MzPinReleaseOrder then;

  @override
  Object next(List<Object> leading, List<Object> trailing) {
    for (final id in ids) {
      if (leading.contains(id) || trailing.contains(id)) return id;
    }
    return then.next(leading, trailing);
  }

  @override
  bool operator ==(Object other) =>
      other is _MzReleasePriority &&
      listEquals(other.ids, ids) &&
      other.then == then;
  @override
  int get hashCode =>
      Object.hash(_MzReleasePriority, Object.hashAll(ids), then);
  @override
  String toString() => 'MzPinReleaseOrder.priority($ids, then: $then)';
}

final class _MzReleaseCustom extends MzPinReleaseOrder {
  const _MzReleaseCustom(this.pick);
  final MzPinReleasePicker pick;
  @override
  Object next(List<Object> leading, List<Object> trailing) =>
      pick(leading, trailing);
  @override
  bool operator ==(Object other) =>
      other is _MzReleaseCustom && other.pick == pick;
  @override
  int get hashCode => Object.hash(_MzReleaseCustom, pick);
  @override
  String toString() => 'MzPinReleaseOrder.custom($pick)';
}

/// Computes how many additional logical pixels pinned column [id] may grow
/// under [plan]'s [MzPinBudget.minimizeFirst] budget at [solution].
///
/// Accounts for remaining slack before the budget engages plus width reclaimed
/// by minimizing any non-minimized minimizable pinned columns further inward on
/// the same side. Returns `double.infinity` for body columns, non-finite
/// viewports, or budgets without [MzPinBudget.minimizeFirst].
@internal
double mzPinnedGrowthRoom(
  MzColumnPlan plan,
  MzColumnSolution solution,
  Object id,
) {
  final budget = plan.pinBudget;
  final pin = solution.pinById[id];
  final leading = pin == .leading;
  final width = solution.viewportWidth;
  if (budget == null ||
      !budget.minimizeFirst ||
      (!leading && pin != .trailing) ||
      !width.isFinite) {
    return double.infinity;
  }
  final pinned = solution.leadingPinnedWidth + solution.trailingPinnedWidth;
  var room = double.infinity;
  if (plan.minBodyOf(budget, width) case final minBody? when minBody.isFinite) {
    room = width - minBody - pinned;
  }
  if ((leading ? budget.maxLeading : budget.maxTrailing)?.resolve(width)
      case final max? when max.isFinite) {
    final sideW = leading
        ? solution.leadingPinnedWidth
        : solution.trailingPinnedWidth;
    room = math.min(room, max - sideW);
  }
  if (room == double.infinity) return room;
  final ids = leading ? solution.leadingIds : solution.trailingIds;
  final at = ids.indexOf(id);
  final areas = leading
      ? solution.leadingScrollAreaIds
      : solution.trailingScrollAreaIds;
  for (final other in leading ? ids.skip(at + 1) : ids.take(math.max(0, at))) {
    if (areas.contains(other) ||
        plan.isMinimized(other) ||
        solution.budgetMinimizedIds.contains(other) ||
        !(plan.columnById(other)?.can(.minimize) ?? false)) {
      continue;
    }
    room += math.max(
      0,
      (solution.widthById[other] ?? 0) - plan.minimizedExtent,
    );
  }
  return room.isNaN ? 0 : math.max(0, room);
}
