import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/columns/mz_column_plan.dart';
import 'package:mz_table/src/columns/mz_column_width_solve.dart';
import 'package:mz_table/src/rendering/mz_table_node.dart';
import 'package:mz_table/src/rows/mz_row_gesture_builder.dart';
import 'package:mz_table/src/scrolling/mz_table_horizontal_scroll.dart';
import 'package:mz_table/src/scrolling/mz_table_scrollbars.dart';
import 'package:mz_table/src/table/mz_sliver_table.dart';
import 'package:mz_table/src/table/mz_table_scope.dart';
import 'package:mz_table/src/theme/mz_table_theme_data.dart';

// A table's sideways scrolling: its State is the ScrollContext of its
// positions (one per region, [MzTableScrollContext]), as `ScrollableState`
// is (widgets/scrollable.dart), and drives them from the table's one drag
// recognizer and pointer signals; the pure parts, the recognizer and an
// area's context are beside it.

/// A region of a table that scrolls sideways on its own.
enum MzTableScrollRegion {
  /// The columns between the pins.
  body,

  /// The leading pinned scroll area.
  leading,

  /// The trailing pinned scroll area.
  trailing,
}

// The region of [s] under the table's x [dx] (physical; the
// rows'), for a table with the scroll areas [leading] and [trailing]: a
// pure read of the solved columns, made at event time.
MzTableScrollRegion _scrollRegionAt(
  MzColumnSolution s,
  double dx, {
  required bool rtl,
  required bool leading,
  required bool trailing,
}) {
  final x = rtl ? s.viewportWidth - dx : dx;
  if (leading &&
      x >= s.leadingScrollAreaStart &&
      x < s.leadingScrollAreaStart + s.leadingScrollAreaWidth) {
    return MzTableScrollRegion.leading;
  }
  if (trailing &&
      x >= s.trailingScrollAreaStart &&
      x < s.trailingScrollAreaStart + s.trailingScrollAreaWidth) {
    return MzTableScrollRegion.trailing;
  }
  return MzTableScrollRegion.body;
}

/// The sideways drag of a table, one for the whole table (as a
/// `Scrollable`'s): a [HorizontalDragGestureRecognizer]
/// that joins the arena only for a pointer over a region that can scroll
/// (`GestureRecognizer.isPointerAllowed`), so a table that fits leaves
/// sideways drags to the widgets around it.
@internal
class MzHorizontalDrag extends HorizontalDragGestureRecognizer {
  /// Creates an [MzHorizontalDrag]: a drag that [allows] a pointer at the
  /// table's x (the rows', which span the table).
  MzHorizontalDrag({required this.allows, super.debugOwner});

  /// Whether a pointer at the table's x may start a drag.
  final bool Function(double dx) allows;

  @override
  bool isPointerAllowed(PointerEvent event) =>
      allows(event.localPosition.dx) && super.isPointerAllowed(event);

  @override
  bool isPointerPanZoomAllowed(PointerPanZoomStartEvent event) =>
      allows(event.localPosition.dx) && super.isPointerPanZoomAllowed(event);
}

/// The [ScrollContext] of a pinned scroll area's position: the table's
/// ([table]) in all but the notification context, which is the area's own
/// scrollbar ([bar]), so each bar hears only its area.
///
/// Its drags and semantics are the table's own (the body position's).
@internal
class MzScrollAreaContext implements ScrollContext {
  /// Creates an [MzScrollAreaContext] representing the context of a scroll area
  /// of [table], heard by [bar].
  MzScrollAreaContext(this.table, this.bar);

  /// The table's own context (its State).
  final ScrollContext table;

  /// The area's scrollbar.
  final GlobalKey bar;

  @override
  BuildContext? get notificationContext =>
      bar.currentContext ?? table.notificationContext;

  @override
  BuildContext get storageContext => table.storageContext;

  @override
  TickerProvider get vsync => table.vsync;

  @override
  AxisDirection get axisDirection => table.axisDirection;

  @override
  double get devicePixelRatio => table.devicePixelRatio;

  @override
  void setIgnorePointer(bool value) {}

  @override
  void setCanDrag(bool value) {}

  @override
  void setSemanticsActions(Set<SemanticsAction> actions) {}

