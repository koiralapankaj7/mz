// The timeline rows' painting: the day grid, the bars and today's line.
// Everything is painted (no widget per bar), and only the part on screen
// is drawn, so a column many screens wide costs no more than one screen.

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:meta/meta.dart';
import 'package:mz_table/extension.dart';
import 'package:mz_table/src/timeline/mz_time_scale.dart';
import 'package:mz_table/src/timeline/mz_timeline_bar.dart';
import 'package:mz_table/src/timeline/mz_timeline_controller.dart';
import 'package:mz_table/src/timeline/mz_timeline_theme.dart';

/// Paints timeline rows: non-working days, grid lines, a row's bar and
/// today's line over it.
///
/// One per controller ([MzTimelineController.painter]), shared by the
/// rows on screen so painting allocates no paints. Each row paints with
/// the style, text scale and direction it was built with, and its table's
/// text cache ([use]); the caches that depend on them start over when
/// they change.
@internal
class MzTimelinePainter {
  /// A painter of [controller]'s rows.
  MzTimelinePainter(this.controller);

  /// The timeline.
  final MzTimelineController controller;

  MzTimelineThemeData _style = MzTimelineThemeData.fallback;
  TextScaler _textScaler = TextScaler.noScaling;
  TextDirection _textDirection = TextDirection.ltr;
  bool _boldText = false;
  TextStyle? _boldBarTextStyle;
  TextStyle? _outsideBarTextStyleCache;
  MzTextCache? _textCache;

  /// How it looks: the style the last row painted with.
  MzTimelineThemeData get style => _style;

  // Reused on every row and frame: painting allocates no paints or paths.
  final Paint _fill = Paint();
  final Paint _stroke = Paint();
  // Draws with a cached shader; its color stays opaque, as the shader's
  // colors are multiplied by its opacity.
  final Paint _shaded = Paint();
  final Path _diamondPath = Path();

  // Cached grid & weekend geometry shared across all visible rows painted
  // in the same frame (recomputed only when visible days, startDay, scale
  // or row height change). Coordinates are stored relative to
  // `rect.left + c.xOfDay(firstDay)` (translated in Float64 on the canvas)
  // so Float32List line points keep sub-thousandth-pixel precision past
  // 131k px.
  int? _gridFirstDay;
  int? _gridLastDay;
  int? _gridStartDay;
  MzTimeScale? _gridScale;
  double _gridHeight = double.nan;
  Float64List _weekendRuns = Float64List(0);
  int _weekendCount = 0;
  Float64List _minorXs = Float64List(0);
  int _minorCount = 0;
  Float64List _majorXs = Float64List(0);
  int _majorCount = 0;
  Float32List _minorPoints = Float32List(0);
  Float32List _majorPoints = Float32List(0);

  final Map<Color, TextStyle> _onBarStyles = {};
  final Map<(Color, Color?, Color?), Color> _contrastInks = {};
  // Cached resolved theme style shared by all visible rows in a build pass.
  Object? _cachedTokens;
  MzTimelineThemeData? _cachedTheme;
  MzTimelineThemeData? _cachedStyleOverride;
  bool _cachedHighContrast = false;
  MzTimelineThemeData? _cachedResolvedStyle;

  /// Returns the resolved [MzTimelineThemeData] for [tokens], [theme],
  /// [styleOverride] and [highContrast], computing it via [compute] only
  /// when any input changes so visible rows share one resolution per pass.
  MzTimelineThemeData cachedStyle(
    Object tokens,
    MzTimelineThemeData? theme,
    MzTimelineThemeData? styleOverride, {
    required bool highContrast,
    required MzTimelineThemeData Function() compute,
  }) {
    if (_cachedResolvedStyle case final resolved?
        when identical(tokens, _cachedTokens) &&
            theme == _cachedTheme &&
            styleOverride == _cachedStyleOverride &&
            highContrast == _cachedHighContrast) {
      return resolved;
    }
    _cachedTokens = tokens;
    _cachedTheme = theme;
    _cachedStyleOverride = styleOverride;
    _cachedHighContrast = highContrast;
    return _cachedResolvedStyle = compute();
  }

