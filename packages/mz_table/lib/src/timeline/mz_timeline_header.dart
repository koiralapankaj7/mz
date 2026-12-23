// The timeline column's header: the time units (months, weeks, days ...)
// and the lanes, painted (no widget per label), only the part on screen.

import 'dart:async' show unawaited;
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_slivers/mz_slivers.dart' show MzLazySemanticsMixin;
import 'package:mz_table/extension.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/timeline/mz_time_scale.dart';
import 'package:mz_table/src/timeline/mz_timeline.dart';
import 'package:mz_table/src/timeline/mz_timeline_bar.dart';
import 'package:mz_table/src/timeline/mz_timeline_controller.dart';
import 'package:mz_table/src/timeline/mz_timeline_editing.dart';
import 'package:mz_table/src/timeline/mz_timeline_localizations.dart';
import 'package:mz_table/src/timeline/mz_timeline_semantics.dart';
import 'package:mz_table/src/timeline/mz_timeline_theme.dart';

/// The timeline column's header: one row per unit of the scale (the
/// widest on top, its label kept on screen while the unit is), then one
/// row per lane, sharing the cell's height (the column declares
/// [MzTimeline.headerRowExtent] each, scaled with the text, as its
/// `MzColumn.headerExtent`, so the table's header grows to them with no
/// setting of the app's).
///
/// In a table it attaches the table's sideways position to [controller]
/// (as a scroll view's position attaches to its `ScrollController`), with
/// the table's column plan and [columnId], and detaches it as it goes.
class MzTimelineHeader extends StatefulWidget {
  /// Creates a header.
  const MzTimelineHeader({
    required this.controller,
    this.columnId = MzTimeline.columnId,
    this.title,
    this.style,
    this.labels,
    this.lanes = const [],
    this.editing,
    super.key,
  });

  /// The timeline.
  final MzTimelineController controller;

  /// The column's editing (`MzTimeline.column`'s), whose keys the
  /// [MzTimeline] around a table that navigates hands the cell under the
  /// table's cursor; null for none.
  final MzTimelineEditing? editing;

  /// The timeline column's id in the table's plan.
  final Object columnId;

  /// Optional column title announced to screen readers; defaults to
  /// [MzTimelineLocalizations.columnTitle].
  final String? title;

  /// How it looks, merged over the style in scope
  /// ([MzTimelineThemeData.of]): its null fields follow the theme.
  final MzTimelineThemeData? style;

  /// The words; the [MzTimelineLocalizations] in scope when null.
  final MzTimelineLocalizations? labels;

  /// Rows of dated spans under the units.
  final List<MzTimelineLane> lanes;

  @override
  State<MzTimelineHeader> createState() => _MzTimelineHeaderState();

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(DiagnosticsProperty<MzTimelineController>('controller', controller))
      ..add(
        DiagnosticsProperty<MzTimelineEditing>(
          'editing',
          editing,
          defaultValue: null,
        ),
      )
      ..add(DiagnosticsProperty<Object>('columnId', columnId))
      ..add(StringProperty('title', title, defaultValue: null))
      ..add(
        DiagnosticsProperty<MzTimelineLocalizations>(
          'labels',
          labels,
          defaultValue: null,
        ),
      )
      ..add(
        DiagnosticsProperty<MzTimelineThemeData>(
          'style',
          style,
          defaultValue: null,
        ),
      )
      ..add(IterableProperty<MzTimelineLane>('lanes', lanes));
  }
}

class _MzTimelineHeaderState extends State<MzTimelineHeader> {
  ScrollPosition? _position;
  Listenable? _delegateListenable;

  /// The header's own text cache, made by the first build outside a table
  /// (as `MzTableRow` makes one): in a table its labels are laid out
  /// through the table's.
  MzTextCache? _ownText;

  MzTextCache get _textCache =>
      MzTextCache.maybeOf(context) ??
      (_ownText ??= () {
        PaintingBinding.instance.systemFonts.addListener(_clearText);
        return MzTextCache();
      }());

  void _clearText() => _ownText?.clear();

  void _syncDelegateListener() {
    final table = context.findAncestorWidgetOfExactType<MzSliverTable>();
    final delegate = table?.delegate;
    final listenable =
        widget.controller.isBoundToExternalTable && delegate is Listenable
        ? delegate! as Listenable
        : null;
    if (!identical(_delegateListenable, listenable)) {
      _delegateListenable?.removeListener(_reconcileBoundRows);
      _delegateListenable = listenable;
      listenable?.addListener(_reconcileBoundRows);
    }
    _reconcileBoundRows();
  }

