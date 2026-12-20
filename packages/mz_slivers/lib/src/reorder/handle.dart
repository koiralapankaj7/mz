/// @docImport 'package:mz_slivers/src/reorder/config.dart';
/// @docImport 'package:mz_slivers/src/widgets/sliver.dart';
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart'
    show
        MouseTrackerAnnotation,
        PointerEnterEventListener,
        PointerExitEventListener;
import 'package:flutter/widgets.dart';
import 'package:mz_slivers/src/reorder/config.dart';
import 'package:mz_slivers/src/reorder/drag_engine.dart';
import 'package:mz_slivers/src/reorder/reorderable_item.dart';
import 'package:mz_slivers/src/semantics/semantics_core.dart';
import 'package:mz_slivers/src/widgets/sliver_semantics.dart';

// ============================================================================
// Drag-pickup handles — public widgets used inside an item's subtree.
// ============================================================================

/// Drag-pickup handle for items inside a reorderable [MzSliver].
///
/// The default constructor starts a drag on the first pointer movement past
/// touch slop, suitable for explicit grip icons or badges.
/// [MzDragHandle.longPress] waits for the platform long-press timeout
/// (matching [ReorderableDelayedDragStartListener]), keeping the item
/// scrollable and tappable. When placed anywhere inside an item's subtree, the
/// handle automatically locates its enclosing item and host sliver.
///
/// Inert when reordering is disabled on the enclosing [MzSliver], passing all
/// pointer events through untouched.
///
/// ```dart
/// MzSliver.builder(
///   itemCount: people.length,
///   itemBuilder: (context, index) => Row(
///     key: ValueKey(people[index].id),
///     children: [
///       const MzDragHandle(child: SizedBox(width: 24, height: 24)),
///       Expanded(child: Text(people[index].name)),
///     ],
///   ),
///   reorder: MzReorderConfig(onReorder: onReorder),
/// )
/// ```
///
/// See also:
///
///  * [MzOverlayDragHandle], which overlays a handle on a row's leading edge.
///  * [ReorderableDragStartListener], Flutter's immediate drag handle.
///  * [ReorderableDelayedDragStartListener], Flutter's long-press drag handle.
class MzDragHandle extends StatefulWidget {
  /// Creates an immediate [MzDragHandle] wrapping [child].
  const MzDragHandle({
    super.key,
    required this.child,
    this.cursor,
    this.enabled = true,
    this.supportedDevices,
    this.semantics,
    this.semanticsIdentifier,
  }) : longPress = false;

  /// Creates a long-press [MzDragHandle] wrapping [child].
  ///
  /// Initiates a drag after the platform long-press timeout via
  /// [DelayedMultiDragGestureRecognizer], matching
  /// [ReorderableDelayedDragStartListener]. When [cursor] is `null`, the mouse
  /// cursor remains unchanged.
  const MzDragHandle.longPress({
    super.key,
    required this.child,
    this.cursor,
    this.enabled = true,
    this.supportedDevices,
    this.semantics,
    this.semanticsIdentifier,
  }) : longPress = true;

  /// Widget rendered as the drag handle.
  final Widget child;

  /// Mouse cursor displayed while hovering over the handle.
  ///
  /// When `null` (the default), immediate handles use
  /// [SystemMouseCursors.grab] (and [SystemMouseCursors.grabbing] while
  /// actively dragging), while non-draggable items and idle
  /// [MzDragHandle.longPress] handles leave the cursor unchanged.
  final MouseCursor? cursor;

  /// Whether this handle initiates drags, matching
  /// [ReorderableDragStartListener.enabled].
  ///
  /// Toggling this flag preserves [child]'s state because the widget tree
  /// structure stays unchanged. Defaults to `true`.
  final bool enabled;

  /// Whether pickup waits for the platform long-press timeout (true for
  /// [MzDragHandle.longPress]).
  final bool longPress;

  /// Pointer device kinds accepted by this handle, matching
  /// [GestureRecognizer.supportedDevices].
  ///
  /// Defaults to `null`, accepting every pointer device kind. Excluding
  /// [PointerDeviceKind.touch] allows touch swipes to scroll (while long press
  /// picks up via [MzReorderConfig.longPressEnabled]) and mouse drags to start
  /// immediately.
  final Set<PointerDeviceKind>? supportedDevices;

