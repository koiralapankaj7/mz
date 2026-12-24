/// @docImport 'package:mz_slivers/src/widgets/mount_pacing.dart';
/// @docImport 'package:mz_slivers/src/widgets/sliver.dart';
library;

// ignore_for_file: avoid_setters_without_getters, only read inside

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_slivers/src/data/mz_sliver_index.dart';
import 'package:mz_slivers/src/data/mz_sliver_item_kind.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';
import 'package:mz_slivers/src/render/render_parent_data.dart';
import 'package:mz_slivers/src/reorder/config.dart';
import 'package:mz_slivers/src/reorder/drag_engine.dart';
import 'package:mz_slivers/src/reorder/types.dart';
import 'package:mz_slivers/src/widgets/mount_pacing.dart';
import 'package:mz_slivers/src/widgets/sliver.dart' show MzSliverState;

// ============================================================================
// Reorder internals — MzDragSession, MzDragProxy, MzReorderableItem.
// ============================================================================

/// Single source of truth for an in-flight drag.
///
/// Implements [Drag] — the [MultiDragGestureRecognizer]'s `onStart` returns one
/// of these, and the gesture machinery pumps `update`/`end`/`cancel` through
/// it.
///
/// All pointer state lives here. The controller reads [dragPosition],
/// [dragOffset], [itemSize] — never raw events.
@internal
class MzDragSession extends Drag {
  MzDragSession({
    required this.engine,
    required MzReorderableItemState itemState,
    required Offset initialPosition,
    required this.scrollDirection,
    required this.reverse,
    required this.twoAxis,
    required this.shownIndex,
    required TickerProvider vsync,
  }) {
    final box = itemState.context.findRenderObject()! as RenderBox;
    index = itemState.index;
    sourceKind = itemState.widget.kind;
    sourcePinned = sourceKind.pinned;
    syncVisuals(engine.renderer, box);
    final mode = engine.requireConfig().dragSourceMode;
    final hasKey = _containsGlobalKey(itemState.context as Element);
    proxyOwnsGlobalKey = mode == .hidden && hasKey;
    if (mode != .hidden && hasKey) {
      _sourceChild = SizedBox.fromSize(size: itemSize);
      if (_itemBoundary(box) case final boundary?) {
        _pendingDpr = View.of(itemState.context).devicePixelRatio;
        _pendingBoundary = boundary;
        _capturePending();
      }
    } else {
      _sourceChild = InheritedTheme.captureAll(
        itemState.context,
        MzDragCopy(session: this),
      );
    }
    themes = InheritedTheme.capture(from: itemState.context, to: null);
    media = MediaQuery.maybeOf(itemState.context);
    textDirection = Directionality.maybeOf(itemState.context);
    dragOffset = box.globalToLocal(initialPosition);
    dragPosition = initialPosition;
    proxyAnimation = AnimationController(
      vsync: vsync,
      duration: engine.animationTime(
        engine.requireConfig().motion.pickupAnimationDuration,
      ),
    )..forward();
  }

  /// Captures [box]'s size, constraints, main extent and section surface.
  void syncVisuals(RenderMzSliver? r, RenderBox box) {
    itemSize = box.size;
    sourceConstraints =
        engine.paint?.constraintsForItemAt(index) ?? box.constraints;
    final visual = r?.sectionVisualForItem(index);
    proxyClipInset = visual?.clipInset ?? .zero;
    proxyFillColor = visual?.fillColor;
    proxyGradient = visual?.gradient;
    itemMainExtent = scrollDirection == .vertical
        ? itemSize.height
        : itemSize.width;
  }

  /// The drag engine that runs this drag.
  final MzReorderEngine engine;
  final Axis scrollDirection;
  final bool reverse;
  bool twoAxis;

  /// The host's compiled item index the drag's indices count in: the one at
  /// drag start, then each one that replaced it with the drag's rows found in
  /// it.
  ///
  /// The controller compares it with the live one per pointer event and follows
  /// the rows by their identity (B1).
  MzSliverIndex? shownIndex;

  /// The key the picked row built with: its identity, by which the
  /// controller finds it in an index that replaces [shownIndex].
  Key? sourceKey;

  /// The keys the rows of [dragSet] built with, when it holds more than
  /// the picked row and is not a section; null otherwise.
  List<Key?>? dragSetKeys;

  /// Goes on with the keys that [newKeyOf] gives for those of the rows.
  void rekey(Key Function(Key key) newKeyOf) {
    Key? renamed(Key? key) => key == null ? null : newKeyOf(key);
    sourceKey = renamed(sourceKey);
    dragSetKeys = dragSetKeys?.map(renamed).toList();
  }

  /// The drop reported once the slide home ends: set on release, null
  /// when the drop moves nothing.
  MzReorderDrop? pendingDrop;

  /// Whether the overlay's live [MzDragCopy] owns a [GlobalKey] from the
  /// source item (picked up in [MzDragSourceMode.hidden]): if the config
  /// switches to `ghost`/`original` mid-drag, the source stays as a
  /// placeholder for the rest of this drag to avoid a duplicate GlobalKey.
  late final bool proxyOwnsGlobalKey;

  /// The source's pixels when the proxy shows a snapshot (a row holding a
  /// GlobalKey in ghost or original mode); null when the proxy rebuilds
  /// the row.
  ui.Image? snapshot;

  // Whether [element]'s subtree holds a widget keyed by a [GlobalKey].
  static bool _containsGlobalKey(Element element) {
    var found = false;
    void visit(Element child) {
      if (found) return;
      if (!(found = child.widget.key is GlobalKey)) child.visitChildren(visit);
    }

    element.visitChildren(visit);
    return found;
  }

  // The repaint boundary of exactly this item (`addRepaintBoundaries`):
  // its box ([box]) or one around it, or null.
  static RenderRepaintBoundary? _itemBoundary(RenderBox box) {
    for (RenderObject? n = box; n != null && n is! RenderSliver; n = n.parent) {
      if (n is RenderRepaintBoundary) return n.attached && n.hasSize ? n : null;
    }
    return null;
  }

  late int index;
  late MzSliverItemKind sourceKind;
  late bool sourcePinned;
  late Widget _sourceChild;
  RenderRepaintBoundary? _pendingBoundary;
  double _pendingDpr = 1;

  /// Whether the proxy needs a full rebuild on the next pointer update
  /// (config, layout, or `index` changed during build/layout).
  bool proxyDirty = false;

  /// Whether a deferred `toImageSync` snapshot is still pending capture.
  bool get hasPendingSnapshot => _pendingBoundary != null;

