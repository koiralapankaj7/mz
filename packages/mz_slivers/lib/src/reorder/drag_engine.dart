/// @docImport 'package:mz_slivers/src/reorder/handle.dart';
library;

import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_slivers/src/data/mz_sliver_child_delegate.dart';
import 'package:mz_slivers/src/data/mz_sliver_index.dart';
import 'package:mz_slivers/src/data/mz_sliver_item_kind.dart';
import 'package:mz_slivers/src/layout/mz_sliver_layout.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';
import 'package:mz_slivers/src/reorder/config.dart';
import 'package:mz_slivers/src/reorder/drop_geometry.dart';
import 'package:mz_slivers/src/reorder/paint_state.dart';
import 'package:mz_slivers/src/reorder/reorderable_item.dart';
import 'package:mz_slivers/src/reorder/types.dart';
import 'package:mz_slivers/src/widgets/sliver.dart';

/// The drag engine of one reorderable [MzSliver]: the list's
/// configuration and items, the drag in flight (pickup, the gap under the
/// pointer, displacement, auto-scroll, the drop slide) and the moves
/// without a drag.
///
/// The list's [MzSliverState] makes it only while the list has a
/// [MzSliver.reorder] and owns it, as `SliverReorderableListState` holds
/// its drag (`_items`, `_dragInfo`); the state's public members forward to
/// it.
///
/// How a drag runs, as in Flutter's SliverReorderableListState:
///   1. Mounted items (MzReorderableItemState) register with registerItem.
///   2. Pickup hands the pointer to a MultiDragGestureRecognizer whose
///      onStart returns an MzDragSession (a Drag).
///   3. The source item becomes a placeholder (or a ghost); the proxy
///      lives in an [OverlayPortal] mounted on the sliver element.
///   4. The proxy's rect drives auto-scroll; its edges drive the gap
///      ([MzDropGeometry.insertIndex]).
@internal
final class MzReorderEngine {
  /// Creates the engine of the list [host].
  MzReorderEngine(this.host);

  /// The list this engine drags in: its ticker provider and its render
  /// object.
  final MzSliverState host;

  late final _ReorderAnnouncer _announcer = _ReorderAnnouncer(this);

  MzReorderConfig? _config;

  // Whether [dispose] has run.
  bool _disposed = false;

  /// See [MzSliverState.reorderConfig].
  MzReorderConfig? get config => _config;

  /// The active reorder configuration; throws a [FlutterError] when no
  /// configuration is attached.
  MzReorderConfig requireConfig() =>
      _config ??
      (throw FlutterError(
        'MzSliver has no active reorder configuration.\n'
        'Give the list an enabled `MzSliver(reorder: ...)`.',
      ));

  /// Whether the list's reorder is on: a configuration is attached
  /// ([attach]).
  bool get isAttached => _config != null;

  /// Returns the mounted widget key for item [index], or `null` when none.
  Key? itemKeyOf(int index) => hostRenderer?.childManager.mountedKeyOf(index);

  /// The reorder paint of [renderer], the list's: its own while reorder is
  /// on (made on the first ask), null while it is off.
  MzSliverReorderPaint? paintOf(RenderMzSliver renderer) => isAttached
      ? renderer.reorderPaint ?? MzSliverReorderPaint(renderer)
      : null;

  /// Turns the list's reorder off ([MzReorderConfig.enabled] false, or the list
  /// going away): ends any drag as configured state, drops the pending pickup
  /// and the configuration.
  ///
  /// [attach] turns it on again.
  void detach({bool sameData = true}) {
    final hadConfig = _config != null;
    endDragForConfiguration();
    _dropPickup();
    _disposeDisplaceAnim();
    if (hadConfig) {
      SemanticsBinding.instance.removeSemanticsEnabledListener(
        _handleSemanticsEnabledChanged,
      );
    }
    _config = null;
    _itemsToRefresh.clear();
    _refreshAllItems = false;
    _clearDraggableBounds();
    if (hadConfig && !_disposed && sameData) _updateItemWiring();
  }

  void _clearDraggableBounds() {
    _boundsData = _cachedFirstDraggable = _cachedLastDraggable = null;
    _draggableBoundsValid = false;
  }

  /// Installs the list's reorder configuration [value], turning its reorder
  /// on when it was off.
  ///
  /// When reorder was already on, the mounted items and drag handles are
  /// refreshed where the new configuration changes what they build.
  /// [sameData] tells whether the list keeps its data in the update that
  /// brings [value]: the mounted items then still sit at the indices they
  /// know and refresh at once; otherwise the list refreshes them as it
  /// places them in the new data, in the same update (see [didKeepItem]).
  /// Turning reorder on refreshes nothing here: the items hear it from the
  /// list's reorder scope.
  ///
  /// What an item reads only when a pointer goes down
  /// ([MzReorderConfig.canDrag] for the long press, and every drag
  /// callback) needs no refresh. The move actions, which depend on
  /// [MzReorderConfig.canDrag], [MzReorderConfig.canDropTo],
  /// [MzReorderConfig.canMoveTo],
  /// [MzReorderConfig.rangeOf] and
  /// [MzReorderConfig.headerDragMovesSection], are refreshed only while
  /// semantics is enabled ([SemanticsBinding.semanticsEnabled]); turning
  /// it on refreshes them.
  void attach(MzReorderConfig value, {bool sameData = true}) {
    final m = value.motion;
    assert(
      !m.displaceAnimationDuration.isNegative,
      'displaceAnimationDuration must not be negative',
    );
    assert(
      !m.pickupAnimationDuration.isNegative,
      'pickupAnimationDuration must not be negative',
    );
    assert(
      !m.dropIntoHoverDuration.isNegative,
      'dropIntoHoverDuration must not be negative',
    );
    if (identical(_config, value)) return;
    final old = _config;
    if (old == null) {
      SemanticsBinding.instance.addSemanticsEnabledListener(
        _handleSemanticsEnabledChanged,
      );
    }
    _config = value;
    if (old?.canDrag != value.canDrag || old?.rangeOf != value.rangeOf) {
      _draggableBoundsValid = false;
      _notifyHandles();
    }
    if (session case final s? when old != value) {
      if (sameData) {
        _onConfigUpdatedInDrag(s, old, value);
      } else {
        if (!_hasPendingConfig) _pendingConfigOld = old;
        _hasPendingConfig = true;
        renderer
          ?..requestLayoutSync()
          ..markNeedsLayout();
      }
    } else if (session == null) {
      displaceAnim?.duration = m.displaceAnimationDuration;
    }
    if (!_disposed &&
        sameData &&
        (old == null || _itemWiringChanged(old, value))) {
      _updateItemWiring();
    }
  }

  bool _hasPendingConfig = false;
  MzReorderConfig? _pendingConfigOld;

  void _onConfigUpdatedInDrag(
    MzDragSession s,
    MzReorderConfig? old,
    MzReorderConfig value,
  ) {
    final displaceChanged =
        old?.motion.displaceDuringDrag != value.motion.displaceDuringDrag;
    if (value.onDropIntoHover == null) _cancelDropIntoHoverTimer();
    if (old?.canDropTo != value.canDropTo ||
        old?.allowDropInto != value.allowDropInto ||
        old?.rangeOf != value.rangeOf) {
      s.range = value.rangeOf?.call(s.index);
      _forgetAnswers();
      if (_intoIndex != null &&
          (!value.allowDropInto || !_acceptsDropInto(s, _intoIndex!))) {
        _setDropInto(null, notify: false);
      }
      if (!identical(session, s)) return;
      if (_insertIndex case final cur? when !s.staysAt(cur)) {
        final t = cur > s.index ? cur - 1 : cur;
        if ((!withinRange(s.range, t) || !_acceptsGap(s, cur)) &&
            identical(session, s)) {
          _commitInsertIndex(s, s.index, notify: false);
        }
      }
      if (!identical(session, s)) return;
    }
    if (displaceChanged) {
      if (value.motion.displaceDuringDrag) {
        _resyncMountedForGap(s);
      } else {
        for (final item in _items.values) {
          item.resetGap();
        }
      }
    }
    if (old?.dragSourceMode != value.dragSourceMode ||
        old?.dragSourceOpacity != value.dragSourceOpacity) {
      final ctx =
          _resolveAnnounceContext(s.index) ??
          (host.mounted ? host.context : null);
      _applySourcePaint(value, s, ctx);
      if (old?.dragSourceMode != value.dragSourceMode) {
        _items[s.index]?.syncHidden();
        if (_insertIndex != null) {
          _items[s.index]?.updateForGap(s, _insertIndex!, animate: false);
        }
      }
    }
    if (displaceChanged || old?.dropIndicator != value.dropIndicator) {
      paint?.setDropIndicator(_resolveDropIndicator(value, s.twoAxis));
    }
    if (old?.sectionDropIndicator != value.sectionDropIndicator) {
      _lastSectionIndex = null;
      _refreshDropSection();
    }
    if (old?.proxyDecorator != value.proxyDecorator) s.proxyDirty = true;
  }

  // Asks every item of the list to rebuild if the configuration (or
  // whether semantics is enabled) changed what it builds.
  void _updateItemWiring() {
    if (!host.mounted) return;
    final renderer = hostRenderer;
    for (final item in _items.values.toList(growable: false)) {
      item.didChangeConfig(renderer);
    }
  }

  /// Asks the host list's mounted item at [index], which a data update keeps
  /// without rebuilding it, to check what it builds from the new data (its move
  /// actions) and rebuild in this frame if that changed.
  ///
  /// False when the item is not the host's, to be rebuilt instead.
  ///
  /// Called while the host list updates, above the item.
  bool didKeepItem(int index, RenderMzSliver renderer) {
    final item = _items[index];
    if (item == null) return false;
    item.didChangeConfig(renderer);
    return true;
  }

  // Whether what the items build differs between [a] and [b].
  //
  // Apps (and mz_table) build their configuration, with new callbacks,
  // every build. The items build the long press wiring from
  // [MzReorderConfig.longPressEnabled] alone ([MzReorderConfig.canDrag]
  // is asked when a pointer goes down), and the drag source's placeholder
  // from [MzReorderConfig.dragSourceMode]; only the move actions depend
  // on the callbacks, and only while semantics is enabled. Then the items
  // compare what they would build (see
  // `MzReorderableItemState.didChangeConfig`) and most rebuild nothing.
  bool _itemWiringChanged(MzReorderConfig a, MzReorderConfig b) =>
      _resolveLongPressEnabled(a.longPressEnabled) !=
          _resolveLongPressEnabled(b.longPressEnabled) ||
      (a.dragSourceMode != b.dragSourceMode && session != null) ||
      a.semanticActionsOnChild != b.semanticActionsOnChild ||
      (SemanticsBinding.instance.semanticsEnabled &&
          (a.canDrag != b.canDrag ||
              a.canDropTo != b.canDropTo ||
              a.canMoveTo != b.canMoveTo ||
              a.rangeOf != b.rangeOf ||
              a.headerDragMovesSection != b.headerDragMovesSection));

  // Resolves [MzReorderConfig.longPressEnabled]: null picks the
  // platform's default, on for touch platforms and off for desktop ones.
  //
  // The platform is [defaultTargetPlatform], as the widgets layer reads
  // it: `Theme.of(context).platform` would make every item depend on the
  // material theme and rebuild with it.
  static bool _resolveLongPressEnabled(bool? configValue) =>
      configValue ??
      switch (defaultTargetPlatform) {
        .iOS || .android || .fuchsia => true,
        _ => false,
      };

