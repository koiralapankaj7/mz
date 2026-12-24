import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';

import '../support/fake_mount_clock.dart';
import '../support/test_rows.dart';

// ---- grid arrow traversal ----

/// Takes 2 ms of fake mount time to build.
class _Slow extends StatelessWidget {
  const _Slow(this.child);
  final Widget child;
  @override
  Widget build(BuildContext context) {
    FakeMountClock.spend(2000);
    return child;
  }
}

// ---- header walk ----

// Tab and the arrow keys walk a list of pinned section chains line by
// line: a header, then its sub-header and the sub-section's rows, then the
// section's own rows, then the next header, the same either way; each row
// they reach shows under the pinned headers above it, not behind them.

const _sections = 6;

/// The rows in reading order: `h<g>` heads section g, `s<g>` its
/// sub-section, whose rows are `s<g>r<i>`; `g<g>r<i>` are the section's
/// own rows after it.
List<String> _order() => [
  for (var g = 0; g < _sections; g++) ...[
    'h$g',
    's$g',
    for (var i = 0; i < 2; i++) 's${g}r$i',
    for (var i = 0; i < 3; i++) 'g${g}r$i',
  ],
];

Widget _row(Map<String, FocusNode> nodes, String id, double height) => Focus(
  focusNode: nodes[id],
  child: SizedBox(height: height, child: Text(id)),
);

Widget _app(
  Map<String, FocusNode> nodes,
  ScrollController controller, {
  bool form = false,
}) => MaterialApp(
  home: Scaffold(
    body: Column(
      children: [
        // Focusables around the list, in its focus scope.
        if (form)
          Row(
            children: [
              for (var i = 0; i < 4; i++)
                Focus(
                  child: SizedBox(width: 40, height: 10, child: Text('f$i')),
                ),
            ],
          ),
        Expanded(
          child: CustomScrollView(
            controller: controller,
            slivers: [
              MzSliver.list(
                focus: const MzSliverFocus(arrowKeyTraversal: true),
                children: [
                  for (var g = 0; g < _sections; g++)
                    MzSliverGroup(
                      header: MzSliverHeader(child: _row(nodes, 'h$g', 40)),
                      children: [
                        MzSliverGroup(
                          header: MzSliverHeader(child: _row(nodes, 's$g', 30)),
                          children: [
                            for (var i = 0; i < 2; i++)
                              _row(nodes, 's${g}r$i', 60),
                          ],
                        ),
                        for (var i = 0; i < 3; i++) _row(nodes, 'g${g}r$i', 60),
                      ],
                    ),
                ],
              ),
            ],
          ),
        ),
        if (form)
          const Focus(child: SizedBox(height: 10, child: Text('after'))),
      ],
    ),
  ),
);

/// The id of the focused row, after checking that the pointer at its
/// center reaches it: no pinned header covers it.
String _focusedShown(WidgetTester tester, Map<String, FocusNode> nodes) {
  final focused = FocusManager.instance.primaryFocus!;
  final id = nodes.entries.firstWhere((e) => identical(e.value, focused)).key;
  final box = focused.context!.findRenderObject()! as RenderBox;
  final center = box.localToGlobal(box.size.center(Offset.zero));
  final result = HitTestResult();
  WidgetsBinding.instance.hitTestInView(result, center, tester.view.viewId);
  expect(
    result.path.any((entry) => identical(entry.target, box)),
    isTrue,
    reason: '$id is covered at its center',
  );
  return id;
}

Future<List<String>> _walk(
  WidgetTester tester,
  Map<String, FocusNode> nodes,
  ScrollController controller,
  List<LogicalKeyboardKey> keys,
  String from,
) async {
  nodes[from]!.requestFocus();
  await tester.pumpAndSettle();
  final seen = <String>[_focusedShown(tester, nodes)];
  final trace = <String>['${seen.last}@${controller.offset}'];
  for (var step = 0; step < _order().length - 1; step++) {
    for (final key in keys) {
      await tester.sendKeyDownEvent(key);
    }
    for (final key in keys.reversed) {
      await tester.sendKeyUpEvent(key);
    }
    await tester.pumpAndSettle();
    seen.add(_focusedShown(tester, nodes));
    trace.add('${seen.last}@${controller.offset}');
  }
  debugPrint('walk ${keys.map((k) => k.keyLabel).join('+')}: $trace');
  return seen;
}

// ---- directional history ----

// Each list's traversal policy keeps its own memory of its arrow-key
// moves: an arrow key the other way goes back to the node the last move
// left, and moves in another list neither use nor clear that memory.

/// One row: on the left a tall node over a short one, on the right one
/// node as tall as both. From the right node, Left by geometry reaches
/// the tall left node; back from a Right move that started on the short
/// one, the policy's memory returns there.
class _Row extends StatelessWidget {
  const _Row(this.nodes);
  final _Nodes nodes;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 60,
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 100,
          child: Column(
            children: [
              Focus(
                focusNode: nodes.tall,
                child: const SizedBox(width: 100, height: 40),
              ),
              Focus(
                focusNode: nodes.short,
                child: const SizedBox(width: 100, height: 20),
              ),
            ],
          ),
        ),
        Focus(
          focusNode: nodes.right,
          child: const SizedBox(width: 100, height: 60),
        ),
      ],
    ),
  );
}

