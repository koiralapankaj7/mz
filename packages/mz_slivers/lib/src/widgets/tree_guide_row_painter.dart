import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:mz_slivers/src/widgets/tree_guide_pen.dart';
import 'package:mz_slivers/src/widgets/tree_guides.dart';

/// Paints [MzTreeGuides] beside the rows of a render object that lays out and
/// paints its rows itself, as a list or a table does.
///
/// In each paint, [start] with the rows it covers, then for every row call
/// [moveTo] and [paint]:
///
/// ```dart
/// void paintGuides(PaintingContext context, Offset offset) {
///   guidePainter.start(
///     guides,
///     first: first,
///     last: last,
///     itemCount: itemCount,
///     treeInfoAt: treeInfoAt,
///     hoveredIndex: hoveredIndex,
///   );
///   for (var i = first; i <= last; i++) {
///     if (treeInfoAt(i) case final info?) {
///       guidePainter.moveTo(i, info);
///       guidePainter.paint(
///         context.canvas,
///         rowRectOf(i).shift(offset),
///         restingShader: guidePainter.restingShaderFor(offset & size),
///       );
///     }
///   }
/// }
/// ```
///
/// The gradients and the glow of a highlighted branch are the caller's too:
/// give [paint] the shaders of [MzTreeGuides.buildBranchShaders] where
/// [isInActiveBranch], [isInHoveredBranch] or [alwaysGlows].
///
/// Keep one for as long as the rows show, as a [BoxPainter]: it keeps its
/// paints and the shader of [MzTreeGuides.gradient] from row to row and from
/// frame to frame. [dispose] it afterwards.
///
/// See also:
///
///  * [MzTreeGuides.paintDefault], with which a [MzTreeGuidePainter] draws the
///    built-in guides of the row it is asked for.
final class MzTreeGuideRowPainter {
  final Paint _line = Paint();
  final Paint _glow = Paint();
  final Path _path = Path();

  Shader? _restingShader;
  Gradient? _restingGradient;
  Rect? _restingRect;
  bool _restingMirrored = false;
  TextDirection? _restingTextDirection;

  int _first = 0;
  int _last = -1;
  int _itemCount = 0;
  MzTreeItemInfo? Function(int index)? _treeInfoAt;
  List<int> _hoveredBits = <int>[];
  List<int> _activeBits = <int>[];

  final _GuideRow _row = _GuideRow();
  (int, int)? _hoveredSpan;
  (int, int)? _activeSpan;
  bool _isInActiveBranch = false;
  bool _alwaysGlows = false;

  /// The first and the last item of the hovered branch, or null without one.
  (int, int)? get hoveredSpan => _hoveredSpan;

  /// The first and the last item of the active branch, or null without one.
  (int, int)? get activeSpan => _activeSpan;

  /// Whether the hovered branch runs through the row, or it is the hovered
  /// item.
  bool get isInHoveredBranch => _row.isBranchHovered;

  /// Whether the active branch runs through the row, or it is the active item.
  bool get isInActiveBranch => _isInActiveBranch;

  /// Whether [MzTreeGuideHighlight.alwaysGlowWhen] holds for the row.
  bool get alwaysGlows => _alwaysGlows;

  /// Starts a paint of the rows [first] to [last] of [itemCount], and finds
  /// the hovered and the active branch among them.
  ///
  /// The [hoveredIndex] and [hoveredLevel] are of the guide under the pointer,
  /// and [glowProgress] is how far [MzTreeGuideHighlight.duration] has run,
  /// from 0 to 1 and with [MzTreeGuideHighlight.curve] applied. An owner that
  /// already knows the [hoveredSpan] or [activeSpan] gives it: a branch that
  /// does not reach the rows is then not looked for.
  void start(
    MzTreeGuides guides, {
    required int first,
    required int last,
    required int itemCount,
    required MzTreeItemInfo? Function(int index) treeInfoAt,
    int? hoveredIndex,
    int? hoveredLevel,
    (int, int)? hoveredSpan,
    (int, int)? activeSpan,
    double glowProgress = 0,
    double? indent,
    double? anchorX,
    TextDirection textDirection = TextDirection.ltr,
    Axis axis = Axis.vertical,
    bool isReversed = false,
  }) {
    _first = first;
    _last = last;
    _itemCount = itemCount;
    _treeInfoAt = treeInfoAt;
    _row
      ..guides = guides
      ..hoveredIndex = hoveredIndex
      ..hoveredLevel = hoveredLevel
      ..glowProgress = glowProgress
      ..indent = indent ?? guides.effectiveIndent()
      ..anchorX = anchorX ?? guides.anchorX
      ..textDirection = textDirection
      ..axis = axis
      ..isReversed = isReversed;
    final count = last - first + 1;
    if (_hoveredBits.length < count) {
      _hoveredBits = List<int>.filled(count, 0);
      _activeBits = List<int>.filled(count, 0);
    } else {
      _hoveredBits.fillRange(0, count, 0);
      _activeBits.fillRange(0, count, 0);
    }
    final hl = guides.highlight;
    final showsHover =
        hl == null ||
        hl.traceOnHover ||
        guides.hoverColor != null ||
        guides.hoverGradient != null ||
        guides.hoverStrokeWidth != null;
    final showsActive =
        hl == null ||
        hl.traceOnActive ||
        guides.activeColor != null ||
        guides.activeGradient != null ||
        guides.activeStrokeWidth != null;
    _hoveredSpan = showsHover
        ? _trace(hoveredIndex, hoveredLevel, hoveredSpan, last, _hoveredBits)
        : null;
    _activeSpan = showsActive
        ? _trace(
            guides.activeIndex,
            guides.activeLevel,
            activeSpan,
            last,
            _activeBits,
          )
        : null;
  }

