// ignore_for_file: cascade_invocations, one step per line

import 'dart:math' as math;

import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';
import 'package:mz_slivers/src/render/render_parent_data.dart';
import 'package:mz_slivers/src/widgets/tree_guide_row_painter.dart';
import 'package:mz_slivers/src/widgets/tree_guides.dart';

/// Paint-only state, interaction controller, and zero-allocation renderer for
/// [MzTreeGuides] attached lazily to [RenderMzSliverBase].
///
/// Allocated ONLY when `treeGuides != null`; omitted slivers pay zero bytes
/// beyond a single null field check.
@internal
final class MzSliverTreeGuidesController {
  MzSliverTreeGuidesController(this._sliver, this._guides) {
    _bodyTarget = _GuideHoverTarget(this);
    _railTarget = _GuideRailTarget(this);
    _syncRepaintListener();
  }

  final RenderMzSliver _sliver;
  MzTreeGuides _guides;

  late final _GuideHoverTarget _bodyTarget;
  late final _GuideRailTarget _railTarget;

  MzTreeGuideRowPainter? _rows;
  final _BranchLight _activeLight = _BranchLight();
  final _BranchLight _hoverLight = _BranchLight();
  final _BranchLight _alwaysLight = _BranchLight();
  final _BranchLight _pinnedLight = _BranchLight();

  AnimationController? _glowController;
  _GuideTapGestureRecognizer? _tapRecognizer;
  Listenable? _repaintListenable;
  _GuideCellHoverTarget? _cellHoverTarget;
  MzTreeGuideHoverCallback? _pendingHoverExit;

  int? _hoveredIndex;
  int? _hoveredLevel;
  int? _primaryTapPointer;
  int? _tapCandidateIndex;
  int? _tapCandidateLevel;

  int _lastVisibleFirst = -1;
  int _lastVisibleLast = -1;

  bool _attached = false;
  bool _disposed = false;
  bool _inPaint = false;
  bool _isRepeating = false;
  bool _pausedOffscreen = false;
  bool _sawConditionalGlow = false;

  MzTreeGuides get guides => _guides;

  @visibleForTesting
  Shader? get debugCachedRestingShader => _restingShader;
  Shader? _restingShader;

  @visibleForTesting
  Shader? get debugCachedActiveShader => _activeLight.line;

  @visibleForTesting
  Shader? get debugCachedHoverShader => _hoverLight.line;

  @visibleForTesting
  bool get debugIsGlowAnimating => _glowController?.isAnimating ?? false;

  @visibleForTesting
  int? get debugHoveredIndex => _hoveredIndex;

  @visibleForTesting
  int? get debugHoveredLevel => _hoveredLevel;

  void update(MzTreeGuides next) {
    final old = _guides;
    if (identical(old, next)) return;
    final visualChanged = _visualsChanged(old, next);
    _guides = next;
    if (!identical(old.repaint, next.repaint)) {
      _syncRepaintListener();
    }
    if (next.onGuideTap == null) {
      _disposeTapRecognizer();
    }
    if (!next.needsPointerHitTesting) {
      _clearHoverDeferred(old.onGuideHover);
    }
    if (next.painter != null && old.painter == null) {
      _rows?.dispose();
      _rows = null;
      _restingShader = null;
    }
    if (old.activeGradient != next.activeGradient ||
        old.highlight?.gradient != next.highlight?.gradient) {
      _activeLight.clearLine();
    }
    if (old.hoverGradient != next.hoverGradient ||
        old.highlight?.gradient != next.highlight?.gradient) {
      _hoverLight.clearLine();
    }
    final activeChanged =
        (old.activeIndex != next.activeIndex ||
            old.activeLevel != next.activeLevel) &&
        next.activeIndex != null;
    final hlChanged = old.highlight != next.highlight;
    syncGlow(restartSweep: activeChanged || hlChanged);
    if (visualChanged) {
      _sliver.markNeedsPaint();
    }
  }

  static bool _visualsChanged(MzTreeGuides a, MzTreeGuides b) =>
      a.style != b.style ||
      a.indent != b.indent ||
      a.startIndent != b.startIndent ||
      a.anchorX != b.anchorX ||
      a.anchorY != b.anchorY ||
      a.anchorGap != b.anchorGap ||
      a.color != b.color ||
      a.gradient != b.gradient ||
      a.hoverColor != b.hoverColor ||
      a.hoverGradient != b.hoverGradient ||
      a.activeColor != b.activeColor ||
      a.activeGradient != b.activeGradient ||
      a.strokeWidth != b.strokeWidth ||
      a.hoverStrokeWidth != b.hoverStrokeWidth ||
      a.activeStrokeWidth != b.activeStrokeWidth ||
      a.dashLength != b.dashLength ||
      a.dashGap != b.dashGap ||
      a.cornerRadius != b.cornerRadius ||
      a.connectorLength != b.connectorLength ||
      a.railWidth != b.railWidth ||
      a.highlight != b.highlight ||
      a.paintOrder != b.paintOrder ||
      a.activeIndex != b.activeIndex ||
      a.activeLevel != b.activeLevel ||
      a.painter != b.painter;

