// Same `_HeavyCell` shape as `heavy_cell_drag_test.dart`, but with
// 3 `EditableCell` widgets added per row — matching what the demo's
// `_PersonRow._fullRow` actually does. This is the cell shape the
// user's demo benchmark tests Mz against (while it tests Flutter
// against a simpler row, which is what made the demo benchmark
// look bad for Mz).
//
// Both Mz and Flutter use the SAME cell shape here.

@Tags(['perf'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';

import '../support/editable_cell.dart';
import '../support/test_pinned_section_list_view.dart';
import '../support/test_rows.dart';

const double _viewportHeight = 600;
const double _viewportWidth = 540;
const int _cellCount = 250;
const double _cellHeight = 56;

String _fmtMs(int micros) => '${(micros / 1000).toStringAsFixed(1)} ms';

class _ProductionCell extends StatefulWidget {
  const _ProductionCell({required this.index, super.key});
  final int index;

  @override
  State<_ProductionCell> createState() => _ProductionCellState();
}

class _ProductionCellState extends State<_ProductionCell> {
  bool _checked = false;
  final _f1 = TextEditingController();
  final _f2 = TextEditingController();
  final _f3 = TextEditingController();

  @override
  void dispose() {
    _f1.dispose();
    _f2.dispose();
    _f3.dispose();
    super.dispose();
  }

  Widget _cell(TextEditingController c, String hint) => SizedBox(
    width: 64,
    child: EditableCell(controller: c, hint: hint),
  );

  @override
  Widget build(BuildContext context) {
    return Container(
      height: _cellHeight,
      padding: const EdgeInsets.only(left: 4, right: 4),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border(
          bottom: BorderSide(color: Colors.grey.shade200, width: 0.5),
        ),
      ),
      child: Row(
        children: [
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 6),
            child: Icon(
              Icons.drag_indicator,
              size: 18,
              color: Color(0xFF9E9E9E),
            ),
          ),
          Checkbox(
            value: _checked,
            onChanged: (v) => setState(() => _checked = v ?? false),
            visualDensity: VisualDensity.compact,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              'Member #${widget.index}',
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13),
            ),
          ),
          _cell(_f1, 'F1'),
          const SizedBox(width: 4),
          _cell(_f2, 'F2'),
          const SizedBox(width: 4),
          _cell(_f3, 'F3'),
          IconButton(
            icon: const Icon(Icons.edit_outlined, size: 18),
            visualDensity: VisualDensity.compact,
            onPressed: () {},
          ),
          IconButton(
            icon: const Icon(Icons.delete_outline, size: 18),
            visualDensity: VisualDensity.compact,
            onPressed: () {},
          ),
        ],
      ),
    );
  }
}

Future<int> _multiStepDrag(
  WidgetTester tester, {
  required Offset start,
  required Offset end,
  int steps = 8,
}) async {
  final sw = Stopwatch();
  final gesture = await tester.startGesture(start);
  sw.start();
  await tester.pump(const Duration(milliseconds: 600));
  sw.stop();
  for (var i = 1; i <= steps; i++) {
    final t = i / steps;
    final pos = Offset.lerp(start, end, t)!;
    await gesture.moveTo(pos);
    sw.start();
    await tester.pump(const Duration(milliseconds: 16));
    sw.stop();
  }
  await gesture.up();
  sw.start();
  for (var i = 0; i < 30; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
  sw.stop();
  return sw.elapsedMicroseconds;
}

void main() {
  testWidgets('mz: production-cell drag (matches demo cell complexity)', (
    tester,
  ) async {
    final items = <TestRow>[
      for (var i = 0; i < _cellCount; i++)
        TestRow.item(
          id: 'i$i',
          extent: _cellHeight,
          builder: (_) => _ProductionCell(key: ValueKey('mz-i$i'), index: i),
        ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          body: SizedBox(
            width: _viewportWidth,
            height: _viewportHeight,
            child: MzPinnedSectionListView(
              items: items,
              reorder: MzReorderConfig(onReorder: (_) {}),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final w0 = tester.allWidgets.length;

    // 5 reorders for warmup pattern (matches demo benchmark).
    final times = <int>[];
    for (var i = 0; i < 5; i++) {
      final start = tester.getCenter(find.byKey(const ValueKey('mz-i0')));
      final end = Offset(start.dx, start.dy + 3 * _cellHeight);
      times.add(await _multiStepDrag(tester, start: start, end: end));
    }
    debugPrint(
      '\n[mz production-cell, 5 reorders, $_cellCount cells]\n'
      '  per-reorder: ${times.map(_fmtMs).join(", ")}\n'
      '  steady-state (5th): ${(times.last / 1000).toStringAsFixed(1)} ms\n'
      '  initial widgets: $w0',
    );
  });

  testWidgets('flutter: production-cell drag (same cell)', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          body: SizedBox(
            width: _viewportWidth,
            height: _viewportHeight,
            child: ReorderableListView.builder(
              itemCount: _cellCount,
              itemBuilder: (context, i) =>
                  _ProductionCell(key: ValueKey('flutter-i$i'), index: i),
              onReorderItem: (_, __) {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final w0 = tester.allWidgets.length;

    final times = <int>[];
    for (var i = 0; i < 5; i++) {
      final start = tester.getCenter(find.byKey(const ValueKey('flutter-i0')));
      final end = Offset(start.dx, start.dy + 3 * _cellHeight);
      times.add(await _multiStepDrag(tester, start: start, end: end));
    }
    debugPrint(
      '\n[flutter production-cell, 5 reorders, $_cellCount cells]\n'
      '  per-reorder: ${times.map(_fmtMs).join(", ")}\n'
      '  steady-state (5th): ${(times.last / 1000).toStringAsFixed(1)} ms\n'
      '  initial widgets: $w0',
    );
  });
}
