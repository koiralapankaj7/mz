// Consolidated reorder tests: paint_state_test.dart.

// ignore_for_file: public_member_api_docs

import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';
import 'package:mz_slivers/src/render/render_parent_data.dart';
import 'package:mz_slivers/src/reorder/paint_state.dart';

import '../support/fuzz_seeds.dart';
import '../support/test_host.dart';
import '../support/test_rows.dart';

void main() {
  group('paint state', _runSection0);
  group('ghost base', _runSection1);
  group('ghost overlap', _runSection2);
  group('line indicator device pixels', _runSection3);
  group('paint state edge branches', _runSection4);
}

// ---- paint state (from paint_state_test.dart) ----

class _Reordered extends MzItemExtentSource {
  _Reordered(this.render, this.oldAt);

  final RenderMzSliver render;
  final int Function(int place) oldAt;

  @override
  double extentOf(int index) => render.debugItemLayout(oldAt(index)).$2;

  @override
  MzSliverItemKind kindOf(int index) => render.kindOf(oldAt(index));
}

/// The shifts of the dragged item and [indices] for gap [insert], from a
/// preview of the reordered sequence laid out from its first item.
Map<int, Offset> _fromScratch(
  RenderMzSliver render,
  int from,
  int insert,
  List<int> indices,
) {
  final n = render.itemCount;
  final dropAt = (insert > from ? insert - 1 : insert).clamp(0, n - 1);
  int oldAt(int p) {
    if (p == dropAt) return from;
    if (from < dropAt && p >= from && p < dropAt) return p + 1;
    if (dropAt < from && p > dropAt && p <= from) return p - 1;
    return p;
  }

  int newAt(int k) {
    if (k == from) return dropAt;
    if (from < dropAt && k > from && k <= dropAt) return k - 1;
    if (dropAt < from && k >= dropAt && k < from) return k + 1;
    return k;
  }

  final count = [from, dropAt, ...indices].reduce(math.max) + 1;
  final sink = MzItemLayoutSink();
  render.sliverLayout.layoutReorderPreview(
    constraints: render.constraints,
    textDirection: TextDirection.ltr,
    count: count,
    items: _Reordered(render, oldAt),
    sink: sink,
  );
  Offset shiftOf(int k) {
    final p = newAt(k);
    final (main, _, cross, _) = render.debugItemLayout(k);
    return Offset(sink.crossOffsets[p] - cross, sink.naturalOffsets[p] - main);
  }

  return {for (final k in indices) k: shiftOf(k), from: shiftOf(from)};
}

/// Items of [count] items in sections of random sizes, with random
/// extents.
List<TestRow> _items(math.Random random, int count) {
  final items = <TestRow>[];
  String? section;
  for (var i = 0; i < count; i++) {
    if (i == 0 || random.nextInt(25) == 0) {
      section = 'h$i';
      final extent = 20 + random.nextInt(20).toDouble();
      items.add(
        TestRow.header(
          id: section,
          extent: extent,
          builder: (_) => SizedBox(height: extent),
        ),
      );
      continue;
    }
    items.add(
      TestRow.item(
        id: 'i$i',
        parent: section,
        extent: 30 + random.nextInt(90).toDouble(),
        builder: (_) => const SizedBox.expand(),
      ),
    );
  }
  return items;
}

