/// @docImport 'package:mz_table/src/timeline/mz_timeline.dart';
/// @docImport 'package:mz_table/src/timeline/mz_timeline_header.dart';
/// @docImport 'package:mz_table/src/timeline/mz_timeline_links.dart';
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_slivers/mz_slivers.dart'
    show MzSemanticsAnnotation, MzSemanticsResolver;
import 'package:mz_table/src/timeline/mz_timeline_links.dart'
    show MzTimelineLinkType;

/// Identifies a semantic node inside an [MzTimeline], [MzTimelineHeader],
/// timeline row cell, or [MzTimelineLinks] overlay so an
/// [MzTimelineSemanticsResolver] can attach [SemanticsProperties] lazily when
/// accessibility or UI-automation semantics are active.
///
/// Pattern-match on the concrete subtypes to assign identifiers or custom
/// accessibility properties without creating wrapper overhead during `build`.
///
/// See also:
///
///  * [MzTimelineSemanticsResolver], which maps targets to
///    [SemanticsProperties].
///  * [MzTimelineSemantics], which supplies a resolver to a subtree and
///    propagates it into overlays such as hover cards.
@immutable
sealed class MzTimelineSemanticTarget {
  /// Creates an [MzTimelineSemanticTarget] with an optional [scopeId].
  const MzTimelineSemanticTarget({this.scopeId});

  /// Optional identifier of the enclosing [MzTimeline] or
  /// [MzTimelineSemantics] scope ([MzTimeline.semanticsId] or
  /// [MzTimelineSemantics.scopeId]).
  final String? scopeId;
}

/// Semantic target for the root node of an [MzTimeline].
final class MzTimelineRootTarget extends MzTimelineSemanticTarget {
  /// Creates an [MzTimelineRootTarget] for the timeline identified by
  /// [scopeId].
  const MzTimelineRootTarget({super.scopeId});

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzTimelineRootTarget && other.scopeId == scopeId);

  @override
  int get hashCode => Object.hash(MzTimelineRootTarget, scopeId);

  @override
  String toString() => 'MzTimelineRootTarget(scopeId: $scopeId)';
}

/// Semantic target for an [MzTimelineHeader] column header node.
final class MzTimelineHeaderTarget extends MzTimelineSemanticTarget {
  /// Creates an [MzTimelineHeaderTarget] for [columnId].
  const MzTimelineHeaderTarget({required this.columnId, super.scopeId});

  /// The identifier of the timeline column (`MzColumn.id`).
  final Object columnId;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzTimelineHeaderTarget &&
          other.scopeId == scopeId &&
          other.columnId == columnId);

  @override
  int get hashCode => Object.hash(MzTimelineHeaderTarget, scopeId, columnId);

  @override
  String toString() =>
      'MzTimelineHeaderTarget(scopeId: $scopeId, columnId: $columnId)';
}

/// Semantic target for a header lane (`MzTimelineLane`) inside
/// [MzTimelineHeader].
final class MzTimelineLaneTarget extends MzTimelineSemanticTarget {
  /// Creates an [MzTimelineLaneTarget] for lane [laneIndex] with [label] in
  /// [columnId].
  const MzTimelineLaneTarget({
    required this.columnId,
    required this.laneIndex,
    required this.label,
    super.scopeId,
  });

  /// The identifier of the timeline column (`MzColumn.id`).
  final Object columnId;

  /// Zero-based index of the lane in `MzTimelineHeader.lanes`.
  final int laneIndex;

  /// The lane's label (`MzTimelineLane.label`).
  final String label;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzTimelineLaneTarget &&
          other.scopeId == scopeId &&
          other.columnId == columnId &&
          other.laneIndex == laneIndex &&
          other.label == label);

  @override
  int get hashCode =>
      Object.hash(MzTimelineLaneTarget, scopeId, columnId, laneIndex, label);

  @override
  String toString() =>
      'MzTimelineLaneTarget(scopeId: $scopeId, columnId: $columnId, '
      'laneIndex: $laneIndex, label: $label)';
}

/// Semantic target for a dated span (`MzTimelineSpan`) inside a header lane.
final class MzTimelineSpanTarget extends MzTimelineSemanticTarget {
  /// Creates an [MzTimelineSpanTarget] for [spanIndex] inside [laneIndex] of
  /// [columnId].
  const MzTimelineSpanTarget({
    required this.columnId,
    required this.laneIndex,
    required this.spanIndex,
    required this.label,
    super.scopeId,
  });

  /// The identifier of the timeline column (`MzColumn.id`).
  final Object columnId;

  /// Zero-based index of the containing lane.
  final int laneIndex;

  /// Zero-based index of the span within its lane.
  final int spanIndex;

