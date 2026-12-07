import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_sliver_example/benchmark/custom_heap.dart';
import 'package:mz_sliver_example/benchmark/custom_rendering.dart';
import 'package:mz_slivers/mz_slivers.dart';

/// Every item of [data]: kind and declared extent.
List<Object?> _items(MzSliverChildDelegate data) => [
  for (var i = 0; i < data.childCount; i++) (data.kindOf(i), data.extentOf(i)),
];

void main() {
  testWidgets('full rich original rendering phases acknowledge actual paint', (
    tester,
  ) async {
    final marks = <String>[];
    final fixture = SliverRenderingFixture(
      present: tester.pumpWidget,
      frame: () => tester.pump(const Duration(milliseconds: 16)),
      mark: marks.add,
    );
    final result = await fixture.run(6);
    expect(result['workload'], 'custom-sliver-rendering');
    expect(result['entity_count'], 100000);
    expect(result['completed_frames'], 6);
    expect(result['observed_frame_updates'], 6);
    expect(result['last_painted_update'], 6);
    expect(result['painted_update_checksum'], 21);
    expect(result['phase_counters'], {
      'scroll': 1,
      'layout': 1,
      'expansion': 1,
      'reorder': 1,
      'edit': 1,
      'data': 1,
    });
    expect(result['remaining_operations'], 0);
    expect(result['drag_starts'], 1);
    expect(result['reorder_commits'], 1);
    expect(result['edits'], 1);
    for (final phase in [
      'scroll',
      'layout',
      'expansion',
      'reorder',
      'focus_edit',
      'data_revision',
    ]) {
      expect(result['${phase}_updates'], 1);
    }
    expect(marks.length, 12);
    expect(marks.first, 'mz-sliver:rich-list:1:start');
    expect(marks.last, 'mz-sliver:rich-list:6:end');
    expect(tester.takeException(), isNull);
    final closed = await fixture.dispose();
    expect(closed['live_cells'], 0);
    expect(closed['scroll_positions'], 0);
    expect(closed['listeners'], 0);
    expect(closed['controller_attached'], isFalse);
    expect(await fixture.dispose(), closed);
    await expectLater(fixture.run(1), throwsStateError);
  });

  for (final profile in SliverBenchmarkProfile.values) {
    testWidgets('${profile.label} retains complete action coverage', (
      tester,
    ) async {
      final fixture = SliverRenderingFixture(
        present: tester.pumpWidget,
        frame: () => tester.pump(const Duration(milliseconds: 16)),
        profile: profile,
      );
      final result = await fixture.run(12);
      expect(result['observed_frame_updates'], 12);
      expect(result['painted_update_checksum'], 78);
      expect(result['drag_starts'], 2);
      expect(result['reorder_commits'], 2);
      expect(result['edits'], 2);
      expect(find.byType(TextField), findsWidgets);
      expect(result['max_live_cells'], lessThan(100));
      expect(
        fixture.entities.any((entity) => entity.note.startsWith('edited-')),
        isTrue,
      );
      expect(tester.takeException(), isNull);
      await fixture.dispose();
    });
  }

  testWidgets('lifecycle holds closed owner and records all probe families', (
    tester,
  ) async {
    final heap = SliverHeapFixture(
      present: tester.pumpWidget,
      frame: () => tester.pump(const Duration(milliseconds: 16)),
    );
    final initial = heap.readProbes();
    for (final family in SliverHeapFixture.probeFamilies) {
      expect(initial[family], 0);
    }
    final result = await heap.run(1);
    expect(result['workload'], 'custom-slivers');
    expect(result['completed_cycles'], 1);
    expect(result['retained_fixture_roots'], 1);
    expect(result['held_closed_owners'], 1);
    expect(result['held_closed_controllers'], 1);
    expect(result['controller_disposed'], isTrue);
    for (final field in [
      'held_sources',
      'held_data',
      'held_indexes',
      'held_configurations',
      'held_active_drags',
      'held_targets',
    ]) {
      expect(result[field], 0);
    }
    expect(result['live_cells'], 0);
    expect(result['listeners'], 0);
    expect(result['scroll_positions'], 0);
    expect(result['controller_attached'], isFalse);
    expect(result['remaining_operations'], 0);
    final registrations = result['probe_registrations']! as Map<String, int>;
    expect(registrations['entity'], 2);
    for (final family in SliverHeapFixture.probeFamilies.where(
      (family) => family != 'control' && family != 'entity',
    )) {
      expect(registrations[family], greaterThan(0));
    }
    expect(registrations['control'], 0);
    await heap.dispose();
  });

  testWidgets('instrumentation control and callback failure close cleanly', (
    tester,
  ) async {
    final fixture = SliverRenderingFixture(
      present: tester.pumpWidget,
      frame: () => tester.pump(const Duration(milliseconds: 16)),
      observe: false,
    );
    final result = await fixture.run(6);
    expect(result['observed_frame_updates'], 0);
    expect(result['paint_calls'], 0);
    expect(result['reorder_commits'], 1);
    await fixture.dispose();
    final failing = SliverRenderingFixture(
      present: tester.pumpWidget,
      frame: () => tester.pump(const Duration(milliseconds: 16)),
      mark: (_) => throw StateError('marker'),
    );
    Object? failure;
    try {
      await failing.run(1);
    } on Object catch (error) {
      failure = error;
    }
    expect(failure, isA<StateError>());
    expect((await failing.dispose())['live_cells'], 0);
    expect(tester.takeException(), isNull);
  });

  test('heap controls are exactly touched and released independently', () {
    final heap = SliverHeapFixture(present: (_) async {}, frame: () async {});
    expect(() => heap.retainControls(0), throwsRangeError);
    final held = heap.retainControls(8);
    expect(held['retained_control_count'], 8);
    expect(held['retained_control_bytes'], 8 * 65536);
    expect(held['retained_control_checksum'], 65536 * 36);
    expect(heap.readProbes()['control'], 8);
    heap.releaseControls();
    expect(heap.readProbes()['retained_control_count'], 0);
    expect(heap.readProbes()['retained_control_bytes'], 0);
  });

  testWidgets('incremental edits match full re-projection', (tester) async {
    Future<List<Object?>> runWith({required bool incremental}) async {
      final fixture = SliverRenderingFixture(
        present: tester.pumpWidget,
        frame: () => tester.pump(const Duration(milliseconds: 16)),
        incremental: incremental,
      );
      await fixture.run(24);
      final items = _items(fixture.data!);
      await fixture.dispose();
      return items;
    }

    final incremental = await runWith(incremental: true);
    final full = await runWith(incremental: false);
    expect(incremental, orderedEquals(full));
  });

  group('autofill lifecycle', () {
    for (final profile in SliverBenchmarkProfile.values) {
      testWidgets(
        '${profile.label} owns focused editor autofill until unmount',
        (tester) async {
          final fixture = SliverRenderingFixture(
            present: tester.pumpWidget,
            frame: () => tester.pump(const Duration(milliseconds: 16)),
            profile: profile,
          );
          final result = await fixture.run(12);
          expect(result['entity_count'], 100000);
          expect(result['observed_frame_updates'], 12);
          expect(result['painted_update_checksum'], 78);
          expect(result['reorder_commits'], 2);
          expect(result['edits'], 2);
          expect(find.byType(AutofillGroup), findsOneWidget);
          final group = tester.widget<AutofillGroup>(
            find.byType(AutofillGroup),
          );
          expect(group.onDisposeAction, AutofillContextAction.cancel);
          final editors = tester.widgetList<TextField>(find.byType(TextField));
          expect(editors.any((field) => field.focusNode!.hasFocus), isTrue);
          expect(
            editors.any(
              (field) => field.controller!.text.startsWith('edited-'),
            ),
            isTrue,
          );
          switch (profile) {
            case SliverBenchmarkProfile.plainList ||
                SliverBenchmarkProfile.plainListThumb:
              break;
            case SliverBenchmarkProfile.richList ||
                SliverBenchmarkProfile.richListAnimated ||
                SliverBenchmarkProfile.richListThumb ||
                SliverBenchmarkProfile.richListThumbDefault ||
                SliverBenchmarkProfile.richListDefault ||
                SliverBenchmarkProfile.richListProgressive ||
                SliverBenchmarkProfile.richGrid ||
                SliverBenchmarkProfile.richVariable ||
                SliverBenchmarkProfile.richMasonry:
              expect(
                editors.length,
                3 * find.byType(Checkbox).evaluate().length,
              );
          }
          expect(
            tester.testTextInput.log.where(
              (call) => call.method == 'TextInput.setClient',
            ),
            isNotEmpty,
          );
          expect(
            tester.testTextInput.log.where(
              (call) => call.method == 'TextInput.finishAutofillContext',
            ),
            isEmpty,
          );
          final closed = await fixture.dispose();
          expect(closed['live_cells'], 0);
          expect(find.byType(TextField), findsNothing);
          expect(find.byType(AutofillGroup), findsNothing);
          final finished = tester.testTextInput.log
              .where((call) => call.method == 'TextInput.finishAutofillContext')
              .toList();
          expect(finished, hasLength(1));
          expect(finished.single.arguments, isFalse);
          await fixture.dispose();
          expect(
            tester.testTextInput.log.where(
              (call) => call.method == 'TextInput.finishAutofillContext',
            ),
            hasLength(1),
          );
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets(
      'every full lifecycle cycle finalizes its own editing context',
      (tester) async {
        final heap = SliverHeapFixture(
          present: tester.pumpWidget,
          frame: () => tester.pump(const Duration(milliseconds: 16)),
        );
        final result = await heap.run(4);
        expect(result['completed_cycles'], 4);
        expect(result['remaining_operations'], 0);
        expect(result['live_cells'], 0);
        expect(find.byType(TextField), findsNothing);
        final finished = tester.testTextInput.log
            .where((call) => call.method == 'TextInput.finishAutofillContext')
            .toList();
        expect(finished, hasLength(4));
        expect(finished.map((call) => call.arguments), everyElement(isFalse));
        await heap.dispose();
        expect(
          tester.testTextInput.log.where(
            (call) => call.method == 'TextInput.finishAutofillContext',
          ),
          hasLength(4),
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('a borrowed outer autofill scope remains owned by its caller', (
      tester,
    ) async {
      final fixture = SliverRenderingFixture(
        present: (child) => tester.pumpWidget(AutofillGroup(child: child)),
        frame: () => tester.pump(const Duration(milliseconds: 16)),
      );
      await fixture.run(6);
      expect(find.byType(AutofillGroup), findsNWidgets(2));
      await fixture.dispose();
      expect(find.byType(AutofillGroup), findsOneWidget);
      expect(
        tester.testTextInput.log.where(
          (call) => call.method == 'TextInput.finishAutofillContext',
        ),
        isEmpty,
      );
      await tester.pumpWidget(const SizedBox());
      final finished = tester.testTextInput.log
          .where((call) => call.method == 'TextInput.finishAutofillContext')
          .toList();
      expect(finished, hasLength(1));
      expect(finished.single.arguments, isTrue);
      expect(tester.takeException(), isNull);
    });
  });
}
