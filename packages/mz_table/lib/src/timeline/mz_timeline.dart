// The timeline column: rows paint their bar over the day grid, and the
// header paints the time units (months, weeks, days ...) and the lanes.
// Everything is painted (no widget per bar or per header label), and only
// the part on screen is drawn, so a column many screens wide costs no more
// than one screen.

import 'dart:async' show unawaited;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_slivers/mz_slivers.dart'
    show MzSemanticsAnnotation, MzSemanticsResolver;
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/timeline/mz_time_scale.dart';
import 'package:mz_table/src/timeline/mz_timeline_bar.dart';
import 'package:mz_table/src/timeline/mz_timeline_cell.dart';
import 'package:mz_table/src/timeline/mz_timeline_controller.dart';
import 'package:mz_table/src/timeline/mz_timeline_editing.dart';
import 'package:mz_table/src/timeline/mz_timeline_header.dart';
import 'package:mz_table/src/timeline/mz_timeline_localizations.dart';
import 'package:mz_table/src/timeline/mz_timeline_semantics.dart';
import 'package:mz_table/src/timeline/mz_timeline_theme.dart';

/// The timeline around a table: the [MzTimelineController] its timeline
/// column ([MzTimeline.column]) shows, for the widgets below. The table
/// shows it as its controller too (one controller per table).
///
/// Give a [controller] to drive the timeline from code, and the table the
/// same one. Without one the widget's State makes one (from [start],
/// [end], [initialZoom] and [today]) and disposes it, as a
/// `DefaultTabController` its `TabController`: the table below given none
/// that shows the column [columnId] shows it as its own (rule A2), any
/// other table keeps its own. The widgets
/// below read it with [MzTimeline.of]; they build again when the timeline
/// changes what a table lays out by: the column's width (a zoom, a new
/// range) or the header's rows of units:
///
/// ```dart
/// MzTimeline(
///   start: DateTime(2026, 1, 1),
///   end: DateTime(2026, 12, 31),
///   child: Builder(
///     builder: (context) => MzTable.builder(
///       rowCount: issues.length,
///       rowKey: (i) => issues[i].key,
///       columns: [
///         MzColumn(id: 'key', text: (i) => issues[i].key),
///         MzTimeline.column(
///           controller: MzTimeline.of(context),
///           barOf: (i) => MzTimelineBar(
///             start: issues[i].start,
///             end: issues[i].end,
///           ),
///         ),
///       ],
///     ),
///   ),
/// );
/// ```
class MzTimeline extends StatefulWidget {
  /// The timeline of [controller] (or of one the widget makes) for
  /// [child].
  const MzTimeline({
    required this.child,
    super.key,
    this.controller,
    this._columnId = MzTimeline.columnId,
    this.start,
    this.end,
    this.initialZoom = MzTimeZoom.weeks,
    this.today,
    this.initialDate,
    this.weekStart = DateTime.monday,
    this.workingDays,
    this.semantics,
    this.semanticsId,
  }) : assert(
         controller == null ||
             (start == null &&
                 end == null &&
                 today == null &&
                 initialDate == null &&
                 weekStart == DateTime.monday &&
                 workingDays == null),
         'MzTimeline: start, end, today, initialDate, weekStart and '
         'workingDays make its own controller; give them to the '
         'MzTimelineController instead',
       );

  /// The default id of a timeline column.
  static const Object columnId = 'mz-timeline';

  /// The height of each row of units or lanes in the timeline's header,
  /// before the text scale.
  static const double headerRowExtent = 24;

  /// The timeline; null for one the widget makes.
  final MzTimelineController? controller;

  /// The column id matched by `MzDefaultTableController` when this widget
  /// owns its controller; defaults to [MzTimeline.columnId].
  final Object _columnId;

  /// The range of the controller the widget makes (both included; see
  /// [MzTimelineController.new]); a new one sets its range.
  final DateTime? start;

  /// See [start].
  final DateTime? end;

  /// The zoom the controller the widget makes opens at.
  final MzTimeZoom initialZoom;

  /// The date the controller the widget makes marks (the current date
  /// when null); a new one sets it.
  final DateTime? today;

