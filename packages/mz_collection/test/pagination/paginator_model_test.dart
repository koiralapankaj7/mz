import 'dart:async' show AsyncError;
import 'dart:convert';
import 'dart:math';

import 'package:mz_collection/pagination.dart';
import 'package:test/test.dart';

import '../_fuzz/fuzz_seeds.dart';

/// Seeded, model-based tests: random action sequences drive the real
/// [Paginator] / [PaginationState] and a small reference model side by side,
/// and the documented invariants are checked after every step.
void main() {
  group('Paginator against a reference model', () {
    for (final seed in fuzzSeeds(300)) {
      test('seed $seed', () => _PaginatorRun(seed).run(steps: 150));
    }
  });

  group('PaginationState against a reference model', () {
    for (final seed in fuzzSeeds(300)) {
      test('seed $seed', () => _StateRun(seed).run(steps: 150));
    }
  });
}

// =============================================================================
// Paginator
// =============================================================================

const List<PaginationEdge> _edges = [
  PaginationEdge.leading,
  PaginationEdge.trailing,
  PaginationEdge.none,
];

class _Pending {
  _Pending(this.request, this.generation, this.items);

  final PaginationRequest request;
  final int generation;
  final List<int> items;
}

class _PaginatorRun {
  _PaginatorRun(this.seed) : random = Random(seed) {
    infinite = random.nextBool();
    injectedStore = random.nextBool() ? PageStore<int>() : null;
    injectedTriggers = random.nextBool() ? PaginationState() : null;
    paginator = infinite
        ? Paginator<int>.infinite(
            store: injectedStore,
            triggers: injectedTriggers,
          )
        : Paginator<int>.manual(
            store: injectedStore,
            triggers: injectedTriggers,
          );
    paginator.addListener(() => notifications++);
    for (final id in _triggerIds) {
      paginator.triggers.register(id);
      if (random.nextBool()) paginator.triggers.setHint(id, hasMore: true);
    }
  }

  final int seed;
  final Random random;
  late final bool infinite;
  late final PageStore<int>? injectedStore;
  late final PaginationState? injectedTriggers;
  late final Paginator<int> paginator;
  static const _triggerIds = ['a', 'b', 'c'];
  final trace = <String>[];
  int notifications = 0;
  int nextItem = 0;
  bool disposed = false;

  // Reference model.
  final items = <int>[];
  final current = <PaginationEdge, int>{};
  final loading = <PaginationEdge>{};
  final errors = <PaginationEdge, PageError>{};
  final hasMore = <PaginationEdge, bool>{};
  bool hasPrev = true;
  int? offset;
  int? maxOffset;
  final pending = <_Pending>[];

  Never _fail(String message) => fail(
    '$message\nseed $seed (${infinite ? 'infinite' : 'manual'}, '
    'store ${injectedStore == null ? 'owned' : 'injected'}, '
    'triggers ${injectedTriggers == null ? 'owned' : 'injected'})\n'
    '${trace.join('\n')}',
  );

  void run({required int steps}) {
    try {
      for (var step = 0; step < steps; step++) {
        _step();
        _check();
      }
      // Settle: deliver everything still in flight. Loading must clear.
      while (pending.isNotEmpty) {
        _deliver(pending.first, success: random.nextBool());
        _check();
      }
      if (paginator.isLoading) _fail('isLoading did not settle');
    } finally {
      paginator.dispose();
      injectedStore?.dispose();
      injectedTriggers?.dispose();
    }
  }

  PaginationEdge _edge() => _edges[random.nextInt(_edges.length)];

  PageToken _token() => switch (random.nextInt(4)) {
    0 => PageToken.empty,
    1 => OffsetToken(random.nextInt(50)),
    2 => CursorToken('c${random.nextInt(9)}'),
    _ => OffsetToken(items.length),
  };

