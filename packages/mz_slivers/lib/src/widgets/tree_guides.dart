/// @docImport 'package:mz_slivers/src/data/mz_sliver_child_delegate.dart';
/// @docImport 'package:mz_slivers/src/layout/mz_sliver_layout.dart';
/// @docImport 'package:mz_slivers/src/widgets/sliver.dart';
library;

import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_slivers/src/sentinel.dart';

double? _optDouble(Object? value, double? current) =>
    identical(value, mzUnset) ? current : (value as num?)?.toDouble();

double? _lerpNonNegative(double? a, double? b, double t) {
  final v = lerpDouble(a, b, t);
  if (v == null || !v.isFinite) return null;
  return v < 0.0 ? 0.0 : v;
}

/// Visual preset for paint-only tree and thread connector guides in
/// [MzSliver].
enum MzTreeGuideStyle {
  /// Crisp orthogonal vertical rails and horizontal elbows (`│`, `├`, `└`).
  solid,

  /// Dashed orthogonal vertical rails and horizontal elbows.
  dashed,

  /// Vertical rails with quadratic-arc rounded elbows controlled by
  /// [MzTreeGuides.cornerRadius].
  rounded,

  /// Continuous Reddit-style vertical depth rails (one clickable/hoverable
  /// vertical column per enclosing ancestor depth).
  rail,

  /// Twitter/X-style card conversation connectors aligned at
  /// [MzTreeGuides.anchorX] / [MzTreeGuides.anchorY], spanning variable card
  /// heights and [MzListLayout.spacing] gaps via
  /// [MzTreeItemInfo.connectsToPrevious] and [MzTreeItemInfo.connectsToNext].
  thread,
}

/// Propagation direction for an animated [MzTreeGuideHighlight] glow along
/// the active or hovered branch.
enum MzTreeGlowDirection {
  /// Pulse travels downward from ancestor root toward children.
  parentToChild,

  /// Pulse travels upward from the hovered/active item toward its ancestors.
  childToParent,

  /// Pulse radiates in both directions from the hovered/active item.
  bidirectional,
}

/// Visual animation style for [MzTreeGuideHighlight] traveling along tree and
/// thread connector lines.
enum MzTreeGlowEffect {
  /// Focused luminous comet (bright leading head with a smooth fading tail)
  /// that travels progressively along trunks, around elbows, and across arms.
  comet,

  /// Progressive path trace that illuminates the branch from start to end
  /// with a bright advancing tip, leaving the path lit behind it.
  trace,

  /// Tight symmetric light bead gliding smoothly along the path.
  beam,

  /// Gentle full-branch breathing pulse.
  pulse,
}

/// Paint layer order of tree guides relative to sliver row widgets.
enum MzTreeGuidePaintOrder {
  /// Paints after item children (before list dividers) inside pinned and
  /// rounded-card clips so opaque row backgrounds and hover fills never hide
  /// the guide lines.
  ///
  /// Combining this with [MzTreeGuides.anchorGap] in [MzTreeGuideStyle.thread]
  /// leaves clear space around circular avatars.
  aboveItems,

  /// Paints after section backgrounds and before item children so opaque
  /// widgets such as avatars naturally sit in front of the connector line.
  behindItems,
}

/// Signature of a per-index callback providing data-agnostic tree metadata to
/// [MzSliver] (via [MzSliverChildBuilderDelegate.treeInfoBuilder]).
typedef MzTreeItemInfoBuilder = MzTreeItemInfo? Function(int index);

/// Custom `Canvas` escape hatch for drawing arbitrary tree or thread guides
/// directly on the sliver/table paint layer with zero extra widgets.
typedef MzTreeGuidePainter = void Function(
  Canvas canvas,
  Rect gutterRect,
  MzTreeGuideDetails details,
);

/// Signature for a callback called when a user taps a guide column on item
/// [index].
///
/// [level] is in `0 .. depth - 1`, or `depth` in [MzTreeGuideStyle.thread].
typedef MzTreeGuideTapCallback = void Function(int index, int level);

/// Signature for a callback called when pointer hover moves across items or
/// guide columns.
///
/// [index] is the item under the pointer (`null` when the pointer leaves), and
/// [level] is the guide column under the pointer (`null` when over the item
/// body outside the guide columns or on pointer exit).
typedef MzTreeGuideHoverCallback = void Function(int? index, int? level);

/// Predicate deciding whether a tree item at [index] with [info] should glow
/// continuously without pointer hover or active selection (for example,
/// highlighting live or running branches).
typedef MzTreeGuideGlowPredicate = bool Function(
  int index,
  MzTreeItemInfo info,
);

/// Signature for a pure color callback defining a custom traveling glow effect
/// along a highlighted tree or thread guide path without touching [Canvas].
///
/// [position] is the normalized arc-length coordinate (`0.0..1.0`) along the
/// branch in the configured [MzTreeGlowDirection] (`0.0` at travel start,
/// `1.0` at travel end, or normalized distance from the hovered or active row
/// in [MzTreeGlowDirection.bidirectional]), and [progress] is the eased
/// animation value (`0.0..1.0`) driven by [MzTreeGuideHighlight.duration] and
/// [MzTreeGuideHighlight.curve]. Returning `null` skips painting at that
/// point.
typedef MzTreeGlowEffectBuilder = Color? Function(
  double position,
  double progress,
);

/// Data-agnostic tree or conversation-thread topology for a single item at a
/// known index.
///
/// Supplied to [MzSliver] through
/// [MzSliverChildBuilderDelegate.treeInfoBuilder] or
/// [MzSliverChildDelegate.treeInfoOf]. Keeping topology separate from widget
/// trees allows guides to paint directly onto the sliver canvas and span
/// spacing gaps at 120 FPS.
///
/// See also:
///
///  * [MzTreeGuides], which configures how guides render for this topology.
@immutable
class MzTreeItemInfo with Diagnosticable {
  /// Creates an [MzTreeItemInfo] describing per-item tree or thread topology.
  ///
  /// [depth] must be non-negative.
  const MzTreeItemInfo({
    this.depth = 0,
    this.hasChildren = false,
    this.expanded = false,
    this.isLastSibling = false,
    this.ancestorLines,
    this.connectsToPrevious = false,
    this.connectsToNext = false,
  }) : assert(depth >= 0, 'depth must be >= 0');

  /// Nesting depth of this item (`0` for root-level items).
  final int depth;

  /// Whether this node can contain child items.
  final bool hasChildren;

  /// Whether this node's children are currently visible below it.
  final bool expanded;

  /// Whether this node is the last child under its parent (`depth - 1`).
  final bool isLastSibling;

  /// Optional per-ancestor continuation flags for depths `0 .. depth - 1`.
  ///
  /// Entry `level` is `true` when ancestor `level` has remaining siblings below
  /// this item and therefore requires a vertical trunk rail through this row.
  /// For the immediate parent column (`depth - 1`), [hasAncestorLineAt]
  /// automatically uses `!isLastSibling`.
  final List<bool>? ancestorLines;

  /// Whether a vertical conversation thread connector should enter this item
  /// from the previous item (primarily used by [MzTreeGuideStyle.thread]).
  final bool connectsToPrevious;

  /// Whether a vertical conversation thread connector should continue from this
  /// item to the next item (primarily used by [MzTreeGuideStyle.thread]).
  final bool connectsToNext;

  /// Returns whether a vertical trunk continuation passes below the center of
  /// this item at ancestor [level] (`0 <= level < depth`).
  bool hasAncestorLineAt(int level) {
    if (level < 0 || level >= depth) return false;
    if (level == depth - 1) return !isLastSibling;
    final lines = ancestorLines;
    if (lines != null && level < lines.length) return lines[level];
    return false;
  }

  /// Returns a copy of this info with the given fields replaced.
  ///
  /// Pass `null` explicitly for [ancestorLines] to clear it; omit it to
  /// preserve the existing value.
  MzTreeItemInfo copyWith({
    int? depth,
    bool? hasChildren,
    bool? expanded,
    bool? isLastSibling,
    Object? ancestorLines = mzUnset,
    bool? connectsToPrevious,
    bool? connectsToNext,
  }) => MzTreeItemInfo(
    depth: depth ?? this.depth,
    hasChildren: hasChildren ?? this.hasChildren,
    expanded: expanded ?? this.expanded,
    isLastSibling: isLastSibling ?? this.isLastSibling,
    ancestorLines: mzOpt(ancestorLines, this.ancestorLines),
    connectsToPrevious: connectsToPrevious ?? this.connectsToPrevious,
    connectsToNext: connectsToNext ?? this.connectsToNext,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MzTreeItemInfo &&
          depth == other.depth &&
          hasChildren == other.hasChildren &&
          expanded == other.expanded &&
          isLastSibling == other.isLastSibling &&
          listEquals(ancestorLines, other.ancestorLines) &&
          connectsToPrevious == other.connectsToPrevious &&
          connectsToNext == other.connectsToNext;

  @override
  int get hashCode => Object.hash(
    depth,
    hasChildren,
    expanded,
    isLastSibling,
    ancestorLines == null ? null : Object.hashAll(ancestorLines!),
    connectsToPrevious,
    connectsToNext,
  );

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(IntProperty('depth', depth, defaultValue: 0))
      ..add(FlagProperty('hasChildren', value: hasChildren, ifTrue: 'children'))
      ..add(FlagProperty('expanded', value: expanded, ifTrue: 'expanded'))
      ..add(
        FlagProperty(
          'isLastSibling',
          value: isLastSibling,
          ifTrue: 'lastSibling',
        ),
      )
      ..add(
        IterableProperty<bool>(
          'ancestorLines',
          ancestorLines,
          defaultValue: null,
        ),
      )
      ..add(
        FlagProperty(
          'connectsToPrevious',
          value: connectsToPrevious,
          ifTrue: 'connectsPrev',
        ),
      )
      ..add(
        FlagProperty(
          'connectsToNext',
          value: connectsToNext,
          ifTrue: 'connectsNext',
        ),
      );
  }
}

/// Paint-only branch highlight and directional glow animation configuration
/// for [MzTreeGuides].
///
/// Driven by an internal controller ticker on the render object so hovering an
/// item or rail or selecting an active item animates purely during paint with
/// zero widget rebuilds and zero layouts. The glow keeps still while
/// [MediaQueryData.disableAnimations] is true.
@immutable
class MzTreeGuideHighlight with Diagnosticable {
  /// Creates an [MzTreeGuideHighlight] configuration.
  ///
  /// By default the glow travels strictly inside the line stroke
  /// (`glowWidth == null`, `blurRadius == 0.0`) as a single directional sweep
  /// triggered on hover or active selection (`repeat == false`). Supplying
  /// [alwaysGlowWhen] continuously glows matching items, and setting
  /// `repeat: true` loops while hovered or active.
  ///
  /// [pulseLength] must be in `(0, 1]`, and [glowWidth], [blurRadius], and
  /// [strokeWidth] must be non-negative when provided.
  const MzTreeGuideHighlight({
    this.direction = MzTreeGlowDirection.parentToChild,
    this.effect = MzTreeGlowEffect.comet,
    this.effectBuilder,
    this.pulseLength = 0.28,
    this.color,
    this.gradient,
    this.strokeWidth,
    this.glowColor,
    this.glowGradient,
    this.glowWidth,
    this.blurRadius = 0.0,
    this.duration = const Duration(milliseconds: 900),
    this.curve = Curves.easeInOut,
    this.repeat = false,
    this.traceOnHover = true,
    this.traceOnActive = true,
    this.alwaysGlowWhen,
  }) : assert(
         pulseLength > 0 && pulseLength <= 1.0,
         'pulseLength must be in (0, 1]',
       ),
       assert(
         glowWidth == null || (glowWidth >= 0 && glowWidth < double.infinity),
         'glowWidth must be finite and >= 0',
       ),
       assert(
         blurRadius >= 0 && blurRadius < double.infinity,
         'blurRadius must be finite and >= 0',
       ),
       assert(
         strokeWidth == null ||
             (strokeWidth >= 0 && strokeWidth < double.infinity),
         'strokeWidth must be finite and >= 0',
       );

  /// Direction in which the animated glow pulse travels along the branch.
  final MzTreeGlowDirection direction;

  /// Visual animation effect painted along the highlighted branch path
  /// ([MzTreeGlowEffect.comet], [MzTreeGlowEffect.trace],
  /// [MzTreeGlowEffect.beam], or [MzTreeGlowEffect.pulse]).
  ///
  /// Ignored when [effectBuilder] is provided.
  final MzTreeGlowEffect effect;

  /// Optional pure color callback defining a custom traveling effect along the
  /// branch without writing raw `Canvas` code.
  ///
  /// When non-null, overrides [effect] and paints the returned color at each
  /// arc-length position (`0..1`) strictly inside the line stroke, driven by
  /// [duration] and [curve].
  final MzTreeGlowEffectBuilder? effectBuilder;

  /// Fraction of the branch path length (`0 < pulseLength <= 1.0`) occupied by
  /// the traveling comet tail, beam width, or trace leading tip.
  final double pulseLength;

  /// Core highlighted stroke color when tracing the active or hovered branch.
  final Color? color;

  /// Optional gradient for the core highlighted branch strokes.
  final Gradient? gradient;

  /// Optional override stroke width for highlighted branch lines.
  final double? strokeWidth;

  /// Color of the animated glow pulse (and optional outer halo when
  /// [blurRadius] > 0 or [glowWidth] exceeds the line's stroke width).
  final Color? glowColor;

  /// Optional gradient tinting the animated directional glow pulse.
  final Gradient? glowGradient;

  /// Stroke width of the glow pulse (`null` matches the resolved line stroke
  /// width so the glow travels strictly inside the line with zero overflow).
  final double? glowWidth;

  /// Blur radius for an optional outer halo (`0` disables blur and keeps the
  /// luminous pulse contained strictly inside the line stroke).
  final double blurRadius;

  /// Duration of one directional sweep; `Duration.zero` draws a static
  /// highlight with no ticker or animation controller.
  final Duration duration;

  /// Easing curve applied to the directional glow progression `0..1`.
  final Curve curve;

  /// Whether the glow pulse continuously repeats while a branch is active or
  /// hovered (`false` runs a single directional sweep per hover/active change).
  final bool repeat;

  /// Whether hovering an item or guide level traces and highlights its branch.
  final bool traceOnHover;

  /// Whether [MzTreeGuides.activeIndex] / [MzTreeGuides.activeLevel] traces
  /// and highlights its branch.
  final bool traceOnActive;

  /// Optional condition selecting specific items whose guide lines glow
  /// continuously even without pointer hover or active selection.
  final MzTreeGuideGlowPredicate? alwaysGlowWhen;

  /// Linearly interpolates between [a] and [b] at fraction [t].
  ///
  /// When [a] or [b] is `null`, the non-null endpoint fades its colors,
  /// gradients, stroke widths, and blur radius in from or out to transparent
  /// and zero.
  static MzTreeGuideHighlight? lerp(
    MzTreeGuideHighlight? a,
    MzTreeGuideHighlight? b,
    double t,
  ) {
    if (identical(a, b) || (a == null && b == null)) return a;
    if (!t.isFinite) return t.isNaN || t < 0 ? a : b;
    if (t == 0.0) return a;
    if (t == 1.0) return b;
    if (a == null) {
      final bCol = b!;
      return bCol.copyWith(
        color: Color.lerp(bCol.color?.withAlpha(0), bCol.color, t),
        gradient: Gradient.lerp(null, bCol.gradient, t),
        strokeWidth: bCol.strokeWidth == null
            ? null
            : _lerpNonNegative(0, bCol.strokeWidth, t),
        glowColor: Color.lerp(bCol.glowColor?.withAlpha(0), bCol.glowColor, t),
        glowGradient: Gradient.lerp(null, bCol.glowGradient, t),
        glowWidth: bCol.glowWidth == null
            ? null
            : _lerpNonNegative(0, bCol.glowWidth, t),
        blurRadius: _lerpNonNegative(0, bCol.blurRadius, t) ?? bCol.blurRadius,
      );
    }
    if (b == null) {
      return a.copyWith(
        color: Color.lerp(a.color, a.color?.withAlpha(0), t),
        gradient: Gradient.lerp(a.gradient, null, t),
        strokeWidth: a.strokeWidth == null
            ? null
            : _lerpNonNegative(a.strokeWidth, 0, t),
        glowColor: Color.lerp(a.glowColor, a.glowColor?.withAlpha(0), t),
        glowGradient: Gradient.lerp(a.glowGradient, null, t),
        glowWidth: a.glowWidth == null
            ? null
            : _lerpNonNegative(a.glowWidth, 0, t),
        blurRadius: _lerpNonNegative(a.blurRadius, 0, t) ?? a.blurRadius,
      );
    }
    final pick = t < 0.5 ? a : b;
    return MzTreeGuideHighlight(
      direction: pick.direction,
      effect: pick.effect,
      effectBuilder: pick.effectBuilder,
      pulseLength:
          (lerpDouble(a.pulseLength, b.pulseLength, t) ?? pick.pulseLength)
              .clamp(1e-4, 1.0),
      color: Color.lerp(a.color, b.color, t),
      gradient: Gradient.lerp(a.gradient, b.gradient, t),
      strokeWidth: _lerpNonNegative(a.strokeWidth, b.strokeWidth, t),
      glowColor: Color.lerp(a.glowColor, b.glowColor, t),
      glowGradient: Gradient.lerp(a.glowGradient, b.glowGradient, t),
      glowWidth: _lerpNonNegative(a.glowWidth, b.glowWidth, t),
      blurRadius:
          _lerpNonNegative(a.blurRadius, b.blurRadius, t) ?? pick.blurRadius,
      duration: pick.duration,
      curve: pick.curve,
      repeat: pick.repeat,
      traceOnHover: pick.traceOnHover,
      traceOnActive: pick.traceOnActive,
      alwaysGlowWhen: pick.alwaysGlowWhen,
    );
  }

