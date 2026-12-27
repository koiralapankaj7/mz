// Lists that measure their rows, with other content after them: a change of the
// rows moves those on screen above it only where the view has to follow the end
// of the scroll range, and never leaves the view past that end.
@TestOn('vm')
library;

import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_slivers/mz_slivers.dart';

import '../support/fuzz_seeds.dart';
import '../support/test_host.dart';

const _view = 500.0;
const _tolerance = 0.01;

/// What comes after the list that changes.
enum _After { nothing, padding, list, box }

/// What a step does before the layout of its frame.
enum _Step { change, scrollAndChange, jump }

class _Session {
  _Session(this.t, int seed) : r = Random(seed) {
    after = _After.values[seed % _After.values.length];
    grouped = r.nextInt(4) == 0;
    reverse = r.nextInt(4) == 0;
    masonry = r.nextInt(3) == 0;
    // Before a box, a held row and the end of the range can be at odds.
    anchoring = after != .box && r.nextBool();
    final (near, far) = r.nextBool() ? (300, 10) : (40, 60);
    lists = [
      [
        for (var i = 0; i < 40 + r.nextInt(300); i++)
          _row((i < 20 ? near : far) + r.nextInt(40).toDouble()),
      ],
      [for (var i = 0; i < r.nextInt(12); i++) _row(60)],
    ];
  }

  final WidgetTester t;
  final Random r;
  late final _After after;
  late final bool grouped;
  late final bool reverse;
  late final bool masonry;
  late final bool anchoring;

  /// The rows of the list that changes and of the one after it, by their ids.
  late final List<List<int>> lists;
  final Map<int, double> _heights = {};
  double _box = 80;
  final controller = ScrollController();

  /// The first row that the last change touched, and whether rows above the
  /// view went in it.
  int _changedFrom = 0;
  bool _wentAbove = false;

  @override
  String toString() =>
      '$after, grouped $grouped, reverse $reverse, masonry $masonry, '
      'anchoring $anchoring';

  int _row(double height) {
    final id = _heights.length;
    _heights[id] = height;
    return id;
  }

  Widget _list(int n) => MzSliver.builder(
    key: ValueKey('list $n'),
    itemCount: lists[n].length,
    scrollAnchoring: anchoring,
    layout: masonry
        ? MzMasonryLayout.count(crossAxisCount: 1)
        : const MzListLayout(),
    findChildIndexCallback: (key) {
      final i = lists[n].indexOf((key as ValueKey<int>).value);
      return i < 0 ? null : i;
    },
    itemBuilder: (_, i) => SizedBox(
      key: ValueKey(lists[n][i]),
      height: _heights[lists[n][i]],
      child: Text('${lists[n][i]}'),
    ),
  );

  Widget _host() {
    final slivers = [
      const SliverToBoxAdapter(child: SizedBox(height: 60)),
      if (after == .padding)
        SliverPadding(padding: const EdgeInsets.all(40), sliver: _list(0))
      else
        _list(0),
      if (after == .list) _list(1),
      if (after == .box) SliverToBoxAdapter(child: SizedBox(height: _box)),
    ];
    return testHost(
      controller: controller,
      reverse: reverse,
      height: _view,
      grouped ? [SliverMainAxisGroup(slivers: slivers)] : slivers,
    );
  }

  /// The rows on screen and how far they are from the view's start.
  Map<int, double> _shown() {
    final shown = <int, double>{};
    for (final element in find.byType(Text).evaluate()) {
      final box = element.renderObject! as RenderBox;
      final top = box.localToGlobal(.zero).dy;
      final bottom = top + box.size.height;
      if (top >= _view - _tolerance || bottom <= _tolerance) continue;
      final id = int.parse((element.widget as Text).data!);
      shown[id] = reverse ? _view - bottom : top;
    }
    return shown;
  }

  /// Takes rows from below the middle of the view (and some above it), makes
  /// them lower or gives them way to lower ones. In most changes what comes
  /// after the list grows by the height it lost.
  void _change(Iterable<int> shown) {
    final rows = lists[0];
    _wentAbove = false;
    final seen = [
      for (final id in shown)
        if (rows.contains(id)) rows.indexOf(id),
    ]..sort();
    final from = seen.isEmpty
        ? max(0, rows.length - 6)
        : seen[seen.length ~/ 2] + 1;
    _changedFrom = from;
    if (from >= rows.length) return;
    double sum(Iterable<int> ids) =>
        ids.fold(0, (sum, id) => sum + _heights[id]!);
    final before = sum(rows);
    final to = min(rows.length, from + 1 + r.nextInt(8));
    switch (r.nextInt(3)) {
      case 0:
        rows.removeRange(from, to);
      case 1:
        for (final id in rows.sublist(from, to)) {
          _heights[id] = max(5, _heights[id]! / 2);
        }
      default:
        rows.replaceRange(from, to, [
          for (var i = from; i < to; i++) _row(5 + r.nextInt(10).toDouble()),
        ]);
    }
    if (anchoring && seen.isNotEmpty && seen.first > 8 && r.nextBool()) {
      final count = 1 + r.nextInt(5);
      final at = r.nextInt(seen.first - count - 1);
      rows.removeRange(at, at + count);
      _changedFrom -= count;
      _wentAbove = true;
    }
    final lost = before - sum(rows);
    if (r.nextInt(3) == 0) return;
    _box += max(0, lost);
    lists[1].insert(r.nextInt(lists[1].length + 1), _row(max(5, lost)));
  }

