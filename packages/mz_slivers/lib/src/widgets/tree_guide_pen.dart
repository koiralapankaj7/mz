import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:mz_slivers/src/widgets/tree_guides.dart';

// How the glow of a level is drawn: not at all, as a wider halo under the
// line, over the whole line, or as light that travels along it.
enum _Glow { none, halo, overlay, traveling }

/// Draws the connectors of one row, and of the gap after it, in a built-in
/// style of [guides].
///
/// A place along the highlighted branch is a number from 0 at its start to 1
/// at the end of the row's elbow; the glow travels along these.
@internal
final class MzTreeGuidePen {
  /// Creates an [MzTreeGuidePen] representing the drawing of [row].
  MzTreeGuidePen(
    this.canvas,
    this.guides,
    this.row, {
    required this.line,
    required this.glow,
    required this.path,
    this.restingShader,
    this.activeShader,
    this.glowShader,
  }) : _vertical = row.axis == Axis.vertical,
       _dir = row.isReversed ? -1 : 1,
       _anchor = row.yForAnchor() {
    final (first, last) = _mainSides(row.itemRect);
    _low = first;
    _high = last;
    _start = row.isReversed ? last : first;
    _end = row.isReversed ? first : last;
    _gapEnd = _end + _dir * row.nextGap;
    final (branchFirst, branchLast) = _mainSides(
      row.branchRect ?? row.itemRect,
    );
    _branchStart = row.isReversed ? branchLast : branchFirst;
    final depth = row.info.depth;
    final hasElbow =
        depth > 0 &&
        guides.style != MzTreeGuideStyle.rail &&
        guides.style != MzTreeGuideStyle.thread;
    _branchLength =
        math.max<double>(1, branchLast - branchFirst) +
        (hasElbow
            ? (row.elbowEndX(depth) - row.xForLevel(depth - 1)).abs()
            : 0);
  }

  /// The canvas of the row.
  final Canvas canvas;

  /// The style and colors to draw in.
  final MzTreeGuides guides;

  /// The row's place, size and highlight.
  final MzTreeGuideRowInput row;

  /// The caller's paint for the lines.
  final Paint line;

  /// The caller's paint for the glow.
  final Paint glow;

  /// The caller's path for dashes and rounded elbows.
  final Path path;

  /// The shader of lines with no highlight.
  final Shader? restingShader;

  /// The shader of highlighted lines.
  final Shader? activeShader;

  /// The shader of a halo or overlay glow.
  final Shader? glowShader;

  final bool _vertical;
  final double _dir;
  final double _anchor;
  double _low = 0;
  double _high = 0;
  double _start = 0;
  double _end = 0;
  double _gapEnd = 0;
  double _branchStart = 0;
  double _branchLength = 1;

  // The look of the level drawn now.
  _Glow _glowKind = _Glow.none;
  Color _activeColor = const Color(0x00000000);
  Color _glowColor = const Color(0x00000000);
  Shader? _activeLineShader;
  double _glowWidth = 0;
  StrokeCap _cap = StrokeCap.round;

  // The traveling light drawn now, as [_colorAt] reads it.
  double _lightBase = 0;
  double _lightReach = 1;
  double _fade = 1;

  (double, double) _mainSides(Rect rect) =>
      _vertical ? (rect.top, rect.bottom) : (rect.left, rect.right);

  Offset _at(double cross, double main) =>
      _vertical ? Offset(cross, main) : Offset(main, cross);

  // The place along the branch of [main], or [arm] further into an elbow.
  double _along(double main, [double arm = 0]) =>
      clampDouble(((main - _branchStart) * _dir + arm) / _branchLength, 0, 1);