  /// Returns a copy of this highlight config with the given fields replaced.
  ///
  /// Pass `null` explicitly for nullable fields to clear them; omit them to
  /// preserve the existing values.
  MzTreeGuideHighlight copyWith({
    MzTreeGlowDirection? direction,
    MzTreeGlowEffect? effect,
    Object? effectBuilder = mzUnset,
    double? pulseLength,
    Object? color = mzUnset,
    Object? gradient = mzUnset,
    Object? strokeWidth = mzUnset,
    Object? glowColor = mzUnset,
    Object? glowGradient = mzUnset,
    Object? glowWidth = mzUnset,
    double? blurRadius,
    Duration? duration,
    Curve? curve,
    bool? repeat,
    bool? traceOnHover,
    bool? traceOnActive,
    Object? alwaysGlowWhen = mzUnset,
  }) => MzTreeGuideHighlight(
    direction: direction ?? this.direction,
    effect: effect ?? this.effect,
    effectBuilder: mzOpt(effectBuilder, this.effectBuilder),
    pulseLength: pulseLength ?? this.pulseLength,
    color: mzOpt(color, this.color),
    gradient: mzOpt(gradient, this.gradient),
    strokeWidth: _optDouble(strokeWidth, this.strokeWidth),
    glowColor: mzOpt(glowColor, this.glowColor),
    glowGradient: mzOpt(glowGradient, this.glowGradient),
    glowWidth: _optDouble(glowWidth, this.glowWidth),
    blurRadius: blurRadius ?? this.blurRadius,
    duration: duration ?? this.duration,
    curve: curve ?? this.curve,
    repeat: repeat ?? this.repeat,
    traceOnHover: traceOnHover ?? this.traceOnHover,
    traceOnActive: traceOnActive ?? this.traceOnActive,
    alwaysGlowWhen: mzOpt(alwaysGlowWhen, this.alwaysGlowWhen),
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MzTreeGuideHighlight &&
          direction == other.direction &&
          effect == other.effect &&
          effectBuilder == other.effectBuilder &&
          pulseLength == other.pulseLength &&
          color == other.color &&
          gradient == other.gradient &&
          strokeWidth == other.strokeWidth &&
          glowColor == other.glowColor &&
          glowGradient == other.glowGradient &&
          glowWidth == other.glowWidth &&
          blurRadius == other.blurRadius &&
          duration == other.duration &&
          curve == other.curve &&
          repeat == other.repeat &&
          traceOnHover == other.traceOnHover &&
          traceOnActive == other.traceOnActive &&
          alwaysGlowWhen == other.alwaysGlowWhen;

  @override
  int get hashCode => Object.hash(
    direction,
    effect,
    effectBuilder,
    pulseLength,
    color,
    gradient,
    strokeWidth,
    glowColor,
    glowGradient,
    glowWidth,
    blurRadius,
    duration,
    curve,
    repeat,
    traceOnHover,
    traceOnActive,
    alwaysGlowWhen,
  );

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(EnumProperty<MzTreeGlowDirection>('direction', direction))
      ..add(
        EnumProperty<MzTreeGlowEffect>(
          'effect',
          effect,
          defaultValue: MzTreeGlowEffect.comet,
        ),
      )
      ..add(
        FlagProperty(
          'effectBuilder',
          value: effectBuilder != null,
          ifTrue: 'customEffect',
        ),
      )
      ..add(DoubleProperty('pulseLength', pulseLength, defaultValue: 0.28))
      ..add(ColorProperty('color', color, defaultValue: null))
      ..add(
        DiagnosticsProperty<Gradient>('gradient', gradient, defaultValue: null),
      )
      ..add(DoubleProperty('strokeWidth', strokeWidth, defaultValue: null))
      ..add(ColorProperty('glowColor', glowColor, defaultValue: null))
      ..add(
        DiagnosticsProperty<Gradient>(
          'glowGradient',
          glowGradient,
          defaultValue: null,
        ),
      )
      ..add(DoubleProperty('glowWidth', glowWidth, defaultValue: null))
      ..add(DoubleProperty('blurRadius', blurRadius, defaultValue: 0.0))
      ..add(DiagnosticsProperty<Duration>('duration', duration))
      ..add(DiagnosticsProperty<Curve>('curve', curve))
      ..add(FlagProperty('repeat', value: repeat, ifTrue: 'repeat'))
      ..add(
        FlagProperty(
          'traceOnHover',
          value: traceOnHover,
          ifFalse: 'noHoverTrace',
        ),
      )
      ..add(
        FlagProperty(
          'traceOnActive',
          value: traceOnActive,
          ifFalse: 'noActiveTrace',
        ),
      )
      ..add(
        FlagProperty(
          'alwaysGlowWhen',
          value: alwaysGlowWhen != null,
          ifTrue: 'conditionalGlow',
        ),
      );
  }
}

/// Internal read-only view over per-row guide geometry and highlight state,
/// implemented by both immutable [MzTreeGuideDetails] and the reusable
/// zero-allocation [MzMutableTreeGuideInput] scratch object.
@internal
abstract mixin class MzTreeGuideRowInput {
  int get index;
  MzTreeItemInfo get info;
  Rect get itemRect;
  Rect get gutterRect;
  MzTreeGuides get guides;
  double get nextGap;
  MzTreeItemInfo? get nextInfo;
  int? get hoveredIndex;
  int? get hoveredLevel;
  int? get activeIndex;
  int? get activeLevel;
  double get glowProgress;
  double get glowAnchorRatio;
  bool get isBranchHovered;
  bool get isBranchActive;
  TextDirection get textDirection;
  Axis get axis;
  bool get isReversed;
  double get indent;
  double get startIndent;
  double? get anchorX;
  double? get anchorY;
  double get anchorGap;
  Rect? get branchRect;
  int get highlightedLevelBits;

  /// Returns `true` when [columnLevel] (`0..29`) on this item is part of the
  /// highlighted/glowing branch.
  ///
  /// Levels `>= 30` fall outside the JS-safe 30-bit bitmask and return `false`.
  bool isLevelHighlighted(int columnLevel) =>
      columnLevel >= 0 &&
      columnLevel < 30 &&
      (highlightedLevelBits & (1 << columnLevel)) != 0;

  /// Returns the cross-axis coordinate of depth [columnLevel]'s vertical rail,
  /// mirrored automatically for [TextDirection.rtl].
  double xForLevel(int columnLevel) {
    final anchor =
        anchorX ??
        (guides.style == MzTreeGuideStyle.thread ? 28.0 : indent * 0.5);
    final offset = startIndent + columnLevel * indent + anchor;
    if (axis == Axis.horizontal) return gutterRect.top + offset;
    return textDirection == TextDirection.rtl
        ? gutterRect.right - offset
        : gutterRect.left + offset;
  }

  /// Returns the cross-axis coordinate where a horizontal elbow arm meets
  /// node depth [targetDepth] (defaults to `info.depth`).
  double elbowEndX([int? targetDepth]) {
    final depth = targetDepth ?? info.depth;
    if (guides.connectorLength case final custom?) {
      final parentX = xForLevel(math.max(0, depth - 1));
      if (axis == Axis.horizontal) return parentX + custom;
      return textDirection == TextDirection.rtl
          ? parentX - custom
          : parentX + custom;
    }
    final edgeOffset = startIndent + depth * indent;
    if (axis == Axis.horizontal) return gutterRect.top + edgeOffset;
    return textDirection == TextDirection.rtl
        ? gutterRect.right - edgeOffset
        : gutterRect.left + edgeOffset;
  }

  /// Returns the main-axis coordinate of this item's branch elbow/avatar center.
  double yForAnchor() {
    if (axis == Axis.horizontal) {
      final local = anchorY ?? itemRect.width * 0.5;
      return (itemRect.left + local).clamp(itemRect.left, itemRect.right);
    }
    final local = anchorY ?? itemRect.height * 0.5;
    return (itemRect.top + local).clamp(itemRect.top, itemRect.bottom);
  }
}

/// Reusable mutable scratch input used by `MzSliverTreeGuidesController` when
/// painting built-in styles (`MzTreeGuides.painter == null`) with zero
/// per-row [MzTreeGuideDetails] allocations.
@internal
final class MzMutableTreeGuideInput with MzTreeGuideRowInput {
  @override
  int index = 0;
  @override
  MzTreeItemInfo info = const MzTreeItemInfo();
  @override
  Rect itemRect = Rect.zero;
  @override
  Rect gutterRect = Rect.zero;
  @override
  MzTreeGuides guides = const MzTreeGuides();
  @override
  double nextGap = 0;
  @override
  MzTreeItemInfo? nextInfo;
  @override
  int? hoveredIndex;
  @override
  int? hoveredLevel;
  @override
  int? activeIndex;
  @override
  int? activeLevel;
  @override
  double glowProgress = 0;
  @override
  double glowAnchorRatio = 0.5;
  @override
  bool isBranchHovered = false;
  @override
  bool isBranchActive = false;
  @override
  TextDirection textDirection = TextDirection.ltr;
  @override
  Axis axis = Axis.vertical;
  @override
  bool isReversed = false;
  @override
  double indent = 24;
  @override
  double startIndent = 0;
  @override
  double? anchorX;
  @override
  double? anchorY;
  @override
  double anchorGap = 0;
  @override
  Rect? branchRect;
  @override
  int highlightedLevelBits = 0;
}

/// Geometry and interactive state passed to [MzTreeGuidePainter] and
/// [MzTreeGuides.paintDefault] when painting a single item's connector guides.
@immutable
class MzTreeGuideDetails with Diagnosticable, MzTreeGuideRowInput {
  /// Creates paint details for a single tree or conversation thread item.
  const MzTreeGuideDetails({
    required this.index,
    required this.info,
    required this.itemRect,
    required this.gutterRect,
    this.guides = const MzTreeGuides(),
    this.level = -1,
    this.nextGap = 0.0,
    this.previousInfo,
    this.nextInfo,
    this.hoveredIndex,
    this.hoveredLevel,
    this.activeIndex,
    this.activeLevel,
    this.glowProgress = 0.0,
    this.glowDirection,
    this.glowAnchorRatio = 0.5,
    this.isHovered = false,
    this.isActive = false,
    this.isBranchHovered = false,
    this.isBranchActive = false,
    this.textDirection = TextDirection.ltr,
    this.axis = Axis.vertical,
    this.isReversed = false,
    this.indent = 24.0,
    this.startIndent = 0.0,
    this.anchorX,
    this.anchorY,
    this.anchorGap = 0.0,
    this.branchRect,
    this.gradientRect,
    this.highlightedLevelBits = 0,
    this.isPinned = false,
  });

  /// Data index of this item.
  @override
  final int index;

  /// Tree/thread metadata for this item.
  @override
  final MzTreeItemInfo info;

  /// Full item rectangle in paint coordinates.
  @override
  final Rect itemRect;

  /// Clipped gutter rectangle passed as `gutterRect` to [MzTreeGuidePainter].
  @override
  final Rect gutterRect;

  /// Resolved [MzTreeGuides] configuration painting this row.
  @override
  final MzTreeGuides guides;

  /// Focused or hovered guide level (`-1` when not scoped to a single column).
  final int level;

  /// Main-axis gap between the end of this item and the start of the next item.
  @override
  final double nextGap;

  /// Metadata of `index - 1`, when available.
  final MzTreeItemInfo? previousInfo;

  /// Metadata of `index + 1`, when available.
  @override
  final MzTreeItemInfo? nextInfo;

  /// Index of the item currently under the pointer, or `null`.
  @override
  final int? hoveredIndex;

  /// Guide column currently under the pointer, or `null`.
  @override
  final int? hoveredLevel;

  /// Active item index from [MzTreeGuides.activeIndex] or interaction.
  @override
  final int? activeIndex;

  /// Active guide level from [MzTreeGuides.activeLevel] or interaction.
  @override
  final int? activeLevel;

  /// Animated progress in `0.0..1.0` for [MzTreeGuideHighlight].
  @override
  final double glowProgress;

  /// Effective glow direction for this item's highlight pass, or `null`.
  final MzTreeGlowDirection? glowDirection;

  /// Normalized origin (`0..1`) within [branchRect] from which bidirectional
  /// glow waves radiate outward.
  @override
  final double glowAnchorRatio;

  /// Whether this specific item is directly hovered by the pointer.
  final bool isHovered;

  /// Whether this specific item matches [activeIndex].
  final bool isActive;

  /// Whether any part of this item belongs to the currently hovered branch.
  @override
  final bool isBranchHovered;

  /// Whether any part of this item belongs to the currently active branch.
  @override
  final bool isBranchActive;

  /// Layout text direction used to resolve LTR/RTL gutter mirroring.
  @override
  final TextDirection textDirection;

  /// Scroll axis (`Axis.vertical` for lists/tables; `Axis.horizontal` swaps
  /// cross/main axes).
  @override
  final Axis axis;

  /// Whether the main paint axis is reversed (`AxisDirection.up` or
  /// `AxisDirection.left`), placing `index + 1` before [itemRect] in paint
  /// coordinates.
  @override
  final bool isReversed;

  /// Resolved width of a single indentation depth step.
  @override
  final double indent;

  /// Leading inset before depth `0` begins.
  @override
  final double startIndent;

  /// Optional cross-axis anchor offset inside a depth step (`null` centers in
  /// `indent * 0.5`).
  @override
  final double? anchorX;

  /// Optional main-axis anchor offset from item start (`null` centers).
  @override
  final double? anchorY;

  /// Vertical skip clearance centered at [yForAnchor].
  @override
  final double anchorGap;

  /// Vertical bounding rect covering the currently highlighted branch, when
  /// known, so shaders/glows sweep continuously across rows.
  @override
  final Rect? branchRect;

  /// Continuous bounding rect covering the visible guide band so resting
  /// [MzTreeGuides.gradient] shaders flow seamlessly across rows even when a
  /// custom [MzTreeGuidePainter] calls [MzTreeGuides.paintDefaultGuides].
  final Rect? gradientRect;

  /// Bitmask of levels (`0..29`) belonging to the highlighted branch.
  ///
  /// Uses a JS-safe 30-bit mask; trees deeper than 30 levels do not track
  /// per-level branch highlight bits for levels `>= 30`.
  @override
  final int highlightedLevelBits;

  /// Whether this item is currently painted in a pinned header/footer band.
  final bool isPinned;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MzTreeGuideDetails &&
          index == other.index &&
          info == other.info &&
          itemRect == other.itemRect &&
          gutterRect == other.gutterRect &&
          guides == other.guides &&
          level == other.level &&
          nextGap == other.nextGap &&
          previousInfo == other.previousInfo &&
          nextInfo == other.nextInfo &&
          hoveredIndex == other.hoveredIndex &&
          hoveredLevel == other.hoveredLevel &&
          activeIndex == other.activeIndex &&
          activeLevel == other.activeLevel &&
          glowProgress == other.glowProgress &&
          glowDirection == other.glowDirection &&
          glowAnchorRatio == other.glowAnchorRatio &&
          isHovered == other.isHovered &&
          isActive == other.isActive &&
          isBranchHovered == other.isBranchHovered &&
          isBranchActive == other.isBranchActive &&
          textDirection == other.textDirection &&
          axis == other.axis &&
          isReversed == other.isReversed &&
          indent == other.indent &&
          startIndent == other.startIndent &&
          anchorX == other.anchorX &&
          anchorY == other.anchorY &&
          anchorGap == other.anchorGap &&
          branchRect == other.branchRect &&
          gradientRect == other.gradientRect &&
          highlightedLevelBits == other.highlightedLevelBits &&
          isPinned == other.isPinned;

