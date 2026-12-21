// A timeline row cell: one leaf render object that paints the row's bar
// over the day grid, and, with editing, the State around it that people
// move a bar with (dragging it), change its dates with (dragging its
// ends), draw a bar in a row without one with, and see the dates on a
// card while hovering. The table and the app own the data: the cell
// reports the new dates through MzTimelineEditing's callbacks.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_slivers/mz_slivers.dart'
    show MzLazySemanticsMixin, MzSemanticsAnnotation;
import 'package:mz_table/extension.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/timeline/mz_time_scale.dart';
import 'package:mz_table/src/timeline/mz_timeline_bar.dart';
import 'package:mz_table/src/timeline/mz_timeline_controller.dart';
import 'package:mz_table/src/timeline/mz_timeline_editing.dart';
import 'package:mz_table/src/timeline/mz_timeline_localizations.dart';
import 'package:mz_table/src/timeline/mz_timeline_semantics.dart';
import 'package:mz_table/src/timeline/mz_timeline_theme.dart';

/// One row's timeline cell: a leaf that paints the row's [bar] over the
/// day grid with the controller's shared painter (and, in an editable
/// cell, what the pointer shows: a drag's preview, the dots, the arrow to
/// a bar off screen).
@internal
class MzTimelineRowCell extends LeafRenderObjectWidget {
  /// The cell of row [cell] showing [bar].
  const MzTimelineRowCell({
    required this.controller,
    required this.cell,
    required this.bar,
    required this.style,
    this.semanticsLabel,
    this.labels,
    super.key,
  }) : _look = null,
       _edits = null,
       _canChange = false,
       _canCreate = false,
       _editable = false,
       _focused = false,
       _focusable = false;

  const MzTimelineRowCell._edited({
    required this.controller,
    required this.cell,
    required this.bar,
    required this.style,
    required this.labels,
    required MzTimelineEdits this._edits,
    required this._canChange,
    required this._canCreate,
    required this._editable,
    required this._focused,
    required this._focusable,
    required _MzLook this._look,
  }) : semanticsLabel = null;

  /// The timeline.
  final MzTimelineController controller;

  /// Where the cell is.
  final MzTableVicinity cell;

  /// The row's bar, or null.
  final MzTimelineBar? bar;

  /// The style over the timeline theme.
  final MzTimelineThemeData? style;

  /// Optional explicit label override for screen readers.
  final String? semanticsLabel;

  /// Localized strings for lazy semantics formatting.
  final MzTimelineLocalizations? labels;

  final MzTimelineEdits? _edits;
  final bool _canChange;
  final bool _canCreate;
  final bool _editable;
  final bool _focused;
  final bool _focusable;
  final _MzLook? _look;

  MzTimelineThemeData _resolveStyle(BuildContext context) {
    final tokens = MzTableTokens.of(context);
    final theme = context
        .dependOnInheritedWidgetOfExactType<MzTimelineTheme>()
        ?.data;
    final highContrast = MediaQuery.maybeHighContrastOf(context) ?? false;
    return controller.painter.cachedStyle(
      tokens,
      theme,
      style,
      highContrast: highContrast,
      compute: () => MzTimelineThemeData.of(context).merge(style),
    );
  }

  static (MzTimelineSemanticsResolver?, String?) _semanticsOf(
    BuildContext context,
  ) {
    final resolver = MzTimelineSemantics.maybeOf(context);
    if (resolver == null) return (null, null);
    return (resolver, MzTimelineSemantics.scopeIdOf(context));
  }

  @override
  RenderMzTimelineRowCell createRenderObject(BuildContext context) {
    final (resolver, scopeId) = _semanticsOf(context);
    return RenderMzTimelineRowCell._(
      controller: controller,
      cell: cell,
      bar: bar,
      style: _resolveStyle(context),
      textScaler: MediaQuery.textScalerOf(context),
      textDirection: Directionality.of(context),
      boldText: MediaQuery.boldTextOf(context),
      disableAnimations: MediaQuery.maybeDisableAnimationsOf(context) ?? false,
      textCache: _textCacheOf(context),
      semanticsLabel: semanticsLabel,
      labels: labels ?? MzTimelineLocalizations.of(context),
      resolver: resolver,
      scopeId: scopeId,
      onAnnounce: (message) => mzTimelineAnnounce(context, message),
      edits: _edits,
      canChange: _canChange,
      canCreate: _canCreate,
      editable: _editable,
      focused: _focused,
      focusable: _focusable,
      look: _look,
    );
  }

  /// The text cache of the table the cell is in, which lays its labels
  /// out as the table's painted cells lay theirs.
  static MzTextCache _textCacheOf(BuildContext context) {
    final cache = MzTextCache.maybeOf(context);
    assert(cache != null, 'A timeline cell is a cell of a table.');
    return cache!;
  }

  @override
  void updateRenderObject(
    BuildContext context,
    RenderMzTimelineRowCell renderObject,
  ) {
    final (resolver, scopeId) = _semanticsOf(context);
    renderObject._update(
      controller: controller,
      cell: cell,
      bar: bar,
      style: _resolveStyle(context),
      textScaler: MediaQuery.textScalerOf(context),
      textDirection: Directionality.of(context),
      boldText: MediaQuery.boldTextOf(context),
      disableAnimations: MediaQuery.maybeDisableAnimationsOf(context) ?? false,
      textCache: _textCacheOf(context),
      semanticsLabel: semanticsLabel,
      labels: labels ?? MzTimelineLocalizations.of(context),
      resolver: resolver,
      scopeId: scopeId,
      onAnnounce: (message) => mzTimelineAnnounce(context, message),
      edits: _edits,
      canChange: _canChange,
      canCreate: _canCreate,
      editable: _editable,
      focused: _focused,
      focusable: _focusable,
      look: _look,
    );
  }
}

/// What an editable cell shows over its bar.
typedef _MzLook = ({
  _MzZone zone,
  bool dragging,
  bool focused,
  bool touchSelected,
  ({int start, int end})? preview,
  int? hoverDay,
  int newBarDays,
  bool arrows,
  bool links,
});

/// The render object of a [MzTimelineRowCell]: where it is ([cell]) and
/// its [bar], which a dependency drawn onto it finds by hit testing.
@internal
class RenderMzTimelineRowCell extends RenderBox with MzLazySemanticsMixin {
  RenderMzTimelineRowCell._({
    required this._controller,
    required this.cell,
    required this.bar,
    required this._style,
    required this._textScaler,
    required this._textDirection,
    required this._boldText,
    required this._disableAnimations,
    required this._textCache,
    required this._semanticsLabel,
    required this._labels,
    required this._resolver,
    required this._scopeId,
    required this._onAnnounce,
    required this._edits,
    required this._canChange,
    required this._canCreate,
    required this._editable,
    required this._focused,
    required this._focusable,
    required this._look,
  });

  MzTimelineController get controller => _controller;
  MzTimelineController _controller;

  /// Where the cell is.
  MzTableVicinity cell;

  /// The row's bar, or null.
  MzTimelineBar? bar;

  MzTimelineThemeData _style;
  TextScaler _textScaler;
  TextDirection _textDirection;
  bool _boldText;
  bool _disableAnimations;
  MzTextCache _textCache;
  String? _semanticsLabel;
  MzTimelineLocalizations _labels;
  MzTimelineSemanticsResolver? _resolver;
  String? _scopeId;
  ValueChanged<String> _onAnnounce;
  MzTimelineEdits? _edits;
  bool _canChange;
  bool _canCreate;
  bool _editable;
  bool _focused;
  bool _focusable;
  _MzLook? _look;
  bool _listeningLinks = false;
  SemanticsNode? _barNode;
  SemanticsNode? _arrowNode;

  // Reused across paints to avoid per-frame Paint / Path allocations.
  final Paint _editStroke = Paint()..style = PaintingStyle.stroke;
  final Paint _editFill = Paint();
  final Path _arrowPath = Path();

  String? get semanticsLabel => _semanticsLabel;

