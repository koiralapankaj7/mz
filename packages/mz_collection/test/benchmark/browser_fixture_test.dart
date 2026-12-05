import 'package:test/test.dart';

import '../../benchmark/support/collection_lifecycle_soak.dart';
import '../../benchmark/support/processing_workload.dart';

void main() {
  test(
    'probe protocol includes explicit zero fields before calibration',
    () async {
      const families = [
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
      final soak = CollectionLifecycleSoak();
      expect(soak.readProbes(), {for (final family in families) family: 0});
      final result = await soak.run(1);
      final beforeControls = soak.readProbes();
      expect(beforeControls.keys, unorderedEquals(families));
      expect(beforeControls.values, everyElement(isA<int>()));
      expect(beforeControls['control'], 0);
      final registrations = result['probe_registrations']! as Map<String, int>;
      expect(registrations.keys, unorderedEquals(families));
      expect(registrations['control'], 0);
      expect(soak.retainControls(8), 8 * 65536);
      expect(soak.readProbes()['control'], 8);
      soak.releaseControls();
    },
  );

  test('processing executes every complete direct-object scenario', () {
    final result = runCollectionProcessing(
      counts: [128],
      warmupIterations: 1,
      measuredIterations: 3,
    );
    expect(result['workload'], 'direct-domain-collection-processing');
    expect(result['remaining_operations'], 0);
    final rows = result['results']! as List<Map<String, Object>>;
    expect(rows.map((row) => row['scenario']), [
      'grouped_sorted_addAll',
      'stable_key_index',
      'collapse_expand',
      'bulk_diff',
    ]);
    for (final row in rows) {
      expect(row['count'], 128);
      expect(row['warmup_iterations'], 1);
      expect(row['measured_iterations'], 3);
      expect(row['samples_us'], hasLength(3));
      expect(row['p50_us'], lessThanOrEqualTo(row['p95_us']! as int));
      expect(row['p95_us'], lessThanOrEqualTo(row['p99_us']! as int));
      expect(row['p99_us'], lessThanOrEqualTo(row['worst_us']! as int));
    }
  });

  test('processing rejects empty or incomplete measurement configuration', () {
    expect(() => runCollectionProcessing(counts: []), throwsArgumentError);
    expect(
      () => runCollectionProcessing(counts: [0]),
      throwsArgumentError,
    );
    expect(
      () => runCollectionProcessing(measuredIterations: 0),
      throwsArgumentError,
    );
  });

  test(
    'heap fixture retains exactly empty closed owners and borrowed view',
    () async {
      final soak = CollectionLifecycleSoak();
      final result = await soak.run(3);
      expect(result['workload'], 'domain-collections');
      expect(result['completed_cycles'], 3);
      expect(result['records_per_cycle'], 128);
      expect(result['remaining_operations'], 0);
      expect(result['retained_fixture_roots'], 9);
      final state = result['retained_owner_state']! as Map<String, int>;
      expect(state['closed_owners'], 8);
      expect(
        state.keys,
        containsAll([
          'source_items',
          'keyed_items',
          'projection_slots',
          'root_items',
          'root_children',
          'selection_keys',
          'pagination_states',
          'filter_definitions',
          'sort_definitions',
          'group_definitions',
          'aggregations',
          'links',
          'listeners',
        ]),
      );
      expect(
        state.entries
            .where((entry) => entry.key != 'closed_owners')
            .map((entry) => entry.value),
        everyElement(0),
      );
      final registrations = result['probe_registrations']! as Map<String, int>;
      expect(registrations['domain_entity'], 6);
      expect(registrations['payload'], 3);
      expect(registrations['node'], 27);
      expect(registrations['observer'], 24);
      for (final owner in [
        'controller',
        'projection',
        'filter',
        'sort',
        'group',
        'selection',
        'aggregate',
        'link',
        'source_view',
      ]) {
        expect(registrations[owner], 3);
      }
      expect(result['probe_storage_limit_per_family'], 16384);
      expect(result['probe_storage'], lessThanOrEqualTo(3 * 29));
      final next = await soak.run(1);
      expect(next['completed_cycles'], 4);
      expect(next['retained_fixture_roots'], 9);
    },
  );

  test(
    'positive controls touch eight64KiB buffers and remain independent',
    () async {
      final soak = CollectionLifecycleSoak();
      expect(soak.retainControls(8), 8 * 65536);
      expect(soak.controlChecksum, 65536 * 36);
      expect(soak.readProbes()['control'], 8);
      await soak.run(1);
      expect(soak.controlChecksum, 65536 * 36);
      soak.releaseControls();
      expect(soak.controlChecksum, 0);
      expect(soak.retainedControlBytes, 0);
    },
  );

  test('heap fixture rejects unbounded or empty commands', () {
    final soak = CollectionLifecycleSoak();
    expect(() => soak.run(0), throwsRangeError);
    expect(() => soak.run(1001), throwsRangeError);
    expect(() => soak.retainControls(0), throwsRangeError);
    expect(() => soak.retainControls(9), throwsRangeError);
  });
}
