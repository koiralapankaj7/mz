// Isolates per-frame cost DURING a drag — no scrolling, no
// auto-scroll. We pick up an item, hold the pointer roughly still
// (one tiny move per frame to keep the drag alive), and measure
// pump time per frame. This is the cost users feel when they're
// hovering between cells with the gap algorithm + displacement
// animation active.

@Tags(['perf'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';

import '../support/test_pinned_section_list_view.dart';
import '../support/test_rows.dart';

const double _viewportHeight = 600;
const double _viewportWidth = 400;
const int _cellCount = 50;
const double _cellHeight = 48;

class _MinimalCell extends StatelessWidget {
  const _MinimalCell({required this.label, super.key});
  final String label;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: _cellHeight,
      child: Text(label, textDirection: TextDirection.ltr),
    );
  }
}

Future<int> _measureMzDrag(WidgetTester tester) async {
  final items = <TestRow>[
    for (var i = 0; i < _cellCount; i++)
      TestRow.item(
        id: 'i$i',
        extent: _cellHeight,
        builder: (_) => _MinimalCell(label: '$i'),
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
            addRepaintBoundaries: false,
            addAutomaticKeepAlives: false,
            reorder: MzReorderConfig(onReorder: (_) {}),
          ),
        ),
      ),
    ),
  );
  await tester.pump();

  // Pickup i0 via long-press.
  final source = tester.getCenter(find.byKey(const ValueKey('i0')));
  final gesture = await tester.startGesture(source);
  await tester.pump(const Duration(milliseconds: 600)); // long-press

  // Drag to i5's center (one move, then hold).
  final target = tester.getCenter(find.byKey(const ValueKey('i5')));
  await gesture.moveTo(target);

  // Hold and pump 30 frames @ 16 ms — this exercises per-frame
  // cost during a drag with active displacement animation.
  final sw = Stopwatch();
  for (var i = 0; i < 30; i++) {
    sw.start();
    await tester.pump(const Duration(milliseconds: 16));
    sw.stop();
  }

  await gesture.up();
  await tester.pumpAndSettle();
  return sw.elapsedMicroseconds;
}

Future<int> _measureFlutterDrag(WidgetTester tester) async {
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
                _MinimalCell(key: ValueKey('i$i'), label: '$i'),
            onReorderItem: (_, __) {},
          ),
        ),
      ),
    ),
  );
  await tester.pump();

  final source = tester.getCenter(find.byKey(const ValueKey('i0')));
  final gesture = await tester.startGesture(source);
  await tester.pump(const Duration(milliseconds: 600));

  final target = tester.getCenter(find.byKey(const ValueKey('i5')));
  await gesture.moveTo(target);

  final sw = Stopwatch();
  for (var i = 0; i < 30; i++) {
    sw.start();
    await tester.pump(const Duration(milliseconds: 16));
    sw.stop();
  }

  await gesture.up();
  await tester.pumpAndSettle();
  return sw.elapsedMicroseconds;
}

void main() {
  testWidgets('mz: per-frame cost during a held drag (light flags)', (
    tester,
  ) async {
    final us = await _measureMzDrag(tester);
    debugPrint(
      '\n[mz drag-hold, light flags, $_cellCount cells, minimal cell]\n'
      '  30 frames @ 16 ms each: ${(us / 1000).toStringAsFixed(1)} ms\n'
      '  per-frame avg: ${(us / 30000).toStringAsFixed(2)} ms',
    );
  });

  testWidgets(
    'flutter: per-frame cost during a held drag (ReorderableListView)',
    (tester) async {
      final us = await _measureFlutterDrag(tester);
      debugPrint(
        '\n[flutter drag-hold, $_cellCount cells, minimal cell]\n'
        '  30 frames @ 16 ms each: ${(us / 1000).toStringAsFixed(1)} ms\n'
        '  per-frame avg: ${(us / 30000).toStringAsFixed(2)} ms',
      );
    },
  );
}
