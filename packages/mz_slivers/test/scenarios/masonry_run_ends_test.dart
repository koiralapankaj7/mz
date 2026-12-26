// How far apart the columns of a masonry's runs end. Tiles laid out keep their
// columns as others above them are measured, so that a run can end uneven while
// its last tiles stay laid out: by less than two tiles as the view scrolls and
// jumps. Laid out anew it ends within a tile again, however uneven it was.
@TestOn('vm')
library;

import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';

import '../support/fuzz_seeds.dart';
import '../support/test_host.dart';

void main() {
  testWidgets('a scroll leaves them less than two tiles apart', (t) async {
    for (final seed in fuzzSeeds(80)) {
      final session = _Session(t, seed);
      await session.show();
      for (var step = 0; step < 14; step++) {
        if (session.random.nextInt(3) == 0) {
          await session.scrollTo(session.random.nextDouble() * session.end);
          session.expectEndsWithin(2, 'jump $step');
          continue;
        }
        final by = 40.0 + session.random.nextInt(200);
        final way = session.random.nextBool() ? by : -by;
        for (var k = 0; k < 12; k++) {
          await session.scrollTo(session.position.pixels + way);
          session.expectEndsWithin(2, 'scroll $step by $way');
        }
      }
      await session.dispose();
    }
  });

  // On the way up one column has all its tiles measured, with room left above
  // them, while the other column has the last tile that is not measured.
  testWidgets('nor further where one column is all measured first', (
    t,
  ) async {
    const heights = <double>[
      77, 169, 49, 26, 287, 136, 64, 95, 362, 64, 146, 413, //
      116, 63, 416, 95, 73, 127, 187, 121, 80, 39, 63, 350,
    ];
    final session = _Session.of(t, [
      ...heights,
      for (var i = 0; i < 12; i++) 100,
    ], perRun: heights.length);
    await session.show(height: 350);
    while (session.position.pixels < session.end) {
      await session.scrollTo(session.end);
    }
    while (session.position.pixels > 0) {
      await session.scrollTo(session.position.pixels - 150);
      session.expectEndsWithin(2, 'on the way up', 0);
    }
    await session.dispose();
  });

  testWidgets('they end within a tile again once laid out anew', (t) async {
    var uneven = 0;
    for (final seed in fuzzSeeds(40)) {
      final session = _Session(t, seed);
      await session.show();
      while (session.position.pixels < session.end) {
        await session.scrollTo(session.position.pixels + 300);
        session.expectEndsWithin(1, 'on the way down');
      }
      // The last tiles stay laid out as those out of view change.
      for (var k = 0; k < 20; k++) {
        session.changeAway();
        await session.scrollTo(session.end - 60 - session.random.nextInt(200));
        await session.scrollTo(session.end);
      }
      for (final run in session.runs) {
        if (session.apart(run) <= 1) continue;
        await session.changeStartOf(run);
        if (session.showsEndOf(run)) continue;
        uneven++;
        session.expectEndsWithin(1, 'run $run laid out anew', run);
      }
      await session.dispose();
    }
    expect(uneven, greaterThan(0), reason: 'else nothing had to even out');
  });
}

class _Session {
  _Session(this.tester, this.seed);

  _Session.of(this.tester, List<double> heights, {required int perRun})
    : seed = 0 {
    _perRun = perRun;
    _columns = 2;
    _heights = [for (final height in heights) ValueNotifier(height)];
  }

  final WidgetTester tester;
  final int seed;
  late final math.Random random = math.Random(seed);
  late final int _tall = 100 + random.nextInt(3) * 150;
  late int _perRun = 13 + random.nextInt(60);
  late int _columns = 2 + random.nextInt(3);
  late List<ValueNotifier<double>> _heights = [
    for (var i = 100 + random.nextInt(300); i > 0; i--)
      ValueNotifier(_height()),
  ];
  final ScrollController _controller = ScrollController();
  double _tallest = 0;

  double _height() {
    final most = random.nextInt(4) == 0 ? _tall : _tall ~/ 3;
    return 20.0 + random.nextInt(most);
  }

  bool _isHeader(int i) => i % _perRun == 0;

  ScrollPosition get position => _controller.position;

  double get end => position.maxScrollExtent;

  RenderMzSliver get _list => tester.renderObject(find.byType(MzSliver));

  Future<void> show({double height = 600}) => tester.pumpWidget(
    testHost(
      [
        MzSliver.builder(
          itemCount: _heights.length,
          layout: MzMasonryLayout.count(crossAxisCount: _columns),
          itemKindBuilder: (i) =>
              _isHeader(i) ? const .header(level: 0, pinned: false) : .item,
          itemBuilder: (_, i) => ValueListenableBuilder(
            key: ObjectKey(_heights[i]),
            valueListenable: _heights[i],
            builder: (_, height, _) => SizedBox(height: height),
          ),
        ),
      ],
      controller: _controller,
      height: height,
    ),
  );

  Future<void> scrollTo(double offset) async {
    _controller.jumpTo(offset.clamp(0, end));
    await tester.pump();
  }

  /// Gives the tiles right above those built another height.
  void changeAway() {
    final first = _list.itemChildren.keys.reduce(math.min);
    for (var i = math.max(0, first - 12); i < first; i++) {
      if (!_isHeader(i)) _heights[i].value = _height();
    }
  }

  /// The items the runs start after: their headers.
  List<int> get runs => [for (var i = 0; i < _heights.length; i += _perRun) i];

  /// Shows the start of [run] and gives its first tile another height.
  Future<void> changeStartOf(int run) async {
    await scrollTo(_list.items.offsetAt(run));
    if (run + 1 < _heights.length) _heights[run + 1].value += 10;
    await tester.pump();
  }

  /// Whether the last tile of [run] is laid out.
  bool showsEndOf(int run) => _list.itemChildren.keys.any(
    (i) => i == math.min(run + _perRun, _heights.length) - 1,
  );

  /// How far apart the columns of [run] end, in tallest tiles; 0 if it does
  /// not reach every column.
  double apart(int run) {
    final items = _list.items;
    for (final height in _heights) {
      _tallest = math.max(_tallest, height.value);
    }
    final ends = <double, double>{
      for (var i = run + 1; i < math.min(run + _perRun, _heights.length); i++)
        items.crossOffsetOf(i): items.offsetAt(i) + items.extentAt(i),
    };
    if (ends.length < _columns) return 0;
    final low = ends.values.reduce(math.max);
    return (low - ends.values.reduce(math.min)) / _tallest;
  }

  void expectEndsWithin(int tiles, String step, [int? run]) => expect(
    run == null ? runs.map(apart).reduce(math.max) : apart(run),
    lessThanOrEqualTo(tiles + 1e-9),
    reason: 'seed $seed, $step, at ${position.pixels} of $end',
  );

  Future<void> dispose() async {
    await tester.pumpWidget(const SizedBox());
    _controller.dispose();
    for (final height in _heights) {
      height.dispose();
    }
  }
}
