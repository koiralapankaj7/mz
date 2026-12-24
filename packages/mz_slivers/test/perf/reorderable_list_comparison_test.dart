// The time five reorders take in an MzSliver and in Flutter's
// ReorderableListView, with the SAME cell shape.

@Tags(['perf'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';

import '../support/test_pinned_section_list_view.dart';
import '../support/test_rows.dart';

const double _viewportHeight = 600;
const double _viewportWidth = 540;
const int _cellCount = 50;
const double _cellHeight = 56;

class _HeavyCell extends StatefulWidget {
  const _HeavyCell({required this.index, super.key});
  final int index;

  @override
  State<_HeavyCell> createState() => _HeavyCellState();
}

class _HeavyCellState extends State<_HeavyCell> {
  bool _checked = false;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: _cellHeight,
      padding: const EdgeInsets.symmetric(horizontal: 4),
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
          Expanded(
            child: Text(
              'Member #${widget.index}',
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13),
            ),
          ),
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
  testWidgets('mz: 5 reorders steady-state', (tester) async {
    final items = <TestRow>[
      for (var i = 0; i < _cellCount; i++)
        TestRow.item(
          id: 'i$i',
          extent: _cellHeight,
          builder: (_) => _HeavyCell(key: ValueKey('mz-cell-$i'), index: i),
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

    final times = <int>[];
    for (var i = 0; i < 5; i++) {
      final start = tester.getCenter(find.byKey(const ValueKey('mz-cell-0')));
      final end = Offset(start.dx, start.dy + 4 * _cellHeight);
      times.add(await _multiStepDrag(tester, start: start, end: end));
    }
    debugPrint(
      '\n[MzSliver: 5 reorders, heavy cells]\n'
      '  per-reorder: ${times.map(_fmtMicrosMs).join(", ")}\n'
      '  steady (5th): ${(times.last / 1000).toStringAsFixed(1)} ms',
    );
  });

  testWidgets('flutter ReorderableListView: 5 reorders steady-state', (
    tester,
  ) async {
    final items = List<int>.generate(_cellCount, (i) => i);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          body: SizedBox(
            width: _viewportWidth,
            height: _viewportHeight,
            child: StatefulBuilder(
              builder: (context, setState) => ReorderableListView.builder(
                itemCount: items.length,
                itemBuilder: (context, i) => _HeavyCell(
                  key: ValueKey('flutter-cell-${items[i]}'),
                  index: items[i],
                ),
                onReorderItem: (from, to) {
                  setState(() {
                    final item = items.removeAt(from);
                    items.insert(to, item);
                  });
                },
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final times = <int>[];
    for (var i = 0; i < 5; i++) {
      final start = tester.getCenter(
        find.byKey(ValueKey('flutter-cell-${items.first}')),
      );
      final end = Offset(start.dx, start.dy + 4 * _cellHeight);
      times.add(await _multiStepDrag(tester, start: start, end: end));
    }
    debugPrint(
      '\n[Flutter RLV: 5 reorders, heavy cells]\n'
      '  per-reorder: ${times.map(_fmtMicrosMs).join(", ")}\n'
      '  steady (5th): ${(times.last / 1000).toStringAsFixed(1)} ms',
    );
  });
}

String _fmtMicrosMs(int micros) => (micros / 1000).toStringAsFixed(1);
