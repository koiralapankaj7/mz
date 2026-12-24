// A callback that tells a row's kind or extent and fails: the error is
// reported, once a pass however many rows it fails for, and costs the list that
// row's answer, so the list goes on, and it is right again with the first data
// whose callbacks answer.
@TestOn('vm')
library;

import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_slivers/mz_slivers.dart';

import '../support/fuzz_seeds.dart';
import '../support/test_host.dart';

typedef _Rows = ({
  int count,
  double? Function(int) extent,
  MzSliverItemKind Function(int) kind,
});

Widget _list(_Rows rows, int version, {ScrollController? controller}) =>
    testHost(controller: controller, width: 300, height: 300, [
      MzSliver.builder(
        itemCount: rows.count,
        dataVersion: version,
        itemExtentBuilder: rows.extent,
        itemKindBuilder: rows.kind,
        itemBuilder: (_, i) => SizedBox(height: 25, child: Text('$i')),
      ),
    ]);

/// The rows on screen with their tops, in order.
Map<String, double> _shown(WidgetTester t) => {
  for (final e in find.byType(Text).evaluate())
    (e.widget as Text).data!: t.getTopLeft(find.byWidget(e.widget)).dy,
};

Never _fails() => throw StateError('no answer');

void main() {
  final wrong = <String, double Function()>{
    'throws': _fails,
    'gives NaN': () => double.nan,
    'gives a negative extent': () => -1,
    'gives an infinite extent': () => double.infinity,
  };
  for (final MapEntry(key: name, value: answer) in wrong.entries) {
    testWidgets('an extent callback that $name costs its row the extent', (
      t,
    ) async {
      var failing = true;
      final _Rows rows = (
        count: 100,
        extent: (i) => failing && i == 1 ? answer() : 40,
        kind: (_) => MzSliverItemKind.item,
      );
      await t.pumpWidget(_list(rows, 0));
      expect(t.takeException(), isNotNull);
      // The row measures itself.
      expect(_shown(t), containsPair('2', 65));

      failing = false;
      await t.pumpWidget(_list(rows, 0));
      expect(t.takeException(), isNull);
      expect(_shown(t), containsPair('2', 80));

      failing = true;
      await t.pumpWidget(_list(rows, 1));
      expect(t.takeException(), isNotNull);
      expect(_shown(t), containsPair('2', 65));
    });
  }

  testWidgets('a kind callback that throws makes its row an item', (t) async {
    var failing = true;
    final _Rows rows = (
      count: 100,
      extent: (_) => 40,
      kind: (i) => switch (i) {
        0 when failing => _fails(),
        0 => const MzSliverItemKind.header(level: 0),
        _ => MzSliverItemKind.item,
      },
    );
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await t.pumpWidget(_list(rows, 0, controller: controller));
    expect(t.takeException(), isNotNull);
    controller.jumpTo(400);
    await t.pump();
    expect(_shown(t), isNot(contains('0')));

    failing = false;
    await t.pumpWidget(_list(rows, 1, controller: controller));
    expect(t.takeException(), isNull);
    expect(_shown(t), containsPair('0', 0));
  });

  testWidgets('callbacks that fail for every row are reported once a pass', (
    t,
  ) async {
    final errors = <String>[];
    final report = FlutterError.onError;
    FlutterError.onError = (details) => errors.add('${details.context}');
    final controller = ScrollController();
    addTearDown(controller.dispose);
    _Rows rows() =>
        (count: 2000, extent: (_) => _fails(), kind: (_) => _fails());
    const all = [
      'reading the kind of 2000 rows, the first at index 0',
      'reading the extent of 2000 rows, the first at index 0',
    ];
    try {
      await t.pumpWidget(_list(rows(), 0, controller: controller));
      expect(errors, all);
      errors.clear();
      await t.pumpWidget(_list(rows(), 1, controller: controller));
      expect(errors, all);
      errors.clear();
      // Data of the same version: the rows on screen are asked again, and those
      // a scroll brings in as they come.
      await t.pumpWidget(_list(rows(), 1, controller: controller));
      expect(errors, [
        startsWith('reading the kind of '),
        startsWith('reading the extent of '),
      ]);
      errors.clear();
      controller.jumpTo(4000);
      await t.pump();
      expect(errors, [startsWith('reading the extent of ')]);
    } finally {
      FlutterError.onError = report;
    }
  });

  testWidgets('lists whose callbacks fail at random end as new ones', (
    t,
  ) async {
    final errors = <FlutterErrorDetails>[];
    final report = FlutterError.onError;
    FlutterError.onError = errors.add;
    try {
      for (final seed in fuzzSeeds(20)) {
        final random = Random(seed);
        final controller = ScrollController();
        var failing = const <int>{};
        late _Rows rows;
        void change() {
          final count = 30 + random.nextInt(60);
          final extents = [for (var i = 0; i < count; i++) 10.0 + i * 7 % 50];
          final group = 3 + random.nextInt(9);
          rows = (
            count: count,
            extent: (i) => failing.contains(i)
                ? (i.isEven ? _fails() : double.nan)
                : extents[i],
            kind: (i) => failing.contains(i) && i % 3 == 0
                ? _fails()
                : i % group == 0
                ? const MzSliverItemKind.header(level: 0)
                : MzSliverItemKind.item,
          );
        }

        change();
        for (var step = 0; step < 6; step++) {
          final healed = step.isOdd;
          if (random.nextBool()) change();
          failing = {
            if (!healed)
              for (var k = 0; k < 8; k++) random.nextInt(rows.count),
          };
          await t.pumpWidget(_list(rows, step, controller: controller));
          expect(_shown(t), isNotEmpty, reason: 'seed $seed step $step');
          controller.jumpTo(
            random.nextDouble() * controller.position.maxScrollExtent,
          );
          await t.pump();
          expect(
            errors.map((error) => error.library),
            healed ? isEmpty : everyElement('mz_slivers'),
            reason: 'seed $seed step $step',
          );
          errors.clear();
        }
        final shown = _shown(t);
        final fresh = ScrollController(initialScrollOffset: controller.offset);
        await t.pumpWidget(const SizedBox());
        await t.pumpWidget(_list(rows, 0, controller: fresh));
        expect(shown, _shown(t), reason: 'seed $seed');
        await t.pumpWidget(const SizedBox());
        controller.dispose();
        fresh.dispose();
      }
    } finally {
      FlutterError.onError = report;
    }
  });
}
