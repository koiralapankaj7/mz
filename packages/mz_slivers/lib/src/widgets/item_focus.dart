/// @docImport 'package:flutter/rendering.dart';
/// @docImport 'package:mz_slivers/src/data/mz_sliver_child_delegate.dart';
/// @docImport 'package:mz_slivers/src/widgets/focus_hand_off.dart';
library;

import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';
import 'package:mz_slivers/src/sentinel.dart';
import 'package:mz_slivers/src/widgets/sliver.dart';

// ============================================================================
// Arrow keys → DirectionalFocusIntent inside a sliver
// ============================================================================

/// Handles unmodified arrow keys for [MzSliverFocus.arrowKeyTraversal] from
/// the sliver's existing `Focus.onKeyEvent`: triggers the enabled
/// [DirectionalFocusIntent] action found from the focused node, skipping
/// [EditableText] except Up/Down on single-line fields (`maxLines == 1`) and
/// leaving unhandled keys to ancestors.
@internal
KeyEventResult mzArrowFocusKey(
  KeyEvent event, {
  Object? Function()? pendingToken,
}) {
  if (event is! KeyDownEvent && event is! KeyRepeatEvent) return .ignored;
  final kb = HardwareKeyboard.instance;
  if (kb.isAltPressed ||
      kb.isControlPressed ||
      kb.isMetaPressed ||
      kb.isShiftPressed) {
    return .ignored;
  }
  final direction = switch (event.logicalKey) {
    .arrowUp => TraversalDirection.up,
    .arrowDown => TraversalDirection.down,
    .arrowLeft => TraversalDirection.left,
    .arrowRight => TraversalDirection.right,
    _ => null,
  };
  final focused = FocusManager.instance.primaryFocus?.context;
  if (direction == null || focused == null) return .ignored;
  final editable = focused.findAncestorWidgetOfExactType<EditableText>();
  if (editable != null &&
      (editable.maxLines != 1 || (direction != .up && direction != .down))) {
    return .ignored;
  }
  final intent = DirectionalFocusIntent(direction, ignoreTextFields: false);
  final action = Actions.maybeFind<DirectionalFocusIntent>(
    focused,
    intent: intent,
  );
  if (action == null) return .ignored;
  final enabled = action is ContextAction<DirectionalFocusIntent>
      ? action.isEnabled(intent, focused)
      : action.isEnabled(intent);
  if (!enabled) return .ignored;
  final beforeLeaf = MzRowFocus.focusedLeaf();
  final beforePending = pendingToken?.call();
  Actions.of(focused).invokeAction(action, intent, focused);
  if (action is DirectionalFocusAction &&
      identical(MzRowFocus.focusedLeaf(), beforeLeaf) &&
      identical(pendingToken?.call(), beforePending)) {
    return .ignored;
  }
  return action.consumesKey(intent) ? .handled : .skipRemainingHandlers;
}

// ============================================================================
// Pin-aware focus traversal policy
// ============================================================================
//
// Replaces the default `requestFocusCallback` (which uses
// `Scrollable.ensureVisible` — only leading-pin-aware) with a pin-aware
// version that accounts for BOTH the leading and trailing active chains.
// Nodes outside any MzSliver fall through to standard reveal.

// Tolerance for comparing item edges laid out at fractional offsets.
const double _itemEpsilon = 0.5;

/// Focus traversal for the items of one [MzSliver]: Tab follows item
/// order whatever the pins cover, the arrow keys move by item geometry
/// (mounting an item that waits for mount pacing), nodes of parked items
/// are passed over, and the focused node is revealed between the pin
/// chains ([revealInEnclosingMzSliver]).
///
/// Each list has its own policy and its own memory of its moves
/// ([_PolicyMoves]), as Flutter's directional policies keep their history
/// per policy: nothing is shared between lists.
@internal
class MzPinAwareTraversalPolicy extends OrderedTraversalPolicy {
  /// Creates the traversal policy of one list.
  factory MzPinAwareTraversalPolicy({
    required MzSliverFocus? Function() focusOf,
  }) => MzPinAwareTraversalPolicy._(focusOf, _PolicyMoves());

  MzPinAwareTraversalPolicy._(this.focusOf, this._moves)
    : super(requestFocusCallback: _moves.requestFocus);

  /// Reads [MzSliver.focus] of the list this policy sorts.
  final MzSliverFocus? Function() focusOf;

  // What this policy's own focus requests did.
  final _PolicyMoves _moves;

  @override
  void invalidateScopeData(FocusScopeNode node) {
    super.invalidateScopeData(node);
    _moves.movedTo.remove(node);
  }

  /// Token identifying any active deferred layout focus request.
  Object? get pendingToken => _moves.pending;

  /// Releases retained scope history and any pending layout focus request
  /// when the owning sliver disposes.
  void dispose() => _moves
    ..dropPending()
    ..movedTo.clear();

  /// How many times this policy looked up the item of a focus node (a walk
  /// up the render tree from the node to its item), in debug builds.
  @visibleForTesting
  int get debugItemLookups => _moves.debugItemLookups;

  // The item that holds [node], and its list: a walk up the render tree
  // from [node]'s render object ([RenderMzSliver.itemAncestor]), as
  // Flutter's directional policy reads each node's [FocusNode.rect].
  //
  // Null when [node] has no render object, or when its element left the
  // tree in this frame's build: an item an arrow key mounts at once
  // ([_focusItem]) can drop what its row showed, whose nodes stay in the
  // focus tree until the frame ends.
  (int, RenderMzSliver)? _itemOf(FocusNode node) {
    assert(++_moves.debugItemLookups > 0, 'a debug count');
    final context = node.context;
    if (context == null || !MzRowFocus.isActive(context as Element)) {
      return null;
    }
    final ro = context.findRenderObject();
    final match = ro == null ? null : RenderMzSliver.itemAncestor(ro);
    return match == null ? null : (match.itemIndex, match.sliver);
  }

