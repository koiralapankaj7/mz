/// @docImport 'package:mz_slivers/src/data/mz_sliver_child_delegate.dart';
/// @docImport 'package:mz_slivers/src/widgets/item_focus.dart';
library;

import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_slivers/src/data/mz_sliver_child_delegate.dart';
import 'package:mz_slivers/src/data/mz_sliver_item_kind.dart';
import 'package:mz_slivers/src/debug.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';
import 'package:mz_slivers/src/reorder/reorderable_item.dart';
import 'package:mz_slivers/src/widgets/focus_hand_off.dart';
import 'package:mz_slivers/src/widgets/item_focus.dart';
import 'package:mz_slivers/src/widgets/row_keeper.dart';
import 'package:mz_slivers/src/widgets/sliver.dart';

// ============================================================================
// Element — owns the child element pool
// ============================================================================

/// Element for the internal `RawMzSliver` widget, in the shape of
/// [SliverMultiBoxAdaptorElement]: its mounted rows in a [SplayTreeMap] by
/// item index ([_childElements], whose slot is the index), built by
/// [createChild] and dropped by [removeChild] as the render object asks
/// through [MzSliverChildManager] (chiefly [batchUpdate] and [ensureBuilt],
/// between [beginLayout] and [endLayout]), with keep-alive through
/// [AutomaticKeepAlive]. A data update re-points the mounted rows by key,
/// as [SliverMultiBoxAdaptorElement.performRebuild] does.
///
/// Parking, row reuse and mount pacing are one opt-in strategy object,
/// [MzRowKeeper], made only with [MzSliver.pacing] or
/// [MzSliver.itemReuse]; without them a row leaves in the layout that
/// drops it.
@internal
class MzSliverElement extends RenderObjectElement
    implements MzSliverChildManager {
  /// Creates the element for [widget].
  MzSliverElement(RawMzSliver super.widget) {
    rowKeeper = MzRowKeeper.of(this, widget);
  }

  /// The rows the list keeps out of view: parked, pooled for reuse or
  /// waiting as placeholders ([MzRowKeeper]). Null, and never made,
  /// without [MzSliver.pacing] and [MzSliver.itemReuse].
  MzRowKeeper? rowKeeper;

  @override
  RawMzSliver get widget => super.widget as RawMzSliver;

  @override
  RenderMzSliver get renderObject => super.renderObject as RenderMzSliver;

  /// Live element per built item index. `SplayTreeMap` keeps iteration in
  /// item-index order without per-update sorts.
  final SplayTreeMap<int, Element> _childElements =
      SplayTreeMap<int, Element>();

  /// Slot and element for the optional reorder [OverlayPortal] host mounted
  /// while [RawMzSliver.reorderEngine] is present.
  static const Object _proxyPortalSlot = Object();
  Element? _proxyPortal;

  void _syncProxyPortal() {
    final engine = widget.reorderEngine;
    _proxyPortal = updateChild(
      _proxyPortal,
      engine?.buildProxyPortal(),
      _proxyPortalSlot,
    );
  }

  @override
  void mount(Element? parent, Object? newSlot) {
    super.mount(parent, newSlot);
    _syncProxyPortal();
  }

  /// [_childElements], for the row keeper.
  SplayTreeMap<int, Element> get childElements => _childElements;

  /// What the list keeps for each row element, mounted or parked: its
  /// identity (the key it built with), content, placeholder state and
  /// wrapper inputs. Elements are the identity of mounted and parked rows,
  /// as in Flutter's `SliverMultiBoxAdaptorElement`.
  final Map<Element, MzRowRecord> rows =
      HashMap<Element, MzRowRecord>.identity();

  /// True while [performRebuild] re-applies a new data source to mounted
  /// items — the only time unchanged revisions may reuse built content.
  /// Rebuilds triggered by inherited dependencies always build fresh.
  bool _reusingContent = false;

  /// What happens to the focus of a row that parks or scrolls out: it
  /// goes back to its scope.
  late final MzRowFocus rowFocus = MzRowFocus(this);

  /// Where the focus goes when a data update removes the row that holds
  /// it ([MzSliverFocus.moveFocusOnRemove]): made the first time it does,
  /// never for a list that does not ask for it.
  MzFocusHandOff? _handOff;

  @override
  bool get pacesVisible => rowKeeper?.pacer?.pacesVisible ?? false;

  @override
  int? get staleRelayoutBudget => rowKeeper?.pacer?.relayoutsPerFrame;

  @override
  void beginLayout({
    required bool firstLayout,
    required bool jumping,
    required bool programmaticJump,
  }) {
    _handOff?.beginLayout();
    // Without pacing every item mounts in the layout that needs it.
    rowKeeper?.pacer?.beginLayout(
      firstLayout: firstLayout,
      jumping: jumping,
      programmaticJump: programmaticJump,
    );
  }

  @override
  void refreshItemWiring() {
    final engine = widget.reorderEngine;
    if (engine == null) return;
    owner!.buildScope(this, () {
      engine.refreshItemWiring();
      _syncProxyPortal();
    });
  }

  @override
  void endLayout() {
    _handOff?.endLayout();
    rowKeeper?.endLayout();
  }

  @override
  void didPaint() => rowKeeper?.pacer?.endFrame();

  @override
  void layoutNextFrame() => (rowKeeper ??= MzRowKeeper(this)).layoutNextFrame();

  bool _remapChildren = false;

  /// Whether the data update in progress kept every setting the item
  /// wrappers read, so an item whose content is reused can keep its element.
  bool _wrapUnchanged = false;

  /// Whether the update in progress replaced or toggled
  /// [RawMzSliver.reorderEngine], so rows built under the old engine must
  /// unmount immediately rather than staying parked, pooled, or lazily stale.
  bool _engineChanged = false;

  /// Whether the mounted item at [index] can stay as it is through a data
  /// update: same item, same place, real content whose revision is
  /// unchanged. Skips rebuilding its wrappers, which would otherwise run
  /// for every mounted item on every update.
  bool _keepsMounted(int index) {
    if (!_wrapUnchanged) return false;
    final child = _childElements[index];
    if (child == null || child.dirty || child.slot != index) return false;
    final row = rows[child];
    final inputs = row?.inputs;
    if (row == null ||
        inputs == null ||
        inputs.index != index ||
        !row.matched ||
        row.offscreenDeferred) {
      return false;
    }
    final hasPool = rowKeeper?.hasPool ?? false;
    if (row.deferred case final deferred? when !hasPool || !deferred.value) {
      return false;
    }
    final revision = widget.data.revisionOf(index);
    row.readRevision = (data: _dataStamp, revision: revision);
    final built = row.content;
    if (revision == null || built == null || built.revision != revision) {
      return false;
    }
    if (inputs.reuseKey != (hasPool ? reuseKeyAt(index) : null)) return false;
    ensureItemRead(index);
    // The same row at the same index: its wrappers read only its kind and
    // declared extent.
    return renderObject.kindOf(index) == inputs.itemKind &&
        renderObject.index.declaredExtentAt(index) == inputs.extent &&
        _reorderKeeps(index);
  }

  /// Reads [index] into `renderObject.compiledIndex` if still unread.
  void ensureItemRead(int index) {
    final compiled = renderObject.compiledIndex;
    if (compiled.hasUnread &&
        index >= 0 &&
        index < renderObject.itemCount &&
        !compiled.isRead(index)) {
      renderObject.readItems(index, index);
    }
  }

  /// Whether the reorder wrapper of the item at [index], which a data
  /// update keeps, can stay as built.
  ///
  /// While a drag runs, the wrappers rebuild with the data as before. Else
  /// the wrapper checks what it builds from the new data (its move actions
  /// read the draggable bounds and the drop callbacks) and rebuilds only
  /// when that changed.
  bool _reorderKeeps(int index) {
    final engine = widget.reorderEngine;
    if (engine == null) return true;
    return !engine.isDragging && engine.didKeepItem(index, renderObject);
  }

  /// Whether a setting that [createChild] and [wrapItem] build into each
  /// mounted item differs between [a] and [b].
  static bool _wrapSettingsChanged(RawMzSliver a, RawMzSliver b) =>
      a.list.addAutomaticKeepAlives != b.list.addAutomaticKeepAlives ||
      a.list.addRepaintBoundaries != b.list.addRepaintBoundaries ||
      a.list.addSemanticIndexes != b.list.addSemanticIndexes ||
      a.list.addTickerModes != b.list.addTickerModes ||
      a.list.semanticIndexOffset != b.list.semanticIndexOffset ||
      a.list.semanticIndexCallback != b.list.semanticIndexCallback ||
      a.list.focus.addTraversalOrders != b.list.focus.addTraversalOrders ||
      (a.list.pacing == null) != (b.list.pacing == null) ||
      (a.list.itemReuse == null) != (b.list.itemReuse == null) ||
      // Gaining or losing [MzSliver.reorder] changes the rows' widget type:
      // they mount again.
      !identical(a.reorderEngine, b.reorderEngine);

  /// Moves with each new data object the element is given: what a row
  /// record read or built for one data ([MzRowRecord.check],
  /// [MzRowRecord.readRevision]) holds this stamp, not the data, so a
  /// record keeps no old delegate (and its rows) alive.
  int _dataStamp = 0;

  /// Moves with each new data version ([MzSliverChildDelegate.dataVersion],
  /// or each new data object without one), read where the key lookup asks
  /// ([_versionNow]): its answers ([MzRowRecord.found]) hold the stamp,
  /// so a version that comes back (A, B, A) asks again.
  int _versionStamp = 0;

  /// The data version the stamp was last moved for.
  Object? _version;

  void _syncVersion(MzSliverChildDelegate data) {
    final version = data.dataVersion ?? data;
    if (version != _version) {
      _version = version;
      _versionStamp++;
    }
  }

  /// [_versionStamp] for the data now.
  int get _versionNow {
    _syncVersion(widget.data);
    return _versionStamp;
  }

  /// Indices freshly mounted by [mountItemForFocus] during [performRebuild],
  /// so the rebuild pass does not immediately build them a second time.
  Set<int>? _focusMounted;

  @override
  void update(RawMzSliver newWidget) {
    final oldWidget = widget;
    rowKeeper?.releaseOnly = false;
    // What the rows read or built for the old data is stale before the
    // update rebuilds any of them. Also advance _version so an old delegate
    // (and its backing list) is never retained after switching delegates.
    if (!identical(oldWidget.data, newWidget.data)) {
      _dataStamp++;
      _syncVersion(newWidget.data);
    }
    // Rows this update and the layout after it drop leave at once (a
    // filter, a collapsed section, a layout swap).
    super.update(newWidget);
    final keeper = rowKeeper ??= MzRowKeeper.of(this, newWidget);
    if (keeper != null) {
      keeper.update(oldWidget, newWidget);
      if (!identical(oldWidget.data, newWidget.data) ||
          oldWidget.layout.runtimeType != newWidget.layout.runtimeType ||
          newWidget.layout.shouldRelayout(oldWidget.layout)) {
        keeper.pacer?.dataUpdated();
      }
    }
    final oldData = oldWidget.data;
    final newData = newWidget.data;
    // A new structure (no held version) may have moved the rows: the
    // mounted ones follow their keys, as in
    // SliverMultiBoxAdaptorElement.performRebuild.
    _remapChildren = newData.structureChanged(oldData);
    // A fresh presentation delegate may capture new row content or sizing
    // even when its structural version is unchanged, and a new wrapper
    // setting changes what every mounted item is wrapped in (as
    // SliverMultiBoxAdaptorElement.update rebuilds its children for a new
    // delegate). Only mounted children rebuild.
    final wrapChanged = _wrapSettingsChanged(oldWidget, newWidget);
    final engineChanged = !identical(
      oldWidget.reorderEngine,
      newWidget.reorderEngine,
    );
    if (engineChanged) {
      // Parked and pooled rows hold MzReorderableItem bound to the old engine
      // (or MzItemRow when reorder turns on); unmount them before rebuilding.
      keeper?.releaseAll();
    }
    _syncProxyPortal();
    if (wrapChanged || !identical(oldWidget.data, newWidget.data)) {
      // With a semantic index callback, the content decides the index, so
      // every item builds it.
      _wrapUnchanged = !wrapChanged && newWidget.semanticIndexCallback == null;
      _engineChanged = engineChanged;
      renderObject.markNeedsLayout();
      try {
        performRebuild();
      } finally {
        _wrapUnchanged = _engineChanged = false;
      }
    }
    // A pending release-only rebuild was just cancelled: promote its
    // placeholders now and reschedule its releases. A list that gave up
    // pacing and reuse lets the keeper go once it keeps no row.
    if (rowKeeper case final keeper?) {
      keeper
        ..promotePending()
        ..scheduleRelease();
      if (keeper.retired) {
        keeper.dispose();
        rowKeeper = null;
      }
    }
    // Turning reorder on or off ([MzReorderConfig.enabled]) does not
    // trigger `performRebuild` either: the engine refreshes the mounted
    // `MzReorderableItem`s, each with its own `setState`.
  }

  @override
  void performRebuild() {
    final keeper = rowKeeper;
    final releaseOnly = keeper?.releaseOnly ?? false;
    keeper?.releaseOnly = false;
    super.performRebuild();
    if (releaseOnly) {
      keeper!
        ..promotePending()
        ..releaseParked();
      return;
    }
    // Moved items wait for the layout to rebuild them ([isStale]).
    var lazy = false;
    if (_remapChildren) {
      _remapChildren = false;
      final entries = _childElements.entries.toList(growable: false);
      final newIndexOf = _newIndexOf();
      // Parked rows first: the rows this update drops park at their old
      // indexes below.
      keeper?.remapParked(newIndexOf);
      final remapped = SplayTreeMap<int, Element>();
      // The item that holds the focus, looked up (while it is still
      // mounted) at the first row that leaves, and its place in [entries]
      // if it leaves.
      ({Element item, FocusNode parent})? focus;
      var focusLooked = false;
      int? focusLeft;
      final newIndices = List<int>.filled(entries.length, -1);
      // Rows found by their key or the edit claim their index first; a row
      // that stays at its index without a key (Flutter's rule: unkeyed,
      // or a placeholder that has not built) takes it only when it is
      // free.
      final byIndex = <int>[];
      for (var i = 0; i < entries.length; i++) {
        final entry = entries[i];
        final index = newIndexOf(entry.value, entry.key);
        if (index < 0) continue;
        if (rows[entry.value]?.matched == false) {
          byIndex.add(i);
          newIndices[i] = index;
          continue;
        }
        // Two keyed rows claiming one index (a wrong key lookup): the first
        // keeps it.
        assert(
          !remapped.containsKey(index),
          'MzSliver: two mounted rows map to index $index. '
          'findChildIndexCallback must return the index of each key.',
        );
        if (remapped.containsKey(index)) continue;
        newIndices[i] = index;
        remapped[index] = entry.value;
      }
      for (final i in byIndex) {
        final index = newIndices[i];
        if (remapped.containsKey(index)) {
          newIndices[i] = -1;
        } else {
          remapped[index] = entries[i].value;
        }
      }
      for (var i = 0; i < entries.length; i++) {
        final entry = entries[i];
        final index = newIndices[i];
        // A row that stays moves to its new item when it builds there, or
        // when the layout leaves it as built ([_markStale]).
        if (index >= 0) continue;
        if (!focusLooked && widget.list.focus.moveFocusOnRemove) {
          focusLooked = true;
          focus = (_handOff ??= MzFocusHandOff(this)).focusedItem();
        }
        if (identical(focus?.item, entry.value)) focusLeft = i;
        // It left the data: parked, it has no index to come back to.
        removeChild(entry.key, left: true);
      }
      _childElements
        ..clear()
        ..addAll(remapped);
      if (focusLeft != null) {
        _focusMounted = <int>{};
        _handOff!.handOn(entries, newIndices, focusLeft, focus!.parent);
      }
      lazy = renderObject.attached && !_engineChanged;
    }
    _reusingContent = true;
    try {
      final keys = _childElements.keys.toList(growable: false);
      if (renderObject.compiledIndex.hasUnread && keys.isNotEmpty) {
        final count = widget.data.childCount;
        var start = -1;
        var end = -1;
        for (final i in keys) {
          if (i >= count || (lazy && _moved(i))) continue;
          if (start < 0 || i > end + 1) {
            if (start >= 0) renderObject.readItems(start, end);
            start = i;
          }
          end = i;
        }
        if (start >= 0) renderObject.readItems(start, end);
      }
      final freshlyMounted = _focusMounted;
      for (final index in keys) {
        if (freshlyMounted?.contains(index) ?? false) continue;
        if (index >= widget.data.childCount) {
          removeChild(index);
        } else if (!_keepsMounted(index)) {
          lazy && _moved(index) ? _markStale(index) : createChild(index);
        }
      }
    } finally {
      _focusMounted = null;
      _reusingContent = false;
    }
    // A data update can preempt a scheduled release-only rebuild.
    keeper
      ?..endScope()
      ..scheduleRelease();
  }

  /// Where each row element at its old index goes after a structural
  /// change, -1 when it leaves (spec B.3): through its key
  /// ([MzRowRecord.key], the key its content last built with) and the
  /// data's key lookup; else its index stays, as in
  /// `SliverMultiBoxAdaptorElement.performRebuild`
  /// (`findIndexByKey(key) ?? index`). A keyed mounted row the lookup
  /// answers null for leaves after all when the data builds another key
  /// there ([_keepsAt], `updateChild`'s [Widget.canUpdate]); a row without
  /// a key or without a lookup is whatever the data builds at its index
  /// (its content mounts again for another key).
  int Function(Element row, int old) _newIndexOf() {
    final data = widget.data;
    final count = data.childCount;
    final lookup = data.findChildIndexCallback;
    return (element, old) {
      final row = rows[element];
      final key = row?.key;
      if (key != null && lookup != null) {
        if (_lookUp(row!, key) case final found?) {
          row.matched = found >= 0;
          return found < count ? found : -1;
        }
        // Parked rows are not the list's children: one its key does not
        // find has no index to come back to.
        if (row.parked || old < 0) return -1;
        // Not found by its key: it stays at its index while the data
        // builds its key there.
        if (old < count && _keepsAt(row, old)) {
          row.matched = true;
          return old;
        }
        row.check = null;
        return -1;
      }
      if (old < 0) return -1;
      // Unkeyed: the row at this index is whatever the data says now.
      row?.matched = false;
      return old < count ? old : -1;
    };
  }

  /// Whether the mounted item at [index] was built at another index (a
  /// data update moved it). Headers and footers too: the layout rebuilds
  /// the pinned items it keeps alive and drops the others unbuilt.
  bool _moved(int index) {
    final child = _childElements[index];
    final inputs = child == null ? null : rows[child]?.inputs;
    return inputs != null && (inputs.index != index || child!.slot != index);
  }

  /// Leaves the moved item at [index] as built until the layout keeps it
  /// ([isStale]); only its render object moves to the new index now.
  void _markStale(int index) {
    final child = _childElements[index]!;
    final row = rows[child]!;
    if (row.inputs case final inputs? when inputs.index >= 0) {
      row.inputs = (
        rowOf: inputs.rowOf,
        itemKind: inputs.itemKind,
        index: -1,
        reuseKey: inputs.reuseKey,
        extent: inputs.extent,
      );
    }
    // An earlier update may have moved it here already, and the layout
    // left it as built (kept alive outside the cache area).
    if (child.slot != index) updateSlotForChild(child, index);
  }

  /// Whether the mounted item at [index] still shows what it built at its
  /// previous index: the layout rebuilds it if it keeps it.
  @override
  bool isStale(int index) {
    final child = _childElements[index];
    return child != null && (rows[child]?.stale ?? false);
  }

  @override
  void unmount() {
    rowKeeper?.dispose();
    rowKeeper = null;
    _proxyPortal = null;
    _childElements.clear();
    rowFocus.clear();
    _handOff?.release();
    _handOff = _version = null;
    rows
      ..values.forEach((row) => row.dispose())
      ..clear();
    super.unmount();
  }

  // -------------- API used by the render object --------------

  /// `true` if item [index] is currently mounted as a child element.
  @override
  bool isBuilt(int index) => _childElements.containsKey(index);

  @override
  Key? mountedKeyOf(int index) {
    final child = _childElements[index];
    return child == null ? null : rows[child]?.key;
  }

  @override
  int? indexOfMountedKey(int index) {
    final child = _childElements[index];
    final row = child == null ? null : rows[child];
    final key = row?.key;
    return key == null || widget.data.findChildIndexCallback == null
        ? null
        : _lookUp(row!, key);
  }

  /// Where the data's key lookup ([MzSliverChildDelegate
  /// .findChildIndexCallback], as `SliverMultiBoxAdaptorElement
  /// .performRebuild` asks it once per child) finds [key], the key of
  /// [row]: asked once per row and data version, for the remap and the
  /// layout's measurements alike ([indexOfMountedKey]). The answer is the
  /// data version's ([MzSliverChildDelegate.dataVersion], or the delegate
  /// itself without one): another version asks again.
  int? _lookUp(MzRowRecord row, Key key) {
    final version = _versionNow;
    if (row.found case final found?
        when found.version == version && found.key == key) {
      return found.index;
    }
    final index = widget.data.findChildIndexCallback!(key);
    row.found = (version: version, key: key, index: index);
    return index;
  }

  @override
  bool keepsRowAt(int index) {
    final child = _childElements[index];
    final row = child == null ? null : rows[child];
    return row != null &&
        row.key != null &&
        !row.parked &&
        index < widget.data.childCount &&
        _keepsAt(row, index);
  }

  /// Whether the keyed mounted [row] at [index], which the data's key
  /// lookup did not place, stays there: the widget the data builds at
  /// [index] has the row's key, so it updates the row's content, as
  /// `updateChild` keeps a child whose new widget can update it
  /// ([Widget.canUpdate]; a widget of another type with the same key
  /// mounts again under the row). Builds that widget once per data, for
  /// the layout's measurements and the drag ([keepsRowAt]) and the
  /// element's remap alike; the row's next content build takes it
  /// ([_buildContent]), so a row that stays costs no extra build.
  bool _keepsAt(MzRowRecord row, int index) {
    final data = widget.data;
    if (row.check case final check?
        when check.data == _dataStamp && check.index == index) {
      return check.keeps;
    }
    final context = row.builtIn;
    var keeps = false;
    Widget? built;
    if (context != null && context.mounted) {
      try {
        built = data.build(context, index);
        keeps = built.key == row.key;
      } on Object catch (exception, stack) {
        // Reported as SliverChildBuilderDelegate.build reports a builder
        // that throws; its ErrorWidget has no key, so the row left.
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: exception,
            stack: stack,
            library: 'mz_slivers',
            context: ErrorDescription('building the row at index $index'),
          ),
        );
        built = null;
      }
      if (mzSliverCounters case final counters?) counters.rowsBuilt++;
    }
    row.check = (data: _dataStamp, index: index, widget: built, keeps: keeps);
    return keeps;
  }

  /// Performs a batch of build / drop operations inside a single
  /// `buildScope`.
  ///
  /// Much cheaper than calling [ensureBuilt] once per item
  /// because `buildScope` has a fixed setup/teardown cost per call.
  /// Pinned drops are filtered out by the render object upstream.
  @override
  void batchUpdate({
    Iterable<int> builds = const <int>[],
    Iterable<int> drops = const <int>[],
    Iterable<int> promotions = const <int>[],
  }) {
    if (builds.isEmpty && drops.isEmpty && promotions.isEmpty) return;
    owner!.buildScope(this, () {
      // An item that scrolls out with the focus gives it up to its scope, as
      // a parked one does: unmounted with it, the focus went back to the
      // scope's last focused node still mounted (an older row, as if the
      // user moved there). The focused item is looked up once.
      var focused = drops.isEmpty ? null : rowFocus.scrollingFocus();
      for (final index in drops) {
        if (focused != null && identical(_childElements[index], focused)) {
          FocusManager.instance.primaryFocus?.unfocus();
          focused = null;
        }
        removeChild(index);
      }
      for (final index in promotions) {
        _promote(index);
      }
      for (final index in builds) {
        final child = _childElements[index];
        if (child == null) {
          createChild(index);
        } else if (rows[child]?.stale ?? false) {
          // The data update that moved it may reuse its content.
          _reusingContent = true;
          try {
            createChild(index);
          } finally {
            _reusingContent = false;
          }
        }
      }
      rowKeeper?.endScope();
    });
  }

  /// Whether the mounted item at [index] is a placeholder that default
  /// pacing deferred while off-screen.
  @override
  bool isOffscreenDeferred(int index) {
    final child = _childElements[index];
    return child != null && (rows[child]?.offscreenDeferred ?? false);
  }

  /// Builds the item at [index], if it is not built yet, inside a fresh
  /// `buildScope`. Called by the layout (in a layout callback).
  ///
  /// Single-shot — prefer [batchUpdate] when mounting multiple items in
  /// the same layout pass.
  @override
  void ensureBuilt(int index) {
    if (_childElements.containsKey(index)) return;
    owner!.buildScope(this, () => createChild(index));
  }

  @override
  void mountForFocus(int index) {
    if (index >= widget.data.childCount) return;
    owner!.buildScope(this, () {
      _mountNow(index);
      rowKeeper?.endScope();
    });
  }

  /// Mounts the item at [index], or the real content of its placeholder,
  /// in the build scope in progress.
  void _mountNow(int index) {
    if (!_childElements.containsKey(index)) {
      createChild(index);
    } else if (isPlaceholder(index)) {
      _promote(index);
    }
  }

  // -------------- internal build / drop --------------

  /// Builds the item at [index] assuming we're already inside a
  /// `buildScope`.
  ///
  /// Wraps the item's built widget in the standard stack of conditional
  /// decorators, innermost first:
  ///   * the item's content, built by the [MzReorderableItem] below
  ///     (its context); under pacing, a [MzFillIn] while the item shows
  ///     its placeholder.
  ///   * `FocusTraversalOrder` (with [MzSliverFocus.addTraversalOrders]).
  ///   * [MzReorderableItem], whether or not the list reorders (inert
  ///     while it does not): it follows the list's reorder controller,
  ///     builds the content and has one render object, which is the
  ///     item's reorder box, its semantic index
  ///     ([MzSliver.addSemanticIndexes]) and its repaint boundary
  ///     ([MzSliver.addRepaintBoundaries]).
  ///   * `AutomaticKeepAlive` (opt-in via
  ///     [MzSliver.addAutomaticKeepAlives]).
  ///   * outermost, the wrappers that follow whether the row is parked
  ///     ([wrapItem]): a `TickerMode` (with
  ///     [MzSliver.addTickerModes], and in a list that parks rows:
  ///     disabled while the row is parked).
  void createChild(int index) {
    var oldChild = _childElements[index];
    var row = oldChild == null ? null : rows[oldChild];
    var unparking = false;
    MzRowRecord? reusedFrom;
    final keeper = rowKeeper;
    // A row shows its reuse key in its wrappers (with reuse).
    final reuseKey = keeper == null || !keeper.hasPool
        ? null
        : reuseKeyAt(index);
    if (oldChild == null && keeper != null) {
      // The one way a kept row comes back ([MzRowKeeper.rowFor]): the
      // item's own parked row, or a pooled one of its reuse key; or a
      // placeholder mount pacing gives it, or nothing yet.
      final back = keeper.rowFor(index, reuseKey);
      if (back == null) return;
      (child: oldChild, row: row, unparked: unparking, reusedFrom: reusedFrom) =
          back;
    }
    final wasMatched = row?.matched ?? true;
    row ??= MzRowRecord();
    // It shows the row at [index] now; [_buildContent] records its key.
    final current = row..matched = true;
    final deferred = current.deferred;
    // [index] is only current until the next data update. Mounted items
    // are rebuilt with a fresh closure then; parked ones are not, so they
    // keep their last content instead of building another item's.
    //
    // With pacing, the mount of the row's content is timed here (a new
    // row) or as its placeholder fills in ([MzFillIn]); no wrapper does
    // it, so pacing settings never change the tree's shape.
    final timed = keeper?.pacer != null && !renderObject.isPinnedItem(index);
    // A semantic index callback is given the item's built widget, as
    // SliverChildBuilderDelegate gives it the child it built: the row
    // builds its content, then decides its index ([MzItemRow]).
    final callback = widget.list.addSemanticIndexes
        ? widget.list.semanticIndexCallback
        : null;
    final offset = widget.list.semanticIndexOffset;
    final semanticIndexOf = callback == null
        ? null
        : (Widget built) => switch (callback(built, index)) {
            final int local => local + offset,
            null => null,
          };

    Widget content(BuildContext context) => current.parked || current.stale
        ? current.content?.widget ?? const SizedBox.shrink()
        : _buildContent(context, index, current);

    ensureItemRead(index);
    final itemKind = renderObject.kindOf(index);
    final Widget Function({required bool parked})? rowOf;
    final Widget rowWidget;
    if (keeper == null) {
      rowOf = null;
      rowWidget = _buildRow(
        content,
        itemKind,
        index,
        semanticIndexOf,
        parked: false,
      );
    } else {
      final placeholder = widget.list.pacing?.placeholderBuilder;
      rowOf = _rowOf(
        content,
        itemKind,
        index,
        semanticIndexOf,
        ready: deferred,
        timed: timed,
        placeholder: placeholder == null
            ? (_) => const SizedBox.shrink()
            : (c) => current.parked
                  ? const SizedBox.shrink()
                  : placeholder(c, index),
      );
      rowWidget = rowOf(parked: false);
    }

    final reusing = _reusingContent;
    // Unkeyed rows across a structural change (wasMatched == false) must
    // rebuild fresh even when revisionOf matches the old item's revision.
    // Otherwise an item a reveal brings back builds again so it learns it is
    // back (a row the focus was moved to while it was parked takes it).
    if (!wasMatched) {
      _reusingContent = false;
    } else if (unparking && !renderObject.isRevealItem(index)) {
      _reusingContent = true;
    }
    // What it is wrapped with, set before it builds: a row that was stale
    // shows its new content from here on ([MzRowRecord.stale]).
    current.inputs = (
      rowOf: rowOf,
      itemKind: itemKind,
      index: index,
      reuseKey: reuseKey,
      extent: renderObject.index.declaredExtentAt(index),
    );
    final wrapped = wrapItem(rowWidget, reuseKey: reuseKey);
    final Element newChild;
    try {
      // A new row with real content mounts it here; a placeholder's
      // content mounts as it fills in, and a reused or unparked row's
      // content is already mounted.
      final start = oldChild == null && deferred == null
          ? keeper?.startMount(timed: timed)
          : null;
      newChild = updateChild(oldChild, wrapped, index)!;
      if (start != null) keeper!.endMount(start, newChild);
    } finally {
      _reusingContent = reusing;
    }
    if (mzSliverCounters case final counters?) {
      // A placeholder is a few widgets; its content counts as mounted
      // when it fills in ([_fillPlaceholder]).
      if (!identical(oldChild, newChild) &&
          (deferred == null || deferred.value)) {
        counters.rowsMounted++;
      } else if (reusedFrom != null) {
        counters.rowsReused++;
        // Content of another key mounted anew in the reused row
        // ([Widget.canUpdate]).
        final (was, now) = (
          reusedFrom.content?.widget,
          current.content?.widget,
        );
        if (was != null && now != null && !Widget.canUpdate(was, now)) {
          counters.rowsMounted++;
          counters.rowsUnmounted++;
        }
      }
    }
    if (oldChild != null && !identical(oldChild, newChild)) {
      rows.remove(oldChild);
    }
    if (reusedFrom != null) {
      // A reused row: what was kept for the item it showed goes.
      _releaseRow(reusedFrom);
    }
    _childElements[index] = newChild;
    rows[newChild] = current;
  }

  /// Whether each item has a [TickerMode]: with
  /// [MzSliver.addTickerModes], and in a list that parks rows (with
  /// pacing or reuse), which mutes a row while it is parked. Only lists
  /// that ask for these pay the two elements per row.
  bool get _wrapsTickerModes =>
      widget.list.addTickerModes ||
      widget.list.pacing != null ||
      widget.list.itemReuse != null;

  /// Builds the row of item [index] ([MzItemRow], or [MzReorderableItem]
  /// in a list with [MzSliver.reorder]), parked or not, around [builder].
  Widget _buildRow(
    WidgetBuilder builder,
    MzSliverItemKind itemKind,
    int index,
    MzSemanticIndexOf? semanticIndexOf, {
    required bool parked,
  }) {
    final engine = widget.reorderEngine;
    final semanticIndex = widget.list.addSemanticIndexes
        ? index + widget.list.semanticIndexOffset
        : null;
    final focusOrder = widget.list.focus.addTraversalOrders
        ? NumericFocusOrder(index.toDouble())
        : null;
    return engine == null
        ? MzItemRow(
            builder: builder,
            repaintBoundary: widget.list.addRepaintBoundaries,
            semanticIndex: semanticIndex,
            semanticIndexOf: semanticIndexOf,
            focusOrder: focusOrder,
          )
        : MzReorderableItem(
            key: null,
            index: index,
            kind: itemKind,
            engine: engine,
            parked: parked,
            repaintBoundary: widget.list.addRepaintBoundaries,
            semanticIndex: semanticIndex,
            semanticIndexOf: semanticIndexOf,
            focusOrder: focusOrder,
            builder: builder,
          );
  }

  /// With [ready] (a row that mount pacing gave a placeholder), the row
  /// sits in a [MzFillIn] that builds it around [placeholder] until
  /// [ready] turns true, then around [content], in the timed build that
  /// fills it in.
  Widget Function({required bool parked}) _rowOf(
    WidgetBuilder content,
    MzSliverItemKind itemKind,
    int index,
    MzSemanticIndexOf? semanticIndexOf, {
    required ValueListenable<bool>? ready,
    required bool timed,
    required WidgetBuilder placeholder,
  }) {
    Widget build({required bool parked}) => ready == null
        ? _buildRow(content, itemKind, index, semanticIndexOf, parked: parked)
        : MzFillIn(
            ready: ready,
            list: this,
            timed: timed,
            builder: (context, {required ready}) => _buildRow(
              ready ? content : placeholder,
              itemKind,
              index,
              semanticIndexOf,
              parked: parked,
            ),
          );
    if (widget.reorderEngine != null) return build;
    final shown = build(parked: false);
    return ({required parked}) => shown;
  }

  /// Wraps an item's [row] in the standard decorator stack, outermost
  /// first: the wrapper that follows whether the row is parked (a
  /// `TickerMode`), then `AutomaticKeepAlive` (opt-in via
  /// [MzSliver.addAutomaticKeepAlives]).
  ///
  /// No node flag takes a parked row out of traversal: Flutter keeps a
  /// removed node's cached ancestors, and a `Focus` copies the node's
  /// `skipTraversal`, read through them, into the node as it mounts again,
  /// for good. The list's traversal policy passes over parked rows
  /// ([MzPinAwareTraversalPolicy]); a parked row keeps the focus it has,
  /// as a kept-alive child does.
  Widget wrapItem(Widget row, {bool parked = false, Object? reuseKey}) {
    final key = reuseKey == null ? null : MzReuseKey(reuseKey);
    final ticker = _wrapsTickerModes;
    // Key AutomaticKeepAlive on the wrapper shape (repaint boundary + reorder
    // engine presence) so toggling either remounts AutomaticKeepAlive with
    // the row's root RenderObject instead of applying KeepAlive parent data
    // to a deactivated RenderObjectElement.
    final wrapped = widget.list.addAutomaticKeepAlives
        ? AutomaticKeepAlive(
            key: ValueKey<Object>((
              ticker ? null : key,
              widget.list.addRepaintBoundaries,
              widget.reorderEngine != null,
            )),
            child: row,
          )
        : row;
    return ticker
        ? TickerMode(key: key, enabled: !parked, child: wrapped)
        : wrapped;
  }

  /// The index of [child] when it is a mounted row of this list, else
  /// null: a row's [Element.slot] is its item index, as in Flutter's
  /// `SliverMultiBoxAdaptorElement`; a parked row's is negative.
  int? indexOfRow(Element child) => switch (child.slot) {
    final int index
        when index >= 0 && identical(_childElements[index], child) =>
      index,
    _ => null,
  };

  /// Mounts the item at [index] now, or the real content of its
  /// placeholder, in the build scope in progress, and returns it.
  Element? mountItemForFocus(int index) {
    renderObject.mountItemFirst(index);
    _mountNow(index);
    final child = _childElements[index];
    if (child != null) _focusMounted?.add(index);
    return child;
  }

  /// Mounts the real content of the placeholder at [index] now.
  void _promote(int index) => rowKeeper?.promote(index);

  /// [Element.updateChild] for the row keeper.
  Element? updateRow(Element? child, Widget? row, Object? slot) =>
      updateChild(child, row, slot);

  /// [Element.updateSlotForChild] for the row keeper.
  void moveRow(Element child, Object? slot) => updateSlotForChild(child, slot);

  void unmountChild(Element child, Object? slot) {
    if (mzSliverCounters case final counters? when !isPlaceholderChild(child)) {
      counters.rowsUnmounted++;
    }
    rowFocus.forget(child);
    if (rows.remove(child) case final row?) _releaseRow(row);
    updateChild(child, null, slot);
  }

  /// True while the item at [index] still shows its placeholder.
  @override
  bool isPlaceholder(int index) {
    final child = _childElements[index];
    return child != null && isPlaceholderChild(child);
  }

  bool isPlaceholderChild(Element child) {
    final notifier = rows[child]?.deferred;
    return notifier != null && !notifier.value;
  }

  /// Forgets what was kept for [row], which leaves the list.
  void _releaseRow(MzRowRecord row) {
    rowKeeper?.forget(row);
    row.dispose();
  }

  /// Builds item content, returning the previously built widget when the
  /// item opted into reuse and its revision is unchanged. An identical
  /// widget makes Flutter skip rebuilding the item's subtree.
  ///
  /// An item already marked dirty (an inherited dependency changed in the
  /// same frame as the data update) always builds fresh.
  Widget _buildContent(BuildContext context, int index, MzRowRecord row) {
    final data = widget.data;
    final read = row.readRevision;
    row.readRevision = null;
    final revision = read != null && read.data == _dataStamp
        ? read.revision
        : data.revisionOf(index);
    final previous = row.content;
    if (revision != null &&
        _reusingContent &&
        previous != null &&
        previous.revision == revision &&
        !(context as Element).dirty) {
      return previous.widget;
    }
    // The widget a key check built here for this data ([_keepsAt]).
    final check = row.check;
    row.check = null;
    var built =
        check != null && check.data == _dataStamp && check.index == index
        ? check.widget
        : null;
    if (built == null) {
      built = data.build(context, index);
      if (mzSliverCounters case final counters?) counters.rowsBuilt++;
    }
    // The built key is the row's identity, and the content's, as
    // [Widget.canUpdate] reads it: a pooled row given to another key mounts
    // its content anew under the kept wrappers.
    final key = built.key;
    assert(
      built is! MzSliverHeader || renderObject.kindOf(index).isHeader,
      'MzSliver: the row at $index built an MzSliverHeader, but its '
      'kind is ${renderObject.kindOf(index)}. Give the row '
      'MzSliverItemKind.header in itemKindBuilder.',
    );
    row
      ..key = key
      ..content = (revision: revision, widget: built);
    // A drag's copy of the row is not the row's context: it leaves the
    // tree as the drag ends, while the row stays ([MzDragCopy]).
    if (context.widget is! MzDragCopy) row.builtIn = context;
    return built;
  }

  /// Drops the item at [index] assuming we're already inside a
  /// `buildScope`.
  void removeChild(int index, {bool left = false}) {
    final oldChild = _childElements.remove(index);
    if (oldChild == null) return;
    // A row no layout reached (built for the focus that a removed row
    // gave it, then out of the cache area) unmounts at once: parked or
    // pooled it kept nodes without a size, which Flutter's directional
    // and reading order traversal measure.
    if (oldChild.renderObject case RenderBox(hasSize: false)) {
      unmountChild(oldChild, index);
      return;
    }
    // A row that leaves the cache area or the data (when [left]) may be
    // kept: pooled for reuse, or parked to unmount over the next frames,
    // unless its reorder engine just changed.
    if (!_engineChanged &&
        (rowKeeper?.keep(oldChild, index, left: left) ?? false)) {
      return;
    }
    unmountChild(oldChild, index);
  }

  // -------------- row reuse ([MzSliver.itemReuse]) --------------

  /// The reuse key of the item at [index] ([MzSliverItemReuse.reuseKeyOf];
  /// without one, every item's is the type [MzSliverItemReuse], one group):
  /// null for pinned items, which are never reused.
  Object? reuseKeyAt(int index) => switch (widget.list.itemReuse) {
    _ when renderObject.isPinnedItem(index) => null,
    null => null,
    MzSliverItemReuse(:final reuseKeyOf?) => reuseKeyOf(index),
    _ => MzSliverItemReuse,
  };

  // -------------- child-item adaptor --------------

  @override
  void insertRenderObjectChild(RenderObject child, Object? slot) {
    if (identical(slot, _proxyPortalSlot)) {
      renderObject.adoptProxyPortal(child as RenderBox);
      return;
    }
    renderObject.adoptItemChild(slot! as int, child as RenderBox);
  }

  @override
  void moveRenderObjectChild(
    RenderObject child,
    Object? oldSlot,
    Object? newSlot,
  ) => renderObject.moveItemChild(
    oldSlot! as int,
    newSlot! as int,
    child as RenderBox,
  );

  @override
  void removeRenderObjectChild(RenderObject child, Object? slot) {
    if (identical(slot, _proxyPortalSlot)) {
      renderObject.dropProxyPortal(child as RenderBox);
      return;
    }
    renderObject.dropItemChild(slot! as int, expectedChild: child as RenderBox);
  }

  @override
  void visitChildren(ElementVisitor visitor) {
    _childElements.values.forEach(visitor);
    rowKeeper?.parked.forEach(visitor);
    if (_proxyPortal case final portal?) visitor(portal);
  }

  /// Parked children are offstage: not laid out, painted or hit-tested.
  /// So are children kept alive outside the cache area, as in Flutter's
  /// slivers.
  @override
  void debugVisitOnstageChildren(ElementVisitor visitor) {
    for (final element in _childElements.values) {
      if (element.renderObject case final RenderBox child
          when renderObject.isKeptAliveOffstage(child)) {
        continue;
      }
      visitor(element);
    }
    if (_proxyPortal case final portal?) visitor(portal);
  }

  @override
  List<DiagnosticsNode> debugDescribeChildren() => <DiagnosticsNode>[
    for (final MapEntry(key: index, value: element) in _childElements.entries)
      element.toDiagnosticsNode(name: 'item $index'),
    for (final element in rowKeeper?.parked ?? const <Element>[])
      element.toDiagnosticsNode(
        name: 'parked',
        style: DiagnosticsTreeStyle.offstage,
      ),
  ];

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(IntProperty('mounted items', _childElements.length))
      ..add(
        IntProperty(
          'parked items',
          rowKeeper?.parked.length ?? 0,
          defaultValue: 0,
        ),
      );
    rowKeeper?.debugFillProperties(properties);
  }

  @override
  void forgetChild(Element child) {
    if (identical(child, _proxyPortal)) {
      _proxyPortal = null;
      super.forgetChild(child);
      return;
    }
    rowFocus.forget(child);
    rowKeeper?.forgetChild(child);
    if (rows.remove(child) case final row?) _releaseRow(row);
    if (indexOfRow(child) case final index?) _childElements.remove(index);
    super.forgetChild(child);
  }
}

