// MzColumnSolution: the column under a point of a row, with the body
// scrolled, and where the trailing pins start; columnAt and spanOf agree
// (ported from the "MzTableColumns queries" of
// test/legacy/columns/mz_column_values_handles_test.dart; its table width
// and two-width cache are the plan's: columns/mz_column_plan_test.dart).

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/columns/mz_column_plan.dart' show MzColumnPreview;

import '../support/table_harness.dart';

void main() {
  // a (40, leading) | b (120) c (160) | d (60, trailing), in a 300 wide row:
  // the body shows 200 of its 280.
  MzColumnSolution resolve() {
    final layout = MzColumnPlan(const [
      MzColumn(
        id: 'a',
        width: MzColumnWidth.fixed(40),
        pin: MzColumnPin.leading,
      ),
      MzColumn(id: 'b', width: MzColumnWidth.fixed(120)),
      MzColumn(id: 'c', width: MzColumnWidth.fixed(160)),
      MzColumn(
        id: 'd',
        width: MzColumnWidth.fixed(60),
        pin: MzColumnPin.trailing,
      ),
    ]);
    return layout.solve(300);
  }

  test('the trailing pins start their width before the row end', () {
    final r = resolve();
    expect(r.trailingScrollAreaStart, 240);
    expect(r.viewportWidth, 300);
  });

  test('columnAt finds pinned columns at the edges and body columns '
      'by the scroll', () {
    final r = resolve();
    expect(r.columnAt(10), 'a');
    expect(r.columnAt(50), 'b');
    expect(r.columnAt(170), 'c');
    expect(r.columnAt(50, scroll: 120), 'c');
    expect(r.columnAt(250), 'd');
    expect(r.columnAt(250, scroll: 80), 'd');
  });

  // Pins wider than the row overlap: the trailing ones paint over the
  // leading ones, and columnAt answers as the rows hit test (it answered
  // the leading pin, which a tap there never reaches).
  testWidgets('where pins overlap, columnAt finds the pin the rows show and '
      'a tap reaches', (tester) async {
    final taps = <Object>[];
    await pumpTable(
      tester,
      MzTable.builder(
        rowCount: 3,
        header: MzTableHeader(
          onColumnTap: (column) {
            taps.add(column.id);
            return null;
          },
        ),
        columns: [
          for (final (id, pin) in [
            ('a', MzColumnPin.leading),
            ('b', MzColumnPin.none),
            ('c', MzColumnPin.trailing),
          ])
            MzColumn(
              id: id,
              title: id,
              width: const MzColumnWidth.fixed(250),
              pin: pin,
              text: (i) => '$id$i',
            ),
        ],
      ),
      size: const Size(400, 300),
    );
    // a at 0..250, c at 150..400: both at 200.
    final solution = solutionOf(tester);
    expect(solution.columnAt(200), 'c');
    expect(solution.shownColumnAt(200), 'c');
    expect(solution.columnAt(100), 'a');
    final header = renderRow(tester, headerRow());
    await tester.tapAt(
      header.localToGlobal(Offset(200, header.size.height / 2)),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(taps, ['c']);
  });

  test('columnAt finds nothing outside the row', () {
    final r = resolve();
    expect(r.columnAt(-1), isNull);
    expect(r.columnAt(300), isNull);
  });

  test('columnAt and spanOf agree', () {
    final r = MzColumnPlan(const [
      MzColumn(
        id: 'p',
        width: MzColumnWidth.fixed(50),
        pin: MzColumnPin.leading,
      ),
      MzColumn(id: 'a', width: MzColumnWidth.fixed(100)),
      MzColumn(id: 'b'),
      MzColumn(id: 'c', width: MzColumnWidth.fixed(100)),
      MzColumn(
        id: 't',
        width: MzColumnWidth.fixed(60),
        pin: MzColumnPin.trailing,
      ),
    ]).solve(500);
    expect(r.spanOf('p'), (0.0, 50.0));
    expect(r.spanOf('t'), (440.0, 500.0));
    expect(r.spanOf('a', scroll: 20), (30.0, 130.0));
    for (final id in ['p', 'a', 'b', 'c', 't']) {
      final (start, end) = r.spanOf(id, scroll: 10)!;
      if (end <= 50 && id != 'p') continue;
      final probe = id == 'p' || id == 't' ? start + 1 : (start + end) / 2;
      if (probe < 50 && id != 'p') continue;
      expect(r.columnAt(probe, scroll: 10), id, reason: id);
    }
    expect(r.columnAt(499), 't');
    expect(r.columnAt(500), isNull);
  });

  test(
    'windowAt binary search caches steady-state list and handles edge cases',
    () {
      final many = [
        const MzColumn(
          id: 'lead',
          width: MzColumnWidth.fixed(60),
          pin: MzColumnPin.leading,
        ),
        for (var i = 0; i < 365; i++)
          MzColumn(id: 'c$i', width: MzColumnWidth.fixed(i == 10 ? 0 : 100)),
        const MzColumn(
          id: 'trail',
          width: MzColumnWidth.fixed(60),
          pin: MzColumnPin.trailing,
        ),
      ];
      final sol = MzColumnPlan(many).solve(500);
      // Steady-state intra-column scroll returns the exact same cached List.
      final w1 = sol.windowAt(
        scroll: 5000,
        leadingScrollAreaScroll: 0,
        trailingScrollAreaScroll: 0,
        cacheExtent: 50,
      );
      final w2 = sol.windowAt(
        scroll: 5010,
        leadingScrollAreaScroll: 0,
        trailingScrollAreaScroll: 0,
        cacheExtent: 50,
      );
      expect(identical(w1, w2), isTrue);
      expect(w1, contains('lead'));
      expect(w1, contains('trail'));
      expect(w1, contains('c51'));
      // NaN scroll does not crash and behaves like 0.
      expect(
        sol.windowAt(
          scroll: double.nan,
          leadingScrollAreaScroll: 0,
          trailingScrollAreaScroll: 0,
          cacheExtent: 0,
        ),
        isNotEmpty,
      );

      // Infinite viewportWidth resolves all columns cleanly.
      final inf = MzColumnPlan(const [
        MzColumn(
          id: 'l',
          width: MzColumnWidth.fixed(50),
          pin: MzColumnPin.leading,
        ),
        MzColumn(id: 'b', width: MzColumnWidth.fixed(100)),
        MzColumn(
          id: 't',
          width: MzColumnWidth.fixed(50),
          pin: MzColumnPin.trailing,
        ),
      ]).solve(double.infinity);
      expect(inf.viewportWidth, double.infinity);
      expect(
        inf.windowAt(
          scroll: 0,
          leadingScrollAreaScroll: 0,
          trailingScrollAreaScroll: 0,
          cacheExtent: 0,
        ),
        ['l', 'b', 't'],
      );

      // Trailing pin budget minimization.
      final trailBudget = MzColumnPlan(
        const [
          MzColumn(id: 'b', width: MzColumnWidth.fixed(200)),
          MzColumn(
            id: 't1',
            width: MzColumnWidth.fixed(120),
            pin: MzColumnPin.trailing,
            actions: {MzColumnAction.minimize},
          ),
          MzColumn(
            id: 't2',
            width: MzColumnWidth.fixed(120),
            pin: MzColumnPin.trailing,
            actions: {MzColumnAction.minimize},
          ),
        ],
        pinning: const MzTablePinning(
          budget: MzPinBudget(
            maxTrailing: MzPinExtent.pixels(180),
            minimizeFirst: true,
          ),
        ),
      ).solve(500);
      expect(trailBudget.budgetMinimizedIds, isNotEmpty);

      // Trailing pin minimized first, then released when still over budget.
      final trailRelease = MzColumnPlan(
        const [
          MzColumn(id: 'b', width: MzColumnWidth.fixed(200)),
          MzColumn(
            id: 't1',
            width: MzColumnWidth.fixed(120),
            pin: MzColumnPin.trailing,
            actions: {MzColumnAction.minimize},
          ),
          MzColumn(
            id: 't2',
            width: MzColumnWidth.fixed(120),
            pin: MzColumnPin.trailing,
            actions: {MzColumnAction.minimize},
          ),
        ],
        pinning: const MzTablePinning(
          budget: MzPinBudget(
            maxTrailing: MzPinExtent.pixels(50),
            minimizeFirst: true,
          ),
        ),
      ).solve(500);
      expect(trailRelease.bodyIds, contains('t1'));

      // Minimized and previewed fraction columns released to body keep width.
      final minFrac = MzColumnPlan(
        const [
          MzColumn(
            id: 'l',
            width: MzColumnWidth.fraction(0.4),
            pin: MzColumnPin.leading,
            minimized: true,
          ),
          MzColumn(id: 'b', width: MzColumnWidth.fixed(200)),
        ],
        pinning: const MzTablePinning(
          budget: MzPinBudget(
            maxLeading: MzPinExtent.pixels(10),
            keepOutermost: false,
          ),
        ),
      ).solve(400);
      expect(minFrac.bodyIds, contains('l'));
      expect(minFrac.widthById['l'], 44);

      final prev = ValueNotifier<MzColumnPreview?>(
        const MzColumnPreview(widths: {'l': 80}),
      );
      addTearDown(prev.dispose);
      final prevFrac = MzColumnPlan.previewed(
        const [
          MzColumn(
            id: 'l',
            width: MzColumnWidth.fraction(0.4),
            pin: MzColumnPin.leading,
          ),
          MzColumn(id: 'b', width: MzColumnWidth.fixed(200)),
        ],
        pinning: const MzTablePinning(
          budget: MzPinBudget(
            maxLeading: MzPinExtent.pixels(10),
            keepOutermost: false,
          ),
        ),
        preview: prev,
      ).solve(400);
      expect(prevFrac.bodyIds, contains('l'));
      expect(prevFrac.widthById['l'], 80);

      // Distinct non-zero cacheExtents populate and hit the alternate memo.
      final alt1 = prevFrac.windowAt(
        scroll: 0,
        leadingScrollAreaScroll: 0,
        trailingScrollAreaScroll: 0,
        cacheExtent: 50,
      );
      final alt2 = prevFrac.windowAt(
        scroll: 0,
        leadingScrollAreaScroll: 0,
        trailingScrollAreaScroll: 0,
        cacheExtent: 120,
      );
      final alt2Again = prevFrac.windowAt(
        scroll: 0,
        leadingScrollAreaScroll: 0,
        trailingScrollAreaScroll: 0,
        cacheExtent: 120,
      );
      expect(alt1, isNotEmpty);
      expect(alt2Again, same(alt2));
    },
  );

  test(
    'columnAt resolves overlapping trailing pin over leading pin without list '
    'spread and stuckWidths memoizes by scroll offset',
    () {
      // Overlapping pins: leading=120 + trailing=120 in a 200px viewport so
      // x in [80, 120) is covered by both; trailing wins (reverse paint order).
      final overlap = MzColumnPlan(const [
        MzColumn(
          id: 'lead',
          width: MzColumnWidth.fixed(120),
          pin: MzColumnPin.leading,
        ),
        MzColumn(
          id: 'trail',
          width: MzColumnWidth.fixed(120),
          pin: MzColumnPin.trailing,
        ),
      ]).solve(200);
      expect(overlap.columnAt(10), 'lead');
      expect(overlap.columnAt(100), 'trail');
      expect(overlap.columnAt(180), 'trail');
      expect(overlap.stuckWidths(0), (0.0, 0.0));

      // Scrolled-past columns: stuckWidths memoizes identical scroll queries
      // and updates immediately when scroll changes.
      final sticky = MzColumnPlan(const [
        MzColumn(
          id: 'spL',
          width: MzColumnWidth.fixed(80),
          pin: MzColumnPin.leadingWhenScrolledPast,
        ),
        MzColumn(id: 'b0', width: MzColumnWidth.fixed(200)),
        MzColumn(id: 'b1', width: MzColumnWidth.fixed(200)),
        MzColumn(
          id: 'spT',
          width: MzColumnWidth.fixed(70),
          pin: MzColumnPin.trailingWhenScrolledPast,
        ),
      ]).solve(260);
      expect(sticky.stuckWidths(0), (0.0, 70.0));
      expect(sticky.stuckWidths(0), (0.0, 70.0));
      expect(sticky.stuckWidths(120), (80.0, 70.0));
      expect(sticky.stuckWidths(120), (80.0, 70.0));
      expect(sticky.stuckWidths(290), (80.0, 0.0));
    },
  );
}
