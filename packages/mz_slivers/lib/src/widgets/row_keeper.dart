/// @docImport 'package:flutter/rendering.dart';
/// @docImport 'package:mz_slivers/src/data/mz_sliver_child_delegate.dart';
/// @docImport 'package:mz_slivers/src/widgets/mount_pacing.dart';
/// @docImport 'package:mz_slivers/src/widgets/sliver.dart';
library;

import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_slivers/src/debug.dart';
import 'package:mz_slivers/src/reorder/reorderable_item.dart';
import 'package:mz_slivers/src/widgets/item_focus.dart';
import 'package:mz_slivers/src/widgets/mount_pacing.dart';
import 'package:mz_slivers/src/widgets/mz_sliver_element.dart';
import 'package:mz_slivers/src/widgets/sliver.dart';

const Object _unset = Object();
T? _opt<T>(Object? value, T? current) =>
    identical(value, _unset) ? current : value as T?;

/// Configuration for pooling and reusing off-screen item rows in an [MzSliver],
/// used by [MzSliver.itemReuse].
///
/// Without item reuse, every row that scrolls into view builds a new widget,
/// element, and render object, and every row that leaves is unmounted. With
/// [MzSliverItemReuse], rows that leave are retained off screen in a small pool
/// and handed to incoming rows of the same reuse key ([reuseKeyOf]). Their
/// wrapper elements and render objects stay mounted, and the incoming content
/// widget updates the pooled content element through `Element.updateChild` and
/// [Widget.canUpdate]. A far jump (such as a scrollbar drag or `jumpTo`) or
/// fast fling then incurs a data update and layout per row rather than full
/// mount and unmount cycles.
///
/// Content keys determine whether state is preserved or remounted, following
/// standard Flutter rules:
///
///  * Content without a key (or with an equal key) updates in place, calling
///    [State.didUpdateWidget] on existing [State] objects while preserving
///    their internal state, suitable for stateless rows or rows whose state
///    derives from the widget.
///  * Content keyed by item identity (such as `ValueKey(item.id)`) remounts
///    when a pooled row receives a different key, reusing only the outer
///    wrappers. Keying a stateful subtree inside the row limits remounting to
///    that subtree; returning `null` from [reuseKeyOf] opts an item out of
///    reuse altogether.
///
/// Rows holding keyboard focus, rows kept alive via [AutomaticKeepAlive],
/// pinned headers and footers, placeholders, and rows participating in an
/// active reorder drag are never pooled and unmount normally. Pooled rows are
/// excluded from focus traversal and muted via [TickerMode] so their animations
/// pause until reused.
///
/// When combined with [MzMountPacing], pacing still determines when real
/// content appears; reuse applies both when rows enter with content and when
/// placeholders promote to real content.
///
/// Toggling [MzSliver.itemReuse] between `null` and non-null remounts all
/// mounted rows, similar to changing [MzSliver.addRepaintBoundaries].
///
/// See also:
///
///  * [MzSliver.itemReuse], which enables row reuse on a sliver.
///  * [MzMountPacing], which spreads mounting across frames.
@immutable
class MzSliverItemReuse with Diagnosticable {
  /// Creates an [MzSliverItemReuse] configuration.
  ///
  /// When provided, [maxPooled] must be non-negative.
  const MzSliverItemReuse({this.maxPooled, this.reuseKeyOf})
    : assert(
        maxPooled == null || maxPooled >= 0,
        'maxPooled must be null or >= 0',
      );

  /// Callback returning a reuse bucket key for the item at the given index.
  ///
  /// A pooled row built for one item may be reused by another item whose
  /// returned key is equal (`==`). Returning `null` prevents that item's row
  /// from being pooled or reusing a pooled row.
  ///
  /// Defaults to `null`, which places every eligible item into a single shared
  /// pool. Pinned headers and footers are never reused.
  final Object? Function(int index)? reuseKeyOf;

  /// Maximum number of rows retained off screen for reuse.
  ///
  /// When `null` (the default), the pool retains at most as many rows as the
  /// list had mounted when those rows left (one viewport plus its cache area).
  /// When `0`, a leaving row can only be reused by an item entering in the
  /// same frame, such as during a fling.
  final int? maxPooled;

  /// Returns a copy of this [MzSliverItemReuse] with the given fields replaced.
  ///
  /// Pass `null` explicitly for [maxPooled] or [reuseKeyOf] to clear them;
  /// omit them to preserve the existing values.
  MzSliverItemReuse copyWith({
    Object? maxPooled = _unset,
    Object? reuseKeyOf = _unset,
  }) => MzSliverItemReuse(
    maxPooled: _opt(maxPooled, this.maxPooled),
    reuseKeyOf: _opt(reuseKeyOf, this.reuseKeyOf),
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzSliverItemReuse &&
          other.runtimeType == runtimeType &&
          other.maxPooled == maxPooled &&
          other.reuseKeyOf == reuseKeyOf);

