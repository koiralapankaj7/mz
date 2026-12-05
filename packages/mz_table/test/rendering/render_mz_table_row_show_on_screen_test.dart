// RenderMzTableRow.showCellOnScreen (a cell's reveal, as
// RenderObject.showOnScreen): a body cell scrolls the body to it; a cell of
// a pinned column always shows, so its reveal leaves the body where it is
// (as a list's reveal of a child outside its own scroll leaves that scroll
// alone); a body cell shows clear of the scrolled-past columns that stay
// over it (legacy's scrollToColumn). Found by the port of legacy's keys
// fuzz.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/rows/raw_mz_table_row.dart';

void main() {
  _ensureVisible();
  late ScrollController body;
  late MzTableController controller;

  setUp(() {
    body = ScrollController();
    controller = MzTableController();
  });
  tearDown(() {
    body.dispose();
    controller.dispose();
  });

  Future<void> pump(WidgetTester tester, MzColumnPin pin) => tester.pumpWidget(
    MaterialApp(
      home: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 300,
          height: 200,
          child: MzTable.builder(
            rowCount: 5,
            itemExtent: 30,
            controller: controller,
            horizontalDetails: ScrollableDetails.horizontal(controller: body),
            columns: [
              MzColumn(
                id: 'pinned',
                width: const MzColumnWidth.fixed(80),
                pin: pin,
                text: (i) => 'p$i',
              ),
              for (var c = 0; c < 4; c++)
                MzColumn(
                  id: c,
                  width: const MzColumnWidth.fixed(100),
                  text: (i) => '$c-$i',
                ),
            ],
          ),
        ),
      ),
    ),
  );

  for (final pin in [MzColumnPin.leading, MzColumnPin.trailing]) {
    testWidgets('a $pin cell shows without scrolling the body', (tester) async {
      await pump(tester, pin);
      body.jumpTo(60);
      await tester.pump();
      unawaited(controller.revealCell(1, 'pinned'));
      await tester.pump();
      expect(body.offset, 60);
    });
  }

  testWidgets('a body cell scrolls the body to it', (tester) async {
    await pump(tester, MzColumnPin.leading);
    unawaited(controller.revealCell(1, 3));
    await tester.pump();
    // The last body column's end at the viewport's end: 80 + 400 - 300.
    expect(body.offset, 180);
  });

  testWidgets('a body cell shows beside a stuck scrolled-past column', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 250,
            height: 200,
            child: MzTable.builder(
              rowCount: 5,
              itemExtent: 30,
              controller: controller,
              horizontalDetails: ScrollableDetails.horizontal(controller: body),
              columns: [
                for (final (id, pin) in [
                  ('a', MzColumnPin.leadingWhenScrolledPast),
                  ('b', MzColumnPin.none),
                  ('c', MzColumnPin.none),
                  ('d', MzColumnPin.none),
                ])
                  MzColumn(
                    id: id,
                    width: const MzColumnWidth.fixed(100),
                    pin: pin,
                    text: (i) => '$id$i',
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    // a sticks at the leading edge, over where b would show.
    body.jumpTo(150);
    await tester.pump();
    unawaited(controller.revealCell(1, 'b'));
    await tester.pump();
    // b at 100 to 200, beside a (the bare body's rule scrolled to 100,
    // which left b under a).
    expect(body.offset, 0);
  });
}

// Ported from test/legacy/cell_row/mz_cell_row_pointer_layout_test.dart:
// Scrollable.ensureVisible on a widget cell that shows sideways scrolls
// only the rows to it (its row to the top), not the body.
void _ensureVisible() {
  testWidgets('Scrollable.ensureVisible keeps an on-screen cell put '
      'sideways', (tester) async {
    final body = ScrollController();
    final vertical = ScrollController();
    addTearDown(body.dispose);
    addTearDown(vertical.dispose);
    final key = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 400,
            height: 300,
            child: MzTable.builder(
              rowCount: 20,
              itemExtent: 40,
              header: null,
              verticalDetails: ScrollableDetails.vertical(controller: vertical),
              horizontalDetails: ScrollableDetails.horizontal(controller: body),
              columns: [
                for (var i = 0; i < 10; i++)
                  MzColumn(
                    id: 'c$i',
                    width: const MzColumnWidth.fixed(200),
                    cellBuilder: (_, cell) => SizedBox.expand(
                      key: cell.row == 10 && i == 0 ? key : null,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    // Row 10 built, part way down the view.
    vertical.jumpTo(200);
    await tester.pump();
    await Scrollable.ensureVisible(key.currentContext!);
    await tester.pump();
    // Cell 0 of row 10 is at the start sideways: no sideways scroll.
    expect(body.offset, 0);
    // The rows scroll row 10 (400..440) to their top.
    expect(vertical.offset, 400);
  });

  testWidgets(
    'getOffsetToReveal horizontal, wide columns, and scroll areas reveal',
    (tester) async {
      final body = ScrollController();
      addTearDown(body.dispose);
      final targetKey = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 300,
                height: 200,
                child: MzTable.builder(
                  rowCount: 1,
                  itemExtent: 40,
                  header: null,
                  horizontalDetails: ScrollableDetails.horizontal(
                    controller: body,
                  ),
                  pinning: const MzTablePinning(
                    leadingExtent: MzPinExtent.pixels(80),
                    trailingExtent: MzPinExtent.pixels(80),
                  ),
                  columns: [
                    MzColumn(
                      id: 'ls0',
                      pin: MzColumnPin.leadingScrollArea,
                      width: const MzColumnWidth.fixed(60),
                      text: (_) => 'ls0',
                    ),
                    MzColumn(
                      id: 'ls1',
                      pin: MzColumnPin.leadingScrollArea,
                      width: const MzColumnWidth.fixed(60),
                      text: (_) => 'ls1',
                    ),
                    MzColumn(
                      id: 'wideStart',
                      width: const MzColumnWidth.fixed(220),
                      text: (_) => 'wideStart',
                    ),
                    MzColumn(
                      id: 'wideNum',
                      numeric: true,
                      width: const MzColumnWidth.fixed(220),
                      cellBuilder: (_, _) => SizedBox.expand(
                        key: targetKey,
                        child: const Text('n'),
                      ),
                    ),
                    MzColumn(
                      id: 'ts0',
                      pin: MzColumnPin.trailingScrollArea,
                      width: const MzColumnWidth.fixed(60),
                      text: (_) => 'ts0',
                    ),
                    MzColumn(
                      id: 'ts1',
                      pin: MzColumnPin.trailingScrollArea,
                      width: const MzColumnWidth.fixed(60),
                      text: (_) => 'ts1',
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      // Scroll areas reveal both ways.
      final row = tester.renderObject<RenderMzTableRow>(
        find.byType(RawMzTableRow).first,
      )..showCellOnScreen('ls1');
      await tester.pump();
      row.showCellOnScreen('ls0');
      await tester.pump();
      row.showCellOnScreen('ts1');
      await tester.pump();
      row.showCellOnScreen('ts0');
      await tester.pump();
      // Wide body columns use _alignedEdge (start vs numeric end).
      row.showCellOnScreen('wideNum');
      await tester.pump();
      expect(body.offset, greaterThan(0));
      row.showCellOnScreen('wideStart');
      await tester.pump();
      // Direct horizontal getOffsetToReveal exercises bodyOffsetToReveal.
      final target = targetKey.currentContext!.findRenderObject()!;
      expect(
        row.getOffsetToReveal(target, 0, axis: Axis.horizontal).offset,
        greaterThan(0),
      );
      // Unattached / non-body target keeps current offset.
      expect(
        row.getOffsetToReveal(row, 0, axis: Axis.horizontal).offset,
        body.offset,
      );
      // Direct showOnScreen(rect:) on a wide body cell exercises _alignedEdge.
      final wideNumRect = row.cellRectOf('wideNum', clipped: false)!;
      row.showOnScreen(rect: wideNumRect);
      await tester.pump();
      expect(body.offset, greaterThan(0));
      // Unmatched wide rect returns null from _alignedEdge cleanly.
      row.showOnScreen(rect: const Rect.fromLTWH(5, 0, 260, 40));
      await tester.pump();
    },
  );
}
