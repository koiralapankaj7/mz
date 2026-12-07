// Golden tests for the main visual surfaces of `MzSliver`.
//
// These are intentionally minimal — each golden isolates one rendering
// concern so a regression points at the specific visual contract that
// broke:
//
//   * header_pin_active              — leading pin chain rendered.
//   * footer_pin_active              — trailing pin chain rendered.
//   * multi_depth_header_chain       — depth-0 + depth-1 headers stacked.
//   * drop_indicator_line            — line indicator on item edge.
//   * drop_indicator_highlight       — highlight indicator over a grid cell.
//   * section_decoration_pinned_card — nested rounded cards with followsPin.
//   * section_decoration_dark_rtl    — dark theme + RTL card with pins.
//   * masonry_layout                 — multi-column staggered masonry + header.
//
// Each host compares against its own images, pixel for pixel
// (`goldens/linux/`, `goldens/macos/`; see `support/platform_golden.dart`
// for why not one set with a tolerance). Regenerate after an intentional
// visual change on every host that has a folder:
//
// ```
// flutter test test/golden_test.dart --update-goldens
// ```

@Tags(['golden'])
library;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';
import 'package:mz_slivers/src/reorder/paint_state.dart';

import 'support/platform_golden.dart';
import 'support/test_pinned_section_list_view.dart';
import 'support/test_rows.dart';

const _viewportSize = Size(360, 480);

