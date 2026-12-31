// Diagnostic: the costs of the hot paths, per frame or per data change.
// Timings are printed, not asserted;
// render/render_mz_sliver_frame_cost_test.dart pins the work with counters.
//
// * how each phase scales with the item count (1k to 100k rows): per-frame
//   work must stay flat as the list grows, and data-change work may grow
//   with n but must stay cheap;
// * a pure scroll frame against Flutter's ListView.builder (1000 rows);
// * the per-frame costs the review found growing with the item count or the
//   kept-alive count, at 100k rows: masonry scrolling into rows not
//   measured yet (M2), a grid width change as a browser window resize (M3),
//   scrolling past thousands of kept-alive rows (M4), and pointer moves of
//   a drag over a grid (the drop hit test).

@Tags(['perf'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/layout/item_extents.dart';

import '../support/layout_harness.dart';
import '../support/test_host.dart';
import '../support/test_pinned_section_list_view.dart';
import '../support/test_rows.dart';

const int _n = 100000;

Widget _host(Widget sliver, ScrollController controller, {double? width}) =>
    MaterialApp(
      home: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: width ?? 400,
          height: 600,
          child: CustomScrollView(controller: controller, slivers: [sliver]),
        ),
      ),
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

void _report(String what, double total, int frames) {
  // ignore: avoid_print, the numbers are the result
  print('$what: ${(total / frames).toStringAsFixed(3)}ms per frame');
}

/// A row that keeps itself alive, as a form field with focus or text does.
class _KeptRow extends StatefulWidget {
  const _KeptRow({required this.index});
  final int index;

  @override
  State<_KeptRow> createState() => _KeptRowState();
}

class _KeptRowState extends State<_KeptRow> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return SizedBox(height: 40, child: Text('r${widget.index}'));
  }
}

// ---- Scaling with the item count -----------------------------------------

const _sizes = [1000, 10000, 100000];

MzSliverChildDelegate _scalingData(
  int n, {
  required bool declared,
  required bool sections,
  Object? version,
}) => testIndexed(
  itemCount: n,
  idAt: (i) => 'row-$i',
  kindAt: sections
      ? (i) => i % 50 == 0 ? TestRowKind.header : TestRowKind.item
      : null,
  sectionIdAt: sections
      ? (i) => i % 50 == 0 ? null : 'row-${i - i % 50}'
      : null,
  extentAt: declared ? (i) => 40 : null,
  dataVersion: version,
  itemBuilder: (_, i) =>
      SizedBox(height: 40 + (i % 3) * 4.0, child: Text('$i')),
);

Future<void> _scaling(
  WidgetTester tester, {
  required bool declared,
  required bool sections,
}) async {
  final label =
      '${declared ? 'declared' : 'measured'}'
      '${sections ? '+sections' : ''}';
  for (final n in _sizes) {
    final controller = ScrollController();
    Widget host(Object? version) => testHost([
      MzSliver(
        delegate: _scalingData(
          n,
          declared: declared,
          sections: sections,
          version: version,
        ),
      ),
    ], controller: controller);
    final first = await _timePump(tester, host(null));
    // Same structure, new instance, no precompiled index.
    await tester.pumpWidget(host(1));
    final rebuild = await _timePump(tester, host(2));

    // Scroll deep, then measure 60 small steps (new rows each frame).
    controller.jumpTo(controller.position.maxScrollExtent / 2);
    await tester.pump();
    for (var i = 0; i < 20; i++) {
      controller.jumpTo(controller.offset + 37);
      await tester.pump();
    }
    var total = 0.0;
    var worst = 0.0;
    for (var i = 0; i < 60; i++) {
      controller.jumpTo(controller.offset + 37);
      final t = await _timePump(tester);
      total += t;
      if (t > worst) worst = t;
    }
    // ignore: avoid_print, the numbers are the result
    print(
      '$label n=$n first=${first.toStringAsFixed(2)}ms '
      'newData=${rebuild.toStringAsFixed(2)}ms '
      'scroll avg=${(total / 60).toStringAsFixed(3)}ms '
      'worst=${worst.toStringAsFixed(3)}ms',
    );
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  }
}

// ---- Pure scroll frame against ListView.builder ---------------------------

const int _scrollCells = 1000;
const double _cellHeight = 48;

class _MinimalCell extends StatelessWidget {
  const _MinimalCell({required this.label, super.key});
  final String label;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: _cellHeight,
    child: Text(label, textDirection: TextDirection.ltr),
  );
}

