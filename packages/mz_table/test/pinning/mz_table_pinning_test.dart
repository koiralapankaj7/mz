import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/pinning/mz_table_pinning.dart'
    show mzPinnedTopExtent;
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/scrolling/mz_table_scrollbars.dart'
    show MzTableScrollbarStrip;

import '../support/table_harness.dart';

void main() {
  _run0(); // mz_table_pinning
  _run1(); // mz_table_pinning_column_pin
  _run2(); // mz_table_pinning_events
  _run3(); // mz_table_pinning_handle_column
  _run4(); // mz_table_pinning_pinned_fill
  _run5(); // mz_table_pinning_theme
  _run6(); // mz_table_pinning_table
}

// ---- pinning/mz_table_pinning_test.dart ----
// MzTablePinning: the table's pin settings, a value; MzColumnPinChange
// applies a pin change to the app's columns as a pure function.

void _run0() {
  test('the settings default to no pinned rows and no budget', () {
    const pinning = MzTablePinning();
    expect(pinning.leadingRowCount, 0);
    expect(pinning.trailingRowCount, 0);
    expect(pinning.budget, isNull);
    expect(() => MzTablePinning(leadingRowCount: -1), throwsAssertionError);
  });

  test('a pin change repins and reorders the columns, groups kept', () {
    const columns = <MzColumnNode>[
      MzColumn(id: 'a'),
      MzColumnGroup(
        id: 'g',
        children: [
          MzColumn(id: 'b'),
          MzColumn(id: 'c'),
        ],
      ),
    ];
    final pinned = const MzColumnPinChange({'c': MzColumnPin.leading})
        .applyTo(columns);
    final plan = MzColumnPlan(pinned);
    expect(plan.columnById('c')?.pin, MzColumnPin.leading);
    expect(plan.columnById('a'), same(columns.first));
    expect(plan.parentGroups['c'], 'g');
    final moved = const MzColumnPinChange(
      {},
      order: ['c', 'a', 'b'],
    ).applyTo(columns);
    expect(
      [for (final c in MzColumnPlan(moved).allLeaves) c.id],
      ['c', 'a', 'b'],
    );
  });
}

// ---- pinning/mz_table_pinning_test.dart ----
void _run1() {
  test('a scroll area pin lays out at its edge; the others as themselves', () {
    expect(MzColumnPin.leadingScrollArea.placement, MzColumnPin.leading);
    expect(MzColumnPin.trailingScrollArea.placement, MzColumnPin.trailing);
    for (final pin in [
      MzColumnPin.none,
      MzColumnPin.leading,
      MzColumnPin.trailing,
      MzColumnPin.leadingWhenScrolledPast,
      MzColumnPin.trailingWhenScrolledPast,
    ]) {
      expect(pin.placement, pin);
    }
  });

  test('the body lays out plain and scrolled-past columns', () {
    expect(
      [
        for (final pin in MzColumnPin.values)
          if (pin.isBodyLaid) pin,
      ],
      [
        MzColumnPin.none,
        MzColumnPin.leadingWhenScrolledPast,
        MzColumnPin.trailingWhenScrolledPast,
      ],
    );
  });

  test('a column is not pinned by default', () {
    final column = MzColumn(id: 'a', text: (i) => '$i');
    expect(column.pin, MzColumnPin.none);
    expect(column.copyWith(pin: MzColumnPin.leading).pin, MzColumnPin.leading);
  });
}

// ---- pinning/mz_table_pinning_test.dart ----
// MzTablePinning.onPinChanged (pinning/mz_table_pinning.dart): the column
// menu's pin entries ("Pin up to here" with every column it pins) and the
// column panel's pin choice each report one change, which the app applies
// to its columns; a pin the app sets is never reported.
//
// Ported from test/legacy/pinning/mz_table_pinning_test.dart.

/// The app: its columns, applying every pin change it hears.
class _App extends ChangeNotifier {
  List<MzColumnNode> columns = [
    for (final id in ['name', 'city', 'age'])
      MzColumn(
        id: id,
        title: id,
        width: const MzColumnWidth.fixed(120),
        text: (i) => '$id$i',
      ),
  ];
  final changes = <MzColumnPinChange>[];

  MzTablePinning get pinning => MzTablePinning(
    onPinChanged: (change) {
      changes.add(change);
      columns = change.applyTo(columns);
      notifyListeners();
    },
  );

  void setPin(Object id, MzColumnPin pin) {
    columns = [
      for (final column in columns)
        if (column is MzColumn && column.id == id)
          column.copyWith(pin: pin)
        else
          column,
    ];
    notifyListeners();
  }

  MzColumnPin pinOf(Object id) =>
      columns.whereType<MzColumn>().firstWhere((c) => c.id == id).pin;
}

