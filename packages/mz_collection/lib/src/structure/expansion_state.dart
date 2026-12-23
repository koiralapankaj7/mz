import 'package:meta/meta.dart';

import 'collapse_snapshot.dart';
import 'group_id.dart';

/// What a node of a collection is to its [ExpansionState].
@internal
enum ExpansionRole {
  /// The root: always open.
  root,

  /// A group, known by its group id.
  group,

  /// A tree item with children, known by its item key.
  branch,
}

/// How a node of a collection reads and writes the collection's
/// [ExpansionState]; nodes of one grouping option share one.
@internal
@immutable
final class NodeExpansion {
  /// The scope of nodes with [role]; groups say whether they start open.
  const NodeExpansion(this.state, this.role, {this.startsExpanded = true});

  /// The collection's one record.
  final ExpansionState state;

  /// What the nodes are.
  final ExpansionRole role;

  /// Whether a group nobody decided about is open.
  final bool startsExpanded;

  /// Whether the node [id] at [depth] (1 below the root) is open.
  bool isExpanded(String id, int depth) => switch (role) {
    .root => true,
    .group => state.isGroupExpanded(
      id,
      depth,
      startsExpanded: startsExpanded,
    ),
    .branch => state.isBranchExpanded(id, () => depth),
  };

  /// Records that the node [id] was opened or closed.
  void setExpanded(String id, {required bool expanded}) => switch (role) {
    .root => null,
    .group => state.setGroup(id, expanded: expanded),
    .branch => state.setBranch(id, expanded: expanded),
  };
}

/// The one record of which groups and tree branches of a collection are
/// open, for groups on screen, hidden ones and ones that have not loaded.
///
/// Nodes come and go with the data and read it; nothing copies it.
@internal
final class ExpansionState {
  /// The record of a collection whose tree branches start open or closed.
  ExpansionState({required this.branchesStartExpanded});

  /// Whether a tree branch nobody decided about is open.
  final bool branchesStartExpanded;

  // The depth down to which everything was last opened (and closed below),
  // or null when nothing was decided for all of them.
  int? _base;

  // What was decided for one group (by id) or tree branch (by item key).
  final Map<String, bool> _groups = {};
  final Map<String, bool> _branches = {};

  // Decisions from a snapshot without a version, by the id a group had
  // then, until the group appears ([groupAppeared]).
  final Map<String, bool> _unmatched = {};

  // The filter's view on the structure shown, and that of a filter whose
  // rebuild has not finished; null without one.
  _FilterView? _view;
  _FilterView? _nextView;
  bool _opensMatches = false;

  /// Whether the group [id] at [depth] is open.
  bool isGroupExpanded(String id, int depth, {required bool startsExpanded}) =>
      _groups[id] ?? _baseAt(() => depth) ?? startsExpanded;

  /// Whether the tree branch [key] is open.
  bool isBranchExpanded(String key, int Function() depth) =>
      (_opensMatches && (_view?.opens(key) ?? false)) ||
      (_branches[key] ?? _baseAt(depth) ?? branchesStartExpanded);

  /// What was decided for the group [id] itself, if anything.
  bool? groupChoice(String id) => _groups[id];

  /// What was decided for the tree branch [key] itself, if anything.
  bool? branchChoice(String key) => _branches[key];

  bool? _baseAt(int Function() depth) => switch (_base) {
    null => null,
    0 => false,
    CollapseSnapshot.allLevels => true,
    final base => depth() <= base,
  };

  /// Decides for the group [id], loaded or not.
  void setGroup(String id, {required bool expanded}) => _groups[id] = expanded;

  /// Decides for the tree branch [key], loaded or not.
  void setBranch(String key, {required bool expanded}) {
    _branches[key] = expanded;
    _view?.decided.add(key);
    _nextView?.decided.add(key);
  }

  /// Opens everything down to [depth] and closes the rest, whatever was
  /// decided before. Returns whether that changed the record.
  bool setAll(int depth) {
    final changed =
        _base != depth ||
        _groups.isNotEmpty ||
        _branches.isNotEmpty ||
        _unmatched.isNotEmpty ||
        (_opensMatches && !(_view?.ended ?? true));
    _clear();
    _base = depth;
    _view?.ended = true;
    _nextView?.ended = true;
    return changed;
  }

  void _clear() {
    _base = null;
    _groups.clear();
    _branches.clear();
    _unmatched.clear();
  }

  /// The filter changed: the branches of its matches open again, once the
  /// structure shows them ([structureBuilt]).
  void filterChanged() => _nextView = _FilterView();

  /// The structure was built anew, [filtered] or not; [opensMatches] when it
  /// is a tree whose filter opens the branches of the matches.
  void structureBuilt({required bool filtered, required bool opensMatches}) {
    _view = filtered ? _nextView ?? _view ?? _FilterView() : null;
    _nextView = null;
    _opensMatches = opensMatches;
  }

  /// Whether decisions wait for groups to appear ([groupAppeared]).
  bool get hasUnmatched => _unmatched.isNotEmpty;

  /// Moves what a snapshot without a version decided for the group [id] to
  /// that id, unless something was decided for it since.
  void groupAppeared(String id) {
    if (_unmatched.isEmpty) return;
    final byOldId = _unmatched.remove(unversionedGroupId(id));
    final choice = _unmatched.remove(id) ?? byOldId;
    if (choice != null) _groups.putIfAbsent(id, () => choice);
  }

  /// This record, for [restore].
  CollapseSnapshot capture() => CollapseSnapshot.recorded(
    base: _base,
    groups: _groups,
    branches: _branches,
    unversioned: _unmatched,
  );

  /// Replaces this record by [snapshot]. A filter opens the branches of its
  /// matches again: a snapshot does not hold what the filter showed.
  ///
  /// Ids without a version can name [groups] and tree [branches]; the caller
  /// says which of them the collection can have.
  void restore(
    CollapseSnapshot snapshot, {
    required bool groups,
    required bool branches,
  }) {
    _clear();
    _base = snapshot.base;
    _groups.addAll(snapshot.groups);
    _branches.addAll(snapshot.branches);
    if (groups) _unmatched.addAll(snapshot.unversioned);
    if (branches) {
      snapshot.unversioned.forEach((id, expanded) {
        _branches.putIfAbsent(id, () => expanded);
      });
    }
    if (_view != null) _view = _FilterView();
    if (_nextView != null) _nextView = _FilterView();
  }
}

// What a filter opens to show its matches: every branch until it, or all of
// them, are opened or closed by hand.
final class _FilterView {
  final decided = <String>{};
  bool ended = false;

  bool opens(String key) => !ended && !decided.contains(key);
}
