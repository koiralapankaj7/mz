// ignore_for_file: cascade_invocations

import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';

import '../support/test_rows.dart';

typedef _Item = ({String id, TestRowKind kind, String? section, double h});

typedef _ItemLayout = (double, double, double, double);

const _red = Color(0xffff0000);
const _blue = Color(0xff0000ff);

_Item _header(String id, [double h = 30]) =>
    (id: id, kind: TestRowKind.header, section: null, h: h);

_Item _item(String id, String? section, [double h = 40]) =>
    (id: id, kind: TestRowKind.item, section: section, h: h);

/// Two sections whose last item is a plain item, so edits at the end of the
/// list touch the final run directly.
List<_Item> _sectionedItems({int first = 7, int second = 8}) => [
  _header('a'),
  for (var i = 0; i < first; i++) _item('a$i', 'a', 20.0 + i * 3),
  _header('b', 26),
  for (var i = 0; i < second; i++) _item('b$i', 'b', 24.0 + i * 5),
];

MzSliverChildDelegate _data(List<_Item> items, {bool declare = true}) {
  final frozen = List.of(items);
  return testIndexed(
    itemCount: frozen.length,
    idAt: (i) => frozen[i].id,
    kindAt: (i) => frozen[i].kind,
    sectionIdAt: (i) => frozen[i].section,
    extentAt: declare ? (i) => frozen[i].h : null,
    itemBuilder: (_, i) =>
        SizedBox(height: frozen[i].h, child: Text(frozen[i].id)),
    dataVersion: frozen,
  );
}

Widget _host(
  MzSliverChildDelegate data,
  MzSliverLayout layout, {
  Key? key,
  ScrollController? controller,
  TextDirection direction = TextDirection.ltr,
  double width = 800,
}) => Directionality(
  textDirection: direction,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: width,
        height: 600,
        child: CustomScrollView(
          controller: controller,
          slivers: [MzSliver(key: key, delegate: data, layout: layout)],
        ),
      ),
    ),
  ),
);

RenderMzSliver _sliver(WidgetTester tester, [Finder? finder]) =>
    tester.renderObject(finder ?? find.byType(MzSliver));

_ItemLayout _itemLayout(WidgetTester tester, int i, [Finder? finder]) =>
    _sliver(tester, finder).debugItemLayout(i);

Rect _rect(WidgetTester tester, String id) => tester.getRect(
  find.ancestor(of: find.text(id), matching: find.byType(SizedBox)).first,
);

/// Expected grid placement: pinned items full width; items take the
/// delegate's geometry for their index within the run, inside [padding].
List<_ItemLayout> _expectedGrid(
  List<_Item> items,
  SliverGridLayout grid,
  EdgeInsets padding,
  double crossExtent,
) {
  final result = <_ItemLayout>[];
  var top = 0.0;
  var inRun = 0;
  var maxBottom = 0.0;
  for (final item in items) {
    if (item.kind != TestRowKind.item) {
      if (inRun > 0) {
        top += maxBottom + padding.bottom;
        inRun = 0;
        maxBottom = 0;
      }
      result.add((top, item.h, 0, crossExtent));
      top += item.h;
      continue;
    }
    if (inRun == 0) top += padding.top;
    final g = grid.getGeometryForChildIndex(inRun++);
    result.add((
      top + g.scrollOffset,
      g.mainAxisExtent,
      padding.left + g.crossAxisOffset,
      g.crossAxisExtent,
    ));
    maxBottom = math.max(maxBottom, g.scrollOffset + g.mainAxisExtent);
  }
  return result;
}

void _expectLayouts(
  WidgetTester tester,
  List<_Item> items,
  List<_ItemLayout> expected,
) {
  for (var i = 0; i < items.length; i++) {
    final actual = _itemLayout(tester, i);
    final reason = 'item $i (${items[i].id})';
    expect(actual.$1, closeTo(expected[i].$1, 1e-6), reason: reason);
    expect(actual.$2, closeTo(expected[i].$2, 1e-6), reason: reason);
    expect(actual.$3, closeTo(expected[i].$3, 1e-6), reason: reason);
    expect(actual.$4, closeTo(expected[i].$4, 1e-6), reason: reason);
  }
}

/// A non-regular grid: two columns whose rows alternate between 30 and 50
/// main-axis extent.
class _AlternatingRowsDelegate extends SliverGridDelegate {
  const _AlternatingRowsDelegate();

  @override
  SliverGridLayout getLayout(SliverConstraints constraints) =>
      _AlternatingRowsLayout(constraints.crossAxisExtent / 2);

  @override
  bool shouldRelayout(SliverGridDelegate oldDelegate) => false;
}