  @override
  int get hashCode => Object.hashAll([
    index,
    info,
    itemRect,
    gutterRect,
    guides,
    level,
    nextGap,
    previousInfo,
    nextInfo,
    hoveredIndex,
    hoveredLevel,
    activeIndex,
    activeLevel,
    glowProgress,
    glowDirection,
    glowAnchorRatio,
    isHovered,
    isActive,
    isBranchHovered,
    isBranchActive,
    textDirection,
    axis,
    isReversed,
    indent,
    startIndent,
    anchorX,
    anchorY,
    anchorGap,
    branchRect,
    gradientRect,
    highlightedLevelBits,
    isPinned,
  ]);

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(IntProperty('index', index))
      ..add(DiagnosticsProperty<MzTreeItemInfo>('info', info))
      ..add(DiagnosticsProperty<Rect>('itemRect', itemRect))
      ..add(DiagnosticsProperty<Rect>('gutterRect', gutterRect))
      ..add(DiagnosticsProperty<MzTreeGuides>('guides', guides))
      ..add(IntProperty('level', level, defaultValue: -1))
      ..add(DoubleProperty('nextGap', nextGap, defaultValue: 0.0))
      ..add(
        DiagnosticsProperty<MzTreeItemInfo>(
          'previousInfo',
          previousInfo,
          defaultValue: null,
        ),
      )
      ..add(
        DiagnosticsProperty<MzTreeItemInfo>(
          'nextInfo',
          nextInfo,
          defaultValue: null,
        ),
      )
      ..add(IntProperty('hoveredIndex', hoveredIndex, defaultValue: null))
      ..add(IntProperty('hoveredLevel', hoveredLevel, defaultValue: null))
      ..add(IntProperty('activeIndex', activeIndex, defaultValue: null))
      ..add(IntProperty('activeLevel', activeLevel, defaultValue: null))
      ..add(DoubleProperty('glowProgress', glowProgress, defaultValue: 0.0))
      ..add(
        EnumProperty<MzTreeGlowDirection>(
          'glowDirection',
          glowDirection,
          defaultValue: null,
        ),
      )
      ..add(
        DoubleProperty('glowAnchorRatio', glowAnchorRatio, defaultValue: 0.5),
      )
      ..add(FlagProperty('isHovered', value: isHovered, ifTrue: 'hovered'))
      ..add(FlagProperty('isActive', value: isActive, ifTrue: 'active'))
      ..add(
        FlagProperty(
          'isBranchHovered',
          value: isBranchHovered,
          ifTrue: 'branchHovered',
        ),
      )
      ..add(
        FlagProperty(
          'isBranchActive',
          value: isBranchActive,
          ifTrue: 'branchActive',
        ),
      )
      ..add(EnumProperty<TextDirection>('textDirection', textDirection))
      ..add(EnumProperty<Axis>('axis', axis))
      ..add(FlagProperty('isReversed', value: isReversed, ifTrue: 'reversed'))
      ..add(DoubleProperty('indent', indent, defaultValue: 24.0))
      ..add(DoubleProperty('startIndent', startIndent, defaultValue: 0.0))
      ..add(DoubleProperty('anchorX', anchorX, defaultValue: null))
      ..add(DoubleProperty('anchorY', anchorY, defaultValue: null))
      ..add(DoubleProperty('anchorGap', anchorGap, defaultValue: 0.0))
      ..add(
        DiagnosticsProperty<Rect>('branchRect', branchRect, defaultValue: null),
      )
      ..add(
        DiagnosticsProperty<Rect>(
          'gradientRect',
          gradientRect,
          defaultValue: null,
        ),
      )
      ..add(
        IntProperty(
          'highlightedLevelBits',
          highlightedLevelBits,
          defaultValue: 0,
        ),
      )
      ..add(FlagProperty('isPinned', value: isPinned, ifTrue: 'pinned'));
  }
}

/// Paint-only configuration for tree and conversation-thread connector guides.
///
/// Rendered directly onto the sliver (or table row) canvas with zero extra
/// row widgets, zero per-row RenderObjects, and a single null-check fast path
/// when omitted.
@immutable
class MzTreeGuides with Diagnosticable {
  /// Creates a customizable tree/thread connector configuration.
  ///
  /// [cornerRadius] combines orthogonally with both [MzTreeGuideStyle.solid]
  /// and [MzTreeGuideStyle.dashed] (defaulting to `6.0` for
  /// [MzTreeGuideStyle.rounded] and `0.0` otherwise).
  const MzTreeGuides({
    this.style = MzTreeGuideStyle.solid,
    this.indent,
    this.startIndent = 0.0,
    this.anchorX,
    this.anchorY,
    this.anchorGap = 0.0,
    this.color = const Color(0x33000000),
    this.gradient,
    this.hoverColor,
    this.hoverGradient,
    this.activeColor,
    this.activeGradient,
    this.strokeWidth = 1.5,
    this.hoverStrokeWidth,
    this.activeStrokeWidth,
    this.dashLength = 4.0,
    this.dashGap = 3.0,
    double? cornerRadius,
    this.connectorLength,
    this.railWidth,
    this.highlight,
    this.paintOrder = MzTreeGuidePaintOrder.aboveItems,
    this.activeIndex,
    this.activeLevel,
    this.onGuideTap,
    this.onGuideHover,
    this.painter,
    this.repaint,
  }) : cornerRadius =
           cornerRadius ?? (style == MzTreeGuideStyle.rounded ? 6.0 : 0.0),
       assert(
         indent == null || (indent >= 0 && indent < double.infinity),
         'indent must be finite and >= 0',
       ),
       assert(
         startIndent >= 0 && startIndent < double.infinity,
         'startIndent must be finite and >= 0',
       ),
       assert(
         anchorGap >= 0 && anchorGap < double.infinity,
         'anchorGap must be finite and >= 0',
       ),
       assert(
         strokeWidth >= 0 && strokeWidth < double.infinity,
         'strokeWidth must be finite and >= 0',
       ),
       assert(
         hoverStrokeWidth == null ||
             (hoverStrokeWidth >= 0 && hoverStrokeWidth < double.infinity),
         'hoverStrokeWidth must be finite and >= 0',
       ),
       assert(
         activeStrokeWidth == null ||
             (activeStrokeWidth >= 0 && activeStrokeWidth < double.infinity),
         'activeStrokeWidth must be finite and >= 0',
       ),
       assert(
         dashLength > 0 && dashLength < double.infinity,
         'dashLength must be finite and > 0',
       ),
       assert(
         dashGap >= 0 && dashGap < double.infinity,
         'dashGap must be finite and >= 0',
       ),
       assert(
         cornerRadius == null ||
             (cornerRadius >= 0 && cornerRadius < double.infinity),
         'cornerRadius must be finite and >= 0',
       ),
       assert(
         connectorLength == null ||
             (connectorLength >= 0 && connectorLength < double.infinity),
         'connectorLength must be finite and >= 0',
       ),
       assert(
         railWidth == null || (railWidth >= 0 && railWidth < double.infinity),
         'railWidth must be finite and >= 0',
       );

  /// Creates an [MzTreeGuides] with crisp orthogonal L/T connector lines,
  /// optionally with rounded elbows via [cornerRadius].
  const MzTreeGuides.solid({
    this.indent,
    this.startIndent = 0.0,
    this.anchorX,
    this.anchorY,
    this.anchorGap = 0.0,
    this.color = const Color(0x33000000),
    this.gradient,
    this.hoverColor,
    this.hoverGradient,
    this.activeColor,
    this.activeGradient,
    this.strokeWidth = 1.5,
    this.hoverStrokeWidth,
    this.activeStrokeWidth,
    this.cornerRadius = 0.0,
    this.connectorLength,
    this.highlight,
    this.paintOrder = MzTreeGuidePaintOrder.aboveItems,
    this.activeIndex,
    this.activeLevel,
    this.onGuideTap,
    this.onGuideHover,
    this.repaint,
  }) : style = MzTreeGuideStyle.solid,
       dashLength = 4.0,
       dashGap = 3.0,
       railWidth = null,
       painter = null,
       assert(
         (indent == null || (indent >= 0 && indent < double.infinity)) &&
             startIndent >= 0 &&
             startIndent < double.infinity &&
             anchorGap >= 0 &&
             anchorGap < double.infinity &&
             strokeWidth >= 0 &&
             strokeWidth < double.infinity &&
             (hoverStrokeWidth == null ||
                 (hoverStrokeWidth >= 0 &&
                     hoverStrokeWidth < double.infinity)) &&
             (activeStrokeWidth == null ||
                 (activeStrokeWidth >= 0 &&
                     activeStrokeWidth < double.infinity)) &&
             cornerRadius >= 0 &&
             cornerRadius < double.infinity &&
             (connectorLength == null ||
                 (connectorLength >= 0 && connectorLength < double.infinity)),
         'dimensions must be finite and non-negative',
       );

  /// Creates an [MzTreeGuides] with dashed connector lines, optionally
  /// combining rounded elbows via [cornerRadius].
  const MzTreeGuides.dashed({
    this.indent,
    this.startIndent = 0.0,
    this.anchorX,
    this.anchorY,
    this.anchorGap = 0.0,
    this.color = const Color(0x33000000),
    this.gradient,
    this.hoverColor,
    this.hoverGradient,
    this.activeColor,
    this.activeGradient,
    this.strokeWidth = 1.5,
    this.hoverStrokeWidth,
    this.activeStrokeWidth,
    this.dashLength = 4.0,
    this.dashGap = 3.0,
    this.cornerRadius = 0.0,
    this.connectorLength,
    this.highlight,
    this.paintOrder = MzTreeGuidePaintOrder.aboveItems,
    this.activeIndex,
    this.activeLevel,
    this.onGuideTap,
    this.onGuideHover,
    this.repaint,
  }) : style = MzTreeGuideStyle.dashed,
       railWidth = null,
       painter = null,
       assert(
         (indent == null || (indent >= 0 && indent < double.infinity)) &&
             startIndent >= 0 &&
             startIndent < double.infinity &&
             anchorGap >= 0 &&
             anchorGap < double.infinity &&
             strokeWidth >= 0 &&
             strokeWidth < double.infinity &&
             (hoverStrokeWidth == null ||
                 (hoverStrokeWidth >= 0 &&
                     hoverStrokeWidth < double.infinity)) &&
             (activeStrokeWidth == null ||
                 (activeStrokeWidth >= 0 &&
                     activeStrokeWidth < double.infinity)) &&
             dashLength > 0 &&
             dashLength < double.infinity &&
             dashGap >= 0 &&
             dashGap < double.infinity &&
             cornerRadius >= 0 &&
             cornerRadius < double.infinity &&
             (connectorLength == null ||
                 (connectorLength >= 0 && connectorLength < double.infinity)),
         'dimensions must be finite and valid (dashLength > 0)',
       );

  /// Creates an [MzTreeGuides] with vertical rails and rounded elbows
  /// ([cornerRadius]), rendered as dashed strokes when [dashed] is `true`.
  const MzTreeGuides.rounded({
    this.indent,
    this.startIndent = 0.0,
    this.anchorX,
    this.anchorY,
    this.anchorGap = 0.0,
    this.color = const Color(0x33000000),
    this.gradient,
    this.hoverColor,
    this.hoverGradient,
    this.activeColor,
    this.activeGradient,
    this.strokeWidth = 1.5,
    this.hoverStrokeWidth,
    this.activeStrokeWidth,
    this.cornerRadius = 6.0,
    bool dashed = false,
    this.dashLength = 4.0,
    this.dashGap = 3.0,
    this.connectorLength,
    this.highlight,
    this.paintOrder = MzTreeGuidePaintOrder.aboveItems,
    this.activeIndex,
    this.activeLevel,
    this.onGuideTap,
    this.onGuideHover,
    this.repaint,
  }) : style = dashed ? MzTreeGuideStyle.dashed : MzTreeGuideStyle.rounded,
       railWidth = null,
       painter = null,
       assert(
         (indent == null || (indent >= 0 && indent < double.infinity)) &&
             startIndent >= 0 &&
             startIndent < double.infinity &&
             anchorGap >= 0 &&
             anchorGap < double.infinity &&
             strokeWidth >= 0 &&
             strokeWidth < double.infinity &&
             (hoverStrokeWidth == null ||
                 (hoverStrokeWidth >= 0 &&
                     hoverStrokeWidth < double.infinity)) &&
             (activeStrokeWidth == null ||
                 (activeStrokeWidth >= 0 &&
                     activeStrokeWidth < double.infinity)) &&
             dashLength > 0 &&
             dashLength < double.infinity &&
             dashGap >= 0 &&
             dashGap < double.infinity &&
             cornerRadius >= 0 &&
             cornerRadius < double.infinity &&
             (connectorLength == null ||
                 (connectorLength >= 0 && connectorLength < double.infinity)),
         'dimensions must be finite and valid (dashLength > 0)',
       );

  /// Creates an [MzTreeGuides] with Reddit-style continuous vertical depth
  /// rails and optional O(1) gutter tap and hover handlers.
  const MzTreeGuides.rail({
    this.indent,
    this.startIndent = 0.0,
    this.anchorX,
    this.anchorY,
    this.color = const Color(0x33000000),
    this.gradient,
    this.hoverColor,
    this.hoverGradient,
    this.activeColor,
    this.activeGradient,
    this.strokeWidth = 2.5,
    this.hoverStrokeWidth,
    this.activeStrokeWidth,
    this.railWidth,
    this.highlight,
    this.paintOrder = MzTreeGuidePaintOrder.aboveItems,
    this.activeIndex,
    this.activeLevel,
    this.onGuideTap,
    this.onGuideHover,
    this.repaint,
  }) : style = MzTreeGuideStyle.rail,
       anchorGap = 0.0,
       dashLength = 4.0,
       dashGap = 3.0,
       cornerRadius = 0.0,
       connectorLength = null,
       painter = null,
       assert(
         (indent == null || (indent >= 0 && indent < double.infinity)) &&
             startIndent >= 0 &&
             startIndent < double.infinity &&
             strokeWidth >= 0 &&
             strokeWidth < double.infinity &&
             (hoverStrokeWidth == null ||
                 (hoverStrokeWidth >= 0 &&
                     hoverStrokeWidth < double.infinity)) &&
             (activeStrokeWidth == null ||
                 (activeStrokeWidth >= 0 &&
                     activeStrokeWidth < double.infinity)) &&
             (railWidth == null ||
                 (railWidth >= 0 && railWidth < double.infinity)),
         'dimensions must be finite and non-negative',
       );

  /// Creates an [MzTreeGuides] with avatar-aligned vertical conversation
  /// connectors spanning variable card heights and spacing gaps.
  const MzTreeGuides.thread({
    this.indent,
    this.startIndent = 0.0,
    this.anchorX = 28.0,
    this.anchorY,
    this.anchorGap = 0.0,
    this.color = const Color(0x33000000),
    this.gradient,
    this.hoverColor,
    this.hoverGradient,
    this.activeColor,
    this.activeGradient,
    this.strokeWidth = 2.0,
    this.hoverStrokeWidth,
    this.activeStrokeWidth,
    this.highlight,
    this.paintOrder = MzTreeGuidePaintOrder.aboveItems,
    this.activeIndex,
    this.activeLevel,
    this.onGuideTap,
    this.onGuideHover,
    this.repaint,
  }) : style = MzTreeGuideStyle.thread,
       dashLength = 4.0,
       dashGap = 3.0,
       cornerRadius = 0.0,
       connectorLength = null,
       railWidth = null,
       painter = null,
       assert(
         (indent == null || (indent >= 0 && indent < double.infinity)) &&
             startIndent >= 0 &&
             startIndent < double.infinity &&
             anchorGap >= 0 &&
             anchorGap < double.infinity &&
             strokeWidth >= 0 &&
             strokeWidth < double.infinity &&
             (hoverStrokeWidth == null ||
                 (hoverStrokeWidth >= 0 &&
                     hoverStrokeWidth < double.infinity)) &&
             (activeStrokeWidth == null ||
                 (activeStrokeWidth >= 0 &&
                     activeStrokeWidth < double.infinity)),
         'dimensions must be finite and non-negative',
       );

