import 'dart:async';

import 'package:mz_collection/pagination.dart';
import 'package:mz_collection_example/pagination/shell/event_log.dart';

/// Short description of a request for the live log.
String describeRequest(PaginationRequest request) =>
    '${request.edge.id}, ${request.token}, limit ${request.limit}';

/// The canonical consumer lifecycle around a [Paginator]:
/// `onStart` → load → `onComplete` or `onError` with a [PageError] whose
/// `onRetry` ([PageRetryCallback]) repeats the same request.
class PageFetcher<T> {
  /// Creates a fetcher for [paginator] that loads with [load].
  PageFetcher({required this.paginator, required this.load, required this.log});

  /// The paginator receiving lifecycle calls.
  final Paginator<T> paginator;

  /// The page loader (the fake server).
  final PageLoader<T> load;

  /// Live log.
  final EventLog log;

  /// Runs one request through the full lifecycle.
  Future<void> fetch(PaginationRequest request) async {
    final generation = paginator.onStart(request);
    if (generation == null) {
      log.warn('onStart ignored: the paginator is disposed');
      return;
    }
    log.info('onStart(${describeRequest(request)}) → generation $generation');
    try {
      final response = await load(request);
      log.info('server answered: $response');
      paginator.onComplete(request, response, generation: generation);
    } on Object catch (error, stack) {
      log.error('server failed: $error');
      paginator.onError(
        PageError(
          request: request,
          asyncError: AsyncError(error, stack),
          onRetry: () {
            log.info('PageError.onRetry → repeating the failed request');
            return fetch(request);
          },
          debugKey: 'gallery-${request.edge.id}',
        ),
        generation: generation,
      );
    }
  }
}
