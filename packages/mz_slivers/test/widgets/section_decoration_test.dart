import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';

import '../support/test_rows.dart';

// ---- section decoration ----

const _sdRed = Color(0xffff0000);
const _blue = Color(0xff0000ff);
const _green = Color(0xff00ff00);

typedef _SdItem = (String id, TestRowKind kind, String? section, double h);

_SdItem _sdH(String id, double h, [String? parent]) =>
    (id, TestRowKind.header, parent, h);
_SdItem _sdI(String id, String? section) => (id, TestRowKind.item, section, 40);

/// h 0-30, a 30-70, b 74-114, c 118-158, h2 158-188, d 188-228.
final _sdItems = <_SdItem>[
  _sdH('h', 30),
  _sdI('a', 'h'),
  _sdI('b', 'h'),
  _sdI('c', 'h'),
  _sdH('h2', 30),
  _sdI('d', 'h2'),
];

Widget _sdList(
  List<_SdItem> items, {
  MzSliverDivider? divider,
  Color? Function(String)? background,
  MzSectionDecoration? Function(String)? decoration,
  TextDirection direction = TextDirection.ltr,
  ScrollController? controller,
  Axis axis = Axis.vertical,
}) => MaterialApp(
  home: Directionality(
    textDirection: direction,
    child: CustomScrollView(
      controller: controller,
      scrollDirection: axis,
      slivers: [
        MzSliver(
          delegate: testIndexed(
            itemCount: items.length,
            idAt: (i) => items[i].$1,
            kindAt: (i) => items[i].$2,
            sectionIdAt: (i) => items[i].$3,
            extentAt: (i) => items[i].$4,
            itemBuilder: (_, i) => SizedBox.square(
              dimension: items[i].$4,
              child: Text(items[i].$1),
            ),
          ),
          layout: MzListLayout(spacing: 4, divider: divider),
          sectionDecoration: decoration == null
              ? _fills(background, (i) => items[i].$1)
              : MzSectionDecoration.builder(
                  (section) => decoration(items[section.headerIndex].$1),
                ),
        ),
      ],
    ),
  ),
);

RenderObject _sdSliver(WidgetTester tester) =>
    tester.renderObject(find.byType(MzSliver));

class _Counts {
  int painters = 0;
  int paints = 0;
}

class _CountingDecoration extends Decoration {
  _CountingDecoration();

  final _Counts counts = _Counts();
  int get painters => counts.painters;
  int get paints => counts.paints;

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) {
    counts.painters++;
    return _CountingPainter(counts);
  }
}

