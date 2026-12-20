/// Shared lazy semantics primitives for `mz_slivers` and downstream packages.
///
/// Provides [MzSemanticsResolver], [mzMergeSemanticsProperties],
/// [mzApplySemanticsProperties], [MzLazySemanticsMixin],
/// [MzSemanticsAnnotation], and [MzSliverSemanticsAnnotation] so packages can
/// attach [SemanticsProperties] lazily inside
/// [RenderObject.describeSemanticsConfiguration] with zero per-item overhead
/// when semantics are inactive.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Resolves [SemanticsProperties] for semantic targets of type [T] on demand.
///
/// Resolvers are invoked strictly inside
/// [RenderObject.describeSemanticsConfiguration] and
/// [RenderObject.assembleSemanticsNode] while semantics are active, so widgets
/// incur zero resolver overhead when accessibility and UI-automation semantics
/// are disabled.
///
/// Use the default constructor for full [SemanticsProperties] control,
/// [MzSemanticsResolver.identifiers] for identifier-only annotation,
/// [MzSemanticsResolver.disabled] to opt a widget or subtree out of inherited
/// resolvers, and [MzSemanticsResolver.merge] to layer a child resolver over a
/// parent resolver with target-level fallback and field-level property merging.
///
/// When constructing a resolver with an inline closure inside `build`, pass a
/// stable [identity] token (such as a string or record of captured inputs) so
/// parent rebuilds do not compare fresh closure instances as unequal and
/// trigger spurious [RenderObject.markNeedsSemanticsUpdate] invalidations.
/// Static functions and top-level tear-offs can omit [identity] because Dart
/// guarantees canonical tear-off equality.
///
/// ```dart
/// final resolver = MzSemanticsResolver<String>.identifiers(
///   (target) => 'item.$target',
///   identity: 'items',
/// );
/// ```
@immutable
class MzSemanticsResolver<T> with Diagnosticable {
  /// Creates an [MzSemanticsResolver] that delegates to [builder].
  ///
  /// When [identity] is non-null, equality and [hashCode] compare [identity]
  /// (and resolver kind) instead of [builder] closure identity.
  const MzSemanticsResolver(
    SemanticsProperties? Function(T target) builder, {
    this.identity,
  }) : _builder = builder,
       _identifierBuilder = null,
       _parent = null,
       _child = null,
       isDisabled = false;

  /// Creates an [MzSemanticsResolver] that wraps any non-null identifier
  /// returned by [builder] into `SemanticsProperties(identifier: id)`.
  ///
  /// When [identity] is non-null, equality and [hashCode] compare [identity]
  /// (and resolver kind) instead of [builder] closure identity.
  const MzSemanticsResolver.identifiers(
    String? Function(T target) builder, {
    this.identity,
  }) : _builder = null,
       _identifierBuilder = builder,
       _parent = null,
       _child = null,
       isDisabled = false;

  const MzSemanticsResolver._disabled()
    : _builder = null,
      _identifierBuilder = null,
      _parent = null,
      _child = null,
      identity = null,
      isDisabled = true;

  const MzSemanticsResolver._merged(
    MzSemanticsResolver<T> parent,
    MzSemanticsResolver<T> child,
  ) : _builder = null,
      _identifierBuilder = null,
      _parent = parent,
      _child = child,
      identity = null,
      isDisabled = false;

  /// Sentinel resolver that disables semantics injection and stops inheritance
  /// from ancestor semantics themes.
  ///
  /// Typed as `MzSemanticsResolver<Never>` so it is assignable to
  /// `MzSemanticsResolver<T>` for any target type `T`.
  static const MzSemanticsResolver<Never> disabled =
      _DisabledMzSemanticsResolver();

  final Function? _builder;
  final Function? _identifierBuilder;
  final MzSemanticsResolver<T>? _parent;
  final MzSemanticsResolver<T>? _child;

  /// Optional stable equality key for inline closures created inside `build`.
  ///
  /// When non-null, [operator ==] and [hashCode] compare [identity] (together
  /// with whether this resolver was built with [MzSemanticsResolver.new] or
  /// [MzSemanticsResolver.identifiers]) instead of closure identity. Include
  /// any mutable inputs captured by the closure (for example, a record such as
  /// `('orders', filter)`) so updates still flush semantics immediately.
  final Object? identity;

  /// Whether this resolver is the [disabled] opt-out sentinel.
  final bool isDisabled;

  /// Whether this resolver only produces [SemanticsProperties.identifier]
  /// values and can therefore take the zero-allocation [applyTo] fast path.
  ///
  /// Returns `true` for [MzSemanticsResolver.identifiers] and for merges whose
  /// parent and child resolvers are both identifier-only, and `false` for
  /// [disabled] and full-[SemanticsProperties] resolvers.
  bool get isIdentifierOnly =>
      !isDisabled &&
      (_identifierBuilder != null ||
          (_parent != null &&
              _child != null &&
              _parent.isIdentifierOnly &&
              _child.isIdentifierOnly));

