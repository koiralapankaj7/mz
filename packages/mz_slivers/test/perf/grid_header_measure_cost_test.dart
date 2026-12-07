// A grouped grid whose headers measure at two heights costs, per scroll
// frame, about what it costs with one: a header measured at another extent
// than its estimate is one point update of the places (its rows and runs
// before are counted, not stored), as in a list, not a layout of every
// section. 1M rows, a level-0 header every 1,000 rows and a level-1 every
// 50; best of 3 medians (debug VM).
@Tags(['perf'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';

MzSliverItemKind _kind(int i) => i % 1000 == 0
    ? const MzSliverItemKind.header(level: 0)
    : i % 50 == 0
    ? const MzSliverItemKind.header(level: 1)
    : MzSliverItemKind.item;

Future<double> _scroll(
  WidgetTester tester, {
  required bool grid,
  required bool varied,
}) async {
  final c = ScrollController();
  await tester.pumpWidget(
    MaterialApp(
      home: CustomScrollView(
        controller: c,
        slivers: [
          MzSliver.builder(
            itemCount: 1000000,
            // Items declare 40; headers measure (a declared extent is used).
            itemExtentBuilder: (i) => _kind(i).isItem ? 40 : null,
            itemKindBuilder: _kind,
            layout: grid
                ? const MzGridLayout(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 4,
                      mainAxisExtent: 40,
                    ),
                  )
                : const MzListLayout(),
            itemBuilder: (_, i) => SizedBox(
              height: _kind(i).isItem
                  ? 40
                  : (varied && _kind(i).level == 0 ? 64 : 40),
              child: const ColoredBox(color: Color(0xFF00FF00)),
            ),
          ),
        ],
      ),
    ),
  );
  c.jumpTo(grid ? 2000000 : 8000000);
  await tester.pump();
  final watch = Stopwatch();
  final frames = <int>[];
  for (var k = 0; k < 60; k++) {
    // 590 px a frame: a new level-0 header about every 17 frames in the
    // grid (1000 rows = 250 grid rows = 10,000 px).
    c.jumpTo(c.offset + 590);
    watch
      ..reset()
      ..start();
    await tester.pump();
    frames.add(watch.elapsedMicroseconds);
  }
  frames.sort();
  // The median frame: most frames meet no new level-0 header... but every
  // frame meets new level-1 headers (one per 50 rows = 12.5 grid rows).
  final ms = frames[frames.length ~/ 2] / 1000;
  await tester.pumpWidget(const SizedBox());
  c.dispose();
  return ms;
}

void main() {
  testWidgets('grouped grid scroll frames cost the same with headers of two '
      'heights as with one', (tester) async {
    // Warm up.
    await _scroll(tester, grid: true, varied: false);
    var gridSame = double.infinity;
    var gridVaried = double.infinity;
    for (var k = 0; k < 3; k++) {
      final same = await _scroll(tester, grid: true, varied: false);
      final varied = await _scroll(tester, grid: true, varied: true);
      if (same < gridSame) gridSame = same;
      if (varied < gridVaried) gridVaried = varied;
    }
    final listSame = await _scroll(tester, grid: false, varied: false);
    final listVaried = await _scroll(tester, grid: false, varied: true);
    // ignore: avoid_print
    print(
      'median ms/frame (debug VM): grid same $gridSame, grid varied '
      '$gridVaried; list same $listSame, list varied $listVaried',
    );
    expect(gridVaried, lessThan(gridSame * 1.1));
  });
}
