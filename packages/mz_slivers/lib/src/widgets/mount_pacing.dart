/// @docImport 'package:mz_slivers/src/data/mz_sliver_child_delegate.dart';
/// @docImport 'package:mz_slivers/src/reorder/reorderable_item.dart';
/// @docImport 'package:mz_slivers/src/widgets/mz_sliver_element.dart';
/// @docImport 'package:mz_slivers/src/widgets/sliver.dart';
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_slivers/src/debug.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';

/// Spreads the mounting of an [MzSliver]'s rows over frames, for
/// [MzSliver.pacing].
///
/// Without it, a list mounts every row that comes into its cache area in
/// the frame it comes, as a [SliverList] does, and unmounts every row that
/// leaves at once. With it, the list times each row it mounts and admits
/// new rows per frame while their measured time fits a budget; the rest
/// show the [placeholderBuilder]'s stand-ins (or the list's
/// [MzSliver.skeleton], or nothing) and fill in over the next frames,
/// visible rows first:
///
///  * rows in the cache area (off screen) mount within 3 ms per frame (or
///    [mountTimeBudget]);
///  * during a jump the user makes (a scrollbar thumb drag), the visible
///    rows show their placeholders until the scroll settles, and the rows
///    the jump leaves unmount over the next frames;
///  * with [progressiveMounting], rows that appear at once on screen (an
///    expanded section, a layout swap, a filter cleared) are paced too, and
///    rows that leave at once (a collapsed section, a filter) unmount over
///    the next frames;
///  * with [progressiveJumps], so are the rows of a programmatic jump of
///    more than a viewport (`jumpTo`, [MzSliverState.revealIndex]).
///
/// This is the one deliberate exception to the list's rule that everything
/// a frame needs happens in that frame: with pacing, rows show a
/// placeholder for a frame or more by design, and parked rows unmount in
/// later frames. Without a [MzMountPacing] (the default) nothing waits for
/// a later frame. Use it when rows are heavy enough that mounting a
/// screenful at once would drop frames, and match the placeholder to the
/// row (see below).
///
/// Pacing admits mounts by measured time: the list times each row's
/// mount and keeps a running average. On the web the clock is
/// `performance.now()`, which Chrome rounds to 100 µs without
/// cross-origin isolation; the average stays unbiased and, measured in
/// headless Chrome, tracks 20 to 100 µs rows within about 10 µs, far
/// below the 1 to 4 ms budgets. [chunkedMountBudget] admits by count
/// instead, with no clock, but treats light and heavy rows alike.
///
/// A parked row (dropped, waiting to unmount) is offstage: it is not laid
/// out, painted, hit tested or in semantics, focus leaves it, and its
/// tickers are muted (it sits under a disabled [TickerMode]), so its
/// animations stop until it comes back.
///
/// Each row then sits under a [TickerMode] that mutes it while parked, so
/// giving or removing pacing remounts the mounted rows, as changing
/// [MzSliver.addRepaintBoundaries] does. Changing the settings of a
/// pacing that stays keeps them. The list times the rows itself: their
/// mount where it builds them, and their first layout and paint where it
/// lays them out and paints them, with no wrapper per row (the content of
/// a placeholder that fills in, with [mountBudgetIncludesLayout], sits
/// under one render object that times its layout and paint).
///
/// The list's first frame (unless [firstLayoutFrames] spreads it),
/// headers and footers held at an edge, and
/// measured (undeclared-extent) rows always mount at once; a header or
/// footer with a declared extent that scrolls like an item in the view is
/// paced with the visible rows. Match the placeholder to
/// the row's footprint and colors so filling in reads as loading rather
/// than flicker. Widget tests that expect paced rows after a single `pump`
/// may need `pumpAndSettle`.
@immutable
class MzMountPacing with Diagnosticable {
  /// Creates mount pacing settings.
  const MzMountPacing({
    this.chunkedMountBudget,
    this.mountTimeBudget,
    this.progressiveMounting = false,
    this.progressiveJumps = false,
    this.mountBudgetIncludesLayout = false,
    this.placeholderBuilder,
    this.firstLayoutFrames,
  }) : assert(
         (chunkedMountBudget ?? 1) > 0 && (firstLayoutFrames ?? 1) > 0,
         'chunkedMountBudget and firstLayoutFrames must be positive: with 0 '
         'no item would ever mount its real content',
       ),
       // Dart forbids non-primitive equality/comparison on Duration in const
       // asserts; full `> Duration.zero` validation runs in MzMountPacer's
       // constructor and settings setter.
       assert(
         !identical(mountTimeBudget, Duration.zero),
         'mountTimeBudget must be positive',
       );