  /// Layers [child] over [parent] with target-level fallback and field-level
  /// [SemanticsProperties] merging.
  ///
  /// Returns [parent] when [child] is `null`, [disabled] when [child] is
  /// [disabled] (without consulting [parent]), and [child] when [parent] is
  /// `null` or [disabled]. When both [parent] and [child] are active and return
  /// non-null properties for the same target, non-null fields from [child]
  /// override [parent] while omitted fields inherit from [parent] (merging
  /// [SemanticsProperties.customSemanticsActions] maps and
  /// [SemanticsProperties.hintOverrides]).
  static MzSemanticsResolver<R>? merge<R>(
    MzSemanticsResolver<R>? parent,
    MzSemanticsResolver<R>? child,
  ) {
    if (child == null) return parent;
    if (child.isDisabled) return disabled;
    if (parent == null || parent.isDisabled) return child;
    return MzSemanticsResolver<R>._merged(parent, child);
  }

  /// Resolves [SemanticsProperties] for [target], or returns `null` when this
  /// resolver is [disabled] or leaves [target] unannotated.
  SemanticsProperties? resolve(T target) {
    if (isDisabled) return null;
    if (_builder case final SemanticsProperties? Function(T) builder) {
      return builder(target);
    }
    if (_identifierBuilder case final String? Function(T) idBuilder) {
      final id = idBuilder(target);
      return id == null ? null : SemanticsProperties(identifier: id);
    }
    final base = _parent?.resolve(target);
    final override = _child?.resolve(target);
    if (base == null) return override;
    if (override == null) return base;
    return mzMergeSemanticsProperties(base, override);
  }

  /// Resolves [target] and overlays any non-null properties onto [config].
  ///
  /// For identifier-only resolvers (and merges of identifier-only resolvers),
  /// writes [SemanticsConfiguration.identifier] directly without allocating
  /// a [SemanticsProperties] instance or scanning unused fields, and
  /// short-circuits the parent resolver when the child returns a non-null
  /// identifier.
  ///
  /// Returns `true` if any semantics property was applied to [config].
  bool applyTo(
    SemanticsConfiguration config,
    T target, {
    TextDirection? textDirection,
    bool preserveRole = false,
    bool preserveBoundary = false,
  }) {
    if (isDisabled) return false;
    if (_identifierBuilder case final String? Function(T) idBuilder) {
      final id = idBuilder(target);
      if (id == null) return false;
      config.identifier = id;
      if (!preserveBoundary) config.isSemanticBoundary = true;
      return true;
    }
    if (_parent != null &&
        _child != null &&
        _parent.isIdentifierOnly &&
        _child.isIdentifierOnly) {
      return _child.applyTo(
            config,
            target,
            textDirection: textDirection,
            preserveRole: preserveRole,
            preserveBoundary: preserveBoundary,
          ) ||
          _parent.applyTo(
            config,
            target,
            textDirection: textDirection,
            preserveRole: preserveRole,
            preserveBoundary: preserveBoundary,
          );
    }
    final props = resolve(target);
    if (props == null) return false;
    mzApplySemanticsProperties(
      config,
      props,
      textDirection: textDirection,
      preserveRole: preserveRole,
      preserveBoundary: preserveBoundary,
    );
    return true;
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! MzSemanticsResolver<Object?>) return false;
    if (other.isDisabled != isDisabled) return false;
    if (isDisabled) return true;
    if (identity != null || other.identity != null) {
      return identity == other.identity &&
          (_builder != null) == (other._builder != null) &&
          (_identifierBuilder != null) == (other._identifierBuilder != null);
    }
    return other._builder == _builder &&
        other._identifierBuilder == _identifierBuilder &&
        other._parent == _parent &&
        other._child == _child;
  }

  @override
  int get hashCode => identity != null
      ? Object.hash(
          isDisabled,
          _builder != null,
          _identifierBuilder != null,
          identity,
        )
      : Object.hash(isDisabled, _builder, _identifierBuilder, _parent, _child);

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(FlagProperty('disabled', value: isDisabled, ifTrue: 'disabled'))
      ..add(
        DiagnosticsProperty<Object>('identity', identity, defaultValue: null),
      )
      ..add(ObjectFlagProperty<Function>.has('builder', _builder))
      ..add(
        ObjectFlagProperty<Function>.has(
          'identifierBuilder',
          _identifierBuilder,
        ),
      )
      ..add(
        DiagnosticsProperty<MzSemanticsResolver<T>>(
          'parent',
          _parent,
          defaultValue: null,
        ),
      )
      ..add(
        DiagnosticsProperty<MzSemanticsResolver<T>>(
          'child',
          _child,
          defaultValue: null,
        ),
      );
  }
}

final class _DisabledMzSemanticsResolver extends MzSemanticsResolver<Never> {
  const _DisabledMzSemanticsResolver() : super._disabled();

  @override
  bool get isIdentifierOnly => false;