  (int, int)? _trace(
    int? target,
    int? level,
    (int, int)? known,
    int last,
    List<int> bits,
  ) {
    if (target == null) return null;
    if (known != null && (known.$1 > last || known.$2 < _first)) return null;
    return MzTreeGuides.computeBranchBits(
      itemCount: _itemCount,
      rangeStart: _first,
      rangeEnd: last,
      treeInfoAt: _treeInfoAt!,
      targetIndex: target,
      targetLevel: level,
      style: _row.guides.style,
      outBits: bits,
    );
  }

  /// Goes on to the row of [index], one of those given to [start], and works
  /// out which of its guides are highlighted.
  void moveTo(int index, MzTreeItemInfo info) {
    assert(
      index >= _first && index <= _last,
      'Row $index is not one of the rows $_first to $_last given to start.',
    );
    final guides = _row.guides;
    final hovered = _hoveredBits[index - _first];
    final active = _activeBits[index - _first];
    _alwaysGlows = guides.highlight?.alwaysGlowWhen?.call(index, info) ?? false;
    _isInActiveBranch = active != 0 || guides.activeIndex == index;
    _row
      ..index = index
      ..info = info
      ..alwaysGlows = _alwaysGlows
      ..isBranchActive = _isInActiveBranch || _alwaysGlows
      ..isBranchHovered = hovered != 0 || _row.hoveredIndex == index
      ..highlightedLevelBits =
          hovered |
          active |
          (_alwaysGlows ? _ownLevelBits(info, guides.style) : 0);
  }

  /// Whether the active branch runs through a guide of the row.
  bool get hasActiveGuide => _activeBits[_row.index - _first] != 0;

  /// Whether the hovered branch runs through a guide of the row.
  bool get hasHoveredGuide => _hoveredBits[_row.index - _first] != 0;

  /// Whether a glow that moves shows on the row.
  bool get isGlowing {
    final hl = _row.guides.highlight;
    return hl != null &&
        hl.duration > Duration.zero &&
        (alwaysGlows ||
            (isInActiveBranch && hl.traceOnActive) ||
            (isInHoveredBranch && hl.traceOnHover));
  }

  /// Whether the glow of the row runs along the active branch, and not along
  /// the hovered one.
  bool get followsActiveBranch =>
      isInActiveBranch && (_row.guides.highlight?.traceOnActive ?? false);

  // The levels whose guides belong to the row itself. A level from 30 on has
  // no bit: shifts are signed and 32 bits wide on the web.
  static int _ownLevelBits(MzTreeItemInfo info, MzTreeGuideStyle style) {
    final depth = info.depth;
    if (style == MzTreeGuideStyle.thread) return depth < 30 ? 1 << depth : 0;
    if (depth <= 0) return info.connectsToNext ? 1 : 0;
    if (style == MzTreeGuideStyle.rail) return (1 << math.min(depth, 30)) - 1;
    return depth <= 30 ? 1 << (depth - 1) : 0;
  }

  /// The shader of [MzTreeGuides.gradient] over [rect], or null without a
  /// gradient; kept until one of them changes.
  ///
  /// With [mirrored], a [LinearGradient] runs from its end to its begin, so
  /// that two bands of rows meet in the same color.
  Shader? restingShaderFor(Rect rect, {bool mirrored = false}) {
    final gradient = _row.guides.gradient;
    if (gradient == null || rect.isEmpty) {
      _disposeRestingShader();
      return null;
    }
    final textDirection = _row.textDirection;
    if (_restingGradient == gradient &&
        _restingRect == rect &&
        _restingMirrored == mirrored &&
        _restingTextDirection == textDirection) {
      return _restingShader;
    }
    _disposeRestingShader();
    final shader =
        (mirrored && gradient is LinearGradient
                ? LinearGradient(
                    begin: gradient.end,
                    end: gradient.begin,
                    colors: gradient.colors,
                    stops: gradient.stops,
                    tileMode: gradient.tileMode,
                    transform: gradient.transform,
                  )
                : gradient)
            .createShader(rect, textDirection: textDirection);
    _restingGradient = gradient;
    _restingRect = rect;
    _restingMirrored = mirrored;
    _restingTextDirection = textDirection;
    return _restingShader = shader;
  }

