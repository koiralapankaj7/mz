/// @docImport 'package:mz_table/src/rows/mz_row_style.dart';
/// @docImport 'package:mz_table/src/theme/mz_table_theme_data.dart';
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

const Object _unset = Object();
T? _opt<T>(Object? value, T? current) =>
    identical(value, _unset) ? current : value as T?;

// ============================================================================
// MzRowDecoration — row-level background, border, gradient painted by the
// row's render box (no DecoratedBox wrapper)
// ============================================================================
//
// Painted directly by the row's render object so a tall list of rows
// does not pay for N extra `RenderDecoratedBox` instances. The decoration
// covers a configurable scope: header, footer and group rows decorate
// the whole row, while data rows may leave the leading pinned column to
// its own background.

/// The horizontal region of a table row that receives an [MzRowDecoration].
///
/// Header, footer, and group rows typically paint across the full row width
/// with [MzRowDecorationScope.full], whereas data rows can restrict their
/// decoration to the scrollable body with [MzRowDecorationScope.bodyOnly] or
/// to an explicit column slot range with [MzRowDecorationScope.cellRange].
///
/// See also:
///
///  * [MzRowDecoration.scope], which configures where a decoration paints.
sealed class MzRowDecorationScope {
  /// Creates an [MzRowDecorationScope] for const subclasses.
  const MzRowDecorationScope();

  /// Creates a scope that paints across the entire row width.
  ///
  /// Both pinned regions and the scrollable body receive the decoration. This
  /// is the default scope for [MzRowDecoration] and is typically used for
  /// header, footer, and group rows.
  const factory MzRowDecorationScope.full() = MzScopeFull;

  /// Creates a scope that paints only across the scrollable body region.
  ///
  /// Both leading and trailing pinned regions are excluded so pinned cells
  /// (such as a row-number or checkbox column) retain their own canvas while
  /// the body displays the row decoration.
  const factory MzRowDecorationScope.bodyOnly() = MzScopeBodyOnly;

  /// Creates a scope that paints across the cells from [start] through [end],
  /// inclusive.
  ///
  /// Both [start] and [end] are column slot indices. The row render object
  /// clamps out-of-bounds indices to the valid slot range.
  ///
  /// The [start] index must be non-negative, and [end] must be greater than or
  /// equal to [start].
  const factory MzRowDecorationScope.cellRange({
    required int start,
    required int end,
  }) = MzScopeCellRange;
}

/// An [MzRowDecorationScope] covering the entire width of the row.
///
/// Created by [MzRowDecorationScope.full].
@immutable
final class MzScopeFull extends MzRowDecorationScope {
  /// Creates an [MzScopeFull] covering the entire row width.
  const MzScopeFull();

  @override
  String toString() => 'MzRowDecorationScope.full()';

  @override
  bool operator ==(Object other) => other is MzScopeFull;
  @override
  int get hashCode => 0;
}

/// An [MzRowDecorationScope] covering only the scrollable body region of a row.
///
/// Created by [MzRowDecorationScope.bodyOnly].
@immutable
final class MzScopeBodyOnly extends MzRowDecorationScope {
  /// Creates an [MzScopeBodyOnly] covering only the scrollable body region.
  const MzScopeBodyOnly();

  @override
  String toString() => 'MzRowDecorationScope.bodyOnly()';

  @override
  bool operator ==(Object other) => other is MzScopeBodyOnly;
  @override
  int get hashCode => 1;
}

/// An [MzRowDecorationScope] covering the cells at slot indices [start] through
/// [end], inclusive.
///
/// Created by [MzRowDecorationScope.cellRange].
@immutable
final class MzScopeCellRange extends MzRowDecorationScope {
  /// Creates an [MzScopeCellRange] covering slot indices [start] through [end],
  /// inclusive.
  ///
  /// The [start] index must be greater than or equal to `0`, and [end] must be
  /// greater than or equal to [start].
  const MzScopeCellRange({required this.start, required this.end})
    : assert(start >= 0, 'MzRowDecorationScope.cellRange: start must be >= 0'),
      assert(
        end >= start,
        'MzRowDecorationScope.cellRange: end must be >= start',
      );

  /// The slot index of the first cell painted by this scope.
  final int start;

  /// The slot index of the last cell painted by this scope, inclusive.
  final int end;

  @override
  String toString() => 'MzRowDecorationScope.cellRange($start, $end)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MzScopeCellRange && other.start == start && other.end == end;
  @override
  int get hashCode => Object.hash(start, end);
}

/// A row-level background, gradient, and border painted directly by the row's
/// render object beneath its cells.
///
/// Unlike [BoxDecoration], this class does not extend [Decoration] and does
/// not allocate a [BoxPainter] per row and layer, keeping per-row painting
/// lightweight in large tables. It supports solid fills, gradients, borders,
/// directional corner radii, fill blend modes, and horizontal painting
/// [scope]s, and interpolates with [lerp].
///
/// ```dart
/// const MzRowDecoration(
///   color: Color(0x142196F3),
///   border: BorderDirectional(
///     start: BorderSide(color: Color(0xFF2196F3), width: 3.0),
///   ),
///   scope: MzRowDecorationScope.bodyOnly(),
/// );
/// ```
///
/// See also:
///
///  * [MzRowStyle], which applies per-row decorations and state overlays.
///  * [MzTableThemeData.rowDecoration], which defines theme-level row
///    decorations.
///  * [BoxDecoration], the general-purpose Flutter box decoration.
@immutable
class MzRowDecoration with Diagnosticable {
  /// Creates an [MzRowDecoration] with the given fill, border, corners,
  /// [scope], and [blendMode].
  const MzRowDecoration({
    this.color,
    this.gradient,
    this.border,
    this.borderRadius,
    this.scope = const MzRowDecorationScope.full(),
    this.blendMode,
  });