  void attach() {
    _attached = true;
    _pausedOffscreen = false;
    _syncRepaintListener();
    syncGlow();
  }

  void detach() {
    _attached = false;
    _repaintListenable?.removeListener(_onExternalRepaint);
    _repaintListenable = null;
    _glowController?.stop();
    _isRepeating = false;
    _disposeTapRecognizer();
    _rows?.dispose();
    _rows = null;
    _restingShader = null;
    _clearLights();
    _cellHoverTarget = null;
    _clearHoverDeferred(_guides.onGuideHover);
  }

  void resyncVsync() {
    _glowController?.resync(_sliver.vsync);
  }

  void pauseForOffscreen() {
    _sawConditionalGlow = false;
    _lastVisibleFirst = -1;
    _lastVisibleLast = -1;
    _isRepeating = false;
    _pausedOffscreen = true;
    _glowController?.stop();
    _clearLights();
  }

  void onDataChanged(int newItemCount) {
    if (_hoveredIndex != null && _hoveredIndex! >= newItemCount) {
      _clearHoverDeferred(_guides.onGuideHover);
    }
    _sawConditionalGlow = false;
    if (newItemCount == 0) {
      _lastVisibleFirst = -1;
      _lastVisibleLast = -1;
    }
    syncGlow();
  }

  void _clearHoverDeferred(MzTreeGuideHoverCallback? callback) {
    if (_hoveredIndex == null && _hoveredLevel == null) return;
    _hoveredIndex = null;
    _hoveredLevel = null;
    _cellHoverTarget = null;
    if (_disposed || callback == null) return;
    final scheduled = _pendingHoverExit != null;
    _pendingHoverExit = callback;
    if (!scheduled) {
      SchedulerBinding.instance.addPostFrameCallback(_flushDeferredHoverExit);
    }
  }

  void _flushDeferredHoverExit(Duration _) {
    final cb = _pendingHoverExit;
    _pendingHoverExit = null;
    if (_disposed || !_attached) return;
    if (cb != null && _hoveredIndex == null && _hoveredLevel == null) {
      cb(null, null);
    }
  }

  void dispose() {
    _disposed = true;
    _attached = false;
    _pendingHoverExit = null;
    _repaintListenable?.removeListener(_onExternalRepaint);
    _repaintListenable = null;
    _glowController?.dispose();
    _glowController = null;
    _isRepeating = false;
    _disposeTapRecognizer();
    _rows?.dispose();
    _rows = null;
    _restingShader = null;
    _clearLights();
    _cellHoverTarget = null;
    _hoveredIndex = null;
    _hoveredLevel = null;
  }

  void _disposeTapRecognizer() {
    _tapRecognizer?.dispose();
    _tapRecognizer = null;
    _primaryTapPointer = null;
    _tapCandidateIndex = null;
    _tapCandidateLevel = null;
  }

  void _syncRepaintListener() {
    final target = _attached ? _guides.repaint : null;
    if (identical(_repaintListenable, target)) return;
    _repaintListenable?.removeListener(_onExternalRepaint);
    _repaintListenable = target;
    _repaintListenable?.addListener(_onExternalRepaint);
  }

  void _onExternalRepaint() {
    if (_attached) _sliver.markNeedsPaint();
  }

  bool get _hasActiveGlowTarget {
    final hl = _guides.highlight;
    if (hl == null) return false;
    if (hl.traceOnHover && _hoveredIndex != null) return true;
    final active = _guides.activeIndex;
    if (hl.traceOnActive &&
        active != null &&
        active >= 0 &&
        active < _sliver.itemCount) {
      return true;
    }
    return false;
  }

  bool _canPaintRow(MzTreeItemInfo info) =>
      _guides.painter != null ||
      _guides.style == MzTreeGuideStyle.thread ||
      info.depth > 0 ||
      info.connectsToNext;

