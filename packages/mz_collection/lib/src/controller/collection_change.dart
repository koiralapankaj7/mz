/// What a collection reports of a change of its structure.
///
/// @docImport 'collection_controller.dart';
library;

import 'package:meta/meta.dart';

import '../structure/node.dart';

/// How a [CollectionController]'s structure changed, for the notification
/// in progress ([CollectionController.changes]).
@immutable
sealed class CollectionChange {
  const CollectionChange();
}

/// What made a [CollectionController] rebuild its structure
/// ([CollectionRebuilt.cause]): a listener that reacts to some changes and
/// not others (rows that arrived, an expansion, a sort) reads it instead of
/// guessing from the items.
enum CollectionRebuildCause {
  /// Unspecified cause for a [CollectionRebuilt] created outside the
  /// controller.
  ///
  /// The controller itself always reports a specific cause.
  other,

  /// Items came into the collection ([CollectionController.add],
  /// [CollectionController.addAll], an insert or prepend, an upsert of new
  /// keys, a page of the data loader that adds rows), maybe with updates
  /// or removals of others in the same call
  /// ([CollectionController.applyDiff], [CollectionController.upsertAll]).
  added,

  /// Items left the collection, and none came
  /// ([CollectionController.remove], [CollectionController.removeAll],
  /// [CollectionController.clear], an update that empties a group).
  removed,

  /// Items were replaced by new versions of themselves that moved (their
  /// sort, group or tree parent placed them elsewhere); none came or left.
  updated,

  /// Items were moved in the source order ([CollectionController.move]).
  moved,

  /// Every item was replaced ([CollectionController.replaceAll], a
  /// refresh's first page).
  replaced,

  /// Groups or tree branches were expanded or collapsed together
  /// ([CollectionController.setAllExpanded],
  /// [CollectionController.collapseToLevel], or with other changes in one
  /// [CollectionController.batch]).
  expansion,

  /// The sort changed.
  sort,

  /// The filters (search included) changed.
  filter,

  /// The grouping, or its declared sections, changed.
  group,

  /// Paging told items they have children (or no longer): they became, or
  /// stopped being, tree branches.
  paging,

  /// [CollectionController.restoreState] restored a captured state.
  restored,
}

/// Structural rebuild notification requiring readers to re-read positions.
///
/// [cause] identifies what triggered the rebuild. A
/// [CollectionController.batch] merging changes of several causes reports one
/// rebuild per cause.
final class CollectionRebuilt extends CollectionChange {
  /// Creates a [CollectionRebuilt] change with the given [cause] (defaults to
  /// [CollectionRebuildCause.other]).
  const CollectionRebuilt({this.cause = CollectionRebuildCause.other})
    : reread = const [];

  /// Creates an internal [CollectionRebuilt] that names the items to [reread].
  @internal
  const CollectionRebuilt.of(this.cause, {required this.reread});

  /// Cause that triggered the rebuild.
  final CollectionRebuildCause cause;

  /// Items that can be the same objects as before with other contents: what a
  /// reader keeps of them by identity is out of date.
  @internal
  final List<Object?> reread;
}

/// Change emitted when an item is inserted at [index] in section [nodeId].
final class CollectionItemInserted extends CollectionChange {
  /// Creates a [CollectionItemInserted] change for section [nodeId] at [index].
  ///
  /// [isNew] defaults to `true`.
  const CollectionItemInserted(this.nodeId, this.index, {this.isNew = true})
    : section = null,
      entry = null;

  /// Creates an internal [CollectionItemInserted] for [item] in [section].
  ///
  /// [isNew] defaults to `true`.
  @internal
  CollectionItemInserted.inSection(
    Node<Object?> this.section,
    this.index,
    Object? item, {
    this.isNew = true,
  }) : nodeId = section.id,
       entry = (item,);

  /// Whether the item newly entered the collection with this change (such as
  /// from an add or page load).
  ///
  /// `false` when an existing item moved to a new section or index (following
  /// a [CollectionItemRemoved] from its previous position) or became visible
  /// after an update.
  final bool isNew;

  /// The inserted item, when the controller reported the change (a record,
  /// as the item may be `null`): readers follow it without a pass over the
  /// section, where later changes may have moved it from [index].
  final (Object?,)? entry;

  /// Id of the section ([Node.id]); `'root'` for top-level items.
  final String nodeId;

