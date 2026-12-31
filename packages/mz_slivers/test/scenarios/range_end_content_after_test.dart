// A list that gets shorter while what comes after it grows by as much leaves
// the view where it is: the scroll range did not change.
@TestOn('vm')
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_slivers/mz_slivers.dart';

import '../support/test_host.dart';

const _view = 400.0;

/// Where the two lists lie in their scroll view.
enum _Place { forward, reversed, group, beforeCenter }

/// How the lists know the heights of their rows.
enum _Heights { told, measured, masonry }

Widget _rows(
  List<int> rows, {
  _Heights heights = .measured,
  double Function(int row)? heightOf,
  MzExtentEasing? easing,
}) => MzSliver.builder(
  itemCount: rows.length,
  extentEasing: easing,
  layout: heights == .masonry
      ? MzMasonryLayout.count(crossAxisCount: 1)
      : const MzListLayout(),
  itemExtent: heights == .told ? 50 : null,
  itemBuilder: (_, i) => SizedBox(
    key: ValueKey(rows[i]),
    height: heightOf?.call(rows[i]) ?? 50,
    child: Text('row ${rows[i]}'),
  ),
);

Widget _host(
  ScrollController controller,
  List<Widget> slivers, {
  _Place place = .forward,
  double height = _view,
}) {
  const center = ValueKey('center');
  return testHost(
    controller: controller,
    height: height,
    reverse: place == .reversed,
    center: place == .beforeCenter ? center : null,
    switch (place) {
      .forward || .reversed => slivers,
      .group => [SliverMainAxisGroup(slivers: slivers)],
      .beforeCenter => [
        ...slivers.reversed,
        const SliverToBoxAdapter(
          key: center,
          child: SizedBox(height: _view),
        ),
      ],
    },
  );
}

List<int> _from(int first, int count) => [
  for (var i = first; i < first + count; i++) i,
];

/// Pumps [host] and scrolls it to the end of the content of [place].
Future<ScrollPosition> _atEnd(
  WidgetTester t,
  ScrollController controller,
  Widget host, [
  _Place place = .forward,
]) async {
  await t.pumpWidget(host);
  final position = controller.position;
  position.jumpTo(
    place == .beforeCenter
        ? position.minScrollExtent
        : position.maxScrollExtent,
  );
  await t.pump();
  return position;
}

