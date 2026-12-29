// A header drag follows the columns where they show (columns/
// mz_column_reordering.dart): two crossings in one frame, a finger's hold
// over a header tooltip, a pinned column dropped on the scrolled body, the
// drag's edge auto-scroll, a narrow column over a wide one; the displaced
// columns start from where they showed, a pinned column between moved
// ones stays put, a column dragged out of its region leaves the others in
// place; a mouse drags at once and a finger after a hold on every
// platform; the dragged header lifts on a shadow; a finger's drag reports
// each crossing.
//
// Ported from test/legacy/columns/mz_column_drag_handle_test.dart, the
// long-press case of test/legacy/columns/mz_column_reordering_controller_test.dart and
// test/legacy/columns/mz_column_reordering_drag_test.dart. Contract
// changes: the app keeps the order (MzColumnReorderEnd.applyTo), so the
// order a drag shows is the solution's (the preview) and the app's after
// the End; the lifted column is a Draggable's copy of its header cell, on
// the theme's shadow token, and the rows show the column at its drop
// place (R13; legacy lifted the column's cells in every row). Legacy's
// "without a layout" cases drove a standalone MzColumnDragHandle over
// MzCellRows, deleted with every row outside a table (FL-35).

import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/columns/mz_column.dart' show mzLeavesOf;
import 'package:mz_table/src/header/mz_header_drag.dart';
import 'package:mz_table/src/rendering/mz_table_node.dart' show MzTableNode;

import '../support/table_harness.dart';

MzColumn _column(
  String id, {
  MzColumnPin pin = MzColumnPin.none,
  double width = 100,
  String? headerTooltip,
}) => MzColumn(
  id: id,
  title: 'H$id',
  width: MzColumnWidth.fixed(width),
  pin: pin,
  headerTooltip: headerTooltip,
  text: (i) => '$id$i',
);

/// An app that applies each move's End to its columns.
class _App {
  _App(this.columns);

  List<MzColumnNode> columns;
  final events = <MzColumnReorderEvent>[];
  final horizontal = ScrollController();

  List<Object> get ids => [for (final c in mzLeavesOf(columns)) c.id];

  Widget build() => StatefulBuilder(
    builder: (context, setState) => MzTable.builder(
      rowCount: 3,
      rowKey: (i) => i,
      columns: columns,
      itemExtent: 40,
      horizontalDetails: ScrollableDetails.horizontal(controller: horizontal),
      columnReordering: MzColumnReordering(
        behavior: MzColumnReorderBehavior.all,
        onReorder: (event) {
          events.add(event);
          if (event is MzColumnReorderEnd) {
            setState(() => columns = event.applyTo(columns));
          }
        },
      ),
    ),
  );
}

Future<_App> _pump(
  WidgetTester tester,
  List<MzColumnNode> columns, {
  double width = 600,
}) async {
  final app = _App(columns);
  addTearDown(app.horizontal.dispose);
  await pumpTable(tester, app.build(), size: Size(width, 400));
  return app;
}

/// The ids the table shows, start to end.
List<Object> _shown(WidgetTester tester) {
  final solution = solutionOf(tester);
  return [...solution.widthById.keys]..sort(
    (a, b) =>
        solution.shownSpanOf(a)!.$1.compareTo(solution.shownSpanOf(b)!.$1),
  );
}

double _left(WidgetTester tester, Object id) =>
    cellRect(tester, dataRow(1), id)!.left;

Future<TestGesture> _pickUp(WidgetTester tester, String label) async {
  final gesture = await tester.startGesture(tester.getCenter(find.text(label)));
  await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
  return gesture;
}