  /// The date the controller the widget makes opens on
  /// ([MzTimelineController.new]'s `initialDate`).
  final DateTime? initialDate;

  /// The first day of a week of the controller the widget makes; a new
  /// one sets it ([MzTimelineController.setWeek]).
  final int weekStart;

  /// The days the controller the widget makes does not shade
  /// ([MzTimeScale.mondayToFriday] when null); a new one sets them.
  final Set<int>? workingDays;

  /// Optional lazy semantics resolver layered over any enclosing
  /// [MzTimelineSemantics] for this timeline and its descendant header,
  /// cells, links, and overlays.
  final MzTimelineSemanticsResolver? semantics;

  /// Optional semantic scope identifier forwarded to
  /// [MzTimelineSemanticTarget.scopeId] for this timeline.
  final String? semanticsId;

  /// The widgets that show the timeline.
  final Widget child;

  /// The timeline around [context], or null outside an [MzTimeline].
  /// [context] builds again when the timeline changes what a table lays
  /// out by: the column's width (a zoom, a new range) or the header's
  /// rows of units.
  static MzTimelineController? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<_MzTimelineScope>()
      ?.controller;

  /// The timeline around [context] without subscribing to width/tier zoom
  /// changes (rebuilds only if the controller instance itself changes).
  @internal
  static MzTimelineController? maybeControllerOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<_MzTimelineControllerScope>()
          ?.controller;

  /// The timeline around [context]; see [maybeOf].
  static MzTimelineController of(BuildContext context) {
    final controller = maybeOf(context);
    assert(controller != null, 'No MzTimeline above this context.');
    return controller!;
  }

