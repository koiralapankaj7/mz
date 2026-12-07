import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/data/mz_sliver_index.dart';
import 'package:mz_slivers/src/layout/item_extents.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';
import 'package:mz_slivers/src/render/render_parent_data.dart';
import 'package:mz_slivers/src/reorder/drop_geometry.dart';

import '../support/test_host.dart';
import '../support/test_pinned_section_list_view.dart';
import '../support/test_rows.dart';
import '../support/test_widgets.dart';

void main() {
  group('regressions', _regressionsTests);
  group('edge cases', _edgeCasesTests);
}

// ---- regressions ----

typedef _Item = ({String id, TestRowKind kind, String? parent, double h});

MzSliverChildDelegate _data(List<_Item> items) => testIndexed(
  itemCount: items.length,
  idAt: (i) => items[i].id,
  kindAt: (i) => items[i].kind,
  sectionIdAt: (i) => items[i].parent,
  extentAt: (i) => items[i].h,
  itemBuilder: (_, i) => SizedBox(height: items[i].h, child: Text(items[i].id)),
  dataVersion: items,
);

_Item _item(String id, {String? parent, double h = 30}) =>
    (id: id, kind: TestRowKind.item, parent: parent, h: h);

_Item _header(String id, {String? parent, double h = 30}) =>
    (id: id, kind: TestRowKind.header, parent: parent, h: h);

Widget _host(MzSliverChildDelegate data, {ScrollController? controller}) =>
    testHost(
      [
        MzSliver(
          delegate: data,
          layout: const MzListLayout(
            padding: EdgeInsets.symmetric(horizontal: 20),
          ),
        ),
      ],
      width: 800,
      height: 400,
      controller: controller,
    );

