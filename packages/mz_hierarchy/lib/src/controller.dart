/// Camera controller for [MzHierarchyView]: pan, focal-point zoom, smooth
/// damped wheel/pinch zoom, logarithmically interpolated viewport transitions,
/// and coordinate conversion.
///
/// @docImport 'hierarchy_view.dart';
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'package:mz_hierarchy/src/layout_engine.dart';

/// Controls the 2D pan offset and zoom scale of an [MzHierarchyView].
///
/// World coordinates map to viewport coordinates via:
/// `viewportPoint = worldPoint * zoomScale + panOffset`.
///
/// Pan and zoom mutations notify the attached viewport render object directly
/// so interactive gestures run with zero widget-tree `setState` calls.
class MzHierarchyController extends ChangeNotifier {
  /// Creates an [MzHierarchyController] with an optional initial [panOffset]
  /// and [zoomScale].
  MzHierarchyController({
    Offset panOffset = Offset.zero,
    double zoomScale = 1.0,
  }) : assert(
         panOffset.dx.isFinite && panOffset.dy.isFinite,
         'panOffset must be finite',
       ),
       assert(zoomScale.isFinite && zoomScale > 0, 'zoomScale must be > 0'),
       _panOffset = panOffset,
       _zoomScale = zoomScale,
       _hasExplicitTransform = panOffset != Offset.zero || zoomScale != 1;

  // Exponential damping time constant (seconds) for smooth wheel / trackpad
  // pinch zoom (~42 ms half-life feels crisp and settles at 120 Hz).
  static const double _kSmoothZoomTauSeconds = 0.042;
  // Immediate fraction of the log-scale delta applied synchronously on wheel /
  // pinch input for zero perceived latency.
  static const double _kImmediateSmoothFraction = 0.30;
  // Minimum log-scale distance before snapping cleanly to target.
  static const double _kZoomSnapLogEpsilon = 0.0005;
  // Brief settle window after the last wheel/trackpad pan event before
  // swapping back from GPU snapshot to live widget mounting.
  static const int _kSettleMicros = 80000;

  // Absolute positive zoom floor when fitToScreen zooms below minScale.
  static const double _kFitScaleHardFloor = 0.001;

  Offset _panOffset;
  double _zoomScale;
  bool _hasExplicitTransform;
  double _minScale = 0.1;
  double _maxScale = 2.5;
  double? _fitScaleFloor;
  double _lodThreshold = 0.30;
  EdgeInsets _contentPadding = const EdgeInsets.all(48);

  final List<_AttachedView> _attachments = <_AttachedView>[];
  bool _disposed = false;

  // Timed animation state (logarithmic scale + world-center interpolation).
  bool _isTimedAnim = false;
  Completer<void>? _animCompleter;
  Offset _animStartWorldCenter = Offset.zero;
  Offset _animTargetWorldCenter = Offset.zero;
  Offset _animTargetPan = Offset.zero;
  late _CameraDestination _animDestination;
  Duration _animElapsed = Duration.zero;
  double _animStartScale = 1;
  double _animTargetScale = 1;
  double _animLogScaleDelta = 0;
  Duration _animDuration = Duration.zero;
  Curve _animCurve = Curves.easeOutCubic;

  // Smooth damped wheel / trackpad zoom state.
  bool _isSmoothZoom = false;
  double _smoothTargetScale = 1;
  Offset _smoothFocalViewport = Offset.zero;
  Duration _lastSmoothElapsed = Duration.zero;

  bool _needsPacedSettle = false;

  // True while an interactive pan/pinch pointer gesture is actively dragging,
  // and whether scale has changed during that gesture.
  bool _isGestureActive = false;
  bool _isGestureScaling = false;

  // True while the end of a movement is left to a later frame ([_settleLater]).
  bool _isSettling = false;
  Duration _settleStart = Duration.zero;
  bool _settleRestarted = false;

  /// Current viewport translation of the world origin in logical pixels.
  Offset get panOffset => _panOffset;

  /// Current uniform scale factor (`1.0` = 100%).
  double get zoomScale => _zoomScale;

  /// Target zoom scale of an active animation or smooth wheel zoom, or
  /// [zoomScale] when idle.
  ///
  /// Useful for compounding rapid toolbar/keyboard zoom presses cleanly:
  /// `controller.zoomTo(controller.targetZoomScale * 1.25)`.
  double get targetZoomScale {
    if (_isSmoothZoom) return _smoothTargetScale;
    if (_isTimedAnim) return _animTargetScale;
    return _zoomScale;
  }

  /// Whether a camera animation or smooth damped zoom is currently running.
  bool get isAnimating => _isTimedAnim || _isSmoothZoom;

