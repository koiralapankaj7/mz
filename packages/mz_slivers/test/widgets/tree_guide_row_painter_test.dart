import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_slivers/mz_slivers.dart';

const _rest = Color(0xff94a3b8);
const _hover = Color(0xfff59e0b);
const _active = Color(0xff2563eb);

/// A box that paints four rows of a tree itself, as a table does.
class _Rows extends LeafRenderObjectWidget {
  const _Rows(this.guides, {this.hoveredIndex});
  final MzTreeGuides guides;
  final int? hoveredIndex;

  @override
  _RenderRows createRenderObject(BuildContext context) =>
      _RenderRows(guides, hoveredIndex);

  @override
  void updateRenderObject(BuildContext context, _RenderRows renderObject) =>
      renderObject
        ..guides = guides
        ..hoveredIndex = hoveredIndex
        ..markNeedsPaint();
}

class _RenderRows extends RenderBox {
  _RenderRows(this.guides, this.hoveredIndex);
  MzTreeGuides guides;
  int? hoveredIndex;
  final MzTreeGuideRowPainter painter = MzTreeGuideRowPainter();
  Shader? shader;

  static const _infos = [
    MzTreeItemInfo(hasChildren: true, expanded: true),
    MzTreeItemInfo(depth: 1),
    MzTreeItemInfo(depth: 1, isLastSibling: true),
    MzTreeItemInfo(),
  ];

  @override
  Size computeDryLayout(BoxConstraints constraints) => const Size(200, 160);

  @override
  void performLayout() => size = const Size(200, 160);

  @override
  void paint(PaintingContext context, Offset offset) {
    painter.start(
      guides,
      first: 0,
      last: 3,
      itemCount: 4,
      treeInfoAt: (i) => _infos[i],
      hoveredIndex: hoveredIndex,
    );
    for (var i = 0; i < 4; i++) {
      painter
        ..moveTo(i, _infos[i])
        ..paint(
          context.canvas,
          offset + Offset(0, i * 40) & const Size(200, 40),
          restingShader: shader = painter.restingShaderFor(offset & size),
        );
    }
  }

  @override
  void dispose() {
    painter.dispose();
    super.dispose();
  }
}

Future<_RenderRows> _pump(WidgetTester tester, _Rows rows) async {
  await tester.pumpWidget(Center(child: rows));
  return tester.renderObject(find.byType(_Rows));
}

void main() {
  testWidgets('MzTreeGuideRowPainter paints the guides of a box that paints '
      'its own rows', (tester) async {
    final box = await _pump(
      tester,
      const _Rows(MzTreeGuides.solid(color: _rest, indent: 20)),
    );
    expect(
      box,
      paints
        ..line(p1: const Offset(10, 40), p2: const Offset(10, 80), color: _rest)
        ..line(p1: const Offset(10, 60), p2: const Offset(20, 60))
        ..line(p1: const Offset(10, 80), p2: const Offset(10, 100))
        ..line(p1: const Offset(10, 100), p2: const Offset(20, 100)),
    );
    expect(box, paintsExactlyCountTimes(#drawLine, 4));
  });

  testWidgets('the hovered and the active branch have their colors', (
    tester,
  ) async {
    const guides = MzTreeGuides.solid(
      color: _rest,
      hoverColor: _hover,
      indent: 20,
    );
    var box = await _pump(tester, const _Rows(guides, hoveredIndex: 1));
    expect(
      box,
      paints
        ..line(p1: const Offset(10, 40), color: _hover)
        ..line(p1: const Offset(10, 60), color: _hover)
        ..line(p1: const Offset(10, 80), color: _rest),
    );
    box = await _pump(
      tester,
      _Rows(guides.copyWith(activeIndex: 0, activeColor: _active)),
    );
    expect(box.painter.activeSpan, (0, 2));
    expect(
      box,
      paints
        ..line(p1: const Offset(10, 40), color: _active)
        ..line(p1: const Offset(10, 60), color: _active)
        ..line(p1: const Offset(10, 80), color: _active),
    );
  });

  testWidgets('a branch whose known span is elsewhere is not looked for', (
    tester,
  ) async {
    var reads = 0;
    final painter = MzTreeGuideRowPainter();
    addTearDown(painter.dispose);
    void start((int, int) span) => painter.start(
      const MzTreeGuides.solid(activeIndex: 0),
      first: 2,
      last: 2,
      itemCount: 4,
      treeInfoAt: (i) {
        reads++;
        return _RenderRows._infos[i];
      },
      activeSpan: span,
    );
    start((0, 1));
    expect(reads, 0);
    expect(painter.activeSpan, isNull);
    start((0, 2));
    expect(reads, greaterThan(0));
    painter.moveTo(2, _RenderRows._infos[2]);
    expect(painter.isInActiveBranch, isTrue);
    expect(painter.hasActiveGuide, isTrue);
  });

  test('the hovered and the active row are in their branch without a guide of '
      'their own', () {
    final painter = MzTreeGuideRowPainter();
    addTearDown(painter.dispose);
    for (final (hovered, active) in [(3, null), (null, 3), (3, 3)]) {
      painter.start(
        MzTreeGuides.solid(activeIndex: active),
        first: 0,
        last: 3,
        itemCount: 4,
        treeInfoAt: (i) => _RenderRows._infos[i],
        hoveredIndex: hovered,
      );
      for (var i = 0; i < 4; i++) {
        painter.moveTo(i, _RenderRows._infos[i]);
        expect(painter.isInHoveredBranch, i == hovered);
        expect(painter.isInActiveBranch, i == active);
        expect(painter.hasHoveredGuide || painter.hasActiveGuide, isFalse);
      }
    }
  });

  test('only the rows given to start can be gone to', () {
    final painter = MzTreeGuideRowPainter();
    addTearDown(painter.dispose);
    void start(int first, int last) => painter.start(
      const MzTreeGuides.solid(activeIndex: 0),
      first: first,
      last: last,
      itemCount: 4,
      treeInfoAt: (i) => _RenderRows._infos[i],
    );
    void moveTo(int index) => painter.moveTo(index, _RenderRows._infos[index]);
    start(0, 3);
    moveTo(3);
    start(1, 2);
    moveTo(1);
    moveTo(2);
    expect(() => moveTo(0), throwsAssertionError);
    expect(() => moveTo(3), throwsAssertionError);
  });

  testWidgets('the shader of the gradient stays until the gradient or its '
      'place changes', (tester) async {
    const first = LinearGradient(colors: [_rest, _active]);
    const second = LinearGradient(colors: [_hover, _active]);
    final box = await _pump(
      tester,
      const _Rows(MzTreeGuides.solid(gradient: first)),
    );
    final shader = box.shader;
    expect(shader, isNotNull);
    box.markNeedsPaint();
    await tester.pump();
    expect(box.shader, same(shader));

    await _pump(tester, const _Rows(MzTreeGuides.solid(gradient: second)));
    expect(box.shader, isNot(same(shader)));
    expect(shader!.debugDisposed, isTrue);

    final last = box.shader!;
    await tester.pumpWidget(const SizedBox());
    expect(last.debugDisposed, isTrue);
  });
}