  @override
  int get hashCode => Object.hash(maxPooled, reuseKeyOf);

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(IntProperty('maxPooled', maxPooled, ifNull: 'the mounted rows'))
      ..add(ObjectFlagProperty.has('reuseKeyOf', reuseKeyOf));
  }
}

/// The rows a list keeps out of view, and how they come back: rows parked
/// at negative slots to unmount over the next frames (mount pacing), rows
/// pooled for other items of their reuse key ([MzSliver.itemReuse]),
/// and placeholders that wait for mount pacing to fill in, with the frame
/// ticker that spreads that work over frames.
///
/// One opt-in strategy object, made when [MzSliver.pacing] or
/// [MzSliver.itemReuse] is given ([MzRowKeeper.of]), or for the frame
/// ticker alone when a layout leaves its cache area for the next frame
/// (a jump); a list without them is
/// [SliverMultiBoxAdaptorElement]'s shape: a row leaves in the layout that
/// drops it. Flutter's nearest counterpart is
/// [RenderSliverMultiBoxAdaptor]'s keep-alive bucket, where a child it no
/// longer lays out waits, offstage, to come back with its state: this
/// keeper is that bucket for rows that left the cache area or the data
/// (parked), or that another item may take (pooled). A kept row comes back
/// one way, [rowFor], as its item builds.
@internal
class MzRowKeeper {
  MzRowKeeper(this._list, [MzMountPacing? pacing, MzSliverItemReuse? reuse])
    : pacer = pacing == null ? null : MzMountPacer(pacing),
      _pool = reuse == null ? null : _ItemPool();

  /// The keeper of a list built as [widget], or null when it neither paces
  /// nor reuses rows.
  static MzRowKeeper? of(MzSliverElement list, RawMzSliver widget) =>
      widget.list.pacing == null && widget.list.itemReuse == null
      ? null
      : MzRowKeeper(list, widget.list.pacing, widget.list.itemReuse);

  // The list element this keeper works for.
  final MzSliverElement _list;

  /// Mount pacing ([MzSliver.pacing]); null without it.
  MzMountPacer? pacer;

  // Row reuse ([MzSliver.itemReuse]); null without it.
  _ItemPool? _pool;

  /// Whether row reuse is active.
  bool get hasPool => _pool != null;

  /// Dropped children kept alive at negative slots under
  /// [MzMountPacing.chunkedMountBudget], or dropped by a scroll jump, and
  /// released over the next frames ([MzMountPacer.unmountsPerFrame] per frame),
  /// so unmounting heavy items is spread across frames.
  ///
  /// A parked item whose index is built again is reused with its state:
  /// [parkedAt] holds them by their current index, remapped with the mounted
  /// rows on every structural change, and [parked] all of them (pooled rows
  /// too), oldest first.
  final LinkedHashSet<Element> parked = LinkedHashSet<Element>.identity();
  final Map<int, Element> parkedAt = <int, Element>{};

  // The [Element.slot] the next parked row takes. This package says
  // "item" for a place in the list (a plain item, a header or a footer)
  // and "slot" only for Flutter's [Element.slot]: a mounted row's slot is
  // its item index, a parked row's a negative number from here.
  int _nextParkedSlot = -1;

  /// Deferred rows awaiting promotion, in mount order (visible first).
  final LinkedHashSet<MzRowRecord> pendingPromotion =
      LinkedHashSet<MzRowRecord>();

  /// Whether the current rebuild only releases parked items and promotes
  /// placeholders from the pool ([promotePending]).
  bool releaseOnly = false;

  // Set while [_promoteFromPool] builds an item whose mount pacing already
  // admitted.
  bool _promoting = false;

  // Work waiting for the next frame, as [_kNextLayout], [_kNextRelease]
  // and [_kNextPromotion] bits; nonzero while [_frameTicker] runs.
  int _nextFrameWork = 0;

  // Runs the work of the next frames ([_runNextFrame]) at their start, as
  // an [AnimationController] runs: a [Ticker] of the list's [State]
  // ([RawMzSliver.vsync]), made on first use and disposed with the
  // keeper. It runs while work waits and stops when none does; like every
  // ticker of a [TickerProviderStateMixin], it waits while the
  // [TickerMode] at the list is disabled (an offstage route, a hidden
  // tab).
  Ticker? _frameTicker;