  // Traversal nodes in [scope] belonging to [item] of [sliver].
  Iterable<FocusNode> _nodesOfItem(
    FocusScopeNode scope,
    FocusNode? from,
    RenderMzSliver sliver,
    int item,
  ) sync* {
    final nodes = from == null
        ? scope.traversalDescendants
        : _listNodes(scope, from);
    for (final node in nodes) {
      if (_itemOf(node) case (final at, final s)
          when at == item && identical(s, sliver)) {
        yield node;
      }
    }
  }

  // The traversal descendants of [scope] in the [FocusTraversalGroup] of
  // this policy's list that holds [from]: the nodes of the list's items
  // (and of anything else in the group), in the scope's order. An arrow
  // key looks among them for the items it moves to, not among every node
  // of the scope: a form around the list costs a key nothing. The whole
  // scope's when [from] is in no group of this policy.
  Iterable<FocusNode> _listNodes(FocusScopeNode scope, FocusNode from) {
    // The group's node is the outermost node whose group policy is this
    // one ([FocusTraversalGroup.maybeOfNode] of a group's node is its own
    // policy); a group nested in an item has another policy.
    FocusNode? group;
    for (FocusNode? node = from; node != null; node = node.parent) {
      if (identical(node, scope)) break;
      if (identical(FocusTraversalGroup.maybeOfNode(node), this)) {
        group = node;
      } else if (group != null) {
        break;
      }
    }
    return group?.traversalDescendants ?? scope.traversalDescendants;
  }

  /// Item-aware traversal: an arrow key moves the focus to the item its list's
  /// geometry puts that way ([_itemInDirection]: for Up and Down the nearest
  /// item laid out entirely below / above the current one, preferring items
  /// that share its column), past items with no node that takes the focus.
  ///
  /// Up and Down focus the item's node whose horizontal center is closest to
  /// the focused node's ("stay in the same column"); Left and Right to a
  /// mounted item, and keys in a list not laid out down the screen, fall
  /// through to the standard geometric in-direction search, past the nodes of
  /// parked items.
  ///
  /// Arrow keys only reach here on platforms where `WidgetsApp` maps them
  /// to `DirectionalFocusIntent` (native). On web, opt in via
  /// [MzSliverFocus.arrowKeyTraversal].
  @override
  bool inDirection(FocusNode currentNode, TraversalDirection direction) {
    final scope = currentNode.nearestScope!;
    final focusedChild = scope.focusedChild;
    // The directional policy remembers its moves, and a key the other way
    // goes back to the node the last one left. The focus moved another way
    // since (a click, a reveal, Tab): those moves no longer apply.
    if (focusedChild != null &&
        !identical(_moves.movedTo[scope], focusedChild)) {
      invalidateScopeData(scope);
    }
    // A key before the frame in which the last key's focus lands (it went
    // to an item the next layout mounts): this one moves on from there.
    final pending = _moves.pendingFor(scope, focusedChild);
    final origin = pending != null
        ? (pending.item, pending.sliver)
        : focusedChild == null
        ? null
        : _itemOf(focusedChild);
    if (origin != null) {
      final (item, sliver) = origin;
      // When the nearest FocusScope lives inside an item of this sliver, keep
      // directional focus inside that scope instead of escaping to offscreen
      // items of the outer sliver.
      if (_itemOf(scope) case (_, final scopeSliver)
          when identical(scopeSliver, sliver)) {
        return _pastParked(
          scope,
          focusedChild,
          direction,
          () => super.inDirection(currentNode, direction),
        );
      }
      // After a paced jump the rows around the focus fill in over a few
      // frames. An item that waits (or is not built), or any item while
      // the focused row is not laid out, is mounted and focused by the
      // next layout, without reading the geometry of rows not laid out.
      final laidOut = pending == null && _laidOut(focusedChild!);
      final outermost =
          pending?.outermost ?? _outermostInItem(focusedChild!, item, sliver);
      final vertical =
          axisDirectionToAxis(sliver.paintAxisDirection) == .vertical;
      final alongMain = vertical
          ? (direction == .up || direction == .down)
          : (direction == .left || direction == .right);
      (double, double) pt(Offset o) => vertical ? (o.dy, o.dx) : (o.dx, o.dy);
      // Search sibling controls inside the current item along [direction].
      FocusNode? inItemControl() {
        final curRect = focusedChild!.rect;
        final dirVertical = direction == .up || direction == .down;
        final towardPositive = direction == .down || direction == .right;
        (double, double) dirPt(Offset o) =>
            dirVertical ? (o.dy, o.dx) : (o.dx, o.dy);
        final (curM, curC) = dirPt(curRect.center);
        FocusNode? best;
        var bestDm = double.infinity;
        var bestDc = double.infinity;
        for (final node in _nodesOfItem(scope, focusedChild, sliver, item)) {
          if (identical(node, focusedChild) || !_laidOut(node)) continue;
          final rect = node.rect;
          if (rect.contains(curRect.center) || curRect.contains(rect.center)) {
            continue;
          }
          final (m, c) = dirPt(rect.center);
          final dm = towardPositive ? m - curM : curM - m;
          if (dm <= _itemEpsilon) continue;
          final dc = (c - curC).abs();
          if (dm < bestDm - _itemEpsilon ||
              ((dm - bestDm).abs() <= _itemEpsilon && dc < bestDc)) {
            (bestDm, bestDc, best) = (dm, dc, node);
          }
        }
        return best;
      }

      if (alongMain && laidOut) {
        if (inItemControl() case final hit?) {
          _moveFocus(scope, hit, direction);
          return true;
        }
      }
      bool focusTarget(int target) =>
          _focusItem(scope, sliver, target, direction, outermost: outermost);
      for (
        var target = _itemInDirection(sliver, item, direction);
        target != null;
        target = _itemInDirection(sliver, target, direction)
      ) {
        if (!laidOut || !sliver.isItemMounted(target)) {
          // On cross-axis keys, don't jump to an unmounted neighbor cell past
          // side-by-side controls inside the current cell.
          if (!alongMain && laidOut) {
            if (inItemControl() case final hit?) {
              _moveFocus(scope, hit, direction);
              return true;
            }
          }
          if (focusTarget(target)) return true;
          continue;
        }
        if (!alongMain) break;
        final allNodes = _nodesOfItem(
          scope,
          focusedChild,
          sliver,
          target,
        ).toList();
        if (allNodes.isEmpty) continue;
        final outerNodes = outermost
            ? [
                for (final n in allNodes)
                  if (_outermostInItem(n, target, sliver)) n,
              ]
            : const <FocusNode>[];
        final nodes = outerNodes.isNotEmpty ? outerNodes : allNodes;
        // An item the list mounted since its last layout (a key came
        // before the frame that lays it out): its nodes have no geometry
        // to pick from yet. Focused as an item that waits is.
        if (!nodes.every(_laidOut)) return focusTarget(target);
        final (curMain, cross) = pt(focusedChild.rect.center);
        double away(FocusNode node) => (pt(node.rect.center).$2 - cross).abs();
        double mainDist(FocusNode node) =>
            (pt(node.rect.center).$1 - curMain).abs();
        _moveFocus(
          scope,
          nodes.reduce((a, b) {
            final (da, db) = (away(a), away(b));
            if ((da - db).abs() > _itemEpsilon) return db < da ? b : a;
            return mainDist(b) < mainDist(a) ? b : a;
          }),
          direction,
        );
        return true;
      }
      if (!laidOut) return false;
    }
    return _pastParked(
      scope,
      focusedChild,
      direction,
      () => super.inDirection(currentNode, direction),
    );
  }