  /// Whether the items of the host list pick up on a long press: a
  /// configuration is attached and its [MzReorderConfig.longPressEnabled]
  /// resolves to true.
  bool get longPressEnabled =>
      _config != null && _resolveLongPressEnabled(_config!.longPressEnabled);

  // Refreshes the move actions of the host list's items when semantics is
  // turned on: they are not computed while it is off.
  //
  // Semantics turns on from the platform or from a widget that ensures it
  // as it mounts (in a build), so the host list's next layout refreshes
  // the items, in a layout callback, in a frame or out of one.
  void _handleSemanticsEnabledChanged() {
    if (_disposed) return;
    if (!SemanticsBinding.instance.semanticsEnabled) {
      _clearDraggableBounds();
      return;
    }
    _refreshAllItems = true;
    hostRenderer?.refreshItemWiringInLayout();
  }

  // Whether the host list's next layout refreshes every item
  // ([refreshItemWiring]); else only [_itemsToRefresh].
  bool _refreshAllItems = false;

  // Items whose drag the list's configuration ended
  // ([endDragForConfiguration]): the host list's next layout rebuilds
  // them without their placeholder.
  final Set<MzReorderableItemState> _itemsToRefresh = {};

  /// The list's render object: the first render object below the list's
  /// state ([BuildContext.findRenderObject]), null when the list is not
  /// mounted.
  RenderMzSliver? get hostRenderer {
    if (!host.mounted) return null;
    final renderer = host.context.findRenderObject();
    return renderer is RenderMzSliver ? renderer : null;
  }

  /// Asks every item of the host list to rebuild if what it builds changed;
  /// called by the list's layout (see
  /// [RenderMzSliver.refreshItemWiringInLayout]).
  void refreshItemWiring() {
    final all = _refreshAllItems;
    _refreshAllItems = false;
    final some = _itemsToRefresh.toList(growable: false);
    _itemsToRefresh.clear();
    if (all) return _updateItemWiring();
    for (final item in some) {
      if (identical(_items[item.index], item)) item.didChangeConfig(null);
    }
  }

  // Disposes the shared displacement animation, if made. The next drag
  // makes it again ([_ensureDisplaceAnim]).
  void _disposeDisplaceAnim() {
    displaceAnim
      ?..removeListener(_onDisplaceTick)
      ..removeStatusListener(_onDisplaceAnimStatus)
      ..dispose();
    displaceAnim = null;
  }

  /// Single shared displacement animation.
  AnimationController? displaceAnim;

  AnimationController? _ensureDisplaceAnim() => displaceAnim ??=
      AnimationController(
          vsync: host,
          duration: (_config?.motion ?? const MzReorderMotion())
              .displaceAnimationDuration,
        )
        ..addListener(_onDisplaceTick)
        ..addStatusListener(_onDisplaceAnimStatus);

  void _pushDisplacement(
    MzSliverReorderPaint paint,
    MzReorderableItemState item,
    double t,
  ) {
    final (s, tg) = (item.startOffset, item.targetOffset);
    if (s == .zero && tg == .zero) return;
    paint.setItemDisplacement(
      item.index,
      s.dx + (tg.dx - s.dx) * t,
      s.dy + (tg.dy - s.dy) * t,
    );
  }

  void _onDisplaceTick() {
    if ((paint, displaceAnim) case (final p?, final anim?)) {
      final t = Curves.easeInOut.transform(anim.value);
      for (final item in _items.values) {
        _pushDisplacement(p, item, t);
      }
    }
  }

  /// Pushes [item]'s current interpolated displacement into [paint] (e.g.
  /// when a parked item unparks mid-drag).
  void syncDisplacement(MzReorderableItemState item) {
    if (paint case final p?) {
      _pushDisplacement(
        p,
        item,
        displaceAnim == null
            ? 1.0
            : Curves.easeInOut.transform(displaceAnim!.value),
      );
    }
  }

  void _onDisplaceAnimStatus(AnimationStatus status) {
    // When the tween settles, snap each item's start = target so the next
    // restart reads a clean baseline.
    if (status != .completed) return;
    for (final item in _items.values) {
      item.startOffset = item.targetOffset;
    }
  }

  void _restartDisplacementAnimation() => displaceAnim?.forward(from: 0);

  // Mounted item states, keyed by item index in sort order.
  final SplayTreeMap<int, MzReorderableItemState> _items =
      SplayTreeMap<int, MzReorderableItemState>();

  // Render-level listeners of mounted [MzDragHandle] boxes, notified when
  // drag state or pickup predicates change so mouse cursors refresh without
  // rebuilding items.
  final Set<VoidCallback> _handleListeners = {};

  void addHandleListener(VoidCallback listener) =>
      _handleListeners.add(listener);

  void removeHandleListener(VoidCallback listener) =>
      _handleListeners.remove(listener);

  void _notifyHandles() {
    for (final listener in _handleListeners.toList(growable: false)) {
      listener();
    }
  }

  // ---- Active drag state ----

  /// The drag in progress, or null.
  MzDragSession? session;

  int? _insertIndex;

  /// The mounted [MzDragProxyPortalState] host, set by its state lifecycle.
  MzDragProxyPortalState? proxyPortalHost;
  int _proxyGeneration = 0;
  EdgeDraggingAutoScroller? _autoScroller;
  ScrollableState? _scrollable;

  /// Builds the offstage [OverlayPortal] host mounted on `MzSliverElement`.
  Widget buildProxyPortal() =>
      MzDragProxyPortal(engine: this, generation: _proxyGeneration);

  /// Unregisters [host] when it unmounts or switches engines.
  void detachProxyPortal(MzDragProxyPortalState host) {
    if (identical(proxyPortalHost, host)) proxyPortalHost = null;
  }

  /// The host renderer of the drag in progress.
  RenderMzSliver? renderer;

  /// What [renderer] paints of the drag in progress.
  MzSliverReorderPaint? get paint => renderer?.reorderPaint;

  /// Bounds the proxy of the drag in progress.
  DragBoundaryDelegate<Rect>? dragBoundary;

  /// The overlay the proxy of the drag in progress paints in.
  RenderBox? overlayBox;

  // ---- Geometry cache (built lazily; shifted on scroll) ----
  //
  // Holds natural global top-left + size per mounted item so the gap
  // algorithm doesn't call `findRenderObject`/`localToGlobal` per item
  // per pointer event. Invalidated on item mount/unmount; shifted in
  // place when the list scrolls (auto-scroll, a mouse wheel).
  final Map<int, Offset> _cachedNaturalTopLeft = <int, Offset>{};
  final Map<int, Size> _cachedItemSize = <int, Size>{};
  bool _geometryCachePopulated = false;
  double _lastCachedScrollOffset = 0;

  void _ensureGeometryCache() {
    if (_geometryCachePopulated) return _followScroll();
    _cachedNaturalTopLeft.clear();
    _cachedItemSize.clear();
    for (final MapEntry(:key, :value) in _items.entries) {
      if (value.context.findRenderObject() case final RenderBox box
          when box.hasSize) {
        final nat = paint != null
            ? paint!.naturalGlobalTopLeftForItem(key)
            : box.localToGlobal(.zero);
        if (nat == null) continue;
        _cachedNaturalTopLeft[key] = nat;
        _cachedItemSize[key] = box.size;
      }
    }
    _geometryCachePopulated = true;
    _lastCachedScrollOffset = _scrollable?.position.pixels ?? 0;
  }

  void _invalidateGeometryCache() {
    _cachedNaturalTopLeft.clear();
    _cachedItemSize.clear();
    _geometryCachePopulated = false;
    _reflowCandidates.clear();
    _reflowCandidatesData = _reflowCandidatesLayout = null;
  }

  // Shifts the cached positions by how far the list scrolled since they
  // were read: the auto-scroller reports its own scrolling, but a scroll
  // the drag did not start (a mouse wheel) moves the items too, and
  // mounts none when it is short. One comparison when nothing scrolled.
  void _followScroll() {
    final (s, sc) = (session, _scrollable);
    if (s == null || sc == null) return;
    final newOffset = sc.position.pixels;
    final delta = newOffset - _lastCachedScrollOffset;
    if (delta == 0) return;
    // Content moves against scrollable.axisDirection when pixels increase,
    // regardless of the sliver's growthDirection (before `center` still
    // moves visually upward when a downward CustomScrollView scrolls down).
    final shift = mzAxisOffset(
      s.scrollDirection,
      axisDirectionIsReversed(sc.axisDirection) ? delta : -delta,
    );
    for (final key in _cachedNaturalTopLeft.keys) {
      // Pinned headers/footers may stay held at the viewport edge or change
      // pin state as the list scrolls; re-read their laid-out position
      // instead of shifting them blindly by the scroll delta.
      _cachedNaturalTopLeft[key] =
          ((_items[key]?.widget.kind.pinned ?? false)
              ? paint?.naturalGlobalTopLeftForItem(key)
              : null) ??
          _cachedNaturalTopLeft[key]! + shift;
    }
    _lastCachedScrollOffset = newOffset;
  }

  // ---- Pending pickup (between addPointer and onStart) ----
  MultiDragGestureRecognizer? _recognizer;

  // The untransformed down event [_recognizer] tracks: a handle and the
  // item body hear the same one for one press.
  PointerDownEvent? _recognizerDown;
  int? _pendingDragIndex;

  // The row at [_pendingDragIndex] when the pointer went down.
  MzReorderableItemState? _pendingDragItem;

  /// See [MzSliverState.isDragging].
  bool get isDragging => session != null;

  /// See [MzSliverState.insertIndex].
  int? get insertIndex => _insertIndex;

  /// See [MzSliverState.currentDrop].
  MzReorderDrop? get currentDrop =>
      switch ((session, _insertIndex, _intoIndex)) {
        (final s?, final ins?, final into?) => _dropOf(s, ins, into: into),
        (final s?, final ins?, null) => s.staysAt(ins) ? null : _dropOf(s, ins),
        _ => null,
      };

  /// See [MzSliverState.currentTarget].
  MzReorderTarget? get currentTarget =>
      switch ((session, _insertIndex, _intoIndex)) {
        (final _?, final _?, final into?) => MzReorderTarget(
          targetIndex: into,
          edge: .onto,
        ),
        (final s?, final ins?, null) =>
          s.staysAt(ins)
              ? null
              : ins > s.index
              ? MzReorderTarget(targetIndex: ins - 1, edge: .after)
              : MzReorderTarget(targetIndex: ins, edge: .before),
        _ => null,
      };

  // ---- The list's first and last draggable items, for the move actions ----
  //
  // Found by scanning from each end (usually a step or two) once per data
  // and canDrag, not per item that builds its move actions: every item
  // sees the same bounds whatever order the items build in, and a table
  // that builds its rows with semantics on reads canDrag once per data, not
  // twice per row. Kept for semantics only; a drag reads nothing from it.
  bool _draggableBoundsValid = false;
  int? _cachedFirstDraggable;
  int? _cachedLastDraggable;
  MzSliverChildDelegate? _boundsData;