  Widget get sourceChild {
    if (_pendingBoundary != null) _capturePending();
    return _sourceChild;
  }

  void _capturePending() {
    final b = _pendingBoundary;
    if (b == null || disposed || !b.attached || !b.hasSize || b.size.isEmpty) {
      return;
    }
    var dirty = false;
    assert((dirty = b.debugNeedsPaint) == dirty, 'debug paint check');
    if (dirty) return;
    try {
      final image = b.toImageSync(pixelRatio: _pendingDpr);
      _pendingBoundary = null;
      snapshot?.dispose();
      _sourceChild = RawImage(
        image: snapshot = image,
        width: itemSize.width,
        height: itemSize.height,
        fit: .fill,
      );
    } on Object {
      // Release-mode guard: uncomposited or dirty boundaries throw inside
      // toImageSync when asserts are stripped; keep placeholder and retry.
    }
  }

  late CapturedThemes themes;

  /// The source item's [MediaQueryData] at pick-up, which the proxy shows
  /// its row with; null when the item had none (the overlay's then).
  late MediaQueryData? media;

  /// The source item's [TextDirection] at pick-up, preserved across an LTR
  /// overlay because [Directionality] is not an [InheritedTheme].
  late TextDirection? textDirection;
  late Size itemSize;
  late double itemMainExtent;
  late BoxConstraints sourceConstraints;
  EdgeInsets proxyClipInset = EdgeInsets.zero;
  Color? proxyFillColor;
  Gradient? proxyGradient;

  late final AnimationController proxyAnimation;

  /// Exclusive end of the section a dragged header moves with it (see
  /// [MzReorderConfig.headerDragMovesSection]); null for other drags.
  int? sectionEnd;

  /// The items the picked one may move among ([MzReorderConfig.rangeOf]), taken
  /// at pickup and kept for this drag only, as `SliverReorderableListState`
  /// keeps its drag's geometry; taken again when a new configuration or new
  /// data moves the picked item.
  ///
  /// Null when it moves in the whole list.
  (int, int)? range;

  /// Items the drag moves: the section's for a header, else one.
  ///
  /// The items of [dragSet] beyond the picked one stay in place until the drop,
  /// so they do not count here.
  int get movedCount => (sectionEnd ?? index + 1) - index;

  /// Returns whether a drop in the gap [gap] leaves the moved items where they
  /// are: at the picked item's own place, inside or right after the section it
  /// drags, or at any boundary of a contiguous [dragSet].
  bool staysAt(int gap) {
    if (gap >= index && gap <= index + movedCount) return true;
    final set = dragSet;
    return set.length > 1 &&
        set.last - set.first == set.length - 1 &&
        gap >= set.first &&
        gap <= set.last + 1;
  }

  /// Every item the drag moves, ascending: the section's for a header,
  /// [MzReorderConfig.dragSetOf]'s otherwise, or only [index].
  late List<int> dragSet = List<int>.unmodifiable([index]);

  /// When non-null, the drop-slide is in progress; the proxy lerps between
  /// [proxyOrigin] (anim value 1.0) and this (0.0).
  Offset? finalDropPosition;

  late Offset dragOffset;
  late Offset dragPosition;

  /// Top-left of the proxy in global coords.
  Offset get proxyOrigin => dragPosition - dragOffset;

  /// Whether the pointer has stopped driving the drag (on release, or after
  /// Escape canceled the drag while the pointer remains down and the proxy
  /// slides home).
  bool returning = false;

  @override
  void update(DragUpdateDetails details) {
    if (returning || disposed) return;
    final d = details.delta;
    final delta = twoAxis
        ? d
        : (scrollDirection == .vertical ? Offset(0, d.dy) : Offset(d.dx, 0));
    final candidate = dragPosition + delta;
    final boundary = engine.dragBoundary;
    dragPosition = boundary == null
        ? candidate
        : boundary
                  .nearestPositionWithinBoundary(
                    (candidate - dragOffset) & itemSize,
                  )
                  .topLeft +
              dragOffset;
    engine.onSessionUpdate(this);
  }

  @override
  void end(DragEndDetails details) {
    if (!returning && !disposed) engine.onSessionEnd(this);
  }

  @override
  void cancel() {
    if (!returning && !disposed) engine.onSessionCancel(this);
  }

  final _ProxyPositionNotifier _positionNotifier = _ProxyPositionNotifier();

  /// Notified on pointer moves so [MzDragProxy] repositions without
  /// rebuilding its decorated child or `proxyDecorator` at 120 Hz.
  Listenable get positionListenable => _positionNotifier;

  /// Triggers a position-only update of [MzDragProxy].
  void notifyPosition() => _positionNotifier.notify();

  bool disposed = false;

  void dispose() {
    if (disposed) return;
    disposed = true;
    _pendingBoundary = null;
    _positionNotifier.dispose();
    proxyAnimation.dispose();
    snapshot?.dispose();
    snapshot = null;
  }
}

final class _ProxyPositionNotifier extends ChangeNotifier {
  void notify() => notifyListeners();
}

/// Provides the dragged item's host [MzSliverState] and live `(index, kind)`
/// inside the root [Overlay] proxy without creating a dependency on callers.
@internal
class MzDragProxyScope extends InheritedWidget {
  const MzDragProxyScope({
    super.key,
    required this.session,
    required this.index,
    required this.kind,
    required super.child,
  });

  final MzDragSession session;
  final int index;
  final MzSliverItemKind kind;

  static MzDragProxyScope? _of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<MzDragProxyScope>();

  /// Returns whether [context] is inside a floating drag proxy.
  static bool isInProxy(BuildContext context) => _of(context) != null;

  /// Host [MzSliverState] inside a drag proxy when mounted; null otherwise.
  static MzSliverState? hostOf(BuildContext context) {
    final host = _of(context)?.session.engine.host;
    return host != null && host.mounted ? host : null;
  }

  /// Live `(index, kind)` inside a drag proxy while reorder is attached.
  static ({int index, MzSliverItemKind kind})? itemInfoOf(
    BuildContext context,
  ) => switch (_of(context)?.session) {
    final s? when s.engine.isAttached => (index: s.index, kind: s.sourceKind),
    _ => null,
  };

  @override
  bool updateShouldNotify(MzDragProxyScope oldWidget) =>
      !identical(session, oldWidget.session) ||
      index != oldWidget.index ||
      kind != oldWidget.kind;
}

