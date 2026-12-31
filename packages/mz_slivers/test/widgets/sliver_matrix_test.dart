import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' as rendering show ScrollCacheExtent;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';

import '../support/fake_mount_clock.dart';
import '../support/test_host.dart';
import '../support/test_rows.dart';

// ---- sliver matrix ----

// MzSliver against Flutter's SliverList in every viewport set-up:
// axis × reverse × (plain, shrink-wrapped, before the center sliver, the
// center sliver itself), and the same at a large text scale. Each case
// checks the painted row rects against SliverList's at rest and after a
// scroll, a tap on a row, and a reveal of a far row.

// The list's own controller, from the list found by type.

const _count = 60;
const _extent = 40.0;
const ValueKey<String> _centerKey = ValueKey('center');

/// Where the list sits in the scroll view.
enum _Placement {
  plain,
  shrinkWrap,

  /// Before the center sliver: it grows against the axis direction.
  beforeCenter,

  /// The center sliver, with a sliver before it.
  atCenter,
}

Widget _scaled(double scale, Widget child) => Builder(
  builder: (context) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
    child: child,
  ),
);

Future<void> _checkParity(
  WidgetTester tester,
  Axis axis,
  bool reverse,
  _Placement placement, {
  double textScale = 1,
}) async {
  final horizontal = axis == Axis.horizontal;
  // Declared rows at scale 1; measured (text-sized) rows when scaled.
  final declared = textScale == 1;
  final taps = <int>[];
  Widget row(int i) => GestureDetector(
    key: ValueKey('row$i'),
    behavior: HitTestBehavior.opaque,
    onTap: () => taps.add(i),
    child: SizedBox(
      width: horizontal && declared ? _extent : null,
      height: !horizontal && declared ? _extent : null,
      child: Text('r$i'),
    ),
  );

  Future<ScrollController> pump(Widget list) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final centered =
        placement == _Placement.beforeCenter ||
        placement == _Placement.atCenter;
    final other = SliverToBoxAdapter(
      key: placement == _Placement.beforeCenter ? _centerKey : null,
      child: SizedBox(
        width: horizontal ? 100 : null,
        height: horizontal ? null : 100,
        child: const Text('other'),
      ),
    );
    final slivers = switch (placement) {
      _Placement.plain || _Placement.shrinkWrap => [list],
      _Placement.beforeCenter => [list, other],
      _Placement.atCenter => [
        other,
        KeyedSubtree(key: _centerKey, child: list),
      ],
    };
    await tester.pumpWidget(
      _scaled(
        textScale,
        testHost(
          slivers,
          controller: controller,
          axis: axis,
          reverse: reverse,
          shrinkWrap: placement == _Placement.shrinkWrap,
          center: centered ? _centerKey : null,
          anchor: centered ? 0.25 : 0,
          width: horizontal ? 400 : 300,
          height: horizontal ? 300 : 400,
        ),
      ),
    );
    return controller;
  }

  Map<int, Rect> rects() => {
    for (var i = 0; i < _count; i++)
      if (find.byKey(ValueKey('row$i')).evaluate().isNotEmpty)
        i: tester.getRect(find.byKey(ValueKey('row$i'))),
  };

  // The list scrolls toward its later rows: backward before the center.
  final scroll = placement == _Placement.beforeCenter ? -300.0 : 300.0;

  var controller = await pump(
    SliverList.builder(itemCount: _count, itemBuilder: (_, i) => row(i)),
  );
  final expectedAtRest = rects();
  controller.jumpTo(scroll);
  await tester.pump();
  final expectedScrolled = rects();
  expect(expectedAtRest, isNotEmpty);

  // A new app: the scroll position does not carry over (PageStorage).
  await tester.pumpWidget(const SizedBox());
  controller = await pump(
    MzSliver.builder(
      itemCount: _count,
      itemExtent: declared ? _extent : null,
      itemBuilder: (_, i) => row(i),
    ),
  );
  _expectSameRects(tester, rects(), expectedAtRest, 'at rest');
  controller.jumpTo(scroll);
  await tester.pump();
  final scrolled = rects();
  _expectSameRects(tester, scrolled, expectedScrolled, 'scrolled');

  // A tap lands on the row painted under it.
  final viewport =
      Offset.zero & (horizontal ? const Size(400, 300) : const Size(300, 400));
  final target = scrolled.entries.firstWhere(
    (e) => viewport.contains(e.value.center),
  );
  await tester.tapAt(target.value.center);
  expect(taps, [target.key]);

  // A far row is revealed whole inside the viewport.
  const far = 45;
  final state = tester.state<MzSliverState>(find.byType(MzSliver));
  var landed = false;
  unawaited(state.revealIndex(far).then((_) => landed = true));
  await tester.pumpAndSettle();
  expect(landed, isTrue);
  final revealed = tester.getRect(find.byKey(const ValueKey('row$far')));
  expect(
    viewport.inflate(0.01).intersect(revealed),
    _rectMoreOrLess(revealed),
    reason: 'row $far revealed at $revealed in $viewport',
  );
  expect(tester.takeException(), isNull);
}

