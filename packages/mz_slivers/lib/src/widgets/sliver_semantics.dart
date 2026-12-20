/// @docImport 'package:mz_slivers/src/reorder/handle.dart';
/// @docImport 'package:mz_slivers/src/widgets/sliver.dart';
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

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
/// Resolvers are invoked strictly inside
/// [RenderObject.describeSemanticsConfiguration], so they incur zero runtime
/// work while semantics are disabled.
///
/// Use the default constructor for full [SemanticsProperties] control,
/// [MzSliverSemanticsResolver.identifiers] for identifier-only annotation,
/// [MzSliverSemanticsResolver.disabled] to opt a subtree or widget out of
/// inherited resolvers, and [MzSliverSemanticsResolver.merge] to layer a child
/// resolver over a parent resolver with target-level fallback and field-level
/// property merging.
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
///   ),
///   child: sliver,
/// )
/// ```
///
/// See also:
///
///  * [MzSliverSemantics], which provides a resolver to descendant slivers.
///  * [MzSliver.semantics], which overrides semantics for a single sliver.
@immutable
class MzSliverSemanticsResolver with Diagnosticable {
  /// Creates an [MzSliverSemanticsResolver] that delegates to [builder].
  const MzSliverSemanticsResolver(
    SemanticsProperties? Function(MzSliverSemanticTarget target) builder,
  ) : _builder = builder,
      _identifierBuilder = null,
      _parent = null,
      _child = null,
      isDisabled = false;

  /// Creates an [MzSliverSemanticsResolver] that wraps any non-null identifier
  /// returned by [builder] into `SemanticsProperties(identifier: id)`.
  const MzSliverSemanticsResolver.identifiers(
    String? Function(MzSliverSemanticTarget target) builder,
  ) : _builder = null,
      _identifierBuilder = builder,
      _parent = null,
      _child = null,
      isDisabled = false;

  const MzSliverSemanticsResolver._disabled()
    : _builder = null,
      _identifierBuilder = null,
      _parent = null,
      _child = null,
      isDisabled = true;

  const MzSliverSemanticsResolver._merged(
    MzSliverSemanticsResolver parent,
    MzSliverSemanticsResolver child,
  ) : _builder = null,
      _identifierBuilder = null,
      _parent = parent,
      _child = child,
      isDisabled = false;

  /// Sentinel resolver that disables semantics injection and stops inheritance
  /// from ancestor [MzSliverSemantics] resolvers.
  static const MzSliverSemanticsResolver disabled =
      MzSliverSemanticsResolver._disabled();

  final SemanticsProperties? Function(MzSliverSemanticTarget target)? _builder;
  final String? Function(MzSliverSemanticTarget target)? _identifierBuilder;
  final MzSliverSemanticsResolver? _parent;
  final MzSliverSemanticsResolver? _child;

  /// Whether this resolver is the [disabled] opt-out sentinel.
  final bool isDisabled;

  /// Layers [child] over [parent] with target-level fallback and field-level
  /// [SemanticsProperties] merging.
  ///
  /// Returns [parent] when [child] is `null`, [disabled] when [child] is
  /// [disabled] (without consulting [parent]), and [child] when [parent] is
  /// `null` or [disabled]. When both [parent] and [child] are active and return
  /// non-null properties for the same target, non-null fields from [child]
  /// override [parent] while omitted fields inherit from [parent] (merging
  /// [SemanticsProperties.customSemanticsActions] maps).
  static MzSliverSemanticsResolver? merge(
    MzSliverSemanticsResolver? parent,
    MzSliverSemanticsResolver? child,
  ) {
    if (child == null) return parent;
    if (child.isDisabled) return disabled;
    if (parent == null || parent.isDisabled) return child;
    return MzSliverSemanticsResolver._merged(parent, child);
  }

  /// Resolves [SemanticsProperties] for [target], or returns `null` when this
  /// resolver is [disabled] or leaves [target] unannotated.
  SemanticsProperties? resolve(MzSliverSemanticTarget target) {
    if (isDisabled) return null;
    if (_builder case final builder?) return builder(target);
    if (_identifierBuilder case final idBuilder?) {
      final id = idBuilder(target);
      return id == null ? null : SemanticsProperties(identifier: id);
    }
    final base = _parent?.resolve(target);
    final override = _child?.resolve(target);
    if (base == null) return override;
    if (override == null) return base;
    return mzMergeSliverSemanticsProperties(base, override);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzSliverSemanticsResolver &&
          other.isDisabled == isDisabled &&
          other._builder == _builder &&
          other._identifierBuilder == _identifierBuilder &&
          other._parent == _parent &&
          other._child == _child);

