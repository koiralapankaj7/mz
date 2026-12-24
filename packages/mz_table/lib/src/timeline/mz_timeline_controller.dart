/// @docImport 'package:mz_table/src/timeline/mz_timeline.dart';
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/timeline/mz_time_scale.dart';
import 'package:mz_table/src/timeline/mz_timeline_bar.dart';
import 'package:mz_table/src/timeline/mz_timeline_editing.dart';
import 'package:mz_table/src/timeline/mz_timeline_localizations.dart';
import 'package:mz_table/src/timeline/mz_timeline_painter.dart';

/// Where a timeline column is shown: the sideways position of the table
/// (or `MzTableHorizontalScroll`) that shows it, the table's column plan
/// and the column's id in it, the table's text direction, and reduced-motion
/// setting.
///
/// The timeline's header cell attaches it ([MzTimelineController.attachColumn])
/// as a `ScrollPosition` attaches to its `ScrollController`.
@internal
typedef MzTimelineAttachment = ({
  ScrollPosition position,
  MzColumnPlan plan,
  Object columnId,
  bool rtl,
  MzTimelineEditing? editing,
  bool disableAnimations,
});

/// A dependency being drawn from the bar of the row keyed `from` at
/// `fromRow` (from its end when `fromEnd`), whose global rect is `source`, to
/// the global `pointer`.
@internal
typedef MzTimelineLinkDraft = ({
  Object from,
  int fromRow,
  bool fromEnd,
  Rect source,
  Offset pointer,
});

/// Drives a timeline column ([MzTimeline.column]): the dates it spans, how
/// wide a day is ([scale]), and scrolling to dates.
///
/// A timeline needs no controller from the app: an [MzTimeline] above the
/// table makes one when it is given none, as a `TextField` makes its
/// `TextEditingController`. Give one to drive the timeline from code
/// ([scrollToDate], [zoom], [setRange]) or to show its state beside the
/// table:
///
/// ```dart
/// final timeline = MzTimelineController(
///   start: DateTime(2026, 1, 1),
///   end: DateTime(2026, 12, 31),
///   zoom: MzTimeZoom.months,
/// );
///
/// MzTimeline(
///   controller: timeline,
///   child: Builder(
///     builder: (context) => MzTable.builder(
///       controller: timeline,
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
///
/// // Later, from a button:
/// timeline.scrollToToday(duration: const Duration(milliseconds: 300));
/// ```
///
/// The column is as wide as the whole range at the current zoom
/// ([contentWidth]) and scrolls sideways with the table's other unpinned
/// columns. Its header cell attaches the table's sideways position to the
/// controller, as a scroll view's position attaches to its
/// `ScrollController`; until then [scrollToDate] and the other scrolls do
/// nothing. In a table laid out right to left the days still run from
/// left to right inside the column; [visibleExtent], [centerDate],
/// [scrollToDate], [page] and [scrollBy] go by the days, whichever way
/// the table scrolls.
///
/// It is the table's controller too ([MzTableController]: the cursor, the
/// cell ranges, the drafts): one controller per table, as a `TextField`
/// has one `TextEditingController`. When a table already has its own
/// [MzTableController], pass it as `tableController` so the timeline binds
/// to that table controller instead.
///
/// One controller drives one timeline column, in one table at a time.
/// Listeners hear the timeline's own changes: a zoom, a new range, a new
/// [today]. [scroll] tells when the part on screen moves.
class MzTimelineController extends MzTableController implements Listenable {
  /// Creates a controller for the days from [start] to [end] (both
  /// included; the range grows to whole months).
  ///
  /// The app owns the data, so it gives the range; without [start] or
  /// [end] that end of the range is a month around [today] until the app
  /// fits it to its rows ([fit]).
  ///
  /// [initialDate] is the date the timeline opens on, in the middle of the
  /// visible width from the first frame; [today] when null. Like
  /// `ScrollController.initialScrollOffset`, it is an initial value: each
  /// table position the controller is first attached to opens on it, as
  /// the header lays out, unless that position scrolled already.
  ///
  /// [today] is the current date when null. [minDayExtent] and
  /// [maxDayExtent] bound how far [zoomBy] and [setScale] zoom out and in
  /// (pixels per day); [minContentWidth] is the narrowest the column gets,
  /// so a short range still fills the screen.
  ///
  /// When [tableController] is provided, this timeline binds to that
  /// external [MzTableController] instead of acting as the table's own
  /// controller.
  MzTimelineController({
    DateTime? start,
    DateTime? end,
    MzTimeZoom zoom = MzTimeZoom.weeks,
    int weekStart = DateTime.monday,
    Set<int>? workingDays,
    DateTime? today,
    DateTime? initialDate,
    double minContentWidth = 2560,
    double minDayExtent = 0.4,
    double maxDayExtent = 200,
    MzTableController? tableController,
  }) : assert(
         start == null || end == null || mzDayOf(end) >= mzDayOf(start),
         'end must not be before start',
       ),
       assert(minContentWidth >= 0 && minContentWidth.isFinite, 'minWidth'),
       assert(
         minDayExtent > 0 &&
             maxDayExtent >= minDayExtent &&
             maxDayExtent.isFinite,
         'dayExtent bounds',
       ),
       _boundTable = tableController,
       _start = start,
       _end = end,
       _today = mzDayOf(today ?? DateTime.now()),
       _initialDay = initialDate == null ? null : mzDayOf(initialDate),
       _minContentWidth = minContentWidth,
       _minDayExtent = minDayExtent,
       _maxDayExtent = maxDayExtent,
       _scale = _clampScale(
         MzTimeScale.forZoom(
           zoom,
           weekStart: weekStart,
           workingDays: workingDays,
         ),
         minDayExtent,
         maxDayExtent,
       ) {
    final (first, last) = _rangeDays();
    _startDay = first;
    _endDay = last;
  }

