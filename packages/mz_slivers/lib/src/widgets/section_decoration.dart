/// @docImport 'package:mz_slivers/src/data/mz_sliver_item_kind.dart';
/// @docImport 'package:mz_slivers/src/layout/mz_sliver_layout.dart';
/// @docImport 'package:mz_slivers/src/widgets/sliver.dart';
library;

import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Information about a section passed to [MzSectionDecoration.builder].
@immutable
class MzSectionInfo {
  /// Creates section metadata for decoration resolution.
  const MzSectionInfo({
    required this.headerIndex,
    required this.depth,
    required this.itemCount,
    required this.isInnermost,
  });

  /// Row index of the section's start (header or loose header).
  final int headerIndex;

  /// Nesting depth of the section: `0` for top-level sections, `1` for
  /// direct child sections, and so on.
  final int depth;

  /// Total number of rows spanned by the section (header through last row,
  /// including nested sections and any footer).
  final int itemCount;

  /// Whether this section contains no nested child sections.
  final bool isInnermost;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MzSectionInfo &&
          other.headerIndex == headerIndex &&
          other.depth == depth &&
          other.itemCount == itemCount &&
          other.isInnermost == isInnermost;

  @override
  int get hashCode => Object.hash(headerIndex, depth, itemCount, isInnermost);

  @override
  String toString() =>
      'MzSectionInfo(headerIndex: $headerIndex, depth: $depth, '
      'itemCount: $itemCount, isInnermost: $isInnermost)';
}

/// Signature for [MzSectionDecoration.builder]: the decoration painted
/// behind the section described by [section], or null for none.
typedef MzSectionDecorationResolver =
    MzSectionDecoration? Function(MzSectionInfo section);

/// Signature for [MzSectionSpacing.builder]: the space laid out around the
/// section described by [section], or null for none.
typedef MzSectionSpacingResolver =
    MzSectionSpacing? Function(MzSectionInfo section);

/// A [Decoration] painted behind one section of an [MzSliver].
///
/// Given to [MzSliver.sectionDecoration], as Flutter's
/// `WidgetStateProperty.all` and `WidgetStateProperty.resolveWith`: a
/// decoration made with the constructor paints behind every section, one
/// made with [MzSectionDecoration.builder] resolves per section from
/// [MzSectionInfo] ([resolve]). The sliver paints it with one cached
/// [BoxPainter] per section, under the section's rows: no widget per section
/// or row, and rows keep their layout. The decorated rectangle spans the
/// section along the main axis (from its header through its last item) and
/// the sliver's full cross axis, shrunk by [margin].
@immutable
class MzSectionDecoration with Diagnosticable {
  /// Creates a section decoration.
  const MzSectionDecoration({
    required this.decoration,
    this.margin = EdgeInsets.zero,
    this.includeHeader = true,
    this.includeFooter = true,
    this.followsDrag = true,
    this.followsPin = false,
    this.borderOnTop = true,
    this.clipBehavior,
  });

  /// A decoration resolved per section by [resolver], from [MzSectionInfo]
  /// (header index, nesting depth, item count, and whether the section is
  /// innermost); null paints none there. Only the sections painted are
  /// resolved, each frame they paint: keep [resolver] cheap. Its own fields
  /// are unused.
  ///
  /// Equal ([operator ==]) to another builder of the same [resolver] only,
  /// so one written in `build()` repaints the list on each rebuild, and
  /// nothing more.
  const factory MzSectionDecoration.builder(
    MzSectionDecorationResolver resolver,
  ) = _MzSectionDecorationBuilder;

  /// The decoration of the section described by [section]: this decoration
  /// itself, or a [MzSectionDecoration.builder]'s answer.
  // ignore: avoid_returning_this, a value resolves to itself.
  MzSectionDecoration? resolve(MzSectionInfo section) => this;

  /// What to paint, typically a [BoxDecoration] (color, border radius,
  /// border, gradient, shadows, image) or a [ShapeDecoration].
  final Decoration decoration;

  /// Insets of the decorated rectangle from the section's extent, in
  /// screen terms (top is the top of the screen whatever the axis).
  /// Directional insets follow the ambient [Directionality]. Zero on any
  /// side leaves that edge flush with the section's full extent; negative
  /// values extend the decoration past the section, for example into the
  /// layout's spacing. Rows are not moved: to keep content off the
  /// decoration's edges, pad the rows themselves. To move rows away from
  /// the decoration, use `MzSliver.sectionSpacing`.
  final EdgeInsetsGeometry margin;