  /// The first and last draggable items of [renderer]'s data, the host
  /// list's renderer.
  ({int? first, int? last}) draggableBounds(RenderMzSliver renderer) {
    final data = renderer.data;
    final previous = _boundsData;
    if (!_draggableBoundsValid ||
        previous == null ||
        (!identical(previous, data) && data.structureChanged(previous))) {
      final count = renderer.itemCount;
      final first = draggableIn(renderer, 0, count);
      _cachedFirstDraggable = first;
      _cachedLastDraggable = first == null
          ? null
          : draggableIn(renderer, first, count, last: true);
      _draggableBoundsValid = true;
      _boundsData = data;
    }
    return (first: _cachedFirstDraggable, last: _cachedLastDraggable);
  }

  static void _ensureRead(RenderMzSliver r, int i) {
    final idx = r.compiledIndex;
    if (idx.hasUnread && i >= 0 && i < idx.itemCount && !idx.isRead(i)) {
      r.readItems(i, i);
    }
  }

  /// The first draggable item of [renderer]'s data in `[start, end)`, or the
  /// [last] one; null when none.
  ///
  /// Stops at the first it finds.
  int? draggableIn(
    RenderMzSliver renderer,
    int start,
    int end, {
    bool last = false,
  }) {
    final config = _config;
    final from = math.max(0, start);
    final to = math.min(renderer.itemCount, end);
    final step = last ? -1 : 1;
    for (var i = last ? to - 1 : from; last ? i >= from : i < to; i += step) {
      _ensureRead(renderer, i);
      if (!renderer.isPinnedItem(i) &&
          (config == null || canPickUp(config, i))) {
        return i;
      }
    }
    return null;
  }

  // ---- Imperative API ----

  /// See [MzSliverState.moveItem].
  void moveItem(int from, int to) {
    assert(
      !isDragging,
      'MzSliverState.moveItem($from, $to) called during a drag. Call '
      'cancelReorder() first.',
    );
    if (isDragging || from == to) return;
    final cfg = _config;
    if (cfg == null) return;
    final renderer = _hostRenderer();
    final count = renderer?.itemCount;
    final valid =
        count != null && from >= 0 && from < count && to >= 0 && to < count;
    assert(
      valid,
      'MzSliverState.moveItem($from, $to) called with out-of-range '
      'indices. The list has ${count ?? 'an unknown number of'} items.',
    );
    if (valid) _moveDirect(cfg, renderer, from, to, 1);
  }

  /// See [MzSliverState.moveSection].
  void moveSection(int header, int to) {
    assert(
      !isDragging,
      'MzSliverState.moveSection($header, $to) called during a drag. '
      'Call cancelReorder() first.',
    );
    final cfg = _config;
    final renderer = _hostRenderer();
    if (isDragging || cfg == null || renderer == null) return;
    _ensureRead(renderer, header);
    final index = renderer.compiledIndex;
    final valid =
        header >= 0 &&
        header < index.itemCount &&
        MzDropGeometry.isHeader(index, header);
    final count =
        (valid ? sectionEndOf(renderer, header) : header + 1) - header;
    final inRange = valid && to >= 0 && to <= index.itemCount - count;
    assert(
      inRange,
      'MzSliverState.moveSection($header, $to): $header is not a '
      'header, or $to is out of range.',
    );
    if (inRange && to != header) _moveDirect(cfg, renderer, header, to, count);
  }

  // Reports the move of the [count] items from [from] to [to] (counted
  // with them removed) for [moveItem] and [moveSection], as a drop would.
  void _moveDirect(
    MzReorderConfig cfg,
    RenderMzSliver? renderer,
    int from,
    int to,
    int count,
  ) {
    cfg.onReorderStart?.call(from);
    if (_disposed) return;
    reportReorderEnd(
      cfg,
      from,
      _moveDrop(renderer, from, count, to > from ? to + count : to),
      cancelled: false,
    );
    if (!_disposed) _announcer.announce(MzReorderSemanticEvent.drop, from, to);
  }

  // The drop of a move without a pointer: the [count] items from [from]
  // into the gap [gap] of [renderer]'s list.
  static MzReorderDrop _moveDrop(
    RenderMzSliver? renderer,
    int from,
    int count,
    int gap,
  ) {
    if (renderer != null) {
      _ensureRead(renderer, from);
      _ensureRead(renderer, gap - 1);
      _ensureRead(renderer, gap);
    }
    return _buildDrop(
      renderer,
      from,
      count == 1 ? List<int>.unmodifiable([from]) : MzIndexRange(from, count),
      gap,
    );
  }

  /// Returns whether the configuration lets a keyboard or screen-reader move
  /// ([moveItem], or with [count] items [moveSection]) take the item at [from]
  /// to [to]: the item next to the place it lands is inside
  /// [MzReorderConfig.rangeOf], and [MzReorderConfig.canMoveTo] accepts the
  /// move, or, without one, [MzReorderConfig.canDropTo] accepts the drop it
  /// reports.
  ///
  /// The screen-reader and keyboard moves offer only these.
  bool acceptsMove(
    RenderMzSliver? renderer,
    int from,
    int to, {
    int count = 1,
  }) {
    final config = _config;
    if (config == null) return true;
    final gap = to > from ? to + count : to;
    if (!withinRange(config.rangeOf?.call(from), gap > from ? gap - 1 : gap)) {
      return false;
    }
    if (config.canMoveTo case final canMoveTo?) return canMoveTo(from, to);
    return acceptsDrop(config, () => _moveDrop(renderer, from, count, gap));
  }

  // The host renderer: the drag's, or the one the items found.
  RenderMzSliver? _hostRenderer() => renderer ?? hostRenderer;

  // The drop of the drag in flight at the gap [insert], or into [into].
  MzReorderDrop _dropOf(MzDragSession session, int insert, {int? into}) =>
      _buildDrop(
        renderer,
        session.index,
        session.dragSet,
        into == null ? insert : into + 1,
        into: into,
      );

  // The drop of the items [indices] (picked at [from]) into the gap
  // [gap] of [renderer]'s list, or into [into].
  static MzReorderDrop _buildDrop(
    RenderMzSliver? renderer,
    int from,
    List<int> indices,
    int gap, {
    int? into,
  }) => MzDropGeometry.drop(
    from: from,
    indices: indices,
    gap: gap,
    itemCount: renderer?.itemCount,
    index: renderer?.index,
    into: into,
  );

  /// Returns whether dragging a row of [kind] moves its whole section: a header
  /// (pinned or unpinned) with [MzReorderConfig.headerDragMovesSection].
  bool movesSection(MzSliverItemKind kind) =>
      kind.isHeader && (_config?.headerDragMovesSection ?? false);

  /// Where the screen-reader actions move the section headed by [header], as
  /// [moveSection]'s `to`: before the previous section boundary, after the next
  /// section, to the first or the last boundary the configuration accepts
  /// ([acceptsMove]).
  ///
  /// Null entries have no target.
  ({int? up, int? start, int? down, int? end})? sectionMoveTargets(
    RenderMzSliver renderer,
    int header,
  ) {
    _ensureRead(renderer, header);
    final idx = renderer.index;
    final knownEnd =
        header >= 0 &&
            header < idx.itemCount &&
            MzDropGeometry.isHeader(idx, header)
        ? sectionEndOf(renderer, header)
        : null;
    return MzDropGeometry.sectionMoveTargets(
      renderer.index,
      header,
      knownEnd: knownEnd,
      delegate: renderer.data,
      accepts: _config == null
          ? null
          : (to, count) => acceptsMove(renderer, header, to, count: count),
    );
  }

  /// See [MzSliverState.cancelReorder].
  void cancelReorder() {
    final session = this.session;
    if (session == null) return;
    final from = session.index;
    final cfg = _config;
    _cleanupDrag();
    reportReorderEnd(cfg, from, null, cancelled: true);
    if (!_disposed) {
      _announcer.announce(MzReorderSemanticEvent.cancel, from, null);
    }
  }

  /// Ends any in-flight drag because the host list's configuration changed (see
  /// [cancelReorder]): in its update, removal or disposal, or as an item past
  /// its new data unmounts, or as this controller is disposed.
  ///
  /// Reports and tells nothing.
  void endDragForConfiguration() {
    if (session == null) return;
    _cleanupDrag(configured: true);
  }

  Offset? _naturalTopLeftOf(int index) {
    _ensureGeometryCache();
    return _cachedNaturalTopLeft[index];
  }

  /// For layouts that reflow on reorder (masonry): where each mounted item and
  /// the dragged one move for the current gap, relative to their natural
  /// positions.
  ///
  /// Null for lists and grids.
  Map<int, Offset>? reflowShifts;

  void _updateReflowShifts(MzDragSession session, int insert) {
    reflowShifts = paint?.reflowShifts(session.index, insert, _items.keys);
  }

  /// Vector from [from]'s natural cell to [to]'s natural cell.
  ///
  /// Used by 2-D shift math. `null` when either is unmounted.
  Offset? twoAxisShiftDelta(int from, int to) =>
      switch ((_naturalTopLeftOf(from), _naturalTopLeftOf(to))) {
        (final a?, final b?) => b - a,
        _ => null,
      };

  /// [main] along [session]'s scroll axis, as a screen offset.
  Offset mainAxisShift(MzDragSession session, double main) =>
      mzAxisOffset(session.scrollDirection, session.reverse ? -main : main);

  // Main-axis delta from item `[from, end)` to landing gap [gap].
  static double _gapMainDelta(
    MzSliverReorderPaint paint,
    int from,
    int end,
    int gap,
  ) => gap < from
      ? paint.naturalMainOffsetOf(gap) - paint.naturalMainOffsetOf(from)
      : paint.naturalMainEndOf(gap - 1) - paint.naturalMainEndOf(end - 1);

  /// Main-axis displacement stride for an intervening row during a 1-D drag:
  /// the dragged item's extent plus [MzListLayout.spacing] when the layout
  /// inserts spacing around plain items.
  double itemMainStride(MzDragSession session) {
    final layout = renderer?.sliverLayout;
    final spacing =
        layout is MzListLayout &&
            layout.spacing > 0 &&
            (renderer?.compiledIndex.flagsAt(session.index) ?? 0) == 0
        ? layout.spacing
        : 0.0;
    return session.itemMainExtent + spacing;
  }

  /// Where a ghost or original source shows for the gap [gap]: in the gap, so
  /// it never covers an item displaced into its own place.
  ///
  /// Zero in hidden mode and without displacement.
  Offset sourceShift(MzDragSession session, int gap) {
    final cfg = _config;
    final from = session.index;
    if (cfg == null ||
        cfg.dragSourceMode == .hidden ||
        !cfg.motion.displaceDuringDrag ||
        (gap >= from && gap <= from + 1)) {
      return .zero;
    }
    if (session.twoAxis) {
      return reflowShifts?[from] ??
          twoAxisShiftDelta(from, gap > from ? gap - 1 : gap) ??
          .zero;
    }
    return paint == null
        ? .zero
        : mainAxisShift(session, _gapMainDelta(paint!, from, from + 1, gap));
  }

  // ---- Item registration ----

