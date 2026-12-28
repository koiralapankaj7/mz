import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/columns/mz_column_plan.dart'
    show MzColumnPlanning, MzColumnPreview, mzResolveFlex;
import 'package:mz_table/src/columns/mz_column_resizing.dart';
import 'package:mz_table/src/pinning/mz_pin_budget.dart';
import 'package:mz_table/src/pinning/mz_strip_labels.dart';
import 'package:mz_table/src/rendering/mz_table_node.dart'
    show MzTableNode, RenderMzTableNode;
import 'package:mz_table/src/rendering/render_mz_table_row.dart';

import '../support/action_cost_budgets.dart' show ActionBudget;
import '../support/action_table.dart' show shownDataRows;
import '../support/perf_harness.dart';
import '../support/table_harness.dart';

void main() {
  _run0(); // mz_column_plan
  _run1(); // mz_column_plan_before_gap
  _run2(); // mz_column_plan_display
  _run3(); // mz_column_plan_fit_sample
  _run4(); // mz_column_plan_flex
  _run5(); // mz_column_plan_inline_cost
  _run6(); // mz_column_plan_lookup
  _run7(); // mz_column_plan_minimize
}

// ---- columns/mz_column_plan_test.dart ----
// MzColumnPlan: a pure value of the app's columns and the pin settings
// (blueprint §2.3). It replaces the legacy MzTableColumns tests: the plan
// has no setters, listeners or epochs; a new input is a new plan.
//
// The MzTableColumns cases of test/legacy/columns/mz_column_plan_test.dart
// are in group "the app's widths and the previews": a new initial width
// applies, a width the app passes is kept within its bounds, a resize
// preview shows (over new columns) until it ends, a preview's new value
// solves anew, another width another solution; a subclass of MzColumn
// stays itself in the plan, and solving at another width keeps the first
// width's solution (test/legacy/columns/mz_column_handle_semantics_test
// .dart). Legacy's listeners, epochs and structure versions have no
// subject (no listeners: a new input is a new plan, compared by identity,
// R12/R13).

