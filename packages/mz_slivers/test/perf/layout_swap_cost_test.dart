// ignore_for_file: avoid_positional_boolean_parameters, names of the test alone

// Measures the cost of swapping `layout` (list ↔ grid) on a mounted
// MzSliver where the item data is identical across the swap.
//
// With the data/layout split, the parent `MzSliverElement.update`
// checks whether the delegate changed and — for a pure layout swap —
// **skips `performRebuild` entirely**. The renderer's `set sliverLayout`
// just calls `markNeedsLayout`; item widgets stay mounted, their per-item
// State survives the swap, and no Builder / RepaintBoundary /
// IndexedSemantics / AutomaticKeepAlive / `MzReorderableItem` wrappers
// are reconstructed.
//
// The unavoidable cost is per-cell `RenderBox.layout()` under new
// cross-axis constraints, plus mounting the cells the new layout shows
// and the old one did not — Flutter framework behaviour, nothing the
// package can erase. This test counts that work instead of timing it (a
// wall-clock budget failed on a loaded machine while the work stayed the
// same): one frame, one layout pass, each cell laid out at most once, no
// kept cell rebuilt, and only the newly shown cells built and mounted.

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';

import '../support/test_rows.dart';

const double _viewportHeight = 800;
const double _viewportWidth = 400;
const int _cellCount = 300;
const double _cellHeight = 4;

int _cellBuilds = 0;
int _cellLayouts = 0;

class _Cell extends StatelessWidget {
  const _Cell({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    _cellBuilds++;
    return _CountLayouts(
      child: SizedBox(
        height: _cellHeight,
        child: ColoredBox(
          color: const Color(0xFFFFFFFF),
          child: Text(label, textDirection: TextDirection.ltr),
        ),
      ),
    );
  }
}

/// Counts the layouts of a cell.
class _CountLayouts extends SingleChildRenderObjectWidget {
  const _CountLayouts({super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderCount();
}

class _RenderCount extends RenderProxyBox {
  @override
  void performLayout() {
    _cellLayouts++;
    super.performLayout();
  }
}

class _Host extends StatefulWidget {
  const _Host({required this.data});
  final MzSliverChildDelegate data;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  bool _grid = false;

  void setGrid(bool value) => setState(() => _grid = value);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: SizedBox(
          width: _viewportWidth,
          height: _viewportHeight,
          child: CustomScrollView(
            slivers: [
              MzSliver(
                delegate: widget.data,
                layout: _grid
                    ? const MzGridLayout(
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 4,
                          childAspectRatio: 4,
                        ),
                      )
                    : const MzListLayout(),
                addRepaintBoundaries: false,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

void main() {
  testWidgets('layout swap stays in one frame', (tester) async {
    final items = <TestRow>[
      for (var i = 0; i < _cellCount; i++)
        TestRow.item(
          id: 'i$i',
          extent: _cellHeight,
          builder: (_) => _Cell(label: '$i'),
        ),
    ];
    // Stable data instance — passed across both rebuilds. The split API
    // means `dataChanged` returns false on the swap and the rebuild
    // cascade is skipped.
    final data = testRows(items);

    await tester.pumpWidget(_Host(data: data));
    final hostState = tester.state<_HostState>(find.byType(_Host));
    int mounted() => find.byType(_Cell).evaluate().length;

    // Warm: flip both directions once so lazy-init paths (uniform
    // cross-axis array reclaim, grid layout cache, etc.) don't tax the
    // measured swap.
    hostState.setGrid(true);
    await tester.pump();
    hostState.setGrid(false);
    await tester.pump();

    final counters = debugMzSliverCounters = MzSliverCounters();
    addTearDown(() => debugMzSliverCounters = null);

    // Swaps the layout in one pump and checks the work it did.
    Future<void> swap(bool grid) async {
      final before = mounted();
      counters.reset();
      _cellBuilds = 0;
      _cellLayouts = 0;
      final watch = Stopwatch()..start();
      hostState.setGrid(grid);
      await tester.pump();
      watch.stop();
      final after = mounted();
      final shown = after > before ? after - before : 0;
      final hidden = before > after ? before - after : 0;
      final to = grid ? 'list→grid' : 'grid→list';
      expect(counters.layouts, 1, reason: to);
      // A rebuild cascade on a layout-only swap would build (and lay
      // out) every mounted cell again.
      expect(_cellBuilds, shown, reason: to);
      expect(counters.rowsBuilt, shown, reason: to);
      expect(counters.rowsMounted, shown, reason: to);
      expect(counters.rowsUnmounted, hidden, reason: to);
      final firstFrameLayouts = _cellLayouts;
      // Cells off screen whose constraints changed may lay out a few per
      // frame after this one (eight a frame by default), and Flutter's
      // Scrollable schedules one frame for semantics when the scroll
      // extent changes; those frames build and mount nothing.
      final stale = after - firstFrameLayouts;
      final maxFollowUps = (stale / 8).ceil() + 1;
      var followUps = 0;
      while (tester.binding.hasScheduledFrame) {
        await tester.pump();
        followUps++;
        expect(followUps, lessThanOrEqualTo(maxFollowUps), reason: to);
      }
      expect(_cellBuilds, shown, reason: to);
      expect(counters.rowsMounted, shown, reason: to);
      expect(counters.layouts, lessThanOrEqualTo(1 + followUps), reason: to);
      // Each mounted cell lays out at most once in all.
      expect(_cellLayouts, lessThanOrEqualTo(after), reason: to);
      // ignore: avoid_print, the numbers are the result
      print(
        'layout swap $to: ${watch.elapsedMicroseconds / 1000} ms '
        '(timing only, not asserted), cells $before → $after, '
        'cell builds $_cellBuilds, cell layouts $firstFrameLayouts then '
        '${_cellLayouts - firstFrameLayouts} in $followUps more frames, '
        '$counters',
      );
    }

    await swap(true);
    await swap(false);
  });
}