  @override
  int get hashCode =>
      Object.hash(isDisabled, _builder, _identifierBuilder, _parent, _child);

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(FlagProperty('disabled', value: isDisabled, ifTrue: 'disabled'))
      ..add(ObjectFlagProperty<Function>.has('builder', _builder))
      ..add(
        ObjectFlagProperty<Function>.has(
          'identifierBuilder',
          _identifierBuilder,
        ),
      )
      ..add(
        DiagnosticsProperty<MzSliverSemanticsResolver>(
          'parent',
          _parent,
          defaultValue: null,
        ),
      )
      ..add(
        DiagnosticsProperty<MzSliverSemanticsResolver>(
          'child',
          _child,
          defaultValue: null,
        ),
      );
  }
}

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
    : resolver = MzSliverSemanticsResolver.disabled,
      scopeId = null,
      _empty = true;

  final bool _empty;

  /// Layers [resolver] and/or [scopeId] over the nearest enclosing
  /// [MzSliverSemantics] via [MzSliverSemanticsResolver.merge].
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
      final merged = MzSliverSemanticsResolver.merge(
        parent?.resolver,
        resolver,
      );
      return MzSliverSemantics(
        resolver: merged ?? MzSliverSemanticsResolver.disabled,
        scopeId: scopeId ?? parent?.scopeId,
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
  /// [MzSliverSemanticsResolver.disabled] if no [MzSliverSemantics] ancestor
  /// exists.
  static MzSliverSemanticsResolver of(BuildContext context) =>
      maybeOf(context) ?? MzSliverSemanticsResolver.disabled;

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

/// Merges [child] over [parent] field-by-field so non-null fields from [child]
/// override [parent] while omitted fields inherit from [parent].
@internal
SemanticsProperties mzMergeSliverSemanticsProperties(
  SemanticsProperties parent,
  SemanticsProperties child,
) {
  final hasChildLabel = child.label != null || child.attributedLabel != null;
  final hasChildValue = child.value != null || child.attributedValue != null;
  final hasChildInc =
      child.increasedValue != null || child.attributedIncreasedValue != null;
  final hasChildDec =
      child.decreasedValue != null || child.attributedDecreasedValue != null;
  final hasChildHint = child.hint != null || child.attributedHint != null;
  final link = child.link ?? parent.link;
  final linkUrl = (link ?? false) ? (child.linkUrl ?? parent.linkUrl) : null;
  final hintOverrides = switch ((parent.hintOverrides, child.hintOverrides)) {
    (final p?, final c?) => SemanticsHintOverrides(
      onTapHint: c.onTapHint ?? p.onTapHint,
      onLongPressHint: c.onLongPressHint ?? p.onLongPressHint,
    ),
    (final p, final c) => c ?? p,
  };
  final customActions = switch ((
    parent.customSemanticsActions,
    child.customSemanticsActions,
  )) {
    (final p?, final c?) => <CustomSemanticsAction, VoidCallback>{...p, ...c},
    (final p, final c) => c ?? p,
  };
  return SemanticsProperties(
    enabled: child.enabled ?? parent.enabled,
    checked: child.checked ?? parent.checked,
    mixed: child.mixed ?? parent.mixed,
    expanded: child.expanded ?? parent.expanded,
    selected: child.selected ?? parent.selected,
    toggled: child.toggled ?? parent.toggled,
    button: child.button ?? parent.button,
    link: link,
    linkUrl: linkUrl,
    header: child.header ?? parent.header,
    headingLevel: child.headingLevel ?? parent.headingLevel,
    textField: child.textField ?? parent.textField,
    slider: child.slider ?? parent.slider,
    keyboardKey: child.keyboardKey ?? parent.keyboardKey,
    readOnly: child.readOnly ?? parent.readOnly,
    focused: child.focused ?? parent.focused,
    accessibilityFocusBlockType:
        child.accessibilityFocusBlockType ?? parent.accessibilityFocusBlockType,
    inMutuallyExclusiveGroup:
        child.inMutuallyExclusiveGroup ?? parent.inMutuallyExclusiveGroup,
    hidden: child.hidden ?? parent.hidden,
    obscured: child.obscured ?? parent.obscured,
    multiline: child.multiline ?? parent.multiline,
    scopesRoute: child.scopesRoute ?? parent.scopesRoute,
    namesRoute: child.namesRoute ?? parent.namesRoute,
    image: child.image ?? parent.image,
    liveRegion: child.liveRegion ?? parent.liveRegion,
    isRequired: child.isRequired ?? parent.isRequired,
    maxValueLength: child.maxValueLength ?? parent.maxValueLength,
    currentValueLength: child.currentValueLength ?? parent.currentValueLength,
    identifier: child.identifier ?? parent.identifier,
    traversalParentIdentifier:
        child.traversalParentIdentifier ?? parent.traversalParentIdentifier,
    traversalChildIdentifier:
        child.traversalChildIdentifier ?? parent.traversalChildIdentifier,
    label: hasChildLabel ? child.label : parent.label,
    attributedLabel: hasChildLabel
        ? child.attributedLabel
        : parent.attributedLabel,
    value: hasChildValue ? child.value : parent.value,
    attributedValue: hasChildValue
        ? child.attributedValue
        : parent.attributedValue,
    increasedValue: hasChildInc ? child.increasedValue : parent.increasedValue,
    attributedIncreasedValue: hasChildInc
        ? child.attributedIncreasedValue
        : parent.attributedIncreasedValue,
    decreasedValue: hasChildDec ? child.decreasedValue : parent.decreasedValue,
    attributedDecreasedValue: hasChildDec
        ? child.attributedDecreasedValue
        : parent.attributedDecreasedValue,
    hint: hasChildHint ? child.hint : parent.hint,
    attributedHint: hasChildHint ? child.attributedHint : parent.attributedHint,
    tooltip: child.tooltip ?? parent.tooltip,
    hintOverrides: hintOverrides,
    textDirection: child.textDirection ?? parent.textDirection,
    sortKey: child.sortKey ?? parent.sortKey,
    tagForChildren: child.tagForChildren ?? parent.tagForChildren,
    role: child.role ?? parent.role,
    controlsNodes: child.controlsNodes ?? parent.controlsNodes,
    inputType: child.inputType ?? parent.inputType,
    validationResult: child.validationResult != SemanticsValidationResult.none
        ? child.validationResult
        : parent.validationResult,
    hitTestBehavior: child.hitTestBehavior ?? parent.hitTestBehavior,
    minValue: child.minValue ?? parent.minValue,
    maxValue: child.maxValue ?? parent.maxValue,
    onTap: child.onTap ?? parent.onTap,
    onLongPress: child.onLongPress ?? parent.onLongPress,
    onScrollLeft: child.onScrollLeft ?? parent.onScrollLeft,
    onScrollRight: child.onScrollRight ?? parent.onScrollRight,
    onScrollUp: child.onScrollUp ?? parent.onScrollUp,
    onScrollDown: child.onScrollDown ?? parent.onScrollDown,
    onIncrease: child.onIncrease ?? parent.onIncrease,
    onDecrease: child.onDecrease ?? parent.onDecrease,
    onCopy: child.onCopy ?? parent.onCopy,
    onCut: child.onCut ?? parent.onCut,
    onPaste: child.onPaste ?? parent.onPaste,
    onMoveCursorForwardByCharacter:
        child.onMoveCursorForwardByCharacter ??
        parent.onMoveCursorForwardByCharacter,
    onMoveCursorBackwardByCharacter:
        child.onMoveCursorBackwardByCharacter ??
        parent.onMoveCursorBackwardByCharacter,
    onMoveCursorForwardByWord:
        child.onMoveCursorForwardByWord ?? parent.onMoveCursorForwardByWord,
    onMoveCursorBackwardByWord:
        child.onMoveCursorBackwardByWord ?? parent.onMoveCursorBackwardByWord,
    onSetSelection: child.onSetSelection ?? parent.onSetSelection,
    onSetText: child.onSetText ?? parent.onSetText,
    onDidGainAccessibilityFocus:
        child.onDidGainAccessibilityFocus ?? parent.onDidGainAccessibilityFocus,
    onDidLoseAccessibilityFocus:
        child.onDidLoseAccessibilityFocus ?? parent.onDidLoseAccessibilityFocus,
    onFocus: child.onFocus ?? parent.onFocus,
    onDismiss: child.onDismiss ?? parent.onDismiss,
    onExpand: child.onExpand ?? parent.onExpand,
    onCollapse: child.onCollapse ?? parent.onCollapse,
    customSemanticsActions: customActions,
  );
}

/// Overlays non-null fields from [properties] onto [config] without wiping
/// built-in annotations already set on [config].
@internal
void mzApplySliverSemanticsProperties(
  SemanticsConfiguration config,
  SemanticsProperties properties, {
  TextDirection? textDirection,
  bool preserveBoundary = false,
}) {
  final savedBoundary = config.isSemanticBoundary;
  final savedExplicit = config.explicitChildNodes;
  if (properties.enabled case final v?) config.isEnabled = v;
  if (properties.checked case final v?) config.isChecked = v;
  if (properties.mixed case final v?) config.isCheckStateMixed = v;
  if (properties.expanded case final v?) config.isExpanded = v;
  if (properties.selected case final v?) config.isSelected = v;
  if (properties.toggled case final v?) config.isToggled = v;
  if (properties.button case final v?) config.isButton = v;
  if (properties.link case final v?) config.isLink = v;
  if (properties.linkUrl case final v?) config.linkUrl = v;
  if (properties.header case final v?) config.isHeader = v;
  if (properties.headingLevel case final v?) config.headingLevel = v;
  if (properties.textField case final v?) config.isTextField = v;
  if (properties.slider case final v?) config.isSlider = v;
  if (properties.keyboardKey case final v?) config.isKeyboardKey = v;
  if (properties.readOnly case final v?) config.isReadOnly = v;
  if (properties.focused case final v?) config.isFocused = v;
  if (properties.accessibilityFocusBlockType case final v?) {
    config.accessibilityFocusBlockType = v;
  }
  if (properties.inMutuallyExclusiveGroup case final v?) {
    config.isInMutuallyExclusiveGroup = v;
  }
  if (properties.hidden case final v?) config.isHidden = v;
  if (properties.obscured case final v?) config.isObscured = v;
  if (properties.multiline case final v?) config.isMultiline = v;
  if (properties.scopesRoute case final v?) {
    config.scopesRoute = v;
    if (v && !preserveBoundary) config.explicitChildNodes = true;
  }
  if (properties.namesRoute case final v?) config.namesRoute = v;
  if (properties.image case final v?) config.isImage = v;
  if (properties.liveRegion case final v?) config.liveRegion = v;
  if (properties.isRequired case final v?) config.isRequired = v;
  if (properties.maxValueLength case final v?) config.maxValueLength = v;
  if (properties.currentValueLength case final v?) {
    config.currentValueLength = v;
  }
  if (properties.identifier case final v?) {
    config.identifier = v;
    if (!preserveBoundary) config.isSemanticBoundary = true;
  }
  if (properties.traversalParentIdentifier case final v?) {
    config.traversalParentIdentifier = v;
  }
  if (properties.traversalChildIdentifier case final v?) {
    config.traversalChildIdentifier = v;
  }
  var needsDirection = false;
  if (properties.attributedLabel case final v?) {
    config.attributedLabel = v;
    needsDirection = true;
  } else if (properties.label case final v?) {
    config.label = v;
    needsDirection = true;
  }
  if (properties.attributedValue case final v?) {
    config.attributedValue = v;
    needsDirection = true;
  } else if (properties.value case final v?) {
    config.value = v;
    needsDirection = true;
  }
  if (properties.attributedIncreasedValue case final v?) {
    config.attributedIncreasedValue = v;
    needsDirection = true;
  } else if (properties.increasedValue case final v?) {
    config.increasedValue = v;
    needsDirection = true;
  }
  if (properties.attributedDecreasedValue case final v?) {
    config.attributedDecreasedValue = v;
    needsDirection = true;
  } else if (properties.decreasedValue case final v?) {
    config.decreasedValue = v;
    needsDirection = true;
  }
  if (properties.attributedHint case final v?) {
    config.attributedHint = v;
    needsDirection = true;
  } else if (properties.hint case final v?) {
    config.hint = v;
    needsDirection = true;
  }
  if (properties.tooltip case final v?) {
    config.tooltip = v;
    needsDirection = true;
  }
  if (properties.hintOverrides case final v? when v.isNotEmpty) {
    config.hintOverrides = v;
  }
  if (properties.textDirection case final v?) {
    config.textDirection = v;
  } else if (needsDirection &&
      config.textDirection == null &&
      textDirection != null) {
    config.textDirection = textDirection;
  }
  if (properties.sortKey case final v?) config.sortKey = v;
  if (properties.tagForChildren case final v?) config.addTagForChildren(v);
  if (properties.role case final v?) config.role = v;
  if (properties.controlsNodes case final v?) config.controlsNodes = v;
  if (properties.inputType case final v?) config.inputType = v;
  if (properties.validationResult != SemanticsValidationResult.none) {
    config.validationResult = properties.validationResult;
  }
  if (properties.hitTestBehavior case final v?) config.hitTestBehavior = v;
  if (properties.minValue case final v?) config.minValue = v;
  if (properties.maxValue case final v?) config.maxValue = v;
  if (properties.onTap case final v?) config.onTap = v;
  if (properties.onLongPress case final v?) config.onLongPress = v;
  if (properties.onScrollLeft case final v?) config.onScrollLeft = v;
  if (properties.onScrollRight case final v?) config.onScrollRight = v;
  if (properties.onScrollUp case final v?) config.onScrollUp = v;
  if (properties.onScrollDown case final v?) config.onScrollDown = v;
  if (properties.onIncrease case final v?) config.onIncrease = v;
  if (properties.onDecrease case final v?) config.onDecrease = v;
  if (properties.onCopy case final v?) config.onCopy = v;
  if (properties.onCut case final v?) config.onCut = v;
  if (properties.onPaste case final v?) config.onPaste = v;
  if (properties.onMoveCursorForwardByCharacter case final v?) {
    config.onMoveCursorForwardByCharacter = v;
  }
  if (properties.onMoveCursorBackwardByCharacter case final v?) {
    config.onMoveCursorBackwardByCharacter = v;
  }
  if (properties.onMoveCursorForwardByWord case final v?) {
    config.onMoveCursorForwardByWord = v;
  }
  if (properties.onMoveCursorBackwardByWord case final v?) {
    config.onMoveCursorBackwardByWord = v;
  }
  if (properties.onSetSelection case final v?) config.onSetSelection = v;
  if (properties.onSetText case final v?) config.onSetText = v;
  if (properties.onDidGainAccessibilityFocus case final v?) {
    config.onDidGainAccessibilityFocus = v;
  }
  if (properties.onDidLoseAccessibilityFocus case final v?) {
    config.onDidLoseAccessibilityFocus = v;
  }
  if (properties.onFocus case final v?) config.onFocus = v;
  if (properties.onDismiss case final v?) config.onDismiss = v;
  if (properties.onExpand case final v?) config.onExpand = v;
  if (properties.onCollapse case final v?) config.onCollapse = v;
  if (properties.customSemanticsActions case final actions?
      when actions.isNotEmpty) {
    config.customSemanticsActions = config.customSemanticsActions.isEmpty
        ? actions
        : <CustomSemanticsAction, VoidCallback>{
            ...config.customSemanticsActions,
            ...actions,
          };
  }
  if (preserveBoundary) {
    config
      ..isSemanticBoundary = savedBoundary
      ..explicitChildNodes = savedExplicit;
  }
}

/// Lazy box wrapper that resolves [target] through [resolver] strictly inside
/// [RenderObject.describeSemanticsConfiguration].
@internal
class MzSliverSemanticsSlot extends SingleChildRenderObjectWidget {
  /// Creates an [MzSliverSemanticsSlot] wrapping [child].
  const MzSliverSemanticsSlot({
    super.key,
    required this.resolver,
    required this.target,
    this.textDirection,
    super.child,
  });

  /// Resolver queried only when semantics are enabled.
  final MzSliverSemanticsResolver? resolver;

  /// Target passed to [resolver].
  final MzSliverSemanticTarget target;

  /// Fallback text direction used when resolved properties supply a label,
  /// value, hint, or tooltip without specifying
  /// [SemanticsProperties.textDirection].
  final TextDirection? textDirection;

  @override
  RenderMzSliverSemanticsSlot createRenderObject(BuildContext context) =>
      RenderMzSliverSemanticsSlot(
        resolver: resolver,
        target: target,
        textDirection: textDirection ?? Directionality.maybeOf(context),
      );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderMzSliverSemanticsSlot renderObject,
  ) => renderObject.update(
    resolver: resolver,
    target: target,
    textDirection: textDirection ?? Directionality.maybeOf(context),
  );
}

