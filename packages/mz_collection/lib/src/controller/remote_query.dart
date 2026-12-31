/// What a server is asked for the items of a collection.
library;

import 'package:meta/meta.dart';

import '../paging/page_request.dart';
import '../paging/pagination.dart';
import '../query/filter_manager.dart';
import '../query/group_manager.dart';
import '../query/sort_manager.dart';
import 'item_order.dart';
import 'item_places.dart';

/// The filters and sorts that a server evaluates: what it was asked last,
/// whether that differs from what holds now, and whether the items are the
/// answer.
@internal
final class RemoteQuery<T> {
  RemoteQuery(this._places, this._order);

  final ItemPlaces<T> _places;
  final ItemOrder<T> _order;

  // The remote filters' ids and values when the server last saw them.
  int? _askedFilters;

  // The remote sorts' ids and directions when the server last saw them.
  int? _askedSorts;

  // The question the items held answer.
  (int?, int?) _answered = (null, null);

  /// Whether a batch changed the remote filters or sorts: what it leaves is to
  /// be compared when it ends.
  bool isCompareDue = false;

  /// Whether the remote filters are not those the server was asked last.
  bool get filtersChanged => _filters() != _askedFilters;

  /// Whether the remote sorts are not those the server was asked last.
  bool get sortsChanged => _sorts() != _askedSorts;

  /// The signature of the remote filters as they stand now.
  int get currentFilters => _filters();

  /// The signature of the remote filters the server was asked last.
  int? get askedFilters => _askedFilters;

  /// Takes the remote filters of now as asked; returns whether they changed.
  bool askFilters() => _askedFilters != (_askedFilters = _filters());

  /// Takes the remote sorts of now as asked; returns whether they changed.
  bool askSorts() => _askedSorts != (_askedSorts = _sorts());

  /// Whether the items answer what the server was asked last.
  bool get isAnswered => _answered == (_askedFilters, _askedSorts);

  /// Notes that the items answer what the server was asked last.
  void answered() => _answered = (_askedFilters, _askedSorts);

  // What the server sees of the remote filters: those with values (a
  // request leaves out a filter without values), so adding one without
  // values asks nothing, and removing one with values asks again.
  int _filters() => Object.hashAll([
    for (final filter
        in _places.filter?.remoteFilters ?? <Filter<T, dynamic>>[])
      if (filter.isNotEmpty)
        Object.hash(filter.id, Object.hashAllUnordered(filter.values)),
  ]);

  int _sorts() => Object.hashAll([
    for (final sort in _order.sort?.remoteSorts ?? <SortOption<T, dynamic>>[])
      Object.hash(sort.id, sort.sortString),
  ]);

  /// The request for the page of [edge] at [token], with all filters, sorts and
  /// groups of now.
  PageRequest requestFor({
    required PaginationEdge edge,
    required PageToken token,
    required int limit,
    Map<String, dynamic>? extra,
  }) {
    String? searchTerm;
    final searchFilter = _places.filter?.filters
        .whereType<SearchFilter<T>>()
        .firstOrNull;
    if (searchFilter != null && searchFilter.isNotEmpty) {
      searchTerm = searchFilter.query;
    }

    return PageRequest(
      edge: edge,
      token: token,
      limit: limit,
      extra: extra,
      search: searchTerm,
      filters: _places.filter?.filters
          .where((f) => f.isNotEmpty && f is! SearchFilter<T>)
          .map(
            (f) => FilterCriteria(id: f.id, values: f.values.cast<Object?>()),
          )
          .toList(),
      sort: _order.sort?.activeSorts
          .map((s) => SortCriteria(id: s.id, order: s.sortOrder))
          .toList(),
      groups: _places.group?.options
          .map((option) => GroupCriteria(id: option.id, order: option.order))
          .toList(),
    );
  }
}
