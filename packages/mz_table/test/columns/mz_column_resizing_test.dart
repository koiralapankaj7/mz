import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/columns/mz_column.dart' show mzLeavesOf;
import 'package:mz_table/src/columns/mz_column_resizing.dart';

import '../support/action_cost_budgets.dart' show ActionBudget;
import '../support/counting_delegate.dart';
import '../support/perf_harness.dart';
import '../support/table_harness.dart';

void main() {
  _run0(); // mz_column_resizing
  _run1(); // mz_column_resizing_cascade
  _run2(); // mz_column_resizing_chain
  _run3(); // mz_column_resizing_cost
  _run4(); // mz_column_resizing_drag
  _run5(); // mz_column_resizing_step_cost
  _run6(); // mz_column_resizing_theme
}

// ---- columns/mz_column_resizing_test.dart ----
// Column resizing of the new table (MzSliverTable.columnResizing): a drag
// of a header handle previews the widths and reports each phase; the app
// keeps them by applying the end (as Slider's value is the app's); a
// double tap fits; Alt+Left and Alt+Right step the focused cell's column;
// a screen reader's increase and decrease do the same. Ported from
// test/legacy/columns/mz_column_resizing_test.dart and
// test/legacy/columns/mz_column_resizing_events_test.dart.

/// Three resizable columns, 100 wide, and the app that keeps their widths.
class _App {
  _App({
    this.behavior,
    this.theme = const MzColumnResizeThemeData(),
    this.apply = true,
  });

  final MzResizeBehavior? behavior;
  final MzColumnResizeThemeData theme;
  final bool apply;
  final events = <MzColumnResizeEvent>[];
  List<MzColumnNode> columns = [
    for (final id in ['a', 'b', 'c'])
      MzColumn(
        id: id,
        title: id.toUpperCase(),
        width: const MzColumnWidth.resizable(
          100,
          minExtent: 40,
          maxExtent: 400,
        ),
        text: (i) => '$id$i',
      ),
  ];

  Widget build({MzTableNavigation? navigation}) => StatefulBuilder(
    builder: (context, setState) => MzTable.builder(
      rowCount: 20,
      columns: columns,
      navigation: navigation,
      columnResizing: MzColumnResizing(
        behavior: behavior,
        theme: theme,
        onResize: (event) {
          events.add(event);
          if (apply && event is MzColumnResizeEnd) {
            setState(() => columns = event.applyTo(columns));
          }
        },
      ),
    ),
  );

  double widthOf(Object id) =>
      (mzLeaves(columns).firstWhere((c) => c.id == id).width
              as MzResizableColumnWidth)
          .initial;
}

List<MzColumn> mzLeaves(List<MzColumnNode> nodes) => [
  for (final node in nodes)
    if (node is MzColumn)
      node
    else
      ...mzLeaves((node as MzColumnGroup).children),
];