  /// Draws the row.
  void paint() {
    final info = row.info;
    final next = row.nextInfo;
    final hasGap = row.nextGap > 0;
    final isThread = guides.style == MzTreeGuideStyle.thread;
    if (isThread) {
      if (info.connectsToPrevious) {
        _paintStem(info.depth, _start, _besideAnchor(-_dir));
      }
      if (info.connectsToNext) {
        _paintStemToNext(
          info.depth,
          bridgesGap: hasGap && (next == null || next.connectsToPrevious),
        );
      }
    }
    if (info.depth <= 0) {
      if (info.connectsToNext && !(isThread && info.depth == 0)) {
        _paintStemToNext(0, bridgesGap: hasGap);
      }
      return;
    }

    final isRail = guides.style == MzTreeGuideStyle.rail;
    for (var l = 0; l < (isRail ? info.depth : info.depth - 1); l++) {
      if (!isRail && !info.hasAncestorLineAt(l)) continue;
      final bridgesGap =
          hasGap &&
          (next == null ||
              (isRail
                  ? next.depth > l
                  : next.hasAncestorLineAt(l) || next.depth - 1 == l));
      _paintMain(l, _start, bridgesGap ? _gapEnd : _end);
    }
    if (isRail) return;

    final bridgesGap = hasGap && (next == null || next.depth >= info.depth);
    final stemEnd = info.isLastSibling
        ? _anchor
        : (bridgesGap ? _gapEnd : _end);
    if (guides.cornerRadius > 0) return _paintRoundedElbow(stemEnd);
    final level = info.depth - 1;
    final x = row.xForLevel(level);
    final armX = row.elbowEndX(info.depth);
    _paintMain(level, _start, stemEnd);
    _paintSegment(
      level,
      _at(x, _anchor),
      _at(armX, _anchor),
      _along(_anchor),
      _along(_anchor, (armX - x).abs()),
    );
  }

  double _besideAnchor(double dir) =>
      (_anchor + dir * guides.anchorGap * 0.5).clamp(_low, _high);

  void _paintStemToNext(int level, {required bool bridgesGap}) {
    _paintStem(level, _besideAnchor(_dir), _end);
    if (bridgesGap) _paintStem(level, _end, _gapEnd);
  }

  void _paintStem(int level, double from, double to) {
    if ((to - from) * _dir > 0) _paintMain(level, from, to);
  }

  void _paintMain(int level, double from, double to) {
    final x = row.xForLevel(level);
    _paintSegment(level, _at(x, from), _at(x, to), _along(from), _along(to));
  }

  void _paintSegment(int level, Offset a, Offset b, double s0, double s1) {
    if (guides.style == MzTreeGuideStyle.dashed) {
      path.reset();
      _followDashes(a, b, s0, s1, 0, travels: false);
      _paintShape(level);
      if (_glowKind == _Glow.traveling) {
        _followDashes(a, b, s0, s1, 0, travels: true);
      }
    } else {
      _paintShape(level, a, b);
      if (_glowKind == _Glow.traveling) _paintTraveling(a, b, s0, s1);
    }
  }

  // The stem to the row's anchor or, with siblings below, to [stemEnd], and
  // the arm to the row, with a round corner between them.
  void _paintRoundedElbow(double stemEnd) {
    final info = row.info;
    final level = info.depth - 1;
    final x = row.xForLevel(level);
    final armX = row.elbowEndX(info.depth);
    final radius = math.min(
      guides.cornerRadius,
      math.min((_anchor - _start).abs(), (armX - x).abs()),
    );
    final isDashed = guides.style == MzTreeGuideStyle.dashed;
    path.reset();
    if (isDashed) {
      _followElbow(x, armX, stemEnd, radius, travels: false);
    } else {
      final stem = _at(x, _start);
      final corner = _at(x, _anchor - _dir * radius);
      final stop = info.isLastSibling ? corner : _at(x, stemEnd);
      path
        ..moveTo(stem.dx, stem.dy)
        ..lineTo(stop.dx, stop.dy);
      if (!info.isLastSibling) path.moveTo(corner.dx, corner.dy);
      if (radius > 0) {
        final bend = _at(x, _anchor);
        final arm = _at(armX >= x ? x + radius : x - radius, _anchor);
        path.quadraticBezierTo(bend.dx, bend.dy, arm.dx, arm.dy);
      }
      final end = _at(armX, _anchor);
      path.lineTo(end.dx, end.dy);
    }
    _paintShape(level);
    if (_glowKind == _Glow.traveling) {
      _followElbow(x, armX, stemEnd, radius, travels: true);
    }
  }