  /// Creates an [MzTreeGuides] that delegates per-row guide painting on
  /// [Canvas] to [painter].
  const MzTreeGuides.custom({
    required MzTreeGuidePainter this.painter,
    this.style = MzTreeGuideStyle.solid,
    this.indent,
    this.startIndent = 0.0,
    this.anchorX,
    this.anchorY,
    this.anchorGap = 0.0,
    this.color = const Color(0x33000000),
    this.gradient,
    this.hoverColor,
    this.hoverGradient,
    this.activeColor,
    this.activeGradient,
    this.strokeWidth = 1.5,
    this.hoverStrokeWidth,
    this.activeStrokeWidth,
    this.dashLength = 4.0,
    this.dashGap = 3.0,
    double? cornerRadius,
    this.connectorLength,
    this.railWidth,
    this.highlight,
    this.paintOrder = MzTreeGuidePaintOrder.aboveItems,
    this.activeIndex,
    this.activeLevel,
    this.onGuideTap,
    this.onGuideHover,
    this.repaint,
  }) : cornerRadius =
           cornerRadius ?? (style == MzTreeGuideStyle.rounded ? 6.0 : 0.0),
       assert(
         (indent == null || (indent >= 0 && indent < double.infinity)) &&
             startIndent >= 0 &&
             startIndent < double.infinity &&
             anchorGap >= 0 &&
             anchorGap < double.infinity &&
             strokeWidth >= 0 &&
             strokeWidth < double.infinity &&
             (hoverStrokeWidth == null ||
                 (hoverStrokeWidth >= 0 &&
                     hoverStrokeWidth < double.infinity)) &&
             (activeStrokeWidth == null ||
                 (activeStrokeWidth >= 0 &&
                     activeStrokeWidth < double.infinity)) &&
             dashLength > 0 &&
             dashLength < double.infinity &&
             dashGap >= 0 &&
             dashGap < double.infinity &&
             (cornerRadius == null ||
                 (cornerRadius >= 0 && cornerRadius < double.infinity)) &&
             (connectorLength == null ||
                 (connectorLength >= 0 && connectorLength < double.infinity)) &&
             (railWidth == null ||
                 (railWidth >= 0 && railWidth < double.infinity)),
         'dimensions must be finite and valid (dashLength > 0)',
       );

  /// Preset style used when [painter] is `null`, or fallback style for
  /// [paintDefault].
  ///
  /// Defaults to [MzTreeGuideStyle.solid].
  final MzTreeGuideStyle style;

  /// Width of a single depth step (`null` defaults to `24.0` in [MzSliver]).
  final double? indent;

  /// Leading inset before depth `0` begins.
  ///
  /// Defaults to `0.0`.
  final double startIndent;

  /// Cross-axis anchor position within a depth step (`null` centers at
  /// `effectiveIndent * 0.5`).
  ///
  /// Defaults to `null` (or `28.0` in [MzTreeGuides.thread]).
  final double? anchorX;

  /// Main-axis anchor center inside an item (`null` uses the vertical
  /// midpoint).
  final double? anchorY;

  /// Clearance left open around [anchorY] when drawing
  /// [MzTreeGuideStyle.thread] stems so lines do not cross avatars.
  ///
  /// Defaults to `0.0`.
  final double anchorGap;

  /// Resting line color used when neither [gradient] nor hover or active
  /// overrides apply.
  ///
  /// Defaults to `Color(0x33000000)`.
  final Color color;

  /// Optional resting [Gradient] applied via [Paint.shader].
  final Gradient? gradient;

  /// Color applied to hovered guide rails and branches.
  final Color? hoverColor;

  /// Gradient applied to hovered guide rails and branches.
  final Gradient? hoverGradient;

  /// Color applied to active guide rails and branches.
  final Color? activeColor;

  /// Gradient applied to active guide rails and branches.
  final Gradient? activeGradient;

  /// Resting line thickness in logical pixels.
  ///
  /// Defaults to `1.5` (or `2.5` for [MzTreeGuides.rail], `2.0` for
  /// [MzTreeGuides.thread]).
  final double strokeWidth;

  /// Line thickness for hovered rails and branches (defaults to
  /// [strokeWidth]).
  final double? hoverStrokeWidth;

  /// Line thickness for active rails and branches (defaults to [strokeWidth]).
  final double? activeStrokeWidth;

  /// Dash stroke length when [style] is [MzTreeGuideStyle.dashed].
  ///
  /// Defaults to `4.0`.
  final double dashLength;

  /// Gap length between dashes when [style] is [MzTreeGuideStyle.dashed].
  ///
  /// Defaults to `3.0`.
  final double dashGap;

  /// Elbow curve radius in logical pixels.
  ///
  /// Defaults to `6.0` for [MzTreeGuideStyle.rounded] and `0.0` otherwise.
  final double cornerRadius;

  /// Horizontal elbow arm length (`null` meets `startIndent + depth * indent`).
  final double? connectorLength;

  /// Optional width override for [MzTreeGuideStyle.rail].
  ///
  /// Defaults to `null` (or `2.5` in [MzTreeGuides.rail]).
  final double? railWidth;

  /// Optional paint-only branch highlight and directional glow animation.
  final MzTreeGuideHighlight? highlight;

  /// Paint layer order of tree guides relative to child widgets.
  ///
  /// Defaults to [MzTreeGuidePaintOrder.aboveItems].
  final MzTreeGuidePaintOrder paintOrder;

  /// Index of the currently active or focused item, or `null`.
  final int? activeIndex;

  /// Guide column level (`0 .. depth - 1`) that is currently active, or
  /// `null`.
  final int? activeLevel;

  /// Callback called when a user taps a guide column `(index, level)`.
  final MzTreeGuideTapCallback? onGuideTap;

  /// Callback called when pointer hover changes across guide columns
  /// `(index, level)`.
  final MzTreeGuideHoverCallback? onGuideHover;

  /// Optional custom [Canvas] guide painter.
  final MzTreeGuidePainter? painter;

  /// Optional [Listenable] that triggers paint-only repaints on notification.
  final Listenable? repaint;

  /// Returns [indent] when non-null, or [fallback] otherwise.
  double effectiveIndent([double fallback = 24.0]) => indent ?? fallback;

  /// Whether render-layer pointer hit-testing is needed.
  bool get needsPointerHitTesting =>
      onGuideTap != null ||
      onGuideHover != null ||
      hoverColor != null ||
      hoverGradient != null ||
      hoverStrokeWidth != null ||
      (highlight?.traceOnHover ?? false);

  /// Resolves which guide column (`0 .. depth - 1`, or `depth` for
  /// [MzTreeGuideStyle.thread]) contains [localPosition] inside [gutterRect],
  /// or `null` if the pointer is outside all active guide columns.
  int? hitTestLevel({
    required Offset localPosition,
    required Rect gutterRect,
    required MzTreeItemInfo info,
    TextDirection textDirection = TextDirection.ltr,
    Axis axis = Axis.vertical,
    double defaultIndent = 24.0,
    double? defaultAnchorX,
    double hitPadding = 4.0,
  }) {
    final step = effectiveIndent(defaultIndent);
    if (axis == Axis.vertical) {
      if (localPosition.dy < gutterRect.top ||
          localPosition.dy > gutterRect.bottom) {
        return null;
      }
      final dist = textDirection == TextDirection.rtl
          ? gutterRect.right - localPosition.dx
          : localPosition.dx - gutterRect.left;
      return _hitLevelFromCrossDistance(
        dist: dist,
        step: step,
        info: info,
        defaultAnchorX: defaultAnchorX,
        hitPadding: hitPadding,
      );
    }
    if (localPosition.dx < gutterRect.left ||
        localPosition.dx > gutterRect.right) {
      return null;
    }
    final dist = localPosition.dy - gutterRect.top;
    return _hitLevelFromCrossDistance(
      dist: dist,
      step: step,
      info: info,
      defaultAnchorX: defaultAnchorX,
      hitPadding: hitPadding,
    );
  }

  int? _hitLevelFromCrossDistance({
    required double dist,
    required double step,
    required MzTreeItemInfo info,
    required double? defaultAnchorX,
    required double hitPadding,
  }) {
    final effAnchor =
        anchorX ??
        defaultAnchorX ??
        (style == MzTreeGuideStyle.thread ? 28.0 : step * 0.5);
    if (!dist.isFinite || !effAnchor.isFinite || !step.isFinite) return null;
    if (style == MzTreeGuideStyle.thread) {
      if (!info.connectsToPrevious && !info.connectsToNext) {
        if (info.depth == 0) return null;
      } else {
        final anchor = startIndent + info.depth * step + effAnchor;
        final half = math.max(step * 0.5, strokeWidth + hitPadding);
        if ((dist - anchor).abs() <= half) return info.depth;
      }
    }
    if (info.depth <= 0 || step <= 0) return null;
    // Column `l` paints its rail centered at
    // `startIndent + l * step + effAnchor`.
    final rel = dist - startIndent - effAnchor + step * 0.5;
    if (rel < -hitPadding) return null;
    final totalGutter = info.depth * step;
    if (rel > totalGutter + hitPadding) return null;
    final rawLevel = rel < 0 ? 0 : (rel / step).floor();
    final level = rawLevel.clamp(0, info.depth - 1);
    if (style == MzTreeGuideStyle.rail) return level;
    // In classic L/T modes only existing columns (immediate branch or active
    // ancestor trunks) should capture rail taps if tapped precisely.
    if (level == info.depth - 1 || info.hasAncestorLineAt(level)) {
      return level;
    }
    return null;
  }

  /// Paints the built-in preset for [details] using temporary scratch buffers,
  /// including resting [gradient], active/hover gradients, and directional
  /// [highlight] glow shaders.
  ///
  /// Custom [MzTreeGuidePainter] callbacks can call this directly (or via
  /// [paintDefaultGuides]) to draw standard guides beneath/behind custom dots,
  /// avatars, or badges.
  void paintDefault(
    Canvas canvas,
    Rect gutterRect,
    MzTreeGuideDetails details,
  ) {
    Shader? restingShader;
    ({Shader? activeShader, Shader? glowShader}) shaders = (
      activeShader: null,
      glowShader: null,
    );
    final linePaint = Paint();
    final glowPaint = Paint();
    try {
      final gradRect = details.gradientRect ?? gutterRect;
      restingShader = gradRect.isEmpty
          ? null
          : gradient?.createShader(gradRect);
      final isAct = details.isBranchActive || details.isActive;
      final isHot =
          details.highlightedLevelBits != 0 ||
          isAct ||
          details.isBranchHovered ||
          details.isHovered;
      if (isHot) {
        final hl = highlight;
        final activeHl =
            hl != null &&
                ((isAct && (hl.traceOnActive || hl.alwaysGlowWhen != null)) ||
                    ((details.isBranchHovered || details.isHovered) &&
                        hl.traceOnHover) ||
                    (details.highlightedLevelBits != 0 &&
                        !isAct &&
                        !details.isBranchHovered &&
                        !details.isHovered))
            ? hl
            : null;
        shaders = buildBranchShaders(
          branchBounds: details.branchRect ?? gutterRect,
          highlight: activeHl,
          glowProgress: details.glowProgress,
          anchorRatio: details.glowAnchorRatio,
          axis: details.axis,
          isReversed: details.isReversed,
          baseColor: isAct ? (activeColor ?? color) : (hoverColor ?? color),
          activeGradient: isAct ? activeGradient : hoverGradient,
        );
      }
      paintRowInputWithScratch(
        canvas: canvas,
        gutterRect: gutterRect,
        details: details,
        linePaint: linePaint,
        glowPaint: glowPaint,
        scratchPath: Path(),
        restingShader: restingShader,
        glowShader: shaders.glowShader,
        activeShader: shaders.activeShader,
      );
    } finally {
      linePaint.shader = null;
      glowPaint.shader = null;
      restingShader?.dispose();
      shaders.activeShader?.dispose();
      shaders.glowShader?.dispose();
    }
  }

  /// Paints the built-in guide preset by forwarding to
  /// [MzTreeGuides.paintDefault] on `details.guides`.
  static void paintDefaultGuides(
    Canvas canvas,
    Rect gutterRect,
    MzTreeGuideDetails details,
  ) => details.guides.paintDefault(canvas, gutterRect, details);

  /// Computes per-row highlighted level bitmasks across the inclusive range
  /// from [rangeStart] through [rangeEnd] in bounded O(visible) time, writing
  /// bitmasks into [outBits].
  ///
  /// Uses a JS-safe 30-bit mask (`0..29`); levels `>= 30` are omitted from
  /// [outBits]. Returns `(branchStart, branchEnd)` inclusive item indices
  /// spanning the traced branch, or `null` if [targetIndex] has no metadata.
  static (int startIndex, int endIndex)? computeBranchBits({
    required int itemCount,
    required int rangeStart,
    required int rangeEnd,
    required MzTreeItemInfo? Function(int index) treeInfoAt,
    required int? targetIndex,
    required int? targetLevel,
    required MzTreeGuideStyle style,
    required List<int> outBits,
    int maxScanMargin = 256,
  }) {
    if (targetIndex == null ||
        targetIndex < 0 ||
        targetIndex >= itemCount ||
        rangeStart < 0 ||
        rangeEnd < rangeStart ||
        outBits.length < rangeEnd - rangeStart + 1 ||
        (targetLevel != null && targetLevel < 0)) {
      return null;
    }
    final targetInfo = treeInfoAt(targetIndex);
    if (targetInfo == null) return null;

    void setBit(int idx, int level) {
      if (idx >= rangeStart && idx <= rangeEnd && level >= 0 && level < 30) {
        outBits[idx - rangeStart] |= 1 << level;
      }
    }

    final margin = math.max(0, maxScanMargin);
    final minIdx = math.max(0, math.min(rangeStart, targetIndex) - margin);
    final maxIdx = math.min(
      itemCount - 1,
      math.max(rangeEnd, targetIndex) + margin,
    );

    if (targetLevel != null) {
      if (style == MzTreeGuideStyle.thread && targetLevel == targetInfo.depth) {
        setBit(targetIndex, targetLevel);
        var startIdx = targetIndex;
        if (targetInfo.connectsToPrevious) {
          for (var k = targetIndex - 1; k >= minIdx; k--) {
            final info = treeInfoAt(k);
            if (info == null ||
                info.depth != targetLevel ||
                !info.connectsToNext) {
              break;
            }
            startIdx = k;
            setBit(k, targetLevel);
            if (!info.connectsToPrevious) break;
          }
        }
        var endIdx = targetIndex;
        if (targetInfo.connectsToNext) {
          for (var k = targetIndex + 1; k <= maxIdx; k++) {
            final info = treeInfoAt(k);
            if (info == null ||
                info.depth != targetLevel ||
                !info.connectsToPrevious) {
              break;
            }
            endIdx = k;
            setBit(k, targetLevel);
            if (!info.connectsToNext) break;
          }
        }
        return (startIdx, endIdx);
      }

      var startIdx = targetIndex;
      setBit(targetIndex, targetLevel);
      for (var k = targetIndex - 1; k >= minIdx; k--) {
        final info = treeInfoAt(k);
        if (info == null) break;
        startIdx = k;
        if (info.depth <= targetLevel) break;
        setBit(k, targetLevel);
      }
      var endIdx = targetIndex;
      for (var k = targetIndex + 1; k <= maxIdx; k++) {
        final info = treeInfoAt(k);
        if (info == null || info.depth <= targetLevel) break;
        endIdx = k;
        setBit(k, targetLevel);
      }
      return (startIdx, endIdx);
    }

    // Target is an item itself: trace ancestors upward and open children
    // downward.
    var startIdx = targetIndex;
    var endIdx = targetIndex;

    if (targetInfo.depth > 0) {
      setBit(targetIndex, targetInfo.depth - 1);
      var seekLevel = targetInfo.depth - 1;
      for (var k = targetIndex - 1; k >= minIdx && seekLevel >= 0; k--) {
        final info = treeInfoAt(k);
        if (info == null) break;
        final d = info.depth;
        if (d > seekLevel) {
          startIdx = k;
          setBit(k, seekLevel);
        } else if (d == seekLevel) {
          startIdx = k;
          if (seekLevel > 0) setBit(k, seekLevel - 1);
          seekLevel--;
        } else {
          startIdx = k;
          seekLevel = d - 1;
          if (seekLevel >= 0 && d > 0) setBit(k, seekLevel);
        }
      }
    } else if (style == MzTreeGuideStyle.thread &&
        targetInfo.connectsToPrevious) {
      setBit(targetIndex, 0);
      for (var k = targetIndex - 1; k >= minIdx; k--) {
        final info = treeInfoAt(k);
        if (info == null || !info.connectsToNext) break;
        startIdx = k;
        setBit(k, 0);
        if (!info.connectsToPrevious) break;
      }
    }

    if (targetInfo.hasChildren && targetInfo.expanded) {
      final baseDepth = targetInfo.depth;
      for (var k = targetIndex + 1; k <= maxIdx; k++) {
        final info = treeInfoAt(k);
        if (info == null || info.depth <= baseDepth) break;
        endIdx = k;
        for (var l = baseDepth; l < info.depth && l < 30; l++) {
          setBit(k, l);
        }
      }
    } else if (style == MzTreeGuideStyle.thread && targetInfo.connectsToNext) {
      setBit(targetIndex, targetInfo.depth);
      for (var k = targetIndex + 1; k <= maxIdx; k++) {
        final info = treeInfoAt(k);
        if (info == null || !info.connectsToPrevious) break;
        endIdx = k;
        setBit(k, targetInfo.depth);
        if (!info.connectsToNext) break;
      }
    }

    return (startIdx, endIdx);
  }