/// What [MzSliverElement] last wrapped a mounted item with: its built
/// content's wrapper, the item and index it was built for, and where its
/// content reports its semantic index.
@internal
typedef MzRowWrapInputs = ({
  Widget Function({required bool parked})? rowOf,
  MzSliverItemKind itemKind,
  int index,
  Object? reuseKey,
  double? extent,
});

/// What [MzSliverElement] keeps for one row element, mounted or
/// parked (one record instead of a map per field, keyed by the element).
@internal
final class MzRowRecord {
  /// The key of the row's built content: its identity across structural
  /// data changes. Null when it has none: its index is its identity.
  Key? key;

  /// Whether the row is known to be the one its current index builds: it
  /// was built there, an edit moved it there, or its [key] was found
  /// there. A row without a key that kept its index through a structural
  /// change is not: its content builds again.
  bool matched = true;

  /// The last built content widget and its revision
  /// ([MzSliverChildDelegate.revisionOf]); reused while the revision is
  /// unchanged, and shown while parked or stale.
  ({Object? revision, Widget widget})? content;

  /// The context [content] built in (its reorder wrapper, or its fill-in
  /// under pacing; never a drag's copy of it, which leaves the tree
  /// before the row): a key check builds the row's index there (the
  /// element's key check), an active context while the row is mounted.
  BuildContext? builtIn;