  // Focuses [node] for a key in [direction], scrolled into view on the
  // side the key moves to (for Left and Right only when [alongRows]), and
  // forgets the directional history: a key the other way must not go back
  // through a move it did not record.
  void _moveFocus(
    FocusScopeNode scope,
    FocusNode node,
    TraversalDirection direction, {
    bool alongRows = true,
  }) {
    _moves.dropPending();
    invalidateScopeData(scope);
    requestFocusCallback(
      node,
      alignmentPolicy: switch (direction) {
        .up => .keepVisibleAtStart,
        .down => .keepVisibleAtEnd,
        .left when alongRows => .keepVisibleAtStart,
        .right when alongRows => .keepVisibleAtEnd,
        _ => null,
      },
    );
  }

  // Runs the geometric directional search ([search]) of [scope], and
  // moves past the nodes of parked items.
  //
  // The search reads the scope's traversal descendants, parked items
  // included: their rows keep their nodes, where they were laid out, under
  // the rows laid out since. A parked node it finds is not focused
  // ([_PolicyMoves.requestFocus]) and the key would do nothing: the focus
  // moves instead to the nearest node that way that is not parked
  // ([_nearestUnparked]). Only for a key that met a parked node: no
  // per-row cost, and no node is changed (a key can run while the focus
  // manager notifies its nodes: a row running the keys held for it).
  bool _pastParked(
    FocusScopeNode scope,
    FocusNode? focusedChild,
    TraversalDirection direction,
    bool Function() search,
  ) {
    _moves.refusedParked = false;
    final moved = search();
    if (!_moves.refusedParked) return moved;
    _moves.refusedParked = false;
    // The search that found the parked node is in the policy's memory of
    // its moves, which a key the other way would go back through.
    invalidateScopeData(scope);
    if (focusedChild == null) return false;
    final found = _nearestUnparked(scope, focusedChild, direction);
    if (found == null) return false;
    _moveFocus(scope, found, direction);
    return true;
  }

  // The node of [scope] an arrow key in [direction] moves to from [from]
  // when the directional search found a parked one, as that search picks
  // (simplified): among the nodes not parked whose center is past [from]
  // that way, one in [from]'s band (its row for Left and Right, its
  // column for Up and Down) first, then the nearest along the key, then
  // across it.
  static FocusNode? _nearestUnparked(
    FocusScopeNode scope,
    FocusNode from,
    TraversalDirection direction,
  ) {
    final vertical = direction == .up || direction == .down;
    final forward = direction == .down || direction == .right;
    (double m0, double m1, double c0, double c1) project(Rect r) => vertical
        ? (r.top, r.bottom, r.left, r.right)
        : (r.left, r.right, r.top, r.bottom);
    if (!_laidOut(from)) return null;
    final o = project(from.rect);
    FocusNode? best;
    var bestInBand = false;
    var bestMain = double.infinity;
    var bestCross = double.infinity;
    for (final node in scope.traversalDescendants) {
      if (identical(node, from) || !_laidOut(node)) continue;
      final context = node.context;
      if (context == null || _isParked(context)) continue;
      final (m0, m1, c0, c1) = project(node.rect);
      final center = (m0 + m1) * 0.5;
      if (forward ? center < o.$2 : center > o.$1) continue;
      final main = (center - (o.$1 + o.$2) * 0.5).abs();
      final cross = ((c0 + c1 - o.$3 - o.$4) * 0.5).abs();
      final inBand = c0 < o.$4 && c1 > o.$3;
      // In the band: the nearest along the key. Out of it: the nearest
      // across, as the directional search picks.
      final (first, second) = inBand ? (main, cross) : (cross, main);
      final (bestFirst, bestSecond) = bestInBand
          ? (bestMain, bestCross)
          : (bestCross, bestMain);
      if (best == null ||
          (inBand && !bestInBand) ||
          (inBand == bestInBand &&
              (first < bestFirst ||
                  (first == bestFirst && second < bestSecond)))) {
        (best, bestInBand, bestMain, bestCross) = (node, inBand, main, cross);
      }
    }
    return best;
  }