  /// Whether any zoom/camera motion (animated, smooth wheel, or active pinch)
  /// is currently in progress.
  bool get isZooming => _isTimedAnim || _isSmoothZoom || _isGestureScaling;

  /// Whether progressive post-animation widget mount draining is active.
  bool get isDrainingMounts =>
      _hasPendingMounts && !isAnimating && !_isSettling;

  /// Whether the next settle layout pass should pace widget mounts across
  /// frames (set whenever an interactive drag, scroll, or zoom ends).
  bool get needsPacedSettle => _needsPacedSettle;

  /// Clears [needsPacedSettle] once the viewport finishes mounting its settle
  /// batch.
  void clearPacedSettle() {
    _needsPacedSettle = false;
  }

  /// Whether an interactive pan/pinch gesture, wheel pan, or camera animation
  /// is currently active.
  bool get isInteracting =>
      _isGestureActive || _isTimedAnim || _isSmoothZoom || _isSettling;

  /// Marks whether a pointer drag or pinch gesture is currently active.
  ///
  /// Internal package entrypoint used by [MzHierarchyView], which leaves
  /// [notify] off during a build: the listeners then hear of the end from a
  /// later frame.
  void setGestureActive({required bool active, bool notify = true}) {
    if (_disposed || _isGestureActive == active) return;
    _isGestureActive = active;
    if (!active) {
      _isGestureScaling = false;
      _needsPacedSettle = true;
      if (notify) {
        notifyListeners();
      } else {
        _settleLater();
      }
    }
  }

  /// Runs [change] and tells the listeners, once, when it moved the camera or
  /// ended a movement: what waits for the end has no other sign of it.
  void _moveCamera(VoidCallback change) {
    final (pan, scale) = (_panOffset, _zoomScale);
    final (wasMoving, wasZooming) = (isInteracting, isZooming);
    change();
    if (_panOffset != pan ||
        _zoomScale != scale ||
        wasMoving && !isInteracting ||
        wasZooming && !isZooming) {
      notifyListeners();
    }
  }

  /// Leaves the end of a movement to a later frame, for input that does not
  /// say when it ends (a wheel) and for an end that comes while the listeners
  /// cannot be told (the tree is being built or taken down).
  void _settleLater() {
    if (_vsync == null) return;
    _isSettling = true;
    _settleRestarted = true;
    _ensureTickerRunning(resetElapsed: false);
  }

  // The view attached first drives the camera: its ticker animates it, and its
  // layout is the world that pan and zoom refer to.
  _AttachedView? get _view => _attachments.firstOrNull;
  TickerProvider? get _vsync => _view?.vsync;
  Ticker? get _ticker => _view?.ticker;
  MzHierarchyLayoutResult? get _layout => _view?.layout;

  bool get _hasPendingMounts => _attachments.any((a) => a.hasPendingMounts);

  double get _effectiveMinScale {
    final floor = _fitScaleFloor;
    if (floor != null && floor < _minScale) return floor;
    return _minScale;
  }

  /// Minimum allowed zoom scale configured on the attached view.
  double get minScale => _minScale;

  /// Maximum allowed zoom scale configured on the attached view.
  double get maxScale => _maxScale;

  /// Whether this controller is currently attached to an [MzHierarchyView].
  bool get isAttached => _vsync != null;

  /// Whether an explicit initial or programmatic transform has been applied.
  bool get hasExplicitTransform => _hasExplicitTransform;

  /// Last laid-out viewport size, or [Size.zero] before layout.
  Size get viewportSize => _view?.viewportSize ?? Size.zero;

  /// Number of node card widgets currently mounted in the viewport.
  int get mountedNodeCount => _view?.mountedNodeCount ?? 0;

  /// Whether low-zoom LOD canvas rendering is currently active.
  bool get isLodActive => _lodThreshold > 0 && _zoomScale < _lodThreshold;

  /// Tight world-space bounding rectangle of the visible hierarchy, or
  /// [Rect.zero] when empty or detached.
  Rect get contentBounds {
    final layout = _layout;
    if (layout == null || layout.isEmpty) return Rect.zero;
    final b = layout.bounds;
    return Rect.fromLTRB(b.minX, b.minY, b.maxX, b.maxY);
  }

  /// Returns the world-space [Rect] of the visible node with [key], or `null`
  /// if not currently visible or detached.
  Rect? nodeRectOf(String key) {
    final node = _layout?.nodeForKey(key);
    if (node == null) return null;
    return Rect.fromLTWH(node.x, node.y, node.width, node.height);
  }

