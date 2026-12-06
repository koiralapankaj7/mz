import 'dart:typed_data';

import 'package:meta/meta.dart';
import 'package:mz_collection/mz_collection.dart';

/// Primitive-only ownership fixture retaining nine explicit disposed roots.
class CollectionLifecycleSoak {
  static const _families = [
    'domain_entity',
    'payload',
    'node',
    'observer',
    'controller',
    'projection',
    'filter',
    'sort',
    'group',
    'selection',
    'aggregate',
    'link',
    'source_view',
    'control',
  ];
  final _probes = <String, List<WeakReference<Object>>>{
    for (final kind in _families) kind: [],
  };
  final _registrations = <String, int>{
    for (final kind in _families) kind: 0,
  };
  final _controls = <Uint8List>[];
  late CollectionController<_Entity> _controller;
  late CollectionProjection<_Entity> _projection;
  late FilterManager<_Entity> _filter;
  late SortManager<_Entity> _sort;
  late GroupManager<_Entity> _group;
  late SelectionManager _selection;
  late AggregationManager<_Entity> _aggregate;
  late LinkManager _link;
  late List<_Entity> _sourceView;
  var _cycles = 0;

  static const _probeLimit = 16384;

  void _watch(String kind, Object object) {
    final probes = _probes[kind] ??= [];
    if (probes.length >= 1024) {
      probes.removeWhere((probe) => probe.target == null);
    }
    if (probes.length >= _probeLimit) {
      throw StateError('Live $kind probes exceeded the calibrated bound');
    }
    probes.add(WeakReference(object));
    _registrations.update(kind, (count) => count + 1, ifAbsent: () => 1);
  }

  /// Holds eight fully touched positive controls independently of owner roots.
  int retainControls(int count) {
    if (count < 1 || count > 8 || _controls.isNotEmpty) {
      throw RangeError.range(count, 1, 8, 'count');
    }
    for (var index = 0; index < count; index++) {
      final payload = Uint8List(65536)..fillRange(0, 65536, index + 1);
      _controls.add(payload);
      _watch('control', payload);
    }
    final expectedChecksum = 65536 * count * (count + 1) ~/ 2;
    if (controlChecksum != expectedChecksum) {
      throw StateError('Calibration buffers were not fully touched');
    }
    return retainedControlBytes;
  }

  /// Currently rooted calibration backing storage.
  int get retainedControlBytes => _controls.length * 65536;

  /// Reads every touched byte so calibration cannot use untouched buffers.
  int get controlChecksum => _controls.fold(
    0,
    (sum, bytes) => sum + bytes.fold(0, (sum, byte) => sum + byte),
  );

  /// Releases calibration without dropping any disposed collection owner.
  void releaseControls() => _controls.clear();

  /// Raw live weak counts; the runner accounts for nine intentional roots.
  Map<String, int> readProbes() {
    final result = {
      for (final MapEntry(:key, :value) in _probes.entries)
        key: value.where((probe) => probe.target != null).length,
    };
    for (final probes in _probes.values) {
      probes.removeWhere((probe) => probe.target == null);
    }
    return result;
  }

  /// Executes complete lifecycles without exposing tracked objects to CDP.
  Future<Map<String, Object>> run(int cycles) {
    if (cycles < 1 || cycles > 1000) {
      throw RangeError.range(cycles, 1, 1000, 'cycles');
    }
    return _run(cycles);
  }

  Future<Map<String, Object>> _run(int cycles) async {
    for (var index = 0; index < cycles; index++) {
      await _cycle();
      _cycles++;
    }
    final state = _state();
    if (state['closed_owners'] != 8 ||
        state.entries
            .where((entry) => entry.key != 'closed_owners')
            .any((entry) => entry.value != 0)) {
      throw StateError('Disposed retained roots still own resources: $state');
    }
    return {
      'workload': 'domain-collections',
      'completed_cycles': _cycles,
      'records_per_cycle': 128,
      'remaining_operations': 0,
      'retained_fixture_roots': 9,
      'retained_owner_state': state,
      'probe_registrations': Map<String, int>.of(_registrations),
      'probe_storage': _probes.values.fold<int>(
        0,
        (sum, probes) => sum + probes.length,
      ),
      'probe_storage_limit_per_family': _probeLimit,
    };
  }

  List<ChangeListenable> get _owners => [
    _controller,
    _projection,
    _filter,
    _sort,
    _group,
    _selection,
    _aggregate,
    _link,
  ];

