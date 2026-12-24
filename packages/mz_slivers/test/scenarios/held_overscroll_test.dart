// A finger that catches the view as it springs back from past the end of the
// content holds it there, also as the list lays out again.
@TestOn('vm')
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';

import '../support/test_host.dart';

enum _Place { alone, reversed, beforeCenter, beforeBox, beforeList }

/// Something that a tap could be for, so that no drag wins before it moves.
Widget _tappable(double height, [String? text]) => GestureDetector(
  behavior: .opaque,
  onTap: () {},
  child: SizedBox(height: height, child: text == null ? null : Text(text)),
);

void main() {
  for (final place in _Place.values) {
    for (final (change, grows, rowsAdded) in [
      ('nothing changes', false, 0),
      ('a row grows', true, 0),
      ('a row is added at the end', false, 1),
    ]) {
      testWidgets('${place.name}, $change', (t) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        const center = ValueKey('center');
        var version = 0;
        Widget list(int count) => MzSliver.builder(
          itemCount: count,
          dataVersion: version,
          itemBuilder: (_, i) => _tappable(
            grows && i == 28 ? 50.0 + version * 20 : 50,
            'row $i of $version',
          ),
        );
        Widget host() => testHost(
          controller: controller,
          theme: ThemeData(platform: .iOS),
          reverse: place == .reversed,
          center: place == .beforeCenter ? center : null,
          [
            list(40 + version * rowsAdded),
            if (place == .beforeCenter)
              SliverToBoxAdapter(key: center, child: _tappable(600)),
            if (place == .beforeBox) SliverToBoxAdapter(child: _tappable(70)),
            if (place == .beforeList) list(3),
          ],
        );
        await t.pumpWidget(host());
        final position = controller.position;
        final isBefore = place == .beforeCenter;
        double over() => isBefore
            ? position.minScrollExtent - position.pixels
            : position.pixels - position.maxScrollExtent;
        position.jumpTo(
          isBefore ? position.minScrollExtent : position.maxScrollExtent,
        );
        await t.pump();

        final down = isBefore || place == .reversed ? 1.0 : -1.0;
        final middle = t.getCenter(find.byType(CustomScrollView));
        final drag = await t.startGesture(middle);
        await drag.moveBy(Offset(0, down * 30));
        await drag.moveBy(Offset(0, down * 150));
        await t.pump();
        await drag.up();
        await t.pump(const Duration(milliseconds: 16));
        await t.pump(const Duration(milliseconds: 16));
        final hold = await t.startGesture(middle);
        await t.pump(const Duration(milliseconds: 16));
        expect(over(), greaterThan(20));
        expect(position.isScrollingNotifier.value, isFalse);

        final at = position.pixels;
        version++;
        await t.pumpWidget(host());
        await t.pump(const Duration(milliseconds: 16));
        // At most the row that grew moves it.
        expect(position.pixels, closeTo(at, grows ? 20 : 0));

        await hold.up();
        await t.pumpAndSettle();
        expect(over(), 0);
      });
    }
  }
}