  @override
  SemanticsProperties? resolve(covariant Object? target) => null;

  @override
  bool applyTo(
    SemanticsConfiguration config,
    covariant Object? target, {
    TextDirection? textDirection,
    bool preserveRole = false,
    bool preserveBoundary = false,
  }) => false;
}

/// Merges [override] over [base] field-by-field so non-null fields from
/// [override] win while omitted fields inherit from [base].
///
/// Mutually exclusive plain/attributed string pairs (`label`/`attributedLabel`,
/// `value`/`attributedValue`, `increasedValue`/`attributedIncreasedValue`,
/// `decreasedValue`/`attributedDecreasedValue`, `hint`/`attributedHint`) are
/// resolved as pairs so overriding a plain field with an attributed field (or
/// vice versa) never sets both simultaneously.
///
/// [SemanticsProperties.hintOverrides] merges per-hint, and
/// [SemanticsProperties.customSemanticsActions] merges map entries with
/// [override] winning on duplicate keys.
SemanticsProperties mzMergeSemanticsProperties(
  SemanticsProperties base,
  SemanticsProperties override,
) {
  final hasOverrideLabel =
      override.label != null || override.attributedLabel != null;
  final hasOverrideValue =
      override.value != null || override.attributedValue != null;
  final hasOverrideInc =
      override.increasedValue != null ||
      override.attributedIncreasedValue != null;
  final hasOverrideDec =
      override.decreasedValue != null ||
      override.attributedDecreasedValue != null;
  final hasOverrideHint =
      override.hint != null || override.attributedHint != null;
  final link = override.link ?? base.link;
  final linkUrl = (link ?? false) ? (override.linkUrl ?? base.linkUrl) : null;
  final hintOverrides = switch ((base.hintOverrides, override.hintOverrides)) {
    (final b?, final o?) => SemanticsHintOverrides(
      onTapHint: o.onTapHint ?? b.onTapHint,
      onLongPressHint: o.onLongPressHint ?? b.onLongPressHint,
    ),
    (final b, final o) => o ?? b,
  };
  final customActions = switch ((
    base.customSemanticsActions,
    override.customSemanticsActions,
  )) {
    (final b?, final o?) => <CustomSemanticsAction, VoidCallback>{...b, ...o},
    (final b, final o) => o ?? b,
  };
  return SemanticsProperties(
    enabled: override.enabled ?? base.enabled,
    checked: override.checked ?? base.checked,
    mixed: override.mixed ?? base.mixed,
    expanded: override.expanded ?? base.expanded,
    selected: override.selected ?? base.selected,
    toggled: override.toggled ?? base.toggled,
    button: override.button ?? base.button,
    link: link,
    linkUrl: linkUrl,
    header: override.header ?? base.header,
    headingLevel: override.headingLevel ?? base.headingLevel,
    textField: override.textField ?? base.textField,
    slider: override.slider ?? base.slider,
    keyboardKey: override.keyboardKey ?? base.keyboardKey,
    readOnly: override.readOnly ?? base.readOnly,
    focused: override.focused ?? base.focused,
    accessibilityFocusBlockType:
        override.accessibilityFocusBlockType ??
        base.accessibilityFocusBlockType,
    inMutuallyExclusiveGroup:
        override.inMutuallyExclusiveGroup ?? base.inMutuallyExclusiveGroup,
    hidden: override.hidden ?? base.hidden,
    obscured: override.obscured ?? base.obscured,
    multiline: override.multiline ?? base.multiline,
    scopesRoute: override.scopesRoute ?? base.scopesRoute,
    namesRoute: override.namesRoute ?? base.namesRoute,
    image: override.image ?? base.image,
    liveRegion: override.liveRegion ?? base.liveRegion,
    isRequired: override.isRequired ?? base.isRequired,
    maxValueLength: override.maxValueLength ?? base.maxValueLength,
    currentValueLength: override.currentValueLength ?? base.currentValueLength,
    identifier: override.identifier ?? base.identifier,
    traversalParentIdentifier:
        override.traversalParentIdentifier ?? base.traversalParentIdentifier,
    traversalChildIdentifier:
        override.traversalChildIdentifier ?? base.traversalChildIdentifier,
    label: hasOverrideLabel ? override.label : base.label,
    attributedLabel: hasOverrideLabel
        ? override.attributedLabel
        : base.attributedLabel,
    value: hasOverrideValue ? override.value : base.value,
    attributedValue: hasOverrideValue
        ? override.attributedValue
        : base.attributedValue,
    increasedValue: hasOverrideInc
        ? override.increasedValue
        : base.increasedValue,
    attributedIncreasedValue: hasOverrideInc
        ? override.attributedIncreasedValue
        : base.attributedIncreasedValue,
    decreasedValue: hasOverrideDec
        ? override.decreasedValue
        : base.decreasedValue,
    attributedDecreasedValue: hasOverrideDec
        ? override.attributedDecreasedValue
        : base.attributedDecreasedValue,
    hint: hasOverrideHint ? override.hint : base.hint,
    attributedHint: hasOverrideHint
        ? override.attributedHint
        : base.attributedHint,
    tooltip: override.tooltip ?? base.tooltip,
    hintOverrides: hintOverrides,
    textDirection: override.textDirection ?? base.textDirection,
    sortKey: override.sortKey ?? base.sortKey,
    tagForChildren: override.tagForChildren ?? base.tagForChildren,
    role: override.role ?? base.role,
    controlsNodes: override.controlsNodes ?? base.controlsNodes,
    inputType: override.inputType ?? base.inputType,
    validationResult:
        override.validationResult != SemanticsValidationResult.none
        ? override.validationResult
        : base.validationResult,
    hitTestBehavior: override.hitTestBehavior ?? base.hitTestBehavior,
    minValue: override.minValue ?? base.minValue,
    maxValue: override.maxValue ?? base.maxValue,
    onTap: override.onTap ?? base.onTap,
    onLongPress: override.onLongPress ?? base.onLongPress,
    onScrollLeft: override.onScrollLeft ?? base.onScrollLeft,
    onScrollRight: override.onScrollRight ?? base.onScrollRight,
    onScrollUp: override.onScrollUp ?? base.onScrollUp,
    onScrollDown: override.onScrollDown ?? base.onScrollDown,
    onIncrease: override.onIncrease ?? base.onIncrease,
    onDecrease: override.onDecrease ?? base.onDecrease,
    onCopy: override.onCopy ?? base.onCopy,
    onCut: override.onCut ?? base.onCut,
    onPaste: override.onPaste ?? base.onPaste,
    onMoveCursorForwardByCharacter:
        override.onMoveCursorForwardByCharacter ??
        base.onMoveCursorForwardByCharacter,
    onMoveCursorBackwardByCharacter:
        override.onMoveCursorBackwardByCharacter ??
        base.onMoveCursorBackwardByCharacter,
    onMoveCursorForwardByWord:
        override.onMoveCursorForwardByWord ?? base.onMoveCursorForwardByWord,
    onMoveCursorBackwardByWord:
        override.onMoveCursorBackwardByWord ?? base.onMoveCursorBackwardByWord,
    onSetSelection: override.onSetSelection ?? base.onSetSelection,
    onSetText: override.onSetText ?? base.onSetText,
    onDidGainAccessibilityFocus:
        override.onDidGainAccessibilityFocus ??
        base.onDidGainAccessibilityFocus,
    onDidLoseAccessibilityFocus:
        override.onDidLoseAccessibilityFocus ??
        base.onDidLoseAccessibilityFocus,
    onFocus: override.onFocus ?? base.onFocus,
    onDismiss: override.onDismiss ?? base.onDismiss,
    onExpand: override.onExpand ?? base.onExpand,
    onCollapse: override.onCollapse ?? base.onCollapse,
    customSemanticsActions: customActions,
  );
}