  /// Whether the list gave up pacing and reuse and the keeper keeps no row:
  /// the list lets it go.
  bool get retired =>
      pacer == null &&
      _pool == null &&
      parked.isEmpty &&
      pendingPromotion.isEmpty &&
      _nextFrameWork == 0;

  /// Disposes the frame ticker and clears all pooled, parked, and pending
  /// promotion row references.
  void dispose() {
    _frameTicker?.dispose();
    _frameTicker = null;
    _nextFrameWork = 0;
    _pool?.clear();
    parked.clear();
    parkedAt.clear();
    pendingPromotion.clear();
  }

  /// Follows [newWidget], the list's new configuration after [oldWidget].
  void update(RawMzSliver oldWidget, RawMzSliver newWidget) {
    if (!identical(newWidget.vsync, oldWidget.vsync)) {
      // As AnimationController.resync: the work waiting keeps its frame.
      if (_frameTicker case final old?) {
        _frameTicker = newWidget.vsync.createTicker(_runNextFrame)
          ..absorbTicker(old);
      }
    }
    if (newWidget.list.itemReuse != oldWidget.list.itemReuse) {
      _updatePool(newWidget);
    }
    _updatePacer(newWidget);
  }

  // Follows a new [MzSliver.pacing]: a list that stops pacing
  // fills in its placeholders at once.
  void _updatePacer(RawMzSliver widget) {
    final pacing = widget.list.pacing;
    if (pacing == null) {
      if (pacer == null) return;
      pacer = null;
      pendingPromotion
        ..forEach(_fillPlaceholder)
        ..clear();
      return;
    }
    (pacer ??= MzMountPacer(pacing)).settings = pacing;
  }

  // Follows a new [MzSliver.itemReuse].
  void _updatePool(RawMzSliver widget) {
    final reuse = widget.list.itemReuse;
    if (reuse == null) {
      // Placeholders waiting for a pooled row fill in as without reuse.
      // Pooled rows become parked rows, which unmount over the next frames.
      _pool
        ?..promotions.forEach(_fillPlaceholder)
        ..clear();
      _pool = null;
      return;
    }
    final kept = _pool ??= _ItemPool();
    if (reuse.maxPooled case final max?) kept.trim(max);
  }

  void endLayout() => pacer?.endLayout(filledIn: pendingPromotion.isEmpty);

  /// Lays the list out again in the next frame, for work mount pacing
  /// spreads over frames.
  void layoutNextFrame() => scheduleNextFrame(_kNextLayout);

  // ---- Frames ------------------------------------------------------------

  /// Mount pacing spreads work over frames on purpose: off-screen
  /// relayouts, parked rows to release and placeholders to fill in wait
  /// for the next frame, which the ticker requests; the frame's build and
  /// layout then do the work.
  void scheduleNextFrame(int work) {
    _nextFrameWork |= work;
    final ticker = _frameTicker ??= _list.widget.vsync.createTicker(
      _runNextFrame,
    );
    if (!ticker.isActive) unawaited(ticker.start());
  }

  void _runNextFrame(Duration _) {
    final work = _nextFrameWork;
    _nextFrameWork = 0;
    if (_list.mounted && identical(_list.rowKeeper, this)) {
      // A frame starts: mount pacing's per-frame budget starts over.
      pacer?.endFrame();
      if (work & _kNextPromotion != 0) _promoteNextFrame();
      if (work & _kNextRelease != 0 && _releasable > 0) {
        releaseOnly = true;
        _list.markNeedsBuild();
      }
      if (work & _kNextLayout != 0) _list.renderObject.markNeedsLayout();
      // Placeholders that fill in repaint inside their rows: the list's
      // paint ends the frame they were admitted to.
      if (pacer?.chargedThisFrame ?? false) _list.renderObject.markNeedsPaint();
    }
    if (_nextFrameWork == 0) _frameTicker?.stop();
  }

  // ---- Mount timing ------------------------------------------------------

  /// The clock as the real content of a row starts to mount (a new row, or a
  /// placeholder filling in), or null when its mount is not timed: without
  /// pacing, for a pinned header or footer (not [timed]), or with a count
  /// budget alone.
  ///
  /// [endMount] records it.
  int? startMount({required bool timed}) {
    final pacer = this.pacer;
    if (pacer == null || !timed || !pacer.timesMounts) return null;
    return pacer.now;
  }

  /// Records the mount that [startMount] started at [start]: it counts toward
  /// the mount budget.
  ///
  /// With [MzMountPacing.mountBudgetIncludesLayout], the [row] (a new row, or a
  /// placeholder's that fills in) times its next layout and paint in its own
  /// box ([timeFirstLayoutAndPaint]), so timing adds no widget, element or
  /// render object to a row.
  void endMount(int start, Element? row) {
    final pacer = this.pacer!;
    pacer.recordMount(pacer.now - start);
    if (pacer.timesLayout && row != null) timeFirstLayoutAndPaint(row, pacer);
  }