/// The drag proxy's copy of a row's content, built in the overlay with live
/// [MzDragSession.index].
@internal
class MzDragCopy extends StatelessWidget {
  const MzDragCopy({required this.session, super.key});

  final MzDragSession session;

  @override
  Widget build(BuildContext context) {
    context.dependOnInheritedWidgetOfExactType<MzDragProxyScope>();
    final (index, host) = (session.index, session.engine.host);
    if (!host.mounted ||
        index < 0 ||
        index >= host.widget.delegate.childCount) {
      return SizedBox.fromSize(size: session.itemSize);
    }
    return host.widget.delegate.build(context, index);
  }
}

/// Offstage host mounted on `MzSliverElement` that renders the active
/// [MzDragProxy] through an [OverlayPortal], keeping the sliver's ancestor
/// scope (such as `Material`, `Theme`, and `Directionality`) even if every row
/// scrolls offscreen while painting in the enclosing [Overlay].
@internal
class MzDragProxyPortal extends StatefulWidget {
  const MzDragProxyPortal({
    required this.engine,
    required this.generation,
    super.key,
  });

  final MzReorderEngine engine;
  final int generation;

  @override
  State<MzDragProxyPortal> createState() => MzDragProxyPortalState();
}

// Detachable holder for [OverlayPortal.overlayChildBuilder] so Flutter's
// `SemanticsOwner._traversalChildNodes` (which retains `_OverlayPortalState`
// keys after detach) cannot keep [MzDragProxyPortalState] or
// [MzReorderEngine] alive once the sliver unmounts.
final class _ProxyPortalBuilder {
  _ProxyPortalBuilder(this.engine);

  MzReorderEngine? engine;

  Widget build(BuildContext context) {
    final e = engine;
    final session = e?.session;
    final config = e?.config;
    if (session == null || config == null) return const SizedBox.shrink();
    return MzDragProxy(session: session, config: config);
  }
}

@internal
class MzDragProxyPortalState extends State<MzDragProxyPortal> {
  final OverlayPortalController _controller = OverlayPortalController();
  late final _ProxyPortalBuilder _builder = _ProxyPortalBuilder(widget.engine);

  @override
  void initState() {
    super.initState();
    widget.engine.proxyPortalHost = this;
  }

  @override
  void didUpdateWidget(MzDragProxyPortal oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.engine, widget.engine)) {
      oldWidget.engine.detachProxyPortal(this);
      _builder.engine = widget.engine;
      widget.engine.proxyPortalHost = this;
    }
  }

  @override
  void activate() {
    super.activate();
    if (_controller.isShowing && widget.engine.session == null) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    _builder.engine = null;
    widget.engine.detachProxyPortal(this);
    super.dispose();
  }

  void sync({required bool show}) {
    if (!mounted) return;
    if (show) {
      if (!_controller.isShowing) _controller.show();
    } else if (_controller.isShowing) {
      _controller.hide();
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) => OverlayPortal(
    controller: _controller,
    overlayChildBuilder: _builder.build,
    child: const SizedBox.shrink(),
  );
}

/// Floating proxy rendered in the host [Overlay].
///
/// Pointer moves notify [MzDragSession.positionListenable] so only [Positioned]
/// updates at 120 Hz without rebuilding `proxyDecorator` or [MzDragCopy].
@internal
class MzDragProxy extends StatelessWidget {
  const MzDragProxy({super.key, required this.session, required this.config});

  final MzDragSession session;
  final MzReorderConfig config;

  @override
  Widget build(BuildContext context) {
    if (session.disposed) return const SizedBox.shrink();
    final mq = session.media ?? MediaQuery.maybeOf(context);
    final stack = Stack(
      alignment: .topLeft,
      clipBehavior: .none,
      children: [
        ListenableBuilder(
          listenable: Listenable.merge([
            session.proxyAnimation,
            session.positionListenable,
          ]),
          builder: (context, child) {
            final box = session.engine.overlayBox;
            final origin = box != null && box.attached
                ? box.localToGlobal(.zero)
                : Offset.zero;
            final drop = session.finalDropPosition;
            final at = drop == null
                ? session.proxyOrigin
                : Offset.lerp(
                    drop,
                    session.proxyOrigin,
                    session.proxyAnimation.value,
                  )!;
            final inset = session.proxyClipInset;
            return Positioned(
              left: at.dx - origin.dx + inset.left,
              top: at.dy - origin.dy + inset.top,
              child: child!,
            );
          },
          child: _buildDecoratedChild(),
        ),
      ],
    );
    return mq != null
        ? MediaQuery(data: mq.removePadding(removeTop: true), child: stack)
        : stack;
  }

  static Widget _overflow(BoxConstraints c, Widget child) => OverflowBox(
    minWidth: c.minWidth,
    maxWidth: c.maxWidth,
    minHeight: c.minHeight,
    maxHeight: c.maxHeight,
    alignment: .topLeft,
    child: child,
  );

  Widget _buildDecoratedChild() {
    final decorator = config.proxyDecorator ?? MzProxyDecorators.elevated;
    final (c, inset) = (session.sourceConstraints, session.proxyClipInset);
    final hasInset = inset != .zero;
    final inner = hasInset
        ? ClipRect(
            child: _overflow(
              c,
              Transform.translate(
                offset: Offset(-inset.left, -inset.top),
                child: session.sourceChild,
              ),
            ),
          )
        : session.sourceChild;
    var decorated = session.themes.wrap(
      MzDragProxyScope(
        session: session,
        index: session.index,
        kind: session.sourceKind,
        child: MzDragProxySurface(
          color: session.proxyFillColor,
          gradient: session.proxyGradient,
          child: decorator(inner, session.index, session.proxyAnimation),
        ),
      ),
    );
    if (session.textDirection case final dir?) {
      decorated = Directionality(textDirection: dir, child: decorated);
    }
    final size = hasInset
        ? Size(
            math.max(0, session.itemSize.width - inset.horizontal),
            math.max(0, session.itemSize.height - inset.vertical),
          )
        : session.itemSize;
    return SizedBox.fromSize(
      size: size,
      child: hasInset ? decorated : _overflow(c, decorated),
    );
  }
}

/// How a row computes its semantic index from the widget it built: the
/// list's `semanticIndexCallback` for the row's index, with the list's
/// `semanticIndexOffset` added, as [SliverChildBuilderDelegate.build]
/// calls its `semanticIndexCallback` on the child it built.
@internal
typedef MzSemanticIndexOf = int? Function(Widget built);

