// ignore_for_file: cascade_invocations

import 'dart:math' as math;

import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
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

  List<int> _hoverBits = <int>[];
  List<int> _activeBits = <int>[];

  AnimationController? _glowController;
  TapGestureRecognizer? _tapRecognizer;
  Listenable? _repaintListenable;

  int? _hoveredIndex;
  int? _hoveredLevel;
  int? _tapCandidateIndex;
  int? _tapCandidateLevel;

  bool _attached = false;
  bool _sawConditionalGlow = false;

  MzTreeGuides get guides => _guides;

  void update(MzTreeGuides next) {
    final old = _guides;
    if (identical(old, next)) return;
    final visualChanged = _visualsChanged(old, next);
    _guides = next;
    if (old.highlight?.blurRadius != next.highlight?.blurRadius) {
      _glowPaint.maskFilter = null;
    }

    if (!identical(old.repaint, next.repaint)) {
      _syncRepaintListener();
    }
    if (next.onGuideTap == null) {
      _tapRecognizer?.dispose();
      _tapRecognizer = null;
    }
    if (!next.needsPointerHitTesting) {
      if (_hoveredIndex != null || _hoveredLevel != null) {
        _hoveredIndex = null;
        _hoveredLevel = null;
        old.onGuideHover?.call(null, null);
      }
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
    _syncRepaintListener();
    _syncGlowController();
  }

  void detach() {
    _attached = false;
    _repaintListenable?.removeListener(_onExternalRepaint);
    _repaintListenable = null;
    _glowController?.stop();
  }

  void resyncVsync() {
    _glowController?.resync(_sliver.vsync);
  }

  void dispose() {
    _attached = false;
    _repaintListenable?.removeListener(_onExternalRepaint);
    _repaintListenable = null;
    _glowController?.dispose();
    _glowController = null;
    _tapRecognizer?.dispose();
    _tapRecognizer = null;
    _hoveredIndex = null;
    _hoveredLevel = null;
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
    if (hl.traceOnActive && _guides.activeIndex != null) return true;
    return false;
  }

  bool get _hasConditionalGlowTarget {
    final pred = _guides.highlight?.alwaysGlowWhen;
    if (pred == null) return false;
    if (_sawConditionalGlow) return true;
    final treeInfoAt = _sliver.data.treeInfoOf;
    final mounted = _sliver.mountedChildren;
    if (mounted.isNotEmpty) {
      for (var k = 0; k < mounted.length; k++) {
        final idx = pdOf(mounted[k]).itemIndex;
        final info = treeInfoAt(idx);
        if (info != null && pred(idx, info)) return true;
      }
      return false;
    }
    final limit = math.min(_sliver.itemCount, 32);
    for (var i = 0; i < limit; i++) {
      final info = treeInfoAt(i);
      if (info != null && pred(i, info)) return true;
    }
    return false;
  }

  void _syncGlowController({bool restartSweep = false}) {
    final hl = _guides.highlight;
    final hasAlways = hl != null && _hasConditionalGlowTarget;
    final hasInteraction = _hasActiveGlowTarget;
    if (!_attached ||
        hl == null ||
        hl.duration <= Duration.zero ||
        (!hasAlways && !hasInteraction)) {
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
      if (!ctrl.isAnimating || needsRestart) {
        ctrl.repeat();
      }
    } else {
      if (restartSweep || needsRestart) {
        ctrl.forward(from: 0);
      } else if (!ctrl.isCompleted && !ctrl.isAnimating) {
        ctrl.forward(from: ctrl.value == 1.0 ? 0.0 : ctrl.value);
      }
    }
  }

  void _onGlowTick() {
    if (_attached) _sliver.markNeedsPaint();
  }

  double get _glowProgress {
    final hl = _guides.highlight;
    final ctrl = _glowController;
    if (hl == null || ctrl == null) return 0;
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

  /// Adds guide hit-test entries when pointer hits an item with tree info.
  void addRailHitEntryIfNeeded(
    SliverHitTestResult result,
    ({int index, int? level}) hit,
  ) {
    if (_guides.onGuideTap != null && hit.level != null) {
      result.add(_TreeGuideHitEntry(_railTarget, hit.index, hit.level));
    }
  }

  void addBodyHitEntry(
    SliverHitTestResult result,
    ({int index, int? level}) hit,
  ) {
    result.add(_TreeGuideHitEntry(_bodyTarget, hit.index, hit.level));
  }

  void _onHover(int index, int? level) {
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
    if (_hoveredIndex == null && _hoveredLevel == null) return;
    _hoveredIndex = null;
    _hoveredLevel = null;
    _guides.onGuideHover?.call(null, null);
    _syncGlowController();
    _sliver.markNeedsPaint();
  }

  void _onRailPointerDown(PointerDownEvent event, int index, int? level) {
    if (_guides.onGuideTap == null || level == null) return;
    _tapCandidateIndex = index;
    _tapCandidateLevel = level;
    (_tapRecognizer ??= TapGestureRecognizer()..onTap = _fireTap).addPointer(
      event,
    );
  }

  void _fireTap() {
    final idx = _tapCandidateIndex;
    final lvl = _tapCandidateLevel;
    _tapCandidateIndex = null;
    _tapCandidateLevel = null;
    if (idx != null && lvl != null) {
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
    final constraintsAxis = _sliver.constraints.axis;
    final isVertical = constraintsAxis == Axis.vertical;
    final size = child.size;
    final ext = isVertical ? size.height : size.width;
    final origin =
        paintOrigin(
          _sliver.paintAxisDirection,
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
    final useHover = hl == null || hl.traceOnHover;
    final useActive = hl == null || hl.traceOnActive;
    final hoverBits = [0];
    final activeBits = [0];
    if (useHover && _hoveredIndex != null) {
      MzTreeGuides.computeBranchBits(
        itemCount: itemCount,
        rangeStart: index,
        rangeEnd: index,
        treeInfoAt: _sliver.data.treeInfoOf,
        targetIndex: _hoveredIndex,
        targetLevel: _hoveredLevel,
        style: _guides.style,
        outBits: hoverBits,
      );
      bits |= hoverBits[0];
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
        outBits: activeBits,
      );
      bits |= activeBits[0];
    }
    final condGlow = hl?.alwaysGlowWhen?.call(index, info) ?? false;
    if (condGlow) {
      bits |= _selfLevelBits(info, _guides.style);
    }

    final paintExt = _sliver.geometry?.paintExtent ?? 0.0;
    final gradRect = paintExt > 0
        ? (constraintsAxis == Axis.vertical
              ? Rect.fromLTWH(itemRect.left, 0, itemRect.width, paintExt)
              : Rect.fromLTWH(0, itemRect.top, paintExt, itemRect.height))
        : itemRect;

    final details = MzTreeGuideDetails(
      index: index,
      info: info,
      itemRect: itemRect,
      gutterRect: itemRect,
      guides: _guides,
      previousInfo: prevInfo,
      nextInfo: nextInfo,
      hoveredIndex: _hoveredIndex,
      hoveredLevel: _hoveredLevel,
      activeIndex: _guides.activeIndex,
      activeLevel: _guides.activeLevel,
      glowProgress: _glowProgress,
      glowDirection: hl?.direction,
      isHovered: _hoveredIndex == index,
      isActive: _guides.activeIndex == index,
      isBranchHovered: hoverBits[0] != 0 || _hoveredIndex == index,
      isBranchActive:
          activeBits[0] != 0 || _guides.activeIndex == index || condGlow,
      textDirection: _sliver.textDirection,
      axis: constraintsAxis,
      indent: _guides.effectiveIndent(),
      startIndent: _guides.startIndent,
      anchorX: _guides.anchorX,
      anchorY: _guides.anchorY,
      anchorGap: _guides.anchorGap,
      branchRect: itemRect,
      gradientRect: gradRect,
      highlightedLevelBits: bits,
      isPinned: true,
    );

    if (_guides.painter case final custom?) {
      custom(canvas, itemRect, details);
    } else {
      final restingShader = _guides.gradient?.createShader(gradRect);
      final shaders =
          (bits != 0 || _hoveredIndex == index || _guides.activeIndex == index)
          ? MzTreeGuides.buildBranchShaders(
              branchBounds: itemRect,
              highlight: hl,
              glowProgress: details.glowProgress,
              anchorRatio: 0.5,
              axis: constraintsAxis,
              baseColor:
                  _guides.activeColor ?? _guides.hoverColor ?? _guides.color,
              activeGradient: activeBits[0] != 0
                  ? _guides.activeGradient
                  : (hoverBits[0] != 0 ? _guides.hoverGradient : null),
            )
          : (activeShader: null, glowShader: null);
      _guides.paintRowWithScratch(
        canvas: canvas,
        gutterRect: itemRect,
        details: details,
        linePaint: _linePaint,
        glowPaint: _glowPaint,
        scratchPath: _scratchPath,
        restingShader: restingShader,
        glowShader: shaders.glowShader,
        activeShader: shaders.activeShader,
      );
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
    if (itemCount <= 0) return;

    final axis = _sliver.paintAxisDirection;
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
    if (last < first) return;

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
      final bottomMain =
          _sliver.items.offsetAt(e) + _sliver.items.extentAt(e) - scroll;
      final originStart = paintOrigin(
        axis,
        ext,
        topMain,
        bottomMain - topMain,
        _sliver.items.crossOffsetOf(s),
        offset,
      );
      final cross = _sliver.constraints.crossAxisExtent;
      return isVertical
          ? Rect.fromLTWH(
              originStart.dx,
              originStart.dy,
              cross,
              bottomMain - topMain,
            )
          : Rect.fromLTWH(
              originStart.dx,
              originStart.dy,
              bottomMain - topMain,
              cross,
            );
    }

    final hoverBounds = branchBoundsForSpan(hoverSpan);
    final activeBounds = branchBoundsForSpan(activeSpan);
    final activeAnchorRatio = _anchorRatioFor(
      _guides.activeIndex,
      activeSpan,
      scroll,
      activeBounds,
      offset,
      isVertical,
    );
    final hoverAnchorRatio = _anchorRatioFor(
      _hoveredIndex,
      hoverSpan,
      scroll,
      hoverBounds,
      offset,
      isVertical,
    );

    Shader? activeBranchShader;
    Shader? activeGlowShader;
    if (activeBounds != null) {
      final res = MzTreeGuides.buildBranchShaders(
        branchBounds: activeBounds,
        highlight: hl != null && hl.traceOnActive ? hl : null,
        glowProgress: _glowProgress,
        anchorRatio: activeAnchorRatio,
        axis: constraintsAxis,
        baseColor: _guides.activeColor ?? _guides.color,
        activeGradient: _guides.activeGradient,
      );
      activeBranchShader = res.activeShader;
      activeGlowShader = res.glowShader;
    }

    Shader? hoverBranchShader;
    Shader? hoverGlowShader;
    if (hoverBounds != null) {
      final res = MzTreeGuides.buildBranchShaders(
        branchBounds: hoverBounds,
        highlight: hl != null && hl.traceOnHover ? hl : null,
        glowProgress: _glowProgress,
        anchorRatio: hoverAnchorRatio,
        axis: constraintsAxis,
        baseColor: _guides.hoverColor ?? _guides.color,
        activeGradient: _guides.hoverGradient,
      );
      hoverBranchShader = res.activeShader;
      hoverGlowShader = res.glowShader;
    }

    final transition = _sliver.transitionActive;
    final hasCustom = _guides.painter != null;
    final isThread = _guides.style == MzTreeGuideStyle.thread;
    final crossExtent = _sliver.constraints.crossAxisExtent;
    final viewportRect = isVertical
        ? Rect.fromLTWH(offset.dx, offset.dy, crossExtent, ext)
        : Rect.fromLTWH(offset.dx, offset.dy, ext, crossExtent);
    final restingShader = hasCustom
        ? null
        : _guides.gradient?.createShader(viewportRect);
    final condPredicate = hl?.alwaysGlowWhen;
    Shader? condBranchShader;
    Shader? condGlowShader;
    var condShadersBuilt = false;
    var sawConditionalGlow = false;

    void ensureCondShaders() {
      if (condShadersBuilt || hasCustom || hl == null) return;
      condShadersBuilt = true;
      final res = MzTreeGuides.buildBranchShaders(
        branchBounds: viewportRect,
        highlight: hl,
        glowProgress: _glowProgress,
        anchorRatio: 0.5,
        axis: constraintsAxis,
        baseColor: _guides.activeColor ?? _guides.color,
        activeGradient: _guides.activeGradient,
      );
      condBranchShader = res.activeShader;
      condGlowShader = res.glowShader;
    }

    for (var i = first; i <= last; i++) {
      final info = treeInfoAt(i);
      if (info == null) continue;
      if (!hasCustom && !isThread && info.depth <= 0 && !info.connectsToNext) {
        continue;
      }
      final isCondGlow = condPredicate != null && condPredicate(i, info);
      if (isCondGlow) {
        sawConditionalGlow = true;
        ensureCondShaders();
      }
      final child = _sliver.itemChildren[i];
      if (child != null && pdOf(child).isPinned) {
        // Pinned header's trailing spacing gap (if entering viewport below
        // pinned band) still connects cleanly across its natural bottom gap.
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
            // Only paint if natural bottom enters viewport; _rowsClipLayer
            // clips cleanly to [clipStart.._extent].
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
              textDirection: textDirection,
              hl: hl,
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

      if (mainStart + itemExt + nextGap <= clipStart || mainStart >= clipEnd) {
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
        textDirection: textDirection,
        hl: hl,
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

    if (sawConditionalGlow != _sawConditionalGlow) {
      _sawConditionalGlow = sawConditionalGlow;
      _syncGlowController();
    }
  }

  double _anchorRatioFor(
    int? targetIndex,
    (int, int)? span,
    double scroll,
    Rect? bounds,
    Offset offset,
    bool isVertical,
  ) {
    if (targetIndex == null || span == null || bounds == null) return 0.5;
    final top = _sliver.items.offsetAt(targetIndex) - scroll;
    final mid =
        top + (_guides.anchorY ?? _sliver.items.extentAt(targetIndex) * 0.5);
    final bTop = isVertical ? bounds.top - offset.dy : bounds.left - offset.dx;
    final bLen = isVertical ? bounds.height : bounds.width;
    if (bLen <= 0) return 0.5;
    return ((mid - bTop) / bLen).clamp(0.0, 1.0);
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
    required TextDirection textDirection,
    required MzTreeGuideHighlight? hl,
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

    final details = MzTreeGuideDetails(
      index: index,
      info: info,
      itemRect: itemRect,
      gutterRect: itemRect,
      guides: _guides,
      nextGap: nextGap,
      previousInfo: hasCustom && index > 0 ? treeInfoAt(index - 1) : null,
      nextInfo: needNext && index + 1 < itemCount
          ? treeInfoAt(index + 1)
          : null,
      hoveredIndex: _hoveredIndex,
      hoveredLevel: _hoveredLevel,
      activeIndex: _guides.activeIndex,
      activeLevel: _guides.activeLevel,
      glowProgress: _glowProgress,
      glowDirection: hl?.direction,
      glowAnchorRatio: glowAnchor,
      isHovered: _hoveredIndex == index,
      isActive: _guides.activeIndex == index,
      isBranchHovered: isItemHovered,
      isBranchActive: isItemActive || isCondGlow,
      textDirection: textDirection,
      axis: constraintsAxis,
      indent: indent,
      startIndent: _guides.startIndent,
      anchorX: _guides.anchorX,
      anchorY: _guides.anchorY,
      anchorGap: _guides.anchorGap,
      branchRect: branchBounds,
      gradientRect: viewportRect,
      highlightedLevelBits: bits,
    );

    if (_guides.painter case final custom?) {
      custom(canvas, itemRect, details);
      return;
    }

    final useActive = aBits != 0;
    final useHover = !useActive && hBits != 0;
    final activeShader = useActive
        ? activeBranchShader
        : (useHover ? hoverBranchShader : condBranchShader);
    final glowShader = useActive
        ? activeGlowShader
        : (useHover ? hoverGlowShader : condGlowShader);

    _guides.paintRowWithScratch(
      canvas: canvas,
      gutterRect: itemRect,
      details: details,
      linePaint: _linePaint,
      glowPaint: _glowPaint,
      scratchPath: _scratchPath,
      restingShader: restingShader,
      glowShader: glowShader,
      activeShader: activeShader,
    );
  }
}

class _TreeGuideHitEntry extends HitTestEntry<HitTestTarget> {
  _TreeGuideHitEntry(super.target, this.index, this.level);
  final int index;
  final int? level;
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