void _run0() {
  testWidgets('a drag of the edge previews, reports and keeps the width', (
    tester,
  ) async {
    final app = _App();
    await pumpTable(tester, app.build());
    // The edge between A and B, in the header.
    final g = await tester.startGesture(
      const Offset(98, 15),
      kind: PointerDeviceKind.mouse,
    );
    await g.moveBy(const Offset(30, 0));
    await tester.pump();
    expect(app.events.first, isA<MzColumnResizeStart>());
    expect(solutionOf(tester).widthById['a'], 130);
    // The app's columns are unchanged until the end.
    expect(app.widthOf('a'), 100);
    await g.moveBy(const Offset(20, 0));
    await tester.pump();
    expect(solutionOf(tester).widthById['a'], 150);
    final update = app.events.whereType<MzColumnResizeUpdate>().last;
    expect(update.widths, {'a': 150});
    await g.up();
    await tester.pump(kDoubleTapTimeout);
    final end = app.events.last as MzColumnResizeEnd;
    expect(end.reason, MzColumnResizeReason.drag);
    expect(end.cancelled, isFalse);
    expect(end.widths, {'a': 150});
    expect(app.widthOf('a'), 150);
    expect(solutionOf(tester).widthById['a'], 150);
  });

  testWidgets('a resize the app does not apply snaps back at the end', (
    tester,
  ) async {
    final app = _App(apply: false);
    await pumpTable(tester, app.build());
    final g = await tester.startGesture(
      const Offset(98, 15),
      kind: PointerDeviceKind.mouse,
    );
    await g.moveBy(const Offset(40, 0));
    await tester.pump();
    expect(solutionOf(tester).widthById['a'], 140);
    await g.up();
    await tester.pump(kDoubleTapTimeout);
    expect(solutionOf(tester).widthById['a'], 100);
  });

  testWidgets('the width stays in its bounds and the edge keeps with the '
      'pointer', (tester) async {
    final app = _App();
    await pumpTable(tester, app.build());
    final g = await tester.startGesture(
      const Offset(98, 15),
      kind: PointerDeviceKind.mouse,
    );
    await g.moveBy(const Offset(-90, 0));
    await tester.pump();
    expect(solutionOf(tester).widthById['a'], 40);
    // The 30 px the minimum held back are made up first.
    await g.moveBy(const Offset(20, 0));
    await tester.pump();
    expect(solutionOf(tester).widthById['a'], 40);
    await g.moveBy(const Offset(20, 0));
    await tester.pump();
    expect(solutionOf(tester).widthById['a'], 50);
    await g.up();
    await tester.pump(kDoubleTapTimeout);
  });

  testWidgets('push and pull: the next column gives up the width', (
    tester,
  ) async {
    final app = _App(behavior: MzResizeBehavior.pushAndPull);
    await pumpTable(tester, app.build());
    final g = await tester.startGesture(
      const Offset(98, 15),
      kind: PointerDeviceKind.mouse,
    );
    await g.moveBy(const Offset(30, 0));
    await tester.pump();
    await g.up();
    await tester.pump(kDoubleTapTimeout);
    expect(app.widthOf('a'), 130);
    expect(app.widthOf('b'), 70);
    expect(app.widthOf('c'), 100);
  });

  // Ported from legacy "the theme behavior applies when the feature gives
  // none": the theme is the settings' own (MzColumnResizing.theme), not
  // the table theme's; the settings' behavior wins over it.
  testWidgets("the theme's behavior applies when the settings give none", (
    tester,
  ) async {
    Future<void> drag() async {
      final g = await tester.startGesture(
        const Offset(98, 15),
        kind: PointerDeviceKind.mouse,
      );
      await g.moveBy(const Offset(30, 0));
      await tester.pump();
      await g.up();
      await tester.pump(kDoubleTapTimeout);
    }

    const pushAndPull = MzColumnResizeThemeData(
      behavior: MzResizeBehavior.pushAndPull,
    );
    final app = _App(theme: pushAndPull);
    await pumpTable(tester, app.build());
    await drag();
    expect((app.widthOf('a'), app.widthOf('b')), (130.0, 70.0));

    final over = _App(behavior: MzResizeBehavior.normal, theme: pushAndPull);
    await pumpTable(tester, over.build());
    await drag();
    expect((over.widthOf('a'), over.widthOf('b')), (130.0, 100.0));
  });

  testWidgets('cascade: the columns after the edge give up the width, '
      'nearest first', (tester) async {
    final app = _App(behavior: MzResizeBehavior.cascade);
    await pumpTable(tester, app.build());
    final g = await tester.startGesture(
      const Offset(98, 15),
      kind: PointerDeviceKind.mouse,
    );
    await g.moveBy(const Offset(100, 0));
    await tester.pump();
    await g.up();
    await tester.pump(kDoubleTapTimeout);
    expect(app.widthOf('a'), 200);
    expect(app.widthOf('b'), 40);
    expect(app.widthOf('c'), 60);
  });

  testWidgets('a cancelled drag reports its end cancelled', (tester) async {
    final app = _App(apply: false);
    await pumpTable(tester, app.build());
    final g = await tester.startGesture(
      const Offset(98, 15),
      kind: PointerDeviceKind.mouse,
    );
    await g.moveBy(const Offset(30, 0));
    await tester.pump();
    await g.cancel();
    await tester.pump(kDoubleTapTimeout);
    final end = app.events.last as MzColumnResizeEnd;
    expect(end.cancelled, isTrue);
    expect(solutionOf(tester).widthById['a'], 100);
  });

  testWidgets('a press on the handle does not reach the header', (
    tester,
  ) async {
    final sorts = <MzSortChange>[];
    final app = _App();
    await pumpTable(
      tester,
      StatefulBuilder(
        builder: (context, setState) => MzTable.builder(
          rowCount: 5,
          columns: app.columns,
          sorting: MzTableSorting(sortKeys: const [], onSort: sorts.add),
          columnResizing: MzColumnResizing(onResize: app.events.add),
        ),
      ),
    );
    await tester.tapAt(const Offset(98, 15), kind: PointerDeviceKind.mouse);
    await tester.pump(kDoubleTapTimeout);
    expect(sorts, isEmpty);
    await tester.tapAt(const Offset(50, 15), kind: PointerDeviceKind.mouse);
    await tester.pump(kDoubleTapTimeout);
    expect(sorts, hasLength(1));
  });

  testWidgets('the mouse over a handle shows the resize cursor', (
    tester,
  ) async {
    final app = _App();
    await pumpTable(tester, app.build());
    final mouse = await tester.createGesture(
      kind: PointerDeviceKind.mouse,
      pointer: 1,
    );
    await mouse.addPointer(location: const Offset(50, 15));
    await tester.pump();
    expect(
      RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
      isNot(SystemMouseCursors.resizeColumn),
    );
    await mouse.moveTo(const Offset(98, 15));
    await tester.pump();
    expect(
      RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
      SystemMouseCursors.resizeColumn,
    );
    await mouse.removePointer();
  });

  // Audit 7 P7-4: the fit measures the rows on screen (and the rows the
  // delegate names, below), never every row: a wide cell on screen
  // widens the column, one out of view does not (legacy measured every
  // data row; ruled R4).
  for (final (wide, shown) in [(2, true), (15, false)]) {
    testWidgets('a double tap on the handle fits the column to the rows on '
        'screen (wide cell in row $wide)', (tester) async {
      final app = _App()
        ..columns = [
          MzColumn(
            id: 'a',
            title: 'A',
            width: const MzColumnWidth.resizable(
              60,
              minExtent: 30,
              maxExtent: 2000,
            ),
            text: (i) => i == wide ? 'W' * 40 : 'x',
          ),
        ];
      await pumpTable(tester, app.build());
      await tester.tapAt(const Offset(58, 15), kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(const Offset(58, 15), kind: PointerDeviceKind.mouse);
      await tester.pump(kDoubleTapTimeout);
      final end = app.events.last as MzColumnResizeEnd;
      expect(end.reason, MzColumnResizeReason.fit);
      expect(app.widthOf('a'), shown ? greaterThan(300) : lessThan(100));
    });
  }

  testWidgets("Alt+Right and Alt+Left step the focused cell's column", (
    tester,
  ) async {
    final app = _App();
    await pumpTable(
      tester,
      app.build(navigation: const MzTableNavigation.cells()),
    );
    await tester.tapAt(const Offset(50, 45));
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pump();
    expect(app.widthOf('a'), 116);
    final end = app.events.last as MzColumnResizeEnd;
    expect(end.reason, MzColumnResizeReason.keyboard);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pump();
    expect(app.widthOf('a'), 84);
  });

  testWidgets("a screen reader's increase and decrease resize the column", (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final app = _App();
    await pumpTable(tester, app.build());
    final node = tester.getSemantics(find.text('B'));
    node.owner!.performAction(node.id, SemanticsAction.increase);
    await tester.pump();
    expect(app.widthOf('b'), 116);
    expect(
      (app.events.last as MzColumnResizeEnd).reason,
      MzColumnResizeReason.semantics,
    );
    semantics.dispose();
  });

  testWidgets("RTL: the edge is the column's left side and a drag left "
      'widens', (tester) async {
    final app = _App();
    await pumpTable(tester, app.build(), direction: TextDirection.rtl);
    // A is at the right: 500..600, its edge at 500.
    final g = await tester.startGesture(
      const Offset(502, 15),
      kind: PointerDeviceKind.mouse,
    );
    await g.moveBy(const Offset(-30, 0));
    await tester.pump();
    await g.up();
    await tester.pump(kDoubleTapTimeout);
    expect(app.widthOf('a'), 130);
  });

  testWidgets('without columnResizing a drag of the edge resizes nothing', (
    tester,
  ) async {
    final app = _App();
    await pumpTable(tester, MzTable.builder(rowCount: 5, columns: app.columns));
    final g = await tester.startGesture(
      const Offset(98, 15),
      kind: PointerDeviceKind.mouse,
    );
    await g.moveBy(const Offset(30, 0));
    await tester.pump();
    expect(solutionOf(tester).widthById['a'], 100);
    await g.up();
    await tester.pump(kDoubleTapTimeout);
  });

  testWidgets('push and pull and cascade report every column they change', (
    tester,
  ) async {
    for (final behavior in [
      MzResizeBehavior.pushAndPull,
      MzResizeBehavior.cascade,
    ]) {
      final app = _App(behavior: behavior, apply: false);
      await pumpTable(tester, app.build());
      final g = await tester.startGesture(
        const Offset(98, 15),
        kind: PointerDeviceKind.mouse,
      );
      await g.moveBy(const Offset(100, 0));
      await tester.pump();
      await g.up();
      await tester.pump(kDoubleTapTimeout);
      final end = app.events.last as MzColumnResizeEnd;
      expect(
        end.widths,
        behavior == MzResizeBehavior.pushAndPull
            ? {'a': 160, 'b': 40}
            : {'a': 200, 'b': 40, 'c': 60},
        reason: '$behavior',
      );
    }
  });

  testWidgets('a width the app sets is never reported', (tester) async {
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
    update(
      () => app.columns = const MzColumnResizeEnd(
        columnId: 'a',
        widths: {'a': 180},
        reason: MzColumnResizeReason.drag,
      ).applyTo(app.columns),
    );
    await tester.pump();
    expect(solutionOf(tester).widthById['a'], 180);
    expect(app.events, isEmpty);
  });

  test('applyTo is pure and keeps groups', () {
    const columns = <MzColumnNode>[
      MzColumnGroup(
        id: 'g',
        label: 'G',
        children: [
          MzColumn(id: 'a', title: 'A', width: MzColumnWidth.resizable(100)),
          MzColumn(id: 'b', title: 'B', width: MzColumnWidth.fixed(100)),
        ],
      ),
    ];
    final out = const MzColumnResizeEnd(
      columnId: 'a',
      widths: {'a': 150},
      reason: MzColumnResizeReason.drag,
    ).applyTo(columns);
    expect(out.single, isA<MzColumnGroup>());
    expect(mzLeaves(out).map((c) => c.id), ['a', 'b']);
    expect((mzLeaves(out).first.width as MzResizableColumnWidth).initial, 150);
    expect(
      (mzLeaves(columns).first.width as MzResizableColumnWidth).initial,
      100,
    );
  });

  testWidgets("RTL: Alt+Left widens the focused cell's column", (tester) async {
    final app = _App();
    await pumpTable(
      tester,
      app.build(navigation: const MzTableNavigation.cells()),
      direction: TextDirection.rtl,
    );
    await tester.tapAt(const Offset(550, 45));
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pump();
    expect(app.widthOf('a'), 116);
  });

  testWidgets('canResize and MzColumn.actions leave columns without a '
      'handle', (tester) async {
    final events = <MzColumnResizeEvent>[];
    Widget table({bool Function(MzColumn column)? canResize}) =>
        MzTable.builder(
          rowCount: 5,
          columns: [
            for (final id in ['a', 'b', 'c'])
              MzColumn(
                id: id,
                title: id.toUpperCase(),
                width: const MzColumnWidth.resizable(100),
                actions: id == 'b'
                    ? MzColumnAction.defaults.difference({
                        MzColumnAction.resize,
                      })
                    : MzColumnAction.defaults,
                text: (i) => '$id$i',
              ),
          ],
          columnResizing: MzColumnResizing(
            onResize: events.add,
            canResize: canResize,
          ),
        );
    Future<Set<Object>> resized() async {
      final ids = <Object>{};
      for (final edge in [98.0, 198.0, 298.0]) {
        events.clear();
        final g = await tester.startGesture(
          Offset(edge, 15),
          kind: PointerDeviceKind.mouse,
        );
        await g.moveBy(const Offset(20, 0));
        await tester.pump();
        await g.up();
        await tester.pump(kDoubleTapTimeout);
        if (events.isNotEmpty) ids.add(events.first.columnId);
      }
      return ids;
    }

    await pumpTable(tester, table());
    expect(await resized(), {'a', 'c'}, reason: "b's actions leave it out");
    await pumpTable(tester, table(canResize: (column) => column.id == 'a'));
    expect(await resized(), {'a'});
  });

  testWidgets('a double tap fit reads only the rows the delegate names', (
    tester,
  ) async {
    // A delegate that knows its widest rows names them (fitRows); the fit
    // measures no others.
    final measured = <int>{};
    final app = _App()
      ..columns = [
        MzColumn(
          id: 'a',
          title: 'A',
          width: const MzColumnWidth.resizable(60, maxExtent: 2000),
          text: (i) {
            measured.add(i);
            return i == 99999 ? 'W' * 40 : 'x';
          },
        ),
      ];
    await pumpTable(
      tester,
      StatefulBuilder(
        builder: (context, setState) => MzTable.builder(
          rowCount: 100000,
          fitRows: (_) => const [0, 99999],
          columns: app.columns,
          columnResizing: MzColumnResizing(
            onResize: (event) {
              app.events.add(event);
              if (event is MzColumnResizeEnd) {
                setState(() => app.columns = event.applyTo(app.columns));
              }
            },
          ),
        ),
      ),
    );
    measured.clear();
    await tester.tapAt(const Offset(58, 15), kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(const Offset(58, 15), kind: PointerDeviceKind.mouse);
    await tester.pump(kDoubleTapTimeout);
    expect(app.widthOf('a'), greaterThan(300));
    // The named rows, and the rows on screen that paint again.
    expect(measured, containsAll([0, 99999]));
    expect(measured.where((i) => i > 40 && i != 99999), isEmpty);
  });

  test('MzColumnResizing compares its settings, not its callback', () {
    void a(MzColumnResizeEvent _) {}
    void b(MzColumnResizeEvent _) {}
    expect(MzColumnResizing(onResize: a), MzColumnResizing(onResize: b));
    expect(
      MzColumnResizing(onResize: a, keyboardStep: 4),
      isNot(MzColumnResizing(onResize: a)),
    );
    expect(
      MzColumnResizing(onResize: a, behavior: MzResizeBehavior.cascade),
      isNot(MzColumnResizing(onResize: a)),
    );
  });
}

// ---- columns/mz_column_resizing_test.dart ----
// The cascade resize (MzResizeBehavior.cascade): the edge grows the
// columns before it, nearest first, each to its maximum, while the
// columns after it give the same width, nearest first, each to its
// minimum; the chain keeps to the column's group and pinned side and
// skips strips. Ported from test/legacy/pinning/mz_minimized_strips
// _cascade_test.dart (mzApplyResizeChain, MzTableColumns.resizeChain and
// "cascade resizes siblings from the header").

MzColumn _column(
  String id,
  double width, {
  MzColumnPin pin = MzColumnPin.none,
  bool minimized = false,
}) => MzColumn(
  id: id,
  title: 'Col $id',
  width: MzColumnWidth.resizable(width, minExtent: 50, maxExtent: 200),
  pin: pin,
  minimized: minimized,
  text: (i) => '$id$i',
);

/// The widths a cascade of [delta] gives the chain [before] / [after]
/// (nearest first), all four columns' widths in a, b, c, d order.
List<double> _cascade(
  List<MzColumn> before,
  List<MzColumn> after,
  double delta,
) {
  final all = [...before, ...after];
  final start = {
    for (final c in all) c.id: (c.width as MzResizableColumnWidth).initial,
  };
  final out = mzResizedWidths(
    (before: before, after: after),
    start,
    delta,
    MzResizeBehavior.cascade,
  );
  final ids = all.map((c) => c.id).toList()
    ..sort((x, y) => '$x'.compareTo('$y'));
  return [for (final id in ids) out[id] ?? start[id]!];
}

void _run1() {
  group('the cascade widths', () {
    test('grows before and shrinks after, nearest first', () {
      final a = _column('a', 100);
      final b = _column('b', 180);
      final c = _column('c', 100);
      final d = _column('d', 100);
      // The edge after b moves +60: b grows to its 200 max, then a takes
      // the rest; c shrinks to its 50 min, then d gives the rest.
      expect(_cascade([b, a], [c, d], 60), [140, 200, 50, 90]);
    });

    test('shrinking cascades the other way', () {
      final a = _column('a', 100);
      final b = _column('b', 60);
      final c = _column('c', 190);
      final d = _column('d', 100);
      // b gives 10 (to its min), a gives 30; c grows 10 (to max), d 30.
      expect(_cascade([b, a], [c, d], -40), [70, 50, 200, 130]);
    });

    test('stops where either side runs out of room', () {
      expect(_cascade([_column('a', 100)], [_column('b', 60)], 50), [110, 50]);
    });

    test('with nothing after, only the before chain changes', () {
      expect(_cascade([_column('b', 100), _column('a', 190)], const [], 150), [
        200,
        200,
      ]);
    });
  });

  group('the chain', () {
    Future<({List<MzColumn> before, List<MzColumn> after}) Function(Object id)>
    chainOf(WidgetTester tester, List<MzColumnNode> columns) async {
      await pumpTable(
        tester,
        MzTable.builder(
          rowCount: 3,
          columns: columns,
          columnResizing: MzColumnResizing(onResize: (_) {}),
        ),
        size: const Size(800, 300),
      );
      final plan = planOf(tester);
      final solution = solutionOf(tester);
      final shown = plan.displayLeavesAt(800);
      ({List<MzColumn> before, List<MzColumn> after}) chain(Object id) =>
          mzResizeChainOf(plan, solution, shown, id, (_) => true);
      return chain;
    }

    List<Object> ids(List<MzColumn> columns) => [for (final c in columns) c.id];

    testWidgets('keeps to the column group and pinned side', (tester) async {
      final chain = await chainOf(tester, [
        _column('p', 100, pin: MzColumnPin.leading),
        MzColumnGroup(id: 'scope', children: [_column('a', 100)]),
        MzColumnGroup(
          id: 'fields',
          children: [_column('b', 100), _column('c', 100), _column('d', 100)],
        ),
        _column('e', 100),
      ]);
      expect(ids(chain('c').before), ['c', 'b']);
      expect(ids(chain('c').after), ['d']);
      expect(chain('d').after, isEmpty);
      expect(ids(chain('a').before), ['a']);
      expect(chain('p').after, isEmpty);
    });

    testWidgets('skips minimized columns', (tester) async {
      final chain = await chainOf(tester, [
        _column('a', 100),
        _column('b', 100, minimized: true),
        _column('c', 100),
      ]);
      expect(ids(chain('a').after), ['c']);
      expect(chain('b').before, isEmpty);
    });
  });

  testWidgets('cascade resizes siblings from the header', (tester) async {
    var columns = <MzColumnNode>[
      _column('a', 100),
      _column('b', 190),
      _column('c', 100),
    ];
    double widthOf(String id) =>
        ((columns.firstWhere((c) => (c as MzColumn).id == id) as MzColumn).width
                as MzResizableColumnWidth)
            .initial;
    await pumpTable(
      tester,
      StatefulBuilder(
        builder: (context, setState) => MzTable.builder(
          rowCount: 3,
          columns: columns,
          columnResizing: MzColumnResizing(
            behavior: MzResizeBehavior.cascade,
            onResize: (event) {
              if (event is MzColumnResizeEnd) {
                setState(() => columns = event.applyTo(columns));
              }
            },
          ),
        ),
      ),
      size: const Size(800, 300),
    );
    // b's trailing edge is at x 290.
    final g = await tester.startGesture(
      const Offset(288, 15),
      kind: PointerDeviceKind.mouse,
    );
    await g.moveBy(const Offset(20, 0));
    await tester.pump();
    await g.moveBy(const Offset(20, 0));
    await tester.pump();
    await g.up();
    await tester.pump(kDoubleTapTimeout);
    expect([widthOf('a'), widthOf('b'), widthOf('c')], [130, 200, 60]);
  });
}

// ---- columns/mz_column_resizing_test.dart ----
// The chained resize (MzResizeBehavior.chain, columns/mz_column_resizing
// .dart MzResizeChain): every resizable column of the pinned side takes
// part, groups aside; a column at its maximum pulls the ones before it;
// shrinking goes down to a strip, then the one before; a strip keeps its
// edge and opens again from it; the columns after an edge give way down
// to strips; a column left between its strip and its minimum settles at
// the nearer one as the drag ends. The strips are reported as
// MzColumnMinimizeChange events beside the MzColumnResizeEnd (ruling).
// Ported from test/legacy/columns/mz_column_resize_handle_chain_test.dart.
// The End reports where the columns settle as the drag ends; the preview
// animates there over 160 ms, as legacy's settle ticker did. The drag
// moves the columns step by step, as legacy's: the numbers of the
// back-and-forth cases are legacy's, read from the legacy table with the
// same gestures.

MzColumn _column_2(
  String id,
  double width,
  double min,
  double max, {
  bool minimizable = true,
}) => MzColumn(
  id: id,
  title: id,
  width: MzColumnWidth.resizable(width, minExtent: min, maxExtent: max),
  pin: MzColumnPin.leading,
  text: (i) => '$id$i',
  actions: minimizable
      ? {...MzColumnAction.defaults, MzColumnAction.minimize}
      : MzColumnAction.defaults.difference({MzColumnAction.minimize}),
);

/// The app: it keeps the columns and applies each End and each minimize
/// change.
class _App2 {
  _App2({this.pinning});

  final MzTablePinning? pinning;

  List<MzColumnNode> columns = [
    MzColumnGroup(
      id: 'first',
      label: 'First',
      children: [_column_2('a', 150, 100, 300, minimizable: false)],
    ),
    MzColumnGroup(
      id: 'second',
      label: 'Second',
      children: [
        for (final id in ['b', 'c', 'd']) _column_2(id, 100, 60, 200),
      ],
    ),
    MzColumn(
      id: 'body',
      title: 'body',
      width: const MzColumnWidth.fixed(2000),
      text: (i) => 'body$i',
    ),
  ];
  final ends = <MzColumnResizeEnd>[];
  final changes = <MzColumnHidingChange>[];

  Widget build() => StatefulBuilder(
    builder: (context, setState) => MzTable.builder(
      rowCount: 3,
      columns: columns,
      pinning: pinning,
      columnResizing: MzColumnResizing(
        behavior: MzResizeBehavior.chain,
        onResize: (event) {
          if (event is! MzColumnResizeEnd) return;
          ends.add(event);
          setState(() => columns = event.applyTo(columns));
        },
      ),
      columnHiding: MzColumnHiding(
        onChanged: (change) {
          changes.add(change);
          setState(() => columns = change.applyTo(columns));
        },
      ),
    ),
  );

  MzColumn leaf(String id) => mzLeavesOf(columns).firstWhere((c) => c.id == id);

  bool minimized(String id) => leaf(id).minimized;
}

Future<_App2> _pump(WidgetTester tester) async {
  final app = _App2();
  await pumpTable(tester, app.build(), size: const Size(1200, 300));
  return app;
}

Map<Object, double> _widths(WidgetTester tester) =>
    solutionOf(tester).widthById;

List<double> _all(WidgetTester tester) => [
  for (final id in ['a', 'b', 'c', 'd']) _widths(tester)[id]!,
];

/// Drags the trailing edge of [id] by [dx] in two steps (the first past
/// the touch slop).
Future<void> _drag(WidgetTester tester, String id, double dx) async {
  final s = solutionOf(tester);
  var edge = 0.0;
  for (final other in s.leadingIds) {
    edge += s.widthById[other]!;
    if (other == id) break;
  }
  final g = await tester.startGesture(
    Offset(edge - 3, 15),
    kind: PointerDeviceKind.mouse,
  );
  await g.moveBy(Offset(dx.sign * 20, 0));
  await tester.pump();
  await g.moveBy(Offset(dx - dx.sign * 20, 0));
  await tester.pump();
  await g.up();
  await tester.pump(kDoubleTapTimeout);
}

void _run2() {
  testWidgets('a column at its maximum pulls the ones before it, across '
      'groups', (tester) async {
    await _pump(tester);
    await _drag(tester, 'd', 300);
    // d to 200, c to 200, b +100: 300 in all.
    expect(_all(tester), [150, 200, 200, 200]);
    await _drag(tester, 'd', 100);
    // Every field is at its maximum, so a (another group) grows.
    expect(_all(tester), [250, 200, 200, 200]);
  });

  testWidgets('shrinking goes down to a strip, then the one before', (
    tester,
  ) async {
    final app = await _pump(tester);
    // d: 100 -> 60 -> strip (44) after 56 pixels.
    await _drag(tester, 'd', -56);
    expect(app.minimized('d'), isTrue);
    expect(
      app.changes.single,
      const MzColumnMinimizeChange(['d'], minimized: true),
    );
    expect(_all(tester).take(3), [150, 100, 100]);
    // The strip keeps its edge: dragging on shrinks c and b, then a to
    // its minimum.
    await _drag(tester, 'd', -300);
    expect(
      [
        for (final id in ['b', 'c', 'd']) app.minimized(id),
      ],
      [true, true, true],
    );
    expect(_widths(tester)['a'], 100);
  });

  testWidgets('a column between its strip and its minimum settles at the '
      'nearer one as the drag ends', (tester) async {
    final app = await _pump(tester);
    // d: 100 -> 55 shows as a strip that wide while the pointer holds it.
    final g = await tester.startGesture(
      const Offset(150 + 100 + 100 + 100 - 3, 15),
      kind: PointerDeviceKind.mouse,
    );
    await g.moveBy(const Offset(-20, 0));
    await tester.pump();
    await g.moveBy(const Offset(-25, 0));
    await tester.pump();
    expect(_widths(tester)['d'], 55);
    expect(planOf(tester).isMinimized('d'), isTrue);
    await g.up();
    // Nearer its minimum: it settles there, open; the End says so at
    // once, and the preview animates there on the table's ticker.
    expect(app.ends.last.widths, {'d': 60});
    expect(app.changes, isEmpty);
    expect(app.minimized('d'), isFalse);
    await tester.pump(kDoubleTapTimeout);
    expect(_widths(tester)['d'], 55);
    await tester.pumpAndSettle();
    expect(_widths(tester)['d'], 60);
    expect(planOf(tester).isMinimized('d'), isFalse);
  });

  testWidgets('the settle runs on the table ticker', (tester) async {
    final app = _App2();
    final tickers = ValueNotifier<bool>(true);
    addTearDown(tickers.dispose);
    await pumpTable(
      tester,
      ValueListenableBuilder<bool>(
        valueListenable: tickers,
        builder: (context, enabled, _) =>
            TickerMode(enabled: enabled, child: app.build()),
      ),
      size: const Size(1200, 300),
    );
    tickers.value = false;
    await tester.pump();
    // d: 100 -> 55, between its strip (44) and its minimum (60), nearer
    // the minimum: it settles there, animated, but not while the table's
    // tickers are muted.
    await _drag(tester, 'd', -45);
    await tester.pump(const Duration(seconds: 1));
    expect(_widths(tester)['d'], 55);
    tickers.value = true;
    await tester.pumpAndSettle();
    expect(_widths(tester)['d'], 60);
    expect(planOf(tester).isMinimized('d'), isFalse);
    expect(app.minimized('d'), isFalse);
  });

  testWidgets("a strip the pin budget made stays the budget's: never "
      'reported as minimized by the app', (tester) async {
    final app = _App2(
      pinning: const MzTablePinning(
        budget: MzPinBudget(
          maxLeading: MzPinExtent.pixels(420),
          minimizeFirst: true,
        ),
      ),
    );
    await pumpTable(tester, app.build(), size: const Size(1200, 300));
    final budget = solutionOf(tester).budgetMinimizedIds;
    expect(budget, hasLength(1));
    // a's edge in: the columns after it open up, the budget's strip
    // stays a strip, and nobody is told it is minimized.
    await _drag(tester, 'a', -20);
    expect(app.ends.single.widths['a'], 130);
    expect(app.changes, isEmpty);
    for (final id in budget) {
      expect(app.minimized(id as String), isFalse);
    }
    await tester.pumpAndSettle();
    expect(solutionOf(tester).budgetMinimizedIds, budget);
  });

  testWidgets('a strip opens again from its own edge', (tester) async {
    final app = await _pump(tester);
    await _drag(tester, 'd', -56);
    expect(app.minimized('d'), isTrue);
    // A short pull leaves it a strip.
    final g = await tester.startGesture(
      const Offset(150 + 100 + 100 + 44 - 3, 15),
      kind: PointerDeviceKind.mouse,
    );
    await g.moveBy(const Offset(20, 0));
    await tester.pump();
    await g.moveBy(const Offset(-14, 0));
    await tester.pump();
    await g.up();
    await tester.pump(kDoubleTapTimeout);
    expect(app.minimized('d'), isTrue);
    // A longer one opens it at its minimum, then it grows.
    await _drag(tester, 'd', 70);
    expect(app.minimized('d'), isFalse);
    expect(
      app.changes.last,
      const MzColumnMinimizeChange(['d'], minimized: false),
    );
    expect(_widths(tester)['d'], greaterThan(60));
  });

  testWidgets('the columns after an edge give way down to strips', (
    tester,
  ) async {
    final app = await _pump(tester);
    // a's edge moves right: b, c, d shrink nearest first, to strips.
    await _drag(tester, 'a', 120);
    expect(_widths(tester)['a'], 270);
    expect(app.minimized('b'), isTrue);
    expect(app.minimized('c'), isTrue);
    expect(app.minimized('d'), isFalse);
    // The other way, the nearest column opens and grows first.
    await _drag(tester, 'a', -120);
    expect(_widths(tester)['a'], 150);
    expect(app.minimized('b'), isFalse);
    expect(_widths(tester)['b'], greaterThan(100));
    expect(app.minimized('c'), isTrue);
  });

  group("step by step, as legacy's", () {
    /// The widths and strips the table shows now, as the legacy probe
    /// printed them.
    String shown(WidgetTester tester) => [
      for (final id in ['a', 'b', 'c', 'd']) _shownOf(tester, id),
    ].join(' ');

    /// Drags [id]'s edge by each of [moves] in turn, a frame each, and
    /// what the table shows after each; then the drop, and the settle
    /// 80 and 180 ms on.
    Future<List<String>> steps(
      WidgetTester tester,
      String id,
      List<double> moves,
    ) async {
      final s = solutionOf(tester);
      var edge = 0.0;
      for (final other in s.leadingIds) {
        edge += s.widthById[other]!;
        if (other == id) break;
      }
      final g = await tester.startGesture(
        Offset(edge - 3, 15),
        kind: PointerDeviceKind.mouse,
      );
      final seen = <String>[];
      for (final dx in moves) {
        await g.moveBy(Offset(dx, 0));
        await tester.pump();
        seen.add(shown(tester));
      }
      await g.up();
      await tester.pump();
      seen.add(shown(tester));
      await tester.pump(const Duration(milliseconds: 80));
      seen.add(shown(tester));
      await tester.pump(const Duration(milliseconds: 100));
      seen.add(shown(tester));
      await tester.pump(kDoubleTapTimeout);
      return seen;
    }

    testWidgets('a pull back after a pull shrinks the columns the pull '
        'grew, nearest first', (tester) async {
      final app = await _pump(tester);
      expect(await steps(tester, 'd', [20, 280, -300]), [
        'a=150.0 b=100.0 c=100.0 d=120.0',
        'a=150.0 b=200.0 c=200.0 d=200.0',
        'a=150.0 b=200.0 c=56.0m d=44.0m',
        // The End is reported at the drop; the preview settles there.
        'a=150.0 b=200.0 c=56.0m d=44.0m',
        'a=150.0 b=200.0 c=59.5m d=44.0m',
        'a=150.0 b=200.0 c=60.0 d=44.0m',
      ]);
      expect(app.ends.single.widths, {'b': 200.0, 'c': 60.0});
      expect(
        app.changes.single,
        const MzColumnMinimizeChange(['d'], minimized: true),
      );
      expect(shown(tester), 'a=150.0 b=200.0 c=60.0 d=44.0m');
    });

    testWidgets('a part-open strip follows the pointer both ways and '
        'settles at its strip', (tester) async {
      final app = await _pump(tester);
      expect(await steps(tester, 'd', [-20, -30, 10, -10]), [
        'a=150.0 b=100.0 c=100.0 d=80.0',
        'a=150.0 b=100.0 c=100.0 d=50.0m',
        'a=150.0 b=100.0 c=100.0 d=60.0',
        'a=150.0 b=100.0 c=100.0 d=50.0m',
        'a=150.0 b=100.0 c=100.0 d=50.0m',
        'a=150.0 b=100.0 c=100.0 d=44.7m',
        'a=150.0 b=100.0 c=100.0 d=44.0m',
      ]);
      expect(app.ends.single.widths, isEmpty);
      expect(
        app.changes.single,
        const MzColumnMinimizeChange(['d'], minimized: true),
      );
    });

    testWidgets('a pull back after a push opens the nearest strip first', (
      tester,
    ) async {
      final app = await _pump(tester);
      expect(await steps(tester, 'a', [20, 100, -60]), [
        'a=170.0 b=80.0 c=100.0 d=100.0',
        'a=270.0 b=44.0m c=44.0m d=92.0',
        'a=210.0 b=104.0 c=44.0m d=92.0',
        'a=210.0 b=104.0 c=44.0m d=92.0',
        'a=210.0 b=104.0 c=44.0m d=92.0',
        'a=210.0 b=104.0 c=44.0m d=92.0',
      ]);
      expect(app.ends.single.widths, {'a': 210.0, 'b': 104.0, 'd': 92.0});
      expect(
        app.changes.single,
        const MzColumnMinimizeChange(['c'], minimized: true),
      );
    });

    testWidgets('a resize that starts during a settle starts from what it '
        'shows', (tester) async {
      await _pump(tester);
      final g = await tester.startGesture(
        const Offset(150 + 100 + 100 + 100 - 3, 15),
        kind: PointerDeviceKind.mouse,
      );
      await g.moveBy(const Offset(-20, 0));
      await tester.pump();
      await g.moveBy(const Offset(-30, 0));
      await tester.pump();
      await g.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      expect(shown(tester), 'a=150.0 b=100.0 c=100.0 d=44.7m');
      // c's edge, at 350, in the leaf header (below merged band 'Second'): the
      // settle stops where it is as the drag moves (legacy's resizeChained
      // stopped it), and the drag goes on from there.
      final h = await tester.startGesture(
        const Offset(150 + 100 + 100 - 3, 45),
        kind: PointerDeviceKind.mouse,
      );
      await h.moveBy(const Offset(-20, 0));
      await tester.pump();
      expect(_widths(tester)['c'], 80);
      expect(_widths(tester)['d'], closeTo(64.75, 0.01));
      await tester.pump(const Duration(milliseconds: 200));
      expect(_widths(tester)['d'], closeTo(64.75, 0.01));
      await h.up();
      await tester.pump(kDoubleTapTimeout);
    });
  });
}

/// [id]'s width, with an `m` when it is a strip, as the legacy probe
/// printed it.
String _shownOf(WidgetTester tester, String id) {
  final strip = planOf(tester).isMinimized(id) ? 'm' : '';
  return '$id=${_widths(tester)[id]!.toStringAsFixed(1)}$strip';
}

// ---- columns/mz_column_resizing_test.dart ----
// The cost of a column resize frame (blueprint §7 stage 6, O9): with three
// fit columns at 100k rows, a pointer move of a handle drag builds no row,
// reads no row of the delegate, measures no fit column again and lays out
// only the rows on screen (one width solve, O(visible) re-layouts), as
// the legacy test/legacy/columns/mz_column_resizing_test.dart bounds
// a resize frame by the rows on screen.

/// Three fit columns, a resizable one, then the big table's columns.
List<MzColumnNode> resizeColumns() => [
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
  MzColumn(
    id: 'r',
    title: 'R',
    width: const MzColumnWidth.resizable(120, maxExtent: 2000),
    text: (r) {
      Calls.text++;
      return bigRows[r].at(3);
    },
  ),
  ...bigTableColumns(),
];

void _run3() {
  // The matrix's "column resize step (app rebuilds)" (the columns budgets
  // of support/action_cost_budgets.dart): the app also builds its table
  // again at each step, with equal settings.
  for (final (sliver, rebuilds) in [
    (false, false),
    (true, false),
    (false, true),
    (true, true),
  ]) {
    testWidgets('a resize frame builds no row and lays out the visible ones '
        '(${sliver ? 'sliver' : 'box'}'
        '${rebuilds ? ', the app rebuilds' : ''})', (tester) async {
      final calls = DelegateCalls();
      final columns = resizeColumns();
      final events = <MzColumnResizeEvent>[];
      late StateSetter rebuild;
      await pumpBigTable(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            // A new settings object each build, equal to the last one.
            final resizing = MzColumnResizing(onResize: events.add);
            return sliver
                ? CustomScrollView(
                    slivers: [
                      MzSliverTable(
                        delegate: CountingDelegate(bigRows, calls),
                        columns: columns,
                        columnResizing: resizing,
                      ),
                    ],
                  )
                : MzTable(
                    delegate: CountingDelegate(bigRows, calls),
                    columns: columns,
                    columnResizing: resizing,
                  );
          },
        ),
      );
      final edge = solutionOf(tester).shownSpanOf('r')!.$2;
      final g = await tester.startGesture(
        Offset(edge - 2, 10),
        kind: PointerDeviceKind.mouse,
      );
      await g.moveBy(const Offset(10, 0));
      await tester.pump();
      calls.reset();
      final probes = <Probe>[];
      for (var i = 0; i < 8; i++) {
        probes.add(
          await measureFrame(tester, () async {
            await g.moveBy(const Offset(10, 0));
            if (rebuilds) rebuild(() {});
          }, rows: tableRows),
        );
      }
      expect(events.whereType<MzColumnResizeUpdate>(), hasLength(9));
      final mounted = mountedDataRows().length;
      await g.up();
      await tester.pump(kDoubleTapTimeout);
      await unmount(tester);
      for (final p in probes) {
        expect(p.rowBuilds, 0, reason: '$p');
        expect(p.rowLayouts, greaterThan(0), reason: '$p');
        expect(p.rowLayouts, lessThanOrEqualTo(visibleRows + 16), reason: '$p');
        // The resize reads the cells of the rows it lays out; the app's
        // build has each row on screen read its cells once more (contract
        // A5, ruling A9-6: A1's bound, added by ix1).
        expect(
          p.text,
          lessThanOrEqualTo((visibleRows + 16) * 16 * (rebuilds ? 2 : 1)),
        );
      }
      if (rebuilds) {
        // The app's build (a new delegate, no dataVersion) updates the
        // rows on screen, each reading its kind and key once, and the
        // whole-list pass finds each again by its key (A1's bound, O(rows
        // on screen) a frame; rewritten by ix1 under ruling A9-6). It
        // builds no row (_noRowBuilds).
        expect(
          calls.total - calls.rowKindAt - calls.rowKey - calls.indexOfRowKey,
          0,
          reason: '$calls',
        );
        // A fit column measures its sample again in that pass (its own
        // MzFitColumnWidth.sampleSize first data rows).
        final samples = [
          for (final c in columns.whereType<MzColumn>())
            if (c.width case final MzFitColumnWidth fit) fit.sampleSize,
        ].fold(0, (a, b) => a + b);
        expect(
          calls.rowKindAt,
          lessThanOrEqualTo(8 * (mounted + samples)),
          reason: '$calls',
        );
        expect(calls.rowKey, lessThanOrEqualTo(8 * mounted));
        expect(calls.indexOfRowKey, lessThanOrEqualTo(8 * mounted));
      } else {
        expect(calls.total, 0, reason: '$calls');
      }
    });
  }

  // Audit 7 P7-4: a fit by the user (a double tap on a handle, the column
  // menu's auto-fit) measures the rows on screen plus the rows the app
  // names (MzTableDelegate.fitRows), never every row (before: 100,000 text
  // reads and paragraph layouts for one double tap, a 3.6 s frame on the
  // VM; "Auto-fit all" did that once per column). Budget O(visible): each
  // fitted column reads its rows on screen once (29 for one column, 116
  // for the four resizable ones, measured).
  Future<int> fit(WidgetTester tester, {required bool all}) async {
    final events = <MzColumnResizeEvent>[];
    await pumpBigTable(
      tester,
      MzTable(
        delegate: CountingDelegate(bigRows, DelegateCalls()),
        columns: resizeColumns(),
        columnMenu: const MzColumnMenu(),
        columnResizing: MzColumnResizing(onResize: events.add),
      ),
    );
    final edge = solutionOf(tester).shownSpanOf('r')!.$2;
    if (all) {
      await tester.tapAt(Offset(edge - 40, 10), buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      Calls.text = 0;
      await tester.tap(find.text('Auto-fit all columns'));
      await tester.pump();
    } else {
      Calls.text = 0;
      await tester.tapAt(Offset(edge - 2, 10), kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(Offset(edge - 2, 10), kind: PointerDeviceKind.mouse);
      await tester.pump();
    }
    final reads = Calls.text;
    expect(events.whereType<MzColumnResizeEnd>().map((e) => e.reason), [
      MzColumnResizeReason.fit,
    ]);
    await tester.pumpAndSettle();
    await unmount(tester);
    return reads;
  }

  testWidgets('a fit by double tap reads the rows on screen at 100k rows', (
    tester,
  ) async {
    final reads = await fit(tester, all: false);
    expect(reads, greaterThan(0));
    expect(reads, lessThanOrEqualTo(visibleRows + 16), reason: '$reads');
  });

  testWidgets('"Auto-fit all columns" reads the rows on screen once per '
      'column at 100k rows', (tester) async {
    final reads = await fit(tester, all: true);
    final columns = resizeColumns().length;
    expect(reads, greaterThan(0));
    expect(
      reads,
      lessThanOrEqualTo((visibleRows + 16) * columns),
      reason: '$reads',
    );
  });
}

// ---- columns/mz_column_resizing_test.dart ----
// A resize edge stays with the pointer (columns/mz_column_resizing.dart),
// ported from
// test/legacy/columns/mz_column_resize_handle_drag_test.dart: once
// a column stops at its minimum or maximum, the pointer comes back to the
// edge before the edge moves again, for every behaviour (cascade and
// chain wait until every column before the edge stops); push and pull
// moves only the column beside the edge on screen, in its pinned region.
// (Legacy's MzResizableCell, a cell that resized itself, is gone: a row
// outside a table has no resize, FL-35.)

/// a, b and c, 100 wide (min 50; b max 160), and the app that keeps
/// their widths.
class _App4 {
  _App4(this.behavior, {this.pin});

  final MzResizeBehavior behavior;
  final MzColumnPin? pin;
  late List<MzColumnNode> columns = [
    for (final (id, max) in [
      ('a', double.infinity),
      ('b', pin == null ? 160.0 : double.infinity),
      ('c', double.infinity),
    ])
      MzColumn(
        id: id,
        title: 'h$id',
        width: MzColumnWidth.resizable(100, minExtent: 50, maxExtent: max),
        pin: id == 'c' ? pin ?? MzColumnPin.none : MzColumnPin.none,
        text: (i) => '$id$i',
      ),
  ];

  Widget build() => StatefulBuilder(
    builder: (context, setState) => MzTable.builder(
      rowCount: 2,
      columns: columns,
      itemExtent: 40,
      columnResizing: MzColumnResizing(
        behavior: behavior,
        onResize: (event) {
          if (event is MzColumnResizeEnd) {
            setState(() => columns = event.applyTo(columns));
          }
        },
      ),
    ),
  );

  double widthOf(Object id) =>
      (mzLeavesOf(columns).firstWhere((c) => c.id == id).width
              as MzResizableColumnWidth)
          .initial;
}

double _shown(WidgetTester tester, String id) =>
    solutionOf(tester).widthById[id]!;

/// Drags from [from] by each of [steps] in turn, reading [read] after
/// each step.
Future<List<T>> _drag_4<T>(
  WidgetTester tester,
  Offset from,
  List<double> steps,
  T Function() read,
) async {
  final gesture = await tester.startGesture(
    from,
    kind: PointerDeviceKind.mouse,
  );
  final seen = <T>[];
  for (final dx in steps) {
    await gesture.moveBy(Offset(dx, 0));
    await tester.pump();
    seen.add(read());
  }
  await gesture.up();
  await tester.pump(kDoubleTapTimeout);
  return seen;
}

void _run4() {
  _goneMidGesture();

  for (final behavior in [
    MzResizeBehavior.normal,
    MzResizeBehavior.pushAndPull,
  ]) {
    testWidgets('${behavior.name}: the edge waits for the pointer past the '
        'minimum', (tester) async {
      final app = _App4(behavior);
      await pumpTable(tester, app.build(), size: const Size(500, 300));
      // b's edge at 200; b stops at 50 (edge 150) while the pointer goes
      // on to 100, comes back to 130, then to 170.
      final widths = await _drag_4(tester, const Offset(197, 15), [
        -100,
        30,
        40,
      ], () => _shown(tester, 'b'));
      expect(widths, [50, 50, 70]);
      expect(app.widthOf('b'), 70, reason: 'the End the app applied');
    });
  }

  testWidgets('normal: the edge waits for the pointer past the maximum', (
    tester,
  ) async {
    final app = _App4(MzResizeBehavior.normal);
    await pumpTable(tester, app.build(), size: const Size(500, 300));
    // b stops at 160 (edge 260) while the pointer goes on to 300.
    final widths = await _drag_4(tester, const Offset(197, 15), [
      100,
      -30,
      -30,
    ], () => _shown(tester, 'b'));
    expect(widths, [160, 160, 140]);
    expect(app.widthOf('b'), 140, reason: 'the End the app applied');
  });

  for (final behavior in [MzResizeBehavior.cascade, MzResizeBehavior.chain]) {
    testWidgets('${behavior.name}: the edge waits once every column before '
        'it stops', (tester) async {
      final app = _App4(behavior);
      await pumpTable(tester, app.build(), size: const Size(500, 300));
      // b, then a, give up 50 each (edge 100) while the pointer goes on to
      // 40; back to 70 nothing moves, at 110 b takes 10.
      final widths = await _drag_4(tester, const Offset(197, 15), [
        -160,
        30,
        40,
      ], () => (_shown(tester, 'a'), _shown(tester, 'b')));
      expect(widths, [(50.0, 50.0), (50.0, 50.0), (50.0, 60.0)]);
      expect((app.widthOf('a'), app.widthOf('b')), (50.0, 60.0));
    });
  }

  testWidgets('push and pull moves only the column beside the edge on '
      'screen, in its pinned region', (tester) async {
    // c shows first, pinned; a and b scroll.
    final app = _App4(MzResizeBehavior.pushAndPull, pin: MzColumnPin.leading);
    await pumpTable(tester, app.build(), size: const Size(500, 300));
    expect(solutionOf(tester).leadingIds, ['c']);
    // b's trailing edge, the last on screen, at x 300.
    final widths = await _drag_4(tester, const Offset(297, 15), [
      20,
      20,
    ], () => _shown(tester, 'b'));
    expect(widths, [120, 140]);
    expect(app.widthOf('b'), greaterThan(100), reason: 'b was dragged wider');
    expect(app.widthOf('a'), 100, reason: 'a is before the edge');
    expect(app.widthOf('c'), 100, reason: 'c is in another region');
  });
}

// Ported from the "handles disposed mid-gesture" group of
// test/legacy/columns/mz_column_values_handles_test.dart: a resize whose
// column or whose table goes mid-drag is reported as cancelled, as a
// Draggable tells onDraggableCanceled of an unmounted one: once the frame
// is over, not while the tree is locked.
void _goneMidGesture() {
  for (final how in ['its column', 'the table']) {
    testWidgets('a resize whose column goes mid-drag ($how)', (tester) async {
      final events = <MzColumnResizeEvent>[];
      var shown = true;
      var columns = _App4(MzResizeBehavior.normal).columns;
      late StateSetter set;
      await pumpTable(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            set = setState;
            return shown
                ? MzTable.builder(
                    rowCount: 2,
                    columns: columns,
                    itemExtent: 40,
                    columnResizing: MzColumnResizing(onResize: events.add),
                  )
                : const SizedBox();
          },
        ),
        size: const Size(500, 300),
      );
      final g = await tester.startGesture(
        const Offset(97, 15),
        kind: PointerDeviceKind.mouse,
      );
      await g.moveBy(const Offset(30, 0));
      await tester.pump();
      expect(events.last, isA<MzColumnResizeUpdate>());
      set(() {
        if (how == 'the table') {
          shown = false;
        } else {
          columns = columns.sublist(1);
        }
      });
      await tester.pump();
      await g.up();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final end = events.whereType<MzColumnResizeEnd>().single;
      expect(end.cancelled, isTrue);
      expect(end.widths, isEmpty);
    });
  }
}

