// ignore_for_file: cascade_invocations

import 'dart:math' as math;

import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';
import 'package:mz_slivers/src/render/render_parent_data.dart';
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

  final Paint _linePaint = Paint();
  final Paint _glowPaint = Paint();
  final Path _scratchPath = Path();
  final MzMutableTreeGuideInput _rowInput = MzMutableTreeGuideInput();

  List<int> _hoverBits = <int>[];
  List<int> _activeBits = <int>[];
  final List<int> _pinnedHoverBits = List<int>.filled(1, 0);
  final List<int> _pinnedActiveBits = List<int>.filled(1, 0);

  Shader? _cachedRestingShader;
  Gradient? _cachedRestingGradient;
  Rect? _cachedRestingRect;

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
  bool _inPaint = false;
  bool _isRepeating = false;
  bool _pausedOffscreen = false;
  bool _sawConditionalGlow = false;

  MzTreeGuides get guides => _guides;

  @visibleForTesting
  Shader? get debugCachedRestingShader => _cachedRestingShader;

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
    if (old.highlight?.blurRadius != next.highlight?.blurRadius) {
      _glowPaint.maskFilter = null;
    }
    if (old.gradient != next.gradient || next.painter != null) {
      _disposeRestingShader();
    }

    if (!identical(old.repaint, next.repaint)) {
      _syncRepaintListener();
    }
    if (next.onGuideTap == null) {
      _disposeTapRecognizer();
    }
    if (!next.needsPointerHitTesting) {
      _clearHoverDeferred(old.onGuideHover);
    }
    final activeChanged =
        (old.activeIndex != next.activeIndex ||
            old.activeLevel != next.activeLevel) &&
        next.activeIndex != null;
    final hlChanged = old.highlight != next.highlight;
    _syncGlowController(restartSweep: activeChanged || hlChanged);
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
    _syncGlowController();
  }

  void detach() {
    _attached = false;
    _repaintListenable?.removeListener(_onExternalRepaint);
    _repaintListenable = null;
    _glowController?.stop();
    _isRepeating = false;
    _disposeTapRecognizer();
    _linePaint.shader = null;
    _glowPaint.shader = null;
    _disposeRestingShader();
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
    _syncGlowController();
  }

  void _clearHoverDeferred(MzTreeGuideHoverCallback? callback) {
    if (_hoveredIndex == null && _hoveredLevel == null) return;
    _hoveredIndex = null;
    _hoveredLevel = null;
    _cellHoverTarget = null;
    if (callback == null) return;
    final scheduled = _pendingHoverExit != null;
    _pendingHoverExit = callback;
    if (!scheduled) {
      SchedulerBinding.instance.addPostFrameCallback(_flushDeferredHoverExit);
    }
  }

  void _flushDeferredHoverExit(Duration _) {
    final cb = _pendingHoverExit;
    _pendingHoverExit = null;
    if (cb != null && _hoveredIndex == null && _hoveredLevel == null) {
      cb(null, null);
    }
  }

  void dispose() {
    _attached = false;
    _repaintListenable?.removeListener(_onExternalRepaint);
    _repaintListenable = null;
    _glowController?.dispose();
    _glowController = null;
    _isRepeating = false;
    _disposeTapRecognizer();
    _linePaint.shader = null;
    _glowPaint.shader = null;
    _disposeRestingShader();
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

  Shader? _resolveRestingShader(Rect rect) {
    final grad = _guides.gradient;
    if (grad == null || rect.isEmpty) {
      _disposeRestingShader();
      return null;
    }
    if (_cachedRestingShader != null &&
        _cachedRestingGradient == grad &&
        _cachedRestingRect == rect) {
      return _cachedRestingShader;
    }
    _disposeRestingShader();
    final shader = grad.createShader(rect);
    _cachedRestingShader = shader;
    _cachedRestingGradient = grad;
    _cachedRestingRect = rect;
    return shader;
  }

  void _disposeRestingShader() {
    if (_cachedRestingShader case final old?) {
      if (identical(_linePaint.shader, old)) _linePaint.shader = null;
      if (identical(_glowPaint.shader, old)) _glowPaint.shader = null;
      old.dispose();
      _cachedRestingShader = null;
      _cachedRestingGradient = null;
      _cachedRestingRect = null;
    }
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

  void _syncGlowController({bool restartSweep = false}) {
    final hl = _guides.highlight;
    final hasAlways = hl != null && _hasConditionalGlowTarget;
    final hasInteraction = _hasActiveGlowTarget;
    final reduceMotion = RendererBinding
        .instance
        .platformDispatcher
        .accessibilityFeatures
        .disableAnimations;
    if (!_attached ||
        _pausedOffscreen ||
        reduceMotion ||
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
    final ctrl = _glowController;
    if (hl == null) return 0;
    if (ctrl == null) {
      return RendererBinding
              .instance
              .platformDispatcher
              .accessibilityFeatures
              .disableAnimations
          ? 1.0
          : 0;
    }
    return hl.curve.transform(ctrl.value);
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
    final size = child.size;
    final childExt = isVertical ? size.height : size.width;
    final origin =
        paintOrigin(
          axis,
          ext,
          pd.mainAxisOffset - scroll,
          childExt,
          pd.crossAxisOffset,
        ) +
        (_sliver.transitionActive
            ? _sliver.transitionOffset(child)
            : Offset.zero) +
        Offset(pd.paintedDisplacementDx, pd.paintedDisplacementDy);
    final rect = origin & size;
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
    _pendingHoverExit = null;
    if (index < 0 || index >= _sliver.itemCount) return;
    if (_hoveredIndex == index && _hoveredLevel == level) return;
    _hoveredIndex = index;
    _hoveredLevel = level;
    _guides.onGuideHover?.call(index, level);
    if (_guides.highlight != null) {
      _syncGlowController(restartSweep: _guides.highlight!.traceOnHover);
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
    _pendingHoverExit = null;
    if (_hoveredIndex == null && _hoveredLevel == null) return;
    _hoveredIndex = null;
    _hoveredLevel = null;
    _cellHoverTarget = null;
    _guides.onGuideHover?.call(null, null);
    _syncGlowController();
    _sliver.markNeedsPaint();
  }

  void _onRailPointerDown(PointerDownEvent event, int index, int? level) {
    if (!_attached || _guides.onGuideTap == null || level == null) return;
    if (_primaryTapPointer != null) return;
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

  /// Paints guides for a single item (used for pinned headers/footers inside
  /// their pinned clip/corner clip).
  void paintPinnedChild(Canvas canvas, Offset offset, RenderBox child) {
    final pd = pdOf(child);
    final index = pd.itemIndex;
    final info = _sliver.data.treeInfoOf(index);
    if (info == null) return;

    final itemCount = _sliver.itemCount;
    final axis = _sliver.paintAxisDirection;
    final isReversed = axis == AxisDirection.up || axis == AxisDirection.left;
    final constraintsAxis = _sliver.constraints.axis;
    final isVertical = constraintsAxis == Axis.vertical;
    final size = child.size;
    final ext = isVertical ? size.height : size.width;
    final origin =
        paintOrigin(
          axis,
          _sliver.geometry!.paintExtent,
          pd.mainAxisOffset - _sliver.constraints.scrollOffset,
          ext,
          pd.crossAxisOffset,
          offset,
        ) +
        (_sliver.transitionActive
            ? _sliver.transitionOffset(child)
            : Offset.zero) +
        Offset(pd.paintedDisplacementDx, pd.paintedDisplacementDy);
    final itemRect = origin & size;

    final prevInfo = index > 0 ? _sliver.data.treeInfoOf(index - 1) : null;
    final nextInfo = index + 1 < itemCount
        ? _sliver.data.treeInfoOf(index + 1)
        : null;

    var bits = 0;
    final hl = _guides.highlight;
    final useHover =
        hl == null ||
        hl.traceOnHover ||
        _guides.hoverColor != null ||
        _guides.hoverGradient != null ||
        _guides.hoverStrokeWidth != null;
    final useActive =
        hl == null ||
        hl.traceOnActive ||
        _guides.activeColor != null ||
        _guides.activeGradient != null ||
        _guides.activeStrokeWidth != null;
    _pinnedHoverBits[0] = 0;
    _pinnedActiveBits[0] = 0;
    if (useHover && _hoveredIndex != null) {
      MzTreeGuides.computeBranchBits(
        itemCount: itemCount,
        rangeStart: index,
        rangeEnd: index,
        treeInfoAt: _sliver.data.treeInfoOf,
        targetIndex: _hoveredIndex,
        targetLevel: _hoveredLevel,
        style: _guides.style,
        outBits: _pinnedHoverBits,
      );
      bits |= _pinnedHoverBits[0];
    }
    if (useActive && _guides.activeIndex != null) {
      MzTreeGuides.computeBranchBits(
        itemCount: itemCount,
        rangeStart: index,
        rangeEnd: index,
        treeInfoAt: _sliver.data.treeInfoOf,
        targetIndex: _guides.activeIndex,
        targetLevel: _guides.activeLevel,
        style: _guides.style,
        outBits: _pinnedActiveBits,
      );
      bits |= _pinnedActiveBits[0];
    }
    final condGlow = hl?.alwaysGlowWhen?.call(index, info) ?? false;
    if (condGlow) {
      bits |= _selfLevelBits(info, _guides.style);
    }

    final paintExt = _sliver.geometry?.paintExtent ?? 0.0;
    final crossExtent = _sliver.constraints.crossAxisExtent;
    final gradRect = paintExt > 0
        ? (isVertical
              ? Rect.fromLTWH(offset.dx, offset.dy, crossExtent, paintExt)
              : Rect.fromLTWH(offset.dx, offset.dy, paintExt, crossExtent))
        : itemRect;

    final isBranchActive =
        _pinnedActiveBits[0] != 0 || _guides.activeIndex == index || condGlow;
    final isBranchHovered = _pinnedHoverBits[0] != 0 || _hoveredIndex == index;
    final glowProgress = _glowProgress;
    final indent = _guides.effectiveIndent();

    _inPaint = true;
    try {
      if (_guides.painter case final custom?) {
        final focusedLevel =
            (_hoveredIndex == index ? _hoveredLevel : null) ??
            (_guides.activeIndex == index ? _guides.activeLevel : null) ??
            -1;
        final details = MzTreeGuideDetails(
          index: index,
          info: info,
          itemRect: itemRect,
          gutterRect: itemRect,
          guides: _guides,
          level: focusedLevel,
          previousInfo: prevInfo,
          nextInfo: nextInfo,
          hoveredIndex: _hoveredIndex,
          hoveredLevel: _hoveredLevel,
          activeIndex: _guides.activeIndex,
          activeLevel: _guides.activeLevel,
          glowProgress: glowProgress,
          glowDirection: hl?.direction,
          isHovered: _hoveredIndex == index,
          isActive: _guides.activeIndex == index,
          isBranchHovered: isBranchHovered,
          isBranchActive: isBranchActive,
          textDirection: _sliver.textDirection,
          axis: constraintsAxis,
          isReversed: isReversed,
          indent: indent,
          startIndent: _guides.startIndent,
          anchorX: _guides.anchorX,
          anchorY: _guides.anchorY,
          anchorGap: _guides.anchorGap,
          branchRect: itemRect,
          gradientRect: gradRect,
          highlightedLevelBits: bits,
          isPinned: true,
        );
        custom(canvas, itemRect, details);
      } else {
        final restingShader = _resolveRestingShader(gradRect);
        final isActiveHot =
            _pinnedActiveBits[0] != 0 ||
            _guides.activeIndex == index ||
            condGlow;
        final isHoverHot =
            !isActiveHot &&
            (_pinnedHoverBits[0] != 0 || _hoveredIndex == index);
        final shaders = (isActiveHot || isHoverHot)
            ? MzTreeGuides.buildBranchShaders(
                branchBounds: itemRect,
                highlight: isActiveHot
                    ? (condGlow || (hl != null && hl.traceOnActive) ? hl : null)
                    : (hl != null && hl.traceOnHover ? hl : null),
                glowProgress: glowProgress,
                anchorRatio: 0.5,
                axis: constraintsAxis,
                isReversed: isReversed,
                baseColor: isActiveHot
                    ? (_guides.activeColor ?? _guides.color)
                    : (_guides.hoverColor ?? _guides.color),
                activeGradient: isActiveHot
                    ? _guides.activeGradient
                    : _guides.hoverGradient,
              )
            : (activeShader: null, glowShader: null);
        _populateRowInput(
          index: index,
          info: info,
          itemRect: itemRect,
          nextGap: 0,
          nextInfo: nextInfo,
          glowProgress: glowProgress,
          glowAnchorRatio: 0.5,
          isBranchHovered: isBranchHovered,
          isBranchActive: isBranchActive,
          textDirection: _sliver.textDirection,
          axis: constraintsAxis,
          isReversed: isReversed,
          indent: indent,
          branchRect: itemRect,
          highlightedLevelBits: bits,
        );
        try {
          _guides.paintRowInputWithScratch(
            canvas: canvas,
            gutterRect: itemRect,
            details: _rowInput,
            linePaint: _linePaint,
            glowPaint: _glowPaint,
            scratchPath: _scratchPath,
            restingShader: restingShader,
            glowShader: shaders.glowShader,
            activeShader: shaders.activeShader,
          );
        } finally {
          _linePaint.shader = null;
          _glowPaint.shader = null;
          shaders.activeShader?.dispose();
          shaders.glowShader?.dispose();
        }
      }
      if (_pausedOffscreen || (condGlow && !_sawConditionalGlow)) {
        _pausedOffscreen = false;
        if (condGlow) _sawConditionalGlow = true;
        _syncGlowController();
      }
    } finally {
      _inPaint = false;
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

    final axis = _sliver.paintAxisDirection;
    final isReversed = axis == AxisDirection.up || axis == AxisDirection.left;
    final constraintsAxis = _sliver.constraints.axis;
    final isVertical = constraintsAxis == Axis.vertical;
    final scroll = _sliver.constraints.scrollOffset;
    final ext = _sliver.geometry!.paintExtent;
    final textDirection = _sliver.textDirection;
    final treeInfoAt = _sliver.data.treeInfoOf;
    final indent = _guides.effectiveIndent();

    // Determine visible index range (including one preceding item in case its
    // trailing spacing gap overlaps clipStart, e.g. just below a pinned
    // header).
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

    final spanCount = last - first + 1;
    if (_hoverBits.length < spanCount) {
      _hoverBits = List<int>.filled(spanCount, 0);
    }
    if (_activeBits.length < spanCount) {
      _activeBits = List<int>.filled(spanCount, 0);
    }
    _hoverBits.fillRange(0, spanCount, 0);
    _activeBits.fillRange(0, spanCount, 0);

    final hl = _guides.highlight;
    final useHover =
        hl == null ||
        hl.traceOnHover ||
        _guides.hoverColor != null ||
        _guides.hoverGradient != null ||
        _guides.hoverStrokeWidth != null;
    final useActive =
        hl == null ||
        hl.traceOnActive ||
        _guides.activeColor != null ||
        _guides.activeGradient != null ||
        _guides.activeStrokeWidth != null;

    final hoverSpan = useHover && _hoveredIndex != null
        ? MzTreeGuides.computeBranchBits(
            itemCount: itemCount,
            rangeStart: first,
            rangeEnd: last,
            treeInfoAt: treeInfoAt,
            targetIndex: _hoveredIndex,
            targetLevel: _hoveredLevel,
            style: _guides.style,
            outBits: _hoverBits,
          )
        : null;

    final activeSpan = useActive && _guides.activeIndex != null
        ? MzTreeGuides.computeBranchBits(
            itemCount: itemCount,
            rangeStart: first,
            rangeEnd: last,
            treeInfoAt: treeInfoAt,
            targetIndex: _guides.activeIndex,
            targetLevel: _guides.activeLevel,
            style: _guides.style,
            outBits: _activeBits,
          )
        : null;

    Rect? branchBoundsForSpan((int, int)? span) {
      if (span == null) return null;
      final (s, e) = span;
      final topMain = _sliver.items.offsetAt(s) - scroll;
      final spanMain = math.max<double>(
        0,
        _sliver.items.offsetAt(e) +
            _sliver.items.extentAt(e) -
            scroll -
            topMain,
      );
      final originStart = paintOrigin(
        axis,
        ext,
        topMain,
        spanMain,
        _sliver.items.crossOffsetOf(s),
        offset,
      );
      final cross = _sliver.constraints.crossAxisExtent;
      return isVertical
          ? Rect.fromLTWH(originStart.dx, originStart.dy, cross, spanMain)
          : Rect.fromLTWH(originStart.dx, originStart.dy, spanMain, cross);
    }

    final hoverBounds = branchBoundsForSpan(hoverSpan);
    final activeBounds = branchBoundsForSpan(activeSpan);
    final activeAnchorRatio = _anchorRatioFor(
      _guides.activeIndex,
      activeSpan,
      axis,
      ext,
      scroll,
      activeBounds,
      offset,
      isVertical,
    );
    final hoverAnchorRatio = _anchorRatioFor(
      _hoveredIndex,
      hoverSpan,
      axis,
      ext,
      scroll,
      hoverBounds,
      offset,
      isVertical,
    );

    final transition = _sliver.transitionActive;
    final hasCustom = _guides.painter != null;
    final isThread = _guides.style == MzTreeGuideStyle.thread;
    final crossExtent = _sliver.constraints.crossAxisExtent;
    final viewportRect = isVertical
        ? Rect.fromLTWH(offset.dx, offset.dy, crossExtent, ext)
        : Rect.fromLTWH(offset.dx, offset.dy, ext, crossExtent);
    final glowProgress = _glowProgress;

    Shader? activeBranchShader;
    Shader? activeGlowShader;
    Shader? hoverBranchShader;
    Shader? hoverGlowShader;
    Shader? condBranchShader;
    Shader? condGlowShader;
    var condShadersBuilt = false;
    var sawConditionalGlow = false;

    _inPaint = true;
    try {
      if (!hasCustom && activeBounds != null) {
        final res = MzTreeGuides.buildBranchShaders(
          branchBounds: activeBounds,
          highlight: hl != null && hl.traceOnActive ? hl : null,
          glowProgress: glowProgress,
          anchorRatio: activeAnchorRatio,
          axis: constraintsAxis,
          isReversed: isReversed,
          baseColor: _guides.activeColor ?? _guides.color,
          activeGradient: _guides.activeGradient,
        );
        activeBranchShader = res.activeShader;
        activeGlowShader = res.glowShader;
      }

      if (!hasCustom && hoverBounds != null) {
        final res = MzTreeGuides.buildBranchShaders(
          branchBounds: hoverBounds,
          highlight: hl != null && hl.traceOnHover ? hl : null,
          glowProgress: glowProgress,
          anchorRatio: hoverAnchorRatio,
          axis: constraintsAxis,
          isReversed: isReversed,
          baseColor: _guides.hoverColor ?? _guides.color,
          activeGradient: _guides.hoverGradient,
        );
        hoverBranchShader = res.activeShader;
        hoverGlowShader = res.glowShader;
      }

      final restingShader = hasCustom
          ? null
          : _resolveRestingShader(viewportRect);
      final condPredicate = hl?.alwaysGlowWhen;

      void ensureCondShaders() {
        if (condShadersBuilt || hasCustom || hl == null) return;
        condShadersBuilt = true;
        final res = MzTreeGuides.buildBranchShaders(
          branchBounds: viewportRect,
          highlight: hl,
          glowProgress: glowProgress,
          anchorRatio: 0.5,
          axis: constraintsAxis,
          isReversed: isReversed,
          baseColor: _guides.activeColor ?? _guides.color,
          activeGradient: _guides.activeGradient,
        );
        condBranchShader = res.activeShader;
        condGlowShader = res.glowShader;
      }

      for (var i = first; i <= last; i++) {
        if (_sliver.skipEmpty(i) case final next when next > i) {
          i = next - 1;
          continue;
        }
        final info = treeInfoAt(i);
        if (info == null) continue;
        if (!hasCustom &&
            !isThread &&
            info.depth <= 0 &&
            !info.connectsToNext) {
          continue;
        }
        final isCondGlow = condPredicate != null && condPredicate(i, info);
        if (isCondGlow) {
          sawConditionalGlow = true;
          ensureCondShaders();
        }
        final child = _sliver.itemChildren[i];
        if (child != null && pdOf(child).isPinned) {
          if (i + 1 < itemCount) {
            final nextNaturalTop = _sliver.items.offsetAt(i + 1) - scroll;
            final naturalBottom =
                _sliver.items.offsetAt(i) + _sliver.items.extentAt(i) - scroll;
            final naturalGap = math.max<double>(
              0,
              nextNaturalTop - naturalBottom,
            );
            if (naturalGap > 0 &&
                nextNaturalTop > clipStart &&
                naturalBottom < clipEnd) {
              final gapOrigin = paintOrigin(
                axis,
                ext,
                naturalBottom - _sliver.items.extentAt(i),
                _sliver.items.extentAt(i),
                _sliver.items.crossOffsetOf(i),
                offset,
              );
              final gapCross = _sliver.items.crossExtentOf(i);
              final synthRect = isVertical
                  ? Rect.fromLTWH(
                      gapOrigin.dx,
                      gapOrigin.dy,
                      gapCross,
                      _sliver.items.extentAt(i),
                    )
                  : Rect.fromLTWH(
                      gapOrigin.dx,
                      gapOrigin.dy,
                      _sliver.items.extentAt(i),
                      gapCross,
                    );
              _paintItem(
                canvas: canvas,
                index: i,
                itemRect: synthRect,
                nextGap: naturalGap,
                first: first,
                itemCount: itemCount,
                info: info,
                indent: indent,
                treeInfoAt: treeInfoAt,
                constraintsAxis: constraintsAxis,
                isReversed: isReversed,
                textDirection: textDirection,
                hl: hl,
                glowProgress: glowProgress,
                activeBounds: activeBounds,
                hoverBounds: hoverBounds,
                activeBranchShader: activeBranchShader,
                activeGlowShader: activeGlowShader,
                hoverBranchShader: hoverBranchShader,
                hoverGlowShader: hoverGlowShader,
                restingShader: restingShader,
                viewportRect: viewportRect,
                activeAnchorRatio: activeAnchorRatio,
                hoverAnchorRatio: hoverAnchorRatio,
                isCondGlow: isCondGlow,
                condBranchShader: condBranchShader,
                condGlowShader: condGlowShader,
              );
            }
          }
          continue;
        }

        Rect itemRect;
        double mainStart;
        double itemExt;
        if (child != null && _sliver.isLaidOut(child)) {
          final pd = pdOf(child);
          final size = child.size;
          itemExt = isVertical ? size.height : size.width;
          mainStart = pd.mainAxisOffset - scroll;
          final origin =
              paintOrigin(
                axis,
                ext,
                mainStart,
                itemExt,
                pd.crossAxisOffset,
                offset,
              ) +
              (transition ? _sliver.transitionOffset(child) : Offset.zero) +
              Offset(pd.paintedDisplacementDx, pd.paintedDisplacementDy);
          itemRect = origin & size;
        } else {
          itemExt = _sliver.items.extentAt(i);
          mainStart = _sliver.items.offsetAt(i) - scroll;
          final origin = paintOrigin(
            axis,
            ext,
            mainStart,
            itemExt,
            _sliver.items.crossOffsetOf(i),
            offset,
          );
          final cross = _sliver.items.crossExtentOf(i);
          itemRect = isVertical
              ? Rect.fromLTWH(origin.dx, origin.dy, cross, itemExt)
              : Rect.fromLTWH(origin.dx, origin.dy, itemExt, cross);
        }

        var nextGap = 0.0;
        if (i + 1 < itemCount) {
          final nextOffset = _sliver.items.offsetAt(i + 1) - scroll;
          nextGap = math.max<double>(0, nextOffset - (mainStart + itemExt));
        }

        if (mainStart + itemExt + nextGap <= clipStart ||
            mainStart >= clipEnd) {
          continue;
        }

        _paintItem(
          canvas: canvas,
          index: i,
          itemRect: itemRect,
          nextGap: nextGap,
          first: first,
          itemCount: itemCount,
          info: info,
          indent: indent,
          treeInfoAt: treeInfoAt,
          constraintsAxis: constraintsAxis,
          isReversed: isReversed,
          textDirection: textDirection,
          hl: hl,
          glowProgress: glowProgress,
          activeBounds: activeBounds,
          hoverBounds: hoverBounds,
          activeBranchShader: activeBranchShader,
          activeGlowShader: activeGlowShader,
          hoverBranchShader: hoverBranchShader,
          hoverGlowShader: hoverGlowShader,
          restingShader: restingShader,
          viewportRect: viewportRect,
          activeAnchorRatio: activeAnchorRatio,
          hoverAnchorRatio: hoverAnchorRatio,
          isCondGlow: isCondGlow,
          condBranchShader: condBranchShader,
          condGlowShader: condGlowShader,
        );
      }

      if (sawConditionalGlow != _sawConditionalGlow ||
          _pausedOffscreen ||
          (condPredicate != null &&
              !sawConditionalGlow &&
              (_glowController?.isAnimating ?? false) &&
              !_hasActiveGlowTarget)) {
        _sawConditionalGlow = sawConditionalGlow;
        _pausedOffscreen = false;
        _syncGlowController();
      }
    } finally {
      _inPaint = false;
      _linePaint.shader = null;
      _glowPaint.shader = null;
      activeBranchShader?.dispose();
      activeGlowShader?.dispose();
      hoverBranchShader?.dispose();
      hoverGlowShader?.dispose();
      condBranchShader?.dispose();
      condGlowShader?.dispose();
    }
  }

  double _anchorRatioFor(
    int? targetIndex,
    (int, int)? span,
    AxisDirection axis,
    double ext,
    double scroll,
    Rect? bounds,
    Offset offset,
    bool isVertical,
  ) {
    if (targetIndex == null || span == null || bounds == null) return 0.5;
    final itemExt = _sliver.items.extentAt(targetIndex);
    final top = _sliver.items.offsetAt(targetIndex) - scroll;
    final itemOrigin = paintOrigin(axis, ext, top, itemExt, 0, offset);
    final itemStart = isVertical ? itemOrigin.dy : itemOrigin.dx;
    final itemMid = itemStart + (_guides.anchorY ?? itemExt * 0.5);
    final bTop = isVertical ? bounds.top : bounds.left;
    final bLen = isVertical ? bounds.height : bounds.width;
    if (bLen <= 0) return 0.5;
    return ((itemMid - bTop) / bLen).clamp(0.0, 1.0);
  }

  void _populateRowInput({
    required int index,
    required MzTreeItemInfo info,
    required Rect itemRect,
    required double nextGap,
    required MzTreeItemInfo? nextInfo,
    required double glowProgress,
    required double glowAnchorRatio,
    required bool isBranchHovered,
    required bool isBranchActive,
    required TextDirection textDirection,
    required Axis axis,
    required bool isReversed,
    required double indent,
    required Rect? branchRect,
    required int highlightedLevelBits,
  }) {
    _rowInput
      ..index = index
      ..info = info
      ..itemRect = itemRect
      ..gutterRect = itemRect
      ..guides = _guides
      ..nextGap = nextGap
      ..nextInfo = nextInfo
      ..hoveredIndex = _hoveredIndex
      ..hoveredLevel = _hoveredLevel
      ..activeIndex = _guides.activeIndex
      ..activeLevel = _guides.activeLevel
      ..glowProgress = glowProgress
      ..glowAnchorRatio = glowAnchorRatio
      ..isBranchHovered = isBranchHovered
      ..isBranchActive = isBranchActive
      ..textDirection = textDirection
      ..axis = axis
      ..isReversed = isReversed
      ..indent = indent
      ..startIndent = _guides.startIndent
      ..anchorX = _guides.anchorX
      ..anchorY = _guides.anchorY
      ..anchorGap = _guides.anchorGap
      ..branchRect = branchRect
      ..highlightedLevelBits = highlightedLevelBits;
  }

  static int _selfLevelBits(MzTreeItemInfo info, MzTreeGuideStyle style) {
    if (style == MzTreeGuideStyle.thread) {
      return info.depth < 30 ? (1 << info.depth) : 0;
    }
    if (info.depth <= 0) {
      return info.connectsToNext ? 1 : 0;
    }
    if (style == MzTreeGuideStyle.rail) {
      var bits = 0;
      final limit = math.min(info.depth, 30);
      for (var l = 0; l < limit; l++) {
        bits |= 1 << l;
      }
      return bits;
    }
    final branchLevel = info.depth - 1;
    return branchLevel < 30 ? (1 << branchLevel) : 0;
  }

  void _paintItem({
    required Canvas canvas,
    required int index,
    required Rect itemRect,
    required double nextGap,
    required int first,
    required int itemCount,
    required MzTreeItemInfo info,
    required double indent,
    required MzTreeItemInfo? Function(int) treeInfoAt,
    required Axis constraintsAxis,
    required bool isReversed,
    required TextDirection textDirection,
    required MzTreeGuideHighlight? hl,
    required double glowProgress,
    required Rect? activeBounds,
    required Rect? hoverBounds,
    required Shader? activeBranchShader,
    required Shader? activeGlowShader,
    required Shader? hoverBranchShader,
    required Shader? hoverGlowShader,
    required Shader? restingShader,
    required Rect viewportRect,
    required double activeAnchorRatio,
    required double hoverAnchorRatio,
    required bool isCondGlow,
    required Shader? condBranchShader,
    required Shader? condGlowShader,
  }) {
    final slot = index - first;
    final hBits = _hoverBits[slot];
    final aBits = _activeBits[slot];
    final cBits = isCondGlow ? _selfLevelBits(info, _guides.style) : 0;
    final bits = hBits | aBits | cBits;

    final isItemActive = aBits != 0 || _guides.activeIndex == index;
    final isItemHovered = hBits != 0 || _hoveredIndex == index;
    final branchBounds = isItemActive && (hl?.traceOnActive ?? false)
        ? (activeBounds ?? itemRect)
        : (isItemHovered ? (hoverBounds ?? itemRect) : itemRect);
    final glowAnchor = isItemActive && (hl?.traceOnActive ?? false)
        ? activeAnchorRatio
        : (isItemHovered ? hoverAnchorRatio : 0.5);
    final hasCustom = _guides.painter != null;
    final isThread = _guides.style == MzTreeGuideStyle.thread;
    final needNext = hasCustom || isThread || nextGap > 0;
    final nextInfo = needNext && index + 1 < itemCount
        ? treeInfoAt(index + 1)
        : null;

    if (_guides.painter case final custom?) {
      final focusedLevel =
          (_hoveredIndex == index ? _hoveredLevel : null) ??
          (_guides.activeIndex == index ? _guides.activeLevel : null) ??
          -1;
      final details = MzTreeGuideDetails(
        index: index,
        info: info,
        itemRect: itemRect,
        gutterRect: itemRect,
        guides: _guides,
        level: focusedLevel,
        nextGap: nextGap,
        previousInfo: index > 0 ? treeInfoAt(index - 1) : null,
        nextInfo: nextInfo,
        hoveredIndex: _hoveredIndex,
        hoveredLevel: _hoveredLevel,
        activeIndex: _guides.activeIndex,
        activeLevel: _guides.activeLevel,
        glowProgress: glowProgress,
        glowDirection: hl?.direction,
        glowAnchorRatio: glowAnchor,
        isHovered: _hoveredIndex == index,
        isActive: _guides.activeIndex == index,
        isBranchHovered: isItemHovered,
        isBranchActive: isItemActive || isCondGlow,
        textDirection: textDirection,
        axis: constraintsAxis,
        isReversed: isReversed,
        indent: indent,
        startIndent: _guides.startIndent,
        anchorX: _guides.anchorX,
        anchorY: _guides.anchorY,
        anchorGap: _guides.anchorGap,
        branchRect: branchBounds,
        gradientRect: viewportRect,
        highlightedLevelBits: bits,
      );
      custom(canvas, itemRect, details);
      return;
    }

    _populateRowInput(
      index: index,
      info: info,
      itemRect: itemRect,
      nextGap: nextGap,
      nextInfo: nextInfo,
      glowProgress: glowProgress,
      glowAnchorRatio: glowAnchor,
      isBranchHovered: isItemHovered,
      isBranchActive: isItemActive || isCondGlow,
      textDirection: textDirection,
      axis: constraintsAxis,
      isReversed: isReversed,
      indent: indent,
      branchRect: branchBounds,
      highlightedLevelBits: bits,
    );

    final useActive = aBits != 0;
    final useHover = !useActive && hBits != 0;
    final activeShader = useActive
        ? activeBranchShader
        : (useHover ? hoverBranchShader : condBranchShader);
    final glowShader = useActive
        ? activeGlowShader
        : (useHover ? hoverGlowShader : condGlowShader);

    _guides.paintRowInputWithScratch(
      canvas: canvas,
      gutterRect: itemRect,
      details: _rowInput,
      linePaint: _linePaint,
      glowPaint: _glowPaint,
      scratchPath: _scratchPath,
      restingShader: restingShader,
      glowShader: glowShader,
      activeShader: activeShader,
    );
  }
}

class _GuideTapGestureRecognizer extends TapGestureRecognizer {
  _GuideTapGestureRecognizer(this._controller);
  final MzSliverTreeGuidesController _controller;

  @override
  void rejectGesture(int pointer) {
    super.rejectGesture(pointer);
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