void _run2() {
  late _App app;
  setUp(() => app = _App());
  tearDown(() => app.dispose());

  Widget table({Widget? beside}) => ListenableBuilder(
    listenable: app,
    builder: (context, _) => Column(
      children: [
        Expanded(
          child: MzTable.builder(
            rowCount: 3,
            columns: app.columns,
            columnMenu: const MzColumnMenu(),
            pinning: app.pinning,
          ),
        ),
        ?beside,
      ],
    ),
  );

  Future<void> choose(WidgetTester tester, Object id, String entry) async {
    final row = renderRow(tester, headerRow());
    await tester.tapAt(
      row.localToGlobal(row.debugCellRects[id]!.center),
      buttons: kSecondaryButton,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(entry));
    await tester.pumpAndSettle();
  }

  testWidgets("the menu's Pin to end, then Unpin", (tester) async {
    await pumpTable(tester, table());
    await choose(tester, 'city', 'Pin to end');
    expect(app.changes.single.pins, {'city': MzColumnPin.trailing});
    expect(app.pinOf('city'), MzColumnPin.trailing);
    app.changes.clear();
    await choose(tester, 'city', 'Unpin');
    expect(app.changes.single.pins, {'city': MzColumnPin.none});
  });

  testWidgets('Pin up to here reports every column it pins', (tester) async {
    await pumpTable(tester, table());
    await choose(tester, 'city', 'Pin up to here');
    final change = app.changes.single;
    expect(change.pins, {
      'name': MzColumnPin.leading,
      'city': MzColumnPin.leading,
    });
    expect(change.columnIds, ['name', 'city']);
  });

  testWidgets("the panel's pin choice reports the same change", (tester) async {
    MzColumnPanelDetails? panel;
    await pumpTable(
      tester,
      table(
        beside: ListenableBuilder(
          listenable: app,
          builder: (context, _) => MzColumnPanel(
            columns: app.columns,
            pinning: app.pinning,
            builder: (context, details) {
              panel = details;
              return const SizedBox(height: 10);
            },
          ),
        ),
      ),
    );
    panel!.setPin!('age', MzColumnPin.leading);
    await tester.pump();
    expect(app.changes.single.pins, {'age': MzColumnPin.leading});
    expect(panel!.pinOf('age').placement, MzColumnPin.leading);
  });

  testWidgets('a pin the app sets is never reported', (tester) async {
    await pumpTable(tester, table());
    app.setPin('city', MzColumnPin.leading);
    await tester.pump();
    expect(app.pinOf('city'), MzColumnPin.leading);
    expect(app.changes, isEmpty);
  });
}

// ---- pinning/mz_table_pinning_test.dart ----
// The row drag handle column is pinned leading by the table, not by the
// app: with no data column pinned it is the only leading pin, and an app
// that unpins every column it has ("Unpin leading columns" over its own
// columns: the new table has no menu-owned pin state) keeps the handle
// pinned, so it never scrolls away with the body. Ported from
// test/legacy/pinning/mz_table_pinning_test.dart.

List<MzColumnNode> _columns({required bool pinFirst}) => [
  for (var c = 0; c < 8; c++)
    MzColumn(
      id: c,
      title: 'C$c',
      width: const MzColumnWidth.fixed(100),
      pin: pinFirst && c == 0 ? MzColumnPin.leading : MzColumnPin.none,
      text: (r) => 'r$r c$c',
    ),
];

void _run3() {
  testWidgets('with only the drag handle pinned there are no leading data '
      'pins, and unpinning the app columns keeps the handle pinned', (
    tester,
  ) async {
    final sideways = ScrollController();
    addTearDown(sideways.dispose);
    Widget table({required bool pinFirst}) => MzTable.builder(
      rowCount: 5,
      rowKey: (i) => i,
      columns: _columns(pinFirst: pinFirst),
      itemExtent: 30,
      horizontalDetails: ScrollableDetails.horizontal(controller: sideways),
      rowReordering: MzRowReordering(
        pickup: MzRowPickup.handle,
        onReorder: (_) {},
      ),
    );
    List<Object> leadingPins() => [
      for (final c in MzSliverTable.planOf(tester.element(dataRow(0))).leaves)
        if (c.pin == MzColumnPin.leading) c.id,
    ];
    await pumpTable(tester, table(pinFirst: true));
    expect(leadingPins(), [MzRowReordering.handleColumnId, 0]);
    // The app unpins its leading columns.
    await pumpTable(tester, table(pinFirst: false));
    expect(leadingPins(), [MzRowReordering.handleColumnId]);
    // Scrolled sideways, the handle stays at the leading edge.
    sideways.jumpTo(200);
    await tester.pump();
    final handle = find.byType(MzRowDragHandle).first;
    expect(tester.getTopLeft(handle).dx, lessThan(32));
  });
}

// ---- pinning/mz_table_pinning_test.dart ----
// The pinned columns' fill (MzTablePinThemeData.fill) under each item
// row. The 1:1 port of
// test/legacy/pinning/mz_table_pinning_test.dart (rows by
// index).