// ---- columns/mz_column_resizing_test.dart ----
// One column resize drag step at 100,000 rows, on resizable columns (audit
// 7 P7-5: the matrix's resize step drove fixed columns, which no drag
// resizes, so it saw no event and passed). Kept delegate or builder form,
// the app rebuilding on each update or not: the step must resize (the
// width changes, an update is reported) and cost O(visible), building no
// row (contract speed rule 1: one shared solve, the rows on screen lay out
// again). Ported from the audit 7 repro perf/resize_step_cost_test.dart.

class _Rows extends MzTableDelegate {
  @override
  int get rowCount => rowCountBig;
}

final _columns = <MzColumnNode>[
  for (var c = 0; c < columnCountBig; c++)
    MzColumn(
      id: 'c$c',
      title: 'C$c',
      width: const MzColumnWidth.resizable(120),
      text: (r) {
        Calls.text++;
        return bigRows[r].at(c);
      },
    ),
];

void _run5() {
  for (final rebuild in [false, true]) {
    for (final builder in [false, true]) {
      testWidgets('a resize step resizes and costs O(visible) '
          '(app rebuilds $rebuild, builder form $builder)', (tester) async {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async => null,
        );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          ),
        );
        final rows = _Rows();
        final updates = <MzColumnResizeUpdate>[];
        final key = GlobalKey<HostState>();
        final resizing = MzColumnResizing(
          onResize: (event) {
            if (event is MzColumnResizeUpdate) updates.add(event);
            if (rebuild) key.currentState!.update();
          },
        );
        await pumpApp(
          tester,
          Host(
            key: key,
            builder: (context, host) => builder
                ? MzTable.builder(
                    rowCount: rowCountBig,
                    columns: _columns,
                    itemExtent: rowH,
                    columnResizing: resizing,
                  )
                : MzTable(
                    delegate: rows,
                    columns: _columns,
                    itemExtent: rowH,
                    columnResizing: resizing,
                  ),
          ),
          size: viewSize,
        );
        await tester.pump();
        final before = solutionOf(tester).widthById['c1']!;
        final g = await tester.startGesture(
          const Offset(239, 15),
          kind: PointerDeviceKind.mouse,
        );
        await g.moveBy(const Offset(20, 0));
        await tester.pump();
        await g.moveBy(const Offset(4, 0));
        await tester.pump();
        updates.clear();
        // An app that builds the table again on each step: the rows held
        // read each painted cell once more (contract A1).
        final reread = rebuild ? mountedPaintedCells() : 0;
        Calls.reset();
        final p = await measureFrame(
          tester,
          () => g.moveBy(const Offset(4, 0)),
          rows: tableRows,
        );
        final after = solutionOf(tester).widthById['c1']!;
        await g.up();
        await tester.pump();
        await unmount(tester);
        // It resized: an update, and the preview's wider column.
        expect(updates, isNotEmpty);
        expect(after, greaterThan(before));
        final limit = const ActionBudget(rowBuilds: 0).limit(visibleRows);
        expect(p.rowBuilds, 0, reason: '$p');
        expect(p.rowLayouts, inInclusiveRange(1, visibleRows + 16));
        expect(p.rowPaints, lessThanOrEqualTo(visibleRows + 16), reason: '$p');
        expect(
          Calls.text,
          lessThanOrEqualTo(limit.reads + reread),
          reason: '$p',
        );
        expect(p.layouts, lessThanOrEqualTo(limit.layouts), reason: '$p');
        expect(p.paints, lessThanOrEqualTo(limit.paints), reason: '$p');
      });
    }
  }
}