/// Pumps [child] into a sized, themed shell and waits for layout to
/// settle. All goldens share this harness so the rendered chrome is
/// constant across snapshots.
Future<void> _pumpGolden(
  WidgetTester tester, {
  required Widget child,
  Brightness brightness = Brightness.light,
  TextDirection textDirection = TextDirection.ltr,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: brightness,
        colorSchemeSeed: const Color(0xFF1565C0),
        textTheme: const TextTheme(
          bodyMedium: TextStyle(fontFamily: 'Ahem'),
          bodyLarge: TextStyle(fontFamily: 'Ahem'),
          titleMedium: TextStyle(fontFamily: 'Ahem'),
        ),
      ),
      home: Directionality(
        textDirection: textDirection,
        child: Scaffold(
          body: Center(
            child: SizedBox.fromSize(size: _viewportSize, child: child),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Widget _header(String label, {int depth = 0}) => Container(
  height: 32 + depth * 4.0,
  color: depth == 0 ? const Color(0xFF1565C0) : const Color(0xFF42A5F5),
  alignment: Alignment.centerLeft,
  padding: EdgeInsets.only(left: 8 + depth * 16.0),
  child: Text(label, style: const TextStyle(color: Colors.white, fontSize: 14)),
);

Widget _item(String label) => Container(
  height: 40,
  color: Colors.white,
  alignment: Alignment.centerLeft,
  padding: const EdgeInsets.symmetric(horizontal: 16),
  child: Text(label, style: const TextStyle(fontSize: 14)),
);

Widget _footer(String label) => Container(
  height: 28,
  color: const Color(0xFF263238),
  alignment: Alignment.centerLeft,
  padding: const EdgeInsets.symmetric(horizontal: 16),
  child: Text(label, style: const TextStyle(color: Colors.white, fontSize: 13)),
);

/// Matches a painter that fills a rect with [color] anywhere in its
/// display list (`paints..rect` would test only the first rect).
PaintPattern _paintsRectOf(Color color) => paints
  ..something(
    (method, arguments) =>
        method == #drawRect &&
        (arguments[1] as Paint).color.toARGB32() == color.toARGB32(),
  );

void main() {
  // A test whose image this host lacks skips (`platformGoldenMissing`).
  group('MzSliver — golden visuals', () {
    testWidgets('header_pin_active: depth-0 header pins at viewport top', (
      tester,
    ) async {
      final items = <TestRow>[
        TestRow.header(id: 'h0', builder: (_) => _header('Section A')),
        for (var i = 0; i < 30; i++)
          TestRow.item(id: 'a$i', extent: 40, builder: (_) => _item('A.$i')),
      ];
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await _pumpGolden(
        tester,
        child: MzPinnedSectionListView(items: items, controller: controller),
      );
      // Scroll past the header's natural y so it pins.
      controller.jumpTo(120);
      await tester.pump();
      await expectLater(
        find.byType(MzPinnedSectionListView),
        matchesPlatformGolden('header_pin_active'),
      );
    }, skip: platformGoldenMissing('header_pin_active'));

    testWidgets('footer_pin_active: depth-0 footer pins at viewport bottom', (
      tester,
    ) async {
      final items = <TestRow>[
        TestRow.header(id: 'h0', builder: (_) => _header('Section A')),
        for (var i = 0; i < 4; i++)
          TestRow.item(id: 'a$i', extent: 40, builder: (_) => _item('A.$i')),
        TestRow.footer(
          id: 'f0',
          parent: 'h0',
          builder: (_) => _footer('Totals'),
        ),
        // Another section so the footer has something to pin against —
        // its anchor stays in view while the section content fits the
        // upper part of the viewport.
        TestRow.header(id: 'h1', builder: (_) => _header('Section B')),
        for (var i = 0; i < 30; i++)
          TestRow.item(id: 'b$i', extent: 40, builder: (_) => _item('B.$i')),
      ];
      await _pumpGolden(tester, child: MzPinnedSectionListView(items: items));
      await expectLater(
        find.byType(MzPinnedSectionListView),
        matchesPlatformGolden('footer_pin_active'),
      );
    }, skip: platformGoldenMissing('footer_pin_active'));

    testWidgets(
      'multi_depth_header_chain: depth-0 + depth-1 headers stack at top',
      (tester) async {
        final items = <TestRow>[
          TestRow.header(id: 'h0', builder: (_) => _header('Q1')),
          TestRow.header(
            id: 'h0a',
            parent: 'h0',
            builder: (_) => _header('January', depth: 1),
          ),
          for (var i = 0; i < 30; i++)
            TestRow.item(
              id: 'i$i',
              extent: 40,
              builder: (_) => _item('Item $i'),
            ),
        ];
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await _pumpGolden(
          tester,
          child: MzPinnedSectionListView(items: items, controller: controller),
        );
        // Scroll past both headers so the chain stacks.
        controller.jumpTo(200);
        await tester.pump();
        await expectLater(
          find.byType(MzPinnedSectionListView),
          matchesPlatformGolden('multi_depth_header_chain'),
        );
      },
      skip: platformGoldenMissing('multi_depth_header_chain'),
    );

    testWidgets('drop_indicator_line: line indicator paints on an item edge', (
      tester,
    ) async {
      // Renderer-level paint API — exercise via setDropTarget on the
      // first MzSliver render object.
      const indicator = MzLineDropIndicator(thickness: 3);
      final items = <TestRow>[
        for (var i = 0; i < 8; i++)
          TestRow.item(id: 'i$i', extent: 40, builder: (_) => _item('Item $i')),
      ];
      await _pumpGolden(
        tester,
        child: MzPinnedSectionListView(
          items: items,
          reorder: MzReorderConfig(
            onReorder: (_) {},
            motion: const MzReorderMotion(displaceDuringDrag: false),
            dropIndicator: indicator,
          ),
        ),
      );
      final renderer = tester.renderObject(
        find.byType(MzPinnedSectionListView).first,
      );
      // Walk to find our internal RenderMzSliver. It's the first
      // RenderSliver in the subtree.
      final probe = renderer;
      RenderSliver? sliver;
      void visit(RenderObject node) {
        if (node is RenderSliver && sliver == null) sliver = node;
        node.visitChildren(visit);
      }

      probe.visitChildren(visit);
      // A drag hands the renderer its indicator, then the target.
      final render = sliver! as RenderMzSliver;
      render.reorderPaint = MzSliverReorderPaint(render)
        ..setDropIndicator(indicator)
        ..setDropTarget(3, MzDropEdge.after);
      await tester.pump();
      // The image must show the line, not only the rows.
      expect(sliver, _paintsRectOf(indicator.color));
      await expectLater(
        find.byType(MzPinnedSectionListView),
        matchesPlatformGolden('drop_indicator_line'),
      );
    }, skip: platformGoldenMissing('drop_indicator_line'));

    testWidgets('drop_indicator_highlight: highlight fills a grid cell', (
      tester,
    ) async {
      const indicator = MzHighlightDropIndicator(color: Color(0x661565C0));
      final items = <TestRow>[
        for (var i = 0; i < 12; i++)
          TestRow.item(id: 'g$i', builder: (_) => _item('G$i')),
      ];
      await _pumpGolden(
        tester,
        child: MzPinnedSectionListView(
          items: items,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            mainAxisExtent: 60,
          ),
          reorder: MzReorderConfig(
            onReorder: (_) {},
            motion: const MzReorderMotion(displaceDuringDrag: false),
            dropIndicator: indicator,
          ),
        ),
      );
      RenderSliver? sliver;
      void visit(RenderObject node) {
        if (node is RenderSliver && sliver == null) sliver = node;
        node.visitChildren(visit);
      }

      tester
          .renderObject(find.byType(MzPinnedSectionListView))
          .visitChildren(visit);
      final render = sliver! as RenderMzSliver;
      render.reorderPaint = MzSliverReorderPaint(render)
        ..setDropIndicator(indicator)
        ..setDropTarget(4, MzDropEdge.after);
      await tester.pump();
      expect(sliver, _paintsRectOf(indicator.color));
      await expectLater(
        find.byType(MzPinnedSectionListView),
        matchesPlatformGolden('drop_indicator_highlight'),
      );
    }, skip: platformGoldenMissing('drop_indicator_highlight'));

    testWidgets(
      'section_decoration_pinned_card: nested rounded cards follow pins',
      (tester) async {
        final kinds = <MzSliverItemKind>[
          const MzSliverItemKind.header(level: 0),
          const MzSliverItemKind.header(level: 1),
          for (var i = 0; i < 16; i++) MzSliverItemKind.item,
          const MzSliverItemKind.footer(level: 1),
          const MzSliverItemKind.footer(level: 0),
        ];
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await _pumpGolden(
          tester,
          child: CustomScrollView(
            controller: controller,
            slivers: [
              MzSliver(
                delegate: MzSliverChildBuilderDelegate(
                  childCount: kinds.length,
                  itemKindBuilder: (i) => kinds[i],
                  itemExtentBuilder: (i) => kinds[i].isItem ? 40 : null,
                  builder: (context, i) {
                    final kind = kinds[i];
                    if (kind.isHeader) {
                      return _header(
                        kind.level == 0 ? 'Outer' : 'Inner',
                        depth: kind.level!,
                      );
                    }
                    if (kind.isFooter) {
                      return _footer(
                        kind.level == 0 ? 'Outer total' : 'Inner total',
                      );
                    }
                    return Container(
                      height: 40,
                      alignment: Alignment.centerLeft,
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Text(
                        'Row ${i - 1}',
                        style: const TextStyle(fontSize: 13),
                      ),
                    );
                  },
                ),
                sectionSpacing: const MzSectionSpacing(
                  before: 6,
                  afterHeader: 2,
                  beforeFooter: 2,
                  after: 6,
                ),
                sectionDecoration: MzSectionDecoration.builder(
                  (section) => MzSectionDecoration(
                    decoration: BoxDecoration(
                      color: section.depth == 0
                          ? const Color(0xFFE8EEF8)
                          : const Color(0xFFF5F7FC),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: section.depth == 0
                            ? const Color(0xFF1565C0)
                            : const Color(0xFF64B5F6),
                        width: 1.5,
                      ),
                    ),
                    margin: EdgeInsets.symmetric(
                      horizontal: 8.0 + section.depth * 8.0,
                      vertical: 4,
                    ),
                    followsPin: true,
                  ),
                ),
              ),
            ],
          ),
        );
        controller.jumpTo(120);
        await tester.pump();
        await expectLater(
          find.byType(CustomScrollView),
          matchesPlatformGolden('section_decoration_pinned_card'),
        );
      },
      skip: platformGoldenMissing('section_decoration_pinned_card'),
    );

    testWidgets(
      'section_decoration_dark_rtl: dark theme RTL card with pinned edges',
      (tester) async {
        final kinds = <MzSliverItemKind>[
          const MzSliverItemKind.header(level: 0),
          for (var i = 0; i < 16; i++) MzSliverItemKind.item,
          const MzSliverItemKind.footer(level: 0),
        ];
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await _pumpGolden(
          tester,
          brightness: Brightness.dark,
          textDirection: TextDirection.rtl,
          child: CustomScrollView(
            controller: controller,
            slivers: [
              MzSliver(
                delegate: MzSliverChildBuilderDelegate(
                  childCount: kinds.length,
                  itemKindBuilder: (i) => kinds[i],
                  itemExtentBuilder: (i) => kinds[i].isItem ? 40 : null,
                  builder: (context, i) {
                    final kind = kinds[i];
                    if (kind.isHeader) {
                      return Container(
                        height: 36,
                        color: const Color(0xFF1E3A5F),
                        alignment: AlignmentDirectional.centerStart,
                        padding: const EdgeInsetsDirectional.only(
                          start: 16,
                          end: 12,
                        ),
                        child: const Text(
                          'RTL Header',
                          style: TextStyle(color: Colors.white, fontSize: 13),
                        ),
                      );
                    }
                    if (kind.isFooter) {
                      return Container(
                        height: 28,
                        color: const Color(0xFF263238),
                        alignment: AlignmentDirectional.centerStart,
                        padding: const EdgeInsetsDirectional.only(
                          start: 16,
                          end: 12,
                        ),
                        child: const Text(
                          'RTL Footer',
                          style: TextStyle(color: Colors.white, fontSize: 12),
                        ),
                      );
                    }
                    return Container(
                      height: 40,
                      alignment: AlignmentDirectional.centerStart,
                      padding: const EdgeInsetsDirectional.only(
                        start: 20,
                        end: 12,
                      ),
                      child: Text(
                        'Item $i',
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 13,
                        ),
                      ),
                    );
                  },
                ),
                sectionDecoration: MzSectionDecoration(
                  decoration: BoxDecoration(
                    color: const Color(0xFF1F2633),
                    borderRadius: const BorderRadiusDirectional.horizontal(
                      start: Radius.circular(14),
                    ),
                    border: Border.all(
                      color: const Color(0xFF64B5F6),
                      width: 1.5,
                    ),
                  ),
                  margin: const EdgeInsetsDirectional.fromSTEB(12, 4, 4, 4),
                  followsPin: true,
                ),
              ),
            ],
          ),
        );
        controller.jumpTo(100);
        await tester.pump();
        await expectLater(
          find.byType(CustomScrollView),
          matchesPlatformGolden('section_decoration_dark_rtl'),
        );
      },
      skip: platformGoldenMissing('section_decoration_dark_rtl'),
    );

    testWidgets(
      'masonry_layout: multi-column varied-height tiles under pinned header',
      (tester) async {
        const colors = [
          Color(0xFFBBDEFB),
          Color(0xFFC8E6C9),
          Color(0xFFFFE0B2),
          Color(0xFFE1BEE7),
        ];
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await _pumpGolden(
          tester,
          child: CustomScrollView(
            controller: controller,
            slivers: [
              MzSliver(
                layout: const MzMasonryLayout(
                  gridDelegate: MzMasonryGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                  ),
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  padding: EdgeInsets.all(8),
                ),
                delegate: MzSliverChildBuilderDelegate(
                  childCount: 19,
                  itemKindBuilder: (i) => i == 0
                      ? const MzSliverItemKind.header(level: 0)
                      : MzSliverItemKind.item,
                  builder: (context, i) {
                    if (i == 0) return _header('Masonry');
                    final tile = i - 1;
                    return Container(
                      height: 44 + (tile % 4) * 24.0,
                      decoration: BoxDecoration(
                        color: colors[tile % colors.length],
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFF455A64)),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        'T$tile',
                        style: const TextStyle(fontSize: 12),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        );
        controller.jumpTo(40);
        await tester.pump();
        await expectLater(
          find.byType(CustomScrollView),
          matchesPlatformGolden('masonry_layout'),
        );
      },
      skip: platformGoldenMissing('masonry_layout'),
    );
  });
}