  /// Converts a [worldPoint] into viewport-local coordinates.
  Offset worldToViewport(Offset worldPoint) =>
      Offset(worldPoint.dx * _zoomScale, worldPoint.dy * _zoomScale) +
      _panOffset;

  /// Converts a [viewportPoint] into world-space coordinates.
  Offset viewportToWorld(Offset viewportPoint) =>
      (viewportPoint - _panOffset) / _zoomScale;

  /// Sets [panOffset] and/or [zoomScale] immediately, canceling any active
  /// camera animation.
  ///
  /// Non-finite values are ignored safely. [zoomScale] is clamped to
  /// `[minScale, maxScale]`.
  void setTransform({Offset? panOffset, double? zoomScale}) {
    if (_disposed) return;
    _hasExplicitTransform = true;
    if (zoomScale != null) {
      _fitScaleFloor = null;
    }
    _moveCamera(() {
      _cancelAnimation();
      _applyTransform(panOffset: panOffset, zoomScale: zoomScale);
    });
  }

  /// Applies automatic initial framing during the viewport's first layout pass
  /// without notifying listeners re-entrantly.
  void applyInitialFraming(Offset panOffset) {
    if (_disposed || !panOffset.dx.isFinite || !panOffset.dy.isFinite) return;
    _hasExplicitTransform = true;
    _panOffset = panOffset;
  }

  /// Translates the camera by [screenDelta] in viewport logical pixels.
  void panBy(Offset screenDelta) {
    if (_disposed) return;
    if (!screenDelta.dx.isFinite || !screenDelta.dy.isFinite) return;
    if (screenDelta == Offset.zero) return;
    _hasExplicitTransform = true;
    _moveCamera(() {
      _cancelAnimation();
      _applyTransform(panOffset: _panOffset + screenDelta);
    });
  }

  /// Translates the camera interactively by [screenDelta] (used for continuous
  /// trackpad / mouse-wheel scrolling) while keeping [isInteracting] active
  /// across rapid scroll events until input settles.
  void panByInteractive(Offset screenDelta) {
    if (_disposed) return;
    if (!screenDelta.dx.isFinite || !screenDelta.dy.isFinite) return;
    if (screenDelta == Offset.zero) return;
    _hasExplicitTransform = true;
    _moveCamera(() {
      if (_isTimedAnim) {
        _cancelTimedAnimation();
      }
      _isSmoothZoom = false;
      _settleLater();
      _applyTransform(panOffset: _panOffset + screenDelta);
    });
  }

  /// Zooms immediately to [targetScale] while keeping the world point under
  /// [focalViewportPoint] fixed on screen.
  void zoomAt(double targetScale, Offset focalViewportPoint) {
    if (_disposed) return;
    if (!targetScale.isFinite || targetScale <= 0) return;
    if (!focalViewportPoint.dx.isFinite || !focalViewportPoint.dy.isFinite) {
      return;
    }
    _hasExplicitTransform = true;
    _moveCamera(() {
      _cancelAnimation();
      _stepZoomToward(targetScale, focalViewportPoint);
    });
  }

  /// Atomically applies a screen-space [panDelta] and focal-point zoom to
  /// [targetScale] around [focalViewportPoint] in a single notification.
  ///
  /// Preferred for multi-touch pinch and trackpad scale gestures to avoid
  /// double-notifications and focal-point drift.
  void panAndZoomAt({
    Offset panDelta = Offset.zero,
    required double targetScale,
    required Offset focalViewportPoint,
  }) {
    if (_disposed) return;
    if (!panDelta.dx.isFinite || !panDelta.dy.isFinite) return;
    if (!targetScale.isFinite || targetScale <= 0) return;
    if (!focalViewportPoint.dx.isFinite || !focalViewportPoint.dy.isFinite) {
      return;
    }
    _hasExplicitTransform = true;
    _moveCamera(() {
      _cancelAnimation();
      _applyTransform(panOffset: _panOffset + panDelta);
      final scale = _zoomScale;
      _stepZoomToward(targetScale, focalViewportPoint);
      if (_isGestureActive && _zoomScale != scale) {
        _isGestureScaling = true;
      }
    });
  }

