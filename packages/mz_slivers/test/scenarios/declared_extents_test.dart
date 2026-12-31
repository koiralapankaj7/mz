// Declared extents (`itemExtentBuilder`) are exact for every item, shown or
// not: the offset of an item is the sum of the extents before it, so an edit
// above moves the view by its real size and nothing else moves it. They are
// read when the data is new, never as the list scrolls or rebuilds with the
// same data version.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';

const double _viewport = 600;

/// Taller rows first, so that the first rows are no estimate for the rest.
double _heightOf(int id) => 30.0 + id * 37 % 97 + (id < 200 ? 60 : 0);

final _lists = <String, ({MzSliverLayout layout, bool grouped})>{
  'a list': (layout: const MzListLayout(), grouped: false),
  'a list with spacing': (
    layout: const MzListLayout(spacing: 7, padding: EdgeInsets.all(5)),
    grouped: false,
  ),
  'a grouped list': (layout: const MzListLayout(), grouped: true),
  'a grouped list with spacing': (
    layout: const MzListLayout(spacing: 7, padding: EdgeInsets.all(5)),
    grouped: true,
  ),
};

class _Host {
  _Host(this.layout, {required this.grouped, this.anchoring = false});

  final MzSliverLayout layout;
  final bool grouped;
  final bool anchoring;
  final controller = ScrollController();
  int reads = 0;

  bool isHeader(int id) => grouped && id % 250 == 0;

  double extentOf(int id) => isHeader(id) ? 41 : _heightOf(id);

  Widget build(List<int> ids, {Object? version, Map<int, double>? resized}) {
    double extentAt(int i) => resized?[ids[i]] ?? extentOf(ids[i]);
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 400,
          height: _viewport,
          child: CustomScrollView(
            controller: controller,
            slivers: [
              MzSliver.builder(
                itemCount: ids.length,
                layout: layout,
                scrollAnchoring: anchoring,
                dataVersion: version,
                itemKindBuilder: grouped
                    ? (i) => isHeader(ids[i])
                          ? const MzSliverItemKind.header(
                              level: 0,
                              pinned: false,
                            )
                          : MzSliverItemKind.item
                    : null,
                itemExtentBuilder: (i) {
                  reads++;
                  return extentAt(i);
                },
                findChildIndexCallback: (key) {
                  final i = ids.indexOf((key as ValueKey<int>).value);
                  return i < 0 ? null : i;
                },
                itemBuilder: (_, i) => Text('${ids[i]}', key: ValueKey(ids[i])),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

RenderMzSliver _render(WidgetTester tester) =>
    tester.renderObject(find.byType(MzSliver));

/// The rows on screen, by their label, and where they are.
Map<String, double> _shown(WidgetTester tester) => {
  for (final e in find.byType(Text).evaluate())
    if (tester.getRect(find.byWidget(e.widget)) case final rect
        when rect.bottom > 0 && rect.top < _viewport)
      (e.widget as Text).data!: rect.top,
};

void main() {
  for (final MapEntry(key: name, value: (:layout, :grouped))
      in _lists.entries) {
    testWidgets('$name places every item at the sum before it', (tester) async {
      for (final count in [4096, 4097, 20000]) {
        final host = _Host(layout, grouped: grouped);
        addTearDown(host.controller.dispose);
        final ids = List.generate(count, (i) => i);
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(host.build(ids));
        final render = _render(tester);
        const pad = 5.0;
        final spaced = (layout as MzListLayout).spacing > 0;
        var end = 0.0;
        for (var i = 0; i < count; i++) {
          if (spaced) end += i > 0 ? layout.spacing : pad;
          final (offset, extent, _, _) = render.debugItemLayout(i);
          expect(offset, closeTo(end, 1e-6), reason: 'item $i of $count');
          expect(extent, host.extentOf(i));
          end += extent;
        }
        if (spaced) end += pad;
        expect(render.geometry!.scrollExtent, closeTo(end, 1e-6));
      }
    });

    for (final version in [false, true]) {
      testWidgets('$name moves only by an edit above, '
          '${version ? 'with' : 'without'} a data version', (tester) async {
        final host = _Host(layout, grouped: grouped);
        addTearDown(host.controller.dispose);
        final ids = List.generate(5001, (i) => i);
        var v = 0;
        Future<void> show(List<int> ids, {Map<int, double>? resized}) async {
          v++;
          final version0 = version ? v : null;
          await tester.pumpWidget(
            host.build(ids, version: version0, resized: resized),
          );
          await tester.pumpAndSettle();
        }

        await show(ids);
        host.controller.jumpTo(100000);
        await tester.pump();
        final before = _shown(tester);
        await show([...ids]);
        expect(_shown(tester), before);
        await show([...ids, 9999]);
        expect(_shown(tester), before);
        await show(ids, resized: {4000: 300});
        expect(_shown(tester), before);
        // A taller row above: down by what it grew.
        await show(ids, resized: {10: _heightOf(10) + 13});
        final after = _shown(tester);
        for (final MapEntry(key: label, value: top) in before.entries) {
          if (after[label] case final now?) {
            expect(now, closeTo(top + 13, 1e-6), reason: label);
          }
        }
      });
    }
  }

  testWidgets('with scroll anchoring no edit moves the view', (tester) async {
    final host = _Host(const MzListLayout(), grouped: false, anchoring: true);
    addTearDown(host.controller.dispose);
    final ids = List.generate(5000, (i) => i);
    await tester.pumpWidget(host.build(ids, version: 0));
    host.controller.jumpTo(100000);
    await tester.pump();
    final before = _shown(tester);
    await tester.pumpWidget(host.build([9999, ...ids], version: 1));
    expect(_shown(tester), before);
    await tester.pumpWidget(host.build(ids.sublist(50), version: 2));
    expect(_shown(tester), before);
  });

  testWidgets('a million extents are read once, when the data is new', (
    tester,
  ) async {
    const count = 1000000;
    final host = _Host(const MzListLayout(), grouped: false);
    addTearDown(host.controller.dispose);
    final ids = List.generate(count, (i) => i);
    await tester.pumpWidget(host.build(ids, version: 0));
    expect(host.reads, inInclusiveRange(count, count + 60));

    // One piece holds them all: nothing is laid out per item.
    final render = _render(tester);
    expect(render.debugItemsLaidOut, 1);
    host.reads = 0;
    for (var frame = 0; frame < 30; frame++) {
      host.controller.jumpTo(host.controller.offset + 120);
      await tester.pump();
    }
    host.controller.jumpTo(40000000);
    await tester.pump();
    expect(host.reads, 0);

    // A rebuild with the same version asks for the mounted rows only.
    final mounted = render.itemChildren.length;
    await tester.pumpWidget(host.build(ids, version: 0));
    expect(host.reads, lessThanOrEqualTo(4 * mounted));
    expect(render.debugItemsLaidOut, 1);
  });
}
