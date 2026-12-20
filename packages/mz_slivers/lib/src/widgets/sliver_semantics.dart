/// @docImport 'package:mz_slivers/src/reorder/handle.dart';
/// @docImport 'package:mz_slivers/src/widgets/sliver.dart';
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_slivers/src/semantics/semantics_core.dart';

/// Identifies a semantic node inside an [MzSliver] so an
/// [MzSliverSemanticsResolver] can attach [SemanticsProperties] lazily when
/// accessibility or UI-automation semantics are active.
///
/// Pattern-match on the concrete subtypes ([MzSliverViewTarget] and
/// [MzSliverDragHandleTarget]) to provide identifiers or custom accessibility
/// annotations without allocating wrappers during `build`.
///
/// See also:
///
///  * [MzSliverSemanticsResolver], which maps targets to [SemanticsProperties].
///  * [MzSliverSemantics], which supplies a resolver to a subtree.
@immutable
sealed class MzSliverSemanticTarget {
  /// Creates an [MzSliverSemanticTarget] with an optional [scopeId].
  const MzSliverSemanticTarget({this.scopeId});

  /// Optional identifier of the enclosing [MzSliver] or [MzSliverSemantics]
  /// scope (`MzSliver.semanticsId` or `MzSliverSemantics.scopeId`).
  final String? scopeId;
}

/// Semantic target representing the root [MzSliver] viewport node itself.
///
/// See also:
///
///  * [MzSliverDragHandleTarget], which targets a row's [MzDragHandle].
final class MzSliverViewTarget extends MzSliverSemanticTarget {
  /// Creates an [MzSliverViewTarget] for the sliver identified by [scopeId].
  const MzSliverViewTarget({super.scopeId});

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzSliverViewTarget && other.scopeId == scopeId);

  @override
  int get hashCode => Object.hash(MzSliverViewTarget, scopeId);

  @override
  String toString() => 'MzSliverViewTarget(scopeId: $scopeId)';
}

/// Semantic target representing an [MzDragHandle] inside a reorderable
/// [MzSliver] item.
///
/// See also:
///
///  * [MzDragHandle], which resolves this target when semantics are active.
final class MzSliverDragHandleTarget extends MzSliverSemanticTarget {
  /// Creates an [MzSliverDragHandleTarget] for the item at [index].
  const MzSliverDragHandleTarget({
    super.scopeId,
    required this.index,
    this.itemKey,
  });

  /// Zero-based data index of the item owning the drag handle.
  final int index;

  /// Optional widget key of the item owning the drag handle, when keyed.
  final Object? itemKey;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzSliverDragHandleTarget &&
          other.scopeId == scopeId &&
          other.index == index &&
          other.itemKey == itemKey);

  @override
  int get hashCode =>
      Object.hash(MzSliverDragHandleTarget, scopeId, index, itemKey);

  @override
  String toString() =>
      'MzSliverDragHandleTarget(scopeId: $scopeId, index: $index, '
      'itemKey: $itemKey)';
}

/// Resolves [SemanticsProperties] for [MzSliverSemanticTarget] nodes on demand.
///
/// Typedef alias for `MzSemanticsResolver<MzSliverSemanticTarget>`. Resolvers
/// are invoked strictly inside [RenderObject.describeSemanticsConfiguration],
/// so they incur zero runtime work while semantics are disabled.
///
/// Use the default constructor for full [SemanticsProperties] control,
/// [MzSemanticsResolver.identifiers] for identifier-only annotation,
/// [MzSemanticsResolver.disabled] to opt a subtree or widget out of inherited
/// resolvers, and [MzSemanticsResolver.merge] to layer a child resolver over a
/// parent resolver with target-level fallback and field-level property merging.
///
/// When passing an inline closure inside `build`, provide a stable
/// [MzSemanticsResolver.identity] token so parent rebuilds do not trigger
/// spurious semantics updates.
///
/// ```dart
/// MzSliverSemantics(
///   resolver: MzSliverSemanticsResolver.identifiers(
///     (target) => switch (target) {
///       MzSliverViewTarget(:final scopeId) =>
///         scopeId == null ? null : 'sliver.$scopeId',
///       MzSliverDragHandleTarget(:final scopeId, :final index) =>
///         '${scopeId ?? 'sliver'}.drag.$index',
///     },
///     identity: 'sliver-ids',
///   ),
///   child: sliver,
/// )
/// ```
///
/// See also:
///
///  * [MzSemanticsResolver], the generic resolver engine.
///  * [MzSliverSemantics], which provides a resolver to descendant slivers.
///  * [MzSliver.semantics], which overrides semantics for a single sliver.
typedef MzSliverSemanticsResolver = MzSemanticsResolver<MzSliverSemanticTarget>;

