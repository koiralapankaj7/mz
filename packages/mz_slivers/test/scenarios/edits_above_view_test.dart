// Measured rows that are inserted, moved or changed above the view, in lists
// whose rows declare no extent: how far that moves the rows on screen.
@TestOn('vm')
library;

import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_slivers/mz_slivers.dart';

import '../support/fuzz_seeds.dart';
import '../support/test_host.dart';

const _tolerance = 0.01;

/// A list of [rows] with random heights, shown scrolled to its middle.
class _List {
  _List(this.t, int seed, {this.ofFlutter = false}) : r = Random(seed) {
    for (final id in rows) {
      heights[id] = 20.0 + r.nextInt(90);
    }
  }

  final WidgetTester t;
  final Random r;
  final bool ofFlutter;
  final List<int> rows = [for (var id = 0; id < 120; id++) id];
  final Map<int, double> heights = {};
  final Set<int> keptAlive = {};
  int? header;
  final controller = ScrollController();

  Future<void> show() {
    int? indexOf(Key key) {
      final i = rows.indexOf((key as ValueKey<int>).value);
      return i < 0 ? null : i;
    }

    Widget row(BuildContext _, int i) => _Row(
      key: ValueKey(rows[i]),
      height: heights[rows[i]]!,
      keptAlive: keptAlive.contains(rows[i]),
      child: Text('${rows[i]}'),
    );
    return t.pumpWidget(
      testHost(controller: controller, height: 500, [
        if (ofFlutter)
          SliverList.builder(
            itemCount: rows.length,
            findChildIndexCallback: indexOf,
            itemBuilder: row,
          )
        else
          MzSliver.builder(
            itemCount: rows.length,
            itemKindBuilder: (i) =>
                rows[i] == header ? const .header(level: 0) : .item,
            findChildIndexCallback: indexOf,
            itemBuilder: row,
          ),
      ]),
    );
  }

  /// Shows the list and scrolls to its middle, so that all rows above are
  /// measured, or [jumps] there past most of them.
  Future<void> open({bool jumps = false}) async {
    await show();
    for (var at = jumps ? 2500.0 : 0.0; at <= 2500; at += 100) {
      controller.jumpTo(at);
      await t.pump();
    }
  }

  Future<void> close() async {
    await t.pumpWidget(const SizedBox());
    controller.dispose();
  }

  double? topOf(int id) {
    final row = find.text('$id');
    return row.evaluate().isEmpty ? null : t.getTopLeft(row).dy;
  }

  /// The first row whose top is on screen.
  int get first => rows.firstWhere((id) => (topOf(id) ?? -1) >= 0);
}

class _Row extends StatefulWidget {
  const _Row({
    required this.height,
    required this.keptAlive,
    required this.child,
    super.key,
  });

  final double height;
  final bool keptAlive;
  final Widget child;

  @override
  State<_Row> createState() => _RowState();
}

class _RowState extends State<_Row> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => widget.keptAlive;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return SizedBox(height: widget.height, child: widget.child);
  }
}