  /// Smoothly zooms by multiplicative [factor] around [focalViewportPoint]
  /// using frame-rate-independent exponential damping at display refresh rate.
  ///
  /// Rapid mouse-wheel detents and trackpad pinch bursts compound onto the
  /// active target scale instead of stepping discretely. Applies a responsive
  /// immediate fraction on the triggering event for zero perceived latency.
  void zoomBySmooth(double factor, Offset focalViewportPoint) {
    if (_disposed) return;
    if (!factor.isFinite || factor <= 0 || (factor - 1.0).abs() < 1e-6) return;
    if (!focalViewportPoint.dx.isFinite || !focalViewportPoint.dy.isFinite) {
      return;
    }
    _hasExplicitTransform = true;

    final baseTarget = _isSmoothZoom ? _smoothTargetScale : _zoomScale;
    final nextTarget = (baseTarget * factor).clamp(
      _effectiveMinScale,
      _maxScale,
    );
    if (nextTarget >= _minScale) _fitScaleFloor = null;

    if (_vsync == null) {
      zoomAt(nextTarget, focalViewportPoint);
      return;
    }

    _moveCamera(() {
      if (_isTimedAnim) {
        _cancelTimedAnimation();
      }
      if ((nextTarget - _zoomScale).abs() < 1e-6 && !_isSmoothZoom) {
        return;
      }

      _smoothTargetScale = nextTarget;
      _smoothFocalViewport = focalViewportPoint;
      _isSmoothZoom = true;

      // Apply an immediate responsive log-space step so input feels instant
      // (0-frame latency) and single-pump tests observe the zoom right away.
      final logRatio = math.log(_smoothTargetScale / _zoomScale);
      if (logRatio.abs() <= _kZoomSnapLogEpsilon) {
        _stopSmoothZoom();
        _stepZoomToward(_smoothTargetScale, focalViewportPoint);
        return;
      }
      _stepZoomToward(
        _zoomScale * math.exp(logRatio * _kImmediateSmoothFraction),
        focalViewportPoint,
      );
      _ensureTickerRunning(resetElapsed: !_tickerActive);
    });
  }

  /// Smoothly zooms to [scale] around [focalViewportPoint] (defaulting to the
  /// viewport center).
  Future<void> zoomTo(
    double scale, {
    Offset? focalViewportPoint,
    Duration duration = const Duration(milliseconds: 200),
    Curve curve = Curves.easeOutCubic,
  }) {
    if (_disposed) return Future<void>.value();
    if (!scale.isFinite || scale <= 0) return Future<void>.value();
    final clamped = scale.clamp(_effectiveMinScale, _maxScale);
    if (clamped >= _minScale) _fitScaleFloor = null;
    final focal =
        focalViewportPoint ??
        Offset(viewportSize.width * 0.5, viewportSize.height * 0.5);
    if (!focal.dx.isFinite || !focal.dy.isFinite) return Future<void>.value();

    // When compounding over an active timed animation with the same focal
    // point, preserve the world focal anchor so rapid clicks stay centered.
    final refPan = _isTimedAnim ? _animTargetPan : _panOffset;
    final refScale = _isTimedAnim ? _animTargetScale : _zoomScale;
    var worldFocal = (focal - refPan) / refScale;
    return _animateTo(
      (anchorMove) {
        worldFocal += anchorMove;
        return (focal - worldFocal * clamped, clamped);
      },
      duration: duration,
      curve: curve,
    );
  }

  /// Fits the entire visible hierarchy inside the viewport with [padding].
  ///
  /// By default, avoids enlarging small trees past `1.0` unless [maxFitScale]
  /// is explicitly raised. When [allowBelowMinScale] is `true` (the default),
  /// wide hierarchies that require a scale smaller than [minScale] to fit
  /// inside the viewport zoom out to the exact fit scale (clamped to a safe
  /// positive floor of `0.001`); set [allowBelowMinScale] to `false` to clamp
  /// strictly to `[minScale, maxScale]`.
  Future<void> fitToScreen({
    EdgeInsets padding = const EdgeInsets.all(32),
    double? maxFitScale = 1.0,
    bool allowBelowMinScale = true,
    Duration duration = const Duration(milliseconds: 250),
    Curve curve = Curves.easeOutCubic,
  }) {
    if (_disposed || contentBounds.isEmpty || viewportSize.isEmpty) {
      return Future<void>.value();
    }
    return _animateTo(
      (_) => _fitDestination(padding, maxFitScale, allowBelowMinScale),
      duration: duration,
      curve: curve,
    );
  }

  (Offset, double) _fitDestination(
    EdgeInsets padding,
    double? maxFitScale,
    bool allowBelowMinScale,
  ) {
    final bounds = contentBounds;
    if (bounds.isEmpty) return (_panOffset, _zoomScale);
    final availW = math.max<double>(1, viewportSize.width - padding.horizontal);
    final availH = math.max<double>(1, viewportSize.height - padding.vertical);
    final rawScale = math.min(availW / bounds.width, availH / bounds.height);
    final upper = maxFitScale == null
        ? _maxScale
        : math.min(maxFitScale, _maxScale);
    final lower = allowBelowMinScale
        ? math.min(_minScale, math.max(_kFitScaleHardFloor, rawScale))
        : _minScale;
    final effectiveUpper = math.max(lower, upper);
    final targetScale = rawScale.clamp(lower, effectiveUpper);
    _fitScaleFloor = targetScale < _minScale ? targetScale : null;
    final targetCenter = Offset(
      padding.left + availW * 0.5,
      padding.top + availH * 0.5,
    );
    return (targetCenter - bounds.center * targetScale, targetScale);
  }

