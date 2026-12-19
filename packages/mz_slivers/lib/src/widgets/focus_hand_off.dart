/// @docImport 'package:mz_slivers/src/render/render_mz_sliver.dart';
/// @docImport 'package:mz_slivers/src/widgets/sliver.dart';
library;

import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';
import 'package:mz_slivers/src/widgets/item_focus.dart';
import 'package:mz_slivers/src/widgets/mz_sliver_element.dart';

// ============================================================================
// Focus hand-off of a list's element
// ============================================================================

/// Focus hand-off when a data update removes the focused row
/// ([MzSliverFocus.moveFocusOnRemove]), moving focus to a neighbor kept in
/// view.
///
/// Focus policy, not row lifecycle: the list's element makes it only the
/// first time a data update takes away the focused row of a list that
/// asks for it, and calls it there and around the layout after. A row
/// that parks or scrolls out is [MzRowFocus]'s, which gives its focus
/// back to its scope. Flutter has no counterpart: a removed focused node's
/// focus goes back to its scope.
@internal
final class MzFocusHandOff {
  /// Creates the focus hand-off of [host], the list's element.
  MzFocusHandOff(this.host);

  /// The list's element.
  final MzSliverElement host;

  // The focus a data update handed on ([handOn]), until the layout after
  // it, which keeps it in view ([beginLayout], [endLayout]).
  _HandedFocus? _handed;

  // The row the handed focus stays in out of view, kept alive while it
  // holds the focus ([_keepAliveWhileFocused]), and the handle that keeps
  // it.
  FocusNode? _kept;
  KeepAliveHandle? _keepAlive;

  /// The row of [context], as [MzRowFocus.itemOf] finds it.
  Element? itemOf(BuildContext? context) => host.rowFocus.itemOf(context);

  /// The item that holds the primary focus, and the nearest focus node
  /// above the item's nodes, whose children are the outermost nodes of
  /// the items; null when the focus is in no item.
  ({Element item, FocusNode parent})? focusedItem() {
    final focused = FocusManager.instance.primaryFocus;
    final item = itemOf(focused?.context);
    if (focused == null || item == null) return null;
    var parent = focused.parent;
    while (parent != null && identical(itemOf(parent.context), item)) {
      parent = parent.parent;
    }
    return parent == null ? null : (item: item, parent: parent);
  }

  // ---- A row a data update removes ---------------------------------------

  /// The item at [left] in [entries] (the mounted items before a data
  /// update, in order; [newIndices] holds where each went, -1 for gone)
  /// held the focus and left the list: the focus moves to the first item
  /// after it that stays and can take it, else the last one before it, as
  /// in a native list, rather than to nothing.
  ///
  /// Moves focus to the neighbor's outermost focus node under [parent] that
  /// traversal can focus (the row's own node, for a row that is one focusable,
  /// also under a [Shortcuts]). A neighbor waiting for mount pacing mounts
  /// immediately to take focus.
  /// Runs only when a data update takes away the focused item, never for
  /// an item that scrolls out.
  void handOn(
    List<MapEntry<int, Element>> entries,
    List<int> newIndices,
    int left,
    FocusNode parent,
  ) {
    // The nodes of the items that stay (an item that left is parked or
    // pooled, if not unmounted).
    final byItem = _nodesByItem(parent);
    // Where the item that left would be now (spec B.5): just after the
    // nearest mounted item before it that stays, else at the nearest one
    // after it that stays, else at its old index. Mounted items are one
    // window, so for a change that keeps the order (a filter, a collapse,
    // a removal) that is the first item after it that is still shown.
    int? place;
    for (var i = left - 1; i >= 0 && place == null; i--) {
      if (newIndices[i] >= 0) place = newIndices[i] + 1;
    }
    for (var i = left + 1; i < entries.length && place == null; i++) {
      if (newIndices[i] >= 0) place = newIndices[i];
    }
    var target = _focusInPlaceOf(place ?? entries[left].key, parent, byItem);
    for (var i = left + 1; i < entries.length && target == null; i++) {
      target = byItem[entries[i].value];
    }
    for (var i = left - 1; i >= 0 && target == null; i--) {
      target = byItem[entries[i].value];
    }
    if (target == null) {
      release();
      return;
    }
    final from = FocusManager.instance.primaryFocus;
    target.requestFocus();
    if (itemOf(target.context) case final item?) {
      _handed = _HandedFocus(target, item, parent, from, entries[left].key);
    }
  }

  // The outermost focusable node of each mounted row under [parent].
  Map<Element, FocusNode> _nodesByItem(FocusNode parent) {
    final byItem = HashMap<Element, FocusNode>.identity();
    for (final outer in parent.children) {
      final node = _focusableIn(outer);
      if (node == null) continue;
      if (itemOf(node.context) case final item?
          when host.rows[item]?.parked == false) {
        byItem.putIfAbsent(item, () => node);
      }
    }
    return byItem;
  }