  void _update({
    required MzTimelineController controller,
    required MzTableVicinity cell,
    required MzTimelineBar? bar,
    required MzTimelineThemeData style,
    required TextScaler textScaler,
    required TextDirection textDirection,
    required bool boldText,
    required bool disableAnimations,
    required MzTextCache textCache,
    required String? semanticsLabel,
    required MzTimelineLocalizations labels,
    required MzTimelineSemanticsResolver? resolver,
    required String? scopeId,
    required ValueChanged<String> onAnnounce,
    required MzTimelineEdits? edits,
    required bool canChange,
    required bool canCreate,
    required bool editable,
    required bool focused,
    required bool focusable,
    required _MzLook? look,
  }) {
    var needsPaint = false;
    var needsSemantics = false;
    _onAnnounce = onAnnounce;

    if (!identical(controller, _controller)) {
      if (attached) {
        _detachController(_controller);
        _attachController(controller, listenLinks: edits?.links ?? false);
      }
      _controller = controller;
      needsPaint = true;
      needsSemantics = true;
    } else if (attached) {
      final wantLinks = edits?.links ?? false;
      if (wantLinks != _listeningLinks) {
        if (wantLinks) {
          _controller.linkFrom.addListener(_onLinkFromChanged);
        } else {
          _controller.linkFrom.removeListener(_onLinkFromChanged);
        }
        _listeningLinks = wantLinks;
      }
    }

    if (cell != this.cell) {
      this.cell = cell;
      needsSemantics = true;
    }
    if (bar != this.bar) {
      this.bar = bar;
      needsPaint = true;
      needsSemantics = true;
    }
    if (style != _style) {
      _style = style;
      needsPaint = true;
    }
    if (textScaler != _textScaler) {
      _textScaler = textScaler;
      needsPaint = true;
      needsSemantics = true;
    }
    if (textDirection != _textDirection) {
      _textDirection = textDirection;
      needsPaint = true;
      needsSemantics = true;
    }
    if (boldText != _boldText) {
      _boldText = boldText;
      needsPaint = true;
    }
    _disableAnimations = disableAnimations;
    if (!identical(textCache, _textCache)) {
      _textCache = textCache;
      needsPaint = true;
    }
    if (semanticsLabel != _semanticsLabel) {
      _semanticsLabel = semanticsLabel;
      needsSemantics = true;
    }
    if (labels != _labels) {
      _labels = labels;
      needsSemantics = true;
    }
    if (resolver != _resolver) {
      _resolver = resolver;
      needsSemantics = true;
    }
    if (scopeId != _scopeId) {
      _scopeId = scopeId;
      needsSemantics = true;
    }
    if (_edits?.editing != edits?.editing ||
        (_edits == null) != (edits == null)) {
      needsSemantics = true;
    }
    _edits = edits;
    if (canChange != _canChange ||
        canCreate != _canCreate ||
        editable != _editable) {
      _canChange = canChange;
      _canCreate = canCreate;
      _editable = editable;
      needsSemantics = true;
    }
    if (focused != _focused) {
      _focused = focused;
      needsSemantics = true;
    }
    if (focusable != _focusable) {
      _focusable = focusable;
      needsSemantics = true;
    }
    if (look != _look) {
      _look = look;
      needsPaint = true;
    }

    if (needsPaint) markNeedsPaint();
    if (needsSemantics) markNeedsSemanticsUpdate();
  }

  /// The bar's rect in this cell, or null without one.
  Rect? get barRect {
    final bar = this.bar;
    if (bar == null || !hasSize) return null;
    _controller.painter.use(
      _style,
      _textScaler,
      _textDirection,
      _textCache,
      boldText: _boldText,
    );
    return _controller.painter.barRect(Offset.zero & size, bar);
  }

  void _onLinkFromChanged() {
    if (owner?.semanticsOwner != null) markNeedsSemanticsUpdate();
  }

  void _onControllerChanged() {
    markNeedsPaint();
    if (owner?.semanticsOwner != null && bar != null) {
      markNeedsSemanticsUpdate();
    }
  }

  void _attachController(
    MzTimelineController ctrl, {
    required bool listenLinks,
  }) {
    // headerRepaint is a single local notifier on controller (merging axis,
    // scroll, and a single controller-level systemFonts forwarder).
    ctrl.headerRepaint.addListener(_onControllerChanged);
    _listeningLinks = listenLinks;
    if (listenLinks) ctrl.linkFrom.addListener(_onLinkFromChanged);
  }

  void _detachController(MzTimelineController ctrl) {
    ctrl.headerRepaint.removeListener(_onControllerChanged);
    if (_listeningLinks) {
      ctrl.linkFrom.removeListener(_onLinkFromChanged);
      _listeningLinks = false;
    }
  }

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    if (!shouldResolveSemantics) return;
    config
      ..isSemanticBoundary = true
      ..textDirection = _textDirection;
    final bar = this.bar;
    final edits = _edits;
    final words = _labels;
    final resolver = _resolver;
    if (bar == null) {
      if (_focusable) {
        config.isFocused = _focused;
      }
      final canCreate = edits != null && _canCreate;
      config.label = _semanticsLabel ?? words.emptyCell;
      if (canCreate) {
        config
          ..isButton = true
          ..onTap = () => edits.create(cell, null, null, words, _onAnnounce);
      } else {
        config.isReadOnly = true;
      }
      if (edits != null) {
        final actions = edits.actionsFor(
          cell,
          bar: null,
          canChange: false,
          canCreate: _canCreate,
          words: words,
          linkFrom: _controller.linkFrom,
          onAnnounce: _onAnnounce,
          disableAnimations: _disableAnimations,
        );
        if (actions != null) config.customSemanticsActions = actions;
      }
      if (resolver != null && !resolver.isDisabled) {
        resolver.applyTo(
          config,
          MzTimelineCellTarget(
            rowIndex: cell.row,
            columnId: cell.column,
            rowKey: cell.rowKey,
            hasBar: false,
            scopeId: _scopeId,
          ),
          textDirection: _textDirection,
          preserveRole: true,
          preserveBoundary: true,
        );
      }
      return;
    }

