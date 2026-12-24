// ignore_for_file: avoid_print, the numbers are the result

// Measures the cost of rebuilding a mounted MzSliver with a fresh
// MzReorderConfig (new closures, as apps and mz_table build one every
// build) over the same data.
//
// The items read the drag callbacks when a pointer goes down, so new
// closures need no rebuild. With semantics on, each mounted item checks
// whether its move actions changed; with it off (no screen reader), the
// items are not asked at all. Neither the row content (the item's child)
// nor the reorder wrappers may rebuild: the test asserts no row and no
// wrapper builds, and prints the frame time.

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/reorder/reorderable_item.dart';

import '../support/test_rows.dart';

const double _viewportHeight = 800;
const double _viewportWidth = 400;
const int _cellCount = 300;
const double _cellHeight = 4;
const int _frames = 40;

/// Row builds since the test started.
int _cellBuilds = 0;

class _Cell extends StatelessWidget {
  const _Cell({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    _cellBuilds++;
    return SizedBox(
      height: _cellHeight,
      child: Text(label, textDirection: TextDirection.ltr),
    );
  }
}

class _Host extends StatefulWidget {
  const _Host({required this.data});
  final MzSliverChildDelegate data;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  int _generation = 0;

  void bump() => setState(() => _generation++);

  @override
  Widget build(BuildContext context) {
    final generation = _generation;
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: SizedBox(
          width: _viewportWidth,
          height: _viewportHeight,
          child: CustomScrollView(
            slivers: [
              MzSliver(
                delegate: widget.data,
                addRepaintBoundaries: false,
                reorder: MzReorderConfig(
                  // Fresh closures every build.
                  canDrag: (index) => index >= 0 || generation < 0,
                  canDropTo: (drop) => drop.toIndex >= 0 || generation < 0,
                  onReorder: (_) {},
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> _measure(WidgetTester tester, String label) async {
  final data = testRows([
    for (var i = 0; i < _cellCount; i++)
      TestRow.item(
        id: 'i$i',
        extent: _cellHeight,
        builder: (_) => _Cell(label: '$i'),
      ),
  ]);
  await tester.pumpWidget(_Host(data: data));
  final host = tester.state<_HostState>(find.byType(_Host));
  // Warm up.
  for (var i = 0; i < 5; i++) {
    host.bump();
    await tester.pump();
  }

  final before = _cellBuilds;
  var wrapperBuilds = 0;
  debugOnRebuildDirtyWidget = (element, _) {
    if (element.widget is MzReorderableItem) wrapperBuilds++;
  };
  final watch = Stopwatch()..start();
  try {
    for (var i = 0; i < _frames; i++) {
      host.bump();
      await tester.pump();
    }
  } finally {
    watch.stop();
    debugOnRebuildDirtyWidget = null;
  }
  expect(_cellBuilds - before, 0, reason: 'row builds');
  expect(wrapperBuilds, 0, reason: 'reorder wrapper builds');
  final ms = watch.elapsedMicroseconds / 1000;
  print('[mz fresh reorder config, $label, $_cellCount cells, ~200 mounted]');
  print('  $_frames frames: ${ms.toStringAsFixed(1)} ms');
  print('  per-frame avg: ${(ms / _frames).toStringAsFixed(2)} ms');
}

void main() {
  testWidgets('a fresh reorder config rebuilds no mounted row or wrapper', (
    tester,
  ) async {
    await _measure(tester, 'semantics on');
  });

  testWidgets(
    'a fresh reorder config rebuilds no mounted row or wrapper without '
    'a screen reader',
    (tester) async {
      await _measure(tester, 'semantics off');
    },
    semanticsEnabled: false,
  );
}