  Future<void> run(int seed) async {
    await t.pumpWidget(_host());
    final position = controller.position;
    for (var step = 0; step < 20; step++) {
      if (r.nextInt(3) == 0) {
        position.jumpTo(position.maxScrollExtent);
        await t.pump();
      }
      await t.pumpAndSettle();
      final before = _shown();
      final at = position.pixels;
      final box = _box;
      final had = {...lists[0]};
      final kind = _Step.values[r.nextInt(_Step.values.length)];
      switch (kind) {
        case .jump:
          position.jumpTo(position.maxScrollExtent * r.nextDouble());
        case .scrollAndChange:
          final to = at + r.nextInt(200) - 100;
          position.jumpTo(to.clamp(0, position.maxScrollExtent));
          _change(before.keys);
        case .change:
          _change(before.keys);
      }
      final scrolled = position.pixels - at;
      if (after == .box && kind == .jump) {
        // Built anew, a masonry takes new estimates of its rows, also of the
        // same ones: an extent that changes as the box is laid out.
        await t.pump();
      } else {
        await t.pumpWidget(_host());
      }
      final reason =
          'seed $seed: $this, step $step: ${kind.name}, $at -> '
          '${position.pixels} of ${position.maxScrollExtent}';
      expect(t.takeException(), isNull, reason: reason);
      // No list knows how far a box after it reaches in the frame that changes
      // it, and the physics leave a position that scrolled in it.
      if (after == .box && kind == .scrollAndChange) continue;
      expect(
        position.pixels,
        lessThanOrEqualTo(position.maxScrollExtent + _tolerance),
        reason: reason,
      );
      // An anchor holds a row only while the view does not scroll.
      if (kind == .jump || _wentAbove && scrolled != 0) continue;
      final now = _shown();
      for (final MapEntry(key: id, value: top) in before.entries) {
        final row = lists[0].indexOf(id);
        if (row < 0 || row >= _changedFrom || !now.containsKey(id)) continue;
        expect(had, contains(id), reason: reason);
        final moved = now[id]! - (top - scrolled);
        // A list before a box knows the end only as the box was: it follows the
        // row no further, and the physics take the view to the end.
        final knownEnd = position.maxScrollExtent - (_box - box);
        if (after == .box && position.pixels + moved > knownEnd) break;
        // The view may have to follow the end up.
        final atEnd =
            (position.pixels - position.maxScrollExtent).abs() < _tolerance;
        expect(
          moved,
          atEnd ? greaterThan(-_tolerance) : closeTo(0, _tolerance),
          reason: '$reason, row $row',
        );
        break;
      }
    }
    await t.pumpWidget(const SizedBox());
    controller.dispose();
  }
}

void main() {
  testWidgets(
    'a row that takes the place of one a scroll in its frame took out '
    'of view moves the rows after it only by its extent',
    (t) async {
      for (final seed in fuzzSeeds(60)) {
        final r = Random(seed);
        final rows = [for (var id = 0; id < 80; id++) id];
        // No estimate, in 64ths of a pixel, is as high as a row.
        final heights = {for (final id in rows) id: 5.1 + r.nextInt(150)};
        final controller = ScrollController();
        Widget host() => testHost(controller: controller, height: _view, [
          MzSliver.builder(
            key: ValueKey('list $seed'),
            itemCount: rows.length,
            findChildIndexCallback: (key) {
              final i = rows.indexOf((key as ValueKey<int>).value);
              return i < 0 ? null : i;
            },
            itemBuilder: (_, i) => SizedBox(
              key: ValueKey(rows[i]),
              height: heights[rows[i]],
              child: Text('${rows[i]}'),
            ),
          ),
        ]);
        double topOf(int row) => t.getTopLeft(find.text('${rows[row]}')).dy;
        await t.pumpWidget(host());
        controller.jumpTo(1000 + r.nextInt(1000).toDouble());
        await t.pump();
        final shown = [
          for (var i = 0; i < rows.length; i++)
            if (find.text('${rows[i]}').evaluate().isNotEmpty && topOf(i) >= 0)
              i,
        ];
        final row = shown[1];
        final top = topOf(row);
        final scroll = topOf(row + 1) + r.nextInt(4);
        controller.jumpTo(controller.offset + scroll);
        rows[row] = heights.length;
        heights[rows[row]] = 1 + r.nextDouble();
        await t.pumpWidget(host());
        expect(
          topOf(row + 1),
          closeTo(top + heights[rows[row]]! - scroll, _tolerance),
          reason: 'seed $seed, row $row, scrolled by $scroll',
        );
        await t.pumpWidget(const SizedBox());
        controller.dispose();
      }
    },
  );

  testWidgets('a change leaves the rows above it in place', (t) async {
    for (final seed in fuzzSeeds(120)) {
      await _Session(t, seed).run(seed);
    }
  });
}
