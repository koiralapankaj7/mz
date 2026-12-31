// Extents measured from built items stay with the items: with a key lookup
// they follow their keys through new data, on screen or not, else they stay
// by index. So an edit below the view moves nothing on screen, in any
// layout, and one above moves it by its real size, or by nothing with
// `scrollAnchoring`.

import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';

typedef _Item = ({int id, double extent});

/// Extents whose average drifts: the first 40 items are taller.
List<_Item> _items(int count) => [
  for (var id = 0; id < count; id++)
    (id: id, extent: 30.0 + id * 37 % 97 + (id < 40 ? 100 : 0)),
];

final _layouts = <String, (MzSliverLayout, bool, double)>{
  'list': (const MzListLayout(), false, 200),
  'grouped list': (const MzListLayout(), true, 200),
  'masonry': (MzMasonryLayout.count(crossAxisCount: 3), false, 60),
  'grouped masonry': (MzMasonryLayout.count(crossAxisCount: 3), true, 60),
};

/// Edits that leave every item on screen, and above it, as it was; `last` is
/// the last one on screen.
final _below = <String, List<_Item> Function(List<_Item> items, int last)>{
  'append': (items, _) => [...items, (id: 9000, extent: 50)],
  'insert': (items, last) =>
      [...items]..insert(last + 20, (id: 9000, extent: 50)),
  'remove': (items, last) => [...items]..removeAt(last + 20),
  'resize': (items, last) =>
      [...items]..[last + 20] = (id: items[last + 20].id, extent: 333),
  'equal data': (items, _) => [...items],
  'drop the tail': (items, last) => items.sublist(0, last + 30),
};

bool _isHeader(int id) => id % 10 == 0;

Widget _host(
  List<_Item> items,
  ScrollController controller,
  MzSliverLayout layout, {
  required bool grouped,
  Object? version,
  bool keyed = true,
  bool anchoring = false,
  bool Function(int id)? declares,
}) {
  final indexOf = {for (final (i, item) in items.indexed) item.id: i};
  return Directionality(
    textDirection: TextDirection.ltr,
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 400,
        height: 600,
        child: CustomScrollView(
          controller: controller,
          slivers: [
            MzSliver.builder(
              itemCount: items.length,
              layout: layout,
              dataVersion: version,
              scrollAnchoring: anchoring,
              itemKindBuilder: grouped
                  ? (i) => _isHeader(items[i].id)
                        ? const MzSliverItemKind.header(level: 0)
                        : MzSliverItemKind.item
                  : null,
              itemExtentBuilder: declares == null
                  ? null
                  : (i) => declares(items[i].id) ? items[i].extent : null,
              findChildIndexCallback: keyed
                  ? (key) => indexOf[(key as ValueKey<int>).value]
                  : null,
              itemBuilder: (_, i) => SizedBox(
                key: keyed ? ValueKey(items[i].id) : null,
                height: items[i].extent,
                child: Text('${items[i].id}'),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

Map<int, Offset> _shown(WidgetTester tester) => {
  for (final e in find.byType(Text).evaluate())
    if (tester.getRect(find.byWidget(e.widget)) case final rect
        when rect.bottom > 0 && rect.top < 600)
      int.parse((e.widget as Text).data!): rect.topLeft,
};

RenderMzSliver _render(WidgetTester tester) =>
    tester.renderObject(find.byType(MzSliver));

Future<void> _scroll(
  WidgetTester tester,
  ScrollController controller,
  double step,
) async {
  for (var k = 0; k < 40; k++) {
    controller.jumpTo(
      math.min(controller.offset + step, controller.position.maxScrollExtent),
    );
    await tester.pump();
  }
}

void main() {
  for (final MapEntry(key: name, value: (layout, grouped, step))
      in _layouts.entries) {
    for (final versioned in [false, true]) {
      for (final keyed in [false, true]) {
        testWidgets('$name, ${keyed ? 'keyed' : 'unkeyed'}, '
            '${versioned ? 'versioned' : 'unversioned'}: '
            'an edit below moves nothing', (tester) async {
          for (final MapEntry(key: edit, value: apply) in _below.entries) {
            final controller = ScrollController();
            addTearDown(controller.dispose);
            await tester.pumpWidget(const SizedBox());
            final items = _items(400);
            Widget host(List<_Item> items, int version) => _host(
              items,
              controller,
              layout,
              grouped: grouped,
              keyed: keyed,
              version: versioned ? version : null,
            );
            await tester.pumpWidget(host(items, 0));
            await _scroll(tester, controller, step);
            final before = _shown(tester);
            final changed = apply(items, before.keys.reduce(math.max));
            await tester.pumpWidget(host(changed, 1));
            expect(_shown(tester), before, reason: edit);
            await tester.pumpAndSettle();
            expect(_shown(tester), before, reason: '$edit, settled');
          }
        });
      }
    }
  }

  for (final anchoring in [false, true]) {
    testWidgets('an edit above moves the view by '
        '${anchoring ? 'nothing with scroll anchoring' : 'its size'}', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      const layout = MzListLayout();
      Widget host(List<_Item> items, int version) => _host(
        items,
        controller,
        layout,
        grouped: false,
        version: version,
        anchoring: anchoring,
      );
      final items = _items(400);
      await tester.pumpWidget(host(items, 0));
      await _scroll(tester, controller, 200);
      final before = _shown(tester);
      final size = items
          .take(3)
          .fold<double>(0, (sum, item) => sum + item.extent);
      await tester.pumpWidget(host(items.sublist(3), 1));
      final after = _shown(tester);
      for (final id in before.keys.toSet().intersection(after.keys.toSet())) {
        expect(
          after[id]!.dy,
          closeTo(before[id]!.dy - (anchoring ? 0 : size), 1e-6),
          reason: 'row $id',
        );
      }
      expect(after.keys, contains(before.keys.last));
      // The measured extents went with their rows.
      expect(_render(tester).items.measuredAt(0), items[3].extent);
    });
  }

  testWidgets('a row on screen that stops declaring its extent keeps the one '
      'it was laid out at', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final items = _items(400);
    Widget host(int version, {required bool Function(int id) declares}) =>
        _host(
          items,
          controller,
          const MzListLayout(),
          grouped: false,
          version: version,
          declares: declares,
        );
    await tester.pumpWidget(host(0, declares: (_) => true));
    // The first row is in the cache area above the view.
    controller.jumpTo(items[0].extent + 5);
    await tester.pump();
    final before = _shown(tester);
    await tester.pumpWidget(host(1, declares: (id) => id != 0));
    expect(_shown(tester), before);
    expect(_render(tester).items.measuredAt(0), items[0].extent);
  });
}