  // The node to focus in place of the focused item that left, which now
  // would be at [place]: in the first item from there on that can take
  // it, else the last one before it, mounted or not. An item that waits
  // for mount pacing mounts now, so the focus is not lost while a jump
  // fills in, or that the update moved out of view. It mounts no more
  // items than the list's cache area holds, the rows one layout builds
  // (as [RenderSliverList] builds its cache area). Null when none can.
  //
  // Items come first: a header or footer takes it only when no item can.
  // One the update moved out of view gives it on to an item in view after
  // the layout ([endLayout]). Reads only the new index's kinds:
  // O(mounted) plus a short scan.
  FocusNode? _focusInPlaceOf(
    int place,
    FocusNode parent,
    Map<Element, FocusNode> byItem,
  ) {
    final count = host.widget.data.childCount;
    if (count == 0) return null;
    final render = host.renderObject;
    final items = host.childElements;
    final start = place.clamp(0, count);
    final constraints = render.constraints;
    final cacheStart = constraints.scrollOffset + constraints.cacheOrigin;
    final cacheEnd = cacheStart + constraints.remainingCacheExtent;
    var mounts = math.max(
      math.min(count, 16),
      render.lastItemIntersecting(cacheEnd) -
          render.firstItemIntersecting(cacheStart) +
          1,
    );
    var probes = mounts * 4 + 32;
    int? nextKey(int i, int step) =>
        step > 0 ? items.firstKeyAfter(i) : items.lastKeyBefore(i);
    for (final itemsOnly in const [true, false]) {
      for (final step in const [1, -1]) {
        var index = mounts > 0 && probes > 0
            ? (step > 0 ? start : start - 1)
            : (step > 0
                  ? (items.containsKey(start)
                        ? start
                        : items.firstKeyAfter(start))
                  : items.lastKeyBefore(start));
        while (index != null && index >= 0 && index < count) {
          host.ensureItemRead(index);
          if (render.kindOf(index).isItem == itemsOnly) {
            final child = items[index];
            if (child != null && !host.isPlaceholder(index)) {
              if (byItem[child] case final node?) return node;
            } else if (mounts > 0) {
              mounts--;
              final mounted = host.mountItemForFocus(index);
              final node = mounted == null
                  ? null
                  : _focusableInItem(parent, mounted);
              if (node != null) return node;
            }
          } else if (!items.containsKey(index)) {
            probes--;
          }
          index = mounts > 0 && probes > 0
              ? index + step
              : nextKey(index, step);
        }
      }
    }
    return null;
  }

  // The outermost focusable node of [item] under [parent], or null.
  FocusNode? _focusableInItem(FocusNode parent, Element item) {
    for (final outer in parent.children) {
      final node = _focusableIn(outer);
      if (node != null && identical(itemOf(node.context), item)) return node;
    }
    return null;
  }

  // [node], or else the first node under it (depth first) that traversal
  // can focus: a row's own node may sit under one that takes no focus,
  // such as the one of a [Shortcuts] around the row.
  static FocusNode? _focusableIn(FocusNode node) {
    if (node.canRequestFocus && !node.skipTraversal) return node;
    if (!node.descendantsAreFocusable || !node.descendantsAreTraversable) {
      return null;
    }
    for (final child in node.children) {
      if (_focusableIn(child) case final found?) return found;
    }
    return null;
  }

  // ---- The layout after the update ---------------------------------------

  /// Picks, as the layout after the update starts, where the focus a data
  /// update handed on goes when its item does not show.
  ///
  /// The item that took it is the nearest that stays in the old order,
  /// which the update may have moved out of view: a filter that moved its
  /// group down, or a scrolled grid whose rows before it left. There it
  /// would hold the focus unseen (parked, or built in the cache area), or
  /// lose it as the layout drops an item it never laid out. The item this
  /// layout shows nearest the place of the item that left takes it
  /// instead: the layout mounts it first, whatever the mount pacing
  /// ([RenderMzSliver.fillFromVisibleItemNear]), and [endLayout]
  /// focuses it once built. Runs once per update that removed the focused
  /// item.
  void beginLayout() {
    final handed = _handed;
    if (handed == null || handed.target != null) return;
    if (!_stillHanded(handed)) {
      _handed = null;
      return;
    }
    final render = host.renderObject;
    final index = handed.node.parent == null
        ? null
        : host.indexOfRow(handed.item);
    if (index != null &&
        !host.isPlaceholder(index) &&
        render.itemVisible(index)) {
      _handed = null;
      return;
    }
    final target = handed.target = render.fillFromVisibleItemNear(handed.near);
    // A layout that shows no item leaves the hand-off to the one the
    // viewport's correction brings ([endLayout]).
    if (target >= 0 && handed.node.parent != null) {
      _keepAliveWhileFocused(handed.node);
    }
  }