void _run0() {
  group('the table keeps its plan by value', _planningTests);
  group('leaves', () {
    test('hidden columns and closed groups are left out, in order', () {
      final plan = MzColumnPlan(const [
        MzColumn(id: 'a'),
        MzColumn(id: 'b', hidden: true),
        MzColumnGroup(
          id: 'g',
          collapsible: true,
          expanded: false,
          children: [
            MzColumn(id: 'sum', groupShow: MzColumnGroupShow.closed),
            MzColumn(id: 'detail', groupShow: MzColumnGroupShow.open),
          ],
        ),
      ]);
      expect(
        [for (final c in plan.allLeaves) c.id],
        ['a', 'b', 'sum', 'detail'],
      );
      expect([for (final c in plan.leaves) c.id], ['a', 'sum']);
      expect(plan.isGroupExpanded('g'), isFalse);
      expect(plan.columnById('b')?.hidden, isTrue);
    });

    test('a closed group keeps one column, so its band stays', () {
      final plan = MzColumnPlan(const [
        MzColumnGroup(
          id: 'g',
          collapsible: true,
          expanded: false,
          children: [
            MzColumn(id: 'x', groupShow: MzColumnGroupShow.open),
            MzColumn(id: 'y', groupShow: MzColumnGroupShow.open),
          ],
        ),
      ]);
      expect([for (final c in plan.leaves) c.id], ['x']);
    });

    // Ported from the legacy
    // test/legacy/cells/mz_group_spans_collapse_test.dart: hiding
    // the columns a closed group shows does not take the group (and its
    // band toggle) off the table; a group the user hid wholly shows none.
    test('a closed group keeps a column the user did not hide', () {
      List<Object> ids({required bool open, Set<String> hidden = const {}}) {
        MzColumn col(String id, MzColumnGroupShow show) =>
            MzColumn(id: id, groupShow: show, hidden: hidden.contains(id));
        final plan = MzColumnPlan([
          col('name', MzColumnGroupShow.always),
          MzColumnGroup(
            id: 'year',
            collapsible: true,
            expanded: open,
            children: [
              col('total', MzColumnGroupShow.closed),
              col('q1', MzColumnGroupShow.open),
              col('q2', MzColumnGroupShow.open),
              col('note', MzColumnGroupShow.always),
            ],
          ),
        ]);
        return [for (final c in plan.leaves) c.id];
      }

      expect(ids(open: true), ['name', 'q1', 'q2', 'note']);
      expect(ids(open: false), ['name', 'total', 'note']);
      const user = {'total', 'note'};
      expect(ids(open: false, hidden: user), ['name', 'q1']);
      expect(ids(open: true, hidden: user), ['name', 'q1', 'q2']);
      expect(ids(open: false, hidden: {...user, 'q1', 'q2'}), ['name']);
    });

    test('a closed group of open columns skips the one the user hid', () {
      final plan = MzColumnPlan(const [
        MzColumnGroup(
          id: 'detail',
          collapsible: true,
          expanded: false,
          children: [
            MzColumn(id: 'a', groupShow: MzColumnGroupShow.open, hidden: true),
            MzColumn(id: 'b', groupShow: MzColumnGroupShow.open),
          ],
        ),
      ]);
      expect([for (final c in plan.leaves) c.id], ['b']);
    });

    test('collapsing a parent group collapses nested collapsible child groups '
        'including their always-shown summary columns', () {
      MzColumnPlan build({required bool outerOpen, required bool innerOpen}) {
        return MzColumnPlan([
          MzColumnGroup(
            id: 'comp',
            collapsible: true,
            expanded: outerOpen,
            children: [
              const MzColumn(id: 'total', groupShow: MzColumnGroupShow.closed),
              const MzColumnGroup(
                id: 'base',
                children: [
                  MzColumn(id: 'salary', groupShow: MzColumnGroupShow.open),
                  MzColumn(id: 'bonus', groupShow: MzColumnGroupShow.open),
                ],
              ),
              MzColumnGroup(
                id: 'perf',
                collapsible: true,
                expanded: innerOpen,
                children: const [
                  MzColumn(id: 'rating'),
                  MzColumn(id: 'util', groupShow: MzColumnGroupShow.open),
                ],
              ),
            ],
          ),
        ]);
      }

      expect(build(outerOpen: true, innerOpen: false).leaves.map((c) => c.id), [
        'salary',
        'bonus',
        'rating',
      ]);
      expect(build(outerOpen: true, innerOpen: true).leaves.map((c) => c.id), [
        'salary',
        'bonus',
        'rating',
        'util',
      ]);
      // Collapsing Compensation collapses nested Performance too, leaving
      // only Compensation's own closed summary column (Total).
      expect(
        build(outerOpen: false, innerOpen: false).leaves.map((c) => c.id),
        ['total'],
      );
      expect(build(outerOpen: false, innerOpen: true).leaves.map((c) => c.id), [
        'total',
      ]);
    });

    test('parent groups and the band depth follow the shown columns', () {
      final plan = MzColumnPlan(const [
        MzColumn(id: 'a'),
        MzColumnGroup(
          id: 'outer',
          children: [
            MzColumnGroup(
              id: 'inner',
              children: [MzColumn(id: 'b')],
            ),
          ],
        ),
      ]);
      expect(plan.parentGroups, {'a': null, 'b': 'inner'});
      expect(plan.bandDepth, 2);
      expect(MzColumnPlan(const [MzColumn(id: 'a')]).bandDepth, 0);
    });

    test('two columns with one id fail, naming it', () {
      expect(
        () => MzColumnPlan(const [MzColumn(id: 'a'), MzColumn(id: 'a')]),
        throwsA(
          isA<FlutterError>().having(
            (e) => e.message,
            'message',
            contains('a'),
          ),
        ),
      );
    });
  });

  group('solve', () {
    test('fixed, fraction and flex widths fill the viewport', () {
      final r = MzColumnPlan(const [
        MzColumn(id: 'f', width: MzColumnWidth.fixed(100)),
        MzColumn(id: 'p', width: MzColumnWidth.fraction(0.25)),
        MzColumn(id: 'x', width: MzColumnWidth.flex()),
        MzColumn(id: 'y', width: MzColumnWidth.flex(flex: 3)),
      ]).solve(500);
      expect(r.widthById['f'], 100);
      expect(r.widthById['p'], 125);
      expect(r.widthById['x']! + r.widthById['y']!, 275);
      expect(r.widthById['y']! / r.widthById['x']!, closeTo(3, 0.05));
      expect(r.bodyContentWidth, 500);
    });

    test('pinned columns take the edges and the body scrolls between', () {
      final r = MzColumnPlan(const [
        MzColumn(
          id: 'l',
          width: MzColumnWidth.fixed(50),
          pin: MzColumnPin.leading,
        ),
        MzColumn(id: 'b1', width: MzColumnWidth.fixed(300)),
        MzColumn(id: 'b2', width: MzColumnWidth.fixed(300)),
        MzColumn(
          id: 't',
          width: MzColumnWidth.fixed(70),
          pin: MzColumnPin.trailing,
        ),
      ]).solve(400);
      expect(r.leadingIds, ['l']);
      expect(r.bodyIds, ['b1', 'b2']);
      expect(r.trailingIds, ['t']);
      expect(r.leadingPinnedWidth, 50);
      expect(r.trailingPinnedWidth, 70);
      expect(r.bodyContentWidth, 600);
    });

    test('a fit column takes what the table measured, within bounds', () {
      MzColumnPlan plan([MzFitWidthOf? fit]) => MzColumnPlan(const [
        MzColumn(
          id: 'n',
          width: MzColumnWidth.fit(minExtent: 40, maxExtent: 200),
        ),
        MzColumn(id: 'rest'),
      ], fit: fit);
      double? measured(MzColumn c) => c.id == 'n' ? 150 : null;
      double? wide(MzColumn c) => 900;
      expect(plan(measured).solve(600).widthById['n'], 150);
      expect(plan(wide).solve(600).widthById['n'], 200);
      expect(plan().solve(600).widthById['n'], greaterThanOrEqualTo(40));
    });

    test('one width answers with the same solution', () {
      var asked = 0;
      final plan = MzColumnPlan(
        const [
          MzColumn(id: 'a'),
          MzColumn(id: 'f', width: MzColumnWidth.fit()),
        ],
        fit: (c) {
          asked++;
          return null;
        },
      );
      final first = plan.solve(300);
      expect(plan.solve(300), same(first));
      final other = plan.solve(500);
      // The last two are kept: the rows of a frame and an intrinsic size.
      expect(plan.solve(300), same(first));
      expect(plan.solve(500), same(other));
      // The measurer is asked as a width is solved, not as one is reused.
      expect(asked, 2);
      plan.solve(700);
      expect(plan.solve(300), isNot(same(first)));
    });

    test('displayLeavesAt orders pins, scroll areas and the body', () {
      final plan = MzColumnPlan(const [
        MzColumn(id: 'b', width: MzColumnWidth.fixed(100)),
        MzColumn(
          id: 'area',
          width: MzColumnWidth.fixed(100),
          pin: MzColumnPin.leadingScrollArea,
        ),
        MzColumn(
          id: 'pin',
          width: MzColumnWidth.fixed(50),
          pin: MzColumnPin.leading,
        ),
      ], pinning: const MzTablePinning(leadingExtent: MzPinExtent.pixels(60)));
      expect(
        [for (final c in plan.displayLeavesAt(500)) c.id],
        ['pin', 'area', 'b'],
      );
      expect(plan.displayLeavesAt(double.infinity), plan.leaves);
    });

    test('dataLeavesAt leaves out row numbers, checkboxes and drag handles, '
        'and without a width a released pin keeps its place', () {
      MzColumn column(
        Object id, {
        MzColumnPin pin = MzColumnPin.leading,
      }) => MzColumn(id: id, width: const MzColumnWidth.fixed(100), pin: pin);
      final plan = MzColumnPlan.previewed(
        [
          column(MzRowReordering.handleColumnId),
          column('box'),
          MzColumn.rowNumber(id: '#'),
          column('name', pin: MzColumnPin.none),
          column('city'),
          const MzColumn(id: 'secret', hidden: true),
        ],
        checkboxColumn: 'box',
        pinning: const MzTablePinning(
          budget: MzPinBudget(minBody: MzPinExtent.pixels(200)),
        ),
      );
      List<Object> at(double? width) => [
        for (final c in plan.dataLeavesAt(width)) c.id,
      ];
      expect(at(900), ['city', 'name']);
      expect(at(400), ['name', 'city']);
      expect(at(null), ['city', 'name']);
    });

    test('columnOrderAt has the hidden columns too, a released pin where it '
        'shows', () {
      MzColumn column(String id, {MzColumnPin? pin, bool hidden = false}) =>
          MzColumn(
            id: id,
            width: const MzColumnWidth.fixed(100),
            pin: pin ?? .none,
            hidden: hidden,
          );
      final preview = ValueNotifier<MzColumnPreview?>(null);
      addTearDown(preview.dispose);
      final plan = MzColumnPlan.previewed(
        [
          column('a', pin: .trailing),
          column('b', hidden: true),
          column('c'),
          column('d', pin: .leading),
          column('e', pin: .leading),
          column('f', pin: .leading, hidden: true),
        ],
        pinning: const MzTablePinning(
          budget: MzPinBudget(minBody: MzPinExtent.pixels(200)),
        ),
        preview: preview,
      );
      expect(plan.columnOrderAt(700), ['d', 'e', 'f', 'b', 'c', 'a']);
      expect(plan.columnOrderAt(400), ['d', 'f', 'b', 'c', 'e', 'a']);
      preview.value = const MzColumnPreview(order: ['e', 'd', 'c', 'a']);
      expect(plan.columnOrderAt(400), ['d', 'f', 'b', 'c', 'e', 'a']);
    });
  });

  group("the app's widths and the previews", () {
    List<MzColumnNode> resizable(double initial, {double min = 0}) => [
      MzColumn(
        id: 'a',
        width: MzColumnWidth.resizable(initial, minExtent: min),
      ),
      const MzColumn(id: 'rest'),
    ];

    test('a new initial width applies', () {
      // A page that widens its columns for a larger text gives them again.
      expect(
        MzColumnPlan(resizable(120, min: 90)).solve(800).widthById['a'],
        120,
      );
      expect(
        MzColumnPlan(resizable(240, min: 180)).solve(800).widthById['a'],
        240,
      );
    });

    test('a width the app passes is kept within its bounds', () {
      expect(
        MzColumnPlan(resizable(150, min: 180)).solve(800).widthById['a'],
        180,
      );
    });

    test('a resize preview shows, over new columns, until it ends', () {
      final preview = ValueNotifier<MzColumnPreview?>(null);
      addTearDown(preview.dispose);
      MzColumnPlan plan(double initial) =>
          MzColumnPlan.previewed(resizable(initial), preview: preview);
      expect(plan(100).solve(1000).widthById['a'], 100);
      preview.value = const MzColumnPreview(widths: {'a': 90});
      expect(plan(100).solve(1000).widthById['a'], 90);
      // The app's new columns as the drag goes on: the preview wins.
      expect(plan(200).solve(1000).widthById['a'], 90);
      preview.value = null;
      expect(plan(200).solve(1000).widthById['a'], 200);
    });

    test("a preview's new value solves anew", () {
      final preview = ValueNotifier<MzColumnPreview?>(null);
      addTearDown(preview.dispose);
      final plan = MzColumnPlan.previewed(resizable(100), preview: preview);
      final first = plan.solve(500);
      preview.value = const MzColumnPreview(widths: {'a': 200});
      final second = plan.solve(500);
      expect(second, isNot(same(first)));
      expect(second.widthById['a'], 200);
    });

    test('another width gives another solution', () {
      final plan = MzColumnPlan(const [MzColumn(id: 'a')]);
      final narrow = plan.solve(400);
      final wide = plan.solve(800);
      expect(wide, isNot(same(narrow)));
      expect(narrow.widthById['a'], 400);
      expect(wide.widthById['a'], 800);
      // Solving at another width keeps the first width's solution.
      expect(plan.solve(400), same(narrow));
    });

    test('a subclass of MzColumn stays itself in the plan', () {
      const column = _Sub(id: 'a', width: MzColumnWidth.resizable(100));
      final plan = MzColumnPlan(const [column]);
      expect(plan.leaves.single, same(column));
      expect(plan.columnById('a'), isA<_Sub>());
    });
  });
}

/// A column type of the app's.
class _Sub extends MzColumn {
  const _Sub({required super.id, required super.width});
}