// The settings an item's row builds its one box with: its semantic index,
// its repaint boundary and its place in focus traversal. Shared by the
// plain row ([MzItemRow]) and the reorderable one ([MzReorderableItem]).
mixin _MzRowSettings on Widget {
  /// Builds the item's content, in this row's context (the content has no
  /// element of its own above it).
  WidgetBuilder get builder;

  /// Whether the row's render object is its repaint boundary
  /// (`MzSliver.addRepaintBoundaries`).
  bool get repaintBoundary;

  /// The row's semantic index (`MzSliver.addSemanticIndexes`) when the
  /// list decides it by index; null for none, or when [semanticIndexOf]
  /// decides it.
  int? get semanticIndex;

  /// Decides the row's semantic index from the content [builder] built,
  /// when the list has a `semanticIndexCallback`.
  MzSemanticIndexOf? get semanticIndexOf;

  /// The item's place in focus traversal ([MzSliver.focus]), as a
  /// [FocusTraversalOrder] around its content; `null` for none.
  FocusOrder? get focusOrder;

  /// The row's semantic index for the content [built].
  int? semanticIndexFor(Widget built) =>
      semanticIndexOf == null ? semanticIndex : semanticIndexOf!(built);

  /// [built] in its place in focus traversal.
  Widget ordered(Widget built) {
    final order = focusOrder;
    return order == null
        ? built
        : FocusTraversalOrder(order: order, child: built);
  }
}

// An item's row in a list that does not reorder: builds the content, then
// wraps it in the row's one box, its semantic index and repaint boundary,
// as [SliverChildBuilderDelegate.build] builds the child and then wraps
// it in a [RepaintBoundary] and an [IndexedSemantics].
//
// A [StatelessWidget]: a list without [MzSliver.reorder] keeps no state
// per row. Giving or removing the configuration changes the row's widget
// type, so the mounted rows mount again, as changing
// `addRepaintBoundaries` does.
@internal
class MzItemRow extends StatelessWidget with _MzRowSettings {
  /// Creates the row of an item.
  const MzItemRow({
    required this.builder,
    super.key,
    this.repaintBoundary = false,
    this.semanticIndex,
    this.semanticIndexOf,
    this.focusOrder,
  });

  @override
  final WidgetBuilder builder;

  @override
  final bool repaintBoundary;

  @override
  final int? semanticIndex;

  @override
  final MzSemanticIndexOf? semanticIndexOf;

  @override
  final FocusOrder? focusOrder;

  @override
  Widget build(BuildContext context) {
    final built = builder(context);
    final box = repaintBoundary ? _MzBoundaryItemBox.new : _MzItemBox.new;
    return box(
      semanticIndex: semanticIndexFor(built),
      container: false,
      actions: null,
      onPointerDown: null,
      child: ordered(built),
    );
  }
}

/// The reorder engine of the nearest reorderable [MzSliver], while its
/// reorder is on; the list's items and drag handles depend on it, as the
/// rows of a `SliverReorderableList` reach its state.
@internal
class MzReorderScope extends InheritedWidget {
  /// Creates an [MzReorderScope] exposing [engine] to items beneath [child].
  const MzReorderScope({required this.engine, required super.child, super.key});

  /// The list's engine while its reorder is on ([MzReorderConfig.enabled]),
  /// else null.
  final MzReorderEngine? engine;

  /// The engine of the list around [context], making [context] depend on
  /// it: a change rebuilds the dependent, not the list's rows.
  static MzReorderEngine? engineOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MzReorderScope>()?.engine;

  @override
  bool updateShouldNotify(MzReorderScope oldWidget) =>
      !identical(engine, oldWidget.engine);
}

// An item's row in a list that reorders: registers the item with the
// list's reorder engine while it is on; renders a placeholder while it is
// the active drag source under hidden mode; drives its own item's gap
// displacement via the shared animation. Made only for the rows of a list
// with [MzSliver.reorder], as `SliverReorderableList` alone wraps its
// items in a `_ReorderableItem`.
@internal
class MzReorderableItem extends StatefulWidget with _MzRowSettings {
  const MzReorderableItem({
    required super.key,
    required this.index,
    required this.kind,
    required this.engine,
    required this.builder,
    this.parked = false,
    this.repaintBoundary = false,
    this.semanticIndex,
    this.semanticIndexOf,
    this.focusOrder,
  });

  final int index;

  /// The row's kind, read from the list's index.
  final MzSliverItemKind kind;

  /// Whether the item is parked awaiting a deferred unmount and excluded from
  /// reorder geometry.
  final bool parked;

  /// The list's reorder engine, which the item registers with while it is
  /// mounted and not parked, as `_ReorderableItemState` registers with its
  /// `SliverReorderableListState`.
  ///
  /// The same for the row's whole life: the list makes it with its
  /// [MzSliver.reorder] and the rows mount again without it.
  final MzReorderEngine engine;

  @override
  final WidgetBuilder builder;

  @override
  final bool repaintBoundary;

  @override
  final int? semanticIndex;

  @override
  final MzSemanticIndexOf? semanticIndexOf;

  @override
  final FocusOrder? focusOrder;

  @override
  State<MzReorderableItem> createState() => MzReorderableItemState();
}

/// The state of an [MzReorderableItem]: registers the item with the
/// reorder engine and drives its displacement while a drag runs.
@internal
class MzReorderableItemState extends State<MzReorderableItem> {
  /// The item [context] is in: the item itself when [context] is the one its
  /// content builds in ([MzReorderableItem.builder]), else the nearest one
  /// above it.
  ///
  /// Adds no dependency.
  static MzReorderableItemState? maybeOf(BuildContext context) {
    if (context case StatefulElement(
      state: final MzReorderableItemState item,
    )) {
      return item;
    }
    return context.findAncestorStateOfType<MzReorderableItemState>();
  }

  /// The list's reorder engine.
  ///
  /// Its configuration is null while the list's reorder is off
  /// ([MzReorderConfig.enabled]): the item is inert.
  MzReorderEngine get engine => widget.engine;

  MzReorderConfig get _config => engine.requireConfig();
  int get index => widget.index;

  // ---- Source / placeholder state ----

  bool get _isHiddenSource =>
      _dragging && engine.config?.dragSourceMode == .hidden;

  bool get _needsPlaceholder =>
      _dragging && (engine.session?.proxyOwnsGlobalKey ?? false);

  /// Updates the box's render-level hidden state (semantics exclusion)
  /// without rebuilding the row's subtree.
  void syncHidden() {
    if (!mounted) return;
    if (context.findRenderObject() case final _MzItemBoxRender box) {
      box.hidden = _isHiddenSource || _needsPlaceholder;
    }
  }