void main() {
  _goneMidGesture();

  testWidgets('two crossings in one frame move the dragged column', (
    tester,
  ) async {
    final app = await _pump(tester, [
      for (final id in ['a', 'b', 'c', 'd']) _column(id),
    ]);
    final gesture = await _pickUp(tester, 'Ha');
    // a's centre (50) over b, then over c, before the next frame.
    await gesture.moveBy(const Offset(110, 0));
    await gesture.moveBy(const Offset(100, 0));
    await tester.pump();
    expect(_shown(tester), ['b', 'c', 'a', 'd']);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(app.ids, ['b', 'c', 'a', 'd']);
    expect(_left(tester, 'a'), 200);
  });

  testWidgets("a finger's drag after a hold reports each crossing from "
      'where the last one left it', (tester) async {
    // Ported from test/legacy/columns/mz_column_reordering_controller_test
    // .dart ("long-press drag handle commits reorders without losing
    // pointer baseline after midflight transition").
    final app = await _pump(tester, [
      for (final id in ['a', 'b', 'c', 'd']) _column(id),
    ]);
    final gesture = await _pickUp(tester, 'Ha');
    // Over b's middle, then, in the next frame, over c's.
    await gesture.moveBy(const Offset(120, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(100, 0));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(
      [
        for (final e in app.events.whereType<MzColumnReorderUpdate>())
          (e.from, e.to),
      ],
      [(0, 1), (0, 2)],
      reason: 'from is where the drag began, to where it shows now',
    );
    expect(app.ids, ['b', 'c', 'a', 'd']);
  });

  testWidgets('a hold picks up a header that has a tooltip, after the '
      'pickup delay', (tester) async {
    // The tooltip shows on a long press too: the column's own hold must
    // win, or a touch user could never move the column.
    final app = await _pump(tester, [
      for (final id in ['a', 'b', 'c']) _column(id, headerTooltip: 'tip $id'),
    ]);
    final gesture = await _pickUp(tester, 'Ha');
    await gesture.moveBy(const Offset(110, 0));
    await tester.pump();
    expect(_shown(tester), ['b', 'a', 'c']);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(app.ids, ['b', 'a', 'c']);
    expect(find.text('tip a'), findsNothing);
  });

  testWidgets('a pinned column dropped on the scrolled body lands where '
      'it was dropped', (tester) async {
    final app = await _pump(tester, [
      _column('p', pin: MzColumnPin.leading),
      for (final id in ['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h']) _column(id),
    ]);
    // The body scrolled by 300: d shows at 100..200, e at 200..300.
    app.horizontal.jumpTo(300);
    await tester.pump();
    expect(_left(tester, 'd'), 100);

    final gesture = await _pickUp(tester, 'Hp');
    // p's centre (50) to 160, over d on screen.
    await gesture.moveBy(const Offset(110, 0));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(app.ids, ['a', 'b', 'c', 'd', 'p', 'e', 'f', 'g', 'h']);
    expect(_left(tester, 'p'), inInclusiveRange(0, 500));
  });

  testWidgets('the drag scrolls near the edge and the dragged header '
      'follows', (tester) async {
    final app = await _pump(tester, width: 400, [
      for (final id in ['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h']) _column(id),
    ]);
    final start = tester.getCenter(find.text('Ha'));
    final gesture = await _pickUp(tester, 'Ha');
    // Inside the edge zone, inside the row.
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(Offset((370 - start.dx) / 10, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(app.horizontal.offset, greaterThan(0));
    // The dragged header stays under the pointer: its copy is held at
    // its middle.
    final lifted = find.descendant(
      of: find.byType(MzHeaderDragFeedback),
      matching: find.byType(DecoratedBox),
    );
    expect(tester.getCenter(lifted).dx, moreOrLessEquals(370, epsilon: 1));
    // And moved onto the columns the scroll revealed.
    expect(_shown(tester).indexOf('a'), greaterThan(3));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(app.ids.indexOf('a'), greaterThan(3));
  });

  // Legacy's MzColumnDragThemeData.reorderShadowColor (st12 ruling).
  testWidgets("the lifted header's shadow is the theme's "
      "reorderShadowColor, else the tokens' shadow", (tester) async {
    const shadow = Color(0xff123456);
    for (final color in [shadow, null]) {
      final app = _App([
        for (final id in ['a', 'b']) _column(id),
      ]);
      addTearDown(app.horizontal.dispose);
      await pumpTable(
        tester,
        MzTableTheme.merge(
          data: MzTableThemeData(
            headerCellTheme: MzTableHeaderCellThemeData(
              reorderShadowColor: color,
            ),
          ),
          child: app.build(),
        ),
      );
      final gesture = await _pickUp(tester, 'Ha');
      await gesture.moveBy(const Offset(20, 0));
      await tester.pump();
      final lifted = tester.widget<MzHeaderDragFeedback>(
        find.byType(MzHeaderDragFeedback),
      );
      expect(
        lifted.shadowColor,
        color ??
            MzTableTokens.of(tester.element(find.byType(MzHeaderDragFeedback)))
                .colors
                .shadow,
      );
      await gesture.up();
      await tester.pumpAndSettle();
    }
  });

  testWidgets('a narrow column dragged over a wide one moves once', (
    tester,
  ) async {
    // a (0..50) next to b (50..250): a over b must not find b both before
    // and after the move, which flipped the two at every pointer event.
    final app = await _pump(tester, [
      _column('a', width: 50),
      _column('b', width: 200),
      _column('c'),
    ]);
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('Ha')),
      kind: PointerDeviceKind.mouse,
    );
    final orders = <String>[];
    for (var i = 0; i < 40; i++) {
      await gesture.moveBy(const Offset(5, 0));
      await tester.pump();
      final order = _shown(tester).join();
      if (orders.isEmpty || orders.last != order) orders.add(order);
    }
    // a's centre went from 25 to 225: it moved after b once, and stayed.
    expect(orders, ['abc', 'bac']);
    for (var i = 0; i < 40; i++) {
      await gesture.moveBy(const Offset(-5, 0));
      await tester.pump();
      final order = _shown(tester).join();
      if (orders.last != order) orders.add(order);
    }
    expect(orders, ['abc', 'bac', 'abc']);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(app.ids, ['a', 'b', 'c']);
  });

  testWidgets('displaced columns start from where they showed', (tester) async {
    // a 0..100, b 100..300, c 300..400.
    final app = await _pump(tester, [
      _column('a'),
      _column('b', width: 200),
      _column('c'),
    ]);
    final gesture = await _pickUp(tester, 'Ha');
    // a's centre (50) to 220, over b.
    await gesture.moveBy(const Offset(170, 0));
    await tester.pump();
    expect(_shown(tester), ['b', 'a', 'c']);
    // b slides from 100 to 0; c stays.
    expect(_left(tester, 'b'), moreOrLessEquals(100));
    expect(_left(tester, 'c'), moreOrLessEquals(300));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(app.ids, ['b', 'a', 'c']);
    expect(_left(tester, 'b'), 0);
    expect(_left(tester, 'a'), 200);
  });

  testWidgets('a pinned column between moved columns stays put', (
    tester,
  ) async {
    // Leaf order a, p, b, c; p pinned: on screen p, a, b, c.
    final app = await _pump(tester, [
      _column('a'),
      _column('p', pin: MzColumnPin.leading),
      _column('b'),
      _column('c'),
    ]);
    final gesture = await _pickUp(tester, 'Ha');
    // a's centre (150) to 260, over b.
    await gesture.moveBy(const Offset(110, 0));
    await tester.pump();
    expect(_shown(tester), ['p', 'b', 'a', 'c']);
    expect(_left(tester, 'p'), 0);
    // b slides from 200 to 100.
    expect(_left(tester, 'b'), moreOrLessEquals(200));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(_shown(tester), ['p', 'b', 'a', 'c']);
    expect(app.ids, ['p', 'b', 'a', 'c']);
    expect(_left(tester, 'p'), 0);
    expect(_left(tester, 'b'), 100);
    expect(_left(tester, 'a'), 200);
  });

  testWidgets('a column dragged out of its region lands where it is '
      "dropped, with that region's pin", (tester) async {
    // Leaf order a, b, c; a pinned to the end: on screen b, c ... a.
    final app = await _pump(tester, [
      _column('a', pin: MzColumnPin.trailing),
      _column('b'),
      _column('c'),
    ]);
    expect(_left(tester, 'b'), 0);
    // a's centre (550) back to 150: its start edge (100) is past c's
    // middle, not b's. Legacy gave a c's leaf slot (b, c, a: a after c);
    // the new table drops it before c, where it shows (st6g report).
    final gesture = await _pickUp(tester, 'Ha');
    for (var i = 0; i < 8; i++) {
      await gesture.moveBy(const Offset(-50, 0));
      await tester.pump();
    }
    await gesture.up();
    await tester.pumpAndSettle();
    expect(app.ids, ['b', 'a', 'c']);
    final a = mzLeavesOf(app.columns).firstWhere((c) => c.id == 'a');
    expect(a.pin, MzColumnPin.none, reason: 'it took the body');
    expect(_left(tester, 'b'), 0, reason: 'b stays where it showed');
    expect(_left(tester, 'a'), 100);
    expect(_left(tester, 'c'), 200);
  });

  testWidgets('a mouse drags a header at once, on any platform', (
    tester,
  ) async {
    final app = await _pump(tester, [_column('a'), _column('b')]);
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('Ha')),
      kind: PointerDeviceKind.mouse,
    );
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(const Offset(15, 0));
      await tester.pump();
    }
    expect(_shown(tester), ['b', 'a']);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(app.ids, ['b', 'a']);
  }, variant: TargetPlatformVariant.all());

  testWidgets('a finger drags a header after a hold, on any platform', (
    tester,
  ) async {
    final app = await _pump(tester, [_column('a'), _column('b')]);
    var gesture = await tester.startGesture(tester.getCenter(find.text('Ha')));
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(const Offset(15, 0));
      await tester.pump();
    }
    expect(_shown(tester), ['a', 'b']);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(app.ids, ['a', 'b']);

    gesture = await _pickUp(tester, 'Ha');
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(const Offset(15, 0));
      await tester.pump();
    }
    expect(_shown(tester), ['b', 'a']);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(app.ids, ['b', 'a']);
  }, variant: TargetPlatformVariant.all());

  testWidgets('the dragged header lifts on the shadow token over the '
      'others', (tester) async {
    await _pump(tester, [_column('a'), _column('b'), _column('c')]);
    expect(find.byType(MzHeaderDragFeedback), findsNothing);
    // Over half of b, short of its middle: a moves over b without a
    // reorder.
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('Ha')),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveBy(const Offset(40, 0));
    await tester.pump();
    final lifted = find.byType(MzHeaderDragFeedback);
    expect(lifted, findsOneWidget);
    final feedback = tester.widget<MzHeaderDragFeedback>(lifted);
    final tokens = MzTableTokens.of(tester.element(find.text('Hb')));
    expect(feedback.shadowColor, tokens.colors.shadow);
    // Over the others: the copy is in the overlay, above the table.
    expect(
      find.descendant(of: lifted, matching: find.text('Ha')),
      findsOneWidget,
    );
    expect(_shown(tester), ['a', 'b', 'c']);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.byType(MzHeaderDragFeedback), findsNothing);
  });

  group('screen reader moves follow the display order', () {
    // Ported from test/legacy/columns/mz_column_handle_semantics_test.dart
    // (its MzColumnDragHandle given a display order: in the table, the
    // header cell's moves).
    List<String> moves(WidgetTester tester, String label) => [
      for (final id
          in find.semantics
                  .byLabel(label)
                  .evaluate()
                  .single
                  .getSemanticsData()
                  .customSemanticsActionIds ??
              const <int>[])
        if (CustomSemanticsAction.getAction(id)?.label case final l?
            when l.startsWith('Move'))
          l,
    ];

    testWidgets('a column shown between a pinned one and another moves '
        'both ways', (tester) async {
      final semantics = tester.ensureSemantics();
      // c is pinned: on screen c, a, b.
      await _pump(tester, [
        _column('a'),
        _column('b'),
        _column('c', pin: MzColumnPin.leading),
      ]);
      expect(_shown(tester), ['c', 'a', 'b']);
      expect(moves(tester, 'Ha'), unorderedEquals(['Move left', 'Move right']));
      expect(moves(tester, 'Hc'), ['Move right']);
      semantics.dispose();
    });

    testWidgets('Move left takes the place shown to its left, pinned or '
        'not', (tester) async {
      final semantics = tester.ensureSemantics();
      final app = await _pump(tester, [
        _column('a'),
        _column('b'),
        _column('c', pin: MzColumnPin.leading),
      ]);
      final node = find.semantics.byLabel('Ha').evaluate().single;
      final left = node.getSemanticsData().customSemanticsActionIds!.firstWhere(
        (id) => CustomSemanticsAction.getAction(id)?.label == 'Move left',
      );
      node.owner!.performAction(node.id, SemanticsAction.customAction, left);
      await tester.pumpAndSettle();
      expect(_shown(tester), ['a', 'c', 'b']);
      final a = mzLeavesOf(app.columns).firstWhere((c) => c.id == 'a');
      expect(a.pin, MzColumnPin.leading, reason: 'it took the pinned place');
      semantics.dispose();
    });
  });

  // The drag holds the column's id only; the drop reads the app's column
  // as it is then (fa2-M3).
  testWidgets("a column drop never reports the dragged column's old pin", (
    tester,
  ) async {
    late StateSetter rebuild;
    final events = <MzColumnReorderEvent>[];
    var columns = <MzColumnNode>[
      for (final id in ['a', 'b', 'c', 'd'])
        MzColumn(
          id: id,
          title: id.toUpperCase(),
          width: const MzColumnWidth.fixed(100),
          text: (i) => '$id$i',
        ),
    ];
    await pumpTable(
      tester,
      StatefulBuilder(
        builder: (context, setState) {
          rebuild = setState;
          return MzTable.builder(
            rowCount: 20,
            columns: columns,
            columnReordering: MzColumnReordering(onReorder: events.add),
          );
        },
      ),
    );
    final g = await tester.startGesture(
      const Offset(50, 15),
      kind: PointerDeviceKind.mouse,
    );
    await g.moveBy(const Offset(20, 0));
    await tester.pump();
    await g.moveBy(const Offset(40, 0));
    await tester.pump();
    // A live change from elsewhere in the app: 'a' is now pinned leading.
    rebuild(
      () => columns = [
        for (final c in columns)
          if (c is MzColumn && c.id == 'a')
            c.copyWith(pin: MzColumnPin.leading)
          else
            c,
      ],
    );
    await tester.pump();
    await g.up();
    await tester.pump();
    final end = events.whereType<MzColumnReorderEnd>().single;
    final after = end.applyTo(columns);
    final a = after.whereType<MzColumn>().firstWhere((c) => c.id == 'a');
    expect(
      end.cancelled || a.pin == MzColumnPin.leading,
      isTrue,
      reason:
          "the drop wrote the pin read at drag start over the app's: $end "
          'pin ${end.pin}',
    );
  });
}