  Map<String, int> _state() => {
    'closed_owners': _owners.where((owner) => owner.isDisposed).length,
    'source_items': _sourceView.length,
    'keyed_items': _controller.length,
    'projection_slots': _projection.totalSlots,
    'root_items': _controller.root.length,
    'root_children': _controller.root.children.length,
    'selection_keys': _selection.count,
    'pagination_states': _controller.pagination.count,
    'filter_definitions': _filter.filterCount,
    'sort_definitions': _sort.length,
    'group_definitions': _group.length,
    'aggregations': _aggregate.length,
    'links': _link.length,
    'listeners': _owners.where((owner) => owner.hasListeners).length,
  };

  void _listen(ChangeListenable owner, Uint8List payload) {
    void observer() {
      if (payload.first != 7) throw StateError('Callback payload changed');
    }

    _watch('observer', observer);
    owner.addChangeListener(observer);
  }

  Future<void> _cycle() async {
    final payload = Uint8List(65536)..fillRange(0, 65536, 7);
    final items = List.generate(
      128,
      (index) => _Entity('$index', index % 4, 128 - index, payload),
    );
    final search = SearchFilter<_Entity>(
      valuesRetriever: (item) {
        if (payload.first != 7) throw StateError('Search capture changed');
        return ['fixture', item.id];
      },
    );
    search.query = 'fixture';
    final filter = FilterManager<_Entity>(filters: [search]);
    final sort = SortManager<_Entity>(
      options: [
        ValueSortOption<_Entity, int>(
          id: 'amount',
          sortIdentifier: (item) => item.amount + payload.first - 7,
        ),
      ],
    );
    final group = GroupManager<_Entity>(
      options: [
        GroupOption<_Entity, int>(
          id: 'category',
          valueBuilder: (item) => item.category + payload.first - 7,
        ),
      ],
    );
    final selection = SelectionManager();
    final aggregate = AggregationManager<_Entity>(
      aggregations: [
        Aggregation.sum<_Entity>(
          id: 'amount',
          valueGetter: (item) => item.amount + payload.first - 7,
        ),
      ],
    );
    final link = LinkManager();
    final controller = CollectionController<_Entity>(
      keyOf: (item) {
        if (payload.first != 7) throw StateError('Identity capture changed');
        return item.id;
      },
      dataLoader: (_) async {
        if (payload.first != 7) throw StateError('Loader capture changed');
        return const PageResponse<_Entity>.empty();
      },
      filter: filter,
      sort: sort,
      group: group,
      selection: selection,
    );
    final projection = CollectionProjection<_Entity>(
      controller: controller,
      aggregations: aggregate,
    );
    await controller.load();
    controller.addAll(items);
    final sourceView = controller.sourceItems;
    for (final (kind, object) in <(String, Object)>[
      ('payload', payload),
      ('domain_entity', items.first),
      ('domain_entity', items.last),
      ('controller', controller),
      ('projection', projection),
      ('filter', filter),
      ('sort', sort),
      ('group', group),
      ('selection', selection),
      ('aggregate', aggregate),
      ('link', link),
      ('source_view', sourceView),
    ]) {
      _watch(kind, object);
    }
    for (final owner in <ChangeListenable>[
      controller,
      projection,
      filter,
      sort,
      group,
      selection,
      aggregate,
      link,
    ]) {
      _listen(owner, payload);
    }
    if (projection.totalSlots != 132 ||
        !identical(
          projection.getItem(projection.indexOfKey('127')),
          items.last,
        )) {
      throw StateError('Direct projection failed');
    }
    for (final node in [controller.root, ...controller.root.children]) {
      _watch('node', node);
    }
    selection.select('0');
    link.add(
      NodeLink(
        id: 'related',
        sourceId: '0',
        targetId: '127',
        type: 'related',
        metadata: {'payload': payload},
      ),
    );
    if (aggregate.computeOne<double>('amount', controller.sourceItems) !=
        8256) {
      throw StateError('Captured aggregation failed');
    }
    projection.collapseAll();
    projection.expandAll();
    controller.applyDiff(removals: ['0'], upserts: [items.last]);
    if (selection.count != 0 || controller.length != 127) {
      throw StateError('Retired identity remained selected');
    }
    for (final node in controller.root.children) {
      _watch('node', node);
    }
    projection.close();
    controller.close();
    filter.close();
    sort.close();
    group.close();
    selection.close();
    aggregate.close();
    link.close();
    _controller = controller;
    _projection = projection;
    _filter = filter;
    _sort = sort;
    _group = group;
    _selection = selection;
    _aggregate = aggregate;
    _link = link;
    _sourceView = sourceView;
    if (controller.containsKey('127')) {
      throw StateError('Terminal controller retained identity');
    }
  }
}

@immutable
class _Entity {
  const _Entity(this.id, this.category, this.amount, this.payload);
  final String id;
  final int category;
  final int amount;
  final Uint8List payload;
}