  // Whether [node]'s widget is laid out (a row mounted since the last
  // frame is not).
  static bool _laidOut(FocusNode node) {
    final context = node.context;
    if (context == null ||
        !context.mounted ||
        !MzRowFocus.isActive(context as Element)) {
      return false;
    }
    final box = context.findRenderObject();
    return box is! RenderBox || box.hasSize;
  }

  // The item an arrow key moves to from item [from] of [sliver] in
  // [direction], by the items' geometry, mounted or not: along the main axis
  // the nearest item past it (preferring one sharing its cross-axis band),
  // across the main axis the nearest item of the same line. Handles vertical
  // and horizontal, forward and reversed [RenderMzSliver.paintAxisDirection].
  static int? _itemInDirection(
    RenderMzSliver sliver,
    int from,
    TraversalDirection direction,
  ) {
    final constraints = sliver.constraints;
    final paintAxis = sliver.paintAxisDirection;
    final vertical = axisDirectionToAxis(paintAxis) == .vertical;
    final alongMain = vertical
        ? (direction == .up || direction == .down)
        : (direction == .left || direction == .right);
    final count = sliver.itemCount;
    final current = sliver.itemBox(from);
    if (alongMain) {
      final forward = switch (paintAxis) {
        .down => direction == .down,
        .up => direction == .up,
        .right => direction == .right,
        .left => direction == .left,
      };
      int? best;
      var bestInBand = false;
      var bestGap = double.infinity;
      // The items a key reaches: within one more viewport and its cache
      // area past [from] ([SliverConstraints.viewportMainAxisExtent] and
      // [SliverConstraints.remainingCacheExtent]), the rows a page down
      // brings into the area [RenderSliverList] builds.
      final reach =
          constraints.viewportMainAxisExtent + constraints.remainingCacheExtent;
      final end = forward
          ? sliver.lastItemIntersecting(current.mainEnd + reach)
          : sliver.firstItemIntersecting(current.main - reach);
      for (
        var i = from + (forward ? 1 : -1);
        forward ? i <= end : i >= end;
        i += forward ? 1 : -1
      ) {
        final box = sliver.itemBox(i);
        final gap = forward
            ? box.main - current.mainEnd
            : current.main - box.mainEnd;
        if (gap < -_itemEpsilon) continue;
        if (best != null &&
            bestInBand &&
            sliver.sliverLayout.offsetsMonotonic &&
            gap > bestGap + _itemEpsilon) {
          break;
        }
        final inBand =
            box.cross < current.crossEnd - _itemEpsilon &&
            box.crossEnd > current.cross + _itemEpsilon;
        if (best != null &&
            (inBand != bestInBand ? !inBand : gap >= bestGap - _itemEpsilon)) {
          continue;
        }
        (best, bestInBand, bestGap) = (i, inBand, gap);
      }
      return best;
    }
    // itemBox(i).cross is physical left-to-right X for vertical slivers
    // (already mirrored in RTL by MzGridLayout and MzMasonryLayout) and
    // physical top-to-bottom Y for horizontal slivers.
    final towardEnd = vertical ? direction == .right : direction == .down;
    int? best;
    var bestDistance = double.infinity;
    final monotonic = sliver.sliverLayout.offsetsMonotonic;
    final minIdx = monotonic
        ? 0
        : sliver.firstItemIntersecting(current.main + _itemEpsilon);
    for (final step in const [-1, 1]) {
      for (var i = from + step; i >= minIdx && i < count; i += step) {
        final box = sliver.itemBox(i);
        // Same line: the items overlap along the main axis.
        if (box.main >= current.mainEnd - _itemEpsilon) {
          if (step > 0) break;
          continue;
        }
        if (box.mainEnd <= current.main + _itemEpsilon) {
          if (monotonic) break;
          continue;
        }
        final distance = towardEnd
            ? box.cross - current.crossEnd
            : current.cross - box.crossEnd;
        if (distance < -_itemEpsilon || distance >= bestDistance) continue;
        (best, bestDistance) = (i, distance);
      }
    }
    return best;
  }

  // Whether [node], in item [item] of [sliver], is not inside another
  // focusable node of that item: a row's own node, not a button in the
  // row.
  bool _outermostInItem(FocusNode node, int item, RenderMzSliver sliver) {
    for (final ancestor in node.ancestors) {
      if (ancestor is FocusScopeNode) return true;
      if (!ancestor.canRequestFocus || ancestor.skipTraversal) continue;
      final entry = _itemOf(ancestor);
      if (entry == null || !identical(entry.$2, sliver)) return true;
      if (entry.$1 == item) return false;
    }
    return true;
  }

  // Moves the focus to a focusable node of item [item] of [sliver]: with
  // [outermost] (the key was pressed on a row's own node) the item's
  // outermost node, the row's own, otherwise its first node in traversal
  // order. Returns false when the item is mounted and has no focusable
  // node.
  //
  // An item that is not built, or waits for mount pacing, is revealed and
  // focused by the layout that follows ([_focusInLayout]): items build
  // only in layout. Returns true then: the key moves the focus.
  bool _focusItem(
    FocusScopeNode scope,
    RenderMzSliver sliver,
    int item,
    TraversalDirection direction, {
    required bool outermost,
  }) {
    if (sliver.isItemMounted(item)) {
      final node = _nodeIn(scope, sliver, item, outermost: outermost);
      if (node == null) return false;
      _moveFocus(scope, node, direction, alongRows: false);
      return true;
    }
    _focusInLayout(scope, sliver, item, direction, outermost: outermost);
    return true;
  }

  // The node of the mounted item [item] of [sliver] that [_focusItem]
  // focuses, or null when it has none.
  FocusNode? _nodeIn(
    FocusScopeNode scope,
    RenderMzSliver sliver,
    int item, {
    required bool outermost,
  }) {
    for (final node in _nodesOfItem(scope, scope.focusedChild, sliver, item)) {
      if (!outermost || _outermostInItem(node, item, sliver)) return node;
    }
    return null;
  }

