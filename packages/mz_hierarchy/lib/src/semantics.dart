/// Lazy accessibility and QA semantics integration for `mz_hierarchy`.
///
/// Reuses [MzSemanticsResolver], [MzSemanticsAnnotation], and
/// [mzMergeSemanticsProperties] from `mz_slivers` so global QA identifiers and
/// accessibility overrides work uniformly across the `mz` package suite with
/// zero per-node overhead when semantics are inactive.
///
/// @docImport 'package:mz_slivers/mz_slivers.dart';
/// @docImport 'hierarchy_view.dart';
/// @docImport 'types.dart';
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_hierarchy/src/types.dart';
import 'package:mz_slivers/mz_slivers.dart'
    show MzSemanticsAnnotation, MzSemanticsResolver;

/// Identifies a semantic node inside an [MzHierarchyView] so an
/// [MzHierarchySemanticsResolver] can attach [SemanticsProperties] lazily when
/// accessibility or UI-automation semantics are active.
///
/// Pattern-match on the sealed subtypes ([MzHierarchyViewportTarget],
/// [MzHierarchyNodeTarget], and [MzHierarchyToggleTarget]) to assign QA
/// identifiers or custom accessibility metadata.
@immutable
sealed class MzHierarchySemanticsTarget {
  /// Creates an [MzHierarchySemanticsTarget] with an optional [scopeId].
  const MzHierarchySemanticsTarget({this.scopeId});

  /// Optional identifier of the enclosing [MzHierarchyView] or
  /// [MzHierarchySemantics] scope.
  final String? scopeId;
}

/// Semantic target representing the root [MzHierarchyView] viewport canvas.
final class MzHierarchyViewportTarget extends MzHierarchySemanticsTarget {
  /// Creates an [MzHierarchyViewportTarget] for the view identified by
  /// [scopeId].
  const MzHierarchyViewportTarget({super.scopeId});

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzHierarchyViewportTarget && other.scopeId == scopeId);

  @override
  int get hashCode => Object.hash(MzHierarchyViewportTarget, scopeId);

  @override
  String toString() => 'MzHierarchyViewportTarget(scopeId: $scopeId)';
}

/// Semantic target representing an individual node card inside an
/// [MzHierarchyView].
final class MzHierarchyNodeTarget extends MzHierarchySemanticsTarget {
  /// Creates an [MzHierarchyNodeTarget] for the node identified by [nodeKey].
  const MzHierarchyNodeTarget({
    required this.nodeKey,
    required this.depth,
    required this.isSelected,
    required this.isExpanded,
    required this.hasChildren,
    required this.isAssistant,
    super.scopeId,
  });

  /// Unique key of the node returned by `keyOf`.
  final String nodeKey;

  /// Zero-based depth of the node from the root level.
  final int depth;

  /// Whether the node is currently selected.
  final bool isSelected;

  /// Whether the node is currently expanded.
  final bool isExpanded;

  /// Whether the node has at least one child in the dataset.
  final bool hasChildren;

  /// Whether the node is classified as an assistant / staff report.
  final bool isAssistant;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzHierarchyNodeTarget &&
          other.scopeId == scopeId &&
          other.nodeKey == nodeKey &&
          other.depth == depth &&
          other.isSelected == isSelected &&
          other.isExpanded == isExpanded &&
          other.hasChildren == hasChildren &&
          other.isAssistant == isAssistant);

  @override
  int get hashCode => Object.hash(
    MzHierarchyNodeTarget,
    scopeId,
    nodeKey,
    depth,
    isSelected,
    isExpanded,
    hasChildren,
    isAssistant,
  );

  @override
  String toString() =>
      'MzHierarchyNodeTarget(scopeId: $scopeId, nodeKey: $nodeKey, '
      'depth: $depth, isSelected: $isSelected, isExpanded: $isExpanded)';
}