void main() {
  testWidgets('rows inserted next to the top of the view move those after them '
      'by their extents, as in SliverList', (t) async {
    for (final seed in fuzzSeeds(40)) {
      final moved = <double>[];
      var extent = 0.0;
      for (final ofFlutter in [true, false]) {
        final list = _List(t, seed, ofFlutter: ofFlutter);
        await list.open();
        final first = list.first;
        final before = list.topOf(first)!;
        final at = list.rows.indexOf(first) - list.r.nextInt(3);
        final fresh = [for (var k = 0; k <= list.r.nextInt(3); k++) 1000 + k];
        for (final id in fresh) {
          list.heights[id] = 20.0 + list.r.nextInt(90);
        }
        extent = fresh.fold(0, (sum, id) => sum + list.heights[id]!);
        list.rows.insertAll(at, fresh);
        await list.show();
        moved.add(list.topOf(first)! - before);
        await list.close();
      }
      expect(moved.first, closeTo(extent, _tolerance), reason: 'seed $seed');
      expect(moved.last, closeTo(extent, _tolerance), reason: 'seed $seed');
    }
  });

  testWidgets('a row above the view that grows as rows far above go moves no '
      'row on screen by what it grows', (t) async {
    for (final seed in fuzzSeeds(40)) {
      Future<double> movedBy({required bool grows}) async {
        final list = _List(t, seed);
        await list.open();
        final shown = list.rows.firstWhere((id) => (list.topOf(id) ?? 0) > 250);
        final before = list.topOf(shown)!;
        final above = list.rows[list.rows.indexOf(list.first) - 2];
        list.rows.removeRange(3, 5);
        if (grows) list.heights[above] = list.heights[above]! + 40;
        await list.show();
        final moved = list.topOf(shown)! - before;
        await list.close();
        return moved;
      }

      expect(
        await movedBy(grows: true),
        closeTo(await movedBy(grows: false), _tolerance),
        reason: 'seed $seed',
      );
    }
  });

  /// How far [change] of a list moves its first row on screen, which is at the
  /// index it gets.
  Future<double> movedBy(
    WidgetTester t,
    int seed,
    void Function(_List list, int first) change,
  ) async {
    final list = _List(t, seed);
    await list.open();
    final first = list.first;
    final before = list.topOf(first)!;
    change(list, list.rows.indexOf(first));
    await list.show();
    final moved = list.topOf(first)! - before;
    await list.close();
    return moved;
  }

  void grow(_List list, int row, double by) =>
      list.heights.update(list.rows[row], (height) => height + by);

  for (final (name, edit) in <(String, void Function(_List, int))>[
    ('goes', (list, first) => list.rows.removeAt(first - 4)),
    (
      'changes places with another',
      (list, first) =>
          list.rows.insert(first - 5, list.rows.removeAt(first - 4)),
    ),
  ]) {
    testWidgets('a row above the view that grows as one right above it $name '
        'moves no row on screen by what it grows', (t) async {
      for (final seed in fuzzSeeds(40)) {
        final both = await movedBy(t, seed, (list, first) {
          grow(list, first - 2, 40);
          edit(list, first);
        });
        final alone = await movedBy(t, seed, edit);
        expect(both, closeTo(alone, _tolerance), reason: 'seed $seed');
      }
    });
  }

  testWidgets('a row kept alive above rows that are not measured holds nothing '
      'when a scroll and new data bring it back', (t) async {
    for (final seed in fuzzSeeds(40)) {
      final list = _List(t, seed)..keptAlive.add(20);
      await list.show();
      // Row 20 is the last one measured, 750 px below the start of the view.
      while (find.text('20', skipOffstage: false).evaluate().isEmpty) {
        list.controller.jumpTo(list.controller.offset + 5);
        await t.pump();
      }
      // The next 200 px of rows are jumped over, then the scroll back reaches
      // row 20 again.
      list.controller.jumpTo(list.controller.offset + 1200);
      await t.pump();
      final first = list.first;
      final before = list.topOf(first)!;
      const scroll = -300.0;
      list.controller.jumpTo(list.controller.offset + scroll);
      list.rows.removeLast();
      await list.show();
      expect(
        list.topOf(first),
        closeTo(before - scroll, _tolerance),
        reason: 'seed $seed',
      );
      await list.close();
    }
  });

  // Nobody knows the key of a row that was never built, so for the layout it is
  // a new one, and the row that went for it another one.
  testWidgets('a row never shown that moves to right above the view moves the '
      'rows on screen as in SliverList', (t) async {
    for (final seed in fuzzSeeds(40)) {
      final moved = <double>[];
      for (final ofFlutter in [true, false]) {
        final list = _List(t, seed, ofFlutter: ofFlutter);
        list.heights
          ..updateAll((_, _) => 50)
          ..[30] = 20.0 + list.r.nextInt(90);
        await list.show();
        list.controller.jumpTo(3000);
        await t.pump();
        final first = list.first;
        final before = list.topOf(first)!;
        final at = list.rows.indexOf(first);
        list.rows.insert(at - 3, list.rows.removeAt(30));
        await list.show();
        moved.add(list.topOf(first)! - before);
        await list.close();
      }
      expect(moved.last, closeTo(moved.first, _tolerance), reason: '$seed');
    }
  });

  testWidgets(
    'rows inserted right after a header that its pin holds move those '
    'after them by their extents',
    (t) async {
      for (final seed in fuzzSeeds(40)) {
        final list = _List(t, seed)..header = 20;
        await list.show();
        while ((list.topOf(20) ?? 1) > 0) {
          list.controller.jumpTo(list.controller.offset + 5);
          await t.pump();
        }
        // The header's own place is 200 px above the view, in the cache area.
        for (var by = 0; by < 200; by += 50) {
          list.controller.jumpTo(list.controller.offset + 50);
          await t.pump();
        }
        final shown = list.rows.firstWhere((id) => (list.topOf(id) ?? 0) > 150);
        final before = list.topOf(shown)!;
        final fresh = [1000, 1001];
        for (final id in fresh) {
          list.heights[id] = 20.0 + list.r.nextInt(90);
        }
        list.rows.insertAll(21, fresh);
        await list.show();
        expect(list.topOf(20), 0, reason: 'seed $seed: the header pins');
        expect(
          list.topOf(shown)! - before,
          closeTo(list.heights[1000]! + list.heights[1001]!, _tolerance),
          reason: 'seed $seed',
        );
        await list.close();
      }
    },
  );

  testWidgets('a row above the view that moves far up moves no row on screen', (
    t,
  ) async {
    for (final seed in fuzzSeeds(40)) {
      final list = _List(t, seed);
      await list.open(jumps: true);
      final first = list.first;
      final before = list.topOf(first)!;
      final at = list.rows.indexOf(first) - 2;
      list.rows.insert(1, list.rows.removeAt(at));
      await list.show();
      expect(
        list.topOf(first),
        closeTo(before, _tolerance),
        reason: 'seed $seed',
      );
      await list.close();
    }
  });
}