  /// Whether the decoration starts at the header (default) or below it.
  /// Excluding the header suits a header pinned above a card of rows.
  final bool includeHeader;

  /// Whether the decoration covers the section's own footer (default), or
  /// ends above it. Has no effect on sections without a footer.
  final bool includeFooter;

  /// Whether the decoration follows the section's rows while a reorder
  /// drag displaces them (default), so a card or rail never cuts through
  /// rows that moved to open the gap. Its edges then track the displaced
  /// first item of the section and the displaced start of the next one.
  ///
  /// Following costs one repaint of the sliver per animation frame, and
  /// only while a drag is in flight on a list with a following decoration
  /// on screen; outside drags the decoration paints exactly as before.
  /// False keeps the decoration at the rows' resting positions during a
  /// drag, where displaced rows move by their layers alone (the cheapest
  /// drag).
  final bool followsDrag;

  /// Whether the decoration's leading and trailing edges follow the
  /// section's pinned header and footer while pinned, keeping its borders
  /// and rounded corners visible while items scroll and clip inside it.
  ///
  /// Defaults to `false` (the decoration scrolls with the section's natural
  /// extent).
  final bool followsPin;

  /// Whether a [BoxDecoration]'s [BoxDecoration.border] paints over the
  /// section's rows (default), so row fills such as a selection or hover
  /// never cover it; the fill, gradient, image and shadows stay behind
  /// the rows. Pinned headers still paint over it. False paints the whole
  /// decoration behind the rows. Other decorations always paint behind.
  final bool borderOnTop;

  /// How rows inside this section are clipped to the decoration's bounds and
  /// rounded corners.
  ///
  /// When null (the default), rows are automatically clipped with
  /// [Clip.antiAlias] whenever [decoration] has a non-zero border radius (so
  /// row fills and borders never overflow rounded corners) and left unclipped
  /// for square decorations. Pass [Clip.none] to disable clipping even with a
  /// border radius, or [Clip.hardEdge] / [Clip.antiAlias] to clip even square
  /// inset decorations.
  final Clip? clipBehavior;

  /// Creates a copy of this decoration with the given fields replaced.
  MzSectionDecoration copyWith({
    Decoration? decoration,
    EdgeInsetsGeometry? margin,
    bool? includeHeader,
    bool? includeFooter,
    bool? followsDrag,
    bool? followsPin,
    bool? borderOnTop,
    Clip? clipBehavior,
  }) {
    MzSectionDecoration apply(MzSectionDecoration d) => MzSectionDecoration(
      decoration: decoration ?? d.decoration,
      margin: margin ?? d.margin,
      includeHeader: includeHeader ?? d.includeHeader,
      includeFooter: includeFooter ?? d.includeFooter,
      followsDrag: followsDrag ?? d.followsDrag,
      followsPin: followsPin ?? d.followsPin,
      borderOnTop: borderOnTop ?? d.borderOnTop,
      clipBehavior: clipBehavior ?? d.clipBehavior,
    );
    if (this case _MzSectionDecorationBuilder(:final _resolver)) {
      return _MzSectionDecorationBuilder((s) {
        final d = _resolver(s)?.resolve(s);
        return d == null ? null : apply(d);
      });
    }
    return apply(this);
  }