  bool get _hasConditionalGlowTarget {
    final pred = _guides.highlight?.alwaysGlowWhen;
    if (pred == null) return false;
    if (_sawConditionalGlow) return true;
    final count = _sliver.itemCount;
    if (count == 0) return false;
    final treeInfoAt = _sliver.data.treeInfoOf;
    if (_lastVisibleFirst >= 0 && _lastVisibleLast >= _lastVisibleFirst) {
      final end = math.min(_lastVisibleLast, count - 1);
      for (var i = _lastVisibleFirst; i <= end; i++) {
        if (_sliver.skipEmpty(i) case final next when next > i) {
          i = next - 1;
          continue;
        }
        final info = treeInfoAt(i);
        if (info != null && _canPaintRow(info) && pred(i, info)) return true;
      }
      for (var k = 0; k < _sliver.pinnedCount; k++) {
        final idx = _sliver.pinnedInPaintOrder(k);
        if (idx < 0 || idx >= count) continue;
        final info = treeInfoAt(idx);
        if (info != null && _canPaintRow(info) && pred(idx, info)) return true;
      }
      return false;
    }
    final mounted = _sliver.mountedChildren;
    if (mounted.isNotEmpty) {
      for (var k = 0; k < mounted.length; k++) {
        final idx = pdOf(mounted[k]).itemIndex;
        if (idx < 0 || idx >= count) continue;
        final info = treeInfoAt(idx);
        if (info != null && _canPaintRow(info) && pred(idx, info)) return true;
      }
      return false;
    }
    final limit = math.min(count, 32);
    for (var i = 0; i < limit; i++) {
      final info = treeInfoAt(i);
      if (info != null && _canPaintRow(info) && pred(i, info)) return true;
    }
    return false;
  }

  /// Runs or stops the glow, as the highlight, its targets and
  /// [RenderMzSliverBase.animates] ask.
  void syncGlow({bool restartSweep = false}) {
    final hl = _guides.highlight;
    final hasAlways = hl != null && _hasConditionalGlowTarget;
    final hasInteraction = _hasActiveGlowTarget;
    if (!_attached ||
        _pausedOffscreen ||
        !_sliver.animates ||
        hl == null ||
        hl.duration <= Duration.zero ||
        (!hasAlways && !hasInteraction)) {
      _isRepeating = false;
      if (_glowController case final ctrl?) {
        if (hl == null || hl.duration <= Duration.zero || !_attached) {
          ctrl.dispose();
          _glowController = null;
        } else {
          ctrl.stop();
        }
      }
      return;
    }

    var ctrl = _glowController;
    final needsRestart = ctrl == null || ctrl.duration != hl.duration;
    if (ctrl == null) {
      ctrl = AnimationController(vsync: _sliver.vsync, duration: hl.duration)
        ..addListener(_onGlowTick);
      _glowController = ctrl;
    } else if (ctrl.duration != hl.duration) {
      ctrl.duration = hl.duration;
    }

    if (hl.repeat || hasAlways) {
      if (!ctrl.isAnimating || !_isRepeating || needsRestart) {
        _isRepeating = true;
        ctrl.repeat();
      }
    } else {
      final wasRepeating = _isRepeating;
      _isRepeating = false;
      if (restartSweep || needsRestart) {
        ctrl.forward(from: 0);
      } else if (wasRepeating) {
        ctrl.forward(from: ctrl.value);
      } else if (!ctrl.isCompleted && !ctrl.isAnimating) {
        ctrl.forward(from: ctrl.value == 1.0 ? 0.0 : ctrl.value);
      }
    }
  }

  void _onGlowTick() {
    if (_attached && !_inPaint) _sliver.markNeedsPaint();
  }

  double get _glowProgress {
    final hl = _guides.highlight;
    if (hl == null) return 0;
    if (!_sliver.animates) return 1;
    final ctrl = _glowController;
    return ctrl == null ? 0 : hl.curve.transform(ctrl.value);
  }

