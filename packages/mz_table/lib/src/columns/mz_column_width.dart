/// @docImport 'package:flutter/widgets.dart';
/// @docImport 'package:mz_table/src/columns/mz_column.dart';
/// @docImport 'package:mz_table/src/columns/mz_column_resizing.dart';
/// @docImport 'package:mz_table/src/rows/mz_table_delegate.dart';
library;

import 'package:flutter/foundation.dart';
import 'package:mz_table/src/columns/mz_column_plan.dart';

/// Width specification for a single table column.
///
/// The available width strategies are:
///
///  * [MzColumnWidth.fixed], which assigns an explicit logical-pixel width in
///    O(1) layout time.
///  * [MzColumnWidth.flex], which distributes remaining body space
///    proportionally within optional bounds.
///  * [MzColumnWidth.fraction], which allocates an explicit fraction of the
///    body region (or of the full viewport for pinned columns).
///  * [MzColumnWidth.resizable], which starts at an explicit pixel width and
///    allows interactive resizing within optional bounds.
///  * [MzColumnWidth.fit], which derives its width from the column header and
///    sampled row content.
///  * [MzColumnWidth.span], which sums multiple fixed or resizable widths for
///    multi-column header spans.
///
/// Column widths are owned by the application. Each [MzColumn] holds its
/// specification, and [MzColumnPlan] resolves concrete pixel widths on each
/// layout pass, similar to how [Table] resolves [TableColumnWidth]. When a user
/// resizes a column, the table reports the new widths through
/// [MzColumnResizing.onResize]; the application keeps them by passing updated
/// columns (for example with [MzColumnResizeEnd.applyTo]).
///
/// An [MzColumnPlan] resolves every width form for pinned columns as well: a
/// pinned flex column shares the space remaining after all fixed widths, and a
/// pinned fraction column takes a fraction of the full viewport width.
///
/// Because [MzColumnWidth] is `sealed`, layout resolvers switch over all
/// subtypes exhaustively.
///
/// ```dart
/// const columns = <MzColumn>[
///   MzColumn(id: 'id', title: 'ID', width: MzColumnWidth.fixed(64)),
///   MzColumn(
///     id: 'name',
///     title: 'Name',
///     width: MzColumnWidth.flex(flex: 2, minExtent: 120),
///   ),
///   MzColumn(
///     id: 'amount',
///     title: 'Amount',
///     width: MzColumnWidth.resizable(140, minExtent: 80, maxExtent: 320),
///   ),
/// ];
/// ```
///
/// See also:
///
///  * [MzColumn.width], which associates a width specification with a column.
///  * [MzColumnPlan], which resolves width specifications into pixel widths.
///  * [MzColumnResizing], which handles interactive column resizing.
@immutable
sealed class MzColumnWidth {
  /// Creates an [MzColumnWidth] for const subclasses.
  const MzColumnWidth();

  /// Creates an [MzFixedColumnWidth] with an explicit width of [pixels].
  ///
  /// The [pixels] argument must be finite and non-negative.
  const factory MzColumnWidth.fixed(double pixels) = MzFixedColumnWidth;

  /// Creates an [MzFlexColumnWidth] that takes [flex] proportional units of
  /// remaining body space, clamped to `[minExtent, maxExtent]`.
  ///
  /// Defaults to `flex: 1`, `minExtent: 0`, and `maxExtent: double.infinity`.
  const factory MzColumnWidth.flex({
    num flex,
    double minExtent,
    double maxExtent,
  }) = MzFlexColumnWidth;

  /// Creates an [MzFractionColumnWidth] that occupies [fraction] of the body
  /// region width, similar to [FractionColumnWidth].
  ///
  /// Resolved at layout time relative to the body region (viewport width minus
  /// leading and trailing pinned widths) for unpinned columns, or relative to
  /// the full viewport width for pinned columns. The [fraction] argument must
  /// lie within `[0.0, 1.0]`.
  const factory MzColumnWidth.fraction(double fraction) = MzFractionColumnWidth;