  /// Linearly interpolates between two section decorations.
  ///
  /// The [decoration]s interpolate with [Decoration.lerp] and the [margin]s
  /// with [EdgeInsetsGeometry.lerp]; the flags switch at `t == 0.5`. When
  /// either end is null there is nothing to interpolate the other with, so
  /// the result switches from [a] to [b] at `t == 0.5`.
  ///
  /// {@macro dart.ui.shadow.lerp}
  static MzSectionDecoration? lerp(
    MzSectionDecoration? a,
    MzSectionDecoration? b,
    double t,
  ) {
    if (identical(a, b)) return a;
    if (a == null ||
        b == null ||
        a is _MzSectionDecorationBuilder ||
        b is _MzSectionDecorationBuilder) {
      return t < 0.5 ? a : b;
    }
    final first = t < 0.5;
    return MzSectionDecoration(
      decoration: Decoration.lerp(a.decoration, b.decoration, t)!,
      margin: EdgeInsetsGeometry.lerp(a.margin, b.margin, t)!,
      includeHeader: first ? a.includeHeader : b.includeHeader,
      includeFooter: first ? a.includeFooter : b.includeFooter,
      followsDrag: first ? a.followsDrag : b.followsDrag,
      followsPin: first ? a.followsPin : b.followsPin,
      borderOnTop: first ? a.borderOnTop : b.borderOnTop,
      clipBehavior: first ? a.clipBehavior : b.clipBehavior,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other.runtimeType == runtimeType &&
          other is MzSectionDecoration &&
          other.decoration == decoration &&
          other.margin == margin &&
          other.includeHeader == includeHeader &&
          other.includeFooter == includeFooter &&
          other.followsDrag == followsDrag &&
          other.followsPin == followsPin &&
          other.borderOnTop == borderOnTop &&
          other.clipBehavior == clipBehavior;

  @override
  int get hashCode => Object.hash(
    decoration,
    margin,
    includeHeader,
    includeFooter,
    followsDrag,
    followsPin,
    borderOnTop,
    clipBehavior,
  );

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    // A builder's own fields are unused.
    if (this is _MzSectionDecorationBuilder) return;
    properties
      ..add(DiagnosticsProperty<Decoration>('decoration', decoration))
      ..add(
        DiagnosticsProperty<EdgeInsetsGeometry>(
          'margin',
          margin,
          defaultValue: EdgeInsets.zero,
        ),
      )
      ..add(
        FlagProperty(
          'includeHeader',
          value: includeHeader,
          ifFalse: 'excludes header',
          defaultValue: true,
        ),
      )
      ..add(
        FlagProperty(
          'includeFooter',
          value: includeFooter,
          ifFalse: 'excludes footer',
          defaultValue: true,
        ),
      )
      ..add(
        FlagProperty(
          'followsDrag',
          value: followsDrag,
          ifFalse: 'stays put during drags',
          defaultValue: true,
        ),
      )
      ..add(
        FlagProperty('followsPin', value: followsPin, ifTrue: 'follows pin'),
      )
      ..add(
        FlagProperty(
          'borderOnTop',
          value: borderOnTop,
          ifFalse: 'border behind rows',
          defaultValue: true,
        ),
      )
      ..add(
        EnumProperty<Clip>('clipBehavior', clipBehavior, defaultValue: null),
      );
  }
}

/// The [MzSectionDecoration.builder]: a decoration per section.
final class _MzSectionDecorationBuilder extends MzSectionDecoration {
  const _MzSectionDecorationBuilder(this._resolver)
    : super(decoration: const BoxDecoration());

  final MzSectionDecorationResolver _resolver;

  @override
  MzSectionDecoration? resolve(MzSectionInfo section) => _resolver(section);

  @override
  bool operator ==(Object other) =>
      other is _MzSectionDecorationBuilder && other._resolver == _resolver;

  @override
  int get hashCode => _resolver.hashCode;

  @override
  String toStringShort() => 'MzSectionDecoration.builder';
}

/// Empty main-axis space laid out around the parts of one section of an
/// [MzSliver], given to [MzSliver.sectionSpacing].
///
/// As Flutter's `WidgetStateProperty.all` and
/// `WidgetStateProperty.resolveWith`: spacing made with the constructor
/// applies to every section, spacing made with [MzSectionSpacing.builder]
/// resolves per section ([resolve]).
///
/// Unlike [MzSectionDecoration.margin] the space moves the rows and adds to
/// the scroll extent. Space a [MzSectionDecoration] excludes (before or
/// after its decorated area) is left unpainted, so a card can sit apart
/// from its header or the next section:
///
/// {@tool snippet}
/// ```dart
/// MzSliver(
///   delegate: delegate,
///   sectionDecoration: const MzSectionDecoration(
///     decoration: BoxDecoration(color: Color(0xFFF5F5F5)),
///     includeHeader: false,
///   ),
///   // A card 8 px under its header and 16 px above the next group.
///   sectionSpacing: const MzSectionSpacing(afterHeader: 8, after: 16),
/// )
/// ```
/// {@end-tool}
///
/// All values are logical pixels along the scroll axis and must be
/// non-negative. Built-in layouts honor them; in a grid or masonry layout
/// space before an item closes the current run and starts a fresh one.
/// Custom layouts read the space through [MzItemExtentSource.spaceBefore].
@immutable
class MzSectionSpacing with Diagnosticable {
  /// Creates section spacing; every side defaults to none.
  const MzSectionSpacing({
    this.before = 0,
    this.afterHeader = 0,
    this.beforeFooter = 0,
    this.after = 0,
  }) : assert(
         before >= 0 &&
             before < double.infinity &&
             afterHeader >= 0 &&
             afterHeader < double.infinity &&
             beforeFooter >= 0 &&
             beforeFooter < double.infinity &&
             after >= 0 &&
             after < double.infinity,
         'section spacing sides must be finite and >= 0',
       );

  /// The same [value] before and after the section.
  const MzSectionSpacing.around(double value)
    : this(before: value, after: value);

