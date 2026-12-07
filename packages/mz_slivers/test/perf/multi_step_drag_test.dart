// Tests rapid multi-step drag — what the user actually does. Many
// gap changes, animation interrupts. This is the scenario the user
// reported as "displacement looks paused during fast drag".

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

Future<int> _multiStepDrag(
  WidgetTester tester, {
  required Offset start,
  required Offset end,
  int steps = 20,
}) async {
  final sw = Stopwatch();
  final gesture = await tester.startGesture(start);
  sw.start();
  await tester.pump(const Duration(milliseconds: 600)); // long-press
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
  testWidgets('mz: 20-step fast drag (light flags, minimal cell)', (
    tester,
  ) async {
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

    final start = tester.getCenter(find.byKey(const ValueKey('i0')));
    // Drag down across 9 cells.
    final end = Offset(start.dx, start.dy + 9 * _cellHeight);
    final us = await _multiStepDrag(tester, start: start, end: end);
    debugPrint(
      '\n[mz fast drag, light flags, minimal cell]\n'
      '  total: ${(us / 1000).toStringAsFixed(1)} ms',
    );
  });

  testWidgets('mz: 20-step fast drag (DEFAULT flags, minimal cell)', (
    tester,
  ) async {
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
              reorder: MzReorderConfig(onReorder: (_) {}),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final start = tester.getCenter(find.byKey(const ValueKey('i0')));
    final end = Offset(start.dx, start.dy + 9 * _cellHeight);
    final us = await _multiStepDrag(tester, start: start, end: end);
    debugPrint(
      '\n[mz fast drag, DEFAULT flags, minimal cell]\n'
      '  total: ${(us / 1000).toStringAsFixed(1)} ms',
    );
  });

  testWidgets('flutter: 20-step fast drag (ReorderableListView, minimal)', (
    tester,
  ) async {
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

    final start = tester.getCenter(find.byKey(const ValueKey('i0')));
    final end = Offset(start.dx, start.dy + 9 * _cellHeight);
    final us = await _multiStepDrag(tester, start: start, end: end);
    debugPrint(
      '\n[flutter fast drag, minimal cell]\n'
      '  total: ${(us / 1000).toStringAsFixed(1)} ms',
    );
  });
}