/// Semantic target representing an expand/collapse toggle control inside a
/// hierarchy node card (see [MzHierarchyExpandToggle]).
final class MzHierarchyToggleTarget extends MzHierarchySemanticsTarget {
  /// Creates an [MzHierarchyToggleTarget] for the node identified by [nodeKey].
  const MzHierarchyToggleTarget({
    required this.nodeKey,
    required this.isExpanded,
    required this.childCount,
    super.scopeId,
  });

  /// Unique key of the owning node.
  final String nodeKey;

  /// Whether the owning node is currently expanded.
  final bool isExpanded;

  /// Total direct child count of the owning node.
  final int childCount;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzHierarchyToggleTarget &&
          other.scopeId == scopeId &&
          other.nodeKey == nodeKey &&
          other.isExpanded == isExpanded &&
          other.childCount == childCount);

  @override
  int get hashCode => Object.hash(
    MzHierarchyToggleTarget,
    scopeId,
    nodeKey,
    isExpanded,
    childCount,
  );

  @override
  String toString() =>
      'MzHierarchyToggleTarget(scopeId: $scopeId, nodeKey: $nodeKey, '
      'isExpanded: $isExpanded, childCount: $childCount)';
}

/// Resolves [SemanticsProperties] for [MzHierarchySemanticsTarget] nodes on
/// demand.
///
/// Typedef alias for `MzSemanticsResolver<MzHierarchySemanticsTarget>`.
typedef MzHierarchySemanticsResolver =
    MzSemanticsResolver<MzHierarchySemanticsTarget>;

/// Supplies an [MzHierarchySemanticsResolver] and optional [scopeId] to
/// descendant [MzHierarchyView] and [MzHierarchyExpandToggle] widgets.
///
/// Extends [InheritedTheme] so routes and overlays captured via
/// [InheritedTheme.capture] inherit the effective semantics resolver.
class MzHierarchySemantics extends InheritedTheme {
  /// Creates an [MzHierarchySemantics] supplying [resolver] and optional
  /// [scopeId] to [child].
  const MzHierarchySemantics({
    required this.resolver,
    required super.child,
    this.scopeId,
    super.key,
  }) : _empty = false;

  const MzHierarchySemantics._empty({required super.child, super.key})
    : resolver = MzSemanticsResolver.disabled,
      scopeId = null,
      _empty = true;

  /// Internal pass-through sentinel keeping the widget tree shape stable.
  static Widget empty({required Widget child, Key? key}) =>
      MzHierarchySemantics._empty(key: key, child: child);

  final bool _empty;

  /// The semantics resolver applied to descendant hierarchy views and toggles.
  final MzHierarchySemanticsResolver resolver;

  /// Optional scope identifier forwarded to resolved targets unless overridden
  /// by a descendant.
  final String? scopeId;

  /// Layers [resolver] and/or [scopeId] over the nearest enclosing
  /// [MzHierarchySemantics] via [MzSemanticsResolver.merge].
  static Widget merge({
    required Widget child,
    MzHierarchySemanticsResolver? resolver,
    String? scopeId,
    Key? key,
  }) => Builder(
    key: key,
    builder: (context) {
      final parent = context
          .dependOnInheritedWidgetOfExactType<MzHierarchySemantics>();
      final parentResolver = parent == null || parent._empty
          ? null
          : parent.resolver;
      final parentScope = parent == null || parent._empty
          ? null
          : parent.scopeId;
      final merged = MzSemanticsResolver.merge(parentResolver, resolver);
      return MzHierarchySemantics(
        resolver: merged ?? MzSemanticsResolver.disabled,
        scopeId: scopeId ?? parentScope,
        child: child,
      );
    },
  );

  /// Returns the nearest [MzHierarchySemanticsResolver] from [context], or
  /// [MzSemanticsResolver.disabled] if none is installed.
  static MzHierarchySemanticsResolver of(BuildContext context) =>
      maybeOf(context) ?? MzSemanticsResolver.disabled;