class _AlternatingRowsLayout extends SliverGridLayout {
  const _AlternatingRowsLayout(this.columnWidth);

  final double columnWidth;

  static double _rowExtent(int row) => row.isEven ? 30 : 50;

  static double _rowTop(int row) => (row ~/ 2) * 80.0 + (row.isOdd ? 30 : 0);

  @override
  SliverGridGeometry getGeometryForChildIndex(int index) {
    final row = index ~/ 2;
    return SliverGridGeometry(
      scrollOffset: _rowTop(row),
      crossAxisOffset: (index % 2) * columnWidth,
      mainAxisExtent: _rowExtent(row),
      crossAxisExtent: columnWidth,
    );
  }

  @override
  double computeMaxScrollOffset(int childCount) {
    if (childCount == 0) return 0;
    final row = (childCount - 1) ~/ 2;
    return _rowTop(row) + _rowExtent(row);
  }

  @override
  int getMinChildIndexForScrollOffset(double scrollOffset) =>
      math.max(0, (scrollOffset ~/ 80) * 4);

  @override
  int getMaxChildIndexForScrollOffset(double scrollOffset) =>
      (scrollOffset ~/ 80) * 4 + 3;
}

/// Reference masonry flow over the renderer's final extents.
List<(double, double)> _expectedMasonry(
  List<_Item> items,
  List<double> heights, {
  required int columns,
  required double width,
  required double mainSpacing,
  required double crossSpacing,
  required EdgeInsets padding,
}) {
  final columnWidth =
      (width - padding.horizontal - crossSpacing * (columns - 1)) / columns;
  final bottoms = List<double>.filled(columns, 0);
  final result = <(double, double)>[];
  var y = 0.0;
  var inRun = false;
  double runEnd() => bottoms.reduce(math.max) - mainSpacing + padding.bottom;
  for (var i = 0; i < items.length; i++) {
    if (items[i].kind != TestRowKind.item) {
      if (inRun) {
        y = runEnd();
        inRun = false;
      }
      result.add((y, 0));
      y += heights[i];
      continue;
    }
    if (!inRun) {
      bottoms.fillRange(0, columns, y + padding.top);
      inRun = true;
    }
    var c = 0;
    for (var k = 1; k < columns; k++) {
      if (bottoms[k] < bottoms[c]) c = k;
    }
    result.add((bottoms[c], padding.left + c * (columnWidth + crossSpacing)));
    bottoms[c] += heights[i] + mainSpacing;
  }
  return result;
}

/// Hosts the edited list next to a fresh list of the same items.
class _SpliceHarness {
  _SpliceHarness(this.tester, this.layout);

  final WidgetTester tester;
  final MzSliverLayout layout;
  List<_Item> items = _sectionedItems();
  final _edited = GlobalKey();
  // The fresh list mounts anew each pump.
  Key _fresh = const ValueKey(0);
  var _pumps = 0;
  var _next = 0;

  Widget _list(Key key, MzSliverChildDelegate data) => SizedBox(
    width: 300,
    child: CustomScrollView(
      slivers: [MzSliver(key: key, delegate: data, layout: layout)],
    ),
  );

  Future<void> pump() {
    _fresh = ValueKey(++_pumps);
    return tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Row(
          children: [_list(_edited, _data(items)), _list(_fresh, _data(items))],
        ),
      ),
    );
  }

  Future<void> start() => pump();

  void insertAtEnd(int count, String section) {
    final added = [
      for (var i = 0; i < count; i++) _item('new${_next++}', section, 33),
    ];
    items.addAll(added);
  }

  void removeFromEnd(int count) {
    final start = items.length - count;
    items.removeRange(start, items.length);
  }

  void expectMatchesFullLayout() {
    final edited = _sliver(tester, find.byKey(_edited));
    final fresh = _sliver(tester, find.byKey(_fresh));
    expect(edited.debugTotalExtent, closeTo(fresh.debugTotalExtent, 1e-6));
    for (var i = 0; i < items.length; i++) {
      final a = edited.debugItemLayout(i);
      final b = fresh.debugItemLayout(i);
      final reason = 'item $i (${items[i].id})';
      expect(a.$1, closeTo(b.$1, 1e-6), reason: reason);
      expect(a.$2, closeTo(b.$2, 1e-6), reason: reason);
      expect(a.$3, closeTo(b.$3, 1e-6), reason: reason);
      expect(a.$4, closeTo(b.$4, 1e-6), reason: reason);
    }
  }
}