  /// Maximum number of item rows whose real content is built per frame.
  ///
  /// When set and the pacing builds placeholders ([placeholderBuilder]),
  /// item rows
  /// mounted beyond the budget in a frame show their placeholder first and
  /// are promoted to real content over the following frames, visible rows
  /// first. This spreads the cost of large layout swaps (list → grid) and
  /// section expansions with heavy cells across frames.
  ///
  /// The budget also paces the rest of the row lifecycle:
  ///   * Dropped rows unmount up to the budget per frame; a dropped row
  ///     needed again before then is reused with its state.
  ///   * When their cross-axis constraints change (a cross-axis resize,
  ///     new padding or columns), fixed-extent items outside the painted
  ///     range relayout up to twice the budget per frame. Visible rows,
  ///     and rows whose main extent changes (their content may be built
  ///     for it), always relayout at once.
  ///
  /// Defaults to null, which paces by time instead.
  final int? chunkedMountBudget;

  /// Estimated time per frame for mounting real item content.
  ///
  /// The list times each real item mount (building its subtree) and keeps
  /// a running average; each frame it admits mounts while the estimated
  /// total fits this budget, and always at least one. Light cells then fill
  /// in quickly while heavy ones (text fields, charts) spread over more
  /// frames, without tuning the count per screen. Layout and paint of the
  /// new content are not included (they are with
  /// [mountBudgetIncludesLayout]), so leave room for them. With a
  /// [chunkedMountBudget], that stays the cap on the count.
  ///
  /// Defaults to null: 3 ms for off-screen rows and rows settling after a
  /// jump, 1 ms with [progressiveMounting], 4 ms for the rows of a
  /// programmatic jump with [progressiveJumps].
  final Duration? mountTimeBudget;

  /// Whether, without a [chunkedMountBudget], new rows fill in over a few
  /// frames when many appear at once.
  ///
  /// Each frame the list mounts new item rows while their measured mount
  /// time stays within [mountTimeBudget] (1 ms when unset), visible rows
  /// first and always at least one; the rest show the data's
  /// [placeholderBuilder] (or nothing) and become real over the next frames.
  /// Expanding a section, swapping the layout or dropping a reordered row
  /// then stays within the frame budget even with heavy rows. Rows that
  /// leave at once (a collapsed section, a filter, a layout swap) unmount
  /// over the next frames too; one needed again before then is reused with
  /// its state. Rows a scroll moves out of the cache area unmount at once.
  /// The list's first frame, programmatic jumps of more than a viewport
  /// (`jumpTo`, [MzSliverState.revealIndex]; see [progressiveJumps]),
  /// headers and footers held at an edge and measured (undeclared-extent)
  /// rows always mount at once; a header or footer with a declared extent
  /// that scrolls like an item in the view is paced with the rows.
  ///
  /// When false, every visible row mounts in the frame it appears; rows in
  /// the cache area are still paced.
  ///
  /// Defaults to false.
  final bool progressiveMounting;

  /// Whether a programmatic jump of more than a viewport (`jumpTo`,
  /// [MzSliverState.revealIndex]) also paces the rows of its new
  /// position.
  ///
  /// Such a jump replaces every mounted row at once. By default the rows
  /// that become visible all mount in the jump's frame, which takes longer
  /// than a frame with rich rows. With `true` the visible rows mount first,
  /// while their measured time fits [mountTimeBudget] (4 ms when unset;
  /// with [mountBudgetIncludesLayout] their first layout and paint count
  /// too), and
  /// always at least one; the rest show the [placeholderBuilder]
  /// (or nothing) and fill in over the next frames at the same budget,
  /// before the cache area. The rows the jump leaves are unmounted over the
  /// next frames too, as after a scrollbar drag. Measured
  /// (undeclared-extent) rows and headers and footers held at an edge
  /// always mount at once.
  ///
  /// Defaults to false, which mounts every visible row in the jump's frame.
  final bool progressiveJumps;

