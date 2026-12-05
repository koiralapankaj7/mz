import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';

import '../support/table_harness.dart';

void main() {
  _run0(); // mz_table_pinning_budget
  _run1(); // mz_table_pinning_region
}

// ---- pinning/mz_table_pinning_budget_test.dart ----
// The table's pin settings (MzTablePinning) reach its column plan: a pin
// budget, scroll area caps and fits, and the minimized extent apply in
// the frame they change, and a setting not given is the default.
//
// Ported 1:1 from test/legacy/pinning/mz_table_pinning_budget_test.dart:
// the legacy controller's layout settings are the plan's (planOf), rows by
// index. Not here: the minimized strip's "Restore column" tooltip lines
// of "a new pinBudget or minimizedExtent re-lays out the rows in the same
// frame, telling no one" (the minimized strips, built beside this port),
// and "the cursor steps to a released trailing pin where it paints" (the
// cell cursor, stage 3). The legacy check that no layout listener is told
// has no listener to count: the plan is a value.

const _pin = MzColumnPin.leading;

MzColumn _widgetColumn(
  String id,
  double width, {
  MzColumnPin pin = MzColumnPin.none,
  Set<MzColumnAction> actions = MzColumnAction.defaults,
}) => MzColumn(
  id: id,
  title: id,
  width: MzColumnWidth.fixed(width),
  pin: pin,
  actions: actions,
  cellBuilder: (_, cell) => Text('$id${cell.row}'),
);

// Two pinned columns (p2 can be minimized) and two body columns.
final List<MzColumnNode> _columns = [
  _widgetColumn('p1', 200, pin: _pin),
  _widgetColumn(
    'p2',
    200,
    pin: _pin,
    actions: const {
      MzColumnAction.resize,
      MzColumnAction.reorder,
      MzColumnAction.pin,
      MzColumnAction.hide,
      MzColumnAction.minimize,
      MzColumnAction.select,
      MzColumnAction.menu,
    },
  ),
  _widgetColumn('b1', 300),
  _widgetColumn('b2', 300),
];

// 400 pinned: over 300, so p2 shows as a strip.
const _budget = MzPinBudget(
  maxLeading: MzPinExtent.pixels(300),
  minimizeFirst: true,
);

Widget _host(Widget table) => MaterialApp(
  home: Align(
    alignment: Alignment.topLeft,
    child: SizedBox(width: 800, height: 300, child: table),
  ),
);

Widget _table({
  MzPinBudget? pinBudget,
  MzPinExtent? leadingScrollAreaExtent,
  MzScrollAreaFit? scrollAreaFit,
  double? minimizedExtent,
}) => MzTable.builder(
  rowCount: 3,
  rowKey: (i) => i,
  columns: _columns,
  pinning: MzTablePinning(
    budget: pinBudget,
    leadingExtent: leadingScrollAreaExtent,
    fit: scrollAreaFit,
    minimizedExtent: minimizedExtent,
  ),
);

/// The cell's start padding: where p1's text starts.
double _padding(WidgetTester tester) => tester.getTopLeft(find.text('p10')).dx;

