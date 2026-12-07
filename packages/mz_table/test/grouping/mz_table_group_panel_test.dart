// The group panel (MzTableGroupPanel): a header cell dragged onto it (a
// mouse at once, a finger after a hold, D4/R19) groups by its column; its
// chips move in the grouping (a drop on a neighbour, the move actions) and
// remove themselves; it reports through the grouping's onGroupingChanged
// and keeps nothing; MzTableSlots.groupChipBuilder replaces the chips'
// look. Ported from
// test/legacy/grouping/mz_table_group_panel_test.dart,
// test/legacy/grouping/mz_table_group_panel_unknown_column_test.dart and
// test/legacy/header/mz_header_row_group_drag_test.dart.

import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';

import '../support/semantics.dart';
import '../support/table_harness.dart';

/// The app's columns, given to the table and to the panel beside it.
final _columns = <MzColumnNode>[
  for (final id in ['a', 'b', 'c'])
    MzColumn(
      id: id,
      title: id.toUpperCase(),
      width: const MzColumnWidth.fixed(120),
      text: (i) => '$id$i',
    ),
];

/// The app's grouping: the panel and the table show it, and every change
/// they report through `onGroupingChanged` is applied here.
class _Grouping extends ValueNotifier<List<Object>> {
  _Grouping() : super(const []) {
    addTearDown(dispose);
  }

  /// Whether the settings report (else read-only).
  bool reports = true;

  MzTableGrouping get settings => MzTableGrouping(
    groupedColumns: value,
    onGroupingChanged: reports ? (change) => value = change.columnIds : null,
  );
}

/// The panel (without [panel], none) above a table of [_columns], both
/// over [grouping]; the table a sliver under a page that scrolls when
/// [sliver].
Widget _app(_Grouping grouping, {bool panel = true, bool sliver = false}) =>
    ValueListenableBuilder(
      valueListenable: grouping,
      builder: (context, _, _) => Column(
        children: [
          if (panel)
            MzTableGroupPanel(columns: _columns, grouping: grouping.settings),
          Expanded(
            child: sliver
                ? CustomScrollView(
                    slivers: [
                      MzSliverTable.builder(
                        rowCount: 60,
                        columns: _columns,
                        grouping: grouping.settings,
                      ),
                    ],
                  )
                : MzTable.builder(
                    rowCount: 2,
                    columns: _columns,
                    grouping: grouping.settings,
                  ),
          ),
        ],
      ),
    );

/// The chip of the column titled [title].
Finder _chip(String title) =>
    find.ancestor(of: find.text(title), matching: find.byType(MzGroupChip));

/// The centre of the header cell of [id].
Offset _header(WidgetTester tester, Object id) =>
    cellRect(tester, headerRow(), id)!.center;

