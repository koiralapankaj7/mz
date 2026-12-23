/// @docImport 'package:mz_slivers/src/data/mz_sliver_item_kind.dart';
/// @docImport 'package:mz_slivers/src/layout/mz_sliver_layout.dart';
/// @docImport 'package:mz_slivers/src/widgets/mount_pacing.dart';
/// @docImport 'package:mz_slivers/src/widgets/sliver.dart';
library;

import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_slivers/src/sentinel.dart';

/// Metadata describing a section passed to [MzSectionDecoration.builder] and
/// [MzSectionSpacing.builder].
///
/// See also:
///
///  * [MzSectionDecoration.builder], which resolves a decoration per section.
///  * [MzSectionSpacing.builder], which resolves spacing per section.
@immutable
class MzSectionInfo {
  /// Creates an [MzSectionInfo] describing a section's position and bounds.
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

  /// Total number of rows spanned by the section, from its header through its
  /// last row (including nested sections and any footer).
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

/// Signature for [MzSectionDecoration.builder], returning the decoration
/// painted behind the section described by [section], or `null` for none.
typedef MzSectionDecorationResolver = MzSectionDecoration? Function(
  MzSectionInfo section,
);

/// Signature for [MzSectionSpacing.builder], returning the main-axis space
/// laid out around the section described by [section], or `null` for none.
typedef MzSectionSpacingResolver = MzSectionSpacing? Function(
  MzSectionInfo section,
);

/// A [Decoration] painted behind a section of an [MzSliver], used by
/// [MzSliver.sectionDecoration].
///
/// An instance created with [MzSectionDecoration.new] applies uniformly to
/// every section; an instance created with [MzSectionDecoration.builder]
/// resolves per section from [MzSectionInfo] via [resolve]. The sliver paints
/// the decoration using one cached [BoxPainter] per section beneath the
/// section's rows without adding per-section widgets or altering row layout.
/// The decorated rectangle spans the section along the main axis (from its
/// header through its last item) and the full cross axis, inset by [margin].
///
/// See also:
///
///  * [MzSliver.sectionDecoration], which applies section decorations.
///  * [MzSectionSpacing], which inserts main-axis layout space around
///    sections.
@immutable
class MzSectionDecoration with Diagnosticable {
  /// Creates an [MzSectionDecoration] painted behind every section.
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

  /// Creates an [MzSectionDecoration] resolved per section by [resolver].
  ///
  /// Returning `null` omits the decoration for that section. Only painted
  /// sections are resolved on each paint frame, so [resolver] runs on the
  /// paint path and should remain lightweight.
  ///
  /// Equality (`==`) compares [resolver] directly, so an inline closure
  /// created in `build` triggers a repaint on each rebuild without relayout.
  const factory MzSectionDecoration.builder(
    MzSectionDecorationResolver resolver,
  ) = _MzSectionDecorationBuilder;

  /// Returns the decoration for the section described by [section], or `null`
  /// when none applies.
  // ignore: avoid_returning_this, a value resolves to itself.
  MzSectionDecoration? resolve(MzSectionInfo section) => this;

  /// Visual decoration to paint, typically a [BoxDecoration] or
  /// [ShapeDecoration].
  final Decoration decoration;

  /// Insets of the decorated rectangle from the section's extent in screen
  /// coordinates.
  ///
  /// Directional insets follow the ambient [Directionality]. Zero leaves an
  /// edge flush with the section; negative values extend past the section
  /// (for example into layout spacing). [margin] does not move rows; row
  /// spacing around decorations is controlled by [MzSliver.sectionSpacing] or
  /// per-row padding.
  ///
  /// Defaults to [EdgeInsets.zero].
  final EdgeInsetsGeometry margin;

  /// Whether the decorated region starts at the section header (`true`) or
  /// below it (`false`).
  ///
  /// Setting this to `false` suits a header pinned above a decorated card of
  /// body rows. Defaults to `true`.
  final bool includeHeader;

  /// Whether the decorated region includes the section's own footer (`true`)
  /// or ends above it (`false`).
  ///
  /// Has no effect on sections without a footer. Defaults to `true`.
  final bool includeFooter;

  /// Whether the decoration tracks displaced rows during a reorder drag.
  ///
  /// When `true` (the default), the decoration's edges track the displaced
  /// first item of the section and the displaced start of the next section so
  /// a card or rail does not cut across moved rows, repainting the sliver each
  /// animation frame while a drag is in flight. When `false`, the decoration
  /// stays at resting positions while displaced rows move via composited
  /// layers alone.
  final bool followsDrag;

  /// Whether the decoration's leading and trailing edges track pinned headers
  /// and footers while pinned, keeping borders and rounded corners visible as
  /// items scroll and clip inside.
  ///
  /// Defaults to `false`, scrolling with the section's natural extent.
  final bool followsPin;

