// Keeps the README quick start compiling against the current API: the
// function below is the README snippet verbatim.

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';

/// Orders under one pinned "Open orders" header. [rowOf] gives each
/// order's row; make it once when the orders change, not in `build`.
Widget openOrders(List<String> orders, Map<String, int> rowOf) =>
    CustomScrollView(
      slivers: [
        MzSliver.builder(
          itemCount: orders.length + 1,
          itemKindBuilder: (index) => index == 0
              ? const MzSliverItemKind.header(level: 0)
              : MzSliverItemKind.item,
          // Each row's section start: the list reads the rows it shows,
          // not every row up front.
          itemSectionBuilder: (index) => index == 0 ? -1 : 0,
          itemExtent: 48,
          itemBuilder: (context, index) => index == 0
              ? const ColoredBox(
                  color: Colors.white,
                  child: Text('Open orders'),
                )
              : Text(orders[index - 1], key: ValueKey(orders[index - 1])),
          findChildIndexCallback: (key) =>
              key is ValueKey<String> ? rowOf[key.value] : null,
          // The same list: the same rows, so a rebuild reads only those
          // on screen.
          dataVersion: orders,
        ),
      ],
    );

/// The row of each order, under the header in row 0.
Map<String, int> rowsOf(List<String> orders) => {
  for (var i = 0; i < orders.length; i++) orders[i]: i + 1,
};

void main() {
  testWidgets('README quick start pins its header while rows scroll', (
    tester,
  ) async {
    final orders = [for (var i = 0; i < 100; i++) 'SO-$i'];
    await tester.pumpWidget(
      MaterialApp(home: openOrders(orders, rowsOf(orders))),
    );
    expect(find.text('Open orders'), findsOneWidget);
    expect(find.text('SO-0'), findsOneWidget);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -2000));
    await tester.pump();
    expect(find.text('SO-0'), findsNothing);
    expect(find.text('Open orders'), findsOneWidget);
    expect(tester.getTopLeft(find.text('Open orders')).dy, 0);
  });
}