  /// Whether pacing also charges the first layout and the first paint of
  /// new item content to the frame's budget, not only its mount.
  ///
  /// By default the time pacing admits mounts by is building the row's
  /// widgets. Rows whose cost is mostly layout and paint (rows that shape
  /// and draw their text themselves) mount quickly, so more of them are
  /// admitted per frame than the budget means. With `true` the list also
  /// times each new row's first layout and first paint and budgets on all
  /// three, so fewer such rows fill in per frame and frames after a jump
  /// stay closer to the budget. A row's paint follows the frame's
  /// admissions, so it informs the estimate from the next frame on.
  ///
  /// The list times a new row's layout and paint where it lays out and
  /// paints its rows; the content of a placeholder that fills in sits
  /// under one render object that times them.
  ///
  /// Defaults to false.
  final bool mountBudgetIncludesLayout;

  /// Builds a light stand-in for the item at an index while pacing defers
  /// its real content, or null (the default) for none: the list then
  /// paints its [MzSliver.skeleton] there. Match the real item's footprint
  /// so it reads as loading rather than flicker.
  final IndexedWidgetBuilder? placeholderBuilder;

  /// Over how many frames a screen of new items mounts, or null (the
  /// default) to mount the items on screen in the frame they show, as a
  /// [SliverList] does.
  ///
  /// With a count, no layout mounts more new items on screen than a share
  /// of them (their count over this, rounded up): the list's first frame,
  /// rows that arrive in an empty list and a jump to a new screen fill in
  /// over that many frames, top first, each within its budget, while a
  /// scroll that brings fewer items than the share is not held. The items
  /// that wait are not built yet: the list paints its [MzSliver.skeleton]
  /// there, or nothing. The cache area (off screen) waits behind them,
  /// then fills in as paced above. Measured (undeclared-extent) items and
  /// the headers and footers held at an edge mount at once: layout places
  /// the rest from their extents. While a screen reader is on, nothing
  /// waits.
  final int? firstLayoutFrames;

  /// Creates a copy of these pacing settings with the given fields replaced.
  MzMountPacing copyWith({
    int? chunkedMountBudget,
    Duration? mountTimeBudget,
    bool? progressiveMounting,
    bool? progressiveJumps,
    bool? mountBudgetIncludesLayout,
    IndexedWidgetBuilder? placeholderBuilder,
    int? firstLayoutFrames,
  }) => MzMountPacing(
    chunkedMountBudget: chunkedMountBudget ?? this.chunkedMountBudget,
    mountTimeBudget: mountTimeBudget ?? this.mountTimeBudget,
    progressiveMounting: progressiveMounting ?? this.progressiveMounting,
    progressiveJumps: progressiveJumps ?? this.progressiveJumps,
    mountBudgetIncludesLayout:
        mountBudgetIncludesLayout ?? this.mountBudgetIncludesLayout,
    placeholderBuilder: placeholderBuilder ?? this.placeholderBuilder,
    firstLayoutFrames: firstLayoutFrames ?? this.firstLayoutFrames,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzMountPacing &&
          other.runtimeType == runtimeType &&
          other.chunkedMountBudget == chunkedMountBudget &&
          other.mountTimeBudget == mountTimeBudget &&
          other.progressiveMounting == progressiveMounting &&
          other.progressiveJumps == progressiveJumps &&
          other.mountBudgetIncludesLayout == mountBudgetIncludesLayout &&
          other.placeholderBuilder == placeholderBuilder &&
          other.firstLayoutFrames == firstLayoutFrames);