  /// Creates the branch-aligned active & directional glow [Shader]s for a
  /// highlighted branch spanning [branchBounds].
  ///
  /// Callers own the returned [Shader] instances and must dispose them after
  /// painting (once detached from any [Paint]).
  static ({Shader? activeShader, Shader? glowShader}) buildBranchShaders({
    required Rect branchBounds,
    required MzTreeGuideHighlight? highlight,
    required double glowProgress,
    required double anchorRatio,
    required Axis axis,
    required Color baseColor,
    Gradient? activeGradient,
    bool isReversed = false,
  }) {
    if (branchBounds.isEmpty) return (activeShader: null, glowShader: null);
    final activeGrad = activeGradient ?? highlight?.gradient;
    final activeShader = activeGrad?.createShader(branchBounds);

    Shader? glowShader;
    try {
      final hl = highlight;
      final glowEnabled =
          hl != null && (hl.glowWidth == null || hl.glowWidth! > 0);
      if (glowEnabled) {
        final isOuterHalo = hl.blurRadius > 0 || hl.glowWidth != null;
        if (hl.glowGradient case final LinearGradient gg) {
          glowShader = LinearGradient(
            begin: axis == Axis.vertical
                ? (isReversed ? Alignment.bottomCenter : Alignment.topCenter)
                : (isReversed ? Alignment.centerRight : Alignment.centerLeft),
            end: axis == Axis.vertical
                ? (isReversed ? Alignment.topCenter : Alignment.bottomCenter)
                : (isReversed ? Alignment.centerLeft : Alignment.centerRight),
            colors: gg.colors,
            stops: gg.stops,
            tileMode: TileMode.mirror,
            transform: _BranchPulseTransform(
              progress: glowProgress,
              direction: hl.direction,
              axis: axis,
              isReversed: isReversed,
            ),
          ).createShader(branchBounds);
        } else if (hl.glowGradient case final gg?) {
          glowShader = gg.createShader(branchBounds);
        } else if (isOuterHalo && hl.duration > Duration.zero) {
          final pulseBase = hl.glowColor ?? (hl.color ?? baseColor);
          final dim = pulseBase.withValues(
            alpha: (pulseBase.a * 0.2).clamp(0.0, 1.0),
          );
          final bright = pulseBase.withValues(
            alpha: math.min(1, math.max(pulseBase.a, 0.9)),
          );
          glowShader = _directionalPulseGradient(
            direction: hl.direction,
            t: glowProgress,
            anchorRatio: isReversed ? 1.0 - anchorRatio : anchorRatio,
            axis: axis,
            isReversed: isReversed,
            dim: dim,
            bright: bright,
          ).createShader(branchBounds);
        }
      }
    } catch (_) {
      activeShader?.dispose();
      rethrow;
    }
    return (activeShader: activeShader, glowShader: glowShader);
  }

  static LinearGradient _directionalPulseGradient({
    required MzTreeGlowDirection direction,
    required double t,
    required double anchorRatio,
    required Axis axis,
    required bool isReversed,
    required Color dim,
    required Color bright,
  }) {
    final begin = axis == Axis.vertical
        ? (isReversed ? Alignment.bottomCenter : Alignment.topCenter)
        : (isReversed ? Alignment.centerRight : Alignment.centerLeft);
    final end = axis == Axis.vertical
        ? (isReversed ? Alignment.topCenter : Alignment.bottomCenter)
        : (isReversed ? Alignment.centerLeft : Alignment.centerRight);
    final clampedT = t.isFinite ? t.clamp(0.0, 1.0) : 0.0;
    final edgeFade = clampedT < 0.05
        ? (clampedT / 0.05).clamp(0.0, 1.0)
        : (clampedT > 0.95 ? ((1.0 - clampedT) / 0.05).clamp(0.0, 1.0) : 1.0);
    final peak = Color.lerp(dim, bright, edgeFade)!;
    switch (direction) {
      case MzTreeGlowDirection.parentToChild:
        final c = lerpDouble(-0.22, 1.22, clampedT)!;
        return LinearGradient(
          begin: begin,
          end: end,
          colors: [dim, peak, dim],
          stops: [
            (c - 0.22).clamp(0.0, 1.0),
            c.clamp(0.0, 1.0),
            (c + 0.22).clamp(0.0, 1.0),
          ],
        );
      case MzTreeGlowDirection.childToParent:
        final c = lerpDouble(1.22, -0.22, clampedT)!;
        return LinearGradient(
          begin: begin,
          end: end,
          colors: [dim, peak, dim],
          stops: [
            (c - 0.22).clamp(0.0, 1.0),
            c.clamp(0.0, 1.0),
            (c + 0.22).clamp(0.0, 1.0),
          ],
        );
      case MzTreeGlowDirection.bidirectional:
        final anchor = (anchorRatio.isFinite ? anchorRatio : 0.5).clamp(
          0.0,
          1.0,
        );
        final d = lerpDouble(0.0, 1.15, clampedT)!;
        final loRaw = anchor - d;
        final hiRaw = anchor + d;
        final lo = loRaw.clamp(0.0, 1.0);
        final hi = hiRaw.clamp(0.0, 1.0);
        const w = 0.16;
        final entryFade = clampedT < 0.08
            ? (clampedT / 0.08).clamp(0.0, 1.0)
            : 1.0;
        final loFade = loRaw < 0 ? ((loRaw + w) / w).clamp(0.0, 1.0) : 1.0;
        final hiFade = hiRaw > 1
            ? ((1.0 - hiRaw + w) / w).clamp(0.0, 1.0)
            : 1.0;
        final peakLo = Color.lerp(dim, bright, entryFade * loFade)!;
        final peakHi = Color.lerp(dim, bright, entryFade * hiFade)!;
        return LinearGradient(
          begin: begin,
          end: end,
          colors: [dim, peakLo, dim, peakHi, dim],
          stops: [
            (lo - w).clamp(0.0, 1.0),
            lo,
            anchor.clamp(lo, hi),
            hi,
            (hi + w).clamp(0.0, 1.0),
          ],
        );
    }
  }

  /// Paints a single row and its trailing gap using caller-owned scratch
  /// buffers (`linePaint`, `glowPaint`, and `scratchPath`).
  void paintRowWithScratch({
    required Canvas canvas,
    required Rect gutterRect,
    required MzTreeGuideDetails details,
    required Paint linePaint,
    required Paint glowPaint,
    required Path scratchPath,
    Shader? restingShader,
    Shader? glowShader,
    Shader? activeShader,
  }) => paintRowInputWithScratch(
    canvas: canvas,
    gutterRect: gutterRect,
    details: details,
    linePaint: linePaint,
    glowPaint: glowPaint,
    scratchPath: scratchPath,
    restingShader: restingShader,
    glowShader: glowShader,
    activeShader: activeShader,
  );

  /// Internal row & gap painter accepting either immutable [MzTreeGuideDetails]
  /// or the reusable [MzMutableTreeGuideInput] scratch holder.
  @internal
  void paintRowInputWithScratch({
    required Canvas canvas,
    required Rect gutterRect,
    required MzTreeGuideRowInput details,
    required Paint linePaint,
    required Paint glowPaint,
    required Path scratchPath,
    Shader? restingShader,
    Shader? glowShader,
    Shader? activeShader,
  }) {
    final info = details.info;
    final isVertical = details.axis == Axis.vertical;
    final isReversed = details.isReversed;
    final itemRect = details.itemRect;
    final mainTop = isVertical ? itemRect.top : itemRect.left;
    final mainBottom = isVertical ? itemRect.bottom : itemRect.right;
    final mainStart = isReversed ? mainBottom : mainTop;
    final mainEnd = isReversed ? mainTop : mainBottom;
    final mainDir = isReversed ? -1.0 : 1.0;
    final midMain = details.yForAnchor();
    final nextGap = details.nextGap;
    final gapEnd = isReversed ? mainTop - nextGap : mainBottom + nextGap;
    final nextInfo = details.nextInfo;

    final branchBounds = details.branchRect ?? itemRect;
    final bTop = isVertical ? branchBounds.top : branchBounds.left;
    final bBottom = isVertical ? branchBounds.bottom : branchBounds.right;
    final bOrigin = isReversed ? bBottom : bTop;
    final bSpan = math.max<double>(1, bBottom - bTop);
    final armSpan =
        info.depth > 0 &&
            style != MzTreeGuideStyle.rail &&
            style != MzTreeGuideStyle.thread
        ? (details.elbowEndX(info.depth) - details.xForLevel(info.depth - 1))
              .abs()
        : 0.0;
    final totalSpan = bSpan + armSpan;
    double sOfMain(double m) =>
        (((m - bOrigin) * mainDir) / totalSpan).clamp(0.0, 1.0);
    double sOfArm(double cornerMain, double dist) =>
        ((((cornerMain - bOrigin) * mainDir) + dist) / totalSpan).clamp(
          0.0,
          1.0,
        );

    if (style == MzTreeGuideStyle.thread) {
      _paintThreadItem(
        canvas: canvas,
        details: details,
        info: info,
        nextInfo: nextInfo,
        mainTop: mainTop,
        mainBottom: mainBottom,
        mainStart: mainStart,
        mainEnd: mainEnd,
        mainDir: mainDir,
        gapEnd: gapEnd,
        midMain: midMain,
        isVertical: isVertical,
        sOfMain: sOfMain,
        linePaint: linePaint,
        glowPaint: glowPaint,
        scratchPath: scratchPath,
        restingShader: restingShader,
        glowShader: glowShader,
        activeShader: activeShader,
      );
      if (info.depth == 0) return;
    }

    if (info.depth <= 0) {
      if (info.connectsToNext) {
        _paintVerticalThreadStem(
          canvas: canvas,
          details: details,
          level: 0,
          fromMain: (midMain + mainDir * anchorGap * 0.5).clamp(
            mainTop,
            mainBottom,
          ),
          toMain: mainEnd,
          gapToMain: nextGap > 0 ? gapEnd : null,
          mainDir: mainDir,
          isVertical: isVertical,
          sOfMain: sOfMain,
          linePaint: linePaint,
          glowPaint: glowPaint,
          scratchPath: scratchPath,
          restingShader: restingShader,
          glowShader: glowShader,
          activeShader: activeShader,
        );
      }
      return;
    }

    // 1. Ancestor continuation rails: 0 .. depth - 2 (and all 0 .. depth - 1
    // in rail mode).
    final railLimit = style == MzTreeGuideStyle.rail
        ? info.depth
        : info.depth - 1;
    for (var l = 0; l < railLimit; l++) {
      final hasRail =
          style == MzTreeGuideStyle.rail || info.hasAncestorLineAt(l);
      if (!hasRail) continue;
      final railCross = details.xForLevel(l);
      final bridgeGap =
          nextGap > 0 &&
          (nextInfo == null ||
              (style == MzTreeGuideStyle.rail
                  ? nextInfo.depth > l
                  : (nextInfo.hasAncestorLineAt(l) ||
                        nextInfo.depth - 1 == l)));
      final endMain = bridgeGap ? gapEnd : mainEnd;
      _strokeSegmentOrDashed(
        canvas: canvas,
        details: details,
        level: l,
        x1: railCross,
        y1: mainStart,
        x2: railCross,
        y2: endMain,
        s0: sOfMain(mainStart),
        s1: sOfMain(endMain),
        isVerticalAxis: isVertical,
        linePaint: linePaint,
        glowPaint: glowPaint,
        scratchPath: scratchPath,
        restingShader: restingShader,
        glowShader: glowShader,
        activeShader: activeShader,
      );
    }

    if (style == MzTreeGuideStyle.rail) return;

    // 2. Immediate parent elbow at level = depth - 1.
    final branchLevel = info.depth - 1;
    final lx = details.xForLevel(branchLevel);
    final tx = details.elbowEndX(info.depth);
    final useRounded = cornerRadius > 0;
    final isDashed = style == MzTreeGuideStyle.dashed;
    final curveSign = tx >= lx ? 1.0 : -1.0;

    if (useRounded) {
      final maxV = (midMain - mainStart).abs();
      final maxH = (tx - lx).abs();
      final r = math.min(cornerRadius, math.min(maxV, maxH));
      final cornerMain = midMain - mainDir * r;
      final bridge =
          !info.isLastSibling &&
          nextGap > 0 &&
          (nextInfo == null || nextInfo.depth >= info.depth);
      final vertEnd = info.isLastSibling
          ? midMain
          : (bridge ? gapEnd : mainEnd);
      Offset pt(double cross, double main) =>
          isVertical ? Offset(cross, main) : Offset(main, cross);

      scratchPath.reset();
      if (isDashed) {
        if (!info.isLastSibling) {
          _appendDashedSegment(
            scratchPath,
            pt(lx, mainStart),
            pt(lx, vertEnd),
            dashLength,
            dashGap,
            0,
          );
          if (r > 0) {
            final phase = _appendDashedQuadBezier(
              scratchPath,
              pt(lx, cornerMain),
              pt(lx, midMain),
              pt(lx + curveSign * r, midMain),
              dashLength,
              dashGap,
              0,
            );
            _appendDashedSegment(
              scratchPath,
              pt(lx + curveSign * r, midMain),
              pt(tx, midMain),
              dashLength,
              dashGap,
              phase,
            );
          } else {
            _appendDashedSegment(
              scratchPath,
              pt(lx, midMain),
              pt(tx, midMain),
              dashLength,
              dashGap,
              0,
            );
          }
        } else if (r > 0) {
          var phase = _appendDashedSegment(
            scratchPath,
            pt(lx, mainStart),
            pt(lx, cornerMain),
            dashLength,
            dashGap,
            0,
          );
          phase = _appendDashedQuadBezier(
            scratchPath,
            pt(lx, cornerMain),
            pt(lx, midMain),
            pt(lx + curveSign * r, midMain),
            dashLength,
            dashGap,
            phase,
          );
          _appendDashedSegment(
            scratchPath,
            pt(lx + curveSign * r, midMain),
            pt(tx, midMain),
            dashLength,
            dashGap,
            phase,
          );
        } else {
          final phase = _appendDashedSegment(
            scratchPath,
            pt(lx, mainStart),
            pt(lx, midMain),
            dashLength,
            dashGap,
            0,
          );
          _appendDashedSegment(
            scratchPath,
            pt(lx, midMain),
            pt(tx, midMain),
            dashLength,
            dashGap,
            phase,
          );
        }
      } else if (isVertical) {
        if (!info.isLastSibling) {
          scratchPath
            ..moveTo(lx, mainStart)
            ..lineTo(lx, vertEnd);
          if (r > 0) {
            scratchPath
              ..moveTo(lx, cornerMain)
              ..quadraticBezierTo(lx, midMain, lx + curveSign * r, midMain)
              ..lineTo(tx, midMain);
          } else {
            scratchPath
              ..moveTo(lx, midMain)
              ..lineTo(tx, midMain);
          }
        } else if (r > 0) {
          scratchPath
            ..moveTo(lx, mainStart)
            ..lineTo(lx, cornerMain)
            ..quadraticBezierTo(lx, midMain, lx + curveSign * r, midMain)
            ..lineTo(tx, midMain);
        } else {
          scratchPath
            ..moveTo(lx, mainStart)
            ..lineTo(lx, midMain)
            ..lineTo(tx, midMain);
        }
      } else {
        if (!info.isLastSibling) {
          scratchPath
            ..moveTo(mainStart, lx)
            ..lineTo(vertEnd, lx);
          if (r > 0) {
            scratchPath
              ..moveTo(cornerMain, lx)
              ..quadraticBezierTo(midMain, lx, midMain, lx + curveSign * r)
              ..lineTo(midMain, tx);
          } else {
            scratchPath
              ..moveTo(midMain, lx)
              ..lineTo(midMain, tx);
          }
        } else if (r > 0) {
          scratchPath
            ..moveTo(mainStart, lx)
            ..lineTo(cornerMain, lx)
            ..quadraticBezierTo(midMain, lx, midMain, lx + curveSign * r)
            ..lineTo(midMain, tx);
        } else {
          scratchPath
            ..moveTo(mainStart, lx)
            ..lineTo(midMain, lx)
            ..lineTo(midMain, tx);
        }
      }
      final state = _resolveLevelVisualState(
        details: details,
        level: branchLevel,
        linePaint: linePaint,
        glowPaint: glowPaint,
        restingShader: restingShader,
        glowShader: glowShader,
        activeShader: activeShader,
      );
      if (state.mode < 0) {
        _paintClippedOuterHalo(canvas, details, () {
          canvas.drawPath(scratchPath, glowPaint);
        });
      }
      if (linePaint.strokeWidth > 0) canvas.drawPath(scratchPath, linePaint);
      if (state.mode == 1) {
        canvas.drawPath(scratchPath, glowPaint);
      } else if (state.mode == 2) {
        _paintTravelingElbow(
          canvas: canvas,
          details: details,
          state: state,
          glowPaint: glowPaint,
          isDashed: isDashed,
          isLastSibling: info.isLastSibling,
          pt: pt,
          lx: lx,
          tx: tx,
          mainStart: mainStart,
          cornerMain: cornerMain,
          midMain: midMain,
          vertEnd: vertEnd,
          r: r,
          curveSign: curveSign,
          sOfMain: sOfMain,
          sOfArm: sOfArm,
        );
      }
      return;
    }

    // Solid or dashed orthogonal T/L branch.
    final bridge =
        !info.isLastSibling &&
        nextGap > 0 &&
        (nextInfo == null || nextInfo.depth >= info.depth);
    final vertEnd = info.isLastSibling ? midMain : (bridge ? gapEnd : mainEnd);

    _strokeSegmentOrDashed(
      canvas: canvas,
      details: details,
      level: branchLevel,
      x1: lx,
      y1: mainStart,
      x2: lx,
      y2: vertEnd,
      s0: sOfMain(mainStart),
      s1: sOfMain(vertEnd),
      isVerticalAxis: isVertical,
      linePaint: linePaint,
      glowPaint: glowPaint,
      scratchPath: scratchPath,
      restingShader: restingShader,
      glowShader: glowShader,
      activeShader: activeShader,
    );
    _strokeSegmentOrDashed(
      canvas: canvas,
      details: details,
      level: branchLevel,
      x1: lx,
      y1: midMain,
      x2: tx,
      y2: midMain,
      s0: sOfArm(midMain, 0),
      s1: sOfArm(midMain, (tx - lx).abs()),
      isVerticalAxis: isVertical,
      linePaint: linePaint,
      glowPaint: glowPaint,
      scratchPath: scratchPath,
      restingShader: restingShader,
      glowShader: glowShader,
      activeShader: activeShader,
    );
  }