void main() {
  late ScrollController controller;
  setUp(() => controller = ScrollController());
  tearDown(() => controller.dispose());

  for (final heights in _Heights.values) {
    for (final place in _Place.values) {
      testWidgets('rows that go to the next list, ${heights.name}, '
          '${place.name}', (t) async {
        final (a, b) = (_from(0, 30), _from(100, 10));
        Widget host() => _host(controller, place: place, [
          _rows(a, heights: heights),
          _rows(b, heights: heights),
        ]);
        final position = await _atEnd(t, controller, host(), place);
        final range = (position.minScrollExtent, position.maxScrollExtent);
        final at = position.pixels;

        b.addAll(a.sublist(5, 10));
        a.removeRange(5, 10);
        await t.pumpWidget(host());
        expect((position.minScrollExtent, position.maxScrollExtent), range);
        expect(position.pixels, at);
      });
    }
  }

  for (final place in _Place.values) {
    testWidgets('rows that go to the next list with eased extents, '
        '${place.name}', (t) async {
      final (a, b) = (_from(0, 30), _from(100, 10));
      Widget host() => _host(controller, place: place, [
        _rows(a, easing: const MzExtentEasing()),
        _rows(b, easing: const MzExtentEasing()),
      ]);
      final position = await _atEnd(t, controller, host(), place);
      final at = position.pixels;
      b.addAll(a.sublist(5, 10));
      a.removeRange(5, 10);
      await t.pumpWidget(host());
      expect(position.pixels, at);
    });
  }

  // Its corrections reach no viewport.
  for (final (name, hidden) in [
    ('offstage', (Widget list) => SliverOffstage(sliver: list)),
    (
      'invisible',
      (Widget list) =>
          SliverVisibility(visible: false, maintainState: true, sliver: list),
    ),
  ]) {
    testWidgets('a jump to rows that measure low before an $name list', (
      t,
    ) async {
      double heightOf(int row) => row < 40 ? 400 : 8;
      await t.pumpWidget(
        _host(controller, height: 600, [
          _rows(_from(0, 1200), heightOf: heightOf),
          hidden(_rows(_from(2000, 3))),
        ]),
      );
      final position = controller.position;
      position.jumpTo(position.maxScrollExtent * .98);
      await t.pump();
      expect(find.text('row 1199').hitTestable(), findsOneWidget);
      expect(position.pixels, position.maxScrollExtent);
    });
  }

  testWidgets('a row dropped at the end of the next list', (t) async {
    final (a, b) = (_from(0, 30), _from(100, 4));
    Widget host() => _host(controller, [_rows(a), _rows(b)]);
    await _atEnd(t, controller, host());
    final before = t.getTopLeft(find.text('row 27'));
    b.add(a.removeLast());
    await t.pumpWidget(host());
    expect(t.getTopLeft(find.text('row 27')), before);
    expect(t.getRect(find.text('row 29')).bottom, lessThanOrEqualTo(_view));
  });

  testWidgets('one section closes as the next opens', (t) async {
    var open = 0;
    Widget host() => _host(controller, [
      for (var n = 0; n < 2; n++) ...[
        const SliverToBoxAdapter(child: SizedBox(height: 40)),
        _rows(_from(n * 100, open == n ? 12 : 0)),
      ],
      const SliverToBoxAdapter(child: SizedBox(height: 40)),
    ]);
    final position = await _atEnd(t, controller, host());
    final at = position.pixels;
    open = 1;
    await t.pumpWidget(host());
    expect(position.pixels, at);
  });

  testWidgets('a box after the list grows as rows go', (t) async {
    var rows = 30;
    Widget host() => _host(controller, [
      _rows(_from(0, rows)),
      SliverToBoxAdapter(child: SizedBox(height: 100 + (30 - rows) * 50)),
    ]);
    final position = await _atEnd(t, controller, host());
    final at = position.pixels;
    rows = 26;
    await t.pumpWidget(host());
    expect(position.pixels, at);
  });

  testWidgets('the view shrinks as rows go', (t) async {
    var (rows, height) = (30, 600.0);
    Widget host() => _host(controller, height: height, [_rows(_from(0, rows))]);
    final position = await _atEnd(t, controller, host());
    final at = position.pixels;
    (rows, height) = (28, 300);
    await t.pumpWidget(host());
    expect(position.pixels, at);
  });

  group('rows that measure lower than estimated as the next', () {
    // The last rows of the first list give way to new ones of 10 px, estimated
    // at 50, and what comes after it grows by the 40 px each measures less.
    double heightOf(int row) => row >= 1000 ? 10 : 50;
    final low = _from(1000, 5);

    for (final place in _Place.values) {
      for (final heights in [_Heights.measured, _Heights.masonry]) {
        testWidgets('list grows, ${heights.name}, ${place.name}', (t) async {
          final (a, b) = (_from(0, 30), _from(100, 2));
          Widget host() => _host(controller, place: place, [
            _rows(a, heights: heights, heightOf: heightOf),
            _rows(b, heights: heights, heightOf: heightOf),
          ]);
          final position = await _atEnd(t, controller, host(), place);
          final at = position.pixels;
          a.replaceRange(25, 30, low);
          b.addAll(_from(102, 4));
          await t.pumpWidget(host());
          expect(position.pixels, at);
        });
      }
    }

    testWidgets('box grows', (t) async {
      final a = _from(0, 30);
      var box = 100.0;
      Widget host() => _host(controller, [
        _rows(a, heightOf: heightOf),
        SliverToBoxAdapter(child: SizedBox(height: box)),
      ]);
      final position = await _atEnd(t, controller, host());
      final at = position.pixels;
      a.replaceRange(25, 30, low);
      box += 200;
      await t.pumpWidget(host());
      expect(position.pixels, at);
    });

    for (final (what, by) in [('a step', 50.0), ('a jump', 1100.0)]) {
      testWidgets('list grows, in the frame of $what', (t) async {
        final (a, b) = (_from(0, 30), _from(100, 2));
        Widget host() => _host(controller, [
          _rows(a, heightOf: heightOf),
          _rows(b, heightOf: heightOf),
        ]);
        final position = await _atEnd(t, controller, host());
        final end = position.pixels;
        final before = t.getTopLeft(find.text('row 24')).dy;
        // The step goes up from the end, the jump down to it.
        final jumps = by > _view;
        if (jumps) {
          position.jumpTo(end - by);
          await t.pump();
        }
        position.jumpTo(jumps ? end : end - by);
        a.replaceRange(25, 30, low);
        b.addAll(_from(102, 4));
        await t.pumpWidget(host());
        expect(
          t.getTopLeft(find.text('row 24')).dy,
          jumps ? before : before + by,
        );
      });
    }
  });

  testWidgets('rows above the view and in it go to the next list', (t) async {
    // The rows on screen stay in place as those above them go, which leaves the
    // end of the range below the view.
    final (a, b) = (_from(0, 30), _from(100, 2));
    Widget host() => _host(controller, [
      MzSliver.builder(
        itemCount: a.length,
        scrollAnchoring: true,
        findChildIndexCallback: (key) {
          final i = a.indexOf((key as ValueKey<int>).value);
          return i < 0 ? null : i;
        },
        itemBuilder: (_, i) => SizedBox(
          key: ValueKey(a[i]),
          height: 50,
          child: Text('row ${a[i]}'),
        ),
      ),
      _rows(b),
    ]);
    await _atEnd(t, controller, host());
    final before = t.getTopLeft(find.text('row 25'));
    b.addAll([...a.sublist(5, 8), ...a.sublist(27)]);
    a
      ..removeRange(27, 30)
      ..removeRange(5, 8);
    await t.pumpWidget(host());
    expect(t.getTopLeft(find.text('row 25')), before);
  });

  testWidgets('a jump before a box over rows that measure lower ends at the '
      'end', (t) async {
    // Nothing in the view was on screen before, so nothing there moves.
    Widget host() => _host(controller, [
      _rows(_from(0, 1200), heightOf: (row) => row < 40 ? 400 : 8),
      const SliverToBoxAdapter(child: SizedBox(height: 100)),
    ]);
    final position = await _atEnd(t, controller, host());
    expect(position.pixels, position.maxScrollExtent);
    expect(position.pixels, greaterThan(0));
  });
}
