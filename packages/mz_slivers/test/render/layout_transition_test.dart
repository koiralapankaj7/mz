import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/render/layout_transition.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';
import 'package:mz_slivers/src/widgets/sliver.dart';

import '../support/test_host.dart';
import '../support/test_rows.dart';

const _grid = MzGridLayout(
  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
    crossAxisCount: 4,
    mainAxisExtent: 40,
  ),
);

Widget _host(
  MzSliverLayout layout, {
  Duration? duration,
  bool header = false,
  Key? key,
}) => testHost([
  MzSliver(
    key: key,
    layoutTransition: AnimationStyle(duration: duration, curve: Curves.linear),
    delegate: testIndexed(
      itemCount: 40,
      idAt: (i) => header && i == 0 ? 'h' : 'r$i',
      kindAt: (i) => header && i == 0 ? TestRowKind.header : TestRowKind.item,
      sectionIdAt: (i) => header && i > 0 ? 'h' : null,
      extentAt: (_) => 40,
      itemBuilder: (_, i) =>
          SizedBox(height: 40, child: Text(header && i == 0 ? 'h' : 'r$i')),
    ),
    layout: layout,
  ),
]);

/// Where item [label] is painted: its repaint boundary's layer offset.
Offset _painted(WidgetTester tester, String label) {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    rowBoundary(find.text(label)),
  );
  return (boundary.debugLayer! as OffsetLayer).offset;
}

