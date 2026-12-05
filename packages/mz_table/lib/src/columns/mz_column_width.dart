import 'package:flutter/foundation.dart';
import 'package:mz_table/src/columns/mz_column_plan.dart';

/// Width contract for a single cell.
///
/// The forms:
///
///   * [MzColumnWidth.fixed]     — explicit pixel width. O(1) layout.
///   * [MzColumnWidth.flex]      — proportional share of the body space left
///                               after the other widths, clamped to its
///                               bounds.
///   * [MzColumnWidth.fraction]  — explicit fraction of the body region's
///                               width. Resolved alongside flex.
///   * [MzColumnWidth.resizable] — a width the user can drag, `initial`
///                               pixels within its bounds.
///   * [MzColumnWidth.fit]       — as wide as the widest of the sampled
///                               rows' content, measured by the table.
///   * [MzColumnWidth.span]      — the sum of several fixed widths
///                               (header groupings).
///
/// The width is the app's: a column keeps the spec it is given, and the
/// table solves pixels from it at each layout ([MzColumnPlan]), as a
/// `Table` solves its `TableColumnWidth`s. A resize the user makes is
/// reported (`MzColumnResizing.onResize`); the app passes the new width
/// back, often with `MzColumnResizeEnd.applyTo`.
///
/// **Pinned cells.** An [MzColumnPlan] resolves every form for pinned
/// columns too: a pinned flex column shares the space left after every
/// fixed width, and a pinned fraction is a fraction of the whole viewport.
///
/// The set of forms is closed ([MzColumnWidth] is `sealed`): the resolvers
/// switch over it exhaustively.
@immutable
sealed class MzColumnWidth {
  const MzColumnWidth();

  /// A cell of explicit pixel width [pixels].
  const factory MzColumnWidth.fixed(double pixels) = MzFixedColumnWidth;

  /// A cell that takes [flex] units of remaining body space, clamped
  /// to `[minExtent, maxExtent]`.
  const factory MzColumnWidth.flex({
    num flex,
    double minExtent,
    double maxExtent,
  }) = MzFlexColumnWidth;

  /// A cell that takes [fraction] (0.0..1.0) of the body region's
  /// width, like Flutter's `FractionColumnWidth`.
  ///
  /// Resolved at layout time relative to the *body region* (viewport width
  /// minus pinned widths), the same space flex shares. Use for explicit
  /// percentage allocations (for example 0.2 / 0.3 / 0.5 across three
  /// columns).
  const factory MzColumnWidth.fraction(double fraction) = MzFractionColumnWidth;

  /// A user-resizable column [initial] pixels wide, kept between
  /// [minExtent] and [maxExtent].
  ///
  /// The width is the app's: a resize drag shows a preview and reports the
  /// new width (`MzColumnResizing.onResize`); the column keeps [initial]
  /// until the app passes a new one (`MzColumnResizeEnd.applyTo` makes it).
  const factory MzColumnWidth.resizable(
    double initial, {
    double minExtent,
    double maxExtent,
  }) = MzResizableColumnWidth;

  /// A cell as wide as its content: the widest of its title, the cells
  /// of the sampled data rows (the rows the delegate names in
  /// `MzTableDelegate.fitRows`, else the first [sampleSize]; an estimate,
  /// measured again with the pass over the whole list) and the cells of
  /// the data rows on screen, measured again on every build, plus
  /// [padding], kept between [minExtent] and [maxExtent]. [initial] is the
  /// width outside a table, which has no rows to measure.
  ///
  /// The table measures it from the rows' data, never from their widgets
  /// (a column of widget cells measures by its `MzColumn.measure` hook,
  /// else by its text), and solves it like a [MzColumnWidth.flex] width:
  /// it is derived, not state, and follows the rows as they change. The
  /// user can still resize it; the resize reports a
  /// [MzColumnWidth.resizable] width (`MzColumnResizeEnd.applyTo`).
  const factory MzColumnWidth.fit({
    double initial,
    int sampleSize,
    double padding,
    double minExtent,
    double maxExtent,
  }) = MzFitColumnWidth;