  bool _dragging = false;
  set dragging(bool value) {
    if (_dragging == value) return;
    final wasPlaceholder = _wiring?.placeholder ?? false;
    _dragging = value;
    syncHidden();
    if ((_needsPlaceholder || wasPlaceholder) && mounted) setState(() {});
  }

  /// Ends this item's drag without rebuilding it: the host list's configuration
  /// ended the drag (in a build, or as the tree finalizes), and the list's next
  /// layout rebuilds the items whose placeholder goes ([didChangeConfig]).
  ///
  /// Returns whether it showed one.
  bool endDragQuietly() {
    final placeholder =
        _dragging && (_needsPlaceholder || (_wiring?.placeholder ?? false));
    _dragging = false;
    syncHidden();
    return placeholder;
  }

  /// The engine's configuration changed, or semantics was turned on;
  /// rebuilds this wrapper when that changes what it builds (its long
  /// press wiring, its placeholder or its move actions).
  ///
  /// [renderer] is the host list's renderer, looked up once by the
  /// engine for all the items it asks.
  ///
  /// The engine calls this while the host list updates, above this
  /// item, so the item rebuilds in the same frame. Configurations built
  /// anew every build (new callbacks, same answers) rebuild nothing.
  void didChangeConfig(RenderMzSliver? renderer) {
    if (!mounted || (context as Element).dirty) return;
    // An item past the list's new data (it shrank in this frame) is dropped
    // by the layout that asks.
    final engine = this.engine;
    final host = engine.config == null
        ? renderer
        : renderer ?? engine.hostRenderer;
    if (host != null && widget.index >= host.itemCount) return;
    // An item a data update moved still holds the row of the index it left:
    // the layout that keeps it builds it with its new row and wiring.
    if (host != null && _isStaleIn(host)) return;
    if (_resolveWiring(host) == _wiring) return;
    setState(() {});
  }

  // Whether [host] left this item as built when a data update moved it
  // ([MzSliverChildManager.isStale]).
  bool _isStaleIn(RenderMzSliver host) {
    final node = (context as Element).renderObject;
    final data = identical(node?.parent, host) ? node?.parentData : null;
    return data is MzSliverParentData &&
        host.childManager.isStale(data.itemIndex);
  }

  // [MzReorderConfig.semanticActionsOnChild] as the item last read it.
  bool _actionsOnChild = false;

  // What the last build wired up; see [_resolveWiring].
  _MzItemWiring? _wiring;

  // What [build] wires up for the current engine and configuration.
  //
  // [renderer] is the host list's renderer, when the caller has it.
  _MzItemWiring _resolveWiring(RenderMzSliver? renderer) {
    final engine = this.engine;
    final config = engine.config;
    if (widget.parked) {
      return (
        placeholder: false,
        longPress: false,
        actions: false,
        actionsOnChild: config?.semanticActionsOnChild ?? _actionsOnChild,
        moves: 0,
      );
    }
    final (host, i) = (renderer ?? engine.hostRenderer, widget.index);
    final inRange =
        host == null ||
        (i >= 0 && i < host.itemCount && i < host.index.itemCount);
    final movesSection = engine.movesSection(widget.kind);
    final actions =
        config != null &&
        inRange &&
        SemanticsBinding.instance.semanticsEnabled &&
        canPickUp(config, i, kind: widget.kind) &&
        (!widget.kind.pinned || movesSection);
    final activeHost = actions ? host : null;
    return (
      placeholder: _needsPlaceholder,
      longPress: engine.longPressEnabled,
      actions: actions,
      actionsOnChild: config?.semanticActionsOnChild ?? _actionsOnChild,
      moves: activeHost == null
          ? 0
          : movesSection
          ? _sectionMoves(engine, activeHost)
          : _itemMoves(engine, activeHost),
    );
  }

  // The section move actions this header offers, as [_itemMoves]'s bit
  // set: the targets of [MzReorderEngine.sectionMoveTargets] it has.
  int _sectionMoves(MzReorderEngine engine, RenderMzSliver host) =>
      switch (engine.sectionMoveTargets(host, widget.index)) {
        final t? =>
          (t.up != null ? _moveUp : 0) |
              (t.start != null ? _moveToStart : 0) |
              (t.down != null ? _moveDown : 0) |
              (t.end != null ? _moveToEnd : 0),
        null => 0,
      };

  int? _stepTarget(
    MzReorderEngine engine,
    RenderMzSliver host,
    int delta, [
    ({int? before, int? after})? around,
  ]) {
    final a = around ?? _draggableAround(engine, host);
    final i = widget.index;
    return (delta < 0 ? a.before != null : a.after != null) &&
            engine.acceptsMove(host, i, i + delta)
        ? i + delta
        : null;
  }

  // The item move actions this item offers, as a bit set of
  // [_moveUp], [_moveToStart], [_moveDown] and [_moveToEnd].
  int _itemMoves(MzReorderEngine engine, RenderMzSliver host) {
    final around = _draggableAround(engine, host);
    final (:start, :end) = _moveEnds(engine, host, around);
    return (_stepTarget(engine, host, -1, around) != null ? _moveUp : 0) |
        (_stepTarget(engine, host, 1, around) != null ? _moveDown : 0) |
        (start != null ? _moveToStart : 0) |
        (end != null ? _moveToEnd : 0);
  }

  // The list's first draggable item before this one and its last
  // draggable item after it; null where there is none.
  ({int? before, int? after}) _draggableAround(
    MzReorderEngine engine,
    RenderMzSliver host,
  ) {
    final (:first, :last) = engine.draggableBounds(host);
    return (
      before: first != null && first < widget.index ? first : null,
      after: last != null && last > widget.index ? last : null,
    );
  }

