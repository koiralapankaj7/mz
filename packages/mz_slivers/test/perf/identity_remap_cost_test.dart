// Bench E1 of the identity spec: the cost of one data change after every one
// of 100k self-sized rows was measured.
//
// The rows come back reversed (a sort), with and without a key lookup
// (`findChildIndexCallback`).
//
// Timings are printed, not asserted (perf tag).

@Tags(['perf'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';

import '../support/test_host.dart';

const _n = 100000;

double _heightOf(int id) => 20 + (id % 5).toDouble();

MzSliverChildDelegate _data(
  List<int> order, {
  required bool lookup,
  Object? version,
}) {
  Map<String, int>? positions;
  return MzSliverChildBuilderDelegate(
    childCount: order.length,
    findChildIndexCallback: lookup
        ? (key) => (positions ??= {
            for (var i = 0; i < order.length; i++) 'row-${order[i]}': i,
          })[(key as ValueKey<String>).value]
        : null,
    dataVersion: version,
    builder: (_, i) => SizedBox(
      key: ValueKey<String>('row-${order[i]}'),
      height: _heightOf(order[i]),
    ),
  );
}

Widget _host(MzSliverChildDelegate data, ScrollController controller) =>
    testHost([MzSliver(delegate: data)], controller: controller);

/// Pumps [data], then scrolls end to end so every row is measured.
Future<ScrollController> _measureAll(
  WidgetTester tester,
  MzSliverChildDelegate data,
) async {
  tester.view
    ..physicalSize = const Size(400, 20000)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final controller = ScrollController();
  addTearDown(controller.dispose);
  await tester.pumpWidget(_host(data, controller));
  while (controller.offset < controller.position.maxScrollExtent) {
    controller.jumpTo(
      (controller.offset + 18000).clamp(0, controller.position.maxScrollExtent),
    );
    await tester.pump();
  }
  controller.jumpTo(controller.position.maxScrollExtent / 2);
  await tester.pump();
  return controller;
}

Future<double> _timed(Future<void> Function() body) async {
  final watch = Stopwatch()..start();
  await body();
  return watch.elapsedMicroseconds / 1000;
}

String _summary(List<double> samples) {
  final sorted = [...samples]..sort();
  return 'median ${sorted[sorted.length ~/ 2].toStringAsFixed(2)} ms, '
      'samples ${samples.map((s) => s.toStringAsFixed(1)).join(' / ')}';
}

void main() {
  final forward = List<int>.generate(_n, (i) => i);
  final reversed = forward.reversed.toList(growable: false);

  for (final lookup in [true, false]) {
    testWidgets('reset after 100k measured rows, lookup: $lookup', (
      tester,
    ) async {
      final controller = await _measureAll(
        tester,
        _data(forward, lookup: lookup, version: 0),
      );
      final samples = <double>[];
      for (var flip = 1; flip <= 5; flip++) {
        final order = flip.isOdd ? reversed : forward;
        samples.add(
          await _timed(
            () => tester.pumpWidget(
              _host(_data(order, lookup: lookup, version: flip), controller),
            ),
          ),
        );
      }
      debugPrint(
        'E1 reset lookup=$lookup n=$_n: ${_summary(samples)} '
        '(extent ${controller.position.maxScrollExtent.toStringAsFixed(0)})',
      );
    });
  }
}