  // Reveals item [item] of [sliver], which is not mounted (or shows a
  // placeholder), and has the layout that places it mount it and focus
  // it ([RenderMzSliver.focusItemInLayout]), as a key would have focused
  // a mounted one ([_focusItem]). An item with no focusable node
  // passes the focus on in [direction], as [inDirection] does, over
  // the rows one layout can reach from the item it reveals: one more
  // viewport and its cache area, the rows a page down brings into the
  // area [RenderSliverList] builds. Past them the key stops, as a key in
  // a [ListView] stops past the rows it built; the next key goes on from
  // the rows this one showed.
  //
  // The focus lands in that layout, if it is still where it was
  // ([FocusScopeNode.focusedChild]); a key pressed before it moves on
  // from [item] ([_PolicyMoves.pendingFor]).
  void _focusInLayout(
    FocusScopeNode scope,
    RenderMzSliver sliver,
    int item,
    TraversalDirection direction, {
    required bool outermost,
  }) {
    final from = scope.focusedChild;
    final request = _PendingFocus(
      scope,
      from,
      sliver,
      item,
      outermost: outermost,
    );
    _moves
      ..dropPending()
      ..pending = request;
    // The item the layout in progress revealed: the rows it mounts for the
    // focus run from there.
    var revealed = item;
    var lastRetried = -1;
    late final int? Function(int index) onMounted;
    onMounted = (index) {
      if (!identical(_moves.pending, request)) return null;
      // The focus moved to another node since the key (a click, Tab). The
      // focus that the key's row gave back to its scope as the reveal
      // scrolled it out is still the key's to move.
      final now = FocusManager.instance.primaryFocus;
      if (!identical(now, from) && now is! FocusScopeNode) {
        _moves.pending = null;
        return null;
      }
      // Focuses the node of [at], if it has one. An item this layout
      // mounted outside its cache area (past items that take no focus)
      // leaves with the next layout: revealed, it is focused by the layout
      // that places it.
      // Whether this layout mounts [at] too: from the item it revealed,
      // no farther than one more viewport of scrolling and its cache area
      // ([SliverConstraints.viewportMainAxisExtent] and
      // [SliverConstraints.remainingCacheExtent]), the rows a page down
      // brings into the area [RenderSliverList] builds.
      bool withinReach(int at) {
        final start = sliver.itemBox(revealed);
        final end = sliver.itemBox(at);
        final span =
            math.max(start.mainEnd, end.mainEnd) -
            math.min(start.main, end.main);
        final constraints = sliver.constraints;
        return span <=
            constraints.viewportMainAxisExtent +
                constraints.remainingCacheExtent;
      }

      bool focusAt(int at) {
        final node = _nodeIn(scope, sliver, at, outermost: outermost);
        if (node == null) return false;
        if (sliver.itemInCacheArea(at) ||
            sliver.isPinnedItem(at) ||
            lastRetried == at) {
          _moveFocus(scope, node, direction, alongRows: false);
        } else {
          lastRetried = at;
          request.item = at;
          revealed = at;
          unawaited(sliver.revealItem(at));
          sliver.focusItemInLayout(at, onMounted);
        }
        return true;
      }

      var at = index;
      if (focusAt(at)) return null;
      while (true) {
        final next = _itemInDirection(sliver, at, direction);
        if (next == null) break;
        at = next;
        if (!sliver.isItemMounted(at)) {
          if (!withinReach(at)) break;
          request.item = at;
          return at;
        }
        if (focusAt(at)) return null;
      }
      _moves.pending = null;
      return null;
    };

    // Revealed first: the layout that mounts the item places it on screen.
    unawaited(sliver.revealItem(item));
    sliver.focusItemInLayout(item, onMounted);
  }

  // Whether [node] is [current] or one of its ancestors (the group of a
  // list in a parked item that holds it): Flutter's Tab order needs the
  // node it moves on from, even in a parked item.
  static bool _holds(FocusNode node, FocusNode current) {
    for (FocusNode? n = current; n != null; n = n.parent) {
      if (identical(n, node)) return true;
    }
    return false;
  }

  /// Forces traversal order to follow item index across items, preserving the
  /// secondary (reading-order) sort within each item.
  ///
  /// Without this, the default geometric sort breaks when the leading pin chain
  /// visually covers earlier items (their focus rects end up at viewport-top
  /// y).
  ///
  /// Nodes in parked items are left out: a parked item is as if unmounted
  /// (see [MzSliver.pacing]), and the rows pooled for reuse stay
  /// parked until a row takes them, so Tab would otherwise reach rows
  /// that are not shown.
  ///
  /// Nodes not laid out yet (in a row an arrow key mounted a moment ago:
  /// laid out in the next frame) have no geometry to sort by: they follow
  /// the laid-out nodes of their item, in focus tree order.
  @override
  Iterable<FocusNode> sortDescendants(
    Iterable<FocusNode> descendants,
    FocusNode currentNode,
  ) {
    final standardOrder = [
      ...super.sortDescendants(descendants.where(_laidOut), currentNode),
      ...descendants.where((node) => !_laidOut(node)),
    ];
    final byItem = SplayTreeMap<int, List<FocusNode>>();
    final unassigned = <FocusNode>[];
    // Whether the list of the last item seen is in a parked item.
    RenderMzSliver? sliverSeen;
    var sliverParked = false;
    for (final node in standardOrder) {
      if (_itemOf(node) case (final idx, final sliver)) {
        if (!identical(sliver, sliverSeen)) {
          sliverSeen = sliver;
          sliverParked = RenderMzSliver.inParkedItem(sliver);
        }
        if (!sliverParked) {
          (byItem[idx] ??= <FocusNode>[]).add(node);
          continue;
        }
      }
      // Not in a laid-out item: outside the items, or in a parked one (or
      // in a list in one).
      final context = node.context;
      if (context == null || !_isParked(context) || _holds(node, currentNode)) {
        unassigned.add(node);
      }
    }
    return _oneStop([
      for (final nodes in byItem.values) ...nodes,
      ...unassigned,
    ], currentNode);
  }

