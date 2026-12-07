import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/data/mz_sliver_index.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';

import '../support/index_tables.dart';
import '../support/item_moves.dart';
import '../support/test_host.dart';
import '../support/test_pinned_section_list_view.dart';
import '../support/test_rows.dart';
import '../support/test_widgets.dart';

// ---- sliver ----

// Tests for lib/src/widgets/sliver.dart:
// the `MzSliver` widget — the public surface a consumer composes
// into a `CustomScrollView`. Behavioural correctness of the renderer
// and reorder machinery lives in render/render_mz_sliver_*_test.dart
// and reorder/drag_engine_*_test.dart; this file focuses on the
// *widget*: composition into a parent layout, passing through the
// configuration knobs, the controller wiring, and how the sliver
// composes with other slivers in the same CustomScrollView.

/// Convenience: pumps a `MaterialApp(home: Scaffold(body: SizedBox(...)))`
/// around a `CustomScrollView` with the supplied slivers and viewport
/// size. Keeps each composition test focused on the slivers, not on
/// the boilerplate scaffolding.
Future<void> _pumpScrollView(
  WidgetTester tester, {
  required List<Widget> slivers,
  ScrollController? controller,
  double width = viewportWidth,
  double height = viewportHeight,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: width,
          height: height,
          child: CustomScrollView(controller: controller, slivers: slivers),
        ),
      ),
    ),
  );
  await tester.pump();
}

// ---- sliver state ----

List<TestRow> _rows(int count) => [
  for (var i = 0; i < count; i++)
    TestRow.item(
      id: 'r$i',
      extent: 40,
      builder: (_) => SizedBox(height: 40, child: Text('row $i')),
    ),
];

Widget _app(Widget sliver, {ScrollController? controller}) => MaterialApp(
  home: Scaffold(
    body: CustomScrollView(controller: controller, slivers: [sliver]),
  ),
);

class _DisabledDirectionalFocusAction extends Action<DirectionalFocusIntent> {
  @override
  bool isEnabled(DirectionalFocusIntent intent) => false;

  @override
  void invoke(DirectionalFocusIntent intent) {}
}

// ---- unpinned footer ----

// Footers that do not pin (`MzSliverItemKind.footer(pinned: false)`,
// `MzSliverFooter(pinned: false)`): they scroll with the rows but still close
// their group, for section spacing and decorations, also of a header that
// does not pin.

const _fuBlue = Color(0xff0000ff);

Widget _box(String label, double height) =>
    SizedBox(height: height, child: Text(label));

Widget _fuHost(
  List<Widget> children, {
  MzSectionDecoration? decoration,
  MzSectionSpacing? spacing,
  ScrollController? controller,
}) => testHost([
  MzSliver.list(
    sectionDecoration: decoration,
    sectionSpacing: spacing,
    children: children,
  ),
], controller: controller);

/// A group: a 30-px header, [rows] 40-px rows and a 20-px footer.
MzSliverGroup _group(
  String id, {
  int rows = 1,
  bool pinHeader = true,
  bool pinFooter = false,
}) => MzSliverGroup(
  header: MzSliverHeader(pinned: pinHeader, child: _box('$id-head', 30)),
  footer: MzSliverFooter(pinned: pinFooter, child: _box('$id-foot', 20)),
  children: [for (var i = 0; i < rows; i++) _box('$id$i', 40)],
);

// ---- scroll jump ----

const _extent = 40.0;

/// Rows that count their mounts; placeholders are a distinct widget.
class _Row extends StatefulWidget {
  const _Row(this.index, this.live);
  final int index;
  final Set<int> live;
  @override
  State<_Row> createState() => _RowState();
}

class _RowState extends State<_Row> {
  @override
  void initState() {
    super.initState();
    widget.live.add(widget.index);
  }