class _Nodes {
  _Nodes(String list)
    : tall = FocusNode(debugLabel: '$list tall'),
      short = FocusNode(debugLabel: '$list short'),
      right = FocusNode(debugLabel: '$list right'),
      below = FocusNode(debugLabel: '$list below');
  final FocusNode tall;
  final FocusNode short;
  final FocusNode right;
  final FocusNode below;

  void dispose() {
    tall.dispose();
    short.dispose();
    right.dispose();
    below.dispose();
  }
}

Widget _list(_Nodes nodes) => CustomScrollView(
  slivers: [
    MzSliver(
      focus: const MzSliverFocus(arrowKeyTraversal: true),
      delegate: testIndexed(
        itemCount: 2,
        idAt: (i) => 'row$i',
        itemBuilder: (_, i) => i == 0
            ? _Row(nodes)
            : Focus(focusNode: nodes.below, child: const SizedBox(height: 60)),
      ),
    ),
  ],
);

// ---- traversal order ----

// MzSliver.itemFocusOrder: each item carries its index as a
// NumericFocusOrder, outside its built content.

// ---- tab entry ----

// MzSliver.tabEntry: the list is one Tab stop. Tab into it lands on
// the node the callback picks, Tab and Shift+Tab from any node in it
// leave it in one press; the arrows still reach every node.

String? _focused() => FocusManager.instance.primaryFocus?.debugLabel;

Future<void> _tab(WidgetTester tester, {bool back = false}) async {
  if (back) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyEvent(LogicalKeyboardKey.tab);
  if (back) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await tester.pumpAndSettle();
}

