// Sections that rows of no section, or of the one around, come after. While a
// tile is dragged the others show where they land: the columns start anew where
// a section ends once the tile is dropped, as the dropped rows lay out.
@TestOn('vm')
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';

import '../support/fuzz_seeds.dart';
import '../support/test_host.dart';

/// A header that opens `section`, or a tile in it. The path of a section names
/// those around it.
typedef _Row = ({bool header, List<int> section, double height});

_Row _tile(List<int> section, [double height = 40]) =>
    (header: false, section: section, height: height);

/// The section that [row] stands in.
List<int> _around(_Row row) =>
    row.header ? row.section.sublist(0, row.section.length - 1) : row.section;

_Row _header(List<int> section) => (header: true, section: section, height: 30);

/// The rows after the tile `from` is dropped at `dropAt`. Where sections end it
/// stays in its own if that is one of them or goes on there, else it joins the
/// innermost.
List<_Row> _dropped(List<_Row> rows, int from, int dropAt) {
  final tile = rows[from];
  final others = [...rows]..removeAt(from);
  final above = dropAt == 0 ? const <int>[] : others[dropAt - 1].section;
  final around = dropAt == others.length
      ? const <int>[]
      : _around(others[dropAt]);
  final own = tile.section;
  final stays =
      own.length >= around.length &&
      own.length <= above.length &&
      listEquals(own, above.sublist(0, own.length));
  return others..insert(
    dropAt,
    _tile(stays ? own : above, tile.height),
  );
}

Future<RenderMzSliver> _mount(
  WidgetTester tester,
  List<_Row> rows, {
  required MzSliverLayout layout,
  MzSectionSpacing? spacing,
}) async {
  await tester.pumpWidget(
    testHost(
      [
        MzSliver.builder(
          key: UniqueKey(),
          itemCount: rows.length,
          layout: layout,
          sectionSpacing: spacing,
          itemKindBuilder: (i) => switch (rows[i]) {
            (header: true, :final section, height: _) =>
              MzSliverItemKind.header(level: section.length - 1, pinned: false),
            (header: false, :final section, height: _) =>
              MzSliverItemKind.itemAt(section.length),
          },
          itemExtentBuilder: (i) => rows[i].height,
          reorder: MzReorderConfig(onReorder: (_) {}),
          itemBuilder: (_, i) => Text('$i'),
        ),
      ],
      width: 400,
      height: 600,
    ),
  );
  return tester.renderObject(find.byType(MzSliver));
}

Offset _placeOf(RenderMzSliver render, int index) =>
    Offset(render.items.crossOffsetOf(index), render.items.offsetAt(index));

/// Expects every tile where the preview of the drop of [from] at [insert] shows
/// it.
Future<void> _expectLandsAsShown(
  WidgetTester tester,
  List<_Row> rows, {
  required int from,
  required int insert,
  required MzSliverLayout layout,
  MzSectionSpacing? spacing,
  String reason = '',
}) async {
  final dropAt = insert > from ? insert - 1 : insert;
  final before = await _mount(tester, rows, layout: layout, spacing: spacing);
  final shown = {...before.itemChildren.keys, from};
  final shifts = before.reorderPaint!.reflowShifts(from, insert, shown)!;
  final places = {for (final i in shown) i: _placeOf(before, i) + shifts[i]!};
  final after = await _mount(
    tester,
    _dropped(rows, from, dropAt),
    layout: layout,
    spacing: spacing,
  );
  final order = [for (var i = 0; i < rows.length; i++) i]
    ..removeAt(from)
    ..insert(dropAt, from);
  for (final MapEntry(key: i, value: place) in places.entries) {
    expect(
      (place - _placeOf(after, order.indexOf(i))).distance,
      closeTo(0, 1e-6),
      reason: '${reason}row $i as $from drops at gap $insert',
    );
  }
}

final _layouts = <String, MzSliverLayout Function(int columns)>{
  'masonry': (columns) => MzMasonryLayout.count(crossAxisCount: columns),
  'grid': (columns) => MzGridLayout(
    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: columns,
      mainAxisExtent: 40,
    ),
  ),
};

void main() {
  for (final MapEntry(key: name, value: layout) in _layouts.entries) {
    // A section of two tiles, and three tiles of no section after it.
    final rows = [
      _header([0]),
      _tile([0]),
      _tile([0]),
      _tile(const []),
      _tile(const []),
      _tile(const []),
    ];
    for (final (from, insert, what) in [
      (2, 1, 'within a section'),
      (5, 3, 'to the first place after a section'),
      (5, 2, 'into a section'),
      (1, 5, 'out of a section'),
    ]) {
      testWidgets('a tile dragged $what of a $name lands as shown', (
        tester,
      ) async {
        await _expectLandsAsShown(
          tester,
          rows,
          from: from,
          insert: insert,
          layout: layout(3),
        );
      });
    }
  }

  for (final seed in fuzzSeeds(40)) {
    testWidgets('random sections, seed $seed', (tester) async {
      final random = math.Random(seed);
      final name = random.nextBool() ? 'masonry' : 'grid';
      _Row tile(List<int> section) =>
          _tile(section, name == 'grid' ? 40 : 40.0 + random.nextInt(80));
      final rows = <_Row>[];
      void addSections(List<int> around) {
        for (var i = 0; i < 1 + random.nextInt(3); i++) {
          final section = [...around, i];
          rows.add(_header(section));
          if (around.isEmpty && random.nextBool()) addSections(section);
          for (var k = 0; k < random.nextInt(6); k++) {
            rows.add(tile(section));
          }
        }
      }

      for (var k = 0; k < random.nextInt(3); k++) {
        rows.add(tile(const []));
      }
      addSections(const []);
      for (var k = 0; k < 1 + random.nextInt(8); k++) {
        rows.add(tile(const []));
      }
      final columns = 1 + random.nextInt(4);
      final spacing = random.nextBool()
          ? null
          : const MzSectionSpacing(before: 7, afterHeader: 3, after: 11);
      final names = [
        for (final row in rows)
          '${row.header ? '#' : ''}${row.section.join('.')}',
      ];
      final tiles = [
        for (final (i, row) in rows.indexed)
          if (!row.header) i,
      ];
      for (var drag = 0; drag < 6; drag++) {
        await _expectLandsAsShown(
          tester,
          rows,
          from: tiles[random.nextInt(tiles.length)],
          insert: random.nextInt(rows.length + 1),
          layout: _layouts[name]!(columns),
          spacing: spacing,
          reason:
              'seed $seed, $name of $columns columns, '
              '${spacing == null ? 'no' : 'with'} spacing, $names: ',
        );
      }
    });
  }
}
