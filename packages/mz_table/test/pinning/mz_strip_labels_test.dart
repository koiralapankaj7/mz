import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoApp, CupertinoTheme, CupertinoThemeData;
import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/columns/mz_column.dart' show mzLeavesOf;
import 'package:mz_table/src/pinning/mz_strip_labels.dart';

import '../support/semantics.dart';
import '../support/table_harness.dart';

void main() {
  _run0(); // mz_strip_labels
  _run1(); // mz_strip_labels_a11y
  _run2(); // mz_strip_labels_collapsed_body
}

// ---- pinning/mz_strip_labels_test.dart ----
// The minimized columns' side labels (pinning/mz_strip_labels.dart): each
// strip shows its column's label on its side from its top, over the
// header strip's marker as legacy did, in one paint-only box over the rows
// that follows a sideways scroll by repainting; a tap on the label reaches
// the strip's row, which opens the column. Ported from
// test/legacy/pinning/mz_minimized_strips_cascade_test.dart ("shrinks the
// column and shows its label on its side").

MzColumn _column(String id, {bool minimized = false}) => MzColumn(
  id: id,
  title: 'Col $id',
  width: const MzColumnWidth.fixed(150),
  text: (i) => '$id$i',
  minimized: minimized,
);

class _App {
  List<MzColumnNode> columns = [
    _column('a'),
    _column('b'),
    for (var i = 0; i < 6; i++) _column('c$i'),
  ];
  final events = <MzColumnHidingChange>[];

  Widget build({ScrollController? horizontal}) => StatefulBuilder(
    builder: (context, setState) => MzTable.builder(
      rowCount: 10,
      columns: columns,
      horizontalDetails: ScrollableDetails.horizontal(controller: horizontal),
      columnHiding: MzColumnHiding(
        onChanged: (change) {
          events.add(change);
          setState(() => columns = change.applyTo(columns));
        },
      ),
    ),
  );

  void minimize(String id) =>
      columns = MzColumnMinimizeChange([id], minimized: true).applyTo(columns);
}

RenderMzStripLabels? _labels(WidgetTester tester) =>
    switch (find.byType(MzStripLabels).evaluate()) {
      final found when found.isEmpty => null,
      final found => found.single.renderObject! as RenderMzStripLabels,
    };