void _expectSameRects(
  WidgetTester tester,
  Map<int, Rect> actual,
  Map<int, Rect> expected,
  String when,
) {
  // Rows SliverList built may lie partly in the cache area MzSliver
  // treats alike; compare the rows both built.
  final viewport = Offset.zero & tester.getSize(find.byType(CustomScrollView));
  final common = actual.keys.toSet().intersection(expected.keys.toSet());
  expect(common, isNotEmpty, reason: when);
  for (final i in common) {
    expect(actual[i], _rectMoreOrLess(expected[i]!), reason: 'row $i $when');
  }
  // Every row SliverList shows in the viewport, MzSliver shows too.
  final visible = expected.entries
      .where((e) => e.value.overlaps(viewport))
      .map((e) => e.key);
  expect(actual.keys, containsAll(visible), reason: when);
}

Matcher _rectMoreOrLess(Rect r) => predicate<Rect>(
  (a) =>
      (a.left - r.left).abs() < 0.01 &&
      (a.top - r.top).abs() < 0.01 &&
      (a.right - r.right).abs() < 0.01 &&
      (a.bottom - r.bottom).abs() < 0.01,
  'a rect close to $r',
);

// ---- sections matrix ----

const _red = Color(0xffff0000);
const _blue = Color(0xff0000ff);
const _green = Color(0xff00ff00);

typedef _Item = ({String id, TestRowKind kind, String? parent, double h});

_Item _hd(String id, double h, [String? parent]) =>
    (id: id, kind: TestRowKind.header, parent: parent, h: h);

_Item _it(String id, String? parent, [double h = 40]) =>
    (id: id, kind: TestRowKind.item, parent: parent, h: h);

_Item _ft(String id, String parent, double h) =>
    (id: id, kind: TestRowKind.footer, parent: parent, h: h);

/// Item data: rows show their id.
TestRowsDelegate _data(
  List<_Item> items, {
  bool slow = false,
  Axis axis = Axis.vertical,
}) {
  Widget box(int i, String text) => axis == Axis.vertical
      ? SizedBox(height: items[i].h, child: Text(text))
      : SizedBox(width: items[i].h, child: Text(text));
  return testIndexed(
    itemCount: items.length,
    idAt: (i) => items[i].id,
    kindAt: (i) => items[i].kind,
    sectionIdAt: (i) => items[i].parent,
    extentAt: (i) => items[i].h,
    itemBuilder: (_, i) =>
        slow ? _Slow(box(i, items[i].id)) : box(i, items[i].id),
  );
}

/// Placeholders of [items] for mount pacing: they show `p:<id>`.
IndexedWidgetBuilder _placeholders(List<_Item> items) =>
    (_, i) => SizedBox(height: items[i].h, child: Text('p:${items[i].id}'));

/// Takes 1 ms of fake mount time while building.
class _Slow extends StatelessWidget {
  const _Slow(this.child);
  final Widget child;
  @override
  Widget build(BuildContext context) {
    FakeMountClock.spend(1000);
    return child;
  }
}

/// A list in a viewport [height] tall (full screen when null).
Widget _host(
  TestRowsDelegate data, {
  MzSliverLayout layout = const MzListLayout(),
  ScrollController? controller,
  double? height,
  GlobalKey<MzSliverState>? list,
  Color? Function(String)? background,
  double? cacheExtent,
  bool anchoring = false,
  bool progressive = false,
  IndexedWidgetBuilder? placeholderBuilder,
  Axis axis = Axis.vertical,
  TextDirection direction = TextDirection.ltr,
}) {
  Widget view = CustomScrollView(
    controller: controller,
    scrollDirection: axis,
    scrollCacheExtent: cacheExtent == null
        ? null
        : rendering.ScrollCacheExtent.pixels(cacheExtent),
    slivers: [
      MzSliver(
        key: list,
        delegate: data,
        layout: layout,
        sectionDecoration: _fills(background, (i) => data.itemAt(i).id),
        scrollAnchoring: anchoring,
        pacing: MzMountPacing(
          progressiveMounting: progressive,
          placeholderBuilder: placeholderBuilder,
        ),
      ),
    ],
  );
  if (height != null) {
    view = Center(
      child: SizedBox(height: height, child: view),
    );
  }
  return MaterialApp(
    home: Directionality(textDirection: direction, child: view),
  );
}