  /// Creates an [MzResizableColumnWidth] starting at [initial] logical pixels
  /// and clamped between [minExtent] and [maxExtent].
  ///
  /// Defaults to `minExtent: 0` and `maxExtent: double.infinity`. While a user
  /// drags the column's resize handle, the table previews the new width and
  /// reports it through [MzColumnResizing.onResize]; the column keeps [initial]
  /// until the application supplies updated columns (such as via
  /// [MzColumnResizeEnd.applyTo]).
  const factory MzColumnWidth.resizable(
    double initial, {
    double minExtent,
    double maxExtent,
  }) = MzResizableColumnWidth;

  /// Creates an [MzFitColumnWidth] sized to the widest measured content in the
  /// column, clamped to `[minExtent, maxExtent]`.
  ///
  /// The table measures the header title and the sampled data rows (those
  /// returned by [MzTableDelegate.fitRows], or the first [sampleSize] data
  /// rows when none are specified) when the rows, the columns, or the text
  /// style change, then adds [padding]. The width never depends on where the
  /// table is scrolled: name rows with wider content further down in
  /// [MzTableDelegate.fitRows]. When resolved outside a table (without rows to
  /// measure), [initial] is used as the fallback width.
  ///
  /// Measurement reads row data rather than mounting cell widgets; columns
  /// rendered with [MzColumn.cellBuilder] or [MzColumn.paint] can supply
  /// [MzColumn.measure] for custom width measurement. A fit column can still be
  /// resized interactively, after which [MzColumnResizeEnd.applyTo] converts it
  /// to an [MzColumnWidth.resizable] with the same bounds.
  ///
  /// Defaults to `initial: 80`, `sampleSize: 100`, `padding: 0`,
  /// `minExtent: 0`, and `maxExtent: double.infinity`.
  const factory MzColumnWidth.fit({
    double initial,
    int sampleSize,
    double padding,
    double minExtent,
    double maxExtent,
  }) = MzFitColumnWidth;

  /// Creates an [MzSpanColumnWidth] whose resolved width is the sum of [parts].
  ///
  /// Each element of [parts] must be an [MzFixedColumnWidth] or an
  /// [MzResizableColumnWidth]. Intended for grouped header cells that span
  /// multiple fixed or resizable leaf columns.
  const factory MzColumnWidth.span(List<MzColumnWidth> parts) =
      MzSpanColumnWidth;
}

/// A column width specification with an explicit pixel extent.
///
/// Created via [MzColumnWidth.fixed] or [MzFixedColumnWidth.new].
final class MzFixedColumnWidth extends MzColumnWidth {
  /// Creates an [MzFixedColumnWidth] with the given [pixels] extent.
  ///
  /// The [pixels] argument must be finite and greater than or equal to `0`.
  const MzFixedColumnWidth(this.pixels)
    : assert(
        pixels >= 0 && pixels < double.infinity,
        'MzFixedColumnWidth: pixels must be finite and >= 0',
      );

  /// The column's width in logical pixels.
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

/// A column width specification that supports interactive resizing within
/// bounds.
///
/// Created via [MzColumnWidth.resizable] or [MzResizableColumnWidth.new].
/// Resolves to [clampedInitial] until the application provides updated widths
/// in response to [MzColumnResizing.onResize].
final class MzResizableColumnWidth extends MzColumnWidth {
  /// Creates an [MzResizableColumnWidth] starting at [initial] logical pixels.
  ///
  /// The [initial] and [minExtent] arguments must be finite and non-negative,
  /// and [maxExtent] must be greater than or equal to [minExtent].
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

  /// The target width in logical pixels before clamping to
  /// `[minExtent, maxExtent]`.
  final double initial;

  /// The minimum width in logical pixels.
  ///
  /// Defaults to `0`.
  final double minExtent;

  /// The maximum width in logical pixels.
  ///
  /// Defaults to `double.infinity`.
  final double maxExtent;

  /// The [initial] width clamped to `[minExtent, maxExtent]`.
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

/// A column width specification that distributes remaining space
/// proportionally.
///
/// Created via [MzColumnWidth.flex] or [MzFlexColumnWidth.new]. Resolved on
/// each layout pass from the available space in the column's region.
final class MzFlexColumnWidth extends MzColumnWidth {
  /// Creates an [MzFlexColumnWidth] with proportional weight [flex], clamped to
  /// `[minExtent, maxExtent]`.
  ///
  /// The [flex] argument must be positive and finite, [minExtent] must be
  /// finite and non-negative, and [maxExtent] must be greater than or equal to
  /// [minExtent].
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