/// Overlays non-null fields from [properties] onto [config] without wiping
/// built-in annotations already configured on [config].
///
/// When [preserveRole] is `true`, keeps the existing
/// [SemanticsConfiguration.role] intact so structural ARIA/platform roles
/// (such as `table -> row -> columnHeader/cell`) cannot be broken by overlays.
/// When [preserveBoundary] is `true`, keeps
/// [SemanticsConfiguration.isSemanticBoundary] and
/// [SemanticsConfiguration.explicitChildNodes] intact.
void mzApplySemanticsProperties(
  SemanticsConfiguration config,
  SemanticsProperties properties, {
  TextDirection? textDirection,
  bool preserveRole = false,
  bool preserveBoundary = false,
}) {
  final savedRole = config.role;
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
  if (!preserveRole) {
    if (properties.role case final v?) config.role = v;
  }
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
  if (preserveRole) config.role = savedRole;
  if (preserveBoundary) {
    config
      ..isSemanticBoundary = savedBoundary
      ..explicitChildNodes = savedExplicit;
  }
}

/// Mixin for [RenderObject]s that defer [MzSemanticsResolver] calls until
/// semantics are active (`owner?.semanticsOwner != null`), while still
/// invalidating cached empty configurations when semantics turn on later.
///
/// Also works around Flutter 3.47.x `SemanticsNode` diffing omitting
/// identifier-only updates by toggling [SemanticsNode.rect] before
/// [RenderObject.assembleSemanticsNode] updates the node.
mixin MzLazySemanticsMixin on RenderObject {
  static const SemanticsTag _kScrollSemanticsTag = SemanticsTag(
    'mz.sliver.scroll',
  );

  bool _waitingForSemantics = false;
  bool _emittedSemanticBoundary = false;
  bool _scrollSemanticsParity = false;
  double _lastSemanticsScrollOffset = double.nan;
  double _lastSemanticsOverlap = double.nan;
  double _lastSemanticsPaintExtent = double.nan;

  /// Returns `true` when semantics are currently active and a resolver may
  /// run. Otherwise registers a one-shot listener (once attached) to invoke
  /// [onSemanticsActivated] if semantics turn on later, and returns `false`.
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

  /// Called when semantics flip from disabled to enabled while waiting.
  ///
  /// Subclasses may override to also mark descendant render objects dirty.
  @protected
  void onSemanticsActivated() {
    if (attached) markNeedsSemanticsUpdate();
  }

  void _onSemanticsEnabledChanged() {
    if (!SemanticsBinding.instance.semanticsEnabled) return;
    stopWaitingForSemantics();
    onSemanticsActivated();
  }

  /// Removes any pending semantics-enabled listener.
  void stopWaitingForSemantics() {
    if (!_waitingForSemantics) return;
    _waitingForSemantics = false;
    SemanticsBinding.instance.removeSemanticsEnabledListener(
      _onSemanticsEnabledChanged,
    );
  }

  /// Marks [node] dirty when [config] changes `identifier` alone, working
  /// around Flutter 3.47.x `SemanticsNode` diffing skipping identifier-only
  /// updates in `SemanticsOwner.sendSemanticsUpdate`.
  ///
  /// Toggles [SemanticsNode.rect] to a distinct finite rectangle and restores
  /// it immediately so no semantic flags are mutated.
  static void markDirtyIfIdentifierChanged(
    SemanticsNode node,
    SemanticsConfiguration config,
  ) {
    if (node.identifier == config.identifier) return;
    final saved = node.rect;
    node
      ..rect = saved.isEmpty ? const Rect.fromLTWH(0, 0, 1, 1) : Rect.zero
      ..rect = saved;
  }

  /// Records whether this sliver emitted a semantic boundary in
  /// [RenderObject.describeSemanticsConfiguration] and applies the alternating
  /// scroll-invalidation tag when active.
  @protected
  void recordSliverSemanticsBoundary(SemanticsConfiguration config) {
    _emittedSemanticBoundary = config.isSemanticBoundary;
    if (_emittedSemanticBoundary && _scrollSemanticsParity) {
      config.addTagForChildren(_kScrollSemanticsTag);
    }
  }

  /// Invalidates child [SemanticsNode] transforms under [sliver] when semantics
  /// are active, [sliver] emitted a semantic boundary, and its scroll offset,
  /// overlap, or paint extent changed since the last semantics flush.
  ///
  /// Works around Flutter 3.47.x leaving unchanged child
  /// [SemanticsNode.transform]s stale when a semantic-boundary sliver scrolls
  /// without changing a child's size or visibility. Does zero work when
  /// semantics are inactive.
  @protected
  void invalidateSliverChildSemanticsOnScroll(RenderSliver sliver) {
    if (owner?.semanticsOwner == null || !_emittedSemanticBoundary) return;
    final c = sliver.constraints;
    final paintExtent = sliver.geometry?.paintExtent ?? 0;
    if (c.scrollOffset == _lastSemanticsScrollOffset &&
        c.overlap == _lastSemanticsOverlap &&
        paintExtent == _lastSemanticsPaintExtent) {
      return;
    }
    _lastSemanticsScrollOffset = c.scrollOffset;
    _lastSemanticsOverlap = c.overlap;
    _lastSemanticsPaintExtent = paintExtent;
    _scrollSemanticsParity = !_scrollSemanticsParity;
    markNeedsSemanticsUpdate();
  }

  void _resetScrollSemanticsGeometry() {
    _lastSemanticsScrollOffset = double.nan;
    _lastSemanticsOverlap = double.nan;
    _lastSemanticsPaintExtent = double.nan;
  }

  static bool _hasIncrementableAction(SemanticsConfiguration config) =>
      config.getActionHandler(SemanticsAction.increase) != null ||
      config.getActionHandler(SemanticsAction.decrease) != null;

  // On Flutter Web, when an ancestor (such as a scrolling TabBarView's
  // IgnorePointer) sets isBlockingUserActions, incrementable nodes temporarily
  // lose increase/decrease actions and render as GenericRole. When actions
  // return, SemanticObject replaces GenericRole with SemanticIncrementable and
  // only copies identifier/value attributes if they became dirty on that frame.
  // Deferring them while blocked makes them transition '' -> value on the exact
  // frame SemanticIncrementable is created.
  static SemanticsConfiguration _deferBlockedWebIncrementable(
    SemanticsConfiguration config,
  ) {
    if (!kIsWeb ||
        !config.isBlockingUserActions ||
        !_hasIncrementableAction(config)) {
      return config;
    }
    return config.copy()
      ..locale = config.locale
      ..identifier = ''
      ..value = ''
      ..increasedValue = ''
      ..decreasedValue = '';
  }

  @override
  void assembleSemanticsNode(
    SemanticsNode node,
    SemanticsConfiguration config,
    Iterable<SemanticsNode> children,
  ) {
    if (this case final RenderSliver sliver when sliver.geometry != null) {
      _lastSemanticsScrollOffset = sliver.constraints.scrollOffset;
      _lastSemanticsOverlap = sliver.constraints.overlap;
      _lastSemanticsPaintExtent = sliver.geometry!.paintExtent;
    }
    final effectiveConfig = _deferBlockedWebIncrementable(config);
    markDirtyIfIdentifierChanged(node, effectiveConfig);
    super.assembleSemanticsNode(node, effectiveConfig, children);
  }

  @override
  void clearSemantics() {
    _resetScrollSemanticsGeometry();
    super.clearSemantics();
  }

  @override
  void detach() {
    stopWaitingForSemantics();
    _resetScrollSemanticsGeometry();
    super.detach();
  }
}