/// Natural list offsets (no spacing or padding) and the total extent.
(List<double>, double) _listOffsets(List<_Item> items) {
  final offsets = <double>[];
  var y = 0.0;
  for (final item in items) {
    offsets.add(y);
    y += item.h;
  }
  return (offsets, y);
}

Finder _box(String text) =>
    find.ancestor(of: find.text(text), matching: find.byType(SizedBox)).first;

/// Rect of the item showing [text], relative to the scroll view.
Rect _rect(WidgetTester tester, String text) => tester
    .getRect(_box(text))
    .shift(-tester.getTopLeft(find.byType(CustomScrollView)));

double _top(WidgetTester tester, String text) => _rect(tester, text).top;

void _expectRect(Rect actual, Rect expected, String reason) {
  expect(actual.left, moreOrLessEquals(expected.left), reason: '$reason l');
  expect(actual.top, moreOrLessEquals(expected.top), reason: '$reason t');
  expect(actual.right, moreOrLessEquals(expected.right), reason: '$reason r');
  expect(actual.bottom, moreOrLessEquals(expected.bottom), reason: '$reason b');
}

Future<void> _jump(
  WidgetTester tester,
  ScrollController controller,
  double offset,
) async {
  controller.jumpTo(offset);
  await tester.pump();
}

RenderObject _sliver(WidgetTester tester) =>
    tester.renderObject(find.byType(MzSliver));

/// Expected pinned headers (id → top) at [scroll], by the pin rules: a
/// header pins once it reaches the chain of shallower pinned headers, and
/// the next header at its depth or shallower pushes it up.
Map<String, double> _expectedChain(
  List<_Item> items,
  List<double> offsets,
  double total,
  double scroll,
) {
  final index = {for (var i = 0; i < items.length; i++) items[i].id: i};
  final depth = <int, int>{};
  final headers = <int>[];
  for (var i = 0; i < items.length; i++) {
    if (items[i].kind != TestRowKind.header) continue;
    final parent = items[i].parent;
    depth[i] = parent == null ? 0 : depth[index[parent]!]! + 1;
    headers.add(i);
  }
  final active = <int>[];
  for (final i in headers) {
    final d = depth[i]!;
    // A nested header pins only below its own (pinned) parent.
    if (d > active.length ||
        (d > 0 && items[active[d - 1]].id != items[i].parent)) {
      continue;
    }
    var stacked = 0.0;
    for (var k = 0; k < d; k++) {
      stacked += items[active[k]].h;
    }
    if (offsets[i] <= scroll + stacked) {
      active
        ..length = d
        ..add(i);
    }
  }
  final tops = <String, double>{};
  var stacked = 0.0;
  for (final i in active) {
    final d = depth[i]!;
    var boundary = total;
    for (final j in headers) {
      if (j > i && depth[j]! <= d) {
        boundary = offsets[j];
        break;
      }
    }
    final pushed = boundary - scroll - items[i].h;
    tops[items[i].id] = pushed < stacked ? pushed : stacked;
    stacked += items[i].h;
  }
  return tops;
}

// ---------------------------------------------------------------------------
// 1. Three nested levels with footers.
// ---------------------------------------------------------------------------

/// Region (header 40, footer 24) → country (30, 16) → city (20, 12) → 20
/// items of 40.
List<_Item> _geography() => [
  for (var r = 0; r < 2; r++) ...[
    _hd('R$r', 40),
    for (var c = 0; c < 2; c++) ...[
      _hd('R$r.C$c', 30, 'R$r'),
      for (var t = 0; t < 2; t++) ...[
        _hd('R$r.C$c.T$t', 20, 'R$r.C$c'),
        for (var k = 0; k < 20; k++) _it('R$r.C$c.T$t.i$k', 'R$r.C$c.T$t'),
        _ft('R$r.C$c.T$t/f', 'R$r.C$c.T$t', 12),
      ],
      _ft('R$r.C$c/f', 'R$r.C$c', 16),
    ],
    _ft('R$r/f', 'R$r', 24),
  ],
];

// ---------------------------------------------------------------------------
// 2. Empty sections.
// ---------------------------------------------------------------------------

/// A 0-30, a0-a14 30-630, A/f 630-650, E 650-680, E/f 680-700, B 700-730,
/// b0-b14 730-1330, B/f 1330-1350, Z 1350-1380 (, Z/f 1380-1400).
List<_Item> _emptySections({required bool lastFooter}) => [
  _hd('A', 30),
  for (var k = 0; k < 15; k++) _it('a$k', 'A'),
  _ft('A/f', 'A', 20),
  _hd('E', 30),
  _ft('E/f', 'E', 20),
  _hd('B', 30),
  for (var k = 0; k < 15; k++) _it('b$k', 'B'),
  _ft('B/f', 'B', 20),
  _hd('Z', 30),
  if (lastFooter) _ft('Z/f', 'Z', 20),
];

