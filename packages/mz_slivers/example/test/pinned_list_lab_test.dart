import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_sliver_example/pinned_list_lab.dart';
import 'package:mz_slivers/mz_slivers.dart';

void main() {
  testWidgets('pinned list lab mounts MzSliver and unmounts cleanly', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: PinnedListLab()));
    await tester.pumpAndSettle();
    expect(find.byType(MzSliver), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });

  testWidgets('the lab switches to masonry and back with animation', (
    tester,
  ) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(1600, 1200);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: PinnedListLab()));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Masonry'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pumpAndSettle();
    final lefts = {
      for (final e in find.textContaining('Member #').evaluate())
        tester.getTopLeft(find.byWidget(e.widget)).dx.round(),
    };
    expect(lefts.length, greaterThanOrEqualTo(2));
    await tester.tap(find.byTooltip('List'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  for (final horizontal in [false, true]) {
    for (final mode in [
      'List',
      'Grid · 3 cols',
      'Grid · square',
      'Masonry',
      'Tree',
    ]) {
      testWidgets('$mode rows fit spaced, horizontal: $horizontal', (
        tester,
      ) async {
        tester.view
          ..devicePixelRatio = 1
          ..physicalSize = const Size(1100, 900);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(const MaterialApp(home: PinnedListLab()));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip(mode));
        await tester.tap(find.byTooltip(RegExp('^Spaced')));
        if (horizontal) {
          await tester.tap(find.byTooltip('Switch to horizontal scroll'));
        }
        await tester.pumpAndSettle();
        await tester.drag(
          find.byType(Scrollable).last,
          horizontal ? const Offset(-2000, 0) : const Offset(0, -2000),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  }

  for (final size in [
    const Size(1400, 900),
    const Size(1100, 900),
    const Size(390, 844),
  ]) {
    for (final reverse in [false, true]) {
      testWidgets('horizontal tree rows show beside the pinned chains at '
          '$size, reverse: $reverse', (tester) async {
        tester.view
          ..devicePixelRatio = 1
          ..physicalSize = size;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(const MaterialApp(home: PinnedListLab()));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Tree'));
        await tester.tap(find.byTooltip('Switch to horizontal scroll'));
        if (reverse) await tester.tap(find.byTooltip('Reverse off'));
        await tester.pumpAndSettle();
        tester
            .state<ScrollableState>(find.byType(Scrollable).last)
            .position
            .jumpTo(1500);
        await tester.pumpAndSettle();
        // Three headers lead and two footers trail; a row must still show.
        final uncovered = [
          for (final row in find.textContaining('Member #').evaluate())
            if (_hitsItself(tester, row)) row,
        ];
        expect(uncovered, isNotEmpty);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('rows take their colours from a dark theme', (tester) async {
    final dark = ThemeData(brightness: Brightness.dark);
    await tester.pumpWidget(
      MaterialApp(theme: dark, home: const PinnedListLab()),
    );
    await tester.pumpAndSettle();
    final row = tester.widget<Container>(
      find
          .ancestor(
            of: find.text('Member #1'),
            matching: find.byWidgetPredicate(
              (w) => w is Container && w.decoration is BoxDecoration,
            ),
          )
          .first,
    );
    final background = (row.decoration! as BoxDecoration).color;
    expect(background, dark.colorScheme.surface);
    expect(tester.takeException(), isNull);
  });

  testWidgets('city bands are not pale in a dark theme', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(brightness: Brightness.dark),
        home: const PinnedListLab(),
      ),
    );
    await tester.pumpAndSettle();
    final fills = [
      for (final w in tester.widgetList<Container>(find.byType(Container)))
        if (w.color case final color?) color,
      for (final w in tester.widgetList<ColoredBox>(find.byType(ColoredBox)))
        w.color,
    ];
    expect(fills, isNot(contains(Colors.indigo.shade50)));
    expect(fills, isNot(contains(Colors.indigo.shade100)));
  });
}

/// Whether a tap at the centre of [row] reaches it rather than an item
/// painted over it.
bool _hitsItself(WidgetTester tester, Element row) {
  final box = row.renderObject! as RenderBox;
  final center = box.localToGlobal(box.size.center(Offset.zero));
  final result = HitTestResult();
  tester.binding.hitTestInView(result, center, tester.view.viewId);
  return result.path.any((entry) => entry.target == box);
}