class _CountingPainter extends BoxPainter {
  _CountingPainter(this.counts);
  final _Counts counts;

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    counts.paints++;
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

// ---- section spacing ----

// MzSliver.sectionSpacing: room laid out around a section's parts that
// moves the rows, left unpainted by section decorations.

const _ssRed = Color(0xffff0000);

typedef _SsItem = (String id, TestRowKind kind, String? section, double h);

_SsItem _ssH(String id) => (id, TestRowKind.header, null, 30);
_SsItem _s(String id) => (id, TestRowKind.section, null, 30);
_SsItem _ssI(String id, String section) => (id, TestRowKind.item, section, 40);

final _ssItems = <_SsItem>[
  _ssH('h'),
  _ssI('a', 'h'),
  _ssI('b', 'h'),
  _ssH('h2'),
  _ssI('d', 'h2'),
];

MzSectionDecoration _card({bool includeHeader = false}) => MzSectionDecoration(
  decoration: const BoxDecoration(color: _ssRed),
  includeHeader: includeHeader,
);

Widget _ssList(
  List<_SsItem> items, {
  MzSectionDecoration? Function(String)? decoration,
  MzSectionSpacing? Function(String)? spacing,
  MzSectionDecoration? decorationForAll,
  MzSectionSpacing? spacingForAll,
  MzSliverLayout layout = const MzListLayout(),
}) => MaterialApp(
  home: CustomScrollView(
    slivers: [
      MzSliver(
        delegate: testIndexed(
          itemCount: items.length,
          idAt: (i) => items[i].$1,
          kindAt: (i) => items[i].$2,
          sectionIdAt: (i) => items[i].$3,
          extentAt: (i) => items[i].$4,
          itemBuilder: (_, i) =>
              SizedBox(height: items[i].$4, child: Text(items[i].$1)),
        ),
        layout: layout,
        sectionDecoration: decoration == null
            ? decorationForAll
            : MzSectionDecoration.builder(
                (section) => decoration(items[section.headerIndex].$1),
              ),
        sectionSpacing: spacing == null
            ? spacingForAll
            : MzSectionSpacing.builder(
                (section) => spacing(items[section.headerIndex].$1),
              ),
      ),
    ],
  ),
);

double _top(WidgetTester tester, String id) =>
    tester.getTopLeft(find.text(id)).dy;

RenderSliver _ssSliver(WidgetTester tester) =>
    tester.renderObject<RenderSliver>(find.byType(MzSliver));

const _gap = MzSectionSpacing(afterHeader: 8, after: 12);

MzSectionSpacing? _first(String id) => id == 'h' ? _gap : null;

// ---- section values ----

class _Decoration extends MzSectionDecoration {
  const _Decoration() : super(decoration: const BoxDecoration());
}

void main() {
  group('section decoration', () {
    testWidgets('dividers sit in the gap between consecutive items only', (
      tester,
    ) async {
      await tester.pumpWidget(
        _sdList(
          _sdItems,
          divider: const MzSliverDivider(
            color: _sdRed,
            thickness: 2,
            indent: 16,
          ),
        ),
      );
      expect(
        _sdSliver(tester),
        paints
          ..rect(rect: const Rect.fromLTRB(16, 71, 800, 73), color: _sdRed)
          ..rect(rect: const Rect.fromLTRB(16, 115, 800, 117), color: _sdRed),
      );
      // No divider after c (next is a header) or after d (last item).
      expect(
        _sdSliver(tester),
        isNot(paints..rect(rect: const Rect.fromLTRB(16, 159, 800, 161))),
      );
    });

    testWidgets('divider indents mirror in right-to-left lists', (
      tester,
    ) async {
      await tester.pumpWidget(
        _sdList(
          _sdItems,
          divider: const MzSliverDivider(
            color: _sdRed,
            thickness: 2,
            indent: 16,
          ),
          direction: TextDirection.rtl,
        ),
      );
      expect(
        _sdSliver(tester),
        paints..rect(rect: const Rect.fromLTRB(0, 71, 784, 73), color: _sdRed),
      );
    });

    testWidgets('changing only the divider repaints with the new colour', (
      tester,
    ) async {
      await tester.pumpWidget(
        _sdList(_sdItems, divider: const MzSliverDivider(color: _sdRed)),
      );
      await tester.pumpWidget(
        _sdList(_sdItems, divider: const MzSliverDivider(color: _blue)),
      );
      expect(_sdSliver(tester), paints..rect(color: _blue));
      expect(_sdSliver(tester), isNot(paints..rect(color: _sdRed)));
    });

    testWidgets('section backgrounds span each section, outer first', (
      tester,
    ) async {
      final items = <_SdItem>[
        _sdH('outer', 30),
        _sdH('inner', 30, 'outer'),
        _sdI('a', 'inner'),
        _sdI('b', 'inner'),
        _sdH('next', 30),
        _sdI('c', 'next'),
      ];
      // outer 0-30, inner 30-60, a 60-100, b 104-144, next 144-174, c to 214.
      await tester.pumpWidget(
        _sdList(
          items,
          background: (id) => switch (id) {
            'outer' => _blue,
            'inner' => _green,
            'next' => _sdRed,
            _ => null,
          },
        ),
      );
      expect(
        _sdSliver(tester),
        paints
          ..rect(rect: const Rect.fromLTRB(0, 0, 800, 144), color: _blue)
          ..rect(rect: const Rect.fromLTRB(0, 144, 800, 214), color: _sdRed)
          ..rect(rect: const Rect.fromLTRB(0, 30, 800, 144), color: _green),
      );
    });

    testWidgets('a section scrolled partly away paints where it lies', (
      tester,
    ) async {
      final items = <_SdItem>[
        _sdH('s', 30),
        for (var i = 0; i < 40; i++) _sdI('r$i', 's'),
      ];
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _sdList(items, background: (_) => _blue, controller: controller),
      );
      controller.jumpTo(500);
      await tester.pump();
      expect(
        _sdSliver(tester),
        // s 0-30, 40 rows of 40 with 4 between: 1786 in all, 500 above
        // the view (the scroll view's clip keeps it to the view).
        paints
          ..rect(rect: const Rect.fromLTRB(0, -500, 800, 1286), color: _blue),
      );
    });

    group('section decorations', () {
      const radius = BorderRadius.all(Radius.circular(12));
      const card = BoxDecoration(color: _blue, borderRadius: radius);

      testWidgets('paint a rounded card inset by the margin', (tester) async {
        await tester.pumpWidget(
          _sdList(
            _sdItems,
            decoration: (id) => id == 'h'
                ? const MzSectionDecoration(
                    decoration: card,
                    margin: EdgeInsets.fromLTRB(8, 4, 8, 4),
                  )
                : null,
          ),
        );
        // Section h spans 0-158 (h2 starts there).
        expect(
          _sdSliver(tester),
          paints..rrect(
            rrect: RRect.fromRectAndRadius(
              const Rect.fromLTRB(8, 4, 792, 154),
              const Radius.circular(12),
            ),
            color: _blue,
          ),
        );
      });

      testWidgets('can leave out the header', (tester) async {
        await tester.pumpWidget(
          _sdList(
            _sdItems,
            decoration: (id) => id == 'h'
                ? const MzSectionDecoration(
                    decoration: BoxDecoration(color: _blue),
                    includeHeader: false,
                  )
                : null,
          ),
        );
        expect(
          _sdSliver(tester),
          paints
            ..rect(rect: const Rect.fromLTRB(0, 30, 800, 158), color: _blue),
        );
      });

      testWidgets('can leave out the section footer', (tester) async {
        final items = <_SdItem>[
          _sdH('h', 30),
          _sdI('a', 'h'),
          ('f', TestRowKind.footer, 'h', 20),
          _sdH('h2', 30),
          _sdI('b', 'h2'),
        ];
        await tester.pumpWidget(
          _sdList(
            items,
            decoration: (id) => id == 'h'
                ? const MzSectionDecoration(
                    decoration: BoxDecoration(color: _blue),
                    includeFooter: false,
                  )
                : null,
          ),
        );
        // a 30-70, then the footer (no spacing before pinned items).
        expect(
          _sdSliver(tester),
          paints..rect(rect: const Rect.fromLTRB(0, 0, 800, 70), color: _blue),
        );
      });

      testWidgets('directional margins mirror in right-to-left lists', (
        tester,
      ) async {
        await tester.pumpWidget(
          _sdList(
            _sdItems,
            direction: TextDirection.rtl,
            decoration: (id) => id == 'h'
                ? const MzSectionDecoration(
                    decoration: BoxDecoration(color: _blue),
                    margin: EdgeInsetsDirectional.only(start: 16),
                  )
                : null,
          ),
        );
        expect(
          _sdSliver(tester),
          paints..rect(rect: const Rect.fromLTRB(0, 0, 784, 158), color: _blue),
        );
      });

      testWidgets('span the main axis of a horizontal list', (tester) async {
        await tester.pumpWidget(
          _sdList(
            _sdItems,
            axis: Axis.horizontal,
            decoration: (id) => id == 'h'
                ? const MzSectionDecoration(
                    decoration: BoxDecoration(color: _blue),
                    margin: EdgeInsets.symmetric(vertical: 10),
                  )
                : null,
          ),
        );
        expect(
          _sdSliver(tester),
          paints
            ..rect(rect: const Rect.fromLTRB(0, 10, 158, 590), color: _blue),
        );
      });

      testWidgets('reuse one painter per section across frames', (
        tester,
      ) async {
        final decoration = _CountingDecoration();
        final items = <_SdItem>[
          _sdH('s', 30),
          for (var i = 0; i < 40; i++) _sdI('r$i', 's'),
        ];
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          _sdList(
            items,
            controller: controller,
            decoration: (_) => MzSectionDecoration(decoration: decoration),
          ),
        );
        for (var i = 1; i <= 5; i++) {
          controller.jumpTo(i * 50.0);
          await tester.pump();
        }
        expect(decoration.painters, 1);
        expect(decoration.paints, greaterThanOrEqualTo(6));
      });
    });
  });

  group('section spacing', () {
    testWidgets('opens room between the header and the card, and after it', (
      tester,
    ) async {
      await tester.pumpWidget(
        _ssList(_ssItems, decoration: (_) => _card(), spacing: _first),
      );
      // h 0-30, space 8, a 38-78, b 78-118, space 12, h2 130-160, d 160-200.
      expect(_top(tester, 'h'), 0);
      expect(_top(tester, 'a'), 38);
      expect(_top(tester, 'b'), 78);
      expect(_top(tester, 'h2'), 130);
      expect(_top(tester, 'd'), 160);
      expect(_ssSliver(tester).geometry!.scrollExtent, 200);
      // The cards cover their rows only, not the space.
      expect(
        _ssSliver(tester),
        paints
          ..rect(rect: const Rect.fromLTRB(0, 38, 800, 118), color: _ssRed)
          ..rect(rect: const Rect.fromLTRB(0, 160, 800, 200), color: _ssRed),
      );
    });

    testWidgets('one spacing and one decoration apply to every section', (
      tester,
    ) async {
      await tester.pumpWidget(
        _ssList(_ssItems, decorationForAll: _card(), spacingForAll: _gap),
      );
      // h 0-30, 8, a 38-78, b 78-118, 12, h2 130-160, 8, d 168-208, 12.
      expect(_top(tester, 'a'), 38);
      expect(_top(tester, 'h2'), 130);
      expect(_top(tester, 'd'), 168);
      expect(_ssSliver(tester).geometry!.scrollExtent, 220);
      expect(
        _ssSliver(tester),
        paints
          ..rect(rect: const Rect.fromLTRB(0, 38, 800, 118), color: _ssRed)
          ..rect(rect: const Rect.fromLTRB(0, 168, 800, 208), color: _ssRed),
      );
      // The same values from builders lay out and paint the same.
      await tester.pumpWidget(
        _ssList(_ssItems, decoration: (_) => _card(), spacing: (_) => _gap),
      );
      expect(_top(tester, 'd'), 168);
      expect(_ssSliver(tester).geometry!.scrollExtent, 220);
      // An equal spacing on a rebuild keeps the layout.
      await tester.pumpWidget(
        _ssList(
          _ssItems,
          decorationForAll: _card(),
          spacingForAll: const MzSectionSpacing(afterHeader: 8, after: 12),
        ),
      );
      expect(_top(tester, 'd'), 168);
    });

    test('a value resolves to itself, a builder per section', () {
      const gap = MzSectionSpacing(after: 4);
      const s0 = MzSectionInfo(
        headerIndex: 0,
        depth: 0,
        itemCount: 3,
        isInnermost: true,
      );
      const s1 = MzSectionInfo(
        headerIndex: 1,
        depth: 0,
        itemCount: 2,
        isInnermost: true,
      );
      const s2 = MzSectionInfo(
        headerIndex: 2,
        depth: 0,
        itemCount: 2,
        isInnermost: true,
      );
      const s3 = MzSectionInfo(
        headerIndex: 3,
        depth: 0,
        itemCount: 2,
        isInnermost: true,
      );
      expect(gap.resolve(s3), same(gap));
      MzSectionSpacing? gapOf(MzSectionInfo section) =>
          section.headerIndex.isEven ? gap : null;
      final spacing = MzSectionSpacing.builder(gapOf);
      expect(spacing.resolve(s2), gap);
      expect(spacing.resolve(s1), isNull);
      expect(spacing.isEmpty, isFalse);
      expect(spacing, MzSectionSpacing.builder(gapOf));
      // A new closure is another builder.
      // ignore: unnecessary_lambdas
      expect(spacing, isNot(MzSectionSpacing.builder((s) => gapOf(s))));
      final card = _card();
      expect(card.resolve(s0), same(card));
      final cards = MzSectionDecoration.builder(
        (section) => section.headerIndex == 0 ? card : null,
      );
      expect(cards.resolve(s0), card);
      expect(cards.resolve(s1), isNull);
      expect(MzSectionDecoration.lerp(cards, card, 0.25), same(cards));
      expect(MzSectionSpacing.lerp(spacing, gap, 0.75), same(gap));
      expect(spacing.toString(), contains('builder'));
    });

    testWidgets('space inside a decorated area is painted over', (
      tester,
    ) async {
      await tester.pumpWidget(
        _ssList(
          _ssItems,
          decoration: (_) => _card(includeHeader: true),
          spacing: (id) => id == 'h2'
              ? const MzSectionSpacing(before: 8, afterHeader: 4, after: 12)
              : null,
        ),
      );
      // h 0-30, a 30-70, b 70-110, 8, h2 118-148, 4, d 152-192, 12.
      expect(_top(tester, 'b'), 70);
      expect(_top(tester, 'h2'), 118);
      expect(_top(tester, 'd'), 152);
      expect(_ssSliver(tester).geometry!.scrollExtent, 204);
      expect(
        _ssSliver(tester),
        paints
          ..rect(rect: const Rect.fromLTRB(0, 0, 800, 110), color: _ssRed)
          ..rect(rect: const Rect.fromLTRB(0, 118, 800, 192), color: _ssRed),
      );
    });

    testWidgets('works without a decoration', (tester) async {
      await tester.pumpWidget(
        _ssList(_ssItems, spacing: (_) => const MzSectionSpacing.around(10)),
      );
      // 10, h 10-40, a 40-80, b 80-120, 10, 10, h2 140-170, d 170-210, 10.
      expect(_top(tester, 'h'), 10);
      expect(_top(tester, 'h2'), 140);
      expect(_ssSliver(tester).geometry!.scrollExtent, 220);
    });

    testWidgets('space before a footer stays out of the card', (tester) async {
      final items = <_SsItem>[
        _ssH('h'),
        _ssI('a', 'h'),
        ('f', TestRowKind.footer, 'h', 20),
        _ssH('h2'),
      ];
      await tester.pumpWidget(
        _ssList(
          items,
          decoration: (id) => id == 'h'
              ? const MzSectionDecoration(
                  decoration: BoxDecoration(color: _ssRed),
                  includeHeader: false,
                  includeFooter: false,
                )
              : null,
          spacing: (_) => const MzSectionSpacing(beforeFooter: 6),
        ),
      );
      // h 0-30, a 30-70, 6, f 76-96, h2 96.
      expect(_top(tester, 'f'), 76);
      expect(_top(tester, 'h2'), 96);
      expect(
        _ssSliver(tester),
        paints..rect(rect: const Rect.fromLTRB(0, 30, 800, 70), color: _ssRed),
      );
    });

    testWidgets('no spacing keeps the rows where they were', (tester) async {
      await tester.pumpWidget(
        _ssList(_ssItems, spacing: (_) => const MzSectionSpacing()),
      );
      expect(_top(tester, 'a'), 30);
      expect(_top(tester, 'h2'), 110);
      expect(_ssSliver(tester).geometry!.scrollExtent, 180);
    });

    testWidgets('non-pinning section starts get the space too', (tester) async {
      final items = <_SsItem>[
        _s('h'),
        _ssI('a', 'h'),
        _s('h2'),
        _ssI('d', 'h2'),
      ];
      await tester.pumpWidget(_ssList(items, spacing: (_) => _gap));
      // h 0-30, 8, a 38-78, 12, h2 90-120, 8, d 128-168, 12.
      expect(_top(tester, 'a'), 38);
      expect(_top(tester, 'h2'), 90);
      expect(_top(tester, 'd'), 128);
      expect(_ssSliver(tester).geometry!.scrollExtent, 180);
    });

    testWidgets('a new callback lays the list out again', (tester) async {
      await tester.pumpWidget(_ssList(_ssItems, spacing: (_) => _gap));
      expect(_top(tester, 'a'), 38);
      await tester.pumpWidget(
        _ssList(
          _ssItems,
          spacing: (_) => const MzSectionSpacing(afterHeader: 20),
        ),
      );
      expect(_top(tester, 'a'), 50);
      expect(_top(tester, 'h2'), 130);
      await tester.pumpWidget(_ssList(_ssItems));
      expect(_top(tester, 'a'), 30);
      expect(_top(tester, 'h2'), 110);
    });

    testWidgets('new data re-resolves the space', (tester) async {
      await tester.pumpWidget(_ssList(_ssItems, spacing: _first));
      await tester.pumpWidget(
        _ssList([
          _ssH('h'),
          _ssI('a', 'h'),
          _ssI('b', 'h'),
          _ssI('c', 'h'),
          _ssH('h2'),
          _ssI('d', 'h2'),
        ], spacing: _first),
      );
      // c 118-158, space 12, h2 170.
      expect(_top(tester, 'c'), 118);
      expect(_top(tester, 'h2'), 170);
    });

    for (final (name, layout) in [
      (
        'grid',
        const MzGridLayout(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            mainAxisExtent: 40,
          ),
        ),
      ),
      (
        'masonry',
        const MzMasonryLayout(
          gridDelegate: MzMasonryGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
          ),
        ),
      ),
    ]) {
      testWidgets('$name runs leave room around the section', (tester) async {
        await tester.pumpWidget(
          _ssList(_ssItems, spacing: _first, layout: layout),
        );
        expect(_top(tester, 'a'), 38);
        expect(_top(tester, 'b'), 38);
        expect(_top(tester, 'h2'), 90);
        expect(_top(tester, 'd'), 120);
        expect(_ssSliver(tester).geometry!.scrollExtent, 160);
      });
    }

    group('a spacing builder written in build()', () {
      // 2,000 sections of 50 rows: 100,000 rows, about 30 on screen.
      const sections = 2000;
      const rows = 50;
      Widget list(MzSectionSpacingResolver spacing) => Directionality(
        textDirection: TextDirection.ltr,
        child: CustomScrollView(
          slivers: [
            MzSliver.builder(
              itemCount: sections * rows,
              itemExtentBuilder: (_) => 20,
              itemKindBuilder: (i) => i % rows == 0
                  ? const MzSliverItemKind.header(level: 0)
                  : MzSliverItemKind.item,
              itemBuilder: (_, i) => Text('$i'),
              // The same rows on every rebuild: only spacing changes.
              dataVersion: 0,
              sectionSpacing: MzSectionSpacing.builder(spacing),
            ),
          ],
        ),
      );

      testWidgets('re-resolves only the sections on screen on a parent '
          'rebuild, and stores space per section, not per row', (tester) async {
        var calls = 0;
        MzSectionSpacing? gap(MzSectionInfo section) {
          calls++;
          return const MzSectionSpacing(after: 8);
        }

        // A closure written in build(): new on each rebuild.
        // ignore: unnecessary_lambdas
        await tester.pumpWidget(list((s) => gap(s)));
        // Each section is resolved once, as it is read.
        expect(calls, sections);
        final render = tester.renderObject<RenderMzSliver>(
          find.byType(MzSliver),
        );
        expect(render.geometry!.scrollExtent, sections * (rows * 20 + 8));
        // One entry per section, not one per row.
        expect(render.items.spaceForLayout!.length, sections);
        // New closures on each rebuild, the same answers.
        for (var frame = 0; frame < 3; frame++) {
          calls = 0;
          // ignore: unnecessary_lambdas, the call reads its value late
          await tester.pumpWidget(list((s) => gap(s)));
          expect(calls, lessThanOrEqualTo(2));
        }
        expect(render.geometry!.scrollExtent, sections * (rows * 20 + 8));
        // A builder that changes the sections on screen re-resolves them all.
        calls = 0;
        await tester.pumpWidget(
          list((s) {
            calls++;
            return const MzSectionSpacing(after: 4);
          }),
        );
        expect(calls, greaterThanOrEqualTo(sections));
        expect(render.geometry!.scrollExtent, sections * (rows * 20 + 4));
      });

      testWidgets('a new builder that changes only a section off screen: the '
          'section takes it as it lays out', (tester) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        const far = 50 * rows;
        Widget at(double gap) => Directionality(
          textDirection: TextDirection.ltr,
          child: CustomScrollView(
            controller: controller,
            scrollCacheExtent: const ScrollCacheExtent.pixels(0),
            slivers: [
              MzSliver.builder(
                itemCount: sections * rows,
                itemExtentBuilder: (_) => 20,
                itemKindBuilder: (i) => i % rows == 0
                    ? const MzSliverItemKind.header(level: 0)
                    : MzSliverItemKind.item,
                itemBuilder: (_, i) => Text('$i'),
                dataVersion: 0,
                sectionSpacing: MzSectionSpacing.builder(
                  (section) => section.headerIndex == far
                      ? MzSectionSpacing(before: gap)
                      : null,
                ),
              ),
            ],
          ),
        );
        double top(int i) => tester.getTopLeft(find.text('$i')).dy;

        await tester.pumpWidget(at(0));
        controller.jumpTo(10 * rows * 20.0);
        await tester.pump();
        final shown = top(10 * rows + 3);
        // Section 50, far below, now has 200 px before it.
        await tester.pumpWidget(at(200));
        expect(top(10 * rows + 3), shown);
        // The last rows of section 49 at the top: section 50 lays out.
        controller.jumpTo(far * 20.0 - 100);
        await tester.pump();
        expect(top(far) - top(far - 1), 20 + 200);
      });
    });
  });

  group('section values', () {
    group('MzSectionDecoration', () {
      const plain = MzSectionDecoration(decoration: BoxDecoration());

      test('== requires the same runtime type', () {
        expect(plain, const MzSectionDecoration(decoration: BoxDecoration()));
        expect(plain == const _Decoration(), isFalse);
      });

      test('copyWith replaces only the given fields', () {
        final copy = plain.copyWith(includeHeader: false, followsPin: true);
        expect(copy.includeHeader, isFalse);
        expect(copy.followsPin, isTrue);
        expect(plain.followsPin, isFalse);
        expect(copy.decoration, plain.decoration);
        expect(copy.margin, plain.margin);
        expect(plain.copyWith(), plain);
      });

      test('lerp interpolates decoration and margin', () {
        const a = MzSectionDecoration(
          decoration: BoxDecoration(color: Color(0xff000000)),
        );
        const b = MzSectionDecoration(
          decoration: BoxDecoration(color: Color(0xffffffff)),
          margin: EdgeInsets.all(10),
          includeFooter: false,
          followsPin: true,
        );
        final mid = MzSectionDecoration.lerp(a, b, 0.5)!;
        expect(mid.margin, const EdgeInsets.all(5));
        expect(
          (mid.decoration as BoxDecoration).color,
          Color.lerp(const Color(0xff000000), const Color(0xffffffff), 0.5),
        );
        expect(mid.includeFooter, isFalse);
        expect(mid.followsPin, isTrue);
        expect(MzSectionDecoration.lerp(a, b, 0.2)!.includeFooter, isTrue);
        expect(MzSectionDecoration.lerp(a, b, 0.2)!.followsPin, isFalse);
        expect(MzSectionDecoration.lerp(null, b, 0.2), isNull);
        expect(MzSectionDecoration.lerp(null, b, 0.7), b);
      });

      test('describes itself', () {
        expect(
          plain.copyWith(includeHeader: false, followsPin: true).toString(),
          allOf(contains('excludes header'), contains('follows pin')),
        );
        MzSectionDecoration? decResolver(MzSectionInfo _) => plain;
        final decBuilder = MzSectionDecoration.builder(decResolver);
        expect(decBuilder.hashCode, decResolver.hashCode);
        const info = MzSectionInfo(
          headerIndex: 0,
          depth: 1,
          itemCount: 5,
          isInnermost: true,
        );
        // Non-const instance exercises field-by-field operator ==.
        // ignore: prefer_const_constructors
        final infoCopy = MzSectionInfo(
          headerIndex: 0,
          depth: 1,
          itemCount: 5,
          isInnermost: true,
        );
        expect(info, infoCopy);
        expect(
          info,
          isNot(
            const MzSectionInfo(
              headerIndex: 1,
              depth: 1,
              itemCount: 5,
              isInnermost: true,
            ),
          ),
        );
        expect(
          info.hashCode,
          const MzSectionInfo(
            headerIndex: 0,
            depth: 1,
            itemCount: 5,
            isInnermost: true,
          ).hashCode,
        );
        expect(
          info.toString(),
          'MzSectionInfo(headerIndex: 0, depth: 1, itemCount: 5, '
          'isInnermost: true)',
        );
      });
    });

    group('MzSliverDivider', () {
      test('copyWith and lerp', () {
        const a = MzSliverDivider(color: Color(0xFF000000), indent: 8);
        const b = MzSliverDivider(
          color: Color(0xFFFFFFFF),
          thickness: 3,
          indent: 16,
          endIndent: 4,
        );
        expect(
          a.copyWith(thickness: 2, endIndent: 6),
          const MzSliverDivider(
            color: Color(0xFF000000),
            thickness: 2,
            indent: 8,
            endIndent: 6,
          ),
        );
        final mid = MzSliverDivider.lerp(a, b, 0.5)!;
        expect(mid.thickness, 2);
        expect(mid.indent, 12);
        expect(mid.endIndent, 2);
        expect(mid.color, Color.lerp(a.color, b.color, 0.5));
        expect(MzSliverDivider.lerp(null, null, 0.5), isNull);
      });
    });

    group('MzSectionSpacing', () {
      test('asserts finite non-negative sides', () {
        expect(
          () => MzSectionSpacing(before: double.infinity),
          throwsAssertionError,
        );
        expect(() => MzSectionSpacing(after: -1), throwsAssertionError);
      });

      test('copyWith, lerp and ==', () {
        const spacing = MzSectionSpacing(before: 8, after: 16);
        // Non-const invocation exercises the redirecting constructor directly.
        // ignore: prefer_const_constructors
        final around = MzSectionSpacing.around(8);
        expect(around, const MzSectionSpacing(before: 8, after: 8));
        expect(
          spacing.copyWith(after: 4),
          const MzSectionSpacing(before: 8, after: 4),
        );
        expect(spacing.copyWith(), spacing);
        MzSectionSpacing? spResolver(MzSectionInfo _) => spacing;
        final spBuilder = MzSectionSpacing.builder(spResolver);
        expect(spBuilder.hashCode, spResolver.hashCode);
        expect(
          MzSectionSpacing.lerp(null, spacing, 0.5),
          const MzSectionSpacing(before: 4, after: 8),
        );
        expect(
          MzSectionSpacing.lerp(spacing, null, 2),
          const MzSectionSpacing(),
        );
        expect(spacing.toString(), contains('before: 8.0'));
      });
    });

    group('MzSliverPinning', () {
      test('copyWith, equality, hashCode, and diagnostics', () {
        const a = MzSliverPinning();
        const b = MzSliverPinning(release: MzPinRelease.slide, clipRows: false);
        expect(a == a, isTrue);
        expect(a, isNot(b));
        expect(a.copyWith(), a);
        expect(a.copyWith(release: MzPinRelease.slide, clipRows: false), b);
        expect(a.hashCode, const MzSliverPinning().hashCode);
        expect(
          b.toString(),
          allOf(contains('slide'), contains('unclipped rows')),
        );
      });
    });

    group('MzSliverItemReuse', () {
      test('copyWith, equality, hashCode, and diagnostics', () {
        Object? keyOf(int i) => i.isEven ? 'even' : 'odd';
        final a = MzSliverItemReuse(maxPooled: 8, reuseKeyOf: keyOf);
        expect(a == a, isTrue);
        expect(a.copyWith(), a);
        expect(a.copyWith(maxPooled: 16).maxPooled, 16);
        expect(a.copyWith(reuseKeyOf: (_) => 'all').reuseKeyOf!(1), 'all');
        expect(
          a.hashCode,
          MzSliverItemReuse(maxPooled: 8, reuseKeyOf: keyOf).hashCode,
        );
        expect(a.toString(), contains('maxPooled: 8'));
      });
    });

    group('MzSliverSkeleton', () {
      test('asserts lines and lineExtent', () {
        expect(() => MzSliverSkeleton(lines: 0), throwsAssertionError);
        expect(() => MzSliverSkeleton(lineExtent: 0), throwsAssertionError);
        expect(
          () => MzSliverSkeleton(lineExtent: double.nan),
          throwsAssertionError,
        );
      });

      test('copyWith and diagnostics', () {
        const skeleton = MzSliverSkeleton();
        expect(skeleton.copyWith(lines: 3).lines, 3);
        expect(skeleton.copyWith(), skeleton);
        // Defaults are left out; changed fields are described.
        expect(skeleton.toString(), isNot(contains('lines')));
        expect(skeleton.copyWith(lines: 3).toString(), contains('lines: 3'));
      });
    });
  });
}
