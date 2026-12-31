/// @docImport 'package:mz_slivers/src/data/mz_sliver_child_delegate.dart';
/// @docImport 'package:mz_slivers/src/reorder/reorderable_item.dart';
/// @docImport 'package:mz_slivers/src/widgets/mz_sliver_element.dart';
/// @docImport 'package:mz_slivers/src/widgets/row_keeper.dart';
/// @docImport 'package:mz_slivers/src/widgets/sliver.dart';
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_slivers/src/debug.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';
import 'package:mz_slivers/src/sentinel.dart';
import 'package:mz_slivers/src/widgets/section_decoration.dart';

/// Configuration that spreads the mounting and unmounting of an [MzSliver]'s
/// rows across frames, used by [MzSliver.pacing].
///
/// Without pacing, a sliver mounts every row entering its cache area in the
/// same frame and unmounts every leaving row immediately, like [SliverList].
/// With [MzMountPacing], the sliver times each real row mount and admits new
/// rows per frame while their estimated cost fits within a budget; deferred
/// rows display [placeholderBuilder] (or [MzSliver.skeleton], or empty space)
/// and fill in over subsequent frames, visible rows first:
///
///  * Off-screen rows in the cache area mount within `3 ms` per frame (or
///    [mountTimeBudget]).
///  * During a user-driven jump (such as a scrollbar thumb drag), visible rows
///    display placeholders until scrolling settles, and departed rows unmount
///    gradually over subsequent frames.
///  * When [progressiveMounting] is `true`, batches of rows appearing on screen
///    at once (such as section expansions, layout swaps, or cleared filters)
///    are paced, and rows leaving at once unmount over subsequent frames.
///  * When [progressiveJumps] is `true`, programmatic jumps exceeding one
///    viewport (such as `jumpTo` or [MzSliverState.revealIndex]) are also
///    paced.
///
/// Pacing admits mounts by measured wall-clock time using a running average.
/// On the web, `performance.now()` rounds to 100 µs without cross-origin
/// isolation while the running average remains unbiased. Setting
/// [chunkedMountBudget] switches to count-based admission without timing.
///
/// A parked row waiting to unmount is offstage: it does not lay out, paint,
/// receive hit tests, or emit semantics; focus leaves it, and a disabled
/// [TickerMode] pauses its animations until it returns or unmounts.
///
/// Toggling [MzSliver.pacing] between `null` and non-null remounts mounted
/// rows because each row gains or loses its [TickerMode] wrapper, similar to
/// changing [MzSliver.addRepaintBoundaries]. Updating settings while pacing
/// stays enabled preserves mounted rows.
///
/// The sliver's first frame (unless [firstLayoutFrames] is set), headers and
/// footers pinned to an edge, and measured rows without declared extents
/// always mount immediately. Matching [placeholderBuilder] to the real row's
/// footprint and colors avoids visual flicker during promotion. Widget tests
/// inspecting paced rows may need `pumpAndSettle` rather than a single `pump`.
///
/// See also:
///
///  * [MzSliver.pacing], which attaches mount pacing to a sliver.
///  * [MzSliver.skeleton], which paints zero-widget placeholder bars when
///    [placeholderBuilder] is `null`.
///  * [MzSliverItemReuse], which pools leaving rows for reuse.
@immutable
class MzMountPacing with Diagnosticable {
  /// Creates an [MzMountPacing] configuration.
  ///
  /// When provided, [chunkedMountBudget] and [firstLayoutFrames] must be
  /// positive, and [mountTimeBudget] must be greater than [Duration.zero].
  const MzMountPacing({
    this.chunkedMountBudget,
    this.mountTimeBudget,
    this.progressiveMounting = false,
    this.progressiveJumps = false,
    this.mountBudgetIncludesLayout = false,
    this.placeholderBuilder,
    this.skeleton,
    this.firstLayoutFrames,
  }) : assert(
         skeleton == null || placeholderBuilder == null,
         'Cannot specify both skeleton and placeholderBuilder on MzMountPacing',
       ),
       assert(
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

  /// Maximum number of item rows whose real content mounts per frame.
  ///
  /// When non-null and placeholders are enabled, item rows beyond the per-frame
  /// cap render their placeholder first and promote to real content over
  /// subsequent frames, visible rows first. This spreads the cost of large
  /// layout swaps and section expansions across frames.
  ///
  /// The budget also paces related lifecycle work:
  ///
  ///  * Dropped rows unmount up to [chunkedMountBudget] per frame; a dropped
  ///    row needed again before unmounting is reused with its state intact.
  ///  * When cross-axis constraints change (such as a resize, new padding, or
  ///    column count change), fixed-extent items outside the painted range
  ///    relayout up to twice the budget per frame. Visible rows and rows whose
  ///    main-axis extent changes always relayout immediately.
  ///
  /// Defaults to `null`, which paces by measured time instead.
  final int? chunkedMountBudget;

  /// Target time budget per frame for mounting real item content.
  ///
  /// The sliver times each real item mount and maintains a running average,
  /// admitting mounts each frame while the estimated total fits within this
  /// budget and always admitting at least one row. Layout and paint time are
  /// excluded unless [mountBudgetIncludesLayout] is `true`. When
  /// [chunkedMountBudget] is also set, it remains an upper bound on row count.
  ///
  /// Defaults to `null`, using `3 ms` for off-screen rows and post-jump
  /// settling, `1 ms` when [progressiveMounting] is `true`, and `4 ms` for
  /// programmatic jumps when [progressiveJumps] is `true`.
  final Duration? mountTimeBudget;

  /// Whether batches of newly visible rows fill in progressively across frames
  /// when [chunkedMountBudget] is `null`.
  ///
  /// When `true`, newly appearing rows mount while their measured mount time
  /// fits within [mountTimeBudget] (`1 ms` by default), visible rows first and
  /// always at least one per frame; remaining rows show [placeholderBuilder]
  /// (or [MzSliver.skeleton], or empty space) until promoted. Rows leaving in
  /// bulk (such as a collapsed section, filter, or layout swap) unmount over
  /// subsequent frames and are reused with their state if needed again before
  /// unmounting. Rows scrolling out of the cache area still unmount
  /// immediately.
  ///
  /// The initial frame, programmatic jumps exceeding one viewport (see
  /// [progressiveJumps]), edge-pinned headers and footers, and measured
  /// (undeclared-extent) rows always mount immediately.
  ///
  /// When `false` (the default), every visible row mounts in the frame it
  /// appears while cache-area rows remain paced.
  final bool progressiveMounting;

  /// Whether programmatic jumps exceeding one viewport (`jumpTo` or
  /// [MzSliverState.revealIndex]) pace the rows at the destination.
  ///
  /// When `true`, visible rows at the jump target mount first while their
  /// measured time fits within [mountTimeBudget] (`4 ms` by default, including
  /// first layout and paint when [mountBudgetIncludesLayout] is `true`),
  /// always admitting at least one row. Remaining rows show
  /// [placeholderBuilder] (or [MzSliver.skeleton], or empty space) and fill in
  /// over subsequent frames before cache-area rows, while departed rows
  /// unmount progressively. Measured rows and edge-pinned headers or footers
  /// always mount immediately.
  ///
  /// Defaults to `false`, mounting every visible row in the jump's frame.
  final bool progressiveJumps;

  /// Whether the first layout and first paint of newly mounted item content
  /// count toward the per-frame time budget.
  ///
  /// By default (`false`), time-based pacing measures only widget mounting.
  /// When `true`, each newly mounted row's first layout and first paint are
  /// also timed and included in the running average so layout-heavy or
  /// paint-heavy rows stay closer to the frame budget. Paint timings update
  /// the estimate starting on the following frame.
  final bool mountBudgetIncludesLayout;

  /// Builder for lightweight placeholder widgets shown while pacing defers
  /// an item's real content.
  ///
  /// Defaults to `null`, in which case deferred items paint
  /// [MzSliver.skeleton] (or empty space when [MzSliver.skeleton] is also
  /// `null`).
  final IndexedWidgetBuilder? placeholderBuilder;

  /// Style for zero-widget placeholder bars painted inside visible items whose
  /// content is deferred by pacing when [placeholderBuilder] is `null`.
  ///
  /// Cannot be combined with [placeholderBuilder]. Defaults to `null`.
  final MzSliverSkeleton? skeleton;

  /// Number of frames over which a full screen of newly visible items mounts.
  ///
  /// When non-null, no layout pass mounts more than
  /// `ceil(visibleCount / firstLayoutFrames)` new visible items on the initial
  /// frame, when populating an empty list, or after a jump to a new screen. An
  /// initial frame that also mounts pinned headers takes fewer items, and the
  /// frames after it share those. Deferred visible items paint
  /// [MzSliver.skeleton] (or empty space) until their turn, and cache rows wait
  /// until visible rows finish. Scrolls introducing fewer items than one
  /// frame's share are not held back. Measured rows, edge-pinned headers and
  /// footers, and all rows while a screen reader is active always mount
  /// immediately.
  ///
  /// Defaults to `null`, mounting visible rows in the frame they appear.
  final int? firstLayoutFrames;

  /// Returns a copy of this [MzMountPacing] with the given fields replaced.
  ///
  /// Pass `null` explicitly for nullable fields to clear them; omit them to
  /// preserve the existing values.
  MzMountPacing copyWith({
    Object? chunkedMountBudget = mzUnset,
    Object? mountTimeBudget = mzUnset,
    bool? progressiveMounting,
    bool? progressiveJumps,
    bool? mountBudgetIncludesLayout,
    Object? placeholderBuilder = mzUnset,
    Object? skeleton = mzUnset,
    Object? firstLayoutFrames = mzUnset,
  }) => MzMountPacing(
    chunkedMountBudget: mzOpt(chunkedMountBudget, this.chunkedMountBudget),
    mountTimeBudget: mzOpt(mountTimeBudget, this.mountTimeBudget),
    progressiveMounting: progressiveMounting ?? this.progressiveMounting,
    progressiveJumps: progressiveJumps ?? this.progressiveJumps,
    mountBudgetIncludesLayout:
        mountBudgetIncludesLayout ?? this.mountBudgetIncludesLayout,
    placeholderBuilder: mzOpt(placeholderBuilder, this.placeholderBuilder),
    skeleton: mzOpt(skeleton, this.skeleton),
    firstLayoutFrames: mzOpt(firstLayoutFrames, this.firstLayoutFrames),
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
          other.skeleton == skeleton &&
          other.firstLayoutFrames == firstLayoutFrames);

  @override
  int get hashCode => Object.hash(
    chunkedMountBudget,
    mountTimeBudget,
    progressiveMounting,
    progressiveJumps,
    mountBudgetIncludesLayout,
    placeholderBuilder,
    skeleton,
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
        DiagnosticsProperty<MzSliverSkeleton>(
          'skeleton',
          skeleton,
          defaultValue: null,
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

// Sentinel returned by [MzMountPacer._fit] when no cost has been measured yet.
const int _kUnlimitedPerFrame = 1 << 30;

// Mount time admitted per frame, without a `mountTimeBudget`, for
// off-screen items and items deferred by a scroll jump.
const Duration _kSettleMountBudget = Duration(milliseconds: 3);

// Mount time admitted per frame with `progressiveMounting` and no
// `mountTimeBudget`.
const Duration _kProgressiveMountBudget = Duration(milliseconds: 1);

// Mount time admitted per frame after a programmatic jump with
// `progressiveJumps` and no `mountTimeBudget`, until its rows have filled
// in.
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

// How the layout in progress mounts its new items.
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

  // Real mounts admitted this frame, and their estimated time in
  // microseconds.
  int _mountsThisFrame = 0;
  double _microsThisFrame = 0;

  // Whether the counts above are the frame in progress's: set by the
  // first charge of a frame ([_openFrame]), cleared as the list's part of
  // that frame ends ([endFrame]) or the next frame starts.
  bool _frameOpen = false;

  // Running averages of an item's mount, first layout and first paint, in
  // microseconds (the last two with
  // [MzMountPacing.mountBudgetIncludesLayout]).
  double? _averageMount;
  double? _averageLayout;
  double? _averagePaint;

  // ---- What the list is doing --------------------------------------------

  _LayoutPacing _layout = _LayoutPacing.outside;

  /// Whether visible rows are paced this layout.
  bool get pacesVisible => _paceVisible;
  bool _paceVisible = false;

  // Placeholders that a user jump deferred are waiting to fill in: new
  // items outside the visible range mount as placeholders too.
  bool _settling = false;

  // A paced programmatic jump's rows fill in at [_kJumpMountBudget] until
  // none wait.
  bool _pacingJump = false;

  // Set by [dataUpdated], cleared by [endLayout]: with
  // [MzMountPacing.progressiveMounting], the rows a data update or a new
  // layout drops unmount over the next frames. Rows a scroll moves out of
  // the cache area unmount at once.
  bool _updatedSinceLayout = false;

  // A visible item was left [MzMountDecision.unbuilt] in this layout: a
  // paced jump keeps its budget while its visible items wait, and with
  // [MzMountPacing.firstLayoutFrames] the cache area waits too.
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
    if (pacedJump) _pacingJump = true;
    _layout = jumping ? .userJump : (pacedJump ? .pacedJump : .steady);
    _paceVisible =
        unbudgeted &&
        !firstLayout &&
        (programmaticJump
            ? pacedJump
            : settings.progressiveMounting || _pacingJump);
  }

  /// Ends a layout.
  ///
  /// [filledIn]: no placeholder waits to fill in.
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
  /// than at once: with a count budget, during a jump, and with progressive
  /// mounting for the rows a data update or a new layout drops (rows that leave
  /// at once: a collapsed section, a filter).
  ///
  /// Rows a scroll moves out of the cache area unmount at once.
  bool get parksDrops =>
      settings.chunkedMountBudget != null ||
      _layout == .userJump ||
      _layout == .pacedJump ||
      (_isProgrammaticJump && settings.firstLayoutFrames != null) ||
      (settings.progressiveMounting && _updatedSinceLayout);

  /// How a new item at [index] of [render] mounts.
  ///
  /// [hasPlaceholder]: the data builds placeholders.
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
        when !_pacingJump &&
            render.itemHasFixedExtent(index) &&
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

  // [MzMountPacing.firstLayoutFrames]: a layout lets at most a share of
  // the items on screen (their count over `frames`, rounded up) mount
  // new; the rest of them, and the cache area behind them, wait for the
  // next frames' layouts. One rule for every layout: the first, rows
  // arriving in an empty list, a jump to a new screen. A scroll that
  // brings in fewer items than the share is not held. A pinned header costs
  // about as much as three items, so the first layout mounts two items fewer
  // for each, and the later ones share them.
  bool _waitsForScreen(int index, RenderMzSliver render, int frames) {
    final SliverConstraints(:scrollOffset, :remainingPaintExtent) =
        render.constraints;
    final firstVis = render.firstItemIntersecting(scrollOffset);
    final shown =
        render.lastItemIntersecting(scrollOffset + remainingPaintExtent) -
        firstVis +
        1;
    final visibleItems = math.max(1, shown - _pinnedThisLayout);
    if (frames <= 0) return false;
    var share = (visibleItems / frames).ceil();
    if (_isFirstLayout && _pinnedThisLayout > 0 && frames > 1) {
      final reduced = math.max(1, share - _pinnedThisLayout * 2);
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

  // Default pacing: items with a fixed extent mount while this frame's
  // measured mount time stays within the budget ([_timeBudget]) and wait
  // for later frames otherwise; visible ones only when [pacesVisible].
  // Measured items mount at once, since layout needs their extent.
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

  /// Admits one more real mount this frame (a placeholder that fills in), if
  /// the budget has room: the count of [MzMountPacing.chunkedMountBudget] (and
  /// the time of [MzMountPacing.mountTimeBudget], when both are set), else the
  /// time budget.
  ///
  /// The first mount of a frame is always admitted.
  bool admit() {
    _openFrame();
    final count = settings.chunkedMountBudget;
    if (count != null && count > 0 && _mountsThisFrame >= count) return false;
    final time = count == null ? _timeBudget : settings.mountTimeBudget;
    if (time != null && !_fits(time)) return false;
    chargeMount();
    return true;
  }

  // Whether one more mount fits [budget] this frame; the first always
  // does.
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

  // How many items of [cost] microseconds fit [budget]: at least one, and
  // no limit while the cost is not measured yet.
  static int _fit(Duration budget, double cost) {
    if (cost <= 0) return _kUnlimitedPerFrame;
    return math.max(1, budget.inMicroseconds ~/ cost);
  }

  // Mount time admitted per frame without a count budget:
  // [MzMountPacing.mountTimeBudget], or [_kJumpMountBudget] while a paced
  // jump fills in, [_kProgressiveMountBudget] with progressive mounting
  // (visible rows are paced, and their layout and paint follow in the
  // same frame), else [_kSettleMountBudget].
  Duration get _timeBudget =>
      settings.mountTimeBudget ??
      (_pacingJump
          ? _kJumpMountBudget
          : settings.progressiveMounting
          ? _kProgressiveMountBudget
          : _kSettleMountBudget);

  // Estimated cost of one more real item mount this frame: its measured
  // mount time, plus its first layout and paint with
  // [MzMountPacing.mountBudgetIncludesLayout].
  double get _estimate =>
      (_averageMount ?? 0) +
      (settings.mountBudgetIncludesLayout
          ? (_averageLayout ?? 0) + (_averagePaint ?? 0)
          : 0);

  // Starts the per-frame budget over with the first charge after the
  // list's part of a frame ended: the list painted, or a frame started
  // for its paced work ([endFrame]).
  //
  // The frame is the list's own: the paint that follows every layout
  // ends it, as a [RenderObject]'s layout and paint bracket its work in a
  // frame, and the list's frame ticker starts the next. No callback waits
  // for the frame to end.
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

  /// Whether the mounts of items' new content are timed: by the list's element
  /// around the build that mounts it (a new row, or a placeholder filling in).
  ///
  /// Not with a count budget alone, which needs no clock.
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
  ///
  /// Paint follows this frame's admissions, so it only informs the next frames'
  /// estimate. Adapts quickly when paint gets more expensive (e.g. cache
  /// misses) and decays slowly during warm cache-hit stretches so returning to
  /// unvisited rows does not overrun a frame.
  void recordPaint(int micros) {
    final prev = _averagePaint;
    _averagePaint = prev == null
        ? micros.toDouble()
        : micros >= prev
        ? prev * 0.65 + micros * 0.35
        : prev * 0.995 + micros * 0.005;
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