  /// Centers the viewport on the visible node identified by [key].
  Future<void> centerOn(
    String key, {
    double? targetScale,
    Duration duration = const Duration(milliseconds: 250),
    Curve curve = Curves.easeOutCubic,
  }) {
    if (_disposed) return Future<void>.value();
    final rect = nodeRectOf(key);
    if (rect == null || viewportSize.isEmpty) return Future<void>.value();
    final scale = (targetScale ?? _zoomScale).clamp(
      _effectiveMinScale,
      _maxScale,
    );
    if (scale >= _minScale) _fitScaleFloor = null;
    var center = rect.center;
    return _animateTo(
      (anchorMove) {
        center = nodeRectOf(key)?.center ?? center + anchorMove;
        return (viewportSize.center(Offset.zero) - center * scale, scale);
      },
      duration: duration,
      curve: curve,
    );
  }

  /// Resets zoom to `1.0` (clamped to `[minScale, maxScale]`) and frames the
  /// top / start roots cleanly inside the viewport.
  Future<void> resetView({
    Duration duration = const Duration(milliseconds: 250),
    Curve curve = Curves.easeOutCubic,
  }) {
    if (_disposed) return Future<void>.value();
    _fitScaleFloor = null;
    return _animateTo(
      (_) => _resetDestination(),
      duration: duration,
      curve: curve,
    );
  }

  (Offset, double) _resetDestination() {
    final targetScale = 1.0.clamp(_minScale, _maxScale);
    final bounds = contentBounds;
    if (bounds.isEmpty || viewportSize.isEmpty) {
      return (_contentPadding.topLeft, targetScale);
    }

    final isHorizontal =
        _layout?.config.orientation == MzHierarchyOrientation.leftRight;
    final isRtl = _layout?.config.rtl ?? false;

    if (isHorizontal) {
      final panX = isRtl
          ? viewportSize.width -
                _contentPadding.right -
                bounds.right * targetScale
          : _contentPadding.left - bounds.left * targetScale;
      final panY = viewportSize.height * 0.5 - bounds.center.dy * targetScale;
      return (Offset(panX, panY), targetScale);
    }
    final panX = viewportSize.width * 0.5 - bounds.center.dx * targetScale;
    final panY = _contentPadding.top - bounds.top * targetScale;
    return (Offset(panX, panY), targetScale);
  }

  /// Attaches this controller to a view's [TickerProvider] and scale bounds.
  ///
  /// Internal package entrypoint used by [MzHierarchyView].
  void attach({
    required TickerProvider vsync,
    required double minScale,
    required double maxScale,
    required double lodThreshold,
    required EdgeInsets contentPadding,
  }) {
    if (_disposed) return;
    final existingIdx = _attachments.indexWhere(
      (a) => identical(a.vsync, vsync),
    );
    final entry = _AttachedView(
      vsync: vsync,
      ticker: existingIdx >= 0
          ? _attachments[existingIdx].ticker
          : vsync.createTicker(_onTick),
      minScale: minScale,
      maxScale: maxScale,
      lodThreshold: lodThreshold,
      contentPadding: contentPadding,
    );
    if (_attachments.isEmpty) {
      _isGestureActive = false;
      _isGestureScaling = false;
    }
    if (existingIdx >= 0) {
      _attachments[existingIdx] = entry
        ..layout = _attachments[existingIdx].layout
        ..viewportSize = _attachments[existingIdx].viewportSize
        ..mountedNodeCount = _attachments[existingIdx].mountedNodeCount
        ..hasPendingMounts = _attachments[existingIdx].hasPendingMounts;
    } else {
      _attachments.add(entry);
    }
    updateConfig(
      minScale: minScale,
      maxScale: maxScale,
      lodThreshold: lodThreshold,
      contentPadding: contentPadding,
    );
  }

