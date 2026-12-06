// Compares display projections over one controller: Pankaj's original
// SlotManager (prebuilt and on-demand slots) and CollectionProjection.
// VM timings, diagnostic only. Run: dart run benchmark/projection_compare.dart
// ignore_for_file: avoid_print

import 'dart:math' as math;

import 'package:mz_collection/mz_collection.dart';

import 'support/original_slot_manager.dart' as original;

typedef Row = ({String id, int a, int b, int amount});

abstract interface class _Projection {
  int get total;
  bool isHeader(int index);
  Row? itemAt(int index);
  int indexOfKey(String key);
  String firstGroupId();
  void toggle(String groupId);
  void collapseAll();
  void expandAll();
  void close();
}

final class _Original implements _Projection {
  _Original(CollectionController<Row> controller, {required bool prebuilt})
    : manager = original.SlotManager<Row>(
        controller: controller,
        usePrebuiltSlots: prebuilt,
      );
  final original.SlotManager<Row> manager;
  @override
  int get total => manager.totalSlots;
  @override
  bool isHeader(int index) => manager.isHeader(index);
  @override
  Row? itemAt(int index) => manager.getItem(index);
  @override
  int indexOfKey(String key) => manager.indexOfKey(key);
  @override
  String firstGroupId() =>
      (manager.getSlot(0)! as original.GroupHeaderSlot<Row>).groupId;
  @override
  void toggle(String groupId) => manager.toggleCollapse(groupId);
  @override
  void collapseAll() => manager.collapseAll();
  @override
  void expandAll() => manager.expandAll();
  @override
  void close() => manager.dispose();
}

final class _Current implements _Projection {
  _Current(CollectionController<Row> controller)
    : projection = CollectionProjection<Row>(controller: controller);
  final CollectionProjection<Row> projection;
  @override
  int get total => projection.totalSlots;
  @override
  bool isHeader(int index) => projection.isHeader(index);
  @override
  Row? itemAt(int index) => projection.getItem(index);
  @override
  int indexOfKey(String key) => projection.indexOfKey(key);
  @override
  String firstGroupId() => projection.headerAt(0)!.groupId;
  @override
  void toggle(String groupId) => projection.toggleCollapse(groupId);
  @override
  void collapseAll() => projection.collapseAll();
  @override
  void expandAll() => projection.expandAll();
  @override
  void close() => projection.close();
}

const _count = 100000;
const _iterations = 15;
const _warmup = 3;

void main() {
  final input = List<Row>.generate(
    _count,
    (i) => (id: '$i', a: i % 100, b: (i ~/ 100) % 10, amount: _count - i),
    growable: false,
  );
  final implementations =
      <String, _Projection Function(CollectionController<Row>)>{
        'original-prebuilt': (c) => _Original(c, prebuilt: true),
        'original-on-demand': (c) => _Original(c, prebuilt: false),
        'projection': _Current.new,
      };
  final scenarios = <String, List<GroupOption<Row, dynamic>> Function()>{
    'flat': () => [],
    'grouped-100': () => [
      GroupOption<Row, int>(id: 'a', valueBuilder: (r) => r.a),
    ],
    'grouped-100x10': () => [
      GroupOption<Row, int>(id: 'a', valueBuilder: (r) => r.a),
      GroupOption<Row, int>(id: 'b', valueBuilder: (r) => r.b, order: 1),
    ],
  };
  final random = math.Random(7);
  final probes = List<int>.generate(1000000, (_) => random.nextInt(_count));
  final keys = List<String>.generate(1000, (_) => '${random.nextInt(_count)}');

  print('scenario,implementation,operation,median_us,p90_us');
  for (final MapEntry(key: scenario, value: options) in scenarios.entries) {
    for (final MapEntry(key: name, value: create) in implementations.entries) {
      final samples = <String, List<int>>{};
      for (var iteration = 0; iteration < _warmup + _iterations; iteration++) {
        final groups = GroupManager<Row>(options: options());
        final controller = CollectionController<Row>(
          keyOf: (r) => r.id,
          group: options().isEmpty ? null : groups,
        )..addAll(input);
        void measure(String operation, void Function() body) {
          final watch = Stopwatch()..start();
          body();
          watch.stop();
          if (iteration >= _warmup) {
            (samples[operation] ??= []).add(watch.elapsedMicroseconds);
          }
        }

        late _Projection projection;
        measure('build', () => projection = create(controller));
        final total = projection.total;
        var sink = 0;
        measure('scan_all', () {
          for (var i = 0; i < total; i++) {
            if (!projection.isHeader(i) && projection.itemAt(i) != null) sink++;
          }
        });
        measure('random_1m', () {
          for (final p in probes) {
            if (p < total && projection.itemAt(p) != null) sink++;
          }
        });
        measure('index_of_key_1k', () {
          for (final k in keys) {
            sink += projection.indexOfKey(k);
          }
        });
        if (options().isNotEmpty) {
          final group = projection.firstGroupId();
          measure('toggle_group', () {
            projection
              ..toggle(group)
              ..toggle(group);
          });
          measure('collapse_expand_all', () {
            projection
              ..collapseAll()
              ..expandAll();
          });
        }
        if (projection.total != total || sink == 0) {
          throw StateError('$scenario/$name: inconsistent projection');
        }
        projection.close();
        controller.close();
        groups.close();
      }
      for (final MapEntry(key: operation, value: values) in samples.entries) {
        values.sort();
        final median = values[values.length ~/ 2];
        final p90 =
            values[(values.length * 0.9).floor().clamp(0, values.length - 1)];
        print('$scenario,$name,$operation,$median,$p90');
      }
    }
  }
}