  /// The span's label (`MzTimelineSpan.label`).
  final String label;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzTimelineSpanTarget &&
          other.scopeId == scopeId &&
          other.columnId == columnId &&
          other.laneIndex == laneIndex &&
          other.spanIndex == spanIndex &&
          other.label == label);

  @override
  int get hashCode => Object.hash(
    MzTimelineSpanTarget,
    scopeId,
    columnId,
    laneIndex,
    spanIndex,
    label,
  );

  @override
  String toString() =>
      'MzTimelineSpanTarget(scopeId: $scopeId, columnId: $columnId, '
      'laneIndex: $laneIndex, spanIndex: $spanIndex, label: $label)';
}

/// Semantic target for a timeline body cell at [rowIndex] and [columnId].
final class MzTimelineCellTarget extends MzTimelineSemanticTarget {
  /// Creates an [MzTimelineCellTarget] for [rowIndex] and [columnId].
  const MzTimelineCellTarget({
    required this.rowIndex,
    required this.columnId,
    required this.hasBar,
    super.scopeId,
    this.rowKey,
  });

  /// Zero-based delegate row index.
  final int rowIndex;

  /// The identifier of the timeline column (`MzColumn.id`).
  final Object columnId;

  /// Optional stable row key returned by `MzTableDelegate.rowKey`.
  final Object? rowKey;

  /// Whether this cell currently displays a bar.
  final bool hasBar;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzTimelineCellTarget &&
          other.scopeId == scopeId &&
          other.rowIndex == rowIndex &&
          other.columnId == columnId &&
          other.rowKey == rowKey &&
          other.hasBar == hasBar);

  @override
  int get hashCode => Object.hash(
    MzTimelineCellTarget,
    scopeId,
    rowIndex,
    columnId,
    rowKey,
    hasBar,
  );

  @override
  String toString() =>
      'MzTimelineCellTarget(scopeId: $scopeId, rowIndex: $rowIndex, '
      'columnId: $columnId, rowKey: $rowKey, hasBar: $hasBar)';
}

/// Semantic target for a timeline bar or milestone inside a row cell.
final class MzTimelineBarTarget extends MzTimelineSemanticTarget {
  /// Creates an [MzTimelineBarTarget] for [rowIndex] and [columnId].
  const MzTimelineBarTarget({
    required this.rowIndex,
    required this.columnId,
    required this.milestone,
    super.scopeId,
    this.rowKey,
  });

  /// Zero-based delegate row index.
  final int rowIndex;

  /// The identifier of the timeline column (`MzColumn.id`).
  final Object columnId;

  /// Optional stable row key returned by `MzTableDelegate.rowKey`.
  final Object? rowKey;

  /// Whether this bar is rendered as a milestone diamond.
  final bool milestone;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzTimelineBarTarget &&
          other.scopeId == scopeId &&
          other.rowIndex == rowIndex &&
          other.columnId == columnId &&
          other.rowKey == rowKey &&
          other.milestone == milestone);

  @override
  int get hashCode => Object.hash(
    MzTimelineBarTarget,
    scopeId,
    rowIndex,
    columnId,
    rowKey,
    milestone,
  );

  @override
  String toString() =>
      'MzTimelineBarTarget(scopeId: $scopeId, rowIndex: $rowIndex, '
      'columnId: $columnId, rowKey: $rowKey, milestone: $milestone)';
}

/// Semantic target for an offscreen scroll-to-bar arrow control inside a row
/// cell.
final class MzTimelineOffscreenArrowTarget extends MzTimelineSemanticTarget {
  /// Creates an [MzTimelineOffscreenArrowTarget] for [rowIndex] and [columnId].
  const MzTimelineOffscreenArrowTarget({
    required this.rowIndex,
    required this.columnId,
    required this.forward,
    super.scopeId,
    this.rowKey,
  });

  /// Zero-based delegate row index.
  final int rowIndex;

  /// The identifier of the timeline column (`MzColumn.id`).
  final Object columnId;

  /// Optional stable row key returned by `MzTableDelegate.rowKey`.
  final Object? rowKey;

  /// Whether the offscreen bar lies later (`true`) or earlier (`false`) than
  /// the visible range.
  final bool forward;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzTimelineOffscreenArrowTarget &&
          other.scopeId == scopeId &&
          other.rowIndex == rowIndex &&
          other.columnId == columnId &&
          other.rowKey == rowKey &&
          other.forward == forward);

  @override
  int get hashCode => Object.hash(
    MzTimelineOffscreenArrowTarget,
    scopeId,
    rowIndex,
    columnId,
    rowKey,
    forward,
  );

  @override
  String toString() =>
      'MzTimelineOffscreenArrowTarget(scopeId: $scopeId, rowIndex: $rowIndex, '
      'columnId: $columnId, rowKey: $rowKey, forward: $forward)';
}

