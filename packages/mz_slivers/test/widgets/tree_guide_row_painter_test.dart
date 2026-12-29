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

  test(
    'restingShaderFor does not poison cached keys when createShader throws '
    'and resets mirrored state on dispose',
    () {
      for (final mirrored in [false, true]) {
        final flaky = _FlakyOnceGradient(const [_rest, _active]);
        final painter = MzTreeGuideRowPainter();
        addTearDown(painter.dispose);
        painter.start(
          MzTreeGuides.solid(gradient: flaky),
          first: 0,
          last: 3,
          itemCount: 4,
          treeInfoAt: (i) => _RenderRows._infos[i],
        );
        const rect = Rect.fromLTWH(0, 0, 200, 160);
        // First call throws during createShader — keys must not be poisoned.
        expect(
          () => painter.restingShaderFor(rect, mirrored: mirrored),
          throwsStateError,
        );
        // Second call with identical (gradient, rect, mirrored) retries and
        // succeeds.
        final shader = painter.restingShaderFor(rect, mirrored: mirrored);
        expect(shader, isNotNull);
        expect(shader!.debugDisposed, isFalse);
        expect(
          painter.restingShaderFor(rect, mirrored: mirrored),
          same(shader),
        );
        // Clearing via empty rect disposes shader and resets mirrored flag.
        expect(painter.restingShaderFor(Rect.zero), isNull);
        expect(shader.debugDisposed, isTrue);
      }
    },
  );

  test(
    'paint clears cached Paint shaders in finally when drawing throws',
    () {
      final painter = MzTreeGuideRowPainter();
      addTearDown(painter.dispose);
      const guides = MzTreeGuides.solid(
        color: _rest,
        hoverColor: _hover,
        indent: 20,
        highlight: MzTreeGuideHighlight(
          glowGradient: LinearGradient(colors: [_hover, _active]),
          duration: Duration(milliseconds: 400),
        ),
      );
      painter
        ..start(
          guides,
          first: 0,
          last: 3,
          itemCount: 4,
          treeInfoAt: (i) => _RenderRows._infos[i],
          hoveredIndex: 1,
          glowProgress: 0.5,
        )
        ..moveTo(1, _RenderRows._infos[1]);

      const rect = Rect.fromLTWH(0, 40, 200, 40);
      final restShader = const LinearGradient(
        colors: [_rest, _active],
      ).createShader(rect);
      final glowShader = const LinearGradient(
        colors: [_hover, _active],
      ).createShader(rect);
      final throwing = _ThrowingLineCanvas();
      expect(
        () => painter.paint(
          throwing,
          rect,
          restingShader: restShader,
          glowShader: glowShader,
        ),
        throwsStateError,
      );
      restShader.dispose();
      glowShader.dispose();

      // Subsequent paint with null shaders must not retain disposed shaders.
      final recorded = <Shader?>[];
      painter.paint(_ShaderCaptureCanvas(recorded), rect);
      expect(recorded, isNotEmpty);
      expect(recorded.every((s) => s == null), isTrue);
    },
  );

  test(
    'active row with traceOnActive: false and non-matching alwaysGlowWhen '
    'keeps activeColor without spurious glow/halo and caches predicate',
    () {
      const infos = [
        MzTreeItemInfo(hasChildren: true, expanded: true),
        MzTreeItemInfo(depth: 1),
        MzTreeItemInfo(depth: 1),
        MzTreeItemInfo(depth: 1, isLastSibling: true),
      ];
      const rect1 = Rect.fromLTWH(0, 40, 200, 40);
      const rect3 = Rect.fromLTWH(0, 120, 200, 40);

      // 1. MzTreeGlowEffect.trace at progress 0.0 (no matching row visible)
      // and 0.5 (while row 3 glows): active row 1 stays _active (never falls
      // back to _rest) and paints no extra trace/comet strokes; predicate is
      // evaluated only once per moveTo.
      for (final progress in [0.0, 0.5]) {
        var predicateCalls = 0;
        final guides = MzTreeGuides.solid(
          color: _rest,
          activeColor: _active,
          activeIndex: 1,
          indent: 20,
          highlight: MzTreeGuideHighlight(
            traceOnActive: false,
            traceOnHover: false,
            effect: MzTreeGlowEffect.trace,
            glowColor: _hover,
            duration: const Duration(milliseconds: 400),
            alwaysGlowWhen: (i, _) {
              predicateCalls++;
              return i == 3;
            },
          ),
        );
        final painter = MzTreeGuideRowPainter();
        addTearDown(painter.dispose);
        painter
          ..start(
            guides,
            first: 0,
            last: 3,
            itemCount: 4,
            treeInfoAt: (i) => infos[i],
            glowProgress: progress,
          )
          ..moveTo(1, infos[1]);

        expect(painter.isInActiveBranch, isTrue);
        expect(painter.alwaysGlows, isFalse);
        expect(painter.isGlowing, isFalse);

        final row1Paints = <Paint>[];
        painter.paint(_PaintCaptureCanvas(row1Paints), rect1);
        expect(predicateCalls, 1);
        expect(row1Paints, hasLength(2));
        expect(
          row1Paints.every((p) => p.color.toARGB32() == _active.toARGB32()),
          isTrue,
          reason:
              'active row 1 must stay activeColor at glowProgress=$progress',
        );
        expect(row1Paints.every((p) => p.maskFilter == null), isTrue);

        // Row 3 matches alwaysGlowWhen -> glows at progress 0.5.
        painter.moveTo(3, infos[3]);
        expect(painter.alwaysGlows, isTrue);
        expect(painter.isGlowing, isTrue);
        final row3Paints = <Paint>[];
        painter.paint(_PaintCaptureCanvas(row3Paints), rect3);
        expect(predicateCalls, 2);
        if (progress > 0) {
          expect(row3Paints.length, greaterThan(2));
        }
      }

      // 2. .comet, .beam, .pulse, and blurRadius halo must NOT animate/halo
      // non-glowing active row 1 while row 3 is glowing.
      for (final highlight in [
        MzTreeGuideHighlight(
          traceOnActive: false,
          traceOnHover: false,
          glowColor: _hover,
          duration: const Duration(milliseconds: 400),
          alwaysGlowWhen: (i, _) => i == 3,
        ),
        MzTreeGuideHighlight(
          traceOnActive: false,
          traceOnHover: false,
          effect: MzTreeGlowEffect.beam,
          glowColor: _hover,
          duration: const Duration(milliseconds: 400),
          alwaysGlowWhen: (i, _) => i == 3,
        ),
        MzTreeGuideHighlight(
          traceOnActive: false,
          traceOnHover: false,
          effect: MzTreeGlowEffect.pulse,
          glowColor: _hover,
          duration: const Duration(milliseconds: 400),
          alwaysGlowWhen: (i, _) => i == 3,
        ),
        MzTreeGuideHighlight(
          traceOnActive: false,
          traceOnHover: false,
          glowColor: _hover,
          blurRadius: 4,
          duration: const Duration(milliseconds: 400),
          alwaysGlowWhen: (i, _) => i == 3,
        ),
      ]) {
        final painter = MzTreeGuideRowPainter();
        addTearDown(painter.dispose);
        painter
          ..start(
            MzTreeGuides.solid(
              color: _rest,
              activeColor: _active,
              activeIndex: 1,
              indent: 20,
              highlight: highlight,
            ),
            first: 0,
            last: 3,
            itemCount: 4,
            treeInfoAt: (i) => infos[i],
            glowProgress: 0.5,
          )
          ..moveTo(1, infos[1]);

        final row1Paints = <Paint>[];
        painter.paint(_PaintCaptureCanvas(row1Paints), rect1);
        expect(row1Paints, hasLength(2));
        expect(
          row1Paints.every(
            (p) =>
                p.color.toARGB32() == _active.toARGB32() &&
                p.maskFilter == null,
          ),
          isTrue,
        );
      }
    },
  );

  test(
    'restingShaderFor passes textDirection for AlignmentDirectional gradients '
    'and invalidates cached shader on LTR/RTL switch',
    () {
      final seenDirections = <TextDirection?>[];
      final directionalLinear = _RecordingDirectionalGradient(
        const LinearGradient(
          begin: AlignmentDirectional.centerStart,
          end: AlignmentDirectional.centerEnd,
          colors: [_rest, _active],
        ),
        seenDirections,
      );
      const directionalRadial = RadialGradient(
        center: AlignmentDirectional.topStart,
        focal: AlignmentDirectional.bottomEnd,
        colors: [_rest, _active],
      );
      const rect = Rect.fromLTWH(0, 0, 200, 120);
      const infos = [MzTreeItemInfo(depth: 1)];

      final painter = MzTreeGuideRowPainter();
      addTearDown(painter.dispose);

      // LTR normal and mirrored.
      painter.start(
        MzTreeGuides.solid(gradient: directionalLinear),
        first: 0,
        last: 0,
        itemCount: 1,
        treeInfoAt: (i) => infos[i],
      );
      final ltrShader = painter.restingShaderFor(rect);
      expect(ltrShader, isNotNull);
      expect(seenDirections, [TextDirection.ltr]);
      // Cached hit for same rect & direction.
      expect(painter.restingShaderFor(rect), same(ltrShader));
      expect(seenDirections, [TextDirection.ltr]);

      // Flipping to RTL must dispose old shader and rebuild with RTL.
      painter.start(
        MzTreeGuides.solid(gradient: directionalLinear),
        first: 0,
        last: 0,
        itemCount: 1,
        treeInfoAt: (i) => infos[i],
        textDirection: TextDirection.rtl,
      );
      final rtlShader = painter.restingShaderFor(rect);
      expect(rtlShader, isNotNull);
      expect(rtlShader, isNot(same(ltrShader)));
      expect(ltrShader!.debugDisposed, isTrue);
      expect(seenDirections, [TextDirection.ltr, TextDirection.rtl]);

      // Mirrored LinearGradient with AlignmentDirectional resolves in RTL/LTR.
      const plainDirectionalLinear = LinearGradient(
        begin: AlignmentDirectional.centerStart,
        end: AlignmentDirectional.centerEnd,
        colors: [_rest, _active],
      );
      painter.start(
        const MzTreeGuides.solid(gradient: plainDirectionalLinear),
        first: 0,
        last: 0,
        itemCount: 1,
        treeInfoAt: (i) => infos[i],
        textDirection: TextDirection.rtl,
      );
      final mirroredRtl = painter.restingShaderFor(rect, mirrored: true);
      expect(mirroredRtl, isNotNull);
      painter.start(
        const MzTreeGuides.solid(gradient: plainDirectionalLinear),
        first: 0,
        last: 0,
        itemCount: 1,
        treeInfoAt: (i) => infos[i],
      );
      final mirroredLtr = painter.restingShaderFor(rect, mirrored: true);
      expect(mirroredLtr, isNotNull);
      expect(mirroredLtr, isNot(same(mirroredRtl)));
      expect(mirroredRtl!.debugDisposed, isTrue);

      // RadialGradient with AlignmentDirectional resolves in LTR and RTL.
      painter.start(
        const MzTreeGuides.solid(gradient: directionalRadial),
        first: 0,
        last: 0,
        itemCount: 1,
        treeInfoAt: (i) => infos[i],
        textDirection: TextDirection.rtl,
      );
      final radialRtl = painter.restingShaderFor(rect);
      expect(radialRtl, isNotNull);
      painter.dispose();
      expect(radialRtl!.debugDisposed, isTrue);
    },
  );
}

