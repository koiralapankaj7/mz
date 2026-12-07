// An arrow key in a list looks up the items of the nodes in the list's own
// traversal group, not of every node of the focus scope: a form of hundreds
// of focusables beside the list costs a key no lookup (each lookup is a
// walk up the render tree, as Flutter's directional policy reads each
// node's rect).

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/widgets/item_focus.dart';

import '../support/test_rows.dart';

/// Pumps a 20-row list beside a form of [formFields] focusables, focuses
/// row 2, and returns the item lookups each of five Down keys made.
Future<List<int>> _lookupsPerKey(WidgetTester tester, int formFields) async {
  final rows = [for (var i = 0; i < 20; i++) FocusNode(debugLabel: 'r$i')];
  final form = [
    for (var i = 0; i < formFields; i++) FocusNode(debugLabel: 'f$i'),
  ];
  for (final node in [...rows, ...form]) {
    addTearDown(node.dispose);
  }
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Row(
          children: [
            Expanded(
              child: CustomScrollView(
                slivers: [
                  MzSliver(
                    focus: const MzSliverFocus(arrowKeyTraversal: true),
                    delegate: testIndexed(
                      itemCount: rows.length,
                      idAt: (i) => 'r$i',
                      itemBuilder: (_, i) => Focus(
                        focusNode: rows[i],
                        child: SizedBox(height: 40, child: Text('r$i')),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(
              width: 100,
              child: Column(
                children: [
                  for (final node in form)
                    Focus(focusNode: node, child: const SizedBox(height: 1)),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
  rows[2].requestFocus();
  await tester.pumpAndSettle();
  final policy =
      FocusTraversalGroup.maybeOfNode(rows[2])! as MzPinAwareTraversalPolicy;
  final perKey = <int>[];
  for (var key = 0; key < 5; key++) {
    final before = policy.debugItemLookups;
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus, rows[3 + key]);
    perKey.add(policy.debugItemLookups - before);
  }
  return perKey;
}

void main() {
  testWidgets('a form beside the list adds no item lookup to an arrow key', (
    tester,
  ) async {
    final alone = await _lookupsPerKey(tester, 0);
    await tester.pumpWidget(const SizedBox());
    final withForm = await _lookupsPerKey(tester, 400);
    debugPrint('item lookups per Down key: alone $alone, with form $withForm');
    expect(withForm, alone);
    // At most a few per row mounted (15 fit the 600-px view, with the
    // cache extent's), never one per focusable of the scope.
    for (final count in alone) {
      expect(count, lessThan(100));
    }
  });
}
