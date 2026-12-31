// Column hiding of the new table (MzSliverTable.columnHiding): a tap on a
// minimized column's strip (its header marker or its cells) reports the
// column open; the app keeps the columns (applyTo) and a visibility it
// sets is never reported; a strip is a button for screen readers and its
// header says "Restore column"; a strip the pin budget made opens as
// screen state. Ported from
// test/legacy/columns/mz_column_hiding_events_test.dart,
// test/legacy/pinning/mz_minimized_strips_taps_test.dart and
// test/legacy/pinning/mz_minimized_strips_semantics_test.dart.

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';

import '../support/semantics.dart';
import '../support/table_harness.dart';

/// The app: it keeps the columns and applies each change it hears when
/// [apply].
class _App {
  _App(this.columns, {this.apply = true});

  final bool apply;
  final events = <MzColumnHidingChange>[];
  final taps = <String>[];
  List<MzColumnNode> columns;

  bool minimized(Object id) =>
      mzLeaves(columns).firstWhere((c) => c.id == id).minimized;

  Widget build({ScrollController? horizontal, MzTablePinning? pinning}) =>
      StatefulBuilder(
        builder: (context, setState) => MzTable.builder(
          rowCount: 10,
          rowKey: (i) => i,
          columns: columns,
          pinning: pinning,
          horizontalDetails: horizontal == null
              ? null
              : ScrollableDetails.horizontal(controller: horizontal),
          gestures: MzTableGestures(
            onCellTap: (cell) {
              taps.add('${cell.column}${cell.index}');
              return .forwarded;
            },
          ),
          columnHiding: MzColumnHiding(
            onChanged: (change) {
              events.add(change);
              if (apply) setState(() => columns = change.applyTo(columns));
            },
          ),
        ),
      );
}

List<MzColumn> mzLeaves(List<MzColumnNode> nodes) => [
  for (final node in nodes)
    ...switch (node) {
      MzColumn() => [node],
      MzColumnGroup(:final children) => mzLeaves(children),
    },
];

MzColumn _column(String id, {MzColumnPin? pin, bool minimized = false}) =>
    MzColumn(
      id: id,
      title: 'Column $id',
      width: const MzColumnWidth.fixed(100),
      pin: pin ?? MzColumnPin.none,
      text: (i) => '$id$i',
      minimized: minimized,
    );