void _run0() {
  testWidgets('the table takes its layout settings as parameters', (
    tester,
  ) async {
    const extent = MzPinExtent.pixels(120);
    await tester.pumpWidget(
      _host(
        MzTable.builder(
          rowCount: 1,
          rowKey: (i) => i,
          columns: _columns,
          pinning: const MzTablePinning(
            budget: _budget,
            leadingExtent: extent,
            trailingExtent: extent,
            fit: MzScrollAreaFit.extent,
            leadingFit: MzScrollAreaFit.content,
            trailingFit: MzScrollAreaFit.extent,
            minimizedExtent: 30,
          ),
        ),
      ),
    );
    final layout = planOf(tester);
    expect(layout.pinBudget, _budget);
    expect(layout.leadingScrollAreaExtent, extent);
    expect(layout.trailingScrollAreaExtent, extent);
    expect(layout.scrollAreaFit, MzScrollAreaFit.extent);
    expect(layout.leadingScrollAreaFit, MzScrollAreaFit.content);
    expect(layout.trailingScrollAreaFit, MzScrollAreaFit.extent);
    expect(layout.minimizedExtent, 30);
    // p2 is a 30 wide strip from the first frame.
    expect(tester.getTopLeft(find.text('b10')).dx, 230 + _padding(tester));
  });

  testWidgets('a new pinBudget or minimizedExtent re-lays out the rows in '
      'the same frame, telling no one', (tester) async {
    await tester.pumpWidget(_host(_table()));
    final padding = _padding(tester);
    expect(tester.getTopLeft(find.text('b10')).dx, 400 + padding);

    // One frame: p2 turns into a 44 wide strip in the header and the rows.
    await tester.pumpWidget(_host(_table(pinBudget: _budget)));
    expect(tester.getTopLeft(find.text('b10')).dx, 244 + padding);
    expect(tester.getTopLeft(find.text('b12')).dx, 244 + padding);
    await tester.pumpWidget(
      _host(_table(pinBudget: _budget, minimizedExtent: 60)),
    );
    expect(tester.getTopLeft(find.text('b10')).dx, 260 + padding);
    expect(tester.getTopLeft(find.text('b12')).dx, 260 + padding);
    // And back.
    await tester.pumpWidget(_host(_table(minimizedExtent: 60)));
    expect(tester.getTopLeft(find.text('b10')).dx, 400 + padding);
  });

  testWidgets('a setting applies when it changes; one not given is the '
      'default', (tester) async {
    // The settings are the table's (MzTablePinning), as its columns are.
    const narrow = MzPinExtent.pixels(100);
    await tester.pumpWidget(
      _host(
        _table(
          leadingScrollAreaExtent: narrow,
          scrollAreaFit: MzScrollAreaFit.extent,
          minimizedExtent: 30,
        ),
      ),
    );
    expect(planOf(tester).scrollAreaFit, MzScrollAreaFit.extent);
    expect(planOf(tester).minimizedExtent, 30);
    expect(planOf(tester).leadingScrollAreaExtent, narrow);
    // A rebuild with the same values keeps them.
    await tester.pumpWidget(
      _host(
        _table(
          leadingScrollAreaExtent: narrow,
          scrollAreaFit: MzScrollAreaFit.extent,
          minimizedExtent: 30,
        ),
      ),
    );
    expect(planOf(tester).leadingScrollAreaExtent, narrow);
    // A new value on the table applies; null after a value clears it.
    await tester.pumpWidget(
      _host(_table(leadingScrollAreaExtent: const MzPinExtent.pixels(120))),
    );
    expect(
      planOf(tester).leadingScrollAreaExtent,
      const MzPinExtent.pixels(120),
    );
    expect(planOf(tester).scrollAreaFit, isNot(MzScrollAreaFit.extent));
    expect(planOf(tester).minimizedExtent, isNot(30));
    await tester.pumpWidget(_host(_table()));
    expect(planOf(tester).leadingScrollAreaExtent, isNull);
  });
}

// ---- pinning/mz_table_pinning_budget_test.dart ----
// Scroll areas (MzColumnPin.leadingScrollArea / trailingScrollArea): their
// caps (MzTablePinning.leadingExtent / trailingExtent), fit, pin budgets,
// region end lines, and how they scroll, clip, take wheels and reveal.
//
// The 1:1 port of test/legacy/pinning/mz_table_pinning_budget_test.dart:
// the legacy layout object with settings set on it (`..leadingScrollArea
// Extent = ...`, `setPinBudget`) is an MzColumnPlan of an MzTablePinning;
// a stand-alone MzCellRow is the data row of a one-row MzTable; a scroll
// area's own scroll is leadingAreaDetails' / trailingAreaDetails'
// controller. Waiting for their stage (the ledger names them): "a
// content region follows a resize live, up to its cap" (resize, stage 6)
// and "arrow keys move in the order the regions show" (the cell cursor,
// stage 3).

MzColumn _column(String id, MzColumnPin pin, [double w = 100]) =>
    MzColumn(id: id, width: MzColumnWidth.fixed(w), pin: pin, text: (_) => id);

