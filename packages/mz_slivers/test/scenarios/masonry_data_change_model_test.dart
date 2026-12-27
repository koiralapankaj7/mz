// A masonry under random data changes, jumps and widths, against a model that
// flows the same tiles by itself: after every step no two tiles overlap, no
// column has a hole, and the scroll extent is the model's.
@TestOn('vm')
library;

import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/layout/item_extents.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';

import '../support/fuzz_seeds.dart';
import '../support/test_host.dart';

const _viewport = 600.0;
const _headerExtent = 24.0;
const _tallest = 280.0;

typedef _Tile = ({int id, double height, bool header});

/// Which tiles declare their height.
enum _Extents { declared, measured, mixed }

void main() {
  for (final extents in _Extents.values) {
    for (final headers in [false, true]) {
      testWidgets('${extents.name} masonry${headers ? ' with headers' : ''} '
          'matches the model after every step', (tester) async {
        for (final seed in fuzzSeeds(60)) {
          await _Run(tester, seed, extents, headers: headers).run();
        }
      });
    }
  }

  testWidgets('large inserts in front of a short measured masonry overlap no '
      'tiles', (tester) async {
    for (final seed in fuzzSeeds(200)) {
      final run = _Run(tester, seed, _Extents.measured, columns: 4);
      run.tiles = run.make(8 + run.random.nextInt(20));
      await run.show('mount');
      run.tiles = [...run.make(60 + run.random.nextInt(100)), ...run.tiles];
      await run.show('insert in front');
      await run.end();
    }
  });
}

class _Run {
  _Run(
    this.tester,
    this.seed,
    this.extents, {
    this.headers = false,
    int? columns,
  }) : random = math.Random(seed) {
    this.columns = columns ?? 1 + random.nextInt(5);
    spacing = random.nextBool() ? 0 : 8;
  }

  final WidgetTester tester;
  final int seed;
  final _Extents extents;
  final bool headers;
  final math.Random random;
  late final int columns;
  late final double spacing;
  final controller = ScrollController();
  final log = <String>[];

  List<_Tile> tiles = [];
  int _nextId = 0;
  int _version = 0;
  double _width = 400;

  List<_Tile> make(int count) => [
    for (var i = 0; i < count; i++)
      if (headers && random.nextInt(12) == 0)
        (id: _nextId++, height: _headerExtent, header: true)
      else
        (
          id: _nextId++,
          // A tile that declares no height is not built, so that only its
          // spacing would show.
          height: spacing == 0 && random.nextInt(12) == 0
              ? 0
              : 20.0 + random.nextInt(_tallest.toInt() - 20),
          header: false,
        ),
  ];

  Future<void> run() async {
    tiles = make(random.nextInt(4) == 0 ? 20 : 150 + random.nextInt(1200));
    await show('mount');
    for (var step = 0; step < 12; step++) {
      final at = tiles.isEmpty ? 0 : random.nextInt(tiles.length);
      switch (random.nextInt(9)) {
        case 0 || 1:
          controller.jumpTo(
            random.nextDouble() * controller.position.maxScrollExtent,
          );
          await show('jump to ${controller.offset}');
        case 2:
          controller.jumpTo(
            (controller.offset + random.nextInt(1000) - 500).clamp(
              0,
              controller.position.maxScrollExtent,
            ),
          );
          await show('scroll to ${controller.offset}');
        case 3:
          tiles = [
            for (final tile in tiles)
              if (random.nextInt(3) > 0) tile,
          ];
          await show('drop a third');
        case 4:
          tiles = tiles.sublist(tiles.length ~/ 2);
          await show('drop the front half');
        case 5:
          tiles = [...make(random.nextInt(300)), ...tiles];
          await show('insert in front');
        case 6:
          tiles = [...tiles, ...make(random.nextInt(400))];
          await show('append');
        case 7:
          tiles = [...tiles]..insertAll(at, make(1 + random.nextInt(3)));
          await show('insert at $at');
        case 8:
          _width = 300.0 + random.nextInt(5) * 40;
          await show('width $_width');
      }
    }
    await end();
  }

  Future<void> end() async {
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  }

  bool _declares(_Tile tile) => switch (extents) {
    _Extents.declared => true,
    _Extents.measured => false,
    _Extents.mixed => tile.id % 3 != 0,
  };