  // Stripes and progress tracks are gradients made once per color. A few
  // colors are usual; the caches evict & dispose past [_kShaders] so that,
  // say, a preview whose opacity animates cannot grow them for good or
  // leak GPU/WASM shader handles.
  final Map<Color, Shader> _stripeShaders = {};
  final Map<Color, Shader> _trackShaders = {};
  final Map<(TextStyle, double), TextStyle> _fadedStyles = {};

  /// Releases all cached GPU shaders, styles, grid buffers and text cache
  /// references held by this painter.
  void dispose() {
    _shaded.shader = null;
    _disposeShaders(_stripeShaders);
    _disposeShaders(_trackShaders);
    _onBarStyles.clear();
    _contrastInks.clear();
    _fadedStyles.clear();
    _boldBarTextStyle = null;
    _outsideBarTextStyleCache = null;
    _textCache = null;
    _cachedTokens = null;
    _cachedTheme = null;
    _cachedStyleOverride = null;
    _cachedResolvedStyle = null;
    _clearGridCache();
  }

  void _clearGridCache() {
    _gridFirstDay = null;
    _gridLastDay = null;
    _gridStartDay = null;
    _gridScale = null;
    _gridHeight = double.nan;
    _weekendRuns = Float64List(0);
    _weekendCount = 0;
    _minorXs = Float64List(0);
    _minorCount = 0;
    _majorXs = Float64List(0);
    _majorCount = 0;
    _minorPoints = Float32List(0);
    _majorPoints = Float32List(0);
  }

  static void _disposeShaders(Map<Color, Shader> shaders) {
    for (final shader in shaders.values) {
      shader.dispose();
    }
    shaders.clear();
  }

  /// Paints with [style] (complete), [textScaler], [textDirection], and
  /// [boldText], laying labels out through [textCache] (the row's table's),
  /// from now on; a row calls it before it paints.
  void use(
    MzTimelineThemeData style,
    TextScaler textScaler,
    TextDirection textDirection,
    MzTextCache textCache, {
    bool boldText = false,
  }) {
    _textCache = textCache;
    if (style == _style &&
        textScaler == _textScaler &&
        textDirection == _textDirection &&
        boldText == _boldText) {
      return;
    }
    if (style != _style || boldText != _boldText) {
      _onBarStyles.clear();
      _contrastInks.clear();
      _fadedStyles.clear();
      _boldBarTextStyle = null;
      _outsideBarTextStyleCache = null;
    }
    _style = style;
    _textScaler = textScaler;
    _textDirection = textDirection;
    _boldText = boldText;
  }

  /// Cached WCAG-contrasting ink over [fill] (bounded at [_kOnBarStyles]
  /// entries) so editable row overlays never repeat luminance math per frame.
  Color contrastInk(Color fill, {Color? preferred, Color? backdrop}) {
    final key = (fill, preferred, backdrop);
    if (_contrastInks[key] case final cached?) return cached;
    if (_contrastInks.length >= _kOnBarStyles) {
      _contrastInks.remove(_contrastInks.keys.first);
    }
    return _contrastInks[key] = mzTimelineContrastInk(
      fill,
      preferred: preferred,
      backdrop: backdrop,
    );
  }

  TextStyle _baseBarTextStyle() {
    final base = style.barTextStyle!;
    if (!_boldText) return base;
    final weight = base.fontWeight;
    if (weight != null && weight.value >= FontWeight.bold.value) return base;
    return _boldBarTextStyle ??= base.copyWith(fontWeight: FontWeight.bold);
  }