  /// Spacing resolved per section by [resolver], from [MzSectionInfo]
  /// (header index, nesting depth, item count, and whether the section is
  /// innermost); null lays out none there. Its own sides are unused.
  ///
  /// The list keeps what it resolved per section, and resolves a section
  /// as it reads the section's start. A new builder (one written in
  /// `build()` is new on each rebuild) is asked again for each section as
  /// the section lays out, as rows are read again as they show: the
  /// sections on screen at once, the others as they scroll in, the rows
  /// on screen held in place as a measured extent holds them. When one
  /// changes, every section is asked again.
  const factory MzSectionSpacing.builder(MzSectionSpacingResolver resolver) =
      _MzSectionSpacingBuilder;

  /// The spacing of the section described by [section]: this spacing itself,
  /// or a [MzSectionSpacing.builder]'s answer.
  // ignore: avoid_returning_this, a value resolves to itself.
  MzSectionSpacing? resolve(MzSectionInfo section) => this;

  /// Space before the section's start (its header or loose header).
  final double before;

  /// Space between the section's start and its first row.
  final double afterHeader;

  /// Space between the section's last row and its own footer. Has no
  /// effect on sections without a footer.
  final double beforeFooter;

  /// Space after the section's last item, before what follows.
  final double after;

  /// Whether every side is zero (false for a [MzSectionSpacing.builder]).
  bool get isEmpty => this == const MzSectionSpacing();

  /// Creates a copy of this spacing with the given sides replaced.
  MzSectionSpacing copyWith({
    double? before,
    double? afterHeader,
    double? beforeFooter,
    double? after,
  }) {
    MzSectionSpacing apply(MzSectionSpacing s) => MzSectionSpacing(
      before: before ?? s.before,
      afterHeader: afterHeader ?? s.afterHeader,
      beforeFooter: beforeFooter ?? s.beforeFooter,
      after: after ?? s.after,
    );
    if (this case _MzSectionSpacingBuilder(:final _resolver)) {
      return _MzSectionSpacingBuilder((s) {
        final v = _resolver(s)?.resolve(s);
        return v == null ? null : apply(v);
      });
    }
    return apply(this);
  }

  /// Linearly interpolates between two section spacings; a null end counts
  /// as no spacing.
  ///
  /// {@macro dart.ui.shadow.lerp}
  static MzSectionSpacing? lerp(
    MzSectionSpacing? a,
    MzSectionSpacing? b,
    double t,
  ) {
    if (identical(a, b)) return a;
    if (a is _MzSectionSpacingBuilder || b is _MzSectionSpacingBuilder) {
      return t < 0.5 ? a : b;
    }
    const none = MzSectionSpacing();
    final from = a ?? none;
    final to = b ?? none;
    // Negative t or t > 1 may extrapolate below zero; spacing is never
    // negative.
    double side(double x, double y) => math.max(0, lerpDouble(x, y, t)!);
    return MzSectionSpacing(
      before: side(from.before, to.before),
      afterHeader: side(from.afterHeader, to.afterHeader),
      beforeFooter: side(from.beforeFooter, to.beforeFooter),
      after: side(from.after, to.after),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other.runtimeType == runtimeType &&
          other is MzSectionSpacing &&
          other.before == before &&
          other.afterHeader == afterHeader &&
          other.beforeFooter == beforeFooter &&
          other.after == after;

  @override
  int get hashCode => Object.hash(before, afterHeader, beforeFooter, after);

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    // A builder's own fields are unused.
    if (this is _MzSectionSpacingBuilder) return;
    properties
      ..add(DoubleProperty('before', before, defaultValue: 0.0))
      ..add(DoubleProperty('afterHeader', afterHeader, defaultValue: 0.0))
      ..add(DoubleProperty('beforeFooter', beforeFooter, defaultValue: 0.0))
      ..add(DoubleProperty('after', after, defaultValue: 0.0));
  }
}

/// The [MzSectionSpacing.builder]: spacing per section.
final class _MzSectionSpacingBuilder extends MzSectionSpacing {
  const _MzSectionSpacingBuilder(this._resolver);

  final MzSectionSpacingResolver _resolver;

  @override
  MzSectionSpacing? resolve(MzSectionInfo section) => _resolver(section);

  @override
  bool operator ==(Object other) =>
      other is _MzSectionSpacingBuilder && other._resolver == _resolver;

  @override
  int get hashCode => _resolver.hashCode;

