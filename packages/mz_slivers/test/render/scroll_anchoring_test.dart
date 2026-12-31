import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';

import '../support/test_rows.dart';

void main() {
  for (final (name, layout) in [
    ('list', const MzListLayout()),
    ('masonry', MzMasonryLayout.count(crossAxisCount: 3)),
  ]) {
    testWidgets('a $name whose rows measure ever shorter near its end lands '
        'there in a few passes', (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      var scale = 1.0;
      Widget app() => Directionality(
        textDirection: TextDirection.ltr,
        child: CustomScrollView(
          controller: controller,
          slivers: [
            MzSliver.builder(
              itemCount: 400,
              layout: layout,
              itemKindBuilder: (i) => i % 20 == 0
                  ? const MzSliverItemKind.header(level: 0)
                  : MzSliverItemKind.item,
              itemBuilder: (_, i) => SizedBox(
                key: ValueKey(i),
                height: (i < 60 ? 200.0 : 10.0 + i * 37 % 40) * scale,
              ),
            ),
          ],
        ),
      );
      await tester.pumpWidget(app());
      final render = tester.renderObject<RenderMzSliver>(find.byType(MzSliver));
      Future<void> toEnd() async {
        controller.jumpTo(controller.position.maxScrollExtent);
        await tester.pump();
        expect(controller.offset, controller.position.maxScrollExtent);
      }

      controller.jumpTo(1500);
      await tester.pump();
      await toEnd();
      for (scale in [0.5, 0.3]) {
        await tester.pumpWidget(app());
        await toEnd();
      }
      expect(tester.takeException(), isNull);
      // The viewport gives up after ten.
      expect(render.debugMostCorrections, lessThan(5));
    });
  }

  group('scroll anchoring', _scrollAnchoringTests);
  group('section toggle anchoring', _sectionToggleAnchoringTests);
  group('anchor stability', _anchorStabilityTests);
  group('parked anchor fallback', _parkedAnchorTests);
}

void _parkedAnchorTests() {
  testWidgets('parked anchor box resolves to -1 without crashing', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    var ids = [for (var i = 0; i < 60; i++) 'k$i'];
    var version = 0;
    Widget build() => MaterialApp(
      home: CustomScrollView(
        controller: controller,
        slivers: [
          MzSliver(
            scrollAnchoring: true,
            pacing: const MzMountPacing(
              chunkedMountBudget: 60,
              progressiveMounting: true,
            ),
            delegate: testIndexed(
              itemCount: ids.length,
              idAt: (i) => ids[i],
              extentAt: (_) => 40,
              dataVersion: version,
              itemBuilder: (_, i) => SizedBox(height: 40, child: Text(ids[i])),
            ),
          ),
        ],
      ),
    );
    await tester.pumpWidget(build());
    await tester.pump();
    controller.jumpTo(400);
    await tester.pump();
    await tester.pump();
    // Replace all visible ids with new ids while pacing parks old rows
    // (staying attached with negative itemIndex -> _indexOfBox hits -1).
    ids = [for (var i = 0; i < 60; i++) 'n$i'];
    version++;
    await tester.pumpWidget(build());
    await tester.pump();
    expect(controller.offset, greaterThanOrEqualTo(0));
  });
}

// ---- scroll anchoring ----

class _Feed {
  _Feed({this.anchoring = true});

  final bool anchoring;
  final controller = ScrollController();
  List<String> ids = [for (var i = 0; i < 100; i++) 'i$i'];
  int version = 0;

  MzSliverChildDelegate _data() => testIndexed(
    itemCount: ids.length,
    idAt: (i) => ids[i],
    extentAt: (_) => 40,
    itemBuilder: (_, i) => SizedBox(height: 40, child: Text(ids[i])),
    dataVersion: version,
  );

  Widget build() {
    return MaterialApp(
      home: CustomScrollView(
        controller: controller,
        slivers: [MzSliver(delegate: _data(), scrollAnchoring: anchoring)],
      ),
    );
  }