  /// Performs O(1) hit-testing against visible pinned/unpinned items and
  /// returns `(index, level)` if pointer hits an item with tree metadata.
  ({int index, int? level})? hitTestAt(
    double mainAxisPosition,
    double crossAxisPosition,
  ) {
    final geometry = _sliver.geometry;
    if (geometry == null ||
        mainAxisPosition < 0 ||
        mainAxisPosition >= geometry.hitTestExtent ||
        crossAxisPosition < 0 ||
        crossAxisPosition >= _sliver.constraints.crossAxisExtent) {
      return null;
    }
    if ((_sliver.hasPinnedItems || _sliver.constraints.overlap > 0) &&
        mainAxisPosition < _sliver.constraints.overlap) {
      return null;
    }

    final axis = _sliver.paintAxisDirection;
    final scroll = _sliver.constraints.scrollOffset;
    final ext = geometry.paintExtent;
    final Offset(dx: x, dy: y) = paintOrigin(
      axis,
      ext,
      mainAxisPosition,
      0,
      crossAxisPosition,
    );

    final treeInfoAt = _sliver.data.treeInfoOf;
    final constraintsAxis = _sliver.constraints.axis;
    final isVertical = constraintsAxis == Axis.vertical;
    final textDirection = _sliver.textDirection;

    // 1. Pinned items in reverse paint order.
    for (var k = _sliver.pinnedCount - 1; k >= 0; k--) {
      if (_sliver.pinnedClippedAt(k, mainAxisPosition)) continue;
      final child = _sliver.itemChildren[_sliver.pinnedInPaintOrder(k)];
      if (child == null || !_sliver.isLaidOut(child)) continue;
      final hit = _hitChild(
        x: x,
        y: y,
        child: child,
        axis: axis,
        constraintsAxis: constraintsAxis,
        isVertical: isVertical,
        textDirection: textDirection,
        scroll: scroll,
        ext: ext,
        treeInfoAt: treeInfoAt,
      );
      if (hit != null) return hit;
    }

    if (_sliver.rowsClippedAt(x, y)) return null;

    // 2. Unpinned mounted children in reverse paint order.
    final mounted = _sliver.mountedChildren;
    for (var k = mounted.length - 1; k >= 0; k--) {
      final child = mounted[k];
      final pd = pdOf(child);
      if (pd.isPinned || !_sliver.isLaidOut(child)) continue;
      final hit = _hitChild(
        x: x,
        y: y,
        child: child,
        axis: axis,
        constraintsAxis: constraintsAxis,
        isVertical: isVertical,
        textDirection: textDirection,
        scroll: scroll,
        ext: ext,
        treeInfoAt: treeInfoAt,
      );
      if (hit != null) return hit;
    }
    return null;
  }

  ({int index, int? level})? _hitChild({
    required double x,
    required double y,
    required RenderBox child,
    required AxisDirection axis,
    required Axis constraintsAxis,
    required bool isVertical,
    required TextDirection textDirection,
    required double scroll,
    required double ext,
    required MzTreeItemInfo? Function(int index) treeInfoAt,
  }) {
    final pd = pdOf(child);
    final info = treeInfoAt(pd.itemIndex);
    if (info == null) return null;
    final rect = _childRect(child);
    if (!rect.contains(Offset(x, y))) return null;
    final level = _guides.hitTestLevel(
      localPosition: Offset(x, y),
      gutterRect: rect,
      info: info,
      textDirection: textDirection,
      axis: constraintsAxis,
    );
    return (index: pd.itemIndex, level: level);
  }

  /// Adds a rail hit-test entry when pointer hits a tappable guide column.
  ///
  /// Returns `true` when an entry was added.
  bool addRailHitEntryIfNeeded(
    SliverHitTestResult result,
    ({int index, int? level}) hit,
  ) {
    if (_guides.onGuideTap != null && hit.level != null) {
      result.add(_TreeGuideHitEntry(_railTarget, hit.index, hit.level));
      return true;
    }
    return false;
  }

  void addBodyHitEntry(
    SliverHitTestResult result,
    ({int index, int? level}) hit,
  ) {
    var cell = _cellHoverTarget;
    if (cell == null || cell.index != hit.index || cell.level != hit.level) {
      cell = _cellHoverTarget = _GuideCellHoverTarget(
        this,
        hit.index,
        hit.level,
      );
    }
    result
      ..add(_TreeGuideHitEntry(cell, hit.index, hit.level))
      ..add(_TreeGuideHitEntry(_bodyTarget, hit.index, hit.level));
  }

  void _onHover(int index, int? level) {
    if (_disposed || !_attached) return;
    _pendingHoverExit = null;
    if (index < 0 || index >= _sliver.itemCount) return;
    if (_hoveredIndex == index && _hoveredLevel == level) return;
    _hoveredIndex = index;
    _hoveredLevel = level;
    _guides.onGuideHover?.call(index, level);
    if (_guides.highlight != null) {
      syncGlow(restartSweep: _guides.highlight!.traceOnHover);
    }
    if (_guides.hoverColor != null ||
        _guides.hoverGradient != null ||
        _guides.hoverStrokeWidth != null ||
        _guides.highlight != null ||
        _guides.painter != null) {
      _sliver.markNeedsPaint();
    }
  }

  void _onExit() {
    if (_disposed || !_attached) return;
    _pendingHoverExit = null;
    if (_hoveredIndex == null && _hoveredLevel == null) return;
    _hoveredIndex = null;
    _hoveredLevel = null;
    _cellHoverTarget = null;
    _guides.onGuideHover?.call(null, null);
    syncGlow();
    _sliver.markNeedsPaint();
  }

