// Leaks: what a list stops showing (old data, a collapsed section, a
// drag, a list key, the whole list) is freed while the list is
// still up, and everything it made is disposed.

import 'package:flutter/rendering.dart' as rendering show ScrollCacheExtent;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';

import '../support/item_moves.dart';
import '../support/leak_probes.dart';
import '../support/test_rows.dart';
import '../support/test_widgets.dart';

/// [count] rows `<prefix>0`... of [Text], 40 high.
MzSliverChildDelegate _rows(String prefix, int count) => testIndexed(
  itemCount: count,
  idAt: (i) => '$prefix$i',
  extentAt: (_) => 40,
  itemBuilder: (_, i) => SizedBox(height: 40, child: Text('$prefix$i')),
);

/// [sections] pinned sections of 5 rows; the rows of [collapsed] left out.
MzSliverChildDelegate _sections({int sections = 3, int? collapsed}) {
  final items = flatItems(sections: sections);
  return testRows([
    for (final item in items)
      if (collapsed == null || !item.id.startsWith('i$collapsed.')) item,
  ]);
}

Widget _list(
  MzSliverChildDelegate data, {
  MzReorderConfig? reorder,
  GlobalKey<MzSliverState>? controller,
}) => MaterialApp(
  home: Scaffold(
    body: CustomScrollView(
      slivers: [MzSliver(delegate: data, reorder: reorder, key: controller)],
    ),
  ),
);

void _ignore(MzReorderDrop drop) {}

/// Flutter 3.41's `SemanticsNode.detach()` empties the value set in
/// `SemanticsOwner._traversalChildNodes` without deleting the
/// `_OverlayPortalState` key (`semantics.dart:3260`). Every `mz_slivers`
/// object (`MzSliverState`, `MzDragProxyPortalState`, `MzReorderEngine`,
/// `MzDragSession`, `RenderMzSliver`, and all app widgets) must still be freed.
bool _isFlutterOverlayPortalState(Object o) =>
    o.runtimeType.toString() == '_OverlayPortalState';

/// Hands the focus node of parked row [id] to its list's traversal policy,
/// as a Tab or any other traversal that meets it does; the policy refuses
/// it. A weak reference to that node.
List<WeakReference<Object>> _refuseParked(WidgetTester tester, String id) {
  final context = tester.element(find.text(id, skipOffstage: false));
  expect(isParked(context), isTrue);
  final node = Focus.of(context);
  FocusTraversalGroup.of(context).requestFocusCallback(node);
  expect(node.hasFocus, isFalse);
  return [WeakReference(node)];
}