  @override
  int get hashCode => Object.hash(
    chunkedMountBudget,
    mountTimeBudget,
    progressiveMounting,
    progressiveJumps,
    mountBudgetIncludesLayout,
    placeholderBuilder,
    firstLayoutFrames,
  );

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(
        IntProperty(
          'chunkedMountBudget',
          chunkedMountBudget,
          defaultValue: null,
        ),
      )
      ..add(
        DiagnosticsProperty<Duration>(
          'mountTimeBudget',
          mountTimeBudget,
          defaultValue: null,
        ),
      )
      ..add(
        IntProperty('firstLayoutFrames', firstLayoutFrames, defaultValue: null),
      )
      ..add(
        ObjectFlagProperty<IndexedWidgetBuilder>.has(
          'placeholderBuilder',
          placeholderBuilder,
        ),
      )
      ..add(
        FlagProperty(
          'progressiveMounting',
          value: progressiveMounting,
          ifTrue: 'progressive mounting',
        ),
      )
      ..add(
        FlagProperty(
          'progressiveJumps',
          value: progressiveJumps,
          ifTrue: 'progressive jumps',
        ),
      )
      ..add(
        FlagProperty(
          'mountBudgetIncludesLayout',
          value: mountBudgetIncludesLayout,
          ifTrue: 'mount budget includes layout',
        ),
      );
  }
}

/// Sentinel returned by [MzMountPacer._fit] when no cost has been measured yet.
const int _kUnlimitedPerFrame = 1 << 30;

/// Mount time admitted per frame, without a `mountTimeBudget`, for
/// off-screen items and items deferred by a scroll jump.
const Duration _kSettleMountBudget = Duration(milliseconds: 3);

/// Mount time admitted per frame with `progressiveMounting` and no
/// `mountTimeBudget`.
const Duration _kProgressiveMountBudget = Duration(milliseconds: 1);

/// Mount time admitted per frame after a programmatic jump with
/// `progressiveJumps` and no `mountTimeBudget`, until its rows have filled
/// in.
const Duration _kJumpMountBudget = Duration(milliseconds: 4);

/// How [MzMountPacer.decide] has a new item mount.
@internal
enum MzMountDecision {
  /// Its real content mounts now.
  mount,

  /// It mounts as a placeholder that fills in over the next frames.
  placeholder,

  /// Like [placeholder], for an off-screen item that default pacing
  /// deferred: it fills in as soon as it becomes visible.
  offscreenPlaceholder,

  /// It is not built in this layout (a list without a placeholder would
  /// show nothing for it; the list paints its skeleton there): a later
  /// layout builds it once its frame's budget admits it.
  unbuilt,
}

/// How the layout in progress mounts its new items.
enum _LayoutPacing {
  /// No layout is in progress.
  outside,

  /// A layout without a jump.
  steady,

  /// A jump the user makes (a scrollbar thumb drag): new items mount as
  /// placeholders, and the rows it drops park.
  userJump,

  /// A programmatic jump of more than a viewport, with
  /// [MzMountPacing.progressiveJumps]: its rows fill in at the jump budget,
  /// and the rows it drops park.
  pacedJump,
}

/// Mount pacing ([MzSliver.pacing]) for one list: decides how each new
/// item mounts, admits mounts per frame by a measured time budget (or a
/// count), and says when dropped rows park rather than unmount at once.
///
/// The list's element makes one only while the list has a
/// [MzMountPacing]; a list without pacing has none, and mounts and
/// unmounts every item in the layout that needs it, as a [SliverList] does.
/// The element keeps the rows (placeholders waiting to fill in, parked
/// rows) and does the building; this object only holds the policy and the
/// per-frame budget.
///
/// Pacing spreads work over frames on purpose. It is the one deliberate
/// exception to mounting everything in the frame that needs it, and only
/// with a [MzMountPacing] the app chose.
///
/// The per-frame budget is measured with [now], a [Stopwatch] of the
/// pacer's own. On the web that clock is `performance.now()` (not
/// `Timeline.now`, which counts whole milliseconds there), which Chrome
/// rounds to 100 µs without cross-origin isolation, so a single 20 µs
/// mount mostly reads 0 or 100. The running average ([_average], weight
/// 0.2) is still unbiased (a mount starts at a random phase of the 100 µs
/// grid), and in headless
/// Chrome tracks 20-100 µs mounts within about 10 µs, which is well under
/// the 1-4 ms budgets. A count budget ([MzMountPacing.chunkedMountBudget])
/// needs no clock but cannot tell a light row from a heavy one, so the
/// clock stays the default and the count an opt-in.
@internal
final class MzMountPacer {
  /// Creates the pacer of a list with [settings].
  MzMountPacer(MzMountPacing settings)
    : assert(
        settings.mountTimeBudget == null ||
            settings.mountTimeBudget! > Duration.zero,
        'mountTimeBudget must be positive',
      ),
      _settings = settings;