  /// What a key check built at an index for a data (the element's data
  /// stamp), and whether it has the row's [key] (the element's key
  /// check): the row's next content build there takes the widget.
  ({int data, int index, Widget? widget, bool keeps})? check;

  /// Where the key lookup of one data version (the element's version
  /// stamp: [MzSliverChildDelegate.dataVersion], else the delegate) found
  /// [key] ([MzSliverElement.indexOfMountedKey]): asked once per row and
  /// version.
  ({int version, Key key, int? index})? found;

  /// The revision the element's kept-row check read for the data it was
  /// read from (the element's data stamp), so the build that follows
  /// reads it no more: one `revisionOf` per row and update.
  ({int data, Object? revision})? readRevision;

  /// Promotion flag of a row mounted with a placeholder under mount
  /// pacing, `true` once its real content is built. Kept for the row's
  /// mounted lifetime so promotion never changes the wrapper type (which
  /// would remount the real content).
  ValueNotifier<bool>? deferred;

  /// Whether default pacing deferred this row while off-screen; it mounts
  /// for real as soon as it becomes visible.
  bool offscreenDeferred = false;

  /// Whether a data update moved the row and left it as built
  /// ([MzSliverElement.isStale]): [inputs] name no index, until a build
  /// at its new index wraps it again. The row's slot is its new index, as
  /// `updateSlotForChild` moves a child in Flutter.
  bool get stale => (inputs?.index ?? 0) < 0;

  /// Whether the row is parked (or pooled), and the index it is parked at
  /// (null once its row left the data: a pooled row only).
  bool parked = false;
  int? parkedAt;

  /// What the row was last wrapped with.
  MzRowWrapInputs? inputs;

  void dispose() {
    deferred?.dispose();
    deferred = null;
  }
}
