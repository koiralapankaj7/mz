/// What a collection asks its data loader for.
///
/// @docImport '../controller/collection_controller.dart';
library;

import 'package:meta/meta.dart';

import '../../pagination.dart' as paging;
import '../query/filter_manager.dart';
import '../query/group_manager.dart';
import '../query/sort_manager.dart';
import 'pagination.dart';

/// Signature for loading a page of items for [CollectionController].
///
/// Supplied to [CollectionController.new] via `dataLoader` to fetch pages from
/// external APIs, databases, or repositories.
///
/// ## Example
///
/// ```dart
/// final controller = CollectionController<User>(
///   keyOf: (user) => user.id,
///   dataLoader: (request) async {
///     final response = await api.fetchUsers(
///       offset: request.token is OffsetToken
///           ? (request.token as OffsetToken).offset
///           : 0,
///       limit: request.limit,
///     );
///     return PageResponse(
///       items: response.users,
///       nextToken: response.hasMore
///           ? PageToken.offset(response.nextOffset)
///           : PageToken.end,
///     );
///   },
/// );
/// ```
typedef DataLoader<T> = Future<PageResponse<T>> Function(PageRequest request);

/// {@template mz_collection.page_request}
/// Request for fetching a page of data.
///
/// Contains all context needed for the fetch: edge, token, limit, and
/// optional filter/sort/group criteria.
///
/// The controller fills the criteria from every active filter, sort and
/// grouping option, whatever its [TransformSource]: local ones are listed
/// too (they only differ in that changing them does not refresh). A loader
/// that forwards criteria to a server should skip the ids it does not
/// handle there.
/// {@endtemplate}
@immutable
class PageRequest implements paging.PaginationRequest {
  /// Creates a [PageRequest].
  ///
  /// Defaults to [PaginationEdge.trailing], [PageToken.empty], and a [limit]
  /// of `20`.
  const PageRequest({
    this.edge = PaginationEdge.trailing,
    this.token = PageToken.empty,
    this.limit = 20,
    this.search,
    this.filters,
    this.sort,
    this.group,
    this.groups,
    this.extra,
  }) : assert(group == null || groups == null, 'Use group or groups, not both');

  /// Creates a page request from query parameters.
  factory PageRequest.fromQueryParams(
    Map<String, String> params, {
    PaginationEdge edge = PaginationEdge.trailing,
  }) {
    final PageToken token;
    if (int.tryParse(params['offset'] ?? '') case final int offset
        when offset >= 0) {
      token = PageToken.offset(offset);
    } else if (params['cursor'] case final String cursor
        when cursor.isNotEmpty) {
      token = PageToken.cursor(cursor);
    } else {
      token = PageToken.empty;
    }
    final parsedLimit = int.tryParse(params['limit'] ?? '');
    final rawSearch = params['search'];

    return PageRequest(
      edge: edge,
      token: token,
      limit: parsedLimit != null && parsedLimit > 0 ? parsedLimit : 20,
      search: rawSearch != null && rawSearch.isNotEmpty ? rawSearch : null,
      filters: FilterCriteria.fromQueryParams(params),
      sort: SortCriteria.fromQueryParams(params),
      group:
          params['group'] != null &&
              !params['group']!.contains(':') &&
              !params['group']!.contains(',')
          ? GroupCriteria.fromQueryParams(params)
          : null,
      groups:
          params['group'] != null &&
              (params['group']!.contains(':') || params['group']!.contains(','))
          ? GroupCriteria.listFromQueryParams(params)
          : null,
    );
  }

  /// The edge being paginated.
  @override
  final PaginationEdge edge;

  /// Current pagination token.
  @override
  final PageToken token;

  /// Maximum number of items to fetch.
  @override
  final int limit;

  /// Active search term: the query of the first [SearchFilter], local or
  /// remote.
  final String? search;

  /// Active filter criteria: every filter with values except search
  /// filters, including local ones (see [PageRequest]).
  final List<FilterCriteria>? filters;

  /// Active sort criteria: the whole sort chain, including local sorts.
  final List<SortCriteria>? sort;

  /// Active grouping criteria in nesting order.
  ///
  /// List position (or each criterion's [GroupCriteria.order]) determines
  /// nesting depth.
  final List<GroupCriteria>? groups;

  /// Legacy single-level grouping criterion.
  final GroupCriteria? group;

  /// Whether the legacy single-level grouping criterion is present.
  bool get hasGroup => group != null;

  /// Opaque caller-supplied metadata forwarded from the originating trigger or
  /// programmatic call site into the consumer's `dataLoader`.
  ///
  /// Carries context the framework does not interpret, such as a group key for
  /// per-group item fetches, parent node IDs for tree pagination, scope
  /// markers, or custom server-side flags. Keys form a contract between the
  /// trigger emission point and the loader; the controller does not inspect
  /// them.
  @override
  final Map<String, dynamic>? extra;

  /// Whether this is an initial load (empty token).
  bool get isInitialLoad => token.isEmpty;

  /// Whether there are any active filters.
  bool get hasFilters => filters != null && filters!.isNotEmpty;

  /// Whether there is any active sorting.
  bool get hasSort => sort != null && sort!.any((s) => s.isActive);