  void _step() {
    final roll = random.nextInt(100);
    if (roll < 30) {
      _start();
    } else if (roll < 65) {
      if (pending.isEmpty) return _start();
      final p = pending[random.nextInt(pending.length)];
      _deliver(p, success: random.nextInt(4) != 0);
    } else if (roll < 73) {
      final all = random.nextInt(3) == 0;
      final edge = _edge();
      trace.add(all ? 'cancel()' : 'cancel(${edge.id})');
      _expectNotified(() => paginator.cancel(key: all ? null : edge));
      if (disposed) return;
      if (all) {
        current.clear();
        loading.clear();
      } else {
        current.remove(edge);
        loading.remove(edge);
      }
    } else if (roll < 80) {
      final edge = _edge();
      trace.add('invalidate(${edge.id})');
      _expectNotified(
        () => paginator.invalidate(BasicPaginationRequest(edge: edge)),
      );
      if (disposed) return;
      loading.remove(edge);
      errors.remove(edge);
    } else if (roll < 88) {
      _reset();
    } else if (roll < 89 && !disposed) {
      trace.add('dispose()');
      paginator.dispose();
      disposed = true;
    } else {
      final edge = _edge();
      if (infinite) {
        trace.add('direction = ${edge.id}');
        (paginator as InfinitePaginator<int>).direction = edge;
      }
    }
  }

  void _start() {
    final request = BasicPaginationRequest(
      edge: _edge(),
      token: _token(),
      limit: 1 + random.nextInt(5),
    );
    final generation = _expectNotified(() => paginator.onStart(request));
    trace.add('onStart(${request.edge.id}, ${request.token}) -> $generation');
    if (disposed) {
      if (generation != null) _fail('onStart after dispose returned a value');
      return;
    }
    if (generation == null) _fail('onStart returned null');
    if (current.containsValue(generation)) _fail('generation reused');
    current[request.edge] = generation;
    loading.add(request.edge);
    errors.remove(request.edge);
    final count = random.nextInt(4);
    pending.add(
      _Pending(request, generation, [
        for (var i = 0; i < count; i++) nextItem++,
      ]),
    );
  }

  void _deliver(_Pending p, {required bool success}) {
    pending.remove(p);
    final edge = p.request.edge;
    final isCurrent = !disposed && current[edge] == p.generation;
    if (success) {
      final more = random.nextBool();
      final total = random.nextInt(3) == 0 ? null : random.nextInt(60);
      final response = PageResponse<int>(
        items: p.items,
        nextToken: more ? const OffsetToken(99) : const EndToken(),
        totalCount: total,
      );
      trace.add(
        'onComplete(${edge.id}, gen ${p.generation}, ${p.items}, '
        'more $more, total $total)${isCurrent ? '' : ' [stale]'}',
      );
      _expectNotified(
        () =>
            paginator.onComplete(p.request, response, generation: p.generation),
      );
      if (!isCurrent) return;
      if (edge == PaginationEdge.leading) {
        items.insertAll(0, p.items);
        hasPrev = more;
      } else {
        items.addAll(p.items);
      }
      hasMore[edge] = more;
      final token = p.request.token;
      offset = edge != PaginationEdge.leading && token is OffsetToken
          ? token.offset + p.items.length
          : (offset ?? 0) + p.items.length;
      maxOffset ??= total;
      loading.remove(edge);
      errors.remove(edge);
    } else {
      final error = PageError(
        asyncError: AsyncError('boom ${p.generation}', StackTrace.empty),
        request: p.request,
      );
      trace.add(
        'onError(${edge.id}, gen ${p.generation})'
        '${isCurrent ? '' : ' [stale]'}',
      );
      _expectNotified(() => paginator.onError(error, generation: p.generation));
      if (!isCurrent) return;
      errors
        ..remove(edge)
        ..[edge] = error;
      loading.remove(edge);
    }
  }

  void _reset() {
    final scoped = random.nextBool();
    final ids = scoped ? _triggerIds.where((_) => random.nextBool()) : null;
    final idList = ids?.toList();
    trace.add('reset(triggerIds: $idList)');
    final hintsBefore = {
      for (final id in _triggerIds) id: paginator.triggers.getHint(id),
    };
    _expectNotified(() => paginator.reset(triggerIds: idList));
    if (disposed) return;
    current.clear();
    loading.clear();
    errors.clear();
    hasMore.clear();
    items.clear();
    hasPrev = true;
    offset = null;
    maxOffset = null;
    final triggers = paginator.triggers;
    if (idList != null) {
      for (final id in idList) {
        _expect(triggers.getState(id)?.status, LoadingStatus.idle, 'trigger');
        _expect(triggers.getHint(id), hintsBefore[id], 'reset(id) keeps hint');
      }
    } else if (injectedTriggers == null) {
      for (final id in _triggerIds) {
        _expect(triggers.getHint(id), null, 'owned resetAll clears hints');
      }
    }
  }