  // ---- How a row comes back ----------------------------------------------

  /// The one way a kept row comes back, as item [index] builds with no row
  /// mounted for it: the item's own parked row (with its state and focus),
  /// else, when mount pacing lets the item mount, a pooled row of its
  /// [reuseKey].
  ///
  /// Mount pacing may give a new placeholder row instead (the `row`), or leave
  /// the item unbuilt: then null.
  ///
  /// A placeholder never takes a pooled row (the row's content would
  /// unmount under it); it carries the reuse key, so that it can be pooled
  /// once it fills in.
  ({Element? child, MzRowRecord? row, bool unparked, MzRowRecord? reusedFrom})?
  rowFor(int index, Object? reuseKey) {
    // A new item that default pacing leaves unbuilt is settled before
    // reading its item: a list filling in after a jump retries every
    // waiting item each frame.
    MzMountDecision? decision;
    if (_promoting) {
      decision = .mount;
    } else if (parkedAt.isEmpty) {
      decision = _decide(index);
      if (decision == .unbuilt) return null;
    }
    if (parkedAt.remove(index) case final back?) {
      parked.remove(back);
      _pool?.claim(back);
      final row = _list.rows[back]
        ?..parked = false
        ..parkedAt = null;
      _list.rowFocus.takeBack(back);
      return (child: back, row: row, unparked: true, reusedFrom: null);
    }
    decision ??= _decide(index);
    if (decision == .unbuilt) return null;
    if (decision != .mount) {
      final row = MzRowRecord()
        ..deferred = ValueNotifier<bool>(false)
        ..offscreenDeferred = decision == .offscreenPlaceholder;
      pendingPromotion.add(row);
      _schedulePromotion();
      return (child: null, row: row, unparked: false, reusedFrom: null);
    }
    if (_pool case final pool? when reuseKey != null) {
      if (pool.take(reuseKey, _list.rows) case final reused?) {
        _removeParked(reused);
        final from = _list.rows[reused];
        // The notifier goes to the row that reuses the element.
        final deferred = from?.deferred;
        from?.deferred = null;
        return (
          child: reused,
          row: MzRowRecord()..deferred = deferred,
          unparked: false,
          reusedFrom: from,
        );
      }
    }
    return (child: null, row: null, unparked: false, reusedFrom: null);
  }

  // How the new item at [index] mounts: at once without pacing.
  MzMountDecision _decide(int index) {
    final pacer = this.pacer;
    if (pacer == null) return .mount;
    final decision = pacer.decide(
      index,
      _list.renderObject,
      hasPlaceholder: _list.widget.list.pacing?.placeholderBuilder != null,
    );
    if (decision == .unbuilt) scheduleNextFrame(_kNextLayout);
    return decision;
  }

  // ---- How a row leaves --------------------------------------------------

  /// Keeps [child], which item [index] drops (or which left the data, when
  /// [left]): pooled when another item may take it, parked when mount pacing
  /// spreads unmounts over frames.
  ///
  /// Returns false when it unmounts now.
  bool keep(Element child, int index, {bool left = false}) {
    if (_pool case final pool? when _canPool(pool, child)) {
      _free(pool, child, index, left: left);
      return true;
    }
    // A placeholder is cheap to unmount; parking it only queues work.
    // Rows built before pacing/reuse turned on carry no parking wrapper yet.
    if ((pacer?.parksDrops ?? false) &&
        !_list.isPlaceholderChild(child) &&
        _list.rows[child]?.inputs?.rowOf != null) {
      _park(child, index, left: left);
      return true;
    }
    return false;
  }

  // Whether the dropped [child] can be given to another item: a reusable
  // row (real content, not pinned, with a reuse key) that is not kept
  // alive, does not hold the focus, and no drag is moving.
  bool _canPool(_ItemPool pool, Element child) {
    final inputs = _list.rows[child]?.inputs;
    if (inputs?.reuseKey == null ||
        inputs?.rowOf == null ||
        _list.isPlaceholderChild(child)) {
      return false;
    }
    final parentData = child.renderObject?.parentData;
    if (parentData is KeepAliveParentDataMixin && parentData.keepAlive) {
      return false;
    }
    if (_list.widget.reorderEngine?.isDragging ?? false) return false;
    return !identical(pool.focusedRow(_list.rowFocus), child);
  }