// The plan a table makes of its inputs (MzColumnPlanning, audit 7 C7-8):
// kept while they are equal by value, never by the identity of a list or
// of a closure.
void _planningTests() {
  Widget table(
    List<MzColumnNode> columns, {
    bool Function(MzColumn column)? canSort,
  }) => Directionality(
    textDirection: TextDirection.ltr,
    child: MzTable.builder(
      rowCount: 3,
      // The rows hold (contract A5: without a dataVersion each new delegate
      // may bring new rows, and a fit column measures them again).
      dataVersion: 0,
      columns: columns,
      itemExtent: 30,
      sorting: MzTableSorting(
        sortKeys: const [],
        onSort: (_) {},
        canSort: canSort,
      ),
    ),
  );

  MzColumn column(String id, {MzColumnWidth? width}) => MzColumn(
    id: id,
    width: width ?? const MzColumnWidth.fixed(100),
    text: (row) => '$id$row',
  );

  testWidgets('a column removed from the app list in place goes', (
    tester,
  ) async {
    final columns = <MzColumnNode>[
      for (final id in 'abcd'.split('')) column(id),
    ];
    await tester.pumpWidget(table(columns));
    expect(planOf(tester).allLeaves.map((c) => c.id), ['a', 'b', 'c', 'd']);
    columns.removeLast();
    await tester.pumpWidget(table(columns));
    expect(planOf(tester).allLeaves.map((c) => c.id), ['a', 'b', 'c']);
  });

  testWidgets('a new list of the same columns, and sort settings with a new '
      'canSort that answers alike, keep the plan (no fit column measures '
      'again)', (tester) async {
    final columns = <MzColumnNode>[
      column('a', width: const MzColumnWidth.fit()),
      column('b'),
    ];
    await tester.pumpWidget(table(columns, canSort: (c) => true));
    final plan = planOf(tester);
    await tester.pumpWidget(table([...columns], canSort: (c) => true));
    expect(planOf(tester), same(plan));
    // A canSort that answers otherwise measures the fit column again.
    await tester.pumpWidget(table(columns, canSort: (c) => false));
    expect(planOf(tester), isNot(same(plan)));
  });
}

// ---- columns/mz_column_plan_test.dart ----
// MzTableBorder.columnBeforeGap: without columnAtRegionEnds, the last
// column of a region wider than its columns still draws its column line at
// its own edge, through the spanned header (group cells ending there
// included) and the body, so they are boxed; a region its columns fill or
// scroll in draws none there (its edge line closes them). A resize moves
// the line with the drag's preview and with the app's width after it.
//
// Ported from test/legacy/columns/mz_column_plan_test.dart.
// Contract change: the app keeps the widths (MzColumnResizeEnd), the
// scroll areas scroll through leadingAreaDetails, and the standalone
// MzCellRow cases are a table's one row without a header (its painted
// and widget cells).

const _column = Color(0xFF0000FF);
const _pin = Color(0xFF00FF00);
const _band = Color(0xFFFF0000);
const ValueKey<String> _shot = ValueKey('shot');

MzColumn _leaf(
  String id,
  MzColumnWidth width, {
  MzColumnPin pin = MzColumnPin.none,
}) => MzColumn(
  id: id,
  width: width,
  pin: pin,
  headerBuilder: (_) => const SizedBox.shrink(),
  cellBuilder: (_, _) => const SizedBox.shrink(),
);

MzColumnGroup _group(String id, List<MzColumnNode> children) => MzColumnGroup(
  id: id,
  children: children,
  headerBuilder: (_) => const SizedBox.shrink(),
);

/// Leading scroll area L[l1 100, L1[l2]] in a 300 wide region, body
/// M[m1..m4 100] (400 in 360: it scrolls), trailing scroll area T[T1[t1 100]]
/// in a 200 wide region, then a plain trailing pin q (40). 900 wide.
/// Header rows: bands 0-30, 30-60, leaves 60-100; body rows 40 tall.
List<MzColumnNode> _columns(double l2) {
  const leading = MzColumnPin.leadingScrollArea;
  const trailing = MzColumnPin.trailingScrollArea;
  return [
    _group('L', [
      _leaf('l1', const MzColumnWidth.fixed(100), pin: leading),
      _group('L1', [
        _leaf('l2', MzColumnWidth.resizable(l2, minExtent: 50), pin: leading),
      ]),
    ]),
    _group('M', [
      for (var i = 1; i <= 4; i++) _leaf('m$i', const MzColumnWidth.fixed(100)),
    ]),
    _group('T', [
      _group('T1', [
        _leaf('t1', const MzColumnWidth.fixed(100), pin: trailing),
      ]),
    ]),
    _leaf('q', const MzColumnWidth.fixed(40), pin: MzColumnPin.trailing),
  ];
}

/// The scroll areas' settings the table is built with.
const _pinning = MzTablePinning(
  leadingExtent: MzPinExtent.pixels(300),
  trailingExtent: MzPinExtent.pixels(200),
  fit: MzScrollAreaFit.extent,
);

/// The app: it keeps l2's width and applies each resize's End.
class _App {
  double l2 = 100;
  final leading = ScrollController();
  late StateSetter _set;

  void setL2(double width) => _set(() => l2 = width);

  Widget build({bool beforeGap = true}) => StatefulBuilder(
    builder: (context, setState) {
      _set = setState;
      return MzTableTheme(
        data: MzTableThemeData(
          dataRowHeight: 40,
          headerTheme: const MzTableRowThemeData(height: 40),
          bandTheme: const MzTableRowThemeData(height: 30),
          border: MzTableBorder(
            column: const BorderSide(color: _column),
            header: const BorderSide(color: _band),
            pinned: const BorderSide(color: _pin),
            columnAtRegionEnds: false,
            columnBeforeGap: beforeGap,
          ),
          headerCellTheme: const MzTableHeaderCellThemeData(
            bandLayout: MzBandLayout.spanned,
          ),
          pinTheme: const MzTablePinThemeData(
            shadow: MzPinShadow(color: Color(0x00000000)),
          ),
          scrollbars: const MzTableScrollbars(horizontal: false),
        ),
        child: MzTable.builder(
          rowCount: 3,
          columns: _columns(l2),
          pinning: _pinning,
          leadingAreaDetails: ScrollableDetails.horizontal(controller: leading),
          columnResizing: MzColumnResizing(
            theme: const MzColumnResizeThemeData(
              indicator: BorderSide.none,
              hoverIndicator: BorderSide.none,
            ),
            onResize: (event) {
              if (event is MzColumnResizeEnd) {
                setState(() => l2 = event.widths['l2'] ?? l2);
              }
            },
          ),
        ),
      );
    },
  );
}

/// The table, 900 x 220, in a 1000 x 600 window.
Future<_App> _pump(
  WidgetTester tester, {
  bool beforeGap = true,
  TextDirection direction = TextDirection.ltr,
}) async {
  final app = _App();
  addTearDown(app.leading.dispose);
  await pumpApp(
    tester,
    Align(
      alignment: Alignment.topLeft,
      child: RepaintBoundary(
        key: _shot,
        child: SizedBox(
          width: 900,
          height: 220,
          child: app.build(beforeGap: beforeGap),
        ),
      ),
    ),
    size: const Size(1000, 600),
    direction: direction,
  );
  return app;
}

class _Shot {
  _Shot(this.width, this.height, this.bytes);

  final int width;
  final int height;
  final ByteData bytes;

  Color at(int x, int y) {
    final i = (y * width + x) * 4;
    return Color.fromARGB(
      bytes.getUint8(i + 3),
      bytes.getUint8(i),
      bytes.getUint8(i + 1),
      bytes.getUint8(i + 2),
    );
  }

  /// The y range where [color] is drawn at pixel column [x].
  (int, int)? run(Color color, int x) {
    int? first;
    int? last;
    for (var y = 0; y < height; y++) {
      if (at(x, y) == color) {
        first ??= y;
        last = y;
      }
    }
    return first == null ? null : (first, last!);
  }

  /// Pixel columns where [color] runs at least [length] tall.
  List<int> columns(Color color, {int length = 150}) => [
    for (var x = 0; x < width; x++)
      if (run(color, x) case (final top, final bottom)
          when bottom - top >= length)
        x,
  ];
}

Future<_Shot> _capture(WidgetTester tester) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_shot),
  );
  late _Shot shot;
  await tester.runAsync(() async {
    final image = await boundary.toImage();
    final bytes = (await image.toByteData())!;
    shot = _Shot(image.width, image.height, bytes);
    image.dispose();
  });
  return shot;
}

/// Expects a [color] line at pixel [x] from the header's top through the
/// body (the table is 220 tall: header 100, three rows 120).
void _expectFullLine(_Shot shot, int x, {Color color = _column}) {
  final run = shot.run(color, x);
  expect(run, isNotNull, reason: 'no line at $x');
  expect(run!.$1, 0, reason: 'line at $x starts at $run');
  expect(run.$2, greaterThanOrEqualTo(218), reason: 'line at $x: $run');
}