void _run0() {
  testWidgets('a minimized column shows its label on its side', (tester) async {
    final app = _App();
    await pumpTable(tester, app.build());
    expect(find.byType(MzStripLabels), findsNothing);

    app.minimize('b');
    await pumpTable(tester, app.build());
    final labels = _labels(tester)!;
    // b is a strip after a, at the minimized extent.
    expect(labels.strips, [('Col b', 150.0, 194.0)]);
    // The label reads down the strip, a quarter turn from its line.
    expect(labels, paints..rotate(angle: 1.5707963267948966));
    // Its cells paint nothing; the app keeps the width it comes back to.
    expect(columnTexts(tester, 'b').whereType<String>(), isEmpty);
    expect((app.columns[1] as MzColumn).width, const MzColumnWidth.fixed(150));
  });

  testWidgets('the strip covers its header marker, the label at its top', (
    tester,
  ) async {
    // Legacy laid the strip (its fill, its label 8 from the top) over the
    // header's restore marker, leaving the column line at its end.
    final app = _App()..minimize('b');
    await pumpTable(
      tester,
      app.build(),
      theme: const MzTableThemeData(
        dataRowHeight: 30,
        pinTheme: MzTablePinThemeData(minimizedFill: Color(0xFFDDE3EA)),
        border: MzTableBorder(column: BorderSide(width: 2)),
      ),
    );
    final labels = _labels(tester)!;
    expect(
      labels,
      paints
        ..rect(
          rect: Rect.fromLTWH(150, 0, 42, labels.top),
          color: const Color(0xFFDDE3EA),
        )
        ..rotate(angle: 1.5707963267948966),
    );
    expect(labels.top, greaterThan(8));
  });

  testWidgets('a sideways scroll repaints the labels where the strips go', (
    tester,
  ) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final app = _App()..minimize('b');
    await pumpTable(tester, app.build(horizontal: scroll));
    final labels = _labels(tester)!;
    scroll.jumpTo(100);
    expect(labels.debugNeedsPaint, isTrue);
    expect(labels.debugNeedsLayout, isFalse);
    await tester.pump();
    expect(labels.strips, [('Col b', 50.0, 94.0)]);
    scroll.jumpTo(250);
    await tester.pump();
    // Scrolled out of the body.
    expect(labels.strips, isEmpty);
  });

  testWidgets('a font change lays the labels out again, as '
      'RenderParagraph does (audit 2, H2 sibling)', (tester) async {
    final app = _App()..minimize('b');
    await pumpTable(tester, app.build());
    Object? drawn() {
      Object? paragraph;
      expect(
        _labels(tester),
        paints..something((method, arguments) {
          if (method != #drawParagraph) return false;
          paragraph = arguments.first;
          return true;
        }),
      );
      return paragraph;
    }

    final before = drawn();
    // A web font finishing its download.
    await tester.binding.handleSystemMessage(const {'type': 'fontsChange'});
    await tester.pump();
    expect(identical(drawn(), before), isFalse);
  });

  testWidgets('a tap on the label opens its column', (tester) async {
    final app = _App()..minimize('b');
    await pumpTable(tester, app.build());
    // Below the header (30) and the label's top inset.
    await tester.tapAt(const Offset(172, 80));
    await tester.pump();
    expect(app.events.single, isA<MzColumnMinimizeChange>());
    expect((app.columns[1] as MzColumn).minimized, isFalse);
    expect(find.byType(MzStripLabels), findsNothing);
  });

  testWidgets('right to left, the strip is at its mirrored place', (
    tester,
  ) async {
    final app = _App()..minimize('b');
    await pumpTable(tester, app.build(), direction: TextDirection.rtl);
    expect(_labels(tester)!.strips, [('Col b', 150.0, 194.0)]);
  });
}

// ---- pinning/mz_strip_labels_test.dart ----
// The names the minimized columns' strips say (pinning/mz_strip_labels
// .dart, mz_collapsed_body.dart), ported from the audit cases of
// test/legacy/core/mz_table_semantics_access_more_test.dart (A6-A11Y-1,
// -2, -3, -6) and test/legacy/selection/mz_checkbox_column_title_test.dart:
// a column is never named by its raw id in what people hear or see, each
// minimized header strip names its column, and a cell's semantics index
// agrees with its "column n" hint.
//
// Each case failed in legacy and is skipped there with its finding (brief:
// "unassigned audit-6 findings, skipped tests"). The new table fixes them
// (st11): one name per column, `MzColumn.labelOr`, at every place that
// names one, and the strips' names in the surface's text color.

List<SemanticsNode> _all(WidgetTester tester) {
  final out = <SemanticsNode>[];
  bool visit(SemanticsNode n) {
    out.add(n);
    n.visitChildren(visit);
    return true;
  }

  visit(tester.semantics.find(find.byType(Scaffold)));
  return out;
}