Future<RenderMzSliver> _pump(
  WidgetTester tester,
  List<TestRow> items,
  MzSliverLayout layout, {
  MzSectionSpacingResolver? sectionSpacing,
}) async {
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: SizedBox(
          width: 600,
          height: 800,
          child: CustomScrollView(
            slivers: [
              MzSliver(
                delegate: testRows(items),
                layout: layout,
                sectionSpacing: sectionSpacing == null
                    ? null
                    : MzSectionSpacing.builder(sectionSpacing),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  return tester.renderObject<RenderMzSliver>(find.byType(MzSliver));
}

void _expectSame(
  Map<int, Offset> actual,
  Map<int, Offset> expected,
  String at,
) {
  expect(actual.keys.toSet(), expected.keys.toSet(), reason: at);
  for (final MapEntry(:key, :value) in expected.entries) {
    final shift = actual[key]!;
    expect(
      (shift - value).distance,
      lessThan(1e-6),
      reason: '$at, item $key: $shift, expected $value',
    );
  }
}

Future<void> _checkMoves(
  WidgetTester tester,
  MzSliverLayout layout,
  int seed,
) async {
  final random = math.Random(seed);
  final items = _items(random, 300);
  final render = await _pump(tester, items, layout);
  final n = items.length;
  for (var move = 0; move < 60; move++) {
    final from = random.nextInt(n);
    // Mostly short moves, as a drag makes; some across the list.
    final insert = move.isEven
        ? (from + random.nextInt(25) - 12).clamp(0, n)
        : random.nextInt(n + 1);
    final near = (insert + random.nextInt(30) - 15).clamp(0, n - 30);
    final indices = [for (var k = near; k < near + 30; k++) k];
    final at = 'seed $seed, move $from to gap $insert';
    _expectSame(
      MzSliverReorderPaint(render).reflowShifts(from, insert, indices)!,
      _fromScratch(render, from, insert, indices),
      at,
    );
  }
}

void _runSection0() {
  for (final seed in fuzzSeeds(4, first: 1)) {
    testWidgets('masonry previews match a preview from the start, '
        'seed $seed', (tester) async {
      await _checkMoves(
        tester,
        const MzMasonryLayout(
          gridDelegate: MzMasonryGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
          ),
          mainAxisSpacing: 4,
          crossAxisSpacing: 6,
          padding: EdgeInsets.fromLTRB(5, 7, 9, 11),
        ),
        seed,
      );
    });

    testWidgets('grid previews match a preview from the start, seed $seed', (
      tester,
    ) async {
      await _checkMoves(
        tester,
        const MzGridLayout(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 4,
            mainAxisExtent: 50,
            mainAxisSpacing: 3,
          ),
          padding: EdgeInsets.fromLTRB(5, 7, 9, 11),
        ),
        seed,
      );
    });
  }

  // The preview used to lay the sequence out from the first item without
  // the sections' space, so every item moved by the space above it.
  for (final layout in const <MzSliverLayout>[
    MzMasonryLayout(
      gridDelegate: MzMasonryGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
      ),
    ),
    MzGridLayout(
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisExtent: 50,
      ),
    ),
  ]) {
    testWidgets('with section spacing, items before a move stay put '
        '(${layout.runtimeType})', (tester) async {
      final items = _items(math.Random(1), 300);
      final render = await _pump(
        tester,
        items,
        layout,
        sectionSpacing: _spacing,
      );
      expect(render.items.spaceForLayout, isNotNull);
      // Item 79 is an item well inside the fourth section.
      expect(items[79], isA<TestRow>());
      final shifts = MzSliverReorderPaint(
        render,
      ).reflowShifts(79, 77, [for (var k = 60; k < 77; k++) k])!;
      for (var k = 60; k < 77; k++) {
        expect(shifts[k], Offset.zero, reason: 'item $k');
      }
    });
  }
}

MzSectionSpacing? _spacing(MzSectionInfo section) =>
    const MzSectionSpacing(before: 10, afterHeader: 5, after: 20);

// ---- ghost base (from drag_engine_ghost_base_test.dart) ----

const _surface = Color(0xFF123456);

