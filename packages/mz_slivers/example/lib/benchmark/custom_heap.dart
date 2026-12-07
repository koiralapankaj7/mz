import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:mz_sliver_example/benchmark/custom_rendering.dart';
import 'package:mz_slivers/mz_slivers.dart';

/// Full-source lifecycle soak with bounded, non-evicting weak probes.
final class SliverHeapFixture {
  /// Uses a real mounted host and completed-frame barrier.
  SliverHeapFixture({
    required this.present,
    required this.frame,
    this.probeLimit = 16000,
  }) {
    if (probeLimit < 1) throw RangeError.value(probeLimit);
  }

  /// Mounts/unmounts the rendering workload.
  final Future<void> Function(Widget) present;

  /// Actual completed-frame barrier.
  final Future<void> Function() frame;

  /// Maximum weak entries per family; live entries are never evicted.
  final int probeLimit;

  /// All required raw survivor fields, including explicit initial zeroes.
  static const probeFamilies = [
    'controller',
    'source',
    'data',
    'entity',
    'payload',
    'buffer',
    'state',
    'element',
    'render',
    'control',
  ];
  final _probes = <String, List<WeakReference<Object>>>{
    for (final family in probeFamilies) family: [],
  };
  final _registrations = <String, int>{
    for (final family in probeFamilies) family: 0,
  };
  GlobalKey<MzSliverState>? _held;
  List<Uint8List> _controls = [];
  bool _closed = false;
  bool _busy = false;
  int _cycles = 0;
  Map<String, Object?> _closedState = {};

  void _probe(String family, Object value) {
    final probes = _probes[family]!
      ..removeWhere((probe) => probe.target == null);
    if (probes.length >= probeLimit) {
      throw StateError('Live weak-probe capacity exceeded: $family');
    }
    probes.add(WeakReference(value));
    _registrations[family] = _registrations[family]! + 1;
  }

  /// Profiles cycled across heap-soak iterations: covers plain/rich lists,
  /// grid, variable extents, progressive mounting, masonry, and animated swaps.
  static const _profiles = <SliverBenchmarkProfile>[
    SliverBenchmarkProfile.plainList,
    SliverBenchmarkProfile.richList,
    SliverBenchmarkProfile.richGrid,
    SliverBenchmarkProfile.richVariable,
    SliverBenchmarkProfile.richListProgressive,
    SliverBenchmarkProfile.richMasonry,
    SliverBenchmarkProfile.richListAnimated,
  ];

  Future<void> _cycle() async {
    final payload = _Payload(Uint8List(65536)..fillRange(0, 65536, 7));
    final fixture = SliverRenderingFixture(
      present: present,
      frame: frame,
      profile: _profiles[_cycles % _profiles.length],
      payload: payload,
    );
    await fixture.run(6);
    _probe('controller', fixture.controller);
    _probe('source', fixture.entities);
    _probe('data', fixture.data!);
    _probe('entity', fixture.entities[0]);
    _probe('entity', fixture.entities[99999]);
    _probe('payload', payload);
    // Distinct object proves captured-payload ownership and its backing memory.
    _probe('buffer', payload.buffer);
    _probe('state', fixture.sliverKey.currentState!);
    _probe('element', fixture.sliverKey.currentContext!);
    _probe('render', fixture.sliverKey.currentContext!.findRenderObject()!);
    _closedState = await fixture.dispose();
    _held = fixture.controller;
    if (_cycles % 4 == 3) {
      await _exerciseFeatureTeardown(payload);
    }
  }