  /// The label style for milestone and narrow-bar labels painted directly
  /// onto the cell surface ([MzTimelineThemeData.headerColor]), guaranteed to
  /// contrast >= 4.5:1 even in high-contrast mode where `barTextStyle.color`
  /// is chosen for the bar fill rather than the surface.
  TextStyle _outsideBarTextStyle() {
    if (_outsideBarTextStyleCache case final cached?) return cached;
    final base = _baseBarTextStyle();
    final ink = contrastInk(style.headerColor!, preferred: base.color);
    return _outsideBarTextStyleCache = base.color == ink
        ? base
        : base.copyWith(color: ink);
  }

  /// [text] in [style] on one line, from the table's text cache ([use]):
  /// let go of it ([MzCachedParagraph.discard]) once painted.
  MzCachedParagraph _textOf(String text, TextStyle style) {
    final cache = _textCache;
    assert(cache != null, 'A row paints its labels after use().');
    return cache!.paragraph(text, style, _textDirection, _textScaler);
  }

  /// The bar of [bar] in a row cell at [rect] (the column's full width).
  Rect barRect(Rect rect, MzTimelineBar bar) => mzTimelineBarRect(
    controller,
    style.barHeight!,
    rect,
    bar,
    textScaler: _textScaler,
  );

  /// Paints a row cell at [rect] with [bar] (null for none).
  void paintRow(Canvas canvas, Rect rect, MzTimelineBar? bar) {
    final clip = visibleClip(canvas, rect);
    if (clip.isEmpty) return;
    paintBackground(canvas, rect, clip);
    if (bar != null) paintBar(canvas, rect, clip, bar);
    paintToday(canvas, rect, clip);
  }

  /// The part of a cell at [rect] that is on screen.
  Rect visibleClip(Canvas canvas, Rect rect) {
    // The rows may paint under their pinned columns; keep to the part
    // on screen so labels kept in view stay readable. The canvas's clip
    // bounds are only a guess (on the web they can lag behind a resize),
    // so the part on screen comes from the table's layout when known.
    if (controller.visibleExtent case final extent?) {
      return rect.intersect(
        Rect.fromLTRB(
          rect.left + extent.start,
          rect.top,
          rect.left + extent.end,
          rect.bottom,
        ),
      );
    }
    return canvas.getLocalClipBounds().intersect(rect);
  }

  /// Paints the day grid of a cell at [rect] inside [clip]: non-working
  /// days and unit lines ([paintToday] draws today's line).
  void paintBackground(Canvas canvas, Rect rect, Rect clip) {
    final c = controller;
    final scale = c.scale;
    final style = this.style;
    final firstDay = c.dayAtX(clip.left - rect.left).floor();
    final lastDay = c.dayAtX(clip.right - rect.left).ceil();
    final height = rect.height;

    final rangeChanged =
        _gridFirstDay != firstDay ||
        _gridLastDay != lastDay ||
        _gridStartDay != c.startDay ||
        _gridScale != scale;
    if (rangeChanged) {
      _computeGridRuns(scale, firstDay, lastDay);
      _gridFirstDay = firstDay;
      _gridLastDay = lastDay;
      _gridStartDay = c.startDay;
      _gridScale = scale;
      _gridHeight = double.nan;
    }
    if (_gridHeight != height) {
      _minorPoints = _buildLinePoints(
        _minorXs,
        _minorCount,
        height,
        _minorPoints,
      );
      _majorPoints = _buildLinePoints(
        _majorXs,
        _majorCount,
        height,
        _majorPoints,
      );
      _gridHeight = height;
    }

    if (_weekendCount == 0 && _minorCount == 0 && _majorCount == 0) return;

    // Translate in Float64 so cached relative Float32 line points stay near 0
    // and never lose precision past 131k px.
    final originX = rect.left + c.xOfDay(firstDay);
    final translate = originX != 0 || rect.top != 0;
    if (translate) {
      canvas
        ..save()
        ..translate(originX, rect.top);
    }

    if (_weekendCount > 0) {
      final paint = _fill..color = style.weekendColor!;
      for (var i = 0; i < _weekendCount; i += 2) {
        canvas.drawRect(
          Rect.fromLTRB(_weekendRuns[i], 0, _weekendRuns[i + 1], height),
          paint,
        );
      }
    }

    if (_minorCount > 0) {
      canvas.drawRawPoints(
        ui.PointMode.lines,
        Float32List.sublistView(_minorPoints, 0, _minorCount * 4),
        _stroke
          ..color = style.gridColor!
          ..strokeWidth = 1,
      );
    }
    if (_majorCount > 0) {
      canvas.drawRawPoints(
        ui.PointMode.lines,
        Float32List.sublistView(_majorPoints, 0, _majorCount * 4),
        _stroke
          ..color = style.majorGridColor!
          ..strokeWidth = 1,
      );
    }
    if (translate) canvas.restore();
  }

