part of '../../../pagination.dart';

/// Framework-independent request input read by a [Paginator].
abstract interface class PaginationRequest {
  /// The edge being loaded.
  PaginationEdge get edge;

  /// The pagination position supplied by the caller.
  PageToken get token;

  /// The requested page size.
  int get limit;

  /// Optional opaque trigger or loader metadata.
  Map<String, dynamic>? get extra;
}

/// A standalone [PaginationRequest] without collection-specific query criteria.
@immutable
class BasicPaginationRequest implements PaginationRequest {
  /// Creates a [BasicPaginationRequest].
  ///
  /// Defaults to [PaginationEdge.trailing], [PageToken.empty], and a [limit]
  /// of `20`.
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
/// Both the standalone paginator (`package:mz_collection/pagination.dart`) and
/// `CollectionController.load` (`package:mz_collection/mz_collection.dart`)
/// consume this type so the two libraries interoperate without conversion.
///
/// [consumedCount] and [application] are read only by the collection
/// controller; the standalone [Paginator] ignores them.
/// {@endtemplate}
@immutable
class PageResponse<T> {
  /// Creates a [PageResponse] containing [items] and optional pagination
  /// metadata.
  const PageResponse({
    required this.items,
    this.nextToken,
    this.totalCount,
    this.childHints,
    this.consumedCount,
    this.application,
  });

  /// Creates an empty [PageResponse] signaling the end of data.
  const PageResponse.empty()
    : items = const [],
      nextToken = const EndToken(),
      totalCount = null,
      childHints = null,
      consumedCount = 0,
      application = null;

  /// The fetched items for this page.
  final List<T> items;

  /// The token for fetching the next page, or `null` / [EndToken] when no
  /// more pages remain.
  final PageToken? nextToken;

  /// The total number of matching items reported by the server, or `null` if
  /// unknown.
  final int? totalCount;

  /// Hints indicating which items have unloaded children, keyed by item ID,
  /// or which groups have, keyed by group ID (`'status:open'`).
  final Map<String, bool>? childHints;

  /// The number of server results consumed, independent of deduplication or
  /// collection length.
  ///
  /// When `null`, defaults to `items.length`.
  final int? consumedCount;

  /// How a collection places [items] relative to existing items.
  ///
  /// When `null`, the loader's edge determines placement (trailing appends,
  /// leading prepends, and refresh replaces).
  final PageApplication? application;

  /// Whether another page is available after this response.
  bool get hasMore => nextToken != null && !nextToken!.isEnd;

  /// Whether [items] is empty.
  bool get isEmpty => items.isEmpty;

  /// Whether [childHints] is non-null and non-empty.
  bool get hasChildHints => childHints != null && childHints!.isNotEmpty;

  @override
  String toString() {
    final hints = hasChildHints ? ', hints: ${childHints!.length}' : '';
    return 'PageResponse(items: ${items.length}, '
        'nextToken: $nextToken, hasMore: $hasMore$hints)';
  }
}

/// How a collection applies a [PageResponse] to the items it currently holds.
enum PageApplication {
  /// Appends unique new identities after the current source order. A response
  /// item with a stored identity replaces the stored item where it is.
  append,

  /// Places response identities before the current source order.
  prepend,

  /// Replaces the current source order with the response items.
  replace,
}