  /// Focuses the item [beginLayout] picked, now built; else the nearest
  /// mounted item in view ([_focusKeptNear]).
  void endLayout() {
    final handed = _handed;
    if (handed == null) return;
    if (handed.target == -1 && !handed.waited) {
      // This layout showed no item (the update left the list ending above
      // the scroll offset): the viewport corrects the offset and lays out
      // again in this frame, which places the focus.
      handed
        ..waited = true
        ..target = null;
      return;
    }
    _handed = null;
    final target = handed.target;
    if (target == null) {
      release();
      return;
    }
    if (!_stillHanded(handed)) {
      release();
      return;
    }
    if (target >= 0 && !host.isPlaceholder(target)) {
      if (host.childElements[target] case final child?) {
        if (_nodesByItem(handed.parent)[child] case final n?) {
          release();
          n.requestFocus();
          return;
        }
      }
    }
    _focusKeptNear(
      handed.near,
      handed.parent,
      letGo: handed.node.parent == null,
    );
  }

  // Keeps the row of [node], which took the focus a data update handed
  // on and that the layout after the update may not show, mounted while
  // the focus stays there: the layout would drop it with the focus when
  // it falls outside the cache area and no row in view takes the focus
  // ([endLayout]). The row asks for it as a focused [EditableText] asks
  // for its row ([AutomaticKeepAliveClientMixin]): a
  // [KeepAliveNotification], whose handle [release] lets go, as the focus
  // leaves the row, or goes on to a row in view. A list without
  // [MzSliver.addAutomaticKeepAlives] has no one to ask.
  void _keepAliveWhileFocused(FocusNode node) {
    if (!host.widget.list.addAutomaticKeepAlives) return;
    final context = node.context;
    if (context == null) return;
    release();
    final handle = _keepAlive = KeepAliveHandle();
    _kept = node..addListener(_keptFocusChanged);
    KeepAliveNotification(handle).dispatch(context);
  }

  void _keptFocusChanged() {
    if (!(_kept?.hasFocus ?? false)) release();
  }

  /// Lets the row kept for the focus go ([_keepAliveWhileFocused]).
  void release() {
    _kept?.removeListener(_keptFocusChanged);
    _kept = null;
    _keepAlive?.dispose();
    _keepAlive = null;
  }

  // Whether the focus a data update handed on is still on its way to
  // [_HandedFocus.node], or there: nothing (a key, a tap, the app) moved
  // it since.
  static bool _stillHanded(_HandedFocus handed) {
    final node = handed.node;
    final primary = FocusManager.instance.primaryFocus;
    if (identical(primary, node)) return true;
    if (!identical(primary, handed.from)) return false;
    // Its item unmounted: the focus waits to fall back.
    if (node.parent == null) return true;
    return identical(MzRowFocus.focusedLeaf(), node);
  }

  // Moves the focus to the nearest mounted item in view to [index] that
  // can take it, an item before a header or footer. With none, a focus
  // whose item is gone ([letGo]) goes to its scope, as for an item that
  // scrolls out; else it stays. Walks the mounted items (a screenful)
  // once, only then.
  void _focusKeptNear(int index, FocusNode parent, {required bool letGo}) {
    final render = host.renderObject;
    final byItem = _nodesByItem(parent);
    // Headers and footers rank after every item: their distance counts
    // the item count more.
    final count = host.widget.data.childCount;
    FocusNode? target;
    var best = 0;
    for (final MapEntry(key: at, value: child) in host.childElements.entries) {
      final node = byItem[child];
      if (node == null || host.isPlaceholder(at) || !render.itemVisible(at)) {
        continue;
      }
      final rank = (at - index).abs() + (render.kindOf(at).isItem ? 0 : count);
      if (target == null || rank < best) {
        target = node;
        best = rank;
      }
    }
    if (target != null) {
      release();
      target.requestFocus();
    } else if (letGo) {
      release();
      FocusManager.instance.primaryFocus?.unfocus();
    }
  }
}

// A focus a data update handed on to the item nearest the focused item
// that left ([MzFocusHandOff.handOn]).
class _HandedFocus {
  _HandedFocus(this.node, this.item, this.parent, this.from, this.near);

  /// The node that took the focus, and its item.
  final FocusNode node;
  final Element item;

  /// The nearest focus node above the items' nodes.
  final FocusNode parent;

  /// The primary focus when the update handed it on.
  final FocusNode? from;

  /// The index of the item that left, before the update.
  final int near;

  /// The visible item the layout after the update mounts first for
  /// the focus (-1 for none); null until that layout starts.
  int? target;

  /// Whether a layout after the update showed no item, and the focus
  /// waits for the next one.
  bool waited = false;
}