  @override
  void saveOffset(double offset) {}
}

/// A pointer signal on a sideways [position] (null for none): registers
/// with the `pointerSignalResolver` only when it would scroll [position],
/// as `ScrollableState._receivedPointerSignal` does, so a vertical wheel
/// still reaches the vertical scroll view.
@internal
void mzSidewaysPointerSignal(
  PointerSignalEvent event,
  ScrollPosition? position, {
  required ScrollPhysics? physics,
  required ScrollBehavior behavior,
  required AxisDirection direction,
}) {
  if (position == null ||
      !position.hasViewportDimension ||
      !position.hasContentDimensions ||
      !position.hasPixels) {
    return;
  }
  if (event is PointerScrollEvent) {
    if (physics != null && !physics.shouldAcceptUserOffset(position)) {
      return;
    }
    // `ScrollableState._pointerSignalEventDelta`: the behavior's axis
    // modifier (Shift) turns a mouse wheel sideways.
    final flips =
        HardwareKeyboard.instance.logicalKeysPressed.any(
          behavior.pointerAxisModifiers.contains,
        ) &&
        event.kind == PointerDeviceKind.mouse;
    final Offset(:dx, :dy) = event.scrollDelta;
    // A wheel or trackpad event scrolls the axis it mostly moves along
    // (a trackpad swipe down carries a pixel or two of dx): one that
    // moves mostly down is the rows', unless the axis modifier turns a
    // mouse wheel sideways. Flutter's nested scrollables let the inner
    // one take any event with a delta on its axis; the table keeps its
    // rows' rule, so a vertical swipe never drifts the columns.
    if (!flips && dx.abs() <= dy.abs()) return;
    final delta = axisDirectionIsReversed(direction)
        ? -(flips ? dy : dx)
        : (flips ? dy : dx);
    // `ScrollableState._targetScrollOffsetForPointerScroll`, read as the
    // event registers and again as it resolves, as Flutter's.
    bool moves() =>
        position.hasPixels &&
        position.hasContentDimensions &&
        (position.pixels + delta).clamp(
              position.minScrollExtent,
              position.maxScrollExtent,
            ) !=
            position.pixels;
    if (delta != 0.0 && moves()) {
      GestureBinding.instance.pointerSignalResolver.register(event, (_) {
        if (moves()) position.pointerScroll(delta);
      });
    }
  } else if (event is PointerScrollInertiaCancelEvent) {
    position.pointerScroll(0);
  }
}