void main() {
  group('grid arrow traversal', () {
    testWidgets('Up and Down stay in the grid column', (tester) async {
      final nodes = [for (var i = 0; i < 12; i++) FocusNode(debugLabel: 't$i')];
      for (final node in nodes) {
        addTearDown(node.dispose);
      }
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                MzSliver(
                  focus: const MzSliverFocus(arrowKeyTraversal: true),
                  delegate: testIndexed(
                    itemCount: nodes.length,
                    idAt: (i) => 't$i',
                    itemBuilder: (_, i) =>
                        Focus(focusNode: nodes[i], child: Text('t$i')),
                  ),
                  layout: const MzGridLayout(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 3,
                      mainAxisExtent: 50,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      nodes[1].requestFocus();
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus, nodes[4]);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus, nodes[7]);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus, nodes[4]);
    });

    for (final layout in <MzSliverLayout>[
      const MzListLayout(),
      const MzGridLayout(
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          mainAxisExtent: 120,
        ),
      ),
    ]) {
      testWidgets('the arrow keys move the caret of a text field in a row '
          '(${layout.runtimeType})', (tester) async {
        final text = TextEditingController(
          text: 'line one\nline two\nline three',
        );
        addTearDown(text.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: CustomScrollView(
                slivers: [
                  MzSliver(
                    focus: const MzSliverFocus(arrowKeyTraversal: true),
                    delegate: testIndexed(
                      itemCount: 4,
                      idAt: (i) => 'r$i',
                      itemBuilder: (_, i) => SizedBox(
                        height: 120,
                        child: i == 1
                            ? TextField(controller: text, maxLines: 4)
                            : Focus(child: Text('r$i')),
                      ),
                    ),
                    layout: layout,
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.tap(find.byType(TextField));
        await tester.pump();
        // In "line two", after "line".
        text.selection = const TextSelection.collapsed(offset: 13);
        await tester.pump();
        final field = FocusManager.instance.primaryFocus;

        // As in a TextField outside the list: the caret moves, the focus
        // stays.
        for (final (key, offset) in [
          (LogicalKeyboardKey.arrowLeft, 12),
          (LogicalKeyboardKey.arrowRight, 13),
          (LogicalKeyboardKey.arrowDown, 22),
          (LogicalKeyboardKey.arrowUp, 13),
          (LogicalKeyboardKey.arrowUp, 4),
        ]) {
          await tester.sendKeyEvent(key);
          await tester.pump();
          expect(text.selection.baseOffset, offset, reason: key.keyLabel);
          expect(
            FocusManager.instance.primaryFocus,
            field,
            reason: key.keyLabel,
          );
        }
      });
    }

    testWidgets('Up from a pinned header reaches the header before it, '
        'not built', (tester) async {
      // h0's section is empty (collapsed), and the list is deep in h1's:
      // the item before pinned h1 is h0, not the row under h1 above the
      // view.
      final nodes = <String, FocusNode>{};
      FocusNode node(String id) =>
          nodes.putIfAbsent(id, () => FocusNode(debugLabel: id));
      addTearDown(() {
        for (final node in nodes.values) {
          node.dispose();
        }
      });
      String idAt(int i) => i < 2 ? 'h$i' : 'r${i - 2}';
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox(
            height: 300,
            child: CustomScrollView(
              controller: controller,
              scrollCacheExtent: const ScrollCacheExtent.pixels(0),
              slivers: [
                MzSliver(
                  focus: const MzSliverFocus(arrowKeyTraversal: true),
                  delegate: testIndexed(
                    itemCount: 32,
                    idAt: idAt,
                    kindAt: (i) =>
                        i < 2 ? TestRowKind.header : TestRowKind.item,
                    sectionIdAt: (i) => i < 2 ? null : 'h1',
                    itemBuilder: (_, i) => Focus(
                      focusNode: node(idAt(i)),
                      child: ColoredBox(
                        color: const Color(0xFFEEEEEE),
                        child: SizedBox(height: 40, child: Text(idAt(i))),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      controller.jumpTo(600);
      await tester.pumpAndSettle();
      node('h1').requestFocus();
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus, node('h0'));
    });

    for (final horizontal in [false, true]) {
      testWidgets('an arrow key after the focus moved another way leaves from '
          'the focused row (${horizontal ? 'a horizontal list' : 'a grid'})', (
        tester,
      ) async {
        // Flutter's directional policy remembers the moves it made, and an
        // arrow key the other way goes back to the row the last move left:
        // a click (or any other focus change) since then must reset that,
        // or Left after Right, a click on t10 and Left goes back to t0.
        final nodes = [
          for (var i = 0; i < 24; i++) FocusNode(debugLabel: 't$i'),
        ];
        for (final node in nodes) {
          addTearDown(node.dispose);
        }
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: CustomScrollView(
                scrollDirection: horizontal ? Axis.horizontal : Axis.vertical,
                slivers: [
                  MzSliver(
                    focus: const MzSliverFocus(arrowKeyTraversal: true),
                    delegate: testIndexed(
                      itemCount: nodes.length,
                      idAt: (i) => 't$i',
                      itemBuilder: (_, i) => Focus(
                        focusNode: nodes[i],
                        child: SizedBox(width: 60, child: Text('t$i')),
                      ),
                    ),
                    layout: horizontal
                        ? const MzListLayout()
                        : const MzGridLayout(
                            gridDelegate:
                                SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: 4,
                                  mainAxisExtent: 50,
                                ),
                          ),
                  ),
                ],
              ),
            ),
          ),
        );

        nodes[0].requestFocus();
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pumpAndSettle();
        expect(FocusManager.instance.primaryFocus, nodes[1]);

        nodes[6].requestFocus();
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
        await tester.pumpAndSettle();
        expect(FocusManager.instance.primaryFocus, nodes[5]);

        // Moves the keys made still go back the way they came.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
        await tester.pumpAndSettle();
        expect(FocusManager.instance.primaryFocus, nodes[4]);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pumpAndSettle();
        expect(FocusManager.instance.primaryFocus, nodes[5]);
      });
    }

    testWidgets('the arrow keys reach rows that wait for mount pacing', (
      tester,
    ) async {
      // After a paced jump the rows around the revealed one fill in over a
      // few frames. An arrow key pressed meanwhile moves to the row it
      // would once they have: a row still waiting is mounted and focused by
      // the next frame's layout, and a key pressed before that frame moves
      // on from the row it goes to (rows build only in layout). Each row
      // costs 2 ms here, so a frame mounts about two.
      final nodes = [
        for (var i = 0; i < 200; i++) FocusNode(debugLabel: 't$i'),
      ];
      for (final node in nodes) {
        addTearDown(node.dispose);
      }
      final key = GlobalKey<MzSliverState>();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                MzSliver(
                  key: key,
                  focus: const MzSliverFocus(arrowKeyTraversal: true),
                  pacing: const MzMountPacing(
                    progressiveMounting: true,
                    progressiveJumps: true,
                  ),
                  delegate: testIndexed(
                    itemCount: nodes.length,
                    idAt: (i) => 't$i',
                    itemBuilder: (_, i) =>
                        _Slow(Focus(focusNode: nodes[i], child: Text('t$i'))),
                  ),
                  layout: const MzGridLayout(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 4,
                      mainAxisExtent: 50,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      unawaited(key.currentState!.revealIndex(199));
      await tester.pump();
      nodes[199].requestFocus();
      await tester.pump();
      expect(FocusManager.instance.primaryFocus, nodes[199]);
      expect(find.text('t191'), findsNothing);
      // Up twice, Left and Down, before the next frame: 195, 191, 190, then
      // 194, each from the row the key before went to.
      for (final key in [
        LogicalKeyboardKey.arrowUp,
        LogicalKeyboardKey.arrowUp,
        LogicalKeyboardKey.arrowLeft,
        LogicalKeyboardKey.arrowDown,
      ]) {
        await tester.sendKeyEvent(key);
        expect(FocusManager.instance.primaryFocus, nodes[199]);
      }
      expect(find.text('t194'), findsNothing);
      await tester.pump();
      expect(FocusManager.instance.primaryFocus, nodes[194]);
      expect(find.text('t191'), findsNothing);
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus, nodes[194]);
      expect(find.text('t194'), findsOneWidget);
    });

    testWidgets('Up and Down pass rows that take no focus up to rows not '
        'built yet', (tester) async {
      // Rows 1 to 20 take no focus (disabled ones), and row 21 is past the
      // built rows: Down from row 0 reaches it, and Up comes back.
      final nodes = [
        for (var i = 0; i < 100; i++) FocusNode(debugLabel: 't$i'),
      ];
      for (final node in nodes) {
        addTearDown(node.dispose);
      }
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              height: 400,
              child: CustomScrollView(
                scrollCacheExtent: const ScrollCacheExtent.pixels(0),
                slivers: [
                  MzSliver(
                    focus: const MzSliverFocus(arrowKeyTraversal: true),
                    delegate: testIndexed(
                      itemCount: nodes.length,
                      idAt: (i) => 't$i',
                      extentAt: (_) => 40,
                      itemBuilder: (_, i) => Focus(
                        focusNode: nodes[i],
                        canRequestFocus: i == 0 || i > 20,
                        skipTraversal: i > 0 && i <= 20,
                        child: SizedBox(height: 40, child: Text('t$i')),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      nodes[0].requestFocus();
      await tester.pump();
      expect(find.text('t21', skipOffstage: false), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus, nodes[21]);
      expect(find.text('t21'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus, nodes[0]);
      expect(find.text('t0'), findsOneWidget);
    });

    testWidgets('Down mounts rows that take no focus as far as one more '
        'viewport and its cache area past the row it reveals', (tester) async {
      // Rows 1 to 59 take no focus. No count stops the key: a layout mounts
      // for it the rows from the one it reveals up to one more viewport and
      // the cache area (here 10 + 10 rows of 40 px), as a page down brings
      // them into the area RenderSliverList builds. Row 60 is past them: the
      // key stops there, as a key in a ListView stops past the rows it
      // built.
      final nodes = [for (var i = 0; i < 80; i++) FocusNode(debugLabel: 't$i')];
      for (final node in nodes) {
        addTearDown(node.dispose);
      }
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              height: 400,
              child: CustomScrollView(
                scrollCacheExtent: const ScrollCacheExtent.pixels(0),
                slivers: [
                  MzSliver(
                    focus: const MzSliverFocus(arrowKeyTraversal: true),
                    delegate: testIndexed(
                      itemCount: nodes.length,
                      idAt: (i) => 't$i',
                      extentAt: (_) => 40,
                      itemBuilder: (_, i) => Focus(
                        focusNode: nodes[i],
                        canRequestFocus: i == 0 || i >= 60,
                        skipTraversal: i > 0 && i < 60,
                        child: SizedBox(height: 40, child: Text('t$i')),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      nodes[0].requestFocus();
      await tester.pump();
      final counters = debugMzSliverCounters = MzSliverCounters();
      addTearDown(() => debugMzSliverCounters = null);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      // Rows 10 to 29: two viewports from the start of the revealed row.
      expect(counters.rowsMounted, 20);
      expect(FocusManager.instance.primaryFocus, isNot(nodes[60]));
    });

    testWidgets('Down finds the next row of its column past any number of '
        'rows of another', (tester) async {
      // Masonry, two columns: a 400 px row 0 in the first; 800 half-pixel
      // rows that take no focus fill the second to 400 px; row 801 opens
      // the first column again, past the 300 px view (cache area 0), so it
      // is not built. The key reads the rows by their geometry.
      final first = FocusNode(debugLabel: 'r0');
      final next = FocusNode(debugLabel: 'r801');
      addTearDown(first.dispose);
      addTearDown(next.dispose);
      Widget list() => MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 200,
            height: 300,
            child: CustomScrollView(
              scrollCacheExtent: const ScrollCacheExtent.pixels(0),
              slivers: [
                MzSliver(
                  focus: const MzSliverFocus(arrowKeyTraversal: true),
                  layout: const MzMasonryLayout(
                    gridDelegate: MzMasonryGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                    ),
                  ),
                  delegate: testIndexed(
                    itemCount: 900,
                    idAt: (i) => 'r$i',
                    extentAt: (i) => switch (i) {
                      0 => 400,
                      < 801 => 0.5,
                      _ => 2000,
                    },
                    itemBuilder: (_, i) => switch (i) {
                      0 => Focus(focusNode: first, child: const Text('r0')),
                      801 => Focus(focusNode: next, child: const Text('r801')),
                      _ => const SizedBox.shrink(),
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpWidget(list());
      first.requestFocus();
      await tester.pump();
      expect(find.text('r801'), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus, next);
    });

    testWidgets('Tab right after an arrow key focused a waiting row moves on '
        'from that row', (tester) async {
      // The arrow key's row is mounted, laid out and focused by the next
      // frame's layout; a Tab right after moves on from it.
      final nodes = [
        for (var i = 0; i < 200; i++) FocusNode(debugLabel: 't$i'),
      ];
      for (final node in nodes) {
        addTearDown(node.dispose);
      }
      final key = GlobalKey<MzSliverState>();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                MzSliver(
                  key: key,
                  focus: const MzSliverFocus(arrowKeyTraversal: true),
                  pacing: const MzMountPacing(
                    progressiveMounting: true,
                    progressiveJumps: true,
                  ),
                  delegate: testIndexed(
                    itemCount: nodes.length,
                    idAt: (i) => 't$i',
                    itemBuilder: (_, i) =>
                        _Slow(Focus(focusNode: nodes[i], child: Text('t$i'))),
                  ),
                  layout: const MzGridLayout(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 4,
                      mainAxisExtent: 50,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      unawaited(key.currentState!.revealIndex(199));
      await tester.pump();
      nodes[199].requestFocus();
      await tester.pump();
      expect(find.text('t195'), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      expect(FocusManager.instance.primaryFocus, nodes[199]);
      await tester.pump();
      expect(FocusManager.instance.primaryFocus, nodes[195]);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      expect(tester.takeException(), isNull);
      expect(FocusManager.instance.primaryFocus, nodes[196]);
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus, nodes[196]);
    });

    testWidgets('an arrow key to a row waiting for mount pacing focuses the '
        'row, not a button in it', (tester) async {
      // Each row is a focusable row with a focusable button in it. An arrow
      // key whose row the next layout mounts focused the first node of that
      // row in traversal order: the button, which comes before the row that
      // holds it.
      final rows = [for (var i = 0; i < 200; i++) FocusNode(debugLabel: 'r$i')];
      for (final node in rows) {
        addTearDown(node.dispose);
      }
      final key = GlobalKey<MzSliverState>();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                MzSliver(
                  key: key,
                  focus: const MzSliverFocus(arrowKeyTraversal: true),
                  pacing: const MzMountPacing(
                    progressiveMounting: true,
                    progressiveJumps: true,
                  ),
                  delegate: testIndexed(
                    extentAt: (_) => 50,
                    itemCount: rows.length,
                    idAt: (i) => 'r$i',
                    itemBuilder: (_, i) => _Slow(
                      Focus(
                        focusNode: rows[i],
                        child: Row(
                          children: [
                            IconButton(
                              onPressed: () {},
                              icon: const Icon(Icons.star),
                            ),
                            Text('r$i'),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      unawaited(key.currentState!.revealIndex(199));
      await tester.pump();
      rows[199].requestFocus();
      await tester.pump();
      expect(FocusManager.instance.primaryFocus, rows[199]);
      // Rows 196 to 199 are mounted; Up four times reaches 195, which waits.
      expect(find.text('r195'), findsNothing);
      for (var i = 198; i >= 196; i--) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        expect(FocusManager.instance.primaryFocus, rows[i]);
      }
      // 195 waits: the next frame's layout mounts and focuses it.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      expect(FocusManager.instance.primaryFocus, rows[196]);
      await tester.pump();
      expect(FocusManager.instance.primaryFocus, rows[195]);
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus, rows[195]);
    });
    testWidgets('[L1] an arrow key back to a row an arrow key asked for before '
        'the frame picks its node without its geometry', (tester) async {
      // Up asks the next layout for row 195 (it waits for mount pacing).
      // Down and Up again before that frame: Down moves on from 195 to the
      // mounted 196 at once, and Up asks for 195 again; its nodes (the row
      // and its button) are picked as the layout mounts it, before they have
      // a size (combination seed 20064, keys held for a row that came back).
      final rows = [for (var i = 0; i < 200; i++) FocusNode(debugLabel: 'r$i')];
      for (final node in rows) {
        addTearDown(node.dispose);
      }
      final key = GlobalKey<MzSliverState>();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                MzSliver(
                  key: key,
                  focus: const MzSliverFocus(arrowKeyTraversal: true),
                  pacing: const MzMountPacing(
                    progressiveMounting: true,
                    progressiveJumps: true,
                  ),
                  delegate: testIndexed(
                    extentAt: (_) => 50,
                    itemCount: rows.length,
                    idAt: (i) => 'r$i',
                    itemBuilder: (_, i) => _Slow(
                      Focus(
                        focusNode: rows[i],
                        child: Row(
                          children: [
                            IconButton(
                              onPressed: () {},
                              icon: const Icon(Icons.star),
                            ),
                            Text('r$i'),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      unawaited(key.currentState!.revealIndex(199));
      await tester.pump();
      rows[196].requestFocus();
      await tester.pump();
      expect(find.text('r195'), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      expect(FocusManager.instance.primaryFocus, rows[196]);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      expect(FocusManager.instance.primaryFocus, rows[196]);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      expect(tester.takeException(), isNull);
      expect(FocusManager.instance.primaryFocus, rows[196]);
      await tester.pump();
      expect(FocusManager.instance.primaryFocus, rows[195]);
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus, rows[195]);
    });

    testWidgets('an arrow key to a row waiting for mount pacing works while '
        'a widget outside the list waits to rebuild', (tester) async {
      // The key's row is mounted by the next frame's layout. A widget above
      // the list marked for rebuild since the last frame (the focus scope
      // after the focus moved, say) once made an out-of-frame build of it
      // assert that it was outside the list's build.
      final nodes = [
        for (var i = 0; i < 200; i++) FocusNode(debugLabel: 't$i'),
      ];
      for (final node in nodes) {
        addTearDown(node.dispose);
      }
      final key = GlobalKey<MzSliverState>();
      var outerBuilds = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                outerBuilds++;
                return CustomScrollView(
                  slivers: [
                    MzSliver(
                      key: key,
                      focus: const MzSliverFocus(arrowKeyTraversal: true),
                      pacing: const MzMountPacing(
                        progressiveMounting: true,
                        progressiveJumps: true,
                      ),
                      delegate: testIndexed(
                        itemCount: nodes.length,
                        idAt: (i) => 't$i',
                        itemBuilder: (_, i) => _Slow(
                          Focus(focusNode: nodes[i], child: Text('t$i')),
                        ),
                      ),
                      layout: const MzGridLayout(
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 4,
                          mainAxisExtent: 50,
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      unawaited(key.currentState!.revealIndex(199));
      await tester.pump();
      nodes[199].requestFocus();
      await tester.pump();
      expect(find.text('t191'), findsNothing);
      final outer = tester.element(find.byType(CustomScrollView));
      // Up twice, Left and Down, each to a row that waits.
      for (final (key, row) in [
        (LogicalKeyboardKey.arrowUp, 195),
        (LogicalKeyboardKey.arrowUp, 191),
        (LogicalKeyboardKey.arrowLeft, 190),
        (LogicalKeyboardKey.arrowDown, 194),
      ]) {
        final builds = outerBuilds;
        (outer.findAncestorStateOfType<State<StatefulBuilder>>()!.context
                as Element)
            .markNeedsBuild();
        await tester.sendKeyEvent(key);
        expect(tester.takeException(), isNull);
        // Built once, in the next frame, which focuses the key's row.
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(FocusManager.instance.primaryFocus, nodes[row]);
        expect(outerBuilds, builds + 1);
      }
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus, nodes[194]);
    });
  });

  group('header walk', () {
    late Map<String, FocusNode> nodes;
    late ScrollController controller;

    setUp(() {
      nodes = {for (final id in _order()) id: FocusNode(debugLabel: id)};
      controller = ScrollController();
    });

    tearDown(() {
      for (final node in nodes.values) {
        node.dispose();
      }
      controller.dispose();
    });

    testWidgets('Down walks the rows line by line, into each sub-section', (
      tester,
    ) async {
      await tester.pumpWidget(_app(nodes, controller));
      final seen = await _walk(tester, nodes, controller, [
        LogicalKeyboardKey.arrowDown,
      ], 'h0');
      expect(seen, _order());
    });

    testWidgets('focusables around the list change nothing in the walk', (
      tester,
    ) async {
      await tester.pumpWidget(_app(nodes, controller, form: true));
      final down = await _walk(tester, nodes, controller, [
        LogicalKeyboardKey.arrowDown,
      ], 'h0');
      expect(down, _order());
      final up = await _walk(tester, nodes, controller, [
        LogicalKeyboardKey.arrowUp,
      ], _order().last);
      expect(up, _order().reversed.toList());
    });

    testWidgets('Up walks them back', (tester) async {
      await tester.pumpWidget(_app(nodes, controller));
      controller.jumpTo(controller.position.maxScrollExtent);
      await tester.pumpAndSettle();
      final seen = await _walk(tester, nodes, controller, [
        LogicalKeyboardKey.arrowUp,
      ], _order().last);
      expect(seen, _order().reversed.toList());
    });

    testWidgets('Tab walks them in the same order', (tester) async {
      await tester.pumpWidget(_app(nodes, controller));
      final seen = await _walk(tester, nodes, controller, [
        LogicalKeyboardKey.tab,
      ], 'h0');
      expect(seen, _order());
    });

    testWidgets('Shift+Tab walks them back', (tester) async {
      await tester.pumpWidget(_app(nodes, controller));
      controller.jumpTo(controller.position.maxScrollExtent);
      await tester.pumpAndSettle();
      final seen = await _walk(tester, nodes, controller, [
        LogicalKeyboardKey.shift,
        LogicalKeyboardKey.tab,
      ], _order().last);
      expect(seen, _order().reversed.toList());
    });
  });

  group('directional history', () {
    late _Nodes a;
    late _Nodes b;
    setUp(() {
      a = _Nodes('a');
      b = _Nodes('b');
    });
    tearDown(() {
      a.dispose();
      b.dispose();
    });

    Future<void> pump(WidgetTester tester) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              Expanded(child: _list(a)),
              Expanded(child: _list(b)),
            ],
          ),
        ),
      ),
    );

    Future<void> key(WidgetTester tester, LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }

    Future<void> focus(WidgetTester tester, FocusNode node) async {
      node.requestFocus();
      await tester.pumpAndSettle();
    }

    FocusNode? focused() => FocusManager.instance.primaryFocus;

    testWidgets('by geometry, Left from the right node reaches the tall one', (
      tester,
    ) async {
      await pump(tester);
      await focus(tester, a.right);
      await key(tester, LogicalKeyboardKey.arrowLeft);
      expect(focused(), a.tall);
    });

    testWidgets('Right then Left goes back to where the move started', (
      tester,
    ) async {
      await pump(tester);
      await focus(tester, a.short);
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(focused(), a.right);
      await key(tester, LogicalKeyboardKey.arrowLeft);
      expect(focused(), a.short);
    });

    testWidgets('each list has its own independent traversal policy', (
      tester,
    ) async {
      await pump(tester);
      final policyA = FocusTraversalGroup.maybeOfNode(a.short);
      final policyB = FocusTraversalGroup.maybeOfNode(b.short);
      expect(policyA, isNotNull);
      expect(policyB, isNotNull);
      expect(policyA, isNot(same(policyB)));

      // A Right and a Left in list a, using a's own policy.
      await focus(tester, a.short);
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(focused(), a.right);
      await key(tester, LogicalKeyboardKey.arrowLeft);
      expect(focused(), a.short);

      // A Right and a Left in list b, with b's own independent policy.
      await focus(tester, b.short);
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(focused(), b.right);
      await key(tester, LogicalKeyboardKey.arrowLeft);
      expect(focused(), b.short);
    });

    testWidgets("a move in another list does not lend this list b's memory", (
      tester,
    ) async {
      await pump(tester);
      // b remembers Right from b.short.
      await focus(tester, b.short);
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(focused(), b.right);

      // a has no memory: Left from a.right goes by geometry.
      await focus(tester, a.right);
      await key(tester, LogicalKeyboardKey.arrowLeft);
      expect(focused(), a.tall);
    });
  });

  group('traversal order', () {
    Widget host({
      required bool itemFocusOrder,
      int count = 4,
      Object? revision,
      void Function(int index)? onBuild,
    }) => MaterialApp(
      home: CustomScrollView(
        slivers: [
          MzSliver(
            focus: MzSliverFocus(addTraversalOrders: itemFocusOrder),
            delegate: testIndexed(
              itemCount: count,
              idAt: (index) => 'row-$index',
              extentAt: (_) => 40,
              revisionAt: revision == null ? null : (_) => revision,
              itemBuilder: (context, index) {
                onBuild?.call(index);
                return Text('row $index');
              },
            ),
          ),
        ],
      ),
    );

    double? orderOf(WidgetTester tester, String text) {
      final order = tester.widget<FocusTraversalOrder>(
        find.ancestor(
          of: find.text(text),
          matching: find.byType(FocusTraversalOrder),
        ),
      );
      return (order.order as NumericFocusOrder).order;
    }

    testWidgets('off by default: no order wrapper', (tester) async {
      await tester.pumpWidget(host(itemFocusOrder: false));
      expect(
        find.ancestor(
          of: find.text('row 2'),
          matching: find.byType(FocusTraversalOrder),
        ),
        findsNothing,
      );
    });

    testWidgets('each item is ordered by its index', (tester) async {
      await tester.pumpWidget(host(itemFocusOrder: true));
      for (var i = 0; i < 4; i++) {
        expect(orderOf(tester, 'row $i'), i.toDouble());
      }
    });

    testWidgets('kept content still gets its current index', (tester) async {
      const revision = 'same';
      final built = <int>[];
      await tester.pumpWidget(
        host(itemFocusOrder: true, revision: revision, onBuild: built.add),
      );
      built.clear();
      // Same ids, one item more: the mounted items keep their content.
      await tester.pumpWidget(
        host(
          itemFocusOrder: true,
          count: 5,
          revision: revision,
          onBuild: built.add,
        ),
      );
      expect(built, [4]);
      expect(orderOf(tester, 'row 4'), 4);
      expect(orderOf(tester, 'row 1'), 1);
    });

    testWidgets('Tab follows item order', (tester) async {
      final nodes = [for (var i = 0; i < 3; i++) FocusNode(debugLabel: '$i')];
      addTearDown(() {
        for (final node in nodes) {
          node.dispose();
        }
      });
      await tester.pumpWidget(
        MaterialApp(
          home: FocusTraversalGroup(
            policy: OrderedTraversalPolicy(),
            child: CustomScrollView(
              slivers: [
                MzSliver(
                  focus: const MzSliverFocus(addTraversalOrders: true),
                  delegate: testIndexed(
                    itemCount: 3,
                    idAt: (index) => 'row-$index',
                    extentAt: (_) => 40,
                    itemBuilder: (context, index) => Focus(
                      focusNode: nodes[index],
                      child: Text('row $index'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      nodes[0].requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(nodes[1].hasPrimaryFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(nodes[2].hasPrimaryFocus, isTrue);
    });
  });

  group('tab entry', () {
    final nodes = <FocusNode>[];
    late FocusNode before;
    late FocusNode after;
    setUp(() {
      nodes
        ..clear()
        ..addAll([for (var i = 0; i < 6; i++) FocusNode(debugLabel: 'row $i')]);
      before = FocusNode(debugLabel: 'before');
      after = FocusNode(debugLabel: 'after');
    });
    tearDown(() {
      for (final node in [...nodes, before, after]) {
        node.dispose();
      }
    });

    Widget host({FocusNode? Function(List<FocusNode> nodes)? tabEntry}) =>
        MaterialApp(
          home: Material(
            child: Column(
              children: [
                TextButton(
                  focusNode: before,
                  onPressed: () {},
                  child: const Text('before'),
                ),
                Expanded(
                  child: CustomScrollView(
                    slivers: [
                      MzSliver(
                        focus: MzSliverFocus(tabStop: tabEntry),
                        delegate: testIndexed(
                          itemCount: nodes.length,
                          idAt: (index) => 'row-$index',
                          extentAt: (_) => 40,
                          itemBuilder: (context, index) => Focus(
                            focusNode: nodes[index],
                            child: Text('row $index'),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  focusNode: after,
                  onPressed: () {},
                  child: const Text('after'),
                ),
              ],
            ),
          ),
        );

    Future<void> focusBefore(WidgetTester tester) async {
      before.requestFocus();
      await tester.pump();
    }

    testWidgets('null: every item node is a Tab stop', (tester) async {
      await tester.pumpWidget(host());
      await focusBefore(tester);
      await _tab(tester);
      expect(_focused(), 'row 0');
      await _tab(tester);
      expect(_focused(), 'row 1');
    });

    testWidgets('one Tab stop: in on the entry, out in one press each way', (
      tester,
    ) async {
      List<FocusNode>? given;
      await tester.pumpWidget(
        host(
          tabEntry: (sorted) {
            given = sorted;
            return sorted[2];
          },
        ),
      );
      await focusBefore(tester);
      await _tab(tester);
      expect(_focused(), 'row 2');
      expect(given, nodes, reason: 'all the nodes, in Tab order');
      await _tab(tester);
      expect(_focused(), 'after');
      await _tab(tester, back: true);
      expect(_focused(), 'row 2');
      // From another node of the list (an arrow or a tap took it there).
      nodes[4].requestFocus();
      await tester.pump();
      await _tab(tester, back: true);
      expect(_focused(), 'before');
      nodes[4].requestFocus();
      await tester.pump();
      await _tab(tester);
      expect(_focused(), 'after');
    });

    testWidgets('controls inside the items keep their Tab stops', (
      tester,
    ) async {
      final controls = [
        for (var i = 0; i < 3; i++) FocusNode(debugLabel: 'control $i'),
      ];
      for (final node in controls) {
        addTearDown(node.dispose);
      }
      List<FocusNode>? given;
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: Column(
              children: [
                TextButton(
                  focusNode: before,
                  onPressed: () {},
                  child: const Text('before'),
                ),
                Expanded(
                  child: CustomScrollView(
                    slivers: [
                      MzSliver(
                        focus: MzSliverFocus(
                          tabStop: (items) {
                            given = items;
                            return items[1];
                          },
                          isItemNode: nodes.contains,
                        ),
                        delegate: testIndexed(
                          itemCount: controls.length,
                          idAt: (index) => 'row-$index',
                          extentAt: (_) => 40,
                          itemBuilder: (context, index) => Focus(
                            focusNode: nodes[index],
                            child: Focus(
                              focusNode: controls[index],
                              child: Text('row $index'),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  focusNode: after,
                  onPressed: () {},
                  child: const Text('after'),
                ),
              ],
            ),
          ),
        ),
      );
      await focusBefore(tester);
      await _tab(tester);
      expect(_focused(), 'row 1');
      expect(given, nodes.take(3), reason: 'the item nodes, in Tab order');
      for (final next in ['control 1', 'control 2', 'after']) {
        await _tab(tester);
        expect(_focused(), next);
      }
      for (final next in ['row 1', 'control 0', 'before']) {
        await _tab(tester, back: true);
        expect(_focused(), next);
      }
    });

    testWidgets('an entry of null makes the list no Tab stop', (tester) async {
      await tester.pumpWidget(host(tabEntry: (_) => null));
      await focusBefore(tester);
      await _tab(tester);
      expect(_focused(), 'after');
    });

    testWidgets('a list in a focusable item of another: Tab from its node '
        'leaves both', (tester) async {
      final outer = FocusNode(debugLabel: 'outer row');
      addTearDown(outer.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: Column(
              children: [
                TextButton(
                  focusNode: before,
                  onPressed: () {},
                  child: const Text('before'),
                ),
                Expanded(
                  child: CustomScrollView(
                    slivers: [
                      MzSliver(
                        focus: MzSliverFocus(tabStop: (sorted) => sorted.first),
                        delegate: testIndexed(
                          itemCount: 1,
                          idAt: (index) => 'outer-$index',
                          extentAt: (_) => 200,
                          itemBuilder: (context, index) => Focus(
                            focusNode: outer,
                            child: CustomScrollView(
                              slivers: [
                                MzSliver(
                                  focus: MzSliverFocus(
                                    tabStop: (sorted) => sorted.first,
                                  ),
                                  delegate: testIndexed(
                                    itemCount: nodes.length,
                                    idAt: (index) => 'row-$index',
                                    extentAt: (_) => 30,
                                    itemBuilder: (context, index) => Focus(
                                      focusNode: nodes[index],
                                      child: Text('row $index'),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  focusNode: after,
                  onPressed: () {},
                  child: const Text('after'),
                ),
              ],
            ),
          ),
        ),
      );
      nodes[3].requestFocus();
      await tester.pump();
      await _tab(tester);
      expect(_focused(), 'after');
      nodes[3].requestFocus();
      await tester.pump();
      await _tab(tester, back: true);
      expect(_focused(), 'before');
    });

    test('MzSliverFocus copyWith, equality, hashCode and diagnostics', () {
      FocusNode? stop(List<FocusNode> nodes) => nodes.firstOrNull;
      bool isItem(FocusNode node) => true;
      final a = MzSliverFocus(
        addTraversalOrders: true,
        moveFocusOnRemove: false,
        tabStop: stop,
        isItemNode: isItem,
        arrowKeyTraversal: true,
      );
      expect(a == a, isTrue);
      expect(a.copyWith(), a);
      final b = a.copyWith(
        addTraversalOrders: false,
        moveFocusOnRemove: true,
        tabStop: stop,
        arrowKeyTraversal: false,
      );
      expect(b.addTraversalOrders, isFalse);
      expect(b.moveFocusOnRemove, isTrue);
      expect(b.tabStop, stop);
      expect(b.isItemNode, same(isItem));
      expect(b.arrowKeyTraversal, isFalse);
      expect(a, isNot(b));
      expect(
        a.hashCode,
        MzSliverFocus(
          addTraversalOrders: true,
          moveFocusOnRemove: false,
          tabStop: stop,
          isItemNode: isItem,
          arrowKeyTraversal: true,
        ).hashCode,
      );
      expect(
        a.toString(),
        allOf(
          contains('traversal orders'),
          contains('focus not moved on remove'),
          contains('arrow key traversal'),
          contains('has tabStop'),
          contains('has isItemNode'),
        ),
      );
    });
  });
}
