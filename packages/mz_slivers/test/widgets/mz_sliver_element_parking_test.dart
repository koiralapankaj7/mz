import 'dart:async';

import 'package:flutter/gestures.dart' show Drag, DragStartDetails;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/reorder/reorderable_item.dart';
import 'package:mz_slivers/src/widgets/mz_sliver_element.dart';
import 'package:mz_slivers/src/widgets/sliver.dart';

import '../support/fake_mount_clock.dart';
import '../support/item_moves.dart';
import '../support/test_host.dart';
import '../support/test_rows.dart';

// ---- parking ----

class _PkRow extends StatefulWidget {
  const _PkRow(this.id, this.log);
  final String id;
  final _PkLog log;
  @override
  State<_PkRow> createState() => _PkRowState();
}

class _PkRowState extends State<_PkRow> {
  @override
  void initState() {
    super.initState();
    widget.log.created.add(widget.id);
  }

  @override
  void dispose() {
    widget.log.disposed.add(widget.id);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: () => widget.log.tapped.add(widget.id),
    child: SizedBox(height: 40, child: Text(widget.id)),
  );
}

/// A row whose semantics are a node of their own, built again whenever
/// [changes] notifies; [described] records each build.
class _SemanticsProbe extends LeafRenderObjectWidget {
  const _SemanticsProbe(this.id, this.changes, this.described);
  final String id;
  final Listenable changes;
  final List<String> described;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSemanticsProbe(id, changes, described);
}

class _RenderSemanticsProbe extends RenderBox {
  _RenderSemanticsProbe(this.id, this.changes, this.described);
  final String id;
  final Listenable changes;
  final List<String> described;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    changes.addListener(markNeedsSemanticsUpdate);
  }

  @override
  void detach() {
    changes.removeListener(markNeedsSemanticsUpdate);
    super.detach();
  }

  @override
  void performLayout() => size = constraints.constrain(const Size(100, 40));

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    config
      ..isSemanticBoundary = true
      ..label = id
      ..textDirection = TextDirection.ltr;
  }

  // Where a row such as a table's reads its data for screen readers.
  @override
  void assembleSemanticsNode(
    SemanticsNode node,
    SemanticsConfiguration config,
    Iterable<SemanticsNode> children,
  ) {
    described.add(id);
    super.assembleSemanticsNode(node, config, children);
  }
}

class _PkLog {
  final created = <String>[];
  final disposed = <String>[];
  final tapped = <String>[];
}

MzSliverChildDelegate _pkData(List<String> ids, _PkLog log) => testIndexed(
  itemCount: ids.length,
  idAt: (i) => ids[i],
  extentAt: (_) => 40,
  itemBuilder: (_, i) => _PkRow(ids[i], log),
  dataVersion: Object(),
);

Widget _placeholder(BuildContext _, int _) => const SizedBox(height: 40);

Widget _pkHost(MzSliverChildDelegate data, {int? budget = 3}) => MaterialApp(
  home: SizedBox(
    height: 400,
    child: CustomScrollView(
      scrollCacheExtent: const ScrollCacheExtent.pixels(0),
      slivers: [
        MzSliver(
          delegate: data,
          pacing: MzMountPacing(
            chunkedMountBudget: budget,
            placeholderBuilder: _placeholder,
          ),
        ),
      ],
    ),
  ),
);

/// A focusable row: its focus node is labelled with its id.
class _FocusRow extends StatefulWidget {
  const _FocusRow(this.id);
  final String id;
  @override
  State<_FocusRow> createState() => _FocusRowState();
}

class _FocusRowState extends State<_FocusRow> {
  late final node = FocusNode(debugLabel: widget.id);

  @override
  void dispose() {
    node.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: node,
    child: SizedBox(height: 40, child: Text(widget.id)),
  );
}

