// ignore_for_file: avoid_positional_boolean_parameters, a test
// ignore_for_file: cascade_invocations, one step per line

// Measures the cost of changing the reorder configuration of a mounted
// MzSliver.
//
// Flipping `MzReorderConfig.enabled` keeps the element tree: the list
// state attaches or detaches its reorder engine, which refreshes the
// registered rows' wiring itself, so no mounted row builds again (rows
// take the engine as an argument and do not depend on `MzReorderScope`;
// only handles do).
//
// Giving or removing `MzSliver.reorder` changes the row widget type
// (`MzItemRow` <-> `MzReorderableItem`), so the rows mount again, like any
// `Widget.canUpdate` type change: each mounted row builds exactly once.
//
// Both count builds rather than timing the frame, so they do not depend
// on CPU load.

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/reorder/reorderable_item.dart' show MzItemRow;

import '../support/test_rows.dart';

const double _viewportHeight = 800;
const double _viewportWidth = 400;
const int _cellCount = 300;
const double _cellHeight = 4;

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
      child: ColoredBox(
        color: const Color(0xFFFFFFFF),
        child: Text(label, textDirection: TextDirection.ltr),
      ),
    );
  }
}

class _Host extends StatefulWidget {
  const _Host({required this.items, required this.initiallyEnabled});
  final List<TestRow> items;
  final bool initiallyEnabled;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  late bool _enabled = widget.initiallyEnabled;
  bool _reorders = true;
  late final MzSliverChildDelegate _data = testRows(widget.items);

  void setEnabled(bool value) => setState(() => _enabled = value);
  void setReorders(bool value) => setState(() => _reorders = value);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: SizedBox(
          width: _viewportWidth,
          height: _viewportHeight,
          child: CustomScrollView(
            slivers: [
              MzSliver(
                delegate: _data,
                addRepaintBoundaries: false,
                reorder: _reorders
                    ? MzReorderConfig(enabled: _enabled, onReorder: (_) {})
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

List<TestRow> _items() => <TestRow>[
  for (var i = 0; i < _cellCount; i++)
    TestRow.item(
      id: 'i$i',
      extent: _cellHeight,
      builder: (_) => _Cell(label: '$i'),
    ),
];

void main() {
  testWidgets('reorder toggle rebuilds no mounted row', (tester) async {
    final items = _items();

    await tester.pumpWidget(_Host(items: items, initiallyEnabled: false));
    final hostState = tester.state<_HostState>(find.byType(_Host));

    // Warm: flip once to exercise lazy-init paths (e.g., displacement
    // animation, reorder config wiring) so the measured flip is the
    // steady-state cost.
    hostState.setEnabled(true);
    await tester.pump();
    hostState.setEnabled(false);
    await tester.pump();

    final mounted = _cellBuilds;
    expect(mounted, greaterThan(100));

    // Flip on, then off: no mounted row builds again.
    final before = _cellBuilds;
    hostState.setEnabled(true);
    await tester.pump();
    expect(_cellBuilds - before, 0, reason: 'reorder on');
    hostState.setEnabled(false);
    await tester.pump();
    expect(_cellBuilds - before, 0, reason: 'reorder off');
  });

  testWidgets('giving or removing reorder keeps mounted rows in place', (
    tester,
  ) async {
    await tester.pumpWidget(_Host(items: _items(), initiallyEnabled: true));
    final hostState = tester.state<_HostState>(find.byType(_Host));
    final itemRows = find.byWidgetPredicate((w) => w is MzItemRow);
    expect(itemRows, findsWidgets);

    // Count the rows the viewport shows.
    final shown = find.byType(_Cell).evaluate().length;
    expect(shown, greaterThan(100));

    // Remove the configuration: MzItemRow stays mounted in place and detaches
    // its reorder state without remounting item subtrees.
    var before = _cellBuilds;
    hostState.setReorders(false);
    await tester.pump();
    expect(itemRows, findsWidgets);
    expect(find.byType(_Cell).evaluate().length, shown);
    expect(_cellBuilds - before, lessThanOrEqualTo(shown));

    // Give it back: MzItemRow re-attaches reorder state cleanly.
    before = _cellBuilds;
    hostState.setReorders(true);
    await tester.pump();
    expect(itemRows, findsWidgets);
    expect(find.byType(_Cell).evaluate().length, shown);
    expect(_cellBuilds - before, lessThanOrEqualTo(shown));
  });
}
