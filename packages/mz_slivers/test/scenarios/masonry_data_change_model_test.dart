// Self-measuring masonry tiles under random scrolling and data changes: the
// tiles on screen cover the view without holes, and the scroll extent stays
// near the tiles' real heights.
@TestOn('vm')
library;

import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_slivers/mz_slivers.dart';

import '../support/fuzz_seeds.dart';
import '../support/test_host.dart';

const _columns = 3;
const _viewport = 600.0;

typedef _Tile = ({int id, double height});

void main() {
  for (final edits in [
    ['jump', 'filter'],
    ['insert', 'jump', 'filter'],
    ['resize', 'jump', 'filter'],
    ['jump', 'append'],
  ]) {
    testWidgets('masonry fills the view after $edits', (tester) async {
      for (final seed in fuzzSeeds(100)) {
        await _run(tester, seed, edits);
        await tester.pumpWidget(const SizedBox());
      }
    });
  }
}

Future<void> _run(WidgetTester tester, int seed, List<String> edits) async {
  final random = math.Random(seed);
  var nextId = 0;
  List<_Tile> make(int count) => [
    for (var i = 0; i < count; i++)
      (id: nextId++, height: 40.0 + random.nextInt(140)),
  ];
  var tiles = make(150 + random.nextInt(900));
  var version = 0;
  var width = 400.0;
  final controller = ScrollController();
  addTearDown(controller.dispose);
  final log = <String>['${tiles.length} tiles'];

  Future<void> show() async {
    final shown = tiles;
    await tester.pumpWidget(
      testHost(
        [
          MzSliver.builder(
            itemCount: shown.length,
            dataVersion: version,
            layout: MzMasonryLayout.count(crossAxisCount: _columns),
            itemBuilder: (_, i) => SizedBox(
              key: ValueKey(shown[i].id),
              height: shown[i].height,
              child: const Text('tile'),
            ),
          ),
        ],
        controller: controller,
        width: width,
        height: _viewport,
      ),
    );
    await tester.pumpAndSettle();
  }

  await show();
  for (var round = 0; round < 4; round++) {
    for (final edit in edits) {
      switch (edit) {
        case 'jump':
          controller.jumpTo(
            random.nextDouble() * controller.position.maxScrollExtent,
          );
        case 'filter':
          final kept = tiles.length * (0.3 + random.nextDouble() * 0.7);
          tiles = tiles.sublist(0, math.max(1, kept.round()));
          version++;
        case 'insert':
          tiles = [...tiles]..insertAll(random.nextInt(tiles.length), make(3));
          version++;
        case 'append':
          tiles = [...tiles, ...make(1 + random.nextInt(200))];
          version++;
        case 'resize':
          width = 300.0 + random.nextInt(5) * 40;
      }
      await show();
      log.add('$edit: ${tiles.length}');
      final reason = 'seed $seed, $log';
      expect(tester.takeException(), isNull, reason: reason);

      final position = controller.position;
      final real = tiles.fold<double>(0, (sum, t) => sum + t.height) / _columns;
      if (real > 2 * _viewport) {
        expect(
          position.maxScrollExtent + _viewport,
          greaterThan(real / 2),
          reason: '$reason: the extent lost tiles',
        );
      }
      final columnEnds = <double, double>{};
      for (final element in find.text('tile').evaluate()) {
        final box = element.renderObject! as RenderBox;
        final rect = box.localToGlobal(Offset.zero) & box.size;
        if (rect.bottom <= 0 || rect.top >= _viewport) continue;
        columnEnds.update(
          rect.left,
          (end) => math.max(end, rect.bottom),
          ifAbsent: () => rect.bottom,
        );
      }
      expect(columnEnds, isNotEmpty, reason: '$reason: blank view');
      final atEnd = position.pixels >= position.maxScrollExtent - 200;
      if (!atEnd) {
        expect(
          columnEnds,
          hasLength(_columns),
          reason: '$reason: an empty column at ${position.pixels}',
        );
      }
    }
  }
}