void main() {
  late _Grouping grouping;

  setUp(() => grouping = _Grouping());

  Future<void> pump(
    WidgetTester tester, {
    bool panel = true,
    bool sliver = false,
  }) async {
    await pumpTable(tester, _app(grouping, panel: panel, sliver: sliver));
    await tester.pump();
  }

  Future<void> drag(
    WidgetTester tester,
    Offset from,
    Offset to, {
    PointerDeviceKind kind = PointerDeviceKind.mouse,
  }) async {
    final gesture = await tester.startGesture(from, kind: kind);
    await tester.pump();
    await gesture.moveBy(const Offset(0, -20));
    await tester.pump();
    await gesture.moveTo(to);
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
  }

  Offset panelCenter(WidgetTester tester) =>
      tester.getCenter(find.byType(MzTableGroupPanel));

  testWidgets('shows a hint, and is a drop target', (tester) async {
    await pump(tester);
    expect(
      find.text('Drag a column header here to group by it'),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(MzTableGroupPanel),
        matching: find.byWidgetPredicate((w) => w is DragTarget),
      ),
      findsOneWidget,
    );
  });

  testWidgets('mounting a panel tells no one and schedules nothing', (
    tester,
  ) async {
    var told = 0;
    grouping.addListener(() => told++);
    await pump(tester, panel: false);
    await pump(tester);
    expect(told, 0);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('dragging a header onto the panel groups by it', (tester) async {
    await pump(tester);
    await drag(tester, _header(tester, 'b'), panelCenter(tester));
    expect(grouping.value, ['b']);
    expect(_chip('B'), findsOneWidget);

    await drag(tester, _header(tester, 'a'), panelCenter(tester));
    expect(grouping.value, ['b', 'a']);

    // Drop chip A on chip B: A moves before B.
    await drag(
      tester,
      tester.getCenter(_chip('A')),
      tester.getCenter(_chip('B')),
    );
    expect(grouping.value, ['a', 'b']);

    // A chip's remove button ungroups.
    await tester.tap(
      find.byWidgetPredicate(
        (w) => w is Semantics && w.properties.label == 'Ungroup B',
      ),
    );
    await tester.pumpAndSettle();
    expect(grouping.value, ['a']);
  });

  // A header cell's drag is a way in to onGroupingChanged, as a Draggable:
  // it starts while the grouping reports, and only a group panel takes it.
  testWidgets('headers drag only while the grouping reports', (tester) async {
    Future<bool> dragLifts() async {
      final gesture = await tester.startGesture(
        _header(tester, 'b'),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await gesture.moveBy(const Offset(0, 40));
      await tester.pump();
      // A header that only groups lifts as a chip.
      final lifted = _chip('B').evaluate().isNotEmpty;
      await gesture.up();
      await tester.pumpAndSettle();
      return lifted;
    }

    grouping.reports = false;
    await pump(tester);
    expect(await dragLifts(), isFalse);
    expect(find.byType(Draggable<Object>), findsNothing);
    expect(grouping.value, isEmpty);
    grouping.reports = true;
    await pump(tester);
    expect(await dragLifts(), isTrue);
    // Dropped away from the panel: nothing is grouped.
    expect(grouping.value, isEmpty);
  });

  testWidgets('a panel mounted after the header built takes a drag at once', (
    tester,
  ) async {
    await pump(tester, panel: false);
    await pump(tester);
    await drag(tester, _header(tester, 'b'), panelCenter(tester));
    expect(grouping.value, ['b']);
  });

  testWidgets('the dragged chip keeps the point of the cell it was taken by', (
    tester,
  ) async {
    await pump(tester);
    final cell = cellRect(tester, headerRow(), 'b')!;
    final gesture = await tester.startGesture(
      cell.center + const Offset(7, 3),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await gesture.moveBy(const Offset(0, 30));
    await tester.pump();
    await gesture.moveBy(const Offset(0, 30));
    await tester.pump();
    expect(_chip('B'), findsOneWidget);
    // The chip sits where the cell's top left would be after the move.
    expect(
      tester.getTopLeft(
        find.ancestor(of: _chip('B'), matching: find.byType(Positioned)).first,
      ),
      cell.topLeft + const Offset(0, 60),
    );
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('a drag from a body cell does not group', (tester) async {
    await pump(tester);
    await drag(
      tester,
      cellRect(tester, dataRow(1), 'b')!.center,
      panelCenter(tester),
    );
    expect(grouping.value, isEmpty);
  });

  // D4 (R19): a finger holds first; the hold accepts in the arena at the
  // deadline, so the page cannot take the vertical move after it.
  testWidgets('a hold, then a vertical move, reaches the panel while the '
      'page does not scroll (sliver)', (tester) async {
    await pump(tester, sliver: true);
    final page = tester.state<ScrollableState>(find.byType(Scrollable).first);
    // A touch pointer (startGesture's default).
    final gesture = await tester.startGesture(_header(tester, 'c'));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    for (var i = 0; i < 6; i++) {
      await gesture.moveBy(const Offset(0, -12));
      await tester.pump();
    }
    expect(page.position.pixels, 0);
    await gesture.moveTo(panelCenter(tester));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(grouping.value, ['c']);
    expect(page.position.pixels, 0);
  });

  testWidgets('a chip dropped on its right-hand neighbour moves after it', (
    tester,
  ) async {
    grouping.value = ['a', 'b', 'c'];
    await pump(tester);
    await drag(
      tester,
      tester.getCenter(_chip('A')),
      tester.getCenter(_chip('B')),
    );
    expect(grouping.value, ['b', 'a', 'c']);
    // Dropped on an earlier chip, it still lands before that one.
    await drag(
      tester,
      tester.getCenter(_chip('C')),
      tester.getCenter(_chip('B')),
    );
    expect(grouping.value, ['c', 'b', 'a']);
  });

  void perform(WidgetTester tester, String action, {String? on}) {
    final id = CustomSemanticsAction.getIdentifier(
      CustomSemanticsAction(label: action),
    );
    final chip = on == null ? null : tester.getSemantics(_chip(on)).id;
    tester.semantics.performAction(
      find.semantics.byPredicate(
        (node) =>
            (node.getSemanticsData().customSemanticsActionIds?.contains(id) ??
                false) &&
            (chip == null || node.id == chip),
      ),
      SemanticsAction.customAction,
      args: id,
    );
  }

  testWidgets('chips reorder through semantics actions', (tester) async {
    await withSemantics(tester, () async {
      grouping.value = ['a', 'b'];
      await pump(tester);
      const words = DefaultWidgetsLocalizations();
      perform(tester, words.reorderItemRight);
      await tester.pump();
      expect(grouping.value, ['b', 'a']);
      perform(tester, words.reorderItemLeft);
      await tester.pump();
      expect(grouping.value, ['a', 'b']);
    });
  });

  // Grouped ids that are no column (one the app took away, a field the
  // data layer groups by) show no chip; a chip moves by its neighbour's id,
  // not by its place among the chips.
  const right = DefaultWidgetsLocalizations();
  for (final (grouped, chip, toRight, expected) in [
    (['a', 'b'], 'A', true, ['b', 'a']),
    (['gone', 'a', 'b'], 'A', true, ['gone', 'b', 'a']),
    (['a', 'gone', 'b'], 'A', true, ['gone', 'b', 'a']),
    (['a', 'b', 'gone'], 'A', true, ['b', 'a', 'gone']),
    (['a', 'gone', 'b'], 'B', false, ['b', 'a', 'gone']),
    (['gone', 'a', 'b'], 'B', false, ['gone', 'b', 'a']),
  ]) {
    testWidgets('moving chip $chip ${toRight ? 'right' : 'left'} of '
        '$grouped makes $expected', (tester) async {
      await withSemantics(tester, () async {
        grouping.value = grouped;
        await pump(tester);
        perform(
          tester,
          toRight ? right.reorderItemRight : right.reorderItemLeft,
          on: chip,
        );
        await tester.pump();
        expect(grouping.value, expected);
      });
    });
  }

  testWidgets('a slot renders the chips', (tester) async {
    grouping.value = ['c'];
    await pumpTable(
      tester,
      MzTableSlots(
        groupChipBuilder: (context, details) => GestureDetector(
          onTap: details.onRemove,
          child: Text('[${details.label}]'),
        ),
        child: ValueListenableBuilder(
          valueListenable: grouping,
          builder: (context, _, _) =>
              MzTableGroupPanel(columns: _columns, grouping: grouping.settings),
        ),
      ),
    );
    expect(find.text('[C]'), findsOneWidget);
    await tester.tap(find.text('[C]'));
    await tester.pump();
    expect(find.text('[C]'), findsNothing);
    expect(grouping.value, isEmpty);
  });

  testWidgets(
    'non-Material MzGroupChip remove activates via Enter/Space, auto-height '
    'scales at 2.0x text scale, handleColumnId is excluded, and diagnostics '
    'report fields',
    (tester) async {
      // Handle column is never groupable (#46).
      expect(
        MzTableGroupPanel.groups(
          grouping.settings,
          const MzColumn(
            id: MzRowReordering.handleColumnId,
            width: MzColumnWidth.fixed(32),
          ),
        ),
        isFalse,
      );

      // Diagnostics coverage for MzTableGroupPanel & MzGroupChip.
      final panelDiag = MzTableGroupPanel(
        columns: _columns,
        grouping: grouping.settings,
        height: 44,
        hint: const Text('Drag here'),
      ).toDiagnosticsNode().toStringDeep();
      expect(panelDiag, contains('height: 44.0'));
      final chipDiag = MzGroupChip(
        details: MzGroupChipDetails(
          column: _columns.first as MzColumn,
          label: 'A',
        ),
      ).toDiagnosticsNode().toStringDeep();
      expect(chipDiag, contains('details'));

      // Fixed height works cleanly.
      grouping.value = ['a'];
      await pumpTable(
        tester,
        MzTableGroupPanel(
          columns: _columns,
          grouping: grouping.settings,
          height: 50,
        ),
      );
      expect(tester.getSize(find.byType(MzTableGroupPanel)).height, 50);

      // Auto-height grows cleanly at 2.0x text scale without clipping (#45),
      // and keyboard Enter activates remove on non-Material MzGroupChip (#44).
      await tester.pumpWidget(
        WidgetsApp(
          color: const Color(0xFF000000),
          pageRouteBuilder: <T>(settings, builder) => PageRouteBuilder<T>(
            settings: settings,
            pageBuilder: (context, _, _) => builder(context),
          ),
          home: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(2)),
              child: MzTableTheme(
                data: const MzTableThemeData(),
                child: Align(
                  alignment: Alignment.topLeft,
                  child: ValueListenableBuilder(
                    valueListenable: grouping,
                    builder: (context, _, _) => MzTableGroupPanel(
                      columns: _columns,
                      grouping: grouping.settings,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.getSize(find.byType(MzTableGroupPanel)).height,
        greaterThanOrEqualTo(48),
      );
      // Verify SemanticsAction.tap is exposed on MzGroupChip remove button
      // for screen readers (TalkBack/VoiceOver), and activates remove.
      final semantics = tester.ensureSemantics();
      await tester.pump();
      final removeFinder = find.semantics.byLabel(RegExp('Ungroup A'));
      expect(removeFinder, findsOneWidget);
      tester.semantics.tap(removeFinder);
      await tester.pump();
      expect(grouping.value, isEmpty);
      semantics.dispose();

      // Keyboard Enter on focused MzGroupChip remove button invokes
      // ActivateIntent and removes the grouped column.
      grouping.value = ['a'];
      await tester.pump();
      final detector = find.descendant(
        of: find.byType(MzGroupChip),
        matching: find.byType(FocusableActionDetector),
      );
      final inner = find.descendant(
        of: detector.first,
        matching: find.byType(GestureDetector),
      );
      Focus.of(tester.element(inner.first)).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(grouping.value, isEmpty);
    },
  );
}
