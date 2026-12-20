import 'dart:math';
import 'dart:ui' show Tristate;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/columns/mz_column.dart'
    show mzLeavesOf, mzMapLeaves;
import 'package:mz_table/src/header/mz_header_cell.dart';
import 'package:mz_table/src/rendering/mz_cell_parent_data.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';

import '../support/fuzz_seeds.dart';
import '../support/table_harness.dart';

void main() {
  _run0(); // mz_table_header_fold
  _run1(); // mz_table_header_fuzz
}

// ---- header/mz_table_header_fold_test.dart ----
// MzTableHeader.onFoldChanged: a collapsible column group's band toggle
// (a tap, Enter or Space, a screen reader's tap) reports the group and the
// state the user asked for; the fold is the app's (MzColumnGroup.expanded,
// MzColumnFoldChange.applyTo) and a fold the app sets is never reported.
// Ported from test/legacy/header/mz_table_header_events_test.dart,
// test/legacy/header/mz_header_row_group_toggle_test.dart and
// test/legacy/header/mz_table_header_group_toggle_test.dart.

FinderBase<SemanticsNode> _toggle(String label, Tristate state) =>
    find.semantics.byPredicate((node) {
      final data = node.getSemanticsData();
      return data.label == label &&
          data.flagsCollection.isButton &&
          data.flagsCollection.isExpanded == state;
    });

/// The app: a name, then the collapsible group Place (city, age); it keeps
/// the columns and applies each fold it hears when [apply].
class _App {
  _App({this.apply = true});

  final bool apply;
  final events = <MzColumnFoldChange>[];
  List<MzColumnNode> columns = [
    personColumn('name'),
    MzColumnGroup(
      id: 'place',
      label: 'Place',
      collapsible: true,
      children: [personColumn('city'), personColumn('age')],
    ),
  ];

  bool get placeOpen => (columns[1] as MzColumnGroup).expanded;

  Widget build({MzTableNavigation? navigation}) => StatefulBuilder(
    builder: (context, setState) => MzTable.builder(
      rowCount: people.length,
      columns: columns,
      navigation: navigation,
      header: MzTableHeader(
        onFoldChanged: (change) {
          events.add(change);
          if (apply) setState(() => columns = change.applyTo(columns));
        },
      ),
    ),
  );
}

/// The year group of [_pumpYear]: a closed summary, open quarters.
List<MzColumnNode> _yearColumns() => [
  MzColumn(
    id: 'name',
    title: 'Name',
    width: const MzColumnWidth.resizable(120),
    text: (i) => 'n$i',
  ),
  MzColumnGroup(
    id: 'year',
    label: 'Year',
    collapsible: true,
    children: [
      MzColumn(
        id: 'total',
        title: 'Total',
        width: const MzColumnWidth.resizable(100),
        groupShow: MzColumnGroupShow.closed,
        text: (i) => 't$i',
      ),
      for (final q in ['q1', 'q2'])
        MzColumn(
          id: q,
          title: q.toUpperCase(),
          width: const MzColumnWidth.resizable(100),
          groupShow: MzColumnGroupShow.open,
          text: (i) => '$q$i',
        ),
    ],
  ),
  MzColumn(
    id: 'note',
    title: 'Note',
    width: const MzColumnWidth.resizable(100),
    text: (i) => 'x$i',
  ),
];

/// A table over [_yearColumns] whose app applies each fold and resize
/// End; returns the columns it holds now.
Future<List<MzColumnNode> Function()> _pumpYear(
  WidgetTester tester, {
  MzBandLayout bands = MzBandLayout.levels,
  TextDirection direction = TextDirection.ltr,
}) async {
  var columns = _yearColumns();
  await pumpApp(
    tester,
    MzTableTheme.merge(
      data: MzTableThemeData(
        headerCellTheme: MzTableHeaderCellThemeData(bandLayout: bands),
      ),
      child: StatefulBuilder(
        builder: (context, setState) => MzTable.builder(
          rowCount: 1,
          columns: columns,
          header: MzTableHeader(
            onFoldChanged: (change) =>
                setState(() => columns = change.applyTo(columns)),
          ),
          columnResizing: MzColumnResizing(
            onResize: (event) {
              if (event is! MzColumnResizeEnd) return;
              setState(() => columns = event.applyTo(columns));
            },
          ),
        ),
      ),
    ),
    size: const Size(700, 300),
    direction: direction,
  );
  return () => columns;
}

bool _yearOpen(List<MzColumnNode> columns) =>
    (columns[1] as MzColumnGroup).expanded;

/// Taps the Year toggle at its centre, or 3 px inside its outer edge.
Future<void> _tapToggle(
  WidgetTester tester, {
  required bool outer,
  required bool rtl,
}) async {
  final toggle = tester.getRect(
    find.byWidgetPredicate(
      (w) =>
          w is Semantics &&
          (w.properties.button ?? false) &&
          w.properties.label == 'Year',
    ),
  );
  final x = !outer
      ? toggle.center.dx
      : rtl
      ? toggle.left + 3
      : toggle.right - 3;
  await tester.tapAt(Offset(x, toggle.center.dy));
  await tester.pumpAndSettle();
}