  /// Registers a mounted item with the controller.
  ///
  /// Called by `MzReorderableItem` on mount and on index change. Package-
  /// internal; consumers do not call this directly.
  void registerItem(MzReorderableItemState item) {
    _items[item.index] = item;
    // Invalidate (not incrementally update) the geometry cache —
    // `registerItem` fires before the item's first layout, so `box.hasSize`
    // is false and an incremental add would silently skip the entry.
    _invalidateGeometryCache();
    final session = this.session;
    final insert = _insertIndex;
    if (session != null && insert != null) {
      // An item mounted mid-drag (auto-scroll) needs its reflow target too.
      if (reflowShifts case final shifts?
          when !shifts.containsKey(item.index)) {
        _updateReflowShifts(session, insert);
      }
      item.updateForGap(session, insert, animate: false);
    }
  }

  /// Registers [item] again as it becomes active, unless an active item
  /// took its index while it was inactive (its update then registers it
  /// under its new index).
  void reattachItem(MzReorderableItemState item) {
    if (_items[item.index] case final other? when other != item) return;
    registerItem(item);
  }

  /// Unregisters an item.
  ///
  /// Called by `MzReorderableItem` on dispose. Package-internal; consumers
  /// do not call this directly.
  void unregisterItem(int index, MzReorderableItemState item) {
    if (_items[index] != item) return;
    _items.remove(index);
    _invalidateGeometryCache();
    // Source item unmounting because it scrolled out is fine — the proxy
    // is vsync'd to the host state, not the source. But if the source
    // unmounted because the host SHRUNK the list past its index, cancel.
    final session = this.session;
    if (session != null && session.index == index) {
      final renderer = this.renderer;
      if (renderer != null && index >= renderer.itemCount) {
        endDragForConfiguration();
      }
    }
  }

  // ---- Pickup ----

  /// Starts tracking [event] with [recognizer] to pick up the item at
  /// [index] once the recognizer accepts the gesture, like
  /// [SliverReorderableListState.startItemDragReorder].
  ///
  /// The drag handles and the item's long press call this; call it from a
  /// custom handle's `Listener.onPointerDown`. [index] must be an item that
  /// is on screen. The controller owns [recognizer] from here on and
  /// disposes it.
  ///
  /// Dedupes by press: when a handle and the item body both fire for one
  /// pointer down (handle inside body), the first request wins. A later
  /// press replaces a pickup that never started, even with the same
  /// pointer id (a mouse may reuse it): a tap that another recognizer won
  /// leaves its pickup behind without telling the controller.
  void startDragRequest({
    required int index,
    required PointerDownEvent event,
    required MultiDragGestureRecognizer recognizer,
  }) {
    if (_disposed || _config == null || session != null) {
      return recognizer.dispose();
    }
    final down = event.original as PointerDownEvent? ?? event;
    if (_recognizer != null) {
      if (identical(_recognizerDown, down)) return recognizer.dispose();
      _dropPickup();
    }
    if (!_items.containsKey(index)) return recognizer.dispose();
    _pendingDragIndex = index;
    _pendingDragItem = _items[index];
    _recognizer = recognizer
      ..onStart = _onDragStart
      ..addPointer(event);
    _recognizerDown = down;
  }

  // Disposes the recognizer of the last pickup and forgets the pickup.
  void _dropPickup() {
    if (_startingDrag) {
      _disposeRecognizerDeferred = _recognizer != null;
    } else {
      _recognizer?.dispose();
      _recognizer = null;
    }
    _recognizerDown = _pendingDragIndex = _pendingDragItem = null;
  }

  bool _startingDrag = false;
  bool _disposeRecognizerDeferred = false;
  MzSliverLayout? _sessionLayout;

  // Whether the global [position] lies on [item]'s row.
  static bool _isUnder(MzReorderableItemState item, Offset position) =>
      switch (item.context.findRenderObject()) {
        final RenderBox b when b.attached && b.hasSize =>
          (Offset.zero & b.size).contains(b.globalToLocal(position)),
        _ => false,
      };

  // The recognizer's `onStart`: picks up the pending item, as
  // `SliverReorderableListState._dragStart` does, in four steps: the
  // pressed item still under the pointer ([_pressedItemAt]), the session
  // and its scrollable ([_startSession]), the items it moves
  // ([_takeDragSet]), and the source, indicator and proxy it paints
  // ([_showDrag]).
  //
  // The recognizer stays with the engine for the whole drag and is
  // disposed when the drag ends ([_cleanupDrag]), like
  // `SliverReorderableListState`'s.
  Drag? _onDragStart(Offset position) {
    final item = _pressedItemAt(position);
    // A host that detached while the gesture was pending left no config.
    final config = _config;
    // A rejected pickup keeps the recognizer, which may not be disposed
    // inside its own `onStart`, as in Flutter's
    // `SliverReorderableListState`: the next pickup ([startDragRequest]),
    // the end of a drag, [detach] or [dispose] disposes it.
    if (item == null ||
        config == null ||
        !canPickUp(config, item.index, kind: item.widget.kind)) {
      return null;
    }
    _startingDrag = true;
    _disposeRecognizerDeferred = false;
    try {
      final session = _startSession(config, item, position);
      _takeDragSet(config, session, item);
      _showDrag(config, session, item);
      config.onReorderStart?.call(item.index);
      if (!identical(this.session, session) || _disposed) return null;
      _announcer.pickedUp(item.index);
      return session;
    } catch (_) {
      if (session != null) {
        _cleanupDrag();
      } else {
        _stopAutoScroll();
        _autoScroller = _scrollable = renderer = dragBoundary = overlayBox =
            null;
        _dropPickup();
      }
      rethrow;
    } finally {
      _startingDrag = false;
      if (_disposeRecognizerDeferred) {
        _disposeRecognizerDeferred = false;
        _recognizer?.dispose();
        _recognizer = null;
      }
    }
  }

  // The pending pickup's item, when it is still the pressed row and lies
  // under [position]; null otherwise. Clears the pending pickup.
  //
  // The row may have moved since the pointer went down on it (the list
  // scrolled, or rows came in above it): only the same row, still under
  // the pointer, is picked up. Another row would be moved, or a proxy
  // shown far from the pointer.
  MzReorderableItemState? _pressedItemAt(Offset position) {
    final (index, pressed) = (_pendingDragIndex, _pendingDragItem);
    _pendingDragIndex = _pendingDragItem = null;
    final item = index == null ? null : _items[index];
    return item != null && identical(item, pressed) && _isUnder(item, position)
        ? item
        : null;
  }

  // Starts the drag of [item] from [position]: the session, the
  // scrollable it auto-scrolls and the renderer it drags in, the Escape
  // key and the gap at the item's own place.
  MzDragSession _startSession(
    MzReorderConfig config,
    MzReorderableItemState item,
    Offset position,
  ) {
    // Build the shared displacement animation on the first real pickup.
    // Lists that never reorder pay nothing for it. A duration changed
    // during the previous drag applies from this one.
    _ensureDisplaceAnim()?.duration = config.motion.displaceAnimationDuration;
    final scrollable = _scrollable = Scrollable.maybeOf(item.context);
    final r = renderer = item.context
        .findAncestorRenderObjectOfType<RenderMzSliver>();
    dragBoundary = config.dragBoundaryProvider?.call(item.context);
    _autoScroller?.stopAutoScroll();
    _autoScroller = scrollable == null
        ? null
        : EdgeDraggingAutoScroller(
            scrollable,
            velocityScalar: config.motion.autoScrollerVelocityScalar,
            onScrollViewScrolled: _onAutoScrolled,
          );
    final dir = r?.paintAxisDirection ?? scrollable?.axisDirection ?? .down;
    final s = session = MzDragSession(
      engine: this,
      itemState: item,
      initialPosition: position,
      scrollDirection: axisDirectionToAxis(dir),
      reverse: axisDirectionIsReversed(dir),
      twoAxis: r?.sliverLayout.supportsTwoAxisReorder ?? false,
      shownIndex: r?.index,
      vsync: host,
    );
    _sessionLayout = r?.sliverLayout;
    _sessionCrossExtent = r?.constraints.crossAxisExtent;
    _sessionCrossDirection = r?.constraints.crossAxisDirection;
    _sessionPaintAxis = r?.paintAxisDirection;
    HardwareKeyboard.instance.addHandler(_onKeyDuringDrag);
    _insertIndex = item.index;
    r
      ?..onRendererDetached = endDragForConfiguration
      ..onIndexReplaced = _onIndexReplaced
      ..onLayoutChanged = _onLayoutChanged;
    return s;
  }

  // Takes the items [session] moves, for this drag only: a header's
  // section, [MzReorderConfig.dragSetOf]'s set or the item, the
  // [MzReorderConfig.rangeOf] it stays in, and the identities it follows
  // them by through a data change ([_onIndexReplaced]).
  void _takeDragSet(
    MzReorderConfig config,
    MzDragSession session,
    MzReorderableItemState item,
  ) {
    final (r, from) = (renderer, item.index);
    if (r != null &&
        movesSection(item.widget.kind) &&
        from < r.index.itemCount) {
      session
        ..sectionEnd = sectionEndOf(r, from)
        ..shownIndex = r.index;
    }
    session
      ..range = config.rangeOf?.call(from)
      ..dragSet = switch ((session.sectionEnd, config.dragSetOf)) {
        (final end?, _) => MzIndexRange(from, end - from),
        (null, final setOf?) => MzDropGeometry.dragSetFrom(
          setOf(from),
          from,
          r?.itemCount,
        ),
        _ => session.dragSet,
      }
      ..sourceKey = r?.mountedRowKeyAt(from);
    item.dragging = true;
    final set = session.dragSet;
    if (session.sectionEnd == null && set.length > 1) {
      session.dragSetKeys = [
        for (final i in set is MzIndexRange ? [set.first, set.last] : set)
          r?.mountedRowKeyAt(i),
      ];
    }
  }

  // Applies source and companion paint state for [session] from [config].
  void _applySourcePaint(
    MzReorderConfig config,
    MzDragSession session,
    BuildContext? context,
  ) {
    final paint = this.paint;
    if (paint == null) return;
    final ghostBase = context == null ? null : mzResolveSurfaceColor(context);
    paint.setItemSourceMode(
      session.index,
      session.proxyOwnsGlobalKey ? .hidden : config.dragSourceMode,
      config.dragSourceOpacity,
      ghostBase: ghostBase,
    );
    if (session.sectionEnd == null && session.dragSet.length > 1) {
      paint.setCompanionItems(
        session.dragSet,
        config.dragSourceMode == .original ? 1 : config.dragSourceOpacity,
        ghostBase: ghostBase,
      );
    }
  }

  // Marks the floating drag proxy overlay to rebuild (must be called outside
  // build/layout).
  void _rebuildProxyOverlay() {
    _proxyGeneration++;
    proxyPortalHost?.sync(show: session != null && _config != null);
  }

  // Shows the drag of [item]: how the source and the items it carries
  // paint, the drop indicator, every other item at its place, and the
  // proxy in the overlay.
  void _showDrag(
    MzReorderConfig config,
    MzDragSession session,
    MzReorderableItemState item,
  ) {
    _applySourcePaint(config, session, item.context);
    paint?.setDropIndicator(_resolveDropIndicator(config, session.twoAxis));
    // Reset every other item's offset to a clean baseline.
    for (final entry in _items.entries) {
      if (entry.key != item.index) {
        entry.value.updateForGap(session, item.index, animate: false);
      }
    }
    final overlay = Overlay.of(item.context, debugRequiredFor: item.widget);
    overlayBox = overlay.context.findRenderObject() as RenderBox?;
    _rebuildProxyOverlay();
    _notifyHandles();
  }

