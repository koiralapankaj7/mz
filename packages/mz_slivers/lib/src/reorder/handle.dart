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

// ============================================================================
// Drag-pickup handles — public widgets used inside an item's subtree.
// ============================================================================

/// Drag-pickup handle (immediate, or long-press via [MzDragHandle.longPress]).
///
/// The default constructor picks up on the first slop-crossing pointer
/// movement — use for explicit handles (a leading drag-grip icon, a corner
/// badge, etc.). [MzDragHandle.longPress] waits for the platform long-press
/// timeout (like Flutter's `ReorderableDelayedDragStartListener`), letting the
/// rest of the item stay scrollable or tappable. Place it in the content of an
/// item of a reorderable [MzSliver]; it finds the item it picks up from there.
///
/// Inert when reorder is currently disabled on the host list: pointers
/// just pass through.
///
/// {@tool snippet}
/// ```dart
/// MzSliver.builder(
///   itemCount: people.length,
///   itemBuilder: (context, index) => Row(
///     key: ValueKey(people[index].id),
///     children: [
///       const MzDragHandle(child: Icon(Icons.drag_handle)),
///       Expanded(child: Text(people[index].name)),
///     ],
///   ),
///   reorder: MzReorderConfig(onReorder: onReorder),
/// )
/// ```
/// {@end-tool}
///
/// See also:
///
///  * [MzOverlayDragHandle], which lays a handle over a row's start edge.
///  * [ReorderableDragStartListener], Flutter's equivalent.
///  * [ReorderableDelayedDragStartListener], Flutter's long-press equivalent.
class MzDragHandle extends StatefulWidget {
  /// Creates an immediate drag handle around [child].
  const MzDragHandle({
    super.key,
    required this.child,
    this.cursor,
    this.enabled = true,
    this.supportedDevices,
  }) : longPress = false;

  /// Creates a long-press drag handle around [child]: picks up after the
  /// platform long-press timeout (`DelayedMultiDragGestureRecognizer`), like
  /// Flutter's [ReorderableDelayedDragStartListener].
  ///
  /// When [cursor] is null, leaves the cursor unchanged.
  const MzDragHandle.longPress({
    super.key,
    required this.child,
    this.cursor,
    this.enabled = true,
    this.supportedDevices,
  }) : longPress = true;

  /// The widget rendered as the handle.
  final Widget child;

  /// The mouse cursor over the handle; null defaults to
  /// [SystemMouseCursors.grab] for immediate handles (and
  /// [SystemMouseCursors.grabbing] while actively dragging), or leaves the
  /// cursor unchanged for non-draggable items and idle
  /// [MzDragHandle.longPress] handles.
  final MouseCursor? cursor;

  /// Whether the handle picks the item up, as in
  /// [ReorderableDragStartListener.enabled]. The handle keeps its widgets
  /// either way (inert while false), so turning it on or off keeps
  /// [child]'s state.
  final bool enabled;

  /// Whether pickup waits for the platform long-press timeout
  /// ([MzDragHandle.longPress]).
  final bool longPress;

  /// The kinds of pointer the handle picks up with, as in
  /// [GestureRecognizer.supportedDevices]; every kind when null.
  ///
  /// A handle that covers a whole row can leave touch out, so that a swipe
  /// scrolls (and a long press picks up, with
  /// [MzReorderConfig.longPressEnabled]) while a mouse drags at once.
  final Set<PointerDeviceKind>? supportedDevices;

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
      );
  }
}

/// [child] with an immediate drag handle laid over its start edge:
/// [handle] spans [child]'s height, [start] logical pixels from its
/// leading edge (a [Stack] with a [PositionedDirectional] [MzDragHandle]).
/// Use it to add a grip to rows built without one.
class MzOverlayDragHandle extends StatelessWidget {
  /// Lays [handle] over [child]'s start edge.
  ///
  /// The [start] distance must not be negative.
  const MzOverlayDragHandle({
    super.key,
    required this.child,
    required this.handle,
    this.start = 0,
    this.cursor,
    this.enabled = true,
  }) : assert(
         start >= 0 && start < double.infinity,
         'start must be finite and not negative',
       );

  /// The row the handle is laid over.
  final Widget child;

  /// The widget rendered as the handle.
  final Widget handle;

  /// Distance of the handle from [child]'s leading edge.
  final double start;

  /// See [MzDragHandle.cursor].
  final MouseCursor? cursor;

  /// Whether the handle picks the item up. When false, the handle is still
  /// laid over [child] but does nothing; see [MzDragHandle.enabled].
  final bool enabled;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      child,
      PositionedDirectional(
        top: 0,
        bottom: 0,
        start: start,
        child: MzDragHandle(cursor: cursor, enabled: enabled, child: handle),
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
      ..add(FlagProperty('enabled', value: enabled, ifFalse: 'disabled'));
  }
}

/// The pickup area of a drag handle: one render object that starts a drag
/// of the item around it on a pointer down and shows the handle's cursor,
/// while the item's list has a reorder that is on. The same
/// widgets whether or not it picks up (disabled, outside a reorderable
/// item, reorder off), so the handle's child keeps its state when reorder
/// turns on or off; inert, it is a pass-through box with no mouse
/// annotation.
class _MzHandleState extends State<MzDragHandle> {
  /// The item the handle picks up; null when it picks up nothing.
  MzReorderableItemState? _item;

  /// The list's engine while its reorder is on, which the handle depends
  /// on through the list's [MzReorderScope]: turning reorder on or off
  /// rebuilds the handle, not the item's content.
  MzReorderEngine? _engine;

  /// Whether this handle is mounted inside a floating drag proxy.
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
    return _MzHandleBox(
      engine: active ? engine : null,
      item: active ? item : null,
      inProxy: _inProxy,
      explicitCursor: widget.cursor,
      longPress: longPress,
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
    required this.onPointerDown,
    super.child,
  });

  final MzReorderEngine? engine;
  final MzReorderableItemState? item;
  final bool inProxy;
  final MouseCursor? explicitCursor;
  final bool longPress;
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

/// A [Listener] and a [MouseRegion] in one box: a mouse annotation only
/// while it has an active cursor, and opaque to hits only while it listens.
class _RenderMzHandleBox extends RenderProxyBoxWithHitTestBehavior
    implements MouseTrackerAnnotation {
  _RenderMzHandleBox() : super(behavior: HitTestBehavior.deferToChild);

  MzReorderEngine? _engine;
  MzReorderableItemState? _item;
  bool _inProxy = false;
  MouseCursor? _explicitCursor;
  bool _longPress = false;
  PointerDownEventListener? _onPointerDown;

  void _update(_MzHandleBox box) {
    _onPointerDown = box.onPointerDown;
    final engineChanged = !identical(_engine, box.engine);
    if (engineChanged) {
      if (attached) _engine?.removeHandleListener(_onHandleChanged);
      _engine = box.engine;
      if (attached) _engine?.addHandleListener(_onHandleChanged);
    }
    if (engineChanged ||
        !identical(_item, box.item) ||
        _inProxy != box.inProxy ||
        _explicitCursor != box.explicitCursor ||
        _longPress != box.longPress) {
      _item = box.item;
      _inProxy = box.inProxy;
      _explicitCursor = box.explicitCursor;
      _longPress = box.longPress;
      // The mouse tracker reads the annotations on the next pointer event
      // or frame.
      markNeedsPaint();
    }
  }

  void _onHandleChanged() => markNeedsPaint();

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _engine?.addHandleListener(_onHandleChanged);
  }

  @override
  void detach() {
    _engine?.removeHandleListener(_onHandleChanged);
    super.detach();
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