  @override
  String toStringShort() => 'MzSectionSpacing.builder';
}

/// Whether [spacing] was created with [MzSectionSpacing.builder].
@internal
bool isSectionSpacingBuilder(MzSectionSpacing spacing) =>
    spacing is _MzSectionSpacingBuilder;

/// When the pinned headers of an [MzSliver] let go as the list scrolls
/// out past them: [MzSliverPinning.release].
enum MzPinRelease {
  /// The headers stay pinned until the very last piece of the list's
  /// content has scrolled out, as a pinned [SliverPersistentHeader] in a
  /// [SliverMainAxisGroup] is pushed off when its group ends.
  atEnd,

  /// The headers slide out with the list's content, into the sliver after
  /// the list, in proportion to the list's visible space.
  slide,
}

/// How the pinned headers and footers of an [MzSliver] hold and let
/// go: the [MzSliver.pinning] of a list.
@immutable
class MzSliverPinning with Diagnosticable {
  /// Creates the pinning settings of an [MzSliver].
  const MzSliverPinning({
    this.release = MzPinRelease.atEnd,
    this.clipRows = true,
  });

  /// When the leading pin chain lets go as the user scrolls past the list.
  final MzPinRelease release;

  /// Whether scrolling items (and non-header section decorations) clip at
  /// the inner edges of held pinned headers and footers so scrolled rows
  /// never show behind transparent, rounded, or margined pinned items.
  ///
  /// Defaults to `true`. Set to `false` when using translucent or
  /// frosted-glass pinned headers/footers that should reveal scrolling
  /// items behind them.
  final bool clipRows;

  /// Creates a copy of these pinning settings with the given fields replaced.
  MzSliverPinning copyWith({MzPinRelease? release, bool? clipRows}) =>
      MzSliverPinning(
        release: release ?? this.release,
        clipRows: clipRows ?? this.clipRows,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzSliverPinning &&
          other.runtimeType == runtimeType &&
          other.release == release &&
          other.clipRows == clipRows);

  @override
  int get hashCode => Object.hash(release, clipRows);

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(
        EnumProperty<MzPinRelease>(
          'release',
          release,
          defaultValue: MzPinRelease.atEnd,
        ),
      )
      ..add(
        FlagProperty(
          'clipRows',
          value: clipRows,
          ifFalse: 'unclipped rows',
          defaultValue: true,
        ),
      );
  }
}

/// Bars the sliver paints in visible items whose content is not built
/// yet, for [MzSliver.skeleton].
@immutable
class MzSliverSkeleton with Diagnosticable {
  /// Creates a skeleton style.
  const MzSliverSkeleton({
    this.color = const Color(0x14000000),
    this.padding = const EdgeInsetsDirectional.symmetric(
      horizontal: 16,
      vertical: 10,
    ),
    this.radius = const Radius.circular(4),
    this.lines = 2,
    this.lineExtent = 10,
  }) : assert(lines >= 1, 'lines must be at least 1'),
       assert(
         lineExtent > 0 && lineExtent < double.infinity,
         'lineExtent must be finite and positive',
       );

  /// Color of the bars.
  final Color color;

  /// Insets of the bars from the item's rectangle.
  final EdgeInsetsGeometry padding;

  /// Corner radius of each bar.
  final Radius radius;

  /// Bars per item, stacked along the item's height. At least one.
  final int lines;

  /// Thickness of each bar; bars shrink to fit short items.
  final double lineExtent;

  /// Creates a copy of this skeleton with the given fields replaced.
  MzSliverSkeleton copyWith({
    Color? color,
    EdgeInsetsGeometry? padding,
    Radius? radius,
    int? lines,
    double? lineExtent,
  }) => MzSliverSkeleton(
    color: color ?? this.color,
    padding: padding ?? this.padding,
    radius: radius ?? this.radius,
    lines: lines ?? this.lines,
    lineExtent: lineExtent ?? this.lineExtent,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzSliverSkeleton &&
          other.runtimeType == runtimeType &&
          other.color == color &&
          other.padding == padding &&
          other.radius == radius &&
          other.lines == lines &&
          other.lineExtent == lineExtent);

  @override
  int get hashCode => Object.hash(color, padding, radius, lines, lineExtent);

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    const d = MzSliverSkeleton();
    properties
      ..add(ColorProperty('color', color, defaultValue: d.color))
      ..add(DiagnosticsProperty('padding', padding, defaultValue: d.padding))
      ..add(DiagnosticsProperty('radius', radius, defaultValue: d.radius))
      ..add(IntProperty('lines', lines, defaultValue: 2))
      ..add(DoubleProperty('lineExtent', lineExtent, defaultValue: 10.0));
  }
}