  void _computeGridRuns(MzTimeScale scale, int firstDay, int lastDay) {
    final dayExtent = scale.dayExtent;

    // Non-working days, a run of them in one rectangle.
    var wCount = 0;
    if (scale.shadesDays) {
      final working = scale.workingDays;
      var day = firstDay;
      while (day <= lastDay) {
        if (working.contains(mzWeekdayOf(day))) {
          day++;
          continue;
        }
        final runStart = day;
        while (day <= lastDay && !working.contains(mzWeekdayOf(day))) {
          day++;
        }
        if (wCount + 2 > _weekendRuns.length) {
          final next = Float64List(math.max(16, _weekendRuns.length * 2))
            ..setRange(0, wCount, _weekendRuns);
          _weekendRuns = next;
        }
        _weekendRuns
          ..[wCount++] = (runStart - firstDay) * dayExtent
          ..[wCount++] = (day - firstDay) * dayExtent;
      }
    }
    _weekendCount = wCount;

    final unit = scale.gridUnit;
    if (unit != null) {
      final (xs, count) = _computeUnitXs(
        unit,
        scale.weekStart,
        firstDay,
        lastDay,
        dayExtent,
        _minorXs,
      );
      _minorXs = xs;
      _minorCount = count;
    } else {
      _minorCount = 0;
    }
    if (scale.tiers.first != unit) {
      final (xs, count) = _computeUnitXs(
        scale.tiers.first,
        scale.weekStart,
        firstDay,
        lastDay,
        dayExtent,
        _majorXs,
      );
      _majorXs = xs;
      _majorCount = count;
    } else {
      _majorCount = 0;
    }
  }

  static (Float64List, int) _computeUnitXs(
    MzTimeUnit unit,
    int weekStart,
    int firstDay,
    int lastDay,
    double dayExtent,
    Float64List buffer,
  ) {
    var xs = buffer;
    var count = 0;
    var day = unit.startOf(firstDay, weekStart: weekStart);
    while (day <= lastDay) {
      final relX = (day - firstDay) * dayExtent;
      if (relX >= -2.0) {
        if (count >= xs.length) {
          final next = Float64List(math.max(16, xs.length * 2))
            ..setRange(0, count, xs);
          xs = next;
        }
        xs[count++] = relX;
      }
      day = unit.nextStart(day);
    }
    return (xs, count);
  }

  static Float32List _buildLinePoints(
    Float64List xs,
    int count,
    double height,
    Float32List buffer,
  ) {
    final needed = count * 4;
    if (needed == 0) return buffer;
    var pts = buffer;
    if (needed > pts.length) {
      pts = Float32List(math.max(64, needed));
    }
    var j = 0;
    for (var i = 0; i < count; i++) {
      final x = xs[i];
      pts
        ..[j++] = x
        ..[j++] = 0
        ..[j++] = x
        ..[j++] = height;
    }
    return pts;
  }

