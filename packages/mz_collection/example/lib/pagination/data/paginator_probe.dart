import 'package:mz_collection/pagination.dart';
import 'package:mz_collection_example/pagination/shell/event_log.dart';

/// Logs the paginator's own decisions and remembers each edge's next token.
///
/// Uses the protected extension points (`applyResponse`, `isStale`,
/// `keyFor`) exactly as a collection integration would: `applyResponse` runs
/// only for non-stale completions, so the token map never sees dropped pages.
mixin PaginatorProbe<T> on Paginator<T> {
  /// Destination for probe lines; null disables logging.
  EventLog? probeLog;

  /// Called with each applied (non-stale) response, before the store
  /// changes.
  void Function(PaginationRequest request, PageResponse<T> response)? onApplied;

  final _nextTokens = <PaginationEdge, PageToken>{};

  /// Next token per edge, recorded from applied (non-stale) responses.
  Map<PaginationEdge, PageToken> get nextTokens =>
      Map.unmodifiable(_nextTokens);

  /// Builds the follow-up request for [edge], or null when that edge ended.
  PaginationRequest? nextRequest(PaginationEdge edge, {int limit = 10}) {
    final token = _nextTokens[edge] ?? PageToken.empty;
    if (token.isEnd) return null;
    return BasicPaginationRequest(edge: edge, token: token, limit: limit);
  }

  bool _stale(PaginationRequest request, int? generation) =>
      generation != null && isStale(keyFor(request), generation);

  @override
  void applyResponse(
    PaginationRequest request,
    PageResponse<T> response, {
    bool isDirty = true,
  }) {
    _nextTokens[request.edge] = response.nextToken ?? PageToken.end;
    probeLog?.success(
      'applyResponse(${request.edge.id}): ${response.items.length} items, '
      'next ${response.nextToken}',
    );
    onApplied?.call(request, response);
    super.applyResponse(request, response, isDirty: isDirty);
  }

  @override
  void onComplete(
    PaginationRequest request,
    PageResponse<T>? response, {
    int? generation,
    bool isDirty = true,
  }) {
    if (_stale(request, generation)) {
      probeLog?.warn(
        'onComplete dropped: generation $generation is stale for '
        '${keyFor(request)}',
      );
    }
    super.onComplete(
      request,
      response,
      generation: generation,
      isDirty: isDirty,
    );
  }

  @override
  void onError(PageError error, {int? generation}) {
    if (_stale(error.request, generation)) {
      probeLog?.warn('onError dropped: generation $generation is stale');
    }
    super.onError(error, generation: generation);
  }

  @override
  void reset({
    bool isDirty = true,
    String? debugKey,
    Iterable<String>? triggerIds,
    Iterable<PaginationEdge> reopen = const [],
  }) {
    _nextTokens.clear();
    super.reset(
      isDirty: isDirty,
      debugKey: debugKey,
      triggerIds: triggerIds,
      reopen: reopen,
    );
  }
}

/// Manual (button-driven) paginator with the gallery probe.
class GalleryManualPaginator<T> extends ManualPaginator<T>
    with PaginatorProbe<T> {
  /// Creates the paginator.
  GalleryManualPaginator({super.store, super.triggers, EventLog? log}) {
    probeLog = log;
  }
}

/// Infinite (scroll-driven) paginator with the gallery probe.
class GalleryInfinitePaginator<T> extends InfinitePaginator<T>
    with PaginatorProbe<T> {
  /// Creates the paginator.
  GalleryInfinitePaginator({super.store, super.triggers, EventLog? log}) {
    probeLog = log;
  }
}