class _RecordingDirectionalGradient extends Gradient {
  const _RecordingDirectionalGradient(this._inner, this.seenDirections)
    : super(colors: const [_rest, _active]);

  final Gradient _inner;
  final List<TextDirection?> seenDirections;

  @override
  Shader createShader(Rect rect, {TextDirection? textDirection}) {
    seenDirections.add(textDirection);
    return _inner.createShader(rect, textDirection: textDirection);
  }

  @override
  Gradient scale(double factor) => this;

  @override
  Gradient withOpacity(double opacity) => this;
}

class _PaintCaptureCanvas implements Canvas {
  _PaintCaptureCanvas(this.paints);

  final List<Paint> paints;

  @override
  void drawLine(Offset p1, Offset p2, Paint paint) => paints.add(
    Paint()
      ..color = paint.color
      ..strokeWidth = paint.strokeWidth
      ..shader = paint.shader
      ..maskFilter = paint.maskFilter,
  );

  @override
  void drawPath(Path path, Paint paint) => paints.add(
    Paint()
      ..color = paint.color
      ..strokeWidth = paint.strokeWidth
      ..shader = paint.shader
      ..maskFilter = paint.maskFilter,
  );

  @override
  void noSuchMethod(Invocation invocation) {}
}

class _ThrowingLineCanvas implements Canvas {
  @override
  void drawLine(Offset p1, Offset p2, Paint paint) =>
      throw StateError('canvas failure');

  @override
  void noSuchMethod(Invocation invocation) {}
}

class _ShaderCaptureCanvas implements Canvas {
  _ShaderCaptureCanvas(this.shaders);

  final List<Shader?> shaders;

  @override
  void drawLine(Offset p1, Offset p2, Paint paint) => shaders.add(paint.shader);

  @override
  void noSuchMethod(Invocation invocation) {}
}

class _FlakyOnceGradient extends Gradient {
  _FlakyOnceGradient(List<Color> colors)
    : _threw = [false],
      super(colors: colors);

  final List<bool> _threw;

  @override
  Shader createShader(Rect rect, {TextDirection? textDirection}) {
    if (!_threw[0]) {
      _threw[0] = true;
      throw StateError('transient shader creation failure');
    }
    return LinearGradient(
      colors: colors,
    ).createShader(rect, textDirection: textDirection);
  }

  @override
  Gradient scale(double factor) => this;

  @override
  Gradient withOpacity(double opacity) => this;
}