// ---------------------------------------------------------------------------
// 3. Masonry reference.
// ---------------------------------------------------------------------------

/// Masonry placement with full-width headers: shortest column first (ties
/// to the lowest), each section restarting below its tallest column.
Map<String, Rect> _masonryRects(List<_Item> items, int columns, double width) {
  final rects = <String, Rect>{};
  final columnWidth = width / columns;
  final bottoms = List<double>.filled(columns, 0);
  var y = 0.0;
  var inRun = false;
  for (final item in items) {
    if (item.kind != TestRowKind.item) {
      if (inRun) {
        y = bottoms.reduce((a, b) => a > b ? a : b);
        inRun = false;
      }
      rects[item.id] = Rect.fromLTWH(0, y, width, item.h);
      y += item.h;
      continue;
    }
    if (!inRun) {
      bottoms.fillRange(0, columns, y);
      inRun = true;
    }
    var c = 0;
    for (var k = 1; k < columns; k++) {
      if (bottoms[k] < bottoms[c]) c = k;
    }
    rects[item.id] = Rect.fromLTWH(
      c * columnWidth,
      bottoms[c],
      columnWidth,
      item.h,
    );
    bottoms[c] += item.h;
  }
  return rects;
}

// ---------------------------------------------------------------------------
// 8. Scrollbar-style drags.
// ---------------------------------------------------------------------------

Drag _startDrag(ScrollController controller) =>
    controller.position.drag(DragStartDetails(), () {});

void _dragBy(Drag drag, double pixels) => drag.update(
  DragUpdateDetails(
    globalPosition: Offset.zero,
    delta: Offset(0, -pixels),
    primaryDelta: -pixels,
  ),
);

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