  /// Returns the nearest [MzHierarchySemanticsResolver] from [context], or
  /// `null` if none is installed.
  static MzHierarchySemanticsResolver? maybeOf(BuildContext context) {
    final widget = context
        .dependOnInheritedWidgetOfExactType<MzHierarchySemantics>();
    return widget == null || widget._empty ? null : widget.resolver;
  }

  /// Returns the nearest inherited [scopeId] from [context], or `null`.
  static String? scopeIdOf(BuildContext context) {
    final widget = context
        .dependOnInheritedWidgetOfExactType<MzHierarchySemantics>();
    return widget == null || widget._empty ? null : widget.scopeId;
  }

  @override
  Widget wrap(BuildContext context, Widget child) => _empty
      ? MzHierarchySemantics._empty(child: child)
      : MzHierarchySemantics(
          resolver: resolver,
          scopeId: scopeId,
          child: child,
        );

  @override
  bool updateShouldNotify(MzHierarchySemantics oldWidget) =>
      _empty != oldWidget._empty ||
      resolver != oldWidget.resolver ||
      scopeId != oldWidget.scopeId;

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(
        DiagnosticsProperty<MzHierarchySemanticsResolver>('resolver', resolver),
      )
      ..add(StringProperty('scopeId', scopeId, defaultValue: null));
  }
}

/// Convenience widget for a node card's expand/collapse toggle button.
///
/// Wires tap handling, screen-reader button/expanded semantics, and the ambient
/// [MzHierarchySemanticsResolver] for [MzHierarchyToggleTarget].
class MzHierarchyExpandToggle extends StatelessWidget {
  /// Creates an [MzHierarchyExpandToggle] bound to [info].
  const MzHierarchyExpandToggle({
    super.key,
    required this.info,
    required this.child,
    this.onTap,
    this.semanticLabel,
    this.hitTestBehavior = HitTestBehavior.opaque,
  });

  /// Metadata of the node whose subtree this control toggles.
  final MzHierarchyNodeInfo info;

  /// Visual content of the toggle (for example, a chevron or count badge).
  final Widget child;

  /// Optional override callback.
  ///
  /// Defaults to [MzHierarchyNodeInfo.onToggleExpand].
  final VoidCallback? onTap;

  /// Optional accessibility label. Defaults to `'Collapse N reports'` or
  /// `'Expand N reports'`.
  final String? semanticLabel;

  /// Hit test behavior passed to the underlying [GestureDetector].
  final HitTestBehavior hitTestBehavior;

  @override
  Widget build(BuildContext context) {
    final effectiveOnTap = onTap ?? info.onToggleExpand;
    final actionVerb = info.isExpanded ? 'Collapse' : 'Expand';
    final countNoun = info.childCount == 1 ? 'child' : 'children';
    final label = semanticLabel ?? '$actionVerb ${info.childCount} $countNoun';

    final resolver = MzHierarchySemantics.maybeOf(context);
    final scopeId = MzHierarchySemantics.scopeIdOf(context);
    final textDirection = Directionality.maybeOf(context) ?? TextDirection.ltr;

    return MzSemanticsAnnotation<MzHierarchySemanticsTarget>(
      resolver: resolver,
      target: MzHierarchyToggleTarget(
        scopeId: scopeId,
        nodeKey: info.key,
        isExpanded: info.isExpanded,
        childCount: info.childCount,
      ),
      textDirection: textDirection,
      baseSignature: (label, info.isExpanded, effectiveOnTap != null),
      describeBase: (config) {
        config
          ..isSemanticBoundary = true
          ..isButton = true
          ..isEnabled = effectiveOnTap != null
          ..isExpanded = info.isExpanded
          ..label = label
          ..textDirection = textDirection;
        if (effectiveOnTap != null) {
          config.onTap = effectiveOnTap;
        }
      },
      child: GestureDetector(
        behavior: hitTestBehavior,
        onTap: effectiveOnTap,
        child: child,
      ),
    );
  }
}