  /// Paints the guides of the row in [itemRect] and of the [nextGap] after it,
  /// by [MzTreeGuides.painter] where there is one.
  ///
  /// The guides start at the edge of [gutterRect], which is [itemRect] by
  /// default. The [branchRect] is the place of the row's highlighted branch,
  /// and [glowAnchorRatio] where in it a [MzTreeGlowDirection.bidirectional]
  /// glow starts. The shaders stay the caller's: [restingShader] is most often
  /// from [restingShaderFor], the others from
  /// [MzTreeGuides.buildBranchShaders]. The [level], [gradientRect] and
  /// [isPinned] are for the [MzTreeGuideDetails] of a custom painter.
  void paint(
    Canvas canvas,
    Rect itemRect, {
    Rect? gutterRect,
    Rect? branchRect,
    Rect? gradientRect,
    double nextGap = 0,
    double glowAnchorRatio = 0.5,
    int level = -1,
    bool isPinned = false,
    Shader? restingShader,
    Shader? activeShader,
    Shader? glowShader,
  }) {
    final guides = _row.guides;
    final custom = guides.painter;
    final index = _row.index;
    final needsNext =
        custom != null ||
        nextGap > 0 ||
        guides.style == MzTreeGuideStyle.thread;
    _row
      ..itemRect = itemRect
      ..gutterRect = gutterRect ?? itemRect
      ..branchRect = branchRect ?? itemRect
      ..nextGap = nextGap
      ..glowAnchorRatio = glowAnchorRatio
      ..nextInfo = needsNext && index + 1 < _itemCount
          ? _treeInfoAt!(index + 1)
          : null;
    if (custom != null) {
      final details = _row.toDetails(
        level: level,
        previousInfo: index > 0 ? _treeInfoAt!(index - 1) : null,
        gradientRect: gradientRect ?? itemRect,
        isPinned: isPinned,
      );
      return custom(canvas, details.gutterRect, details);
    }
    try {
      MzTreeGuidePen(
        canvas,
        guides,
        _row,
        line: _line,
        glow: _glow,
        path: _path,
        restingShader: restingShader,
        activeShader: activeShader,
        glowShader: glowShader,
      ).paint();
    } finally {
      _line.shader = null;
      _glow.shader = null;
    }
  }

  void _disposeRestingShader() {
    _restingShader?.dispose();
    _restingShader = null;
    _restingGradient = null;
    _restingRect = null;
    _restingMirrored = false;
    _restingTextDirection = null;
  }

  /// Releases the kept shader. Call it when no row shows any longer.
  void dispose() {
    _disposeRestingShader();
    _treeInfoAt = null;
  }
}

// The row painted now; one for all, so that a row allocates none.
final class _GuideRow with MzTreeGuideRowInput {
  @override
  MzTreeGuides guides = const MzTreeGuides();
  @override
  int? hoveredIndex;
  @override
  int? hoveredLevel;
  @override
  double glowProgress = 0;
  @override
  double indent = 24;
  @override
  double? anchorX;
  @override
  TextDirection textDirection = TextDirection.ltr;
  @override
  Axis axis = Axis.vertical;
  @override
  bool isReversed = false;

  @override
  int index = 0;
  @override
  MzTreeItemInfo info = const MzTreeItemInfo();
  @override
  int highlightedLevelBits = 0;
  @override
  bool isBranchHovered = false;
  @override
  bool isBranchActive = false;
  @override
  bool alwaysGlows = false;

  @override
  Rect itemRect = Rect.zero;
  @override
  Rect gutterRect = Rect.zero;
  @override
  Rect? branchRect;
  @override
  double nextGap = 0;
  @override
  double glowAnchorRatio = 0.5;
  @override
  MzTreeItemInfo? nextInfo;

  @override
  int? get activeIndex => guides.activeIndex;
  @override
  int? get activeLevel => guides.activeLevel;
  @override
  double get startIndent => guides.startIndent;
  @override
  double? get anchorY => guides.anchorY;
  @override
  double get anchorGap => guides.anchorGap;

  MzTreeGuideDetails toDetails({
    required int level,
    required MzTreeItemInfo? previousInfo,
    required Rect gradientRect,
    required bool isPinned,
  }) => MzTreeGuideDetails(
    index: index,
    info: info,
    itemRect: itemRect,
    gutterRect: gutterRect,
    guides: guides,
    level: level,
    nextGap: nextGap,
    previousInfo: previousInfo,
    nextInfo: nextInfo,
    hoveredIndex: hoveredIndex,
    hoveredLevel: hoveredLevel,
    activeIndex: activeIndex,
    activeLevel: activeLevel,
    glowProgress: glowProgress,
    glowDirection: guides.highlight?.direction,
    glowAnchorRatio: glowAnchorRatio,
    isHovered: hoveredIndex == index,
    isActive: activeIndex == index,
    isBranchHovered: isBranchHovered,
    isBranchActive: isBranchActive,
    textDirection: textDirection,
    axis: axis,
    isReversed: isReversed,
    indent: indent,
    startIndent: startIndent,
    anchorX: anchorX,
    anchorY: anchorY,
    anchorGap: anchorGap,
    branchRect: branchRect,
    gradientRect: gradientRect,
    highlightedLevelBits: highlightedLevelBits,
    isPinned: isPinned,
  );
}