  /// Updates viewport constraints and config on the attached controller.
  void updateConfig({
    required double minScale,
    required double maxScale,
    required double lodThreshold,
    required EdgeInsets contentPadding,
  }) {
    if (_disposed) return;
    if (_minScale != minScale) {
      _fitScaleFloor = null;
    }
    _minScale = minScale;
    _maxScale = maxScale;
    _lodThreshold = lodThreshold;
    _contentPadding = contentPadding;
    final clamped = _zoomScale.clamp(_effectiveMinScale, _maxScale);
    if (clamped != _zoomScale) {
      // Do not call notifyListeners synchronously here: updateConfig runs
      // during initState/didUpdateWidget, and sibling ListenableBuilders would
      // throw if rebuilt during build. The attached viewport picks up the
      // clamped scale on the current frame's layout pass.
      _zoomScale = clamped;
    }
  }

  /// Takes over the [layout] that the view behind [vsync] shows from now on,
  /// for queries such as [contentBounds], [nodeRectOf], [fitToScreen], and
  /// [centerOn].
  ///
  /// Every layout has world coordinates of its own. The camera follows them,
  /// so what the user looks at stays in place, and a running animation goes on
  /// to where its destination is now.
  ///
  /// Internal package entrypoint used by [MzHierarchyView], which leaves
  /// [notify] off during a build.
  void updateLayout(
    MzHierarchyLayoutResult layout, {
    required TickerProvider vsync,
    bool notify = false,
  }) {
    final view = _attachments
        .where((a) => identical(a.vsync, vsync))
        .firstOrNull;
    final previous = view?.layout;
    view?.layout = layout;
    if (previous == null ||
        identical(previous, layout) ||
        !identical(view, _view)) {
      return;
    }
    final anchorMove = _anchorMove(previous, layout);
    final panShift = anchorMove * _zoomScale;
    if (panShift.isFinite) _panOffset -= panShift;
    if (_isTimedAnim) {
      _headForDestination(
        _animDestination(anchorMove),
        _animDuration - _animElapsed,
      );
    }
    if (notify) notifyListeners();
  }

  /// How far the node the user looks at moves in world space from [previous]
  /// to [next].
  ///
  /// That is a node on screen that was just expanded, or else collapsed, or
  /// else any that stays; of several, the one nearest to the middle of the
  /// viewport. When none stays, the nearest is followed to the ancestor it was
  /// collapsed into.
  Offset _anchorMove(
    MzHierarchyLayoutResult previous,
    MzHierarchyLayoutResult next,
  ) {
    if (viewportSize.isEmpty) return Offset.zero;
    final visible = Rect.fromPoints(
      viewportToWorld(Offset.zero),
      viewportToWorld(viewportSize.bottomRight(Offset.zero)),
    );
    final onScreen = previous.queryVisibleNodes(
      visible.left,
      visible.top,
      visible.right,
      visible.bottom,
    );

    MzHierarchyLayoutNode? anchor;
    var anchorRank = -1;
    var anchorDistance = double.infinity;
    for (final index
        in onScreen.isNotEmpty
            ? onScreen
            : Iterable<int>.generate(previous.length)) {
      final node = previous.nodes[index];
      final now = next.nodeForKey(node.key);
      final toggled =
          onScreen.isNotEmpty &&
          now != null &&
          now.hasChildren &&
          now.isExpanded != node.isExpanded;
      final rank = now == null
          ? 0
          : !toggled
          ? 1
          : now.isExpanded
          ? 3
          : 2;
      final distance = (_centerOf(node) - visible.center).distanceSquared;
      if (rank > anchorRank ||
          rank == anchorRank && distance < anchorDistance) {
        anchor = node;
        anchorRank = rank;
        anchorDistance = distance;
      }
    }

    for (var key = anchor?.key; key != null; key = previous.parentOf(key)) {
      final now = next.nodeForKey(key);
      if (now != null) return _centerOf(now) - _centerOf(anchor!);
    }
    return Offset.zero;
  }

  static Offset _centerOf(MzHierarchyLayoutNode node) =>
      Offset(node.centerX, node.centerY);

  /// Updates viewport dimensions, mounted child count, and progressive mount
  /// continuation state of the view behind [vsync] during layout.
  ///
  /// Does not call [notifyListeners] because it is invoked inside the
  /// viewport's own layout pass.
  void updateViewportMetrics(
    Size viewportSize,
    int mountedNodeCount, {
    required TickerProvider vsync,
    bool hasPendingMounts = false,
  }) {
    _attachments.where((a) => identical(a.vsync, vsync)).firstOrNull
      ?..viewportSize = viewportSize
      ..mountedNodeCount = mountedNodeCount
      ..hasPendingMounts = hasPendingMounts;
    if (hasPendingMounts) {
      _ensureTickerRunning(resetElapsed: false);
    } else {
      _stopIdleTicker();
    }
  }

