// MzPinBudget through MzColumnPlan.solve: pinned columns are released
// (or minimized first) until the pinned regions fit the budget.
//
// The group "pin budget" and the widget tests after it are the 1:1 port
// of test/legacy/pinning/mz_pin_budget_test.dart: MzTableColumns.resolve
// is MzColumnPlan.solve, and the stand-alone MzCellRow is a table row
// (MzTable.builder) whose sideways offset is horizontalDetails'
// controller. "a new budget lays the rows out again and re-resolves; an
// equal one does nothing" tested the deleted layout object (its epoch and
// listeners); the plan is solved from the widget's MzTablePinning, which
// compares by value, so it checks that the new budget resolves and that
// an equal pinning is equal.

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/pinning/mz_pin_budget.dart'
    show mzPinnedGrowthRoom;

import '../support/table_harness.dart';

List<MzColumnNode> _columns({bool minimize = false}) => [
  for (final id in ['l1', 'l2', 'l3'])
    MzColumn(
      id: id,
      width: const MzColumnWidth.fixed(100),
      pin: MzColumnPin.leading,
      actions: {
        ...MzColumnAction.defaults,
        if (minimize) MzColumnAction.minimize,
      },
    ),
  const MzColumn(id: 'body', width: MzColumnWidth.fixed(300)),
];

void main() {
  test('without a budget every pin holds', () {
    final r = MzColumnPlan(_columns()).solve(400);
    expect(r.leadingIds, ['l1', 'l2', 'l3']);
  });

  test('a body floor releases pins, keeping the outermost', () {
    final plan = MzColumnPlan(
      _columns(),
      pinning: const MzTablePinning(
        budget: MzPinBudget(minBody: MzPinExtent.pixels(250)),
      ),
    );
    final r = plan.solve(400);
    expect(r.leadingIds, ['l1']);
    expect(r.bodyIds, ['l2', 'l3', 'body']);
    expect(r.pinById['l2'], MzColumnPin.none);
  });

  test('a leading cap in pixels or as a fraction releases pins', () {
    final pixels = MzColumnPlan(
      _columns(),
      pinning: const MzTablePinning(
        budget: MzPinBudget(maxLeading: MzPinExtent.pixels(200)),
      ),
    ).solve(1000);
    expect(pixels.leadingPinnedWidth, lessThanOrEqualTo(200));
    final fraction = MzColumnPlan(
      _columns(),
      pinning: const MzTablePinning(
        budget: MzPinBudget(maxLeading: MzPinExtent.fraction(0.1)),
      ),
    ).solve(1000);
    expect(fraction.leadingIds, ['l1']);
  });

  test('minimizeFirst narrows pinned columns before releasing them', () {
    final r = MzColumnPlan(
      _columns(minimize: true),
      pinning: const MzTablePinning(
        minimizedExtent: 30,
        budget: MzPinBudget(
          maxLeading: MzPinExtent.pixels(170),
          minimizeFirst: true,
        ),
      ),
    ).solve(1000);
    expect(r.leadingIds, ['l1', 'l2', 'l3']);
    expect(r.budgetMinimizedIds, isNotEmpty);
    for (final id in r.budgetMinimizedIds) {
      expect(r.widthById[id], 30);
    }
    expect(r.leadingPinnedWidth, lessThanOrEqualTo(170));
  });

  test('an app-minimized column takes the minimized extent', () {
    final r = MzColumnPlan(const [
      MzColumn(id: 'm', width: MzColumnWidth.fixed(200), minimized: true),
    ]).solve(500);
    expect(r.widthById['m'], 44);
  });

  _legacyBudgetTests();
}