  // [sorted] with the item nodes as one Tab stop ([MzSliverFocus.tabStop]).
  // From outside the list Tab lands on the entry; inside it, the node that
  // holds [currentNode] and the controls of the items are left, so Tab goes
  // through the controls and on past the list. O(nodes).
  List<FocusNode> _oneStop(List<FocusNode> sorted, FocusNode currentNode) {
    final focus = focusOf();
    final entry = focus?.tabStop;
    if (entry == null) return sorted;
    final isItemNode = focus?.isItemNode ?? (_) => true;
    final itemNodes = sorted.where(isItemNode).toList();
    if (itemNodes.isEmpty) return sorted;
    // In a group of an item (its node holds the current node, as may the
    // item's own node around it: the group, the deepest, sorts it).
    FocusNode? holder;
    for (final node in sorted) {
      if (_holds(node, currentNode) &&
          (holder == null || _holds(holder, node))) {
        holder = node;
      }
    }
    if (holder != null) {
      return [
        for (final node in sorted)
          if (identical(node, holder) || !isItemNode(node)) node,
      ];
    }
    final chosen = entry(itemNodes);
    return chosen == null || !itemNodes.contains(chosen) ? const [] : [chosen];
  }
}

// The focus requests of one [MzPinAwareTraversalPolicy]: its
// `requestFocusCallback`, and what the policy reads back from it.
class _PolicyMoves {
  /// The node the last directional move in each scope focused, until the
  /// policy invalidates the scope's data
  /// ([MzPinAwareTraversalPolicy.invalidateScopeData]): a plain map per
  /// policy, as Flutter's directional policy keeps its history
  /// (`DirectionalFocusTraversalPolicyMixin`).
  final Map<FocusScopeNode, FocusNode> movedTo = <FocusScopeNode, FocusNode>{};

  /// Whether [requestFocus] refused a parked node since
  /// [MzPinAwareTraversalPolicy._pastParked] last cleared it.
  ///
  /// A flag, not the node: a traversal outside `_pastParked` (Tab) sets it too,
  /// and nothing would let go of the node and its row.
  bool refusedParked = false;

  /// See [MzPinAwareTraversalPolicy.debugItemLookups].
  int debugItemLookups = 0;

  // The focus a key asked the next layout of a list to give an item it
  // mounts ([MzPinAwareTraversalPolicy._focusInLayout]), until that
  // layout gives it or the focus moves another way.
  _PendingFocus? pending;

  // [pending], when it is still to land in [scope], whose focused child
  // is [focused]: a key now moves on from its item.
  _PendingFocus? pendingFor(FocusScopeNode scope, FocusNode? focused) {
    final request = pending;
    if (request == null ||
        !identical(request.scope, scope) ||
        !identical(request.from, focused) ||
        !request.sliver.attached ||
        request.sliver.pendingFocusItem != request.item) {
      return null;
    }
    return request;
  }

  /// Forgets [pending], and its list's request, when it has not landed:
  /// the focus moves to a mounted item first.
  void dropPending() {
    final request = pending;
    if (request == null) return;
    pending = null;
    if (request.sliver.pendingFocusItem == request.item) {
      request.sliver.cancelFocusInLayout();
    }
  }

  void requestFocus(
    FocusNode node, {
    ScrollPositionAlignmentPolicy? alignmentPolicy,
    double? alignment,
    Duration? duration,
    Curve? curve,
  }) {
    final context = node.context;
    // A parked item is as if unmounted (see MzSliver.pacing): the
    // geometric search may still find its stale node.
    if (context != null && _isParked(context)) {
      refusedParked = true;
      return;
    }
    node.requestFocus();
    final scope = node.nearestScope;
    if (scope != null) {
      if (movedTo.length > 4) {
        movedTo.removeWhere((s, _) => s.context == null);
      }
      movedTo[scope] = node;
    }
    if (context == null) return;
    // Reveal exclusively: if the node is in our sliver, our pin-aware
    // reveal handles it; otherwise fall through to framework reveal. Never
    // both (B4 — avoid the double-scroll race when traversing between
    // MzSliver and another sliver in the same viewport).
    // The focused control, not its whole item: a control at the far end
    // of an item taller than the view shows.
    final revealing = revealInEnclosingMzSliver(
      context,
      duration: duration ?? .zero,
      curve: curve ?? Curves.ease,
      descendant: true,
    );
    if (revealing != null) return;
    Scrollable.ensureVisible(
      context,
      alignment: alignment ?? 1,
      alignmentPolicy: alignmentPolicy ?? .explicit,
      curve: curve ?? Curves.ease,
      duration: duration ?? .zero,
    );
  }
}

// A focus a key asked a list's next layout to give an item it mounts
// ([MzPinAwareTraversalPolicy._focusInLayout]).
class _PendingFocus {
  _PendingFocus(
    this.scope,
    this.from,
    this.sliver,
    this.item, {
    required this.outermost,
  });

  /// The scope the key moved the focus in, and its focused child then.
  final FocusScopeNode scope;
  final FocusNode? from;

  /// The list, and the item its layout mounts to focus.
  final RenderMzSliver sliver;
  int item;

  /// Whether the item's outermost node takes the focus.
  final bool outermost;
}

// Whether [context] is in an item its list parked (or in a list in one).
bool _isParked(BuildContext context) {
  if (!context.mounted || !MzRowFocus.isActive(context as Element)) {
    return false;
  }
  final renderObject = context.findRenderObject();
  return renderObject != null && RenderMzSliver.inParkedItem(renderObject);
}

