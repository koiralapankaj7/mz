import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_sliver_example/data/section_plan.dart';
import 'package:mz_sliver_example/pages/common/rows.dart';
import 'package:mz_slivers/mz_slivers.dart';

import 'support/gallery_harness.dart';

const _tallView = Size(1600, 1400);

void main() {
  group('tree', () {
    testWidgets('folders expand and collapse the right node after edits', (
      tester,
    ) async {
      await pumpPage(tester, 'tree', size: _tallView);
      expect(find.text('Folder 0.0'), findsOneWidget);
      await tester.tap(find.text('Folder 0.0'));
      await tester.pump();
      expect(find.text('File 0.0.0'), findsOneWidget);
      // Rows below the expanded folder moved; a reused row must still
      // toggle its own node.
      await tester.tap(find.text('Folder 0.1'));
      await tester.pump();
      expect(find.text('File 0.1.0'), findsOneWidget);
      await tester.tap(find.text('Folder 0.0'));
      await tester.pump();
      expect(find.text('File 0.0.0'), findsNothing);
      expect(find.text('File 0.1.0'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('jump to last row reveals it', (tester) async {
      await pumpPage(tester, 'tree');
      await tester.tap(find.text('Folder 0.0'));
      await tester.pump();
      expect(find.text('Folder 9'), findsNothing);
      await tapControl(tester, find.text('Jump to last row'));
      await tester.pumpAndSettle();
      final viewport = tester.getRect(demoScrollView);
      final row = tester.getRect(find.text('Folder 9'));
      expect(viewport.top <= row.top && row.bottom <= viewport.bottom, isTrue);
    });

    testWidgets('dropping a file onto a folder moves it there', (tester) async {
      await pumpPage(tester, 'tree', size: _tallView);
      await tester.tap(find.text('Folder 0.4'));
      await tester.pump();
      final handle = find.descendant(
        of: find
            .ancestor(of: find.text('File 0.4.0'), matching: find.byType(Row))
            .first,
        matching: find.byType(MzDragHandle),
      );
      final before = tester.getTopLeft(find.text('File 0.4.0'));
      await dragTo(tester, handle, tester.getCenter(find.text('Folder 1')));
      // Folder 1 opened and lists the file after its own subfolders.
      expect(find.text('Folder 1.4'), findsOneWidget);
      final moved = tester.getTopLeft(find.text('File 0.4.0'));
      expect(
        moved.dy,
        greaterThan(tester.getTopLeft(find.text('Folder 1.4')).dy),
      );
      // One level shallower: Folder 0.4 was depth 1, Folder 1 is depth 0.
      expect(moved.dx, before.dx - 24);
      expect(tester.takeException(), isNull);
    });
  });

  group('feed', () {
    Finder message(int n) => find.textContaining('Message $n.');

    Future<void> scrollToMiddle(WidgetTester tester) async {
      await tester.drag(demoScrollView, const Offset(0, -2000));
      await tester.pumpAndSettle();
    }

    int visibleMessage(WidgetTester tester) {
      final viewport = tester.getRect(demoScrollView);
      for (var n = 0; n < 400; n++) {
        final f = message(n);
        if (f.evaluate().isEmpty) continue;
        final top = tester.getTopLeft(f).dy;
        if (top > viewport.top + 100 && top < viewport.top + 300) return n;
      }
      throw StateError('no message in the middle of the viewport');
    }

    testWidgets('anchoring keeps visible rows still when rows are added '
        'or removed above', (tester) async {
      await pumpPage(tester, 'feed', sampleCount: 200);
      await scrollToMiddle(tester);
      final n = visibleMessage(tester);
      final before = tester.getTopLeft(message(n)).dy;
      await tapControl(tester, find.text('Add 5'));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(message(n)).dy, moreOrLessEquals(before));
      await tapControl(tester, find.text('Remove 5'));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(message(n)).dy, moreOrLessEquals(before));
    });

    testWidgets('without anchoring rows added above push content down', (
      tester,
    ) async {
      await pumpPage(tester, 'feed', sampleCount: 200);
      await tapControl(
        tester,
        find.byKey(const ValueKey('switch:Scroll anchoring')),
      );
      await scrollToMiddle(tester);
      final n = visibleMessage(tester);
      final before = tester.getTopLeft(message(n)).dy;
      await tapControl(tester, find.text('Add 5'));
      await tester.pumpAndSettle();
      final after = message(n).evaluate().isEmpty
          ? double.infinity
          : tester.getTopLeft(message(n)).dy;
      expect(after, greaterThan(before + 100));
    });
  });

  group('masonry', () {
    testWidgets('places tiles in several columns', (tester) async {
      await pumpPage(tester, 'masonry', sampleCount: 300);
      final lefts = {
        for (final element in inDemo(find.textContaining('Tile ')).evaluate())
          tester
              .getTopLeft(
                find.ancestor(
                  of: find.byWidget(element.widget),
                  matching: find.byType(Container),
                ),
              )
              .dx,
      };
      expect(lefts.length, greaterThanOrEqualTo(2));
      expect(tester.takeException(), isNull);
    });

    testWidgets('dragging a tile reorders the grid', (tester) async {
      await pumpPage(tester, 'masonry', sampleCount: 300);
      final handle = find.descendant(
        of: find.ancestor(
          of: find.text('Tile 0'),
          matching: find.byType(Stack),
        ),
        matching: find.byType(MzDragHandle),
      );
      final start = tester.getTopLeft(find.text('Tile 0'));
      await dragTo(tester, handle, tester.getCenter(find.text('Tile 4')));
      // Tile 0 left the first item, and the grid is at rest there.
      final moved = tester.getTopLeft(find.text('Tile 0'));
      expect(moved, isNot(start));
      await tester.pump(const Duration(seconds: 1));
      expect(tester.getTopLeft(find.text('Tile 0')), moved);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('heavy rows expand, collapse and swap layouts in every mode', (
    tester,
  ) async {
    await pumpPage(tester, 'heavy-rows', sampleCount: 600);
    for (final mode in const ['progressiveMounting', 'Immediate']) {
      await tapControl(tester, find.byKey(ValueKey('choice:Mounting:$mode')));
      await tester.pumpAndSettle();
      await tapControl(tester, find.text('Collapse all'));
      await tester.pumpAndSettle();
      expect(find.text('Row 0'), findsNothing);
      await tapControl(tester, find.text('Expand all'));
      await tester.pumpAndSettle();
      expect(find.text('Row 0'), findsOneWidget);
      await tapControl(tester, find.text('Grid'));
      await tester.pumpAndSettle();
      expect(find.text('Row 1'), findsOneWidget);
      await tapControl(tester, find.text('List'));
      await tester.pumpAndSettle();
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('revisionBuilder rebuilds only the edited row', (tester) async {
    await pumpPage(tester, 'indexed-data', sampleCount: 50);
    await tester.pumpAndSettle();
    expect(find.text('built 1×'), findsWidgets);
    await tapControl(tester, find.text('Star row 3'));
    await tester.pumpAndSettle();
    expect(find.text('built 2×'), findsOneWidget);
    await tapControl(tester, find.text('New instance'));
    await tester.pumpAndSettle();
    expect(find.text('built 2×'), findsOneWidget);
    expect(find.text('built 3×'), findsNothing);
    // Without revisions every mounted row rebuilds.
    await tapControl(
      tester,
      find.byKey(const ValueKey('switch:revisionBuilder')),
    );
    await tester.pumpAndSettle();
    expect(find.text('built 1×'), findsNothing);
  });

  testWidgets('layout swaps do not rebuild rows', (tester) async {
    await pumpPage(tester, 'layout-swap', sampleCount: 200);
    await tester.pumpAndSettle();
    String readout(String label) =>
        tester.widget<Text>(find.byKey(ValueKey('readout:$label'))).data!;
    await tapControl(tester, find.text('Reset counter'));
    await tester.pumpAndSettle();
    // Transition options are not data: nothing builds.
    await tapControl(tester, find.byKey(const ValueKey('switch:Animate')));
    await tapControl(tester, find.byKey(const ValueKey('choice:Curve:linear')));
    await tester.pumpAndSettle();
    expect(readout('Total'), '0');
    // Swaps mount newly visible rows once; no row builds twice.
    for (final layout in const ['Wide grid', 'List']) {
      await tapControl(
        tester,
        find.byKey(ValueKey('choice:Current layout:$layout')),
      );
      await tester.pumpAndSettle();
    }
    expect(int.parse(readout('Most builds of one row')), lessThanOrEqualTo(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('reveal brings an unmounted item below the pinned headers', (
    tester,
  ) async {
    await pumpPage(tester, 'reveal', sampleCount: 300);
    await tapControl(tester, find.text('Middle'));
    await tester.pumpAndSettle();
    final highlighted = inDemo(
      find.byWidgetPredicate(
        (w) => w is DecoratedBox && w.position == DecorationPosition.foreground,
      ),
    );
    final viewport = tester.getRect(demoScrollView);
    final item = tester.getRect(highlighted);
    expect(item.top, greaterThan(viewport.top));
    expect(item.bottom, lessThanOrEqualTo(viewport.bottom));
    expect(tester.takeException(), isNull);
  });

  testWidgets('reveal shows the last item with declared extents', (
    tester,
  ) async {
    await pumpPage(tester, 'reveal', sampleCount: 300);
    await tapControl(tester, find.text('Last'));
    await tester.pumpAndSettle();
    final position = tester
        .state<ScrollableState>(inDemo(find.byType(Scrollable)).first)
        .position;
    expect(position.pixels, closeTo(position.maxScrollExtent, 1));
  });

  testWidgets('reveal shows the last item of a measured list', (tester) async {
    await pumpPage(tester, 'reveal', sampleCount: 300);
    await tapControl(
      tester,
      find.byKey(const ValueKey('switch:Declared row extents')),
    );
    await tapControl(tester, find.text('Last'));
    await tester.pumpAndSettle();
    final position = tester
        .state<ScrollableState>(inDemo(find.byType(Scrollable)).first)
        .position;
    expect(position.pixels, closeTo(position.maxScrollExtent, 1));
  });

  testWidgets('reorder badges show the item of each row after a drop', (
    tester,
  ) async {
    await pumpPage(tester, 'reorder-list', sampleCount: 50);
    // The badge on the same line as [name].
    String badge(String name) {
      final y = tester.getCenter(find.text(name)).dy;
      final badges = inDemo(find.textContaining(RegExp(r'^item \d+$')));
      return badges
          .evaluate()
          .map((e) => e.widget as Text)
          .firstWhere(
            (text) => (tester.getCenter(find.byWidget(text)).dy - y).abs() < 24,
          )
          .data!;
    }

    expect(badge('Hugo Hughes'), 'item 2');
    final handle = find.descendant(
      of: find
          .ancestor(of: find.text('Ravi Silva'), matching: find.byType(Row))
          .first,
      matching: find.byType(MzDragHandle),
    );
    await dragTo(
      tester,
      handle.first,
      tester.getCenter(find.text('Marco Müller')),
    );
    // Rows above the drop moved up one item.
    expect(badge('Hugo Hughes'), 'item 1');
    expect(tester.takeException(), isNull);
  });

  testWidgets('section headers recount people after a cross-section drop', (
    tester,
  ) async {
    await pumpPage(tester, 'reorder-list', sampleCount: 50);
    Finder people(int n) => inDemo(
      find.byWidgetPredicate((w) => w is Text && w.data == '$n people'),
    );
    expect(people(12), findsNWidgets(2));
    final handle = find.descendant(
      of: find
          .ancestor(of: find.text('Ravi Silva'), matching: find.byType(Row))
          .first,
      matching: find.byType(MzDragHandle),
    );
    // Item 16, the third row of the second section.
    final target = inDemo(find.text('item 16'));
    await dragTo(tester, handle.first, tester.getCenter(target));
    expect(people(11), findsOneWidget);
    expect(people(13), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('dragging a section header moves the whole section', (
    tester,
  ) async {
    await pumpPage(tester, 'reorder-list', sampleCount: 50);
    final headers = inDemo(find.byType(GroupHeader));
    List<ItemEntry> shown() => [
      for (final e in headers.evaluate()) (e.widget as GroupHeader).entry,
    ];
    final before = shown();
    final first = before[0];
    final second = before[1];
    final firstRow = inDemo(find.text('Hugo Hughes'));
    final rowBelowFirst = tester.getTopLeft(firstRow).dy;
    final grip = find.descendant(
      of: find.ancestor(of: headers.at(1), matching: find.byType(Row)).first,
      matching: find.byType(MzDragHandle),
    );
    final start = tester.getCenter(grip);
    // The proxy's top a few pixels below the first header's top.
    final grab = start.dy - tester.getTopLeft(headers.at(1)).dy;
    final aim = tester.getTopLeft(headers.at(0)).dy + grab + 4;
    final gesture = await tester.startGesture(start);
    await gesture.moveBy(const Offset(0, 1));
    await tester.pumpAndSettle();
    for (var i = 1; i <= 10; i++) {
      await gesture.moveTo(
        Offset(start.dx, start.dy + (aim - start.dy) * i / 10),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pumpAndSettle();
    await gesture.up();
    await tester.pumpAndSettle();

    final after = shown();
    expect(after[0].id, second.id);
    expect(after[1].id, first.id);
    // Each header keeps its own people, so the counts are unchanged.
    expect(after[0].count, second.count);
    expect(after[1].count, first.count);
    // The first section's rows moved down with their header.
    expect(tester.getTopLeft(firstRow).dy, greaterThan(rowBelowFirst));
    expect(tester.takeException(), isNull);
  });

  testWidgets('resizing between the wide and narrow frames keeps the demo '
      'state', (tester) async {
    await pumpPage(tester, 'list', sampleCount: 200);
    await tester.drag(demoScrollView, const Offset(0, -900));
    await tester.pumpAndSettle();
    ScrollableState scrollable() => tester.state<ScrollableState>(
      find.descendant(of: demoScrollView, matching: find.byType(Scrollable)),
    );
    final before = scrollable();
    // Leaves under 860 px for the page: the controls collapse above it.
    tester.view.physicalSize = const Size(1000, 1000);
    await tester.pump();
    expect(scrollable(), same(before));
    expect(scrollable().position.pixels, greaterThan(0));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the focus page names the focused field', (tester) async {
    await pumpPage(tester, 'focus', sampleCount: 50);
    expect(find.text('nothing'), findsOneWidget);
    await tester.tap(
      find.byWidgetPredicate(
        (w) => w is TextField && w.controller?.text == 'Ravi Silva',
      ),
    );
    await tester.pump();
    expect(find.text('Ravi Silva · name'), findsOneWidget);
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('large data jumps reveal the item', (tester) async {
    await pumpPage(tester, 'large-data');
    await tapControl(tester, find.text('Last'));
    await tester.pumpAndSettle();
    final viewport = tester.getRect(demoScrollView);
    final row = tester.getRect(find.text('#999'));
    expect(viewport.top <= row.top && row.bottom <= viewport.bottom, isTrue);
    await tapControl(tester, find.text('Top'));
    await tester.pumpAndSettle();
    expect(find.text('#0'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reorder announcements name the moved person', (tester) async {
    // Announcements are sent only while assistive technology listens.
    final semantics = tester.ensureSemantics();
    await pumpPage(tester, 'accessibility', sampleCount: 50);
    await tester.tap(find.byTooltip('Move down').first);
    await tester.pumpAndSettle();
    // A move without a drag announces its drop only: there is no pickup.
    expect(find.textContaining('announce: Picked up'), findsNothing);
    expect(
      find.textContaining('announce: Moved Ravi Silva to position 2'),
      findsOne,
    );
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });

  testWidgets('section decoration presets paint rounded cards', (tester) async {
    await pumpPage(tester, 'section-backgrounds');
    final sliver = find.byType(MzSliver);
    // A section card: full width less the margins, radius 12.
    final card = paints
      ..something(
        (method, args) =>
            (method == #drawRRect || method == #drawDRRect) &&
            (args[0] as RRect).width > 600 &&
            (args[0] as RRect).tlRadiusX == 12,
      );
    expect(tester.renderObject(sliver), isNot(card));
    for (final style in [
      'Rounded card',
      'Outlined',
      'Gradient',
      'Padded card',
    ]) {
      await tapControl(tester, find.byKey(ValueKey('choice:Style:$style')));
      expect(tester.renderObject(sliver), card, reason: style);
    }
    await tapControl(tester, find.byKey(const ValueKey('switch:Cover header')));
    await tapControl(tester, find.byKey(const ValueKey('switch:Grid layout')));
    expect(tester.renderObject(sliver), card);
    expect(tester.takeException(), isNull);
  });

  testWidgets('accessible rows offer reorder as custom actions, not a '
      'handle node', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpPage(tester, 'accessibility', sampleCount: 50);
    // The handle icon has no label, so it adds no node of its own: its
    // nearest node is the row, which carries the move actions.
    final handle = inDemo(find.byIcon(Icons.drag_indicator)).at(1);
    final data = tester.getSemantics(handle).getSemanticsData();
    expect(data.customSemanticsActionIds, isNotEmpty);
    expect(data.label, isNotEmpty);
    semantics.dispose();
  });

  testWidgets('the semantics overlay lines up with the window', (tester) async {
    await pumpPage(tester, 'accessibility', sampleCount: 50);
    final before = tester.getTopLeft(demoScrollView);
    await tapControl(tester, find.text('Semantics overlay'));
    await tester.pumpAndSettle();
    // The debugger paints window coordinates: it must start at the origin.
    expect(tester.getTopLeft(find.byType(SemanticsDebugger)), Offset.zero);
    // The list stays where it was, still interactive.
    expect(tester.getTopLeft(demoScrollView), before);
    await tester.tap(find.byTooltip('Move down').first);
    await tester.pumpAndSettle();
    // The overlay turns semantics on, so the move is announced.
    expect(find.textContaining('announce: Moved'), findsOne);
    await tapControl(tester, find.text('Semantics overlay'));
    await tester.pumpAndSettle();
    expect(find.byType(SemanticsDebugger), findsNothing);
    expect(tester.takeException(), isNull);
  });

  group('phone width', () {
    Future<void> openOnPhone(WidgetTester tester, String id) async {
      await pumpPage(tester, id, sampleCount: 40, size: const Size(360, 740));
      final entry = find.byKey(ValueKey('nav:$id'));
      await tester.scrollUntilVisible(
        entry,
        200,
        scrollable: find.descendant(
          of: find.byKey(const ValueKey('nav-list')),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.ensureVisible(entry);
      await tester.pump();
      await tester.tap(entry);
      await tester.pumpAndSettle();
    }

    testWidgets('reorder grid tiles keep names clear of the drag handle', (
      tester,
    ) async {
      await openOnPhone(tester, 'reorder-grid');
      final handle = inDemo(find.byIcon(Icons.drag_indicator)).first;
      final tile = find.ancestor(of: handle, matching: find.byType(Row));
      final name = find
          .descendant(of: tile.first, matching: find.byType(Text))
          .first;
      expect(
        tester.getRect(name).right,
        lessThanOrEqualTo(tester.getRect(handle).left + 0.5),
      );
    });
  });

  group('keep-alive', () {
    int readout(WidgetTester tester, String label) {
      final row = find
          .ancestor(of: find.text(label), matching: find.byType(Row))
          .first;
      final texts = tester
          .widgetList<Text>(
            find.descendant(of: row, matching: find.byType(Text)),
          )
          .map((t) => t.data)
          .toList();
      return int.parse(texts.last!);
    }

    Future<void> scrollAwayAndBack(WidgetTester tester) async {
      final scrollable = tester.state<ScrollableState>(
        find
            .descendant(of: demoScrollView, matching: find.byType(Scrollable))
            .first,
      );
      final position = scrollable.position;
      position.jumpTo(position.maxScrollExtent);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      position.jumpTo(0);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
    }

    Future<void> bumpFirstRow(WidgetTester tester) async {
      await tester.tap(inDemo(find.text('Count 0')).first);
      await tester.pump();
      expect(inDemo(find.text('Count 1')), findsOneWidget);
    }

    testWidgets('a row that asks to stay alive keeps its state', (
      tester,
    ) async {
      await pumpPage(tester, 'keep-alive', sampleCount: 300);
      await bumpFirstRow(tester);
      await scrollAwayAndBack(tester);
      expect(inDemo(find.text('Count 1')), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 10));
      final alive = readout(tester, 'Alive');
      final disposed = readout(tester, 'Disposed');
      expect(disposed, greaterThan(0));
      expect(alive, lessThan(60));
    });

    testWidgets('without addAutomaticKeepAlives the row state is lost', (
      tester,
    ) async {
      await pumpPage(tester, 'keep-alive', sampleCount: 300);
      await tester.tap(
        find.byKey(const ValueKey('switch:addAutomaticKeepAlives')),
      );
      await tester.pump();
      await bumpFirstRow(tester);
      await scrollAwayAndBack(tester);
      expect(inDemo(find.text('Count 1')), findsNothing);
      expect(inDemo(find.text('Count 0')), findsWidgets);
    });

    testWidgets('rows that do not ask are released even when touched', (
      tester,
    ) async {
      await pumpPage(tester, 'keep-alive', sampleCount: 300);
      await tester.tap(
        find.byKey(const ValueKey('switch:Rows want keep-alive')),
      );
      await tester.pump();
      await bumpFirstRow(tester);
      await scrollAwayAndBack(tester);
      expect(inDemo(find.text('Count 1')), findsNothing);
    });

    testWidgets('a focused field stays alive while scrolled away', (
      tester,
    ) async {
      await pumpPage(tester, 'keep-alive', sampleCount: 300);
      await tester.tap(inDemo(find.byType(TextField)).first);
      await tester.pump();
      final scrollable = tester.state<ScrollableState>(
        find
            .descendant(of: demoScrollView, matching: find.byType(Scrollable))
            .first,
      );
      scrollable.position.jumpTo(scrollable.position.maxScrollExtent);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      tester.testTextInput.enterText('typed away');
      await tester.pump();
      scrollable.position.jumpTo(0);
      await tester.pump();
      expect(inDemo(find.text('typed away')), findsOneWidget);
    });
  });
}
