part of '../../../pagination.dart';

/// Framework-independent input read by the recovered paginator.
abstract interface class PaginationRequest {
  /// The edge being loaded.
  PaginationEdge get edge;

  /// Position supplied by the caller.
  PageToken get token;

  /// Requested page size.
  int get limit;

  /// Opaque trigger or loader metadata.
  Map<String, dynamic>? get extra;
}

/// Standalone request; collection-specific criteria remain in mz_collection.
@immutable
class BasicPaginationRequest implements PaginationRequest {
  /// Creates a request without collection-specific criteria.
  const BasicPaginationRequest({
    this.edge = PaginationEdge.trailing,
    this.token = PageToken.empty,
    this.limit = 20,
    this.extra,
  });

  @override
  final PaginationEdge edge;
  @override
  final PageToken token;
  @override
  final int limit;
  @override
  final Map<String, dynamic>? extra;
}

/// {@template mz_collection.page_response}
/// One page of direct domain objects returned by a loader.
///
/// This is the single page response type of the package: the standalone
/// paginator (`package:mz_collection/pagination.dart`) and
/// `CollectionController.load` (`package:mz_collection/mz_collection.dart`)
/// both read it, so the two libraries can be imported or re-exported together.
///
/// [consumedCount] and [application] are read only by the collection
/// controller; the standalone paginator ignores them.
/// {@endtemplate}
@immutable
class PageResponse<T> {
  /// Creates a page response.
  const PageResponse({
    required this.items,
    this.nextToken,
    this.totalCount,
    this.childHints,
    this.consumedCount,
    this.application,
  });

  /// Creates an empty response (end of data).
  const PageResponse.empty()
    : items = const [],
      nextToken = const EndToken(),
      totalCount = null,
      childHints = null,
      consumedCount = 0,
      application = null;

  /// The fetched items.
  final List<T> items;

  /// Token for fetching the next page, or null/EndToken if done.
  final PageToken? nextToken;

  /// Total count of items (if known by the server).
  final int? totalCount;

  /// Hints indicating which items have unloaded children.
  final Map<String, bool>? childHints;

  /// Server results consumed, independent of collection length or
  /// duplicates. Null means [items]`.length`.
  final int? consumedCount;

  /// How a collection places [items] relative to what it already holds.
  ///
  /// Null lets the loader's edge decide (trailing appends, leading
  /// prepends, a refresh replaces).
  final PageApplication? application;

  /// Whether there are more pages.
  bool get hasMore => nextToken != null && !nextToken!.isEnd;

  /// Whether this response is empty.
  bool get isEmpty => items.isEmpty;

  /// Whether this response includes child hints.
  bool get hasChildHints => childHints != null && childHints!.isNotEmpty;

  @override
  String toString() {
    final hints = hasChildHints ? ', hints: ${childHints!.length}' : '';
    return 'PageResponse(items: ${items.length}, '
        'nextToken: $nextToken, hasMore: $hasMore$hints)';
  }
}

/// How a collection applies a [PageResponse] to the items it holds.
enum PageApplication {
  /// Append unique new identities after current source order.
  append,

  /// Place response identities before current source order.
  prepend,

  /// Replace source order with response entities.
  replace,
}
