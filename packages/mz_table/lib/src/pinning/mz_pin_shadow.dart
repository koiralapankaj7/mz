/// @docImport 'package:mz_table/src/columns/mz_column_plan.dart';
library;

import 'dart:math' as math;
import 'dart:ui' as ui show Gradient;
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:mz_table/src/columns/mz_column_width_solve.dart';
import 'package:mz_table/src/pinning/mz_table_pinning.dart';

const Object _unset = Object();

// ============================================================================
// MzPinShadow — boundary shadow between pinned and body regions
// ============================================================================
//
// Painted by the row's render object at the inner edge of each pinned
// region (leading and trailing) when body content is scrolled "under" it.

/// Visibility rule determining when an [MzPinShadow] is painted along a pinned
/// region boundary.
enum MzPinShadowVisibility {
  /// Paints the shadow only while body content is scrolled beneath that pinned
  /// region, fading in smoothly over [MzPinShadow.appearDistance].
  scrolledUnder,

  /// Paints the shadow at full intensity whenever the body exceeds its viewport
  /// width and can scroll, regardless of the current scroll offset.
  scrollable,

  /// Paints the shadow at full intensity even when all columns fit without
  /// horizontal scrolling.
  always,
}

/// Boundary edge of the scrolling body where an [MzPinShadow] is painted.
enum MzPinShadowSide {
  /// Inner edge of the leading pinned region.
  leading,

  /// Inner edge of the trailing pinned region.
  trailing,
}

/// Signature for custom canvas painters assigned to [MzPinShadow.painter].
///
/// Paints a boundary shadow inside [rect] on [side] with [intensity] in
/// `[0.0, 1.0]` (fractional only while fading in under
/// [MzPinShadowVisibility.scrolledUnder]). The [fadeRight] flag is `true` when
/// the shadow strip extends to the right of the pinned edge (such as the
/// leading side in left-to-right layout).
typedef MzPinShadowPainter = void Function(
  Canvas canvas,
  Rect rect,
  MzPinShadowSide side,
  double intensity, {
  required bool fadeRight,
});

/// Visual configuration for the shadow painted along the inner boundary between
/// pinned column regions and the scrolling table body.
///
/// Configured via [MzTablePinThemeData.shadow]. Controls when shadows appear
/// ([visibility]), which sides receive them ([leading], [trailing],
/// [scrollArea]), their appearance ([color], [width], [appearDistance]), and an
/// optional custom [painter] replacing the default linear gradient.
///
/// ```dart
/// const MzTablePinThemeData(
///   shadow: MzPinShadow(
///     color: Color(0x26000000),
///     width: 8.0,
///     visibility: MzPinShadowVisibility.scrolledUnder,
///   ),
/// )
/// ```
///
/// See also:
///
///  * [MzTablePinThemeData.shadow], which applies this shadow to a table theme.
///  * [MzPinShadow.none], which disables the boundary shadow.
@immutable
class MzPinShadow with Diagnosticable {
  /// Creates an [MzPinShadow] configuration.
  ///
  /// The [width] must be non-negative and [appearDistance] must be positive.
  const MzPinShadow({
    this.color = const Color(0x33000000),
    this.width = 6,
    this.appearDistance = 12,
    this.visibility = MzPinShadowVisibility.scrolledUnder,
    this.leading = true,
    this.trailing = true,
    this.scrollArea = false,
    this.painter,
  }) : assert(
         width >= 0 && width < double.infinity,
         'MzPinShadow: width must be finite and >= 0',
       ),
       assert(appearDistance > 0, 'MzPinShadow: appearDistance must be > 0');

  /// Disabled shadow configuration for turning off
  /// [MzTablePinThemeData.shadow].
  static const none = MzPinShadow(color: Color(0x00000000), width: 0);