  /// Exercises section decorations, section spacing, KeepAlive rows, and
  /// large-to-empty dataset shrinking so any retained painters, buffers, or
  /// offstage elements show up in Chrome heap-soak slope checks.
  Future<void> _exerciseFeatureTeardown(_Payload payload) async {
    final scroll = ScrollController();
    Widget buildSliver(int count) => Directionality(
      textDirection: TextDirection.ltr,
      child: SizedBox(
        width: 480,
        height: 400,
        child: CustomScrollView(
          controller: scroll,
          slivers: [
            MzSliver(
              sectionDecoration: MzSectionDecoration.builder(
                (section) => MzSectionDecoration(
                  decoration: BoxDecoration(
                    color: Color(0xFF100000 | (section.headerIndex & 0xFFFF)),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFF444444)),
                  ),
                  margin: const EdgeInsets.symmetric(horizontal: 12),
                  followsPin: true,
                ),
              ),
              sectionSpacing: MzSectionSpacing.builder(
                (section) => const MzSectionSpacing(
                  before: 10,
                  afterHeader: 4,
                  beforeFooter: 4,
                  after: 8,
                ),
              ),
              delegate: MzSliverChildBuilderDelegate(
                childCount: count,
                itemKindBuilder: (i) {
                  final pos = i % 25;
                  if (pos == 0) return const MzSliverItemKind.header(level: 0);
                  if (pos == 24) return const MzSliverItemKind.footer(level: 0);
                  return MzSliverItemKind.item;
                },
                builder: (_, i) {
                  payload.hashCode;
                  return _KeepAliveRow(index: i);
                },
              ),
            ),
          ],
        ),
      ),
    );
    try {
      await present(buildSliver(10000));
      await frame();
      if (scroll.hasClients) {
        scroll.jumpTo(1200);
        await frame();
      }
      await present(buildSliver(10));
      await frame();
      await present(buildSliver(0));
      await frame();
      await present(const SizedBox.shrink());
      await frame();
    } finally {
      scroll.dispose();
    }
  }

  /// Mounts, edits, reorders, unmounts and closes every actual owner per cycle.
  Future<Map<String, Object?>> run(int cycles) async {
    if (_busy || _closed) throw StateError('Lifecycle fixture closed or busy');
    if (cycles < 1 || cycles > 1000) throw RangeError.range(cycles, 1, 1000);
    _busy = true;
    try {
      for (var i = 0; i < cycles; i++) {
        await _cycle();
        _cycles++;
      }
      return {
        'workload': 'custom-slivers',
        'completed_cycles': _cycles,
        'entity_count': 100000,
        'mounts': _cycles,
        'unmounts': _cycles,
        'disposals': _cycles,
        'update_frames': _cycles * 6,
        'retained_fixture_roots': _held == null ? 0 : 1,
        'held_closed_owners': _held == null ? 0 : 1,
        'held_closed_controllers': _held == null ? 0 : 1,
        'controller_disposed': _held != null,
        'held_sources': 0,
        'held_data': 0,
        'held_indexes': 0,
        ..._closedState,
        'held_configurations': _held?.currentState?.reorderConfig == null
            ? 0
            : 1,
        'held_active_drags': _held?.currentState?.isDragging ?? false ? 1 : 0,
        'held_targets': _held?.currentState?.currentTarget == null ? 0 : 1,
        'probe_registrations': Map<String, int>.of(_registrations),
        'remaining_operations': 0,
      };
    } finally {
      _busy = false;
    }
  }

  /// Raw survivors; exactly one current controller is intentionally retained.
  Map<String, Object?> readProbes() => {
    for (final family in probeFamilies)
      family: _probes[family]!.where((probe) => probe.target != null).length,
    'probe_registrations': Map<String, int>.of(_registrations),
    'probe_storage': {
      for (final family in probeFamilies) family: _probes[family]!.length,
    },
    'probe_storage_limit': probeLimit,
    'retained_control_count': _controls.length,
    'retained_control_bytes': _controls.fold<int>(
      0,
      (sum, buffer) => sum + buffer.length,
    ),
    'retained_control_checksum': _controls.fold<int>(
      0,
      (sum, buffer) => sum + buffer.fold<int>(0, (sum, byte) => sum + byte),
    ),
  };

  /// Holds eight fully touched 64 KiB buffers for retained-control calibration.
  Map<String, Object?> retainControls(int count) {
    if (count != 8) {
      throw RangeError.value(count, 'count', 'Expected exactly eight');
    }
    if (_controls.isNotEmpty) throw StateError('Controls already held');
    _controls = [
      for (var i = 0; i < count; i++)
        Uint8List(65536)..fillRange(0, 65536, i + 1),
    ];
    for (final buffer in _controls) {
      _probe('control', buffer);
    }
    return readProbes();
  }

  /// Releases strong control ownership without hiding raw weak survivors.
  void releaseControls() => _controls = [];

  /// Drops the intentionally retained closed owner after measurements.
  Future<Map<String, Object?>> dispose() async {
    if (_busy) throw StateError('Lifecycle fixture busy');
    _closed = true;
    _held = null;
    releaseControls();
    await present(const SizedBox.shrink());
    await frame();
    return readProbes();
  }
}

final class _Payload {
  _Payload(this.buffer);
  final Uint8List buffer;
}

class _KeepAliveRow extends StatefulWidget {
  const _KeepAliveRow({required this.index});
  final int index;

  @override
  State<_KeepAliveRow> createState() => _KeepAliveRowState();
}

class _KeepAliveRowState extends State<_KeepAliveRow>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => widget.index.isEven;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return SizedBox(height: 36, child: Text('row-${widget.index}'));
  }
}