  /// Paints today's line over a cell at [rect] inside [clip]; after the
  /// bar, so it shows on top.
  void paintToday(Canvas canvas, Rect rect, Rect clip) {
    final c = controller;
    final x = rect.left + c.xOfDay(c.todayDay + 0.5);
    if (x + 1 < clip.left || x - 1 > clip.right) return;
    canvas.drawRect(
      Rect.fromLTRB(x - 1, rect.top, x + 1, rect.bottom),
      _fill..color = style.todayColor!,
    );
  }

  /// Paints [bar] in a cell at [rect] and returns its painted bar [Rect];
  /// [opacity] below 1 for a preview or a placeholder.
  Rect paintBar(
    Canvas canvas,
    Rect rect,
    Rect clip,
    MzTimelineBar bar, {
    double opacity = 1,
  }) {
    final style = this.style;
    // A preview fades each color rather than painting in a layer of its
    // own; where its parts overlap they show through a little more.
    final baseColor = bar.color ?? style.barColor!;
    final color = _fade(baseColor, opacity);
    final box = barRect(rect, bar);
    final paint = _fill;

    // Planned dates under the bar.
    if (bar.baselineStart case final baseStart?) {
      final baseEnd = bar.baselineEnd ?? baseStart;
      final x0 = rect.left + controller.xOfDay(mzDayOf(baseStart));
      final x1 = rect.left + controller.xOfDay(mzDayOf(baseEnd) + 1);
      canvas.drawRRect(
        RRect.fromLTRBR(
          x0,
          box.bottom + 2,
          x1,
          box.bottom + 5,
          const Radius.circular(1.5),
        ),
        paint..color = _fade(style.baselineColor!, opacity),
      );
    }

    paint.color = color;
    if (bar.milestone) {
      _diamondPath
        ..reset()
        ..moveTo(box.center.dx, box.top)
        ..lineTo(box.right, box.center.dy)
        ..lineTo(box.center.dx, box.bottom)
        ..lineTo(box.left, box.center.dy)
        ..close();
      canvas.drawPath(_diamondPath, paint);
      _label(canvas, bar.label, box, clip, opacity);
      return box;
    }

    // The radius as drawn: no more than half the bar's height or width,
    // and never negative on degenerate rows.
    final radius = Radius.circular(
      math.max(
        0,
        math.min(style.barRadius!, math.min(box.width, box.height) / 2),
      ),
    );
    if (bar.striped) {
      // One fill with a repeated gradient (no line per stripe, no clip),
      // drawn from the bar's corner so the stripes move with it.
      canvas
        ..save()
        ..translate(box.left, box.top)
        ..drawRRect(
          RRect.fromLTRBR(0, 0, box.width, box.height, radius),
          _shaded..shader = _stripes(color),
        )
        ..restore();
    } else {
      canvas.drawRRect(RRect.fromRectAndRadius(box, radius), paint);
    }

    if (bar.progress case final progress?) {
      _paintProgress(canvas, box, radius, progress.clamp(0.0, 1.0), opacity);
    }

    final label = bar.label;
    if (label == null || label.isEmpty) return box;
    // Fast-path narrow bars that can never fit a label inside: avoids a
    // wasted _onBar lookup when the color differs from outsideBarTextStyle.
    if (box.width <= 12) {
      _label(canvas, label, box, clip, opacity);
      return box;
    }
    final outsideStyle = _outsideBarTextStyle();
    final onBarStyle = _onBar(baseColor);
    final text = _textOf(label, _faded(onBarStyle, opacity));
    if (text.width + 12 <= box.width) {
      // Inside, kept on screen while the bar is.
      final double x;
      if (_textDirection == TextDirection.rtl) {
        x = math.max(
          box.left + 6,
          math.min(box.right - 6 - text.width, clip.right - 6 - text.width),
        );
      } else {
        x = math.min(
          math.max(box.left + 6, clip.left + 6),
          box.right - 6 - text.width,
        );
      }
      text.paint(canvas, Offset(x, box.center.dy - text.height / 2));
      text.discard();
    } else if (onBarStyle == outsideStyle) {
      _paintOutsideParagraph(canvas, text, box, clip);
      text.discard();
    } else {
      text.discard();
      _label(canvas, label, box, clip, opacity);
    }
    return box;
  }