  void _paintThreadItem({
    required Canvas canvas,
    required MzTreeGuideRowInput details,
    required MzTreeItemInfo info,
    required MzTreeItemInfo? nextInfo,
    required double mainTop,
    required double mainBottom,
    required double mainStart,
    required double mainEnd,
    required double mainDir,
    required double gapEnd,
    required double midMain,
    required bool isVertical,
    required double Function(double) sOfMain,
    required Paint linePaint,
    required Paint glowPaint,
    required Path scratchPath,
    Shader? restingShader,
    Shader? glowShader,
    Shader? activeShader,
  }) {
    final level = info.depth;
    final halfGap = anchorGap * 0.5;
    if (info.connectsToPrevious) {
      final prevEnd = (midMain - mainDir * halfGap).clamp(mainTop, mainBottom);
      if (mainDir > 0 ? prevEnd > mainStart : prevEnd < mainStart) {
        _paintVerticalThreadStem(
          canvas: canvas,
          details: details,
          level: level,
          fromMain: mainStart,
          toMain: prevEnd,
          gapToMain: null,
          mainDir: mainDir,
          isVertical: isVertical,
          sOfMain: sOfMain,
          linePaint: linePaint,
          glowPaint: glowPaint,
          scratchPath: scratchPath,
          restingShader: restingShader,
          glowShader: glowShader,
          activeShader: activeShader,
        );
      }
    }
    if (info.connectsToNext) {
      final nextStart = (midMain + mainDir * halfGap).clamp(
        mainTop,
        mainBottom,
      );
      final bridgeGap =
          details.nextGap > 0 &&
          (nextInfo == null || nextInfo.connectsToPrevious);
      _paintVerticalThreadStem(
        canvas: canvas,
        details: details,
        level: level,
        fromMain: nextStart,
        toMain: mainEnd,
        gapToMain: bridgeGap ? gapEnd : null,
        mainDir: mainDir,
        isVertical: isVertical,
        sOfMain: sOfMain,
        linePaint: linePaint,
        glowPaint: glowPaint,
        scratchPath: scratchPath,
        restingShader: restingShader,
        glowShader: glowShader,
        activeShader: activeShader,
      );
    }
  }

  void _paintVerticalThreadStem({
    required Canvas canvas,
    required MzTreeGuideRowInput details,
    required int level,
    required double fromMain,
    required double toMain,
    required double? gapToMain,
    required double mainDir,
    required bool isVertical,
    required double Function(double) sOfMain,
    required Paint linePaint,
    required Paint glowPaint,
    required Path scratchPath,
    Shader? restingShader,
    Shader? glowShader,
    Shader? activeShader,
  }) {
    final cross = details.xForLevel(level);
    if (mainDir > 0 ? toMain > fromMain : toMain < fromMain) {
      _strokeSegmentOrDashed(
        canvas: canvas,
        details: details,
        level: level,
        x1: cross,
        y1: fromMain,
        x2: cross,
        y2: toMain,
        s0: sOfMain(fromMain),
        s1: sOfMain(toMain),
        isVerticalAxis: isVertical,
        linePaint: linePaint,
        glowPaint: glowPaint,
        scratchPath: scratchPath,
        restingShader: restingShader,
        glowShader: glowShader,
        activeShader: activeShader,
      );
    }
    if (gapToMain != null &&
        (mainDir > 0 ? gapToMain > toMain : gapToMain < toMain)) {
      _strokeSegmentOrDashed(
        canvas: canvas,
        details: details,
        level: level,
        x1: cross,
        y1: toMain,
        x2: cross,
        y2: gapToMain,
        s0: sOfMain(toMain),
        s1: sOfMain(gapToMain),
        isVerticalAxis: isVertical,
        linePaint: linePaint,
        glowPaint: glowPaint,
        scratchPath: scratchPath,
        restingShader: restingShader,
        glowShader: glowShader,
        activeShader: activeShader,
      );
    }
  }

  void _strokeSegmentOrDashed({
    required Canvas canvas,
    required MzTreeGuideRowInput details,
    required int level,
    required double x1,
    required double y1,
    required double x2,
    required double y2,
    required double s0,
    required double s1,
    required bool isVerticalAxis,
    required Paint linePaint,
    required Paint glowPaint,
    required Path scratchPath,
    Shader? restingShader,
    Shader? glowShader,
    Shader? activeShader,
  }) {
    final p1 = isVerticalAxis ? Offset(x1, y1) : Offset(y1, x1);
    final p2 = isVerticalAxis ? Offset(x2, y2) : Offset(y2, x2);
    final state = _resolveLevelVisualState(
      details: details,
      level: level,
      linePaint: linePaint,
      glowPaint: glowPaint,
      restingShader: restingShader,
      glowShader: glowShader,
      activeShader: activeShader,
    );
    if (style == MzTreeGuideStyle.dashed) {
      scratchPath.reset();
      _appendDashedLine(scratchPath, p1, p2, dashLength, dashGap);
      if (state.mode < 0) {
        _paintClippedOuterHalo(canvas, details, () {
          canvas.drawPath(scratchPath, glowPaint);
        });
      }
      if (linePaint.strokeWidth > 0) canvas.drawPath(scratchPath, linePaint);
      if (state.mode == 1) {
        canvas.drawPath(scratchPath, glowPaint);
      } else if (state.mode == 2) {
        _paintTravelingDashedSegment(
          canvas: canvas,
          details: details,
          state: state,
          glowPaint: glowPaint,
          p1: p1,
          p2: p2,
          s0: s0,
          s1: s1,
          phase: 0,
        );
      }
      return;
    }
    if (state.mode < 0) {
      _paintClippedOuterHalo(canvas, details, () {
        canvas.drawLine(p1, p2, glowPaint);
      });
    }
    if (linePaint.strokeWidth > 0) canvas.drawLine(p1, p2, linePaint);
    if (state.mode == 1) {
      canvas.drawLine(p1, p2, glowPaint);
    } else if (state.mode == 2) {
      _paintTravelingSegment(
        canvas: canvas,
        details: details,
        state: state,
        glowPaint: glowPaint,
        p1: p1,
        p2: p2,
        s0: s0,
        s1: s1,
      );
    }
  }

  static void _paintClippedOuterHalo(
    Canvas canvas,
    MzTreeGuideRowInput details,
    VoidCallback paint,
  ) {
    final g = details.gutterRect;
    final clip = details.axis == Axis.vertical
        ? (details.isReversed
              ? Rect.fromLTRB(
                  g.left,
                  g.top - details.nextGap,
                  g.right,
                  g.bottom,
                )
              : Rect.fromLTRB(
                  g.left,
                  g.top,
                  g.right,
                  g.bottom + details.nextGap,
                ))
        : (details.isReversed
              ? Rect.fromLTRB(
                  g.left - details.nextGap,
                  g.top,
                  g.right,
                  g.bottom,
                )
              : Rect.fromLTRB(
                  g.left,
                  g.top,
                  g.right + details.nextGap,
                  g.bottom,
                ));
    canvas
      ..save()
      ..clipRect(clip);
    paint();
    canvas.restore();
  }

  static Color _defaultCometColor(Color base) {
    final r = base.r;
    final g = base.g;
    final b = base.b;
    final maxC = math.max(r, math.max(g, b));
    final minC = math.min(r, math.min(g, b));
    final d = maxC - minC;
    final l = (maxC + minC) * 0.5;
    final s = d == 0.0 ? 0.0 : d / (1.0 - (2.0 * l - 1.0).abs());
    var h = 0.0;
    if (d != 0.0) {
      if (maxC == r) {
        h = 60.0 * (((g - b) / d) % 6.0);
      } else if (maxC == g) {
        h = 60.0 * (((b - r) / d) + 2.0);
      } else {
        h = 60.0 * (((r - g) / d) + 4.0);
      }
      if (h < 0.0) h += 360.0;
    }
    final newS = (s + 0.25).clamp(0.65, 1.0);
    final newL = l > 0.65 ? 0.42 : (l + 0.16).clamp(0.45, 0.68);
    final c = (1.0 - (2.0 * newL - 1.0).abs()) * newS;
    final x = c * (1.0 - ((h / 60.0) % 2.0 - 1.0).abs());
    final m = newL - c * 0.5;
    final (r1, g1, b1) = switch ((h ~/ 60) % 6) {
      0 => (c, x, 0.0),
      1 => (x, c, 0.0),
      2 => (0.0, c, x),
      3 => (0.0, x, c),
      4 => (x, 0.0, c),
      _ => (c, 0.0, x),
    };
    return Color.from(
      alpha: base.a,
      red: (r1 + m).clamp(0.0, 1.0),
      green: (g1 + m).clamp(0.0, 1.0),
      blue: (b1 + m).clamp(0.0, 1.0),
    );
  }

  // Resolves stroke paints for level and returns glow mode & resolved
  // traveling colors: 0 = no glow pass, 1 = shader/pulse in-line overlay on
  // top of linePaint, 2 = progressive path-traveling effect (comet, trace,
  // beam), -1 = opt-in outer/blurred halo clipped beneath linePaint.
  ({
    int mode,
    Color activeColor,
    Color glowColor,
    double width,
    StrokeCap cap,
    Shader? activeShader,
  })
  _resolveLevelVisualState({
    required MzTreeGuideRowInput details,
    required int level,
    required Paint linePaint,
    required Paint glowPaint,
    Shader? restingShader,
    Shader? glowShader,
    Shader? activeShader,
  }) {
    final levelHighlighted = details.isLevelHighlighted(level);
    final levelHovered =
        (details.hoveredIndex == details.index &&
            details.hoveredLevel == level) ||
        (levelHighlighted && details.isBranchHovered);
    final levelActive =
        (details.activeIndex == details.index &&
            details.activeLevel == level) ||
        (levelHighlighted && details.isBranchActive);

    final baseWidth = style == MzTreeGuideStyle.rail
        ? (railWidth ?? strokeWidth)
        : strokeWidth;
    var resolvedWidth = baseWidth;
    var resolvedColor = color;
    var resolvedShader = restingShader;

    if (levelActive) {
      resolvedColor = activeColor ?? highlight?.color ?? hoverColor ?? color;
      resolvedWidth = activeStrokeWidth ?? highlight?.strokeWidth ?? baseWidth;
      resolvedShader =
          activeShader ??
          (activeColor == null && highlight?.color == null
              ? restingShader
              : null);
    } else if (levelHovered) {
      resolvedColor = hoverColor ?? highlight?.color ?? activeColor ?? color;
      resolvedWidth = hoverStrokeWidth ?? highlight?.strokeWidth ?? baseWidth;
      resolvedShader =
          activeShader ??
          (hoverColor == null && highlight?.color == null
              ? restingShader
              : null);
    }

    final strokeCap = style == MzTreeGuideStyle.rail
        ? StrokeCap.butt
        : StrokeCap.round;

    final hl = highlight;
    var glowMode = 0;
    var effectiveGlowWidth = resolvedWidth;
    var resolvedGlowColor = resolvedColor;
    var resolvedActiveColor = resolvedColor;
    var resolvedActiveShader = resolvedShader;
    var baseLineColor = resolvedColor;
    var baseLineShader = resolvedShader;
    var baseLineWidth = resolvedWidth;

    final traceGlow =
        hl != null &&
        ((levelActive && (hl.traceOnActive || hl.alwaysGlowWhen != null)) ||
            (levelHovered && hl.traceOnHover) ||
            (levelHighlighted && !levelActive && !levelHovered));
    if (traceGlow) {
      if (!levelActive && !levelHovered) {
        if (hl.color case final c?) resolvedActiveColor = c;
        if (hl.strokeWidth case final sw?) resolvedWidth = sw;
      }
      if (activeShader != null) resolvedActiveShader = activeShader;
      baseLineColor = resolvedActiveColor;
      baseLineShader = resolvedActiveShader;
      baseLineWidth = resolvedWidth;
      effectiveGlowWidth = hl.glowWidth ?? resolvedWidth;
      resolvedGlowColor =
          hl.glowColor ?? _defaultCometColor(resolvedActiveColor);

      if (effectiveGlowWidth > 0) {
        final isOuterHalo =
            hl.blurRadius > 0 || effectiveGlowWidth > resolvedWidth + 0.01;
        if (isOuterHalo) {
          glowMode = -1;
          final baseGlow =
              hl.glowColor ?? resolvedActiveColor.withValues(alpha: 0.45);
          glowPaint
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..strokeWidth = effectiveGlowWidth
            ..color = glowShader != null ? const Color(0xFFFFFFFF) : baseGlow
            ..shader = glowShader;
          if (hl.blurRadius <= 0) {
            glowPaint.maskFilter = null;
          } else {
            final sigma = hl.blurRadius * 0.57735 + 0.5;
            final desired = MaskFilter.blur(BlurStyle.normal, sigma);
            if (glowPaint.maskFilter != desired) glowPaint.maskFilter = desired;
          }
        } else if (hl.duration > Duration.zero) {
          if (hl.effectBuilder != null) {
            glowMode = 2;
          } else if (hl.glowGradient != null && glowShader != null) {
            glowMode = 1;
            glowPaint
              ..style = PaintingStyle.stroke
              ..strokeCap = strokeCap
              ..strokeJoin = StrokeJoin.round
              ..strokeWidth = effectiveGlowWidth
              ..color = const Color(0xFFFFFFFF)
              ..shader = glowShader
              ..maskFilter = null;
          } else if (hl.effect == MzTreeGlowEffect.pulse) {
            glowMode = 1;
            final wave =
                0.5 - 0.5 * math.cos(details.glowProgress * 2 * math.pi);
            glowPaint
              ..style = PaintingStyle.stroke
              ..strokeCap = strokeCap
              ..strokeJoin = StrokeJoin.round
              ..strokeWidth = effectiveGlowWidth
              ..color = resolvedGlowColor.withValues(
                alpha: (resolvedGlowColor.a * wave).clamp(0.0, 1.0),
              )
              ..shader = null
              ..maskFilter = null;
          } else {
            // Progressive path-traveling effect (`comet`, `trace`, `beam`).
            glowMode = 2;
            if (hl.effect == MzTreeGlowEffect.trace) {
              // Base wire stays resting; traced active wire advances over it.
              baseLineColor = color;
              baseLineShader = restingShader;
              baseLineWidth = baseWidth;
            }
          }
        }
      }
    }

    linePaint
      ..style = PaintingStyle.stroke
      ..strokeCap = strokeCap
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = baseLineWidth
      ..color = baseLineShader != null ? const Color(0xFFFFFFFF) : baseLineColor
      ..shader = baseLineShader;

    return (
      mode: glowMode,
      activeColor: resolvedActiveColor,
      glowColor: resolvedGlowColor,
      width: effectiveGlowWidth,
      cap: strokeCap,
      activeShader: resolvedActiveShader,
    );
  }