  /// The list's pacing settings, followed as they change.
  MzMountPacing get settings => _settings;
  MzMountPacing _settings;
  set settings(MzMountPacing value) {
    assert(
      value.mountTimeBudget == null || value.mountTimeBudget! > Duration.zero,
      'mountTimeBudget must be positive',
    );
    _settings = value;
  }

  /// The pacer's clock, in microseconds ([mountClockMicros]).
  int get now => mountClockMicros(_clock);
  final Stopwatch _clock = Stopwatch()..start();

  // ---- The per-frame budget ----------------------------------------------

  /// Real mounts admitted this frame, and their estimated time in
  /// microseconds.
  int _mountsThisFrame = 0;
  double _microsThisFrame = 0;

  /// Whether the counts above are the frame in progress's: set by the
  /// first charge of a frame ([_openFrame]), cleared as the list's part of
  /// that frame ends ([endFrame]) or the next frame starts.
  bool _frameOpen = false;

  /// Running averages of an item's mount, first layout and first paint, in
  /// microseconds (the last two with
  /// [MzMountPacing.mountBudgetIncludesLayout]).
  double? _averageMount;
  double? _averageLayout;
  double? _averagePaint;

  // ---- What the list is doing --------------------------------------------

  _LayoutPacing _layout = _LayoutPacing.outside;

  /// Whether visible rows are paced this layout.
  bool get pacesVisible => _paceVisible;
  bool _paceVisible = false;

  /// Placeholders that a user jump deferred are waiting to fill in: new
  /// items outside the visible range mount as placeholders too.
  bool _settling = false;

  /// A paced programmatic jump's rows fill in at [_kJumpMountBudget] until
  /// none wait.
  bool _pacingJump = false;

  /// Set by [dataUpdated], cleared by [endLayout]: with
  /// [MzMountPacing.progressiveMounting], the rows a data update or a new
  /// layout drops unmount over the next frames. Rows a scroll moves out of
  /// the cache area unmount at once.
  bool _updatedSinceLayout = false;

  /// A visible item was left [MzMountDecision.unbuilt] in this layout: a
  /// paced jump keeps its budget while its visible items wait, and with
  /// [MzMountPacing.firstLayoutFrames] the cache area waits too.
  bool _waitingUnbuilt = false;

  int _visibleThisLayout = 0;
  int _pinnedThisLayout = 0;
  bool _isFirstLayout = false;
  bool _inFirstMount = false;
  bool _isProgrammaticJump = false;
  int _firstLayoutRemaining = 0;
  int _firstLayoutShifted = 0;

  /// The data or the layout of the list changed.
  void dataUpdated() => _updatedSinceLayout = true;

  /// Starts a layout; see [MzSliverChildManager.beginLayout].
  void beginLayout({
    required bool firstLayout,
    required bool jumping,
    required bool programmaticJump,
  }) {
    _waitingUnbuilt = false;
    _visibleThisLayout = _pinnedThisLayout = 0;
    _isFirstLayout = firstLayout;
    _isProgrammaticJump = programmaticJump;
    if (firstLayout) {
      _firstLayoutRemaining = settings.firstLayoutFrames ?? 0;
      _inFirstMount = _firstLayoutRemaining > 0;
      _firstLayoutShifted = 0;
    } else if (_firstLayoutRemaining > 0) {
      _firstLayoutRemaining--;
    }
    final unbudgeted = settings.chunkedMountBudget == null;
    final pacedJump =
        programmaticJump && settings.progressiveJumps && unbudgeted;
    _layout = jumping ? .userJump : (pacedJump ? .pacedJump : .steady);
    _paceVisible =
        unbudgeted &&
        !firstLayout &&
        (programmaticJump ? pacedJump : settings.progressiveMounting);
    if (pacedJump) _pacingJump = true;
  }

