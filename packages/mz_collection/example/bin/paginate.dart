import 'dart:async';

import 'package:mz_collection/pagination.dart';

/// A direct domain object; the paginator never wraps it.
final class Ticket {
  /// Creates a sample ticket.
  const Ticket(this.id, this.title);

  /// Stable domain identity.
  final int id;

  /// Visible ticket title.
  final String title;
}

/// Run with `dart run bin/paginate.dart` from `example/`.
Future<void> main() async {
  final store = PageStore<Ticket>();
  final paginator = Paginator<Ticket>.manual(store: store);
  var failNextRequest = true;

  Future<PageResponse<Ticket>> load(PaginationRequest request) async {
    await Future<void>.delayed(const Duration(milliseconds: 10));
    if (failNextRequest) {
      failNextRequest = false;
      throw StateError('Controllable first-request failure');
    }
    final offset = switch (request.token) {
      OffsetToken(:final offset) => offset,
      _ => 0,
    };
    final end = (offset + request.limit).clamp(0, 6);
    return PageResponse(
      items: [for (var id = offset; id < end; id++) Ticket(id, 'Ticket $id')],
      nextToken: end == 6 ? const EndToken() : OffsetToken(end),
      totalCount: 6,
    );
  }

  Future<void> fetch(PaginationRequest request) async {
    final generation = paginator.onStart(request);
    try {
      final response = await load(request);
      paginator.onComplete(request, response, generation: generation);
    } on Object catch (error, stack) {
      paginator.onError(
        PageError(
          request: request,
          asyncError: AsyncError(error, stack),
          onRetry: () => fetch(request),
        ),
        generation: generation,
      );
    }
  }

  try {
    await fetch(const BasicPaginationRequest(limit: 2));
    await paginator.error(key: PaginationEdge.trailing)?.onRetry?.call();
    while (paginator.hasMore) {
      await fetch(
        BasicPaginationRequest(token: OffsetToken(store.itemCount), limit: 2),
      );
    }
    if (store.itemCount != 6 || paginator.isLoading || paginator.hasMore) {
      throw StateError('The recovered pagination example did not exhaust');
    }
  } finally {
    paginator.dispose();
    // Caller-owned storage has its own lifecycle.
    store.dispose();
  }
}
