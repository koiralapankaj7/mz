// Lists that are told the heights of their rows scroll as Flutter's
// SliverVariedExtentList does, whatever moves the view, changes the rows or
// comes after them. Only where that one stays past an end that came up in a
// frame that scrolled is the view brought back.
@TestOn('vm')
library;

import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_slivers/mz_slivers.dart';

import '../support/fuzz_seeds.dart';

/// Tells Flutter's list the extent of all rows, as [MzSliver] knows it.
class _Delegate extends SliverChildBuilderDelegate {
  _Delegate(super.builder, this.extents) : super(childCount: extents.length);

  final List<double> extents;

  @override
  double estimateMaxScrollOffset(int _, int _, double _, double _) =>
      extents.fold(0, (a, b) => a + b);
}

/// Where the view is after a frame of a session.
typedef _Frame = ({String step, double pixels, double min, double max});

const ValueKey<String> _center = ValueKey('center');

/// A scroll view of one to three lists, and what happens to it: the same for
/// the same seed, with either kind of list.
class _Session {
  _Session(this.t, int seed, {required this.mz}) : r = Random(seed) {
    center = r.nextInt(3) == 0;
    reverse = r.nextInt(3) == 0;
    horizontal = r.nextInt(4) == 0;
    nested = !center && !reverse && !horizontal && r.nextInt(4) == 0;
    physics = switch (r.nextInt(3)) {
      0 => const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
      1 => const ClampingScrollPhysics(),
      _ => const BouncingScrollPhysics(),
    };
    anchor = center && r.nextBool() ? 0.3 : 0.0;
    final short = r.nextInt(3) == 0;
    lists = [
      for (var n = 0; n < 1 + r.nextInt(3); n++)
        [for (var i = 0; i < r.nextInt(short ? 5 : 60); i++) _row()],
    ];
    box = r.nextInt(3) == 0;
  }

  final WidgetTester t;
  final bool mz;
  final Random r;
  late final bool center;
  late final bool reverse;
  late final bool horizontal;
  late final bool nested;
  late final ScrollPhysics physics;
  late final double anchor;
  late final bool box;

  /// The ids and heights of the rows of each list.
  late final List<List<(int, double)>> lists;
  int _nextId = 0;
  double view = 400;
  final controller = ScrollController();
  late StateSetter _setState;
  final frames = <_Frame>[];

  @override
  String toString() =>
      '$physics, center $center, reverse $reverse, horizontal $horizontal, '
      'nested $nested, box $box, anchor $anchor, ${lists.length} lists';

  double _height() => 10 + r.nextInt(180).toDouble();
  (int, double) _row() => (_nextId++, _height());

  Widget _list(int n) {
    final rows = lists[n];
    double extent(int i) => rows[i].$2;
    Widget item(BuildContext _, int i) =>
        SizedBox.expand(key: ValueKey(rows[i].$1));
    return mz
        ? MzSliver.builder(
            key: ValueKey('list $n'),
            itemCount: rows.length,
            itemExtentBuilder: extent,
            itemBuilder: item,
          )
        : SliverVariedExtentList(
            key: ValueKey('list $n'),
            itemExtentBuilder: (i, _) => i < rows.length ? extent(i) : null,
            delegate: _Delegate(item, [for (final row in rows) row.$2]),
          );
  }

  Widget _scrollView() {
    final slivers = <Widget>[
      for (var n = 0; n < lists.length; n++) ...[
        if (center && n == lists.length ~/ 2)
          const SliverToBoxAdapter(
            key: _center,
            child: SizedBox(height: 20, width: 20),
          ),
        _list(n),
      ],
      if (box) const SliverToBoxAdapter(child: SizedBox(height: 90, width: 90)),
    ];
    if (nested) {
      return NestedScrollView(
        controller: controller,
        headerSliverBuilder: (_, _) => [
          const SliverToBoxAdapter(child: SizedBox(height: 120)),
        ],
        body: CustomScrollView(physics: physics, slivers: slivers),
      );
    }
    return CustomScrollView(
      controller: controller,
      physics: physics,
      reverse: reverse,
      scrollDirection: horizontal ? Axis.horizontal : Axis.vertical,
      center: center ? _center : null,
      anchor: anchor,
      slivers: slivers,
    );
  }

  ScrollPosition get position => nested
      ? t
            .state<ScrollableState>(
              find
                  .descendant(
                    of: find.byType(NestedScrollView),
                    matching: find.byType(Scrollable),
                  )
                  .last,
            )
            .position
      : controller.position;

  Future<void> _pump(String step, [int ms = 16]) async {
    await t.pump(Duration(milliseconds: ms));
    final p = position;
    frames.add((
      step: step,
      pixels: p.pixels,
      min: p.minScrollExtent,
      max: p.maxScrollExtent,
    ));
  }