  void insert(int at, List<String> added) {
    ids = [...ids.sublist(0, at), ...added, ...ids.sublist(at)];
    version++;
  }

  void remove(int start, int count) {
    ids = [...ids.sublist(0, start), ...ids.sublist(start + count)];
    version++;
  }
}

Future<double> _top(WidgetTester tester, String text) async {
  await tester.pump();
  return tester.getTopLeft(find.text(text)).dy;
}

void _scrollAnchoringTests() {
  testWidgets('inserting above keeps visible content still', (tester) async {
    final feed = _Feed();
    addTearDown(feed.controller.dispose);
    await tester.pumpWidget(feed.build());
    feed.controller.jumpTo(2000);
    final before = await _top(tester, 'i55');
    feed.insert(0, [for (var i = 0; i < 10; i++) 'n$i']);
    await tester.pumpWidget(feed.build());
    expect(await _top(tester, 'i55'), before);
    expect(feed.controller.offset, 2400);
  });

  testWidgets('removing above keeps visible content still', (tester) async {
    final feed = _Feed();
    addTearDown(feed.controller.dispose);
    await tester.pumpWidget(feed.build());
    feed.controller.jumpTo(2000);
    final before = await _top(tester, 'i55');
    feed.remove(10, 5);
    await tester.pumpWidget(feed.build());
    expect(await _top(tester, 'i55'), before);
  });

  testWidgets('a removed anchor hands its place to a survivor', (tester) async {
    final feed = _Feed();
    addTearDown(feed.controller.dispose);
    await tester.pumpWidget(feed.build());
    feed.controller.jumpTo(2000);
    final before = await _top(tester, 'i53');
    // i50 (the anchor) through i52 go away.
    feed.remove(48, 5);
    await tester.pumpWidget(feed.build());
    expect(await _top(tester, 'i53'), before);
  });

  testWidgets('every visible row can hand its place to a survivor, as '
      'far as the last visible one', (tester) async {
    // By ids: only the rows recorded before the change can anchor. The
    // view shows i50 to i64 (600 px, 40 px rows); i50 to i62 go away, so
    // i63 holds still.
    final feed = _Feed();
    addTearDown(feed.controller.dispose);
    await tester.pumpWidget(feed.build());
    feed.controller.jumpTo(2000);
    final before = await _top(tester, 'i63');
    feed.remove(40, 23);
    await tester.pumpWidget(feed.build());
    expect(await _top(tester, 'i63'), before);
  });

  testWidgets('a list at its start shows inserted items', (tester) async {
    final feed = _Feed();
    addTearDown(feed.controller.dispose);
    await tester.pumpWidget(feed.build());
    feed.insert(0, ['n0']);
    await tester.pumpWidget(feed.build());
    await tester.pump();
    expect(feed.controller.offset, 0);
    expect(tester.getTopLeft(find.text('n0')).dy, 0);
  });

  testWidgets('without anchoring, inserted items push content down', (
    tester,
  ) async {
    final feed = _Feed(anchoring: false);
    addTearDown(feed.controller.dispose);
    await tester.pumpWidget(feed.build());
    feed.controller.jumpTo(2000);
    final before = await _top(tester, 'i55');
    feed.insert(0, [for (var i = 0; i < 10; i++) 'n$i']);
    await tester.pumpWidget(feed.build());
    expect(await _top(tester, 'i55'), before + 400);
  });

  testWidgets('a measured row inserted under the pinned header keeps the '
      'anchor still once it measures', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    var ids = ['H', for (var i = 0; i < 40; i++) 'i$i'];
    var version = 0;
    // The new row measures 56 while the estimate (the average row) is 40.
    double h(String id) => id == 'H' ? 30 : (id == 'new' ? 56 : 40);
    Widget build() => MaterialApp(
      home: CustomScrollView(
        controller: controller,
        slivers: [
          MzSliver(
            scrollAnchoring: true,
            delegate: testIndexed(
              itemCount: ids.length,
              idAt: (i) => ids[i],
              kindAt: (i) =>
                  ids[i] == 'H' ? TestRowKind.header : TestRowKind.item,
              sectionIdAt: (i) => ids[i] == 'H' ? null : 'H',
              extentAt: (i) => ids[i] == 'H' ? 30 : null,
              itemBuilder: (_, i) =>
                  SizedBox(height: h(ids[i]), child: Text(ids[i])),
              dataVersion: ++version,
            ),
          ),
        ],
      ),
    );
    await tester.pumpWidget(build());
    // i0 starts under the pinned header, below the scroll offset.
    controller.jumpTo(7);
    await tester.pump();
    final before = await _top(tester, 'i3');
    ids = [...ids]..insert(1, 'new');
    await tester.pumpWidget(build());
    for (var f = 0; f < 5; f++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(await _top(tester, 'i3'), before);
    expect(controller.offset, 7 + 56);
  });

  testWidgets('anchoring near the end of measured nested sections settles '
      'without a layout cycle', (tester) async {
    // Found by the model-based tests: a rounding-size anchor correction
    // made the viewport lay out again and re-clamp, past its cycle limit.
    const first =
        'i0<null>40.0 H1<null>40.0 i3<H1>90.0 i4<H1>56.0 H5<H1>20.0 '
        'i6<H5>90.0 i7<H5>56.0 i8<H5>70.0 i9<H5>24.0 i10<H5>90.0 i11<H5>24.0 '
        'i12<H5>24.0 H13<H5>30.0 i14<H13>40.0 i15<H13>24.0 i16<H13>56.0 '
        'i17<H13>24.0 i18<H13>24.0 i19<H13>56.0 i20<H13>56.0 H21<H5>40.0 '
        'i22<H21>24.0';
    const second =
        'i30<null>56.0 i27<null>54.0 i32<null>56.0 i0<null>40.0 H1<null>40.0 '
        'i3<H1>90.0 H5<H1>20.0 i6<H5>90.0 i7<H5>56.0 i8<H5>70.0 i9<H5>24.0 '
        'i10<H5>90.0 i12<H5>24.0 H13<H5>30.0 i15<H13>54.0 i16<H13>56.0 '
        'i18<H13>24.0 i19<H13>56.0 i20<H13>56.0 H21<H5>40.0';
    List<(String, String?, double)> parse(String text) => [
      for (final token in text.split(' '))
        if (RegExp(r'^(.+)<(.+)>([\d.]+)$').firstMatch(token) case final m?)
          (m[1]!, m[2] == 'null' ? null : m[2], double.parse(m[3]!)),
    ];
    final controller = ScrollController();
    addTearDown(controller.dispose);
    var version = 0;
    Future<void> build(String text) async {
      final items = parse(text);
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              height: 400,
              child: CustomScrollView(
                controller: controller,
                slivers: [
                  MzSliver(
                    scrollAnchoring: true,
                    delegate: testIndexed(
                      itemCount: items.length,
                      idAt: (i) => items[i].$1,
                      kindAt: (i) => items[i].$1.startsWith('H')
                          ? TestRowKind.header
                          : TestRowKind.item,
                      sectionIdAt: (i) => items[i].$2,
                      // Headers declare; rows measure.
                      extentAt: (i) =>
                          items[i].$1.startsWith('H') ? items[i].$3 : null,
                      itemBuilder: (_, i) => SizedBox(
                        height: items[i].$3,
                        child: Text(items[i].$1),
                      ),
                      dataVersion: ++version,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await build(first);
    controller.jumpTo(205.84260156237838);
    await tester.pumpAndSettle();
    await build(second);
    controller.jumpTo(552.1658051823656);
    await tester.pumpAndSettle();
    await build(second);
    expect(tester.takeException(), isNull);
  });

  testWidgets('rows inserted in the frame that scrolls the list out of view '
      'move nothing', (tester) async {
    // New rows at the top and a jump back to the top of the page in one
    // frame: the list, now below the view, corrected the scroll offset for
    // rows it no longer showed, again in every layout of the frame (its
    // constraints did not change, so it was not laid out again).
    final controller = ScrollController();
    addTearDown(controller.dispose);
    var ids = [for (var i = 0; i < 50; i++) 'i$i'];
    var version = 0;
    Widget build() => MaterialApp(
      home: CustomScrollView(
        controller: controller,
        slivers: [
          const SliverToBoxAdapter(child: SizedBox(height: 3000)),
          MzSliver(
            scrollAnchoring: true,
            delegate: testIndexed(
              itemCount: ids.length,
              idAt: (i) => ids[i],
              extentAt: (_) => 40,
              dataVersion: ++version,
              itemBuilder: (_, i) => SizedBox(height: 40, child: Text(ids[i])),
            ),
          ),
        ],
      ),
    );
    await tester.pumpWidget(build());
    controller.jumpTo(3500);
    await tester.pump();
    ids = ['new', ...ids];
    controller.jumpTo(0);
    await tester.pumpWidget(build());
    expect(tester.takeException(), isNull);
    expect(controller.offset, 0);
  });

  group('a correction at the end of measured rows', () {
    // Rows of different heights (measured): the list corrects the scroll
    // offset for rows above the view that measure differently. Such a
    // correction must not carry the position past the scroll range's end,
    // where the physics keep it and spring it back over frames, the view
    // blank meanwhile.
    Widget list(
      ScrollController controller,
      int count, {
      double Function(int)? heightOf,
      List<Widget> after = const [],
    }) => MaterialApp(
      home: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 200,
          height: 300,
          child: CustomScrollView(
            controller: controller,
            slivers: [
              MzSliver(
                delegate: testIndexed(
                  itemCount: count,
                  idAt: (i) => 'item ${i * 9}',
                  itemBuilder: (_, i) => SizedBox(
                    height: heightOf?.call(i) ?? 30.0 + (i % 4) * 15,
                    child: Text('item ${i * 9}'),
                  ),
                ),
              ),
              ...after,
            ],
          ),
        ),
      ),
    );

    double bottomOfRows(WidgetTester tester) {
      var bottom = 0.0;
      for (final e in find.textContaining('item ').evaluate()) {
        final box = (e.renderObject! as RenderBox).parent! as RenderBox;
        final rect = box.localToGlobal(Offset.zero) & box.size;
        if (rect.top < 300 && rect.bottom > bottom) bottom = rect.bottom;
      }
      return bottom;
    }

    void expectAtEnd(ScrollController controller, WidgetTester tester) {
      final position = controller.position;
      expect(position.pixels, closeTo(position.maxScrollExtent, 0.01));
      expect(bottomOfRows(tester), closeTo(300, 0.01));
    }

    testWidgets('fewer rows while scrolled to the end land at the new end '
        'in that frame', (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(list(controller, 100000));
      for (var i = 0; i < 3; i++) {
        controller.jumpTo(controller.position.maxScrollExtent);
        await tester.pump();
      }
      expectAtEnd(controller, tester);
      await tester.pumpWidget(list(controller, 11111));
      expectAtEnd(controller, tester);
      // Nothing springs back in the next frames.
      final pixels = controller.position.pixels;
      await tester.pump(const Duration(milliseconds: 16));
      expect(controller.position.pixels, pixels);
    });

    testWidgets('a jump to the end over rows that measure shorter lands at '
        'the end', (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      // The rows at the end measure far shorter than the estimate.
      await tester.pumpWidget(
        list(controller, 2000, heightOf: (i) => i >= 1960 ? 20 : 60),
      );
      controller.jumpTo(controller.position.maxScrollExtent);
      await tester.pump();
      expectAtEnd(controller, tester);
    });

    testWidgets('content after the list keeps its place', (tester) async {
      // The bound follows the content after the list: corrections for rows
      // measured above a footer in view still hold the footer still.
      final controller = ScrollController();
      addTearDown(controller.dispose);
      const footer = SliverToBoxAdapter(
        child: SizedBox(height: 600, child: Text('footer')),
      );
      await tester.pumpWidget(
        list(
          controller,
          200,
          heightOf: (i) => 30.0 + (i % 4) * 15,
          after: [footer],
        ),
      );
      controller.jumpTo(controller.position.maxScrollExtent - 400);
      await tester.pump();
      final top = tester.getTopLeft(find.text('footer')).dy;
      controller.jumpTo(controller.position.pixels - 150);
      await tester.pump();
      expect(
        tester.getTopLeft(find.text('footer')).dy,
        closeTo(top + 150, 0.01),
      );
    });
  });
}

// ---- section toggle anchoring ----

// A section below the top of the view that collapses and expands leaves
// the rows above it, and the scroll position, where they are, as on
// Flutter's own SliverList with keyed rows (the frame gate's expand
// scenes).

const double _extent = 48;
const int _sectionRows = 50;

MzSliverItemKind _kind(int item) => item % 1000 == 0
    ? const MzSliverItemKind.header(level: 0)
    : item % _sectionRows == 0
    ? const MzSliverItemKind.header(level: 1)
    : MzSliverItemKind.item;

void _sectionToggleAnchoringTests() {
  for (final rows in [1000, 10000]) {
    for (final section in [_sectionRows, rows ~/ 2 + _sectionRows]) {
      testWidgets('collapsing and expanding section $section of $rows rows '
          'keeps the scroll position', (tester) async {
        var collapsed = false;
        int itemAt(int i) =>
            collapsed && i > section ? i + _sectionRows - 1 : i;

        int? indexOfKey(Key key) {
          final item = (key as ValueKey<int>).value;
          if (!collapsed || item <= section) return item;
          return item < section + _sectionRows
              ? null
              : item - (_sectionRows - 1);
        }

        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final version = ValueNotifier<int>(0);
        final controller = ScrollController();
        addTearDown(version.dispose);
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: CustomScrollView(
                controller: controller,
                slivers: [
                  ValueListenableBuilder<int>(
                    valueListenable: version,
                    builder: (context, v, _) => MzSliver(
                      delegate: MzSliverChildBuilderDelegate(
                        childCount: collapsed
                            ? rows - (_sectionRows - 1)
                            : rows,
                        itemKindBuilder: (i) => _kind(itemAt(i)),
                        itemExtentBuilder: (_) => _extent,
                        dataVersion: v,
                        findChildIndexCallback: indexOfKey,
                        revisionBuilder: itemAt,
                        builder: (context, i) => SizedBox(
                          key: ValueKey(itemAt(i)),
                          height: _extent,
                          child: Text('${itemAt(i)}'),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        final target = (section - 3) * _extent;
        controller.jumpTo(target);
        await tester.pump();
        expect(tester.getRect(find.text('${section - 3}')).top, 0);
        // Where the rows up to the section's header show.
        Map<String, double> tops() => {
          for (final element in find.byType(Text).evaluate())
            if (int.parse((element.widget as Text).data!) <= section)
              (element.widget as Text).data!: tester
                  .getTopLeft(find.byWidget(element.widget))
                  .dy,
        };
        final before = tops();
        for (var k = 0; k < 6; k++) {
          collapsed = !collapsed;
          version.value++;
          await tester.pump();
          expect(controller.offset, target, reason: 'toggle $k');
          expect(tops(), before, reason: 'toggle $k');
        }
      });
    }
  }
}

// ---- anchor stability ----

// Rows laid out in the previous frame anchor the next one, as
// RenderSliverList keeps the children it laid out and corrects the scroll
// offset for new leading ones: a tile on screen moves by exactly the
// scroll, and keeps its column, over long scrolls both ways after far
// jumps, with an estimate far from the real extents, and after a reveal.
// Lists and masonry alike, with Flutter's SliverList as the twin.

double _h(int i) => 20.0 + (i * 7919) % 180;

Map<String, Rect> _rects(WidgetTester tester) {
  final view = tester.getRect(find.byType(CustomScrollView));
  return {
    for (final e in find.byType(Text).evaluate())
      if (e.renderObject case final RenderBox box)
        if (box.localToGlobal(Offset.zero) & box.size case final r
            when r.overlaps(view))
          (e.widget as Text).data!: r,
  };
}

/// Scrolls [steps] times by [step]; returns each tile on screen before and
/// after a step that moved otherwise than by the step.
Future<List<String>> _scroll(
  WidgetTester tester,
  ScrollController c,
  double step,
  int steps,
) async {
  final moved = <String>[];
  var before = _rects(tester);
  for (var k = 0; k < steps; k++) {
    c.jumpTo(c.offset + step);
    await tester.pump();
    final after = _rects(tester);
    for (final MapEntry(key: id, value: r) in before.entries) {
      final now = after[id];
      if (now == null) continue;
      if (now.left != r.left || (now.top - (r.top - step)).abs() > 0.01) {
        moved.add('step $k: tile $id ${r.topLeft} -> ${now.topLeft}');
      }
    }
    before = after;
  }
  return moved;
}

Widget _host(ScrollController c, Widget sliver) => MaterialApp(
  home: Scaffold(
    body: CustomScrollView(controller: c, slivers: [sliver]),
  ),
);

Widget _tile(BuildContext _, int i) =>
    SizedBox(height: _h(i), child: Text('$i'));

const _count = 20000;

Widget _mz(MzSliverLayout layout) => MzSliver(
  layout: layout,
  delegate: const MzSliverChildBuilderDelegate(
    childCount: _count,
    builder: _tile,
  ),
);

void _anchorStabilityTests() {
  final shapes = <String, Widget Function(double estimate)>{
    'list': (e) => _mz(MzListLayout(estimatedItemExtent: e)),
    'masonry': (e) => _mz(
      MzMasonryLayout(
        gridDelegate: const MzMasonryGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
        ),
        estimatedItemExtent: e,
      ),
    ),
  };
  final twin = SliverList.builder(itemCount: _count, itemBuilder: _tile);

  for (final step in [-37.0, 53.0, -480.0, 610.0]) {
    final cases = <String, Widget>{
      'Flutter SliverList': twin,
      for (final MapEntry(key: name, value: sliver) in shapes.entries)
        for (final estimate in [100.0, 20.0, 400.0])
          '$name (estimate $estimate)': sliver(estimate),
    };
    for (final MapEntry(key: name, value: sliver) in cases.entries) {
      testWidgets('$name: a far jump, then 40 steps of $step: tiles on '
          'screen move only by the scroll', (tester) async {
        final c = ScrollController();
        addTearDown(c.dispose);
        await tester.pumpWidget(_host(c, sliver));
        c.jumpTo(600000);
        await tester.pump();
        c.jumpTo(300000);
        await tester.pump();
        final moved = await _scroll(tester, c, step, 40);
        expect(moved, isEmpty, reason: moved.take(5).join('\n'));
      });
    }
  }

  for (final MapEntry(key: name, value: sliver) in shapes.entries) {
    testWidgets('$name: a reveal far down, then scrolling up and back down', (
      tester,
    ) async {
      final c = ScrollController();
      addTearDown(c.dispose);
      await tester.pumpWidget(_host(c, sliver(100)));
      unawaited(
        tester.state<MzSliverState>(find.byType(MzSliver)).revealIndex(15000),
      );
      await tester.pumpAndSettle();
      final moved = [
        ...await _scroll(tester, c, -45, 60),
        ...await _scroll(tester, c, 45, 60),
      ];
      expect(moved, isEmpty, reason: moved.take(5).join('\n'));
    });
  }
}
