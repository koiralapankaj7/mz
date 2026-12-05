// Each composition page under the pointer and the keys (exercisePage), the
// first test of the folder, then each page's own feature; gallery_test
// opens every page too.

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/mz_table.dart';
// The rebuilt table's rows, as mz_table's own tests read them.
// ignore: implementation_imports
import 'package:mz_table/src/rendering/render_mz_table_row.dart';

import '../page_test_utils.dart';

/// Where the header of table [table] (0: the top one) puts column [id],
/// in global coordinates; null while the column is off screen.
double? _headerLeft(WidgetTester tester, int table, Object id) =>
    _headerCell(tester, table, id)?.left;

/// The header cell of column [id] in table [table], in global
/// coordinates; null while the column is off screen.
Rect? _headerCell(WidgetTester tester, int table, Object id) {
  final row = find
      .descendant(
        of: find.byType(MzTable).at(table),
        matching: find.byElementPredicate(
          (e) => switch (e.renderObject) {
            final RenderMzTableRow row => row.role == MzTableRowRole.header,
            _ => false,
          },
        ),
      )
      .evaluate()
      .map((e) => e.renderObject! as RenderMzTableRow)
      .firstWhere((r) => r.attached);
  return switch (row.debugCellRects[id]) {
    final rect? => row.localToGlobal(rect.topLeft) & rect.size,
    null => null,
  };
}

void main() {
  testWidgets('the linked tables scroll sideways together, and apart when '
      'unlinked', (tester) async {
    await pumpPage(tester, 'linked-tables');
    final email = _headerLeft(tester, 0, 'email')!;
    expect(_headerLeft(tester, 1, 'email'), email);
    // A resize in the bottom table resizes the column in both.
    final cell = _headerCell(tester, 1, 'email')!;
    final drag = await tester.startGesture(
      Offset(cell.right - 1, cell.center.dy),
      kind: PointerDeviceKind.mouse,
    );
    await drag.moveBy(const Offset(40, 0));
    await drag.up();
    await tester.pumpAndSettle();
    final wider = _headerCell(tester, 0, 'email')!.width;
    expect(wider, greaterThan(cell.width));
    expect(_headerCell(tester, 1, 'email')!.width, wider);
    await tapButton(tester, 'Shared to end');
    await tester.pumpAndSettle();
    expect(readout('shared offset'), isNot(contains('shared offset: 0\n')));
    // The bottom table follows, and the pinned Name stays put in both.
    final last = _headerLeft(tester, 0, 'projects');
    expect(last, isNotNull);
    expect(_headerLeft(tester, 1, 'projects'), last);
    expect(_headerLeft(tester, 1, 'name'), _headerLeft(tester, 0, 'name'));
    await tapButton(tester, 'Shared to start');
    await tester.pumpAndSettle();
    expect(_headerLeft(tester, 1, 'email'), email);

    // Unlinked, each table keeps its own offset.
    final linked = find.byKey(const ValueKey('switch-Linked'));
    await tester.ensureVisible(linked);
    await tester.tap(linked);
    await tester.pumpAndSettle();
    await tapButton(tester, 'Shared to end');
    await tester.pumpAndSettle();
    expect(_headerLeft(tester, 0, 'projects'), last);
    expect(_headerLeft(tester, 1, 'email'), email);
    await tapButton(tester, 'Bottom +300');
    await tester.pumpAndSettle();
    expect(
      _headerLeft(tester, 1, 'email') ?? double.negativeInfinity,
      lessThan(email),
    );
    expect(_headerLeft(tester, 0, 'projects'), last);
    expect(tester.takeException(), isNull);
    await unmountPage(tester);
  });

  for (final id in [
    'linked-tables',
    'frame',
    'app-rows',
    'cell-rows',
    'cell-row-reorder',
    'cell-row-spans',
  ]) {
    testWidgets(
      '$id takes a click and the arrow keys',
      (tester) => exercisePage(tester, id),
    );
  }

  testWidgets('the app rows page grows its notes to their text, and '
      'moves one by its grip', (tester) async {
    await pumpPage(tester, 'app-rows');
    Finder rows(MzTableRowRole role) => find.byElementPredicate(
      (e) => switch (e.renderObject) {
        final RenderMzTableRow row => row.attached && row.role == role,
        _ => false,
      },
    );
    double heightOf(Finder rows) =>
        (rows.evaluate().first.renderObject! as RenderBox).size.height;
    final notes = rows(MzTableRowRole.custom);
    expect(notes, findsWidgets);
    final dataHeight = heightOf(rows(MzTableRowRole.data));
    double noteHeight() => heightOf(notes);
    final grown = noteHeight();
    expect(grown, greaterThan(dataHeight));
    // One line each without autoHeight.
    await tapButton(tester, 'Rows fit their content');
    expect(noteHeight(), dataHeight);
    await tapButton(tester, 'Rows fit their content');
    expect(noteHeight(), grown);
    // The first note down by its grip, past two rows: the page logs the
    // move and keeps the note.
    final grip = find
        .descendant(of: notes.first, matching: find.byType(MzRowDragHandle))
        .first;
    final drag = await tester.startGesture(
      tester.getCenter(grip),
      kind: PointerDeviceKind.mouse,
    );
    for (var i = 0; i < 12; i++) {
      await drag.moveBy(const Offset(0, 10));
      await tester.pump();
    }
    await drag.up();
    await tester.pumpAndSettle();
    expect(find.textContaining('MzRowReorderEnd'), findsOneWidget);
    expect(notes, findsWidgets);
    expect(tester.takeException(), isNull);
    await unmountPage(tester);
  });
}