  // Takes the dropped [child] off the list, for a build of this scope to
  // reuse: its render object moves to a parked item (out of layout,
  // paint, hit testing and semantics); its wrappers stay as they are.
  // [index] is the index it leaves.
  void _free(_ItemPool pool, Element child, int index, {required bool left}) {
    if (pool.free.isEmpty) {
      // The rows mounted when this scope began dropping rows.
      pool.limit =
          _list.widget.list.itemReuse!.maxPooled ??
          _list.childElements.length + 1;
    }
    final slot = _nextParkedSlot--;
    _list.moveRow(child, slot);
    _addParked(child, _list.rows[child]!, index, left: left);
    pool.free.add(child);
  }

  // Moves [child] to a parked item instead of unmounting it now. Its
  // content widget is reused, so only the thin wrappers update: with
  // reuse, the one that takes the item's nodes out of focus traversal,
  // and the reorder wrapper, which a parked item turns inert. [index] is
  // the index it leaves.
  void _park(Element child, int index, {required bool left}) {
    final row = _list.rows[child]!;
    pendingPromotion.remove(row);
    _list.rowFocus.unfocusWithin(child);
    final slot = _nextParkedSlot--;
    final kept = _wrapParked(child, row.inputs!, slot);
    _addParked(kept, row, index, left: left);
    if (mzSliverCounters case final counters?) counters.rowsParked++;
    scheduleRelease();
  }

  // Records the parked [child] of [row], last built at [index] (none
  // when it [left] the data).
  void _addParked(
    Element child,
    MzRowRecord row,
    int index, {
    required bool left,
  }) {
    row
      ..parked = true
      ..parkedAt = null;
    parked.add(child);
    if (left) return;
    // Another parked row at [index] (rare) loses its index; it still
    // releases as parked.
    _list.rows[parkedAt[index]]?.parkedAt = null;
    parkedAt[index] = child;
    row.parkedAt = index;
  }

  // Forgets the parked [child] (about to unmount, or taken back).
  void _removeParked(Element child) {
    parked.remove(child);
    final row = _list.rows[child];
    if (row == null) return;
    row.parked = false;
    if (row.parkedAt case final at? when identical(parkedAt[at], child)) {
      parkedAt.remove(at);
    }
    row.parkedAt = null;
  }

  // Moves [child] to the parked [slot] with its wrappers in their parked
  // form ([MzSliverElement.wrapItem] with `parked`: its tickers muted,
  // its reorder wrapper inert; the list's traversal policy passes over
  // its nodes);
  // its content is not built again, and without reorder no wrapper inside
  // the row updates.
  Element _wrapParked(Element child, MzRowWrapInputs inputs, int slot) {
    // The reorder wrapper turns inert as its row parks; it sits inside the
    // row, so the row's wrappers update (not its content: the same
    // widget).
    final wrapped = _list.wrapItem(
      inputs.rowOf!(parked: true),
      parked: true,
      reuseKey: inputs.reuseKey,
    );
    return _list.updateRow(child, wrapped, slot)!;
  }

  /// Moves the parked rows to their new indexes ([newIndexOf]); one that left
  /// the data (or left it earlier, and has no index) is found by its key when
  /// it comes back before it is released.
  ///
  /// One that is not found stays parked without an index until it is released.
  void remapParked(int Function(Element row, int old) newIndexOf) {
    if (parked.isEmpty) return;
    parkedAt.clear();
    for (final child in parked) {
      final row = _list.rows[child];
      if (row == null) continue;
      final index = newIndexOf(child, row.parkedAt ?? -1);
      row.parkedAt = null;
      if (index >= 0 && !parkedAt.containsKey(index)) {
        parkedAt[index] = child;
        row.parkedAt = index;
      }
    }
  }

  /// Unmounts the parked children that wait to go: with mount pacing, at
  /// the start of upcoming frames' build phase, up to the pacer's budget
  /// per frame ([MzMountPacer.unmountsPerFrame]), until none remain.
  ///
  /// Spread over frames on purpose: parked items are offstage (not laid
  /// out, painted, hit-tested or in semantics, and focus left them).
  /// Without pacing (only a reuse pool that shrank or went away leaves
  /// rows to release) they all unmount now, in the build that let them go,
  /// as [RenderSliverMultiBoxAdaptor.collectGarbage] removes every child
  /// it no longer needs in the frame.
  void scheduleRelease() {
    if (_releasable == 0) return;
    if (pacer == null) {
      releaseParked();
    } else {
      scheduleNextFrame(_kNextRelease);
    }
  }

  // Parked items waiting to unmount: all but the rows pooled for reuse.
  int get _releasable => parked.length - (_pool?.pooled.length ?? 0);

