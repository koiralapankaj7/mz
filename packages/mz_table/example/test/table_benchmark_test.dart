import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table_example/benchmark/table_heap.dart';

void main() {
  testWidgets(
    'TableHeapFixture exercises all 5 profiles, 10k->10->0 shrink teardown, '
    'and records all 11 probe families',
    (tester) async {
      tester.view
        ..physicalSize = const Size(1280, 720)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final heap = TableHeapFixture(
        present: tester.pumpWidget,
        frame: () => tester.pump(const Duration(milliseconds: 16)),
      );
      final initial = heap.readProbes();
      for (final family in TableHeapFixture.probeFamilies) {
        expect(initial[family], 0, reason: 'initial $family');
      }

      // 5 cycles covers all 5 TableHeapProfile profiles AND the 4th-cycle
      // 10,000 -> 10 -> 0 shrink teardown (_cycles % 4 == 3).
      final result = await heap.run(5);

      // Every TextInput.setClient during editing/filtering must disable browser
      // autofill (no 'autofill' payload) so Flutter Web does not leak
      // form.transparentTextEditing nodes inside flt-text-editing-host, and
      // every setClient must be closed by clearClient on teardown.
      final setClients = tester.testTextInput.log
          .where((c) => c.method == 'TextInput.setClient')
          .toList();
      final clearClients = tester.testTextInput.log
          .where((c) => c.method == 'TextInput.clearClient')
          .toList();
      expect(setClients, isNotEmpty);
      expect(clearClients.length, greaterThanOrEqualTo(setClients.length));
      for (final call in setClients) {
        final args = call.arguments as List<Object?>;
        final config = args[1]! as Map<Object?, Object?>;
        expect(config['autofill'], isNull);
      }
      expect(result['workload'], 'mz-table');
      expect(result['completed_cycles'], 5);
      expect(result['row_count'], 100000);
      expect(result['mounts'], 5);
      expect(result['unmounts'], 5);
      expect(result['disposals'], 5);
      expect(result['update_frames'], 30);
      expect(result['retained_fixture_roots'], 1);
      expect(result['held_closed_owners'], 1);
      expect(result['held_closed_controllers'], 1);
      expect(result['controller_disposed'], isTrue);
      expect(result['controller_attached'], isFalse);
      expect(result['held_delegates'], 0);
      expect(result['held_columns'], 0);
      expect(result['scroll_positions'], 0);
      expect(result['remaining_operations'], 0);

      final registrations = result['probe_registrations']! as Map<String, int>;
      for (final family in TableHeapFixture.probeFamilies) {
        expect(
          registrations[family],
          family == 'control' ? 0 : 5,
          reason: 'registrations[$family]',
        );
      }

      // No stray editing inputs remain mounted after teardown.
      expect(find.byType(EditableText), findsNothing);
      expect(tester.takeException(), isNull);

      await heap.dispose();
      await expectLater(heap.run(1), throwsStateError);
    },
  );

  test('TableHeapFixture control calibration retains and releases 8x64KiB', () {
    final heap = TableHeapFixture(present: (_) async {}, frame: () async {});
    expect(() => heap.retainControls(0), throwsRangeError);
    expect(() => heap.retainControls(4), throwsRangeError);

    final held = heap.retainControls(8);
    expect(held['retained_control_count'], 8);
    expect(held['retained_control_bytes'], 8 * 65536);
    expect(held['retained_control_checksum'], 65536 * 36);
    expect(held['control'], 8);
    expect(() => heap.retainControls(8), throwsStateError);

    heap.releaseControls();
    final released = heap.readProbes();
    expect(released['retained_control_count'], 0);
    expect(released['retained_control_bytes'], 0);
    expect(released['retained_control_checksum'], 0);
  });
}