/// Two plain leading pins (50 each), a leading scroll area of three
/// columns (100 each), body columns, a trailing scroll area of two columns
/// and one plain trailing pin.
List<MzColumnNode> _columns_1() => [
  _column('p1', MzColumnPin.leading, 50),
  _column('p2', MzColumnPin.leading, 50),
  _column('f1', MzColumnPin.leadingScrollArea),
  _column('f2', MzColumnPin.leadingScrollArea),
  _column('f3', MzColumnPin.leadingScrollArea),
  _column('b1', MzColumnPin.none),
  _column('b2', MzColumnPin.none),
  _column('t1', MzColumnPin.trailingScrollArea),
  _column('t2', MzColumnPin.trailingScrollArea),
  _column('q1', MzColumnPin.trailing, 50),
];

/// The leading area capped at 150, the trailing one at 100 (the legacy
/// `_layout()`), with the other settings given.
MzTablePinning _pinning({
  MzPinExtent? leadingExtent = const MzPinExtent.pixels(150),
  MzPinExtent? trailingExtent = const MzPinExtent.pixels(100),
  MzScrollAreaFit? fit,
  MzScrollAreaFit? leadingFit,
  MzScrollAreaFit? trailingFit,
  MzPinBudget? budget,
}) => MzTablePinning(
  leadingExtent: leadingExtent,
  trailingExtent: trailingExtent,
  fit: fit,
  leadingFit: leadingFit,
  trailingFit: trailingFit,
  budget: budget,
);

MzColumnSolution _at(double width, [MzTablePinning? pinning]) =>
    MzColumnPlan(_columns_1(), pinning: pinning ?? _pinning()).solve(width);

/// How far a scroll area scrolls: its columns' width past its shown width.
double _scrollRange(MzColumnSolution result, {bool trailing = false}) =>
    trailing
    ? result.trailingScrollAreaContentWidth - result.trailingScrollAreaWidth
    : result.leadingScrollAreaContentWidth - result.leadingScrollAreaWidth;