  /// A timeline column of [controller]: one wide column whose rows show
  /// row `i`'s [barOf] bar (null for none) over a day grid, under a
  /// header of calendar units and [lanes].
  ///
  /// The column declares the header height its units and [lanes] need
  /// ([headerRowExtent] each, `MzColumn.headerExtent`): the table's header
  /// grows to it, scaled with the text, with no setting of the app's.
  ///
  /// The column is [MzTimelineController.contentWidth] wide: build it
  /// again when the timeline changes (under an [MzTimeline], [of] builds
  /// the caller again). Its header cell attaches the table's sideways
  /// position to [controller], so [MzTimelineController.scrollToDate] and
  /// the others scroll the table.
  ///
  /// Each row on screen is one painted cell (a `cellBuilder` of a leaf
  /// render object): the bar, the day grid and today's line, only the
  /// part on screen. The rows and the header take the
  /// [MzTimelineThemeData] in scope merged with [style], and the words of
  /// [labels] (the [MzTimelineLocalizations] in scope when null).
  ///
  /// [title] null uses the localized [MzTimelineLocalizations.columnTitle]
  /// (inherited from the enclosing [MzTimeline]'s ambient
  /// [MzTimelineLocalizations] when [labels] is null, or
  /// [DefaultMzTimelineLocalizations] when used standalone) in the header,
  /// column menus and exports. Screen readers hear each row's bar label and
  /// dates lazily when semantics are active; copies and exports read the dates
  /// as text, formatted with [labels] or the enclosing [MzTimeline]'s ambient
  /// [MzTimelineLocalizations] (falling back to
  /// [DefaultMzTimelineLocalizations]).
  ///
  /// The column cannot be pinned ([pin] must be [MzColumnPin.none]),
  /// resized, sorted or reordered by default ([actions] empty).
  ///
  /// Its table shows [controller] too (asserted); a table of another
  /// controller draws the bars, but its keys do not edit them.
  static MzColumn column({
    required MzTimelineController controller,
    required MzTimelineBar? Function(int row) barOf,
    Object id = columnId,
    String? title,
    MzTimelineThemeData? style,
    MzTimelineLocalizations? labels,
    List<MzTimelineLane> lanes = const [],
    Set<MzColumnAction> actions = const {},
    MzColumnPin pin = MzColumnPin.none,
    bool hidden = false,
    bool minimized = false,
    MzTimelineEditing? editing,
    MzTimelineSemanticsResolver? semantics,
    String? semanticsId,
  }) {
    assert(
      pin == MzColumnPin.none,
      'MzTimeline.column cannot be pinned; timeline columns must stay in '
      'the table body so visibleExtent, scrolling and wheel zoom work.',
    );
    final words = labels ?? controller.ambientLabels;
    final edits = editing == null
        ? null
        : MzTimelineEdits(controller, editing, barOf);
    // Fixed widget-tree shape: always wrap in MzTimelineSemantics (forwarding
    // any enclosing resolver/scope, or using .empty when neither ancestor nor
    // column supplies one) so toggling `semantics` or `semanticsId` never
    // unmounts cell or header state and never shadows an outer scope.
    Widget wrapSemantics(BuildContext context, Widget child) {
      final parentResolver = MzTimelineSemantics.maybeOf(context);
      final parentScope = MzTimelineSemantics.scopeIdOf(context);
      final merged = MzSemanticsResolver.merge(parentResolver, semantics);
      final effectiveScope = semanticsId ?? parentScope;
      if (merged == null && effectiveScope == null) {
        return MzTimelineSemantics.empty(child: child);
      }
      return MzTimelineSemantics(
        resolver: merged ?? MzSemanticsResolver.disabled,
        scopeId: effectiveScope,
        child: child,
      );
    }

    return MzColumn(
      id: id,
      title: title ?? words.columnTitle,
      // The timeline's axis at its zoom: a zoom builds the column again.
      width: MzColumnWidth.fixed(controller.contentWidth),
      // The header of units and lanes sizes the table's header.
      headerExtent: headerRowExtent * (controller.headerTiers + lanes.length),
      drivesHeight: false,
      // Its header cell attaches the controller: built from the start,
      // also when the table opens on the columns before it.
      maintainHeaderState: true,
      actions: actions,
      pin: pin,
      hidden: hidden,
      minimized: minimized,
      // The header and the rows fill their cells.
      headerStyle: const MzCellStyle(padding: EdgeInsets.zero),
      value: barOf,
      format: (value) => value is MzTimelineBar ? _dates(words, value) : '',
      cellBuilder: (context, cell) {
        if (edits != null) {
          return wrapSemantics(
            context,
            MzTimelineEditableCell(
              edits: edits,
              cell: cell,
              style: style,
              labels: labels,
            ),
          );
        }
        return wrapSemantics(
          context,
          MzTimelineRowCell(
            controller: controller,
            cell: cell,
            bar: barOf(cell.row),
            style: style,
            labels: labels,
          ),
        );
      },
      headerBuilder: (context) => wrapSemantics(
        context,
        MzTimelineHeader(
          controller: controller,
          columnId: id,
          title: title,
          editing: editing,
          style: style,
          labels: labels,
          lanes: lanes,
        ),
      ),
    );
  }

  static String _dates(MzTimelineLocalizations words, MzTimelineBar bar) =>
      bar.milestone
      ? words.date(bar.start)
      : words.dateRange(bar.start, bar.end);

  @override
  State<MzTimeline> createState() => _MzTimelineState();

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(DiagnosticsProperty('controller', controller, defaultValue: null))
      ..add(
        DiagnosticsProperty<Object>(
          'columnId',
          _columnId,
          defaultValue: MzTimeline.columnId,
        ),
      )
      ..add(DiagnosticsProperty('start', start, defaultValue: null))
      ..add(DiagnosticsProperty('end', end, defaultValue: null))
      ..add(
        EnumProperty(
          'initialZoom',
          initialZoom,
          defaultValue: MzTimeZoom.weeks,
        ),
      )
      ..add(DiagnosticsProperty('today', today, defaultValue: null))
      ..add(DiagnosticsProperty('initialDate', initialDate, defaultValue: null))
      ..add(IntProperty('weekStart', weekStart, defaultValue: DateTime.monday))
      ..add(IterableProperty('workingDays', workingDays, defaultValue: null))
      ..add(
        DiagnosticsProperty<MzTimelineSemanticsResolver>(
          'semantics',
          semantics,
          defaultValue: null,
        ),
      )
      ..add(StringProperty('semanticsId', semanticsId, defaultValue: null));
  }
}

class _MzTimelineState extends State<MzTimeline> {
  MzTimelineController? _owned;
  final List<MzTimelineController> _retiringOwned = [];
  bool _retireScheduled = false;
  bool _syncing = false;

