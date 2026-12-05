---
name: mz-collection-pagination-requests
description: Use mz_collection's pagination library (the recovered manual/infinite paginator, direct-object store, page tokens and opaque-trigger state) with correct retry and generation lifecycles.
---

Use `package:mz_collection/pagination.dart` for the recovered development
paginator on its own; `package:mz_collection/mz_collection.dart` builds its
`load` / `loadChildren` paging on it and re-exports the token, edge and state
types. Requires Dart >=3.11.5 and has no Flutter dependency. The optional
Flutter `PaginationScope`, `PaginationTrigger` and dispatch policies live in
`package:collection_view/pagination.dart`; import the data and UI barrels
separately. Do not rebuild their queue, stability gate or chained loading inside
a layout widget.

`Paginator<T>.manual()` and `.infinite()` preserve the original data lifecycle.
Call `onStart(request)` before loading and pass the returned generation to
`onComplete` or `onError`. Reset/cancel retire old generations, but do not cancel
arbitrary transport futures. To clear a failed request yourself (for example
with `ignoreError`), call `invalidateGeneration(request, generation)`, not
`invalidate(request)`, which also clears a newer request for that key. The caller owns loaders and transport resources.
`singleFlight: true` loads one page at a time across every key; `reset(reopen:
[edge])` keeps an edge loadable for the next run's first page.
`onComplete` accumulates direct `T` objects in PageStore, prepending a leading
response; it is not a general replace/application callback. Pass a caller-owned
store when independent access is needed; dispose that store separately. The
paginator disposes its own default store and trigger state. Inject `triggers:`
when sharing caller-owned PaginationState; dispose that state at its owner.
Default reset clears locally-owned trigger state, but preserves injected contexts
unless `triggerIds:` selects IDs explicitly. For collection integration subclass
the original Paginator and override protected `applyResponse(request,response,
{isDirty})`, and protected `clearStore()` so reset empties that storage; this
runs after stale/disposal checks. Override application replaces
the default store write, so do not call super if it would duplicate application.
Keep it synchronous; cancellation cannot roll back caller mutations. Completion
rechecks lifecycle after application to preserve reset/new-request state. Quiet completion
uses `isDirty: false` to suppress both store and paginator notifications.

Implement `PaginationRequest` in collection-specific requests, preserving typed
criteria and opaque `extra`. `BasicPaginationRequest` supplies edge/token/limit/
extra without importing a collection engine. Tokens remain extensible: empty is
initial, offset/cursor carries progress, null or EndToken ends a response.
The recovered paginator's default currentOffset is accumulated store count;
server-consumed offset variants need their explicit consumer override. Do not
claim CT2 consumed-offset semantics are supplied by this default automatically.

```dart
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

/// Run the matching example with `dart run bin/paginate.dart` from `example/`.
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
```

Use `paginator.triggers` for opaque IDs (groups, nodes or any caller context),
independently of flat errors. Registration/hints, `startLoading(id)`,
`complete(id, nextToken: ...)`, `fail(id,error)` and reset drive trigger visuals.
`PageError` retains the exact request/AsyncError and retry callback;
`TriggerPageError` routes through the ID state. In Flutter return the actual load
future from onTrigger so bounded dispatch and chaining track completion. Explicit
retry notifications bypass the stability gate. Nearest PaginationScope consumes
notifications; viewport-aware dispatch uses live geometry, FIFO supports a cap,
coalescing replaces queued entries, and disposed trigger contexts are pruned.

The recovered flat paginator uses one isLoading flag (true while any key is in
flight) with errors/generations keyed by request edge; `hasMoreFor(edge)` tracks
each edge, `hasMore` is any edge and both are false until a response and after
reset. `isEnabled` gates on all loads, not one lane. Reset is a
store-clearing operation. Trigger state registration and completion belong to
the consumer callback; scope does not fetch transport data itself.

There is one canonical production paginator, imported from
`package:mz_collection/pagination.dart`. Root CollectionView
compatibility is a separate adapter boundary; do not introduce CVItem or per-item
wrappers in canonical processing.

Correctness suites and scoped processing measurements do not prove 120 FPS;
integration, rendering and heap gates are still outstanding.

Owned retirement releases direct store entities, trigger tokens/errors/hints and
flat errors/request generation keys without notifications. Closed stores and
state cannot be refilled by late callbacks. A closed live store view is empty.
Injected stores/state remain active until their caller explicitly closes them;
paginator disposal must not erase another owner's data.
