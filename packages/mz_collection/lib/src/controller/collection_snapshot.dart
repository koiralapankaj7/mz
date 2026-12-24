/// The state of a collection as one value, to keep or to link to.
///
/// @docImport 'collection_controller.dart';
library;

import 'package:meta/meta.dart';

import '../paging/pagination.dart';
import '../query/filter_manager.dart';
import '../query/group_manager.dart';
import '../query/sort_manager.dart';
import '../selection/selection_manager.dart';
import '../structure/node.dart';

const Object _unset = Object();

/// {@template mz_collection.collection_snapshot}
/// A combined snapshot of all collection state components.
///
/// Aggregates snapshots from:
/// - [FilterSnapshot] - Active filter values
/// - [SortSnapshot] - Active sort options and orders
/// - [GroupSnapshot] - Active grouping configuration
/// - [SelectionSnapshot] - Selected item keys
/// - [CollapseSnapshot] - Collapsed node IDs
/// - [PaginationSnapshot] - Current page/offset positions
///
/// Suitable for complete state persistence or deep linking.
/// {@endtemplate}
@immutable
class CollectionSnapshot {
  /// Creates a collection snapshot with the given components.
  const CollectionSnapshot({
    this.filter,
    this.sort,
    this.group,
    this.selection,
    this.collapse,
    this.pagination,
  });

  /// Creates an empty [CollectionSnapshot] with all components set to `null`.
  ///
  /// Restoring an empty snapshot leaves existing controller state unchanged;
  /// resetting a controller requires restoring a snapshot captured from a
  /// clean controller (or `CollectionSnapshot.fromQueryString('')`).
  const CollectionSnapshot.empty()
    : filter = null,
      sort = null,
      group = null,
      selection = null,
      collapse = null,
      pagination = null;

  /// Creates a snapshot from a JSON map.
  ///
  /// Like [CollectionSnapshot.fromQueryString], malformed component values
  /// (non-maps) are skipped instead of throwing, and maps without `String`
  /// type arguments are accepted by keeping their `String`-keyed entries.
  factory CollectionSnapshot.fromJson(Map<String, dynamic> json) {
    final filter = _snapshotJsonMap(json['filter']);
    final sort = _snapshotJsonMap(json['sort']);
    final group = _snapshotJsonMap(json['group']);
    final selection = _snapshotJsonMap(json['selection']);
    final collapse = _snapshotJsonMap(json['collapse']);
    final pagination = _snapshotJsonMap(json['pagination']);
    return CollectionSnapshot(
      filter: filter != null ? FilterSnapshot.fromJson(filter) : null,
      sort: sort != null ? SortSnapshot.fromJson(sort) : null,
      group: group != null ? GroupSnapshot.fromJson(group) : null,
      selection: selection != null
          ? SelectionSnapshot.fromJson(selection)
          : null,
      collapse: collapse != null ? CollapseSnapshot.fromJson(collapse) : null,
      pagination: pagination != null
          ? PaginationSnapshot.fromJson(pagination)
          : null,
    );
  }

  /// Creates a snapshot from a URL query string.
  ///
  /// Every component is parsed, so state missing from the query (all of it
  /// for an empty query) restores as empty, the way [toQueryString] leaves
  /// empty state out.
  factory CollectionSnapshot.fromQueryString(String queryString) {
    return CollectionSnapshot(
      filter: FilterSnapshot.fromQueryString(queryString),
      sort: SortSnapshot.fromQueryString(queryString),
      group: GroupSnapshot.fromQueryString(queryString),
      selection: SelectionSnapshot.fromQueryString(queryString),
      collapse: CollapseSnapshot.fromQueryString(queryString),
      pagination: PaginationSnapshot.fromQueryString(queryString),
    );
  }