/// Reveals the item that holds [context] (an item of [sliver], when given);
/// with [descendant], only the part of it [context]'s box covers (a focused
/// control in a tall item).
///
/// The reveal's future, or null when [context] is in no such item.
@internal
Future<void>? revealInEnclosingMzSliver(
  BuildContext context, {
  required Duration duration,
  required Curve curve,
  double? alignment,
  double? maxAnimatedViewports,
  bool descendant = false,
  RenderMzSliver? sliver,
}) {
  if (!context.mounted || !MzRowFocus.isActive(context as Element)) {
    return null;
  }
  final renderObject = context.findRenderObject();
  if (renderObject == null) return null;
  final match = RenderMzSliver.itemAncestor(renderObject);
  if (match == null || (sliver != null && !identical(match.sliver, sliver))) {
    return null;
  }
  // If a nested Scrollable sits inside this sliver item, let
  // Scrollable.ensureVisible scroll the inner viewport (which then bubbles
  // showOnScreen into RenderMzSliver.showOnScreen).
  final innerViewport = RenderAbstractViewport.maybeOf(renderObject);
  if (innerViewport != null && !identical(innerViewport, match.sliver.parent)) {
    RenderObject? node = innerViewport;
    while (node != null && !identical(node, match.sliver)) {
      if (identical(node, match.child)) return null;
      node = node.parent;
    }
  }
  Rect? rect;
  if (descendant &&
      !identical(renderObject, match.child) &&
      renderObject is RenderBox &&
      renderObject.hasSize) {
    rect = MatrixUtils.transformRect(
      renderObject.getTransformTo(match.child),
      renderObject.paintBounds,
    );
  }
  return match.sliver.revealItem(
    match.itemIndex,
    duration: duration,
    curve: curve,
    alignment: alignment,
    rect: rect,
    maxAnimatedViewports: maxAnimatedViewports,
  );
}

// ============================================================================
// The focus of a list's rows as they leave
// ============================================================================

/// What happens to the focus of a row of one list that parks or scrolls out: it
/// goes back to its scope, as the focus of an unmounted row does in Flutter.
///
/// A parked row the same frame brings back takes it back ([takeBack]). Where
/// the focus goes when a data update removes the focused row is the focus
/// owner's policy ([MzFocusHandOff]).
///
/// Runs only when a row with the focus leaves, never per row.
@internal
final class MzRowFocus {
  /// Creates the row focus of [list], the list's element.
  MzRowFocus(this.list);

  /// The list's element, which owns the rows.
  final Element list;

  // The item [unfocusWithin] took the focus from as it parked, and the
  // node that had it: the item back in the same frame ([takeBack]) never
  // left the list.
  ({Element row, FocusNode node})? _parkUnfocused;

  /// Forgets everything (the list unmounts).
  void clear() => _parkUnfocused = null;

  /// Forgets [row] if it was the parked row whose focus was taken
  /// ([unfocusWithin]), so unmounting or forgetting [row] never retains it.
  void forget(Element row) {
    if (identical(_parkUnfocused?.row, row)) _parkUnfocused = null;
  }

  /// The leaf node the focus tree currently points to from the root scope
  /// (including a node requested in this frame before `primaryFocus` updates).
  static FocusNode? focusedLeaf() {
    FocusNode? node = FocusManager.instance.rootScope;
    while (node is FocusScopeNode) {
      final child = node.focusedChild;
      if (child == null) break;
      node = child;
    }
    return identical(node, FocusManager.instance.rootScope) ? null : node;
  }

  /// Returns whether [element] is active: false once a build removed it, until
  /// it is unmounted or moved back (a global key).
  ///
  /// Only debug builds track it; in a release build the walk up from a removed
  /// element stops at the removed subtree's root, outside every row.
  static bool isActive(Element element) {
    var active = true;
    assert(() {
      active = element.debugIsActive;
      return true;
    }(), 'reads the lifecycle in debug builds');
    return active;
  }

  /// The child element (an item, mounted or parked) whose subtree holds
  /// [context], or null when [context] is not in one (or a build removed
  /// it).
  Element? itemOf(BuildContext? context) {
    if (context == null || !context.mounted) return null;
    final element = context as Element;
    if (!isActive(element) || identical(element, list)) return null;
    var item = element;
    var inside = false;
    element.visitAncestorElements((ancestor) {
      if (identical(ancestor, list)) {
        inside = true;
        return false;
      }
      item = ancestor;
      return true;
    });
    return inside ? item : null;
  }

  /// The item that holds the primary focus, unless the focus moves on
  /// anyway ([_focusMovesOn]): the item whose drop as it scrolls out takes
  /// the focus with it.
  Element? scrollingFocus() {
    final primary = FocusManager.instance.primaryFocus;
    final focused = itemOf(primary?.context);
    if (focused == null || _focusMovesOn(primary!, focused)) return null;
    return focused;
  }

  // ---- A row that parks -----------------------------------------------------

  /// The row [child] parks, which has left the list as if unmounted: focus
  /// inside it moves out now rather than when it is finally released.
  void unfocusWithin(Element child) {
    final focused = FocusManager.instance.primaryFocus;
    if (focused == null ||
        !identical(itemOf(focused.context), child) ||
        _focusMovesOn(focused, child)) {
      return;
    }
    focused.unfocus();
    _parkUnfocused = (row: child, node: focused);
  }

  /// The parked [row] is in the list again.
  ///
  /// When it is the one that lost the focus as it parked in this frame (a
  /// layout at a scroll offset that then clamps: a filter hiding many rows
  /// above it near the end), and nothing asked for the focus since, its node
  /// takes it back before the focus change applies, so nothing hears it move.
  /// O(1).
  void takeBack(Element row) {
    final taken = _parkUnfocused;
    if (taken == null || !identical(taken.row, row)) return;
    _parkUnfocused = null;
    final node = taken.node;
    // Still the primary focus: the unfocus has not applied yet (it does
    // after the frame), so this is the same frame. Its scope's focused
    // child is null until another node asks for the focus.
    if (!node.hasPrimaryFocus || node.enclosingScope?.focusedChild != null) {
      return;
    }
    node.requestFocus();
  }

