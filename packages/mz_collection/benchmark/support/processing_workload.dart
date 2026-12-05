import 'package:mz_collection/mz_collection.dart';

typedef ProcessingRecord = ({String id, int category, int amount});

/// Coherent direct-object workloads; VM timings are diagnostic only.
Map<String, Object> runCollectionProcessing({
  List<int> counts = const [1000, 10000, 100000],
  int warmupIterations = 10,
  int measuredIterations = 100,
  void Function(
    int count,
    String scenario,
    String phase,
    int iteration, {
    required bool start,
  })?
  onBoundary,
  void Function({required bool closed, required bool empty})? onTeardown,
}) {
  if (counts.isEmpty ||
      counts.any((count) => count < 1) ||
      warmupIterations < 0 ||
      measuredIterations < 1) {
    throw ArgumentError('Counts and measured iterations must be positive');
  }
  final results = <Map<String, Object>>[];
  for (final count in counts) {
    final groupsCount = count < 100 ? count : 100;
    final input = List.generate(
      count,
      (index) => (id: '$index', category: index % 100, amount: count - index),
      growable: false,
    );
    final samples = <String, List<int>>{};
    final cold = <String, int>{};
    for (
      var iteration = 0;
      iteration < warmupIterations + measuredIterations;
      iteration++
    ) {
      final groups = GroupManager<ProcessingRecord>(
        options: [
          GroupOption<ProcessingRecord, int>(
            id: 'category',
            valueBuilder: (item) => item.category,
          ),
        ],
      );
      final sort = SortManager<ProcessingRecord>(
        options: [
          ValueSortOption<ProcessingRecord, int>(
            id: 'amount',
            sortIdentifier: (item) => item.amount,
          ),
        ],
      );
      final controller = CollectionController<ProcessingRecord>(
        keyOf: (item) => item.id,
        group: groups,
        sort: sort,
      );
      final projection = CollectionProjection<ProcessingRecord>(
        controller: controller,
      );
      void measure(String name, void Function() operation) {
        final phase = iteration < warmupIterations ? 'warmup' : 'measured';
        final phaseIteration = phase == 'warmup'
            ? iteration
            : iteration - warmupIterations;
        onBoundary?.call(count, name, phase, phaseIteration, start: true);
        final watch = Stopwatch()..start();
        operation();
        watch.stop();
        onBoundary?.call(count, name, phase, phaseIteration, start: false);
        cold.putIfAbsent(name, () => watch.elapsedMicroseconds);
        if (iteration >= warmupIterations) {
          (samples[name] ??= []).add(watch.elapsedMicroseconds);
        }
      }

      try {
        measure('grouped_sorted_addAll', () => controller.addAll(input));
        if (controller.length != count ||
            projection.totalSlots != count + groupsCount) {
          throw StateError('Lost grouped records');
        }
        measure('stable_key_index', () {
          final index = projection.indexOfKey(input.last.id);
          if (!identical(projection.getItem(index), input.last)) {
            throw StateError('Lost direct entity reference');
          }
        });
        measure('collapse_expand', () {
          projection.collapseAll();
          if (projection.totalSlots != groupsCount) {
            throw StateError('Collapsed range contains items');
          }
          projection.expandAll();
        });
        controller.selection.select(input.first.id);
        measure('bulk_diff', () {
          controller.applyDiff(
            removals: [input.first.id],
            upserts: [(id: 'new', category: 0, amount: 1)],
          );
        });
        if (controller.length != count || controller.selection.count != 0) {
          throw StateError('Diff or retired selection cleanup failed');
        }
      } finally {
        projection.close();
        controller.close();
        groups.close();
        sort.close();
        final closed =
            projection.isDisposed &&
            controller.isDisposed &&
            groups.isDisposed &&
            sort.isDisposed;
        final empty =
            projection.totalSlots == 0 &&
            controller.sourceItems.isEmpty &&
            groups.length == 0 &&
            sort.length == 0;
        _assertReleased(closed: closed, empty: empty);
        onTeardown?.call(closed: closed, empty: empty);
      }
    }
    for (final MapEntry(:key, :value) in samples.entries) {
      final ordered = [...value]..sort();
      results.add({
        'count': count,
        'scenario': key,
        'warmup_iterations': warmupIterations,
        'measured_iterations': value.length,
        'cold_us': cold[key]!,
        'samples_us': List<int>.of(value),
        'p50_us': ordered[(ordered.length * .5).ceil() - 1],
        'p95_us': ordered[(ordered.length * .95).ceil() - 1],
        'p99_us': ordered[(ordered.length * .99).ceil() - 1],
        'worst_us': ordered.last,
      });
    }
  }
  return {
    'workload': 'direct-domain-collection-processing',
    'scope': 'Processing only; no rendering, heap or FPS acceptance',
    'results': results,
    'remaining_operations': 0,
  };
}

void _assertReleased({required bool closed, required bool empty}) {
  if (!closed || !empty) throw StateError('Owned teardown retained records');
}