const List<({int id, String name})> _rows = [
  (id: 1, name: 'Ada'),
  (id: 2, name: 'Bo'),
];

const _fill = Color(0xFF00FF00);

void _run4() {
  Future<void> pump(
    WidgetTester tester, {
    Color? fill,
    MzColumnPin pin = MzColumnPin.leading,
    TextDirection direction = TextDirection.ltr,
  }) async {
    final columns = [
      MzColumn(
        id: 'id',
        width: const MzColumnWidth.fixed(100),
        pin: pin,
        text: (i) => '${_rows[i].id}',
      ),
      for (final id in ['a', 'b', 'c', 'd', 'e'])
        MzColumn(
          id: id,
          width: const MzColumnWidth.fixed(150),
          text: (i) => _rows[i].name,
        ),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: direction,
          child: Scaffold(
            body: SizedBox(
              width: 400,
              height: 300,
              child: MzTableTheme.merge(
                data: MzTableThemeData(
                  dataRowHeight: 40,
                  pinTheme: MzTablePinThemeData(fill: fill),
                ),
                child: MzTable.builder(
                  rowCount: _rows.length,
                  rowKey: (i) => _rows[i].id,
                  columns: columns,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  RenderObject table(WidgetTester tester) =>
      tester.renderObject(find.byType(MzTable));

  testWidgets('no fill by default', (tester) async {
    await pump(tester);
    expect(table(tester), isNot(paints..rect(color: _fill)));
  });

  testWidgets('fills the pinned column of each item row', (tester) async {
    await pump(tester, fill: _fill);
    expect(
      table(tester),
      paints
        // Under the 40 high header: the rows' pinned cells.
        ..rect(rect: const Rect.fromLTWH(0, 40, 100, 40), color: _fill)
        ..rect(rect: const Rect.fromLTWH(0, 80, 100, 40), color: _fill),
    );
  });

  testWidgets('fills the trailing side in RTL', (tester) async {
    await pump(tester, fill: _fill, direction: TextDirection.rtl);
    expect(
      table(tester),
      paints..rect(rect: const Rect.fromLTWH(300, 40, 100, 40), color: _fill),
    );
  });

  testWidgets('fills scroll areas too, once', (tester) async {
    await pump(tester, fill: _fill, pin: MzColumnPin.leadingScrollArea);
    expect(
      table(tester),
      paints
        ..rect(rect: const Rect.fromLTWH(0, 40, 100, 40), color: _fill)
        ..rect(rect: const Rect.fromLTWH(0, 80, 100, 40), color: _fill),
    );
    var fills = 0;
    expect(
      table(tester),
      paints..everything((method, args) {
        if (method == #drawRect && (args[1] as Paint).color == _fill) fills++;
        return true;
      }),
    );
    expect(fills, 2);
  });

  testWidgets('no fill without pinned columns', (tester) async {
    await pump(tester, fill: _fill, pin: MzColumnPin.none);
    expect(table(tester), isNot(paints..rect(color: _fill)));
  });

  test('theme copyWith, merge and equality carry the fill', () {
    const theme = MzTableThemeData(pinTheme: MzTablePinThemeData(fill: _fill));
    expect(theme.copyWith().pinTheme.fill, _fill);
    expect(const MzTableThemeData().merge(theme).pinTheme.fill, _fill);
    expect(theme == const MzTableThemeData(), isFalse);
  });

  testWidgets('fills pinned columns on group and footer rows too, not header', (
    tester,
  ) async {
    final entries = <Object?>[
      const MzTableGroup(
        key: 'g1',
        columnId: 'a',
        value: 'Group 1',
        count: 1,
        depth: 0,
        collapsed: false,
      ),
      _rows[0],
    ];
    final columns = [
      MzColumn(
        id: 'id',
        width: const MzColumnWidth.fixed(100),
        pin: MzColumnPin.leading,
        text: (i) => i == 1 ? '${_rows[0].id}' : '',
      ),
      MzColumn(
        id: 'a',
        width: const MzColumnWidth.fixed(200),
        text: (i) => i == 1 ? _rows[0].name : '',
      ),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 300,
            height: 300,
            child: MzTableTheme.merge(
              data: const MzTableThemeData(
                dataRowHeight: 40,
                headerTheme: MzTableRowThemeData(height: 40),
                groupTheme: MzTableRowThemeData(height: 40),
                footerTheme: MzTableRowThemeData(height: 40),
                pinTheme: MzTablePinThemeData(fill: _fill),
              ),
              child: MzTable(
                delegate: _PinnedFillDelegate(entries),
                columns: columns,
                grouping: const MzTableGrouping(pinned: false),
                footer: const MzTableFooter.totals(
                  labelColumn: 'a',
                  label: 'Total',
                  totals: {'id': '1'},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    var fills = 0;
    expect(
      table(tester),
      paints..everything((method, args) {
        if (method == #drawRect && (args[1] as Paint).color == _fill) fills++;
        return true;
      }),
    );
    // Group row (y=40), data row (y=80), and footer row (y=120) — not header.
    expect(fills, 3);
  });

  testWidgets(
    'skips filter row and preserves row hover tint on pinned columns',
    (tester) async {
      const hoverTint = Color(0x33112233);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 300,
              height: 300,
              child: MzTableTheme.merge(
                data: const MzTableThemeData(
                  dataRowHeight: 40,
                  headerTheme: MzTableRowThemeData(height: 40),
                  pinTheme: MzTablePinThemeData(fill: _fill),
                  rowDecoration: WidgetStateMapper({
                    WidgetState.hovered: MzRowDecoration(color: hoverTint),
                  }),
                ),
                child: MzTable.builder(
                  rowCount: 1,
                  rowKey: (i) => i,
                  columns: [
                    MzColumn(
                      id: 'id',
                      width: const MzColumnWidth.fixed(100),
                      pin: MzColumnPin.leading,
                      filterKind: MzFilterInputKind.text,
                      text: (i) => '$i',
                    ),
                    MzColumn(
                      id: 'a',
                      width: const MzColumnWidth.fixed(200),
                      filterKind: MzFilterInputKind.text,
                      text: (i) => 'a$i',
                    ),
                  ],
                  filtering: MzTableFiltering(onChanged: (_) {}),
                ),
              ),
            ),
          ),
        ),
      );
      // Filter row must NOT be painted with pinTheme.fill (only the data row).
      var fills = 0;
      expect(
        table(tester),
        paints..everything((method, args) {
          if (method == #drawRect && (args[1] as Paint).color == _fill) fills++;
          return true;
        }),
      );
      expect(fills, 1);
      // Hovering the data row paints hoverTint over the pinned column as well.
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: Offset.zero);
      await tester.pump();
      await mouse.moveTo(const Offset(50, 96));
      await tester.pump();
      expect(
        table(tester),
        paints
          ..rect(rect: const Rect.fromLTWH(0, 80, 300, 40), color: hoverTint)
          ..rect(rect: const Rect.fromLTWH(0, 80, 100, 40), color: _fill)
          ..rect(rect: const Rect.fromLTWH(0, 80, 100, 40), color: hoverTint),
      );
    },
  );
}

class _PinnedFillDelegate extends MzTableDelegate {
  _PinnedFillDelegate(this.entries);

  final List<Object?> entries;

  @override
  int get rowCount => entries.length;

  @override
  Object? rowKey(int index) => entries[index] is MzTableGroup
      ? (entries[index]! as MzTableGroup).key
      : index;

  @override
  MzTableRowKind rowKindAt(int index) => entries[index] is MzTableGroup
      ? const MzTableRowKind.group(level: 0)
      : MzTableRowKind.row;

  @override
  MzTableGroup? groupAt(int index) =>
      entries[index] is MzTableGroup ? entries[index]! as MzTableGroup : null;
}

// ---- pinning/mz_table_pinning_test.dart ----
// MzTablePinThemeData: copyWith, equality, lerp (ends kept, the shadow and
// fills
// blended between) and merge (the other theme's set fields win).

const _red = Color(0xffff0000);
const _blue = Color(0xff0000ff);

void _run5() {
  group('MzTablePinThemeData', () {
    const shadow = MzPinShadow(width: 4);
    const theme = MzTablePinThemeData(shadow: shadow, fill: _red);

    test('merge takes the other theme set fields', () {
      expect(theme.merge(null), same(theme));
      expect(
        theme.merge(
          const MzTablePinThemeData(fill: _blue, minimizedFill: _blue),
        ),
        const MzTablePinThemeData(
          shadow: shadow,
          fill: _blue,
          minimizedFill: _blue,
        ),
      );
    });

    test('copyWith and equality cover every field', () {
      expect(theme.copyWith(), theme);
      expect(theme.copyWith().hashCode, theme.hashCode);
      for (final other in [
        theme.copyWith(shadow: MzPinShadow.none),
        theme.copyWith(fill: _blue),
        theme.copyWith(minimizedFill: _blue),
      ]) {
        expect(other, isNot(theme));
      }
    });

    test('lerp keeps its ends and blends the shadow and fills', () {
      const other = MzTablePinThemeData(
        shadow: MzPinShadow(width: 8),
        fill: _blue,
      );
      expect(MzTablePinThemeData.lerp(theme, other, 0), same(theme));
      expect(MzTablePinThemeData.lerp(theme, other, 1), same(other));
      final half = MzTablePinThemeData.lerp(theme, other, 0.5);
      expect(half.fill, Color.lerp(_red, _blue, 0.5));
      expect(
        half.shadow,
        MzPinShadow.lerp(shadow, const MzPinShadow(width: 8), 0.5),
      );
      expect(half.minimizedFill, isNull);
    });
  });
}

// ---- pinning/mz_table_pinning_test.dart ----
// MzTablePinning on the table: trailing pins, a pin budget releases
// pinned columns that do not fit (responsive pins), minimized strips (a
// narrower window turns fields into strips), scroll area caps and fit,
// and the reset when the feature goes.
//
// The 1:1 port of test/legacy/pinning/mz_table_pinning_test.dart: rows by
// index; the legacy `controller.layout.lastResult` is the plan the table
// solved (solutionOf), its `pinBudget`, `minimizedExtent` and
// `scrollAreaFit` the plan's; a scroll area's controller is
// leadingAreaDetails' (the legacy layout's `leadingScrollArea`).

/// A person column of the legacy harness: `<id> <row>` text, 100 wide.
MzColumn _column(
  String id, {
  MzColumnWidth width = const MzColumnWidth.fixed(100),
  bool minimizable = false,
  MzColumnPin pin = MzColumnPin.none,
}) => MzColumn(
  id: id,
  title: id,
  width: width,
  pin: pin,
  text: (i) => '$id ${i + 1}',
  actions: {
    MzColumnAction.resize,
    MzColumnAction.reorder,
    MzColumnAction.pin,
    MzColumnAction.hide,
    if (minimizable) MzColumnAction.minimize,
  },
);

/// Four 100 px columns p0..p3, then six 150 px body columns b0..b5.
List<MzColumn> _columns_6({
  bool minimizable = false,
  MzColumnPin pin = MzColumnPin.none,
}) => [
  for (var i = 0; i < 4; i++)
    _column('p$i', minimizable: minimizable, pin: pin),
  for (var i = 0; i < 6; i++)
    _column('b$i', width: const MzColumnWidth.fixed(150)),
];

/// [columns] with the first [leading] pinned leading and the last
/// [trailing] trailing (the legacy `pinColumns`).
List<MzColumnNode> _pin(
  List<MzColumn> columns, {
  int leading = 0,
  int trailing = 0,
}) => [
  for (final (i, c) in columns.indexed)
    if (i < leading)
      _copyPin(c, MzColumnPin.leading)
    else if (i >= columns.length - trailing)
      _copyPin(c, MzColumnPin.trailing)
    else
      c,
];

MzColumn _copyPin(MzColumn c, MzColumnPin pin) => MzColumn(
  id: c.id,
  title: c.title,
  width: c.width,
  pin: pin,
  text: c.text,
  actions: c.actions,
);

Widget _table({
  MzTablePinning? pinning,
  int pinned = 4,
  int trailing = 0,
  List<MzColumn>? columns,
  ScrollController? leadingArea,
}) => MzTable.builder(
  rowCount: 6,
  rowKey: (i) => i + 1,
  columns: _pin(columns ?? _columns_6(), leading: pinned, trailing: trailing),
  pinning: pinning,
  leadingAreaDetails: leadingArea == null
      ? null
      : ScrollableDetails.horizontal(controller: leadingArea),
);

void _run6() {
  MzColumnSolution result(WidgetTester tester) => solutionOf(tester);

  testWidgets('without the feature every pinned column stays pinned', (
    tester,
  ) async {
    await pumpTable(tester, _table(), size: const Size(400, 300));
    expect(result(tester).leadingIds, ['p0', 'p1', 'p2', 'p3']);
    expect(planOf(tester).pinBudget, isNull);
  });

  testWidgets('trailing pins keep the last columns at the trailing '
      'edge; new pins re-pin them, and none goes back', (tester) async {
    Future<void> pump(int trailing) => pumpTable(
      tester,
      _table(pinned: 1, trailing: trailing),
      size: const Size(800, 300),
    );
    await pump(1);
    expect(result(tester).leadingIds, ['p0']);
    expect(result(tester).trailingIds, ['b5']);
    await pump(2);
    expect(result(tester).trailingIds, ['b4', 'b5']);
    await pump(0);
    expect(result(tester).trailingIds, isEmpty);
    expect(
      const MzTablePinning(leadingRowCount: 1, trailingRowCount: 2),
      const MzTablePinning(leadingRowCount: 1, trailingRowCount: 2),
    );
    expect(
      const MzTablePinning(trailingRowCount: 2),
      isNot(const MzTablePinning(trailingRowCount: 1)),
    );
  });

  testWidgets('a budget releases the innermost pinned columns, and they '
      'scroll with the body', (tester) async {
    await pumpTable(
      tester,
      _table(
        pinning: const MzTablePinning(
          budget: MzPinBudget(maxLeading: MzPinExtent.pixels(200)),
        ),
      ),
      size: const Size(400, 300),
    );
    expect(result(tester).leadingIds, ['p0', 'p1']);
    expect(result(tester).bodyIds.take(2), ['p2', 'p3']);
    // The header follows: p2 starts after the two pinned columns.
    expect(
      textRect(tester, headerRow(), 'p2')!.left,
      greaterThanOrEqualTo(200),
    );
  });

  testWidgets('a fraction budget follows the window: responsive pins', (
    tester,
  ) async {
    const scrollArea = MzTablePinning(
      budget: MzPinBudget(minBody: MzPinExtent.fraction(0.5)),
    );
    await pumpTable(
      tester,
      _table(pinning: scrollArea),
      size: const Size(1000, 300),
    );
    expect(result(tester).leadingIds, ['p0', 'p1', 'p2', 'p3']);
    await pumpTable(
      tester,
      _table(pinning: scrollArea),
      size: const Size(500, 300),
    );
    await tester.pump();
    expect(result(tester).leadingIds, ['p0', 'p1']);
    await pumpTable(
      tester,
      _table(pinning: scrollArea),
      size: const Size(1000, 300),
    );
    await tester.pump();
    expect(result(tester).leadingIds, ['p0', 'p1', 'p2', 'p3']);
  });

  testWidgets('minimizeFirst turns minimizable columns into strips '
      'minimizedExtent wide', (tester) async {
    await pumpTable(
      tester,
      _table(
        columns: _columns_6(minimizable: true),
        pinning: const MzTablePinning(
          budget: MzPinBudget(
            maxLeading: MzPinExtent.pixels(250),
            minimizeFirst: true,
          ),
          minimizedExtent: 30,
        ),
      ),
      size: const Size(600, 300),
    );
    final r = result(tester);
    expect(r.leadingIds, ['p0', 'p1', 'p2', 'p3']);
    expect(r.budgetMinimizedIds, isNotEmpty);
    for (final id in r.budgetMinimizedIds) {
      expect(r.widthById[id], 30);
    }
    expect(r.leadingPinnedWidth, lessThanOrEqualTo(250));
    expect(planOf(tester).minimizedExtent, 30);
  });

  testWidgets('a scroll area is capped at its extent and fits its cap', (
    tester,
  ) async {
    final columns = _columns_6(pin: MzColumnPin.leadingScrollArea);
    await pumpTable(
      tester,
      _table(
        pinned: 0,
        columns: columns,
        pinning: const MzTablePinning(leadingExtent: MzPinExtent.pixels(250)),
      ),
    );
    expect(result(tester).leadingScrollAreaWidth, 250);
    expect(result(tester).leadingScrollAreaContentWidth, 400);

    // Two narrow columns: content fit is as wide as they are, extent fit
    // as wide as the cap.
    final narrow = [
      ..._columns_6(pin: MzColumnPin.leadingScrollArea).take(1),
      ..._columns_6().skip(4),
    ];
    await pumpTable(
      tester,
      _table(
        pinned: 0,
        columns: narrow,
        pinning: const MzTablePinning(leadingExtent: MzPinExtent.pixels(250)),
      ),
    );
    expect(result(tester).leadingScrollAreaWidth, 100);
    await pumpTable(
      tester,
      _table(
        pinned: 0,
        columns: narrow,
        pinning: const MzTablePinning(
          leadingExtent: MzPinExtent.pixels(250),
          fit: MzScrollAreaFit.extent,
        ),
      ),
    );
    expect(result(tester).leadingScrollAreaWidth, 250);
    expect(planOf(tester).scrollAreaFit, MzScrollAreaFit.extent);
  });

  // The pin settings are the widget's alone (no value set from code):
  // each build shows the budget it gives.
  testWidgets('each build shows the budget it gives', (tester) async {
    const scrollArea = MzTablePinning(
      budget: MzPinBudget(maxLeading: MzPinExtent.pixels(200)),
    );
    await pumpTable(
      tester,
      _table(pinning: scrollArea),
      size: const Size(400, 300),
    );
    expect(planOf(tester).pinBudget, scrollArea.budget);
    await pumpTable(
      tester,
      _table(pinning: const MzTablePinning()),
      size: const Size(400, 300),
    );
    expect(result(tester).leadingIds, hasLength(4));
    expect(planOf(tester).pinBudget, isNull);
    // New settings apply.
    await pumpTable(
      tester,
      _table(
        pinning: const MzTablePinning(
          budget: MzPinBudget(maxLeading: MzPinExtent.pixels(100)),
        ),
      ),
      size: const Size(400, 300),
    );
    expect(result(tester).leadingIds, ['p0']);
  });

  testWidgets('turning the feature off goes back to no budget', (tester) async {
    await pumpTable(
      tester,
      _table(
        pinning: const MzTablePinning(
          budget: MzPinBudget(maxLeading: MzPinExtent.pixels(200)),
          minimizedExtent: 30,
        ),
      ),
      size: const Size(400, 300),
    );
    expect(result(tester).leadingIds, ['p0', 'p1']);
    await pumpTable(tester, _table(), size: const Size(400, 300));
    await tester.pump();
    expect(planOf(tester).pinBudget, isNull);
    expect(planOf(tester).minimizedExtent, 44);
    expect(result(tester).leadingIds, ['p0', 'p1', 'p2', 'p3']);
  });

  test('MzTablePinning compares its settings', () {
    expect(const MzTablePinning(), const MzTablePinning());
    expect(
      const MzTablePinning(minimizedExtent: 20).hashCode,
      const MzTablePinning(minimizedExtent: 20).hashCode,
    );
    expect(
      const MzTablePinning(fit: MzScrollAreaFit.extent),
      isNot(const MzTablePinning()),
    );
    expect(
      const MzTablePinning(leadingRowCount: 2).copyWith().leadingRowCount,
      2,
    );
  });

  group('scroll area scrollbar thumbs', () {
    // The body fits, so only the scroll area's columns scroll, under a
    // thumb of their own.
    List<MzColumn> columns() => [
      ..._columns_6(pin: MzColumnPin.leadingScrollArea).take(3),
      ..._columns_6().skip(4).take(2),
    ];

    testWidgets('a scroll area wider than its cap gets a thumb that drags it', (
      tester,
    ) async {
      final area = ScrollController();
      addTearDown(area.dispose);
      await pumpTable(
        tester,
        _table(
          pinned: 0,
          columns: columns(),
          leadingArea: area,
          pinning: const MzTablePinning(leadingExtent: MzPinExtent.pixels(150)),
        ),
      );
      // 150 + 300 of body in 600: only the region scrolls.
      expect(result(tester).bodyContentWidth, 300);
      expect(result(tester).leadingScrollAreaContentWidth, 300);
      final bar = scrollAreaBar(area);
      expect(bar, findsOneWidget);
      // The thumb shows while the area scrolls, as the body's does.
      area.jumpTo(30);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      // 150 shown of 300 over a 150 track: the thumb is 75 wide, 30 of
      // area in; 30 of track is 60 of area.
      final thumb = scrollAreaThumb(tester, area);
      expect(thumb.width, 75);
      expect(thumb.left - tester.getTopLeft(bar).dx, 15);
      await tester.dragFrom(
        thumb.center,
        const Offset(30, 0),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      expect(area.offset, closeTo(90, 1));
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

    testWidgets('no thumb while the region and the body fit', (tester) async {
      final area = ScrollController();
      addTearDown(area.dispose);
      await pumpTable(
        tester,
        _table(
          pinned: 0,
          columns: columns(),
          leadingArea: area,
          pinning: const MzTablePinning(leadingExtent: MzPinExtent.pixels(300)),
        ),
      );
      expect(scrollAreaBar(area), findsNothing);
      // Nor a table scrollbar: nothing scrolls sideways.
      expect(
        find.descendant(
          of: find.byType(MzTableScrollbarStrip),
          matching: find.byWidgetPredicate((w) => w is RawScrollbar),
        ),
        findsNothing,
      );
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
  });

  test(
    'MzTablePinning, MzTablePinThemeData, MzRowPin, and mzPinnedTopExtent',
    () {
      const theme = MzTablePinThemeData(
        shadow: MzPinShadow(),
        fill: Color(0xff112233),
        minimizedFill: Color(0xff445566),
      );
      expect(theme.toString(), contains('fill'));
      expect(theme.toString(), contains('minimizedFill'));

      expect(const MzRowPin.leading(level: 1).level, 1);
      expect(const MzRowPin.trailing(level: 2).level, 2);
      expect(() => MzRowPin.leading(level: -1), throwsAssertionError);
      expect(() => MzRowPin.trailing(level: -1), throwsAssertionError);

      final base = MzTablePinning(
        leadingRowCount: 1,
        trailingRowCount: 2,
        rowPin: (i) => i == 0 ? const MzRowPin.leading() : null,
        budget: const MzPinBudget(maxLeading: MzPinExtent.pixels(100)),
        fit: MzScrollAreaFit.extent,
        leadingExtent: const MzPinExtent.pixels(120),
        trailingExtent: const MzPinExtent.pixels(140),
        leadingFit: MzScrollAreaFit.content,
        trailingFit: MzScrollAreaFit.extent,
        minimizedExtent: 36,
        onPinChanged: (_) {},
      );
      final copied = base.copyWith(leadingRowCount: 3);
      expect(copied.leadingRowCount, 3);
      expect(copied.trailingRowCount, 2);
      expect(copied.toString(), contains('leadingRowCount: 3'));
      expect(copied.toString(), contains('trailingRowCount: 2'));
      expect(copied.toString(), contains('minimizedExtent: 36.0'));

      const change = MzColumnPinChange(
        {'a': MzColumnPin.leading},
        order: ['a', 'b'],
      );
      expect(change.toString(), contains('MzColumnPinChange'));
      expect(change.toString(), contains('[a, b]'));
      expect(const MzColumnPinChange({}).toString(), 'MzColumnPinChange({})');

      final delegate = _GroupDelegate();
      const tableTheme = MzTableThemeData(
        groupTheme: MzTableRowThemeData(height: 24),
      );
      expect(
        mzPinnedTopExtent(
          header: null,
          filtering: null,
          headerExtent: 0,
          bandDepth: 0,
          theme: tableTheme,
          scaler: TextScaler.noScaling,
          delegate: delegate,
          leadingRows: 2,
          itemExtent: null,
          itemExtentBuilder: null,
        ),
        24 + tableTheme.rowHeight,
      );
      expect(
        mzPinnedTopExtent(
          header: null,
          filtering: null,
          headerExtent: 0,
          bandDepth: 0,
          theme: tableTheme,
          scaler: TextScaler.noScaling,
          delegate: delegate,
          leadingRows: 2,
          itemExtent: null,
          itemExtentBuilder: (i) => i == 0 ? 40 : 20,
        ),
        60,
      );
    },
  );

  testWidgets('leadingWhenScrolledPast column clips cleanly before stuck '
      'trailingWhenScrolledPast columns', (tester) async {
    final hCtrl = ScrollController();
    addTearDown(hCtrl.dispose);
    final cols = <MzColumnNode>[
      MzColumn(
        id: 'id',
        title: 'ID',
        pin: MzColumnPin.leading,
        width: const MzColumnWidth.fixed(60),
        text: (i) => '$i',
      ),
      MzColumn(
        id: 'name',
        title: 'Name',
        width: const MzColumnWidth.fixed(180),
        text: (i) => 'Name $i',
      ),
      MzColumn(
        id: 'city',
        title: 'City',
        pin: MzColumnPin.leadingWhenScrolledPast,
        width: const MzColumnWidth.fixed(160),
        text: (i) => 'City $i',
      ),
      MzColumn(
        id: 'bio',
        title: 'Bio',
        width: const MzColumnWidth.fixed(200),
        text: (i) => 'Bio $i',
      ),
      MzColumn(
        id: 'rating',
        title: 'Rating',
        pin: MzColumnPin.trailingWhenScrolledPast,
        width: const MzColumnWidth.fixed(100),
        text: (i) => '5.0',
      ),
    ];
    await pumpTable(
      tester,
      MzTable.builder(
        rowCount: 3,
        rowKey: (i) => i,
        itemExtent: 36,
        horizontalDetails: ScrollableDetails.horizontal(controller: hCtrl),
        columns: cols,
      ),
      size: const Size(400, 200),
    );
    await tester.pumpAndSettle();
    // Viewport 400: id (0..60), name (60..240), city unstuck (240..400),
    // rating stuck at trailing edge (300..400). City must clip at x = 300!
    final row = rowsOf(tester, role: MzTableRowRole.data).first;
    final cityRect = row.cellRectOf('city')!;
    expect(cityRect.left, 240);
    expect(cityRect.right, 300);
    // Hit-testing at x = 350 resolves to rating, not city.
    expect(row.columnAtX(350), 'rating');
    expect(row.columnAtX(260), 'city');
    // After scrolling right so city sticks at leading edge (60..220),
    // city is fully visible and rating stays stuck at 300..400.
    hCtrl.jumpTo(200);
    await tester.pump();
    expect(row.cellRectOf('city'), const Rect.fromLTRB(60, 0, 220, 36));
    expect(row.cellRectOf('rating'), const Rect.fromLTRB(300, 0, 400, 36));
  });

  for (final direction in TextDirection.values) {
    testWidgets('a pinned cell that shows only in part, or not at all, under '
        'the pins of the other side says so, $direction', (tester) async {
      await pumpTable(
        tester,
        Directionality(
          textDirection: direction,
          child: MzTable.builder(
            rowCount: 2,
            columns: [
              for (final (id, pin) in [
                ('a', MzColumnPin.leading),
                ('b', MzColumnPin.leading),
                ('c', MzColumnPin.leading),
                ('d', MzColumnPin.trailing),
              ])
                MzColumn(
                  id: id,
                  pin: pin,
                  width: const MzColumnWidth.fixed(100),
                  text: (row) => '$id$row',
                ),
            ],
          ),
        ),
        size: const Size(250, 200),
      );
      // d starts at 150, over the second half of b and all of c.
      final row = rowsOf(tester, role: MzTableRowRole.data).first;
      (double, double)? shown(String id, {bool clipped = true}) =>
          switch (row.cellRectOf(id, clipped: clipped)) {
            null => null,
            final rect when direction == TextDirection.ltr => (
              rect.left,
              rect.right,
            ),
            final rect => (250 - rect.right, 250 - rect.left),
          };
      expect(shown('a'), (0, 100));
      expect(shown('b'), (100, 150));
      expect(shown('c'), isNull);
      expect(shown('c', clipped: false), (200, 300));
      expect(shown('d'), (150, 250));
    });
  }
}

final class _GroupDelegate extends MzTableDelegate {
  @override
  int get rowCount => 3;

  @override
  MzTableRowKind rowKindAt(int index) =>
      index == 0 ? const MzTableRowKind.group(level: 0) : MzTableRowKind.row;
}