  // Where "Move to the start" and "Move to the end" move this item: the
  // first and last draggable item of its [MzReorderConfig.rangeOf];
  // without one, of the list, or of the item's own section when
  // [MzReorderConfig.canDropTo] rejects the list's (a list that keeps rows
  // in their section). Null where there is no such item past this one
  // that the configuration accepts ([MzReorderEngine.acceptsMove]).
  ({int? start, int? end}) _moveEnds(
    MzReorderEngine engine,
    RenderMzSliver host, [
    ({int? before, int? after})? around,
  ]) {
    final i = widget.index;
    bool accepts(int? to) => to != null && engine.acceptsMove(host, i, to);
    int? start;
    int? end;
    if (engine.config?.rangeOf?.call(i) case (final from, final to)) {
      start = engine.draggableIn(host, from, i);
      end = engine.draggableIn(host, i + 1, to, last: true);
    } else {
      final a = around ?? _draggableAround(engine, host);
      (start, end) = (a.before, a.after);
      if (host.index.sectionOf(i) case final sec?
          when !accepts(start) || !accepts(end)) {
        if (!accepts(start)) start = engine.draggableIn(host, sec + 1, i);
        if (!accepts(end)) {
          end = engine.draggableIn(
            host,
            i + 1,
            host.compiledIndex.sectionEndOf(sec),
            last: true,
          );
        }
      }
    }
    return (
      start: accepts(start) ? start : null,
      end: accepts(end) ? end : null,
    );
  }

  /// Moves this item one step without a pointer, as a screen reader's move
  /// action or a reorder key ([mzReorderKey]) asks: toward the previous or the
  /// next item, or to the start or the end (an item), or past the previous or
  /// the next section (a header that moves its section).
  ///
  /// Through [MzReorderEngine.moveItem] or [MzReorderEngine.moveSection], which
  /// report and announce the move, to the same targets a drag could drop on;
  /// then reveals the item where it went. Returns whether it moved.
  bool move(MzReorderMove move) {
    final (config, host, i) = (
      engine.config,
      engine.hostRenderer,
      widget.index,
    );
    if (config == null ||
        host == null ||
        widget.parked ||
        engine.isDragging ||
        !canPickUp(config, i, kind: widget.kind)) {
      return false;
    }
    final isSection = engine.movesSection(widget.kind);
    if (!isSection && widget.kind.pinned) return false;
    final to = isSection
        ? switch ((engine.sectionMoveTargets(host, i), move)) {
            (final t?, .previous) => t.up,
            (final t?, .next) => t.down,
            (final t?, .start) => t.start,
            (final t?, .end) => t.end,
            _ => null,
          }
        : switch (move) {
            .previous => _stepTarget(engine, host, -1),
            .next => _stepTarget(engine, host, 1),
            .start => _moveEnds(engine, host).start,
            .end => _moveEnds(engine, host).end,
          };
    if (to == null) return false;
    isSection ? engine.moveSection(i, to) : engine.moveItem(i, to);
    _reveal(context, to);
    return true;
  }

  // Starts a long-press pickup, when [MzReorderConfig.canDrag] lets this
  // item be dragged.
  //
  // The configuration is read here, when the pointer goes down, so a new
  // configuration (new callbacks every build) does not have to rebuild
  // the item.
  void _handlePointerDown(PointerDownEvent event) {
    final engine = this.engine;
    final config = engine.config;
    if (config == null || widget.parked) return;
    if (!canPickUp(config, widget.index, kind: widget.kind)) return;
    engine.startDragRequest(
      index: widget.index,
      event: event,
      recognizer: DelayedMultiDragGestureRecognizer(debugOwner: this),
    );
  }

  static const int _moveUp = 1;
  static const int _moveToStart = 2;
  static const int _moveDown = 4;
  static const int _moveToEnd = 8;

  // ---- Displacement target/start ----
  //
  // The engine's single shared `displaceAnim` ticks once per frame and reads
  // each item's `startOffset` / `targetOffset` to push the lerped value into
  // the renderer's parent data. Paint-only.
  Offset startOffset = Offset.zero;
  Offset targetOffset = Offset.zero;

  // Optional listeners notified when [widget.index] changes so descendant
  // drag-handle render objects can refresh their semantics even if the item's
  // child subtree did not rebuild.
  List<VoidCallback>? _indexListeners;

  /// Registers [listener] to be notified when this item's [index] changes.
  void addIndexListener(VoidCallback listener) {
    (_indexListeners ??= <VoidCallback>[]).add(listener);
  }

  /// Unregisters a previously added index [listener].
  void removeIndexListener(VoidCallback listener) {
    _indexListeners?.remove(listener);
  }

  void _notifyIndexChanged() {
    final listeners = _indexListeners;
    if (listeners == null || listeners.isEmpty) return;
    for (final listener in List<VoidCallback>.of(listeners)) {
      listener();
    }
  }

  @override
  void initState() {
    super.initState();
    if (!widget.parked) {
      _dragging = engine.session?.index == widget.index;
      engine.registerItem(this);
    }
  }

  @override
  void didUpdateWidget(MzReorderableItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    assert(
      identical(oldWidget.engine, widget.engine),
      "A row keeps its list's engine: a list that loses its reorder "
      'mounts its rows again.',
    );
    if (oldWidget.parked != widget.parked) {
      if (widget.parked) {
        engine.unregisterItem(oldWidget.index, this);
      } else {
        _dragging = engine.session?.index == widget.index;
        resetGap();
        engine.registerItem(this);
      }
    } else if (!widget.parked && oldWidget.index != widget.index) {
      engine
        ..unregisterItem(oldWidget.index, this)
        ..registerItem(this);
      _notifyIndexChanged();
    }
  }

  // An inactive item (moved by a global key, or about to be dropped) is
  // not in the tree: the engine must not read its render object, so it
  // leaves the engine until it is active again.
  @override
  void deactivate() {
    if (!widget.parked) engine.unregisterItem(widget.index, this);
    super.deactivate();
  }

  @override
  void activate() {
    super.activate();
    if (!widget.parked) engine.reattachItem(this);
  }

  @override
  void dispose() {
    _indexListeners?.clear();
    _indexListeners = null;
    engine.unregisterItem(widget.index, this);
    _childActions?.dispose();
    super.dispose();
  }

  /// Drives this item's displacement target for [gap] of [session], shifting
  /// items between the gap and the dragged item toward its slot (or into a
  /// neighbor's cell on two axes).
  void updateForGap(MzDragSession session, int gap, {required bool animate}) {
    if (!_config.motion.displaceDuringDrag) {
      return _setTargetOffset(.zero, animate: false);
    }
    final from = session.index;
    _setTargetOffset(
      index == from
          ? engine.sourceShift(session, gap)
          : engine.reflowShifts != null
          ? engine.reflowShifts![index] ?? .zero
          : switch (gap < from && index >= gap && index < from
                ? 1
                : gap > from && index > from && index < gap
                ? -1
                : 0) {
              0 => .zero,
              final step =>
                session.twoAxis
                    ? engine.twoAxisShiftDelta(index, index + step) ?? .zero
                    : engine.mainAxisShift(
                        session,
                        step * engine.itemMainStride(session),
                      ),
            },
      animate: animate,
    );
  }