  /// Whether this configuration paints a visible shadow (at least one of
  /// [leading] or [trailing] is `true`, [width] is positive, and either
  /// [painter] is non-null or [color] has positive alpha).
  bool get isVisible =>
      (leading || trailing) && width > 0 && (painter != null || color.a > 0);

  /// The peak shadow color at full intensity (`1.0`).
  ///
  /// Defaults to `Color(0x33000000)`. Semi-transparent colors preserve
  /// readability of body content scrolling beneath the fade.
  final Color color;

  /// The width of the shadow strip in logical pixels.
  ///
  /// Defaults to `6.0` and must be non-negative. The default gradient fades
  /// from [color] at the pinned edge to transparent across this distance, and
  /// custom [painter] callbacks receive a rectangle of this width. A width of
  /// `0.0` paints nothing.
  final double width;

  /// The scroll distance in logical pixels over which a
  /// [MzPinShadowVisibility.scrolledUnder] shadow ramps from `0.0` to full
  /// intensity.
  ///
  /// Defaults to `12.0` and must be positive.
  final double appearDistance;

  /// The rule determining when the boundary shadow is shown.
  ///
  /// Defaults to [MzPinShadowVisibility.scrolledUnder].
  final MzPinShadowVisibility visibility;

  /// Whether a shadow is painted along the inner edge of the leading pinned
  /// region.
  ///
  /// Defaults to `true`.
  final bool leading;

  /// Whether a shadow is painted along the inner edge of the trailing pinned
  /// region.
  ///
  /// Defaults to `true`.
  final bool trailing;

  /// Whether pinned scroll areas ([MzColumnPin.leadingScrollArea] and
  /// [MzColumnPin.trailingScrollArea]) also paint a shadow where their columns
  /// scroll under adjacent plain pinned columns.
  ///
  /// Defaults to `false`. Evaluated against each scroll area's own scroll
  /// offset according to [visibility], [leading], and [trailing].
  final bool scrollArea;

  /// Custom canvas painter replacing the default linear gradient shadow.
  ///
  /// When `null`, a linear gradient fading from [color] to transparent is
  /// painted.
  final MzPinShadowPainter? painter;

  /// Returns a copy of this [MzPinShadow] with the given fields replaced.
  ///
  /// Pass `null` explicitly for [painter] to clear it and restore the default
  /// gradient; omit it to preserve the existing painter.
  MzPinShadow copyWith({
    Color? color,
    double? width,
    double? appearDistance,
    MzPinShadowVisibility? visibility,
    bool? leading,
    bool? trailing,
    bool? scrollArea,
    Object? painter = _unset,
  }) => MzPinShadow(
    color: color ?? this.color,
    width: width ?? this.width,
    appearDistance: appearDistance ?? this.appearDistance,
    visibility: visibility ?? this.visibility,
    leading: leading ?? this.leading,
    trailing: trailing ?? this.trailing,
    scrollArea: scrollArea ?? this.scrollArea,
    painter: identical(painter, _unset)
        ? this.painter
        : painter as MzPinShadowPainter?,
  );