  /// Ends a layout. [filledIn]: no placeholder waits to fill in.
  void endLayout({required bool filledIn}) {
    _layout = .outside;
    _isProgrammaticJump = false;
    _updatedSinceLayout = false;
    if (_inFirstMount && !_waitingUnbuilt && _firstLayoutRemaining == 0) {
      _inFirstMount = false;
    }
    // A paced jump whose rows all fit its frame has nothing to fill in.
    if (filledIn && !_waitingUnbuilt) _pacingJump = false;
  }

  /// Every placeholder filled in: the list is done filling in after a jump.
  void filledIn() {
    _settling = false;
    if (!_waitingUnbuilt) _pacingJump = false;
  }

  /// Whether items dropped now park and unmount over the next frames rather
  /// than at once: with a count budget, during a jump, and with
  /// progressive mounting for the rows a data update or a new layout drops
  /// (rows that leave at once: a collapsed section, a filter). Rows a
  /// scroll moves out of the cache area unmount at once.
  bool get parksDrops =>
      settings.chunkedMountBudget != null ||
      _layout == .userJump ||
      _layout == .pacedJump ||
      (_isProgrammaticJump && settings.firstLayoutFrames != null) ||
      (settings.progressiveMounting && _updatedSinceLayout);

  /// How a new item at [index] of [render] mounts. [hasPlaceholder]: the
  /// data builds placeholders.
  MzMountDecision decide(
    int index,
    RenderMzSliver render, {
    required bool hasPlaceholder,
  }) {
    // The item a reveal shows (a key that moved the focus there) mounts in
    // the reveal's frame, where it can take the focus; it counts toward
    // the frame's budget.
    if (render.isRevealItem(index)) {
      chargeMount();
      return .mount;
    }
    final unbudgeted = settings.chunkedMountBudget == null;
    if (render.isPinnedItem(index)) {
      _pinnedThisLayout++;
      // Headers and footers inside the viewport scroll like items, so they
      // share the visible rows' pacing; held ones mount at once.
      return _paceVisible &&
              unbudgeted &&
              _layout != .userJump &&
              render.pinnedItemCanWait(index)
          ? _byTime(index, render, hasPlaceholder: hasPlaceholder)
          : .mount;
    }
    // A screen reader reads the screen and the cache area: they mount at
    // once. Measured items mount at once:
    // layout places the rest from their extents.
    if (settings.firstLayoutFrames case final frames?
        when render.itemHasFixedExtent(index) &&
            !SemanticsBinding.instance.semanticsEnabled) {
      if (_waitsForScreen(index, render, frames)) return .unbuilt;
      if (_inFirstMount &&
          settings.mountTimeBudget == null &&
          !render.itemVisible(index)) {
        chargeMount();
        return .mount;
      }
    }
    if (_layout == .userJump) {
      _settling = true;
      return .placeholder;
    }
    // While placeholders from a jump settle, cache-area items wait too;
    // visible ones (a programmatic jump, a reveal) mount for real.
    if (_settling && _layout != .outside && !render.itemVisible(index)) {
      return .placeholder;
    }
    if (unbudgeted) {
      return _byTime(index, render, hasPlaceholder: hasPlaceholder);
    }
    return !hasPlaceholder || admit() ? .mount : .placeholder;
  }