  /// Whether a [BoxDecoration.border] paints above the section's rows (`true`)
  /// so row backgrounds such as hover or selection fills do not obscure it.
  ///
  /// The fill, gradient, image, and shadows remain behind the rows, and pinned
  /// headers always paint above the border. When `false`, the entire
  /// decoration paints behind the rows. Non-[BoxDecoration] decorations always
  /// paint behind rows. Defaults to `true`.
  final bool borderOnTop;

  /// Clip behavior applied to rows inside the decorated section.
  ///
  /// When `null` (the default), rows clip with [Clip.antiAlias] whenever
  /// [decoration] has a non-zero border radius and remain unclipped for square
  /// decorations. Explicit [Clip.none] disables clipping even with rounded
  /// corners; [Clip.hardEdge] or [Clip.antiAlias] enables clipping for square
  /// inset decorations as well.
  final Clip? clipBehavior;

  /// Returns a copy of this [MzSectionDecoration] with the given fields
  /// replaced.
  ///
  /// Pass `null` explicitly for [clipBehavior] to clear it back to automatic
  /// border-radius clipping; omit it to preserve the existing value.
  MzSectionDecoration copyWith({
    Decoration? decoration,
    EdgeInsetsGeometry? margin,
    bool? includeHeader,
    bool? includeFooter,
    bool? followsDrag,
    bool? followsPin,
    bool? borderOnTop,
    Object? clipBehavior = mzUnset,
  }) {
    final resolvedClip = identical(clipBehavior, mzUnset)
        ? null
        : clipBehavior as Clip?;
    MzSectionDecoration apply(MzSectionDecoration d) => MzSectionDecoration(
      decoration: decoration ?? d.decoration,
      margin: margin ?? d.margin,
      includeHeader: includeHeader ?? d.includeHeader,
      includeFooter: includeFooter ?? d.includeFooter,
      followsDrag: followsDrag ?? d.followsDrag,
      followsPin: followsPin ?? d.followsPin,
      borderOnTop: borderOnTop ?? d.borderOnTop,
      clipBehavior: identical(clipBehavior, mzUnset)
          ? d.clipBehavior
          : resolvedClip,
    );
    if (this case _MzSectionDecorationBuilder(:final _resolver)) {
      return _MzSectionDecorationBuilder((s) {
        final d = _resolver(s)?.resolve(s);
        return d == null ? null : apply(d);
      });
    }
    return apply(this);
  }

  /// Linearly interpolates between two [MzSectionDecoration] instances.
  ///
  /// [decoration] interpolates with [Decoration.lerp] and [margin] with
  /// [EdgeInsetsGeometry.lerp]; boolean and enum flags switch when [t]
  /// reaches `0.5`. When either [a] or [b] is `null` or created via
  /// [MzSectionDecoration.builder], the result switches from [a] to [b] when
  /// [t] reaches `0.5`.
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

// The [MzSectionDecoration.builder] implementation.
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

/// Empty main-axis space laid out around the parts of a section in an
/// [MzSliver], used by [MzSliver.sectionSpacing].
///
/// An instance created with [MzSectionSpacing.new] or
/// [MzSectionSpacing.around] applies uniformly to every section; an instance
/// created with [MzSectionSpacing.builder] resolves per section via [resolve].
///
/// Unlike [MzSectionDecoration.margin], section spacing shifts rows and adds
/// to total scroll extent. Space excluded by [MzSectionDecoration] remains
/// unpainted so a card can sit visually separated from its header or adjacent
/// sections:
///
/// ```dart
/// MzSliver(
///   delegate: delegate,
///   sectionDecoration: const MzSectionDecoration(
///     decoration: BoxDecoration(color: Color(0xFFF5F5F5)),
///     includeHeader: false,
///   ),
///   sectionSpacing: const MzSectionSpacing(afterHeader: 8, after: 16),
/// )
/// ```
///
/// All values are finite, non-negative logical pixels along the scroll axis.
/// Built-in layouts honor them directly; in grid and masonry layouts, spacing
/// before an item closes the current run and starts a fresh one. Custom
/// layouts read spacing through [MzItemExtentSource.spaceBefore].
///
/// See also:
///
///  * [MzSliver.sectionSpacing], which applies section spacing.
///  * [MzSectionDecoration], which paints visual chrome behind sections.
@immutable
class MzSectionSpacing with Diagnosticable {
  /// Creates an [MzSectionSpacing] with finite, non-negative spacing values.
  ///
  /// All sides default to `0.0`.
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

  /// Creates an [MzSectionSpacing] with equal [value] before and after each
  /// section.
  const MzSectionSpacing.around(double value)
    : this(before: value, after: value);