  void resetGap() {
    startOffset = targetOffset = .zero;
    engine.paint?.setItemDisplacement(widget.index, 0, 0);
  }

  void _setTargetOffset(Offset target, {required bool animate}) {
    if (target == targetOffset) return;
    targetOffset = target;
    if (!animate) {
      startOffset = target;
      engine.paint?.setItemDisplacement(widget.index, target.dx, target.dy);
    }
  }

  void snapshotStartOffset() {
    if (startOffset == targetOffset) return;
    final anim = engine.displaceAnim;
    startOffset = anim == null
        ? targetOffset
        : Offset.lerp(
            startOffset,
            targetOffset,
            Curves.easeInOut.transform(anim.value),
          )!;
  }

  // The move actions this item hands its child
  // ([MzReorderConfig.semanticActionsOnChild]), made for the first child
  // that asks ([MzReorderSemanticActions.maybeOf]).
  _MzChildActionsNotifier? _childActions;

  // The content [MzReorderableItem.builder] last built, the builder, and
  // the semantic index the list decided for that content
  // ([MzReorderableItem.semanticIndexOf]). The content builds again for a
  // new builder (the list built the item again) or a dependency it took,
  // as a [Builder] would, not when the item changes its reorder wiring or
  // parks (the same builder).
  Widget? _built;
  WidgetBuilder? _builtBy;
  int? _builtIndex;

  Widget _content() {
    if (!identical(_builtBy, widget.builder) || _built == null) {
      _builtBy = widget.builder;
      final built = _built = widget.builder(context);
      // Built first, then indexed, as SliverChildBuilderDelegate.build
      // calls its semanticIndexCallback on the child it built.
      _builtIndex = widget.semanticIndexFor(built);
    }
    return widget.ordered(_built!);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _builtBy = null;
  }

  @override
  Widget build(BuildContext context) {
    final wiring = _wiring = _resolveWiring(null);
    final actions = _actionsOf(context, engine, wiring.moves);
    final onChild = _actionsOnChild =
        engine.config?.semanticActionsOnChild ?? _actionsOnChild;
    _childActions?.update(onChild ? actions : const {});
    final box = widget.repaintBoundary
        ? _MzBoundaryItemBox.new
        : _MzItemBox.new;
    final child = wiring.placeholder
        ? SizedBox.fromSize(size: engine.session?.itemSize ?? .zero)
        : _content();
    return box(
      hidden: _isHiddenSource || wiring.placeholder,
      semanticIndex: widget.semanticIndexOf == null
          ? widget.semanticIndex
          : _builtIndex,
      container: wiring.actions && !onChild,
      actions: onChild || actions.isEmpty ? null : actions,
      onPointerDown: wiring.longPress ? _handlePointerDown : null,
      child: child,
    );
  }

  Object? _actionsKey;

  // The move actions of the last build. Kept while the moves stay the
  // same, so that [MzReorderSemanticActions] tells its dependents (a
  // table row's cells) only when they change: the callbacks read the
  // item's index when they run.
  Map<CustomSemanticsAction, VoidCallback> _actions =
      const <CustomSemanticsAction, VoidCallback>{};

  // The move actions of the bit set [moves] ([_itemMoves],
  // [_sectionMoves]). They read the item's index and targets when they
  // run ([move]): the item keeps its actions while its moves stay the
  // same, at any index.
  Map<CustomSemanticsAction, VoidCallback> _actionsOf(
    BuildContext context,
    MzReorderEngine engine,
    int moves,
  ) {
    if (moves == 0) {
      _actionsKey = null;
      return _actions = const {};
    }
    final loc = WidgetsLocalizations.of(context);
    final axis = engine.hostRenderer!.paintAxisDirection;
    final key = (moves, engine, loc, axis);
    if (key == _actionsKey) return _actions;
    _actionsKey = key;
    final (prevLabel, nextLabel) = switch (axis) {
      .down => (loc.reorderItemUp, loc.reorderItemDown),
      .up => (loc.reorderItemDown, loc.reorderItemUp),
      .right => (loc.reorderItemLeft, loc.reorderItemRight),
      .left => (loc.reorderItemRight, loc.reorderItemLeft),
    };
    return _actions = {
      if (moves & _moveUp != 0)
        CustomSemanticsAction(label: prevLabel): () => move(.previous),
      if (moves & _moveToStart != 0)
        CustomSemanticsAction(label: loc.reorderItemToStart): () =>
            move(.start),
      if (moves & _moveDown != 0)
        CustomSemanticsAction(label: nextLabel): () => move(.next),
      if (moves & _moveToEnd != 0)
        CustomSemanticsAction(label: loc.reorderItemToEnd): () => move(.end),
    };
  }

  // Scrolls the list to the item at [index], where a move action put
  // this item: the row stays built, so it keeps the focus (and a screen
  // reader its place), as it moves past the edge of the view or to the
  // far end. The least distance: no scroll when it shows. The reveal
  // waits for the layout of the moved rows when the move changed them.
  static void _reveal(BuildContext context, int index) {
    if (!context.mounted) return;
    unawaited(
      context.findAncestorRenderObjectOfType<RenderMzSliver>()?.revealItem(
        index,
      ),
    );
  }
}

// What an [MzReorderableItemState] wires up: whether it shows the hidden
// mode's placeholder, picks up on a long press and carries move actions,
// and which moves those are (a bit set, see `_itemMoves`).
typedef _MzItemWiring = ({
  bool placeholder,
  bool longPress,
  bool actions,
  bool actionsOnChild,
  int moves,
});

// Holds the child semantic move actions ([MzReorderSemanticActions]) and
// defers listener notifications to post-frame so listeners that call
// `setState` on ancestors or siblings never throw during `build()`.
final class _MzChildActionsNotifier extends ChangeNotifier
    implements ValueListenable<Map<CustomSemanticsAction, VoidCallback>> {
  _MzChildActionsNotifier(this._value);

  Map<CustomSemanticsAction, VoidCallback> _value;
  bool _scheduled = false;
  bool _disposed = false;

  @override
  Map<CustomSemanticsAction, VoidCallback> get value => _value;

  void update(Map<CustomSemanticsAction, VoidCallback> next) {
    if (_value == next) return;
    _value = next;
    if (!hasListeners || _scheduled) return;
    _scheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (!_disposed && hasListeners) notifyListeners();
    });
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// Accessor for the screen-reader move actions of an enclosing reorderable
/// item when [MzReorderConfig.semanticActionsOnChild] is `true`.
///
/// Widgets that establish their own semantics node (such as table rows) read
/// these actions via [maybeOf] and attach them directly to that node while
/// listening for updates.
abstract final class MzReorderSemanticActions {
  MzReorderSemanticActions._();