  void _paintTravelingElbow({
    required Canvas canvas,
    required MzTreeGuideRowInput details,
    required ({
      int mode,
      Color activeColor,
      Color glowColor,
      double width,
      StrokeCap cap,
      Shader? activeShader,
    })
    state,
    required Paint glowPaint,
    required bool isDashed,
    required bool isLastSibling,
    required Offset Function(double cross, double main) pt,
    required double lx,
    required double tx,
    required double mainStart,
    required double cornerMain,
    required double midMain,
    required double vertEnd,
    required double r,
    required double curveSign,
    required double Function(double) sOfMain,
    required double Function(double, double) sOfArm,
  }) {
    final arcLen = 1.5707963267948966 * r;
    final straightArm = math.max<double>(0, (tx - lx).abs() - r);

    void paintSeg(Offset a, Offset b, double s0, double s1, double phase) {
      if (isDashed) {
        _paintTravelingDashedSegment(
          canvas: canvas,
          details: details,
          state: state,
          glowPaint: glowPaint,
          p1: a,
          p2: b,
          s0: s0,
          s1: s1,
          phase: phase,
        );
      } else {
        _paintTravelingSegment(
          canvas: canvas,
          details: details,
          state: state,
          glowPaint: glowPaint,
          p1: a,
          p2: b,
          s0: s0,
          s1: s1,
        );
      }
    }

    double paintQuad(
      Offset p0,
      Offset p1,
      Offset p2,
      double cornerM,
      double initialPhase,
    ) {
      const steps = 6;
      var prev = p0;
      var curPhase = initialPhase;
      for (var i = 1; i <= steps; i++) {
        final f = i / steps;
        final inv = 1.0 - f;
        final next = Offset(
          inv * inv * p0.dx + 2 * inv * f * p1.dx + f * f * p2.dx,
          inv * inv * p0.dy + 2 * inv * f * p1.dy + f * f * p2.dy,
        );
        final segS0 = sOfArm(cornerM, (i - 1) / steps * arcLen);
        final segS1 = sOfArm(cornerM, i / steps * arcLen);
        if (isDashed) {
          curPhase = _paintTravelingDashedSegment(
            canvas: canvas,
            details: details,
            state: state,
            glowPaint: glowPaint,
            p1: prev,
            p2: next,
            s0: segS0,
            s1: segS1,
            phase: curPhase,
          );
        } else {
          _paintTravelingSegment(
            canvas: canvas,
            details: details,
            state: state,
            glowPaint: glowPaint,
            p1: prev,
            p2: next,
            s0: segS0,
            s1: segS1,
          );
        }
        prev = next;
      }
      return curPhase;
    }

    if (!isLastSibling) {
      paintSeg(
        pt(lx, mainStart),
        pt(lx, vertEnd),
        sOfMain(mainStart),
        sOfMain(vertEnd),
        0,
      );
      if (r > 0) {
        final phase = paintQuad(
          pt(lx, cornerMain),
          pt(lx, midMain),
          pt(lx + curveSign * r, midMain),
          cornerMain,
          0,
        );
        paintSeg(
          pt(lx + curveSign * r, midMain),
          pt(tx, midMain),
          sOfArm(cornerMain, arcLen),
          sOfArm(cornerMain, arcLen + straightArm),
          phase,
        );
      } else {
        paintSeg(
          pt(lx, midMain),
          pt(tx, midMain),
          sOfArm(midMain, 0),
          sOfArm(midMain, (tx - lx).abs()),
          0,
        );
      }
    } else if (r > 0) {
      var phase = 0.0;
      if (isDashed) {
        phase = _paintTravelingDashedSegment(
          canvas: canvas,
          details: details,
          state: state,
          glowPaint: glowPaint,
          p1: pt(lx, mainStart),
          p2: pt(lx, cornerMain),
          s0: sOfMain(mainStart),
          s1: sOfMain(cornerMain),
          phase: 0,
        );
      } else {
        _paintTravelingSegment(
          canvas: canvas,
          details: details,
          state: state,
          glowPaint: glowPaint,
          p1: pt(lx, mainStart),
          p2: pt(lx, cornerMain),
          s0: sOfMain(mainStart),
          s1: sOfMain(cornerMain),
        );
      }
      phase = paintQuad(
        pt(lx, cornerMain),
        pt(lx, midMain),
        pt(lx + curveSign * r, midMain),
        cornerMain,
        phase,
      );
      paintSeg(
        pt(lx + curveSign * r, midMain),
        pt(tx, midMain),
        sOfArm(cornerMain, arcLen),
        sOfArm(cornerMain, arcLen + straightArm),
        phase,
      );
    } else {
      var phase = 0.0;
      if (isDashed) {
        phase = _paintTravelingDashedSegment(
          canvas: canvas,
          details: details,
          state: state,
          glowPaint: glowPaint,
          p1: pt(lx, mainStart),
          p2: pt(lx, midMain),
          s0: sOfMain(mainStart),
          s1: sOfMain(midMain),
          phase: 0,
        );
      } else {
        _paintTravelingSegment(
          canvas: canvas,
          details: details,
          state: state,
          glowPaint: glowPaint,
          p1: pt(lx, mainStart),
          p2: pt(lx, midMain),
          s0: sOfMain(mainStart),
          s1: sOfMain(midMain),
        );
      }
      paintSeg(
        pt(lx, midMain),
        pt(tx, midMain),
        sOfArm(midMain, 0),
        sOfArm(midMain, (tx - lx).abs()),
        phase,
      );
    }
  }

  double _paintTravelingDashedSegment({
    required Canvas canvas,
    required MzTreeGuideRowInput details,
    required ({
      int mode,
      Color activeColor,
      Color glowColor,
      double width,
      StrokeCap cap,
      Shader? activeShader,
    })
    state,
    required Paint glowPaint,
    required Offset p1,
    required Offset p2,
    required double s0,
    required double s1,
    required double phase,
  }) {
    final dx = p2.dx - p1.dx;
    final dy = p2.dy - p1.dy;
    final total = math.sqrt(dx * dx + dy * dy);
    if (!total.isFinite || total <= 0.001) return phase;
    final period = dashLength + dashGap;
    if (!period.isFinite ||
        period <= 0.001 ||
        dashGap <= 0.001 ||
        total / period > 4096) {
      _paintTravelingSegment(
        canvas: canvas,
        details: details,
        state: state,
        glowPaint: glowPaint,
        p1: p1,
        p2: p2,
        s0: s0,
        s1: s1,
      );
      return 0;
    }
    final ux = dx / total;
    final uy = dy / total;
    final ds = s1 - s0;
    var pos = 0.0;
    var curPhase = phase % period;
    while (pos < total) {
      if (curPhase < dashLength) {
        final step = math.min(dashLength - curPhase, total - pos);
        final f0 = pos / total;
        final f1 = (pos + step) / total;
        _paintTravelingSegment(
          canvas: canvas,
          details: details,
          state: state,
          glowPaint: glowPaint,
          p1: Offset(p1.dx + ux * pos, p1.dy + uy * pos),
          p2: Offset(p1.dx + ux * (pos + step), p1.dy + uy * (pos + step)),
          s0: s0 + ds * f0,
          s1: s0 + ds * f1,
        );
        pos += step;
        curPhase = (curPhase + step) % period;
      } else {
        final step = math.min(period - curPhase, total - pos);
        pos += step;
        curPhase = (curPhase + step) % period;
      }
    }
    return curPhase;
  }

  void _paintTravelingSegment({
    required Canvas canvas,
    required MzTreeGuideRowInput details,
    required ({
      int mode,
      Color activeColor,
      Color glowColor,
      double width,
      StrokeCap cap,
      Shader? activeShader,
    })
    state,
    required Paint glowPaint,
    required Offset p1,
    required Offset p2,
    required double s0,
    required double s1,
  }) {
    final hl = highlight;
    if (hl == null) return;
    final t = details.glowProgress;
    final segDist = (p2 - p1).distance;
    if (!t.isFinite || !segDist.isFinite || segDist <= 0.001) return;
    final dir = hl.direction;
    final effect = hl.effect;
    final len = hl.pulseLength;
    final rawAnchor = details.glowAnchorRatio.isFinite
        ? details.glowAnchorRatio
        : 0.5;
    final anchor = (details.isReversed ? 1.0 - rawAnchor : rawAnchor).clamp(
      0.0,
      1.0,
    );
    final segSpan = s1 - s0;

    Offset atS(double s) {
      if (segSpan.abs() <= 1e-6) return p1;
      final u = ((s - s0) / segSpan).clamp(0.0, 1.0);
      return Offset(p1.dx + (p2.dx - p1.dx) * u, p1.dy + (p2.dy - p1.dy) * u);
    }

    void drawGradedWindow(
      double winStart,
      double winEnd,
      double Function(double s) intensityOf,
      Color baseColor,
    ) {
      final a = math.max(s0, winStart);
      final b = math.min(s1, winEnd);
      if (b <= a + 1e-6) return;
      final qA = atS(a);
      final qB = atS(b);
      final dist = (qB - qA).distance;
      if (!dist.isFinite || dist <= 0.001) return;
      final steps = math.max(2, (dist / 6.0).ceil()).clamp(2, 8);
      glowPaint
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = state.width
        ..shader = null
        ..maskFilter = null;
      for (var k = 0; k < steps; k++) {
        final f0 = k / steps;
        final f1 = (k + 1) / steps;
        final sMid = a + (b - a) * (f0 + f1) * 0.5;
        final intensity = intensityOf(sMid).clamp(0.0, 1.0);
        if (intensity <= 0.01) continue;
        final m0 = Offset(
          qA.dx + (qB.dx - qA.dx) * f0,
          qA.dy + (qB.dy - qA.dy) * f0,
        );
        final m1 = Offset(
          qA.dx + (qB.dx - qA.dx) * f1,
          qA.dy + (qB.dy - qA.dy) * f1,
        );
        glowPaint
          ..strokeCap = (k == 0 || k == steps - 1) ? state.cap : StrokeCap.butt
          ..color = baseColor.withValues(
            alpha: (baseColor.a * intensity).clamp(0.0, 1.0),
          );
        canvas.drawLine(m0, m1, glowPaint);
      }
    }

    if (hl.effectBuilder case final builder?) {
      final steps = math.max(2, (segDist / 6.0).ceil()).clamp(2, 8);
      final biSpan = math.max<double>(0.001, math.max(anchor, 1.0 - anchor));
      glowPaint
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = state.width
        ..shader = null
        ..maskFilter = null;
      for (var k = 0; k < steps; k++) {
        final f0 = k / steps;
        final f1 = (k + 1) / steps;
        final sMid = s0 + segSpan * (f0 + f1) * 0.5;
        final pos = switch (dir) {
          MzTreeGlowDirection.parentToChild => sMid.clamp(0.0, 1.0),
          MzTreeGlowDirection.childToParent => (1.0 - sMid).clamp(0.0, 1.0),
          MzTreeGlowDirection.bidirectional =>
            ((sMid - anchor).abs() / biSpan).clamp(0.0, 1.0),
        };
        final c = builder(pos, t);
        if (c == null || c.a <= 0.01) continue;
        final m0 = Offset(
          p1.dx + (p2.dx - p1.dx) * f0,
          p1.dy + (p2.dy - p1.dy) * f0,
        );
        final m1 = Offset(
          p1.dx + (p2.dx - p1.dx) * f1,
          p1.dy + (p2.dy - p1.dy) * f1,
        );
        glowPaint
          ..strokeCap = (k == 0 || k == steps - 1) ? state.cap : StrokeCap.butt
          ..color = c;
        canvas.drawLine(m0, m1, glowPaint);
      }
      return;
    }

    if (effect == MzTreeGlowEffect.trace) {
      // 1. Draw the traced active wire from start up to the advancing head.
      void drawTracedWire(double wStart, double wEnd) {
        final a = math.max(s0, wStart);
        final b = math.min(s1, wEnd);
        if (b <= a + 1e-6) return;
        glowPaint
          ..style = PaintingStyle.stroke
          ..strokeCap = state.cap
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = state.width
          ..color = state.activeShader != null
              ? const Color(0xFFFFFFFF)
              : state.activeColor
          ..shader = state.activeShader
          ..maskFilter = null;
        canvas.drawLine(atS(a), atS(b), glowPaint);
      }

      final tipLen = len * 0.55;
      final tipFade = (!hl.repeat && t > 0.9)
          ? ((1.0 - t) / 0.1).clamp(0.0, 1.0)
          : (t < 0.05 ? (t / 0.05).clamp(0.0, 1.0) : 1.0);
      switch (dir) {
        case MzTreeGlowDirection.parentToChild:
          drawTracedWire(0, t);
          if (tipFade > 0.01) {
            drawGradedWindow(t - tipLen, t, (s) {
              final f = ((s - (t - tipLen)) / tipLen).clamp(0.0, 1.0);
              return f * f * tipFade;
            }, state.glowColor);
          }
        case MzTreeGlowDirection.childToParent:
          final head = 1.0 - t;
          drawTracedWire(head, 1);
          if (tipFade > 0.01) {
            drawGradedWindow(head, head + tipLen, (s) {
              final f = (((head + tipLen) - s) / tipLen).clamp(0.0, 1.0);
              return f * f * tipFade;
            }, state.glowColor);
          }
        case MzTreeGlowDirection.bidirectional:
          final d = t * math.max(anchor, 1.0 - anchor);
          final lo = (anchor - d).clamp(0.0, 1.0);
          final hi = (anchor + d).clamp(0.0, 1.0);
          drawTracedWire(lo, hi);
          if (tipFade > 0.01) {
            drawGradedWindow(lo, math.min(anchor, lo + tipLen), (s) {
              final f = (((lo + tipLen) - s) / tipLen).clamp(0.0, 1.0);
              return f * f * tipFade;
            }, state.glowColor);
            drawGradedWindow(math.max(anchor, hi - tipLen), hi, (s) {
              final f = ((s - (hi - tipLen)) / tipLen).clamp(0.0, 1.0);
              return f * f * tipFade;
            }, state.glowColor);
          }
      }
      return;
    }

    final entryFade = t < 0.04 ? (t / 0.04).clamp(0.0, 1.0) : 1.0;
    if (effect == MzTreeGlowEffect.comet) {
      switch (dir) {
        case MzTreeGlowDirection.parentToChild:
          final head = lerpDouble(0.0, 1.0 + len, t)!;
          final tail = head - len;
          drawGradedWindow(tail, head, (s) {
            final f = ((s - tail) / len).clamp(0.0, 1.0);
            return f * f * entryFade;
          }, state.glowColor);
        case MzTreeGlowDirection.childToParent:
          final head = lerpDouble(1.0, -len, t)!;
          final tail = head + len;
          drawGradedWindow(head, tail, (s) {
            final f = ((tail - s) / len).clamp(0.0, 1.0);
            return f * f * entryFade;
          }, state.glowColor);
        case MzTreeGlowDirection.bidirectional:
          final upHead = lerpDouble(anchor, -len, t)!;
          final upTail = math.min(anchor, upHead + len);
          drawGradedWindow(upHead, upTail, (s) {
            final f = (((upHead + len) - s) / len).clamp(0.0, 1.0);
            return f * f * entryFade;
          }, state.glowColor);
          final downHead = lerpDouble(anchor, 1.0 + len, t)!;
          final downTail = math.max(anchor, downHead - len);
          drawGradedWindow(downTail, downHead, (s) {
            final f = ((s - (downHead - len)) / len).clamp(0.0, 1.0);
            return f * f * entryFade;
          }, state.glowColor);
      }
      return;
    }

    // MzTreeGlowEffect.beam: crisp symmetric bead gliding along the path.
    final half = len * 0.5;
    double bell(double s, double c) {
      final d = ((s - c) / half).abs().clamp(0.0, 1.0);
      final inv = 1.0 - d * d;
      return inv * inv * entryFade;
    }

    switch (dir) {
      case MzTreeGlowDirection.parentToChild:
        final c = lerpDouble(-half, 1.0 + half, t)!;
        drawGradedWindow(
          c - half,
          c + half,
          (s) => bell(s, c),
          state.glowColor,
        );
      case MzTreeGlowDirection.childToParent:
        final c = lerpDouble(1.0 + half, -half, t)!;
        drawGradedWindow(
          c - half,
          c + half,
          (s) => bell(s, c),
          state.glowColor,
        );
      case MzTreeGlowDirection.bidirectional:
        final upC = lerpDouble(anchor, -half, t)!;
        drawGradedWindow(
          upC - half,
          math.min(anchor, upC + half),
          (s) => bell(s, upC),
          state.glowColor,
        );
        final downC = lerpDouble(anchor, 1.0 + half, t)!;
        drawGradedWindow(
          math.max(anchor, downC - half),
          downC + half,
          (s) => bell(s, downC),
          state.glowColor,
        );
    }
  }

