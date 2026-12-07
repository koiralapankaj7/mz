// Isolates the wrapper / framework cost imposed by `MzSliver`
// vs Flutter's `SliverReorderableList`, with a CONSTANT minimal cell
// (just `SizedBox` of fixed height, no internal state, no inherited
// dependencies). Anything beyond ~1 element-per-cell + the
// scrollable's own framework cost is package-imposed overhead.
//
// What this measures:
//   1. Element / widget count with the minimal cell at rest.
//   2. Element / widget count during an active drag.
//   3. Element / widget delta = per-cell wrapper overhead.

@Tags(['perf'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';

import '../support/test_pinned_section_list_view.dart';
import '../support/test_rows.dart';

const double _viewportHeight = 600;
const double _viewportWidth = 400;
const int _cellCount = 100;
const double _cellHeight = 48;

class _MinimalCell extends StatelessWidget {
  const _MinimalCell({required this.label, super.key});
  final String label;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: _cellHeight,
      child: ColoredBox(
        color: const Color(0xFFFFFFFF),
        child: Text(label, textDirection: TextDirection.ltr),
      ),
    );
  }
}

void main() {
  testWidgets('mz: widget count with minimal cells (no reorder)', (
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
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    debugPrint(
      '\n[mz minimal, no reorder, all-light flags]\n'
      '  widgets: ${tester.allWidgets.length}\n'
      '  elements: ${tester.allElements.length}\n'
      '  cells in viewport: ~${(_viewportHeight / _cellHeight).floor()}',
    );
  });

  testWidgets('mz: widget count with minimal cells + reorder', (tester) async {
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

    debugPrint(
      '\n[mz minimal, +reorder, all-light flags]\n'
      '  widgets: ${tester.allWidgets.length}\n'
      '  elements: ${tester.allElements.length}',
    );
  });

  testWidgets('mz: widget count with minimal cells + reorder + DEFAULT flags', (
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

    debugPrint(
      '\n[mz minimal, +reorder, DEFAULT flags (RB+KA=true)]\n'
      '  widgets: ${tester.allWidgets.length}\n'
      '  elements: ${tester.allElements.length}',
    );
  });

  testWidgets(
    'flutter: widget count with minimal cells (ReorderableListView)',
    (tester) async {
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

      debugPrint(
        '\n[flutter ReorderableListView, minimal cells]\n'
        '  widgets: ${tester.allWidgets.length}\n'
        '  elements: ${tester.allElements.length}',
      );
    },
  );

  testWidgets('flutter: widget count plain SliverList (no reorder)', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          body: SizedBox(
            width: _viewportWidth,
            height: _viewportHeight,
            child: ListView.builder(
              itemCount: _cellCount,
              itemBuilder: (context, i) =>
                  _MinimalCell(key: ValueKey('i$i'), label: '$i'),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    debugPrint(
      '\n[flutter ListView (no reorder), minimal cells]\n'
      '  widgets: ${tester.allWidgets.length}\n'
      '  elements: ${tester.allElements.length}',
    );
  });
}
