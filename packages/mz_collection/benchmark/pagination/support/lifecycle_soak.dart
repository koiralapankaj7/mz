import 'dart:async';
import 'dart:typed_data';

import 'package:mz_collection/pagination.dart';

/// Full recovered pagination lifecycles with deliberately rooted closed owners.
class PaginationLifecycleSoak {
  /// A live probe capacity never evicts an uncollected target.
  PaginationLifecycleSoak({this.liveProbeCapacity = 16384});

  final int liveProbeCapacity;
  final _probes = <String, List<WeakReference<Object>>>{};
  final _controls = <Uint8List>[];
  final _closedOwners = <Paginator<Uint8List>>[];
  int _cycles = 0;
  int _registrations = 0;
  int _notifications = 0;
  final _counters = _Counters();
  final Map<String, int> _familyRegistrations = {
    for (final name in ['payload', 'store', 'state', 'paginator', 'control'])
      name: 0,
  };

  int get completedCycles => _cycles;

  void _reserve(int count) {
    readProbes();
    final live = _probes.values.fold<int>(0, (sum, refs) => sum + refs.length);
    if (live + count > liveProbeCapacity) {
      throw StateError('Live pagination probe capacity exhausted');
    }
  }

  void _watch(String family, Object object) {
    (_probes[family] ??= []).add(WeakReference(object));
    _registrations++;
    _familyRegistrations[family] = _familyRegistrations[family]! + 1;
  }

  int retainControls(int count) {
    if (count <= 0 || count > 8) throw RangeError.range(count, 1, 8);
    _reserve(count);
    for (var index = 0; index < count; index++) {
      final bytes = Uint8List(65536)..fillRange(0, 65536, index + 1);
      _controls.add(bytes);
      _watch('control', bytes);
    }
    return _controls.fold<int>(0, (sum, bytes) => sum + bytes.length);
  }

  void releaseControls() => _controls.clear();

  Map<String, Object> readProbes() {
    for (final refs in _probes.values) {
      refs.removeWhere((ref) => ref.target == null);
    }
    return {
      for (final family in _familyRegistrations.keys)
        family: _probes[family]?.length ?? 0,
      'registrations_by_family': Map<String, int>.of(_familyRegistrations),
      'registrations': _registrations,
      'live_probe_count': _probes.values.fold<int>(
        0,
        (sum, refs) => sum + refs.length,
      ),
      'live_probe_capacity': liveProbeCapacity,
      'retained_disposed_owners': _closedOwners.length,
      'rooted_store_items': _closedOwners.fold<int>(
        0,
        (sum, p) => sum + p.currentOffset,
      ),
      'rooted_state_ids': _closedOwners.fold<int>(
        0,
        (sum, p) => sum + p.triggers.count,
      ),
      'rooted_loading_owners': _closedOwners.where((p) => p.isLoading).length,
      'rooted_listeners': _closedOwners.fold<int>(
        0,
        (sum, p) =>
            sum + (p.hasListeners ? 1 : 0) + (p.triggers.hasListeners ? 1 : 0),
      ),
      'control_bytes': _controls.fold<int>(
        0,
        (sum, bytes) => sum + bytes.length,
      ),
      'control_checksum': _controls.fold<int>(
        0,
        (sum, bytes) => sum + bytes.fold<int>(0, (sum, byte) => sum + byte),
      ),
    };
  }

  Future<Map<String, Object>> run(int cycles) async {
    if (cycles <= 0 || cycles > 1000) throw RangeError.range(cycles, 1, 1000);
    _reserve(cycles * 6);
    for (var index = 0; index < cycles; index++) {
      await _cycle();
      _cycles++;
    }
    return {
      'workload': 'pagination',
      'architecture': 'recovered-paginator-lifecycle',
      'completed_cycles': _cycles,
      'requests_started': _counters.started,
      'responses_applied': _counters.applied,
      'stale_responses_rejected': _counters.rejected,
      'explicit_retries': _counters.retries,
      'borrowed_state_preserved': _counters.borrowed,
      'remaining_operations': 0,
      'remaining_listeners': 0,
      'observed_notifications': _notifications,
      'retired_notifications': 0,
      'retained_disposed_owners': _closedOwners.length,
      'root_graph': readProbes(),
    };
  }