  /// Linearly interpolates between [a] and [b] at fraction [t].
  ///
  /// Returns [a] when [a] and [b] are identical or [t] is `0.0`, and [b] when
  /// [t] is `1.0`. A `null` endpoint interpolates to or from a transparent copy
  /// of the non-null endpoint. Blends [color], [width], and [appearDistance],
  /// and switches [visibility], [leading], [trailing], [scrollArea], and
  /// [painter] at `t < 0.5`.
  static MzPinShadow? lerp(MzPinShadow? a, MzPinShadow? b, double t) {
    if (identical(a, b)) return a;
    // The ends are the shadows themselves: a shadow faded out to nothing
    // is no shadow (null), not a transparent one that still paints.
    if (t == 0) return a;
    if (t == 1) return b;
    final from = a ?? b!.copyWith(color: b.color.withValues(alpha: 0));
    final to = b ?? a!.copyWith(color: a.color.withValues(alpha: 0));
    final near = t < 0.5 ? from : to;
    return MzPinShadow(
      color: Color.lerp(from.color, to.color, t)!,
      width: math.max(0, lerpDouble(from.width, to.width, t)!),
      appearDistance: math.max(
        1e-6,
        lerpDouble(from.appearDistance, to.appearDistance, t)!,
      ),
      visibility: near.visibility,
      leading: near.leading,
      trailing: near.trailing,
      scrollArea: near.scrollArea,
      painter: near.painter,
    );
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    const d = MzPinShadow();
    final a = properties.add;
    a(ColorProperty('color', color, defaultValue: d.color));
    a(DoubleProperty('width', width, defaultValue: d.width));
    a(
      DoubleProperty(
        'appearDistance',
        appearDistance,
        defaultValue: d.appearDistance,
      ),
    );
    a(EnumProperty('visibility', visibility, defaultValue: d.visibility));
    a(FlagProperty('leading', value: leading, ifFalse: 'no leading'));
    a(FlagProperty('trailing', value: trailing, ifFalse: 'no trailing'));
    a(FlagProperty('scrollArea', value: scrollArea, ifTrue: 'scrollArea'));
    a(ObjectFlagProperty<MzPinShadowPainter>.has('painter', painter));
  }

  Object get _fields => (
    color,
    width,
    appearDistance,
    visibility,
    leading,
    trailing,
    scrollArea,
    painter,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzPinShadow && other._fields == _fields);

  @override
  int get hashCode => _fields.hashCode;
}

/// Stateful painter that draws pinned-region boundary shadows and divider lines
/// while caching gradient shaders across horizontal scrolls.
@internal
final class MzPinEdgePainter {
  // Cached (color, left, right, fadeRight, paint) per edge slot: leading body,
  // trailing body, leading scroll area, trailing scroll area. Shared across
  // all rows of a table via MzTextCache.pinEdges so the first horizontal scroll
  // allocates one shader instead of one per row.
  final List<(Color, double, double, bool, Paint)?> _gradients = .filled(
    4,
    null,
  );
  final Paint _stroke = Paint()..style = .stroke;

  /// Releases cached gradient shaders.
  void clear() {
    for (var i = 0; i < _gradients.length; i++) {
      if (_gradients[i] case (_, _, _, _, final paint)) {
        final shader = paint.shader;
        paint.shader = null;
        shader?.dispose();
        _gradients[i] = null;
      }
    }
  }

  static double _intensity(
    MzPinShadow shadow,
    double hidden,
    double maxScroll,
  ) => switch (shadow.visibility) {
    .always => 1,
    .scrollable => maxScroll.isFinite && maxScroll > 0 ? 1 : 0,
    .scrolledUnder =>
      !hidden.isFinite || shadow.appearDistance <= 0
          ? 0.0
          : (hidden / shadow.appearDistance).clamp(0.0, 1.0),
  };

  /// Computes the logical edge position and intensity (`0.0` when hidden) for
  /// both body-side shadows in a row of [width] at horizontal scroll [body].
  static ({(double, double) leading, (double, double) trailing}) bodyShadows(
    MzColumnSolution solution,
    MzPinShadow shadow,
    double width,
    double body,
  ) {
    final s = solution;
    final lead = s.leadingPinnedWidth;
    final trail = s.trailingPinnedWidth;
    final bodyView = math.max<double>(0, width - lead - trail);
    final maxScroll = math.max<double>(0, s.bodyContentWidth - bodyView);
    final (stuckLead, stuckTrail) = s.stuckWidths(body);
    return (
      leading: shadow.isVisible && shadow.leading && lead + stuckLead > 0
          ? (lead + stuckLead, _intensity(shadow, body, maxScroll))
          : (0, 0),
      trailing: shadow.isVisible && shadow.trailing && trail + stuckTrail > 0
          ? (
              width - trail - stuckTrail,
              _intensity(shadow, maxScroll - body, maxScroll),
            )
          : (0, 0),
    );
  }