// Ported from the "handles disposed mid-gesture" group of
// test/legacy/columns/mz_column_values_handles_test.dart: a drag whose
// header cell or whose table goes is reported as cancelled, as a Draggable
// tells onDraggableCanceled of an unmounted one: once the frame is over, not
// while the tree is locked. The resize case is in
// mz_column_resizing_drag_test.dart.
void _goneMidGesture() {
  for (final how in ['its column', 'the table']) {
    testWidgets('a move whose header cell goes mid-drag ($how)', (
      tester,
    ) async {
      final events = <MzColumnReorderEvent>[];
      var shown = true;
      var columns = <MzColumnNode>[
        for (final id in ['a', 'b', 'c']) _column(id),
      ];
      late StateSetter set;
      await pumpTable(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            set = setState;
            return shown
                ? MzTable.builder(
                    rowCount: 3,
                    columns: columns,
                    columnReordering: MzColumnReordering(onReorder: events.add),
                  )
                : const SizedBox();
          },
        ),
      );
      final g = await tester.startGesture(
        tester.getCenter(find.text('Ha')),
        kind: PointerDeviceKind.mouse,
      );
      await g.moveBy(const Offset(30, 0));
      await tester.pump();
      await g.moveBy(const Offset(40, 0));
      await tester.pump();
      expect(events.last, isA<MzColumnReorderUpdate>());
      set(() {
        if (how == 'the table') {
          shown = false;
        } else {
          columns = columns.sublist(1);
        }
      });
      await tester.pump();
      // OverlayEntry.remove() during build/dispose completes on the next frame.
      await tester.pump();
      // Both unmounting the table and removing the dragged column cancel the
      // drag and remove overlay feedback before pointer-up.
      expect(find.byType(MzHeaderDragFeedback), findsNothing);
      await g.up();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final end = events.whereType<MzColumnReorderEnd>().single;
      expect(end.cancelled, isTrue);
      expect((end.from, end.to), (0, 0));
      expect(end.applyTo(columns), columns);
      expect(find.byType(MzHeaderDragFeedback), findsNothing);
    });
  }

  testWidgets(
    'dragging header with autoHeight: true does not throw layout error',
    (tester) async {
      final events = <MzColumnReorderEvent>[];
      await pumpTable(
        tester,
        MzTable.builder(
          rowCount: 3,
          header: const MzTableHeader(autoHeight: true),
          columns: [
            MzColumn(
              id: 'a',
              title: 'Alpha',
              width: const MzColumnWidth.fixed(100),
              text: (i) => 'a$i',
            ),
            MzColumn(
              id: 'b',
              title: 'Beta',
              width: const MzColumnWidth.fixed(100),
              text: (i) => 'b$i',
            ),
          ],
          columnReordering: MzColumnReordering(onReorder: events.add),
        ),
      );
      final g = await tester.startGesture(
        cellRect(tester, headerRow(), 'a')!.center,
        kind: PointerDeviceKind.mouse,
      );
      await g.moveBy(const Offset(120, 0));
      await tester.pump();
      await g.up();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(events.last, isA<MzColumnReorderEnd>());
    },
  );

  testWidgets('synchronous unmount inside onReorder does not throw', (
    tester,
  ) async {
    var show = true;
    await pumpTable(
      tester,
      StatefulBuilder(
        builder: (context, setState) => show
            ? MzTable.builder(
                rowCount: 2,
                columns: [
                  MzColumn(
                    id: 'a',
                    title: 'A',
                    width: const MzColumnWidth.fixed(100),
                    text: (i) => 'a$i',
                  ),
                  MzColumn(
                    id: 'b',
                    title: 'B',
                    width: const MzColumnWidth.fixed(100),
                    text: (i) => 'b$i',
                  ),
                ],
                columnReordering: MzColumnReordering(
                  onReorder: (e) {
                    if (e is MzColumnReorderEnd) setState(() => show = false);
                  },
                ),
              )
            : const SizedBox.shrink(),
      ),
    );
    final g = await tester.startGesture(
      cellRect(tester, headerRow(), 'a')!.center,
      kind: PointerDeviceKind.mouse,
    );
    await g.moveBy(const Offset(120, 0));
    await tester.pump();
    await g.up();
    await tester.pumpAndSettle();
    expect(show, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'touch long-press opens menu when only grouping is enabled and respects '
    'onColumnLongPress priority',
    (tester) async {
      Object? longPressed;
      var useCallback = false;
      late StateSetter rebuild;
      await pumpTable(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            return MzTable.builder(
              rowCount: 2,
              columns: [
                MzColumn(
                  id: 'a',
                  title: 'Alpha',
                  width: const MzColumnWidth.fixed(140),
                  text: (i) => 'a$i',
                ),
                MzColumn(
                  id: 'b',
                  title: 'Beta',
                  width: const MzColumnWidth.fixed(140),
                  text: (i) => 'b$i',
                ),
              ],
              grouping: MzTableGrouping(onGroupingChanged: (_) {}),
              columnMenu: const MzColumnMenu(),
              columnHiding: MzColumnHiding(onChanged: (_) {}),
              header: MzTableHeader(
                onColumnLongPress: useCallback
                    ? (c) => longPressed = c.id
                    : null,
              ),
            );
          },
        ),
      );
      final center = cellRect(tester, headerRow(), 'a')!.center;
      await tester.longPressAt(center);
      await tester.pumpAndSettle();
      expect(find.text('Hide column'), findsOneWidget);
      // Dismiss menu by tapping outside.
      await tester.tapAt(const Offset(5, 250));
      await tester.pumpAndSettle();

      // With onColumnLongPress set, hold calls the callback instead of menu.
      rebuild(() => useCallback = true);
      await tester.pump();
      await tester.longPressAt(center);
      await tester.pumpAndSettle();
      expect(longPressed, 'a');
      expect(find.text('Hide column'), findsNothing);
    },
  );

  testWidgets(
    'Escape cancels active reorder drag, removing columnReordering mid-drag '
    'cancels cleanly, and headerStyle padding is measured',
    (tester) async {
      final events = <MzColumnReorderEvent>[];
      var enabled = true;
      late StateSetter rebuild;
      await pumpTable(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            return MzTable.builder(
              rowCount: 2,
              columns: [
                MzColumn(
                  id: 'a',
                  title: 'Alpha',
                  width: const MzColumnWidth.fixed(100),
                  headerStyle: MzCellStyle.from(
                    padding: const EdgeInsets.all(6),
                  ),
                  text: (i) => 'a$i',
                ),
                MzColumn(
                  id: 'b',
                  title: 'Beta',
                  width: const MzColumnWidth.fixed(100),
                  text: (i) => 'b$i',
                ),
                MzColumn(
                  id: 'c',
                  title: 'Gamma',
                  width: const MzColumnWidth.fixed(100),
                  text: (i) => 'c$i',
                ),
              ],
              columnReordering: enabled
                  ? MzColumnReordering(onReorder: events.add)
                  : null,
            );
          },
        ),
      );
      // 1. Escape cancels active drag.
      final g1 = await tester.startGesture(
        cellRect(tester, headerRow(), 'a')!.center,
        kind: PointerDeviceKind.mouse,
      );
      await g1.moveBy(const Offset(120, 0));
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(events.whereType<MzColumnReorderEnd>().last.cancelled, isTrue);
      await g1.up();
      await tester.pumpAndSettle();

      // 2. Disabling columnReordering mid-drag cancels, reported.
      events.clear();
      final g2 = await tester.startGesture(
        cellRect(tester, headerRow(), 'a')!.center,
        kind: PointerDeviceKind.mouse,
      );
      await g2.moveBy(const Offset(120, 0));
      await tester.pump();
      rebuild(() => enabled = false);
      await tester.pump();
      await g2.up();
      await tester.pumpAndSettle();
      expect(events.whereType<MzColumnReorderEnd>().single.cancelled, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('dragging header column onto group panel completes cleanly', (
    tester,
  ) async {
    final grouped = <List<Object>>[];
    final cols = [_column('a', width: 120), _column('b', width: 120)];
    final grouping = MzTableGrouping(
      onGroupingChanged: (c) => grouped.add(c.columnIds),
    );
    await pumpTable(
      tester,
      Column(
        children: [
          MzTableGroupPanel(columns: cols, grouping: grouping),
          Expanded(
            child: MzTable.builder(
              rowCount: 2,
              columns: cols,
              grouping: grouping,
              columnReordering: MzColumnReordering(onReorder: (_) {}),
            ),
          ),
        ],
      ),
    );
    final g = await tester.startGesture(
      cellRect(tester, headerRow(), 'a')!.center,
      kind: PointerDeviceKind.mouse,
    );
    await g.moveTo(tester.getCenter(find.byType(MzTableGroupPanel)));
    await tester.pump();
    await g.up();
    await tester.pumpAndSettle();
    expect(grouped, [
      ['a'],
    ]);
  });

  testWidgets(
    'disabling columnReordering or removing dragged column mid-drag cancels '
    'cleanly on next move',
    (tester) async {
      var reorderOn = true;
      var showA = true;
      late StateSetter rebuild;
      await pumpTable(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            return MzTable.builder(
              rowCount: 2,
              columns: [
                if (showA) _column('a', width: 120),
                _column('b', width: 120),
                _column('c', width: 120),
              ],
              columnReordering: reorderOn
                  ? MzColumnReordering(onReorder: (_) {})
                  : null,
            );
          },
        ),
      );
      // 1. Disable columnReordering mid-drag and move -> hits line 783.
      final g1 = await tester.startGesture(
        cellRect(tester, headerRow(), 'a')!.center,
        kind: PointerDeviceKind.mouse,
      );
      await g1.moveBy(const Offset(60, 0));
      await tester.pump();
      rebuild(() => reorderOn = false);
      await tester.pump();
      await g1.moveBy(const Offset(30, 0));
      await tester.pump();
      await g1.up();
      await tester.pumpAndSettle();

      // 2. Re-enable, start drag on 'a', remove 'a' mid-drag, move -> line 787.
      rebuild(() => reorderOn = true);
      await tester.pump();
      final g2 = await tester.startGesture(
        cellRect(tester, headerRow(), 'a')!.center,
        kind: PointerDeviceKind.mouse,
      );
      await g2.moveBy(const Offset(60, 0));
      await tester.pump();
      rebuild(() => showA = false);
      await tester.pump();
      await g2.moveBy(const Offset(30, 0));
      await tester.pump();
      await g2.up();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Escape during column reorder immediately dismisses drag feedback and '
    'restores ghosted header before pointer-up',
    (tester) async {
      final events = <MzColumnReorderEvent>[];
      await pumpTable(
        tester,
        MzTable.builder(
          rowCount: 3,
          columns: [_column('a'), _column('b'), _column('c')],
          navigation: const MzTableNavigation.cells(),
          columnReordering: MzColumnReordering(onReorder: events.add),
        ),
      );
      await tester.tapAt(cellRect(tester, dataRow(0), 'a')!.center);
      await tester.pump();
      final gesture = await tester.startGesture(
        cellRect(tester, headerRow(), 'a')!.center,
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveBy(const Offset(120, 0));
      await tester.pump();
      expect(find.byType(MzHeaderDragFeedback), findsOneWidget);
      expect(
        find.byWidgetPredicate((w) => w is Opacity && w.opacity == 0.35),
        findsOneWidget,
      );

      // Press Escape while pointer is still down.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.byType(MzHeaderDragFeedback), findsNothing);
      expect(
        find.byWidgetPredicate((w) => w is Opacity && w.opacity == 0.35),
        findsNothing,
      );
      final ends = events.whereType<MzColumnReorderEnd>().toList();
      expect(ends, hasLength(1));
      expect(ends.single.cancelled, isTrue);

      // Moving and releasing the still-held pointer emits no duplicate End.
      await gesture.moveBy(const Offset(40, 0));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(events.whereType<MzColumnReorderEnd>(), hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'drop indicator stays visible when dragging past a group whose edge leaf '
    'is hidden and drop never splits the group',
    (tester) async {
      final events = <MzColumnReorderEvent>[];
      const indicatorColor = Color(0xffdd2200);
      await pumpTable(
        tester,
        MzTable.builder(
          rowCount: 2,
          columns: [
            _column('a'),
            MzColumnGroup(
              id: 'g',
              label: 'Group',
              children: [
                MzColumn(
                  id: 'g0',
                  title: 'Hg0',
                  width: const MzColumnWidth.fixed(100),
                  hidden: true,
                  text: (i) => 'g0$i',
                ),
                _column('g1'),
                MzColumn(
                  id: 'g2',
                  title: 'Hg2',
                  width: const MzColumnWidth.fixed(100),
                  hidden: true,
                  text: (i) => 'g2$i',
                ),
              ],
            ),
            _column('b'),
          ],
          columnReordering: MzColumnReordering(
            displaceColumns: false,
            dropIndicator: const MzLineDropIndicator(
              color: indicatorColor,
              thickness: 3,
            ),
            onReorder: events.add,
          ),
        ),
        size: const Size(400, 240),
      );

      List<Rect> indicatorRects() {
        final rects = <Rect>[];
        expect(
          find.byType(MzTableNode),
          paints..everything((method, args) {
            if (method == #drawRect &&
                (args[1] as Paint).color.toARGB32() ==
                    indicatorColor.toARGB32()) {
              rects.add(args[0] as Rect);
            }
            return true;
          }),
        );
        return rects;
      }

      // Drag 'a' right past visible 'g1' (group's trailing edge leaf 'g2' is
      // hidden): drop line paints at 'g1''s trailing edge (x=200), and drop
      // places 'a' after hidden 'g2' (not splitting group 'g').
      final gRight = await tester.startGesture(
        cellRect(tester, headerRow(), 'a')!.center,
        kind: PointerDeviceKind.mouse,
      );
      await gRight.moveBy(const Offset(120, 0));
      await tester.pump();
      final rightRects = indicatorRects();
      expect(rightRects, hasLength(1));
      expect(rightRects.single.center.dx, closeTo(200, 1));
      await gRight.up();
      await tester.pumpAndSettle();
      final endRight = events.whereType<MzColumnReorderEnd>().last;
      expect(endRight.cancelled, isFalse);
      expect(endRight.order, ['g0', 'g1', 'g2', 'a', 'b']);

      // Drag 'b' left past visible 'g1' (group's leading edge leaf 'g0' is
      // hidden): drop line paints at 'g1''s leading edge (x=100), and drop
      // places 'b' before hidden 'g0'.
      events.clear();
      final gLeft = await tester.startGesture(
        cellRect(tester, headerRow(), 'b')!.center,
        kind: PointerDeviceKind.mouse,
      );
      await gLeft.moveBy(const Offset(-120, 0));
      await tester.pump();
      final leftRects = indicatorRects();
      expect(leftRects, hasLength(1));
      expect(leftRects.single.center.dx, closeTo(100, 1));
      await gLeft.up();
      await tester.pumpAndSettle();
      final endLeft = events.whereType<MzColumnReorderEnd>().last;
      expect(endLeft.cancelled, isFalse);
      expect(endLeft.order, ['a', 'b', 'g0', 'g1', 'g2']);
    },
  );

  testWidgets(
    'displaceColumns with MzHighlightDropIndicator highlights target slot '
    'instead of displaced neighbor',
    (tester) async {
      const highlight = Color(0x4400aa55);
      await pumpTable(
        tester,
        MzTable.builder(
          rowCount: 2,
          columns: [_column('a'), _column('b'), _column('c')],
          columnReordering: MzColumnReordering(
            animationStyle: AnimationStyle.noAnimation,
            dropIndicator: const MzHighlightDropIndicator(color: highlight),
            onReorder: (_) {},
          ),
        ),
        size: const Size(400, 200),
      );
      final gesture = await tester.startGesture(
        cellRect(tester, headerRow(), 'a')!.center,
        kind: PointerDeviceKind.mouse,
      );
      // Drag 'a' past 'b': 'b' slides to 0..100, 'a''s target slot is 100..200.
      await gesture.moveBy(const Offset(120, 0));
      await tester.pump();
      final highlighted = <Rect>[];
      expect(
        find.byType(MzTableNode),
        paints..everything((method, args) {
          if (method == #drawRect &&
              (args[1] as Paint).color.toARGB32() == highlight.toARGB32()) {
            highlighted.add(args[0] as Rect);
          }
          return true;
        }),
      );
      expect(highlighted, hasLength(1));
      expect(highlighted.single.left, 100);
      expect(highlighted.single.right, 200);
      await gesture.up();
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'disposing MzTable mid-column-reorder drag cancels drag and removes '
    'MzHeaderDragFeedback from root Overlay',
    (tester) async {
      var mounted = true;
      late StateSetter rebuild;
      await pumpTable(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            return mounted
                ? MzTable.builder(
                    rowCount: 2,
                    columns: [_column('a'), _column('b'), _column('c')],
                    columnReordering: MzColumnReordering(onReorder: (_) {}),
                  )
                : const SizedBox.shrink();
          },
        ),
        size: const Size(400, 200),
      );
      final gesture = await tester.startGesture(
        cellRect(tester, headerRow(), 'a')!.center,
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveBy(const Offset(40, 0));
      await tester.pump();
      expect(find.byType(MzHeaderDragFeedback), findsOneWidget);

      // Unmount MzTable while drag is still active (before pointer up).
      rebuild(() => mounted = false);
      await tester.pump();
      await tester.pump();
      expect(find.byType(MzHeaderDragFeedback), findsNothing);
      expect(tester.takeException(), isNull);

      await gesture.up();
      await tester.pumpAndSettle();
      expect(find.byType(MzHeaderDragFeedback), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'group-collapsing the dragged column mid-column-reorder cancels drag '
    'cleanly without emitting MzColumnReorderEnd(from: -1, to: -1)',
    (tester) async {
      final events = <MzColumnReorderEvent>[];
      var expanded = true;
      late StateSetter rebuild;
      await pumpTable(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            return MzTable.builder(
              rowCount: 2,
              columns: [
                MzColumnGroup(
                  id: 'grp',
                  collapsible: true,
                  expanded: expanded,
                  children: [
                    MzColumn(
                      id: 'sum',
                      title: 'Sum',
                      width: const MzColumnWidth.fixed(100),
                      text: (i) => 's$i',
                    ),
                    MzColumn(
                      id: 'detail',
                      title: 'Detail',
                      groupShow: MzColumnGroupShow.open,
                      width: const MzColumnWidth.fixed(100),
                      text: (i) => 'd$i',
                    ),
                  ],
                ),
                _column('other'),
              ],
              columnReordering: MzColumnReordering(onReorder: events.add),
            );
          },
        ),
        size: const Size(400, 200),
      );
      final gesture = await tester.startGesture(
        cellRect(tester, headerRow(), 'detail')!.center,
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveBy(const Offset(40, 0));
      await tester.pump();
      expect(find.byType(MzHeaderDragFeedback), findsOneWidget);
      expect(events.whereType<MzColumnReorderStart>(), hasLength(1));

      // Collapse the group hiding 'detail' mid-drag.
      rebuild(() => expanded = false);
      await tester.pump();
      await tester.pump();
      expect(find.byType(MzHeaderDragFeedback), findsNothing);

      await gesture.moveBy(const Offset(30, 0));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final gone = events.whereType<MzColumnReorderEnd>().single;
      expect(gone.cancelled, isTrue);
      expect((gone.from, gone.to), (1, 1));
      events.clear();

      // Subsequent drag on remaining column works normally.
      final g2 = await tester.startGesture(
        cellRect(tester, headerRow(), 'other')!.center,
        kind: PointerDeviceKind.mouse,
      );
      await g2.moveBy(const Offset(-120, 0));
      await tester.pump();
      await g2.up();
      await tester.pumpAndSettle();
      expect(events.whereType<MzColumnReorderEnd>(), hasLength(1));
      expect(events.whereType<MzColumnReorderEnd>().single.from, isNot(-1));
    },
  );

  testWidgets(
    'ghost-mode column drag on widget cells retains and releases OpacityLayer '
    'without leaking engine layer handles',
    (tester) async {
      var mode = MzDragSourceMode.ghost;
      late StateSetter rebuild;
      await pumpApp(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            return MzTable.builder(
              rowCount: 4,
              rowKey: (i) => i,
              itemExtent: 40,
              columns: [
                MzColumn(
                  id: 'a',
                  title: 'A',
                  width: const MzColumnWidth.fixed(100),
                  cellBuilder: (_, cell) => Text('A${cell.row}'),
                ),
                MzColumn(
                  id: 'b',
                  title: 'B',
                  width: const MzColumnWidth.fixed(100),
                  cellBuilder: (_, cell) => Text('B${cell.row}'),
                ),
                MzColumn(
                  id: 'c',
                  title: 'C',
                  width: const MzColumnWidth.fixed(100),
                  cellBuilder: (_, cell) => Text('C${cell.row}'),
                ),
              ],
              columnReordering: MzColumnReordering(
                sourceMode: mode,
                onReorder: (_) {},
              ),
            );
          },
        ),
        size: const Size(360, 240),
      );

      final gesture = await tester.startGesture(
        cellRect(tester, headerRow(), 'a')!.center,
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveBy(const Offset(40, 0));
      await tester.pump();
      // Move several frames while ghost OpacityLayer is pushed and reused.
      for (var step = 0; step < 4; step++) {
        await gesture.moveBy(const Offset(35, 0));
        await tester.pump();
      }
      // Switch to hidden (releases OpacityLayer) and back to ghost.
      rebuild(() => mode = MzDragSourceMode.hidden);
      await tester.pump();
      rebuild(() => mode = MzDragSourceMode.ghost);
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'unmounting MzTable while dragging header over sibling MzTableGroupPanel '
    'cancels post-frame without widget-tree-locked setState error',
    (tester) async {
      for (final reorderEnabled in [true, false]) {
        final grouped = <List<Object>>[];
        final events = <MzColumnReorderEvent>[];
        final cols = [_column('a', width: 120), _column('b', width: 120)];
        final grouping = MzTableGrouping(
          onGroupingChanged: (c) => grouped.add(c.columnIds),
        );
        var showTable = true;
        late StateSetter rebuild;

        await pumpTable(
          tester,
          StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              return Column(
                children: [
                  MzTableGroupPanel(columns: cols, grouping: grouping),
                  Expanded(
                    child: showTable
                        ? MzTable.builder(
                            rowCount: 2,
                            columns: cols,
                            grouping: grouping,
                            columnReordering: reorderEnabled
                                ? MzColumnReordering(onReorder: events.add)
                                : null,
                          )
                        : const SizedBox.shrink(),
                  ),
                ],
              );
            },
          ),
        );

        final g = await tester.startGesture(
          cellRect(tester, headerRow(), 'a')!.center,
          kind: PointerDeviceKind.mouse,
        );
        await g.moveTo(tester.getCenter(find.byType(MzTableGroupPanel)));
        await tester.pump();
        expect(
          find.byType(
            reorderEnabled ? MzHeaderDragFeedback : MzGroupChip,
          ),
          findsOneWidget,
        );

        // Unmount MzTable while its drag avatar is entered in the sibling
        // MzTableGroupPanel's DragTarget (dispose() runs in finalizeTree).
        rebuild(() => showTable = false);
        await tester.pump();
        expect(tester.takeException(), isNull);

        // Post-frame Drag.cancel() clears the drag avatar and leaves the
        // sibling DragTarget cleanly on the next frame.
        await tester.pump();
        expect(find.byType(MzHeaderDragFeedback), findsNothing);
        expect(tester.takeException(), isNull);

        await g.moveBy(const Offset(5, 0));
        await g.up();
        await tester.pumpAndSettle();
        expect(grouped, isEmpty);
        if (reorderEnabled) {
          expect(events.whereType<MzColumnReorderEnd>().single.cancelled, true);
        }
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'hiding/removing dragged column, collapsing its group, or clearing '
    'columnReordering while hovering sibling MzTableGroupPanel cancels '
    'post-frame without setState-during-build error',
    (tester) async {
      for (final trigger in const ['remove', 'hide', 'collapse', 'disable']) {
        final grouped = <List<Object>>[];
        final events = <MzColumnReorderEvent>[];
        final grouping = MzTableGrouping(
          onGroupingChanged: (c) => grouped.add(c.columnIds),
        );
        var showTarget = true;
        var hideTarget = false;
        var groupExpanded = true;
        var reorderOn = true;
        late StateSetter rebuild;

        List<MzColumnNode> buildCols() => [
          MzColumnGroup(
            id: 'grp',
            label: 'Group',
            collapsible: true,
            expanded: groupExpanded,
            children: [
              MzColumn(
                id: 'sum',
                title: 'Sum',
                groupShow: MzColumnGroupShow.closed,
                width: const MzColumnWidth.fixed(100),
                text: (i) => 's$i',
              ),
              if (showTarget)
                MzColumn(
                  id: 'a',
                  title: 'Ha',
                  hidden: hideTarget,
                  groupShow: MzColumnGroupShow.open,
                  width: const MzColumnWidth.fixed(120),
                  text: (i) => 'a$i',
                ),
            ],
          ),
          _column('b', width: 120),
        ];

        await pumpTable(
          tester,
          StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              final cols = buildCols();
              return Column(
                children: [
                  MzTableGroupPanel(columns: cols, grouping: grouping),
                  Expanded(
                    child: MzTable.builder(
                      rowCount: 2,
                      columns: cols,
                      grouping: grouping,
                      columnReordering: reorderOn
                          ? MzColumnReordering(onReorder: events.add)
                          : null,
                    ),
                  ),
                ],
              );
            },
          ),
        );

        final g = await tester.startGesture(
          cellRect(tester, headerRow(), 'a')!.center,
          kind: PointerDeviceKind.mouse,
        );
        await g.moveTo(tester.getCenter(find.byType(MzTableGroupPanel)));
        await tester.pump();
        expect(find.byType(MzHeaderDragFeedback), findsOneWidget);

        // Mutate the table during build (didUpdateWidget -> reconcileMove ->
        // cancelMove -> _dropMove) while hovering over sibling DragTarget.
        rebuild(() {
          switch (trigger) {
            case 'remove':
              showTarget = false;
            case 'hide':
              hideTarget = true;
            case 'collapse':
              groupExpanded = false;
            case 'disable':
              reorderOn = false;
          }
        });
        await tester.pump();
        expect(tester.takeException(), isNull, reason: 'trigger=$trigger');

        await tester.pump();
        expect(
          find.byType(MzHeaderDragFeedback),
          findsNothing,
          reason: 'trigger=$trigger',
        );

        await g.moveBy(const Offset(5, 0));
        await g.up();
        await tester.pumpAndSettle();
        expect(grouped, isEmpty, reason: 'trigger=$trigger');
        expect(
          events.whereType<MzColumnReorderEnd>().single.cancelled,
          isTrue,
          reason: 'trigger=$trigger',
        );
        expect(tester.takeException(), isNull, reason: 'trigger=$trigger');
      }
    },
  );
}