  Future<void> _cycle() async {
    final payload = Uint8List(65536)..fillRange(0, 65536, 7);
    final store = PageStore<Uint8List>();
    final state = PaginationState()..registerAll(['group/a', 'group/b']);
    final owner = _ObservedInfinite(_counters, store: store, triggers: state);
    final owned = _PayloadKeyPaginator(_counters);
    void observe() {
      _notifications += payload[0];
    }

    store.addListener(observe);
    state.addChangeListener(observe);
    owner.addListener(observe);
    owned.addListener(observe);
    owned.triggers.addChangeListener(observe);
    for (final (family, object) in <(String, Object)>[
      ('payload', payload),
      ('store', store),
      ('state', state),
      ('paginator', owner),
      ('paginator', owned),
      ('state', owned.triggers),
    ]) {
      _watch(family, object);
    }
    const trailing = BasicPaginationRequest(extra: {'group': 'group/a'});
    const leading = BasicPaginationRequest(edge: PaginationEdge.leading);
    final page = PageResponse(
      items: [payload],
      nextToken: const OffsetToken(1),
    );
    var gen = owner.onStart(trailing);
    owner.onComplete(trailing, await Future.value(page), generation: gen);
    gen = owner.onStart(leading);
    owner.onComplete(leading, page, generation: gen);
    if (store.itemCount != 2 || !identical(store.items.first, payload)) {
      throw StateError('Direct append/prepend application lost');
    }
    gen = owner.onStart(trailing);
    owner.onError(
      PageError(
        request: trailing,
        asyncError: AsyncError(
          StateError('fake page failure'),
          StackTrace.current,
        ),
      ),
      generation: gen,
    );
    if (!owner.hasError(key: PaginationEdge.trailing)) {
      throw StateError('Original failure missing');
    }
    gen = owner.onStart(trailing);
    owner.onComplete(trailing, page, generation: gen);
    if (owner.hasError(key: PaginationEdge.trailing)) {
      throw StateError('Explicit retry did not clear error');
    }
    state
      ..complete('group/b', nextToken: const CursorToken('keep'))
      ..startLoading('group/a');
    gen = owner.onStart(trailing);
    owner
      ..cancel(key: PaginationEdge.trailing)
      ..reset(triggerIds: ['group/a'])
      ..onComplete(trailing, page, generation: gen);
    if (store.isNotEmpty ||
        state.getToken('group/b') != const CursorToken('keep')) {
      throw StateError('Scoped reset/stale response violated');
    }
    gen = owner.onStart(trailing);
    owner.onComplete(trailing, page, generation: gen);
    if (store.itemCount != 1) {
      throw StateError('Replacement after reset missing');
    }
    gen = owner.onStart(trailing);
    final ownedRequest = BasicPaginationRequest(extra: {'key': payload});
    final ownedGeneration = owned.onStart(ownedRequest);
    owned.onComplete(ownedRequest, page, generation: ownedGeneration);
    final ownedState = owned.triggers
      ..register('owned/error')
      ..fail('owned/error', payload)
      ..setHint('owned/error', hasMore: true);
    owned.onError(
      PageError(
        request: ownedRequest,
        asyncError: AsyncError(payload, StackTrace.current),
      ),
    );
    state.fail('group/a', payload);
    owner.dispose();
    owned.dispose();
    owner.onComplete(trailing, page, generation: gen);
    if (store.isDisposed ||
        state.isDisposed ||
        !state.hasError('group/a') ||
        owned.currentOffset != 0 ||
        ownedState.count != 0 ||
        owned.triggers.hintedIds.isNotEmpty ||
        owned.error(key: payload) != null) {
      throw StateError('Owned/borrowed retirement contract violated');
    }
    _counters.borrowed++;
    store.dispose();
    state.dispose();
    if (store.itemCount != 0 ||
        state.count != 0 ||
        store.hasListeners ||
        state.hasListeners ||
        owner.hasListeners) {
      throw StateError('Retired graph retained items/listeners');
    }
    final beforeRetired = _notifications;
    store.notifyListeners();
    state.notifyChanged();
    owner.notifyListeners();
    owned.notifyListeners();
    owned.triggers.notifyChanged();
    if (_notifications != beforeRetired ||
        owned.hasListeners ||
        owned.triggers.hasListeners) {
      throw StateError('Retired owners delivered or retained observers');
    }
    _closedOwners.add(owned);
  }
}

class _PayloadKeyPaginator extends ManualPaginator<Uint8List>
    with _Instrumentation<Uint8List> {
  _PayloadKeyPaginator(this.counters);
  @override
  final _Counters counters;
  @override
  Object? keyFor(PaginationRequest request) =>
      request.extra?['key'] ?? request.edge;
}

class _Counters {
  int started = 0;
  int applied = 0;
  int rejected = 0;
  int retries = 0;
  int borrowed = 0;
}

mixin _Instrumentation<T> on Paginator<T> {
  _Counters get counters;
  @override
  int? onStart(PaginationRequest request) {
    final retry = hasError(key: keyFor(request));
    final generation = super.onStart(request);
    if (generation != null) {
      counters.started++;
      if (retry) counters.retries++;
    }
    return generation;
  }

  @override
  void applyResponse(
    PaginationRequest request,
    PageResponse<T> response, {
    bool isDirty = true,
  }) {
    super.applyResponse(request, response, isDirty: isDirty);
    counters.applied++;
  }

  @override
  void onComplete(
    PaginationRequest request,
    PageResponse<T>? response, {
    int? generation,
    bool isDirty = true,
  }) {
    final rejected =
        isDisposed ||
        (generation != null && isStale(keyFor(request), generation));
    super.onComplete(
      request,
      response,
      generation: generation,
      isDirty: isDirty,
    );
    if (rejected) counters.rejected++;
  }
}

class _ObservedInfinite extends InfinitePaginator<Uint8List>
    with _Instrumentation<Uint8List> {
  _ObservedInfinite(
    this.counters, {
    required super.store,
    required super.triggers,
  });
  @override
  final _Counters counters;
}