  // Escape during a pointer drag returns the dragged item home.
  bool _onKeyDuringDrag(KeyEvent event) {
    if (session case final s?
        when !s.returning &&
            event is KeyDownEvent &&
            event.logicalKey == .escape) {
      _returnHome(s);
      return true;
    }
    return false;
  }

  // Ends pointer tracking for [session]: no more drag updates, and the
  // auto-scroll stops where it is.
  void _stopFollowingPointer(MzDragSession session) {
    session.returning = true;
    _cancelDropIntoHoverTimer();
    final stepping = _stopAutoScroll();
    // Stop an auto-scroll step in flight where it is; a scroll another
    // finger is doing is the user's own.
    final position = _scrollable?.position;
    if (stepping && position != null && position.isScrollingNotifier.value) {
      position.jumpTo(position.pixels);
    }
  }

  // Stops the drag's auto-scroll, and returns whether it was running: a
  // step of it may still be in flight.
  bool _stopAutoScroll() {
    if (_autoScroller case final scroller?) {
      final stepping = scroller.scrolling;
      scroller.stopAutoScroll();
      return stepping;
    }
    return false;
  }

  // Slides the proxy back to the source while the gap closes, then ends
  // the drag as cancelled: [MzReorderConfig.onReorderEnd], and no
  // [MzReorderConfig.onReorder]. The rest of
  // the pointer gesture is ignored.
  void _returnHome(MzDragSession session) {
    _stopFollowingPointer(session);
    _setDropInto(null);
    _commitInsertIndex(session, session.index);
    session.finalDropPosition = _computeFinalDropPosition(
      session,
      session.index,
    );
    _slideProxy(session, cancelled: true);
  }

  // Slides the proxy of [session] to its [MzDragSession.finalDropPosition]
  // and then ends the drag with its [MzDragSession.pendingDrop] (none
  // when [cancelled]), unless the drag ended meanwhile.
  void _slideProxy(MzDragSession session, {bool cancelled = false}) {
    session.notifyPosition();
    void onStatus(AnimationStatus status) {
      if (status != .dismissed) return;
      session.proxyAnimation.removeStatusListener(onStatus);
      if (identical(this.session, session)) {
        _completeDrop(
          session.index,
          cancelled ? null : session.pendingDrop,
          cancelled: cancelled,
        );
      }
    }

    session.proxyAnimation
      ..addStatusListener(onStatus)
      ..reverse();
  }

  // Has the announcer tell a screen reader the drop target of the drag
  // in flight once it holds still.
  void _targetChanged(MzDragSession session) {
    if (_insertIndex case final insert? when _config != null) {
      _config!.onReorderUpdate?.call(
        _dropOf(session, insert, into: _intoIndex),
      );
      if (!identical(this.session, session) || _disposed) return;
    }
    _announcer.targetChanged(() {
      if (!identical(this.session, session) || session.returning) return null;
      return switch (_pendingDestination(session)) {
        final dest? => (session.index, dest),
        null => null,
      };
    });
  }

  // Where a drop now would put the dragged item (the picked one, when the
  // drag moves several): the source's own index when it would not move.
  // Null while hovering an item to drop into.
  int? _pendingDestination(MzDragSession session) =>
      _insertIndex == null || _intoIndex != null
      ? null
      : MzDropGeometry.pickedDestination(_dropOf(session, _insertIndex!));

  BuildContext? _resolveAnnounceContext(int sourceIndex) =>
      (_items[sourceIndex] ?? _items.values.firstOrNull)?.context;

  // ---- Drag update ----

  /// [session] moved with the pointer.
  void onSessionUpdate(MzDragSession session) {
    if (!identical(this.session, session) || session.returning) return;
    // B1: rows changed at the same count (didUpdateWidget's check does not
    // see them) and the drag's rows could not be followed into the new
    // index ([_onIndexReplaced]): committing the drag against stale
    // indices would move another row, so it ends.
    if (_itemsChangedSince(session)) {
      cancelReorder();
      return;
    }
    _syncSessionLayout(session);
    if (!identical(this.session, session) || session.returning) return;
    if (session.proxyDirty || session.hasPendingSnapshot) {
      session.proxyDirty = false;
      _rebuildProxyOverlay();
    } else {
      session.notifyPosition();
    }
    _updateInsertIndex();
    if (!identical(this.session, session) || session.returning) return;
    _autoScroller?.startAutoScrollIfNecessary(_dragTargetRect);
  }

  bool _needsReflowResync = false;

  void _resyncMountedForGap(MzDragSession session) {
    if (_insertIndex case final insert?) {
      if (session.twoAxis) _updateReflowShifts(session, insert);
      for (final item in _items.values) {
        item.updateForGap(session, insert, animate: false);
      }
    }
  }

  void _onLayoutChanged() {
    final s = session;
    if (s == null) {
      _needsReflowResync = _hasPendingConfig = false;
      _pendingConfigOld = null;
      return;
    }
    if (_hasPendingConfig) {
      final old = _pendingConfigOld;
      _hasPendingConfig = false;
      _pendingConfigOld = null;
      if (_config case final cfg?) _onConfigUpdatedInDrag(s, old, cfg);
      if (!identical(session, s)) return;
    }
    final synced = _syncSessionLayout(s, fromBuild: true);
    final resync = _needsReflowResync;
    _needsReflowResync = false;
    if (resync && !synced && identical(session, s)) _resyncMountedForGap(s);
  }

  double? _sessionCrossExtent;
  AxisDirection? _sessionCrossDirection;
  AxisDirection? _sessionPaintAxis;

  bool _syncSessionLayout(MzDragSession s, {bool fromBuild = false}) {
    final r = renderer;
    final layout = r?.sliverLayout;
    final prev = _sessionLayout;
    if (r == null || layout == null) return false;
    final (ce, cd, pa) = (
      r.constraints.crossAxisExtent,
      r.constraints.crossAxisDirection,
      r.paintAxisDirection,
    );
    final changed =
        prev == null ||
        (!identical(layout, prev) &&
            (layout.runtimeType != prev.runtimeType ||
                layout.shouldRelayout(prev))) ||
        (_sessionCrossExtent != null &&
            (_sessionCrossExtent != ce ||
                _sessionCrossDirection != cd ||
                _sessionPaintAxis != pa));
    _sessionLayout = layout;
    _sessionCrossExtent = ce;
    _sessionCrossDirection = cd;
    _sessionPaintAxis = pa;
    if (!changed) return false;
    _invalidateGeometryCache();
    reflowShifts = null;
    paint?.endPreview();
    final nextTwoAxis = layout.supportsTwoAxisReorder;
    if (s.twoAxis != nextTwoAxis) {
      s.twoAxis = nextTwoAxis;
      if (nextTwoAxis && _intoIndex != null) {
        _setDropInto(null, notify: !fromBuild);
        if (!identical(session, s)) return true;
      }
      if (_config case final c?) {
        paint?.setDropIndicator(_resolveDropIndicator(c, nextTwoAxis));
      }
    }
    final targetBox = fromBuild
        ? r.itemChildren[s.index]
        : _items[s.index]?.context.findRenderObject();
    if (targetBox case final RenderBox b when b.hasSize) {
      s
        ..syncVisuals(r, b)
        ..dragOffset = Offset(
          s.dragOffset.dx.clamp(0.0, b.size.width),
          s.dragOffset.dy.clamp(0.0, b.size.height),
        );
    }
    fromBuild ? s.proxyDirty = true : _rebuildProxyOverlay();
    _resyncMountedForGap(s);
    return true;
  }

  /// Resolves the exclusive end of the section headed by [header], using
  /// `sectionOf`/`sectionEndOf` in O(1)/O(log section length) on lazy indexes
  /// without rebuilding the index chunk-by-chunk.
  static int sectionEndOf(RenderMzSliver renderer, int header) {
    _ensureRead(renderer, header);
    final index = renderer.compiledIndex;
    if (!index.hasUnread) return index.sectionEndOf(header);
    final end =
        MzDropGeometry.findSectionEndByDelegate(
          renderer.data,
          header,
          index.itemCount,
        ) ??
        index.sectionEndOf(header);
    _ensureRead(renderer, end);
    return end;
  }

  // Hooked into `EdgeDraggingAutoScroller.onScrollViewScrolled`. The
  // proxy's global position is unchanged (pointer held still), but items
  // shifted under it. Recompute the gap; reading the geometry cache
  // shifts it in place ([_followScroll]).
  void _onAutoScrolled() {
    final session = this.session;
    if (session == null || session.returning) return;
    if (_itemsChangedSince(session)) {
      cancelReorder();
      return;
    }
    if (session.proxyDirty) {
      session.proxyDirty = false;
      _rebuildProxyOverlay();
    }
    _updateInsertIndex();
    if (!identical(this.session, session) || session.returning) return;
    _autoScroller?.startAutoScrollIfNecessary(_dragTargetRect);
  }

  // How far past the pointer, along the scroll axis, the auto-scroll
  // target reaches at least: half a 48 logical-pixel touch target.
  static const double _autoScrollPointerReach = 24;

  // The auto-scroller's drag-target rect. Base = proxy's bounding rect;
  // extended on the active side by the active leading/trailing pin
  // extents so the trigger fires when the proxy crosses the *unobstructed*
  // viewport border, not the bare edge. The extensions shrink so the rect
  // never outgrows the viewport, which would make the auto-scroller
  // bounce between the edges.
  //
  // The base also reaches [_autoScrollPointerReach] past the pointer on
  // both sides of the scroll axis, so a thin item (a header, an empty
  // section) starts scrolling as near the edge as a row does.
  Rect get _dragTargetRect {
    final s = session!;
    const reach = _autoScrollPointerReach;
    final v = s.scrollDirection == .vertical;
    final base = (s.proxyOrigin & s.itemSize).expandToInclude(
      Rect.fromCenter(
        center: s.dragPosition,
        width: v ? 0 : 2 * reach,
        height: v ? 2 * reach : 0,
      ),
    );
    final (r, sc) = (renderer, _scrollable);
    if (r == null || sc == null) return base;
    var (lead, trail) = (r.activeLeadingExtent, r.activeTrailingExtent);
    final sv = sc.position.axis == .vertical;
    final room =
        sc.position.viewportDimension - (sv ? base.height : base.width);
    if (lead + trail > room) {
      final scale = room <= 0 ? 0.0 : room / (lead + trail);
      lead *= scale;
      trail *= scale;
    }
    final (before, after) = axisDirectionIsReversed(r.paintAxisDirection)
        ? (trail, lead)
        : (lead, trail);
    return Rect.fromLTRB(
      base.left - (sv ? 0 : before),
      base.top - (sv ? before : 0),
      base.right + (sv ? 0 : after),
      base.bottom + (sv ? after : 0),
    );
  }