  /// Reconciles `linkFrom` against the hosting table's delegate when the
  /// timeline is bound to an external [MzTableController] (whose own
  /// `didChangeRows` does not dispatch directly into [MzTimelineController]).
  void _reconcileBoundRows() {
    if (!mounted) return;
    final controller = widget.controller;
    if (!controller.isBoundToExternalTable ||
        controller.linkFrom.value == null) {
      return;
    }
    final delegate = context
        .findAncestorWidgetOfExactType<MzSliverTable>()
        ?.delegate;
    if (delegate == null) return;
    controller.notifyRowsChanged((cell) {
      final count = delegate.rowCount;
      final key = cell.rowKey;
      if (key == null) return cell.row < 0 || cell.row >= count;
      if (cell.row >= 0 &&
          cell.row < count &&
          delegate.rowKey(cell.row) == key) {
        return false;
      }
      for (var r = 0; r < count; r++) {
        if (delegate.rowKey(r) == key) return false;
      }
      return true;
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _attach();
    _syncDelegateListener();
  }

  @override
  void didUpdateWidget(MzTimelineHeader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      if (_position case final position?) {
        oldWidget.controller.detachColumn(position);
      }
      _position = null;
    }
    _attach();
    _syncDelegateListener();
  }

  /// Attaches the table's sideways position, plan and direction; telling
  /// no one (as a ScrollController attaching a position), since this runs
  /// as the table builds.
  void _attach() {
    final plan = MzSliverTable.maybePlanOf(context);
    final body = MzSliverTable.horizontalPositionOf(context);
    final controller = widget.controller;
    if (plan?.columnById(widget.columnId) == null || body == null) {
      if (_position case final position?) controller.detachColumn(position);
      _position = null;
      return;
    }
    assert(
      identical(
        MzSliverTable.maybeControllerOf(context),
        controller.effectiveTableController,
      ),
      'A timeline column is shown by a table of its controller: give the '
      "table the app's timeline controller, or none for MzTimeline's own",
    );
    if (_position case final old? when !identical(old, body)) {
      controller.detachColumn(old);
    }
    _position = body;
    controller.attachColumn((
      position: body,
      plan: plan!,
      columnId: widget.columnId,
      rtl: Directionality.of(context) == TextDirection.rtl,
      editing: widget.editing,
      disableAnimations: MediaQuery.maybeDisableAnimationsOf(context) ?? false,
    ));
  }

  bool _needsAttach = false;

  @override
  void activate() {
    super.activate();
    _needsAttach = true;
  }

  @override
  void deactivate() {
    if (_position case final at?) {
      widget.controller.detachColumn(at);
      _position = null;
    }
    super.deactivate();
  }

  @override
  void dispose() {
    _delegateListenable?.removeListener(_reconcileBoundRows);
    _delegateListenable = null;
    if (_position case final at?) widget.controller.detachColumn(at);
    if (_ownText case final cache?) {
      PaintingBinding.instance.systemFonts.removeListener(_clearText);
      cache.dispose();
    }
    super.dispose();
  }

  void _announce(String message) {
    if (!mounted || !SemanticsBinding.instance.semanticsEnabled) return;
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

  @override
  Widget build(BuildContext context) {
    if (_needsAttach) {
      _needsAttach = false;
      _attach();
    }
    final controller = widget.controller;
    final scaler = MediaQuery.textScalerOf(context);
    final boldText = MediaQuery.boldTextOf(context);
    final direction = Directionality.of(context);
    final labels = widget.labels ?? MzTimelineLocalizations.of(context);
    controller.ambientLabels = labels;
    _reconcileBoundRows();
    final resolvedStyle = MzTimelineThemeData.of(context).merge(widget.style);
    final preferredHeight =
        MzTimeline.headerRowExtent *
        (controller.headerTiers + widget.lanes.length) *
        scaler.scale(1);
    final preferredSize = Size(controller.contentWidth, preferredHeight);
    return _MzTimelineHeaderBox(
      controller: controller,
      columnId: widget.columnId,
      title: widget.title,
      labels: labels,
      lanes: widget.lanes,
      textDirection: direction,
      preferredSize: preferredSize,
      semanticsResolver: MzTimelineSemantics.maybeOf(context),
      semanticsScopeId: MzTimelineSemantics.scopeIdOf(context),
      onAnnounce: _announce,
      child: CustomPaint(
        size: preferredSize,
        painter: _MzTimelineHeaderPainter(
          controller: controller,
          style: resolvedStyle,
          labels: labels,
          lanes: widget.lanes,
          textCache: _textCache,
          textScaler: scaler,
          boldText: boldText,
          textDirection: direction,
          repaint: controller.headerRepaint,
        ),
      ),
    );
  }
}

/// The header's box: fills its cell (or uses finite [preferredSize] when
/// placed standalone in unbounded constraints), opens a newly attached
/// position on the initial date as it lays out
/// ([MzTimelineController.openAttached]), and emits lazy header, lane and
/// visible-span semantics via [MzLazySemanticsMixin].
class _MzTimelineHeaderBox extends SingleChildRenderObjectWidget {
  const _MzTimelineHeaderBox({
    required this.controller,
    required this.columnId,
    required this.title,
    required this.labels,
    required this.lanes,
    required this.textDirection,
    required this.preferredSize,
    required this.semanticsResolver,
    required this.semanticsScopeId,
    required this.onAnnounce,
    super.child,
  });

  final MzTimelineController controller;
  final Object columnId;
  final String? title;
  final MzTimelineLocalizations labels;
  final List<MzTimelineLane> lanes;
  final TextDirection textDirection;
  final Size preferredSize;
  final MzTimelineSemanticsResolver? semanticsResolver;
  final String? semanticsScopeId;
  final ValueChanged<String> onAnnounce;

  @override
  _RenderMzTimelineHeaderBox createRenderObject(BuildContext context) =>
      _RenderMzTimelineHeaderBox(
        controller: controller,
        columnId: columnId,
        title: title,
        labels: labels,
        lanes: lanes,
        textDirection: textDirection,
        preferredSize: preferredSize,
        semanticsResolver: semanticsResolver,
        semanticsScopeId: semanticsScopeId,
        onAnnounce: onAnnounce,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderMzTimelineHeaderBox renderObject,
  ) {
    renderObject
      ..controller = controller
      ..columnId = columnId
      ..title = title
      ..labels = labels
      ..lanes = lanes
      ..textDirection = textDirection
      ..preferredSize = preferredSize
      ..semanticsResolver = semanticsResolver
      ..semanticsScopeId = semanticsScopeId
      ..onAnnounce = onAnnounce;
  }
}

class _RenderMzTimelineHeaderBox extends RenderProxyBox
    with MzLazySemanticsMixin {
  _RenderMzTimelineHeaderBox({
    required this._controller,
    required this._columnId,
    required this._title,
    required this._labels,
    required this._lanes,
    required this._textDirection,
    required this._preferredSize,
    required this._semanticsResolver,
    required this._semanticsScopeId,
    required this.onAnnounce,
  });

  ValueChanged<String> onAnnounce;

  static const double _kZoomStep = 1.15;

  MzTimelineController get controller => _controller;
  MzTimelineController _controller;
  set controller(MzTimelineController value) {
    if (identical(value, _controller)) return;
    if (attached) {
      _controller.headerRepaint.removeListener(_onControllerChanged);
      value.headerRepaint.addListener(_onControllerChanged);
    }
    _controller = value;
    markNeedsLayout();
    if (owner?.semanticsOwner != null) markNeedsSemanticsUpdate();
  }

  Object get columnId => _columnId;
  Object _columnId;
  set columnId(Object value) {
    if (value == _columnId) return;
    _columnId = value;
    if (owner?.semanticsOwner != null) markNeedsSemanticsUpdate();
  }

  String? get title => _title;
  String? _title;
  set title(String? value) {
    if (value == _title) return;
    _title = value;
    if (owner?.semanticsOwner != null) markNeedsSemanticsUpdate();
  }

  MzTimelineLocalizations get labels => _labels;
  MzTimelineLocalizations _labels;
  set labels(MzTimelineLocalizations value) {
    if (value == _labels) return;
    _labels = value;
    if (owner?.semanticsOwner != null) markNeedsSemanticsUpdate();
  }

  List<MzTimelineLane> get lanes => _lanes;
  List<MzTimelineLane> _lanes;
  set lanes(List<MzTimelineLane> value) {
    if (listEquals(value, _lanes)) return;
    _lanes = value;
    if (owner?.semanticsOwner != null) markNeedsSemanticsUpdate();
  }

  TextDirection get textDirection => _textDirection;
  TextDirection _textDirection;
  set textDirection(TextDirection value) {
    if (value == _textDirection) return;
    _textDirection = value;
    if (owner?.semanticsOwner != null) markNeedsSemanticsUpdate();
  }

  Size get preferredSize => _preferredSize;
  Size _preferredSize;
  set preferredSize(Size value) {
    if (value == _preferredSize) return;
    _preferredSize = value;
    markNeedsLayout();
  }

  MzTimelineSemanticsResolver? get semanticsResolver => _semanticsResolver;
  MzTimelineSemanticsResolver? _semanticsResolver;
  set semanticsResolver(MzTimelineSemanticsResolver? value) {
    if (value == _semanticsResolver) return;
    _semanticsResolver = value;
    if (owner?.semanticsOwner != null) markNeedsSemanticsUpdate();
  }

  String? get semanticsScopeId => _semanticsScopeId;
  String? _semanticsScopeId;
  set semanticsScopeId(String? value) {
    if (value == _semanticsScopeId) return;
    _semanticsScopeId = value;
    if (owner?.semanticsOwner != null) markNeedsSemanticsUpdate();
  }

  // Keyed child SemanticsNode pools keep stable IDs across horizontal scroll.
  final Map<int, SemanticsNode> _laneNodes = {};
  final Map<(int, int), SemanticsNode> _spanNodes = {};

  void _onControllerChanged() {
    if (attached && owner?.semanticsOwner != null) {
      markNeedsSemanticsUpdate();
    }
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _controller.headerRepaint.addListener(_onControllerChanged);
  }

  @override
  void detach() {
    _controller.headerRepaint.removeListener(_onControllerChanged);
    _laneNodes.clear();
    _spanNodes.clear();
    super.detach();
  }

  @override
  void clearSemantics() {
    _laneNodes.clear();
    _spanNodes.clear();
    super.clearSemantics();
  }

  @override
  void performLayout() {
    _controller.openAttached();
    final c = constraints;
    final targetWidth = c.hasBoundedWidth
        ? c.maxWidth
        : c.constrainWidth(_preferredSize.width);
    final targetHeight = c.hasBoundedHeight
        ? c.maxHeight
        : c.constrainHeight(_preferredSize.height);
    final childConstraints = BoxConstraints.tightFor(
      width: targetWidth,
      height: targetHeight,
    );
    if (child != null) {
      child!.layout(childConstraints, parentUsesSize: true);
      size = child!.size;
    } else {
      size = constraints.constrain(Size(targetWidth, targetHeight));
    }
  }

  void _announceZoomIfChanged(double beforeExtent) {
    if (_controller.dayExtent == beforeExtent) return;
    if (_controller.zoom case final z?) {
      final presetWidth = MzTimeScale.forZoom(z).dayExtent;
      final pct = (_controller.dayExtent / presetWidth * 100).round();
      final base = _labels.zoomName(z);
      final name = pct == 100 ? base : '$base (${_labels.formatCount(pct)}%)';
      onAnnounce(_labels.zoomChangedAnnouncement(name));
    }
  }

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    if (!shouldResolveSemantics) return;
    final c = _controller;
    final zoomLabel = c.zoom == null ? '' : _labels.zoomName(c.zoom!);
    final int firstDay;
    final int lastDay;
    if (c.visibleExtent case final extent?) {
      firstDay = c.dayAtX(math.max(0, extent.start)).floor();
      lastDay = math.max(
        firstDay,
        c.dayAtX(math.min(c.contentWidth, extent.end)).floor(),
      );
    } else {
      firstDay = c.startDay;
      lastDay = math.max(c.startDay, c.endDay - 1);
    }
    final visibleRange = _labels.dateRange(
      mzDateOfDay(firstDay),
      mzDateOfDay(lastDay),
    );
    final todayVisible = c.todayDay >= firstDay && c.todayDay <= lastDay;
    final summary = _labels.headerSemantics(
      title: _title ?? _labels.columnTitle,
      zoom: zoomLabel,
      visibleRange: visibleRange,
      todayDate: todayVisible ? _labels.date(c.today) : null,
    );
    config
      ..isSemanticBoundary = true
      ..label = summary
      ..textDirection = _textDirection
      ..customSemanticsActions = {
        CustomSemanticsAction(label: _labels.zoomIn): () {
          final before = c.dayExtent;
          c.zoomBy(_kZoomStep);
          _announceZoomIfChanged(before);
        },
        CustomSemanticsAction(label: _labels.zoomOut): () {
          final before = c.dayExtent;
          c.zoomBy(1 / _kZoomStep);
          _announceZoomIfChanged(before);
        },
        CustomSemanticsAction(label: _labels.resetZoom): () {
          final before = c.dayExtent;
          c.zoom = MzTimeZoom.weeks;
          _announceZoomIfChanged(before);
        },
        CustomSemanticsAction(label: _labels.jumpToToday): () {
          unawaited(c.scrollToToday());
          onAnnounce(_labels.scrolledToDateAnnouncement(_labels.date(c.today)));
        },
      };
    // Avoid redundant nested heading inside MzRowSemantics's columnHeader.
    if (!c.hasColumn) {
      config.isHeader = true;
    }
    if (_lanes.isNotEmpty) {
      config.explicitChildNodes = true;
    }
    _semanticsResolver?.applyTo(
      config,
      MzTimelineHeaderTarget(columnId: _columnId, scopeId: _semanticsScopeId),
      textDirection: _textDirection,
      preserveRole: true,
      preserveBoundary: true,
    );
  }

  @override
  void assembleSemanticsNode(
    SemanticsNode node,
    SemanticsConfiguration config,
    Iterable<SemanticsNode> children,
  ) {
    if (!shouldResolveSemantics || _lanes.isEmpty || !hasSize || size.isEmpty) {
      _laneNodes.clear();
      _spanNodes.clear();
      super.assembleSemanticsNode(node, config, children);
      return;
    }
    final c = _controller;
    final scale = c.scale;
    final full = Offset.zero & size;
    final visible = switch (c.visibleExtent) {
      final extent? => full.intersect(
        Rect.fromLTRB(extent.start, 0, extent.end, size.height),
      ),
      null => full,
    };
    if (visible.isEmpty) {
      _laneNodes.clear();
      _spanNodes.clear();
      super.assembleSemanticsNode(node, config, children);
      return;
    }
    final totalRows = scale.tiers.length + _lanes.length;
    final rowHeight = size.height / totalRows;
    final assembledLanes = <SemanticsNode>[];
    final activeLaneKeys = <int>{};
    final activeSpanKeys = <(int, int)>{};

    for (var laneIndex = 0; laneIndex < _lanes.length; laneIndex++) {
      final lane = _lanes[laneIndex];
      final top = (scale.tiers.length + laneIndex) * rowHeight;
      final laneRect = Rect.fromLTRB(
        visible.left,
        top,
        visible.right,
        top + rowHeight,
      );
      if (laneRect.isEmpty) continue;

      final spanChildren = <SemanticsNode>[];
      for (var spanIndex = 0; spanIndex < lane.spans.length; spanIndex++) {
        final span = lane.spans[spanIndex];
        final a = mzDayOf(span.start);
        final b = mzDayOf(span.end);
        final start = math.min(a, b);
        final end = math.max(a, b) + 1;
        final singleDay = start == end - 1;
        final rawRect = singleDay
            ? Rect.fromLTRB(
                c.xOfDay(start),
                top,
                math.max(c.xOfDay(end), c.xOfDay(start) + 12),
                top + rowHeight,
              )
            : Rect.fromLTRB(
                c.xOfDay(start) + 1,
                top + 3,
                math.max(c.xOfDay(end) - 1, c.xOfDay(start) + 7),
                top + rowHeight - 4,
              );
        // Exclude spans occluded outside the visible horizontal viewport.
        final clipped = rawRect.intersect(visible);
        if (clipped.isEmpty) continue;

        final spanKey = (laneIndex, spanIndex);
        activeSpanKeys.add(spanKey);
        final spanNode = _spanNodes.putIfAbsent(
          spanKey,
          () => SemanticsNode(showOnScreen: showOnScreen),
        );

        final dates = singleDay
            ? _labels.date(span.start)
            : _labels.dateRange(span.start, span.end);
        final spanConfig = SemanticsConfiguration()
          ..isSemanticBoundary = true
          ..label = _labels.spanSemantics(
            span.label,
            dates,
            singleDay: singleDay,
          )
          ..textDirection = _textDirection;
        _semanticsResolver?.applyTo(
          spanConfig,
          MzTimelineSpanTarget(
            columnId: _columnId,
            laneIndex: laneIndex,
            spanIndex: spanIndex,
            label: span.label,
            scopeId: _semanticsScopeId,
          ),
          textDirection: _textDirection,
          preserveRole: true,
        );
        MzLazySemanticsMixin.markDirtyIfIdentifierChanged(spanNode, spanConfig);
        // Keep rect in header coordinates (laneNode.transform is null).
        spanNode
          ..rect = clipped
          ..updateWith(config: spanConfig);
        spanChildren.add(spanNode);
      }

      activeLaneKeys.add(laneIndex);
      final laneNode = _laneNodes.putIfAbsent(
        laneIndex,
        () => SemanticsNode(showOnScreen: showOnScreen),
      );
      final laneConfig = SemanticsConfiguration()
        ..isSemanticBoundary = true
        ..explicitChildNodes = spanChildren.isNotEmpty
        ..label = _labels.laneSemantics(lane.label)
        ..textDirection = _textDirection;
      _semanticsResolver?.applyTo(
        laneConfig,
        MzTimelineLaneTarget(
          columnId: _columnId,
          laneIndex: laneIndex,
          label: lane.label,
          scopeId: _semanticsScopeId,
        ),
        textDirection: _textDirection,
        preserveRole: true,
      );
      MzLazySemanticsMixin.markDirtyIfIdentifierChanged(laneNode, laneConfig);
      laneNode
        ..rect = laneRect
        ..updateWith(
          config: laneConfig,
          childrenInInversePaintOrder: spanChildren,
        );
      assembledLanes.add(laneNode);
    }

    _laneNodes.removeWhere((k, _) => !activeLaneKeys.contains(k));
    _spanNodes.removeWhere((k, _) => !activeSpanKeys.contains(k));

    super.assembleSemanticsNode(node, config, [...children, ...assembledLanes]);
  }
}

class _MzTimelineHeaderPainter extends CustomPainter {
  _MzTimelineHeaderPainter({
    required this.controller,
    required this.style,
    required this.labels,
    required this.lanes,
    required this.textCache,
    required this.textScaler,
    required this.boldText,
    required this.textDirection,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final MzTimelineController controller;
  final MzTimelineThemeData style;
  final MzTimelineLocalizations labels;
  final List<MzTimelineLane> lanes;

  /// Lays the labels out: the table's text cache.
  final MzTextCache textCache;
  final TextScaler textScaler;
  final bool boldText;
  final TextDirection textDirection;

  // Reused across units and frames.
  final Paint _fill = Paint();
  final Paint _major = Paint();
  final Paint _minor = Paint();
  final Path _todayMarker = Path();
  final Path _markerPath = Path();

  // Cached styles keep identical() hits in MzTextCache across scroll/zoom
  // repaints without per-frame TextStyle.copyWith allocations.
  late final TextStyle _topStyle = _maybeBold(style.headerTextStyle!);
  late final TextStyle _minorStyle = _maybeBold(style.headerMinorTextStyle!);
  late final TextStyle _todayStyle = _minorStyle.copyWith(
    color: mzTimelineContrastInk(
      style.todayColor!,
      backdrop: style.headerColor,
    ),
    fontWeight: FontWeight.w700,
  );
  late final TextStyle _laneBaseStyle = _maybeBold(style.laneTextStyle!);
  late final TextStyle _markerLabelStyle = () {
    final ink = mzTimelineContrastInk(
      style.headerColor!,
      preferred: _laneBaseStyle.color,
    );
    return ink == _laneBaseStyle.color
        ? _laneBaseStyle
        : _laneBaseStyle.copyWith(color: ink);
  }();
  final Map<Color, TextStyle> _laneSpanStyles = {};
  final Map<Color, Color> _markerColors = {};

  Color _markerColorFor(Color raw) => _markerColors[raw] ??= () {
    if (_markerColors.length >= 32) _markerColors.clear();
    return mzTimelineEnsureSurfaceContrast(
      raw,
      style.headerColor!,
      style.headerTextStyle!.color ?? const Color(0xFF1D1F22),
    );
  }();

  TextStyle _maybeBold(TextStyle base) {
    if (!boldText) return base;
    final weight = base.fontWeight;
    if (weight != null && weight.value >= FontWeight.w700.value) return base;
    return base.copyWith(fontWeight: FontWeight.w700);
  }

  TextStyle _laneStyleFor(Color fill) => _laneSpanStyles[fill] ??= () {
    if (_laneSpanStyles.length >= 32) _laneSpanStyles.clear();
    final ink = mzTimelineContrastInk(
      fill,
      preferred: _laneBaseStyle.color,
      backdrop: style.headerColor,
    );
    return ink == _laneBaseStyle.color
        ? _laneBaseStyle
        : _laneBaseStyle.copyWith(color: ink);
  }();

  /// [text] in [style] on one line, from the table's text cache: let go
  /// of it ([MzCachedParagraph.discard]) once painted.
  MzCachedParagraph _textOf(String text, TextStyle style) =>
      textCache.paragraph(text, style, textDirection, textScaler);

  @override
  void paint(Canvas canvas, Size size) {
    final c = controller;
    final scale = c.scale;
    final full = Offset.zero & size;
    // From the table's layout when known: the canvas's clip bounds are
    // only a guess, and on the web they can lag behind a resize.
    final visible = switch (c.visibleExtent) {
      final extent? => full.intersect(
        Rect.fromLTRB(extent.start, 0, extent.end, size.height),
      ),
      null => canvas.getLocalClipBounds().intersect(full),
    };
    if (visible.isEmpty) return;

    canvas
      ..save()
      ..clipRect(visible)
      // The bottom pixel is left to the header's own bottom border, which
      // then runs on unbroken from the pinned columns.
      ..drawRect(
        Rect.fromLTRB(
          visible.left,
          visible.top,
          visible.right,
          math.max(visible.top, visible.bottom - 1),
        ),
        _fill..color = style.headerColor!,
      );

    final firstDay = c.dayAtX(visible.left).floor();
    final lastDay = c.dayAtX(visible.right).ceil();
    final rows = scale.tiers.length + lanes.length;
    final rowHeight = size.height / rows;
    final major = _major..color = style.majorGridColor!;
    final minor = _minor..color = style.gridColor!;
    final textScaleFactor = math.max(1, textScaler.scale(1)).toDouble();

    for (var i = 0; i < scale.tiers.length; i++) {
      final unit = scale.tiers[i];
      final top = i * rowHeight;
      final isTop = i == 0;
      var day = unit.startOf(firstDay, weekStart: scale.weekStart);
      while (day <= lastDay) {
        final next = unit.nextStart(day);
        final x0 = c.xOfDay(day);
        final x1 = c.xOfDay(next);
        final width = x1 - x0;
        if (unit == MzTimeUnit.day &&
            scale.shadesDays &&
            !scale.workingDays.contains(mzWeekdayOf(day))) {
          canvas.drawRect(
            Rect.fromLTRB(x0, top, x1, top + rowHeight),
            _fill..color = style.weekendColor!,
          );
        }
        if (width >= 3) {
          canvas.drawRect(
            Rect.fromLTWH(x0, top, 1, rowHeight),
            isTop ? major : minor,
          );
        }
        _unitLabel(
          canvas,
          unit,
          day,
          x0,
          x1,
          top,
          rowHeight,
          visible,
          isTop,
          textScaleFactor,
        );
        day = next;
      }
      if (i < rows - 1) {
        canvas.drawRect(
          Rect.fromLTWH(visible.left, top + rowHeight - 1, visible.width, 1),
          minor,
        );
      }
    }

    for (var i = 0; i < lanes.length; i++) {
      final top = (scale.tiers.length + i) * rowHeight;
      _lane(
        canvas,
        lanes[i],
        top,
        rowHeight,
        firstDay,
        lastDay,
        visible,
        textScaleFactor,
      );
      if (i < lanes.length - 1) {
        canvas.drawRect(
          Rect.fromLTWH(visible.left, top + rowHeight - 1, visible.width, 1),
          minor,
        );
      }
    }

    // Today's line under the units, topped with a marker.
    final today = c.todayDay;
    if (today >= firstDay && today <= lastDay) {
      final x = c.xOfDay(today + 0.5);
      final top = scale.tiers.length * rowHeight - 1;
      final paint = _fill..color = style.todayColor!;
      canvas
        ..drawRect(Rect.fromLTRB(x - 1, top, x + 1, size.height), paint)
        ..drawPath(
          _todayMarker
            ..reset()
            ..moveTo(x - 6, top)
            ..lineTo(x + 6, top)
            ..lineTo(x, top + 7)
            ..close(),
          paint,
        );
    }

    canvas.restore();
  }

  void _unitLabel(
    Canvas canvas,
    MzTimeUnit unit,
    int day,
    double x0,
    double x1,
    double top,
    double height,
    Rect visible,
    bool isTop,
    double textScaleFactor,
  ) {
    final width = x1 - x0;
    final isDay = unit == MzTimeUnit.day;
    final isToday = isDay && day == controller.todayDay;
    final effectiveWidth = width / textScaleFactor;
    final useCombinedDay = isDay && effectiveWidth >= 44;
    final text = useCombinedDay
        ? labels.dayHeaderLabel(day)
        : labels.unitLabel(unit, day, effectiveWidth);
    final labelStyle = isToday
        ? _todayStyle
        : (isTop ? _topStyle : _minorStyle);
    var painter = _textOf(text, labelStyle);
    // At large text scales (e.g. 200%), fall back from combined weekday+day
    // to compact day number so labels degrade gracefully instead of vanishing.
    if (useCombinedDay && painter.width + 4 > width) {
      painter.discard();
      painter = _textOf(
        labels.unitLabel(unit, day, effectiveWidth),
        labelStyle,
      );
    }
    _paintUnitLabel(
      canvas,
      painter,
      x0,
      x1,
      top,
      height,
      visible,
      isTop,
      isToday,
    );
    painter.discard();
  }

  void _paintUnitLabel(
    Canvas canvas,
    MzCachedParagraph painter,
    double x0,
    double x1,
    double top,
    double height,
    Rect visible,
    bool isTop,
    bool isToday,
  ) {
    final width = x1 - x0;
    if (painter.width + 4 > width && !isTop) return;
    final isRtl = textDirection == TextDirection.rtl;
    final double x;
    if (isTop) {
      if (isRtl) {
        // RTL sticky alignment: hug the visible right edge while inside unit.
        x = math.max(
          math.min(x1 - 8 - painter.width, visible.right - 8 - painter.width),
          x0 + 4,
        );
        if (x + painter.width > x1 - 2) return;
      } else {
        // Kept on screen while its unit is, pushed out by the next one.
        x = math.min(
          math.max(x0 + 8, visible.left + 8),
          x1 - 4 - painter.width,
        );
        if (x < x0 + 2) return;
      }
    } else {
      // Centred, but kept on screen while its unit is partly scrolled
      // off (like a pinned header).
      final centred = x0 + (width - painter.width) / 2;
      if (isRtl) {
        x = math.max(
          math.min(centred, visible.right - 4 - painter.width),
          math.min(centred, x0 + 2),
        );
      } else {
        x = math.min(
          math.max(centred, visible.left + 4),
          math.max(centred, x1 - 2 - painter.width),
        );
      }
    }
    final y = top + (height - painter.height) / 2;
    if (isToday) {
      canvas.drawRRect(
        RRect.fromLTRBR(
          x - 4,
          y - 1,
          x + painter.width + 4,
          y + painter.height + 1,
          const Radius.circular(4),
        ),
        _fill..color = style.todayColor!,
      );
    }
    painter.paint(canvas, Offset(x, y));
  }

  void _lane(
    Canvas canvas,
    MzTimelineLane lane,
    double top,
    double height,
    int firstDay,
    int lastDay,
    Rect visible,
    double textScaleFactor,
  ) {
    final c = controller;
    final isRtl = textDirection == TextDirection.rtl;
    final fontSize = (_laneBaseStyle.fontSize ?? 11) * textScaleFactor;
    for (final span in lane.spans) {
      final a = mzDayOf(span.start);
      final b = mzDayOf(span.end);
      final start = math.min(a, b);
      final end = math.max(a, b) + 1;
      if (start == end - 1) {
        _marker(
          canvas,
          span,
          start,
          top,
          height,
          lastDay,
          visible,
          fontSize,
          isRtl,
        );
        continue;
      }
      if (end < firstDay || start > lastDay) continue;
      final x0 = c.xOfDay(start);
      final x1 = math.max(c.xOfDay(end), x0 + 6);
      final box = Rect.fromLTRB(x0 + 1, top + 3, x1 - 1, top + height - 4);
      final fillColor = span.color ?? style.laneColor!;
      canvas
        ..drawRRect(
          RRect.fromRectAndRadius(box, const Radius.circular(3)),
          _fill..color = fillColor,
        )
        ..save()
        ..clipRect(box);
      final painter = _textOf(span.label, _laneStyleFor(fillColor));
      if (painter.width + 8 <= box.width) {
        final double x;
        if (isRtl) {
          final sticky = math.max(
            math.min(
              box.right - 6 - painter.width,
              visible.right - 6 - painter.width,
            ),
            box.left + 6,
          );
          x = math.min(sticky, box.right - 4 - painter.width);
        } else {
          final sticky = math.min(
            math.max(box.left + 6, visible.left + 6),
            box.right - 6 - painter.width,
          );
          x = math.max(sticky, box.left + 4);
        }
        painter.paint(canvas, Offset(x, box.center.dy - painter.height / 2));
      }
      painter.discard();
      canvas.restore();
    }
  }

  /// A single-day span (a release): a diamond on its day with the label
  /// beside it.
  void _marker(
    Canvas canvas,
    MzTimelineSpan span,
    int day,
    double top,
    double height,
    int lastDay,
    Rect visible,
    double scaledFontSize,
    bool isRtl,
  ) {
    if (!isRtl && day > lastDay) return;
    final c = controller;
    final x = (c.xOfDay(day) + c.xOfDay(day + 1)) / 2;
    final cy = top + height / 2;
    final r = math.max(3, math.min(6, height / 2 - 3)).toDouble();
    // Conservative upper bound on single-line label width so historical
    // offscreen markers skip text layout and MzTextCache lookups entirely.
    final maxLabelWidth = span.label.length * scaledFontSize * 1.25 + 16;
    if (isRtl) {
      if (x - r - 4 - maxLabelWidth > visible.right || x + r < visible.left) {
        return;
      }
    } else {
      if (x + r + 4 + maxLabelWidth < visible.left || x - r > visible.right) {
        return;
      }
    }
    final painter = _textOf(span.label, _markerLabelStyle);
    final labelVisible = isRtl
        ? x - r - 4 - painter.width <= visible.right && x + r >= visible.left
        : x + r + 4 + painter.width >= visible.left && x - r <= visible.right;
    if (labelVisible) {
      _paintMarker(canvas, span, painter, x, cy, r, isRtl);
    }
    painter.discard();
  }

  void _paintMarker(
    Canvas canvas,
    MzTimelineSpan span,
    MzCachedParagraph painter,
    double x,
    double cy,
    double r,
    bool isRtl,
  ) {
    canvas.drawPath(
      _markerPath
        ..reset()
        ..moveTo(x, cy - r)
        ..lineTo(x + r, cy)
        ..lineTo(x, cy + r)
        ..lineTo(x - r, cy)
        ..close(),
      _fill..color = _markerColorFor(span.color ?? style.laneColor!),
    );
    final labelX = isRtl ? x - r - 4 - painter.width : x + r + 4;
    painter.paint(canvas, Offset(labelX, cy - painter.height / 2));
  }

  @override
  bool shouldRepaint(_MzTimelineHeaderPainter old) =>
      old.controller != controller ||
      old.style != style ||
      old.labels != labels ||
      !listEquals(old.lanes, lanes) ||
      !identical(old.textCache, textCache) ||
      old.textScaler != textScaler ||
      old.boldText != boldText ||
      old.textDirection != textDirection;
}

/// Exposes the resolved single-day marker label colour of a header painter
/// for contrast verification in tests.
@internal
Color? mzTimelineHeaderMarkerLabelColor(CustomPainter? painter) =>
    painter is _MzTimelineHeaderPainter
    ? painter._markerLabelStyle.color
    : null;