mixin _MzSemanticsAnnotationRenderMixin<T extends Object>
    on RenderObject, MzLazySemanticsMixin {
  MzSemanticsResolver<T>? _resolver;
  T? _target;
  T? Function(RenderObject renderObject)? _targetBuilder;
  void Function(SemanticsConfiguration config)? _describeBase;
  Object? _baseSignature;
  bool _preserveRole = false;
  bool _preserveBoundary = false;
  bool _explicitChildNodes = false;
  bool _excludeSemantics = false;
  TextDirection? _textDirection;

  void _initAnnotation({
    required MzSemanticsResolver<T>? resolver,
    required T? target,
    required T? Function(RenderObject renderObject)? targetBuilder,
    required void Function(SemanticsConfiguration config)? describeBase,
    required Object? baseSignature,
    required bool preserveRole,
    required bool preserveBoundary,
    required bool explicitChildNodes,
    required bool excludeSemantics,
    required TextDirection? textDirection,
  }) {
    _resolver = resolver;
    _target = target;
    _targetBuilder = targetBuilder;
    _describeBase = describeBase;
    _baseSignature = baseSignature;
    _preserveRole = preserveRole;
    _preserveBoundary = preserveBoundary;
    _explicitChildNodes = explicitChildNodes;
    _excludeSemantics = excludeSemantics;
    _textDirection = textDirection;
  }

  /// Updates annotation inputs and calls [markNeedsSemanticsUpdate] only when
  /// a semantics-affecting input changed.
  void update({
    required MzSemanticsResolver<T>? resolver,
    required T? target,
    required T? Function(RenderObject renderObject)? targetBuilder,
    required void Function(SemanticsConfiguration config)? describeBase,
    required Object? baseSignature,
    required bool preserveRole,
    required bool preserveBoundary,
    required bool explicitChildNodes,
    required bool excludeSemantics,
    required TextDirection? textDirection,
  }) {
    _describeBase = describeBase;
    _targetBuilder = targetBuilder;
    if (_resolver == resolver &&
        _target == target &&
        _baseSignature == baseSignature &&
        _preserveRole == preserveRole &&
        _preserveBoundary == preserveBoundary &&
        _explicitChildNodes == explicitChildNodes &&
        _excludeSemantics == excludeSemantics &&
        _textDirection == textDirection) {
      _resolver = resolver;
      return;
    }
    _resolver = resolver;
    _target = target;
    _baseSignature = baseSignature;
    _preserveRole = preserveRole;
    _preserveBoundary = preserveBoundary;
    _explicitChildNodes = explicitChildNodes;
    _excludeSemantics = excludeSemantics;
    _textDirection = textDirection;
    if (resolver == null || resolver.isDisabled) {
      stopWaitingForSemantics();
    }
    markNeedsSemanticsUpdate();
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    if (_excludeSemantics) return;
    super.visitChildrenForSemantics(visitor);
  }

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    if (_explicitChildNodes) {
      config.explicitChildNodes = true;
    }
    _describeBase?.call(config);
    final resolver = _resolver;
    if (resolver != null && !resolver.isDisabled && shouldResolveSemantics) {
      final target = _target ?? _targetBuilder?.call(this);
      if (target != null) {
        resolver.applyTo(
          config,
          target,
          textDirection: _textDirection,
          preserveRole: _preserveRole,
          preserveBoundary: _preserveBoundary,
        );
      }
    }
    if (kIsWeb &&
        !config.isSemanticBoundary &&
        MzLazySemanticsMixin._hasIncrementableAction(config)) {
      config.isSemanticBoundary = true;
    }
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(
        DiagnosticsProperty<MzSemanticsResolver<T>>(
          'resolver',
          _resolver,
          defaultValue: null,
        ),
      )
      ..add(DiagnosticsProperty<T>('target', _target, defaultValue: null))
      ..add(
        FlagProperty(
          'preserveRole',
          value: _preserveRole,
          ifTrue: 'preserveRole',
        ),
      )
      ..add(
        FlagProperty(
          'preserveBoundary',
          value: _preserveBoundary,
          ifTrue: 'preserveBoundary',
        ),
      )
      ..add(
        FlagProperty(
          'explicitChildNodes',
          value: _explicitChildNodes,
          ifTrue: 'explicitChildNodes',
        ),
      )
      ..add(
        FlagProperty(
          'excludeSemantics',
          value: _excludeSemantics,
          ifTrue: 'excludeSemantics',
        ),
      )
      ..add(
        EnumProperty<TextDirection>(
          'textDirection',
          _textDirection,
          defaultValue: null,
        ),
      );
  }
}