  /// [MzMountPacing.firstLayoutFrames]: a layout lets at most a share of
  /// the items on screen (their count over `frames`, rounded up) mount
  /// new; the rest of them, and the cache area behind them, wait for the
  /// next frames' layouts. One rule for every layout: the first, rows
  /// arriving in an empty list, a jump to a new screen. A scroll that
  /// brings in fewer items than the share is not held.
  bool _waitsForScreen(int index, RenderMzSliver render, int frames) {
    final SliverConstraints(:scrollOffset, :remainingPaintExtent) =
        render.constraints;
    final firstVis = render.firstItemIntersecting(scrollOffset);
    final shown =
        render.lastItemIntersecting(scrollOffset + remainingPaintExtent) -
        firstVis +
        1;
    var share = (shown / frames).ceil();
    if (_isFirstLayout && _pinnedThisLayout > 0 && frames > 1) {
      final reduced = math.max(1, share - _pinnedThisLayout * 3);
      _firstLayoutShifted = share - reduced;
      share = reduced;
    } else if (_firstLayoutShifted > 0 &&
        _firstLayoutRemaining > 0 &&
        _firstLayoutRemaining < frames) {
      share += (_firstLayoutShifted / (frames - 1)).ceil();
    }
    if (!render.itemVisible(index)) {
      if (_waitingUnbuilt) return true;
      if (index < firstVis && !render.childManager.isBuilt(firstVis)) {
        return true;
      }
      return _inFirstMount &&
          settings.mountTimeBudget == null &&
          _visibleThisLayout > 0 &&
          _visibleThisLayout++ >= share;
    }
    if (_visibleThisLayout++ < share) return false;
    return _waitingUnbuilt = true;
  }

  /// Default pacing: items with a fixed extent mount while this frame's
  /// measured mount time stays within the budget ([_timeBudget]) and wait
  /// for later frames otherwise; visible ones only when [pacesVisible].
  /// Measured items mount at once, since layout needs their extent.
  MzMountDecision _byTime(
    int index,
    RenderMzSliver render, {
    required bool hasPlaceholder,
  }) {
    _openFrame();
    final visible = render.itemVisible(index);
    if (render.itemHasFixedExtent(index) &&
        (_paceVisible || !visible) &&
        !_fits(_timeBudget)) {
      if (!hasPlaceholder) {
        if (visible) _waitingUnbuilt = true;
        return .unbuilt;
      }
      return visible ? .placeholder : .offscreenPlaceholder;
    }
    chargeMount();
    return .mount;
  }

  /// Admits one more real mount this frame (a placeholder that fills in),
  /// if the budget has room: the count of
  /// [MzMountPacing.chunkedMountBudget] (and the time of
  /// [MzMountPacing.mountTimeBudget], when both are set), else the time
  /// budget. The first mount of a frame is always admitted.
  bool admit() {
    _openFrame();
    final count = settings.chunkedMountBudget;
    if (count != null && _mountsThisFrame >= count) return false;
    final time = count == null ? _timeBudget : settings.mountTimeBudget;
    if (time != null && !_fits(time)) return false;
    chargeMount();
    return true;
  }

  /// Whether one more mount fits [budget] this frame; the first always
  /// does.
  bool _fits(Duration budget) =>
      _mountsThisFrame == 0 ||
      _microsThisFrame + _estimate <= budget.inMicroseconds;

  /// Charges one real mount, at the running average, to this frame.
  void chargeMount() {
    _openFrame();
    _microsThisFrame += _estimate;
    _mountsThisFrame++;
  }

  /// Parked items one frame of paced work unmounts: the count of
  /// [MzMountPacing.chunkedMountBudget] when set, else as many as the
  /// frame's mount time budget holds at the measured cost of a mount (an
  /// unmount costs less), all of them before any mount is measured.
  int get unmountsPerFrame =>
      settings.chunkedMountBudget ?? _fit(_timeBudget, _estimate);

  /// Off-screen fixed-extent items whose constraints changed that one
  /// layout lays out again: twice the count of
  /// [MzMountPacing.chunkedMountBudget] when set, as that setting
  /// documents, else as many as the frame's mount time budget holds at the
  /// measured cost of a first layout, all of them before any layout is
  /// measured.
  int get relayoutsPerFrame => switch (settings.chunkedMountBudget) {
    final count? => count * 2,
    null => _fit(_timeBudget, _averageLayout ?? 0),
  };