void _regressionsTests() {
  group('an item inserted by a data change gets the item cross extent', () {
    Future<void> insertInto(WidgetTester tester, List<_Item> before) async {
      var items = before;
      await tester.pumpWidget(_host(_data(items)));
      items = [...items, _item('a', parent: before.firstOrNull?.id)];
      await tester.pumpWidget(_host(_data(items)));
      final rect = tester.getRect(find.byType(SizedBox).last);
      expect(rect.left, 20);
      expect(rect.width, 760);
    }

    testWidgets('into an empty list', (tester) => insertInto(tester, []));
    testWidgets(
      'into a header-only list',
      (tester) => insertInto(tester, [_header('h')]),
    );
  });

  testWidgets('revealing an item clears its own pinned header chain', (
    tester,
  ) async {
    final items = [
      _header('s2', h: 50),
      _header('sub2', parent: 's2', h: 40),
      for (var i = 1; i <= 3; i++) _item('b$i', parent: 'sub2', h: 50),
      _header('s3', h: 50),
      for (var i = 1; i <= 20; i++) _item('c$i', parent: 's3', h: 50),
    ];
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_host(_data(items), controller: controller));
    controller.jumpTo(300);
    await tester.pump();
    await tester.pump();
    tester.renderObject(find.text('b1')).showOnScreen();
    await tester.pumpAndSettle();
    // s2 (50) and sub2 (40) pin above b1.
    expect(tester.getTopLeft(find.text('b1')).dy, greaterThanOrEqualTo(90));
  });

  testWidgets('a header that smaller measured rows pull into view is built', (
    tester,
  ) async {
    // Rows measure themselves; headers declare their extent.
    MzSliverChildDelegate measured(List<_Item> items) => testIndexed(
      itemCount: items.length,
      idAt: (i) => items[i].id,
      kindAt: (i) => items[i].kind,
      sectionIdAt: (i) => items[i].parent,
      extentAt: (i) => items[i].kind == TestRowKind.item ? null : items[i].h,
      itemBuilder: (_, i) =>
          SizedBox(height: items[i].h, child: Text(items[i].id)),
    );
    // A tall first row sets the estimate for unmeasured rows.
    await tester.pumpWidget(_host(measured([_item('tall', h: 300)])));
    // The new short rows are estimated at 300, which puts the header far
    // below the viewport; measured at 20 they pull it to 360.
    await tester.pumpWidget(
      _host(
        measured([
          _item('tall', h: 300),
          for (var i = 0; i < 3; i++) _item('r$i', h: 20),
          _header('h'),
          _item('child', parent: 'h', h: 20),
        ]),
      ),
    );
    expect(tester.getTopLeft(find.text('r2')).dy, 340);
    expect(find.text('h'), findsOneWidget);
    expect(tester.getTopLeft(find.text('h')).dy, 360);
  });

  group('a footer pushed off screen by its own header', () {
    // Outer section A (no footer) holds B; B's footer closes it just above
    // the next top-level section C, whose footer pins only once C's header
    // is above it.
    final items = <_Item>[
      _header('A'),
      _header('B', parent: 'A'),
      for (var i = 0; i < 5; i++) _item('b$i', parent: 'B', h: 100),
      (id: 'B/f', kind: TestRowKind.footer, parent: 'B', h: 16),
      _header('C'),
      for (var i = 0; i < 4; i++) _item('c$i', parent: 'C', h: 100),
      (id: 'C/f', kind: TestRowKind.footer, parent: 'C', h: 16),
    ];
    // B/f's natural top is 560, C's 576.
    for (final (scroll, footerTop) in [
      // B/f below the viewport: pinned at the bottom.
      (150.0, 384.0),
      // C's header peeks in at 393: C/f sits under it, off screen, and
      // takes no room at the bottom, so B/f scrolls with the content.
      (183.0, 377.0),
      (190.0, 370.0),
    ]) {
      testWidgets('at $scroll the inner footer sits at $footerTop', (
        tester,
      ) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(_host(_data(items), controller: controller));
        controller.jumpTo(scroll);
        await tester.pump();
        expect(tester.getTopLeft(find.text('B/f')).dy, footerTop);
        if (footerTop < 384) {
          // Not pinned: the footer follows the last row of B.
          expect(tester.getBottomLeft(find.text('b4')).dy, footerTop);
        }
      });
    }
  });

  testWidgets('a nested header pins only under its own parent', (tester) async {
    // A holds B and then C; C holds D. While C approaches the pin line,
    // B (pushed up by C) is still the pinned header at depth 1, and D,
    // which belongs to C, must not pin under B.
    final items = <_Item>[
      _header('A', h: 40),
      _header('B', parent: 'A', h: 40),
      for (var i = 0; i < 4; i++) _item('b$i', parent: 'B', h: 50),
      _header('C', parent: 'A', h: 20),
      _header('D', parent: 'C'),
      for (var i = 0; i < 10; i++) _item('d$i', parent: 'D', h: 50),
    ];
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_host(_data(items), controller: controller));
    // C's natural top is 280: scrolled to 236 it sits at 44, just below
    // A (40), and D at 64.
    controller.jumpTo(236);
    await tester.pump();
    expect(tester.getTopLeft(find.text('A')).dy, 0);
    expect(tester.getTopLeft(find.text('B')).dy, 4);
    expect(tester.getTopLeft(find.text('C')).dy, 44);
    expect(tester.getTopLeft(find.text('D')).dy, 64);
    // Once C pins, D pins below it.
    controller.jumpTo(300);
    await tester.pump();
    expect(tester.getTopLeft(find.text('C')).dy, 40);
    expect(tester.getTopLeft(find.text('D')).dy, 60);
    // B scrolled away above the viewport, in the cache area.
    expect(tester.getTopLeft(find.text('B')).dy, 40 - 300);
  });

  testWidgets('toggling arrowKeyTraversal keeps child state without remount', (
    tester,
  ) async {
    var mounts = 0;
    Widget build({required bool arrows}) => MaterialApp(
      home: CustomScrollView(
        slivers: [
          MzSliver.builder(
            itemCount: 3,
            focus: MzSliverFocus(arrowKeyTraversal: arrows),
            itemBuilder: (_, i) => i == 0
                ? _MountCounter(onMount: () => mounts++)
                : SizedBox(height: 40, child: Text('row $i')),
          ),
        ],
      ),
    );
    await tester.pumpWidget(build(arrows: false));
    expect(mounts, 1);
    await tester.pumpWidget(build(arrows: true));
    expect(mounts, 1);
    await tester.pumpWidget(build(arrows: false));
    expect(mounts, 1);
  });

  test('crossExtentOf forces deferred placement past shiftFrom', () {
    final extents = MzItemExtents()..ensureSized(4);
    var placed = false;
    extents.defer(
      _TestDeferred((from, to) {
        placed = true;
        for (var i = from; i < to; i++) {
          extents.crossExtents[i] = 123.0;
        }
      }),
      2,
    );
    expect(extents.crossExtentOf(3), 123.0);
    expect(placed, isTrue);
  });

  testWidgets('horizontal masonry drag reorder moves along horizontal axis', (
    tester,
  ) async {
    MzReorderDrop? drop;
    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 400,
          height: 200,
          child: CustomScrollView(
            scrollDirection: Axis.horizontal,
            slivers: [
              MzSliver.builder(
                itemCount: 6,
                layout: MzMasonryLayout.count(crossAxisCount: 2),
                reorder: MzReorderConfig(onReorder: (d) => drop = d),
                itemBuilder: (_, i) => MzDragHandle(
                  child: SizedBox(
                    width: 80,
                    child: Center(child: Text('tile $i')),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final start = tester.getCenter(find.text('tile 0'));
    final end = tester.getCenter(find.text('tile 4'));
    final gesture = await tester.startGesture(start);
    await tester.pump();
    await gesture.moveBy(const Offset(20, 0));
    await tester.pump();
    await gesture.moveTo(end);
    await tester.pump(const Duration(milliseconds: 50));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(drop, isNotNull);
    expect(drop!.fromIndex, 0);
    expect(drop!.toIndex, greaterThan(0));
  });

  testWidgets('toggling reverse + width updates asymmetric EdgeInsets', (
    tester,
  ) async {
    var reverse = false;
    var width = 400.0;
    late StateSetter setState;
    final delegate = MzSliverChildBuilderDelegate(
      childCount: 5,
      itemExtent: 50,
      builder: (context, i) => SizedBox(height: 50, child: Text('R $i')),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: StatefulBuilder(
            builder: (context, set) {
              setState = set;
              return SizedBox(
                width: width,
                height: 600,
                child: CustomScrollView(
                  reverse: reverse,
                  slivers: [
                    MzSliver(
                      delegate: delegate,
                      layout: const MzListLayout(
                        padding: EdgeInsets.only(top: 10, bottom: 80),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
    expect(tester.getTopLeft(find.text('R 0')).dy, 10.0);
    setState(() {
      reverse = true;
      width = 350.0;
    });
    await tester.pump();
    expect(tester.getBottomLeft(find.text('R 0')).dy, 520.0);
  });

  testWidgets('cancelReorder inside onReorderStart does not crash recognizer', (
    tester,
  ) async {
    final sliverKey = GlobalKey<MzSliverState>();
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 400,
            height: 400,
            child: CustomScrollView(
              slivers: [
                MzSliver.builder(
                  key: sliverKey,
                  itemCount: 5,
                  itemExtent: 50,
                  reorder: MzReorderConfig(
                    onReorderStart: (_) =>
                        sliverKey.currentState!.cancelReorder(),
                    onReorder: (_) {},
                  ),
                  itemBuilder: (context, i) => MzDragHandle(
                    child: SizedBox(height: 50, child: Text('R $i')),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final g = await tester.startGesture(const Offset(200, 25));
    await g.moveBy(const Offset(0, 60));
    await g.up();
    await tester.pumpAndSettle();
  });

  testWidgets(
    'ghost drag on GlobalKey row with dirty repaint boundary does not crash',
    (tester) async {
      final repaint = ValueNotifier<int>(0);
      addTearDown(repaint.dispose);
      final key0 = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 400,
              height: 400,
              child: CustomScrollView(
                slivers: [
                  MzSliver.builder(
                    itemCount: 5,
                    itemExtent: 60,
                    reorder: MzReorderConfig(
                      dragSourceMode: MzDragSourceMode.ghost,
                      onReorder: (_) {},
                    ),
                    itemBuilder: (context, i) => MzDragHandle(
                      child: CustomPaint(
                        painter: _RepaintingPainter(repaint),
                        child: SizedBox(
                          key: i == 0 ? key0 : ValueKey('r-$i'),
                          height: 60,
                          child: Text('Row $i'),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      repaint.value++;
      final gesture = await tester.startGesture(const Offset(200, 30));
      await gesture.moveBy(const Offset(0, 80));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
    },
  );

  testWidgets('MzGridLayout.extent handles viewport narrower than padding', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 20,
            height: 400,
            child: CustomScrollView(
              slivers: [
                MzSliver.builder(
                  itemCount: 10,
                  layout: MzGridLayout.extent(
                    maxCrossAxisExtent: 80,
                    padding: const EdgeInsets.all(12),
                  ),
                  itemBuilder: (context, i) => Text('G $i'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  });

  test(
    'plain child after bare header following group belongs to bare header',
    () {
      final delegate = MzSliverChildListDelegate(const [
        MzSliverGroup(
          header: MzSliverHeader(child: Text('G0')),
          children: [Text('A')],
        ),
        MzSliverHeader(child: Text('Bare H')),
        Text('B'),
      ]);
      final index = MzSliverIndex.of(delegate);
      expect(index.sectionOf(3), 2);
    },
  );

  testWidgets(
    'noAnimation switches layout immediately under disabled TickerMode',
    (tester) async {
      MzSliverLayout layout = const MzListLayout();
      late StateSetter setState;
      await tester.pumpWidget(
        MaterialApp(
          home: TickerMode(
            enabled: false,
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 400,
                height: 400,
                child: StatefulBuilder(
                  builder: (context, set) {
                    setState = set;
                    return CustomScrollView(
                      slivers: [
                        MzSliver.builder(
                          itemCount: 4,
                          layout: layout,
                          layoutTransition: AnimationStyle.noAnimation,
                          itemBuilder: (context, i) => SizedBox(
                            key: ValueKey('item-$i'),
                            height: 50,
                            child: Text('$i'),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      );
      setState(
        () =>
            layout = MzGridLayout.count(crossAxisCount: 2, mainAxisExtent: 50),
      );
      await tester.pump();
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('item-1'))),
        const Offset(200, 0),
      );
    },
  );

  testWidgets('newer valid revealIndex clears stale out-of-bounds reveal', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final sliverKey = GlobalKey<MzSliverState>();
    var count = 5;
    late StateSetter setState;
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 400,
            height: 200,
            child: StatefulBuilder(
              builder: (context, set) {
                setState = set;
                return CustomScrollView(
                  controller: controller,
                  slivers: [
                    MzSliver.builder(
                      key: sliverKey,
                      itemCount: count,
                      itemExtent: 50,
                      itemBuilder: (context, i) =>
                          SizedBox(height: 50, child: Text('R $i')),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
    final f1 = sliverKey.currentState!.revealIndex(80);
    final f2 = sliverKey.currentState!.revealIndex(2);
    setState(() => count = 100);
    await tester.pumpAndSettle();
    await f1;
    await f2;
    expect(controller.offset, lessThan(500));
  });

  testWidgets(
    'MzPinRelease.slide does not make visibleRange report items above viewport',
    (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      final sliverKey = GlobalKey<MzSliverState>();
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 400,
              height: 400,
              child: CustomScrollView(
                controller: controller,
                slivers: [
                  MzSliver.builder(
                    key: sliverKey,
                    itemCount: 10,
                    itemExtent: 50,
                    pinning: const MzSliverPinning(release: MzPinRelease.slide),
                    itemKindBuilder: (i) => i == 0
                        ? const MzSliverItemKind.header(level: 0)
                        : MzSliverItemKind.item,
                    itemBuilder: (context, i) =>
                        SizedBox(height: 50, child: Text('R $i')),
                  ),
                  const SliverToBoxAdapter(child: SizedBox(height: 600)),
                ],
              ),
            ),
          ),
        ),
      );
      controller.jumpTo(450);
      await tester.pump();
      expect(
        sliverKey.currentState!.visibleRange()!.first,
        greaterThanOrEqualTo(8),
      );
    },
  );

  testWidgets('switching list -> grid mid-drag updates 2D targeting', (
    tester,
  ) async {
    MzSliverLayout layout = const MzListLayout();
    MzReorderDrop? committed;
    late StateSetter setState;
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 400,
            height: 400,
            child: StatefulBuilder(
              builder: (context, set) {
                setState = set;
                return CustomScrollView(
                  slivers: [
                    MzSliver.builder(
                      itemCount: 6,
                      layout: layout,
                      reorder: MzReorderConfig(onReorder: (d) => committed = d),
                      itemBuilder: (context, i) => MzDragHandle(
                        child: SizedBox(height: 60, child: Text('R $i')),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
    final g = await tester.startGesture(const Offset(50, 30));
    await g.moveBy(const Offset(0, 10));
    await tester.pump();
    setState(
      () => layout = MzGridLayout.count(crossAxisCount: 2, mainAxisExtent: 60),
    );
    await tester.pump();
    await g.moveTo(const Offset(300, 30));
    await tester.pump();
    await g.up();
    await tester.pumpAndSettle();
    expect(committed, isNotNull);
  });

  testWidgets('headerDragMovesSection with lazy itemSectionBuilder reads end', (
    tester,
  ) async {
    final sliverKey = GlobalKey<MzSliverState>();
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 400,
            height: 300,
            child: CustomScrollView(
              slivers: [
                MzSliver.builder(
                  key: sliverKey,
                  itemCount: 200,
                  itemExtent: 50,
                  itemKindBuilder: (i) => (i == 0 || i == 100)
                      ? const MzSliverItemKind.header(level: 0)
                      : MzSliverItemKind.item,
                  itemSectionBuilder: (i) =>
                      (i == 0 || i == 100) ? null : (i < 100 ? 0 : 100),
                  reorder: MzReorderConfig(onReorder: (_) {}),
                  itemBuilder: (context, i) => MzDragHandle(
                    child: SizedBox(height: 50, child: Text('R $i')),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final g = await tester.startGesture(const Offset(200, 25));
    await g.moveBy(const Offset(0, 40));
    await tester.pump();
    expect(sliverKey.currentState!.dragIndices?.length, 100);
    await g.up();
    await tester.pumpAndSettle();
  });

  for (final (name, layout) in [
    ('masonry', MzMasonryLayout.count(crossAxisCount: 2) as MzSliverLayout),
    ('grid', MzGridLayout.count(crossAxisCount: 2, mainAxisExtent: 50)),
  ]) {
    testWidgets('$name drag preview preserves MzSectionSpacing', (
      tester,
    ) async {
      final items = ['H0', 'A', 'B', 'H1', 'C', 'D'];
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 400,
              height: 600,
              child: CustomScrollView(
                slivers: [
                  MzSliver.builder(
                    itemCount: items.length,
                    layout: layout,
                    sectionSpacing: const MzSectionSpacing(
                      afterHeader: 40,
                      after: 40,
                    ),
                    reorder: MzReorderConfig(onReorder: (_) {}),
                    itemKindBuilder: (i) => items[i].startsWith('H')
                        ? const MzSliverItemKind.header(level: 0)
                        : MzSliverItemKind.item,
                    itemBuilder: (context, i) => SizedBox(
                      key: ValueKey(items[i]),
                      height: items[i].startsWith('H') ? 50 : 60,
                      child: Text(items[i]),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      final h1Before = tester.getTopLeft(find.byKey(const ValueKey('H1'))).dy;
      final g = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('A'))),
      );
      await tester.pump(const Duration(milliseconds: 600));
      await g.moveTo(tester.getCenter(find.byKey(const ValueKey('B'))));
      await tester.pumpAndSettle();
      final h1During = tester.getTopLeft(find.byKey(const ValueKey('H1'))).dy;
      await g.up();
      await tester.pumpAndSettle();
      expect(h1During, h1Before);
    });
  }

  group('Blind QA Round 2 regressions', () {
    testWidgets(
      'P0-1: keepRows shrink then grow past capacity keeps totalExtent exact',
      (tester) async {
        var count = 10;
        var spacing = 0.0;
        late StateSetter set;
        double h(int i) => i.isEven ? 30.0 : 90.0;
        await tester.pumpWidget(
          MaterialApp(
            home: StatefulBuilder(
              builder: (context, setState) {
                set = setState;
                return SizedBox(
                  width: 400,
                  height: 1200,
                  child: CustomScrollView(
                    slivers: [
                      MzSliver.builder(
                        itemCount: count,
                        layout: MzListLayout(spacing: spacing),
                        itemBuilder: (_, i) =>
                            SizedBox(height: h(i), child: Text('r$i')),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        );
        set(() => count = 4);
        await tester.pump();
        set(() => count = 15);
        await tester.pump();
        set(() => spacing = 10.0);
        await tester.pump();
        final render = tester.renderObject<RenderMzSliver>(
          find.byType(MzSliver),
        );
        final expected =
            List.generate(15, h).reduce((a, b) => a + b) + 14 * 10.0;
        expect(render.debugTotalExtent, expected);
      },
    );

    testWidgets(
      'P0-2: MzGridLayout resizing from zero inner cross extent to positive',
      (tester) async {
        var width = 0.0;
        late StateSetter set;
        await tester.pumpWidget(
          MaterialApp(
            home: StatefulBuilder(
              builder: (context, setState) {
                set = setState;
                return Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: width,
                    height: 600,
                    child: CustomScrollView(
                      slivers: [
                        MzSliver.builder(
                          itemCount: 20,
                          dataVersion: 1,
                          layout: MzGridLayout.count(
                            crossAxisCount: 2,
                            mainAxisExtent: 50,
                          ),
                          itemBuilder: (_, i) => Text('g$i'),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        );
        set(() => width = 400.0);
        await tester.pump();
        final render = tester.renderObject<RenderMzSliver>(
          find.byType(MzSliver),
        );
        expect(render.debugTotalExtent, 500.0);
      },
    );

    testWidgets(
      'P0-3: MzMasonryLayout absorb preserves visibility of items on scroll-up',
      (tester) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: SizedBox(
              width: 400,
              height: 600,
              child: CustomScrollView(
                controller: controller,
                slivers: [
                  MzSliver.builder(
                    itemCount: 40,
                    layout: MzMasonryLayout.count(crossAxisCount: 2),
                    itemBuilder: (_, i) => SizedBox(
                      height: i == 12 ? 10.0 : 100.0,
                      child: Text('M$i'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        controller.jumpTo(1500);
        await tester.pump();
        for (var y = 1450.0; y >= 650.0; y -= 50.0) {
          controller.jumpTo(y);
          await tester.pump();
        }
        expect(find.text('M13'), findsOneWidget);
      },
    );

    test(
      'P0-4: readItems keeps enclosing section across orphan level>0 footer',
      () {
        final kinds = <MzSliverItemKind>[
          for (var i = 0; i < 30; i++)
            if (i == 9)
              const MzSliverItemKind.header(level: 1)
            else if (i == 13)
              const MzSliverItemKind.footer(level: 2, pinned: false)
            else if (i == 15)
              const MzSliverItemKind.footer(level: 2)
            else
              MzSliverItemKind.item,
        ];
        final base = MzSliverIndex.unread(kinds.length);
        final r1 = base.readItems(
          9,
          16,
          kindOf: (i) => kinds[i],
          extentOf: (_) => 40,
        )!;
        expect(r1.index.sectionOf(14), 9);
        expect(r1.index.sectionOf(16), 9);
        final r2 = r1.index.readItems(
          29,
          29,
          kindOf: (i) => kinds[i],
          extentOf: (_) => 40,
        )!;
        expect(r2.index.sectionOf(14), 9);
        expect(r2.index.sectionOf(16), 9);
      },
    );

    test(
      'P0-5: readItems handles header at max level 32767 without assert',
      () {
        final unread = MzSliverIndex.unread(3);
        final read = unread.readItems(
          1,
          2,
          kindOf: (i) => i == 0
              ? const MzSliverItemKind.header(level: 32767)
              : MzSliverItemKind.item,
          extentOf: (_) => 40,
          sectionOf: (i) => i == 0 ? -1 : 0,
        )!;
        expect(read.index.sectionOf(1), 0);
        expect(read.index.sectionOf(2), 0);
      },
    );

    testWidgets(
      'P0-6: mid-drag data change on lazy header drag keeps section bounded',
      (tester) async {
        final sliverKey = GlobalKey<MzSliverState>();
        var items = <String>[
          'H0',
          for (var i = 0; i < 29; i++) 'A$i',
          'H1',
          for (var i = 0; i < 29; i++) 'B$i',
        ];
        var version = 0;
        late StateSetter set;
        await tester.pumpWidget(
          MaterialApp(
            home: StatefulBuilder(
              builder: (context, setState) {
                set = setState;
                return SizedBox(
                  width: 400,
                  height: 600,
                  child: CustomScrollView(
                    slivers: [
                      MzSliver.builder(
                        key: sliverKey,
                        itemCount: items.length,
                        itemExtent: 40,
                        dataVersion: version,
                        itemKindBuilder: (i) => items[i].startsWith('H')
                            ? const MzSliverItemKind.header(level: 0)
                            : MzSliverItemKind.item,
                        itemSectionBuilder: (i) =>
                            items[i].startsWith('H') ? -1 : (i < 30 ? 0 : 30),
                        findChildIndexCallback: (k) {
                          final idx = items.indexOf(
                            (k as ValueKey<String>).value,
                          );
                          return idx < 0 ? null : idx;
                        },
                        reorder: MzReorderConfig(onReorder: (_) {}),
                        itemBuilder: (_, i) => MzDragHandle(
                          key: ValueKey(items[i]),
                          child: SizedBox(height: 40, child: Text(items[i])),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        );
        final g = await tester.startGesture(const Offset(200, 20));
        await g.moveBy(const Offset(0, 30));
        await tester.pump();
        expect(sliverKey.currentState!.dragIndices?.length, 30);

        set(() {
          items = [...items, 'B29x'];
          version++;
        });
        await tester.pump();
        expect(sliverKey.currentState!.dragIndices?.length, 30);

        await g.up();
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'P1-1: pinned header releases over rows outside its closed group',
      (tester) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: SizedBox(
              width: 400,
              height: 400,
              child: CustomScrollView(
                controller: controller,
                slivers: [
                  MzSliver.builder(
                    itemCount: 25,
                    itemExtent: 40,
                    itemKindBuilder: (i) => switch (i) {
                      0 => const MzSliverItemKind.header(level: 0),
                      1 => const MzSliverItemKind.header(level: 1),
                      >= 5 => const MzSliverItemKind.itemAt(1),
                      _ => MzSliverItemKind.item,
                    },
                    itemBuilder: (_, i) => Text('row-$i'),
                  ),
                ],
              ),
            ),
          ),
        );
        controller.jumpTo(400);
        await tester.pump();
        final render = tester.renderObject<RenderMzSliver>(
          find.byType(MzSliver),
        );
        expect(render.debugActiveChains.$1[0], 0);
        expect(render.debugActiveChains.$1[1], -1);
      },
    );

    testWidgets(
      'P1-2 & P1-3: sectionEndOf and sectionOfGap handle footers/loose headers',
      (tester) async {
        final idx1 = MzSliverIndex.compileKinds(
          itemCount: 4,
          kindAt: (i) => switch (i) {
            0 => const MzSliverItemKind.header(level: 0),
            2 => const MzSliverItemKind.footer(level: 0),
            _ => MzSliverItemKind.item,
          },
          extentAt: (_) => 40,
        );
        expect(idx1.sectionEndOf(0), 3);

        final idx2 = MzSliverIndex.compileKinds(
          itemCount: 4,
          kindAt: (i) => switch (i) {
            0 => const MzSliverItemKind.header(level: 0),
            2 => const MzSliverItemKind.header(level: 0, pinned: false),
            _ => MzSliverItemKind.item,
          },
          extentAt: (_) => 40,
        );
        expect(idx2.sectionEndOf(0), 2);

        final idx3 = MzSliverIndex.compileKinds(
          itemCount: 4,
          kindAt: (i) => switch (i) {
            0 => const MzSliverItemKind.header(level: 0),
            2 => const MzSliverItemKind.footer(level: 0, pinned: false),
            _ => MzSliverItemKind.item,
          },
          extentAt: (_) => 40,
        );
        expect(MzDropGeometry.sectionOfGap(idx3, 3, 2), isNull);

        // End-to-end moveSection after a footer-closed section.
        final key = GlobalKey<MzSliverState>();
        MzReorderDrop? drop;
        await tester.pumpWidget(
          MaterialApp(
            home: SizedBox(
              width: 400,
              height: 400,
              child: CustomScrollView(
                slivers: [
                  MzSliver.builder(
                    key: key,
                    itemCount: 4,
                    itemExtent: 40,
                    itemKindBuilder: (i) => switch (i) {
                      0 => const MzSliverItemKind.header(level: 0),
                      2 => const MzSliverItemKind.footer(level: 0),
                      _ => MzSliverItemKind.item,
                    },
                    reorder: MzReorderConfig(onReorder: (d) => drop = d),
                    itemBuilder: (_, i) => Text('m$i'),
                  ),
                ],
              ),
            ),
          ),
        );
        key.currentState!.moveSection(0, 1);
        expect(drop, isNotNull);
        expect(drop!.indices, [0, 1, 2]);
        expect(drop!.toIndex, 1);
      },
    );

    testWidgets(
      'P1-4: mid-drag insertion above dragged row preserves gap side anchor',
      (tester) async {
        var items = [for (var i = 0; i < 10; i++) 'I$i'];
        var version = 0;
        MzReorderDrop? drop;
        int? beforeGap;
        late StateSetter set;
        await tester.pumpWidget(
          MaterialApp(
            home: StatefulBuilder(
              builder: (context, setState) {
                set = setState;
                return SizedBox(
                  width: 400,
                  height: 600,
                  child: CustomScrollView(
                    slivers: [
                      MzSliver.builder(
                        itemCount: items.length,
                        itemExtent: 40,
                        dataVersion: version,
                        findChildIndexCallback: (k) {
                          final idx = items.indexOf(
                            (k as ValueKey<String>).value,
                          );
                          return idx < 0 ? null : idx;
                        },
                        reorder: MzReorderConfig(
                          onReorder: (d) => drop = d,
                          canDropTo: (d) {
                            beforeGap = d.insertIndex;
                            return true;
                          },
                        ),
                        itemBuilder: (_, i) => MzDragHandle(
                          key: ValueKey(items[i]),
                          child: SizedBox(height: 40, child: Text(items[i])),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        );
        // Drag item 2 (y=100) down past item 4 (y=185).
        final g = await tester.startGesture(const Offset(200, 100));
        await g.moveTo(const Offset(200, 140));
        await tester.pump();
        await g.moveTo(const Offset(200, 185));
        await tester.pump();
        final gap = beforeGap!;
        expect(gap, greaterThan(2));
        // Insert 5 items at top (shifting old picked 2 -> 7, past gap!)
        // and 1 item right at gap so byBefore vs byAfter differ by 1.
        set(() {
          items = [
            'N0',
            'N1',
            'N2',
            'N3',
            'N4',
            ...items.sublist(0, gap),
            'SPLIT',
            ...items.sublist(gap),
          ];
          version++;
        });
        await tester.pump();
        await g.up();
        await tester.pumpAndSettle();
        expect(drop, isNotNull);
        // Old gap > old picked (2) stays anchored byBefore (after item
        // gap - 1, now at gap + 4) -> insertIndex == gap + 5.
        expect(drop!.insertIndex, gap + 5);
      },
    );

    testWidgets('P1-5: grid drag preview reflows across loose footers', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 400,
              height: 600,
              child: CustomScrollView(
                slivers: [
                  MzSliver.builder(
                    itemCount: 5,
                    layout: MzGridLayout.count(
                      crossAxisCount: 2,
                      mainAxisExtent: 50,
                    ),
                    itemKindBuilder: (i) => i == 2
                        ? const MzSliverItemKind.footer(level: 0, pinned: false)
                        : MzSliverItemKind.item,
                    reorder: MzReorderConfig(onReorder: (_) {}),
                    itemBuilder: (_, i) => MzDragHandle(
                      key: ValueKey('g$i'),
                      child: SizedBox(height: 50, child: Text('g$i')),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      final footerBefore = tester.getTopLeft(find.byKey(const ValueKey('g2')));
      final g = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('g1'))),
      );
      await g.moveTo(tester.getCenter(find.byKey(const ValueKey('g3'))));
      await tester.pumpAndSettle();
      final footerDuring = tester.getTopLeft(find.byKey(const ValueKey('g2')));
      await g.up();
      await tester.pumpAndSettle();
      expect(footerDuring, footerBefore);
    });

    testWidgets(
      'P1-6: RTL grid arrow-key Left/Right moves in physical direction',
      (tester) async {
        final nodes = List.generate(4, (i) => FocusNode(debugLabel: 'c$i'));
        addTearDown(() {
          for (final n in nodes) {
            n.dispose();
          }
        });
        await tester.pumpWidget(
          MaterialApp(
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: SizedBox(
                width: 400,
                height: 400,
                child: CustomScrollView(
                  slivers: [
                    MzSliver.builder(
                      itemCount: 4,
                      layout: MzGridLayout.count(
                        crossAxisCount: 4,
                        mainAxisExtent: 50,
                      ),
                      focus: const MzSliverFocus(arrowKeyTraversal: true),
                      pacing: MzMountPacing(
                        chunkedMountBudget: 1,
                        placeholderBuilder: (_, _) =>
                            const SizedBox(height: 50),
                      ),
                      itemBuilder: (_, i) => Focus(
                        focusNode: nodes[i],
                        autofocus: i == 0,
                        child: SizedBox(height: 50, child: Text('rtl$i')),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        expect(nodes[0].hasFocus, isTrue);
        // Cell 0 is rightmost (x=300..400). ArrowRight has no item to right.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        expect(nodes[1].hasFocus, isFalse);
        // ArrowLeft moves left to cell 1 (x=200..300).
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
        await tester.pump();
        expect(nodes[1].hasFocus, isTrue);
      },
    );

    testWidgets(
      'P2-1: layoutTransition ends active transition on null duration',
      (tester) async {
        var grid = false;
        AnimationStyle? transition = const AnimationStyle(
          duration: Duration(milliseconds: 300),
        );
        var tickerEnabled = true;
        late StateSetter set;
        await tester.pumpWidget(
          MaterialApp(
            home: StatefulBuilder(
              builder: (context, setState) {
                set = setState;
                return TickerMode(
                  enabled: tickerEnabled,
                  child: SizedBox(
                    width: 400,
                    height: 400,
                    child: CustomScrollView(
                      slivers: [
                        MzSliver.builder(
                          itemCount: 10,
                          itemExtent: 40,
                          layout: grid
                              ? MzGridLayout.count(
                                  crossAxisCount: 2,
                                  mainAxisExtent: 40,
                                )
                              : const MzListLayout(),
                          layoutTransition: transition,
                          itemBuilder: (_, i) => Text('t$i'),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        );
        set(() => grid = true);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        final render = tester.renderObject<RenderMzSliver>(
          find.byType(MzSliver),
        );
        expect(render.transitionActive, isTrue);

        set(() {
          tickerEnabled = false;
          transition = null;
        });
        await tester.pump();
        expect(render.transitionActive, isFalse);
      },
    );

    testWidgets(
      'P2-2: top-level pinned footer pins at scroll 0 with lazy builders',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: SizedBox(
              width: 400,
              height: 400,
              child: CustomScrollView(
                slivers: [
                  MzSliver.builder(
                    itemCount: 51,
                    itemExtent: 40,
                    itemKindBuilder: (i) => i == 50
                        ? const MzSliverItemKind.footer(level: 0)
                        : MzSliverItemKind.item,
                    itemSectionBuilder: (_) => -1,
                    itemSectionEndBuilder: (_) => -1,
                    itemBuilder: (_, i) =>
                        Text(i == 50 ? 'top-footer' : 'row-$i'),
                  ),
                ],
              ),
            ),
          ),
        );
        expect(find.text('top-footer'), findsOneWidget);
      },
    );
  });

  group('Blind QA Round 3 regressions', () {
    testWidgets(
      'P0-1: itemReuse changing reuseKey on AutomaticKeepAlive item does not '
      'crash',
      (tester) async {
        var items = [('R0', 'text', false), ('R1', 'video', true)];
        late StateSetter rebuild;
        await tester.pumpWidget(
          MaterialApp(
            home: StatefulBuilder(
              builder: (_, setState) {
                rebuild = setState;
                return SizedBox(
                  width: 300,
                  height: 300,
                  child: CustomScrollView(
                    slivers: [
                      MzSliver.builder(
                        itemCount: items.length,
                        itemExtent: 50,
                        itemReuse: MzSliverItemReuse(
                          reuseKeyOf: (i) => items[i].$2,
                        ),
                        itemBuilder: (_, i) => _KeepAliveRow(
                          key: ValueKey(items[i].$1),
                          label: items[i].$1,
                          keepAlive: items[i].$3,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        );
        rebuild(() => items = [items[1]]);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('R1'), findsOneWidget);
      },
    );

    testWidgets(
      'P0-2: ghost drag with GlobalKey & addRepaintBoundaries:false does not '
      'throw Duplicate GlobalKey',
      (tester) async {
        final itemKey = GlobalKey();
        await tester.pumpWidget(
          MaterialApp(
            home: SizedBox(
              width: 300,
              height: 400,
              child: CustomScrollView(
                slivers: [
                  MzSliver.builder(
                    itemCount: 5,
                    itemExtent: 50,
                    addRepaintBoundaries: false,
                    reorder: MzReorderConfig(
                      dragSourceMode: MzDragSourceMode.ghost,
                      onReorder: (_) {},
                    ),
                    itemBuilder: (_, i) => MzDragHandle(
                      child: SizedBox(
                        key: i == 0 ? itemKey : null,
                        height: 50,
                        child: Text('G$i'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        final g = await tester.startGesture(tester.getCenter(find.text('G0')));
        await tester.pump();
        await g.moveBy(const Offset(0, 30));
        await tester.pump();
        expect(tester.takeException(), isNull);
        await g.up();
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'P0-3: MzReorderSemanticActions listener calling ancestor setState '
      'does not throw during build',
      (tester) async {
        final handle = tester.ensureSemantics();
        var count = 3;
        var actionCount = 0;
        ValueListenable<Map<CustomSemanticsAction, VoidCallback>>? subscribed;
        late StateSetter rebuild;
        void listener() {
          rebuild(() => actionCount = subscribed?.value.length ?? 0);
        }

        addTearDown(() => subscribed?.removeListener(listener));
        await tester.pumpWidget(
          MaterialApp(
            home: StatefulBuilder(
              builder: (_, setState) {
                rebuild = setState;
                return SizedBox(
                  width: 300,
                  height: 300,
                  child: CustomScrollView(
                    slivers: [
                      MzSliver.builder(
                        itemCount: count,
                        itemExtent: 50,
                        reorder: MzReorderConfig(
                          semanticActionsOnChild: true,
                          onReorder: (_) {},
                        ),
                        itemBuilder: (context, i) {
                          if (i == 0 && subscribed == null) {
                            subscribed = MzReorderSemanticActions.maybeOf(
                              context,
                            );
                            subscribed?.addListener(listener);
                          }
                          return Text('A$i-$actionCount');
                        },
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        );
        // Shrink count to 1 so item 0 loses Move down / Move to end.
        rebuild(() => count = 1);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(actionCount, 0);
        handle.dispose();
      },
    );

    testWidgets('P0-4: moveSection works on off-screen unread lazy section', (
      tester,
    ) async {
      final sliverKey = GlobalKey<MzSliverState>();
      MzReorderDrop? committed;
      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox(
            width: 300,
            height: 300,
            child: CustomScrollView(
              scrollCacheExtent: const ScrollCacheExtent.pixels(0),
              slivers: [
                MzSliver.builder(
                  key: sliverKey,
                  itemCount: 200,
                  itemExtent: 40,
                  itemKindBuilder: (i) => i % 4 == 0
                      ? const MzSliverItemKind.header(level: 0)
                      : MzSliverItemKind.item,
                  itemSectionBuilder: (i) => i % 4 == 0 ? -1 : (i ~/ 4) * 4,
                  reorder: MzReorderConfig(onReorder: (d) => committed = d),
                  itemBuilder: (_, i) =>
                      SizedBox(height: 40, child: Text('$i')),
                ),
              ],
            ),
          ),
        ),
      );
      sliverKey.currentState!.moveSection(160, 0);
      expect(committed, isNotNull);
      expect(committed!.fromIndex, 160);
      expect(committed!.toIndex, 0);
      expect(committed!.indices, [160, 161, 162, 163]);
    });

    testWidgets(
      'P1-1: lazy itemSectionBuilder keeps mounted header kind after mutation',
      (tester) async {
        final sliverKey = GlobalKey<MzSliverState>();
        var items = [
          ('H0', true),
          ('A0', false),
          ('A1', false),
          ('A2', false),
          ('H1', true),
          ('B0', false),
          ('B1', false),
          ('H2', true),
          ('C0', false),
        ];
        late StateSetter rebuild;
        await tester.pumpWidget(
          MaterialApp(
            home: StatefulBuilder(
              builder: (_, setState) {
                rebuild = setState;
                return SizedBox(
                  width: 300,
                  height: 500,
                  child: CustomScrollView(
                    slivers: [
                      MzSliver.builder(
                        key: sliverKey,
                        itemCount: items.length,
                        itemExtent: 40,
                        findChildIndexCallback: (key) {
                          final id = (key as ValueKey<String>).value;
                          final i = items.indexWhere((e) => e.$1 == id);
                          return i < 0 ? null : i;
                        },
                        itemKindBuilder: (i) => items[i].$2
                            ? const MzSliverItemKind.header(level: 0)
                            : MzSliverItemKind.item,
                        itemSectionBuilder: (i) {
                          if (items[i].$2) return -1;
                          for (var j = i - 1; j >= 0; j--) {
                            if (items[j].$2) return j;
                          }
                          return -1;
                        },
                        reorder: MzReorderConfig(onReorder: (_) {}),
                        itemBuilder: (_, i) => MzDragHandle(
                          key: ValueKey(items[i].$1),
                          child: SizedBox(height: 40, child: Text(items[i].$1)),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        );
        rebuild(() => items = [...items, ('C1', false)]);
        await tester.pumpAndSettle();
        final g = await tester.startGesture(tester.getCenter(find.text('H0')));
        await tester.pump();
        await g.moveBy(const Offset(0, 20));
        await tester.pump();
        expect(sliverKey.currentState!.dragIndices, [0, 1, 2, 3]);
        await g.cancel();
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'P1-2: MzMasonryLayout firstItemIntersecting stays valid after jump & '
      'growth',
      (tester) async {
        final ctrl = ScrollController();
        addTearDown(ctrl.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: SizedBox(
              width: 400,
              height: 400,
              child: CustomScrollView(
                controller: ctrl,
                scrollCacheExtent: const ScrollCacheExtent.pixels(200),
                slivers: [
                  MzSliver.builder(
                    itemCount: 200,
                    layout: MzMasonryLayout.count(
                      crossAxisCount: 2,
                      estimatedItemExtent: 50,
                    ),
                    itemBuilder: (_, i) =>
                        SizedBox(height: i == 41 ? 90 : 50, child: Text('M$i')),
                  ),
                ],
              ),
            ),
          ),
        );
        ctrl.jumpTo(1070);
        await tester.pump();
        final render = tester.renderObject<RenderMzSliver>(
          find.byType(MzSliver),
        );
        expect(
          render.firstItemIntersecting(ctrl.offset),
          lessThanOrEqualTo(41),
        );
      },
    );

    test('P1-3: MzMasonryLayout firstIntersecting/lastIntersecting never miss '
        'items across absorb + reflow + deferred placement (200 trials)', () {
      const constraints = SliverConstraints(
        axisDirection: AxisDirection.down,
        growthDirection: GrowthDirection.forward,
        userScrollDirection: ScrollDirection.idle,
        scrollOffset: 0,
        precedingScrollExtent: 0,
        overlap: 0,
        remainingPaintExtent: 400,
        crossAxisExtent: 300,
        crossAxisDirection: AxisDirection.right,
        viewportMainAxisExtent: 400,
        remainingCacheExtent: 400,
        cacheOrigin: 0,
      );
      final rng = math.Random(42);
      for (var trial = 0; trial < 200; trial++) {
        final n = 15 + rng.nextInt(25);
        final cols = 2 + rng.nextInt(3);
        final est = 20.0 + rng.nextInt(30);
        final layout = MzMasonryLayout.count(
          crossAxisCount: cols,
          estimatedItemExtent: est,
        );
        final extents = List<double>.filled(n, est);
        final sink = MzItemExtents();
        final source = _FakeExtentSource(extents);
        sink
          ..index = MzSliverIndex.compileKinds(
            itemCount: n,
            kindAt: (_) => MzSliverItemKind.item,
          )
          ..resetRows(n)
          ..totalExtent = layout.computeLayout(
            constraints: constraints,
            textDirection: TextDirection.ltr,
            itemCount: n,
            items: source,
            sink: sink,
          );
        for (var step = 0; step < 8; step++) {
          // Pick kept rows near a window, then mutate items above & in it.
          final winStart = rng.nextInt(n);
          final winEnd = math.min(n, winStart + 5);
          sink.keptRows
            ..clear()
            ..addAll([for (var i = winStart; i < winEnd; i++) i]);
          final changes = <int, double>{};
          final count = 1 + rng.nextInt(4);
          for (var c = 0; c < count; c++) {
            final idx = rng.nextInt(n);
            final nextH = 10.0 + rng.nextInt(90);
            extents[idx] = nextH;
            changes[idx] = nextH;
            sink.record(idx, nextH);
          }
          layout.applyExtentChanges(
            extents: changes,
            constraints: constraints,
            textDirection: TextDirection.ltr,
            itemCount: n,
            items: source,
            sink: sink,
          );
          final a = rng.nextDouble() * sink.totalExtent;
          final b = a + 20 + rng.nextDouble() * 120;
          final first = sink.firstIntersecting(a, n, monotonic: false);
          final last = sink.lastIntersecting(b, n);
          for (var i = 0; i < n; i++) {
            final top = sink.offsetAt(i);
            final bottom = top + sink.extentAt(i);
            if (bottom > a && top < b) {
              expect(
                i >= first && i <= last,
                isTrue,
                reason:
                    'trial=$trial step=$step item $i [$top..$bottom] '
                    'missed by [$first..$last] for [$a..$b]',
              );
            }
          }
        }
      }
    });

    testWidgets(
      'P1-4: centered CustomScrollView reverse-growth sliver respects '
      'paintAxisDirection for padding, Alt+Arrow reorder & ArrowUp focus',
      (tester) async {
        final centerKey = UniqueKey();
        final moved = <(int, int)>[];
        final focusNodes = [FocusNode(), FocusNode(), FocusNode()];
        addTearDown(() {
          for (final n in focusNodes) {
            n.dispose();
          }
        });
        await tester.pumpWidget(
          MaterialApp(
            home: SizedBox(
              width: 300,
              height: 600,
              child: CustomScrollView(
                center: centerKey,
                anchor: 0.5,
                slivers: [
                  MzSliver.builder(
                    itemCount: 3,
                    itemExtent: 50,
                    layout: const MzListLayout(
                      padding: EdgeInsets.only(top: 40),
                    ),
                    reorder: MzReorderConfig(
                      onReorder: (d) => moved.add((d.fromIndex, d.toIndex)),
                    ),
                    itemBuilder: (_, i) => Focus(
                      focusNode: focusNodes[i],
                      child: SizedBox(height: 50, child: Text('R$i')),
                    ),
                  ),
                  SliverToBoxAdapter(
                    key: centerKey,
                    child: const SizedBox(height: 50, child: Text('CENTER')),
                  ),
                ],
              ),
            ),
          ),
        );
        // Padding.top=40 is at the physical TOP (above R2), NOT between R0 &
        // CENTER! R0's bottom touches CENTER's top at y=300.
        expect(tester.getBottomLeft(find.text('R0')).dy, closeTo(300.0, 0.5));
        // Focus R1, press ArrowUp -> visually UP goes to R2!
        focusNodes[1].requestFocus();
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await tester.pump();
        expect(focusNodes[2].hasFocus, isTrue);

        // Focus R1, Alt+ArrowUp -> visually UP moves R1 toward index 2!
        focusNodes[1].requestFocus();
        await tester.pump();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
        await tester.pump();
        expect(moved.single, (1, 2));
      },
    );

    testWidgets(
      'P1-5: top-level pinned footer pins when earlier level-0 sections have '
      'pinned footers',
      (tester) async {
        // Items 0..5: section 0 (header 0, items 1..4, footer 5)
        // Items 6..11: section 1 (header 6, items 7..10, footer 11)
        // Items 12..20: loose items, item 21: top-level pinned footer
        // Start with loose items 0..7 so section 0 starts below viewport.
        await tester.pumpWidget(
          MaterialApp(
            home: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 300,
                height: 300,
                child: CustomScrollView(
                  slivers: [
                    MzSliver.builder(
                      itemCount: 22,
                      itemExtent: 50,
                      itemKindBuilder: (i) {
                        if (i == 8 || i == 14) {
                          return const MzSliverItemKind.header(level: 0);
                        }
                        if (i == 13 || i == 19 || i == 21) {
                          return const MzSliverItemKind.footer(level: 0);
                        }
                        return MzSliverItemKind.item;
                      },
                      itemBuilder: (_, i) =>
                          SizedBox(height: 50, child: Text('$i')),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        final render = tester.renderObject<RenderMzSliver>(
          find.byType(MzSliver),
        );
        expect(render.activeFooterByDepth[0], 21);
      },
    );

    testWidgets(
      'P1-6: revealIndex on top-level item after closed pinned section leaves '
      'no phantom pinned-header gap',
      (tester) async {
        final sliverKey = GlobalKey<MzSliverState>();
        await tester.pumpWidget(
          MaterialApp(
            home: SizedBox(
              width: 300,
              height: 300,
              child: CustomScrollView(
                slivers: [
                  MzSliver.builder(
                    key: sliverKey,
                    itemCount: 30,
                    itemExtent: 50,
                    itemKindBuilder: (i) {
                      if (i == 0) {
                        return const MzSliverItemKind.header(level: 0);
                      }
                      if (i == 10) {
                        return const MzSliverItemKind.footer(level: 0);
                      }
                      if (i > 10) {
                        return const MzSliverItemKind.itemAt(0);
                      }
                      return MzSliverItemKind.item;
                    },
                    itemBuilder: (_, i) =>
                        SizedBox(height: 50, child: Text('I$i')),
                  ),
                ],
              ),
            ),
          ),
        );
        final future = sliverKey.currentState!.revealIndex(15, alignment: 0);
        await tester.pumpAndSettle();
        await future;
        expect(tester.getTopLeft(find.text('I15')).dy, closeTo(0.0, 0.5));
      },
    );

    testWidgets(
      'P1-7: MzExtentEasing does not snap scroll backward when scrolling into '
      'a trailing sibling sliver',
      (tester) async {
        final ctrl = ScrollController();
        addTearDown(ctrl.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: SizedBox(
              width: 300,
              height: 400,
              child: CustomScrollView(
                controller: ctrl,
                slivers: [
                  MzSliver.builder(
                    itemCount: 48,
                    layout: const MzListLayout(estimatedItemExtent: 60),
                    extentEasing: const MzExtentEasing(),
                    itemBuilder: (_, i) =>
                        SizedBox(height: 50, child: Text('E$i')),
                  ),
                  const SliverToBoxAdapter(
                    child: SizedBox(height: 500, child: Text('TRAILING')),
                  ),
                ],
              ),
            ),
          ),
        );
        // Scroll smoothly near end, then past trueTotal (2400) into trailing.
        ctrl.jumpTo(1900);
        await tester.pump();
        ctrl.jumpTo(2015);
        await tester.pump();
        expect(ctrl.offset, greaterThanOrEqualTo(2015.0));
      },
    );

    testWidgets(
      'P1-8: toggling semanticActionsOnChild with same delegate updates '
      'mounted items',
      (tester) async {
        final handle = tester.ensureSemantics();
        ValueListenable<Map<CustomSemanticsAction, VoidCallback>>? actions;
        final delegate = MzSliverChildBuilderDelegate(
          builder: (context, i) {
            if (i == 0) {
              actions = MzReorderSemanticActions.maybeOf(context);
            }
            return SizedBox(height: 50, child: Text('S$i'));
          },
          childCount: 3,
          itemExtent: 50,
        );
        Widget buildHost({required bool onChild}) => MaterialApp(
          home: SizedBox(
            width: 300,
            height: 300,
            child: CustomScrollView(
              slivers: [
                MzSliver(
                  delegate: delegate,
                  reorder: MzReorderConfig(
                    semanticActionsOnChild: onChild,
                    onReorder: (_) {},
                  ),
                ),
              ],
            ),
          ),
        );
        await tester.pumpWidget(buildHost(onChild: false));
        expect(actions!.value, isEmpty);
        await tester.pumpWidget(buildHost(onChild: true));
        await tester.pump();
        expect(actions!.value.length, greaterThan(0));
        handle.dispose();
      },
    );

    test(
      'P2-1: const MzMountPacing(mountTimeBudget: ...) compiles as const',
      () {
        const pacing = MzMountPacing(
          mountTimeBudget: Duration(milliseconds: 4),
        );
        expect(pacing.mountTimeBudget, const Duration(milliseconds: 4));
      },
    );

    testWidgets(
      'P2-2: MzGridLayout with innerCross == 0 gives loose header full cross '
      'span',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 200,
                height: 400,
                child: CustomScrollView(
                  slivers: [
                    MzSliver.builder(
                      itemCount: 3,
                      layout: MzGridLayout.count(
                        crossAxisCount: 2,
                        padding: const EdgeInsets.symmetric(horizontal: 120),
                      ),
                      itemKindBuilder: (i) => i == 0
                          ? const MzSliverItemKind.header(
                              level: 0,
                              pinned: false,
                            )
                          : MzSliverItemKind.item,
                      itemBuilder: (_, i) =>
                          SizedBox(height: 40, child: Text('L$i')),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        final render = tester.renderObject<RenderMzSliver>(
          find.byType(MzSliver),
        );
        expect(render.items.crossOffsetOf(0), 0.0);
        expect(render.items.crossExtentOf(0), 200.0);
      },
    );

    testWidgets(
      'P2-3: MzSectionSpacing.afterHeader does not add space on empty section',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: SizedBox(
              width: 300,
              height: 400,
              child: CustomScrollView(
                slivers: [
                  MzSliver.builder(
                    itemCount: 3,
                    itemExtent: 40,
                    itemKindBuilder: (i) => i == 0 || i == 1
                        ? const MzSliverItemKind.header(level: 0, pinned: false)
                        : MzSliverItemKind.item,
                    sectionSpacing: const MzSectionSpacing(
                      afterHeader: 20,
                      after: 10,
                    ),
                    itemBuilder: (_, i) =>
                        SizedBox(height: 40, child: Text('H$i')),
                  ),
                ],
              ),
            ),
          ),
        );
        final render = tester.renderObject<RenderMzSliver>(
          find.byType(MzSliver),
        );
        // Header 0 at [0..40], empty section -> gap to header 1 is after=10.
        expect(render.items.offsetAt(1) - 40.0, closeTo(10.0, 0.01));
      },
    );
  });

  group('Blind QA Round 4 regressions', () {
    testWidgets(
      'P0-1: animated revealIndex does not crash NotificationListener calling '
      'setState',
      (tester) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        final sliverKey = GlobalKey<MzSliverState>();
        var scrolling = false;
        late StateSetter update;
        await tester.pumpWidget(
          MaterialApp(
            home: StatefulBuilder(
              builder: (context, setState) {
                update = setState;
                return NotificationListener<ScrollStartNotification>(
                  onNotification: (_) {
                    update(() => scrolling = true);
                    return false;
                  },
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: SizedBox(
                      width: 300,
                      height: 300,
                      child: CustomScrollView(
                        controller: controller,
                        slivers: [
                          MzSliver.builder(
                            key: sliverKey,
                            itemCount: 100,
                            itemExtent: 50,
                            itemBuilder: (_, i) =>
                                SizedBox(height: 50, child: Text('R$i')),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        );
        await tester.pump();
        final done = sliverKey.currentState!.revealIndex(
          50,
          duration: const Duration(milliseconds: 200),
        );
        await tester.pumpAndSettle();
        await done;
        expect(tester.takeException(), isNull);
        expect(scrolling, isTrue);
        expect(find.text('R50'), findsOneWidget);
      },
    );

    testWidgets(
      'P0-2: MzFocusHandOff does not mount whole list when mounts budget is '
      'negative',
      (tester) async {
        var items = List<int>.generate(500, (i) => i);
        final controller = ScrollController();
        addTearDown(controller.dispose);
        final focusNode = FocusNode();
        addTearDown(focusNode.dispose);
        var viewportHeight = 200.0;
        var buildCount = 0;
        late StateSetter update;
        await tester.pumpWidget(
          MaterialApp(
            home: StatefulBuilder(
              builder: (context, setState) {
                update = setState;
                return Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: 300,
                    height: viewportHeight,
                    child: CustomScrollView(
                      controller: controller,
                      scrollCacheExtent: const ScrollCacheExtent.pixels(0),
                      slivers: [
                        MzSliver.builder(
                          itemCount: items.length,
                          itemExtentBuilder: (i) =>
                              (i >= 1 && i <= 5) ? 0.0 : 50.0,
                          findChildIndexCallback: (key) {
                            final idx = items.indexOf(
                              (key as ValueKey<int>).value,
                            );
                            return idx < 0 ? null : idx;
                          },
                          itemBuilder: (_, i) {
                            buildCount++;
                            final id = items[i];
                            if (id == 6) {
                              return _KeepAliveFocusRow(
                                key: ValueKey(id),
                                node: focusNode,
                                child: const SizedBox(
                                  height: 50,
                                  child: Text('Focused 6'),
                                ),
                              );
                            }
                            return SizedBox(
                              key: ValueKey(id),
                              height: (i >= 1 && i <= 5) ? 0.0 : 50.0,
                              child: Text('Row $id'),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        );
        await tester.pump();
        focusNode.requestFocus();
        await tester.pump();
        controller.jumpTo(50);
        await tester.pump();
        update(() => viewportHeight = 0);
        await tester.pump();
        buildCount = 0;
        update(() => items = items.where((id) => id != 6).toList());
        await tester.pump();
        expect(buildCount, lessThan(50));
      },
    );

    testWidgets(
      'P0-3: masonry _reestimate finishes deferred placement before keptRows',
      (tester) async {
        final heights = List<double>.generate(
          60,
          (i) => (i == 2 || i == 3) ? 800.0 : 100.0,
        );
        final controller = ScrollController(initialScrollOffset: 1200);
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 400,
                height: 400,
                child: CustomScrollView(
                  controller: controller,
                  scrollCacheExtent: const ScrollCacheExtent.pixels(200),
                  slivers: [
                    MzSliver.builder(
                      itemCount: heights.length,
                      layout: MzMasonryLayout.count(crossAxisCount: 2),
                      itemBuilder: (_, i) =>
                          SizedBox(height: heights[i], child: Text('item $i')),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        controller.jumpTo(600);
        await tester.pump();
        final render = tester.renderObject<RenderMzSliver>(
          find.byType(MzSliver),
        );
        controller.jumpTo(300);
        await tester.pump();
        final (off8, _, _, _) = render.debugItemLayout(8);
        final (off9, _, _, _) = render.debugItemLayout(9);
        expect(off9, greaterThanOrEqualTo(off8 - 0.01));
      },
    );

    testWidgets(
      'P1-1: 0-height first item does not defeat virtualization on frame 1',
      (tester) async {
        var built = 0;
        await tester.pumpWidget(
          MaterialApp(
            home: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 300,
                height: 300,
                child: CustomScrollView(
                  slivers: [
                    MzSliver.builder(
                      itemCount: 500,
                      itemBuilder: (_, i) {
                        built++;
                        if (i == 0) return const SizedBox.shrink();
                        return SizedBox(height: 50, child: Text('Row $i'));
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(built, lessThan(50));
      },
    );

    testWidgets(
      'P1-2: reorder drop target stays accurate after scroll in centered '
      'CustomScrollView',
      (tester) async {
        final centerKey = GlobalKey();
        final controller = ScrollController(initialScrollOffset: -350);
        addTearDown(controller.dispose);
        MzReorderDrop? drop;
        await tester.pumpWidget(
          MaterialApp(
            home: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 300,
                height: 400,
                child: CustomScrollView(
                  controller: controller,
                  center: centerKey,
                  slivers: [
                    MzSliver.builder(
                      itemCount: 15,
                      itemExtent: 50,
                      reorder: MzReorderConfig(onReorder: (d) => drop = d),
                      itemBuilder: (_, i) => MzDragHandle(
                        child: SizedBox(
                          height: 50,
                          child: Center(child: Text('Rev $i')),
                        ),
                      ),
                    ),
                    SliverList(
                      key: centerKey,
                      delegate: SliverChildBuilderDelegate(
                        (_, i) => SizedBox(height: 50, child: Text('Fwd $i')),
                        childCount: 15,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        final start = tester.getCenter(find.text('Rev 4'));
        final g = await tester.startGesture(
          start,
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump(const Duration(milliseconds: 20));
        await g.moveBy(const Offset(0, -10));
        await tester.pump();
        controller.jumpTo(controller.offset + 20);
        await tester.pump();
        final rev5Center = tester.getCenter(find.text('Rev 5'));
        // Place the proxy's leading edge cleanly inside Rev 5's upper half
        // (center + 10 -> proxy [40, 90], leading edge 40 in Rev 5's [30, 55])
        // -> must land right after Rev 5 (toIndex == 5), not overshoot to 6
        // when _followScroll shifts the cache in the wrong direction.
        await g.moveTo(rev5Center + const Offset(0, 10));
        await tester.pump(const Duration(milliseconds: 50));
        await g.up();
        await tester.pumpAndSettle();
        expect(drop, isNotNull);
        expect(drop!.toIndex, 5);
      },
    );

    testWidgets('P1-3: lazy index pins trailing top-level footer when starting '
        'mid-section', (tester) async {
      MzSliverItemKind kindOf(int i) => switch (i) {
        0 => const MzSliverItemKind.header(level: 0),
        99 => const MzSliverItemKind.footer(level: 0),
        _ => MzSliverItemKind.item,
      };
      int? sectionOf(int i) => (i > 0 && i < 80) ? 0 : null;
      int? sectionEndOf(int i) => i == 0 ? 80 : null;
      final controller = ScrollController(initialScrollOffset: 1500);
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              height: 300,
              child: CustomScrollView(
                controller: controller,
                slivers: [
                  MzSliver.builder(
                    itemCount: 100,
                    itemExtent: 50,
                    itemKindBuilder: kindOf,
                    itemSectionBuilder: sectionOf,
                    itemSectionEndBuilder: sectionEndOf,
                    itemBuilder: (_, i) => SizedBox(
                      height: 50,
                      child: Text(i == 99 ? 'TopFooter' : 'Row $i'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Row 0'), findsOneWidget);
      expect(find.text('TopFooter'), findsOneWidget);
    });

    testWidgets(
      'P1-4: itemAt(level) with held dataVersion keeps O(shown) update fast '
      'path',
      (tester) async {
        const n = 5000;
        var kindCalls = 0;
        var tick = 0;
        late StateSetter update;
        await tester.pumpWidget(
          MaterialApp(
            home: StatefulBuilder(
              builder: (context, setState) {
                update = setState;
                return Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: 300,
                    height: 300,
                    child: CustomScrollView(
                      slivers: [
                        MzSliver.builder(
                          itemCount: n,
                          itemExtent: 50,
                          dataVersion: 1,
                          itemKindBuilder: (i) {
                            kindCalls++;
                            return i == 0
                                ? const MzSliverItemKind.header(level: 0)
                                : const MzSliverItemKind.itemAt(0);
                          },
                          itemBuilder: (_, i) =>
                              SizedBox(height: 50, child: Text('R$i t$tick')),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        );
        await tester.pump();
        kindCalls = 0;
        update(() => tick++);
        await tester.pump();
        expect(kindCalls, lessThan(100));
      },
    );
  });

  group('Blind QA Round 5 regressions', () {
    testWidgets(
      'P0-1: lazy section drag preserves full section on mid-drag prepend',
      (tester) async {
        final key = GlobalKey<MzSliverState>();
        final drops = <MzReorderDrop>[];
        var ids = List.generate(300, (i) => 'id_$i');
        var headers = {0, 100, 200};
        late StateSetter setOuterState;

        int sectionOf(int i) {
          if (headers.contains(i)) return -1;
          var best = -1;
          for (final h in headers) {
            if (h < i && h > best) best = h;
          }
          return best;
        }

        await tester.pumpWidget(
          MaterialApp(
            home: StatefulBuilder(
              builder: (_, setState) {
                setOuterState = setState;
                return SizedBox(
                  width: 400,
                  height: 300,
                  child: CustomScrollView(
                    slivers: [
                      MzSliver.builder(
                        key: key,
                        itemCount: ids.length,
                        itemExtent: 40,
                        itemKindBuilder: (i) => headers.contains(i)
                            ? const MzSliverItemKind.header(level: 0)
                            : MzSliverItemKind.item,
                        itemSectionBuilder: sectionOf,
                        itemSectionEndBuilder: (_) => -1,
                        findChildIndexCallback: (k) => k is ValueKey<String>
                            ? switch (ids.indexOf(k.value)) {
                                final idx when idx >= 0 => idx,
                                _ => null,
                              }
                            : null,
                        reorder: MzReorderConfig(onReorder: drops.add),
                        itemBuilder: (_, i) => MzDragHandle(
                          key: ValueKey(ids[i]),
                          child: SizedBox(height: 40, child: Text(ids[i])),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        final g = await tester.startGesture(
          tester.getCenter(find.text('id_0')),
        );
        await g.moveBy(const Offset(0, 25));
        await tester.pump();
        expect(key.currentState!.dragIndices!.length, 100);

        setOuterState(() {
          ids = [...List.generate(50, (i) => 'pre_$i'), ...ids];
          headers = {50, 150, 250};
        });
        await tester.pump();

        final afterDragIndices = key.currentState!.dragIndices;
        await g.up();
        await tester.pumpAndSettle();
        expect(afterDragIndices?.length, 100);
      },
    );

    testWidgets(
      'P1-1: animated revealIndex lands on target when later items measure '
      'shorter than earlier items',
      (tester) async {
        final key = GlobalKey<MzSliverState>();
        final controller = ScrollController();
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: SizedBox(
              width: 400,
              height: 300,
              child: CustomScrollView(
                controller: controller,
                physics: const ClampingScrollPhysics(),
                slivers: [
                  MzSliver.builder(
                    key: key,
                    itemCount: 100,
                    itemBuilder: (_, i) => SizedBox(
                      key: ValueKey(i),
                      height: i < 16 ? 100.0 : 20.0,
                      child: Text('row $i'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final fut = key.currentState!.revealIndex(
          50,
          duration: const Duration(milliseconds: 300),
        );
        await tester.pumpAndSettle();
        await fut;

        expect(find.text('row 50'), findsOneWidget);
      },
    );

    testWidgets(
      'P1-2: Alt+Down on lazy section finds unread next section boundary',
      (tester) async {
        final drops = <MzReorderDrop>[];
        final focus0 = FocusNode();
        addTearDown(focus0.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: SizedBox(
              width: 400,
              height: 300,
              child: CustomScrollView(
                slivers: [
                  MzSliver.builder(
                    itemCount: 300,
                    itemExtent: 40,
                    itemKindBuilder: (i) => i % 100 == 0
                        ? const MzSliverItemKind.header(level: 0)
                        : MzSliverItemKind.item,
                    itemSectionBuilder: (i) =>
                        i % 100 == 0 ? -1 : (i ~/ 100) * 100,
                    itemSectionEndBuilder: (_) => -1,
                    reorder: MzReorderConfig(onReorder: drops.add),
                    itemBuilder: (_, i) => Focus(
                      key: ValueKey(i),
                      focusNode: i == 0 ? focus0 : null,
                      child: SizedBox(height: 40, child: Text('row $i')),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        focus0.requestFocus();
        await tester.pumpAndSettle();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
        await tester.pumpAndSettle();

        expect(drops, hasLength(1));
        expect(drops.single.toIndex, 100);
      },
    );

    testWidgets(
      'P1-3: _measureSample does not record placeholder height as real extent',
      (tester) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: SizedBox(
              width: 400,
              height: 300,
              child: CustomScrollView(
                controller: controller,
                slivers: [
                  MzSliver.builder(
                    itemCount: 25,
                    pacing: MzMountPacing(
                      chunkedMountBudget: 1,
                      placeholderBuilder: (_, i) =>
                          SizedBox(height: 500, child: Text('ph $i')),
                    ),
                    itemBuilder: (_, i) => SizedBox(
                      key: ValueKey(i),
                      height: i == 0 ? 0.0 : 40.0,
                      child: Text('row $i'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );

        expect(controller.position.maxScrollExtent, lessThan(5000));
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'P1-4: currentDrop and currentTarget are null at no-op trailing gap of '
      'contiguous multi-item dragSetOf',
      (tester) async {
        final key = GlobalKey<MzSliverState>();
        final drops = <MzReorderDrop>[];

        await tester.pumpWidget(
          MaterialApp(
            home: SizedBox(
              width: 400,
              height: 400,
              child: CustomScrollView(
                slivers: [
                  MzSliver.builder(
                    key: key,
                    itemCount: 6,
                    itemExtent: 50,
                    itemBuilder: (_, i) => MzDragHandle(
                      key: ValueKey(i),
                      child: SizedBox(height: 50, child: Text('row $i')),
                    ),
                    reorder: MzReorderConfig(
                      dragSetOf: (_) => [0, 1],
                      onReorder: drops.add,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final start = tester.getCenter(find.text('row 0'));
        final g = await tester.startGesture(start);
        await g.moveTo(start + const Offset(0, 45));
        await tester.pumpAndSettle();

        expect(key.currentState!.insertIndex, 2);
        final current = key.currentState!.currentDrop;
        final target = key.currentState!.currentTarget;
        await g.up();
        await tester.pumpAndSettle();

        expect(drops, isEmpty);
        expect(current, isNull);
        expect(target, isNull);
      },
    );

    testWidgets(
      'P1-5: mid-drag MzReorderConfig updates sync dragSourceMode and '
      'dropIndicator to reorderPaint',
      (tester) async {
        var displace = true;
        var mode = MzDragSourceMode.hidden;
        late StateSetter setOuterState;

        await tester.pumpWidget(
          MaterialApp(
            home: StatefulBuilder(
              builder: (_, setState) {
                setOuterState = setState;
                return SizedBox(
                  width: 400,
                  height: 300,
                  child: CustomScrollView(
                    slivers: [
                      MzSliver.builder(
                        itemCount: 8,
                        itemExtent: 40,
                        itemBuilder: (_, i) => MzDragHandle(
                          key: ValueKey(i),
                          child: SizedBox(height: 40, child: Text('row $i')),
                        ),
                        reorder: MzReorderConfig(
                          dragSourceMode: mode,
                          motion: MzReorderMotion(displaceDuringDrag: displace),
                          onReorder: (_) {},
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        final g = await tester.startGesture(
          tester.getCenter(find.text('row 0')),
        );
        await g.moveBy(const Offset(0, 90));
        await tester.pumpAndSettle();

        setOuterState(() {
          displace = false;
          mode = MzDragSourceMode.ghost;
        });
        await tester.pumpAndSettle();

        final sliverRo = tester.renderObject<RenderMzSliver>(
          find.byType(MzSliver),
        );
        expect(sliverRo.reorderPaint!.dropIndicator, isNotNull);
        expect(sliverRo.reorderPaint!.dragSourceMode, MzDragSourceMode.ghost);

        await g.up();
        await tester.pumpAndSettle();
      },
    );
  });

  group('Blind QA Round 6 regressions', () {
    testWidgets(
      'P1-1: _layoutPinned clears layoutDeferred on promoted pinned header',
      (tester) async {
        var headerAt8 = false;
        var width = 400.0;
        late StateSetter rebuild;

        await tester.pumpWidget(
          MaterialApp(
            home: StatefulBuilder(
              builder: (context, setState) {
                rebuild = setState;
                return Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: width,
                    height: 300,
                    child: CustomScrollView(
                      slivers: [
                        MzSliver.builder(
                          itemCount: 30,
                          itemKindBuilder: (i) => headerAt8 && i == 8
                              ? const MzSliverItemKind.header(level: 0)
                              : MzSliverItemKind.item,
                          itemBuilder: (context, i) => Container(
                            height: 50,
                            color: i == 8 ? Colors.red : Colors.blue,
                            child: Text('Item $i'),
                          ),
                          layout: const MzListLayout(itemExtent: 50),
                          pacing: const MzMountPacing(chunkedMountBudget: 1),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        final renderSliver = tester.renderObject<RenderMzSliver>(
          find.byType(MzSliver),
        );
        rebuild(() => width = 450);
        await tester.pump();
        rebuild(() => headerAt8 = true);
        await tester.pump();
        tester
            .state<ScrollableState>(find.byType(Scrollable))
            .position
            .jumpTo(450);
        await tester.pump();

        final pinnedChild8 = renderSliver.itemChildren[8]!;
        expect(renderSliver.paintsChild(pinnedChild8), isTrue);
        expect(renderSliver.isLaidOut(pinnedChild8), isTrue);
      },
    );

    testWidgets(
      'P1-2: MzDropIndicator.paint receives displaced itemRect for drop-into',
      (tester) async {
        final recorded = <(Rect, MzDropEdge)>[];
        await tester.pumpWidget(
          MaterialApp(
            home: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 400,
                height: 400,
                child: CustomScrollView(
                  slivers: [
                    MzSliver.builder(
                      itemCount: 8,
                      itemExtent: 50,
                      itemBuilder: (context, i) => MzDragHandle(
                        key: ValueKey('item_$i'),
                        child: SizedBox(height: 50, child: Text('Item $i')),
                      ),
                      reorder: MzReorderConfig(
                        allowDropInto: true,
                        dropIndicator: _RecordingDropIndicator(recorded),
                        motion: const MzReorderMotion(
                          pickupAnimationDuration: Duration.zero,
                          displaceAnimationDuration: Duration.zero,
                        ),
                        onReorder: (_) {},
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final gesture = await tester.startGesture(
          const Offset(200, 25),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        await gesture.moveTo(const Offset(200, 125));
        await tester.pump();
        await gesture.moveTo(const Offset(200, 200));
        await tester.pump();
        recorded.clear();
        await gesture.moveTo(const Offset(200, 75));
        await tester.pump();

        final row2VisualTop = tester.getTopLeft(find.text('Item 2')).dy;
        await gesture.up();
        await tester.pumpAndSettle();

        final ontoCalls = recorded
            .where((e) => e.$2 == MzDropEdge.onto)
            .toList();
        expect(ontoCalls, isNotEmpty);
        expect(
          ontoCalls.last.$1.top,
          moreOrLessEquals(row2VisualTop, epsilon: 1),
        );
      },
    );

    testWidgets(
      'P1-3: revealIndex clears SliverAppBar when MzPinRelease.slide clamps '
      'activeLeadingExtent below overlap',
      (tester) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        final sliverKey = GlobalKey<MzSliverState>();

        await tester.pumpWidget(
          MaterialApp(
            home: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 400,
                height: 400,
                child: CustomScrollView(
                  controller: controller,
                  slivers: [
                    const SliverAppBar(pinned: true, title: Text('Bar')),
                    MzSliver.builder(
                      key: sliverKey,
                      itemCount: 6,
                      itemExtent: 50,
                      pinning: const MzSliverPinning(
                        release: MzPinRelease.slide,
                      ),
                      itemKindBuilder: (i) => i == 0
                          ? const MzSliverItemKind.header(level: 0)
                          : MzSliverItemKind.item,
                      itemBuilder: (context, i) => SizedBox(
                        key: ValueKey('item_$i'),
                        height: 50,
                        child: Text(i == 0 ? 'Header' : 'Item $i'),
                      ),
                    ),
                    const SliverToBoxAdapter(child: SizedBox(height: 600)),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        controller.jumpTo(250);
        await tester.pumpAndSettle();

        final future = sliverKey.currentState!.revealIndex(4);
        await tester.pumpAndSettle();
        await future;

        final item4Top = tester.getTopLeft(find.text('Item 4')).dy;
        expect(item4Top, greaterThanOrEqualTo(55));
      },
    );

    testWidgets(
      'P1-4: drop-slide proxy targets true open gap on variable-height list',
      (tester) async {
        final heights = [40.0, 160.0, 40.0, 40.0];
        await tester.pumpWidget(
          MaterialApp(
            home: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 400,
                height: 400,
                child: CustomScrollView(
                  slivers: [
                    MzSliver.builder(
                      itemCount: heights.length,
                      itemBuilder: (context, i) => MzDragHandle(
                        key: ValueKey('var_$i'),
                        child: SizedBox(
                          height: heights[i],
                          child: Text('Var $i'),
                        ),
                      ),
                      reorder: MzReorderConfig(
                        motion: const MzReorderMotion(
                          pickupAnimationDuration: Duration(milliseconds: 200),
                          displaceAnimationDuration: Duration.zero,
                        ),
                        onReorder: (_) {},
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final gesture = await tester.startGesture(
          const Offset(200, 20),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        await gesture.moveTo(const Offset(200, 180));
        await tester.pumpAndSettle();
        await gesture.up();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 190));

        final proxyTop = tester.getTopLeft(find.text('Var 0').last).dy;
        await tester.pumpAndSettle();

        expect(proxyTop, moreOrLessEquals(160, epsilon: 15));
      },
    );

    testWidgets(
      'P1-5: Alt+End moves to end of closed section before top-level items',
      (tester) async {
        final focusNodes = List.generate(10, (_) => FocusNode());
        addTearDown(() {
          for (final n in focusNodes) {
            n.dispose();
          }
        });
        final moves = <(int, int)>[];

        await tester.pumpWidget(
          MaterialApp(
            home: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 400,
                height: 600,
                child: CustomScrollView(
                  slivers: [
                    MzSliver.builder(
                      itemCount: 10,
                      itemExtent: 50,
                      itemKindBuilder: (i) => switch (i) {
                        0 => const MzSliverItemKind.header(level: 0),
                        4 => const MzSliverItemKind.footer(level: 0),
                        7 => const MzSliverItemKind.header(level: 0),
                        _ => MzSliverItemKind.item,
                      },
                      itemBuilder: (context, i) => Focus(
                        focusNode: focusNodes[i],
                        child: MzDragHandle(
                          key: ValueKey('k_$i'),
                          child: SizedBox(height: 50, child: Text('K$i')),
                        ),
                      ),
                      reorder: MzReorderConfig(
                        canDrag: (i) => i != 0 && i != 4 && i != 7,
                        canDropTo: (drop) => drop.sectionIndex == 0,
                        onReorder: (drop) =>
                            moves.add((drop.fromIndex, drop.toIndex)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        focusNodes[1].requestFocus();
        await tester.pump();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.end);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
        await tester.pumpAndSettle();

        expect(moves, [(1, 3)]);
      },
    );

    testWidgets(
      'P1-6: moveItem reports accurate sectionIndex on off-screen lazy section',
      (tester) async {
        final sliverKey = GlobalKey<MzSliverState>();
        MzReorderDrop? drop;

        await tester.pumpWidget(
          MaterialApp(
            home: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 400,
                height: 300,
                child: CustomScrollView(
                  scrollCacheExtent: const ScrollCacheExtent.pixels(0),
                  slivers: [
                    MzSliver.builder(
                      key: sliverKey,
                      itemCount: 100,
                      itemExtent: 50,
                      itemKindBuilder: (i) => (i == 0 || i == 50)
                          ? const MzSliverItemKind.header(level: 0)
                          : MzSliverItemKind.item,
                      itemSectionBuilder: (i) =>
                          (i == 0 || i == 50) ? -1 : (i < 50 ? 0 : 50),
                      itemBuilder: (context, i) => MzDragHandle(
                        key: ValueKey('m_$i'),
                        child: SizedBox(height: 50, child: Text('M$i')),
                      ),
                      reorder: MzReorderConfig(
                        canDrag: (i) => i != 0 && i != 50,
                        onReorder: (d) => drop = d,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        sliverKey.currentState!.moveItem(1, 70);
        await tester.pumpAndSettle();

        expect(drop?.sectionIndex, 50);
      },
    );

    testWidgets(
      'P2-2: visibleRange() returns null when sliver is completely off-screen',
      (tester) async {
        final sliverKey = GlobalKey<MzSliverState>();
        await tester.pumpWidget(
          MaterialApp(
            home: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 400,
                height: 300,
                child: CustomScrollView(
                  slivers: [
                    const SliverToBoxAdapter(child: SizedBox(height: 1000)),
                    MzSliver.builder(
                      key: sliverKey,
                      itemCount: 10,
                      itemExtent: 50,
                      itemBuilder: (context, i) =>
                          SizedBox(height: 50, child: Text('Off $i')),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(sliverKey.currentState!.visibleRange(), isNull);
      },
    );
  });

  group('Blind QA Round 7 regressions', () {
    testWidgets('P0-1: toggling reorder off and on with parked and pooled rows '
        'unmounts stale engine wrappers cleanly', (tester) async {
      final ctrl = ScrollController();
      addTearDown(ctrl.dispose);
      var hasReorder = true;
      late StateSetter rebuild;

      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              return SizedBox(
                width: 300,
                height: 300,
                child: CustomScrollView(
                  controller: ctrl,
                  scrollCacheExtent: const ScrollCacheExtent.pixels(0),
                  slivers: [
                    MzSliver.builder(
                      itemCount: 40,
                      itemExtent: 50,
                      pacing: const MzMountPacing(chunkedMountBudget: 2),
                      itemReuse: const MzSliverItemReuse(maxPooled: 10),
                      reorder: hasReorder
                          ? MzReorderConfig(onReorder: (_) {})
                          : null,
                      itemBuilder: (context, i) =>
                          SizedBox(height: 50, child: Text('Row $i')),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Scroll down so rows 0..5 become parked/pooled under engine 1.
      ctrl.jumpTo(400);
      await tester.pump();

      // Toggle reorder OFF (disposes engine 1), then immediately ON (engine 2).
      rebuild(() => hasReorder = false);
      await tester.pump();
      rebuild(() => hasReorder = true);
      await tester.pump();

      // Scroll back to 0 so those indices mount again under engine 2.
      ctrl.jumpTo(0);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Row 0'), findsOneWidget);
    });

    testWidgets('P1-2: MzGridLayout and MzMasonryLayout reorder previews remap '
        'sectionSpacing to reordered indices', (tester) async {
      for (final isMasonry in [false, true]) {
        final layout = isMasonry
            ? MzMasonryLayout.count(crossAxisCount: 2)
            : MzGridLayout.count(crossAxisCount: 2, mainAxisExtent: 50);

        await tester.pumpWidget(
          MaterialApp(
            home: SizedBox(
              width: 300,
              height: 600,
              child: CustomScrollView(
                slivers: [
                  MzSliver.builder(
                    itemCount: 7,
                    layout: layout,
                    sectionSpacing: const MzSectionSpacing(before: 40),
                    itemKindBuilder: (i) => i == 0 || i == 4
                        ? const MzSliverItemKind.header(level: 0)
                        : MzSliverItemKind.item,
                    reorder: MzReorderConfig(
                      motion: const MzReorderMotion(
                        displaceAnimationDuration: Duration.zero,
                      ),
                      onReorder: (_) {},
                    ),
                    itemBuilder: (context, i) => MzDragHandle(
                      child: SizedBox(height: 50, child: Text('G$i')),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final render = tester.renderObject<RenderMzSliver>(
          find.byType(MzSliver),
        );
        // Drag item 5 (in Section 1) to insert=2 (into Section 0).
        // Reordered: [H0(0), 1, 5, 2, 3, H1(4), 6].
        // Cell 3 lands at index 4 (second row of Section 0) — NO 40px gap!
        // H1(4) lands at index 5 — HAS the 40px before-section gap!
        final shifts = render.reorderPaint!.reflowShifts(5, 2, const [
          0,
          1,
          2,
          3,
          4,
          5,
          6,
        ])!;
        final cell3FinalY = render.items.offsetAt(3) + shifts[3]!.dy;
        final header1FinalY = render.items.offsetAt(4) + shifts[4]!.dy;
        // H0: 40..90; Row 1 (1, 5): 90..140; Row 2 (2, 3): 140..190;
        // H1: 190 + 40 = 230!
        expect(cell3FinalY, closeTo(140.0, 0.5));
        expect(header1FinalY, closeTo(230.0, 0.5));
      }
    });

    testWidgets(
      'P1-3: MzListLayout(spacing) displaces rows by itemExtent + spacing '
      'and drops proxy cleanly without overlap',
      (tester) async {
        final drops = <MzReorderDrop>[];
        final sliverKey = GlobalKey<MzSliverState>();
        await tester.pumpWidget(
          MaterialApp(
            home: SizedBox(
              width: 300,
              height: 600,
              child: CustomScrollView(
                slivers: [
                  MzSliver.builder(
                    key: sliverKey,
                    itemCount: 4,
                    layout: const MzListLayout(spacing: 20),
                    reorder: MzReorderConfig(
                      motion: const MzReorderMotion(
                        displaceAnimationDuration: Duration.zero,
                        pickupAnimationDuration: Duration(milliseconds: 200),
                      ),
                      dragSourceMode: MzDragSourceMode.ghost,
                      proxyDecorator: (child, _, _) => KeyedSubtree(
                        key: const ValueKey('spacing-proxy'),
                        child: child,
                      ),
                      onReorder: drops.add,
                    ),
                    itemBuilder: (context, i) => MzDragHandle(
                      child: ColoredBox(
                        color: Colors.white,
                        child: SizedBox(
                          height: [100.0, 50.0, 70.0, 80.0][i],
                          child: Text('S$i'),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final render = tester.renderObject<RenderMzSliver>(
          find.byType(MzSliver),
        );
        // Natural offsets: 0:[0..100], 1:[120..170], 2:[190..260],
        // 3:[280..360].
        final g = await tester.startGesture(const Offset(150, 50));
        await tester.pump();
        await g.moveBy(const Offset(0, 20));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(sliverKey.currentState!.isDragging, isTrue);
        await g.moveTo(const Offset(150, 420));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(sliverKey.currentState!.currentDrop?.insertIndex, 4);

        // Intervening rows 1, 2, 3 must shift up by -(100 + 20) = -120.
        for (final i in [1, 2, 3]) {
          final pd = render.itemChildren[i]!.parentData! as MzSliverParentData;
          expect(pd.displacementDy, closeTo(-120.0, 0.5));
        }
        // Ghost of item 0 shifts to y = 260 (20px below displaced item 3).
        final pd0 = render.itemChildren[0]!.parentData! as MzSliverParentData;
        expect(pd0.displacementDy, closeTo(260.0, 0.5));

        // Release and verify proxy slides cleanly to y = 260 (no overlap!).
        await g.up();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 199));
        expect(
          tester.getTopLeft(find.byKey(const ValueKey('spacing-proxy'))).dy,
          closeTo(260.0, 4.0),
        );
        await tester.pumpAndSettle();
        expect(drops.single.fromIndex, 0);
        expect(drops.single.toIndex, 3);
      },
    );

    testWidgets(
      'P1-4: dragging a pinned header while held away from its natural scroll '
      'offset slides the drop proxy to the unpinned destination',
      (tester) async {
        final ctrl = ScrollController();
        addTearDown(ctrl.dispose);
        final drops = <MzReorderDrop>[];
        final sliverKey = GlobalKey<MzSliverState>();
        await tester.pumpWidget(
          MaterialApp(
            home: SizedBox(
              width: 300,
              height: 600,
              child: CustomScrollView(
                controller: ctrl,
                slivers: [
                  MzSliver.builder(
                    key: sliverKey,
                    itemCount: 14,
                    itemExtent: 50,
                    itemKindBuilder: (i) => i == 0 || i == 7
                        ? const MzSliverItemKind.header(level: 0)
                        : MzSliverItemKind.item,
                    reorder: MzReorderConfig(
                      motion: const MzReorderMotion(
                        displaceAnimationDuration: Duration.zero,
                        pickupAnimationDuration: Duration(milliseconds: 200),
                      ),
                      proxyDecorator: (child, _, _) => KeyedSubtree(
                        key: const ValueKey('pin-proxy'),
                        child: child,
                      ),
                      onReorder: drops.add,
                    ),
                    itemBuilder: (context, i) => MzDragHandle(
                      child: ColoredBox(
                        color: Colors.white,
                        child: SizedBox(height: 50, child: Text('P$i')),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Scroll to 100 so Header 0 (natural y=0) is pinned at screen y=0
        // (100px away from its natural position -100).
        // Section 0 = [0..7) (350px), Section 1 = [7..14) (350px).
        ctrl.jumpTo(100);
        await tester.pumpAndSettle();

        // Drag pinned Header 0 down past Section 1 (bottom of P13 at 600).
        final g = await tester.startGesture(const Offset(150, 25));
        await tester.pump();
        await g.moveBy(const Offset(0, 20));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(sliverKey.currentState!.isDragging, isTrue);
        await g.moveTo(const Offset(150, 580));
        await tester.pump();
        expect(find.byKey(const ValueKey('pin-proxy')), findsOneWidget);

        // Release and advance near end of drop-slide animation.
        await g.up();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 199));
        // Header 0 was pinned away from its natural offset (ctrl.offset > 50).
        // After dropping Section 0 after Section 1, Header 0 lands at content
        // y = 350 -> screen y = 350 - ctrl.offset (NOT 350!).
        expect(ctrl.offset, greaterThan(50.0));
        expect(
          tester.getTopLeft(find.byKey(const ValueKey('pin-proxy'))).dy,
          closeTo(350.0 - ctrl.offset, 4.0),
        );
        await tester.pumpAndSettle();
        expect(drops.single.fromIndex, 0);
        expect(drops.single.toIndex, 7);
      },
    );

    testWidgets(
      'P1-5: Alt+End on lazy itemSectionBuilder reads unread section boundary '
      'when canDropTo restricts drops to same section',
      (tester) async {
        final drops = <MzReorderDrop>[];
        final node1 = FocusNode();
        addTearDown(node1.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: SizedBox(
              width: 300,
              height: 300,
              child: CustomScrollView(
                scrollCacheExtent: const ScrollCacheExtent.pixels(0),
                slivers: [
                  MzSliver.builder(
                    itemCount: 2500,
                    itemExtent: 40,
                    itemKindBuilder: (i) => i % 50 == 0
                        ? const MzSliverItemKind.header(level: 0)
                        : MzSliverItemKind.item,
                    itemSectionBuilder: (i) =>
                        i % 50 == 0 ? -1 : (i ~/ 50) * 50,
                    reorder: MzReorderConfig(
                      canDropTo: (d) =>
                          d.sectionIndex == (d.fromIndex ~/ 50) * 50,
                      onReorder: drops.add,
                    ),
                    itemBuilder: (context, i) => Focus(
                      focusNode: i == 1 ? node1 : null,
                      child: SizedBox(height: 40, child: Text('L$i')),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        node1.requestFocus();
        await tester.pump();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.end);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
        await tester.pumpAndSettle();

        expect(drops, hasLength(1));
        expect(drops.single.fromIndex, 1);
        expect(drops.single.toIndex, 49);
      },
    );

    testWidgets(
      'P2-6: moveItem on lazy index reads unread from header so sectionIndex '
      'classifies it as a header',
      (tester) async {
        final sliverKey = GlobalKey<MzSliverState>();
        MzReorderDrop? drop;
        await tester.pumpWidget(
          MaterialApp(
            home: SizedBox(
              width: 300,
              height: 300,
              child: CustomScrollView(
                scrollCacheExtent: const ScrollCacheExtent.pixels(0),
                slivers: [
                  MzSliver.builder(
                    key: sliverKey,
                    itemCount: 600,
                    itemExtent: 40,
                    itemKindBuilder: (i) => i % 50 == 0
                        ? const MzSliverItemKind.header(level: 0)
                        : MzSliverItemKind.item,
                    itemSectionBuilder: (i) =>
                        i % 50 == 0 ? -1 : (i ~/ 50) * 50,
                    reorder: MzReorderConfig(onReorder: (d) => drop = d),
                    itemBuilder: (context, i) =>
                        SizedBox(height: 40, child: Text('H$i')),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Item 500 is an unread level-0 header; moving it to index 10 (inside
        // section 0) must classify it as a top-level header (null section).
        sliverKey.currentState!.moveItem(500, 10);
        expect(drop, isNotNull);
        expect(drop!.fromIndex, 500);
        expect(drop!.toIndex, 10);
        expect(drop!.sectionIndex, isNull);
      },
    );
  });

  group('Blind QA Round 8 regressions', () {
    testWidgets(
      'P0-1a: dragging and dropping an AutomaticKeepAliveClientMixin item in '
      'hidden mode does not throw ParentDataWidget error or leak',
      (tester) async {
        final drops = <MzReorderDrop>[];
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 300,
                child: CustomScrollView(
                  slivers: [
                    MzSliver.builder(
                      itemCount: 10,
                      layout: const MzListLayout(itemExtent: 50),
                      reorder: MzReorderConfig(onReorder: drops.add),
                      itemBuilder: (context, i) => _KeepAliveRow(
                        key: ValueKey('ka-$i'),
                        label: 'KA-$i',
                        keepAlive: true,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final g = await tester.startGesture(const Offset(100, 25));
        await tester.pump(const Duration(milliseconds: 600));
        await g.moveBy(const Offset(0, 100));
        await tester.pump();
        await g.up();
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(drops, hasLength(1));
      },
    );

    testWidgets('P0-1b: toggling addRepaintBoundaries and reorder on mounted '
        'AutomaticKeepAliveClientMixin items does not crash or leak', (
      tester,
    ) async {
      var repaint = true;
      var hasReorder = false;
      late StateSetter rebuild;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                rebuild = setState;
                return SizedBox(
                  width: 400,
                  height: 300,
                  child: CustomScrollView(
                    slivers: [
                      MzSliver.builder(
                        itemCount: 6,
                        layout: const MzListLayout(itemExtent: 50),
                        addRepaintBoundaries: repaint,
                        reorder: hasReorder
                            ? MzReorderConfig(onReorder: (_) {})
                            : null,
                        itemBuilder: (context, i) => _KeepAliveRow(
                          key: ValueKey('toggle-ka-$i'),
                          label: 'TKA-$i',
                          keepAlive: true,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      rebuild(() => repaint = false);
      await tester.pumpAndSettle();
      rebuild(() => hasReorder = true);
      await tester.pumpAndSettle();
      rebuild(() => hasReorder = false);
      await tester.pumpAndSettle();
      rebuild(() => repaint = true);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('TKA-0'), findsOneWidget);
    });

    testWidgets(
      'P0-2: switching dragSourceMode hidden -> ghost mid-drag with GlobalKey '
      'does not throw duplicate GlobalKey error',
      (tester) async {
        final gk = GlobalKey();
        var mode = MzDragSourceMode.hidden;
        late StateSetter rebuild;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  rebuild = setState;
                  return SizedBox(
                    width: 400,
                    height: 300,
                    child: CustomScrollView(
                      slivers: [
                        MzSliver.builder(
                          itemCount: 5,
                          dataVersion: 'v1',
                          layout: const MzListLayout(itemExtent: 50),
                          reorder: MzReorderConfig(
                            dragSourceMode: mode,
                            onReorder: (_) {},
                          ),
                          itemBuilder: (context, i) => ColoredBox(
                            key: i == 0 ? gk : ValueKey(i),
                            color: Colors.white,
                            child: SizedBox(height: 50, child: Text('GK$i')),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final g = await tester.startGesture(const Offset(100, 25));
        await tester.pump(const Duration(milliseconds: 600));
        rebuild(() => mode = MzDragSourceMode.ghost);
        await tester.pump();
        await g.up();
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('GK0'), findsOneWidget);
      },
    );

    testWidgets(
      'P0-3: unpinned loose footer in MzGridLayout self-sizes without overflow',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 600,
                child: CustomScrollView(
                  slivers: [
                    MzSliver.builder(
                      itemCount: 5,
                      layout: MzGridLayout.count(
                        crossAxisCount: 2,
                        mainAxisExtent: 40,
                      ),
                      itemKindBuilder: (i) {
                        if (i == 0) {
                          return const MzSliverItemKind.header(
                            level: 0,
                            pinned: false,
                          );
                        }
                        if (i == 4) {
                          return const MzSliverItemKind.footer(
                            level: 0,
                            pinned: false,
                          );
                        }
                        return MzSliverItemKind.item;
                      },
                      itemBuilder: (context, i) => i == 4
                          ? const Column(
                              children: [
                                SizedBox(height: 90, child: Text('TallFooter')),
                              ],
                            )
                          : SizedBox(height: 40, child: Text('GridItem $i')),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(tester.getSize(find.text('TallFooter')).height, 90.0);
      },
    );

    testWidgets(
      'P1-1: MzSectionDecoration stays painted inside afterHeader spacing and '
      'trailing list padding',
      (tester) async {
        final ctrl = ScrollController();
        addTearDown(ctrl.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 200,
                child: CustomScrollView(
                  controller: ctrl,
                  slivers: [
                    MzSliver.builder(
                      itemCount: 4,
                      layout: const MzListLayout(
                        itemExtent: 50,
                        padding: EdgeInsets.only(bottom: 120),
                      ),
                      sectionSpacing: const MzSectionSpacing(afterHeader: 300),
                      sectionDecoration: const MzSectionDecoration(
                        decoration: BoxDecoration(color: Color(0xFFFF0000)),
                      ),
                      itemKindBuilder: (i) => i == 0
                          ? const MzSliverItemKind.header(level: 0)
                          : MzSliverItemKind.item,
                      itemBuilder: (context, i) =>
                          SizedBox(height: 50, child: Text('SD$i')),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Viewport [75..275] sits entirely inside the 300px afterHeader gap.
        ctrl.jumpTo(75);
        await tester.pump();
        expect(
          tester.renderObject<RenderMzSliver>(find.byType(MzSliver)),
          paints..rect(color: const Color(0xFFFF0000)),
        );

        // Scroll to the end where trailing bottom padding is visible.
        ctrl.jumpTo(ctrl.position.maxScrollExtent);
        await tester.pump();
        expect(
          tester.renderObject<RenderMzSliver>(find.byType(MzSliver)),
          paints..rect(color: const Color(0xFFFF0000)),
        );
      },
    );

    testWidgets(
      'P1-2: swapping MzGridLayout -> MzListLayout mid-drag clears stale '
      'horizontal displacementDx',
      (tester) async {
        MzSliverLayout layout = MzGridLayout.count(
          crossAxisCount: 2,
          mainAxisExtent: 80,
        );
        late StateSetter rebuild;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  rebuild = setState;
                  return SizedBox(
                    width: 400,
                    height: 400,
                    child: CustomScrollView(
                      slivers: [
                        MzSliver.builder(
                          itemCount: 10,
                          dataVersion: 'v1',
                          layout: layout,
                          reorder: MzReorderConfig(
                            dragSourceMode: MzDragSourceMode.ghost,
                            onReorder: (_) {},
                          ),
                          itemBuilder: (context, i) => ColoredBox(
                            key: ValueKey('swap-$i'),
                            color: Colors.white,
                            child: SizedBox(height: 80, child: Text('SW$i')),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final g = await tester.startGesture(const Offset(100, 40));
        await tester.pump(const Duration(milliseconds: 600));
        await g.moveBy(const Offset(200, 0));
        await tester.pumpAndSettle();

        rebuild(() => layout = const MzListLayout(itemExtent: 80));
        await tester.pumpAndSettle();

        final render = tester.renderObject<RenderMzSliver>(
          find.byType(MzSliver),
        );
        final pd1 = render.itemChildren[1]!.parentData! as MzSliverParentData;
        expect(pd1.displacementDx, closeTo(0, 1.0));

        await g.up();
        await tester.pumpAndSettle();
      },
    );

    test('P1-3: layouts assert positive finite estimatedItemExtent and '
        'estimatedHeaderExtent', () {
      expect(
        () => MzListLayout(estimatedHeaderExtent: -10),
        throwsAssertionError,
      );
      expect(
        () => MzListLayout(estimatedHeaderExtent: 0),
        throwsAssertionError,
      );
      expect(
        () => MzListLayout(estimatedHeaderExtent: double.infinity),
        throwsAssertionError,
      );
      expect(
        () => MzMasonryLayout.count(
          crossAxisCount: 2,
          estimatedHeaderExtent: -10,
        ),
        throwsAssertionError,
      );
      expect(
        () => MzGridLayout.count(crossAxisCount: 2, estimatedItemExtent: -10),
        throwsAssertionError,
      );
      expect(
        () => MzGridLayout.count(crossAxisCount: 2, estimatedHeaderExtent: 0),
        throwsAssertionError,
      );
      expect(
        () => MzGridLayout.extent(
          maxCrossAxisExtent: 100,
          estimatedHeaderExtent: double.nan,
        ),
        throwsAssertionError,
      );
    });

    testWidgets(
      'P2-1: visibleRange(whole: true, underPinned: true) respects whole',
      (tester) async {
        final ctrl = ScrollController();
        final key = GlobalKey<MzSliverState>();
        addTearDown(ctrl.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 300,
                child: CustomScrollView(
                  controller: ctrl,
                  slivers: [
                    MzSliver.builder(
                      key: key,
                      itemCount: 20,
                      layout: const MzListLayout(itemExtent: 50),
                      itemBuilder: (context, i) =>
                          SizedBox(height: 50, child: Text('V$i')),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        ctrl.jumpTo(25);
        await tester.pump();
        final range = key.currentState!.visibleRange(
          whole: true,
          underPinned: true,
        );
        expect(range?.first, 1);
      },
    );
  });

  group('Blind QA Round 9 regressions', () {
    testWidgets(
      'P0-1: parked reorder items on shrink do not call canDrag or sectionOf '
      'with stale indices',
      (tester) async {
        final handle = tester.ensureSemantics();
        var items = List.generate(8, (i) => 'Row $i');
        var usePacing = false;
        late StateSetter rebuild;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  rebuild = setState;
                  return SizedBox(
                    height: 400,
                    width: 300,
                    child: CustomScrollView(
                      slivers: [
                        MzSliver.builder(
                          itemCount: items.length,
                          itemExtent: 50,
                          itemReuse: usePacing
                              ? null
                              : const MzSliverItemReuse(),
                          pacing: usePacing
                              ? const MzMountPacing(chunkedMountBudget: 2)
                              : null,
                          reorder: MzReorderConfig(
                            canDrag: (i) => items[i].isNotEmpty,
                            onReorder: (_) {},
                          ),
                          itemBuilder: (_, i) => SizedBox(
                            key: ValueKey('r_$i'),
                            height: 50,
                            child: Text(items[i]),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Partial shrink with itemReuse + canDrag indexing backing list.
        rebuild(() => items = items.sublist(0, 2));
        await tester.pumpAndSettle();
        expect(find.text('Row 0'), findsOneWidget);
        expect(find.text('Row 2'), findsNothing);

        // Full shrink to 0 with itemReuse.
        rebuild(() => items = []);
        await tester.pumpAndSettle();
        expect(find.text('Row 0'), findsNothing);

        // Rebuild with pacing (no itemReuse) and shrink 5 -> 0.
        rebuild(() {
          usePacing = true;
          items = List.generate(5, (i) => 'Paced $i');
        });
        await tester.pumpAndSettle();
        rebuild(() => items = []);
        await tester.pumpAndSettle();
        expect(find.text('Paced 0'), findsNothing);
        handle.dispose();
      },
    );

    testWidgets(
      'P1-1: _followScroll preserves pinned header coordinates on scroll UP '
      'and DOWN during drag',
      (tester) async {
        final key = GlobalKey<MzSliverState>();
        final controller = ScrollController();
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                height: 400,
                width: 300,
                child: CustomScrollView(
                  controller: controller,
                  slivers: [
                    MzSliver.builder(
                      key: key,
                      itemCount: 31,
                      itemKindBuilder: (i) => i == 0
                          ? const MzSliverItemKind.header(level: 0)
                          : MzSliverItemKind.item,
                      itemExtentBuilder: (i) => 100,
                      reorder: MzReorderConfig(
                        allowDropInto: true,
                        canDrag: (i) => i > 0,
                        canDropTo: (drop) =>
                            !drop.isInto || drop.intoIndex == 0,
                        onReorder: (_) {},
                      ),
                      itemBuilder: (_, i) => MzDragHandle(
                        key: ValueKey(i),
                        child: SizedBox(
                          height: 100,
                          child: Text(i == 0 ? 'Header 0' : 'Item $i'),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        controller.jumpTo(500);
        await tester.pumpAndSettle();

        final gesture = await tester.startGesture(const Offset(150, 250));
        await gesture.moveBy(const Offset(0, 20));
        await tester.pump();

        // Scroll UP 40px (< item height 100px -> no mount/unmount); header 0
        // remains pinned at y = 0..100.
        controller.jumpTo(460);
        await tester.pump();
        expect(
          tester.getRect(find.byKey(const ValueKey(0))),
          const Rect.fromLTWH(0, 0, 300, 100),
        );

        // Pointer at y = 110 is below pinned header 0 -> must not drop-into 0.
        await gesture.moveTo(const Offset(150, 110));
        await tester.pump();
        expect(key.currentState!.currentTarget?.edge, isNot(MzDropEdge.onto));

        // Scroll DOWN 80px (still keeping header 0 pinned at y = 0..100).
        controller.jumpTo(540);
        await tester.pump();

        // Pointer at center of pinned header 0 (y = 50) -> must target onto 0.
        await gesture.moveTo(const Offset(150, 50));
        await tester.pump();
        expect(
          key.currentState!.currentTarget,
          const MzReorderTarget(targetIndex: 0, edge: MzDropEdge.onto),
        );

        await gesture.up();
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'P1-2: revealIndex settles when nested pinned footer activates on later '
      'pass',
      (tester) async {
        final key = GlobalKey<MzSliverState>();
        final controller = ScrollController();
        addTearDown(controller.dispose);

        MzSliverItemKind kindOf(int i) {
          if (i == 0 || i == 21) return const MzSliverItemKind.header(level: 0);
          if (i == 30) return const MzSliverItemKind.header(level: 1);
          if (i == 40) return const MzSliverItemKind.footer(level: 1);
          if (i == 41) return const MzSliverItemKind.footer(level: 0);
          return MzSliverItemKind.item;
        }

        double extentOf(int i) {
          if (i == 0 || i == 21) return 40;
          if (i == 30) return 10;
          if (i == 40) return 100;
          if (i == 41) return 200;
          return 50;
        }

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                height: 400,
                width: 300,
                child: CustomScrollView(
                  controller: controller,
                  slivers: [
                    MzSliver.builder(
                      key: key,
                      itemCount: 42,
                      itemKindBuilder: kindOf,
                      itemExtentBuilder: extentOf,
                      itemBuilder: (_, i) =>
                          Container(key: ValueKey(i), child: Text('Item $i')),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        final f = key.currentState!.revealIndex(29, alignment: 0.5);
        await tester.pumpAndSettle();
        await f;

        // Fixed point: header 21 occupies [0, 40], item 29 sits at [50, 100],
        // header 30 sits at [100, 110], and clamped footers 40+41 occupy
        // [110, 400] (unobstructed band [40, 110], centered top = 50.0).
        expect(
          tester.getRect(find.byKey(const ValueKey(29))).top,
          closeTo(50.0, 0.5),
        );
        final offsetAfterFirst = controller.offset;

        // A second identical reveal must be idempotent (0px drift).
        final f2 = key.currentState!.revealIndex(29, alignment: 0.5);
        await tester.pumpAndSettle();
        await f2;
        expect(controller.offset, closeTo(offsetAfterFirst, 0.5));
      },
    );

    testWidgets(
      'P1-3: updating MzSectionSpacing.before at scrollOffset == 0 (and small '
      'offset) never scrolls away from 0 or goes negative',
      (tester) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        var before = 8.0;
        late StateSetter rebuild;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  rebuild = setState;
                  return SizedBox(
                    height: 400,
                    width: 300,
                    child: CustomScrollView(
                      controller: controller,
                      slivers: [
                        MzSliver.builder(
                          itemCount: 30,
                          dataVersion: 'v1',
                          itemExtent: 50,
                          itemKindBuilder: (i) => i % 10 == 0
                              ? const MzSliverItemKind.header(level: 0)
                              : MzSliverItemKind.item,
                          sectionSpacing: MzSectionSpacing(before: before),
                          itemBuilder: (_, i) => SizedBox(
                            key: ValueKey(i),
                            height: 50,
                            child: Text('Row $i'),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(controller.offset, 0.0);

        // Increase 8 -> 24 at scrollOffset == 0: must stay at 0 and move row 0.
        rebuild(() => before = 24.0);
        await tester.pumpAndSettle();
        expect(controller.offset, 0.0);
        expect(tester.getRect(find.byKey(const ValueKey(0))).top, 24.0);

        // Decrease 24 -> 8 at scrollOffset == 0: must not go negative.
        rebuild(() => before = 8.0);
        await tester.pump();
        expect(controller.offset, greaterThanOrEqualTo(0.0));
        await tester.pumpAndSettle();
        expect(controller.offset, 0.0);
        expect(tester.getRect(find.byKey(const ValueKey(0))).top, 8.0);

        // Small scroll offset (10 < 16 delta) when decreasing 24 -> 8:
        // must clamp at 0 instead of pulling scrollOffset negative.
        rebuild(() => before = 24.0);
        await tester.pumpAndSettle();
        controller.jumpTo(10);
        await tester.pumpAndSettle();
        rebuild(() => before = 8.0);
        await tester.pump();
        expect(controller.offset, greaterThanOrEqualTo(0.0));
        await tester.pumpAndSettle();
      },
    );
  });

  group('Blind QA Round 10 regressions', () {
    testWidgets(
      'P0-1: enabling pacing in the same update as shrinking or prepending '
      'does not crash in _wrapParked',
      (tester) async {
        var items = List.generate(10, (i) => 'R$i');
        MzMountPacing? pacing;
        late StateSetter rebuild;

        await tester.pumpWidget(
          MaterialApp(
            home: StatefulBuilder(
              builder: (context, setState) {
                rebuild = setState;
                return SizedBox(
                  height: 300,
                  width: 300,
                  child: CustomScrollView(
                    slivers: [
                      MzSliver.builder(
                        itemCount: items.length,
                        itemExtent: 50,
                        pacing: pacing,
                        findChildIndexCallback: (k) {
                          final idx = items.indexOf(
                            (k as ValueKey<String>).value,
                          );
                          return idx < 0 ? null : idx;
                        },
                        itemBuilder: (context, i) => SizedBox(
                          key: ValueKey(items[i]),
                          height: 50,
                          child: Text(items[i]),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Path A: enable pacing + shrink simultaneously.
        rebuild(() {
          items = items.sublist(0, 5);
          pacing = const MzMountPacing(chunkedMountBudget: 2);
        });
        await tester.pumpAndSettle();
        expect(find.text('R0'), findsOneWidget);
        expect(find.text('R6'), findsNothing);

        // Reset pacing to null, grow, then Path B: enable pacing + prepend.
        rebuild(() {
          pacing = null;
          items = List.generate(12, (i) => 'B$i');
        });
        await tester.pumpAndSettle();
        rebuild(() {
          pacing = const MzMountPacing(chunkedMountBudget: 2);
          items = [...List.generate(15, (i) => 'P$i'), ...items];
        });
        await tester.pumpAndSettle();
        expect(find.text('P0'), findsOneWidget);
      },
    );

    testWidgets(
      'P1-1: instant revealIndex works inside SliverConstrainedCrossAxis and '
      'SliverCrossAxisGroup',
      (tester) async {
        for (final useGroup in [false, true]) {
          final key = GlobalKey<MzSliverState>();
          final controller = ScrollController();
          addTearDown(controller.dispose);

          final sliver = MzSliver.builder(
            key: key,
            itemCount: 30,
            itemExtent: 50,
            itemBuilder: (context, i) =>
                SizedBox(height: 50, child: Text('Item $i')),
          );

          await tester.pumpWidget(
            MaterialApp(
              home: SizedBox(
                width: 400,
                height: 300,
                child: CustomScrollView(
                  key: ValueKey(useGroup),
                  controller: controller,
                  slivers: [
                    if (useGroup)
                      SliverCrossAxisGroup(
                        slivers: [
                          SliverCrossAxisExpanded(flex: 1, sliver: sliver),
                        ],
                      )
                    else
                      SliverConstrainedCrossAxis(
                        maxExtent: 300,
                        sliver: sliver,
                      ),
                  ],
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('Item 0'), findsOneWidget);

          var completed = false;
          final reveal = key.currentState!
              .revealIndex(20)
              .then((_) => completed = true);
          await tester.pumpAndSettle();
          await reveal;

          expect(completed, isTrue);
          expect(find.text('Item 20'), findsOneWidget);
          expect(controller.offset, greaterThan(0));
        }
      },
    );

    testWidgets(
      'P1-2: MzMasonryLayout applies MzSectionSpacing updates on visible '
      'sections',
      (tester) async {
        var afterHeader = 10.0;
        late StateSetter rebuild;

        await tester.pumpWidget(
          MaterialApp(
            home: StatefulBuilder(
              builder: (context, setState) {
                rebuild = setState;
                return SizedBox(
                  width: 400,
                  height: 400,
                  child: CustomScrollView(
                    slivers: [
                      MzSliver.builder(
                        itemCount: 10,
                        dataVersion: 1,
                        layout: MzMasonryLayout.count(crossAxisCount: 2),
                        sectionSpacing: MzSectionSpacing(
                          afterHeader: afterHeader,
                        ),
                        itemKindBuilder: (i) => i == 0
                            ? const MzSliverItemKind.header(level: 0)
                            : MzSliverItemKind.item,
                        itemBuilder: (context, i) =>
                            SizedBox(height: 40, child: Text('M$i')),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(find.text('M1')).dy, 50.0);

        rebuild(() => afterHeader = 110.0);
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(find.text('M1')).dy, 150.0);
      },
    );

    testWidgets(
      'P1-3: mid-drag allowDropInto=false and List->Grid swap clear stale '
      '_intoIndex',
      (tester) async {
        for (final swapToGrid in [false, true]) {
          var allowDropInto = true;
          MzSliverLayout layout = const MzListLayout(itemExtent: 60);
          MzReorderDrop? committed;
          late StateSetter rebuild;

          await tester.pumpWidget(
            MaterialApp(
              home: StatefulBuilder(
                builder: (context, setState) {
                  rebuild = setState;
                  return SizedBox(
                    width: 400,
                    height: 400,
                    child: CustomScrollView(
                      slivers: [
                        MzSliver.builder(
                          itemCount: 5,
                          dataVersion: 1,
                          layout: layout,
                          itemBuilder: (context, i) => MzDragHandle(
                            key: ValueKey(i),
                            child: SizedBox(height: 60, child: Text('Row $i')),
                          ),
                          reorder: MzReorderConfig(
                            allowDropInto: allowDropInto,
                            onReorder: (drop) => committed = drop,
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          );
          await tester.pumpAndSettle();

          final g = await tester.startGesture(
            tester.getCenter(find.text('Row 0')),
          );
          await tester.pump();
          await g.moveTo(tester.getCenter(find.text('Row 2')));
          await tester.pump();

          rebuild(() {
            if (swapToGrid) {
              layout = MzGridLayout.count(
                crossAxisCount: 2,
                mainAxisExtent: 60,
              );
            } else {
              allowDropInto = false;
            }
          });
          await tester.pump();

          await g.moveTo(
            tester.getBottomLeft(find.text('Row 4')) + const Offset(10, -2),
          );
          await tester.pump();
          await g.up();
          await tester.pumpAndSettle();

          expect(committed, isNotNull);
          expect(committed!.edge, isNot(MzDropEdge.onto));
        }
      },
    );

    testWidgets(
      'P1-4: MzMasonryLayout.layoutReorderPreview seeds offsets[start - 1] '
      'from laidOut instead of stale preview buffer',
      (tester) async {
        final heights = [
          60.0,
          60.0,
          60.0,
          60.0,
          60.0,
          300.0,
          60.0,
          60.0,
          60.0,
          60.0,
        ];

        await tester.pumpWidget(
          MaterialApp(
            home: SizedBox(
              width: 800,
              height: 600,
              child: CustomScrollView(
                slivers: [
                  MzSliver.builder(
                    itemCount: heights.length,
                    layout: MzMasonryLayout.count(crossAxisCount: 2),
                    itemBuilder: (context, i) => MzDragHandle(
                      key: ValueKey(i),
                      child: SizedBox(
                        height: heights[i],
                        child: Text('Tile $i'),
                      ),
                    ),
                    reorder: MzReorderConfig(
                      motion: const MzReorderMotion(
                        displaceAnimationDuration: Duration.zero,
                      ),
                      onReorder: (_) {},
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final g = await tester.startGesture(
          tester.getCenter(find.text('Tile 5')),
        );
        await tester.pump();
        await g.moveTo(
          tester.getTopLeft(find.text('Tile 0')) + const Offset(5, 5),
        );
        await tester.pump();
        await g.moveTo(tester.getCenter(find.text('Tile 9')));
        await tester.pump();

        expect(tester.getTopLeft(find.text('Tile 6')), const Offset(400, 120));

        await g.up();
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'P1-5: _followRows refreshes paint.dropTargetItem and dropSectionItem '
      'after mid-drag prepend',
      (tester) async {
        var items = ['H0', 'I1', 'I2', 'I3', 'H4', 'I5', 'I6', 'I7'];
        late StateSetter rebuild;

        await tester.pumpWidget(
          MaterialApp(
            home: StatefulBuilder(
              builder: (context, setState) {
                rebuild = setState;
                return SizedBox(
                  width: 400,
                  height: 500,
                  child: CustomScrollView(
                    slivers: [
                      MzSliver.builder(
                        itemCount: items.length,
                        itemExtent: 50,
                        findChildIndexCallback: (key) {
                          final idx = items.indexOf(
                            (key as ValueKey<String>).value,
                          );
                          return idx < 0 ? null : idx;
                        },
                        itemKindBuilder: (i) => items[i].startsWith('H')
                            ? const MzSliverItemKind.header(level: 0)
                            : MzSliverItemKind.item,
                        itemBuilder: (context, i) => MzDragHandle(
                          key: ValueKey(items[i]),
                          child: SizedBox(height: 50, child: Text(items[i])),
                        ),
                        reorder: MzReorderConfig(
                          allowDropInto: true,
                          sectionDropIndicator: (_) =>
                              const MzSectionDropIndicator(),
                          onReorder: (_) {},
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        final g = await tester.startGesture(tester.getCenter(find.text('I1')));
        await tester.pump();
        await g.moveTo(tester.getCenter(find.text('I6')));
        await tester.pump();

        final sliver = tester.renderObject<RenderMzSliver>(
          find.byType(MzSliver),
        );
        final paint = sliver.reorderPaint!;
        expect(paint.dropTargetItem, 6);
        expect(paint.dropSectionItem, 4);

        rebuild(() => items = ['PRE0', 'PRE1', ...items]);
        await tester.pump();

        expect((paint.dropTargetItem, paint.dropSectionItem), (8, 6));

        await g.up();
        await tester.pumpAndSettle();
      },
    );
  });

  group('Blind QA Round 11 regressions', () {
    testWidgets(
      'P1-1: lazy MzSliverIndex.sectionEndOf honors closed section with unread '
      'tail',
      (tester) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 400,
                height: 300,
                child: CustomScrollView(
                  controller: controller,
                  scrollCacheExtent: const ScrollCacheExtent.pixels(0),
                  slivers: [
                    MzSliver.builder(
                      itemCount: 100,
                      itemExtent: 50,
                      itemKindBuilder: (i) => switch (i) {
                        0 => const MzSliverItemKind.header(level: 0),
                        6 => const MzSliverItemKind.footer(level: 0),
                        > 6 => const MzSliverItemKind.itemAt(0),
                        _ => MzSliverItemKind.item,
                      },
                      itemSectionBuilder: (i) => (i >= 1 && i <= 6) ? 0 : -1,
                      itemSectionEndBuilder: (i) => i == 0 ? 6 : -1,
                      itemBuilder: (_, i) => SizedBox(
                        height: 50,
                        child: Text(i == 0 ? 'HEADER 0' : 'Item $i'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        controller.jumpTo(1000);
        await tester.pumpAndSettle();
        expect(find.text('HEADER 0'), findsNothing);
      },
    );

    testWidgets(
      'P1-2: revealIndex completes in 0x0 viewport with cacheExtent 0',
      (tester) async {
        final key = GlobalKey<MzSliverState>();
        await tester.pumpWidget(
          MaterialApp(
            home: Align(
              alignment: Alignment.topLeft,
              child: SizedBox.shrink(
                child: CustomScrollView(
                  scrollCacheExtent: const ScrollCacheExtent.pixels(0),
                  slivers: [
                    MzSliver.builder(
                      key: key,
                      itemCount: 20,
                      itemExtent: 50,
                      itemBuilder: (_, i) =>
                          SizedBox(height: 50, child: Text('Item $i')),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        var completed = false;
        final future = key.currentState!
            .revealIndex(0)
            .then((_) => completed = true);
        await tester.pumpAndSettle();
        await future;
        expect(completed, isTrue);
      },
    );

    testWidgets(
      'P1-3: _followRows resyncs _reflowShifts after mid-drag removal in '
      'MzMasonryLayout',
      (tester) async {
        final key = GlobalKey<MzSliverState>();
        var items = List.generate(12, (i) => i);
        late StateSetter rebuild;

        await tester.pumpWidget(
          MaterialApp(
            home: StatefulBuilder(
              builder: (context, ss) {
                rebuild = ss;
                return Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: 400,
                    height: 600,
                    child: CustomScrollView(
                      slivers: [
                        MzSliver.builder(
                          key: key,
                          itemCount: items.length,
                          layout: MzMasonryLayout.count(crossAxisCount: 2),
                          findChildIndexCallback: (k) {
                            final id = (k as ValueKey<int>).value;
                            final i = items.indexOf(id);
                            return i < 0 ? null : i;
                          },
                          reorder: MzReorderConfig(onReorder: (_) {}),
                          itemBuilder: (_, i) {
                            final id = items[i];
                            return MzDragHandle(
                              key: ValueKey(id),
                              child: SizedBox(
                                height: id.isEven ? 120 : 60,
                                child: Text('T$id'),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        final g = await tester.startGesture(tester.getCenter(find.text('T2')));
        await tester.pump();
        await g.moveTo(tester.getCenter(find.text('T7')));
        await tester.pumpAndSettle();
        expect(key.currentState!.isDragging, isTrue);

        rebuild(() => items = items.sublist(2));
        await tester.pumpAndSettle();

        final t3Left = tester.getTopLeft(find.text('T3')).dx;
        await g.up();
        await tester.pumpAndSettle();
        expect(t3Left, lessThan(50));
      },
    );

    testWidgets(
      'P1-4: sectionBoundaryGap reads unread headers in lazy index during '
      'section drag',
      semanticsEnabled: false,
      (tester) async {
        final key = GlobalKey<MzSliverState>();
        final drops = <MzReorderDrop>[];

        await tester.pumpWidget(
          MaterialApp(
            home: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 400,
                height: 350,
                child: CustomScrollView(
                  scrollCacheExtent: const ScrollCacheExtent.pixels(0),
                  slivers: [
                    MzSliver.builder(
                      key: key,
                      itemCount: 200,
                      itemExtent: 50,
                      itemKindBuilder: (i) =>
                          (i == 0 || i == 5 || i == 75 || i == 150)
                          ? const MzSliverItemKind.header(level: 0)
                          : MzSliverItemKind.item,
                      itemSectionBuilder: (i) {
                        if (i == 0 || i == 5 || i == 75 || i == 150) return -1;
                        if (i < 5) return 0;
                        if (i < 75) return 5;
                        if (i < 150) return 75;
                        return 150;
                      },
                      reorder: MzReorderConfig(
                        canDrag: (i) => i == 0 || i == 5 || i == 75 || i == 150,
                        onReorder: drops.add,
                      ),
                      itemBuilder: (_, i) => MzDragHandle(
                        key: ValueKey(i),
                        child: SizedBox(
                          height: 50,
                          child: Text(
                            (i == 0 || i == 5 || i == 75 || i == 150)
                                ? 'H$i'
                                : 'I$i',
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final g = await tester.startGesture(tester.getCenter(find.text('H0')));
        await tester.pump();
        await g.moveBy(const Offset(0, 240));
        await tester.pump();
        final insert = key.currentState!.insertIndex;
        await g.up();
        await tester.pumpAndSettle();

        expect(insert, 75);
      },
    );

    testWidgets('P1-5: _boundary respects loose headers and loose footers', (
      tester,
    ) async {
      final drops = <MzReorderDrop>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 400,
              height: 500,
              child: CustomScrollView(
                slivers: [
                  MzSliver.builder(
                    itemCount: 8,
                    itemExtent: 50,
                    itemKindBuilder: (i) => switch (i) {
                      0 || 6 => const MzSliverItemKind.header(level: 0),
                      1 || 3 => const MzSliverItemKind.header(level: 1),
                      5 => const MzSliverItemKind.footer(
                        level: 0,
                        pinned: false,
                      ),
                      _ => MzSliverItemKind.item,
                    },
                    reorder: MzReorderConfig(onReorder: drops.add),
                    itemBuilder: (_, i) => Focus(
                      autofocus: i == 1,
                      child: MzDragHandle(
                        key: ValueKey(i),
                        child: SizedBox(height: 50, child: Text('R$i')),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pumpAndSettle();
      expect(drops.single.insertIndex, 5);

      // Companion: Alt+Up past a loose header at the same level.
      drops.clear();
      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('up'),
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 400,
              height: 500,
              child: CustomScrollView(
                slivers: [
                  MzSliver.builder(
                    itemCount: 6,
                    itemExtent: 50,
                    itemKindBuilder: (i) => switch (i) {
                      0 || 4 => const MzSliverItemKind.header(level: 0),
                      2 => const MzSliverItemKind.header(
                        level: 0,
                        pinned: false,
                      ),
                      _ => MzSliverItemKind.item,
                    },
                    reorder: MzReorderConfig(onReorder: drops.add),
                    itemBuilder: (_, i) => Focus(
                      autofocus: i == 4,
                      child: MzDragHandle(
                        key: ValueKey(i),
                        child: SizedBox(height: 50, child: Text('U$i')),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pumpAndSettle();
      expect(drops.single.insertIndex, 2);
    });

    testWidgets(
      'P1-6: itemAt closing a section flushes grid and masonry runs for '
      'section decoration and pinning',
      (tester) async {
        const bg = Color(0xFF123456);
        final ctrl = ScrollController();
        addTearDown(ctrl.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 400,
                height: 400,
                child: CustomScrollView(
                  controller: ctrl,
                  slivers: [
                    MzSliver.builder(
                      itemCount: 10,
                      layout: MzGridLayout.count(crossAxisCount: 2),
                      itemKindBuilder: (i) => switch (i) {
                        0 => const MzSliverItemKind.header(level: 0),
                        >= 2 => const MzSliverItemKind.itemAt(0),
                        _ => MzSliverItemKind.item,
                      },
                      sectionDecoration: const MzSectionDecoration(
                        decoration: BoxDecoration(color: bg),
                      ),
                      itemBuilder: (_, i) => SizedBox(
                        height: i == 0 ? 50 : 200,
                        child: Text(i == 0 ? 'HEADER 0' : 'G$i'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byType(MzSliver),
          paints..rect(rect: const Rect.fromLTWH(0, 0, 400, 250), color: bg),
        );
        ctrl.jumpTo(60);
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(find.text('HEADER 0')).dy, 0.0);

        // Masonry with 200px section item + itemAt(0) closing the section.
        await tester.pumpWidget(
          MaterialApp(
            home: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 400,
                height: 400,
                child: CustomScrollView(
                  slivers: [
                    MzSliver.builder(
                      itemCount: 6,
                      layout: MzMasonryLayout.count(crossAxisCount: 2),
                      itemKindBuilder: (i) => switch (i) {
                        0 => const MzSliverItemKind.header(level: 0),
                        >= 2 => const MzSliverItemKind.itemAt(0),
                        _ => MzSliverItemKind.item,
                      },
                      sectionDecoration: const MzSectionDecoration(
                        decoration: BoxDecoration(color: bg),
                      ),
                      itemBuilder: (_, i) => SizedBox(
                        height: i == 0 ? 50 : (i == 1 ? 200 : 100),
                        child: Text('M$i'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byType(MzSliver),
          paints..rect(rect: const Rect.fromLTWH(0, 0, 400, 250), color: bg),
        );
      },
    );
  });

  group('Blind QA Round 12 regressions', () {
    test('P0-1: MzMasonryLayout deferred placement restartAt preserves exact '
        'totalExtent across multiple frontiers without double-counting', () {
      const count = 80;
      final layout = MzMasonryLayout.count(crossAxisCount: 2);
      const constraints = SliverConstraints(
        axisDirection: AxisDirection.down,
        growthDirection: GrowthDirection.forward,
        userScrollDirection: ScrollDirection.idle,
        scrollOffset: 0,
        precedingScrollExtent: 0,
        overlap: 0,
        remainingPaintExtent: 600,
        crossAxisExtent: 400,
        crossAxisDirection: AxisDirection.right,
        viewportMainAxisExtent: 600,
        remainingCacheExtent: 600,
        cacheOrigin: 0,
      );
      final extents = List<double>.filled(count, 200);
      final source = _FakeExtentSource(extents);
      final sink = MzItemExtents();

      sink.totalExtent = layout.computeLayout(
        constraints: constraints,
        textDirection: TextDirection.ltr,
        itemCount: count,
        items: source,
        sink: sink,
      );
      expect(sink.totalExtent, 8000.0);

      // Pass 1: shrink item 30 from 200 -> 20 (delta -180 in its column),
      // then advance deferred placement through item 50.
      extents[30] = 20;
      layout.applyExtentChanges(
        constraints: constraints,
        textDirection: TextDirection.ltr,
        itemCount: count,
        items: source,
        extents: const {30: 20},
        sink: sink,
      );
      sink.placeThrough(50);
      final totalAfter1 = sink.totalExtent;
      expect(totalAfter1, greaterThan(7800));

      // Pass 2: shrink earlier item 10 from 200 -> 20 (restarts before 50),
      // then advance past the first frontier (51..65).
      extents[10] = 20;
      layout.applyExtentChanges(
        constraints: constraints,
        textDirection: TextDirection.ltr,
        itemCount: count,
        items: source,
        extents: const {10: 20},
        sink: sink,
      );
      sink.placeThrough(65);
      expect(sink.totalExtent, greaterThan(7600));

      // Pass 3: shrink item 2 from 200 -> 20, then settle all items and
      // compare against a fresh full computeLayout.
      extents[2] = 20;
      layout.applyExtentChanges(
        constraints: constraints,
        textDirection: TextDirection.ltr,
        itemCount: count,
        items: source,
        extents: const {2: 20},
        sink: sink,
      );
      // Repeated restarts on shrinking items must never go negative.
      for (var k = 20; k >= 4; k -= 4) {
        extents[k] = 20;
        layout.applyExtentChanges(
          constraints: constraints,
          textDirection: TextDirection.ltr,
          itemCount: count,
          items: source,
          extents: {k: 20},
          sink: sink,
        );
        sink.placeThrough(k + 10);
        expect(sink.totalExtent, greaterThan(0));
      }

      sink.placeThrough(count - 1);
      final fresh = MzItemExtents();
      final expectedTotal = layout.computeLayout(
        constraints: constraints,
        textDirection: TextDirection.ltr,
        itemCount: count,
        items: source,
        sink: fresh,
      );
      expect(sink.totalExtent, closeTo(expectedTotal, 1e-6));
    });

    test(
      'P1-1: loose footers are only section boundaries for deeper sections',
      () {
        // Section A: 0 (H0), 1 (item), 2 (loose F0)
        // Section B: 3 (H0), 4 (item), 5 (loose F0)
        final flatKinds = <MzSliverItemKind>[
          const MzSliverItemKind.header(level: 0),
          MzSliverItemKind.item,
          const MzSliverItemKind.footer(level: 0, pinned: false),
          const MzSliverItemKind.header(level: 0),
          MzSliverItemKind.item,
          const MzSliverItemKind.footer(level: 0, pinned: false),
        ];
        final flatIndex = MzSliverIndex.of(
          MzSliverChildBuilderDelegate(
            builder: (_, _) => const SizedBox(),
            childCount: flatKinds.length,
            itemKindBuilder: (i) => flatKinds[i],
          ),
        );
        // Moving section A (count 3) down must skip B's loose footer at 5
        // and land at gap 6 (to = 6 - 3 = 3), not gap 5 (inside B).
        final flatTargets = MzDropGeometry.sectionMoveTargets(flatIndex, 0)!;
        expect(flatTargets.down, 3);
        expect(flatTargets.end, 3);

        // Nested: 0 (H0), 1 (H1), 2 (item), 3 (loose F1), 4 (H1), 5 (item),
        //         6 (loose F1), 7 (loose F0)
        final nestedKinds = <MzSliverItemKind>[
          const MzSliverItemKind.header(level: 0),
          const MzSliverItemKind.header(level: 1),
          MzSliverItemKind.item,
          const MzSliverItemKind.footer(level: 1, pinned: false),
          const MzSliverItemKind.header(level: 1),
          MzSliverItemKind.item,
          const MzSliverItemKind.footer(level: 1, pinned: false),
          const MzSliverItemKind.footer(level: 0, pinned: false),
        ];
        final nestedIndex = MzSliverIndex.of(
          MzSliverChildBuilderDelegate(
            builder: (_, _) => const SizedBox(),
            childCount: nestedKinds.length,
            itemKindBuilder: (i) => nestedKinds[i],
          ),
        );
        // Moving H1 (1..3, count 3) down must skip sibling loose F1 at 6
        // and stop before enclosing loose F0 at 7 (to = 7 - 3 = 4).
        final nestedTargets = MzDropGeometry.sectionMoveTargets(
          nestedIndex,
          1,
        )!;
        expect(nestedTargets.down, 4);
      },
    );

    testWidgets(
      'P1-2: updating constant MzSectionSpacing updates maxScrollExtent '
      'even when all mounted items are outside sections',
      (tester) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        var before = 10.0;
        late StateSetter rebuild;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  rebuild = setState;
                  return SizedBox(
                    height: 300,
                    width: 300,
                    child: CustomScrollView(
                      controller: controller,
                      slivers: [
                        MzSliver.builder(
                          itemCount: 30,
                          dataVersion: 'v1',
                          itemExtent: 50,
                          // First 15 rows are outside any section; headers at
                          // 15 and 25 are off-screen at scrollOffset == 0.
                          itemKindBuilder: (i) => (i == 15 || i == 25)
                              ? const MzSliverItemKind.header(level: 0)
                              : MzSliverItemKind.item,
                          sectionSpacing: MzSectionSpacing(before: before),
                          itemBuilder: (_, i) => SizedBox(
                            key: ValueKey(i),
                            height: 50,
                            child: Text('Row $i'),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 30 * 50 + 2 * 10 = 1520 -> maxScrollExtent = 1220.
        expect(controller.position.maxScrollExtent, 1220.0);

        rebuild(() => before = 110.0);
        await tester.pumpAndSettle();

        // 30 * 50 + 2 * 110 = 1720 -> maxScrollExtent = 1420.
        expect(controller.position.maxScrollExtent, 1420.0);
      },
    );

    testWidgets(
      'P2-1: dragging a later header upward (headerDragMovesSection: false) '
      'does not misplace preceding section after spacing at index 0',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: SizedBox(
              width: 400,
              height: 600,
              child: CustomScrollView(
                slivers: [
                  MzSliver.builder(
                    itemCount: 8,
                    layout: MzGridLayout.count(
                      crossAxisCount: 2,
                      mainAxisExtent: 50,
                    ),
                    itemKindBuilder: (i) => (i == 0 || i == 4)
                        ? const MzSliverItemKind.header(level: 0)
                        : MzSliverItemKind.item,
                    sectionSpacing: const MzSectionSpacing(after: 40),
                    reorder: MzReorderConfig(
                      headerDragMovesSection: false,
                      onReorder: (_) {},
                    ),
                    itemBuilder: (_, i) =>
                        SizedBox(height: 50, child: Text('G$i')),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final render = tester.renderObject<RenderMzSliver>(
          find.byType(MzSliver),
        );
        final paint = render.reorderPaint!;
        // Header 4 dragged to index 0 (above header 0).
        // Header 4's original offset is 50 (H0) + 2*50 (rows for 1..3) + 40
        // (section 0 after) = 190.
        // At index 0, its preview offset must be 0 (shift = -190), NOT 40!
        final shifts = paint.reflowShifts(4, 0, const [
          0,
          1,
          2,
          3,
          4,
          5,
          6,
          7,
        ])!;
        expect(render.items.offsetAt(4), 190.0);
        expect(shifts[4]!.dy, closeTo(-190.0, 1e-6));
        // Header 0 shifts from 0 to 50 (directly below header 4 at 0).
        expect(shifts[0]!.dy, closeTo(50.0, 1e-6));
      },
    );
  });

  group('Divider reorder & section decoration customizations', () {
    testWidgets(
      'RTL list with MzSliverDivider omits hidden drag source divider and '
      'moves displaced dividers with rows during drag animation',
      (tester) async {
        const dividerColor = Color(0xFFAA3344);
        await tester.pumpWidget(
          MaterialApp(
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: Scaffold(
                body: SizedBox(
                  width: 300,
                  height: 400,
                  child: CustomScrollView(
                    slivers: [
                      MzSliver.builder(
                        itemCount: 5,
                        itemExtent: 60,
                        layout: const MzListLayout(
                          divider: MzSliverDivider(
                            color: dividerColor,
                            thickness: 2,
                            indent: 40,
                            endIndent: 8,
                          ),
                        ),
                        reorder: MzReorderConfig(
                          longPressEnabled: true,
                          onReorder: (_) {},
                        ),
                        itemBuilder: (_, i) => SizedBox(
                          key: ValueKey(i),
                          height: 60,
                          child: Text('Row $i'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Pick up row 1 (y: 60..120) and drag down past row 2 (y: 120..180).
        final gesture = await tester.startGesture(
          tester.getCenter(find.text('Row 1')),
        );
        await tester.pump(const Duration(milliseconds: 600));
        await gesture.moveBy(const Offset(0, 100));
        await tester.pump();
        // Advance halfway through the 200ms displacement animation.
        await tester.pump(const Duration(milliseconds: 100));

        final render = tester.renderObject<RenderMzSliver>(
          find.byType(MzSliver),
        );
        // Hidden source row 1 must be excluded from paintedItems so it never
        // leaves a phantom stationary divider behind.
        expect(render.paintedItems, isNot(contains(1)));
        // Dividers flag decorationsFollowDrag so mid-animation frames repaint
        // them alongside the displaced rows.
        expect(render.reorderPaint!.decorationsFollowDrag, isTrue);

        // Settle the displacement animation and verify painted dividers:
        // Row 0 ends at 60, displaced Row 2 ends at 120, displaced Row 3 ends
        // at 180 (opening the gap at 180..240). Every divider is 60px apart.
        // In RTL with indent 40, endIndent 8 on width 300: left=8, right=260.
        await tester.pump(const Duration(milliseconds: 250));
        expect(
          find.byType(MzSliver),
          paints
            ..rect(
              rect: const Rect.fromLTRB(8, 59, 260, 61),
              color: dividerColor,
            )
            ..rect(
              rect: const Rect.fromLTRB(8, 119, 260, 121),
              color: dividerColor,
            )
            ..rect(
              rect: const Rect.fromLTRB(8, 179, 260, 181),
              color: dividerColor,
            ),
        );

        await gesture.up();
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'MzSectionDecoration.builder passes MzSectionInfo so innermost sections '
      'can indent on start while keeping trailing edge flush',
      (tester) async {
        const outerColor = Color(0xFF112233);
        const innerColor = Color(0xFF445566);
        final seen = <int, MzSectionInfo>{};

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 400,
                child: CustomScrollView(
                  slivers: [
                    MzSliver.builder(
                      itemCount: 4,
                      itemExtent: 50,
                      itemKindBuilder: (i) => switch (i) {
                        0 => const MzSliverItemKind.header(level: 0),
                        1 => const MzSliverItemKind.header(level: 1),
                        _ => MzSliverItemKind.item,
                      },
                      sectionDecoration: MzSectionDecoration.builder((section) {
                        seen[section.headerIndex] = section;
                        return MzSectionDecoration(
                          decoration: BoxDecoration(
                            color: section.isInnermost
                                ? innerColor
                                : outerColor,
                          ),
                          margin: EdgeInsetsDirectional.only(
                            start: 8 + 16.0 * section.depth,
                          ),
                        );
                      }),
                      itemBuilder: (_, i) =>
                          SizedBox(height: 50, child: Text('Item $i')),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          seen[0],
          const MzSectionInfo(
            headerIndex: 0,
            depth: 0,
            itemCount: 4,
            isInnermost: false,
          ),
        );
        expect(
          seen[1],
          const MzSectionInfo(
            headerIndex: 1,
            depth: 1,
            itemCount: 3,
            isInnermost: true,
          ),
        );
        // Outer (depth 0): left=8, right=400 (full right width!).
        // Inner (depth 1): left=8+16=24, right=400 (full right width!).
        expect(
          find.byType(MzSliver),
          paints
            ..rect(rect: const Rect.fromLTRB(8, 0, 400, 200), color: outerColor)
            ..rect(
              rect: const Rect.fromLTRB(24, 50, 400, 200),
              color: innerColor,
            ),
        );
      },
    );
  });
}

class _KeepAliveFocusRow extends StatefulWidget {
  const _KeepAliveFocusRow({
    required this.node,
    required this.child,
    super.key,
  });
  final FocusNode node;
  final Widget child;

  @override
  State<_KeepAliveFocusRow> createState() => _KeepAliveFocusRowState();
}

class _KeepAliveFocusRowState extends State<_KeepAliveFocusRow>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Focus(focusNode: widget.node, child: widget.child);
  }
}

class _KeepAliveRow extends StatefulWidget {
  const _KeepAliveRow({
    required this.label,
    required this.keepAlive,
    super.key,
  });
  final String label;
  final bool keepAlive;

  @override
  State<_KeepAliveRow> createState() => _KeepAliveRowState();
}

class _KeepAliveRowState extends State<_KeepAliveRow>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => widget.keepAlive;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return SizedBox(height: 50, child: Text(widget.label));
  }
}

final class _FakeExtentSource implements MzItemExtentSource {
  _FakeExtentSource(this.extents);
  final List<double> extents;

  @override
  double extentOf(int index) => extents[index];

  @override
  MzSliverItemKind kindOf(int index) => MzSliverItemKind.item;

  @override
  double spaceBefore(int index) => 0;
}

class _RepaintingPainter extends CustomPainter {
  _RepaintingPainter(this.notifier) : super(repaint: notifier);
  final ValueNotifier<int> notifier;
  @override
  void paint(Canvas canvas, Size size) =>
      canvas.drawRect(Offset.zero & size, Paint()..color = Colors.blue);
  @override
  bool shouldRepaint(_RepaintingPainter old) => false;
}

class _MountCounter extends StatefulWidget {
  const _MountCounter({required this.onMount});
  final VoidCallback onMount;
  @override
  State<_MountCounter> createState() => _MountCounterState();
}

class _MountCounterState extends State<_MountCounter> {
  @override
  void initState() {
    super.initState();
    widget.onMount();
  }

  @override
  Widget build(BuildContext context) => const SizedBox(height: 40);
}

final class _TestDeferred extends MzDeferredPlacement {
  _TestDeferred(this._onPlace);
  final void Function(int from, int to) _onPlace;
  @override
  void place(int from, int to) => _onPlace(from, to);
}

class _RecordingDropIndicator extends MzDropIndicator {
  const _RecordingDropIndicator(this.recorded);
  final List<(Rect, MzDropEdge)> recorded;

  @override
  void paint(
    Canvas canvas,
    Rect itemRect,
    MzDropEdge edge,
    AxisDirection axisDirection,
  ) {
    recorded.add((itemRect, edge));
  }
}

// ---- edge cases ----

// ignore_for_file: avoid_redundant_argument_values, lines_longer_than_80_chars

// RenderMzSliver behaviour: renderer edge cases. Split from the former
// render_internals_test.dart; runs against the public surface
// (`MzPinnedSectionListView` from the test fixture).

void _edgeCasesTests() {
  // ============================================================================
  // Renderer edge cases — zero/single item, horizontal axis, reverse axis,
  // SliverGeometry contract, layout-offset recalculation, keepalive matrix.
  // Each test mirrors a regression Flutter's own sliver test suite guards.
  // ============================================================================

  group('renderer edge cases', () {
    testWidgets('single item — renders, paints, hit-tests correctly', (
      tester,
    ) async {
      var taps = 0;
      final items = [
        TestRow.item(
          id: 'only',
          extent: 40,
          builder: (_) => GestureDetector(
            onTap: () => taps++,
            child: const TestFixedItem(label: 'only'),
          ),
        ),
      ];
      await pumpListView(tester, items: items);
      expect(find.text('only'), findsOneWidget);
      expect(tester.getSize(find.byType(TestFixedItem)).height, 40);
      await tester.tap(find.byKey(const ValueKey('only')));
      await tester.pump();
      expect(taps, 1);
    });

    testWidgets('horizontal axis — items lay out along the x axis', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: viewportWidth,
              height: viewportHeight,
              child: MzPinnedSectionListView(
                scrollDirection: Axis.horizontal,
                items: [
                  for (var i = 0; i < 4; i++)
                    TestRow.item(
                      id: 'i$i',
                      // For horizontal lists, height becomes width.
                      extent: 80,
                      builder: (_) => SizedBox(
                        key: ValueKey('cell-i$i'),
                        width: 80,
                        height: viewportHeight,
                        child: Center(child: Text('i$i')),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      // i0 at x=0, i1 at x=80, etc.
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('cell-i0'))).dx,
        closeTo(0, 0.5),
      );
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('cell-i1'))).dx,
        closeTo(80, 0.5),
      );
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('cell-i2'))).dx,
        closeTo(160, 0.5),
      );
    });

    testWidgets(
      'horizontal axis with pinned header — header pins at left edge on scroll',
      (tester) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: viewportWidth,
                height: viewportHeight,
                child: MzPinnedSectionListView(
                  scrollDirection: Axis.horizontal,
                  controller: controller,
                  items: [
                    TestRow.header(
                      id: 'h0',
                      builder: (_) => Container(
                        key: const ValueKey('h-box'),
                        width: 60,
                        color: Colors.indigo,
                      ),
                    ),
                    for (var i = 0; i < 20; i++)
                      TestRow.item(
                        id: 'i$i',
                        extent: 80,
                        builder: (_) => SizedBox(
                          key: ValueKey('cell-i$i'),
                          width: 80,
                          height: viewportHeight,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        // Scroll right by 300px — header should still paint at x=0.
        controller.jumpTo(300);
        await tester.pump();
        expect(
          tester.getTopLeft(find.byKey(const ValueKey('h-box'))).dx,
          closeTo(0, 0.5),
          reason: 'pinned header sticks to the left edge in horizontal scroll',
        );
      },
    );

    testWidgets(
      'reverse axis — item 0 visually at the bottom of the viewport, items '
      'stack upward',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: viewportWidth,
                height: viewportHeight,
                child: MzPinnedSectionListView(
                  reverse: true,
                  items: [
                    for (var i = 0; i < 4; i++)
                      TestRow.item(
                        id: 'i$i',
                        extent: 50,
                        builder: (_) => Container(
                          key: ValueKey('cell-i$i'),
                          height: 50,
                          color: Colors.white,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        // i0 should be at the bottom; i3 above it.
        final i0 = tester.getRect(find.byKey(const ValueKey('cell-i0')));
        final i1 = tester.getRect(find.byKey(const ValueKey('cell-i1')));
        expect(i0.bottom, closeTo(viewportHeight, 0.5));
        expect(i1.bottom, closeTo(i0.top, 0.5));
      },
    );

    testWidgets(
      'SliverGeometry — scrollExtent reflects item heights, paintExtent ≤ '
      'viewport, hasVisualOverflow flips when content overflows',
      (tester) async {
        // Build with content shorter than viewport.
        await pumpListView(
          tester,
          items: [
            for (var i = 0; i < 3; i++)
              TestRow.item(
                id: 'i$i',
                extent: 50,
                builder: (_) => TestFixedItem(label: 'i$i', height: 50),
              ),
          ],
        );
        // Inspect the renderer via the public RenderSliver API.
        final sliver = tester
            .renderObjectList<RenderSliver>(find.byType(MzSliver))
            .first;
        final g0 = sliver.geometry!;
        expect(g0.scrollExtent, closeTo(150, 0.5));
        expect(
          g0.hasVisualOverflow,
          isFalse,
          reason: 'short content does not overflow',
        );
        expect(g0.paintExtent, closeTo(150, 0.5));

        // Now build a tall content set — sliver should report overflow.
        await pumpListView(
          tester,
          items: [
            for (var i = 0; i < 50; i++)
              TestRow.item(
                id: 'i$i',
                extent: 50,
                builder: (_) => TestFixedItem(label: 'i$i', height: 50),
              ),
          ],
        );
        final sliver2 = tester
            .renderObjectList<RenderSliver>(find.byType(MzSliver))
            .first;
        final g1 = sliver2.geometry!;
        expect(g1.scrollExtent, closeTo(2500, 0.5));
        expect(
          g1.hasVisualOverflow,
          isTrue,
          reason: 'tall content paints past the viewport',
        );
        // paintExtent is bounded by viewport (no remaining-pin extension here).
        expect(g1.paintExtent, lessThanOrEqualTo(viewportHeight));
      },
    );

    testWidgets(
      'inaccurate-estimate recovery — an item that measures TALLER than the '
      'estimate adjusts trailing offsets and totalScrollExtent on its first '
      'real layout pass',
      (tester) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        // itemExtent is 40 in pumpListView. Use items whose
        // real measured height is 90 → +50/item of estimate error.
        final items = [
          for (var i = 0; i < 20; i++)
            TestRow.item(
              id: 'i$i',
              // No declared height → renderer must measure.
              builder: (_) => TestVariableItem(label: 'i$i', lines: 5),
            ),
        ];
        await pumpListView(tester, items: items, controller: controller);
        // After first layout the renderer has corrected its estimate;
        // jumping to a later offset must still produce a sane viewport
        // (no items lost above, no infinite scroll extent).
        final maxScroll0 = controller.position.maxScrollExtent;
        controller.jumpTo(maxScroll0);
        await tester.pumpAndSettle();
        // maxScrollExtent shouldn't grow unboundedly — should be
        // finite and close to the true content.
        expect(controller.position.maxScrollExtent, closeTo(maxScroll0, 200));
      },
    );

    testWidgets(
      'KeepAlive — an item that requests keepalive survives being scrolled '
      'out of the cache zone (State preserved)',
      (tester) async {
        // CountInitsCell only init'd once → State persists across
        // scrolls if kept alive. Our renderer respects KeepAlive
        // through KeepAliveParentDataMixin.
        final controller = ScrollController();
        addTearDown(controller.dispose);
        var initCount = 0;
        const keepAliveKey = ValueKey('keep-alive-cell');
        await pumpListView(
          tester,
          controller: controller,
          items: [
            TestRow.item(
              id: 'keep',
              extent: 40,
              builder: (_) =>
                  _KeepAliveCell(key: keepAliveKey, onInit: () => initCount++),
            ),
            for (var i = 0; i < 50; i++)
              TestRow.item(
                id: 'i$i',
                extent: 40,
                builder: (_) => TestFixedItem(label: 'i$i'),
              ),
          ],
        );
        expect(initCount, 1);
        // Scroll the keepalive cell way off-screen (past cacheExtent).
        controller.jumpTo(1500);
        await tester.pumpAndSettle();
        // Scroll back.
        controller.jumpTo(0);
        await tester.pumpAndSettle();
        // The cell's State should not have re-initialised.
        expect(
          initCount,
          1,
          reason: 'KeepAlive child must preserve State across off-screen',
        );
      },
    );

    testWidgets(
      'KeepAlive — a row kept alive outside the cache area is offstage, as '
      'in SliverList',
      (tester) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        const keepAliveKey = ValueKey('keep-alive-cell');
        await pumpListView(
          tester,
          controller: controller,
          items: [
            TestRow.item(
              id: 'keep',
              extent: 40,
              builder: (_) => _KeepAliveCell(key: keepAliveKey, onInit: () {}),
            ),
            for (var i = 0; i < 50; i++)
              TestRow.item(
                id: 'i$i',
                extent: 40,
                builder: (_) => TestFixedItem(label: 'i$i'),
              ),
          ],
        );
        expect(find.byKey(keepAliveKey), findsOneWidget);
        controller.jumpTo(1500);
        await tester.pumpAndSettle();
        expect(find.byKey(keepAliveKey), findsNothing);
        expect(find.byKey(keepAliveKey, skipOffstage: false), findsOneWidget);
        controller.jumpTo(0);
        await tester.pumpAndSettle();
        expect(find.byKey(keepAliveKey), findsOneWidget);
      },
    );

    testWidgets(
      'KeepAlive matrix — items WITHOUT a keepalive child are disposed when '
      'scrolled past the cache zone (no leaked State)',
      (tester) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        var initCount = 0;
        var disposeCount = 0;
        await pumpListView(
          tester,
          controller: controller,
          items: [
            TestRow.item(
              id: 'ephemeral',
              extent: 40,
              builder: (_) => _CountDisposeCell(
                onInit: () => initCount++,
                onDispose: () => disposeCount++,
              ),
            ),
            for (var i = 0; i < 100; i++)
              TestRow.item(
                id: 'i$i',
                extent: 40,
                builder: (_) => TestFixedItem(label: 'i$i'),
              ),
          ],
        );
        expect(initCount, 1);
        expect(disposeCount, 0);
        // Scroll far past the cache zone.
        controller.jumpTo(3000);
        await tester.pumpAndSettle();
        // Cell disposed since it didn't request keepalive.
        expect(disposeCount, greaterThanOrEqualTo(1));
      },
    );
  });
}

/// Cell that registers an [AutomaticKeepAlive]-style keepalive — its
/// state survives being scrolled out of the cache zone.
class _KeepAliveCell extends StatefulWidget {
  const _KeepAliveCell({required this.onInit, super.key});
  final VoidCallback onInit;
  @override
  State<_KeepAliveCell> createState() => _KeepAliveCellState();
}

class _KeepAliveCellState extends State<_KeepAliveCell>
    with AutomaticKeepAliveClientMixin<_KeepAliveCell> {
  @override
  bool get wantKeepAlive => true;
  @override
  void initState() {
    super.initState();
    widget.onInit();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return const SizedBox(height: 40, width: double.infinity);
  }
}

/// Cell that counts both init AND dispose — verifies that non-keepalive
/// items ARE released when scrolled past the cache zone (the renderer
/// doesn't leak elements).
class _CountDisposeCell extends StatefulWidget {
  const _CountDisposeCell({required this.onInit, required this.onDispose});
  final VoidCallback onInit;
  final VoidCallback onDispose;
  @override
  State<_CountDisposeCell> createState() => _CountDisposeCellState();
}

class _CountDisposeCellState extends State<_CountDisposeCell> {
  @override
  void initState() {
    super.initState();
    widget.onInit();
  }

  @override
  void dispose() {
    widget.onDispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      const SizedBox(height: 40, width: double.infinity);
}