  /// The section itself, when the controller reported the change: ids can
  /// repeat (a tree branch keyed `'root'` has the root's id), sections cannot.
  @internal
  final Node<Object?>? section;

  /// Index among the section's items after the insertion.
  final int index;
}

/// The item at [index] among the items of section [nodeId] was removed.
final class CollectionItemRemoved extends CollectionChange {
  /// Creates a removal.
  const CollectionItemRemoved(this.nodeId, this.index, [this.key])
    : section = null,
      entry = null;

  /// Creates an internal [CollectionItemRemoved] for [item] from [section].
  @internal
  CollectionItemRemoved.inSection(
    Node<Object?> this.section,
    this.index,
    this.key,
    Object? item,
  ) : nodeId = section.id,
      entry = (item,);

  /// The removed item, when the controller reported the change (a record,
  /// as the item may be `null`).
  @internal
  final (Object?,)? entry;

  /// Id of the section ([Node.id]); `'root'` for top-level items.
  final String nodeId;

  /// The section itself, when the controller reported the change: ids can
  /// repeat (a tree branch keyed `'root'` has the root's id), sections cannot.
  @internal
  final Node<Object?>? section;

  /// Index among the section's items before the removal.
  final int index;

  /// Key of the removed item, or `null` when unavailable.
  ///
  /// Provided so listeners tracking per-key state can react even though the
  /// item is no longer present in its section.
  final String? key;
}

/// Change emitted when the item at [index] in section [nodeId] is replaced in
/// place by a new version with the same key.
final class CollectionItemUpdated extends CollectionChange {
  /// Creates an in-place [CollectionItemUpdated] change.
  const CollectionItemUpdated(this.nodeId, this.index)
    : section = null,
      replacement = null;

  /// Creates an internal [CollectionItemUpdated] in [section] replacing
  /// [previous] with [item].
  @internal
  CollectionItemUpdated.inSection(
    Node<Object?> this.section,
    this.index,
    Object? previous,
    Object? item,
  ) : nodeId = section.id,
      replacement = (previous, item);

  /// The item before and after the update, when the controller reported
  /// the change: readers follow it without a pass over the section, where
  /// later changes may have moved it from [index]. The same object twice when
  /// it was changed in place.
  final (Object?, Object?)? replacement;

  /// Id of the section ([Node.id]); `'root'` for top-level items.
  final String nodeId;

  /// The section itself, when the controller reported the change: ids can
  /// repeat (a tree branch keyed `'root'` has the root's id), sections cannot.
  @internal
  final Node<Object?>? section;

  /// Index among the section's items (unchanged by the update).
  final int index;
}

/// Change emitted when section [nodeId] moves from [from] to [to] among its
/// parent's children without altering its descendant items or subsections.
///
/// Reported after an item mutation when sections tied under their group sort
/// reorder according to their first items.
final class CollectionSectionMoved extends CollectionChange {
  /// Creates a [CollectionSectionMoved] change.
  const CollectionSectionMoved(this.nodeId, this.from, this.to)
    : section = null;

  /// Creates an internal [CollectionSectionMoved] for [section].
  @internal
  CollectionSectionMoved.inSection(
    Node<Object?> this.section,
    this.from,
    this.to,
  ) : nodeId = section.id;

  /// Id of the section ([Node.id]).
  final String nodeId;

  /// The section itself, when the controller reported the change: ids can
  /// repeat (a tree branch keyed `'root'` has the root's id), sections cannot.
  @internal
  final Node<Object?>? section;

  /// Index among its parent's children before the move.
  final int from;

  /// Index among its parent's children after the move.
  final int to;
}

/// Loading state, tokens or child hints changed (the structure did not).
final class CollectionPagingChanged extends CollectionChange {
  /// Creates a paging change.
  const CollectionPagingChanged();
}

/// Section [nodeId] was expanded or collapsed.
final class CollectionExpansionChanged extends CollectionChange {
  /// Creates an expansion change.
  const CollectionExpansionChanged(this.nodeId) : section = null;

  /// Creates an internal [CollectionExpansionChanged] for [section].
  @internal
  CollectionExpansionChanged.inSection(Node<Object?> this.section)
    : nodeId = section.id;

  /// Id of the section ([Node.id]).
  final String nodeId;

  /// The section itself, when the controller reported the change: ids can
  /// repeat (a tree branch keyed `'root'` has the root's id), sections cannot.
  @internal
  final Node<Object?>? section;
}