  // Follows a rounded elbow piece by piece, its corner in six straight steps.
  void _followElbow(
    double x,
    double armX,
    double stemEnd,
    double radius, {
    required bool travels,
  }) {
    final isLast = row.info.isLastSibling;
    final cornerMain = _anchor - _dir * radius;
    final stop = isLast ? cornerMain : stemEnd;
    var phase = _followDashes(
      _at(x, _start),
      _at(x, stop),
      _along(_start),
      _along(stop),
      0,
      travels: travels,
    );
    if (!isLast) phase = 0;
    final corner = _at(x, cornerMain);
    final bend = _at(x, _anchor);
    final arm = _at(armX >= x ? x + radius : x - radius, _anchor);
    final arc = math.pi / 2 * radius;
    if (radius > 0) {
      const steps = 6;
      var from = corner;
      for (var i = 1; i <= steps; i++) {
        final t = i / steps;
        final inv = 1.0 - t;
        final to = Offset(
          inv * inv * corner.dx + 2 * inv * t * bend.dx + t * t * arm.dx,
          inv * inv * corner.dy + 2 * inv * t * bend.dy + t * t * arm.dy,
        );
        phase = _followDashes(
          from,
          to,
          _along(cornerMain, (i - 1) / steps * arc),
          _along(cornerMain, i / steps * arc),
          phase,
          travels: travels,
        );
        from = to;
      }
    }
    _followDashes(
      arm,
      _at(armX, _anchor),
      _along(cornerMain, arc),
      _along(cornerMain, arc + math.max(0, (armX - x).abs() - radius)),
      phase,
      travels: travels,
    );
  }

  // Goes from [a] to [b], in dashes where the style has them: adds them to
  // [path], or lets the glow travel along them. Starts [phase] into a dash
  // and its gap, and gives the phase at [b].
  double _followDashes(
    Offset a,
    Offset b,
    double s0,
    double s1,
    double phase, {
    required bool travels,
  }) {
    if (guides.style != MzTreeGuideStyle.dashed) {
      _paintTraveling(a, b, s0, s1);
      return 0;
    }
    final dashLength = guides.dashLength;
    final period = dashLength + guides.dashGap;
    final dx = b.dx - a.dx;
    final dy = b.dy - a.dy;
    final total = math.sqrt(dx * dx + dy * dy);
    if (!total.isFinite || total <= 0.001) return phase;
    if (!period.isFinite ||
        period <= 0.001 ||
        guides.dashGap <= 0.001 ||
        total / period > 4096) {
      if (travels) {
        _paintTraveling(a, b, s0, s1);
      } else {
        path
          ..moveTo(a.dx, a.dy)
          ..lineTo(b.dx, b.dy);
      }
      return 0;
    }
    final ux = dx / total;
    final uy = dy / total;
    var at = 0.0;
    var inPeriod = phase % period;
    while (at < total) {
      final isDash = inPeriod < dashLength;
      final step = math.min(
        (isDash ? dashLength : period) - inPeriod,
        total - at,
      );
      final to = at + step;
      if (isDash && travels) {
        _paintTraveling(
          Offset(a.dx + ux * at, a.dy + uy * at),
          Offset(a.dx + ux * to, a.dy + uy * to),
          s0 + (s1 - s0) * (at / total),
          s0 + (s1 - s0) * (to / total),
        );
      } else if (isDash) {
        path
          ..moveTo(a.dx + ux * at, a.dy + uy * at)
          ..lineTo(a.dx + ux * to, a.dy + uy * to);
      }
      at = to;
      inPeriod = (inPeriod + step) % period;
    }
    return inPeriod;
  }

  // Draws the line from [a] to [b], or [path] without them, with the halo or
  // overlay glow of [level].
  void _paintShape(int level, [Offset? a, Offset? b]) {
    _styleLevel(level);
    if (_glowKind == _Glow.halo) {
      final gutter = row.gutterRect;
      final before = row.isReversed ? row.nextGap : 0.0;
      final after = row.isReversed ? 0.0 : row.nextGap;
      canvas
        ..save()
        ..clipRect(
          _vertical
              ? Rect.fromLTRB(
                  gutter.left,
                  gutter.top - before,
                  gutter.right,
                  gutter.bottom + after,
                )
              : Rect.fromLTRB(
                  gutter.left - before,
                  gutter.top,
                  gutter.right + after,
                  gutter.bottom,
                ),
        );
      _drawShape(glow, a, b);
      canvas.restore();
    }
    if (line.strokeWidth > 0) _drawShape(line, a, b);
    if (_glowKind == _Glow.overlay) _drawShape(glow, a, b);
  }

  void _drawShape(Paint paint, Offset? a, Offset? b) => a == null || b == null
      ? canvas.drawPath(path, paint)
      : canvas.drawLine(a, b, paint);

