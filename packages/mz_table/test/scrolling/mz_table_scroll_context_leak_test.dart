// Leaks of body rows: the table's one sideways scroll (its position, the
// drag recognizer, the rows' offset) is disposed with the table, kept
// whatever the rows show, and rows that scroll away are freed.
//
// The 1:1 port of test/legacy/scrolling/mz_row_scroller_leak_test.dart
// (rows by index). Rewritten to the contract (blueprint §2.13 and D9:
// MzCellRowSync is deleted; the table's one horizontal position comes from
// its own ScrollContext, optionally driven by the app's ScrollController,
// as a Scrollable's): the legacy sync group is the app's controller, and
// "attached to the group" is the controller's positions. The legacy group
// counted three attachments (header, rows, bar) to its one scroll; the
// controller holds the one position all of them read.

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';

import '../support/leak_probes.dart';
import '../support/table_harness.dart';

List<MzColumnNode> _columns({bool widgetCells = false}) => [
  for (var c = 0; c < 8; c++)
    MzColumn(
      id: 'c$c',
      title: 'C$c',
      width: const MzColumnWidth.fixed(120),
      text: widgetCells && c == 0 ? null : (i) => 'r$i c$c',
      cellBuilder: widgetCells && c == 0
          ? (context, vicinity) => Text('w${vicinity.row}')
          : null,
    ),
];

Widget _app({
  ScrollController? controller,
  bool widgetCells = false,
  ScrollBehavior? behavior,
}) {
  Widget table = MzTable.builder(
    rowCount: 200,
    rowKey: (i) => i,
    horizontalDetails: ScrollableDetails.horizontal(controller: controller),
    columns: _columns(widgetCells: widgetCells),
  );
  if (behavior != null) {
    table = ScrollConfiguration(behavior: behavior, child: table);
  }
  return MaterialApp(
    home: Material(
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: 400, height: 300, child: table),
      ),
    ),
  );
}

void main() {
  enableLeakTracking();

  testWidgets(
    'drags, flings and the whole table: everything is disposed and freed',
    (tester) async {
      await tester.pumpWidget(_app());
      await tester.fling(dataRow(2), const Offset(-200, 0), 1500);
      await tester.pump(const Duration(milliseconds: 100));
      final rows = weakTree(tester);
      // A scroll far down replaces every row. The flinging row's cells
      // ignore the pointer, so the drag hits the table's scrolls only.
      await tester.drag(
        dataRow(2),
        const Offset(0, -1500),
        warnIfMissed: false,
      );
      await tester.pumpAndSettle();
      expect(dataRow(2), findsNothing);
      await expectUnmountedFreed(tester, rows);
      await expectAllFreed(tester, weakTree(tester));
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  testWidgets('rows that mount widget cells keep the one scroll of the table', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_app(controller: controller));
    // The one position the header row, the rows and the horizontal
    // scrollbar a desktop's scroll behavior asks for all read.
    expect(controller.positions, hasLength(1));
    controller.jumpTo(100);
    await tester.pump();
    final painted = weakTree(tester);

    await tester.pumpWidget(_app(controller: controller, widgetCells: true));
    await tester.pump();
    expect(find.text('w2'), findsOneWidget);
    // Still one scroll for all rows; rows keep the offset.
    expect(controller.positions, hasLength(1));
    expect(controller.offset, 100);
    await expectUnmountedFreed(tester, painted);

    await tester.pumpWidget(_app(controller: controller));
    await tester.pump();
    expect(controller.positions, hasLength(1));
    expect(controller.offset, 100);
    await expectAllFreed(tester, weakTree(tester));
    await tester.pumpWidget(const SizedBox());
    expect(controller.hasClients, isFalse);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets(
    'inside horizontal scrollbar strip with pinned columns leaks zero shaders '
    'across gutterLines toggle, unpinning, widening, and unmount',
    (tester) async {
      Widget build({
        bool gutterLines = true,
        bool pinned = true,
        double width = 300,
      }) => MaterialApp(
        home: Material(
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              height: 240,
              child: MzTableTheme(
                data: MzTableThemeData(
                  dataRowHeight: 40,
                  pinTheme: const MzTablePinThemeData(
                    shadow: MzPinShadow(
                      width: 4,
                      visibility: MzPinShadowVisibility.always,
                    ),
                  ),
                  scrollbars: MzTableScrollbars(
                    horizontalPlacement: MzScrollbarPlacement.inside,
                    gutterLines: gutterLines,
                  ),
                ),
                child: MzTable.builder(
                  rowCount: 10,
                  rowKey: (i) => i,
                  columns: [
                    MzColumn(
                      id: 'lead',
                      width: const MzColumnWidth.fixed(60),
                      pin: pinned ? MzColumnPin.leading : MzColumnPin.none,
                      text: (i) => 'L$i',
                    ),
                    for (var c = 0; c < 6; c++)
                      MzColumn(
                        id: 'c$c',
                        width: const MzColumnWidth.fixed(100),
                        text: (i) => 'r$i-c$c',
                      ),
                    MzColumn(
                      id: 'trail',
                      width: const MzColumnWidth.fixed(60),
                      pin: pinned ? MzColumnPin.trailing : MzColumnPin.none,
                      text: (i) => 'T$i',
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

      await tester.pumpWidget(build());
      await tester.pumpAndSettle();
      final tree = weakTree(tester);

      await tester.pumpWidget(build(gutterLines: false));
      await tester.pumpWidget(build());
      await tester.pumpWidget(build(pinned: false));
      await tester.pumpWidget(build());
      await tester.pumpWidget(build(width: 1000));
      await tester.pumpWidget(build());

      await expectAllFreed(tester, tree);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  testWidgets('a new controller: the old one holds nothing of the table', (
    tester,
  ) async {
    final first = ScrollController();
    final second = ScrollController();
    addTearDown(first.dispose);
    addTearDown(second.dispose);
    await tester.pumpWidget(_app(controller: first));
    await tester.pumpWidget(_app(controller: second));
    await tester.pump();
    expect(first.hasClients, isFalse);
    expect(second.positions, hasLength(1));
    await tester.pumpWidget(const SizedBox());
    expect(second.hasClients, isFalse);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('physics that change make a new position and dispose the old', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    await tester.pumpWidget(_app(behavior: const _Bouncing()));
    await tester.fling(dataRow(2), const Offset(-200, 0), 1500);
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    expect(debugDefaultTargetPlatformOverride, TargetPlatform.windows);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}

class _Bouncing extends MaterialScrollBehavior {
  const _Bouncing();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const BouncingScrollPhysics();
}