/// Mixin for [RenderObject]s that defer resolver calls until semantics are
/// active (`owner?.semanticsOwner != null`), while still invalidating cached
/// empty configurations if semantics are enabled after initial `attach()`.
@internal
mixin MzLazySemanticsMixin on RenderObject {
  bool _waitingForSemantics = false;

  /// Returns `true` when semantics are currently active and the resolver may
  /// run. Otherwise registers a one-shot listener (once attached) to re-run
  /// [describeSemanticsConfiguration] if semantics turn on later, and returns
  /// `false`.
  bool get shouldResolveSemantics {
    if (owner?.semanticsOwner != null) {
      stopWaitingForSemantics();
      return true;
    }
    if (!_waitingForSemantics && attached) {
      _waitingForSemantics = true;
      SemanticsBinding.instance.addSemanticsEnabledListener(
        _onSemanticsEnabledChanged,
      );
    }
    return false;
  }

  void _onSemanticsEnabledChanged() {
    if (!SemanticsBinding.instance.semanticsEnabled) return;
    stopWaitingForSemantics();
    if (attached) markNeedsSemanticsUpdate();
  }

  /// Removes any pending semantics-enabled listener.
  void stopWaitingForSemantics() {
    if (!_waitingForSemantics) return;
    _waitingForSemantics = false;
    SemanticsBinding.instance.removeSemanticsEnabledListener(
      _onSemanticsEnabledChanged,
    );
  }

  @override
  void assembleSemanticsNode(
    SemanticsNode node,
    SemanticsConfiguration config,
    Iterable<SemanticsNode> children,
  ) {
    // Work around Flutter 3.47.x where SemanticsNode diffing omits identifier
    // changes, causing identifier-only updates to skip
    // SemanticsOwner.sendSemanticsUpdate().
    if (node.identifier != config.identifier) {
      node.areUserActionsBlocked = !node.areUserActionsBlocked;
    }
    super.assembleSemanticsNode(node, config, children);
  }

  @override
  void detach() {
    stopWaitingForSemantics();
    super.detach();
  }
}