void parkedFocusTests() {
  // A parked item has left the list, as if unmounted: it does not take
  // the focus, and the arrow keys never move it there.
  final all = [for (var i = 0; i < 100; i++) 'r$i'];
  var builds = <String>[];
  MzSliverChildDelegate data(List<String> ids) => testIndexed(
    itemCount: ids.length,
    idAt: (i) => ids[i],
    extentAt: (_) => 40,
    revisionAt: (_) => 0,
    itemBuilder: (_, i) {
      builds.add(ids[i]);
      return _FocusRow(ids[i]);
    },
    dataVersion: Object(),
  );
  late GlobalKey<MzSliverState> listKey;
  setUp(() => listKey = GlobalKey<MzSliverState>());
  Widget host(MzSliverChildDelegate data) => MaterialApp(
    home: SizedBox(
      height: 400,
      child: CustomScrollView(
        scrollCacheExtent: const ScrollCacheExtent.pixels(0),
        slivers: [
          MzSliver(
            key: listKey,
            delegate: data,
            pacing: const MzMountPacing(
              chunkedMountBudget: 3,
              placeholderBuilder: _placeholder,
            ),
            focus: const MzSliverFocus(arrowKeyTraversal: true),
          ),
        ],
      ),
    ),
  );
  Element row(WidgetTester tester, String id) =>
      tester.element(find.text(id, skipOffstage: false));

  testWidgets('a parked item is muted, a mounted one is not', (tester) async {
    builds = [];
    // What an item's content can tell: its TickerMode, as under Offstage.
    bool muted(BuildContext context) =>
        !TickerMode.getValuesNotifier(context).value.enabled;
    await tester.pumpWidget(host(data(all)));
    await tester.pumpAndSettle();
    expect(isParked(row(tester, 'r0')), isFalse);
    expect(muted(row(tester, 'r0')), isFalse);
    await tester.pumpWidget(host(data(all.sublist(5))));
    expect(isParked(row(tester, 'r0')), isTrue);
    expect(muted(row(tester, 'r0')), isTrue);
    expect(isParked(row(tester, 'r5')), isFalse);
    expect(muted(row(tester, 'r5')), isFalse);
    // Outside any item.
    final view = tester.element(find.byType(CustomScrollView));
    expect(isParked(view), isFalse);
    expect(muted(view), isFalse);
    await tester.pumpAndSettle();
  });

  testWidgets('itemIndexOf tells the item a context is in', (tester) async {
    builds = [];
    await tester.pumpWidget(host(data(all)));
    await tester.pumpAndSettle();
    expect(MzSliver.indexOf(row(tester, 'r3')), 3);
    await tester.pumpWidget(host(data(all.sublist(2))));
    expect(MzSliver.indexOf(row(tester, 'r3')), 1);
    // A parked item is in none, nor is a context outside the items.
    expect(MzSliver.indexOf(row(tester, 'r0')), isNull);
    final view = tester.element(find.byType(CustomScrollView));
    expect(MzSliver.indexOf(view), isNull);
    await tester.pumpAndSettle();
  });

  testWidgets('visibleRange tells the items the list shows', (tester) async {
    builds = [];
    await tester.pumpWidget(host(data(all)));
    await tester.pumpAndSettle();
    final shown = MzSliver.of(row(tester, 'r0')).visibleRange()!;
    expect(shown.first, 0);
    expect(shown.last, greaterThanOrEqualTo(shown.first));
    // The last item it names shows.
    expect(find.text('r${shown.last}'), findsOneWidget);
  });

  testWidgets('visibleRange with whole leaves out the item the edge cuts', (
    tester,
  ) async {
    builds = [];
    await tester.pumpWidget(host(data(all)));
    await tester.pumpAndSettle();
    final position =
        tester.state<ScrollableState>(find.byType(Scrollable)).position
          ..jumpTo(410);
    await tester.pumpAndSettle();
    final list = MzSliver.of(row(tester, 'r12'));
    expect(list.visibleRange()!.first, 10);
    expect(list.visibleRange(whole: true)!.first, 11);
    position.jumpTo(400);
    await tester.pumpAndSettle();
    expect(list.visibleRange(whole: true)!.first, 10);
  });

  // The layout at the old scroll offset parks the focused row, the offset
  // then clamps, and the next layout of the same frame takes it back.
  testWidgets('a focused row parked and back in one frame keeps the focus', (
    tester,
  ) async {
    builds = [];
    await tester.pumpWidget(host(data(all)));
    await tester.pumpAndSettle();
    final position = tester
        .state<ScrollableState>(find.byType(Scrollable))
        .position;
    position.jumpTo(position.maxScrollExtent);
    await tester.pumpAndSettle();
    final focused = Focus.of(row(tester, 'r97'))..requestFocus();
    await tester.pumpAndSettle();
    expect(focused.hasPrimaryFocus, isTrue);
    // Rows far above it go: the offset is past the new end.
    await tester.pumpWidget(host(data(all.sublist(50))));
    await tester.pumpAndSettle();
    expect(find.text('r97'), findsOneWidget);
    expect(isParked(row(tester, 'r97')), isFalse);
    expect(
      FocusManager.instance.primaryFocus?.debugLabel,
      'r97',
      reason: '${FocusManager.instance.primaryFocus}',
    );
  });

  testWidgets('the arrow keys never move the focus into a parked item', (
    tester,
  ) async {
    builds = [];
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          height: 400,
          child: CustomScrollView(
            controller: controller,
            scrollCacheExtent: const ScrollCacheExtent.pixels(0),
            slivers: [
              MzSliver(
                delegate: data(all),
                pacing: const MzMountPacing(chunkedMountBudget: 3),
                focus: const MzSliverFocus(arrowKeyTraversal: true),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // A jump: r0 to r9 are parked where they were, the rows of the new
    // window fill in three a frame.
    builds = [];
    controller.jumpTo(2000);
    await tester.pump();
    expect(isParked(row(tester, 'r9')), isTrue);
    // The first row of the new window: none above it is mounted but the
    // parked ones, which sit far above where they were laid out.
    final first = builds.first;
    tester
        .state<_FocusRowState>(
          find.ancestor(of: find.text(first), matching: find.byType(_FocusRow)),
        )
        .node
        .requestFocus();
    await tester.pump();
    expect(FocusManager.instance.primaryFocus?.debugLabel, first);
    for (final key in [
      LogicalKeyboardKey.arrowUp,
      LogicalKeyboardKey.arrowLeft,
      LogicalKeyboardKey.arrowUp,
    ]) {
      await tester.sendKeyEvent(key);
      final focused = FocusManager.instance.primaryFocus?.context;
      expect(focused, isNotNull);
      expect(isParked(focused!), isFalse, reason: '$key');
    }
    await tester.pumpAndSettle();
  });

  testWidgets(
    '[L5] Tab from a control beside the list never focuses a parked item',
    (tester) async {
      // Pooled rows r1 to r3 stay parked below w where they were laid
      // out. Tab sorts the list's nodes with the list's policy, which
      // passes over them. An arrow key from the control searches with the
      // control's own policy, which reaches them as it reaches a
      // kept-alive child of a ListView: no node flag hides parked rows
      // (Flutter copies such a flag into a node that mounts again, for
      // good; see MzSliverElement.wrapItem).
      final nodes = <String, FocusNode>{};
      FocusNode node(String id) =>
          nodes.putIfAbsent(id, () => FocusNode(debugLabel: id));
      addTearDown(() {
        for (final node in nodes.values) {
          node.dispose();
        }
      });
      Widget host(List<String> ids) => MaterialApp(
        home: Column(
          children: [
            Focus(
              focusNode: node('control'),
              child: const SizedBox(height: 40, width: 60),
            ),
            Expanded(
              child: CustomScrollView(
                slivers: [
                  MzSliver(
                    itemReuse: MzSliverItemReuse(
                      reuseKeyOf: (i) => ids[i] == 'w' ? null : 'row',
                    ),
                    delegate: testIndexed(
                      itemCount: ids.length,
                      idAt: (i) => ids[i],
                      // w takes no pooled row, and no focus.
                      itemBuilder: (_, i) => ids[i] == 'w'
                          ? const SizedBox(height: 40)
                          : Focus(
                              focusNode: node(ids[i]),
                              child: const SizedBox(height: 40),
                            ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
      await tester.pumpWidget(host(['r0', 'r1', 'r2', 'r3']));
      await tester.pumpWidget(host(['w']));
      await tester.pumpAndSettle();
      expect(isParked(node('r1').context!), isTrue);
      node('control').requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final focused = FocusManager.instance.primaryFocus?.context;
      expect(focused == null || !isParked(focused), isTrue);
    },
  );

  testWidgets('an arrow key passes over a parked item to the row beside it', (
    tester,
  ) async {
    // Rows pooled for reuse stay parked where they were laid out, under
    // the rows laid out since: r4's nearest row on the left is parked r3,
    // and the key moves the focus past it to w, the row beside r4.
    final nodes = <String, FocusNode>{};
    FocusNode node(String id) =>
        nodes.putIfAbsent(id, () => FocusNode(debugLabel: id));
    addTearDown(() {
      for (final node in nodes.values) {
        node.dispose();
      }
    });
    Widget host(List<String> ids) => MaterialApp(
      home: CustomScrollView(
        scrollDirection: Axis.horizontal,
        slivers: [
          MzSliver(
            focus: const MzSliverFocus(arrowKeyTraversal: true),
            itemReuse: MzSliverItemReuse(
              reuseKeyOf: (i) => ids[i] == 'w' ? null : 'row',
            ),
            delegate: testIndexed(
              itemCount: ids.length,
              idAt: (i) => ids[i],
              // w takes no pooled row: r1 to r3 stay in the pool.
              itemBuilder: (_, i) => Focus(
                focusNode: node(ids[i]),
                child: SizedBox(width: ids[i] == 'w' ? 200 : 60),
              ),
            ),
          ),
        ],
      ),
    );
    await tester.pumpWidget(host(['r0', 'r1', 'r2', 'r3', 'r4']));
    await tester.pumpWidget(host(['r0', 'w', 'r4']));
    await tester.pumpAndSettle();
    expect(isParked(node('r3').context!), isTrue);
    node('r4').requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus, node('w'));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus, node('r0'));
    // The way back is the way it came.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus, node('w'));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus, node('r4'));
  });

  testWidgets('a key run while the focus manager notifies passes over a '
      'parked item too', (tester) async {
    // As a row running the keys held for it does when it gets the focus.
    final nodes = <String, FocusNode>{};
    FocusNode node(String id) =>
        nodes.putIfAbsent(id, () => FocusNode(debugLabel: id));
    addTearDown(() {
      for (final node in nodes.values) {
        node.dispose();
      }
    });
    Widget host(List<String> ids) => MaterialApp(
      home: CustomScrollView(
        scrollDirection: Axis.horizontal,
        slivers: [
          MzSliver(
            focus: const MzSliverFocus(arrowKeyTraversal: true),
            itemReuse: MzSliverItemReuse(
              reuseKeyOf: (i) => ids[i] == 'w' ? null : 'row',
            ),
            delegate: testIndexed(
              itemCount: ids.length,
              idAt: (i) => ids[i],
              itemBuilder: (_, i) => Focus(
                focusNode: node(ids[i]),
                child: SizedBox(width: ids[i] == 'w' ? 200 : 60),
              ),
            ),
          ),
        ],
      ),
    );
    await tester.pumpWidget(host(['r0', 'r1', 'r2', 'r3', 'r4']));
    await tester.pumpWidget(host(['r0', 'w', 'r4']));
    await tester.pumpAndSettle();
    expect(isParked(node('r3').context!), isTrue);
    // The key changes no node (parked r3 is out of traversal already).
    final r3Skips = node('r3').skipTraversal;
    var moveOnFocus = true;
    node('r4').addListener(() {
      if (!node('r4').hasPrimaryFocus || !moveOnFocus) return;
      moveOnFocus = false;
      node('r4').focusInDirection(TraversalDirection.left);
    });
    node('r4').requestFocus();
    await tester.pump();
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(FocusManager.instance.primaryFocus, node('w'));
    expect(node('r3').skipTraversal, r3Skips);
  });

  group('a list in a parked item', () {
    // r3 holds a list of its own; pooled for reuse, it stays parked with
    // that list in it.
    late Map<String, FocusNode> nodes;
    FocusNode node(String id) =>
        nodes.putIfAbsent(id, () => FocusNode(debugLabel: id));
    Widget inner(String id) => SizedBox(
      width: 60,
      child: CustomScrollView(
        slivers: [
          MzSliver(
            focus: const MzSliverFocus(arrowKeyTraversal: true),
            delegate: testIndexed(
              itemCount: 2,
              idAt: (i) => '$id.$i',
              itemBuilder: (_, i) => Focus(
                focusNode: node('$id.$i'),
                child: const SizedBox(height: 40),
              ),
            ),
          ),
        ],
      ),
    );
    Widget host(List<String> ids) => MaterialApp(
      home: CustomScrollView(
        scrollDirection: Axis.horizontal,
        slivers: [
          MzSliver(
            focus: const MzSliverFocus(arrowKeyTraversal: true),
            itemReuse: MzSliverItemReuse(
              reuseKeyOf: (i) => ids[i] == 'w' ? null : 'row',
            ),
            delegate: testIndexed(
              itemCount: ids.length,
              idAt: (i) => ids[i],
              itemBuilder: (_, i) => ids[i] == 'r3'
                  ? inner('r3')
                  : Focus(
                      focusNode: node(ids[i]),
                      child: SizedBox(width: ids[i] == 'w' ? 200 : 60),
                    ),
            ),
          ),
        ],
      ),
    );
    Future<void> park(WidgetTester tester) async {
      nodes = {};
      addTearDown(() {
        for (final node in nodes.values) {
          node.dispose();
        }
      });
      await tester.pumpWidget(host(['r0', 'r1', 'r2', 'r3', 'r4']));
      await tester.pumpWidget(host(['r0', 'w', 'r4']));
      await tester.pumpAndSettle();
    }

    testWidgets('is parked with its rows', (tester) async {
      await park(tester);
      expect(isParked(node('r3.0').context!), isTrue);
      // An arrow key passes over them too.
      node('r4').requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      expect(FocusManager.instance.primaryFocus, node('w'));
    });

    testWidgets('keeps a row of it that has the focus in Tab order', (
      tester,
    ) async {
      // Focused there anyway (a raw requestFocus), Tab moves on from it.
      await park(tester);
      node('r3.0').requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(tester.takeException(), isNull);
      final focused = FocusManager.instance.primaryFocus!;
      expect(focused, isNot(node('r3.0')));
      expect(isParked(focused.context!), isFalse);
    });
  });

  testWidgets('a revealed item that comes back from parking builds again', (
    tester,
  ) async {
    // Unparked rows reuse what they built when their revision is the same;
    // the item a reveal brings back builds again, so what it shows (the
    // focus moved to it while it was away, say) is current.
    builds = [];
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          height: 400,
          child: CustomScrollView(
            controller: controller,
            scrollCacheExtent: const ScrollCacheExtent.pixels(0),
            slivers: [
              MzSliver(
                key: listKey,
                delegate: data(all),
                pacing: const MzMountPacing(chunkedMountBudget: 3),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    controller.jumpTo(2000);
    await tester.pump();
    // r9 was parked last: it is released last.
    expect(isParked(row(tester, 'r9')), isTrue);
    builds = [];
    unawaited(listKey.currentState!.revealIndex(9));
    await tester.pump();
    expect(find.text('r9'), findsOneWidget);
    expect(builds, contains('r9'));
    await tester.pumpAndSettle();
  });

  for (final (name, from, to) in [
    ('fixed to measured', 56.0, null),
    ('to a larger fixed extent', 56.0, 112.0),
  ]) {
    testWidgets('rows parked when the item extent changes ($name) lay out '
        'without overflowing', (tester) async {
      // Built for the extent: a row of the new layout is taller than the
      // old fixed extent.
      Widget row(int i, double? extent) => extent == 56
          ? SizedBox(height: 56, child: Text('r$i'))
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 50),
                SizedBox(height: 50, child: Text('r$i')),
              ],
            );
      Widget list(double? extent) => MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            height: 600,
            child: CustomScrollView(
              slivers: [
                MzSliver(
                  delegate: testIndexed(
                    extentAt: (_) => extent,
                    itemCount: 1000,
                    idAt: (i) => 'r$i',
                    itemBuilder: (_, i) => row(i, extent),
                    dataVersion: extent,
                  ),
                  // As collection_view's lists pace their mounting.
                  pacing: const MzMountPacing(
                    progressiveMounting: true,
                    progressiveJumps: true,
                    mountBudgetIncludesLayout: true,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpWidget(list(from));
      await tester.pumpAndSettle();
      await tester.pumpWidget(list(to));
      expect(tester.takeException(), isNull, reason: 'the first frame');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('r0'), findsOneWidget);
    });
  }

  // A row that fills its fixed extent (a card whose body is Expanded)
  // needs a bounded main axis, also while parked: the layout did not
  // change, so a parked row keeps the constraints it had.
  for (final grid in [false, true]) {
    testWidgets('rows that fill a fixed extent park without layout errors '
        '(${grid ? 'grid' : 'list'})', (tester) async {
      final ids = [for (var i = 0; i < 100; i++) 'r$i'];
      Widget view(List<String> ids) => MaterialApp(
        home: SizedBox(
          height: 400,
          child: CustomScrollView(
            scrollCacheExtent: const ScrollCacheExtent.pixels(0),
            slivers: [
              MzSliver(
                delegate: testIndexed(
                  extentAt: (_) => 40,
                  itemCount: ids.length,
                  idAt: (i) => ids[i],
                  itemBuilder: (_, i) =>
                      Column(children: [Expanded(child: Text(ids[i]))]),
                  dataVersion: ids.length,
                ),
                layout: grid
                    ? const MzGridLayout(
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          mainAxisExtent: 40,
                        ),
                      )
                    : const MzListLayout(),
                pacing: const MzMountPacing(chunkedMountBudget: 3),
              ),
            ],
          ),
        ),
      );
      await tester.pumpWidget(view(ids));
      await tester.pumpAndSettle();
      // The first rows go: they park, then unmount over frames.
      await tester.pumpWidget(view(ids.sublist(10)));
      expect(tester.takeException(), isNull);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('r10'), findsOneWidget);
      expect(find.text('r0'), findsNothing);
    });
  }
}

// ---- chunked mount ----

class _Heavy extends StatefulWidget {
  const _Heavy(this.id, this.log, {this.height = 40});
  final String id;
  final _CmLog log;
  final double height;
  @override
  State<_Heavy> createState() => _HeavyState();
}

/// Takes [micros] of fake mount time while building.
class _Slow extends StatelessWidget {
  const _Slow(this.micros, this.child);
  final int micros;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    FakeMountClock.spend(micros);
    return child;
  }
}

/// Takes [micros] of fake time in each layout and each paint.
class _SlowBox extends SingleChildRenderObjectWidget {
  const _SlowBox(this.micros, {super.child});
  final int micros;
  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSlowBox(micros);
}

class _RenderSlowBox extends RenderProxyBox {
  _RenderSlowBox(this.micros);
  final int micros;
  @override
  void performLayout() {
    FakeMountClock.spend(micros);
    super.performLayout();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    FakeMountClock.spend(micros);
    super.paint(context, offset);
  }
}

class _HeavyState extends State<_Heavy> {
  @override
  void initState() {
    super.initState();
    widget.log.created.add(widget.id);
  }

  @override
  void dispose() {
    widget.log.disposed.add(widget.id);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    widget.log.built.add(widget.id);
    return SizedBox(height: widget.height, child: Text('real ${widget.id}'));
  }
}

class _CmLog {
  final created = <String>[];
  final built = <String>[];
  final disposed = <String>[];
}

MzSliverChildDelegate _cmData(
  _CmLog log, {
  int count = 200,
  bool sections = false,
  double? extent = 40,
  double realHeight = 40,
}) => testIndexed(
  itemCount: count,
  idAt: (i) => sections && i % 20 == 0 ? 'h$i' : 'r$i',
  kindAt: (i) =>
      sections && i % 20 == 0 ? TestRowKind.header : TestRowKind.item,
  sectionIdAt: (i) => sections && i % 20 != 0 ? 'h${i - i % 20}' : null,
  extentAt: (_) => extent,
  itemBuilder: (_, i) => sections && i % 20 == 0
      ? SizedBox(height: extent ?? realHeight, child: Text('header $i'))
      : _Heavy('r$i', log, height: realHeight),
);

Widget _placeholder10(BuildContext _, int i) =>
    SizedBox(height: 10, child: Text('placeholder r$i'));

Widget _placeholder40(BuildContext _, int i) =>
    SizedBox(height: 40, child: Text('placeholder r$i'));

Widget _cmHost(
  MzSliverChildDelegate data, {
  int? budget,
  IndexedWidgetBuilder placeholder = _placeholder10,
}) => MaterialApp(
  home: SizedBox(
    height: 400,
    child: CustomScrollView(
      scrollCacheExtent: const ScrollCacheExtent.pixels(200),
      slivers: [
        MzSliver(
          delegate: data,
          pacing: MzMountPacing(
            chunkedMountBudget: budget,
            placeholderBuilder: placeholder,
          ),
        ),
      ],
    ),
  ),
);

// ---- item reuse ----

// Row reuse (`MzSliver.itemReuse`): rows that leave the list are given
// to the rows that come into view instead of unmounting, and nothing
// changes without it.

const double _irExtent = 40;
const double _bigFont = 30;

/// What the rows of a test did: states created and disposed, and states
/// given another row's widget (a reused row).
class _IrLog {
  int created = 0;
  int disposed = 0;
  int repointed = 0;
  int builds = 0;

  /// Rows given a row of another kind (a reuse key mismatch).
  int kindChanged = 0;

  void reset() {
    created = 0;
    disposed = 0;
    repointed = 0;
    builds = 0;
    kindChanged = 0;
  }

  @override
  String toString() =>
      'created $created, disposed $disposed, repointed $repointed, '
      'builds $builds';
}

class _IrRow extends StatefulWidget {
  const _IrRow(this.index, this.log, {this.kind = 'row'});
  final int index;
  final _IrLog log;
  final String kind;

  @override
  State<_IrRow> createState() => _IrRowState();
}

class _IrRowState extends State<_IrRow> {
  @override
  void initState() {
    super.initState();
    widget.log.created++;
  }

  @override
  void didUpdateWidget(_IrRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index != widget.index) widget.log.repointed++;
    if (oldWidget.kind != widget.kind) widget.log.kindChanged++;
  }

  @override
  void dispose() {
    widget.log.disposed++;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    widget.log.builds++;
    final size = DefaultTextStyle.of(context).style.fontSize;
    return SizedBox(
      height: _irExtent,
      child: Text(
        size == _bigFont ? 'r${widget.index} big' : 'r${widget.index}',
      ),
    );
  }
}

MzSliverChildDelegate _irData(
  _IrLog log, {
  int count = 10000,
  bool measured = false,
  Object? Function(int index)? revisionAt,
  Widget Function(int index)? builder,
  int Function(int index)? rowAt,
  int version = 0,
  bool keyed = true,
}) => testIndexed(
  itemCount: count,
  idAt: (i) => 'r${rowAt?.call(i) ?? i}',
  extentAt: measured ? null : (_) => _irExtent,
  itemBuilder: (_, i) => builder?.call(i) ?? _IrRow(rowAt?.call(i) ?? i, log),
  revisionAt: revisionAt,
  dataVersion: version,
  keyed: keyed,
);

Widget _irHost(
  ScrollController controller,
  MzSliverChildDelegate data, {
  bool progressiveMounting = false,
  bool progressiveJumps = false,
  MzSliverItemReuse? itemReuse,
  MzReorderConfig? reorder,
  int? chunkedMountBudget,
  IndexedWidgetBuilder? placeholderBuilder,
  double fontSize = 14,
  bool paced = true,
}) => MaterialApp(
  home: Center(
    child: SizedBox(
      height: 400,
      child: DefaultTextStyle(
        style: TextStyle(fontSize: fontSize),
        child: CustomScrollView(
          controller: controller,
          scrollCacheExtent: const ScrollCacheExtent.pixels(100),
          slivers: [
            MzSliver(
              delegate: data,
              pacing: paced
                  ? MzMountPacing(
                      progressiveMounting: progressiveMounting,
                      progressiveJumps: progressiveJumps,
                      chunkedMountBudget: chunkedMountBudget,
                      placeholderBuilder: placeholderBuilder,
                    )
                  : null,
              itemReuse: itemReuse,
              reorder: reorder,
            ),
          ],
        ),
      ),
    ),
  ),
);

/// Removes focused row 9 of 20, which moves the focus to the next row with
/// a node, 14, then at item 13, past the cache area: built for the focus,
/// it leaves in the layout before any lays it out. Pooled, it kept nodes
/// without a size, which Flutter's directional traversal measures (an
/// arrow key from row 0).
Future<void> _focusPastCacheArea(
  WidgetTester tester, {
  required MzSliverItemReuse itemReuse,
}) async {
  final log = _IrLog();
  final controller = ScrollController();
  addTearDown(controller.dispose);
  final nodes = {
    for (final i in const [0, 9, 14]) i: FocusNode(),
  };
  for (final node in nodes.values) {
    addTearDown(node.dispose);
  }
  Widget row(int i) => switch (nodes[i]) {
    final node? => Focus(focusNode: node, child: _IrRow(i, log)),
    null => _IrRow(i, log),
  };
  await tester.pumpWidget(
    _irHost(
      controller,
      _irData(log, count: 20, builder: row),
      itemReuse: itemReuse,
    ),
  );
  await tester.pumpAndSettle();
  nodes[9]!.requestFocus();
  await tester.pump();
  await tester.pumpWidget(
    _irHost(
      controller,
      _irData(
        log,
        count: 19,
        builder: (i) => row(i < 9 ? i : i + 1),
        rowAt: (i) => i < 9 ? i : i + 1,
        version: 1,
      ),
      itemReuse: itemReuse,
    ),
  );
  await tester.pumpAndSettle();
  nodes[0]!.requestFocus();
  await tester.pump();
  await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
  await tester.pump();
  expect(tester.takeException(), isNull);
  expect(nodes[0]!.hasFocus, isTrue);
}

/// Counts what the lists do from here to the end of the test.
MzSliverCounters _count() {
  addTearDown(() => debugMzSliverCounters = null);
  return debugMzSliverCounters = MzSliverCounters();
}

/// A property of the list's element, as its diagnostics show it.
Object? _listProperty(WidgetTester tester, String name) {
  final element = tester.element(
    find.byWidgetPredicate((w) => '${w.runtimeType}' == 'RawMzSliver'),
  );
  for (final property in element.toDiagnosticsNode().getProperties()) {
    if (property.name == name) return property.value;
  }
  return null;
}

/// Rows 0 to 2, then new rows from 1003 on.
int _newRows(int index) => index < 3 ? index : index + 1000;

/// A row that keeps itself alive.
class _KeptAlive extends StatefulWidget {
  const _KeptAlive({required this.onDispose});
  final VoidCallback onDispose;

  @override
  State<_KeptAlive> createState() => _KeptAliveState();
}

class _KeptAliveState extends State<_KeptAlive>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    widget.onDispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return const SizedBox(height: _irExtent, child: Text('kept'));
  }
}

/// Performs the custom semantics action [label] of the row showing [text].
void _performMove(WidgetTester tester, String text, String label) {
  SemanticsNode? node = tester.getSemantics(find.text(text));
  while (node != null) {
    final ids = node.getSemanticsData().customSemanticsActionIds;
    if (ids != null && ids.isNotEmpty) {
      for (final id in ids) {
        if (CustomSemanticsAction.getAction(id)!.label == label) {
          node.owner!.performAction(node.id, SemanticsAction.customAction, id);
          return;
        }
      }
    }
    node = node.parent;
  }
  fail('no "$label" action on $text');
}

/// A row that takes 1.5 ms (of the fake mount clock) to build.
class _SlowRow extends StatelessWidget {
  const _SlowRow(this.index);
  final int index;

  @override
  Widget build(BuildContext context) {
    FakeMountClock.spend(1500);
    return SizedBox(height: _irExtent, child: Text('r$index'));
  }
}

/// Checks that every row on screen shows the row of its place.
void _expectRowsInPlace(WidgetTester tester, ScrollPosition position) {
  final top = tester.getTopLeft(find.byType(CustomScrollView)).dy;
  for (final element in find.textContaining(RegExp(r'^r\d+$')).evaluate()) {
    final text = (element.widget as Text).data!;
    final index = int.parse(text.substring(1));
    expect(
      tester.getTopLeft(find.byWidget(element.widget)).dy,
      moreOrLessEquals(top + index * _irExtent - position.pixels),
      reason: '$text is not in its place',
    );
  }
}

// ---- reorder reuse ----

// A reorderable list keeps its mounted rows through new data as a plain
// list does, while no drag runs: the reorder wrappers do not rebuild.

class _RrRow {
  _RrRow(this.id);
  final String id;
  int revision = 0;
}

Widget _rrHost(MzSliverChildDelegate data, {MzReorderConfig? reorder}) =>
    testHost([MzSliver(delegate: data, reorder: reorder)], scaffold: true);

/// The move actions of the row showing [text].
Set<String> _actionsOf(WidgetTester tester, String text) {
  SemanticsNode? node = tester.getSemantics(find.text(text));
  while (node != null) {
    final ids = node.getSemanticsData().customSemanticsActionIds;
    if (ids != null && ids.isNotEmpty) {
      return {
        for (final id in ids) CustomSemanticsAction.getAction(id)!.label!,
      };
    }
    node = node.parent;
  }
  return const {};
}

// ---- reuse identity ----

// Row identity through parking and reuse: rows whose content carries a
// GlobalKey keep their state where Flutter would (a row parked and taken
// back, a moved row), never raise a duplicate-GlobalKey error, and never
// show another item's state; on desktop, the semantics of a reused row
// are the new item's.

const _riExtent = 40.0;

/// A row's stateful content, under the item's GlobalKey.
class _Cell extends StatefulWidget {
  const _Cell(this.id, {super.key});
  final String id;
  @override
  State<_Cell> createState() => _CellState();
}

class _CellState extends State<_Cell> {
  /// The item this state was made for; a state given to another item
  /// would show it.
  late final String bornAs = widget.id;

  @override
  Widget build(BuildContext context) =>
      SizedBox(height: _riExtent, child: Text('${widget.id} ($bornAs)'));
}

void main() {
  group('parking', () {
    final all = [for (var i = 0; i < 100; i++) 'r$i'];

    testWidgets('dropped rows unmount gradually and stay offstage', (
      tester,
    ) async {
      final log = _PkLog();
      await tester.pumpWidget(_pkHost(_pkData(all, log)));
      await tester.pumpAndSettle();
      final mounted = log.created.length;

      // Remove the first ten rows from the data.
      await tester.pumpWidget(_pkHost(_pkData(all.sublist(10), log)));
      expect(log.disposed, isEmpty);
      expect(find.text('r0'), findsNothing);
      await tester.tapAt(const Offset(20, 20));
      expect(log.tapped, ['r10']);

      var frames = 0;
      while (log.disposed.length < 10) {
        final before = log.disposed.length;
        await tester.pump();
        expect(log.disposed.length - before, lessThanOrEqualTo(3));
        expect(++frames, lessThan(20));
      }
      expect(log.disposed.toSet(), {for (var i = 0; i < 10; i++) 'r$i'});
      expect(log.created.length, greaterThanOrEqualTo(mounted));
    });

    testWidgets('rows that come back before release keep their state', (
      tester,
    ) async {
      final log = _PkLog();
      await tester.pumpWidget(_pkHost(_pkData(all, log)));
      await tester.pumpAndSettle();
      await tester.pumpWidget(_pkHost(_pkData(all.sublist(5), log)));
      await tester.pumpWidget(_pkHost(_pkData(all, log)));
      await tester.pumpAndSettle();
      expect(find.text('r0'), findsOneWidget);
      expect(log.created.where((id) => id == 'r0'), hasLength(1));
      expect(log.disposed, isNot(contains('r0')));
    });

    testWidgets('unmounting with parked rows disposes everything', (
      tester,
    ) async {
      final log = _PkLog();
      await tester.pumpWidget(_pkHost(_pkData(all, log)));
      await tester.pumpAndSettle();
      await tester.pumpWidget(_pkHost(_pkData(all.sublist(10), log)));
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(log.disposed.toSet(), log.created.toSet());
    });

    // A parked row stays attached until it is released: what marked its
    // semantics must not describe it again, as it may read data it no
    // longer shows.
    testWidgets('parked rows are left out of semantics', (tester) async {
      final semantics = tester.ensureSemantics();
      final changes = ChangeNotifier();
      addTearDown(changes.dispose);
      final described = <String>[];
      MzSliverChildDelegate data(List<String> ids) => testIndexed(
        itemCount: ids.length,
        idAt: (i) => ids[i],
        extentAt: (_) => 40,
        itemBuilder: (_, i) => _SemanticsProbe(ids[i], changes, described),
        dataVersion: Object(),
      );
      await tester.pumpWidget(_pkHost(data(all)));
      await tester.pumpAndSettle();
      expect(find.semantics.byLabel('r0'), findsOneWidget);

      // In one frame, mark every row (a column change in a table, for
      // example) and remove the first ten rows: they park, and unmount over
      // the next frames.
      described.clear();
      changes.notifyListeners();
      await tester.pumpWidget(_pkHost(data(all.sublist(10))));
      expect(
        find.byType(_SemanticsProbe, skipOffstage: false),
        findsAtLeastNWidgets(15),
        reason: 'the dropped rows are parked, not unmounted',
      );
      expect(described, isNotEmpty);
      expect(
        described.where((id) => int.parse(id.substring(1)) < 10),
        isEmpty,
        reason: 'parked rows are not built',
      );
      expect(find.semantics.byLabel('r0'), findsNothing);
      expect(find.semantics.byLabel('r10'), findsOneWidget);

      // Rows back before their release come back to semantics.
      await tester.pumpWidget(_pkHost(data(all)));
      await tester.pumpAndSettle();
      expect(find.semantics.byLabel('r0'), findsOneWidget);
      expect(find.semantics.byLabel('r10'), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('without a budget rows unmount immediately', (tester) async {
      final log = _PkLog();
      await tester.pumpWidget(_pkHost(_pkData(all, log), budget: null));
      await tester.pumpWidget(
        _pkHost(_pkData(all.sublist(10), log), budget: null),
      );
      expect(log.disposed, hasLength(10));
    });

    group('parked items and the focus', parkedFocusTests);
  });

  group('chunked mount', () {
    testWidgets('without a budget every visible item is real at once', (
      tester,
    ) async {
      final log = _CmLog();
      await tester.pumpWidget(_cmHost(_cmData(log)));
      // 400 px viewport, 40 px rows.
      for (var i = 0; i < 10; i++) {
        expect(find.text('real r$i'), findsOneWidget, reason: 'r$i');
      }
      await tester.pumpAndSettle();
      expect(find.textContaining('placeholder'), findsNothing);
      expect(log.created.toSet().length, log.created.length);
    });

    group('default pacing of off-screen items', () {
      MzSliverChildDelegate slow(_CmLog log) => testIndexed(
        itemCount: 200,
        idAt: (i) => 'r$i',
        extentAt: (_) => 40,
        itemBuilder: (_, i) => _Slow(1000, _Heavy('r$i', log)),
      );

      testWidgets('slow cache-area items mount over the next frames', (
        tester,
      ) async {
        final log = _CmLog();
        await tester.pumpWidget(
          _cmHost(slow(log), placeholder: _placeholder40),
        );
        // The host is 600 px tall (rows 0-14); part of the 200 px cache area
        // below waits.
        for (var i = 0; i < 15; i++) {
          expect(find.text('real r$i'), findsOneWidget, reason: 'r$i');
        }
        expect(log.created, isNot(contains('r19')));
        var frames = 0;
        while (!log.created.contains('r19')) {
          await tester.pump();
          expect(++frames, lessThan(10));
        }
        expect(log.created.toSet().length, log.created.length);
      });

      testWidgets('a waiting item scrolled into view mounts that frame', (
        tester,
      ) async {
        final log = _CmLog();
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: SizedBox(
              height: 400,
              child: CustomScrollView(
                controller: controller,
                scrollCacheExtent: const ScrollCacheExtent.pixels(200),
                slivers: [
                  MzSliver(
                    delegate: slow(log),
                    pacing: const MzMountPacing(
                      placeholderBuilder: _placeholder40,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        expect(log.created, isNot(contains('r19')));
        controller.jumpTo(200);
        await tester.pump();
        expect(find.text('real r19'), findsOneWidget);
        expect(find.text('placeholder r19'), findsNothing);
      });
    });

    group('progressiveMounting', () {
      MzSliverChildDelegate slow(_CmLog log, int count) => testIndexed(
        itemCount: count,
        idAt: (i) => 'r$i',
        extentAt: (_) => 40,
        itemBuilder: (_, i) => _Slow(1000, _Heavy('r$i', log)),
      );
      Widget host(
        MzSliverChildDelegate data, {
        bool progressive = true,
        bool jumps = false,
        bool placeholders = true,
        ScrollController? controller,
      }) => MaterialApp(
        home: CustomScrollView(
          controller: controller,
          scrollCacheExtent: const ScrollCacheExtent.pixels(200),
          slivers: [
            MzSliver(
              delegate: data,
              pacing: MzMountPacing(
                progressiveMounting: progressive,
                progressiveJumps: jumps,
                placeholderBuilder: placeholders ? _placeholder40 : null,
              ),
            ),
          ],
        ),
      );

      testWidgets('the first frame mounts every visible row', (tester) async {
        final log = _CmLog();
        await tester.pumpWidget(host(slow(log, 200)));
        for (var i = 0; i < 15; i++) {
          expect(find.text('real r$i'), findsOneWidget, reason: 'r$i');
        }
      });

      testWidgets('many new visible rows fill in over frames, visible first', (
        tester,
      ) async {
        final log = _CmLog();
        await tester.pumpWidget(host(slow(log, 0)));
        await tester.pumpWidget(host(slow(log, 200)));
        // Over the 3 ms budget after a few 1 ms rows; the first is real.
        expect(find.text('real r0'), findsOneWidget);
        expect(find.text('placeholder r14'), findsOneWidget);
        var frames = 0;
        while (find.textContaining('placeholder').evaluate().isNotEmpty) {
          await tester.pump();
          expect(++frames, lessThan(20));
        }
        expect(frames, greaterThan(1));
        // Visible rows were all real before the cache area below them.
        expect(
          log.created.indexOf('r14'),
          lessThan(log.created.indexOf('r16')),
        );
        expect(log.created.toSet().length, log.created.length);
      });

      testWidgets('without a placeholder, paced rows wait unbuilt', (
        tester,
      ) async {
        final log = _CmLog();
        MzSliverChildDelegate bare(int count) => testIndexed(
          itemCount: count,
          idAt: (i) => 'r$i',
          extentAt: (_) => 40,
          itemBuilder: (_, i) => _Slow(1000, _Heavy('r$i', log)),
        );
        await tester.pumpWidget(host(bare(0), placeholders: false));
        await tester.pumpWidget(host(bare(200), placeholders: false));
        expect(find.text('real r0'), findsOneWidget);
        // A waiting row mounts nothing, not even its item.
        expect(find.byKey(const ValueKey('r14')), findsNothing);
        var frames = 0;
        while (find.text('real r14').evaluate().isEmpty) {
          await tester.pump();
          expect(++frames, lessThan(20));
        }
        expect(frames, greaterThan(1));
        for (var f = 0; f < 40; f++) {
          await tester.pump();
        }
        expect(find.text('real r19'), findsOneWidget);
        // Visible rows filled in before the cache area, each once.
        expect(
          log.created.indexOf('r14'),
          lessThan(log.created.indexOf('r16')),
        );
        expect(log.created.toSet().length, log.created.length);
      });

      testWidgets('a programmatic jump mounts every visible row', (
        tester,
      ) async {
        final log = _CmLog();
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(host(slow(log, 200), controller: controller));
        controller.jumpTo(4000);
        await tester.pump();
        for (var i = 100; i < 115; i++) {
          expect(find.text('real r$i'), findsOneWidget, reason: 'r$i');
        }
      });

      testWidgets('progressiveJumps paces a programmatic jump, visible first', (
        tester,
      ) async {
        final log = _CmLog();
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          host(slow(log, 200), jumps: true, controller: controller),
        );
        await tester.pumpAndSettle();
        final window = {...log.created};
        log.created.clear();
        controller.jumpTo(4000);
        await tester.pump();
        // Over the 4 ms jump budget after a few 1 ms rows; the first is real.
        expect(find.text('real r100'), findsOneWidget);
        expect(find.text('placeholder r114'), findsOneWidget);
        // The old window is parked, not unmounted all in the jump frame.
        expect(log.disposed.toSet().intersection(window), isNot(window));
        var frames = 0;
        while (find.textContaining('placeholder').evaluate().isNotEmpty) {
          await tester.pump();
          expect(++frames, lessThan(30));
        }
        expect(frames, greaterThan(1));
        // Visible rows mounted before the cache rows above and below them.
        final firstCache = log.created.indexWhere(
          (id) => id == 'r95' || id == 'r116',
        );
        expect(log.created.indexOf('r114'), lessThan(firstCache));
        expect(log.created.toSet().length, log.created.length);
        for (var f = 0; f < 30; f++) {
          await tester.pump();
        }
        expect(log.disposed.toSet(), containsAll(window));
      });

      for (final placeholder in [true, false]) {
        testWidgets('a paced jump to a revealed item mounts that item in its '
            'frame${placeholder ? '' : ', without placeholders'}', (
          tester,
        ) async {
          // The item a reveal shows (a key that moves the focus there) mounts
          // in the reveal's frame, whatever the budget: it can take the focus
          // there. The rest fill in as before.
          final log = _CmLog();
          final data = testIndexed(
            itemCount: 200,
            idAt: (i) => 'r$i',
            extentAt: (_) => 40,
            itemBuilder: (_, i) => _Slow(1000, _Heavy('r$i', log)),
          );
          final key = GlobalKey<MzSliverState>();
          await tester.pumpWidget(
            MaterialApp(
              home: CustomScrollView(
                scrollCacheExtent: const ScrollCacheExtent.pixels(200),
                slivers: [
                  MzSliver(
                    key: key,
                    delegate: data,
                    pacing: MzMountPacing(
                      progressiveMounting: true,
                      progressiveJumps: true,
                      placeholderBuilder: placeholder ? _placeholder40 : null,
                    ),
                  ),
                ],
              ),
            ),
          );
          await tester.pumpAndSettle();
          log.created.clear();
          unawaited(key.currentState!.revealIndex(199));
          await tester.pump();
          expect(find.text('real r199'), findsOneWidget);
          // Paced: the jump's other rows still fill in over the next frames,
          // from the revealed item out (the rows around it first).
          expect(log.created, isNot(contains('r190')));
          await tester.pumpAndSettle();
          expect(find.text('real r190'), findsOneWidget);
          final visible = log.created.where(
            (id) => int.parse(id.substring(1)) >= 185,
          );
          expect(visible.take(4), ['r199', 'r198', 'r197', 'r196']);
          // An item already shown as a placeholder fills in at once too.
          unawaited(key.currentState!.revealIndex(0));
          await tester.pump();
          expect(find.text('real r0'), findsOneWidget);
          await tester.pumpAndSettle();
        });
      }

      for (final placeholder in [true, false]) {
        {
          final how = placeholder ? '' : ' (without placeholders)';
          testWidgets('removing the focused item while the rows around it wait '
              'for mount pacing focuses the next one$how', (tester) async {
            // A jump showed r150 alone: the rows around it fill in over the
            // next frames. Removing r150 there lost the focus (no mounted row
            // could take it); the row that takes its place mounts and does.
            final nodes = <String, FocusNode>{};
            addTearDown(() {
              for (final node in nodes.values) {
                node.dispose();
              }
            });
            FocusNode node(String id) =>
                nodes.putIfAbsent(id, () => FocusNode(debugLabel: id));
            MzSliverChildDelegate data(List<String> ids) => testIndexed(
              itemCount: ids.length,
              idAt: (i) => ids[i],
              extentAt: (_) => 40,
              itemBuilder: (_, i) => _Slow(
                20000,
                Focus(
                  focusNode: node(ids[i]),
                  child: SizedBox(height: 40, child: Text('real ${ids[i]}')),
                ),
              ),
            );
            final key = GlobalKey<MzSliverState>();
            Widget host(MzSliverChildDelegate data) => MaterialApp(
              home: CustomScrollView(
                scrollCacheExtent: const ScrollCacheExtent.pixels(200),
                slivers: [
                  MzSliver(
                    key: key,
                    delegate: data,
                    pacing: MzMountPacing(
                      progressiveMounting: true,
                      progressiveJumps: true,
                      placeholderBuilder: placeholder
                          ? (_, i) => const SizedBox(height: 40)
                          : null,
                    ),
                  ),
                ],
              ),
            );
            var ids = [for (var i = 0; i < 200; i++) 'r$i'];
            await tester.pumpWidget(host(data(ids)));
            await tester.pumpAndSettle();
            unawaited(key.currentState!.revealIndex(150));
            await tester.pump();
            expect(find.text('real r150'), findsOneWidget);
            expect(find.text('real r151'), findsNothing);
            node('r150').requestFocus();
            await Future<void>.value();
            expect(FocusManager.instance.primaryFocus, node('r150'));

            ids = [...ids]..removeAt(150);
            await tester.pumpWidget(host(data(ids)));
            expect(FocusManager.instance.primaryFocus, node('r151'));
            expect(find.text('real r151'), findsOneWidget);
            await tester.pumpAndSettle();
            expect(FocusManager.instance.primaryFocus, node('r151'));
          });
        }
      }

      group('removing the focused item while the rows around it wait', () {
        // A jump shows r150 alone; the rows after it wait for mount pacing.
        // Rows named x* have nothing to focus. The hand-off mounts waiting
        // rows for the focus as far as the rows one layout builds: the cache
        // area's (600 px view, 200 px cache area each way, 40 px rows).
        Future<void> remove150(
          WidgetTester tester,
          String Function(int index) idsAfter, {
          bool slowRows = false,
        }) async {
          final nodes = <String, FocusNode>{};
          addTearDown(() {
            for (final node in nodes.values) {
              node.dispose();
            }
          });
          FocusNode node(String id) =>
              nodes.putIfAbsent(id, () => FocusNode(debugLabel: id));
          MzSliverChildDelegate data(List<String> ids) => testIndexed(
            itemCount: ids.length,
            idAt: (i) => ids[i],
            extentAt: (_) => 40,
            itemBuilder: (_, i) {
              final row = SizedBox(height: 40, child: Text('real ${ids[i]}'));
              if (ids[i].startsWith('x')) {
                return slowRows ? _Slow(20000, row) : row;
              }
              return _Slow(20000, Focus(focusNode: node(ids[i]), child: row));
            },
            dataVersion: Object(),
          );
          final key = GlobalKey<MzSliverState>();
          Widget host(List<String> ids) => MaterialApp(
            home: CustomScrollView(
              scrollCacheExtent: const ScrollCacheExtent.pixels(200),
              slivers: [
                MzSliver(
                  key: key,
                  delegate: data(ids),
                  pacing: const MzMountPacing(
                    progressiveMounting: true,
                    progressiveJumps: true,
                  ),
                ),
              ],
            ),
          );
          final ids = [
            for (var i = 0; i < 151; i++) 'r$i',
            for (var i = 151; i < 400; i++) idsAfter(i),
          ];
          await tester.pumpWidget(host(ids));
          await tester.pumpAndSettle();
          unawaited(key.currentState!.revealIndex(150));
          await tester.pump();
          expect(find.text('real r151'), findsNothing);
          expect(find.text('real x151'), findsNothing);
          node('r150').requestFocus();
          await Future<void>.value();
          final counters = debugMzSliverCounters = MzSliverCounters();
          addTearDown(() => debugMzSliverCounters = null);
          await tester.pumpWidget(host([...ids]..removeAt(150)));
          // Built for the focus in the data update, before the layout.
          expect(counters.rowsMounted, lessThanOrEqualTo(26));
        }

        testWidgets('passes waiting rows that take no focus', (tester) async {
          await remove150(tester, (i) => i < 154 ? 'x$i' : 'r$i');
          expect(FocusManager.instance.primaryFocus?.debugLabel, 'r154');
        });

        testWidgets('passes waiting rows that take no focus and are slow to '
            'build, and the row it reaches keeps the focus', (tester) async {
          await remove150(
            tester,
            (i) => i < 160 ? 'x$i' : 'r$i',
            slowRows: true,
          );
          expect(FocusManager.instance.primaryFocus?.debugLabel, 'r160');
          await tester.pumpAndSettle();
          expect(FocusManager.instance.primaryFocus?.debugLabel, 'r160');
          // Kept alive out of view while it holds the focus, let go after.
          final r160 = find.text('real r160', skipOffstage: false);
          expect(r160, findsOneWidget);
          FocusManager.instance.primaryFocus!.unfocus();
          await tester.pumpAndSettle();
          expect(r160, findsNothing);
        });

        testWidgets('mounts no more rows than the cache area holds', (
          tester,
        ) async {
          await remove150(tester, (i) => 'x$i');
          expect(
            FocusManager.instance.primaryFocus?.debugLabel,
            isNot(startsWith('r')),
          );
        });
      });

      testWidgets('without progressiveJumps a jump still mounts visible rows '
          'first', (tester) async {
        final log = _CmLog();
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(host(slow(log, 200), controller: controller));
        await tester.pumpAndSettle();
        log.created.clear();
        controller.jumpTo(4000);
        await tester.pump();
        expect(log.created.indexOf('r100'), 0);
      });

      testWidgets('off, a data change mounts every visible row at once', (
        tester,
      ) async {
        final log = _CmLog();
        await tester.pumpWidget(host(slow(log, 0), progressive: false));
        await tester.pumpWidget(host(slow(log, 200), progressive: false));
        for (var i = 0; i < 15; i++) {
          expect(find.text('real r$i'), findsOneWidget, reason: 'r$i');
        }
      });
    });

    group('on a slow device every visible row fills in once scrolling '
        'settles', () {
      // Rows that take far longer to build, lay out and paint than the
      // budget, so each frame admits about one; pacing as collection_view's
      // lists set it. After the scroll, only the frames the list asks for
      // run, as on a device: it must ask until every visible row is real,
      // then stop.
      const pacing = MzMountPacing(
        progressiveMounting: true,
        progressiveJumps: true,
        mountBudgetIncludesLayout: true,
      );
      const frame = Duration(milliseconds: 100);
      for (final placeholder in [false, true]) {
        for (final reuse in [false, true]) {
          for (final scroll in ['fling', 'drag', 'held drag', 'jump']) {
            final name =
                '$scroll${placeholder ? ', placeholders' : ''}'
                '${reuse ? ', row reuse' : ''}';
            testWidgets(name, (tester) async {
              final log = _CmLog();
              final controller = ScrollController();
              addTearDown(controller.dispose);
              await tester.pumpWidget(
                MaterialApp(
                  home: Align(
                    alignment: Alignment.topLeft,
                    child: SizedBox(
                      height: 400,
                      child: CustomScrollView(
                        controller: controller,
                        slivers: [
                          MzSliver(
                            pacing: pacedWith(
                              pacing,
                              placeholder
                                  ? (_, i) => const SizedBox(height: 40)
                                  : null,
                            ),
                            itemReuse: reuse ? const MzSliverItemReuse() : null,
                            delegate: testIndexed(
                              itemCount: 2000,
                              idAt: (i) => 'r$i',
                              extentAt: (_) => 40,
                              itemBuilder: (_, i) => _Slow(
                                4000,
                                _SlowBox(2000, child: _Heavy('r$i', log)),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
              switch (scroll) {
                case 'fling':
                  await tester.fling(
                    find.byType(CustomScrollView),
                    const Offset(0, -3000),
                    8000,
                  );
                  for (var i = 0; i < 20; i++) {
                    await tester.pump(frame);
                  }
                case 'drag' || 'held drag':
                  // More than a viewport a frame: the user's jumps.
                  final gesture = await tester.startGesture(
                    const Offset(100, 300),
                  );
                  for (var i = 0; i < 6; i++) {
                    await gesture.moveBy(const Offset(0, -500));
                    await tester.pump(frame);
                  }
                  if (scroll == 'drag') await gesture.up();
                case 'jump':
                  controller.jumpTo(20000);
                  await tester.pump();
              }
              var frames = 0;
              while (tester.binding.hasScheduledFrame) {
                await tester.pump(const Duration(milliseconds: 16));
                expect(++frames, lessThan(200), reason: 'the list stops');
              }
              final first = controller.offset ~/ 40;
              for (var i = first; i < first + 10; i++) {
                expect(find.text('real r$i'), findsOneWidget, reason: 'r$i');
              }
            });
          }
        }
      }
    });

    testWidgets('a budget defers extra mounts and promotes them over frames', (
      tester,
    ) async {
      final log = _CmLog();
      await tester.pumpWidget(_cmHost(_cmData(log), budget: 4));
      // First frame: only the budget builds real content, visible rows first.
      expect(log.created, ['r0', 'r1', 'r2', 'r3']);
      expect(find.text('placeholder r4'), findsOneWidget);

      var promotedFrames = 0;
      while (find.textContaining('placeholder').evaluate().isNotEmpty) {
        final before = log.created.length;
        await tester.pump();
        expect(log.created.length - before, lessThanOrEqualTo(4));
        promotedFrames++;
        expect(promotedFrames, lessThan(20));
      }
      expect(promotedFrames, greaterThan(1));
      // Each real cell was created exactly once: promotion never remounts.
      expect(log.created.toSet().length, log.created.length);
      expect(find.text('real r9'), findsOneWidget);
    });

    testWidgets('pinned headers are never deferred', (tester) async {
      final log = _CmLog();
      await tester.pumpWidget(_cmHost(_cmData(log, sections: true), budget: 1));
      expect(find.text('header 0'), findsOneWidget);
      expect(find.text('placeholder r0'), findsNothing);
      expect(log.created, ['r1']);
    });

    testWidgets('placeholders do not overwrite self-sized item heights', (
      tester,
    ) async {
      final log = _CmLog();
      await tester.pumpWidget(
        _cmHost(_cmData(log, extent: null, realHeight: 60), budget: 3),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('placeholder'), findsNothing);
      expect(tester.getTopLeft(find.text('real r1')).dy, 60);
      expect(tester.getTopLeft(find.text('real r5')).dy, 300);
    });

    testWidgets(
      'deferred items dropped or unmounted before promotion are safe',
      (tester) async {
        final log = _CmLog();
        await tester.pumpWidget(_cmHost(_cmData(log), budget: 2));
        await tester.drag(
          find.byType(CustomScrollView),
          const Offset(0, -3000),
        );
        await tester.pump();
        await tester.pumpWidget(const SizedBox());
        await tester.pump();
        expect(tester.takeException(), isNull);
      },
    );

    group('mountTimeBudget', () {
      Widget timedHost(
        Duration spin, {
        required Duration budget,
        bool wallClock = false,
        Duration layoutSpin = Duration.zero,
        bool includesLayout = false,
        double rowExtent = 40,
      }) {
        Widget cell(int i) => Builder(
          builder: (_) {
            if (wallClock) {
              final stopwatch = Stopwatch()..start();
              while (stopwatch.elapsed < spin) {}
            } else {
              FakeMountClock.spend(spin.inMicroseconds);
            }
            final row = SizedBox(height: rowExtent, child: Text('real r$i'));
            return layoutSpin == Duration.zero
                ? row
                : _SlowBox(layoutSpin.inMicroseconds, child: row);
          },
        );
        return MaterialApp(
          home: SizedBox(
            height: 400,
            child: CustomScrollView(
              scrollCacheExtent: const ScrollCacheExtent.pixels(0),
              slivers: [
                MzSliver(
                  delegate: testIndexed(
                    itemCount: 100,
                    idAt: (i) => 'r$i',
                    extentAt: (_) => rowExtent,
                    itemBuilder: (_, i) => cell(i),
                  ),
                  pacing: MzMountPacing(
                    placeholderBuilder: _placeholder40,
                    chunkedMountBudget: 10,
                    mountTimeBudget: budget,
                    mountBudgetIncludesLayout: includesLayout,
                  ),
                ),
              ],
            ),
          ),
        );
      }

      int real() => find.textContaining('real').evaluate().length;

      testWidgets('heavy cells mount one per frame', (tester) async {
        await tester.pumpWidget(
          timedHost(
            const Duration(milliseconds: 3),
            budget: const Duration(milliseconds: 4),
          ),
        );
        expect(real(), 1);
        await tester.pump();
        expect(real(), 2);
        await tester.pump();
        expect(real(), 3);
      });

      testWidgets('heavy cells mount one per frame by the wall clock', (
        tester,
      ) async {
        // Without a test clock, mounts are timed with a Stopwatch. Rows that
        // take 3 ms against a 4 ms budget mount one per frame however busy
        // the machine is.
        FakeMountClock.uninstall();
        await tester.pumpWidget(
          timedHost(
            const Duration(milliseconds: 3),
            budget: const Duration(milliseconds: 4),
            wallClock: true,
          ),
        );
        expect(real(), 1);
        await tester.pump();
        expect(real(), 2);
      });

      // Cells built at no cost, laid out and painted in 3 ms each, 20 of
      // them visible: the first frame mounts the count cap (no estimate
      // yet); the row's box times their first layout and paint, so the next
      // frame mounts one row when the budget includes layout.
      Widget slowLayoutHost({required bool includesLayout}) => timedHost(
        Duration.zero,
        budget: const Duration(milliseconds: 4),
        layoutSpin: const Duration(milliseconds: 3),
        includesLayout: includesLayout,
        rowExtent: 20,
      );

      testWidgets('cells slow to lay out and paint mount one per frame when '
          'the budget includes layout', (tester) async {
        await tester.pumpWidget(slowLayoutHost(includesLayout: true));
        expect(real(), 10);
        await tester.pump();
        expect(real(), 11);
        await tester.pump();
        expect(real(), 12);
      });

      testWidgets('cells slow to lay out fill up to the count cap when the '
          'budget counts only builds', (tester) async {
        await tester.pumpWidget(slowLayoutHost(includesLayout: false));
        expect(real(), 10);
        await tester.pump();
        expect(real(), 20);
      });

      testWidgets('cheap cells fill up to the count cap', (tester) async {
        await tester.pumpWidget(
          timedHost(Duration.zero, budget: const Duration(milliseconds: 4)),
        );
        // The count cap, not time, limits the first frame.
        expect(real(), 10);
      });
    });
  });

  group('item reuse', () {
    testWidgets('the reuse key comes from reuseKeyOf, else one group', (
      tester,
    ) async {
      Future<MzSliverElement> list(MzSliverItemReuse reuse) async {
        await tester.pumpWidget(
          testHost([
            MzSliver.builder(
              itemCount: 10,
              itemExtent: 40,
              itemReuse: reuse,
              itemBuilder: (_, i) => Text('$i'),
            ),
          ]),
        );
        return tester.element<MzSliverElement>(find.byType(RawMzSliver));
      }

      final keyed = MzSliverItemReuse(reuseKeyOf: (i) => i == 0 ? null : 'row');
      var element = await list(keyed);
      expect(element.reuseKeyAt(0), isNull);
      expect(element.reuseKeyAt(1), 'row');
      element = await list(const MzSliverItemReuse());
      expect(element.reuseKeyAt(0), element.reuseKeyAt(7));
      expect(element.reuseKeyAt(0), isNot(const Object()));
      expect(keyed, isNot(const MzSliverItemReuse()));
    });

    group('reuse off is as before', () {
      testWidgets('a far jump mounts the new rows and unmounts the old', (
        tester,
      ) async {
        final log = _IrLog();
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(_irHost(controller, _irData(log)));
        await tester.pumpAndSettle();
        expect(
          log.toString(),
          'created 13, disposed 0, repointed 0, builds 13',
        );

        log.reset();
        controller.jumpTo(20000);
        await tester.pump();
        expect(
          log.toString(),
          'created 16, disposed 13, repointed 0, builds 16',
        );
        await tester.pumpAndSettle();
        expect(
          log.toString(),
          'created 16, disposed 13, repointed 0, builds 16',
        );
        expect(find.text('r500'), findsOneWidget);
      });

      testWidgets('a progressive far jump parks the old rows', (tester) async {
        final log = _IrLog();
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          _irHost(
            controller,
            _irData(log),
            progressiveMounting: true,
            progressiveJumps: true,
          ),
        );
        await tester.pumpAndSettle();
        log.reset();
        controller.jumpTo(20000);
        await tester.pump();
        expect(
          log.toString(),
          'created 16, disposed 0, repointed 0, builds 16',
        );
        await tester.pumpAndSettle();
        expect(
          log.toString(),
          'created 16, disposed 13, repointed 0, builds 16',
        );
      });

      testWidgets('scrolling a few rows per frame mounts each new row', (
        tester,
      ) async {
        final log = _IrLog();
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(_irHost(controller, _irData(log)));
        await tester.pumpAndSettle();
        log.reset();
        for (var i = 1; i <= 40; i++) {
          controller.jumpTo(i * 60.0);
          await tester.pump();
        }
        await tester.pumpAndSettle();
        expect(
          log.toString(),
          'created 60, disposed 57, repointed 0, builds 60',
        );
      });
    });

    group('reuse on', () {
      const reuse = MzSliverItemReuse();

      // Rows that scroll take pooled rows of other items. Their content has
      // no key, so it updates in place (`Widget.canUpdate`), and the logs
      // count states given another row; keyed content mounts anew (group
      // 'keyed content').

      testWidgets('a far jump reuses the rows it drops', (tester) async {
        final log = _IrLog();
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          _irHost(controller, _irData(log, keyed: false), itemReuse: reuse),
        );
        await tester.pumpAndSettle();
        expect(
          log.toString(),
          'created 13, disposed 0, repointed 0, builds 13',
        );

        log.reset();
        controller.jumpTo(20000);
        await tester.pump();
        expect(
          log.toString(),
          'created 3, disposed 0, repointed 13, builds 16',
        );
        await tester.pumpAndSettle();
        expect(
          log.toString(),
          'created 3, disposed 0, repointed 13, builds 16',
        );
        expect(find.text('r500'), findsOneWidget);
        expect(find.text('r0', skipOffstage: false), findsNothing);
        expect(log.kindChanged, 0);
      });

      testWidgets('a progressive far jump reuses the rows it drops', (
        tester,
      ) async {
        final log = _IrLog();
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          _irHost(
            controller,
            _irData(log, keyed: false),
            progressiveMounting: true,
            progressiveJumps: true,
            itemReuse: reuse,
          ),
        );
        await tester.pumpAndSettle();
        log.reset();
        controller.jumpTo(20000);
        await tester.pump();
        expect(
          log.toString(),
          'created 3, disposed 0, repointed 13, builds 16',
        );
        await tester.pumpAndSettle();
        expect(
          log.toString(),
          'created 3, disposed 0, repointed 13, builds 16',
        );
        expect(find.text('r500'), findsOneWidget);
      });

      testWidgets(
        'scrolling a few rows per frame reuses each row that leaves',
        (tester) async {
          final log = _IrLog();
          final controller = ScrollController();
          addTearDown(controller.dispose);
          await tester.pumpWidget(
            _irHost(controller, _irData(log, keyed: false), itemReuse: reuse),
          );
          await tester.pumpAndSettle();
          log.reset();
          for (var i = 1; i <= 40; i++) {
            controller.jumpTo(i * 60.0);
            await tester.pump();
          }
          await tester.pumpAndSettle();
          expect(
            log.toString(),
            'created 3, disposed 0, repointed 57, builds 60',
          );
          expect(find.text('r60'), findsOneWidget);
        },
      );

      testWidgets('a fling reuses rows', (tester) async {
        final counts = <String>[];
        for (final itemReuse in [null, reuse]) {
          final log = _IrLog();
          final controller = ScrollController();
          await tester.pumpWidget(
            _irHost(
              controller,
              _irData(log, keyed: false),
              itemReuse: itemReuse,
            ),
          );
          await tester.pumpAndSettle();
          log.reset();
          await tester.fling(
            find.byType(CustomScrollView),
            const Offset(0, -2000),
            4000,
          );
          await tester.pumpAndSettle();
          counts.add('$log');
          await tester.pumpWidget(const SizedBox());
          controller.dispose();
        }
        // The same rows build; with reuse, all but the window's growth reuse
        // a row that left.
        expect(counts, [
          'created 104, disposed 101, repointed 0, builds 104',
          'created 3, disposed 0, repointed 101, builds 104',
        ]);
      });

      testWidgets('only rows of one reuse key reuse each other', (
        tester,
      ) async {
        final log = _IrLog();
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          _irHost(
            controller,
            _irData(
              log,
              builder: (i) => _IrRow(i, log, kind: i.isEven ? 'even' : 'odd'),
              keyed: false,
            ),
            itemReuse: MzSliverItemReuse(
              reuseKeyOf: (i) => i.isEven ? 'even' : 'odd',
            ),
          ),
        );
        await tester.pumpAndSettle();
        log.reset();
        controller.jumpTo(20000);
        await tester.pumpAndSettle();
        expect(log.kindChanged, 0);
        // 7 even and 6 odd rows left; 8 of each came.
        expect(
          log.toString(),
          'created 3, disposed 0, repointed 13, builds 16',
        );
        expect(find.text('r501'), findsOneWidget);
      });

      testWidgets('rows without a reuse key mount and unmount as before', (
        tester,
      ) async {
        final log = _IrLog();
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          _irHost(
            controller,
            _irData(log, keyed: false),
            itemReuse: MzSliverItemReuse(
              reuseKeyOf: (i) => i.isEven ? 'even' : null,
            ),
          ),
        );
        await tester.pumpAndSettle();
        log.reset();
        controller.jumpTo(20000);
        await tester.pumpAndSettle();
        // The 7 even rows that left are reused; the 6 odd ones unmount, and
        // the 8 odd and 1 more even row that came mount.
        expect(log.toString(), 'created 9, disposed 6, repointed 7, builds 16');
      });

      testWidgets('a row given another row builds that row fresh', (
        tester,
      ) async {
        // Every item has one revision: a row reused for another id must not
        // show the content it built for its last one.
        final log = _IrLog();
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          _irHost(
            controller,
            _irData(log, revisionAt: (_) => 0),
            itemReuse: reuse,
          ),
        );
        await tester.pumpAndSettle();
        controller.jumpTo(20000);
        await tester.pumpAndSettle();
        for (var i = 500; i < 510; i++) {
          expect(find.text('r$i'), findsOneWidget);
        }
        expect(find.text('r0', skipOffstage: false), findsNothing);
      });

      testWidgets('a row holding the focus is not reused', (tester) async {
        final log = _IrLog();
        final controller = ScrollController();
        addTearDown(controller.dispose);
        final node = FocusNode();
        addTearDown(node.dispose);
        await tester.pumpWidget(
          _irHost(
            controller,
            _irData(
              log,
              builder: (i) => i == 2
                  ? Focus(focusNode: node, child: _IrRow(i, log))
                  : _IrRow(i, log),
              keyed: false,
            ),
            itemReuse: reuse,
          ),
        );
        await tester.pumpAndSettle();
        node.requestFocus();
        await tester.pump();
        expect(node.hasFocus, isTrue);
        log.reset();
        controller.jumpTo(20000);
        await tester.pumpAndSettle();
        expect(node.hasFocus, isFalse);
        expect(
          log.toString(),
          'created 4, disposed 1, repointed 12, builds 16',
        );
      });

      testWidgets('removing the focused row keeps the list working', (
        tester,
      ) async {
        final log = _IrLog();
        final controller = ScrollController();
        addTearDown(controller.dispose);
        final node = FocusNode();
        addTearDown(node.dispose);
        Widget row(int i) => i == 2
            ? Focus(focusNode: node, child: _IrRow(i, log))
            : _IrRow(i, log);
        await tester.pumpWidget(
          _irHost(
            controller,
            _irData(log, count: 20, builder: row),
            itemReuse: reuse,
          ),
        );
        await tester.pumpAndSettle();
        node.requestFocus();
        await tester.pump();
        expect(node.hasFocus, isTrue);
        // Row 2 leaves: the rows after it move up one.
        await tester.pumpWidget(
          _irHost(
            controller,
            _irData(
              log,
              count: 19,
              builder: (i) => row(i < 2 ? i : i + 1),
              rowAt: (i) => i < 2 ? i : i + 1,
              version: 1,
            ),
            itemReuse: reuse,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(node.hasFocus, isFalse);
        expect(find.text('r3'), findsOneWidget);
      });

      testWidgets('the row the focus moves to from a removed row, out of '
          'the cache area, leaves no node without geometry', (tester) async {
        await _focusPastCacheArea(tester, itemReuse: reuse);
      });

      testWidgets('a row kept alive is not reused', (tester) async {
        final log = _IrLog();
        var keptDisposed = 0;
        final controller = ScrollController();
        addTearDown(controller.dispose);
        MzSliverChildDelegate data({required bool withKept}) => testIndexed(
          itemCount: 10000,
          idAt: (i) => i == 1 && !withKept ? 'gone' : 'r$i',
          extentAt: (_) => _irExtent,
          itemBuilder: (_, i) => i == 1 && withKept
              ? _KeptAlive(onDispose: () => keptDisposed++)
              : _IrRow(i, log),
          dataVersion: withKept ? 0 : 1,
        );
        await tester.pumpWidget(
          _irHost(controller, data(withKept: true), itemReuse: reuse),
        );
        await tester.pumpAndSettle();
        log.reset();
        final counters = _count();
        controller.jumpTo(20000);
        await tester.pumpAndSettle();
        // The kept row stays mounted: 12 rows left and were reused. Their
        // content is keyed by row id, so it mounts anew in them.
        expect(find.text('kept', skipOffstage: false), findsOneWidget);
        expect(counters.rowsReused, 12);
        expect(
          log.toString(),
          'created 16, disposed 12, repointed 0, builds 16',
        );

        // New data drops the kept row: it unmounts, it is not pooled.
        await tester.pumpWidget(
          _irHost(controller, data(withKept: false), itemReuse: reuse),
        );
        await tester.pumpAndSettle();
        expect(keptDisposed, 1);
        expect(_listProperty(tester, 'pooled items'), 0);
      });

      testWidgets('a reused row has the semantic index of its new item', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        final log = _IrLog();
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          _irHost(controller, _irData(log, keyed: false), itemReuse: reuse),
        );
        await tester.pumpAndSettle();
        controller.jumpTo(20000);
        await tester.pumpAndSettle();
        expect(log.repointed, 13);
        for (final i in [500, 505, 509]) {
          var node = tester.getSemantics(find.text('r$i'));
          while (node.indexInParent == null && node.parent != null) {
            node = node.parent!;
          }
          expect(node.indexInParent, i);
        }
        handle.dispose();
      });

      testWidgets('a reused row reorders as its new item', (tester) async {
        final handle = tester.ensureSemantics();
        final log = _IrLog();
        final controller = ScrollController();
        addTearDown(controller.dispose);
        final moves = <(int, int)>[];
        await tester.pumpWidget(
          _irHost(
            controller,
            _irData(log, keyed: false),
            itemReuse: reuse,
            reorder: MzReorderConfig(
              onReorder: itemMoves((from, to) => moves.add((from, to))),
            ),
          ),
        );
        await tester.pumpAndSettle();
        controller.jumpTo(20000);
        await tester.pumpAndSettle();
        expect(log.repointed, 13);
        _performMove(tester, 'r505', 'Move up');
        await tester.pumpAndSettle();
        expect(moves, [(505, 504)]);
        handle.dispose();
      });

      testWidgets('pinned headers are never reused', (tester) async {
        final log = _IrLog();
        final headers = _IrLog();
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          _irHost(
            controller,
            testIndexed(
              itemCount: 10000,
              idAt: (i) => i % 20 == 0 ? 'h$i' : 'r$i',
              kindAt: (i) =>
                  i % 20 == 0 ? TestRowKind.header : TestRowKind.item,
              sectionIdAt: (i) => i % 20 == 0 ? null : 'h${i - i % 20}',
              extentAt: (_) => _irExtent,
              itemBuilder: (_, i) => i % 20 == 0
                  ? _IrRow(i, headers, kind: 'header')
                  : _IrRow(i, log),
              keyed: false,
            ),
            itemReuse: reuse,
          ),
        );
        await tester.pumpAndSettle();
        log.reset();
        headers.reset();
        controller.jumpTo(20000);
        await tester.pumpAndSettle();
        expect(headers.repointed, 0);
        expect(headers.kindChanged + log.kindChanged, 0);
        expect(log.repointed, greaterThan(0));
        expect(find.text('r500'), findsOneWidget);
      });

      group('keyed content', () {
        // A reused row gives its content element the new row's widget as
        // `Element.updateChild` does: content keyed by another row id
        // (`KeyedSubtree(key: ValueKey(id))`, as each row here) mounts anew
        // inside the kept wrappers (`Widget.canUpdate`).
        Set<Element> rowElements(WidgetTester tester) => find
            .byWidgetPredicate((w) => '${w.runtimeType}' == 'MzItemRow')
            .evaluate()
            .toSet();

        testWidgets('a far jump keeps the rows it drops and mounts the new '
            'content in them', (tester) async {
          final log = _IrLog();
          final controller = ScrollController();
          addTearDown(controller.dispose);
          await tester.pumpWidget(
            _irHost(controller, _irData(log), itemReuse: reuse),
          );
          await tester.pumpAndSettle();
          final before = rowElements(tester);
          expect(before, hasLength(13));
          log.reset();
          final counters = _count();
          controller.jumpTo(20000);
          await tester.pumpAndSettle();
          // 13 rows reused, 3 more mounted; every row's content is new.
          expect(rowElements(tester).intersection(before), hasLength(13));
          expect(counters.rowsReused, 13);
          expect(counters.rowsMounted, 16);
          expect(counters.rowsUnmounted, 13);
          expect(
            log.toString(),
            'created 16, disposed 13, repointed 0, builds 16',
          );
          expect(find.text('r500'), findsOneWidget);
          expect(find.text('r0', skipOffstage: false), findsNothing);
        });
      });

      testWidgets('placeholders are never reused, nor take a pooled row', (
        tester,
      ) async {
        final log = _IrLog();
        final controller = ScrollController();
        addTearDown(controller.dispose);
        var placeholders = 0;
        await tester.pumpWidget(
          _irHost(
            controller,
            _irData(log),
            placeholderBuilder: (_, i) {
              placeholders++;
              return SizedBox(height: _irExtent, child: Text('p$i'));
            },
            chunkedMountBudget: 4,
            itemReuse: reuse,
          ),
        );
        await tester.pumpAndSettle();
        log.reset();
        controller.jumpTo(20000);
        await tester.pumpAndSettle();
        expect(log.kindChanged, 0);
        for (var i = 500; i < 510; i++) {
          expect(find.text('r$i'), findsOneWidget);
          expect(find.text('p$i'), findsNothing);
        }
        expect(placeholders, greaterThan(0));
        // Rows that mounted as placeholders built their content in their
        // own element; only real rows reuse one.
        expect(log.created + log.repointed, 16);
      });

      group('the pool', () {
        Future<_IrLog> pool(
          WidgetTester tester,
          MzSliverItemReuse reuse,
          ScrollController controller,
        ) async {
          final log = _IrLog();
          await tester.pumpWidget(
            _irHost(controller, _irData(log), itemReuse: reuse),
          );
          await tester.pumpAndSettle();
          // New data with 3 rows (which build again): the 10 others leave.
          await tester.pumpWidget(
            _irHost(
              controller,
              _irData(log, count: 3, version: 1),
              itemReuse: reuse,
            ),
          );
          await tester.pumpAndSettle();
          return log;
        }

        testWidgets('keeps the rows that leave, up to the mounted rows', (
          tester,
        ) async {
          final controller = ScrollController();
          addTearDown(controller.dispose);
          final log = await pool(tester, reuse, controller);
          expect(
            log.toString(),
            'created 13, disposed 0, repointed 0, builds 16',
          );
          expect(_listProperty(tester, 'pooled items'), 10);
          log.reset();
          final counters = _count();
          await tester.pumpWidget(
            _irHost(
              controller,
              _irData(log, rowAt: _newRows, version: 2),
              itemReuse: reuse,
            ),
          );
          await tester.pumpAndSettle();
          // The 10 pooled rows are reused; the new rows' content is keyed
          // by their new ids, so it mounts anew in them.
          expect(counters.rowsReused, 10);
          expect(
            log.toString(),
            'created 10, disposed 10, repointed 0, builds 13',
          );
          expect(_listProperty(tester, 'pooled items'), 0);
          expect(find.text('r1003'), findsOneWidget);
        });

        testWidgets('keeps at most maxPooled rows', (tester) async {
          const bounded = MzSliverItemReuse(maxPooled: 4);
          final controller = ScrollController();
          addTearDown(controller.dispose);
          final log = await pool(tester, bounded, controller);
          expect(
            log.toString(),
            'created 13, disposed 6, repointed 0, builds 16',
          );
          expect(_listProperty(tester, 'pooled items'), 4);
          log.reset();
          final counters = _count();
          await tester.pumpWidget(
            _irHost(
              controller,
              _irData(log, rowAt: _newRows, version: 2),
              itemReuse: bounded,
            ),
          );
          await tester.pumpAndSettle();
          expect(counters.rowsReused, 4);
          expect(
            log.toString(),
            'created 10, disposed 4, repointed 0, builds 13',
          );
        });

        testWidgets('with maxPooled 0 keeps nothing', (tester) async {
          const none = MzSliverItemReuse(maxPooled: 0);
          final controller = ScrollController();
          addTearDown(controller.dispose);
          final log = await pool(tester, none, controller);
          expect(
            log.toString(),
            'created 13, disposed 10, repointed 0, builds 16',
          );
          expect(_listProperty(tester, 'pooled items'), 0);
        });

        testWidgets('Tab never focuses a pooled row', (tester) async {
          final controller = ScrollController();
          addTearDown(controller.dispose);
          final log = _IrLog();
          Widget focusable(int i) =>
              Focus(debugLabel: 'r$i', child: _IrRow(i, log));
          await tester.pumpWidget(
            _irHost(
              controller,
              _irData(log, builder: focusable),
              itemReuse: reuse,
            ),
          );
          await tester.pumpAndSettle();
          // New data with 3 rows: the 10 others leave and are pooled.
          await tester.pumpWidget(
            _irHost(
              controller,
              _irData(log, count: 3, builder: focusable, version: 1),
              itemReuse: reuse,
            ),
          );
          await tester.pumpAndSettle();
          expect(_listProperty(tester, 'pooled items'), 10);
          final visited = <String?>[];
          for (var i = 0; i < 6; i++) {
            await tester.sendKeyEvent(LogicalKeyboardKey.tab);
            await tester.pump();
            visited.add(FocusManager.instance.primaryFocus?.debugLabel);
          }
          expect(visited, ['r0', 'r1', 'r2', 'r0', 'r1', 'r2']);
        });

        testWidgets('pooled rows follow an inherited change', (tester) async {
          final controller = ScrollController();
          addTearDown(controller.dispose);
          final log = await pool(tester, reuse, controller);
          await tester.pumpWidget(
            _irHost(
              controller,
              _irData(log, count: 3, version: 1),
              itemReuse: reuse,
              fontSize: _bigFont,
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('r0 big'), findsOneWidget);
          log.reset();
          final counters = _count();
          await tester.pumpWidget(
            _irHost(
              controller,
              _irData(log, rowAt: _newRows, version: 2),
              itemReuse: reuse,
              fontSize: _bigFont,
            ),
          );
          await tester.pumpAndSettle();
          expect(counters.rowsReused, 10);
          expect(find.text('r1005 big'), findsOneWidget);
          expect(find.text('r1005'), findsNothing);
        });

        testWidgets('pooled rows that size themselves follow inherited '
            'changes, again and again', (tester) async {
          // Rows whose text sizes them: a change below a pooled row marks
          // the list for layout, which does not lay out pooled rows. The
          // next change used to fail Flutter's relayout boundary check (with
          // no shown row marking the list first).
          final controller = ScrollController();
          addTearDown(controller.dispose);
          final log = _IrLog();
          // The first rows, which stay, do not follow the change.
          Widget measuredRow(int i) => Padding(
            padding: const EdgeInsets.all(4),
            child: i < 3
                ? Text('r$i', style: const TextStyle(fontSize: 14))
                : Builder(
                    builder: (context) {
                      final size = DefaultTextStyle.of(context).style.fontSize!;
                      return Text('r$i ${size.round()}');
                    },
                  ),
          );
          // The text size changes without rebuilding the list.
          final size = ValueNotifier<double>(14);
          addTearDown(size.dispose);
          Widget list({int count = 10000, int version = 0}) => MaterialApp(
            home: ValueListenableBuilder<double>(
              valueListenable: size,
              builder: (context, size, child) => DefaultTextStyle(
                style: TextStyle(fontSize: size),
                child: child!,
              ),
              child: Center(
                child: SizedBox(
                  height: 400,
                  child: CustomScrollView(
                    controller: controller,
                    scrollCacheExtent: const ScrollCacheExtent.pixels(100),
                    slivers: [
                      MzSliver(
                        delegate: _irData(
                          log,
                          count: count,
                          measured: true,
                          builder: measuredRow,
                          version: version,
                        ),
                        itemReuse: reuse,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
          await tester.pumpWidget(list());
          await tester.pumpAndSettle();
          // Rows leave; the rows shown do not mark the list for layout
          // first.
          await tester.pumpWidget(list(count: 3, version: 1));
          await tester.pumpAndSettle();
          expect(_listProperty(tester, 'pooled items'), greaterThan(0));
          for (final next in [_bigFont, 14.0, _bigFont]) {
            size.value = next;
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
          }
          await tester.pumpWidget(list(version: 2));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.text('r5 30'), findsOneWidget);
        });

        testWidgets('rows pooled in the layout an inherited change marks '
            'them in follow the next change', (tester) async {
          // A text size change marks the rows below, and a scroll in the
          // same frame drops them into the pool during the list's layout,
          // before the list lays them out. They stayed marked, and the next
          // change (marking no shown row first) failed Flutter's relayout
          // boundary check.
          final controller = ScrollController();
          addTearDown(controller.dispose);
          final log = _IrLog();
          // Rows 22 px tall; from row 109 on, they follow the text size.
          Widget measuredRow(int i) => Padding(
            padding: const EdgeInsets.all(4),
            child: i < 109
                ? Text('r$i', style: const TextStyle(fontSize: 14, height: 1))
                : Builder(
                    builder: (context) {
                      final size = DefaultTextStyle.of(context).style.fontSize!;
                      return Text('r$i ${size.round()}');
                    },
                  ),
          );
          final size = ValueNotifier<double>(14);
          addTearDown(size.dispose);
          await tester.pumpWidget(
            MaterialApp(
              home: ValueListenableBuilder<double>(
                valueListenable: size,
                builder: (context, size, child) => DefaultTextStyle(
                  style: TextStyle(fontSize: size, height: 1),
                  child: child!,
                ),
                child: Center(
                  child: SizedBox(
                    height: 400,
                    child: CustomScrollView(
                      controller: controller,
                      scrollCacheExtent: const ScrollCacheExtent.pixels(0),
                      slivers: [
                        MzSliver(
                          delegate: _irData(
                            log,
                            measured: true,
                            builder: measuredRow,
                          ),
                          // Room for every row that leaves; no row takes
                          // another's place.
                          itemReuse: MzSliverItemReuse(
                            maxPooled: 1000,
                            reuseKeyOf: (i) => i,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          controller.jumpTo(2200);
          await tester.pumpAndSettle();
          expect(find.text('r118 14'), findsOneWidget);
          // Up ten rows as the text grows: rows 109 to 118 leave.
          size.value = _bigFont;
          controller.jumpTo(1980);
          await tester.pump();
          expect(tester.takeException(), isNull);
          expect(find.text('r118 30', skipOffstage: false), findsOneWidget);
          for (final next in [14.0, _bigFont, 14.0]) {
            size.value = next;
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
          }
          controller.jumpTo(2200);
          await tester.pumpAndSettle();
          expect(find.text('r118 14'), findsOneWidget);
        });

        testWidgets('turning reuse off releases the pool', (tester) async {
          final controller = ScrollController();
          addTearDown(controller.dispose);
          final log = await pool(tester, reuse, controller);
          log.reset();
          await tester.pumpWidget(
            _irHost(controller, _irData(log, count: 3, version: 1)),
          );
          await tester.pumpAndSettle();
          // The 3 mounted rows remount with their new wrappers; the 10
          // pooled ones unmount.
          expect(
            log.toString(),
            'created 3, disposed 13, repointed 0, builds 3',
          );
          expect(_listProperty(tester, 'pooled items'), null);
          expect(_listProperty(tester, 'parked items'), 0);
        });

        testWidgets('without pacing, turning reuse off releases the pool in '
            'the frame of the change, as a SliverList drops its children', (
          tester,
        ) async {
          final controller = ScrollController();
          addTearDown(controller.dispose);
          final log = _IrLog();
          await tester.pumpWidget(
            _irHost(controller, _irData(log), itemReuse: reuse, paced: false),
          );
          await tester.pumpWidget(
            _irHost(
              controller,
              _irData(log, count: 3, version: 1),
              itemReuse: reuse,
              paced: false,
            ),
          );
          expect(_listProperty(tester, 'pooled items'), 10);
          log.reset();
          // One frame: no later frame releases anything.
          await tester.pumpWidget(
            _irHost(
              controller,
              _irData(log, count: 3, version: 1),
              paced: false,
            ),
          );
          expect(
            log.toString(),
            'created 3, disposed 13, repointed 0, builds 3',
          );
          expect(_listProperty(tester, 'parked items'), 0);
          expect(tester.binding.hasScheduledFrame, isFalse);
        });

        testWidgets('a pooled row scrolling back takes its own element', (
          tester,
        ) async {
          final controller = ScrollController();
          addTearDown(controller.dispose);
          final log = await pool(tester, reuse, controller);
          log.reset();
          // The same ids again: each row takes back its own pooled element.
          await tester.pumpWidget(
            _irHost(controller, _irData(log, version: 2), itemReuse: reuse),
          );
          await tester.pumpAndSettle();
          expect(
            log.toString(),
            'created 0, disposed 0, repointed 0, builds 13',
          );
        });
      });
    });

    group('user scrolling', () {
      // The pacing collection_view gives its lists, with rows that take
      // 1.5 ms to mount, as rich rows do in a browser: after a jump the user
      // makes, the rows fill in one per frame.
      const pacing = MzMountPacing(
        progressiveMounting: true,
        progressiveJumps: true,
        mountBudgetIncludesLayout: true,
      );

      /// Counts what the list did in the last [steady] of [frames] frames of
      /// a user drag that [step] moves (to the offset it returns, or not at
      /// all for null) each frame, then [end] (a fling) if given.
      Future<MzSliverCounters> userScroll(
        WidgetTester tester, {
        required MzSliverItemReuse? reuse,
        required double? Function(int frame) step,
        bool placeholders = false,
        int frames = 80,
        int steady = 40,
        double flingVelocity = 0,
      }) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: Center(
              child: SizedBox(
                height: 400,
                child: CustomScrollView(
                  controller: controller,
                  scrollCacheExtent: const ScrollCacheExtent.pixels(100),
                  slivers: [
                    MzSliver(
                      delegate: testIndexed(
                        itemCount: 10000,
                        idAt: (i) => 'r$i',
                        extentAt: (_) => _irExtent,
                        itemBuilder: (_, i) => _SlowRow(i),
                        // Unkeyed: the content updates in place in a reused
                        // row (keyed content mounts anew, `Widget.canUpdate`).
                        keyed: false,
                      ),
                      pacing: placeholders
                          ? MzMountPacing(
                              progressiveMounting: pacing.progressiveMounting,
                              progressiveJumps: pacing.progressiveJumps,
                              mountBudgetIncludesLayout:
                                  pacing.mountBudgetIncludesLayout,
                              placeholderBuilder: (_, i) =>
                                  const SizedBox(height: _irExtent),
                            )
                          : pacing,
                      itemReuse: reuse,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final counters = debugMzSliverCounters = MzSliverCounters();
        addTearDown(() => debugMzSliverCounters = null);
        final position = controller.position;
        Drag? drag;
        for (var i = 0; i < frames; i++) {
          if (i == frames - steady) counters.reset();
          if (step(i) case final target?) {
            drag ??= position.drag(DragStartDetails(), () => drag = null);
            final delta = target - position.pixels;
            drag!.update(
              DragUpdateDetails(
                globalPosition: Offset.zero,
                delta: Offset(0, -delta),
                primaryDelta: -delta,
              ),
            );
          } else if (flingVelocity != 0 && drag != null) {
            drag!.end(
              DragEndDetails(
                velocity: Velocity(pixelsPerSecond: Offset(0, -flingVelocity)),
                primaryVelocity: -flingVelocity,
              ),
            );
          }
          await tester.pump(const Duration(milliseconds: 8));
          _expectRowsInPlace(tester, position);
        }
        final result = MzSliverCounters()
          ..rowsBuilt = counters.rowsBuilt
          ..rowsMounted = counters.rowsMounted
          ..rowsReused = counters.rowsReused
          ..rowsUnmounted = counters.rowsUnmounted;
        drag?.end(DragEndDetails(primaryVelocity: 0));
        await tester.pumpAndSettle();
        _expectRowsInPlace(tester, position);
        // Every row on screen shows its content.
        final first = position.pixels ~/ _irExtent;
        for (var i = first; i < first + 400 ~/ _irExtent; i++) {
          expect(find.text('r$i'), findsOneWidget);
        }
        return result;
      }

      // A drag that starts with a jump (as after a scrollbar drag), then
      // moves 60 px (1.5 rows) a frame.
      double drag(int frame) => 2000 + frame * 60.0;

      // A scrollbar thumb drag: a new spot every 4 frames.
      double? thumb(int frame) =>
          frame % 4 == 0 ? (frame * 7919 % 9000) * _irExtent : null;

      /// Scrolls with [step] with reuse on and off: with reuse, every row
      /// that fills in takes a row that left; pacing builds the same rows.
      Future<void> expectReuse(
        WidgetTester tester,
        double? Function(int frame) step, {
        required bool placeholders,
        double flingVelocity = 0,
      }) async {
        final on = await userScroll(
          tester,
          reuse: const MzSliverItemReuse(),
          step: step,
          placeholders: placeholders,
          flingVelocity: flingVelocity,
        );
        final off = await userScroll(
          tester,
          reuse: null,
          step: step,
          placeholders: placeholders,
          flingVelocity: flingVelocity,
        );
        expect(off.rowsBuilt, greaterThan(15));
        expect(off.rowsMounted, off.rowsBuilt);
        expect(on.rowsBuilt, off.rowsBuilt);
        expect(on.rowsReused, on.rowsBuilt);
        expect(on.rowsMounted, 0);
        expect(on.rowsUnmounted, 0);
      }

      for (final placeholders in [false, true]) {
        final rows = placeholders ? 'rows with placeholders' : 'rows';
        testWidgets('a drag after a jump reuses $rows', (tester) async {
          await expectReuse(tester, drag, placeholders: placeholders);
        });

        testWidgets('a fling after a jump reuses $rows', (tester) async {
          await expectReuse(
            tester,
            (frame) => frame == 0 ? 2000 : null,
            placeholders: placeholders,
            flingVelocity: 6000,
          );
        });

        testWidgets('a thumb drag fills in $rows from the pool', (
          tester,
        ) async {
          await expectReuse(tester, thumb, placeholders: placeholders);
        });
      }
    });

    testWidgets('reuse off creates no pool', (tester) async {
      final log = _IrLog();
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(_irHost(controller, _irData(log)));
      await tester.pumpAndSettle();
      expect(_listProperty(tester, 'pooled items'), null);
    });

    testWidgets('an arrow key that mounts a row from the pool passes over '
        'what that row drops', (tester) async {
      // Up from r3 mounts r2 from the pool, in a row that showed another
      // item: what that row held leaves the tree at the end of the frame,
      // its focus nodes still in the focus tree until then.
      final nodes = <String, FocusNode>{};
      FocusNode node(String id) =>
          nodes.putIfAbsent(id, () => FocusNode(debugLabel: id));
      addTearDown(() {
        for (final node in nodes.values) {
          node.dispose();
        }
      });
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
                  itemReuse: const MzSliverItemReuse(),
                  delegate: testIndexed(
                    itemCount: 60,
                    idAt: (i) => 'r$i',
                    itemBuilder: (_, i) => Focus(
                      focusNode: node('r$i'),
                      child: SizedBox(
                        // Short rows from r10: more rows than r3 to r8 need.
                        height: i < 10 ? 100 : 24,
                        child: Align(
                          alignment: Alignment.topLeft,
                          child: KeyedSubtree(
                            key: ValueKey('r$i'),
                            child: Focus(
                              focusNode: node('r$i.in'),
                              child: const SizedBox(height: 20),
                            ),
                          ),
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
      // Far enough that no row laid out there reaches back into 300 to 900:
      // the jump back lands at 300, r3 at the top. (A jump to 1100 left
      // r11 to r15 in the new window; kept, they anchor the layout as
      // RenderSliverList's first child does, rows 5 to 10 measure taller
      // than their estimate, and the view settles at 530, r3 parked. The
      // test relied on estimate anchoring there.) The jump pools r2's row
      // and gives it to another item: r2's node leaves the tree with its
      // ancestors, the pooled row among them, still cached by Flutter, and
      // must take the focus again once r2 comes back.
      controller.jumpTo(1600);
      await tester.pumpAndSettle();
      controller.jumpTo(300);
      await tester.pumpAndSettle();
      node('r3').requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(FocusManager.instance.primaryFocus, node('r2'));
    });
  });

  group('reorder reuse', () {
    late List<_RrRow> rows;
    var version = 0;

    MzSliverChildDelegate source() {
      final current = [...rows];
      return testIndexed(
        itemCount: current.length,
        idAt: (i) => current[i].id,
        extentAt: (_) => 40,
        itemBuilder: (_, i) => Text('${current[i].id} r${current[i].revision}'),
        revisionAt: (i) => current[i].revision,
        dataVersion: version++,
      );
    }

    setUp(() {
      rows = [for (var i = 0; i < 1000; i++) _RrRow('row$i')];
    });

    /// Element rebuilds when the list gets new data with one row changed.
    Future<int> rebuildsForNewData(
      WidgetTester tester, {
      MzReorderConfig? reorder,
    }) async {
      await tester.pumpWidget(_rrHost(source(), reorder: reorder));
      await tester.pumpAndSettle();
      var rebuilds = 0;
      debugOnRebuildDirtyWidget = (_, _) => rebuilds++;
      addTearDown(() => debugOnRebuildDirtyWidget = null);
      rows[2].revision++;
      await tester.pumpWidget(_rrHost(source(), reorder: reorder));
      debugOnRebuildDirtyWidget = null;
      expect(find.text('row2 r${rows[2].revision}'), findsOneWidget);
      expect(find.text('row3 r0'), findsOneWidget);
      return rebuilds;
    }

    for (final semantics in [true, false]) {
      testWidgets(
        'new data rebuilds the rows of a reorderable list as of a plain one '
        '(semantics ${semantics ? 'on' : 'off'})',
        (tester) async {
          // Reorder off, with the same wrappers.
          final plain = await rebuildsForNewData(
            tester,
            reorder: MzReorderConfig(enabled: false, onReorder: (_) {}),
          );
          final reorderable = await rebuildsForNewData(
            tester,
            reorder: MzReorderConfig(onReorder: (_) {}),
          );
          expect(reorderable, plain);
        },
        semanticsEnabled: semantics,
      );
    }

    testWidgets('a kept row gets the move actions new data gives it', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      rows = [for (var i = 0; i < 4; i++) _RrRow('row$i')];
      final reorder = MzReorderConfig(onReorder: (_) {});
      await tester.pumpWidget(_rrHost(source(), reorder: reorder));
      expect(_actionsOf(tester, 'row3 r0'), {'Move up', 'Move to the start'});

      // A new last row: row3, kept as built, can now move down.
      rows.add(_RrRow('row4'));
      await tester.pumpWidget(_rrHost(source(), reorder: reorder));
      expect(_actionsOf(tester, 'row3 r0'), {
        'Move up',
        'Move to the start',
        'Move down',
        'Move to the end',
      });
      handle.dispose();
    });

    testWidgets('new data that moves the draggable bounds updates the rows in '
        'its frame and rebuilds none after it', (tester) async {
      final handle = tester.ensureSemantics();
      rows = [for (var i = 0; i < 6; i++) _RrRow('row$i')];
      final locked = {'row0'};
      final reorder = MzReorderConfig(
        canDrag: (i) => !locked.contains(rows[i].id),
        onReorder: (_) {},
      );
      await tester.pumpWidget(_rrHost(source(), reorder: reorder));
      expect(_actionsOf(tester, 'row1 r0'), {'Move down', 'Move to the end'});

      // row0 unlocks (and rebuilds): row1, kept as built, can move up now.
      locked.clear();
      rows[0].revision++;
      await tester.pumpWidget(_rrHost(source(), reorder: reorder));
      expect(_actionsOf(tester, 'row1 r0'), {
        'Move up',
        'Move to the start',
        'Move down',
        'Move to the end',
      });
      var rebuilds = 0;
      debugOnRebuildDirtyWidget = (element, _) {
        if (element.widget is MzReorderableItem) rebuilds++;
      };
      addTearDown(() => debugOnRebuildDirtyWidget = null);
      await tester.pump();
      debugOnRebuildDirtyWidget = null;
      expect(rebuilds, 0);
      handle.dispose();
    });
  });

  group('reuse identity', () {
    final keys = <String, GlobalKey<_CellState>>{};
    GlobalKey<_CellState> keyOf(String id) =>
        keys.putIfAbsent(id, () => GlobalKey<_CellState>(debugLabel: id));
    setUp(keys.clear);

    _CellState? stateOf(String id) => keys[id]?.currentState;

    MzSliverChildDelegate data(List<String> ids) => testIndexed(
      itemCount: ids.length,
      idAt: (i) => ids[i],
      extentAt: (_) => _riExtent,
      itemBuilder: (_, i) => _Cell(ids[i], key: keyOf(ids[i])),
      dataVersion: Object(),
    );

    /// Every mounted cell shows its own item's state.
    void expectOwnStates(WidgetTester tester) {
      for (final element
          in find.byType(_Cell, skipOffstage: false).evaluate()) {
        final state = (element as StatefulElement).state as _CellState;
        expect(state.bornAs, state.widget.id);
      }
    }

    group('parking', () {
      Widget host(MzSliverChildDelegate data) => testHost([
        MzSliver(
          delegate: data,
          pacing: MzMountPacing(
            chunkedMountBudget: 3,
            placeholderBuilder: (_, _) => const SizedBox(height: _riExtent),
          ),
        ),
      ], cacheExtent: 0);

      final all = [for (var i = 0; i < 100; i++) 'r$i'];

      testWidgets('a row parked and back at another index keeps its state', (
        tester,
      ) async {
        await tester.pumpWidget(host(data(all)));
        await tester.pumpAndSettle();
        final before = stateOf('r3');
        expect(before, isNotNull);

        // r3 leaves the data and parks.
        await tester.pumpWidget(host(data([...all]..remove('r3'))));
        expect(isParked(before!.context), isTrue);
        // It comes back first, before the parked rows are released.
        await tester.pumpWidget(host(data(['r3', ...all]..removeAt(4))));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(stateOf('r3'), same(before));
        expect(tester.getTopLeft(find.byKey(keyOf('r3'))).dy, 0);
        expectOwnStates(tester);
      });

      testWidgets('a parked row released and built again gets a new state', (
        tester,
      ) async {
        await tester.pumpWidget(host(data(all)));
        await tester.pumpAndSettle();
        final before = stateOf('r3');

        await tester.pumpWidget(host(data([...all]..remove('r3'))));
        await tester.pumpAndSettle();
        expect(stateOf('r3'), isNull, reason: 'released once settled');

        await tester.pumpWidget(host(data(all)));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(stateOf('r3'), isNot(same(before)));
        expectOwnStates(tester);
      });
    });

    group('reuse', () {
      late ScrollController controller;
      setUp(() => controller = ScrollController());
      tearDown(() => controller.dispose());

      Widget host(MzSliverChildDelegate data) => testHost(
        [MzSliver(delegate: data, itemReuse: const MzSliverItemReuse())],
        controller: controller,
        cacheExtent: 0,
        height: 400,
      );

      final all = [for (var i = 0; i < 500; i++) 'r$i'];

      testWidgets('rows that stay keep their state, reused rows get the new '
          "item's own", (tester) async {
        await tester.pumpWidget(host(data(all)));
        final kept = stateOf('r5');
        // Three rows leave and three come in: the newcomers take the
        // leavers' rows.
        controller.jumpTo(3 * _riExtent);
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(stateOf('r5'), same(kept));
        expect(stateOf('r10')!.bornAs, 'r10');
        expectOwnStates(tester);

        controller.jumpTo(0);
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(stateOf('r5'), same(kept));
        expect(stateOf('r0')!.widget.id, 'r0');
        expectOwnStates(tester);
      });

      testWidgets('far jumps back and forth raise no duplicate GlobalKey', (
        tester,
      ) async {
        await tester.pumpWidget(host(data(all)));
        for (final offset in [8000.0, 0.0, 120.0, 8040.0, 4000.0, 0.0]) {
          controller.jumpTo(offset);
          await tester.pump();
          expect(tester.takeException(), isNull, reason: 'at $offset');
          expectOwnStates(tester);
        }
        // What shows is the items at the offset, each with its own state.
        expect(find.text('r0 (r0)'), findsOneWidget);
      });

      testWidgets('a row moved by the data while others are pooled keeps its '
          'state', (tester) async {
        await tester.pumpWidget(host(data(all)));
        final moved = stateOf('r2');
        controller.jumpTo(_riExtent);
        await tester.pump();
        // r2 moves to the end of the visible rows while r0 sits in the pool.
        final next = [...all]
          ..remove('r2')
          ..insert(8, 'r2');
        await tester.pumpWidget(host(data(next)));
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(stateOf('r2'), same(moved));
        expectOwnStates(tester);
      });
    });

    group('desktop accessibility of reused rows', () {
      testWidgets(
        'a reused row reads as its new item and pooled rows are not read',
        (tester) async {
          final handle = tester.ensureSemantics();
          final controller = ScrollController();
          addTearDown(controller.dispose);
          final ids = [for (var i = 0; i < 500; i++) 'r$i'];
          await tester.pumpWidget(
            testHost(
              [
                MzSliver(
                  delegate: testIndexed(
                    itemCount: ids.length,
                    idAt: (i) => ids[i],
                    extentAt: (_) => _riExtent,
                    itemBuilder: (_, i) => SizedBox(
                      height: _riExtent,
                      child: Semantics(
                        button: true,
                        label: 'item ${ids[i]}',
                        child: const SizedBox.expand(),
                      ),
                    ),
                  ),
                  itemReuse: const MzSliverItemReuse(),
                ),
              ],
              controller: controller,
              cacheExtent: 0,
              height: 400,
            ),
          );

          Set<String> labels() => {
            for (final node
                in find.semantics.byLabel(RegExp('^item ')).evaluate())
              node.label,
          };

          expect(labels(), {for (var i = 0; i < 10; i++) 'item r$i'});

          // Rows 0-4 leave; 10-14 take their rows.
          controller.jumpTo(5 * _riExtent);
          await tester.pump();
          expect(labels(), {for (var i = 5; i < 15; i++) 'item r$i'});
          // The reused row's node is the new item's, with its actions.
          expect(
            tester.getSemantics(find.bySemanticsLabel('item r12')),
            matchesSemantics(label: 'item r12', isButton: true),
          );

          // A far jump: every row is reused.
          controller.jumpTo(300 * _riExtent);
          await tester.pump();
          expect(labels(), {for (var i = 300; i < 310; i++) 'item r$i'});

          // Back: the first rows read as themselves again.
          controller.jumpTo(0);
          await tester.pump();
          expect(labels(), {for (var i = 0; i < 10; i++) 'item r$i'});
          handle.dispose();
        },
        variant: TargetPlatformVariant.desktop(),
      );
    });
  });
}