  /// Detaches this controller from [vsync] if currently attached to it.
  void detach(TickerProvider vsync) {
    final wasDriving = identical(_vsync, vsync);
    final wasMoving = isInteracting;
    _attachments.removeWhere((a) {
      final isLeaving = identical(a.vsync, vsync);
      if (isLeaving) a.ticker.dispose();
      return isLeaving;
    });
    _isGestureActive = false;
    _isGestureScaling = false;
    if (wasDriving) _cancelAnimation();
    if (wasMoving && !isInteracting) _settleLater();
    if (!wasDriving) return;
    if (_view case final view?) {
      updateConfig(
        minScale: view.minScale,
        maxScale: view.maxScale,
        lodThreshold: view.lodThreshold,
        contentPadding: view.contentPadding,
      );
      if (_hasPendingMounts) _ensureTickerRunning(resetElapsed: false);
      return;
    }
    _needsPacedSettle = false;
  }

  bool get _tickerActive => _ticker?.isActive ?? false;

  void _ensureTickerRunning({required bool resetElapsed}) {
    final ticker = _ticker;
    if (ticker == null || _disposed) return;
    if (resetElapsed) ticker.stop();
    if (!ticker.isActive) {
      _lastSmoothElapsed = Duration.zero;
      ticker.start();
    }
  }

  void _stepZoomToward(double nextScale, Offset focalViewportPoint) {
    final clamped = nextScale.clamp(_effectiveMinScale, _maxScale);
    if (clamped >= _minScale) _fitScaleFloor = null;
    if (clamped == _zoomScale) return;
    final worldFocal = (focalViewportPoint - _panOffset) / _zoomScale;
    final newPan =
        focalViewportPoint -
        Offset(worldFocal.dx * clamped, worldFocal.dy * clamped);
    _applyTransform(panOffset: newPan, zoomScale: clamped);
  }

  Future<void> _animateTo(
    _CameraDestination destination, {
    required Duration duration,
    required Curve curve,
  }) {
    if (_disposed) return Future<void>.value();
    final (targetPan, targetScale) = destination(Offset.zero);
    if (!targetPan.dx.isFinite ||
        !targetPan.dy.isFinite ||
        !targetScale.isFinite ||
        targetScale <= 0) {
      return Future<void>.value();
    }
    _hasExplicitTransform = true;
    var arrival = Future<void>.value();
    _moveCamera(() {
      _cancelAnimation();

      final clampedScale = targetScale.clamp(_effectiveMinScale, _maxScale);
      if (duration <= Duration.zero || _vsync == null) {
        _applyTransform(panOffset: targetPan, zoomScale: clampedScale);
        return;
      }

      if ((targetPan - _panOffset).distanceSquared < 1e-6 &&
          (clampedScale - _zoomScale).abs() < 1e-6) {
        return;
      }

      _animDestination = destination;
      _animCurve = curve;
      _isTimedAnim = true;

      final completer = Completer<void>();
      _animCompleter = completer;
      arrival = completer.future;

      _headForDestination((targetPan, clampedScale), duration);
    });
    return arrival;
  }

  /// Runs the camera from where it is now to [destination].
  void _headForDestination((Offset, double) destination, Duration duration) {
    final (targetPan, targetScale) = destination;
    final vpCenter = viewportSize.center(Offset.zero);
    _animStartWorldCenter = (vpCenter - _panOffset) / _zoomScale;
    _animTargetWorldCenter = (vpCenter - targetPan) / targetScale;
    _animTargetPan = targetPan;
    _animStartScale = _zoomScale;
    _animTargetScale = targetScale;
    _animLogScaleDelta = math.log(targetScale / _zoomScale);
    _animDuration = duration;
    _animElapsed = Duration.zero;
    _ensureTickerRunning(resetElapsed: true);
  }