abstract class _MzSemanticsAnnotationBase<T extends Object>
    extends SingleChildRenderObjectWidget {
  const _MzSemanticsAnnotationBase({
    super.key,
    required this.resolver,
    this.target,
    this.targetBuilder,
    this.describeBase,
    this.baseSignature,
    this.preserveRole = false,
    this.preserveBoundary = false,
    this.explicitChildNodes = false,
    this.excludeSemantics = false,
    this.textDirection,
    super.child,
  }) : assert(
         target != null || targetBuilder != null,
         'Either target or targetBuilder must be provided.',
       );

  /// Active resolver, or `null` / [MzSemanticsResolver.disabled] when no
  /// overlay applies.
  final MzSemanticsResolver<T>? resolver;

  /// Static target passed to [resolver].
  final T? target;

  /// Lazy target builder invoked only inside `describeSemanticsConfiguration`
  /// (for targets that inspect render-tree state such as ancestor row indices).
  final T? Function(RenderObject renderObject)? targetBuilder;

  /// Optional callback populating built-in semantics onto `config` before the
  /// resolver overlay is applied.
  final void Function(SemanticsConfiguration config)? describeBase;

  /// Value compared with `==` to detect built-in config changes for
  /// [describeBase].
  final Object? baseSignature;

  /// Whether [mzApplySemanticsProperties] preserves the built-in
  /// [SemanticsConfiguration.role].
  final bool preserveRole;

  /// Whether [mzApplySemanticsProperties] preserves built-in
  /// [SemanticsConfiguration.isSemanticBoundary] and
  /// [SemanticsConfiguration.explicitChildNodes] flags.
  final bool preserveBoundary;

  /// Whether to set [SemanticsConfiguration.explicitChildNodes] to `true`.
  final bool explicitChildNodes;

  /// Whether to exclude descendant render objects from the semantics tree.
  final bool excludeSemantics;

  /// Fallback text direction used when resolved properties supply text fields
  /// without specifying [SemanticsProperties.textDirection].
  final TextDirection? textDirection;

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _MzSemanticsAnnotationRenderMixin<T> renderObject,
  ) => renderObject.update(
    resolver: resolver,
    target: target,
    targetBuilder: targetBuilder,
    describeBase: describeBase,
    baseSignature: baseSignature,
    preserveRole: preserveRole,
    preserveBoundary: preserveBoundary,
    explicitChildNodes: explicitChildNodes,
    excludeSemantics: excludeSemantics,
    textDirection: textDirection ?? Directionality.maybeOf(context),
  );

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(
        DiagnosticsProperty<MzSemanticsResolver<T>>(
          'resolver',
          resolver,
          defaultValue: null,
        ),
      )
      ..add(DiagnosticsProperty<T>('target', target, defaultValue: null))
      ..add(ObjectFlagProperty<Function>.has('targetBuilder', targetBuilder))
      ..add(ObjectFlagProperty<Function>.has('describeBase', describeBase))
      ..add(
        DiagnosticsProperty<Object>(
          'baseSignature',
          baseSignature,
          defaultValue: null,
        ),
      )
      ..add(
        FlagProperty(
          'preserveRole',
          value: preserveRole,
          ifTrue: 'preserveRole',
        ),
      )
      ..add(
        FlagProperty(
          'preserveBoundary',
          value: preserveBoundary,
          ifTrue: 'preserveBoundary',
        ),
      )
      ..add(
        FlagProperty(
          'explicitChildNodes',
          value: explicitChildNodes,
          ifTrue: 'explicitChildNodes',
        ),
      )
      ..add(
        FlagProperty(
          'excludeSemantics',
          value: excludeSemantics,
          ifTrue: 'excludeSemantics',
        ),
      )
      ..add(
        EnumProperty<TextDirection>(
          'textDirection',
          textDirection,
          defaultValue: null,
        ),
      );
  }
}