void main() {
  testWidgets('items slide from their list places to their grid cells', (
    tester,
  ) async {
    const duration = Duration(milliseconds: 300);
    await tester.pumpWidget(_host(const MzListLayout(), duration: duration));
    final origin = _painted(tester, 'r0');
    // List: r5 is the sixth row.
    expect(_painted(tester, 'r5') - origin, const Offset(0, 200));

    await tester.pumpWidget(_host(_grid, duration: duration));
    // First frame of the change: still painted at the list place.
    expect(_painted(tester, 'r5') - origin, const Offset(0, 200));

    await tester.pump(const Duration(milliseconds: 150));
    final mid = _painted(tester, 'r5') - origin;
    // Grid: r5 is row 1, column 1 (cells 200 wide).
    const end = Offset(200, 40);
    expect(mid.dx, closeTo(end.dx / 2, 30));
    expect(mid.dy, closeTo((200 + end.dy) / 2, 30));

    await tester.pump(const Duration(milliseconds: 200));
    expect(_painted(tester, 'r5') - origin, end);
    // Settled: hit testing and localToGlobal use the final geometry (while
    // sliding they follow the painted position, see
    // render/render_mz_sliver_focus_test.dart).
    expect(
      tester.getTopLeft(find.text('r5')) - tester.getTopLeft(find.text('r0')),
      end,
    );
  });

  testWidgets('without a duration the change is immediate', (tester) async {
    await tester.pumpWidget(_host(const MzListLayout()));
    final origin = _painted(tester, 'r0');
    await tester.pumpWidget(_host(_grid));
    expect(_painted(tester, 'r5') - origin, const Offset(200, 40));
  });

  testWidgets('animation frames repaint without laying out', (tester) async {
    final key = GlobalKey();
    const duration = Duration(milliseconds: 300);
    await tester.pumpWidget(
      _host(const MzListLayout(), duration: duration, key: key),
    );
    await tester.pumpWidget(_host(_grid, duration: duration, key: key));
    final render = tester.renderObject<RenderMzSliver>(
      find.descendant(of: find.byKey(key), matching: find.byType(RawMzSliver)),
    );
    final layouts = render.debugFullLayouts;
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    expect(render.debugFullLayouts, layouts);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a pinned header does not move', (tester) async {
    const duration = Duration(milliseconds: 300);
    await tester.pumpWidget(
      _host(const MzListLayout(), duration: duration, header: true),
    );
    final before = _painted(tester, 'h');
    await tester.pumpWidget(_host(_grid, duration: duration, header: true));
    await tester.pump(const Duration(milliseconds: 100));
    expect(_painted(tester, 'h'), before);
  });

  testWidgets('items the change brings into view slide in with the rest', (
    tester,
  ) async {
    const duration = Duration(milliseconds: 300);
    await tester.pumpWidget(_host(const MzListLayout(), duration: duration));
    final origin = _painted(tester, 'r0');
    // r30 was not mounted in the list (row 30, far below the viewport).
    expect(find.text('r30'), findsNothing);

    await tester.pumpWidget(_host(_grid, duration: duration));
    // Starts where the list placed it.
    expect(_painted(tester, 'r30') - origin, const Offset(0, 1200));

    await tester.pump(const Duration(milliseconds: 150));
    final mid = _painted(tester, 'r30') - origin;
    // Grid: r30 is row 7, column 2.
    const end = Offset(400, 280);
    expect(mid.dx, closeTo(end.dx / 2, 30));
    expect(mid.dy, closeTo((1200 + end.dy) / 2, 30));

    await tester.pump(const Duration(milliseconds: 200));
    expect(_painted(tester, 'r30') - origin, end);
  });

  testWidgets('items the change moves out of view slide out, then unmount', (
    tester,
  ) async {
    const duration = Duration(milliseconds: 300);
    await tester.pumpWidget(_host(_grid, duration: duration));
    final origin = _painted(tester, 'r0');
    expect(_painted(tester, 'r30') - origin, const Offset(400, 280));

    await tester.pumpWidget(_host(const MzListLayout(), duration: duration));
    // Still mounted and painted at its grid cell on the first frame.
    expect(_painted(tester, 'r30') - origin, const Offset(400, 280));
    await tester.pump(const Duration(milliseconds: 150));
    final mid = _painted(tester, 'r30') - origin;
    expect(mid.dx, closeTo(200, 30));
    expect(mid.dy, closeTo((280 + 1200) / 2, 30));

    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(find.text('r30'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a data edit in the same update starts from the painted cell', (
    tester,
  ) async {
    MzSliverChildDelegate rows(List<String> ids) => testIndexed(
      itemCount: ids.length,
      dataVersion: ids,
      idAt: (i) => ids[i],
      extentAt: (_) => 40,
      itemBuilder: (_, i) => SizedBox(height: 40, child: Text(ids[i])),
    );
    Widget host(MzSliverChildDelegate data, MzSliverLayout layout) =>
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 400,
              height: 600,
              child: CustomScrollView(
                slivers: [
                  MzSliver(
                    delegate: data,
                    layout: layout,
                    layoutTransition: const AnimationStyle(
                      duration: Duration(milliseconds: 300),
                      curve: Curves.linear,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );

    final ids = [for (var i = 0; i < 40; i++) 'r$i'];
    await tester.pumpWidget(host(rows(ids), _grid));
    // r6 is the third cell of the second row.
    expect(tester.getTopLeft(find.text('r6')), const Offset(200, 40));

    // The insert shifts every item index by one before the layout change
    // captures where the items were painted.
    await tester.pumpWidget(host(rows(['new', ...ids]), const MzListLayout()));
    expect(tester.getTopLeft(find.text('r6')), const Offset(200, 40));

    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('r6')), const Offset(0, 280));
  });

  testWidgets('semantics rects follow the sliding rows', (tester) async {
    final semantics = tester.ensureSemantics();
    // The row's rect in the list's coordinates (its ancestors up to the
    // view add no transform here).
    Rect globalRect(SemanticsNode node) => MatrixUtils.transformRect(
      node.transform ?? Matrix4.identity(),
      node.rect,
    );

    const duration = Duration(milliseconds: 300);
    await tester.pumpWidget(_host(const MzListLayout(), duration: duration));
    final start = globalRect(tester.getSemantics(find.text('r5')));

    await tester.pumpWidget(_host(_grid, duration: duration));
    await tester.pump(const Duration(milliseconds: 150));
    // Midway, the screen reader's rect is where the row paints now, not
    // where it was laid out or where it started.
    final painted = tester.getTopLeft(find.text('r5'));
    final mid = globalRect(tester.getSemantics(find.text('r5')));
    expect(mid.topLeft, isNot(start.topLeft));
    expect(mid.left, closeTo(painted.dx, 0.5));
    expect(mid.top, closeTo(painted.dy, 0.5));

    await tester.pumpAndSettle();
    semantics.dispose();
  });

  testWidgets(
    'resyncVsync, debugFillProperties, uniform-cross estimate, and null tick',
    (tester) async {
      const duration = Duration(milliseconds: 300);
      // 1. Transition from uniform-cross MzListLayout (uniformCrossAxis ->
      //    _oldCross == null) to 4-col grid so new items hit line 178.
      const listLayout = MzListLayout(itemExtent: 40);
      await tester.pumpWidget(_host(listLayout, duration: duration));
      await tester.pumpWidget(_host(_grid, duration: duration));
      await tester.pump(const Duration(milliseconds: 50));

      final render = tester.renderObject<RenderMzSliver>(find.byType(MzSliver));
      // 2. debugFillProperties includes layoutTransitionDuration/Curve/active.
      final diag = render.toDiagnosticsNode().toStringDeep();
      expect(diag, contains('layoutTransitionDuration'));
      expect(diag, contains('transitionActive'));

      // 3. Swap vsync via RawMzSliver -> hits updateFrom vsync branch &
      //    MzLayoutTransition.resyncVsync().
      const altVsync = TestVSync();
      final sliver = tester.widget<MzSliver>(find.byType(MzSliver));
      render.updateFrom(
        RawMzSliver(list: sliver, vsync: altVsync, reorderEngine: null),
        TextDirection.ltr,
      );
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpAndSettle();

      // 4. Directly exercise MzLayoutTransition._tick when duration turns null.
      final tr = MzLayoutTransition(render)
        ..configure(const Duration(milliseconds: 200), Curves.linear)
        ..capture();
      await tester.pumpWidget(_host(listLayout, duration: duration));
      tr
        ..start()
        ..duration = null;
      await tester.pump(const Duration(milliseconds: 16));
      expect(tr.active, isFalse);
      tr.dispose();

      // 5. Variable-height list (_oldPlaces == null, _oldCross == null) -> grid
      //    with cacheExtent: 0 so grid mounts items unmounted in list -> hits
      //    lines 113, 116, 178; masonry (_oldCross != null) -> grid hits
      //    lines 120, 179; zero-shift relayout hits lines 138-139.
      Widget varHost(MzSliverLayout layout) => Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 400,
            height: 240,
            child: CustomScrollView(
              scrollCacheExtent: const ScrollCacheExtent.pixels(0),
              slivers: [
                MzSliver(
                  layoutTransition: const AnimationStyle(
                    duration: duration,
                    curve: Curves.linear,
                  ),
                  layout: layout,
                  delegate: testIndexed(
                    itemCount: 80,
                    idAt: (i) => 'v$i',
                    itemBuilder: (_, i) => SizedBox(
                      height: i.isEven ? 40 : 60,
                      child: Text('v$i'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpWidget(
        varHost(const MzListLayout(padding: EdgeInsets.only(left: 8))),
      );
      await tester.pumpWidget(varHost(_grid));
      await tester.pumpAndSettle();

      await tester.pumpWidget(
        varHost(
          const MzMasonryLayout(
            gridDelegate: MzMasonryGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
            ),
          ),
        ),
      );
      await tester.pumpWidget(varHost(_grid));
      await tester.pumpAndSettle();

      // No-op relayout (same final positions -> shift.isEmpty, lines 138-139).
      await tester.pumpWidget(
        _host(const MzListLayout(estimatedItemExtent: 41), duration: duration),
      );
      await tester.pumpWidget(
        _host(const MzListLayout(estimatedItemExtent: 42), duration: duration),
      );
      await tester.pumpAndSettle();
    },
  );
}