  void releaseParked() {
    // Counted, not timed: unmounting finishes when the frame finalizes the
    // tree, after this loop. Without a pacer, every one goes.
    final remaining = pacer?.unmountsPerFrame ?? _releasable;
    if (remaining <= 0) return;
    // Pooled rows stay; the others go oldest first.
    final pooled = _pool?.pooled;
    final leaving = <Element>[];
    for (final child in parked) {
      if (pooled != null && pooled.contains(child)) continue;
      leaving.add(child);
      if (leaving.length >= remaining) break;
    }
    for (final child in leaving) {
      _removeParked(child);
      _list.unmountChild(child, child.slot);
    }
    scheduleRelease();
  }

  /// Unmounts every parked and pooled row immediately, e.g. when the list's
  /// reorder engine changes and retained wrappers would otherwise stay bound
  /// to a disposed engine.
  void releaseAll() {
    _pool?.clearRetained();
    if (parked.isEmpty) return;
    final leaving = parked.toList(growable: false);
    for (final child in leaving) {
      _removeParked(child);
      _list.unmountChild(child, child.slot);
    }
  }

  /// Ends a build scope: rows it dropped that no build took are pooled
  /// while the pool has room, and leave as without reuse otherwise.
  void endScope() {
    final pool = _pool;
    if (pool == null) return;
    pool.endScope();
    final free = pool.free;
    if (free.isEmpty) return;
    var room = pool.limit - pool.pooled.length;
    var evictLeft = pool.limit > 0
        ? (pool.pooled.length < pool.limit ? pool.pooled.length : pool.limit)
        : 0;
    final parks = pacer?.parksDrops ?? false;
    for (final child in free) {
      final key = _list.rows[child]!.inputs!.reuseKey!;
      if (room <= 0 &&
          evictLeft > 0 &&
          pool.pooled.isNotEmpty &&
          _list.rows[pool.pooled.first]?.inputs?.reuseKey != key) {
        final oldest = pool.pooled.first;
        pool.claim(oldest);
        if (!parks) {
          _removeParked(oldest);
          _list.unmountChild(oldest, oldest.slot);
        }
        room++;
        evictLeft--;
      }
      if (room > 0 || parks) {
        _wrapParked(child, _list.rows[child]!.inputs!, child.slot! as int);
        if (mzSliverCounters case final counters?) counters.rowsParked++;
        if (room > 0) {
          room--;
          pool.add(child, key);
        }
      } else {
        _removeParked(child);
        _list.unmountChild(child, child.slot);
      }
    }
    free.clear();
    scheduleRelease();
  }

  /// Forgets [child], which the framework took from the list (a global
  /// key moved it).
  void forgetChild(Element child) {
    _pool?.claim(child);
    if (_list.rows[child]?.parked ?? false) _removeParked(child);
  }

  /// Forgets what was kept for [row], which leaves the list.
  void forget(MzRowRecord row) {
    _pool?.promotions.remove(row);
    pendingPromotion.remove(row);
  }

  // ---- Placeholders ------------------------------------------------------

  /// Mounts the real content of the deferred placeholder at [index] now.
  void promote(int index) {
    final child = _list.childElements[index];
    final row = child == null ? null : _list.rows[child];
    if (row == null) return;
    row.offscreenDeferred = false;
    pendingPromotion.remove(row);
    pacer?.chargeMount();
    if (_promoteFromPool(index)) return;
    _fillPlaceholder(row);
    _list.createChild(index);
  }

  // Shows the real content of the placeholder of [row] in its own
  // element: the content mounts under it.
  void _fillPlaceholder(MzRowRecord row) {
    final deferred = row.deferred;
    if (deferred == null || deferred.value) return;
    deferred.value = true;
    if (mzSliverCounters case final counters?) counters.rowsMounted++;
  }

  // Promotes pending placeholders at the start of upcoming frames, up to
  // the mount budget per frame, until none remain. While the user keeps
  // jumping (a scrollbar drag), promotion waits: those items are about to
  // be replaced.
  //
  // Mount pacing on purpose: during a scrollbar jump, or where the list's
  // settings ask for it, the data's placeholders (or the list's skeleton)
  // stand in meanwhile.
  void _schedulePromotion() {
    if (pendingPromotion.isEmpty) {
      pacer?.filledIn();
      return;
    }
    scheduleNextFrame(_kNextPromotion);
  }