void main() {
  group('sliver matrix', () {
    for (final axis in Axis.values) {
      for (final reverse in [false, true]) {
        for (final placement in _Placement.values) {
          testWidgets('${axis.name}, reverse: $reverse, ${placement.name}', (
            tester,
          ) async {
            await _checkParity(tester, axis, reverse, placement);
          });
        }
      }
    }

    group('text scale 2', () {
      for (final axis in Axis.values) {
        for (final reverse in [false, true]) {
          testWidgets('${axis.name}, reverse: $reverse: measured rows match '
              'SliverList', (tester) async {
            await _checkParity(
              tester,
              axis,
              reverse,
              _Placement.plain,
              textScale: 2,
            );
          });
        }
      }

      testWidgets('declared extents stay as declared, measured headers grow', (
        tester,
      ) async {
        await tester.pumpWidget(
          _scaled(
            2,
            testHost(
              [
                MzSliver.builder(
                  itemCount: 30,
                  itemKindBuilder: (i) => i == 0
                      ? const MzSliverItemKind.header(level: 0)
                      : MzSliverItemKind.item,
                  // Rows declare their extent; the header measures.
                  itemExtentBuilder: (i) => i == 0 ? null : _extent,
                  itemBuilder: (_, i) => Text('r$i', key: ValueKey('r$i')),
                ),
              ],
              reverse: true,
              width: 300,
              height: 400,
            ),
          ),
        );
        final header = tester.getRect(find.byKey(const ValueKey('r0')));
        final row = tester.getRect(find.byKey(const ValueKey('r1')));
        // The header's text doubled (14 px font, scaled 2).
        expect(header.height, greaterThan(_extent));
        // The declared row did not: its box is the declared extent.
        final rowBox = tester.renderObject<RenderBox>(
          rowBoundary(find.byKey(const ValueKey('r1'))),
        );
        expect(rowBox.size.height, _extent);
        // Reversed, the header is the bottom row and r1's item sits on it.
        expect(header.bottom, 400);
        final rowTop = rowBox.localToGlobal(Offset.zero).dy;
        expect(rowTop + _extent, moreOrLessEquals(header.top));
        expect(row.top, greaterThanOrEqualTo(rowTop));
      });
    });
  });

  group('sections matrix', () {
    group('three nested levels with footers', () {
      testWidgets('mid-city: headers stack at the top, footers at the bottom', (
        tester,
      ) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          _host(_data(_geography()), controller: controller, height: 400),
        );
        // T0 header at 70, its items 90-890.
        await _jump(tester, controller, 490);
        expect(_top(tester, 'R0'), 0);
        expect(_top(tester, 'R0.C0'), 40);
        expect(_top(tester, 'R0.C0.T0'), 70);
        // Region footer at the very bottom, country above it, city above that.
        expect(_rect(tester, 'R0/f'), const Rect.fromLTWH(0, 376, 800, 24));
        expect(_rect(tester, 'R0.C0/f'), const Rect.fromLTWH(0, 360, 800, 16));
        expect(
          _rect(tester, 'R0.C0.T0/f'),
          const Rect.fromLTWH(0, 348, 800, 12),
        );
        // An item between the chains sits at its natural position.
        expect(_top(tester, 'R0.C0.T0.i10'), 90 + 400 - 490);
      });

      testWidgets('the next city pushes only the city header up', (
        tester,
      ) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          _host(_data(_geography()), controller: controller, height: 400),
        );
        // T1 header at 902 (viewport 80), T0's footer T0/f at 890 (viewport 68):
        // T0 docks flush above T0/f at 68 - 20 = 48 without colliding with it.
        await _jump(tester, controller, 822);
        expect(_top(tester, 'R0'), 0);
        expect(_top(tester, 'R0.C0'), 40);
        expect(_top(tester, 'R0.C0.T0'), 48);
        expect(_top(tester, 'R0.C0.T1'), 80);
        // T0's footer scrolled by naturally; T1's now pins.
        expect(_top(tester, 'R0.C0.T0/f'), 890 - 822);
        expect(_top(tester, 'R0.C0.T1/f'), 348);
        expect(_top(tester, 'R0.C0/f'), 360);
        expect(_top(tester, 'R0/f'), 376);

        await _jump(tester, controller, 840);
        expect(_top(tester, 'R0'), 0);
        expect(_top(tester, 'R0.C0'), 40);
        expect(_top(tester, 'R0.C0.T1'), 70);
      });
    });

    group('empty sections', () {
      for (final lastFooter in [true, false]) {
        final what = lastFooter ? 'with' : 'without';
        testWidgets('layout, pinning and extent ($what a last footer)', (
          tester,
        ) async {
          final items = _emptySections(lastFooter: lastFooter);
          final total = lastFooter ? 1400.0 : 1380.0;
          final controller = ScrollController();
          addTearDown(controller.dispose);
          await tester.pumpWidget(
            _host(_data(items), controller: controller, height: 400),
          );
          expect(controller.position.maxScrollExtent, total - 400);

          // A docks flush above its own footer A/f (630..650 -> -10..10 at 640)
          // at -40..-10 so header and footer never collide.
          await _jump(tester, controller, 640);
          expect(_top(tester, 'A'), -40);
          expect(_top(tester, 'E'), 10);
          expect(_top(tester, 'E/f'), 40);
          expect(_top(tester, 'B'), 60);
          expect(_top(tester, 'B/f'), 380);

          // The empty section's header docks flush above its footer and scrolls
          // off together with it — header and footer never collide.
          await _jump(tester, controller, 665);
          expect(_top(tester, 'E'), -15);
          expect(_top(tester, 'E/f'), 15);
          expect(_top(tester, 'B'), 35);

          await _jump(tester, controller, 690);
          expect(_top(tester, 'E'), -40);
          expect(_top(tester, 'E/f'), -10);
          expect(_top(tester, 'B'), 10);

          await _jump(tester, controller, 700);
          expect(_top(tester, 'B'), 0);

          // Every position on the way to the end lays out cleanly.
          for (var offset = 0.0; offset < total - 400; offset += 37) {
            await _jump(tester, controller, offset);
            expect(tester.takeException(), isNull, reason: 'at $offset');
          }
          await _jump(tester, controller, total - 400);
          expect(tester.takeException(), isNull);
          expect(controller.offset, total - 400);
          expect(_top(tester, 'B'), 0);
          if (lastFooter) {
            expect(_top(tester, 'B/f'), 330);
            expect(_rect(tester, 'Z'), const Rect.fromLTWH(0, 350, 800, 30));
            expect(_rect(tester, 'Z/f'), const Rect.fromLTWH(0, 380, 800, 20));
          } else {
            expect(_top(tester, 'B/f'), 350);
            expect(_rect(tester, 'Z'), const Rect.fromLTWH(0, 370, 800, 30));
          }
        });
      }
    });

    group('sections in two-dimensional layouts', () {
      /// Three sections of a 40 header and 29 items in a 3 x 50 grid: each
      /// spans 40 + 10 rows = 540.
      final gridItems = [
        for (var s = 0; s < 3; s++) ...[
          _hd('H$s', 40),
          for (var k = 0; k < 29; k++) _it('H$s.i$k', 'H$s', 50),
        ],
      ];
      const grid = MzGridLayout(
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          mainAxisExtent: 50,
        ),
      );
      Rect gridCell(int section, int k, double scroll) => Rect.fromLTWH(
        (k % 3) * 800 / 3,
        540.0 * section + 40 + 50 * (k ~/ 3) - scroll,
        800 / 3,
        50,
      );

      testWidgets('grid: headers span the width, the grid restarts below '
          'each, and headers pin', (tester) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          _host(
            _data(gridItems),
            layout: grid,
            controller: controller,
            height: 400,
          ),
        );
        expect(_rect(tester, 'H0'), const Rect.fromLTWH(0, 0, 800, 40));
        for (var k = 0; k < 6; k++) {
          _expectRect(_rect(tester, 'H0.i$k'), gridCell(0, k, 0), 'H0.i$k');
        }

        await _jump(tester, controller, 300);
        expect(_rect(tester, 'H0'), const Rect.fromLTWH(0, 0, 800, 40));
        // The short last row of H0, then H1 and its first row from column 0.
        for (final k in [27, 28]) {
          _expectRect(_rect(tester, 'H0.i$k'), gridCell(0, k, 300), 'H0.i$k');
        }
        expect(_rect(tester, 'H1'), const Rect.fromLTWH(0, 240, 800, 40));
        for (var k = 0; k < 3; k++) {
          _expectRect(_rect(tester, 'H1.i$k'), gridCell(1, k, 300), 'H1.i$k');
        }

        await _jump(tester, controller, 520);
        expect(_top(tester, 'H0'), -20);
        expect(_top(tester, 'H1'), 20);

        await _jump(tester, controller, 600);
        expect(_rect(tester, 'H1'), const Rect.fromLTWH(0, 0, 800, 40));
        _expectRect(_rect(tester, 'H1.i3'), gridCell(1, 3, 600), 'H1.i3');
      });

      testWidgets('masonry: headers span the width, columns restart below '
          'the tallest one, and headers pin', (tester) async {
        double heightOf(int k) => 40.0 + (k * 37) % 120;
        final items = [
          for (var s = 0; s < 3; s++) ...[
            _hd('M$s', 40),
            for (var k = 0; k < 20; k++) _it('M$s.i$k', 'M$s', heightOf(k + s)),
          ],
        ];
        final expected = _masonryRects(items, 2, 800);
        final headerTops = [for (var s = 0; s < 3; s++) expected['M$s']!.top];
        final total = expected.values
            .map((r) => r.bottom)
            .reduce((a, b) => a > b ? a : b);
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          _host(
            _data(items),
            layout: const MzMasonryLayout(
              gridDelegate: MzMasonryGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
              ),
            ),
            controller: controller,
            height: 400,
          ),
        );
        expect(controller.position.maxScrollExtent, total - 400);
        final scrolls = [
          0.0,
          headerTops[1] - 200,
          headerTops[1] - 20,
          headerTops[1] + 150,
          headerTops[2] - 10,
          total - 400,
        ];
        for (final scroll in scrolls) {
          await _jump(tester, controller, scroll);
          // The section in view owns the pinned header.
          var active = 0;
          for (var s = 0; s < 3; s++) {
            if (headerTops[s] <= scroll) active = s;
          }
          final next = active + 1 < 3 ? headerTops[active + 1] : total;
          final pinnedTop = next - scroll - 40 < 0 ? next - scroll - 40 : 0.0;
          expect(
            _rect(tester, 'M$active'),
            Rect.fromLTWH(0, pinnedTop, 800, 40),
            reason: 'M$active at $scroll',
          );
          for (final MapEntry(key: id, value: rect) in expected.entries) {
            if (id == 'M$active') continue;
            final shifted = rect.shift(Offset(0, -scroll));
            if (shifted.bottom <= 0 || shifted.top >= 400) continue;
            _expectRect(_rect(tester, id), shifted, '$id at $scroll');
          }
        }
      });
    });

    group('section backgrounds in two-dimensional layouts', () {
      // outer 0-30, inner 30-60, inner's items 60-160, next 160-190, its
      // items to 290 (grid) or 260 (masonry).
      List<_Item> nested(List<double> innerItems, List<double> nextItems) => [
        _hd('outer', 30),
        _hd('inner', 30, 'outer'),
        for (var k = 0; k < innerItems.length; k++)
          _it('in$k', 'inner', innerItems[k]),
        _hd('next', 30),
        for (var k = 0; k < nextItems.length; k++)
          _it('nx$k', 'next', nextItems[k]),
      ];
      Color? colours(String id) => switch (id) {
        'outer' => _blue,
        'inner' => _green,
        'next' => _red,
        _ => null,
      };

      testWidgets('grid: each background spans header to last row, nested '
          'over parent', (tester) async {
        await tester.pumpWidget(
          _host(
            _data(nested([50, 50, 50, 50], [50, 50, 50])),
            layout: const MzGridLayout(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisExtent: 50,
              ),
            ),
            background: colours,
          ),
        );
        expect(_rect(tester, 'next'), const Rect.fromLTWH(0, 160, 800, 30));
        expect(
          _sliver(tester),
          paints
            ..rect(rect: const Rect.fromLTRB(0, 0, 800, 160), color: _blue)
            ..rect(rect: const Rect.fromLTRB(0, 160, 800, 290), color: _red)
            ..rect(rect: const Rect.fromLTRB(0, 30, 800, 160), color: _green),
        );
      });

      testWidgets('masonry: each background spans header to the tallest '
          'column, nested over parent', (tester) async {
        // inner: col 0 60-160, col 1 60-110 and 120-140 (spacing 10).
        // next: col 0 190-260, col 1 190-220.
        await tester.pumpWidget(
          _host(
            _data(nested([100, 50, 20], [70, 30])),
            layout: const MzMasonryLayout(
              gridDelegate: MzMasonryGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
              ),
              mainAxisSpacing: 10,
            ),
            background: colours,
          ),
        );
        expect(_rect(tester, 'in2'), const Rect.fromLTWH(400, 120, 400, 20));
        expect(_rect(tester, 'next'), const Rect.fromLTWH(0, 160, 800, 30));
        expect(
          _sliver(tester),
          paints
            ..rect(rect: const Rect.fromLTRB(0, 0, 800, 160), color: _blue)
            ..rect(rect: const Rect.fromLTRB(0, 160, 800, 260), color: _red)
            ..rect(rect: const Rect.fromLTRB(0, 30, 800, 160), color: _green),
        );
      });

      // Dividers belong to MzListLayout only (the paint pass matches
      // `MzListLayout(:divider?)`); grids and masonry have no divider and
      // paint none, even when swapped in under the same data.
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
        testWidgets('swapping a divided list to $name paints no dividers', (
          tester,
        ) async {
          final data = _data([
            _hd('h', 30),
            for (var k = 0; k < 6; k++) _it('r$k', 'h'),
          ]);
          await tester.pumpWidget(
            _host(
              data,
              layout: const MzListLayout(
                spacing: 4,
                divider: MzSliverDivider(color: _red, thickness: 2),
              ),
            ),
          );
          // h 0-30, r0 30-70, gap 70-74.
          expect(
            _sliver(tester),
            paints
              ..rect(rect: const Rect.fromLTRB(0, 71, 800, 73), color: _red),
          );
          await tester.pumpWidget(_host(data, layout: layout));
          expect(_sliver(tester), isNot(paints..rect(color: _red)));
        });
      }
    });

    group('revealIndex with pinned footers', () {
      // R 0-40, C 40-70, i0.. from 70 (item k + 2), C/f 20, R/f 25.
      final items = [
        _hd('R', 40),
        _hd('C', 30, 'R'),
        for (var k = 0; k < 1000; k++) _it('i$k', 'C'),
        _ft('C/f', 'C', 20),
        _ft('R/f', 'R', 25),
      ];

      Future<(GlobalKey<MzSliverState>, ScrollController)> pump(
        WidgetTester tester,
      ) async {
        final list = GlobalKey<MzSliverState>();
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          _host(_data(items), list: list, controller: controller),
        );
        return (list, controller);
      }

      void expectBetweenChains(WidgetTester tester, String id) {
        final rect = _rect(tester, id);
        expect(rect.top, greaterThanOrEqualTo(70), reason: id);
        expect(rect.bottom, lessThanOrEqualTo(_top(tester, 'C/f')), reason: id);
        expect(_top(tester, 'C/f'), 555);
        expect(_top(tester, 'R/f'), 575);
      }

      testWidgets('alignment 0 lands just below the header chain', (
        tester,
      ) async {
        final (list, _) = await pump(tester);
        unawaited(list.currentState!.revealIndex(302, alignment: 0));
        await tester.pump();
        expect(_top(tester, 'i300'), 70);
        expectBetweenChains(tester, 'i300');
      });

      testWidgets('alignment 0.5 centres between the chains', (tester) async {
        final (list, _) = await pump(tester);
        unawaited(list.currentState!.revealIndex(302, alignment: 0.5));
        await tester.pump();
        // Band 70..555 holds a 40 item with 445 to spare.
        expect(_top(tester, 'i300'), 70 + 445 / 2);
        expectBetweenChains(tester, 'i300');
      });

      testWidgets('alignment null stops above the footer chain, then below '
          'the header chain', (tester) async {
        final (list, controller) = await pump(tester);
        unawaited(list.currentState!.revealIndex(302));
        await tester.pump();
        expect(_rect(tester, 'i300').bottom, 555);
        expectBetweenChains(tester, 'i300');

        // i288 (top 35) is half under the header chain.
        expect(_top(tester, 'i288'), 35);
        unawaited(list.currentState!.revealIndex(290));
        await tester.pump();
        expect(_top(tester, 'i288'), 70);
        expectBetweenChains(tester, 'i288');

        // Already between the chains: no scroll.
        final offset = controller.offset;
        unawaited(list.currentState!.revealIndex(297));
        await tester.pump();
        expect(controller.offset, offset);
      });
    });

    group('scroll anchoring', () {
      for (final direction in TextDirection.values) {
        testWidgets('horizontal ${direction.name} list keeps the anchor at the '
            'same x when inserting before it', (tester) async {
          var ids = [for (var k = 0; k < 100; k++) 'i$k'];
          final controller = ScrollController();
          addTearDown(controller.dispose);
          Widget build() => _host(
            _data([for (final id in ids) _it(id, null)], axis: Axis.horizontal),
            controller: controller,
            axis: Axis.horizontal,
            direction: direction,
            anchoring: true,
          );
          await tester.pumpWidget(build());
          await _jump(tester, controller, 2000);
          final before = _rect(tester, 'i55').left;
          // i55 sits 200 px from the leading edge (mirrored in RTL).
          expect(before, direction == TextDirection.ltr ? 200 : 800 - 200 - 40);
          ids = [for (var k = 0; k < 10; k++) 'n$k', ...ids];
          await tester.pumpWidget(build());
          await tester.pump();
          expect(_rect(tester, 'i55').left, before);
          expect(controller.offset, 2400);
        });
      }

      testWidgets('progressiveMounting with slow rows keeps the anchor still '
          'while rows are placeholders', (tester) async {
        var ids = [for (var k = 0; k < 200; k++) 'i$k'];
        final controller = ScrollController();
        addTearDown(controller.dispose);
        Widget build() => _host(
          _data([for (final id in ids) _it(id, null)], slow: true),
          placeholderBuilder: _placeholders([
            for (final id in ids) _it(id, null),
          ]),
          controller: controller,
          cacheExtent: 0,
          anchoring: true,
          progressive: true,
        );
        await tester.pumpWidget(build());
        await _jump(tester, controller, 2000);
        // Less than a viewport: the newly visible rows are paced.
        await _jump(tester, controller, 2300);
        final pending = find.textContaining('p:');
        expect(pending, findsWidgets);
        final placeholder = tester.widget<Text>(pending.last).data!;
        final placeholderTop = _top(tester, placeholder);
        expect(_top(tester, 'i60'), 100);

        ids = [for (var k = 0; k < 10; k++) 'n$k', ...ids];
        await tester.pumpWidget(build());
        expect(controller.offset, 2700);
        expect(_top(tester, 'i60'), 100);
        final id = placeholder.substring(2);
        final shown = find.text(placeholder).evaluate().isNotEmpty
            ? placeholder
            : id;
        expect(_top(tester, shown), placeholderTop);

        for (var f = 0; f < 60 && pending.evaluate().isNotEmpty; f++) {
          await tester.pump();
          expect(_top(tester, 'i60'), 100, reason: 'frame $f');
        }
        expect(pending, findsNothing);
        expect(_top(tester, id), placeholderTop);
        expect(controller.offset, 2700);
      });
    });

    testWidgets('scrollbar drags pin the right real headers and settle into '
        'real rows', (tester) async {
      final items = [
        for (var r = 0; r < 20; r++) ...[
          _hd('R$r', 40),
          for (var c = 0; c < 5; c++) ...[
            _hd('R$r.C$c', 30, 'R$r'),
            for (var k = 0; k < 100; k++) _it('R$r.C$c.i$k', 'R$r.C$c'),
          ],
        ],
      ];
      final (offsets, total) = _listOffsets(items);
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _host(
          _data(items),
          placeholderBuilder: _placeholders(items),
          controller: controller,
          height: 400,
          cacheExtent: 200,
        ),
      );

      void expectChain(String when) {
        final scroll = controller.offset;
        final chain = _expectedChain(items, offsets, total, scroll);
        expect(chain, hasLength(2), reason: when);
        for (final MapEntry(key: id, value: top) in chain.entries) {
          expect(find.text('p:$id'), findsNothing, reason: '$id $when');
          expect(_top(tester, id), top, reason: '$id $when at $scroll');
        }
      }

      final drag = _startDrag(controller);
      for (final pixels in [200000.0, 37013.0, -91234.0]) {
        _dragBy(drag, pixels);
        await tester.pump(const Duration(milliseconds: 16));
        // A jump frame: visible rows are placeholders, headers are real.
        expect(find.textContaining('p:'), findsWidgets, reason: 'jump $pixels');
        expectChain('after jump $pixels');
      }
      drag.end(DragEndDetails(primaryVelocity: 0));
      for (var f = 0; f < 60; f++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expectChain('settled');
      expect(find.textContaining('p:'), findsNothing);
      final scroll = controller.offset;
      for (var i = 0; i < items.length; i++) {
        if (offsets[i] + items[i].h <= scroll || offsets[i] >= scroll + 400) {
          continue;
        }
        expect(find.text(items[i].id), findsOneWidget, reason: items[i].id);
      }
      expect(tester.takeException(), isNull);
    });
  });
}