    // Non-button cell container hosting sibling bar and optional offscreen
    // arrow SemanticsNodes so MzTimelineCellTarget and MzTimelineBarTarget
    // never clobber each other and button > button nesting never occurs.
    config.explicitChildNodes = true;
    if (resolver != null && !resolver.isDisabled) {
      resolver.applyTo(
        config,
        MzTimelineCellTarget(
          rowIndex: cell.row,
          columnId: cell.column,
          rowKey: cell.rowKey,
          hasBar: true,
          scopeId: _scopeId,
        ),
        textDirection: _textDirection,
        preserveRole: true,
        preserveBoundary: true,
      );
    }
  }

  @override
  void assembleSemanticsNode(
    SemanticsNode node,
    SemanticsConfiguration config,
    Iterable<SemanticsNode> children,
  ) {
    final bar = this.bar;
    if (!shouldResolveSemantics || bar == null || !hasSize) {
      _barNode = null;
      _arrowNode = null;
      super.assembleSemanticsNode(node, config, children);
      return;
    }
    final edits = _edits;
    final words = _labels;
    final resolver = _resolver;
    final cellRect = Offset.zero & size;
    final box = barRect;
    final arrow = box == null ? null : _arrowAt(_controller, cellRect, box);
    final offscreenForward = arrow == null
        ? null
        : arrow.$1 == _MzZone.arrowForward;

    final dates = bar.milestone
        ? words.date(bar.start)
        : words.dateRange(bar.start, bar.end);
    final progressPercent = switch (bar.progress) {
      final p? when p.isFinite => (p.clamp(0.0, 1.0) * 100).round(),
      _ => null,
    };
    final baselineDates = switch (bar.baselineStart) {
      final baseStart? => words.dateRange(
        baseStart,
        bar.baselineEnd ?? baseStart,
      ),
      null => null,
    };
    final barConfig = SemanticsConfiguration()
      ..isSemanticBoundary = true
      ..textDirection = _textDirection
      ..label =
          _semanticsLabel ??
          words.barDetailsSemantics(
            bar.label,
            dates,
            milestone: bar.milestone,
            progressPercent: progressPercent,
            baselineDates: baselineDates,
            striped: bar.striped,
            offscreenForward: offscreenForward,
          );
    if (_focusable) {
      barConfig.isFocused = _focused;
    }
    if (edits != null) {
      if (edits.editing.onTap != null) {
        barConfig
          ..isButton = true
          ..onTap = () => edits.editing.onTap!(cell);
      }
      final canMutate =
          _editable &&
          (edits.editing.onChanged != null ||
              edits.editing.onLinkCreated != null);
      if (!canMutate) {
        barConfig.isReadOnly = true;
      }
      final actions = edits.actionsFor(
        cell,
        bar: bar,
        canChange: _canChange,
        canCreate: _canCreate,
        words: words,
        linkFrom: _controller.linkFrom,
        onAnnounce: _onAnnounce,
        disableAnimations: _disableAnimations,
      );
      if (actions != null) barConfig.customSemanticsActions = actions;
    } else {
      barConfig.isReadOnly = true;
    }
    if (resolver != null && !resolver.isDisabled) {
      resolver.applyTo(
        barConfig,
        MzTimelineBarTarget(
          rowIndex: cell.row,
          columnId: cell.column,
          rowKey: cell.rowKey,
          milestone: bar.milestone,
          scopeId: _scopeId,
        ),
        textDirection: _textDirection,
        preserveRole: true,
        preserveBoundary: true,
      );
    }

    final visible = _controller.visibleExtent;
    var barNodeRect = visible == null
        ? cellRect
        : Rect.fromLTRB(
            visible.start.clamp(0, size.width),
            0,
            visible.end.clamp(0, size.width),
            size.height,
          );
    if (barNodeRect.isEmpty) barNodeRect = cellRect;

    SemanticsNode? arrowChild;
    if (arrow != null && edits != null && edits.editing.offscreenArrows) {
      final (side, chip) = arrow;
      final forward = side == _MzZone.arrowForward;
      final arrowRect = _arrowHitRect(cellRect, side, chip);
      if (!arrowRect.isEmpty) {
        if (side == _MzZone.arrowBack && barNodeRect.right > arrowRect.right) {
          barNodeRect = Rect.fromLTRB(
            arrowRect.right,
            barNodeRect.top,
            barNodeRect.right,
            barNodeRect.bottom,
          );
        } else if (side == _MzZone.arrowForward &&
            barNodeRect.left < arrowRect.left) {
          barNodeRect = Rect.fromLTRB(
            barNodeRect.left,
            barNodeRect.top,
            arrowRect.left,
            barNodeRect.bottom,
          );
        }
        final arrowConfig = SemanticsConfiguration()
          ..isSemanticBoundary = true
          ..isButton = true
          ..textDirection = _textDirection
          ..label = words.scrollToBarDirection(forward: forward)
          ..onTap = () => edits.showBar(
            cell.row,
            disableAnimations: _disableAnimations,
            words: words,
            onAnnounce: _onAnnounce,
          );
        if (resolver != null && !resolver.isDisabled) {
          resolver.applyTo(
            arrowConfig,
            MzTimelineOffscreenArrowTarget(
              rowIndex: cell.row,
              columnId: cell.column,
              rowKey: cell.rowKey,
              forward: forward,
              scopeId: _scopeId,
            ),
            textDirection: _textDirection,
            preserveRole: true,
            preserveBoundary: true,
          );
        }
        arrowChild = (_arrowNode ??= SemanticsNode(showOnScreen: showOnScreen))
          ..rect = arrowRect;
        MzLazySemanticsMixin.markDirtyIfIdentifierChanged(
          arrowChild,
          arrowConfig,
        );
        arrowChild.updateWith(config: arrowConfig);
      } else {
        _arrowNode = null;
      }
    } else {
      _arrowNode = null;
    }

    final barChild = (_barNode ??= SemanticsNode(showOnScreen: showOnScreen))
      ..rect = barNodeRect;
    MzLazySemanticsMixin.markDirtyIfIdentifierChanged(barChild, barConfig);
    barChild.updateWith(config: barConfig);
    super.assembleSemanticsNode(node, config, [
      ...children,
      barChild,
      ?arrowChild,
    ]);
  }

  @override
  void clearSemantics() {
    _barNode = null;
    _arrowNode = null;
    super.clearSemantics();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _attachController(_controller, listenLinks: _edits?.links ?? false);
  }

  @override
  void detach() {
    _barNode = null;
    _arrowNode = null;
    _detachController(_controller);
    super.detach();
  }

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  bool hitTestSelf(Offset position) => true;

  @override
  void paint(PaintingContext context, Offset offset) {
    final painter = _controller.painter
      ..use(
        _style,
        _textScaler,
        _textDirection,
        _textCache,
        boldText: _boldText,
      );
    final look = _look;
    if (look == null) {
      painter.paintRow(context.canvas, offset & size, bar);
      return;
    }
    final canvas = context.canvas;
    final rect = offset & size;
    final clip = painter.visibleClip(canvas, rect);
    if (clip.isEmpty) return;
    painter.paintBackground(canvas, rect, clip);
    _paintEdited(canvas, rect, clip, look);
    painter.paintToday(canvas, rect, clip);
  }

  void _paintEdited(Canvas canvas, Rect rect, Rect clip, _MzLook look) {
    final painter = _controller.painter;
    final style = painter.style;
    final bar = this.bar;
    final preview = look.preview;
    if (bar == null) {
      final ghost = switch ((preview, look.hoverDay)) {
        (final p?, _) => p,
        (null, final day?) => (start: day, end: day + look.newBarDays - 1),
        _ => null,
      };
      if (ghost != null) {
        painter.paintBar(
          canvas,
          rect,
          clip,
          MzTimelineBar(
            start: mzDateOfDay(ghost.start),
            end: mzDateOfDay(ghost.end),
          ),
          opacity: preview == null ? 0.35 : 0.7,
        );
      }
      return;
    }
    final shown = preview == null
        ? bar
        : MzTimelineBar(
            start: mzDateOfDay(preview.start),
            end: mzDateOfDay(preview.end),
            label: bar.label,
            color: bar.color,
            progress: bar.progress,
            milestone: bar.milestone,
            striped: bar.striped,
            baselineStart: bar.baselineStart,
            baselineEnd: bar.baselineEnd,
          );
    final origBox = preview != null
        ? painter.paintBar(canvas, rect, clip, bar, opacity: 0.3)
        : null;
    final shownBox = painter.paintBar(canvas, rect, clip, shown);
    final barBox = origBox ?? shownBox;

    final zone = look.zone;
    final hovered = zone.onBar;
    final showDots =
        (hovered || look.focused || look.touchSelected) &&
        look.links &&
        !look.dragging;
    final showGrips = hovered && !bar.milestone;
    (_MzZone, Rect)? arrow;
    if (look.arrows && !look.dragging) {
      final visible = _controller.visibleExtent;
      if (visible != null &&
          (barBox.right < rect.left + visible.start ||
              barBox.left > rect.left + visible.end)) {
        arrow = _arrowAt(_controller, rect, barBox);
      }
    }
    if (!showDots && !showGrips && arrow == null) return;

    final barColor = bar.color ?? style.barColor!;
    final surface = style.headerColor!;

    if (showDots) {
      _editFill.color = surface;
      _editStroke
        ..color = painter.contrastInk(
          surface,
          preferred: style.barTextStyle?.color,
        )
        ..strokeWidth = 1.5;
      final cy = barBox.center.dy;
      final rStart = zone == _MzZone.linkStart ? 6.0 : 4.5;
      final rEnd = zone == _MzZone.linkEnd ? 6.0 : 4.5;
      final cStart = Offset(barBox.left - _kDotGap, cy);
      final cEnd = Offset(barBox.right + _kDotGap, cy);
      canvas
        ..drawCircle(cStart, rStart, _editFill)
        ..drawCircle(cStart, rStart, _editStroke)
        ..drawCircle(cEnd, rEnd, _editFill)
        ..drawCircle(cEnd, rEnd, _editStroke);
    }
    if (showGrips) {
      _editStroke
        ..color = painter.contrastInk(
          surface,
          preferred: style.barTextStyle?.color,
        )
        ..strokeWidth = 1.5;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          shownBox.inflate(1),
          Radius.circular(style.barRadius! + 1),
        ),
        _editStroke,
      );
      // Grips at both ends (inside the bar, contrasting with barColor).
      _editStroke.color = painter.contrastInk(barColor, backdrop: surface);
      final cy = shownBox.center.dy;
      final gripHalf = math
          .min(4, math.max(0, shownBox.height / 2 - 2))
          .toDouble();
      if (gripHalf > 0 && shownBox.width >= 12) {
        canvas
          ..drawLine(
            Offset(shownBox.left + 4, cy - gripHalf),
            Offset(shownBox.left + 4, cy + gripHalf),
            _editStroke,
          )
          ..drawLine(
            Offset(shownBox.right - 4, cy - gripHalf),
            Offset(shownBox.right - 4, cy + gripHalf),
            _editStroke,
          );
      }
    }
    if (arrow case (final side, final chip)) {
      _editFill.color = barColor;
      canvas.drawRRect(
        RRect.fromRectAndRadius(chip, const Radius.circular(4)),
        _editFill,
      );
      final c = chip.center;
      final dir = side == _MzZone.arrowBack ? -1.0 : 1.0;
      _arrowPath
        ..reset()
        ..moveTo(c.dx - 3 * dir, c.dy - 5)
        ..lineTo(c.dx + 3 * dir, c.dy)
        ..lineTo(c.dx - 3 * dir, c.dy + 5);
      _editStroke
        ..color = painter.contrastInk(barColor, backdrop: surface)
        ..strokeWidth = 2;
      canvas.drawPath(_arrowPath, _editStroke);
    }
  }
}

/// What is under the pointer in an editable cell.
enum _MzZone {
  none,
  body,
  start,
  end,
  empty,
  arrowBack,
  arrowForward,
  linkStart,
  linkEnd;

  /// Whether the zone is on the bar (its body, ends or dots).
  bool get onBar =>
      this == body ||
      this == start ||
      this == end ||
      this == linkStart ||
      this == linkEnd;

  bool get link => this == linkStart || this == linkEnd;
}