  void _onRailPointerDown(PointerDownEvent event, int index, int? level) {
    if (!_attached || _guides.onGuideTap == null || level == null) return;
    if (event.buttons != 0 && event.buttons != kPrimaryButton) return;
    if (_primaryTapPointer != null) return;
    if (_tapRecognizer case final existing?
        when existing.state != GestureRecognizerState.ready) {
      return;
    }
    _primaryTapPointer = event.pointer;
    _tapCandidateIndex = index;
    _tapCandidateLevel = level;
    final recognizer = _tapRecognizer ??= _GuideTapGestureRecognizer(this)
      ..onTap = _fireTap
      ..onTapCancel = _clearTapCandidate;
    recognizer.addPointer(event);
  }

  void _clearTapCandidate() {
    _primaryTapPointer = null;
    _tapCandidateIndex = null;
    _tapCandidateLevel = null;
  }

  void _fireTap() {
    final idx = _tapCandidateIndex;
    final lvl = _tapCandidateLevel;
    _clearTapCandidate();
    if (!_attached) return;
    if (idx != null && lvl != null && idx >= 0 && idx < _sliver.itemCount) {
      _guides.onGuideTap?.call(idx, lvl);
    }
  }

  // The place of a laid-out [child], moved with the sliver to [offset].
  Rect _childRect(RenderBox child, [Offset offset = Offset.zero]) {
    final pd = pdOf(child);
    final size = child.size;
    final origin = paintOrigin(
      _sliver.paintAxisDirection,
      _sliver.geometry!.paintExtent,
      pd.mainAxisOffset - _sliver.constraints.scrollOffset,
      _mainOf(size),
      pd.crossAxisOffset,
      offset,
    );
    final moved = _sliver.transitionActive
        ? _sliver.transitionOffset(child)
        : Offset.zero;
    return origin +
            moved +
            Offset(pd.paintedDisplacementDx, pd.paintedDisplacementDy) &
        size;
  }

  // The place the layout gives [extent] from [start] on, [cross] wide.
  Rect _placeRect(
    double start,
    double extent,
    double crossOffset,
    double cross,
    Offset offset,
  ) {
    final origin = paintOrigin(
      _sliver.paintAxisDirection,
      _sliver.geometry!.paintExtent,
      start,
      extent,
      crossOffset,
      offset,
    );
    return origin & (_isVertical ? Size(cross, extent) : Size(extent, cross));
  }

  bool get _isVertical => _sliver.constraints.axis == Axis.vertical;

  double _mainOf(Size size) => _isVertical ? size.height : size.width;

  // The painted part of the sliver, over which a resting gradient runs.
  Rect _viewportRect(Offset offset) {
    final extent = _sliver.geometry!.paintExtent;
    final cross = _sliver.constraints.crossAxisExtent;
    return offset & (_isVertical ? Size(cross, extent) : Size(extent, cross));
  }

  MzTreeGuideRowPainter _startRows(int first, int last) {
    final axis = _sliver.paintAxisDirection;
    return (_rows ??= MzTreeGuideRowPainter())..start(
      _guides,
      first: first,
      last: last,
      itemCount: _sliver.itemCount,
      treeInfoAt: _sliver.data.treeInfoOf,
      hoveredIndex: _hoveredIndex,
      hoveredLevel: _hoveredLevel,
      glowProgress: _glowProgress,
      textDirection: _sliver.textDirection,
      axis: _sliver.constraints.axis,
      isReversed: axisDirectionIsReversed(axis),
    );
  }

  int _focusedLevelOf(int index) =>
      (_hoveredIndex == index ? _hoveredLevel : null) ??
      (_guides.activeIndex == index ? _guides.activeLevel : null) ??
      -1;

  // Makes the shaders of a branch in [bounds], in the active or hover colors.
  // Static branch line shaders are cached on [light] across frames when
  // (gradient, bounds) are unchanged; animated glow shaders are rebuilt per
  // frame and disposed after paint.
  void _shine(
    _BranchLight light,
    Rect bounds, {
    required bool isActive,
    required bool glows,
    bool? lineGlows,
    bool? glowActive,
    double anchorRatio = 0.5,
  }) {
    light.clearGlow();
    final lineHl = (lineGlows ?? glows) ? _guides.highlight : null;
    final glowHl = glows ? _guides.highlight : null;
    final activeGrad =
        (isActive ? _guides.activeGradient : _guides.hoverGradient) ??
        lineHl?.gradient;
    final textDirection = _sliver.textDirection;
    light.lineShaderFor(activeGrad, bounds, textDirection);
    if (glowHl == null ||
        (glowHl.glowWidth != null && glowHl.glowWidth! <= 0) ||
        (glowHl.glowGradient == null &&
            ((glowHl.blurRadius <= 0 && glowHl.glowWidth == null) ||
                glowHl.duration <= Duration.zero))) {
      return;
    }
    final axis = _sliver.paintAxisDirection;
    final color = (glowActive ?? isActive)
        ? _guides.activeColor
        : _guides.hoverColor;
    light.glow = MzTreeGuides.buildBranchShadersDirectional(
      branchBounds: bounds,
      highlight: glowHl.gradient == null
          ? glowHl
          : glowHl.copyWith(gradient: null),
      glowProgress: _glowProgress,
      anchorRatio: anchorRatio,
      axis: _sliver.constraints.axis,
      isReversed: axisDirectionIsReversed(axis),
      baseColor: color ?? _guides.restingColor,
      textDirection: textDirection,
    ).glowShader;
  }