  /// Creates an [MzSectionSpacing] resolved per section by [resolver].
  ///
  /// Returning `null` lays out no extra space for that section. Each section
  /// is resolved lazily as its start is read and cached; replacing the builder
  /// causes sections to re-resolve as they lay out.
  const factory MzSectionSpacing.builder(MzSectionSpacingResolver resolver) =
      _MzSectionSpacingBuilder;

  /// Returns the spacing for the section described by [section], or `null`
  /// when none applies.
  // ignore: avoid_returning_this, a value resolves to itself.
  MzSectionSpacing? resolve(MzSectionInfo section) => this;

  /// Space before the section's start (header or loose header).
  ///
  /// Defaults to `0.0`.
  final double before;

  /// Space between the section's start and its first item row.
  ///
  /// Defaults to `0.0`.
  final double afterHeader;

  /// Space between the section's last item row and its own footer.
  ///
  /// Has no effect on sections without a footer. Defaults to `0.0`.
  final double beforeFooter;

  /// Space after the section's last row, before whatever follows.
  ///
  /// Defaults to `0.0`.
  final double after;

  /// Whether every side is `0.0` (always `false` for
  /// [MzSectionSpacing.builder]).
  bool get isEmpty => this == const MzSectionSpacing();

  /// Returns a copy of this [MzSectionSpacing] with the given sides replaced.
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

  /// Linearly interpolates between two [MzSectionSpacing] instances.
  ///
  /// A `null` [a] or [b] is treated as zero spacing on all sides. When either
  /// end was created via [MzSectionSpacing.builder], the result switches from
  /// [a] to [b] when [t] reaches `0.5`.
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

// The [MzSectionSpacing.builder] implementation.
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

/// Returns whether [spacing] was created with [MzSectionSpacing.builder].
@internal
bool isSectionSpacingBuilder(MzSectionSpacing spacing) =>
    spacing is _MzSectionSpacingBuilder;

/// Release behavior for pinned headers in an [MzSliver] as the sliver scrolls
/// out of view, configured via [MzSliverPinning.release].
enum MzPinRelease {
  /// Headers remain pinned until the final pixels of the sliver's content
  /// scroll out, matching a pinned [SliverPersistentHeader] inside a
  /// [SliverMainAxisGroup].
  atEnd,

  /// Headers slide out proportionally alongside the sliver's remaining visible
  /// content into the following sliver.
  slide,
}

/// Pinning behavior configuration for headers and footers in an [MzSliver],
/// used by [MzSliver.pinning].
///
/// See also:
///
///  * [MzSliver.pinning], which applies this configuration to a sliver.
///  * [MzPinRelease], which controls when leading pinned headers release.
@immutable
class MzSliverPinning with Diagnosticable {
  /// Creates an [MzSliverPinning] configuration.
  const MzSliverPinning({
    this.release = MzPinRelease.atEnd,
    this.clipRows = true,
  });

  /// Release behavior for the leading pin chain when scrolling past the end of
  /// the sliver.
  ///
  /// Defaults to [MzPinRelease.atEnd].
  final MzPinRelease release;

  /// Whether scrolling items and non-header section decorations clip at the
  /// inner edges of held pinned headers and footers.
  ///
  /// Clipping prevents scrolling rows from showing behind transparent,
  /// rounded, or margined pinned items. Setting this to `false` allows
  /// translucent or frosted-glass pinned headers and footers to reveal
  /// scrolling items behind them. Defaults to `true`.
  final bool clipRows;

  /// Returns a copy of this [MzSliverPinning] with the given fields replaced.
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

/// Configuration for placeholder bars painted inside visible unbuilt items of
/// an [MzSliver], used by [MzSliver.skeleton].
///
/// See also:
///
///  * [MzSliver.skeleton], which enables skeleton bar painting.
///  * [MzMountPacing], which defers building rows during fast scrolling or
///    progressive mounting.
@immutable
class MzSliverSkeleton with Diagnosticable {
  /// Creates an [MzSliverSkeleton] style.
  ///
  /// [lines] must be at least `1`, and [lineExtent] must be finite and
  /// positive.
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

  /// Fill color of the placeholder bars.
  ///
  /// Defaults to `Color(0x14000000)`.
  final Color color;

  /// Insets of the placeholder bars from the item's rectangle.
  ///
  /// Defaults to
  /// `EdgeInsetsDirectional.symmetric(horizontal: 16, vertical: 10)`.
  final EdgeInsetsGeometry padding;

  /// Corner radius of each placeholder bar.
  ///
  /// Defaults to `Radius.circular(4)`.
  final Radius radius;

  /// Number of placeholder bars stacked vertically per item.
  ///
  /// Must be at least `1`. Defaults to `2`.
  final int lines;

  /// Main-axis thickness of each placeholder bar in logical pixels.
  ///
  /// Bars automatically shrink to fit short items. Must be finite and
  /// positive. Defaults to `10.0`.
  final double lineExtent;

  /// Returns a copy of this [MzSliverSkeleton] with the given fields replaced.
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