  /// The solid fill color painted behind the row's cells.
  ///
  /// Ignored when [gradient] is non-null. When both [color] and [gradient] are
  /// `null`, no fill is painted.
  final Color? color;

  /// The gradient fill painted behind the row's cells.
  ///
  /// Takes precedence over [color] when non-null. The resolved shader is
  /// rebuilt whenever the painted rectangle changes.
  final Gradient? gradient;

  /// The border painted on top of the fill inside the decoration rectangle.
  ///
  /// Always paints with the normal blend mode regardless of [blendMode].
  final BoxBorder? border;

  /// The corner radii applied to both the fill and the [border].
  ///
  /// Directional radii resolve according to the row's ambient [TextDirection].
  /// When `null`, corners remain square.
  final BorderRadiusGeometry? borderRadius;

  /// The horizontal region of the row that receives the decoration paint.
  ///
  /// Defaults to [MzRowDecorationScope.full].
  final MzRowDecorationScope scope;

  /// The blend mode used when compositing the fill ([color] or [gradient])
  /// over lower row decorations.
  ///
  /// Defaults to [BlendMode.srcOver] when `null`. For example,
  /// [BlendMode.multiply] darkens a zebra stripe beneath a hover layer instead
  /// of obscuring it. Does not affect [border].
  final BlendMode? blendMode;

  /// Whether this decoration has a [color], [gradient], or [border] to paint.
  bool get hasPaint => color != null || gradient != null || border != null;

  /// Creates a copy of this decoration with the given fields replaced.
  ///
  /// Pass `null` explicitly for nullable fields to clear them; omit them to
  /// preserve the existing values.
  MzRowDecoration copyWith({
    Object? color = _unset,
    Object? gradient = _unset,
    Object? border = _unset,
    Object? borderRadius = _unset,
    MzRowDecorationScope? scope,
    Object? blendMode = _unset,
  }) => MzRowDecoration(
    color: _opt(color, this.color),
    gradient: _opt(gradient, this.gradient),
    border: _opt(border, this.border),
    borderRadius: _opt(borderRadius, this.borderRadius),
    scope: scope ?? this.scope,
    blendMode: _opt(blendMode, this.blendMode),
  );

  /// Linearly interpolates between two [MzRowDecoration] objects.
  ///
  /// Returns [a] when [t] is `0.0` and [b] when [t] is `1.0`. If either [a] or
  /// [b] is `null`, the non-null decoration is faded in or out proportionally
  /// to [t]. When both are non-null, [color], [gradient], [border], and
  /// [borderRadius] interpolate smoothly while [scope] and [blendMode] switch
  /// at `t < 0.5`.
  static MzRowDecoration? lerp(
    MzRowDecoration? a,
    MzRowDecoration? b,
    double t,
  ) {
    if (identical(a, b)) return a;
    // The ends are the decorations themselves (see MzTableThemeData.lerp).
    if (t == 0) return a;
    if (t == 1) return b;
    if (a == null) return b!._scaled(t);
    if (b == null) return a._scaled(1 - t);
    return MzRowDecoration(
      color: Color.lerp(a.color, b.color, t),
      gradient: Gradient.lerp(a.gradient, b.gradient, t),
      border: BoxBorder.lerp(a.border, b.border, t),
      borderRadius: BorderRadiusGeometry.lerp(
        a.borderRadius,
        b.borderRadius,
        t,
      ),
      scope: t < 0.5 ? a.scope : b.scope,
      blendMode: t < 0.5 ? a.blendMode : b.blendMode,
    );
  }

  // Returns this decoration scaled by t (0 paints nothing).
  MzRowDecoration _scaled(double t) => MzRowDecoration(
    color: color == null ? null : Color.lerp(null, color, t),
    gradient: gradient?.scale(t),
    border: BoxBorder.lerp(null, border, t),
    borderRadius: borderRadius,
    scope: scope,
    blendMode: blendMode,
  );

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(ColorProperty('color', color, defaultValue: null));
    for (final (n, v, d) in [
      ('gradient', gradient, null),
      ('border', border, null),
      ('borderRadius', borderRadius, null),
      ('scope', scope, const MzRowDecorationScope.full()),
    ]) {
      properties.add(DiagnosticsProperty(n, v, defaultValue: d));
    }
    properties.add(EnumProperty('blendMode', blendMode, defaultValue: null));
  }

  Object get _fields =>
      (color, gradient, border, borderRadius, scope, blendMode);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzRowDecoration && other._fields == _fields);

  @override
  int get hashCode => _fields.hashCode;
}