  static const _kPresetDayExtents = <(MzTimeZoom, double)>[
    (MzTimeZoom.days, 56.0),
    (MzTimeZoom.weeks, 28.0),
    (MzTimeZoom.months, 10.0),
    (MzTimeZoom.quarters, 3.5),
    (MzTimeZoom.years, 1.2),
  ];

  static MzTimeScale _clampScale(MzTimeScale scale, double min, double max) {
    final clamped = scale.dayExtent.clamp(min, max);
    return clamped == scale.dayExtent
        ? scale
        : scale.copyWith(dayExtent: clamped);
  }

  final MzTableController? _boundTable;

  /// The [MzTableController] that owns the table hosting this timeline:
  /// the bound external controller when supplied, or `this` otherwise.
  @internal
  MzTableController get effectiveTableController => _boundTable ?? this;

  /// Whether this timeline is bound to an external [MzTableController].
  @internal
  bool get isBoundToExternalTable => _boundTable != null;

  /// Most recently resolved ambient [MzTimelineLocalizations] from an
  /// enclosing [MzTimeline] or `MzTimelineHeader`, used by `MzTimeline.column`
  /// when explicit `labels` are omitted.
  @internal
  MzTimelineLocalizations ambientLabels =
      const DefaultMzTimelineLocalizations();

  // ---------------------------------------------------------------------
  // Repaints
  // ---------------------------------------------------------------------

  bool _listeningFonts = false;

  void _ensureSystemFonts() {
    if (_listeningFonts || _changes.disposed) return;
    _listeningFonts = true;
    PaintingBinding.instance.systemFonts.addListener(_onSystemFonts);
  }

  /// Notifies when what the axis shows changes: the range, the zoom,
  /// today, the weekdays (every change listeners hear), and the labels
  /// after the fonts change.
  @internal
  Listenable get axis {
    _ensureSystemFonts();
    return _axis;
  }

  final _MzValue<void> _axis = _MzValue(null);

  /// Notifies when the timeline scrolls sideways (the attached position
  /// moves) or its viewport metrics change.
  ///
  /// For what shows [centerDate] or [visibleExtent]:
  ///
  /// ```dart
  /// ListenableBuilder(
  ///   listenable: Listenable.merge([timeline, timeline.scroll]),
  ///   builder: (context, _) => Text('${timeline.centerDate}'),
  /// )
  /// ```
  Listenable get scroll => _scroll;
  final _MzValue<void> _scroll = _MzValue(null);
  bool _scrollNotifyScheduled = false;

