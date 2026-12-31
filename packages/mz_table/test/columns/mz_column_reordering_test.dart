import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/columns/mz_column.dart' show mzLeavesOf;
import 'package:mz_table/src/columns/mz_column_reordering.dart';
import 'package:mz_table/src/rendering/mz_table_node.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart'
    show MzTableRowRole;

import '../support/counting_delegate.dart';
import '../support/perf_harness.dart';
import '../support/table_harness.dart';

void main() {
  _run0(); // mz_column_reordering
  _run1(); // mz_column_reordering_cost
  _run2(); // mz_column_reordering_order
  _run3(); // mz_column_reordering_paint
  _run4(); // mz_column_reordering_slide
}

// ---- columns/mz_column_reordering_test.dart ----
// Column moves of the new table (MzSliverTable.columnReordering): a mouse
// drags a header cell at once, a finger after a hold (D4, R19); the
// preview shows the drag's order and the app keeps it by applying the end
// (as ReorderableListView's order is the app's); MzMoveColumnIntent (the
// header's Ctrl+Shift+arrows) and a screen reader's move actions move one
// place. Ported from
// test/legacy/columns/mz_column_reordering_test.dart,
// test/legacy/columns/mz_column_reordering_events_test.dart and
// test/legacy/header/mz_header_row_keyboard_reorder_test.dart.

class _App {
  _App({this.apply = true});

  final bool apply;
  final events = <MzColumnReorderEvent>[];
  List<MzColumnNode> columns = [
    for (final id in ['a', 'b', 'c', 'd'])
      MzColumn(
        id: id,
        title: id.toUpperCase(),
        width: const MzColumnWidth.fixed(100),
        text: (i) => '$id$i',
      ),
  ];

  List<Object> get order => [
    for (final c in columns)
      if (c is MzColumn) c.id,
  ];

  Widget build({bool sliver = false, MzTableNavigation? navigation}) =>
      StatefulBuilder(
        builder: (context, setState) {
          final reordering = MzColumnReordering(
            onReorder: (event) {
              events.add(event);
              if (apply && event is MzColumnReorderEnd) {
                setState(() => columns = event.applyTo(columns));
              }
            },
          );
          if (sliver) {
            return CustomScrollView(
              slivers: [
                const SliverToBoxAdapter(child: SizedBox(height: 40)),
                MzSliverTable.builder(
                  rowCount: 40,
                  columns: columns,
                  columnReordering: reordering,
                ),
              ],
            );
          }
          return MzTable.builder(
            rowCount: 20,
            columns: columns,
            navigation: navigation,
            columnReordering: reordering,
          );
        },
      );
}

/// The ids the header shows, left to right.
List<Object> shownOrder(WidgetTester tester) {
  final solution = solutionOf(tester);
  return [...solution.widthById.keys]..sort(
    (a, b) =>
        solution.shownSpanOf(a)!.$1.compareTo(solution.shownSpanOf(b)!.$1),
  );
}