void _run0() {
  testWidgets('a screen reader tap folds and opens the group', (tester) async {
    final semantics = tester.ensureSemantics();
    final app = _App();
    await pumpTable(tester, app.build());
    expect(find.semantics.byLabel('Age'), findsWidgets);
    tester.semantics.tap(_toggle('Place', Tristate.isTrue));
    await tester.pump();
    expect(app.events, [const MzColumnFoldChange('place', expanded: false)]);
    expect(app.placeOpen, isFalse);
    app.events.clear();
    tester.semantics.tap(_toggle('Place', Tristate.isFalse));
    await tester.pump();
    expect(app.events, [const MzColumnFoldChange('place', expanded: true)]);
    semantics.dispose();
  });

  testWidgets('the toggle reports the state asked for; the app keeps the '
      'fold', (tester) async {
    final semantics = tester.ensureSemantics();
    final app = _App(apply: false);
    await pumpTable(tester, app.build());
    tester.semantics.tap(_toggle('Place', Tristate.isTrue));
    await tester.pump();
    expect(app.events, [const MzColumnFoldChange('place', expanded: false)]);
    // Not applied: the group stays open.
    expect(_toggle('Place', Tristate.isTrue), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('a fold the app sets is never reported', (tester) async {
    final app = _App();
    await pumpTable(tester, app.build());
    app.columns = const MzColumnFoldChange(
      'place',
      expanded: false,
    ).applyTo(app.columns);
    await pumpTable(tester, app.build());
    expect(app.placeOpen, isFalse);
    await tester.pumpAndSettle();
    expect(app.events, isEmpty);
  });

  testWidgets('no toggle shows without onFoldChanged', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpTable(
      tester,
      MzTable.builder(rowCount: people.length, columns: _App().columns),
    );
    expect(_toggle('Place', Tristate.isTrue), findsNothing);
    semantics.dispose();
  });

  test('applyTo sets the expanded of the group, nested too', () {
    final columns = <MzColumnNode>[
      const MzColumn(id: 'a'),
      const MzColumnGroup(
        id: 'outer',
        children: [
          MzColumnGroup(
            id: 'place',
            collapsible: true,
            children: [MzColumn(id: 'b')],
          ),
        ],
      ),
    ];
    final applied = const MzColumnFoldChange(
      'place',
      expanded: false,
    ).applyTo(columns);
    final outer = applied[1] as MzColumnGroup;
    final place = outer.children.single as MzColumnGroup;
    expect(place.expanded, isFalse);
    expect(place.collapsible, isTrue);
    expect(outer.expanded, isTrue);
    expect(applied[0], same(columns[0]));
    expect(
      ((columns[1] as MzColumnGroup).children.single as MzColumnGroup).expanded,
      isTrue,
    );
    // A fold that changes nothing keeps the list.
    expect(
      const MzColumnFoldChange('place', expanded: true).applyTo(columns),
      same(columns),
    );
  });

  for (final bands in MzBandLayout.values) {
    for (final direction in TextDirection.values) {
      for (final outer in [false, true]) {
        testWidgets('a tap ${outer ? 'near the edge of' : 'on'} the group '
            'toggle folds the group (${bands.name}, ${direction.name})', (
          tester,
        ) async {
          final columns = await _pumpYear(
            tester,
            bands: bands,
            direction: direction,
          );
          final rtl = direction == TextDirection.rtl;
          expect(_yearOpen(columns()), isTrue);
          await _tapToggle(tester, outer: outer, rtl: rtl);
          expect(_yearOpen(columns()), isFalse);
          await _tapToggle(tester, outer: outer, rtl: rtl);
          expect(_yearOpen(columns()), isTrue);
        });
      }
    }
  }

  testWidgets('the group edge still resizes its last column from the leaf '
      'header', (tester) async {
    await _pumpYear(tester);
    final before = solutionOf(tester).widthById['q2']!;
    final header = tester.getRect(headerRow());
    final edge = solutionOf(tester).spanOf('q2')!.$2;
    final table = tester.getTopLeft(find.byType(MzTable));
    final gesture = await tester.startGesture(
      Offset(table.dx + edge - 3, header.center.dy),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveBy(const Offset(20, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(20, 0));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(solutionOf(tester).widthById['q2'], greaterThan(before + 30));
  });

  testWidgets('the toggle keeps clear of the zone of the column its cell '
      'ends at, in the order the row shows them', (tester) async {
    // Place splits: age is a leading pin (resizable), city stays in the
    // body (fixed). Each band cell's toggle keeps clear of the zone at
    // its own end only.
    await pumpTable(
      tester,
      MzTable.builder(
        rowCount: 1,
        columns: [
          MzColumn(
            id: 'name',
            title: 'Name',
            width: const MzColumnWidth.resizable(120),
            text: (i) => 'n$i',
          ),
          MzColumnGroup(
            id: 'place',
            label: 'Place',
            collapsible: true,
            children: [
              MzColumn(
                id: 'city',
                title: 'City',
                width: const MzColumnWidth.fixed(150),
                text: (i) => 'c$i',
              ),
              MzColumn(
                id: 'age',
                title: 'Age',
                width: const MzColumnWidth.resizable(150),
                pin: MzColumnPin.leading,
                text: (i) => 'a$i',
              ),
            ],
          ),
        ],
        header: MzTableHeader(onFoldChanged: (_) {}),
        columnResizing: MzColumnResizing(onResize: (_) {}),
      ),
    );
    final toggles = find.byWidgetPredicate(
      (w) =>
          w is Semantics &&
          (w.properties.button ?? false) &&
          w.properties.label == 'Place',
    );
    final table = tester.getTopLeft(find.byType(MzTable));
    final ends = {
      for (final rect in toggles.evaluate().map(
        (e) => tester.getRect(find.byWidget(e.widget)),
      ))
        rect.left - table.dx: rect.right - table.dx,
    };
    final solution = solutionOf(tester);
    final age = solution.spanOf('age')!;
    final city = solution.spanOf('city')!;
    const theme = MzColumnResizeThemeData();
    final zone = max(theme.touchHandleWidth, theme.handleWidth);
    expect(ends.length, 2);
    final byStart = ends.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    // Age shows first (a leading pin): its toggle ends before its zone.
    expect(byStart.first.value, closeTo(age.$2 - zone, 0.5));
    // City (fixed) has no zone at its end.
    expect(byStart.last.value, closeTo(city.$2, 0.5));
  });

  // A collapsible group without a label is told by its kind and size,
  // never by its id.
  testWidgets('an unlabelled group toggle reads as a column group', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pumpTable(
      tester,
      MzTable.builder(
        rowCount: 1,
        columns: [
          MzColumnGroup(
            id: 'grp_3',
            collapsible: true,
            children: [
              for (final id in ['a', 'b'])
                MzColumn(id: id, title: id, text: (i) => '$id$i'),
            ],
          ),
        ],
        header: MzTableHeader(onFoldChanged: (_) {}),
      ),
    );
    expect(find.semantics.byLabel('Column group, 2 columns'), findsAtLeast(1));
    expect(find.semantics.byLabel(RegExp('grp_3')), findsNothing);
    semantics.dispose();
  });

  testWidgets('a group toggle says its state once', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpTable(tester, _App().build());
    final data = find.semantics
        .byLabel(RegExp('^Place'))
        .evaluate()
        .map((n) => n.getSemanticsData())
        .singleWhere((d) => d.flagsCollection.isExpanded != Tristate.none);
    semantics.dispose();
    expect(data.flagsCollection.isExpanded, Tristate.isTrue);
    expect(data.label, 'Place');
  });

  testWidgets(
    'a collapsible band header announces its label once and meets tap target '
    'guidelines',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        await pumpApp(tester, _App().build());
        // The collapsible group header must announce 'Place' once (not twice
        // across a sibling Text node and the toggle button).
        final placeNodes = find.semantics
            .byPredicate((node) => node.getSemanticsData().label == 'Place')
            .evaluate()
            .toList();
        expect(placeNodes, hasLength(1));
        final toggle = placeNodes.single;
        final data = toggle.getSemanticsData();
        expect(data.flagsCollection.isButton, isTrue);
        expect(data.flagsCollection.isExpanded, Tristate.isTrue);
        expect(
          toggle.parent?.getSemanticsData().role,
          SemanticsRole.columnHeader,
        );
        expect(toggle.parent?.getSemanticsData().label, isEmpty);

        // The toggle tap target must satisfy both iOS (44x44) and Android
        // (48x48) accessibility tap target guidelines.
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      } finally {
        semantics.dispose();
      }
    },
  );

  // The toggle is a stop of the keyboard. Under cell navigation Tab and
  // Shift+Tab move the cell cursor (stage 3) and the header takes no
  // focus, so there the toggle is reached by the pointer and screen
  // readers only (listed for the header-focus ruling).
  testWidgets('a keyboard folds a collapsible column group', (tester) async {
    final semantics = tester.ensureSemantics();
    final app = _App();
    await pumpTable(
      tester,
      Column(
        children: [
          TextButton(onPressed: () {}, child: const Text('before')),
          Expanded(child: app.build()),
        ],
      ),
    );
    // Every key a header offers, from every stop Tab reaches in the table.
    const keys = [
      LogicalKeyboardKey.enter,
      LogicalKeyboardKey.space,
      LogicalKeyboardKey.arrowUp,
    ];
    await tester.sendKeyEvent(LogicalKeyboardKey.tab); // before
    await tester.pump();
    var folded = false;
    for (var stop = 0; stop < 6 && !folded; stop++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final at = FocusManager.instance.primaryFocus;
      for (final key in keys) {
        await tester.sendKeyEvent(key);
        await tester.pump();
        if (!app.placeOpen) {
          folded = true;
          break;
        }
        if (FocusManager.instance.primaryFocus != at) at?.requestFocus();
        await tester.pump();
      }
    }
    semantics.dispose();
    expect(folded, isTrue, reason: 'no key reaches the group toggle');
  });

  testWidgets('a wide collapsible band header stays centered in the visible '
      'viewport slice', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 360,
              height: 200,
              child: MzTable.builder(
                rowCount: 1,
                columns: [
                  MzColumn(
                    id: 'acct',
                    title: 'Account',
                    pin: MzColumnPin.leading,
                    width: const MzColumnWidth.fixed(120),
                    text: (_) => '4000',
                  ),
                  MzColumnGroup(
                    id: 'q1',
                    label: 'Q1 2026',
                    collapsible: true,
                    children: [
                      for (final m in ['Jan', 'Feb', 'Mar'])
                        MzColumn(
                          id: m,
                          title: m,
                          width: const MzColumnWidth.fixed(120),
                          text: (_) => '100',
                        ),
                    ],
                  ),
                  MzColumn(
                    id: 'fy',
                    title: 'FY',
                    pin: MzColumnPin.trailing,
                    width: const MzColumnWidth.fixed(120),
                    text: (_) => '300',
                  ),
                ],
                header: MzTableHeader(onFoldChanged: (_) {}),
              ),
            ),
          ),
        ),
      ),
    );
    // Visible body window is x=120..240 (120px wide), while Q1 spans 360px.
    // Its label and toggle must stay inside the visible window (120..240).
    final labelRect = tester.getRect(find.text('Q1 2026'));
    expect(labelRect.left, greaterThanOrEqualTo(120));
    expect(labelRect.right, lessThanOrEqualTo(240));
  });

  testWidgets(
    'a normal-width collapsible band keeps its full column width and single '
    'line when partially scrolled off the viewport edge',
    (tester) async {
      final side = ScrollController();
      addTearDown(side.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 400,
                height: 200,
                child: MzTable.builder(
                  rowCount: 1,
                  horizontalDetails: ScrollableDetails.horizontal(
                    controller: side,
                  ),
                  columns: [
                    MzColumn(
                      id: 'name',
                      title: 'Name',
                      pin: MzColumnPin.leading,
                      width: const MzColumnWidth.fixed(100),
                      text: (_) => 'Alice',
                    ),
                    MzColumnGroup(
                      id: 'g1',
                      label: 'Compensation',
                      collapsible: true,
                      children: [
                        MzColumn(
                          id: 'sal',
                          title: 'Salary',
                          width: const MzColumnWidth.fixed(120),
                          text: (_) => '100',
                        ),
                        MzColumn(
                          id: 'bon',
                          title: 'Bonus',
                          width: const MzColumnWidth.fixed(120),
                          text: (_) => '10',
                        ),
                      ],
                    ),
                    MzColumnGroup(
                      id: 'perf',
                      label: 'Performance',
                      collapsible: true,
                      children: [
                        MzColumn(
                          id: 'rating',
                          title: 'Rating',
                          width: const MzColumnWidth.fixed(110),
                          text: (_) => '5',
                        ),
                      ],
                    ),
                  ],
                  header: MzTableHeader(onFoldChanged: (_) {}),
                ),
              ),
            ),
          ),
        ),
      );

      // Performance spans 110px at x=340..450 (only 60px visible inside 400px
      // viewport, while body region is 300px wide). Its widget box must stay
      // 110px wide (equal to its column width), not shrink to 60px and wrap.
      final bandRow = rowsOf(tester, role: MzTableRowRole.band).single;
      RenderBox childOf(Object id) {
        for (var c = bandRow.firstChild; c != null; c = bandRow.childAfter(c)) {
          if ((c.parentData! as MzCellParentData).columnId == id) return c;
        }
        throw StateError('No band child for $id');
      }

      expect(childOf('rating').size.width, closeTo(110, 0.5));
      expect(childOf('sal').size.width, closeTo(240, 0.5));
      final perfText = tester.widget<Text>(find.text('Performance'));
      expect(perfText.maxLines, 1);
      expect(perfText.overflow, TextOverflow.ellipsis);

      // Scroll so Compensation is only 40px visible under pinned Name: its
      // widget box must still keep its full 240px column-group width.
      side.jumpTo(200);
      await tester.pump();
      expect(childOf('sal').size.width, closeTo(240, 0.5));
      expect(childOf('rating').size.width, closeTo(110, 0.5));
    },
  );

  testWidgets(
    'a wide collapsible band keeps regionWidth and never shrinks as it '
    'scrolls off the viewport in LTR and RTL',
    (tester) async {
      for (final dir in TextDirection.values) {
        final side = ScrollController();
        addTearDown(side.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: Directionality(
              textDirection: dir,
              child: Scaffold(
                body: Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: 360,
                    height: 200,
                    child: MzTable.builder(
                      rowCount: 1,
                      horizontalDetails: ScrollableDetails.horizontal(
                        controller: side,
                      ),
                      columns: [
                        MzColumn(
                          id: 'acct',
                          title: 'Account',
                          pin: MzColumnPin.leading,
                          width: const MzColumnWidth.fixed(120),
                          text: (_) => '4000',
                        ),
                        MzColumnGroup(
                          id: 'q1',
                          label: 'Q1 2026',
                          collapsible: true,
                          children: [
                            for (final m in ['Jan', 'Feb', 'Mar'])
                              MzColumn(
                                id: m,
                                title: m,
                                width: const MzColumnWidth.fixed(120),
                                text: (_) => '100',
                              ),
                          ],
                        ),
                        MzColumnGroup(
                          id: 'q2',
                          label: 'Q2 2026',
                          collapsible: true,
                          children: [
                            for (final m in ['Apr', 'May', 'Jun'])
                              MzColumn(
                                id: m,
                                title: m,
                                width: const MzColumnWidth.fixed(120),
                                text: (_) => '200',
                              ),
                          ],
                        ),
                        MzColumn(
                          id: 'fy',
                          title: 'FY',
                          pin: MzColumnPin.trailing,
                          width: const MzColumnWidth.fixed(120),
                          text: (_) => '300',
                        ),
                      ],
                      header: MzTableHeader(onFoldChanged: (_) {}),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        final bandRow = rowsOf(tester, role: MzTableRowRole.band).single;
        RenderBox childOf(Object id) {
          for (
            var c = bandRow.firstChild;
            c != null;
            c = bandRow.childAfter(c)
          ) {
            if ((c.parentData! as MzCellParentData).columnId == id) return c;
          }
          throw StateError('No band child for $id');
        }

        // Body region is 120px wide; Q1 spans 360px. Scroll partway between
        // Q1 and Q2 (only 40px of Q1 and 80px of Q2 visible). Both band boxes
        // must remain 120px wide (never shrunk to 40px or 80px).
        side.jumpTo(320);
        await tester.pump();
        expect(childOf('Jan').size.width, closeTo(120, 0.5), reason: '$dir');
        expect(childOf('Apr').size.width, closeTo(120, 0.5), reason: '$dir');
      }
    },
  );
}

// ---- header/mz_table_header_fold_test.dart ----
// Header operations under random columns: groups nested one to three
// levels deep (some collapsible), pins to either side (plain, scrolled-past,
// scroll area), hidden and minimized columns, fixed, flex and resizable
// widths with bounds, every resize behavior and vicinity, right-to-left
// text and text scale. Operations: resize by drag and by the header's
// semantics actions, auto-fit (a double click on the edge), reorder by
// drag, sort clicks with and without Shift, band toggles, column menu
// actions, and pins, visibility, widths and scroll the app changes.
//
// After every operation: nothing throws and no menu stays open; every
// shown column's width is within its bounds (a resizable one at the
// app's width) and the regions' widths add up; the header cells sit where
// the solution puts them, in order; only the column a drag moves may
// change its pin (under sameSection, to one that pins the same); the sort
// indicators match the app's sort, and a click sorts as the table's sort
// toggles.
//
// Ported from test/legacy/header/mz_header_row_fuzz_test.dart. Contract
// change: the app keeps the columns and the sort (each End, change and
// sort request applied to its columns), so the pins, widths and fold are
// the app's columns, the solution the table lays them out with
// (MzSliverTable.planOf); the header cells are found by their row's cell
// rects, the sort indicators by the table's sorted header cells.

const _pins = <MzColumnPin>[
  MzColumnPin.none,
  MzColumnPin.none,
  MzColumnPin.none,
  MzColumnPin.none,
  MzColumnPin.leading,
  MzColumnPin.trailing,
  MzColumnPin.leadingWhenScrolledPast,
  MzColumnPin.trailingWhenScrolledPast,
  MzColumnPin.leadingScrollArea,
  MzColumnPin.trailingScrollArea,
];

const _rowHeight = 28.0;
const _headerHeight = 32.0;
const _bandHeight = 24.0;

class _Fuzz {
  _Fuzz(this.seed) : random = Random(seed) {
    columns = [for (final node in _nodes(1, 3 + random.nextInt(8))) node];
  }

  final int seed;
  final Random random;
  late final bool rtl = random.nextInt(3) == 0;
  late final double textScale = const [1.0, 1.0, 1.3, 2.0][random.nextInt(4)];
  late double width = 260.0 + random.nextInt(640);
  late final MzResizeBehavior behavior =
      MzResizeBehavior.values[random.nextInt(MzResizeBehavior.values.length)];
  late final MzResizeVicinity vicinity =
      MzResizeVicinity.values[random.nextInt(MzResizeVicinity.values.length)];
  late final MzColumnReorderBehavior reorder = const [
    MzColumnReorderBehavior.sameSection,
    MzColumnReorderBehavior.all,
  ][random.nextInt(2)];
  late final bool triState = random.nextBool();
  late final bool multiple = random.nextInt(4) != 0;
  final log = <String>[];

  late final List<MzColumnNode> columns;
  final leafIds = <Object>[];
  final groupIds = <Object>[];

  /// The columns a tap sorts (the table's canSort reads it).
  final sortable = <Object>{};

  /// The bounds of each resizable column.
  final sizers = <Object, ({double min, double max})>{};
  final widths = <Object, MzColumnWidth>{};

  int _leaves = 0;

  /// [count] nodes at [level] (1 is the top): leaves and groups of up to
  /// three levels.
  List<MzColumnNode> _nodes(int level, int count) {
    final nodes = <MzColumnNode>[];
    var left = count;
    while (left > 0) {
      if (level <= 3 && left >= 2 && random.nextInt(3) == 0) {
        final n = 1 + random.nextInt(min(4, left));
        final id = 'g${groupIds.length}';
        groupIds.add(id);
        nodes.add(
          MzColumnGroup(
            id: id,
            label: 'G$id',
            collapsible: random.nextBool(),
            expanded: random.nextBool(),
            children: _nodes(level + 1, n),
          ),
        );
        left -= n;
      } else {
        nodes.add(_leaf());
        left--;
      }
    }
    return nodes;
  }

  MzColumn _leaf() {
    final id = 'c${_leaves++}';
    leafIds.add(id);
    final MzColumnWidth width;
    switch (random.nextInt(6)) {
      case 0:
        width = MzColumnWidth.fixed(20.0 + random.nextInt(140));
      case 1:
        width = MzColumnWidth.flex(
          flex: 1 + random.nextInt(3),
          minExtent: 30.0 + random.nextInt(50),
          maxExtent: random.nextBool() ? double.infinity : 120.0 + 80,
        );
      default:
        final min = 20.0 + random.nextInt(60);
        final initial = min + random.nextInt(140);
        final max = random.nextBool()
            ? double.infinity
            : min + 140 + random.nextInt(100);
        sizers[id] = (min: min, max: max);
        width = MzColumnWidth.resizable(
          initial,
          minExtent: min,
          maxExtent: max,
        );
    }
    widths[id] = width;
    final pin = _pins[random.nextInt(_pins.length)];
    final hidden = random.nextInt(9) == 0;
    final groupShow = MzColumnGroupShow
        .values[random.nextInt(MzColumnGroupShow.values.length)];
    if (random.nextInt(4) != 0) sortable.add(id);
    return MzColumn(
      id: id,
      title: 'H$id',
      width: width,
      pin: pin,
      hidden: hidden,
      groupShow: groupShow,
      actions: const {...MzColumnAction.defaults, MzColumnAction.minimize},
      text: (row) => '$id-$row',
    );
  }
}

/// The app: it keeps the columns and the sort, and applies what the table
/// reports.
class _App1 {
  _App1(this.columns, this.fuzz);

  List<MzColumnNode> columns;
  final _Fuzz fuzz;
  List<MzSortKey> keys = const [];
  late StateSetter _set;

  void apply(List<MzColumnNode> next) => _set(() => columns = next);

  MzColumn leaf(Object id) => mzLeavesOf(columns).firstWhere((c) => c.id == id);

  /// The app's width of the resizable column [id].
  double widthOf(Object id) => switch (leaf(id).width) {
    MzResizableColumnWidth(:final initial) => initial,
    final width => throw StateError('$id is $width'),
  };

  MzSortOrder? orderOf(Object id) {
    for (final key in keys) {
      if (key.columnId == id) return key.order;
    }
    return null;
  }

  void setWidth(Object id, double to) {
    final bounds = fuzz.sizers[id]!;
    apply(
      mzMapLeaves(
        columns,
        (c) => c.id != id
            ? c
            : c.copyWith(
                width: MzColumnWidth.resizable(
                  to,
                  minExtent: bounds.min,
                  maxExtent: bounds.max,
                ),
              ),
      ),
    );
  }

  Widget build({
    required ScrollController horizontal,
    required ScrollController leading,
    required ScrollController trailing,
  }) => StatefulBuilder(
    builder: (context, setState) {
      _set = setState;
      return MzTableTheme(
        data: const MzTableThemeData(
          dataRowHeight: _rowHeight,
          headerTheme: MzTableRowThemeData(height: _headerHeight),
          bandTheme: MzTableRowThemeData(height: _bandHeight),
        ),
        child: MzTable.builder(
          rowCount: 12,
          rowKey: (i) => i,
          columns: columns,
          horizontalDetails: ScrollableDetails.horizontal(
            controller: horizontal,
          ),
          leadingAreaDetails: ScrollableDetails.horizontal(controller: leading),
          trailingAreaDetails: ScrollableDetails.horizontal(
            controller: trailing,
          ),
          columnReordering: MzColumnReordering(
            behavior: fuzz.reorder,
            onReorder: (e) {
              if (e is MzColumnReorderEnd) apply(e.applyTo(columns));
            },
          ),
          columnResizing: MzColumnResizing(
            behavior: fuzz.behavior,
            vicinity: fuzz.vicinity,
            onResize: (e) {
              if (e is MzColumnResizeEnd) apply(e.applyTo(columns));
            },
          ),
          columnHiding: MzColumnHiding(
            onChanged: (c) => apply(c.applyTo(columns)),
          ),
          sorting: MzTableSorting(
            sortKeys: keys,
            multiSort: fuzz.multiple,
            triState: fuzz.triState,
            canSort: (column) => fuzz.sortable.contains(column.id),
            onSort: (change) => setState(() => keys = change.keys),
          ),
          columnMenu: const MzColumnMenu(),
          pinning: MzTablePinning(
            leadingExtent: const MzPinExtent.pixels(90),
            trailingExtent: const MzPinExtent.pixels(90),
            onPinChanged: (c) => apply(c.applyTo(columns)),
          ),
          header: MzTableHeader(
            onFoldChanged: (c) => apply(c.applyTo(columns)),
          ),
        ),
      );
    },
  );
}

Future<void> _run(WidgetTester tester, int seed, {int steps = 30}) async {
  final semantics = tester.ensureSemantics();
  try {
    await _steps(tester, seed, steps);
  } finally {
    semantics.dispose();
  }
}

Future<void> _steps(WidgetTester tester, int seed, int steps) async {
  final fuzz = _Fuzz(seed);
  final app = _App1(fuzz.columns, fuzz);
  final horizontal = ScrollController();
  final leading = ScrollController();
  final trailing = ScrollController();
  // The table goes before its controllers, also when a check fails.
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    horizontal.dispose();
    leading.dispose();
    trailing.dispose();
  });
  late StateSetter setOuter;

  tester.view
    ..physicalSize = const Size(1000, 600)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(fuzz.textScale)),
        child: Directionality(
          textDirection: fuzz.rtl ? TextDirection.rtl : TextDirection.ltr,
          child: Material(
            child: Align(
              alignment: Alignment.topLeft,
              child: StatefulBuilder(
                builder: (context, setState) {
                  setOuter = setState;
                  return SizedBox(
                    width: fuzz.width,
                    height: 400,
                    child: app.build(
                      horizontal: horizontal,
                      leading: leading,
                      trailing: trailing,
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();

  // Some columns start minimized.
  app.apply(
    MzColumnMinimizeChange([
      for (final id in fuzz.leafIds)
        if (fuzz.random.nextInt(8) == 0) id,
    ], minimized: true).applyTo(app.columns),
  );
  await tester.pump();

  double offsetOf(ScrollController c) => c.hasClients ? c.offset : 0;

  String state() {
    final result = solutionOf(tester);
    String describe(MzColumn c) =>
        '${c.id}:${c.pin.name}:${result.widthById[c.id]}'
        '${c.minimized ? ':min' : ''}${c.hidden ? ':hidden' : ''}';
    return 'seed $seed (${fuzz.rtl ? 'rtl' : 'ltr'}, x${fuzz.textScale}, '
        'width ${fuzz.width}, ${fuzz.behavior.name}, ${fuzz.vicinity.name}, '
        '${fuzz.reorder.name}, multiple ${fuzz.multiple}, tri '
        '${fuzz.triState}); columns '
        '${[for (final c in mzLeavesOf(app.columns)) describe(c)]}; '
        'sort ${app.keys}; log ${fuzz.log.join(', ')}';
  }

  final tableFinder = find.byType(MzTable);

  /// The rect of [id]'s leaf header cell, or null when it shows none.
  Rect? headerRect(Object id) => cellRect(tester, headerRow(), id);

  /// The column shown at global [x] in the header.
  Object? shownAt(double x) {
    final table = tester.getRect(tableFinder);
    final local = x - table.left;
    return solutionOf(tester).shownColumnAt(
      fuzz.rtl ? table.width - local : local,
      scroll: offsetOf(horizontal),
      leadingScrollAreaScroll: offsetOf(leading),
      trailingScrollAreaScroll: offsetOf(trailing),
    );
  }

  /// [id]'s header cell when it shows whole inside the table.
  Rect? wholeHeader(Object id) {
    final rect = headerRect(id);
    if (rect == null) return null;
    final table = tester.getRect(tableFinder);
    if (rect.left < table.left || rect.right > table.right) return null;
    if (rect.width < 16) return null;
    // Not under a pinned or scrolled-past column.
    return shownAt(rect.center.dx) == id ? rect : null;
  }

  /// A point on [id]'s header label, away from the edges (the resize
  /// zones) and the end (the sort indicator and the menu button), when
  /// no other column shows over it.
  Offset? labelPoint(Object id, Rect rect) {
    final x = fuzz.rtl
        ? rect.right - rect.width / 3
        : rect.left + rect.width / 3;
    return shownAt(x) == id ? Offset(x, rect.center.dy) : null;
  }

  Future<void> settle() async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(kDoubleTapTimeout);
  }

  /// Whether a column menu shows.
  bool menuOpen() =>
      find.text('Hide column').evaluate().isNotEmpty ||
      find.text('Sort ascending').evaluate().isNotEmpty ||
      find.text('Pin to start').evaluate().isNotEmpty;

  for (var step = 0; step < steps; step++) {
    final pinsBefore = {for (final id in fuzz.leafIds) id: app.leaf(id).pin};
    final solution = solutionOf(tester);
    final displayed = [
      for (final id in [
        ...solution.leadingIds,
        ...solution.bodyIds,
        ...solution.trailingIds,
      ])
        if (!app.leaf(id).minimized &&
            !solution.budgetMinimizedIds.contains(id))
          app.leaf(id),
    ];
    final op = fuzz.random.nextInt(14);
    var pinsMayChange = false;
    Object? reordered;
    Object? sortedId;
    List<MzSortKey>? expectedSort;
    switch (op) {
      case 0 || 1 when displayed.isNotEmpty:
        // Resize by dragging the edge of a resizable column's header.
        final column = displayed[fuzz.random.nextInt(displayed.length)];
        final rect = wholeHeader(column.id);
        if (rect == null || !fuzz.sizers.containsKey(column.id)) break;
        final edge = fuzz.rtl ? rect.left + 3 : rect.right - 3;
        // The end edge shows (not under a pinned or scroll area).
        if (shownAt(fuzz.rtl ? rect.left + 0.5 : rect.right - 0.5) !=
            column.id) {
          break;
        }
        final dx = (fuzz.random.nextDouble() * 240 - 120).roundToDouble();
        fuzz.log.add('drag-edge ${column.id} $dx');
        final gesture = await tester.startGesture(
          Offset(edge, rect.center.dy),
          kind: PointerDeviceKind.mouse,
        );
        for (var i = 0; i < 4; i++) {
          await gesture.moveBy(Offset(dx / 4, 0));
          await tester.pump();
        }
        await gesture.up();
        await settle();
      case 2 when displayed.isNotEmpty:
        // Resize from a screen reader (the header cell's semantics
        // actions).
        final column = displayed[fuzz.random.nextInt(displayed.length)];
        final name = 'H${column.id}';
        final label = find.semantics.byPredicate(
          (node) =>
              (node.label == name || node.label.startsWith('$name,')) &&
              node.getSemanticsData().flagsCollection.isHeader,
        );
        if (label.evaluate().isEmpty) break;
        final grow = fuzz.random.nextBool();
        fuzz.log.add('${grow ? 'increase' : 'decrease'} ${column.id}');
        final node = label.evaluate().first;
        if (grow &&
            node.getSemanticsData().hasAction(SemanticsAction.increase)) {
          tester.semantics.increase(label.first);
        } else if (!grow &&
            node.getSemanticsData().hasAction(SemanticsAction.decrease)) {
          tester.semantics.decrease(label.first);
        }
        await settle();
      case 3 when displayed.isNotEmpty:
        // Auto-fit: a double click on the edge of a resizable column.
        final column = displayed[fuzz.random.nextInt(displayed.length)];
        final rect = wholeHeader(column.id);
        if (rect == null || !fuzz.sizers.containsKey(column.id)) break;
        final edge = fuzz.rtl ? rect.left + 3 : rect.right - 3;
        // The end edge shows (not under a pinned or scroll area).
        if (shownAt(fuzz.rtl ? rect.left + 0.5 : rect.right - 0.5) !=
            column.id) {
          break;
        }
        fuzz.log.add('auto-fit ${column.id}');
        await tester.tapAt(
          Offset(edge, rect.center.dy),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump(const Duration(milliseconds: 50));
        await tester.tapAt(
          Offset(edge, rect.center.dy),
          kind: PointerDeviceKind.mouse,
        );
        await settle();
      case 4 || 5 when displayed.isNotEmpty:
        // Reorder by dragging a header.
        final column = displayed[fuzz.random.nextInt(displayed.length)];
        final rect = wholeHeader(column.id);
        if (rect == null) break;
        final dx = (fuzz.random.nextDouble() * 300 - 150).roundToDouble();
        fuzz.log.add('reorder ${column.id} $dx');
        reordered = column.id;
        final gesture = await tester.startGesture(rect.center);
        await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
        for (var i = 0; i < 6; i++) {
          await gesture.moveBy(Offset(dx / 6, 0));
          await tester.pump(const Duration(milliseconds: 16));
        }
        await gesture.up();
        await tester.pumpAndSettle();
        // A hold that moves no column (one that does not reorder, or a
        // hold within the touch slop) opens its menu, the touch way in:
        // close it.
        if (menuOpen()) {
          fuzz.log.add('(menu)');
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
        }
      case 6 || 7 when displayed.isNotEmpty:
        // Sort click, with Shift now and then.
        final column = displayed[fuzz.random.nextInt(displayed.length)];
        final rect = wholeHeader(column.id);
        // A narrow cell is all resize zone, sort indicator and menu button.
        if (rect == null || rect.width < 60) break;
        final at = labelPoint(column.id, rect);
        if (at == null) break;
        final shift = fuzz.random.nextInt(3) == 0;
        fuzz.log.add('${shift ? 'shift+' : ''}click ${column.id}');
        if (fuzz.sortable.contains(column.id)) {
          sortedId = column.id;
          expectedSort = _toggled(app, column.id, additive: shift);
        } else {
          expectedSort = app.keys;
        }
        if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.tapAt(at);
        if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await settle();
      case 8 when fuzz.groupIds.isNotEmpty:
        final id = fuzz.groupIds[fuzz.random.nextInt(fuzz.groupIds.length)];
        final label = find.semantics.byLabel(
          RegExp('^G$id, (expanded|collapsed)\$'),
        );
        if (label.evaluate().isNotEmpty && fuzz.random.nextBool()) {
          fuzz.log.add('tap-band $id');
          tester.semantics.tap(label.first);
        } else {
          fuzz.log.add('toggle-band $id');
          final group = _groupOf(app.columns, id)!;
          app.apply(
            MzColumnFoldChange(
              id,
              expanded: !group.expanded,
            ).applyTo(app.columns),
          );
        }
        await settle();
      case 9 when displayed.isNotEmpty:
        // A column menu action, from a right-click.
        final column = displayed[fuzz.random.nextInt(displayed.length)];
        final rect = wholeHeader(column.id);
        if (rect == null) break;
        final at = labelPoint(column.id, rect);
        if (at == null) break;
        await tester.tapAt(
          at,
          buttons: kSecondaryButton,
          kind: PointerDeviceKind.mouse,
        );
        await tester.pumpAndSettle();
        const entries = [
          'Sort ascending',
          'Sort descending',
          'Clear sort',
          'Pin to start',
          'Pin to end',
          'Unpin',
          'Pin up to here',
          'Unpin leading columns',
          'Auto-fit width',
          'Minimize column',
          'Restore column',
          'Hide column',
        ];
        final entry = entries[fuzz.random.nextInt(entries.length)];
        final item = find.text(entry);
        if (item.evaluate().isEmpty) {
          fuzz.log.add('menu ${column.id} (no $entry)');
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        } else {
          fuzz.log.add('menu ${column.id} $entry');
          pinsMayChange = true;
          // A menu taller than the screen (large text) scrolls its entry
          // in, as a user would.
          await tester.ensureVisible(item.last);
          await tester.pumpAndSettle();
          await tester.tap(item.last);
        }
        await tester.pumpAndSettle();
        await tester.pump(kDoubleTapTimeout);
      case 10:
        final id = fuzz.leafIds[fuzz.random.nextInt(fuzz.leafIds.length)];
        final column = app.leaf(id);
        switch (fuzz.random.nextInt(4)) {
          case 0:
            fuzz.log.add('toggle-hidden $id');
            app.apply(
              MzColumnVisibilityChange([
                id,
              ], visible: column.hidden).applyTo(app.columns),
            );
          case 1:
            fuzz.log.add('toggle-minimized $id');
            app.apply(
              MzColumnMinimizeChange([
                id,
              ], minimized: !column.minimized).applyTo(app.columns),
            );
          case 2:
            final pin = _pins[fuzz.random.nextInt(_pins.length)];
            fuzz.log.add('pin $id $pin');
            pinsMayChange = true;
            app.apply(MzColumnPinChange({id: pin}).applyTo(app.columns));
          default:
            if (fuzz.sizers[id] case final bounds?) {
              final to = fuzz.random.nextDouble() * 300;
              fuzz.log.add('size $id $to');
              app.setWidth(id, to.clamp(bounds.min, bounds.max));
            }
        }
        await settle();
      case 11:
        if (!horizontal.hasClients) break;
        final to =
            fuzz.random.nextDouble() * horizontal.position.maxScrollExtent;
        fuzz.log.add('scroll-x $to');
        horizontal.jumpTo(to);
        await settle();
      case 12:
        final width = 260.0 + fuzz.random.nextInt(640);
        fuzz.log.add('width $width');
        setOuter(() => fuzz.width = width);
        await settle();
      default:
        break;
    }
    expect(menuOpen(), isFalse, reason: 'a menu stayed open; ${state()}');
    final error = tester.takeException();
    expect(
      error,
      isNull,
      reason:
          '${error is FlutterError ? error.toStringDeep() : error}; '
          '${state()}',
    );
    _check(
      tester,
      fuzz,
      app,
      state,
      pinsBefore: pinsMayChange ? null : pinsBefore,
      reordered: reordered,
      expectedSort: expectedSort,
      sortedId: sortedId,
      headerRect: headerRect,
      scroll: (
        body: offsetOf(horizontal),
        leading: offsetOf(leading),
        trailing: offsetOf(trailing),
      ),
    );
  }
}

MzColumnGroup? _groupOf(List<MzColumnNode> nodes, Object id) {
  for (final node in nodes) {
    if (node case MzColumnGroup(:final children)) {
      if (node.id == id) return node;
      if (_groupOf(children, id) case final found?) return found;
    }
  }
  return null;
}

/// The keys a click on [id] makes of the app's, as the table's sort
/// toggles them.
List<MzSortKey> _toggled(_App1 app, Object id, {required bool additive}) {
  final current = app.orderOf(id);
  final next = switch (current) {
    null => MzSortOrder.ascending,
    MzSortOrder.ascending => MzSortOrder.descending,
    MzSortOrder.descending => app.fuzz.triState ? null : MzSortOrder.ascending,
  };
  if (!additive || !app.fuzz.multiple) {
    return next == null ? const [] : [MzSortKey(id, next)];
  }
  return [
    for (final key in app.keys)
      if (key.columnId != id) key else if (next != null) key.withOrder(next),
    if (current == null) MzSortKey(id),
  ];
}

void _check(
  WidgetTester tester,
  _Fuzz fuzz,
  _App1 app,
  String Function() state, {
  required Map<Object, MzColumnPin>? pinsBefore,
  required Object? reordered,
  required List<MzSortKey>? expectedSort,
  required Object? sortedId,
  required Rect? Function(Object id) headerRect,
  required ({double body, double leading, double trailing}) scroll,
}) {
  final result = solutionOf(tester);
  const tolerance = 0.01;
  final display = [
    ...result.leadingIds,
    ...result.bodyIds,
    ...result.trailingIds,
  ];

  // Widths within their bounds.
  for (final id in display) {
    final width = result.widthById[id];
    expect(width, isNotNull, reason: 'no width for $id; ${state()}');
    final column = app.leaf(id);
    if (column.minimized || result.budgetMinimizedIds.contains(id)) {
      continue;
    }
    switch (column.width) {
      case MzFixedColumnWidth(:final pixels):
        expect(width, moreOrLessEquals(pixels), reason: '$id; ${state()}');
      case MzResizableColumnWidth(:final minExtent, :final maxExtent):
        // The app's width, as it applied the table's reports.
        final pixels = app.widthOf(id);
        expect(
          pixels >= minExtent - tolerance && pixels <= maxExtent + tolerance,
          isTrue,
          reason: '$id width $pixels out of bounds; ${state()}',
        );
        expect(
          width,
          moreOrLessEquals(pixels),
          reason: '$id width $width, app $pixels; ${state()}',
        );
      case MzFlexColumnWidth(:final minExtent, :final maxExtent):
        if (result.pinById[id]
            case MzColumnPin.leading || MzColumnPin.trailing) {
          break;
        }
        expect(
          width! >= minExtent - tolerance && width <= maxExtent + tolerance,
          isTrue,
          reason: '$id flex width $width out of bounds; ${state()}',
        );
      default:
        break;
    }
  }

  // The regions' widths add up.
  double sum(Iterable<Object> ids) =>
      ids.fold(0, (total, id) => total + result.widthById[id]!);
  expect(
    result.bodyContentWidth,
    moreOrLessEquals(sum(result.bodyIds)),
    reason: 'body width; ${state()}',
  );
  expect(
    result.leadingPinnedWidth,
    moreOrLessEquals(
      sum(
            result.leadingIds.where(
              (id) => !result.leadingScrollAreaIds.contains(id),
            ),
          ) +
          result.leadingScrollAreaWidth,
    ),
    reason: 'leading width; ${state()}',
  );
  expect(
    result.trailingPinnedWidth,
    moreOrLessEquals(
      sum(
            result.trailingIds.where(
              (id) => !result.trailingScrollAreaIds.contains(id),
            ),
          ) +
          result.trailingScrollAreaWidth,
    ),
    reason: 'trailing width; ${state()}',
  );

  // The order: each column once, of the app's; within each side and the
  // body, in the order the columns show.
  expect(display.toSet(), hasLength(display.length), reason: state());
  final leaves = {for (final c in mzLeavesOf(app.columns)) c.id};
  expect(leaves.containsAll(display), isTrue, reason: state());
  final leadingCount = result.leadingIds.length;
  final bodyEnd = leadingCount + result.bodyIds.length;
  for (final (from, to) in [
    (0, leadingCount),
    (leadingCount, bodyEnd),
    (bodyEnd, display.length),
  ]) {
    final starts = [
      for (final id in display.sublist(from, to))
        if (result.spanOf(id) case (final start, _)?) start,
    ];
    for (var i = 1; i < starts.length; i++) {
      expect(
        starts[i] >= starts[i - 1] - tolerance,
        isTrue,
        reason: 'display order $display at $starts; ${state()}',
      );
    }
  }

  // Pins stay unless the operation changes them.
  if (pinsBefore != null) {
    for (final MapEntry(key: id, value: pin) in pinsBefore.entries) {
      final now = app.leaf(id).pin;
      if (id == reordered) {
        // A column dragged into another region takes its pin: under
        // MzColumnReorderBehavior.all any, else one that pins the same.
        if (fuzz.reorder == MzColumnReorderBehavior.all) continue;
        expect(
          now.placement,
          pin.placement,
          reason: 'pin of $id changed; ${state()}',
        );
        continue;
      }
      expect(now, pin, reason: 'pin of $id changed; ${state()}');
    }
  }

  // Header cells where the solution puts them.
  final table = tester.getRect(find.byType(MzTable));
  for (final id in display) {
    final rect = headerRect(id);
    if (rect == null) continue;
    final span = result.shownSpanOf(
      id,
      scroll: scroll.body,
      leadingScrollAreaScroll: scroll.leading,
      trailingScrollAreaScroll: scroll.trailing,
    );
    if (span == null) continue;
    final width = result.widthById[id]!;
    // A scroll area column clipped to its region shows less than its width.
    if ((span.$2 - span.$1 - width).abs() > tolerance) continue;
    final start = fuzz.rtl ? table.right - span.$2 : table.left + span.$1;
    expect(
      rect.left,
      moreOrLessEquals(start, epsilon: 0.5),
      reason: 'header $id at $rect, solution $span; ${state()}',
    );
    expect(
      rect.width,
      moreOrLessEquals(width, epsilon: 0.5),
      reason: 'header $id width ${rect.width}, solution $width; ${state()}',
    );
  }

  // Sort.
  if (expectedSort != null) {
    expect(
      app.keys,
      expectedSort,
      reason: 'sort after a click on $sortedId; ${state()}',
    );
  }
  final shown = {
    for (final cell in tester.widgetList<MzSortedHeaderCell>(
      find.byType(MzSortedHeaderCell),
    ))
      cell.column.id: cell.order,
  };
  for (final id in display) {
    if (app.leaf(id).minimized || result.budgetMinimizedIds.contains(id)) {
      continue;
    }
    if (headerRect(id) == null || !shown.containsKey(id)) continue;
    expect(
      shown[id],
      app.orderOf(id),
      reason: 'sort indicator of $id; ${state()}',
    );
  }
}

void _run1() {
  // tool/fuzz/run.py runs more (fuzz_seeds.dart).
  for (final seed in fuzzSeeds(50, first: 1)) {
    testWidgets('header operations keep the columns sound (seed $seed)', (
      tester,
    ) async {
      await _run(tester, seed);
    });
  }
  // A row laid out after the columns shrank to fit took the offset the
  // rows had before, springing back and taking the rows along.
  testWidgets('header operations keep the columns sound (seed 20217, 60 '
      'steps)', (tester) async {
    await _run(tester, 20217, steps: 60);
  });
}