  /// Runs [action] and fails when the observable state changed without a
  /// notification.
  R _expectNotified<R>(R Function() action) {
    final before = _observe();
    final count = notifications;
    final result = action();
    if (!disposed && count == notifications && _observe() != before) {
      _fail('state changed without notifying: $before -> ${_observe()}');
    }
    return result;
  }

  String _observe() => [
    paginator.isLoading,
    paginator.hasMore,
    for (final e in _edges) ...[
      paginator.hasMoreFor(e),
      paginator.error(key: e),
    ],
    paginator.error(),
    paginator.isFirstOffset,
    paginator.isLastOffset,
    paginator.maxOffset,
    if (paginator case final InfinitePaginator<int> p) ...[
      p.hasPrev,
      p.direction,
    ],
  ].join(',');

  void _expect(Object? actual, Object? expected, String what) {
    if (actual != expected) {
      _fail('$what: expected $expected, got $actual');
    }
  }

  PaginationEdge? get _lastErrorEdge => errors.keys.lastOrNull;

  void _check() {
    if (disposed) {
      _expect(paginator.isLoading, false, 'isLoading after dispose');
      return;
    }
    final store = injectedStore;
    final actualItems = (store?.items ?? const <int>[]).toList();
    if (store != null) {
      _expect('$actualItems', '$items', 'store items');
      _expect(actualItems.toSet().length, actualItems.length, 'duplicates');
    }
    _expect(paginator.currentOffset, items.length, 'currentOffset');
    _expect(paginator.isLoading, loading.isNotEmpty, 'isLoading');
    _expect(paginator.hasMore, hasMore.values.any((m) => m), 'hasMore');
    for (final e in _edges) {
      _expect(paginator.hasMoreFor(e), hasMore[e] ?? false, 'hasMoreFor($e)');
      _expect(paginator.error(key: e), errors[e], 'error($e)');
      _expect(paginator.hasError(key: e), errors.containsKey(e), 'hasError');
      _expect(
        paginator.isEnabled(BasicPaginationRequest(edge: e)),
        (hasMore[e] ?? false) && loading.isEmpty && !errors.containsKey(e),
        'isEnabled($e)',
      );
    }
    final lastEdge = _lastErrorEdge;
    _expect(
      paginator.error(),
      lastEdge == null ? null : errors[lastEdge],
      'error()',
    );
    _expect(paginator.hasError(), errors.isNotEmpty, 'hasError()');
    _expect(paginator.isFirstOffset, offset == null || offset == 0, 'first');
    _expect(paginator.maxOffset, maxOffset, 'maxOffset');
    _expect(
      paginator.isLastOffset,
      offset != null && maxOffset != null && offset! >= maxOffset!,
      'isLastOffset',
    );
    if (paginator case final InfinitePaginator<int> p) {
      _expect(p.hasPrev, hasPrev, 'hasPrev');
    }
  }
}

// =============================================================================
// PaginationState
// =============================================================================

const _ids = ['a', 'b', 'folder/1', 'שלום', '😀 x', 'a&b=c', '%zz', '+ +'];

class _ModelEdge {
  _ModelEdge({
    this.token = PageToken.empty,
    this.status = LoadingStatus.idle,
    this.error,
    this.retryCount = 0,
  });

  PageToken token;
  LoadingStatus status;
  Object? error;
  int retryCount;

  bool get canLoad =>
      status != LoadingStatus.loading &&
      status != LoadingStatus.exhausted &&
      !token.isEnd;
  bool get isExhausted => status == LoadingStatus.exhausted || token.isEnd;
}

class _StateRun {
  _StateRun(this.seed) : random = Random(seed) {
    state.addChangeListener(() => notifications++);
  }

