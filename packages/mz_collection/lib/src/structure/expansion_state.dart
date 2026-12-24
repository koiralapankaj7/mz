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

  /// Whether the node [id] at [depth] (1 below the root) is open, or was by
  /// the [earlier] record.
  bool isExpanded(String id, int depth, {ExpansionState? earlier}) {
    final record = earlier ?? state;
    return switch (role) {
      .root => true,
      .group => record.isGroupExpanded(
        id,
        depth,
        startsExpanded: startsExpanded,
      ),
      .branch => record.isBranchExpanded(
        id,
        () => (groups: 0, branches: depth),
      ),
    };
  }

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
  /// The record of a collection whose tree branches start open down to a
  /// level.
  ExpansionState({required this.branchesStartOpenTo});

  /// How many levels of tree branches nobody decided about are open:
  /// [CollapseSnapshot.allLevels] for all of them.
  int branchesStartOpenTo;

  // The depth down to which everything was last opened (and closed below),
  // or null when nothing was decided for all of them.
  int? _base;

  // What was decided for one group (by id) or tree branch (by item key).
  final Map<String, bool> _groups = {};
  final Map<String, bool> _branches = {};

  // Decisions from a snapshot without a version, by the ids groups had
  // then, and the option ids of the grouping those are for ([groupedBy]).
  final Map<String, bool> _unversioned = {};
  List<String> _unversionedGrouping = const [];

  // [_unversionedGrouping] before the batch that is changing the grouping.
  List<String> _settledGrouping = const [];

  // The filter's view on the structure shown, and that of a filter whose
  // rebuild has not finished; null without one.
  _FilterView? _view;
  _FilterView? _nextView;
  bool _opensMatches = false;

  /// Whether the group [id] at [depth] is open.
  bool isGroupExpanded(String id, int depth, {required bool startsExpanded}) =>
      groupChoice(id) ??
      (_base == null ? startsExpanded : _opens(_base!, () => depth));

  /// Whether the tree branch [key] is open; [levels] says how many groups it
  /// is in, and the level it has among the branches there (1 for a root).
  ///
  /// The filter opens the branches of its matches: not [inFilter] for one it
  /// does not show.
  bool isBranchExpanded(
    String key,
    ({int groups, int branches}) Function() levels, {
    bool inFilter = true,
  }) {
    if (inFilter && _opensMatches && (_view?.opens(key) ?? false)) return true;
    if (_branches[key] case final choice?) return choice;
    return switch (_base) {
      null => _opens(branchesStartOpenTo, () => levels().branches),
      final base => _opens(base, () {
        final (:groups, :branches) = levels();
        return groups + branches;
      }),
    };
  }

  /// What was decided for the group [id] itself, if anything.
  ///
  /// An id a group has now goes before the one it had without a version, which
  /// several groups can share.
  bool? groupChoice(String id) {
    if (_groups[id] case final choice?) return choice;
    if (_unversioned.isEmpty || !isGroupId(id)) return null;
    return _unversioned[id] ??
        (_startsWith(_unversionedGrouping, groupOptionsOf(id))
            ? _unversioned[unversionedGroupIdOf(id)]
            : null);
  }

  static bool _startsWith(List<String> all, List<String> first) =>
      first.length <= all.length &&
      first.indexed.every((option) => all[option.$1] == option.$2);

  /// What was decided for the tree branch [key] itself, if anything.
  bool? branchChoice(String key) => _branches[key];

  // Whether opening everything down to [level] opens what is at [depth].
  static bool _opens(int level, int Function() depth) => switch (level) {
    0 => false,
    CollapseSnapshot.allLevels => true,
    _ => depth() <= level,
  };

  /// Decides for the group [id], loaded or not.
  void setGroup(String id, {required bool expanded}) => _groups[id] = expanded;

  /// Decides for the tree branch [key], loaded or not.
  void setBranch(String key, {required bool expanded}) {
    _branches[key] = expanded;
    _view?.decided?.add(key);
    _nextView?.decided?.add(key);
  }

  /// The tree branch [key] goes on as [newKey], which keeps what was decided
  /// for it itself.
  void renameBranch(String key, String newKey) {
    if (_branches.remove(key) case final expanded?) {
      _branches.putIfAbsent(newKey, () => expanded);
    }
    for (final decided in [_view?.decided, _nextView?.decided].nonNulls) {
      if (decided.remove(key)) decided.add(newKey);
    }
  }

  /// Opens everything down to [depth] and closes the rest, whatever was
  /// decided before.
  void setAll(int depth) {
    _clear();
    _base = depth;
    _view?.decided = null;
    _nextView?.decided = null;
  }

  /// A record that keeps saying what is open now, whatever changes in this one.
  ExpansionState copy() =>
      ExpansionState(branchesStartOpenTo: branchesStartOpenTo)
        .._base = _base
        .._groups.addAll(_groups)
        .._branches.addAll(_branches)
        .._unversioned.addAll(_unversioned)
        .._unversionedGrouping = _unversionedGrouping
        .._view = _view?.copy()
        .._opensMatches = _opensMatches;

  void _clear() {
    _base = null;
    _groups.clear();
    _branches.clear();
    _unversioned.clear();
    _unversionedGrouping = _settledGrouping = const [];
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

  /// The collection is grouped by the options [optionIds], outermost first,
  /// or not at all: the first grouping after a snapshot without a version is
  /// the one its ids name groups of, with the levels added to it since.
  ///
  /// Not [settled] while a batch can still change it: a batch is one change.
  void groupedBy(Iterable<String> optionIds, {required bool settled}) {
    if (_unversioned.isEmpty) return;
    final options = [...optionIds];
    _unversionedGrouping = _startsWith(options, _settledGrouping)
        ? options
        : _settledGrouping;
    if (settled) _settledGrouping = _unversionedGrouping;
  }

  /// This record, for [restore], with what was decided under the filter when
  /// the collection is [filtered].
  CollapseSnapshot capture({required bool filtered}) =>
      CollapseSnapshot.recorded(
        base: _base,
        groups: _groups,
        branches: _branches,
        unversioned: _unversioned,
        unversionedGrouping: _unversionedGrouping,
        decidedInFilter: filtered
            ? (_nextView ?? _view ?? _FilterView()).decided
            : const {},
      );

  /// Replaces this record by [snapshot], with what was decided under its
  /// filter when the collection is [filtered] too.
  ///
  /// Ids without a version can name [groups] and tree [branches]; the caller
  /// says which of them the collection can have.
  void restore(
    CollapseSnapshot snapshot, {
    required bool groups,
    required bool branches,
    required bool filtered,
  }) {
    _clear();
    _base = snapshot.base;
    _groups.addAll(snapshot.groups);
    _branches.addAll(snapshot.branches);
    if (groups) {
      _unversioned.addAll(snapshot.unversioned);
      _unversionedGrouping = _settledGrouping = snapshot.unversionedGrouping;
    }
    if (branches) {
      snapshot.unversioned.forEach((id, expanded) {
        _branches.putIfAbsent(id, () => expanded);
      });
    }
    if (!filtered) return;
    _nextView = _FilterView(snapshot.decidedInFilter);
    if (_view != null) _view = _nextView;
  }
}

// What a filter opens to show its matches: every branch until it, or all of
// them, are opened or closed by hand.
final class _FilterView {
  _FilterView([Set<String>? decided = const {}])
    : decided = decided == null ? null : {...decided};

  // The branches opened or closed by hand; null for all of them.
  Set<String>? decided;

  bool opens(String key) => !(decided?.contains(key) ?? true);

  _FilterView copy() => _FilterView(decided);
}