  @override
  void dispose() {
    widget.live.remove(widget.index);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      SizedBox(height: _extent, child: Text('r${widget.index}'));
}

Widget _sjHost(
  ScrollController controller,
  Set<int> live, {
  bool placeholders = true,
  bool paced = true,
  int? chunkedMountBudget,
  MzSliverSkeleton? skeleton,
}) => testHost(
  [
    MzSliver(
      pacing: paced
          ? MzMountPacing(
              chunkedMountBudget: chunkedMountBudget,
              placeholderBuilder: placeholders
                  ? (_, i) => SizedBox(height: _extent, child: Text('p$i'))
                  : null,
            )
          : null,
      skeleton: skeleton,
      delegate: testIndexed(
        itemCount: 10000,
        idAt: (i) => 'r$i',
        extentAt: (_) => _extent,
        itemBuilder: (_, i) => _Row(i, live),
      ),
    ),
  ],
  alignment: Alignment.center,
  height: 400,
  controller: controller,
  cacheExtent: 200,
);

/// Drags the scroll position like a scrollbar thumb drag.
Drag _startDrag(ScrollController controller) =>
    controller.position.drag(DragStartDetails(), () {});

void _dragBy(Drag drag, double pixels) => drag.update(
  DragUpdateDetails(
    globalPosition: Offset.zero,
    delta: Offset(0, -pixels),
    primaryDelta: -pixels,
  ),
);

/// Indices of rows visible in the 400 px viewport at [offset].
Iterable<int> _visible(double offset) sync* {
  final first = offset ~/ _extent;
  for (var i = first; i * _extent < offset + 400; i++) {
    yield i;
  }
}

// ---- section items ----

// Non-pinning section starts (TestRow / TestRowKind.section):
// they scope sections for nesting and section decorations without joining
// the pin chain.

const _red = Color(0xffff0000);
const _siBlue = Color(0xff0000ff);
const _green = Color(0xff00ff00);

typedef _Item = (String id, TestRowKind kind, String? section, double h);

_Item _h(String id, double h, [String? parent]) =>
    (id, TestRowKind.header, parent, h);
_Item _s(String id, [String? parent]) => (id, TestRowKind.section, parent, 30);
_Item _i(String id, String? section) => (id, TestRowKind.item, section, 40);

MzSliverIndex _compile(List<_Item> items) =>
    MzSliverIndex.compileDelegate(_data(items));

MzSliverChildDelegate _data(List<_Item> items) => testIndexed(
  itemCount: items.length,
  idAt: (i) => items[i].$1,
  kindAt: (i) => items[i].$2,
  sectionIdAt: (i) => items[i].$3,
  extentAt: (i) => items[i].$4,
  dataVersion: items,
  itemBuilder: (_, i) =>
      SizedBox(height: items[i].$4, child: Text(items[i].$1)),
);

Widget _list(
  List<_Item> items, {
  MzSectionDecoration? Function(String)? decoration,
  Color? Function(String)? background,
  ScrollController? controller,
  MzReorderConfig? reorder,
}) => MaterialApp(
  home: CustomScrollView(
    controller: controller,
    slivers: [
      MzSliver(
        delegate: _data(items),
        layout: const MzListLayout(spacing: 4),
        sectionDecoration: decoration == null
            ? _fills(background, (i) => items[i].$1)
            : MzSectionDecoration.builder(
                (section) => decoration(items[section.headerIndex].$1),
              ),
        reorder: reorder,
      ),
    ],
  ),
);

RenderObject _sliver(WidgetTester tester) =>
    tester.renderObject(find.byType(MzSliver));

MzSectionDecoration _fill(Color color) =>
    MzSectionDecoration(decoration: BoxDecoration(color: color));

/// Every table of [actual] equals [expected]'s.
void _expectSameTables(MzSliverIndex actual, MzSliverIndex expected) {
  expect(actual.itemCount, expected.itemCount);
  expect(actual.flags, expected.flags);
  expect(actual.depths, expected.depths);
  expect(actual.parentIndex, expected.parentIndex);
  expect(actual.headerIndices, expected.headerIndices);
  expect(actual.headerBoundaries, expected.headerBoundaries);
  expect(actual.hasLooseSections, expected.hasLooseSections);
  expect(actual.sectionIndices, expected.sectionIndices);
  expect(actual.sectionParentIndex, expected.sectionParentIndex);
  expect(actual.sectionDepths, expected.sectionDepths);
  expect(actual.sectionBoundaries, expected.sectionBoundaries);
  for (var i = 0; i < actual.itemCount; i++) {
    expect(actual.isLooseHeader(i), expected.isLooseHeader(i), reason: '$i');
  }
}

/// A section decoration builder that fills each section with [colorOf]'s
/// color (what the removed `sectionBackground` painted).
MzSectionDecoration? _fills(
  Color? Function(String)? colorOf,
  String Function(int index) idAt,
) => colorOf == null
    ? null
    : MzSectionDecoration.builder(
        (section) => switch (colorOf(idAt(section.headerIndex))) {
          final color? => MzSectionDecoration(
            decoration: BoxDecoration(color: color),
          ),
          null => null,
        },
      );

// ---- semantic index ----

// Semantic indexes of items, as SliverChildBuilderDelegate gives them.

void main() {
  group('sliver', () {
    group('composition into a parent layout', () {
      testWidgets(
        'works alongside other widgets — pinning honours the inner viewport',
        (tester) async {
          final controller = ScrollController();
          addTearDown(controller.dispose);
          final items = flatItems(sections: 2, itemsPerSection: 3);
          // Wrap in a Column so the sliver isn't the only thing in the tree —
          // confirms the widget doesn't accidentally rely on outer layout
          // constraints it shouldn't depend on.
          await tester.pumpWidget(
            MaterialApp(
              debugShowCheckedModeBanner: false,
              home: Scaffold(
                body: Column(
                  children: [
                    const SizedBox(height: 60),
                    SizedBox(
                      width: viewportWidth,
                      height: viewportHeight - 60,
                      child: MzPinnedSectionListView(
                        items: items,
                        controller: controller,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
          await tester.pump();

          expect(find.text('S0'), findsOneWidget);
          // The first-section header stays pinned inside its own
          // viewport even when scrolled — the outer layout doesn't
          // interfere with sliver pinning.
          controller.jumpTo(80);
          await tester.pump();
          expect(find.text('S0'), findsOneWidget);
        },
      );

      testWidgets(
        'multiple MzSliver slivers can coexist in the same CustomScrollView',
        (tester) async {
          final controller = ScrollController();
          addTearDown(controller.dispose);
          await _pumpScrollView(
            tester,
            controller: controller,
            slivers: [
              MzSliver(
                delegate: keyedItems([
                  TestRow.header(
                    id: 'h1',
                    builder: (_) => const TestHeader(label: 'S1'),
                  ),
                  for (var i = 0; i < 3; i++)
                    TestRow.item(
                      id: 's1.i$i',
                      extent: 40,
                      builder: (_) => TestFixedItem(label: 's1.i$i'),
                    ),
                ]),
              ),
              MzSliver(
                delegate: keyedItems([
                  TestRow.header(
                    id: 'h2',
                    builder: (_) => const TestHeader(label: 'S2'),
                  ),
                  for (var i = 0; i < 3; i++)
                    TestRow.item(
                      id: 's2.i$i',
                      extent: 40,
                      builder: (_) => TestFixedItem(label: 's2.i$i'),
                    ),
                ]),
              ),
            ],
          );
          expect(find.text('S1'), findsOneWidget);
          expect(find.text('S2'), findsOneWidget);
          expect(find.text('s1.i0'), findsOneWidget);
          expect(find.text('s2.i0'), findsOneWidget);
        },
      );

      testWidgets('externally-provided ScrollController drives scrolling', (
        tester,
      ) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        final items = flatItems(itemsPerSection: 30);
        await pumpListView(tester, items: items, controller: controller);
        expect(find.text('0.0'), findsOneWidget);
        controller.jumpTo(800);
        await tester.pump();
        expect(controller.offset, 800);
      });
    });

    // =========================================================================
    // Composition with stock Flutter slivers — verifies our renderer's
    // SliverGeometry / applyPaintTransform / hit-test math compose correctly
    // when our sliver is one of many in a CustomScrollView.
    // =========================================================================

    group('composition with stock Flutter slivers', () {
      testWidgets(
        'SliverAppBar above us — pinned header from our sliver still pins '
        'below the app bar (non-zero precedingScrollExtent)',
        (tester) async {
          final controller = ScrollController();
          addTearDown(controller.dispose);
          await _pumpScrollView(
            tester,
            controller: controller,
            slivers: [
              const SliverAppBar(
                pinned: true,
                expandedHeight: 80,
                title: Text('AppBar'),
              ),
              MzSliver(
                delegate: keyedItems([
                  TestRow.header(
                    id: 'h0',
                    builder: (_) => const TestHeader(label: 'S0'),
                  ),
                  for (var i = 0; i < 30; i++)
                    TestRow.item(
                      id: 'i$i',
                      extent: 40,
                      builder: (_) => TestFixedItem(label: 'i$i'),
                    ),
                ]),
              ),
            ],
          );
          expect(find.text('AppBar'), findsOneWidget);
          expect(find.text('S0'), findsOneWidget);
          // Scroll past the first ten items — our header should still be
          // visible (it pins).
          controller.jumpTo(400);
          await tester.pump();
          expect(
            find.text('S0'),
            findsOneWidget,
            reason: 'our header pins even with a SliverAppBar above',
          );
        },
      );

      testWidgets(
        'pinChainSlidesIntoSibling=true — chain starts sliding off as the '
        'trailing sibling sliver enters the viewport',
        (tester) async {
          // Two MzSliver configurations: one with the flag off
          // (default Model A — pin until section end), one with the flag
          // on (Model B — slide off as next sibling visible). Pump the
          // same scroll position into both and confirm the pinned header
          // sits HIGHER (smaller y) in the Model B configuration than in
          // Model A — i.e. the chain has started sliding.
          Future<double> headerYWithFlag({required bool slide}) async {
            final controller = ScrollController();
            addTearDown(controller.dispose);
            await tester.pumpWidget(
              MaterialApp(
                home: Scaffold(
                  body: SizedBox(
                    width: viewportWidth,
                    height: viewportHeight,
                    child: CustomScrollView(
                      controller: controller,
                      slivers: [
                        MzSliver(
                          pinning: MzSliverPinning(
                            release: slide
                                ? MzPinRelease.slide
                                : MzPinRelease.atEnd,
                          ),
                          delegate: keyedItems([
                            TestRow.header(
                              id: 'h',
                              builder: (_) => const TestHeader(label: 'S'),
                            ),
                            for (var i = 0; i < 20; i++)
                              TestRow.item(
                                id: 'i$i',
                                extent: 40,
                                builder: (_) => TestFixedItem(label: 'i$i'),
                              ),
                          ]),
                        ),
                        SliverList(
                          delegate: SliverChildBuilderDelegate(
                            (_, i) =>
                                SizedBox(height: 40, child: Text('after$i')),
                            childCount: 30,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
            // Total MzSliver content = 40 (header) + 20*40 (items)
            // = 840. Scroll so the trailing SliverList is ~half visible
            // — i.e. our remaining content is roughly half the viewport.
            // Scroll position: 840 - viewportHeight/2 = 840 - 300 = 540.
            controller.jumpTo(540);
            await tester.pump();
            return tester.getTopLeft(find.byKey(const ValueKey('h'))).dy;
          }

          final yModelA = await headerYWithFlag(slide: false);
          final yModelB = await headerYWithFlag(slide: true);
          expect(
            yModelB,
            lessThan(yModelA),
            reason:
                'Model B should slide the header higher (smaller y) '
                'than Model A at the same scroll position',
          );
        },
      );

      testWidgets(
        'pinChainSlidesIntoSibling=true — a header never slides above '
        'its own place: a list shorter than the viewport keeps it on top',
        (tester) async {
          final controller = ScrollController();
          addTearDown(controller.dispose);
          await _pumpScrollView(
            tester,
            controller: controller,
            slivers: [
              MzSliver(
                pinning: const MzSliverPinning(release: MzPinRelease.slide),
                delegate: keyedItems([
                  TestRow.header(
                    id: 'h',
                    builder: (_) => const TestHeader(label: 'S'),
                  ),
                  for (var i = 0; i < 4; i++)
                    TestRow.item(
                      id: 'i$i',
                      extent: 40,
                      builder: (_) => TestFixedItem(label: 'i$i'),
                    ),
                ]),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 2000)),
            ],
          );
          // The trailing sibling fills 400 of the 600 px: the header stayed
          // 400 px above the viewport, hidden over its own rows.
          expect(tester.getTopLeft(find.byKey(const ValueKey('h'))).dy, 0);
          expect(tester.getTopLeft(find.byKey(const ValueKey('i0'))).dy, 40);
          // Scrolled part way, it scrolls away with its rows.
          controller.jumpTo(30);
          await tester.pump();
          expect(tester.getTopLeft(find.byKey(const ValueKey('h'))).dy, -30);
        },
      );

      testWidgets('pinned header respects constraints.overlap — pins below the '
          'preceding SliverAppBar, never behind it', (tester) async {
        // With a pinned SliverAppBar above us, our pinned header's
        // local y=0 corresponds to viewport y=0 (when the SliverAppBar
        // is fully collapsed). Without the overlap fix, our header
        // would pin at viewport y=0 — inside the SliverAppBar's pinned
        // region and hidden by it. With the fix it pins at
        // viewport y=`constraints.overlap` (the SliverAppBar's pinned
        // extent), flush below the SliverAppBar.
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await _pumpScrollView(
          tester,
          controller: controller,
          slivers: [
            const SliverAppBar(pinned: true, title: Text('AppBar')),
            MzSliver(
              delegate: keyedItems([
                TestRow.header(
                  id: 'h0',
                  builder: (_) => const TestHeader(label: 'S0'),
                ),
                for (var i = 0; i < 30; i++)
                  TestRow.item(
                    id: 'i$i',
                    extent: 40,
                    builder: (_) => TestFixedItem(label: 'i$i'),
                  ),
              ]),
            ),
          ],
        );
        // Scroll past the SliverAppBar's expanded portion + into the
        // items so the section-0 header is in its pinned state.
        controller.jumpTo(400);
        await tester.pump();

        // The SliverAppBar's pinned region is its `kToolbarHeight`
        // (56 by default). Our pinned header should sit at exactly
        // that y in the viewport — flush below the SliverAppBar.
        final hdrTop = tester.getTopLeft(find.byKey(const ValueKey('h0'))).dy;
        const expectedKToolbarHeight = 56.0;
        expect(
          hdrTop,
          closeTo(expectedKToolbarHeight, 0.5),
          reason:
              'pinned header should pin at constraints.overlap (the '
              "SliverAppBar's pinned extent), not behind it at y=0",
        );
      });

      testWidgets(
        'leading-header push self-clips so receding header does not paint over '
        'the preceding SliverAppBar',
        (tester) async {
          // Two sections with depth-0 headers, scroll until section 0's
          // header is being pushed up by section 1's incoming header.
          // The receding header's local y goes negative; without the
          // renderer's self-clip it would bleed into the SliverAppBar
          // region above.
          final controller = ScrollController();
          addTearDown(controller.dispose);
          await _pumpScrollView(
            tester,
            controller: controller,
            slivers: [
              const SliverAppBar(pinned: true, title: Text('AppBar')),
              MzSliver(
                delegate: keyedItems([
                  for (var s = 0; s < 3; s++) ...[
                    TestRow.header(
                      id: 'h$s',
                      builder: (_) => TestHeader(label: 'S$s'),
                    ),
                    for (var i = 0; i < 6; i++)
                      TestRow.item(
                        id: 'i$s.$i',
                        extent: 40,
                        builder: (_) => TestFixedItem(label: 'i$s.$i'),
                      ),
                  ],
                ]),
              ),
            ],
          );
          // Scroll into the section-0 → section-1 push window. With 6
          // items × 40 = 240 plus a 40-tall header, section 1 starts at
          // scroll 280. Land mid-transition.
          controller.jumpTo(270);
          await tester.pump();

          // Locate the renderer and assert the self-clip is engaged.
          final renderer = tester
              .renderObjectList<RenderMzSliver>(find.byType(MzSliver))
              .first;
          final clipLayer = renderer.debugSelfClipLayer;
          final needsCompositing = renderer.needsCompositing;
          expect(
            clipLayer,
            isNotNull,
            reason: 'pinned items should trigger the self-clip layer',
          );
          expect(
            needsCompositing,
            isTrue,
            reason:
                'needsCompositing must be true so the clip is a layer clip '
                '(applies to child compositor layers like RepaintBoundary); '
                'a software clip via canvas.clipRect would not propagate to '
                'children that paint into their own layers.',
          );
        },
      );

      testWidgets(
        'SliverPadding wrapping us — paint position is offset by the padding',
        (tester) async {
          await _pumpScrollView(
            tester,
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 24, 16, 0),
                sliver: MzSliver(
                  delegate: keyedItems([
                    for (var i = 0; i < 3; i++)
                      TestRow.item(
                        id: 'i$i',
                        extent: 40,
                        builder: (_) => TestFixedItem(label: 'i$i'),
                      ),
                  ]),
                ),
              ),
            ],
          );
          final i0Rect = tester.getRect(find.byKey(const ValueKey('i0')));
          // Top inset 24, left inset 16.
          expect(i0Rect.top, closeTo(24, 0.5));
          expect(i0Rect.left, closeTo(16, 0.5));
          // Width is viewport - 16 - 16.
          expect(i0Rect.width, closeTo(viewportWidth - 32, 0.5));
        },
      );

      testWidgets(
        'SliverFillRemaining after us takes the leftover viewport space',
        (tester) async {
          await _pumpScrollView(
            tester,
            slivers: [
              MzSliver(
                delegate: keyedItems([
                  for (var i = 0; i < 3; i++)
                    TestRow.item(
                      id: 'i$i',
                      extent: 80,
                      builder: (_) => TestFixedItem(label: 'i$i'),
                    ),
                ]),
              ),
              const SliverFillRemaining(
                hasScrollBody: false,
                child: ColoredBox(
                  key: ValueKey('fill'),
                  color: Color(0x33ff0000),
                ),
              ),
            ],
          );
          // Our items take 240; SliverFillRemaining fills the remainder.
          final fillRect = tester.getRect(find.byKey(const ValueKey('fill')));
          expect(fillRect.top, closeTo(240, 0.5));
          expect(fillRect.height, closeTo(viewportHeight - 240, 0.5));
        },
      );

      testWidgets(
        'alongside a stock SliverList — both render independently and scroll '
        'together',
        (tester) async {
          final controller = ScrollController();
          addTearDown(controller.dispose);
          await _pumpScrollView(
            tester,
            controller: controller,
            slivers: [
              MzSliver(
                delegate: keyedItems([
                  for (var i = 0; i < 4; i++)
                    TestRow.item(
                      id: 'mz$i',
                      extent: 50,
                      builder: (_) => TestFixedItem(label: 'mz$i'),
                    ),
                ]),
              ),
              SliverList(
                delegate: SliverChildBuilderDelegate(
                  (_, i) => SizedBox(
                    key: ValueKey('std$i'),
                    height: 50,
                    child: Text('std$i'),
                  ),
                  childCount: 4,
                ),
              ),
            ],
          );
          expect(find.text('mz0'), findsOneWidget);
          expect(find.text('std0'), findsOneWidget);
          // Our 4 × 50 = 200; standard's first item should start at y=200.
          final std0 = tester.getTopLeft(find.byKey(const ValueKey('std0')));
          expect(std0.dy, closeTo(200, 0.5));
          controller.jumpTo(150);
          await tester.pump();
          expect(find.text('std0'), findsOneWidget);
        },
      );

      testWidgets(
        'inside a SliverMainAxisGroup — pinning, paint, hit-test all compose',
        (tester) async {
          await _pumpScrollView(
            tester,
            slivers: [
              SliverMainAxisGroup(
                slivers: [
                  const SliverToBoxAdapter(
                    child: SizedBox(
                      key: ValueKey('top-spacer'),
                      height: 60,
                      child: Center(child: Text('TOPLABEL')),
                    ),
                  ),
                  MzSliver(
                    delegate: keyedItems([
                      TestRow.header(
                        id: 'h0',
                        builder: (_) => const TestHeader(label: 'S0'),
                      ),
                      for (var i = 0; i < 5; i++)
                        TestRow.item(
                          id: 'i$i',
                          extent: 40,
                          builder: (_) => TestFixedItem(label: 'i$i'),
                        ),
                    ]),
                  ),
                ],
              ),
            ],
          );
          // top-spacer at y=0, our header at y=60.
          expect(
            tester.getTopLeft(find.byKey(const ValueKey('top-spacer'))).dy,
            closeTo(0, 0.5),
          );
          expect(
            tester.getTopLeft(find.byKey(const ValueKey('h0'))).dy,
            closeTo(60, 0.5),
          );
          // Hit-test through the group — tapping our item should resolve
          // to OUR widget.
          await tester.tap(find.byKey(const ValueKey('i0')));
          await tester.pump();
          expect(find.text('i0'), findsOneWidget);
        },
      );

      testWidgets(
        'ensureVisible scrolls an off-screen item into view despite a sliver '
        'above pushing content down',
        (tester) async {
          final controller = ScrollController();
          addTearDown(controller.dispose);
          await _pumpScrollView(
            tester,
            controller: controller,
            slivers: [
              const SliverToBoxAdapter(
                child: SizedBox(
                  height: 100,
                  child: Center(child: Text('SPACER')),
                ),
              ),
              MzSliver(
                delegate: keyedItems([
                  for (var i = 0; i < 30; i++)
                    TestRow.item(
                      id: 'i$i',
                      extent: 50,
                      builder: (_) => TestFixedItem(label: 'i$i'),
                    ),
                ]),
              ),
            ],
          );
          // Pick a scroll offset that brings i20 fully on-screen but
          // within the scrollable's maxScrollExtent (content = 100 + 30*50
          // = 1600, viewport = 600 → max = 1000). At offset 900 the
          // spacer is fully scrolled past and i20 sits at viewport y =
          // (100 + 20*50) - 900 = 200, well inside the viewport.
          controller.jumpTo(900);
          await tester.pumpAndSettle();
          expect(find.byKey(const ValueKey('i20')), findsOneWidget);
          final i20 = tester.getTopLeft(find.byKey(const ValueKey('i20')));
          expect(i20.dy, greaterThanOrEqualTo(0));
          expect(i20.dy, lessThan(viewportHeight));
        },
      );

      testWidgets(
        'a child widget with a GlobalKey preserves its State across rebuilds',
        (tester) async {
          // Within a single item, a GlobalKey-bearing child should keep
          // its State across parent rebuilds. (Reparenting ACROSS items
          // is supported by Flutter's GlobalKey reconciliation but is
          // fragile under wrapper architectures and isn't a documented
          // use case; we only guarantee preservation when the keyed
          // child stays under the same item subtree.)
          final globalKey = GlobalKey();
          var initCount = 0;
          late StateSetter setStateOuter;
          var revision = 0;
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: StatefulBuilder(
                  builder: (ctx, setState) {
                    setStateOuter = setState;
                    return SizedBox(
                      width: viewportWidth,
                      height: viewportHeight,
                      child: MzPinnedSectionListView(
                        items: [
                          TestRow.item(
                            id: 'r$revision',
                            extent: 40,
                            builder: (_) => CountInitsCell(
                              key: globalKey,
                              onInit: () => initCount++,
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
          await tester.pump();
          expect(initCount, 1);
          setStateOuter(() => revision++);
          await tester.pump();
          expect(
            initCount,
            1,
            reason: 'GlobalKey child should keep its State across rebuilds',
          );
        },
      );

      testWidgets(
        'each MzSliver in a multi-sliver scroll view keeps its own pinned '
        'header within its own bounds',
        (tester) async {
          await _pumpScrollView(
            tester,
            slivers: [
              for (var s = 0; s < 2; s++)
                MzSliver(
                  delegate: keyedItems([
                    TestRow.header(
                      id: 'h-$s',
                      builder: (_) => TestHeader(label: 'H$s'),
                    ),
                    for (var i = 0; i < 8; i++)
                      TestRow.item(
                        id: 'i$s-$i',
                        extent: 40,
                        builder: (_) => TestFixedItem(label: 'i$s-$i'),
                      ),
                  ]),
                ),
            ],
          );
          expect(find.text('H0'), findsOneWidget);
          expect(find.text('H1'), findsOneWidget);
          // H0 at y=0; H1 at y = 40 (header) + 8*40 (items) = 360.
          // Locate by item id (renderer wraps each item's child in
          // `Builder(key: ValueKey(id))`) so we read the wrapper's
          // top-left, not the centered Text inside the header.
          expect(
            tester.getTopLeft(find.byKey(const ValueKey('h-0'))).dy,
            closeTo(0, 0.5),
          );
          expect(
            tester.getTopLeft(find.byKey(const ValueKey('h-1'))).dy,
            closeTo(360, 0.5),
          );
        },
      );

      testWidgets(
        'reverse + pinned footer + preceding sibling — footer pins to our '
        'own trailing edge (top of our allotment in reverse), not viewport '
        'top — guards against the self-clip swallowing it when '
        'paintExtent < viewportExtent',
        (tester) async {
          // Reproduces the original bug: with `reverse: true` and a sibling
          // sliver in the same CustomScrollView, MzSliver's paintExtent
          // is < viewportExtent. The trailing-pin math used to anchor at
          // `viewportExtent - footerHeight`, which paints the footer at
          // (paintExtent - viewportExtent) in sliver-local coords —
          // negative, so the self-clip rect `[overlap, paintExtent]`
          // clipped the footer entirely (or to a thin strip).
          final controller = ScrollController();
          addTearDown(controller.dispose);
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: SizedBox(
                  width: viewportWidth,
                  height: viewportHeight,
                  child: CustomScrollView(
                    reverse: true,
                    controller: controller,
                    slivers: [
                      // Leading sibling: a tall sliver that contributes a
                      // large `precedingScrollExtent`. With reverse:true and
                      // scrollOffset not past it, our `remainingPaintExtent`
                      // (and therefore our `paintExtent`) is < viewportExtent
                      // — the precondition for the bug. The pre-fix
                      // trailing-pin formula `viewportExtent - footerHeight`
                      // anchored above our own paint window and the
                      // self-clip then hid the footer.
                      SliverList(
                        delegate: SliverChildBuilderDelegate(
                          (_, i) =>
                              SizedBox(height: 40, child: Text('leading-$i')),
                          childCount: 20,
                        ),
                      ),
                      MzSliver(
                        delegate: keyedItems([
                          TestRow.header(
                            id: 'h0',
                            builder: (_) => const TestHeader(label: 'H0'),
                          ),
                          // Enough items that the footer's natural position
                          // is well past the viewport bottom — without that
                          // it's not in the active trailing chain and the
                          // pin math doesn't fire.
                          for (var i = 0; i < 50; i++)
                            TestRow.item(
                              id: 'i$i',
                              extent: 40,
                              builder: (_) => TestFixedItem(label: 'i$i'),
                            ),
                          TestRow.footer(
                            id: 'f0',
                            builder: (_) => const TestHeader(label: 'F0'),
                          ),
                        ]),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
          // Scroll mid-content so MzSliver's section runs across the
          // viewport AND we're still inside the leading sibling's scroll
          // range — that's what keeps our `remainingPaintExtent` below
          // `viewportExtent` and exposes the bug.
          controller.jumpTo(400);
          await tester.pump();

          // Resolve the footer's wrapper rect (item id 'f0'). Reading the
          // wrapper gives us where the item was laid out, even if the
          // self-clip later masked it.
          final footerRect = tester.getRect(find.byKey(const ValueKey('f0')));
          // The footer must land entirely INSIDE the viewport. Before the
          // fix, the trailing-pin formula used `viewportExtent`, so the
          // footer was laid out at y = -100 (above the viewport — the
          // self-clip then hid all of it). With the fix it lands at the
          // top of MzSliver's allotment (y = 0 in reverse mode here).
          expect(
            footerRect.top,
            greaterThanOrEqualTo(-0.5),
            reason:
                'pinned footer top must not be above the viewport — '
                'pre-fix this was negative because the formula used '
                'viewportExtent instead of our own paintExtent',
          );
          expect(
            footerRect.bottom,
            lessThanOrEqualTo(viewportHeight - 100 + 0.5),
            reason:
                'pinned footer sits above the leading sibling, not on '
                'top of it',
          );
        },
      );

      testWidgets(
        'reverse + pinned SliverAppBar above us — pinned footer survives '
        'the self-clip even when `constraints.overlap` > 0 (the clip rect '
        'has to flip side with axisDirection — forward-axis clip would '
        'mask the footer paint position in reverse)',
        (tester) async {
          // In axis.up the pinned SliverAppBar paints at the BOTTOM of the
          // viewport, so its overlap covers our LEADING edge (also bottom).
          // The pre-fix self-clip rect — `[overlap, paintExtent]` on the
          // local y axis — was designed for axis.down where leading = top.
          // In reverse mode it ended up clipping the *trailing* edge, where
          // pinned footers actually paint. The fix derives the clip side
          // from `axisDirection` so the leading overlap is excluded from
          // whichever physical edge actually carries the preceding pin.
          final controller = ScrollController();
          addTearDown(controller.dispose);
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: SizedBox(
                  width: viewportWidth,
                  height: viewportHeight,
                  child: CustomScrollView(
                    reverse: true,
                    controller: controller,
                    slivers: [
                      const SliverAppBar(
                        pinned: true,
                        toolbarHeight: 80,
                        title: Text('app-bar'),
                      ),
                      MzSliver(
                        delegate: keyedItems([
                          TestRow.header(
                            id: 'h0',
                            builder: (_) => const TestHeader(label: 'H0'),
                          ),
                          for (var i = 0; i < 40; i++)
                            TestRow.item(
                              id: 'i$i',
                              extent: 40,
                              builder: (_) => TestFixedItem(label: 'i$i'),
                            ),
                          TestRow.footer(
                            id: 'f0',
                            builder: (_) => const TestHeader(label: 'F0'),
                          ),
                        ]),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
          controller.jumpTo(400);
          await tester.pump();
          final footerRect = tester.getRect(find.byKey(const ValueKey('f0')));
          // With the clip fix the entire 40px footer is painted within the
          // clip window. Before the fix, the axis.up overlap=80 trimmed
          // the *top* of the local clip rect even though the pinned
          // SliverAppBar lived at the bottom — and the footer (which
          // paints at local y ≈ 0 in axis.up) was clipped off.
          expect(
            footerRect.height,
            closeTo(40, 0.5),
            reason: 'pinned footer fully laid out (matches declared 40)',
          );
          expect(
            footerRect.top,
            greaterThanOrEqualTo(-0.5),
            reason: 'pinned footer top must be inside the viewport',
          );
        },
      );
    });

    group('MzGridLayout bootstrap', () {
      // Regression: the first-frame bootstrap measurement
      // (`RenderMzSliver._bootstrapMeasureFirstItem`) used to probe the
      // first non-declared item with main-axis-unbounded constraints to
      // seed the height cache. That probe is unnecessary under
      // `MzGridLayout` — non-pinned cells get their main-axis extent
      // from the grid delegate, not the height cache. Worse, it broke
      // any widget that requires a bounded main axis (e.g. `Column`
      // with `Expanded`). The fix skips non-pinned items in the
      // bootstrap when the layout reports `itemsHaveRigidMainExtent`.
      testWidgets(
        'item with Column+Expanded does not crash under MzGridLayout',
        (tester) async {
          await _pumpScrollView(
            tester,
            slivers: [
              MzSliver(
                delegate: keyedItems([
                  for (var i = 0; i < 4; i++)
                    TestRow.item(
                      id: 'g-$i',
                      builder: (_) => Column(
                        key: ValueKey('cell-$i'),
                        children: const [
                          Expanded(child: ColoredBox(color: Color(0xFF1976D2))),
                        ],
                      ),
                    ),
                ]),
                layout: const MzGridLayout(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    mainAxisExtent: 120,
                  ),
                ),
              ),
            ],
          );
          expect(tester.takeException(), isNull);
          // Sanity: cells laid out with the grid-declared main extent.
          final cell0 = tester.getRect(find.byKey(const ValueKey('cell-0')));
          expect(cell0.height, closeTo(120, 0.5));
        },
      );
    });

    // Combination seeds 1085, 1228, 1311: a grid flipped live from left to
    // right to right to left kept its left-to-right tiles; one opened right
    // to left was right. The cross-axis direction alone changes the tiles'
    // cross offsets.
    testWidgets('[H2] a live direction flip mirrors the grid tiles', (
      tester,
    ) async {
      // The same data and layout each time (the default padding is not
      // directional): only the viewport's cross-axis direction changes.
      final data = testIndexed(
        itemCount: 20,
        idAt: (i) => 'i$i',
        itemBuilder: (_, i) => Text('i$i'),
      );
      Widget app(TextDirection direction) => Directionality(
        textDirection: direction,
        child: Center(
          child: SizedBox(
            width: 400,
            height: 300,
            child: CustomScrollView(
              slivers: [
                MzSliver(
                  delegate: data,
                  layout: const MzGridLayout(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 4,
                      mainAxisExtent: 50,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      Future<Offset> fresh(TextDirection direction) async {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(app(direction));
        return tester.getTopLeft(find.text('i0'));
      }

      final ltr = await fresh(TextDirection.ltr);
      final rtl = await fresh(TextDirection.rtl);
      expect(ltr, isNot(rtl));
      await tester.pumpWidget(app(TextDirection.ltr));
      expect(tester.getTopLeft(find.text('i0')), ltr);
      await tester.pumpWidget(app(TextDirection.rtl));
      expect(tester.getTopLeft(find.text('i0')), rtl);
    });

    // MzSliver.builder takes the delegate's section builders: a grouped 1M-row
    // list reads the kinds of the rows it shows and their section starts, on
    // the first frame and on a dataVersion bump, not every row.
    testWidgets('MzSliver.builder with itemSectionBuilder reads the rows it '
        'shows', (tester) async {
      var kindCalls = 0;
      var version = 0;
      Widget build() => MaterialApp(
        home: CustomScrollView(
          slivers: [
            MzSliver.builder(
              itemCount: 1000000,
              itemKindBuilder: (i) {
                kindCalls++;
                return i % 50 == 0
                    ? const MzSliverItemKind.header(level: 0)
                    : MzSliverItemKind.item;
              },
              itemSectionBuilder: (i) => i % 50 == 0 ? -1 : i - i % 50,
              itemExtent: 40,
              dataVersion: version,
              itemBuilder: (_, i) => Text('$i'),
            ),
          ],
        ),
      );
      await tester.pumpWidget(build());
      expect(kindCalls, lessThan(1000));
      kindCalls = 0;
      version++;
      await tester.pumpWidget(build());
      expect(kindCalls, lessThan(1000));
      expect(find.text('1'), findsOneWidget);
    });

    // A new itemExtentBuilder that declares another extent for the rows on
    // screen (a density switch, same count, no dataVersion) is read again, as
    // SliverVariedExtentList lays out for a new builder.
    testWidgets('MzSliver.builder follows a new itemExtentBuilder', (
      tester,
    ) async {
      var extent = 40.0;
      late StateSetter setState;
      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, set) {
              setState = set;
              final e = extent;
              return CustomScrollView(
                slivers: [
                  MzSliver.builder(
                    itemCount: 50,
                    itemExtentBuilder: (i) => e,
                    itemBuilder: (_, i) => Text('$i'),
                  ),
                ],
              );
            },
          ),
        ),
      );
      expect(tester.getTopLeft(find.text('3')).dy, 120);
      setState(() => extent = 60);
      await tester.pump();
      expect(tester.getTopLeft(find.text('3')).dy, 180);
      expect(tester.takeException(), isNull);
    });
  });

  group('sliver state', () {
    group('MzSliverState', () {
      testWidgets('revealIndex through a given controller', (tester) async {
        final list = GlobalKey<MzSliverState>();
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          _app(
            MzSliver(key: list, delegate: testRows(_rows(500))),
            controller: controller,
          ),
        );
        var landed = false;
        unawaited(
          list.currentState!
              .revealIndex(200, alignment: 0)
              .then((_) => landed = true),
        );
        await tester.pump();
        // The future completes once the item is placed, in the frame that
        // placed it.
        expect(controller.offset, 200 * 40.0);
        expect(find.text('row 200'), findsOneWidget);
        expect(landed, isTrue);

        // An index that is no item completes at once and scrolls nothing.
        for (final index in [500, -1]) {
          var done = false;
          unawaited(
            list.currentState!.revealIndex(index).then((_) => done = true),
          );
          await Future<void>.value();
          expect(done, isTrue, reason: '$index');
        }
        await tester.pump();
        expect(controller.offset, 200 * 40.0);
      });

      testWidgets('of and maybeOf find the list from inside an item', (
        tester,
      ) async {
        final list = GlobalKey<MzSliverState>();
        late BuildContext inside;
        final items = [
          TestRow.item(
            id: 'probe',
            extent: 40,
            builder: (context) {
              inside = context;
              return const SizedBox(height: 40);
            },
          ),
          ..._rows(10),
        ];
        await tester.pumpWidget(
          _app(MzSliver(key: list, delegate: testRows(items))),
        );
        final state = tester.state<MzSliverState>(find.byType(MzSliver));
        expect(MzSliver.maybeOf(inside), same(state));
        expect(MzSliver.of(inside), same(state));
        // The given controller forwards to the list the items find.
        expect(list.currentState?.mounted ?? false, isTrue);
        expect(list.currentState!.visibleRange(), state.visibleRange());

        final outside = tester.element(find.byType(Scaffold));
        expect(MzSliver.maybeOf(outside), isNull);
        expect(() => MzSliver.of(outside), throwsFlutterError);
      });

      testWidgets('an animated reveal completes when the animation ends', (
        tester,
      ) async {
        final list = GlobalKey<MzSliverState>();
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          _app(
            MzSliver(key: list, delegate: testRows(_rows(500))),
            controller: controller,
          ),
        );
        var landed = false;
        unawaited(
          list.currentState!
              .revealIndex(
                100,
                alignment: 0,
                duration: const Duration(milliseconds: 300),
              )
              .then((_) => landed = true),
        );
        await tester.pump();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));
        expect(landed, isFalse);
        expect(controller.offset, lessThan(100 * 40.0));
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pump();
        expect(landed, isTrue);
        expect(controller.offset, 100 * 40.0);
      });

      testWidgets('a newer reveal ends the one it replaces', (tester) async {
        final list = GlobalKey<MzSliverState>();
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          _app(
            MzSliver(key: list, delegate: testRows(_rows(500))),
            controller: controller,
          ),
        );
        var first = false;
        var second = false;
        unawaited(
          list.currentState!
              .revealIndex(300, duration: const Duration(seconds: 1))
              .then((_) => first = true),
        );
        await tester.pump();
        unawaited(
          list.currentState!
              .revealIndex(10, alignment: 0)
              .then((_) => second = true),
        );
        await Future<void>.value();
        expect(first, isTrue);
        await tester.pumpAndSettle();
        expect(second, isTrue);
      });

      testWidgets('a reveal over estimated rows completes where it lands', (
        tester,
      ) async {
        final list = GlobalKey<MzSliverState>();
        final controller = ScrollController();
        addTearDown(controller.dispose);
        // Rows measure 80, the list estimates without them: the first move
        // targets estimates and the layouts correct it.
        await tester.pumpWidget(
          _app(
            MzSliver(
              key: list,
              delegate: testIndexed(
                itemCount: 500,
                idAt: (i) => 'r$i',
                itemBuilder: (_, i) => SizedBox(height: 80, child: Text('r$i')),
              ),
            ),
            controller: controller,
          ),
        );
        double? landedAt;
        unawaited(
          list.currentState!
              .revealIndex(200, alignment: 0)
              .then((_) => landedAt = controller.offset),
        );
        await tester.pump();
        // Completed in the frame that placed the row, at its final offset.
        expect(landedAt, isNotNull);
        await tester.pumpAndSettle();
        expect(controller.offset, landedAt);
        expect(tester.getTopLeft(find.text('r200')).dy, 0);
      });

      testWidgets('ensureVisible forwards alignment', (tester) async {
        final list = GlobalKey<MzSliverState>();
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          _app(
            MzSliver(key: list, delegate: testRows(_rows(100))),
            controller: controller,
          ),
        );
        // Row 5 is on screen; alignment 0 still moves it to the top.
        final row = tester.element(find.text('row 5'));
        unawaited(MzSliver.of(row).ensureVisible(row, alignment: 0));
        await tester.pumpAndSettle();
        expect(controller.offset, 5 * 40.0);

        // The state's ensureVisible only reveals its own items.
        final outside = tester.element(find.byType(Scaffold));
        await list.currentState!.ensureVisible(outside);
        await tester.pump();
        expect(controller.offset, 5 * 40.0);
        final row8 = tester.element(find.text('row 8'));
        unawaited(list.currentState!.ensureVisible(row8, alignment: 0));
        await tester.pumpAndSettle();
        expect(controller.offset, 8 * 40.0);
      });

      testWidgets('of reaches the list itself, the state its key holds', (
        tester,
      ) async {
        late BuildContext inside;
        final items = [
          TestRow.item(
            id: 'probe',
            extent: 40,
            builder: (context) {
              inside = context;
              return const SizedBox(height: 40);
            },
          ),
          ..._rows(500),
        ];
        final given = GlobalKey<MzSliverState>();
        await tester.pumpWidget(
          _app(MzSliver(key: given, delegate: testRows(items))),
        );
        final own = MzSliver.of(inside);
        expect(own, same(tester.state<MzSliverState>(find.byType(MzSliver))));
        expect(own, same(given.currentState));
        expect(own.mounted, isTrue);
        expect(own.reorderConfig, isNull);
        expect(own.visibleRange(), isNotNull);

        // Without the list, the key holds no state.
        await tester.pumpWidget(_app(const SliverToBoxAdapter()));
        expect(given.currentState, isNull);
      });
    });

    group('MzSliver', () {
      test('asserts on invalid arguments', () {
        final data = testRows(_rows(1));
        expect(
          () => MzSliver(
            delegate: data,
            pacing: MzMountPacing(chunkedMountBudget: 0),
          ),
          throwsAssertionError,
        );
        expect(
          () => MzSliver(
            delegate: data,
            // ignore: prefer_const_constructors
            pacing: MzMountPacing(mountTimeBudget: Duration.zero),
          ),
          throwsAssertionError,
        );
        expect(
          () => MzSliver(delegate: data, semanticIndexOffset: -1),
          throwsAssertionError,
        );
        expect(() => MzListLayout(spacing: -1), throwsAssertionError);
        expect(
          () => MzSliver(
            delegate: testRows(_rows(1)),
            pacing: MzMountPacing(chunkedMountBudget: 0),
          ),
          throwsAssertionError,
        );
      });

      test('debugFillProperties lists the configuration', () {
        final list = MzSliver(
          delegate: testRows(_rows(1)),
          pacing: const MzMountPacing(chunkedMountBudget: 4),
          scrollAnchoring: true,
          addRepaintBoundaries: false,
          sectionDecoration: MzSectionDecoration.builder((_) => null),
        );
        final description = list.toStringDeep();
        expect(description, contains('chunkedMountBudget: 4'));
        expect(description, contains('scroll anchoring'));
        expect(description, contains('no repaint boundaries'));
        expect(
          description,
          contains('sectionDecoration: MzSectionDecoration.builder'),
        );
        expect(description, isNot(contains('mountTimeBudget')));
      });

      testWidgets('keeps one focus traversal policy across rebuilds', (
        tester,
      ) async {
        final data = testRows(_rows(10));
        FocusTraversalPolicy policy() => tester
            .widget<FocusTraversalGroup>(
              find
                  .descendant(
                    of: find.byType(MzSliver),
                    matching: find.byType(FocusTraversalGroup),
                  )
                  .first,
            )
            .policy;
        await tester.pumpWidget(_app(MzSliver(delegate: data)));
        final first = policy();
        await tester.pumpWidget(_app(MzSliver(delegate: data)));
        expect(policy(), same(first));
      });

      testWidgets('arrow keys with no directional action are not consumed', (
        tester,
      ) async {
        var reachedAbove = false;
        await tester.pumpWidget(
          MaterialApp(
            home: Focus(
              onKeyEvent: (_, event) {
                if (event is KeyDownEvent &&
                    event.logicalKey == LogicalKeyboardKey.arrowDown) {
                  reachedAbove = true;
                }
                return KeyEventResult.ignored;
              },
              child: Actions(
                actions: <Type, Action<Intent>>{
                  DirectionalFocusIntent: _DisabledDirectionalFocusAction(),
                },
                child: CustomScrollView(
                  slivers: [
                    MzSliver(
                      delegate: testRows([
                        TestRow.item(
                          id: 'a',
                          extent: 40,
                          builder: (_) => const Focus(
                            autofocus: true,
                            child: SizedBox(height: 40),
                          ),
                        ),
                      ]),
                      focus: const MzSliverFocus(arrowKeyTraversal: true),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        expect(reachedAbove, isTrue);
      });
    });
  });

  group('unpinned footer', () {
    testWidgets('a footer that does not pin scrolls with its rows', (
      tester,
    ) async {
      await tester.pumpWidget(
        _fuHost([_group('a', rows: 30, pinFooter: true)]),
      );
      // A pinned footer sits at the viewport's bottom edge.
      expect(tester.getTopLeft(find.text('a-foot')).dy, 580);
      await tester.pumpWidget(_fuHost([_group('b', rows: 30)]));
      // One that does not pin is laid out after its rows, far below.
      expect(find.text('b-foot'), findsNothing);
      final index = tester
          .renderObject<RenderMzSliver>(find.byType(MzSliver))
          .index;
      expect(index.isLooseFooter(31), isTrue);
      expect(index.pinnedIndicesSorted, [0], reason: 'only the header pins');
    });

    testWidgets('it is its group footer for the decoration', (tester) async {
      await tester.pumpWidget(
        _fuHost(
          [_group('a'), _group('b')],
          decoration: const MzSectionDecoration(
            decoration: BoxDecoration(color: _fuBlue),
            includeFooter: false,
          ),
        ),
      );
      // Group a: header 0-30, row 30-70, footer 70-90 left out.
      expect(
        tester.renderObject(find.byType(MzSliver)),
        paints..rect(rect: const Rect.fromLTRB(0, 0, 800, 70), color: _fuBlue),
      );
    });

    testWidgets('it takes the space before a footer', (tester) async {
      await tester.pumpWidget(
        _fuHost([
          _group('a'),
          _group('b'),
        ], spacing: const MzSectionSpacing(beforeFooter: 8)),
      );
      // Row a0 ends at 70; the footer starts 8 px below.
      expect(tester.getTopLeft(find.text('a-foot')).dy, 78);
    });

    testWidgets('it closes a group whose header does not pin', (tester) async {
      await tester.pumpWidget(
        _fuHost(
          [_group('a', pinHeader: false), _box('after', 40)],
          decoration: const MzSectionDecoration(
            decoration: BoxDecoration(color: _fuBlue),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      // The decoration covers header, row and footer (0-90), not the row
      // after the group.
      expect(
        tester.renderObject(find.byType(MzSliver)),
        paints..rect(rect: const Rect.fromLTRB(0, 0, 800, 90), color: _fuBlue),
      );
      expect(tester.getTopLeft(find.text('after')).dy, 90);
    });

    test('a pinned footer still needs a pinned header', () {
      expect(
        () => MzSliverIndex.compileDelegate(
          MzSliverChildListDelegate([
            _group('a', pinHeader: false, pinFooter: true),
          ]),
        ),
        throwsA(isA<FlutterError>()),
      );
    });
  });

  group('scroll jump', () {
    testWidgets('a jump while dragging builds visible placeholders only', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      final live = <int>{};
      await tester.pumpWidget(_sjHost(controller, live));
      final drag = _startDrag(controller);
      _dragBy(drag, 200000);
      await tester.pump();
      final offset = controller.offset;
      expect(offset, 200000);
      // Nothing real mounted for the new window, and no cache-area items.
      expect(live.where((i) => i * _extent >= offset - 400), isEmpty);
      for (final i in _visible(offset)) {
        expect(find.text('p$i'), findsOneWidget, reason: 'p$i');
      }
      expect(find.text('p${_visible(offset).last + 2}'), findsNothing);
      drag.end(DragEndDetails(primaryVelocity: 0));
    });

    testWidgets('placeholders wait while the drag keeps jumping', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      final live = <int>{};
      await tester.pumpWidget(_sjHost(controller, live));
      final drag = _startDrag(controller);
      for (var k = 1; k <= 6; k++) {
        _dragBy(drag, 20000);
        await tester.pump(const Duration(milliseconds: 16));
        expect(
          live.where((i) => i * _extent >= controller.offset - 400),
          isEmpty,
          reason: 'jump $k',
        );
      }
      drag.end(DragEndDetails(primaryVelocity: 0));
    });

    for (final budget in [null, 4]) {
      testWidgets('after the drag stops every visible and cache item becomes '
          'real (chunkedMountBudget: $budget)', (tester) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        final live = <int>{};
        await tester.pumpWidget(
          _sjHost(controller, live, chunkedMountBudget: budget),
        );
        final drag = _startDrag(controller);
        _dragBy(drag, 120000);
        await tester.pump(const Duration(milliseconds: 16));
        _dragBy(drag, 40000);
        await tester.pump(const Duration(milliseconds: 16));
        drag.end(DragEndDetails(primaryVelocity: 0));
        for (var f = 0; f < 60; f++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        final offset = controller.offset;
        for (final i in _visible(offset)) {
          expect(find.text('r$i'), findsOneWidget, reason: 'r$i');
        }
        // The cache area (200 px below) filled in too.
        final below = _visible(offset).last + 4;
        expect(live, contains(below));
        expect(find.textContaining(RegExp(r'^p\d')), findsNothing);
        // Nothing from the drag path stays mounted.
        expect(live.every((i) => (i * _extent - offset).abs() < 1000), isTrue);
        expect(tester.takeException(), isNull);
      });
    }

    // As RenderSliverList builds its cache extent in every layout: a list
    // with no pacing and no reuse (the defaults) has no next-frame work, so
    // the scroll's end lays it out again, in the frame the drag ends.
    testWidgets('without pacing the cache area fills as the drag ends', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      final live = <int>{};
      await tester.pumpWidget(_sjHost(controller, live, paced: false));
      final drag = _startDrag(controller);
      _dragBy(drag, 200000);
      await tester.pump(const Duration(milliseconds: 16));
      final below = _visible(controller.offset).last + 4;
      expect(live, isNot(contains(below)));
      drag.end(DragEndDetails(primaryVelocity: 0));
      await tester.pump(const Duration(milliseconds: 16));
      for (final i in _visible(controller.offset)) {
        expect(find.text('r$i'), findsOneWidget, reason: 'r$i');
      }
      // The cache area (200 px below and above) is built.
      expect(live, containsAll([below, _visible(controller.offset).first - 4]));
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('real rows left by a jump unmount over the next frames', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      final live = <int>{};
      await tester.pumpWidget(_sjHost(controller, live));
      final window = {...live};
      expect(window.length, greaterThan(10));
      final drag = _startDrag(controller);
      _dragBy(drag, 200000);
      await tester.pump(const Duration(milliseconds: 16));
      // Not all at once on the drag's first frame...
      expect(live.intersection(window).length, greaterThan(4));
      for (var f = 0; f < 20; f++) {
        _dragBy(drag, 1000);
        await tester.pump(const Duration(milliseconds: 16));
      }
      // ...but all of them soon, while the drag goes on.
      expect(live.intersection(window), isEmpty);
      drag.end(DragEndDetails(primaryVelocity: 0));
    });

    testWidgets('a programmatic jump builds real rows at once', (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      final live = <int>{};
      await tester.pumpWidget(_sjHost(controller, live));
      controller.jumpTo(200000);
      await tester.pump();
      for (final i in _visible(200000)) {
        expect(find.text('r$i'), findsOneWidget, reason: 'r$i');
      }
    });

    testWidgets('a programmatic jump right after a drag builds real rows', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      final live = <int>{};
      await tester.pumpWidget(_sjHost(controller, live));
      final drag = _startDrag(controller);
      _dragBy(drag, 120000);
      await tester.pump(const Duration(milliseconds: 16));
      drag.end(DragEndDetails(primaryVelocity: 0));
      // Still settling: the dragged-to window waits for promotion, but a
      // jump elsewhere is not deferred beyond the list's own mount budget.
      controller.jumpTo(0);
      await tester.pump();
      for (final i in _visible(0)) {
        expect(find.text('r$i'), findsOneWidget, reason: 'r$i');
      }
    });

    testWidgets('revealIndex far away shows the real row at once', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      final live = <int>{};
      final key = GlobalKey<MzSliverState>();
      await tester.pumpWidget(
        MaterialApp(
          home: CustomScrollView(
            controller: controller,
            slivers: [
              MzSliver(
                key: key,
                delegate: testIndexed(
                  itemCount: 10000,
                  idAt: (i) => 'r$i',
                  extentAt: (_) => _extent,
                  itemBuilder: (_, i) => _Row(i, live),
                ),
              ),
            ],
          ),
        ),
      );
      unawaited(key.currentState!.revealIndex(7000));
      await tester.pump();
      expect(find.text('r7000'), findsOneWidget);
    });

    testWidgets('without a placeholder builder jump frames stay blank', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      final live = <int>{};
      await tester.pumpWidget(_sjHost(controller, live, placeholders: false));
      final drag = _startDrag(controller);
      _dragBy(drag, 200000);
      await tester.pump();
      expect(find.textContaining(RegExp(r'^[rp]\d')), findsNothing);
      drag.end(DragEndDetails(primaryVelocity: 0));
      for (var f = 0; f < 60; f++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      for (final i in _visible(controller.offset)) {
        expect(find.text('r$i'), findsOneWidget, reason: 'r$i');
      }
    });

    group('skeleton', () {
      const skeleton = MzSliverSkeleton(color: Color(0xff123456), lines: 1);
      final bar = paints..rrect(color: const Color(0xff123456));

      testWidgets('paints bars in rows a jump left unbuilt, then none', (
        tester,
      ) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        final live = <int>{};
        await tester.pumpWidget(
          _sjHost(controller, live, placeholders: false, skeleton: skeleton),
        );
        final sliver = tester.renderObject(find.byType(MzSliver));
        expect(sliver, isNot(bar));
        final drag = _startDrag(controller);
        _dragBy(drag, 20000);
        await tester.pump();
        // Visible items are blank stand-ins: the sliver paints bars there.
        expect(find.text('r500'), findsNothing);
        expect(sliver, bar);
        drag.end(DragEndDetails(primaryVelocity: 0));
        await tester.pumpAndSettle();
        expect(find.text('r500'), findsOneWidget);
        expect(sliver, isNot(bar));
      });

      testWidgets('a placeholder builder replaces the skeleton', (
        tester,
      ) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(_sjHost(controller, {}, skeleton: skeleton));
        final drag = _startDrag(controller);
        _dragBy(drag, 20000);
        await tester.pump();
        expect(find.text('p500'), findsOneWidget);
        expect(tester.renderObject(find.byType(MzSliver)), isNot(bar));
        drag.end(DragEndDetails(primaryVelocity: 0));
        await tester.pumpAndSettle();
      });
    });

    testWidgets('rows dropped by repeated thumb-drag jumps do not pile up', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      final live = <int>{};
      await tester.pumpWidget(_sjHost(controller, live));
      final drag = _startDrag(controller);
      var most = 0;
      for (var k = 0; k < 120; k++) {
        // A jump every other frame, as a fast thumb drag across a long list.
        _dragBy(drag, k.isEven ? 8000 : -4000);
        for (var f = 0; f < 2; f++) {
          await tester.pump(const Duration(milliseconds: 16));
          if (live.length > most) most = live.length;
        }
      }
      drag.end(DragEndDetails(primaryVelocity: 0));
      // A window is ~10 visible + ~10 cache rows; parked rows drain at a
      // sixteenth of the backlog per frame (peak ~114) instead of a fixed
      // four (peak ~660).
      expect(most, lessThan(200));
      await tester.pumpAndSettle();
      expect(live.length, lessThan(30));
    });
  });

  group('section items', () {
    group('index', () {
      // T pins; g1 (with nested g1x) and g2 are non-pinning sections in it.
      final items = <_Item>[
        _h('T', 30),
        _s('g1', 'T'),
        _i('a', 'g1'),
        _s('g1x', 'g1'),
        _i('b', 'g1x'),
        _s('g2', 'T'),
        _i('c', 'g2'),
      ];

      test('sections join the section tables, not the pin tables', () {
        final index = _compile(items);
        expect(index.hasLooseSections, isTrue);
        expect(index.flags, [1, 0, 0, 0, 0, 0, 0]);
        expect(index.headerIndices, [0]);
        expect(index.maxPinDepth, 0);
        // Pin parents skip the sections: every row pins under T.
        expect(index.parentIndex, [-1, 0, 0, 0, 0, 0, 0]);
        expect(index.sectionIndices, [0, 1, 3, 5]);
        expect(index.sectionParentIndex, [-1, 0, 1, 1, 3, 0, 5]);
        expect(index.sectionDepths, [0, 1, -1, 2, -1, 1, -1]);
        expect(index.nextSectionBoundaryOf(1), 5);
        expect(index.nextSectionBoundaryOf(3), 5);
        expect(index.nextSectionBoundaryOf(5), -1);
        expect(index.nextSectionBoundaryOf(0), -1);
        expect(
          [for (var i = 0; i < 7; i++) index.isLooseHeader(i)],
          [false, true, false, true, false, true, false],
        );
      });

      test('lists without section items share the header tables', () {
        final index = _compile([_h('h', 30), _i('a', 'h'), _i('b', 'h')]);
        expect(index.hasLooseSections, isFalse);
        expect(index.sectionIndices, index.headerIndices);
        expect(index.sectionParentIndex, index.parentIndex);
        expect(index.sectionDepths, index.depths);
        expect(index.isLooseHeader(0), isFalse);
      });

      test('a header inside a section pins under the nearest header', () {
        final index = _compile([_s('s'), _h('h', 30, 's'), _i('a', 'h')]);
        expect(index.depths[1], 0);
        expect(index.parentIndex[1], -1);
        expect(index.parentIndex[2], 1);
        expect(index.sectionParentIndex[1], 0);
        expect(index.sectionDepths[1], 1);
        expect(index.sectionIndices, [0, 1]);
      });

      test('eager items match compileData', () {
        Widget build(BuildContext _) => const SizedBox();
        final eager = testCompile(
          itemCount: items.length,
          itemAt: (i) => switch (items[i].$2) {
            TestRowKind.header => TestRow.header(
              id: items[i].$1,
              builder: build,
            ),
            TestRowKind.section => TestRow.section(
              id: items[i].$1,
              parent: items[i].$3,
              builder: build,
            ),
            _ => TestRow.item(
              id: items[i].$1,
              parent: items[i].$3,
              builder: build,
            ),
          },
        );
        _expectSameTables(eager, _compile(items));
      });
    });

    group('rendering', () {
      testWidgets('a section start scrolls away instead of pinning', (
        tester,
      ) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          _list([
            _s('s'),
            for (var i = 0; i < 40; i++) _i('r$i', 's'),
          ], controller: controller),
        );
        controller.jumpTo(500);
        await tester.pump();
        expect(find.text('s'), findsNothing);
      });

      testWidgets('a header nested in a section still pins', (tester) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          _list([
            _s('s'),
            _h('h', 30, 's'),
            for (var i = 0; i < 40; i++) _i('r$i', 'h'),
          ], controller: controller),
        );
        controller.jumpTo(500);
        await tester.pump();
        expect(find.text('s'), findsNothing);
        expect(tester.getTopLeft(find.text('h')).dy, 0);
      });
    });

    group('section decorations', () {
      // T 0-30, g1 30-60, a 64-104, b 108-148, g2 152-182, c 186-226,
      // x (back in T) 230-270.
      final items = <_Item>[
        _h('T', 30),
        _s('g1', 'T'),
        _i('a', 'g1'),
        _i('b', 'g1'),
        _s('g2', 'T'),
        _i('c', 'g2'),
        _i('x', 'T'),
      ];

      testWidgets('paint behind non-pinning sections under a pinned header', (
        tester,
      ) async {
        await tester.pumpWidget(
          _list(
            items,
            decoration: (id) => switch (id) {
              'g1' => _fill(_siBlue),
              'g2' => _fill(_green),
              _ => null,
            },
          ),
        );
        expect(
          _sliver(tester),
          paints
            ..rect(rect: const Rect.fromLTRB(0, 30, 800, 152), color: _siBlue)
            // g2 ends at its last row: x belongs to T again.
            ..rect(rect: const Rect.fromLTRB(0, 152, 800, 230), color: _green),
        );
      });

      testWidgets('section backgrounds follow the same spans', (tester) async {
        await tester.pumpWidget(
          _list(items, background: (id) => id == 'g2' ? _red : null),
        );
        expect(
          _sliver(tester),
          paints
            ..rect(rect: const Rect.fromLTRB(0, 152, 800, 230), color: _red),
        );
      });

      testWidgets('nest outer first, inner over it', (tester) async {
        // g 0-30, a 34-74, gi 78-108, b 112-152, c (back in g) 156-196,
        // h 200-230, d 234-274.
        await tester.pumpWidget(
          _list(
            [
              _s('g'),
              _i('a', 'g'),
              _s('gi', 'g'),
              _i('b', 'gi'),
              _i('c', 'g'),
              _s('h'),
              _i('d', 'h'),
            ],
            decoration: (id) => switch (id) {
              'g' => _fill(_siBlue),
              'gi' => const MzSectionDecoration(
                decoration: BoxDecoration(color: _green),
                margin: EdgeInsetsDirectional.only(start: 12),
              ),
              'h' => _fill(_red),
              _ => null,
            },
          ),
        );
        expect(
          _sliver(tester),
          paints
            ..rect(rect: const Rect.fromLTRB(0, 0, 800, 200), color: _siBlue)
            ..rect(rect: const Rect.fromLTRB(0, 200, 800, 274), color: _red)
            ..rect(rect: const Rect.fromLTRB(12, 78, 800, 156), color: _green),
        );
      });

      testWidgets('can leave out the section start row', (tester) async {
        await tester.pumpWidget(
          _list(
            items,
            decoration: (id) => id == 'g1'
                ? const MzSectionDecoration(
                    decoration: BoxDecoration(color: _siBlue),
                    includeHeader: false,
                  )
                : null,
          ),
        );
        expect(
          _sliver(tester),
          paints
            ..rect(rect: const Rect.fromLTRB(0, 60, 800, 152), color: _siBlue),
        );
      });

      testWidgets('resolve only the sections in view', (tester) async {
        final asked = <String>{};
        final controller = ScrollController();
        addTearDown(controller.dispose);
        final many = <_Item>[
          for (var g = 0; g < 200; g++) ...[
            _s('s$g'),
            for (var r = 0; r < 4; r++) _i('s$g-$r', 's$g'),
          ],
        ];
        await tester.pumpWidget(
          _list(
            many,
            controller: controller,
            decoration: (id) {
              asked.add(id);
              return _fill(_siBlue);
            },
          ),
        );
        // Each section is 30 + 4 × 44 + 4 = 210 tall: three fill the view.
        expect(asked, {'s0', 's1', 's2'});
        asked.clear();
        controller.jumpTo(210.0 * 100 + 10);
        await tester.pump();
        expect(asked, {'s100', 's101', 's102'});
      });

      testWidgets('a section scrolled past its start keeps painting', (
        tester,
      ) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          _list(
            [
              _s('s'),
              for (var i = 0; i < 40; i++) _i('r$i', 's'),
              _s('t'),
              _i('z', 't'),
            ],
            controller: controller,
            decoration: (id) => id == 's' ? _fill(_siBlue) : null,
          ),
        );
        controller.jumpTo(500);
        await tester.pump();
        // s spans 0-1794 (t starts there), painted from 500 above the view.
        expect(
          _sliver(tester),
          paints..rect(
            rect: const Rect.fromLTRB(0, -500, 800, 1294),
            color: _siBlue,
          ),
        );
      });

      testWidgets('follow the rows after a drag reorders them', (tester) async {
        var order = <_Item>[
          _s('g1'),
          _i('a', 'g1'),
          _i('b', 'g1'),
          _s('g2'),
          _i('c', 'g2'),
        ];
        late StateSetter update;
        await tester.pumpWidget(
          StatefulBuilder(
            builder: (context, setState) {
              update = setState;
              return _list(
                order,
                decoration: (id) => switch (id) {
                  'g1' => _fill(_siBlue),
                  'g2' => _fill(_green),
                  _ => null,
                },
                reorder: MzReorderConfig(
                  onReorder: itemMoves((from, to) {
                    final moved = order[from];
                    final next = [...order]
                      ..removeAt(from)
                      ..insert(to, moved);
                    // The app moves the row into the section it lands in.
                    final section = next
                        .take(to)
                        .lastWhere((s) => s.$2 == TestRowKind.section);
                    next[to] = (moved.$1, moved.$2, section.$1, moved.$4);
                    update(() => order = next);
                  }),
                ),
              );
            },
          ),
        );
        // g1 0-30, a 34-74, b 78-118, g2 122-152, c 156-196.
        expect(
          _sliver(tester),
          paints
            ..rect(rect: const Rect.fromLTRB(0, 0, 800, 122), color: _siBlue)
            ..rect(rect: const Rect.fromLTRB(0, 122, 800, 196), color: _green),
        );
        // Drag a below c, into g2.
        final gesture = await tester.startGesture(
          tester.getCenter(find.text('a')),
        );
        await tester.pump(const Duration(milliseconds: 600));
        for (var i = 0; i < 10; i++) {
          await gesture.moveBy(const Offset(0, 14));
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(tester.takeException(), isNull);
        await gesture.up();
        await tester.pumpAndSettle();
        expect(order.map((s) => s.$1), ['g1', 'b', 'g2', 'c', 'a']);
        expect(order.last.$3, 'g2');
        // g1 0-30, b 34-74, g2 78-108, c 112-152, a 156-196.
        expect(
          _sliver(tester),
          paints
            ..rect(rect: const Rect.fromLTRB(0, 0, 800, 78), color: _siBlue)
            ..rect(rect: const Rect.fromLTRB(0, 78, 800, 196), color: _green),
        );
      });

      group('while a drag displaces rows', () {
        final items = <_Item>[
          _s('g1'),
          _i('a', 'g1'),
          _i('b', 'g1'),
          _s('g2'),
          _i('c', 'g2'),
        ];

        Future<TestGesture> dragABelowC(
          WidgetTester tester, {
          required bool follow,
        }) async {
          await tester.pumpWidget(
            _list(
              items,
              decoration: (id) => switch (id) {
                'g1' => MzSectionDecoration(
                  decoration: const BoxDecoration(color: _siBlue),
                  followsDrag: follow,
                ),
                'g2' => MzSectionDecoration(
                  decoration: const BoxDecoration(color: _green),
                  followsDrag: follow,
                ),
                _ => null,
              },
              reorder: MzReorderConfig(onReorder: (_) {}),
            ),
          );
          final gesture = await tester.startGesture(
            tester.getCenter(find.text('a')),
          );
          await tester.pump(const Duration(milliseconds: 600));
          for (var i = 0; i < 10; i++) {
            await gesture.moveBy(const Offset(0, 14));
            await tester.pump(const Duration(milliseconds: 16));
          }
          await tester.pump(const Duration(milliseconds: 400));
          return gesture;
        }

        testWidgets('decorations follow the displaced rows', (tester) async {
          final gesture = await dragABelowC(tester, follow: true);
          // b, g2 and c moved up by a's 40 + 4 spacing; the gap after c stays
          // in
          // g2, so g1 closes over b and g2 starts at its displaced header (78,
          // matching its post-drop position without snapping).
          expect(
            _sliver(tester),
            paints
              ..rect(rect: const Rect.fromLTRB(0, 0, 800, 78), color: _siBlue)
              ..rect(rect: const Rect.fromLTRB(0, 78, 800, 196), color: _green),
          );
          await gesture.up();
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        });

        testWidgets('followsDrag: false keeps resting positions', (
          tester,
        ) async {
          final gesture = await dragABelowC(tester, follow: false);
          expect(
            _sliver(tester),
            paints
              ..rect(rect: const Rect.fromLTRB(0, 0, 800, 122), color: _siBlue)
              ..rect(
                rect: const Rect.fromLTRB(0, 122, 800, 196),
                color: _green,
              ),
          );
          await gesture.up();
          await tester.pumpAndSettle();
        });

        testWidgets('displacement repaints the sliver only when following', (
          tester,
        ) async {
          for (final follow in [false, true]) {
            final gesture = await dragABelowC(tester, follow: follow);
            final sliver = _sliver(tester);
            // Mid-animation: open a new gap above g2 by moving back up.
            await gesture.moveBy(const Offset(0, -105));
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 50));
            expect(sliver.debugNeedsPaint, isFalse);
            // Runs after the displacement animation's tick, before paint.
            var repainted = false;
            for (var k = 0; k < 2; k++) {
              tester.binding.scheduleFrameCallback(
                (_) => repainted |= sliver.debugNeedsPaint,
              );
              await tester.pump(const Duration(milliseconds: 16));
            }
            expect(repainted, follow, reason: 'follow: $follow');
            await gesture.up();
            await tester.pumpAndSettle();
          }
        });
      });
    });
  });

  group('semantic index', () {
    Future<List<int>> indexes(
      WidgetTester tester, {
      int offset = 0,
      SemanticIndexCallback? callback,
      bool add = true,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: CustomScrollView(
            slivers: [
              MzSliver(
                addSemanticIndexes: add,
                semanticIndexOffset: offset,
                semanticIndexCallback: callback,
                delegate: MzSliverChildBuilderDelegate(
                  childCount: 4,
                  itemExtent: 40,
                  builder: (context, index) => Text('row $index'),
                ),
              ),
            ],
          ),
        ),
      );
      // The index the semantics tree gives each row; null when it has none.
      return [
        for (var i = 0; i < 4; i++)
          if (tester.getSemantics(find.text('row $i')).indexInParent
              case final index?)
            index,
      ];
    }

    testWidgets('items get their index by default', (tester) async {
      expect(await indexes(tester), [0, 1, 2, 3]);
    });

    testWidgets('the offset is added to every index', (tester) async {
      expect(await indexes(tester, offset: 10), [10, 11, 12, 13]);
    });

    testWidgets('the callback picks the index or none', (tester) async {
      expect(
        await indexes(
          tester,
          callback: (_, index) => index.isEven ? index ~/ 2 : null,
        ),
        [0, 1],
      );
    });

    testWidgets('no indexes when turned off', (tester) async {
      expect(await indexes(tester, add: false, offset: 5), isEmpty);
    });

    testWidgets('the callback is given the widget the item built', (
      tester,
    ) async {
      final given = <(Widget, int)>[];
      await indexes(
        tester,
        callback: (widget, index) {
          given.add((widget, index));
          return index;
        },
      );
      expect(given, hasLength(4));
      for (final (widget, index) in given) {
        expect(widget, isA<Text>());
        expect((widget as Text).data, 'row $index');
      }
    });

    testWidgets('MzSliver.builder forwards revisionBuilder and skips '
        'unchanged rows on rebuild', (tester) async {
      final builds = <int, int>{};
      const rev0 = 1;
      var rev1 = 1;
      late StateSetter rebuild;

      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              return CustomScrollView(
                slivers: [
                  MzSliver.builder(
                    itemCount: 2,
                    itemExtent: 40,
                    dataVersion: 'v1',
                    revisionBuilder: (i) => i == 0 ? rev0 : rev1,
                    itemBuilder: (_, i) {
                      builds[i] = (builds[i] ?? 0) + 1;
                      return Text('row $i rev ${i == 0 ? rev0 : rev1}');
                    },
                  ),
                ],
              );
            },
          ),
        ),
      );
      expect(builds, {0: 1, 1: 1});

      // Bump only row 1's revision: row 0 keeps its cached widget!
      rebuild(() => rev1 = 2);
      await tester.pump();
      expect(builds, {0: 1, 1: 2});
      expect(find.text('row 0 rev 1'), findsOneWidget);
      expect(find.text('row 1 rev 2'), findsOneWidget);

      // Verify IntProperty on MzSliver.debugFillProperties.
      final sliver = MzSliver.builder(
        itemCount: 1,
        semanticIndexOffset: 7,
        itemBuilder: (_, _) => const SizedBox(),
      );
      final props = DiagnosticPropertiesBuilder();
      sliver.debugFillProperties(props);
      expect(props.properties.whereType<IntProperty>().single.value, 7);
    });
  });
}
