import 'package:mz_collection/pagination.dart';

/// Exercises the original paginator's bounded default-store application.
///
/// Storage clearing is outside each timed request. Samples include start,
/// a completed fake loader future, original completion and append application.
Future<Map<String, Object>> runProcessingWorkload({
  required int pageSize,
  int warmup = 1000,
  int measured = 5000,
}) async {
  if (pageSize <= 0 || warmup < 0 || measured <= 0) {
    throw ArgumentError(
      'Positive page size/samples and nonnegative warmup required',
    );
  }
  final items = List.generate(pageSize, (index) => index);
  final store = PageStore<int>();
  final paginator = Paginator<int>.manual(store: store);
  final samples = <int>[];
  var serverOffset = 0;
  var applied = 0;
  var cold = 0;
  try {
    for (var index = 0; index < warmup + measured; index++) {
      store.clear(isDirty: false);
      final request = BasicPaginationRequest(
        token: OffsetToken(serverOffset),
        limit: pageSize,
      );
      final watch = Stopwatch()..start();
      final generation = paginator.onStart(request);
      final response = await Future.value(
        PageResponse(
          items: items,
          nextToken: OffsetToken(serverOffset + pageSize),
        ),
      );
      paginator.onComplete(request, response, generation: generation);
      watch.stop();
      if (store.itemCount != pageSize ||
          paginator.isLoading ||
          !paginator.hasMore) {
        throw StateError('Incomplete original response application');
      }
      applied += store.itemCount;
      serverOffset += pageSize;
      if (index == 0) cold = watch.elapsedMicroseconds;
      if (index >= warmup) samples.add(watch.elapsedMicroseconds);
    }
    final sorted = [...samples]..sort();
    final result = <String, Object>{
      'architecture': 'recovered-paginator-default-store',
      'page_size': pageSize,
      'warmup_requests': warmup,
      'measured_requests': measured,
      'cold_us': cold,
      'samples_us': samples,
      'p50_us': sorted[(measured * .50).floor()],
      'p95_us': sorted[(measured * .95).floor()],
      'p99_us': sorted[(measured * .99).floor()],
      'worst_us': sorted.last,
      'applied_items_including_warmup': applied,
      'final_offset': paginator.currentOffset,
      'final_store_count': store.itemCount,
      'final_server_offset': serverOffset,
      'remaining_operations': 0,
      'disposed_owners': 3,
    };
    paginator.dispose();
    store.dispose();
    if (!paginator.isDisposed ||
        !paginator.triggers.isDisposed ||
        !store.isDisposed) {
      throw StateError('Original benchmark owners did not retire');
    }
    return result;
  } finally {
    paginator.dispose();
    store.dispose();
  }
}