  final int seed;
  final Random random;
  final state = PaginationState();
  final trace = <String>[];
  int notifications = 0;
  bool closed = false;

  final model = <String, _ModelEdge>{};
  final hints = <String, bool>{};

  Never _fail(String message) =>
      fail('$message\nseed $seed\n${trace.join('\n')}');

  void _expect(Object? actual, Object? expected, String what) {
    if (actual != expected) _fail('$what: expected $expected, got $actual');
  }

  void _expectSet(
    Iterable<String> actual,
    Iterable<String> expected,
    String what,
  ) {
    String key(Iterable<String> ids) => (ids.toList()..sort()).join('|');
    _expect(key(actual), key(expected), what);
  }

  String _id() => _ids[random.nextInt(_ids.length)];

  PageToken? _token() => switch (random.nextInt(6)) {
    0 => null,
    1 => PageToken.end,
    2 => PageToken.empty,
    3 => CursorToken('c${random.nextInt(5)}'),
    _ => OffsetToken(random.nextInt(100)),
  };

  void run({required int steps}) {
    try {
      for (var step = 0; step < steps; step++) {
        _step();
        _check();
      }
    } finally {
      state.dispose();
    }
  }

  void _step() {
    final id = _id();
    final roll = random.nextInt(100);
    final before = _observe();
    final count = notifications;
    if (roll < 8) {
      final token = _token();
      trace.add('register($id, $token)');
      state.register(id, initialToken: token);
      if (!closed) model[id] = _ModelEdge(token: token ?? PageToken.empty);
    } else if (roll < 12) {
      final ids = _ids.where((_) => random.nextInt(3) == 0).toList();
      trace.add('registerAll($ids)');
      state.registerAll(ids);
      if (!closed) {
        for (final i in ids) {
          model[i] = _ModelEdge();
        }
      }
    } else if (roll < 16) {
      trace.add('unregister($id)');
      state.unregister(id);
      model.remove(id);
      hints.remove(id);
    } else if (roll < 34) {
      trace.add('startLoading($id)');
      final started = state.startLoading(id);
      var expected = false;
      if (!closed) {
        final edge = model.putIfAbsent(id, _ModelEdge.new);
        if (edge.canLoad) {
          edge
            ..status = LoadingStatus.loading
            ..error = null;
          expected = true;
        }
      }
      _expect(started, expected, 'startLoading($id)');
    } else if (roll < 50) {
      final token = _token();
      trace.add('complete($id, $token)');
      state.complete(id, nextToken: token);
      final edge = closed ? null : model[id];
      if (edge != null) {
        final exhausted = token == null || token.isEnd;
        edge
          ..token = token ?? PageToken.end
          ..status = exhausted ? LoadingStatus.exhausted : LoadingStatus.idle
          ..retryCount = 0
          ..error = null;
        if (exhausted) hints.remove(id);
      }
    } else if (roll < 58) {
      final error = 'e${random.nextInt(9)}';
      trace.add('fail($id, $error)');
      state.fail(id, error);
      final edge = closed ? null : model[id];
      if (edge != null) {
        edge
          ..status = LoadingStatus.error
          ..error = error
          ..retryCount += 1;
      }
    } else if (roll < 64) {
      final token = random.nextBool() ? null : _token();
      final keepHint = random.nextBool();
      trace.add('reset($id, $token, keepHint: $keepHint)');
      state.reset(id, token: token, keepHint: keepHint);
      if (!closed && model.containsKey(id)) {
        model[id] = _ModelEdge(token: token ?? PageToken.empty);
        if (!keepHint) hints.remove(id);
      }
    } else if (roll < 67) {
      final keepHints = random.nextBool();
      trace.add('resetAll(keepHints: $keepHints)');
      state.resetAll(keepHints: keepHints);
      if (!closed) {
        for (final key in model.keys) {
          model[key] = _ModelEdge();
        }
        if (!keepHints) hints.clear();
      }
    } else if (roll < 77) {
      final more = random.nextBool();
      trace.add('setHint($id, $more)');
      state.setHint(id, hasMore: more);
      if (!closed) hints[id] = more;
    } else if (roll < 80) {
      final map = {
        for (final i in _ids)
          if (random.nextBool()) i: true,
      };
      trace.add('setHints($map)');
      state.setHints(map);
      if (!closed) hints.addAll(map);
    } else if (roll < 85) {
      trace.add('clearHint($id)');
      state.clearHint(id);
      hints.remove(id);
    } else if (roll < 96) {
      _snapshotRoundTrip();
    } else if (roll < 97 && !closed) {
      trace.add('close()');
      state.close();
      closed = true;
      model.clear();
      hints.clear();
    } else {
      final offsets = {
        for (final i in _ids)
          if (random.nextInt(3) == 0) i: random.nextInt(80),
      };
      trace.add('restoreState($offsets)');
      state.restoreState(PaginationSnapshot.fromOffsets(offsets));
      if (!closed) {
        for (final key in model.keys) {
          if (!offsets.containsKey(key)) model[key] = _ModelEdge();
        }
        for (final entry in offsets.entries) {
          model[entry.key] = _ModelEdge(token: OffsetToken(entry.value));
        }
      }
    }
    if (!closed && count == notifications && _observe() != before) {
      _fail('state changed without notifying');
    }
  }

