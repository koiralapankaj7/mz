// The width of a `fit` column is that of its sample and its header, wherever
// the table is scrolled, and follows new columns over the same rows.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/mz_table.dart';

import '../support/table_harness.dart';

void main() {
  late ScrollController scroll;
  setUp(() => scroll = ScrollController());
  tearDown(() => scroll.dispose());

  Future<double> widthOf(
    WidgetTester tester, {
    required String Function(int row) text,
    int version = 1,
    String id = 'n',
    int sampleSize = 100,
    ScrollController? controller,
  }) async {
    await pumpTable(
      tester,
      MzTable.builder(
        rowCount: 300,
        rowKey: (i) => i,
        dataVersion: version,
        itemExtent: 36,
        verticalDetails: ScrollableDetails.vertical(
          controller: controller ?? scroll,
        ),
        columns: [
          MzColumn(
            id: id,
            title: 'N',
            width: MzColumnWidth.fit(sampleSize: sampleSize),
            text: text,
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    return solutionOf(tester).widthById[id]!;
  }

  String longFurtherDown(int row) => row < 100 ? '$row' : 'invoice number $row';

  testWidgets('the width is the same at any scroll offset', (tester) async {
    final top = await widthOf(tester, text: longFurtherDown);
    for (final offset in [2.0, 7000.0, 7040.0]) {
      scroll.jumpTo(offset);
      await tester.pumpAndSettle();
      expect(await widthOf(tester, text: longFurtherDown), top);
    }
    await tester.pumpWidget(const SizedBox());
    final opened = ScrollController(initialScrollOffset: 7000);
    addTearDown(opened.dispose);
    expect(
      await widthOf(tester, text: longFurtherDown, controller: opened),
      top,
    );
  });

  testWidgets('new rows are sampled the same at any scroll offset', (
    tester,
  ) async {
    final widths = <double>{};
    for (final offset in [0.0, 2.0]) {
      await tester.pumpWidget(const SizedBox());
      await widthOf(tester, text: (i) => '$i', sampleSize: 3);
      scroll.jumpTo(offset);
      await tester.pumpAndSettle();
      widths.add(
        await widthOf(
          tester,
          text: (i) => i == 5 ? 'a very long new text' : '$i',
          version: 2,
          sampleSize: 3,
        ),
      );
    }
    expect(widths, hasLength(1));
  });

  for (final offset in [0.0, 500.0]) {
    testWidgets('new columns over the same rows are measured again, '
        'scrolled to $offset', (tester) async {
      await widthOf(tester, text: (i) => '$i');
      scroll.jumpTo(offset);
      await tester.pumpAndSettle();
      String amount(int i) => i == 50 ? 'NPR 1,234,567,890.00' : 'NPR 1.00';
      final sameId = await widthOf(tester, text: amount);
      final otherId = await widthOf(tester, text: amount, id: 'b');
      await tester.pumpWidget(const SizedBox());
      final fresh = await widthOf(tester, text: amount);
      expect((sameId, otherId), (fresh, fresh));
    });
  }
}