  void _onTick(Duration elapsed) {
    if (_disposed) {
      _cancelAnimation();
      return;
    }

    if (_isTimedAnim) {
      _animElapsed = elapsed;
      final totalMicros = _animDuration.inMicroseconds;
      final rawT = totalMicros <= 0
          ? 1.0
          : (elapsed.inMicroseconds / totalMicros).clamp(0.0, 1.0);
      final curvedT = _animCurve.transform(rawT);

      // Geometric (logarithmic) scale interpolation gives uniform perceptual
      // zoom speed, and world-center interpolation keeps the focal point
      // dead-locked without sideways arc drift.
      final scale = rawT >= 1.0
          ? _animTargetScale
          : (_animStartScale * math.exp(_animLogScaleDelta * curvedT)).clamp(
              _effectiveMinScale,
              _maxScale,
            );
      final Offset pan;
      if (rawT >= 1.0) {
        pan = _animTargetPan;
      } else {
        final worldCenter = Offset.lerp(
          _animStartWorldCenter,
          _animTargetWorldCenter,
          curvedT,
        )!;
        final vpCenter = Offset(
          viewportSize.width * 0.5,
          viewportSize.height * 0.5,
        );
        pan = vpCenter - Offset(worldCenter.dx * scale, worldCenter.dy * scale);
      }

      _moveCamera(() {
        if (rawT >= 1.0) _finishTimedAnimation();
        _applyTransform(panOffset: pan, zoomScale: scale);
      });
      return;
    }

    if (_isSmoothZoom) {
      final dtMicros = (elapsed - _lastSmoothElapsed).inMicroseconds;
      _lastSmoothElapsed = elapsed;
      // Guard first frame (dt == 0) and long background stalls (cap at 50 ms).
      final dtSeconds = dtMicros <= 0
          ? (1.0 / 120.0)
          : math.min(0.05, dtMicros / 1e6);
      final logRatio = math.log(_smoothTargetScale / _zoomScale);
      _moveCamera(() {
        if (logRatio.abs() <= _kZoomSnapLogEpsilon) {
          _stopSmoothZoom();
          _stepZoomToward(_smoothTargetScale, _smoothFocalViewport);
          return;
        }
        final alpha = 1.0 - math.exp(-dtSeconds / _kSmoothZoomTauSeconds);
        final nextScale = _zoomScale * math.exp(logRatio * alpha);
        _stepZoomToward(nextScale, _smoothFocalViewport);
      });
      return;
    }

    if (_isSettling) {
      if (_settleRestarted) {
        _settleRestarted = false;
        _settleStart = elapsed;
        return;
      }
      if ((elapsed - _settleStart).inMicroseconds >= _kSettleMicros) {
        _moveCamera(() {
          _isSettling = false;
          _mountRest();
        });
      }
      return;
    }

    if (_hasPendingMounts) {
      notifyListeners();
    } else {
      _stopIdleTicker();
    }
  }

  /// Stops the ticker unless a movement or cards left to mount need it.
  void _stopIdleTicker() {
    if (!isAnimating && !_isSettling && !_hasPendingMounts) _ticker?.stop();
  }

  void _stopSmoothZoom() {
    _isSmoothZoom = false;
    _mountRest();
  }

  /// Mounts, over the next frames, the cards that a movement left out; without
  /// any the ticker stops, unless another movement still needs it.
  void _mountRest() {
    _needsPacedSettle = true;
    _stopIdleTicker();
  }

  void _finishTimedAnimation() {
    _cancelTimedAnimation();
    _mountRest();
  }

  void _cancelTimedAnimation() {
    _isTimedAnim = false;
    final completer = _animCompleter;
    _animCompleter = null;
    if (completer != null && !completer.isCompleted) {
      completer.complete();
    }
  }

  void _cancelAnimation() {
    _isSmoothZoom = false;
    _isSettling = false;
    _cancelTimedAnimation();
    _stopIdleTicker();
  }

  void _applyTransform({Offset? panOffset, double? zoomScale}) {
    if (panOffset != null && panOffset.dx.isFinite && panOffset.dy.isFinite) {
      _panOffset = panOffset;
    }
    if (zoomScale != null && zoomScale.isFinite && zoomScale > 0) {
      final clamped = zoomScale.clamp(_effectiveMinScale, _maxScale);
      // A camera on its way to a fit has yet to reach the floor.
      if (clamped >= _minScale && !_isTimedAnim) _fitScaleFloor = null;
      _zoomScale = clamped;
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _isGestureActive = false;
    _isGestureScaling = false;
    _cancelAnimation();
    for (final view in _attachments) {
      view.ticker.dispose();
    }
    _attachments.clear();
    super.dispose();
  }
}

/// Pan and zoom that a camera animation ends with, for the layout shown at the
/// time of the call.
///
/// `anchorMove` is how far the world moved under the camera since the last
/// call, for destinations that are a mere point in it.
typedef _CameraDestination = (Offset pan, double scale) Function(
  Offset anchorMove,
);

final class _AttachedView {
  _AttachedView({
    required this.vsync,
    required this.ticker,
    required this.minScale,
    required this.maxScale,
    required this.lodThreshold,
    required this.contentPadding,
  });

  final TickerProvider vsync;

  /// Made as the view attaches: a view that leaves together with this one can
  /// make none any more.
  final Ticker ticker;
  final double minScale;
  final double maxScale;
  final double lodThreshold;
  final EdgeInsets contentPadding;
  MzHierarchyLayoutResult? layout;
  Size viewportSize = Size.zero;
  int mountedNodeCount = 0;
  bool hasPendingMounts = false;
}
