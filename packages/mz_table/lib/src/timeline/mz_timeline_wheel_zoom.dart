// Zooming the timeline with Ctrl or Cmd and the mouse wheel, a trackpad
// pinch, keyboard shortcuts (Ctrl/Cmd + +/-/0), or assistive semantics
// actions.

import 'dart:async' show unawaited;
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_slivers/mz_slivers.dart' show MzLazySemanticsMixin;
import 'package:mz_table/src/timeline/mz_time_scale.dart';
import 'package:mz_table/src/timeline/mz_timeline.dart';
import 'package:mz_table/src/timeline/mz_timeline_controller.dart';
import 'package:mz_table/src/timeline/mz_timeline_localizations.dart';

/// Zooms the timeline of the table in [child] when the wheel turns over
/// it with Ctrl (or Cmd on macOS) held, on a trackpad pinch (the
/// platforms' pinch signals and macOS's own pinch), via keyboard shortcuts
/// (Ctrl/Cmd + `+`/`=`/`-`/`0`), or via assistive technology semantics
/// actions (zoom in, zoom out, reset zoom, jump to today), keeping the day
/// under the pointer in place. Other wheel turns and two-finger scrolls
/// scroll as usual.
///
/// Wrap the whole table (or a larger container around it), so the pointer's
/// position maps to the timeline:
///
/// ```dart
/// MzTimeline(
///   child: MzTimelineWheelZoom(child: Builder(builder: buildTable)),
/// );
/// ```
///
/// It zooms [controller], or the [MzTimeline] around it when null.
class MzTimelineWheelZoom extends StatefulWidget {
  /// Creates a wheel zoom around [child].
  const MzTimelineWheelZoom({
    required this.child,
    this.controller,
    this.step = 1.15,
    this.labels,
    super.key,
  }) : assert(step > 1 && step < double.infinity, 'step');

  /// The timeline to zoom; null zooms the [MzTimeline] around this widget
  /// ([MzTimeline.maybeOf]).
  final MzTimelineController? controller;

  /// The table.
  final Widget child;

  /// How much one standard wheel notch (or keyboard zoom step) zooms in or
  /// out.
  final double step;

  /// Optional localized strings for zoom semantics actions and announcements;
  /// uses [MzTimelineLocalizations.of] when null.
  final MzTimelineLocalizations? labels;

  @override
  State<MzTimelineWheelZoom> createState() => _MzTimelineWheelZoomState();

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(DiagnosticsProperty('controller', controller, defaultValue: null))
      ..add(DoubleProperty('step', step, defaultValue: 1.15))
      ..add(
        DiagnosticsProperty<MzTimelineLocalizations>(
          'labels',
          labels,
          defaultValue: null,
        ),
      );
  }
}

class _MzTimelineWheelZoomState extends State<MzTimelineWheelZoom> {
  // The trackpad pinch under way (macOS sends pinches and two-finger
  // scrolls as pan-zoom events) and its scale so far: each update gives
  // the scale since the pinch started.
  int? _pinch;
  double _pinchScale = 1;

  static const double _kNotchDelta = 50;

  static bool get _modifier {
    final keys = HardwareKeyboard.instance;
    return keys.isControlPressed || keys.isMetaPressed;
  }

  static double? _anchorFor(MzTimelineController c, PointerEvent event) =>
      c.anchorAtGlobalPosition(event.position) ??
      c.anchorAtTableX(event.localPosition.dx);

  static void _zoomAt(
    MzTimelineController c,
    double factor,
    PointerEvent event,
  ) {
    if (!factor.isFinite || factor <= 0) return;
    if (_anchorFor(c, event) case final anchor?) {
      c.zoomBy(factor, anchor: anchor);
    }
  }