List<MzColumnNode> _six() => const [
  MzColumn(id: 'a', width: MzColumnWidth.fixed(100), pin: MzColumnPin.leading),
  MzColumn(id: 'b', width: MzColumnWidth.fixed(100), pin: MzColumnPin.leading),
  MzColumn(id: 'c', width: MzColumnWidth.fixed(100), pin: MzColumnPin.leading),
  MzColumn(id: 'body', width: MzColumnWidth.fixed(300)),
  MzColumn(id: 'y', width: MzColumnWidth.fixed(80), pin: MzColumnPin.trailing),
  MzColumn(id: 'z', width: MzColumnWidth.fixed(80), pin: MzColumnPin.trailing),
];

/// A table of one data row over [columns], [width] wide, sideways
/// offset by [horizontal].
Future<void> _row(
  WidgetTester tester, {
  required List<MzColumnNode> columns,
  required MzTablePinning pinning,
  required ScrollController horizontal,
  required double width,
  TextDirection direction = TextDirection.ltr,
  double columnCacheExtent = MzTablePerformance.defaultColumnCacheExtent,
}) => tester.pumpWidget(
  MaterialApp(
    home: Directionality(
      textDirection: direction,
      child: Align(
        alignment: AlignmentDirectional.topStart,
        child: SizedBox(
          width: width,
          height: 200,
          child: MzTable.builder(
            rowCount: 1,
            columns: columns,
            pinning: pinning,
            itemExtent: 40,
            horizontalDetails: ScrollableDetails.horizontal(
              controller: horizontal,
            ),
            performance: MzTablePerformance(
              columnCacheExtent: columnCacheExtent,
            ),
          ),
        ),
      ),
    ),
  ),
);

MzColumn _painted(
  String id, {
  required double width,
  MzColumnPin pin = MzColumnPin.none,
}) => MzColumn(
  id: id,
  width: MzColumnWidth.fixed(width),
  pin: pin,
  text: (_) => id,
);

