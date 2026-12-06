import 'package:mz_collection/pagination.dart';
import 'package:test/test.dart';

import '../../benchmark/pagination/workload.dart';

class _Order {
  _Order(this.id);
  final int id;
}

void main() {
  test('direct entity identity survives append, prepend and reset', () {
    final first = _Order(1);
    final second = _Order(2);
    final store = PageStore<_Order>();
    final paginator = Paginator<_Order>.manual(store: store);
    addTearDown(store.dispose);
    addTearDown(paginator.dispose);
    paginator
      ..onComplete(
        const BasicPaginationRequest(),
        PageResponse(items: [second]),
      )
      ..onComplete(
        const BasicPaginationRequest(edge: PaginationEdge.leading),
        PageResponse(items: [first]),
      );
    expect(store.items.first, same(first));
    expect(store.items.last, same(second));
    paginator.reset();
    expect(store.items, isEmpty);
    expect(first.id, 1);
  });

  test('request metadata keeps opaque caller object identity', () {
    final order = _Order(1);
    final request = BasicPaginationRequest(extra: {'order': order});
    expect(request.extra!['order'], same(order));
  });

  test('processing workload rejects empty samples and invalid sizes', () async {
    await expectLater(runProcessingWorkload(pageSize: 0), throwsArgumentError);
    await expectLater(
      runProcessingWorkload(pageSize: 1, measured: 0),
      throwsArgumentError,
    );
  });

  for (final size in [1, 3, 50]) {
    test(
      'canonical processing workload applies every page of size $size',
      () async {
        final result = await runProcessingWorkload(
          pageSize: size,
          warmup: 2,
          measured: 4,
        );
        expect(result['architecture'], 'recovered-paginator-default-store');
        expect(result['measured_requests'], 4);
        expect(result['applied_items_including_warmup'], size * 6);
        expect(result['final_store_count'], size);
        expect(result['final_server_offset'], size * 6);
        expect(result['samples_us'], hasLength(4));
        expect(result['remaining_operations'], 0);
        expect(result['disposed_owners'], 3);
      },
    );
  }
}