  static void _appendDashedLine(
    Path path,
    Offset p1,
    Offset p2,
    double dashLength,
    double dashGap,
  ) {
    _appendDashedSegment(path, p1, p2, dashLength, dashGap, 0);
  }

  static double _appendDashedSegment(
    Path path,
    Offset p1,
    Offset p2,
    double dashLength,
    double dashGap,
    double phase,
  ) {
    final dx = p2.dx - p1.dx;
    final dy = p2.dy - p1.dy;
    final total = math.sqrt(dx * dx + dy * dy);
    if (!total.isFinite || total <= 0.001) return phase;
    final period = dashLength + dashGap;
    if (!period.isFinite ||
        period <= 0.001 ||
        dashGap <= 0.001 ||
        total / period > 4096) {
      path
        ..moveTo(p1.dx, p1.dy)
        ..lineTo(p2.dx, p2.dy);
      return 0;
    }
    final ux = dx / total;
    final uy = dy / total;
    var pos = 0.0;
    var curPhase = phase % period;
    while (pos < total) {
      if (curPhase < dashLength) {
        final remDash = dashLength - curPhase;
        final step = math.min(remDash, total - pos);
        path
          ..moveTo(p1.dx + ux * pos, p1.dy + uy * pos)
          ..lineTo(p1.dx + ux * (pos + step), p1.dy + uy * (pos + step));
        pos += step;
        curPhase = (curPhase + step) % period;
      } else {
        final remGap = period - curPhase;
        final step = math.min(remGap, total - pos);
        pos += step;
        curPhase = (curPhase + step) % period;
      }
    }
    return curPhase;
  }

  static double _appendDashedQuadBezier(
    Path path,
    Offset p0,
    Offset p1,
    Offset p2,
    double dashLength,
    double dashGap,
    double phase,
  ) {
    const steps = 6;
    var prev = p0;
    var curPhase = phase;
    for (var i = 1; i <= steps; i++) {
      final t = i / steps;
      final inv = 1.0 - t;
      final next = Offset(
        inv * inv * p0.dx + 2 * inv * t * p1.dx + t * t * p2.dx,
        inv * inv * p0.dy + 2 * inv * t * p1.dy + t * t * p2.dy,
      );
      curPhase = _appendDashedSegment(
        path,
        prev,
        next,
        dashLength,
        dashGap,
        curPhase,
      );
      prev = next;
    }
    return curPhase;
  }

  /// Linearly interpolates between [a] and [b] at fraction [t].
  ///
  /// When [a] or [b] is `null`, the non-null endpoint fades its colors,
  /// gradients, stroke widths, rail width, and [highlight] in from or out to
  /// transparent and zero.
  static MzTreeGuides? lerp(MzTreeGuides? a, MzTreeGuides? b, double t) {
    if (identical(a, b) || (a == null && b == null)) return a;
    if (!t.isFinite) return t.isNaN || t < 0 ? a : b;
    if (t == 0.0) return a;
    if (t == 1.0) return b;
    if (a == null) {
      final bVal = b!;
      return bVal.copyWith(
        color: Color.lerp(bVal.color.withAlpha(0), bVal.color, t),
        gradient: Gradient.lerp(null, bVal.gradient, t),
        hoverColor: Color.lerp(
          bVal.hoverColor?.withAlpha(0),
          bVal.hoverColor,
          t,
        ),
        hoverGradient: Gradient.lerp(null, bVal.hoverGradient, t),
        activeColor: Color.lerp(
          bVal.activeColor?.withAlpha(0),
          bVal.activeColor,
          t,
        ),
        activeGradient: Gradient.lerp(null, bVal.activeGradient, t),
        strokeWidth:
            _lerpNonNegative(0, bVal.strokeWidth, t) ?? bVal.strokeWidth,
        hoverStrokeWidth: bVal.hoverStrokeWidth == null
            ? null
            : _lerpNonNegative(0, bVal.hoverStrokeWidth, t),
        activeStrokeWidth: bVal.activeStrokeWidth == null
            ? null
            : _lerpNonNegative(0, bVal.activeStrokeWidth, t),
        railWidth: bVal.railWidth == null
            ? null
            : _lerpNonNegative(0, bVal.railWidth, t),
        highlight: MzTreeGuideHighlight.lerp(null, bVal.highlight, t),
      );
    }
    if (b == null) {
      return a.copyWith(
        color: Color.lerp(a.color, a.color.withAlpha(0), t),
        gradient: Gradient.lerp(a.gradient, null, t),
        hoverColor: Color.lerp(a.hoverColor, a.hoverColor?.withAlpha(0), t),
        hoverGradient: Gradient.lerp(a.hoverGradient, null, t),
        activeColor: Color.lerp(a.activeColor, a.activeColor?.withAlpha(0), t),
        activeGradient: Gradient.lerp(a.activeGradient, null, t),
        strokeWidth: _lerpNonNegative(a.strokeWidth, 0, t) ?? a.strokeWidth,
        hoverStrokeWidth: a.hoverStrokeWidth == null
            ? null
            : _lerpNonNegative(a.hoverStrokeWidth, 0, t),
        activeStrokeWidth: a.activeStrokeWidth == null
            ? null
            : _lerpNonNegative(a.activeStrokeWidth, 0, t),
        railWidth: a.railWidth == null
            ? null
            : _lerpNonNegative(a.railWidth, 0, t),
        highlight: MzTreeGuideHighlight.lerp(a.highlight, null, t),
      );
    }
    final pick = t < 0.5 ? a : b;
    return MzTreeGuides(
      style: pick.style,
      indent: a.indent == null && b.indent == null
          ? null
          : _lerpNonNegative(a.indent ?? 24.0, b.indent ?? 24.0, t),
      startIndent:
          _lerpNonNegative(a.startIndent, b.startIndent, t) ?? pick.startIndent,
      anchorX: lerpDouble(a.anchorX, b.anchorX, t),
      anchorY: lerpDouble(a.anchorY, b.anchorY, t),
      anchorGap:
          _lerpNonNegative(a.anchorGap, b.anchorGap, t) ?? pick.anchorGap,
      color: Color.lerp(a.color, b.color, t) ?? pick.color,
      gradient: Gradient.lerp(a.gradient, b.gradient, t),
      hoverColor: Color.lerp(a.hoverColor, b.hoverColor, t),
      hoverGradient: Gradient.lerp(a.hoverGradient, b.hoverGradient, t),
      activeColor: Color.lerp(a.activeColor, b.activeColor, t),
      activeGradient: Gradient.lerp(a.activeGradient, b.activeGradient, t),
      strokeWidth:
          _lerpNonNegative(a.strokeWidth, b.strokeWidth, t) ?? pick.strokeWidth,
      hoverStrokeWidth: _lerpNonNegative(
        a.hoverStrokeWidth,
        b.hoverStrokeWidth,
        t,
      ),
      activeStrokeWidth: _lerpNonNegative(
        a.activeStrokeWidth,
        b.activeStrokeWidth,
        t,
      ),
      dashLength: (lerpDouble(a.dashLength, b.dashLength, t) ?? pick.dashLength)
          .clamp(1e-6, double.maxFinite),
      dashGap: _lerpNonNegative(a.dashGap, b.dashGap, t) ?? pick.dashGap,
      cornerRadius:
          _lerpNonNegative(a.cornerRadius, b.cornerRadius, t) ??
          pick.cornerRadius,
      connectorLength: _lerpNonNegative(
        a.connectorLength,
        b.connectorLength,
        t,
      ),
      railWidth: _lerpNonNegative(a.railWidth, b.railWidth, t),
      highlight: MzTreeGuideHighlight.lerp(a.highlight, b.highlight, t),
      paintOrder: pick.paintOrder,
      activeIndex: pick.activeIndex,
      activeLevel: pick.activeLevel,
      onGuideTap: pick.onGuideTap,
      onGuideHover: pick.onGuideHover,
      painter: pick.painter,
      repaint: pick.repaint,
    );
  }

  /// Returns a copy of this configuration with the given fields replaced.
  ///
  /// Pass `null` explicitly for nullable fields to clear them; omit them to
  /// preserve the existing values.
  MzTreeGuides copyWith({
    MzTreeGuideStyle? style,
    Object? indent = mzUnset,
    double? startIndent,
    Object? anchorX = mzUnset,
    Object? anchorY = mzUnset,
    double? anchorGap,
    Color? color,
    Object? gradient = mzUnset,
    Object? hoverColor = mzUnset,
    Object? hoverGradient = mzUnset,
    Object? activeColor = mzUnset,
    Object? activeGradient = mzUnset,
    double? strokeWidth,
    Object? hoverStrokeWidth = mzUnset,
    Object? activeStrokeWidth = mzUnset,
    double? dashLength,
    double? dashGap,
    double? cornerRadius,
    Object? connectorLength = mzUnset,
    Object? railWidth = mzUnset,
    Object? highlight = mzUnset,
    MzTreeGuidePaintOrder? paintOrder,
    Object? activeIndex = mzUnset,
    Object? activeLevel = mzUnset,
    Object? onGuideTap = mzUnset,
    Object? onGuideHover = mzUnset,
    Object? painter = mzUnset,
    Object? repaint = mzUnset,
  }) => MzTreeGuides(
    style: style ?? this.style,
    indent: _optDouble(indent, this.indent),
    startIndent: startIndent ?? this.startIndent,
    anchorX: _optDouble(anchorX, this.anchorX),
    anchorY: _optDouble(anchorY, this.anchorY),
    anchorGap: anchorGap ?? this.anchorGap,
    color: color ?? this.color,
    gradient: mzOpt(gradient, this.gradient),
    hoverColor: mzOpt(hoverColor, this.hoverColor),
    hoverGradient: mzOpt(hoverGradient, this.hoverGradient),
    activeColor: mzOpt(activeColor, this.activeColor),
    activeGradient: mzOpt(activeGradient, this.activeGradient),
    strokeWidth: strokeWidth ?? this.strokeWidth,
    hoverStrokeWidth: _optDouble(hoverStrokeWidth, this.hoverStrokeWidth),
    activeStrokeWidth: _optDouble(activeStrokeWidth, this.activeStrokeWidth),
    dashLength: dashLength ?? this.dashLength,
    dashGap: dashGap ?? this.dashGap,
    cornerRadius: cornerRadius ?? this.cornerRadius,
    connectorLength: _optDouble(connectorLength, this.connectorLength),
    railWidth: _optDouble(railWidth, this.railWidth),
    highlight: mzOpt(highlight, this.highlight),
    paintOrder: paintOrder ?? this.paintOrder,
    activeIndex: mzOpt(activeIndex, this.activeIndex),
    activeLevel: mzOpt(activeLevel, this.activeLevel),
    onGuideTap: mzOpt(onGuideTap, this.onGuideTap),
    onGuideHover: mzOpt(onGuideHover, this.onGuideHover),
    painter: mzOpt(painter, this.painter),
    repaint: mzOpt(repaint, this.repaint),
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MzTreeGuides &&
          style == other.style &&
          indent == other.indent &&
          startIndent == other.startIndent &&
          anchorX == other.anchorX &&
          anchorY == other.anchorY &&
          anchorGap == other.anchorGap &&
          color == other.color &&
          gradient == other.gradient &&
          hoverColor == other.hoverColor &&
          hoverGradient == other.hoverGradient &&
          activeColor == other.activeColor &&
          activeGradient == other.activeGradient &&
          strokeWidth == other.strokeWidth &&
          hoverStrokeWidth == other.hoverStrokeWidth &&
          activeStrokeWidth == other.activeStrokeWidth &&
          dashLength == other.dashLength &&
          dashGap == other.dashGap &&
          cornerRadius == other.cornerRadius &&
          connectorLength == other.connectorLength &&
          railWidth == other.railWidth &&
          highlight == other.highlight &&
          paintOrder == other.paintOrder &&
          activeIndex == other.activeIndex &&
          activeLevel == other.activeLevel &&
          onGuideTap == other.onGuideTap &&
          onGuideHover == other.onGuideHover &&
          painter == other.painter &&
          repaint == other.repaint;

  @override
  int get hashCode => Object.hashAll([
    style,
    indent,
    startIndent,
    anchorX,
    anchorY,
    anchorGap,
    color,
    gradient,
    hoverColor,
    hoverGradient,
    activeColor,
    activeGradient,
    strokeWidth,
    hoverStrokeWidth,
    activeStrokeWidth,
    dashLength,
    dashGap,
    cornerRadius,
    connectorLength,
    railWidth,
    highlight,
    paintOrder,
    activeIndex,
    activeLevel,
    onGuideTap,
    onGuideHover,
    painter,
    repaint,
  ]);

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(EnumProperty<MzTreeGuideStyle>('style', style))
      ..add(DoubleProperty('indent', indent, defaultValue: null))
      ..add(DoubleProperty('startIndent', startIndent, defaultValue: 0.0))
      ..add(DoubleProperty('anchorX', anchorX, defaultValue: null))
      ..add(DoubleProperty('anchorY', anchorY, defaultValue: null))
      ..add(DoubleProperty('anchorGap', anchorGap, defaultValue: 0.0))
      ..add(ColorProperty('color', color))
      ..add(
        DiagnosticsProperty<Gradient>('gradient', gradient, defaultValue: null),
      )
      ..add(ColorProperty('hoverColor', hoverColor, defaultValue: null))
      ..add(
        DiagnosticsProperty<Gradient>(
          'hoverGradient',
          hoverGradient,
          defaultValue: null,
        ),
      )
      ..add(ColorProperty('activeColor', activeColor, defaultValue: null))
      ..add(
        DiagnosticsProperty<Gradient>(
          'activeGradient',
          activeGradient,
          defaultValue: null,
        ),
      )
      ..add(DoubleProperty('strokeWidth', strokeWidth, defaultValue: 1.5))
      ..add(
        DoubleProperty(
          'hoverStrokeWidth',
          hoverStrokeWidth,
          defaultValue: null,
        ),
      )
      ..add(
        DoubleProperty(
          'activeStrokeWidth',
          activeStrokeWidth,
          defaultValue: null,
        ),
      )
      ..add(DoubleProperty('dashLength', dashLength, defaultValue: 4.0))
      ..add(DoubleProperty('dashGap', dashGap, defaultValue: 3.0))
      ..add(
        DoubleProperty(
          'cornerRadius',
          cornerRadius,
          defaultValue: style == MzTreeGuideStyle.rounded ? 6.0 : 0.0,
        ),
      )
      ..add(
        DoubleProperty('connectorLength', connectorLength, defaultValue: null),
      )
      ..add(DoubleProperty('railWidth', railWidth, defaultValue: null))
      ..add(
        DiagnosticsProperty<MzTreeGuideHighlight>(
          'highlight',
          highlight,
          defaultValue: null,
        ),
      )
      ..add(EnumProperty<MzTreeGuidePaintOrder>('paintOrder', paintOrder))
      ..add(IntProperty('activeIndex', activeIndex, defaultValue: null))
      ..add(IntProperty('activeLevel', activeLevel, defaultValue: null))
      ..add(
        ObjectFlagProperty<MzTreeGuideTapCallback>.has(
          'onGuideTap',
          onGuideTap,
        ),
      )
      ..add(
        ObjectFlagProperty<MzTreeGuideHoverCallback>.has(
          'onGuideHover',
          onGuideHover,
        ),
      )
      ..add(ObjectFlagProperty<MzTreeGuidePainter>.has('painter', painter))
      ..add(
        DiagnosticsProperty<Listenable>('repaint', repaint, defaultValue: null),
      );
  }
}

class _BranchPulseTransform extends GradientTransform {
  const _BranchPulseTransform({
    required this.progress,
    required this.direction,
    required this.axis,
    this.isReversed = false,
  });

  final double progress;
  final MzTreeGlowDirection direction;
  final Axis axis;
  final bool isReversed;

  @override
  Matrix4? transform(Rect bounds, {TextDirection? textDirection}) {
    final span = axis == Axis.vertical ? bounds.height : bounds.width;
    if (span <= 0) return null;
    final dirSign = isReversed ? -1.0 : 1.0;
    final shift =
        dirSign *
        switch (direction) {
          MzTreeGlowDirection.parentToChild => progress * span,
          MzTreeGlowDirection.childToParent => -progress * span,
          MzTreeGlowDirection.bidirectional => (progress - 0.5) * span,
        };
    return axis == Axis.vertical
        ? Matrix4.translationValues(0, shift, 0)
        : Matrix4.translationValues(shift, 0, 0);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is _BranchPulseTransform &&
          progress == other.progress &&
          direction == other.direction &&
          axis == other.axis &&
          isReversed == other.isReversed;

  @override
  int get hashCode => Object.hash(progress, direction, axis, isReversed);
}
