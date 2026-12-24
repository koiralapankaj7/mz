import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';
import 'package:mz_slivers/src/render/render_parent_data.dart';
import 'package:mz_slivers/src/widgets/sliver.dart';

import '../support/test_rows.dart';

void main() {
  group('clipping', _painterClipTests);
  group('paint order', _paintOrderTests);
  group('painter branch coverage', _painterBranchCoverageTests);
}

void _painterBranchCoverageTests() {
  testWidgets(
    'sectionVisualForItem covers gradient and extreme cross-axis margin scale',
    (tester) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 200,
              height: 240,
              child: CustomScrollView(
                slivers: [
                  MzSliver(
                    sectionDecoration: const MzSectionDecoration(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [Color(0xFF112233), Color(0xFF445566)],
                        ),
                      ),
                      margin: EdgeInsets.symmetric(horizontal: 150),
                    ),
                    delegate: MzSliverChildBuilderDelegate(
                      childCount: 6,
                      itemKindBuilder: (i) => i == 0
                          ? const MzSliverItemKind.header(level: 0)
                          : MzSliverItemKind.item,
                      itemExtentBuilder: (_) => 40,
                      builder: (_, i) =>
                          SizedBox(height: 40, child: Text('g$i')),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      final render = tester.renderObject<RenderMzSliver>(
        find.byType(MzSliver, skipOffstage: false),
      );
      final vis = render.sectionVisualForItem(1);
      expect(vis, isNotNull);
      expect(vis!.gradient, isA<LinearGradient>());
      // Horizontal margins 150+150=300 > 200 cross size -> scaled down to fit.
      expect(vis.clipInset.horizontal, closeTo(200, 0.5));
    },
  );

  testWidgets('paint on invisible sliver disposes paint layers cleanly', (
    tester,
  ) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 200,
            height: 200,
            child: CustomScrollView(
              slivers: [
                const SliverToBoxAdapter(child: SizedBox(height: 1000)),
                MzSliver(
                  delegate: MzSliverChildBuilderDelegate(
                    childCount: 5,
                    itemExtentBuilder: (_) => 40,
                    builder: (_, i) => SizedBox(height: 40, child: Text('o$i')),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final render = tester.renderObject<RenderMzSliver>(
      find.byType(MzSliver, skipOffstage: false),
    );
    expect(render.geometry!.visible, isFalse);
    final layer = OffsetLayer();
    final ctx = _ClipAuditContext(layer, const Rect.fromLTWH(0, 0, 200, 200));
    render.paint(ctx, Offset.zero);
    ctx.finish();
    layer.dispose();
  });

  testWidgets(
    'dividers clip to single/nested rounded cards, empty cards, and pinsAt',
    (tester) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 240,
            height: 480,
            child: CustomScrollView(
              slivers: [
                MzSliver(
                  layout: const MzListLayout(
                    divider: MzSliverDivider(color: Color(0xFF888888)),
                  ),
                  sectionDecoration: MzSectionDecoration.builder((info) {
                    if (info.depth == 0) {
                      return const MzSectionDecoration(
                        decoration: ShapeDecoration(
                          color: Color(0xFFEFEFEF),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.all(Radius.circular(14)),
                          ),
                        ),
                        margin: EdgeInsets.only(left: 8),
                      );
                    }
                    // Inner section with right-only margin creates corners
                    // owned by `b` in _intersectRRect (own == 2) AND tests
                    // nested dividerClipFor intersection & empty clip (sec 6).
                    return MzSectionDecoration(
                      decoration: BoxDecoration(
                        color: const Color(0xFFDDDDDD),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      margin: info.headerIndex == 6
                          ? const EdgeInsets.symmetric(horizontal: 200)
                          : const EdgeInsets.only(right: 12),
                    );
                  }),
                  delegate: MzSliverChildBuilderDelegate(
                    childCount: 12,
                    itemKindBuilder: (i) => switch (i) {
                      0 => const MzSliverItemKind.header(level: 0),
                      1 || 6 => const MzSliverItemKind.header(level: 1),
                      _ => MzSliverItemKind.item,
                    },
                    itemExtentBuilder: (_) => 40,
                    builder: (_, i) => SizedBox(height: 40, child: Text('d$i')),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      final render = tester.renderObject<RenderMzSliver>(
        find.byType(MzSliver, skipOffstage: false),
      );
      expect(render.pinsAt(0), isTrue);
      expect(render.pinsAt(2), isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'MzSliverPaintContext.paintedItems supports nested/repeated iteration, '
    'is unmodifiable, and guards canvas/fillSpan outside paint',
    (tester) async {
      MzSliverPaintContext? captured;
      var nestedPairs = 0;
      var firstSnapshot = const <int>[];
      var secondSnapshot = const <int>[];

      final layout = _PaintedItemsAuditLayout((context) {
        captured = context;
        firstSnapshot = List<int>.of(context.paintedItems);
        secondSnapshot = List<int>.of(context.paintedItems);
        nestedPairs = 0;
        for (final a in context.paintedItems) {
          for (final b in context.paintedItems) {
            if (a >= 0 && b >= 0) nestedPairs++;
          }
        }
        expect(() => context.paintedItems.add(999), throwsUnsupportedError);
        expect(() => context.paintedItems.clear(), throwsUnsupportedError);
        // Valid fillSpan inside paint works cleanly.
        if (context.paintedItems.isNotEmpty) {
          final end = context.paintedEndOf(context.paintedItems.first);
          context.fillSpan(end, end + 2, 0, 10, const Color(0xFF000000));
        }
      });

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 240,
            height: 200,
            child: CustomScrollView(
              slivers: [
                MzSliver(
                  layout: layout,
                  delegate: MzSliverChildBuilderDelegate(
                    childCount: 6,
                    itemExtent: 40,
                    builder: (_, i) => SizedBox(height: 40, child: Text('p$i')),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
      expect(captured, isNotNull);
      expect(firstSnapshot, isNotEmpty);
      expect(secondSnapshot, equals(firstSnapshot));
      expect(nestedPairs, firstSnapshot.length * firstSnapshot.length);

      // Calling canvas or fillSpan on a stashed context outside paint asserts.
      expect(() => captured!.canvas, throwsAssertionError);
      expect(
        () => captured!.fillSpan(0, 10, 0, 10, const Color(0xFF000000)),
        throwsAssertionError,
      );
    },
  );

  testWidgets('AxisDirection.left (horizontal RTL) card & pinned edge clip', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.rtl,
        child: SizedBox(
          width: 300,
          height: 160,
          child: CustomScrollView(
            controller: controller,
            scrollDirection: Axis.horizontal,
            slivers: [
              MzSliver(
                sectionDecoration: MzSectionDecoration(
                  decoration: BoxDecoration(
                    color: const Color(0xFFEEEEEE),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  margin: const EdgeInsets.symmetric(vertical: 12),
                  followsPin: true,
                ),
                delegate: MzSliverChildBuilderDelegate(
                  childCount: 20,
                  itemKindBuilder: (i) => i == 0 || i == 10
                      ? const MzSliverItemKind.header(level: 0)
                      : MzSliverItemKind.item,
                  itemExtentBuilder: (_) => 50,
                  builder: (_, i) => SizedBox(width: 50, child: Text('h$i')),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    controller.jumpTo(120);
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('pinned item with straight-rect cornerClipFor clips cleanly', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    // 2-level nested pinned headers inside a clipBehavior: hardEdge card:
    // depth-1 header sliding under depth-0 header has BOTH clip != null AND
    // rrect.isRect == true (hitting clip.intersect(rect) at line 526!).
    // Also test outer followsPin:false + right margin vs inner followsPin:true
    // + rounded corners to hit _intersectRRect own == 2 (line 871!).
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 240,
            height: 240,
            child: CustomScrollView(
              controller: controller,
              slivers: [
                MzSliver(
                  sectionDecoration: const MzSectionDecoration(
                    decoration: BoxDecoration(color: Color(0xFFDDDDDD)),
                    margin: EdgeInsets.symmetric(horizontal: 16),
                    clipBehavior: Clip.hardEdge,
                    followsPin: true,
                  ),
                  delegate: MzSliverChildBuilderDelegate(
                    childCount: 30,
                    itemKindBuilder: (i) => switch (i) {
                      0 => const MzSliverItemKind.header(level: 0),
                      1 || 5 => const MzSliverItemKind.header(level: 1),
                      _ => MzSliverItemKind.item,
                    },
                    itemExtentBuilder: (_) => 40,
                    builder: (_, i) => SizedBox(height: 40, child: Text('p$i')),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    // Scroll so header 5 (depth 1) pushes header 1 up underneath header 0!
    controller.jumpTo(140);
    await tester.pump();
    expect(tester.takeException(), isNull);

    // Outer followsPin:false (right margin 20) + inner followsPin:true (margin
    // zero) -> inner card is wider on the right so outer owns right corners
    // exclusively in _intersectRRect (own == 2 -> line 871!).
    final ctrl2 = ScrollController();
    addTearDown(ctrl2.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 240,
            height: 240,
            child: CustomScrollView(
              controller: ctrl2,
              slivers: [
                MzSliver(
                  sectionDecoration: MzSectionDecoration.builder((info) {
                    if (info.depth == 0) {
                      return MzSectionDecoration(
                        decoration: BoxDecoration(
                          color: const Color(0xFFEEEEEE),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        margin: const EdgeInsets.only(right: 24),
                      );
                    }
                    return MzSectionDecoration(
                      decoration: BoxDecoration(
                        color: const Color(0xFFCCCCCC),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      followsPin: true,
                    );
                  }),
                  delegate: MzSliverChildBuilderDelegate(
                    childCount: 20,
                    itemKindBuilder: (i) => switch (i) {
                      0 => const MzSliverItemKind.header(level: 0),
                      1 => const MzSliverItemKind.header(level: 1),
                      _ => MzSliverItemKind.item,
                    },
                    itemExtentBuilder: (_) => 40,
                    builder: (_, i) => SizedBox(height: 40, child: Text('q$i')),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    ctrl2.jumpTo(80);
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'reorder section drop indicator area.decoration & displaced cornerClip',
    (tester) async {
      final items = [for (var i = 0; i < 12; i++) 'r$i'];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 300,
              height: 480,
              child: CustomScrollView(
                slivers: [
                  MzSliver(
                    sectionDecoration: const MzSectionDecoration(
                      decoration: ShapeDecoration(
                        color: Color(0xFFECEFF1),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.all(Radius.circular(12)),
                        ),
                      ),
                      margin: EdgeInsets.symmetric(horizontal: 12),
                      followsPin: true,
                    ),
                    reorder: MzReorderConfig(
                      onReorder: (_) {},
                      canDrag: (i) => i != 0 && i != 6,
                      sectionDropIndicator: (_) => const MzSectionDropIndicator(
                        area: MzSectionDropArea.decoration,
                      ),
                    ),
                    delegate: MzSliverChildBuilderDelegate(
                      childCount: items.length,
                      itemKindBuilder: (i) => i == 0 || i == 6
                          ? const MzSliverItemKind.header(level: 0)
                          : MzSliverItemKind.item,
                      itemExtentBuilder: (_) => 40,
                      builder: (_, i) => SizedBox(
                        key: ValueKey(items[i]),
                        height: 40,
                        child: Text(items[i]),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      final render = tester.renderObject<RenderMzSliver>(
        find.byType(MzSliver, skipOffstage: false),
      );
      // Start a long-press drag on item 1 and drag into section 6 so:
      // 1) _paintDropSection paints MzSectionDropIndicator(area: .decoration)
      // 2) cornerClipFor evaluates isDisplacedSource on the source row!
      final start = tester.getCenter(find.text('r1'));
      final gesture = await tester.startGesture(start);
      await tester.pump(const Duration(milliseconds: 600));
      await gesture.moveTo(tester.getCenter(find.text('r8')));
      await tester.pump();
      // Also set a non-zero painted displacement on the drag source so
      // cornerClipFor's isDisplacedSource branch runs directly during paint.
      final src = render.itemChildren[1];
      if (src != null) {
        pdOf(src).displacementDy = 24;
        render.markNeedsPaint();
        await tester.pump();
      }
      await gesture.up();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
}

// ---- clipping ----

/// Records painted children, direct draws (skeletons/dividers), and card
/// decoration rects alongside the active clip stack in [RenderMzSliver.paint].
final class _ClipAuditContext extends PaintingContext {
  _ClipAuditContext(super._containerLayer, super.estimatedBounds);

  void finish() => stopRecordingIfNeeded();

  final List<Rect> _clipStack = <Rect>[];
  final List<
    ({
      int itemIndex,
      Rect childRect,
      Rect? effectiveClip,
      bool isPinned,
      bool pinnedAway,
    })
  >
  paints = [];
  final List<({Rect rect, int argb, Rect? effectiveClip})> directDraws = [];
  final List<({Rect rect, int argb, Rect? effectiveClip})> cardDraws = [];

  Rect? get _currentClip {
    if (_clipStack.isEmpty) return null;
    var r = _clipStack.first;
    for (var i = 1; i < _clipStack.length; i++) {
      r = r.intersect(_clipStack[i]);
    }
    return r;
  }

  @override
  Canvas get canvas => _AuditCanvas(this, super.canvas);

  @override
  ClipRectLayer? pushClipRect(
    bool needsCompositing,
    Offset offset,
    Rect clipRect,
    PaintingContextCallback painter, {
    Clip clipBehavior = Clip.hardEdge,
    ClipRectLayer? oldLayer,
  }) {
    final shifted = clipRect.shift(offset);
    _clipStack.add(shifted);
    try {
      painter(this, offset);
    } finally {
      _clipStack.removeLast();
    }
    return null;
  }

  @override
  ClipRRectLayer? pushClipRRect(
    bool needsCompositing,
    Offset offset,
    Rect bounds,
    RRect clipRRect,
    PaintingContextCallback painter, {
    Clip clipBehavior = Clip.antiAlias,
    ClipRRectLayer? oldLayer,
  }) {
    final shifted = clipRRect.outerRect.shift(offset);
    _clipStack.add(shifted);
    try {
      painter(this, offset);
    } finally {
      _clipStack.removeLast();
    }
    return null;
  }

  @override
  void paintChild(RenderObject child, Offset offset) {
    final pd = child.parentData;
    if (pd is MzSliverParentData && child is RenderBox && child.hasSize) {
      paints.add((
        itemIndex: pd.itemIndex,
        childRect: offset & child.size,
        effectiveClip: _currentClip,
        isPinned: pd.isPinned,
        pinnedAway: pd.pinnedAwayFromNatural,
      ));
    }
  }
}

final class _AuditCanvas implements Canvas {
  _AuditCanvas(this._ctx, this._inner);
  final _ClipAuditContext _ctx;
  final Canvas _inner;
  final List<int> _saveDepths = <int>[];

  @override
  void save() {
    _saveDepths.add(_ctx._clipStack.length);
    _inner.save();
  }

  @override
  void saveLayer(Rect? bounds, Paint paint) {
    _saveDepths.add(_ctx._clipStack.length);
    _inner.saveLayer(bounds, paint);
  }

  @override
  void restore() {
    if (_saveDepths.isNotEmpty) {
      final target = _saveDepths.removeLast();
      while (_ctx._clipStack.length > target) {
        _ctx._clipStack.removeLast();
      }
    }
    _inner.restore();
  }

  @override
  void clipRect(
    Rect rect, {
    ui.ClipOp clipOp = ui.ClipOp.intersect,
    bool doAntiAlias = true,
  }) {
    _ctx._clipStack.add(rect);
    _inner.clipRect(rect, clipOp: clipOp, doAntiAlias: doAntiAlias);
  }

  @override
  void clipRRect(RRect rrect, {bool doAntiAlias = true}) {
    _ctx._clipStack.add(rrect.outerRect);
    _inner.clipRRect(rrect, doAntiAlias: doAntiAlias);
  }

  @override
  void drawRect(Rect rect, Paint paint) {
    _ctx.directDraws.add((
      rect: rect,
      argb: paint.color.toARGB32(),
      effectiveClip: _ctx._currentClip,
    ));
    _inner.drawRect(rect, paint);
  }

  @override
  void drawRRect(RRect rrect, Paint paint) {
    final argb = paint.color.toARGB32();
    if (argb == 0x220000FF || argb == 0x2200AAAA) {
      _ctx.cardDraws.add((
        rect: rrect.outerRect,
        argb: argb,
        effectiveClip: _ctx._currentClip,
      ));
    } else {
      _ctx.directDraws.add((
        rect: rrect.outerRect,
        argb: argb,
        effectiveClip: _ctx._currentClip,
      ));
    }
    _inner.drawRRect(rrect, paint);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

_ClipAuditContext _paintAudit(RenderMzSliver renderSliver) {
  final layer = OffsetLayer();
  final ctx = _ClipAuditContext(layer, const Rect.fromLTWH(0, 0, 800, 600));
  renderSliver.paint(ctx, Offset.zero);
  ctx.finish();
  layer.dispose();
  return ctx;
}

void _painterClipTests() {
  testWidgets(
    'thin entering/exiting followsPin section cards do not leak unclipped items',
    (tester) async {
      final kinds = <MzSliverItemKind>[
        const MzSliverItemKind.header(level: 0),
        const MzSliverItemKind.header(level: 1),
        for (var i = 0; i < 12; i++) MzSliverItemKind.item,
        const MzSliverItemKind.header(level: 1),
        for (var i = 0; i < 12; i++) MzSliverItemKind.item,
        const MzSliverItemKind.header(level: 0),
        for (var i = 0; i < 12; i++) MzSliverItemKind.item,
      ];
      final depths = <int>[
        0,
        1,
        for (var i = 0; i < 12; i++) 1,
        1,
        for (var i = 0; i < 12; i++) 1,
        0,
        for (var i = 0; i < 12; i++) 0,
      ];
      final controller = ScrollController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox(
            width: 800,
            height: 600,
            child: CustomScrollView(
              controller: controller,
              slivers: [
                MzSliver(
                  delegate: MzSliverChildBuilderDelegate(
                    childCount: kinds.length,
                    itemKindBuilder: (i) => kinds[i],
                    builder: (_, i) => SizedBox(
                      height: kinds[i].isHeader ? 50 : 60,
                      child: ColoredBox(
                        color: const Color(0xFF112233),
                        child: Text('r-$i'),
                      ),
                    ),
                  ),
                  layout: const MzListLayout(estimatedItemExtent: 60),
                  sectionDecoration: MzSectionDecoration.builder((section) {
                    final m = 8.0 + section.depth * 8.0;
                    return MzSectionDecoration(
                      decoration: BoxDecoration(
                        color: section.depth == 0
                            ? const Color(0x220000FF)
                            : const Color(0x2200AAAA),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      margin: EdgeInsets.symmetric(horizontal: m, vertical: 4),
                      followsPin: true,
                    );
                  }),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      final r = tester.renderObject<RenderMzSliver>(find.byType(MzSliver));

      for (var pos = 0.0; pos <= 1800; pos += 2.0) {
        controller.jumpTo(pos);
        await tester.pump();
        final ctx = _paintAudit(r);
        for (final p in ctx.paints) {
          final painted = p.effectiveClip == null
              ? p.childRect
              : p.childRect.intersect(p.effectiveClip!);
          if (painted.isEmpty) continue;
          final margin = 8.0 + depths[p.itemIndex] * 8.0;
          expect(
            painted.left,
            greaterThanOrEqualTo(margin - 0.5),
            reason: 'item ${p.itemIndex} leaked left at off=$pos: $painted',
          );
          expect(
            painted.right,
            lessThanOrEqualTo(800 - margin + 0.5),
            reason: 'item ${p.itemIndex} leaked right at off=$pos: $painted',
          );
        }
      }
    },
  );

  testWidgets(
    'receding nested pinned header stays clipped to its own section decoration',
    (tester) async {
      final kinds = <MzSliverItemKind>[
        const MzSliverItemKind.header(level: 0),
        const MzSliverItemKind.header(level: 1),
        for (var i = 0; i < 6; i++) MzSliverItemKind.item,
        const MzSliverItemKind.footer(level: 1),
        const MzSliverItemKind.footer(level: 0),
        const MzSliverItemKind.header(level: 0),
        for (var i = 0; i < 20; i++) MzSliverItemKind.item,
      ];
      final heights = <double>[
        54,
        48,
        for (var i = 0; i < 6; i++) 60,
        34,
        90,
        54,
        for (var i = 0; i < 20; i++) 60,
      ];
      final depths = <int>[
        0,
        1,
        for (var i = 0; i < 6; i++) 1,
        1,
        0,
        0,
        for (var i = 0; i < 20; i++) 0,
      ];
      final controller = ScrollController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox(
            width: 800,
            height: 600,
            child: CustomScrollView(
              controller: controller,
              slivers: [
                MzSliver(
                  delegate: MzSliverChildBuilderDelegate(
                    childCount: kinds.length,
                    itemKindBuilder: (i) => kinds[i],
                    builder: (_, i) =>
                        SizedBox(height: heights[i], child: Text('r-$i')),
                  ),
                  layout: const MzListLayout(estimatedItemExtent: 60),
                  sectionDecoration: MzSectionDecoration.builder((section) {
                    final m = 8.0 + section.depth * 8.0;
                    return MzSectionDecoration(
                      decoration: BoxDecoration(
                        color: section.depth == 0
                            ? const Color(0x220000FF)
                            : const Color(0x2200AAAA),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      margin: EdgeInsets.symmetric(horizontal: m, vertical: 4),
                      followsPin: true,
                    );
                  }),
                  sectionSpacing: MzSectionSpacing.builder(
                    (s) => s.depth == 0
                        ? const MzSectionSpacing(before: 10, after: 12)
                        : const MzSectionSpacing(before: 6, after: 6),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      final r = tester.renderObject<RenderMzSliver>(find.byType(MzSliver));

      for (var pos = 0.0; pos <= 650; pos += 4.0) {
        controller.jumpTo(pos);
        await tester.pump();
        final ctx = _paintAudit(r);
        for (final p in ctx.paints) {
          final painted = p.effectiveClip == null
              ? p.childRect
              : p.childRect.intersect(p.effectiveClip!);
          if (painted.isEmpty) continue;
          final margin = 8.0 + depths[p.itemIndex] * 8.0;
          expect(
            painted.left,
            greaterThanOrEqualTo(margin - 0.5),
            reason:
                'item ${p.itemIndex} (pin=${p.isPinned}) leaked left at '
                'off=$pos: $painted',
          );
          expect(
            painted.right,
            lessThanOrEqualTo(800 - margin + 0.5),
            reason:
                'item ${p.itemIndex} (pin=${p.isPinned}) leaked right at '
                'off=$pos: $painted',
          );
        }
      }
    },
  );

  testWidgets(
    'unpinned footer clears pinnedAwayFromNatural for followsPin:false card',
    (tester) async {
      final kinds = <MzSliverItemKind>[
        const MzSliverItemKind.header(level: 0),
        for (var i = 0; i < 16; i++) MzSliverItemKind.item,
        const MzSliverItemKind.footer(level: 0),
        const MzSliverItemKind.header(level: 0),
        for (var i = 0; i < 16; i++) MzSliverItemKind.item,
      ];
      final controller = ScrollController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox(
            width: 800,
            height: 600,
            child: CustomScrollView(
              controller: controller,
              slivers: [
                MzSliver(
                  delegate: MzSliverChildBuilderDelegate(
                    childCount: kinds.length,
                    itemKindBuilder: (i) => kinds[i],
                    builder: (_, i) => SizedBox(
                      height: kinds[i].isFooter ? 40 : 60,
                      child: Text('r-$i'),
                    ),
                  ),
                  layout: const MzListLayout(estimatedItemExtent: 60),
                  sectionDecoration: MzSectionDecoration(
                    decoration: BoxDecoration(
                      color: const Color(0x220000FF),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    margin: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 4,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      // Scroll until footer 17 unpins and scrolls naturally in the viewport.
      controller.jumpTo(650);
      await tester.pump();
      final r = tester.renderObject<RenderMzSliver>(find.byType(MzSliver));
      final ctx = _paintAudit(r);
      final footerPaint = ctx.paints.firstWhere((p) => p.itemIndex == 17);
      expect(footerPaint.isPinned, isFalse);
      expect(footerPaint.pinnedAway, isFalse);
      final painted = footerPaint.effectiveClip == null
          ? footerPaint.childRect
          : footerPaint.childRect.intersect(footerPaint.effectiveClip!);
      expect(painted.left, greaterThanOrEqualTo(15.5));
      expect(painted.right, lessThanOrEqualTo(784.5));
    },
  );

  testWidgets(
    'skeleton bars during paced fast jump clip inside section decoration cards',
    (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox(
            width: 800,
            height: 600,
            child: CustomScrollView(
              controller: controller,
              slivers: [
                MzSliver(
                  delegate: MzSliverChildBuilderDelegate(
                    childCount: 200,
                    itemKindBuilder: (i) => i % 20 == 0
                        ? const MzSliverItemKind.header(level: 0)
                        : MzSliverItemKind.item,
                    builder: (_, i) =>
                        SizedBox(height: 60, child: Text('r-$i')),
                  ),
                  layout: const MzListLayout(estimatedItemExtent: 60),
                  sectionDecoration: MzSectionDecoration(
                    decoration: BoxDecoration(
                      color: const Color(0x220000FF),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    margin: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 4,
                    ),
                    followsPin: true,
                  ),
                  pacing: const MzMountPacing(
                    progressiveMounting: true,
                    progressiveJumps: true,
                  ),
                  skeleton: const MzSliverSkeleton(color: Color(0xFF00FF00)),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      final drag = controller.position.drag(DragStartDetails(), () {})
        ..update(
          DragUpdateDetails(
            globalPosition: Offset.zero,
            delta: const Offset(0, -5000),
            primaryDelta: -5000,
          ),
        );
      await tester.pump();

      final r = tester.renderObject<RenderMzSliver>(find.byType(MzSliver));
      final ctx = _paintAudit(r);
      final skeletons = ctx.directDraws
          .where((d) => d.argb == 0xFF00FF00)
          .toList();
      expect(skeletons, isNotEmpty, reason: 'expected paced jump skeletons');
      for (final s in skeletons) {
        final painted = s.effectiveClip == null
            ? s.rect
            : s.rect.intersect(s.effectiveClip!);
        if (painted.isEmpty) continue;
        expect(
          painted.left,
          greaterThanOrEqualTo(19.5),
          reason: 'skeleton leaked left: $painted (clip=${s.effectiveClip})',
        );
        expect(
          painted.right,
          lessThanOrEqualTo(780.5),
          reason: 'skeleton leaked right: $painted (clip=${s.effectiveClip})',
        );
      }
      drag.end(DragEndDetails(primaryVelocity: 0));
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'includeHeader:false/includeFooter:false stay clipped on bouncing fling',
    (tester) async {
      final kinds = <MzSliverItemKind>[];
      final depths = <int>[];
      for (var w = 0; w < 5; w++) {
        kinds.add(const MzSliverItemKind.header(level: 0));
        depths.add(0);
        for (var s = 0; s < 2; s++) {
          kinds.add(const MzSliverItemKind.header(level: 1));
          depths.add(1);
          for (var t = 0; t < 12; t++) {
            kinds.add(MzSliverItemKind.item);
            depths.add(1);
          }
          kinds.add(const MzSliverItemKind.footer(level: 1));
          depths.add(1);
        }
        kinds.add(const MzSliverItemKind.footer(level: 0));
        depths.add(0);
      }
      final controller = ScrollController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox(
            width: 800,
            height: 600,
            child: CustomScrollView(
              controller: controller,
              physics: const BouncingScrollPhysics(),
              slivers: [
                const SliverAppBar(
                  pinned: true,
                  primary: false,
                  title: Text('AppBar'),
                ),
                MzSliver(
                  delegate: MzSliverChildBuilderDelegate(
                    childCount: kinds.length,
                    itemKindBuilder: (i) => kinds[i],
                    builder: (_, i) => SizedBox(
                      height: kinds[i].isHeader
                          ? 50
                          : (kinds[i].isFooter ? 34 : 56 + (i % 3) * 18.0),
                      child: ColoredBox(
                        color: const Color(0xFF112233),
                        child: Text('r-$i'),
                      ),
                    ),
                  ),
                  layout: const MzListLayout(estimatedItemExtent: 68),
                  sectionDecoration: MzSectionDecoration.builder((section) {
                    final m = 8.0 + section.depth * 8.0;
                    return MzSectionDecoration(
                      decoration: BoxDecoration(
                        color: section.depth == 0
                            ? const Color(0x220000FF)
                            : const Color(0x2200AAAA),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      margin: EdgeInsets.symmetric(horizontal: m, vertical: 4),
                      followsPin: true,
                      includeHeader: false,
                      includeFooter: false,
                    );
                  }),
                  sectionSpacing: MzSectionSpacing.builder(
                    (s) => s.depth == 0
                        ? const MzSectionSpacing(
                            before: 10,
                            afterHeader: 4,
                            beforeFooter: 4,
                            after: 12,
                          )
                        : const MzSectionSpacing(
                            before: 6,
                            afterHeader: 2,
                            beforeFooter: 2,
                            after: 6,
                          ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      final r = tester.renderObject<RenderMzSliver>(find.byType(MzSliver));

      for (final vel in const [-4000.0, -10000.0, 5000.0, 12000.0]) {
        await tester.fling(
          find.byType(CustomScrollView),
          Offset(0, vel < 0 ? -240 : 240),
          vel.abs(),
        );
        for (var f = 0; f < 40; f++) {
          await tester.pump(const Duration(milliseconds: 16));
          final ctx = _paintAudit(r);
          for (final p in ctx.paints) {
            final painted = p.effectiveClip == null
                ? p.childRect
                : p.childRect.intersect(p.effectiveClip!);
            if (painted.isEmpty) continue;
            final k = kinds[p.itemIndex];
            final effDepth = (k.isHeader || k.isFooter)
                ? depths[p.itemIndex] - 1
                : depths[p.itemIndex];
            if (effDepth < 0) continue;
            final margin = 8.0 + effDepth * 8.0;
            expect(
              painted.left,
              greaterThanOrEqualTo(margin - 0.5),
              reason:
                  'item ${p.itemIndex} leaked left at '
                  'off=${controller.offset}: $painted',
            );
            expect(
              painted.right,
              lessThanOrEqualTo(800 - margin + 0.5),
              reason:
                  'item ${p.itemIndex} leaked right at '
                  'off=${controller.offset}: $painted',
            );
          }
        }
      }
    },
  );

  testWidgets(
    'nested section items cannot overflow a tighter outer section card',
    (tester) async {
      final kinds = <MzSliverItemKind>[
        const MzSliverItemKind.header(level: 0),
        const MzSliverItemKind.header(level: 1),
        for (var i = 0; i < 6; i++) MzSliverItemKind.item,
      ];
      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox(
            width: 800,
            height: 600,
            child: CustomScrollView(
              slivers: [
                MzSliver(
                  delegate: MzSliverChildBuilderDelegate(
                    childCount: kinds.length,
                    itemKindBuilder: (i) => kinds[i],
                    builder: (_, i) =>
                        SizedBox(height: 50, child: Text('r-$i')),
                  ),
                  layout: const MzListLayout(estimatedItemExtent: 50),
                  sectionDecoration: MzSectionDecoration.builder((section) {
                    // Outer section has larger horizontal margin than inner.
                    final m = section.depth == 0 ? 28.0 : 10.0;
                    return MzSectionDecoration(
                      decoration: BoxDecoration(
                        color: section.depth == 0
                            ? const Color(0x220000FF)
                            : const Color(0x2200AAAA),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      margin: EdgeInsets.symmetric(horizontal: m, vertical: 4),
                    );
                  }),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      final r = tester.renderObject<RenderMzSliver>(find.byType(MzSliver));
      final ctx = _paintAudit(r);
      for (final p in ctx.paints) {
        final painted = p.effectiveClip == null
            ? p.childRect
            : p.childRect.intersect(p.effectiveClip!);
        if (painted.isEmpty) continue;
        expect(
          painted.left,
          greaterThanOrEqualTo(27.5),
          reason: 'inner item ${p.itemIndex} leaked past outer card: $painted',
        );
        expect(
          painted.right,
          lessThanOrEqualTo(800 - 27.5),
          reason: 'inner item ${p.itemIndex} leaked past outer card: $painted',
        );
      }
    },
  );

  testWidgets(
    'inner section card and pinned header never overflow outer section at end',
    (tester) async {
      // Mirrors PlaygroundPage: level-0 Workspace with pinned header & footer,
      // nested level-1 Sprints with pinned headers & footers, sectionSpacing,
      // and Card sectionDecoration with followsPin: true.
      final kinds = <MzSliverItemKind>[];
      final heights = <double>[];
      for (var w = 0; w < 2; w++) {
        kinds.add(const MzSliverItemKind.header(level: 0));
        heights.add(54);
        for (var s = 0; s < 2; s++) {
          kinds.add(const MzSliverItemKind.header(level: 1));
          heights.add(48);
          for (var t = 0; t < 8; t++) {
            kinds.add(MzSliverItemKind.item);
            heights.add(60);
          }
          kinds.add(const MzSliverItemKind.footer(level: 1));
          heights.add(34);
        }
        kinds.add(const MzSliverItemKind.footer(level: 0));
        heights.add(36);
      }
      final controller = ScrollController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox(
            width: 800,
            height: 600,
            child: CustomScrollView(
              controller: controller,
              slivers: [
                const SliverAppBar(
                  pinned: true,
                  primary: false,
                  title: Text('AppBar'),
                ),
                MzSliver(
                  delegate: MzSliverChildBuilderDelegate(
                    childCount: kinds.length,
                    itemKindBuilder: (i) => kinds[i],
                    builder: (_, i) =>
                        SizedBox(height: heights[i], child: Text('r-$i')),
                  ),
                  layout: const MzListLayout(estimatedItemExtent: 60),
                  sectionDecoration: MzSectionDecoration.builder((section) {
                    final m = 8.0 + section.depth * 8.0;
                    return MzSectionDecoration(
                      decoration: BoxDecoration(
                        color: section.depth == 0
                            ? const Color(0x220000FF)
                            : const Color(0x2200AAAA),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFF0000FF)),
                      ),
                      margin: EdgeInsets.symmetric(horizontal: m, vertical: 4),
                      followsPin: true,
                    );
                  }),
                  sectionSpacing: MzSectionSpacing.builder(
                    (s) => s.depth == 0
                        ? const MzSectionSpacing(
                            before: 10,
                            afterHeader: 4,
                            beforeFooter: 4,
                            after: 12,
                          )
                        : const MzSectionSpacing(
                            before: 6,
                            afterHeader: 2,
                            beforeFooter: 2,
                            after: 6,
                          ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      final r = tester.renderObject<RenderMzSliver>(find.byType(MzSliver));

      // Sweep right through Workspace 1's exit into Workspace 2.
      for (var pos = 0.0; pos <= 1450; pos += 4.0) {
        controller.jumpTo(pos);
        await tester.pump();
        final ctx = _paintAudit(r);
        final outerCards = <Rect>[];
        final innerCards = <Rect>[];
        for (final c in ctx.cardDraws) {
          final painted = c.effectiveClip == null
              ? c.rect
              : c.rect.intersect(c.effectiveClip!);
          if (painted.isEmpty) continue;
          if (c.argb == 0x220000FF) {
            outerCards.add(painted);
          } else {
            innerCards.add(painted);
          }
        }
        for (final inner in innerCards) {
          final contained = outerCards.any(
            (outer) =>
                inner.left >= outer.left - 0.5 &&
                inner.right <= outer.right + 0.5 &&
                inner.top >= outer.top - 0.5 &&
                inner.bottom <= outer.bottom + 0.5,
          );
          expect(
            contained,
            isTrue,
            reason:
                'inner card $inner overflowed outer cards $outerCards at '
                'off=$pos',
          );
        }
      }
    },
  );

  testWidgets(
    'unpinned sliver with sectionDecoration still clips to [0, paintExtent]',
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
                MzSliver(
                  delegate: MzSliverChildBuilderDelegate(
                    childCount: 16,
                    itemKindBuilder: (i) => i == 0
                        ? const MzSliverItemKind.header(level: 0, pinned: false)
                        : MzSliverItemKind.item,
                    builder: (_, i) =>
                        SizedBox(height: 50, child: Text('row-$i')),
                  ),
                  layout: const MzListLayout(estimatedItemExtent: 50),
                  sectionDecoration: MzSectionDecoration(
                    decoration: BoxDecoration(
                      color: const Color(0x330000FF),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFF0000FF)),
                    ),
                    margin: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                  ),
                ),
                const SliverToBoxAdapter(
                  child: SizedBox(height: 200, child: Text('after')),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      final r = tester.renderObject<RenderMzSliver>(find.byType(MzSliver));
      expect(r.hasPinnedItems, isFalse);

      // Mid-scroll and near trailing sibling: sliver must self-clip so its
      // section card and rows never paint past [0, paintExtent].
      for (final off in [0.0, 120.0, 560.0]) {
        controller.jumpTo(off);
        await tester.pump();
        expect(
          r.debugSelfClipLayer,
          isNotNull,
          reason: 'decorated sliver must self-clip even without pinned items',
        );
        final extent = r.geometry!.paintExtent;
        final ctx = _paintAudit(r);
        for (final c in ctx.cardDraws) {
          final clip = c.effectiveClip;
          expect(clip, isNotNull);
          final painted = c.rect.intersect(clip!);
          expect(painted.top, greaterThanOrEqualTo(-0.5));
          expect(painted.bottom, lessThanOrEqualTo(extent + 0.5));
        }
      }
    },
  );

  testWidgets(
    'unpinned sliver under pinned SliverAppBar clips to [overlap, paintExtent] '
    'and reports visual overflow',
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
                const SliverAppBar(
                  pinned: true,
                  primary: false,
                  title: Text('PinnedBar'),
                ),
                MzSliver(
                  delegate: MzSliverChildBuilderDelegate(
                    childCount: 20,
                    builder: (_, i) =>
                        SizedBox(height: 48, child: Text('plain-$i')),
                  ),
                  layout: const MzListLayout(estimatedItemExtent: 48),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      final r = tester.renderObject<RenderMzSliver>(find.byType(MzSliver));
      expect(r.hasPinnedItems, isFalse);

      controller.jumpTo(120);
      await tester.pump();
      expect(r.constraints.overlap, greaterThan(0));
      expect(r.geometry!.hasVisualOverflow, isTrue);
      expect(
        r.debugSelfClipLayer,
        isNotNull,
        reason: 'overlapped sliver must self-clip to [overlap, paintExtent]',
      );
      final overlap = r.constraints.overlap;
      final extent = r.geometry!.paintExtent;
      final ctx = _paintAudit(r);
      for (final child in ctx.paints) {
        final clip = child.effectiveClip;
        expect(clip, isNotNull);
        expect(clip!.top, greaterThanOrEqualTo(overlap - 0.5));
        expect(clip.bottom, lessThanOrEqualTo(extent + 0.5));
      }
      // Hit test inside overlapped area must not hit sliver children.
      final hitResult = SliverHitTestResult();
      expect(
        r.hitTestChildren(
          hitResult,
          mainAxisPosition: overlap * 0.5,
          crossAxisPosition: 100,
        ),
        isFalse,
      );
    },
  );

  testWidgets(
    'negative overlap during top overscroll clamps self-clip to leading edge 0',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox(
            width: 400,
            height: 400,
            child: CustomScrollView(
              physics: const BouncingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
              slivers: [
                const SliverAppBar(
                  pinned: true,
                  primary: false,
                  title: Text('PinnedBar'),
                ),
                MzSliver(
                  delegate: MzSliverChildBuilderDelegate(
                    childCount: 20,
                    itemKindBuilder: (i) => switch (i) {
                      0 => const MzSliverItemKind.header(level: 0),
                      19 => const MzSliverItemKind.footer(level: 0),
                      _ => MzSliverItemKind.item,
                    },
                    builder: (_, i) =>
                        SizedBox(height: 50, child: Text('row-$i')),
                  ),
                  layout: const MzListLayout(estimatedItemExtent: 50),
                  sectionDecoration: MzSectionDecoration(
                    decoration: BoxDecoration(
                      color: const Color(0x220000FF),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFF0000FF)),
                    ),
                    margin: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    followsPin: true,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      final r = tester.renderObject<RenderMzSliver>(find.byType(MzSliver));

      // Drag downward at top to induce BouncingScrollPhysics overscroll so
      // preceding pinned SliverAppBar gives MzSliver a negative overlap.
      final gesture = await tester.startGesture(const Offset(200, 200));
      try {
        await gesture.moveBy(const Offset(0, 140));
        await tester.pump();
        expect(r.constraints.overlap, lessThan(0));

        final ctx = _paintAudit(r);
        final extent = r.geometry!.paintExtent;
        for (final c in ctx.cardDraws) {
          final clip = c.effectiveClip;
          expect(clip, isNotNull);
          expect(
            clip!.top,
            greaterThanOrEqualTo(-0.5),
            reason:
                'self-clip must clamp negative overlap to 0 instead of '
                'opening above the sliver leading edge',
          );
          expect(clip.bottom, lessThanOrEqualTo(extent + 0.5));
        }
      } finally {
        await gesture.up();
        await tester.pumpAndSettle();
      }
    },
  );
}

// ---- paint order ----

// Regression tests for `lib/src/render/render_mz_sliver.dart`
// (`RenderMzSliver`): items paint, hit-test and reach semantics in item
// order, whatever order they were mounted in, and pinned items cover the
// device pixel a viewport edge falls in.

class _RecordingPainter extends CustomPainter {
  _RecordingPainter(this.index, this.log);

  final int index;
  final List<int> log;

  @override
  void paint(Canvas canvas, Size size) => log.add(index);

  @override
  bool shouldRepaint(_RecordingPainter oldDelegate) => false;
}

void _paintOrderTests() {
  testWidgets('items paint and reach semantics in item order', (tester) async {
    final painted = <int>[];
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: CustomScrollView(
          controller: controller,
          slivers: [
            MzSliver(
              // Without per-item repaint boundaries every item paints with
              // the list, so the painters record the list's paint order.
              addRepaintBoundaries: false,
              delegate: testIndexed(
                itemCount: 100,
                idAt: (i) => 'r$i',
                extentAt: (_) => 50,
                itemBuilder: (_, i) =>
                    CustomPaint(painter: _RecordingPainter(i, painted)),
              ),
            ),
          ],
        ),
      ),
    );
    // Scrolling back up mounts the items above after the ones below.
    controller.jumpTo(2000);
    await tester.pump();
    controller.jumpTo(1500);
    await tester.pump();
    painted.clear();
    controller.jumpTo(1501);
    await tester.pump();
    expect(painted, isNotEmpty);
    expect(painted, List.of(painted)..sort());

    final render = tester.renderObject<RenderMzSliver>(
      find.byType(RawMzSliver),
    );
    final visited = <int>[];
    render.visitChildrenForSemantics((child) {
      visited.add((child.parentData! as MzSliverParentData).itemIndex);
    });
    expect(visited, List.of(visited)..sort());
  });

  // A viewport edge inside a device pixel: the hard clip keeps that pixel
  // for the rows under a pinned item, so the item's anti-aliased edge must
  // still cover all of it, or those rows show through.
  for (final dpr in [1.0, 1.75, 2.0, 3.0]) {
    for (final (axis, reverse) in [
      (Axis.vertical, false),
      (Axis.vertical, true),
      (Axis.horizontal, false),
      (Axis.horizontal, true),
    ]) {
      testWidgets('rows under pinned items do not show at a viewport edge '
          'inside a device pixel ($axis, reverse $reverse, dpr $dpr)', (
        tester,
      ) async {
        final pixels = await _paintPinnedEdges(
          tester,
          dpr: dpr,
          axis: axis,
          reverse: reverse,
        );
        // Both edge pixels mix a pinned item (blue) with the white around
        // the viewport: red and green stay equal unless a row shows.
        for (final main in [_leadPixel, _trailPixel]) {
          final (r, g) = pixels(main);
          expect((r - g).abs(), lessThan(6), reason: 'pixel $main: r $r g $g');
        }
      });
    }
  }

  // Two headers held one under the other (and two footers one over the
  // other) meet inside a device pixel too: neither covers all of it, so
  // the rows under the seam showed through.
  for (final dpr in [1.0, 1.25, 1.5, 1.75, 3.0]) {
    for (final (axis, reverse) in [
      (Axis.vertical, false),
      (Axis.vertical, true),
      (Axis.horizontal, false),
    ]) {
      testWidgets('rows do not show where two pinned items meet inside a '
          'device pixel ($axis, reverse $reverse, dpr $dpr)', (tester) async {
        final pixels = await _paintPinnedEdges(
          tester,
          dpr: dpr,
          axis: axis,
          reverse: reverse,
          nested: true,
        );
        // The seams are 40 logical pixels inside each edge.
        final inset = 40 * dpr;
        for (final main in [
          (_leadPixel + 0.3 + inset).floor(),
          (_trailPixel + 0.8 - inset).floor(),
        ]) {
          // Blue over the white around the viewport: red and green stay
          // equal unless a row shows.
          final (r, g) = pixels(main);
          expect((r - g).abs(), lessThan(6), reason: 'pixel $main: r $r g $g');
        }
        // The rows still meet the inner edge of the chains.
        final (r, _) = pixels((_leadPixel + 0.3 + 2 * inset).floor() + 2);
        expect(r, greaterThan(200));
      });
    }
  }

  testWidgets('a held header thinner than a device pixel stays inside the '
      'pinned header clip band', (tester) async {
    // Three nested headers held one under the other, the middle one
    // collapsed (0 high): the rows clip starts at the bottom of the chain
    // (y = 80), excluding both seams and every pixel behind the headers.
    final controller = ScrollController();
    addTearDown(controller.dispose);
    const extents = [40.0, 0.0, 40.0];
    await tester.pumpWidget(
      MaterialApp(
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
                    itemCount: 60,
                    idAt: (i) => '$i',
                    kindAt: (i) =>
                        i < 3 ? TestRowKind.header : TestRowKind.item,
                    sectionIdAt: (i) => i == 0 ? null : '${math.min(i, 3) - 1}',
                    extentAt: (i) => i < 3 ? extents[i] : 33.3,
                    itemBuilder: (_, i) => i < 3
                        ? SizedBox(height: extents[i])
                        : const SizedBox(height: 33.3),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    controller.jumpTo(200);
    await tester.pump();
    final list = tester.renderObject<RenderMzSliver>(find.byType(RawMzSliver));
    final clip = list.debugSelfClipLayer!.firstChild! as ClipRectLayer;
    expect(clip.clipRect!.contains(const Offset(10, 40)), isFalse);
    expect(clip.clipRect!.contains(const Offset(10, 60)), isFalse);
    expect(clip.clipRect!.contains(const Offset(10, 85)), isTrue);
  });

  testWidgets(
    'scrolled rows do not show behind a transparent pinned header by default',
    (tester) async {
      final pixels = await _paintPinnedEdges(
        tester,
        dpr: 2,
        axis: Axis.vertical,
        reverse: false,
        headerColor: const Color(0x00000000),
        footer: false,
      );
      // Middle of the 40px transparent pinned header (y = 20 -> 40 device px):
      // white background shows cleanly with zero red row bleed.
      final (r, g) = pixels(_leadPixel + 40);
      expect((r - g).abs(), lessThan(6), reason: 'r $r g $g');
      // Immediately below the pinned header (y = 44 -> 88 device px): red row.
      final (rowR, rowG) = pixels(_leadPixel + 88);
      expect(rowR - rowG, greaterThan(200));
    },
  );

  testWidgets(
    'with clipRows: false a translucent pinned footer shows the rows under it',
    (tester) async {
      final pixels = await _paintPinnedEdges(
        tester,
        dpr: 2,
        axis: Axis.vertical,
        reverse: false,
        clip: false,
        footerColor: const Color(0x800000ff),
      );
      final (r, _) = pixels(_trailPixel - 20);
      expect(r, greaterThan(100));
    },
  );

  testWidgets(
    'a nested pinned header pushing off clips cleanly below a transparent '
    'outer pinned header',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.topLeft,
            child: RepaintBoundary(
              key: _shot,
              child: ColoredBox(
                color: const Color(0xffffffff),
                child: SizedBox(
                  width: 200,
                  height: 300,
                  child: CustomScrollView(
                    controller: controller,
                    slivers: [
                      MzSliver(
                        delegate: testIndexed(
                          itemCount: 30,
                          idAt: (i) => '$i',
                          kindAt: (i) => i == 0 || i == 1 || i == 4
                              ? TestRowKind.header
                              : TestRowKind.item,
                          sectionIdAt: (i) => switch (i) {
                            0 => null,
                            1 || 4 => '0',
                            < 4 => '1',
                            _ => '4',
                          },
                          extentAt: (_) => 40,
                          itemBuilder: (_, i) => ColoredBox(
                            color: switch (i) {
                              // Transparent outer header.
                              0 => const Color(0x00000000),
                              // Green inner header that will push off under 0.
                              1 => const Color(0xff00ff00),
                              _ => _red,
                            },
                            child: const SizedBox(height: 40),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      // Natural y of header 4 is 4 * 40 = 160. At scrollOffset = 100, header 4
      // sits at y = 60, pushing inner header 1 up to y = 20..60 (overlapping
      // transparent outer header 0 at y = 0..40).
      controller.jumpTo(100);
      await tester.pump();
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(_shot),
      );
      late ByteData bytes;
      await tester.runAsync(() async {
        final image = await boundary.toImage();
        bytes = (await image.toByteData())!;
        image.dispose();
      });
      (int, int, int) rgb(int y) {
        final at = (y * 200 + 100) * 4;
        return (
          bytes.getUint8(at),
          bytes.getUint8(at + 1),
          bytes.getUint8(at + 2),
        );
      }

      // Inside outer header (y = 30): pure white (inner green header clipped).
      expect(rgb(30), (255, 255, 255));
      // Below outer header (y = 50): green inner header still visible.
      expect(rgb(50), (0, 255, 0));
    },
  );

  testWidgets(
    'section decoration with includeHeader stays visible behind its pinned '
    'header while items clip below it; includeHeader: false clips both',
    (tester) async {
      Future<(int, int, int)> sampleAt({
        required bool includeHeader,
        required int y,
      }) async {
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Align(
              alignment: Alignment.topLeft,
              child: RepaintBoundary(
                key: _shot,
                child: ColoredBox(
                  color: const Color(0xffffffff),
                  child: SizedBox(
                    width: 200,
                    height: 300,
                    child: CustomScrollView(
                      controller: controller,
                      slivers: [
                        MzSliver(
                          sectionDecoration: MzSectionDecoration(
                            decoration: const BoxDecoration(color: _blue),
                            includeHeader: includeHeader,
                          ),
                          delegate: testIndexed(
                            itemCount: 30,
                            idAt: (i) => '$i',
                            kindAt: (i) =>
                                i == 0 ? TestRowKind.header : TestRowKind.item,
                            sectionIdAt: (i) => i == 0 ? null : '0',
                            extentAt: (_) => 40,
                            itemBuilder: (_, i) => ColoredBox(
                              color: i == 0 ? const Color(0x00000000) : _red,
                              child: const SizedBox(height: 40),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        controller.jumpTo(100);
        await tester.pump();
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(_shot),
        );
        late ByteData bytes;
        await tester.runAsync(() async {
          final image = await boundary.toImage();
          bytes = (await image.toByteData())!;
          image.dispose();
        });
        final at = (y * 200 + 100) * 4;
        return (
          bytes.getUint8(at),
          bytes.getUint8(at + 1),
          bytes.getUint8(at + 2),
        );
      }

      // includeHeader: true -> blue decoration visible behind header (y = 20),
      // red items clipped away behind header and visible below (y = 50).
      expect(await sampleAt(includeHeader: true, y: 20), (0, 0, 255));
      expect(await sampleAt(includeHeader: true, y: 50), (255, 0, 0));

      // includeHeader: false -> neither decoration nor items bleed behind
      // the pinned header.
      expect(await sampleAt(includeHeader: false, y: 20), (255, 255, 255));
      expect(await sampleAt(includeHeader: false, y: 50), (255, 0, 0));
    },
  );

  testWidgets(
    'followsPin keeps rounded top border intact while rows clip inside '
    '(includeHeader true and false) without clipping sibling sections',
    (tester) async {
      const green = Color(0xff00ff00);
      Future<ByteData> render({
        required bool includeHeader,
        double scroll = 100,
        bool footer = false,
      }) async {
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Align(
              alignment: Alignment.topLeft,
              child: RepaintBoundary(
                key: _shot,
                child: ColoredBox(
                  color: const Color(0xffffffff),
                  child: SizedBox(
                    width: 200,
                    height: 300,
                    child: CustomScrollView(
                      controller: controller,
                      slivers: [
                        MzSliver(
                          sectionDecoration: MzSectionDecoration.builder(
                            (info) => info.headerIndex == 0
                                ? MzSectionDecoration(
                                    decoration: BoxDecoration(
                                      color: _blue,
                                      borderRadius: BorderRadius.circular(16),
                                      border: Border.all(
                                        color: green,
                                        width: 2,
                                      ),
                                    ),
                                    margin: const EdgeInsets.fromLTRB(
                                      0,
                                      8,
                                      0,
                                      8,
                                    ),
                                    includeHeader: includeHeader,
                                    followsPin: true,
                                  )
                                : null,
                          ),
                          delegate: testIndexed(
                            itemCount: 30,
                            idAt: (i) => '$i',
                            kindAt: (i) => i == 0 || i == 6
                                ? TestRowKind.header
                                : footer && i == 5
                                ? TestRowKind.footer
                                : TestRowKind.item,
                            sectionIdAt: (i) => switch (i) {
                              0 || 6 => null,
                              < 6 => '0',
                              _ => '6',
                            },
                            extentAt: (_) => 40,
                            itemBuilder: (_, i) => ColoredBox(
                              color: i == 0 || (footer && i == 5)
                                  ? const Color(0x00000000)
                                  : _red,
                              child: const SizedBox(height: 40),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        controller.jumpTo(scroll);
        await tester.pump();
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(_shot),
        );
        late ByteData bytes;
        await tester.runAsync(() async {
          final image = await boundary.toImage();
          bytes = (await image.toByteData())!;
          image.dispose();
        });
        return bytes;
      }

      (int, int, int) rgb(ByteData bytes, int x, int y) {
        final at = (y * 200 + x) * 4;
        return (
          bytes.getUint8(at),
          bytes.getUint8(at + 1),
          bytes.getUint8(at + 2),
        );
      }

      // 1) includeHeader: true, scrolled 100px: pinned header sits at y=0..40;
      // card clamps to y=8..end with rounded top border at y=8..10 intact.
      final withHeader = await render(includeHeader: true);
      expect(rgb(withHeader, 100, 4), (255, 255, 255)); // above top margin
      expect(rgb(withHeader, 1, 9), (255, 255, 255)); // outside 16px top-left r
      expect(rgb(withHeader, 100, 9), (0, 255, 0)); // green top border intact
      expect(rgb(withHeader, 100, 24), (0, 0, 255)); // blue fill behind header
      expect(rgb(withHeader, 100, 60), (255, 0, 0)); // red item below header

      // 2) includeHeader: false, scrolled 100px: card clamps below header
      // (y=40+8=48); top margin (y=44) has no row bleed, top-left outside
      // corner (1, 49) has no red row bleed (RRect clipped!), green top border
      // at y=49 is intact, red row paints inside at y=68, AND sibling section
      // at y=160+ paints full-width (x=2) unclipped!
      final bodyOnly = await render(includeHeader: false);
      expect(rgb(bodyOnly, 100, 20), (255, 255, 255)); // header clear
      expect(rgb(bodyOnly, 100, 44), (255, 255, 255)); // margin gap clear
      expect(rgb(bodyOnly, 1, 49), (255, 255, 255)); // corner outside radius
      expect(rgb(bodyOnly, 100, 49), (0, 255, 0)); // green top border intact
      expect(rgb(bodyOnly, 100, 68), (255, 0, 0)); // red row inside card
      // Sibling section header 6 (natural y=240 -> screen y=140) unclipped.
      expect(rgb(bodyOnly, 2, 160), (255, 0, 0));

      // 3) Pinned footer with includeFooter: true at scroll=0 (section height
      // 240, viewport 300).
      final withFooter = await render(
        includeHeader: true,
        scroll: 0,
        footer: true,
      );
      // Section ends at y=240 (bottom border at y=231), fully visible.
      expect(rgb(withFooter, 100, 231), (0, 255, 0));

      // 4) Bottom-edge clamping when a followsPin section extends past the
      // viewport bottom (even with NO own pinned footer, at scroll=0!).
      // Section 6 starts at item 6 (natural y=240) and spans items 6..29
      // (y=240..1200) well past the 300px viewport bottom. With followsPin on
      // all sections, the bottom rounded border stays permanently visible at
      // y = 300 - margin(8) - border(1) = 291, outside corner (1, 291) is
      // white, and rows below 292 clip cleanly inside the bottom margin!
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final c4 = ScrollController();
      addTearDown(c4.dispose);
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.topLeft,
            child: RepaintBoundary(
              key: _shot,
              child: ColoredBox(
                color: const Color(0xffffffff),
                child: SizedBox(
                  width: 200,
                  height: 300,
                  child: CustomScrollView(
                    controller: c4,
                    slivers: [
                      MzSliver(
                        sectionDecoration: MzSectionDecoration(
                          decoration: BoxDecoration(
                            color: _blue,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: green, width: 2),
                          ),
                          margin: const EdgeInsets.fromLTRB(0, 8, 0, 8),
                          includeHeader: false,
                          followsPin: true,
                        ),
                        delegate: testIndexed(
                          itemCount: 30,
                          idAt: (i) => '$i',
                          kindAt: (i) =>
                              i == 0 ? TestRowKind.header : TestRowKind.item,
                          sectionIdAt: (i) => i == 0 ? null : '0',
                          extentAt: (_) => 40,
                          itemBuilder: (_, i) => ColoredBox(
                            color: i == 0 ? const Color(0x00000000) : _red,
                            child: const SizedBox(height: 40),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      final b4 = tester.renderObject<RenderRepaintBoundary>(find.byKey(_shot));
      late ByteData bytes4;
      await tester.runAsync(() async {
        final image = await b4.toImage();
        bytes4 = (await image.toByteData())!;
        image.dispose();
      });
      // Bottom margin (y=296) is pure white (zero red row bleed).
      expect(rgb(bytes4, 100, 296), (255, 255, 255));
      // Bottom-left outside corner (1, 291) is pure white (RRect clipped!).
      expect(rgb(bytes4, 1, 291), (255, 255, 255));
      // Green bottom border at y=291 is permanently visible!
      expect(rgb(bytes4, 100, 291), (0, 255, 0));
      // Red row paints cleanly inside the card at y=270.
      expect(rgb(bytes4, 100, 270), (255, 0, 0));
    },
  );

  testWidgets(
    'nested pinned sub-header inside a followsPin includeHeader:false card '
    'stays corner-clipped both pinned and during push-off',
    (tester) async {
      const green = Color(0xff00ff00);
      const blue = Color(0xff0000ff);
      final controller = ScrollController();
      addTearDown(controller.dispose);
      const radius = BorderRadius.all(Radius.circular(16));
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.topLeft,
            child: RepaintBoundary(
              key: _shot,
              child: ColoredBox(
                color: const Color(0xffffffff),
                child: SizedBox(
                  width: 200,
                  height: 300,
                  child: CustomScrollView(
                    controller: controller,
                    slivers: [
                      MzSliver(
                        sectionDecoration: MzSectionDecoration.builder(
                          (section) => section.headerIndex == 0
                              ? const MzSectionDecoration(
                                  decoration: BoxDecoration(
                                    color: Color(0xffffffff),
                                    borderRadius: radius,
                                    border: Border.fromBorderSide(
                                      BorderSide(color: green, width: 2),
                                    ),
                                  ),
                                  includeHeader: false,
                                  followsPin: true,
                                )
                              : null,
                        ),
                        delegate: MzSliverChildBuilderDelegate(
                          childCount: 16,
                          itemKindBuilder: (i) => switch (i) {
                            0 => const MzSliverItemKind.header(level: 0),
                            1 => const MzSliverItemKind.header(level: 1),
                            8 => const MzSliverItemKind.header(level: 0),
                            _ => MzSliverItemKind.item,
                          },
                          itemExtentBuilder: (_) => 40,
                          builder: (_, i) => ColoredBox(
                            color: switch (i) {
                              0 || 8 => const Color(0xffeeeeee),
                              1 => blue,
                              _ => _red,
                            },
                            child: const SizedBox(height: 40),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      Future<(int, int, int) Function(int, int)> capture() async {
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(_shot),
        );
        late ByteData bytes;
        late int w;
        await tester.runAsync(() async {
          final image = await boundary.toImage();
          w = image.width;
          bytes = (await image.toByteData())!;
          image.dispose();
        });
        (int, int, int) pixelAt(int x, int y) {
          final i = (y * w + x) * 4;
          return (
            bytes.getUint8(i),
            bytes.getUint8(i + 1),
            bytes.getUint8(i + 2),
          );
        }

        return pixelAt;
      }

      // 1. Scrolled inside section 0 (scroll=120): header 0 at y=0..40,
      //    nested pinned blue sub-header 1 at y=40..80, red rows clipped >= 80.
      controller.jumpTo(120);
      await tester.pump();
      final px1 = await capture();
      // Top-left outside corner of card (1, 41) must be pure white (NOT blue!).
      expect(px1(1, 41), (255, 255, 255));
      // Green top border of card at (100, 41).
      expect(px1(100, 41), (0, 255, 0));
      // Blue sub-header paints cleanly inside the card at (100, 60).
      expect(px1(100, 60), (0, 0, 255));
      // Red scrolling row paints below the blue sub-header at (100, 100).
      expect(px1(100, 100), (255, 0, 0));

      // 2. Push-off: section 0 ends at item 8 (y = 8 * 40 = 320). At
      //    scroll=260, item 8 sits at y=60, pushing blue sub-header 1 halfway
      //    up behind header 0 (y=20..60, visible slice y=40..60).
      controller.jumpTo(260);
      await tester.pump();
      final px2 = await capture();
      // Header 0 at (100, 20) is pure grey (zero blue bleed behind header 0).
      expect(px2(100, 20), (238, 238, 238));
      // Top-left outside corner of card (1, 41) is STILL pure white!
      expect(px2(1, 41), (255, 255, 255));
      // Blue receding slice visible at (100, 50).
      expect(px2(100, 50), (0, 0, 255));
    },
  );

  testWidgets(
    'rounded MzSectionDecoration clips first and last row borders inside '
    'borderRadius by default, and clipBehavior: Clip.none disables it',
    (tester) async {
      const green = Color(0xff00ff00);
      const radius = BorderRadius.all(Radius.circular(16));

      Future<(int, int, int) Function(int, int)> pump(Clip? clip) async {
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Align(
              alignment: Alignment.topLeft,
              child: RepaintBoundary(
                key: _shot,
                child: ColoredBox(
                  color: const Color(0xffffffff),
                  child: SizedBox(
                    width: 200,
                    height: 200,
                    child: CustomScrollView(
                      slivers: [
                        MzSliver(
                          sectionDecoration: MzSectionDecoration(
                            decoration: const BoxDecoration(
                              color: Color(0xffffffff),
                              borderRadius: radius,
                              border: Border.fromBorderSide(
                                BorderSide(color: green, width: 2),
                              ),
                            ),
                            margin: const EdgeInsets.symmetric(horizontal: 10),
                            includeHeader: false,
                            clipBehavior: clip,
                          ),
                          delegate: MzSliverChildBuilderDelegate(
                            childCount: 4,
                            itemKindBuilder: (i) => i == 0
                                ? const MzSliverItemKind.header(level: 0)
                                : MzSliverItemKind.item,
                            itemExtentBuilder: (_) => 40,
                            builder: (_, i) => i == 0
                                ? const SizedBox(height: 40)
                                : const DecoratedBox(
                                    decoration: BoxDecoration(
                                      border: Border(
                                        top: BorderSide(color: _red, width: 4),
                                        bottom: BorderSide(
                                          color: _red,
                                          width: 4,
                                        ),
                                      ),
                                    ),
                                    child: SizedBox(height: 40),
                                  ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(_shot),
        );
        late ByteData bytes;
        late int w;
        await tester.runAsync(() async {
          final image = await boundary.toImage();
          w = image.width;
          bytes = (await image.toByteData())!;
          image.dispose();
        });
        (int, int, int) pixelAt(int x, int y) {
          final i = (y * w + x) * 4;
          return (
            bytes.getUint8(i),
            bytes.getUint8(i + 1),
            bytes.getUint8(i + 2),
          );
        }

        return pixelAt;
      }

      // Section card spans x=10..190, y=40..160 with 16px rounded corners.
      // Default (clipBehavior: null) clips both margins and rounded corners.
      final clipped = await pump(null);
      // Outside left margin on the last row's bottom border (x=4, y=158):
      // white!
      expect(clipped(4, 158), (255, 255, 255));
      // Outside bottom-left rounded corner (x=11, y=158): pure white (no red!).
      expect(clipped(11, 158), (255, 255, 255));
      // Outside top-left rounded corner (x=11, y=42): pure white (no red!).
      expect(clipped(11, 42), (255, 255, 255));
      // Inside last row's bottom border (x=100, y=157): red border visible.
      expect(clipped(100, 157), (255, 0, 0));

      // Clip.none disables clipping so the row border extends past the corner.
      final unclipped = await pump(Clip.none);
      expect(unclipped(4, 158), (255, 0, 0));
      expect(unclipped(11, 158), (255, 0, 0));
    },
  );

  testWidgets('the rows still reach a viewport edge no pinned item is held '
      'at', (tester) async {
    final pixels = await _paintPinnedEdges(
      tester,
      dpr: 2,
      axis: Axis.vertical,
      reverse: false,
      footer: false,
    );
    final (r, g) = pixels(_trailPixel);
    expect(r - g, greaterThan(200));
  });

  testWidgets('the rows clip is a single ClipRectLayer only with '
      'clipRowsAtPinnedEdges', (tester) async {
    bool rowsClipped() {
      final list = tester.renderObject<RenderMzSliver>(
        find.byType(RawMzSliver),
      );
      return list.debugSelfClipLayer!.firstChild is ClipRectLayer;
    }

    await _paintPinnedEdges(
      tester,
      dpr: 2,
      axis: Axis.vertical,
      reverse: false,
      clip: false,
    );
    expect(rowsClipped(), isFalse);
    await _paintPinnedEdges(
      tester,
      dpr: 2,
      axis: Axis.vertical,
      reverse: false,
    );
    expect(rowsClipped(), isTrue);
    // Even with nested held chains, a single rectangular clip suffices.
    await _paintPinnedEdges(
      tester,
      dpr: 2,
      axis: Axis.vertical,
      reverse: false,
      nested: true,
    );
    expect(rowsClipped(), isTrue);
  });
}

const _shot = Key('shot');
const _red = Color(0xffff0000);
const _blue = Color(0xff0000ff);

// The viewport's edges in device pixels: 30.3 and 930.8, inside pixels
// the hard clip keeps (their centres are inside).
const _leadPixel = 30;
const _trailPixel = 930;

/// Paints a list with a pinned header and footer (without [footer], an
/// item in its place), scrolled so rows sit under both, in a viewport whose
/// edges fall inside device pixels [_leadPixel] and [_trailPixel]; returns
/// the red and green of the pixel at a main-axis device pixel, in the
/// middle of the cross axis.
Future<(int, int) Function(int)> _paintPinnedEdges(
  WidgetTester tester, {
  required double dpr,
  required Axis axis,
  required bool reverse,
  Color headerColor = _blue,
  Color footerColor = _blue,
  bool footer = true,
  bool clip = true,
  bool nested = false,
}) async {
  tester.view.devicePixelRatio = dpr;
  addTearDown(tester.view.reset);
  final controller = ScrollController();
  addTearDown(controller.dispose);
  final vertical = axis == Axis.vertical;
  final lead = (_leadPixel + 0.3) / dpr;
  final extent = 900.5 / dpr;
  const cross = 200.0;
  const count = 62;
  Widget item(Color color, double size) => ColoredBox(
    color: color,
    child: SizedBox(
      width: vertical ? null : size,
      height: vertical ? size : null,
    ),
  );
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: RepaintBoundary(
          key: _shot,
          child: ColoredBox(
            color: const Color(0xffffffff),
            child: SizedBox(
              width: vertical ? cross : lead + extent + 20,
              height: vertical ? lead + extent + 20 : cross,
              child: Padding(
                padding: vertical
                    ? EdgeInsets.only(top: lead)
                    : EdgeInsets.only(left: lead),
                child: Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: vertical ? cross : extent,
                    height: vertical ? extent : cross,
                    child: CustomScrollView(
                      controller: controller,
                      scrollDirection: axis,
                      reverse: reverse,
                      slivers: [
                        MzSliver(
                          pinning: MzSliverPinning(clipRows: clip),
                          delegate: nested
                              ? _nestedData(count, item)
                              : testIndexed(
                                  itemCount: count,
                                  idAt: (i) => '$i',
                                  kindAt: (i) => i == 0
                                      ? TestRowKind.header
                                      : i == count - 1 && footer
                                      ? TestRowKind.footer
                                      : TestRowKind.item,
                                  extentAt: (i) =>
                                      i == 0 || i == count - 1 ? 40 : 33.3,
                                  dataVersion: footer,
                                  itemBuilder: (_, i) => i == 0
                                      ? item(headerColor, 40)
                                      : i == count - 1 && footer
                                      ? item(footerColor, 40)
                                      : item(_red, 33.3),
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  controller.jumpTo(100);
  await tester.pump();
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_shot),
  );
  late ByteData bytes;
  late int width;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: dpr);
    width = image.width;
    bytes = (await image.toByteData())!;
    image.dispose();
  });
  final mid = (cross * dpr / 2).floor();
  (int, int) pixelAt(int main) {
    final i = (vertical ? main * width + mid : mid * width + main) * 4;
    return (bytes.getUint8(i), bytes.getUint8(i + 1));
  }

  return pixelAt;
}

/// Two nested sections ('0' holds '1'), each with a header and a footer
/// 40 high, around red rows: held, each chain has a seam 40 inside its edge.
MzSliverChildDelegate _nestedData(
  int count,
  Widget Function(Color, double) item,
) {
  bool pinned(int i) => i < 2 || i >= count - 2;
  return testIndexed(
    itemCount: count,
    idAt: (i) => '$i',
    kindAt: (i) => i < 2
        ? TestRowKind.header
        : i >= count - 2
        ? TestRowKind.footer
        : TestRowKind.item,
    sectionIdAt: (i) => switch (i) {
      0 => null,
      1 => '0',
      _ when i == count - 1 => '0',
      _ => '1',
    },
    extentAt: (i) => pinned(i) ? 40 : 33.3,
    dataVersion: 'nested',
    itemBuilder: (_, i) => pinned(i) ? item(_blue, 40) : item(_red, 33.3),
  );
}

class _PaintedItemsAuditLayout extends MzSliverLayout {
  const _PaintedItemsAuditLayout(this.onPaint);

  final void Function(MzSliverPaintContext context) onPaint;

  @override
  double computeLayout({
    required SliverConstraints constraints,
    required TextDirection textDirection,
    required int itemCount,
    required MzItemExtentSource items,
    required MzItemLayoutSink sink,
  }) {
    sink.ensureSized(itemCount);
    var y = 0.0;
    for (var i = 0; i < itemCount; i++) {
      final e = items.extentOf(i);
      sink
        ..naturalOffsets[i] = y
        ..extents[i] = e
        ..crossOffsets[i] = 0
        ..crossExtents[i] = constraints.crossAxisExtent;
      y += e;
    }
    return y;
  }

  @override
  void paint(MzSliverPaintContext context) => onPaint(context);

  @override
  bool shouldRelayout(_PaintedItemsAuditLayout oldLayout) => false;
}
