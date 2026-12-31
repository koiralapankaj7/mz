import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/material.dart';
import 'package:mz_table/mz_table.dart';

import '../support/table_harness.dart';

void main() {
  _run0(); // mz_column_panel
  _run1(); // mz_column_panel_sheet
}

// ---- columns/mz_column_panel_test.dart ----
// The columns tool panel (MzColumnPanel): a controlled widget beside the
// table. Its details list every column (hidden ones too) in order with
// their visibility, pin, move and grouping, and each control reports
// through the table's settings (hiding, pinning, reordering, grouping),
// offered only where their callback is set; the panel keeps nothing and
// follows the app's new columns. Ported from the model parts of
// test/legacy/columns/mz_column_panel_test.dart,
// test/legacy/columns/mz_column_panel_columns_test.dart,
// test/legacy/columns/mz_column_panel_pins_test.dart and the panel cases of
// test/legacy/columns/mz_column_hiding_events_test.dart and
// test/legacy/columns/mz_column_reordering_events_test.dart (the Material panel
// and the side sheet are stage 7's looks).

MzColumn _column(
  String id, {
  bool reorderable = true,
  bool hidden = false,
  MzColumnPin pin = MzColumnPin.none,
}) => MzColumn(
  id: id,
  title: id.toUpperCase(),
  width: const MzColumnWidth.fixed(100),
  text: (i) => '$id$i',
  hidden: hidden,
  pin: pin,
  actions: {
    MzColumnAction.resize,
    if (reorderable) MzColumnAction.reorder,
    MzColumnAction.pin,
    MzColumnAction.hide,
    MzColumnAction.select,
    MzColumnAction.menu,
  },
);

/// The app: its columns and grouping, applying every change it hears.
class _App extends ChangeNotifier {
  _App() {
    addTearDown(dispose);
  }

  List<MzColumnNode> columns = [
    const MzColumn(
      id: 'n',
      title: '#',
      width: MzColumnWidth.fixed(40),
      rowNumberStart: 1,
    ),
    _column('a'),
    _column('b', hidden: true),
    _column('c', reorderable: false, pin: MzColumnPin.leadingWhenScrolledPast),
  ];
  List<Object> grouped = const [];
  final events = <Object>[];

  void _apply(Object event, List<MzColumnNode> next) {
    events.add(event);
    columns = next;
    notifyListeners();
  }

  MzColumnHiding get hiding =>
      MzColumnHiding(onChanged: (c) => _apply(c, c.applyTo(columns)));
  MzTablePinning get pinning =>
      MzTablePinning(onPinChanged: (c) => _apply(c, c.applyTo(columns)));
  MzColumnReordering get reordering => MzColumnReordering(
    onReorder: (e) {
      if (e is MzColumnReorderEnd) {
        _apply(e, e.applyTo(columns));
      } else {
        // Recorded so a panel move shows it reports its End only.
        events.add(e);
      }
    },
  );
  MzTableGrouping get grouping => MzTableGrouping(
    groupedColumns: grouped,
    onGroupingChanged: (change) {
      events.add(change);
      grouped = change.columnIds;
      notifyListeners();
    },
  );
}