/// The table's own horizontal scrolling (D9), the [ScrollContext] of one
/// [ScrollPosition] per region (the body and any pinned scroll areas), as
/// `ScrollableState` keeps its position, with no horizontal `Scrollable`.
///
/// An area's position takes the State through an [MzScrollAreaContext], so its
/// scrollbar hears only its area. `RenderMzTableNode` applies the dimensions in
/// its layout. Under an [MzTableHorizontalScroll] the body scrolls by the
/// ancestor's position.
///
/// A State mixin, as `RestorationMixin`. Unlike `ScrollableState`, an old
/// position is disposed at once, not in a microtask: the rows drop it as
/// they update, before the next layout.
@internal
mixin MzTableScrollContext on State<MzSliverTable>, TickerProvider
    implements ScrollContext {
  /// The table's columns as they show, which tell the region under a
  /// pointer and where the body is.
  @protected
  MzColumnPlan get columnPlan;

  /// The table's resolved theme, whose scrollbars the strip shows.
  @protected
  MzTableThemeData get theme;

  /// The table's semantics node (`MzTableNode`), whose scroll actions
  /// are the body position's, as `ScrollableState` keys the gesture
  /// detector it gives its semantics actions to.
  final GlobalKey tableNodeKey = GlobalKey(debugLabel: 'mz-table node');

  late ScrollBehavior _configuration;
  ScrollPhysics? _physics;

  // The controllers made for the regions whose details give none.
  final Map<MzTableScrollRegion, ScrollController> _fallbacks = {};

  // The position of each region the table has, with the controller it is
  // attached to, as `ScrollableState` detaches from its old widget's
  // controller.
  final Map<MzTableScrollRegion, (ScrollPosition, ScrollController)>
  _positions = {};

  // The position of the [MzTableHorizontalScroll] above the table, which
  // the body scrolls by in place of a position of its own (§2.13: the
  // `PrimaryScrollController` lookup shape); null when there is none.
  ScrollPosition? _ancestor;

  /// The body's position: the ancestor's, or the table's own.
  ScrollPosition get horizontalPosition =>
      _ancestor ?? _positionOf(MzTableScrollRegion.body)!;

  /// The offsets the rows paint at; the same object while the positions
  /// are the same.
  late MzTableHorizontalOffsets horizontalOffsets;

  /// The positions the semantics sliver applies the widths to.
  late MzTableHorizontalPositions horizontalPositions;

  // The position of [region], or null when the table has no such region.
  ScrollPosition? _positionOf(MzTableScrollRegion region) =>
      _positions[region]?.$1;

  // The details of [region] in [table].
  static ScrollableDetails? _detailsOf(
    MzSliverTable table,
    MzTableScrollRegion region,
  ) => switch (region) {
    .body => table.horizontalDetails,
    .leading => table.leadingAreaDetails,
    .trailing => table.trailingAreaDetails,
  };

  // Whether [table] has the pinned scroll area [region] (the body is
  // the table's unless an ancestor scrolls it).
  static bool _hasArea(MzSliverTable table, MzTableScrollRegion region) =>
      switch (region) {
        .body => true,
        .leading => table.pinning?.leadingExtent != null,
        .trailing => table.pinning?.trailingExtent != null,
      };

  // The controller of [region]'s position.
  ScrollController _controllerOf(MzTableScrollRegion region) =>
      _detailsOf(widget, region)?.controller ??
      (_fallbacks[region] ??= ScrollController());

  /// The contexts the scrollbars of the regions are built in, by region:
  /// their positions' notification contexts.
  late final List<GlobalKey> scrollbarKeys = [
    for (final region in MzTableScrollRegion.values)
      GlobalKey(debugLabel: 'mz-table ${region.name} bar'),
  ];

  // The context of each region's position, by region: the State for the
  // body, an [MzScrollAreaContext] for an area (one for its life: a new
  // position absorbs only one of the same context).
  late final List<ScrollContext> _contexts = [
    for (final region in MzTableScrollRegion.values)
      if (region == MzTableScrollRegion.body)
        this
      else
        MzScrollAreaContext(this, scrollbarKeys[region.index]),
  ];

  @override
  BuildContext? get notificationContext =>
      scrollbarKeys[MzTableScrollRegion.body.index].currentContext ??
      (mounted ? context : null);

  @override
  BuildContext get storageContext => context;

  @override
  TickerProvider get vsync => this;

  @override
  AxisDirection get axisDirection => _axisDirection;
  AxisDirection _axisDirection = AxisDirection.right;

  @override
  double get devicePixelRatio => _devicePixelRatio;
  double _devicePixelRatio = 1;

  @override
  void setIgnorePointer(bool value) {}

  bool _bodyCanDrag = false;

  @override
  void setCanDrag(bool value) {
    _drainRetired();
    _bodyCanDrag = value;
    if (!value && _dragRegion == MzTableScrollRegion.body) {
      _handleDragCancel();
    }
  }

  /// The scroll actions of the body's position, which the table's
  /// semantics node exposes.
  Set<SemanticsAction> get scrollActions => _semanticsActions;
  Set<SemanticsAction> _semanticsActions = const {};

  @override
  void setSemanticsActions(Set<SemanticsAction> actions) {
    if (setEquals(actions, _semanticsActions)) return;
    _semanticsActions = actions;
    // As ScrollableState replaces its gesture detector's semantics
    // actions: on the render object, with no build.
    final node = tableNodeKey.currentContext?.findRenderObject();
    if (node is RenderMzTableNode) node.scrollActions = actions;
  }

  @override
  void saveOffset(double offset) {}

  // Replaced positions waiting until the next update or dispose so a
  // `GlobalKey` reparenting in the same build frame (`RenderMzTableRow.attach`
  // before `updateRenderObject`) never touches a disposed `ScrollPosition`.
  final List<ScrollPosition> _retiredPositions = <ScrollPosition>[];

  void _drainRetired() {
    if (_retiredPositions.isEmpty) return;
    final list = _retiredPositions.toList();
    _retiredPositions.clear();
    for (final p in list) {
      p.dispose();
    }
  }

  final Map<MzTableScrollRegion, ScrollPhysics> _regionPhysics = {};

  ScrollPhysics? _physicsOf(MzTableScrollRegion region) =>
      _regionPhysics[region] ?? _physics;

  // Makes or updates the positions for the current configuration: from
  // `didChangeDependencies` and `didUpdateWidget`, as
  // `ScrollableState._updatePosition`. A body position made as the table
  // leaves the [MzTableHorizontalScroll] [left] starts at its offset, so
  // the rows stay where they were, as a new position absorbs an old one's
  // pixels (`ScrollPosition.absorb`).
  void _updateHorizontalPositions({ScrollPosition? left}) {
    _drainRetired();
    _configuration = ScrollConfiguration.of(context);
    final basePhysics = _configuration.getScrollPhysics(context);
    _physics =
        widget.horizontalDetails?.physics?.applyTo(basePhysics) ?? basePhysics;
    _regionPhysics.clear();
    for (final region in MzTableScrollRegion.values) {
      final old = _positions.remove(region);
      final ScrollPosition? made;
      if (_hasArea(widget, region) &&
          (region != MzTableScrollRegion.body || _ancestor == null)) {
        final physics =
            _detailsOf(widget, region)?.physics?.applyTo(basePhysics) ??
            basePhysics;
        _regionPhysics[region] = physics;
        final controller = _controllerOf(region);
        made = controller.createScrollPosition(
          physics,
          _contexts[region.index],
          old?.$1,
        );
        _retire(old);
        controller.attach(made);
        _positions[region] = (made, controller);
      } else {
        made = null;
        if (old?.$1 case final ScrollPositionWithSingleContext pos) {
          pos.goIdle();
        }
        _retire(old);
      }
      if (region != MzTableScrollRegion.body) continue;
      if (made == null) {
        _bodyCanDrag = false;
        setSemanticsActions(const {});
      } else if (old == null && left != null && left.hasPixels) {
        made.correctPixels(left.pixels);
      }
    }
    for (final r in _fallbacks.keys.toList()) {
      if (!identical(_positions[r]?.$2, _fallbacks[r])) {
        _fallbacks.remove(r)?.dispose();
      }
    }
    final (lead, trail) = (_positionOf(.leading), _positionOf(.trailing));
    horizontalOffsets = (
      body: horizontalPosition,
      leading: lead,
      trailing: trail,
    );
    horizontalControllers = Map.unmodifiable({
      for (final e in _positions.entries) e.key: e.value.$2,
    });
    scrollbarStrip = MzTableScrollbarStrip(
      controllers: horizontalControllers,
      barKeys: scrollbarKeys,
    );
    horizontalPositions = (
      body: _positionOf(.body),
      leading: lead,
      trailing: trail,
    );
  }

  void _retire(
    (ScrollPosition, ScrollController)? old, {
    bool dispose = false,
  }) {
    if (old case (final p, final c)) {
      c.detach(p);
      dispose ? p.dispose() : _retiredPositions.add(p);
    }
  }

  // The region under the table's x [dx] (physical): the plan solved at the
  // body's width now (a memo of the plan), as the rows laid it out.
  MzTableScrollRegion _regionAt(double dx) {
    final body = _ancestor ?? _positionOf(MzTableScrollRegion.body);
    if (body == null || !body.hasViewportDimension) {
      return MzTableScrollRegion.body;
    }
    return _scrollRegionAt(
      columnPlan.solve(body.viewportDimension),
      dx,
      rtl: axisDirection == AxisDirection.left,
      leading: _positions.containsKey(MzTableScrollRegion.leading),
      trailing: _positions.containsKey(MzTableScrollRegion.trailing),
    );
  }

  // Whether [region] can scroll: the body as its position told
  // ([setCanDrag]), an area as `ScrollPosition` would tell its context.
  bool _regionCanDrag(MzTableScrollRegion region) {
    if (region == MzTableScrollRegion.body) return _bodyCanDrag;
    final position = _positionOf(region);
    return position != null &&
        position.hasContentDimensions &&
        position.maxScrollExtent > position.minScrollExtent &&
        (_physicsOf(region)?.shouldAcceptUserOffset(position) ?? true);
  }

  // The table's one sideways drag, as `ScrollableState` keeps one
  // recognizer for its viewport: the table's semantics sliver gives it
  // every pointer that lands on the table (`MzTableNode.onPointerDown`),
  // and [_configureDrag] sets it up for the current configuration.
  late final MzHorizontalDrag _dragRecognizer =
      MzHorizontalDrag(allows: _allowsDragAt, debugOwner: this)
        ..onDown = _handleDragDown
        ..onStart = _handleDragStart
        ..onUpdate = ((details) => _drag?.update(details))
        ..onEnd = ((details) => _drag?.end(details))
        ..onCancel = _handleDragCancel;

  void _configureDrag() {
    _dragRecognizer
      ..minFlingDistance = _physics?.minFlingDistance
      ..minFlingVelocity = _physics?.minFlingVelocity
      ..maxFlingVelocity = _physics?.maxFlingVelocity
      ..velocityTrackerBuilder = _configuration.velocityTrackerBuilder(context)
      ..dragStartBehavior = DragStartBehavior.start
      ..multitouchDragStrategy = _configuration.getMultitouchDragStrategy(
        context,
      )
      ..gestureSettings = MediaQuery.maybeGestureSettingsOf(context)
      ..supportedDevices = _configuration.dragDevices;
  }

  /// A pointer down on the table, for its sideways drag.
  void addHorizontalPointer(PointerDownEvent event) =>
      _dragRecognizer.addPointer(event);

  /// A trackpad pan on the table, for its sideways drag.
  void addHorizontalPointerPanZoom(PointerPanZoomStartEvent event) =>
      _dragRecognizer.addPointerPanZoom(event);

  // Whether a drag that starts at the table's x [dx] scrolls a region: the
  // recognizer joins the arena only then, as `ScrollableState` removes
  // its recognizer while its position cannot scroll.
  bool _allowsDragAt(double dx) => _regionCanDrag(_regionAt(dx));

  MzTableScrollRegion? _dragRegion;
  Drag? _drag;
  ScrollHoldController? _hold;

  void _handleDragDown(DragDownDetails details) {
    assert(_drag == null, 'A drag is already running.');
    assert(_hold == null, 'A hold is already running.');
    final region = _dragRegion = _regionAt(details.localPosition.dx);
    _hold = _positionOf(region)?.hold(_disposeHold);
  }

  void _handleDragStart(DragStartDetails details) {
    assert(_drag == null, 'A drag is already running.');
    final region = _dragRegion;
    _drag = region == null
        ? null
        : _positionOf(region)?.drag(details, _disposeDrag);
    if (_hold != null) _disposeHold();
  }

  void _handleDragCancel() {
    _hold?.cancel();
    _drag?.cancel();
  }

  void _disposeHold() => _hold = null;

  void _disposeDrag() => _drag = null;

  /// A pointer signal on the table, for the region under it
  /// ([mzSidewaysPointerSignal]).
  void handleHorizontalPointerSignal(PointerSignalEvent event) {
    final region = _regionAt(event.localPosition.dx);
    mzSidewaysPointerSignal(
      event,
      region == .body ? horizontalPosition : _positionOf(region),
      physics: region == .body && _ancestor != null
          ? _ancestor!.physics
          : _physicsOf(region),
      behavior: _configuration,
      direction: axisDirection,
    );
  }

  // ---- Lifecycle ------------------------------------------------------------

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _devicePixelRatio = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1;
    _axisDirection = getAxisDirectionFromAxisReverseAndDirectionality(
      context,
      Axis.horizontal,
      false,
    );
    // The table depends on more than a Scrollable does (its theme, the
    // ambient text style): its positions are made again only when what
    // they are made of changed, as `ScrollableState._shouldUpdatePosition`
    // tells, so a theme change keeps the rows' offsets.
    final ancestor = MzTableHorizontalScroll.maybePositionOf(context);
    final previous = _ancestor;
    final ancestorChanged = !identical(ancestor, previous);
    _ancestor = ancestor;
    if ((_positions.isEmpty && _ancestor == null) ||
        ancestorChanged ||
        _scrollChanged()) {
      _updateHorizontalPositions(left: ancestorChanged ? previous : null);
    }
    _configureDrag();
  }

  // Whether the scroll behavior or its physics are another kind than the
  // positions were made with (`ScrollableState._shouldUpdatePosition`).
  bool _scrollChanged() {
    final configuration = ScrollConfiguration.of(context);
    if (configuration.runtimeType != _configuration.runtimeType ||
        configuration.shouldNotify(_configuration)) {
      return true;
    }
    final base = configuration.getScrollPhysics(context);
    ScrollPhysics? next =
        widget.horizontalDetails?.physics?.applyTo(base) ?? base;
    var old = _physics;
    do {
      if (next?.runtimeType != old?.runtimeType) return true;
      next = next?.parent;
      old = old?.parent;
    } while (next != null || old != null);
    return false;
  }

  @override
  void didUpdateWidget(MzSliverTable oldWidget) {
    super.didUpdateWidget(oldWidget);
    _drainRetired();
    if (MzTableScrollRegion.values.any((r) {
      final (cur, old) = (_detailsOf(widget, r), _detailsOf(oldWidget, r));
      return cur?.physics != old?.physics ||
          !identical(cur?.controller, old?.controller) ||
          _hasArea(widget, r) != _hasArea(oldWidget, r);
    })) {
      _updateHorizontalPositions();
      _configureDrag();
    }
  }

  @override
  void dispose() {
    _hold = null;
    final drag = _drag;
    _drag = null;
    _dragRegion = null;
    if (drag is ScrollDragController) drag.dispose();
    _dragRecognizer.dispose();
    _drainRetired();
    for (final p in _positions.values) {
      _retire(p, dispose: true);
    }
    for (final c in _fallbacks.values) {
      c.dispose();
    }
    super.dispose();
  }

  // ---- Where the table is on screen -----------------------------------------

  /// The global rect of the table on screen (its visible part); null
  /// before its first layout.
  Rect? get tableViewport =>
      switch (tableNodeKey.currentContext?.findRenderObject()) {
        final RenderMzTableNode table => table.globalViewport,
        _ => null,
      };

  /// The global rect of the table's scrolling columns (between the pinned
  /// ones) on screen; null before its first layout.
  Rect? get bodyViewport => mzBodyViewport(
    tableViewport,
    columnPlan,
    rtl: axisDirection == AxisDirection.left,
  );

  // ---- The scrollbar strip and the screen reader's scrolls ------------------

  /// Whether the horizontal scrollbar strip shows under the rows.
  bool get showsScrollbarStrip =>
      (theme.scrollbars?.horizontal ?? mzIsDesktopScrollPlatform(context)) &&
      // Under an MzTableHorizontalScroll only the scroll areas have bars.
      _positions.isNotEmpty;

  /// The horizontal controllers of the regions that currently have positions,
  /// cached alongside [scrollbarStrip] so hosted strips see a stable map
  /// identity across table rebuilds.
  late Map<MzTableScrollRegion, ScrollController> horizontalControllers;

  /// The horizontal scrollbar strip under the rows, with a bar for each region
  /// the table has ([showsScrollbarStrip]).
  ///
  /// Made with the positions and kept while they are, so a table build updates
  /// none of it: the same widget, as a const child, is kept by
  /// `Element.updateChild` (the strip builds again only for what it depends on,
  /// the table's scope).
  late Widget scrollbarStrip;

  /// A screen reader's scroll left or right on the table's node: the body
  /// moves by most of its view.
  void scrollByAction(SemanticsAction action) {
    final p = horizontalPosition;
    if (!p.hasViewportDimension || !p.hasContentDimensions || !p.hasPixels) {
      return;
    }
    final delta = p.viewportDimension * 0.8;
    final forward = switch (action) {
      .scrollLeft => axisDirection == AxisDirection.right,
      .scrollRight => axisDirection == AxisDirection.left,
      _ => null,
    };
    if (forward == null) return;
    p.jumpTo(
      (p.pixels + (forward ? delta : -delta)).clamp(
        p.minScrollExtent,
        p.maxScrollExtent,
      ),
    );
  }
}