  void _clearLights() {
    _activeLight.clear();
    _hoverLight.clear();
    _alwaysLight.clear();
    _pinnedLight.clear();
  }

  /// Paints guides for a single item (used for pinned headers/footers inside
  /// their pinned clip/corner clip).
  void paintPinnedChild(Canvas canvas, Offset offset, RenderBox child) {
    final index = pdOf(child).itemIndex;
    final info = _sliver.data.treeInfoOf(index);
    if (info == null || !_canPaintRow(info)) return;

    final rows = _startRows(index, index)..moveTo(index, info);
    final itemRect = _childRect(child, offset);
    final gradientRect = _sliver.geometry!.paintExtent > 0
        ? _viewportRect(offset)
        : itemRect;
    final isActive = rows.hasActiveGuide || rows.alwaysGlows;
    final glowActive = rows.followsActiveBranch || rows.alwaysGlows;
    final light = _pinnedLight;
    final hl = _guides.highlight;
    final hoverGlows = rows.isInHoveredBranch && (hl?.traceOnHover ?? false);
    final glows = glowActive || hoverGlows;
    final lineGlows = isActive ? glowActive : hoverGlows;

    _inPaint = true;
    try {
      Shader? restingShader;
      if (_guides.painter == null) {
        restingShader = _restingShader = rows.restingShaderFor(gradientRect);
        if (isActive || rows.isInHoveredBranch || glows) {
          _shine(
            light,
            itemRect,
            isActive: isActive,
            glows: glows,
            lineGlows: lineGlows,
            glowActive: glowActive,
          );
        }
      }
      rows.paint(
        canvas,
        itemRect,
        gradientRect: gradientRect,
        level: _focusedLevelOf(index),
        isPinned: true,
        restingShader: restingShader,
        activeShader: light.line,
        glowShader: light.glow,
      );
      if (_pausedOffscreen || (rows.alwaysGlows && !_sawConditionalGlow)) {
        _pausedOffscreen = false;
        if (rows.alwaysGlows) _sawConditionalGlow = true;
        syncGlow();
      }
    } finally {
      _inPaint = false;
      _pinnedLight.clear();
    }
  }

  /// Paints unpinned visible items and spacing gaps inside `_paintRows`.
  void paintVisibleUnpinned(
    Canvas canvas,
    Offset offset, {
    required double clipStart,
    required double clipEnd,
  }) {
    final itemCount = _sliver.itemCount;
    if (itemCount <= 0) {
      pauseForOffscreen();
      return;
    }

    // Determine visible index range (including one preceding item in case its
    // trailing spacing gap overlaps clipStart, e.g. just below a pinned
    // header).
    final scroll = _sliver.constraints.scrollOffset;
    final first = math.max(
      0,
      _sliver.firstItemIntersecting(scroll + clipStart) - 1,
    );
    final last = math.min(
      itemCount - 1,
      _sliver.lastItemIntersecting(scroll + clipEnd),
    );
    if (last < first) {
      if (_sliver.pinnedCount == 0) pauseForOffscreen();
      return;
    }
    _lastVisibleFirst = first;
    _lastVisibleLast = last;

    final rows = _startRows(first, last);
    _inPaint = true;
    try {
      _lightBranches(rows, offset);
      final sawConditionalGlow = _paintRows(
        canvas,
        offset,
        rows,
        first: first,
        last: last,
        clipStart: clipStart,
        clipEnd: clipEnd,
      );
      if (sawConditionalGlow != _sawConditionalGlow ||
          _pausedOffscreen ||
          (_guides.highlight?.alwaysGlowWhen != null &&
              !sawConditionalGlow &&
              (_glowController?.isAnimating ?? false) &&
              !_hasActiveGlowTarget)) {
        _sawConditionalGlow = sawConditionalGlow;
        _pausedOffscreen = false;
        syncGlow();
      }
    } finally {
      _inPaint = false;
      _activeLight.clearGlow();
      _hoverLight.clearGlow();
      _alwaysLight.clear();
    }
  }

