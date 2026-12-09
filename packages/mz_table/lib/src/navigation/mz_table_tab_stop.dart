import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';

// ============================================================================
// One Tab stop: the WAI-ARIA grid pattern
// ============================================================================
//
// A table is one stop in the Tab order. Of its focus nodes (the rows'
// keyboard node, the header cells', the filter boxes', widgets in cells)
// Tab reaches the one that last had the focus; from any of them Tab
// leaves the table. The arrows move between them (the header's, the
// filter row's and the rows' keys). Only the Tab order changes: the
// directional traversal still reaches every node.

/// A table's Tab order ([MzTableTabStop]): an [OrderedTraversalPolicy] that
/// keeps, of a group's members, the one that holds the focus, else the one that
/// holds [stop], else the one that holds [home] ([oneStop]).
///
/// The table's rows ([entry]), header and filter row order their nodes by it
/// too ([of]).
@internal
class MzTableTraversalPolicy extends OrderedTraversalPolicy {
  // The nodes Tab enters at, which move with the focus: the policy stays
  // the same object (its group keeps its directional history).
  final _anchors = _MzTabAnchors();

  /// The node of the table that last had the focus.
  FocusNode? get stop => _anchors.stop;
  set stop(FocusNode? node) => _anchors.stop = node;

  /// Where Tab enters before a node of the table had the focus (the rows'
  /// keyboard node), or null for the first node.
  FocusNode? get home => _anchors.home;
  set home(FocusNode? node) => _anchors.home = node;

  /// The policy of the table around [context], or null outside a table.
  static MzTableTraversalPolicy? of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_MzTabStopScope>()?.policy;

  /// Of [members], the one that holds [current] (itself, or the group it is
  /// in), else the one that holds [stop], else [home]; none when the node that
  /// should be the stop is elsewhere in the table, and all of them when neither
  /// [stop] nor [home] can take the focus (Tab enters at the first).
  ///
  /// O(members + depth).
  List<FocusNode> oneStop(Iterable<FocusNode> members, FocusNode? current) {
    final set = members.toSet();
    FocusNode? holder(FocusNode node) {
      for (FocusNode? at = node; at != null; at = at.parent) {
        if (set.contains(at)) return at;
      }
      return null;
    }

    if (current != null) {
      if (holder(current) case final held?) return [held];
    }
    for (final anchor in [stop, home]) {
      // Gone (an editor that closed, a header cell scrolled out), or
      // passed by Tab (a table without rows).
      if (anchor == null ||
          anchor.parent == null ||
          !anchor.canRequestFocus ||
          anchor.skipTraversal) {
        if (anchor != null &&
            anchor.parent == null &&
            identical(anchor, _anchors.stop)) {
          _anchors.stop = null;
        }
        continue;
      }
      return [?holder(anchor)];
    }
    return set.toList();
  }

  /// The node Tab enters the table's rows at (`MzSliverFocus.tabStop`):
  /// before [stop] or [home], the first that holds a node Tab reaches (a
  /// header without focusable cells holds none).
  FocusNode? entry(List<FocusNode> nodes) => oneStop(nodes, null)
      .where(
        (node) =>
            (node.canRequestFocus && !node.skipTraversal) ||
            node.traversalDescendants.isNotEmpty,
      )
      .firstOrNull;

  @override
  Iterable<FocusNode> sortDescendants(
    Iterable<FocusNode> descendants,
    FocusNode currentNode,
  ) => super.sortDescendants(oneStop(descendants, currentNode), currentNode);
}

class _MzTabAnchors {
  FocusNode? stop;
  FocusNode? home;
}

/// Makes [child] (a table's sliver) one Tab stop by [policy]: it follows
/// the focus inside it as it moves ([MzTableTraversalPolicy.stop]), and,
/// with [revealFocused], scrolls a widget in a body cell into view as it
/// takes the focus (`MzTableNavigation.revealFocusedCells`).
@internal
class MzTableTabStop extends StatefulWidget {
  const MzTableTabStop({
    required this.policy,
    required this.child,
    this.revealFocused = false,
    super.key,
  });

  final MzTableTraversalPolicy policy;

  /// Whether a widget in a body cell that takes the focus scrolls into
  /// view.
  final bool revealFocused;

  final Widget child;

  @override
  State<MzTableTabStop> createState() => _MzTableTabStopState();
}

class _MzTableTabStopState extends State<MzTableTabStop> {
  bool _focused = false;

  void _follow(bool focused) {
    if (focused == _focused) return;
    _focused = focused;
    if (focused) {
      FocusManager.instance.addListener(_record);
      _record();
    } else {
      FocusManager.instance.removeListener(_record);
      if (widget.policy.stop?.parent == null) widget.policy.stop = null;
    }
  }

  // The focus moved inside the table: Tab comes back to it, and a widget
  // of a body cell that took it shows (as `EditableText` shows itself on
  // focus), as the focus change applies, before the frame that paints it.
  void _record() {
    if (!_focused) return;
    final focus = FocusManager.instance.primaryFocus;
    widget.policy.stop = focus?.parent == null ? null : focus;
    if (!widget.revealFocused || focus == null) return;
    final render = focus.context?.findRenderObject();
    if (render != null && render.attached && mzInBodyCell(render)) {
      render.showOnScreen();
    }
  }

  @override
  void dispose() {
    if (_focused) FocusManager.instance.removeListener(_record);
    widget.policy.stop = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _MzTabStopScope(
    policy: widget.policy,
    child: Focus(
      canRequestFocus: false,
      skipTraversal: true,
      includeSemantics: false,
      onFocusChange: _follow,
      child: FocusTraversalGroup(policy: widget.policy, child: widget.child),
    ),
  );
}

class _MzTabStopScope extends InheritedWidget {
  const _MzTabStopScope({required this.policy, required super.child});

  final MzTableTraversalPolicy policy;

  @override
  bool updateShouldNotify(_MzTabStopScope oldWidget) =>
      !identical(policy, oldWidget.policy);
}