  /// Returns a [ValueListenable] of custom semantics move actions for the
  /// enclosing reorderable item around [context], or `null` when outside a
  /// reorderable sliver item.
  ///
  /// Does not register an inherited dependency; callers attach listeners to
  /// the returned [ValueListenable] directly.
  static ValueListenable<Map<CustomSemanticsAction, VoidCallback>>? maybeOf(
    BuildContext context,
  ) {
    final item = MzReorderableItemState.maybeOf(context);
    if (item == null) return null;
    return item._childActions ??= _MzChildActionsNotifier(
      item._actionsOnChild
          ? item._actions
          : const <CustomSemanticsAction, VoidCallback>{},
    );
  }
}

/// Has the box of [row] (an item's row element, or an element around it)
/// time its next layout and its next paint for [pacer], the first ones of
/// content recently mounted in it (mount pacing that counts them,
/// [MzMountPacing.mountBudgetIncludesLayout]).
///
/// The row's own render object does the timing, so it adds nothing to a
/// row: a layout or paint of a box always runs its `performLayout` or
/// `paint`, whether the list lays it out and paints it or the box, as a
/// relayout or repaint boundary, does so on its own (a placeholder filling
/// in under its repaint boundary).
@internal
void timeFirstLayoutAndPaint(Element row, MzMountPacer pacer) {
  if (row.renderObject case final _MzItemBoxRender box) {
    box
      .._layoutTimer = pacer
      .._paintTimer = pacer;
  }
}

// The box of an item's row ([MzItemRow] or [MzReorderableItem]): its one
// render object, which carries its reorder semantics and pointer, its
// semantic index (like [IndexedSemantics]; none leaves the item without
// one) and, as [_MzBoundaryItemBox], its repaint boundary. It stays in the
// tree whatever these are, so none of them remounts the item.
class _MzItemBox extends SingleChildRenderObjectWidget {
  const _MzItemBox({
    required this.semanticIndex,
    required this.container,
    required this.actions,
    required this.onPointerDown,
    this.hidden = false,
    super.child,
  });

  /// The item's semantic index, or null for none.
  final int? semanticIndex;

  final bool container;
  final bool hidden;
  final Map<CustomSemanticsAction, VoidCallback>? actions;
  final PointerDownEventListener? onPointerDown;

  _MzItemBoxRender _create() => _RenderMzItemBox();

  @override
  _MzItemBoxRender createRenderObject(BuildContext context) =>
      _create().._update(this);

  @override
  void updateRenderObject(
    BuildContext context,
    _MzItemBoxRender renderObject,
  ) => renderObject._update(this);
}

// [_MzItemBox] that is also the item's repaint boundary, as a
// [RepaintBoundary] around it would be.
class _MzBoundaryItemBox extends _MzItemBox {
  const _MzBoundaryItemBox({
    required super.semanticIndex,
    required super.container,
    required super.actions,
    required super.onPointerDown,
    super.hidden,
    super.child,
  });

  @override
  _MzItemBoxRender _create() => _RenderMzBoundaryItemBox();
}

// The render object of an [_MzItemBox].
class _RenderMzItemBox extends RenderProxyBox with _MzItemBoxRender {}

// The render object of an [_MzBoundaryItemBox]: a [RenderRepaintBoundary]
// that is the item's box too.
class _RenderMzBoundaryItemBox extends RenderRepaintBoundary
    with _MzItemBoxRender {}

// What an item's box carries: its reorder semantics and pointer, and its
// semantic index.
mixin _MzItemBoxRender on RenderProxyBox {
  // The item's semantic index, or null for none: with one, the item is a
  // semantics boundary with [SemanticsConfiguration.indexInParent] set to
  // it, like [RenderIndexedSemantics].
  int? _semanticIndex;
  bool _container = false;
  bool _hidden = false;
  Map<CustomSemanticsAction, VoidCallback>? _actions;

  // Whether this row is hidden as the active drag source in
  // [MzDragSourceMode.hidden]: excluded from semantics without unmounting
  // its child subtree.
  set hidden(bool value) {
    if (_hidden == value) return;
    _hidden = value;
    clearSemantics();
    markNeedsSemanticsUpdate();
  }

  // Picks the item up; while set, the box takes the hits on its whole
  // area (as an opaque [Listener]), else only its child's.
  PointerDownEventListener? _onPointerDown;

  // Takes [box]'s settings, updating the semantics when they change.
  void _update(_MzItemBox box) {
    _onPointerDown = box.onPointerDown;
    hidden = box.hidden;
    if (box.semanticIndex == _semanticIndex &&
        box.container == _container &&
        identical(box.actions, _actions)) {
      return;
    }
    _semanticIndex = box.semanticIndex;
    _container = box.container;
    _actions = box.actions;
    markNeedsSemanticsUpdate();
  }

  // The pacer the box's next layout and next paint are timed for
  // ([timeFirstLayoutAndPaint]), or null: a pending target, taken by the
  // layout or paint it times.
  MzMountPacer? _layoutTimer;
  MzMountPacer? _paintTimer;

  @override
  void performLayout() {
    final pacer = _layoutTimer;
    if (pacer == null) return super.performLayout();
    _layoutTimer = null;
    final start = pacer.now;
    super.performLayout();
    pacer.recordLayout(pacer.now - start);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final pacer = _paintTimer;
    if (pacer == null) return super.paint(context, offset);
    _paintTimer = null;
    final start = pacer.now;
    super.paint(context, offset);
    pacer.recordPaint(pacer.now - start);
  }

  @override
  bool hitTestSelf(Offset position) => _onPointerDown != null;

  @override
  void handleEvent(PointerEvent event, HitTestEntry entry) {
    if (event is PointerDownEvent) _onPointerDown?.call(event);
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    if (!_hidden) super.visitChildrenForSemantics(visitor);
  }

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    if (_hidden) return;
    if (_semanticIndex case final index?) {
      config
        ..isSemanticBoundary = true
        ..indexInParent = index;
    }
    if (_container) config.isSemanticBoundary = true;
    if (_actions case final actions?) config.customSemanticsActions = actions;
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(
      IntProperty('semanticIndex', _semanticIndex, defaultValue: null),
    );
  }
}