  void _onSignal(MzTimelineController c, PointerSignalEvent event) {
    if (event is PointerScrollEvent) {
      // Check modifier BEFORE computing anchor so normal scrolling pays zero
      // coordinate-transform or column-plan work.
      if (!_modifier) return;
      final delta = event.scrollDelta.dy;
      if (!delta.isFinite || delta == 0) return;
      if (_anchorFor(c, event) == null) return;
      final notches = (delta.abs() / _kNotchDelta).clamp(0.05, 3.0);
      final factor = math
          .pow(widget.step, delta < 0 ? notches : -notches)
          .toDouble();
      // Claim the event so the rows don't scroll as well.
      GestureBinding.instance.pointerSignalResolver.register(
        event,
        (_) => _zoomAt(c, factor, event),
      );
    } else if (event is PointerScaleEvent) {
      final scale = event.scale;
      if (!scale.isFinite || scale <= 0 || scale == 1) return;
      if (_anchorFor(c, event) == null) return;
      // Only pinches over the timeline; others go to other handlers.
      GestureBinding.instance.pointerSignalResolver.register(
        event,
        (_) => _zoomAt(c, scale, event),
      );
    }
  }

  void _onPinchUpdate(MzTimelineController c, PointerPanZoomUpdateEvent e) {
    // A two-finger scroll keeps the scale at 1 and scrolls the rows.
    final scale = e.scale;
    if (e.pointer != _pinch ||
        !scale.isFinite ||
        scale <= 0 ||
        scale == _pinchScale) {
      return;
    }
    final factor = scale / _pinchScale;
    _pinchScale = scale;
    if (!factor.isFinite || factor <= 0) return;
    _zoomAt(c, factor, e);
  }

  void _announce(BuildContext context, String message) {
    if (!SemanticsBinding.instance.semanticsEnabled) return;
    final view = View.maybeOf(context);
    if (view == null) return;
    unawaited(
      SemanticsService.sendAnnouncement(
        view,
        message,
        Directionality.of(context),
      ),
    );
  }

  void _announceZoomIfChanged(
    BuildContext context,
    MzTimelineController c,
    double beforeExtent,
    MzTimelineLocalizations labels,
  ) {
    if (c.dayExtent == beforeExtent) return;
    final name = _zoomDescription(c, labels);
    if (name.isNotEmpty) {
      _announce(context, labels.zoomChangedAnnouncement(name));
    }
  }

  static String _zoomDescription(
    MzTimelineController c,
    MzTimelineLocalizations labels,
  ) {
    final z = c.zoom;
    if (z == null) return '';
    final presetWidth = MzTimeScale.forZoom(z).dayExtent;
    final pct = (c.dayExtent / presetWidth * 100).round();
    final name = labels.zoomName(z);
    return pct == 100 ? name : '$name (${labels.formatCount(pct)}%)';
  }

  KeyEventResult _onKeyEvent(
    BuildContext context,
    MzTimelineController c,
    KeyEvent event,
  ) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final keys = HardwareKeyboard.instance;
    if ((!keys.isControlPressed && !keys.isMetaPressed) || keys.isAltPressed) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final labels = widget.labels ?? MzTimelineLocalizations.of(context);
    final beforeExtent = c.dayExtent;
    if (key == LogicalKeyboardKey.equal ||
        key == LogicalKeyboardKey.add ||
        key == LogicalKeyboardKey.numpadAdd) {
      c.zoomBy(widget.step);
      _announceZoomIfChanged(context, c, beforeExtent, labels);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.minus ||
        key == LogicalKeyboardKey.numpadSubtract) {
      c.zoomBy(1 / widget.step);
      _announceZoomIfChanged(context, c, beforeExtent, labels);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.digit0 || key == LogicalKeyboardKey.numpad0) {
      c.zoom = MzTimeZoom.weeks;
      _announceZoomIfChanged(context, c, beforeExtent, labels);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    // Depend on the controller-only scope so zoom steps do not rebuild this
    // widget on every wheel tick.
    final controller =
        widget.controller ?? MzTimeline.maybeControllerOf(context);
    if (controller == null) return widget.child;
    final labels = widget.labels ?? MzTimelineLocalizations.of(context);
    final direction = Directionality.of(context);
    return _MzTimelineZoomSemantics(
      controller: controller,
      labels: labels,
      textDirection: direction,
      step: widget.step,
      onAnnounce: (msg) => _announce(context, msg),
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        includeSemantics: false,
        onKeyEvent: (_, event) => _onKeyEvent(context, controller, event),
        child: Listener(
          onPointerSignal: (event) => _onSignal(controller, event),
          onPointerPanZoomStart: (event) {
            _pinch = event.pointer;
            _pinchScale = 1;
          },
          onPointerPanZoomUpdate: (event) => _onPinchUpdate(controller, event),
          onPointerPanZoomEnd: (event) {
            if (event.pointer == _pinch) _pinch = null;
          },
          child: widget.child,
        ),
      ),
    );
  }
}