  // Whether the focus leaves [focused], in item [item], anyway: a node
  // outside the item asked for it since it got it (in this frame, before
  // the layout that drops the item: a view moving the focus to the row a
  // key went to). Unfocusing [focused] then would take it from that node.
  bool _focusMovesOn(FocusNode focused, Element item) {
    final next = focusedLeaf();
    if (next == null ||
        identical(next, focused) ||
        (next is FocusScopeNode && focused.ancestors.contains(next))) {
      return false;
    }
    return !identical(itemOf(next.context), item);
  }
}

/// Signature for selecting the [FocusNode] that Tab and Shift+Tab land on when
/// focus enters a single-tab-stop [MzSliver].
///
/// Receives the sliver's item [nodes] ([MzSliverFocus.isItemNode]) in
/// traversal order and returns the node to focus, or `null` to skip the sliver
/// as a Tab stop.
///
/// See also:
///
///  * [MzSliverFocus.tabStop], which uses this callback.
typedef MzTabStopCallback = FocusNode? Function(List<FocusNode> nodes);

/// Configuration for how an [MzSliver] participates in keyboard focus
/// traversal, used by [MzSliver.focus].
///
/// See also:
///
///  * [MzSliver.focus], which applies this configuration to a sliver.
///  * [MzTabStopCallback], which chooses the entry node for roving focus.
@immutable
class MzSliverFocus with Diagnosticable {
  /// Creates an [MzSliverFocus] configuration.
  const MzSliverFocus({
    this.addTraversalOrders = false,
    this.moveFocusOnRemove = true,
    this.tabStop,
    this.isItemNode,
    this.arrowKeyTraversal = false,
  });

  /// Whether each item is wrapped in a [FocusTraversalOrder] keyed by its item
  /// index via [NumericFocusOrder].
  ///
  /// Defaults to `false`.
  final bool addTraversalOrders;

  /// Whether removing the item that holds primary focus during a data update
  /// hands focus to a neighboring item.
  ///
  /// Defaults to `true`.
  final bool moveFocusOnRemove;

  /// Callback that collapses the items of the sliver into a single Tab stop
  /// (roving focus).
  ///
  /// When non-null, Tab and Shift+Tab enter the sliver at the node returned by
  /// this callback rather than traversing every focusable item individually.
  /// Defaults to `null`.
  final MzTabStopCallback? tabStop;

  /// Whether a node is the focus of a whole item, as opposed to a control
  /// inside one (a button, a text field).
  ///
  /// The item nodes share the one Tab stop that [tabStop] picks. The controls
  /// keep their own: from an item, Tab goes to the controls after it. A sliver
  /// whose items have only controls is traversed as any other widget.
  ///
  /// Has no effect without [tabStop]. Defaults to `null`: every node is an
  /// item node, and Tab leaves the sliver from any of them.
  final bool Function(FocusNode node)? isItemNode;

  /// Whether arrow keys are bound to [DirectionalFocusIntent] inside the
  /// sliver.
  ///
  /// Enables arrow-key item traversal on platforms such as the web where
  /// [WidgetsApp] does not map arrow keys to directional focus by default.
  /// Defaults to `false`.
  final bool arrowKeyTraversal;

  /// Returns a copy of this [MzSliverFocus] with the given fields replaced.
  ///
  /// Pass `null` explicitly for [tabStop] or [isItemNode] to clear it; omit it
  /// to preserve the existing callback.
  MzSliverFocus copyWith({
    bool? addTraversalOrders,
    bool? moveFocusOnRemove,
    Object? tabStop = mzUnset,
    Object? isItemNode = mzUnset,
    bool? arrowKeyTraversal,
  }) => MzSliverFocus(
    addTraversalOrders: addTraversalOrders ?? this.addTraversalOrders,
    moveFocusOnRemove: moveFocusOnRemove ?? this.moveFocusOnRemove,
    tabStop: identical(tabStop, mzUnset)
        ? this.tabStop
        : tabStop as MzTabStopCallback?,
    isItemNode: identical(isItemNode, mzUnset)
        ? this.isItemNode
        : isItemNode as bool Function(FocusNode)?,
    arrowKeyTraversal: arrowKeyTraversal ?? this.arrowKeyTraversal,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzSliverFocus &&
          other.runtimeType == runtimeType &&
          other.addTraversalOrders == addTraversalOrders &&
          other.moveFocusOnRemove == moveFocusOnRemove &&
          other.tabStop == tabStop &&
          other.isItemNode == isItemNode &&
          other.arrowKeyTraversal == arrowKeyTraversal);

  @override
  int get hashCode => Object.hash(
    addTraversalOrders,
    moveFocusOnRemove,
    tabStop,
    isItemNode,
    arrowKeyTraversal,
  );

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(
        FlagProperty(
          'addTraversalOrders',
          value: addTraversalOrders,
          ifTrue: 'traversal orders',
        ),
      )
      ..add(
        FlagProperty(
          'moveFocusOnRemove',
          value: moveFocusOnRemove,
          ifFalse: 'focus not moved on remove',
          defaultValue: true,
        ),
      )
      ..add(
        FlagProperty(
          'arrowKeyTraversal',
          value: arrowKeyTraversal,
          ifTrue: 'arrow key traversal',
        ),
      )
      ..add(ObjectFlagProperty<MzTabStopCallback>.has('tabStop', tabStop))
      ..add(
        ObjectFlagProperty<bool Function(FocusNode)>.has(
          'isItemNode',
          isItemNode,
        ),
      );
  }
}