/// What is at [position] in the cell at [rect] of row [row] of [edits]'
/// column; a [touch] grabs a bar's end or link dot from further away.
_MzZone _zoneIn(
  MzTimelineEdits edits,
  int row,
  Rect rect,
  Offset position, {
  bool touch = false,
}) {
  final bar = edits.barOf(row);
  final editing = edits.editing;
  final editable = editing.editable(row);
  if (bar == null) {
    return editable && editing.onCreated != null ? _MzZone.empty : _MzZone.none;
  }
  final box = edits.controller.painter.barRect(rect, bar);
  if (editing.offscreenArrows) {
    final arrow = _arrowAt(edits.controller, rect, box);
    if (arrow != null) {
      final hit = _arrowHitRect(rect, arrow.$1, arrow.$2);
      if (hit.contains(position)) return arrow.$1;
    }
  }
  final canChange = editable && editing.onChanged != null;
  final half =
      (touch
          ? math.max(editing.handleWidth, _kTouchHandleWidth)
          : editing.handleWidth) /
      2;
  final yPad = touch ? math.max(4, (44 - box.height) / 2).toDouble() : 4.0;
  if (position.dy < box.top - yPad || position.dy > box.bottom + yPad) {
    return _MzZone.none;
  }
  if (canChange && !bar.milestone && box.width > 0) {
    final handle = touch
        ? math.min(half, math.max(box.width / 3, math.min(box.width / 2, 12)))
        : math.min(half, box.width / 4);
    if (position.dx >= box.left - 2 && position.dx <= box.left + handle) {
      return _MzZone.start;
    }
    if (position.dx >= box.right - handle && position.dx <= box.right + 2) {
      return _MzZone.end;
    }
  }
  if (position.dx >= box.left - 2 && position.dx <= box.right + 2) {
    return canChange || editing.onTap != null || editing.hoverCard
        ? _MzZone.body
        : _MzZone.none;
  }
  if (edits.links) {
    final y = box.center.dy;
    final dotRadius = touch ? _kTouchDotRadius : _kMouseDotRadius;
    if (position.dx < box.left - 2 &&
        (position - Offset(box.left - _kDotGap, y)).distance <= dotRadius) {
      return _MzZone.linkStart;
    }
    if (position.dx > box.right + 2 &&
        (position - Offset(box.right + _kDotGap, y)).distance <= dotRadius) {
      return _MzZone.linkEnd;
    }
  }
  return _MzZone.none;
}

/// Whether a press at [position] in the cell at [rect] of row [row] is
/// [edits]' bar's (its body, ends or dots): the dependency lines over the
/// rows (`MzTimelineLinks`) let it through.
@internal
bool mzTimelineBarClaims(
  MzTimelineEdits edits,
  int row,
  Rect rect,
  Offset position, {
  bool touch = false,
}) => _zoneIn(edits, row, rect, position, touch: touch).onBar;

/// The arrow to a bar [box] off the screen part of a cell at [rect].
(_MzZone, Rect)? _arrowAt(
  MzTimelineController controller,
  Rect rect,
  Rect box,
) {
  final visible = controller.visibleExtent;
  if (visible == null ||
      visible.end <= visible.start ||
      visible.end <= 0 ||
      visible.start >= rect.width) {
    return null;
  }
  final size = math.min(24, math.max(0, rect.height - 4)).toDouble();
  if (size <= 0) return null;
  final top = rect.center.dy - size / 2;
  if (box.right < rect.left + visible.start) {
    return (
      _MzZone.arrowBack,
      Rect.fromLTWH(rect.left + visible.start + 4, top, size, size),
    );
  }
  if (box.left > rect.left + visible.end) {
    return (
      _MzZone.arrowForward,
      Rect.fromLTWH(rect.left + visible.end - 4 - size, top, size, size),
    );
  }
  return null;
}

/// Expanded hit rect for an offscreen arrow chip (>= 44 px wide along the
/// visible edge, full cell height vertically) so touch targets meet
/// platform accessibility guidelines.
Rect _arrowHitRect(Rect rect, _MzZone side, Rect chip) {
  const hitWidth = 48.0;
  return side == _MzZone.arrowBack
      ? Rect.fromLTRB(
          math.max(rect.left, chip.left - 4),
          rect.top,
          math.min(rect.right, chip.left - 4 + hitWidth),
          rect.bottom,
        )
      : Rect.fromLTRB(
          math.max(rect.left, chip.right + 4 - hitWidth),
          rect.top,
          math.min(rect.right, chip.right + 4),
          rect.bottom,
        );
}

/// How far the dependency dots sit from a bar's ends.
const double _kDotGap = 10;

/// Hit radius for dependency dots: 24 px diameter for pointer (WCAG 2.5.8
/// AA), 44 px diameter for touch.
const double _kMouseDotRadius = 12;
const double _kTouchDotRadius = 22;

/// How wide a bar's end is to a finger ([MzTimelineEditing.handleWidth]
/// when wider).
const double _kTouchHandleWidth = 24;

/// The pointers that scroll by dragging, and so wait for a long press to
/// edit ([MzTimelineTouchDrag.longPress]).
const Set<PointerDeviceKind> _kTouchKinds = {
  PointerDeviceKind.touch,
  PointerDeviceKind.stylus,
  PointerDeviceKind.invertedStylus,
};

/// How deep a drag's edge zones reach and how fast they scroll, per 1/60 s
/// (half as fast again past the edge).
const double _kEdgeZone = 40;
const double _kEdgeSpeed = 12;

/// How far [x] is into the edge zones of [start]..[end], in zone depths:
/// negative near [start] (when [back]), positive near [end] (when [on]).
double _edgePush(
  double x,
  double start,
  double end, {
  required bool back,
  required bool on,
}) {
  final depth = math.min(_kEdgeZone, (end - start) / 4);
  if (depth <= 0) return 0;
  if (x < start + depth) return back ? -(start + depth - x) / depth : 0;
  if (x > end - depth) return on ? (x - (end - depth)) / depth : 0;
  return 0;
}

/// How far to scroll for [push] [elapsed] after the last step: the same
/// speed at any frame rate (a long pause counts as at most 4/60 s).
double _edgeStep(double push, Duration elapsed) {
  final frames = elapsed.inMicroseconds * 60 / 1e6;
  return push.sign *
      push.abs().clamp(0, 1.5) *
      _kEdgeSpeed *
      frames.clamp(0, 4);
}

/// An editable timeline row cell (see [MzTimelineEditing]):
/// `MzTimeline.column` builds it when given `editing`.
@internal
class MzTimelineEditableCell extends StatefulWidget {
  /// The editable cell [cell] of [edits]' column.
  const MzTimelineEditableCell({
    required this.edits,
    required this.cell,
    required this.style,
    required this.labels,
    super.key,
  });

  /// The column's edits.
  final MzTimelineEdits edits;

  /// Where the cell is.
  final MzTableVicinity cell;

  /// The style over the timeline theme.
  final MzTimelineThemeData? style;

  /// The words; the [MzTimelineLocalizations] in scope when null.
  final MzTimelineLocalizations? labels;

  @override
  State<MzTimelineEditableCell> createState() => _MzTimelineCellState();
}