/// Semantic target for the [MzTimelineLinks] dependency overlay container.
final class MzTimelineLinksOverlayTarget extends MzTimelineSemanticTarget {
  /// Creates an [MzTimelineLinksOverlayTarget] for [columnId].
  const MzTimelineLinksOverlayTarget({required this.columnId, super.scopeId});

  /// The identifier of the timeline column (`MzColumn.id`).
  final Object columnId;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzTimelineLinksOverlayTarget &&
          other.scopeId == scopeId &&
          other.columnId == columnId);

  @override
  int get hashCode =>
      Object.hash(MzTimelineLinksOverlayTarget, scopeId, columnId);

  @override
  String toString() =>
      'MzTimelineLinksOverlayTarget(scopeId: $scopeId, columnId: $columnId)';
}

/// Semantic target for an individual dependency line (`MzTimelineLink`) inside
/// [MzTimelineLinks].
final class MzTimelineLinkTarget extends MzTimelineSemanticTarget {
  /// Creates an [MzTimelineLinkTarget] for dependency [linkIndex] between
  /// [from] and [to].
  const MzTimelineLinkTarget({
    required this.columnId,
    required this.linkIndex,
    required this.from,
    required this.to,
    required this.type,
    required this.critical,
    required this.conflict,
    super.scopeId,
  });

  /// The identifier of the timeline column (`MzColumn.id`).
  final Object columnId;

  /// Zero-based index of the link in `MzTimelineLinks.links`.
  final int linkIndex;

  /// Source row key (`MzTimelineLink.from`).
  final Object from;

  /// Target row key (`MzTimelineLink.to`).
  final Object to;

  /// Dependency type (`MzTimelineLink.type`).
  final MzTimelineLinkType type;

  /// Whether the dependency is on the critical path.
  final bool critical;

  /// Whether the dependency dates conflict.
  final bool conflict;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzTimelineLinkTarget &&
          other.scopeId == scopeId &&
          other.columnId == columnId &&
          other.linkIndex == linkIndex &&
          other.from == from &&
          other.to == to &&
          other.type == type &&
          other.critical == critical &&
          other.conflict == conflict);

  @override
  int get hashCode => Object.hash(
    MzTimelineLinkTarget,
    scopeId,
    columnId,
    linkIndex,
    from,
    to,
    type,
    critical,
    conflict,
  );

  @override
  String toString() =>
      'MzTimelineLinkTarget(scopeId: $scopeId, columnId: $columnId, '
      'linkIndex: $linkIndex, from: $from, to: $to, type: $type, '
      'critical: $critical, conflict: $conflict)';
}

/// Semantic target for a bar hover/focus card overlay.
final class MzTimelineHoverCardTarget extends MzTimelineSemanticTarget {
  /// Creates an [MzTimelineHoverCardTarget] for [rowIndex] and [columnId].
  const MzTimelineHoverCardTarget({
    required this.rowIndex,
    required this.columnId,
    super.scopeId,
    this.rowKey,
  });

  /// Zero-based delegate row index.
  final int rowIndex;

  /// The identifier of the timeline column (`MzColumn.id`).
  final Object columnId;

  /// Optional stable row key returned by `MzTableDelegate.rowKey`.
  final Object? rowKey;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzTimelineHoverCardTarget &&
          other.scopeId == scopeId &&
          other.rowIndex == rowIndex &&
          other.columnId == columnId &&
          other.rowKey == rowKey);

  @override
  int get hashCode => Object.hash(
    MzTimelineHoverCardTarget,
    scopeId,
    rowIndex,
    columnId,
    rowKey,
  );

  @override
  String toString() =>
      'MzTimelineHoverCardTarget(scopeId: $scopeId, rowIndex: $rowIndex, '
      'columnId: $columnId, rowKey: $rowKey)';
}

/// Resolves [SemanticsProperties] for [MzTimelineSemanticTarget] nodes on
/// demand.
///
/// Typedef alias for `MzSemanticsResolver<MzTimelineSemanticTarget>`. Resolvers
/// are invoked strictly inside [RenderObject.describeSemanticsConfiguration]
/// and [RenderObject.assembleSemanticsNode] while semantics are active, so
/// timelines pay zero resolver overhead when accessibility and UI-automation
/// semantics are off.
///
/// See also:
///
///  * [MzSemanticsResolver], the generic resolver engine.
///  * [MzTimelineSemantics], which provides a resolver to descendant timelines
///    and overlays.
///  * [MzTimeline.semantics], which overrides semantics for a single timeline.
typedef MzTimelineSemanticsResolver =
    MzSemanticsResolver<MzTimelineSemanticTarget>;