/// One data row, [width] wide, of a table over [_columns_1]; widget cells
/// (a tappable box with the column's id) when [taps] is given.
Future<void> _pumpRow(
  WidgetTester tester, {
  required ScrollController leading,
  ScrollController? trailing,
  MzTablePinning? pinning,
  List<String>? taps,
  MzColumnCellBuilder? cellBuilder,
  double width = 800,
  double rowHeight = 40,
  MzTableThemeData? theme,
  MzTableScrollbars? scrollbars,
  MzMergedCells? mergedCells,
}) {
  final builder =
      cellBuilder ??
      (taps == null
          ? null
          : (BuildContext _, MzTableVicinity cell) => GestureDetector(
              onTap: () => taps.add(cell.column as String),
              child: SizedBox.expand(child: Text('${cell.column}')),
            ));
  final columns = [
    for (final c in _columns_1().cast<MzColumn>())
      if (builder == null)
        c
      else
        MzColumn(id: c.id, width: c.width, pin: c.pin, cellBuilder: builder),
  ];
  return tester.pumpWidget(
    MaterialApp(
      home: Material(
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            height: 300,
            child: MzTableTheme.merge(
              data: (theme ?? const MzTableThemeData()).copyWith(
                scrollbars: scrollbars,
              ),
              child: MzTable.builder(
                rowCount: 1,
                columns: columns,
                header: null,
                itemExtent: rowHeight,
                mergedCells: mergedCells,
                pinning: pinning ?? _pinning(),
                leadingAreaDetails: ScrollableDetails.horizontal(
                  controller: leading,
                ),
                trailingAreaDetails: trailing == null
                    ? null
                    : ScrollableDetails.horizontal(controller: trailing),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

(ScrollController, ScrollController) _areas() {
  final leading = ScrollController();
  final trailing = ScrollController();
  addTearDown(leading.dispose);
  addTearDown(trailing.dispose);
  return (leading, trailing);
}

void _run1() {
  test('a capped scroll area keeps its shown width and scroll extent', () {
    final result = _at(800);
    expect(result.leadingScrollAreaStart, 100);
    expect(result.leadingScrollAreaWidth, 150);
    expect(result.leadingScrollAreaContentWidth, 300);
    expect(result.leadingPinnedWidth, 250);
    expect(result.trailingScrollAreaWidth, 100);
    expect(result.trailingPinnedWidth, 150);
    expect(_scrollRange(result), 150);
    expect(_scrollRange(result, trailing: true), 100);
    // Body columns are untouched.
    expect(result.spanOf('b1'), (250.0, 350.0));
  });

  test('a computed cap follows the viewport width', () {
    double third(double viewport) => viewport / 3;
    final pinning = _pinning(leadingExtent: MzPinExtent.resolveWith(third));
    expect(_at(600, pinning).leadingScrollAreaWidth, 200);
    expect(_at(900, pinning).leadingScrollAreaWidth, 300);
    expect(
      MzPinExtent.resolveWith(third),
      MzPinExtent.resolveWith(third),
      reason: 'equal with the same function',
    );
  });

  test('flex columns in a capped scroll area fill the cap', () {
    final columns = [
      const MzColumn(
        id: 'f1',
        width: MzColumnWidth.flex(minExtent: 100, maxExtent: 400),
        pin: MzColumnPin.leadingScrollArea,
      ),
      _column('f2', MzColumnPin.leadingScrollArea),
      for (var i = 0; i < 8; i++) _column('b$i', MzColumnPin.none, 150),
    ];
    MzColumnSolution at(double cap) => MzColumnPlan(
      columns,
      pinning: MzTablePinning(leadingExtent: MzPinExtent.pixels(cap)),
    ).solve(800);
    // The body is wider than the viewport, yet f1 takes the cap's rest.
    final result = at(300);
    expect(result.leadingScrollAreaWidth, 300);
    expect(result.spanOf('f1'), (0.0, 200.0));
    // Clamped to its max when the cap leaves more.
    expect(at(700).spanOf('f1'), (0.0, 400.0));
  });

  test('scroll areas shrink so the pinned sides never overlap', () {
    // Pinned 250 + 150 in 300: the leading region gives up 100 first.
    var result = _at(300);
    expect(result.leadingPinnedWidth + result.trailingPinnedWidth, 300);
    expect(result.leadingScrollAreaWidth, 50);
    expect(result.trailingScrollAreaWidth, 100);
    expect(_scrollRange(result), 250);
    // In 180 both regions give up all they have; plain pins stay.
    result = _at(180);
    expect(result.leadingScrollAreaWidth, 0);
    expect(result.trailingScrollAreaWidth, 30);
    expect(result.leadingPinnedWidth + result.trailingPinnedWidth, 180);
    result = _at(100);
    expect(result.leadingScrollAreaWidth, 0);
    expect(result.trailingScrollAreaWidth, 0);
    expect(result.leadingPinnedWidth, 100);
    expect(result.trailingPinnedWidth, 50);
  });

  group('scroll areas shrink to a pin budget', () {
    test('minBody, once the plain pins are released', () {
      final pinning = _pinning(
        budget: const MzPinBudget(minBody: MzPinExtent.pixels(300)),
      );
      // Pinned 250 + 150 in 600 leaves 200: releasing p2 leaves 250, and
      // the leading region gives up the last 50.
      var result = _at(600, pinning);
      expect(result.leadingIds, ['p1', 'f1', 'f2', 'f3']);
      expect(result.trailingIds, ['t1', 't2', 'q1']);
      expect(result.leadingScrollAreaWidth, 100);
      expect(result.trailingScrollAreaWidth, 100);
      expect(600 - result.leadingPinnedWidth - result.trailingPinnedWidth, 300);
      expect(_scrollRange(result), 200);
      // Wide enough: the regions keep their caps and the pins stay.
      result = _at(800, pinning);
      expect(result.leadingScrollAreaWidth, 150);
      expect(result.leadingIds, ['p1', 'p2', 'f1', 'f2', 'f3']);
    });

    test('maxLeading and maxTrailing', () {
      final result = _at(
        800,
        _pinning(
          budget: const MzPinBudget(
            maxLeading: MzPinExtent.pixels(120),
            maxTrailing: MzPinExtent.pixels(60),
          ),
        ),
      );
      expect(result.leadingIds, ['p1', 'f1', 'f2', 'f3']);
      expect(result.leadingPinnedWidth, 120);
      expect(result.leadingScrollAreaWidth, 70);
      expect(result.trailingPinnedWidth, 60);
      expect(result.trailingScrollAreaWidth, 10);
    });
  });

  test('without a cap the region shows every column', () {
    final result = _at(800, _pinning(leadingExtent: null));
    expect(result.leadingPinnedWidth, 400);
    expect(_scrollRange(result) > 0, isFalse);
  });

  test('by default a region narrower than its cap fits its columns', () {
    final pinning = _pinning(
      leadingExtent: const MzPinExtent.pixels(400),
      trailingExtent: const MzPinExtent.pixels(300),
    );
    expect(
      MzColumnPlan(_columns_1(), pinning: pinning).scrollAreaFit,
      MzScrollAreaFit.content,
    );
    final result = _at(1000, pinning);
    expect(result.leadingScrollAreaWidth, 300);
    expect(result.trailingScrollAreaWidth, 200);
    expect(result.spanOf('b1'), (400.0, 500.0));
  });

  test('MzScrollAreaFit.extent keeps a region as wide as its cap', () {
    var pinning = _pinning(
      leadingExtent: const MzPinExtent.pixels(400),
      trailingExtent: const MzPinExtent.pixels(300),
      fit: MzScrollAreaFit.extent,
    );
    final result = _at(1000, pinning);
    // Plain pins 100, then the leading region 400 (300 of columns, 100
    // blank), so the body starts at 500.
    expect(result.leadingScrollAreaWidth, 400);
    expect(result.leadingScrollAreaContentWidth, 300);
    expect(result.leadingPinnedWidth, 500);
    expect(result.spanOf('f3'), (300.0, 400.0));
    expect(result.spanOf('b1'), (500.0, 600.0));
    // Trailing: the region 300 (200 of columns), then the plain pin.
    expect(result.trailingScrollAreaWidth, 300);
    expect(result.trailingPinnedWidth, 350);
    expect(result.spanOf('t1'), (650.0, 750.0));
    expect(result.spanOf('q1'), (950.0, 1000.0));
    // The blank part of a region is no column.
    expect(result.columnAt(450), isNull);
    expect(_scrollRange(result) > 0, isFalse);

    // A cap below the columns still scrolls them, as with the default.
    pinning = _pinning(
      trailingExtent: const MzPinExtent.pixels(300),
      fit: MzScrollAreaFit.extent,
    );
    expect(_at(1000, pinning).leadingScrollAreaWidth, 150);
    expect(_scrollRange(_at(1000, pinning)), 150);

    // An infinite cap fits the columns.
    pinning = _pinning(
      leadingExtent: const MzPinExtent.pixels(double.infinity),
      trailingExtent: const MzPinExtent.pixels(300),
      fit: MzScrollAreaFit.extent,
    );
    expect(_at(1000, pinning).leadingScrollAreaWidth, 300);

    // The default again.
    pinning = _pinning(
      leadingExtent: const MzPinExtent.pixels(400),
      trailingExtent: const MzPinExtent.pixels(300),
      fit: MzScrollAreaFit.content,
    );
    expect(_at(1000, pinning).leadingScrollAreaWidth, 300);
  });

  testWidgets('columnAtRegionEnds false leaves out a region end line', (
    tester,
  ) async {
    final pinning = _pinning(
      leadingExtent: const MzPinExtent.pixels(400),
      trailingExtent: const MzPinExtent.pixels(300),
      fit: MzScrollAreaFit.extent,
    );
    expect(_at(1000, pinning).regionEndIds, {'f3', 'b2', 't2'});
    final (leading, _) = _areas();

    Future<void> pump({
      required bool atRegionEnds,
      MzMergedCells? mergedCells,
    }) => _pumpRow(
      tester,
      mergedCells: mergedCells,
      leading: leading,
      width: 1000,
      pinning: pinning,
      cellBuilder: (_, _) => const SizedBox.expand(),
      theme: MzTableThemeData(
        border: MzTableBorder(
          column: const BorderSide(),
          columnAtRegionEnds: atRegionEnds,
        ),
      ),
    );

    RenderObject row() => tester.renderObject(dataRow(0));

    tester.view
      ..physicalSize = const Size(1000, 600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // Every cell but the one at the row's end: ten columns, nine lines.
    await pump(atRegionEnds: true);
    expect(row(), paintsExactlyCountTimes(#drawLine, 9));
    // Not after f3, b2 and t2, whose regions continue blank; the
    // trailing region's line moves to its end, against q1.
    await pump(atRegionEnds: false);
    expect(row(), paintsExactlyCountTimes(#drawLine, 7));
    expect(
      row(),
      paints..something(
        (method, args) =>
            method == #drawLine &&
            args[0] == const Offset(949.5, 0) &&
            args[1] == const Offset(949.5, 40),
      ),
    );
    // A cell spanning to a region's end (a merged cell) ends it too: f2
    // covers f3.
    final span = MzMergedCells(
      columnSpan: (_, column) => column.id == 'f2' ? 2 : 1,
    );
    await pump(atRegionEnds: true, mergedCells: span);
    expect(row(), paintsExactlyCountTimes(#drawLine, 8));
    await pump(atRegionEnds: false, mergedCells: span);
    expect(row(), paintsExactlyCountTimes(#drawLine, 6));
  });

  testWidgets('a region tells its listeners when it scrolls, not after '
      'a layout', (tester) async {
    final (leading, _) = _areas();
    var notified = 0;
    leading.addListener(() => notified++);
    // No row shows the area yet: it has no extents.
    expect(leading.hasClients, isFalse);
    await _pumpRow(tester, leading: leading);
    // The extents are the layout's, known as soon as the row laid out;
    // nothing is told after the frame.
    expect(leading.position.maxScrollExtent, 150);
    expect(notified, 0);
    leading.jumpTo(50);
    expect(notified, 1);
    // A wider cap leaves less to scroll: the scroll stays within it as
    // the rows lay out with it, as a scroll position does.
    await _pumpRow(
      tester,
      leading: leading,
      pinning: _pinning(leadingExtent: const MzPinExtent.pixels(280)),
    );
    expect(leading.offset, 20);
    expect(notified, 1);
  });

  testWidgets('scroll area cells scroll inside their region, clipped', (
    tester,
  ) async {
    final (leading, _) = _areas();
    final taps = <String>[];
    await _pumpRow(tester, leading: leading, taps: taps);
    expect(tester.getTopLeft(find.text('f1')).dx, 100);
    expect(tester.getTopLeft(find.text('f2')).dx, 200);
    // Trailing: the region first, then the plain pin.
    expect(tester.getTopLeft(find.text('t1')).dx, 650);
    expect(tester.getTopLeft(find.text('q1')).dx, 750);
    expect(tester.getTopLeft(find.text('b1')).dx, 250);

    leading.jumpTo(100);
    await tester.pump();
    expect(tester.getTopLeft(find.text('f2')).dx, 100);
    expect(tester.getTopLeft(find.text('f3')).dx, 200);
    // The plain pins and the body do not move.
    expect(tester.getTopLeft(find.text('p2')).dx, 50);
    expect(tester.getTopLeft(find.text('b1')).dx, 250);

    // f1 is scrolled out: a tap at the region's start hits f2.
    await tester.tapAt(const Offset(110, 20));
    expect(taps, ['f2']);
    // The part of f3 past the region is not hit: the body column is.
    await tester.tapAt(const Offset(260, 20));
    expect(taps, ['f2', 'b1']);
  });

  testWidgets('a horizontal wheel over a region scrolls only it', (
    tester,
  ) async {
    final (leading, trailing) = _areas();
    await _pumpRow(tester, leading: leading, trailing: trailing);
    await tester.sendEventToBinding(
      const PointerScrollEvent(
        position: Offset(150, 20),
        scrollDelta: Offset(60, 0),
      ),
    );
    await tester.pump();
    expect(leading.offset, 60);
    expect(trailing.offset, 0);
    await tester.sendEventToBinding(
      const PointerScrollEvent(
        position: Offset(700, 20),
        scrollDelta: Offset(500, 0),
      ),
    );
    await tester.pump();
    expect(trailing.offset, 100);
  });

  testWidgets('a mostly vertical wheel over a region leaves it', (
    tester,
  ) async {
    final (leading, _) = _areas();
    await _pumpRow(tester, leading: leading);
    // A trackpad swipe down: a pixel or two of dx with each dy.
    await tester.sendEventToBinding(
      const PointerScrollEvent(
        position: Offset(150, 20),
        scrollDelta: Offset(2, 40),
      ),
    );
    await tester.pump();
    expect(leading.offset, 0);
    await tester.sendEventToBinding(
      const PointerScrollEvent(
        position: Offset(150, 20),
        scrollDelta: Offset(40, 2),
      ),
    );
    await tester.pump();
    expect(leading.offset, 40);
  });

  testWidgets('a cell taking focus scrolls its region to show it', (
    tester,
  ) async {
    final (leading, _) = _areas();
    final focus = FocusNode();
    addTearDown(focus.dispose);
    await _pumpRow(
      tester,
      leading: leading,
      rowHeight: 48,
      cellBuilder: (_, cell) =>
          TextField(focusNode: cell.column == 'f3' ? focus : null),
    );
    focus.requestFocus();
    await tester.pumpAndSettle();
    expect(leading.offset, 150);
  });

  testWidgets('the table scrollbar drags a scroll area', (tester) async {
    final (leading, trailing) = _areas();
    await _pumpRow(
      tester,
      leading: leading,
      trailing: trailing,
      scrollbars: const MzTableScrollbars(thumbVisibility: true),
    );
    // The thumbs fade in, as Flutter's scrollbars do.
    await tester.pumpAndSettle();
    expect(scrollAreaBar(leading), findsOneWidget);
    expect(scrollAreaBar(trailing), findsOneWidget);
    // Leading region: 150 wide over 300 of columns, thumb 75 wide.
    final thumb = scrollAreaThumb(tester, leading);
    expect(thumb.width, 75);
    await tester.dragFrom(thumb.center, const Offset(30, 0));
    await tester.pump();
    expect(leading.offset, closeTo(60, 1));
  });

  testWidgets('a read-out follows a new cap in the frame it changes', (
    tester,
  ) async {
    final (leading, _) = _areas();
    // The cap is the app's: it gives it as it builds, as a table's
    // MzTablePinning.
    final cap = ValueNotifier<double>(150);
    addTearDown(cap.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: ValueListenableBuilder<double>(
            valueListenable: cap,
            builder: (_, value, _) {
              final pinning = _pinning(
                leadingExtent: MzPinExtent.pixels(value),
              );
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // The area's extents are the plan's, at the rows' width.
                  Builder(
                    builder: (_) {
                      final result = _at(800, pinning);
                      final shown = result.leadingScrollAreaWidth;
                      final content = result.leadingScrollAreaContentWidth;
                      return Text('$shown ${content - shown}');
                    },
                  ),
                  SizedBox(
                    width: 800,
                    height: 100,
                    child: MzTable.builder(
                      rowCount: 1,
                      columns: _columns_1(),
                      header: null,
                      itemExtent: 40,
                      pinning: pinning,
                      leadingAreaDetails: ScrollableDetails.horizontal(
                        controller: leading,
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
    expect(find.text('150.0 150.0'), findsOneWidget);
    expect(leading.position.maxScrollExtent, 150);
    cap.value = 200;
    await tester.pump();
    // The region's extents are the plan's: right as the rows lay out
    // with the new cap, not a frame later.
    expect(find.text('200.0 100.0'), findsOneWidget);
    expect(leading.position.maxScrollExtent, 100);
  });

  testWidgets('a scroll area thumb follows a new cap', (tester) async {
    final (leading, _) = _areas();
    Future<void> pump(double cap) => _pumpRow(
      tester,
      leading: leading,
      pinning: _pinning(leadingExtent: MzPinExtent.pixels(cap)),
      scrollbars: const MzTableScrollbars(thumbVisibility: true),
    );
    await pump(150);
    await tester.pumpAndSettle();
    double thumb() => scrollAreaThumb(tester, leading).width;
    // 150 of 300 shown over a 150 track.
    expect(thumb(), 75);
    await pump(200);
    // The strip moves with the area in the frame the cap changes; its
    // standard scrollbar repaints for the new extents after that frame, as
    // every Flutter scrollbar does.
    expect(tester.getSize(scrollAreaBar(leading)).width, 200);
    await tester.pump();
    // 200 of 300 over a 200 track.
    expect(thumb(), closeTo(200 * 200 / 300, 0.01));
  });

  group('per-region fit', () {
    test('defaults follow scrollAreaFit', () {
      final plan = MzColumnPlan(_columns_1(), pinning: _pinning());
      expect(plan.leadingScrollAreaFit, isNull);
      expect(plan.trailingScrollAreaFit, isNull);
    });

    test('a content region fits its columns, the other keeps its cap', () {
      var result = _at(
        1000,
        _pinning(
          leadingExtent: const MzPinExtent.pixels(400),
          trailingExtent: const MzPinExtent.pixels(300),
          fit: MzScrollAreaFit.extent,
          leadingFit: MzScrollAreaFit.content,
        ),
      );
      // Leading: its 300 of columns, so the body starts right after them.
      expect(result.leadingScrollAreaWidth, 300);
      expect(result.leadingScrollAreaContentWidth, 300);
      expect(result.spanOf('b1'), (400.0, 500.0));
      // Trailing keeps its exact width (300, 200 of columns).
      expect(result.trailingScrollAreaWidth, 300);
      expect(result.spanOf('t1'), (650.0, 750.0));

      // The other way round.
      result = _at(
        1000,
        _pinning(
          leadingExtent: const MzPinExtent.pixels(400),
          trailingExtent: const MzPinExtent.pixels(300),
          fit: MzScrollAreaFit.extent,
          leadingFit: MzScrollAreaFit.extent,
          trailingFit: MzScrollAreaFit.content,
        ),
      );
      expect(result.leadingScrollAreaWidth, 400);
      expect(result.trailingScrollAreaWidth, 200);
      expect(result.spanOf('t1'), (750.0, 850.0));
      expect(result.spanOf('q1'), (950.0, 1000.0));
    });

    test('an extent override keeps the cap under a content default', () {
      final pinning = _pinning(
        leadingExtent: const MzPinExtent.pixels(400),
        leadingFit: MzScrollAreaFit.extent,
      );
      expect(
        MzColumnPlan(_columns_1(), pinning: pinning).scrollAreaFit,
        MzScrollAreaFit.content,
      );
      final result = _at(1000, pinning);
      expect(result.leadingScrollAreaWidth, 400);
      expect(result.spanOf('b1'), (500.0, 600.0));
    });

    test('a content region wider than its cap scrolls at the cap', () {
      final result = _at(
        800,
        _pinning(
          fit: MzScrollAreaFit.extent,
          leadingFit: MzScrollAreaFit.content,
        ),
      );
      expect(result.leadingScrollAreaWidth, 150);
      expect(result.leadingScrollAreaContentWidth, 300);
      expect(_scrollRange(result), 150);
    });

    test('flex columns fill a content region to its cap', () {
      final result = MzColumnPlan(
        [
          const MzColumn(id: 'f1', pin: MzColumnPin.leadingScrollArea),
          _column('f2', MzColumnPin.leadingScrollArea),
          _column('b0', MzColumnPin.none),
        ],
        pinning: const MzTablePinning(
          leadingExtent: MzPinExtent.pixels(300),
          leadingFit: MzScrollAreaFit.content,
        ),
      ).solve(800);
      expect(result.leadingScrollAreaWidth, 300);
      expect(result.spanOf('f1'), (0.0, 200.0));
      expect(result.spanOf('b0'), (300.0, 400.0));
    });
  });
}
