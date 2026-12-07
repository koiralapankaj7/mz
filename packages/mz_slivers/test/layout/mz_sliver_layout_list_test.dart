import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';

import '../support/layout_harness.dart';
import '../support/test_rows.dart';

RecordingSink _layout(
  MzSliverLayout layout,
  int itemCount,
  FakeItems items, {
  SliverConstraints? constraints,
  TextDirection textDirection = TextDirection.ltr,
}) {
  final sink = RecordingSink();
  sink.totalExtent = layout.computeLayout(
    constraints: constraints ?? sliverConstraints(),
    textDirection: textDirection,
    itemCount: itemCount,
    items: items,
    sink: sink,
  );
  return sink;
}

void main() {
  test('flags', () {
    const layout = MzListLayout();
    expect(layout.itemsHaveUniformCrossAxis, isTrue);
    expect(layout.itemsHaveRigidMainExtent, isFalse);
    expect(layout.supportsTwoAxisReorder, isFalse);
    expect(layout.estimatedItemExtent, isNull);
  });

  test('asserts a non-finite or negative spacing', () {
    for (final value in [-1.0, double.infinity, double.nan]) {
      expect(() => MzListLayout(spacing: value), throwsAssertionError);
    }
  });

  test('computeLayout stacks items top-to-bottom', () {
    final sink = _layout(
      const MzListLayout(),
      3,
      FakeItems(extents: {0: 40, 1: 60, 2: 80}),
    );
    expect(sink.naturalOffsets, [0, 40, 100]);
    expect(sink.extents, [40, 60, 80]);
    expect(sink.crossExtents, [400, 400, 400]);
    expect(sink.totalExtent, 180);
  });

  test('computeLayout honours spacing between items', () {
    final sink = _layout(const MzListLayout(spacing: 12), 2, FakeItems());
    expect(sink.naturalOffsets, [0, 52]);
    expect(sink.totalExtent, 92);
  });

  test('computeLayout honours horizontal padding for items', () {
    final sink = _layout(
      const MzListLayout(padding: EdgeInsets.symmetric(horizontal: 8)),
      1,
      FakeItems(),
    );
    expect(sink.crossOffsets[0], 8);
    expect(sink.crossExtents[0], 384);
  });

  test('pins come from kindOf, once per item', () {
    final items = FakeItems(
      kinds: {0: TestRowKind.header, 3: TestRowKind.footer},
    );
    final sink = _layout(
      const MzListLayout(padding: EdgeInsets.fromLTRB(4, 5, 6, 7)),
      4,
      items,
    );
    expect(items.kindReads, [0, 1, 2, 3]);
    expect(sink.rects, [
      (0, 0, 400, 40),
      (4, 45, 390, 40),
      (4, 85, 390, 40),
      (0, 132, 400, 40),
    ]);
    expect(sink.totalExtent, 172);
  });

  group('padding resolves like SliverPadding', () {
    const padding = EdgeInsets.fromLTRB(1, 2, 3, 4);

    test('scrolling down: top leads, left starts the cross axis', () {
      final sink = _layout(
        const MzListLayout(padding: padding),
        1,
        FakeItems(),
      );
      expect(sink.rects.single, (1, 2, 396, 40));
      expect(sink.totalExtent, 46);
    });

    test('scrolling up: bottom leads', () {
      final sink = _layout(
        const MzListLayout(padding: padding),
        1,
        FakeItems(),
        constraints: sliverConstraints(axisDirection: AxisDirection.up),
      );
      expect(sink.rects.single, (1, 4, 396, 40));
    });

    test('scrolling right: left leads, top starts the cross axis', () {
      final sink = _layout(
        const MzListLayout(padding: padding),
        1,
        FakeItems(),
        constraints: sliverConstraints(
          axisDirection: AxisDirection.right,
          crossAxisDirection: AxisDirection.down,
        ),
      );
      expect(sink.rects.single, (2, 1, 394, 40));
      expect(sink.totalExtent, 44);
    });

    test('scrolling left: right leads', () {
      final sink = _layout(
        const MzListLayout(padding: padding),
        1,
        FakeItems(),
        constraints: sliverConstraints(
          axisDirection: AxisDirection.left,
          crossAxisDirection: AxisDirection.down,
        ),
      );
      expect(sink.rects.single, (2, 3, 394, 40));
    });

    test('directional padding follows the text direction', () {
      const directional = MzListLayout(
        padding: EdgeInsetsDirectional.only(start: 10),
      );
      expect(_layout(directional, 1, FakeItems()).crossOffsets[0], 10);
      expect(
        _layout(
          directional,
          1,
          FakeItems(),
          textDirection: TextDirection.rtl,
        ).crossOffsets[0],
        0,
      );
    });
  });

  testWidgets('padding insets the left edge of a horizontal list', (
    tester,
  ) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: CustomScrollView(
          scrollDirection: Axis.horizontal,
          slivers: [
            MzSliver(
              delegate: testRows([
                TestRow.item(
                  id: 'a',
                  builder: (_) =>
                      const SizedBox(key: ValueKey('cell-a'), width: 40),
                ),
              ]),
              layout: const MzListLayout(padding: EdgeInsets.only(left: 20)),
            ),
          ],
        ),
      ),
    );
    expect(
      tester.getRect(find.byKey(const ValueKey('cell-a'))),
      const Rect.fromLTRB(20, 0, 60, 600),
    );
  });

  testWidgets('a text direction change relayouts directional padding', (
    tester,
  ) async {
    Widget list(TextDirection direction) => Directionality(
      textDirection: direction,
      child: CustomScrollView(
        slivers: [
          MzSliver(
            delegate: testRows([
              TestRow.item(id: 'a', builder: (_) => const Text('a')),
            ]),
            layout: const MzListLayout(
              padding: EdgeInsetsDirectional.only(start: 30),
            ),
          ),
        ],
      ),
    );
    await tester.pumpWidget(list(TextDirection.ltr));
    expect(tester.getRect(find.text('a')).left, 30);
    await tester.pumpWidget(list(TextDirection.rtl));
    expect(tester.getRect(find.text('a')).right, 770);
  });

  test('applyExtentChanges shifts later items and the total', () {
    const layout = MzListLayout(padding: EdgeInsets.symmetric(vertical: 5));
    final items = FakeItems();
    final sink = _layout(layout, 3, items);
    expect(sink.totalExtent, 130);
    layout.applyExtentChanges(
      extents: {1: 60},
      constraints: sliverConstraints(),
      textDirection: TextDirection.ltr,
      itemCount: 3,
      items: items,
      sink: sink,
    );
    expect(sink.naturalOffsets, [5, 45, 105]);
    expect(sink.totalExtent, 150);
  });

  group('shouldRelayout and shouldRepaint', () {
    test('compare spacing and padding', () {
      const base = MzListLayout(spacing: 4);
      expect(base.shouldRelayout(const MzListLayout(spacing: 4)), isFalse);
      expect(base.shouldRelayout(const MzListLayout(spacing: 8)), isTrue);
      expect(
        base.shouldRelayout(
          const MzListLayout(spacing: 4, padding: EdgeInsets.all(8)),
        ),
        isTrue,
      );
    });

    test('a divider change repaints only', () {
      const plain = MzListLayout();
      const divided = MzListLayout(
        divider: MzSliverDivider(color: Color(0xFF000000)),
      );
      expect(divided.shouldRelayout(plain), isFalse);
      expect(divided.shouldRepaint(plain), isTrue);
      expect(plain.shouldRepaint(const MzListLayout()), isFalse);
    });

    testWidgets('an equal new instance neither lays out nor paints again', (
      tester,
    ) async {
      var paints = 0;
      final data = testRows([
        TestRow.item(
          id: 'a',
          builder: (_) => CustomPaint(
            painter: _CountingPainter(() => paints++),
            child: const SizedBox(height: 40),
          ),
        ),
      ]);
      Widget list() => Directionality(
        textDirection: TextDirection.ltr,
        child: CustomScrollView(
          slivers: [
            MzSliver(
              delegate: data,
              // A new, equal instance on every build.
              // ignore: prefer_const_constructors
              layout: MzListLayout(spacing: 1),
              addRepaintBoundaries: false,
            ),
          ],
        ),
      );
      await tester.pumpWidget(list());
      final renderer = tester.renderObject<RenderSliver>(find.byType(MzSliver));
      paints = 0;
      await tester.pumpWidget(list());
      expect(renderer.debugNeedsLayout, isFalse);
      expect(paints, 0);
    });
  });

  test('toString lists the fields', () {
    expect(
      const MzListLayout(spacing: 2).toString(),
      'MzListLayout(spacing: 2.0, padding: EdgeInsets.zero, '
      'divider: null, itemExtent: null, estimatedItemExtent: null, '
      'estimatedHeaderExtent: null)',
    );
    expect(
      const MzSliverDivider(color: Color(0xFF000000)).toString(),
      startsWith('MzSliverDivider(color: '),
    );
  });

  testWidgets('a layout paints its own decorations over the rows', (
    tester,
  ) async {
    const color = Color(0xFF00FF00);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: CustomScrollView(
          slivers: [
            MzSliver(
              delegate: testRows([
                for (var i = 0; i < 3; i++)
                  TestRow.item(
                    id: 'r$i',
                    extent: 40,
                    builder: (_) => const SizedBox(height: 40),
                  ),
              ]),
              layout: const _MarkingLayout(color),
            ),
          ],
        ),
      ),
    );
    // A 2-px mark at the end of each row, across the cross axis.
    expect(
      find.byType(MzSliver).evaluate().single.renderObject,
      paints
        ..rect(rect: const Rect.fromLTRB(0, 38, 800, 40), color: color)
        ..rect(rect: const Rect.fromLTRB(0, 78, 800, 80), color: color)
        ..rect(rect: const Rect.fromLTRB(0, 118, 800, 120), color: color),
    );
  });

  test('MzSliverDivider asserts its insets', () {
    expect(
      () => MzSliverDivider(color: const Color(0xFF000000), indent: -1),
      throwsAssertionError,
    );
    expect(
      () => MzSliverDivider(color: const Color(0xFF000000), endIndent: -1),
      throwsAssertionError,
    );
    const black = Color(0xFF000000);
    for (final value in [double.infinity, double.nan]) {
      expect(
        () => MzSliverDivider(color: black, thickness: value),
        throwsAssertionError,
      );
      expect(
        () => MzSliverDivider(color: black, indent: value),
        throwsAssertionError,
      );
      expect(
        () => MzSliverDivider(color: black, endIndent: value),
        throwsAssertionError,
      );
    }
  });

  test('MzListLayout.paint uses public MzSliverPaintContext fallback', () {
    const divider = MzSliverDivider(
      color: Color(0xFF123456),
      thickness: 2,
      indent: 6,
      endIndent: 4,
    );
    const layout = MzListLayout(
      spacing: 8,
      padding: EdgeInsets.symmetric(horizontal: 10),
      divider: divider,
    );
    final ctx = _PlainPaintContext(
      itemCount: 4,
      paintedItems: const [0, 1, 2, 3],
      pinned: const {0},
      ends: const [30, 70, 118, 166],
    );
    layout.paint(ctx);
    // Item 0 is pinned (skipped), item 3 is last (skipped), items 1 & 2 paint.
    expect(ctx.fills, [
      (73.0, 75.0, 16.0, 386.0, const Color(0xFF123456)),
      (121.0, 123.0, 16.0, 386.0, const Color(0xFF123456)),
    ]);
  });
}