  Future<void> show(String step) async {
    final shown = tiles;
    final indexOf = {for (final (i, tile) in shown.indexed) tile.id: i};
    log.add('$step: ${shown.length}');
    _version++;
    await tester.pumpWidget(
      testHost(
        [
          MzSliver.builder(
            itemCount: shown.length,
            dataVersion: _version,
            layout: MzMasonryLayout.count(
              crossAxisCount: columns,
              mainAxisSpacing: spacing,
              crossAxisSpacing: spacing,
            ),
            itemKindBuilder: headers
                ? (i) => shown[i].header
                      ? const MzSliverItemKind.header(level: 0, pinned: false)
                      : MzSliverItemKind.item
                : null,
            itemExtentBuilder: extents == _Extents.measured
                ? null
                : (i) => _declares(shown[i]) ? shown[i].height : null,
            findChildIndexCallback: (key) =>
                indexOf[(key as ValueKey<int>).value],
            itemBuilder: (_, i) => SizedBox(
              key: ValueKey(shown[i].id),
              height: shown[i].height,
              child: Text('${shown[i].id}'),
            ),
          ),
        ],
        controller: controller,
        width: _width,
        height: _viewport,
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: _reason);
    _checkColumns();
    _checkExtent();
  }

  String get _reason =>
      'seed $seed, ${extents.name}, $columns columns, spacing $spacing, '
      '${log.join('; ')}, at ${controller.offset}';

  void _checkColumns() {
    final byId = {for (final (i, tile) in tiles.indexed) tile.id: (i, tile)};
    final byColumn = <int, List<(int, Rect, _Tile)>>{};
    for (final element in find.byType(Text).evaluate()) {
      final box = element.renderObject! as RenderBox;
      final rect = box.localToGlobal(Offset.zero) & box.size;
      final (i, tile) = byId[int.parse((element.widget as Text).data!)]!;
      expect(
        rect.height,
        closeTo(tile.height, 1e-6),
        reason: '$_reason: tile $i',
      );
      for (var c = 0; c < columns; c++) {
        final x = (_width + spacing) / columns * (c + 0.5) - spacing / 2;
        if (rect.left < x && x < rect.right) {
          (byColumn[c] ??= []).add((i, rect, tile));
        }
      }
    }
    if (tiles.length > 50) {
      expect(byColumn, isNotEmpty, reason: '$_reason: blank view');
    }
    final last = controller.position.maxScrollExtent - controller.offset;
    for (final MapEntry(key: column, value: rows) in byColumn.entries) {
      rows.sort((a, b) => a.$1.compareTo(b.$1));
      for (var k = 1; k < rows.length; k++) {
        final ((i, above, tile), (j, below, next)) = (rows[k - 1], rows[k]);
        final gap = below.top - above.bottom;
        final reason = '$_reason: tiles $i and $j of column $column';
        if (next.header) {
          expect(gap, greaterThan(-1e-6), reason: reason);
        } else {
          expect(gap, closeTo(tile.header ? 0 : spacing, 1e-6), reason: reason);
        }
      }
      if (last > _viewport && !headers) {
        expect(
          rows.last.$2.bottom,
          greaterThan(_viewport - spacing - 1e-6),
          reason: '$_reason: column $column ends early',
        );
      }
    }
    if (last > _viewport && !headers) {
      expect(byColumn, hasLength(columns), reason: _reason);
    }
  }

  // A tile that was never laid out counts at the estimate it was placed by.
  // Of tiles all known, or in one column, the model tells where each goes. Else
  // those laid out keep their columns as others above them are measured, so the
  // columns end further apart, by less than two tiles, and the tiles below the
  // last measurement stay as they were until they are read: another column may
  // end last then.
  void _checkExtent() {
    final items = tester
        .renderObject<RenderMzSliver>(
          find.byType(MzSliver, skipOffstage: false),
        )
        .items;
    double heightOf(int i) =>
        items.estimatedAt(i) ? items.extentAt(i) : tiles[i].height;
    final actual = items.totalExtent;
    if (extents == _Extents.declared || columns == 1) {
      expect(
        actual,
        closeTo(_flow(heightOf), 1e-6),
        reason: '$_reason: the scroll extent',
      );
      return;
    }
    final end = _placed(items, heightOf);
    expect(
      actual,
      closeTo(end, 2 * _tallest),
      reason: '$_reason: the scroll extent',
    );
    expect(
      items.totalExtent,
      closeTo(end, 1e-6),
      reason: '$_reason: the scroll extent of the tiles read',
    );
  }

  /// The extent of the tiles in the columns they have, each starting where the
  /// one before it ends.
  double _placed(MzItemExtents items, double Function(int i) heightOf) {
    var top = 0.0;
    var ends = <double, double>{};
    void close() {
      if (ends.isEmpty) return;
      top = ends.values.reduce(math.max) - spacing;
      ends = {};
    }

    for (final (i, tile) in tiles.indexed) {
      final height = heightOf(i);
      if (tile.header) {
        close();
        expect(items.offsetAt(i), closeTo(top, 1e-6), reason: '$_reason: $i');
        top += height;
        continue;
      }
      final column = items.crossOffsetOf(i);
      final start = ends[column] ?? top;
      expect(items.offsetAt(i), closeTo(start, 1e-6), reason: '$_reason: $i');
      ends[column] = start + height + spacing;
    }
    close();
    return top;
  }

  /// The extent of the tiles, each in the column that ends first.
  double _flow(double Function(int i) heightOf) {
    var top = 0.0;
    List<double>? ends;
    void close() {
      if (ends case final open?) top = open.reduce(math.max) - spacing;
      ends = null;
    }

    for (final (i, tile) in tiles.indexed) {
      if (tile.header) {
        close();
        top += heightOf(i);
        continue;
      }
      final open = ends ??= List.filled(columns, top);
      final column = open.indexOf(open.reduce(math.min));
      open[column] += heightOf(i) + spacing;
    }
    close();
    return top;
  }
}