  // Promotes pending placeholders at the start of a frame, while its
  // mount budget admits them.
  void _promoteNextFrame() {
    // A jump the user made since the last layout replaces these items in
    // this frame's layout: promoting them now is wasted work. Without
    // pacing (it was turned off), they all fill in.
    final pacer = this.pacer;
    if (pacer != null &&
        !_list.renderObject.jumpedLastLayout &&
        !_list.renderObject.userJumpPending) {
      // With pooled rows to give, the placeholders are replaced in this
      // frame's build ([_promoteFromPool]), not filled in here.
      final pool = _pool;
      final promotions = pool != null && pool.pooled.isNotEmpty
          ? pool.promotions
          : null;
      while (pendingPromotion.isNotEmpty && pacer.admit()) {
        final row = pendingPromotion.first;
        pendingPromotion.remove(row);
        if (promotions != null) {
          promotions.add(row);
        } else {
          _fillPlaceholder(row);
        }
      }
      if (promotions != null && promotions.isNotEmpty) {
        releaseOnly = true;
        _list.markNeedsBuild();
      }
    }
    _schedulePromotion();
  }

  // Replaces the placeholder at [index], which pacing just admitted, with
  // a pooled row of its reuse key, if there is one: the placeholder (a
  // few widgets) unmounts and the pooled row is pointed at the item, as
  // a row coming into view takes one. Without reuse, or with no such row,
  // returns false and changes nothing.
  //
  // A placeholder never takes a pooled row while it is one (the row's
  // content would unmount under it); its content comes from the pool
  // once it fills in, so the rows of a jump the user makes (a scrollbar
  // drag) and of the scroll after it are reused too.
  bool _promoteFromPool(int index) {
    final pool = _pool;
    final placeholder = _list.childElements[index];
    if (pool == null || placeholder == null || _list.isStale(index)) {
      return false;
    }
    final reuseKey = _list.reuseKeyAt(index);
    if (reuseKey == null || !pool.has(reuseKey, _list.rows)) return false;
    _list.childElements.remove(index);
    // Releases the placeholder's bookkeeping: the item builds as a row
    // with real content.
    _list.unmountChild(placeholder, index);
    _promoting = true;
    try {
      _list.createChild(index);
    } finally {
      _promoting = false;
    }
    return true;
  }

  /// Fills in the placeholders that pacing admitted at the start of this
  /// frame ([_schedulePromotion]): from the pool while it has rows of
  /// their kind, else in their own elements.
  void promotePending() {
    final pool = _pool;
    if (pool == null || pool.promotions.isEmpty) return;
    final indices = <int>[];
    _list.childElements.forEach((index, child) {
      if (pool.promotions.remove(_list.rows[child])) indices.add(index);
    });
    // Any not on the list (none are, since dropping an item releases it)
    // fill in as before.
    pool.promotions
      ..forEach(_fillPlaceholder)
      ..clear();
    for (final index in indices) {
      if (!_promoteFromPool(index)) {
        _fillPlaceholder(_list.rows[_list.childElements[index]]!);
      }
    }
    endScope();
  }

  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    properties
      ..add(IntProperty('pooled items', _pool?.pooled.length))
      ..add(
        IntProperty(
          'pending promotions',
          pendingPromotion.length,
          defaultValue: 0,
        ),
      );
    pacer?.debugFillProperties(properties);
  }
}

// The rows a list with [MzSliver.itemReuse] keeps for reuse.
//
// Rows a build scope drops wait in [free] (parked, wrappers as built)
// for the scope's builds; at its end the rest are [pooled] (parked, and
// kept from release) while there is room.
class _ItemPool {
  /// Rows dropped in the current build scope, most recent last.
  final List<Element> free = <Element>[];

  /// Parked rows kept for reuse.
  final Set<Element> pooled = <Element>{};

  // [pooled] by reuse key, most recent last.
  final Map<Object, List<Element>> _byKey = <Object, List<Element>>{};

  /// The most rows [pooled] may hold at the end of this scope.
  int limit = 0;

  /// Placeholder rows admitted to fill in this frame, to replace with
  /// pooled rows in its build.
  final Set<MzRowRecord> promotions = <MzRowRecord>{};

  // The row holding the primary focus, found once per build scope.
  Element? _focused;
  bool _focusFound = false;

  void add(Element child, Object reuseKey) {
    pooled.add(child);
    (_byKey[reuseKey] ??= <Element>[]).add(child);
  }

  /// Takes a row of [reuseKey]: the last one dropped in this scope, else
  /// the last one pooled.
  Element? take(Object reuseKey, Map<Element, MzRowRecord> rows) {
    for (var i = free.length - 1; i >= 0; i--) {
      final child = free[i];
      if (rows[child]?.inputs?.reuseKey == reuseKey) return free.removeAt(i);
    }
    final pooledRows = _byKey[reuseKey];
    if (pooledRows == null || pooledRows.isEmpty) return null;
    final child = pooledRows.removeLast();
    if (pooledRows.isEmpty) _byKey.remove(reuseKey);
    pooled.remove(child);
    return child;
  }

