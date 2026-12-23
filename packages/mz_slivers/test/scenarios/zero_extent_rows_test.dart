// Rows of no extent: the layout goes on past them until the view and its
// cache are filled or the data ends, however many there are. Those the data
// or the layout gives no extent are never built; those measured to have none
// stay built, as in SliverList, and the content of one may grow.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';

Widget _host(Widget sliver, {double width = 400}) => Directionality(
  textDirection: TextDirection.ltr,
  child: Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: width,
      height: 600,
      child: CustomScrollView(slivers: [sliver]),
    ),
  ),
);

RenderMzSliver _render(WidgetTester tester) =>
    tester.renderObject(find.byType(MzSliver, skipOffstage: false));

void main() {
  for (final declared in [false, true]) {
    for (final zeros in [1, 63, 64, 65, 600, 3000]) {
      for (final lead in [0, 5]) {
        testWidgets('$lead rows, $zeros rows of no extent '
            '(${declared ? 'declared' : 'measured'}), then rows', (
          tester,
        ) async {
          final count = lead + zeros + 30;
          double heightOf(int i) => i < lead || i >= lead + zeros ? 50 : 0;
          await tester.pumpWidget(
            _host(
              MzSliver.builder(
                itemCount: count,
                itemExtentBuilder: declared ? heightOf : null,
                itemBuilder: (_, i) => SizedBox(
                  key: ValueKey(i),
                  height: heightOf(i),
                  child: Text('$i'),
                ),
              ),
            ),
          );
          expect(
            tester.getTopLeft(find.byKey(ValueKey(lead + zeros))).dy,
            lead * 50,
          );
          final render = _render(tester);
          if (declared) {
            expect(render.geometry!.scrollExtent, (lead + 30) * 50);
          }
          final built = render.itemChildren.keys;
          expect(built, contains(count - 30));
          expect(built.any((i) => heightOf(i) == 0), !declared);
        });
      }
    }
  }

  testWidgets('a list of measured rows of no extent ends at zero', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        MzSliver.builder(
          itemCount: 10000,
          itemBuilder: (_, _) => const SizedBox.shrink(),
        ),
      ),
    );
    expect(_render(tester).geometry!.scrollExtent, 0);
  });

  testWidgets('a measured row of no extent shows once its content grows', (
    tester,
  ) async {
    final height = ValueNotifier<double>(0);
    addTearDown(height.dispose);
    await tester.pumpWidget(
      _host(
        MzSliver.builder(
          itemCount: 100,
          itemBuilder: (_, i) => i == 3
              ? ValueListenableBuilder(
                  valueListenable: height,
                  builder: (_, h, _) => SizedBox(height: h),
                )
              : SizedBox(height: 50, child: Text('$i')),
        ),
      ),
    );
    expect(tester.getTopLeft(find.text('4')).dy, 150);
    height.value = 70;
    await tester.pump();
    expect(tester.getTopLeft(find.text('4')).dy, 220);
  });

  testWidgets('cells of no width and rows of a zero item extent never build', (
    tester,
  ) async {
    var builds = 0;
    Widget list(MzSliverLayout layout, {bool grouped = false}) =>
        MzSliver.builder(
          itemCount: 100001,
          layout: layout,
          itemKindBuilder: grouped
              ? (i) => i == 0
                    ? const MzSliverItemKind.header(level: 0)
                    : MzSliverItemKind.item
              : null,
          itemBuilder: (_, i) {
            if (i > 0) builds++;
            return const SizedBox(height: 40);
          },
        );
    await tester.pumpWidget(_host(list(const MzListLayout(itemExtent: 0))));
    expect(builds, 0);
    await tester.pumpWidget(
      _host(
        width: 0,
        list(
          const MzGridLayout(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              mainAxisExtent: 60,
            ),
          ),
          grouped: true,
        ),
      ),
    );
    expect(builds, 0);
  });
}