  /// Optional widget-level semantics resolver layered over any enclosing
  /// [MzSliverSemantics] via [MzSemanticsResolver.merge].
  ///
  /// Pass [MzSemanticsResolver.disabled] to opt this handle out of
  /// inherited resolvers. Defaults to `null`.
  final MzSliverSemanticsResolver? semantics;

  /// Optional shorthand semantics identifier applied to this drag handle node
  /// when semantics are enabled.
  ///
  /// Layered over [semantics] (unless [semantics] is
  /// [MzSemanticsResolver.disabled]) and any ancestor
  /// [MzSliverSemantics] resolver. Defaults to `null`.
  final String? semanticsIdentifier;

  @override
  State<MzDragHandle> createState() => _MzHandleState();

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(
        DiagnosticsProperty<MouseCursor>('cursor', cursor, defaultValue: null),
      )
      ..add(FlagProperty('enabled', value: enabled, ifFalse: 'disabled'))
      ..add(FlagProperty('longPress', value: longPress, ifTrue: 'long press'))
      ..add(
        IterableProperty<PointerDeviceKind>(
          'supportedDevices',
          supportedDevices,
          defaultValue: null,
        ),
      )
      ..add(
        DiagnosticsProperty<MzSliverSemanticsResolver>(
          'semantics',
          semantics,
          defaultValue: null,
        ),
      )
      ..add(
        StringProperty(
          'semanticsIdentifier',
          semanticsIdentifier,
          defaultValue: null,
        ),
      );
  }
}

/// A widget that overlays an immediate [MzDragHandle] along the leading edge
/// of [child].
///
/// Composes a [Stack] with a [PositionedDirectional] [MzDragHandle] spanning
/// [child]'s height at [start] logical pixels from its leading edge, suitable
/// for adding a drag grip to rows built without one.
///
/// See also:
///
///  * [MzDragHandle], the underlying drag handle widget.
class MzOverlayDragHandle extends StatelessWidget {
  /// Creates an [MzOverlayDragHandle] placing [handle] over [child]'s leading
  /// edge.
  ///
  /// [start] must be finite and non-negative.
  const MzOverlayDragHandle({
    super.key,
    required this.child,
    required this.handle,
    this.start = 0,
    this.cursor,
    this.enabled = true,
    this.semantics,
    this.semanticsIdentifier,
  }) : assert(
         start >= 0 && start < double.infinity,
         'start must be finite and not negative',
       );

  /// Row widget beneath the overlaid drag handle.
  final Widget child;

  /// Widget rendered as the overlaid drag handle.
  final Widget handle;

  /// Distance in logical pixels from [child]'s leading edge to the handle.
  ///
  /// Defaults to `0.0`.
  final double start;

  /// Mouse cursor displayed over the handle; see [MzDragHandle.cursor].
  final MouseCursor? cursor;

  /// Whether the overlaid handle initiates drags; see [MzDragHandle.enabled].
  ///
  /// Defaults to `true`.
  final bool enabled;

  /// Optional semantics resolver forwarded to the inner [MzDragHandle].
  final MzSliverSemanticsResolver? semantics;

  /// Optional shorthand semantics identifier forwarded to the inner
  /// [MzDragHandle].
  final String? semanticsIdentifier;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      child,
      PositionedDirectional(
        top: 0,
        bottom: 0,
        start: start,
        child: MzDragHandle(
          cursor: cursor,
          enabled: enabled,
          semantics: semantics,
          semanticsIdentifier: semanticsIdentifier,
          child: handle,
        ),
      ),
    ],
  );

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(DoubleProperty('start', start, defaultValue: 0.0))
      ..add(
        DiagnosticsProperty<MouseCursor>('cursor', cursor, defaultValue: null),
      )
      ..add(FlagProperty('enabled', value: enabled, ifFalse: 'disabled'))
      ..add(
        DiagnosticsProperty<MzSliverSemanticsResolver>(
          'semantics',
          semantics,
          defaultValue: null,
        ),
      )
      ..add(
        StringProperty(
          'semanticsIdentifier',
          semanticsIdentifier,
          defaultValue: null,
        ),
      );
  }
}

// Pickup area of a drag handle: one render object that starts a drag of the
// enclosing item on pointer down and shows the handle's cursor while reorder
// is enabled.
class _MzHandleState extends State<MzDragHandle> {
  // The item the handle picks up; null when it picks up nothing.
  MzReorderableItemState? _item;

  // The list's engine while its reorder is on.
  MzReorderEngine? _engine;

  // Whether this handle is mounted inside a floating drag proxy.
  bool _inProxy = false;