// ---- columns/mz_column_resizing_test.dart ----
// MzColumnResizeThemeData (columns/mz_column_resize_theme.dart), the look
// of the resize handles: its defaults, copyWith and equality, and the
// vicinity and behavior it gives MzColumnResizing. Ported from
// test/legacy/columns/mz_column_resize_theme_test.dart.

const _line = BorderSide(color: Color(0xff0000ff), width: 2);

void _run6() {
  group('MzColumnResizeThemeData', () {
    test('defaults, copyWith and equality cover every field', () {
      const theme = MzColumnResizeThemeData();
      expect(theme.handleWidth, 12);
      expect(theme.touchHandleWidth, 24);
      expect(theme.hoverIndicator, isNull);
      expect(theme.indicator, isNull);
      expect(() => MzColumnResizeThemeData(handleWidth: -1), throwsA(anything));
      expect(theme.copyWith(), theme);
      expect(theme.copyWith().hashCode, theme.hashCode);
      for (final other in [
        theme.copyWith(handleWidth: 8),
        theme.copyWith(touchHandleWidth: 30),
        theme.copyWith(hoverIndicator: _line),
        theme.copyWith(indicator: _line),
      ]) {
        expect(other, isNot(theme));
      }
    });

    test('MzColumnResizing compares its vicinity', () {
      void none(MzColumnResizeEvent _) {}
      expect(
        MzColumnResizing(onResize: none).resolvedVicinity,
        MzResizeVicinity.column,
      );
      expect(
        MzColumnResizing(onResize: none, vicinity: MzResizeVicinity.header),
        isNot(MzColumnResizing(onResize: none)),
      );
      expect(
        const MzColumnResizeThemeData(vicinity: MzResizeVicinity.header),
        isNot(const MzColumnResizeThemeData()),
      );
      expect(
        const MzColumnResizeThemeData(behavior: MzResizeBehavior.chain),
        isNot(const MzColumnResizeThemeData()),
      );
      expect(
        const MzColumnResizeThemeData().copyWith(
          behavior: MzResizeBehavior.chain,
          vicinity: MzResizeVicinity.header,
        ),
        const MzColumnResizeThemeData(
          behavior: MzResizeBehavior.chain,
          vicinity: MzResizeVicinity.header,
        ),
      );
      expect(
        () => MzColumnResizing(onResize: none, keyboardStep: double.infinity),
        throwsAssertionError,
      );
      expect(
        () => MzColumnResizeThemeData(handleWidth: double.infinity),
        throwsAssertionError,
      );
      expect(
        () => MzColumnResizeThemeData(touchHandleWidth: double.infinity),
        throwsAssertionError,
      );
      final r = MzColumnResizing(
        onResize: none,
        behavior: MzResizeBehavior.chain,
        vicinity: MzResizeVicinity.header,
        keyboardStep: 20,
      );
      expect(r.hashCode, r.hashCode);
      expect(r.toString(), contains('behavior: chain'));
      expect(
        const MzColumnResizeThemeData(
          behavior: MzResizeBehavior.chain,
          vicinity: MzResizeVicinity.header,
          handleWidth: 10,
          touchHandleWidth: 28,
        ).toString(),
        contains('behavior: chain'),
      );
      expect(
        const MzColumnResizeStart(columnId: 'a', widths: {'a': 100}).toString(),
        contains('MzColumnResizeStart'),
      );
      expect(
        const MzColumnResizeUpdate(
          columnId: 'a',
          widths: {'a': 120},
        ).toString(),
        contains('MzColumnResizeUpdate'),
      );
      expect(
        const MzColumnResizeEnd(
          columnId: 'a',
          reason: MzColumnResizeReason.drag,
          widths: {'a': 120},
        ).toString(),
        contains('MzColumnResizeEnd'),
      );
    });

    testWidgets('synchronous unmount in onResize does not throw', (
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
                      width: const MzColumnWidth.resizable(120),
                      text: (i) => 'a$i',
                    ),
                    MzColumn(
                      id: 'b',
                      title: 'B',
                      width: const MzColumnWidth.resizable(120),
                      text: (i) => 'b$i',
                    ),
                  ],
                  columnResizing: MzColumnResizing(
                    onResize: (e) {
                      if (e is MzColumnResizeEnd) setState(() => show = false);
                    },
                  ),
                )
              : const SizedBox.shrink(),
        ),
      );
      final edge = cellRect(tester, headerRow(), 'a')!.centerRight;
      final g = await tester.startGesture(
        edge - const Offset(2, 0),
        kind: PointerDeviceKind.mouse,
      );
      await g.moveBy(const Offset(30, 0));
      await tester.pump();
      await g.up();
      await tester.pumpAndSettle();
      expect(show, isFalse);
      expect(tester.takeException(), isNull);
    });

    test('MzColumnResizeEnd.applyTo preserves fixed column width and '
        'MzResizeChain handles trailing budget and donor shrinking', () {
      const fixed = [MzColumn(id: 'f', width: MzColumnWidth.fixed(100))];
      final applied = const MzColumnResizeEnd(
        columnId: 'f',
        reason: MzColumnResizeReason.drag,
        widths: {'f': 180},
      ).applyTo(fixed);
      expect(
        (applied.single as MzColumn).width,
        const MzColumnWidth.fixed(180),
      );

      // Trailing pin with maxTrailing budget.
      final trailPlan = MzColumnPlan(
        const [
          MzColumn(id: 'b', width: MzColumnWidth.fixed(200)),
          MzColumn(
            id: 't1',
            pin: MzColumnPin.trailing,
            width: MzColumnWidth.resizable(100, minExtent: 50, maxExtent: 200),
          ),
        ],
        pinning: const MzTablePinning(
          budget: MzPinBudget(maxTrailing: MzPinExtent.pixels(150)),
        ),
      );
      final trailSol = trailPlan.solve(500);
      final trailChain = MzResizeChain.of(
        trailPlan,
        trailSol,
        't1',
        (_) => true,
        strips: false,
      )!;
      expect(trailChain.update(80).widths['t1'], 150);

      // Donor shrinking: free room is 0, l0 is at its floor so j skips l0 and
      // borrows from l1 until l1 hits its strip floor and breaks.
      final donorPlan = MzColumnPlan(
        const [
          MzColumn(
            id: 'l0',
            pin: MzColumnPin.leading,
            width: MzColumnWidth.resizable(60, minExtent: 60, maxExtent: 200),
            actions: {MzColumnAction.resize},
          ),
          MzColumn(
            id: 'l1',
            pin: MzColumnPin.leading,
            width: MzColumnWidth.resizable(100, minExtent: 60, maxExtent: 200),
            actions: {MzColumnAction.resize, MzColumnAction.minimize},
          ),
          MzColumn(
            id: 'l2',
            pin: MzColumnPin.leading,
            width: MzColumnWidth.resizable(100, minExtent: 40, maxExtent: 250),
            actions: {MzColumnAction.resize},
          ),
          MzColumn(id: 'b', width: MzColumnWidth.fixed(300)),
        ],
        pinning: const MzTablePinning(
          budget: MzPinBudget(maxLeading: MzPinExtent.pixels(260)),
        ),
      );
      final donorSol = donorPlan.solve(600);
      final donorChain = MzResizeChain.of(
        donorPlan,
        donorSol,
        'l2',
        (_) => true,
        strips: true,
      )!;
      final preview = donorChain.update(150);
      expect(preview.widths['l2'], greaterThan(100));
      expect(preview.minimized['l1'], isTrue);
      expect(preview.widths['l0'], isNull);
    });

    testWidgets(
      'Escape cancels normal and chained resize; didUpdateWidget cancels on '
      'behavior change and null; chain handles viewport resize mid-drag',
      (tester) async {
        final events = <MzColumnResizeEvent>[];
        MzResizeBehavior? behavior = MzResizeBehavior.normal;
        var enabled = true;
        var tableWidth = 600.0;
        late StateSetter rebuild;
        await pumpTable(
          tester,
          StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              return Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: tableWidth,
                  height: 300,
                  child: MzTable.builder(
                    rowCount: 3,
                    columns: [
                      for (final id in ['a', 'b', 'c'])
                        MzColumn(
                          id: id,
                          title: id.toUpperCase(),
                          width: const MzColumnWidth.resizable(
                            120,
                            minExtent: 40,
                          ),
                          text: (i) => '$id$i',
                        ),
                    ],
                    columnResizing: enabled
                        ? MzColumnResizing(
                            behavior: behavior,
                            onResize: events.add,
                          )
                        : null,
                  ),
                ),
              );
            },
          ),
        );

        // 1. Escape cancels normal resize.
        final g1 = await tester.startGesture(
          const Offset(118, 15),
          kind: PointerDeviceKind.mouse,
        );
        await g1.moveBy(const Offset(30, 0));
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        expect(events.whereType<MzColumnResizeEnd>().last.cancelled, isTrue);
        await g1.up();
        await tester.pumpAndSettle();

        // 2. Escape cancels chained resize + viewport width change mid-drag.
        events.clear();
        rebuild(() => behavior = MzResizeBehavior.chain);
        await tester.pump();
        final g2 = await tester.startGesture(
          const Offset(118, 15),
          kind: PointerDeviceKind.mouse,
        );
        await g2.moveBy(const Offset(30, 0));
        await tester.pump();
        rebuild(() => tableWidth = 500);
        await tester.pump();
        await g2.moveBy(const Offset(10, 0));
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        expect(events.whereType<MzColumnResizeEnd>().last.cancelled, isTrue);
        await g2.up();
        await tester.pumpAndSettle();

        // 3. Removing columnResizing mid-drag cancels, reported.
        events.clear();
        final g3 = await tester.startGesture(
          const Offset(118, 15),
          kind: PointerDeviceKind.mouse,
        );
        await g3.moveBy(const Offset(20, 0));
        await tester.pump();
        rebuild(() => enabled = false);
        await tester.pump();
        await g3.up();
        await tester.pumpAndSettle();
        expect(events.whereType<MzColumnResizeEnd>().single.cancelled, isTrue);
      },
    );

    testWidgets(
      'keyboard step under chain, interrupting settle, restoreBody on '
      'trailing/non-resizable pins, and sizeColumnsToFit edge cases',
      (tester) async {
        final ends = <MzColumnResizeEnd>[];
        var cols = <MzColumnNode>[
          MzColumn(
            id: 'a',
            title: 'A',
            width: const MzColumnWidth.resizable(100, minExtent: 80),
            actions: const {
              MzColumnAction.resize,
              MzColumnAction.minimize,
              MzColumnAction.menu,
            },
            text: (i) => 'a$i',
          ),
          MzColumn(
            id: 'b',
            title: 'B',
            width: const MzColumnWidth.resizable(100, minExtent: 80),
            text: (i) => 'b$i',
          ),
        ];
        final controller = MzTableController();
        addTearDown(controller.dispose);
        await pumpTable(
          tester,
          StatefulBuilder(
            builder: (context, setState) => MzTable.builder(
              rowCount: 2,
              controller: controller,
              columns: cols,
              navigation: const MzTableNavigation.cells(),
              columnHiding: MzColumnHiding(onChanged: (_) {}),
              columnResizing: MzColumnResizing(
                behavior: MzResizeBehavior.chain,
                onResize: (e) {
                  if (e is MzColumnResizeEnd) {
                    ends.add(e);
                    setState(() => cols = e.applyTo(cols));
                  }
                },
              ),
            ),
          ),
        );
        // Keyboard Alt+Right under chain mode.
        await tester.tapAt(cellRect(tester, dataRow(0), 'a')!.center);
        await tester.pump();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
        await tester.pumpAndSettle();
        expect(ends.last.reason, MzColumnResizeReason.keyboard);

        // Trigger a partial strip drag so settle animates, then interrupt
        // settle with a new drag (hits _settleStep mismatch).
        final g = await tester.startGesture(
          Offset(solutionOf(tester).widthById['a']! - 2, 15),
          kind: PointerDeviceKind.mouse,
        );
        await g.moveBy(const Offset(-50, 0));
        await tester.pump();
        await g.up();
        await tester.pump(const Duration(milliseconds: 30));
        final g2 = await tester.startGesture(
          Offset(solutionOf(tester).widthById['a']! - 2, 15),
          kind: PointerDeviceKind.mouse,
        );
        await g2.moveBy(const Offset(25, 0));
        await tester.pump(const Duration(milliseconds: 30));
        await g2.up();
        await tester.pumpAndSettle();

        // Trigger settle again and interrupt with keyboard resize on a normal
        // column? Or test restoreBody with trailing-only resizable pin and
        // non-resizable pin.
        ends.clear();
        double? floor = 32;
        await pumpTable(
          tester,
          StatefulBuilder(
            builder: (context, setState) => MzTable.builder(
              rowCount: 2,
              columns: [
                MzColumn(
                  id: 'b',
                  title: 'Body',
                  width: const MzColumnWidth.fixed(300),
                  text: (i) => 'b$i',
                ),
                MzColumn(
                  id: 't',
                  title: 'Trail',
                  pin: MzColumnPin.trailing,
                  width: const MzColumnWidth.resizable(460, minExtent: 80),
                  text: (i) => 't$i',
                ),
              ],
              pinning: MzTablePinning(
                budget: MzPinBudget(
                  minBody: const MzPinExtent.pixels(200),
                  collapsibleBody: true,
                  bodyFloor: floor,
                ),
              ),
              columnResizing: MzColumnResizing(
                behavior: MzResizeBehavior.chain,
                onResize: (e) {
                  if (e is MzColumnResizeEnd) {
                    ends.add(e);
                    setState(() => floor = e.bodyFloor);
                  }
                },
              ),
            ),
          ),
          size: const Size(500, 300),
        );
        await tester.tapAt(const Offset(16, 60));
        await tester.pumpAndSettle();
        expect(ends.last.reason, MzColumnResizeReason.restore);

        // restoreBody when no pinned column is resizable.
        ends.clear();
        floor = 32;
        await pumpTable(
          tester,
          StatefulBuilder(
            builder: (context, setState) => MzTable.builder(
              rowCount: 2,
              columns: [
                MzColumn(
                  id: 'l',
                  title: 'Lead',
                  pin: MzColumnPin.leading,
                  width: const MzColumnWidth.fixed(460),
                  text: (i) => 'l$i',
                ),
                MzColumn(
                  id: 'b',
                  title: 'Body',
                  width: const MzColumnWidth.fixed(300),
                  text: (i) => 'b$i',
                ),
              ],
              pinning: MzTablePinning(
                budget: MzPinBudget(
                  minBody: const MzPinExtent.pixels(200),
                  collapsibleBody: true,
                  bodyFloor: floor,
                ),
              ),
              columnResizing: MzColumnResizing(
                behavior: MzResizeBehavior.chain,
                onResize: (e) {
                  if (e is MzColumnResizeEnd) {
                    ends.add(e);
                    setState(() => floor = e.bodyFloor);
                  }
                },
              ),
            ),
          ),
          size: const Size(500, 300),
        );
        await tester.tapAt(const Offset(476, 60));
        await tester.pumpAndSettle();
        expect(ends.last.reason, MzColumnResizeReason.restore);
        expect(ends.last.widths, isEmpty);

        // sizeColumnsToFitByUser with trailing scroll area fixed column and
        // a 0-width resizable column.
        ends.clear();
        await pumpTable(
          tester,
          MzTable.builder(
            rowCount: 2,
            columns: [
              MzColumn(
                id: 'z',
                title: 'Zero',
                width: const MzColumnWidth.resizable(0),
                text: (i) => 'z$i',
              ),
              MzColumn(
                id: 'r',
                title: 'Res',
                width: const MzColumnWidth.resizable(100, minExtent: 40),
                text: (i) => 'r$i',
              ),
              MzColumn(
                id: 'ts',
                title: 'TS',
                pin: MzColumnPin.trailingScrollArea,
                width: const MzColumnWidth.fixed(180),
                text: (i) => 'ts$i',
              ),
            ],
            pinning: const MzTablePinning(
              trailingExtent: MzPinExtent.pixels(120),
            ),
            columnMenu: const MzColumnMenu(),
            columnResizing: MzColumnResizing(
              onResize: (e) {
                if (e is MzColumnResizeEnd) ends.add(e);
              },
            ),
          ),
          size: const Size(500, 300),
        );
        await tester.tapAt(
          cellRect(tester, headerRow(), 'r')!.center,
          buttons: kSecondaryMouseButton,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Size columns to fit'));
        await tester.pumpAndSettle();
        expect(ends.last.reason, MzColumnResizeReason.fit);
      },
    );

    testWidgets(
      'hiding or removing the resized column mid-drag clears resize state',
      (tester) async {
        final ends = <MzColumnResizeEnd>[];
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
                  if (showA)
                    MzColumn(
                      id: 'a',
                      title: 'A',
                      width: const MzColumnWidth.resizable(120, minExtent: 60),
                      text: (i) => 'a$i',
                    ),
                  MzColumn(
                    id: 'b',
                    title: 'B',
                    width: const MzColumnWidth.resizable(120, minExtent: 60),
                    text: (i) => 'b$i',
                  ),
                ],
                columnResizing: MzColumnResizing(
                  onResize: (e) {
                    if (e is MzColumnResizeEnd) ends.add(e);
                  },
                ),
              );
            },
          ),
          size: const Size(400, 200),
        );
        final rect = cellRect(tester, headerRow(), 'a')!;
        final g = await tester.startGesture(
          Offset(rect.right - 2, rect.center.dy),
          kind: PointerDeviceKind.mouse,
        );
        await g.moveBy(const Offset(25, 0));
        await tester.pump();
        rebuild(() => showA = false);
        await tester.pump();
        // Move pointer after column 'a' disappeared -> resize already
        // cancelled in didUpdateWidget; pointer-up emits no other end.
        await g.moveBy(const Offset(10, 0));
        await tester.pump();
        await g.up();
        await tester.pumpAndSettle();
        expect(ends.single.cancelled, isTrue);
        ends.clear();
        // Subsequent drag on column 'b' still works cleanly (not trapped).
        final rectB = cellRect(tester, headerRow(), 'b')!;
        final g2 = await tester.startGesture(
          Offset(rectB.right - 2, rectB.center.dy),
          kind: PointerDeviceKind.mouse,
        );
        await g2.moveBy(const Offset(30, 0));
        await tester.pump();
        await g2.up();
        await tester.pumpAndSettle();
        expect(ends, hasLength(1));
        expect(ends.last.widths.containsKey('b'), isTrue);
      },
    );

    testWidgets(
      'keyboard resize or reorder interrupts settle animation and restoreBody '
      'falls back to trailingId and bodyId when no leading pins exist',
      (tester) async {
        // 1. restoreBody with only a fixed trailing pin -> trailingIds.first.
        final ends = <MzColumnResizeEvent>[];
        double? floor = 32;
        await pumpTable(
          tester,
          StatefulBuilder(
            builder: (context, setState) => MzTable.builder(
              rowCount: 2,
              columns: [
                MzColumn(
                  id: 'b',
                  title: 'Body',
                  width: const MzColumnWidth.fixed(300),
                  text: (i) => 'b$i',
                ),
                MzColumn(
                  id: 't',
                  title: 'Trail',
                  pin: MzColumnPin.trailing,
                  width: const MzColumnWidth.fixed(460),
                  text: (i) => 't$i',
                ),
              ],
              pinning: MzTablePinning(
                budget: MzPinBudget(
                  minBody: const MzPinExtent.pixels(200),
                  collapsibleBody: true,
                  bodyFloor: floor,
                ),
              ),
              columnResizing: MzColumnResizing(
                behavior: MzResizeBehavior.chain,
                onResize: (e) {
                  if (e is MzColumnResizeEnd) {
                    ends.add(e);
                    setState(() => floor = e.bodyFloor);
                  }
                },
              ),
            ),
          ),
          size: const Size(500, 300),
        );
        await tester.tapAt(const Offset(16, 60));
        await tester.pumpAndSettle();
        expect(ends.whereType<MzColumnResizeEnd>().last.columnId, 't');

        // 2. restoreBody with no pins (body only) -> bodyIds.firstOrNull.
        await tester.pumpWidget(const SizedBox());
        ends.clear();
        floor = 32;
        await pumpTable(
          tester,
          StatefulBuilder(
            builder: (context, setState) => MzTable.builder(
              rowCount: 2,
              columns: [
                MzColumn(
                  id: 'b',
                  title: 'Body',
                  width: const MzColumnWidth.fixed(300),
                  text: (i) => 'b$i',
                ),
              ],
              pinning: MzTablePinning(
                budget: MzPinBudget(
                  minBody: const MzPinExtent.pixels(200),
                  collapsibleBody: true,
                  bodyFloor: floor,
                ),
              ),
              columnResizing: MzColumnResizing(
                behavior: MzResizeBehavior.chain,
                onResize: (e) {
                  if (e is MzColumnResizeEnd) {
                    ends.add(e);
                    setState(() => floor = e.bodyFloor);
                  }
                },
              ),
            ),
          ),
          size: const Size(32, 300),
        );
        await tester.tapAt(const Offset(16, 60));
        await tester.pumpAndSettle();
        expect(ends.whereType<MzColumnResizeEnd>().last.columnId, 'b');

        // 3. Interrupt settleChain mid-animation via keyboard Alt+Right
        // (hits commitResize _settling stop, lines 1026-1027).
        await tester.pumpWidget(const SizedBox());
        final ctrl = MzTableController();
        addTearDown(ctrl.dispose);
        ends.clear();
        floor = 32;
        await pumpTable(
          tester,
          StatefulBuilder(
            builder: (context, setState) => MzTable.builder(
              controller: ctrl,
              autofocus: true,
              rowCount: 2,
              rowKey: (i) => i,
              navigation: const MzTableNavigation.cells(),
              columns: [
                MzColumn(
                  id: 'b',
                  title: 'Body',
                  width: const MzColumnWidth.fixed(300),
                  text: (i) => 'b$i',
                ),
                MzColumn(
                  id: 't',
                  title: 'Trail',
                  pin: MzColumnPin.trailing,
                  width: const MzColumnWidth.resizable(460, minExtent: 80),
                  text: (i) => 't$i',
                ),
              ],
              pinning: MzTablePinning(
                budget: MzPinBudget(
                  minBody: const MzPinExtent.pixels(200),
                  collapsibleBody: true,
                  bodyFloor: floor,
                ),
              ),
              columnResizing: MzColumnResizing(
                behavior: MzResizeBehavior.chain,
                onResize: (e) {
                  if (e is MzColumnResizeEnd) {
                    ends.add(e);
                    setState(() => floor = e.bodyFloor);
                  }
                },
              ),
            ),
          ),
          size: const Size(500, 300),
        );
        ctrl.cursor.value = const MzCellPosition.header(column: 't');
        await tester.pump();
        // Tap body strip to trigger restoreBody -> starts 160ms settleChain.
        await tester.tapAt(const Offset(16, 60));
        await tester.pump(const Duration(milliseconds: 20));
        // Keyboard resize while _settling != null stops settle cleanly.
        await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
        await tester.pumpAndSettle();
        expect(
          ends.whereType<MzColumnResizeEnd>().length,
          greaterThanOrEqualTo(2),
        );

        // 4. Interrupt settleChain mid-animation via a column reorder preview
        // so _settleStep sees a different preview instance (line 614).
        await tester.pumpWidget(const SizedBox());
        ends.clear();
        floor = 32;
        await pumpTable(
          tester,
          StatefulBuilder(
            builder: (context, setState) => MzTable.builder(
              rowCount: 2,
              rowKey: (i) => i,
              columns: [
                MzColumn(
                  id: 'b',
                  title: 'Body',
                  width: const MzColumnWidth.fixed(300),
                  text: (i) => 'b$i',
                ),
                MzColumn(
                  id: 't1',
                  title: 'T1',
                  pin: MzColumnPin.trailing,
                  width: const MzColumnWidth.resizable(230, minExtent: 80),
                  text: (i) => 't1$i',
                ),
                MzColumn(
                  id: 't2',
                  title: 'T2',
                  pin: MzColumnPin.trailing,
                  width: const MzColumnWidth.resizable(230, minExtent: 80),
                  text: (i) => 't2$i',
                ),
              ],
              pinning: MzTablePinning(
                budget: MzPinBudget(
                  minBody: const MzPinExtent.pixels(200),
                  collapsibleBody: true,
                  bodyFloor: floor,
                ),
              ),
              columnReordering: MzColumnReordering(onReorder: (_) {}),
              columnResizing: MzColumnResizing(
                behavior: MzResizeBehavior.chain,
                onResize: (e) {
                  if (e is MzColumnResizeEnd) {
                    ends.add(e);
                    setState(() => floor = e.bodyFloor);
                  }
                },
              ),
            ),
          ),
          size: const Size(500, 300),
        );
        await tester.tapAt(const Offset(16, 60));
        await tester.pump(const Duration(milliseconds: 20));
        // Start dragging header t1 across t2 while settle animation is active.
        final drag = await tester.startGesture(
          cellRect(tester, headerRow(), 't1')!.center,
          kind: PointerDeviceKind.mouse,
        );
        await drag.moveBy(const Offset(120, 0));
        await tester.pump(const Duration(milliseconds: 30));
        await drag.up();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.linux),
    );

    testWidgets(
      'column resize handles yield to vertical and horizontal overlay '
      'scrollbars so scrollbar thumbs stay draggable',
      (tester) async {
        final vCtrl = ScrollController();
        final hCtrl = ScrollController();
        addTearDown(vCtrl.dispose);
        addTearDown(hCtrl.dispose);
        final resizes = <MzColumnResizeEvent>[];
        await pumpApp(
          tester,
          MzTableTheme(
            data: const MzTableThemeData(
              scrollbars: MzTableScrollbars(
                thumbVisibility: true,
                trackVisibility: true,
                thickness: 10,
              ),
            ),
            child: MzTable.builder(
              rowCount: 60,
              rowKey: (i) => i,
              itemExtent: 32,
              verticalDetails: ScrollableDetails.vertical(controller: vCtrl),
              horizontalDetails: ScrollableDetails.horizontal(
                controller: hCtrl,
              ),
              columnResizing: MzColumnResizing(
                vicinity: MzResizeVicinity.column,
                onResize: resizes.add,
              ),
              columns: [
                // Divider at x = 398 sits directly underneath the trailing
                // vertical overlay scrollbar (x = 386..400).
                MzColumn(
                  id: 'a',
                  title: 'A',
                  width: const MzColumnWidth.resizable(398),
                  text: (i) => 'a$i',
                ),
                MzColumn(
                  id: 'b',
                  title: 'B',
                  width: const MzColumnWidth.resizable(300),
                  text: (i) => 'b$i',
                ),
                MzColumn(
                  id: 'c',
                  title: 'C',
                  width: const MzColumnWidth.resizable(300),
                  text: (i) => 'c$i',
                ),
              ],
            ),
          ),
          size: const Size(400, 260),
        );
        await tester.pumpAndSettle();
        // Drag vertical overlay scrollbar thumb right over column 'a' divider.
        final vDrag = await tester.startGesture(
          const Offset(394, 70),
          kind: PointerDeviceKind.mouse,
        );
        await vDrag.moveBy(const Offset(0, 80));
        await tester.pump();
        await vDrag.up();
        await tester.pumpAndSettle();
        expect(vCtrl.offset, greaterThan(0));
        expect(resizes, isEmpty);

        // Drag horizontal overlay scrollbar thumb right over column 'a'.
        final hDrag = await tester.startGesture(
          const Offset(40, 254),
          kind: PointerDeviceKind.mouse,
        );
        await hDrag.moveBy(const Offset(120, 0));
        await tester.pump();
        await hDrag.up();
        await tester.pumpAndSettle();
        expect(hCtrl.offset, greaterThan(0));
        expect(resizes, isEmpty);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.linux),
    );

    testWidgets(
      'collapsing a column group mid-resize cancels resize cleanly, restores '
      'hit-testing, and emits no bogus non-cancelled MzColumnResizeEnd',
      (tester) async {
        final events = <MzColumnResizeEvent>[];
        var expanded = true;
        var rowTaps = 0;
        late StateSetter rebuild;
        await pumpTable(
          tester,
          StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              return MzTable.builder(
                rowCount: 3,
                itemExtent: 40,
                gestures: MzTableGestures(
                  onRowTap: (_) {
                    rowTaps++;
                    return .forwarded;
                  },
                ),
                columnResizing: MzColumnResizing(onResize: events.add),
                columns: [
                  MzColumnGroup(
                    id: 'grp',
                    collapsible: true,
                    expanded: expanded,
                    children: [
                      MzColumn(
                        id: 'sum',
                        title: 'Sum',
                        width: const MzColumnWidth.resizable(
                          100,
                          minExtent: 50,
                        ),
                        text: (i) => 's$i',
                      ),
                      MzColumn(
                        id: 'detail',
                        title: 'Detail',
                        groupShow: MzColumnGroupShow.open,
                        width: const MzColumnWidth.resizable(
                          100,
                          minExtent: 50,
                        ),
                        text: (i) => 'd$i',
                      ),
                    ],
                  ),
                  MzColumn(
                    id: 'tail',
                    title: 'Tail',
                    width: const MzColumnWidth.resizable(100, minExtent: 50),
                    text: (i) => 't$i',
                  ),
                ],
              );
            },
          ),
          size: const Size(400, 220),
        );
        final detailRect = cellRect(tester, headerRow(), 'detail')!;
        final drag = await tester.startGesture(
          Offset(detailRect.right - 2, detailRect.center.dy),
          kind: PointerDeviceKind.mouse,
        );
        await drag.moveBy(const Offset(30, 0));
        await tester.pump();
        expect(events.whereType<MzColumnResizeUpdate>(), isNotEmpty);

        // Collapse group mid-resize so 'detail' disappears via groupShow:.open.
        rebuild(() => expanded = false);
        await tester.pump();
        await drag.up();
        await tester.pumpAndSettle();

        expect(events.whereType<MzColumnResizeEnd>().single.cancelled, isTrue);
        events.clear();

        // Hit-testing is not hijacked: tapping a data row succeeds.
        final rowCenter = cellRect(tester, dataRow(0), 'sum')!.center;
        await tester.tapAt(rowCenter);
        await tester.pump();
        expect(rowTaps, 1);

        // Subsequent resize on remaining column 'sum' still works.
        final sumRect = cellRect(tester, headerRow(), 'sum')!;
        final drag2 = await tester.startGesture(
          Offset(sumRect.right - 2, sumRect.center.dy),
          kind: PointerDeviceKind.mouse,
        );
        await drag2.moveBy(const Offset(25, 0));
        await tester.pump();
        await drag2.up();
        await tester.pumpAndSettle();
        final ends = events.whereType<MzColumnResizeEnd>().toList();
        expect(ends, hasLength(1));
        expect(ends.single.columnId, 'sum');
        expect(ends.single.cancelled, isFalse);
      },
    );

    testWidgets(
      'live MzResizeBehavior.chain drag preview minimizing a column when no '
      'column started minimized marks both windowSlotsOf and row cells '
      'minimized',
      (tester) async {
        await pumpTable(
          tester,
          MzTable.builder(
            rowCount: 3,
            itemExtent: 40,
            columnHiding: MzColumnHiding(onChanged: (_) {}),
            columnResizing: MzColumnResizing(
              behavior: MzResizeBehavior.chain,
              onResize: (_) {},
            ),
            // Row 2 merges columns b+c so dataRow(2) exercises the non-fast
            // _isMinimized path while dataRow(0) exercises windowSlotsOf.
            mergedCells: MzMergedCells(
              columnSpan: (row, col) => row == 2 && col.id == 'b' ? 2 : 1,
            ),
            columns: [
              MzColumn(
                id: 'a',
                title: 'A',
                actions: const {...MzColumnAction.defaults, .minimize},
                width: const MzColumnWidth.resizable(140, minExtent: 80),
                text: (i) => 'a$i',
              ),
              MzColumn(
                id: 'b',
                title: 'B',
                width: const MzColumnWidth.resizable(140, minExtent: 80),
                text: (i) => 'b$i',
              ),
              MzColumn(
                id: 'c',
                title: 'C',
                width: const MzColumnWidth.resizable(140, minExtent: 80),
                text: (i) => 'c$i',
              ),
            ],
          ),
          size: const Size(420, 220),
        );

        final row0 = renderRow(tester, dataRow(0));
        final row2 = renderRow(tester, dataRow(2));
        expect(row0.plan.hasMinimized, isFalse);
        expect(row0.hasMinimized, isFalse);
        expect(row0.isMinimizedAt('a'), isFalse);
        expect(row2.isMinimizedAt('a'), isFalse);

        // Drag column 'a' trailing handle left past minExtent (80) down to
        // minimized strip width (44), keeping pointer held for live preview.
        final aRect = cellRect(tester, headerRow(), 'a')!;
        final drag = await tester.startGesture(
          Offset(aRect.right - 2, aRect.center.dy),
          kind: PointerDeviceKind.mouse,
        );
        await drag.moveBy(const Offset(-110, 0));
        await tester.pump();

        expect(row0.plan.hasMinimized, isFalse);
        expect(row0.plan.isMinimized('a'), isTrue);
        final sol = row0.solution!;
        final slots = row0.plan.windowSlotsOf(sol, const ['a', 'b', 'c']);
        expect(
          slots.firstWhere((s) => s.column.id == 'a').minimized,
          isTrue,
          reason: 'windowSlotsOf must reflect live chain preview minimization',
        );
        expect(
          row0.hasMinimized,
          isTrue,
          reason: 'fast-path data row must mark hasMinimized during preview',
        );
        expect(row0.isMinimizedAt('a'), isTrue);
        expect(
          row2.hasMinimized,
          isTrue,
          reason: 'merged-cell data row must mark hasMinimized during preview',
        );
        expect(row2.isMinimizedAt('a'), isTrue);

        await drag.up();
        await tester.pumpAndSettle();
      },
    );
  });
}