class _MzTimelineCellState extends State<MzTimelineEditableCell>
    with SingleTickerProviderStateMixin, AutomaticKeepAliveClientMixin {
  final _portal = OverlayPortalController();
  Timer? _cardTimer;

  _MzZone _zone = _MzZone.none;
  int? _hoverDay;

  // The drag in progress, tracked by the day under the pointer, so the
  // timeline can scroll, zoom or change its range under it: the pointer's
  // place in the cell now ([_dragX]), and the day (with a fraction) where
  // the drag began.
  _MzZone? _dragZone;
  double _dragFromDay = 0;
  int _fromStart = 0;
  int _fromEnd = 0;
  ({int start, int end})? _preview;
  Offset? _dragGlobal;

  // Scrolling the timeline (and the rows, while a dependency is drawn)
  // while a drag holds the pointer near its edge, once per frame.
  Ticker? _edgeTicker;
  Duration _lastEdgeTick = Duration.zero;

  bool _ownFocus = false;
  bool _cursorFocused = false;
  bool _listeningFocusManager = false;
  bool _touchSelected = false;
  bool _escapeRegistered = false;
  bool _cardHovered = false;
  bool _cardDismissed = false;
  bool _ownStop = true;
  bool _rowFocus = false;
  ValueListenable<MzCellPosition?>? _cursorListenable;
  Map<Type, _MzBarFactoryGestureRecognizer>? _gestures;
  MzTimelineTouchDrag? _gesturesTouchDrag;

  // The row stays mounted while it is dragged from, even when the rows
  // scroll it out of view (a dependency drawn to a row far below).
  @override
  bool get wantKeepAlive => _dragZone != null;

  MzTimelineEdits get _edits => widget.edits;
  MzTimelineEditing get _editing => widget.edits.editing;
  MzTimelineController get _controller => widget.edits.controller;
  int get _row => widget.cell.row;
  MzTimelineBar? get _bar => _edits.barOf(_row);
  bool get _hasFocus => _ownFocus || _cursorFocused;

  /// The cell's box (its wrappers are as big as the leaf).
  RenderBox? get _box {
    final box = context.findRenderObject();
    return box is RenderBox && box.attached && box.hasSize ? box : null;
  }

  Rect get _rect => Offset.zero & (_box?.size ?? Size.zero);

  @override
  void initState() {
    super.initState();
    assert(
      !_editing.hoverCardWaitDuration.isNegative,
      'hoverCardWaitDuration must be non-negative',
    );
    FocusManager.instance.addHighlightModeListener(_onHighlightModeChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncCursorListener();
  }

  void _syncCursorListener() {
    final mode = MzSliverTable.focusModeOf(context);
    _ownStop = mode == MzCellFocusMode.none;
    _rowFocus = mode == MzCellFocusMode.row;
    final target = _ownStop
        ? null
        : _controller.effectiveTableController.cursor;
    if (!identical(target, _cursorListenable)) {
      _cursorListenable?.removeListener(_onCursorChanged);
      _cursorListenable = target;
      target?.addListener(_onCursorChanged);
    }
    final wantFocusListen = !_ownStop;
    if (wantFocusListen != _listeningFocusManager) {
      _listeningFocusManager = wantFocusListen;
      if (wantFocusListen) {
        FocusManager.instance.addListener(_onCursorChanged);
      } else {
        FocusManager.instance.removeListener(_onCursorChanged);
      }
    }
    final next = _matchesCursor();
    if (next != _cursorFocused) {
      _cursorFocused = next;
      if (!next) _cardDismissed = false;
      _updateCard();
    }
  }

  bool _matchesCursor() {
    if (_ownStop) return false;
    final pos = _cursorListenable?.value;
    if (pos == null || !pos.byKeyboard) return false;
    final focus = FocusManager.instance.primaryFocus;
    final focusCtx = focus?.context;
    if (focusCtx == null ||
        focus?.debugLabel == 'MzTimelineLinks' ||
        !identical(
          MzSliverTable.maybeControllerOf(focusCtx),
          _controller.effectiveTableController,
        )) {
      return false;
    }
    final rowKey = widget.cell.rowKey;
    final sameRow = rowKey != null ? pos.rowKey == rowKey : pos.row == _row;
    if (!sameRow) return false;
    return _rowFocus || pos.column == widget.cell.column;
  }

  void _onCursorChanged() {
    if (!mounted) return;
    final next = _matchesCursor();
    if (next == _cursorFocused) return;
    if (!next) _cardDismissed = false;
    setState(() => _cursorFocused = next);
    _updateCard();
  }

  void _onHighlightModeChanged(FocusHighlightMode mode) {
    if (!mounted) return;
    if (_ownFocus) setState(() {});
    if (_hasFocus) _updateCard();
  }

  void _syncEscapeHandler() {
    final want = _dragZone != null || _portal.isShowing;
    if (want == _escapeRegistered) return;
    _escapeRegistered = want;
    if (want) {
      HardwareKeyboard.instance.addHandler(_onEscape);
    } else {
      HardwareKeyboard.instance.removeHandler(_onEscape);
    }
  }

  @override
  void didUpdateWidget(MzTimelineEditableCell oldWidget) {
    super.didUpdateWidget(oldWidget);
    assert(
      !_editing.hoverCardWaitDuration.isNegative,
      'hoverCardWaitDuration must be non-negative',
    );
    final oldCtrl = oldWidget.edits.controller;
    if (!identical(oldCtrl, _controller)) {
      _clearDrag(oldCtrl);
      _dragZone = null;
      _preview = null;
      updateKeepAlive();
    } else if (_dragZone case final active?) {
      final stillValid = switch (active) {
        _MzZone.empty => _edits.canCreate(_row),
        _MzZone.linkStart || _MzZone.linkEnd => _bar != null && _edits.links,
        _ => _bar != null && _edits.canChange(_row),
      };
      if (!stillValid) {
        _clearDrag(_controller);
        _dragZone = null;
        _preview = null;
        updateKeepAlive();
      }
    }
    if (_bar == null || !_editing.hoverCard) {
      _cardTimer?.cancel();
      _cardHovered = false;
      if (_portal.isShowing) _portal.hide();
    }
    if (_bar == null || !_edits.links) _touchSelected = false;
    _syncCursorListener();
    _syncEscapeHandler();
  }

  void _clearDrag(MzTimelineController ctrl) {
    _cardTimer?.cancel();
    _edgeTicker?.stop();
    _dragGlobal = null;
    if (_dragZone?.link ?? false) ctrl.linkDraft.value = null;
    if (_preview != null) ctrl.barDraft.value = null;
  }

  @override
  void dispose() {
    _cursorListenable?.removeListener(_onCursorChanged);
    _cursorListenable = null;
    if (_listeningFocusManager) {
      FocusManager.instance.removeListener(_onCursorChanged);
      _listeningFocusManager = false;
    }
    FocusManager.instance.removeHighlightModeListener(_onHighlightModeChanged);
    _clearDrag(_controller);
    if (_escapeRegistered) {
      HardwareKeyboard.instance.removeHandler(_onEscape);
      _escapeRegistered = false;
    }
    _edgeTicker?.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------
  // Where the pointer is
  // ---------------------------------------------------------------------

  /// What is at [position]; a [touch] grabs a bar's end from further
  /// away.
  _MzZone _zoneAt(Offset position, {bool touch = false}) =>
      _zoneIn(_edits, _row, _rect, position, touch: touch);

  void _hover(PointerHoverEvent event) {
    if (_dragZone != null) return;
    final zone = _zoneAt(event.localPosition);
    final day = zone == _MzZone.empty
        ? _controller.dayAtX(event.localPosition.dx).floor()
        : null;
    if (zone == _zone && day == _hoverDay) return;
    if (!zone.onBar) _cardDismissed = false;
    setState(() {
      _zone = zone;
      _hoverDay = day;
    });
    _updateCard();
  }

  void _exit(PointerExitEvent event) {
    if (_dragZone != null) return;
    _cardDismissed = false;
    setState(() {
      _zone = _MzZone.none;
      _hoverDay = null;
      _touchSelected = false;
    });
    _updateCard();
  }

  MouseCursor get _cursor => switch (_dragZone ?? _zone) {
    _MzZone.start || _MzZone.end => SystemMouseCursors.resizeLeftRight,
    _MzZone.body when _dragZone != null => SystemMouseCursors.grabbing,
    _MzZone.body when _edits.canChange(_row) => SystemMouseCursors.grab,
    _MzZone.body when _editing.onTap != null => SystemMouseCursors.click,
    _MzZone.empty => SystemMouseCursors.precise,
    _MzZone.linkStart || _MzZone.linkEnd => SystemMouseCursors.alias,
    _MzZone.arrowBack || _MzZone.arrowForward => SystemMouseCursors.click,
    _ => MouseCursor.defer,
  };

  // ---------------------------------------------------------------------
  // Dragging and clicking
  // ---------------------------------------------------------------------

  /// Whether a drag can start in [zone].
  bool _draggable(_MzZone zone) => switch (zone) {
    _MzZone.body || _MzZone.start || _MzZone.end => _edits.canChange(_row),
    _MzZone.empty || _MzZone.linkStart || _MzZone.linkEnd => true,
    _ => false,
  };

  /// Whether a pointer of [kind] waits for a long press to drag.
  bool _holds(PointerDeviceKind kind) =>
      _editing.touchDrag == MzTimelineTouchDrag.longPress &&
      _kTouchKinds.contains(kind);

  bool _canDrag(PointerEvent event) =>
      !_holds(event.kind) &&
      _draggable(
        _zoneAt(event.localPosition, touch: _kTouchKinds.contains(event.kind)),
      );

  bool _canHold(PointerDownEvent event) =>
      _holds(event.kind) &&
      _draggable(_zoneAt(event.localPosition, touch: true));

  bool _canTap(PointerDownEvent event) {
    final touch = _kTouchKinds.contains(event.kind);
    return switch (_zoneAt(event.localPosition, touch: touch)) {
      _MzZone.body ||
      _MzZone.start ||
      _MzZone.end => _editing.onTap != null || (touch && _edits.links),
      _MzZone.empty || _MzZone.arrowBack || _MzZone.arrowForward => true,
      _ => false,
    };
  }

  /// Starts moving, stretching or drawing a bar, or drawing a dependency,
  /// from [local] in the cell ([global] on screen); by [touch] or not.
  void _begin(Offset local, Offset global, {required bool touch}) {
    final zone = _zoneAt(local, touch: touch);
    if (!_draggable(zone)) return;
    if (_dragZone != null) {
      _clearDrag(_controller);
      _dragZone = null;
      _preview = null;
    }
    _cardDismissed = false;
    _dragGlobal = global;
    _dragFromDay = _controller.dayAtX(local.dx);
    if (zone.link) {
      setState(() => _dragZone = zone);
      _draft(global);
    } else {
      if (_bar case final bar?) {
        _fromStart = mzDayOf(bar.start);
        _fromEnd = math.max(mzDayOf(bar.end), _fromStart);
      } else {
        _fromStart = _fromEnd = _dragFromDay.floor();
      }
      setState(() {
        _dragZone = zone;
        _preview = (start: _fromStart, end: _fromEnd);
      });
      _barDraft();
    }
    updateKeepAlive();
    _updateCard();
    _syncEscapeHandler();
    _followEdge();
  }

  /// The dependency being drawn from this bar to [pointer].
  void _draft(Offset pointer) {
    final box = _box;
    final bar = _bar;
    if (box == null || bar == null) return;
    _controller.linkDraft.value = (
      from: MzTimelineEdits.keyOf(widget.cell),
      fromRow: _row,
      fromEnd: _dragZone == _MzZone.linkEnd,
      source: MatrixUtils.transformRect(
        box.getTransformTo(null),
        _controller.painter.barRect(Offset.zero & box.size, bar),
      ),
      pointer: pointer,
    );
  }

  /// The bar's drag preview, for the dependency lines.
  void _barDraft() {
    if (_dragZone == _MzZone.empty) return;
    if (_preview case final preview?) {
      _controller.barDraft.value = (
        key: MzTimelineEdits.keyOf(widget.cell),
        start: preview.start,
        end: preview.end,
      );
    }
  }

  void _dragStart(DragStartDetails details) => _begin(
    details.localPosition,
    details.globalPosition,
    touch: _kTouchKinds.contains(details.kind),
  );

  void _dragUpdate(DragUpdateDetails details) => _move(details.globalPosition);

  void _dragEnd(DragEndDetails details) => _end();

  void _holdStart(LongPressStartDetails details) =>
      _begin(details.localPosition, details.globalPosition, touch: true);

  void _holdUpdate(LongPressMoveUpdateDetails details) =>
      _move(details.globalPosition);

  void _holdEnd(LongPressEndDetails details) => _end();

  // Also when a swipe takes the touch before the press is long enough.
  void _holdCancel() {
    if (_dragZone != null) _dragStop();
  }

  void _move(Offset global) {
    _dragGlobal = global;
    _dragTo(global);
    _followEdge();
  }

  /// Ends the drag: reports the new dates or the dependency drawn.
  void _end() {
    final zone = _dragZone;
    final preview = _preview;
    if (zone != null && zone.link) {
      _linkEnd();
      _dragStop();
      return;
    }
    final bar = _bar;
    _dragStop();
    if (zone == null || preview == null) return;
    final cell = widget.cell;
    if (zone == _MzZone.empty) {
      final start = mzDateOfDay(preview.start);
      final end = mzDateOfDay(preview.end);
      _editing.onCreated?.call(MzTimelineBarChange(cell, start, end));
      if (mounted && SemanticsBinding.instance.semanticsEnabled) {
        final words = widget.labels ?? MzTimelineLocalizations.of(context);
        mzTimelineAnnounce(
          context,
          words.barCreatedAnnouncement(words.dateRange(start, end)),
        );
      }
    } else if (bar != null &&
        (preview.start != _fromStart || preview.end != _fromEnd)) {
      final start = MzTimelineEdits.onDay(
        bar.start,
        preview.start - _fromStart,
      );
      final end = MzTimelineEdits.onDay(bar.end, preview.end - _fromEnd);
      _editing.onChanged?.call(MzTimelineBarChange(cell, start, end));
      if (mounted && SemanticsBinding.instance.semanticsEnabled) {
        final words = widget.labels ?? MzTimelineLocalizations.of(context);
        final dates = bar.milestone
            ? words.date(start)
            : words.dateRange(start, end);
        final moved = (preview.start - _fromStart) == (preview.end - _fromEnd);
        mzTimelineAnnounce(
          context,
          moved
              ? words.barMovedAnnouncement(bar.label, dates)
              : words.barResizedAnnouncement(bar.label, dates),
        );
      }
    }
  }

  /// Escape while dragging or while a hover/focus card is open: cancels the
  /// drag (with a screen reader announcement) or dismisses the card (WCAG
  /// 1.4.13).
  bool _onEscape(KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.escape) {
      return false;
    }
    if (_dragZone != null) {
      _dragStop();
      if (mounted && SemanticsBinding.instance.semanticsEnabled) {
        final words = widget.labels ?? MzTimelineLocalizations.of(context);
        mzTimelineAnnounce(context, words.editCancelledAnnouncement);
      }
      return true;
    }
    if (_portal.isShowing) {
      _cardDismissed = true;
      _cardHovered = false;
      _cardTimer?.cancel();
      _portal.hide();
      _syncEscapeHandler();
      // Let MzTimelineCancelAction also handle Escape if a cell is active
      // or a keyboard dependency link is pending.
      final hasCancelAction =
          _controller.linkFrom.value != null ||
          (_controller.effectiveTableController.cursor.value?.active ?? false);
      return !hasCancelAction;
    }
    return false;
  }

  /// The pointer's x in the cell now: the cell's place on screen follows
  /// every scroll, zoom, new range or direction at once.
  double? get _dragX => switch ((_dragGlobal, _box)) {
    (final global?, final box?) => box.globalToLocal(global).dx,
    _ => null,
  };

  /// Moves the drag to [global] on screen.
  void _dragTo(Offset global) {
    final zone = _dragZone;
    final x = _dragX;
    if (zone == null || x == null) return;
    if (zone.link) return _draft(global);
    final c = _controller;
    final days = (c.dayAtX(x) - _dragFromDay).round();
    final day = c.dayAtX(x).floor();
    final next = switch (zone) {
      _MzZone.start => (
        start: math.min(_fromStart + days, _fromEnd),
        end: _fromEnd,
      ),
      _MzZone.end => (
        start: _fromStart,
        end: math.max(_fromEnd + days, _fromStart),
      ),
      _MzZone.empty => (
        start: math.min(day, _fromStart),
        end: math.max(day, _fromStart),
      ),
      _ => (start: _fromStart + days, end: _fromEnd + days),
    };
    if (next == _preview) return;
    setState(() => _preview = next);
    _barDraft();
  }

  /// Finishes drawing a dependency onto the bar under the pointer: the
  /// timeline cell the pointer hits, as a drop target is found.
  void _linkEnd() {
    final draft = _controller.linkDraft.value;
    _controller.linkDraft.value = null;
    if (draft == null) return;
    final result = HitTestResult();
    WidgetsBinding.instance.hitTestInView(
      result,
      draft.pointer,
      View.of(context).viewId,
    );
    for (final entry in result.path) {
      final target = entry.target;
      if (target is! RenderMzTimelineRowCell ||
          !identical(target.controller, _controller)) {
        continue;
      }
      final key = MzTimelineEdits.keyOf(target.cell);
      final rect = target.barRect;
      if (key == draft.from || rect == null) return;
      final local = target.globalToLocal(draft.pointer);
      if (!rect.inflate(4).contains(local)) return;
      _editing.onLinkCreated?.call(
        draft.fromEnd
            ? MzTimelineLinkChange(draft.from, key)
            : MzTimelineLinkChange(key, draft.from),
      );
      if (mounted && SemanticsBinding.instance.semanticsEnabled) {
        final words = widget.labels ?? MzTimelineLocalizations.of(context);
        final sourceLabel = _bar?.label ?? '${draft.from}';
        final targetLabel = target.bar?.label ?? '$key';
        mzTimelineAnnounce(
          context,
          draft.fromEnd
              ? words.linkCreatedAnnouncement(sourceLabel, targetLabel)
              : words.linkCreatedAnnouncement(targetLabel, sourceLabel),
        );
      }
      return;
    }
  }

  /// Scrolls while the pointer is near an edge, and only then: the ticker
  /// asks for no frames while the pointer is held still elsewhere.
  void _followEdge() {
    final ticker = _edgeTicker;
    if (_pushX() == 0 && _pushY() == 0) {
      if (ticker != null && ticker.isActive) ticker.stop();
      return;
    }
    if (ticker != null && ticker.isActive) return;
    _lastEdgeTick = Duration.zero;
    unawaited((_edgeTicker ??= createTicker(_edgeTick)).start());
  }

  /// How far into the edge zone of the timeline's part on screen the
  /// pointer is, in zone depths (0 elsewhere, or when the timeline can't
  /// scroll further that way).
  double _pushX() {
    final visible = _controller.visibleExtent;
    final x = _dragX;
    if (_dragZone == null || visible == null || x == null) return 0;
    return _edgePush(
      x,
      visible.start,
      visible.end,
      back: _controller.canScroll(forward: false),
      on: _controller.canScroll(forward: true),
    );
  }

  /// The table's vertical scroll, which a dependency drawn near the top or
  /// bottom of the rows moves.
  ScrollableState? get _rows =>
      Scrollable.maybeOf(context, axis: Axis.vertical);

  /// The same as [_pushX] for the rows while a dependency is drawn.
  double _pushY() {
    final global = _dragGlobal;
    final rows = _rows;
    final box = rows?.context.findRenderObject();
    if (!(_dragZone?.link ?? false) ||
        global == null ||
        rows == null ||
        box is! RenderBox ||
        !box.hasSize) {
      return 0;
    }
    final position = rows.position;
    final top = box.localToGlobal(Offset.zero).dy;
    return _edgePush(
      global.dy,
      top,
      top + box.size.height,
      back: position.pixels > position.minScrollExtent,
      on: position.pixels < position.maxScrollExtent,
    );
  }

  void _edgeTick(Duration elapsed) {
    // None on the first frame.
    final since = elapsed - _lastEdgeTick;
    _lastEdgeTick = elapsed;
    final x = _pushX();
    final y = _pushY();
    final global = _dragGlobal;
    if ((x == 0 && y == 0) || global == null) {
      _edgeTicker?.stop();
      return;
    }
    // Faster the closer the pointer gets to (or the further past) the
    // edge.
    if (x != 0 && _controller.scrollBy(_edgeStep(x, since)) != 0) {
      _dragTo(global);
    }
    if (y != 0 && _rows!.position.hasContentDimensions) {
      final p = _rows!.position;
      p.jumpTo(
        (p.pixels + _edgeStep(y, since)).clamp(
          p.minScrollExtent,
          math.max(p.minScrollExtent, p.maxScrollExtent),
        ),
      );
      _dragTo(global);
    }
  }

  void _dragStop() {
    if (_dragZone == null && _preview == null) return;
    _clearDrag(_controller);
    if (!mounted) {
      _dragZone = null;
      _preview = null;
      _syncEscapeHandler();
      return;
    }
    setState(() {
      _dragZone = null;
      _preview = null;
    });
    updateKeepAlive();
    _updateCard();
    _syncEscapeHandler();
  }

  void _tapUp(TapUpDetails details) {
    final cell = widget.cell;
    final touch = _kTouchKinds.contains(details.kind);
    switch (_zoneAt(details.localPosition, touch: touch)) {
      case _MzZone.body || _MzZone.start || _MzZone.end:
        if (touch && _edits.links && !_touchSelected) {
          setState(() => _touchSelected = true);
        }
        _editing.onTap?.call(cell);
      case _MzZone.empty:
        if (_touchSelected) setState(() => _touchSelected = false);
        _edits.create(
          cell,
          _controller.dayAtX(details.localPosition.dx).floor(),
          context,
          widget.labels,
        );
      case _MzZone.arrowBack || _MzZone.arrowForward:
        if (_touchSelected) setState(() => _touchSelected = false);
        _edits.showBar(_row, context: context, words: widget.labels);
      case _:
        if (_touchSelected) setState(() => _touchSelected = false);
    }
  }

  // ---------------------------------------------------------------------
  // Hover / focus card (WCAG 1.4.13)
  // ---------------------------------------------------------------------

  bool get _hasKeyboardFocus =>
      _hasFocus &&
      FocusManager.instance.highlightMode == FocusHighlightMode.traditional;

  bool get _wantsCard =>
      _editing.hoverCard &&
      _bar != null &&
      !_cardDismissed &&
      !(_dragZone?.link ?? false) &&
      (_dragZone != null ||
          _cardHovered ||
          _hasKeyboardFocus ||
          _zone == _MzZone.body ||
          _zone == _MzZone.start ||
          _zone == _MzZone.end);

  void _updateCard() {
    _cardTimer?.cancel();
    if (!_wantsCard) {
      if (_portal.isShowing) _portal.hide();
      _syncEscapeHandler();
      return;
    }
    if (_portal.isShowing ||
        _dragZone != null ||
        _hasKeyboardFocus ||
        _cardHovered) {
      _portal.show();
      _syncEscapeHandler();
      return;
    }
    // A hover delay, as a tooltip's.
    final wait = _editing.hoverCardWaitDuration.isNegative
        ? Duration.zero
        : _editing.hoverCardWaitDuration;
    _cardTimer = Timer(wait, () {
      if (mounted && _wantsCard) {
        _portal.show();
        _syncEscapeHandler();
      }
    });
  }

  void _onCardEnter(PointerEnterEvent _) {
    if (_cardHovered) return;
    _cardHovered = true;
    _updateCard();
  }

  void _onCardExit(PointerExitEvent _) {
    if (!_cardHovered) return;
    _cardHovered = false;
    _updateCard();
  }

  Widget _card(BuildContext overlayContext) {
    final vPos = _rows?.position;
    final listenable = vPos == null
        ? _controller.scroll
        : Listenable.merge([_controller.scroll, vPos]);
    return ListenableBuilder(
      listenable: listenable,
      builder: (context, _) {
        if (!mounted) return const SizedBox.shrink();
        final bar = _bar;
        if (bar == null || !_wantsCard) return const SizedBox.shrink();
        final shown = switch (_preview) {
          final p? => MzTimelineBar(
            start: mzDateOfDay(p.start),
            end: mzDateOfDay(p.end),
            label: bar.label,
            color: bar.color,
            progress: bar.progress,
            milestone: bar.milestone,
            striped: bar.striped,
            baselineStart: bar.baselineStart,
            baselineEnd: bar.baselineEnd,
          ),
          _ => bar,
        };
        final isDefaultCard = _editing.hoverCardBuilder == null;
        final card =
            _editing.hoverCardBuilder?.call(this.context, _row, shown) ??
            _MzTimelineCard(
              bar: shown,
              labels: widget.labels ?? MzTimelineLocalizations.of(this.context),
            );
        final resolver = MzTimelineSemantics.maybeOf(this.context);
        final scopeId = MzTimelineSemantics.scopeIdOf(this.context);
        final semanticCard = resolver != null && !resolver.isDisabled
            ? MzSemanticsAnnotation<MzTimelineSemanticTarget>(
                resolver: resolver,
                target: MzTimelineHoverCardTarget(
                  rowIndex: _row,
                  columnId: widget.cell.column,
                  rowKey: widget.cell.rowKey,
                  scopeId: scopeId,
                ),
                excludeSemantics: isDefaultCard,
                child: card,
              )
            : isDefaultCard
            ? ExcludeSemantics(child: card)
            : card;
        final overlayBox = Overlay.maybeOf(this.context)?.context
            .findRenderObject();
        final rows = _rows;
        // LayoutBuilder runs during flushLayout AFTER the route's Viewport has
        // positioned rows for the new scroll offset, avoiding 1-frame lag.
        return LayoutBuilder(
          builder: (_, _) {
            if (!mounted) return const SizedBox.shrink();
            final box = _box;
            if (box == null) return const SizedBox.shrink();
            final cellRect = Offset.zero & box.size;
            final rect = _controller.painter.barRect(cellRect, shown);
            final visible = _controller.visibleExtent;
            final left = math.max(rect.left, visible?.start ?? rect.left);
            final ancestor = overlayBox is RenderBox && overlayBox.attached
                ? overlayBox
                : null;
            final anchorTopLeft = box.localToGlobal(
              Offset(left, rect.top),
              ancestor: ancestor,
            );
            final anchorBottomLeft = box.localToGlobal(
              Offset(left, rect.bottom),
              ancestor: ancestor,
            );
            final rowsBox = rows?.context.findRenderObject();
            if (rowsBox is RenderBox && rowsBox.attached && rowsBox.hasSize) {
              var rowsTop = rowsBox
                  .localToGlobal(Offset.zero, ancestor: ancestor)
                  .dy;
              var rowsBottom = rowsBox
                  .localToGlobal(
                    Offset(0, rowsBox.size.height),
                    ancestor: ancestor,
                  )
                  .dy;
              for (var p = box.parent; p != null; p = p.parent) {
                if (identical(p, rowsBox)) break;
                if (p is RenderSliver &&
                    p.attached &&
                    p.geometry != null &&
                    p.constraints.axis == Axis.vertical) {
                  final sliverTop = MatrixUtils.transformPoint(
                    p.getTransformTo(ancestor),
                    Offset.zero,
                  ).dy;
                  final visTop =
                      sliverTop + math.max<double>(0, p.constraints.overlap);
                  final visBottom = sliverTop + p.geometry!.paintExtent;
                  if (visTop > rowsTop) rowsTop = visTop;
                  if (visBottom < rowsBottom) rowsBottom = visBottom;
                }
              }
              if (anchorBottomLeft.dy <= rowsTop ||
                  anchorTopLeft.dy >= rowsBottom) {
                return const SizedBox.shrink();
              }
            }
            return CustomSingleChildLayout(
              delegate: _MzHoverCardLayoutDelegate(
                anchorTopLeft: anchorTopLeft,
                anchorBottomLeft: anchorBottomLeft,
              ),
              child: IgnorePointer(
                ignoring: _dragZone != null,
                child: MouseRegion(
                  opaque: !isDefaultCard,
                  hitTestBehavior: HitTestBehavior.translucent,
                  onEnter: _onCardEnter,
                  onExit: _onCardExit,
                  // Vertical padding inside the MouseRegion bridges the 6 px
                  // visual gap flush to the bar edge so moving onto the card
                  // keeps it open.
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: IgnorePointer(
                      ignoring: isDefaultCard,
                      child: semanticCard,
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  // ---------------------------------------------------------------------

  Map<Type, _MzBarFactoryGestureRecognizer> _gestureMap() {
    final touchDrag = _editing.touchDrag;
    if (_gestures case final cached? when _gesturesTouchDrag == touchDrag) {
      return cached;
    }
    _gesturesTouchDrag = touchDrag;
    return _gestures = {
      _MzBarDrag: _MzBarFactoryGestureRecognizer<_MzBarDrag>(
        () => _MzBarDrag(_canDrag),
        (drag) => drag
          ..dragStartBehavior = DragStartBehavior.down
          ..onStart = _dragStart
          ..onUpdate = _dragUpdate
          ..onEnd = _dragEnd
          ..onCancel = _dragStop,
      ),
      if (touchDrag == MzTimelineTouchDrag.longPress)
        _MzBarHold: _MzBarFactoryGestureRecognizer<_MzBarHold>(
          () => _MzBarHold(_canHold),
          (hold) => hold
            ..onLongPressStart = _holdStart
            ..onLongPressMoveUpdate = _holdUpdate
            ..onLongPressEnd = _holdEnd
            ..onLongPressCancel = _holdCancel,
        ),
      _MzBarTap: _MzBarFactoryGestureRecognizer<_MzBarTap>(
        () => _MzBarTap(_canTap),
        (tap) => tap.onTapUp = _tapUp,
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final cell = widget.cell;
    // In a table that navigates, the table is the Tab stop and its
    // MzTimeline hands the cursor cell the keys; without navigation each
    // editable cell is a Tab stop of its own that shows its focus.
    final ownStop = _ownStop;
    final canFocus = ownStop && _edits.canInteract(_row);
    final body = _cellBody(
      focused: ownStop ? _ownFocus : _cursorFocused,
      focusable: canFocus,
    );
    if (!ownStop) return body;
    return Focus(
      canRequestFocus: canFocus,
      includeSemantics: false,
      onFocusChange: (focused) {
        if (!focused) {
          _cardDismissed = false;
          _touchSelected = false;
        }
        setState(() => _ownFocus = focused);
        _updateCard();
      },
      onKeyEvent: (_, event) => _edits.key(
        event,
        cell,
        rtl: Directionality.of(context) == TextDirection.rtl,
        linkFrom: _controller.linkFrom,
        context: context,
        words: widget.labels,
      ),
      child: _ring(context, shows: _ownFocus, body),
    );
  }

  /// [child] with the table's focused-cell ring when it [shows] and the
  /// focus shows (not after a touch).
  Widget _ring(BuildContext context, Widget child, {required bool shows}) {
    final side =
        shows && FocusManager.instance.highlightMode != FocusHighlightMode.touch
        ? MzTableTheme.of(context).cellTheme.focusedBorder
        : null;
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: side == null
          ? const BoxDecoration()
          : BoxDecoration(border: Border.fromBorderSide(side)),
      child: child,
    );
  }

  Widget _cellBody({required bool focused, required bool focusable}) {
    final interactive = MouseRegion(
      cursor: _cursor,
      onHover: _hover,
      onExit: _exit,
      child: RawGestureDetector(
        behavior: HitTestBehavior.translucent,
        gestures: _gestureMap(),
        child: MzTimelineRowCell._edited(
          controller: _controller,
          cell: widget.cell,
          bar: _bar,
          style: widget.style,
          labels: widget.labels,
          edits: _edits,
          canChange: _edits.canChange(_row),
          canCreate: _edits.canCreate(_row),
          editable: _editing.editable(_row),
          focused: focused,
          focusable: focusable,
          look: (
            zone: _dragZone ?? _zone,
            dragging: _dragZone != null,
            focused: focused,
            touchSelected: _touchSelected,
            preview: _preview,
            hoverDay: _hoverDay,
            newBarDays: _editing.newBarDays,
            arrows: _editing.offscreenArrows,
            links: _edits.links,
          ),
        ),
      ),
    );
    if (!_editing.hoverCard) return interactive;
    return OverlayPortal(
      controller: _portal,
      overlayChildBuilder: _card,
      child: interactive,
    );
  }
}

/// Positions a hover/focus card clamped inside the overlay viewport, flipping
/// above the bar when it would clip off the bottom edge.
class _MzHoverCardLayoutDelegate extends SingleChildLayoutDelegate {
  const _MzHoverCardLayoutDelegate({
    required this.anchorTopLeft,
    required this.anchorBottomLeft,
  });

  final Offset anchorTopLeft;
  final Offset anchorBottomLeft;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    const margin = 4.0;
    final maxX = math.max(margin, size.width - childSize.width - margin);
    final dx = anchorBottomLeft.dx.clamp(margin, maxX);
    final belowY = anchorBottomLeft.dy;
    final maxY = math.max(margin, size.height - childSize.height - margin);
    final dy = belowY + childSize.height <= size.height - margin
        ? belowY
        : (anchorTopLeft.dy - childSize.height).clamp(margin, maxY);
    return Offset(dx, dy);
  }

  @override
  bool shouldRelayout(_MzHoverCardLayoutDelegate oldDelegate) =>
      oldDelegate.anchorTopLeft != anchorTopLeft ||
      oldDelegate.anchorBottomLeft != anchorBottomLeft;
}

/// Factory cached on [_MzTimelineCellState] so row rebuilds allocate no
/// gesture recognizer factories or maps unless `touchDrag` changes.
class _MzBarFactoryGestureRecognizer<T extends GestureRecognizer>
    extends GestureRecognizerFactoryWithHandlers<T> {
  _MzBarFactoryGestureRecognizer(super.constructor, super.initializer);
}

/// A horizontal drag that only starts on a bar (or an empty row).
class _MzBarDrag extends HorizontalDragGestureRecognizer {
  _MzBarDrag(this.allows);

  final bool Function(PointerEvent event) allows;

  @override
  bool isPointerAllowed(PointerEvent event) =>
      allows(event) && super.isPointerAllowed(event);
}

/// A long press that starts a drag on a bar (or an empty row) by touch.
class _MzBarHold extends LongPressGestureRecognizer {
  _MzBarHold(this.allows);

  final bool Function(PointerDownEvent event) allows;

  @override
  bool isPointerAllowed(PointerDownEvent event) =>
      allows(event) && super.isPointerAllowed(event);
}

/// A tap that only counts on a bar, an empty row or an arrow.
class _MzBarTap extends TapGestureRecognizer {
  _MzBarTap(this.allows);

  final bool Function(PointerDownEvent event) allows;

  @override
  bool isPointerAllowed(PointerDownEvent event) =>
      allows(event) && super.isPointerAllowed(event);
}

/// The default hover card: the bar's label and its dates.
class _MzTimelineCard extends StatelessWidget {
  const _MzTimelineCard({required this.bar, required this.labels});

  final MzTimelineBar bar;
  final MzTimelineLocalizations labels;

  @override
  Widget build(BuildContext context) {
    final tokens = MzTableTokens.of(context);
    final colors = tokens.colors;
    final days = math.max(1, mzDayOf(bar.end) - mzDayOf(bar.start) + 1);
    final dates = bar.milestone
        ? labels.barSummary(labels.date(bar.start), null)
        : labels.barSummary(
            labels.dateRange(bar.start, bar.end),
            labels.days(days),
          );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.onSurface,
        borderRadius: BorderRadius.circular(6),
        boxShadow: [
          BoxShadow(
            color: colors.shadow.withValues(alpha: 0.3),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: DefaultTextStyle(
          style: (tokens.typography.caption ?? const TextStyle()).copyWith(
            color: colors.surface,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (bar.label case final label? when label.isNotEmpty)
                Text(
                  label,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              Text(dates),
            ],
          ),
        ),
      ),
    );
  }
}