/// Supplies an [MzSliverSemanticsResolver] and optional [scopeId] to descendant
/// [MzSliver] and [MzDragHandle] widgets.
///
/// Extends [InheritedTheme] so routes and overlays captured via
/// [InheritedTheme.capture] inherit the active semantics resolver. Use
/// [MzSliverSemantics.merge] to layer overrides over an ancestor resolver.
///
/// See also:
///
///  * [MzSliverSemanticsResolver], which resolves [SemanticsProperties] for
///    each [MzSliverSemanticTarget].
///  * [MzSliver.semantics], which layers widget-level overrides on one sliver.
class MzSliverSemantics extends InheritedTheme {
  /// Creates an [MzSliverSemantics] that supplies [resolver] and optional
  /// [scopeId] to [child].
  const MzSliverSemantics({
    required this.resolver,
    required super.child,
    this.scopeId,
    super.key,
  }) : _empty = false;

  /// Internal pass-through sentinel keeping the widget tree shape fixed when
  /// toggling widget-level semantics between `null` and non-null.
  @internal
  const MzSliverSemantics.empty({required super.child, super.key})
    : resolver = MzSemanticsResolver.disabled,
      scopeId = null,
      _empty = true;

  final bool _empty;

  /// Layers [resolver] and/or [scopeId] over the nearest enclosing
  /// [MzSliverSemantics] via [MzSemanticsResolver.merge].
  static Widget merge({
    MzSliverSemanticsResolver? resolver,
    String? scopeId,
    required Widget child,
    Key? key,
  }) => Builder(
    key: key,
    builder: (context) {
      final parent = context
          .dependOnInheritedWidgetOfExactType<MzSliverSemantics>();
      final parentResolver = parent == null || parent._empty
          ? null
          : parent.resolver;
      final parentScope = parent == null || parent._empty
          ? null
          : parent.scopeId;
      final merged = MzSemanticsResolver.merge(parentResolver, resolver);
      return MzSliverSemantics(
        resolver: merged ?? MzSemanticsResolver.disabled,
        scopeId: scopeId ?? parentScope,
        child: child,
      );
    },
  );

  /// The semantics resolver applied to descendant slivers and drag handles.
  final MzSliverSemanticsResolver resolver;

  /// Optional scope identifier forwarded to resolved
  /// [MzSliverSemanticTarget.scopeId] values unless overridden by a descendant.
  final String? scopeId;

  /// Returns the nearest [MzSliverSemanticsResolver] from [context], or
  /// [MzSemanticsResolver.disabled] if no [MzSliverSemantics] ancestor exists.
  static MzSliverSemanticsResolver of(BuildContext context) =>
      maybeOf(context) ?? MzSemanticsResolver.disabled;

  /// Returns the nearest [MzSliverSemanticsResolver] from [context], or `null`
  /// if no [MzSliverSemantics] ancestor exists.
  static MzSliverSemanticsResolver? maybeOf(BuildContext context) {
    final widget = context
        .dependOnInheritedWidgetOfExactType<MzSliverSemantics>();
    return widget == null || widget._empty ? null : widget.resolver;
  }

  /// Returns the nearest inherited [scopeId] from [context], or `null` if none
  /// is set.
  static String? scopeIdOf(BuildContext context) {
    final widget = context
        .dependOnInheritedWidgetOfExactType<MzSliverSemantics>();
    return widget == null || widget._empty ? null : widget.scopeId;
  }

  @override
  Widget wrap(BuildContext context, Widget child) => _empty
      ? MzSliverSemantics.empty(child: child)
      : MzSliverSemantics(resolver: resolver, scopeId: scopeId, child: child);

  @override
  bool updateShouldNotify(MzSliverSemantics oldWidget) =>
      _empty != oldWidget._empty ||
      resolver != oldWidget.resolver ||
      scopeId != oldWidget.scopeId;

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(
        DiagnosticsProperty<MzSliverSemanticsResolver>('resolver', resolver),
      )
      ..add(StringProperty('scopeId', scopeId, defaultValue: null));
  }
}