  void _follow() {
    _inProxy = widget.enabled && MzDragProxyScope.isInProxy(context);
    if (_inProxy) {
      _item = null;
      _engine = null;
      return;
    }
    // Depends on the scope whether or not the handle is enabled, so that a
    // handle enabled later finds the engine.
    final engine = MzReorderScope.engineOf(context);
    final item = widget.enabled
        ? MzReorderableItemState.maybeOf(context)
        : null;
    _item = item;
    // A handle of a nested list's item follows that list's engine only.
    _engine = item != null && identical(item.engine, engine) ? engine : null;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _follow();
  }

  @override
  void didUpdateWidget(MzDragHandle oldWidget) {
    super.didUpdateWidget(oldWidget);
    _follow();
  }

  @override
  void activate() {
    super.activate();
    // Moved under another item (a global key).
    _follow();
  }

  @override
  Widget build(BuildContext context) {
    final (item, engine) = (_item, _engine);
    final active = item != null && engine?.config != null;
    final (longPress, devices) = (widget.longPress, widget.supportedDevices);
    final ambientSemantics = MzSliverSemantics.maybeOf(context);
    final scopeId = MzSliverSemantics.scopeIdOf(context);
    final mergedSemantics = MzSliverSemanticsResolver.merge(
      ambientSemantics,
      widget.semantics,
    );
    final semantics = mergedSemantics != null && mergedSemantics.isDisabled
        ? null
        : mergedSemantics;
    return _MzHandleBox(
      engine: active ? engine : null,
      item: active ? item : null,
      inProxy: _inProxy,
      explicitCursor: widget.cursor,
      longPress: longPress,
      semantics: semantics,
      semanticsScopeId: scopeId,
      semanticsIdentifier: mergedSemantics != null && mergedSemantics.isDisabled
          ? null
          : widget.semanticsIdentifier,
      textDirection: Directionality.maybeOf(context),
      onPointerDown: active
          ? (event) {
              if (devices != null && !devices.contains(event.kind)) return;
              final cfg = engine!.config;
              if (cfg == null ||
                  item.widget.parked ||
                  !canPickUp(cfg, item.index, kind: item.widget.kind)) {
                return;
              }
              engine.startDragRequest(
                index: item.index,
                event: event,
                recognizer: (longPress
                    ? DelayedMultiDragGestureRecognizer.new
                    : ImmediateMultiDragGestureRecognizer
                          .new)(debugOwner: item, supportedDevices: devices),
              );
            }
          : null,
      child: widget.child,
    );
  }
}

class _MzHandleBox extends SingleChildRenderObjectWidget {
  const _MzHandleBox({
    required this.engine,
    required this.item,
    required this.inProxy,
    required this.explicitCursor,
    required this.longPress,
    required this.semantics,
    required this.semanticsScopeId,
    required this.semanticsIdentifier,
    required this.textDirection,
    required this.onPointerDown,
    super.child,
  });

  final MzReorderEngine? engine;
  final MzReorderableItemState? item;
  final bool inProxy;
  final MouseCursor? explicitCursor;
  final bool longPress;
  final MzSliverSemanticsResolver? semantics;
  final String? semanticsScopeId;
  final String? semanticsIdentifier;
  final TextDirection? textDirection;
  final PointerDownEventListener? onPointerDown;

  @override
  _RenderMzHandleBox createRenderObject(BuildContext context) =>
      _RenderMzHandleBox().._update(this);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderMzHandleBox renderObject,
  ) => renderObject._update(this);
}