/// Supplies an [MzTimelineSemanticsResolver] and optional [scopeId] to
/// descendant [MzTimeline], [MzTimelineHeader], timeline cells,
/// [MzTimelineLinks], and hover card overlays.
///
/// Extends [InheritedTheme] so overlays opened via [InheritedTheme.capture]
/// inherit the effective semantics resolver and scope automatically. Use
/// [MzTimelineSemantics.merge] to layer overrides onto an ancestor resolver.
///
/// Kept independent from `MzTimelineThemeData` so theme lerping and paint
/// caches remain untouched.
class MzTimelineSemantics extends InheritedTheme {
  /// Creates an [MzTimelineSemantics] that supplies [resolver] and optional
  /// [scopeId] to [child].
  const MzTimelineSemantics({
    required this.resolver,
    required super.child,
    this.scopeId,
    super.key,
  }) : _empty = false;

  /// Internal pass-through sentinel keeping the widget tree shape fixed when
  /// toggling widget-level semantics between `null` and non-null.
  @internal
  const MzTimelineSemantics.empty({required super.child, super.key})
    : resolver = MzSemanticsResolver.disabled,
      scopeId = null,
      _empty = true;

  final bool _empty;

  /// Layers [resolver] and/or [scopeId] over the nearest enclosing
  /// [MzTimelineSemantics] via [MzSemanticsResolver.merge].
  static Widget merge({
    required Widget child,
    MzTimelineSemanticsResolver? resolver,
    String? scopeId,
    Key? key,
  }) => Builder(
    key: key,
    builder: (context) {
      final parent = context
          .dependOnInheritedWidgetOfExactType<MzTimelineSemantics>();
      final parentResolver = parent == null || parent._empty
          ? null
          : parent.resolver;
      final parentScope = parent == null || parent._empty
          ? null
          : parent.scopeId;
      final merged = MzSemanticsResolver.merge(parentResolver, resolver);
      return MzTimelineSemantics(
        resolver: merged ?? MzSemanticsResolver.disabled,
        scopeId: scopeId ?? parentScope,
        child: child,
      );
    },
  );

  /// The semantics resolver applied to descendant timeline widgets.
  final MzTimelineSemanticsResolver resolver;

  /// Optional scope identifier forwarded to resolved
  /// [MzTimelineSemanticTarget.scopeId] values unless overridden by a
  /// descendant.
  final String? scopeId;

  /// Returns the nearest [MzTimelineSemanticsResolver] from [context], or
  /// [MzSemanticsResolver.disabled] if no [MzTimelineSemantics] ancestor
  /// exists.
  static MzTimelineSemanticsResolver of(BuildContext context) =>
      maybeOf(context) ?? MzSemanticsResolver.disabled;

  /// Returns the nearest [MzTimelineSemanticsResolver] from [context], or
  /// `null` if no [MzTimelineSemantics] ancestor exists.
  static MzTimelineSemanticsResolver? maybeOf(BuildContext context) {
    final widget = context
        .dependOnInheritedWidgetOfExactType<MzTimelineSemantics>();
    return widget == null || widget._empty ? null : widget.resolver;
  }

  /// Returns the nearest inherited [scopeId] from [context], or `null` if none
  /// is set.
  static String? scopeIdOf(BuildContext context) {
    final widget = context
        .dependOnInheritedWidgetOfExactType<MzTimelineSemantics>();
    return widget == null || widget._empty ? null : widget.scopeId;
  }

  @override
  Widget wrap(BuildContext context, Widget child) => _empty
      ? MzTimelineSemantics.empty(child: child)
      : MzTimelineSemantics(resolver: resolver, scopeId: scopeId, child: child);

  @override
  bool updateShouldNotify(MzTimelineSemantics oldWidget) =>
      _empty != oldWidget._empty ||
      resolver != oldWidget.resolver ||
      scopeId != oldWidget.scopeId;

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(
        DiagnosticsProperty<MzTimelineSemanticsResolver>('resolver', resolver),
      )
      ..add(StringProperty('scopeId', scopeId, defaultValue: null));
  }
}

/// Convenience helper that wraps [child] in an [MzSemanticsAnnotation] reading
/// the ambient [MzTimelineSemantics] from [context], keeping the widget tree
/// overhead zero when no active resolver exists.
@internal
Widget mzWrapTimelineSemantics(
  BuildContext context, {
  required MzTimelineSemanticTarget Function(String? scopeId) target,
  required Widget child,
}) {
  final resolver = MzTimelineSemantics.maybeOf(context);
  if (resolver == null || resolver.isDisabled) return child;
  final scopeId = MzTimelineSemantics.scopeIdOf(context);
  return MzSemanticsAnnotation<MzTimelineSemanticTarget>(
    resolver: resolver,
    target: target(scopeId),
    child: child,
  );
}