class _MzTimelineZoomSemantics extends SingleChildRenderObjectWidget {
  const _MzTimelineZoomSemantics({
    required this.controller,
    required this.labels,
    required this.textDirection,
    required this.step,
    required this.onAnnounce,
    required super.child,
  });

  final MzTimelineController controller;
  final MzTimelineLocalizations labels;
  final TextDirection textDirection;
  final double step;
  final ValueChanged<String> onAnnounce;

  @override
  _RenderMzTimelineZoomSemantics createRenderObject(BuildContext context) =>
      _RenderMzTimelineZoomSemantics(
        controller: controller,
        labels: labels,
        textDirection: textDirection,
        step: step,
        onAnnounce: onAnnounce,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderMzTimelineZoomSemantics renderObject,
  ) {
    renderObject
      ..controller = controller
      ..labels = labels
      ..textDirection = textDirection
      ..step = step
      ..onAnnounce = onAnnounce;
  }
}

class _RenderMzTimelineZoomSemantics extends RenderProxyBox
    with MzLazySemanticsMixin {
  _RenderMzTimelineZoomSemantics({
    required this._controller,
    required this._labels,
    required this._textDirection,
    required this.step,
    required this.onAnnounce,
  });

  MzTimelineController get controller => _controller;
  MzTimelineController _controller;
  set controller(MzTimelineController value) {
    if (identical(value, _controller)) return;
    _controller = value;
    if (owner?.semanticsOwner != null) markNeedsSemanticsUpdate();
  }

  MzTimelineLocalizations get labels => _labels;
  MzTimelineLocalizations _labels;
  set labels(MzTimelineLocalizations value) {
    if (value == _labels) return;
    _labels = value;
    if (owner?.semanticsOwner != null) markNeedsSemanticsUpdate();
  }

  TextDirection get textDirection => _textDirection;
  TextDirection _textDirection;
  set textDirection(TextDirection value) {
    if (value == _textDirection) return;
    _textDirection = value;
    if (owner?.semanticsOwner != null) markNeedsSemanticsUpdate();
  }

  double step;

  ValueChanged<String> onAnnounce;

  void _announceZoomIfChanged(double beforeExtent) {
    if (_controller.dayExtent == beforeExtent) return;
    final desc = _MzTimelineWheelZoomState._zoomDescription(
      _controller,
      _labels,
    );
    if (desc.isNotEmpty) {
      onAnnounce(_labels.zoomChangedAnnouncement(desc));
    }
  }

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    if (!shouldResolveSemantics) return;
    config
      ..isSemanticBoundary = true
      ..explicitChildNodes = true
      ..label = _labels.columnTitle
      ..textDirection = _textDirection
      ..customSemanticsActions = {
        CustomSemanticsAction(label: _labels.zoomIn): () {
          final before = _controller.dayExtent;
          _controller.zoomBy(step);
          _announceZoomIfChanged(before);
        },
        CustomSemanticsAction(label: _labels.zoomOut): () {
          final before = _controller.dayExtent;
          _controller.zoomBy(1 / step);
          _announceZoomIfChanged(before);
        },
        CustomSemanticsAction(label: _labels.resetZoom): () {
          final before = _controller.dayExtent;
          _controller.zoom = MzTimeZoom.weeks;
          _announceZoomIfChanged(before);
        },
        CustomSemanticsAction(label: _labels.jumpToToday): () {
          unawaited(_controller.scrollToToday());
          onAnnounce(
            _labels.scrolledToDateAnnouncement(_labels.date(_controller.today)),
          );
        },
      };
  }
}