  /// Returns whether [take] would find a row of [reuseKey].
  bool has(Object reuseKey, Map<Element, MzRowRecord> rows) {
    if (_byKey[reuseKey]?.isNotEmpty ?? false) return true;
    for (final child in free) {
      if (rows[child]?.inputs?.reuseKey == reuseKey) return true;
    }
    return false;
  }

  /// Takes [child] out of the pool, if there: its own index is back, or it
  /// unmounts.
  void claim(Element child) {
    if (pooled.remove(child)) {
      Object? emptyKey;
      for (final MapEntry(:key, value: rows) in _byKey.entries) {
        if (rows.remove(child)) {
          if (rows.isEmpty) emptyKey = key;
          break;
        }
      }
      if (emptyKey != null) _byKey.remove(emptyKey);
    } else if (free.isNotEmpty) {
      free.remove(child);
    }
  }

  /// Leaves at most [max] rows pooled; the others are parked rows, which
  /// unmount over the next frames.
  void trim(int max) {
    _byKey.removeWhere((_, rows) {
      while (pooled.length > max && rows.isNotEmpty) {
        pooled.remove(rows.removeAt(0));
      }
      return rows.isEmpty;
    });
  }

  /// The row of the list that holds the primary focus, if one does.
  Element? focusedRow(MzRowFocus focus) {
    if (_focusFound) return _focused;
    _focusFound = true;
    return _focused = focus.itemOf(FocusManager.instance.primaryFocus?.context);
  }

  void endScope() {
    _focusFound = false;
    _focused = null;
  }

  /// Drops all retained rows (leaving pending placeholder promotions intact).
  void clearRetained() {
    free.clear();
    pooled.clear();
    _byKey.clear();
    endScope();
  }

  void clear() {
    clearRetained();
    promotions.clear();
  }
}

/// The key of a reusable item's wrappers: equal for every item of one reuse key
/// ([MzSliverItemReuse.reuseKeyOf]), so a row built for one item updates into
/// another.
///
/// Its own type, so it never equals an app's key.
@immutable
@internal
class MzReuseKey extends LocalKey {
  const MzReuseKey(this.value);

  final Object value;

  @override
  bool operator ==(Object other) => other is MzReuseKey && other.value == value;

  @override
  int get hashCode => Object.hash(MzReuseKey, value);
}

// [MzRowKeeper._nextFrameWork] bits.
const int _kNextLayout = 1;
const int _kNextRelease = 2;
const int _kNextPromotion = 4;

/// An item's placeholder while mount pacing defers its content, and its content
/// once [ready] turns true, like a [ValueListenableBuilder] of [ready] (an
/// element that listens, with no [State]).
///
/// The build that swaps the placeholder for the content is timed for the pacing
/// budget ([MzRowKeeper.startMount]).
@internal
class MzFillIn extends Widget {
  const MzFillIn({
    required this.ready,
    super.key,
    required this.list,
    required this.timed,
    required this.builder,
  });

  /// Whether the item shows its content rather than its placeholder.
  final ValueListenable<bool> ready;

  /// The list the item is in.
  final MzSliverElement list;

  /// Whether the content's mount counts (an item, not a pinned header or
  /// footer).
  final bool timed;

  /// Builds the placeholder (`false`) or the content (`true`).
  final Widget Function(BuildContext context, {required bool ready}) builder;

  @override
  Element createElement() => _MzFillInElement(this);
}

class _MzFillInElement extends ComponentElement {
  _MzFillInElement(MzFillIn super.widget);

  MzFillIn get _fillIn => widget as MzFillIn;

  // What the last build showed: the content (true) or the placeholder;
  // null before the first build.
  bool? _shown;

  @override
  void mount(Element? parent, Object? newSlot) {
    _fillIn.ready.addListener(markNeedsBuild);
    super.mount(parent, newSlot);
  }

  @override
  void update(MzFillIn newWidget) {
    final old = _fillIn.ready;
    super.update(newWidget);
    if (!identical(old, newWidget.ready)) {
      old.removeListener(markNeedsBuild);
      newWidget.ready.addListener(markNeedsBuild);
    }
    rebuild(force: true);
  }

  @override
  void unmount() {
    _fillIn.ready.removeListener(markNeedsBuild);
    super.unmount();
  }

  @override
  Widget build() => _fillIn.builder(this, ready: _shown = _fillIn.ready.value);

  @override
  void performRebuild() {
    // Times the build that mounts the content: `ready` turned true.
    if ((_shown ?? true) || !_fillIn.ready.value) {
      super.performRebuild();
      return;
    }
    final keeper = _fillIn.list.rowKeeper;
    final start = keeper?.startMount(timed: _fillIn.timed);
    super.performRebuild();
    if (start != null) keeper!.endMount(start, this);
  }
}