void main() {
  group('MzSliverDivider', () {
    test('equality and hash cover every field', () {
      const base = MzSliverDivider(
        color: _red,
        thickness: 2,
        indent: 3,
        endIndent: 4,
      );
      // Not const, so the instance is distinct from base.
      final same = MzSliverDivider(
        color: Color(_red.toARGB32()),
        thickness: 2,
        indent: 3,
        endIndent: 4,
      );
      expect(identical(base, same), isFalse);
      expect(same, base);
      expect(same.hashCode, base.hashCode);
      const variants = [
        MzSliverDivider(color: _blue, thickness: 2, indent: 3, endIndent: 4),
        MzSliverDivider(color: _red, indent: 3, endIndent: 4),
        MzSliverDivider(color: _red, thickness: 2, endIndent: 4),
        MzSliverDivider(color: _red, thickness: 2, indent: 3),
      ];
      for (final variant in variants) {
        expect(variant, isNot(base));
      }
      // ignore: unrelated_type_equality_checks, the operator accepts Object.
      expect(base == _red, isFalse);
    });
  });

  group('MzListLayout.shouldRelayout', () {
    test('ignores divider changes and reports geometry changes', () {
      const plain = MzListLayout(spacing: 4);
      expect(
        const MzListLayout(
          spacing: 4,
          divider: MzSliverDivider(color: _red),
        ).shouldRelayout(plain),
        isFalse,
      );
      expect(const MzListLayout(spacing: 5).shouldRelayout(plain), isTrue);
      expect(
        const MzListLayout(
          spacing: 4,
          padding: EdgeInsets.all(1),
        ).shouldRelayout(plain),
        isTrue,
      );
      expect(
        const MzListLayout(
          spacing: 4,
          estimatedItemExtent: 30,
        ).shouldRelayout(plain),
        isTrue,
      );
    });

    testWidgets('a divider swap repaints without a full layout', (
      tester,
    ) async {
      final data = _data(_sectionedItems());
      await tester.pumpWidget(
        _host(
          data,
          const MzListLayout(spacing: 4, divider: MzSliverDivider(color: _red)),
        ),
      );
      final before = _sliver(tester).debugFullLayouts;
      final initial = _itemLayout(tester, 3);

      await tester.pumpWidget(
        _host(
          data,
          const MzListLayout(
            spacing: 4,
            divider: MzSliverDivider(color: _blue),
          ),
        ),
      );
      expect(_sliver(tester).debugFullLayouts, before);
      expect(_itemLayout(tester, 3), initial);
      expect(_sliver(tester), paints..rect(color: _blue));
      expect(_sliver(tester), isNot(paints..rect(color: _red)));

      await tester.pumpWidget(_host(data, const MzListLayout(spacing: 6)));
      expect(_sliver(tester).debugFullLayouts, before + 1);
    });
  });

  group('MzMasonryLayout', () {
    test('shouldRelayout reports each geometry field', () {
      const base = MzMasonryLayout(
        gridDelegate: MzMasonryGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
        ),
        mainAxisSpacing: 4,
        crossAxisSpacing: 6,
        estimatedItemExtent: 80,
        padding: EdgeInsets.all(2),
      );
      expect(
        const MzMasonryLayout(
          gridDelegate: MzMasonryGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
          ),
          mainAxisSpacing: 4,
          crossAxisSpacing: 6,
          estimatedItemExtent: 80,
          padding: EdgeInsets.all(2),
        ).shouldRelayout(base),
        isFalse,
      );
      const changed = [
        MzMasonryLayout(
          gridDelegate: MzMasonryGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
          ),
          mainAxisSpacing: 4,
          crossAxisSpacing: 6,
          estimatedItemExtent: 80,
          padding: EdgeInsets.all(2),
        ),
        MzMasonryLayout(
          gridDelegate: MzMasonryGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
          ),
          mainAxisSpacing: 5,
          crossAxisSpacing: 6,
          estimatedItemExtent: 80,
          padding: EdgeInsets.all(2),
        ),
        MzMasonryLayout(
          gridDelegate: MzMasonryGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
          ),
          mainAxisSpacing: 4,
          crossAxisSpacing: 7,
          estimatedItemExtent: 80,
          padding: EdgeInsets.all(2),
        ),
        MzMasonryLayout(
          gridDelegate: MzMasonryGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
          ),
          mainAxisSpacing: 4,
          crossAxisSpacing: 6,
          padding: EdgeInsets.all(2),
        ),
        MzMasonryLayout(
          gridDelegate: MzMasonryGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
          ),
          mainAxisSpacing: 4,
          crossAxisSpacing: 6,
          estimatedItemExtent: 80,
        ),
      ];
      for (final layout in changed) {
        expect(layout.shouldRelayout(base), isTrue);
      }
    });

    testWidgets(
      'measuring mid-list keeps the top visible item still and the flow '
      'shortest-column',
      (tester) async {
        const layout = MzMasonryLayout(
          gridDelegate: MzMasonryGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
          ),
          mainAxisSpacing: 4,
          crossAxisSpacing: 8,
          estimatedItemExtent: 60,
          padding: EdgeInsets.fromLTRB(5, 6, 7, 8),
        );
        final items = <_Item>[];
        for (var s = 0; s < 12; s++) {
          items.add(_header('h$s'));
          for (var i = 0; i < 24; i++) {
            final n = s * 24 + i;
            items.add(_item('s$s-$i', 'h$s', 40.0 + (n * 37) % 120));
          }
        }
        final controller = ScrollController();
        addTearDown(controller.dispose);
        final data = _data(items, declare: false);
        await tester.pumpWidget(_host(data, layout, controller: controller));
        await tester.pump();

        const target = 4000.0;
        final before = [
          for (var i = 0; i < items.length; i++) _itemLayout(tester, i),
        ];
        var anchor = -1;
        for (var i = 0; i < items.length; i++) {
          final (top, h, _, _) = before[i];
          if (top + h > target && (anchor < 0 || top < before[anchor].$1)) {
            anchor = i;
          }
        }
        expect(anchor, greaterThan(0));

        controller.jumpTo(target);
        await tester.pump();

        final after = [
          for (var i = 0; i < items.length; i++) _itemLayout(tester, i),
        ];
        // Measurement changed the flow above the anchor, and the viewport
        // followed by exactly the anchor's shift.
        final shift = after[anchor].$1 - before[anchor].$1;
        expect(shift, isNot(0));
        expect(controller.offset, closeTo(target + shift, 1e-6));
        expect(
          _rect(tester, items[anchor].id).top,
          closeTo(before[anchor].$1 - target, 1e-6),
        );

        final expected = _expectedMasonry(
          items,
          [for (final l in after) l.$2],
          columns: 3,
          width: 800,
          mainSpacing: 4,
          crossSpacing: 8,
          padding: layout.padding.resolve(TextDirection.ltr),
        );
        for (var i = 0; i < items.length; i++) {
          final reason = 'item $i (${items[i].id})';
          expect(after[i].$1, closeTo(expected[i].$1, 1e-6), reason: reason);
          expect(after[i].$3, closeTo(expected[i].$2, 1e-6), reason: reason);
        }
        // Mounted items show their measured extents.
        for (var i = 0; i < items.length; i++) {
          if (find.text(items[i].id).evaluate().isEmpty) continue;
          expect(after[i].$2, items[i].h, reason: items[i].id);
        }
      },
    );

    testWidgets('a data change re-lays out masonry as a fresh list', (
      tester,
    ) async {
      final h = _SpliceHarness(
        tester,
        const MzMasonryLayout(
          gridDelegate: MzMasonryGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
          ),
          mainAxisSpacing: 3,
        ),
      );
      await h.start();
      h.insertAtEnd(3, 'b');
      await h.pump();
      h.expectMatchesFullLayout();
    });
  });

  group('relayout after a data change at the end of the list', () {
    const layouts = <String, MzSliverLayout>{
      'padded list': MzListLayout(
        spacing: 3,
        padding: EdgeInsets.fromLTRB(4, 5, 6, 7),
      ),
      'grid': MzGridLayout(
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          mainAxisExtent: 40,
          mainAxisSpacing: 2,
          crossAxisSpacing: 5,
        ),
        padding: EdgeInsets.fromLTRB(4, 5, 6, 7),
      ),
    };
    for (final MapEntry(key: name, value: layout) in layouts.entries) {
      testWidgets('$name matches a full layout', (tester) async {
        final h = _SpliceHarness(tester, layout);
        await h.start();
        h.insertAtEnd(4, 'b');
        await h.pump();
        h.expectMatchesFullLayout();
        h.removeFromEnd(2);
        await h.pump();
        h.expectMatchesFullLayout();
        // Leaves an incomplete last grid row.
        h.removeFromEnd(3);
        await h.pump();
        h.expectMatchesFullLayout();
        h.insertAtEnd(1, 'b');
        await h.pump();
        h.expectMatchesFullLayout();
      });
    }
  });

  group('MzGridLayout placement', () {
    // Sections restart the grid; the last row of each is incomplete.
    final items = _sectionedItems(first: 5, second: 7);
    const padding = EdgeInsets.fromLTRB(4, 5, 6, 7);

    SliverGridLayout gridFor(WidgetTester tester, SliverGridDelegate delegate) {
      final constraints = (_sliver(tester) as RenderSliver).constraints;
      return delegate.getLayout(
        constraints.copyWith(
          crossAxisExtent: constraints.crossAxisExtent - padding.horizontal,
        ),
      );
    }

    testWidgets('max cross-axis extent delegate', (tester) async {
      const delegate = SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 150,
        mainAxisExtent: 44,
        mainAxisSpacing: 3,
        crossAxisSpacing: 2,
      );
      await tester.pumpWidget(
        _host(
          _data(items),
          const MzGridLayout(gridDelegate: delegate, padding: padding),
        ),
      );
      final grid = gridFor(tester, delegate);
      expect(grid, isA<SliverGridRegularTileLayout>());
      _expectLayouts(tester, items, _expectedGrid(items, grid, padding, 800));
    });

    testWidgets('right-to-left grid mirrors the columns', (tester) async {
      const delegate = SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisExtent: 40,
        crossAxisSpacing: 10,
      );
      await tester.pumpWidget(
        _host(
          _data(items),
          const MzGridLayout(gridDelegate: delegate, padding: padding),
          direction: TextDirection.rtl,
        ),
      );
      final grid = gridFor(tester, delegate) as SliverGridRegularTileLayout;
      expect(grid.reverseCrossAxis, isTrue);
      final expected = _expectedGrid(items, grid, padding, 800);
      _expectLayouts(tester, items, expected);
      // The first item of a run sits in the right-most column.
      final first = _itemLayout(tester, 1);
      expect(first.$3, greaterThan(_itemLayout(tester, 2).$3));
      expect(_rect(tester, 'a0').left, closeTo(first.$3, 1e-6));
      expect(_rect(tester, 'a0').width, closeTo(first.$4, 1e-6));
    });

    testWidgets('a non-regular delegate places each geometry as given', (
      tester,
    ) async {
      const delegate = _AlternatingRowsDelegate();
      await tester.pumpWidget(
        _host(
          _data(items),
          const MzGridLayout(gridDelegate: delegate, padding: padding),
        ),
      );
      final grid = gridFor(tester, delegate);
      final expected = _expectedGrid(items, grid, padding, 800);
      _expectLayouts(tester, items, expected);
      // Rows alternate between the two extents.
      expect(_itemLayout(tester, 1).$2, 30);
      expect(_itemLayout(tester, 3).$2, 50);
      // Children are forced to their cell's extent.
      final cell = _rect(tester, 'a2');
      expect(cell.top, closeTo(expected[3].$1, 1e-6));
      expect(cell.height, closeTo(50, 1e-6));
      expect(cell.left, closeTo(expected[3].$3, 1e-6));
      expect(
        _sliver(tester).debugTotalExtent,
        closeTo(expected.last.$1 + expected.last.$2 + padding.bottom, 1e-6),
      );
    });
  });

  group('items', () {
    testWidgets('MzSliver.list lays out a group as a list', (tester) async {
      Widget row(String id, double h) => SizedBox(height: h, child: Text(id));
      final list = MzSliver.list(
        layout: const MzListLayout(spacing: 4, padding: EdgeInsets.all(8)),
        children: [
          MzSliverGroup(
            header: MzSliverHeader(child: row('h', 30)),
            children: [
              for (final id in ['a', 'b', 'c']) row(id, 40),
            ],
          ),
        ],
      );
      expect(list.delegate.childCount, 4);
      expect(list.delegate.kindOf(0), const MzSliverItemKind.header(level: 0));
      expect(list.delegate.kindOf(1), MzSliverItemKind.item);
      expect(
        list.layout,
        isA<MzListLayout>()
            .having((l) => l.spacing, 'spacing', 4)
            .having((l) => l.padding, 'padding', const EdgeInsets.all(8)),
      );

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: CustomScrollView(slivers: [list]),
        ),
      );
      expect(_rect(tester, 'h'), const Rect.fromLTWH(0, 0, 800, 30));
      expect(_rect(tester, 'a'), const Rect.fromLTWH(8, 38, 784, 40));
      expect(_rect(tester, 'b'), const Rect.fromLTWH(8, 82, 784, 40));
      expect(_rect(tester, 'c'), const Rect.fromLTWH(8, 126, 784, 40));
    });

    testWidgets('builder applies an item extent', (tester) async {
      final ids = ['x', 'y'];
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: CustomScrollView(
            slivers: [
              MzSliver.builder(
                itemCount: ids.length,
                itemBuilder: (_, i) => Text(ids[i]),
                itemExtent: 25,
              ),
            ],
          ),
        ),
      );
      expect(tester.getRect(find.text('y')).top, 25);
      expect(tester.getSize(find.text('y')).height, 25);
    });

    testWidgets('indexed itemAt exposes metadata but cannot build', (
      tester,
    ) async {
      final data = testIndexed(
        itemCount: 3,
        idAt: (i) => 'id$i',
        kindAt: (i) => switch (i) {
          0 => TestRowKind.header,
          2 => TestRowKind.footer,
          _ => TestRowKind.item,
        },
        sectionIdAt: (i) => i == 0 ? null : 'id0',
        extentAt: (i) => 10.0 + i,
        itemBuilder: (_, i) => Text('row$i'),
      );
      final items = [for (var i = 0; i < 3; i++) data.itemAt(i)];
      expect([for (final s in items) s.id], ['id0', 'id1', 'id2']);
      expect([for (final s in items) s.parent], [null, 'id0', 'id0']);
      expect([for (final s in items) s.extent], [10, 11, 12]);
      // Metadata items carry their kind's public type, so reorder
      // predicates can tell them apart.
      expect(items[0].kind, TestRowKind.header);
      expect(items[1].kind, TestRowKind.item);
      expect(items[2].kind, TestRowKind.footer);

      late BuildContext context;
      await tester.pumpWidget(
        Builder(
          builder: (c) {
            context = c;
            return const SizedBox();
          },
        ),
      );
      expect(items[1].build(context), isA<Text>());
      // The row's widget carries its id as its key.
      expect(data.build(context, 1).key, const ValueKey('id1'));
    });

    testWidgets('indexed kinds pin headers and footers', (tester) async {
      final items = <_Item>[
        _header('h'),
        for (var i = 0; i < 40; i++) _item('i$i', 'h'),
        (id: 'f', kind: TestRowKind.footer, section: 'h', h: 20),
      ];
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _host(_data(items), const MzListLayout(), controller: controller),
      );
      controller.jumpTo(500);
      await tester.pump();
      expect(_rect(tester, 'h').top, 0);
      expect(_rect(tester, 'f').bottom, 600);
    });
  });

  group('base MzSliverLayout, MzItemExtentSource, and MzSliverDivider', () {
    test(
      'default spaceBefore, layoutReorderPreview, toString, and copyWith',
      () {
        const source = _MinimalSource();
        expect(source.spaceBefore(0), 0);
        const layout = _MinimalLayout();
        expect(layout.toString(), contains('(padding: EdgeInsets.zero)'));
        // Base layoutReorderPreview is a no-op by default.
        layout.layoutReorderPreview(
          constraints: const SliverConstraints(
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
            remainingCacheExtent: 850,
            cacheOrigin: 0,
          ),
          textDirection: TextDirection.ltr,
          count: 1,
          items: source,
          sink: MzItemLayoutSink(),
        );
        const divider = MzSliverDivider(
          color: Color(0xFF112233),
          thickness: 2,
          indent: 4,
          endIndent: 6,
        );
        final copied = divider.copyWith(indent: 8);
        expect(copied.color, const Color(0xFF112233));
        expect(copied.thickness, 2);
        expect(copied.indent, 8);
        expect(copied.endIndent, 6);
        expect(divider.copyWith(color: _blue).indent, 4);

        expect(const MzListLayout().reflowsOnReorder, isFalse);
        expect(MzGridLayout.count(crossAxisCount: 2).previewsReorder, isTrue);
        const gridCount = MzGridLayout(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
          ),
        );
        const gridExtent = MzGridLayout(
          gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 180,
          ),
        );
        const masonryCount = MzMasonryLayout(
          gridDelegate: MzMasonryGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
          ),
        );
        const masonryExtent = MzMasonryLayout(
          gridDelegate: MzMasonryGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 180,
          ),
        );
        expect(
          gridCount.shouldRelayout(MzGridLayout.count(crossAxisCount: 3)),
          isFalse,
        );
        expect(
          gridExtent.shouldRelayout(
            MzGridLayout.extent(maxCrossAxisExtent: 180),
          ),
          isFalse,
        );
        expect(
          masonryCount.shouldRelayout(MzMasonryLayout.count(crossAxisCount: 3)),
          isFalse,
        );
        expect(
          masonryExtent.shouldRelayout(
            MzMasonryLayout.extent(maxCrossAxisExtent: 180),
          ),
          isFalse,
        );

        expect(MzSliverDivider.lerp(divider, divider, 0.5), same(divider));
        final lerped = MzSliverDivider.lerp(
          divider,
          const MzSliverDivider(color: _blue, thickness: 6, indent: 12),
          0.5,
        )!;
        expect(lerped.thickness, 4);
        expect(lerped.indent, 8);
        expect(lerped.endIndent, 3);
        expect(MzSliverDivider.lerp(null, divider, 0.5)!.thickness, 1);
      },
    );
  });

  group('size modes across list, grid, and masonry', () {
    const modeItems = 9;
    const modeSections = 100;
    const modeHeaderH = 30.0;
    const modeItemH = 50.0;
    bool isModeHeader(int i) => i % (modeItems + 1) == 0;
    String modeId(int i) => isModeHeader(i)
        ? 'h${i ~/ (modeItems + 1)}'
        : 'r${i ~/ (modeItems + 1)}-${i % (modeItems + 1) - 1}';

    MzSliverChildBuilderDelegate modeRows({
      double? itemExtent,
      MzItemExtentBuilder? itemExtentBuilder,
      Set<int>? built,
      bool sections = true,
      bool pinned = true,
    }) => MzSliverChildBuilderDelegate(
      childCount: modeSections * (modeItems + 1),
      itemExtent: itemExtent,
      itemExtentBuilder: itemExtentBuilder,
      itemKindBuilder: (i) => isModeHeader(i)
          ? MzSliverItemKind.header(level: 0, pinned: pinned)
          : MzSliverItemKind.item,
      itemSectionBuilder: sections
          ? (i) => isModeHeader(i) ? null : i - i % (modeItems + 1)
          : null,
      builder: (_, i) {
        built?.add(i);
        return SizedBox(
          key: ValueKey(modeId(i)),
          height: isModeHeader(i) ? modeHeaderH : modeItemH,
          child: Text(modeId(i)),
        );
      },
    );

    Widget modeHost(
      MzSliverChildBuilderDelegate delegate,
      MzSliverLayout layout, {
      ScrollController? controller,
    }) => Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: SizedBox(
          width: 300,
          height: 600,
          child: CustomScrollView(
            controller: controller,
            slivers: [MzSliver(delegate: delegate, layout: layout)],
          ),
        ),
      ),
    );

    double modeHeight(WidgetTester tester, String id) =>
        tester.getSize(find.byKey(ValueKey(id))).height;

    double modeTop(WidgetTester tester, String id) =>
        tester.getTopLeft(find.byKey(ValueKey(id))).dy -
        tester.getTopLeft(find.byType(CustomScrollView)).dy;

    Map<String, MzSliverLayout> modeLayouts({bool estimated = false}) => {
      'list': MzListLayout(
        estimatedItemExtent: estimated ? modeItemH : null,
        estimatedHeaderExtent: estimated ? modeHeaderH : null,
      ),
      'grid': MzGridLayout.count(
        crossAxisCount: 3,
        mainAxisExtent: modeItemH,
        estimatedHeaderExtent: estimated ? modeHeaderH : null,
      ),
      'masonry': MzMasonryLayout.count(
        crossAxisCount: 3,
        estimatedItemExtent: modeItemH,
        estimatedHeaderExtent: estimated ? modeHeaderH : null,
      ),
    };

    double sectionExtent(String layout) =>
        modeHeaderH +
        (layout == 'list' ? modeItems : modeItems / 3) * modeItemH;

    for (final MapEntry(key: name, value: layout) in modeLayouts().entries) {
      testWidgets('$name: fixed, per-item, and mixed declared/measured modes', (
        tester,
      ) async {
        // (1) One fixed declared extent.
        await tester.pumpWidget(modeHost(modeRows(itemExtent: 40), layout));
        expect(modeHeight(tester, 'r0-0'), name == 'grid' ? modeItemH : 40);
        expect(modeHeight(tester, 'h0'), modeHeaderH);

        // (2) Per-item extent builder, headers included.
        await tester.pumpWidget(
          modeHost(
            modeRows(
              itemExtentBuilder: (i) => isModeHeader(i) ? 24 : 40.0 + i % 3,
            ),
            layout,
          ),
        );
        expect(modeHeight(tester, 'h0'), 24);
        expect(modeTop(tester, 'r0-0'), 24);
        if (name != 'grid') {
          expect(modeHeight(tester, 'r0-0'), 41);
          expect(modeHeight(tester, 'r0-1'), 42);
        }

        // (4) Some rows declared, some measured.
        await tester.pumpWidget(
          modeHost(
            modeRows(
              itemExtentBuilder: (i) => isModeHeader(i)
                  ? (i ~/ (modeItems + 1)).isEven
                        ? 20
                        : null
                  : i.isEven
                  ? 40
                  : null,
            ),
            layout,
          ),
        );
        expect(modeHeight(tester, 'h0'), 20);
        if (name != 'grid') {
          expect(modeHeight(tester, 'r0-0'), modeItemH);
          expect(modeHeight(tester, 'r0-1'), 40);
        }
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -150));
        await tester.pump();
        expect(modeHeight(tester, 'h1'), modeHeaderH);
      });
    }

    for (final MapEntry(key: name, value: layout) in modeLayouts(
      estimated: true,
    ).entries) {
      for (final pinned in [true, false]) {
        testWidgets('$name: measured rows with estimates (pinned: $pinned)', (
          tester,
        ) async {
          final controller = ScrollController(
            initialScrollOffset: 50 * sectionExtent(name),
          );
          addTearDown(controller.dispose);
          final built = <int>{};
          await tester.pumpWidget(
            modeHost(
              modeRows(built: built, sections: false, pinned: pinned),
              layout,
              controller: controller,
            ),
          );
          expect(modeTop(tester, 'h50'), 0);
          expect(modeTop(tester, 'r50-0'), modeHeaderH);
          expect(modeHeight(tester, 'r50-0'), modeItemH);
          expect(built.where((i) => i < 400), isEmpty);
        });
      }
    }

    testWidgets('without estimates, first layout samples a header', (
      tester,
    ) async {
      final controller = ScrollController(initialScrollOffset: 24000);
      addTearDown(controller.dispose);
      final built = <int>{};
      await tester.pumpWidget(
        modeHost(
          modeRows(built: built, sections: false),
          const MzListLayout(estimatedItemExtent: modeItemH),
          controller: controller,
        ),
      );
      expect(built, contains(0));
    });

    testWidgets('layout itemExtent overrides delegate, sizes loose headers', (
      tester,
    ) async {
      var reads = 0;
      final rows = modeRows(
        sections: false,
        itemExtentBuilder: (i) {
          reads++;
          return isModeHeader(i) || i.isOdd ? null : 40;
        },
      );
      await tester.pumpWidget(
        modeHost(rows, const MzListLayout(itemExtent: 56)),
      );
      expect(modeHeight(tester, 'r0-0'), 56);
      expect(modeHeight(tester, 'r0-1'), 56);
      expect(modeHeight(tester, 'h0'), modeHeaderH);
      expect(modeTop(tester, 'r0-1'), modeHeaderH + 56);
      final readsBefore = reads;
      await tester.pumpWidget(
        modeHost(rows, MzMasonryLayout.count(crossAxisCount: 3)),
      );
      expect(modeHeight(tester, 'r0-0'), modeItemH);
      expect(modeHeight(tester, 'r0-1'), 40);
      await tester.pumpWidget(
        modeHost(rows, const MzListLayout(itemExtent: 56)),
      );
      expect(modeHeight(tester, 'r0-1'), 56);
      expect(reads, readsBefore);

      await tester.pumpWidget(
        modeHost(
          MzSliverChildBuilderDelegate(
            childCount: 4,
            itemKindBuilder: (i) => switch (i) {
              0 => const MzSliverItemKind.header(level: 0),
              2 => const MzSliverItemKind.header(level: 0, pinned: false),
              _ => MzSliverItemKind.item,
            },
            builder: (_, i) =>
                SizedBox(key: ValueKey('$i'), height: 30, child: Text('$i')),
          ),
          const MzListLayout(itemExtent: 56),
        ),
      );
      expect(modeHeight(tester, '0'), 30);
      expect(modeHeight(tester, '1'), 56);
      expect(modeHeight(tester, '2'), 56);

      for (final value in [-1.0, double.infinity, double.nan]) {
        expect(() => MzListLayout(itemExtent: value), throwsAssertionError);
      }
      expect(
        const MzListLayout(
          itemExtent: 56,
        ).shouldRelayout(const MzListLayout(itemExtent: 40)),
        isTrue,
      );
      expect(
        const MzListLayout(
          itemExtent: 56,
        ).shouldRelayout(const MzListLayout(itemExtent: 56)),
        isFalse,
      );
    });
  });
}

class _MinimalSource extends MzItemExtentSource {
  const _MinimalSource();
  @override
  double extentOf(int index) => 20;
  @override
  MzSliverItemKind kindOf(int index) => MzSliverItemKind.item;
}

class _MinimalLayout extends MzSliverLayout {
  const _MinimalLayout();
  @override
  double computeLayout({
    required SliverConstraints constraints,
    required TextDirection textDirection,
    required int itemCount,
    required MzItemExtentSource items,
    required MzItemLayoutSink sink,
  }) => 0;
  @override
  bool shouldRelayout(_MinimalLayout oldLayout) => false;
}