  /// Schedules a coalesced [_scroll] notification after the current frame so
  /// build-phase (`attachColumn`/`detachColumn`) and layout-phase
  /// (`openAttached`) transitions reach `ListenableBuilder`s safely without
  /// triggering `setState` during build or layout.
  void _notifyScrollDeferred() {
    if (_scrollNotifyScheduled || _changes.disposed) return;
    _scrollNotifyScheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _scrollNotifyScheduled = false;
      if (!_changes.disposed) _scroll.notify();
    });
  }

  /// Single repaint listenable forwarded from [_axis], [_scroll], and
  /// `systemFonts` so mounted rows subscribe to one local notifier instead of
  /// mutating global `systemFonts` listener lists on every scroll.
  final _MzValue<void> _repaint = _MzValue(null);

  void _onSystemFonts() {
    _axis.notify();
    _repaint.notify();
  }

  void _onPositionScroll() {
    _scroll.notify();
    _repaint.notify();
  }

  /// Tells [scroll]'s listeners that the attached table's metrics changed
  /// (a new width shows another part of the timeline with no scroll).
  @internal
  void metricsChanged() {
    _scroll.notify();
    _repaint.notify();
  }

  /// Whether [position] is the currently attached horizontal [ScrollPosition].
  @internal
  bool isAttachedPosition(ScrollPosition position) =>
      identical(_attached?.position, position);

  /// Whether [context] is the notification context of the currently attached
  /// horizontal [ScrollPosition].
  @internal
  bool isAttachedNotificationContext(BuildContext context) =>
      identical(_attached?.position.context.notificationContext, context);

  /// What the header and the rows paint from: the axis, the part on
  /// screen, and the fonts (forwarded once on the controller).
  @internal
  Listenable get headerRepaint {
    _ensureSystemFonts();
    return _repaint;
  }

  final _MzValue<void> _changes = _MzValue(null);

  /// Listens to the timeline's own changes (a zoom, a new range, a new
  /// [today]), as a `ChangeNotifier`'s listeners.
  @override
  void addListener(VoidCallback listener) => _changes.addListener(listener);

  @override
  void removeListener(VoidCallback listener) =>
      _changes.removeListener(listener);

  MzTimelinePainter? _painter;

  /// Paints the rows of the timeline's column, shared by the rows on
  /// screen.
  @internal
  MzTimelinePainter get painter => _painter ??= MzTimelinePainter(this);

  // ---------------------------------------------------------------------
  // Settings
  // ---------------------------------------------------------------------

  /// The narrowest the column gets, so a short range at a wide zoom still
  /// fills the screen (the axis runs on past [endDay]).
  double get minContentWidth => _minContentWidth;
  double _minContentWidth;
  set minContentWidth(double value) {
    assert(value >= 0 && value.isFinite, 'minContentWidth');
    if (!value.isFinite || value < 0 || value == _minContentWidth) return;
    final width = contentWidth;
    _minContentWidth = value;
    _changed(0, width);
  }

  /// The narrowest day [zoomBy] and [setScale] zoom out to, in pixels.
  double get minDayExtent => _minDayExtent;
  double _minDayExtent;

  /// The widest day [zoomBy] and [setScale] zoom in to, in pixels.
  double get maxDayExtent => _maxDayExtent;
  double _maxDayExtent;

  /// Sets the bounds of [zoomBy] and [setScale] (pixels per day), clamping
  /// the current [dayExtent] into the new range and notifying listeners.
  void setDayExtentBounds(double min, double max) {
    assert(min > 0 && max >= min && max.isFinite, 'dayExtent bounds');
    if (!min.isFinite || !max.isFinite || min <= 0 || max < min) return;
    if (min == _minDayExtent && max == _maxDayExtent) return;
    _minDayExtent = min;
    _maxDayExtent = max;
    final clamped = _clampScale(_scale, min, max);
    if (clamped != _scale) {
      setScale(clamped);
    } else {
      _changes.notify();
    }
  }

  /// The first day of a week ([DateTime.monday] by default).
  int get weekStart => _scale.weekStart;

  /// The days not shaded ([MzTimeScale.mondayToFriday] by default).
  Set<int> get workingDays => _scale.workingDays;

  /// Sets the first day of a week and the working days.
  void setWeek({int? weekStart, Set<int>? workingDays}) {
    final next = _scale.copyWith(
      weekStart: weekStart,
      workingDays: workingDays,
    );
    if (next == _scale) return;
    _scale = next;
    _changed(0, contentWidth);
  }

  // ---------------------------------------------------------------------
  // The range
  // ---------------------------------------------------------------------

  DateTime? _start;
  DateTime? _end;

  // The days [fit] found, or null before the app fitted the range.
  int? _fitFirst;
  int? _fitLast;

  late int _startDay;
  late int _endDay;

  /// The first day of the axis (a day number, see [mzDayOf]).
  int get startDay => _startDay;

  /// The day after the range's last day.
  int get endDay => _endDay;

  /// The range's first date as given ([setRange]); null for one that
  /// fits [fit]'s bars and [today].
  DateTime? get start => _start;

  /// The range's last date as given; null for one that fits.
  DateTime? get end => _end;

  /// Sets the range to the days from [start] to [end] (both included,
  /// grown to whole months), keeping the dates on screen where they are.
  /// A null end takes the days [fit] found, or a month around [today].
  void setRange(DateTime? start, DateTime? end) {
    assert(
      start == null || end == null || mzDayOf(end) >= mzDayOf(start),
      'end must not be before start',
    );
    final sameStart =
        (start == null) == (_start == null) &&
        (start == null || mzDayOf(start) == mzDayOf(_start!));
    final sameEnd =
        (end == null) == (_end == null) &&
        (end == null || mzDayOf(end) == mzDayOf(_end!));
    if (sameStart && sameEnd) return;
    _start = start;
    _end = end;
    final width = contentWidth;
    _changed(_axisShift(), width);
  }

  /// Fits the ends of the range not given ([start] or [end] null) to the
  /// bars of rows 0 to [rowCount] - 1 ([barOf]), their planned dates and
  /// [lanes] included, with a month to spare; keeps the dates on screen.
  ///
  /// Reads every row: call it as a user action (a "fit" button, new data),
  /// never as the app builds.
  void fit(
    int rowCount,
    MzTimelineBar? Function(int row) barOf, {
    List<MzTimelineLane> lanes = const [],
  }) {
    int? first;
    int? last;
    void take(int from, int to) {
      final lo = math.min(from, to);
      final hi = math.max(from, to);
      first = first == null ? lo : math.min(first!, lo);
      last = last == null ? hi : math.max(last!, hi);
    }

    for (var row = 0; row < rowCount; row++) {
      final bar = barOf(row);
      if (bar == null) continue;
      take(mzDayOf(bar.start), mzDayOf(bar.end));
      if (bar.baselineStart case final s?) take(mzDayOf(s), mzDayOf(s));
      if (bar.baselineEnd case final e?) take(mzDayOf(e), mzDayOf(e));
    }
    for (final lane in lanes) {
      for (final span in lane.spans) {
        take(mzDayOf(span.start), mzDayOf(span.end));
      }
    }
    if (first == _fitFirst && last == _fitLast) return;
    _fitFirst = first;
    _fitLast = last;
    if (_start == null || _end == null) {
      final width = contentWidth;
      _changed(_axisShift(), width);
    }
  }

  /// The axis's first day and the day after its last.
  (int, int) _rangeDays() {
    const m = MzTimeUnit.month;
    final first = _start != null
        ? m.startOf(mzDayOf(_start!))
        : m.startOf(m.startOf(math.min(_fitFirst ?? _today, _today)) - 1);
    final last = _end != null
        ? m.nextStart(m.startOf(mzDayOf(_end!)))
        : m.nextStart(
            m.nextStart(m.startOf(math.max(_fitLast ?? _today, _today))),
          );
    return (first, last <= first ? m.nextStart(first) : last);
  }

  int _today;

  /// Today's date (its calendar day); the timeline marks it.
  DateTime get today => mzDateOfDay(_today);
  set today(DateTime date) {
    final day = mzDayOf(date);
    if (day == _today) return;
    _today = day;
    final width = contentWidth;
    _changed(_axisShift(), width);
  }

  /// Today's day number ([mzDayOf] of [today]).
  int get todayDay => _today;

  /// The range moves to [_rangeDays]; returns how far the dates on screen
  /// moved, for [_changed] to keep them in place.
  double _axisShift() {
    final (first, last) = _rangeDays();
    final width = contentWidth;
    var shift = (_startDay - first) * _scale.dayExtent;
    _startDay = first;
    _endDay = last;
    // Right to left the scroll runs from the column's end: what the end
    // gained keeps the dates in place, less what the start gained.
    if (_rtl) shift = contentWidth - width - shift;
    return shift;
  }

  /// Generation stamped whenever [_changed] updates width/scroll, used by
  /// [MzTimeline] to deduplicate the immediate post-zoom metrics repaint.
  double _lastReportedViewport = double.nan;
  double _lastReportedMax = double.nan;

  /// Notifies [scroll] when the attached position's metrics changed outside
  /// a controller-driven scale/range change.
  @internal
  void handleScrollMetrics(ScrollMetrics metrics) {
    final p = _attached?.position;
    if (p == null) return;
    if (metrics.viewportDimension == _lastReportedViewport &&
        metrics.maxScrollExtent == _lastReportedMax) {
      return;
    }
    _lastReportedViewport = metrics.viewportDimension;
    _lastReportedMax = metrics.maxScrollExtent;
    metricsChanged();
  }

  /// A change: what paints hears of it, the listeners (the [MzTimeline]
  /// scope among them, which builds the table again with the column at
  /// the new width) too, and the sideways offset moves by [shift] so the
  /// dates on screen stay, kept in the range of the column at its new
  /// width (it was [width] wide), as the 1.x table's clamped at once.
  ///
  /// The offset is corrected rather than jumped: the column's new width
  /// reaches the position as the table lays out this frame, and a jump
  /// now would be held to the old range.
  void _changed(double shift, double width) {
    if (_changes.disposed) return;
    _axis.notify();
    _changes.notify();
    final p = _attached?.position;
    if (p != null && p.hasPixels && shift.isFinite) {
      var target = p.pixels + shift;
      if (p.hasContentDimensions) {
        final min = p.minScrollExtent;
        final nextMax = math.max(min, p.maxScrollExtent + contentWidth - width);
        target = target.clamp(min, nextMax);
        _lastReportedMax = nextMax;
        if (p.hasViewportDimension) {
          _lastReportedViewport = p.viewportDimension;
        }
      }
      if (target.isFinite && target != p.pixels) {
        p.correctBy(target - p.pixels);
        _scroll.notify();
      }
    }
    _repaint.notify();
  }

  // ---------------------------------------------------------------------
  // The scale
  // ---------------------------------------------------------------------

  MzTimeScale _scale;

  /// How the axis lays out time: the day width and the header's units.
  MzTimeScale get scale => _scale;

  /// The zoom level whose units the header shows (after [zoomBy], the
  /// level nearest its day width), or null for a custom [scale].
  MzTimeZoom? get zoom => _scale.zoom;

  /// Switches to [zoom]'s preset scale (its day width too, after
  /// [zoomBy]), keeping the date at the middle of the screen in the
  /// middle.
  set zoom(MzTimeZoom zoom) => setScale(
    MzTimeScale.forZoom(
      zoom,
      weekStart: _scale.weekStart,
      workingDays: _scale.workingDays,
    ),
  );

  /// Width of one day in pixels.
  double get dayExtent => _scale.dayExtent;

  /// How many rows of units the header shows room for: the most any zoom
  /// level has (three, for [MzTimeZoom.weeks]), or more for a custom
  /// [scale], so zooming does not move the rows.
  @internal
  int get headerTiers => math.max(3, _scale.tiers.length);

  /// Changes the scale. The day at [anchor] (a fraction of the visible
  /// width, the middle by default) stays where it is on screen.
  void setScale(MzTimeScale scale, {double anchor = 0.5}) {
    assert(anchor.isFinite && anchor >= 0 && anchor <= 1, 'anchor');
    final safeAnchor = anchor.isFinite ? anchor.clamp(0.0, 1.0) : 0.5;
    final effective = _clampScale(scale, _minDayExtent, _maxDayExtent);
    if (effective == _scale) return;
    final day = _visibleDayAt(safeAnchor);
    final from = _attached?.position;
    final width = contentWidth;
    _scale = effective;
    var shift = 0.0;
    if (day != null && from != null && from.hasPixels) {
      final target = _offsetFor(xOfDay(day), safeAnchor);
      if (target != null) shift = target - from.pixels;
    }
    _changed(shift, width);
  }

  /// Zooms by [factor] (more than 1 zooms in) around [anchor], keeping
  /// the header units of the closest zoom level, which [zoom] then says.
  /// The day width stays within [minDayExtent]..[maxDayExtent].
  void zoomBy(double factor, {double anchor = 0.5}) {
    assert(factor > 0 && factor.isFinite, 'factor');
    assert(anchor.isFinite && anchor >= 0 && anchor <= 1, 'anchor');
    if (!factor.isFinite || factor <= 0) return;
    final safeAnchor = anchor.isFinite ? anchor.clamp(0.0, 1.0) : 0.5;
    final extent = (_scale.dayExtent * factor).clamp(
      _minDayExtent,
      _maxDayExtent,
    );
    // The level nearest on a log scale (twice as wide is as far as half).
    var preset = _kPresetDayExtents[0].$1;
    var best = math.log(_kPresetDayExtents[0].$2 / extent).abs();
    for (var i = 1; i < _kPresetDayExtents.length; i++) {
      final (candidate, width) = _kPresetDayExtents[i];
      final dist = math.log(width / extent).abs();
      if (dist < best) {
        best = dist;
        preset = candidate;
      }
    }
    setScale(
      MzTimeScale.forZoom(
        preset,
        dayExtent: extent,
        weekStart: _scale.weekStart,
        workingDays: _scale.workingDays,
      ),
      anchor: safeAnchor,
    );
  }

  /// The column's width: the range at the current zoom, at least
  /// [minContentWidth].
  double get contentWidth {
    final width = (_endDay - _startDay) * _scale.dayExtent;
    return width < _minContentWidth ? _minContentWidth : width;
  }

  /// The day shown at the column's right edge.
  int get lastAxisDay => _startDay + (contentWidth / _scale.dayExtent).ceil();

  /// The x of the start of [day] (fractions allowed) inside the column.
  double xOfDay(num day) => (day - _startDay) * _scale.dayExtent;

  /// The day (with a fraction) at [x] inside the column.
  double dayAtX(double x) => _startDay + x / _scale.dayExtent;

  /// The x of [date]'s day inside the column.
  double xOfDate(DateTime date) => xOfDay(mzDayOf(date));

  /// The date of the day at [x] inside the column.
  DateTime dateAtX(double x) => mzDateOfDay(dayAtX(x).floor());

  // ---------------------------------------------------------------------
  // The table
  // ---------------------------------------------------------------------

  MzTimelineAttachment? _attached;

  final int? _initialDay;

  /// The date a newly attached position opens on: the constructor's
  /// initial date, or [today].
  DateTime get initialDate => mzDateOfDay(_initialDay ?? _today);

  /// The attached position still to open on [initialDate] (as a
  /// ScrollController's initial offset applies to each new position): set
  /// as a new position attaches, applied as the header lays out.
  ScrollPosition? _opening;

  /// Whether a table shows the timeline column: its header is attached
  /// ([hasClients] tells whether a table shows this controller).
  bool get hasColumn => _attached != null;

  /// Called by the timeline's header cell as it builds in a table: the
  /// timeline follows [attachment]'s position, plan and direction, as a
  /// `ScrollController` follows the positions attached to it. A new
  /// attachment replaces the one before.
  @internal
  void attachColumn(MzTimelineAttachment attachment) {
    if (_changes.disposed) return;
    final old = _attached;
    if (old == attachment) return;
    assert(
      old == null || identical(old.position, attachment.position),
      'One MzTimelineController drives one timeline column at a time '
      '(already attached to another table position).',
    );
    final p = attachment.position;
    if (!identical(old?.position, p)) {
      old?.position.removeListener(_onPositionScroll);
      p.addListener(_onPositionScroll);
      _opening = p;
      _lastReportedViewport = double.nan;
      _lastReportedMax = double.nan;
    }
    final visible = old?.rtl != attachment.rtl && identical(old?.position, p)
        ? visibleExtent
        : null;
    _attached = attachment;
    if (visible != null &&
        visible.end > 0 &&
        visible.start < contentWidth &&
        p.hasContentDimensions) {
      if (_offsetFor(visible.start, 0) case final target?) {
        p.correctPixels(_clamp(p, target));
      }
    }
    _notifyScrollDeferred();
  }

  /// Called by the header cell that attached [position] when it goes
  /// away.
  @internal
  void detachColumn(ScrollPosition position) {
    if (!identical(_attached?.position, position)) return;
    position.removeListener(_onPositionScroll);
    _attached = null;
    if (identical(_opening, position)) _opening = null;
    _lastReportedViewport = double.nan;
    _lastReportedMax = double.nan;
    _repaint.notify();
    _notifyScrollDeferred();
  }

  /// Called by the timeline header as it lays out, after the table gave
  /// its sideways position its dimensions: a newly attached position that
  /// has not scrolled opens on [initialDate], in this frame (the rows
  /// read the offset as they lay out and paint after the header).
  @internal
  void openAttached() {
    final p = _opening;
    if (p == null ||
        !identical(p, _attached?.position) ||
        !p.hasContentDimensions ||
        !p.hasViewportDimension) {
      return;
    }
    _opening = null;
    if (p.pixels != p.minScrollExtent) return;
    final target = _offsetFor(
      xOfDay(_initialDay ?? _today) + _scale.dayExtent / 2,
      0.5,
    );
    if (target != null) {
      final clamped = _clamp(p, target);
      if (clamped != p.pixels) {
        p.correctPixels(clamped);
        _notifyScrollDeferred();
      }
    }
  }

  bool get _rtl => _attached?.rtl ?? false;

  bool get _disableAnimations =>
      _attached?.disableAnimations ??
      WidgetsBinding
          .instance
          .platformDispatcher
          .accessibilityFeatures
          .disableAnimations;

  /// The table's column solution at its width, or null while no table is
  /// attached or laid out.
  MzColumnSolution? get _solution => switch (_attached) {
    final a? when a.position.hasViewportDimension => a.plan.solve(
      a.position.viewportDimension,
    ),
    _ => null,
  };

  /// The part of the column on screen, in the column's x, or null before
  /// a table lays the column out in its scrolling part.
  ({double start, double end})? get visibleExtent {
    final attached = _attached;
    if (attached == null) return null;
    final position = attached.position;
    if (!position.hasPixels || !position.hasViewportDimension) return null;
    final solution = attached.plan.solve(position.viewportDimension);
    final origin = solution.bodyStartOf(attached.columnId);
    if (origin == null) return null;
    final viewport =
        solution.viewportWidth -
        solution.leadingPinnedWidth -
        solution.trailingPinnedWidth;
    // Right to left the table scrolls from the column's end, while the
    // days still run left to right inside it.
    final start = attached.rtl
        ? origin + contentWidth - position.pixels - viewport
        : position.pixels - origin;
    return (start: start, end: start + viewport);
  }

  /// The table's sideways offset that shows the column's [x] at
  /// [fraction] of the visible part from its left edge; null before a
  /// table lays the column out.
  double? _offsetFor(double x, double fraction) {
    final attached = _attached;
    if (attached == null || !attached.position.hasViewportDimension) {
      return null;
    }
    final solution = attached.plan.solve(attached.position.viewportDimension);
    final origin = solution.bodyStartOf(attached.columnId);
    if (origin == null) return null;
    final viewport =
        solution.viewportWidth -
        solution.leadingPinnedWidth -
        solution.trailingPinnedWidth;
    return attached.rtl
        ? origin + contentWidth - x - (1 - fraction) * viewport
        : origin + x - fraction * viewport;
  }

  /// The x in the table where the scrolling part starts on the left: past
  /// the leading pinned columns, or right to left the trailing ones; 0
  /// before a table lays out.
  @internal
  double get bodyStart => switch (_solution) {
    final s? => _rtl ? s.trailingPinnedWidth : s.leadingPinnedWidth,
    null => 0,
  };

  /// The x in the table where the scrolling part ends on the right.
  @internal
  double get bodyEnd => switch (_solution) {
    final s? =>
      s.viewportWidth - (_rtl ? s.leadingPinnedWidth : s.trailingPinnedWidth),
    null => 0,
  };

  /// Whether the timeline can scroll further toward later days
  /// ([forward]) or earlier ones.
  @internal
  bool canScroll({required bool forward}) {
    final position = _attached?.position;
    if (position == null || !position.hasContentDimensions) return false;
    return forward != _rtl
        ? position.pixels < position.maxScrollExtent
        : position.pixels > position.minScrollExtent;
  }

  double? _visibleDayAt(double fraction) => switch (visibleExtent) {
    final v? => dayAtX(
      (v.start + (v.end - v.start) * fraction).clamp(0, contentWidth),
    ),
    null => null,
  };

  /// The day at the middle of the screen; before a table lays the
  /// timeline out, the date it opens on ([initialDate]), so what shows it
  /// beside the table is right from the first frame. Null while the table
  /// shows no part of the timeline (it is hidden or pinned). [scroll]
  /// tells when it may have changed.
  DateTime? get centerDate {
    if (_visibleDayAt(0.5) case final day?) return mzDateOfDay(day.floor());
    if (_attached?.position.hasViewportDimension ?? false) return null;
    return initialDate;
  }

  /// Scrolls so [day] is at [alignment] of the visible width (0 the left
  /// edge, 0.5 the middle). Animates along [curve] when [duration] is
  /// given, positive, and reduced motion is not active; jumps otherwise.
  /// Does nothing before a table lays the column out.
  Future<void> scrollToDay(
    num day, {
    double alignment = 0.5,
    Duration? duration,
    Curve curve = Curves.easeOutCubic,
  }) {
    assert(day.isFinite, 'day must be finite, got $day');
    assert(alignment.isFinite, 'alignment must be finite, got $alignment');
    assert(
      duration == null || duration >= Duration.zero,
      'duration must not be negative, got $duration',
    );
    if (!day.isFinite || !alignment.isFinite) return Future.value();
    final target = _offsetFor(xOfDay(day) + _scale.dayExtent / 2, alignment);
    return target == null ? Future.value() : _scrollTo(target, duration, curve);
  }

  /// Scrolls so [date] is at [alignment] of the visible width; see
  /// [scrollToDay].
  Future<void> scrollToDate(
    DateTime date, {
    double alignment = 0.5,
    Duration? duration,
    Curve curve = Curves.easeOutCubic,
  }) => scrollToDay(
    mzDayOf(date),
    alignment: alignment,
    duration: duration,
    curve: curve,
  );

  /// Scrolls today to the middle; see [scrollToDay].
  Future<void> scrollToToday({
    Duration? duration,
    Curve curve = Curves.easeOutCubic,
  }) => scrollToDay(_today, duration: duration, curve: curve);

  /// Scrolls by [pages] visible widths (negative goes back). Animates
  /// along [curve] when [duration] is given, positive, and reduced motion is
  /// not active; jumps otherwise.
  Future<void> page(
    int pages, {
    Duration? duration = const Duration(milliseconds: 250),
    Curve curve = Curves.easeOut,
  }) {
    assert(
      duration == null || duration >= Duration.zero,
      'duration must not be negative, got $duration',
    );
    final attached = _attached;
    if (attached == null || !attached.position.hasViewportDimension) {
      return Future.value();
    }
    final solution = attached.plan.solve(attached.position.viewportDimension);
    final w =
        solution.viewportWidth -
        solution.leadingPinnedWidth -
        solution.trailingPinnedWidth;
    if (w <= 0) return Future.value();
    return _scrollTo(
      attached.position.pixels +
          (attached.rtl ? -pages * w * 0.8 : pages * w * 0.8),
      duration,
      curve,
    );
  }

  Future<void> _scrollTo(double offset, Duration? duration, Curve curve) {
    final p = _attached?.position;
    if (p == null || !p.hasContentDimensions) return Future.value();
    final target = _clamp(p, offset);
    if (duration != null && duration > Duration.zero && !_disableAnimations) {
      return p.animateTo(target, duration: duration, curve: curve);
    }
    p.jumpTo(target);
    return Future.value();
  }

  /// Scrolls by [pixels] at once (negative goes back), kept in range.
  /// Returns how far it actually moved.
  double scrollBy(double pixels) {
    if (!pixels.isFinite) return 0;
    final p = _attached?.position;
    if (p == null || !p.hasContentDimensions) return 0;
    final from = p.pixels;
    final target = _clamp(p, _rtl ? from - pixels : from + pixels);
    if (target == from) return 0;
    p.jumpTo(target);
    return _rtl ? from - target : target - from;
  }

  /// The fraction of the visible width at [x] from the left edge of the
  /// table (for [zoomBy]'s anchor), or null when [x] is not over the
  /// timeline's visible part.
  double? anchorAtTableX(double x) {
    if (!x.isFinite) return null;
    final attached = _attached;
    if (attached == null || !attached.position.hasViewportDimension) {
      return null;
    }
    final s = attached.plan.solve(attached.position.viewportDimension);
    final w = s.viewportWidth - s.leadingPinnedWidth - s.trailingPinnedWidth;
    if (w <= 0) return null;
    final start = attached.rtl ? s.trailingPinnedWidth : s.leadingPinnedWidth;
    final f = (x - start) / w;
    return f >= 0 && f <= 1 ? f : null;
  }

  /// Converts [globalPosition] into the table's coordinate space and returns
  /// its anchor fraction (0..1) inside the timeline's visible part, or null
  /// when the point is outside it or no table is laid out.
  @internal
  double? anchorAtGlobalPosition(Offset globalPosition) {
    final attached = _attached;
    if (attached == null) return null;
    final box = attached.position.context.storageContext.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    final local = box.globalToLocal(globalPosition);
    return anchorAtTableX(local.dx);
  }

  static double _clamp(ScrollPosition position, double offset) =>
      !offset.isFinite
      ? position.pixels
      : offset.clamp(
          position.minScrollExtent,
          math.max(position.minScrollExtent, position.maxScrollExtent),
        );

  // ---------------------------------------------------------------------
  // Screen state of the column's edits
  // ---------------------------------------------------------------------

  /// The dependency being drawn from a bar's dot, which the lines follow.
  @internal
  final ValueNotifier<MzTimelineLinkDraft?> linkDraft = _MzValue(null);

  /// The bar being dragged, by its row's key, and the days it shows, which
  /// the lines follow.
  @internal
  final ValueNotifier<({Object key, int start, int end})?> barDraft = _MzValue(
    null,
  );

  /// The cell a keyboard link (Alt+L or a screen reader's action) was
  /// started on, to finish on another row, with its bar's label: screen
  /// state of the rows, as the table's edit draft is, which goes as its
  /// row leaves the rows ([didChangeRows]; no app reads it).
  @internal
  final MzLinkFrom linkFrom = _MzValue(null);

  /// Reconciles timeline row-keyed transient state when rows change.
  @internal
  void notifyRowsChanged(bool Function(MzTableVicinity cell) rowGone) {
    if (linkFrom.value case (:final cell, label: _) when rowGone(cell)) {
      linkFrom.value = null;
    }
  }

  @override
  void rekeyRows(Object Function(Object key) newKeyOf) {
    super.rekeyRows(newKeyOf);
    if (linkFrom.value case (:final cell, :final label)) {
      final from = cell.rekeyed((key) => key == null ? null : newKeyOf(key));
      linkFrom.value = (cell: from, label: label);
    }
    if (barDraft.value case (:final key, :final start, :final end)) {
      barDraft.value = (key: newKeyOf(key), start: start, end: end);
    }
    if (linkDraft.value case final draft?) {
      linkDraft.value = (
        from: newKeyOf(draft.from),
        fromRow: draft.fromRow,
        fromEnd: draft.fromEnd,
        source: draft.source,
        pointer: draft.pointer,
      );
    }
  }

  @override
  void didChangeRows(bool Function(MzTableVicinity cell) rowGone) {
    super.didChangeRows(rowGone);
    notifyRowsChanged(rowGone);
  }

  /// The plan and the id of the column the attached header is in, or null
  /// while none is attached.
  @internal
  ({MzColumnPlan plan, Object columnId, MzTimelineEditing? editing})?
  get attachedColumn => switch (_attached) {
    final a? => (plan: a.plan, columnId: a.columnId, editing: a.editing),
    null => null,
  };

  @override
  void dispose() {
    if (_changes.disposed) return;
    if (_listeningFonts) {
      _listeningFonts = false;
      PaintingBinding.instance.systemFonts.removeListener(_onSystemFonts);
    }
    _painter?.dispose();
    _painter = null;
    _opening = null;
    linkDraft.dispose();
    barDraft.dispose();
    linkFrom.dispose();
    _attached?.position.removeListener(_onPositionScroll);
    _attached = null;
    _axis.dispose();
    _scroll.dispose();
    _repaint.dispose();
    _changes.dispose();
    super.dispose();
  }
}

final class _MzValue<T> extends ValueNotifier<T> {
  _MzValue(super._value);
  bool disposed = false;

  void notify() {
    if (!disposed) notifyListeners();
  }

  @override
  set value(T v) {
    if (!disposed) super.value = v;
  }

  @override
  void removeListener(VoidCallback listener) {
    if (!disposed) super.removeListener(listener);
  }

  @override
  void dispose() {
    if (disposed) return;
    disposed = true;
    super.dispose();
  }
}