  /// The proportional weight relative to other flex columns in the same pool.
  ///
  /// Defaults to `1`.
  final num flex;

  /// The minimum width in logical pixels after flex resolution.
  ///
  /// Defaults to `0`.
  final double minExtent;

  /// The maximum width in logical pixels after flex resolution.
  ///
  /// Defaults to `double.infinity`.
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

/// A column width specification derived from measured header and cell content.
///
/// Created via [MzColumnWidth.fit] or [MzFitColumnWidth.new].
final class MzFitColumnWidth extends MzColumnWidth {
  /// Creates an [MzFitColumnWidth] with optional fallback, sampling, padding,
  /// and clamping bounds.
  ///
  /// The [initial], [padding], and [minExtent] arguments must be finite and
  /// non-negative, [sampleSize] must be greater than `0`, and [maxExtent] must
  /// be greater than or equal to [minExtent].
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

  /// The fallback width in logical pixels used when no table measurer is
  /// provided.
  ///
  /// Defaults to `80`.
  final double initial;

  /// The maximum number of initial data rows sampled when
  /// [MzTableDelegate.fitRows] returns `null`.
  ///
  /// Defaults to `100`.
  final int sampleSize;

  /// Extra horizontal logical pixels added to the widest measured content
  /// width.
  ///
  /// Defaults to `0`.
  final double padding;

  /// The minimum width in logical pixels after measurement.
  ///
  /// Defaults to `0`.
  final double minExtent;

  /// The maximum width in logical pixels after measurement.
  ///
  /// Defaults to `double.infinity`.
  final double maxExtent;

  /// Adds [padding] to [width] and clamps the result to
  /// `[minExtent, maxExtent]`.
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

/// A column width specification equal to the sum of multiple constituent
/// widths.
///
/// Created via [MzColumnWidth.span] or [MzSpanColumnWidth.new]. Intended for
/// grouped header cells that span multiple fixed or resizable columns.
final class MzSpanColumnWidth extends MzColumnWidth {
  /// Creates an [MzSpanColumnWidth] spanning [parts].
  const MzSpanColumnWidth(this.parts);

  /// The constituent column widths whose resolved extents are summed.
  ///
  /// Each entry must be an [MzFixedColumnWidth] or an [MzResizableColumnWidth]
  /// (whose [MzResizableColumnWidth.clampedInitial] is used).
  final List<MzColumnWidth> parts;

  /// Returns the sum of the resolved pixel widths of [parts].
  ///
  /// Nested spans, flex, fraction, and fit widths are not supported inside a
  /// span; encountering one triggers an assertion error in debug mode and
  /// contributes `0.0` in release mode.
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

/// A column width specification defined as a fraction of its region width.
///
/// Created via [MzColumnWidth.fraction] or [MzFractionColumnWidth.new]. For
/// body columns, resolved as `fraction * bodyRegionWidth` (viewport width minus
/// leading and trailing pinned widths) alongside flex columns. For pinned
/// columns, resolved as `fraction * viewportWidth`.
final class MzFractionColumnWidth extends MzColumnWidth {
  /// Creates an [MzFractionColumnWidth] with the given [fraction].
  ///
  /// The [fraction] argument must lie within `[0.0, 1.0]`.
  const MzFractionColumnWidth(this.fraction)
    : assert(
        fraction >= 0 && fraction <= 1,
        'MzColumnWidth.fraction: fraction must be within [0, 1]',
      );

  /// The fraction of the region width this column occupies, in `[0.0, 1.0]`.
  final double fraction;

  @override
  bool operator ==(Object other) =>
      other is MzFractionColumnWidth && other.fraction == fraction;

  @override
  int get hashCode => Object.hash(MzFractionColumnWidth, fraction);

  @override
  String toString() => 'MzColumnWidth.fraction($fraction)';
}
