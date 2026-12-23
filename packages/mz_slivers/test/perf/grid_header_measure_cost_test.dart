// A grouped grid whose headers measure at two heights does the same work per
// scroll frame as one whose headers all measure alike: a header measured at
// another extent than its estimate is one point update of the places (its
// rows and runs before are counted, not stored), not a layout of every
// section. 1M rows, a level-0 header every 1,000 rows and a level-1 every 50.
@Tags(['perf'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';

MzSliverItemKind _kind(int i) => i % 1000 == 0
    ? const MzSliverItemKind.header(level: 0)
    : i % 50 == 0
    ? const MzSliverItemKind.header(level: 1)
    : MzSliverItemKind.item;

/// What the scroll frames cost, and the level-0 headers they met.
typedef _Work = ({
  int fullLayouts,
  int itemsLaidOut,
  int offsetsShifted,
  int itemsRead,
  int rowsBuilt,
  int layouts,
  int topHeaders,
});

const _frames = 60;

Future<_Work> _scroll(
  WidgetTester tester, {
  required bool grid,
  required bool varied,
}) async {
  final c = ScrollController();
  final topHeaders = <int>{};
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
            itemBuilder: (_, i) {
              final isTopHeader = !_kind(i).isItem && _kind(i).level == 0;
              if (isTopHeader) topHeaders.add(i);
              return SizedBox(
                height: varied && isTopHeader ? 64 : 40,
                child: const ColoredBox(color: Color(0xFF00FF00)),
              );
            },
          ),
        ],
      ),
    ),
  );
  c.jumpTo(grid ? 2000000 : 8000000);
  await tester.pump();
  final render = tester.renderObject<RenderMzSliver>(find.byType(MzSliver));
  final fullLayouts = render.debugFullLayouts;
  final itemsLaidOut = render.debugItemsLaidOut;
  final offsetsShifted = render.debugOffsetsShifted;
  final counters = debugMzSliverCounters = MzSliverCounters();
  topHeaders.clear();
  for (var k = 0; k < _frames; k++) {
    // The same rows a frame in both, four to a line in the grid: a new
    // level-0 header about every 17 frames.
    c.jumpTo(c.offset + (grid ? 590 : 2360));
    await tester.pump();
  }
  debugMzSliverCounters = null;
  final work = (
    fullLayouts: render.debugFullLayouts - fullLayouts,
    itemsLaidOut: render.debugItemsLaidOut - itemsLaidOut,
    offsetsShifted: render.debugOffsetsShifted - offsetsShifted,
    itemsRead: counters.indexItemsRead,
    rowsBuilt: counters.rowsBuilt,
    layouts: counters.layouts,
    topHeaders: topHeaders.length,
  );
  await tester.pumpWidget(const SizedBox());
  c.dispose();
  return work;
}

void main() {
  for (final grid in [true, false]) {
    testWidgets('${grid ? 'grouped grid' : 'grouped list'} scroll frames do '
        'the same work with headers of two heights as with one', (
      tester,
    ) async {
      for (final varied in [false, true]) {
        final work = await _scroll(tester, grid: grid, varied: varied);
        final reason = 'headers of two heights: $varied, $work';
        expect(work.topHeaders, greaterThan(1), reason: reason);
        // No section is laid out again and no row is read again.
        expect(work.fullLayouts, 0, reason: reason);
        expect(work.itemsLaidOut, 0, reason: reason);
        expect(work.itemsRead, 0, reason: reason);
        // A measurement moves rows on screen only. One above the view corrects
        // the scroll offset, which repeats the layout of that frame once.
        expect(work.offsetsShifted, lessThan(work.rowsBuilt), reason: reason);
        expect(work.layouts, lessThanOrEqualTo(2 * _frames), reason: reason);
      }
    });
  }
}