void _run1() {
  testWidgets('A6-A11Y-1: a minimized untitled column is not named by its id', (
    tester,
  ) async {
    await withSemantics(tester, () async {
      await pumpTable(
        tester,
        MzTable.builder(
          rowCount: people.length,
          columns: [
            personColumn('name'),
            MzColumn(
              id: 'col_7',
              width: const MzColumnWidth.fixed(100),
              headerBuilder: (context) => const Icon(Icons.star),
              text: (i) => '${people[i].age}',
              minimized: true,
              actions: const {MzColumnAction.minimize, MzColumnAction.menu},
            ),
          ],
        ),
      );
      final spoken = [
        for (final n in _all(tester)) ...[n.label, n.hint],
      ].where((s) => s.contains('col_7')).toList();
      expect(find.text('col_7'), findsNothing, reason: 'painted strip label');
      expect(spoken, isEmpty);
    });
  });

  testWidgets('A6-A11Y-2: each minimized header strip names its column', (
    tester,
  ) async {
    await withSemantics(tester, () async {
      await pumpTable(
        tester,
        MzTable.builder(
          rowCount: people.length,
          columns: [
            personColumn('name').copyWith(minimized: true),
            personColumn('city').copyWith(minimized: true),
            personColumn('age'),
          ],
        ),
      );
      final labels = [
        for (final n in _all(tester))
          if (n.getSemanticsData().flagsCollection.isButton &&
              '${n.label} ${n.hint}'.contains('Restore'))
            '${n.label}|${n.hint}',
      ];
      expect(labels, hasLength(2));
      expect(labels.toSet().length, labels.length, reason: 'all distinct');
    });
  });

  testWidgets('A6-A11Y-6: a cell index agrees with its "column n" hint', (
    tester,
  ) async {
    await withSemantics(tester, () async {
      await pumpTable(
        tester,
        MzTable.builder(
          rowCount: 2,
          columns: [
            personColumn('name'),
            personColumn('age').copyWith(pin: MzColumnPin.trailing),
            personColumn('city'),
          ],
        ),
      );
      await tester.pump();
      final wrong = <String>[];
      var cells = 0;
      for (final n in _all(tester)) {
        final m = RegExp(r'column (\d+) of').firstMatch(n.hint);
        if (m == null) continue;
        cells++;
        final column = int.parse(m.group(1)!);
        if (n.indexInParent != column - 1) {
          wrong.add('${n.label}: index ${n.indexInParent}, hint "${n.hint}"');
        }
      }
      expect(cells, 6, reason: 'two rows of three cells say a place');
      expect(wrong, isEmpty);
    });
  });

  testWidgets('an untitled column is never named by its id', (tester) async {
    List<String> naming(String id) {
      final out = <String>[];
      for (final n in _all(tester)) {
        final data = n.getSemanticsData();
        for (final text in [data.label, data.hint, data.tooltip]) {
          if (text.contains(id)) out.add(text);
        }
      }
      for (final text in tester.widgetList<Text>(find.byType(Text))) {
        if ((text.data ?? '').contains(id)) out.add('painted ${text.data}');
      }
      return out;
    }

    final grouped = ValueNotifier<List<Object>>(const []);
    addTearDown(grouped.dispose);
    final minimized = ValueNotifier(false);
    addTearDown(minimized.dispose);
    await withSemantics(tester, () async {
      await pumpTable(
        tester,
        ListenableBuilder(
          listenable: Listenable.merge([grouped, minimized]),
          builder: (context, _) {
            final grouping = MzTableGrouping(
              groupedColumns: grouped.value,
              onGroupingChanged: (change) => grouped.value = change.columnIds,
            );
            final columns = [
              personColumn('name'),
              MzColumn(
                id: 'col_7',
                width: const MzColumnWidth.fixed(100),
                headerBuilder: (context) => const Icon(Icons.star),
                text: (i) => '${people[i].age}',
                minimized: minimized.value,
                actions: const {MzColumnAction.minimize, MzColumnAction.menu},
              ),
            ];
            return Column(
              children: [
                MzTableGroupPanel(columns: columns, grouping: grouping),
                Expanded(
                  child: MzTable.builder(
                    rowCount: people.length,
                    columns: columns,
                    columnMenu: const MzColumnMenu(),
                    grouping: grouping,
                  ),
                ),
              ],
            );
          },
        ),
      );
      // The column menu.
      await tester.tap(find.byIcon(Icons.star), buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      expect(find.text('Group by Untitled column'), findsOneWidget);
      expect(naming('col_7'), isEmpty);
      await tester.tap(find.text('Group by Untitled column'));
      await tester.pumpAndSettle();
      // The group chip.
      expect(grouped.value, ['col_7']);
      expect(find.text('Untitled column'), findsWidgets);
      expect(naming('col_7'), isEmpty);
      // The minimized column's strips, in the header and below it.
      minimized.value = true;
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Untitled column'), findsWidgets);
      expect(naming('col_7'), isEmpty);
    });
  });

  testWidgets(
    'A6-A11Y-3: Cupertino light: a minimized strip label reads at 4.5:1',
    (tester) async {
      double contrast(Color a, Color b) {
        final la = a.computeLuminance();
        final lb = b.computeLuminance();
        return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
      }

      late BuildContext context;
      await tester.pumpWidget(
        CupertinoApp(
          theme: const CupertinoThemeData(brightness: Brightness.light),
          localizationsDelegates: const [
            MzTableLocalizations.delegate,
            DefaultWidgetsLocalizations.delegate,
          ],
          home: Builder(
            builder: (c) {
              context = c;
              return MzTable.builder(
                rowCount: people.length,
                columns: [
                  personColumn('name'),
                  personColumn('city').copyWith(minimized: true),
                ],
              );
            },
          ),
        ),
      );
      // The style the strips paint their names in.
      final strips = tester.renderObject<RenderMzStripLabels>(
        find.byType(MzStripLabels),
      );
      expect(strips.strips.map((s) => s.$1), ['City']);
      final color = strips.style.color ?? const Color(0xff000000);
      final surface = CupertinoTheme.of(context).scaffoldBackgroundColor;
      expect(
        contrast(Color.alphaBlend(color, surface), surface),
        greaterThanOrEqualTo(4.5),
      );
    },
  );
}

// ---- pinning/mz_strip_labels_test.dart ----
// The collapsed body (pinning/mz_collapsed_body.dart): under
// MzPinBudget.collapsibleBody a chained resize (MzResizeBehavior.chain)
// grows the pinned columns past minBody; the body keeps the width the
// drag leaves it (its floor, which each MzColumnResizeEnd reports and the
// app keeps in its MzPinBudget.bodyFloor) and, squeezed to a
// strip, shows as one strip with a restore arrow and its first column's
// label; a tap (or a screen reader's) opens it back to minBody: an
// MzColumnResizeEnd for MzColumnResizeReason.restore of the column at the
// body's edge. Legacy: lib/src/legacy/pinning/mz_minimized_strips.dart
// (MzCollapsedBody) and MzTableColumns.restoreBodyMoves.

MzColumn _pinned(String id, double width) => MzColumn(
  id: id,
  title: id,
  width: MzColumnWidth.resizable(width, minExtent: 80, maxExtent: 600),
  pin: MzColumnPin.leading,
  text: (i) => '$id$i',
);

class _App2 {
  List<MzColumnNode> columns = [
    _pinned('a', 150),
    _pinned('b', 100),
    MzColumn(
      id: 'body',
      title: 'Body',
      width: const MzColumnWidth.fixed(400),
      text: (i) => 'body$i',
    ),
  ];
  final ends = <MzColumnResizeEnd>[];
  double? floor;

  Widget build() => StatefulBuilder(
    builder: (context, setState) => MzTable.builder(
      rowCount: 3,
      columns: columns,
      pinning: MzTablePinning(
        budget: MzPinBudget(
          minBody: const MzPinExtent.pixels(300),
          collapsibleBody: true,
          bodyFloor: floor,
        ),
      ),
      columnResizing: MzColumnResizing(
        behavior: MzResizeBehavior.chain,
        onResize: (event) {
          if (event is! MzColumnResizeEnd) return;
          ends.add(event);
          setState(() {
            columns = event.applyTo(columns);
            floor = event.bodyFloor;
          });
        },
      ),
    ),
  );

  double width(String id) =>
      (mzLeavesOf(columns).firstWhere((c) => c.id == id).width
              as MzResizableColumnWidth)
          .initial;
}

RenderMzCollapsedBody _body(WidgetTester tester) =>
    tester.renderObject(find.byType(MzCollapsedBody));

Future<void> _drag(WidgetTester tester, double from, double dx) async {
  final g = await tester.startGesture(
    Offset(from - 3, 15),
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
  testWidgets('a chained drag grows the pins past minBody, down to a '
      'collapsed body; a tap opens it back', (tester) async {
    final app = _App2();
    await pumpTable(tester, app.build(), size: const Size(800, 300));
    expect(_body(tester).collapsed, isFalse);
    // b's edge (250) moves 300: the body keeps the 250 it is left, below
    // its 300 minimum, and nothing is released.
    await _drag(tester, 250, 300);
    expect(app.width('b'), 400);
    var s = solutionOf(tester);
    expect(s.leadingIds, ['a', 'b']);
    expect(800 - s.leadingPinnedWidth, 250);
    expect(app.ends.last.bodyFloor, 250);
    expect(_body(tester).collapsed, isFalse);
    // On to a strip: b to its 600 maximum, then a, the body down to 44.
    await _drag(tester, 550, 400);
    s = solutionOf(tester);
    expect(800 - s.leadingPinnedWidth, 44);
    expect(app.ends.last.bodyFloor, 44);
    expect(_body(tester).collapsed, isTrue);
    expect(find.text('Body'), findsWidgets);
    // A screen reader hears it as a button named after its first column.
    final handle = tester.ensureSemantics();
    expect(
      tester.getSemantics(
        find.descendant(
          of: find.byType(MzCollapsedBody),
          matching: find.byType(GestureDetector),
        ),
      ),
      matchesSemantics(
        isButton: true,
        hasTapAction: true,
        label: 'Body',
        hint: 'Restore column',
      ),
    );
    handle.dispose();
    // A tap opens it back to minBody from the column at its edge.
    await tester.tapAt(const Offset(800 - 22, 100));
    await tester.pump();
    expect(app.ends.last.reason, MzColumnResizeReason.restore);
    expect(app.ends.last.columnId, 'b');
    expect(app.ends.last.bodyFloor, isNull);
    await tester.pumpAndSettle();
    s = solutionOf(tester);
    expect(800 - s.leadingPinnedWidth, 300);
    expect(_body(tester).collapsed, isFalse);
  });

  testWidgets('the table keeps no floor: one the app does not keep goes '
      'with the drag', (tester) async {
    var columns = _App2().columns;
    final ends = <MzColumnResizeEnd>[];
    await pumpTable(
      tester,
      StatefulBuilder(
        builder: (context, setState) => MzTable.builder(
          rowCount: 3,
          columns: columns,
          pinning: const MzTablePinning(
            budget: MzPinBudget(
              minBody: MzPinExtent.pixels(300),
              collapsibleBody: true,
            ),
          ),
          columnResizing: MzColumnResizing(
            behavior: MzResizeBehavior.chain,
            onResize: (event) {
              if (event is! MzColumnResizeEnd) return;
              ends.add(event);
              setState(() => columns = event.applyTo(columns));
            },
          ),
        ),
      ),
      size: const Size(800, 300),
    );
    await _drag(tester, 250, 300);
    expect(ends.last.bodyFloor, 250);
    await tester.pumpAndSettle();
    // The budget keeps minBody: the pins over it go.
    expect(800 - solutionOf(tester).leadingPinnedWidth, greaterThan(250));
  });

  testWidgets('a resize off the pinned sides keeps the floor', (tester) async {
    final app = _App2();
    app.columns = [
      ...app.columns.take(2),
      MzColumn(
        id: 'body',
        title: 'Body',
        width: const MzColumnWidth.resizable(200, minExtent: 80),
        text: (i) => 'body$i',
      ),
      MzColumn(
        id: 'more',
        title: 'More',
        width: const MzColumnWidth.fixed(400),
        text: (i) => 'more$i',
      ),
    ];
    await pumpTable(tester, app.build(), size: const Size(800, 300));
    await _drag(tester, 250, 300);
    expect(app.ends.last.bodyFloor, 250);
    await tester.pumpAndSettle();
    // The body column's edge, past the pins at 550.
    await _drag(tester, 750, -40);
    expect(app.ends.last.columnId, 'body');
    expect(app.ends.last.bodyFloor, 250);
    expect(800 - solutionOf(tester).leadingPinnedWidth, 250);
  });

  testWidgets('right to left, the strip sits at the body', (tester) async {
    final app = _App2();
    await pumpTable(
      tester,
      app.build(),
      size: const Size(800, 300),
      direction: TextDirection.rtl,
    );
    // b's edge is at 800 - 250 and moves left.
    await _drag(tester, 800 - 250 + 6, -700);
    expect(_body(tester).collapsed, isTrue);
    // The body is at the left, past the pins on the right.
    final strip = tester.getRect(
      find.descendant(
        of: find.byType(MzCollapsedBody),
        matching: find.byType(ColoredBox),
      ),
    );
    expect(strip.topLeft, Offset.zero);
    expect(strip.width, 44);
  });

  testWidgets(
    'minimized column in leadingScrollArea clips in place when scrolled and '
    'swapping horizontal controller detaches old offset',
    (tester) async {
      final area1 = ScrollController();
      final area2 = ScrollController();
      addTearDown(area1.dispose);
      addTearDown(area2.dispose);
      final columns = [
        MzColumn(
          id: 'ls0',
          title: 'Area Zero',
          width: const MzColumnWidth.fixed(100),
          pin: MzColumnPin.leadingScrollArea,
          text: (i) => 'z$i',
        ),
        MzColumn(
          id: 'ls1',
          title: 'Area One',
          width: const MzColumnWidth.fixed(100),
          pin: MzColumnPin.leadingScrollArea,
          minimized: true,
          text: (i) => 'o$i',
        ),
        MzColumn(
          id: 'body',
          title: 'Body',
          width: const MzColumnWidth.fixed(300),
          text: (i) => 'b$i',
        ),
      ];
      final plan = MzColumnPlan(
        columns,
        pinning: const MzTablePinning(leadingExtent: MzPinExtent.pixels(120)),
      );
      final body1 = ScrollController();
      final body2 = ScrollController();
      addTearDown(body1.dispose);
      addTearDown(body2.dispose);

      Widget build(
        ScrollController bodyCtrl,
        ScrollController areaCtrl,
      ) => MzTable(
        columns: columns,
        delegate: const MzTableBuilderDelegate(rowCount: 3),
        pinning: const MzTablePinning(leadingExtent: MzPinExtent.pixels(120)),
        horizontalDetails: ScrollableDetails.horizontal(controller: bodyCtrl),
        leadingAreaDetails: ScrollableDetails.horizontal(controller: areaCtrl),
      );

      await pumpTable(tester, build(body1, area1), size: const Size(500, 300));
      // Scroll area halfway across the minimized column (ls0=100, ls1=44 ->
      // total 144, cap 120, maxScroll 24).
      area1.jumpTo(12);
      await tester.pump();
      expect(
        find.byType(MzStripLabels),
        paints..clipRect(rect: const Rect.fromLTWH(88, 0, 32, 120)),
      );

      // Swap horizontal controllers to exercise detach/attach in updateRenderObject.
      await pumpTable(tester, build(body2, area2), size: const Size(500, 300));
      expect(tester.takeException(), isNull);

      // Exercise RenderMzCollapsedBody getters, textDirection setter,
      // computeDryLayout, and debugFillProperties.
      final collapsed = RenderMzCollapsedBody(
        plan: plan,
        textDirection: TextDirection.ltr,
      );
      addTearDown(collapsed.dispose);
      expect(collapsed.plan, same(plan));
      expect(collapsed.textDirection, TextDirection.ltr);
      collapsed.textDirection = TextDirection.rtl;
      expect(collapsed.textDirection, TextDirection.rtl);
      expect(
        collapsed.computeDryLayout(
          const BoxConstraints.tightFor(width: 200, height: 100),
        ),
        const Size(200, 100),
      );
      expect(collapsed.hitTestSelf(Offset.zero), isFalse);
      expect(collapsed.toStringDeep(), contains('RenderMzCollapsedBody'));
    },
  );
}