/// Render object for [MzSliverSemanticsSlot].
@internal
class RenderMzSliverSemanticsSlot extends RenderProxyBox
    with MzLazySemanticsMixin {
  /// Creates a [RenderMzSliverSemanticsSlot].
  RenderMzSliverSemanticsSlot({
    required MzSliverSemanticsResolver? resolver,
    required MzSliverSemanticTarget target,
    TextDirection? textDirection,
  }) : _resolver = resolver,
       _target = target,
       _textDirection = textDirection;

  MzSliverSemanticsResolver? _resolver;
  MzSliverSemanticTarget _target;
  TextDirection? _textDirection;

  /// Updates the slot inputs and marks semantics dirty only when changed.
  void update({
    required MzSliverSemanticsResolver? resolver,
    required MzSliverSemanticTarget target,
    TextDirection? textDirection,
  }) {
    if (_resolver == resolver &&
        _target == target &&
        _textDirection == textDirection) {
      return;
    }
    _resolver = resolver;
    _target = target;
    _textDirection = textDirection;
    if (resolver == null || resolver.isDisabled) {
      stopWaitingForSemantics();
    }
    markNeedsSemanticsUpdate();
  }

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    final resolver = _resolver;
    if (resolver == null || resolver.isDisabled) return;
    if (!shouldResolveSemantics) return;
    final props = resolver.resolve(_target);
    if (props == null) return;
    mzApplySliverSemanticsProperties(
      config,
      props,
      textDirection: _textDirection,
    );
  }
}