class _PlainPaintContext implements MzSliverPaintContext {
  _PlainPaintContext({
    required this.itemCount,
    required this.paintedItems,
    required this.pinned,
    required this.ends,
  });

  final Set<int> pinned;
  final List<double> ends;
  final List<(double, double, double, double, Color)> fills = [];

  @override
  Canvas get canvas => throw UnimplementedError();

  @override
  SliverConstraints get constraints => sliverConstraints();

  @override
  final int itemCount;

  @override
  final List<int> paintedItems;

  @override
  bool pinsAt(int index) => pinned.contains(index);

  @override
  double paintedEndOf(int index) => ends[index];

  @override
  void fillSpan(
    double start,
    double end,
    double crossStart,
    double crossEnd,
    Color color,
  ) => fills.add((start, end, crossStart, crossEnd, color));
}

class _CountingPainter extends CustomPainter {
  _CountingPainter(this.onPaint);

  final VoidCallback onPaint;

  @override
  void paint(Canvas canvas, Size size) => onPaint();

  @override
  bool shouldRepaint(_CountingPainter oldDelegate) => false;
}

/// A list layout that marks the end of each row it paints over.
class _MarkingLayout extends MzSliverLayout {
  const _MarkingLayout(this.color);

  final Color color;

  @override
  double computeLayout({
    required SliverConstraints constraints,
    required TextDirection textDirection,
    required int itemCount,
    required MzItemExtentSource items,
    required MzItemLayoutSink sink,
  }) => const MzListLayout().computeLayout(
    constraints: constraints,
    textDirection: textDirection,
    itemCount: itemCount,
    items: items,
    sink: sink,
  );

  @override
  bool shouldRelayout(_MarkingLayout oldLayout) => false;

  @override
  void paint(MzSliverPaintContext context) {
    for (final i in [...context.paintedItems]..sort()) {
      final end = context.paintedEndOf(i);
      context.fillSpan(
        end - 2,
        end,
        0,
        context.constraints.crossAxisExtent,
        color,
      );
    }
  }
}
