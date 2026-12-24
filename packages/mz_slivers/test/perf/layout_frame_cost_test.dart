// Diagnostic: frame costs that used to grow with the item count. Timings are
// printed, not asserted; render/render_mz_sliver_frame_cost_test.dart pins the
// work with counters.
//
// * scrolling into rows not measured yet (each measured row moves the rows
//   after it),
// * a cross-axis extent change (a window resize) of a list,
// * the active pin chain under thousands of nested headers.

@Tags(['perf'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';

import '../support/test_host.dart';
import '../support/test_rows.dart';

Widget _host(Widget sliver, ScrollController controller, {double? width}) =>
    testHost(
      [sliver],
      width: width ?? 400,
      height: 600,
      controller: controller,
    );

Future<double> _timePump(WidgetTester tester, [Widget? widget]) async {
  final sw = Stopwatch()..start();
  if (widget != null) {
    await tester.pumpWidget(widget);
  } else {
    await tester.pump();
  }
  return sw.elapsedMicroseconds / 1000;
}

String _ms(double total, int frames) =>
    '${(total / frames).toStringAsFixed(3)}ms';

void main() {
  for (final n in [1000000, 2000000]) {
    testWidgets('scroll into unmeasured rows, n=$n', (tester) async {
      final data = testIndexed(
        itemCount: n,
        idAt: (i) => 'r$i',
        itemBuilder: (_, i) =>
            SizedBox(height: 40.0 + (i % 3) * 8, child: Text('r$i')),
      );
      final fixed = testIndexed(
        itemCount: n,
        idAt: (i) => 'r$i',
        extentAt: (_) => 48,
        itemBuilder: (_, i) => SizedBox(height: 48, child: Text('r$i')),
      );
      for (final (label, rows) in [('measured', data), ('fixed', fixed)]) {
        final controller = ScrollController();
        await tester.pumpWidget(_host(MzSliver(delegate: rows), controller));
        for (var i = 0; i < 10; i++) {
          controller.jumpTo(controller.offset + 37);
          await tester.pump();
        }
        var total = 0.0;
        for (var i = 0; i < 60; i++) {
          controller.jumpTo(controller.offset + 37);
          total += await _timePump(tester);
        }
        // ignore: avoid_print, the numbers are the result
        print('unmeasured scroll n=$n $label: ${_ms(total, 60)} per frame');
        await tester.pumpWidget(const SizedBox());
        controller.dispose();
      }
    });
  }

  testWidgets('cross-axis extent change, n=1000000', (tester) async {
    final rows = testIndexed(
      itemCount: 1000000,
      idAt: (i) => 'r$i',
      extentAt: (_) => 40,
      itemBuilder: (_, i) => Text('r$i'),
    );
    final controller = ScrollController();
    addTearDown(controller.dispose);
    Widget host(double width) =>
        _host(MzSliver(delegate: rows), controller, width: width);
    await tester.pumpWidget(host(400));
    var total = 0.0;
    for (var i = 0; i < 30; i++) {
      total += await _timePump(tester, host(i.isEven ? 380 : 400));
    }
    // ignore: avoid_print, the numbers are the result
    print('width change n=1000000 itemExtent: ${_ms(total, 30)} per frame');
  });

  testWidgets('active pin chain, 20000 subgroups', (tester) async {
    const count = 20000;
    final rows = testIndexed(
      itemCount: 1 + count * 3,
      idAt: (i) => 's$i',
      kindAt: (i) =>
          i == 0 || (i - 1) % 3 == 0 ? TestRowKind.header : TestRowKind.item,
      sectionIdAt: (i) {
        if (i == 0) return null;
        if ((i - 1) % 3 == 0) return 's0';
        return 's${i - (i - 1) % 3}';
      },
      extentAt: (_) => 40,
      itemBuilder: (_, i) => SizedBox(height: 40, child: Text('s$i')),
    );
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_host(MzSliver(delegate: rows), controller));
    controller.jumpTo(1800000);
    await tester.pump();
    var total = 0.0;
    for (var i = 0; i < 60; i++) {
      controller.jumpTo(controller.offset + 37);
      total += await _timePump(tester);
    }
    // ignore: avoid_print, the numbers are the result
    print('pin chain 20000 subgroups deep: ${_ms(total, 60)} per frame');
  });
}
