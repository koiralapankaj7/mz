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
  final controller = ScrollController();

  Future<void> show() {
    int? indexOf(Key key) {
      final i = rows.indexOf((key as ValueKey<int>).value);
      return i < 0 ? null : i;
    }

    Widget row(BuildContext _, int i) => SizedBox(
      key: ValueKey(rows[i]),
      height: heights[rows[i]],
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