void _run0() {
  late _App app;
  late MzColumnPanelDetails details;
  setUp(() => app = _App());

  /// The table and, beside it, the panel over the app's columns and the
  /// table's settings ([full]: all four), built again with each change.
  Future<void> pump(WidgetTester tester, {bool full = true}) => pumpTable(
    tester,
    ListenableBuilder(
      listenable: app,
      builder: (context, _) => Row(
        children: [
          SizedBox(
            width: 400,
            child: MzTable.builder(
              rowCount: 2,
              columns: app.columns,
              columnHiding: full ? app.hiding : null,
              columnReordering: full ? app.reordering : null,
              pinning: full ? app.pinning : null,
              grouping: full ? app.grouping : null,
            ),
          ),
          Expanded(
            child: MzColumnPanel(
              columns: app.columns,
              hiding: full ? app.hiding : null,
              pinning: full ? app.pinning : null,
              reordering: full ? app.reordering : null,
              grouping: full ? app.grouping : null,
              builder: (context, d) {
                details = d;
                return Text(d.title);
              },
            ),
          ),
        ],
      ),
    ),
  );

  List<Object> ids() => [for (final c in details.columns) c.id];

  testWidgets('lists every column, hidden ones too, with visibility, pin '
      'and group', (tester) async {
    await pump(tester);
    expect(find.text('Columns'), findsOneWidget);
    expect(ids(), ['n', 'a', 'b', 'c']);
    expect(
      [for (final id in ids()) details.isVisible(id)],
      [true, true, false, true],
    );
    expect(details.pinOf('c'), MzColumnPin.leadingWhenScrolledPast);
    expect(details.pinOf('a'), MzColumnPin.none);
    expect(details.canMove('a'), isTrue);
    expect(details.canMove('c'), isFalse, reason: 'not reorderable');
    expect(details.canGroup('a'), isTrue);
    expect(details.canGroup('n'), isFalse, reason: 'a row-number column');
    expect(details.onClose, isNull);
  });

  testWidgets('each control reports through the table settings; the panel '
      'and the table follow the new columns', (tester) async {
    await pump(tester);
    // A move counts hidden columns too: hidden b to the front of a.
    details.move('b', 1);
    await tester.pump();
    final end = app.events.last as MzColumnReorderEnd;
    expect((end.columnId, end.from, end.to), ('b', 2, 1));
    expect(ids(), ['n', 'b', 'a', 'c']);

    details.setVisible!('b', visible: true);
    await tester.pump();
    expect(
      app.events.last,
      const MzColumnVisibilityChange(['b'], visible: true),
    );
    expect(details.isVisible('b'), isTrue);
    expect(cellRect(tester, headerRow(), 'b'), isNotNull);

    details.setPin!('a', MzColumnPin.trailing);
    await tester.pump();
    expect((app.events.last as MzColumnPinChange).pins, {
      'a': MzColumnPin.trailing,
    });
    expect(details.pinOf('a'), MzColumnPin.trailing);

    details.setGrouped('a', grouped: true);
    await tester.pump();
    expect(app.grouped, ['a']);
    expect(details.isGrouped('a'), isTrue);
    details.setGrouped('a', grouped: false);
    await tester.pump();
    expect(app.grouped, isEmpty);
  });

  testWidgets('the panel reports End only, at the place it asked', (
    tester,
  ) async {
    await pump(tester);
    details.move('a', 0);
    await tester.pump();
    expect(app.events, hasLength(1), reason: 'no Start or Update');
    final end = app.events.single as MzColumnReorderEnd;
    expect((end.columnId, end.from, end.to), ('a', 1, 0));
    expect(ids(), ['a', 'n', 'b', 'c']);
  });

  testWidgets('a control that changes nothing reports nothing', (tester) async {
    await pump(tester);
    details
      ..setVisible!('a', visible: true)
      ..setPin!('c', MzColumnPin.leadingWhenScrolledPast)
      ..move('a', 1)
      ..move('c', 0)
      ..move('missing', 0)
      ..setGrouped('a', grouped: false);
    await tester.pump();
    expect(app.events, isEmpty);
  });

  testWidgets('controls are offered only where their callback is set', (
    tester,
  ) async {
    await pump(tester, full: false);
    expect(details.setVisible, isNull);
    expect(details.setPin, isNull);
    expect(details.canMove('a'), isFalse);
    expect(details.canGroup('a'), isFalse);
    details
      ..move('a', 2)
      ..setGrouped('a', grouped: true);
    await tester.pump();
    expect(app.events, isEmpty);
  });

  testWidgets('without a builder the panel builds nothing', (tester) async {
    await pumpTable(tester, MzColumnPanel(columns: app.columns));
    expect(find.byType(SizedBox), findsOneWidget);
  });

  testWidgets('filtered remaps move target indices back into '
      'full column order', (tester) async {
    late List<MzColumnNode> columns;
    late List<MzColumnReorderEnd> events;
    late MzColumnPanelDetails fullDetails;

    List<MzColumnNode> makeColumns() => [
      for (final id in ['a', 'b', 'c', 'd', 'e']) _column(id),
    ];

    List<Object> currentIds() => [
      for (final c in columns) (c as MzColumn).id,
    ];

    Future<void> pumpFive() async {
      columns = makeColumns();
      events = [];
      await pumpTable(
        tester,
        StatefulBuilder(
          builder: (context, setState) => MzColumnPanel(
            columns: columns,
            reordering: MzColumnReordering(
              onReorder: (e) {
                if (e is MzColumnReorderEnd) {
                  events.add(e);
                  setState(() => columns = e.applyTo(columns));
                }
              },
            ),
            builder: (context, d) {
              fullDetails = d;
              return const SizedBox.shrink();
            },
          ),
        ),
      );
    }

    List<MzColumn> subset(List<Object> ids) => [
      for (final c in fullDetails.columns)
        if (ids.contains(c.id)) c,
    ];

    // 1. Full [A, B, C, D, E], filtered [C, E]: move('c', 1) -> [A, B, D, E, C]
    await pumpFive();
    fullDetails.filtered(subset(['c', 'e'])).move('c', 1);
    await tester.pump();
    expect(currentIds(), ['a', 'b', 'd', 'e', 'c']);
    expect(
      (events.single.columnId, events.single.from, events.single.to),
      (
        'c',
        2,
        4,
      ),
    );

    // 2. Full [A, B, C, D, E], filtered [B, C]: move('b', 1) -> [A, C, B, D, E]
    await pumpFive();
    fullDetails.filtered(subset(['b', 'c'])).move('b', 1);
    await tester.pump();
    expect(currentIds(), ['a', 'c', 'b', 'd', 'e']);
    expect(
      (events.single.columnId, events.single.from, events.single.to),
      (
        'b',
        1,
        2,
      ),
    );

    // 3. Full [A, B, C, D, E], filtered [C, E]: move('e', 0) -> [A, B, E, C, D]
    await pumpFive();
    fullDetails.filtered(subset(['c', 'e'])).move('e', 0);
    await tester.pump();
    expect(currentIds(), ['a', 'b', 'e', 'c', 'd']);
    expect(
      (events.single.columnId, events.single.from, events.single.to),
      (
        'e',
        4,
        2,
      ),
    );

    // 4. Chained .filtered(...) remaps step-by-step back into the original
    // full column order.
    await pumpFive();
    final chained = fullDetails
        .filtered(subset(['a', 'c', 'd', 'e']))
        .filtered(subset(['c', 'e']));
    chained.move('c', 1);
    await tester.pump();
    expect(currentIds(), ['a', 'b', 'd', 'e', 'c']);

    await pumpFive();
    fullDetails
        .filtered(subset(['a', 'c', 'd', 'e']))
        .filtered(subset(['c', 'e']))
        .move('e', 0);
    await tester.pump();
    expect(currentIds(), ['a', 'b', 'e', 'c', 'd']);

    // 5. Empty filtered list, unknown target column, and out-of-range clamping
    // are safe.
    await pumpFive();
    fullDetails.filtered(const []).move('c', 0);
    fullDetails.filtered([_column('unknown')]).move('c', 0);
    await tester.pump();
    expect(events, isEmpty);
    expect(currentIds(), ['a', 'b', 'c', 'd', 'e']);

    fullDetails.filtered(subset(['c', 'e'])).move('c', 99);
    await tester.pump();
    expect(currentIds(), ['a', 'b', 'd', 'e', 'c']);
  });

  group('move enforces reordering.behavior, pin updates, and groups', () {
    MzColumn col(
      String id, {
      MzColumnPin pin = MzColumnPin.none,
      bool reorderable = true,
      bool pinnable = true,
      bool hidden = false,
    }) => MzColumn(
      id: id,
      title: id.toUpperCase(),
      width: const MzColumnWidth.fixed(100),
      text: (i) => '$id$i',
      pin: pin,
      hidden: hidden,
      actions: {
        if (reorderable) MzColumnAction.reorder,
        if (pinnable) MzColumnAction.pin,
        MzColumnAction.hide,
      },
    );

    Future<(MzColumnPanelDetails Function(), List<MzColumnReorderEnd>)>
    pumpPanel(
      WidgetTester tester,
      List<MzColumnNode> initial,
      MzColumnReorderBehavior behavior,
    ) async {
      var cols = initial;
      final events = <MzColumnReorderEnd>[];
      late MzColumnPanelDetails latest;
      await pumpTable(
        tester,
        StatefulBuilder(
          builder: (context, setState) => MzColumnPanel(
            columns: cols,
            reordering: MzColumnReordering(
              behavior: behavior,
              onReorder: (e) {
                if (e is MzColumnReorderEnd) {
                  events.add(e);
                  setState(() => cols = e.applyTo(cols));
                }
              },
            ),
            builder: (context, d) {
              latest = d;
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      return (() => latest, events);
    }

    testWidgets('sameSection rejects cross-section moves and allows '
        'within-section moves', (tester) async {
      final (get, events) = await pumpPanel(
        tester,
        [
          col('p1', pin: MzColumnPin.leading),
          col('p2', pin: MzColumnPin.leading),
          col('sa', pin: MzColumnPin.leadingScrollArea),
          col('a'),
          col('b'),
          col('sp', pin: MzColumnPin.leadingWhenScrolledPast),
          col('t1', pin: MzColumnPin.trailing),
          col('t2', pin: MzColumnPin.trailing),
        ],
        MzColumnReorderBehavior.sameSection,
      );

      // Cross-section moves are ignored (including scroll-area and
      // scrolled-past sections).
      get()
        ..move('a', 0) // none -> leading
        ..move('a', 2) // none -> leadingScrollArea
        ..move('a', 5) // none -> leadingWhenScrolledPast
        ..move('a', 6) // none -> trailing
        ..move('p1', 2) // leading -> leadingScrollArea
        ..move('p1', 3) // leading -> none
        ..move('t1', 3); // trailing -> none
      await tester.pump();
      expect(events, isEmpty);

      // Same-section moves succeed and preserve pin.
      get().move('p1', 1);
      await tester.pump();
      expect(events.last.order, ['p2', 'p1', 'sa', 'a', 'b', 'sp', 't1', 't2']);
      expect(events.last.pin, MzColumnPin.leading);

      get().move('a', 4);
      await tester.pump();
      expect(events.last.order, ['p2', 'p1', 'sa', 'b', 'a', 'sp', 't1', 't2']);
      expect(events.last.pin, MzColumnPin.none);

      get().move('t2', 6);
      await tester.pump();
      expect(events.last.order, ['p2', 'p1', 'sa', 'b', 'a', 'sp', 't2', 't1']);
      expect(events.last.pin, MzColumnPin.trailing);
    });

    testWidgets('all updates pin across sections, keeps non-pinnable in '
        'section, rejects non-reorderable target, and never splits groups', (
      tester,
    ) async {
      final (get, events) = await pumpPanel(
        tester,
        [
          col('p1', pin: MzColumnPin.leading),
          col('sa', pin: MzColumnPin.leadingScrollArea),
          col('a'),
          col('np', pinnable: false),
          col('locked', reorderable: false),
          col('t1', pin: MzColumnPin.trailing),
        ],
        MzColumnReorderBehavior.all,
      );

      // Non-pinnable column cannot move into a different pin section.
      get().move('np', 0);
      await tester.pump();
      expect(events, isEmpty);

      // Moving onto a non-reorderable target is rejected.
      get().move('a', 4);
      await tester.pump();
      expect(events, isEmpty);

      // Non-pinnable column can still move within its own section.
      get().move('np', 2);
      await tester.pump();
      expect(events.last.order, ['p1', 'sa', 'np', 'a', 'locked', 't1']);
      expect(events.last.pin, MzColumnPin.none);

      // Pinnable body column moving onto leading adopts MzColumnPin.leading.
      get().move('a', 0);
      await tester.pump();
      expect(
        (events.last.columnId, events.last.from, events.last.to),
        ('a', 3, 0),
      );
      expect(events.last.pin, MzColumnPin.leading);
      expect(get().pinOf('a'), MzColumnPin.leading);

      // Moving onto leadingScrollArea adopts MzColumnPin.leadingScrollArea.
      get().move('a', 2);
      await tester.pump();
      expect(events.last.pin, MzColumnPin.leadingScrollArea);
      expect(get().pinOf('a'), MzColumnPin.leadingScrollArea);

      // Moving onto trailing adopts MzColumnPin.trailing.
      get().move('a', 5);
      await tester.pump();
      expect(events.last.pin, MzColumnPin.trailing);
      expect(get().pinOf('a'), MzColumnPin.trailing);

      // Moving leading column onto body unpins to MzColumnPin.none.
      get().move('p1', 2);
      await tester.pump();
      expect(events.last.pin, MzColumnPin.none);
      expect(get().pinOf('p1'), MzColumnPin.none);

      // Foreign MzColumnGroup boundaries are never split (even with a hidden
      // leaf inside the group).
      final (getG, eventsG) = await pumpPanel(
        tester,
        [
          col('a'),
          MzColumnGroup(
            id: 'g1',
            label: 'G1',
            children: [col('b'), col('c', hidden: true)],
          ),
          col('d'),
        ],
        MzColumnReorderBehavior.all,
      );
      getG().move('a', 1); // onto 'b' inside foreign group g1
      await tester.pump();
      expect(eventsG.last.order, ['b', 'c', 'a', 'd']);
      expect((eventsG.last.from, eventsG.last.to), (0, 2));

      getG().move('d', 1); // onto 'c' inside foreign group g1 (moving left)
      await tester.pump();
      expect(eventsG.last.order, ['d', 'b', 'c', 'a']);
      expect((eventsG.last.from, eventsG.last.to), (3, 0));
    });

    testWidgets('sameGroup restricts moves to siblings in the same group '
        'and section', (tester) async {
      final (get, events) = await pumpPanel(
        tester,
        [
          col('a'),
          MzColumnGroup(id: 'g1', label: 'G1', children: [col('b'), col('c')]),
          MzColumnGroup(id: 'g2', label: 'G2', children: [col('d'), col('e')]),
          col('f'),
          col('p', pin: MzColumnPin.leading),
        ],
        MzColumnReorderBehavior.sameGroup,
      );

      // Disallowed: top-level -> group, group -> other group, group -> top,
      // top-level -> different pin section.
      get()
        ..move('a', 1) // null -> g1
        ..move('b', 3) // g1 -> g2
        ..move('b', 0) // g1 -> null
        ..move('a', 6); // none -> leading
      await tester.pump();
      expect(events, isEmpty);

      // Allowed: within same group g1.
      get().move('b', 2);
      await tester.pump();
      expect(events.last.order, ['a', 'c', 'b', 'd', 'e', 'f', 'p']);
      expect((events.last.from, events.last.to), (1, 2));

      // Allowed: top-level to top-level in same section.
      get().move('a', 5);
      await tester.pump();
      expect(events.last.order, ['c', 'b', 'd', 'e', 'f', 'a', 'p']);
      expect((events.last.from, events.last.to), (0, 5));
    });

    testWidgets('filtered preserves behavior and pin enforcement', (
      tester,
    ) async {
      final (getSame, eventsSame) = await pumpPanel(
        tester,
        [col('p', pin: MzColumnPin.leading), col('a'), col('b')],
        MzColumnReorderBehavior.sameSection,
      );
      final subsetSame = [getSame().columns[0], getSame().columns[1]];
      getSame().filtered(subsetSame).move('a', 0);
      await tester.pump();
      expect(eventsSame, isEmpty);

      final (getAll, eventsAll) = await pumpPanel(
        tester,
        [col('p', pin: MzColumnPin.leading), col('a'), col('b')],
        MzColumnReorderBehavior.all,
      );
      final subsetAll = [getAll().columns[0], getAll().columns[1]];
      getAll().filtered(subsetAll).move('a', 0);
      await tester.pump();
      expect(eventsAll.single.order, ['a', 'p', 'b']);
      expect(eventsAll.single.pin, MzColumnPin.leading);
      expect(getAll().pinOf('a'), MzColumnPin.leading);
    });
  });
}

// ---- columns/mz_column_panel_test.dart ----
// The columns tool panel in a side sheet (showMzColumnPanel,
// columns/mz_column_panel.dart): it opens the MzTableSlots.showSideSheet
// in scope (Material's under MzMaterialTableTheme; nothing without one)
// with the app's panel, which the sheet's close closes; the panel's look
// is the MzTableSlots.columnPanelBuilder, the sheet carries it, and the
// open sheet follows the changes the app applies. The sheet's slide in
// and out leaks nothing.
//
// Ported from the sheet cases of test/legacy/columns/mz_column_panel_test
// .dart and test/legacy/columns/mz_column_panel_leak_test.dart.

/// The app: its columns and grouping, applying every change it hears.
class _App1 extends ChangeNotifier {
  List<MzColumnNode> columns = [
    for (final id in ['a', 'b', 'c'])
      MzColumn(
        id: id,
        title: id.toUpperCase(),
        text: (i) => '$id$i',
        actions: id == 'c'
            ? ({...MzColumnAction.defaults}..remove(MzColumnAction.reorder))
            : MzColumnAction.defaults,
      ),
  ];
  List<Object> grouped = const [];

  MzColumnHiding get hiding => MzColumnHiding(
    onChanged: (c) {
      columns = c.applyTo(columns);
      notifyListeners();
    },
  );
  MzColumnReordering get reordering => MzColumnReordering(
    onReorder: (e) {
      if (e is! MzColumnReorderEnd) return;
      columns = e.applyTo(columns);
      notifyListeners();
    },
  );
  MzTableGrouping get grouping => MzTableGrouping(
    groupedColumns: grouped,
    onGroupingChanged: (change) {
      grouped = change.columnIds;
      notifyListeners();
    },
  );

  /// The app's panel over its columns, built again with each change.
  Widget panel(VoidCallback close) => ListenableBuilder(
    listenable: this,
    builder: (context, _) => MzColumnPanel(
      columns: columns,
      hiding: hiding,
      reordering: reordering,
      grouping: grouping,
      onClose: close,
    ),
  );
}

Widget _opener(_App1 app) => Builder(
  builder: (context) => TextButton(
    onPressed: () => showMzColumnPanel(
      context: context,
      builder: (context, close) => app.panel(close),
    ),
    child: const Text('open'),
  ),
);

void _run1() {
  late _App1 app;
  setUp(() => app = _App1());
  tearDown(() => app.dispose());

  testWidgets('showMzColumnPanel opens a side sheet and closes', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        builder: MzMaterialTableTheme.builder,
        home: Scaffold(body: _opener(app)),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byType(MzColumnPanel), findsOneWidget);
    // The Material panel lists the columns; a tick reports, the app
    // applies it and the open sheet shows it.
    final first = find.byType(Checkbox).first;
    expect(tester.widget<Checkbox>(first).value, isTrue);
    await tester.tap(first);
    await tester.pumpAndSettle();
    expect((app.columns.first as MzColumn).hidden, isTrue);
    expect(tester.widget<Checkbox>(find.byType(Checkbox).first).value, isFalse);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.byType(MzColumnPanel), findsNothing);
  });

  testWidgets('without a sheet in scope it shows nothing', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: _opener(app))));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byType(MzColumnPanel), findsNothing);
  });

  testWidgets('theme slots replace the sheet and the panel', (tester) async {
    MzColumnPanelDetails? seen;
    var sheets = 0;
    await tester.pumpWidget(
      MaterialApp(
        builder: MzMaterialTableTheme.builder,
        home: MzTableSlots(
          showSideSheet: (context, details) async {
            sheets++;
            await showDialog<void>(
              context: context,
              builder: (context) =>
                  details.builder(context, () => Navigator.pop(context)),
            );
          },
          columnPanelBuilder: (context, details) {
            seen = details;
            return const Text('custom panel');
          },
          child: Material(child: _opener(app)),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(sheets, 1);
    expect(find.text('custom panel'), findsOneWidget);
    expect(seen!.columns.map((c) => c.id), ['a', 'b', 'c']);
    seen!.move('c', 0);
    await tester.pump();
    expect(
      (app.columns.first as MzColumn).id,
      'a',
      reason: 'c is not reorderable',
    );
    seen!.setGrouped('b', grouped: true);
    expect(app.grouped, ['b']);
    // The open sheet follows the change the app applied.
    await tester.pump();
    expect(seen!.isGrouped('b'), isTrue);
    expect(seen!.onClose, isNotNull);
    seen!.onClose!();
    await tester.pumpAndSettle();
    expect(find.text('custom panel'), findsNothing);
  });

  // Leaks are tracked in every test (flutter_test_config.dart).
  testWidgets('the side sheet slides in and out without leaking', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        builder: MzMaterialTableTheme.builder,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showMzColumnPanel(
                context: context,
                builder: (context, close) =>
                    MzColumnPanel(columns: const [], onClose: close),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.byType(MzColumnPanel), findsNothing);
  });

  testWidgets(
    'panel setPin respects MzColumnAction.pin and debugFillProperties',
    (tester) async {
      final pinChanges = <MzColumnPinChange>[];
      final groupChanges = <MzGroupingChange>[];
      MzColumnPanelDetails? seen;
      final panel = MzColumnPanel(
        columns: [
          MzColumn.rowNumber(id: 'rn'),
          const MzColumn(id: 'locked', title: 'Locked', actions: {}),
          const MzColumn(id: 'a', title: 'A'),
        ],
        pinning: MzTablePinning(onPinChanged: pinChanges.add),
        grouping: MzTableGrouping(onGroupingChanged: groupChanges.add),
        builder: (context, details) {
          seen = details;
          return const SizedBox.shrink();
        },
      );
      expect(panel.toStringDeep(), contains('columns'));
      await pumpApp(tester, panel);
      seen!.setPin!('locked', MzColumnPin.leading);
      seen!.setGrouped('rn', grouped: true);
      expect(pinChanges, isEmpty);
      expect(groupChanges, isEmpty);
      seen!.setPin!('a', MzColumnPin.leading);
      expect(pinChanges, hasLength(1));
    },
  );
}