  /// Paints pinned boundary shadows ([shadow]) and divider strokes ([line])
  /// within [rect] for [solution] at the region scroll offsets [body],
  /// [leading], and [trailing].
  void paint(
    Canvas Function() canvasOf,
    Rect rect,
    MzColumnSolution solution, {
    required MzPinShadow shadow,
    required BorderSide? line,
    required bool rtl,
    required double body,
    required double leading,
    required double trailing,
  }) {
    final s = solution;
    if (!s.hasAnyPinning) return clear();
    final w = rect.width;
    // [edge] is logical (from the leading edge); the shadow fades away from
    // the pinned side, toward [toEnd] (logically).
    void paint(int slot, double edge, MzPinShadowSide side, double strength) {
      if (!strength.isFinite || strength <= 0) return;
      final x = rtl ? w - edge : edge;
      final fadeRight = (side == .leading) != rtl;
      final area = Rect.fromLTWH(
        rect.left + (fadeRight ? x : x - shadow.width),
        rect.top,
        shadow.width,
        rect.height,
      );
      final clipped = area.intersect(rect);
      if (clipped.width <= 0 || clipped.height <= 0) return;
      if (shadow.painter case final p?) {
        return p(canvasOf(), clipped, side, strength, fadeRight: fadeRight);
      }
      final color = shadow.color.withValues(alpha: shadow.color.a * strength);
      final Paint fill;
      if (_gradients[slot] case (final c, final l, final r, final f, final kept)
          when c == color &&
              l == area.left &&
              r == area.right &&
              f == fadeRight) {
        fill = kept;
      } else {
        final prev = _gradients[slot]?.$5;
        final oldShader = prev?.shader;
        if (prev != null) prev.shader = null;
        _gradients[slot] = null;
        oldShader?.dispose();
        fill = (prev ?? Paint())
          ..shader = ui.Gradient.linear(
            Offset(fadeRight ? area.left : area.right, 0),
            Offset(fadeRight ? area.right : area.left, 0),
            [color, color.withValues(alpha: 0)],
          );
        _gradients[slot] = (color, area.left, area.right, fadeRight, fill);
      }
      canvasOf().drawRect(clipped, fill);
    }

    final (lead, trail) = (s.leadingPinnedWidth, s.trailingPinnedWidth);
    if (shadow.isVisible) {
      final (leading: (le, ls), trailing: (te, ts)) = bodyShadows(
        s,
        shadow,
        w,
        body,
      );
      paint(0, le, .leading, ls);
      paint(1, te, .trailing, ts);
      if (shadow.scrollArea) {
        final la = s.leadingScrollAreaWidth;
        if (shadow.leading && la > 0 && s.leadingScrollAreaStart > 0) {
          final m = math.max<double>(0, s.leadingScrollAreaContentWidth - la);
          paint(
            2,
            s.leadingScrollAreaStart,
            .leading,
            _intensity(shadow, leading, m),
          );
        }
        final ta = s.trailingScrollAreaWidth;
        final tEnd = s.trailingScrollAreaStart + ta;
        if (shadow.trailing && ta > 0 && tEnd < w) {
          final m = math.max<double>(0, s.trailingScrollAreaContentWidth - ta);
          paint(3, tEnd, .trailing, _intensity(shadow, m - trailing, m));
        }
      }
    }
    if (line == null || line.style == .none || line.width <= 0) return;
    final stroke = _stroke
      ..color = line.color
      ..strokeWidth = line.width;
    final half = line.width / 2;
    void at(double logical) {
      if (logical < 0 || logical > w) return;
      final x = rect.left + (rtl ? w - logical : logical);
      canvasOf().drawLine(Offset(x, rect.top), Offset(x, rect.bottom), stroke);
    }

    if (lead > 0) at(lead - half);
    if (trail > 0) at(w - trail + half);
  }
}
