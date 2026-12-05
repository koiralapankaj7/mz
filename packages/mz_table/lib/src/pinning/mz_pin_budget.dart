import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/columns/mz_column_plan.dart';
import 'package:mz_table/src/columns/mz_column_width_solve.dart';
import 'package:mz_table/src/pinning/mz_table_pinning.dart';

/// An extent of the viewport: a fixed number of pixels, or a fraction of
/// the viewport width.
@immutable
sealed class MzPinExtent {
  const MzPinExtent();

  /// [value] logical pixels; [value] must not be negative.
  const factory MzPinExtent.pixels(double value) = _MzPinPixels;

  /// [value] (0–1) of the viewport width.
  const factory MzPinExtent.fraction(double value) = _MzPinFraction;

  /// The extent [resolve] computes from the viewport width, for rules the
  /// other forms cannot express (for example a share that depends on the
  /// widths of other regions). Two such extents are equal only when they
  /// use the same function.
  const factory MzPinExtent.resolveWith(
    double Function(double viewportWidth) resolve,
  ) = _MzPinComputed;

  /// This extent in a viewport [viewportWidth] wide.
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
      viewportWidth.isNaN || value == 0 ? 0 : value * viewportWidth;
  @override
  bool operator ==(Object other) =>
      other is _MzPinFraction && other.value == value;
  @override
  int get hashCode => Object.hash(_MzPinFraction, value);
}

/// How wide a scroll area is when its columns are narrower than its
/// cap (`MzTablePinning.leadingExtent` /
/// `MzTablePinning.trailingExtent`).
enum MzScrollAreaFit {
  /// As wide as its columns, at most its cap. The default.
  content,

  /// As wide as its cap when the cap is finite, leaving blank space after
  /// its last column; a region whose cap resolves to infinity stays as
  /// wide as its columns. Columns wider than the cap scroll in the region
  /// either way.
  extent,
}

/// How wide the pinned regions may grow.
///
/// When the leading pinned columns are wider than [maxLeading], some of
/// them are released: they stop being pinned and scroll with the body like
/// any other column, the innermost ones (closest to the body) first unless
/// [order] says otherwise. The same applies to the
/// trailing region with [maxTrailing]. [minBody] keeps at least that much
/// of the viewport for the scrolling body, releasing columns from both
/// regions in [order] (trailing side first by default) until it fits.
/// With [keepOutermost], the outermost pinned column of each region always
/// stays pinned, even when it alone exceeds its budget. With
/// [minimizeFirst], [MzColumn.actions] columns shrink to strips before
/// any column is released.
///
/// A table unpinning columns one by one as the window narrows
/// so none becomes hard to reach:
///
/// ```dart
/// MzTable(
///   pinning: const MzTablePinning(
///     budget: MzPinBudget(minBody: MzPinExtent.fraction(0.4)),
///   ),
///   // ...
/// )
/// ```
///
/// Scroll area columns ([MzColumnPin.leadingScrollArea],
/// [MzColumnPin.trailingScrollArea]) are never released: once the plain
/// pinned columns are, a region still over the budget shrinks and scrolls
/// instead (for [minBody] the leading region first).
@immutable
class MzPinBudget with Diagnosticable {
  /// Creates a pin budget; null limits do not apply.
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

  /// Largest width of the leading pinned region.
  final MzPinExtent? maxLeading;

  /// Largest width of the trailing pinned region.
  final MzPinExtent? maxTrailing;

  /// Smallest width left to the scrolling body.
  final MzPinExtent? minBody;

  /// Which pinned column is released next. Leading and trailing follow the
  /// reading direction, so the default ([MzPinReleaseOrder.trailingFirst])
  /// releases the right side first in a left-to-right table and the left
  /// side first in a right-to-left one.
  final MzPinReleaseOrder order;

  /// Whether the outermost pinned column of each region stays pinned
  /// whatever the budget. When false, every plain pinned column can be
  /// released.
  final bool keepOutermost;

  /// Whether pinned [MzColumn.actions] columns are minimized (shown as
  /// strips, in the same [order]) before any
  /// column is released, so a region over its budget keeps every column
  /// in place as a strip. They restore on their own once their full width
  /// fits again. A resize that would push such a region over its budget
  /// stops where nothing past the resized column can be minimized any
  /// more.
  final bool minimizeFirst;

  /// Whether a `MzResizeBehavior.chain` resize may keep growing a pinned
  /// region past [minBody], squeezing the scrolling body down to one
  /// strip's width, where it shows as one strip (a tap
  /// on it opens it back to [minBody]).
  /// In between, the body stays as wide as the drag leaves it.
  final bool collapsibleBody;

  /// The width a chained resize left the scrolling body below [minBody]
  /// under [collapsibleBody]: the body keeps it (down to one strip) until
  /// a resize or a tap on the strip opens it. The app keeps the
  /// `MzColumnResizeEnd.bodyFloor` each resize reports here, as it keeps
  /// the widths; null for none.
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

/// Picks the next column for a [MzPinBudget] to release.
///
/// Called with the columns that can still be released, `leading` in
/// display order (outermost first) and `trailing` in display order
/// (innermost first); returns the id of one of them. When the budget only
/// limits one region, the other list is empty.
typedef MzPinReleasePicker = Object Function(
  List<Object> leading,
  List<Object> trailing,
);

/// The order in which a [MzPinBudget] releases pinned columns.
///
/// Every built-in order releases a region's innermost column (the one
/// closest to the body) first, so the pinned columns that stay keep their
/// places; [MzPinReleaseOrder.priority] and [MzPinReleaseOrder.custom] can
/// release any column.
@immutable
sealed class MzPinReleaseOrder {
  const MzPinReleaseOrder();

  /// The trailing region's columns first, then the leading region's.
  const factory MzPinReleaseOrder.trailingFirst() = _MzReleaseTrailingFirst;

  /// The leading region's columns first, then the trailing region's.
  const factory MzPinReleaseOrder.leadingFirst() = _MzReleaseLeadingFirst;

  /// The columns in [ids] first, in that order; the rest after them in
  /// [then]'s order.
  const factory MzPinReleaseOrder.priority(
    List<Object> ids, {
    MzPinReleaseOrder then,
  }) = _MzReleasePriority;

  /// The column [pick] returns each time.
  const factory MzPinReleaseOrder.custom(MzPinReleasePicker pick) =
      _MzReleaseCustom;

  /// The id of the next column to release among [leading] (outermost
  /// first) and [trailing] (innermost first); at least one is non-empty.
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

/// How much pinned column [id] may still grow under its table's
/// [MzPinBudget.minimizeFirst] budget at [solution]: the region's room
/// before the budget applies, and what the minimizable pinned columns
/// past it on its side (not strips yet) give by becoming strips. A resize
/// that would push the region further stops there, as the 1.x table's
/// `pinnedGrowthRoom` stopped it; infinite for a body column or another
/// budget.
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
