// What a list answers between new data and the layout for it, as to a widget
// that builds later in the same frame.
@TestOn('vm')
library;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_slivers/mz_slivers.dart';

import '../support/test_host.dart';

const _view = 500.0;

class _List {
  _List(this.t, {required this.layout, this.declared = false});

  final WidgetTester t;
  final MzSliverLayout layout;
  final bool declared;
  List<int> rows = [for (var i = 0; i < 300; i++) i];
  final Set<int> headers = {};

  final controller = ScrollController();
  final key = GlobalKey<MzSliverState>();

  MzSliverState get state => key.currentState!;

  double extentOf(int id) => 24.0 + (id * 37) % 60;

  /// Stops [before] the layout, when asked to.
  Future<void> show({EnginePhase before = EnginePhase.sendSemanticsUpdate}) =>
      t.pumpWidget(
        testHost(controller: controller, width: 300, height: _view, [
          MzSliver.builder(
            key: key,
            itemCount: rows.length,
            layout: layout,
            findChildIndexCallback: (key) {
              final i = rows.indexOf((key as ValueKey<int>).value);
              return i < 0 ? null : i;
            },
            itemKindBuilder: (i) => headers.contains(rows[i])
                ? const MzSliverItemKind.header(level: 0)
                : MzSliverItemKind.item,
            itemExtentBuilder: declared ? (i) => extentOf(rows[i]) : null,
            itemBuilder: (_, i) => SizedBox(
              key: ValueKey(rows[i]),
              height: extentOf(rows[i]),
              child: Text('${rows[i]}'),
            ),
          ),
        ]),
        phase: before,
      );

  Map<int, Offset> get places => {
    for (final text in t.widgetList<Text>(find.byType(Text)))
      int.parse(text.data!): t.getTopLeft(find.byWidget(text)),
  };

  void moveFirstToEnd(int count) =>
      rows = [...rows.skip(count), ...rows.take(count)];
}

void main() {
  testWidgets('a masonry of declared extents takes new data twice before it '
      'lays out', (t) async {
    final list = _List(
      t,
      layout: MzMasonryLayout.count(crossAxisCount: 2),
      declared: true,
    );
    addTearDown(list.controller.dispose);
    await list.show();
    // Row 9, which is on screen, is the last one, which has no place yet.
    list.moveFirstToEnd(10);
    await list.show(before: EnginePhase.build);
    list.moveFirstToEnd(3);
    await list.show();
    expect(t.takeException(), isNull);
    final places = list.places;
    await t.pumpWidget(const SizedBox());
    await list.show();
    expect(places, list.places);
  });

  testWidgets('a masonry of measured tiles tells no visible range for data it '
      'has not laid out', (t) async {
    final list = _List(t, layout: MzMasonryLayout.count(crossAxisCount: 2));
    addTearDown(list.controller.dispose);
    await list.show();
    final range = list.state.visibleRange();
    expect(range, isNotNull);
    list.moveFirstToEnd(2);
    await list.show(before: EnginePhase.build);
    expect(list.state.visibleRange(), isNull);
    expect(list.state.itemSpan(list.rows.length - 1), isNull);
    await list.show();
    expect(list.state.visibleRange()?.first, range!.first);
  });

  testWidgets('itemSpan answers for the place of a pinned header that new data '
      'moved away', (t) async {
    final list = _List(t, layout: const MzListLayout())
      ..headers.addAll([0, 50]);
    addTearDown(list.controller.dispose);
    await list.show();
    list.controller.jumpTo(200);
    await t.pump();
    expect(list.state.itemSpan(0)?.start, 0);
    list.rows = [200, ...list.rows.where((id) => id != 0 && id != 200), 0];
    await list.show(before: EnginePhase.build);
    expect(list.state.itemSpan(0)?.start, -200);
    await list.show();
    expect(t.takeException(), isNull);
  });

  testWidgets('a row under a header that new data brought can be revealed '
      'before the layout', (t) async {
    final list = _List(t, layout: MzMasonryLayout.count(crossAxisCount: 1));
    addTearDown(list.controller.dispose);
    await list.show();
    final row = t.renderObject(find.text('3'));
    list.rows = [...list.rows.where((id) => id != 3), 1000, 3];
    list.headers.add(1000);
    await list.show(before: EnginePhase.build);
    final viewport = RenderAbstractViewport.of(row);
    expect(viewport.getOffsetToReveal(row, 0).offset, isNonNegative);
    await list.show();
    expect(t.takeException(), isNull);
  });
}