  // Finds where the active and the hovered branch lie, and makes their
  // shaders once for all rows.
  void _lightBranches(MzTreeGuideRowPainter rows, Offset offset) {
    final hl = _guides.highlight;
    if (rows.activeSpan case final span?) {
      _locate(_activeLight, span, _guides.activeIndex!, offset);
      if (_guides.painter == null) {
        _shine(
          _activeLight,
          _activeLight.bounds!,
          isActive: true,
          glows: hl?.traceOnActive ?? false,
          anchorRatio: _activeLight.anchorRatio,
        );
      } else {
        _activeLight.clearLine();
      }
    } else {
      _activeLight.clear();
    }
    if (rows.hoveredSpan case final span?) {
      _locate(_hoverLight, span, _hoveredIndex!, offset);
      if (_guides.painter == null) {
        _shine(
          _hoverLight,
          _hoverLight.bounds!,
          isActive: false,
          glows: hl?.traceOnHover ?? false,
          anchorRatio: _hoverLight.anchorRatio,
        );
      } else {
        _hoverLight.clearLine();
      }
    } else {
      _hoverLight.clear();
    }
  }

  // Sets the bounds of the branch of items [span], and how far down them the
  // anchor of its item [target] is.
  void _locate(_BranchLight light, (int, int) span, int target, Offset offset) {
    final items = _sliver.items;
    final scroll = _sliver.constraints.scrollOffset;
    final (first, last) = span;
    final start = items.offsetAt(first) - scroll;
    final bounds = _placeRect(
      start,
      math.max(0, items.offsetAt(last) + items.extentAt(last) - scroll - start),
      items.crossOffsetOf(first),
      _sliver.constraints.crossAxisExtent,
      offset,
    );
    light.bounds = bounds;
    final length = _mainOf(bounds.size);
    if (length <= 0) return;
    final extent = items.extentAt(target);
    final item = _placeRect(
      items.offsetAt(target) - scroll,
      extent,
      0,
      0,
      offset,
    );
    final before = _isVertical
        ? item.top + (_guides.anchorY ?? extent * 0.5) - bounds.top
        : item.left + (_guides.anchorY ?? extent * 0.5) - bounds.left;
    light.anchorRatio = (before / length).clamp(0.0, 1.0);
  }

  // Paints the rows and the gaps after them, and tells whether one of them
  // always glows.
  bool _paintRows(
    Canvas canvas,
    Offset offset,
    MzTreeGuideRowPainter rows, {
    required int first,
    required int last,
    required double clipStart,
    required double clipEnd,
  }) {
    final items = _sliver.items;
    final scroll = _sliver.constraints.scrollOffset;
    final isBuiltIn = _guides.painter == null;
    final viewport = _viewportRect(offset);
    final restingShader = _restingShader = isBuiltIn
        ? rows.restingShaderFor(viewport)
        : null;
    var sawConditionalGlow = false;
    for (var i = first; i <= last; i++) {
      if (_sliver.skipEmpty(i) case final next when next > i) {
        i = next - 1;
        continue;
      }
      final info = _sliver.data.treeInfoOf(i);
      if (info == null || !_canPaintRow(info)) continue;
      rows.moveTo(i, info);
      if (rows.alwaysGlows && !sawConditionalGlow) {
        sawConditionalGlow = true;
        if (isBuiltIn) {
          _shine(_alwaysLight, viewport, isActive: true, glows: true);
        }
      }

      final child = _sliver.itemChildren[i];
      final isPinned = child != null && pdOf(child).isPinned;
      final isPlaced = child == null || isPinned || !_sliver.isLaidOut(child);
      final start =
          (isPlaced ? items.offsetAt(i) : pdOf(child).mainAxisOffset) - scroll;
      final extent = isPlaced ? items.extentAt(i) : _mainOf(child.size);
      final end = start + extent;
      final gap = i + 1 < _sliver.itemCount
          ? math.max<double>(0, items.offsetAt(i + 1) - scroll - end)
          : 0.0;
      // A pinned row paints itself; only the gap where it would be is left.
      if (isPinned ? gap <= 0 || end >= clipEnd : start >= clipEnd) continue;
      if (end + gap <= clipStart) continue;

      final branch = rows.followsActiveBranch
          ? _activeLight
          : rows.alwaysGlows
          ? _alwaysLight
          : (rows.isInHoveredBranch ? _hoverLight : null);
      final light = rows.hasActiveGuide
          ? _activeLight
          : rows.alwaysGlows
          ? _alwaysLight
          : (rows.hasHoveredGuide ? _hoverLight : null);
      rows.paint(
        canvas,
        isPlaced
            ? _placeRect(
                start,
                extent,
                items.crossOffsetOf(i),
                items.crossExtentOf(i),
                offset,
              )
            : _childRect(child, offset),
        nextGap: gap,
        branchRect: branch?.bounds,
        glowAnchorRatio: branch?.anchorRatio ?? 0.5,
        gradientRect: viewport,
        level: _focusedLevelOf(i),
        restingShader: restingShader,
        activeShader:
            light?.line ?? (rows.alwaysGlows ? _alwaysLight.line : null),
        glowShader:
            branch?.glow ??
            light?.glow ??
            (rows.alwaysGlows ? _alwaysLight.glow : null),
      );
    }
    return sawConditionalGlow;
  }
}