  // Sets [line] and the look of the glow for [level], as the row's hover,
  // active and glowing branches ask.
  void _styleLevel(int level) {
    final hl = guides.highlight;
    final isLit = row.isLevelHighlighted(level);
    final isHovered =
        (row.hoveredIndex == row.index && row.hoveredLevel == level) ||
        (isLit && row.isBranchHovered);
    final isActive =
        (row.activeIndex == row.index && row.activeLevel == level) ||
        (isLit && row.isBranchActive);

    final isRail = guides.style == MzTreeGuideStyle.rail;
    final restingWidth = isRail
        ? (guides.railWidth ?? guides.strokeWidth)
        : guides.strokeWidth;
    var width = restingWidth;
    var color = guides.restingColor;
    var shader = restingShader;
    if (isActive || isHovered) {
      final own = isActive ? guides.activeColor : guides.hoverColor;
      final other = isActive ? guides.hoverColor : guides.activeColor;
      color = own ?? hl?.color ?? other ?? guides.restingColor;
      width =
          (isActive ? guides.activeStrokeWidth : guides.hoverStrokeWidth) ??
          hl?.strokeWidth ??
          restingWidth;
      shader =
          activeShader ??
          (own == null && hl?.color == null ? restingShader : null);
    }

    _cap = isRail ? StrokeCap.butt : StrokeCap.round;
    _glowKind = _Glow.none;
    final glows =
        hl != null &&
        ((isActive && (hl.traceOnActive || hl.alwaysGlowWhen != null)) ||
            (isHovered && hl.traceOnHover) ||
            (isLit && !isActive && !isHovered));
    if (glows) {
      if (!isActive && !isHovered) {
        color = hl.color ?? color;
        width = hl.strokeWidth ?? width;
      }
      shader = activeShader ?? shader;
      _styleGlow(hl, color, width);
      _activeColor = color;
      _activeLineShader = shader;
      if (_glowKind == _Glow.traveling &&
          hl.effectBuilder == null &&
          hl.effect == MzTreeGlowEffect.trace) {
        // The line rests until the traced one is drawn over it.
        color = guides.restingColor;
        shader = restingShader;
        width = restingWidth;
      }
    }
    line
      ..style = PaintingStyle.stroke
      ..strokeCap = _cap
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = width
      ..color = shader != null ? const Color(0xFFFFFFFF) : color
      ..shader = shader;
  }

  // Chooses the glow of a line of [color] and [width], and sets [glow] for a
  // halo or overlay.
  void _styleGlow(MzTreeGuideHighlight hl, Color color, double width) {
    _glowWidth = hl.glowWidth ?? width;
    _glowColor = hl.glowColor ?? _cometColor(color);
    if (_glowWidth <= 0) return;
    if (hl.blurRadius > 0 || _glowWidth > width + 0.01) {
      _glowKind = _Glow.halo;
      _setGlowPaint(
        StrokeCap.round,
        hl.glowColor ?? color.withValues(alpha: 0.45),
        glowShader,
      );
      final blur = hl.blurRadius > 0
          ? MaskFilter.blur(BlurStyle.normal, hl.blurRadius * 0.57735 + 0.5)
          : null;
      if (glow.maskFilter != blur) glow.maskFilter = blur;
    } else if (hl.duration <= Duration.zero) {
      return;
    } else if (hl.effectBuilder != null) {
      _glowKind = _Glow.traveling;
    } else if (hl.glowGradient != null && glowShader != null) {
      _glowKind = _Glow.overlay;
      _setGlowPaint(_cap, _glowColor, glowShader);
      glow.maskFilter = null;
    } else if (hl.effect == MzTreeGlowEffect.pulse) {
      _glowKind = _Glow.overlay;
      final wave = 0.5 - 0.5 * math.cos(row.glowProgress * 2 * math.pi);
      _setGlowPaint(_cap, _faded(_glowColor, wave), null);
      glow.maskFilter = null;
    } else {
      _glowKind = _Glow.traveling;
    }
  }

  void _setGlowPaint(StrokeCap cap, Color color, Shader? shader) => glow
    ..style = PaintingStyle.stroke
    ..strokeCap = cap
    ..strokeJoin = StrokeJoin.round
    ..strokeWidth = _glowWidth
    ..color = shader != null ? const Color(0xFFFFFFFF) : color
    ..shader = shader;

  static Color _faded(Color color, double intensity) =>
      color.withValues(alpha: clampDouble(color.a * intensity, 0, 1));