  // Recomputes [_insertIndex] (and the item to drop into) for the drag's
  // pointer, with one hit test for every layout
  // ([MzDropGeometry.insertIndex]) over the mounted items where they are
  // going ([_dropItems]). Comparing against the *target* geometry — not
  // the animating position — is what prevents oscillation mid-shift.
  void _updateInsertIndex() {
    final s = session;
    if (s == null) return;
    final reflows =
        s.twoAxis && (renderer?.sliverLayout.reflowsOnReorder ?? false);
    final items = _dropItems(s, reflows: reflows);
    if (_config case final cfg? when !s.twoAxis && cfg.allowDropInto) {
      final under = MzDropGeometry.itemUnderMiddle(
        items,
        s.dragPosition,
        s.scrollDirection,
        s.index,
      );
      final into = under != null && _acceptsDropInto(s, under) ? under : null;
      if (!identical(session, s) || _insertIndex == null) return;
      _setDropInto(into);
      if (into != null) return;
    }
    final cur = _insertIndex;
    if (!identical(session, s) || cur == null) return;
    final gap = MzDropGeometry.insertIndex(
      (
        source: s.index,
        gap: cur,
        axis: s.scrollDirection,
        reverse: s.reverse,
        proxy: s.proxyOrigin & s.itemSize,
        pointer: s.dragPosition,
        twoAxis: s.twoAxis,
      ),
      items,
      reflows: reflows && reflowShifts != null,
      refine: reflows
          ? (g) => _reflowInsertUnderPointer(s, s.dragPosition, g)
          : null,
    );
    if (identical(session, s) && gap != null) _commitInsertIndex(s, gap);
  }

  MzDropItems _dropItems(MzDragSession s, {required bool reflows}) {
    _ensureGeometryCache();
    final reflow = reflows ? reflowShifts : null;
    final items = _dropItemBuffer..clear();
    for (final item in _items.values) {
      final i = item.index;
      final nat = _cachedNaturalTopLeft[i];
      final sz = _cachedItemSize[i];
      if (nat == null || sz == null) continue;
      final shift = !s.twoAxis
          ? item.targetOffset
          : reflow == null
          ? Offset.zero
          : i == s.index
          ? reflow[i] ?? Offset.zero
          : item.targetOffset;
      items.add(
        i,
        nat.dx + shift.dx,
        nat.dy + shift.dy,
        sz.width,
        sz.height,
        accepts: _landsNext(s, i, item.widget.kind),
        pinned: item.widget.kind.pinned,
      );
    }
    return items;
  }

  // The buffer [_dropItems] fills on every pointer move.
  final MzDropItems _dropItemBuffer = MzDropItems();

  // Per-drag cache of [MzReorderConfig.canDropTo]'s answers for drops
  // into the item at an index.
  final Map<int, bool> _intoAccepted = <int, bool>{};

  // Per-drag cache of [MzReorderConfig.canDropTo]'s answers for the gap
  // at an index, asked as the gap moves there.
  final Map<int, bool> _gapAccepted = <int, bool>{};

  // Forgets the answers the drag in flight cached: the configuration or
  // the rows it asked about changed.
  void _forgetAnswers() {
    _intoAccepted.clear();
    _gapAccepted.clear();
  }

  bool _acceptsDropInto(MzDragSession s, int index) {
    if (_intoAccepted[index] case final cached?) return cached;
    final ok =
        !MzDropGeometry.sortedContains(s.dragSet, index) &&
        withinRange(s.range, index) &&
        _config != null &&
        acceptsDrop(_config, () => _dropOf(s, index + 1, into: index));
    if (identical(session, s)) _intoAccepted[index] = ok;
    return ok;
  }

  // Whether the drag may land in the gap [gap] ([MzReorderConfig.canDropTo],
  // asked once per gap per drag). The source's own place (no move, the
  // dragged section's own gaps included) is always fine.
  bool _acceptsGap(MzDragSession s, int gap) {
    if (s.staysAt(gap)) return true;
    if (_gapAccepted[gap] case final cached?) return cached;
    final ok = acceptsDrop(_config, () => _dropOf(s, gap));
    if (identical(session, s)) _gapAccepted[gap] = ok;
    return ok;
  }

  // Item the drag would drop into; null when dropping between items.
  int? _intoIndex;

  // Dwell timer for spring-loaded [MzReorderConfig.onDropIntoHover].
  Timer? _dropIntoHoverTimer;
  int? _dropIntoHoverFiredFor;

  void _cancelDropIntoHoverTimer() {
    _dropIntoHoverTimer?.cancel();
    _dropIntoHoverTimer = null;
  }

  void _scheduleDropIntoHoverTimer(int targetIndex) {
    _cancelDropIntoHoverTimer();
    if (_config?.onDropIntoHover == null ||
        session == null ||
        session!.returning ||
        _dropIntoHoverFiredFor == targetIndex) {
      return;
    }
    _dropIntoHoverTimer = Timer(_config!.motion.dropIntoHoverDuration, () {
      _dropIntoHoverTimer = null;
      final s = session;
      if (_disposed || s == null || s.returning || _intoIndex != targetIndex) {
        return;
      }
      if (_itemsChangedSince(s)) {
        cancelReorder();
        return;
      }
      _dropIntoHoverFiredFor = targetIndex;
      _config?.onDropIntoHover?.call(targetIndex);
    });
  }

  void _setDropInto(int? index, {bool notify = true}) {
    if (index == _intoIndex) return;
    _intoIndex = index;
    if (index == null) {
      _cancelDropIntoHoverTimer();
      _dropIntoHoverFiredFor = null;
    } else {
      _scheduleDropIntoHoverTimer(index);
    }
    _refreshIndicatorTarget();
    if (notify && session != null && !session!.returning) {
      _targetChanged(session!);
    }
  }

  // Where the dragged item previews for each gap tried so far, relative
  // to its natural place, so a pointer moving about one tile lays out no
  // preview again. Kept while the layout is: cleared with the geometry
  // cache (items mounting or unmounting, and measuring) and for new data
  // or a new layout.
  final Map<int, Offset> _reflowCandidates = <int, Offset>{};
  MzSliverChildDelegate? _reflowCandidatesData;
  MzSliverLayout? _reflowCandidatesLayout;

  // In a reflowing layout (masonry) the gap before a hovered tile can
  // place the dragged tile in another column, because the flow fills the
  // shortest column. Of the gaps of the mounted items, the drop targets
  // a [SliverReorderableList] looks among, picks the one nearest
  // [fallback] whose preview puts the dragged tile under [pointer]
  // (tried outward from [fallback], the nearer gap before the later one);
  // failing that, the one that puts it nearest the pointer in the
  // pointer's column; failing that, [fallback].
  int _reflowInsertUnderPointer(MzDragSession s, Offset pointer, int fallback) {
    final r = renderer;
    final from = s.index;
    final natural = _naturalTopLeftOf(from);
    final size = _cachedItemSize[from];
    if (r == null || natural == null || size == null) return fallback;
    if (!identical(_reflowCandidatesData, r.data) ||
        !identical(_reflowCandidatesLayout, r.sliverLayout)) {
      _reflowCandidates.clear();
      _reflowCandidatesData = r.data;
      _reflowCandidatesLayout = r.sliverLayout;
    }
    var (first, last) = (fallback, fallback);
    for (final index in _cachedItemSize.keys) {
      if (index < first) first = index;
      if (index + 1 > last) last = index + 1;
    }
    last = math.min(r.itemCount, last);
    int? best;
    var bestDist = double.infinity;
    final vertical = s.scrollDirection == Axis.vertical;
    for (var d = 0; fallback - d >= first || fallback + d <= last; d++) {
      for (final ins in [fallback - d, if (d > 0) fallback + d]) {
        if (ins < first || ins > last) continue;
        if (ins != from && ins != from + 1) {
          final t = ins > from ? ins - 1 : ins;
          final k = _items[t]?.widget.kind;
          if (k == null || !_landsNext(s, t, k) || !_acceptsGap(s, ins)) {
            if (!identical(session, s)) return fallback;
            continue;
          }
          if (!identical(session, s)) return fallback;
        }
        final shift =
            _reflowCandidates[ins] ??
            paint?.reflowShifts(from, ins, const <int>[])?[from];
        if (shift == null) return fallback;
        _reflowCandidates[ins] = shift;
        final rect = (natural + shift) & size;
        if (rect.contains(pointer)) return ins;
        final (c, cMin, cMax, m, mMin, mMax) = vertical
            ? (
                pointer.dx,
                rect.left,
                rect.right,
                pointer.dy,
                rect.top,
                rect.bottom,
              )
            : (
                pointer.dy,
                rect.top,
                rect.bottom,
                pointer.dx,
                rect.left,
                rect.right,
              );
        if (c < cMin || c >= cMax) continue;
        final dist = m < mMin ? mMin - m : m - mMax;
        if (dist < bestDist || (dist == bestDist && ins < best!)) {
          (bestDist, best) = (dist, ins);
        }
      }
    }
    return best ?? fallback;
  }

  // Shared tail of `_updateInsertIndex*`: snapshot every item's current
  // visual offset as its new `startOffset`, push the new targets, restart
  // the shared animation.
  //
  // The snapshot pre-pass is load-bearing: `_setTargetOffset` early-
  // returns when target is unchanged. In grid mode most displaced cells
  // keep the same target across consecutive shifts — without the snapshot
  // they'd snap back to zero on every restart.
  void _commitInsertIndex(
    MzDragSession session,
    int candidate, {
    bool notify = true,
  }) {
    final newInsertIndex = _sectionBoundaryGap(session, candidate);
    if (newInsertIndex == null || newInsertIndex == _insertIndex) return;
    // A rejected landing place keeps the last accepted one.
    if (!session.returning && !_acceptsGap(session, newInsertIndex)) return;
    if (!identical(this.session, session)) return;
    _insertIndex = newInsertIndex;
    if (session.twoAxis) _updateReflowShifts(session, newInsertIndex);
    _shiftForGap(session, newInsertIndex);
    _refreshIndicatorTarget();
    if (notify && !session.returning && identical(this.session, session)) {
      _targetChanged(session);
    }
  }

  // Animates every mounted item, the source included, to its place for
  // the gap [insert].
  void _shiftForGap(MzDragSession session, int insert) {
    for (final item in _items.values) {
      item
        ..snapshotStartOffset()
        ..updateForGap(session, insert, animate: true);
    }
    _restartDisplacementAnimation();
  }

  // Whether [session]'s item may land next to the item at [index] of
  // [kind] by the list's own rules (the app's are
  // [MzReorderConfig.canDropTo]'s, asked per gap): not the source or a
  // dragged section's own item, the source's pinned state, and inside the
  // drag's [MzReorderConfig.rangeOf]. O(1), so asked per pointer event.
  bool _landsNext(MzDragSession session, int index, MzSliverItemKind kind) {
    if (index == session.index) return false;
    // A dragged section's own items are not places to drop it.
    if (session.sectionEnd case final end?
        when index > session.index && index < end) {
      return false;
    }
    return session.sourcePinned == kind.pinned &&
        withinRange(session.range, index);
  }

  // Where a dragged header may open its gap. A section a header moves
  // lands only at a section boundary: before a header at its depth or
  // shallower, before the footer of an enclosing section, or at the end,
  // where its screen-reader moves go ([sectionMoveTargets]). A gap
  // between a header and its first row would take that section's rows,
  // so it moves forward to the next boundary. Null when there is none.
  //
  // A header dragged alone keeps the same rule unless the app judges the
  // place itself ([MzReorderConfig.canDropTo]).
  int? _sectionBoundaryGap(MzDragSession session, int insert) {
    final (config, r) = (_config, renderer);
    if (r != null) _ensureRead(r, session.index);
    return MzDropGeometry.sectionBoundaryGap(
      r?.index,
      session.index,
      insert,
      sectionEnd: session.sectionEnd,
      strict:
          config != null &&
          (session.sectionEnd != null || config.canDropTo == null),
      delegate: r?.data,
    );
  }