// A [Listener] and a [MouseRegion] in one box: a mouse annotation only
// while it has an active cursor, and opaque to hits only while it listens.
class _RenderMzHandleBox extends RenderProxyBoxWithHitTestBehavior
    with MzLazySemanticsMixin
    implements MouseTrackerAnnotation {
  _RenderMzHandleBox() : super(behavior: HitTestBehavior.deferToChild);

  MzReorderEngine? _engine;
  MzReorderableItemState? _item;
  bool _inProxy = false;
  MouseCursor? _explicitCursor;
  bool _longPress = false;
  MzSliverSemanticsResolver? _semantics;
  String? _semanticsScopeId;
  String? _semanticsIdentifier;
  TextDirection? _textDirection;
  int? _lastItemIndex;
  PointerDownEventListener? _onPointerDown;

  void _update(_MzHandleBox box) {
    _onPointerDown = box.onPointerDown;
    final engineChanged = !identical(_engine, box.engine);
    if (engineChanged) {
      if (attached) _engine?.removeHandleListener(_onHandleChanged);
      _engine = box.engine;
      if (attached) _engine?.addHandleListener(_onHandleChanged);
    }
    final itemChanged = !identical(_item, box.item);
    if (itemChanged) {
      if (attached) _item?.removeIndexListener(_onItemIndexChanged);
      _item = box.item;
      if (attached) _item?.addIndexListener(_onItemIndexChanged);
    }
    final nextIndex = box.item?.index;
    final semanticsChanged =
        itemChanged ||
        engineChanged ||
        _inProxy != box.inProxy ||
        _semantics != box.semantics ||
        _semanticsScopeId != box.semanticsScopeId ||
        _semanticsIdentifier != box.semanticsIdentifier ||
        _textDirection != box.textDirection ||
        _lastItemIndex != nextIndex;
    if (semanticsChanged) {
      _semantics = box.semantics;
      _semanticsScopeId = box.semanticsScopeId;
      _semanticsIdentifier = box.semanticsIdentifier;
      _textDirection = box.textDirection;
      _lastItemIndex = nextIndex;
      if (_semantics == null && _semanticsIdentifier == null) {
        stopWaitingForSemantics();
      }
      markNeedsSemanticsUpdate();
    }
    if (engineChanged ||
        itemChanged ||
        _inProxy != box.inProxy ||
        _explicitCursor != box.explicitCursor ||
        _longPress != box.longPress) {
      _inProxy = box.inProxy;
      _explicitCursor = box.explicitCursor;
      _longPress = box.longPress;
      // The mouse tracker reads the annotations on the next pointer event
      // or frame.
      markNeedsPaint();
    }
  }

  void _onHandleChanged() => markNeedsPaint();

  void _onItemIndexChanged() {
    _lastItemIndex = _item?.index;
    markNeedsSemanticsUpdate();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _engine?.addHandleListener(_onHandleChanged);
    _item?.addIndexListener(_onItemIndexChanged);
  }

  @override
  void detach() {
    _engine?.removeHandleListener(_onHandleChanged);
    _item?.removeIndexListener(_onItemIndexChanged);
    super.detach();
  }

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    if (_inProxy) return;
    final resolver = _semantics;
    final idOverride = _semanticsIdentifier;
    if (resolver == null && idOverride == null) return;
    if (!shouldResolveSemantics) return;
    final item = _item;
    final engine = _engine;
    if (item == null || engine == null || !item.mounted || item.widget.parked) {
      if (idOverride != null) {
        config
          ..isSemanticBoundary = true
          ..identifier = idOverride;
      }
      return;
    }
    final target = MzSliverDragHandleTarget(
      scopeId: _semanticsScopeId,
      index: item.index,
      itemKey: engine.itemKeyOf(item.index),
    );
    var props = resolver?.resolve(target);
    if (idOverride != null) {
      final idProps = SemanticsProperties(identifier: idOverride);
      props = props == null
          ? idProps
          : mzMergeSemanticsProperties(props, idProps);
    }
    if (props == null) return;
    mzApplySemanticsProperties(config, props, textDirection: _textDirection);
  }

  MouseCursor? get _resolvedCursor {
    if (_inProxy) return _explicitCursor ?? SystemMouseCursors.grabbing;
    final (engine, item) = (_engine, _item);
    final cfg = engine?.config;
    if (engine == null || item == null || cfg == null || !item.mounted) {
      return null;
    }
    if (engine.session?.index == item.index) {
      return _explicitCursor ?? SystemMouseCursors.grabbing;
    }
    if (item.widget.parked ||
        !canPickUp(cfg, item.index, kind: item.widget.kind)) {
      return null;
    }
    return _explicitCursor ?? (_longPress ? null : SystemMouseCursors.grab);
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    behavior = _onPointerDown != null || _resolvedCursor != null
        ? HitTestBehavior.opaque
        : HitTestBehavior.deferToChild;
    return super.hitTest(result, position: position);
  }

  @override
  void handleEvent(PointerEvent event, HitTestEntry entry) {
    if (event is PointerDownEvent) _onPointerDown?.call(event);
  }

  @override
  MouseCursor get cursor => _resolvedCursor ?? MouseCursor.defer;

  @override
  PointerEnterEventListener? get onEnter => null;

  @override
  PointerExitEventListener? get onExit => null;

  @override
  bool get validForMouseTracker => attached && _resolvedCursor != null;
}