void _run1() {
  testWidgets('closes the last column of a region wider than its columns', (
    tester,
  ) async {
    await _pump(tester);
    final shot = await _capture(tester);
    // l2 ends at 200 (leading region 0-300) and t1 at 760 (trailing region
    // 660-860): each gets one line, header top to the last row.
    _expectFullLine(shot, 199);
    _expectFullLine(shot, 759);
    // Column lines: l1 | l2, l2's end, m1..m3, t1's end and the trailing
    // region's end against q. m4 overflows the body: no line of its own.
    expect(shot.columns(_column), [99, 199, 399, 499, 599, 759, 859]);
    // The regions' edges keep only their pinned line: nothing doubled.
    expect(shot.columns(_pin), [299, 660]);
    // Nothing blue in a region's blank part.
    for (final x in [200, 201, 250, 298, 760, 761, 800, 858]) {
      expect(shot.run(_column, x), isNull, reason: 'x $x');
    }
  });

  testWidgets('off (the default) leaves the region end open', (tester) async {
    await _pump(tester, beforeGap: false);
    final shot = await _capture(tester);
    expect(shot.columns(_column), [99, 399, 499, 599, 859]);
    expect(const MzTableBorder().columnBeforeGap, isFalse);
    expect(
      const MzTableBorder().copyWith(columnBeforeGap: true),
      const MzTableBorder(columnBeforeGap: true),
    );
    expect(
      const MzTableBorder(columnBeforeGap: true),
      isNot(const MzTableBorder()),
    );
  });

  testWidgets('follows a resize, live and after it; none once filled', (
    tester,
  ) async {
    final app = await _pump(tester);
    // Drag l2's edge (x 200) from the leaf header.
    final gesture = await tester.startGesture(const Offset(198, 80));
    await gesture.moveBy(const Offset(20, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(30, 0));
    await tester.pump();
    // The drag's preview; the app's width follows at its end.
    expect(solutionOf(tester).widthById['l2'], 150);
    expect(app.l2, 100);
    var shot = await _capture(tester);
    _expectFullLine(shot, 249);
    expect(shot.run(_column, 199), isNull);
    // Up to the region's edge: its pinned line closes l2 alone.
    await gesture.moveBy(const Offset(50, 0));
    await tester.pump();
    expect(solutionOf(tester).widthById['l2'], 200);
    shot = await _capture(tester);
    expect(shot.columns(_column), [99, 399, 499, 599, 759, 859]);
    expect(shot.columns(_pin), [299, 660]);
    await gesture.up();
    await tester.pumpAndSettle();
    // The app applied the End.
    expect(app.l2, 200);
    shot = await _capture(tester);
    expect(shot.columns(_column), [99, 399, 499, 599, 759, 859]);

    // Past it the region scrolls: no line at any offset, the end included.
    app.setL2(260);
    await tester.pump();
    shot = await _capture(tester);
    expect(shot.columns(_column).where((x) => x < 300), [99]);
    app.leading.jumpTo(app.leading.position.maxScrollExtent);
    await tester.pump();
    shot = await _capture(tester);
    expect(shot.columns(_column).where((x) => x < 300), [39]);
    expect(shot.columns(_pin), [299, 660]);
  });

  testWidgets('stays at the column edge while the body scrolls', (
    tester,
  ) async {
    await _pump(tester);
    for (final (dx, body) in [
      (30.0, [369, 469, 569]),
      // Past the end (40): m4 ends at the body's edge.
      (100.0, [359, 459, 559]),
    ]) {
      await tester.sendEventToBinding(
        PointerScrollEvent(
          position: const Offset(450, 150),
          scrollDelta: Offset(dx, 0),
        ),
      );
      await tester.pump();
      final shot = await _capture(tester);
      _expectFullLine(shot, 199);
      _expectFullLine(shot, 759);
      expect(
        shot.columns(_column).where((x) => x > 300 && x < 660),
        body.where((x) => x > 300),
      );
      expect(shot.columns(_pin), [299, 660]);
    }
    // Scrolled to the end, m4 ends at the body's edge: no line of its own.
    final shot = await _capture(tester);
    expect(shot.run(_column, 659), isNull);
  });

  testWidgets('right to left: at the physical left edge of the column', (
    tester,
  ) async {
    await _pump(tester, direction: TextDirection.rtl);
    final shot = await _capture(tester);
    // Mirrored: l2 at 700-800 (region 600-900), t1 at 140-240 (region
    // 40-240, q at 0-40).
    _expectFullLine(shot, 700);
    _expectFullLine(shot, 140);
    expect(shot.columns(_column), [40, 140, 300, 400, 500, 700, 800]);
    expect(shot.columns(_pin), [239, 600]);
  });

  group('one row', () {
    /// f1 f2 in a [leadingCap] wide leading scroll area, b1 b2 in the
    /// body, t1 in a 150 wide trailing scroll area; 800 wide, no header.
    Future<RenderMzTableRow> pump(
      WidgetTester tester, {
      required double leadingCap,
      required bool beforeGap,
      required bool painted,
      required void Function() onBuild,
    }) async {
      MzColumn column(String id, MzColumnPin pin) => MzColumn(
        id: id,
        width: const MzColumnWidth.fixed(100),
        pin: pin,
        text: painted ? (_) => id : null,
        cellBuilder: painted
            ? null
            : (_, _) {
                onBuild();
                return const SizedBox.expand();
              },
      );
      await pumpApp(
        tester,
        Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 800,
            height: 40,
            child: MzTableTheme(
              data: MzTableThemeData(
                dataRowHeight: 40,
                border: MzTableBorder(
                  column: const BorderSide(),
                  columnAtRegionEnds: false,
                  columnBeforeGap: beforeGap,
                ),
                scrollbars: const MzTableScrollbars(horizontal: false),
              ),
              child: MzTable.builder(
                rowCount: 1,
                header: null,
                columns: [
                  column('f1', MzColumnPin.leadingScrollArea),
                  column('f2', MzColumnPin.leadingScrollArea),
                  column('b1', MzColumnPin.none),
                  column('b2', MzColumnPin.none),
                  column('t1', MzColumnPin.trailingScrollArea),
                ],
                pinning: MzTablePinning(
                  leadingExtent: MzPinExtent.pixels(leadingCap),
                  trailingExtent: const MzPinExtent.pixels(150),
                  fit: MzScrollAreaFit.extent,
                ),
              ),
            ),
          ),
        ),
      );
      return renderRow(tester, dataRow(0));
    }

    PaintPattern lineAt(double x) => paints
      ..something(
        (method, args) =>
            method == #drawLine &&
            args[0] == Offset(x, 0) &&
            args[1] == Offset(x, 40),
      );

    for (final painted in [false, true]) {
      testWidgets('one line per gap (${painted ? 'painted' : 'widgets'})', (
        tester,
      ) async {
        // f1 f2 in 300 (gap 100), b1 b2 300-500 in 300-650 (gap 150),
        // t1 in 650-800 (gap 50).
        var built = 0;
        void count() => built++;
        var row = await pump(
          tester,
          leadingCap: 300,
          beforeGap: false,
          painted: painted,
          onBuild: count,
        );
        // Painted cells build no cell widgets.
        expect(built, painted ? 0 : 5);
        // f1 | f2 and b1 | b2 only.
        expect(row, paintsExactlyCountTimes(#drawLine, 2));
        row = await pump(
          tester,
          leadingCap: 300,
          beforeGap: true,
          painted: painted,
          onBuild: count,
        );
        expect(row, paintsExactlyCountTimes(#drawLine, 5));
        expect(row, lineAt(199.5));
        expect(row, lineAt(499.5));
        expect(row, lineAt(749.5));

        // A leading region its columns fill: no line at its end.
        row = await pump(
          tester,
          leadingCap: 200,
          beforeGap: true,
          painted: painted,
          onBuild: count,
        );
        expect(row, paintsExactlyCountTimes(#drawLine, 4));
        expect(row, isNot(lineAt(199.5)));
      });
    }
  });
}

// ---- columns/mz_column_plan_test.dart ----
// The display order of a plan: one list while the plan holds (tables ask
// for it per cell), a new order with new columns, and the plain pins and
// scroll areas where the rows show them.
//
// The 1:1 port of test/legacy/columns/mz_column_plan_test.dart.
// The legacy layout's setters (setPin) are a new plan of the app's new
// columns (blueprint §2.3: the plan is a value). The resize preview part
// of the first test waits for resize (stage 6).

void _run2() {
  test('displayLeaves stays the same list while the columns hold', () {
    final plan = MzColumnPlan(const [
      MzColumn(id: 'a'),
      MzColumn(
        id: 'p',
        width: MzColumnWidth.fixed(80),
        pin: MzColumnPin.leading,
      ),
      MzColumn(id: 'b', width: MzColumnWidth.resizable(100)),
    ]);
    final shown = plan.displayLeavesAt(600);
    expect([for (final c in shown) c.id], ['p', 'a', 'b']);
    expect(plan.displayLeavesAt(600), same(shown));
    expect(() => shown.add(shown.first), throwsUnsupportedError);
  });

  test('displayLeaves follows a new order', () {
    List<Object> ids(MzColumnPin a) => [
      for (final c in MzColumnPlan([
        MzColumn(id: 'a', pin: a),
        const MzColumn(id: 'p', pin: MzColumnPin.leading),
        const MzColumn(id: 'b'),
      ]).displayLeavesAt(600))
        c.id,
    ];
    expect(ids(MzColumnPin.none), ['p', 'a', 'b']);
    expect(ids(MzColumnPin.trailing), ['p', 'b', 'a']);
    expect(ids(MzColumnPin.none), ['p', 'a', 'b']);
  });

  test('displayLeaves puts plain pins and scroll areas where they show', () {
    // The rows lay the plain pins out at the leading edge, then the
    // leading scroll area; at the trailing edge the scroll area, then
    // the plain pins.
    final plan = MzColumnPlan(const [
      MzColumn(id: 'f', pin: MzColumnPin.leadingScrollArea),
      MzColumn(id: 'p', pin: MzColumnPin.leading),
      MzColumn(id: 'b'),
      MzColumn(id: 't', pin: MzColumnPin.trailing),
      MzColumn(id: 'g', pin: MzColumnPin.trailingScrollArea),
    ]);
    final shown = [for (final c in plan.displayLeavesAt(800)) c.id];
    expect(shown, ['p', 'f', 'b', 'g', 't']);
    final result = plan.solve(800);
    final starts = [for (final id in shown) result.spanOf(id)!.$1];
    expect(starts, orderedEquals([...starts]..sort()));
  });
}

// ---- columns/mz_column_plan_test.dart ----
// A fit column's off-screen sample is measured again as the rows change
// (the rows stamp, the off-screen pass that re-reads heights; contract
// A6), so a table without a `dataVersion` follows new rows: a long value
// in the sample widens the column, its removal lets it fit again (M10-2).
// The rows on screen are measured on every build
// (mz_column_resizing_fit_test).

void _run3() {
  testWidgets('a fit column follows its sample without any dataVersion', (
    tester,
  ) async {
    var values = List.generate(200, (i) => 'x');
    final columns = [
      MzColumn(
        id: 'a',
        width: const MzColumnWidth.fixed(80),
        text: (i) => 'a$i',
      ),
      MzColumn(
        id: 'fit',
        width: const MzColumnWidth.fit(),
        text: (i) => values[i],
      ),
    ];
    Future<double> fitWidth() async {
      await pumpTable(
        tester,
        MzTable(
          delegate: MzTableBuilderDelegate(rowCount: 200, rowKey: (i) => i),
          columns: columns,
        ),
      );
      return cellRect(tester, dataRow(0), 'fit')!.width;
    }

    final before = await fitWidth();
    // Row 60 is in the first-100 sample, off screen.
    values = List.generate(200, (i) => i == 60 ? 'a very long value' : 'x');
    final grown = await fitWidth();
    values = List.generate(200, (i) => 'x');
    final after = await fitWidth();
    expect(grown, greaterThan(before), reason: 'a long value in the sample');
    expect(after, before, reason: 'the long value is gone: it fits again');
  });
}

// ---- columns/mz_column_plan_test.dart ----
// Flex columns fill the body exactly with their edges on whole logical
// pixels, and share it the CSS flexbox way: the bounds broken the most
// freeze first, so the widths do not depend on the columns' order.
//
// The 1:1 port of test/legacy/columns/mz_column_plan_test.dart (the
// legacy MzTableColumns.resolve is MzColumnPlan.solve).

MzColumnSolution _resolve(List<MzColumn> columns, double width) =>
    MzColumnPlan(columns).solve(width);

/// The trailing edge of each body column, in body order.
List<double> _edges(MzColumnSolution r) {
  var edge = 0.0;
  return [for (final id in r.bodyIds) edge += r.widthById[id]!];
}

void _run4() {
  test('flex columns fill the body exactly', () {
    // 385 / 6 summed six times is 385.00000000000006.
    final r = _resolve([for (var i = 0; i < 6; i++) MzColumn(id: i)], 385);
    expect(r.bodyContentWidth, 385);
    expect(_edges(r).last, 385);
  });

  test('flex edges land on whole logical pixels', () {
    final r = _resolve([
      const MzColumn(id: 'f', width: MzColumnWidth.fixed(40)),
      for (var i = 0; i < 3; i++) MzColumn(id: i),
    ], 840);
    // 800 / 3 is 266.67: the edges round, the last column takes the rest.
    expect(_edges(r), [40, 307, 573, 840]);
    expect(r.bodyContentWidth, 840);
  });

  test('a scroll area fills its cap on whole pixels', () {
    final plan = MzColumnPlan([
      for (var i = 0; i < 3; i++)
        MzColumn(id: i, pin: MzColumnPin.leadingScrollArea),
      const MzColumn(id: 'body', width: MzColumnWidth.fixed(100)),
    ], pinning: const MzTablePinning(leadingExtent: MzPinExtent.pixels(200)));
    final r = plan.solve(600);
    expect([for (var i = 0; i < 3; i++) r.widthById[i]], [67, 66, 67]);
  });

  group('bounds freeze whatever the order of the columns', () {
    // In 300: shares of 100 put a and b 40 over their max (80 in all)
    // and c under its min (50 under): the max violations win, a and b
    // freeze at 60 and c takes the 180 left.
    const a = MzColumn(id: 'a', width: MzColumnWidth.flex(maxExtent: 60));
    const b = MzColumn(id: 'b', width: MzColumnWidth.flex(maxExtent: 60));
    const c = MzColumn(id: 'c', width: MzColumnWidth.flex(minExtent: 150));
    for (final order in [
      [a, b, c],
      [c, a, b],
      [b, c, a],
    ]) {
      test(order.map((c) => c.id).join(), () {
        final r = _resolve(order, 300);
        expect(r.widthById, {'a': 60, 'b': 60, 'c': 180});
        expect(r.bodyContentWidth, 300);
      });
    }
  });

  test('min violations freeze first when they outweigh the max ones', () {
    // Shares of 100: a is 100 under its min, b 50 over its max: a freezes
    // at 200, b and c share 100 (50 each, under b's max of 50).
    final r = _resolve(const [
      MzColumn(id: 'b', width: MzColumnWidth.flex(maxExtent: 50)),
      MzColumn(id: 'c'),
      MzColumn(id: 'a', width: MzColumnWidth.flex(minExtent: 200)),
    ], 300);
    expect(r.widthById, {'a': 200, 'b': 50, 'c': 50});
  });

  group('pinned flex', () {
    test('pinned flex columns share the free space with body flex', () {
      final plan = MzColumnPlan(const [
        MzColumn(
          id: 'name',
          width: MzColumnWidth.flex(minExtent: 100, maxExtent: 300),
          pin: MzColumnPin.leading,
        ),
        MzColumn(id: 'fixed', width: MzColumnWidth.fixed(200)),
        MzColumn(id: 'rest'),
      ]);
      // Free space 800 - 200 = 600, two flex units: name 300, rest 300.
      final r = plan.solve(800);
      expect(r.widthById['name'], 300);
      expect(r.leadingPinnedWidth, 300);
      expect(r.widthById['rest'], 300);
      // Narrow: name clamps at its minimum.
      final narrow = plan.solve(300);
      expect(narrow.widthById['name'], 100);
    });

    test('pinned percent columns take a fraction of the viewport', () {
      final plan = MzColumnPlan(const [
        MzColumn(
          id: 'p',
          width: MzColumnWidth.fraction(0.25),
          pin: MzColumnPin.leading,
        ),
        MzColumn(id: 'b', width: MzColumnWidth.fixed(100)),
      ]);
      expect(plan.solve(400).widthById['p'], 100);
    });
  });
}

// ---- columns/mz_column_plan_test.dart ----
// An app that builds its columns inline in build() (a new list of equal
// columns each build, as most Flutter code does) against one that holds
// them, at 100,000 rows, painted or with 5 widget columns: a plain parent
// rebuild and a resize step the app rebuilds on cost O(visible) either
// way (audit 7 P7-11: the matrix holds one list, so it never measured
// this). Ported from the audit 7 repro perf/inline_columns_cost_test.dart,
// with resizable columns so the resize step resizes (P7-5).

void _run5() {
  for (final inline in [false, true]) {
    for (final widgetCells in [false, true]) {
      final name =
          '${inline ? 'inline' : 'held'} columns, '
          '${widgetCells ? '5 widget columns' : 'painted'}';
      List<MzColumnNode> make() => [
        for (var c = 0; c < columnCountBig; c++)
          MzColumn(
            id: 'c$c',
            title: 'C$c',
            width: const MzColumnWidth.resizable(120),
            text: (r) {
              Calls.text++;
              return bigRows[r].at(c);
            },
            cellBuilder: widgetCells && c % 6 == 5
                ? (context, cell) => Text(bigRows[cell.row].at(c))
                : null,
          ),
      ];
      var updates = 0;
      Future<HostState> mount(WidgetTester tester) async {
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
        updates = 0;
        final held = make();
        final key = GlobalKey<HostState>();
        await pumpApp(
          tester,
          Host(
            key: key,
            builder: (context, h) => MzTable.builder(
              rowCount: rowCountBig,
              columns: inline ? make() : held,
              itemExtent: rowH,
              navigation: const MzTableNavigation.cells(),
              columnResizing: MzColumnResizing(
                onResize: (e) {
                  if (e is MzColumnResizeUpdate) updates++;
                  h.update();
                },
              ),
            ),
          ),
          size: viewSize,
        );
        return key.currentState!;
      }

      // O(visible), in the matrix's unit (ActionBudget, in units of
      // ActionTarget.shownRows): each data row the table mounts, its cache
      // area included, read, built, laid out and painted a bounded number
      // of times; the header is in the budget's header slack, so a row
      // build counts the data rows built, as the matrix does. New column
      // objects (new closures) build each mounted row once: 29 on screen
      // and 8 in the cache area at this size, as a ListView builds its
      // cached children again for a new item builder.
      void expectVisible(Probe p, int shown) {
        final limit = const ActionBudget().limit(shown);
        final rowBuilds = p.rowBuildItems.where((item) => item != null);
        expect(Calls.text, lessThanOrEqualTo(limit.reads), reason: '$p');
        expect(rowBuilds.length, lessThanOrEqualTo(shown), reason: '$p');
        expect(p.layouts, lessThanOrEqualTo(limit.layouts), reason: '$p');
        expect(p.paints, lessThanOrEqualTo(limit.paints), reason: '$p');
      }

      testWidgets('$name: a parent rebuild costs O(visible)', (tester) async {
        final host = await mount(tester);
        await tester.pump();
        Calls.reset();
        final p = await measureFrame(
          tester,
          () async => host.update(),
          rows: tableRows,
        );
        expect(p.frames, 1);
        final shown = shownDataRows(tester);
        await unmount(tester);
        expectVisible(p, shown);
      });

      testWidgets('$name: a resize step the app rebuilds on costs '
          'O(visible)', (tester) async {
        final host = await mount(tester);
        final g = await tester.startGesture(
          const Offset(239, 15),
          kind: PointerDeviceKind.mouse,
        );
        await g.moveBy(const Offset(20, 0));
        await tester.pump();
        await g.moveBy(const Offset(4, 0));
        await tester.pump();
        Calls.reset();
        final seen = updates;
        final p = await measureFrame(tester, () async {
          await g.moveBy(const Offset(4, 0));
          host.update();
        }, rows: tableRows);
        await g.up();
        await tester.pump();
        final shown = shownDataRows(tester);
        await unmount(tester);
        expect(updates, greaterThan(seen), reason: 'the step resized');
        expectVisible(p, shown);
      });
    }
  }
}

// ---- columns/mz_column_plan_test.dart ----
// Looking a column up by id does not scan the columns: layout code looks
// columns up in loops over the columns (a resize drag), where a scan made
// each event quadratic.
//
// The 1:1 port of test/legacy/columns/mz_column_lookup_test.dart (the
// legacy MzColumns is MzColumnPlan, FL-36). "the first of two columns
// with one id" is rewritten to the plan's contract: two columns of one id
// are an error the plan names (an unknown id still finds nothing).

/// How many times two [_Id]s were compared.
int _compared = 0;

/// An id that counts its comparisons.
@immutable
class _Id {
  const _Id(this.value);
  final int value;

  @override
  bool operator ==(Object other) {
    _compared++;
    return other is _Id && other.value == value;
  }

  @override
  int get hashCode => value.hashCode;
}

void _run6() {
  test('columnById finds a column without comparing every id', () {
    final ids = [for (var i = 0; i < 200; i++) _Id(i)];
    final plan = MzColumnPlan([for (final id in ids) MzColumn(id: id)]);
    expect(plan.columnById(ids.last)?.id, same(ids.last));
    _compared = 0;
    for (final id in ids) {
      expect(plan.columnById(id)?.id, same(id));
    }
    expect(_compared, lessThan(ids.length * 2));
  });

  test('two columns with one id are an error; an unknown id finds none', () {
    expect(
      () => MzColumnPlan(const [
        MzColumn(id: 'a', width: MzColumnWidth.fixed(1)),
        MzColumn(id: 'a', width: MzColumnWidth.fixed(2)),
      ]),
      throwsA(
        isA<FlutterError>().having((e) => e.message, 'message', contains('a')),
      ),
    );
    final plan = MzColumnPlan(const [
      MzColumn(id: 'a', width: MzColumnWidth.fixed(1)),
    ]);
    expect(plan.columnById('a')?.width, const MzColumnWidth.fixed(1));
    expect(plan.columnById('b'), isNull);
  });
}

// ---- columns/mz_column_plan_test.dart ----
// MzPinBudget.minimizeFirst in the plan and under resizes: the budget
// turns the innermost minimizable pinned columns into strips before it
// releases any, more as the pinned columns grow and back as they fit; a
// cascade resize of a pinned column grows by the room the strips make and
// stops there; a narrower window makes strips in the same frame; a click
// down a budget strip opens it, the resizable pinned columns before it
// giving up the room (MzColumnResizeReason.restore). Ported from
// test/legacy/columns/mz_column_plan_test.dart.

const MzColumnPin _pin_7 = MzColumnPin.leading;

const _budget = MzPinBudget(
  maxLeading: MzPinExtent.pixels(500),
  minimizeFirst: true,
);

/// The app's widths, by column id.
class _Widths {
  _Widths({double scope = 200})
    : widths = {'scope': scope, 'f1': 100, 'f2': 100, 'f3': 100};

  final Map<String, double> widths;
  final ends = <MzColumnResizeEnd>[];

  MzColumnWidth _width(String id) => MzColumnWidth.resizable(
    widths[id]!,
    minExtent: 50,
    maxExtent: id == 'scope' ? 600 : 300,
  );

  MzColumn _field(String id) => MzColumn(
    id: id,
    title: id,
    width: _width(id),
    pin: _pin_7,
    text: (i) => '$id$i',
    actions: const {...MzColumnAction.defaults, MzColumnAction.minimize},
  );

  /// Scope (one wide column) and Fields (three minimizable columns)
  /// pinned at the leading edge, then a body column.
  List<MzColumnNode> columns() => [
    MzColumnGroup(
      id: 'scope-group',
      label: 'Scope',
      children: [
        MzColumn(
          id: 'scope',
          title: 'scope',
          width: _width('scope'),
          pin: _pin_7,
          text: (i) => 'scope$i',
        ),
      ],
    ),
    MzColumnGroup(
      id: 'fields',
      label: 'Fields',
      children: [_field('f1'), _field('f2'), _field('f3')],
    ),
    MzColumn(
      id: 'body',
      title: 'body',
      width: const MzColumnWidth.fixed(1000),
      text: (i) => 'body$i',
    ),
  ];

  void apply(MzColumnResizeEnd end) {
    ends.add(end);
    for (final MapEntry(:key, :value) in end.widths.entries) {
      widths[key as String] = value;
    }
  }
}

MzColumnSolution _solve(_Widths widths, {MzPinBudget budget = _budget}) =>
    MzColumnPlan(
      widths.columns(),
      pinning: MzTablePinning(budget: budget),
    ).solve(1000);

void _run7() {
  group('MzPinBudget.minimizeFirst', () {
    test('minimizes the innermost minimizable columns, keeping them '
        'pinned', () {
      // 250 + 300 = 550 > 500: f3 (innermost) becomes a 44px strip.
      final r = _solve(_Widths(scope: 250));
      expect(r.leadingIds, ['scope', 'f1', 'f2', 'f3']);
      expect(r.budgetMinimizedIds, {'f3'});
      expect(r.widthById['f3'], 44);
    });

    test('minimizes more as the pinned columns grow and restores them '
        'once they fit', () {
      expect(_solve(_Widths()).budgetMinimizedIds, isEmpty);
      // 360 + 300: f3, then f2, then f1 (360 + 132 = 492) become strips.
      expect(_solve(_Widths(scope: 360)).budgetMinimizedIds, {
        'f1',
        'f2',
        'f3',
      });
      // 300 + 100 + 100 + 44 = 544 > 500, 300 + 100 + 44 + 44 = 488.
      expect(_solve(_Widths(scope: 300)).budgetMinimizedIds, {'f2', 'f3'});
    });

    test('a new minimizedExtent narrows the budget-minimized columns', () {
      final r = MzColumnPlan(
        _Widths(scope: 250).columns(),
        pinning: const MzTablePinning(budget: _budget, minimizedExtent: 20),
      ).solve(1000);
      expect(r.widthById['f3'], 20);
    });

    test('releases only when minimizing is not enough, with the full '
        'width', () {
      // Strips alone give 420 + 132 > 500: f3, then f2 are released and
      // scroll at their full width (420 + 44 = 464); f1 stays a strip.
      final r = _solve(_Widths(scope: 420));
      expect(r.leadingIds, ['scope', 'f1']);
      expect(r.bodyIds, ['f2', 'f3', 'body']);
      expect(r.widthById['f2'], 100);
      expect(r.widthById['f3'], 100);
      expect(r.budgetMinimizedIds, {'f1'});
    });

    test('without minimizeFirst the budget only releases', () {
      final r = _solve(
        _Widths(scope: 260),
        budget: const MzPinBudget(maxLeading: MzPinExtent.pixels(500)),
      );
      expect(r.budgetMinimizedIds, isEmpty);
      expect(r.bodyIds, ['f3', 'body']);
    });
  });

  test('the growth room counts the strips still possible past a column', () {
    final plan = MzColumnPlan(
      _Widths().columns(),
      pinning: const MzTablePinning(budget: _budget),
    );
    final r = plan.solve(1000);
    // 500 - 500 = 0 free; past scope f1..f3 can give 56 each.
    expect(mzPinnedGrowthRoom(plan, r, 'scope'), 168);
    // Past f1: f2 and f3; nothing past f3.
    expect(mzPinnedGrowthRoom(plan, r, 'f1'), 112);
    expect(mzPinnedGrowthRoom(plan, r, 'f3'), 0);
    expect(mzPinnedGrowthRoom(plan, r, 'body'), double.infinity);
  });

  test('the resize chain uses the pins in effect and skips strips', () {
    final plan = MzColumnPlan(
      _Widths(scope: 250).columns(),
      pinning: const MzTablePinning(budget: _budget),
    );
    final r = plan.solve(1000);
    final chain = mzResizeChainOf(
      plan,
      r,
      plan.displayLeavesAt(1000),
      'f1',
      (_) => true,
    );
    expect([for (final c in chain.before) c.id], ['f1']);
    expect([for (final c in chain.after) c.id], ['f2']);
  });

  group('resizing under a minimizeFirst budget', () {
    Future<void> pump(WidgetTester tester, _Widths app) => pumpTable(
      tester,
      StatefulBuilder(
        builder: (context, setState) => MzTable.builder(
          rowCount: 3,
          columns: app.columns(),
          pinning: const MzTablePinning(budget: _budget),
          columnHiding: MzColumnHiding(onChanged: (_) {}),
          columnResizing: MzColumnResizing(
            behavior: MzResizeBehavior.cascade,
            onResize: (event) {
              if (event is MzColumnResizeEnd) setState(() => app.apply(event));
            },
          ),
        ),
      ),
      size: const Size(1000, 300),
      theme: const MzTableThemeData(dataRowHeight: 40),
    );

    Future<void> drag(WidgetTester tester, double edge, double dx) async {
      // The leaf header row sits below the group band (30 high).
      final g = await tester.startGesture(
        Offset(edge - 2, 45),
        kind: PointerDeviceKind.mouse,
      );
      await g.moveBy(Offset(dx.sign * 20, 0));
      await tester.pump();
      await g.moveBy(Offset(dx - dx.sign * 20, 0));
      await tester.pump();
      await g.up();
      await tester.pump(kDoubleTapTimeout);
    }

    List<String> labels(WidgetTester tester) => [
      for (final element in find.byType(MzStripLabels).evaluate())
        for (final (label, _, _)
            in (element.renderObject! as RenderMzStripLabels).strips)
          label,
    ];

    testWidgets('widening Scope turns the fields into strips, and '
        'narrowing it brings them back', (tester) async {
      final app = _Widths();
      await pump(tester, app);
      await drag(tester, 200, 400);
      // Scope grows by the room the strips make (3 x 56), then stops.
      expect(app.widths['scope'], 368);
      final r = solutionOf(tester);
      expect(r.leadingIds, ['scope', 'f1', 'f2', 'f3']);
      expect(r.budgetMinimizedIds, {'f1', 'f2', 'f3'});
      // Each strip shows its label on its side.
      expect(labels(tester), ['f1', 'f2', 'f3']);
      await drag(tester, 368, -200);
      expect(solutionOf(tester).budgetMinimizedIds, isEmpty);
      expect(labels(tester), isEmpty);
    });

    testWidgets('the last field cannot grow past the budget', (tester) async {
      final app = _Widths();
      await pump(tester, app);
      await drag(tester, 500, 100);
      expect(app.widths['f3'], 100);
      expect(solutionOf(tester).budgetMinimizedIds, isEmpty);
    });

    testWidgets('a click on a strip opens it, making room from the columns '
        'before it', (tester) async {
      final app = _Widths();
      await pump(tester, app);
      await drag(tester, 200, 400);
      expect(solutionOf(tester).budgetMinimizedIds, {'f1', 'f2', 'f3'});
      // A click anywhere down the strip, not only on its label: in the
      // last of the three rows.
      final f2 = solutionOf(tester).spanOf('f2')!;
      await tester.tapAt(Offset((f2.$1 + f2.$2) / 2, 150));
      await tester.pump();
      final r = solutionOf(tester);
      expect(r.budgetMinimizedIds, {'f1', 'f3'});
      expect(r.widthById['f2'], 100);
      // Scope gave up the 56 f2 needed: 368 + 44 + 100 + 44 = 556 > 500,
      // so 368 - 56 = 312.
      expect(app.widths['scope'], 312);
      expect(app.ends.last.reason, MzColumnResizeReason.restore);
      expect(r.leadingPinnedWidth, lessThanOrEqualTo(500));
    });
  });

  testWidgets('a narrower window turns fields into strips in the same '
      'frame', (tester) async {
    final app = _Widths();
    Widget table(double width) => Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: width,
        height: 300,
        child: MzTable.builder(
          rowCount: 3,
          columns: app.columns(),
          pinning: const MzTablePinning(
            budget: MzPinBudget(
              minBody: MzPinExtent.fraction(0.5),
              minimizeFirst: true,
            ),
          ),
        ),
      ),
    );
    await pumpApp(tester, table(1200), size: const Size(1400, 600));
    List<String> labels() => [
      for (final element in find.byType(MzStripLabels).evaluate())
        for (final (label, _, _)
            in (element.renderObject! as RenderMzStripLabels).strips)
          label,
    ];
    expect(labels(), isEmpty);
    // About 400 for the pinned side: f3 and f2 become strips, at once.
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: table(800))));
    expect(solutionOf(tester).budgetMinimizedIds, {'f2', 'f3'});
    expect(labels(), ['f2', 'f3']);
    // Their cells paint nothing.
    expect(columnTexts(tester, 'f3').whereType<String>(), isEmpty);
    expect(columnTexts(tester, 'f1').whereType<String>(), isNotEmpty);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: table(1200))));
    expect(labels(), isEmpty);
    expect(columnTexts(tester, 'f3').whereType<String>(), isNotEmpty);
  });

  test('mzResolveFlex precision, leavesById/leafIndexById, and toString', () {
    // Huge flex value clamped to maxExtent must not produce NaN.
    const flexes = [
      MzFlexColumnWidth(flex: 1e17, maxExtent: 100),
      MzFlexColumnWidth(),
      MzFlexColumnWidth(),
    ];
    final out = Float64List(3)..fillRange(0, 3, double.nan);
    mzResolveFlex(out, (i) => flexes[i], 100);
    expect(out, [100.0, 0.0, 0.0]);
    expect(out.every((w) => w.isFinite), isTrue);

    // skip callback leaves skipped slot untouched and splits remaining space.
    final zero = Float64List.fromList([0, double.nan]);
    mzResolveFlex(
      zero,
      (i) => const MzFlexColumnWidth(minExtent: 10),
      100,
      skip: (i) => i == 0,
      snap: false,
    );
    expect(zero[0], 0.0);
    expect(zero[1], 100.0);

    final preview = ValueNotifier<MzColumnPreview?>(
      const MzColumnPreview(order: ['b', 'a']),
    );
    addTearDown(preview.dispose);
    final plan = MzColumnPlan.previewed(const [
      MzColumn(id: 'a', width: MzColumnWidth.fixed(100)),
      MzColumn(id: 'b', width: MzColumnWidth.fixed(100)),
    ], preview: preview);
    expect(plan.leavesById['a']?.id, 'a');
    expect(plan.leavesById['b']?.id, 'b');
    expect(plan.leafIndexById, {'b': 0, 'a': 1});
    expect(plan.toString(), contains('MzColumnPlan(2 of 2 columns)'));
    expect(preview.value.toString(), contains('MzColumnPreview('));
  });

  testWidgets(
    'fit column measure exception restores plan and RTL flip re-fits',
    (tester) async {
      var throwNow = false;
      var direction = TextDirection.ltr;
      var fitted = true;
      var measureCalls = 0;
      final delegate = _BumpDelegate();
      late StateSetter rebuild;

      await pumpApp(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            return Directionality(
              textDirection: direction,
              child: MzTable(
                delegate: delegate,
                columns: [
                  MzColumn(
                    id: 'a',
                    title: 'Alpha',
                    width: fitted
                        ? const MzColumnWidth.fit()
                        : const MzColumnWidth.fixed(120),
                    measure: (_, row) {
                      measureCalls++;
                      if (throwNow) throw StateError('boom');
                      return direction == TextDirection.ltr ? 110 : 140;
                    },
                    text: (i) => 'val$i',
                  ),
                ],
              ),
            );
          },
        ),
      );
      expect(solutionOf(tester).widthById['a'], greaterThanOrEqualTo(110));
      final beforeRtl = measureCalls;

      // Flipping LTR -> RTL re-samples fit widths.
      rebuild(() => direction = TextDirection.rtl);
      await tester.pump();
      expect(measureCalls, greaterThan(beforeRtl));
      expect(solutionOf(tester).widthById['a'], greaterThanOrEqualTo(140));

      // Removing fit drops its widths.
      rebuild(() => fitted = false);
      await tester.pump();
      expect(solutionOf(tester).widthById['a'], 120);

      // Re-enabling fit then triggering a throwing resolveColumnPlan restores
      // the previous plan cleanly without corrupting state.
      rebuild(() => fitted = true);
      await tester.pump();
      final planning =
          tester.state(find.byType(MzSliverTable)) as MzColumnPlanning;
      final beforeThrow = planning.columnPlan;
      // ignore: invalid_use_of_protected_member, the test calls it as the class does
      planning.invalidateFitWidths();
      throwNow = true;
      expect(planning.resolveColumnPlan, throwsStateError);
      expect(planning.columnPlan, same(beforeThrow));
      throwNow = false;
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('minimizeFirst keeps active edited column out of strips', (
    tester,
  ) async {
    final controller = MzTableController();
    addTearDown(controller.dispose);
    await pumpTable(
      tester,
      MzTable.builder(
        controller: controller,
        rowCount: 2,
        rowKey: (i) => i,
        columns: [
          MzColumn(
            id: 'p1',
            title: 'P1',
            pin: MzColumnPin.leading,
            width: const MzColumnWidth.fixed(100),
            actions: const {
              ...MzColumnAction.defaults,
              MzColumnAction.minimize,
            },
            text: (i) => 'p1-$i',
            editor: (context, cell, draft) => const Text('Ed'),
          ),
          MzColumn(
            id: 'p2',
            title: 'P2',
            pin: MzColumnPin.leading,
            width: const MzColumnWidth.fixed(100),
            actions: const {
              ...MzColumnAction.defaults,
              MzColumnAction.minimize,
            },
            text: (i) => 'p2-$i',
            editor: (context, cell, draft) => const Text('Ed'),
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
            maxLeading: MzPinExtent.pixels(150),
            minimizeFirst: true,
          ),
        ),
        editing: MzTableEditing(onEdit: (_) {}),
      ),
      size: const Size(400, 200),
    );
    expect(solutionOf(tester).budgetMinimizedIds, contains('p2'));
    controller.cursor.value = const MzCellPosition(
      row: 0,
      rowKey: 0,
      column: 'p2',
      active: true,
    );
    await tester.pump();
    expect(planOf(tester).editedColumn, 'p2');
    expect(solutionOf(tester).budgetMinimizedIds, isNot(contains('p2')));
  });

  test('layout-empty MzColumnPreview transitions hit the solve cache', () {
    final preview = ValueNotifier<MzColumnPreview?>(null);
    addTearDown(preview.dispose);
    final plan = MzColumnPlan.previewed([
      MzColumn(id: 'a', width: const MzColumnWidth.fixed(100), text: (_) => ''),
      MzColumn(id: 'b', width: const MzColumnWidth.fixed(100), text: (_) => ''),
    ], preview: preview);
    final baseline = plan.solve(400);
    final baselineLeaves = plan.displayLeaves;

    // Starting a non-displacing drag (null -> draggedId only) hits cache.
    preview.value = const MzColumnPreview(draggedId: 'a');
    expect(identical(plan.solve(400), baseline), isTrue);
    expect(identical(plan.displayLeaves, baselineLeaves), isTrue);

    // Moving the drop target keeps hitting cache.
    preview.value = const MzColumnPreview(
      draggedId: 'a',
      dropTarget: (columnId: 'b', after: true, pin: MzColumnPin.none),
    );
    expect(identical(plan.solve(400), baseline), isTrue);

    // Ending the drag (preview -> null) keeps hitting cache.
    preview.value = null;
    expect(identical(plan.solve(400), baseline), isTrue);

    // A layout-changing preview (widths) invalidates and solves anew.
    preview.value = const MzColumnPreview(widths: {'a': 140});
    expect(identical(plan.solve(400), baseline), isFalse);
    expect(plan.solve(400).widthById['a'], 140);
  });

  testWidgets(
    'non-displacing column drag preview start and end repaint without '
    'dirtying layout on RenderMzTableNode or RenderMzTableRow',
    (tester) async {
      await pumpTable(
        tester,
        MzTable.builder(
          rowCount: 3,
          rowKey: (i) => i,
          itemExtent: 36,
          columns: [
            MzColumn(
              id: 'a',
              title: 'A',
              width: const MzColumnWidth.fixed(120),
              text: (i) => 'a$i',
            ),
            MzColumn(
              id: 'b',
              title: 'B',
              width: const MzColumnWidth.fixed(120),
              text: (i) => 'b$i',
            ),
          ],
          columnReordering: MzColumnReordering(
            displaceColumns: false,
            onReorder: (_) {},
          ),
        ),
        size: const Size(320, 220),
      );

      final node = tester.renderObject<RenderMzTableNode>(
        find.byType(MzTableNode),
      );
      final row = renderRow(tester, dataRow(0));
      final preview =
          planOf(tester).preview! as ValueNotifier<MzColumnPreview?>;

      expect(node.debugNeedsLayout, isFalse);
      expect(row.debugNeedsLayout, isFalse);

      // Start non-displacing drag: null -> MzColumnPreview(draggedId: 'a').
      preview.value = const MzColumnPreview(draggedId: 'a');
      expect(node.debugNeedsLayout, isFalse);
      expect(node.debugNeedsPaint, isTrue);
      expect(row.debugNeedsLayout, isFalse);
      expect(row.debugNeedsPaint, isTrue);
      await tester.pump();

      // Update drop target: node repaints, rows do not even need paint/layout.
      preview.value = const MzColumnPreview(
        draggedId: 'a',
        dropTarget: (columnId: 'b', after: true, pin: MzColumnPin.none),
      );
      expect(node.debugNeedsLayout, isFalse);
      expect(node.debugNeedsPaint, isTrue);
      expect(row.debugNeedsLayout, isFalse);
      expect(row.debugNeedsPaint, isFalse);
      await tester.pump();

      // End drag: MzColumnPreview(...) -> null repaints without layout.
      preview.value = null;
      expect(node.debugNeedsLayout, isFalse);
      expect(node.debugNeedsPaint, isTrue);
      expect(row.debugNeedsLayout, isFalse);
      expect(row.debugNeedsPaint, isTrue);
      await tester.pump();
    },
  );

  test('MzColumnPlan.hasMinimized caches leaf minimized state cleanly', () {
    final none = MzColumnPlan(const [
      MzColumn(id: 'a', width: MzColumnWidth.fixed(100)),
      MzColumn(id: 'b', width: MzColumnWidth.fixed(100)),
    ]);
    expect(none.hasMinimized, isFalse);
    expect(none.hasMinimized, isFalse);

    final some = MzColumnPlan(const [
      MzColumn(id: 'a', width: MzColumnWidth.fixed(100)),
      MzColumn(id: 'b', width: MzColumnWidth.fixed(100), minimized: true),
    ]);
    expect(some.hasMinimized, isTrue);
    expect(some.hasMinimized, isTrue);
  });
}

final class _BumpDelegate extends MzTableDelegate {
  int version = 0;

  @override
  int get rowCount => 2;

  @override
  Object get dataVersion => version;
}