  static const double _kKeyboardZoomStep = 1.15;

  /// Enter on the cursor cell of a navigating table below.
  late final _enter = MzTimelineActivateAction(() => _controller);
  late final _escape = MzTimelineCancelAction(() => _controller);

  MzTimelineController get _controller => widget.controller ?? _owned!;

  /// What the column shows that its table lays out by, at the last
  /// build: its width and the header's rows of units.
  (double, int)? _shape;

  @override
  void initState() {
    super.initState();
    if (widget.controller == null) _owned = _make();
    _controller.addListener(_changed);
  }

  MzTimelineController _make() => MzTimelineController(
    start: widget.start,
    end: widget.end,
    zoom: widget.initialZoom,
    today: widget.today,
    initialDate: widget.initialDate,
    weekStart: widget.weekStart,
    workingDays: widget.workingDays,
  );

  (double, int) _shapeOf(MzTimelineController c) =>
      (c.contentWidth, c.headerTiers);

  /// A change the table lays out by (a zoom, a new range) builds the
  /// widgets that read the timeline again; one that only paints (today,
  /// the weekdays) repaints the rows and the header by itself.
  void _changed() {
    if (_syncing) return;
    if (_shapeOf(_controller) != _shape) setState(() {});
  }

  void _retireOwned(MzTimelineController? controller) {
    if (controller == null) return;
    _retiringOwned.add(controller);
    if (_retireScheduled) return;
    _retireScheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _retireScheduled = false;
      _disposeRetiringOwned();
    });
  }

  void _disposeRetiringOwned() {
    if (_retiringOwned.isEmpty) return;
    for (final c in _retiringOwned) {
      c.dispose();
    }
    _retiringOwned.clear();
  }

  KeyEventResult _handleFallbackZoomKey(
    BuildContext context,
    MzTimelineController controller,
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
    final beforeExtent = controller.dayExtent;
    if (key == LogicalKeyboardKey.equal ||
        key == LogicalKeyboardKey.add ||
        key == LogicalKeyboardKey.numpadAdd) {
      controller.zoomBy(_kKeyboardZoomStep);
    } else if (key == LogicalKeyboardKey.minus ||
        key == LogicalKeyboardKey.numpadSubtract) {
      controller.zoomBy(1 / _kKeyboardZoomStep);
    } else if (key == LogicalKeyboardKey.digit0 ||
        key == LogicalKeyboardKey.numpad0) {
      controller.zoom = MzTimeZoom.weeks;
    } else {
      return KeyEventResult.ignored;
    }
    if (controller.dayExtent != beforeExtent &&
        SemanticsBinding.instance.semanticsEnabled) {
      final view = View.maybeOf(context);
      if (view != null) {
        final labels = MzTimelineLocalizations.of(context);
        final z = controller.zoom;
        if (z != null) {
          final presetWidth = MzTimeScale.forZoom(z).dayExtent;
          final pct = (controller.dayExtent / presetWidth * 100).round();
          final base = labels.zoomName(z);
          final name = pct == 100
              ? base
              : '$base (${labels.formatCount(pct)}%)';
          if (name.isNotEmpty) {
            unawaited(
              SemanticsService.sendAnnouncement(
                view,
                labels.zoomChangedAnnouncement(name),
                Directionality.of(context),
              ),
            );
          }
        }
      }
    }
    return KeyEventResult.handled;
  }

  @override
  void didUpdateWidget(MzTimeline oldWidget) {
    super.didUpdateWidget(oldWidget);
    final old = oldWidget.controller ?? _owned!;
    if (widget.controller != null) {
      if (!identical(old, widget.controller)) {
        old.removeListener(_changed);
        widget.controller!.addListener(_changed);
      }
      // Defer disposing the owned controller until descendants finish
      // detaching from it in this frame.
      final previous = _owned;
      _owned = null;
      _retireOwned(previous);
      return;
    }
    final owned = _owned;
    if (owned == null) {
      old.removeListener(_changed);
      _owned = _make()..addListener(_changed);
      return;
    }
    _syncing = true;
    try {
      if (widget.start != oldWidget.start || widget.end != oldWidget.end) {
        owned.setRange(widget.start, widget.end);
      }
      if (widget.today != oldWidget.today) {
        owned.today = widget.today ?? DateTime.now();
      }
      if (widget.weekStart != oldWidget.weekStart ||
          !setEquals(widget.workingDays, oldWidget.workingDays)) {
        owned.setWeek(
          weekStart: widget.weekStart,
          workingDays: widget.workingDays ?? MzTimeScale.mondayToFriday,
        );
      }
    } finally {
      _syncing = false;
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_changed);
    _owned?.dispose();
    _disposeRetiringOwned();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller
      ..ambientLabels = MzTimelineLocalizations.of(context);
    final shape = _shape = _shapeOf(controller);
    final parentResolver = MzTimelineSemantics.maybeOf(context);
    final parentScope = MzTimelineSemantics.scopeIdOf(context);
    final mergedResolver = MzSemanticsResolver.merge(
      parentResolver,
      widget.semantics,
    );
    final effectiveScope = widget.semanticsId ?? parentScope;
    final hasSemantics =
        (mergedResolver != null && !mergedResolver.isDisabled) ||
        effectiveScope != null;

    // Keep widget-tree shape fixed across toggling `semantics` between
    // null/disabled and active so descendant table state never unmounts.
    Widget content = MzSemanticsAnnotation<MzTimelineSemanticTarget>(
      resolver: mergedResolver,
      target: MzTimelineRootTarget(scopeId: effectiveScope),
      child: MzDefaultTableController(
        controller: _owned,
        columnId: widget._columnId,
        child: widget.child,
      ),
    );

    content = hasSemantics
        ? MzTimelineSemantics(
            resolver: mergedResolver ?? MzSemanticsResolver.disabled,
            scopeId: effectiveScope,
            child: content,
          )
        : MzTimelineSemantics.empty(child: content);

    return _MzTimelineControllerScope(
      controller: controller,
      child: _MzTimelineScope(
        controller: controller,
        width: shape.$1,
        tiers: shape.$2,
        // The edit keys of the cell under a navigating table's cursor,
        // which the table leaves (as a Shortcuts above it hears them), and
        // Enter, which draws a bar there.
        // A table's new width (a window resized) shows another part of the
        // timeline with no scroll: what reads the part on screen hears it
        // (MzTimelineController.scroll), filtered strictly to the attached
        // ScrollPosition and deduplicated against controller-driven zooms.
        child: NotificationListener<ScrollMetricsNotification>(
          onNotification: (notification) {
            if (notification.metrics.axis == Axis.horizontal &&
                controller.isAttachedNotificationContext(
                  notification.context,
                )) {
              controller.handleScrollMetrics(notification.metrics);
            }
            return false;
          },
          child: Actions(
            actions: {MzActivateIntent: _enter, MzCancelIntent: _escape},
            child: Focus(
              canRequestFocus: false,
              skipTraversal: true,
              includeSemantics: false,
              onKeyEvent: (_, event) {
                final cursorResult = switch (primaryFocus?.context) {
                  final focus? => mzTimelineCursorKey(controller, focus, event),
                  null => KeyEventResult.ignored,
                };
                if (cursorResult != KeyEventResult.ignored) return cursorResult;
                return _handleFallbackZoomKey(context, controller, event);
              },
              child: content,
            ),
          ),
        ),
      ),
    );
  }
}

class _MzTimelineControllerScope extends InheritedWidget {
  const _MzTimelineControllerScope({
    required this.controller,
    required super.child,
  });

  final MzTimelineController controller;

  @override
  bool updateShouldNotify(_MzTimelineControllerScope oldWidget) =>
      !identical(controller, oldWidget.controller);
}

class _MzTimelineScope extends InheritedWidget {
  const _MzTimelineScope({
    required this.controller,
    required this.width,
    required this.tiers,
    required super.child,
  });

  final MzTimelineController controller;
  final double width;
  final int tiers;

  @override
  bool updateShouldNotify(_MzTimelineScope oldWidget) =>
      !identical(controller, oldWidget.controller) ||
      width != oldWidget.width ||
      tiers != oldWidget.tiers;
}
