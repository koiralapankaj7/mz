/// @docImport 'package:mz_table/src/columns/mz_column_plan.dart';
library;

import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:mz_table/src/columns/mz_column_width_solve.dart';
import 'package:mz_table/src/pinning/mz_table_pinning.dart';

// ============================================================================
// MzPinShadow — boundary shadow between pinned and body regions
// ============================================================================
//
// Painted by the row's render object at the inner edge of each pinned
// region (leading and trailing) when body content is scrolled
// "under" it. Affordance for the user that there's hidden content
// behind the pinned region.

/// When an [MzPinShadow] shows at a pinned region's edge.
enum MzPinShadowVisibility {
  /// Only while body content is scrolled under that pinned region: the
  /// leading shadow appears once the body scrolls off its start, the
  /// trailing one disappears at the end (Excel style). Fades in over
  /// [MzPinShadow.appearDistance].
  scrolledUnder,

  /// Whenever the body is wider than its viewport (it can scroll at
  /// all), at full strength, wherever it is scrolled to.
  scrollable,

  /// Always, even when every column fits and nothing scrolls.
  always,
}

/// Which side of the body a pin shadow is drawn on.
enum MzPinShadowSide {
  /// At the inner edge of the leading pinned region.
  leading,

  /// At the inner edge of the trailing pinned region.
  trailing,
}

/// Paints a pin shadow in [rect] (the shadow's strip beside the pinned
/// region) on [side], at [intensity] (0 to 1; below 1 only while it fades
/// in under [MzPinShadowVisibility.scrolledUnder]). [fadeRight] tells the
/// direction away from the pinned region: true when the strip lies to
/// the region's right (leading side in left-to-right).
typedef MzPinShadowPainter = void Function(
  Canvas canvas,
  Rect rect,
  MzPinShadowSide side,
  double intensity, {
  required bool fadeRight,
});

/// Description of the shadow painted at the boundary between a
/// pinned region and the body region of a row.
///
/// Pass via `MzTablePinThemeData.shadow` to enable. [visibility] says
/// when it shows, [leading] and [trailing] which sides get one, [color]
/// and [width] how it looks, and [painter] replaces the default gradient
/// with any drawing.
///
/// See also:
///
///  * `MzTablePinThemeData.shadow`, the shadow of a table's rows.
@immutable
class MzPinShadow with Diagnosticable {
  /// Creates a pin-shadow configuration.
  const MzPinShadow({
    this.color = const Color(0x33000000),
    this.width = 6,
    this.appearDistance = 12,
    this.visibility = MzPinShadowVisibility.scrolledUnder,
    this.leading = true,
    this.trailing = true,
    this.scrollArea = false,
    this.painter,
  }) : assert(width >= 0, 'MzPinShadow: width must be >= 0'),
       assert(appearDistance > 0, 'MzPinShadow: appearDistance must be > 0');

  /// No shadow: set it as `MzTablePinThemeData.shadow` to turn the
  /// pin-boundary shadow off.
  static const none = MzPinShadow(color: Color(0x00000000), width: 0);

  /// Whether the shadow paints anything: a side on, a positive [width],
  /// and a visible [color] or a [painter].
  bool get isVisible =>
      (leading || trailing) && width > 0 && (painter != null || color.a > 0);

  /// Maximum shadow color (used at full intensity). Use a
  /// semi-transparent color (50% alpha or less) so the underlying body
  /// content remains visible.
  final Color color;

  /// Shadow width in logical pixels: the default gradient fades from
  /// [color] at the pinned region's edge to transparent over this
  /// distance, and it is the width of the strip a [painter] gets. Zero
  /// paints no shadow.
  final double width;

  /// Scroll distance over which a [MzPinShadowVisibility.scrolledUnder]
  /// shadow ramps up from 0 to full intensity. Smaller values make the
  /// shadow appear "snappier"; larger values feel softer.
  final double appearDistance;

  /// When the shadow shows.
  final MzPinShadowVisibility visibility;

  /// Whether the leading pinned region gets a shadow.
  final bool leading;

  /// Whether the trailing pinned region gets a shadow.
  final bool trailing;

  /// Whether scroll areas ([MzColumnPin.leadingScrollArea] and
  /// [MzColumnPin.trailingScrollArea]) also get a shadow where their own
  /// columns scroll under the plain pinned columns: at a leading area's
  /// start edge and a trailing area's end edge. It follows [visibility]
  /// against the area's own scroll,
  /// and [leading] / [trailing] pick the areas. Off by default.
  final bool scrollArea;

  /// Draws the shadow in place of the default gradient (for example a
  /// solid divider line, a double gradient, a blur).
  final MzPinShadowPainter? painter;

  /// A copy with the given fields replaced. A [painter] cannot be cleared
  /// this way; create a new [MzPinShadow] for the default gradient.
  MzPinShadow copyWith({
    Color? color,
    double? width,
    double? appearDistance,
    MzPinShadowVisibility? visibility,
    bool? leading,
    bool? trailing,
    bool? scrollArea,
    MzPinShadowPainter? painter,
  }) => MzPinShadow(
    color: color ?? this.color,
    width: width ?? this.width,
    appearDistance: appearDistance ?? this.appearDistance,
    visibility: visibility ?? this.visibility,
    leading: leading ?? this.leading,
    trailing: trailing ?? this.trailing,
    scrollArea: scrollArea ?? this.scrollArea,
    painter: painter ?? this.painter,
  );

  /// Interpolates between [a] and [b] at [t]: colors and distances blend,
  /// the rest switches at the halfway point. A null end is [none] with the
  /// other end's settings.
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

/// Paints the edges of a table's pinned regions ([paint]).
///
/// Keeps the gradient of each edge it painted, for the color and the
/// place it was made at, as a `BoxDecoration`'s painter keeps its
/// gradient's paint for the rect it was made for: a row that repaints
/// its edges where they were (a sideways scroll) makes no new shader. Each
/// painting object owns one, as it owns its `BoxPainter`.
@internal
final class MzPinEdgePainter {
  /// The paint of each edge (leading, trailing, leading area, trailing
  /// area) with the color, the left and right edges and the direction its
  /// gradient was made for.
  final List<(Color, double, double, bool, Paint)?> _gradients = .filled(
    4,
    null,
  );
  final Paint _stroke = Paint()..style = .stroke;

  /// Releases all cached gradient shaders (called when unpinned or disposed).
  void clear() => _gradients.fillRange(0, _gradients.length, null);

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

  /// Where the shadows at the body's sides show in a row [width] wide
  /// with the body scrolled by [body], each as its logical edge and its
  /// strength (0: none): what [paint] draws of them, so a row whose body
  /// scrolls knows whether its shadows change.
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

  /// Paints the edges of a table's pinned regions in [rect] (a row, or
  /// the scrollbar strip under the rows): [shadow] at the inner edge of
  /// each pinned side (past its stuck scrolled-past columns) and, with
  /// [MzPinShadow.scrollArea], where a scroll area's columns slide under
  /// the plain pins; then [line] at each pinned side's inner edge.
  ///
  /// [solution] is the plan's solution of [rect]'s width; [body],
  /// [leading] and [trailing] are the regions' scroll offsets.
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
        fill = (_gradients[slot]?.$5 ?? Paint())
          ..shader = LinearGradient(
            begin: fadeRight ? .centerLeft : .centerRight,
            end: fadeRight ? .centerRight : .centerLeft,
            colors: [color, color.withValues(alpha: 0)],
          ).createShader(area);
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