  static Map<String, dynamic>? _snapshotJsonMap(Object? raw) {
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) {
      return {
        for (final MapEntry(:key, :value) in raw.entries)
          if (key is String) key: value,
      };
    }
    return null;
  }

  /// Filter state snapshot.
  final FilterSnapshot? filter;

  /// Sort state snapshot.
  final SortSnapshot? sort;

  /// Group state snapshot.
  final GroupSnapshot? group;

  /// Selection state snapshot.
  final SelectionSnapshot? selection;

  /// Collapse state snapshot.
  final CollapseSnapshot? collapse;

  /// Pagination state snapshot.
  final PaginationSnapshot? pagination;

  /// Whether all components are empty/`null`.
  bool get isEmpty =>
      (filter?.isEmpty ?? true) &&
      (sort?.isEmpty ?? true) &&
      (group?.isEmpty ?? true) &&
      (selection?.isEmpty ?? true) &&
      (collapse?.isEmpty ?? true) &&
      (pagination?.isEmpty ?? true);

  /// Whether any component has state.
  bool get isNotEmpty => !isEmpty;

  /// Converts this snapshot to a JSON-serializable map.
  Map<String, dynamic> toJson() {
    final json = <String, dynamic>{};

    // An empty filter map is kept: restoring it clears the filters.
    final filterJson = filter?.toJson();
    if (filterJson != null) {
      json['filter'] = filterJson;
    }

    final sortJson = sort?.toJson();
    if (sortJson != null) {
      json['sort'] = sortJson;
    }

    final groupJson = group?.toJson();
    if (groupJson != null) {
      json['group'] = groupJson;
    }

    final selectionJson = selection?.toJson();
    if (selectionJson != null) {
      json['selection'] = selectionJson;
    }

    final collapseJson = collapse?.toJson();
    if (collapseJson != null) {
      json['collapse'] = collapseJson;
    }

    final paginationJson = pagination?.toJson();
    if (paginationJson != null) {
      json['pagination'] = paginationJson;
    }

    return json;
  }

  /// Converts this snapshot to a URL query string.
  String toQueryString() {
    final parts = <String>[];

    final filterQuery = filter?.toQueryString();
    if (filterQuery != null && filterQuery.isNotEmpty) {
      parts.add(filterQuery);
    }

    final sortQuery = sort?.toQueryString();
    if (sortQuery != null && sortQuery.isNotEmpty) {
      parts.add(sortQuery);
    }

    final groupQuery = group?.toQueryString();
    if (groupQuery != null && groupQuery.isNotEmpty) {
      parts.add(groupQuery);
    }

    final selectionQuery = selection?.toQueryString();
    if (selectionQuery != null && selectionQuery.isNotEmpty) {
      parts.add(selectionQuery);
    }

    final collapseQuery = collapse?.toQueryString();
    if (collapseQuery != null && collapseQuery.isNotEmpty) {
      parts.add(collapseQuery);
    }

    final paginationQuery = pagination?.toQueryString();
    if (paginationQuery != null && paginationQuery.isNotEmpty) {
      parts.add(paginationQuery);
    }

    return parts.join('&');
  }

  /// This snapshot with what changed between two others: [from], and the later
  /// [to]. So a stored state that arrives late is restored without undoing what
  /// a user did meanwhile.
  ///
  /// What is changed by name is taken by that name: a filter by its id, with
  /// all its values (the text of a search is those of its filter), and a group
  /// or branch that was opened or closed by its key. What is set as one choice
  /// is taken as one: the selection, the sort, the grouping and the pages.
  ///
  /// A value that was changed and changed back is no change.
  CollectionSnapshot withChanges({
    required CollectionSnapshot from,
    required CollectionSnapshot to,
  }) => CollectionSnapshot(
    filter: switch ((filter, from.filter, to.filter)) {
      (final mine?, final from, final to?) => mine.withChanges(
        from ?? const FilterSnapshot.empty(),
        to,
      ),
      (_, final from, final to) => from == to ? filter : to,
    },
    sort: from.sort == to.sort ? sort : to.sort,
    group: from.group == to.group ? group : to.group,
    selection: from.selection == to.selection ? selection : to.selection,
    collapse: switch ((collapse, from.collapse, to.collapse)) {
      (final mine?, final from?, final to?) => mine.withChanges(from, to),
      (_, final from, final to) => from == to ? collapse : to,
    },
    pagination: from.pagination == to.pagination ? pagination : to.pagination,
  );

  /// Creates a copy with modified components.
  ///
  /// Pass `null` explicitly for any component to clear it; omit it to preserve
  /// the existing component.
  CollectionSnapshot copyWith({
    Object? filter = _unset,
    Object? sort = _unset,
    Object? group = _unset,
    Object? selection = _unset,
    Object? collapse = _unset,
    Object? pagination = _unset,
  }) {
    return CollectionSnapshot(
      filter: identical(filter, _unset)
          ? this.filter
          : filter as FilterSnapshot?,
      sort: identical(sort, _unset) ? this.sort : sort as SortSnapshot?,
      group: identical(group, _unset) ? this.group : group as GroupSnapshot?,
      selection: identical(selection, _unset)
          ? this.selection
          : selection as SelectionSnapshot?,
      collapse: identical(collapse, _unset)
          ? this.collapse
          : collapse as CollapseSnapshot?,
      pagination: identical(pagination, _unset)
          ? this.pagination
          : pagination as PaginationSnapshot?,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! CollectionSnapshot) return false;
    return filter == other.filter &&
        sort == other.sort &&
        group == other.group &&
        selection == other.selection &&
        collapse == other.collapse &&
        pagination == other.pagination;
  }

  @override
  int get hashCode =>
      Object.hash(filter, sort, group, selection, collapse, pagination);

  @override
  String toString() {
    final parts = <String>[];
    if (filter?.isNotEmpty ?? false) parts.add('filter');
    if (sort?.isNotEmpty ?? false) parts.add('sort');
    if (group?.isNotEmpty ?? false) parts.add('group');
    if (selection?.isNotEmpty ?? false) parts.add('selection');
    if (collapse?.isNotEmpty ?? false) parts.add('collapse');
    if (pagination?.isNotEmpty ?? false) parts.add('pagination');
    return 'CollectionSnapshot(${parts.join(', ')})';
  }
}