  /// Whether there is any active grouping.
  bool get hasGroups => groups != null && groups!.isNotEmpty;

  /// Whether there is an active search.
  bool get hasSearch => search != null && search!.isNotEmpty;

  /// Converts this request to query parameters.
  Map<String, String> toQueryParams() {
    final params = <String, String>{};

    params['limit'] = limit.toString();
    if (token is OffsetToken) {
      params['offset'] = (token as OffsetToken).offset.toString();
    } else if (token is CursorToken) {
      params['cursor'] = (token as CursorToken).cursor;
    }

    if (search != null && search!.isNotEmpty) {
      params['search'] = search!;
    }

    if (filters != null) {
      for (final filter in filters!) {
        params.addAll(filter.toQueryParams());
      }
    }

    if (sort != null) {
      params.addAll(SortCriteria.listToQueryParams(sort!));
    }

    if (group case final criterion?) {
      params.addAll(criterion.toQueryParams());
    }

    if (groups != null) {
      params.addAll(GroupCriteria.listToQueryParams(groups!));
    }

    return params;
  }

  /// Creates a copy with modified values.
  PageRequest copyWith({
    PaginationEdge? edge,
    PageToken? token,
    int? limit,
    String? search,
    List<FilterCriteria>? filters,
    List<SortCriteria>? sort,
    GroupCriteria? group,
    List<GroupCriteria>? groups,
    Map<String, dynamic>? extra,
    bool clearSearch = false,
    bool clearFilters = false,
    bool clearSort = false,
    bool clearGroup = false,
    bool clearGroups = false,
    bool clearExtra = false,
  }) {
    assert(group == null || groups == null, 'Use group or groups, not both');
    return PageRequest(
      edge: edge ?? this.edge,
      token: token ?? this.token,
      limit: limit ?? this.limit,
      search: clearSearch ? null : (search ?? this.search),
      filters: clearFilters ? null : (filters ?? this.filters),
      sort: clearSort ? null : (sort ?? this.sort),
      group: clearGroup || groups != null ? null : (group ?? this.group),
      groups: clearGroups || group != null ? null : (groups ?? this.groups),
      extra: clearExtra ? null : (extra ?? this.extra),
    );
  }

  @override
  String toString() {
    final parts = <String>[
      'edge: ${edge.id}',
      'token: $token',
      'limit: $limit',
    ];
    if (hasSearch) parts.add('search: $search');
    if (hasFilters) parts.add('filters: ${filters!.length}');
    if (hasSort) parts.add('sort: ${sort!.length}');
    if (hasGroups) parts.add('groups: ${groups!.length}');
    if (extra != null && extra!.isNotEmpty) {
      parts.add('extra: ${extra!.length}');
    }
    return 'PageRequest(${parts.join(', ')})';
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PageRequest &&
          group == other.group &&
          edge == other.edge &&
          token == other.token &&
          limit == other.limit &&
          search == other.search &&
          _listEquals(filters, other.filters) &&
          _listEquals(sort, other.sort) &&
          _listEquals(groups, other.groups) &&
          _mapEquals(extra, other.extra);

  @override
  int get hashCode => Object.hash(
    group,
    edge,
    token,
    limit,
    search,
    filters != null ? Object.hashAll(filters!) : null,
    sort != null ? Object.hashAll(sort!) : null,
    groups != null ? Object.hashAll(groups!) : null,
    extra != null ? _deepHash(extra) : null,
  );

  static bool _deepEquals(Object? a, Object? b) {
    if (identical(a, b)) return true;
    if (a is List && b is List) {
      if (a.length != b.length) return false;
      for (var i = 0; i < a.length; i++) {
        if (!_deepEquals(a[i], b[i])) return false;
      }
      return true;
    }
    if (a is Map && b is Map) {
      return _mapEquals(a, b);
    }
    if (a is Set && b is Set) {
      if (a.length != b.length) return false;
      if (a.isEmpty) return true;
      final bList = b.toList(growable: false);
      final matched = List<bool>.filled(bList.length, false);
      for (final x in a) {
        var found = false;
        for (var i = 0; i < bList.length; i++) {
          if (!matched[i] && _deepEquals(x, bList[i])) {
            matched[i] = true;
            found = true;
            break;
          }
        }
        if (!found) return false;
      }
      return true;
    }
    return a == b;
  }

  static int _deepHash(Object? value) {
    if (value is List) {
      return Object.hashAll(value.map(_deepHash));
    }
    if (value is Map) {
      return Object.hashAllUnordered(
        value.entries.map((e) => Object.hash(e.key, _deepHash(e.value))),
      );
    }
    if (value is Set) {
      return Object.hashAllUnordered(value.map(_deepHash));
    }
    return value.hashCode;
  }

  static bool _mapEquals<K, V>(Map<K, V>? a, Map<K, V>? b) {
    if (a == null && b == null) return true;
    if (a == null || b == null) return false;
    if (a.length != b.length) return false;
    for (final entry in a.entries) {
      if (!b.containsKey(entry.key) ||
          !_deepEquals(entry.value, b[entry.key])) {
        return false;
      }
    }
    return true;
  }

  static bool _listEquals<E>(List<E>? a, List<E>? b) {
    if (a == null && b == null) return true;
    if (a == null || b == null) return false;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