void _runSection1() {
  testWidgets('the ghost source paints on the theme surface', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(
            seedColor: Colors.green,
          ).copyWith(surface: _surface),
        ),
        home: Scaffold(
          body: CustomScrollView(
            slivers: [
              MzSliver(
                delegate: testIndexed(
                  itemCount: 5,
                  idAt: (i) => 'r$i',
                  extentAt: (_) => 50,
                  itemBuilder: (_, i) => Text('r$i'),
                ),
                reorder: MzReorderConfig(
                  onReorder: (_) {},
                  dragSourceMode: MzDragSourceMode.ghost,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final sliver = tester.renderObject(find.byType(MzSliver));
    expect(sliver, isNot(paints..rect(color: _surface)));

    final gesture = await tester.startGesture(
      tester.getCenter(find.text('r1').first),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.moveBy(const Offset(0, 20));
    await tester.pump();
    // The base covers the source's 800 x 50 item.
    expect(
      sliver,
      paints..rect(rect: const Rect.fromLTWH(0, 50, 800, 50), color: _surface),
    );
    // A row displaced over the source: the source still has its base.
    await gesture.moveBy(const Offset(0, 60));
    await tester.pumpAndSettle();
    expect(sliver, paints..rect(color: _surface));

    await gesture.up();
    await tester.pumpAndSettle();
    expect(sliver, isNot(paints..rect(color: _surface)));
  });
}

// ---- ghost overlap (from drag_engine_ghost_overlap_test.dart) ----

Widget _s2Host(MzDragSourceMode mode) => testHost([
  MzSliver(
    delegate: testIndexed(
      itemCount: 6,
      idAt: (i) => 'r$i',
      extentAt: (_) => 50,
      itemBuilder: (_, i) => ColoredBox(
        color: const Color(0xffffffff),
        child: SizedBox(height: 50, child: Text('r$i')),
      ),
    ),
    reorder: MzReorderConfig(onReorder: (_) {}, dragSourceMode: mode),
  ),
], scaffold: true);

Finder _row(String id) => find
    .ancestor(
      of: find
          .descendant(
            of: find.byType(CustomScrollView),
            matching: find.text(id),
          )
          .first,
      matching: find.byType(ColoredBox),
    )
    .first;

Future<TestGesture> _dragR3(WidgetTester tester, double dy) async {
  final gesture = await tester.startGesture(
    tester.getCenter(find.text('r3').first),
  );
  await tester.pump(const Duration(milliseconds: 600));
  for (var i = 0; i < 5; i++) {
    await gesture.moveBy(Offset(0, dy / 5));
    await tester.pump(const Duration(milliseconds: 16));
  }
  await tester.pumpAndSettle();
  return gesture;
}

void _runSection2() {
  for (final mode in [MzDragSourceMode.ghost, MzDragSourceMode.original]) {
    for (final (label, dy) in [('up', -50.0), ('down', 50.0)]) {
      testWidgets('${mode.name}: dragging $label, the source moves to the '
          'gap and the displaced neighbour stays visible', (tester) async {
        await tester.pumpWidget(_s2Host(mode));
        final gesture = await _dragR3(tester, dy);
        final neighbour = dy < 0 ? 'r2' : 'r4';
        final source = tester.getRect(_row('r3'));
        final moved = tester.getRect(_row(neighbour));
        // The neighbour took the source's place.
        expect(moved.top, 150);
        // The source sits in the gap, clear of the neighbour.
        expect(source.top, dy < 0 ? 100 : 200);
        expect(source.overlaps(moved), isFalse);
        await gesture.up();
        await tester.pumpAndSettle();
      });
    }
  }

  testWidgets('hidden mode leaves the source in place', (tester) async {
    await tester.pumpWidget(_s2Host(MzDragSourceMode.hidden));
    final gesture = await _dragR3(tester, -50);
    expect(tester.getRect(_row('r2')).top, 150);
    await gesture.up();
    await tester.pumpAndSettle();
  });
}

// ---- line indicator device pixels ----

const _lineColor = Color(0xFFFF0000);
const _rowColor = Color(0xFF00FF00);

/// Rows of fractional height, so their edges fall between pixels.
Widget _s3Host(GlobalKey<MzSliverState> controller) => testHost([
  MzSliver(
    delegate: testIndexed(
      itemCount: 8,
      idAt: (i) => 'r$i',
      extentAt: (_) => 40.3,
      // Opaque rows, as most rows are.
      itemBuilder: (_, i) => ColoredBox(color: _rowColor, child: Text('r$i')),
    ),
    reorder: MzReorderConfig(
      onReorder: (_) {},
      motion: const MzReorderMotion(displaceDuringDrag: false),
      dropIndicator: const MzLineDropIndicator(color: _lineColor, thickness: 3),
    ),
    key: controller,
  ),
], scaffold: true);

bool _onPixels(double logical, double dpr) {
  final physical = logical * dpr;
  return (physical - physical.round()).abs() < 1e-6;
}

void _runSection3() {
  for (final dpr in [1.0, 1.5, 2.0, 3.0]) {
    testWidgets('the line sits on whole pixels at ratio $dpr', (tester) async {
      tester.view.devicePixelRatio = dpr;
      addTearDown(tester.view.resetDevicePixelRatio);
      final controller = GlobalKey<MzSliverState>();
      await tester.pumpWidget(_s3Host(controller));
      final sliver = tester.renderObject(find.byType(MzSliver));
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('r1')),
      );
      await tester.pump(const Duration(milliseconds: 600));
      var checked = 0;
      for (var step = 0; step < 5; step++) {
        await gesture.moveBy(const Offset(0, 41));
        await tester.pump();
        if (controller.currentState!.currentTarget == null) continue;
        checked++;
        Rect? line;
        expect(
          sliver,
          paints..something((method, args) {
            if (method != #drawRect) return false;
            if ((args[1] as Paint).color != _lineColor) return false;
            line = args[0] as Rect;
            return true;
          }),
        );
        // Painted after every row, so the row past the edge does not
        // cover half of it.
        var lastRow = -1;
        var lineAt = -1;
        var call = 0;
        expect(
          sliver,
          paints..everything((method, args) {
            if (method == #drawRect) {
              final color = (args[1] as Paint).color;
              if (color == _rowColor) lastRow = call;
              if (color == _lineColor) lineAt = call;
            }
            call++;
            return true;
          }),
        );
        expect(lineAt, greaterThan(lastRow));
        expect(_onPixels(line!.top, dpr), isTrue, reason: '$line');
        expect(_onPixels(line!.bottom, dpr), isTrue, reason: '$line');
        // The asked thickness rounded to whole pixels, on every row.
        expect(line!.height * dpr, closeTo((3 * dpr).round(), 1e-6));
      }
      expect(checked, greaterThan(2));
      await gesture.up();
      await tester.pumpAndSettle();
    });
  }

  group('the line follows the axis direction', () {
    Widget host(
      GlobalKey<MzSliverState> controller, {
      required Axis axis,
      bool reverse = false,
    }) => MaterialApp(
      home: CustomScrollView(
        scrollDirection: axis,
        reverse: reverse,
        slivers: [
          MzSliver(
            delegate: testIndexed(
              itemCount: 20,
              idAt: (i) => 'r$i',
              extentAt: (_) => 50,
              itemBuilder: (_, i) =>
                  ColoredBox(color: _rowColor, child: Text('r$i')),
            ),
            reorder: MzReorderConfig(
              onReorder: (_) {},
              longPressEnabled: true,
              motion: const MzReorderMotion(displaceDuringDrag: false),
              dropIndicator: const MzLineDropIndicator(
                color: _lineColor,
                thickness: 3,
              ),
            ),
            key: controller,
          ),
        ],
      ),
    );

    Future<(Rect, MzReorderTarget)> dragAndFindLine(
      WidgetTester tester,
      GlobalKey<MzSliverState> controller,
      Offset delta,
    ) async {
      final sliver = tester.renderObject(find.byType(MzSliver));
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('r1')),
      );
      await tester.pump(const Duration(milliseconds: 600));
      await gesture.moveBy(delta / 10);
      await tester.pump();
      await gesture.moveBy(delta);
      await tester.pump();
      final target = controller.currentState!.currentTarget!;
      Rect? line;
      expect(
        sliver,
        paints..something((method, args) {
          if (method != #drawRect) return false;
          if ((args[1] as Paint).color != _lineColor) return false;
          line = args[0] as Rect;
          return true;
        }),
      );
      await gesture.up();
      await tester.pumpAndSettle();
      return (line!, target);
    }

    testWidgets('a horizontal list gets a vertical line', (tester) async {
      final controller = GlobalKey<MzSliverState>();
      await tester.pumpWidget(host(controller, axis: Axis.horizontal));
      final (line, target) = await dragAndFindLine(
        tester,
        controller,
        const Offset(70, 0),
      );
      expect(line.width, closeTo(3, 0.5));
      expect(line.height, 600);
      final k = target.targetIndex;
      final edge = target.edge == MzDropEdge.after ? 50.0 * (k + 1) : 50.0 * k;
      expect(line.center.dx, closeTo(edge, 0.5));
    });

    testWidgets('a reversed list puts the after edge on top', (tester) async {
      final controller = GlobalKey<MzSliverState>();
      await tester.pumpWidget(
        host(controller, axis: Axis.vertical, reverse: true),
      );
      final (line, target) = await dragAndFindLine(
        tester,
        controller,
        const Offset(0, -70),
      );
      expect(line.height, closeTo(3, 0.5));
      // Item k spans 600 - 50 * (k + 1) to 600 - 50 * k, bottom up.
      final k = target.targetIndex;
      final edge = target.edge == MzDropEdge.after
          ? 600 - 50.0 * (k + 1)
          : 600 - 50.0 * k;
      expect(line.center.dy, closeTo(edge, 0.5));
    });
  });
}

void _runSection4() {
  testWidgets(
    'reflowShifts handles beforeFooter spacing and top-level unsectioned items',
    (tester) async {
      final key = GlobalKey<MzSliverState>();
      // Item 0: top-level item (no section).
      // Items 1..4: section with header 1, items 2..3, footer 4.
      // Items 5..6: plain items.
      await tester.pumpWidget(
        testHost([
          MzSliver(
            key: key,
            layout: MzMasonryLayout.count(crossAxisCount: 2),
            sectionSpacing: const MzSectionSpacing(
              before: 10,
              afterHeader: 6,
              beforeFooter: 12,
              after: 8,
            ),
            delegate: MzSliverChildBuilderDelegate(
              builder: (_, i) => SizedBox(
                key: ValueKey('p$i'),
                height: 40 + (i % 3) * 15,
                child: Text('p$i'),
              ),
              childCount: 7,
              itemKindBuilder: (i) => switch (i) {
                1 => const MzSliverItemKind.header(level: 0),
                4 => const MzSliverItemKind.footer(level: 0),
                _ => MzSliverItemKind.item,
              },
            ),
            reorder: MzReorderConfig(onReorder: (_) {}),
          ),
        ]),
      );

      final render = tester.renderObject<RenderMzSliver>(find.byKey(key));
      final paint = render.reorderPaint!;
      // Drag top-level item 0 into section 1 (exercises anchor outside section
      // + beforeFooter spacing inside _reorderedSpace).
      final shifts = paint.reflowShifts(0, 3, const [0, 1, 2, 3, 4, 5, 6]);
      expect(shifts, isNotNull);
      expect(shifts!.keys, containsAll([0, 2, 3, 4]));
      paint.endPreview();
    },
  );

  testWidgets(
    'paintChild returns false for zero-opacity ghost and followShifts falls '
    'back to after-1 when after is moving or unmounted',
    (tester) async {
      final key = GlobalKey<MzSliverState>();
      await tester.pumpWidget(
        testHost([
          MzSliver(
            key: key,
            delegate: testIndexed(
              itemCount: 6,
              idAt: (i) => 'r$i',
              extentAt: (_) => 50,
              itemBuilder: (_, i) => SizedBox(height: 50, child: Text('r$i')),
            ),
            reorder: MzReorderConfig(onReorder: (_) {}),
          ),
        ]),
      );

      final render = tester.renderObject<RenderMzSliver>(find.byKey(key));
      final paint = render.reorderPaint!
        ..setItemSourceMode(1, MzDragSourceMode.ghost, 0);
      final child1 = render.itemChildren[1]!;
      final pd1 = child1.parentData! as MzSliverParentData;
      final layer = ContainerLayer();
      final ctx = PaintingContext(layer, const Rect.fromLTWH(0, 0, 400, 600));
      expect(paint.paintChild(ctx, child1, pd1, Offset.zero), isFalse);
      layer.dispose();

      // followShifts when `after` is the dragSourceItem (1) reads item 0.
      paint.setItemDisplacement(0, 0, 20);
      final (s, e) = paint.followShifts(0, 1);
      expect(s, 20);
      expect(e, 20);
      paint
        ..setItemDisplacement(0, 0, 0)
        ..setItemSourceMode(1, null, 1);
    },
  );
}