  /// Paints [progress] along the bottom of the bar at [box], whose
  /// corners have [radius].
  ///
  /// The track and the part done are the bar's own rounded shape (cut at
  /// the progress) under a gradient that is clear above the bottom
  /// [_kTrack] pixels, so they follow the bar's rounded ends without a
  /// clip; only a progress that ends within a rounded end clips, to a
  /// rect.
  void _paintProgress(
    Canvas canvas,
    Rect box,
    Radius radius,
    double progress,
    double opacity,
  ) {
    final style = this.style;
    // Drawn from the bar's bottom, where the gradients start.
    canvas
      ..save()
      ..translate(0, box.bottom)
      ..drawRRect(
        RRect.fromLTRBR(box.left, -box.height, box.right, 0, radius),
        _shaded..shader = _track(_fade(style.progressTrackColor!, opacity)),
      );
    if (progress > 0) {
      _shaded.shader = _track(_fade(style.progressColor!, opacity));
      final x = box.left + box.width * progress;
      if (progress == 1) {
        canvas.drawRRect(
          RRect.fromLTRBR(box.left, -box.height, box.right, 0, radius),
          _shaded,
        );
      } else if (x >= box.left + radius.x && x <= box.right - radius.x) {
        canvas.drawRRect(
          RRect.fromLTRBAndCorners(
            box.left,
            -box.height,
            x,
            0,
            topLeft: radius,
            bottomLeft: radius,
          ),
          _shaded,
        );
      } else {
        canvas
          ..clipRect(Rect.fromLTRB(box.left, -box.height, x, 0))
          ..drawRRect(
            RRect.fromLTRBR(box.left, -box.height, box.right, 0, radius),
            _shaded,
          );
      }
    }
    canvas.restore();
  }

  void _label(
    Canvas canvas,
    String? label,
    Rect box,
    Rect clip,
    double opacity,
  ) {
    if (label == null || label.isEmpty) return;
    final placeLeft =
        _textDirection == TextDirection.rtl && box.left - 6 > clip.left;
    if (!placeLeft && box.right + 6 >= clip.right) return;
    final text = _textOf(label, _faded(_outsideBarTextStyle(), opacity));
    _paintOutsideParagraph(canvas, text, box, clip);
    text.discard();
  }

  void _paintOutsideParagraph(
    Canvas canvas,
    MzCachedParagraph text,
    Rect box,
    Rect clip,
  ) {
    final placeLeft =
        _textDirection == TextDirection.rtl && box.left - 6 > clip.left;
    final x = placeLeft ? box.left - 6 - text.width : box.right + 6;
    if (x >= clip.right || x + text.width <= clip.left) return;
    final y = box.center.dy - text.height / 2;
    final needsClip = x < clip.left || x + text.width > clip.right;
    if (needsClip) {
      canvas
        ..save()
        ..clipRect(clip);
    }
    text.paint(canvas, Offset(x, y));
    if (needsClip) canvas.restore();
  }

  /// The label style on a bar of [color]: chooses a WCAG-contrasting ink
  /// over [color] (bounded cache of [_kOnBarStyles] colors).
  TextStyle _onBar(Color color) {
    if (_onBarStyles[color] case final cached?) return cached;
    if (_onBarStyles.length >= _kOnBarStyles) {
      _onBarStyles.remove(_onBarStyles.keys.first);
    }
    final base = _baseBarTextStyle();
    final ink = contrastInk(
      color,
      preferred: base.color,
      backdrop: style.headerColor,
    );
    return _onBarStyles[color] = base.color == ink
        ? base
        : base.copyWith(color: ink);
  }