/// Reports the cost per frame of a 1000 px scroll in 50 frames, after a
/// short warm-up scroll.
Future<void> _scrollFrames(
  WidgetTester tester,
  String what,
  ScrollController controller,
) async {
  Future<double> scroll(double distance, int frames) async {
    var total = 0.0;
    for (var i = 0; i < frames; i++) {
      controller.jumpTo(controller.position.pixels + distance / frames);
      total += await _timePump(tester);
    }
    return total;
  }

  await tester.pump();
  await scroll(200, 5);
  _report('$what, $_scrollCells cells, 1000 px', await scroll(1000, 50), 50);
}

Widget _scrollHost(Widget child) => MaterialApp(
  debugShowCheckedModeBanner: false,
  home: Scaffold(body: SizedBox(width: 400, height: 600, child: child)),
);

void main() {
  for (final declared in [true, false]) {
    for (final sections in [false, true]) {
      testWidgets('scaling ${declared ? 'declared' : 'measured'}'
          '${sections ? ' sections' : ''}', (tester) async {
        await _scaling(tester, declared: declared, sections: sections);
      });
    }
  }

  for (final light in [false, true]) {
    testWidgets('mz: pure scroll frame cost (${light ? 'light' : 'default'} '
        'flags)', (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _scrollHost(
          MzPinnedSectionListView(
            items: [
              for (var i = 0; i < _scrollCells; i++)
                TestRow.item(
                  id: 'i$i',
                  extent: _cellHeight,
                  builder: (_) => _MinimalCell(label: '$i'),
                ),
            ],
            controller: controller,
            addRepaintBoundaries: !light,
            addAutomaticKeepAlives: !light,
          ),
        ),
      );
      await _scrollFrames(
        tester,
        'mz scroll, ${light ? 'light' : 'default'} flags',
        controller,
      );
    });
  }

  testWidgets('flutter: pure scroll frame cost (ListView.builder)', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _scrollHost(
        ListView.builder(
          controller: controller,
          itemExtent: _cellHeight,
          itemCount: _scrollCells,
          itemBuilder: (_, i) =>
              _MinimalCell(key: ValueKey('i$i'), label: '$i'),
        ),
      ),
    );
    await _scrollFrames(
      tester,
      'flutter scroll (ListView.builder)',
      controller,
    );
  });

  // The renderer's measuring frame without the widgets: measured extents
  // of three rows applied, then the view's range searched.
  test('masonry measuring frame (layout only), n=$_n', () {
    const layout = MzMasonryLayout(
      gridDelegate: MzMasonryGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
      ),
    );
    final items = FakeItems(defaultExtent: 80);
    final constraints = sliverConstraints();
    final sink = MzItemExtents();
    sink.totalExtent = layout.computeLayout(
      constraints: constraints,
      textDirection: TextDirection.ltr,
      itemCount: _n,
      items: items,
      sink: sink,
    );
    var first = 30;
    var total = 0.0;
    const frames = 200;
    for (var frame = 0; frame < frames; frame++) {
      final sw = Stopwatch()..start();
      final scrollOffset = sink.offsetAt(first) - 300;
      layout.applyExtentChanges(
        extents: {for (var i = first; i < first + 3; i++) i: 60.0 + i % 5 * 13},
        constraints: constraints,
        textDirection: TextDirection.ltr,
        itemCount: _n,
        items: items,
        sink: sink,
      );
      sink
        ..invalidateRangeBounds(first)
        ..firstIntersecting(scrollOffset, _n, monotonic: false)
        ..lastIntersecting(scrollOffset + 1450, _n);
      total += sw.elapsedMicroseconds / 1000;
      first += 3;
    }
    _report('masonry measuring frame, layout only, n=$_n', total, frames);
  });

  testWidgets('masonry: scroll into unmeasured rows, n=$_n', (tester) async {
    final rows = testIndexed(
      itemCount: _n,
      idAt: (i) => 'r$i',
      itemBuilder: (_, i) =>
          SizedBox(height: 60.0 + (i * 37 % 5) * 13, child: Text('r$i')),
    );
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(
        MzSliver(
          delegate: rows,
          layout: const MzMasonryLayout(
            gridDelegate: MzMasonryGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
            ),
          ),
        ),
        controller,
      ),
    );
    for (var i = 0; i < 10; i++) {
      controller.jumpTo(controller.offset + 97);
      await tester.pump();
    }
    var total = 0.0;
    for (var i = 0; i < 60; i++) {
      controller.jumpTo(controller.offset + 97);
      total += await _timePump(tester);
    }
    _report('masonry unmeasured scroll n=$_n', total, 60);
  });

  for (final sections in [false, true]) {
    testWidgets('grid width change, n=$_n, sections: $sections', (
      tester,
    ) async {
      final rows = testIndexed(
        itemCount: _n,
        idAt: (i) => 'r$i',
        kindAt: sections
            ? (i) => i % 101 == 0 ? TestRowKind.header : TestRowKind.item
            : null,
        sectionIdAt: sections
            ? (i) => i % 101 == 0 ? null : 'r${i - i % 101}'
            : null,
        itemBuilder: (_, i) => Text('r$i'),
      );
      final controller = ScrollController();
      addTearDown(controller.dispose);
      Widget host(double width) => _host(
        MzSliver(
          delegate: rows,
          layout: const MzGridLayout(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 4,
            ),
          ),
        ),
        controller,
        width: width,
      );
      await tester.pumpWidget(host(400));
      controller.jumpTo(20000);
      await tester.pump();
      for (var i = 0; i < 4; i++) {
        await tester.pumpWidget(host(400.0 - i));
      }
      var total = 0.0;
      for (var i = 0; i < 30; i++) {
        total += await _timePump(tester, host(i.isEven ? 380 : 400));
      }
      _report('grid width change n=$_n sections=$sections', total, 30);
    });
  }

  testWidgets('grid scroll, n=$_n, sections', (tester) async {
    final rows = testIndexed(
      itemCount: _n,
      idAt: (i) => 'r$i',
      kindAt: (i) => i % 101 == 0 ? TestRowKind.header : TestRowKind.item,
      sectionIdAt: (i) => i % 101 == 0 ? null : 'r${i - i % 101}',
      itemBuilder: (_, i) => Text('r$i'),
    );
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(
        MzSliver(
          delegate: rows,
          layout: const MzGridLayout(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 4,
            ),
          ),
        ),
        controller,
      ),
    );
    controller.jumpTo(200000);
    await tester.pump();
    var total = 0.0;
    for (var i = 0; i < 60; i++) {
      controller.jumpTo(controller.offset + 37);
      total += await _timePump(tester);
    }
    _report('grid scroll n=$_n sections', total, 60);
  });

  testWidgets('scroll past 3000 kept-alive rows, n=$_n', (tester) async {
    final rows = testIndexed(
      itemCount: _n,
      idAt: (i) => 'r$i',
      extentAt: (_) => 40,
      itemBuilder: (_, i) => _KeptRow(index: i),
    );
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_host(MzSliver(delegate: rows), controller));
    // Every row scrolled past stays alive.
    for (var i = 0; i < 200; i++) {
      controller.jumpTo(controller.offset + 600);
      await tester.pump();
    }
    var total = 0.0;
    for (var i = 0; i < 60; i++) {
      controller.jumpTo(controller.offset + (i.isEven ? 37 : -37));
      total += await _timePump(tester);
    }
    _report('scroll with ~3000 kept alive n=$_n', total, 60);
  });

  testWidgets('drag pointer moves over a grid, n=$_n', (tester) async {
    final rows = testIndexed(
      itemCount: _n,
      idAt: (i) => 'r$i',
      itemBuilder: (_, i) =>
          ColoredBox(color: const Color(0xFF888888), child: Text('r$i')),
    );
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(
        MzSliver(
          delegate: rows,
          layout: const MzGridLayout(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 8,
            ),
          ),
          reorder: MzReorderConfig(onReorder: (_) {}),
        ),
        controller,
      ),
    );
    final source = tester.getCenter(find.byKey(const ValueKey('r9')));
    final gesture = await tester.startGesture(source);
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.moveBy(const Offset(4, 4));
    await tester.pump(const Duration(milliseconds: 16));
    var total = 0.0;
    for (var i = 0; i < 120; i++) {
      final sw = Stopwatch()..start();
      await gesture.moveBy(Offset(i.isEven ? 3 : -3, i % 4 < 2 ? 2 : -2));
      await tester.pump(const Duration(milliseconds: 16));
      total += sw.elapsedMicroseconds / 1000;
    }
    _report('grid drag pointer move n=$_n', total, 120);
    await gesture.up();
    await tester.pumpAndSettle();
  });
}