  // Draws what the traveling glow shows now of the piece from [a] to [b],
  // the places [s0] to [s1] of the branch.
  void _paintTraveling(Offset a, Offset b, double s0, double s1) {
    final hl = guides.highlight!;
    final t = row.glowProgress;
    final distance = (b - a).distance;
    if (!t.isFinite || !distance.isFinite || distance <= 0.001) return;
    if (hl.effectBuilder != null) return _drawGraded(a, b, distance, s0, s1);

    final goesUp = hl.direction != MzTreeGlowDirection.parentToChild;
    final goesDown = hl.direction != MzTreeGlowDirection.childToParent;
    final goesBoth = goesUp && goesDown;
    final origin = goesBoth ? _glowOrigin : null;
    final length = hl.pulseLength;
    switch (hl.effect) {
      case MzTreeGlowEffect.trace:
        final reach = origin == null ? t : t * math.max(origin, 1.0 - origin);
        final up = clampDouble((origin ?? 1.0) - reach, 0, 1);
        final down = clampDouble((origin ?? 0.0) + reach, 0, 1);
        final lo = math.max(s0, goesUp ? up : 0.0);
        final hi = math.min(s1, goesDown ? down : 1.0);
        if (hi > lo + 1e-6) {
          _setGlowPaint(_cap, _activeColor, _activeLineShader);
          glow.maskFilter = null;
          canvas.drawLine(
            _between(a, b, s0, s1, lo),
            _between(a, b, s0, s1, hi),
            glow,
          );
        }
        _fade = !hl.repeat && t > 0.9
            ? clampDouble((1.0 - t) / 0.1, 0, 1)
            : clampDouble(t / 0.05, 0, 1);
        if (_fade <= 0.01) return;
        if (goesUp) _paintComet(a, b, s0, s1, up, -length * 0.55, origin);
        if (goesDown) _paintComet(a, b, s0, s1, down, length * 0.55, origin);
      case MzTreeGlowEffect.beam:
        _fade = clampDouble(t / 0.04, 0, 1);
        final half = length * 0.5;
        if (goesUp) {
          final middle = lerpDouble(origin ?? 1.0 + half, -half, t)!;
          final end = math.min(origin ?? double.infinity, middle + half);
          _paintLight(a, b, s0, s1, middle - half, end, middle, half);
        }
        if (goesDown) {
          final middle = lerpDouble(origin ?? -half, 1.0 + half, t)!;
          final start = math.max(origin ?? -double.infinity, middle - half);
          _paintLight(a, b, s0, s1, start, middle + half, middle, half);
        }
      case MzTreeGlowEffect.comet || MzTreeGlowEffect.pulse:
        _fade = clampDouble(t / 0.04, 0, 1);
        if (goesUp) {
          final head = lerpDouble(origin ?? 1.0, -length, t)!;
          _paintComet(a, b, s0, s1, head, -length, origin);
        }
        if (goesDown) {
          final head = lerpDouble(origin ?? 0.0, 1.0 + length, t)!;
          _paintComet(a, b, s0, s1, head, length, origin);
        }
    }
  }

  // Where along the branch a glow in both directions starts.
  double get _glowOrigin {
    final ratio = row.glowAnchorRatio.isFinite ? row.glowAnchorRatio : 0.5;
    return clampDouble(row.isReversed ? 1.0 - ratio : ratio, 0, 1);
  }

  // The point of the piece from [a] to [b] at the place [s] of [s0] to [s1].
  static Offset _between(Offset a, Offset b, double s0, double s1, double s) {
    if ((s1 - s0).abs() <= 1e-6) return a;
    final u = clampDouble((s - s0) / (s1 - s0), 0, 1);
    return Offset(a.dx + (b.dx - a.dx) * u, a.dy + (b.dy - a.dy) * u);
  }

  // Paints a light at [head] whose tail goes [length] back, up the branch for
  // a positive one, but no further than the [origin] of the glow.
  void _paintComet(
    Offset a,
    Offset b,
    double s0,
    double s1,
    double head,
    double length,
    double? origin,
  ) {
    final tail = head - length;
    if (length > 0) {
      final start = origin == null ? tail : math.max(origin, tail);
      _paintLight(a, b, s0, s1, start, head, tail, length);
    } else {
      final end = origin == null ? tail : math.min(origin, tail);
      _paintLight(a, b, s0, s1, head, end, tail, length);
    }
  }

