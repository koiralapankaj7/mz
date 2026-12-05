import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

// ============================================================================
// MzRowDecoration — row-level background, border, gradient painted by the
// row's render box (no DecoratedBox wrapper)
// ============================================================================
//
// Painted directly by the row's render object so a tall list of rows
// doesn't pay for N extra `RenderDecoratedBox` instances. The decoration
// covers a configurable [scope]: header, footer and group rows decorate
// the whole row, while data rows may leave the leading pinned column to
// its own background.

/// Scope of a [MzRowDecoration] — which region of the row's width
/// receives the background / border paint.
sealed class MzRowDecorationScope {
  /// Const constructor for subclasses.
  const MzRowDecorationScope();

  /// Paint across the entire row (all cells, both pinned and body).
  /// Typical for header / footer / group-header rows.
  const factory MzRowDecorationScope.full() = MzScopeFull;

  /// Paint only across the body region — excludes both pinned regions.
  /// Typical for data rows where pinned cells (e.g., row index, checkbox)
  /// should keep their own canvas while the rest of the row gets the
  /// row background.
  const factory MzRowDecorationScope.bodyOnly() = MzScopeBodyOnly;

  /// Paint across the cells at slot indices `start..end` inclusive.
  /// Use for custom decoration ranges; the render box clamps indices
  /// to the valid range.
  const factory MzRowDecorationScope.cellRange({
    required int start,
    required int end,
  }) = MzScopeCellRange;
}

/// The scope of [MzRowDecorationScope.full]: the entire row.
@immutable
final class MzScopeFull extends MzRowDecorationScope {
  /// Creates the scope.
  const MzScopeFull();

  @override
  String toString() => 'MzRowDecorationScope.full()';

  @override
  bool operator ==(Object other) => other is MzScopeFull;
  @override
  int get hashCode => 0;
}

/// The scope of [MzRowDecorationScope.bodyOnly]: the body region only.
@immutable
final class MzScopeBodyOnly extends MzRowDecorationScope {
  /// Creates the scope.
  const MzScopeBodyOnly();

  @override
  String toString() => 'MzRowDecorationScope.bodyOnly()';

  @override
  bool operator ==(Object other) => other is MzScopeBodyOnly;
  @override
  int get hashCode => 1;
}

/// The scope of [MzRowDecorationScope.cellRange]: the cells at slot
/// indices [start]..[end].
@immutable
final class MzScopeCellRange extends MzRowDecorationScope {
  /// Creates the scope of the cells from [start] to [end], inclusive.
  const MzScopeCellRange({required this.start, required this.end})
    : assert(start >= 0, 'MzRowDecorationScope.cellRange: start must be >= 0'),
      assert(
        end >= start,
        'MzRowDecorationScope.cellRange: end must be >= start',
      );

  /// The slot index of the first cell painted.
  final int start;

  /// The slot index of the last cell painted.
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

/// A row-level background, gradient and border, painted by the row's
/// render object under its cells.
///
/// Use [scope] to restrict the painted region to the body (for a data row
/// whose leading pinned cells keep their own background, use
/// [MzRowDecorationScope.bodyOnly]) or a cell range.
///
/// This is not a [Decoration]: a row paints it directly, with no
/// [BoxPainter] object per row and layer, which keeps the per-row paint of
/// long lists cheap. It covers what rows need (color, gradient, border,
/// rounded corners, a blend mode and a scope) and interpolates like
/// [BoxDecoration] ([lerp]).
///
/// See also:
///
///  * `MzRowStyle`, whose decorations paint the rows.
///  * [BoxDecoration], the general box decoration.
@immutable
class MzRowDecoration with Diagnosticable {
  /// Creates a row decoration.
  const MzRowDecoration({
    this.color,
    this.gradient,
    this.border,
    this.borderRadius,
    this.scope = const MzRowDecorationScope.full(),
    this.blendMode,
  });

  /// Solid fill color. Ignored when [gradient] is set.
  final Color? color;

  /// Gradient fill. Takes precedence over [color]; the resolved shader
  /// is rebuilt when the painted rect changes.
  final Gradient? gradient;

  /// Border drawn on top of the fill, inside the decoration rect.
  final BoxBorder? border;

  /// Rounds the corners of the fill and the border; directional radii
  /// follow the row's text direction.
  final BorderRadiusGeometry? borderRadius;

  /// Which region of the row receives the paint. Defaults to
  /// [MzRowDecorationScope.full].
  final MzRowDecorationScope scope;

  /// How the fill ([color] or [gradient]) composites with what the row
  /// painted below it (lower decorations); [BlendMode.srcOver] when null.
  /// For example [BlendMode.multiply] darkens a zebra stripe under a hover
  /// layer instead of covering it. The [border] always paints normally.
  final BlendMode? blendMode;

  /// True when there's something to paint.
  bool get hasPaint => color != null || gradient != null || border != null;

  /// A copy with the given fields replaced.
  MzRowDecoration copyWith({
    Color? color,
    Gradient? gradient,
    BoxBorder? border,
    BorderRadiusGeometry? borderRadius,
    MzRowDecorationScope? scope,
    BlendMode? blendMode,
  }) => MzRowDecoration(
    color: color ?? this.color,
    gradient: gradient ?? this.gradient,
    border: border ?? this.border,
    borderRadius: borderRadius ?? this.borderRadius,
    scope: scope ?? this.scope,
    blendMode: blendMode ?? this.blendMode,
  );

  /// Interpolates between [a] and [b] at [t], as [BoxDecoration.lerp]
  /// does; [scope] and [blendMode] switch at the halfway point.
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

  /// This decoration faded in by [t] (0 paints nothing).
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