  /// Pumps a frame, with a change of the rows in one of [often].
  Future<void> _pumpMaybeChanged(String step, int often, int ms) async {
    final changed = r.nextInt(often) == 0;
    if (changed) _setState(_change);
    await _pump(changed ? '$step with a change' : step, ms);
  }

  void _change() {
    List<(int, double)> any() => lists[r.nextInt(lists.length)];
    switch (r.nextInt(5)) {
      case 0:
        final list = any();
        if (list.isEmpty) return;
        final at = r.nextInt(list.length);
        list.removeRange(at, min(list.length, at + 1 + r.nextInt(20)));
      case 1:
        final list = any();
        list.insertAll(r.nextInt(list.length + 1), [
          for (var i = 0; i < 1 + r.nextInt(10); i++) _row(),
        ]);
      case 2 when lists.length > 1:
        final (from, to) = (any(), any());
        if (from.isEmpty || identical(from, to)) return;
        final at = r.nextInt(from.length);
        final end = min(from.length, at + 1 + r.nextInt(10));
        final rows = from.sublist(at, end);
        from.removeRange(at, end);
        to.insertAll(r.nextInt(to.length + 1), rows);
      case 3:
        view = 250 + r.nextInt(300).toDouble();
      default:
        final list = any();
        if (list.isEmpty) return;
        final at = r.nextInt(list.length);
        list[at] = (list[at].$1, _height());
    }
  }

  Future<List<_Frame>> run() async {
    await t.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: StatefulBuilder(
            builder: (_, setState) {
              _setState = setState;
              return SizedBox(
                width: horizontal ? view : 300,
                height: horizontal ? 300 : view,
                child: _scrollView(),
              );
            },
          ),
        ),
      ),
    );
    await _pump('start');
    for (var step = 0; step < 14; step++) {
      await _step(step);
      await t.pumpAndSettle();
      await _pump('$step settled');
    }
    await t.pumpWidget(const SizedBox());
    controller.dispose();
    return frames;
  }

  Future<void> _step(int step) async {
    Offset along(double d) => horizontal ? Offset(d, 0) : Offset(0, d);
    const finger = Offset(150, 120);
    final p = position;
    switch (r.nextInt(6)) {
      case 0:
        final part = [0.0, 1.0, 1.0, r.nextDouble()][r.nextInt(4)];
        p.jumpTo(
          p.minScrollExtent + (p.maxScrollExtent - p.minScrollExtent) * part,
        );
        await _pumpMaybeChanged('$step jump', 4, 16);
      case 1:
        final gesture = await t.startGesture(finger);
        final sign = r.nextBool() ? 1.0 : -1.0;
        for (var i = 0; i < 8; i++) {
          await gesture.moveBy(along(sign * (10 + r.nextInt(60))));
          await _pumpMaybeChanged('$step drag $i', 8, 16);
        }
        await gesture.up();
        for (var i = 0; i < 6; i++) {
          await _pumpMaybeChanged('$step after the drag $i', 8, 40);
        }
      case 2:
        unawaited(
          p.animateTo(
            p.maxScrollExtent + r.nextInt(400) - 100,
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
          ),
        );
        for (var i = 0; i < 8; i++) {
          await _pumpMaybeChanged('$step animation $i', 8, 33);
        }
      case 3:
        await t.flingFrom(
          finger,
          along(r.nextBool() ? -100 : 100),
          1000 + r.nextInt(6000).toDouble(),
        );
        for (var i = 0; i < 12; i++) {
          await _pumpMaybeChanged('$step fling $i', 12, 50);
        }
      default:
        _setState(_change);
        await _pump('$step change');
        await _pump('$step after the change');
    }
  }
}

void main() {
  const tolerance = 0.01;
  bool same(double a, double b) => (a - b).abs() < tolerance;

  testWidgets('scrolls as SliverVariedExtentList', (t) async {
    for (final seed in fuzzSeeds(400)) {
      final flutter = await _Session(t, seed, mz: false).run();
      final session = _Session(t, seed, mz: true);
      final frames = await session.run();
      for (final (i, want) in flutter.indexed) {
        final got = frames[i];
        if (got.step == want.step &&
            same(got.pixels, want.pixels) &&
            same(got.min, want.min) &&
            same(got.max, want.max)) {
          continue;
        }
        final past =
            want.pixels > want.max + tolerance ||
            want.pixels < want.min - tolerance;
        final atEnd = same(got.pixels, got.max) || same(got.pixels, got.min);
        expect(
          past && atEnd,
          isTrue,
          reason:
              'seed $seed: $session\nbefore ${i == 0 ? null : frames[i - 1]}\n'
              'Flutter $want\ngot $got',
        );
        // The sessions go on from other places.
        break;
      }
    }
  }, timeout: const Timeout(Duration(minutes: 5)));
}