/// Lazy box-protocol render widget that optionally populates a built-in
/// [SemanticsConfiguration] via [describeBase] and overlays resolved
/// [SemanticsProperties] for [target] (or [targetBuilder]) strictly inside
/// [RenderObject.describeSemanticsConfiguration] when semantics are active.
///
/// See also:
///
///  * [MzSliverSemanticsAnnotation], the sliver-protocol counterpart.
///  * [MzSemanticsResolver], which maps targets to [SemanticsProperties].
class MzSemanticsAnnotation<T extends Object>
    extends _MzSemanticsAnnotationBase<T> {
  /// Creates an [MzSemanticsAnnotation] wrapping [child].
  const MzSemanticsAnnotation({
    super.key,
    required super.resolver,
    super.target,
    super.targetBuilder,
    super.describeBase,
    super.baseSignature,
    super.preserveRole,
    super.preserveBoundary,
    super.explicitChildNodes,
    super.excludeSemantics,
    super.textDirection,
    super.child,
  });

  @override
  RenderMzSemanticsAnnotation<T> createRenderObject(BuildContext context) =>
      RenderMzSemanticsAnnotation<T>(
        resolver: resolver,
        target: target,
        targetBuilder: targetBuilder,
        describeBase: describeBase,
        baseSignature: baseSignature,
        preserveRole: preserveRole,
        preserveBoundary: preserveBoundary,
        explicitChildNodes: explicitChildNodes,
        excludeSemantics: excludeSemantics,
        textDirection: textDirection ?? Directionality.maybeOf(context),
      );
}