  void _snapshotRoundTrip() {
    trace.add('captureState round trip');
    final snapshot = state.captureState();
    final viaJson = PaginationSnapshot.fromJson(
      jsonDecode(jsonEncode(snapshot.toJson())) as Map<String, dynamic>,
    );
    _expect(viaJson, snapshot, 'JSON round trip');
    _expect(viaJson.hashCode, snapshot.hashCode, 'JSON round trip hash');
    final viaQuery = PaginationSnapshot.fromQueryString(
      snapshot.toQueryString(),
    );
    _expect(viaQuery, snapshot, 'query round trip');
    // Restoring a fresh state from the snapshot yields the same offsets.
    final copy = PaginationState()..restoreState(viaQuery);
    _expect(copy.captureState(), snapshot, 'restore round trip');
    copy.dispose();
  }

  String _observe() => [
    for (final id in _ids) ...[state.getState(id), state.getHint(id)],
    state.ids.join('|'),
  ].join(',');

  void _check() {
    _expectSet(state.ids, model.keys, 'ids');
    _expect(state.count, model.length, 'count');
    _expectSet(state.hintedIds, hints.keys, 'hintedIds');
    for (final id in _ids) {
      final edge = model[id];
      final actual = state.getState(id);
      _expect(actual == null, edge == null, 'registered($id)');
      _expect(state.isRegistered(id), edge != null, 'isRegistered($id)');
      _expect(state.getHint(id), hints[id], 'getHint($id)');
      _expect(state.hasHint(id), hints[id] ?? false, 'hasHint($id)');
      _expect(
        state.canLoad(id),
        edge?.canLoad ?? (hints[id] ?? false),
        'canLoad($id)',
      );
      _expect(
        state.getToken(id),
        edge?.token ?? PageToken.empty,
        'getToken($id)',
      );
      if (edge == null || actual == null) continue;
      _expect(actual.token, edge.token, 'token($id)');
      _expect(actual.status, edge.status, 'status($id)');
      _expect(actual.error, edge.error, 'error($id)');
      _expect(actual.retryCount, edge.retryCount, 'retryCount($id)');
      _expect(state.isLoading(id), edge.status == LoadingStatus.loading, 'L');
      _expect(state.hasError(id), edge.status == LoadingStatus.error, 'E');
      _expect(state.isExhausted(id), edge.isExhausted, 'isExhausted($id)');
    }
    _expect(
      state.isAnyLoading,
      model.values.any((e) => e.status == LoadingStatus.loading),
      'isAnyLoading',
    );
    _expect(
      state.isAllExhausted,
      model.isNotEmpty && model.values.every((e) => e.isExhausted),
      'isAllExhausted',
    );
    _expectSet(state.loadableIds, {
      for (final e in model.entries)
        if (e.value.canLoad) e.key,
    }, 'loadableIds');
    final offsets = {
      for (final e in model.entries)
        if (e.value.token case OffsetToken(:final offset)) e.key: offset,
    };
    _expect(
      state.captureState(),
      PaginationSnapshot.fromOffsets(offsets),
      'captureState',
    );
  }
}