void main() {
  testWidgets("a tap on the strip's header reports the column open; the "
      'app keeps it', (tester) async {
    final app = _App([
      _column('a'),
      _column('b', minimized: true),
      _column('c'),
    ]);
    await pumpTable(tester, app.build());
    final strip = cellRect(tester, headerRow(), 'b')!;
    expect(strip.width, 44, reason: 'the strip is the minimized extent');
    await tester.tapAt(strip.center);
    await tester.pumpAndSettle();
    expect(app.events, [
      const MzColumnMinimizeChange(['b'], minimized: false),
    ]);
    expect(app.minimized('b'), isFalse);
    expect(cellRect(tester, headerRow(), 'b')!.width, 100);
  });

  testWidgets('a tap on a strip the app does not apply keeps the strip', (
    tester,
  ) async {
    final app = _App([
      _column('a'),
      _column('b', minimized: true),
    ], apply: false);
    await pumpTable(tester, app.build());
    await tester.tapAt(cellRect(tester, dataRow(2), 'b')!.center);
    await tester.pumpAndSettle();
    expect(app.events, [
      const MzColumnMinimizeChange(['b'], minimized: false),
    ]);
    expect(app.taps, isEmpty, reason: 'the strip takes the tap');
    expect(cellRect(tester, headerRow(), 'b')!.width, 44);
  });

  testWidgets('a visibility the app sets is never reported', (tester) async {
    final app = _App([_column('a'), _column('b'), _column('c')]);
    await pumpTable(tester, app.build());
    app.columns = const MzColumnMinimizeChange(['a'], minimized: true).applyTo(
      const MzColumnVisibilityChange([
        'c',
      ], visible: false).applyTo(app.columns),
    );
    await pumpTable(tester, app.build());
    expect(cellRect(tester, headerRow(), 'c'), isNull);
    expect(cellRect(tester, headerRow(), 'a')!.width, 44);
    app.columns = const MzColumnMinimizeChange([
      'a',
    ], minimized: false).applyTo(app.columns);
    await pumpTable(tester, app.build());
    await tester.pumpAndSettle();
    expect(app.events, isEmpty);
  });

  test('applyTo hides, shows, minimizes and opens; the rest stays', () {
    final columns = <MzColumnNode>[
      const MzColumn(id: 'a'),
      const MzColumnGroup(
        id: 'g',
        children: [
          MzColumn(id: 'b'),
          MzColumn(id: 'c'),
        ],
      ),
    ];
    final hidden = const MzColumnVisibilityChange([
      'b',
    ], visible: false).applyTo(columns);
    expect(mzLeaves(hidden).map((c) => c.hidden), [false, true, false]);
    expect(hidden[0], same(columns[0]));
    expect(
      mzLeaves(
        const MzColumnVisibilityChange(['b'], visible: true).applyTo(hidden),
      ).map((c) => c.hidden),
      [false, false, false],
    );
    final minimized = const MzColumnMinimizeChange([
      'a',
      'c',
    ], minimized: true).applyTo(columns);
    expect(mzLeaves(minimized).map((c) => c.minimized), [true, false, true]);
    // A change that changes nothing keeps every node.
    final same_ = const MzColumnMinimizeChange([
      'b',
    ], minimized: false).applyTo(columns);
    expect(same_[1], same(columns[1]));
  });

  // A body column's strip scrolled partly under a pinned column, or under a
  // scrolled-past one stuck at the body's edge, opens its column only where
  // the body shows it, as the rows clip its cells.
  for (final scrolledPast in [false, true]) {
    for (final rtl in [false, true]) {
      testWidgets('a strip partly under a '
          '${scrolledPast ? 'stuck scrolled-past' : 'pinned'}'
          ' column leaves that column its taps (${rtl ? 'rtl' : 'ltr'})', (
        tester,
      ) async {
        final horizontal = ScrollController();
        addTearDown(horizontal.dispose);
        final app = _App([
          if (scrolledPast) ...[
            _column('a'),
            _column('p', pin: MzColumnPin.leadingWhenScrolledPast),
          ] else ...[
            _column('p', pin: MzColumnPin.leading),
            _column('a'),
          ],
          _column('b', minimized: true),
          _column('c'),
          _column('d'),
          _column('e'),
        ]);
        await pumpApp(
          tester,
          Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              height: 300,
              child: MzTableTheme.merge(
                data: const MzTableThemeData(dataRowHeight: 40),
                child: app.build(horizontal: horizontal),
              ),
            ),
          ),
          direction: rtl ? TextDirection.rtl : TextDirection.ltr,
        );
        // b's 44 px strip spans 80..124 from the start edge; p covers
        // 0..100 of it.
        horizontal.jumpTo(120);
        await tester.pump();
        final table = tester.getRect(find.byType(MzTable));
        double x(double logical) =>
            rtl ? table.right - logical : table.left + logical;
        final y = tester.getRect(dataRow(3)).center.dy;
        // Row 3: p's cell, over b's hidden part.
        await tester.tapAt(Offset(x(90), y), kind: PointerDeviceKind.mouse);
        await tester.pumpAndSettle();
        expect(app.taps, ['p3']);
        expect(app.minimized('b'), isTrue);
        // The part the body shows opens b.
        await tester.tapAt(Offset(x(110), y), kind: PointerDeviceKind.mouse);
        await tester.pumpAndSettle();
        expect(app.minimized('b'), isFalse);
        expect(app.taps, ['p3']);
      });
    }
  }

  testWidgets('a minimized column strip is a button for screen readers', (
    tester,
  ) async {
    await withSemantics(tester, () async {
      final app = _App([_column('a'), _column('b', minimized: true)]);
      await pumpTable(tester, app.build());
      await tester.pumpAndSettle();
      final node = tester.getSemantics(
        find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.label == 'Column b',
        ),
      );
      expect(node.flagsCollection.isButton, isTrue);
      expect(node.hint, 'Restore column');
      tester.semantics.tap(
        find.semantics.byPredicate(
          (n) =>
              n.label == 'Column b' &&
              n.getSemanticsData().flagsCollection.isButton,
        ),
      );
      await tester.pump();
      expect(app.events, [
        const MzColumnMinimizeChange(['b'], minimized: false),
      ]);
    });
  });

  testWidgets("the strip's header says Restore column under the mouse", (
    tester,
  ) async {
    final app = _App([
      _column('a').copyWith(headerTooltip: 'About a'),
      _column('b', minimized: true).copyWith(headerTooltip: 'About b'),
    ]);
    await pumpTable(tester, app.build());
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(cellRect(tester, headerRow(), 'b')!.center);
    await tester.pumpAndSettle();
    expect(find.text('Restore column'), findsOneWidget);
    expect(find.text('About b'), findsNothing);
    await mouse.moveTo(cellRect(tester, headerRow(), 'a')!.center);
    await tester.pumpAndSettle();
    expect(find.text('About a'), findsOneWidget);
  });

  testWidgets('a strip the pin budget made opens as screen state', (
    tester,
  ) async {
    MzColumn pinned(String id) => MzColumn(
      id: id,
      title: 'Column $id',
      width: const MzColumnWidth.fixed(150),
      pin: MzColumnPin.leading,
      actions: const {...MzColumnAction.defaults, MzColumnAction.minimize},
      text: (i) => '$id$i',
    );
    // The outermost pinned column is kept (MzPinBudget.keepOutermost).
    final app = _App([
      pinned('p'),
      pinned('q'),
      pinned('r'),
      _column('a'),
      _column('b'),
    ]);
    await pumpApp(
      tester,
      Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 600,
          height: 300,
          child: app.build(
            pinning: const MzTablePinning(
              budget: MzPinBudget(
                maxLeading: MzPinExtent.pixels(350),
                minimizeFirst: true,
              ),
            ),
          ),
        ),
      ),
    );
    final first = solutionOf(tester).budgetMinimizedIds;
    expect(first, hasLength(1));
    final strip = first.single;
    final other = strip == 'q' ? 'r' : 'q';
    await tester.tapAt(cellRect(tester, headerRow(), strip)!.center);
    await tester.pumpAndSettle();
    // The budget minimizes the other one instead; nothing is reported.
    expect(solutionOf(tester).budgetMinimizedIds, {other});
    expect(app.events, isEmpty);
  });

  testWidgets('a budget strip with no room makes it from the resizable '
      'pinned columns beside it (restore)', (tester) async {
    final ends = <MzColumnResizeEnd>[];
    var columns = <MzColumnNode>[
      MzColumn(
        id: 'p',
        title: 'P',
        width: const MzColumnWidth.resizable(200, minExtent: 50),
        pin: MzColumnPin.leading,
        text: (i) => 'p$i',
      ),
      MzColumn(
        id: 'q',
        title: 'Q',
        width: const MzColumnWidth.fixed(150),
        pin: MzColumnPin.leading,
        actions: const {...MzColumnAction.defaults, MzColumnAction.minimize},
        text: (i) => 'q$i',
      ),
      _column('a'),
      _column('b'),
    ];
    await pumpApp(
      tester,
      Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 600,
          height: 300,
          child: StatefulBuilder(
            builder: (context, setState) => MzTable.builder(
              rowCount: 3,
              columns: columns,
              pinning: const MzTablePinning(
                budget: MzPinBudget(
                  maxLeading: MzPinExtent.pixels(250),
                  minimizeFirst: true,
                ),
              ),
              columnResizing: MzColumnResizing(
                onResize: (event) {
                  if (event is! MzColumnResizeEnd) return;
                  ends.add(event);
                  setState(() => columns = event.applyTo(columns));
                },
              ),
            ),
          ),
        ),
      ),
    );
    expect(solutionOf(tester).budgetMinimizedIds, {'q'});
    await tester.tapAt(cellRect(tester, headerRow(), 'q')!.center);
    await tester.pumpAndSettle();
    expect(ends, hasLength(1));
    expect(ends.single.reason, MzColumnResizeReason.restore);
    expect(ends.single.columnId, 'q');
    expect(ends.single.widths, {'p': 100});
    expect(solutionOf(tester).budgetMinimizedIds, isEmpty);
    expect(solutionOf(tester).widthById['q'], 150);
  });

  test(
    'setVisible respects MzColumnAction.hide and hiding value diagnostics',
    () {
      final changes = <MzColumnHidingChange>[];
      final hiding = MzColumnHiding(onChanged: changes.add);
      final plan = MzColumnPlan(const [
        MzColumn(
          id: 'locked',
          actions: {MzColumnAction.pin, MzColumnAction.minimize},
        ),
        MzColumn(id: 'hiddenLocked', hidden: true, actions: {}),
        MzColumn(id: 'normal'),
      ]);
      // Cannot hide a column lacking MzColumnAction.hide, but CAN show it.
      expect(hiding.setVisible(plan, 'locked', visible: false), isFalse);
      expect(hiding.setVisible(plan, 'hiddenLocked', visible: true), isTrue);
      expect(hiding.setMinimized(plan, 'locked'), isTrue);
      expect(changes, hasLength(2));
      expect(changes[0].hashCode, changes[0].hashCode);
      expect(changes[0].toString(), contains('MzColumnVisibilityChange'));
      expect(changes[1].hashCode, changes[1].hashCode);
      expect(changes[1].toString(), contains('MzColumnMinimizeChange'));
      expect(hiding.toString(), contains('has onChanged'));
    },
  );

  testWidgets(
    'opening a trailing minimized fit column shrinks peers under minBody',
    (tester) async {
      var columns = <MzColumnNode>[
        MzColumn(
          id: 'body',
          title: 'Body',
          width: const MzColumnWidth.fixed(200),
          text: (i) => 'b$i',
        ),
        MzColumn(
          id: 't1',
          title: 'T1',
          pin: MzColumnPin.trailing,
          width: const MzColumnWidth.fit(initial: 160, minExtent: 160),
          actions: const {MzColumnAction.minimize},
          text: (i) => 't1-$i',
        ),
        MzColumn(
          id: 't2',
          title: 'T2',
          pin: MzColumnPin.trailing,
          width: const MzColumnWidth.resizable(200, minExtent: 80),
          actions: const {MzColumnAction.minimize, MzColumnAction.resize},
          text: (i) => 't2-$i',
        ),
      ];
      await pumpTable(
        tester,
        StatefulBuilder(
          builder: (context, setState) => MzTable.builder(
            rowCount: 3,
            columns: columns,
            pinning: const MzTablePinning(
              budget: MzPinBudget(
                minBody: MzPinExtent.pixels(200),
                minimizeFirst: true,
              ),
            ),
            columnResizing: MzColumnResizing(
              onResize: (e) {
                if (e is MzColumnResizeEnd) {
                  setState(() => columns = e.applyTo(columns));
                }
              },
            ),
          ),
        ),
        size: const Size(480, 300),
      );
      expect(solutionOf(tester).budgetMinimizedIds, contains('t1'));
      await tester.tapAt(cellRect(tester, headerRow(), 't1')!.center);
      await tester.pumpAndSettle();
      expect(solutionOf(tester).budgetMinimizedIds, isEmpty);
    },
  );

  testWidgets('opening a second budget-minimized column retains prior opened', (
    tester,
  ) async {
    await pumpTable(
      tester,
      MzTable.builder(
        rowCount: 2,
        columns: [
          for (final id in ['l1', 'l2', 'l3'])
            MzColumn(
              id: id,
              title: id.toUpperCase(),
              pin: MzColumnPin.leading,
              width: const MzColumnWidth.fixed(160),
              actions: const {MzColumnAction.minimize},
              text: (i) => '$id-$i',
            ),
          MzColumn(
            id: 'b',
            title: 'Body',
            width: const MzColumnWidth.fixed(200),
            text: (i) => 'b$i',
          ),
        ],
        pinning: const MzTablePinning(
          budget: MzPinBudget(
            minBody: MzPinExtent.pixels(200),
            minimizeFirst: true,
            keepOutermost: false,
          ),
        ),
      ),
      size: const Size(480, 300),
    );
    expect(solutionOf(tester).budgetMinimizedIds, containsAll(['l2', 'l3']));
    await tester.tapAt(cellRect(tester, headerRow(), 'l3')!.center);
    await tester.pumpAndSettle();
    expect(solutionOf(tester).budgetMinimizedIds, isNot(contains('l3')));
    expect(solutionOf(tester).budgetMinimizedIds, contains('l2'));
    await tester.tapAt(cellRect(tester, headerRow(), 'l2')!.center);
    await tester.pumpAndSettle();
    expect(solutionOf(tester).budgetMinimizedIds, isNot(contains('l2')));
  });
}