/// Where a highlighted branch lies in this paint, and the shaders of its
/// lines and glow.
final class _BranchLight {
  Rect? bounds;
  double anchorRatio = 0.5;
  Shader? line;
  Gradient? _lineGradient;
  Rect? _lineBounds;
  TextDirection? _lineTextDirection;
  Shader? glow;

  Shader? lineShaderFor(
    Gradient? gradient,
    Rect rect,
    TextDirection textDirection,
  ) {
    if (gradient == null || rect.isEmpty) {
      clearLine();
      return null;
    }
    if (_lineGradient == gradient &&
        _lineBounds == rect &&
        _lineTextDirection == textDirection) {
      return line;
    }
    clearLine();
    final shader = gradient.createShader(rect, textDirection: textDirection);
    _lineGradient = gradient;
    _lineBounds = rect;
    _lineTextDirection = textDirection;
    return line = shader;
  }

  void clearLine() {
    line?.dispose();
    line = null;
    _lineGradient = null;
    _lineBounds = null;
    _lineTextDirection = null;
  }

  void clearGlow() {
    glow?.dispose();
    glow = null;
  }

  void clear() {
    clearLine();
    clearGlow();
    bounds = null;
    anchorRatio = 0.5;
  }
}

class _GuideTapGestureRecognizer extends TapGestureRecognizer {
  _GuideTapGestureRecognizer(this._controller);
  final MzSliverTreeGuidesController _controller;

  @override
  void rejectGesture(int pointer) {
    super.rejectGesture(pointer);
    _clearIfPrimary(pointer);
  }

  @override
  void handleNonAllowedPointer(PointerDownEvent event) {
    super.handleNonAllowedPointer(event);
    _clearIfPrimary(event.pointer);
  }

  void _clearIfPrimary(int pointer) {
    if (_controller._primaryTapPointer == pointer) {
      _controller._clearTapCandidate();
    }
  }
}

class _TreeGuideHitEntry extends HitTestEntry<HitTestTarget> {
  _TreeGuideHitEntry(super.target, this.index, this.level);
  final int index;
  final int? level;
}

class _GuideCellHoverTarget
    with Diagnosticable
    implements HitTestTarget, MouseTrackerAnnotation {
  _GuideCellHoverTarget(this._controller, this.index, this.level);
  final MzSliverTreeGuidesController _controller;
  final int index;
  final int? level;

  @override
  void handleEvent(PointerEvent event, HitTestEntry entry) {}

  @override
  MouseCursor get cursor => MouseCursor.defer;

  @override
  PointerEnterEventListener? get onEnter =>
      (_) => _controller._onHover(index, level);

  @override
  PointerExitEventListener? get onExit => null;

  @override
  bool get validForMouseTracker => _controller._attached;
}

class _GuideHoverTarget
    with Diagnosticable
    implements HitTestTarget, MouseTrackerAnnotation {
  _GuideHoverTarget(this._controller);
  final MzSliverTreeGuidesController _controller;

  @override
  void handleEvent(PointerEvent event, HitTestEntry entry) {
    if (event is PointerHoverEvent &&
        event.kind == PointerDeviceKind.mouse &&
        entry is _TreeGuideHitEntry) {
      _controller._onHover(entry.index, entry.level);
    }
  }

  @override
  MouseCursor get cursor => MouseCursor.defer;

  @override
  PointerEnterEventListener? get onEnter => null;

  @override
  PointerExitEventListener? get onExit =>
      (_) => _controller._onExit();

  @override
  bool get validForMouseTracker => _controller._attached;
}

class _GuideRailTarget
    with Diagnosticable
    implements HitTestTarget, MouseTrackerAnnotation {
  _GuideRailTarget(this._controller);
  final MzSliverTreeGuidesController _controller;

  @override
  void handleEvent(PointerEvent event, HitTestEntry entry) {
    if (event is PointerDownEvent && entry is _TreeGuideHitEntry) {
      _controller._onRailPointerDown(event, entry.index, entry.level);
    }
  }

  @override
  MouseCursor get cursor => _controller.guides.onGuideTap != null
      ? SystemMouseCursors.click
      : MouseCursor.defer;

  @override
  PointerEnterEventListener? get onEnter => null;

  @override
  PointerExitEventListener? get onExit => null;

  @override
  bool get validForMouseTracker =>
      _controller._attached && _controller.guides.onGuideTap != null;
}
