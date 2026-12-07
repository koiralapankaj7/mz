// Shared test fixtures used across the per-source-file test suites.
// Each fixture is intentionally minimal — just enough widget complexity
// to exercise the renderer without dragging in real-app cell weight.

// ignore_for_file: public_member_api_docs

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';

import 'test_pinned_section_list_view.dart';
import 'test_rows.dart';

const double viewportHeight = 600;
const double viewportWidth = 400;

// ============================================================================
// Test row widgets
// ============================================================================

class TestHeader extends StatelessWidget {
  const TestHeader({
    required this.label,
    this.height = 40,
    this.depth = 0,
    super.key,
  });

  final String label;
  final double height;
  final int depth;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      color: depth == 0 ? Colors.indigo : Colors.indigo.shade300,
      alignment: Alignment.centerLeft,
      padding: EdgeInsets.symmetric(horizontal: 8.0 + depth * 8),
      child: Text(label),
    );
  }
}

class TestFixedItem extends StatelessWidget {
  const TestFixedItem({required this.label, this.height = 40, super.key});
  final String label;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      color: Colors.white,
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Text(label),
    );
  }
}

/// Item with a drag handle on the leading edge — mirrors the demo's
/// `_PersonRow`. Used by reorder tests that exercise the
/// [MzDragHandle] / immediate-drag pickup path (instead of long-press).
class TestHandleItem extends StatelessWidget {
  const TestHandleItem({required this.label, this.height = 40, super.key});
  final String label;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      color: Colors.white,
      alignment: Alignment.centerLeft,
      child: Row(
        children: [
          MzDragHandle(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Container(
                key: ValueKey('handle:$label'),
                width: 16,
                height: 16,
                color: Colors.grey,
              ),
            ),
          ),
          Expanded(child: Text(label)),
        ],
      ),
    );
  }
}

class TestVariableItem extends StatelessWidget {
  /// Renders a row whose intrinsic height depends on `lines`. Used in
  /// the variable-height tests so the sliver's measure/reconcile path
  /// is exercised with a real height delta vs the estimate.
  const TestVariableItem({required this.label, required this.lines, super.key});
  final String label;
  final int lines;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Colors.white,
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Text(
        List<String>.filled(lines, label).join('\n'),
        maxLines: lines,
      ),
    );
  }
}

// ============================================================================
// Helpers
// ============================================================================

Future<double> pumpListView(
  WidgetTester tester, {
  required List<TestRow> items,
  ScrollController? controller,
  double itemExtent = 48,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: viewportWidth,
            height: viewportHeight,
            child: MzPinnedSectionListView(
              items: items,
              controller: controller,
              itemExtent: itemExtent,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  return tester.getTopLeft(find.byType(MzPinnedSectionListView)).dy;
}

double viewportYOf(WidgetTester tester, Finder finder, double listTopY) {
  return tester.getTopLeft(finder).dy - listTopY;
}

/// [MzPinnedSectionListView] keys each row with its item id,
/// so finding by the item id gives the *outer* render-box position
/// for an exact viewport-y check.
Finder itemById(String id) => find.byKey(ValueKey(id));

List<TestRow> flatItems({
  int sections = 1,
  int itemsPerSection = 5,
  double headerHeight = 40,
  double itemHeight = 40,
}) {
  final items = <TestRow>[];
  for (var s = 0; s < sections; s++) {
    final sectionLabel = 'S$s';
    items.add(
      TestRow.header(
        id: 'h$s',
        builder: (_) => TestHeader(label: sectionLabel, height: headerHeight),
      ),
    );
    for (var i = 0; i < itemsPerSection; i++) {
      final itemLabel = '$s.$i';
      items.add(
        TestRow.item(
          id: 'i$itemLabel',
          extent: itemHeight,
          builder: (_) => TestFixedItem(label: itemLabel, height: itemHeight),
        ),
      );
    }
  }
  return items;
}

/// Cell whose `State.initState` calls [onInit] — used by regression
/// tests that need to detect item State remount churn.
class CountInitsCell extends StatefulWidget {
  const CountInitsCell({required this.onInit, super.key});
  final VoidCallback onInit;
  @override
  State<CountInitsCell> createState() => _CountInitsCellState();
}

class _CountInitsCellState extends State<CountInitsCell> {
  @override
  void initState() {
    super.initState();
    widget.onInit();
  }

  @override
  Widget build(BuildContext context) =>
      const SizedBox(height: 40, width: double.infinity);
}

/// Data over [items] whose rows carry their item id as their key (tests
/// find a row's outer box by it).
MzSliverChildDelegate keyedItems(List<TestRow> items) => testRowsAt(
  itemCount: items.length,
  itemAt: (i) => items[i],
  dataVersion: items,
  itemBuilder: (context, i) =>
      KeyedSubtree(key: ValueKey(items[i].id), child: items[i].build(context)),
);