  /// A cell that spans multiple columns. Total width = sum of the
  /// [parts] (which must each be [MzColumnWidth.fixed] — no nesting, no
  /// flex). Use for grouped
  /// header cells where one header label sits above multiple data
  /// columns.
  const factory MzColumnWidth.span(List<MzColumnWidth> parts) =
      MzSpanColumnWidth;
}

/// Explicit pixel-width cell ([MzColumnWidth.fixed]).
final class MzFixedColumnWidth extends MzColumnWidth {
  /// Creates a fixed-width cell of [pixels].
  const MzFixedColumnWidth(this.pixels)
    : assert(
        pixels >= 0 && pixels < double.infinity,
        'MzFixedColumnWidth: pixels must be finite and >= 0',
      );

  /// The cell's main-axis width in logical pixels.
  final double pixels;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MzFixedColumnWidth && other.pixels == pixels;

  @override
  int get hashCode => Object.hash(MzFixedColumnWidth, pixels);

  @override
  String toString() => 'MzColumnWidth.fixed($pixels)';
}

/// [MzColumnWidth.resizable]: [initial] pixels wide, clamped to its bounds,
/// until the app passes another width.
final class MzResizableColumnWidth extends MzColumnWidth {
  /// Creates a resizable width starting at [initial].
  const MzResizableColumnWidth(
    this.initial, {
    this.minExtent = 0,
    this.maxExtent = double.infinity,
  }) : assert(
         initial >= 0 && initial < double.infinity,
         'MzColumnWidth.resizable: initial must be finite and >= 0.',
       ),
       assert(
         minExtent >= 0 && minExtent < double.infinity,
         'MzColumnWidth.resizable: minExtent must be finite and >= 0.',
       ),
       assert(
         maxExtent >= minExtent,
         'MzColumnWidth.resizable: maxExtent must be >= minExtent.',
       );

  /// The starting width in logical pixels.
  final double initial;

  /// The smallest width.
  final double minExtent;

  /// The largest width.
  final double maxExtent;

  /// [initial] clamped to `[minExtent, maxExtent]`.
  double get clampedInitial => initial.clamp(minExtent, maxExtent);

  Object get _fields => (MzResizableColumnWidth, initial, minExtent, maxExtent);

  @override
  bool operator ==(Object other) =>
      other is MzResizableColumnWidth && other._fields == _fields;

  @override
  int get hashCode => _fields.hashCode;

  @override
  String toString() =>
      'MzColumnWidth.resizable($initial, minExtent: $minExtent, '
      'maxExtent: $maxExtent)';
}

/// Flex-distributed cell ([MzColumnWidth.flex]). Resolved per layout from
/// the body width.
final class MzFlexColumnWidth extends MzColumnWidth {
  /// Creates a flex cell that occupies [flex] proportional units of
  /// the body region, clamped to `[minExtent, maxExtent]`.
  const MzFlexColumnWidth({
    this.flex = 1,
    this.minExtent = 0,
    this.maxExtent = double.infinity,
  }) : assert(
         flex > 0 && flex < double.infinity,
         'MzFlexColumnWidth: flex must be positive and finite',
       ),
       assert(
         minExtent >= 0 && minExtent < double.infinity,
         'MzFlexColumnWidth: minExtent must be finite and >= 0',
       ),
       assert(
         maxExtent >= minExtent,
         'MzFlexColumnWidth: maxExtent must be >= minExtent',
       );

  /// Proportional weight relative to other flex cells.
  final num flex;

  /// Minimum pixel width after flex resolution.
  final double minExtent;

  /// Maximum pixel width after flex resolution. May be `double.infinity`.
  final double maxExtent;

  Object get _fields => (MzFlexColumnWidth, flex, minExtent, maxExtent);

  @override
  bool operator ==(Object other) =>
      other is MzFlexColumnWidth && other._fields == _fields;

  @override
  int get hashCode => _fields.hashCode;

  @override
  String toString() =>
      'MzColumnWidth.flex(flex: $flex, minExtent: $minExtent, '
      'maxExtent: $maxExtent)';
}