void _run0() {
  testWidgets('a mouse drags a column at once; the others make room', (
    tester,
  ) async {
    final app = _App();
    await pumpTable(tester, app.build());
    final g = await tester.startGesture(
      const Offset(50, 15),
      kind: PointerDeviceKind.mouse,
    );
    await g.moveBy(const Offset(20, 0));
    await tester.pump();
    expect(app.events.single, isA<MzColumnReorderStart>());
    // Past B's middle (150 laid out without A: 50).
    await g.moveBy(const Offset(40, 0));
    await tester.pump();
    expect(shownOrder(tester), ['b', 'a', 'c', 'd']);
    expect(app.order, ['a', 'b', 'c', 'd'], reason: 'the app keeps its own');
    final update = app.events.last as MzColumnReorderUpdate;
    expect((update.from, update.to), (0, 1));
    await g.moveBy(const Offset(100, 0));
    await tester.pump();
    expect(shownOrder(tester), ['b', 'c', 'a', 'd']);
    await g.up();
    await tester.pump();
    final end = app.events.last as MzColumnReorderEnd;
    expect(end.cancelled, isFalse);
    expect(end.order, ['b', 'c', 'a', 'd']);
    expect(app.order, ['b', 'c', 'a', 'd']);
    expect(shownOrder(tester), ['b', 'c', 'a', 'd']);
  });

  testWidgets('a step back undoes a step forward', (tester) async {
    final app = _App(apply: false);
    await pumpTable(tester, app.build());
    final g = await tester.startGesture(
      const Offset(50, 15),
      kind: PointerDeviceKind.mouse,
    );
    await g.moveBy(const Offset(60, 0));
    await tester.pump();
    expect(shownOrder(tester), ['b', 'a', 'c', 'd']);
    await g.moveBy(const Offset(-30, 0));
    await tester.pump();
    expect(shownOrder(tester), ['a', 'b', 'c', 'd']);
    await g.up();
    await tester.pump();
    // Not applied: the app's order shows again.
    expect(shownOrder(tester), ['a', 'b', 'c', 'd']);
  });

  testWidgets('a drop off the table is cancelled', (tester) async {
    final app = _App();
    await pumpTable(tester, app.build());
    final g = await tester.startGesture(
      const Offset(50, 15),
      kind: PointerDeviceKind.mouse,
    );
    await g.moveBy(const Offset(60, 0));
    await tester.pump();
    // Out of the 600 x 400 view's table (rows end at the view's bottom):
    // a drag cannot leave the view, so drop it off the table's columns.
    await g.moveTo(const Offset(700, 15));
    await tester.pump();
    await g.up();
    await tester.pump();
    final end = app.events.last as MzColumnReorderEnd;
    expect(end.order, ['a', 'b', 'c', 'd']);
  });

  testWidgets('a finger holds first: a swipe scrolls, a hold drags', (
    tester,
  ) async {
    final app = _App();
    await pumpTable(tester, app.build());
    final swipe = await tester.startGesture(const Offset(50, 15));
    await swipe.moveBy(const Offset(60, 0));
    await tester.pump();
    await swipe.up();
    await tester.pump();
    expect(app.events, isEmpty);
    final g = await tester.startGesture(const Offset(50, 15));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 10));
    expect(app.events.single, isA<MzColumnReorderStart>());
    await g.moveBy(const Offset(60, 0));
    await tester.pump();
    expect(shownOrder(tester), ['b', 'a', 'c', 'd']);
    await g.up();
    await tester.pump();
    expect(app.order, ['b', 'a', 'c', 'd']);
  });

  testWidgets('a hold lifted in place moves nothing', (tester) async {
    final app = _App();
    await pumpTable(tester, app.build());
    final g = await tester.startGesture(const Offset(50, 15));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 10));
    await g.up();
    await tester.pump();
    final end = app.events.last as MzColumnReorderEnd;
    expect(end.cancelled, isTrue);
    expect(app.order, ['a', 'b', 'c', 'd']);
  });

  testWidgets('sliver form: after a hold a vertical move does not scroll the '
      'page', (tester) async {
    final app = _App();
    await pumpTable(tester, app.build(sliver: true));
    final position = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;
    final g = await tester.startGesture(const Offset(50, 55));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 10));
    await g.moveBy(const Offset(0, 120));
    await tester.pump();
    expect(position.pixels, 0);
    await g.up();
    await tester.pump();
  });

  testWidgets("MzMoveColumnIntent moves the focused cell's column one place", (
    tester,
  ) async {
    final app = _App();
    await pumpTable(
      tester,
      app.build(navigation: const MzTableNavigation.cells()),
    );
    await tester.tapAt(const Offset(50, 45));
    await tester.pump();
    await _moveKey(tester, LogicalKeyboardKey.arrowRight);
    expect(app.order, ['b', 'a', 'c', 'd']);
    expect(app.events.single, isA<MzColumnReorderEnd>());
  });

  testWidgets("a screen reader's move actions move the column", (tester) async {
    final semantics = tester.ensureSemantics();
    final app = _App();
    await pumpTable(tester, app.build());
    final node = find.semantics.byLabel('B').evaluate().single;
    final data = node.getSemanticsData();
    final right = data.customSemanticsActionIds!
        .map(CustomSemanticsAction.getAction)
        .firstWhere((a) => a!.label == 'Move right')!;
    node.owner!.performAction(
      node.id,
      SemanticsAction.customAction,
      CustomSemanticsAction.getIdentifier(right),
    );
    await tester.pump();
    expect(app.order, ['a', 'c', 'b', 'd']);
    semantics.dispose();
  });

  testWidgets("a move keeps to the column's pinned section", (tester) async {
    final app = _App();
    app.columns = [
      const MzColumn(
        id: 'p',
        title: 'P',
        width: MzColumnWidth.fixed(100),
        pin: MzColumnPin.leading,
      ),
      ...app.columns,
    ];
    await pumpTable(tester, app.build());
    final g = await tester.startGesture(
      const Offset(150, 15),
      kind: PointerDeviceKind.mouse,
    );
    await g.moveBy(const Offset(-120, 0));
    await tester.pump();
    expect(shownOrder(tester).first, 'p');
    await g.up();
    await tester.pump();
    expect(app.order.first, 'p');
  });

  testWidgets('a cancelled pointer ends the drag cancelled', (tester) async {
    final app = _App();
    await pumpTable(tester, app.build());
    final g = await tester.startGesture(
      const Offset(50, 15),
      kind: PointerDeviceKind.mouse,
    );
    await g.moveBy(const Offset(60, 0));
    await tester.pump();
    await g.cancel();
    await tester.pump();
    final end = app.events.last as MzColumnReorderEnd;
    expect(end.cancelled, isTrue);
    expect(app.order, ['a', 'b', 'c', 'd']);
    expect(shownOrder(tester), ['a', 'b', 'c', 'd']);
  });

  testWidgets('an order the app sets is never reported', (tester) async {
    final app = _App();
    late StateSetter update;
    await pumpTable(
      tester,
      StatefulBuilder(
        builder: (context, setState) {
          update = setState;
          return app.build();
        },
      ),
    );
    update(() => app.columns = app.columns.reversed.toList());
    await tester.pump();
    expect(shownOrder(tester), ['d', 'c', 'b', 'a']);
    expect(app.events, isEmpty);
  });

  test('applyTo keeps groups; a move into another region takes its pin', () {
    const columns = <MzColumnNode>[
      MzColumn(id: 'p', title: 'P', pin: MzColumnPin.leading),
      MzColumnGroup(
        id: 'g',
        label: 'G',
        children: [
          MzColumn(id: 'a', title: 'A'),
          MzColumn(id: 'b', title: 'B'),
        ],
      ),
    ];
    final out = const MzColumnReorderEnd(
      columnId: 'b',
      from: 2,
      to: 1,
      pin: MzColumnPin.leading,
      order: ['p', 'b', 'a'],
    ).applyTo(columns);
    MzColumn leaf(Object id) => <MzColumn>[
      for (final n in out)
        if (n is MzColumn)
          n
        else
          ...(n as MzColumnGroup).children.cast<MzColumn>(),
    ].firstWhere((c) => c.id == id);
    expect(leaf('b').pin, MzColumnPin.leading);
    expect(leaf('a').pin, isNot(MzColumnPin.leading));
    expect(out.whereType<MzColumnGroup>(), hasLength(1));
  });

  group('a moved column stays shown (keyboard reorder reveal)', () {
    const ids = ['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h', 'i', 'j'];

    Future<void> Function() pump(
      WidgetTester tester, {
      TextDirection direction = TextDirection.ltr,
      double width = 300,
      double columnWidth = 100,
      int leading = 0,
      String? trailing,
    }) {
      var columns = <MzColumnNode>[
        for (final (i, id) in ids.indexed)
          MzColumn(
            id: id,
            title: id.toUpperCase(),
            width: MzColumnWidth.fixed(columnWidth),
            pin: i < leading
                ? MzColumnPin.leading
                : id == trailing
                ? MzColumnPin.trailing
                : MzColumnPin.none,
            text: (r) => '$id$r',
          ),
      ];
      return () async {
        await tester.pumpWidget(
          MaterialApp(
            home: Directionality(
              textDirection: direction,
              child: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: width,
                  height: 300,
                  // The app keeps the columns and applies each move.
                  child: StatefulBuilder(
                    builder: (context, setState) => MzTable.builder(
                      rowCount: 2,
                      rowKey: (r) => r,
                      columns: columns,
                      navigation: const MzTableNavigation.cells(),
                      columnReordering: MzColumnReordering(
                        onReorder: (event) {
                          if (event is MzColumnReorderEnd && !event.cancelled) {
                            setState(() => columns = event.applyTo(columns));
                          }
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      };
    }

    Future<void> move(WidgetTester tester, LogicalKeyboardKey arrow) async {
      await _moveKey(tester, arrow);
    }

    /// The cell of [id] in the first row overlaps the table on screen.
    void expectShown(
      WidgetTester tester,
      Object id,
      String at, {
      double? leftOf,
      double? rightOf,
    }) {
      final cell = cellRect(tester, dataRow(0), id);
      final table = tester.getRect(find.byType(MzTable));
      expect(cell, isNotNull, reason: at);
      expect(
        cell!.left < table.right - 1 && cell.right > table.left + 1,
        isTrue,
        reason: '$at: cell $cell, table $table',
      );
      if (leftOf != null) {
        expect(cell.left, greaterThanOrEqualTo(leftOf - 1), reason: at);
      }
      if (rightOf != null) {
        expect(cell.right, lessThanOrEqualTo(rightOf + 1), reason: at);
      }
    }

    List<Object> orderOf(WidgetTester tester) => [
      for (final c in planOf(tester).withoutPreview.leaves) c.id,
    ];

    for (final rtl in [false, true]) {
      final direction = rtl ? TextDirection.rtl : TextDirection.ltr;
      final toEnd = rtl
          ? LogicalKeyboardKey.arrowLeft
          : LogicalKeyboardKey.arrowRight;
      final toStart = rtl
          ? LogicalKeyboardKey.arrowRight
          : LogicalKeyboardKey.arrowLeft;
      final name = rtl ? 'right-to-left' : 'left-to-right';

      testWidgets('$name: a column moved past the edge stays shown', (
        tester,
      ) async {
        await pump(tester, direction: direction)();
        // The cursor on B, first row.
        final b = cellRect(tester, dataRow(0), 'b')!;
        await tester.tapAt(b.center);
        await tester.pump();
        for (var i = 1; i <= 8; i++) {
          await move(tester, toEnd);
          expect(orderOf(tester).indexOf('b'), 1 + i);
          expectShown(tester, 'b', 'move $i');
        }
        for (var i = 1; i <= 8; i++) {
          await move(tester, toStart);
          expectShown(tester, 'b', 'back $i');
        }
        expect(orderOf(tester), ids);
      });

      testWidgets('$name: in a window narrower than the column', (
        tester,
      ) async {
        await pump(tester, direction: direction, width: 80, columnWidth: 120)();
        await tester.tapAt(cellRect(tester, dataRow(0), 'a')!.center);
        await tester.pump();
        for (var i = 1; i <= 5; i++) {
          await move(tester, toEnd);
          expect(orderOf(tester).indexOf('a'), i);
          expectShown(tester, 'a', 'move $i');
        }
      });
    }

    testWidgets('with leading pins the moved column clears them', (
      tester,
    ) async {
      await pump(tester, width: 400, leading: 2)();
      await tester.tapAt(cellRect(tester, dataRow(0), 'c')!.center);
      await tester.pump();
      for (var i = 1; i <= 6; i++) {
        await move(tester, LogicalKeyboardKey.arrowRight);
        expectShown(tester, 'c', 'move $i');
      }
      for (var i = 1; i <= 6; i++) {
        await move(tester, LogicalKeyboardKey.arrowLeft);
        // Not hidden under the pinned columns.
        expectShown(tester, 'c', 'back $i', leftOf: 200);
      }
      expect(orderOf(tester), ids);
    });

    testWidgets('with a trailing pin the moved column stays clear of it', (
      tester,
    ) async {
      await pump(tester, width: 400, trailing: 'j')();
      await tester.tapAt(cellRect(tester, dataRow(0), 'a')!.center);
      await tester.pump();
      for (var i = 1; i <= 8; i++) {
        await move(tester, LogicalKeyboardKey.arrowRight);
        expectShown(tester, 'a', 'move $i', rightOf: 300);
      }
      expect(orderOf(tester).last, 'j');
    });

    testWidgets('the semantics actions reveal the moved column', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pump(tester)();
      for (var i = 1; i <= 6; i++) {
        final node = find.semantics.byLabel('A').evaluate().single;
        final right = node
            .getSemanticsData()
            .customSemanticsActionIds!
            .map(CustomSemanticsAction.getAction)
            .firstWhere((a) => a!.label == 'Move right')!;
        node.owner!.performAction(
          node.id,
          SemanticsAction.customAction,
          CustomSemanticsAction.getIdentifier(right),
        );
        await tester.pump();
        expect(orderOf(tester).indexOf('a'), i);
        expectShown(tester, 'a', 'move $i');
      }
      semantics.dispose();
    });
  });

  group('past a band (same-group reorder)', () {
    // a | Band(b, c, Inner(d, e)) | f | g, 80 px each.
    MzColumn leaf(String id, {bool reorderable = true}) => MzColumn(
      id: id,
      title: id.toUpperCase(),
      width: const MzColumnWidth.fixed(80),
      text: (r) => '$id$r',
      actions: reorderable
          ? MzColumnAction.defaults
          : MzColumnAction.defaults.difference({MzColumnAction.reorder}),
    );

    late List<MzColumnNode> columns;

    Future<void> pumpBands(
      WidgetTester tester, {
      TextDirection direction = TextDirection.ltr,
      double width = 700,
      bool gReorderable = true,
    }) async {
      columns = [
        leaf('a'),
        MzColumnGroup(
          id: 'band',
          label: 'Band',
          children: [
            leaf('b'),
            leaf('c'),
            MzColumnGroup(
              id: 'inner',
              label: 'Inner',
              children: [leaf('d'), leaf('e')],
            ),
          ],
        ),
        leaf('f'),
        leaf('g', reorderable: gReorderable),
      ];
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: direction,
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: width,
                height: 300,
                child: StatefulBuilder(
                  builder: (context, setState) => MzTable.builder(
                    rowCount: 1,
                    rowKey: (r) => r,
                    columns: columns,
                    navigation: const MzTableNavigation.cells(),
                    columnReordering: MzColumnReordering(
                      behavior: MzColumnReorderBehavior.sameGroup,
                      onReorder: (event) {
                        if (event is MzColumnReorderEnd && !event.cancelled) {
                          setState(() => columns = event.applyTo(columns));
                        }
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    List<Object> leaves() => [
      for (final c in MzColumnPlan(columns).leaves) c.id,
    ];

    Future<void> cursorOn(WidgetTester tester, Object id) async {
      await tester.tapAt(cellRect(tester, dataRow(0), id)!.center);
      await tester.pump();
    }

    Future<void> move(WidgetTester tester, LogicalKeyboardKey arrow) async {
      await _moveKey(tester, arrow);
    }

    for (final rtl in [false, true]) {
      final direction = rtl ? TextDirection.rtl : TextDirection.ltr;
      final toEnd = rtl
          ? LogicalKeyboardKey.arrowLeft
          : LogicalKeyboardKey.arrowRight;
      final toStart = rtl
          ? LogicalKeyboardKey.arrowRight
          : LogicalKeyboardKey.arrowLeft;
      final name = rtl ? 'right-to-left' : 'left-to-right';

      testWidgets('$name: a top-level column passes the band', (tester) async {
        await pumpBands(tester, direction: direction);
        await cursorOn(tester, 'a');
        await move(tester, toEnd);
        expect(leaves(), ['b', 'c', 'd', 'e', 'f', 'a', 'g']);
        await move(tester, toStart);
        expect(leaves(), ['b', 'c', 'd', 'e', 'a', 'f', 'g']);
        // No column before the band to take the place of.
        await move(tester, toStart);
        expect(leaves(), ['b', 'c', 'd', 'e', 'a', 'f', 'g']);
      });

      testWidgets('$name: the column after the band passes it', (tester) async {
        await pumpBands(tester, direction: direction);
        await cursorOn(tester, 'f');
        await move(tester, toStart);
        expect(leaves(), ['f', 'a', 'b', 'c', 'd', 'e', 'g']);
      });

      testWidgets('$name: a band column passes a nested band, not its edge', (
        tester,
      ) async {
        await pumpBands(tester, direction: direction);
        await cursorOn(tester, 'c');
        await move(tester, toEnd);
        // Past Inner, inside Band: nothing in Band after it, so no move.
        expect(leaves(), ['a', 'b', 'c', 'd', 'e', 'f', 'g']);
        await move(tester, toStart);
        expect(leaves(), ['a', 'c', 'b', 'd', 'e', 'f', 'g']);
        // Band's first column stops at the band's edge.
        await move(tester, toStart);
        expect(leaves(), ['a', 'c', 'b', 'd', 'e', 'f', 'g']);
      });
    }

    testWidgets('a column that does not move still stops the keys', (
      tester,
    ) async {
      await pumpBands(tester, gReorderable: false);
      await cursorOn(tester, 'f');
      await move(tester, LogicalKeyboardKey.arrowRight);
      expect(leaves(), ['a', 'b', 'c', 'd', 'e', 'f', 'g']);
    });

    testWidgets('the semantics actions offer only the moves there are', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pumpBands(tester);
      List<String> moves(String label) => [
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
      expect(moves('A'), ['Move right']);
      expect(moves('F'), unorderedEquals(['Move right', 'Move left']));
      final node = find.semantics.byLabel('F').evaluate().single;
      final id = node.getSemanticsData().customSemanticsActionIds!.firstWhere(
        (id) => CustomSemanticsAction.getAction(id)?.label == 'Move left',
      );
      node.owner!.performAction(node.id, SemanticsAction.customAction, id);
      await tester.pump();
      expect(leaves(), ['f', 'a', 'b', 'c', 'd', 'e', 'g']);
      semantics.dispose();
    });

    testWidgets('in a narrow window the move past the band shows', (
      tester,
    ) async {
      await pumpBands(tester, width: 200);
      await cursorOn(tester, 'a');
      await move(tester, LogicalKeyboardKey.arrowRight);
      expect(leaves(), ['b', 'c', 'd', 'e', 'f', 'a', 'g']);
      final cell = cellRect(tester, dataRow(0), 'a')!;
      expect(cell.left < 199 && cell.right > 1, isTrue, reason: '$cell');
    });
  });
}

/// The column move the header's Ctrl+Shift+[arrow] binds (header focus,
/// st6c): [MzMoveColumnIntent] through the focused table's actions.
Future<void> _moveKey(WidgetTester tester, LogicalKeyboardKey arrow) async {
  Actions.invoke(
    FocusManager.instance.primaryFocus!.context!,
    MzMoveColumnIntent(left: arrow == LogicalKeyboardKey.arrowLeft),
  );
  await tester.pump();
}

// ---- columns/mz_column_reordering_test.dart ----
// The cost of a column drag frame (blueprint §7 stage 6, O9): with three
// fit columns at 100k rows, a pointer move of a header drag builds no row,
// reads no row of the delegate, measures no fit column again and lays out
// only the rows on screen (one width solve, O(visible) re-layouts). The
// legacy test/legacy/columns/mz_column_reordering_drag_frame_cost_test.dart
// moved the lifted cell as a layer and laid out no row; the new table
// shows a drag through the plan's preview, so the rows on screen lay out
// again, as a new columns list does (R13).
//
// Also ported, from test/legacy/columns/mz_column_reordering_drag_cost_test.dart
// and the step-cost case of
// test/legacy/columns/mz_column_reordering_drag_test.dart: a pointer move
// between midpoints records, builds and lays out no row (control: the
// pointer moving with no drag), in the box (both directions) and the
// sliver form; a crossing builds no data row and only the widget cells
// whose place changed; the neighbours' slide repaints the rows on screen,
// building, laying out and reading no text; a move the app makes builds
// only the rows on screen (R13: a new columns list builds the rows; legacy
// built none). Legacy's "a crossing lays out no row" was its audit's
// skipped budget; the new table's crossing lays out the rows on screen
// (R13, above).

/// Three fit columns, then the big table's columns.
List<MzColumnNode> fitColumns() => [
  for (var f = 0; f < 3; f++)
    MzColumn(
      id: 'f$f',
      title: 'F$f',
      width: const MzColumnWidth.fit(),
      text: (r) {
        Calls.text++;
        return bigRows[r].at(f);
      },
    ),
  ...bigTableColumns(),
];

void _run1() {
  for (final sliver in [false, true]) {
    testWidgets('a column drag frame builds no row and lays out the visible '
        'ones (${sliver ? 'sliver' : 'box'})', (tester) async {
      final calls = DelegateCalls();
      final columns = fitColumns();
      final events = <MzColumnReorderEvent>[];
      final reordering = MzColumnReordering(onReorder: events.add);
      await pumpBigTable(
        tester,
        sliver
            ? CustomScrollView(
                slivers: [
                  MzSliverTable(
                    delegate: CountingDelegate(bigRows, calls),
                    columns: columns,
                    columnReordering: reordering,
                  ),
                ],
              )
            : MzTable(
                delegate: CountingDelegate(bigRows, calls),
                columns: columns,
                columnReordering: reordering,
              ),
      );
      // The fourth column (a fixed one, after the three fit ones).
      final x = solutionOf(tester).shownSpanOf('c0')!.$1 + 60;
      final g = await tester.startGesture(
        Offset(x, 10),
        kind: PointerDeviceKind.mouse,
      );
      await g.moveBy(const Offset(30, 0));
      await tester.pump();
      calls.reset();
      final probes = <Probe>[];
      for (var i = 0; i < 8; i++) {
        probes.add(
          await measureFrame(
            tester,
            () async => g.moveBy(const Offset(40, 0)),
            rows: tableRows,
          ),
        );
      }
      // The column crossed the others: the rows laid out at new places.
      expect(
        events.whereType<MzColumnReorderUpdate>(),
        hasLength(greaterThan(1)),
      );
      expect(probes.map((p) => p.rowLayouts), contains(greaterThan(0)));
      await g.up();
      await tester.pump();
      await unmount(tester);
      for (final p in probes) {
        expect(p.rowBuilds, 0, reason: '$p');
        expect(p.rowLayouts, lessThanOrEqualTo(visibleRows + 16), reason: '$p');
        // The rows on screen read their window's texts (no fit column
        // measures its sample of 100 rows again).
        expect(p.text, lessThanOrEqualTo((visibleRows + 16) * 16));
      }
      expect(calls.total, 0, reason: '$calls');
    });
  }

  group('a drag between midpoints and at a crossing', () {
    /// A mouse drag of the column at 180 by 25 px steps, each measured,
    /// with whether the shown order changed in it; [dragging] false moves
    /// the pointer with no drag (the control).
    Future<List<(bool, Probe)>> drag(
      WidgetTester tester, {
      bool sliver = false,
      bool rtl = false,
      bool dragging = true,
      List<MzColumnNode>? columns,
    }) async {
      final cols = columns ?? bigTableColumns();
      final reordering = MzColumnReordering(onReorder: (_) {});
      Widget table = sliver
          ? CustomScrollView(
              slivers: [
                MzSliverTable(
                  delegate: CountingDelegate(bigRows, DelegateCalls()),
                  columns: cols,
                  columnReordering: reordering,
                ),
              ],
            )
          : MzTable(
              delegate: CountingDelegate(bigRows, DelegateCalls()),
              columns: cols,
              columnReordering: reordering,
            );
      if (rtl) {
        table = Directionality(textDirection: TextDirection.rtl, child: table);
      }
      await pumpBigTable(tester, table);
      final dir = rtl ? -1.0 : 1.0;
      final at = Offset(rtl ? viewSize.width - 180 : 180, 10);
      final g = dragging
          ? await tester.startGesture(at, kind: PointerDeviceKind.mouse)
          : await tester.createGesture(kind: PointerDeviceKind.mouse);
      if (!dragging) await g.addPointer(location: at);
      await tester.pump(const Duration(milliseconds: 50));
      await g.moveBy(Offset(30 * dir, 0));
      await tester.pump();
      List<Object> shown() {
        final solution = solutionOf(tester);
        return [...solution.widthById.keys]..sort(
          (a, b) => solution
              .shownSpanOf(a)!
              .$1
              .compareTo(solution.shownSpanOf(b)!.$1),
        );
      }

      final frames = <(bool, Probe)>[];
      for (var i = 0; i < 10; i++) {
        final before = shown();
        final f = await measureFrame(
          tester,
          () async => g.moveBy(Offset(25 * dir, 0)),
          rows: tableRows,
        );
        frames.add((!listEquals(before, shown()), f));
        // The neighbours' slide ends before the next step (its frames
        // are measured below).
        await tester.pumpAndSettle();
      }
      if (dragging) {
        await g.up();
      } else {
        await g.removePointer();
      }
      await tester.pump(const Duration(seconds: 1));
      return frames;
    }

    for (final (name, sliver, rtl) in [
      ('box', false, false),
      ('box rtl', false, true),
      ('sliver', true, false),
    ]) {
      testWidgets('a move between midpoints records, builds and lays out no '
          'row; a crossing builds no row ($name)', (tester) async {
        final frames = await drag(tester, sliver: sliver, rtl: rtl);
        await unmount(tester);
        expect(frames.where((f) => f.$1), isNotEmpty, reason: '$frames');
        for (final (crossed, f) in frames) {
          expect(f.rowBuilds, 0, reason: '$f');
          if (crossed) {
            expect(f.rowLayouts, lessThanOrEqualTo(visibleRows + 16));
            continue;
          }
          // The dragged copy moves in the overlay; no row records.
          expect(f.rowPaints, 0, reason: '$f');
          expect(f.rowLayouts, 0, reason: '$f');
          expect(f.text, 0, reason: '$f');
        }
      });
    }

    testWidgets('control: the pointer moving with no drag costs nothing', (
      tester,
    ) async {
      final frames = await drag(tester, dragging: false);
      await unmount(tester);
      for (final (crossed, f) in frames) {
        expect(crossed, isFalse);
        expect(f.rowBuilds, 0, reason: '$f');
        expect(f.rowLayouts, 0, reason: '$f');
        expect(f.rowPaints, 0, reason: '$f');
      }
    });

    testWidgets('a crossing builds only the widget cells whose place '
        'changed', (tester) async {
      final cols = [
        for (var c = 0; c < 20; c++)
          MzColumn(
            id: 'c$c',
            title: 'C$c',
            width: const MzColumnWidth.fixed(120),
            cellBuilder: (context, cell) => Text(bigRows[cell.row].at(c)),
          ),
      ];
      final frames = await drag(tester, columns: cols);
      await unmount(tester);
      expect(frames.where((f) => f.$1), isNotEmpty);
      for (final (_, f) in frames.where((f) => f.$1)) {
        // The two cells that change places in each row, and the header's
        // labels.
        expect(
          f.buildTypes['Text'] ?? 0,
          lessThanOrEqualTo(2 * (visibleRows + 16) + cols.length),
          reason: '$f',
        );
      }
    });
  });

  testWidgets("the neighbours' slide repaints the rows on screen and "
      'builds, lays out and reads nothing', (tester) async {
    await pumpBigTable(
      tester,
      MzTable(
        delegate: CountingDelegate(bigRows, DelegateCalls()),
        columns: bigTableColumns(),
        columnReordering: MzColumnReordering(onReorder: (_) {}),
      ),
    );
    final g = await tester.startGesture(
      const Offset(180, 10),
      kind: PointerDeviceKind.mouse,
    );
    await g.moveBy(const Offset(30, 0));
    await tester.pump();
    // Over the next column's middle: it slides.
    await g.moveBy(const Offset(150, 0));
    await tester.pump();
    final ease = await measureFrames(tester, 12, (_) async {}, rows: tableRows);
    expect(ease.rowBuilds, 0, reason: '$ease');
    expect(ease.rowLayouts, 0, reason: '$ease');
    expect(ease.text, 0, reason: '$ease');
    expect(ease.rowPaints, lessThanOrEqualTo((visibleRows + 16) * ease.frames));
    await g.up();
    await tester.pumpAndSettle();
    await unmount(tester);
  });

  testWidgets('a move the app makes builds only the rows on screen', (
    tester,
  ) async {
    var columns = bigTableColumns();
    late StateSetter set;
    await pumpBigTable(
      tester,
      StatefulBuilder(
        builder: (context, setState) {
          set = setState;
          return MzTable(
            delegate: CountingDelegate(bigRows, DelegateCalls()),
            columns: columns,
            columnReordering: MzColumnReordering(onReorder: (_) {}),
          );
        },
      ),
    );
    Future<Probe> move(String id, String before) => measureFrame(
      tester,
      () async => set(() {
        final leaves = [...columns];
        final moved = leaves.firstWhere((c) => (c as MzColumn).id == id);
        leaves
          ..remove(moved)
          ..insert(
            leaves.indexWhere((c) => (c as MzColumn).id == before),
            moved,
          );
        columns = leaves;
      }),
      rows: tableRows,
    );
    final first = await move('c5', 'c2');
    final second = await move('c1', 'c6');
    await unmount(tester);
    // Legacy built no body row (its rows read the order from the column
    // plan); a new columns list builds the rows on screen (R13), and only
    // those.
    for (final f in [first, second]) {
      expect(
        f.rowBuildItems.whereType<int>().length,
        lessThanOrEqualTo(visibleRows + 16),
        reason: '$f',
      );
      expect(f.rowLayouts, lessThanOrEqualTo(visibleRows + 16), reason: '$f');
      expect(f.text, lessThanOrEqualTo((visibleRows + 16) * 16), reason: '$f');
    }
  });
}

// ---- columns/mz_column_reordering_test.dart ----
// A column move as pure functions of the plan (columns/mz_column_reordering
// .dart), ported from
// test/legacy/columns/mz_column_plan_order_test.dart and
// test/legacy/columns/mz_column_plan_regions_test.dart: a move gives an order and a pin the app
// applies (MzColumnReorderEnd.applyTo), nothing moves before it does; an
// order with unknown ids or an id twice places each column once, at its
// first place; under MzColumnReorderBehavior.all the regions the columns
// show in decide (a column that is not pinnable moves only within its
// region, a move within it keeps the column's pin, a move into another
// region takes that region's pin).

List<Object> _ids(List<MzColumnNode> nodes) => [
  for (final c in mzLeavesOf(nodes)) c.id,
];

void _run2() {
  group('the order a move gives', () {
    final columns = <MzColumnNode>[
      for (final id in ['a', 'b', 'c'])
        MzColumn(id: id, width: const MzColumnWidth.fixed(10)),
    ];

    test('a key move gives an order; the columns move when the app passes '
        'it', () {
      final plan = MzColumnPlan(columns);
      final solution = plan.solve(600);
      final c = plan.columnById('c')!;
      expect(
        mzCanReorder(
          plan,
          solution,
          c,
          plan.columnById('a')!,
          MzColumnReorderBehavior.all,
        ),
        isTrue,
      );
      var moved = mzStepped(
        plan,
        solution,
        plan.leaves,
        c,
        MzColumnReorderBehavior.all,
        towardsStart: true,
      )!;
      expect(moved.$1, ['a', 'c', 'b']);
      moved = mzStepped(
        MzColumnPlan(columns),
        solution,
        plan.leaves,
        plan.columnById('b')!,
        MzColumnReorderBehavior.all,
        towardsStart: true,
      )!;
      expect(moved.$1, ['b', 'a', 'c']);
      expect(moved.$2, MzColumnPin.none);
      // Nothing moved until the app passes the new order.
      expect(_ids(plan.columns), ['a', 'b', 'c']);
      final end = MzColumnReorderEnd(
        columnId: 'b',
        from: 1,
        to: 0,
        pin: moved.$2,
        order: moved.$1,
      );
      expect(_ids(end.applyTo(columns)), ['b', 'a', 'c']);
    });

    test('an order with unknown ids or an id twice places each column '
        'once, at its first place', () {
      for (final (order, shown) in [
        (['b', 'x', 'a', 'c'], ['b', 'a', 'c']),
        (['b', 'a', 'b'], ['b', 'a', 'c']),
        (['c', 'a', 'c', 'b'], ['c', 'a', 'b']),
      ]) {
        final end = MzColumnReorderEnd(
          columnId: order.first,
          from: 0,
          to: 0,
          pin: MzColumnPin.none,
          order: order,
        );
        expect(_ids(end.applyTo(columns)), shown, reason: '$order');
      }
    });

    test("an End applies the order and the moved column's pin", () {
      const end = MzColumnReorderEnd(
        columnId: 'a',
        from: 0,
        to: 2,
        pin: MzColumnPin.trailing,
        order: ['b', 'c', 'a'],
      );
      final next = mzLeavesOf(end.applyTo(columns));
      expect([for (final c in next) c.id], ['b', 'c', 'a']);
      expect(
        [for (final c in next) c.pin],
        [MzColumnPin.none, MzColumnPin.none, MzColumnPin.trailing],
      );
    });
  });

  group('the regions the columns show in', () {
    MzColumnPlan plan({bool pinnable = true}) => MzColumnPlan([
      const MzColumn(
        id: 'a',
        width: MzColumnWidth.fixed(100),
        pin: MzColumnPin.leading,
      ),
      MzColumn(
        id: 'x',
        width: const MzColumnWidth.fixed(100),
        pin: MzColumnPin.leading,
        actions: {
          MzColumnAction.resize,
          MzColumnAction.reorder,
          if (pinnable) MzColumnAction.pin,
          MzColumnAction.hide,
          MzColumnAction.menu,
        },
      ),
      const MzColumn(id: 'body', width: MzColumnWidth.fixed(100)),
    ]);

    bool can(MzColumnPlan plan, String from, String to) => mzCanReorder(
      plan,
      plan.solve(600),
      plan.columnById(from)!,
      plan.columnById(to)!,
      MzColumnReorderBehavior.all,
    );

    (List<Object>, MzColumnPin) step(MzColumnPlan plan, {required bool back}) =>
        mzStepped(
          plan,
          plan.solve(600),
          plan.leaves,
          plan.columnById('x')!,
          MzColumnReorderBehavior.all,
          towardsStart: back,
        )!;

    test('a column that is not pinnable moves within the region it shows '
        'in', () {
      final p = plan(pinnable: false);
      expect(can(p, 'x', 'a'), isTrue);
      expect(can(p, 'x', 'body'), isFalse);
      expect(
        mzStepped(
          p,
          p.solve(600),
          p.leaves,
          p.columnById('x')!,
          MzColumnReorderBehavior.all,
          towardsStart: false,
        ),
        isNull,
      );
    });

    test('a move within its region keeps the column its own pin', () {
      final (order, pin) = step(plan(), back: true);
      expect(order, ['x', 'a', 'body']);
      expect(pin, MzColumnPin.leading);
    });

    test('a move into another region takes its pin', () {
      final (order, pin) = step(plan(), back: false);
      expect(order, ['a', 'body', 'x']);
      expect(pin, MzColumnPin.none);
    });

    test('mzDropAt does not unpin a leading pinned column onto a body column '
        'scrolled behind the pin', () {
      final p = MzColumnPlan(const [
        MzColumn(
          id: 'pin',
          pin: MzColumnPin.leading,
          width: MzColumnWidth.fixed(100),
        ),
        MzColumn(id: 'b1', width: MzColumnWidth.fixed(100)),
        MzColumn(id: 'b2', width: MzColumnWidth.fixed(100)),
        MzColumn(id: 'b3', width: MzColumnWidth.fixed(100)),
      ]);
      final solution = p.solve(250);
      final shown = p.displayLeavesAt(250);
      final pin = p.columnById('pin')!;
      // Scroll body by 80px so b1's unclipped span is [20, 120] (midpoint 70,
      // behind leading pin [0, 100]). A small nudge (+5px) on the pinned column
      // must NOT match hidden b1 and unpin 'pin'.
      final drop = mzDropAt(
        p,
        solution,
        shown,
        pin,
        5,
        MzColumnReorderBehavior.all,
        scroll: 80,
      );
      expect(drop, isNull);
    });
  });
}

// ---- columns/mz_column_reordering_test.dart ----
// Rows a column move leaves with the pictures they had look as rows
// painted again (columns/mz_column_reordering.dart): each case moves
// columns (a drag over midpoints, the keyboard, the app's new order),
// then takes the table's image, marks every render object to paint again
// and takes it again; a picture kept wrongly shows in the difference.
// Painted cells, widget cells, a pinned column, column groups, merged
// cells and right to left.
//
// Ported from the paint checks of
// test/legacy/columns/mz_column_reordering_drag_test.dart. Contract
// change: the app keeps the order, so legacy's "moves from code"
// (moveColumn, reorder, setPin, resetOrder on the controller) are new
// columns the app builds the table with.

class _Look {
  const _Look(
    this.name, {
    this.widgets = false,
    this.pinned = false,
    this.grouped = false,
    this.merged = false,
    this.rtl = false,
  });

  final String name;
  final bool widgets;
  final bool pinned;
  final bool grouped;
  final bool merged;
  final bool rtl;
}

const _looks = [
  _Look('painted cells'),
  _Look('widget cells', widgets: true),
  _Look('a pinned column', pinned: true),
  _Look('column groups', grouped: true),
  _Look('merged cells', merged: true),
  _Look('right to left', rtl: true),
];

final GlobalKey<State<StatefulWidget>> _boundary = GlobalKey();

List<MzColumn> _leaves(_Look look) => [
  for (var c = 0; c < 10; c++)
    MzColumn(
      id: 'c$c',
      title: 'C$c',
      width: MzColumnWidth.fixed(70.0 + c * 7),
      pin: look.pinned && c == 0 ? MzColumnPin.leading : MzColumnPin.none,
      text: look.widgets && c.isOdd ? null : (r) => 'r${r}c$c',
      cellBuilder: look.widgets && c.isOdd
          ? (_, cell) => ColoredBox(
              color: Color(0xFF000000 + 0x1F3F5F * (c + cell.row)),
              child: Text('w${cell.row}'),
            )
          : null,
    ),
];

List<MzColumnNode> _columns(_Look look, List<MzColumn> leaves) {
  if (!look.grouped) return leaves;
  return [
    leaves[0],
    MzColumnGroup(id: 'g1', label: 'G1', children: leaves.sublist(1, 4)),
    ...leaves.sublist(4, 6),
    MzColumnGroup(id: 'g2', label: 'G2', children: leaves.sublist(6)),
  ];
}

/// The app: it applies each move's End and can set its columns.
class _App3 {
  _App3(this.look) : columns = _columns(look, _leaves(look));

  final _Look look;
  List<MzColumnNode> columns;
  late StateSetter _set;

  void setColumns(List<MzColumnNode> next) => _set(() => columns = next);

  /// The app's leaves with [id] moved before [before] (and [pin]).
  void move(String id, String before, {MzColumnPin? pin}) {
    final leaves = [...mzLeavesOf(columns)];
    final moved = leaves.firstWhere((c) => c.id == id);
    leaves
      ..remove(moved)
      ..insert(
        leaves.indexWhere((c) => c.id == before),
        pin == null ? moved : moved.copyWith(pin: pin),
      );
    setColumns(_columns(look, leaves));
  }

  Widget build() => StatefulBuilder(
    builder: (context, setState) {
      _set = setState;
      return MzTable.builder(
        rowCount: 12,
        rowKey: (i) => i,
        columns: columns,
        navigation: const MzTableNavigation.cells(),
        mergedCells: look.merged
            ? MzMergedCells(
                columnSpan: (index, column) =>
                    index.isEven && column.id == 'c2' ? 2 : 1,
              )
            : null,
        columnReordering: MzColumnReordering(
          behavior: MzColumnReorderBehavior.all,
          onReorder: (event) {
            if (event is MzColumnReorderEnd) {
              setState(() => columns = event.applyTo(columns));
            }
          },
        ),
      );
    },
  );
}

Future<_App3> _pumpLook(WidgetTester tester, _Look look) async {
  final app = _App3(look);
  tester.view
    ..physicalSize = const Size(700, 400)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Directionality(
        textDirection: look.rtl ? TextDirection.rtl : TextDirection.ltr,
        child: Scaffold(
          body: RepaintBoundary(
            key: _boundary,
            child: MzTableTheme(
              data: const MzTableThemeData(dataRowHeight: 30),
              child: app.build(),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  return app;
}

Future<List<int>> _pixels(WidgetTester tester) async {
  final boundary =
      _boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final bytes = await tester.runAsync(() async {
    final image = await boundary.toImage();
    final data = await image.toByteData();
    image.dispose();
    return data!.buffer.asUint8List().toList();
  });
  return bytes!;
}

/// Whether the table shows what it shows when every render object paints
/// again.
Future<void> _expectRepaintsTheSame(WidgetTester tester, String when) async {
  final kept = await _pixels(tester);
  void repaint(RenderObject object) {
    object
      ..markNeedsPaint()
      ..visitChildren(repaint);
  }

  repaint(_boundary.currentContext!.findRenderObject()!);
  await tester.pump();
  final painted = await _pixels(tester);
  var differ = 0;
  for (var i = 0; i < kept.length; i++) {
    if (kept[i] != painted[i]) differ++;
  }
  expect(differ, 0, reason: '$differ bytes differ $when');
}

void _run3() {
  for (final look in _looks) {
    testWidgets('${look.name}: a drag over midpoints', (tester) async {
      await _pumpLook(tester, look);
      final start = tester.getCenter(find.text('C1'));
      final gesture = await tester.startGesture(
        start,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump(const Duration(milliseconds: 50));
      final step = look.rtl ? -20.0 : 20.0;
      for (var i = 0; i < 14; i++) {
        await gesture.moveBy(Offset(step, 0));
        await tester.pump(const Duration(milliseconds: 40));
        if (i.isEven) await _expectRepaintsTheSame(tester, 'at move $i');
      }
      await gesture.up();
      await tester.pump(const Duration(milliseconds: 60));
      await _expectRepaintsTheSame(tester, 'after the drop');
      await tester.pumpAndSettle();
      await _expectRepaintsTheSame(tester, 'settled after the drop');
      await unmount(tester);
    });

    testWidgets('${look.name}: moves the app makes', (tester) async {
      final app = await _pumpLook(tester, look);
      app.move('c5', 'c1');
      await tester.pump(const Duration(milliseconds: 30));
      await _expectRepaintsTheSame(tester, 'after a move');
      await tester.pumpAndSettle();
      app.move('c7', 'c3');
      await tester.pumpAndSettle();
      await _expectRepaintsTheSame(tester, 'after a second move');
      app.move('c8', 'c0', pin: MzColumnPin.leading);
      await tester.pumpAndSettle();
      await _expectRepaintsTheSame(tester, 'after a pin');
      app.setColumns(_columns(look, _leaves(look)));
      await tester.pumpAndSettle();
      await _expectRepaintsTheSame(tester, 'after the first order again');
      await unmount(tester);
    });
  }

  testWidgets('a move from the keyboard', (tester) async {
    await _pumpLook(tester, _looks.first);
    // The cursor on c2's cell in the first row.
    await tester.tapAt(tester.getCenter(find.text('C2')) + const Offset(0, 30));
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump(const Duration(milliseconds: 30));
    await _expectRepaintsTheSame(tester, 'just after the move');
    await tester.pumpAndSettle();
    await _expectRepaintsTheSame(tester, 'after the move');
    await unmount(tester);
  });
}

// ---- columns/mz_column_reordering_test.dart ----
// The neighbours' slide during a column move (§2.11): a cell the drag's
// new order puts elsewhere slides there from where it showed, painted, hit
// and described where it is, eased by the State's one animation (as
// SliverReorderableList eases its items), with no row build. A key's move
// puts the cells at their places at once, as legacy's did (its key and
// screen reader steps changed the order with no slide: checked against a
// legacy probe, which scheduled no frame after a key move and did during
// a drag's crossing). The slide is there for a table that turns moves on
// later. Ported from
// test/legacy/cell_row/mz_cell_animated_offsets_test.dart.

const _medium = Duration(milliseconds: 200);

Widget _table({ValueListenable<bool>? moves}) {
  var columns = <MzColumnNode>[
    for (final id in ['a', 'b', 'c', 'd'])
      MzColumn(
        id: id,
        title: id.toUpperCase(),
        width: const MzColumnWidth.fixed(100),
        text: (i) => '$id$i',
      ),
  ];
  Widget table(StateSetter setState, {required bool on}) => MzTable.builder(
    rowCount: 10,
    columns: columns,
    navigation: const MzTableNavigation.cells(),
    columnReordering: on
        ? MzColumnReordering(
            onReorder: (event) {
              if (event is MzColumnReorderEnd) {
                setState(() => columns = event.applyTo(columns));
              }
            },
          )
        : null,
  );
  return StatefulBuilder(
    builder: (context, setState) => moves == null
        ? table(setState, on: true)
        : ValueListenableBuilder<bool>(
            valueListenable: moves,
            builder: (context, on, _) => table(setState, on: on),
          ),
  );
}

/// The left of column [id]'s cell in data row 1, on screen.
double _left(WidgetTester tester, Object id) =>
    cellRect(tester, dataRow(1), id)!.left;

void _run4() {
  for (final direction in TextDirection.values) {
    testWidgets('a neighbour slides to its new place (${direction.name})', (
      tester,
    ) async {
      await pumpTable(tester, _table(), direction: direction);
      final rtl = direction == TextDirection.rtl;
      final b = _left(tester, 'b');
      final header = tester.getRect(headerRow());
      final at = Offset(rtl ? 550 : 50, header.center.dy);
      final g = await tester.startGesture(at, kind: PointerDeviceKind.mouse);
      await g.moveBy(Offset(rtl ? -20 : 20, 0));
      await tester.pump();
      // Past B's middle: b's new place is a's (100 to the start).
      await g.moveBy(Offset(rtl ? -40 : 40, 0));
      await tester.pump();
      expect(_left(tester, 'b'), b, reason: 'it starts where it showed');
      await tester.pump(_medium ~/ 2);
      final half = _left(tester, 'b');
      expect((half - b).abs(), inExclusiveRange(0, 100));
      await tester.pump(_medium);
      expect(_left(tester, 'b'), b + (rtl ? 100 : -100));
      await g.up();
      await tester.pumpAndSettle();
      expect(_left(tester, 'b'), b + (rtl ? 100 : -100));
    });
  }

  testWidgets('a slide in progress goes on from where the cell is, and the '
      "cell's node is where it shows", (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpTable(tester, _table());
    // The left of b1's node on screen, through the nodes' transforms.
    double nodeLeft() {
      final node = find.semantics.byLabel('b1').evaluate().single;
      var rect = node.rect;
      for (var n = node; n.parent != null; n = n.parent!) {
        if (n.transform case final transform?) {
          rect = MatrixUtils.transformRect(transform, rect);
        }
      }
      return rect.left / tester.view.devicePixelRatio;
    }

    final header = tester.getRect(headerRow());
    final g = await tester.startGesture(
      Offset(50, header.center.dy),
      kind: PointerDeviceKind.mouse,
    );
    await g.moveBy(const Offset(20, 0));
    await tester.pump();
    await g.moveBy(const Offset(40, 0));
    await tester.pump();
    await tester.pump(_medium ~/ 4);
    final half = _left(tester, 'b');
    expect(half, inExclusiveRange(20, 80));
    final rest = nodeLeft() - half;
    expect(rest.abs(), lessThan(15), reason: 'the node is on the cell');
    // Back before B's middle: b slides back from where it is now.
    await g.moveBy(const Offset(-40, 0));
    await tester.pump();
    expect(_left(tester, 'b'), moreOrLessEquals(half, epsilon: 0.5));
    await tester.pumpAndSettle();
    expect(_left(tester, 'b'), 100);
    await g.up();
    await tester.pumpAndSettle();
    semantics.dispose();
  });

  testWidgets('a slide builds no row', (tester) async {
    await pumpTable(tester, _table());
    final header = tester.getRect(headerRow());
    final g = await tester.startGesture(
      Offset(50, header.center.dy),
      kind: PointerDeviceKind.mouse,
    );
    await g.moveBy(const Offset(20, 0));
    await tester.pump();
    final builds = await listBuildsDuring(() async {
      await g.moveBy(const Offset(40, 0));
      await tester.pump();
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 40));
      }
    });
    expect(builds, 0);
    await g.up();
    await tester.pumpAndSettle();
  });

  /// Moves the column of the cell with the cursor one place to the right
  /// with the key's intent.
  Future<void> moveRight(WidgetTester tester) async {
    Actions.invoke(
      FocusManager.instance.primaryFocus!.context!,
      const MzMoveColumnIntent(left: false),
    );
    await tester.pump();
  }

  testWidgets("a key's move puts the cells at their places at once, as "
      'legacy', (tester) async {
    await pumpTable(tester, _table());
    await tester.tapAt(const Offset(50, 45));
    await tester.pump();
    final a = _left(tester, 'a');
    final b = _left(tester, 'b');
    await moveRight(tester);
    // The app applied the move: a's place is b's, b's a's, at once.
    expect(_left(tester, 'a'), b);
    expect(_left(tester, 'b'), a);
    expect(tester.binding.hasScheduledFrame, isFalse, reason: 'no slide');
  });

  testWidgets('the slide works for a table that turns moves on later', (
    tester,
  ) async {
    final moves = ValueNotifier(false);
    addTearDown(moves.dispose);
    await pumpTable(tester, _table(moves: moves));
    moves.value = true;
    await tester.pump();
    final b = _left(tester, 'b');
    final header = tester.getRect(headerRow());
    final g = await tester.startGesture(
      Offset(50, header.center.dy),
      kind: PointerDeviceKind.mouse,
    );
    await g.moveBy(const Offset(20, 0));
    await tester.pump();
    await g.moveBy(const Offset(40, 0));
    await tester.pump();
    await tester.pump(_medium ~/ 2);
    expect(_left(tester, 'b'), inExclusiveRange(b - 100, b));
    await tester.pumpAndSettle();
    expect(_left(tester, 'b'), b - 100);
    await g.up();
    await tester.pumpAndSettle();
  });

  testWidgets('reordering inside a column group does not shift the unmoved '
      'group band sideways over its neighbor', (tester) async {
    final columns = <MzColumnNode>[
      const MzColumnGroup(
        id: 'G',
        label: 'Group',
        children: [
          MzColumn(id: 'a', title: 'A', width: MzColumnWidth.fixed(100)),
          MzColumn(id: 'b', title: 'B', width: MzColumnWidth.fixed(100)),
        ],
      ),
      const MzColumn(id: 'c', title: 'C', width: MzColumnWidth.fixed(100)),
    ];
    await pumpTable(
      tester,
      MzTable.builder(
        rowCount: 3,
        itemExtent: 30,
        columns: columns,
        columnReordering: MzColumnReordering(onReorder: (_) {}),
      ),
    );
    final leaf = rowsOf(tester)
        .firstWhere((r) => r.role == MzTableRowRole.header);
    final band = rowsOf(tester)
        .firstWhere((r) => r.role == MzTableRowRole.band);
    expect(band.debugCellRects['a']!.left, 0);
    // Drag 'a' past 'b' inside group G.
    final g = await tester.startGesture(
      leaf.localToGlobal(const Offset(50, 15)),
      kind: PointerDeviceKind.mouse,
    );
    await g.moveBy(const Offset(20, 0));
    await tester.pump();
    await g.moveBy(const Offset(50, 0));
    await tester.pump();
    await tester.pump(_medium ~/ 2);
    // The group band G spans [0, 200] before AND after swapping a and b; it
    // must stay at left == 0 instead of sliding sideways by b's slide offset.
    final bandLeft = band.debugCellRects.values.first.left;
    expect(bandLeft, closeTo(0, 0.5));
    await g.up();
    await tester.pumpAndSettle();
  });

  test(
    'mzDropAt crosses pin boundaries rightward and MzColumnReordering values',
    () {
      // [A(lead), B(lead), C(none)] dragging A right past B into C with all.
      final plan1 = MzColumnPlan(const [
        MzColumn(
          id: 'a',
          width: MzColumnWidth.fixed(100),
          pin: MzColumnPin.leading,
        ),
        MzColumn(
          id: 'b',
          width: MzColumnWidth.fixed(100),
          pin: MzColumnPin.leading,
        ),
        MzColumn(id: 'c', width: MzColumnWidth.fixed(100)),
      ]);
      final sol1 = plan1.solve(400);
      final drop1 = mzDropAt(
        plan1,
        sol1,
        plan1.leaves,
        plan1.leaves.first,
        260,
        MzColumnReorderBehavior.all,
      );
      expect(drop1?.$1, ['b', 'c', 'a']);
      expect(drop1?.$2, MzColumnPin.none);

      // [A(none), B(none), C(trail)] dragging A right into C with all.
      final plan2 = MzColumnPlan(const [
        MzColumn(id: 'a', width: MzColumnWidth.fixed(100)),
        MzColumn(id: 'b', width: MzColumnWidth.fixed(100)),
        MzColumn(
          id: 'c',
          width: MzColumnWidth.fixed(100),
          pin: MzColumnPin.trailing,
        ),
      ]);
      final sol2 = plan2.solve(400);
      final drop2 = mzDropAt(
        plan2,
        sol2,
        plan2.leaves,
        plan2.leaves.first,
        360,
        MzColumnReorderBehavior.all,
      );
      expect(drop2?.$1, ['b', 'c', 'a']);
      expect(drop2?.$2, MzColumnPin.trailing);

      void cb(MzColumnReorderEvent _) {}
      final r1 = MzColumnReordering(
        onReorder: cb,
        behavior: MzColumnReorderBehavior.all,
      );
      final r2 = MzColumnReordering(
        onReorder: cb,
        behavior: MzColumnReorderBehavior.all,
      );
      expect(r1, r2);
      expect(r1.hashCode, r2.hashCode);
      expect(r1.toString(), contains('behavior: all'));
      expect(
        const MzColumnReorderStart(
          columnId: 'a',
          from: 0,
          pin: MzColumnPin.none,
        ).toString(),
        contains('MzColumnReorderStart'),
      );
      expect(
        const MzColumnReorderUpdate(
          columnId: 'a',
          from: 0,
          to: 1,
          pin: MzColumnPin.none,
        ).toString(),
        contains('MzColumnReorderUpdate'),
      );
      expect(
        const MzColumnReorderEnd(
          columnId: 'a',
          from: 0,
          to: 1,
          pin: MzColumnPin.none,
          order: ['b', 'a'],
        ).toString(),
        contains('MzColumnReorderEnd'),
      );

      final custom = MzColumnReordering(
        onReorder: cb,
        sourceMode: MzDragSourceMode.hidden,
        displaceColumns: false,
        dropIndicator: const MzLineDropIndicator(thickness: 3),
        feedbackBuilder: (_, d) => d.child,
        animationStyle: AnimationStyle.noAnimation,
      );
      expect(custom == r1, isFalse);
      expect(custom.toString(), contains('sourceMode: hidden'));
      expect(custom.toString(), contains('columns stay put'));
      expect(custom.toString(), contains('has feedbackBuilder'));
    },
  );

  testWidgets(
    'displaceColumns: false keeps columns stationary with vertical drop '
    'indicator and commits order on drop',
    (tester) async {
      const indicatorColor = Color(0xffdd2244);
      final events = <MzColumnReorderEvent>[];
      var cols = <MzColumnNode>[
        for (final id in const ['a', 'b', 'c'])
          MzColumn(
            id: id,
            title: id.toUpperCase(),
            width: const MzColumnWidth.fixed(100),
            text: (i) => '$id$i',
          ),
      ];
      late StateSetter rebuild;
      await pumpTable(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            return MzTable.builder(
              rowCount: 4,
              rowKey: (i) => i,
              itemExtent: 30,
              columns: cols,
              columnReordering: MzColumnReordering(
                displaceColumns: false,
                sourceMode: MzDragSourceMode.hidden,
                dropIndicator: const MzLineDropIndicator(
                  color: indicatorColor,
                  thickness: 3,
                ),
                onReorder: (e) {
                  events.add(e);
                  if (e is MzColumnReorderEnd && !e.cancelled) {
                    rebuild(() => cols = e.applyTo(cols));
                  }
                },
              ),
            );
          },
        ),
        size: const Size(400, 200),
      );
      final header = rowsOf(tester)
          .firstWhere((r) => r.role == MzTableRowRole.header);
      final row0 = rowsOf(tester)
          .firstWhere((r) => r.role == MzTableRowRole.data && r.index == 0);
      final node = tester.renderObject(find.byType(MzTableNode));

      final drag = await tester.startGesture(
        header.localToGlobal(const Offset(50, 15)),
        kind: PointerDeviceKind.mouse,
      );
      await drag.moveBy(const Offset(20, 0));
      await tester.pump();
      // Cross midpoint of column 'b' (x = 150).
      await drag.moveBy(const Offset(110, 0));
      await tester.pump();
      // Columns stay in place during drag while drop indicator paints on node.
      expect(row0.debugCellRects['b']!.left, 100);
      expect(
        node,
        paints
          ..rect(rect: const Rect.fromLTRB(0, 0, 400, 30))
          ..restore()
          ..rect(
            rect: const Rect.fromLTRB(198.5, 0, 201.5, 150),
            color: indicatorColor,
          ),
      );
      expect(events.whereType<MzColumnReorderUpdate>(), isNotEmpty);

      await drag.up();
      await tester.pumpAndSettle();
      expect(MzColumnPlan(cols).leaves.map((c) => c.id).toList(), [
        'b',
        'a',
        'c',
      ]);
    },
  );

  testWidgets('feedbackBuilder receives MzColumnDragDetails and animationStyle '
      'AnimationStyle.noAnimation skips neighbor slide', (tester) async {
    MzColumnDragDetails? seen;
    await pumpTable(
      tester,
      MzTable.builder(
        rowCount: 3,
        rowKey: (i) => i,
        itemExtent: 30,
        columns: [
          for (final id in const ['a', 'b', 'c'])
            MzColumn(
              id: id,
              title: 'Col $id',
              width: const MzColumnWidth.fixed(100),
              text: (i) => '$id$i',
            ),
        ],
        columnReordering: MzColumnReordering(
          animationStyle: AnimationStyle.noAnimation,
          feedbackBuilder: (context, details) {
            seen = details;
            return Container(
              key: const ValueKey('custom-col-feedback'),
              width: details.size.width,
              height: details.size.height,
              alignment: Alignment.center,
              child: Text('Dragging ${details.column.id}'),
            );
          },
          onReorder: (_) {},
        ),
      ),
      size: const Size(400, 200),
    );
    final header = rowsOf(tester)
        .firstWhere((r) => r.role == MzTableRowRole.header);
    final drag = await tester.startGesture(
      header.localToGlobal(const Offset(50, 15)),
      kind: PointerDeviceKind.mouse,
    );
    await drag.moveBy(const Offset(20, 0));
    await tester.pump();
    expect(find.byKey(const ValueKey('custom-col-feedback')), findsOneWidget);
    expect(find.text('Dragging a'), findsOneWidget);
    expect(seen?.column.id, 'a');
    expect(seen?.from, 0);
    expect(seen?.size.width, closeTo(100, 1));

    // Cross column 'b': with AnimationStyle.noAnimation, 'b' lands at x = 0
    // immediately without mid-slide interpolation.
    await drag.moveBy(const Offset(110, 0));
    await tester.pump();
    final row0 = rowsOf(tester)
        .firstWhere((r) => r.role == MzTableRowRole.data && r.index == 0);
    expect(row0.debugCellRects['b']!.left, 0);
    await drag.up();
    await tester.pumpAndSettle();
  });
}