/// Box render object backing [MzSemanticsAnnotation].
class RenderMzSemanticsAnnotation<T extends Object> extends RenderProxyBox
    with MzLazySemanticsMixin, _MzSemanticsAnnotationRenderMixin<T> {
  /// Creates a [RenderMzSemanticsAnnotation].
  RenderMzSemanticsAnnotation({
    required MzSemanticsResolver<T>? resolver,
    T? target,
    T? Function(RenderObject renderObject)? targetBuilder,
    void Function(SemanticsConfiguration config)? describeBase,
    Object? baseSignature,
    bool preserveRole = false,
    bool preserveBoundary = false,
    bool explicitChildNodes = false,
    bool excludeSemantics = false,
    TextDirection? textDirection,
    RenderBox? child,
  }) : super(child) {
    _initAnnotation(
      resolver: resolver,
      target: target,
      targetBuilder: targetBuilder,
      describeBase: describeBase,
      baseSignature: baseSignature,
      preserveRole: preserveRole,
      preserveBoundary: preserveBoundary,
      explicitChildNodes: explicitChildNodes,
      excludeSemantics: excludeSemantics,
      textDirection: textDirection,
    );
  }
}

/// Lazy sliver-protocol render widget that optionally populates a built-in
/// [SemanticsConfiguration] via [describeBase] and overlays resolved
/// [SemanticsProperties] for [target] (or [targetBuilder]) strictly inside
/// [RenderObject.describeSemanticsConfiguration] when semantics are active.
///
/// See also:
///
///  * [MzSemanticsAnnotation], the box-protocol counterpart.
///  * [MzSemanticsResolver], which maps targets to [SemanticsProperties].
class MzSliverSemanticsAnnotation<T extends Object>
    extends _MzSemanticsAnnotationBase<T> {
  /// Creates an [MzSliverSemanticsAnnotation] wrapping [sliver].
  const MzSliverSemanticsAnnotation({
    super.key,
    required super.resolver,
    super.target,
    super.targetBuilder,
    super.describeBase,
    super.baseSignature,
    super.preserveRole,
    super.preserveBoundary,
    super.explicitChildNodes,
    super.excludeSemantics,
    super.textDirection,
    Widget? sliver,
  }) : super(child: sliver);

  @override
  RenderMzSliverSemanticsAnnotation<T> createRenderObject(
    BuildContext context,
  ) => RenderMzSliverSemanticsAnnotation<T>(
    resolver: resolver,
    target: target,
    targetBuilder: targetBuilder,
    describeBase: describeBase,
    baseSignature: baseSignature,
    preserveRole: preserveRole,
    preserveBoundary: preserveBoundary,
    explicitChildNodes: explicitChildNodes,
    excludeSemantics: excludeSemantics,
    textDirection: textDirection ?? Directionality.maybeOf(context),
  );
}

/// Sliver render object backing [MzSliverSemanticsAnnotation].
class RenderMzSliverSemanticsAnnotation<T extends Object>
    extends RenderProxySliver
    with MzLazySemanticsMixin, _MzSemanticsAnnotationRenderMixin<T> {
  /// Creates a [RenderMzSliverSemanticsAnnotation].
  RenderMzSliverSemanticsAnnotation({
    required MzSemanticsResolver<T>? resolver,
    T? target,
    T? Function(RenderObject renderObject)? targetBuilder,
    void Function(SemanticsConfiguration config)? describeBase,
    Object? baseSignature,
    bool preserveRole = false,
    bool preserveBoundary = false,
    bool explicitChildNodes = false,
    bool excludeSemantics = false,
    TextDirection? textDirection,
    RenderSliver? child,
  }) : super(child) {
    _initAnnotation(
      resolver: resolver,
      target: target,
      targetBuilder: targetBuilder,
      describeBase: describeBase,
      baseSignature: baseSignature,
      preserveRole: preserveRole,
      preserveBoundary: preserveBoundary,
      explicitChildNodes: explicitChildNodes,
      excludeSemantics: excludeSemantics,
      textDirection: textDirection,
    );
  }

  @override
  void performLayout() {
    super.performLayout();
    invalidateSliverChildSemanticsOnScroll(this);
  }

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    recordSliverSemanticsBoundary(config);
  }
}