  int? _lastSectionIndex;

  // Points the drop indicator at [currentTarget] (the paint repaints only
  // when it moves).
  void _refreshIndicatorTarget() {
    _refreshDropSection();
    final target = currentTarget;
    paint?.setDropTarget(target?.targetIndex, target?.edge ?? MzDropEdge.after);
  }

  // Points the renderer's section highlight
  // ([MzReorderConfig.sectionDropIndicator]) at the section the drag
  // would land in.
  void _refreshDropSection() {
    final paint = this.paint;
    if (paint == null) return;
    final indicatorOf = _config?.sectionDropIndicator;
    if (indicatorOf == null) {
      if (_lastSectionIndex != null) {
        _lastSectionIndex = null;
        paint.setDropSection(null, null);
      }
      return;
    }
    final target = currentDrop?.sectionIndex;
    if (target == _lastSectionIndex) return;
    _lastSectionIndex = target;
    final ind = target == null
        ? null
        : indicatorOf(paint.sliver.sectionInfoOf(target));
    if (identical(this.paint, paint)) paint.setDropSection(target, ind);
  }

  // Resolves the drop indicator. Consumer-supplied wins; default falls
  // back to layout-appropriate, but only when the displacement effect
  // is OFF (cells shifting is already the cue when on).
  MzDropIndicator? _resolveDropIndicator(MzReorderConfig cfg, bool twoAxis) =>
      cfg.dropIndicator ??
      (cfg.motion.displaceDuringDrag
          ? null
          : twoAxis
          ? const MzHighlightDropIndicator()
          : const MzLineDropIndicator());

  // ---- End / cleanup ----

  /// The pointer of [session] let go.
  void onSessionEnd(MzDragSession s) {
    if (s.disposed || !identical(session, s)) return;
    if (_itemsChangedSince(s)) return cancelReorder();
    _stopFollowingPointer(s);
    final (into, ins) = (_intoIndex, _insertIndex);
    s
      ..pendingDrop = into != null
          ? _dropOf(s, into + 1, into: into)
          : ins != null && !s.staysAt(ins)
          ? _dropOf(s, ins)
          : null
      ..finalDropPosition = into != null
          ? _landingOf(into) ?? s.proxyOrigin
          : _computeFinalDropPosition(s, ins);
    _slideProxy(s);
  }

  // Where item [index] is going: its natural place plus its displacement
  // target, so a drop slides to where it ends, not where it is mid-shift.
  Offset? _landingOf(int index) => switch (_naturalTopLeftOf(index)) {
    final natural? => natural + (_items[index]?.targetOffset ?? .zero),
    null => null,
  };

  // Drop-slide destination. The item that displaced *out of* the spot
  // the source will occupy is the natural cell the proxy lands at.
  Offset _computeFinalDropPosition(MzDragSession s, int? insert) {
    final from = s.index;
    Offset? unpinned(int i) =>
        paint?.unpinnedGlobalTopLeftForItem(i) ?? _naturalTopLeftOf(i);
    if (s.sectionEnd case final end?
        when insert != null && insert > from && insert <= end) {
      return _landingOf(from) ?? s.proxyOrigin;
    }
    if (reflowShifts?[from] case final shift?) {
      if (unpinned(from) case final nat?) return nat + shift;
    }
    if (insert == null || s.staysAt(insert)) {
      return _landingOf(from) ?? s.proxyOrigin;
    }
    final dropAt = insert > from ? insert - 1 : insert;
    if (!s.twoAxis) {
      final end = s.sectionEnd ?? from + 1;
      if (paint case final p? when insert < from || insert >= end) {
        if (p.unpinnedGlobalTopLeftForItem(from) case final fromNat?) {
          return fromNat +
              mainAxisShift(s, _gapMainDelta(p, from, end, insert));
        }
      }
      final dropNat = unpinned(dropAt);
      if (dropNat == null) return s.proxyOrigin;
      if (_cachedItemSize[dropAt] case final sz?
          when s.reverse ? insert < from : insert > from) {
        final ext = s.scrollDirection == .vertical ? sz.height : sz.width;
        return dropNat +
            mzAxisOffset(s.scrollDirection, ext - s.itemMainExtent);
      }
      return dropNat;
    }
    return unpinned(dropAt) ?? s.proxyOrigin;
  }

  // Whether the rows of [session] are gone: the host shows an index its
  // rows could not be followed into ([_onIndexReplaced]), so its indices
  // would move other rows. Same-count mutations don't reach
  // `didUpdateWidget`'s check.
  bool _itemsChangedSince(MzDragSession session) =>
      renderer != null && !identical(renderer!.index, session.shownIndex);

  // Follows the drag in flight into the index that replaced [previous]
  // on its host (B1): the picked row, the rows it moves, the gap and a
  // drop sliding home, each found by its identity
  // ([RenderMzSliver.indexOfRowFrom]: the edit chain, else the key
  // the row built with, which [previousKeyAt] reads by [previous]'s
  // indices). Called as the renderer takes the new index, so the drag
  // lays out with its rows.
  //
  // When the picked row, a row it moves or every row next to a sliding
  // drop's gap cannot be found, the drag ends: at once as configured
  // (no [MzReorderConfig.onReorderEnd]) when the row count changed, its
  // indices then naming no row of the new index; else it keeps the old
  // index, and the next pointer event or the drop cancels it
  // ([_itemsChangedSince]).
  void _onIndexReplaced(
    MzSliverIndex? previous,
    Key? Function(int) previousKeyAt,
  ) {
    final (s, r) = (session, renderer);
    if (s == null || r == null || !identical(previous, s.shownIndex)) return;
    final index = r.index;
    if (previous != null) {
      int? row(int i, [Key? key]) =>
          r.indexOfRowFrom(previous, i, key ?? previousKeyAt(i));
      if (_followRows(s, r, previous, index, row, previousKeyAt)) return;
    }
    // Rows that cannot be followed. Indices past a changed row count name
    // no row: the drag ends at once, as for a new configuration.
    if (previous?.itemCount != index.itemCount) endDragForConfiguration();
  }

  // Moves [session] from [previous] to [index], with [row] the row of
  // [previous] at an index found in [index]: the picked row, its drag set
  // ([_followDragSet]), the gap and a sliding drop ([_followGap]). False,
  // changing nothing, when one of them is gone.
  bool _followRows(
    MzDragSession s,
    RenderMzSliver r,
    MzSliverIndex previous,
    MzSliverIndex index,
    _MzRowIn row,
    Key? Function(int) previousKeyAt,
  ) {
    final from = row(s.index, s.sourceKey);
    if (from == null) return false;
    final moved = _followDragSet(s, r, from, row, previousKeyAt);
    if (moved == null) return false;
    // Read [from] before capturing [cur]: `readItems` replaces `r.index` and
    // fires `_onIndexReplaced` reentrantly while `s.shownIndex` is still
    // [previous], so capturing [cur] beforehand would leave `s.shownIndex`
    // stale and falsely cancel the drag on the next update.
    _ensureRead(r, from);
    final cur = r.index;
    final (oldIndex, oldSet) = (s.index, s.dragSet);
    int? gapOf(int gap) =>
        _followGap(previous, cur, row, oldSet, oldIndex, gap);
    int? pendingGap;
    int? pendingInto;
    if (s.pendingDrop case final pending?) {
      if (pending.intoIndex case final into?) {
        if ((pendingInto = row(into)) == null ||
            MzDropGeometry.sortedContains(moved.set, pendingInto!)) {
          return false;
        }
        pendingGap = pendingInto + 1;
      } else if ((pendingGap = gapOf(pending.insertIndex)) == null) {
        return false;
      }
    }
    if (_dropIntoHoverFiredFor case final f?) _dropIntoHoverFiredFor = row(f);
    if (_intoIndex case final into?) {
      final movedInto = row(into);
      if (movedInto != into) {
        final wasPending = _dropIntoHoverTimer != null;
        _cancelDropIntoHoverTimer();
        _intoIndex = movedInto;
        if (wasPending && movedInto != null) {
          _scheduleDropIntoHoverTimer(movedInto);
        }
      }
    }
    final (:set, :sectionEnd, :keys) = moved;
    final newKind = r.kindOf(from);
    s
      ..index = from
      ..sourceKind = newKind
      ..sourcePinned = newKind.pinned
      ..range = _config?.rangeOf?.call(from)
      ..shownIndex = cur
      ..sectionEnd = sectionEnd
      ..dragSet = set
      ..proxyDirty = true;
    if (keys != null) s.dragSetKeys = keys;
    if (_intoIndex case final into?
        when MzDropGeometry.sortedContains(set, into) ||
            !withinRange(s.range, into)) {
      _cancelDropIntoHoverTimer();
      _intoIndex = null;
    }
    if (_insertIndex case final ins?) {
      final mapped = gapOf(ins) ?? from;
      final t = mapped > from ? mapped - 1 : mapped;
      _insertIndex = s.staysAt(mapped) || withinRange(s.range, t)
          ? mapped
          : from;
    }
    if (pendingGap != null) {
      s.pendingDrop = _buildDrop(r, from, set, pendingGap, into: pendingInto);
    }
    paint
      ?..followDragItems(from, set)
      ..endPreview();
    reflowShifts = null;
    _needsReflowResync = true;
    r.requestLayoutSync();
    _invalidateGeometryCache();
    _forgetAnswers();
    _lastSectionIndex = null;
    _refreshIndicatorTarget();
    _notifyHandles();
    return true;
  }

  ({List<int> set, int? sectionEnd, List<Key?>? keys})? _followDragSet(
    MzDragSession s,
    RenderMzSliver r,
    int from,
    _MzRowIn row,
    Key? Function(int) previousKeyAt,
  ) {
    final oldSet = s.dragSet;
    if (s.sectionEnd != null) {
      _ensureRead(r, from);
      if (!r.kindOf(from).isHeader) return null;
      final end = sectionEndOf(r, from);
      return (set: MzIndexRange(from, end - from), sectionEnd: end, keys: null);
    }
    final keys = s.dragSetKeys;
    if (keys == null) {
      return (
        set: List<int>.unmodifiable([from]),
        sectionEnd: null,
        keys: null,
      );
    }
    if (keys case [final a, final b] when oldSet is MzIndexRange) {
      final ka = a ?? previousKeyAt(oldSet.first);
      final kb = b ?? previousKeyAt(oldSet.last);
      final (first, last) = (row(oldSet.first, ka), row(oldSet.last, kb));
      if (first == null ||
          last == null ||
          last != first + oldSet.length - 1 ||
          from < first ||
          from > last) {
        return null;
      }
      return (
        set: MzIndexRange(first, oldSet.length),
        sectionEnd: null,
        keys: [ka, kb],
      );
    }
    final found = <(int, Key?)>[];
    for (var k = 0; k < oldSet.length; k++) {
      final key = keys[k] ?? previousKeyAt(oldSet[k]);
      final j = row(oldSet[k], key);
      if (j == null) return null;
      found.add((j, key));
    }
    found.sort((a, b) => a.$1.compareTo(b.$1));
    return (
      set: List<int>.unmodifiable([for (final (j, _) in found) j]),
      sectionEnd: null,
      keys: [for (final (_, key) in found) key],
    );
  }