void main() {
  enableLeakTracking();

  testWidgets('new data frees the old rows', (tester) async {
    await tester.pumpWidget(_list(_rows('a', 30)));
    final rows = weakTree(tester);

    await tester.pumpWidget(_list(_rows('b', 30)));
    expect(find.text('b0'), findsOneWidget);
    await expectUnmountedFreed(tester, rows);
    await expectAllFreed(tester, rows);
  });

  testWidgets('a collapsed section frees its rows', (tester) async {
    await tester.pumpWidget(_list(_sections()));
    final expanded = weakTree(tester);

    await tester.pumpWidget(_list(_sections(collapsed: 0)));
    expect(find.text('0.0'), findsNothing);
    await expectUnmountedFreed(tester, expanded);

    await tester.pumpWidget(_list(_sections()));
    expect(find.text('0.0'), findsOneWidget);
    await expectAllFreed(tester, expanded);
  });

  testWidgets('unmounting frees everything; mounting again leaks nothing', (
    tester,
  ) async {
    final mounts = <WeakReference<Object>>[];
    for (var i = 0; i < 3; i++) {
      await tester.pumpWidget(_list(_rows('a', 30)));
      mounts.addAll(weakTree(tester));
      await tester.pumpWidget(_list(_sections()));
      mounts.addAll(weakTree(tester));
      await tester.pumpWidget(const SizedBox());
      await expectUnmountedFreed(tester, mounts);
    }
    await expectAllFreed(tester, mounts);
  });

  testWidgets('a dropped row frees its drag', (tester) async {
    var reorders = 0;
    await tester.pumpWidget(
      _list(
        _rows('a', 10),
        reorder: MzReorderConfig(
          longPressEnabled: true,
          onReorder: itemMoves((_, _) => reorders++),
        ),
      ),
    );
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('a1')),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.moveBy(const Offset(0, 90));
    await tester.pump(const Duration(milliseconds: 16));
    final dragging = weakTree(tester);

    await gesture.up();
    await tester.pumpAndSettle();
    expect(reorders, 1);
    await expectUnmountedFreed(tester, dragging);
    await expectAllFreed(
      tester,
      dragging,
      except: _isFlutterOverlayPortalState,
    );
  });

  testWidgets('a swapped-out list key is freed', (tester) async {
    GlobalKey<MzSliverState>? first = GlobalKey<MzSliverState>();
    final old = [WeakReference<Object>(first)];
    await tester.pumpWidget(
      _list(
        _rows('a', 10),
        reorder: const MzReorderConfig(onReorder: _ignore),
        controller: first,
      ),
    );

    final second = GlobalKey<MzSliverState>();
    await tester.pumpWidget(
      _list(
        _rows('a', 10),
        reorder: const MzReorderConfig(onReorder: _ignore),
        controller: second,
      ),
    );
    first = null;
    await expectFreed(tester, old);

    // From a key to none, and back.
    await tester.pumpWidget(
      _list(_rows('a', 10), reorder: const MzReorderConfig(onReorder: _ignore)),
    );
    final owned = weakTree(tester);
    await tester.pumpWidget(
      _list(
        _rows('a', 10),
        reorder: const MzReorderConfig(onReorder: _ignore),
        controller: second,
      ),
    );
    await expectUnmountedFreed(tester, owned);
    await expectAllFreed(tester, owned);
  });

  testWidgets('a new text style frees the old text', (tester) async {
    Widget text(Color color) => MaterialApp(
      home: Material(
        child: DefaultTextStyle(
          style: TextStyle(color: color, fontSize: 14),
          child: CustomScrollView(
            slivers: [MzSliver(delegate: _rows('a', 20))],
          ),
        ),
      ),
    );
    await tester.pumpWidget(text(const Color(0xff000001)));
    final first = weakTree(tester);
    await tester.pumpWidget(text(const Color(0xff000002)));
    await expectUnmountedFreed(tester, first);
    await expectAllFreed(tester, first);
  });

  testWidgets('a parked row a traversal refused is freed with the list', (
    tester,
  ) async {
    Widget host(List<String> ids) => MaterialApp(
      home: CustomScrollView(
        slivers: [
          MzSliver(
            itemReuse: MzSliverItemReuse(
              reuseKeyOf: (i) => ids[i] == 'w' ? null : 'row',
            ),
            delegate: testIndexed(
              itemCount: ids.length,
              idAt: (i) => ids[i],
              // w takes no pooled row: the others stay parked in the pool.
              itemBuilder: (_, i) =>
                  Focus(child: SizedBox(height: 40, child: Text(ids[i]))),
            ),
          ),
        ],
      ),
    );
    await tester.pumpWidget(host(['r0', 'r1', 'r2', 'r3']));
    await tester.pumpWidget(host(['w']));
    await tester.pumpAndSettle();
    final refused = _refuseParked(tester, 'r1');
    await expectAllFreed(tester, refused);
  });

  testWidgets('pinned footers collapse and unmount free everything', (
    tester,
  ) async {
    Widget host({required int count}) => MaterialApp(
      home: Scaffold(
        body: CustomScrollView(
          slivers: [
            MzSliver.builder(
              itemCount: count,
              itemExtent: 40,
              itemKindBuilder: (i) {
                if (i % 6 == 0) return const MzSliverItemKind.header(level: 0);
                if (i % 6 == 5) return const MzSliverItemKind.footer(level: 0);
                return MzSliverItemKind.item;
              },
              itemBuilder: (_, i) => SizedBox(height: 40, child: Text('pf$i')),
            ),
          ],
        ),
      ),
    );
    await tester.pumpWidget(host(count: 18));
    final before = weakTree(tester);
    await tester.pumpWidget(host(count: 6));
    await expectUnmountedFreed(tester, before);
    await tester.pumpWidget(host(count: 0));
    await expectAllFreed(tester, before);
  });

  testWidgets('masonry layout with deferred placement frees everything', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CustomScrollView(
            controller: controller,
            slivers: [
              MzSliver.builder(
                itemCount: 80,
                layout: MzMasonryLayout.count(
                  crossAxisCount: 3,
                  mainAxisSpacing: 4,
                  crossAxisSpacing: 4,
                ),
                itemBuilder: (_, i) =>
                    SizedBox(height: 30.0 + (i % 5) * 15, child: Text('m$i')),
              ),
            ],
          ),
        ),
      ),
    );
    controller.jumpTo(400);
    await tester.pump();
    final mounted = weakTree(tester);
    await expectAllFreed(tester, mounted);
  });

  testWidgets(
    'sectionDecoration empty, hidden, and sectionless transitions free all',
    (tester) async {
      Widget host({required int count, required bool withHeaders}) =>
          MaterialApp(
            home: Scaffold(
              body: CustomScrollView(
                slivers: [
                  MzSliver.builder(
                    itemCount: count,
                    itemExtent: 40,
                    itemKindBuilder: withHeaders
                        ? (i) => i % 5 == 0
                              ? const MzSliverItemKind.header(level: 0)
                              : MzSliverItemKind.item
                        : null,
                    sectionDecoration: const MzSectionDecoration(
                      decoration: BoxDecoration(
                        color: Color(0x11000000),
                        borderRadius: BorderRadius.all(Radius.circular(12)),
                        border: Border.fromBorderSide(
                          BorderSide(color: Color(0x33000000)),
                        ),
                      ),
                      margin: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      followsPin: true,
                    ),
                    itemBuilder: (_, i) =>
                        SizedBox(height: 40, child: Text('sd$i')),
                  ),
                ],
              ),
            ),
          );
      await tester.pumpWidget(host(count: 25, withHeaders: true));
      final decorated = weakTree(tester);
      // Shrink decorated sections while mounted.
      await tester.pumpWidget(host(count: 10, withHeaders: true));
      await expectUnmountedFreed(tester, decorated);
      // Sectionless transition.
      await tester.pumpWidget(host(count: 10, withHeaders: false));
      // Empty transition.
      await tester.pumpWidget(host(count: 0, withHeaders: true));
      await expectAllFreed(tester, decorated);
    },
  );

  testWidgets('sectionSpacing static and builder transitions free everything', (
    tester,
  ) async {
    Widget host(MzSectionSpacing? spacing) => MaterialApp(
      home: Scaffold(
        body: CustomScrollView(
          slivers: [
            MzSliver.builder(
              itemCount: 20,
              itemExtent: 40,
              itemKindBuilder: (i) => i % 5 == 0
                  ? const MzSliverItemKind.header(level: 0)
                  : MzSliverItemKind.item,
              sectionSpacing: spacing,
              itemBuilder: (_, i) => SizedBox(height: 40, child: Text('sp$i')),
            ),
          ],
        ),
      ),
    );
    await tester.pumpWidget(
      host(const MzSectionSpacing(before: 8, afterHeader: 4, after: 12)),
    );
    await tester.pumpWidget(
      host(
        MzSectionSpacing.builder(
          (info) => MzSectionSpacing(before: info.depth * 4.0 + 4, after: 8),
        ),
      ),
    );
    final spaced = weakTree(tester);
    await tester.pumpWidget(host(null));
    await expectAllFreed(tester, spaced);
  });

  testWidgets('KeepAlive row dragged and unmounted frees drag layers', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CustomScrollView(
            slivers: [
              MzSliver(
                delegate: testIndexed(
                  itemCount: 12,
                  idAt: (i) => 'ka$i',
                  extentAt: (_) => 48,
                  itemBuilder: (_, i) => _KeepAliveRow(label: 'ka$i'),
                ),
                reorder: const MzReorderConfig(
                  longPressEnabled: true,
                  onReorder: _ignore,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('ka1')),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.moveBy(const Offset(0, 120));
    await tester.pump(const Duration(milliseconds: 16));
    await gesture.up();
    await tester.pumpAndSettle();
    final mounted = weakTree(tester);
    await expectAllFreed(tester, mounted, except: _isFlutterOverlayPortalState);
  });

  testWidgets(
    'parked focused row unmounted under pacing is freed while sliver stays',
    (tester) async {
      Widget host(List<String> ids) => MaterialApp(
        home: Scaffold(
          body: CustomScrollView(
            scrollCacheExtent: const rendering.ScrollCacheExtent.pixels(0),
            slivers: [
              MzSliver(
                pacing: const MzMountPacing(chunkedMountBudget: 2),
                focus: const MzSliverFocus(moveFocusOnRemove: false),
                delegate: testIndexed(
                  itemCount: ids.length,
                  idAt: (i) => ids[i],
                  extentAt: (_) => 40,
                  itemBuilder: (_, i) => _FocusProbeRow(label: ids[i]),
                  dataVersion: ids,
                ),
              ),
            ],
          ),
        ),
      );
      await tester.pumpWidget(host([for (var i = 0; i < 12; i++) 'f$i']));
      await tester.pumpAndSettle();
      final probes = _focusRowAndProbe(tester, 'f0');
      await tester.pump();
      expect(FocusManager.instance.primaryFocus, isNotNull);

      // Remove f0 so it parks and then unmounts over subsequent frames while
      // the sliver stays mounted.
      await tester.pumpWidget(host([for (var i = 1; i < 12; i++) 'f$i']));
      await tester.pumpAndSettle();
      expect(find.text('f0', skipOffstage: false), findsNothing);
      await expectFreed(tester, probes);
      await expectAllFreed(tester, probes);
    },
  );

  testWidgets('itemReuse with rotating dynamic keys frees old rows', (
    tester,
  ) async {
    Widget host(int batch) => MaterialApp(
      home: Scaffold(
        body: CustomScrollView(
          scrollCacheExtent: const rendering.ScrollCacheExtent.pixels(0),
          slivers: [
            MzSliver(
              itemReuse: MzSliverItemReuse(
                maxPooled: 4,
                reuseKeyOf: (i) => 'k-$batch-$i',
              ),
              delegate: testIndexed(
                itemCount: 10,
                idAt: (i) => 'r-$batch-$i',
                extentAt: (_) => 40,
                itemBuilder: (_, i) =>
                    SizedBox(height: 40, child: Text('r-$batch-$i')),
                dataVersion: batch,
              ),
            ),
          ],
        ),
      ),
    );
    await tester.pumpWidget(host(0));
    final first = weakTree(tester);
    for (var b = 1; b <= 6; b++) {
      await tester.pumpWidget(host(b));
      await tester.pumpAndSettle();
    }
    await expectUnmountedFreed(tester, first);
    await expectAllFreed(tester, first);
  });

  testWidgets(
    'extentEasing and layoutTransition disposed mid-animation leak nothing',
    (tester) async {
      Widget host({required bool grid}) => MaterialApp(
        home: Scaffold(
          body: CustomScrollView(
            slivers: [
              MzSliver(
                extentEasing: const MzExtentEasing(),
                layoutTransition: const AnimationStyle(
                  duration: Duration(milliseconds: 400),
                ),
                layout: grid
                    ? MzGridLayout.count(crossAxisCount: 2)
                    : const MzListLayout(),
                delegate: testIndexed(
                  itemCount: 30,
                  idAt: (i) => 'lt$i',
                  itemBuilder: (_, i) => SizedBox(
                    height: 36.0 + (i % 3) * 12,
                    child: Text('lt$i'),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
      await tester.pumpWidget(host(grid: false));
      await tester.pumpWidget(host(grid: true));
      await tester.pump(const Duration(milliseconds: 80));
      final midAnim = weakTree(tester);
      // Dispose mid-transition.
      await expectAllFreed(tester, midAnim);
    },
  );

  testWidgets('synchronous cancelReorder inside onReorderStart leaks nothing', (
    tester,
  ) async {
    final key = GlobalKey<MzSliverState>();
    var started = 0;
    await tester.pumpWidget(
      _list(
        _rows('c', 10),
        controller: key,
        reorder: MzReorderConfig(
          longPressEnabled: true,
          onReorderStart: (_) {
            started++;
            key.currentState?.cancelReorder();
          },
          onReorder: _ignore,
        ),
      ),
    );
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('c1')),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(started, 1);
    final mounted = weakTree(tester);
    await expectAllFreed(tester, mounted);
  });

  testWidgets(
    'shrinking large delegate to empty frees old delegate while sliver stays',
    (tester) async {
      final probes = await _mountBigList(tester);
      expect(find.text('v0'), findsOneWidget);

      // Switch to an empty unkeyed delegate (no lookup ever runs).
      await tester.pumpWidget(
        _list(
          MzSliverChildBuilderDelegate(
            childCount: 0,
            builder: (_, _) => const SizedBox.shrink(),
          ),
        ),
      );
      await expectFreed(tester, probes);
      await expectAllFreed(tester, probes);
    },
  );

  testWidgets('RenderMzSliver.dispose drops direct children so retained child '
      'RenderObjects cannot walk parent back to RenderMzSliver', (
    tester,
  ) async {
    await tester.pumpWidget(_list(_rows('ret', 20)));
    expect(find.text('ret0'), findsOneWidget);
    expect(find.text('ret1'), findsOneWidget);

    final renderSliver = tester.renderObject(find.byType(MzSliver));
    final directChildren = <RenderObject>[];
    renderSliver.visitChildren(directChildren.add);
    expect(directChildren, isNotEmpty);
    expect(directChildren.first.parent, same(renderSliver));

    await tester.pumpWidget(const SizedBox());
    for (final child in directChildren) {
      expect(child.parent, isNull);
    }
    final afterDispose = <RenderObject>[];
    renderSliver.visitChildren(afterDispose.add);
    expect(afterDispose, isEmpty);
  });
}

List<WeakReference<Object>> _focusRowAndProbe(WidgetTester tester, String id) {
  final node = Focus.of(tester.element(find.text(id)))..requestFocus();
  return [
    WeakReference(node),
    WeakReference(tester.state(find.byType(_FocusProbeRow).first)),
  ];
}

Future<List<WeakReference<Object>>> _mountBigList(WidgetTester tester) async {
  final bigChildren = [
    for (var i = 0; i < 5000; i++) SizedBox(height: 40, child: Text('v$i')),
  ];
  final bigDelegate = MzSliverChildListDelegate(bigChildren);
  await tester.pumpWidget(_list(bigDelegate));
  return [WeakReference(bigChildren), WeakReference(bigDelegate)];
}

class _KeepAliveRow extends StatefulWidget {
  const _KeepAliveRow({required this.label});
  final String label;

  @override
  State<_KeepAliveRow> createState() => _KeepAliveRowState();
}

class _KeepAliveRowState extends State<_KeepAliveRow>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return SizedBox(height: 48, child: Text(widget.label));
  }
}

class _FocusProbeRow extends StatefulWidget {
  const _FocusProbeRow({required this.label});
  final String label;

  @override
  State<_FocusProbeRow> createState() => _FocusProbeRowState();
}

class _FocusProbeRowState extends State<_FocusProbeRow> {
  final FocusNode _node = FocusNode();

  @override
  void dispose() {
    _node.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: _node,
    child: SizedBox(height: 40, child: Text(widget.label)),
  );
}