  /// [style] at [opacity].
  TextStyle _faded(TextStyle style, double opacity) {
    final color = style.color;
    if (opacity == 1 || color == null) return style;
    final key = (style, opacity);
    if (_fadedStyles[key] case final faded?) return faded;
    if (_fadedStyles.length >= _kShaders) {
      _fadedStyles.remove(_fadedStyles.keys.first);
    }
    return _fadedStyles[key] = style.copyWith(color: _fade(color, opacity));
  }

  /// Stripes 3 pixels wide every 8 pixels along the bar, leaning right,
  /// over the bar's [color] at 35%: a gradient across the stripes,
  /// repeated.
  Shader _stripes(Color color) {
    if (_stripeShaders[color] case final shader?) return shader;
    if (_stripeShaders.length >= _kShaders) {
      final oldestKey = _stripeShaders.keys.first;
      final oldest = _stripeShaders.remove(oldestKey);
      if (identical(_shaded.shader, oldest)) _shaded.shader = null;
      oldest?.dispose();
    }
    final faded = color.withValues(alpha: color.a * 0.35);
    // From one stripe to the next across them: 8 / sqrt(2) pixels. The
    // stripe takes 3 of them (0.53), with edges about a pixel soft along
    // the bar (0.125), as drawn lines would have.
    return _stripeShaders[color] = ui.Gradient.linear(
      Offset.zero,
      const Offset(4, 4),
      [faded, color, color, faded, faded],
      const [0, 0.125, 0.53, 0.655, 1],
      TileMode.repeated,
    );
  }

  /// [color] in the bottom [_kTrack] pixels, clear above them, from a
  /// bar bottom at y = 0.
  Shader _track(Color color) {
    if (_trackShaders[color] case final shader?) return shader;
    if (_trackShaders.length >= _kShaders) {
      final oldestKey = _trackShaders.keys.first;
      final oldest = _trackShaders.remove(oldestKey);
      if (identical(_shaded.shader, oldest)) _shaded.shader = null;
      oldest?.dispose();
    }
    const clear = Color(0x00000000);
    return _trackShaders[color] = ui.Gradient.linear(
      const Offset(0, -_kTrack - 1),
      const Offset(0, -_kTrack + 1),
      [clear, clear, color, color],
      const [0, 0.5, 0.5, 1],
    );
  }

  static Color _fade(Color color, double opacity) =>
      opacity == 1 ? color : color.withValues(alpha: color.a * opacity);
}

/// How tall the progress track along a bar's bottom is.
const double _kTrack = 3;

/// How many colors the row painter keeps a shader (or faded label style)
/// for.
const int _kShaders = 16;

/// How many colors the row painter caches an on-bar label style for.
const int _kOnBarStyles = 64;

/// Whether [color] is dark, so that text on it should be light.
@internal
bool mzTimelineIsDark(Color color) => mzTimelineIsDarkColor(color);

/// The bar of [bar] in a row cell of [controller]'s column at [rect] (the
/// column's full width), [barHeight] high at most (scaled with
/// [textScaler]): where the rows paint it and the dependency lines join it.
@internal
Rect mzTimelineBarRect(
  MzTimelineController controller,
  double barHeight,
  Rect rect,
  MzTimelineBar bar, {
  TextScaler textScaler = TextScaler.noScaling,
}) {
  final start = mzDayOf(bar.start);
  final end = math.max(mzDayOf(bar.end) + 1, start + 1);
  final scaled = math.max(barHeight, textScaler.scale(barHeight));
  final maxHeight = math.max(0, rect.height - 4).toDouble();
  final h = math.min(scaled, maxHeight);
  final top = rect.center.dy - h / 2;
  if (bar.milestone) {
    final cx = rect.left + controller.xOfDay(start + 0.5);
    return Rect.fromLTWH(cx - h / 2, top, h, h);
  }
  return Rect.fromLTRB(
    rect.left + controller.xOfDay(start),
    top,
    rect.left + controller.xOfDay(end),
    top + h,
  );
}