  /// How many items of [cost] microseconds fit [budget]: at least one, and
  /// no limit while the cost is not measured yet.
  static int _fit(Duration budget, double cost) {
    if (cost <= 0) return _kUnlimitedPerFrame;
    return math.max(1, budget.inMicroseconds ~/ cost);
  }

  /// Mount time admitted per frame without a count budget:
  /// [MzMountPacing.mountTimeBudget], or [_kJumpMountBudget] while a paced
  /// jump fills in, [_kProgressiveMountBudget] with progressive mounting
  /// (visible rows are paced, and their layout and paint follow in the
  /// same frame), else [_kSettleMountBudget].
  Duration get _timeBudget =>
      settings.mountTimeBudget ??
      (_pacingJump
          ? _kJumpMountBudget
          : settings.progressiveMounting
          ? _kProgressiveMountBudget
          : _kSettleMountBudget);

  /// Estimated cost of one more real item mount this frame: its measured
  /// mount time, plus its first layout and paint with
  /// [MzMountPacing.mountBudgetIncludesLayout].
  double get _estimate =>
      (_averageMount ?? 0) +
      (settings.mountBudgetIncludesLayout
          ? (_averageLayout ?? 0) + (_averagePaint ?? 0)
          : 0);

  /// Starts the per-frame budget over with the first charge after the
  /// list's part of a frame ended: the list painted, or a frame started
  /// for its paced work ([endFrame]).
  ///
  /// The frame is the list's own: the paint that follows every layout
  /// ends it, as a [RenderObject]'s layout and paint bracket its work in a
  /// frame, and the list's frame ticker starts the next. No callback waits
  /// for the frame to end.
  void _openFrame() {
    if (_frameOpen) return;
    _frameOpen = true;
    _mountsThisFrame = 0;
    _microsThisFrame = 0;
  }

  /// Whether a mount was charged since the list's part of a frame last
  /// ended: the list's frame ticker then has the list paint, which ends it.
  bool get chargedThisFrame => _frameOpen;

  /// The list's part of a frame is done: it painted, or a frame starts for
  /// its paced work (its frame ticker ticked), before the frame's build and
  /// layout.
  void endFrame() => _frameOpen = false;

  // ---- Timing the content of new rows -------------------------------------

  /// Whether the mounts of items' new content are timed: by the list's
  /// element around the build that mounts it (a new row, or a placeholder
  /// filling in). Not with a count budget alone, which needs no clock.
  bool get timesMounts =>
      settings.chunkedMountBudget == null || settings.mountTimeBudget != null;

  /// Whether the first layout and paint of items' new content are timed
  /// too ([MzMountPacing.mountBudgetIncludesLayout]), by the row's own
  /// box, the one render object every row has ([timeFirstLayoutAndPaint]).
  bool get timesLayout => settings.mountBudgetIncludesLayout && timesMounts;

  /// Records the mount of an item's new content, in microseconds.
  void recordMount(int micros) {
    // The first mount was admitted without an estimate; charge it now.
    if (_averageMount == null) _microsThisFrame += micros;
    _averageMount = _average(_averageMount, micros);
  }

  /// Records the first layout of an item's new content, in microseconds.
  void recordLayout(int micros) {
    // The mounts admitted so far had no layout estimate; charge it now.
    if (_averageLayout == null) _microsThisFrame += micros;
    _averageLayout = _average(_averageLayout, micros);
  }

  /// Records the first paint of an item's new content, in microseconds.
  /// Paint follows this frame's admissions, so it only informs the next
  /// frames' estimate.
  void recordPaint(int micros) {
    _averagePaint = _average(_averagePaint, micros);
  }

  static double _average(double? average, int micros) =>
      average == null ? micros.toDouble() : average * 0.8 + micros * 0.2;

  /// Adds what the pacer is doing to the list's diagnostics.
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    properties
      ..add(
        FlagProperty('pacingJump', value: _pacingJump, ifTrue: 'pacing a jump'),
      )
      ..add(
        FlagProperty(
          'settlingAfterJump',
          value: _settling,
          ifTrue: 'settling after a jump',
        ),
      );
  }
}