void _legacyBudgetTests() {
  group('pin budget', () {
    test('without a budget every pinned column stays pinned', () {
      final r = MzColumnPlan(_six()).solve(600);
      expect(r.leadingIds, ['a', 'b', 'c']);
      expect(r.trailingIds, ['y', 'z']);
    });

    test('innermost leading columns over the budget are released', () {
      final layout = MzColumnPlan(
        _six(),
        pinning: const MzTablePinning(
          budget: MzPinBudget(maxLeading: MzPinExtent.pixels(150)),
        ),
      );
      final r = layout.solve(600);
      expect(r.leadingIds, ['a']);
      expect(r.bodyIds, ['b', 'c', 'body']);
      expect(r.pinById['b'], MzColumnPin.none);
      expect(r.pinById['c'], MzColumnPin.none);
      expect(r.leadingPinnedWidth, 100);
      expect(r.bodyContentWidth, 500);
    });

    test('a fraction budget follows the viewport width', () {
      final layout = MzColumnPlan(
        _six(),
        pinning: const MzTablePinning(
          budget: MzPinBudget(maxLeading: MzPinExtent.fraction(0.5)),
        ),
      );
      expect(layout.solve(1000).leadingIds, ['a', 'b', 'c']);
      expect(layout.solve(500).leadingIds, ['a', 'b']);
      expect(layout.solve(300).leadingIds, ['a']);
    });

    test('the outermost pinned column stays pinned on its own', () {
      final layout = MzColumnPlan(
        _six(),
        pinning: const MzTablePinning(
          budget: MzPinBudget(
            maxLeading: MzPinExtent.pixels(10),
            maxTrailing: MzPinExtent.pixels(10),
          ),
        ),
      );
      final r = layout.solve(600);
      expect(r.leadingIds, ['a']);
      expect(r.trailingIds, ['z']);
      expect(r.pinById['y'], MzColumnPin.none);
      expect(r.bodyIds.last, 'y');
    });

    test('minBody releases trailing first, then leading', () {
      final layout = MzColumnPlan(
        _six(),
        pinning: const MzTablePinning(
          budget: MzPinBudget(minBody: MzPinExtent.pixels(300)),
        ),
      );
      // 600 - 300 leading - 160 trailing = 140 body: release y (220), then
      // c (320).
      final r = layout.solve(600);
      expect(r.trailingIds, ['z']);
      expect(r.leadingIds, ['a', 'b']);
      expect(r.bodyIds, ['c', 'body', 'y']);
      // 450 - 100 - 80 = 270 < 300 even with everything released but the
      // outermost columns.
      final narrow = layout.solve(450);
      expect(narrow.leadingIds, ['a']);
      expect(narrow.trailingIds, ['z']);
      expect(narrow.bodyIds, ['b', 'c', 'body', 'y']);
      // Wide enough: everything pinned again.
      expect(layout.solve(900).leadingIds, ['a', 'b', 'c']);
    });

    test('minBody with leadingFirst releases leading first', () {
      final layout = MzColumnPlan(
        _six(),
        pinning: const MzTablePinning(
          budget: MzPinBudget(
            minBody: MzPinExtent.pixels(300),
            order: MzPinReleaseOrder.leadingFirst(),
          ),
        ),
      );
      // 140 body: release c (240), then b (340); trailing stays.
      final r = layout.solve(600);
      expect(r.leadingIds, ['a']);
      expect(r.trailingIds, ['y', 'z']);
      final narrow = layout.solve(450);
      expect(narrow.leadingIds, ['a']);
      expect(narrow.trailingIds, ['z']);
    });

    test('columns release one by one as the viewport narrows', () {
      final layout = MzColumnPlan(
        _six(),
        pinning: const MzTablePinning(
          budget: MzPinBudget(minBody: MzPinExtent.pixels(300)),
        ),
      );
      // Pinned: 300 leading + 160 trailing = 460.
      List<Object> pinnedAt(double w) {
        final r = layout.solve(w);
        return [...r.leadingIds, ...r.trailingIds];
      }

      expect(pinnedAt(760), ['a', 'b', 'c', 'y', 'z']);
      expect(pinnedAt(759), ['a', 'b', 'c', 'z']);
      expect(pinnedAt(679), ['a', 'b', 'z']);
      expect(pinnedAt(579), ['a', 'z']);
    });

    test('a priority list picks the order, then the fallback order', () {
      final layout = MzColumnPlan(
        _six(),
        pinning: const MzTablePinning(
          budget: MzPinBudget(
            minBody: MzPinExtent.pixels(300),
            order: MzPinReleaseOrder.priority(['b', 'missing']),
          ),
        ),
      );
      // 140 body: b first (240), then trailing y (320).
      final r = layout.solve(600);
      expect(r.leadingIds, ['a', 'c']);
      expect(r.trailingIds, ['z']);
      // b joins the body at its start, keeping column order.
      expect(r.bodyIds, ['b', 'body', 'y']);
      final narrow = layout.solve(450);
      expect(narrow.leadingIds, ['a']);
      expect(narrow.bodyIds, ['b', 'c', 'body', 'y']);
    });

    test('a custom picker chooses each release', () {
      final picked = <List<Object>>[];
      final layout = MzColumnPlan(
        _six(),
        pinning: MzTablePinning(
          budget: MzPinBudget(
            minBody: const MzPinExtent.pixels(300),
            order: MzPinReleaseOrder.custom((leading, trailing) {
              picked.add([...leading, '|', ...trailing]);
              return leading.first;
            }),
          ),
        ),
      );
      final r = layout.solve(600);
      // b (body 240), then c (body 340).
      expect(picked, [
        ['b', 'c', '|', 'y'],
        ['c', '|', 'y'],
      ]);
      expect(r.leadingIds, ['a']);
      expect(r.bodyIds, ['b', 'c', 'body']);
    });

    test('a picker returning a non-candidate stops releasing', () {
      final layout = MzColumnPlan(
        _six(),
        pinning: MzTablePinning(
          budget: MzPinBudget(
            minBody: const MzPinExtent.pixels(300),
            order: MzPinReleaseOrder.custom((_, _) => 'a'),
          ),
        ),
      );
      final r = layout.solve(600);
      expect(r.leadingIds, ['a', 'b', 'c']);
      expect(r.trailingIds, ['y', 'z']);
    });

    test('keepOutermost false releases every pinned column', () {
      final layout = MzColumnPlan(
        _six(),
        pinning: const MzTablePinning(
          budget: MzPinBudget(
            minBody: MzPinExtent.pixels(300),
            keepOutermost: false,
          ),
        ),
      );
      final r = layout.solve(320);
      expect(r.leadingIds, isEmpty);
      expect(r.trailingIds, isEmpty);
      expect(r.bodyIds, ['a', 'b', 'c', 'body', 'y', 'z']);
    });

    test('budgets with the same options are equal', () {
      expect(
        const MzPinBudget(
          order: MzPinReleaseOrder.priority([
            'a',
          ], then: MzPinReleaseOrder.leadingFirst()),
        ),
        MzPinBudget(
          // A list built at run time: equal by content, not identity.
          order: MzPinReleaseOrder.priority(
            List.of(const ['a']),
            then: const MzPinReleaseOrder.leadingFirst(),
          ),
        ),
      );
      expect(
        const MzPinBudget(),
        isNot(const MzPinBudget(keepOutermost: false)),
      );
      expect(
        const MzPinBudget(),
        isNot(const MzPinBudget(order: MzPinReleaseOrder.leadingFirst())),
      );
    });

    test('a new budget lays the rows out again and re-resolves; an equal '
        'one does nothing', () {
      // A budget comes with the table's build (MzTablePinning): the plan
      // is solved again from it; an equal pinning is the same input.
      expect(MzColumnPlan(_six()).solve(600).leadingIds, hasLength(3));
      const pinning = MzTablePinning(
        budget: MzPinBudget(maxLeading: MzPinExtent.pixels(100)),
      );
      expect(MzColumnPlan(_six(), pinning: pinning).solve(600).leadingIds, [
        'a',
      ]);
      expect(
        const MzTablePinning(
          budget: MzPinBudget(maxLeading: MzPinExtent.pixels(100)),
        ),
        pinning,
      );
    });
  });

  testWidgets('released columns scroll away and never cover the body', (
    tester,
  ) async {
    final horizontal = ScrollController();
    addTearDown(horizontal.dispose);
    await _row(
      tester,
      width: 400,
      horizontal: horizontal,
      columns: [
        for (final id in ['a', 'b', 'c', 'd'])
          _painted(id, width: 100, pin: MzColumnPin.leading),
        for (var i = 0; i < 6; i++) _painted('c$i', width: 150),
      ],
      pinning: const MzTablePinning(
        budget: MzPinBudget(maxLeading: MzPinExtent.pixels(100)),
      ),
    );
    // Where the column's cell shows; a cell out of the row's window is not
    // shown (legacy's widget cell sat at a negative x).
    double? x(String id) => cellRect(tester, dataRow(0), id)?.left;
    expect(x('a'), 0);
    expect(x('b'), 100);
    horizontal.jumpTo(450);
    await tester.pump();
    // a stays pinned; b, c and d scrolled away, so the body shows.
    expect(x('a'), 0);
    expect(x('c1'), 100);
    expect(x('b') ?? -1, lessThan(0));
  });

  for (final direction in TextDirection.values) {
    testWidgets('trailing first releases the ${direction.name} far side '
        'first', (tester) async {
      final horizontal = ScrollController();
      addTearDown(horizontal.dispose);
      await _row(
        tester,
        width: 400,
        direction: direction,
        horizontal: horizontal,
        columns: [
          _painted('a', width: 100, pin: MzColumnPin.leading),
          for (var i = 0; i < 4; i++) _painted('c$i', width: 150),
          for (final id in ['y', 'z'])
            _painted(id, width: 100, pin: MzColumnPin.trailing),
        ],
        pinning: const MzTablePinning(
          budget: MzPinBudget(minBody: MzPinExtent.pixels(150)),
        ),
      );
      // 400 - 100 - 200 = 100 < 150: y (the inner trailing column) scrolls,
      // a and z stay pinned.
      final rtl = direction == TextDirection.rtl;
      final left = tester.getTopLeft(dataRow(0)).dx;
      double? x(String id) => switch (cellRect(tester, dataRow(0), id)) {
        final rect? => rect.left - left,
        null => null,
      };
      expect(x('a'), rtl ? 300 : 0);
      expect(x('z'), rtl ? 0 : 300);
      // Out of the row's window counts as off the side it scrolled to.
      expect(
        x('y') ?? (rtl ? -1 : 400),
        rtl ? lessThan(0) : greaterThanOrEqualTo(400),
      );
      horizontal.jumpTo(horizontal.position.maxScrollExtent);
      await tester.pump();
      expect(x('y'), rtl ? 100 : 200);
      expect(x('a'), rtl ? 300 : 0);
      expect(x('z'), rtl ? 0 : 300);
    });
  }

  // A pinned column need not sit at its side's end of the leaves (an app
  // pins a column in the middle). Released, it scrolls at its leaf place,
  // where the rows paint an unpinned column: the layout's body order (the
  // cell cursor's arrows and reveal) and the painted order agree.
  for (final direction in TextDirection.values) {
    testWidgets('released columns join the body at their leaf place '
        '(${direction.name})', (tester) async {
      final columns = [
        for (final id in ['a', 'p', 'b', 'c', 'q', 'd'])
          _painted(
            id,
            width: 100,
            pin: switch (id) {
              'p' => MzColumnPin.leading,
              'q' => MzColumnPin.trailing,
              _ => MzColumnPin.none,
            },
          ),
      ];
      const pinning = MzTablePinning(
        budget: MzPinBudget(
          maxLeading: MzPinExtent.pixels(10),
          maxTrailing: MzPinExtent.pixels(10),
          keepOutermost: false,
        ),
      );
      final layout = MzColumnPlan(columns, pinning: pinning);
      final r = layout.solve(250);
      expect(r.leadingIds, isEmpty);
      expect(r.trailingIds, isEmpty);
      expect(r.bodyIds, ['a', 'p', 'b', 'c', 'q', 'd']);
      expect(
        [for (final c in layout.displayLeavesAt(250)) c.id],
        ['a', 'p', 'b', 'c', 'q', 'd'],
      );
      final horizontal = ScrollController();
      addTearDown(horizontal.dispose);
      await _row(
        tester,
        width: 250,
        direction: direction,
        horizontal: horizontal,
        columns: columns,
        pinning: pinning,
        columnCacheExtent: 1000,
      );
      final rtl = direction == TextDirection.rtl;
      final row = tester.getRect(dataRow(0));
      // Each column paints where the layout's span puts it.
      for (final id in r.bodyIds) {
        final (start, end) = r.spanOf(id)!;
        final left = rtl ? row.right - end : row.left + start;
        expect(cellRect(tester, dataRow(0), id)!.left, left, reason: '$id');
      }
    });
  }

  test(
    'MzPinExtent, MzPinReleaseOrder, and MzPinBudget value & diagnostics',
    () {
      const px = MzPinExtent.pixels(120);
      expect(px.hashCode, const MzPinExtent.pixels(120).hashCode);
      expect(px.toString(), 'MzPinExtent.pixels(120.0)');

      double fn(double w) => w * 0.25;
      final comp = MzPinExtent.resolveWith(fn);
      expect(comp.hashCode, MzPinExtent.resolveWith(fn).hashCode);
      expect(comp.toString(), startsWith('MzPinExtent.resolveWith('));

      const frac = MzPinExtent.fraction(0.5);
      expect(frac, const MzPinExtent.fraction(0.5));
      expect(frac.hashCode, const MzPinExtent.fraction(0.5).hashCode);
      expect(frac.toString(), 'MzPinExtent.fraction(0.5)');
      expect(() => MzPinExtent.fraction(-0.1), throwsAssertionError);
      expect(() => MzPinExtent.fraction(1.1), throwsAssertionError);

      const trail = MzPinReleaseOrder.trailingFirst();
      const lead = MzPinReleaseOrder.leadingFirst();
      expect(trail.hashCode, const MzPinReleaseOrder.trailingFirst().hashCode);
      expect(trail.toString(), 'MzPinReleaseOrder.trailingFirst()');
      expect(lead.hashCode, const MzPinReleaseOrder.leadingFirst().hashCode);
      expect(lead.toString(), 'MzPinReleaseOrder.leadingFirst()');

      const prio = MzPinReleaseOrder.priority(['a', 'b']);
      expect(
        prio.hashCode,
        const MzPinReleaseOrder.priority(['a', 'b']).hashCode,
      );
      expect(prio.toString(), contains('MzPinReleaseOrder.priority'));

      Object picker(List<Object> leading, List<Object> trailing) =>
          trailing.lastOrNull ?? leading.last;
      final custom = MzPinReleaseOrder.custom(picker);
      expect(custom, MzPinReleaseOrder.custom(picker));
      expect(custom.hashCode, MzPinReleaseOrder.custom(picker).hashCode);
      expect(custom.toString(), startsWith('MzPinReleaseOrder.custom('));

      const budget = MzPinBudget(
        maxLeading: px,
        maxTrailing: frac,
        minBody: MzPinExtent.pixels(200),
        order: lead,
        keepOutermost: false,
        minimizeFirst: true,
        collapsibleBody: true,
        bodyFloor: 150,
      );
      expect(budget.hashCode, budget.hashCode);
      final desc = budget.toString();
      expect(desc, contains('maxLeading'));
      expect(desc, contains('maxTrailing'));
      expect(desc, contains('minBody'));
      expect(desc, contains('bodyFloor: 150.0'));
    },
  );

  test(
    'mzPinnedGrowthRoom handles non-finite widths, minBody, and trailing',
    () {
      final plan = MzColumnPlan(
        const [
          MzColumn(
            id: 'l',
            width: MzColumnWidth.fixed(100),
            pin: MzColumnPin.leading,
          ),
          MzColumn(id: 'b', width: MzColumnWidth.fixed(200)),
          MzColumn(
            id: 't',
            width: MzColumnWidth.fixed(100),
            pin: MzColumnPin.trailing,
          ),
          MzColumn(
            id: 'ts',
            width: MzColumnWidth.fixed(80),
            pin: MzColumnPin.trailingScrollArea,
          ),
        ],
        pinning: MzTablePinning(
          budget: MzPinBudget(
            maxLeading: MzPinExtent.resolveWith((_) => double.nan),
            maxTrailing: const MzPinExtent.pixels(180),
            minBody: const MzPinExtent.pixels(150),
            minimizeFirst: true,
          ),
        ),
      );
      final sol = plan.solve(500);
      // NaN maxLeading does not crash or poison minBody room (500-150-280=70).
      expect(mzPinnedGrowthRoom(plan, sol, 'l'), closeTo(70, 0.01));
      // Non-finite viewportWidth returns infinity (unconstrained).
      final infSol = plan.solve(double.infinity);
      expect(mzPinnedGrowthRoom(plan, infSol, 'l'), double.infinity);
      // Trailing side checks maxTrailing & minBody (min(70, 0) = 0).
      expect(mzPinnedGrowthRoom(plan, sol, 't'), closeTo(0, 0.01));
      // Non-const leadingFirst constructor coverage.
      expect(
        // ignore: prefer_const_constructors, a new instance on purpose
        MzPinReleaseOrder.leadingFirst(),
        const MzPinReleaseOrder.leadingFirst(),
      );
    },
  );
}
