import 'dart:typed_data';

import 'package:mz_collection/pagination.dart';
import 'package:test/test.dart';

import '../support/lifecycle_soak.dart';

void main() {
  group('original pagination lifecycle fixture', () {
    test('rejects invalid batches without running a partial cycle', () async {
      final soak = PaginationLifecycleSoak();
      await expectLater(soak.run(0), throwsRangeError);
      expect(soak.completedCycles, 0);
    });
    test('executes all phases with direct entities and scoped state', () async {
      final soak = PaginationLifecycleSoak();
      final result = await soak.run(2);
      expect(result['workload'], 'pagination');
      expect(result['completed_cycles'], 2);
      expect(result['requests_started'], 16);
      expect(result['responses_applied'], 10);
      expect(result['stale_responses_rejected'], 4);
      expect(result['explicit_retries'], 2);
      expect(result['remaining_operations'], 0);
      expect(result['remaining_listeners'], 0);
      expect(result['observed_notifications'], greaterThan(0));
      expect(result['retired_notifications'], 0);
      expect(result['borrowed_state_preserved'], 2);
      expect(result['retained_disposed_owners'], 2);
      expect(soak.readProbes()['registrations_by_family'], {
        'payload': 2,
        'store': 2,
        'state': 4,
        'paginator': 4,
        'control': 0,
      });
    });
    test(
      'cumulative counters and rooted retired owners never disappear',
      () async {
        final soak = PaginationLifecycleSoak();
        await soak.run(1);
        final second = await soak.run(2);
        expect(second['completed_cycles'], 3);
        expect(second['retained_disposed_owners'], 3);
        expect(soak.readProbes()['registrations'], 18);
        expect(soak.readProbes()['retained_disposed_owners'], 3);
        expect(soak.readProbes()['rooted_store_items'], 0);
      },
    );
    test('positive controls touch every byte and release roots explicitly', () {
      final soak = PaginationLifecycleSoak();
      expect(soak.retainControls(8), 524288);
      final probes = soak.readProbes();
      expect(probes['control'], 8);
      expect(probes['control_bytes'], 524288);
      expect(probes['control_checksum'], 2359296);
      soak.releaseControls();
      expect(soak.readProbes()['control_bytes'], 0);
    });
    test(
      'live cap throws before silent probe eviction or partial batch',
      () async {
        final soak = PaginationLifecycleSoak(liveProbeCapacity: 16)
          ..retainControls(8);
        await soak.run(1);
        final before = soak.readProbes();
        await expectLater(soak.run(2), throwsStateError);
        expect(soak.completedCycles, 1);
        expect(soak.readProbes()['registrations'], before['registrations']);
      },
    );
    test('disposed owned store releases its payload through held owner', () {
      final payload = Uint8List(65536)..fillRange(0, 65536, 7);
      final owner = Paginator<Uint8List>.manual();
      const request = BasicPaginationRequest();
      owner
        ..onComplete(request, PageResponse(items: [payload]))
        ..dispose();
      expect(owner.currentOffset, 0);
    });
  });
}