/// A width that fits the content ([MzColumnWidth.fit]).
final class MzFitColumnWidth extends MzColumnWidth {
  /// Creates a fit width.
  const MzFitColumnWidth({
    this.initial = 80,
    this.sampleSize = 100,
    this.padding = 0,
    this.minExtent = 0,
    this.maxExtent = double.infinity,
  }) : assert(
         initial >= 0 && initial < double.infinity,
         'MzColumnWidth.fit: initial must be finite and >= 0.',
       ),
       assert(sampleSize > 0, 'MzColumnWidth.fit: sampleSize must be > 0.'),
       assert(
         padding >= 0 && padding < double.infinity,
         'MzColumnWidth.fit: padding must be finite and >= 0.',
       ),
       assert(
         minExtent >= 0 && minExtent < double.infinity,
         'MzColumnWidth.fit: minExtent must be finite and >= 0.',
       ),
       assert(
         maxExtent >= minExtent,
         'MzColumnWidth.fit: maxExtent must be >= minExtent.',
       );

  /// The width before (and outside) a table measures the column.
  final double initial;

  /// How many data rows a table measures when its delegate names none
  /// (`MzTableDelegate.fitRows`).
  final int sampleSize;

  /// Pixels added to the widest measured width.
  final double padding;

  /// The smallest width.
  final double minExtent;

  /// The largest width.
  final double maxExtent;

  /// [width] (a measured content width, or [initial]) with [padding],
  /// clamped to `[minExtent, maxExtent]`.
  double clamp(double width) => (width + padding).clamp(minExtent, maxExtent);

  Object get _fields =>
      (MzFitColumnWidth, initial, sampleSize, padding, minExtent, maxExtent);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzFitColumnWidth && other._fields == _fields);

  @override
  int get hashCode => _fields.hashCode;

  @override
  String toString() =>
      'MzColumnWidth.fit(initial: $initial, sampleSize: $sampleSize, '
      'padding: $padding)';
}

/// Cell that spans multiple columns ([MzColumnWidth.span]). Width = sum of
/// [parts].
///
/// Use for grouped header cells: a "Q1" header above three month
/// columns spans their three fixed widths.
final class MzSpanColumnWidth extends MzColumnWidth {
  /// Creates a span over [parts].
  const MzSpanColumnWidth(this.parts);

  /// The constituent widths. Each must be [MzFixedColumnWidth] or
  /// [MzResizableColumnWidth] (its [MzResizableColumnWidth.initial]).
  final List<MzColumnWidth> parts;

  /// Sum of resolved widths. Nested spans, flex, and intrinsic widths
  /// are not supported inside a span — asserted in debug; treated as
  /// zero contribution in release.
  double resolve() {
    var sum = 0.0;
    for (final p in parts) {
      sum += switch (p) {
        MzFixedColumnWidth(:final pixels) => pixels,
        MzResizableColumnWidth(:final clampedInitial) => clampedInitial,
        _ => () {
          assert(
            false,
            'MzColumnWidth.span: each part must be .fixed or .resizable; '
            'got $p',
          );
          return 0.0;
        }(),
      };
    }
    return sum;
  }

  @override
  bool operator ==(Object other) =>
      other is MzSpanColumnWidth && listEquals(other.parts, parts);

  @override
  int get hashCode => Object.hashAll(parts);

  @override
  String toString() => 'MzColumnWidth.span(${parts.length} parts)';
}

/// Cell width as a fraction of the body region (viewport width minus
/// leading + trailing pinned widths) ([MzColumnWidth.fraction]).
///
/// Resolved alongside flex during layout — both consume body region
/// space.
final class MzFractionColumnWidth extends MzColumnWidth {
  /// Creates a fraction-width cell. [fraction] is a value in
  /// `[0.0, 1.0]`; the resolved width is `fraction * bodyRegionWidth`.
  const MzFractionColumnWidth(this.fraction)
    : assert(
        fraction >= 0 && fraction <= 1,
        'MzColumnWidth.fraction: fraction must be within [0, 1]',
      );

  /// The fraction of the body region this cell occupies (0.0..1.0).
  final double fraction;

  @override
  bool operator ==(Object other) =>
      other is MzFractionColumnWidth && other.fraction == fraction;

  @override
  int get hashCode => Object.hash(MzFractionColumnWidth, fraction);

  @override
  String toString() => 'MzColumnWidth.fraction($fraction)';
}