  // Paints the light between the places [from] and [to] on the piece from [a]
  // to [b]; [_colorAt] tells what [base] and [reach] are.
  void _paintLight(
    Offset a,
    Offset b,
    double s0,
    double s1,
    double from,
    double to,
    double base,
    double reach,
  ) {
    final lo = math.max(s0, from);
    final hi = math.min(s1, to);
    if (hi <= lo + 1e-6) return;
    final start = _between(a, b, s0, s1, lo);
    final end = _between(a, b, s0, s1, hi);
    final distance = (end - start).distance;
    if (!distance.isFinite || distance <= 0.001) return;
    _lightBase = base;
    _lightReach = reach;
    _drawGraded(start, end, distance, lo, hi);
  }

  // The color of the traveling glow at the place [s], or null for none.
  Color? _colorAt(double s) {
    final hl = guides.highlight!;
    if (hl.effectBuilder case final colorOf?) {
      final origin = _glowOrigin;
      final traveled = switch (hl.direction) {
        MzTreeGlowDirection.parentToChild => s,
        MzTreeGlowDirection.childToParent => 1.0 - s,
        MzTreeGlowDirection.bidirectional =>
          (s - origin).abs() / math.max(0.001, math.max(origin, 1.0 - origin)),
      };
      final color = colorOf(clampDouble(traveled, 0, 1), row.glowProgress);
      return color == null || color.a <= 0.01 ? null : color;
    }
    // How far [s] is from the tail to the head of a comet, or from the middle
    // to the edge of a beam, which is brightest there.
    final part = (s - _lightBase) / _lightReach;
    final double strength;
    if (hl.effect == MzTreeGlowEffect.beam) {
      final d = math.min<double>(1, part.abs());
      strength = 1.0 - d * d;
    } else {
      strength = clampDouble(part, 0, 1);
    }
    final intensity = strength * strength * _fade;
    return intensity <= 0.01 ? null : _faded(_glowColor, intensity);
  }

  // Draws the line from [a] to [b] in two to eight steps, each in the color
  // of its middle place between [s0] and [s1]; a step with none stays empty.
  void _drawGraded(Offset a, Offset b, double distance, double s0, double s1) {
    final steps = (distance / 6.0).ceil().clamp(2, 8);
    glow
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = _glowWidth
      ..shader = null
      ..maskFilter = null;
    for (var k = 0; k < steps; k++) {
      final f0 = k / steps;
      final f1 = (k + 1) / steps;
      final color = _colorAt(s0 + (s1 - s0) * (f0 + f1) * 0.5);
      if (color == null) continue;
      glow
        ..strokeCap = k == 0 || k == steps - 1 ? _cap : StrokeCap.butt
        ..color = color;
      canvas.drawLine(
        Offset(a.dx + (b.dx - a.dx) * f0, a.dy + (b.dy - a.dy) * f0),
        Offset(a.dx + (b.dx - a.dx) * f1, a.dy + (b.dy - a.dy) * f1),
        glow,
      );
    }
  }

  // A brighter, stronger tone of [base], for a glow with no color of its own.
  static Color _cometColor(Color base) {
    final r = base.r;
    final g = base.g;
    final b = base.b;
    final maxC = math.max(r, math.max(g, b));
    final minC = math.min(r, math.min(g, b));
    final d = maxC - minC;
    final l = (maxC + minC) * 0.5;
    final s = d == 0.0 ? 0.0 : d / (1.0 - (2.0 * l - 1.0).abs());
    var h = 0.0;
    if (d != 0.0) {
      if (maxC == r) {
        h = 60.0 * (((g - b) / d) % 6.0);
      } else if (maxC == g) {
        h = 60.0 * (((b - r) / d) + 2.0);
      } else {
        h = 60.0 * (((r - g) / d) + 4.0);
      }
      if (h < 0.0) h += 360.0;
    }
    final newS = (s + 0.25).clamp(0.65, 1.0);
    final newL = l > 0.65 ? 0.42 : (l + 0.16).clamp(0.45, 0.68);
    final c = (1.0 - (2.0 * newL - 1.0).abs()) * newS;
    final x = c * (1.0 - ((h / 60.0) % 2.0 - 1.0).abs());
    final m = newL - c * 0.5;
    final (r1, g1, b1) = switch ((h ~/ 60) % 6) {
      0 => (c, x, 0.0),
      1 => (x, c, 0.0),
      2 => (0.0, c, x),
      3 => (0.0, x, c),
      4 => (x, 0.0, c),
      _ => (c, 0.0, x),
    };
    return Color.from(
      alpha: base.a,
      red: (r1 + m).clamp(0.0, 1.0),
      green: (g1 + m).clamp(0.0, 1.0),
      blue: (b1 + m).clamp(0.0, 1.0),
    );
  }
}