  static int? _followGap(
    MzSliverIndex previous,
    MzSliverIndex index,
    _MzRowIn row,
    List<int> oldSet,
    int picked,
    int gap,
  ) {
    final oldCount = previous.itemCount;
    final before = MzDropGeometry.skipRun(oldSet, gap - 1, -1);
    final after = math.min(MzDropGeometry.skipRun(oldSet, gap, 1), oldCount);
    int? byBefore() {
      if (before < 0) return 0;
      final j = row(before);
      return j == null ? null : j + 1;
    }

    int? byAfter() => after >= oldCount ? index.itemCount : row(after);
    return gap <= picked ? byAfter() ?? byBefore() : byBefore() ?? byAfter();
  }

  // Ends the drag and reports [drop] (null: nothing moved); [cancelled]
  // a drag that Escape sent home.
  void _completeDrop(int from, MzReorderDrop? drop, {bool cancelled = false}) {
    // The data may have changed during the drop slide.
    final stale = session != null && _itemsChangedSince(session!);
    final committed = stale || (drop?.isNoOp ?? true) ? null : drop;
    final failed = committed == null && (cancelled || stale);
    final cfg = _config;
    _cleanupDrag();
    reportReorderEnd(cfg, from, committed, cancelled: failed);
    if (_disposed) return;
    // A drop back on its own place is still a drop: it lands where it was.
    _announcer.announce(
      failed ? .cancel : .drop,
      from,
      failed
          ? null
          : committed == null
          ? from
          : committed.intoIndex ?? MzDropGeometry.pickedDestination(committed),
    );
  }

  // Brings [scrollable] back in range once a drag lets go of it: an
  // auto-scroll step that rows went away under (collapsed or removed
  // during the drag) stops overscrolled once it moves on, as a
  // [ScrollPosition.animateTo] does, and an idle position would stay
  // there, the list showing nothing until the user scrolls. [stepping]
  // tells whether the drag's auto-scroll was running. Without it, a
  // position that is scrolling is left alone: another finger's scroll or
  // a ballistic return, which ends in range by itself.
  //
  // A drag the list's configuration ends ([configured]) ends in a build or
  // as the tree finalizes, where no scroll may start. An idle position
  // goes back in range by itself there, with the layout that gives the
  // list its new extent ([ScrollActivity.applyNewDimensions] goes
  // ballistic), but the step in flight ([DrivenScrollActivity]) ignores
  // new dimensions: the position goes back as that step ends, in the
  // animation tick that ends it, whenever it ends.
  static void _settleScroll(
    ScrollableState scrollable, {
    required bool stepping,
    required bool configured,
  }) {
    if (!scrollable.mounted) return;
    final position = scrollable.position;
    void settle() {
      if (position.hasContentDimensions &&
          position.outOfRange &&
          (stepping || !position.isScrollingNotifier.value)) {
        // Stops a step in flight, which would stop there, and goes
        // ballistic, back in range.
        position.jumpTo(position.pixels);
      }
    }

    if (!configured) return settle();
    if (!stepping || !position.isScrollingNotifier.value) return;
    final scrolling = position.isScrollingNotifier;
    void stepEnded() {
      if (scrolling.value) return;
      scrolling.removeListener(stepEnded);
      if (scrollable.mounted) settle();
    }

    scrolling.addListener(stepEnded);
  }

  /// Handles cancellation of [session]'s drag gesture.
  void onSessionCancel(MzDragSession session) {
    if (!session.disposed && identical(this.session, session)) {
      cancelReorder();
    }
  }

  // Ends the drag in flight. [configured]: the host list's configuration
  // ended it ([endDragForConfiguration]); nothing is told.
  void _cleanupDrag({bool configured = false}) {
    _announcer.dragEnded();
    final (s, r, p) = (session!, renderer, paint);
    reflowShifts = _lastSectionIndex = null;
    HardwareKeyboard.instance.removeHandler(_onKeyDuringDrag);
    final inLayout = configured || (r?.attached ?? false);
    for (final item in _items.values) {
      if (!inLayout) {
        item.dragging = false;
      } else if (item.endDragQuietly()) {
        _itemsToRefresh.add(item);
      }
      item.resetGap();
    }
    if (_itemsToRefresh.isNotEmpty) r?.refreshItemWiringInLayout();
    p
      ?..setItemSourceMode(s.index, null, 1)
      ..setCompanionItems(const [], 1)
      ..endPreview()
      ..setDropIndicator(null)
      ..setDropSection(null, null)
      ..setDropTarget(null, .after);
    if (r != null) {
      if (r.onRendererDetached == endDragForConfiguration) {
        r.onRendererDetached = null;
      }
      if (r.onIndexReplaced == _onIndexReplaced) r.onIndexReplaced = null;
      if (r.onLayoutChanged == _onLayoutChanged) r.onLayoutChanged = null;
    }
    final stepping = _stopAutoScroll();
    if (_scrollable case final sc?) {
      _settleScroll(sc, stepping: stepping, configured: configured);
    }
    _autoScroller = _scrollable = renderer = dragBoundary = overlayBox = null;
    _dropPickup();
    s.dispose();
    session = _sessionLayout = _sessionCrossExtent = _sessionCrossDirection =
        _sessionPaintAxis = _pendingConfigOld = null;
    _hasPendingConfig = false;
    _insertIndex = _intoIndex = _dropIntoHoverFiredFor = null;
    _proxyGeneration++;
    if (!configured) {
      proxyPortalHost?.sync(show: false);
    } else if (r != null && r.attached) {
      r.refreshItemWiringInLayout();
    }
    _invalidateGeometryCache();
    _cancelDropIntoHoverTimer();
    _forgetAnswers();
    _notifyHandles();
  }

  /// Ends the engine with its list: the list was disposed, or lost its
  /// [MzSliver.reorder] (its rows mount again without reorder wrappers).
  ///
  /// Ends any drag as configured state and tells nothing.
  void dispose() {
    _disposed = true;
    detach();
    _handleListeners.clear();
    _items.clear();
  }
}

// The row of the previous index at [i] (with [key] when the caller holds
// it) in the index that replaced it; null when it is gone.
typedef _MzRowIn = int? Function(int i, [Key? key]);

/// Returns whether [config] lets the item at [index] be picked up: inside a
/// [MzReorderConfig.rangeOf] of two items or more, and accepted by
/// [MzReorderConfig.canDrag] (by default, unpinned items and headers can be
/// picked up while pinned footers cannot).
@internal
bool canPickUp(MzReorderConfig config, int index, {MzSliverItemKind? kind}) =>
    switch (config.rangeOf?.call(index)) {
      (final start, final end) when end - start < 2 => false,
      _ => switch (config.canDrag) {
        final canDrag? => canDrag(index),
        null => !(kind != null && kind.isFooter && kind.pinned),
      },
    };

/// Returns whether the item at [index] lies inside [range], a
/// [MzReorderConfig.rangeOf] answer (null: the whole list).
@internal
bool withinRange((int, int)? range, int index) =>
    range == null || (index >= range.$1 && index < range.$2);

/// Returns whether [config]'s [MzReorderConfig.canDropTo] accepts the drop
/// [drop] makes (built only when asked).
@internal
bool acceptsDrop(MzReorderConfig? config, MzReorderDrop Function() drop) =>
    config?.canDropTo?.call(drop()) ?? true;

/// Reports the end of the move of the item at [from] to [config]: the
/// committed [drop] (null when nothing moved) through
/// [MzReorderConfig.onReorder], then the end through
/// [MzReorderConfig.onReorderEnd].
@internal
void reportReorderEnd(
  MzReorderConfig? config,
  int from,
  MzReorderDrop? drop, {
  required bool cancelled,
}) {
  try {
    if (drop != null) config?.onReorder?.call(drop);
  } finally {
    config?.onReorderEnd?.call(
      MzReorderEnd(fromIndex: from, drop: drop, cancelled: cancelled),
    );
  }
}

// Announces reorder pickup, debounced move targets, drops and cancels via
// [MzReorderConfig.semanticAnnouncementBuilder]. Silent without assistive
// technology or without a builder.
final class _ReorderAnnouncer {
  _ReorderAnnouncer(this._engine);

  final MzReorderEngine _engine;
  static const Duration _moveDelay = Duration(milliseconds: 500);

  Timer? _move;
  int? _announcedDestination;

  void announce(MzReorderSemanticEvent event, int source, int? destination) {
    final builder = _engine._config?.semanticAnnouncementBuilder;
    if (builder == null || !SemanticsBinding.instance.semanticsEnabled) return;
    final message = builder(event, source, destination);
    final context = message == null || message.isEmpty
        ? null
        : _engine._resolveAnnounceContext(source);
    if (context == null) return;
    SemanticsService.sendAnnouncement(
      View.of(context),
      message!,
      Directionality.maybeOf(context) ?? .ltr,
    );
  }

  void pickedUp(int source) =>
      announce(.pickup, _announcedDestination = source, null);

  void targetChanged((int, int)? Function() target) {
    _move?.cancel();
    _move = null;
    if (_engine._config?.semanticAnnouncementBuilder == null ||
        !SemanticsBinding.instance.semanticsEnabled) {
      return;
    }
    _move = Timer(_moveDelay, () {
      _move = null;
      if (target() case (
        final src,
        final to,
      ) when to != _announcedDestination) {
        announce(.move, src, _announcedDestination = to);
      }
    });
  }

  void dragEnded() {
    _move?.cancel();
    _move = _announcedDestination = null;
  }
}

/// A move of one item without a pointer ([MzReorderableItemState.move]).
@internal
enum MzReorderMove { previous, next, start, end }

/// Alt+Arrow / Alt+Home / Alt+End reorder key handler for one list's `Focus`.
@internal
KeyEventResult mzReorderKey(MzReorderEngine? engine, KeyEvent event) {
  final kb = HardwareKeyboard.instance;
  final focused = FocusManager.instance.primaryFocus?.context;
  if (engine == null ||
      focused == null ||
      (event is! KeyDownEvent && event is! KeyRepeatEvent) ||
      !kb.isAltPressed ||
      kb.isControlPressed ||
      kb.isMetaPressed ||
      kb.isShiftPressed ||
      focused.findAncestorWidgetOfExactType<EditableText>() != null) {
    return .ignored;
  }
  final item = MzReorderableItemState.maybeOf(focused);
  if (item == null || !identical(item.engine, engine)) return .ignored;
  final move = _reorderMoveOf(
    event.logicalKey,
    item.engine.hostRenderer?.paintAxisDirection ??
        Scrollable.maybeOf(item.context)?.axisDirection,
  );
  return move != null && item.move(move) ? .handled : .ignored;
}

MzReorderMove? _reorderMoveOf(LogicalKeyboardKey key, AxisDirection? axis) {
  if (key == .home) return .start;
  if (key == .end) return .end;
  final dir = switch (key) {
    .arrowUp => AxisDirection.up,
    .arrowDown => AxisDirection.down,
    .arrowLeft => AxisDirection.left,
    .arrowRight => AxisDirection.right,
    _ => null,
  };
  return dir == null || axis == null
      ? null
      : dir == axis
      ? .next
      : dir == flipAxisDirection(axis)
      ? .previous
      : null;
}
